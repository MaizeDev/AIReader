import SwiftUI

/// 字体 token。
///
/// 除正文（字号由阅读设置控制）外，一律使用系统动态字体样式，
/// 不要写死字号，保证 Dynamic Type 正常工作。
enum Typography {
    static let shelfTitle = Font.subheadline.weight(.medium)
    static let shelfAuthor = Font.caption
    static let sectionTitle = Font.headline
    static let detailBody = Font.subheadline
    static let playerValue = Font.caption.monospacedDigit()
    static let playerLabel = Font.caption

    /// 正文：字号来自阅读设置 × 系统动态字体比例。
    static func readerBody(size: CGFloat) -> Font {
        .system(size: size, design: .serif)
    }

    /// Apple Books 的「A / A」字号控件：小号与大号衬线字母并排。
    static let readerFontStepSmall = Font.system(size: 16, design: .serif)
    static let readerFontStepLarge = Font.system(size: 23, design: .serif)

    /// 正文预览（尚未切句时）。
    static func readerPreview(size: CGFloat) -> Font {
        .system(size: size, design: .serif)
    }
}
