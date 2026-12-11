import AVFoundation
import Foundation

struct TTSRequest: Sendable {
    let sentenceID: UUID
    let text: String
    let languageCode: String
    let rate: Float
}

@MainActor
protocol TTSProvider: AnyObject {
    var onDidFinish: (() -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    func speak(_ request: TTSRequest)
    func pause()
    func resume() -> Bool
    func stop()
}

@MainActor
final class AppleSystemTTSProvider: NSObject, TTSProvider, AVSpeechSynthesizerDelegate {
    var onDidFinish: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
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
        utterance.voice = AVSpeechSynthesisVoice(language: voiceLanguage(for: request.languageCode))
        utterance.rate = min(max(request.rate, 0.4), 0.7)
        synthesizer.speak(utterance)
    }

    func pause() {
        synthesizer.pauseSpeaking(at: .word)
    }

    func resume() -> Bool {
        synthesizer.continueSpeaking()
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
}
