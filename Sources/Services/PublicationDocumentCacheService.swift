import Foundation

/// 解析结果缓存。
///
/// - 存在 Caches 目录，不进 iCloud 备份。
/// - 缓存版本与切句规则版本绑定，改了切句逻辑旧缓存自动失效。
struct PublicationDocumentCacheService: Sendable {
    private static let formatVersion = 2
    private static let cacheVersion = formatVersion &* 1_000 &+ Sentence.segmentationVersion

    func load(bookID: UUID, sourceURL: URL) throws -> PublicationDocument? {
        let cacheURL = try cacheFileURL(bookID: bookID)
        guard FileManager.default.fileExists(atPath: cacheURL.path) else { return nil }

        let data = try Data(contentsOf: cacheURL, options: [.mappedIfSafe])
        let entry = try PropertyListDecoder().decode(CacheEntry.self, from: data)
        guard entry.cacheVersion == Self.cacheVersion,
              entry.bookID == bookID,
              entry.sourceFingerprint == (try fingerprint(for: sourceURL)),
              entry.document.bookID == bookID else { return nil }
        return entry.document
    }

    func store(_ document: PublicationDocument, sourceURL: URL) throws {
        let cacheURL = try cacheFileURL(bookID: document.bookID)
        try FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let entry = CacheEntry(
            cacheVersion: Self.cacheVersion,
            bookID: document.bookID,
            sourceFingerprint: try fingerprint(for: sourceURL),
            document: document
        )
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(entry).write(to: cacheURL, options: .atomic)
    }

    func remove(bookID: UUID) {
        guard let cacheURL = try? cacheFileURL(bookID: bookID) else { return }
        try? FileManager.default.removeItem(at: cacheURL)
    }

    /// 缓存目录。供存储管理统计与清理使用，避免每次打开书都重新解析。
    var directoryURL: URL {
        let base = (try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory
        return base.appending(path: "ParsedDocuments", directoryHint: .isDirectory)
    }

    private func cacheFileURL(bookID: UUID) throws -> URL {
        directoryURL.appending(path: "\(bookID.uuidString).plist")
    }

    private func fingerprint(for sourceURL: URL) throws -> SourceFingerprint {
        let attributes = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
        guard let fileSize = attributes[.size] as? NSNumber else {
            throw CocoaError(.fileReadUnknown)
        }
        let modificationTime = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return SourceFingerprint(fileSize: fileSize.int64Value, modificationTime: modificationTime)
    }
}

private struct CacheEntry: Codable {
    let cacheVersion: Int
    let bookID: UUID
    let sourceFingerprint: SourceFingerprint
    let document: PublicationDocument
}

private struct SourceFingerprint: Codable, Equatable {
    let fileSize: Int64
    let modificationTime: TimeInterval
}
