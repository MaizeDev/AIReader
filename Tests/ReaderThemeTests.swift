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
    func testTextContrastOnPageAndSpokenSentence() throws {
        func luminance(_ color: UIColor, _ traits: UITraitCollection, on background: UIColor? = nil) -> CGFloat {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a))
            if let background {
                var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
                XCTAssertTrue(background.resolvedColor(with: traits).getRed(&br, green: &bg, blue: &bb, alpha: &ba))
                r = r * a + br * (1 - a)
                g = g * a + bg * (1 - a)
                b = b * a + bb * (1 - a)
            }
            func linear(_ x: CGFloat) -> CGFloat {
                x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let chapter = SourceChapter(title: "标题", locator: "text", paragraphs: [SourceTextBlock(text: "灯塔", locator: "p")])
        let index = DocumentIndex(document: SentenceSegmentationService().makeDocument(bookID: UUID(), chapters: [chapter]))
        let span = TextAnchor(0)..<TextAnchor(0, offset: 2)
        let page = ReaderPagination.Page(chapter: 0, start: span.lowerBound, end: span.upperBound)
        let layout = ReaderPagination.Layout(size: CGSize(width: 300, height: 500), fontSize: 22, spacing: 8)
        let mark = ReaderHighlight(excerpt: "灯塔", location: .text(span))
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for theme in ReaderTheme.allCases {
                let text = page.attributedText(in: index, layout: layout, theme: theme, highlights: [mark])
                let yellow = try XCTUnwrap(text.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? UIColor)
                for (layer, foreground, color) in [
                    ("正文", theme.foregroundUIColor, theme.backgroundUIColor),
                    ("朗读", theme.foregroundUIColor, theme.highlightUIColor),
                    ("选区标记", theme.foregroundUIColor, yellow),
                    ("页码", UIColor(theme.secondaryForeground), theme.backgroundUIColor),
                ] {
                    let ink = luminance(foreground, traits)
                    let fill = luminance(color, traits, on: theme.backgroundUIColor)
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
