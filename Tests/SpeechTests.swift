import Foundation
import SwiftUI
import XCTest

@testable import AIReader

extension SpeechSource {
    static func fixture(_ id: UUID, format: BookFormat = .txt, page: Int? = nil) -> SpeechSource {
        SpeechSource(book: Book(id: id, title: "测试书", format: format, storedFileName: "sample"), pageIndex: page)
    }
}

final class SpeechTests: XCTestCase {
    @MainActor
    func testProgressSaveLoadAndClear() {
        let bookId = UUID()
        defer { SpeechProgress.clear(for: bookId) }
        XCTAssertNil(SpeechProgress.load(for: bookId))
        SpeechProgress.save(for: bookId, segment: 3, location: 128)
        XCTAssertEqual(SpeechProgress.load(for: bookId), .init(segment: 3, location: 128))
        SpeechProgress.clear(for: bookId)
        XCTAssertNil(SpeechProgress.load(for: bookId))
    }

    @MainActor
    func testSegmentIndexFindsSegmentContainingOffset() {
        let speech = SpeechReader()
        // 无分段时返回 nil。
        XCTAssertNil(speech.segmentIndex(containing: 0))
        // 通过 start 注入分段需密钥；这里验证二分查找在空分段下的安全边界。
        XCTAssertNil(speech.segmentIndex(containing: 100))
    }

    @MainActor
    func testSegmentIndexReturnsNilBeforeFirstSegment() {
        // 首段起点之前的偏移（如正文前空白）不应被误判为第 0 段。
        let segments = [
            SpeechSegment(text: "第一句。", location: 3),
            SpeechSegment(text: "第二句。", location: 12),
        ]
        XCTAssertNil(SpeechReader.segmentIndex(containing: 0, in: segments))
        XCTAssertNil(SpeechReader.segmentIndex(containing: 2, in: segments))
        // 首段起点与段内偏移命中。
        XCTAssertEqual(SpeechReader.segmentIndex(containing: 3, in: segments), 0)
        XCTAssertEqual(SpeechReader.segmentIndex(containing: 11, in: segments), 0)
        // 段边界命中下一段，最后一段之后的偏移仍落在最后一段。
        XCTAssertEqual(SpeechReader.segmentIndex(containing: 12, in: segments), 1)
        XCTAssertEqual(SpeechReader.segmentIndex(containing: 99, in: segments), 1)
    }

    @MainActor
    func testSegmentIndexHandlesSegmentsWithLeadingWhitespace() {
        // 换行分隔成两个段落，首段前有空白导致首段 location > 0。
        let details = SpeechSegmenter.details(of: "  第一句。\n\n第二句。")
        XCTAssertEqual(details.count, 2)
        XCTAssertGreaterThan(details.first?.location ?? 0, 0)
        // offset 小于首段起点时不应被误判为第 0 段。
        XCTAssertNil(SpeechReader.segmentIndex(containing: 0, in: details))
        XCTAssertEqual(SpeechReader.segmentIndex(containing: details[0].location, in: details), 0)
        XCTAssertEqual(SpeechReader.segmentIndex(containing: details[1].location, in: details), 1)
    }

    @MainActor
    func testVoiceFallsBackToDefaultWhenBlank() {
        let speech = SpeechReader()
        speech.voice = "   "
        XCTAssertEqual(speech.voice, FishAudioClient.defaultVoiceID)
        speech.voice = "  custom-voice-id  "
        XCTAssertEqual(speech.voice, "custom-voice-id")
    }

    @MainActor
    func testRestartAndClearProgressResetBookmark() {
        let bookId = UUID()
        defer { SpeechProgress.clear(for: bookId) }
        SpeechProgress.save(for: bookId, segment: 7, location: 640)
        XCTAssertNotNil(SpeechProgress.load(for: bookId))
        SpeechProgress.clear(for: bookId)
        XCTAssertNil(SpeechProgress.load(for: bookId), "清除后应从头开始")
    }

