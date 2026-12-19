import ReadiumNavigator
import ReadiumShared
import XCTest
@testable import AIReader

final class EPUBPositionTests: XCTestCase {
    private func locator(_ href: String, _ progress: Double?, _ position: Int? = nil) -> Locator {
        Locator(href: ReadiumShared.Link(href: href, mediaType: .xhtml).url(), mediaType: .xhtml,
                locations: .init(progression: progress, position: position))
    }

    func testPositionWithoutProgressionUsesOneBasedPublicationPosition() {
        let positions = EPUBPositions([locator("a.xhtml", 0, 1), locator("a.xhtml", 0.4, 2),
                                       locator("a.xhtml", 0.7, 3), locator("b.xhtml", 0, 4)])
        XCTAssertEqual(positions.index(of: locator("a.xhtml", nil, 3)), 2)
        XCTAssertEqual(positions.index(of: locator("a.xhtml", 0.39, 2)), 1)
        XCTAssertEqual(positions.index(of: locator("a.xhtml#part", 0.8)), 2)
        XCTAssertEqual(positions.index(of: locator("a.xhtml", 0.45, 4)), 1)
        XCTAssertEqual(positions.index(of: locator("b.xhtml", nil, 2)), 3)
        XCTAssertEqual(positions.index(of: locator("a.xhtml", 0.75, Int.min)), 2)
        XCTAssertNil(positions.index(of: locator("other.xhtml", 0.75, 3)))
    }

    func testExplicitJumpAcceptsActualScreenOfFragmentButNotAnotherResource() {
        let chapter = locator("a.xhtml#middle", nil)
        let jump = EPUBNavigationTarget(locator: chapter, explicit: true)
        XCTAssertFalse(jump.matches(locator("b.xhtml", 0)))
        XCTAssertTrue(jump.matches(locator("a.xhtml", 0.6)))
        let follow = EPUBNavigationTarget(locator: locator("a.xhtml#middle", 0.65))
        XCTAssertFalse(follow.matches(locator("a.xhtml", 0.2)))
        XCTAssertTrue(follow.matches(locator("a.xhtml", 0.64)))
        XCTAssertFalse(follow.explicit)
        XCTAssertNotEqual(follow.id, jump.id)
    }

    func testVisibilityUsesMatchingResourceNotBookProgression() {
        let visible = NavigatorViewport(resources: [
            .init(href: locator("a.xhtml", nil).href, progression: 0.8...1),
            .init(href: locator("b.xhtml", nil).href, progression: 0...0.1),
        ], progression: 0.38...0.42)
        XCTAssertTrue(BookReaderView.isVisible(locator("a.xhtml", 0.9), in: visible))
        XCTAssertTrue(BookReaderView.isVisible(locator("b.xhtml#section", 0.05), in: visible))
        XCTAssertFalse(BookReaderView.isVisible(locator("a.xhtml", 0.4), in: visible))
        XCTAssertFalse(BookReaderView.isVisible(locator("c.xhtml", 0.4), in: visible))
        XCTAssertFalse(BookReaderView.isVisible(locator("a.xhtml", nil), in: visible))
    }
}
