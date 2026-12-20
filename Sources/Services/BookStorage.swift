import Foundation

/// 书籍原文件与封面文件的本地存储位置。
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
}
