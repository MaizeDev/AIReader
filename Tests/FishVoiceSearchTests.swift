import XCTest

@testable import AIReader

@MainActor
final class FishVoiceSearchTests: XCTestCase {
    func testFreshPreferenceUsesHaoranAndRestoringDefaultPersistsIt() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AIReader.R2-08.\(UUID().uuidString)"))
        XCTAssertNil(store.string(forKey: "speech.voice"))
        let preference = SpeechVoicePreference(store: store)
        XCTAssertEqual(preference.selected.id, "d675c275d1d44e57b4ef3840c5a23209")
        XCTAssertNil(store.string(forKey: "speech.voice"), "读取默认值不应写入选择")
        preference.save(.sarah)
        XCTAssertEqual(store.string(forKey: "speech.voice"), FishVoice.sarah.id)
        preference.save(.defaultVoice)
        XCTAssertEqual(SpeechVoicePreference(store: store).selected, .defaultVoice)
        XCTAssertEqual(store.string(forKey: "speech.voice"), FishVoice.defaultVoice.id)
    }

    func testExistingVoiceChoicesSurviveNewDefaultWithoutMigration() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "AIReader.R2-08.\(UUID().uuidString)"))
        let online = FishVoice(id: String(repeating: "c", count: 32), title: "已选在线音色", languages: ["zh"], traits: [])
        for voice in [FishVoice.sarah, FishVoice.featured[0],
                      FishVoice(id: "legacy-custom", title: "自定义音色", languages: [], traits: []), online] {
            store.set(voice.id, forKey: "speech.voice")
            store.set(try JSONEncoder().encode(voice), forKey: "speech.voice.online")
            XCTAssertEqual(SpeechVoicePreference(store: store).selected, voice)
            XCTAssertEqual(store.string(forKey: "speech.voice"), voice.id)
        }
        store.set(" ", forKey: "speech.voice")
        XCTAssertEqual(SpeechVoicePreference(store: store).selected, .defaultVoice)
    }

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

extension FishVoiceSearchTests {
    func testFilteredEmptyCatalogPageKeepsPartialMessageUntilManualAdvance() async throws {
        let fixture = EmptyPageCatalogFixture()
        let search = FishVoiceSearch(catalog: FishVoiceCatalog { try await fixture.fetch($0) })
        XCTAssertNil(search.emptyResultsMessage)
        let initialPages = await fixture.requestedPages()
        XCTAssertTrue(initialPages.isEmpty)
        search.loadNext()
        XCTAssertNil(search.emptyResultsMessage)
        try await waitUntil { !search.loading }
        XCTAssertTrue(search.voices.isEmpty, "未授权音色仍须被过滤")
        XCTAssertEqual(search.nextPage, 2)
        XCTAssertEqual(search.emptyResultsMessage, "已加载的页面暂无符合条件的音色，可继续加载。")
        for _ in 0..<3 { await Task.yield() }
        let firstPages = await fixture.requestedPages()
        XCTAssertEqual(firstPages, [1], "空页不应自动追页")
        search.loadNext()
        try await waitUntil { !search.loading }
        let allPages = await fixture.requestedPages()
        XCTAssertEqual(allPages, [1, 2])
        XCTAssertEqual(search.voices.map(\.title), ["授权测试音色"])
        XCTAssertNil(search.nextPage)
        XCTAssertNil(search.emptyResultsMessage)
    }

