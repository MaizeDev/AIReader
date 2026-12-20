import PDFKit
import ReadiumShared
import XCTest

@testable import AIReader

@MainActor
final class ReaderTests: XCTestCase {
    func testTextPageBoundariesPreserveUnicodeAndParagraphs() throws {
        let text = String(repeating: "　　雨后，🌧️河面很平静。👨‍👩‍👦 Café e\u{301}。\r\n\n下一段...", count: 190) as NSString
        var offset = 0
        var reconstructed = ""
        let size = CGSize(width: 328, height: 640)
        while offset < text.length {
            let page = try XCTUnwrap(TextPage(text: text, start: offset, size: size, fontSize: 23))
            XCTAssertEqual(page.range.location, offset)
            XCTAssertEqual(text.rangeOfComposedCharacterSequences(for: page.range), page.range)
            XCTAssertGreaterThan(page.range.length, 0)
            reconstructed += text.substring(with: page.range)
            offset = NSMaxRange(page.range)
        }
        XCTAssertEqual(reconstructed, text as String)
        XCTAssertNil(TextPage(text: text, start: offset, size: size, fontSize: 23))
    }

    func testLargePageIsNotTruncatedAtWindowBoundary() throws {
        let text = String(repeating: "A", count: 5000) as NSString
        let page = try XCTUnwrap(TextPage(text: text, start: 0, size: .init(width: 1200, height: 1500), fontSize: 11))
        XCTAssertEqual(page.range.length, text.length)
    }

    func testTextDecodingAndBlankFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        for data in [Data("中文".utf8), try XCTUnwrap("中文".data(using: .utf16)), Data([0xd6, 0xd0, 0xce, 0xc4])] {
            try data.write(to: url)
            let text = try await ReaderFile.text(at: url)
            XCTAssertEqual(text as String, "中文")
        }
        try Data(" \n\t".utf8).write(to: url)
        do {
            _ = try await ReaderFile.text(at: url)
            XCTFail("空白文件不应进入阅读页")
        } catch CocoaError.fileReadInapplicableStringEncoding {}
    }

    func testPDFPageCountAndInvalidFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 320, height: 480))
        try renderer.writePDF(to: url) { context in
            context.beginPage()
            context.beginPage()
        }
        let pdf = try await ReaderFile.pdf(at: url)
        XCTAssertEqual(pdf.pageCount, 2)
        try Data().write(to: url, options: .atomic)
        do {
            _ = try await ReaderFile.pdf(at: url)
            XCTFail("损坏的 PDF 不应进入阅读页")
        } catch BookImportError.unableToReadPDF {}
    }

    func testEPUBStartsAtBodyLandmarkWithoutDroppingEarlierPages() throws {
        let publication = try Publication(json: [
            "metadata": ["title": "样书"],
            "readingOrder": [
                ["href": "title.xhtml", "type": "application/xhtml+xml"],
                ["href": "chapter.xhtml", "type": "application/xhtml+xml"]
            ],
            "landmarks": [["href": "chapter.xhtml#start", "rel": ["start"]]]
        ] as JSONValue)
        let start = try XCTUnwrap(ReadiumPublicationService().initialLocation(in: publication))
        XCTAssertEqual(start.href.string, "chapter.xhtml")
        XCTAssertEqual(start.locations.fragments, ["start"])
        XCTAssertEqual(publication.readingOrder.count, 2)
    }
}
