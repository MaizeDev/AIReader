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

    private func overlays(_ reader: Reader) throws -> [PDFInkOverlay] {
        let page = try XCTUnwrap(reader.pdf.page(at: 1))
        return [reader.overlay, try XCTUnwrap(reader.markup.pdfView(reader.view, overlayViewFor: page) as? PDFInkOverlay)]
    }

    private func assertDrawings(_ expected: [PKDrawing], reader: Reader, overlays: [PDFInkOverlay],
                                persisted: Bool = false,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        for index in expected.indices {
            assertDrawing(overlays[index].canvas.drawing, equals: expected[index],
                          message: "画布页 \(index)", file: file, line: line)
        }
        if persisted {
            // 每步核画布，关键检查点再用独立上下文核持久状态，避免反复重建PDF覆盖层。
            try autoreleasepool {
                let context = ModelContext(reader.container)
                let book = try XCTUnwrap(context.fetch(FetchDescriptor<Book>()).first)
                for index in expected.indices {
                    let data = book.pdfInk.first { $0.pageIndex == index }?.data
                    let saved = try data.map { try PKDrawing(data: $0) } ?? PKDrawing()
                    assertDrawing(saved, equals: expected[index], message: "独立上下文已保存页 \(index)",
                                  file: file, line: line)
                }
            }
        }
    }

    private func assertDrawing(_ actual: PKDrawing, equals expected: PKDrawing, message: String,
                               file: StaticString, line: UInt) {
        // PencilKit重建的零笔画绘图可能带不同标识；空白语义只由是否有笔画决定。
        if expected.strokes.isEmpty {
            XCTAssertTrue(actual.strokes.isEmpty, message, file: file, line: line)
        } else {
            XCTAssertEqual(actual, expected, message, file: file, line: line)
        }
    }

    func testSavedHistoryLimitAt49And50And51Edits() throws {
        for count in [49, 50, 51] {
            let reader = try reader()
            let pages = try overlays(reader)
            var states = [pages.map { $0.canvas.drawing }]
            for edit in 0..<count {
                appendStroke(to: pages[edit % 2], markup: reader.markup)
                reader.markup.flush()
                states.append(pages.map { $0.canvas.drawing })
            }
            let retained = min(count, 50)
            for step in 1...retained {
                XCTAssertTrue(reader.markup.canUndo)
                reader.markup.undo()
                try assertDrawings(states[count - step], reader: reader, overlays: pages)
            }
            XCTAssertFalse(reader.markup.canUndo, "已保存历史最多保留50步")
            reader.markup.undo()
            try assertDrawings(states[count - retained], reader: reader, overlays: pages, persisted: true)
            for step in 1...retained {
                reader.markup.redo()
                try assertDrawings(states[count - retained + step], reader: reader, overlays: pages)
            }
            XCTAssertFalse(reader.markup.canRedo)
            try assertDrawings(states[count], reader: reader, overlays: pages, persisted: true)
            reader.markup.endEditing()
        }
    }

    private func assertFailedBatchRecovery(count: Int, acrossPages: Bool, hasSavedInk: Bool,
                                           attemptsUndo: Bool = false) throws {
        enum SaveError: Error { case expected }
        let reader = try reader()
        let pages = try overlays(reader)
        if hasSavedInk {
            for page in pages { appendStroke(to: page, markup: reader.markup, yOffset: 100) }
            reader.markup.flush()
        }
        var states = [pages.map { $0.canvas.drawing }]
        for edit in 0..<count {
            // 跨页时仅第一笔写A页，其余全写B页，防止丢失首笔被同页后续快照掩盖。
            let page = acrossPages && edit > 0 ? 1 : 0
            appendStroke(to: pages[page], markup: reader.markup,
                         deliversCallback: !(attemptsUndo && edit == count - 1))
            states.append(pages.map { $0.canvas.drawing })
        }
        reader.markup.saveContext = { _ in throw SaveError.expected }
        if attemptsUndo { reader.markup.undo() } else { reader.markup.flush() }
        XCTAssertTrue(reader.markup.saveFailed)
        try assertDrawings(states[0], reader: reader, overlays: pages, persisted: true)
        XCTAssertTrue(reader.markup.canRedo)
        // 再次失败不能消耗最早一条重做，或把中间笔迹留到下一次保存。
        reader.markup.redo()
        try assertDrawings(states[0], reader: reader, overlays: pages, persisted: true)
        reader.markup.saveContext = nil
        reader.markup.redo()
        try assertDrawings(states[1], reader: reader, overlays: pages, persisted: true)
        reader.markup.undo()
        try assertDrawings(states[0], reader: reader, overlays: pages, persisted: true)
        reader.markup.redo()
        for edit in 2...count {
            reader.markup.redo()
            try assertDrawings(states[edit], reader: reader, overlays: pages)
        }
        XCTAssertFalse(reader.markup.canRedo, "全部未保存编辑均应可按原页恢复")
        try assertDrawings(states[count], reader: reader, overlays: pages, persisted: true)
        // 重做本身成功保存，随后撤销仍受50步上限约束。
        for step in 1...min(count, 50) {
            reader.markup.undo()
            try assertDrawings(states[count - step], reader: reader, overlays: pages)
        }
        if count >= 50 {
            XCTAssertFalse(reader.markup.canUndo)
            reader.markup.undo()
            try assertDrawings(states[count - 50], reader: reader, overlays: pages, persisted: true)
        } else {
            try assertDrawings(states[0], reader: reader, overlays: pages, persisted: true)
        }
        reader.markup.endEditing()
    }

    func testFailed49And50EditBatchesRestoreSavedBaseline() throws {
        for count in [49, 50] {
            for acrossPages in [false, true] {
                try assertFailedBatchRecovery(count: count, acrossPages: acrossPages, hasSavedInk: true)
            }
        }
    }

    func testFailed51EditBatchOnOnePageCanRedoAndUndoFromPersistentBaseline() throws {
        for hasSavedInk in [false, true] {
            try assertFailedBatchRecovery(count: 51, acrossPages: false, hasSavedInk: hasSavedInk)
        }
    }

    func testFailed51EditBatchAcrossPagesRetainsFirstPageEdit() throws {
        for hasSavedInk in [false, true] {
            try assertFailedBatchRecovery(count: 51, acrossPages: true, hasSavedInk: hasSavedInk)
        }
    }

    func testFailedUndoOf51PendingEditsIncludesDelayedLastStrokeAcrossPages() throws {
        try assertFailedBatchRecovery(count: 51, acrossPages: true, hasSavedInk: true, attemptsUndo: true)
    }
}
