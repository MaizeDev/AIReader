import Foundation
import PDFKit
import UIKit

/// 为没有封面图的书籍生成缩略封面。
///
/// 目前支持 PDF：渲染第一页作为封面，比灰蓝占位卡更容易辨认。
struct BookCoverService: Sendable {
    /// 封面最长边，@2x 书架卡片足够清晰，又不会撑大沙盒。
    private static let maximumPixelSize: CGFloat = 900

    /// 返回封面数据；存储与中断登记由导入服务统一处理。
    func makePDFCoverJPEG(for sourceURL: URL) -> Data? {
        guard let document = PDFDocument(url: sourceURL),
              let page = document.page(at: 0) else { return nil }

        let bounds = page.bounds(for: .cropBox)
        let aspect = bounds.width > 0 ? bounds.height / bounds.width : 1.4
        let targetSize = CGSize(
            width: Self.maximumPixelSize,
            height: (Self.maximumPixelSize * aspect).rounded()
        )
        let image = page.thumbnail(of: targetSize, for: .cropBox)
        return image.jpegData(compressionQuality: 0.86)
    }
}
