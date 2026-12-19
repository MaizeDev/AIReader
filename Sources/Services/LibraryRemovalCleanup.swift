import Foundation
import SwiftData

/// 与书架数据库同目录的删除清单。只记录本地副本名与书籍 ID，不接收任意路径或共享音频键。
@MainActor
struct LibraryRemovalCleanup {
    enum Status: Equatable {
        case complete
        case pending(Int)
        case unavailable
    }

    private enum Item: Codable, Hashable {
        case copy(String)
        case parsed(UUID)
        case highlights(UUID)
    }

    private struct References {
        let ids: Set<UUID>
        let names: Set<String>

        init(_ books: [Book]) {
            ids = Set(books.map(\.id))
            names = Set(books.flatMap { [$0.storedFileName, $0.coverFileName].compactMap { $0?.lowercased() } })
        }

        func contains(_ item: Item) -> Bool {
            switch item {
            case .copy(let name): names.contains(name.lowercased())
            case .parsed(let id), .highlights(let id): ids.contains(id)
            }
        }
    }

    private let url: URL
    private let previous: Set<Item>

    init(in container: ModelContainer) throws {
        guard container.configurations.count == 1, let store = container.configurations.first else {
            throw CocoaError(.fileReadUnknown)
        }
        // 预览和内存测试不能消费正式书架的清单。
        let base = store.isStoredInMemoryOnly
            ? FileManager.default.temporaryDirectory.appending(component: "memory-\(ObjectIdentifier(container))")
            : store.url
        url = base.appendingPathExtension("pending-removal.json")
        do {
            try Self.requireType(.typeRegular, at: url)
            previous = try JSONDecoder().decode(Set<Item>.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            previous = []
        }
    }

    /// 先原子登记，再提交数据库。中途退出时，重试会剔除仍在架的文件。
    func prepare(_ books: [Book]) throws {
        var pending = previous
        for book in books {
            for name in [book.storedFileName, book.coverFileName].compactMap({ $0 }) {
                try Self.validate(name)
                pending.insert(.copy(name))
            }
            pending.insert(.parsed(book.id))
            pending.insert(.highlights(book.id))
        }
        try write(pending)
    }

    func cancel() throws { try write(previous) }

    private func write(_ items: Set<Item>) throws {
        if items.isEmpty {
            try Self.requireType(.typeRegular, at: url)
            try FileManager.default.removeItem(at: url)
        } else {
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
        }
    }

    /// 清理失败不等于数据库删除失败。查询或清单更新失败时保留原清单，下一次重新核对。
    static func retry(in shared: ModelContext) -> Status {
        do {
            let queue = try Self(in: shared.container)
            guard !queue.previous.isEmpty else { return .complete }
            let context = ModelContext(shared.container)
            let books = try context.fetch(FetchDescriptor<Book>())
            let stored = References(books)
            // 删除后共享上下文可能仍持有目标的旧编辑。只为尚在架的编辑与新插入项暂缓清理。
            let inserted = shared.insertedModelsArray.compactMap { $0 as? Book }
            let changed = shared.changedModelsArray.compactMap { $0 as? Book }.filter { stored.ids.contains($0.id) }
            let edits = References(inserted + changed)
            var pending = Set<Item>()
            for item in queue.previous where !stored.contains(item) {
                if edits.contains(item) {
                    pending.insert(item)
                    continue
                }
                do {
                    switch item {
                    case .copy(let name):
                        try validate(name)
                        try remove(BookStorage.fileURL(named: name))
                    case .parsed(let id):
                        try remove(PublicationDocumentCacheService().cacheFileURL(bookID: id))
                    case .highlights(let id):
                        try remove(ReaderHighlightStore(bookID: id, directory: BookStorage.directory()).url)
                    }
                } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
                    // 可能在删除成功与更新清单之间退出；重复执行视为成功。
                } catch {
                    pending.insert(item)
                }
            }
            if pending != queue.previous { try queue.write(pending) }
            return pending.isEmpty ? .complete : .pending(pending.count)
        } catch {
            return .unavailable
        }
    }

    private static func validate(_ name: String) throws {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, UUID(uuidString: String(parts[0]))?.uuidString == String(parts[0]),
              parts[1] == "jpg" || BookFormat(rawValue: String(parts[1])) != nil else {
            throw CocoaError(.fileReadInvalidFileName)
        }
    }

    private static func requireType(_ type: FileAttributeType, at url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == type else { throw CocoaError(.fileReadCorruptFile) }
    }

    private static func remove(_ file: URL) throws {
        try requireType(.typeDirectory, at: file.deletingLastPathComponent())
        try requireType(.typeRegular, at: file)
        try FileManager.default.removeItem(at: file)
    }
}
