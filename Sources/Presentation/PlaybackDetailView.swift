import SwiftData
import SwiftUI
import UIKit

/// 播放详情页。
///
/// 结构对齐 Apple Music 的「正在播放」：顶部抓手下拉关闭、大封面、书名与章节、
/// 当前句、进度胶囊、走带控制、语速与声音。
/// 整页固定深色外观，背景用封面平均色做自上而下的渐变，和阅读主题解耦——
/// 这是功能层，不跟随纸白/暖黄/夜间正文配色。
struct PlaybackDetailView: View {
    @ObservedObject var controller: ReadingPlaybackController
    let book: Book
    let index: DocumentIndex
    let theme: ReaderTheme
    var sentences: [Sentence] { index.sentences }
    let startingSentenceID: UUID?
    @Query private var listeningPositions: [ListeningProgress]

    var resumeSentenceID: UUID? {
        listeningPositions.first { $0.bookID == book.id }?.resumeID(in: index)
    }

    var playbackStartID: UUID? { resumeSentenceID ?? startingSentenceID }

    @Environment(\.dynamicTypeSize) var typeSize
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    /// 先放已知的占位渐变，取色完成后替换，避免打开瞬间闪一下纯黑。
    @State var gradientColors: [Color] = []
    @State var dragOffset: CGFloat = 0

    var ownsQueue: Bool { controller.ownsPlaybackContext(for: book.id) }
    var isPlaying: Bool { ownsQueue && controller.isPlaying }
    var isPaused: Bool { ownsQueue && controller.isPaused }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                background

                VStack(spacing: 0) {
                    grabber

                    ScrollView {
                        VStack(spacing: Spacing.md) {
                            // 上下的 Spacer 让封面在控制区之上的空间里居中，
                            // 控制区贴着底部，和 Apple Music 的分区一致。
                            Spacer(minLength: Spacing.md)
                            artwork(width: artworkWidth(for: proxy.size.width))
                            Spacer(minLength: Spacing.md)
                            titleBlock
                            if book.format == .pdf, playbackStartID == nil, !isPlaying, !isPaused {
                                Text("本页没有可朗读的文字。请返回阅读页选择有文字的页面。")
                            } else {
                                sentencePreview
                                progress
                            }
                            if !isPlaying, !isPaused, resumeSentenceID != nil {
                                Text("从上次听到的句子继续")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            transport
                            speedControl
                            voiceList
                        }
                        .frame(minHeight: proxy.size.height - 52)
                        .padding(.horizontal, Spacing.lg)
                        .padding(.bottom, Spacing.lg)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }

                closeButton
            }
        }
        .offset(y: dragOffset)
        .preferredColorScheme(.dark)
        .onAppear(perform: refreshGradient)
    }
}
