import Darwin
import SwiftData
import UIKit
import XCTest

@testable import AIReader

@MainActor
final class BookImportInterruptionTests: XCTestCase {
    @MainActor
    private final class Fixture {
        let directory: URL
        let suite = "ImportInterruption.\(UUID())"
        let defaults: UserDefaults
        let container: ModelContainer
        let context: ModelContext
        let inode: UInt64
        var requests = Set<String>()
        let key = "library.pendingImportCleanup"

        init() throws {
            directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appending(path: "AIReader-Interruption-\(UUID())", directoryHint: .isDirectory)
            guard Darwin.mkdir(directory.path, 0o700) == 0 else { throw CocoaError(.fileWriteFileExists) }
            inode = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: directory.path)[.systemFileNumber]
                as? NSNumber).uint64Value
            defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            context = ModelContext(container)
            context.autosaveEnabled = false
        }

        func verifyDirectory() throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
            guard directory.resolvingSymlinksInPath() == directory,
                  (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == inode,
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
                throw CocoaError(.fileReadNoPermission)
            }
        }

        func write(_ name: String, _ data: Data = Data("自造内容".utf8)) throws -> URL {
            try verifyDirectory()
            guard !name.contains("/"), name != ".", name != ".." else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            let url = directory.appending(component: name)
            try data.write(to: url, options: .withoutOverwriting)
            return url
        }

        var pending: Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }

        func request(_ url: URL) throws {
            try verifyDirectory()
            XCTAssertEqual(url.deletingLastPathComponent(), directory)
            XCTAssertEqual(url.resolvingSymlinksInPath(), url)
            XCTAssertTrue(pending.contains(url.lastPathComponent), "任何清理前必须已有归属登记")
            requests.insert(url.lastPathComponent)
        }

        var service: BookImportService {
            BookImportService(defaults: defaults, directory: { self.directory }, removeFile: { try self.request($0) })
        }

        var committer: BookImportCommitter {
            BookImportCommitter(directory: { self.directory }, defaults: defaults, removeFile: { try self.request($0) })
        }
    }

    // 所有文件留在每用例独占目录，删除闭包仅记录请求，不删除文件。
    func testStagedAndParsedCopyStaysRegisteredAndProtectedUntilCommit() async throws {
        let f = try Fixture()
        let source = try f.write("原件.txt")
        let staged = try await f.service.stage(from: source)
        XCTAssertEqual(f.pending, [staged.storedFileName])
        let reopenedDefaults = try XCTUnwrap(UserDefaults(suiteName: f.suite))
        XCTAssertEqual(reopenedDefaults.stringArray(forKey: f.key), [staged.storedFileName])
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        let metadata = try await f.service.finish(staged)
        XCTAssertEqual(f.pending, [metadata.storedFileName])
        XCTAssertEqual(f.committer.commit([.duplicate(title: "另一批")], in: f.context).pendingCleanupCount, 0)
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertEqual(f.committer.commit([.imported(metadata)], in: f.context).importedCount, 1)
        XCTAssertTrue(f.pending.isEmpty)
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertEqual(try ModelContext(f.container).fetch(FetchDescriptor<Book>()).map(\.storedFileName),
                       [metadata.storedFileName])
        XCTAssertEqual(try Data(contentsOf: source), Data("自造内容".utf8))
    }

    func testRegistrationBeforePartialCopyProtectsItUntilInterruptedOwnerIsGone() throws {
        let f = try Fixture()
        let name = "\(UUID()).epub"
        try BookImportCommitter.beginImportCopy(name, in: f.defaults)
        defer { BookImportCommitter.endImportCopy(name) }
        XCTAssertEqual(f.pending, [name], "尚未写任何字节就登记")
        _ = try f.write(name, Data([0, 1]))
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.requests.isEmpty)
        // 模拟下次进程只有持久账本、没有旧进程的活跃持有。
        BookImportCommitter.endImportCopy(name)
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertEqual(f.requests, [name])
        XCTAssertTrue(f.pending.isEmpty)
    }

    func testPDFBookAndCoverRemainRegisteredUntilSaveFailureReleasesBoth() async throws {
        let f = try Fixture()
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { renderer in
            renderer.beginPage()
            ("自造PDF" as NSString).draw(at: CGPoint(x: 5, y: 5), withAttributes: nil)
        }
        let source = try f.write("原件.pdf", data)
        let staged = try await f.service.stage(from: source)
        let metadata = try await f.service.finish(staged)
        let cover = try XCTUnwrap(metadata.coverFileName)
        let copies: Set<String> = [metadata.storedFileName, cover]
        XCTAssertEqual(f.pending, copies)
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.requests.isEmpty)
        let report = f.committer.commit([.imported(metadata)], in: f.context) { _ in
            throw CocoaError(.fileWriteOutOfSpace)
        }
        XCTAssertEqual(report.failureCount, 1)
        XCTAssertEqual(report.pendingCleanupCount, 0)
        XCTAssertEqual(f.requests, copies)
        XCTAssertEqual(try ModelContext(f.container).fetchCount(FetchDescriptor<Book>()), 0)
        XCTAssertEqual(try Data(contentsOf: source), data)
    }

    func testParseFailureAndDiscardReleaseActiveProtectionForRetry() async throws {
        let f = try Fixture()
        let source = try f.write("损坏.pdf")
        let staged = try await f.service.stage(from: source)
        do {
            _ = try await f.service.finish(staged)
            XCTFail("损坏PDF不应成功")
        } catch BookImportError.unableToReadPDF {}
        XCTAssertEqual(f.requests, [staged.storedFileName])
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.pending.isEmpty)
        let text = try f.write("重复.txt")
        let duplicate = try await f.service.stage(from: text)
        f.service.discard(duplicate)
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.requests.contains(duplicate.storedFileName))
        XCTAssertTrue(f.pending.isEmpty)
    }

    func testStartupOnlyUsesJournalAndPreservesSavedAndUnsavedReferences() throws {
        let f = try Fixture()
        let bookName = "\(UUID()).txt"
        let coverName = "\(UUID()).jpg"
        let partial = "\(UUID()).epub"
        let unknown = "\(UUID()).pdf"
        let editing = "\(UUID()).txt"
        let missing = "\(UUID()).txt"
        for name in [bookName, coverName, partial, unknown, editing] { _ = try f.write(name) }
        let book = Book(title: "有效书籍", format: .txt, storedFileName: bookName, coverFileName: coverName)
        f.context.insert(book)
        try f.context.save()
        book.storedFileName = editing
        // 预置上次进程留下的账本，包含保存已完成但来不及出账的副本。
        f.defaults.set([bookName, coverName, partial, editing, missing, "../原件.txt"], forKey: f.key)
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 1)
        XCTAssertEqual(f.requests, [partial])
        XCTAssertEqual(f.pending, [editing])
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.directory.appending(component: unknown).path))
        f.context.rollback()
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertEqual(f.requests, [partial, editing])
        XCTAssertEqual(try ModelContext(f.container).fetch(FetchDescriptor<Book>()).first?.storedFileName, bookName)
    }

    func testCancelledParseReleasesCopyWithoutCommitting() async throws {
        let f = try Fixture()
        let source = try f.write("中断.txt")
        let staged = try await f.service.stage(from: source)
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await f.service.finish(staged)
        }
        do {
            _ = try await task.value
            XCTFail("取消的解析不应返回成功")
        } catch is CancellationError {}
        XCTAssertEqual(f.requests, [staged.storedFileName])
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.pending.isEmpty)
        XCTAssertEqual(try ModelContext(f.container).fetchCount(FetchDescriptor<Book>()), 0)
    }
}
