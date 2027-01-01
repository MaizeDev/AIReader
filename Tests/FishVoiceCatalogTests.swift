import Foundation
import XCTest

@testable import AIReader

final class FishVoiceCatalogTests: XCTestCase {
    func testLocalCatalogKeepsDefaultSeparateAndCustomIDsUnchanged() {
        XCTAssertEqual(FishVoice.builtIn(id: "933563129e564b19a115bedd57b7406a")?.title, "Sarah")
        XCTAssertEqual(FishAudioClient.defaultVoiceID, "d675c275d1d44e57b4ef3840c5a23209")
        XCTAssertEqual(FishVoice.defaultVoice.title, "Haoran")
        XCTAssertEqual(FishVoice.defaultVoice.languages, ["zh"])
        XCTAssertEqual(FishVoice.builtIn(id: FishVoice.defaultVoice.id), .defaultVoice)
        XCTAssertEqual(FishVoice.builtIn(id: FishVoice.sarah.id), .sarah)
        XCTAssertEqual(FishVoice.featured.count, 6)
        XCTAssertEqual(Set(FishVoice.featured.map(\.id)).count, FishVoice.featured.count)
        for voice in FishVoice.featured {
            XCTAssertEqual(voice.languages, ["zh"])
            XCTAssertNotEqual(voice.id, FishAudioClient.defaultVoiceID)
            XCTAssertEqual(voice.id.count, 32)
            XCTAssertTrue(voice.id.allSatisfy(\.isHexDigit))
            XCTAssertEqual(FishVoice.builtIn(id: voice.id), voice)
        }
        XCTAssertNil(FishVoice.builtIn(id: "custom-voice-id"))
        XCTAssertEqual(FishAudioClient.defaultModel, "s3-pro-free")
    }