    func testSegmentationKeepsAllCharactersAndSplitsSentences() {
        let text = "第一句。第二句！\n\n第三句？"
        let segments = SpeechSegmenter.segments(of: text, maxLength: 100)
        XCTAssertEqual(segments, ["第一句。第二句！", "第三句？"])
        XCTAssertEqual(segments.joined(), "第一句。第二句！第三句？")
    }

    func testSegmentationHardSplitsLongSentenceWithoutDroppingText() {
        let text = String(repeating: "长", count: 25)
        let segments = SpeechSegmenter.segments(of: text, maxLength: 10)
        XCTAssertEqual(segments, [String(repeating: "长", count: 10), String(repeating: "长", count: 10), String(repeating: "长", count: 5)])
    }

    func testSegmentationSkipsWhitespaceOnlyText() {
        XCTAssertEqual(SpeechSegmenter.segments(of: " \n\t "), [])
    }

    func testDetailsPreservesOffsetsAndParagraphBounds() {
        let text = "第一句。第二句！\n\n第三句？"
        let details = SpeechSegmenter.details(of: text, maxLength: 100)
        XCTAssertEqual(details.map(\.text), ["第一句。第二句！", "第三句？"])
        XCTAssertEqual(details.map(\.location), [0, 10])
    }

    func testDetailsHardSplitOffsetsAddUp() {
        let text = String(repeating: "长", count: 25)
        let details = SpeechSegmenter.details(of: text, maxLength: 10)
        XCTAssertEqual(details.map(\.text), [String(repeating: "长", count: 10), String(repeating: "长", count: 10), String(repeating: "长", count: 5)])
        XCTAssertEqual(details.map(\.location), [0, 10, 20])
    }

    func testDetailsDropsParagraphSeparatorsFromSpokenText() {
        let text = "第一段。\n\n第二段。"
        let details = SpeechSegmenter.details(of: text)
        XCTAssertEqual(details.map(\.text), ["第一段。", "第二段。"])
    }

    func testEmojiSegmentationKeepsTextAndUsesUTF16Offsets() {
        let original = "👨‍👩‍👦👨‍👩‍👦👨‍👩‍👦"
        let details = SpeechSegmenter.details(of: original, maxLength: 2)

        XCTAssertEqual(details.map(\.text), ["👨‍👩‍👦👨‍👩‍👦", "👨‍👩‍👦"])
        XCTAssertEqual(details.map(\.text).joined(), original)
        // 每个连字 emoji 在 UTF-16 中占 8 个单元，第二段从 16 开始。
        XCTAssertEqual(details.map(\.location), [0, 16])
    }

    func testCRLFParagraphsSplitAndCRLFOnlyIsEmpty() {
        let details = SpeechSegmenter.details(of: "第一段。\r\n第二段。")
        XCTAssertEqual(details.count, 2)
        XCTAssertEqual(details.map(\.text), ["第一段。", "第二段。"])
        XCTAssertEqual(details.map(\.location), [0, 6])
        // 只有一个 CRLF 时没有可朗读文本。
        XCTAssertEqual(SpeechSegmenter.segments(of: "\r\n"), [])
    }

