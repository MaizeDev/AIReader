import XCTest
import UIKit
@testable import AIReader

@MainActor
final class ReaderPaginationTests: XCTestCase {
    private let layout = ReaderPagination.Layout(size: CGSize(width: 225, height: 146), fontSize: 22, spacing: 8)

    func testProgressClampsAtEndsAndIncludesLastPage() {
        XCTAssertEqual(ReaderProgressBar.target(at: -3, width: 300, count: 1001), 0)
        XCTAssertEqual(ReaderProgressBar.target(at: 150, width: 300, count: 1001), 500)
        XCTAssertEqual(ReaderProgressBar.target(at: 309, width: 300, count: 1001), 1000)
        XCTAssertEqual(ReaderProgressBar.target(at: 150, width: 300, count: 1), 0)
    }

    private func document(_ texts: [[String]]) -> DocumentIndex {
        let chapters = texts.enumerated().map { number, blocks in
            SourceChapter(title: "第\(number)章", locator: SourceLocator.txtChapter(number),
                          paragraphs: blocks.map { SourceTextBlock(text: $0, locator: "text") })
        }
        return DocumentIndex(document: SentenceSegmentationService().makeDocument(bookID: UUID(), chapters: chapters))
    }

    func testLongParagraphIsLosslessAndAnchorsSurviveReflow() async throws {
        let text = String(repeating: "月亮🌙和海面，cafe\u{301}。", count: 64)
        let index = document([[text]])
        let result = try await ReaderPagination.paginate(index, layout: layout)
        XCTAssertGreaterThan(result.pages.count, 2)
        let original = index.paragraphs[0].originalText as NSString
        let parts = result.pages.map { original.substring(with: $0.range(in: 0, length: original.length)) }
        XCTAssertEqual(parts.joined(), text)
        let larger = ReaderPagination.Layout(size: layout.size, fontSize: 28, spacing: 9)
        let reflowed = try await ReaderPagination.paginate(index, layout: larger)
        for (page, fragment) in result.pages.enumerated() {
            let anchor = TextAnchor(paragraph: 0, locator: fragment.start.locator)
            XCTAssertEqual(result.page(at: anchor), page)
            let newPage = reflowed.pages[reflowed.page(at: anchor)]
            XCTAssertLessThanOrEqual(newPage.start, anchor)
            XCTAssertGreaterThan(newPage.end, anchor)
        }
    }

    func testChaptersStartOnFreshPagesAndLegacyBookmarksUseParagraphStart() async throws {
        let result = try await ReaderPagination.paginate(document([["一。", "二。"], ["三。"]]), layout: layout)
        XCTAssertEqual(result.pages.count, 2)
        XCTAssertEqual(result.chapterPages[0], 0..<1)
        XCTAssertEqual(result.chapterPages[1], 1..<2)
        XCTAssertEqual(result.pages[1].start, TextAnchor(2))
        XCTAssertEqual(TextAnchor(paragraph: 1, locator: SourceLocator.txtParagraph(1)), TextAnchor(1))
        XCTAssertEqual(TextAnchor(paragraph: 1, locator: TextAnchor(0, offset: 5).locator), TextAnchor(1))
    }

    func testMultipleShortParagraphsFitTheRenderedPage() async throws {
        let index = document([Array(repeating: "短句。", count: 24)])
        let result = try await ReaderPagination.paginate(index, layout: layout)
        let view = UITextView(usingTextLayoutManager: false)
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.frame = CGRect(origin: .zero, size: layout.size)
        for page in result.pages {
            let text = index.paragraphs[page.start.paragraph...page.end.paragraph].map(\.originalText).joined(separator: "\n")
            view.attributedText = NSAttributedString(string: text, attributes: [
                .font: layout.font, .paragraphStyle: layout.style(continuation: false)
            ])
            view.layoutManager.ensureLayout(for: view.textContainer)
            XCTAssertLessThanOrEqual(view.layoutManager.usedRect(for: view.textContainer).maxY, layout.size.height)
        }
    }
}
