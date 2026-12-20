import AppKit

/// Discord など他アプリへ ⌘V で貼るためのコピー。
/// メディアは「ファイルをコピーした状態」にする(貼り付け先でアップロードされ、GIF は動いたまま)。
@MainActor
enum Clipboard {
    static func copy(_ item: Item, store: Store) -> String {
        let pb = NSPasteboard.general
        pb.clearContents()
        if item.isText {
            pb.setString(item.quote, forType: .string)
            return (item.source ?? "").isEmpty ? "コピーしました" : "出典つきでコピーしました"
        }
        let url = store.fileURL(item)
        pb.writeObjects([url as NSURL])
        // 画像は実データも載せる(ファイルを受けないアプリ向け)。GIF は元のバイト列なので動く
        if let type = dataType(for: url.pathExtension),
           let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 30_000_000,
           let data = try? Data(contentsOf: url) {
            pb.setData(data, forType: type)
        }
        return item.kind == .video ? "動画ファイルをコピーしました" : "コピーしました(⌘V で貼れます)"
    }

    static func copyBody(_ item: Item) -> String {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text ?? "", forType: .string)
        return "本文をコピーしました"
    }

    static func copyURL(_ item: Item) -> String {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.sourceURL ?? "", forType: .string)
        return "元 URL をコピーしました"
    }

    private static func dataType(for ext: String) -> NSPasteboard.PasteboardType? {
        switch ext.lowercased() {
        case "gif": return Payload.gifType
        case "png": return .png
        case "jpg", "jpeg": return NSPasteboard.PasteboardType("public.jpeg")
        default: return nil
        }
    }
}
