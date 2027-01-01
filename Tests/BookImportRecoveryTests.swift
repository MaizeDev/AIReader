import Darwin
import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookImportRecoveryTests: XCTestCase {
    /// 每个用例只创建独立目录，保留现场；清理闭包只记录请求，不删除文件。
    @MainActor
    private final class Fixture {
        let container: ModelContainer
        let shared: ModelContext
        let directory: URL
        let defaults: UserDefaults
        let book: Book
        let oldName = "\(UUID()).txt"
        var removalRequests = Set<String>()
        private var ownedNames = Set<String>()
        private let inode: UInt64

        init(existingCopy: Bool = false) throws {
            let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            directory = parent.appending(path: "AIReader-Recovery-\(UUID())", directoryHint: .isDirectory)
            guard Darwin.mkdir(directory.path, 0o700) == 0 else { throw CocoaError(.fileWriteFileExists) }
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
            inode = try XCTUnwrap(attributes[.systemFileNumber] as? NSNumber).uint64Value
            container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            shared = ModelContext(container)
            shared.autosaveEnabled = false
            defaults = try XCTUnwrap(UserDefaults(suiteName: "BookImportRecovery.\(UUID())"))
            book = Book(title: "保留的标题", author: "原作者", format: .txt, storedFileName: oldName,
                        coverFileName: "\(UUID()).jpg", importedAt: Date(timeIntervalSince1970: 123),
                        pageCount: 10, contentFingerprint: "same", manualOrder: 7)
            book.pdfBookmarks = [2, 5]
            let ink = PDFInk(pageIndex: 2, data: Data([4, 5, 6]))
            book.pdfInk = [ink]
            ink.book = book
            shared.insert(book)
            try shared.save()
            try write(try XCTUnwrap(book.coverFileName), data: Data([3]))
            if existingCopy { try write(oldName) }
        }

        func verifyOwnedDirectory() throws {
            let fm = FileManager.default
            let attrs = try fm.attributesOfItem(atPath: directory.path)
            guard directory.resolvingSymlinksInPath() == directory,
                  (attrs[.systemFileNumber] as? NSNumber)?.uint64Value == inode,
                  (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  try Set(fm.contentsOfDirectory(atPath: directory.path)) == ownedNames else {
                throw CocoaError(.fileReadNoPermission)
            }
        }

        func write(_ name: String, data: Data = Data("自造恢复正文".utf8)) throws {
            try verifyOwnedDirectory()
            guard !name.contains("/"), name != ".", name != ".." else { throw CocoaError(.fileWriteInvalidFileName) }
            let url = directory.appending(component: name)
            try data.write(to: url, options: .withoutOverwriting)
            ownedNames.insert(name)
            XCTAssertEqual(url.resolvingSymlinksInPath(), url)
        }

        func metadata(fingerprint: String = "same", cover: Bool = true) throws -> ImportedBookMetadata {
            let name = "\(UUID()).txt"
            try write(name)
            let coverName = cover ? "\(UUID()).jpg" : nil
            if let coverName { try write(coverName, data: Data([9])) }
            return ImportedBookMetadata(title: "重新导入", author: "新作者", format: .txt,
                                        storedFileName: name, coverFileName: coverName,
                                        pageCount: nil, contentFingerprint: fingerprint)
        }

        var committer: BookImportCommitter {
            BookImportCommitter(directory: { self.directory }, defaults: defaults) { url in
                try self.verifyOwnedDirectory()
                XCTAssertEqual(url.deletingLastPathComponent(), self.directory)
                XCTAssertTrue(self.ownedNames.contains(url.lastPathComponent))
                self.removalRequests.insert(url.lastPathComponent)
            }
        }

        func savedBooks() throws -> [Book] {
            try ModelContext(container).fetch(FetchDescriptor<Book>())
        }

        func assertIdentity(_ restored: Book, fileName: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(restored.id, book.id, file: file, line: line)
            XCTAssertEqual(restored.storedFileName, fileName, file: file, line: line)
            XCTAssertEqual(restored.title, "保留的标题", file: file, line: line)
            XCTAssertEqual(restored.author, "原作者", file: file, line: line)
            XCTAssertEqual(restored.importedAt, Date(timeIntervalSince1970: 123), file: file, line: line)
            XCTAssertEqual(restored.coverFileName, book.coverFileName, file: file, line: line)
            XCTAssertEqual(restored.pageCount, 10, file: file, line: line)
            XCTAssertEqual(restored.manualOrder, 7, file: file, line: line)
            XCTAssertEqual(restored.pdfBookmarks, [2, 5], file: file, line: line)
            XCTAssertEqual(restored.pdfInk.map(\.data), [Data([4, 5, 6])], file: file, line: line)
            XCTAssertEqual(restored.pdfInk.first?.book?.id, book.id, file: file, line: line)
        }
    }

    func testMissingCopyRestoresOldIdentityAndBothProgressRecords() async throws {
        let f = try Fixture()
        let reading = ReadingProgress.Record(page: nil, offset: 42, progression: nil)
        ReadingProgress.save(reading, for: f.book.id)
        SpeechProgress.save(for: f.book.id, segment: 3, location: 42)
        let metadata = try f.metadata()
        f.book.author = "用户未保存的作者"
        XCTAssertTrue(f.committer.knownFingerprints(for: [f.book]).isEmpty)
        let report = f.committer.commit([.imported(metadata)], in: f.shared)
        XCTAssertEqual(report.importedCount, 1)
        XCTAssertEqual(report.duplicateCount, 0)
        let books = try f.savedBooks()
        XCTAssertEqual(books.count, 1)
        f.assertIdentity(try XCTUnwrap(books.first), fileName: metadata.storedFileName)
        XCTAssertEqual(try Data(contentsOf: f.directory.appending(component: metadata.storedFileName)), Data("自造恢复正文".utf8))
        XCTAssertEqual(ReadingProgress.load(for: f.book.id), reading)
        XCTAssertEqual(SpeechProgress.load(for: f.book.id), SpeechProgress.Record(segment: 3, location: 42))
        XCTAssertEqual(f.removalRequests, [try XCTUnwrap(metadata.coverFileName)])
        // 已加载的书架对象也必须立即使用新路径。
        await Task.yield()
        XCTAssertEqual(f.book.storedFileName, metadata.storedFileName)
        XCTAssertEqual(f.book.author, "用户未保存的作者")
        XCTAssertTrue(f.shared.hasChanges)
        try f.verifyOwnedDirectory()
    }

    func testSaveFailurePreservesOldRecordAndDoesNotConfirmBatchDuplicate() throws {
        let f = try Fixture()
        let metadata = try f.metadata()
        f.book.title = "用户未保存的编辑"
        let report = f.committer.commit([.imported(metadata), .duplicate(title: "同批重复", fingerprint: "same")],
                                        in: f.shared) { context in
            XCTAssertTrue(context.insertedModelsArray.isEmpty)
            throw CocoaError(.fileWriteOutOfSpace)
        }
        XCTAssertEqual(report.failureCount, 2)
        XCTAssertEqual(report.duplicateCount, 0)
        let books = try f.savedBooks()
        XCTAssertEqual(books.count, 1)
        f.assertIdentity(try XCTUnwrap(books.first), fileName: f.oldName)
        XCTAssertEqual(f.book.title, "用户未保存的编辑")
        XCTAssertTrue(f.shared.hasChanges)
        XCTAssertEqual(f.removalRequests, [metadata.storedFileName, try XCTUnwrap(metadata.coverFileName)])
    }

    func testExistingCopyRemainsDuplicateAndOverlappingRecoveryRechecksSavedPath() throws {
        let existing = try Fixture(existingCopy: true)
        XCTAssertEqual(existing.committer.knownFingerprints(for: [existing.book]), ["same"])
        let duplicate = try existing.metadata()
        XCTAssertEqual(existing.committer.commit([.imported(duplicate)], in: existing.shared).duplicateCount, 1)
        existing.assertIdentity(try XCTUnwrap(existing.savedBooks().first), fileName: existing.oldName)

        let missing = try Fixture()
        let first = try missing.metadata()
        let second = try missing.metadata()
        XCTAssertEqual(missing.committer.commit([.imported(first)], in: missing.shared).importedCount, 1)
        XCTAssertEqual(missing.committer.commit([.imported(second)], in: missing.shared).duplicateCount, 1)
        let books = try missing.savedBooks()
        XCTAssertEqual(books.count, 1)
        missing.assertIdentity(try XCTUnwrap(books.first), fileName: first.storedFileName)
        XCTAssertFalse(missing.removalRequests.contains(first.storedFileName))
        XCTAssertTrue(missing.removalRequests.contains(second.storedFileName))
    }

    func testDifferentFingerprintDoesNotReplaceMissingBookAndUnavailableRootStaysKnown() throws {
        let f = try Fixture()
        let metadata = try f.metadata(fingerprint: "different")
        XCTAssertEqual(f.committer.commit([.imported(metadata)], in: f.shared).importedCount, 1)
        let books = try f.savedBooks()
        XCTAssertEqual(books.count, 2)
        f.assertIdentity(try XCTUnwrap(books.first { $0.id == f.book.id }), fileName: f.oldName)
        let unavailable = BookImportCommitter(directory: { throw CocoaError(.fileReadNoPermission) }, defaults: f.defaults)
        XCTAssertEqual(unavailable.knownFingerprints(for: [f.book]), ["same"])
        let missingRoot = BookImportCommitter(directory: { f.directory.appending(component: "尚未重建的Books") }, defaults: f.defaults)
        XCTAssertTrue(missingRoot.knownFingerprints(for: [f.book]).isEmpty)
    }

    func testMissingReplacementOrDifferentFormatCannotRestoreOldRecord() throws {
        let f = try Fixture()
        let absent = ImportedBookMetadata(title: "副本也缺失", author: "", format: .txt,
                                          storedFileName: "\(UUID()).txt", coverFileName: nil,
                                          pageCount: nil, contentFingerprint: "same")
        let report = f.committer.commit([.imported(absent)], in: f.shared)
        XCTAssertEqual(report.failureCount, 1)
        f.assertIdentity(try XCTUnwrap(f.savedBooks().first), fileName: f.oldName)
        let metadata = try f.metadata()
        let mismatch = ImportedBookMetadata(title: metadata.title, author: "", format: .pdf,
                                            storedFileName: metadata.storedFileName, coverFileName: nil,
                                            pageCount: nil, contentFingerprint: "same")
        XCTAssertEqual(f.committer.commit([.imported(mismatch)], in: f.shared).failureCount, 1)
        f.assertIdentity(try XCTUnwrap(f.savedBooks().first), fileName: f.oldName)
    }
}
