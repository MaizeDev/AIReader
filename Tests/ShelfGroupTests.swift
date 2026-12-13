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

    func testDraggingBackwardsLandsBeforeTarget() {
        let a = UUID(), b = UUID(), c = UUID()
        XCTAssertEqual(
            ShelfGroupRules.moving([a, b, c], moved: c, onto: a),
            [c, a, b]
        )
    }

    func testDraggingForwardsLandsAfterTarget() {
        let a = UUID(), b = UUID(), c = UUID()
        // 往右拖落在目标之后，否则把相邻前一项拖到后一项上会没有任何变化。
        XCTAssertEqual(
            ShelfGroupRules.moving([a, b, c], moved: a, onto: c),
            [b, c, a]
        )
        XCTAssertEqual(
            ShelfGroupRules.moving([a, b, c], moved: a, onto: b),
            [b, a, c]
        )
    }

    func testDraggingOntoItselfOrUnknownIDReturnsNil() {
        let a = UUID()
        XCTAssertNil(ShelfGroupRules.moving([a], moved: UUID(), onto: a))
        XCTAssertNil(ShelfGroupRules.moving([a], moved: a, onto: UUID()))
        XCTAssertNil(ShelfGroupRules.moving([a], moved: a, onto: a))
    }
}

@MainActor
final class ShelfGroupDragTests: XCTestCase {
    private func makeGroups(_ names: [String]) -> [ShelfGroup] {
        names.enumerated().map { offset, name in
            ShelfGroup(name: name, sortIndex: offset)
        }
    }

    /// 模拟一次拖拽：算出新顺序，写回连续序号，再按显示顺序读出来。
    private func dragging(_ groups: [ShelfGroup], moved: ShelfGroup, onto target: ShelfGroup) -> [String]? {
        let ordered = ShelfGroupRules.sorted(groups).map(\.id)
        guard let newOrder = ShelfGroupRules.moving(ordered, moved: moved.id, onto: target.id) else {
            return nil
        }
        for (offset, id) in newOrder.enumerated() {
            groups.first { $0.id == id }?.sortIndex = offset
        }
        return ShelfGroupRules.sorted(groups).map(\.name)
    }

    func testDraggingLastGroupToFront() {
        let groups = makeGroups(["甲", "乙", "丙"])
        XCTAssertEqual(dragging(groups, moved: groups[2], onto: groups[0]), ["丙", "甲", "乙"])
    }

    func testDraggingFirstGroupOntoSecondMovesItAfter() {
        let groups = makeGroups(["甲", "乙", "丙"])
        XCTAssertEqual(dragging(groups, moved: groups[0], onto: groups[1]), ["乙", "甲", "丙"])
    }

    func testDraggingFirstGroupOntoLastMovesItToTheEnd() {
        let groups = makeGroups(["甲", "乙", "丙"])
        XCTAssertEqual(dragging(groups, moved: groups[0], onto: groups[2]), ["乙", "丙", "甲"])
    }

    func testDraggingOntoItselfIsRejected() {
        let groups = makeGroups(["甲", "乙"])
        XCTAssertNil(dragging(groups, moved: groups[0], onto: groups[0]))
    }

    func testOrderStaysDenseAfterDrag() {
        let groups = makeGroups(["甲", "乙", "丙", "丁"])
        _ = dragging(groups, moved: groups[3], onto: groups[0])
        XCTAssertEqual(groups.map(\.sortIndex).sorted(), [0, 1, 2, 3])
    }
}
