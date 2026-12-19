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
        XCTAssertFalse(ReaderTheme.paper.prefersSerif)
        XCTAssertEqual(ReaderTheme.paper.prefersLineSpacing, 8)
        XCTAssertTrue(ReaderTheme.bold.prefersBold)
        XCTAssertTrue(ReaderTheme.original.prefersSerif)
    }

    @MainActor
    func testTextContrastOnPageAndSpokenSentence() {
        func luminance(_ color: UIColor, _ traits: UITraitCollection) -> CGFloat {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a))
            func linear(_ x: CGFloat) -> CGFloat {
                x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for theme in ReaderTheme.allCases {
                let ink = luminance(theme.foregroundUIColor, traits)
                for (layer, color) in [("正文", theme.backgroundUIColor), ("朗读", theme.highlightUIColor)] {
                    let fill = luminance(color, traits)
                    let ratio = (max(ink, fill) + 0.05) / (min(ink, fill) + 0.05)
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(theme.title) / \(style.rawValue) / \(layer)")
                }
            }
        }
    }

    func testAllThemeCards() {
        XCTAssertEqual(ReaderTheme.allCases.map(\.title), ["原著", "静谧", "纸张", "粗体", "柔和", "专注"])
    }
}
