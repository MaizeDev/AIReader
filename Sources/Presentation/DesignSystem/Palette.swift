import SwiftUI
import UIKit

/// 全局颜色 token。
///
/// 规则：不要在其他文件里直接写 `Color(red:green:blue:)` 或 `UIColor(red:...)`。
/// 新增颜色先在这里登记，再按语义命名使用。
enum Palette {
    static let playerSurface = Color(uiColor: .secondarySystemBackground)
    static let playbackInk = Color.white
    static let playbackSecondary = Color(white: 0.93)
    static let playbackDimmer = Color.black.opacity(0.32)
    static let coverShadow = Color.black.opacity(0.12)
    static let shelfShadow = Color.black.opacity(0.09)
    static let artworkShadow = Color.black.opacity(0.32)

    /// 书架、设置等非正文界面的底色，跟随系统外观。
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.105, blue: 0.095, alpha: 1)
            : UIColor(red: 0.965, green: 0.957, blue: 0.925, alpha: 1)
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

    /// 项目主色（苔绿）。所有强调色都通过 `.tint(Palette.accent)` 或 `ReaderTheme.accent` 使用。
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

/// 阅读页正文底色主题。只作用于正文区域，不影响导航栏和控件。
enum ReaderTheme: String, CaseIterable, Identifiable {
    case paper
    case sepia
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: "纸白"
        case .sepia: "暖黄"
        case .night: "夜间"
        }
    }

    /// 正文底色。
    var background: Color {
        Color(uiColor: backgroundUIColor)
    }

    /// 正文文字颜色。
    var foreground: Color {
        Color(uiColor: foregroundUIColor)
    }

    /// 正文区域的次要文字颜色（页码、提示）。
    var secondaryForeground: Color {
        Color(uiColor: UIColor { traits in
            let isNight = self == .night
            let darkMode = traits.userInterfaceStyle == .dark
            return (isNight || darkMode)
                ? UIColor(white: 0.62, alpha: 1)
                : UIColor(red: 0.42, green: 0.40, blue: 0.33, alpha: 1)
        })
    }

    /// 播放条与正文高亮使用的主色。
    var accent: Color {
        switch self {
        case .paper, .sepia:
            return Palette.accent
        case .night:
            return Color(uiColor: UIColor(red: 0.62, green: 0.78, blue: 0.66, alpha: 1))
        }
    }

    /// 播放条、工具栏等居中的镶边控件应使用的配色环境；nil 表示跟随系统外观。
    var chromeColorScheme: ColorScheme? {
        switch self {
        case .paper: nil
        case .sepia: .light
        case .night: .dark
        }
    }

    /// 正在朗读句子的背景色。
    var highlight: Color {
        Color(uiColor: highlightUIColor)
    }

    var backgroundUIColor: UIColor {
        switch self {
        case .paper:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.10, green: 0.11, blue: 0.10, alpha: 1)
                    : UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1)
            }
        case .sepia:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.16, green: 0.14, blue: 0.10, alpha: 1)
                    : UIColor(red: 0.96, green: 0.92, blue: 0.83, alpha: 1)
            }
        case .night:
            return UIColor(red: 0.10, green: 0.11, blue: 0.10, alpha: 1)
        }
    }

    var foregroundUIColor: UIColor {
        switch self {
        case .paper, .sepia:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.88, green: 0.87, blue: 0.82, alpha: 1)
                    : UIColor(red: 0.15, green: 0.17, blue: 0.15, alpha: 1)
            }
        case .night:
            return UIColor(red: 0.88, green: 0.87, blue: 0.82, alpha: 1)
        }
    }

    var highlightUIColor: UIColor {
        switch self {
        case .paper:
            return UIColor(red: 0.82, green: 0.87, blue: 0.76, alpha: 1)
        case .sepia:
            return UIColor(red: 0.91, green: 0.83, blue: 0.62, alpha: 1)
        case .night:
            return UIColor(red: 0.27, green: 0.37, blue: 0.29, alpha: 1)
        }
    }
}