import Foundation
import SwiftData

/// 书籍与封面文件的落盘位置。
///
/// 统一放在 Application Support/Books，保证与 SwiftData 记录分离，
/// 删除书籍时只需要清理这一层。
enum BookStorage {
    static func directory(createIfNeeded: Bool = false) throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: createIfNeeded
        )
        let directory = base.appending(path: "Books", directoryHint: .isDirectory)
        if createIfNeeded {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    static func fileURL(named fileName: String) throws -> URL {
        try directory().appending(path: fileName)
    }

    static func deleteFile(named fileName: String) {
        guard let url = try? fileURL(named: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}


@MainActor
enum LibraryRemoval {
    /// 先一次性提交全部记录，再清理文件，避免逐本保存导致部分删除。
    static func remove(_ books: [Book], in context: ModelContext) throws {
        guard !books.isEmpty else { return }
        let ids = Set(books.map(\.id))
        let files = books.flatMap { [$0.storedFileName, $0.coverFileName].compactMap { $0 } }
        let progress = try context.fetch(FetchDescriptor<ReadingProgress>())
        let listening = try context.fetch(FetchDescriptor<ListeningProgress>())
        let bookmarks = try context.fetch(FetchDescriptor<ReadingBookmark>())
        let tasks = try context.fetch(FetchDescriptor<ProcessingTask>())
        do {
            for item in progress where ids.contains(item.bookID) { context.delete(item) }
            for item in listening where ids.contains(item.bookID) { context.delete(item) }
            for item in bookmarks where ids.contains(item.bookID) { context.delete(item) }
            for task in tasks where task.bookID.map(ids.contains) == true { context.delete(task) }
            for book in books { context.delete(book) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        for file in files { BookStorage.deleteFile(named: file) }
        let cache = PublicationDocumentCacheService()
        for id in ids {
            cache.remove(bookID: id)
            try? ReaderHighlightStore(bookID: id).save([])
        }
    }
}
