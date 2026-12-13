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
    let href: AnyURL
    let progression: Double

    init(locator: Locator) {
        href = locator.href
        progression = locator.locations.progression ?? 0
    }

    func matches(_ locator: Locator) -> Bool {
        guard locator.href.isEquivalentTo(href) else { return false }
        return abs((locator.locations.progression ?? 0) - progression) < 0.03
    }
}

extension ReaderTheme {
    var readiumTheme: ReadiumNavigator.Theme {
        switch self {
        case .night: .dark
        case .sepia: .sepia
        case .paper: .light
        }
    }
}
