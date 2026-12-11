import XCTest

@testable import AIReader

final class PlainTextDocumentServiceTests: XCTestCase {
    func testOneLinePerParagraphIsKeptSeparate() {
        let text = """
        第一章 开端
        他在门口停了很久。
        风从走廊尽头吹过来。
        她抬起头，什么也没说。
        """

        let paragraphs = PlainTextDocumentService.paragraphs(from: text)

        XCTAssertEqual(paragraphs.count, 4)
        XCTAssertEqual(paragraphs[1], "他在门口停了很久。")
        XCTAssertEqual(paragraphs[3], "她抬起头，什么也没说。")
    }

    func testChineseLinesAreNeverJoinedWithSpaces() {
        // 空行分段的排版，段内换行合并时中文之间不得插入空格。
        let text = """
        这一行写到一半
        在下一行继续，中间不该出现空格。

        第二段若干
        也是硬换行
        """

        let paragraphs = PlainTextDocumentService.paragraphs(from: text)

        XCTAssertEqual(paragraphs, [
            "这一行写到一半在下一行继续，中间不该出现空格。",
            "第二段若干也是硬换行",
        ])
    }

    func testBlankLineSeparatedParagraphsAreMerged() {
        // 段内硬换行不会以句末标点收尾，因此判定为「空行分段、段内合并」。
        let text = """
        第一段的开头
        第一段的中间
        第一段的结尾。

        第二段的开头
        第二段的结尾。

        第三段只有一行。
        """

        let paragraphs = PlainTextDocumentService.paragraphs(from: text)

        XCTAssertEqual(paragraphs.count, 3)
        XCTAssertEqual(paragraphs[0], "第一段的开头第一段的中间第一段的结尾。")
        XCTAssertEqual(paragraphs[1], "第二段的开头第二段的结尾。")
        XCTAssertEqual(paragraphs[2], "第三段只有一行。")
    }

    func testChapterHeadingStaysWithItsParagraphWhenOneLinePerParagraph() {
        let text = """
        第一章 觉醒
        他在门口停了很久。

        第二章 初见
        第二天清早，他沿着河堤往东走。
        """

        let paragraphs = PlainTextDocumentService.paragraphs(from: text)

        XCTAssertEqual(paragraphs, [
            "第一章 觉醒",
            "他在门口停了很久。",
            "第二章 初见",
            "第二天清早，他沿着河堤往东走。",
        ])
    }

    func testEmptyTextProducesNoParagraphs() {
        XCTAssertTrue(PlainTextDocumentService.paragraphs(from: "\n\n   \n").isEmpty)
    }

    func testUTF8Decoding() {
        let text = "中文测试，包含标点。"
        let data = Data(text.utf8)
        XCTAssertEqual(PlainTextDocumentService.decodeText(data), text)
    }

    func testBig5IsPreferredOverGB18030Garbage() throws {
        // Big5 编码的「繁體中文測試」。
        let text = "繁體中文測試，這是一句常見的句子。"
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue)
        ))
        let data = try XCTUnwrap(text.data(using: encoding))

        let decoded = try XCTUnwrap(PlainTextDocumentService.decodeText(data))

        XCTAssertEqual(decoded, text)
    }

    func testDecodeQualityPenalizesReplacementCharacters() {
        let readable = PlainTextDocumentService.decodeQuality(of: "这是一个正常的中文段落，没有乱码。")
        let broken = PlainTextDocumentService.decodeQuality(of: "\u{FFFD}\u{FFFD}\u{FFFD}\u{FFFD}abc")
        XCTAssertGreaterThan(readable, broken)
    }
}
