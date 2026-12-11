import XCTest

@testable import AIReader

final class BookDisplayMetadataTests: XCTestCase {
    func testSeriesBracketIsRemovedFromTitle() {
        XCTAssertEqual(
            BookDisplayMetadata.title(from: "卡拉马佐夫兄弟（中国翻译家译丛）"),
            "卡拉马佐夫兄弟"
        )
        XCTAssertEqual(
            BookDisplayMetadata.title(from: "活着 (余华作品系列)"),
            "活着"
        )
    }

    func testNonSeriesBracketIsKept() {
        XCTAssertEqual(BookDisplayMetadata.title(from: "三体（纪念版）"), "三体（纪念版）")
        XCTAssertEqual(BookDisplayMetadata.title(from: "The Lord of the Rings"), "The Lord of the Rings")
    }

    func testAuthorTakesFirstAuthorAndStripsRoles() {
        XCTAssertEqual(
            BookDisplayMetadata.author(from: "（俄）陀思妥耶夫斯基著 耿济之译"),
            "陀思妥耶夫斯基"
        )
        XCTAssertEqual(
            BookDisplayMetadata.author(from: "曹雪芹、高鹗 著"),
            "曹雪芹"
        )
        XCTAssertEqual(
            BookDisplayMetadata.author(from: "[英] 乔治·奥威尔 著"),
            "乔治·奥威尔"
        )
        XCTAssertEqual(BookDisplayMetadata.author(from: ""), "")
    }

    func testAuthorWithoutChinesePattern() {
        XCTAssertEqual(BookDisplayMetadata.author(from: "Frank Herbert"), "Frank Herbert")
        XCTAssertEqual(BookDisplayMetadata.author(from: "Ursula K. Le Guin"), "Ursula K. Le Guin")
    }
}

final class SourceLocatorTests: XCTestCase {
    func testPDFPageNumberParsing() {
        XCTAssertEqual(SourceLocator.pdfPageNumber(from: "pdf://page/12"), 12)
        XCTAssertEqual(SourceLocator.pdfPageNumber(from: "pdf://page/7/paragraph/3"), 7)
        XCTAssertNil(SourceLocator.pdfPageNumber(from: "txt://paragraph/3"))
        XCTAssertNil(SourceLocator.pdfPageNumber(from: "pdf://page/"))
    }

    func testLocatorConstructionRoundTrips() {
        XCTAssertEqual(SourceLocator.pdfPageNumber(from: SourceLocator.pdfPage(42)), 42)
        XCTAssertEqual(SourceLocator.pdfParagraph(page: 3, paragraph: 1), "pdf://page/3/paragraph/1")
    }
}

final class TextLineJoinerTests: XCTestCase {
    func testCJKLinesAreJoinedWithoutSpace() {
        XCTAssertEqual(TextLineJoiner.join("你好", "世界"), "你好世界")
    }

    func testLatinLinesAreJoinedWithSpace() {
        XCTAssertEqual(TextLineJoiner.join("hello", "world"), "hello world")
    }

    func testHyphenatedLineBreakIsRepaired() {
        XCTAssertEqual(TextLineJoiner.join("informa-", "tion"), "information")
    }

    func testParagraphEndDetection() {
        XCTAssertTrue(TextLineJoiner.endsParagraph("结束。"))
        XCTAssertTrue(TextLineJoiner.endsParagraph("Done!"))
        XCTAssertFalse(TextLineJoiner.endsParagraph("还没结束"))
    }
}
