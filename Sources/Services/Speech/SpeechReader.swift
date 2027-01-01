import AVFoundation
import Foundation
import ReadiumShared
import UIKit
import Observation

protocol SpeechSynthesizing: Sendable {
    func synthesize(text: String, apiKey: String, voiceID: String, model: String) async throws -> Data
}

extension FishAudioClient: SpeechSynthesizing {}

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

    enum LoadingStage: String {
        case extracting = "正在提取文字"
        case segmenting = "正在分段"
        case synthesizing = "正在生成语音"
        case preparing = "正在准备播放"
    }

    private(set) var loadingStage = LoadingStage.extracting
    private(set) var loadingSince = ContinuousClock.now
    private(set) var failureTitle = "朗读失败"
    private(set) var failureNeedsSettings = false

    private func beginLoading(_ stage: LoadingStage) {
        loadingStage = stage
        loadingSince = .now
        state = .loading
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
        get { configuredVoice }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let effective = trimmed.isEmpty ? FishAudioClient.defaultVoiceID : trimmed
            guard configuredVoice != effective else { return }
            preview.stop()
            configuredVoice = effective
            discardPrefetch()
            // 换声只重发尚未拿到音频的当前段。既有播放器继续播放，不重提取或分段。
            guard state == .loading, synthesisTask != nil, continuationKey() != nil else { return }
            let index = currentSegment
            cancelSegment()
            enqueueSegment(index)
        }
    }

    let preview: SpeechVoicePreview

    func previewAfterConsent(_ voice: FishVoice) {
        preview.startAfterConsent(voice, apiKey: loadKey()) {
            pause()
            releaseSession()
        }
    }

    private struct Prefetch {
        let index: Int
        let voice: String
        let task: Task<Data, Error>
    }

    private nonisolated static let firstSegmentMaxLength = 100
    private var segments: [SpeechSegment] = []
    private var player: AVAudioPlayer?
    @ObservationIgnored private var prefetch: Prefetch?
    @ObservationIgnored private var synthesisTask: Task<Data, Error>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private let client: any SpeechSynthesizing
    @ObservationIgnored private let loadKey: () -> String?
    /// 仅属于用户已确认的朗读会话；锁屏续播不再访问要求解锁的钥匙串。
    @ObservationIgnored private var sessionKey: String?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    private(set) var sleepDeadline: ContinuousClock.Instant?
    private(set) var source: SpeechSource?
    private(set) var epubAnchors: [EPUBSpeechAnchor] = []
    @ObservationIgnored private var pauseWhenReady = false
    @ObservationIgnored private let makePlayer: @MainActor (Data) throws -> AVAudioPlayer
    @ObservationIgnored private let session: SpeechAudioSession
    @ObservationIgnored private var sessionID: UUID?
    /// 暂停时仍持有会话，但恢复（或跳段）必须重新激活。
    @ObservationIgnored private var sessionReady = false
    /// 当前暂停是否由音频打断触发，打断结束后仅据此决定是否自动恢复。
    @ObservationIgnored private var pausedByInterruption = false

    init(
        client: any SpeechSynthesizing = FishAudioClient(),
        loadKey: @escaping () -> String? = SpeechKeychain.load,
        makePlayer: @escaping @MainActor (Data) throws -> AVAudioPlayer = { try AVAudioPlayer(data: $0) },
        session: SpeechAudioSession = .shared
    ) {
        preview = SpeechVoicePreview(client: client, session: session, makePlayer: makePlayer)
        self.client = client
        self.makePlayer = makePlayer
        self.session = session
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
            preview.stop()
            guard state == .playing || state == .loading, !pauseWhenReady else { return }
            pause()
            pausedByInterruption = true
        case .ended:
            let options = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            guard pausedByInterruption else { return }
            pausedByInterruption = false
            if options.contains(.shouldResume) {
                pauseWhenReady = false
                resume()
            }
        @unknown default:
            break
        }
    }

    /// 拔掉耳机或断开蓝牙时暂停，避免突然从扬声器外放。
    @objc nonisolated private func handleRouteChange(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        guard reason == .oldDeviceUnavailable else { return }
        Task { @MainActor [weak self] in
            self?.preview.stop()
            self?.pause()
        }
    }

    var isActive: Bool {
        switch state {
        case .loading, .playing, .paused: true
        case .idle, .failed: false
        }
    }

    var isPlaying: Bool { state == .playing }

    func state(for target: SpeechSource) -> State {
        source?.matches(target) == true ? state : .idle
    }

    func location(for target: SpeechSource) -> Int? {
        guard source?.matches(target) == true, isActive, totalSegments > 0 else { return nil }
        return currentLocation
    }

    var currentAnchor: EPUBSpeechAnchor? {
        guard totalSegments > 0 else { return nil }
        return EPUBSpeechAnchor.at(currentLocation, in: epubAnchors)
    }

    var positionLabel: String { positionLabel(compact: false) }

    func positionLabel(compact: Bool) -> String {
        if let page = source?.pageIndex { return "第 \(page + 1) 页" }
        if let locator = currentAnchor?.locator {
            if let title = locator.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { return title }
            if let title = source?.chapterTitles[locator.href.removingFragment().string] { return title }
        }
        if totalSegments > 0 {
            if compact { return "\(currentSegment + 1)/\(totalSegments) 段" }
            return "第 \(currentSegment + 1) 段，共 \(totalSegments) 段"
        }
        return source?.format.displayName ?? ""
    }

    func stopIfRemoved(_ bookID: UUID) {
        if source?.bookID == bookID { stop() }
    }

    /// 主按钮只直接控制已有会话；新会话（包括失败重试和重读）必须等用户确认。
    func request(_ mode: StartMode = .resumeProgress, for target: SpeechSource? = nil) -> Prompt? {
        let targetState = target.map { state(for: $0) } ?? state
        if mode == .resumeProgress {
            switch targetState {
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

    /// 用户再次确认后只重开原文件（PDF 只取原页），不会持有阅读页或已失败的正文。
    func reopenAfterConsent(_ mode: StartMode, source target: SpeechSource, voice: String) {
        guard source == target else { return }
        if mode == .resumeProgress {
            guard case .failed = state else { return }
        }
        startExtractingAfterConsent(mode, source: target, voice: voice, extract: {
            await target.extractContent()
        })
    }

    /// 确认时同步登记提取任务，让全局停止、移除书籍和下一次确认都能立即取消它。
    @discardableResult
    func startExtractingAfterConsent(
        _ mode: StartMode, source: SpeechSource, voice: String? = nil,
        extract: @escaping @MainActor () async -> EPUBSpeechContent?,
        onContent: @escaping @MainActor (EPUBSpeechContent) -> Void = { _ in }
    ) -> Task<Void, Never> {
        stop()
        self.source = source
        if let voice { self.voice = voice }
        // 确认入口同步取凭据，避免提取任务尚未调度时锁屏形成空窗。
        guard captureSessionKey() else { return Task {} }
        beginLoading(.extracting)
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let content = await extract()
            // 提取器可能忽略取消。检查后到交接分段任务之间不再挂起，也不让旧任务清理新句柄。
            guard let self, !Task.isCancelled else { return }
            self.loadTask = nil
            self.startPrepared(mode, text: content?.text ?? "", source: source)
            if let content, self.state == .loading {
                self.epubAnchors = content.anchors
                onContent(content)
            }
        }
        loadTask = task
        return task
    }

    func startAfterConsent(_ mode: StartMode, text: String, source: SpeechSource, voice: String? = nil) {
        stop()
        self.source = source
        if let voice { self.voice = voice }
        startPrepared(mode, text: text, source: source)
    }

    private func startPrepared(_ mode: StartMode, text: String, source: SpeechSource) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            fail("没有可朗读的内容。", title: "没有可朗读的文字")
            return
        }
        guard sessionKey != nil || captureSessionKey() else { return }
        if mode == .restart {
            // 异页 PDF 首播成功前保留上一页断点；成功起播仍按每书单页覆盖。
            let savedPage = SpeechProgress.load(for: source.bookID)?.pageIndex
            let keepsOtherPage = source.format == .pdf && source.pageIndex != nil
                && savedPage != nil && savedPage != source.pageIndex
            if !keepsOtherPage { SpeechProgress.clear(for: source.bookID) }
        }
        beginLoading(.segmenting)

        // 长文本的全文分段在后台执行，避免阻塞主线程；完成后回主线程配置断点与开始播放。
        // 缩短首段请求，其余分段使用常规上限；停止时能取消在途分段或合成。
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let segments = SpeechSegmenter.details(of: text, firstMaxLength: Self.firstSegmentMaxLength)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // MainActor.run 排队期间若已被 stop()/start() 取消，不能把旧分段写回覆盖新状态。
                guard let self, !Task.isCancelled else { return }
                self.segments = segments
                self.totalSegments = segments.count
                // 旧 PDF 断点没有页码，不能将其套用到另一页。TXT/EPUB 旧断点仍有效。
                let saved = SpeechProgress.load(for: source.bookID).flatMap { $0.pageIndex == source.pageIndex ? $0 : nil }
                // 首段变短会改变旧段号；按原文位置找回包含断点的分段。
                let startIndex = mode == .restart ? 0 : (saved.flatMap { self.segmentIndex(containing: $0.location) } ?? 0)
                self.currentSegment = startIndex
                self.currentLocation = segments.indices.contains(startIndex) ? segments[startIndex].location : 0
                self.enqueueSegment(startIndex)
            }
        }
    }

    func pause() {
        pausedByInterruption = false
        guard let player else {
            // 合成等待中断开耳机或来电：保留在途音频，准备好后不自动外放。
            if state == .loading {
                pauseWhenReady = true
                UIApplication.shared.isIdleTimerDisabled = false
                releaseSession()
            }
            return
        }
        if state == .loading {
            // 已创建播放器但激活尚未返回。取消后保留播放器供恢复，不写未播断点。
            loadTask?.cancel()
            loadTask = nil
            releaseSession()
        } else {
            guard state == .playing else { return }
            player.pause()
            saveProgress(segment: currentSegment, location: currentLocation)
            sessionReady = false
        }
        UIApplication.shared.isIdleTimerDisabled = false
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        preview.stop()
        pausedByInterruption = false
        guard let player else {
            guard segments.indices.contains(currentSegment), continuationKey() != nil else { return }
            enqueueSegment(currentSegment)
            return
        }
        beginLoading(.preparing)
        loadTask = Task { [weak self] in
            await self?.play(player, resuming: true)
        }
    }

    /// 播放中调整语速，立即生效。
    func updateRate(_ newRate: Float) {
        let clamped = min(max(newRate, 0.5), 2.0)
        rate = clamped
        player?.enableRate = true
        player?.rate = clamped
    }

    /// 按实际经过时间计时，不受语速、切段或播放器收起影响。到点不自动恢复外放。
    func setSleepTimer(after duration: Duration?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepDeadline = nil
        guard isActive, let duration, duration > .zero else { return }
        let deadline = ContinuousClock.now + duration
        sleepDeadline = deadline
        sleepTask = Task { [weak self] in
            do { try await ContinuousClock().sleep(until: deadline) } catch { return }
            guard !Task.isCancelled, let self, self.sleepDeadline == deadline else { return }
            self.sleepDeadline = nil
            self.sleepTask = nil
            self.preview.stop()
            self.pause()
            self.releaseSession()
        }
    }

    func stop() {
        preview.stop()
        releasePlayback()
        source = nil
        state = .idle
        currentSegment = 0
        totalSegments = 0
        currentLocation = 0
    }

    /// 只接受同一本书的手动翻页，暂停或中断时不因导航回调自动出声。
    func pageTurn(to offset: Int, for target: SpeechSource) {
        guard location(for: target) != nil, !pauseWhenReady, !pausedByInterruption else { return }
        // TXT 仅上报主动翻页。EPUB 还会上报导航器校正，不让它覆盖暂停位置。
        guard state != .paused || target.format == .txt else { return }
        var location = offset
        if target.format == .epub {
            // EPUB 锚点位于元素原文起点，可能早于裁剪缩进后的首个朗读分段。
            // 向后找该元素的可读起点，并保存实际分段位置，避免恢复时退回上一段。
            guard offset >= 0 else { return }
            var index = segmentIndex(containing: offset) ?? 0
            if segments.indices.contains(index), segments[index].location < offset { index += 1 }
            guard segments.indices.contains(index) else { return }
            location = segments[index].location
        }
        jump(toOffset: location)
    }

    /// 用户手动翻页时，跳到新页对应的分段继续朗读。
    /// 已有分段时才生效；目标分段与当前相同则忽略。
    func jump(toOffset offset: Int) {
        guard isActive, let index = segmentIndex(containing: offset), index != currentSegment else { return }
        // 暂停翻页只改目标，等手动恢复再合成和写断点。
        if state == .paused {
            cancelSegment()
            releaseSession()
            currentSegment = index
            currentLocation = offset
            return
        }
        switchSegment(to: index, location: offset)
    }

    /// 只在松开分段滑块或点按上/下一段后调用。尚未成功起播的跳转不覆盖原断点。
    func jump(toSegment index: Int) {
        guard isActive, segments.indices.contains(index), index != currentSegment else { return }
        switchSegment(to: index, location: segments[index].location)
    }

    private func switchSegment(to index: Int, location: Int) {
        preview.stop()
        guard continuationKey() != nil else { return }
        let prepared = prefetch.flatMap { entry in
            entry.index == index && entry.voice == voice ? entry.task : nil
        }
        if prepared != nil { prefetch = nil }
        if state == .paused { pauseWhenReady = true }
        cancelSegment()
        // 仅复用已就绪的会话，不能把旧段在途的激活交给跳段目标。
        if !sessionReady { releaseSession() }
        currentSegment = index
        currentLocation = location
        enqueueSegment(index, reusing: prepared)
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

    private func saveProgress(segment: Int, location: Int) {
        guard let source else { return }
        SpeechProgress.save(for: source.bookID, segment: segment, location: location, pageIndex: source.pageIndex)
    }

    private func captureSessionKey() -> Bool {
        guard let key = loadKey(), !key.isEmpty else {
            failService(.missingKey)
            return false
        }
        sessionKey = key
        return true
    }

    private func continuationKey() -> String? {
        guard let key = sessionKey, !key.isEmpty else {
            fail("暂时无法读取 Fish Audio API Key，请稍后重试或前往「设置」检查。", title: "无法读取 API Key", settings: true)
            return nil
        }
        return key
    }

    private func cancelSegment() {
        loadTask?.cancel()
        loadTask = nil
        synthesisTask?.cancel()
        synthesisTask = nil
        discardPrefetch()
        player?.delegate = nil
        player?.stop()
        player = nil
    }

    /// 断点在真正起播或成功播完一段时写入，停止时不能拿加载中的目标覆盖它。
    private func releasePlayback() {
        sessionKey = nil
        setSleepTimer(after: nil)
        cancelSegment()
        segments = []
        epubAnchors = []
        pauseWhenReady = false
        pausedByInterruption = false
        UIApplication.shared.isIdleTimerDisabled = false
        releaseSession()
    }

    private func releaseSession() {
        guard let sessionID else { return }
        self.sessionID = nil
        sessionReady = false
        Task { [session] in await session.release(sessionID) }
    }

    private func failService(_ error: FishAudioError) {
        let title: String
        switch error {
        case .missingKey: title = "未填写 API Key"
        case .invalidKey: title = "API Key 无效"
        case .missingScope: title = "缺少朗读权限"
        case .insufficientCredit: title = "额度不足"
        case .timedOut: title = "语音服务响应超时"
        case .rateLimited: title = "请求过于频繁"
        case .server: title = "语音服务不可用"
        case .emptyAudio: title = "未收到音频"
        case .transport:
            fail("无法连接语音服务，请检查网络后重试。", title: "连接失败")
            return
        }
        fail(error.localizedDescription, title: title,
             settings: [.missingKey, .invalidKey, .missingScope, .insufficientCredit].contains(error))
    }

    private func fail(_ message: String, title: String = "朗读失败", settings: Bool = false) {
        failureTitle = title
        failureNeedsSettings = settings
        releasePlayback()
        state = .failed(message)
    }

    private func discardPrefetch() {
        prefetch?.task.cancel()
        prefetch = nil
    }

    private func synthesize(_ index: Int, voice: String) -> Task<Data, Error> {
        let key = sessionKey
        let text = segments[index].text
        return Task { [client] in
            try Task.checkCancellation()
            guard let key, !key.isEmpty else { throw FishAudioError.missingKey }
            return try await client.synthesize(text: text, apiKey: key, voiceID: voice, model: FishAudioClient.defaultModel)
        }
    }

    private func enqueueSegment(_ index: Int, reusing prepared: Task<Data, Error>? = nil) {
        beginLoading(.synthesizing)
        // 先登记转交的句柄；即使加载任务还没开始，停止也能取消这条请求。
        synthesisTask = prepared
        loadTask = Task { [weak self] in
            await self?.playSegment(index, reusing: prepared)
        }
    }

    private func playSegment(_ index: Int, reusing prepared: Task<Data, Error>?) async {
        guard !Task.isCancelled else { return }
        guard segments.indices.contains(index) else {
            fail("没有可朗读的内容。")
            return
        }
        if currentSegment != index || currentLocation < segments[index].location {
            currentSegment = index
            currentLocation = segments[index].location
        }
        do {
            let data: Data
            if let prepared {
                do {
                    data = try await prepared.value
                } catch {
                    try Task.checkCancellation()
                    let retry = synthesize(index, voice: voice)
                    synthesisTask = retry
                    data = try await retry.value
                }
            } else {
                let request = synthesize(index, voice: voice)
                synthesisTask = request
                data = try await request.value
            }
            guard !Task.isCancelled else { return }
            synthesisTask = nil
            beginLoading(.preparing)
            let next: AVAudioPlayer
            do { next = try makePlayer(data) } catch {
                fail("朗读音频解码失败，请重试。", title: "音频解码失败")
                return
            }
            player = next
            next.delegate = self
            next.enableRate = true
            // 拿到可解码的数据后才占用音频会话，不在分段和首次合成期间压低其他音量。
            await play(next, resuming: false)
        } catch {
            // 仅主动取消的旧任务可以静默退出。请求本身也可能单独返回取消错误。
            guard !Task.isCancelled else { return }
            if let failure = error as? FishAudioError { failService(failure) }
            else { fail("未能生成语音，请稍后重试。", title: "语音生成失败") }
        }
    }

    /// 首播成功后才预取；恢复已有播放器无需再读取 Key。
    private func play(_ next: AVAudioPlayer, resuming: Bool) async {
        guard !Task.isCancelled else { return }
        if pauseWhenReady {
            pauseWhenReady = false
            state = .paused
            return
        }
        if !sessionReady {
            // 在挂起前登记归属，stop() 不必等待激活结果即可排队释放。
            let owner = sessionID ?? UUID()
            sessionID = owner
            do {
                try await session.activate(for: owner)
            } catch {
                guard !Task.isCancelled else { return }
                fail("无法启用音频播放，请稍后重试。")
                return
            }
            guard !Task.isCancelled, player === next else { return }
            sessionReady = true
        }
        next.rate = rate
        guard next.prepareToPlay(), next.play() else {
            fail(resuming ? "无法恢复播放。" : "无法开始播放，请稍后重试。")
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        state = .playing
        saveProgress(segment: currentSegment, location: currentLocation)
        if !resuming { prefetch(after: currentSegment) }
    }

    /// 播放当前段的同时预取下一段，减少段间等待。
    private func prefetch(after index: Int) {
        let next = index + 1
        guard next < segments.count else { return }
        discardPrefetch()
        prefetch = Prefetch(index: next, voice: voice, task: synthesize(next, voice: voice))
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            guard flag else {
                self.fail("朗读播放中断，请重试。")
                return
            }
            // 段尾同时暂停时保留播放器，不能推进或清除断点。
            guard self.state == .playing else { return }
            self.advanceAfterSegment()
        }
    }

    /// 时间轴只在本段已解码且可以操作时可用，不用字数估算剩余时间。
    var segmentTime: (elapsed: TimeInterval, duration: TimeInterval)? {
        guard state == .playing || state == .paused, let player,
              player.duration.isFinite, player.duration > 0 else { return nil }
        return (player.currentTime, player.duration)
    }

    func seek(to seconds: TimeInterval) {
        guard let time = segmentTime, seconds.isFinite else { return }
        if seconds >= time.duration {
            advanceAfterSegment()
        } else {
            player?.currentTime = max(0, seconds)
        }
    }

    func skipBackward() {
        if let time = segmentTime { seek(to: time.elapsed - 15) }
    }

    func skipForward() {
        if let time = segmentTime { seek(to: time.elapsed + 30) }
    }

    private func advanceAfterSegment() {
        let next = currentSegment + 1
        guard next < segments.count else {
            if let source { SpeechProgress.clear(for: source.bookID) }
            stop()
            return
        }
        // 自然播完或用户主动跳过本段后，即使下一段暂时无法合成，也应从未读段开始续读。
        saveProgress(segment: next, location: segments[next].location)
        switchSegment(to: next, location: segments[next].location)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            self.fail("朗读音频解码失败，请重试。", title: "音频解码失败")
        }
    }
}
