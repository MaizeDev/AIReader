import XCTest

@testable import AIReader

final class StorageUsageTests: XCTestCase {
    private func makeTemporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "StorageUsageTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    @discardableResult
    private func writeFile(in directory: URL, named name: String, bytes: Int) throws -> URL {
        let url = directory.appending(path: name)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    // MARK: - 统计

    func testFootprintCountsFilesRecursively() throws {
        let root = makeTemporaryDirectory()
        let nested = root.appending(path: "nested", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

        try writeFile(in: root, named: "a.plist", bytes: 100)
        try writeFile(in: nested, named: "b.caf", bytes: 250)

        let footprint = StorageUsageService.footprint(of: root)

        XCTAssertEqual(footprint.bytes, 350)
        XCTAssertEqual(footprint.fileCount, 2)
    }

    func testFootprintOfMissingDirectoryIsEmpty() {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "missing-\(UUID().uuidString)")

        XCTAssertEqual(StorageUsageService.footprint(of: missing), StorageFootprint())
        XCTAssertTrue(StorageUsageService.footprint(of: missing).isEmpty)
    }

    func testSnapshotSplitsDirectoriesIndependently() throws {
        let books = makeTemporaryDirectory()
        let parsed = makeTemporaryDirectory()
        let audio = makeTemporaryDirectory()
        try writeFile(in: books, named: "book.epub", bytes: 1000)
        try writeFile(in: parsed, named: "book.plist", bytes: 400)
        try writeFile(in: audio, named: "sentence.caf", bytes: 60)

        let usage = StorageUsageService(
            booksDirectory: books,
            parsedCacheDirectory: parsed,
            audioCacheRoot: audio
        ).snapshot()

        XCTAssertEqual(usage.books.bytes, 1000)
        XCTAssertEqual(usage.parsedCache.bytes, 400)
        XCTAssertEqual(usage.audioCache.bytes, 60)
        XCTAssertEqual(usage.reclaimableBytes, 460)
    }

    // MARK: - 清理

    func testClearingParsedCacheKeepsOtherDirectories() throws {
        let books = makeTemporaryDirectory()
        let parsed = makeTemporaryDirectory()
        let audio = makeTemporaryDirectory()
        try writeFile(in: books, named: "book.epub", bytes: 1000)
        try writeFile(in: parsed, named: "book.plist", bytes: 400)
        try writeFile(in: audio, named: "sentence.caf", bytes: 60)

        let service = StorageUsageService(
            booksDirectory: books,
            parsedCacheDirectory: parsed,
            audioCacheRoot: audio
        )
        service.clearParsedCache()

        let usage = service.snapshot()
        XCTAssertEqual(usage.parsedCache, StorageFootprint())
        XCTAssertEqual(usage.books.bytes, 1000)
        XCTAssertEqual(usage.audioCache.bytes, 60)
    }

    func testClearingAudioCacheKeepsOtherDirectories() throws {
        let books = makeTemporaryDirectory()
        let parsed = makeTemporaryDirectory()
        let audio = makeTemporaryDirectory()
        try writeFile(in: books, named: "book.epub", bytes: 1000)
        try writeFile(in: parsed, named: "book.plist", bytes: 400)
        try writeFile(in: audio, named: "sentence.caf", bytes: 60)

        let service = StorageUsageService(
            booksDirectory: books,
            parsedCacheDirectory: parsed,
            audioCacheRoot: audio
        )
        service.clearAudioCache()

        let usage = service.snapshot()
        XCTAssertEqual(usage.audioCache, StorageFootprint())
        XCTAssertEqual(usage.parsedCache.bytes, 400)
        XCTAssertEqual(usage.books.bytes, 1000)
    }

    func testClearingKeepsDirectoryItself() throws {
        let parsed = makeTemporaryDirectory()
        try writeFile(in: parsed, named: "book.plist", bytes: 10)

        StorageUsageService(parsedCacheDirectory: parsed).clearParsedCache()

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: parsed.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    func testClearingMissingDirectoryDoesNotThrow() {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "missing-\(UUID().uuidString)")

        StorageUsageService(parsedCacheDirectory: missing).clearParsedCache()
        StorageUsageService(audioCacheRoot: missing).clearAudioCache()
    }

    // MARK: - 展示

    func testFormattedSizeIsHumanReadable() {
        XCTAssertEqual(StorageFootprint(bytes: 0, fileCount: 0).formattedSize, "0 KB")
        XCTAssertFalse(StorageFootprint(bytes: 5_000_000, fileCount: 1).formattedSize.isEmpty)
    }

    func testReclaimableBytesIsZeroWithoutCaches() {
        XCTAssertEqual(StorageUsage().reclaimableBytes, 0)
    }
}
