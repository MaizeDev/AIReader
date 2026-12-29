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
        BookDisplayMetadataCache.shared.metadata(title: title, author: author)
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

/// 按 title + author 缓存清洗结果，避免书架滚动、搜索过滤和排序时对同一本书重复跑正则。
/// `Book.displayMetadata` 同时被 `ShelfSortOrder.apply` 等非隔离代码读取，因此不加 @MainActor，改用锁保护。
private final class BookDisplayMetadataCache: @unchecked Sendable {
    static let shared = BookDisplayMetadataCache()

    private struct Key: Hashable {
        let title: String
        let author: String
    }

    private let lock = NSLock()
    private var storage: [Key: BookTitleCleaner.Result] = [:]
    private var order: [Key] = []
    private let limit = 512

    func metadata(title: String, author: String) -> BookTitleCleaner.Result {
        let key = Key(title: title, author: author)
        lock.lock()
        if let cached = storage[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        // 计算放在锁外用纯函数 BookTitleCleaner 完成，避免重入与长时间持锁。
        let result = BookTitleCleaner.clean(title: title, author: author)
        lock.lock()
        if storage[key] == nil {
            storage[key] = result
            order.append(key)
            if order.count > limit {
                let evicted = order.removeFirst()
                storage.removeValue(forKey: evicted)
            }
        }
        lock.unlock()
        return result
    }
}
