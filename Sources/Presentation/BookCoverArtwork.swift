import SwiftUI
import UIKit

/// 书籍封面。
///
/// 规则：有真实封面时只显示封面和右下角格式角标，不叠加标题和渐变；
/// 没有封面时才用占位卡显示书名。
struct BookCoverArtwork: View {
    let book: Book
    var compact = true
    /// 迷你播放条这类 40pt 左右的缩略图太小时不显示角标，否则会盖住大半张封面。
    var showsFormatBadge = true

    private var coverImage: UIImage? {
        guard let fileName = book.coverFileName else { return nil }
        return CoverImageCache.shared.image(named: fileName)
    }

    var body: some View {
        Rectangle()
            .fill(.clear)
            .aspectRatio(Spacing.coverAspectRatio, contentMode: .fit)
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    if let coverImage {
                        // 用 GeometryReader 把图片严格约束在卡片内再裁切，
                        // 否则 scaledToFill 会按自身比例超出，露出空白边。
                        GeometryReader { proxy in
                            Image(uiImage: coverImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped()
                        }
                    } else {
                        placeholderArtwork
                    }

                    if showsFormatBadge {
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

    /// 没有封面图时的占位卡。
    ///
    /// 书名一律显示在卡片外，占位封面只提供一块稳定底色，
    /// 避免同一屏出现两到三次标题。
    private var placeholderArtwork: some View {
        ZStack {
            Palette.cover(forTitle: book.title)

            Image(systemName: "book.closed")
                .font(.system(size: compact ? 30 : 44, weight: .light))
                .foregroundStyle(.white.opacity(0.34))
        }
    }

    /// 右下角格式角标。有封面和占位封面都显示，方便区分 PDF / EPUB / TXT。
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

/// 迷你播放条用的小方形封面缩略图。
///
/// 与书架卡片不同：这里必须有固定 1:1 尺寸（对齐 Apple Music 迷你播放条），
/// 有封面时裁切填满，没有封面时用占位色加一个小书本图标。
struct BookCoverThumbnail: View {
    let book: Book
    var side: CGFloat = 30

    private var coverImage: UIImage? {
        guard let fileName = book.coverFileName else { return nil }
        return CoverImageCache.shared.image(named: fileName)
    }

    var body: some View {
        RoundedRectangle(cornerRadius: side / 4, style: .continuous)
            .fill(Palette.cover(forTitle: book.title))
            .frame(width: side, height: side)
            .overlay {
                if let coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: side / 4, style: .continuous))
                } else {
                    Image(systemName: "book.closed")
                        .font(.system(size: side * 0.42, weight: .light))
                        .foregroundStyle(.white.opacity(0.38))
                }
            }
            .accessibilityHidden(true)
    }
}