    func testEmptyMessageFollowsLoadingErrorRetryAndResetWithoutChangingPage() async throws {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        XCTAssertNil(search.emptyResultsMessage)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 1 }
        XCTAssertNil(search.emptyResultsMessage)
        catalog.finish(0, voices: [], nextPage: 2)
        try await waitUntil { !search.loading }
        XCTAssertEqual(search.emptyResultsMessage, "已加载的页面暂无符合条件的音色，可继续加载。")
        search.loadNext()
        try await waitUntil { catalog.calls.count == 2 }
        XCTAssertNil(search.emptyResultsMessage)
        catalog.calls[1].response.resume(throwing: FishVoiceSearchError.offline)
        try await waitUntil { !search.loading }
        XCTAssertNil(search.emptyResultsMessage)
        XCTAssertEqual(search.error, FishVoiceSearchError.offline.localizedDescription)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 3 }
        XCTAssertNil(search.emptyResultsMessage)
        catalog.finish(2, voices: [])
        try await waitUntil { !search.loading }
        XCTAssertEqual(catalog.calls.map(\.page), [1, 2, 2])
        XCTAssertEqual(search.emptyResultsMessage, "暂未找到符合条件的音色")
        search.reset()
        XCTAssertNil(search.emptyResultsMessage)
        XCTAssertNil(search.error)
        XCTAssertEqual(search.nextPage, 1)
    }

    func testWindowLimitDescribesLoadedPagesAndNormalExhaustionDescribesWholeQuery() async throws {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 1 }
        catalog.finish(0, voices: [], limited: true)
        try await waitUntil { !search.loading }
        XCTAssertTrue(search.limited)
        XCTAssertNil(search.nextPage)
        XCTAssertEqual(search.emptyResultsMessage, "已加载的页面暂无符合条件的音色。")
        search.loadNext()
        XCTAssertFalse(search.loading)
        XCTAssertEqual(catalog.calls.count, 1)
        search.chineseOnly = false
        XCTAssertNil(search.emptyResultsMessage)
        XCTAssertFalse(search.limited)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 2 }
        catalog.finish(1, voices: [])
        try await waitUntil { !search.loading }
        XCTAssertEqual(catalog.calls.map(\.chineseOnly), [true, false])
        XCTAssertEqual(search.emptyResultsMessage, "暂未找到符合条件的音色")
    }

    func testNonemptyResultsSuppressEmptyMessageAcrossPaginationAndWindowLimit() async throws {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 1 }
        catalog.finish(0, voices: [FishVoice.featured[0]], nextPage: 2)
        try await waitUntil { !search.loading }
        XCTAssertNil(search.emptyResultsMessage)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 2 }
        catalog.finish(1, voices: [], limited: true)
        try await waitUntil { !search.loading }
        XCTAssertEqual(search.voices, [FishVoice.featured[0]])
        XCTAssertTrue(search.limited)
        XCTAssertNil(search.emptyResultsMessage)
    }

    func testLateCancelledEmptyPageCannotReplaceNewQueryMessage() async throws {
        let catalog = SearchStub()
        let search = FishVoiceSearch(catalog: catalog)
        search.query = "旧查询"
        search.loadNext()
        try await waitUntil { catalog.calls.count == 1 }
        search.query = "新查询"
        XCTAssertNil(search.emptyResultsMessage)
        search.loadNext()
        try await waitUntil { catalog.calls.count == 2 }
        catalog.finish(1, voices: [])
        try await waitUntil { !search.loading }
        XCTAssertEqual(search.emptyResultsMessage, "暂未找到符合条件的音色")
        catalog.finish(0, voices: [], nextPage: 2)
        try await waitUntil { catalog.cancelled }
        XCTAssertNil(search.nextPage)
        XCTAssertEqual(search.emptyResultsMessage, "暂未找到符合条件的音色")
        search.query = ""
        XCTAssertNil(search.emptyResultsMessage)
    }
}

private actor EmptyPageCatalogFixture {
    private var pages: [Int] = []

    func requestedPages() -> [Int] { pages }

    func fetch(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.httpBody)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "licensed" }?.value, "true")
        XCTAssertEqual(items.first { $0.name == "language" }?.value, "zh")
        let page = try XCTUnwrap(Int(try XCTUnwrap(items.first { $0.name == "page_number" }?.value)))
        pages.append(page)
        let row: [String: Any] = [
            "_id": String(repeating: "a", count: 32), "title": "授权测试音色", "languages": ["zh"],
            "type": "tts", "state": "trained", "visibility": "public", "licensed": page > 1,
        ]
        let body: [String: Any] = ["items": [row], "has_more": page == 1, "total": 100]
        return (try JSONSerialization.data(withJSONObject: body),
                try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    }
}
