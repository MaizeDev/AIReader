import Foundation

/// 书籍原文件与封面文件的本地存储位置。
enum BookStorage {
    /// 进程内缓存备份排除属性已成功写入，避免每次解析目录都写文件属性。
    nonisolated(unsafe) private static var backupExclusionApplied = false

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
        }
        // 无论是否本次创建都确保排除 iCloud 备份：目录可能由系统恢复或其他路径重建。
        // 已成功设置过则跳过（封面加载等路径会频繁解析目录，避免每次写文件属性）。
        if !backupExclusionApplied {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            if (try? directory.setResourceValues(values)) != nil {
                backupExclusionApplied = true
            }
        }
        return directory
    }

    static func fileURL(named fileName: String) throws -> URL {
        try directory().appending(path: fileName)
    }
}
