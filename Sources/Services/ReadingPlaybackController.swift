import Combine
import Foundation
import MediaPlayer

@MainActor
final class ReadingPlaybackController: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var isPaused = false
    @Published private(set) var activeSentenceID: UUID?
    @Published private(set) var rate: Float = 0.5
    @Published private(set) var errorMessage: String?

    var speedDescription: String {
        switch rate {
        case ..<0.47: "慢"
        case ..<0.57: "标准"
        case ..<0.65: "较快"
        default: "快"
        }
    }

    var onSentenceChange: ((Sentence) -> Void)?

    private let provider: any TTSProvider
    private var sentences: [Sentence] = []
    private var currentIndex = 0
    private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    private var nowPlayingTitle = ""
    private var nowPlayingAuthor = ""

    init(provider: any TTSProvider = AppleSystemTTSProvider()) {
        self.provider = provider
        provider.onDidFinish = { [weak self] in
            self?.advanceAfterCurrentSentence()
        }
        provider.onFailure = { [weak self] message in
            self?.isPlaying = false
            self?.isPaused = false
            self?.activeSentenceID = nil
            self?.errorMessage = message
        }
        provider.onInterruptionBegan = { [weak self] in
            guard let self, self.isPlaying else { return }
            self.isPlaying = false
            self.isPaused = true
        }
        provider.onInterruptionEnded = { [weak self] shouldResume in
            guard let self, self.isPaused else { return }
            guard shouldResume, self.provider.resume() else {
                self.isPlaying = false
                self.isPaused = true
                return
            }
            self.isPaused = false
            self.isPlaying = true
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
        stop()
        self.sentences = sentences
        guard !sentences.isEmpty else { return }
        errorMessage = nil
        currentIndex = sentenceID.flatMap { id in sentences.firstIndex(where: { $0.id == id }) } ?? 0
        isPaused = false
        speakCurrentSentence()
    }

    func pause() {
        provider.pause()
        isPlaying = false
        isPaused = true
        updateNowPlayingInfo()
    }

    func resume() {
        guard isPaused else { return }
        if provider.resume() {
            isPaused = false
            isPlaying = true
            updateNowPlayingInfo()
        }
    }

    func stop() {
        provider.stop()
        isPlaying = false
        isPaused = false
        activeSentenceID = nil
        errorMessage = nil
        updateNowPlayingInfo()
    }

    func setRate(_ value: Float) {
        rate = min(max(value, 0.4), 0.7)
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
                self.play(sentences: self.sentences, startingAt: self.activeSentenceID)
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
                self.togglePlayback(sentences: self.sentences, startingAt: self.activeSentenceID)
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

    func next() {
        guard !sentences.isEmpty else { return }
        provider.stop()
        currentIndex = min(currentIndex + 1, sentences.count - 1)
        isPaused = false
        speakCurrentSentence()
    }

    func previous() {
        guard !sentences.isEmpty else { return }
        provider.stop()
        currentIndex = max(currentIndex - 1, 0)
        isPaused = false
        speakCurrentSentence()
    }

    private func speakCurrentSentence() {
        guard sentences.indices.contains(currentIndex) else {
            stop()
            return
        }
        let sentence = sentences[currentIndex]
        activeSentenceID = sentence.id
        isPaused = false
        isPlaying = true
        updateNowPlayingInfo()
        onSentenceChange?(sentence)
        provider.speak(TTSRequest(
            sentenceID: sentence.id,
            text: sentence.originalText,
            languageCode: sentence.languageCode,
            rate: rate
        ))
    }

    private func advanceAfterCurrentSentence() {
        guard isPlaying else { return }
        guard currentIndex + 1 < sentences.count else {
            provider.stop()
            isPlaying = false
            isPaused = false
            activeSentenceID = nil
            updateNowPlayingInfo()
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
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
    }
}
