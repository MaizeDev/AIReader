import Foundation

/// 内部定位字符串的构造与解析。
///
/// 句子、段落、章节共用同一套 locator 约定，避免各服务各写一份字符串拼接。
enum SourceLocator {
    static let pdfPagePrefix = "pdf://page/"

    static func pdfPage(_ page: Int) -> String {
        "\(pdfPagePrefix)\(page)"
    }

    static func pdfLine(page: Int, line: Int) -> String {
        "pdf://page/\(page)/line/\(line)"
    }

    static func pdfParagraph(page: Int, paragraph: Int) -> String {
        "pdf://page/\(page)/paragraph/\(paragraph)"
    }

    static func txtParagraph(_ index: Int) -> String {
        "txt://paragraph/\(index)"
    }

    static func txtChapter(_ index: Int) -> String {
        "txt://chapter/\(index)"
    }

    /// 从 "pdf://page/12/..." 中取出页码。
    static func pdfPageNumber(from locator: String) -> Int? {
        guard locator.hasPrefix(pdfPagePrefix) else { return nil }
        let digits = locator.dropFirst(pdfPagePrefix.count).prefix(while: \.isNumber)
        return digits.isEmpty ? nil : Int(digits)
    }
}
