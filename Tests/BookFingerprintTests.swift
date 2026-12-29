import XCTest

@testable import AIReader

final class BookFingerprintTests: XCTestCase {
    private func makeTemporaryFile(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "fingerprint-\(UUID().uuidString).txt")
        try Data(contents.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testSameContentProducesSameFingerprint() throws {
        let first = try makeTemporaryFile("同一本书的内容")
        let second = try makeTemporaryFile("同一本书的内容")

        XCTAssertEqual(try BookFingerprint.make(for: first), try BookFingerprint.make(for: second))
    }

    func testDifferentContentProducesDifferentFingerprint() throws {
        let first = try makeTemporaryFile("第一本书")
        let second = try makeTemporaryFile("第二本书")

        XCTAssertNotEqual(try BookFingerprint.make(for: first), try BookFingerprint.make(for: second))
    }

    func testFingerprintIsStableHexString() throws {
        let url = try makeTemporaryFile("稳定")
        let fingerprint = try BookFingerprint.make(for: url)

        XCTAssertEqual(fingerprint.count, 64)
        XCTAssertTrue(fingerprint.allSatisfy { $0.isHexDigit })
    }

    func testCopyAndFingerprintCopiesFileAndMatchesMake() throws {
        let source = try makeTemporaryFile("复制并指纹")
        let destination = FileManager.default.temporaryDirectory
            .appending(path: "fingerprint-copy-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: destination) }

        let copied = try BookFingerprint.copyAndFingerprint(from: source, to: destination)

        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(try Data(contentsOf: destination), try Data(contentsOf: source))
        XCTAssertEqual(copied, try BookFingerprint.make(for: source))
    }

    func testEmptyFileHashIsSHA256OfEmptyString() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "fingerprint-empty-\(UUID().uuidString).txt")
        try Data().write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }

        XCTAssertEqual(
            try BookFingerprint.make(for: url),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    func testMissingSourceThrows() {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "fingerprint-missing-\(UUID().uuidString).txt")

        XCTAssertThrowsError(try BookFingerprint.make(for: missing))

        let destination = FileManager.default.temporaryDirectory
            .appending(path: "fingerprint-missing-dest-\(UUID().uuidString).txt")
        XCTAssertThrowsError(try BookFingerprint.copyAndFingerprint(from: missing, to: destination))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testLargeFileIsReadInChunks() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "fingerprint-large-\(UUID().uuidString).txt")
        let chunk = String(repeating: "a", count: 1 << 20)
        try Data((chunk + chunk + "tail").utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }

        let fingerprint = try BookFingerprint.make(for: url)

        XCTAssertEqual(fingerprint.count, 64)
    }
}
