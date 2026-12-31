import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookImportRollbackSafetyTests: XCTestCase {
    @MainActor
    private final class Fixture {
        let container: ModelContainer
        let shared: ModelContext
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let defaults: UserDefaults
        var removalRequests = Set<String>()

        init() throws {
            container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            shared = ModelContext(container)
            shared.autosaveEnabled = false
            defaults = try XCTUnwrap(UserDefaults(suiteName: "ImportRollbackTests.\(UUID())"))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }

        var committer: BookImportCommitter {
            BookImportCommitter(directory: { self.directory }, defaults: defaults) { url in
                self.removalRequests.insert(url.lastPathComponent)
            }
        }

        func copy(_ ext: String) throws -> String {
            let name = "\(UUID()).\(ext)"
            try Data([1]).write(to: directory.appending(path: name))
            return name
        }

        func enqueue(_ names: String...) {
            for name in names { BookImportCommitter.recordPendingCleanup(name, in: defaults) }
        }

        func savedBook() throws -> Book {
            let book = Book(title: "已入库", format: .txt, storedFileName: try copy("txt"),
                            coverFileName: try copy("jpg"), contentFingerprint: "existing")
            shared.insert(book)
            try shared.save()
            return book
        }
    }

    func testPendingCleanupProtectsBothSavedAndUnsavedNamesDuringRename() throws {
        let fixture = try Fixture()
        let book = try fixture.savedBook()
        let savedCopy = book.storedFileName
        let savedCover = try XCTUnwrap(book.coverFileName)
        let editedCopy = try fixture.copy("txt")
        let editedCover = try fixture.copy("jpg")
        let orphan = try fixture.copy("txt")
        fixture.enqueue(savedCopy, savedCover, editedCopy, editedCover, orphan)
        book.storedFileName = editedCopy
        book.coverFileName = editedCover

        XCTAssertEqual(fixture.committer.performPendingCleanup(in: fixture.shared), 2)
        XCTAssertEqual(fixture.removalRequests, [orphan])
        XCTAssertTrue(fixture.shared.hasChanges)

        fixture.shared.rollback()
        let restored = try XCTUnwrap(fixture.shared.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(restored.storedFileName, savedCopy)
        XCTAssertEqual(restored.coverFileName, savedCover)
        XCTAssertEqual(fixture.committer.performPendingCleanup(in: fixture.shared), 0)
        XCTAssertEqual(fixture.removalRequests, [orphan, editedCopy, editedCover])
    }

    func testPendingCleanupProtectsSavedNamesUntilDeletionIsCommitted() throws {
        let fixture = try Fixture()
        let book = try fixture.savedBook()
        let savedCopy = book.storedFileName
        let savedCover = try XCTUnwrap(book.coverFileName)
        fixture.enqueue(savedCopy, savedCover)
        fixture.shared.delete(book)

        XCTAssertEqual(fixture.committer.performPendingCleanup(in: fixture.shared), 0)
        XCTAssertTrue(fixture.removalRequests.isEmpty)
        XCTAssertTrue(fixture.shared.hasChanges)

        fixture.shared.rollback()
        let restored = try XCTUnwrap(fixture.shared.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(restored.storedFileName, savedCopy)
        XCTAssertEqual(restored.coverFileName, savedCover)
    }

    func testSaveFailureRequestsOnlyFailedBatchCopiesWithoutTouchingSharedEdits() throws {
        let fixture = try Fixture()
        let existing = try fixture.savedBook()
        let sharedCopy = try fixture.copy("txt")
        fixture.shared.insert(Book(title: "未保存", format: .txt, storedFileName: sharedCopy))
        fixture.enqueue(sharedCopy)
        let copy = try fixture.copy("pdf")
        let cover = try fixture.copy("jpg")
        let metadata = ImportedBookMetadata(title: "新书", author: "", format: .pdf, storedFileName: copy,
                                            coverFileName: cover, pageCount: 1, contentFingerprint: "new")

        let report = fixture.committer.commit([.imported(metadata)], in: fixture.shared) { batch in
            XCTAssertEqual(batch.insertedModelsArray.count, 1)
            throw CocoaError(.fileWriteOutOfSpace)
        }

        XCTAssertEqual(report.importedCount, 0)
        XCTAssertEqual(report.pendingCleanupCount, 1)
        XCTAssertEqual(fixture.removalRequests, [copy, cover])
        XCTAssertEqual(try ModelContext(fixture.container).fetch(FetchDescriptor<Book>()).map(\.title), [existing.title])
        XCTAssertEqual(fixture.shared.insertedModelsArray.count, 1)
    }

    func testParseFailureOutcomeDoesNotDiscardSuccessfulBookAndCover() throws {
        let fixture = try Fixture()
        let copy = try fixture.copy("pdf")
        let cover = try fixture.copy("jpg")
        let leftover = try fixture.copy("epub")
        fixture.enqueue(leftover)
        let metadata = ImportedBookMetadata(title: "成功", author: "", format: .pdf, storedFileName: copy,
                                            coverFileName: cover, pageCount: 1, contentFingerprint: "new")

        let report = fixture.committer.commit([
            .failed(fileName: "坏书.epub", reason: "解析失败"), .imported(metadata)
        ], in: fixture.shared)

        XCTAssertEqual(report.results, [.failed(fileName: "坏书.epub", reason: "解析失败"), .imported(title: "成功")])
        XCTAssertEqual(report.pendingCleanupCount, 0)
        XCTAssertEqual(fixture.removalRequests, [leftover])
        let saved = try XCTUnwrap(ModelContext(fixture.container).fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(saved.storedFileName, copy)
        XCTAssertEqual(saved.coverFileName, cover)
    }
}
