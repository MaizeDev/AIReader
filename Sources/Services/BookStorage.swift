import Foundation
import SwiftData

/// 书籍与封面文件的落盘位置。
///
/// 统一放在 Application Support/Books，保证与 SwiftData 记录分离。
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
}

@MainActor
enum LibraryRemoval {
    /// 只提交已入库的目标记录，不保存或回滚书架上下文中的其他编辑。
    @discardableResult
    static func remove(_ books: [Book], in shared: ModelContext) throws -> LibraryRemovalCleanup.Status {
        guard !books.isEmpty else { return .complete }
        let context = ModelContext(shared.container)
        context.autosaveEnabled = false
        let requested = Set(books.map(\.persistentModelID))
        let targets = try context.fetch(FetchDescriptor<Book>()).filter { requested.contains($0.persistentModelID) }
        guard !targets.isEmpty else { return LibraryRemovalCleanup.retry(in: shared) }
        let ids = Set(targets.map(\.id))
        let progress = try context.fetch(FetchDescriptor<ReadingProgress>())
        let listening = try context.fetch(FetchDescriptor<ListeningProgress>())
        let bookmarks = try context.fetch(FetchDescriptor<ReadingBookmark>())
        let tasks = try context.fetch(FetchDescriptor<ProcessingTask>())
        let cleanup = try LibraryRemovalCleanup(in: shared.container)
        try cleanup.prepare(targets)
        do {
            for item in progress where ids.contains(item.bookID) { context.delete(item) }
            for item in listening where ids.contains(item.bookID) { context.delete(item) }
            for item in bookmarks where ids.contains(item.bookID) { context.delete(item) }
            for task in tasks where task.bookID.map(ids.contains) == true { context.delete(task) }
            for book in targets { context.delete(book) }
            try context.save()
        } catch {
            context.rollback()
            try cleanup.cancel()
            throw error
        }
        return LibraryRemovalCleanup.retry(in: shared)
    }
}
