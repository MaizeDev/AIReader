import Foundation
import PDFKit

enum PDFDocumentServiceError: LocalizedError {
    case passwordProtected

    var errorDescription: String? {
        "这个 PDF 受密码保护，请先移除密码后重新导入。"
    }
}

/// PDF 文本抽取。
///
/// PDF 的 `page.string` 是「按视觉行」换行，直接按行切段会让句子在行尾断开。
/// 这里先把同一段落内的行合并回一个段落，再交给切句服务。
struct PDFDocumentService: Sendable {
    private let segmentationService = SentenceSegmentationService()

    func document(at url: URL, bookID: UUID, title: String) throws -> PublicationDocument {
        guard let pdf = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
        guard !pdf.isLocked else { throw PDFDocumentServiceError.passwordProtected }
        let chapters = try (0..<pdf.pageCount).compactMap { pageIndex -> SourceChapter? in
            try Task.checkCancellation()
            guard let page = pdf.page(at: pageIndex),
                  let pageText = page.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !pageText.isEmpty else { return nil }

            let paragraphs = Self.paragraphs(from: pageText)
                .enumerated()
                .map { index, text in
                    SourceTextBlock(text: text, locator: SourceLocator.pdfParagraph(page: pageIndex, paragraph: index))
                }
            guard !paragraphs.isEmpty else { return nil }
            return SourceChapter(
                title: "第 \(pageIndex + 1) 页",
                locator: SourceLocator.pdfPage(pageIndex),
                paragraphs: paragraphs
            )
        }
        return segmentationService.makeDocument(bookID: bookID, chapters: chapters)
    }

    /// 把一页的文本行合并为段落。
    ///
    /// 规则：
    /// - 空行是段落边界。
    /// - 上一行以句末标点结尾、或以冒号收尾且很短（标题）时，开启新段落。
    /// - 其余情况视为同一段落的换行，合并时英文补空格、中文直接相连。
    /// - 行尾连字符（英文断词）在合并时去掉，并且不补空格。
    static func paragraphs(from pageText: String) -> [String] {
        let lines = pageText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        var paragraphs: [String] = []
        var buffer = ""

        func flush() {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { paragraphs.append(trimmed) }
            buffer = ""
        }

        for line in lines {
            if line.isEmpty {
                flush()
                continue
            }
            if buffer.isEmpty {
                buffer = line
                continue
            }
            if endsParagraph(buffer) {
                flush()
                buffer = line
                continue
            }
            buffer = join(buffer, line)
        }
        flush()
        return paragraphs
    }

    private static func endsParagraph(_ line: String) -> Bool {
        if TextLineJoiner.endsParagraph(line) { return true }
        // 短标题/术语行（以冒号结尾）也视为段落边界。
        if line.count <= 24, let last = line.last, "：:".contains(last) { return true }
        return false
    }

    private static func join(_ left: String, _ right: String) -> String {
        TextLineJoiner.join(left, right)
    }
}
