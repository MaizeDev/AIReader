import AVFoundation
import UIKit
import XCTest

@testable import AIReader

@MainActor
final class SpeechPlaybackTests: XCTestCase {
    private let text = "甲。\n乙。\n丙。"
    private let id = UUID()
    private let audio = PlaybackStub()
    private lazy var reader = SpeechReader(
        client: audio, loadKey: { [audio] in audio.readKey() },
        makePlayer: audio.makePlayer, setSessionActive: audio.setActive
    )

    override func tearDown() async throws {
        reader.stop()
        SpeechProgress.clear(for: id)
        try await super.tearDown()
    }

    func testOnlySuccessfulFinalSegmentClearsProgressWithoutKeyCheck() async throws {
        SpeechProgress.save(for: id, segment: 1, location: 3)
        let second = try await start()
        reader.audioPlayerDidFinishPlaying(second, successfully: true)
        reader.audioPlayerDidFinishPlaying(second, successfully: true)
        try await waitUntil { reader.isPlaying && reader.currentSegment == 2 }
        XCTAssertEqual(audio.players.count, 2)
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        let keyReads = audio.keyReads
        audio.key = nil
        reader.audioPlayerDidFinishPlaying(try XCTUnwrap(audio.players.last), successfully: true)
        try await waitUntil { reader.state == .idle }
        XCTAssertNil(progress)
        XCTAssertEqual(audio.keyReads, keyReads)
        assertReleased()
    }

    func testKeyUnavailableAfterSuccessKeepsNextUnreadSegmentAndRequiresConfirmation() async throws {
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        audio.key = nil
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        try await waitUntil { !reader.isActive }
        assertFailure()
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(reader.request(), .missingKey)
        audio.key = "test"
        XCTAssertEqual(reader.request(), .confirm(.resumeProgress))
        reader.stop()
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
    }

    func testBlankKeyCannotPlayPrefetchedSegment() async throws {
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        audio.key = " \n"
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        try await waitUntil { !reader.isActive }
        assertFailure()
        XCTAssertEqual(audio.players.count, 1)
        XCTAssertEqual(progress?.segment, 1)
    }

    func testFailedFinalSegmentDoesNotClearOrAdvance() async throws {
        SpeechProgress.save(for: id, segment: 2, location: 6)
        let player = try await start()
        reader.audioPlayerDidFinishPlaying(player, successfully: false)
        try await waitUntil { !reader.isActive }
        assertFailure()
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        XCTAssertEqual(audio.requests, ["丙。"])
    }

    func testUnsuccessfulFinishDoesNotTryAnotherSegment() async throws {
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.audioPlayerDidFinishPlaying(player, successfully: false)
        try await waitUntil { !reader.isActive }
        assertFailure()
        XCTAssertEqual(progress?.segment, 0)
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(audio.players.count, 1)
    }

