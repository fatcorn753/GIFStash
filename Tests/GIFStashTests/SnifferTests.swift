import XCTest
@testable import GIFStash

final class SnifferTests: XCTestCase {
    func testDetectsByMagicBytes() {
        XCTAssertEqual(Sniffer.detect(Fixture.gif())?.kind, .gif)
        XCTAssertEqual(Sniffer.detect(Fixture.png())?.kind, .image)
        XCTAssertEqual(Sniffer.detect(Fixture.mp4())?.kind, .video)
        XCTAssertEqual(Sniffer.detect(Fixture.bmp())?.ext, "bmp")
    }

    func testIgnoresWrongExtension() {
        // 拡張子は信用しない: 中身が GIF なら .png と言われても GIF
        XCTAssertEqual(Sniffer.detect(Fixture.gif(), hintExt: "png")?.kind, .gif)
    }

    func testRejectsTextThatLooksLikeBMP() {
        XCTAssertNil(Sniffer.detect(Data("BMW is a car maker, really".utf8)))
    }

    func testRejectsAudioContainers() {
        XCTAssertNil(Sniffer.detect(Fixture.m4a(), hintExt: "m4a"))
    }

    func testRejectsEmptyAndTruncatedData() {
        XCTAssertNil(Sniffer.detect(Data(), hintExt: "gif"))
        XCTAssertNil(Sniffer.detect(Data("GIF89a".utf8), hintExt: "gif"))
    }
}
