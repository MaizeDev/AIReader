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

/// 翻页方式。对齐 Apple Books 的「翻页选项」：默认左右滑动；上下滚动沿用原有偏好。
enum ReaderPageTurn: String, CaseIterable, Identifiable {
    /// 左右滑页（默认，原「分页」）。
    case slide
    /// 上下滚动（沿用 `reader.scroll`，开启时等价于这一项）。
    case scroll

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slide: "左右翻页"
        case .scroll: "上下滚动"
        }
    }

    var systemImage: String {
        switch self {
        case .slide: "arrow.left.and.right.square"
        case .scroll: "arrow.up.and.down.square"
        }
    }
}

/// 阅读页正文底色主题。只作用于正文区域，不影响导航栏和控件。
enum ReaderTheme: String, CaseIterable, Identifiable {
    case original
    case quiet
    case paper
    case bold
    case calm
    case focus

    /// Apple Books 风格的六种预设外观；旧存储值（`.sepia` / `.night`）在 `init` 前已映射，
    /// 因此这里只保留新枚举的原始值。
    static func legacy(_ raw: String) -> ReaderTheme? {
        switch raw {
        case "night": .quiet
        case "sepia": .calm
        default: ReaderTheme(rawValue: raw)
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: "原著"
        case .quiet: "静谧"
        case .paper: "纸张"
        case .bold: "粗体"
        case .calm: "柔和"
        case .focus: "专注"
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
            if self == .quiet { return UIColor(white: 0.75, alpha: 1) }
            if self == .calm || self == .focus { return UIColor(white: 0.36, alpha: 1) }
            return traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.62, alpha: 1)
                : UIColor(white: 0.38, alpha: 1)
        })
    }

    /// 播放条与正文高亮使用的主色。
    var accent: Color {
        switch self {
        case .original, .paper, .bold, .calm, .focus:
            return Palette.accent
        case .quiet:
            return Color(uiColor: UIColor(red: 0.62, green: 0.78, blue: 0.66, alpha: 1))
        }
    }

    /// 播放条、工具栏等居中的镶边控件应使用的配色环境；nil 表示跟随系统外观。
    var chromeColorScheme: ColorScheme? {
        switch self {
        case .original, .paper, .bold: nil
        case .quiet: .dark
        case .calm, .focus: .light
        }
    }

    /// 正在朗读句子的背景色。
    var highlight: Color {
        Color(uiColor: highlightUIColor)
    }

    /// 主题自带的排版倾向（Apple Books 的 Bold / Quiet 等预设各带字号与字重）。
    /// 「自定义」页可以把它们覆盖掉，用户显式改过的值优先。
    var prefersSerif: Bool {
        switch self {
        case .original, .calm, .focus: true
        case .quiet, .paper, .bold: false
        }
    }

    var prefersBold: Bool { self == .bold }
    var prefersLineSpacing: Double { self == .quiet ? 12 : 8 }

    /// 阅读页功能层（外观面板、进度条背板）的底色。
    ///
    /// 比正文底色略深一档，保证玻璃与实色控件都落在同一色系里，
    /// 而不是直接用系统灰把暖黄/夜间底色切断。
    var controlBackground: Color {
        Color(uiColor: controlBackgroundUIColor)
    }

    /// 功能层与正文之间的分隔线颜色。
    var controlSeparator: Color {
        foreground.opacity(0.12)
    }

    /// 阅读页圆形功能按钮的填充：贴近正文底色、略亮一档，对应原生 Books 的细环按钮。
    var chromeFill: Color {
        Color(uiColor: UIColor { traits in
            self.isDarkChrome(traits) ? UIColor(white: 0.21, alpha: 0.92) : UIColor(white: 0.992, alpha: 0.92)
        })
    }

    /// 圆形按钮的细环。
    var chromeRing: Color {
        Color(uiColor: UIColor { traits in
            self.isDarkChrome(traits) ? UIColor(white: 0.62, alpha: 0.38) : UIColor(white: 0.70, alpha: 0.62)
        })
    }

    /// 红色书签（原生 Books 的实心书签）。
    var bookmarkActive: Color {
        Color(uiColor: UIColor { traits in
            self.isDarkChrome(traits)
                ? UIColor(red: 0.95, green: 0.36, blue: 0.34, alpha: 1)
                : UIColor(red: 0.92, green: 0.29, blue: 0.27, alpha: 1)
        })
    }

    /// 浮动面板（主题与设置、更多菜单）的实色底：系统浅底或深底，跟阅读外观一致。
    var panelSurface: Color {
        Color(uiColor: UIColor { traits in
            self.isDarkChrome(traits) ? UIColor(white: 0.16, alpha: 1) : UIColor(white: 0.955, alpha: 1)
        })
    }

    /// 面板内胶囊控件（A/A、翻页/主题、自定义主题）的填充。
    var panelControlFill: Color {
        Color(uiColor: UIColor { traits in
            self.isDarkChrome(traits) ? UIColor(white: 0.27, alpha: 1) : UIColor(white: 0.87, alpha: 1)
        })
    }

    /// 当前阅读外观是否为深色表面。
    func isDarkChrome(_ traits: UITraitCollection) -> Bool {
        switch self {
        case .quiet: true
        case .calm, .focus: false
        case .original, .paper, .bold: traits.userInterfaceStyle == .dark
        }
    }

    /// 不依赖 UITraitCollection 的版本：用于已经有 ColorScheme 环境的悬浮层。
    func isDarkChrome(in scheme: ColorScheme) -> Bool {
        (chromeColorScheme ?? scheme) == .dark
    }

    /// 纸页圆角之外的衬底（原生 Books 在圆角外露出的一圈浅底）。
    var pageBackdrop: Color {
        Color(uiColor: UIColor { traits in
            self.isDarkChrome(traits) ? UIColor(white: 0.05, alpha: 1) : UIColor(white: 0.94, alpha: 1)
        })
    }

    var backgroundUIColor: UIColor {
        switch self {
        case .original, .bold:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.10, green: 0.10, blue: 0.11, alpha: 1)
                    : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1)
            }
        case .paper:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.17, green: 0.17, blue: 0.17, alpha: 1)
                    : UIColor(red: 0.93, green: 0.93, blue: 0.925, alpha: 1)
            }
        case .quiet:
            return UIColor(red: 0.29, green: 0.29, blue: 0.30, alpha: 1)
        case .calm:
            return UIColor(red: 0.933, green: 0.888, blue: 0.808, alpha: 1)
        case .focus:
            return UIColor(red: 0.996, green: 0.988, blue: 0.957, alpha: 1)
        }
    }

    var foregroundUIColor: UIColor {
        switch self {
        case .quiet:
            return UIColor(white: 0.84, alpha: 1)
        case .calm:
            return UIColor(red: 0.212, green: 0.173, blue: 0.125, alpha: 1)
        case .focus:
            return UIColor(red: 0.078, green: 0.071, blue: 0.020, alpha: 1)
        case .original, .bold:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.93, green: 0.93, blue: 0.92, alpha: 1)
                    : UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1)
            }
        case .paper:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.90, green: 0.90, blue: 0.90, alpha: 1)
                    : UIColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1)
            }
        }
    }

    /// 原文标记与绿色朗读底色分开。深色纸页配浅字，不能直接叠印亮黄色。
    var textMarkUIColor: UIColor {
        UIColor { traits in
            if self.isDarkChrome(traits) {
                return UIColor(hue: 0.115, saturation: 0.73, brightness: 0.38, alpha: 1)
            }
            return UIColor.systemYellow.resolvedColor(with: traits).withAlphaComponent(0.4)
        }
    }

    var highlightUIColor: UIColor {
        UIColor { traits in
            if self.isDarkChrome(traits) {
                // 浅字不能复用浅色主题的浅绿底；静谧本身比随系统切换的深色纸面更亮。
                return UIColor(red: 0.22, green: 0.34, blue: 0.28, alpha: 1)
            }
            if self == .calm { return UIColor(red: 0.91, green: 0.83, blue: 0.62, alpha: 1) }
            return UIColor(red: 0.82, green: 0.87, blue: 0.76, alpha: 1)
        }
    }

    var controlBackgroundUIColor: UIColor {
        switch self {
        case .original, .bold:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1)
                    : UIColor(red: 0.93, green: 0.93, blue: 0.93, alpha: 1)
            }
        case .paper:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.21, green: 0.21, blue: 0.21, alpha: 1)
                    : UIColor(red: 0.86, green: 0.86, blue: 0.855, alpha: 1)
            }
        case .quiet:
            return UIColor(red: 0.22, green: 0.22, blue: 0.23, alpha: 1)
        case .calm:
            return UIColor(red: 0.86, green: 0.81, blue: 0.72, alpha: 1)
        case .focus:
            return UIColor(red: 0.93, green: 0.92, blue: 0.88, alpha: 1)
        }
    }
}
