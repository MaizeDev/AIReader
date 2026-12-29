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
            // 内容须含非空白字符，纯空白文件不进入阅读页。
            guard text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted).location != NSNotFound else { continue }
            // UTF-8 成功不代表不是乱码：GB18030 字节能偶然构成合法 UTF-8，
            // 命中启发式时继续尝试 GB18030，避免把中文按 UTF-8 解成西里尔/希腊乱码。
            if !hasBOM, encoding == .utf8, looksLikeMisdecoded(text, data: data, gb18030: gb18030) { continue }
            return text
        }
        throw CocoaError(.fileReadInapplicableStringEncoding)
    }

    /// 判断 UTF-8 解码结果是否疑似 GB18030 字节被误读成的乱码。
    private static func looksLikeMisdecoded(_ text: NSString, data: Data, gb18030: String.Encoding) -> Bool {
        // 纯 ASCII 在两种编码下结果相同，不可能误读，直接跳过。
        guard data.contains(where: { $0 >= 0x80 }) else { return false }
        let s = text as String
        let scalars = s.unicodeScalars
        let total = scalars.count
        if total > 0 {
            var suspicious = 0
            for u in scalars {
                if u.value == 0xFFFD || (u.value < 0x20 && u.value != 0x09 && u.value != 0x0A && u.value != 0x0D) {
                    suspicious += 1
                }
            }
            if Double(suspicious) / Double(total) > 0.3 { return true }
        }
        // 后备启发：UTF-8 结果几乎不含 CJK，而 GB18030 解码后 CJK 占优，说明原文更可能是中文 GB18030。
        guard let gb = NSString(data: data, encoding: gb18030.rawValue) else { return false }
        return cjkRatio(s) < 0.1 && cjkRatio(gb as String) > 0.5
    }

    private static func cjkRatio(_ s: String) -> Double {
        let scalars = s.unicodeScalars
        guard !scalars.isEmpty else { return 0 }
        var cjk = 0
        for u in scalars where (0x4E00...0x9FFF).contains(u.value) { cjk += 1 }
        return Double(cjk) / Double(scalars.count)
    }
}
