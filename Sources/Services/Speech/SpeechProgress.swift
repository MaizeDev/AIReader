import Foundation

/// 按书籍持久化朗读进度，方便下次打开同一本书时续读。
enum SpeechProgress {
    struct Record: Codable, Equatable {
        var segment: Int
        var location: Int
    }

    private static func key(for bookId: UUID) -> String {
        "speech.progress.\(bookId.uuidString)"
    }

    /// 加载指定书籍的朗读进度；未读过则返回 nil。
    static func load(for bookId: UUID) -> Record? {
        guard let data = UserDefaults.standard.data(forKey: key(for: bookId)) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    /// 保存当前朗读进度。
    static func save(for bookId: UUID, segment: Int, location: Int) {
        let record = Record(segment: segment, location: location)
        UserDefaults.standard.set(try? JSONEncoder().encode(record), forKey: key(for: bookId))
    }

    /// 清除指定书籍的朗读进度。
    static func clear(for bookId: UUID) {
        UserDefaults.standard.removeObject(forKey: key(for: bookId))
    }
}