    func testPublicSearchEscapesQueryAndSendsNoCredentialsOrBody() async throws {
        let service: any FishVoiceSearching = FishVoiceCatalog { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.scheme, "https")
            XCTAssertEqual(url.host, "api.fish.audio")
            XCTAssertEqual(url.path, "/model")
            XCTAssertFalse(url.absoluteString.contains("+"))
            let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertEqual(Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") }), [
                "page_number": "2", "page_size": "20", "language": "zh", "licensed": "true",
                "self": "false", "sort_by": "score", "title": "中文 + &self=true#%",
            ])
            return Self.response(request, json: #"{"total":0,"items":[],"has_more":false}"#)
        }
        let result = try await service.search(query: " 中文 + &self=true#%\n", chineseOnly: true, page: 2)
        XCTAssertEqual(result, FishVoicePage(voices: [], nextPage: nil, windowLimited: false))
    }

    func testBrowseAllOmitsEmptyTitleAndLanguage() async throws {
        let service = FishVoiceCatalog { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertFalse(url.absoluteString.contains("language="))
            XCTAssertFalse(url.absoluteString.contains("title="))
            return Self.response(request, json: try Self.list(rows: [["languages": ["en"]]]))
        }
        let result = try await service.search(query: "\n ", chineseOnly: false, page: 1)
        XCTAssertEqual(result.voices.first?.languages, ["en"])
    }

    func testFiltersUnavailableUnlicensedOrInvalidRowsAndDeduplicatesByID() async throws {
        let rows: [[String: Any]] = [
            ["type": "svc"], ["state": "training"], ["visibility": "unlist"], ["licensed": false],
            ["licensed": NSNull()], ["dmca_taken_down": true], ["takedown_category": "policy"],
            ["pvc_release_state": "retiring"], ["languages": ["en"]], ["title": " \n"], ["_id": "invalid"],
            ["pvc_release_state": "released", "tags": ["female", "unknown", "narration", "calm", "gentle"]],
            ["title": "重复项"], ["_id": Self.secondID],
        ]
        let result = try await search(Self.list(rows: rows))
        XCTAssertEqual(result.voices.map(\.id), [Self.firstID, Self.secondID])
        XCTAssertEqual(result.voices.first?.title, "测试音色")
        XCTAssertEqual(result.voices.first?.traits, ["女声", "旁白", "平静"])
        let previous = FishVoice(id: Self.firstID, title: "上一页", languages: ["zh"], traits: [])
        XCTAssertEqual(result.appending(to: [previous]).map(\.title), ["上一页", "测试音色"])
    }

    func testPagingUsesHasMoreEvenWhenTotalIsAHintAndAllRowsWereFiltered() async throws {
        let result = try await search(Self.list(rows: [["licensed": false]], fields: [
            "total_is_exact": false, "has_more": true, "window_limited": true, "accessible_upper_bound": 1000,
        ]))
        XCTAssertTrue(result.voices.isEmpty)
        XCTAssertEqual(result.nextPage, 2)
        XCTAssertTrue(result.windowLimited)
        let last = try await search(Self.list(fields: ["total": 500, "has_more": false]))
        XCTAssertNil(last.nextPage)
    }

    func testPagingFallbackStopsAtWindowOrEmptyServerPage() async throws {
        let legacy = try await search(Self.list(fields: ["total": 41]), page: 2)
        XCTAssertEqual(legacy.nextPage, 3)
        for limit in ["max_offset", "accessible_upper_bound"] {
            let last = try await search(Self.list(fields: [limit: 40, "has_more": true]), page: 2)
            XCTAssertNil(last.nextPage)
        }
        let empty = try await search(Self.list(rows: [], fields: ["has_more": true]))
        XCTAssertNil(empty.nextPage)
    }

    func testHTTPAndDecodeFailuresDoNotExposeServerMessage() async throws {
        let cases: [(Int, FishVoiceSearchError)] = [
            (401, .accessDenied), (403, .accessDenied), (429, .rateLimited), (500, .unavailable), (200, .invalidResponse),
        ]
        for (status, expected) in cases {
            do {
                _ = try await search(#"{"detail":"不显示的服务端内容"}"#, status: status)
                XCTFail("应当抛出错误")
            } catch {
                XCTAssertEqual(error as? FishVoiceSearchError, expected)
                XCTAssertFalse(error.localizedDescription.contains("不显示的服务端内容"))
            }
        }
    }

    func testTransportAndCancellationAreDistinct() async throws {
        let cases: [(URLError.Code, FishVoiceSearchError?)] = [
            (.timedOut, .timedOut), (.notConnectedToInternet, .offline), (.cancelled, nil),
        ]
        for (code, expected) in cases {
            let service = FishVoiceCatalog { _ in throw URLError(code) }
            do {
                _ = try await service.search(query: "", chineseOnly: true, page: 1)
                XCTFail("应当抛出错误")
            } catch {
                XCTAssertEqual(error as? FishVoiceSearchError, expected)
                XCTAssertEqual(error is CancellationError, expected == nil)
            }
        }
    }

    private static let firstID = String(repeating: "a", count: 32)
    private static let secondID = String(repeating: "b", count: 32)

    private static func list(rows: [[String: Any]] = [[:]], fields: [String: Any] = [:]) throws -> String {
        let base: [String: Any] = [
            "_id": firstID, "title": " 测试音色 ", "type": "tts", "state": "trained", "visibility": "public",
            "languages": ["zh"], "licensed": true,
        ]
        var body = fields
        body["items"] = rows.map { base.merging($0) { _, replacement in replacement } }
        body["total"] = fields["total"] ?? rows.count
        return String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
    }

    private static func response(_ request: URLRequest, json: String, status: Int = 200) -> (Data, URLResponse) {
        (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func search(_ json: String, page: Int = 1, status: Int = 200) async throws -> FishVoicePage {
        let service = FishVoiceCatalog { Self.response($0, json: json, status: status) }
        return try await service.search(query: "", chineseOnly: true, page: page)
    }
}
