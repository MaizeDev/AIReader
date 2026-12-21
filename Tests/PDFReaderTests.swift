import PDFKit
import PencilKit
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

    func testInkFollowsPageAcrossZoomUndoReopenAndDeletion() throws {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 2))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        overlay.frame = CGRect(x: 0, y: 0, width: 306, height: 396)
        overlay.layoutIfNeeded()
        XCTAssertEqual(overlay.canvas.transform.a, 0.5, accuracy: 0.001)
        markup.canvasViewDrawingDidChange(overlay.canvas)
        XCTAssertFalse(markup.canUndo, "空白画布不应产生可撤销操作")
        XCTAssertEqual(overlay.canvas.drawingPolicy, .anyInput)
        let points = [10, 20, 30].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        overlay.canvas.drawing = PKDrawing(strokes: [stroke])
        markup.canvasViewDrawingDidChange(overlay.canvas)
        XCTAssertEqual(book.pdfInk.map(\.pageIndex), [2])
        markup.undo()
        XCTAssertTrue(book.pdfInk.isEmpty)
        XCTAssertTrue(overlay.canvas.drawing.strokes.isEmpty)
        XCTAssertTrue(markup.canRedo, "撤销后应允许重做")
        markup.redo()
        XCTAssertEqual(overlay.canvas.drawing.strokes.count, 1, "重做应恢复笔迹")
        let other = ModelContext(container)
        let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        let reopened = PDFMarkup()
        reopened.attach(to: view, book: restored)
        let copy = try XCTUnwrap(reopened.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        XCTAssertEqual(copy.canvas.drawing.strokes.count, 1, "重开应恢复笔迹")
        other.delete(restored)
        try other.save()
        XCTAssertEqual(try other.fetchCount(FetchDescriptor<PDFInk>()), 0)
    }
}
