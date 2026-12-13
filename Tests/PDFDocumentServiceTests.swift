import XCTest
import PDFKit

@testable import AIReader

final class PDFDocumentServiceTests: XCTestCase {
    func testLockedPDFIsRejectedInsteadOfBecomingAnEmptyDocument() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "LockedPDFTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "locked.pdf")

        let document = PDFDocument()
        let page = PDFPage(image: UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100)).image { _ in })!
        document.insert(page, at: 0)
        let options: [PDFDocumentWriteOption: Any] = [
            PDFDocumentWriteOption.ownerPasswordOption: "owner",
            PDFDocumentWriteOption.userPasswordOption: "secret",
        ]
        XCTAssertTrue(document.write(to: url, withOptions: options))

        XCTAssertThrowsError(try PDFDocumentService().document(at: url, bookID: UUID(), title: "locked")) { error in
            guard case PDFDocumentServiceError.passwordProtected = error else {
                return XCTFail("应明确拒绝受密码保护的 PDF，实际错误：\(error)")
            }
        }
    }

    func testLinesAreMergedIntoParagraphs() {
        let pageText = """
        他在门口停了很久，像是在等什么人。后来他终于
        推开门走了进去，屋里一点声音也没有。

        第二个段落从这里开始。
        """

        let paragraphs = PDFDocumentService.paragraphs(from: pageText)

        XCTAssertEqual(paragraphs.count, 2)
        XCTAssertEqual(paragraphs[0], "他在门口停了很久，像是在等什么人。后来他终于推开门走了进去，屋里一点声音也没有。")
        XCTAssertEqual(paragraphs[1], "第二个段落从这里开始。")
    }

    func testSentenceEndStartsNewParagraph() {
        let pageText = """
        第一句结束了。
        第二句是新的段落。
        """

        XCTAssertEqual(
            PDFDocumentService.paragraphs(from: pageText),
            ["第一句结束了。", "第二句是新的段落。"]
        )
    }

    func testEnglishHyphenationIsRepaired() {
        let pageText = """
        The processing-
        methods are stable.
        """

        XCTAssertEqual(
            PDFDocumentService.paragraphs(from: pageText),
            ["The processingmethods are stable."]
        )
    }

    func testEnglishWordsKeepSingleSpace() {
        let pageText = """
        Read the next
        line please.
        """

        XCTAssertEqual(PDFDocumentService.paragraphs(from: pageText), ["Read the next line please."])
    }

    func testTrailingShortHeadingEndsParagraph() {
        let pageText = """
        第一部分
        正文内容跟着走。
        """

        let paragraphs = PDFDocumentService.paragraphs(from: pageText)
        XCTAssertEqual(paragraphs, ["第一部分正文内容跟着走。"])
    }
}

final class PDFTextSearchTests: XCTestCase {
    func testFindsTextAcrossLineBreaks() {
        let page = "他在门口停了很久，像是\n在等什么人。"
        let range = PDFTextSearch.range(of: "像是在等什么人。", in: page)

        XCTAssertNotNil(range)
        let matched = (page as NSString).substring(with: try! XCTUnwrap(range))
        XCTAssertEqual(matched.replacingOccurrences(of: "\n", with: ""), "像是在等什么人。")
    }

    func testReturnsNilWhenTextIsMissing() {
        XCTAssertNil(PDFTextSearch.range(of: "找不到的句子", in: "这里只有别的文字"))
    }
}
