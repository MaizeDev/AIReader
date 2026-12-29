import XCTest

@testable import AIReader

final class BookStorageUsageTests: XCTestCase {
    func testSnapshotCountsOnlyRegularFilesExcludesHiddenFilesAndDirectories() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: "BookStorageUsageTests-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let visibleFile = dir.appending(path: "book.epub")
        let hiddenFile = dir.appending(path: ".hidden.epub")
        let subDirectory = dir.appending(path: "Subdirectory")

        try Data("visible content".utf8).write(to: visibleFile)
        try Data("hidden content".utf8).write(to: hiddenFile)
        try fm.createDirectory(at: subDirectory, withIntermediateDirectories: true)

        let usage = try XCTUnwrap(BookStorageUsageService.snapshot(directory: dir))
        XCTAssertEqual(usage.fileCount, 1)
        XCTAssertEqual(usage.bytes, Int64("visible content".utf8.count))
        XCTAssertFalse(usage.formattedSize.isEmpty)
    }

    func testSnapshotReturnsNilForNonexistentDirectory() {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "BookStorageUsageTests-nonexistent-\(UUID().uuidString)")
        XCTAssertNil(BookStorageUsageService.snapshot(directory: missing))
    }
}
