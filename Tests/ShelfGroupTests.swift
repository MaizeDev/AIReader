import XCTest

@testable import AIReader

@MainActor
final class ShelfGroupTests: XCTestCase {
    // MARK: - 分组筛选

    func testGroupFilterMatchesBooksByMembership() {
        let groupID = UUID()
        let book = Book(title: "甲", format: .epub, storedFileName: "a.epub", groupID: groupID)

        XCTAssertTrue(LibraryGroupFilter.group(groupID).matches(book))
        XCTAssertFalse(LibraryGroupFilter.ungrouped.matches(book))
        XCTAssertTrue(LibraryGroupFilter.all.matches(book))
    }

    func testUngroupedFilterMatchesBooksWithoutGroup() {
        let book = Book(title: "乙", format: .txt, storedFileName: "b.txt")

        XCTAssertTrue(LibraryGroupFilter.ungrouped.matches(book))
        XCTAssertFalse(LibraryGroupFilter.group(UUID()).matches(book))
    }

    func testGroupFilterRoundTripsThroughRawValue() {
        let groupID = UUID()
        let known: Set<UUID> = [groupID]

        XCTAssertEqual(LibraryGroupFilter.decode("all", knownGroupIDs: known), .all)
        XCTAssertEqual(LibraryGroupFilter.decode("ungrouped", knownGroupIDs: known), .ungrouped)
        XCTAssertEqual(LibraryGroupFilter.decode(groupID.uuidString, knownGroupIDs: known), .group(groupID))
        XCTAssertEqual(LibraryGroupFilter.group(groupID).rawValue, groupID.uuidString)
    }

    func testUnknownGroupIDFallsBackToAll() {
        // 分组的书被删掉或分组不存在时，不能把书架筛成空的。
        XCTAssertEqual(LibraryGroupFilter.decode(UUID().uuidString, knownGroupIDs: []), .all)
        XCTAssertEqual(LibraryGroupFilter.decode("", knownGroupIDs: []), .all)
        XCTAssertEqual(LibraryGroupFilter.decode("乱写", knownGroupIDs: []), .all)
    }

    func testLibraryFilteringAppliesGroupBeforeFormatAndSort() {
        let groupID = UUID()
        let epubInGroup = Book(title: "甲", format: .epub, storedFileName: "a.epub", groupID: groupID)
        let pdfInGroup = Book(title: "乙", format: .pdf, storedFileName: "b.pdf", groupID: groupID)
        let loose = Book(title: "丙", format: .epub, storedFileName: "c.epub")

        let result = LibraryFiltering.apply(
            books: [epubInGroup, pdfInGroup, loose],
            searchText: "",
            formatFilter: .epub,
            sortOrder: .title,
            groupFilter: .group(groupID)
        )

        XCTAssertEqual(result.map(\.displayTitle), ["甲"])
    }

    func testGroupFilterStillHonoursSearchText() {
        let groupID = UUID()
        let matched = Book(title: "星星", format: .epub, storedFileName: "a.epub", groupID: groupID)
        let unmatched = Book(title: "月亮", format: .epub, storedFileName: "b.epub", groupID: groupID)

        let result = LibraryFiltering.apply(
            books: [matched, unmatched],
            searchText: "星星",
            formatFilter: .all,
            sortOrder: .title,
            groupFilter: .group(groupID)
        )

        XCTAssertEqual(result.map(\.displayTitle), ["星星"])
    }

    // MARK: - 命名规则

    func testGroupNameIsTrimmedAndCapped() {
        XCTAssertEqual(ShelfGroupRules.normalizedName("  小说  "), "小说")
        XCTAssertNil(ShelfGroupRules.normalizedName("   "))
        XCTAssertNil(ShelfGroupRules.normalizedName(""))

        let longName = String(repeating: "很", count: 40)
        XCTAssertEqual(ShelfGroupRules.normalizedName(longName)?.count, 20)
    }

    func testGroupNameReplacesNewlines() {
        XCTAssertEqual(ShelfGroupRules.normalizedName("小说\n合集"), "小说 合集")
    }

