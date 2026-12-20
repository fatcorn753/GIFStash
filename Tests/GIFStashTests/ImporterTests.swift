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

    private func writeFile(_ name: String, _ data: Data) throws -> URL {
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
