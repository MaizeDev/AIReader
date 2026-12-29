import Foundation
import XCTest

@testable import AIReader

/// 验证朗读进度按 bookId 隔离与清理语义：删除书籍清理后，重新导入使用新 bookId 不复用旧断点。
final class SpeechProgressCleanupTests: XCTestCase {
    @MainActor
    func testClearOnlyRemovesTargetBookProgress() {
        let keptId = UUID()
        let removedId = UUID()
        defer {
            SpeechProgress.clear(for: keptId)
            SpeechProgress.clear(for: removedId)
        }
        SpeechProgress.save(for: keptId, segment: 2, location: 40)
        SpeechProgress.save(for: removedId, segment: 5, location: 200)

        SpeechProgress.clear(for: removedId)

        XCTAssertNil(SpeechProgress.load(for: removedId), "被删书籍的断点应被清理")
        XCTAssertEqual(SpeechProgress.load(for: keptId), .init(segment: 2, location: 40), "其他书籍的断点不受影响")
    }

    @MainActor
    func testReimportedBookWithNewIDDoesNotReuseOldProgress() {
        let oldId = UUID()
        let newId = UUID()
        defer { SpeechProgress.clear(for: newId) }
        SpeechProgress.save(for: oldId, segment: 9, location: 900)

        // 模拟删除旧书：清理旧 bookId 的断点；重新导入生成新的 bookId。
        SpeechProgress.clear(for: oldId)
        XCTAssertNil(SpeechProgress.load(for: oldId))
        XCTAssertNil(SpeechProgress.load(for: newId), "重新导入的新 bookId 不应复用旧断点")

        SpeechProgress.save(for: newId, segment: 1, location: 12)
        XCTAssertEqual(SpeechProgress.load(for: newId), .init(segment: 1, location: 12))
        XCTAssertNil(SpeechProgress.load(for: oldId), "新书进度不应写回已删除的旧 bookId")
    }
}
