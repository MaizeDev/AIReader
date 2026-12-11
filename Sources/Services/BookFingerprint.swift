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
}
