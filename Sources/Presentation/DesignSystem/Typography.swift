import SwiftUI

/// 字体 token。
///
/// 使用系统动态字体样式，
/// 不要写死字号，保证 Dynamic Type 正常工作。
enum Typography {
    static let shelfTitle = Font.subheadline.weight(.medium)
    static let shelfAuthor = Font.caption
    static let sectionTitle = Font.headline
    static let detailBody = Font.subheadline
}
