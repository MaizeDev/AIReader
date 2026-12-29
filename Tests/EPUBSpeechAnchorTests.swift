import ReadiumShared
import XCTest

@testable import AIReader

final class EPUBSpeechAnchorTests: XCTestCase {
    /// 按全书进度找最近的朗读锚点。
    func testNearestByTotalProgression() {
        let anchors = [
            EPUBSpeechAnchor(offset: 0, locator: locator(progression: 0.0)),
            EPUBSpeechAnchor(offset: 50, locator: locator(progression: 0.5)),
            EPUBSpeechAnchor(offset: 100, locator: locator(progression: 1.0)),
        ]
        XCTAssertEqual(EPUBSpeechAnchor.nearest(to: locator(progression: 0.6), in: anchors)?.offset, 50)
        XCTAssertEqual(EPUBSpeechAnchor.nearest(to: locator(progression: 0.1), in: anchors)?.offset, 0)
        XCTAssertEqual(EPUBSpeechAnchor.nearest(to: locator(progression: 0.9), in: anchors)?.offset, 100)
    }

    /// 目标位置没有全书进度时应返回 nil（调用方应忽略本次位置变化）。
    func testNilTargetProgressionReturnsNil() {
        let anchors = [EPUBSpeechAnchor(offset: 0, locator: locator(progression: 0.0))]
        XCTAssertNil(EPUBSpeechAnchor.nearest(to: locator(progression: nil), in: anchors))
    }

    /// 锚点本身缺少全书进度时不参与匹配。
    func testAnchorsWithoutProgressionAreSkipped() {
        let anchors = [
            EPUBSpeechAnchor(offset: 0, locator: locator(progression: nil)),
            EPUBSpeechAnchor(offset: 10, locator: locator(progression: 0.5)),
        ]
        XCTAssertEqual(EPUBSpeechAnchor.nearest(to: locator(progression: 0.6), in: anchors)?.offset, 10)
    }

    /// 相同进度时优先选择 href 相同的锚点。
    func testTieBreaksToMatchingHref() {
        let hrefA = URL(string: "a.xhtml")!
        let hrefB = URL(string: "b.xhtml")!
        let anchors = [
            EPUBSpeechAnchor(offset: 1, locator: locator(href: hrefA, progression: 0.5)),
            EPUBSpeechAnchor(offset: 2, locator: locator(href: hrefB, progression: 0.5)),
        ]
        XCTAssertEqual(EPUBSpeechAnchor.nearest(to: locator(href: hrefA, progression: 0.5), in: anchors)?.offset, 1)
    }

    private func locator(href: URL = URL(string: "chapter.xhtml")!, progression: Double?) -> Locator {
        Locator(
            href: href,
            mediaType: MediaType("application/xhtml+xml")!,
            locations: .init(totalProgression: progression)
        )
    }
}
