import XCTest

@testable import AIReader

@MainActor
final class PlaybackTransportTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "AIReaderTests.transport.\(UUID().uuidString)"
        return UserDefaults(suiteName: suiteName) ?? .standard
    }

    private func makeSentences(_ texts: [String]) -> [Sentence] {
        texts.enumerated().map { offset, text in
            Sentence(
                id: UUID(),
                orderIndex: offset,
                originalText: text,
                languageCode: "zh-CN",
                sourceLocator: "txt://paragraph/\(offset)",
                sourceUTF16Offset: 0,
                sourceUTF16Length: text.utf16.count,
                segmentationVersion: Sentence.segmentationVersion
            )
        }
    }

    private func makeController() -> (ReadingPlaybackController, FakeTransportProvider) {
        let provider = FakeTransportProvider()
        let controller = ReadingPlaybackController(
            provider: provider,
            preferencesStore: SpeechPreferencesStore(defaults: makeDefaults()),
            audioCache: AudioCache(
                rootDirectory: FileManager.default.temporaryDirectory
                    .appending(path: "transport-\(UUID().uuidString)"),
                totalBytes: 0
            )
        )
        return (controller, provider)
    }

    func testPlayStartsFromRequestedSentence() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["第一句。", "第二句。", "第三句。"])

        controller.play(sentences: sentences, startingAt: sentences[1].id)

        XCTAssertEqual(provider.requests.last?.text, "第二句。")
        XCTAssertEqual(controller.currentIndex, 1)
        XCTAssertTrue(controller.isPlaying)
    }

    func testReplayCurrentSpeaksTheSameSentenceAgain() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["第一句。", "第二句。"])

        controller.play(sentences: sentences, startingAt: sentences[1].id)
        controller.replayCurrent()

        XCTAssertEqual(provider.requests.count, 2)
        XCTAssertEqual(provider.requests.last?.text, "第二句。")
        XCTAssertEqual(controller.currentIndex, 1)
        XCTAssertTrue(controller.isPlaying)
    }

    func testReplayFromPausedStateRestartsSentence() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["第一句。"])

        controller.play(sentences: sentences)
        controller.pause()
        XCTAssertTrue(controller.isPaused)

        controller.replayCurrent()

        XCTAssertFalse(controller.isPaused)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(provider.requests.count, 2)
    }

    func testReplayingEmptyQueueDoesNothing() {
        let (controller, provider) = makeController()

        controller.replayCurrent()

        XCTAssertTrue(provider.requests.isEmpty)
        XCTAssertFalse(controller.isPlaying)
    }

    func testJumpingToAKnownSentenceSpeaksIt() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["甲。", "乙。", "丙。"])

        controller.play(sentences: sentences, jumpingTo: sentences[2].id)

        XCTAssertEqual(controller.currentIndex, 2)
        XCTAssertEqual(provider.requests.last?.text, "丙。")
    }

    func testJumpingToAnUnknownSentenceIsIgnored() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["甲。", "乙。"])

        controller.play(sentences: sentences, jumpingTo: UUID())

        XCTAssertTrue(provider.requests.isEmpty)
        XCTAssertFalse(controller.isPlaying)
    }

    func testReplayPassesEmptyCacheKeyWhenNothingCached() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["缓存句。"])

        controller.play(sentences: sentences)

        // 缓存关闭（预算 0）时不会带缓存的音频，必须现场合成。
        XCTAssertNil(provider.requests.last?.cachedAudioURL)
        XCTAssertFalse(controller.isCurrentSentenceCached())
    }
}

@MainActor
private final class FakeTransportProvider: TTSProvider {
    var onDidFinish: (() -> Void)?
    var onFailure: ((String) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEnded: ((Bool) -> Void)?

    private(set) var requests: [TTSRequest] = []

    func speak(_ request: TTSRequest) {
        requests.append(request)
    }

    func pause() {}
    func resume() -> Bool { true }
    func cancel() {}
    func stop() {}
}
