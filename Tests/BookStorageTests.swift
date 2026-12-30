import XCTest

@testable import AIReader

final class BookStorageTests: XCTestCase {
    func testBooksDirectoryExcludesBackup() throws {
        let directory = try BookStorage.directory(createIfNeeded: true)
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true, "书籍目录应排除 iCloud 备份")

        // 不带创建标志的后续解析也不应丢失该属性。
        let again = try BookStorage.directory()
        let againValues = try again.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(againValues.isExcludedFromBackup, true)
    }
}
