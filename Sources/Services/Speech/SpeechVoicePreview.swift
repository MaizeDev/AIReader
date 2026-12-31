import AVFoundation
import Observation

/// 试听不持有书籍、分段或断点。音频会话与朗读共用串行队列，所有权独立。
@MainActor
@Observable
final class SpeechVoicePreview: NSObject, AVAudioPlayerDelegate {
    static let sample = "晨光穿过树叶，落在窗边。今天，我们一起听一段故事。"

    enum State: Equatable {
        case idle, loading(FishVoice), playing(FishVoice), failed(String)
    }

    private(set) var state = State.idle
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var player: AVAudioPlayer?
    private let session: SpeechAudioSession
    private let client: any SpeechSynthesizing
    private let makePlayer: @MainActor (Data) throws -> AVAudioPlayer
    @ObservationIgnored private var owner: UUID?

    init(client: any SpeechSynthesizing, session: SpeechAudioSession,
         makePlayer: @escaping @MainActor (Data) throws -> AVAudioPlayer) {
        self.client = client
        self.session = session
        self.makePlayer = makePlayer
    }

    func startAfterConsent(_ voice: FishVoice, apiKey: String?, pauseReading: () -> Void) {
        stop()
        guard let apiKey, !apiKey.isEmpty else {
            state = .failed(FishAudioError.missingKey.localizedDescription)
            return
        }
        pauseReading()
        state = .loading(voice)
        task = Task { [weak self, client] in
            do {
                try Task.checkCancellation()
                let data = try await client.synthesize(text: Self.sample, apiKey: apiKey,
                                                       voiceID: voice.id, model: FishAudioClient.freeModel)
                guard !Task.isCancelled, let self else { return }
                let audio = try makePlayer(data)
                player = audio
                audio.delegate = self
                let id = UUID()
                owner = id
                try await session.activate(for: id)
                guard !Task.isCancelled, owner == id else { return }
                guard audio.prepareToPlay(), audio.play() else {
                    fail("无法播放试听音频，请重试。")
                    return
                }
                state = .playing(voice)
            } catch {
                guard !Task.isCancelled else { return }
                if let error = error as? FishAudioError {
                    switch error {
                    case .transport: self?.fail("无法连接语音服务，请检查网络后重试。")
                    case .insufficientCredit: self?.fail("免费模型额度不足，未切换到付费模型。")
                    default: self?.fail(error.localizedDescription)
                    }
                } else {
                    self?.fail("无法生成或播放试听音频，请稍后重试。")
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        if let owner {
            self.owner = nil
            Task { [session] in await session.release(owner) }
        }
        state = .idle
    }

    private func fail(_ message: String) {
        stop()
        state = .failed(message)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player === player else { return }
            if flag { self.stop() } else { self.fail("试听播放中断，请重试。") }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }
}
