import XCTest
@testable import GIFStash

@MainActor
final class StoreTests: XCTestCase {
    private var dir: URL!

    override func setUp() { dir = Fixture.tempDir() }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testMediaIsDeduplicatedByContent() throws {
        let store = Store(root: dir)
        let first = try store.addMedia(Fixture.png(), name: "a")
        let second = try store.addMedia(Fixture.png(), name: "b")
        XCTAssertFalse(first.duplicate)
        XCTAssertTrue(second.duplicate)
        XCTAssertEqual(store.items.count, 1)
    }

    func testRejectsUnsupportedData() {
        let store = Store(root: dir)
        XCTAssertThrowsError(try store.addMedia(Data("hello".utf8), name: "x"))
        XCTAssertThrowsError(try store.addMedia(Data(), name: "empty", hintExt: "gif"))
        XCTAssertTrue(store.items.isEmpty)
    }

    func testTextDedupeUpdateAndDelete() throws {
        let store = Store(root: dir)
        let a = try store.addText("語録", source: "出典")
        XCTAssertTrue(try store.addText("語録").duplicate)
        XCTAssertEqual(a.item.quote, "語録\n— 出典")

        try store.updateText(id: a.item.id, text: "更新後", source: "")
        XCTAssertEqual(store.items.first?.text, "更新後")

        store.delete(store.items[0])
        XCTAssertTrue(store.items.isEmpty)
    }

    func testPersistsAcrossReload() throws {
        let store = Store(root: dir)
        let m = try store.addMedia(Fixture.gif(), name: "g").item
        _ = try store.addText("本文")

        let reloaded = Store(root: dir)
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: reloaded.fileURL(m).path))
    }

    func testDeleteRemovesFile() throws {
        let store = Store(root: dir)
        let m = try store.addMedia(Fixture.png(), name: "p").item
        let file = store.fileURL(m)
        store.delete(m)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testCorruptIndexIsBackedUpBeforeBeingOverwritten() throws {
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("files"), withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: dir.appendingPathComponent("index.json"))

        let store = Store(root: dir)
        _ = try store.addText("after")  // ここで保存される

        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("index.corrupt-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(backups[0])), "{broken")
    }

    // MARK: 保存先の変更

    func testRelocateMovesFilesAndIndex() throws {
        let store = Store(root: dir.appendingPathComponent("A"))
        let m = try store.addMedia(Fixture.png(), name: "p").item
        _ = try store.addText("本文")

        let b = dir.appendingPathComponent("B/GIFStash")
        try store.relocate(to: b, moveExisting: true)

        XCTAssertEqual(store.root, b)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(m).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("A/index.json").path))
        XCTAssertEqual(Store(root: b).items.count, 2)
    }

    func testRelocateAdoptsExistingStoreInsteadOfMoving() throws {
        let a = dir.appendingPathComponent("A"), b = dir.appendingPathComponent("B")
        let store = Store(root: a)
        _ = try store.addText("A の本文")
        try store.relocate(to: b, moveExisting: false)  // B は空から始まる
        XCTAssertTrue(store.items.isEmpty)
        _ = try store.addText("B の本文")

        try store.relocate(to: a, moveExisting: true)   // A には index.json があるので、それを読む
        XCTAssertEqual(store.items.map(\.text), ["A の本文"])
    }

    func testRelocateRollsBackOnConflict() throws {
        let a = dir.appendingPathComponent("A"), b = dir.appendingPathComponent("B")
        let store = Store(root: a)
        let m1 = try store.addMedia(Fixture.png(1), name: "1").item
        let m2 = try store.addMedia(Fixture.png(2), name: "2").item

        // 移動先に同名ファイルを置いて、途中で失敗させる
        try FileManager.default.createDirectory(at: b.appendingPathComponent("files"), withIntermediateDirectories: true)
        let victim = store.items.last { $0.filename != nil }!.filename!
        FileManager.default.createFile(atPath: b.appendingPathComponent("files/\(victim)").path, contents: Data([1]))

        XCTAssertThrowsError(try store.relocate(to: b, moveExisting: true))
        XCTAssertEqual(store.root, a)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(m1).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(m2).path))
    }
}
