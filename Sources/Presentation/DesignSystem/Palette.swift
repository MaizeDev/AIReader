import SwiftUI
import UIKit

/// 全局颜色 token。
///
/// 规则：不要在其他文件里直接写 `Color(red:green:blue:)` 或 `UIColor(red:...)`。
/// 新增颜色先在这里登记，再按语义命名使用。
enum Palette {
    static let coverShadow = Color.black.opacity(0.12)
    static let shelfShadow = Color.black.opacity(0.09)
    static let artworkShadow = Color.black.opacity(0.32)

    /// 书架、设置等非正文界面的底色，跟随系统外观。
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.105, blue: 0.095, alpha: 1)
            : UIColor(red: 0.965, green: 0.957, blue: 0.925, alpha: 1)
    })

    /// 缩略图卡片底色：浅色下比画布略亮、深色下比画布略浅，都能与画布区分。
    static let card = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.20, green: 0.21, blue: 0.20, alpha: 1)
            : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1)
    })

    /// 主要文字颜色。
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.91, green: 0.91, blue: 0.86, alpha: 1)
            : UIColor(red: 0.16, green: 0.19, blue: 0.16, alpha: 1)
    })

    /// 次要文字颜色。
    static let secondaryInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .secondaryLabel
            : UIColor(red: 0.39, green: 0.42, blue: 0.38, alpha: 1)
    })

    /// 项目主色（苔绿）。所有强调色都通过 `.tint(Palette.accent)` 使用。
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.62, green: 0.78, blue: 0.66, alpha: 1)
            : UIColor(red: 0.25, green: 0.39, blue: 0.30, alpha: 1)
    })

    /// 底部 Tab 栏选中色（Apple Music 红）。只用于 Tab 栏，页面内容仍用 `accent`。
    static let tabHighlight = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.27, blue: 0.33, alpha: 1)
            : UIColor(red: 0.98, green: 0.14, blue: 0.24, alpha: 1)
    })

    /// 生成式占位封面使用的配色。
    private static let coverPalette: [Color] = [
        Color(uiColor: UIColor(red: 0.25, green: 0.36, blue: 0.31, alpha: 1)),
        Color(uiColor: UIColor(red: 0.42, green: 0.31, blue: 0.25, alpha: 1)),
        Color(uiColor: UIColor(red: 0.30, green: 0.35, blue: 0.45, alpha: 1)),
        Color(uiColor: UIColor(red: 0.48, green: 0.38, blue: 0.26, alpha: 1)),
        Color(uiColor: UIColor(red: 0.35, green: 0.34, blue: 0.40, alpha: 1)),
    ]

    /// 根据书名稳定地挑一个占位封面底色。
    static func cover(forTitle title: String) -> Color {
        let index = abs(title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % coverPalette.count
        return coverPalette[index]
    }
}
