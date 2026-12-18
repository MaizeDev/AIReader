import SwiftUI
import UIKit

// 走带控制按钮。
extension PlaybackDetailView {
    var transport: some View {
        HStack(spacing: Spacing.sm) {
            transportButton(symbol: "backward.end.fill", label: "上一句") {
                controller.previous()
            }

            Button {
                controller.togglePlayback(book: book, index: index, theme: theme, startingAt: playbackStartID)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Palette.playbackInk)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 76, height: 76)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(book.format == .pdf && playbackStartID == nil && !isPlaying && !isPaused)
            .accessibilityLabel(playAccessibilityLabel)

            transportButton(symbol: "forward.end.fill", label: "下一句") {
                controller.next()
            }

            // 「重读本句」：听不清时不用连点两次上一句。
            transportButton(symbol: "arrow.counterclockwise", label: "重读本句") {
                controller.replayCurrent()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.xxs)
    }

    func transportButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(Palette.playbackInk)
                .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!ownsQueue)
        .accessibilityLabel(label)
    }
}
