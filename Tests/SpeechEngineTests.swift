import XCTest

@testable import AIReader

@MainActor
final class SpeechEngineTests: XCTestCase {
    private func makeVoice(
        name: String = "Meijia",
        languageCode: String = "zh-CN",
        engine: SpeechEngine = .appleSystem
    ) -> SpeechVoice {
        SpeechVoice(
            id: "\(engine.rawValue).\(name)",
            name: name,
            languageCode: languageCode,
            quality: .standard,
            engine: engine
        )
    }

    func testProvidersHaveStableIdentifiers() {
        XCTAssertEqual(SpeechEngine.appleSystem.providerID, "apple.system")
        XCTAssertEqual(SpeechEngine.sherpaONNX.providerID, "sherpa.onnx")
        XCTAssertEqual(SpeechEngine.remoteServer.providerID, "ai.reader.server")
        XCTAssertEqual(Set(SpeechEngine.allCases.map(\.providerID)).count, SpeechEngine.allCases.count)
    }

    func testSystemProviderIdentifierMatchesCacheKeyConstant() {
        // 缓存键里的引擎标识必须和声音模型一致，否则接新引擎后旧音频永远不会命中。
        XCTAssertEqual(AppleSystemTTSProvider.providerID, SpeechEngine.appleSystem.providerID)
    }

    func testEngineVoiceFiltering() {
        let voices = [
            makeVoice(name: "Meijia"),
            makeVoice(name: "Kokoro", engine: .sherpaONNX),
            makeVoice(name: "Tingting", languageCode: "zh-TW"),
        ]

        XCTAssertEqual(
            SpeechVoiceCatalog.voices(for: .appleSystem, matching: "zh", in: voices).map(\.name),
            // 目录按名称升序排列（localizedStandardCompare），不按输入顺序。
            ["Meijia", "Tingting"]
        )
        XCTAssertEqual(
            SpeechVoiceCatalog.voices(for: .sherpaONNX, matching: "zh", in: voices).map(\.name),
            ["Kokoro"]
        )
        XCTAssertTrue(
            SpeechVoiceCatalog.voices(for: .remoteServer, matching: "zh", in: voices).isEmpty
        )
    }

    func testAvailableEnginesOnlyListsThoseWithVoices() {
        let voices = [
            makeVoice(name: "Meijia"),
            makeVoice(name: "Kokoro", engine: .sherpaONNX),
        ]

        XCTAssertEqual(SpeechVoiceCatalog.engines(in: voices), [.appleSystem, .sherpaONNX])
        XCTAssertEqual(SpeechVoiceCatalog.engines(in: []), [])
    }

    func testMenuTitleDistinguishesEngineVoices() {
        XCTAssertEqual(makeVoice(name: "Meijia").menuTitle, "Meijia")
        XCTAssertEqual(
            makeVoice(name: "Kokoro", engine: .sherpaONNX).menuTitle,
            "Kokoro · 本地开源模型"
        )
    }

    func testDefaultEngineForVoicesIsAppleSystem() {
        let voice = SpeechVoice(id: "x", name: "x", languageCode: "en-US", quality: .standard)
        XCTAssertEqual(voice.engine, .appleSystem)
    }
}

@MainActor
final class SpeechVoiceMergeTests: XCTestCase {
    private func voice(_ id: String, name: String, engine: SpeechEngine = .appleSystem) -> SpeechVoice {
        SpeechVoice(id: id, name: name, languageCode: "zh-CN", quality: .standard, engine: engine)
    }

    func testEmptyScanKeepsExistingVoices() {
        // 系统语音资源还没准备好时扫描结果为空，不能把已经选好的声音列表清掉。
        let existing = [voice("a", name: "Meijia"), voice("b", name: "Tingting")]
        XCTAssertEqual(SpeechVoiceCatalog.merging([], into: existing), existing)
    }

    func testScanReplacesMatchingVoiceAndAppendsNewOnes() {
        let existing = [
            voice("a", name: "Meijia"),
            voice("gone", name: "已卸载声音"),
        ]
        let scanned = [
            voice("a", name: "Meijia"),
            voice("c", name: "Kokoro", engine: .sherpaONNX),
        ]

        let merged = SpeechVoiceCatalog.merging(scanned, into: existing)

        XCTAssertEqual(merged.map(\.id), ["gone", "a", "c"])
        XCTAssertEqual(merged.last?.engine, .sherpaONNX)
    }

    func testSameIdentifierOnAnotherEngineIsNotDeduplicated() {
        let existing = [voice("shared", name: "Meijia")]
        let scanned = [voice("shared", name: "Kokoro", engine: .sherpaONNX)]

        let merged = SpeechVoiceCatalog.merging(scanned, into: existing)

        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(Set(merged.map(\.engine)), [.appleSystem, .sherpaONNX])
    }

    func testMergeIntoEmptyListJustAdoptsScan() {
        let scanned = [voice("a", name: "Meijia")]
        XCTAssertEqual(SpeechVoiceCatalog.merging(scanned, into: []), scanned)
    }
}

@MainActor
final class DefaultVoiceSelectionTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "AIReaderTests.default.\(UUID().uuidString)"
        return UserDefaults(suiteName: suiteName) ?? .standard
    }

    func testNoStoredIdentifierMeansSystemDefault() {
        let defaults = makeDefaults()
        let controller = ReadingPlaybackController(preferencesStore: SpeechPreferencesStore(defaults: defaults))

        XCTAssertTrue(controller.isUsingDefaultVoice(for: "zh"))

        controller.selectVoice(identifier: "com.apple.ttsbundle.Ting-Ting", for: "zh")
        XCTAssertFalse(controller.isUsingDefaultVoice(for: "zh"))
        XCTAssertTrue(controller.isUsingDefaultVoice(for: "en"))

        // 选回系统默认后，该项在菜单里重新打勾。
        controller.selectVoice(identifier: nil, for: "zh")
        XCTAssertTrue(controller.isUsingDefaultVoice(for: "zh"))
    }

    func testEngineScopedVoiceQueryOnlyReturnsThatEngine() {
        let voices = [
            SpeechVoice(id: "a", name: "Meijia", languageCode: "zh-CN", quality: .standard),
            SpeechVoice(id: "b", name: "Kokoro", languageCode: "zh-CN", quality: .standard, engine: .sherpaONNX),
        ]
        let controller = ReadingPlaybackController(
            preferencesStore: SpeechPreferencesStore(defaults: makeDefaults()),
            voices: voices
        )

        XCTAssertEqual(controller.voices(for: "zh", engine: .sherpaONNX).map(\.name), ["Kokoro"])
        XCTAssertEqual(controller.voices(for: "zh", engine: .appleSystem).map(\.name), ["Meijia"])
        XCTAssertTrue(controller.voices(for: "zh", engine: .remoteServer).isEmpty)
    }
}
