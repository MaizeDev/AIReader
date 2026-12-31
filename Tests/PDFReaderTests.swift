import PDFKit
import PencilKit
import XCTest
import SwiftData

@testable import AIReader

private final class SaveCounter {
    var count = 0
}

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
        XCTAssertTrue(view.displaysPageBreaks)
        XCTAssertEqual(view.backgroundColor, .black)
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

    private func inkDrawing() -> PKDrawing {
        let points = [10, 20].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        return PKDrawing(strokes: [stroke])
    }

    func testPageExitEditingExitAndTeardownCaptureDrawingBeforeDelegateCallback() throws {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        try container.mainContext.save()
        let pdf = try document()
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let stroke = try XCTUnwrap(inkDrawing().strokes.first)

        for (count, index) in [3, 0, 2].enumerated() {
            markup.isEditing = true
            let page = try XCTUnwrap(pdf.page(at: index))
            let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
            // 模拟画布已经更新、最后一次 drawingDidChange 尚未送达。
            overlay.canvas.delegate = nil
            overlay.canvas.drawing = PKDrawing(strokes: Array(repeating: stroke, count: count + 1))
            overlay.canvas.delegate = markup
            switch count {
            case 0: markup.pdfView(view, willEndDisplayingOverlayView: overlay, for: page)
            case 1: markup.endEditing()
            default: markup.flush() // dismantleUIView
            }

            let other = ModelContext(container)
            let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
            let reopened = PDFMarkup()
            let reader = ContinuousPDFView()
            reopened.attach(to: reader, book: restored)
            let copy = try XCTUnwrap(reopened.pdfView(reader, overlayViewFor: page) as? PDFInkOverlay)
            XCTAssertEqual(copy.canvas.drawing.strokes.count, count + 1, "第 \(index + 1) 页应立即保存最后一笔")
            XCTAssertEqual(restored.pdfInk.count, count + 1)
        }
    }

    func testFailedBatchDoesNotUndoRolledBackInkAndCanRedoOnOriginalPages() throws {
        enum SaveError: Error { case expected }
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        try container.mainContext.save()
        let pdf = try document()
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let first = try XCTUnwrap(pdf.page(at: 0))
        let second = try XCTUnwrap(pdf.page(at: 1))
        let a = try XCTUnwrap(markup.pdfView(view, overlayViewFor: first) as? PDFInkOverlay)
        let b = try XCTUnwrap(markup.pdfView(view, overlayViewFor: second) as? PDFInkOverlay)
        for overlay in [a, b, a] {
            overlay.canvas.drawing = PKDrawing(strokes: overlay.canvas.drawing.strokes + inkDrawing().strokes)
            markup.canvasViewDrawingDidChange(overlay.canvas)
        }
        markup.saveContext = { _ in throw SaveError.expected }
        markup.pdfView(view, willEndDisplayingOverlayView: a, for: first)
        XCTAssertTrue(markup.saveFailed)
        XCTAssertTrue(book.pdfInk.isEmpty)
        XCTAssertFalse(markup.canUndo)
        XCTAssertTrue(markup.canRedo)
        markup.redo() // 重试仍失败时，不能消耗重做记录。
        XCTAssertTrue(book.pdfInk.isEmpty)
        markup.saveContext = nil
        markup.undo()
        XCTAssertTrue(book.pdfInk.isEmpty, "撤销不能把已回滚的中间笔迹重新写入空白页")
        let replacement = try XCTUnwrap(markup.pdfView(view, overlayViewFor: first) as? PDFInkOverlay)
        for _ in 0..<3 { markup.redo() }
        XCTAssertEqual(replacement.canvas.drawing.strokes.count, 2)
        XCTAssertEqual(b.canvas.drawing.strokes.count, 1)
        let other = ModelContext(container)
        let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        let pages = restored.pdfInk.sorted { $0.pageIndex < $1.pageIndex }
        XCTAssertEqual(pages.map(\.pageIndex), [0, 1])
        XCTAssertEqual(try pages.map { try PKDrawing(data: $0.data).strokes.count }, [2, 1])
    }

    func testReplacedOverlayCannotOverwriteNewerInkOnSamePage() throws {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 3))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let old = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        old.canvas.delegate = nil
        old.canvas.drawing = inkDrawing()
        let current = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        XCTAssertEqual(current.canvas.drawing.strokes.count, 1)
        current.canvas.drawing = PKDrawing(strokes: old.canvas.drawing.strokes + inkDrawing().strokes)
        markup.canvasViewDrawingDidChange(current.canvas)
        old.canvas.drawing = inkDrawing()
        markup.canvasViewDrawingDidChange(old.canvas)
        markup.pdfView(view, willEndDisplayingOverlayView: old, for: page)
        let other = ModelContext(container)
        let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(restored.pdfInk.map(\.pageIndex), [3])
        XCTAssertEqual(try PKDrawing(data: XCTUnwrap(restored.pdfInk.first?.data)).strokes.count, 2)
    }

    func testDeletingEmptyStrokeRemovesInkFromBookRelationship() throws {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        let drawing = inkDrawing()
        overlay.setDrawing(drawing)
        let ink = PDFInk(pageIndex: 0, data: drawing.dataRepresentation())
        book.pdfInk.append(ink)
        try context.save()

        overlay.canvas.drawing = PKDrawing()
        markup.canvasViewDrawingDidChange(overlay.canvas)

        XCTAssertTrue(book.pdfInk.isEmpty, "空笔迹删除后关系数组中不应残留模型")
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

    func testRepeatedSearchSelectsReaderPagesAndPreservesInk() async throws {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        let pdf = try document()
        let view = ContinuousPDFView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        view.display(pdf)
        view.layoutIfNeeded()

        for index in [3, 1] {
            let state = PDFSearchState()
            state.query = "page \(index + 1)"
            await state.find(pageCount: pdf.pageCount, debounce: .zero) { page, query, limit in
                PDFSearch.scan((pdf.page(at: page)?.string ?? "") as NSString, on: page, query: query, limit: limit)
            }
            state.choose(try XCTUnwrap(state.results.first))
            let match = try XCTUnwrap(state.selection)
            XCTAssertTrue(view.select(match, animate: false))
            let page = try XCTUnwrap(pdf.page(at: index))
            XCTAssertTrue(view.currentSelection?.pages.first === page)
            XCTAssertEqual(view.currentSelection?.string, "Page \(index + 1)")
            if index == 3 {
                markup.isEditing = true
                let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
                overlay.canvas.drawing = inkDrawing()
                markup.canvasViewDrawingDidChange(overlay.canvas)
                markup.endEditing()
            }
        }
        let other = ModelContext(container)
        let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(restored.pdfInk.map(\.pageIndex), [3])
        let data = try XCTUnwrap(restored.pdfInk.first?.data)
        XCTAssertEqual(try PKDrawing(data: data).strokes.count, 1)
    }

    func testSearchReturnsEveryOccurrenceOnSamePage() async throws {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let data = renderer.pdfData { context in
            context.beginPage()
            ("echo one echo two echo three" as NSString).draw(at: CGPoint(x: 50, y: 50), withAttributes: nil)
        }
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(pdf.write(to: url))

        let search = PDFSearch()
        let page = await search.matches(on: 0, query: "echo", url: url, limit: 3)
        XCTAssertFalse(page.hasMore)
        let matches = page.matches
        XCTAssertEqual(matches.count, 3, "同一页多处匹配都应列出")
        XCTAssertEqual(matches.map(\.occurrence), [0, 1, 2])
        XCTAssertEqual(Set(matches.map(\.id)).count, 3, "每条匹配的 id 应唯一")
        let limited = await search.matches(on: 0, query: "echo", url: url, limit: 2)
        XCTAssertTrue(limited.hasMore)
        XCTAssertEqual(limited.matches.map(\.range), matches.prefix(2).map(\.range))
        for match in limited.matches {
            XCTAssertEqual(pdf.page(at: match.page)?.selection(for: match.range)?.string, "echo")
        }
    }

    func testFailedInkSavePreservesUnrelatedPendingBookChanges() throws {
        enum SaveError: Error { case expected }

        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "原书名", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        try context.save()

        book.title = "待保存的新书名"
        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.saveContext = { _ in throw SaveError.expected }
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        let points = [10, 20].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        overlay.canvas.drawing = PKDrawing(strokes: [stroke])
        markup.canvasViewDrawingDidChange(overlay.canvas)
        markup.flush()

        XCTAssertTrue(markup.saveFailed)
        XCTAssertTrue(book.pdfInk.isEmpty, "失败的笔迹插入应从关系中撤销")
        XCTAssertTrue(overlay.canvas.drawing.strokes.isEmpty, "失败后画布应恢复")
        try context.save()
        let other = ModelContext(container)
        let restored = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(restored.title, "待保存的新书名", "笔迹保存失败不应丢弃其他待保存修改")
        XCTAssertTrue(restored.pdfInk.isEmpty, "失败的笔迹不应被后续保存")
    }

    func testFailedInkDeletionKeepsOriginalDrawingForLaterSave() throws {
        enum SaveError: Error { case expected }

        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        let points = [10, 20].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        let drawing = PKDrawing(strokes: [stroke])
        overlay.setDrawing(drawing)
        book.pdfInk.append(PDFInk(pageIndex: 0, data: drawing.dataRepresentation()))
        try context.save()

        markup.saveContext = { _ in throw SaveError.expected }
        overlay.canvas.drawing = PKDrawing()
        markup.canvasViewDrawingDidChange(overlay.canvas)
        markup.flush()

        XCTAssertTrue(markup.saveFailed)
        XCTAssertEqual(overlay.canvas.drawing, drawing, "失败后画布应恢复原笔迹")
        XCTAssertEqual(book.pdfInk.first?.data, drawing.dataRepresentation())
        try context.save()
        let other = ModelContext(container)
        let restoredBook = try XCTUnwrap(other.fetch(FetchDescriptor<Book>()).first)
        let restoredInk = try XCTUnwrap(restoredBook.pdfInk.first)
        XCTAssertEqual(restoredInk.pageIndex, 0)
        XCTAssertEqual(try PKDrawing(data: restoredInk.data).strokes.count, 1,
                       "撤销删除后再次保存应保留原笔迹")
        markup.saveContext = nil
        markup.redo()
        XCTAssertTrue(book.pdfInk.isEmpty, "重做可重试清空本页")
        markup.saveContext = { _ in throw SaveError.expected }
        markup.undo()
        XCTAssertTrue(book.pdfInk.isEmpty)
        XCTAssertTrue(markup.canUndo, "已保存的清空操作在撤销失败后应可重试")
        markup.saveContext = nil
        markup.undo()
        XCTAssertEqual(overlay.canvas.drawing, drawing)
        let reopened = ModelContext(container)
        let saved = try XCTUnwrap(reopened.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(saved.pdfInk.map(\.pageIndex), [0])
        XCTAssertEqual(try PKDrawing(data: XCTUnwrap(saved.pdfInk.first?.data)), drawing)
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

    func testDebouncedSaveWritesAfterIdle() async throws {
        let counter = SaveCounter()
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        try context.save()

        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.saveContext = { _ in counter.count += 1 }
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        let points = [10, 20].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        overlay.canvas.drawing = PKDrawing(strokes: [stroke])
        markup.canvasViewDrawingDidChange(overlay.canvas)

        XCTAssertEqual(counter.count, 0, "防抖窗口内不应立即落盘")
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertEqual(counter.count, 1, "停笔约 0.6 秒后应自动落盘")
        XCTAssertEqual(book.pdfInk.count, 1)
    }

    func testFlushImmediatelySavesWithoutWaiting() throws {
        let counter = SaveCounter()
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        try context.save()

        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.saveContext = { _ in counter.count += 1 }
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        let points = [10, 20].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        overlay.canvas.drawing = PKDrawing(strokes: [stroke])
        markup.canvasViewDrawingDidChange(overlay.canvas)

        XCTAssertEqual(counter.count, 0, "绘制时不应立即落盘")
        markup.flush()
        XCTAssertEqual(counter.count, 1, "flush() 应立即落盘")
        XCTAssertEqual(book.pdfInk.count, 1)
    }

    func testLeavingEditingFlushesPendingSave() throws {
        let counter = SaveCounter()
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        try context.save()

        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.saveContext = { _ in counter.count += 1 }
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        let points = [10, 20].map { x in
            PKStrokePoint(location: CGPoint(x: x, y: 10), timeOffset: Double(x) / 100,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .systemBlue),
                              path: PKStrokePath(controlPoints: points, creationDate: .now))
        overlay.canvas.drawing = PKDrawing(strokes: [stroke])
        markup.canvasViewDrawingDidChange(overlay.canvas)
        XCTAssertEqual(counter.count, 0, "编辑中防抖不应立即落盘")

        markup.isEditing = true
        markup.endEditing()
        XCTAssertEqual(counter.count, 1, "退出手写应立即落盘")
        XCTAssertEqual(book.pdfInk.count, 1)
    }

    func testUndoAndRedoSaveImmediately() throws {
        let counter = SaveCounter()
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        try context.save()

        let pdf = try document()
        let page = try XCTUnwrap(pdf.page(at: 0))
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.saveContext = { _ in counter.count += 1 }
        markup.attach(to: view, book: book)
        let overlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)

        func makeStroke(at x: Int) -> PKStroke {
            let points: [PKStrokePoint] = [10, x].map { offset in
                PKStrokePoint(location: CGPoint(x: offset, y: 10), timeOffset: Double(offset) / 100,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
            }
            return PKStroke(ink: PKInk(.pen, color: .systemBlue),
                            path: PKStrokePath(controlPoints: points, creationDate: .now))
        }

        overlay.canvas.drawing = PKDrawing(strokes: [makeStroke(at: 20)])
        markup.canvasViewDrawingDidChange(overlay.canvas)
        markup.flush()
        XCTAssertEqual(counter.count, 1)
        XCTAssertTrue(markup.canUndo)

        overlay.canvas.drawing = PKDrawing(strokes: [makeStroke(at: 30)])
        markup.canvasViewDrawingDidChange(overlay.canvas)
        XCTAssertEqual(counter.count, 1, "第二笔防抖中不应立即落盘")
        XCTAssertTrue(markup.canUndo)

        markup.undo()
        XCTAssertEqual(counter.count, 2, "撤销应立即落盘")
        XCTAssertTrue(markup.canUndo, "撤销一笔后仍剩可撤销操作")
        XCTAssertTrue(markup.canRedo)

        markup.redo()
        XCTAssertEqual(counter.count, 3, "重做应立即落盘")
        XCTAssertTrue(markup.canUndo)
        XCTAssertFalse(markup.canRedo)
        XCTAssertEqual(book.pdfInk.count, 1)
    }

    func testBrowsingOverlayDoesNotCaptureTouchesButEditingDoes() throws {
        let pdf = try document()
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        let view = ContinuousPDFView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)
        view.display(pdf)
        view.layoutIfNeeded()

        func chain(at point: CGPoint) -> [UIView] {
            var result: [UIView] = []
            var current = view.hitTest(point, with: nil)
            while let hit = current, hit !== view {
                result.append(hit)
                current = hit.superview
            }
            return result
        }
        let point = CGPoint(x: 100, y: 200)
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? UIScrollView }.first)

        // 浏览模式：覆盖层不参与触摸命中，单指滑动交给 PDFView 的滚动视图。
        view.isInMarkupMode = false
        markup.setInteractionEnabled(false)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        XCTAssertEqual(chain(at: point).filter { $0 is PKCanvasView || $0 is PDFInkOverlay }.count, 0,
                       "浏览模式不应命中手写画布，否则单指滑动会被当成书写")
        XCTAssertEqual(scroll.panGestureRecognizer.minimumNumberOfTouches, 1, "浏览模式应单指滚动")

        // 手写模式：覆盖层可接收触摸，同时滚动面改为双指。
        markup.isEditing = true
        view.isInMarkupMode = true
        markup.setInteractionEnabled(true)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        XCTAssertTrue(chain(at: point).contains { $0 is PKCanvasView }, "手写模式画布应接收触摸")
        XCTAssertEqual(scroll.panGestureRecognizer.minimumNumberOfTouches, 2, "手写模式应双指滚动")

        // 退出手写后恢复浏览行为。
        markup.isEditing = false
        view.isInMarkupMode = false
        markup.setInteractionEnabled(false)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        XCTAssertFalse(chain(at: point).contains { $0 is PKCanvasView || $0 is PDFInkOverlay })
        XCTAssertEqual(scroll.panGestureRecognizer.minimumNumberOfTouches, 1)
    }

    func testOverlayInteractionFollowsEditingModeForNewPages() throws {
        let pdf = try document()
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "样书", format: .pdf, storedFileName: "sample.pdf")
        container.mainContext.insert(book)
        let view = ContinuousPDFView()
        let markup = PDFMarkup()
        markup.attach(to: view, book: book)

        let firstPage = try XCTUnwrap(pdf.page(at: 0))
        let secondPage = try XCTUnwrap(pdf.page(at: 1))
        let browseOverlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: firstPage) as? PDFInkOverlay)
        XCTAssertFalse(browseOverlay.isUserInteractionEnabled, "浏览模式下新建的覆盖层不应接收触摸")

        markup.isEditing = true
        markup.setInteractionEnabled(true)
        XCTAssertTrue(browseOverlay.isUserInteractionEnabled, "进入手写模式后已有覆盖层应可交互")
        let editingOverlay = try XCTUnwrap(markup.pdfView(view, overlayViewFor: secondPage) as? PDFInkOverlay)
        XCTAssertTrue(editingOverlay.isUserInteractionEnabled, "手写模式下翻到的新页覆盖层应可交互")

        markup.isEditing = false
        markup.setInteractionEnabled(false)
        XCTAssertFalse(browseOverlay.isUserInteractionEnabled)
        XCTAssertFalse(editingOverlay.isUserInteractionEnabled)
    }
}
