import AVFoundation

/// 系统 TTS 声音目录。
///
/// `AVSpeechSynthesisVoice` 不是 `Sendable`，这里只扫描一次并转成值模型交给上层，
/// 之后的筛选、排序、持久化都在纯数据上完成。
@MainActor
enum SystemSpeechVoiceService {
    static func installedVoices() -> [SpeechVoice] {
        AVSpeechSynthesisVoice.speechVoices().map { voice in
            SpeechVoice(
                id: voice.identifier,
                name: voice.name,
                languageCode: voice.language,
                quality: quality(for: voice.quality),
                engine: .appleSystem
            )
        }
    }

    private static func quality(for quality: AVSpeechSynthesisVoiceQuality) -> SpeechVoiceQuality {
        switch quality {
        case .premium: .premium
        case .enhanced: .enhanced
        default: .standard
        }
    }
}
