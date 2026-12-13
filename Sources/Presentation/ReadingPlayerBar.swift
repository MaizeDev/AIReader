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

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var ownsQueue: Bool { controller.ownsPlaybackContext(for: book.id) }
    private var isPlaying: Bool { ownsQueue && controller.isPlaying }
    private var isPaused: Bool { ownsQueue && controller.isPaused }

    var body: some View {
        HStack(spacing: 15) {
            Button(action: onOpenDetail) {
                HStack(spacing: 12) {
                    BookCoverThumbnail(book: book, side: 30)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(book.displayTitle)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }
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
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playAccessibilityLabel)

            Button {
                controller.next()
            } label: {
                Image(systemName: "forward.end.fill")
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!ownsQueue)
            .accessibilityLabel("下一句")
        }
        .padding(.horizontal, 15)
        .padding(.vertical, Spacing.xs)
        .frame(maxWidth: .infinity)
        // 整条可点：Apple Music 的迷你播放条点空白处也会展开播放页，
        // 只有播放/暂停、下一句两个按钮拦截自己的点击。
        .contentShape(.rect)
        .onTapGesture(perform: onOpenDetail)
        .modifier(MiniPlayerSurface(reduceTransparency: reduceTransparency))
        // 夜间阅读时播放条也要跟着变暗；纸白跟随系统，暖黄固定浅色。
        .modifier(ColorSchemeOverride(scheme: theme.chromeColorScheme))
    }

    private var subtitle: String {
        if let chapterTitle, !chapterTitle.isEmpty { return chapterTitle }
        if !book.displayAuthor.isEmpty { return book.displayAuthor }
        return isPlaying || isPaused ? "正在朗读" : "点击查看播放详情"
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

        func body(content: Content) -> some View {
            if reduceTransparency {
                content.background(.bar, in: Capsule())
            } else {
                content.glassEffect(.regular, in: .capsule)
            }
        }
    }
}
