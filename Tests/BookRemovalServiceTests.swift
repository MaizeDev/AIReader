import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookRemovalServiceTests: XCTestCase {
    private let pdf = "\(UUID()).pdf"
    private let cover = "\(UUID()).jpg"
    private let text = "\(UUID()).txt"

    @MainActor
    private final class Fixture {
        let context: ModelContext
        var cleared: [UUID] = []
        var attempted: [String] = []
        var pending: [String] = []
        var prepared = Set<String>()
        var errors: [String: CocoaError.Code] = [:]

        init(_ books: [Book]) throws {
            let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            context = ModelContext(container)
            for book in books { context.insert(book) }
            try context.save()
        }

        var service: BookRemovalService {
            BookRemovalService(
                clearProgress: { self.cleared.append($0) },
                preparePendingCleanup: { self.prepared.formUnion($0) },
                recordPendingCleanup: { self.pending.append($0) },
                directory: { URL(filePath: "/mock/Books", directoryHint: .isDirectory) },
                removeFile: { url in
                    let name = url.lastPathComponent
                    self.attempted.append(name)
                    if let error = self.errors[name] { throw CocoaError(error) }
                }
            )
        }

        func storedIDs() throws -> Set<UUID> {
            let verification = ModelContext(context.container)
            return Set(try verification.fetch(FetchDescriptor<Book>()).map(\.id))
        }
    }

    func testSingleRemovalUsesDisplayTitleAndClearsOnlyRemovedIDAfterSave() throws {
        let target = Book(title: "活着 - z-library.sk", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let kept = Book(title: "乙", format: .txt, storedFileName: text)
        let fixture = try Fixture([target, kept])
        let id = target.id

        let report = try fixture.service.remove([id], in: fixture.context) { context in
            XCTAssertEqual(fixture.prepared, [pdf, cover])
            XCTAssertTrue(fixture.cleared.isEmpty)
            XCTAssertEqual(fixture.attempted, [])
            try context.save()
        }

        XCTAssertEqual(report, .init(notice: "已移除《活着》", failureCount: 0))
        XCTAssertEqual(fixture.cleared, [id])
        XCTAssertEqual(fixture.attempted.sorted(), [pdf, cover].sorted())
        XCTAssertEqual(try fixture.storedIDs(), [kept.id])
    }

    func testPlaybackStopsOnlyAfterSuccessfulRemovalOfCurrentBook() throws {
        let a = Book(title: "甲", format: .epub, storedFileName: "local.epub")
        let b = Book(title: "乙", format: .txt, storedFileName: text)
        let fixture = try Fixture([a, b])
        var keyReads = 0
        let reader = SpeechReader(loadKey: { keyReads += 1; return "sk-test" })
        defer { reader.stop() }
        let task = reader.startExtractingAfterConsent(.resumeProgress, source: SpeechSource(book: a), extract: { nil })
        var service = fixture.service
        service.onRemoved = reader.stopIfRemoved
        let id = a.id
        XCTAssertThrowsError(try service.remove([id], in: fixture.context) { _ in throw CocoaError(.fileWriteUnknown) })
        _ = try service.remove([b.id], in: fixture.context)
        XCTAssertFalse(task.isCancelled)
        _ = try service.remove([id], in: fixture.context)
        XCTAssertTrue(task.isCancelled)
        XCTAssertNil(reader.source)
        XCTAssertEqual(keyReads, 1, "确认时取凭据；移除及取消后不再读取")
    }

    func testBatchRemovesSharedCopiesOnceWhenLastReferencesAreGone() throws {
        let a = Book(title: "甲", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let b = Book(title: "乙", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let fixture = try Fixture([a, b])
        let ids: Set<UUID> = [a.id, b.id]

        let report = try fixture.service.remove(ids, in: fixture.context)

        XCTAssertEqual(report, .init(notice: "已移除 2 本书", failureCount: 0))
        XCTAssertEqual(Set(fixture.cleared), ids)
        XCTAssertEqual(fixture.attempted.sorted(), [pdf, cover].sorted())
        XCTAssertTrue(try fixture.storedIDs().isEmpty)
    }

    func testSurvivingReferencesProtectBothFieldsAndCaseAliases() throws {
        let a = Book(title: "甲", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let otherCover = "\(UUID()).jpg"
        let b = Book(title: "乙", format: .txt, storedFileName: text, coverFileName: otherCover)
        let fixture = try Fixture([a, b])
        let ids: Set<UUID> = [a.id, b.id]
        // 弹窗打开后才加入的引用也必须生效，且不能按文件后缀推断引用字段。
        let cross = Book(title: "丙", format: .txt, storedFileName: cover, coverFileName: pdf.uppercased())
        let same = Book(title: "丁", format: .txt, storedFileName: text.lowercased(), coverFileName: otherCover)
        fixture.context.insert(cross)
        fixture.context.insert(same)

        let report = try fixture.service.remove(ids, in: fixture.context)

        XCTAssertEqual(report?.failureCount, 0)
        XCTAssertEqual(try fixture.storedIDs(), [cross.id, same.id])
        XCTAssertEqual(fixture.attempted, [])
        XCTAssertTrue(fixture.pending.isEmpty)
        XCTAssertTrue(fixture.prepared.isEmpty)
    }

    func testSaveFailureRollsBackBatchWithoutProgressOrFileEffects() throws {
        let a = Book(title: "甲", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let b = Book(title: "乙", format: .txt, storedFileName: text)
        let fixture = try Fixture([a, b])
        let ids: Set<UUID> = [a.id, b.id]

        XCTAssertThrowsError(try fixture.service.remove(ids, in: fixture.context) { context in
            XCTAssertEqual(fixture.prepared, [pdf, cover, text])
            XCTAssertEqual(context.deletedModelsArray.count, 2)
            throw CocoaError(.fileWriteOutOfSpace)
        })

        XCTAssertFalse(fixture.context.hasChanges)
        XCTAssertEqual(try fixture.storedIDs(), ids)
        XCTAssertTrue(fixture.cleared.isEmpty)
        XCTAssertEqual(fixture.attempted, [])
        XCTAssertTrue(fixture.pending.isEmpty)
    }

    func testFailedFilesAreQueuedButMissingFilesAreNot() throws {
        let target = Book(title: "甲", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let fixture = try Fixture([target])
        let id = target.id
        fixture.errors = [pdf: .fileReadNoSuchFile, cover: .fileWriteNoPermission]

        let report = try fixture.service.remove([id], in: fixture.context)

        XCTAssertEqual(report, .init(notice: "已移除《甲》", failureCount: 1))
        XCTAssertEqual(fixture.cleared, [id])
        XCTAssertEqual(fixture.pending, [cover])
        XCTAssertEqual(Set(fixture.attempted), [pdf, cover])
        XCTAssertTrue(try fixture.storedIDs().isEmpty)
    }

    func testDirectoryAccessFailureQueuesOnlyUnreferencedCopies() throws {
        let target = Book(title: "甲", format: .pdf, storedFileName: pdf, coverFileName: cover)
        let kept = Book(title: "乙", format: .txt, storedFileName: text, coverFileName: cover)
        let fixture = try Fixture([target, kept])
        var service = fixture.service
        service.directory = { throw CocoaError(.fileReadNoPermission) }
        let id = target.id

        let report = try service.remove([id], in: fixture.context)

        XCTAssertEqual(report?.failureCount, 1)
        XCTAssertEqual(fixture.cleared, [id])
        XCTAssertEqual(fixture.pending, [pdf])
        XCTAssertEqual(fixture.attempted, [])
        XCTAssertEqual(try fixture.storedIDs(), [kept.id])
    }

    func testUnsafePathsNeverReachFileOperationsOrRetryQueue() throws {
        let targets = ["", ".", "..", "../\(text)", "/\(text)", "dir\\\(pdf)", "x\0.txt", "原件.pdf"].map {
            Book(title: "甲", format: .txt, storedFileName: $0, coverFileName: "sub/\(cover)")
        }
        let fixture = try Fixture(targets)
        let report = try fixture.service.remove(Set(targets.map(\.id)), in: fixture.context)

        XCTAssertEqual(report?.failureCount, 0)
        XCTAssertEqual(fixture.attempted, [])
        XCTAssertTrue(fixture.pending.isEmpty)
        XCTAssertTrue(fixture.prepared.isEmpty)
    }

    func testStaleConfirmationCannotReportSuccessOrClearUnrelatedProgress() throws {
        let kept = Book(title: "甲", format: .txt, storedFileName: text)
        let fixture = try Fixture([kept])
        let report = try fixture.service.remove([UUID()], in: fixture.context) { _ in XCTFail("不应保存") }

        XCTAssertNil(report)
        XCTAssertTrue(fixture.cleared.isEmpty)
        XCTAssertEqual(fixture.attempted, [])
        XCTAssertEqual(try fixture.storedIDs(), [kept.id])
    }
}
