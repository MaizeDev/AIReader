import XCTest

@testable import AIReader

final class ReaderTypographyRulesTests: XCTestCase {
    func testFontScaleMovesExactlyOneTickAndStopsAtLimits() {
        for tick in 8...16 {
            let scale = Double(tick) / 10
            XCTAssertEqual(ReaderTypographyRules.steppedFontScale(scale, larger: true), Double(min(tick + 1, 16)) / 10)
            XCTAssertEqual(ReaderTypographyRules.steppedFontScale(scale, larger: false), Double(max(tick - 1, 8)) / 10)
        }
    }

    func testFontScaleRoundTripFromLegacyValue() {
        var scale = 1.0000000001
        for _ in 0..<6 { scale = ReaderTypographyRules.steppedFontScale(scale, larger: true) }
        XCTAssertEqual(scale, 1.6)
        for _ in 0..<6 { scale = ReaderTypographyRules.steppedFontScale(scale, larger: false) }
        XCTAssertEqual(scale, 1)
    }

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
