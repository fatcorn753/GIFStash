import Foundation

struct MediaType {
    let kind: Kind
    let ext: String
}

/// 拡張子やサーバーの Content-Type は当てにならないので、先頭バイトで判定する。
enum Sniffer {
    // 先頭バイトで判定できなかったときの拡張子頼み。古い mov など ftyp を持たない動画だけに限る
    // (画像まで拡張子で通すと、空・壊れたファイルを保存してしまう)
    private static let fallbackExt: [String: MediaType] = [
        "mp4": .init(kind: .video, ext: "mp4"), "m4v": .init(kind: .video, ext: "mp4"),
        "mov": .init(kind: .video, ext: "mov"),
    ]

    static func detect(_ d: Data, hintExt: String? = nil) -> MediaType? {
        guard d.count >= 12 else { return nil }
        let b = [UInt8](d.prefix(16))
        func at(_ s: String, _ o: Int = 0) -> Bool {
            let u = Array(s.utf8)
            return b.count >= o + u.count && Array(b[o..<o + u.count]) == u
        }
        if at("GIF8") { return .init(kind: .gif, ext: "gif") }
        if b.count > 3, b[0] == 0x89, at("PNG", 1) { return .init(kind: .image, ext: "png") }
        if b.count > 2, b[0] == 0xff, b[1] == 0xd8 { return .init(kind: .image, ext: "jpg") }
        if at("RIFF"), at("WEBP", 8) { return .init(kind: .image, ext: "webp") }
        // "BM" だけだと「BMW…」で始まるテキストまで通る。予約領域(6〜9 バイト目)が 0 であることも見る
        if at("BM"), b.count >= 10, b[6...9].allSatisfy({ $0 == 0 }) { return .init(kind: .image, ext: "bmp") }
        if at("II*\0") || at("MM\0*") { return .init(kind: .image, ext: "tiff") }
        if at("ftyp", 4) {
            if at("avif", 8) || at("avis", 8) { return .init(kind: .image, ext: "avif") }
            if at("heic", 8) || at("heix", 8) || at("mif1", 8) || at("msf1", 8) { return .init(kind: .image, ext: "heic") }
            if at("qt  ", 8) { return .init(kind: .video, ext: "mov") }
            if at("M4A ", 8) || at("M4B ", 8) || at("M4P ", 8) || at("F4A ", 8) { return nil } // 音声
            return .init(kind: .video, ext: "mp4")
        }
        if b.count > 3, b[0] == 0x1a, b[1] == 0x45, b[2] == 0xdf, b[3] == 0xa3 { return .init(kind: .video, ext: "webm") }
        if let e = hintExt?.lowercased(), let t = fallbackExt[e] { return t }
        return nil
    }
}
