import SwiftUI
import UIKit

// 封面与占位。
extension PlaybackDetailView {
    /// 封面宽度按屏宽取一个固定比例并夹紧，保证小屏也能一屏放下走带控制。
    func artworkWidth(for available: CGFloat) -> CGFloat {
        min(max(available * 0.52, 170), 300)
    }

    func artwork(width: CGFloat) -> some View {
        artworkCard(width: width)
            .shadow(color: Palette.artworkShadow, radius: 20, x: 0, y: 12)
            // Apple Music 暂停时封面略微缩小，播放时回弹到原尺寸。
            .scaleEffect(reduceMotion || isPlaying ? 1 : 0.92)
            .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: isPlaying)
            .padding(.top, Spacing.sm)
            .accessibilityHidden(true)
    }

    func artworkCard(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
            .fill(placeholderFill)
            .frame(width: width, height: width / Spacing.coverAspectRatio)
            .overlay {
                if let image = coverImage {
                    GeometryReader { proxy in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    }
                } else {
                    // 占位封面只放一个记号，书名留在卡片下方，避免同一屏重复标题。
                    Image(systemName: "book.closed")
                        .font(.system(size: width * 0.15, weight: .light))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(.white.opacity(0.1), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    /// 没有封面时用同一套渐变填充，避免出现一块突兀的纯色方块。
    var placeholderFill: LinearGradient {
        LinearGradient(
            colors: gradientColors.isEmpty ? fallbackGradient : gradientColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var coverImage: UIImage? {
        book.coverFileName.flatMap { CoverImageCache.shared.image(named: $0) }
    }
}
