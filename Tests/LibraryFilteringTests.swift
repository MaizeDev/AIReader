import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class LibraryFilteringTests: XCTestCase {
    func testShelfProgressUsesWholeBookNotChapterPercentage() {
        let book = makeBook(title: "章节")
        XCTAssertEqual(book.shelfProgress(nil), "未读")
        let progress = ReadingProgress(bookID: book.id)
        progress.sourceLocator = #"{"href":"a.xhtml","type":"application/xhtml+xml","locations":{"progression":0.9}}"#
        XCTAssertEqual(book.shelfProgress(progress), "阅读中")
        progress.sourceLocator = #"{"href":"a.xhtml","type":"application/xhtml+xml","locations":{"progression":0.9,"totalProgression":0.25}}"#
        XCTAssertEqual(book.shelfProgress(progress), 0.25.formatted(.percent))
    }

    func testShelfProgressUsesOneBasedPositions() {
        let pdf = makeBook(title: "页", format: .pdf)
        let progress = ReadingProgress(bookID: pdf.id, pdfPageIndex: 2)
        XCTAssertEqual(pdf.shelfProgress(progress), "第 3 页")
        pdf.pageCount = 10
        XCTAssertEqual(pdf.shelfProgress(progress), 0.3.formatted(.percent))
        let txt = makeBook(title: "段", format: .txt)
        XCTAssertEqual(txt.shelfProgress(ReadingProgress(bookID: txt.id, txtParagraphIndex: 4)), "第 5 段")
    }

    private func makeBook(
        title: String,
        author: String = "",
        format: BookFormat = .epub,
        importedAt: Date = .now,
        lastOpenedAt: Date? = nil
    ) -> Book {
        Book(
            title: title,
            author: author,
            format: format,
            storedFileName: "\(UUID().uuidString).\(format.rawValue)",
            importedAt: importedAt,
            lastOpenedAt: lastOpenedAt
        )
    }

    private func makeBook(
        title: String,
        manualOrder: Int?
    ) -> Book {
        let book = makeBook(title: title)
        book.manualOrder = manualOrder
        return book
    }

    private func daysAgo(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
    }

    // MARK: - 格式筛选

    func testFormatFilterKeepsOnlyMatchingFormat() {
        let books = [
            makeBook(title: "甲", format: .epub),
            makeBook(title: "乙", format: .pdf),
            makeBook(title: "丙", format: .txt),
        ]

        let pdfOnly = LibraryFiltering.apply(
            books: books,
            searchText: "",
            formatFilter: .pdf,
            sortOrder: .recentlyImported
        )

        XCTAssertEqual(pdfOnly.map(\.title), ["乙"])
    }

    func testAllFilterKeepsEverything() {
        let books = [
            makeBook(title: "甲", format: .epub),
            makeBook(title: "乙", format: .pdf),
        ]

        XCTAssertEqual(
            LibraryFiltering.apply(books: books, searchText: "", formatFilter: .all, sortOrder: .title).count,
            2
        )
    }

    // MARK: - 搜索

    func testSearchMatchesDisplayedTitleAfterCleanup() {
        // 原始书名带丛书括号，展示名去掉括号；两者都应可检索。
        let book = makeBook(title: "卡拉马佐夫兄弟（中国翻译家译丛）")

        XCTAssertEqual(
            LibraryFiltering.apply(books: [book], searchText: "卡拉马佐夫", formatFilter: .all, sortOrder: .title).count,
            1
        )
        XCTAssertEqual(
            LibraryFiltering.apply(books: [book], searchText: "中国翻译家", formatFilter: .all, sortOrder: .title).count,
            1
        )
        XCTAssertTrue(
            LibraryFiltering.apply(books: [book], searchText: "不存在的书名", formatFilter: .all, sortOrder: .title).isEmpty
        )
    }

    func testSearchMatchesFirstAuthor() {
        let book = makeBook(title: "某书", author: "（俄）陀思妥耶夫斯基著 耿济之译")

        XCTAssertEqual(
            LibraryFiltering.apply(books: [book], searchText: "陀思妥耶夫斯基", formatFilter: .all, sortOrder: .title).count,
            1
        )
    }

    func testSearchAndFormatFilterCombine() {
        let books = [
            makeBook(title: "投资战略", format: .pdf),
            makeBook(title: "投资战略笔记", format: .txt),
        ]

        let result = LibraryFiltering.apply(
            books: books,
            searchText: "投资",
            formatFilter: .txt,
            sortOrder: .title
        )

        XCTAssertEqual(result.map(\.title), ["投资战略笔记"])
    }

    // MARK: - 空结果说明

    func testEmptyStateDistinguishesSearchFromFilterCombinations() {
        XCTAssertEqual(
            LibraryEmptyState.resolve(hasBooks: false, searchText: "", formatFilter: .all, groupFilter: .all),
            .noBooks
        )
        XCTAssertEqual(
            LibraryEmptyState.resolve(hasBooks: true, searchText: "未命中", formatFilter: .all, groupFilter: .all),
            .noSearchResults
        )
        XCTAssertEqual(
            LibraryEmptyState.resolve(hasBooks: true, searchText: "", formatFilter: .all, groupFilter: .ungrouped),
            .noBooksInGroup
        )
        XCTAssertEqual(
            LibraryEmptyState.resolve(hasBooks: true, searchText: "", formatFilter: .pdf, groupFilter: .all),
            .noBooksForFormat
        )
        XCTAssertEqual(
            LibraryEmptyState.resolve(hasBooks: true, searchText: "关键词", formatFilter: .pdf, groupFilter: .ungrouped),
            .noBooksMatchingFilters
        )
    }

    func testOnlyFilterBasedEmptyStatesOfferResetAction() {
        XCTAssertFalse(LibraryEmptyState.noBooks.offersResetAction)
        XCTAssertFalse(LibraryEmptyState.noSearchResults.offersResetAction)
        XCTAssertTrue(LibraryEmptyState.noBooksInGroup.offersResetAction)
        XCTAssertTrue(LibraryEmptyState.noBooksForFormat.offersResetAction)
        XCTAssertTrue(LibraryEmptyState.noBooksMatchingFilters.offersResetAction)
    }

    // MARK: - 排序

    func testRecentlyReadPutsOpenedBooksFirst() {
        let neverOpened = makeBook(title: "没读过", importedAt: daysAgo(1))
        let oldRead = makeBook(title: "很久前读过", importedAt: daysAgo(10), lastOpenedAt: daysAgo(5))
        let justRead = makeBook(title: "刚读过", importedAt: daysAgo(20), lastOpenedAt: daysAgo(1))

        let sorted = LibraryFiltering.apply(
            books: [neverOpened, oldRead, justRead],
            searchText: "",
            formatFilter: .all,
            sortOrder: .recentlyRead
        )

        XCTAssertEqual(sorted.map(\.title), ["刚读过", "很久前读过", "没读过"])
    }

    func testRecentlyImportedSortsByImportDate() {
        let newer = makeBook(title: "新", importedAt: daysAgo(1))
        let older = makeBook(title: "旧", importedAt: daysAgo(9))

        XCTAssertEqual(
            LibraryFiltering.apply(books: [older, newer], searchText: "", formatFilter: .all, sortOrder: .recentlyImported)
                .map(\.title),
            ["新", "旧"]
        )
    }

    func testTitleSortUsesDisplayTitle() {
        let books = [
            makeBook(title: "B 书"),
            makeBook(title: "A 书（某丛书）"),
        ]

        XCTAssertEqual(
            LibraryFiltering.apply(books: books, searchText: "", formatFilter: .all, sortOrder: .title).map(\.displayTitle),
            ["A 书", "B 书"]
        )
    }

    func testAuthorSortPutsUnknownAuthorsLast() {
        let withAuthorB = makeBook(title: "乙", author: "张三")
        let withAuthorA = makeBook(title: "甲", author: "李四")
        let noAuthor = makeBook(title: "丙")

        let sorted = LibraryFiltering.apply(
            books: [withAuthorB, noAuthor, withAuthorA],
            searchText: "",
            formatFilter: .all,
            sortOrder: .author
        )

        XCTAssertEqual(sorted.map(\.title), ["甲", "乙", "丙"])
    }

    // MARK: - 手动排序

    func testManualOrderSortsByStoredPosition() {
        let first = makeBook(title: "甲", manualOrder: 2)
        let second = makeBook(title: "乙", manualOrder: 0)
        let third = makeBook(title: "丙", manualOrder: 1)

        let sorted = LibraryFiltering.apply(
            books: [first, second, third],
            searchText: "",
            formatFilter: .all,
            sortOrder: .manual
        )

        XCTAssertEqual(sorted.map(\.displayTitle), ["乙", "丙", "甲"])
    }

    func testManualOrderPutsUnorderedBooksLastByImportDate() {
        let ordered = makeBook(title: "已排", manualOrder: 5)
        let older = makeBook(
            title: "旧书",
            format: .txt,
            importedAt: daysAgo(30)
        )
        let newer = makeBook(
            title: "新书",
            format: .txt,
            importedAt: daysAgo(1)
        )

        let sorted = LibraryFiltering.apply(
            books: [older, ordered, newer],
            searchText: "",
            formatFilter: .all,
            sortOrder: .manual
        )

        XCTAssertEqual(sorted.map(\.displayTitle), ["已排", "新书", "旧书"])
    }

    func testManualOrderKeepsFilterAndSearchApplied() {
        let epub = makeBook(title: "甲", format: .epub, importedAt: daysAgo(2))
        epub.manualOrder = 1
        let pdf = makeBook(title: "乙", format: .pdf, importedAt: daysAgo(1))
        pdf.manualOrder = 0

        let pdfOnly = LibraryFiltering.apply(
            books: [epub, pdf],
            searchText: "",
            formatFilter: .pdf,
            sortOrder: .manual
        )

        XCTAssertEqual(pdfOnly.map(\.displayTitle), ["乙"])
    }

    func testApplyingManualOrderRenumbersEveryBook() {
        let first = makeBook(title: "甲")
        let second = makeBook(title: "乙", manualOrder: 0)
        let third = makeBook(title: "丙", manualOrder: 9)

        _ = LibraryFiltering.applyingManualOrder(
            [first, second, third],
            orderedIDs: [third.id, first.id, second.id]
        )

        XCTAssertEqual(third.manualOrder, 0)
        XCTAssertEqual(first.manualOrder, 1)
        XCTAssertEqual(second.manualOrder, 2)
    }

    func testApplyingManualOrderIsStableAfterResort() {
        let first = makeBook(title: "甲")
        let second = makeBook(title: "乙")
        let books = [first, second]
        _ = LibraryFiltering.applyingManualOrder(books, orderedIDs: [second.id, first.id])

        let sorted = LibraryFiltering.apply(
            books: books,
            searchText: "",
            formatFilter: .all,
            sortOrder: .manual
        )

        XCTAssertEqual(sorted.map(\.displayTitle), ["乙", "甲"])
    }
}

