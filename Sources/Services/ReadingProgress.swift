import Foundation

/// 按书籍保存阅读位置，重新打开时回到上次停留处。
/// 与朗读断点（SpeechProgress）相互独立：阅读位置是视觉浏览进度，朗读断点是音频续播位置。
@MainActor
enum ReadingProgress {
    struct Record: Codable, Equatable {
        /// PDF：以 0 为基的页码。
        var page: Int?
        /// TXT：当前页起始的 UTF-16 偏移。
        var offset: Int?
        /// EPUB：全书阅读进度 0...1。
        var progression: Double?
    }

    private static func key(for bookId: UUID) -> String {
        "reading.progress.\(bookId.uuidString)"
    }

    /// 上次写入的记录，用于去重：连续翻页时相同记录不重复写盘。
    private static var lastSaved: [UUID: Record] = [:]

    static func load(for bookId: UUID) -> Record? {
        guard let data = UserDefaults.standard.data(forKey: key(for: bookId)),
              let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
        // 读到的记录同步进去重缓存：应用重启后再次保存同一位置不会重复写盘。
        lastSaved[bookId] = record
        return record
    }

    static func save(_ record: Record, for bookId: UUID) {
        if lastSaved[bookId] == record { return }
        lastSaved[bookId] = record
        if let data = try? JSONEncoder().encode(record) {
            UserDefaults.standard.set(data, forKey: key(for: bookId))
        }
    }

    static func clear(for bookId: UUID) {
        lastSaved.removeValue(forKey: bookId)
        UserDefaults.standard.removeObject(forKey: key(for: bookId))
    }
}
