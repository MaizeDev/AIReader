import CoreImage
import SwiftUI
import UIKit

/// 从封面图取平均色，生成播放页的渐变背景。
///
/// 没有封面时用书名对应的占位封面颜色，保证同一本书每次打开的配色稳定。
enum CoverColorSampler {
    /// 返回自上而下的渐变颜色：上方偏亮、下方偏暗，文字统一用白色。
    static func gradientColors(for image: UIImage?, fallback: Color) -> [Color] {
        if let image, let base = averageColor(of: image) {
            return makeGradient(from: base)
        }
        return makeGradient(from: UIColor(fallback))
    }

    private static func makeGradient(from base: UIColor) -> [Color] {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return [Color.black, Color.black]
        }
        let top = UIColor(
            hue: hue,
            saturation: min(saturation * 0.9 + 0.18, 1),
            brightness: min(brightness * 1.35, 0.55),
            alpha: 1
        )
        let bottom = UIColor(
            hue: hue,
            saturation: min(saturation + 0.08, 1),
            brightness: max(brightness * 0.42, 0.10),
            alpha: 1
        )
        return [Color(uiColor: top), Color(uiColor: bottom)]
    }

    private static func averageColor(of image: UIImage) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }
        let ciImage = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(
            name: "CIAreaAverage",
            parameters: [kCIInputImageKey: ciImage, kCIInputExtentKey: CIVector(cgRect: ciImage.extent)]
        ), let output = filter.outputImage else { return nil }

        var bitmap = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        context.render(
            output,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: nil
        )
        return UIColor(
            red: CGFloat(bitmap[0]) / 255,
            green: CGFloat(bitmap[1]) / 255,
            blue: CGFloat(bitmap[2]) / 255,
            alpha: 1
        )
    }
}
