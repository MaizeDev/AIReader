import ReadiumShared
import XCTest

@testable import AIReader

final class EPUBSpeechAnchorTests: XCTestCase {
    func testCandidatesStrictlyMatchHrefEvenWhenNextChapterProgressionIsCloser() {
        let current = epubVisibleTestAnchor(10, progression: 0.490)
        let next = epubVisibleTestAnchor(20, href: "next.xhtml", progression: 0.500)
        let resolver = EPUBVisibleSpeechAnchors(at: epubVisibleTestAnchor(0, progression: 0.499).locator, anchors: [current, next])
        XCTAssertEqual(resolver.candidates, [current])
        XCTAssertEqual(resolver.visibleAnchors(from: [0]), [current])
    }

    func testMissingProgressionDoesNotPreventExactDOMCandidates() {
        let anchor = epubVisibleTestAnchor(10, progression: nil)
        let resolver = EPUBVisibleSpeechAnchors(at: anchor.locator, anchors: [anchor])
        XCTAssertEqual(resolver.candidates, [anchor])
        XCTAssertNotNil(resolver.script)
    }

    func testMissingSelectorOrTextIsIgnoredWithoutChapterFallback() {
        let anchors = [epubVisibleTestAnchor(0, selector: nil), epubVisibleTestAnchor(10, text: ""), epubVisibleTestAnchor(20, href: "next.xhtml")]
        let resolver = EPUBVisibleSpeechAnchors(at: epubVisibleTestAnchor(0).locator, anchors: anchors)
        XCTAssertTrue(resolver.candidates.isEmpty)
        XCTAssertNil(resolver.script)
    }

    func testPreservesExtractionOrderInsteadOfSortingProgression() {
        let anchors = [epubVisibleTestAnchor(0, progression: 0.9), epubVisibleTestAnchor(10, progression: 0.1)]
        let resolver = EPUBVisibleSpeechAnchors(at: anchors[0].locator, anchors: anchors)
        XCTAssertEqual(resolver.visibleAnchors(from: [0, 1]), anchors)
    }

    func testRejectsNonIntegerBoolOutOfRangeAndMalformedResults() {
        let anchor = epubVisibleTestAnchor(0)
        let resolver = EPUBVisibleSpeechAnchors(at: anchor.locator, anchors: [anchor])
        let invalid: [Any] = [[true], [false], [0.5], [-1], [1], [Double.nan], [Double.infinity], ["0"], [NSNull()], [0, 0], [0, true], "0", NSNull()]
        for result in invalid { XCTAssertNil(resolver.visibleAnchors(from: result)) }
        XCTAssertEqual(resolver.visibleAnchors(from: [NSNumber(value: 0)]), [anchor])
        XCTAssertEqual(resolver.visibleAnchors(from: [Any]()), [])
    }

    func testVisibleCurrentAnchorDoesNotRewindToFirstVisibleAnchor() {
        let first = epubVisibleTestAnchor(0)
        let current = epubVisibleTestAnchor(10)
        XCTAssertNil(EPUBVisibleSpeechAnchors.pageTurnTarget(in: [first, current], current: current))
        XCTAssertEqual(EPUBVisibleSpeechAnchors.pageTurnTarget(in: [first], current: current), first)
        XCTAssertNil(EPUBVisibleSpeechAnchors.pageTurnTarget(in: [], current: current))
    }

    func testOffsetLookupRemainsUnchanged() {
        let anchors = [epubVisibleTestAnchor(0), epubVisibleTestAnchor(50), epubVisibleTestAnchor(100)]
        XCTAssertNil(EPUBSpeechAnchor.at(-1, in: anchors))
        XCTAssertEqual(EPUBSpeechAnchor.at(75, in: anchors), anchors[1])
        XCTAssertEqual(EPUBSpeechAnchor.at(1000, in: anchors), anchors[2])
    }
}

func epubVisibleTestAnchor(
    _ offset: Int, href: String = "current.xhtml", selector: String? = "p", text: String = "body",
    progression: Double? = nil
) -> EPUBSpeechAnchor {
    EPUBSpeechAnchor(offset: offset, locator: Locator(
        href: URL(string: href)!, mediaType: .xhtml,
        locations: .init(totalProgression: progression, otherLocations: selector.map { ["cssSelector": .string($0)] } ?? [:]),
        text: .init(highlight: text)
    ))
}
