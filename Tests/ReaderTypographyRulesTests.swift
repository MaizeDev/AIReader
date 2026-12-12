import XCTest

@testable import AIReader

final class ReaderTypographyRulesTests: XCTestCase {
    func testUnknownOrMissingMarginFallsBackToStandard() {
        XCTAssertEqual(ReaderMargin.resolved(nil), .standard)
        XCTAssertEqual(ReaderMargin.resolved(""), .standard)
        XCTAssertEqual(ReaderMargin.resolved("huge"), .standard)
        XCTAssertEqual(ReaderMargin.resolved("wide"), .wide)
    }

    func testMarginWidthsIncreaseWithOption() {
        XCTAssertLessThan(ReaderMargin.narrow.horizontal, ReaderMargin.standard.horizontal)
        XCTAssertLessThan(ReaderMargin.standard.horizontal, ReaderMargin.wide.horizontal)
        XCTAssertEqual(ReaderMargin.default.horizontal, ReaderMargin.standard.horizontal)
    }

    func testMarginRawValuesAreStableForPersistence() {
        XCTAssertEqual(ReaderMargin.allCases.map(\.rawValue), ["narrow", "standard", "wide"])
    }

    func testEPUBLineHeightFollowsLineSpacingRange() {
        XCTAssertEqual(ReaderTypographyRules.epubLineHeight(forPointSpacing: 4), 1.1, accuracy: 0.0001)
        XCTAssertEqual(ReaderTypographyRules.epubLineHeight(forPointSpacing: 20), 2.0, accuracy: 0.0001)
        XCTAssertEqual(ReaderTypographyRules.epubLineHeight(forPointSpacing: 12), 1.55, accuracy: 0.0001)
    }

    func testEPUBLineHeightClampsOutOfRangeValues() {
        XCTAssertEqual(ReaderTypographyRules.epubLineHeight(forPointSpacing: -30), 1.1, accuracy: 0.0001)
        XCTAssertEqual(ReaderTypographyRules.epubLineHeight(forPointSpacing: 99), 2.0, accuracy: 0.0001)
    }

    func testMarginAccessibilityDescriptionReadsValue() {
        XCTAssertEqual(ReaderMargin.wide.accessibilityDescription, "宽，左右各 36 点")
    }
}
