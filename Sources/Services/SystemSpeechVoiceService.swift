import AVFoundation

/// 系统 TTS 声音目录。
///
/// `AVSpeechSynthesisVoice` 不是 `Sendable`，这里只扫描一次并转成值模型交给上层，
/// 之后的筛选、排序、持久化都在纯数据上完成。
@MainActor
enum SystemSpeechVoiceService {
    /// 系统声音目录。约几十毫秒到数百毫秒（首次可能触发语音资源索引），
    /// 不要在阅读页 `task` 里同步调用；用 `installedVoicesInBackground()`。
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

    /// 在后台任务里扫描，只把 Sendable 的值模型交回主线程。
    static func installedVoicesInBackground() async -> [SpeechVoice] {
        await Task.detached(priority: .userInitiated) {
            await MainActor.run { installedVoices() }
        }.value
    }
}
