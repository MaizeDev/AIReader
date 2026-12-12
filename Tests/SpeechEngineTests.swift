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
