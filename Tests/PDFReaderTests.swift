import PDFKit
import XCTest
import SwiftData

@testable import AIReader

@MainActor
final class PDFReaderTests: XCTestCase {
    private func document() throws -> PDFDocument {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let data = renderer.pdfData { context in
            for number in 1...5 {
                context.beginPage()
                ("Page \(number)" as NSString).draw(at: CGPoint(x: 50, y: 50), withAttributes: nil)
            }
        }
        return try XCTUnwrap(PDFDocument(data: data))
    }

    func testVerticalLayoutFillsWidthAndHidesIndicators() throws {
        let pdf = try document()
        let view = ContinuousPDFView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        view.display(pdf)
        view.layoutIfNeeded()
        XCTAssertEqual(view.displayMode, .singlePageContinuous)
        XCTAssertEqual(view.displayDirection, .vertical)
        let first = try XCTUnwrap(pdf.page(at: 0))
        let rect = view.convert(first.bounds(for: .cropBox), from: first)
        XCTAssertEqual(rect.width, view.bounds.width, accuracy: 1)
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? UIScrollView }.first)
        XCTAssertFalse(scroll.showsHorizontalScrollIndicator)
        XCTAssertFalse(scroll.showsVerticalScrollIndicator)
    }

    func testNestedChaptersKeepTheirPageNumbers() throws {
        let pdf = try document()
        XCTAssertTrue(PDFChapter.chapters(in: pdf).isEmpty)
        let root = PDFOutline()
        pdf.outlineRoot = root
        let chapter = PDFOutline()
        chapter.label = "第一章"
        chapter.destination = PDFDestination(page: try XCTUnwrap(pdf.page(at: 1)), at: .zero)
        root.insertChild(chapter, at: 0)
        let section = PDFOutline()
        section.label = "小节"
        section.action = PDFActionGoTo(destination: PDFDestination(page: try XCTUnwrap(pdf.page(at: 3)), at: .zero))
        chapter.insertChild(section, at: 0)
        let items = PDFChapter.chapters(in: pdf)
        XCTAssertEqual(items.map(\.title), ["第一章", "小节"])
        XCTAssertEqual(items.map(\.pageIndex), [1, 3])
        XCTAssertEqual(items.map(\.depth), [0, 1])
    }

    func testBookmarksPersistPerBookAndToggleOff() throws {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        book.toggleBookmark(at: 4)
        book.toggleBookmark(at: 0)
        book.toggleBookmark(at: 4)
        try context.save()
        let other = ModelContext(container)
        let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        XCTAssertTrue(restored.hasBookmark(at: 0))
        XCTAssertFalse(restored.hasBookmark(at: 4))
    }

    func testSearchReturnsSelectableRangeOnMatchingPage() async throws {
        let pdf = try document()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(pdf.write(to: url))
        let search = PDFSearch()
        let missing = await search.match(on: 0, query: "page 3", url: url)
        XCTAssertNil(missing)
        let result = await search.match(on: 2, query: "page 3", url: url)
        let match = try XCTUnwrap(result)
        XCTAssertEqual(pdf.page(at: match.page)?.selection(for: match.range)?.string, "Page 3")
    }
}
