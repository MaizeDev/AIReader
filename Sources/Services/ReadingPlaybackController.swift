import Combine
import Foundation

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
    }

    func resume() {
        guard isPaused else { return }
        if provider.resume() {
            isPaused = false
            isPlaying = true
        }
    }

    func stop() {
        provider.stop()
        isPlaying = false
        isPaused = false
        activeSentenceID = nil
        errorMessage = nil
    }

    func setRate(_ value: Float) {
        rate = min(max(value, 0.4), 0.7)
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
            return
        }
        currentIndex += 1
        speakCurrentSentence()
    }
}
