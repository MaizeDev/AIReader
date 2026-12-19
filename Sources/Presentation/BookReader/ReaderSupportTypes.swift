import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

struct ProgressCheckpoint {
    var chapterID: UUID?
    var sentenceID: UUID?
    var sourceLocator: String?
    var txtParagraphIndex: Int?
    var pdfPageIndex: Int?
}

/// 等待 Readium 回传的跳转目标，用于区分「程序跳转」和「用户手动翻页」。
struct EPUBNavigationTarget: Sendable {
    let id = UUID()
    let explicit: Bool
    let href: AnyURL
    let progression: Double

    init(locator: Locator, explicit: Bool = false) {
        self.explicit = explicit
        href = locator.href.removingFragment()
        progression = locator.locations.progression ?? 0
    }

    func matches(_ locator: Locator) -> Bool {
        guard locator.href.removingFragment().isEquivalentTo(href) else { return false }
        // 目录锚点、搜索引文可能落在同资源中任意一屏。只保存实际回报的位置，不猜百分比。
        if explicit { return true }
        return abs((locator.locations.progression ?? 0) - progression) < 0.03
    }
}

extension ReaderTheme {
    /// 预设的日间基调；正文渲染使用下方按当前外观解析后的完整偏好。
    var readiumTheme: ReadiumNavigator.Theme {
        switch self {
        case .quiet: .dark
        case .calm: .sepia
        case .original, .paper, .bold, .focus: .light
        }
    }

    func readiumAppearance(in scheme: ColorScheme) -> EPUBPreferences {
        // Readium 保存 RGB 数值，不会跟随动态 UIColor；显式使用阅读页环境而非当前线程的 traits。
        let dark = isDarkChrome(in: scheme)
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        return EPUBPreferences(
            backgroundColor: ReadiumNavigator.Color(uiColor: backgroundUIColor.resolvedColor(with: traits)),
            textColor: ReadiumNavigator.Color(uiColor: foregroundUIColor.resolvedColor(with: traits)),
            theme: dark ? .dark : readiumTheme
        )
    }
}
