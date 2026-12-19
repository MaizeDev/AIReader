import Combine
import Foundation
import MediaPlayer

/// 逐句朗读控制器。
///
/// 负责句子队列、播放状态、锁屏媒体命令。与具体 TTS 引擎通过 `TTSProvider` 隔离。
@MainActor
final class ReadingPlaybackController: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var isPaused = false
    @Published private(set) var activeSentenceID: UUID?
    @Published private(set) var currentSentenceIsCached = false
    @Published private(set) var rate: Float
    @Published private(set) var errorMessage: String?
    /// 当前系统可用的声音。阅读页出现时扫描一次；增强音质下载完成后下次进入即可见。
    @Published private(set) var availableVoices: [SpeechVoice] = []
    @Published private(set) var activeBook: Book?
    @Published private(set) var documentIndex = DocumentIndex.empty
    @Published private(set) var readerTheme: ReaderTheme = .paper
    @Published private(set) var isReaderVisible = false

    /// 倍速显示。AVSpeechSynthesizer 的 0.5 是正常语速，对应 1.0x。
    var rateLabel: String {
        SpeechRate.label(rate)
    }

    /// 供 VoiceOver 朗读的速度描述。
    var speedDescription: String {
        switch rate {
        case ..<0.47: "0.8x 慢速"
        case ..<0.57: "1.0x 标准"
        case ..<0.65: "1.2x 较快"
        default: "1.4x 快速"
        }
    }

    private let listeningStore = ListeningProgressStore()
    var onSentenceChange: ((Sentence) -> Void)?
    var onPlaybackStateChange: (() -> Void)?

    private let provider: any TTSProvider
    private let preferencesStore: SpeechPreferencesStore
    /// 句子音频缓存。命中则直接播放已合成文件，离线也能复播。
    private let audioCache: AudioCache
    @Published private var preferences: SpeechPreferences
    private(set) var sentences: [Sentence] = []
    @Published private(set) var currentIndex = 0
    /// 本次进入阅读页时的起点，用于锁屏恢复。
    private var sessionStartSentenceID: UUID?
    private var activePlaybackID: UUID?
    /// 只有被系统中断的那次播放可以自动恢复，普通暂停不授予恢复资格。
    private var interruptedPlaybackID: UUID?
    private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    private var nowPlayingTitle = ""
    private var nowPlayingAuthor = ""

    init(
        provider: any TTSProvider = AppleSystemTTSProvider(),
        preferencesStore: SpeechPreferencesStore = SpeechPreferencesStore(),
        voices: [SpeechVoice] = [],
        audioCache: AudioCache = AudioCache()
    ) {
        self.provider = provider
        self.preferencesStore = preferencesStore
        self.audioCache = audioCache
        let preferences = preferencesStore.load()
        self.preferences = preferences
        self.rate = preferences.rate
        self.availableVoices = voices
        provider.onDidFinish = { [weak self] playbackID in
            guard let self, self.activePlaybackID == playbackID else { return }
            self.advanceAfterCurrentSentence()
        }
        provider.onFailure = { [weak self] message in
            guard let self else { return }
            self.isPlaying = false
            self.isPaused = false
            self.activeSentenceID = nil
            self.activePlaybackID = nil
            self.interruptedPlaybackID = nil
            self.currentSentenceIsCached = false
            self.errorMessage = message
            self.updateNowPlayingInfo()
            self.onPlaybackStateChange?()
        }
        provider.onCachedAudioFailure = { [weak self] request in
            guard let self,
                  self.activeSentenceID == request.sentenceID,
                  self.sentences.indices.contains(self.currentIndex),
                  self.sentences[self.currentIndex].id == request.sentenceID else { return }
            // 用失败播放时的原始请求构造键，避免速率/声音设置变化时删错缓存项。
            self.audioCache.remove(for: self.cacheKey(for: request))
            self.currentSentenceIsCached = false
        }
        provider.onInterruptionBegan = { [weak self] in
            guard let self, self.isPlaying, let playbackID = self.activePlaybackID else { return }
            self.interruptedPlaybackID = playbackID
            self.isPlaying = false
            self.isPaused = true
            self.updateNowPlayingInfo()
            self.onPlaybackStateChange?()
        }
        provider.onOutputRouteDisconnected = { [weak self] in
            self?.pause()
        }
        provider.onInterruptionEnded = { [weak self] shouldResume in
            guard let self, let interruptedID = self.interruptedPlaybackID else { return }
            self.interruptedPlaybackID = nil
            guard shouldResume, interruptedID == self.activePlaybackID else { return }
            self.resume()
        }
    }

    /// 将当前阅读上下文附着到 App 级播放器，供离开阅读页后的书架控制与播放详情使用。
    func setReaderVisible(_ visible: Bool) {
        isReaderVisible = visible
    }

    func ownsPlaybackContext(for bookID: UUID) -> Bool {
        activeBook?.id == bookID
    }

    enum ReaderTransportAction { case pause, resume }

    func readerTransportAction(for bookID: UUID) -> ReaderTransportAction? {
        guard ownsPlaybackContext(for: bookID) else { return nil }
        if isPlaying { return .pause }
        if isPaused { return .resume }
        return nil
    }

    func performReaderTransport(_ action: ReaderTransportAction, for bookID: UUID) {
        guard readerTransportAction(for: bookID) == action else { return }
        switch action {
        case .pause: pause()
        case .resume: resume()
        }
    }

    func setPlaybackContext(book: Book, index: DocumentIndex, theme: ReaderTheme, replacingCurrent: Bool = false) {
        guard replacingCurrent || (!isPlaying && !isPaused) || activeBook?.id == book.id || sentences.isEmpty else { return }
        activeBook = book
        documentIndex = index
        readerTheme = theme
        activateRemoteControls(title: book.displayTitle, author: book.displayAuthor)
    }

    func startPlayback(book: Book, index: DocumentIndex, theme: ReaderTheme, startingAt sentenceID: UUID?) {
        guard !index.isEmpty, index.document?.bookID == book.id else { return }
        if book.format == .pdf {
            guard let sentenceID, index.location(of: sentenceID) != nil else { return }
        }
        setPlaybackContext(book: book, index: index, theme: theme, replacingCurrent: true)
        play(sentences: index.sentences, startingAt: sentenceID)
    }

    /// 浏览另一本书不会接管队列；只有明确按下播放时才切换书籍。
    func togglePlayback(book: Book, index: DocumentIndex, theme: ReaderTheme, startingAt sentenceID: UUID?) {
        if ownsPlaybackContext(for: book.id), isPlaying || isPaused {
            togglePlayback(sentences: sentences, startingAt: sentenceID)
        } else {
            startPlayback(book: book, index: index, theme: theme, startingAt: sentenceID)
        }
    }

    func togglePlayback(sentences: [Sentence], startingAt sentenceID: UUID?) {
        if isPlaying {
            pause()
        } else if isPaused {
            resume()
        } else {
            play(sentences: sentences, startingAt: sentenceID)
        }
    }

    func play(sentences: [Sentence], startingAt sentenceID: UUID? = nil) {
        guard !sentences.isEmpty else { return }
        provider.cancel()
        self.sentences = sentences
        errorMessage = nil
        currentIndex = sentenceID.flatMap { id in sentences.firstIndex(where: { $0.id == id }) } ?? 0
        sessionStartSentenceID = sentenceID
        isPaused = false
        speakCurrentSentence()
    }

    func pause() {
        // 中断期间已是暂停态，耳机断开或用户主动暂停仍须取消自动恢复。
        interruptedPlaybackID = nil
        guard isPlaying else { return }
        provider.pause()
        isPlaying = false
        isPaused = true
        updateNowPlayingInfo()
        onPlaybackStateChange?()
    }

    func resume() {
        guard isPaused else { return }
        interruptedPlaybackID = nil
        if provider.resume() {
            isPaused = false
            isPlaying = true
            updateNowPlayingInfo()
            onPlaybackStateChange?()
        } else {
            restartCurrentSentenceAfterResumeFailure()
        }
    }

    /// 引擎可能已丢失暂停中的 utterance/player；恢复失败时重新合成当前句，避免卡死。
    private func restartCurrentSentenceAfterResumeFailure() {
        provider.cancel()
        isPaused = false
        isPlaying = false
        speakCurrentSentence()
    }

    func stop() {
        interruptedPlaybackID = nil
        provider.stop()
        isPlaying = false
        isPaused = false
        activeSentenceID = nil
        activePlaybackID = nil
        currentSentenceIsCached = false
        sentences = []
        currentIndex = 0
        sessionStartSentenceID = nil
        deactivateRemoteControls()
        activeBook = nil
        documentIndex = .empty
        errorMessage = nil
        updateNowPlayingInfo()
        onPlaybackStateChange?()
    }

    func setRate(_ value: Float) {
        let clamped = SpeechRate.clamped(value)
        guard clamped != rate else { return }
        rate = clamped
        preferences.setRate(clamped)
        preferencesStore.save(preferences)
    }

    // MARK: - 声音选择

    /// 扫描系统声音。只在阅读页出现时调用，避免每次朗读都枚举。
    ///
    /// 枚举放到后台任务：首次访问语音资源可能较慢，不能挡住阅读页首帧。
    /// 扫描失败或返回空（系统还没装任何增强声音）时保留已有列表。
    func reloadVoices() async {
        let scanned = await SystemSpeechVoiceService.installedVoicesInBackground()
        availableVoices = SpeechVoiceCatalog.merging(scanned, into: availableVoices)
    }

    /// 某种语言可选的声音，已按音质与名称排序。
    func voices(for languagePrefix: String) -> [SpeechVoice] {
        SpeechVoiceCatalog.voices(matching: languagePrefix, in: availableVoices)
    }

    /// 某个引擎下、某种语言可选的声音。
    func voices(for languagePrefix: String, engine: SpeechEngine) -> [SpeechVoice] {
        SpeechVoiceCatalog.voices(for: engine, matching: languagePrefix, in: availableVoices)
    }

    /// 是否没有明确选择声音（交给系统按语言挑）。
    func isUsingDefaultVoice(for languagePrefix: String) -> Bool {
        preferences.voiceIdentifier(for: languagePrefix) == nil
    }

    /// 某种语言当前实际会使用的声音（用户选择 → 该语言最高音质）。
    func selectedVoice(for languagePrefix: String) -> SpeechVoice? {
        SpeechVoiceCatalog.resolvedVoice(
            for: languagePrefix,
            storedIdentifier: preferences.voiceIdentifier(for: languagePrefix),
            in: availableVoices
        )
    }

    func isVoiceSelected(_ voice: SpeechVoice) -> Bool {
        selectedVoice(for: voice.languagePrefix)?.id == voice.id
    }

    /// 选中某个声音；传 nil 恢复该语言默认声音。下一句开始生效。
    func selectVoice(identifier: String?, for languagePrefix: String) {
        preferences.setVoiceIdentifier(identifier, for: languagePrefix)
        preferencesStore.save(preferences)
    }

    /// 从当前句重新朗读（用于"没听清，重来这一句"）。暂停状态下也会重新开始。
    func replayCurrent() {
        guard !sentences.isEmpty, sentences.indices.contains(currentIndex) else { return }
        provider.cancel()
        isPaused = false
        speakCurrentSentence()
    }

    /// 跳到指定句子并立即朗读。只接受本队列里的句子，未知 ID 忽略。
    func play(sentences: [Sentence], jumpingTo sentenceID: UUID) {
        guard let index = sentences.firstIndex(where: { $0.id == sentenceID }) else { return }
        provider.cancel()
        self.sentences = sentences
        errorMessage = nil
        currentIndex = index
        sessionStartSentenceID = sentenceID
        isPaused = false
        speakCurrentSentence()
    }

    /// 上一句/下一句只取消当前发音，不关闭音频会话，避免句间出现空档并反复打断其他 App。
    func next() {
        guard !sentences.isEmpty else { return }
        provider.cancel()
        currentIndex = min(currentIndex + 1, sentences.count - 1)
        isPaused = false
        speakCurrentSentence()
    }

    func previous() {
        guard !sentences.isEmpty else { return }
        provider.cancel()
        currentIndex = max(currentIndex - 1, 0)
        isPaused = false
        speakCurrentSentence()
    }

    func activateRemoteControls(title: String, author: String) {
        nowPlayingTitle = title
        nowPlayingAuthor = author
        guard remoteCommandTargets.isEmpty else {
            updateNowPlayingInfo()
            return
        }

        let center = MPRemoteCommandCenter.shared()
        let playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.sentences.isEmpty else { return }
                if self.isPaused {
                    self.resume()
                } else if !self.isPlaying {
                    self.play(sentences: self.sentences, startingAt: self.activeSentenceID ?? self.sessionStartSentenceID)
                }
            }
            return .success
        }
        center.playCommand.isEnabled = true
        remoteCommandTargets.append((center.playCommand, playTarget))

        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }
        center.pauseCommand.isEnabled = true
        remoteCommandTargets.append((center.pauseCommand, pauseTarget))

        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.togglePlayback(sentences: self.sentences, startingAt: self.activeSentenceID ?? self.sessionStartSentenceID)
            }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        remoteCommandTargets.append((center.togglePlayPauseCommand, toggleTarget))

        let nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.next() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        remoteCommandTargets.append((center.nextTrackCommand, nextTarget))

        let previousTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.previous() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        remoteCommandTargets.append((center.previousTrackCommand, previousTarget))
        updateNowPlayingInfo()
    }

    func deactivateRemoteControls() {
        for (command, target) in remoteCommandTargets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        remoteCommandTargets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func speakCurrentSentence() {
        guard sentences.indices.contains(currentIndex) else {
            stop()
            return
        }
        let sentence = sentences[currentIndex]
        var request = TTSRequest(
            sentenceID: sentence.id,
            text: sentence.originalText,
            languageCode: sentence.languageCode,
            rate: rate,
            voiceIdentifier: voiceIdentifier(for: sentence.languageCode)
        )
        interruptedPlaybackID = nil
        activePlaybackID = request.playbackID
        // 准备失败会同步触发 onFailure 并清除请求身份；此时不能发声、写续听或触发跟随。
        provider.prepareForPlayback()
        guard activePlaybackID == request.playbackID else { return }

        request.cachedAudioURL = audioCache.existingAudioURL(for: cacheKey(for: request))
        currentSentenceIsCached = request.cachedAudioURL != nil
        if errorMessage != nil { errorMessage = nil }
        activeSentenceID = sentence.id
        isPaused = false
        isPlaying = true
        updateNowPlayingInfo()
        if let book = activeBook, documentIndex.document?.bookID == book.id,
           documentIndex.location(of: sentence.id) != nil {
            do {
                try listeningStore.record(sentence, for: book)
            } catch {
                errorMessage = ListeningProgressStore.failureMessage
            }
        }
        onSentenceChange?(sentence)
        onPlaybackStateChange?()
        // 回调可能同步暂停或换句，不再向引擎发送已失效的请求。
        guard isPlaying, activePlaybackID == request.playbackID else { return }
        provider.speak(request)
    }

    /// 一句的音频缓存键。与「实际送进引擎的文本、引擎版本、声音、语言、语速」严格对应。
    func cacheKey(for request: TTSRequest) -> AudioCacheKey {
        AudioCacheKey(
            request: request,
            providerID: AppleSystemTTSProvider.providerID,
            providerVersion: AppleSystemTTSProvider.providerVersion,
            resolvedVoiceIdentifier: request.voiceIdentifier
        )
    }

    /// 当前句缓存状态在起播时读取一次并发布；供视图读取，不执行磁盘 I/O。
    func isCurrentSentenceCached() -> Bool {
        currentSentenceIsCached
    }

    /// 句子的朗读声音：用户为这门语言选的声音；声音列表还没扫描时直接交给系统按 identifier 解析。
    private func voiceIdentifier(for languageCode: String) -> String? {
        let stored = preferences.voiceIdentifier(for: languageCode)
        guard !availableVoices.isEmpty else { return stored }
        return SpeechVoiceCatalog.resolvedVoice(
            for: languageCode,
            storedIdentifier: stored,
            in: availableVoices
        )?.id
    }

    private func advanceAfterCurrentSentence() {
        guard isPlaying else { return }
        guard currentIndex + 1 < sentences.count else {
            activePlaybackID = nil
            interruptedPlaybackID = nil
            provider.stop()
            isPlaying = false
            isPaused = false
            activeSentenceID = nil
            currentSentenceIsCached = false
            updateNowPlayingInfo()
            onPlaybackStateChange?()
            return
        }
        currentIndex += 1
        speakCurrentSentence()
    }

    private func updateNowPlayingInfo() {
        guard !remoteCommandTargets.isEmpty else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: nowPlayingTitle,
            MPMediaItemPropertyArtist: nowPlayingAuthor.isEmpty ? "AI Reader" : nowPlayingAuthor,
            MPMediaItemPropertyAlbumTitle: "正在朗读",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
    }
}
