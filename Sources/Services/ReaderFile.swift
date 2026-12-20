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
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let encodings: [String.Encoding] = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
            ? [.utf16] : [.utf8, .init(rawValue: gb18030)]
        for encoding in encodings {
            if let text = NSString(data: data, encoding: encoding.rawValue),
               text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted).location != NSNotFound {
                return text
            }
        }
        throw CocoaError(.fileReadInapplicableStringEncoding)
    }
}
