import Foundation
import PDFKit

struct PDFDocumentService: Sendable {
    private let segmentationService = SentenceSegmentationService()

    func document(at url: URL, bookID: UUID, title: String) throws -> PublicationDocument {
        guard let pdf = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
        let chapters = (0..<pdf.pageCount).compactMap { pageIndex -> SourceChapter? in
            guard let page = pdf.page(at: pageIndex),
                  let pageText = page.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !pageText.isEmpty else { return nil }

            let blocks = pageText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .enumerated()
                .map { lineIndex, line in
                    SourceTextBlock(text: line, locator: "pdf://page/\(pageIndex)/line/\(lineIndex)")
                }
            return SourceChapter(
                title: "第 \(pageIndex + 1) 页",
                locator: "pdf://page/\(pageIndex)",
                paragraphs: blocks
            )
        }
        return segmentationService.makeDocument(bookID: bookID, chapters: chapters)
    }
}
