import PDFKit
import PencilKit
import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class PDFMarkupHistoryTests: XCTestCase {
    private struct Reader {
        let container: ModelContainer
        let book: Book
        let pdf: PDFDocument
        let view: PDFView
        let markup: PDFMarkup
        let overlay: PDFInkOverlay
    }

    private func reader() throws -> Reader {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "末笔回调测试", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        try container.mainContext.save()
        let pdf = PDFDocument()
        for index in 0..<2 {
            let page = PDFPage()
            page.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
            pdf.insert(page, at: index)
        }
        let view = PDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let page = try XCTUnwrap(pdf.page(at: 0))
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        return Reader(container: container, book: book, pdf: pdf, view: view, markup: markup, overlay: overlay)
    }

    private func appendStroke(to overlay: PDFInkOverlay, markup: PDFMarkup,
                              deliversCallback: Bool = true, yOffset: CGFloat = 0) {
        let y = CGFloat(10 + overlay.canvas.drawing.strokes.count * 10) + yOffset
        let points = [10.0, 20.0].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: x / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        // 单独控制回调时机，避免测试依赖 PencilKit 的异步调度。
        overlay.canvas.delegate = nil
        overlay.canvas.drawing = PKDrawing(strokes: overlay.canvas.drawing.strokes + [stroke])
        overlay.canvas.delegate = markup
        if deliversCallback { markup.canvasViewDrawingDidChange(overlay.canvas) }
    }

    private func reopenedDrawing(_ reader: Reader, at index: Int = 0) throws -> PKDrawing {
        let context = ModelContext(reader.container)
        let book = try XCTUnwrap(context.fetch(FetchDescriptor<Book>()).first)
        let markup = PDFMarkup()
        let view = PDFView()
        markup.attach(to: view, book: book)
        let page = try XCTUnwrap(reader.pdf.page(at: index))
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        return overlay.canvas.drawing
    }

    func testUndoCapturesLastStrokeBeforeCallbackAndRedoRestoresIt() throws {
        let reader = try reader()
        appendStroke(to: reader.overlay, markup: reader.markup)
        let first = reader.overlay.canvas.drawing
        appendStroke(to: reader.overlay, markup: reader.markup, deliversCallback: false)
        let both = reader.overlay.canvas.drawing

        reader.markup.undo()
        XCTAssertEqual(reader.overlay.canvas.drawing, first, "只撤销尚未回调的末笔")
        XCTAssertEqual(try reopenedDrawing(reader), first)
        reader.markup.canvasViewDrawingDidChange(reader.overlay.canvas) // 迟到通知读取当前画布。
        reader.markup.redo()
        XCTAssertEqual(reader.overlay.canvas.drawing, both)
        reader.markup.endEditing()
        XCTAssertEqual(try reopenedDrawing(reader), both)
        XCTAssertFalse(reader.markup.canRedo)
        reader.markup.undo()
        reader.markup.undo()
        XCTAssertTrue(reader.overlay.canvas.drawing.strokes.isEmpty)
        XCTAssertFalse(reader.markup.canUndo, "迟到通知不得重复登记编辑")
    }

    func testUndoCapturesDelayedStrokeOnAnotherPage() throws {
        let reader = try reader()
        appendStroke(to: reader.overlay, markup: reader.markup)
        reader.markup.flush()
        let first = reader.overlay.canvas.drawing
        let page = try XCTUnwrap(reader.pdf.page(at: 1))
        let second = try XCTUnwrap(reader.markup.pdfView(reader.view, overlayViewFor: page) as? PDFInkOverlay)
        appendStroke(to: second, markup: reader.markup, deliversCallback: false)
        let last = second.canvas.drawing

        reader.markup.undo()
        XCTAssertEqual(reader.overlay.canvas.drawing, first)
        XCTAssertTrue(second.canvas.drawing.strokes.isEmpty)
        reader.markup.redo()
        XCTAssertEqual(reader.overlay.canvas.drawing, first)
        XCTAssertEqual(second.canvas.drawing, last)
        XCTAssertEqual(try reopenedDrawing(reader), first)
        XCTAssertEqual(try reopenedDrawing(reader, at: 1), last)
    }

    func testFailedUndoCanRedoAllPendingStrokesIncludingDelayedLastStroke() throws {
        enum SaveError: Error { case expected }
        let reader = try reader()
        appendStroke(to: reader.overlay, markup: reader.markup)
        reader.markup.flush()
        let saved = reader.overlay.canvas.drawing
        appendStroke(to: reader.overlay, markup: reader.markup)
        let second = reader.overlay.canvas.drawing
        appendStroke(to: reader.overlay, markup: reader.markup, deliversCallback: false)
        let third = reader.overlay.canvas.drawing
        reader.markup.saveContext = { _ in throw SaveError.expected }

        reader.markup.undo()
        XCTAssertTrue(reader.markup.saveFailed)
        XCTAssertEqual(reader.overlay.canvas.drawing, saved)
        XCTAssertEqual(try reopenedDrawing(reader), saved)
        reader.markup.saveContext = nil
        reader.markup.redo()
        XCTAssertEqual(reader.overlay.canvas.drawing, second)
        reader.markup.redo()
        XCTAssertEqual(reader.overlay.canvas.drawing, third)
        XCTAssertEqual(try reopenedDrawing(reader), third)
        XCTAssertFalse(reader.markup.canRedo)
    }

    func testRedoPreservesNewDelayedStrokeAndDiscardsOldBranch() throws {
        let reader = try reader()
        appendStroke(to: reader.overlay, markup: reader.markup)
        reader.markup.flush()
        appendStroke(to: reader.overlay, markup: reader.markup)
        reader.markup.flush()
        let oldBranch = reader.overlay.canvas.drawing
        reader.markup.undo()
        XCTAssertTrue(reader.markup.canRedo)
        appendStroke(to: reader.overlay, markup: reader.markup, deliversCallback: false, yOffset: 50)
        let replacement = reader.overlay.canvas.drawing
        XCTAssertNotEqual(replacement, oldBranch)

        reader.markup.redo()
        XCTAssertEqual(reader.overlay.canvas.drawing, replacement, "新笔迹应取代旧重做分支")
        XCTAssertFalse(reader.markup.canRedo)
        reader.markup.endEditing()
        XCTAssertEqual(try reopenedDrawing(reader), replacement)
        reader.markup.undo()
        XCTAssertEqual(reader.overlay.canvas.drawing.strokes.count, 1)
    }
}
