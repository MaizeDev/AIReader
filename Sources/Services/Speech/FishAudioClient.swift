import Foundation

/// Fish Audio 语音合成错误。界面只展示可操作的中文说明，不包含密钥或书籍原文。
enum FishAudioError: LocalizedError, Equatable, Sendable {
    case missingKey
    case invalidKey
    case insufficientCredit
    case missingScope
    case rateLimited
    case server(Int)
    case timedOut
    case emptyAudio
    case transport(String, retryable: Bool = true)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            "还没有填写 Fish Audio API Key，请先到「设置」填写。"
        case .invalidKey:
            "Fish Audio API Key 无效或已失效，请到「设置」更新。"
        case .insufficientCredit:
            "Fish Audio 免费模型额度不足，请稍后重试或检查账户额度。App 未切换到付费模型。"
        case .missingScope:
            "当前 API Key 缺少朗读权限（tts:write），请到「设置」更换 Scoped Key。"
        case .rateLimited:
            "语音服务请求过于频繁，请稍后再试。"
        case .server(let code):
            "语音服务暂时不可用（HTTP \(code)），请稍后再试。"
        case .timedOut:
            "等待语音服务响应超时，请检查网络或稍后重试。"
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
    static let defaultVoiceID = "d675c275d1d44e57b4ef3840c5a23209"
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
        // 测试连接是轻量请求：独立设置 15 秒超时，并禁用缓存避免响应进入 URLCache。
        var request = URLRequest(
            url: baseURL.appending(path: "apikey/self"),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.httpMethod = "GET"
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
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

    /// 固定使用免费模型。保留协议参数兼容调用者，但不允许它改变实际请求模型。
    func synthesize(text: String, apiKey: String, voiceID: String, model _: String = FishAudioClient.defaultModel) async throws -> Data {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw FishAudioError.missingKey }
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw FishAudioError.emptyAudio }

        // 请求体含书籍原文、响应为音频：不读写本地缓存，也不允许中间缓存留存。
        var request = URLRequest(
            url: baseURL.appending(path: "v1/tts"),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 120
        )
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.freeModel, forHTTPHeaderField: "model")
        let body: [String: Any] = [
            "text": content,
            "reference_id": voiceID,
            "format": "mp3",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let maxAttempts = 3
        var lastError: Error?
        for attempt in 1...maxAttempts {
            // 已取消的任务不再发起新请求，也不进入重试。
            if Task.isCancelled { throw CancellationError() }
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
                // 取消不是传输故障：不包装成可重试错误，直接以 CancellationError 结束。
                if Task.isCancelled { throw CancellationError() }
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
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError where error.code == .timedOut {
            throw FishAudioError.timedOut
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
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
        case .rateLimited, .timedOut:
            return true
        case .server(let code):
            return (500..<600).contains(code)
        case .transport(_, let retryable):
            return retryable
        }
    }
}
