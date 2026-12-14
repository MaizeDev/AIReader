import CoreGraphics

/// 间距 token。所有布局间距从这里取值，避免每个文件各写一个数字。
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32

    /// 书架、详情页左右的统一屏幕边距。
    static let screenMargin: CGFloat = 20
    /// 书架网格的列间距与行间距。
    static let gridColumn: CGFloat = 18
    static let gridRow: CGFloat = 26
    /// 书架卡片的最小列宽。
    static let gridMinimumItemWidth: CGFloat = 150
    static let listCoverWidth: CGFloat = 52

    /// 阅读正文内边距。
    static let readerHorizontal: CGFloat = 24
    static let readerTop: CGFloat = 20
    static let readerBottom: CGFloat = 24

    /// 悬浮播放条四周留白。
    static let playerHorizontal: CGFloat = 16
    static let playerBottom: CGFloat = 10
    static let playerContent: CGFloat = 12

    static let minimumTouch: CGFloat = 44
    static let playerThumbnail: CGFloat = 32

    /// 封面固定宽高比（宽 / 高）。
    static let coverAspectRatio: CGFloat = 0.7
}
