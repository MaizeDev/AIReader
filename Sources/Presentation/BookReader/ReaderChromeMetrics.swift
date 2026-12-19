import CoreGraphics
import SwiftUI

/// 阅读页功能层的固定尺寸。
///
/// 以原生 Apple Books 阅读页截图为基准（393pt 宽的 iPhone）：整屏是一张圆角纸页，
/// 控件只有顶部一条（× / 上下文标题 / 书签）与底部一条（细进度条 + 页码 + 「…」），
/// 两条都直接浮在正文底色上，不再铺自己的背景色，避免出现上下两条色带。
/// 正文分页按这些常量让出空间，控件显隐时不重排。
enum ReaderChromeMetrics {
    /// 阅读纸页的圆角。
    static let pageCornerRadius: CGFloat = 36
    /// 顶部功能栏高度（不含状态栏）：48pt 圆形按钮，与原生一致。
    static let topBar: CGFloat = 48
    /// 顶部功能栏与正文之间的留白（原生约 26pt）。
    static let topGap: CGFloat = 22
    /// 底部功能栏（进度条 + 页码 + 「…」）高度，不含 Home 指示条安全区。
    static let bottomBar: CGFloat = 86
    /// 顶部 / 底部圆形按钮直径。
    static let button: CGFloat = 46
    /// 底部「…」按钮直径（原生略大一号）。
    static let moreButton: CGFloat = 50
    /// 功能层左右留白。
    static let horizontalInset: CGFloat = 20
    /// 进度条轨道宽度与粗细。
    static let trackWidth: CGFloat = 176
    static let trackHeight: CGFloat = 8
    /// 拖动时显示的滑块直径。
    static let scrubThumb: CGFloat = 18

    /// 正文可用高度里，顶部要让出的部分（不含状态栏）。
    static let topReserve: CGFloat = topBar + topGap
    /// 正文可用高度里，底部要让出的部分（不含 Home 指示条）。
    static let bottomReserve: CGFloat = bottomBar
}
