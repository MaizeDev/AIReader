import Foundation
import SwiftData

@MainActor
struct BookRemovalService {
    struct Report: Equatable {
        let notice: String
        let failureCount: Int
    }

    var onRemoved: (UUID) -> Void = { _ in }
    var clearProgress: (UUID) -> Void = { id in
        SpeechProgress.clear(for: id)
        ReadingProgress.clear(for: id)
    }
    var preparePendingCleanup: (Set<String>) throws -> Void = {
        try BookImportCommitter.preparePendingCleanup($0, in: .standard)
    }
    var recordPendingCleanup: (String) -> Void = {
        BookImportCommitter.recordPendingCleanup($0, in: .standard)
    }
    var directory: () throws -> URL = {
        let root = try BookStorage.directory()
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw CocoaError(.fileWriteNoPermission)
        }
        return root
    }
    var removeFile: (URL) throws -> Void = { url in
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink == false else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try FileManager.default.removeItem(at: url)
    }

    func remove(
        _ ids: Set<UUID>,
        in context: ModelContext,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> Report? {
        // 确认时重新核对整个书架，不能只依赖弹窗打开时的查询结果。
        let books = try context.fetch(FetchDescriptor<Book>())
        let targets = books.filter { ids.contains($0.id) }
        guard let first = targets.first else { return nil }

        // 删除前快照所有后续需要的值。书籍和封面共用同一目录，比较时忽略大小写。
        let removedIDs = targets.map(\.id)
        let notice = targets.count == 1 ? "已移除《\(first.displayTitle)》" : "已移除 \(targets.count) 本书"
        var retained = Set<String>()
        var candidates = Set<String>()
        for book in books {
            let names = [book.storedFileName, book.coverFileName].compactMap { $0 }
            if ids.contains(book.id) {
                // 只清理与重试队列相同的 App 副本名；在架引用不做此限制。
                candidates.formUnion(names.filter(BookImportCommitter.isCopyName))
            } else {
                retained.formUnion(names.map { $0.lowercased() })
            }
        }

        let files = candidates.filter { !retained.contains($0.lowercased()) }

        // 数据库提交后进程可能立即结束。先持久登记全部无引用副本，
        // 同步失败时不触碰数据库、进度或文件；保存回滚后的登记由启动引用核对安全出队。
        if !files.isEmpty { try preparePendingCleanup(files) }

        for book in targets { context.delete(book) }
        do {
            try save(context)
        } catch {
            context.rollback()
            throw error
        }

        for id in removedIDs {
            onRemoved(id)
            clearProgress(id)
        }
        guard !files.isEmpty else { return Report(notice: notice, failureCount: 0) }
        let root = Result { try directory() }
        var failures = 0
        for name in files {
            do {
                try removeFile(root.get().appending(component: name))
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                continue
            } catch {
                failures += 1
                recordPendingCleanup(name)
            }
        }
        return Report(notice: notice, failureCount: failures)
    }
}
