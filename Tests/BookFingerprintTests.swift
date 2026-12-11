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
