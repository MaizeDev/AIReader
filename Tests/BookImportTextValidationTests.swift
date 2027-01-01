import Darwin
import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookImportTextValidationTests: XCTestCase {
    @MainActor
    private final class Fixture {
        let root: URL
        let sources: URL
        let books: URL
        let defaults: UserDefaults
        let container: ModelContainer
        let context: ModelContext
        private var inodes: [URL: UInt64] = [:]
        private var originals: [URL: Data] = [:]
        var removed = Set<String>()
        var failRemoval = false
        let key = "library.pendingImportCleanup"

        init() throws {
            root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appending(path: "AIReader-TextImport-\(UUID())", directoryHint: .isDirectory)
            sources = root.appending(path: "sources", directoryHint: .isDirectory)
            books = root.appending(path: "books", directoryHint: .isDirectory)
            for directory in [root, sources, books] {
                guard Darwin.mkdir(directory.path, 0o700) == 0 else { throw CocoaError(.fileWriteFileExists) }
                let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
                inodes[directory] = try XCTUnwrap(attributes[.systemFileNumber] as? NSNumber).uint64Value
            }
            defaults = try XCTUnwrap(UserDefaults(suiteName: "TextImport.\(UUID())"))
            container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            context = ModelContext(container)
            context.autosaveEnabled = false
        }

        func verifyDirectories() throws {
            for directory in [root, sources, books] {
                let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
                guard directory.resolvingSymlinksInPath() == directory,
                      attributes[.type] as? FileAttributeType == .typeDirectory,
                      (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == inodes[directory],
                      (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
                    throw CocoaError(.fileReadNoPermission)
                }
            }
        }

        func source(_ bytes: Data) throws -> URL {
            try verifyDirectories()
            let url = sources.appending(component: "\(UUID()).txt")
            try bytes.write(to: url, options: .withoutOverwriting)
            originals[url] = bytes
            return url
        }

        var pending: Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }

        func removeOwnedCopy(_ url: URL) throws {
            // 此目录及其全部副本仅由本用例创建；核对归属后适用自动化测试清理例外。
            try verifyDirectories()
            guard url.deletingLastPathComponent() == books, url.resolvingSymlinksInPath() == url,
                  url.pathExtension == "txt", UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  pending.contains(url.lastPathComponent) else { throw CocoaError(.fileReadNoPermission) }
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
                throw CocoaError(.fileReadNoPermission)
            }
            if failRemoval { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.removeItem(at: url)
            removed.insert(url.lastPathComponent)
        }

        var service: BookImportService {
            BookImportService(defaults: defaults, directory: { self.books }, removeFile: { try self.removeOwnedCopy($0) })
        }

        var committer: BookImportCommitter {
            BookImportCommitter(directory: { self.books }, defaults: defaults, removeFile: { try self.removeOwnedCopy($0) })
        }

        func savedBooks() throws -> [Book] {
            try ModelContext(container).fetch(FetchDescriptor<Book>())
        }

        func assertOriginalsUnchanged(file: StaticString = #filePath, line: UInt = #line) throws {
            try verifyDirectories()
            for (url, bytes) in originals {
                XCTAssertEqual(try Data(contentsOf: url), bytes, file: file, line: line)
            }
        }
    }

    func testEmptyAndWhitespaceCopiesFailWithoutDatabaseRowsOrCopies() async throws {
        let f = try Fixture()
        let blanks = [Data(), Data(" \t\r\n".utf8), Data("\u{a0}".utf8), Data("\u{2003}".utf8),
                      Data([0xef, 0xbb, 0xbf]) + Data(" \n".utf8),
                      try XCTUnwrap(" \t\n".data(using: .utf16))]
        for bytes in blanks {
            let staged = try await f.service.stage(from: f.source(bytes))
            do {
                _ = try await f.service.finish(staged)
                XCTFail("空白文本不能解析成功")
            } catch CocoaError.fileReadInapplicableStringEncoding {}
            XCTAssertFalse(FileManager.default.fileExists(atPath: staged.destinationURL.path))
            XCTAssertTrue(f.removed.contains(staged.storedFileName))
        }
        XCTAssertTrue(try f.savedBooks().isEmpty)
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.pending.isEmpty)
        try f.assertOriginalsUnchanged()
    }

    func testUndecodableCopiesFailWithoutDatabaseRowsOrCopies() async throws {
        let f = try Fixture()
        for bytes in [Data([0xff]), Data([0x81])] {
            let source = try f.source(bytes)
            let staged = try await f.service.stage(from: source)
            do {
                _ = try await f.service.finish(staged)
                XCTFail("不可解码文本不能解析成功")
            } catch CocoaError.fileReadInapplicableStringEncoding {}
            XCTAssertFalse(FileManager.default.fileExists(atPath: staged.destinationURL.path))
        }
        XCTAssertTrue(try f.savedBooks().isEmpty)
        XCTAssertEqual(f.removed.count, 2)
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertTrue(f.pending.isEmpty)
        try f.assertOriginalsUnchanged()
    }

    func testMixedBatchKeepsValidEncodingsAndRejectsOnlyInvalidFiles() async throws {
        let f = try Fixture()
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let valid = [Data("Привет Ελλάδα 中文".utf8), try XCTUnwrap("中文𠀀".data(using: gb)),
                     try XCTUnwrap("UTF16 正文".data(using: .utf16))]
        let urls = try ([Data(" \n".utf8), valid[0], Data([0xff]), valid[1], valid[2]]).map { try f.source($0) }
        var progress: [Int] = []
        let outcomes = await BookBatchImporter(service: f.service).run(urls: urls, knownFingerprints: []) { progress.append($0) }
        let report = f.committer.commit(outcomes, in: f.context)
        XCTAssertEqual(progress, [1, 2, 3, 4, 5])
        XCTAssertEqual(report.importedCount, 3)
        XCTAssertEqual(report.failureCount, 2)
        XCTAssertEqual(report.pendingCleanupCount, 0)
        XCTAssertEqual(f.removed.count, 2)
        let saved = try f.savedBooks()
        XCTAssertEqual(saved.count, 3)
        let stored = try saved.map { try Data(contentsOf: f.books.appending(component: $0.storedFileName)) }
        XCTAssertEqual(Set(stored), Set(valid))
        XCTAssertEqual(try Set(FileManager.default.contentsOfDirectory(atPath: f.books.path)), Set(saved.map(\.storedFileName)))
        for index in [0, 2] {
            guard case .failed(let name, let reason) = outcomes[index] else { return XCTFail("坏文件必须报告失败") }
            XCTAssertEqual(name, urls[index].lastPathComponent)
            XCTAssertFalse(reason.isEmpty)
        }
        XCTAssertTrue(f.pending.isEmpty)
        try f.assertOriginalsUnchanged()
    }

    func testFailedCleanupRemainsRegisteredAndCanRetryAfterRejection() async throws {
        let f = try Fixture()
        f.failRemoval = true
        let source = try f.source(Data([0xff]))
        let staged = try await f.service.stage(from: source)
        do {
            _ = try await f.service.finish(staged)
            XCTFail("不可解码文本不能解析成功")
        } catch CocoaError.fileReadInapplicableStringEncoding {}
        XCTAssertTrue(try f.savedBooks().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.destinationURL.path))
        XCTAssertEqual(f.pending, [staged.storedFileName])
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 1)
        f.failRemoval = false
        XCTAssertEqual(f.committer.performPendingCleanup(in: f.context), 0)
        XCTAssertEqual(f.removed, [staged.storedFileName])
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.destinationURL.path))
        XCTAssertTrue(f.pending.isEmpty)
        try f.assertOriginalsUnchanged()
    }

    func testRejectedTextDoesNotReplaceMissingBookRecord() async throws {
        let f = try Fixture()
        let source = try f.source(Data(" \n".utf8))
        let missing = Book(title: "原书", format: .txt, storedFileName: "\(UUID()).txt",
                           contentFingerprint: try BookFingerprint.make(for: source))
        f.context.insert(missing)
        try f.context.save()
        let originalName = missing.storedFileName
        let outcomes = await BookBatchImporter(service: f.service).run(
            urls: [source], knownFingerprints: f.committer.knownFingerprints(for: [missing])) { _ in }
        let report = f.committer.commit(outcomes, in: f.context)
        XCTAssertEqual(report.failureCount, 1)
        XCTAssertEqual(report.importedCount, 0)
        let saved = try XCTUnwrap(f.savedBooks().first)
        XCTAssertEqual(try f.savedBooks().count, 1)
        XCTAssertEqual(saved.id, missing.id)
        XCTAssertEqual(saved.storedFileName, originalName)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: f.books.path).isEmpty)
        XCTAssertTrue(f.pending.isEmpty)
        try f.assertOriginalsUnchanged()
    }
}
