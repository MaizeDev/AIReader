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
    var lastOpenedAt: Date?
    var pageCount: Int?
    /// 源文件内容指纹，用于重复导入去重。旧记录可能为 nil。
    var contentFingerprint: String?
    /// 手动排序位置。`LibrarySortOrder.manual` 按它升序排列；nil 表示还没被手动排过。
    var manualOrder: Int?
    /// 所属自定义分组；nil 表示未分类。
    var groupID: UUID?

    var format: BookFormat {
        BookFormat(rawValue: formatRawValue) ?? .txt
    }

    /// 保留原始元数据，展示时去掉明确的来源、丛书标记和重复署名。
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
        lastOpenedAt: Date? = nil,
        pageCount: Int? = nil,
        contentFingerprint: String? = nil,
        manualOrder: Int? = nil,
        groupID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.formatRawValue = format.rawValue
        self.storedFileName = storedFileName
        self.coverFileName = coverFileName
        self.importedAt = importedAt
        self.lastOpenedAt = lastOpenedAt
        self.pageCount = pageCount
        self.contentFingerprint = contentFingerprint
        self.manualOrder = manualOrder
        self.groupID = groupID
    }
}

@Model
final class ReadingProgress {
    @Attribute(.unique) var bookID: UUID
    var chapterID: UUID?
    var sentenceID: UUID?
    var sourceLocator: String?
    var pdfPageIndex: Int
    var txtParagraphIndex: Int
    var updatedAt: Date

    init(
        bookID: UUID,
        chapterID: UUID? = nil,
        sentenceID: UUID? = nil,
        sourceLocator: String? = nil,
        pdfPageIndex: Int = 0,
        txtParagraphIndex: Int = 0,
        updatedAt: Date = .now
    ) {
        self.bookID = bookID
        self.chapterID = chapterID
        self.sentenceID = sentenceID
        self.sourceLocator = sourceLocator
        self.pdfPageIndex = pdfPageIndex
        self.txtParagraphIndex = txtParagraphIndex
        self.updatedAt = updatedAt
    }
}

@Model
final class ReadingBookmark {
    @Attribute(.unique) var id: UUID
    var bookID: UUID
    var title: String
    var sourceLocator: String?
    var positionIndex: Int?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        bookID: UUID,
        title: String,
        sourceLocator: String? = nil,
        positionIndex: Int? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.bookID = bookID
        self.title = title
        self.sourceLocator = sourceLocator
        self.positionIndex = positionIndex
        self.createdAt = createdAt
    }
}

/// 用户自定义书架分组。
///
/// 一本书最多属于一个分组；分组只是书架的视图，不影响阅读数据。
@Model
final class ShelfGroup {
    @Attribute(.unique) var id: UUID
    var name: String
    /// 分组在书架上的显示顺序，升序。
    var sortIndex: Int
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        sortIndex: Int = 0,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.sortIndex = sortIndex
        self.createdAt = createdAt
    }
}
