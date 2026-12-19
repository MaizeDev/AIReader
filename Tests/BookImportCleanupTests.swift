import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookImportCleanupTests: XCTestCase {
    func testDiscardFailureIsTrackedAndRetried() async throws {
        try await checkFailedCleanup(format: .txt)
    }

    func testParseFailureWithUndeletableCopyIsTrackedAndRetried() async throws {
        try await checkFailedCleanup(format: .pdf)
    }

    private func checkFailedCleanup(format: BookFormat) async throws {
        let fm = FileManager.default
        let data = Data("不是 PDF".utf8)
        let source = fm.temporaryDirectory.appending(path: "\(UUID()).\(format.rawValue)")
        try data.write(to: source)
        defer { try? fm.removeItem(at: source) }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = BookImportService(defaults: defaults)
        let staged = try await service.stage(from: source)
        let copy = staged.destinationURL
        defer {
            try? fm.setAttributes([.immutable: false], ofItemAtPath: copy.path)
            try? fm.removeItem(at: copy)
        }
        try fm.setAttributes([.immutable: true], ofItemAtPath: copy.path)
        if format == .pdf {
            do {
                _ = try await service.finish(staged)
                XCTFail("损坏 PDF 不应成功")
            } catch BookImportError.unableToReadPDF {}
        } else {
            service.discard(staged)
        }
        XCTAssertTrue(fm.fileExists(atPath: copy.path))
        let container = try ModelContainer(for: Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let committer = BookImportCommitter(defaults: defaults)
        let result: BookBatchImporter.Outcome = format == .pdf
            ? .failed(fileName: "损坏.pdf", reason: "损坏") : .duplicate(title: "重复")
        XCTAssertEqual(committer.commit([result], in: context).pendingCleanupCount, 1)
        try fm.setAttributes([.immutable: false], ofItemAtPath: copy.path)
        XCTAssertEqual(committer.commit([result], in: context).pendingCleanupCount, 0)
        XCTAssertFalse(fm.fileExists(atPath: copy.path))
        XCTAssertEqual(try Data(contentsOf: source), data)
    }
}
