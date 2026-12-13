import XCTest

@testable import AIReader

@MainActor
final class SpeechSettingsTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suiteName = "AIReaderTests.speech.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("无法创建测试用 UserDefaults")
        }
        return (defaults, suiteName)
    }

    private func makeVoices() -> [SpeechVoice] {
        [
            SpeechVoice(id: "zh.standard", name: "婷婷", languageCode: "zh-CN", quality: .standard),
            SpeechVoice(id: "zh.enhanced", name: "语音 1（中文）", languageCode: "zh-CN", quality: .enhanced),
            SpeechVoice(id: "zh.enhanced", name: "语音 1（中文）", languageCode: "zh-CN", quality: .enhanced),
            SpeechVoice(id: "en.standard", name: "Samantha", languageCode: "en-US", quality: .standard),
            SpeechVoice(id: "yue.standard", name: "善怡", languageCode: "yue-CN", quality: .standard),
        ]
    }

    private func makeSentence(
        text: String = "第一句话。",
        languageCode: String = "zh-CN"
    ) -> Sentence {
        Sentence(
            id: UUID(),
            orderIndex: 0,
            originalText: text,
            languageCode: languageCode,
            sourceLocator: "txt://paragraph/0",
            sourceUTF16Offset: 0,
            sourceUTF16Length: text.utf16.count,
            segmentationVersion: Sentence.segmentationVersion
        )
    }

    // MARK: - 语速

    func testRateIsClampedToSliderRange() {
        XCTAssertEqual(SpeechRate.clamped(0.1), SpeechRate.minimum)
        XCTAssertEqual(SpeechRate.clamped(0.9), SpeechRate.maximum)
        XCTAssertEqual(SpeechRate.clamped(.nan), SpeechRate.standard)
        XCTAssertEqual(SpeechRate.clamped(.infinity), SpeechRate.maximum)
    }

    func testRateSnapsToSliderSteps() {
        XCTAssertEqual(SpeechRate.clamped(0.522), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SpeechRate.clamped(0.574), 0.55, accuracy: 0.0001)
        XCTAssertEqual(SpeechRate.clamped(0.5), 0.5)
    }

    func testRateLabelUsesStandardSpeedAsOneX() {
        XCTAssertEqual(SpeechRate.label(0.5), "1.0x")
        XCTAssertEqual(SpeechRate.label(0.4), "0.8x")
        XCTAssertEqual(SpeechRate.label(0.7), "1.4x")
    }

    // MARK: - 语言与声音目录

    func testLanguagePrefixNormalizesCodes() {
        XCTAssertEqual(SpeechLanguage.prefix(of: "zh-Hans-CN"), "zh")
        XCTAssertEqual(SpeechLanguage.prefix(of: "EN_us"), "en")
        XCTAssertEqual(SpeechLanguage.prefix(of: "zh"), "zh")
        XCTAssertEqual(SpeechLanguage.prefix(of: ""), "")
        XCTAssertEqual(SpeechLanguage.displayName(for: "zh"), "中文")
        XCTAssertEqual(SpeechLanguage.displayName(for: "en"), "英文")
    }

    func testPrefixesKeepFirstAppearanceOrderWithoutDuplicates() {
        let prefixes = SpeechLanguage.prefixes(in: ["zh-CN", "en-US", "zh-TW", "en-GB", ""])
        XCTAssertEqual(prefixes, ["zh", "en"])
    }

    func testVoiceCatalogFiltersByLanguageAndDropsDuplicateIdentifiers() {
        let voices = SpeechVoiceCatalog.voices(matching: "zh-CN", in: makeVoices())
        XCTAssertEqual(voices.map(\.id), ["zh.enhanced", "zh.standard"])
    }

    func testVoiceCatalogPutsHigherQualityFirst() {
        let voices = SpeechVoiceCatalog.voices(matching: "zh", in: makeVoices())
        XCTAssertEqual(voices.first?.quality, .enhanced)
    }

    func testVoiceCatalogIgnoresUnrelatedLanguage() {
        XCTAssertTrue(SpeechVoiceCatalog.voices(matching: "fr", in: makeVoices()).isEmpty)
        XCTAssertTrue(SpeechVoiceCatalog.voices(matching: "", in: makeVoices()).isEmpty)
    }

    func testResolvedVoicePrefersStoredThenHighestQuality() {
        let voices = makeVoices()
        XCTAssertEqual(
            SpeechVoiceCatalog.resolvedVoice(for: "zh", storedIdentifier: "zh.standard", in: voices)?.id,
            "zh.standard"
        )
        // 保存的声音已被系统删除时退回该语言最高音质的声音，而不是没有声音。
        XCTAssertEqual(
            SpeechVoiceCatalog.resolvedVoice(for: "zh", storedIdentifier: "removed.voice", in: voices)?.id,
            "zh.enhanced"
        )
        XCTAssertNil(SpeechVoiceCatalog.resolvedVoice(for: "fr", storedIdentifier: nil, in: voices))
    }

    // MARK: - 偏好

    func testPreferencesNormalizeKeysAndClampRate() {
        let preferences = SpeechPreferences(
            rate: 5,
            voiceIdentifiers: ["zh-CN": "zh.enhanced", "en_US": "en.standard", "": "ignored"]
        )

        XCTAssertEqual(preferences.rate, SpeechRate.maximum)
        XCTAssertEqual(preferences.voiceIdentifiers, ["zh": "zh.enhanced", "en": "en.standard"])
        XCTAssertEqual(preferences.voiceIdentifier(for: "zh-Hans"), "zh.enhanced")
        XCTAssertNil(preferences.voiceIdentifier(for: "fr"))
    }

    func testPreferencesClearVoiceWithNilIdentifier() {
        var preferences = SpeechPreferences(voiceIdentifiers: ["zh": "zh.enhanced"])
        preferences.setVoiceIdentifier(nil, for: "zh-CN")
        XCTAssertNil(preferences.voiceIdentifier(for: "zh"))
        XCTAssertEqual(preferences.voiceIdentifiers, [:])
    }

    func testPreferencesStoreRoundTrip() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SpeechPreferencesStore(defaults: defaults)

        XCTAssertEqual(store.load(), SpeechPreferences())

        var preferences = store.load()
        preferences.setRate(0.7)
        preferences.setVoiceIdentifier("zh.enhanced", for: "zh")
        store.save(preferences)

        XCTAssertEqual(store.load(), preferences)
    }

    // MARK: - 播放控制器

    func testRatePersistsAcrossControllerInstances() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = ReadingPlaybackController(
            provider: FakeTTSProvider(),
            preferencesStore: SpeechPreferencesStore(defaults: defaults)
        )
        first.setRate(0.7)

        let second = ReadingPlaybackController(
            provider: FakeTTSProvider(),
            preferencesStore: SpeechPreferencesStore(defaults: defaults)
        )
        XCTAssertEqual(second.rate, 0.7)
        XCTAssertEqual(second.rateLabel, "1.4x")
    }

    func testSelectedVoiceIsPassedToProvider() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let provider = FakeTTSProvider()
        let controller = ReadingPlaybackController(
            provider: provider,
            preferencesStore: SpeechPreferencesStore(defaults: defaults),
            voices: makeVoices()
        )

        controller.selectVoice(identifier: "zh.standard", for: "zh-CN")
        XCTAssertEqual(controller.selectedVoice(for: "zh")?.id, "zh.standard")
        XCTAssertTrue(controller.isVoiceSelected(SpeechVoice(
            id: "zh.standard", name: "婷婷", languageCode: "zh-CN", quality: .standard
        )))

        controller.play(sentences: [makeSentence()], startingAt: nil)

        XCTAssertEqual(provider.requests.last?.voiceIdentifier, "zh.standard")
    }

    func testStaleSavedVoiceFallsBackToInstalledVoice() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(["zh": "removed.voice"], forKey: "tts.voiceIdentifiers")

        let provider = FakeTTSProvider()
        let controller = ReadingPlaybackController(
            provider: provider,
            preferencesStore: SpeechPreferencesStore(defaults: defaults),
            voices: makeVoices()
        )
        controller.play(sentences: [makeSentence()], startingAt: nil)

        XCTAssertEqual(provider.requests.last?.voiceIdentifier, "zh.enhanced")
    }

    func testStoredVoiceIsUsedBeforeVoiceCatalogLoads() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(["zh": "zh.standard"], forKey: "tts.voiceIdentifiers")

        let provider = FakeTTSProvider()
        let controller = ReadingPlaybackController(
            provider: provider,
            preferencesStore: SpeechPreferencesStore(defaults: defaults)
        )
        controller.play(sentences: [makeSentence()], startingAt: nil)

        XCTAssertEqual(provider.requests.last?.voiceIdentifier, "zh.standard")
    }

    func testSpeedDescriptionFollowsRate() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let controller = ReadingPlaybackController(
            provider: FakeTTSProvider(),
            preferencesStore: SpeechPreferencesStore(defaults: defaults)
        )

        XCTAssertEqual(controller.speedDescription, "1.0x 标准")
        controller.setRate(0.4)
        XCTAssertEqual(controller.speedDescription, "0.8x 慢速")
        controller.setRate(0.7)
        XCTAssertEqual(controller.speedDescription, "1.4x 快速")
    }
}

@MainActor
private final class FakeTTSProvider: TTSProvider {
    var onDidFinish: ((UUID) -> Void)?
    var onFailure: ((String) -> Void)?
    var onCachedAudioFailure: ((TTSRequest) -> Void)?
    var onInterruptionBegan: (() -> Void)?
    var onInterruptionEnded: ((Bool) -> Void)?
    var onOutputRouteDisconnected: (() -> Void)?

    private(set) var requests: [TTSRequest] = []
    private(set) var prepareCount = 0

    func prepareForPlayback() { prepareCount += 1 }

    func speak(_ request: TTSRequest) {
        requests.append(request)
    }

    func pause() {}

    func resume() -> Bool { true }

    func cancel() {}

    func stop() {}
}
