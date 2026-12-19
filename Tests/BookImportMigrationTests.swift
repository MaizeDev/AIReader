import SwiftData
import XCTest

@testable import AIReader

// 992a252b（引入 contentFingerprint 前）Book 的持久化字段，进度、书签沿用相同字段。
private enum PreFingerprint {
    @Model final class Book {
        @Attribute(.unique) var id: UUID
        var title: String
        var author: String
        var formatRawValue: String
        var storedFileName: String
        var coverFileName: String?
        var importedAt: Date
        var lastOpenedAt: Date?
        var pageCount: Int?

        init(id: UUID, name: String) {
            self.id = id
            title = "旧书"
            author = ""
            formatRawValue = "txt"
            storedFileName = name
            importedAt = .now
        }
    }
}

@MainActor
final class BookImportMigrationTests: XCTestCase {
    private func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: Book.self, ReadingProgress.self, ReadingBookmark.self, ShelfGroup.self,
                           ProcessingTask.self, ListeningProgress.self,
                           configurations: ModelConfiguration(url: url))
    }

    private func storeURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appending(path: "library.store")
    }

    func testUpgradeAndReimportOriginalKeepsOneCopyAndProgress() async throws {
        let url = try storeURL()
        let id = UUID()
        let folder = try BookStorage.directory(createIfNeeded: true)
        let book = folder.appending(path: "\(UUID()).txt")
        let source = url.deletingLastPathComponent().appending(path: "原书.txt")
        let data = Data("同一份旧文件".utf8)
        try data.write(to: book)
        defer { try? FileManager.default.removeItem(at: book) }
        try data.write(to: source)
        try autoreleasepool {
            let old = try ModelContainer(for: PreFingerprint.Book.self, ReadingProgress.self, ReadingBookmark.self,
                                         configurations: ModelConfiguration(url: url))
            let context = ModelContext(old)
            context.insert(PreFingerprint.Book(id: id, name: book.lastPathComponent))
            context.insert(ReadingProgress(bookID: id, txtParagraphIndex: 7))
            context.insert(ReadingBookmark(bookID: id, title: "原书签"))
            try context.save()
        }
        let upgraded = try open(url)
        let shared = ModelContext(upgraded)
        let rows = try shared.fetch(FetchDescriptor<Book>())
        XCTAssertEqual(rows.map(\.id), [id])
        XCTAssertNil(rows.first?.contentFingerprint)
        let other = url.deletingLastPathComponent().appending(path: "不同.txt")
        let different = Data("另一本旧文件".utf8)
        XCTAssertEqual(different.count, data.count)
        try different.write(to: other)
        let batch = await BookBatchImporter().run(
            urls: [source, other], knownFingerprints: Set(rows.compactMap(\.contentFingerprint))
        ) { _ in }
        defer {
            for case .imported(let metadata) in batch {
                try? FileManager.default.removeItem(at: BookStorage.fileURL(named: metadata.storedFileName))
            }
        }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let report = await BookImportCommitter(defaults: defaults).commit(batch, in: shared, checkingLegacyBooks: rows)
        let verification = ModelContext(upgraded)
        XCTAssertEqual(try verification.fetch(FetchDescriptor<ReadingProgress>()).first?.txtParagraphIndex, 7)
        XCTAssertEqual(try verification.fetch(FetchDescriptor<ReadingBookmark>()).first?.bookID, id)
        XCTAssertEqual(try Data(contentsOf: book), data)
        XCTAssertEqual(report.results, [.duplicate(title: "原书"), .imported(title: "不同")])
        let current = try verification.fetch(FetchDescriptor<Book>())
        XCTAssertEqual(current.count, 2)
        XCTAssertEqual(current.first { $0.id == id }?.storedFileName, book.lastPathComponent)
        guard case .imported(let discarded) = batch[0] else { return XCTFail() }
        let discardedURL = try BookStorage.fileURL(named: discarded.storedFileName)
        XCTAssertFalse(FileManager.default.fileExists(atPath: discardedURL.path))
        XCTAssertEqual(try Data(contentsOf: source), data)
    }
}
