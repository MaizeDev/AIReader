import SwiftUI

/// 阅读页底部的迷你播放条。
///
/// 参考 Apple Music 的悬浮迷你播放条：左侧 1:1 封面缩略图 + 标题/副标题，
/// 右侧只放播放/暂停与下一句。点左侧信息区打开播放详情页；
/// 语速、声音、上一句都在详情页里，底部保持一条干净的控制带。
struct ReadingPlayerBar: View {
    @ObservedObject var controller: ReadingPlaybackController
    let book: Book
    let theme: ReaderTheme
    let index: DocumentIndex
    let startingSentenceID: UUID?
    let chapterTitle: String?
    let onOpenDetail: () -> Void
    /// 放进系统 Tab 栏的 bottom accessory 时为 true：由系统提供玻璃底，这里不再自绘。
    var isInAccessory = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var ownsQueue: Bool { controller.ownsPlaybackContext(for: book.id) }
    private var isPlaying: Bool { ownsQueue && controller.isPlaying }
    private var isPaused: Bool { ownsQueue && controller.isPaused }

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: onOpenDetail) {
                HStack(spacing: Spacing.playerContent) {
                    if !typeSize.isAccessibilitySize {
                        BookCoverThumbnail(book: book, side: Spacing.playerThumbnail)
                    }

                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(book.displayTitle)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if !typeSize.isAccessibilitySize {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(minHeight: Spacing.minimumTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(book.displayTitle)，\(subtitle)")
            .accessibilityHint("打开播放详情")
            .accessibilityAddTraits(.isButton)

            Button {
                controller.togglePlayback(book: book, index: index, theme: theme, startingAt: startingSentenceID)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(.primary)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playAccessibilityLabel)

            Button {
                controller.next()
            } label: {
                Image(systemName: "forward.end.fill")
                    .foregroundStyle(.primary)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!ownsQueue)
            .accessibilityLabel("下一句")
        }
        .padding(.horizontal, Spacing.playerHorizontal)
        .padding(.vertical, Spacing.xs)
        .frame(maxWidth: .infinity)
        // 整条可点：Apple Music 的迷你播放条点空白处也会展开播放页，
        // 只有播放/暂停、下一句两个按钮拦截自己的点击。
        .contentShape(.rect)
        .onTapGesture(perform: onOpenDetail)
        .modifier(MiniPlayerSurface(reduceTransparency: reduceTransparency, isEmbedded: isInAccessory))
        // 夜间阅读时播放条也要跟着变暗；纸白跟随系统，暖黄固定浅色。
        .modifier(ColorSchemeOverride(scheme: theme.chromeColorScheme))
    }

    private var subtitle: String {
        if let chapterTitle, !chapterTitle.isEmpty { return chapterTitle }
        if !book.displayAuthor.isEmpty { return book.displayAuthor }
        if isPaused { return "已暂停" }
        return isPlaying ? "正在朗读" : "点击查看播放详情"
    }

    private var playAccessibilityLabel: String {
        if isPlaying { return "暂停朗读" }
        if isPaused { return "继续朗读" }
        return "开始朗读"
    }

    /// 只覆盖播放条自身的配色环境，不影响整个 App 的外观。
    private struct ColorSchemeOverride: ViewModifier {
        let scheme: ColorScheme?

        func body(content: Content) -> some View {
            if let scheme {
                content.environment(\.colorScheme, scheme)
            } else {
                content
            }
        }
    }

    /// 降低透明度开启时用实色胶囊代替玻璃，保证对比度。
    private struct MiniPlayerSurface: ViewModifier {
        let reduceTransparency: Bool
        let isEmbedded: Bool

        func body(content: Content) -> some View {
            if isEmbedded {
                content
            } else if reduceTransparency {
                content.background(Palette.playerSurface, in: Capsule())
                    .overlay { Capsule().strokeBorder(.secondary, lineWidth: 1).allowsHitTesting(false) }
            } else {
                content.glassEffect(.regular, in: .capsule)
            }
        }
    }
}
