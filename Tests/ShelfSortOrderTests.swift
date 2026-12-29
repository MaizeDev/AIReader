import XCTest

@testable import AIReader

final class ShelfSortOrderTests: XCTestCase {
    private func makeBook(
        title: String,
        author: String = "",
        importedAt: TimeInterval,
        manualOrder: Int? = nil
    ) -> Book {
        Book(
            title: title,
            author: author,
            format: .txt,
            storedFileName: "\(title).txt",
            importedAt: Date(timeIntervalSince1970: importedAt),
            manualOrder: manualOrder
        )
    }

    func testManualSortPutsOrderedBooksFirstThenNilByImportedAtDescending() {
        let books = [
            makeBook(title: "C", importedAt: 100, manualOrder: 2),
            makeBook(title: "A", importedAt: 200, manualOrder: 1),
            makeBook(title: "D", importedAt: 300, manualOrder: nil),
            makeBook(title: "B", importedAt: 50, manualOrder: nil),
        ]

        let sorted = ShelfSortOrder.manual.apply(to: books)

        XCTAssertEqual(sorted.map(\.title), ["A", "C", "D", "B"])
        XCTAssertEqual(sorted.prefix(2).compactMap(\.manualOrder), [1, 2])
        XCTAssertEqual(sorted.suffix(2).compactMap(\.manualOrder), [])
    }

    func testRecentlyImportedSortsByImportedAtDescending() {
        let books = [
            makeBook(title: "旧", importedAt: 100),
            makeBook(title: "新", importedAt: 300),
            makeBook(title: "中", importedAt: 200),
        ]

        XCTAssertEqual(
            ShelfSortOrder.recentlyImported.apply(to: books).map(\.title),
            ["新", "中", "旧"]
        )
    }

    func testTitleSortsAscendingWithNewerImportedAtFirstOnTie() {
        let books = [
            makeBook(title: "banana", importedAt: 100),
            makeBook(title: "apple", importedAt: 200),
            makeBook(title: "banana", importedAt: 300),
        ]

        let sorted = ShelfSortOrder.title.apply(to: books)
        XCTAssertEqual(sorted.map(\.title), ["apple", "banana", "banana"])
        XCTAssertEqual(sorted[1].importedAt.timeIntervalSince1970, 300)
        XCTAssertEqual(sorted[2].importedAt.timeIntervalSince1970, 100)
    }

    func testAuthorSortsNonEmptyFirstWithEmptyLastAndSameAuthorByNewerFirst() {
        let books = [
            makeBook(title: "x", author: "", importedAt: 300),
            makeBook(title: "y", author: "alpha", importedAt: 100),
            makeBook(title: "z", author: "alpha", importedAt: 200),
        ]

        let sorted = ShelfSortOrder.author.apply(to: books)
        XCTAssertEqual(sorted.map(\.title), ["z", "y", "x"])
    }
}
