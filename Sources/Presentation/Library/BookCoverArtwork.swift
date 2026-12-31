import SwiftUI
import UIKit

/// 书架上的封面。没有真实封面时显示带书名的占位图。
struct BookCoverArtwork: View {
    let book: Book
    var compact = true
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
                        Text(book.format.displayName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(compact ? Spacing.xs : Spacing.sm)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: compact ? Radius.cover : Radius.coverLarge, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(book.shelfIdentity)
    }

    private var placeholderArtwork: some View {
        Palette.cover(forTitle: book.title)
            .overlay {
                GeometryReader { proxy in
                    if proxy.size.width >= Spacing.gridMinimumItemWidth {
                        VStack(alignment: .leading, spacing: Spacing.sm) {
                            Text(book.displayTitle)
                                .font(.system(.headline, design: .serif))
                                .lineLimit(4)
                                .truncationMode(.middle)
                            Rectangle().frame(width: Spacing.lg, height: 1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, Spacing.md)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    } else {
                        Image(systemName: "book.closed")
                            .font(.body.weight(.light))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
    }
}

@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()
    /// 封面在网格中约 150–220pt、列表中约 72pt 宽；600px 足以覆盖 3x 屏，同时避免缓存整张原图。
    private static let thumbnailPixelSize: CGFloat = 600
    private let cache = NSCache<NSString, UIImage>()

    init() {
        // 书架滑过大量封面时避免图片常驻内存：按条目数与像素字节两层限制。
        cache.countLimit = 120
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(named fileName: String) -> UIImage? {
        if let cached = cache.object(forKey: fileName as NSString) { return cached }
        #if DEBUG
        if let original = PreviewLibrary.coverImage(named: fileName) {
            let image = Self.downsampled(original)
            cache.setObject(image, forKey: fileName as NSString, cost: cost(of: image))
            return image
        }
        #endif
        guard let url = try? BookStorage.fileURL(named: fileName),
              let original = UIImage(contentsOfFile: url.path) else { return nil }
        let image = Self.downsampled(original)
        cache.setObject(image, forKey: fileName as NSString, cost: cost(of: image))
        return image
    }

    /// 同步把原图按比例缩到最大边不超过 600px，再放进缓存；尺寸已足够小时直接用原图。
    private static func downsampled(_ image: UIImage) -> UIImage {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longestPixelSide = max(pixelSize.width, pixelSize.height)
        guard longestPixelSide > thumbnailPixelSize, pixelSize.width > 0, pixelSize.height > 0 else { return image }
        let ratio = thumbnailPixelSize / longestPixelSide
        let targetPixelSize = CGSize(width: (pixelSize.width * ratio).rounded(), height: (pixelSize.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetPixelSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetPixelSize))
        }
    }

    private func cost(of image: UIImage) -> Int {
        Int(image.size.width * image.size.height * image.scale * image.scale * 4)
    }
}

struct BookCoverThumbnail: View {
    let title: String
    let coverFileName: String?
    let side: CGFloat

    init(book: Book, side: CGFloat = 30) {
        self.init(title: book.title, coverFileName: book.coverFileName, side: side)
    }

    init(title: String, coverFileName: String?, side: CGFloat) {
        self.title = title
        self.coverFileName = coverFileName
        self.side = side
    }

    private var coverImage: UIImage? {
        guard let fileName = coverFileName else { return nil }
        return CoverImageCache.shared.image(named: fileName)
    }

    var body: some View {
        RoundedRectangle(cornerRadius: side / 4, style: .continuous)
            .fill(Palette.cover(forTitle: title))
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
