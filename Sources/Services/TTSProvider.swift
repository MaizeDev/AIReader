import AVFoundation
import Foundation

struct TTSRequest: Sendable {
    let sentenceID: UUID
    let text: String
    let languageCode: String
    let rate: Float
    /// 用户在朗读设置里选中的声音；nil 时按语言取系统默认声音。
    var voiceIdentifier: String?
}

@MainActor
protocol TTSProvider: AnyObject {
    var onDidFinish: (() -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    var onInterruptionBegan: (() -> Void)? { get set }
    var onInterruptionEnded: ((Bool) -> Void)? { get set }
    func speak(_ request: TTSRequest)
    func pause()
    func resume() -> Bool
    /// 停止当前句但保持音频会话，用于连续朗读的上一句/下一句。
    func cancel()
    /// 停止朗读并释放音频会话。
    func stop()
}

@MainActor
final class AppleSystemTTSProvider: NSObject, TTSProvider, AVSpeechSynthesizerDelegate {
    var onDidFinish: (() -> Void)?
    var onFailure: ((String) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEnded: ((Bool) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var awaitingInterruptionEnd = false

    override init() {
        super.init()
        synthesizer.delegate = self
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(receiveAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
    }

    func speak(_ request: TTSRequest) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            onFailure?("无法启动朗读音频：\(error.localizedDescription)")
            return
        }
        let utterance = AVSpeechUtterance(string: request.text)
        // 选中的声音可能已被系统删除（例如增强音质被卸载），此时退回语言默认声音。
        if let identifier = request.voiceIdentifier,
           let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: voiceLanguage(for: request.languageCode))
        }
        utterance.rate = SpeechRate.clamped(request.rate)
        synthesizer.speak(utterance)
    }

    func pause() {
        synthesizer.pauseSpeaking(at: .word)
    }

    func resume() -> Bool {
        synthesizer.continueSpeaking()
    }

    func cancel() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.onDidFinish?()
        }
    }

    private func voiceLanguage(for languageCode: String) -> String {
        if languageCode.hasPrefix("zh") { return "zh-CN" }
        if languageCode.hasPrefix("en") { return "en-US" }
        return "zh-CN"
    }

    @objc nonisolated private func receiveAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: rawType) != nil else { return }
        let rawOptions = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0

        Task { @MainActor [weak self] in
            self?.handleAudioInterruption(rawType: rawType, rawOptions: rawOptions)
        }
    }

    private func handleAudioInterruption(rawType: UInt, rawOptions: UInt) {
        guard let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
        switch type {
        case .began:
            guard synthesizer.isSpeaking else { return }
            awaitingInterruptionEnd = true
            synthesizer.pauseSpeaking(at: .word)
            onInterruptionBegan?()
        case .ended:
            guard awaitingInterruptionEnd else { return }
            awaitingInterruptionEnd = false
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            onInterruptionEnded?(options.contains(.shouldResume))
        @unknown default:
            break
        }
    }
}
