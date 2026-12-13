import Foundation
import SwiftData

/// 后台任务类型。Phase 4 的翻译、人物分析、Mac TTS 都会落到这里。
enum ProcessingTaskKind: String, Codable, CaseIterable, Sendable {
    /// 打开书时解析正文、切句、建索引。
    case documentParsing
    /// 预留：章节翻译。
    case translation
    /// 预留：人物识别与对白归属。
    case characterAnalysis
    /// 预留：句子音频合成。
    case speechSynthesis

    var displayName: String {
        switch self {
        case .documentParsing: "正文解析"
        case .translation: "翻译"
        case .characterAnalysis: "人物识别"
        case .speechSynthesis: "语音合成"
        }
    }
}

enum ProcessingTaskState: String, Codable, CaseIterable, Sendable {
    case queued
    case running
    case succeeded
    case failed
    case cancelled

    var isTerminal: Bool {
        switch self {
        case .succeeded, .failed, .cancelled: true
        case .queued, .running: false
        }
    }
}

/// 后台任务记录。
///
/// 架构规则要求「任务必须支持状态、进度、失败原因和安全重试」，
/// 这个模型是那套要求的落地点；具体状态迁移与退避策略在 `ProcessingTaskRules` 里。
@Model
final class ProcessingTask {
    @Attribute(.unique) var id: UUID
    var bookID: UUID?
    var chapterID: UUID?
    var kindRawValue: String
    var stateRawValue: String
    /// 0…1。
    var progress: Double
    /// 已尝试次数，从 1 开始计。
    var attemptCount: Int
    var maximumAttempts: Int
    var errorMessage: String?
    var createdAt: Date
    var updatedAt: Date
    /// 下次允许重试的时间；`ProcessingTaskRules.backoffDelay` 计算。
    var nextAttemptAt: Date?

    var kind: ProcessingTaskKind {
        ProcessingTaskKind(rawValue: kindRawValue) ?? .documentParsing
    }

    var state: ProcessingTaskState {
        get { ProcessingTaskState(rawValue: stateRawValue) ?? .queued }
        set { stateRawValue = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        bookID: UUID? = nil,
        chapterID: UUID? = nil,
        kind: ProcessingTaskKind,
        state: ProcessingTaskState = .queued,
        progress: Double = 0,
        attemptCount: Int = 0,
        maximumAttempts: Int = ProcessingTaskRules.defaultMaximumAttempts,
        errorMessage: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        nextAttemptAt: Date? = nil
    ) {
        self.id = id
        self.bookID = bookID
        self.chapterID = chapterID
        self.kindRawValue = kind.rawValue
        self.stateRawValue = state.rawValue
        self.progress = progress
        self.attemptCount = attemptCount
        self.maximumAttempts = maximumAttempts
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.nextAttemptAt = nextAttemptAt
    }
}

/// 任务状态迁移与重试策略。
///
/// 纯函数：不碰数据库、不看当前时间，「要不要重试」「等多久」都能单测。
enum ProcessingTaskRules {
    static let defaultMaximumAttempts = 3
    /// 退避基数与上限（秒）。
    static let baseBackoff: TimeInterval = 2
    static let maximumBackoff: TimeInterval = 60

    /// 进度夹到 0…1；总数非正时按 0 处理，避免除零。
    static func progress(completed: Int, total: Int) -> Double {
        guard total > 0 else { return 0 }
        return min(max(Double(completed) / Double(total), 0), 1)
    }

    /// 失败后还有没有重试机会。
    static func canRetry(state: ProcessingTaskState, attemptCount: Int, maximumAttempts: Int) -> Bool {
        guard state == .failed || state == .queued || state == .cancelled else { return false }
        return attemptCount < maximumAttempts
    }

    /// 失败一次后的新状态：还有额度就回到队列等待重试，否则终态失败。
    static func stateAfterFailure(attemptCount: Int, maximumAttempts: Int) -> ProcessingTaskState {
        attemptCount < maximumAttempts ? .queued : .failed
    }

    /// 指数退避：2、4、8、16… 上限 60 秒；首次失败（attempt = 1）返回 2 秒。
    static func backoffDelay(forAttempt attempt: Int) -> TimeInterval {
        guard attempt > 0 else { return 0 }
        let exponent = Double(min(attempt - 1, 6))
        return min(baseBackoff * pow(2, exponent), maximumBackoff)
    }

    /// 下一次可以重试的时间点。
    static func nextAttemptDate(after attempt: Int, now: Date = .now) -> Date {
        now.addingTimeInterval(backoffDelay(forAttempt: attempt))
    }

    /// 现在能不能真正开始（用于等待退避到期的任务）。
    static func isReady(state: ProcessingTaskState, nextAttemptAt: Date?, now: Date = .now) -> Bool {
        guard state == .queued else { return state == .running }
        guard let nextAttemptAt else { return true }
        return nextAttemptAt <= now
    }
}