    func testNextSynthesisFailureReleasesSessionAndKeepsUnreadSegment() async throws {
        audio.blockPrefetch = true
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        audio.failure = .synthesize
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        try await waitUntil { !reader.isActive && audio.prefetchCancelled }
        assertFailure()
        XCTAssertEqual(reader.state, .failed(FishAudioError.invalidKey.localizedDescription))
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "乙。"])
        XCTAssertEqual(audio.activations, [true, false])
    }

    func testDecodeFailureCancelsPrefetchAndIgnoresLateSuccess() async throws {
        audio.blockPrefetch = true
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.audioPlayerDecodeErrorDidOccur(player, error: nil)
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        try await waitUntil { audio.prefetchCancelled }
        assertFailure()
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
    }

    func testPreparationAndPlayFailuresDoNotOverwriteBookmarkOrPrefetch() async throws {
        for failure in [PlaybackStub.Failure.prepare, .play] {
            audio.failure = failure
            SpeechProgress.save(for: id, segment: 1, location: 4)
            reader.startAfterConsent(.resumeProgress, text: text, bookId: id)
            try await waitUntil { reader.state != .loading }
            assertFailure()
            XCTAssertEqual(audio.players.last?.plays, failure == .prepare ? 0 : 1)
            reader.stop()
            XCTAssertEqual(progress, .init(segment: 1, location: 4))
        }
        XCTAssertEqual(audio.requests, ["乙。", "乙。"])
        XCTAssertEqual(audio.activations, [true, false, true, false])
    }

    func testSynthesisCancellationWithoutStopAndInvalidAudioReleaseLoadingState() async throws {
        for failure in [PlaybackStub.Failure.cancelRequest, .invalidData] {
            audio.failure = failure
            SpeechProgress.save(for: id, segment: 1, location: 4)
            reader.startAfterConsent(.resumeProgress, text: text, bookId: id)
            try await waitUntil { reader.state != .loading }
            assertFailure()
            XCTAssertEqual(progress?.location, 4)
        }
        XCTAssertTrue(audio.activations.isEmpty)
        XCTAssertEqual(audio.requests, ["乙。", "乙。"])
    }

    func testActivationFailureDoesNotPlayOrPrefetch() async throws {
        audio.failure = .activate
        reader.startAfterConsent(.resumeProgress, text: text, bookId: id)
        try await waitUntil { reader.state != .loading }
        assertFailure()
        XCTAssertEqual(audio.requests, ["甲。"])
        XCTAssertEqual(audio.players.first?.plays, 0)
        XCTAssertNil(progress)
    }

    func testPausedFinishCannotAdvanceAndResumeFailureReleasesSession() async throws {
        let player = try await start()
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        reader.pause()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(reader.currentSegment, 0)
        player.canPlay = false
        reader.resume()
        assertFailure()
        XCTAssertEqual(progress?.segment, 0)
    }

    func testJumpIgnoresPreviousPlayerAndFailedTargetDoesNotReplaceProgress() async throws {
        let old = try await start()
        audio.failure = .play
        reader.jump(toOffset: 6)
        reader.audioPlayerDidFinishPlaying(old, successfully: true)
        reader.audioPlayerDecodeErrorDidOccur(old, error: nil)
        try await waitUntil { reader.state != .loading }
        assertFailure()
        XCTAssertEqual(audio.players.count, 2)
        reader.stop()
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
    }

    private var progress: SpeechProgress.Record? { SpeechProgress.load(for: id) }

    private func start() async throws -> StubPlayer {
        reader.startAfterConsent(.resumeProgress, text: text, bookId: id)
        try await waitUntil { reader.state != .loading }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        return try XCTUnwrap(audio.players.first)
    }

    private func assertFailure() {
        guard case .failed = reader.state else { return XCTFail("未报告播放失败") }
        assertReleased()
    }

    private func assertReleased() {
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        XCTAssertFalse(audio.active)
        XCTAssertTrue(audio.players.allSatisfy { $0.stopped && $0.delegate == nil })
    }

    private func waitUntil(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor
private final class PlaybackStub: SpeechSynthesizing {
    enum Failure { case synthesize, cancelRequest, invalidData, activate, prepare, play }
    var failure: Failure?
    var key: String? = "test"
    var keyReads = 0
    var requests: [String] = []
    var players: [StubPlayer] = []
    var activations: [Bool] = []
    var active = false
    var blockPrefetch = false
    var prefetchCancelled = false

    func readKey() -> String? {
        keyReads += 1
        return key
    }

    func synthesize(text: String, apiKey: String, voiceID: String, model: String) async throws -> Data {
        requests.append(text)
        if failure == .synthesize { throw FishAudioError.invalidKey }
        if failure == .cancelRequest { throw CancellationError() }
        if blockPrefetch && requests.count == 2 {
            defer { prefetchCancelled = Task.isCancelled }
            try await Task.sleep(for: .seconds(5))
        }
        if failure == .invalidData { return Data([1]) }
        // 8 kHz 单声道 PCM：两个静音采样，供 AVAudioPlayer 的指定初始化器读取。
        return Data([
            0x52, 0x49, 0x46, 0x46, 40, 0, 0, 0, 0x57, 0x41, 0x56, 0x45,
            0x66, 0x6d, 0x74, 0x20, 16, 0, 0, 0, 1, 0, 1, 0,
            0x40, 0x1f, 0, 0, 0x80, 0x3e, 0, 0, 2, 0, 16, 0,
            0x64, 0x61, 0x74, 0x61, 4, 0, 0, 0, 0, 0, 0, 0,
        ])
    }

    func setActive(_ value: Bool) throws {
        activations.append(value)
        if value && failure == .activate { throw URLError(.unknown) }
        active = value
    }

    func makePlayer(_ data: Data) throws -> AVAudioPlayer {
        let player = try StubPlayer(data: data)
        player.canPrepare = failure != .prepare
        player.canPlay = failure != .play
        players.append(player)
        return player
    }
}

/// 仅在主线程读写替身状态；模拟播放控制和回调身份，不打开音频硬件。
private final class StubPlayer: AVAudioPlayer, @unchecked Sendable {
    var canPrepare = true
    var canPlay = true
    var stopped = false
    var plays = 0
    override func prepareToPlay() -> Bool { canPrepare }
    override func play() -> Bool { plays += 1; return canPlay }
    override func pause() {}
    override func stop() { stopped = true }
}
