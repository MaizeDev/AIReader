import XCTest

@testable import AIReader

final class PublicationContentsTests: XCTestCase {
    private func node(_ title: String, locator: String? = "{}", children: [ContentsNode] = []) -> ContentsNode {
        ContentsNode(title: title, locatorJSON: locator, children: children)
    }

    // MARK: - 摊平规则

    func testFlatListKeepsOrder() {
        let items = PublicationContentsFlattener.flatten([
            node("第一章"),
            node("第二章"),
        ])

        XCTAssertEqual(items.map(\.title), ["第一章", "第二章"])
        XCTAssertEqual(items.map(\.depth), [0, 0])
    }

    func testNestedChaptersIndentOneLevel() {
        let items = PublicationContentsFlattener.flatten([
            node("第一部", children: [
                node("第一章"),
                node("第二章", children: [node("第一节")]),
            ]),
        ])

        XCTAssertEqual(items.map(\.title), ["第一部", "第一章", "第二章", "第一节"])
        XCTAssertEqual(items.map(\.depth), [0, 1, 1, 2])
    }

    func testUntitledGroupingNodeIsSkippedWithoutAddingIndent() {
        // 没有标题的分组不该占一行，也不该让子项多缩进一级。
        let items = PublicationContentsFlattener.flatten([
            node("", children: [node("第一章"), node("第二章")]),
        ])

        XCTAssertEqual(items.map(\.title), ["第一章", "第二章"])
        XCTAssertEqual(items.map(\.depth), [0, 0])
    }

    func testTitleIsTrimmedAndWhitespaceOnlyTitleIsSkipped() {
        let items = PublicationContentsFlattener.flatten([
            node("  第一章  "),
            node("   ", children: [node("第二章")]),
        ])

        XCTAssertEqual(items.map(\.title), ["第一章", "第二章"])
        // 空白标题等价于无标题分组：子项保持原层级，不多缩进。
        XCTAssertEqual(items.map(\.depth), [0, 0])
    }

    func testItemCountIsCapped() {
        let many = (0 ..< 40).map { node("第 \($0) 节") }
        let items = PublicationContentsFlattener.flatten(many, maximumItems: 10)

        XCTAssertEqual(items.count, 10)
        XCTAssertEqual(items.last?.title, "第 9 节")
    }

    func testDepthIsClampedByFlattener() {
        var deep = node("最深处")
        for level in 0 ..< 8 {
            deep = node("第 \(level) 层", children: [deep])
        }

        let items = PublicationContentsFlattener.flatten([deep], maximumDepth: 2)

        XCTAssertEqual(items.map(\.depth), [0, 1, 2, 2, 2, 2, 2, 2, 2])
    }

    func testLocatorIsCarriedThrough() {
        let items = PublicationContentsFlattener.flatten([
            node("可跳转", locator: #"{"href":"chapter1.xhtml","type":"application/xhtml+xml"}"#),
            node("不可跳转", locator: nil),
        ])

        XCTAssertNotNil(items[0].locatorJSON)
        XCTAssertNil(items[1].locatorJSON)
    }

    // MARK: - 值模型

    func testItemClampsDepthAndComputesIndentation() {
        XCTAssertEqual(PublicationContentsItem(title: "x", depth: -3, locatorJSON: nil).depth, 0)
        XCTAssertEqual(PublicationContentsItem(title: "x", depth: 99, locatorJSON: nil).depth, 4)
        XCTAssertEqual(PublicationContentsItem(title: "x", depth: 2, locatorJSON: nil).indentation, 28)
    }

    func testEmptyTreeProducesNoItems() {
        XCTAssertTrue(PublicationContentsFlattener.flatten([]).isEmpty)
        XCTAssertTrue(PublicationContentsFlattener.flatten([node("", children: [])]).isEmpty)
    }
}
