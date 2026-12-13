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
    var onOutputRouteDisconnected: (() -> Void)? { get set }
    /// 朗读开始前准备音频会话。
    ///
    /// 会话激活是同步的 CoreAudio 调用，放在这里由调用方在「开始朗读」时提前唤起，
    /// `speak` 本身每次只查一次就绪标记，不再每句都碰音频硬件。
    func prepareForPlayback()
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
    var onOutputRouteDisconnected: (() -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private var awaitingInterruptionEnd = false
    /// 播放缓存音频用的播放器。缓存音频命中时走它，不再交给合成器。
    private var cachePlayer: AVAudioPlayer?
    private var cacheFallbackRequest: TTSRequest?
    private var utterancePlaybackIDs: [ObjectIdentifier: UUID] = [:]
    /// 音频会话是否已激活。激活/关闭都是同步阻塞调用，先记账再避免重复激活。
    private var isSessionActive = false

    override init() {
        super.init()
        synthesizer.delegate = self
        if #available(iOS 27.0, *) {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(receiveSessionDidBecomeInactive(_:)),
                name: AVAudioSession.didBecomeInactiveNotification,
                object: AVAudioSession.sharedInstance()
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(receiveResumptionRecommendation(_:)),
                name: AVAudioSession.resumptionRecommendationNotification,
                object: AVAudioSession.sharedInstance()
            )
        } else {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(receiveLegacyAudioInterruption(_:)),
                name: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance()
            )
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(receiveAudioRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
    }

    func prepareForPlayback() {
        do {
            try activateSessionIfNeeded()
        } catch {
            onFailure?("无法启动朗读音频：\(error.localizedDescription)")
        }
    }

    func speak(_ request: TTSRequest) {
        // 正常路径由 prepareForPlayback 事先激活；这里只为漏掉准备的调用补一次最低限度保证。
        if !isSessionActive {
            do {
                try activateSessionIfNeeded()
            } catch {
                onFailure?("无法启动朗读音频：\(error.localizedDescription)")
                return
            }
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

    /// 只在未激活时调用 `setActive(true)`。
    ///
    /// 连续朗读时每句都会进来一次，重复激活是要等音频硬件就绪的同步调用，
    /// Xcode 运行时分析会把它判为「主线程上可能导致界面无响应」。
    /// 音频会话真正的激活/关闭延迟由系统处理，App 侧不需要为它 await。
    private func activateSessionIfNeeded() throws {
        guard !isSessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        // 不加 .duckOthers：激活时要求其他 App 让路是这条路径上最可能卡住的一步，
        // 而朗读是独立的有声内容，不需要把自己的音量压在别人的背景音之上。
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        isSessionActive = true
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

    /// 就绪标记先清掉，再尝试关闭会话；关闭失败（系统正在切换路由等）也不影响朗读继续。
    func stop() {
        stopCachePlayer()
        utterancePlaybackIDs.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
        guard isSessionActive else { return }
        isSessionActive = false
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
            cacheFallbackRequest = nil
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
            self.cachePlayer = nil
            let fallbackRequest = self.cacheFallbackRequest
            self.cacheFallbackRequest = nil
            if flag, let fallbackRequest {
                self.onDidFinish?(fallbackRequest.playbackID)
            } else if let fallbackRequest {
                // 缓存文件损坏只使当前缓存失效；原请求可用时立即现场合成同一句。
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

    @objc nonisolated private func receiveAudioRouteChange(_ notification: Notification) {
        guard let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt else { return }
        Task { @MainActor [weak self] in
            self?.handleAudioRouteChange(rawReason: rawReason)
        }
    }

    private func handleAudioRouteChange(rawReason: UInt) {
        guard AVAudioSession.RouteChangeReason(rawValue: rawReason) == .oldDeviceUnavailable else { return }
        onOutputRouteDisconnected?()
    }

    /// iOS 27 生命周期通知：会话被系统停用 = 中断开始。自己主动关闭会话（source == .app）不算中断。
    @available(iOS 27.0, *)
    @objc nonisolated private func receiveSessionDidBecomeInactive(_ notification: Notification) {
        guard let context = notification.userInfo?[AVAudioSession.deactivationContextKey]
                as? AVAudioSession.DeactivationContext,
              context.source == .system else { return }
        Task { @MainActor [weak self] in
            self?.handleInterruptionBegan()
        }
    }

    /// 系统建议是否恢复播放。不依赖对方 App 发出"结束"信号，所以不会一直卡在中断状态。
    @available(iOS 27.0, *)
    @objc nonisolated private func receiveResumptionRecommendation(_ notification: Notification) {
        guard let context = notification.userInfo?[AVAudioSession.resumptionContextKey]
                as? AVAudioSession.ResumptionContext else { return }
        let shouldResume = context.recommendation == .shouldResume
        Task { @MainActor [weak self] in
            self?.handleInterruptionEnded(shouldResume: shouldResume)
        }
    }

    /// iOS 26 沿用旧的中断通知（iOS 27 起已废弃，改用上面的生命周期通知）。
    @objc nonisolated private func receiveLegacyAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
        let rawOptions = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        let shouldResume = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)
        Task { @MainActor [weak self] in
            switch type {
            case .began: self?.handleInterruptionBegan()
            case .ended: self?.handleInterruptionEnded(shouldResume: shouldResume)
            @unknown default: break
            }
        }
    }

    private func handleInterruptionBegan() {
        guard synthesizer.isSpeaking || cachePlayer?.isPlaying == true else { return }
        awaitingInterruptionEnd = true
        if let cachePlayer {
            cachePlayer.pause()
        } else {
            synthesizer.pauseSpeaking(at: .word)
        }
        onInterruptionBegan?()
    }

    private func handleInterruptionEnded(shouldResume: Bool) {
        guard awaitingInterruptionEnd else { return }
        awaitingInterruptionEnd = false
        onInterruptionEnded?(shouldResume)
    }
}
