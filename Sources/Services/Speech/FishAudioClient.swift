import Foundation

/// Fish Audio 语音合成错误。界面只展示可操作的中文说明，不包含密钥或书籍原文。
enum FishAudioError: LocalizedError, Equatable, Sendable {
    case missingKey
    case invalidKey
    case insufficientCredit
    case missingScope
    case rateLimited
    case server(Int)
    case emptyAudio
    case transport(String, retryable: Bool = true)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            "还没有填写 Fish Audio API Key，请先到「设置」填写。"
        case .invalidKey:
            "Fish Audio API Key 无效或已失效，请到「设置」更新。"
        case .insufficientCredit:
            "Fish Audio 额度不足。免费模型可继续使用，或到官网补充额度。"
        case .missingScope:
            "当前 API Key 缺少朗读权限（tts:write），请到「设置」更换 Scoped Key。"
        case .rateLimited:
            "语音服务请求过于频繁，请稍后再试。"
        case .server(let code):
            "语音服务暂时不可用（HTTP \(code)），请稍后再试。"
        case .emptyAudio:
            "语音服务返回了空音频，请稍后再试。"
        case .transport(let message, _):
            "无法连接语音服务：\(message)"
        }
    }
}

struct FishAudioKeyInfo: Decodable, Equatable, Sendable {
    let keyType: String
    let effectiveScopes: [String]

    enum CodingKeys: String, CodingKey {
        case keyType = "key_type"
        case effectiveScopes = "effective_scopes"
    }

    var canSynthesize: Bool { effectiveScopes.contains("tts:write") }
}

/// Fish Audio HTTP 客户端。密钥只在请求头中使用，不写入日志或磁盘。
final class FishAudioClient: @unchecked Sendable {
    static let defaultBaseURL = URL(string: "https://api.fish.audio")!
    static let freeModel = "s3-pro-free"
    static let defaultVoiceID = "933563129e564b19a115bedd57b7406a"
    static let defaultModel = freeModel

    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = FishAudioClient.defaultBaseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// 查询当前 key 的类型与 scopes，用于设置页「测试连接」。
    func inspectKey(_ key: String) async throws -> FishAudioKeyInfo {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FishAudioError.missingKey }
        var request = URLRequest(url: baseURL.appending(path: "apikey/self"))
        request.httpMethod = "GET"
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw mapError(status: code)
        }
        do {
            return try JSONDecoder().decode(FishAudioKeyInfo.self, from: data)
        } catch {
            throw FishAudioError.transport("无法解析密钥信息")
        }
    }

    /// 调用 POST /v1/tts 生成 MP3 音频。默认使用免费模型 s3-pro-free。
    func synthesize(text: String, apiKey: String, voiceID: String, model: String = FishAudioClient.defaultModel) async throws -> Data {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw FishAudioError.missingKey }
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw FishAudioError.emptyAudio }

        var request = URLRequest(url: baseURL.appending(path: "v1/tts"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(model, forHTTPHeaderField: "model")
        request.timeoutInterval = 120
        let body: [String: Any] = [
            "text": content,
            "reference_id": voiceID,
            "format": "mp3",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let maxAttempts = 3
        var lastError: Error?
        for attempt in 1...maxAttempts {
            do {
                let (data, response) = try await perform(request)
                guard let http = response as? HTTPURLResponse else { throw FishAudioError.transport("无效响应", retryable: true) }
                guard (200..<300).contains(http.statusCode) else {
                    let error = mapError(status: http.statusCode)
                    guard error.isRetryable else { throw error }
                    lastError = error
                    try await retryDelay(attempt: attempt)
                    continue
                }
                guard !data.isEmpty else { throw FishAudioError.emptyAudio }
                return data
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as FishAudioError where !error.isRetryable {
                throw error
            } catch {
                lastError = error
                try await retryDelay(attempt: attempt)
            }
        }
        throw lastError ?? FishAudioError.transport("未知错误，重试已用尽", retryable: false)
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw FishAudioError.transport(error.localizedDescription)
        }
    }

    private func mapError(status: Int) -> FishAudioError {
        switch status {
        case 401: .invalidKey
        case 402: .insufficientCredit
        case 403: .missingScope
        case 429: .rateLimited
        default: .server(status)
        }
    }

    /// 重试前退避：第 1 次等 0.5 秒，第 2 次等 1 秒。
    private func retryDelay(attempt: Int) async throws {
        let seconds = Double(attempt) * 0.5
        try await Task.sleep(for: .seconds(seconds))
    }
}

extension FishAudioError {
    var isRetryable: Bool {
        switch self {
        case .missingKey, .invalidKey, .insufficientCredit, .missingScope, .emptyAudio:
            return false
        case .rateLimited:
            return true
        case .server(let code):
            return (500..<600).contains(code)
        case .transport(_, let retryable):
            return retryable
        }
    }
}
