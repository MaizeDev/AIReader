import CryptoKit
import Foundation

/// 句子音频缓存键（ADR-007）。
///
/// 一段音频只有在「文本、引擎版本、声音、语言、语速」全部一致时才能复用，
/// 所以这些字段一起参与哈希。任何一项变化都会得到新键，旧文件按 LRU 自然淘汰。
struct AudioCacheKey: Hashable, Sendable {
    /// 参与哈希的原文。必须与真正合成时送进引擎的文本一致。
    let text: String
    /// 引擎标识，例如 `apple.system`。
    let providerID: String
    /// 引擎版本。同一引擎升级后合成结果可能变化，必须换键。
    let providerVersion: String
    /// 实际使用的声音；系统默认声音时为 nil。
    let voiceIdentifier: String?
    /// 语言代码，影响引擎选声与发音。
    let languageCode: String
    /// 已收敛到档位的语速，避免 0.5000001 与 0.5 生成两份缓存。
    let rate: Float

    init(
        text: String,
        providerID: String,
        providerVersion: String,
        voiceIdentifier: String?,
        languageCode: String,
        rate: Float
    ) {
        self.text = text
        self.providerID = providerID
        self.providerVersion = providerVersion
        self.voiceIdentifier = voiceIdentifier
        self.languageCode = languageCode
        self.rate = SpeechRate.clamped(rate)
    }

    /// 由朗读请求与引擎信息直接构造，保证加键与查键走同一套规则。
    init(request: TTSRequest, providerID: String, providerVersion: String, resolvedVoiceIdentifier: String?) {
        self.init(
            text: request.text,
            providerID: providerID,
            providerVersion: providerVersion,
            voiceIdentifier: resolvedVoiceIdentifier,
            languageCode: request.languageCode,
            rate: request.rate
        )
    }

    /// 文件名。固定 64 位十六进制，不含路径分隔符与用户名。
    var fileName: String {
        var hasher = SHA256()
        // 用换行拼接各字段；文本里即使出现换行也不会与相邻字段混淆，因为字段顺序固定且互不为前缀。
        let parts = [
            "v1",
            providerID,
            providerVersion,
            voiceIdentifier ?? "default",
            languageCode,
            String(format: "%.3f", rate),
            text,
        ]
        hasher.update(data: Data(parts.joined(separator: "\u{1F}").utf8))
        return hasher.finalize().map { String(format: "%02x", $0) }.joined() + ".caf"
    }
}

/// 单个音频缓存条目的元数据。
///
/// 用独立的小文件而不是数据库：缓存属于可再生数据，随时可以整目录删除。
struct AudioCacheEntry: Codable, Equatable, Sendable {
    let fileName: String
    let textHash: String
    let durationSeconds: Double
    let createdAt: Date
    var lastAccessedAt: Date
}
