import Foundation
import SwiftData

/// 批处理器返回的 imported 只表示解析成功，保存后才算入库。
@MainActor
struct BookImportCommitter {
    var directory: () throws -> URL = { try BookStorage.directory() }
    var defaults: UserDefaults = .standard
    var removeFile: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }

    /// 只有明确缺失的副本才跳过去重；无法检查的路径仍保留原记录。
    func knownFingerprints(for books: [Book]) -> Set<String> {
        let root = try? directory()
        return Set(books.compactMap { book in
            guard copyState(book.storedFileName, root: root) != .missing else { return nil }
            return book.contentFingerprint
        })
    }

    private enum CopyState { case missing, regular, unavailable }

    private func copyState(_ name: String, root: URL?) -> CopyState {
        guard Self.isCopyName(name), let root else { return .unavailable }
        do {
            let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard rootValues.isDirectory == true, rootValues.isSymbolicLink == false else { return .unavailable }
            let values = try root.resolvingSymlinksInPath().appending(component: name).resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey]
            )
            return values.isRegularFile == true && values.isSymbolicLink == false ? .regular : .unavailable
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
            return .missing
        } catch {
            return .unavailable
        }
    }

    /// 旧库没有指纹。只在后台比对本次有同等大小副本的旧书，不改写旧记录。
    func commit(
        _ outcomes: [BookBatchImporter.Outcome],
        in sharedContext: ModelContext,
        checkingLegacyBooks books: [Book]
    ) async -> ImportReport {
        let candidates = books.compactMap { $0.contentFingerprint == nil ? $0.storedFileName : nil }
        let copies = outcomes.compactMap { outcome -> String? in
            guard case .imported(let metadata) = outcome else { return nil }
            return metadata.storedFileName
        }
        guard !candidates.isEmpty, !copies.isEmpty, let root = try? directory() else {
            return commit(outcomes, in: sharedContext)
        }
        let legacy = await Task.detached(priority: .userInitiated) { () -> [String: String] in
            guard (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return [:] }
            func size(_ name: String) -> Int? {
                guard Self.isCopyName(name),
                      let values = try? root.appending(component: name).resourceValues(
                        forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
                      ), values.isRegularFile == true, values.isSymbolicLink == false else { return nil }
                return values.fileSize
            }
            let sizes = Set(copies.compactMap(size))
            var matches: [String: String] = [:]
            for name in Set(candidates) {
                guard let bytes = size(name), sizes.contains(bytes) else { continue }
                matches[name] = try? BookFingerprint.make(for: root.appending(component: name))
            }
            return matches
        }.value
        return commit(outcomes, in: sharedContext, legacyFingerprints: legacy)
    }

    func commit(
        _ outcomes: [BookBatchImporter.Outcome],
        in sharedContext: ModelContext,
        legacyFingerprints: [String: String] = [:],
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) -> ImportReport {
        guard !outcomes.isEmpty else { return ImportReport() }
        let batch = ModelContext(sharedContext.container)
        var confirmed = Set<String>()
        var discarded = Set<String>()
        var checked = outcomes
        var saveFailure: String?
        do {
            // 解析期间另一批可能已经提交。这里到保存之间不挂起，也不读取共享上下文的待保存编辑。
            let books = try batch.fetch(FetchDescriptor<Book>())
            let root = try? directory()
            func fingerprint(_ book: Book) -> String? {
                book.contentFingerprint ?? legacyFingerprints[book.storedFileName]
            }
            confirmed = Set(books.compactMap { book in
                copyState(book.storedFileName, root: root) == .missing ? nil : fingerprint(book)
            })
            var known = Set(books.compactMap(fingerprint))
            var restored = Set<String>()
            var restoredPaths: [UUID: (old: String, new: String)] = [:]
            var accepted = Set<String>()
            for (index, outcome) in outcomes.enumerated() {
                guard case .imported(let metadata) = outcome else { continue }
                if let fingerprint = metadata.contentFingerprint, !known.insert(fingerprint).inserted {
                    let missing = books.filter {
                        $0.contentFingerprint == fingerprint && $0.format == metadata.format
                            && copyState($0.storedFileName, root: root) == .missing
                    }
                    if !missing.isEmpty, !restored.contains(fingerprint),
                       copyState(metadata.storedFileName, root: root) == .regular {
                        // 引用已解析的新副本，不覆盖旧路径；保存失败可随批次一起回滚。
                        for book in missing {
                            restoredPaths[book.id] = (book.storedFileName, metadata.storedFileName)
                            book.storedFileName = metadata.storedFileName
                        }
                        restored.insert(fingerprint)
                        accepted.insert(fingerprint)
                        if let cover = metadata.coverFileName { discarded.insert(cover) }
                        continue
                    }
                    checked[index] = .duplicate(title: metadata.title, fingerprint: fingerprint)
                    discarded.formUnion(metadata.copyNames)
                    continue
                }
                batch.insert(Book(
                    title: metadata.title,
                    author: metadata.author,
                    format: metadata.format,
                    storedFileName: metadata.storedFileName,
                    coverFileName: metadata.coverFileName,
                    pageCount: metadata.pageCount,
                    contentFingerprint: metadata.contentFingerprint
                ))
                if let fingerprint = metadata.contentFingerprint { accepted.insert(fingerprint) }
            }
            if batch.hasChanges { try save(batch) }
            confirmed.formUnion(accepted)
            // 独立上下文保存不会立即刷新已加载对象。只同步已提交的路径，
            // 不保存或撤销共享上下文，也不覆盖用户尚未提交的路径编辑。
            if !restoredPaths.isEmpty, let sharedBooks = try? sharedContext.fetch(FetchDescriptor<Book>()) {
                for book in sharedBooks {
                    if let path = restoredPaths[book.id], book.storedFileName == path.old {
                        book.storedFileName = path.new
                    }
                }
            }
        } catch {
            batch.rollback()
            saveFailure = "保存失败：\(error.localizedDescription)"
        }

        var report = ImportReport()
        for outcome in checked {
            switch outcome {
            case .imported(let metadata):
                if let saveFailure {
                    discarded.formUnion(metadata.copyNames)
                    report.append(.failed(fileName: metadata.title, reason: saveFailure))
                } else {
                    report.append(.imported(title: metadata.title))
                }
            case .duplicate(let title, let fingerprint):
                // 同批占用指纹的那本可能解析或保存失败，不能据此声称书已在架上。
                if let fingerprint, !confirmed.contains(fingerprint) {
                    report.append(.failed(fileName: title, reason: saveFailure ?? "相同内容的书籍未入库，请重新导入。"))
                } else {
                    report.append(.duplicate(title: title))
                }
            case .failed(let fileName, let reason):
                report.append(.failed(fileName: fileName, reason: reason))
            }
        }
        // 解析返回后仍须保护副本，直到这次保存（或回滚）完成。
        for case .imported(let metadata) in outcomes {
            for name in metadata.copyNames { Self.endImportCopy(name) }
        }
        report.pendingCleanupCount = cleanUp(discarded, in: batch, shared: sharedContext)
        return report
    }

    private static let cleanupKey = "library.pendingImportCleanup"
    // 只在本进程有效。进程退出后，持久登记自然转为可重试的中断残留。
    private static var activeCopies = Set<String>()

    /// 在写入随机新副本之前登记；不扫描目录，也不认领既有文件。
    static func beginImportCopy(_ name: String, in defaults: UserDefaults) throws {
        guard isCopyName(name) else { throw CocoaError(.fileWriteInvalidFileName) }
        recordPendingCleanup(name, in: defaults)
        // 副本写入会跨线程/挂起；先确认这份中断账本已写出，失败就不开始复制。
        guard defaults.synchronize() else { throw CocoaError(.fileWriteUnknown) }
        activeCopies.insert(name.lowercased())
    }

    static func endImportCopy(_ name: String) {
        activeCopies.remove(name.lowercased())
    }

    /// 删除数据库引用前，批量持久登记；即使随后的删除保存失败，在架引用仍会保护文件。
    static func preparePendingCleanup(_ names: Set<String>, in defaults: UserDefaults) throws {
        guard names.allSatisfy(isCopyName) else { throw CocoaError(.fileWriteInvalidFileName) }
        guard !names.isEmpty else { return }
        let pending = Set(defaults.stringArray(forKey: cleanupKey) ?? []).union(names)
        defaults.set(Array(pending), forKey: cleanupKey)
        guard defaults.synchronize() else { throw CocoaError(.fileWriteUnknown) }
    }

    /// 复制、去重或解析失败时还没有提交结果，先登记未能删除的临时文件。
    static func recordPendingCleanup(_ name: String, in defaults: UserDefaults) {
        guard isCopyName(name) else { return }
        var pending = Set(defaults.stringArray(forKey: cleanupKey) ?? [])
        pending.insert(name)
        defaults.set(Array(pending), forKey: cleanupKey)
    }

    /// 启动时重试上次未清理成功的副本；只处理未入库的文件。
    @discardableResult
    func performPendingCleanup(in context: ModelContext) -> Int {
        // 待保存的改名或删除不能掩盖数据库中仍有效的引用。
        return cleanUp([], in: ModelContext(context.container), shared: context)
    }

    /// 只清理未入库的副本。即使上次清理中断，也要重新核对数据库引用。
    private func cleanUp(_ copies: Set<String>, in context: ModelContext, shared: ModelContext) -> Int {
        var pending = Set(defaults.stringArray(forKey: Self.cleanupKey) ?? []).union(copies)
        guard !pending.isEmpty else { return 0 }
        pending = pending.filter(Self.isCopyName)
        // 查询失败时保留待清理项，不猜测哪些文件仍被书架使用。
        if let books = try? context.fetch(FetchDescriptor<Book>()),
           let root = try? directory(),
           (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
            // 同一文件的大小写别名也视为在用。已保存引用可以出队；待保存引用仍需等下一次核对。
            func names(_ books: [Book]) -> Set<String> {
                Set(books.flatMap { [$0.storedFileName, $0.coverFileName].compactMap { $0?.lowercased() } })
            }
            let stored = names(books)
            let editing = names((shared.insertedModelsArray + shared.changedModelsArray).compactMap { $0 as? Book })
            pending = pending.filter { !stored.contains($0.lowercased()) }
            for name in pending where !editing.contains(name.lowercased())
                && !Self.activeCopies.contains(name.lowercased()) {
                let url = root.appending(component: name)
                do {
                    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isRegularFile == true, values.isSymbolicLink == false else { continue }
                    try removeFile(url)
                    pending.remove(name)
                } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                    pending.remove(name)
                } catch {
                    continue
                }
            }
        }
        defaults.set(Array(pending), forKey: Self.cleanupKey)
        // 其他批次仍在使用的副本不是本次清理失败。登记保持到其提交或下次启动。
        return pending.filter { !Self.activeCopies.contains($0.lowercased()) }.count
    }

    /// 与 BookImportService 和 BookCoverService 生成的 UUID 文件名一致，不接受路径。
    nonisolated static func isCopyName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, UUID(uuidString: String(parts[0]))?.uuidString == String(parts[0]) else { return false }
        return parts[1] == "jpg" || BookFormat(rawValue: String(parts[1])) != nil
    }
}

private extension ImportedBookMetadata {
    var copyNames: [String] { [storedFileName, coverFileName].compactMap { $0 } }
}
