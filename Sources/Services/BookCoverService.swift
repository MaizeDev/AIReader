import Foundation
import PDFKit
import UIKit

/// 为没有封面图的书籍生成缩略封面。
///
/// 目前支持 PDF：渲染第一页作为封面，比灰蓝占位卡更容易辨认。
struct BookCoverService: Sendable {
    /// 封面最长边，@2x 书架卡片足够清晰，又不会撑大沙盒。
    private static let maximumPixelSize: CGFloat = 900

    /// 返回生成的封面文件名；无法渲染时返回 nil。
    func makePDFCover(for sourceURL: URL) throws -> String? {
        guard let document = PDFDocument(url: sourceURL),
              let page = document.page(at: 0) else { return nil }

        let bounds = page.bounds(for: .cropBox)
        let aspect = bounds.width > 0 ? bounds.height / bounds.width : 1.4
        let targetSize = CGSize(
            width: Self.maximumPixelSize,
            height: (Self.maximumPixelSize * aspect).rounded()
        )
        let image = page.thumbnail(of: targetSize, for: .cropBox)
        guard let data = image.jpegData(compressionQuality: 0.86) else { return nil }

        let fileName = "\(UUID().uuidString).jpg"
        let destination = try BookStorage.fileURL(named: fileName)
        try data.write(to: destination, options: .atomic)
        return fileName
    }
}
