import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class ReadingProgressWriterTests: XCTestCase {
    func testFailedTimerSaveRetriesWithoutMovementAtBackgroundOrExit() throws {
        let container = try ModelContainer(for: ReadingProgress.self, Book.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let shared = ModelContext(container)
        let book = Book(title: "原名", format: .pdf, storedFileName: "book.pdf")
        shared.insert(book)
        shared.insert(ReadingProgress(bookID: book.id, pdfPageIndex: 2))
        try shared.save()
        book.title = "待保存"

        var writer = ReadingProgressWriter()
        writer.prepare(bookID: book.id, in: shared)
        writer.pending = ProgressCheckpoint(sourceLocator: SourceLocator.pdfPage(8), pdfPageIndex: 8)
        writer.flush { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertNotNil(writer.errorMessage)
        XCTAssertEqual(writer.pending?.pdfPageIndex, 8)
        let beforeRetry = ModelContext(container)
        XCTAssertEqual(try beforeRetry.fetch(FetchDescriptor<ReadingProgress>()).first?.pdfPageIndex, 2)

        // 不再排队新位置。后台和离页都会调用与定时器相同的 flush。
        writer.flush()
        XCTAssertNil(writer.errorMessage)
        XCTAssertNil(writer.pending)
        writer.flush { _ in XCTFail("成功后无需重复保存") }
        var reopened = ReadingProgressWriter()
        reopened.prepare(bookID: book.id, in: ModelContext(container))
        XCTAssertEqual(reopened.progress?.pdfPageIndex, 8)
        XCTAssertEqual(reopened.progress?.sourceLocator, SourceLocator.pdfPage(8))
        XCTAssertEqual(book.title, "待保存")
        XCTAssertTrue(shared.hasChanges)
        let verification = ModelContext(container)
        XCTAssertEqual(try verification.fetch(FetchDescriptor<Book>()).first?.title, "原名")
    }

    func testRepeatedFailuresKeepLatestPositionAndDoNotLeakIntoSharedSave() throws {
        let container = try ModelContainer(for: ReadingProgress.self, Book.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let shared = ModelContext(container)
        let bookID = UUID()
        var writer = ReadingProgressWriter()
        writer.prepare(bookID: bookID, in: shared)
        for paragraph in [3, 12] {
            writer.pending = ProgressCheckpoint(sourceLocator: "p-\(paragraph)", txtParagraphIndex: paragraph)
            writer.flush { _ in throw CocoaError(.fileWriteOutOfSpace) }
            XCTAssertNotNil(writer.errorMessage)
            XCTAssertEqual(writer.pending?.txtParagraphIndex, paragraph)
        }
        shared.insert(Book(title: "其他书", format: .txt, storedFileName: "other.txt"))
        try shared.save()
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<ReadingProgress>()), 0)
        writer.flush()
        XCTAssertNil(writer.errorMessage)
        let verification = ModelContext(container)
        let rows = try verification.fetch(FetchDescriptor<ReadingProgress>())
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.bookID, bookID)
        XCTAssertEqual(rows.first?.txtParagraphIndex, 12)
        XCTAssertEqual(rows.first?.sourceLocator, "p-12")
    }

    func testManualEPUBLocationSupersedesPreviousSentenceAndChapter() throws {
        let container = try ModelContainer(for: ReadingProgress.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let shared = ModelContext(container)
        let bookID = UUID()
        var writer = ReadingProgressWriter()
        writer.prepare(bookID: bookID, in: shared)
        writer.pending = ProgressCheckpoint(chapterID: UUID(), sentenceID: UUID(), sourceLocator: "old")
        writer.flush()
        writer.pending = ProgressCheckpoint(sourceLocator: "manual")
        writer.flush()
        let reopened = ModelContext(container)
        let saved = try XCTUnwrap(reopened.fetch(FetchDescriptor<ReadingProgress>()).first)
        XCTAssertEqual(saved.sourceLocator, "manual")
        XCTAssertNil(saved.sentenceID)
        XCTAssertNil(saved.chapterID)
    }

    func testFailedCheckpointCannotBeSavedForAnotherBook() throws {
        let container = try ModelContainer(for: ReadingProgress.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let shared = ModelContext(container)
        var writer = ReadingProgressWriter()
        writer.prepare(bookID: UUID(), in: shared)
        writer.pending = ProgressCheckpoint(sourceLocator: "chapter-one")
        writer.flush { _ in throw CocoaError(.fileWriteOutOfSpace) }
        writer.prepare(bookID: UUID(), in: shared)
        XCTAssertNil(writer.pending)
        XCTAssertNil(writer.errorMessage)
        writer.flush { _ in XCTFail("其他书不能重试这条进度") }
    }
}
