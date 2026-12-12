import CoreGraphics
import Foundation

/// 阅读页左右留白偏好。
///
/// 留白跟随 App 保存，三种格式共用同一份设置：
/// - TXT 直接作为正文水平内边距；
/// - PDF 作为页面两侧的视觉留白；
/// - EPUB 交给 Readium 的 `pageMargins`（pt），由导航器自己排版。
struct ReaderMargin: Equatable, Identifiable, Sendable {
    /// 存入 `@AppStorage` 的值。
    let rawValue: String
    /// 设置菜单里的名字。
    let title: String
    /// 正文左右各留多少点。
    let horizontal: CGFloat

    var id: String { rawValue }

    static let narrow = ReaderMargin(rawValue: "narrow", title: "窄", horizontal: 16)
    static let standard = ReaderMargin(rawValue: "standard", title: "标准", horizontal: 24)
    static let wide = ReaderMargin(rawValue: "wide", title: "宽", horizontal: 36)

    static let allCases: [ReaderMargin] = [.narrow, .standard, .wide]
    static let `default` = ReaderMargin.standard

    /// 读盘值 → 选项；空值与未知值一律退回标准留白，避免旧数据把正文挤成一条。
    static func resolved(_ rawValue: String?) -> ReaderMargin {
        guard let rawValue else { return .default }
        return allCases.first { $0.rawValue == rawValue } ?? .default
    }

    /// 供 VoiceOver 朗读的当前值描述。
    var accessibilityDescription: String {
        "\(title)，左右各 \(Int(horizontal)) 点"
    }
}
