import SwiftUI
import UIKit

/// 书籍封面。
///
/// 规则：有真实封面时只显示封面和右下角格式角标，不叠加标题和渐变；
/// 没有封面时才用占位卡显示书名。
struct BookCoverArtwork: View {
    let book: Book
    var compact = true

    private var coverImage: UIImage? {
        guard let fileName = book.coverFileName else { return nil }
        return CoverImageCache.shared.image(named: fileName)
    }

    var body: some View {
        Color.clear
            .aspectRatio(Spacing.coverAspectRatio, contentMode: .fit)
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    if let coverImage {
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        placeholderArtwork
                    }

                    if coverImage != nil {
                        formatBadge
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: compact ? Radius.cover : Radius.coverLarge, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "\(book.displayTitle)，\(book.format.displayName)"
                    + (book.displayAuthor.isEmpty ? "" : "，\(book.displayAuthor)")
            )
    }

    /// 没有封面图时的占位卡：纯色底 + 书名。
    private var placeholderArtwork: some View {
        ZStack(alignment: .bottomLeading) {
            Palette.cover(forTitle: book.title)

            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: compact ? Spacing.xxs + 2 : Spacing.xs) {
                Spacer(minLength: Spacing.xs)
                Text(book.displayTitle)
                    .font(compact
                          ? .system(.headline, design: .serif, weight: .semibold)
                          : .system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(compact ? 3 : 5)
                    .multilineTextAlignment(.leading)
                if !book.displayAuthor.isEmpty {
                    Text(book.displayAuthor)
                        .font(compact ? Typography.shelfAuthor : Typography.detailBody)
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                }
            }
            .padding(compact ? Spacing.md - 2 : Spacing.lg)
        }
    }

    private var formatBadge: some View {
        Text(book.format.displayName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(compact ? Spacing.xs : Spacing.sm)
    }
}

/// 封面图解码结果缓存，避免滚动书架时反复从磁盘解码。
@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()

    private let cache = NSCache<NSString, UIImage>()

    func image(named fileName: String) -> UIImage? {
        if let cached = cache.object(forKey: fileName as NSString) { return cached }
        guard let url = try? BookStorage.fileURL(named: fileName),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: fileName as NSString)
        return image
    }
}
