import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class ListeningProgressTests: XCTestCase {
    func testMissingSentenceUsesMatchingSourceAndOffsetWithinSameBookOnly() throws {
        let bookID = UUID()
        let chapter = SourceChapter(title: "章", locator: nil, paragraphs: [
            SourceTextBlock(text: "第一句。第二句。", locator: SourceLocator.txtParagraph(1))
        ])
        let index = DocumentIndex(document: SentenceSegmentationService().makeDocument(bookID: bookID, chapters: [chapter]))
        let last = try XCTUnwrap(index.sentences.last)
        let row = ListeningProgress(bookID: bookID, sentence: last)
        XCTAssertEqual(row.resumeID(in: index), last.id)
        row.sentenceID = UUID()
        XCTAssertEqual(row.resumeID(in: index), last.id)
        row.bookID = UUID()
        XCTAssertNil(row.resumeID(in: index))
        row.bookID = bookID
        row.sourceLocator = "过期锚点"
        XCTAssertNil(row.resumeID(in: index))
    }

    func testUpgradePreservesReadingAndCreatesNoGuessedListeningPosition() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "shelf.store")
        let bookID = UUID()
        try autoreleasepool {
            let old = try ModelContainer(for: Book.self, ReadingProgress.self, ReadingBookmark.self,
                                         ShelfGroup.self, ProcessingTask.self, configurations: ModelConfiguration(url: url))
            let context = ModelContext(old)
            context.insert(Book(id: bookID, title: "旧书", format: .txt, storedFileName: "old.txt"))
            context.insert(ReadingProgress(bookID: bookID, sentenceID: UUID(), txtParagraphIndex: 19))
            try context.save()
        }
        let upgraded = try ModelContainer(for: Book.self, ReadingProgress.self, ReadingBookmark.self,
                                          ShelfGroup.self, ProcessingTask.self, ListeningProgress.self,
                                          configurations: ModelConfiguration(url: url))
        let context = ModelContext(upgraded)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Book>()).first?.id, bookID)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ReadingProgress>()).first?.txtParagraphIndex, 19)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ListeningProgress>()), 0)
    }
}
