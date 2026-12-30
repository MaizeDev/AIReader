import AVFoundation
import OSLog

/// 全部阅读器共用系统音频会话。iOS 26.1 尚无异步激活/停用接口，
/// 用专用串行队列执行阻塞调用，避免占用主线程或 Swift 协作线程池。
actor SpeechAudioSession {
    static let shared = SpeechAudioSession { active in
        let session = AVAudioSession.sharedInstance()
        if active {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } else {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private let queue = DispatchSerialQueue(label: "AIReader.SpeechAudioSession", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let setActive: @Sendable (Bool) throws -> Void
    private var owners: Set<UUID> = []
    private var pendingRelease: UUID?

    init(setActive: @escaping @Sendable (Bool) throws -> Void) {
        self.setActive = setActive
    }

    func activate(for owner: UUID) throws {
        try Task.checkCancellation()
        try setActive(true)
        // 系统调用期间即使收到停止，也必须先登记成功，排队的释放才能配对。
        owners.insert(owner)
        pendingRelease = nil
    }

    func release(_ owner: UUID) async {
        guard owners.remove(owner) != nil, owners.isEmpty else { return }
        pendingRelease = owner
        // 短暂失败时重试；等待期间若有新播放接管，旧重试不能再停用它。
        for delay in [Duration.zero, .milliseconds(100), .seconds(1)] {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard pendingRelease == owner else { return }
            do {
                try setActive(false)
                pendingRelease = nil
                return
            } catch {
                continue
            }
        }
        Logger().error("朗读音频会话多次停用失败")
    }
}