    func testInspectKeyUsesAuthorizationAndParsesScopes() async throws {
        let session = makeSession { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/apikey/self")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
            let body = #"{"key_type":"scoped","effective_scopes":["tts:write"]}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let client = FishAudioClient(session: session)
        let info = try await client.inspectKey("sk-test")
        XCTAssertEqual(info.keyType, "scoped")
        XCTAssertTrue(info.canSynthesize)
    }

    func testSynthesizeUsesFreeModelAndParsesAudio() async throws {
        let session = makeSession { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/v1/tts")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
            XCTAssertEqual(request.value(forHTTPHeaderField: "model"), "s3-pro-free")
            let body = try XCTUnwrap(request.httpBody ?? bodyText(from: request.httpBodyStream))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(json["text"] as? String, "你好")
            XCTAssertEqual(json["format"] as? String, "mp3")
            XCTAssertEqual(json["reference_id"] as? String, FishAudioClient.defaultVoiceID)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data([1, 2, 3]))
        }
        let client = FishAudioClient(session: session)
        let audio = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: FishAudioClient.defaultVoiceID)
        XCTAssertEqual(audio, Data([1, 2, 3]))
    }

    func testSynthesizeMapsErrorStatuses() async {
        for (status, expected) in [(401, FishAudioError.invalidKey), (402, .insufficientCredit), (403, .missingScope), (429, .rateLimited)] {
            let session = makeSession { request in
                (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data())
            }
            let client = FishAudioClient(session: session)
            do {
                _ = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: "voice")
                XCTFail("HTTP \(status) 应抛出错误")
            } catch let error as FishAudioError {
                XCTAssertEqual(error, expected)
            } catch {
                XCTFail("意外错误：\(error)")
            }
        }
    }

    func testExplicitModelCannotEnablePaidRequestOrFallbackAfterCreditFailure() async {
        var attempts = 0
        let session = makeSession { request in
            attempts += 1
            XCTAssertEqual(request.value(forHTTPHeaderField: "model"), "s3-pro-free")
            return (HTTPURLResponse(url: request.url!, statusCode: 402, httpVersion: nil, headerFields: nil)!, Data())
        }
        let client = FishAudioClient(session: session)
        do {
            _ = try await client.synthesize(text: "自造短句", apiKey: "test-placeholder", voiceID: FishVoice.defaultVoice.id, model: "s3-pro")
            XCTFail("额度不足应直接失败")
        } catch {
            XCTAssertEqual(error as? FishAudioError, .insufficientCredit)
        }
        XCTAssertEqual(attempts, 1, "额度不足不应重试或回退到其他模型")
        XCTAssertTrue(FishAudioError.insufficientCredit.localizedDescription.contains("未切换到付费模型"))
        XCTAssertFalse(FishAudioError.insufficientCredit.localizedDescription.contains("免费模型可继续使用"))
    }

    func testSynthesizeRetriesTransientNetworkFailure() async throws {
        var attempts = 0
        let session = makeSession { request in
            attempts += 1
            if attempts < 2 {
                throw URLError(.timedOut)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data([9]))
        }
        let client = FishAudioClient(session: session)
        let audio = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: "voice")
        XCTAssertEqual(audio, Data([9]))
        XCTAssertEqual(attempts, 2)
    }

    func testSynthesizeRetriesServerErrorThenFails() async {
        var attempts = 0
        let session = makeSession { request in
            attempts += 1
            XCTAssertEqual(request.value(forHTTPHeaderField: "model"), "s3-pro-free")
            return (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!, Data())
        }
        let client = FishAudioClient(session: session)
        do {
            _ = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: "voice")
            XCTFail("503 应抛出错误")
        } catch let error as FishAudioError {
            XCTAssertEqual(error, .server(503))
        } catch {
            XCTFail("意外错误：\(error)")
        }
        XCTAssertEqual(attempts, 3, "5xx 应重试 3 次后失败")
    }

    func testUnauthorizedIsNotRetried() async {
        var attempts = 0
        let session = makeSession { request in
            attempts += 1
            return (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let client = FishAudioClient(session: session)
        do {
            _ = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: "voice")
            XCTFail("401 应抛出错误")
        } catch let error as FishAudioError {
            XCTAssertEqual(error, .invalidKey)
        } catch {
            XCTFail("意外错误：\(error)")
        }
        XCTAssertEqual(attempts, 1, "401 不应重试")
    }

    func testSynthesizeThrowsCancellationErrorWithoutRetry() async {
        var attempts = 0
        let session = makeSession { request in
            attempts += 1
            throw URLError(.cancelled)
        }
        let client = FishAudioClient(session: session)
        do {
            _ = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: "voice")
            XCTFail("取消应抛出 CancellationError")
        } catch is CancellationError {
            // 预期：URLSession 取消不被包装成可重试的 FishAudioError。
        } catch let error as FishAudioError {
            XCTFail("取消不应被包装为 FishAudioError：\(error)")
        } catch {
            XCTFail("意外错误：\(error)")
        }
        XCTAssertEqual(attempts, 1, "取消后不应重试")
    }

    func testSynthesizeDisablesCacheAndSetsNoStoreHeader() async throws {
        let session = makeSession { request in
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertEqual(request.timeoutInterval, 120, accuracy: 0.001)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data([1]))
        }
        let client = FishAudioClient(session: session)
        _ = try await client.synthesize(text: "你好", apiKey: "sk-test", voiceID: "voice")
    }

    func testTimeoutIsDistinctFromGenericTransportErrors() async {
        let client = FishAudioClient(session: makeSession { _ in throw URLError(.timedOut) })
        do {
            _ = try await client.inspectKey("test")
            XCTFail("应提示超时")
        } catch {
            XCTAssertEqual(error as? FishAudioError, .timedOut)
        }
    }

    func testInspectKeyDisablesCacheAndUsesShortTimeout() async throws {
        let session = makeSession { request in
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertEqual(request.timeoutInterval, 15, accuracy: 0.001)
            let body = #"{"key_type":"scoped","effective_scopes":["tts:write"]}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let client = FishAudioClient(session: session)
        let info = try await client.inspectKey("sk-test")
        XCTAssertTrue(info.canSynthesize)
    }

    @MainActor
    func testStartWithBlankTextFailsFast() {
        let speech = SpeechReader(loadKey: { XCTFail("空正文无需再次读取 Key"); return nil })
        speech.startAfterConsent(.resumeProgress, text: " \n\t ", source: .fixture(UUID()))
        XCTAssertEqual(speech.state, .failed("没有可朗读的内容。"))
        XCTAssertFalse(speech.isActive)
    }

    @MainActor
    func testMissingKeyPreventsStartRetryAndRestart() {
        for key in [nil, "", "  "] as [String?] {
            let speech = SpeechReader(loadKey: { key })
            for state in [SpeechReader.State.idle, .failed("模拟失败")] {
                speech.state = state
                XCTAssertEqual(speech.request(), .missingKey)
                XCTAssertEqual(speech.request(.restart), .missingKey)
                XCTAssertEqual(speech.state, state)
            }
        }
    }

    @MainActor
    func testCancellingConsentPreservesPlaybackAndProgress() {
        let id = UUID()
        defer { SpeechProgress.clear(for: id) }
        SpeechProgress.save(for: id, segment: 1, location: 6)
        let speech = SpeechReader(loadKey: { "sk-test" })
        var prompt: SpeechReader.Prompt?
        let dialogs = SpeechStartDialogs(
            speech: speech, prompt: Binding(get: { prompt }, set: { prompt = $0 }), source: .fixture(id)
        ) { _ in
            XCTFail("取消不得准备或发送正文")
        }
        for state in [SpeechReader.State.idle, .failed("模拟失败"), .playing, .paused, .loading] {
            speech.state = state
            if !speech.isActive {
                prompt = speech.request()
                XCTAssertEqual(prompt, .confirm(.resumeProgress))
                dialogs.isConfirming.wrappedValue = false
                XCTAssertNil(prompt)
            }
            prompt = speech.request(.restart)
            XCTAssertEqual(prompt, .confirm(.restart))
            XCTAssertTrue(dialogs.isConfirming.wrappedValue)
            dialogs.isConfirming.wrappedValue = false
            XCTAssertNil(prompt)
            XCTAssertEqual(speech.state, state)
            XCTAssertEqual(SpeechProgress.load(for: id), .init(segment: 1, location: 6))
        }
    }

    @MainActor
    func testSpeechAccessibilitySeparatesActionsFromPlaybackStatus() {
        let speech = SpeechReader(loadKey: { XCTFail("读取辅助功能说明不需要 Key"); return nil })
        XCTAssertEqual(speech.actionLabel(forPage: false), "朗读本书")
        XCTAssertEqual(speech.actionLabel(forPage: true), "朗读当前页")
        XCTAssertEqual(speech.accessibilityStatus, "")

        speech.state = .loading
        XCTAssertEqual(speech.accessibilityStatus, "正在准备朗读")
        speech.currentSegment = 1
        speech.totalSegments = 3
        for (state, action, status) in [
            (SpeechReader.State.loading, "停止朗读", "正在准备朗读"),
            (.playing, "暂停朗读", "正在朗读"),
            (.paused, "继续朗读", "已暂停")
        ] {
            speech.state = state
            XCTAssertEqual(speech.actionLabel(forPage: true), action)
            XCTAssertEqual(speech.actionLabel(forPage: false), action)
            XCTAssertEqual(speech.accessibilityStatus, "\(status)，第 2 段，共 3 段")
        }
        speech.state = .failed("模拟失败")
        XCTAssertEqual(speech.actionLabel(forPage: true), "朗读当前页")
        XCTAssertEqual(speech.actionLabel(forPage: false), "朗读本书")
        XCTAssertEqual(speech.accessibilityStatus, "朗读失败")
    }

    @MainActor
    func testPlaybackControlsDoNotPromptOrReadKey() {
        let speech = SpeechReader(loadKey: { XCTFail("播放控制不需要 Key"); return nil })
        for state in [SpeechReader.State.playing, .paused, .loading] {
            speech.state = state
            XCTAssertNil(speech.request())
        }
        XCTAssertEqual(speech.state, .idle)
    }

    @MainActor
    func testConfirmedRestartRechecksKeyAndTextBeforeClearingProgress() {
        let id = UUID()
        defer { SpeechProgress.clear(for: id) }
        SpeechProgress.save(for: id, segment: 1, location: 6)
        var key: String? = "sk-test"
        let speech = SpeechReader(loadKey: { key })
        XCTAssertEqual(speech.request(.restart), .confirm(.restart))
        key = nil
        speech.startAfterConsent(.restart, text: "模拟正文", source: .fixture(id))
        XCTAssertEqual(speech.state, .failed(FishAudioError.missingKey.localizedDescription))
        XCTAssertEqual(SpeechProgress.load(for: id), .init(segment: 1, location: 6))
        key = "sk-test"
        speech.startAfterConsent(.restart, text: "", source: .fixture(id))
        XCTAssertEqual(speech.state, .failed("没有可朗读的内容。"))
        XCTAssertEqual(SpeechProgress.load(for: id), .init(segment: 1, location: 6))
    }

    @MainActor
    func testConfirmedRestartSendsPageBeginningWhileNormalStartResumes() async throws {
        let id = UUID()
        defer { SpeechProgress.clear(for: id) }
        for mode in [SpeechReader.StartMode.resumeProgress, .restart] {
            SpeechProgress.save(for: id, segment: 1, location: 6)
            let sent = XCTestExpectation(description: "离线拦截首段请求")
            let session = makeSession { request in
                let data = try XCTUnwrap(request.httpBody ?? bodyText(from: request.httpBodyStream))
                let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertEqual(body["text"] as? String, mode == .restart ? "本页首段。" : "本页次段。")
                sent.fulfill()
                return (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
            }
            let speech = SpeechReader(client: FishAudioClient(session: session), loadKey: { "sk-test" })
            defer { speech.stop() }
            guard case .confirm(let confirmed) = speech.request(mode) else { return XCTFail("应先要求确认") }
            speech.startAfterConsent(confirmed, text: "本页首段。\n本页次段。", source: .fixture(id))
            await fulfillment(of: [sent], timeout: 5)
            XCTAssertEqual(speech.currentSegment, mode == .restart ? 0 : 1)
            XCTAssertEqual(SpeechProgress.load(for: id)?.segment, mode == .restart ? nil : 1)
        }
    }

    @MainActor
    func testEPUBStopBeforeExtractionStarts() async {
        var keyReads = 0
        let speech = SpeechReader(loadKey: { keyReads += 1; return "sk-test" })
        let task = speech.startExtractingAfterConsent(.resumeProgress, source: .fixture(UUID(), format: .epub)) {
            XCTFail("停止后不应开始提取")
            return nil
        } onContent: { _ in XCTFail("停止后不应更新缓存") }
        XCTAssertEqual(speech.state, .loading)
        speech.stop()
        await task.value
        XCTAssertEqual(speech.state, .idle)
        XCTAssertEqual(keyReads, 1, "已确认时同步取Key，立即停止后不再读取")
    }

    @MainActor
    func testEPUBGlobalAndMenuStopDiscardLateRestart() async {
        let id = UUID()
        defer { SpeechProgress.clear(for: id) }
        SpeechProgress.save(for: id, segment: 1, location: 6)
        for useMainButton in [true, false] {
            var keyReads = 0
            let speech = SpeechReader(loadKey: { keyReads += 1; return "sk-test" })
            let delayed = DelayedEPUBExtraction()
            let task = speech.startExtractingAfterConsent(.restart, source: .fixture(id, format: .epub), extract: delayed.extract) { _ in
                XCTFail("停止后不应更新正文或锚点")
            }
            await fulfillment(of: [delayed.started], timeout: 5)
            if useMainButton {
                XCTAssertNil(speech.request())
            } else {
                speech.stop() // 全局停止和菜单停止的共用路径
            }
            delayed.finish("旧正文。")
            await task.value
            XCTAssertEqual(speech.state, .idle)
            XCTAssertEqual(keyReads, 1, "仅确认后提取前读取，迟到任务不再读取")
            XCTAssertEqual(SpeechProgress.load(for: id), .init(segment: 1, location: 6))
        }
    }

    @MainActor
    func testEPUBLateFailureCannotDisplaceConfirmedRestart() async {
        let id = UUID()
        var keyReads = 0
        let speech = SpeechReader(loadKey: { keyReads += 1; return "sk-test" })
        let first = DelayedEPUBExtraction()
        let old = speech.startExtractingAfterConsent(.resumeProgress, source: .fixture(id, format: .epub), extract: first.extract) { _ in
            XCTFail("旧请求不应更新缓存")
        }
        await fulfillment(of: [first.started], timeout: 5)
        XCTAssertEqual(speech.request(.restart), .confirm(.restart))
        XCTAssertFalse(old.isCancelled, "弹出确认框不应中止原请求")
        let second = DelayedEPUBExtraction()
        let restart = speech.startExtractingAfterConsent(.restart, source: .fixture(id, format: .epub), extract: second.extract) { _ in
            XCTFail("已停止的重读不应更新缓存")
        }
        await fulfillment(of: [second.started], timeout: 5)
        first.finish(nil)
        await old.value
        XCTAssertEqual(speech.state, .loading)
        speech.stop()
        XCTAssertTrue(restart.isCancelled, "旧任务返回不能清除新任务的取消句柄")
        second.finish("新正文。")
        await restart.value
        XCTAssertEqual(keyReads, 3, "两次确认后的提取与重读预检各读取一次")
        XCTAssertEqual(speech.state, .idle)
    }

    @MainActor
    func testEPUBRapidResumeIgnoresLateRestartAfterNewRequest() async {
        let id = UUID()
        defer { SpeechProgress.clear(for: id) }
        SpeechProgress.save(for: id, segment: 1, location: 6)
        let sent = XCTestExpectation(description: "仅新请求从断点开始")
        let session = makeSession { request in
            let data = try XCTUnwrap(request.httpBody ?? bodyText(from: request.httpBodyStream))
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(body["text"] as? String, "新书次段。")
            sent.fulfill()
            return (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        var keyReads = 0
        let speech = SpeechReader(client: FishAudioClient(session: session), loadKey: { keyReads += 1; return "sk-test" })
        defer { speech.stop() }
        let first = DelayedEPUBExtraction()
        let old = speech.startExtractingAfterConsent(.restart, source: .fixture(id, format: .epub), extract: first.extract) { _ in
            XCTFail("旧结果覆盖了新缓存")
        }
        await fulfillment(of: [first.started], timeout: 5)
        XCTAssertNil(speech.request())
        XCTAssertEqual(speech.request(), .confirm(.resumeProgress))
        var cached: String?
        let current = speech.startExtractingAfterConsent(.resumeProgress, source: .fixture(id, format: .epub)) {
            EPUBSpeechContent(text: "新书首段。\n新书次段。", anchors: [])
        } onContent: { cached = $0.text }
        await current.value
        await fulfillment(of: [sent], timeout: 5)
        first.finish("旧书首段。")
        await old.value
        XCTAssertEqual(keyReads, 3, "两次确认后的提取各一次，加新请求预检一次")
        XCTAssertEqual(cached, "新书首段。\n新书次段。")
        XCTAssertEqual(speech.currentSegment, 1)
        XCTAssertEqual(SpeechProgress.load(for: id), .init(segment: 1, location: 6))
    }

    @MainActor
    func testEPUBExtractionFailureAllowsConfirmedRetry() async {
        let id = UUID()
        defer { SpeechProgress.clear(for: id) }
        SpeechProgress.save(for: id, segment: 1, location: 6)
        let sent = XCTestExpectation(description: "重新确认重读后合成首段")
        let session = makeSession { request in
            sent.fulfill()
            return (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let speech = SpeechReader(client: FishAudioClient(session: session), loadKey: { "sk-test" })
        defer { speech.stop() }
        let failed = speech.startExtractingAfterConsent(.restart, source: .fixture(id, format: .epub), extract: { nil }) { _ in
            XCTFail("提取失败不能缓存正文")
        }
        await failed.value
        XCTAssertEqual(speech.state, .failed("没有可朗读的内容。"))
        XCTAssertEqual(speech.request(), .confirm(.resumeProgress))
        XCTAssertEqual(speech.request(.restart), .confirm(.restart))
        XCTAssertEqual(SpeechProgress.load(for: id)?.segment, 1)
        let retry = speech.startExtractingAfterConsent(.restart, source: .fixture(id, format: .epub)) {
            EPUBSpeechContent(text: "重读首段。\n重读次段。", anchors: [])
        } onContent: { _ in }
        await retry.value
        await fulfillment(of: [sent], timeout: 5)
        XCTAssertEqual(speech.currentSegment, 0)
        XCTAssertNil(SpeechProgress.load(for: id))
    }

    private func makeSession(handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) -> URLSession {
        StubURLProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

}

/// 手动指定返回顺序，即使任务已取消也返回指定结果。
@MainActor
private final class DelayedEPUBExtraction {
    let started = XCTestExpectation(description: "已挂起 EPUB 提取")
    private var continuation: CheckedContinuation<EPUBSpeechContent?, Never>?

    func extract() async -> EPUBSpeechContent? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            started.fulfill()
        }
    }

    func finish(_ text: String?) {
        continuation?.resume(returning: text.map { EPUBSpeechContent(text: $0, anchors: []) })
        continuation = nil
    }
}

private func bodyText(from stream: InputStream?) -> Data? {
    guard let stream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let read = stream.read(&buffer, maxLength: buffer.count)
        if read <= 0 { break }
        data.append(buffer, count: read)
    }
    return data.isEmpty ? nil : data
}

private final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
