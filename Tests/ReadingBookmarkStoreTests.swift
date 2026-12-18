import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class ReadingBookmarkStoreTests: XCTestCase {
    @MainActor
    private struct Fixture {
        let container: ModelContainer
        let shared: ModelContext
        let book = Book(title: "原名", format: .pdf, storedFileName: "sample.pdf")
        let addition = ReadingBookmarkChange.add(title: "第 4 页", locator: SourceLocator.pdfPage(3), position: 3)

        init() throws {
            container = try ModelContainer(for: Book.self, ReadingBookmark.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            shared = ModelContext(container)
            shared.insert(book)
            try shared.save()
            book.title = "未保存的修改"
        }

        func check(_ expected: Int, file: StaticString = #filePath, line: UInt = #line) throws {
            let verification = ModelContext(container)
            for context in [shared, verification] {
                let rows = try context.fetch(FetchDescriptor<ReadingBookmark>())
                XCTAssertEqual(rows.count, expected, file: file, line: line)
                XCTAssertEqual(rows.first { $0.positionIndex == 3 } != nil, expected == 1, file: file, line: line)
            }
            XCTAssertTrue(shared.hasChanges, file: file, line: line)
            XCTAssertEqual(book.title, "未保存的修改", file: file, line: line)
            XCTAssertEqual(try verification.fetch(FetchDescriptor<Book>()).first?.title, "原名", file: file, line: line)
        }
    }

    func testFailedAddLeavesButtonAndListEmptyAndRetryIsIdempotent() throws {
        let fixture = try Fixture()
        XCTAssertThrowsError(try fixture.addition.commit(bookID: fixture.book.id, in: fixture.shared) { _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })
        try fixture.check(0)
        try fixture.addition.commit(bookID: fixture.book.id, in: fixture.shared)
        try fixture.addition.commit(bookID: fixture.book.id, in: fixture.shared)
        try fixture.check(1)
    }

    func testFailedDeleteKeepsBookmarkAndRetryRemovesOnlyThatBook() throws {
        let fixture = try Fixture()
        try fixture.addition.commit(bookID: fixture.book.id, in: fixture.shared)
        let row = try XCTUnwrap(fixture.shared.fetch(FetchDescriptor<ReadingBookmark>()).first)
        let remove = ReadingBookmarkChange.remove(id: row.id)
        XCTAssertThrowsError(try remove.commit(bookID: fixture.book.id, in: fixture.shared) { _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })
        try fixture.check(1)
        try remove.commit(bookID: UUID(), in: fixture.shared)
        try fixture.check(1)
        try remove.commit(bookID: fixture.book.id, in: fixture.shared)
        try remove.commit(bookID: fixture.book.id, in: fixture.shared)
        try fixture.check(0)
    }
}
