import AppKit

/// ペーストボード(ドロップ・貼り付け)から取り込むもの。
/// ドロップ中のペーストボードは同期的にしか読めないので、先に Payload へ取り出す。
struct Payload {
    var files: [URL] = []
    var webURLs: [URL] = []
    /// ドラッグ元の HTML に含まれる画像・動画の URL。画像がリンクで包まれていると `webURLs` はリンク先のページになるので、こちらを先に試す
    var htmlMediaURLs: [URL] = []
    var gif: Data?
    var imageData: Data?
    var string: String?
    /// ファイルの「受け渡しの約束」。スクリーンショットのサムネイルなどは、ファイルの実体ではなくこの形でドラッグされる。
    /// 受け取りはドロップの処理の最中にしか始められない(AppKit の決まり)ので、`startReceivingPromises()` で始めておく。
    var promises: [NSFilePromiseReceiver] = []
    var promiseInbox: PromiseInbox?

    static let gifType = NSPasteboard.PasteboardType("com.compuserve.gif")
    static let dragTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .png, .tiff, .string, .html, gifType] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func read(from pb: NSPasteboard) -> Payload {
        var p = Payload()
        p.promises = (pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]) ?? []
        p.files = urls.filter(\.isFileURL).map { ($0 as NSURL).filePathURL ?? $0 }
        p.webURLs = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        if let html = pb.string(forType: .html) { p.htmlMediaURLs = mediaURLs(inHTML: html) }
        p.gif = pb.data(forType: gifType)
        if let png = pb.data(forType: .png) {
            p.imageData = png
        } else if let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) {
            p.imageData = rep.representation(using: .png, properties: [:])
        }
        p.string = pb.string(forType: .string)
        return p
    }

    /// `<img src>` / `<video src>` / `<source src>` の http(s) URL を出現順に返す
    static func mediaURLs(inHTML html: String) -> [URL] {
        guard let re = try? NSRegularExpression(pattern: #"<(?:img|video|source)\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive) else { return [] }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let raw = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
            guard let u = URL(string: raw), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
            return u
        }
    }

    /// `performDragOperation` の中で呼ぶ。ドロップの後(非同期の取り込みの中)で呼ぶと AppKit が例外で落ちる。
    @MainActor
    mutating func startReceivingPromises() {
        if !promises.isEmpty { promiseInbox = PromiseInbox(receivers: promises) }
    }
}

/// 受け取り中のファイルの置き場。取り込み側は `files()` で受け取りの完了を待つ。
@MainActor
final class PromiseInbox {
    let dir: URL
    private var urls: [URL] = []
    private var pending: Int
    private var done = false
    private var waiters: [CheckedContinuation<[URL], Never>] = []

    /// 受け取り済みのファイルから作る(テスト用)
    init(received: [URL], dir: URL = FileManager.default.temporaryDirectory) {
        self.dir = dir
        urls = received
        pending = 0
        done = true
    }

    init(receivers: [NSFilePromiseReceiver]) {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("gifstash-drop-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        pending = receivers.reduce(0) { $0 + max($1.fileNames.count, 1) }
        for receiver in receivers {
            receiver.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: .main) { [self] url, error in
                MainActor.assumeIsolated { self.arrived(url, error: error) }
            }
        }
        // 送り元が応じないときに固まらないよう、15 秒で切り上げる
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [self] in
            MainActor.assumeIsolated { self.finish() }
        }
    }

    private func arrived(_ url: URL, error: Error?) {
        if error == nil { urls.append(url) }
        pending -= 1
        if pending <= 0 { finish() }
    }

    private func finish() {
        guard !done else { return }
        done = true
        let all = urls
        waiters.forEach { $0.resume(returning: all) }
        waiters = []
    }

    func files() async -> [URL] {
        if done { return urls }
        return await withCheckedContinuation { waiters.append($0) }
    }

    func cleanup() { try? FileManager.default.removeItem(at: dir) }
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
        // スクリーンショットのサムネイルなどは、ファイルの実体でなく「受け渡しの約束」としてドラッグされる。
        // 受け取りはドロップの処理の中で始まっているので、ここでは完了を待つだけ。取り込みが済んだら一時フォルダを消す。
        guard let inbox = p.promiseInbox else { return await importing(p, received: [], promised: false, store: store) }
        let received = await inbox.files()
        let summary = await importing(p, received: received, promised: true, store: store)
        inbox.cleanup()
        return summary
    }

    private static func importing(_ p: Payload, received: [URL], promised: Bool, store: Store) async -> ImportSummary {
        var s = ImportSummary()
        // 受け取れなかったときも、一緒に入っているファイル名の文字列をテキストとして保存しない
        if promised && received.isEmpty { s.failures.append("ドラッグされたファイルを受け取れませんでした") }
        func record(_ r: Result<(item: Item, duplicate: Bool), Error>) {
            switch r {
            case .success(let v): v.duplicate ? (s.duplicates += 1) : (s.added += 1)
            case .failure(let e): s.failures.append(e.localizedDescription)
            }
        }

        // 1. ファイル(自分のストック内のファイルは対象外 = パネル内ドラッグの戻りを無視)
        let files = (p.files + received).filter { !$0.path.hasPrefix(store.filesDir.path) }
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
        if !files.isEmpty || !p.files.isEmpty || promised { return s }

        // 2. Web 上の画像・動画の URL(ブラウザからのドラッグ)。元の GIF/動画をそのまま取る
        for url in p.htmlMediaURLs + p.webURLs {
            if s.added + s.duplicates > 0 { break }  // 最初に取れたものだけ(同じ画像を二重に数えない)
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
            if looksLikeBareFileName(str) {
                // ファイルの実体を受け取れず、ファイル名の文字列だけが渡ってきた場合(送り元のアプリの都合)。
                // 名前をテキストとして残しても役に立たないので、保存せずに理由を伝える
                s.failures.append("\(str) の中身を受け取れませんでした。いったんファイルとして保存してからドラッグしてください")
            } else {
                record(Result { try store.addText(str) })
            }
        }
        return s
    }

    /// 「スクリーンショット 2026-12-20 18.09.59.png」のような、画像・動画のファイル名だけの 1 行
    static func looksLikeBareFileName(_ str: String) -> Bool {
        guard !str.contains("\n"), !str.contains("/"), !str.contains("://") else { return false }
        let ext = (str as NSString).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "mp4", "mov", "m4v"].contains(ext)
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
