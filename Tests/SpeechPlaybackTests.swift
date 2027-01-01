import AVFoundation
import ReadiumShared
import Synchronization
import Security
import UIKit
import XCTest

@testable import AIReader

@MainActor
final class SpeechPlaybackTests: XCTestCase {
    private let text = "甲。\n乙。\n丙。"
    private let id = UUID()
    private let audio = PlaybackStub()
    private let system = SessionStub()
    private lazy var session = SpeechAudioSession(setActive: system.setActive)
    private lazy var reader = SpeechReader(
        client: audio, loadKey: { [audio] in audio.readKey() },
        makePlayer: audio.makePlayer, session: session
    )

    override func tearDown() async throws {
        reader.stop()
        audio.finishAllRequests()
        SpeechProgress.clear(for: id)
        try await waitUntil { !system.active }
        try await super.tearDown()
    }

    func testManualPauseReleasesSessionAndRetainsAuthorizedPlayer() async throws {
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        player.currentTime = 12
        let saved = progress
        audio.key = nil
        reader.pause()
        try? await waitUntil { !system.active }
        XCTAssertFalse(system.active, "暂停后应释放系统音频会话")
        XCTAssertEqual(system.calls, [true, false])
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(reader.segmentTime?.elapsed, 12)
        XCTAssertEqual(progress, saved)
        XCTAssertTrue(hasSessionCredential)
        XCTAssertFalse(player.stopped)
        reader.updateRate(1.5)
        XCTAssertEqual(player.rate, 1.5)
        XCTAssertEqual(player.plays, 1)
        XCTAssertFalse(system.active)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertTrue(system.active)
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertEqual(player.plays, 2)
        XCTAssertEqual(reader.segmentTime?.elapsed, 12)
        XCTAssertEqual(audio.keyReads, 1)
        reader.stop()
        assertCredentialReleased()
    }

