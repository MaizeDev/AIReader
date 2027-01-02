import PDFKit
import PencilKit
import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class PDFMarkupRecoveryTests: XCTestCase {
    private enum SaveError: Error { case expected }

    @MainActor private final class Session {
        let context: ModelContext
        let book: Book
        let document: PDFDocument
        let view = PDFView()
        var markup: PDFMarkup!

        init(container: ModelContainer, bookID: UUID, store: PDFMarkup.RecoveryStore) throws {
            context = ModelContext(container)
            context.autosaveEnabled = false
            book = try XCTUnwrap(context.fetch(FetchDescriptor<Book>()).first { $0.id == bookID })
            document = PDFDocument()
            for index in 0..<2 {
                let page = PDFPage()
                page.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
                document.insert(page, at: index)
            }
            markup = PDFMarkup(recoveryStore: store)
            markup.attach(to: view, book: book)
        }

        func overlay(at index: Int) throws -> PDFInkOverlay {
            let page = try XCTUnwrap(document.page(at: index))
            return try XCTUnwrap(markup.pdfView(view, overlayViewFor: page) as? PDFInkOverlay)
        }

        func draw(_ count: Int, at index: Int, callback: Bool = true) throws -> PKDrawing {
            let overlay = try overlay(at: index)
            let strokes = (0..<count).map { number in
                let points = [10.0, 20.0].map { x in
                    PKStrokePoint(location: CGPoint(x: x, y: Double(10 + number * 10)), timeOffset: x / 100,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
                }
                return PKStroke(ink: PKInk(.pen, color: .systemBlue),
                                path: PKStrokePath(controlPoints: points, creationDate: .now))
            }
            let drawing = PKDrawing(strokes: strokes)
            overlay.canvas.delegate = nil
            overlay.canvas.drawing = drawing
            overlay.canvas.delegate = markup
            if callback { markup.canvasViewDrawingDidChange(overlay.canvas) }
            return drawing
        }

        func tearDownReader(file: StaticString = #filePath, line: UInt = #line) {
            weak var released = markup
            // 与 UIViewRepresentable 拆卸相同的保存入口；不假装这是实际返回手势测试。
            markup.flush()
            markup.updatePalette(visible: false)
            view.pageOverlayViewProvider = nil
            markup = nil
            XCTAssertNil(released, "恢复存储不得持有原 PDFMarkup", file: file, line: line)
        }
    }

    private func container() throws -> ModelContainer {
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        container.mainContext.autosaveEnabled = false
        return container
    }

    private func addBook(to container: ModelContainer, id: UUID = UUID(), importedAt: Date = .now) throws -> UUID {
        let book = Book(id: id, title: "内存笔迹测试", format: .pdf, storedFileName: "sample.pdf", importedAt: importedAt)
        container.mainContext.insert(book)
        try container.mainContext.save()
        return id
    }

    private func savedStrokeCounts(_ container: ModelContainer, id: UUID) throws -> [Int: Int] {
        let context = ModelContext(container)
        let book = try XCTUnwrap(context.fetch(FetchDescriptor<Book>()).first { $0.id == id })
        return try Dictionary(uniqueKeysWithValues: book.pdfInk.map {
            ($0.pageIndex, try PKDrawing(data: $0.data).strokes.count)
        })
    }

    func testExplicitExitFailureKeepsReaderAndRetryAllowsExit() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(1, at: 0, callback: false)
        reader.markup.saveContext = { _ in throw SaveError.expected }

        XCTAssertFalse(reader.markup.prepareToClose(), "按钮与辅助功能退出应在失败时保留阅读器")
        XCTAssertTrue(reader.markup.saveFailed)
        XCTAssertTrue(reader.markup.hasRecovery)
        XCTAssertTrue(try savedStrokeCounts(container, id: id).isEmpty)
        reader.markup.saveContext = nil
        XCTAssertTrue(reader.markup.prepareToClose())
        XCTAssertFalse(reader.markup.hasRecovery)
        XCTAssertFalse(reader.markup.saveFailed)
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 1])
        reader.tearDownReader()
    }

    func testFailedTeardownReleasesMarkupAndReopenedReaderCanRetry() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        let expected = try reader.draw(2, at: 0, callback: false)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()

        let reopened = try Session(container: container, bookID: id, store: store)
        XCTAssertTrue(reopened.markup.hasRecovery)
        XCTAssertTrue(reopened.markup.saveFailed, "重开应说明仍有未保存笔迹")
        XCTAssertTrue(reopened.markup.canRedo)
        XCTAssertTrue(try reopened.overlay(at: 0).canvas.drawing.strokes.isEmpty)
        XCTAssertTrue(reopened.markup.retryRecovery())
        XCTAssertEqual(try reopened.overlay(at: 0).canvas.drawing, expected)
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 2])
        XCTAssertFalse(reopened.markup.hasRecovery)
        reopened.tearDownReader()
    }

    func testMultiPageRecoverySurvivesRepeatedFailureAndEmptySuccessfulFlush() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(1, at: 0)
        XCTAssertTrue(reader.markup.flush())
        _ = try reader.draw(3, at: 0)
        _ = try reader.draw(2, at: 1, callback: false)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()

        let second = try Session(container: container, bookID: id, store: store)
        second.markup.saveContext = { _ in throw SaveError.expected }
        XCTAssertFalse(second.markup.retryRecovery())
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 1])
        second.markup.saveContext = nil
        XCTAssertTrue(second.markup.flush(), "空保存成功不能冒充失败笔迹已保存")
        XCTAssertTrue(second.markup.hasRecovery)
        second.tearDownReader()

        let third = try Session(container: container, bookID: id, store: store)
        XCTAssertTrue(third.markup.retryRecovery())
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 3, 1: 2])
        XCTAssertFalse(third.markup.hasRecovery)
        third.tearDownReader()
    }

    func testSuccessfulRecoveryIsDequeuedAndNotReappliedAfterLaterEdit() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(2, at: 0)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()
        let reopened = try Session(container: container, bookID: id, store: store)
        XCTAssertTrue(reopened.markup.retryRecovery())
        _ = try reopened.draw(0, at: 0)
        XCTAssertTrue(reopened.markup.flush())
        reopened.tearDownReader()

        let final = try Session(container: container, bookID: id, store: store)
        XCTAssertFalse(final.markup.hasRecovery)
        XCTAssertFalse(final.markup.canRedo)
        XCTAssertTrue(try final.overlay(at: 0).canvas.drawing.strokes.isEmpty)
        XCTAssertTrue(try savedStrokeCounts(container, id: id).isEmpty)
        final.tearDownReader()
    }

    func testFailedErasureAndAnotherPageRecoverTogether() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(1, at: 0)
        XCTAssertTrue(reader.markup.flush())
        _ = try reader.draw(0, at: 0)
        _ = try reader.draw(1, at: 1)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 1])

        let reopened = try Session(container: container, bookID: id, store: store)
        XCTAssertTrue(reopened.markup.retryRecovery())
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [1: 1])
        XCTAssertTrue(try reopened.overlay(at: 0).canvas.drawing.strokes.isEmpty)
        reopened.tearDownReader()
    }

    func testPartialRedoDoesNotDiscardUnrecoveredPagesOnReopen() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(1, at: 0)
        _ = try reader.draw(2, at: 0)
        _ = try reader.draw(1, at: 1)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        XCTAssertFalse(reader.markup.flush())
        reader.markup.saveContext = nil
        reader.markup.redo()
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 1])
        XCTAssertTrue(reader.markup.hasRecovery)
        reader.tearDownReader()

        let reopened = try Session(container: container, bookID: id, store: store)
        XCTAssertTrue(reopened.markup.retryRecovery())
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 2, 1: 1])
        reopened.tearDownReader()
    }

    func testOtherBookWithSameFileNameDoesNotConsumeDraft() throws {
        let container = try container()
        let firstID = try addBook(to: container)
        let otherID = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: firstID, store: store)
        _ = try reader.draw(1, at: 0)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()

        let other = try Session(container: container, bookID: otherID, store: store)
        XCTAssertFalse(other.markup.hasRecovery)
        XCTAssertTrue(try other.overlay(at: 0).canvas.drawing.strokes.isEmpty)
        other.tearDownReader()
        let original = try Session(container: container, bookID: firstID, store: store)
        XCTAssertTrue(original.markup.retryRecovery())
        XCTAssertEqual(try savedStrokeCounts(container, id: firstID), [0: 1])
        XCTAssertTrue(try savedStrokeCounts(container, id: otherID).isEmpty)
        original.tearDownReader()
    }

    func testNewEditOnOnePageKeepsOtherPagesFailedDraft() throws {
        let container = try container()
        let id = try addBook(to: container)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(1, at: 0)
        _ = try reader.draw(2, at: 1)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        XCTAssertFalse(reader.markup.flush())
        reader.markup.saveContext = nil
        _ = try reader.draw(3, at: 0)
        XCTAssertTrue(reader.markup.flush())
        XCTAssertTrue(reader.markup.hasRecovery, "新分支不能丢弃另一页尚未恢复的笔迹")
        reader.tearDownReader()

        let reopened = try Session(container: container, bookID: id, store: store)
        XCTAssertTrue(reopened.markup.retryRecovery())
        XCTAssertEqual(try savedStrokeCounts(container, id: id), [0: 3, 1: 2])
        reopened.tearDownReader()
    }

    func testDeletedBookDraftDoesNotAttachToReimportEvenWithSameUUIDAndImportDate() throws {
        let container = try container()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let id = try addBook(to: container, importedAt: date)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: container, bookID: id, store: store)
        _ = try reader.draw(1, at: 0)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()
        // 只移除纯内存 SwiftData 记录，没有书籍文件或文件系统清理。
        let deletion = ModelContext(container)
        let old = try XCTUnwrap(deletion.fetch(FetchDescriptor<Book>()).first)
        deletion.delete(old)
        try deletion.save()
        let replacement = Book(id: id, title: "重新导入", format: .pdf, storedFileName: "sample.pdf", importedAt: date)
        deletion.insert(replacement)
        try deletion.save()
        let reopened = try Session(container: container, bookID: id, store: store)
        XCTAssertFalse(reopened.markup.hasRecovery)
        XCTAssertFalse(reopened.markup.canRedo)
        XCTAssertTrue(try reopened.overlay(at: 0).canvas.drawing.strokes.isEmpty)
        XCTAssertTrue(reopened.markup.prepareToClose())
        XCTAssertTrue(try savedStrokeCounts(container, id: id).isEmpty)
        reopened.tearDownReader()
    }

    func testSameUUIDInDifferentStoreDoesNotInheritDraft() throws {
        let first = try container()
        let second = try container()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let id = try addBook(to: first, importedAt: date)
        _ = try addBook(to: second, id: id, importedAt: date)
        let store = PDFMarkup.RecoveryStore()
        let reader = try Session(container: first, bookID: id, store: store)
        _ = try reader.draw(1, at: 0)
        reader.markup.saveContext = { _ in throw SaveError.expected }
        reader.tearDownReader()
        let other = try Session(container: second, bookID: id, store: store)
        XCTAssertFalse(other.markup.hasRecovery)
        XCTAssertTrue(try other.overlay(at: 0).canvas.drawing.strokes.isEmpty)
        other.tearDownReader()
    }
}
