import Foundation
import SwiftData

/// 批处理器返回的 imported 只表示解析成功，保存后才算入库。
@MainActor
struct BookImportCommitter {
    var directory: () throws -> URL = { try BookStorage.directory() }
    var defaults: UserDefaults = .standard
    var removeFile: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }

    func commit(
        _ outcomes: [BookBatchImporter.Outcome],
        in sharedContext: ModelContext,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) -> ImportReport {
        guard !outcomes.isEmpty else { return ImportReport() }
        let batch = ModelContext(sharedContext.container)
        var copies: Set<String> = []
        for case .imported(let metadata) in outcomes {
            batch.insert(Book(
                title: metadata.title,
                author: metadata.author,
                format: metadata.format,
                storedFileName: metadata.storedFileName,
                coverFileName: metadata.coverFileName,
                pageCount: metadata.pageCount,
                contentFingerprint: metadata.contentFingerprint
            ))
            copies.insert(metadata.storedFileName)
            if let cover = metadata.coverFileName { copies.insert(cover) }
        }

        var saveFailure: String?
        do {
            if batch.hasChanges { try save(batch) }
        } catch {
            batch.rollback()
            saveFailure = "保存失败：\(error.localizedDescription)"
        }

        var report = ImportReport()
        report.pendingCleanupCount = cleanUp(saveFailure == nil ? [] : copies, in: batch)
        for outcome in outcomes {
            switch outcome {
            case .imported(let metadata):
                if let saveFailure {
                    report.append(.failed(fileName: metadata.title, reason: saveFailure))
                } else {
                    report.append(.imported(title: metadata.title))
                }
            case .duplicate(let title):
                report.append(.duplicate(title: title))
            case .failed(let fileName, let reason):
                report.append(.failed(fileName: fileName, reason: reason))
            }
        }
        return report
    }

    /// 只重试失败批次交出的副本。即使上次清理中断，也要重新核对数据库引用。
    private func cleanUp(_ copies: Set<String>, in context: ModelContext) -> Int {
        let key = "library.pendingImportCleanup"
        var pending = Set(defaults.stringArray(forKey: key) ?? []).union(copies)
        guard !pending.isEmpty else { return 0 }
        pending = pending.filter(Self.isCopyName)
        // 查询失败时保留待清理项，不猜测哪些文件仍被书架使用。
        if let books = try? context.fetch(FetchDescriptor<Book>()),
           let root = try? directory(),
           (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
            for book in books {
                pending.remove(book.storedFileName)
                if let cover = book.coverFileName { pending.remove(cover) }
            }
            for name in pending {
                let url = root.appending(component: name)
                do {
                    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                    try removeFile(url)
                    pending.remove(name)
                } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                    pending.remove(name)
                } catch {
                    continue
                }
            }
        }
        defaults.set(Array(pending), forKey: key)
        return pending.count
    }

    /// 与 BookImportService 和 BookCoverService 生成的 UUID 文件名一致，不接受路径。
    private static func isCopyName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, UUID(uuidString: String(parts[0]))?.uuidString == String(parts[0]) else { return false }
        return parts[1] == "jpg" || BookFormat(rawValue: String(parts[1])) != nil
    }
}
