import Foundation

/// 朗读速度。
///
/// `AVSpeechSynthesizer` 的 0.5 是标准语速，界面上显示为 1.0x。
/// 读盘或外部写入的值一律收敛到滑块档位，避免旧数据把语速设成不可用值。
enum SpeechRate {
    static let minimum: Float = 0.4
    static let maximum: Float = 0.7
    static let standard: Float = 0.5
    static let step: Float = 0.05

    static func clamped(_ value: Float) -> Float {
        // NaN 无法比较，直接退回标准语速；±infinity 交给下面的上下界处理。
        guard !value.isNaN else { return standard }
        let bounded = min(max(value, minimum), maximum)
        let stepped = (bounded / step).rounded() * step
        return min(max(stepped, minimum), maximum)
    }

    /// 倍速标签，例如 0.5 → "1.0x"。
    static func label(_ value: Float) -> String {
        String(format: "%.1fx", clamped(value) / standard)
    }
}

/// 语音音质。系统 TTS 会同时提供默认、增强（需下载）与高级音质的声音。
enum SpeechVoiceQuality: Int, Comparable, Sendable {
    case standard = 0
    case enhanced = 1
    case premium = 2

    static func < (lhs: SpeechVoiceQuality, rhs: SpeechVoiceQuality) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// 声音目录中的一条记录。
///
/// 不直接持有 `AVSpeechSynthesisVoice`：该类不是 `Sendable`，跨任务传递会破坏 Swift 6 隔离。
struct SpeechVoice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let languageCode: String
    let quality: SpeechVoiceQuality

    var languagePrefix: String {
        SpeechLanguage.prefix(of: languageCode)
    }
}

enum SpeechLanguage {
    /// zh-CN → zh；en_US → en。
    static func prefix(of languageCode: String) -> String {
        let lowercased = languageCode.lowercased()
        guard let separator = lowercased.firstIndex(where: { $0 == "-" || $0 == "_" }) else {
            return lowercased
        }
        return String(lowercased[..<separator])
    }

    /// 按出现顺序去重的语言前缀，用于只给本书实际出现的语言提供声音选项。
    static func prefixes(in languageCodes: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for code in languageCodes {
            let prefix = prefix(of: code)
            guard !prefix.isEmpty, seen.insert(prefix).inserted else { continue }
            result.append(prefix)
        }
        return result
    }

    static func displayName(for prefix: String) -> String {
        switch prefix {
        case "zh": "中文"
        case "en": "英文"
        case "ja": "日文"
        default:
            Locale.current.localizedString(forLanguageCode: prefix) ?? prefix.uppercased()
        }
    }
}

/// 声音筛选与选择。
///
/// 纯函数：输入系统声音列表，输出该书可用的稳定顺序，便于单元测试。
enum SpeechVoiceCatalog {
    /// 同一语言下按音质降序、名称升序排列，同一 identifier 只保留一条。
    static func voices(matching languagePrefix: String, in voices: [SpeechVoice]) -> [SpeechVoice] {
        let target = SpeechLanguage.prefix(of: languagePrefix)
        guard !target.isEmpty else { return [] }

        var seen: Set<String> = []
        let matching = voices.filter { voice in
            guard voice.languagePrefix == target else { return false }
            return seen.insert(voice.id).inserted
        }

        return matching.sorted { lhs, rhs in
            if lhs.quality != rhs.quality { return lhs.quality > rhs.quality }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    /// 实际使用的声音：优先用户保存的 identifier；保存的声音已被删除时退回该语言最高音质的声音。
    static func resolvedVoice(
        for languagePrefix: String,
        storedIdentifier: String?,
        in voices: [SpeechVoice]
    ) -> SpeechVoice? {
        let candidates = SpeechVoiceCatalog.voices(matching: languagePrefix, in: voices)
        if let storedIdentifier, let stored = candidates.first(where: { $0.id == storedIdentifier }) {
            return stored
        }
        return candidates.first
    }
}

/// 朗读偏好：语速 + 每种语言选中的声音。
///
/// 跟随 App 而不是单本书保存，换书、换格式都复用同一套设置。
struct SpeechPreferences: Equatable, Sendable {
    private(set) var rate: Float
    private(set) var voiceIdentifiers: [String: String]

    init(rate: Float = SpeechRate.standard, voiceIdentifiers: [String: String] = [:]) {
        self.rate = SpeechRate.clamped(rate)
        self.voiceIdentifiers = voiceIdentifiers.reduce(into: [:]) { result, pair in
            let key = SpeechLanguage.prefix(of: pair.key)
            guard !key.isEmpty, !pair.value.isEmpty else { return }
            result[key] = pair.value
        }
    }

    mutating func setRate(_ value: Float) {
        rate = SpeechRate.clamped(value)
    }

    mutating func setVoiceIdentifier(_ identifier: String?, for language: String) {
        let key = SpeechLanguage.prefix(of: language)
        guard !key.isEmpty else { return }
        if let identifier, !identifier.isEmpty {
            voiceIdentifiers[key] = identifier
        } else {
            voiceIdentifiers[key] = nil
        }
    }

    func voiceIdentifier(for language: String) -> String? {
        let key = SpeechLanguage.prefix(of: language)
        guard !key.isEmpty else { return nil }
        return voiceIdentifiers[key]
    }
}

/// 朗读偏好的持久化。
///
/// 用 `UserDefaults` 而不是 SwiftData：设置量小、与书籍无关，也不参与书籍级联删除。
@MainActor
final class SpeechPreferencesStore {
    private enum Key {
        static let rate = "tts.rate"
        static let voiceIdentifiers = "tts.voiceIdentifiers"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> SpeechPreferences {
        let rate = (defaults.object(forKey: Key.rate) as? NSNumber)?.floatValue ?? SpeechRate.standard
        let voices = defaults.dictionary(forKey: Key.voiceIdentifiers) as? [String: String] ?? [:]
        return SpeechPreferences(rate: rate, voiceIdentifiers: voices)
    }

    func save(_ preferences: SpeechPreferences) {
        defaults.set(preferences.rate, forKey: Key.rate)
        defaults.set(preferences.voiceIdentifiers, forKey: Key.voiceIdentifiers)
    }
}
