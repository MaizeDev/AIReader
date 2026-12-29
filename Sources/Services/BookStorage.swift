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
        var directory = base.appending(path: "Books", directoryHint: .isDirectory)
        if createIfNeeded {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            // 尽力排除 iCloud 备份；设置失败不阻断书籍导入。
            try? directory.setResourceValues(values)
        }
        return directory
    }

    static func fileURL(named fileName: String) throws -> URL {
        try directory().appending(path: fileName)
    }
}
