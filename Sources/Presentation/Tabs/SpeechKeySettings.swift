import Foundation
import Observation

@MainActor
@Observable
final class SpeechKeySettings {
    enum Status: Equatable {
        case idle
        case testing
        case saved(String)
        case cleared
        case failed(String)
    }

    var apiKey = "" {
        didSet {
            guard apiKey != oldValue else { return }
            validation?.cancel()
            status = .idle
        }
    }
    private(set) var status: Status = .idle
    private(set) var configuration: SpeechKeychain.Configuration = .unavailable
    var canClear: Bool { configuration != .missing }
    var canSave: Bool {
        status != .testing && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private let keychain: SpeechKeychain
    private let inspect: @MainActor (String) async throws -> FishAudioKeyInfo
    @ObservationIgnored private var validation: Task<Void, Never>?

    init(
        keychain: SpeechKeychain = SpeechKeychain(),
        inspect: @escaping @MainActor (String) async throws -> FishAudioKeyInfo = FishAudioClient().inspectKey
    ) {
        self.keychain = keychain
        self.inspect = inspect
    }

    func refreshConfiguration() {
        configuration = keychain.configuration()
    }

    @discardableResult
    func saveAndTest() -> Task<Void, Never>? {
        guard canSave else { return nil }
        let candidate = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        status = .testing
        validation = Task { [weak self, inspect] in
            guard !Task.isCancelled else { return }
            do {
                let info = try await inspect(candidate)
                guard let self, !Task.isCancelled else { return }
                guard info.canSynthesize else {
                    status = .failed("此 Key 缺少朗读权限（tts:write），未保存。请更换后重试。")
                    return
                }
                guard keychain.save(candidate) else {
                    status = .failed("连接成功，但未能保存到本机钥匙串。请重试。")
                    return
                }
                configuration = .saved
                let type = info.keyType == "scoped" ? "Scoped（仅限当前范围）" : "Classic（完整权限）"
                status = .saved("已保存 \(type) Key · 可朗读")
            } catch {
                guard !Task.isCancelled else { return }
                // 不把底层传输错误中的任意文本带到界面。
                let message = switch error as? FishAudioError {
                case .transport, nil: "无法验证 API Key，请检查网络后重试。"
                case let failure?: failure.localizedDescription
                }
                self?.status = .failed("\(message)（验证失败，未保存该 Key）")
            }
        }
        return validation
    }

    func clear() {
        // 即便清除失败，先前发起的验证也不应再写入或覆盖失败提示。
        validation?.cancel()
        guard keychain.delete() else {
            status = .failed("未能从本机钥匙串清除 API Key。请重试。")
            return
        }
        apiKey = ""
        configuration = .missing
        status = .cleared
    }
}
