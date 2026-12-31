import XCTest

@testable import AIReader

final class SpeechSegmenterTests: XCTestCase {
    func testSentencePackingAndHardSplitTailKeepBookmarkIndices() {
        let text = "　甲。 乙！丙丁戊己庚？ 辛。\r\n\t壬； 癸…\r末"
        XCTAssertEqual(SpeechSegmenter.details(of: text, maxLength: 4), [
            .init(text: "甲。乙！", location: 1),
            .init(text: "丙丁戊己", location: 6),
            .init(text: "庚？", location: 10),
            .init(text: "辛。", location: 13),
            .init(text: "壬；癸…", location: 18),
            .init(text: "末", location: 24),
        ])
    }

    func testHardSplitKeepsMixedGraphemesAndOriginalUTF16Offsets() {
        let unit = "e\u{301}👩🏽‍🚀🇨🇳𠮷"
        let sentence = String(repeating: unit, count: 301)
        let segments = SpeechSegmenter.details(of: "\r\n\u{a0}" + sentence + "　\t")
        XCTAssertEqual(Array(segments.map(\.text).joined().utf8), Array(sentence.utf8))
        XCTAssertEqual(segments.map { $0.text.count }, [600, 600, 4])
        XCTAssertEqual(segments.map(\.location), [3, 2253, 4503])
        XCTAssertEqual(segments.last?.text, unit)
    }

    func testShortFirstSegmentReprocessesFollowingWholeSentenceAtRegularLimit() {
        let text = "甲。 乙丙丁。 戊。"
        XCTAssertEqual(SpeechSegmenter.details(of: text, maxLength: 6, firstMaxLength: 3), [
            .init(text: "甲。", location: 0), .init(text: "乙丙丁。戊。", location: 3),
        ])
    }

    func testShortFirstHardSplitKeepsWholeGraphemesAndThenUsesRegularLimit() {
        let unit = "e\u{301}👩🏽‍🚀🇨🇳𠮷"
        let sentence = String(repeating: unit, count: 9)
        let segments = SpeechSegmenter.details(of: "\r\n　" + sentence, maxLength: 12, firstMaxLength: 4)
        XCTAssertEqual(segments.map { $0.text.count }, [4, 12, 12, 8])
        XCTAssertEqual(segments.map(\.location), [3, 18, 63, 108])
        XCTAssertEqual(Array(segments.map(\.text).joined().utf8), Array(sentence.utf8))
    }

    func testNonpositiveLimitStillKeepsWholeGraphemes() {
        let text = "🇨🇳\u{301}甲"
        XCTAssertEqual(SpeechSegmenter.details(of: text, maxLength: 0), [
            .init(text: "🇨🇳\u{301}", location: 0), .init(text: "甲", location: 5),
        ])
    }

    func testTrimmingKeepsInternalSpacesAndLegacyLeadingOffsets() {
        let text = "\t　\u{a0}甲 乙。\u{200B} 丁！\u{2028}戊\u{2029}"
        XCTAssertEqual(SpeechSegmenter.details(of: text, maxLength: 4), [
            .init(text: "甲 乙。", location: 3), .init(text: "丁！戊", location: 7),
        ])
    }

    func testTrimmedCombiningMarkDoesNotOvercountJoinedSentence() {
        let text = "甲。 \u{301}！乙。"
        XCTAssertEqual(SpeechSegmenter.segments(of: text, maxLength: 5), ["甲。\u{301}！乙。"])
    }

    func testManyParagraphsKeepDistinctOffsetsAcrossEmptyLines() {
        let text = String(repeating: "\r\n  𠮷。\r\n", count: 5_000)
        let segments = SpeechSegmenter.details(of: text)
        XCTAssertEqual(segments.count, 5_000)
        XCTAssertEqual(segments.last, .init(text: "𠮷。", location: 4_999 * 9 + 4))
    }

    func testCancelledTaskReturnsNoSegments() async {
        let result = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return SpeechSegmenter.details(of: "首段。\n次段。")
        }.value
        XCTAssertTrue(result.isEmpty)
    }

    func testCancellationAtFinalCheckDiscardsShortBook() {
        var checks = 0
        let segments = SpeechSegmenter.details(of: "甲。\n乙。") {
            checks += 1
            return checks == 2
        }
        XCTAssertEqual(checks, 2)
        XCTAssertTrue(segments.isEmpty)
    }

    func testCancellationDuringScanDiscardsCompletedParagraphs() {
        // 无需等待线程调度：在同一长句的扫描中取消，此时首段已生成，还未进入硬切。
        let text = "首段。\n" + String(repeating: "长", count: 10_000)
        var checks = 0
        let segments = SpeechSegmenter.details(of: text, maxLength: 20_000) {
            checks += 1
            return checks == 3
        }
        XCTAssertEqual(checks, 3)
        XCTAssertTrue(segments.isEmpty)
    }

    func testCancellationDuringHardSplitOrWhitespaceTrimDiscardsAllChunks() {
        // 输入少于一次扫描间隔，在硬切或裁剪循环中触发取消。
        for character in ["长", "　"] {
            let text = "首。\n" + String(repeating: character, count: 400)
            var checks = 0
            let segments = SpeechSegmenter.details(of: text, maxLength: 10) {
                checks += 1
                return checks == 5
            }
            XCTAssertEqual(checks, 5)
            XCTAssertTrue(segments.isEmpty)
        }
    }
}
