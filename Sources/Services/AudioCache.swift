import CryptoKit
import Foundation

/// 句子朗读音频的本地缓存。
///
/// 设计要点：
/// - 放在 Caches 目录，不进 iCloud 备份，系统清理时整目录消失也不会影响阅读。
/// - 键由 `AudioCacheKey` 决定，引擎/声音/语言/语速任一变化都不会误用旧音频。
/// - 读命中时更新访问时间；写入时按访问时间做 LRU 淘汰，保证总量不无限膨胀。
struct AudioCache: Sendable {
    /// 缓存目录默认容量上限。单句中文音频约 100–300 KB，300 MB 能覆盖长书的数千句。
    static let defaultTotalBytes: Int64 = 300 * 1024 * 1024
    /// 元数据里额外保存文本哈希，命中文件后仍可校验文件没有被截断替换。
    private static let metadataSuffix = ".json"

    private let rootDirectory: URL
    private let totalBytes: Int64
    private let removeAudioFile: @Sendable (URL) throws -> Void

    /// 每次访问都取当前实例：`FileManager.default` 不是 `Sendable`，不能存成属性。
    private var fileManager: FileManager { .default }

    /// 默认缓存目录，供存储管理统计与清理复用。
    static var defaultRootDirectory: URL {
        let base = (try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory
        return base.appending(path: "SentenceAudio", directoryHint: .isDirectory)
    }

    init(
        rootDirectory: URL? = nil,
        totalBytes: Int64 = defaultTotalBytes,
        removeAudioFile: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
    ) {
        self.rootDirectory = rootDirectory ?? Self.defaultRootDirectory
        self.totalBytes = max(totalBytes, 0)
        self.removeAudioFile = removeAudioFile
    }

    /// 缓存文件路径。只拼接 `AudioCacheKey` 生成的十六进制文件名。
    func audioURL(for key: AudioCacheKey) -> URL {
        rootDirectory.appending(path: key.fileName)
    }

    /// 命中则返回文件 URL，并刷新访问时间；未命中返回 nil。
    func existingAudioURL(for key: AudioCacheKey, refreshAccessTime: Bool = true) -> URL? {
        let url = audioURL(for: key)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        // 元数据丢失或损坏时仍按文件存在判定命中；仅真实播放命中时刷新 LRU 时间。
        if refreshAccessTime { touch(fileName: key.fileName) }
        return url
    }

    /// 写入一段音频。写入后用 LRU 淘汰把总量压回上限。
    func store(audioAt sourceURL: URL, for key: AudioCacheKey, durationSeconds: Double) throws {
        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let destination = audioURL(for: key)
        if fileManager.fileExists(atPath: destination.path) {
            try? fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: sourceURL, to: destination)
        // 没有预算时不要留下孤儿文件：直接删掉并放弃这次写入。
        guard totalBytes > 0 else {
            try? fileManager.removeItem(at: destination)
            return
        }
        let now = Date.now
        let entry = AudioCacheEntry(
            fileName: key.fileName,
            textHash: AudioCacheKey.hash(of: key.text),
            durationSeconds: max(durationSeconds, 0),
            createdAt: now,
            lastAccessedAt: now
        )
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: metadataURL(for: key.fileName), options: .atomic)
        }
        try evictIfNeeded()
    }

    /// 单条缓存的大小；没有文件时为 0。
    func size(of key: AudioCacheKey) -> Int64 {
        fileSize(at: audioURL(for: key))
    }

    /// 当前缓存占用的总字节数。
    func totalSize() -> Int64 {
        allAudioFiles().reduce(Int64(0)) { $0 + fileSize(at: $1) }
    }

    /// 已缓存条数，供设置页与测试使用。
    func cachedCount() -> Int {
        allAudioFiles().count
    }

    func remove(for key: AudioCacheKey) {
        try? fileManager.removeItem(at: audioURL(for: key))
        try? fileManager.removeItem(at: metadataURL(for: key.fileName))
    }

    func removeAll() {
        try? fileManager.removeItem(at: rootDirectory)
    }

    // MARK: - 内部

    private func metadataURL(for fileName: String) -> URL {
        rootDirectory.appending(path: fileName + Self.metadataSuffix)
    }

    private func touch(fileName: String) {
        let url = metadataURL(for: fileName)
        guard var entry = (try? Data(contentsOf: url)).flatMap({
            try? JSONDecoder().decode(AudioCacheEntry.self, from: $0)
        }) else { return }
        entry.lastAccessedAt = .now
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 缓存目录里的音频文件（只认 `.caf`），按最近访问时间升序，最久未用的排最前。
    func allAudioFilesByAccessTime() -> [URL] {
        let files = allAudioFiles()
        let accessed = Dictionary(uniqueKeysWithValues: files.map { url in
            let entry = (try? Data(contentsOf: metadataURL(for: url.lastPathComponent))).flatMap {
                try? JSONDecoder().decode(AudioCacheEntry.self, from: $0)
            }
            return (url, entry?.lastAccessedAt ?? Date.distantPast)
        })
        return files.sorted { lhs, rhs in
            (accessed[lhs] ?? .distantPast) < (accessed[rhs] ?? .distantPast)
        }
    }

    private func allAudioFiles() -> [URL] {
        // 用路径级枚举而不是 URL 枚举：模拟器与测试宿主里 URL 枚举会命中缓存，
        // 刚写入的文件可能读不到，导致占用统计与淘汰判断失真。
        guard let names = try? fileManager.contentsOfDirectory(atPath: rootDirectory.path) else { return [] }
        return names.compactMap { name -> URL? in
            guard (name as NSString).pathExtension.lowercased() == "caf" else { return nil }
            let url = rootDirectory.appending(path: name)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else { return nil }
            return url
        }
    }

    private func fileSize(at url: URL) -> Int64 {
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        // 目录在 iOS 上也带 .size，必须显式排除，否则缓存目录会被算成非零占用。
        guard (attributes?[.type] as? FileAttributeType) == .typeRegular else { return 0 }
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// LRU 淘汰：反复挑出最久未用的一份，直到总量回到上限以内。
    ///
    /// 每轮都重新枚举目录，而不是"先算一个总量再减"：删除之后目录内容会变，
    /// 只按算术结果判断会漏删，尤其是在刚写完文件的同一轮里。
    private func evictIfNeeded() throws {
        guard totalBytes > 0 else { return }
        let budget = totalBytes
        while budget > 0 {
            let currentSize = totalSize()
            guard currentSize > budget else { return }
            guard let victim = allAudioFilesByAccessTime().first else { return }
            // 音频文件删不掉时必须终止并把错误交给写入方，不能在下一轮重复选择同一个文件。
            try removeAudioFile(victim)
            try? fileManager.removeItem(at: metadataURL(for: victim.lastPathComponent))
        }
    }
}

extension AudioCacheKey {
    /// 文本哈希，写进元数据用于校验文件内容与键一致。
    static func hash(of text: String) -> String {
        SHA256.hash(data: Data(text.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
