import CryptoKit
import Foundation

/// 书籍内容指纹。
///
/// 用于导入去重：同一份文件重复导入时不再生成第二条书架记录。
/// 指纹取自文件内容的 SHA-256，与文件名和导入时间无关。
enum BookFingerprint {
    /// 计算文件的 SHA-256。大文件分块读取，避免一次性读入内存。
    static func make(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while case let chunk = try handle.read(upToCount: 1 << 20), let data = chunk, !data.isEmpty {
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 一遍读取同时完成「复制到 destination」和「计算 SHA-256」，返回指纹。
    ///
    /// 通过 `NSFileCoordinator` 读取源文件：iCloud 上还没下载到本机的文件，
    /// 会在这里等它下载完再读，而不是读到一半失败。
    static func copyAndFingerprint(from source: URL, to destination: URL) throws -> String {
        var coordinationError: NSError?
        var outcome: Result<String, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readableURL in
            outcome = Result { try copyAndHash(from: readableURL, to: destination) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw CocoaError(.fileReadUnknown) }
        return try outcome.get()
    }

    private static func copyAndHash(from source: URL, to destination: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }

        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        var hasher = SHA256()
        while case let chunk = try input.read(upToCount: 1 << 20), let data = chunk, !data.isEmpty {
            hasher.update(data: data)
            try output.write(contentsOf: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
