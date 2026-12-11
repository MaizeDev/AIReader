import Foundation

/// 书籍与封面文件的落盘位置。
///
/// 统一放在 Application Support/Books，保证与 SwiftData 记录分离，
/// 删除书籍时只需要清理这一层。
enum BookStorage {
    static func directory(createIfNeeded: Bool = false) throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: createIfNeeded
        )
        let directory = base.appending(path: "Books", directoryHint: .isDirectory)
        if createIfNeeded {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    static func fileURL(named fileName: String) throws -> URL {
        try directory().appending(path: fileName)
    }

    static func deleteFile(named fileName: String) {
        guard let url = try? fileURL(named: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
