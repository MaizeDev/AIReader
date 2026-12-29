import XCTest

@testable import AIReader

final class BookDisplayMetadataTests: XCTestCase {
    func testSeriesBracketIsRemovedFromTitle() {
        XCTAssertEqual(
            BookDisplayMetadata.title(from: "卡拉马佐夫兄弟（中国翻译家译丛）"),
            "卡拉马佐夫兄弟"
        )
        XCTAssertEqual(
            BookDisplayMetadata.title(from: "活着 (余华作品系列)"),
            "活着"
        )
    }

    func testNonSeriesBracketIsKept() {
        XCTAssertEqual(BookDisplayMetadata.title(from: "三体（纪念版）"), "三体（纪念版）")
        XCTAssertEqual(BookDisplayMetadata.title(from: "The Lord of the Rings"), "The Lord of the Rings")
    }

    func testUnbalancedOrEmptyBracketDoesNotCrash() {
        XCTAssertNil(BookDisplayMetadata.trailingGroup(in: ""))
        XCTAssertNil(BookDisplayMetadata.trailingGroup(in: "（"))
        // 空括号没有可拆分内容，不应崩溃，标题保持原文。
        XCTAssertEqual(BookDisplayMetadata.title(from: "a（）"), "a（）")
    }

    func testAuthorTakesFirstAuthorAndStripsRoles() {
        XCTAssertEqual(
            BookDisplayMetadata.author(from: "（俄）陀思妥耶夫斯基著 耿济之译"),
            "陀思妥耶夫斯基"
        )
        XCTAssertEqual(
            BookDisplayMetadata.author(from: "曹雪芹、高鹗 著"),
            "曹雪芹"
        )
        XCTAssertEqual(
            BookDisplayMetadata.author(from: "[英] 乔治·奥威尔 著"),
            "乔治·奥威尔"
        )
        XCTAssertEqual(BookDisplayMetadata.author(from: ""), "")
    }

    func testAuthorWithoutChinesePattern() {
        XCTAssertEqual(BookDisplayMetadata.author(from: "Frank Herbert"), "Frank Herbert")
        XCTAssertEqual(BookDisplayMetadata.author(from: "Ursula K. Le Guin"), "Ursula K. Le Guin")
    }
}
