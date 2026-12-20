import Foundation

enum Kind: String, Codable {
    case image, gif, video, text
}

struct Item: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: Kind
    var name: String
    /// files/ 配下のファイル名(テキスト以外)
    var filename: String?
    /// 同じ中身を二重に保存しないための SHA-256(テキスト以外)
    var hash: String?
    var text: String?
    /// 出典・発言者(テキスト用)
    var source: String?
    var sourceURL: String?
    var createdAt: Date

    var isText: Bool { kind == .text }

    /// 出典があれば「本文 + 改行 + — 出典」
    var quote: String {
        let body = text ?? ""
        guard let source, !source.isEmpty else { return body }
        return "\(body)\n— \(source)"
    }
}
