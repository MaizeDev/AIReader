import SwiftUI
import XCTest
@testable import AIReader

final class ReaderThemeTests: XCTestCase {
    func testLegacyStorageValuesMapToNewPresets() {
        XCTAssertEqual(ReaderTheme.legacy("night"), .quiet)
        XCTAssertEqual(ReaderTheme.legacy("sepia"), .calm)
        XCTAssertEqual(ReaderTheme.legacy("paper"), .paper)
        XCTAssertEqual(ReaderTheme.legacy("focus"), .focus)
        XCTAssertNil(ReaderTheme.legacy("unknown"))
    }

    func testPresetsCarryReadiumThemeAndTypography() {
        XCTAssertEqual(ReaderTheme.quiet.readiumTheme, .dark)
        XCTAssertEqual(ReaderTheme.calm.readiumTheme, .sepia)
        XCTAssertEqual(ReaderTheme.original.readiumTheme, .light)
        XCTAssertEqual(ReaderTheme.focus.readiumTheme, .light)

        XCTAssertFalse(ReaderTheme.quiet.prefersSerif)
        XCTAssertFalse(ReaderTheme.quiet.prefersBold)
        XCTAssertEqual(ReaderTheme.quiet.prefersLineSpacing, 12)
        XCTAssertTrue(ReaderTheme.bold.prefersBold)
        XCTAssertTrue(ReaderTheme.original.prefersSerif)
    }

    func testAllThemeCards() {
        XCTAssertEqual(ReaderTheme.allCases.map(\.title), ["原著", "静谧", "纸张", "粗体", "柔和", "专注"])
    }
}
