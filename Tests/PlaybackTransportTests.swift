import SwiftData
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

    private func makeIndex(_ book: Book) -> DocumentIndex {
        let chapter = SourceChapter(title: book.title, locator: nil, paragraphs: [
            SourceTextBlock(text: "第一句。第二句。", locator: SourceLocator.txtParagraph(0))
        ])
        return DocumentIndex(document: SentenceSegmentationService().makeDocument(bookID: book.id, chapters: [chapter]))
    }

    func testReaderTransportIgnoresAnotherBookAndOutdatedMenuActions() {
        let (controller, provider) = makeController()
        defer { controller.stop() }
        let a = Book(title: "甲", format: .txt, storedFileName: "a.txt")
        let b = Book(title: "乙", format: .txt, storedFileName: "b.txt")
        controller.startPlayback(book: a, index: makeIndex(a), theme: .paper, startingAt: nil)
        XCTAssertEqual(controller.readerTransportAction(for: a.id), .pause)
        XCTAssertNil(controller.readerTransportAction(for: b.id))
        controller.performReaderTransport(.pause, for: b.id)
        XCTAssertTrue(controller.isPlaying)
        controller.performReaderTransport(.pause, for: a.id)
        XCTAssertEqual(controller.readerTransportAction(for: a.id), .resume)
        XCTAssertNil(controller.readerTransportAction(for: b.id))
        controller.performReaderTransport(.pause, for: a.id)
        XCTAssertTrue(controller.isPaused)
        controller.startPlayback(book: b, index: makeIndex(b), theme: .paper, startingAt: nil)
        controller.pause()
        controller.performReaderTransport(.resume, for: a.id)
        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.resumeCount, 0)
        controller.performReaderTransport(.resume, for: b.id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(provider.resumeCount, 1)
    }

    func testUnreadablePDFPageDoesNotReplaceExistingPlayback() throws {
        let (controller, provider) = makeController()
        defer { controller.stop() }
        let book = Book(title: "混排", format: .pdf, storedFileName: "sample.pdf")
        let blocks = [0, 2].map {
            SourceTextBlock(text: "第\($0)页。", locator: SourceLocator.pdfParagraph(page: $0, paragraph: 0))
        }
        let document = SentenceSegmentationService().makeDocument(bookID: book.id, chapters: [
            SourceChapter(title: book.title, locator: nil, paragraphs: blocks)
        ])
        let index = DocumentIndex(document: document)
        let last = try XCTUnwrap(index.firstSentenceIDByPDFPage[2])
        XCTAssertEqual(index.nextReadablePDFPage(after: 1), 2)
        XCTAssertNil(index.nextReadablePDFPage(after: 3))
        XCTAssertNil(DocumentIndex.empty.nextReadablePDFPage(after: 0))
        controller.startPlayback(book: book, index: index, theme: .original, startingAt: last)
        for id in [index.firstSentenceIDByPDFPage[1], index.firstSentenceIDByPDFPage[3], UUID()] {
            controller.startPlayback(book: book, index: index, theme: .original, startingAt: id)
            XCTAssertEqual(controller.activeSentenceID, last)
        }
        controller.startPlayback(book: book, index: .empty, theme: .original, startingAt: nil)
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testListeningLocationSurvivesReaderExitPauseAndBookSwitch() throws {
        let container = try ModelContainer(for: Book.self, ReadingProgress.self, ListeningProgress.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let shared = container.mainContext
        let first = Book(title: "甲", format: .txt, storedFileName: "a.txt")
        let second = Book(title: "乙", format: .txt, storedFileName: "b.txt")
        shared.insert(first)
        shared.insert(second)
        shared.insert(ReadingProgress(bookID: first.id, txtParagraphIndex: 42))
        try shared.save()
        let (controller, provider) = makeController()
        defer { controller.stop() }
        let index = makeIndex(first)
        controller.startPlayback(book: first, index: index, theme: .original, startingAt: nil)
        controller.onSentenceChange = nil
        controller.setReaderVisible(false)
        var reader = ReadingProgressWriter()
        reader.prepare(bookID: second.id, in: shared)
        reader.pending = ProgressCheckpoint(txtParagraphIndex: 9)
        reader.flush()
        provider.finish(playbackID: try XCTUnwrap(provider.requests.last?.playbackID))
        controller.pause()
        let reopened = ModelContext(container)
        let rows = try reopened.fetch(FetchDescriptor<ListeningProgress>())
        XCTAssertEqual(rows.first?.sentenceID, index.sentences.last?.id)
        XCTAssertEqual(rows.first?.sourceLocator, index.sentences.last?.sourceLocator)
        let read = try reopened.fetch(FetchDescriptor<ReadingProgress>())
        XCTAssertEqual(read.first { $0.bookID == first.id }?.txtParagraphIndex, 42)
        XCTAssertEqual(read.first { $0.bookID == second.id }?.txtParagraphIndex, 9)
        let (restored, _) = makeController()
        defer { restored.stop() }
        let resumeID = try XCTUnwrap(rows.first?.resumeID(in: index))
        restored.togglePlayback(book: first, index: index, theme: .original, startingAt: resumeID)
        XCTAssertEqual(restored.activeSentenceID, index.sentences.last?.id)
        controller.startPlayback(book: second, index: makeIndex(second), theme: .original, startingAt: nil)
        let verification = ModelContext(container)
        let positions = try verification.fetch(FetchDescriptor<ListeningProgress>())
        XCTAssertEqual(positions.count, 2)
        XCTAssertEqual(positions.first { $0.bookID == first.id }?.sentenceID, index.sentences.last?.id)
        XCTAssertEqual(positions.first { $0.bookID == second.id }?.sentenceID, controller.activeSentenceID)
    }

    func testShelfTogglePausesAndContinuesWithoutRestarting() {
        let (controller, provider) = makeController()
        let book = Book(title: "甲", format: .txt, storedFileName: "a.txt")
        let index = makeIndex(book)
        defer { controller.stop() }
        controller.startPlayback(book: book, index: index, theme: .original, startingAt: index.sentences.last?.id)
        controller.setReaderVisible(false)
        controller.togglePlayback(book: book, index: index, theme: .original, startingAt: nil)
        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.pauseCount, 1)
        controller.togglePlayback(book: book, index: index, theme: .original, startingAt: nil)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(controller.currentIndex, 1)
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testSwitchBookRequiresPreparedMatchingIndexAndReplacesPausedQueue() {
        let (controller, provider) = makeController()
        let first = Book(title: "甲", format: .txt, storedFileName: "a.txt")
        let second = Book(title: "乙", format: .txt, storedFileName: "b.txt")
        let index = makeIndex(second)
        controller.startPlayback(book: first, index: makeIndex(first), theme: .original, startingAt: nil)
        controller.pause()
        for invalid in [DocumentIndex.empty, makeIndex(first)] {
            controller.togglePlayback(book: second, index: invalid, theme: .quiet, startingAt: nil)
            XCTAssertTrue(controller.isPaused)
            XCTAssertEqual(controller.activeBook?.id, first.id)
        }
        controller.togglePlayback(book: second, index: index, theme: .quiet, startingAt: index.sentences.last?.id)
        XCTAssertEqual(controller.activeBook?.id, second.id)
        XCTAssertEqual(provider.requests.last?.sentenceID, index.sentences.last?.id)
        XCTAssertTrue(controller.isPlaying)
        controller.stop()
        controller.next()
        controller.replayCurrent()
        XCTAssertTrue(controller.sentences.isEmpty)
        XCTAssertEqual(provider.requests.count, 2)
    }

    func testPlayStartsFromRequestedSentence() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["第一句。", "第二句。", "第三句。"])

        controller.play(sentences: sentences, startingAt: sentences[1].id)

        XCTAssertEqual(provider.requests.last?.text, "第二句。")
        XCTAssertEqual(controller.currentIndex, 1)
        XCTAssertTrue(controller.isPlaying)
    }

    func testPauseWhileIdleDoesNotCreatePausedState() {
        let (controller, provider) = makeController()
        var changes = 0
        controller.onPlaybackStateChange = { changes += 1 }

        controller.pause()
        controller.resume()

        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
        XCTAssertEqual(provider.pauseCount, 0)
        XCTAssertEqual(changes, 0)
        XCTAssertTrue(provider.requests.isEmpty)
    }

    func testPauseAfterStopDoesNotResumeOldQueue() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["停止后不要重播。 "]))
        controller.stop()

        controller.pause()
        controller.resume()

        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
        XCTAssertEqual(provider.pauseCount, 0)
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testPauseAfterQueueFinishesDoesNotCreatePausedState() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["最后一句。 "]))
        provider.finish(playbackID: provider.requests[0].playbackID)

        controller.pause()

        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
        XCTAssertEqual(provider.pauseCount, 0)
    }

    func testRepeatedPauseOnlyPausesActivePlaybackOnce() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["正在朗读。 "]))
        var changes = 0
        controller.onPlaybackStateChange = { changes += 1 }

        controller.pause()
        controller.pause()

        XCTAssertFalse(controller.isPlaying)
        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.pauseCount, 1)
        XCTAssertEqual(changes, 1)
    }

    func testPlaybackSurvivesReaderBecomingHidden() {
        let (controller, provider) = makeController()
        let book = Book(
            title: "背景播放测试",
            format: .txt,
            storedFileName: "background.txt"
        )
        let sentences = makeSentences(["离开阅读页后仍在朗读。", "下一句。"])
        let index = DocumentIndex(document: PublicationDocument(
            bookID: book.id,
            chapters: []
        ))
        controller.setPlaybackContext(book: book, index: index, theme: .original, replacingCurrent: true)
        controller.setReaderVisible(true)
        controller.play(sentences: sentences)

        controller.setReaderVisible(false)

        XCTAssertFalse(controller.isReaderVisible)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(controller.activeBook?.id, book.id)
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testPlaybackContextDoesNotReplaceBookWhileSpeaking() {
        let (controller, _) = makeController()
        let firstBook = Book(title: "当前书", format: .txt, storedFileName: "first.txt")
        let nextBook = Book(title: "另一书", format: .txt, storedFileName: "next.txt")
        let sentences = makeSentences(["朗读中。"])
        let firstIndex = DocumentIndex(document: PublicationDocument(bookID: firstBook.id, chapters: []))
        let nextIndex = DocumentIndex(document: PublicationDocument(bookID: nextBook.id, chapters: []))
        controller.setPlaybackContext(book: firstBook, index: firstIndex, theme: .original, replacingCurrent: true)
        controller.play(sentences: sentences)

        controller.setPlaybackContext(book: nextBook, index: nextIndex, theme: .quiet)

        XCTAssertEqual(controller.activeBook?.id, firstBook.id)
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

    /// 音频会话准备必须发生在每次起播之前，否则首句会在会话未激活时开始朗读并直接失败。
    func testEverySpeakIsPrecededBySessionPreparation() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["第一句。", "第二句。"])

        controller.play(sentences: sentences, startingAt: sentences[0].id)
        controller.next()

        XCTAssertEqual(provider.requests.count, 2)
        XCTAssertEqual(provider.prepareCount, provider.requests.count)
    }

    func testPreparationFailureDoesNotStartPlaybackOrNotifyReader() {
        let (controller, provider) = makeController()
        var changes: [UUID] = []
        controller.onSentenceChange = { changes.append($0.id) }
        provider.preparationError = "音频会话不可用"
        let sentences = makeSentences(["首句。"])

        controller.play(sentences: sentences)

        XCTAssertEqual(provider.prepareCount, 1)
        XCTAssertTrue(provider.requests.isEmpty)
        XCTAssertTrue(changes.isEmpty)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
        XCTAssertFalse(controller.currentSentenceIsCached)
        XCTAssertNil(controller.activeSentenceID)
        XCTAssertEqual(controller.errorMessage, "音频会话不可用")

        provider.preparationError = nil
        controller.replayCurrent()
        XCTAssertNil(controller.errorMessage)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(provider.requests.map(\.sentenceID), [sentences[0].id])
        XCTAssertEqual(changes, [sentences[0].id])
    }

    func testFailedPreparationOnAdvancePreservesLastListeningPosition() throws {
        let container = try ModelContainer(for: Book.self, ListeningProgress.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let book = Book(title: "续听", format: .txt, storedFileName: "listen.txt")
        container.mainContext.insert(book)
        try container.mainContext.save()
        let (controller, provider) = makeController()
        defer { controller.stop() }
        let index = makeIndex(book)
        var changes: [UUID] = []
        controller.onSentenceChange = { changes.append($0.id) }
        controller.startPlayback(book: book, index: index, theme: .paper, startingAt: nil)
        let first = try XCTUnwrap(provider.requests.first)
        provider.preparationError = "第二句准备失败"

        provider.finish(playbackID: first.playbackID)

        XCTAssertEqual(provider.prepareCount, 2)
        XCTAssertEqual(provider.requests.count, 1)
        XCTAssertEqual(changes, [first.sentenceID])
        XCTAssertFalse(controller.isPlaying)
        XCTAssertNil(controller.activeSentenceID)
        XCTAssertEqual(controller.errorMessage, "第二句准备失败")
        let positions = try ModelContext(container).fetch(FetchDescriptor<ListeningProgress>())
        XCTAssertEqual(positions.map(\.sentenceID), [first.sentenceID])
    }

    func testRouteDisconnectDuringInterruptionBlocksAutomaticResumeAndReplay() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["耳机中断。"]))
        provider.resumeResult = false
        provider.onInterruptionBegan?()
        provider.onOutputRouteDisconnected?()
        provider.onInterruptionEnded?(true)

        XCTAssertTrue(controller.isPaused)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(provider.resumeCount, 0)
        XCTAssertEqual(provider.requests.count, 1)

        provider.resumeResult = true
        controller.resume()
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(provider.resumeCount, 1)
    }

    func testRouteDisconnectDuringSentenceNotificationBlocksPendingSpeech() {
        let (controller, provider) = makeController()
        controller.onSentenceChange = { _ in provider.onOutputRouteDisconnected?() }

        controller.play(sentences: makeSentences(["发出请求前已断连。"]))

        XCTAssertTrue(controller.isPaused)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertTrue(provider.requests.isEmpty)
    }

    func testInterruptionResumesOriginalRequestOnlyOnce() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["被中断的句子。", "下一句。"])
        controller.play(sentences: sentences)
        provider.onInterruptionBegan?()
        XCTAssertTrue(controller.isPaused)
        provider.onInterruptionEnded?(true)

        XCTAssertTrue(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
        XCTAssertEqual(controller.activeSentenceID, sentences[0].id)
        XCTAssertEqual(provider.resumeCount, 1)
        XCTAssertEqual(provider.requests.count, 1)

        controller.pause()
        provider.onInterruptionEnded?(true)
        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.resumeCount, 1)
    }

    func testExplicitPauseDuringInterruptionCancelsAutomaticResume() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["保持暂停。"]))
        provider.onInterruptionBegan?()
        controller.pause()
        provider.onInterruptionEnded?(true)

        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.resumeCount, 0)
    }

    func testOldInterruptionDoesNotResumeAnotherBook() {
        let (controller, provider) = makeController()
        defer { controller.stop() }
        let first = Book(title: "甲", format: .txt, storedFileName: "a.txt")
        let second = Book(title: "乙", format: .txt, storedFileName: "b.txt")
        controller.startPlayback(book: first, index: makeIndex(first), theme: .paper, startingAt: nil)
        provider.onInterruptionBegan?()
        controller.startPlayback(book: second, index: makeIndex(second), theme: .paper, startingAt: nil)
        controller.pause()
        provider.onInterruptionEnded?(true)

        XCTAssertEqual(controller.activeBook?.id, second.id)
        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.resumeCount, 0)
        XCTAssertEqual(provider.requests.count, 2)
    }

    func testNegativeRecommendationConsumesInterruption() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["中断结束。"]))
        provider.onInterruptionBegan?()
        provider.onInterruptionEnded?(false)
        provider.onInterruptionEnded?(true)

        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.resumeCount, 0)
    }

    func testFailedPreparationWhenRestartingAfterInterruptionStaysStopped() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["恢复失败。"]))
        provider.onInterruptionBegan?()
        provider.resumeResult = false
        provider.preparationError = "无法重新准备"
        provider.onInterruptionEnded?(true)

        XCTAssertEqual(provider.resumeCount, 1)
        XCTAssertEqual(provider.prepareCount, 2)
        XCTAssertEqual(provider.requests.count, 1)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
        XCTAssertEqual(controller.errorMessage, "无法重新准备")
    }

    func testResumeFailureRestartsCurrentSentenceInsteadOfStayingPaused() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["当前句。", "下一句。"])
        controller.play(sentences: sentences)
        controller.pause()
        provider.resumeResult = false

        controller.resume()

        XCTAssertEqual(provider.requests.count, 2)
        XCTAssertEqual(provider.requests.last?.sentenceID, sentences[0].id)
        XCTAssertFalse(controller.isPaused)
        XCTAssertTrue(controller.isPlaying)
    }

    func testInterruptionResumeFailureRestartsCurrentSentence() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["中断恢复句。", "下一句。"])
        controller.play(sentences: sentences)
        provider.onInterruptionBegan?()
        provider.resumeResult = false

        provider.onInterruptionEnded?(true)

        XCTAssertEqual(provider.requests.count, 2)
        XCTAssertEqual(provider.requests.last?.sentenceID, sentences[0].id)
        XCTAssertFalse(controller.isPaused)
        XCTAssertTrue(controller.isPlaying)
    }

    func testLateFinishFromSkippedUtteranceDoesNotAdvanceAgain() {
        let (controller, provider) = makeController()
        let sentences = makeSentences(["第一句。", "第二句。", "第三句。"])
        controller.play(sentences: sentences)
        let firstPlaybackID = provider.requests[0].playbackID

        controller.next()
        XCTAssertEqual(controller.currentIndex, 1)
        let secondPlaybackID = provider.requests[1].playbackID

        provider.finish(playbackID: firstPlaybackID)

        XCTAssertEqual(controller.currentIndex, 1, "已跳过句子的迟到完成回调不能推进当前播放队列")
        provider.finish(playbackID: secondPlaybackID)
        XCTAssertEqual(controller.currentIndex, 2)
    }

    func testOutputRouteDisconnectPausesActiveSpeech() {
        let (controller, provider) = makeController()
        controller.play(sentences: makeSentences(["耳机朗读。", "下一句。"]))

        provider.onOutputRouteDisconnected?()

        XCTAssertFalse(controller.isPlaying)
        XCTAssertTrue(controller.isPaused)
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testOutputRouteDisconnectDoesNotCreatePausedStateWhenIdle() {
        let (controller, provider) = makeController()

        provider.onOutputRouteDisconnected?()

        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPaused)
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

    func testCachedAudioFailureRemovesCacheAndRetriesSameSentenceLive() throws {
        let provider = FakeTransportProvider()
        let cache = AudioCache(
            rootDirectory: FileManager.default.temporaryDirectory.appending(path: "transport-retry-\(UUID().uuidString)"),
            totalBytes: 10_000
        )
        let controller = ReadingPlaybackController(
            provider: provider,
            preferencesStore: SpeechPreferencesStore(defaults: makeDefaults()),
            audioCache: cache
        )
        let sentence = makeSentences(["损坏缓存句。"])[0]
        let request = TTSRequest(
            sentenceID: sentence.id,
            text: sentence.originalText,
            languageCode: sentence.languageCode,
            rate: controller.rate,
            voiceIdentifier: nil
        )
        let sourceURL = FileManager.default.temporaryDirectory.appending(path: "bad-audio-\(UUID().uuidString).caf")
        try Data([0x00, 0x01, 0x02]).write(to: sourceURL)
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        try cache.store(audioAt: sourceURL, for: controller.cacheKey(for: request), durationSeconds: 1)

        controller.play(sentences: [sentence])
        XCTAssertNotNil(provider.requests.last?.cachedAudioURL)

        provider.failCachedRequest(request)

        XCTAssertEqual(provider.requests.count, 2)
        XCTAssertEqual(provider.requests.last?.sentenceID, sentence.id)
        XCTAssertNil(provider.requests.last?.cachedAudioURL)
        XCTAssertNil(cache.existingAudioURL(for: controller.cacheKey(for: request)))
        XCTAssertTrue(controller.isPlaying)
        XCTAssertNil(controller.errorMessage)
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
    var onDidFinish: ((UUID) -> Void)?
    var onFailure: ((String) -> Void)?
    var onCachedAudioFailure: ((TTSRequest) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEnded: ((Bool) -> Void)?
    var onOutputRouteDisconnected: (() -> Void)?

    private(set) var requests: [TTSRequest] = []
    private(set) var pauseCount = 0
    private(set) var prepareCount = 0
    private(set) var resumeCount = 0
    var resumeResult = true
    var preparationError: String?

    func prepareForPlayback() {
        prepareCount += 1
        if let preparationError { onFailure?(preparationError) }
    }

    func speak(_ request: TTSRequest) {
        requests.append(request)
    }

    func finish(playbackID: UUID) {
        onDidFinish?(playbackID)
    }

    func failCachedRequest(_ request: TTSRequest) {
        onCachedAudioFailure?(request)
        var liveRequest = request
        liveRequest.cachedAudioURL = nil
        speak(liveRequest)
    }

    func pause() { pauseCount += 1 }
    func resume() -> Bool {
        resumeCount += 1
        return resumeResult
    }
    func cancel() {}
    func stop() {}
}
