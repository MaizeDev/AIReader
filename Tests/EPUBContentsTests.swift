import ReadiumShared
import XCTest

@testable import AIReader

final class EPUBContentsTests: XCTestCase {
    func testFlattenPreservesDepthOrderAndSkipsUntitled() {
        let links = [
            ReadiumShared.Link(href: "chapter1.xhtml", title: "第一章", children: [
                ReadiumShared.Link(href: "chapter1.xhtml#s1", title: "第一节"),
                ReadiumShared.Link(href: "chapter1.xhtml#s2", title: "第二节", children: [
                    ReadiumShared.Link(href: "chapter1.xhtml#s2a", title: "小节 A"),
                ]),
            ]),
            ReadiumShared.Link(href: "chapter2.xhtml", title: "  "),
            ReadiumShared.Link(href: "chapter3.xhtml", title: "第三章"),
        ]
        var counter = 0
        let entries = EPUBTOCEntry.flatten(links, counter: &counter)

        XCTAssertEqual(entries.map(\.title), ["第一章", "第一节", "第二节", "小节 A", "第三章"])
        XCTAssertEqual(EPUBTOCEntry.chapterTitles(entries), ["chapter1.xhtml": "第一章", "chapter3.xhtml": "第三章"])
        XCTAssertEqual(entries.map(\.depth), [0, 1, 1, 2, 0])
        // 无标题的 chapter2 计入了 id，但不会出现在结果里。
        XCTAssertEqual(entries.map(\.id), [0, 1, 2, 3, 5])
    }

    func testFlattenStopsAtDepthLimit() {
        var link = ReadiumShared.Link(href: "leaf.xhtml", title: "最深")
        // 构造超过 32 层的嵌套目录，确认不会无限递归。
        for depth in (0..<40).reversed() {
            link = ReadiumShared.Link(href: "level\(depth).xhtml", title: "第 \(depth) 层", children: [link])
        }
        var counter = 0
        let entries = EPUBTOCEntry.flatten([link], counter: &counter)
        XCTAssertEqual(entries.count, 32)
        XCTAssertEqual(entries.last?.depth, 31)
    }
}