    func testNaturalSegmentWaitReleasesSessionUntilAudioIsReady() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading && reader.currentSegment == 1 }
        try? await waitUntil { !system.active }
        XCTAssertFalse(system.active, "续播等待合成时应释放系统音频会话")
        XCTAssertEqual(system.calls, [true, false])
        XCTAssertEqual(audio.players.map(\.plays), [1])
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        XCTAssertTrue(hasSessionCredential)
        audio.key = nil
        audio.finishRequest(2)
        try await waitUntil { reader.isPlaying && audio.requests.count == 3 }
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertTrue(system.active)
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "丙。"])
        XCTAssertEqual(audio.players.map(\.plays), [1, 1])
        XCTAssertEqual(audio.keyReads, 1)
    }

    func testPlayingJumpWaitReleasesSessionAndLaterPauseStaysSilent() async throws {
        audio.heldRequests = [3]
        let first = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.jump(toSegment: 2)
        try await waitUntil { audio.hasPendingRequest(3) }
        try? await waitUntil { !system.active }
        XCTAssertFalse(system.active, "跳段等待合成时应释放系统音频会话")
        XCTAssertEqual(system.calls, [true, false])
        XCTAssertTrue(first.stopped)
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
        reader.pause()
        reader.updateRate(1.75)
        audio.finishRequest(3)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.players.map(\.plays), [1, 0])
        XCTAssertFalse(system.active)
        XCTAssertTrue(hasSessionCredential)
        interrupt(.ended, shouldResume: true)
        XCTAssertEqual(reader.state, .paused)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertEqual(audio.players.last?.rate, 1.75)
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        XCTAssertEqual(audio.keyReads, 1)
    }

    func testPauseReleaseAndImmediateResumeKeepNewOwnerActive() async throws {
        system.block(on: 2)
        defer { system.unblock() }
        let player = try await start()
        reader.pause()
        try await waitUntil { system.calls == [true, false] }
        reader.resume()
        reader.updateRate(1.25)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(reader.state, .loading)
        XCTAssertEqual(player.plays, 1)
        system.unblock()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertTrue(system.active)
        XCTAssertEqual(player.rate, 1.25)
        // 不让出主线程的连续暂停/恢复，也必须为每次恢复登记新所有权。
        for _ in 0..<5 {
            reader.pause()
            reader.resume()
            try await waitUntil { reader.isPlaying }
            XCTAssertTrue(system.active)
        }
        XCTAssertEqual(player.plays, 7)
        XCTAssertEqual(audio.keyReads, 1)
        reader.stop()
        try await assertReleased()
        assertCredentialReleased()
    }

    func testPreviewTakesOverFailedPauseReleaseWithoutLateDeactivation() async throws {
        system.block(on: 2)
        system.fail(on: 2)
        defer { system.unblock() }
        let book = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.pause()
        try await waitUntil { system.calls == [true, false] }
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { audio.players.count == 2 }
        system.unblock()
        try await waitUntil { reader.preview.state == .playing(.defaultVoice) }
        // 覆盖停用失败后的100ms旧重试；它不能停用新试听owner。
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertTrue(system.active)
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(book.plays, 1)
        reader.preview.stop()
        try await waitUntil { !system.active }
        XCTAssertEqual(system.calls, [true, false, true, false])
        XCTAssertEqual(reader.state, .paused)
        XCTAssertTrue(hasSessionCredential)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertTrue(system.active)
        XCTAssertEqual(book.plays, 2)
        XCTAssertEqual(audio.keyReads, 2) // 原会话一次，试听确认另取一次。
    }

    func testHeadphoneDisconnectDuringResumeActivationCannotStartSpeakerPlayback() async throws {
        system.block(on: 3)
        defer { system.unblock() }
        let player = try await start()
        reader.pause()
        try await waitUntil { !system.active }
        reader.resume()
        try await waitUntil { system.calls == [true, false, true] }
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
        ])
        try await waitUntil { reader.state == .paused }
        interrupt(.ended, shouldResume: true)
        system.unblock()
        try await waitUntil { system.calls == [true, false, true, false] && !system.active }
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(player.plays, 1)
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
        XCTAssertTrue(hasSessionCredential)
        XCTAssertEqual(audio.keyReads, 1)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(player.plays, 2)
    }

    func testLocalSeekAndRewindStayInDecodedSegmentAndKeepPause() async throws {
        let player = try await start()
        reader.seek(to: 44.5)
        reader.skipBackward()
        XCTAssertEqual(reader.segmentTime?.elapsed, 29.5)
        XCTAssertEqual(reader.segmentTime?.duration, 60)
        reader.pause()
        reader.seek(to: .nan)
        XCTAssertEqual(player.currentTime, 29.5)
        reader.seek(to: 4)
        reader.skipBackward()
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(player.plays, 1)
        reader.stop()
        XCTAssertNil(reader.segmentTime)
    }

    func testSelectSegmentReusesPrefetchAndKeepsPausedUntilExplicitResume() async throws {
        audio.heldRequests = [2]
        _ = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.pause()
        for index in [-1, 0, 3] { reader.jump(toSegment: index) }
        XCTAssertEqual(reader.state, .paused)
        reader.jump(toSegment: 1)
        XCTAssertNil(reader.segmentTime)
        XCTAssertEqual(reader.currentLocation, 3)
        audio.finishRequest(2)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(progress?.segment, 0)
        reader.jump(toSegment: 0)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.players.map(\.plays), [1, 0, 0])
        reader.jump(toSegment: 2)
        try await waitUntil { reader.state == .paused }
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        reader.seek(to: 60)
        XCTAssertEqual(reader.state, .idle)
        XCTAssertNil(progress)
    }

    func testDirectSegmentSelectionSkipsIntermediateRequestsAndRetainsPDFPage() async throws {
        reader.startAfterConsent(.restart, text: "甲。\n乙。\n丙。\n丁。", source: .fixture(id, format: .pdf, page: 4))
        try await waitUntil { audio.requests.count == 2 && reader.isPlaying }
        reader.jump(toSegment: 3)
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "丁。"])
        XCTAssertEqual(progress, .init(segment: 3, location: 9, pageIndex: 4))
        reader.skipBackward()
        XCTAssertEqual(reader.currentSegment, 3)
    }

    func testSleepTimerPausesPlaybackAndReleasesSessionUntilResume() async throws {
        let player = try await start()
        player.currentTime = 14
        reader.setSleepTimer(after: .milliseconds(30))
        XCTAssertNotNil(reader.sleepDeadline)
        try await waitUntil { reader.state == .paused && !system.active }
        XCTAssertNil(reader.sleepDeadline)
        XCTAssertEqual(reader.segmentTime?.elapsed, 14)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(player.plays, 2)
    }

    func testTimerDuringSynthesisDoesNotPlayOrAutoResumeAfterInterruption() async throws {
        audio.heldRequests = [1]
        reader.startAfterConsent(.restart, text: text, source: .fixture(id))
        try await waitUntil { audio.hasPendingRequest(1) }
        interrupt(.began)
        reader.setSleepTimer(after: .milliseconds(30))
        try await waitUntil { reader.sleepDeadline == nil }
        interrupt(.ended, shouldResume: true)
        audio.finishRequest(1)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.players.first?.plays, 0)
        XCTAssertTrue(system.calls.isEmpty)
        XCTAssertNil(progress)
    }

    func testTimerReplacementCancellationAndRestartDoNotPauseNewPlayback() async throws {
        _ = try await start()
        reader.setSleepTimer(after: .milliseconds(40))
        reader.setSleepTimer(after: .seconds(60))
        try await Task.sleep(for: .milliseconds(70))
        XCTAssertTrue(reader.isPlaying)
        XCTAssertNotNil(reader.sleepDeadline)
        reader.setSleepTimer(after: nil)
        XCTAssertNil(reader.sleepDeadline)
        reader.setSleepTimer(after: .milliseconds(40))
        reader.startAfterConsent(.restart, text: text, source: .fixture(id))
        XCTAssertNil(reader.sleepDeadline)
        try await waitUntil { reader.isPlaying }
        try await Task.sleep(for: .milliseconds(70))
        XCTAssertTrue(reader.isPlaying)
    }

    func testSkipForwardUsesLocalTimeThenReusesNextWithoutResumingPause() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        XCTAssertEqual(reader.positionLabel(compact: true), "1/3 段")
        first.currentTime = 7
        reader.skipForward()
        XCTAssertEqual(first.currentTime, 37)
        XCTAssertEqual(reader.currentSegment, 0)
        reader.pause()
        reader.skipForward()
        XCTAssertEqual(reader.state, .loading)
        XCTAssertEqual(reader.loadingStage, .synthesizing)
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        reader.skipForward()
        audio.finishRequest(2)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.players.last?.plays, 0)
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.currentSegment, 1)
    }

    func testSkipPastFinalSegmentEndsPlayback() async throws {
        reader.startAfterConsent(.resumeProgress, text: "短句。", source: .fixture(id))
        try await waitUntil { reader.isPlaying }
        audio.players.first?.currentTime = 40
        reader.skipForward()
        XCTAssertNil(progress)
        XCTAssertNil(reader.source)
        XCTAssertEqual(reader.state, .idle)
        try await assertReleased()
    }

    func testLoadingStagesAndRetryRequireMatchingFailedSource() async throws {
        let source = SpeechSource.fixture(id)
        audio.heldRequests = [1]
        SpeechProgress.save(for: id, segment: 1, location: 3)
        let extraction = reader.startExtractingAfterConsent(.resumeProgress, source: source, extract: {
            EPUBSpeechContent(text: self.text, anchors: [])
        }) { _ in
            XCTAssertEqual(self.reader.loadingStage, .segmenting)
        }
        XCTAssertEqual(reader.loadingStage, .extracting)
        await extraction.value
        try await waitUntil { audio.hasPendingRequest(1) }
        XCTAssertEqual(reader.loadingStage, .synthesizing)
        reader.reopenAfterConsent(.resumeProgress, source: source, voice: "other")
        XCTAssertNotEqual(reader.voice, "other")
        audio.finishRequest(1, error: FishAudioError.timedOut)
        try await waitUntil { !reader.isActive }
        XCTAssertEqual(reader.state, .failed(FishAudioError.timedOut.localizedDescription))
        XCTAssertEqual(reader.failureTitle, "语音服务响应超时")
        XCTAssertFalse(reader.failureNeedsSettings)
        XCTAssertEqual(reader.request(for: source), .confirm(.resumeProgress))
        reader.reopenAfterConsent(.resumeProgress, source: .fixture(UUID()), voice: "other")
        XCTAssertEqual(reader.source, source)
        XCTAssertEqual(audio.requests, ["乙。"])
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        reader.stop()
        reader.reopenAfterConsent(.resumeProgress, source: source, voice: "other")
        XCTAssertEqual(reader.state, .idle)
    }

    func testServiceFailuresDistinguishPermissionAndSuppressTransportDetails() async throws {
        audio.heldRequests = [1, 2]
        let source = SpeechSource.fixture(id)
        reader.startAfterConsent(.resumeProgress, text: text, source: source)
        try await waitUntil { audio.hasPendingRequest(1) }
        audio.finishRequest(1, error: FishAudioError.missingScope)
        try await waitUntil { !reader.isActive }
        XCTAssertTrue(reader.failureNeedsSettings)
        XCTAssertEqual(reader.failureTitle, "缺少朗读权限")
        reader.startAfterConsent(.resumeProgress, text: text, source: source)
        try await waitUntil { audio.hasPendingRequest(2) }
        audio.finishRequest(2, error: FishAudioError.transport("private"))
        try await waitUntil { !reader.isActive }
        XCTAssertFalse(reader.failureNeedsSettings)
        XCTAssertEqual(reader.state, .failed("无法连接语音服务，请检查网络后重试。"))
    }

    func testReentryControlsSameSessionButAnotherBookRequiresConsent() async throws {
        let first = try await start()
        try await waitUntil { self.audio.requests.count == 2 }
        let same = SpeechSource.fixture(id)
        let other = SpeechSource.fixture(UUID())
        defer { SpeechProgress.clear(for: other.bookID) }
        XCTAssertEqual(reader.state(for: same), .playing)
        XCTAssertEqual(reader.location(for: same), 0)
        XCTAssertNil(reader.location(for: other))
        XCTAssertEqual(reader.state(for: other), .idle)
        reader.pageTurn(to: 6, for: other)
        XCTAssertEqual(reader.request(for: other), .confirm(.resumeProgress))
        XCTAssertEqual(reader.request(.restart, for: other), .confirm(.restart))
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertNil(reader.request(for: same))
        XCTAssertEqual(reader.state(for: same), .paused)
        XCTAssertEqual(reader.request(for: other), .confirm(.resumeProgress))
        XCTAssertEqual(reader.state, .paused)
        XCTAssertNil(reader.request(for: same))
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(first.plays, 2)
        reader.startAfterConsent(.resumeProgress, text: "新书。", source: other)
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.isPlaying }
        XCTAssertTrue(first.stopped)
        XCTAssertEqual(reader.source, other)
        XCTAssertNil(reader.location(for: same))
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "新书。"])
        XCTAssertEqual(progress?.segment, 0)
    }

    func testPDFConsentAndBookmarkAreScopedToOnePage() async throws {
        let first = SpeechSource.fixture(id, format: .pdf, page: 0)
        let next = SpeechSource.fixture(id, format: .pdf, page: 1)
        for page in [nil, 0, 1] as [Int?] {
            SpeechProgress.save(for: id, segment: 1, location: 3, pageIndex: page)
            reader.startAfterConsent(.resumeProgress, text: "甲。\n乙。", source: next)
            try await waitUntil { reader.isPlaying }
            XCTAssertEqual(reader.positionLabel, "第 2 页")
            XCTAssertEqual(reader.currentSegment, page == 1 ? 1 : 0)
            XCTAssertEqual(progress?.pageIndex, 1)
            XCTAssertNil(reader.location(for: first))
            XCTAssertEqual(reader.request(for: first), .confirm(.resumeProgress))
            XCTAssertTrue(reader.isPlaying)
            reader.stop()
            XCTAssertNil(reader.source)
        }
    }

    func testOtherPDFPageRestartFailuresPreserveBookmarkAndOldPageResume() async throws {
        let old = SpeechSource.fixture(id, format: .pdf, page: 0)
        let next = SpeechSource.fixture(id, format: .pdf, page: 1)
        let saved = SpeechProgress.Record(segment: 1, location: 3, pageIndex: 0)
        for failure in [PlaybackStub.Failure.synthesize, .cancelRequest, .invalidData, .prepare, .play] {
            SpeechProgress.save(for: id, segment: saved.segment, location: saved.location, pageIndex: saved.pageIndex)
            audio.failure = failure
            let count = audio.requests.count
            XCTAssertEqual(reader.request(.restart, for: next), .confirm(.restart))
            XCTAssertEqual(audio.requests.count, count)
            XCTAssertEqual(progress, saved)
            reader.startAfterConsent(.restart, text: text, source: next)
            try await waitUntil { reader.state != .loading }
            try await assertFailure()
            XCTAssertEqual(Array(audio.requests.dropFirst(count)), ["甲。"])
            XCTAssertEqual(progress, saved, "异页重读失败：\(failure)")
            XCTAssertEqual(reader.request(for: next), .confirm(.resumeProgress))
            XCTAssertEqual(audio.requests.count, count + 1)
            XCTAssertEqual(progress, saved)
            reader.stop()
            audio.failure = nil
            XCTAssertEqual(reader.request(for: old), .confirm(.resumeProgress))
            reader.startAfterConsent(.resumeProgress, text: text, source: old)
            try await waitUntil { reader.isPlaying }
            XCTAssertEqual(reader.currentSegment, 1)
            XCTAssertEqual(reader.currentLocation, 3)
            XCTAssertEqual(progress, saved)
            reader.stop()
            try await assertReleased()
        }
    }

    func testOtherPDFPageRestartActivationFailurePreservesBookmark() async throws {
        SpeechProgress.save(for: id, segment: 1, location: 3, pageIndex: 0)
        let saved = progress
        let next = SpeechSource.fixture(id, format: .pdf, page: 1)
        system.fail(on: 1)
        reader.startAfterConsent(.restart, text: text, source: next)
        try await waitUntil { reader.state != .loading }
        try await assertFailure()
        XCTAssertEqual(audio.requests, ["甲。"])
        XCTAssertEqual(audio.players.map(\.plays), [0])
        XCTAssertEqual(progress, saved)
        XCTAssertEqual(reader.request(for: next), .confirm(.resumeProgress))
        XCTAssertEqual(audio.requests, ["甲。"])
        XCTAssertEqual(progress, saved)
    }

    func testStoppedOtherPDFPageRestartIgnoresLateAudioAndKeepsBookmark() async throws {
        SpeechProgress.save(for: id, segment: 1, location: 3, pageIndex: 0)
        let saved = progress
        let next = SpeechSource.fixture(id, format: .pdf, page: 1)
        audio.heldRequests = [1]
        // 请求确认后不确认，等同取消弹窗，不应读取正文或发出合成。
        XCTAssertEqual(reader.request(.restart, for: next), .confirm(.restart))
        XCTAssertEqual(reader.state, .idle)
        XCTAssertTrue(audio.requests.isEmpty)
        XCTAssertEqual(progress, saved)
        reader.startAfterConsent(.restart, text: text, source: next)
        try await waitUntil { audio.hasPendingRequest(1) }
        XCTAssertEqual(progress, saved)
        reader.stop()
        XCTAssertEqual(progress, saved)
        audio.finishRequest(1)
        try await waitUntil { audio.cancelledRequests.contains(1) }
        XCTAssertTrue(audio.players.isEmpty)
        XCTAssertEqual(reader.state, .idle)
        XCTAssertNil(reader.source)
        XCTAssertEqual(progress, saved)
    }

    func testOtherPDFPageRestartReplacesSingleBookmarkOnlyAfterSuccessfulPlay() async throws {
        SpeechProgress.save(for: id, segment: 1, location: 3, pageIndex: 0)
        let saved = progress
        let next = SpeechSource.fixture(id, format: .pdf, page: 1)
        audio.heldRequests = [1]
        reader.startAfterConsent(.restart, text: text, source: next)
        try await waitUntil { audio.hasPendingRequest(1) }
        XCTAssertEqual(reader.currentSegment, 0)
        XCTAssertEqual(reader.currentLocation, 0)
        XCTAssertEqual(progress, saved)
        audio.finishRequest(1)
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(progress, .init(segment: 0, location: 0, pageIndex: 1))
        reader.stop()
        try await assertReleased()
        let old = SpeechSource.fixture(id, format: .pdf, page: 0)
        let count = audio.requests.count
        XCTAssertEqual(reader.request(for: old), .confirm(.resumeProgress))
        XCTAssertEqual(audio.requests.count, count)
        reader.startAfterConsent(.resumeProgress, text: text, source: old)
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.currentSegment, 0, "每书仅保留一页断点，旧页不应另存历史")
        XCTAssertEqual(progress, .init(segment: 0, location: 0, pageIndex: 0))
    }

    func testOtherPDFPageResumeFailureAndConfirmedRetryKeepSingleBookmark() async throws {
        SpeechProgress.save(for: id, segment: 1, location: 3, pageIndex: 0)
        let saved = progress
        let next = SpeechSource.fixture(id, format: .pdf, page: 1)
        audio.failure = .synthesize
        reader.startAfterConsent(.resumeProgress, text: text, source: next)
        try await waitUntil { reader.state != .loading }
        try await assertFailure()
        XCTAssertEqual(progress, saved)
        XCTAssertEqual(reader.request(for: next), .confirm(.resumeProgress))
        XCTAssertEqual(audio.requests, ["甲。"])
        audio.failure = nil
        audio.heldRequests = [2]
        reader.startAfterConsent(.resumeProgress, text: text, source: next)
        try await waitUntil { audio.hasPendingRequest(2) }
        XCTAssertEqual(progress, saved)
        audio.finishRequest(2)
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.currentSegment, 0)
        XCTAssertEqual(progress, .init(segment: 0, location: 0, pageIndex: 1))
    }

    func testSameScopeConfirmedRestartStillClearsBookmarkBeforeFirstPlay() async throws {
        for format in [BookFormat.pdf, .txt, .epub] {
            let page = format == .pdf ? 0 : nil
            let source = SpeechSource.fixture(id, format: format, page: page)
            SpeechProgress.save(for: id, segment: 1, location: 3, pageIndex: page)
            let saved = progress
            let number = audio.requests.count + 1
            audio.heldRequests = [number]
            XCTAssertEqual(reader.request(.restart, for: source), .confirm(.restart))
            XCTAssertEqual(progress, saved)
            reader.startAfterConsent(.restart, text: text, source: source)
            try await waitUntil { audio.hasPendingRequest(number) }
            XCTAssertNil(progress)
            XCTAssertEqual(reader.currentSegment, 0)
            audio.finishRequest(number, error: FishAudioError.invalidKey)
            try await waitUntil { reader.state != .loading }
            try await assertFailure()
            XCTAssertNil(progress)
            reader.stop()
        }
    }

    func testEPUBSessionKeepsAnchorsAfterExtractionAndDropsThemAtEnd() async throws {
        let source = SpeechSource.fixture(id, format: .epub)
        let locator = Locator(href: URL(string: "one.xhtml")!, mediaType: .xhtml, title: "第一章")
        let anchor = EPUBSpeechAnchor(offset: 0, locator: locator)
        let task = reader.startExtractingAfterConsent(.resumeProgress, source: source, extract: {
            EPUBSpeechContent(text: "一章。", anchors: [anchor])
        })
        XCTAssertEqual(reader.source, source)
        XCTAssertEqual(reader.request(for: .fixture(UUID())), .confirm(.resumeProgress))
        XCTAssertFalse(task.isCancelled)
        await task.value
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.positionLabel, "第一章")
        XCTAssertEqual(reader.currentAnchor, anchor)
        reader.audioPlayerDidFinishPlaying(try XCTUnwrap(audio.players.first), successfully: true)
        try await waitUntil { reader.state == .idle }
        XCTAssertNil(reader.source)
        XCTAssertTrue(reader.epubAnchors.isEmpty)
        XCTAssertNil(progress)
        try await assertReleased()
    }

    func testEPUBIndentedAnchorsSelectTheirOwnSegmentAndRestoreActualLocation() async throws {
        let source = SpeechSource.fixture(id, format: .epub)
        let pieces = ["　第一段。", "前一段。", " \t　👩🏽‍💻尾段。"]
        let content = try await epubContent(pieces)
        let segments = SpeechSegmenter.details(of: content.text, firstMaxLength: 100)
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(segments[0].location, 1)
        XCTAssertEqual(segments[2].location, content.anchors[2].offset + 3)
        await reader.startExtractingAfterConsent(.restart, source: source, extract: { content }).value
        try await waitUntil { reader.isPlaying && audio.requests.count == 2 }
        reader.jump(toSegment: 1)
        try await waitUntil { reader.isPlaying && reader.currentSegment == 1 }

        reader.pageTurn(to: content.anchors[2].offset, for: source)
        try await waitUntil { reader.state != .loading }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(reader.currentSegment, 2)
        XCTAssertEqual(reader.currentLocation, segments[2].location)
        XCTAssertEqual(reader.currentAnchor, content.anchors[2])
        XCTAssertEqual(progress, .init(segment: 2, location: segments[2].location))
        XCTAssertEqual(audio.requests.last, "👩🏽‍💻尾段。")

        reader.stop()
        await reader.startExtractingAfterConsent(.resumeProgress, source: source, extract: { content }).value
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.currentSegment, 2)
        XCTAssertEqual(reader.currentLocation, segments[2].location)
        reader.pageTurn(to: content.anchors[0].offset, for: source)
        try await waitUntil { reader.state != .loading }
        XCTAssertEqual(reader.currentSegment, 0)
        XCTAssertEqual(reader.currentLocation, 1)
        XCTAssertEqual(reader.currentAnchor, content.anchors[0])
        XCTAssertEqual(progress, .init(segment: 0, location: 1))
    }

    func testEPUBBlankAnchorsSkipForwardAndRepeatedCallbacksStayOnSameSegment() async throws {
        let source = SpeechSource.fixture(id, format: .epub)
        let content = try await epubContent([" \t　", "　甲。", " \t　", "\r\n　乙。", " \t　"])
        let segments = SpeechSegmenter.details(of: content.text, firstMaxLength: 100)
        XCTAssertEqual(segments.count, 2)
        await reader.startExtractingAfterConsent(.restart, source: source, extract: { content }).value
        try await waitUntil { reader.isPlaying && audio.requests.count == 2 }

        reader.pageTurn(to: content.anchors[2].offset, for: source)
        try await waitUntil { reader.state != .loading }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(reader.currentSegment, 1)
        XCTAssertEqual(reader.currentLocation, segments[1].location)
        XCTAssertEqual(reader.currentAnchor, content.anchors[3])
        let requests = audio.requests
        let players = audio.players.count
        // 模拟空白锚点及纠正跟随的迟到/重复位置回调；尾部空白没有下一可读段。
        for offset in [content.anchors[2].offset, content.anchors[3].offset,
                       content.anchors[4].offset, -1, Int.max] {
            reader.pageTurn(to: offset, for: source)
        }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(reader.currentSegment, 1)
        XCTAssertEqual(reader.currentLocation, segments[1].location)
        XCTAssertEqual(audio.requests, requests)
        XCTAssertEqual(audio.players.count, players)
        XCTAssertEqual(progress, .init(segment: 1, location: segments[1].location))

        reader.pageTurn(to: content.anchors[0].offset, for: source)
        try await waitUntil { reader.state != .loading }
        XCTAssertEqual(reader.currentSegment, 0)
        XCTAssertEqual(reader.currentLocation, segments[0].location)
        XCTAssertEqual(reader.currentAnchor, content.anchors[1])
        let firstProgress = progress
        for offset in [content.anchors[4].offset, Int.max] {
            reader.pageTurn(to: offset, for: source)
        }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(reader.currentSegment, 0)
        XCTAssertEqual(reader.currentLocation, segments[0].location)
        XCTAssertEqual(progress, firstProgress)
    }

    func testEPUBIndentedNavigationKeepsPauseAndSourceGuards() async throws {
        let source = SpeechSource.fixture(id, format: .epub)
        let content = try await epubContent(["　甲。", "　乙。"])
        await reader.startExtractingAfterConsent(.restart, source: source, extract: { content }).value
        try await waitUntil { reader.isPlaying && audio.requests.count == 2 }
        reader.pageTurn(to: content.anchors[1].offset, for: .fixture(UUID(), format: .epub))
        XCTAssertEqual(reader.currentSegment, 0)
        reader.pause()
        let requests = audio.requests
        reader.pageTurn(to: content.anchors[1].offset, for: source)
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(reader.currentSegment, 0)
        XCTAssertEqual(audio.requests, requests)
        XCTAssertEqual(progress, .init(segment: 0, location: 1))
        reader.resume()
        try await waitUntil { reader.isPlaying }
        reader.pageTurn(to: content.anchors[1].offset, for: source)
        try await waitUntil { reader.state != .loading }
        XCTAssertEqual(reader.currentSegment, 1)
        XCTAssertEqual(reader.currentLocation, content.anchors[1].offset + 1)
    }

    private func epubContent(_ pieces: [String]) async throws -> EPUBSpeechContent {
        let content = await EPUBSpeechContent.extract(from: ScriptedEPUBContent { @Sendable index in
            guard pieces.indices.contains(index) else { return nil }
            return SVGContentElement(locator: Locator(href: URL(string: "chapter\(index).xhtml")!, mediaType: .xhtml),
                                     svg: "<svg/>", caption: pieces[index])
        })
        return try XCTUnwrap(content)
    }

    func testHeadphoneDisconnectPreventsAutomaticInterruptionResume() async throws {
        let player = try await start()
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
        ])
        try await waitUntil { reader.state == .paused && !system.active }
        interrupt(.ended, shouldResume: true)
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(player.plays, 1)
        XCTAssertEqual(progress?.segment, 0)
    }

    func testFailureKeepsOnlyItsOwnDisplayContextUntilGlobalStop() async throws {
        let source = SpeechSource.fixture(id)
        audio.failure = .synthesize
        reader.startAfterConsent(.resumeProgress, text: text, source: source)
        try await waitUntil { !reader.isActive }
        try await assertFailure()
        XCTAssertEqual(reader.source, source)
        XCTAssertEqual(reader.state(for: source), reader.state)
        XCTAssertEqual(reader.state(for: .fixture(UUID())), .idle)
        XCTAssertNil(reader.location(for: source))
        XCTAssertNil(reader.segmentIndex(containing: 0))
        XCTAssertEqual(reader.request(for: source), .confirm(.resumeProgress))
        reader.stop()
        XCTAssertNil(reader.source)
        XCTAssertEqual(reader.positionLabel, "")
    }

    func testRemovingCurrentBookCancelsWaitingSynthesisAndIgnoresLateResult() async throws {
        audio.heldRequests = [1]
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { audio.hasPendingRequest(1) }
        reader.stopIfRemoved(UUID())
        XCTAssertEqual(reader.state, .loading)
        reader.stopIfRemoved(id)
        audio.finishRequest(1)
        try await waitUntil { audio.cancelledRequests.contains(1) }
        XCTAssertNil(reader.source)
        XCTAssertEqual(reader.totalSegments, 0)
        XCTAssertNil(progress)
        XCTAssertTrue(audio.players.isEmpty)
        try await assertReleased()
    }

    func testInterruptionDuringSynthesisCannotStartPlaybackWithoutPermission() async throws {
        audio.heldRequests = [1]
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id, format: .epub))
        try await waitUntil { audio.hasPendingRequest(1) }
        interrupt(.began)
        interrupt(.ended)
        audio.finishRequest(1)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.players.first?.plays, 0)
        XCTAssertFalse(system.active)
        XCTAssertNil(progress)
        reader.pageTurn(to: 6, for: .fixture(id, format: .epub))
        XCTAssertEqual(reader.state, .paused)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.requests, ["甲。"])
        XCTAssertEqual(audio.players.first?.plays, 1)
    }

    func testStopDuringSegmentationThenResumeAtSavedHardSplitTail() async throws {
        let prefix = "开头。\r\n" + String(repeating: "𠮷", count: 600)
        let book = prefix + "尾。下一句。"
        SpeechProgress.save(for: id, segment: 2, location: prefix.utf16.count)
        reader.startAfterConsent(.resumeProgress, text: String(repeating: "旧段。\n", count: 10_000), source: .fixture(id))
        reader.stop()
        XCTAssertEqual(reader.totalSegments, 0)
        XCTAssertEqual(progress?.segment, 2)
        reader.startAfterConsent(.resumeProgress, text: book, source: .fixture(id))
        try await waitUntil { reader.isPlaying && audio.requests.count >= 2 }
        XCTAssertEqual(reader.totalSegments, 4)
        XCTAssertEqual(reader.currentSegment, 2)
        XCTAssertEqual(reader.currentLocation, prefix.utf16.count)
        XCTAssertEqual(progress, .init(segment: 2, location: prefix.utf16.count))
        XCTAssertEqual(audio.requests, ["尾。", "下一句。"])
    }

    func testRestartWhileReadingEPUBOnlyCachesAndPlaysNewExtraction() async throws {
        let old = Locator(href: URL(string: "old.xhtml")!, mediaType: .xhtml)
        let new = Locator(href: URL(string: "new.xhtml")!, mediaType: .xhtml)
        let reading = XCTestExpectation(description: "旧书首段已拼接，等待读取下一段")
        SpeechProgress.save(for: id, segment: 1, location: 4)
        let first = reader.startExtractingAfterConsent(.restart, source: .fixture(id, format: .epub)) {
            let value = await EPUBSpeechContent.extract(from: ScriptedEPUBContent { @Sendable index in
                if index == 1 {
                    reading.fulfill()
                    // 模拟取消时仍交付当前元素的迭代器。
                    try? await Task.sleep(for: .seconds(5))
                } else if index > 1 {
                    XCTFail("取消后不应再读下一段")
                    return nil
                }
                return SVGContentElement(locator: old, svg: "<svg/>", caption: "旧段。")
            })
            XCTAssertNil(value)
            return value
        } onContent: { _ in XCTFail("不能缓存旧正文或锚点") }
        await fulfillment(of: [reading], timeout: 3)
        var cached: EPUBSpeechContent?
        let second = reader.startExtractingAfterConsent(.resumeProgress, source: .fixture(id, format: .epub)) {
            await EPUBSpeechContent.extract(from: ScriptedEPUBContent { @Sendable index in
                guard index < 2 else { return nil }
                return SVGContentElement(locator: new, svg: "<svg/>", caption: index == 0 ? "🎨。" : "新段。")
            })
        } onContent: { cached = $0 }
        await first.value
        await second.value
        try await waitUntil { reader.isPlaying }
        XCTAssertTrue(first.isCancelled)
        XCTAssertEqual(cached?.text, "🎨。\n新段。")
        XCTAssertEqual(cached?.anchors, [.init(offset: 0, locator: new), .init(offset: 4, locator: new)])
        XCTAssertEqual(audio.requests, ["新段。"])
        XCTAssertEqual(progress, .init(segment: 1, location: 4))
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
        try await assertReleased()
        XCTAssertEqual(system.calls.filter { $0 }.count, 2)
        XCTAssertEqual(system.calls.first, true)
        XCTAssertEqual(system.calls.last, false)
    }

    func testLockedKeychainKeepsAuthorizedPrefetchAndFurtherSegmentsPlaying() async throws {
        let first = try await start()
        try await waitUntil { audio.requests.count == 2 }
        audio.key = nil
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.isPlaying && reader.currentSegment == 1 && audio.requests.count == 3 }
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        reader.audioPlayerDidFinishPlaying(try XCTUnwrap(audio.players.last), successfully: true)
        try await waitUntil { reader.isPlaying && reader.currentSegment == 2 }
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(audio.keys, ["test", "test", "test"])
        reader.audioPlayerDidFinishPlaying(try XCTUnwrap(audio.players.last), successfully: true)
        try await waitUntil { reader.state == .idle }
        XCTAssertNil(progress)
        assertCredentialReleased()
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        XCTAssertEqual(reader.state, .failed(FishAudioError.missingKey.localizedDescription))
        XCTAssertEqual(audio.requests.count, 3)
    }

    func testBlankKeychainDoesNotRevokeAuthorizedPausedJumpOrVoiceChange() async throws {
        _ = try await start()
        try await waitUntil { audio.requests.count == 2 }
        audio.key = " \n"
        reader.pause()
        reader.pageTurn(to: 6, for: .fixture(id))
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(progress?.segment, 0)
        reader.voice = "changed-voice"
        reader.resume()
        try await waitUntil { reader.isPlaying && reader.currentSegment == 2 }
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(audio.keys.last, "test")
        XCTAssertEqual(audio.voices.last, "changed-voice")
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
    }

    func testExtractionCapturesAuthorizedKeyBeforeDeviceLocks() async throws {
        let extraction = reader.startExtractingAfterConsent(.resumeProgress, source: .fixture(id, format: .epub)) {
            XCTAssertEqual(self.audio.keyReads, 1)
            await Task.yield()
            return EPUBSpeechContent(text: self.text, anchors: [])
        }
        // 确认返回即锁屏，提取任务尚未有机会开始。
        XCTAssertEqual(audio.keyReads, 1)
        audio.key = nil
        await extraction.value
        try await waitUntil { reader.isPlaying && audio.requests.count == 2 }
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(audio.keys, ["test", "test"])
    }

    func testStopAndRemovalReleaseCredentialAndCannotAuthorizeAnotherSession() async throws {
        for remove in [false, true] {
            audio.key = "test"
            reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
            try await waitUntil { reader.isPlaying }
            XCTAssertTrue(hasSessionCredential)
            if remove { reader.stopIfRemoved(id) } else { reader.stop() }
            assertCredentialReleased()
            let count = audio.requests.count
            audio.key = nil
            reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
            XCTAssertEqual(reader.state, .failed(FishAudioError.missingKey.localizedDescription))
            XCTAssertEqual(audio.requests.count, count)
            assertCredentialReleased()
        }
    }

    func testClearingKeyStopsAuthorizedSessionOnlyAfterSuccessfulDeletion() async throws {
        _ = try await start()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "speech-clear-\(UUID().uuidString)"))
        let failed = SpeechKeySettings(keychain: SpeechKeychain(defaults: defaults, remove: { _ in errSecAuthFailed }))
        failed.clear()
        if failed.status == .cleared { reader.stop() }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertTrue(hasSessionCredential)
        let cleared = SpeechKeySettings(keychain: SpeechKeychain(defaults: defaults, remove: { _ in errSecSuccess }))
        cleared.clear()
        XCTAssertEqual(cleared.status, .cleared)
        if cleared.status == .cleared { reader.stop() }
        XCTAssertEqual(reader.state, .idle)
        assertCredentialReleased()
    }

    func testStoppedExtractionCannotRestoreCredentialOrOverwriteNewSession() async throws {
        let started = XCTestExpectation(description: "提取已开始")
        var finish: CheckedContinuation<EPUBSpeechContent?, Never>?
        let old = reader.startExtractingAfterConsent(.resumeProgress, source: .fixture(id, format: .epub)) {
            started.fulfill()
            return await withCheckedContinuation { finish = $0 }
        }
        await fulfillment(of: [started], timeout: 3)
        XCTAssertTrue(hasSessionCredential)
        reader.stop()
        assertCredentialReleased()
        audio.key = "replacement"
        reader.startAfterConsent(.resumeProgress, text: "新段。", source: .fixture(id))
        try await waitUntil { reader.isPlaying }
        finish?.resume(returning: EPUBSpeechContent(text: "旧段。", anchors: []))
        await old.value
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(audio.requests, ["新段。"])
        XCTAssertEqual(audio.keys, ["replacement"])
    }

    func testFailedFinalSegmentDoesNotClearOrAdvance() async throws {
        SpeechProgress.save(for: id, segment: 2, location: 6)
        let player = try await start()
        reader.audioPlayerDidFinishPlaying(player, successfully: false)
        try await waitUntil { !reader.isActive }
        try await assertFailure()
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        XCTAssertEqual(audio.requests, ["丙。"])
    }

    func testUnsuccessfulFinishDoesNotTryAnotherSegment() async throws {
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.audioPlayerDidFinishPlaying(player, successfully: false)
        try await waitUntil { !reader.isActive }
        try await assertFailure()
        XCTAssertEqual(progress?.segment, 0)
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(audio.players.count, 1)
    }

    func testFinishingSegmentWaitsForInFlightPrefetchWithoutResending() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading && reader.currentSegment == 1 }
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        XCTAssertEqual(audio.players.count, 1)
        try await waitUntil { !system.active }
        audio.finishRequest(2)
        try await waitUntil { reader.isPlaying && audio.requests.count >= 3 }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "丙。"])
        XCTAssertTrue(audio.cancelledRequests.isEmpty)
        XCTAssertEqual(system.calls, [true, false, true])
    }

    func testFailedPrefetchRetriesExactlyOnceAndContinuesPlaying() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading }
        audio.finishRequest(2, error: FishAudioError.invalidKey)
        try await waitUntil { reader.isPlaying && audio.requests.count >= 4 }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "乙。", "丙。"])
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
    }

    func testJumpCancelsTransferredPrefetchAndIgnoresLateAudio() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading }
        reader.jump(toOffset: 6)
        try await waitUntil { reader.isPlaying && reader.currentSegment == 2 }
        audio.finishRequest(2)
        try await waitUntil { audio.cancelledRequests.contains(2) }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "丙。"])
        XCTAssertEqual(audio.players.count, 2)
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
    }

    func testStopCancelsTransferredPrefetchAndKeepsNextUnreadBookmark() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading }
        reader.stop()
        audio.finishRequest(2)
        try await waitUntil { audio.cancelledRequests.contains(2) }
        try await assertReleased()
        XCTAssertEqual(reader.state, .idle)
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(audio.players.count, 1)
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
    }

    func testReadingAndPreviewShareFreeModelCreditFailureWithoutFallback() async throws {
        audio.heldRequests = [1, 2]
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { audio.hasPendingRequest(1) }
        audio.finishRequest(1, error: FishAudioError.insufficientCredit)
        let failure = FishAudioError.insufficientCredit.localizedDescription
        try await waitUntil { reader.state == .failed(failure) }
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { audio.hasPendingRequest(2) }
        audio.finishRequest(2, error: FishAudioError.insufficientCredit)
        try await waitUntil { reader.preview.state == .failed(failure) }
        XCTAssertEqual(reader.state, .failed(failure))
        XCTAssertEqual(audio.requests, ["甲。", SpeechVoicePreview.sample])
        XCTAssertEqual(audio.models, ["s3-pro-free", "s3-pro-free"])
        XCTAssertTrue(audio.players.isEmpty)
    }

    func testPreviewUsesOnlyFixedSampleAndLeavesBookPausedAtSamePosition() async throws {
        let book = try await start()
        try await waitUntil { audio.requests.count == 2 }
        book.currentTime = 12
        let saved = progress
        let voice = FishVoice.featured[0]
        reader.previewAfterConsent(voice)
        try await waitUntil { reader.preview.state == .playing(voice) }
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(audio.requests, ["甲。", "乙。", SpeechVoicePreview.sample])
        XCTAssertEqual(audio.models.last, "s3-pro-free")
        XCTAssertEqual(audio.voices.last, voice.id)
        XCTAssertEqual(reader.voice, FishAudioClient.defaultVoiceID)
        let sample = try XCTUnwrap(audio.players.last)
        reader.preview.audioPlayerDidFinishPlaying(sample, successfully: true)
        try await waitUntil { reader.preview.state == .idle && !system.active }
        XCTAssertTrue(sample.stopped)
        XCTAssertFalse(book.stopped)
        XCTAssertEqual(reader.segmentTime?.elapsed, 12)
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(progress, saved)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(book.plays, 2)
    }

    func testPreviewMissingKeyDoesNotPauseAndDeniedScopePreservesBookmark() async throws {
        let book = try await start()
        try await waitUntil { audio.requests.count == 2 }
        let saved = progress
        audio.key = " "
        reader.previewAfterConsent(.defaultVoice)
        XCTAssertEqual(reader.preview.state, .failed(FishAudioError.missingKey.localizedDescription))
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(audio.requests.count, 2)
        audio.key = "test"
        audio.heldRequests = [3]
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { audio.hasPendingRequest(3) }
        audio.finishRequest(3, error: FishAudioError.missingScope)
        try await waitUntil { reader.preview.state == .failed(FishAudioError.missingScope.localizedDescription) }
        XCTAssertEqual(progress, saved)
        XCTAssertEqual(reader.state, .paused)
        reader.resume()
        try await waitUntil { book.plays == 2 }
        XCTAssertEqual(reader.preview.state, .idle)
    }

    func testLatePreviewCannotReplaceNewOneOrResumeAfterInterruption() async throws {
        audio.heldRequests = [1]
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { audio.hasPendingRequest(1) }
        let voice = FishVoice.featured[1]
        reader.previewAfterConsent(voice)
        try await waitUntil { reader.preview.state == .playing(voice) }
        audio.finishRequest(1)
        try await waitUntil { audio.cancelledRequests.contains(1) }
        XCTAssertEqual(reader.preview.state, .playing(voice))
        XCTAssertEqual(audio.players.count, 1)
        interrupt(.began)
        interrupt(.ended, shouldResume: true)
        XCTAssertEqual(reader.preview.state, .idle)
        XCTAssertEqual(reader.state, .idle)
        try await assertReleased()
    }

    func testPreviewDuringBookLoadingKeepsPauseOnVoiceChangeAndLateAudio() async throws {
        audio.heldRequests = [1, 3]
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { audio.hasPendingRequest(1) }
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { reader.preview.state == .playing(.defaultVoice) }
        reader.voice = FishVoice.featured[0].id
        XCTAssertTrue(audio.players[0].stopped)
        XCTAssertEqual(reader.preview.state, .idle)
        try await waitUntil { audio.hasPendingRequest(3) }
        audio.finishRequest(1)
        audio.finishRequest(3)
        try await waitUntil { reader.state == .paused }
        XCTAssertEqual(audio.players.map(\.plays), [1, 0])
        XCTAssertNil(progress)
        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.voices.last, reader.voice)
    }

    func testStopDuringPreviewActivationReleasesEvenIfSystemReturnsLate() async throws {
        system.block(on: 1)
        defer { system.unblock() }
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { system.calls == [true] }
        reader.stop()
        system.unblock()
        try await waitUntil { system.calls == [true, false] }
        XCTAssertEqual(reader.preview.state, .idle)
        XCTAssertEqual(audio.players.first?.plays, 0)
        try await assertReleased()
    }

    func testFailedPreviewDoesNotExposeTransportDetailsOrReplaceReadingFailure() async throws {
        reader.startAfterConsent(.resumeProgress, text: "", source: .fixture(id))
        let failure = reader.state
        audio.heldRequests = [1]
        reader.previewAfterConsent(.defaultVoice)
        try await waitUntil { audio.hasPendingRequest(1) }
        audio.finishRequest(1, error: FishAudioError.transport("internal details"))
        try await waitUntil { reader.preview.state == .failed("无法连接语音服务，请检查网络后重试。") }
        XCTAssertEqual(reader.state, failure)
        XCTAssertEqual(reader.source?.bookID, id)
        XCTAssertNil(progress)
    }

    func testChangingVoiceReplacesOnlyWaitingSegmentAndItsPrefetch() async throws {
        audio.heldRequests = [2, 3]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        // 空白同默认音色等效；不可取消或重复预取。
        reader.voice = "  "
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading }
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        try await waitUntil { !system.active }
        reader.voice = "  new-voice  "
        try await waitUntil { audio.hasPendingRequest(3) }
        audio.finishRequest(2)
        try await waitUntil { audio.cancelledRequests.contains(2) }
        XCTAssertEqual(reader.state, .loading)
        XCTAssertEqual(audio.players.count, 1)
        audio.finishRequest(3)
        try await waitUntil { reader.isPlaying && audio.requests.count >= 4 }
        let defaultVoice = FishAudioClient.defaultVoiceID
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "乙。", "丙。"])
        XCTAssertEqual(audio.voices, [defaultVoice, defaultVoice, "new-voice", "new-voice"])
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        XCTAssertEqual(system.calls, [true, false, true])
    }

    func testVoiceChangeWhilePlayingKeepsPlayerAndDiscardsOldVoicePrefetch() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.voice = "new-voice"
        audio.finishRequest(2)
        try await waitUntil { audio.cancelledRequests.contains(2) }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertFalse(first.stopped)
        XCTAssertEqual(audio.players.count, 1)
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.isPlaying && audio.requests.count >= 4 }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "乙。", "丙。"])
        XCTAssertEqual(audio.voices.suffix(2), ["new-voice", "new-voice"])
    }

    func testResumeFindsOldBookmarkByUTF16LocationInsteadOfOldSegmentNumber() async throws {
        let oldFirst = String(repeating: "𠮷", count: 600)
        let book = oldFirst + String(repeating: "乙", count: 100) + "旧断点所在句。"
        SpeechProgress.save(for: id, segment: 1, location: oldFirst.utf16.count + 100)
        reader.startAfterConsent(.resumeProgress, text: book, source: .fixture(id))
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.totalSegments, 3)
        XCTAssertEqual(reader.currentSegment, 2)
        XCTAssertEqual(audio.requests, ["旧断点所在句。"])
        XCTAssertEqual(progress, .init(segment: 2, location: oldFirst.utf16.count + 100))
    }

    func testResumeBeforeFirstTextFallsBackToFirstSegmentStart() async throws {
        SpeechProgress.save(for: id, segment: 1, location: 0)
        reader.startAfterConsent(.resumeProgress, text: "　甲。\n乙。", source: .fixture(id))
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.requests.first, "甲。")
        XCTAssertEqual(progress, .init(segment: 0, location: 1))
    }

    func testNextSynthesisFailureReleasesSessionAndKeepsUnreadSegment() async throws {
        audio.heldRequests = [2]
        let player = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        audio.failure = .synthesize
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        try await waitUntil { reader.state == .loading }
        audio.finishRequest(2, error: FishAudioError.invalidKey)
        try await waitUntil { !reader.isActive }
        try await assertFailure()
        XCTAssertEqual(reader.state, .failed(FishAudioError.invalidKey.localizedDescription))
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "乙。"])
        XCTAssertEqual(system.calls, [true, false])
    }

    func testDecodeFailureCancelsPrefetchAndIgnoresLateSuccess() async throws {
        audio.blockPrefetch = true
        let player = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.audioPlayerDecodeErrorDidOccur(player, error: nil)
        reader.audioPlayerDidFinishPlaying(player, successfully: true)
        try await waitUntil { audio.prefetchCancelled }
        try await assertFailure()
        XCTAssertEqual(reader.failureTitle, "音频解码失败")
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
    }

    func testPreparationAndPlayFailuresDoNotOverwriteBookmarkOrPrefetch() async throws {
        for failure in [PlaybackStub.Failure.prepare, .play] {
            audio.failure = failure
            SpeechProgress.save(for: id, segment: 1, location: 4)
            reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
            try await waitUntil { reader.state != .loading }
            try await assertFailure()
            XCTAssertEqual(audio.players.last?.plays, failure == .prepare ? 0 : 1)
            reader.stop()
            XCTAssertEqual(progress, .init(segment: 1, location: 4))
        }
        XCTAssertEqual(audio.requests, ["乙。", "乙。"])
        XCTAssertEqual(system.calls, [true, false, true, false])
    }

    func testSynthesisCancellationWithoutStopAndInvalidAudioReleaseLoadingState() async throws {
        for failure in [PlaybackStub.Failure.cancelRequest, .invalidData] {
            audio.failure = failure
            SpeechProgress.save(for: id, segment: 1, location: 4)
            reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
            try await waitUntil { reader.state != .loading }
            try await assertFailure()
            XCTAssertEqual(progress?.location, 4)
        }
        XCTAssertTrue(system.calls.isEmpty)
        XCTAssertEqual(audio.requests, ["乙。", "乙。"])
    }

    func testActivationFailureDoesNotPlayOrPrefetch() async throws {
        system.fail(on: 1)
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { reader.state != .loading }
        try await assertFailure()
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
        try await waitUntil { reader.state != .loading }
        try await assertFailure()
        XCTAssertEqual(progress?.segment, 0)
    }

    func testPlaybackButtonResumesExistingPlayerWithoutPromptOrKeyRead() async throws {
        let player = try await start()
        audio.key = nil
        XCTAssertNil(reader.request())
        XCTAssertEqual(reader.state, .paused)
        XCTAssertNil(reader.request())
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(player.plays, 2)
        XCTAssertEqual(audio.keyReads, 1)
    }

    func testPausedPageTurnWaitsForResumeAndIgnoresPreviousPlayer() async throws {
        let old = try await start()
        try await waitUntil { audio.requests.count == 2 }
        reader.pause()
        reader.pageTurn(to: 6, for: .fixture(id))
        reader.audioPlayerDidFinishPlaying(old, successfully: true)
        reader.audioPlayerDecodeErrorDidOccur(old, error: nil)
        try await waitUntil { reader.state != .loading }
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(reader.currentSegment, 2)
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
        XCTAssertEqual(progress, .init(segment: 0, location: 0))

        XCTAssertNil(reader.request())
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "丙。"])
        XCTAssertEqual(audio.players.map(\.plays), [1, 1])
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
    }

    func testInterruptionDuringNextSynthesisWaitsForResumeAndFinishesInOrder() async throws {
        try await stallNextSegment()
        interrupt(.began)
        interrupt(.ended)
        audio.finishRequest(2)
        try await waitUntil { reader.state != .loading }
        XCTAssertEqual(reader.state, .paused)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        XCTAssertEqual(audio.players.map(\.plays), [1, 0])
        XCTAssertEqual(progress, .init(segment: 1, location: 3))

        reader.resume()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(reader.currentSegment, 1)
        let second = try XCTUnwrap(audio.players.last)
        reader.audioPlayerDidFinishPlaying(second, successfully: true)
        try await waitUntil { reader.isPlaying && reader.currentSegment == 2 }
        XCTAssertEqual(audio.requests, ["甲。", "乙。", "丙。"])
        XCTAssertEqual(audio.players.map(\.plays), [1, 1, 1])
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        reader.audioPlayerDidFinishPlaying(try XCTUnwrap(audio.players.last), successfully: true)
        try await waitUntil { reader.state == .idle }
        XCTAssertNil(progress)
    }

    func testHeadphonesUnpluggedDuringHandoffAndLateAudioAfterRestart() async throws {
        try await stallNextSegment()
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
        ])
        try await waitUntil { !system.active && !UIApplication.shared.isIdleTimerDisabled }
        XCTAssertEqual(audio.players.map(\.plays), [1])
        XCTAssertEqual(progress, .init(segment: 1, location: 3))
        reader.stop()
        reader.startAfterConsent(.restart, text: "新段。", source: .fixture(id))
        try await waitUntil { reader.isPlaying }
        audio.finishRequest(2)
        try await waitUntil { audio.cancelledRequests.contains(2) }
        XCTAssertEqual(audio.players.map(\.plays), [1, 1])
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
        reader.audioPlayerDidFinishPlaying(try XCTUnwrap(audio.players.last), successfully: true)
        try await waitUntil { reader.state == .idle }
        XCTAssertNil(progress)
    }

    private func stallNextSegment() async throws {
        audio.heldRequests = [2]
        let first = try await start()
        try await waitUntil { audio.hasPendingRequest(2) }
        reader.audioPlayerDidFinishPlaying(first, successfully: true)
        try await waitUntil { reader.state == .loading && reader.currentSegment == 1 }
        XCTAssertEqual(audio.requests, ["甲。", "乙。"])
    }

    func testJumpIgnoresPreviousPlayerAndFailedTargetDoesNotReplaceProgress() async throws {
        let old = try await start()
        audio.failure = .play
        reader.jump(toOffset: 6)
        reader.audioPlayerDidFinishPlaying(old, successfully: true)
        reader.audioPlayerDecodeErrorDidOccur(old, error: nil)
        try await waitUntil { reader.state != .loading }
        try await assertFailure()
        XCTAssertEqual(audio.players.count, 2)
        reader.stop()
        XCTAssertEqual(progress, .init(segment: 0, location: 0))
    }

    func testStopDuringActivationReleasesLateSuccessWithoutPlayingOrWritingProgress() async throws {
        system.block(on: 1)
        defer { system.unblock() }
        SpeechProgress.save(for: id, segment: 1, location: 4)
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { system.calls == [true] }
        XCTAssertNil(reader.request())
        XCTAssertEqual(reader.state, .idle)
        XCTAssertEqual(reader.request(), .confirm(.resumeProgress))
        system.unblock()
        try await waitUntil { system.calls == [true, false] }
        try await assertReleased()
        XCTAssertEqual(audio.players.first?.plays, 0)
        XCTAssertEqual(audio.requests, ["乙。"])
        XCTAssertEqual(progress, .init(segment: 1, location: 4))
    }

    func testJumpDuringActivationOnlyPlaysAndSavesTheTarget() async throws {
        system.block(on: 1)
        defer { system.unblock() }
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { system.calls == [true] }
        reader.jump(toOffset: 6)
        try await waitUntil { audio.players.count == 2 }
        XCTAssertNil(progress)
        system.unblock()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.players.map(\.plays), [0, 1])
        XCTAssertEqual(audio.requests, ["甲。", "丙。"])
        XCTAssertEqual(progress, .init(segment: 2, location: 6))
        XCTAssertTrue(system.active)
        reader.stop()
        try await assertReleased()
    }

    func testLateActivationErrorCannotFailConfirmedRestart() async throws {
        system.block(on: 1)
        defer { system.unblock() }
        system.fail(on: 1)
        SpeechProgress.save(for: id, segment: 1, location: 3)
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { system.calls == [true] }
        reader.startAfterConsent(.restart, text: text, source: .fixture(id))
        try await waitUntil { audio.players.count == 2 }
        XCTAssertNil(progress)
        XCTAssertEqual(system.calls, [true])
        system.unblock()
        try await waitUntil { reader.state != .loading }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertEqual(audio.players.map(\.plays), [0, 1])
        XCTAssertEqual(progress?.segment, 0)
        XCTAssertEqual(system.calls, [true, true])
        XCTAssertTrue(system.active)
    }

    func testRestartWaitsForDeactivationAndSkipsCancelledQueuedActivation() async throws {
        system.block(on: 2)
        defer { system.unblock() }
        _ = try await start()
        reader.stop()
        try await waitUntil { system.calls == [true, false] }
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { audio.players.count == 2 }
        reader.startAfterConsent(.restart, text: text, source: .fixture(id))
        try await waitUntil { audio.players.count == 3 }
        XCTAssertEqual(system.calls, [true, false])
        XCTAssertEqual(audio.players.map(\.plays), [1, 0, 0])
        system.unblock()
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertEqual(audio.players.map(\.plays), [1, 0, 1])
        XCTAssertTrue(system.active)
    }

    func testInterruptionResumesOnlyOnceAndOnlyWithPermission() async throws {
        let player = try await start()
        interrupt(.began)
        interrupt(.ended)
        interrupt(.ended, shouldResume: true)
        XCTAssertEqual(reader.state, .paused)
        try await waitUntil { !system.active }
        XCTAssertEqual(system.calls, [true, false])
        reader.resume()
        try await waitUntil { reader.isPlaying }
        interrupt(.began)
        interrupt(.ended, shouldResume: true)
        interrupt(.ended, shouldResume: true)
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(player.plays, 3)
        XCTAssertEqual(system.calls.filter { $0 }.count, 3)
        XCTAssertTrue(system.active)
        XCTAssertEqual(audio.keyReads, 1)
        XCTAssertEqual(progress?.segment, 0)
    }

    func testStopDuringInterruptionRecoveryCannotReplayOrKeepSession() async throws {
        system.block(on: 3)
        defer { system.unblock() }
        let player = try await start()
        interrupt(.began)
        try await waitUntil { !system.active }
        interrupt(.ended, shouldResume: true)
        try await waitUntil { system.calls == [true, false, true] }
        XCTAssertEqual(reader.state, .loading)
        reader.stop()
        system.unblock()
        try await waitUntil { system.calls == [true, false, true, false] }
        try await assertReleased()
        XCTAssertEqual(reader.state, .idle)
        XCTAssertEqual(player.plays, 1)
        XCTAssertEqual(progress?.segment, 0)
    }

    func testInterruptionWhileActivatingPreservesUnplayedBookmarkUntilResume() async throws {
        system.block(on: 1)
        defer { system.unblock() }
        SpeechProgress.save(for: id, segment: 1, location: 4)
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { system.calls == [true] }
        interrupt(.began)
        system.unblock()
        try await waitUntil { system.calls == [true, false] && !system.active }
        XCTAssertEqual(reader.state, .paused)
        XCTAssertEqual(progress?.location, 4)
        XCTAssertEqual(audio.players.first?.plays, 0)
        interrupt(.ended, shouldResume: true)
        try await waitUntil { reader.isPlaying }
        XCTAssertEqual(audio.players.first?.plays, 1)
        XCTAssertEqual(progress?.location, 3)
        XCTAssertEqual(system.calls, [true, false, true])
    }

    func testFailedReactivationReleasesPreviouslyActiveSession() async throws {
        system.fail(on: 3)
        let player = try await start()
        interrupt(.began)
        try await waitUntil { !system.active }
        interrupt(.ended, shouldResume: true)
        try await waitUntil { !reader.isActive }
        try await assertFailure()
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertEqual(player.plays, 1)
        XCTAssertEqual(progress?.segment, 0)
    }

    func testTransientDeactivationFailureRetriesAfterPlayerStops() async throws {
        system.fail(on: 2)
        _ = try await start()
        reader.stop()
        try await assertReleased()
        XCTAssertEqual(system.calls, [true, false, false])
        XCTAssertEqual(reader.state, .idle)
        XCTAssertEqual(progress?.segment, 0)
    }

    func testLateReleaseOnlyDeactivatesAfterLastOwnerStops() async throws {
        let old = UUID(), current = UUID()
        try await session.activate(for: old)
        try await session.activate(for: current)
        await session.release(old)
        XCTAssertEqual(system.calls, [true, true])
        XCTAssertTrue(system.active)
        await session.release(current)
        XCTAssertEqual(system.calls, [true, true, false])
        XCTAssertFalse(system.active)
    }

    func testOldReleaseAndRetryCannotDeactivateAnotherOwner() async throws {
        let old = UUID(), current = UUID()
        try await session.activate(for: old)
        system.block(on: 2)
        defer { system.unblock() }
        system.fail(on: 2)
        let cleanup = Task { await session.release(old) }
        try await waitUntil { system.calls.count >= 2 }
        system.unblock()
        try await session.activate(for: current)
        await cleanup.value
        await session.release(old)
        XCTAssertEqual(system.calls, [true, false, true])
        XCTAssertTrue(system.active)
        await session.release(current)
        XCTAssertEqual(system.calls, [true, false, true, false])
        XCTAssertFalse(system.active)
    }

    private func interrupt(_ type: AVAudioSession.InterruptionType, shouldResume: Bool = false) {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: type.rawValue,
            AVAudioSessionInterruptionOptionKey: shouldResume ? AVAudioSession.InterruptionOptions.shouldResume.rawValue : 0,
        ])
    }

    // 只检查私有可选值是否为空，不读取或输出凭据内容。
    private var hasSessionCredential: Bool {
        guard let field = Mirror(reflecting: reader).children.first(where: { $0.label == "sessionKey" }) else {
            XCTFail("凭据生命周期检查未找到对应字段")
            return false
        }
        return !Mirror(reflecting: field.value).children.isEmpty
    }

    private func assertCredentialReleased(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(hasSessionCredential, "结束会话必须释放持有的凭据", file: file, line: line)
    }

    private var progress: SpeechProgress.Record? { SpeechProgress.load(for: id) }

    private func start() async throws -> StubPlayer {
        reader.startAfterConsent(.resumeProgress, text: text, source: .fixture(id))
        try await waitUntil { reader.state != .loading }
        XCTAssertTrue(reader.isPlaying)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        return try XCTUnwrap(audio.players.first)
    }

    private func assertFailure() async throws {
        guard case .failed = reader.state else { return XCTFail("未报告播放失败") }
        assertCredentialReleased()
        try await assertReleased()
    }

    private func assertReleased() async throws {
        try await waitUntil { !system.active }
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        XCTAssertFalse(system.active)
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
    enum Failure { case synthesize, cancelRequest, invalidData, prepare, play }
    var failure: Failure?
    var key: String? = "test"
    var keyReads = 0
    var requests: [String] = []
    var voices: [String] = []
    var models: [String] = []
    var keys: [String] = []
    var heldRequests: Set<Int> = []
    var cancelledRequests: Set<Int> = []
    private var pending: [Int: CheckedContinuation<Void, Error>] = [:]

    func hasPendingRequest(_ number: Int) -> Bool { pending[number] != nil }

    func finishRequest(_ number: Int, error: Error? = nil) {
        guard let work = pending.removeValue(forKey: number) else { return XCTFail("请求未在等待") }
        if let error { work.resume(throwing: error) } else { work.resume() }
    }

    func finishAllRequests() {
        for number in Array(pending.keys) { finishRequest(number) }
    }

    var players: [StubPlayer] = []
    var blockPrefetch = false
    var prefetchCancelled = false

    func readKey() -> String? {
        keyReads += 1
        return key
    }

    func synthesize(text: String, apiKey: String, voiceID: String, model: String) async throws -> Data {
        requests.append(text)
        keys.append(apiKey)
        voices.append(voiceID)
        models.append(model)
        let number = requests.count
        defer { if Task.isCancelled { cancelledRequests.insert(number) } }
        if heldRequests.contains(number) {
            // 有意忽略取消，直到测试主动放行，用来模拟旧合成结果迟到。
            try await withCheckedThrowingContinuation { pending[number] = $0 }
        }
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
    override var duration: TimeInterval { 60 }
    private var elapsed: TimeInterval = 0
    override var currentTime: TimeInterval { get { elapsed } set { elapsed = newValue } }
    var canPrepare = true
    var canPlay = true
    var stopped = false
    var plays = 0
    override func prepareToPlay() -> Bool { canPrepare }
    override func play() -> Bool { plays += 1; return canPlay }
    override func pause() {}
    override func stop() { stopped = true }
}

/// 在生产队列上阻塞指定一次系统调用；锁只保护记录，绝不跨越等待。
private final class SessionStub: Sendable {
    private struct State {
        var calls: [Bool] = []
        var active = false
        var blockedCall: Int?
        var failedCall: Int?
    }

    private let state = Mutex(State())
    private let gate = DispatchSemaphore(value: 0)
    var calls: [Bool] { state.withLock { $0.calls } }
    var active: Bool { state.withLock { $0.active } }
    func block(on call: Int) { state.withLock { $0.blockedCall = call } }
    func fail(on call: Int) { state.withLock { $0.failedCall = call } }
    func unblock() { gate.signal() }

    func setActive(_ value: Bool) throws {
        XCTAssertFalse(Thread.isMainThread)
        let (block, fail) = state.withLock {
            $0.calls.append(value)
            return ($0.calls.count == $0.blockedCall, $0.calls.count == $0.failedCall)
        }
        if block, gate.wait(timeout: .now() + 5) == .timedOut {
            XCTFail("音频会话替身未被释放")
            throw URLError(.timedOut)
        }
        if fail { throw URLError(.unknown) }
        state.withLock { $0.active = value }
    }
}
