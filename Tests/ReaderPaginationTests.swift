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

    func testProgressNamesEPUBPositionsSeparatelyFromPages() {
        XCTAssertEqual(ReaderProgressBar.label(for: 2, count: 12, isPosition: true), "位置 3 / 12")
        XCTAssertEqual(ReaderProgressBar.label(for: 2, count: 12, isPosition: false), "第 3 页，共 12 页")
    }

    private func document(_ texts: [[String]]) -> DocumentIndex {
        let chapters = texts.enumerated().map { number, blocks in
            SourceChapter(title: "第\(number)章", locator: SourceLocator.txtChapter(number),
                          paragraphs: blocks.map { SourceTextBlock(text: $0, locator: "text") })
        }
        return DocumentIndex(document: SentenceSegmentationService().makeDocument(bookID: UUID(), chapters: chapters))
    }

    func testSelectionAccountsForContinuationEmojiAndInsertedNewline() {
        let index = document([["甲乙🌙丙", "丁戊"]])
        let page = ReaderPagination.Page(chapter: 0, start: TextAnchor(0, offset: 2), end: TextAnchor(1, offset: 2))
        XCTAssertEqual(page.selection(NSRange(location: 0, length: 5), in: index),
                       TextAnchor(0, offset: 2)..<TextAnchor(1, offset: 1))
        XCTAssertNil(page.selection(NSRange(location: 3, length: 1), in: index))
        XCTAssertNil(page.selection(NSRange(location: NSNotFound, length: 1), in: index))
        XCTAssertNil(page.selection(NSRange(location: 1, length: 6), in: index))
        XCTAssertNil(page.selection(NSRange(location: Int.max - 1, length: 3), in: index))
    }

    func testSelectionRefusesPartialComposedCharacters() {
        let index = document([["👩🏻‍🚀研究 e\u{301}。"]])
        let length = index.paragraphs[0].originalText.utf16.count
        let page = ReaderPagination.Page(chapter: 0, start: TextAnchor(0), end: TextAnchor(0, offset: length))
        XCTAssertNil(page.selection(NSRange(location: 0, length: 1), in: index))
        XCTAssertNil(page.selection(NSRange(location: 2, length: 2), in: index))
        XCTAssertNotNil(page.selection(NSRange(location: 0, length: "👩🏻‍🚀".utf16.count), in: index))
    }

    func testMarksRoundTripAndDeletionIsIsolatedByBook() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try ReaderHighlightStore(bookID: UUID(), directory: directory)
        let other = try ReaderHighlightStore(bookID: UUID(), directory: directory)
        let marks = [ReaderHighlight(excerpt: "甲", location: .text(TextAnchor(0)..<TextAnchor(1))),
                     ReaderHighlight(excerpt: "乙", location: .pdf(page: 5, lines: [CGRect(x: 1, y: 2, width: 3, height: 4)])),
                     ReaderHighlight(excerpt: "丙", location: .epub(locator: "{\"href\":\"a.xhtml\"}"))]
        try first.save(marks)
        try other.save([marks[0]])
        XCTAssertEqual(try first.load(), marks)
        try first.save([])
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
        XCTAssertEqual(try other.load(), [marks[0]])
        try Data("broken".utf8).write(to: other.url)
        XCTAssertThrowsError(try other.load())
    }

    func testMalformedMarksAreRejectedWithoutOverwritingTheOriginal() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try ReaderHighlightStore(bookID: UUID(), directory: folder)
        let valid = ReaderHighlight(excerpt: "甲", location: .text(TextAnchor(0)..<TextAnchor(1)))
        let rect = CGRect(x: 1, y: 2, width: 3, height: 4)
        for invalid in [[valid, valid],
                        [ReaderHighlight(excerpt: "乙", location: .pdf(page: -1, lines: [rect]))],
                        [ReaderHighlight(excerpt: "乙", location: .pdf(page: 0, lines: [.zero]))],
                        [ReaderHighlight(excerpt: "乙", location: .text(TextAnchor(0)..<TextAnchor(0)))]] {
            let bytes = try JSONEncoder().encode(invalid)
            try bytes.write(to: store.url)
            XCTAssertThrowsError(try store.load())
            XCTAssertEqual(try Data(contentsOf: store.url), bytes)
            try store.save([valid])
            XCTAssertThrowsError(try store.save(invalid))
            XCTAssertEqual(try store.load(), [valid])
        }
    }

    func testDeletingAnEmptyMarkListDoesNotRemoveAnUnexpectedDirectory() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try ReaderHighlightStore(bookID: UUID(), directory: folder)
        try FileManager.default.createDirectory(at: store.url, withIntermediateDirectories: true)
        let other = store.url.appending(path: "other.txt")
        try Data("保留".utf8).write(to: other)
        XCTAssertThrowsError(try store.save([]))
        XCTAssertEqual(try Data(contentsOf: other), Data("保留".utf8))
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

    func testChapterHeadingUsesOriginalRunWithoutAnExtraLineOrIndent() async throws {
        let heading = "第0章"
        let index = document([[heading, "港口雾气很重。", "“潮水涨了！”"]])
        let layout = ReaderPagination.Layout(size: CGSize(width: 345, height: 603), fontSize: 22, spacing: 8)
        let pagination = try await ReaderPagination.paginate(index, layout: layout)
        let page = try XCTUnwrap(pagination.pages.first)
        let text = page.attributedText(in: index, layout: layout, theme: .paper)
        XCTAssertEqual(text.string, "第0章\n港口雾气很重。\n“潮水涨了！”")
        let title = try XCTUnwrap(text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        let font = try XCTUnwrap(text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        let body = try XCTUnwrap(text.attribute(.paragraphStyle, at: 4, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertGreaterThan(font.pointSize, layout.fontSize)
        XCTAssertEqual(title.firstLineHeadIndent, 0)
        XCTAssertGreaterThan(title.paragraphSpacing, body.paragraphSpacing)
        XCTAssertGreaterThan(body.paragraphSpacing, 0)
        XCTAssertEqual(body.firstLineHeadIndent, 44)
        XCTAssertNotEqual(body.alignment, .justified)
        let first = try XCTUnwrap(page.selection(NSRange(location: 4, length: 2), in: index))
        XCTAssertEqual(first.lowerBound, TextAnchor(1))
    }

    func testNoIsolatedOpeningOrClosingLineWhenWholeParagraphFitsNextPage() async throws {
        let wrap = ReaderPagination.Layout(size: CGSize(width: 222, height: 151), fontSize: 22, spacing: 8, indent: false)
        let index = document([["甲。", "乙。", "丙。", String(repeating: "海", count: 16)]])
        let result = try await ReaderPagination.paginate(index, layout: wrap)
        XCTAssertEqual(result.pages.map(\.start), [TextAnchor(0), TextAnchor(3)])
    }

    func testTextKitRendersEveryGlyphWithinPageIncludingReflowAndHighlights() async throws {
        let blocks = ["第0章", "“几点了？”", "“06:45。”", "一二三四五六七八九十。", "ABC 09 88.5% （船）……潮水？！”",
                      "𠀀👩🏻‍🚀您好！cafe\u{301}。", String(repeating: "雾里有光。", count: 35),
                      String(repeating: "aTokenWithNoSpace", count: 8), "“回家。”", "潮水退到石阶下，海边有一行脚印。"]
        let index = document([blocks + blocks + blocks])
        let layouts = [layout,
                       .init(size: .init(width: 345, height: 603), fontSize: 22, spacing: 8),
                       .init(size: .init(width: 303, height: 491), fontSize: 35.2, spacing: 20, bold: true),
                       .init(size: .init(width: 696, height: 216), fontSize: 24.2, spacing: 9, serif: true),
                       .init(size: .init(width: 384, height: 685), fontSize: 17.6, spacing: 4, indent: false),
                       .init(size: .init(width: 327, height: 603), fontSize: 57, spacing: 12, serif: true)]
        let mark = ReaderHighlight(excerpt: "选区", location: .text(TextAnchor(1)..<TextAnchor(7, offset: 3)))
        let view = UITextView(usingTextLayoutManager: false)
        view.isScrollEnabled = false
        view.isEditable = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        for layout in layouts {
            let pagination = try await ReaderPagination.paginate(index, layout: layout)
            var parts = Array(repeating: "", count: index.paragraphs.count)
            // 故意给更大的测量高度，避免禁滚容器用零高片段掩盖越界的末行。
            view.frame = CGRect(origin: .zero, size: CGSize(width: layout.size.width, height: 2400))
            for (number, page) in pagination.pages.enumerated() {
                let text = page.attributedText(in: index, layout: layout, theme: .paper,
                                               highlights: [mark], active: index.sentences.first?.id)
                view.attributedText = text
                view.layoutIfNeeded()
                let manager = view.layoutManager
                manager.ensureLayout(for: view.textContainer)
                let range = manager.glyphRange(for: view.textContainer)
                let visible = manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
                XCTAssertEqual(visible, NSRange(location: 0, length: text.length))
                let last = manager.lineFragmentUsedRect(forGlyphAt: NSMaxRange(range) - 1, effectiveRange: nil)
                XCTAssertGreaterThan(last.height, 0)
                XCTAssertLessThanOrEqual(last.maxY, layout.size.height + 0.01, "页 \(number)，\(layout)")
                var runs: [String] = []
                for id in page.start.paragraph...page.end.paragraph {
                    let source = index.paragraphs[id].originalText as NSString
                    let part = page.range(in: id, length: source.length)
                    XCTAssertEqual(source.rangeOfComposedCharacterSequences(for: part), part)
                    let fragment = source.substring(with: part)
                    parts[id] += fragment
                    runs.append(fragment)
                }
                XCTAssertEqual(text.string, runs.joined(separator: "\n"))
                if page.start.offset > 0 {
                    let style = try XCTUnwrap(text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
                    XCTAssertEqual(style.firstLineHeadIndent, 0)
                }
            }
            XCTAssertEqual(parts, index.paragraphs.map(\.originalText))
        }
    }
}
