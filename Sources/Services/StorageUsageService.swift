import Foundation

/// 一处目录的占用情况。
struct StorageFootprint: Equatable, Sendable {
    var bytes: Int64 = 0
    var fileCount: Int = 0

    var isEmpty: Bool { fileCount == 0 }

    /// 供界面展示的大小，例如「1.2 MB」。
    ///
    /// 零字节单独处理：`ByteCountFormatter` 在英文环境下会输出 "Zero KB"，
    /// 和旁边「14 KB」这样的数字混排显得突兀。
    var formattedSize: String {
        guard bytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// 应用占用的快照。
struct StorageUsage: Equatable, Sendable {
    /// 书籍与封面原始文件。只展示、不提供清空入口，删书请走书架。
    var books = StorageFootprint()
    /// 解析结果缓存。删掉只会让下次打开变慢。
    var parsedCache = StorageFootprint()
    /// 句子朗读音频缓存。
    var audioCache = StorageFootprint()

    /// 可以由用户清理的部分。
    var reclaimableBytes: Int64 {
        parsedCache.bytes + audioCache.bytes
    }
}

/// 存储占用的统计与清理。
///
/// 目录可注入，便于在临时目录上验证统计与清理逻辑；默认指向应用真实位置。
struct StorageUsageService: Sendable {
    private let booksDirectory: URL?
    private let parsedCacheDirectory: URL?
    private let audioCacheRoot: URL?

    init(
        booksDirectory: URL? = nil,
        parsedCacheDirectory: URL? = nil,
        audioCacheRoot: URL? = nil
    ) {
        self.booksDirectory = booksDirectory
        self.parsedCacheDirectory = parsedCacheDirectory
        self.audioCacheRoot = audioCacheRoot
    }

    func snapshot() -> StorageUsage {
        StorageUsage(
            books: Self.footprint(of: resolvedBooksDirectory()),
            parsedCache: Self.footprint(of: resolvedParsedCacheDirectory()),
            audioCache: Self.footprint(of: resolvedAudioCacheRoot())
        )
    }

    /// 清理解析缓存。下次打开书会重新解析，不影响书籍文件与阅读进度。
    func clearParsedCache() {
        Self.removeContents(of: resolvedParsedCacheDirectory())
    }

    /// 清理句子音频缓存。需要时会重新合成。
    func clearAudioCache() {
        Self.removeContents(of: resolvedAudioCacheRoot())
    }

    // MARK: - 目录

    private func resolvedBooksDirectory() -> URL {
        if let booksDirectory { return booksDirectory }
        return (try? BookStorage.directory()) ?? URL(fileURLWithPath: "/dev/null")
    }

    private func resolvedParsedCacheDirectory() -> URL {
        if let parsedCacheDirectory { return parsedCacheDirectory }
        return PublicationDocumentCacheService().directoryURL
    }

    private func resolvedAudioCacheRoot() -> URL {
        if let audioCacheRoot { return audioCacheRoot }
        return AudioCache.defaultRootDirectory
    }

    // MARK: - 统计

    /// 递归统计目录里的普通文件。目录不存在时返回全零，不抛错。
    static func footprint(of directory: URL) -> StorageFootprint {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return StorageFootprint() }

        var footprint = StorageFootprint()
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            footprint.fileCount += 1
            footprint.bytes += Int64(values?.fileSize ?? 0)
        }
        return footprint
    }

    /// 只删目录里的内容，保留目录本身，避免其他组件已经缓存的路径失效。
    static func removeContents(of directory: URL) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names {
            try? fileManager.removeItem(at: directory.appending(path: name))
        }
    }
}
