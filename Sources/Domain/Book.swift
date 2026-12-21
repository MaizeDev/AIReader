import Foundation
import SwiftData

enum BookFormat: String, Codable, CaseIterable {
    case epub
    case pdf
    case txt

    var displayName: String {
        switch self {
        case .epub: "EPUB"
        case .pdf: "PDF"
        case .txt: "TXT"
        }
    }
}

@Model
final class Book {
    @Attribute(.unique) var id: UUID
    var title: String
    var author: String
    var formatRawValue: String
    var storedFileName: String
    var coverFileName: String?
    var importedAt: Date
    var pageCount: Int?
    var contentFingerprint: String?
    var manualOrder: Int?
    var pdfBookmarks: [Int]?
    @Relationship(deleteRule: .cascade, inverse: \PDFInk.book) var pdfInk: [PDFInk] = []

    func hasBookmark(at index: Int) -> Bool {
        pdfBookmarks?.contains(index) == true
    }

    func toggleBookmark(at index: Int) {
        if hasBookmark(at: index) {
            pdfBookmarks?.removeAll { $0 == index }
        } else {
            pdfBookmarks = (pdfBookmarks ?? []) + [index]
        }
    }

    var format: BookFormat {
        BookFormat(rawValue: formatRawValue) ?? .txt
    }

    var displayMetadata: BookTitleCleaner.Result {
        BookTitleCleaner.clean(title: title, author: author)
    }

    var displayTitle: String { displayMetadata.title }
    var displayAuthor: String { displayMetadata.author }

    init(
        id: UUID = UUID(),
        title: String,
        author: String = "",
        format: BookFormat,
        storedFileName: String,
        coverFileName: String? = nil,
        importedAt: Date = .now,
        pageCount: Int? = nil,
        contentFingerprint: String? = nil,
        manualOrder: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.formatRawValue = format.rawValue
        self.storedFileName = storedFileName
        self.coverFileName = coverFileName
        self.importedAt = importedAt
        self.pageCount = pageCount
        self.contentFingerprint = contentFingerprint
        self.manualOrder = manualOrder
    }
}
