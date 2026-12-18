import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookImportCommitterTests: XCTestCase {
    @MainActor
    private struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let suite = UUID().uuidString
        let defaults: UserDefaults
        let existing = Book(title: "旧书", format: .txt, storedFileName: "\(UUID()).txt",
                            coverFileName: "\(UUID()).jpg", contentFingerprint: "old")
        let unrelated = "\(UUID()).txt"
        let original = "原件.pdf"

        init() throws {
            container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            context = ModelContext(container)
            defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            context.insert(existing)
            try context.save()
            existing.title = "未保存的修改"
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for name in [existing.storedFileName, existing.coverFileName!, unrelated, original] {
                try Data([1]).write(to: directory.appending(path: name))
            }
        }

        func tearDown() throws {
            defaults.removePersistentDomain(forName: suite)
            try FileManager.default.removeItem(at: directory)
        }

        func files() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
        }

        func mixedBatch() throws -> [BookBatchImporter.Outcome] {
            let pdf = ImportedBookMetadata(title: "甲", author: "作者", format: .pdf,
                                           storedFileName: "\(UUID()).pdf", coverFileName: "\(UUID()).jpg",
                                           pageCount: 3, contentFingerprint: "a")
            let txt = ImportedBookMetadata(title: "乙", author: "", format: .txt,
                                           storedFileName: "\(UUID()).txt", coverFileName: nil,
                                           pageCount: nil, contentFingerprint: "b")
            for name in [pdf.storedFileName, pdf.coverFileName!, txt.storedFileName] {
                try Data([2]).write(to: directory.appending(path: name))
            }
            return [.imported(pdf), .duplicate(title: "旧书"),
                    .failed(fileName: "损坏.pdf", reason: "解析失败"), .imported(txt)]
        }
    }

    func testSaveFailureRollsBackOnlyBatchAndRemovesCopiesAndCover() throws {
        let fixture = try Fixture()
        defer { try? fixture.tearDown() }
        let before = try fixture.files()
        let service = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults)
        let report = service.commit(try fixture.mixedBatch(), in: fixture.context) { context in
            XCTAssertEqual(context.insertedModelsArray.count, 2)
            throw NSError(domain: "ImportTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "空间不足"])
        }

        XCTAssertEqual(report.importedCount, 0)
        XCTAssertEqual(report.pendingCleanupCount, 0)
        XCTAssertEqual(report.title, "书籍导入失败")
        XCTAssertEqual(report.results, [
            .failed(fileName: "甲", reason: "保存失败：空间不足"), .duplicate(title: "旧书"),
            .failed(fileName: "损坏.pdf", reason: "解析失败"), .failed(fileName: "乙", reason: "保存失败：空间不足")
        ])
        let verification = ModelContext(fixture.container)
        XCTAssertEqual(try verification.fetch(FetchDescriptor<Book>()).map(\.title), ["旧书"])
        XCTAssertEqual(fixture.existing.title, "未保存的修改")
        XCTAssertTrue(fixture.context.hasChanges)
        XCTAssertEqual(try fixture.files(), before)
    }

    func testCleanupFailureIsReportedAndRetriedWithFreshCopiesOnNextImport() throws {
        let fixture = try Fixture()
        defer { try? fixture.tearDown() }
        let before = try fixture.files()
        let batch = try fixture.mixedBatch()
        guard case .imported(let first) = batch[0] else { return XCTFail() }
        let cover = try XCTUnwrap(first.coverFileName)
        let failing = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults) { url in
            if url.lastPathComponent == cover { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.removeItem(at: url)
        }
        let failed = failing.commit(batch, in: fixture.context) { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertEqual(failed.importedCount, 0)
        XCTAssertEqual(failed.pendingCleanupCount, 1)
        XCTAssertTrue(failed.summary.contains("下次导入时重试清理"))
        XCTAssertEqual(try fixture.files(), before.union([cover]))

        let retry = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults)
        let report = retry.commit(try fixture.mixedBatch(), in: fixture.context)
        XCTAssertEqual(report.pendingCleanupCount, 0)
        XCTAssertEqual(report.results, [
            .imported(title: "甲"), .duplicate(title: "旧书"),
            .failed(fileName: "损坏.pdf", reason: "解析失败"), .imported(title: "乙")
        ])
        let verification = ModelContext(fixture.container)
        let books = try verification.fetch(FetchDescriptor<Book>())
        XCTAssertEqual(books.compactMap(\.contentFingerprint).sorted(), ["a", "b", "old"])
        let pdf = try XCTUnwrap(books.first { $0.title == "甲" })
        let txt = try XCTUnwrap(books.first { $0.title == "乙" })
        XCTAssertEqual(pdf.author, "作者")
        XCTAssertEqual(pdf.pageCount, 3)
        XCTAssertNil(txt.coverFileName)
        let newCover = try XCTUnwrap(pdf.coverFileName)
        XCTAssertNotEqual(newCover, cover)
        XCTAssertEqual(try fixture.files(), before.union([pdf.storedFileName, newCover, txt.storedFileName]))
        XCTAssertTrue(books.contains { $0.title == "旧书" })
        XCTAssertEqual(fixture.existing.title, "未保存的修改")
        XCTAssertTrue(fixture.context.hasChanges)
        XCTAssertEqual(try fixture.context.fetchCount(FetchDescriptor<Book>()), 3)
    }

    func testCleanupRejectsPathsAndSkipsReferencedFiles() throws {
        let fixture = try Fixture()
        defer { try? fixture.tearDown() }
        let outside = fixture.directory.deletingLastPathComponent().appending(path: "\(UUID()).txt")
        try Data([1]).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let before = try fixture.files()
        let service = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults)
        let outcomes: [BookBatchImporter.Outcome] = [fixture.existing.storedFileName, "../\(outside.lastPathComponent)",
                                                      fixture.original].map { name in
            .imported(ImportedBookMetadata(title: "异常", author: "", format: .txt, storedFileName: name,
                                           coverFileName: fixture.existing.coverFileName, pageCount: nil,
                                           contentFingerprint: nil))
        }
        let report = service.commit(outcomes, in: fixture.context) { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertEqual(report.importedCount, 0)
        XCTAssertEqual(try fixture.files(), before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    func testRetryProtectsNewReferencesAndForgetsAlreadyMissingCopies() throws {
        let fixture = try Fixture()
        defer { try? fixture.tearDown() }
        let batch = try fixture.mixedBatch()
        guard case .imported(let pdf) = batch[0], case .imported(let txt) = batch[3] else { return XCTFail() }
        let failing = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults) { _ in
            throw CocoaError(.fileWriteNoPermission)
        }
        let failed = failing.commit(batch, in: fixture.context) { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertEqual(failed.pendingCleanupCount, 3)
        try FileManager.default.removeItem(at: fixture.directory.appending(path: txt.storedFileName))
        let before = try fixture.files()
        let retry = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults)
        let report = retry.commit([.imported(pdf)], in: fixture.context)
        XCTAssertEqual(report.pendingCleanupCount, 0)
        XCTAssertEqual(try fixture.files(), before)
    }

    func testBatchImporterCanReimportOriginalsOnceAfterSaveFailure() async throws {
        let fixture = try Fixture()
        defer { try? fixture.tearDown() }
        let urls = ["甲.txt", "乙.txt"].map { fixture.directory.appending(path: $0) }
        for url in urls { try Data(url.lastPathComponent.utf8).write(to: url) }
        let service = BookImportCommitter(defaults: fixture.defaults)
        var copies: [URL] = []
        defer { for url in copies { try? FileManager.default.removeItem(at: url) } }
        for attempt in 1...3 {
            let known = try fixture.context.fetch(FetchDescriptor<Book>()).compactMap(\.contentFingerprint)
            let outcomes = await BookBatchImporter().run(urls: urls, knownFingerprints: Set(known)) { _ in }
            for case .imported(let metadata) in outcomes {
                copies.append(try BookStorage.fileURL(named: metadata.storedFileName))
            }
            switch attempt {
            case 1:
                let failed = service.commit(outcomes, in: fixture.context) { _ in throw CocoaError(.fileWriteOutOfSpace) }
                XCTAssertEqual(failed.failureCount, 2)
                XCTAssertEqual(copies.count, 2)
                XCTAssertTrue(copies.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
            case 2:
                XCTAssertEqual(service.commit(outcomes, in: fixture.context).importedTitles, ["甲", "乙"])
            default:
                XCTAssertEqual(service.commit(outcomes, in: fixture.context).duplicates, ["甲", "乙"])
            }
        }
        let verification = ModelContext(fixture.container)
        XCTAssertEqual(try verification.fetchCount(FetchDescriptor<Book>()), 3)
        for url in urls { XCTAssertEqual(try Data(contentsOf: url), Data(url.lastPathComponent.utf8)) }
    }

    func testEmptyDuplicateAndParseFailuresDoNotSave() throws {
        let fixture = try Fixture()
        defer { try? fixture.tearDown() }
        let service = BookImportCommitter(directory: { fixture.directory }, defaults: fixture.defaults)
        let unexpectedSave: (ModelContext) -> Void = { _ in XCTFail("没有新增书籍时不应保存") }
        XCTAssertTrue(service.commit([], in: fixture.context, save: unexpectedSave).isEmpty)
        let duplicate = service.commit([.duplicate(title: "旧书")], in: fixture.context, save: unexpectedSave)
        XCTAssertTrue(duplicate.isSingleOutcome)
        XCTAssertEqual(duplicate.duplicates, ["旧书"])
        let failed = service.commit([.failed(fileName: "a", reason: "损坏"), .failed(fileName: "b", reason: "锁定")],
                                    in: fixture.context, save: unexpectedSave)
        XCTAssertEqual(failed.results, [.failed(fileName: "a", reason: "损坏"), .failed(fileName: "b", reason: "锁定")])
    }
}
