import Foundation
import PDFKit

/// 播放器只保留值快照，不持有 SwiftData 对象、阅读器或 PDF 文档。
struct SpeechSource: Equatable {
    let bookID: UUID
    let title: String
    let author: String
    let coverFileName: String?
    let storedFileName: String
    let format: BookFormat
    let chapterTitles: [String: String]
    /// 从 0 起算。PDF 授权仅限这一页，不能随阅读器滚动而变化。
    let pageIndex: Int?

    init(book: Book, pageIndex: Int? = nil, chapterTitles: [String: String] = [:]) {
        bookID = book.id
        title = book.displayTitle
        author = book.displayAuthor
        coverFileName = book.coverFileName
        storedFileName = book.storedFileName
        format = book.format
        self.chapterTitles = chapterTitles
        self.pageIndex = pageIndex
    }

    func matches(_ other: SpeechSource) -> Bool {
        bookID == other.bookID && pageIndex == other.pageIndex
    }

    @MainActor
    func extractContent() async -> EPUBSpeechContent? {
        guard let url = try? BookStorage.fileURL(named: storedFileName) else { return nil }
        switch format {
        case .epub:
            return await ReadiumPublicationService().extractSpeechContent(at: url)
        case .txt:
            guard let text = try? await ReaderFile.text(at: url) else { return nil }
            return EPUBSpeechContent(text: text as String, anchors: [])
        case .pdf:
            guard let pageIndex, let document = try? await ReaderFile.pdf(at: url),
                  (0..<document.pageCount).contains(pageIndex),
                  let text = document.page(at: pageIndex)?.string else { return nil }
            return EPUBSpeechContent(text: text, anchors: [])
        }
    }

    var scope: String {
        if let pageIndex { return "《\(title)》第 \(pageIndex + 1) 页的文字" }
        return "《\(title)》的书籍文字"
    }
}
