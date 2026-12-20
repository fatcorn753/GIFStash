import Foundation

/// テスト用の最小バイト列。形式判定は先頭バイトしか見ないので、本物の画像である必要はない。
enum Fixture {
    private static func pad(_ head: [UInt8], to n: Int = 64, with fill: UInt8 = 1) -> Data {
        Data(head + [UInt8](repeating: fill, count: max(0, n - head.count)))
    }

    static func gif(_ seed: UInt8 = 1) -> Data { pad(Array("GIF89a".utf8), with: seed) }
    static func png(_ seed: UInt8 = 1) -> Data { pad([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], with: seed) }
    static func mp4() -> Data { pad([0, 0, 0, 0x20] + Array("ftypisom".utf8), with: 0) }
    static func m4a() -> Data { pad([0, 0, 0, 0x20] + Array("ftypM4A ".utf8), with: 0) }
    static func bmp() -> Data { pad(Array("BM".utf8) + [UInt8](repeating: 0, count: 8)) }

    /// 実行ごとに別の一時フォルダを作る(終了時に消すのは呼び出し側)
    static func tempDir() -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gifstash-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
