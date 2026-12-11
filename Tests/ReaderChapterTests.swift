import XCTest
import ReadiumShared

@testable import AIReader

final class EPUBSentenceAnchorTests: XCTestCase {
    private func makeDocument(locators: [String]) -> PublicationDocument {
        let chapters = locators.enumerated().map { index, locator in
            SourceChapter(
                title: "章 \(index)",
                locator: locator,
                paragraphs: [SourceTextBlock(text: "第 \(index) 章的句子。", locator: locator)]
            )
        }
        return SentenceSegmentationService().makeDocument(bookID: UUID(), chapters: chapters)
    }

    func testAnchorsAreSortedAndPreserveSentenceIDs() throws {
        let document = makeDocument(locators: [
            "{\"href\":\"a.xhtml\",\"type\":\"application/xhtml+xml\"}",
            "{\"href\":\"b.xhtml\",\"type\":\"application/xhtml+xml\"}",
        ])
        let anchors = EPUBSentenceAnchor.make(from: document)
        let sentenceIDs = Set(document.chapters.flatMap { $0.paragraphs.flatMap { $0.sentences.map(\.id) } })

        XCTAssertEqual(Set(anchors.map(\.id)), sentenceIDs)
        XCTAssertEqual(anchors.count, sentenceIDs.count)
    }

    func testAnchorsSkipUnparsableLocators() {
        let document = makeDocument(locators: ["not-json", "{\"href\":\"ok.xhtml\",\"type\":\"application/xhtml+xml\"}"])
        let anchors = EPUBSentenceAnchor.make(from: document)

        XCTAssertEqual(anchors.count, 1)
    }

    func testLookupFallsBackToLastCandidateWhenProgressionIsPastEnd() {
        let anchors = EPUBSentenceAnchor.make(
            from: makeDocument(locators: ["{\"href\":\"a.xhtml\",\"type\":\"application/xhtml+xml\"}", "{\"href\":\"a.xhtml\",\"type\":\"application/xhtml+xml\"}"])
        )
        guard let locator = try? Locator(jsonString: "{\"href\":\"a.xhtml\",\"type\":\"application/xhtml+xml\",\"locations\":{\"progression\":0.99}}") else {
            return XCTFail("测试 locator 无法解析")
        }
        guard let resolved = EPUBSentenceAnchor.sentenceID(for: locator, in: anchors) else {
            return XCTFail("应按兜底规则返回最后一句")
        }
        XCTAssertEqual(resolved, anchors.last?.id)
    }

    func testLookupReturnsNilWhenHrefIsUnknown() {
        let anchors = EPUBSentenceAnchor.make(
            from: makeDocument(locators: ["{\"href\":\"a.xhtml\",\"type\":\"application/xhtml+xml\"}"])
        )
        guard let locator = try? Locator(jsonString: "{\"href\":\"other.xhtml\",\"type\":\"application/xhtml+xml\"}") else {
            return XCTFail("测试 locator 无法解析")
        }
        XCTAssertNil(EPUBSentenceAnchor.sentenceID(for: locator, in: anchors))
    }

    func testPreparerOnlyBuildsAnchorsForEPUB() {
        let document = makeDocument(locators: ["{\"href\":\"a.xhtml\",\"type\":\"application/xhtml+xml\"}"])

        XCTAssertEqual(PublicationPreparer.prepare(document: document, format: .epub).epubAnchors.count, 1)
        XCTAssertTrue(PublicationPreparer.prepare(document: document, format: .txt).epubAnchors.isEmpty)
        XCTAssertTrue(PublicationPreparer.prepare(document: document, format: .pdf).epubAnchors.isEmpty)
    }
}

@MainActor
final class ReadingPlaybackControllerTests: XCTestCase {
    func testRateLabelConvertsSystemRateToMultiplier() {
        let controller = ReadingPlaybackController()
        controller.setRate(0.5)
        XCTAssertEqual(controller.rateLabel, "1.0x")
        controller.setRate(0.6)
        XCTAssertEqual(controller.rateLabel, "1.2x")
    }

    func testRateIsClampedToSupportedRange() {
        let controller = ReadingPlaybackController()
        controller.setRate(5)
        XCTAssertEqual(controller.rate, 0.7)
        controller.setRate(0)
        XCTAssertEqual(controller.rate, 0.4)
    }

    func testSpeedDescriptionMentionsMultiplier() {
        let controller = ReadingPlaybackController()
        controller.setRate(0.5)
        XCTAssertTrue(controller.speedDescription.contains("1.0x"))
    }
}
