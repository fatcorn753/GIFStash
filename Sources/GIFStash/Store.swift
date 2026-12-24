import AppKit
import CryptoKit

struct Notice: Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

struct StoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 保存先: ~/Library/Application Support/GIFStash/ (index.json と files/)
@MainActor
final class Store: ObservableObject {
    @Published private(set) var items: [Item] = []
    @Published var notice: Notice?

    private(set) var root: URL
    private(set) var filesDir: URL
    /// 環境変数での切り替え(動作確認用)のときは設定を保存しない
    private let persistsRoot: Bool

    static let defaultRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GIFStash")
    private static let rootKey = "storeRoot"

    var isCustomRoot: Bool { root.standardizedFileURL != Store.defaultRoot.standardizedFileURL }
    private var indexURL: URL { root.appendingPathComponent("index.json") }

    init(root: URL? = nil) {
        var base = root
        if base == nil, let saved = UserDefaults.standard.string(forKey: Store.rootKey) {
            // 外付けドライブ未接続などで親フォルダごと無いときは、勝手に作らず標準の場所へ戻す
            let url = URL(fileURLWithPath: saved)
            if FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path) { base = url }
        }
        persistsRoot = root == nil
        let base_ = base ?? Store.defaultRoot
        self.root = base_
        self.filesDir = base_.appendingPathComponent("files")
        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
        load()
    }

    /// 保存先を切り替える。moveExisting なら今のファイルと index.json を新しい場所へ移す。
    /// 新しい場所にすでに index.json があるときは、移さずにそれを読み込む(以前の保存先へ戻すとき)。
    func relocate(to newRoot: URL, moveExisting: Bool) throws {
        let fm = FileManager.default
        if newRoot.standardizedFileURL == root.standardizedFileURL { return }
        let newFiles = newRoot.appendingPathComponent("files")
        try fm.createDirectory(at: newFiles, withIntermediateDirectories: true)
        let adopt = fm.fileExists(atPath: newRoot.appendingPathComponent("index.json").path)
        let oldIndex = indexURL

        if moveExisting && !adopt {
            var moved: [(from: URL, to: URL)] = []
            do {
                for item in items {
                    guard let name = item.filename else { continue }
                    let src = filesDir.appendingPathComponent(name)
                    guard fm.fileExists(atPath: src.path) else { continue }
                    let dst = newFiles.appendingPathComponent(name)
                    try fm.moveItem(at: src, to: dst)
                    moved.append((src, dst))
                }
            } catch {
                // 途中で失敗したら元へ戻し、index.json と食い違わないようにする
                for m in moved.reversed() { try? fm.moveItem(at: m.to, to: m.from) }
                throw error
            }
            root = newRoot
            filesDir = newFiles
            save()
            try? fm.removeItem(at: oldIndex)
        } else {
            root = newRoot
            filesDir = newFiles
            if adopt { load() } else { items = [] }
        }
        if persistsRoot {
            if isCustomRoot {
                UserDefaults.standard.set(root.path, forKey: Store.rootKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Store.rootKey)
            }
        }
    }

    func post(_ text: String, isError: Bool = false) {
        notice = Notice(text: text, isError: isError)
    }

    // MARK: 読み書き

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        do {
            items = try dec.decode([Item].self, from: data).sorted { $0.createdAt > $1.createdAt }
        } catch {
            // 読めないまま空で起動すると、次の保存で壊れた index.json を上書きして復旧できなくなる。先に退避する
            let backup = root.appendingPathComponent("index.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: indexURL, to: backup)
            items = []
            post("index.json を読めませんでした。\(backup.lastPathComponent) に退避しました", isError: true)
        }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try enc.encode(items).write(to: indexURL, options: .atomic)
        } catch {
            post("保存に失敗しました: \(error.localizedDescription)", isError: true)
        }
    }

    func fileURL(_ item: Item) -> URL {
        filesDir.appendingPathComponent(item.filename ?? "")
    }

    // MARK: 追加

    /// 画像・動画。同じ中身(ハッシュ一致)は追加せず duplicate を返す。
    func addMedia(_ data: Data, name: String, hintExt: String? = nil, sourceURL: String? = nil) throws -> (item: Item, duplicate: Bool) {
        guard let type = Sniffer.detect(data, hintExt: hintExt) else {
            throw StoreError(message: "画像・動画ではありません: \(name)")
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if let existing = items.first(where: { $0.hash == hash }) { return (existing, true) }

        let id = UUID()
        let filename = "\(id.uuidString).\(type.ext)"
        try data.write(to: filesDir.appendingPathComponent(filename), options: .atomic)
        let item = Item(id: id, kind: type.kind, name: name, filename: filename, hash: hash,
                        text: nil, source: nil, sourceURL: sourceURL, createdAt: Date())
        items.insert(item, at: 0)
        save()
        return (item, false)
    }

    private static func displayName(from text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40))
    }

    func addText(_ raw: String, source: String = "") throws -> (item: Item, duplicate: Bool) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw StoreError(message: "テキストが空です") }
        if let existing = items.first(where: { $0.kind == .text && $0.text == text }) { return (existing, true) }
        let item = Item(id: UUID(), kind: .text, name: Self.displayName(from: text), filename: nil, hash: nil,
                        text: text, source: source.trimmingCharacters(in: .whitespacesAndNewlines),
                        sourceURL: nil, createdAt: Date())
        items.insert(item, at: 0)
        save()
        return (item, false)
    }

    func updateText(id: UUID, text raw: String, source: String) throws {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw StoreError(message: "テキストが空です") }
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].text = text
        items[i].source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        items[i].name = Self.displayName(from: text)
        save()
    }

    func delete(_ item: Item) {
        if item.filename != nil {
            let url = fileURL(item)
            Thumbnails.evict(url)
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { $0.id == item.id }
        save()
    }

    // MARK: ドラッグ出し

    func pasteboardWriter(for item: Item) -> NSPasteboardWriting {
        item.isText ? (item.quote as NSString) : (fileURL(item) as NSURL)
    }
}
