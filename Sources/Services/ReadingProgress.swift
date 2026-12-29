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

    static func load(for bookId: UUID) -> Record? {
        guard let data = UserDefaults.standard.data(forKey: key(for: bookId)) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    static func save(_ record: Record, for bookId: UUID) {
        if let data = try? JSONEncoder().encode(record) {
            UserDefaults.standard.set(data, forKey: key(for: bookId))
        }
    }

    static func clear(for bookId: UUID) {
        UserDefaults.standard.removeObject(forKey: key(for: bookId))
    }
}
