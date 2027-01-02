import Darwin
import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookRemovalRecoveryTests: XCTestCase {
    private static let cleanupKey = "library.pendingImportCleanup"

    /// 不触碰 standard；同步快照模拟下次进程能读取的账本。
    private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
        var arrays: [String: [String]] = [:]
        var synchronizedArrays: [String: [String]] = [:]
        var canSynchronize = true
        var setCount = 0
        var synchronizeCount = 0

        init(snapshot: [String: [String]] = [:]) {
            super.init(suiteName: "RemovalRecovery.\(UUID())")!
            arrays = snapshot
            synchronizedArrays = snapshot
        }

        override func stringArray(forKey key: String) -> [String]? { arrays[key] }

        override func set(_ value: Any?, forKey key: String) {
            arrays[key] = value as? [String]
            setCount += 1
        }

        override func synchronize() -> Bool {
            synchronizeCount += 1
            if canSynchronize { synchronizedArrays = arrays }
            return canSynchronize
        }
    }

    @MainActor
    private final class Fixture {
        let context: ModelContext
        let defaults = MemoryDefaults()
        var removed: [UUID] = []
        var cleared: [UUID] = []
        var attempted = Set<String>()

        init(_ books: [Book]) throws {
            let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            context = ModelContext(container)
            context.autosaveEnabled = false
            for book in books { context.insert(book) }
            try context.save()
        }

        var service: BookRemovalService {
            BookRemovalService(
                onRemoved: { self.removed.append($0) },
                clearProgress: { self.cleared.append($0) },
                preparePendingCleanup: { try BookImportCommitter.preparePendingCleanup($0, in: self.defaults) },
                recordPendingCleanup: { BookImportCommitter.recordPendingCleanup($0, in: self.defaults) },
                directory: { XCTFail("本例不应访问目录"); throw CocoaError(.fileReadNoPermission) },
                removeFile: { self.attempted.insert($0.lastPathComponent) }
            )
        }

        var pending: Set<String> { Set(defaults.stringArray(forKey: BookRemovalRecoveryTests.cleanupKey) ?? []) }
        var persisted: Set<String> { Set(defaults.synchronizedArrays[BookRemovalRecoveryTests.cleanupKey] ?? []) }

        func storedIDs() throws -> Set<UUID> {
            Set(try ModelContext(context.container).fetch(FetchDescriptor<Book>()).map(\.id))
        }
    }

    /// 只创建本例独占目录和文件，核所有者、inode、真实路径和内容；全部保留，绝不实际删除。
    @MainActor
    private final class Sandbox {
        let directory: URL
        let inode: UInt64
        let names: Set<String>
        private let data = Data("自造删除中断测试副本".utf8)
        var requests = Set<String>()

        init(names: Set<String>) throws {
            self.names = names
            let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            directory = parent.appending(path: "AIReader-RemovalRecovery-\(UUID())", directoryHint: .isDirectory)
            guard Darwin.mkdir(directory.path, 0o700) == 0 else { throw CocoaError(.fileWriteFileExists) }
            let attrs = try FileManager.default.attributesOfItem(atPath: directory.path)
            inode = try XCTUnwrap(attrs[.systemFileNumber] as? NSNumber).uint64Value
            for name in names {
                guard BookImportCommitter.isCopyName(name) else { throw CocoaError(.fileWriteInvalidFileName) }
                try data.write(to: directory.appending(component: name), options: .withoutOverwriting)
            }
            try verify()
        }

        func verify() throws {
            let fm = FileManager.default
            let attrs = try fm.attributesOfItem(atPath: directory.path)
            guard directory.resolvingSymlinksInPath() == directory,
                  (attrs[.systemFileNumber] as? NSNumber)?.uint64Value == inode,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  attrs[.type] as? FileAttributeType == .typeDirectory,
                  Set(try fm.contentsOfDirectory(atPath: directory.path)) == names else {
                throw CocoaError(.fileReadNoPermission)
            }
            for name in names {
                let url = directory.appending(component: name)
                let values = try fm.attributesOfItem(atPath: url.path)
                guard url.resolvingSymlinksInPath() == url,
                      values[.type] as? FileAttributeType == .typeRegular,
                      (values[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                      (values[.referenceCount] as? NSNumber)?.intValue == 1,
                      try Data(contentsOf: url) == data else { throw CocoaError(.fileReadNoPermission) }
            }
        }

        func request(_ url: URL) throws {
            try verify()
            guard url.deletingLastPathComponent() == directory, names.contains(url.lastPathComponent) else {
                throw CocoaError(.fileReadNoPermission)
            }
            requests.insert(url.lastPathComponent)
        }
    }

    func testBatchPreparationPersistsAllNamesOnceAndPreservesExistingJournal() throws {
        let old = "\(UUID()).epub"
        let defaults = MemoryDefaults(snapshot: [Self.cleanupKey: [old]])
        let names: Set<String> = ["\(UUID()).pdf", "\(UUID()).jpg", "\(UUID()).txt"]

        try BookImportCommitter.preparePendingCleanup(names, in: defaults)

        XCTAssertEqual(Set(defaults.synchronizedArrays[Self.cleanupKey] ?? []), names.union([old]))
        XCTAssertEqual(defaults.setCount, 1)
        XCTAssertEqual(defaults.synchronizeCount, 1)
    }

    func testInvalidBatchFailsBeforeAnyJournalWrite() throws {
        let defaults = MemoryDefaults()
        XCTAssertThrowsError(try BookImportCommitter.preparePendingCleanup(["\(UUID()).txt", "../original.txt"], in: defaults))
        XCTAssertEqual(defaults.setCount, 0)
        XCTAssertEqual(defaults.synchronizeCount, 0)
        XCTAssertTrue(defaults.synchronizedArrays.isEmpty)
        try BookImportCommitter.preparePendingCleanup([], in: defaults)
        XCTAssertEqual(defaults.setCount, 0)
        XCTAssertEqual(defaults.synchronizeCount, 0)
    }

    func testSynchronizationFailureHasNoDatabaseProgressPlaybackOrFileEffects() throws {
        let target = Book(title: "甲", format: .pdf, storedFileName: "\(UUID()).pdf", coverFileName: "\(UUID()).jpg")
        let f = try Fixture([target])
        let id = target.id
        f.defaults.canSynchronize = false

        XCTAssertThrowsError(try f.service.remove([id], in: f.context) { _ in XCTFail("同步失败不应保存") })

        XCTAssertEqual(f.defaults.synchronizeCount, 1)
        XCTAssertEqual(f.pending, [target.storedFileName, try XCTUnwrap(target.coverFileName)])
        XCTAssertTrue(f.persisted.isEmpty)
        XCTAssertFalse(f.context.hasChanges)
        XCTAssertTrue(f.context.deletedModelsArray.isEmpty)
        XCTAssertEqual(try f.storedIDs(), [id])
        XCTAssertTrue(f.removed.isEmpty)
        XCTAssertTrue(f.cleared.isEmpty)
        XCTAssertTrue(f.attempted.isEmpty)
    }

    func testCommittedDeletionInterruptedBeforeFilesIsRecoveredFromSynchronizedJournal() throws {
        let names: Set<String> = ["\(UUID()).pdf", "\(UUID()).jpg", "\(UUID()).txt"]
        let sorted = names.sorted()
        let a = Book(title: "甲", format: .pdf, storedFileName: sorted[0], coverFileName: sorted[1])
        let b = Book(title: "乙", format: .txt, storedFileName: sorted[2])
        let f = try Fixture([a, b])
        let sandbox = try Sandbox(names: names)
        let ids: Set<UUID> = [a.id, b.id]
        enum Interrupted: Error { case afterCommit }

        // 保存钩子在真实 save 后中止，模拟提交已完成、尚未进入副本清理的进程边界。
        XCTAssertThrowsError(try f.service.remove(ids, in: f.context) { context in
            XCTAssertEqual(f.persisted, names, "数据库提交前就必须整批同步")
            XCTAssertTrue(f.attempted.isEmpty)
            try context.save()
            throw Interrupted.afterCommit
        })
        XCTAssertTrue(try f.storedIDs().isEmpty)
        XCTAssertTrue(f.attempted.isEmpty)
        XCTAssertTrue(f.removed.isEmpty)
        XCTAssertTrue(f.cleared.isEmpty)

        let reopened = MemoryDefaults(snapshot: f.defaults.synchronizedArrays)
        let committer = BookImportCommitter(directory: { sandbox.directory }, defaults: reopened,
                                            removeFile: { try sandbox.request($0) })
        XCTAssertEqual(committer.performPendingCleanup(in: ModelContext(f.context.container)), 0)
        XCTAssertEqual(sandbox.requests, names)
        XCTAssertEqual(reopened.stringArray(forKey: Self.cleanupKey), [])
        try sandbox.verify()
    }

    func testSaveFailureLeavesJournalButStartupProtectsSavedBookAndCoverReferences() throws {
        let name = "\(UUID()).pdf"
        let cover = "\(UUID()).jpg"
        let target = Book(title: "甲", format: .pdf, storedFileName: name, coverFileName: cover)
        let f = try Fixture([target])
        let id = target.id
        let sandbox = try Sandbox(names: [name, cover])

        XCTAssertThrowsError(try f.service.remove([id], in: f.context) { _ in
            XCTAssertEqual(f.persisted, [name, cover])
            throw CocoaError(.fileWriteOutOfSpace)
        })
        XCTAssertEqual(try f.storedIDs(), [id])
        XCTAssertEqual(f.pending, [name, cover])
        XCTAssertTrue(f.removed.isEmpty)
        XCTAssertTrue(f.cleared.isEmpty)
        XCTAssertTrue(f.attempted.isEmpty)
        let reopened = MemoryDefaults(snapshot: f.defaults.synchronizedArrays)
        let committer = BookImportCommitter(directory: { sandbox.directory }, defaults: reopened,
                                            removeFile: { try sandbox.request($0) })
        XCTAssertEqual(committer.performPendingCleanup(in: ModelContext(f.context.container)), 0)
        XCTAssertTrue(sandbox.requests.isEmpty)
        XCTAssertEqual(reopened.stringArray(forKey: Self.cleanupKey), [])
        try sandbox.verify()
    }
}
