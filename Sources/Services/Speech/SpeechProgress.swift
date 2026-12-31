import Foundation

/// 按书籍持久化朗读进度，方便下次打开同一本书时续读。
@MainActor
enum SpeechProgress {
    struct Record: Codable, Equatable {
        var segment: Int
        var location: Int
        var pageIndex: Int? = nil
    }

    private static func key(for bookId: UUID) -> String {
        "speech.progress.\(bookId.uuidString)"
    }

    /// 上一次写入 UserDefaults 的书籍与进度，用于防抖：相同书籍、相同段落与位置不重复写盘。
    private static var lastSavedKey: String?
    private static var lastSavedRecord: Record?

    /// 加载指定书籍的朗读进度；未读过则返回 nil。
    static func load(for bookId: UUID) -> Record? {
        guard let data = UserDefaults.standard.data(forKey: key(for: bookId)) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    /// 保存当前朗读进度。相同书籍、相同段落与位置不重复写入 UserDefaults。
    static func save(for bookId: UUID, segment: Int, location: Int, pageIndex: Int? = nil) {
        let storageKey = key(for: bookId)
        let record = Record(segment: segment, location: location, pageIndex: pageIndex)
        if lastSavedKey == storageKey, lastSavedRecord == record {
            return
        }
        lastSavedKey = storageKey
        lastSavedRecord = record
        UserDefaults.standard.set(try? JSONEncoder().encode(record), forKey: storageKey)
    }

    /// 清除指定书籍的朗读进度。
    static func clear(for bookId: UUID) {
        lastSavedKey = nil
        lastSavedRecord = nil
        UserDefaults.standard.removeObject(forKey: key(for: bookId))
    }
}
