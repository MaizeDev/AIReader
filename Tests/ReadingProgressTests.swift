import XCTest

@testable import AIReader

@MainActor
final class ReadingProgressTests: XCTestCase {
    func testSaveLoadAndClearPerBook() {
        let first = UUID()
        let second = UUID()
        defer {
            ReadingProgress.clear(for: first)
            ReadingProgress.clear(for: second)
        }

        XCTAssertNil(ReadingProgress.load(for: first))
        ReadingProgress.save(ReadingProgress.Record(page: 12), for: first)
        ReadingProgress.save(ReadingProgress.Record(offset: 4096), for: second)

        XCTAssertEqual(ReadingProgress.load(for: first)?.page, 12)
        XCTAssertEqual(ReadingProgress.load(for: second)?.offset, 4096)
        XCTAssertNil(ReadingProgress.load(for: first)?.offset)

        ReadingProgress.clear(for: first)
        XCTAssertNil(ReadingProgress.load(for: first))
        XCTAssertEqual(ReadingProgress.load(for: second)?.offset, 4096, "清理一本书不应影响其他书")
    }

    func testProgressFieldRoundTrips() {
        let book = UUID()
        defer { ReadingProgress.clear(for: book) }
        ReadingProgress.save(ReadingProgress.Record(progression: 0.375), for: book)
        XCTAssertEqual(ReadingProgress.load(for: book)?.progression ?? -1, 0.375, accuracy: 0.0001)
        XCTAssertNil(ReadingProgress.load(for: book)?.page)
    }
}
