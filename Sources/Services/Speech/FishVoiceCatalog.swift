import Foundation

/// 只保留选择所需的元数据，不下载样音、头像或模型。ID 直接用作 TTS 的 reference_id。
struct FishVoice: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let languages: [String]
    let traits: [String]

    // 官方设计音色独立列出；不以公开可见或 licensed=false 推断任意用途许可。
    static let defaultVoice = FishVoice(
        id: FishAudioClient.defaultVoiceID, title: "Haoran", languages: ["zh"], traits: ["男声"]
    )
    static let sarah = FishVoice(
        id: "933563129e564b19a115bedd57b7406a", title: "Sarah", languages: ["en"], traits: ["女声", "轻柔", "旁白"]
    )
    static let featured: [FishVoice] = [
        .init(id: "f0c38c9edef74ff380b1e87fabe5944f", title: "星弥", languages: ["zh"], traits: ["女声", "温柔", "平静"]),
        .init(id: "830a0ce606794c01bfff33971aeab632", title: "平静从容的讲述者", languages: ["zh"], traits: ["男声", "轻柔", "旁白"]),
        .init(id: "048222d36be842f199ec8ac71993dce4", title: "金", languages: ["zh"], traits: ["女声", "温暖", "教学"]),
        .init(id: "4094f6cef28a452f933eeaa670b93e52", title: "徐达的暖阳磁性男声", languages: ["zh"], traits: ["男声", "亲切", "对话"]),
        .init(id: "8a87dbe43b2240d3b90a4b6c1557fb84", title: "小沫2", languages: ["zh"], traits: ["女声", "清晰", "对话"]),
        .init(id: "81610afd328c41408f9cbfa82c593676", title: "温暖知性男声", languages: ["zh"], traits: ["男声", "温暖", "教学"]),
    ]

    static func builtIn(id: String) -> FishVoice? {
        if id == defaultVoice.id { return defaultVoice }
        if id == sarah.id { return sarah }
        return featured.first { $0.id == id }
    }
}

protocol FishVoiceSearching: Sendable {
    func search(query: String, chineseOnly: Bool, page: Int) async throws -> FishVoicePage
}

struct FishVoicePage: Equatable, Sendable {
    let voices: [FishVoice]
    let nextPage: Int?
    let windowLimited: Bool

    /// 热度排序可能在翻页间变化。保留首次出现的位置，不用去重后的数量推算页号。
    func appending(to previous: [FishVoice]) -> [FishVoice] {
        var seen = Set(previous.map(\.id))
        return previous + voices.filter { seen.insert($0.id).inserted }
    }
}

enum FishVoiceSearchError: LocalizedError, Equatable {
    case accessDenied, rateLimited, timedOut, offline, invalidResponse, unavailable

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Fish Audio 未开放本次公开查询，请使用中文精选或自定义语音 ID。"
        case .rateLimited: "查询过于频繁，请稍后再试。"
        case .timedOut: "查询音色超时，请稍后重试。"
        case .offline: "无法连接音色库，请检查网络后重试。"
        case .invalidResponse: "无法读取音色列表，请稍后重试。"
        case .unavailable: "在线音色库暂不可用，请稍后再试或使用中文精选。"
        }
    }
}

/// 仅查询公开目录，不依赖朗读 Key，也不在拒绝访问时自动升级为带凭据的请求。
struct FishVoiceCatalog: FishVoiceSearching {
    private static let pageSize = 20
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await session.data(for: $0) }) {
        self.fetch = fetch
    }

    func search(query: String, chineseOnly: Bool, page: Int) async throws -> FishVoicePage {
        try Task.checkCancellation()
        guard page > 0, page <= Int.max / Self.pageSize else { throw FishVoiceSearchError.invalidResponse }
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents(url: FishAudioClient.defaultBaseURL.appending(path: "model"), resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "self", value: "false"), URLQueryItem(name: "licensed", value: "true"),
            URLQueryItem(name: "sort_by", value: "score"), URLQueryItem(name: "page_number", value: String(page)),
            URLQueryItem(name: "page_size", value: String(Self.pageSize)),
        ]
        if chineseOnly { items.append(URLQueryItem(name: "language", value: "zh")) }
        if !keyword.isEmpty { items.append(URLQueryItem(name: "title", value: keyword)) }
        components.queryItems = items
        // 服务端按表单规则将裸加号解析为空格。
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw FishVoiceSearchError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        do {
            let (data, response) = try await fetch(request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw FishVoiceSearchError.invalidResponse }
            switch http.statusCode {
            case 200: break
            case 401, 403: throw FishVoiceSearchError.accessDenied
            case 429: throw FishVoiceSearchError.rateLimited
            default: throw FishVoiceSearchError.unavailable
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let result = try decoder.decode(Response.self, from: data)
            return result.page(number: page, chineseOnly: chineseOnly)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if let failure = error as? FishVoiceSearchError { throw failure }
            if error is DecodingError { throw FishVoiceSearchError.invalidResponse }
            if (error as? URLError)?.code == .timedOut { throw FishVoiceSearchError.timedOut }
            throw FishVoiceSearchError.offline
        }
    }

    private struct Response: Decodable {
        let total: Int
        let items: [Model]
        let hasMore: Bool?
        let totalIsExact: Bool?
        let accessibleUpperBound: Int?
        let maxOffset: Int?
        let windowLimited: Bool?

        func page(number: Int, chineseOnly: Bool) -> FishVoicePage {
            let nextOffset = number * pageSize
            let withinWindow = nextOffset < (maxOffset ?? .max) && nextOffset < (accessibleUpperBound ?? .max)
            let more = hasMore ?? (totalIsExact == false ? items.count == pageSize : nextOffset < total)
            let canAdvance = more && withinWindow && !items.isEmpty
            var seen = Set<String>()
            let voices = items.compactMap { $0.voice(chineseOnly: chineseOnly) }.filter { seen.insert($0.id).inserted }
            return FishVoicePage(voices: voices, nextPage: canAdvance ? number + 1 : nil, windowLimited: windowLimited == true)
        }
    }

    private struct Model: Decodable {
        let _id: String
        let title: String
        let type: String
        let state: String
        let visibility: String
        let licensed: Bool?
        let dmcaTakenDown: Bool?
        let takedownCategory: String?
        let pvcReleaseState: String?
        let languages: [String]?
        let tags: [String]?

        func voice(chineseOnly: Bool) -> FishVoice? {
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let languages = languages ?? []
            guard type == "tts", state == "trained", visibility == "public", licensed == true,
                  dmcaTakenDown != true, takedownCategory == nil, pvcReleaseState == nil || pvcReleaseState == "released",
                  !chineseOnly || languages.contains("zh"), !name.isEmpty,
                  _id.utf8.count == 32, _id.allSatisfy(\.isHexDigit) else { return nil }
            let traits = (tags ?? []).compactMap { Self.labels[$0] }.prefix(3)
            return FishVoice(id: _id, title: name, languages: languages, traits: Array(traits))
        }

        private static let labels = [
            "male": "男声", "female": "女声", "narration": "旁白", "conversational": "对话", "educational": "教学",
            "warm": "温暖", "soft": "轻柔", "gentle": "温柔", "calm": "平静", "clear": "清晰", "friendly": "亲切",
        ]
    }
}
