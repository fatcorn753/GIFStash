import AppKit

/// ペーストボード(ドロップ・貼り付け)から取り込むもの。
/// ドロップ中のペーストボードは同期的にしか読めないので、先に Payload へ取り出す。
struct Payload {
    var files: [URL] = []
    var webURLs: [URL] = []
    var gif: Data?
    var imageData: Data?
    var string: String?

    static let gifType = NSPasteboard.PasteboardType("com.compuserve.gif")
    static let dragTypes: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .png, .tiff, .string, gifType]

    static func read(from pb: NSPasteboard) -> Payload {
        var p = Payload()
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]) ?? []
        p.files = urls.filter(\.isFileURL).map { ($0 as NSURL).filePathURL ?? $0 }
        p.webURLs = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        p.gif = pb.data(forType: gifType)
        if let png = pb.data(forType: .png) {
            p.imageData = png
        } else if let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) {
            p.imageData = rep.representation(using: .png, properties: [:])
        }
        p.string = pb.string(forType: .string)
        return p
    }
}

struct ImportSummary {
    var added = 0
    var duplicates = 0
    var failures: [String] = []

    var isEmpty: Bool { added + duplicates + failures.count == 0 }

    var message: String {
        var parts: [String] = []
        if added > 0 { parts.append("\(added) 件追加") }
        if duplicates > 0 { parts.append("\(duplicates) 件は保存済み") }
        if added == 0, duplicates == 0, let f = failures.first { return "追加できません: \(f)" }
        if !failures.isEmpty { parts.append("\(failures.count) 件失敗") }
        return parts.joined(separator: "、")
    }
}

@MainActor
enum Importer {
    static let maxBytes = 200 * 1024 * 1024

    static func run(_ p: Payload, store: Store) async -> ImportSummary {
        var s = ImportSummary()
        func record(_ r: Result<(item: Item, duplicate: Bool), Error>) {
            switch r {
            case .success(let v): v.duplicate ? (s.duplicates += 1) : (s.added += 1)
            case .failure(let e): s.failures.append(e.localizedDescription)
            }
        }

        // 1. ファイル(自分のストック内のファイルは対象外 = パネル内ドラッグの戻りを無視)
        let files = p.files.filter { !$0.path.hasPrefix(store.filesDir.path) }
        for url in files {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            do {
                guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxBytes else {
                    throw StoreError(message: "\(url.lastPathComponent) は 200MB を超えています")
                }
                // 大きなファイルの読み込みでパネルが固まらないよう、メインスレッドの外で読む
                let data = try await Task.detached { try Data(contentsOf: url) }.value
                record(.success(try store.addMedia(data, name: url.deletingPathExtension().lastPathComponent, hintExt: url.pathExtension)))
            } catch {
                record(.failure(error))
            }
        }
        if !files.isEmpty || !p.files.isEmpty { return s }

        // 2. Web 上の画像・動画の URL(ブラウザからのドラッグ)。元の GIF/動画をそのまま取る
        for url in p.webURLs {
            do {
                let data = try await download(url)
                record(Result { try store.addMedia(data, name: nameFrom(url), hintExt: url.pathExtension, sourceURL: url.absoluteString) })
            } catch {
                s.failures.append(error.localizedDescription)
            }
        }
        if s.added + s.duplicates > 0 { return s }
        s.failures.removeAll()

        // 3. 画像データそのもの
        if let d = p.gif ?? p.imageData {
            record(Result { try store.addMedia(d, name: "クリップボード画像") })
            return s
        }

        // 4. テキスト(URL だけで取得に失敗した場合もテキストとして残す)
        if let str = p.string?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty {
            record(Result { try store.addText(str) })
        }
        return s
    }

    private static func download(_ url: URL) async throws -> Data {
        // ページへのリンクや巨大ファイルを丸ごと落とさないよう、先に HEAD で種類と大きさを見る(拒否するサーバーは素通し)
        var head = URLRequest(url: url, timeoutInterval: 6)
        head.httpMethod = "HEAD"
        if let (_, hres) = try? await URLSession.shared.data(for: head), let http = hres as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
            let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if type.hasPrefix("text/") || type.contains("html") || type.contains("json") {
                throw StoreError(message: "画像・動画のリンクではありません")
            }
            if http.expectedContentLength > Int64(maxBytes) { throw StoreError(message: "200MB を超えています") }
        }
        let (data, res) = try await URLSession.shared.data(from: url)
        if let http = res as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw StoreError(message: "取得に失敗しました (HTTP \(http.statusCode))")
        }
        guard data.count <= maxBytes else { throw StoreError(message: "200MB を超えています") }
        return data
    }

    private static func nameFrom(_ url: URL) -> String {
        let n = url.deletingPathExtension().lastPathComponent
        return n.isEmpty || n == "/" ? (url.host ?? "untitled") : n
    }
}