extension LibraryFilteringTests {
    func testBatchRemovalPreservesHiddenBookAndItsData() throws {
        let container = try ModelContainer(
            for: Book.self, ReadingProgress.self, ListeningProgress.self, ReadingBookmark.self, ProcessingTask.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let hidden = makeBook(title: "保留", format: .pdf)
        let keptID = hidden.id
        let books = [makeBook(title: "甲"), hidden, makeBook(title: "乙")]
        for book in books {
            context.insert(book)
            context.insert(ReadingProgress(bookID: book.id))
            let sentence = Sentence(id: UUID(), orderIndex: 0, originalText: "测试", languageCode: "zh-CN",
                                    sourceLocator: "chapter", sourceUTF16Offset: 0, sourceUTF16Length: 2,
                                    segmentationVersion: Sentence.segmentationVersion)
            context.insert(ListeningProgress(bookID: book.id, sentence: sentence))
            context.insert(ReadingBookmark(bookID: book.id, title: "标记"))
            context.insert(ProcessingTask(bookID: book.id, kind: .documentParsing))
        }
        try context.save()
        let visible = LibraryFiltering.apply(books: books, searchText: "", formatFilter: .epub, sortOrder: .recentlyRead)
        try LibraryRemoval.remove(visible, in: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Book>()).map(\.id), [keptID])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ReadingProgress>()).map(\.bookID), [keptID])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ListeningProgress>()).map(\.bookID), [keptID])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ReadingBookmark>()).map(\.bookID), [keptID])
        XCTAssertEqual(try context.fetch(FetchDescriptor<ProcessingTask>()).compactMap(\.bookID), [keptID])
        try LibraryRemoval.remove([hidden], in: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Book>()), 0)
    }
}

extension LibraryFilteringTests {
    func testCleanedSortKeysKeepNumericOrderTiesAndRespondToEdits() {
        let last = makeBook(title: "北岸 12 (www.example.com)", author: "")
        let first = makeBook(title: "北岸 2 (www.example.com)", author: "叶岚")
        let tied = makeBook(title: "北岸 2（作品系列）", author: "叶岚、黄译文")
        let books = [last, first, tied]
        func ids(_ sort: LibrarySortOrder, _ query: String = "") -> [UUID] {
            LibraryFiltering.apply(books: books, searchText: query, formatFilter: .all, sortOrder: sort).map(\.id)
        }
        XCTAssertEqual(ids(.title), [first.id, tied.id, last.id])
        XCTAssertEqual(ids(.author), [first.id, tied.id, last.id])
        XCTAssertEqual(ids(.title, "黄译文"), [tied.id])
        last.title = "北岸 1"
        first.author = ""
        XCTAssertEqual(ids(.title), [last.id, first.id, tied.id])
        XCTAssertEqual(ids(.author).first, tied.id)
    }
}
