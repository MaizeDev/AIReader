import Foundation
import SwiftData

/// 任务记录读写。
///
/// 只负责把「开始 / 成功 / 失败」写进 SwiftData，状态怎么迁移由 `ProcessingTaskRules` 决定。
/// 同一本书的同一类任务复用同一条记录，避免每次打开书都新增一行。
@MainActor
struct ProcessingTaskStore {
    let context: ModelContext
    var now: () -> Date = { .now }
    var persist: (ModelContext) throws -> Void = { try $0.save() }

    enum Issue: LocalizedError {
        case waiting, exhausted, storage

        var errorDescription: String? {
            switch self {
            case .waiting: "解析失败，请稍后再试。"
            case .exhausted: "解析已达重试上限，请检查源文件后重新导入。"
            case .storage: "无法保存解析任务，请检查可用空间后重试。"
            }
        }
    }

    /// 取这本书这一类的任务记录。
    ///
    /// 任务表只有几行，直接取回再内存过滤，省掉「枚举 rawValue + 可选 bookID」的复合谓词，
    /// 也不必为它维护 sort descriptor。
    func task(for kind: ProcessingTaskKind, bookID: UUID?) throws -> ProcessingTask? {
        let all = try context.fetch(FetchDescriptor<ProcessingTask>())
        return all
            .filter { $0.kindRawValue == kind.rawValue && $0.bookID == bookID }
            .max { $0.updatedAt < $1.updatedAt }
    }

    @discardableResult
    func begin(kind: ProcessingTaskKind, bookID: UUID?) throws -> ProcessingTask {
        let task = try task(for: kind, bookID: bookID)
            ?? ProcessingTask(bookID: bookID, kind: kind)
        switch task.state {
        case .queued, .failed:
            guard canRetry(task) else { throw Issue.exhausted }
            guard ProcessingTaskRules.isReady(state: task.state, nextAttemptAt: task.nextAttemptAt, now: now()) else {
                throw Issue.waiting
            }
        case .succeeded, .cancelled:
            task.attemptCount = 0
        case .running:
            break
        }
        if task.modelContext == nil {
            context.insert(task)
        }
        task.state = .running
        task.progress = 0
        task.attemptCount += 1
        task.errorMessage = nil
        task.nextAttemptAt = nil
        task.updatedAt = .now
        try save()
        return task
    }

    func updateProgress(_ progress: Double, for task: ProcessingTask) {
        task.progress = min(max(progress, 0), 1)
        task.updatedAt = .now
    }

    func succeed(_ task: ProcessingTask) throws {
        task.state = .succeeded
        task.progress = 1
        task.errorMessage = nil
        task.nextAttemptAt = nil
        task.updatedAt = .now
        try save()
    }

    /// 失败：还有额度就排到退避之后重试，否则记为终态失败。
    func fail(_ task: ProcessingTask, error: String) throws {
        task.errorMessage = error
        task.state = ProcessingTaskRules.stateAfterFailure(
            attemptCount: task.attemptCount,
            maximumAttempts: task.maximumAttempts
        )
        task.nextAttemptAt = task.state == .queued
            ? ProcessingTaskRules.nextAttemptDate(after: task.attemptCount, now: now())
            : nil
        task.updatedAt = .now
        try save()
    }

    func cancel(_ task: ProcessingTask) throws {
        task.state = .cancelled
        task.nextAttemptAt = nil
        task.updatedAt = .now
        try save()
    }

    /// 删除书籍时同步删除其任务历史，避免留下无法归属的任务记录。
    func deleteTasks(for bookID: UUID) throws {
        let tasks = try context.fetch(FetchDescriptor<ProcessingTask>())
        for task in tasks where task.bookID == bookID {
            context.delete(task)
        }
        try save()
    }

    /// 是否还能重试，供界面决定要不要显示「重试」。
    func canRetry(_ task: ProcessingTask) -> Bool {
        ProcessingTaskRules.canRetry(
            state: task.state,
            attemptCount: task.attemptCount,
            maximumAttempts: task.maximumAttempts
        )
    }

    private func save() throws {
        do { try persist(context) } catch {
            context.rollback()
            throw Issue.storage
        }
    }
}
