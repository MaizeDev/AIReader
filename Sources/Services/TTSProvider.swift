import AVFoundation
import Foundation

struct TTSRequest: Sendable {
    let playbackID = UUID()
    let sentenceID: UUID
    let text: String
    let languageCode: String
    let rate: Float
    /// 用户在朗读设置里选中的声音；nil 时按语言取系统默认声音。
    var voiceIdentifier: String?
    /// 已缓存好的音频文件。有值时引擎直接播放它，不再合成，用于离线复播。
    var cachedAudioURL: URL?

    /// 实际会送进引擎的文本：去掉首尾空白与换行，避免缓存键被无意义的空白区分。
    var speakableText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
protocol TTSProvider: AnyObject {
    var onDidFinish: ((UUID) -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    var onCachedAudioFailure: ((TTSRequest) -> Void)? { get set }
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
final class AppleSystemTTSProvider: NSObject, TTSProvider, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    /// 引擎标识与版本进入音频缓存键；系统声音行为随 iOS 版本变化，故版本号带系统主版本。
    static let providerID = SpeechEngine.appleSystem.providerID
    static var providerVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "iOS\(version.majorVersion).\(version.minorVersion)"
    }

    var onDidFinish: ((UUID) -> Void)?
    var onFailure: ((String) -> Void)?
    var onCachedAudioFailure: ((TTSRequest) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEnded: ((Bool) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var awaitingInterruptionEnd = false
    /// 播放缓存音频用的播放器。缓存音频命中时走它，不再交给合成器。
    private var cachePlayer: AVAudioPlayer?
    private var cacheFallbackRequest: TTSRequest?
    private var utterancePlaybackIDs: [ObjectIdentifier: UUID] = [:]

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
        if let cachedAudioURL = request.cachedAudioURL {
            guard playCachedAudio(at: cachedAudioURL, request: request) else {
                onCachedAudioFailure?(request)
                speakLive(request)
                return
            }
            return
        }
        speakLive(request)
    }

    private func speakLive(_ request: TTSRequest) {
        let utterance = AVSpeechUtterance(string: request.speakableText)
        // 选中的声音可能已被系统删除（例如增强音质被卸载），此时退回语言默认声音。
        if let identifier = request.voiceIdentifier,
           let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: voiceLanguage(for: request.languageCode))
        }
        utterance.rate = SpeechRate.clamped(request.rate)
        utterancePlaybackIDs[ObjectIdentifier(utterance)] = request.playbackID
        synthesizer.speak(utterance)
    }

    func pause() {
        if let cachePlayer {
            cachePlayer.pause()
            return
        }
        synthesizer.pauseSpeaking(at: .word)
    }

    func resume() -> Bool {
        if let cachePlayer {
            return cachePlayer.play()
        }
        return synthesizer.continueSpeaking()
    }

    func cancel() {
        stopCachePlayer()
        utterancePlaybackIDs.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
    }

    func stop() {
        stopCachePlayer()
        utterancePlaybackIDs.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - 缓存音频播放

    /// 播放已缓存的句子音频。返回 false 时调用方回退到实时合成。
    private func playCachedAudio(at url: URL, request: TTSRequest) -> Bool {
        guard let player = try? AVAudioPlayer(contentsOf: url), player.prepareToPlay() else { return false }
        player.delegate = self
        // 先替换实例，否则 stopCachePlayer 会把新播放器一起停掉。
        stopCachePlayer()
        cachePlayer = player
        cacheFallbackRequest = request
        guard player.play() else {
            stopCachePlayer()
            return false
        }
        return true
    }

    private func stopCachePlayer() {
        cachePlayer?.stop()
        cachePlayer = nil
        cacheFallbackRequest = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.cachePlayer === player else { return }
            let fallbackRequest = self.cacheFallbackRequest
            self.cachePlayer = nil
            self.cacheFallbackRequest = nil
            if flag, let fallbackRequest {
                self.onDidFinish?(fallbackRequest.playbackID)
            } else if let fallbackRequest {
                self.onCachedAudioFailure?(fallbackRequest)
                self.speakLive(fallbackRequest)
            } else {
                self.onFailure?("播放已缓存的朗读音频失败。")
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self,
                  let playbackID = self.utterancePlaybackIDs.removeValue(forKey: utteranceID) else { return }
            self.onDidFinish?(playbackID)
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
            guard synthesizer.isSpeaking || cachePlayer?.isPlaying == true else { return }
            awaitingInterruptionEnd = true
            if let cachePlayer {
                cachePlayer.pause()
            } else {
                synthesizer.pauseSpeaking(at: .word)
            }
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
