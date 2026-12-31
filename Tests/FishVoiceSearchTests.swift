import XCTest

@testable import AIReader

@MainActor
final class FishVoiceSearchTests: XCTestCase {
    func testSavedNameIsBoundToIDAndBuiltInNamesTakePrecedence() throws {
        let voice = FishVoice(id: String(repeating: "a", count: 32), title: "清晨", languages: ["zh"], traits: [])
        let data = try JSONEncoder().encode(voice)
        XCTAssertEqual(SpeechVoicePreference.resolve(id: voice.id, online: data), voice)
        let custom = SpeechVoicePreference.resolve(id: "  legacy-custom ", online: data)
        XCTAssertEqual(custom.id, "legacy-custom")
        XCTAssertEqual(custom.title, "自定义音色")
        XCTAssertEqual(SpeechVoicePreference.resolve(id: " ", online: data), .defaultVoice)
        XCTAssertEqual(SpeechVoicePreference.resolve(id: FishVoice.featured[0].id, online: data), FishVoice.featured[0])
        XCTAssertEqual(SpeechVoicePreference.resolve(id: voice.id, online: Data([0])).title, "自定义音色")
    }

    func testRejectsKeyLikeSearchInputLocally() {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        search.query = " SK-FISH-…"
        search.loadNext()
        XCTAssertFalse(search.loading)
        XCTAssertNotNil(search.error)
        XCTAssertTrue(catalog.calls.isEmpty)
    }

    func testExplicitSearchOnlyAndLateResultCannotOverwriteChangedFilter() async throws {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        search.query = "晨"
        XCTAssertTrue(catalog.calls.isEmpty)
        search.loadNext()
        search.loadNext()
        try await waitUntil { catalog.calls.count == 1 }
        search.query = "晨"
        XCTAssertTrue(search.loading)
        search.chineseOnly = false
        XCTAssertFalse(search.loading)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 2 }
        XCTAssertEqual(catalog.calls.map(\.chineseOnly), [true, false])
        XCTAssertEqual(catalog.calls.map(\.query), ["晨", "晨"])
        catalog.finish(1, voices: [.defaultVoice])
        try await waitUntil { !search.loading }
        catalog.finish(0, voices: FishVoice.featured)
        try await waitUntil { catalog.cancelled }
        XCTAssertEqual(search.voices, [.defaultVoice])
        XCTAssertNil(search.nextPage)
        search.query = "其他"
        XCTAssertEqual(search.nextPage, 1)
        XCTAssertTrue(search.voices.isEmpty)
    }

    func testPaginationRetainsPreviousResultsOnErrorAndRetriesSamePage() async throws {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 1 }
        catalog.finish(0, voices: [], nextPage: 2)
        try await waitUntil { !search.loading }
        search.loadNext()
        try await waitUntil { catalog.calls.count == 2 }
        catalog.finish(1, voices: [FishVoice.featured[0]], nextPage: 3)
        try await waitUntil { !search.loading }
        search.loadNext()
        try await waitUntil { catalog.calls.count == 3 }
        catalog.calls[2].response.resume(throwing: FishVoiceSearchError.accessDenied)
        try await waitUntil { !search.loading }
        XCTAssertEqual(search.error, FishVoiceSearchError.accessDenied.localizedDescription)
        XCTAssertEqual(search.voices, [FishVoice.featured[0]])
        search.loadNext()
        try await waitUntil { catalog.calls.count == 4 }
        catalog.finish(3, voices: FishVoice.featured, limited: true)
        try await waitUntil { !search.loading }
        XCTAssertEqual(catalog.calls.map(\.page), [1, 2, 3, 3])
        XCTAssertEqual(search.voices, FishVoice.featured)
        XCTAssertTrue(search.limited)
        XCTAssertNil(search.nextPage)
        XCTAssertNil(search.error)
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
private final class SearchStub: FishVoiceSearching {
    var calls: [(query: String, chineseOnly: Bool, page: Int, response: CheckedContinuation<FishVoicePage, Error>)] = []
    var cancelled = false

    func search(query: String, chineseOnly: Bool, page: Int) async throws -> FishVoicePage {
        defer { if Task.isCancelled { cancelled = true } }
        return try await withCheckedThrowingContinuation { calls.append((query, chineseOnly, page, $0)) }
    }

    func finish(_ index: Int, voices: [FishVoice], nextPage: Int? = nil, limited: Bool = false) {
        calls[index].response.resume(returning: FishVoicePage(voices: voices, nextPage: nextPage, windowLimited: limited))
    }
}
