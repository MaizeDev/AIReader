import SwiftUI
import UIKit
import XCTest

@testable import AIReader

final class CoverColorSamplerTests: XCTestCase {
    /// 取颜色亮度，用来判断渐变上下两端的明暗关系。
    private func brightness(_ color: Color) -> CGFloat {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return 0.299 * red + 0.587 * green + 0.114 * blue
    }

    private func solidImage(_ color: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        return renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    func testFallbackGradientHasTwoStepsAndTopIsLighter() {
        let colors = CoverColorSampler.gradientColors(for: nil, fallback: Palette.cover(forTitle: "长夜"))

        XCTAssertEqual(colors.count, 2)
        XCTAssertGreaterThan(brightness(colors[0]), brightness(colors[1]))
    }

    func testDifferentTitlesProduceDifferentFallbackGradients() {
        // 占位色按书名取模挑选，两本书不是同一个颜色时渐变也必须不同。
        let first = CoverColorSampler.gradientColors(for: nil, fallback: Palette.cover(forTitle: "A"))
        let second = CoverColorSampler.gradientColors(for: nil, fallback: Palette.cover(forTitle: "B"))

        XCTAssertNotEqual(brightness(first[1]), brightness(second[1]))
    }

    func testBrightCoverCannotProduceABrightPlaybackBackdrop() {
        for color in [UIColor.white, .yellow, .cyan] {
            let stops = CoverColorSampler.gradientColors(for: solidImage(color), fallback: .white)
            for stop in stops { XCTAssertLessThanOrEqual(brightness(stop), 0.551) }
        }
    }

    func testCoverImageDrivesGradientHue() {
        // 纯红封面的平均色应偏红：红色分量明显高于蓝色分量。
        let red = CoverColorSampler.gradientColors(for: solidImage(.red), fallback: .black)
        let top = UIColor(red[0])

        var redComponent: CGFloat = 0
        var greenComponent: CGFloat = 0
        var blueComponent: CGFloat = 0
        var alpha: CGFloat = 0
        top.getRed(&redComponent, green: &greenComponent, blue: &blueComponent, alpha: &alpha)

        XCTAssertGreaterThan(redComponent, blueComponent)
    }

    func testSameInputProducesSameGradient() {
        let fallback = Palette.cover(forTitle: "稳定")
        let first = CoverColorSampler.gradientColors(for: nil, fallback: fallback)
        let second = CoverColorSampler.gradientColors(for: nil, fallback: fallback)

        XCTAssertEqual(brightness(first[0]), brightness(second[0]), accuracy: 0.001)
        XCTAssertEqual(brightness(first[1]), brightness(second[1]), accuracy: 0.001)
    }
}
