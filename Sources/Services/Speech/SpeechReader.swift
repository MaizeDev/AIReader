import AVFoundation
import Foundation
import UIKit
import Observation

/// 管理 Fish Audio 语音合成的播放生命周期。文本只在生成中被发送，不写入日志或缓存。
@MainActor
@Observable
final class SpeechReader: NSObject, AVAudioPlayerDelegate {
    enum State: Equatable {
        case idle
        case loading
        case playing
        case paused
        case failed(String)
    }

    enum StartMode { case resumeProgress, restart }

    enum Prompt: Equatable {
        case missingKey
        case confirm(StartMode)
    }

    var state: State = .idle
    var currentSegment = 0
    var totalSegments = 0
    /// 当前朗读分段在原文本中的 UTF-16 起始位置，供阅读器同步翻页。
    var currentLocation = 0
    /// 本地播放速率（0.5–2.0）。免费模型不支持服务端语速，所以在 AVAudioPlayer 上调整。
    var rate: Float = 1.0
    /// 当前使用的语音 ID；设置页可改为自定义语音 ID。留空则回退默认音色。
    private var configuredVoice: String = FishAudioClient.defaultVoiceID
    var voice: String {
        get { configuredVoice.isEmpty ? FishAudioClient.defaultVoiceID : configuredVoice }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard configuredVoice != trimmed else { return }
            configuredVoice = trimmed
            // 音色变化后已有预取音频全部失效，取消在途预取并清空缓存。
            prefetchTask?.cancel()
            prefetchTask = nil
            prefetched.removeAll()
        }
    }

    private var segments: [SpeechSegment] = []
    private var player: AVAudioPlayer?
    @ObservationIgnored private var prefetched: [Int: Data] = [:]
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private let client: FishAudioClient
    @ObservationIgnored private let loadKey: () -> String?
    @ObservationIgnored private var bookId: UUID?
    /// 本轮是否真的开始过播放；加载中就停止时不应写入段 0 断点覆盖已有进度。
    @ObservationIgnored private var hasStartedPlayback = false
    /// 当前暂停是否由音频打断触发，打断结束后仅据此决定是否自动恢复。
    @ObservationIgnored private var pausedByInterruption = false

    init(client: FishAudioClient = FishAudioClient(), loadKey: @escaping () -> String? = SpeechKeychain.load) {
        self.client = client
        self.loadKey = { loadKey()?.trimmingCharacters(in: .whitespacesAndNewlines) }
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    /// 来电、闹钟或 Siri 等打断音频会话时暂停；打断结束后恢复朗读。
    @objc private func handleInterruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            guard state == .playing else { return }
            pause()
            pausedByInterruption = true
        case .ended:
            let options = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            guard state == .paused, pausedByInterruption, options.contains(.shouldResume) else { return }
            resume()
        @unknown default:
            break
        }
    }

    /// 拔掉耳机或断开蓝牙时暂停，避免突然从扬声器外放。
    @objc private func handleRouteChange(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        guard reason == .oldDeviceUnavailable, state == .playing else { return }
        pause()
    }

    var isActive: Bool {
        switch state {
        case .loading, .playing, .paused: true
        case .idle, .failed: false
        }
    }

    var isPlaying: Bool { state == .playing }

    /// 主按钮只直接控制已有会话；新会话（包括失败重试和重读）必须等用户确认。
    func request(_ mode: StartMode = .resumeProgress) -> Prompt? {
        if mode == .resumeProgress {
            switch state {
            case .playing:
                pause()
                return nil
            case .paused:
                resume()
                return nil
            case .loading:
                stop()
                return nil
            case .idle, .failed:
                break
            }
        }
        guard let key = loadKey(), !key.isEmpty else { return .missingKey }
        return .confirm(mode)
    }

    /// 确认时同步登记提取任务，让停止、退出和下一次确认都能立即取消它。
    @discardableResult
    func startEPUBAfterConsent(
        _ mode: StartMode, bookId: UUID,
        extract: @escaping @MainActor () async -> EPUBSpeechContent?,
        onContent: @escaping @MainActor (EPUBSpeechContent) -> Void
    ) -> Task<Void, Never> {
        stop()
        state = .loading
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let content = await extract()
            // 提取器可能忽略取消。检查后到交接分段任务之间不再挂起，也不让旧任务清理新句柄。
            guard let self, !Task.isCancelled else { return }
            self.loadTask = nil
            self.startPrepared(mode, text: content?.text ?? "", bookId: bookId)
            if let content, self.state == .loading { onContent(content) }
        }
        loadTask = task
        return task
    }

    func startAfterConsent(_ mode: StartMode, text: String, bookId: UUID) {
        stop()
        startPrepared(mode, text: text, bookId: bookId)
    }

    private func startPrepared(_ mode: StartMode, text: String, bookId: UUID) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            state = .failed("没有可朗读的内容。")
            return
        }
        guard let key = loadKey(), !key.isEmpty else {
            state = .failed(FishAudioError.missingKey.localizedDescription)
            return
        }
        // 确认后重新检查正文和 Key，再丢弃旧断点，避免 stop() 写回旧段落。
        if mode == .restart { clearProgress(for: bookId) }
        self.bookId = bookId
        hasStartedPlayback = false
        UIApplication.shared.isIdleTimerDisabled = true
        state = .loading
        configureAudioSession()

        // 长文本的全文分段在后台执行，避免阻塞主线程；完成后回主线程配置断点与开始播放。
        // 整个 start → 分段 → 配置 → 播放在一个异步任务里串行，stop() 的任务取消能中断它。
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let segments = SpeechSegmenter.details(of: text)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // MainActor.run 排队期间若已被 stop()/start() 取消，不能把旧分段写回覆盖新状态。
                guard let self, !Task.isCancelled else { return }
                self.segments = segments
                self.totalSegments = segments.count
                if let saved = SpeechProgress.load(for: bookId),
                   saved.segment < segments.count {
                    self.currentSegment = saved.segment
                    self.currentLocation = segments[saved.segment].location
                } else {
                    self.currentSegment = 0
                    self.currentLocation = 0
                }
                let startIndex = self.currentSegment
                self.loadTask = Task { [weak self] in
                    await self?.playSegment(startIndex, apiKey: key)
                }
            }
        }
    }

    func pause() {
        guard state == .playing, let player else { return }
        player.pause()
        if let bookId { SpeechProgress.save(for: bookId, segment: currentSegment, location: currentLocation) }
        pausedByInterruption = false
        UIApplication.shared.isIdleTimerDisabled = false
        state = .paused
    }

    func resume() {
        guard state == .paused, let player else { return }
        pausedByInterruption = false
        configureAudioSession()
        player.rate = rate
        guard player.play() else {
            UIApplication.shared.isIdleTimerDisabled = false
            state = .failed("无法恢复播放。")
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        state = .playing
    }

    /// 播放中调整语速，立即生效。
    func updateRate(_ newRate: Float) {
        let clamped = min(max(newRate, 0.5), 2.0)
        rate = clamped
        player?.enableRate = true
        player?.rate = clamped
    }

    func stop() {
        stop(saved: true)
    }

    /// 清除指定书籍的朗读断点，下次从头开始。
    private func clearProgress(for bookId: UUID) {
        SpeechProgress.clear(for: bookId)
    }

    /// 用户手动翻页时，跳到新页对应的分段继续朗读。
    /// 仅当朗读进行中（播放/暂停）才生效；目标分段与当前相同则忽略。
    func jump(toOffset offset: Int) {
        guard isActive, !segments.isEmpty, let key = loadKey() else { return }
        guard let index = segmentIndex(containing: offset), index != currentSegment else { return }
        loadTask?.cancel()
        loadTask = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetched.removeAll()
        player?.stop()
        player = nil
        // jump 后当前分段与位置切换到目标，state 置 .loading 表示等待目标段合成。
        currentSegment = index
        currentLocation = offset
        state = .loading
        loadTask = Task { [weak self] in
            await self?.playSegment(index, apiKey: key)
        }
    }

    /// 找到包含该原文偏移（UTF-16）的分段索引；offset 小于首段起点时返回 nil。
    func segmentIndex(containing offset: Int) -> Int? {
        Self.segmentIndex(containing: offset, in: segments)
    }

    /// 在给定分段中二分查找覆盖该 UTF-16 偏移的索引；无匹配（含 offset 小于首段起点）返回 nil。
    static func segmentIndex(containing offset: Int, in segments: [SpeechSegment]) -> Int? {
        guard !segments.isEmpty else { return nil }
        var low = 0
        var high = segments.count - 1
        var best: Int? = nil
        while low <= high {
            let mid = (low + high) / 2
            if segments[mid].location <= offset {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }

    private func stop(saved: Bool) {
        if saved, let bookId, hasStartedPlayback, totalSegments > 0 {
            SpeechProgress.save(for: bookId, segment: currentSegment, location: currentLocation)
        }
        hasStartedPlayback = false
        self.bookId = nil
        UIApplication.shared.isIdleTimerDisabled = false
        pausedByInterruption = false
        loadTask?.cancel()
        loadTask = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        player?.stop()
        player = nil
        prefetched.removeAll()
        state = .idle
        currentSegment = 0
        totalSegments = 0
        currentLocation = 0
        segments = []
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func playSegment(_ index: Int, apiKey: String) async {
        guard !Task.isCancelled, index >= 0, index < segments.count else {
            if !Task.isCancelled { state = .idle }
            return
        }
        state = .loading
        if currentSegment != index || currentLocation < segments[index].location {
            currentSegment = index
            currentLocation = segments[index].location
        }
        do {
            let data: Data
            if let cached = prefetched.removeValue(forKey: index) {
                data = cached
            } else {
                data = try await client.synthesize(
                    text: segments[index].text,
                    apiKey: apiKey,
                    voiceID: voice,
                    model: FishAudioClient.defaultModel
                )
            }
            guard !Task.isCancelled else { return }
            let next = try AVAudioPlayer(data: data)
            next.delegate = self
            next.enableRate = true
            next.rate = rate
            next.prepareToPlay()
            player?.stop()
            player = next
            next.play()
            UIApplication.shared.isIdleTimerDisabled = true
            hasStartedPlayback = true
            state = .playing
            if let bookId { SpeechProgress.save(for: bookId, segment: currentSegment, location: currentLocation) }
            prefetch(after: index, apiKey: apiKey)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
            // 合成失败进入 .failed 时恢复锁屏计时器，避免屏幕永久常亮。
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            // 播放器仍可尝试播放；无法激活音频会话时由 AVAudioPlayer 给出反馈。
        }
    }

    /// 播放当前段的同时预取下一段，减少段间等待。
    private func prefetch(after index: Int, apiKey: String) {
        let next = index + 1
        guard next < segments.count, prefetched[next] == nil else { return }
        let text = segments[next].text
        let client = self.client
        let voice = self.voice
        prefetchTask?.cancel()
        prefetchTask = Task { [weak self] in
            do {
                let data = try await client.synthesize(text: text, apiKey: apiKey, voiceID: voice, model: FishAudioClient.defaultModel)
                guard !Task.isCancelled else { return }
                // 预取期间用户改了音色：丢弃旧音色结果，避免下一段播放时用错声音。
                guard let self, self.voice == voice else { return }
                self.prefetched[next] = data
                self.trimPrefetched(keeping: next)
            } catch {
                // 预取失败不中断播放；播放到下一段时再按需请求。
            }
        }
    }

    /// 只保留下一段邻近的预取音频，长书连续朗读时避免音频数据在内存中累积。
    private func trimPrefetched(keeping index: Int) {
        let stale = prefetched.keys.filter { $0 != index && abs($0 - index) > 1 }
        for key in stale {
            prefetched.removeValue(forKey: key)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player, self.state == .playing else { return }
            // state == .playing 守卫：段尾瞬间若已被 pause() 置为 .paused，
            // 不再推进到下一段；player 保持非 nil，以便 resume 继续播放。
            let next = self.currentSegment + 1
            guard next < self.segments.count, let key = self.loadKey() else {
                // 全书朗读完毕，清除断点，下次重新开始。
                if let bookId { self.clearProgress(for: bookId) }
                self.stop(saved: false)
                return
            }
            self.loadTask = Task { [weak self] in
                await self?.playSegment(next, apiKey: key)
            }
        }
    }
}
