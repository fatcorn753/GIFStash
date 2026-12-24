import XCTest
@testable import GIFStash

@MainActor
final class ImporterTests: XCTestCase {
    private var dir: URL!
    private var store: Store!

    override func setUp() {
        dir = Fixture.tempDir()
        store = Store(root: dir.appendingPathComponent("stash"))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func writeFile(_ name: String, _ data: Data) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testImportsDroppedFiles() async throws {
        var p = Payload()
        p.files = [try writeFile("a.gif", Fixture.gif()), try writeFile("b.png", Fixture.png())]
        let s = await Importer.run(p, store: store)
        XCTAssertEqual(s.added, 2)
        XCTAssertEqual(store.items.count, 2)
    }

    func testDuplicateAndBrokenFilesAreReported() async throws {
        var p = Payload()
        p.files = [try writeFile("a.gif", Fixture.gif()), try writeFile("copy.gif", Fixture.gif()),
                   try writeFile("empty.gif", Data())]
        let s = await Importer.run(p, store: store)
        XCTAssertEqual(s.added, 1)
        XCTAssertEqual(s.duplicates, 1)
        XCTAssertEqual(s.failures.count, 1)
    }

    func testFilesInsideTheStashAreIgnored() async throws {
        // パネルから出したドラッグが、自分自身へ戻ってきても増えない
        let m = try store.addMedia(Fixture.png(), name: "p").item
        var p = Payload()
        p.files = [store.fileURL(m)]
        _ = await Importer.run(p, store: store)
        XCTAssertEqual(store.items.count, 1)
    }

    func testPlainStringBecomesText() async {
        var p = Payload()
        p.string = "ためになる言葉"
        let s = await Importer.run(p, store: store)
        XCTAssertEqual(s.added, 1)
        XCTAssertEqual(store.items.first?.text, "ためになる言葉")
    }
}

// MARK: ファイルの「受け渡しの約束」(スクリーンショットのサムネイルのドラッグなど)
// 実際の受け取り(NSFilePromiseReceiver)はドロップの最中にしか動かないので、ここでは受け取り済みの結果の扱いだけを試す。

@MainActor
extension ImporterTests {
    func testPromisedFileIsImportedAsMedia() async throws {
        var p = Payload()
        p.string = "スクリーンショット 2026-12-20 18.09.59.png"   // 本物のドラッグには、ファイル名の文字列も一緒に入っている
        p.promiseInbox = PromiseInbox(received: [try writeFile("スクリーンショット 2026-12-20 18.09.59.png", Fixture.png())])
        let s = await Importer.run(p, store: store)
        XCTAssertEqual(s.added, 1)
        XCTAssertEqual(store.items.map(\.kind), [.image])   // ファイル名がテキストとして入らない
    }

    func testBareImageFileNameIsNotSavedAsText() async {
        var p = Payload()
        p.string = "スクリーンショット 2026-12-20 18.09.59.png"
        let s = await Importer.run(p, store: store)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(s.failures.count, 1)
    }

    func testOrdinaryTextMentioningAFileStillSaves() async {
        var p = Payload()
        p.string = "このファイル cat.png を見て"
        _ = await Importer.run(p, store: store)
        XCTAssertEqual(store.items.count, 1)
    }

    func testFailedPromiseDoesNotSaveFileNameAsText() async {
        var p = Payload()
        p.string = "shot.png"
        p.promiseInbox = PromiseInbox(received: [])
        let s = await Importer.run(p, store: store)
        XCTAssertEqual(s.added, 0)
        XCTAssertFalse(s.failures.isEmpty)
        XCTAssertTrue(store.items.isEmpty)
    }

    func testMediaURLsInHTML() {
        let html = #"<a href="https://www.youtube.com/watch?v=x"><img class="a" src="https://i.ytimg.com/vi/x/hq.webp?a=1&amp;b=2"></a><img src='data:image/png;base64,AA'>"#
        XCTAssertEqual(Payload.mediaURLs(inHTML: html).map(\.absoluteString), ["https://i.ytimg.com/vi/x/hq.webp?a=1&b=2"])
    }

    func testReadsChromiumHTMLAndJPEGFromPasteboard() async {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01])
        let pb = NSPasteboard.withUniqueName()
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString(#"<img src="https://cdn.example.com/funny.jpg">"#, forType: Payload.chromiumImageHTMLType)
        item.setData(jpeg, forType: Payload.jpegType)
        pb.writeObjects([item])

        let p = Payload.read(from: pb)
        XCTAssertEqual(p.htmlMediaURLs.map(\.absoluteString), ["https://cdn.example.com/funny.jpg"])
        XCTAssertEqual(p.imageData, jpeg)
    }
}
