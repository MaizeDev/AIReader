import Foundation
import PDFKit

enum ReaderFile {
    @concurrent static func pdf(at url: URL) async throws -> sending PDFDocument {
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
            throw BookImportError.unableToReadPDF
        }
        return document
    }

    @concurrent static func text(at url: URL) async throws -> sending NSString {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        try Task.checkCancellation()
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let hasBOM = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        let encodings: [String.Encoding] = hasBOM ? [.utf16] : [.utf8, gb18030]
        for encoding in encodings {
            guard let text = NSString(data: data, encoding: encoding.rawValue) else { continue }
            // 已成功解码的纯空白直接失败，不能回退其他编码把空白误读为正文。
            guard text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted).location != NSNotFound else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            // 无 BOM 时优先保留合法 UTF-8；与 GB18030 重叠的字节无法仅凭内容消歧。
            return text
        }
        throw CocoaError(.fileReadInapplicableStringEncoding)
    }
}
