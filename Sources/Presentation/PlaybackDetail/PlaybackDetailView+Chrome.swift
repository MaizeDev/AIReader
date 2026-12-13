import SwiftUI
import UIKit

// 背景与顶部抓手、关闭手势。
extension PlaybackDetailView {
    var background: some View {
        LinearGradient(
            colors: gradientColors.isEmpty ? fallbackGradient : gradientColors,
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        // 浅色封面也可能取到偏亮的渐变，压一层整体暗色再叠顶部暗角，
        // 保证白字在任何封面上都有对比度。
        .overlay {
            Palette.playbackDimmer
                .ignoresSafeArea()
        }
        .overlay {
            LinearGradient(
                colors: [.black.opacity(0.22), .clear],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    var fallbackGradient: [Color] {
        CoverColorSampler.gradientColors(for: nil, fallback: Palette.cover(forTitle: book.title))
    }

    func refreshGradient() {
        let image = book.coverFileName.flatMap { CoverImageCache.shared.image(named: $0) }
        gradientColors = CoverColorSampler.gradientColors(
            for: image,
            fallback: Palette.cover(forTitle: book.title)
        )
    }


    var grabber: some View {
        Capsule()
            .fill(.white.opacity(0.4))
            .frame(width: 36, height: 5)
            .padding(.top, Spacing.xs)
            .padding(.bottom, Spacing.md)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .gesture(dragToDismiss)
            .accessibilityElement()
            .accessibilityLabel("下拉关闭播放详情")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { dismiss() }
    }

    var closeButton: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.playbackInk)
                    .frame(minWidth: Spacing.minimumTouch, minHeight: Spacing.minimumTouch)
                    .background(.white.opacity(0.18), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭播放详情")

            Spacer(minLength: 0)
        }
        .padding(.leading, Spacing.lg)
        .padding(.top, Spacing.xs)
    }

    var dragToDismiss: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 120 || value.predictedEndTranslation.height > 240 {
                    dismiss()
                } else {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2)) { dragOffset = 0 }
                }
            }
    }
}