    func testDuplicateGroupNameGetsSuffix() {
        XCTAssertEqual(ShelfGroupRules.uniqueName("小说", existing: ["技术"]), "小说")
        XCTAssertEqual(ShelfGroupRules.uniqueName("小说", existing: ["小说"]), "小说 2")
        XCTAssertEqual(ShelfGroupRules.uniqueName("小说", existing: ["小说", "小说 2"]), "小说 3")
        XCTAssertEqual(ShelfGroupRules.uniqueName("   ", existing: []), "未命名分组")
    }

    // MARK: - 排序与计数

    func testGroupsSortByIndexThenCreation() {
        let later = ShelfGroup(name: "后", sortIndex: 2)
        let first = ShelfGroup(name: "前", sortIndex: 0)
        let middle = ShelfGroup(name: "中", sortIndex: 1)

        XCTAssertEqual(ShelfGroupRules.sorted([later, middle, first]).map(\.name), ["前", "中", "后"])
    }

    func testSameSortIndexFallsBackToCreationDate() {
        let older = ShelfGroup(
            name: "旧",
            sortIndex: 0,
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let newer = ShelfGroup(
            name: "新",
            sortIndex: 0,
            createdAt: Date(timeIntervalSince1970: 200)
        )

        XCTAssertEqual(ShelfGroupRules.sorted([newer, older]).map(\.name), ["旧", "新"])
    }

    func testNextSortIndexContinuesAfterHighest() {
        XCTAssertEqual(ShelfGroupRules.nextSortIndex(for: []), 0)
        XCTAssertEqual(
            ShelfGroupRules.nextSortIndex(for: [
                ShelfGroup(name: "甲", sortIndex: 0),
                ShelfGroup(name: "乙", sortIndex: 7),
            ]),
            8
        )
    }

    func testBookCountOnlyCountsThatGroup() {
        let groupID = UUID()
        let otherID = UUID()
        let books = [
            Book(title: "甲", format: .epub, storedFileName: "a.epub", groupID: groupID),
            Book(title: "乙", format: .epub, storedFileName: "b.epub", groupID: groupID),
            Book(title: "丙", format: .epub, storedFileName: "c.epub", groupID: otherID),
            Book(title: "丁", format: .txt, storedFileName: "d.txt"),
        ]

        XCTAssertEqual(ShelfGroupRules.bookCount(in: groupID, books: books), 2)
        XCTAssertEqual(ShelfGroupRules.bookCount(in: otherID, books: books), 1)
    }
}

@MainActor
final class ShelfGroupAdminTests: XCTestCase {
    func testRenameKeepsCleanName() {
        XCTAssertEqual(
            ShelfGroupRules.renamed(" 新名字 ", current: "旧名字", otherNames: ["技术"]),
            "新名字"
        )
    }

    func testRenameFallsBackToCurrentNameWhenInputIsBlank() {
        XCTAssertEqual(ShelfGroupRules.renamed("   ", current: "旧名字", otherNames: []), "旧名字")
    }

    func testRenameAvoidsCollisionWithOtherGroups() {
        XCTAssertEqual(
            ShelfGroupRules.renamed("技术", current: "小说", otherNames: ["技术"]),
            "技术 2"
        )
    }

    func testMoveGroupToFrontAndBack() {
        let a = UUID(), b = UUID(), c = UUID()
        XCTAssertEqual(
            ShelfGroupRules.moving([a, b, c], moved: c, before: a),
            [c, a, b]
        )
        XCTAssertEqual(
            ShelfGroupRules.moving([a, b, c], moved: a, before: c),
            [b, a, c]
        )
    }

    func testMoveGroupBackwardsFromFrontLandsBeforeTarget() {
        let a = UUID(), b = UUID(), c = UUID()
        // 移除 a 之后数组变成 [b, c]，目标 c 现在下标 1，结果是 [b, a, c]。
        XCTAssertEqual(ShelfGroupRules.moving([a, b, c], moved: a, before: c), [b, a, c])
    }

    func testMoveUnknownGroupReturnsNil() {
        let a = UUID()
        XCTAssertNil(ShelfGroupRules.moving([a], moved: UUID(), before: a))
        XCTAssertNil(ShelfGroupRules.moving([a], moved: a, before: a))
    }
}
