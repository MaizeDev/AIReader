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
    var importedAt: Date
    var lastOpenedAt: Date?
    var pageCount: Int?

    var format: BookFormat {
        BookFormat(rawValue: formatRawValue) ?? .txt
    }

    init(
        id: UUID = UUID(),
        title: String,
        author: String = "",
        format: BookFormat,
        storedFileName: String,
        importedAt: Date = .now,
        lastOpenedAt: Date? = nil,
        pageCount: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.formatRawValue = format.rawValue
        self.storedFileName = storedFileName
        self.importedAt = importedAt
        self.lastOpenedAt = lastOpenedAt
        self.pageCount = pageCount
    }
}
