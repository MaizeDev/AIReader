import Foundation
import SwiftData

/// 任务记录读写。
///
/// 只负责把「开始 / 成功 / 失败」写进 SwiftData，状态怎么迁移由 `ProcessingTaskRules` 决定。
/// 同一本书的同一类任务复用同一条记录，避免每次打开书都新增一行。
@MainActor
struct ProcessingTaskStore {
    let context: ModelContext

    /// 取这本书这一类的任务记录。
    ///
    /// 任务表只有几行，直接取回再内存过滤，省掉「枚举 rawValue + 可选 bookID」的复合谓词，
    /// 也不必为它维护 sort descriptor。
    func task(for kind: ProcessingTaskKind, bookID: UUID?) -> ProcessingTask? {
        let all = (try? context.fetch(FetchDescriptor<ProcessingTask>())) ?? []
        return all
            .filter { $0.kindRawValue == kind.rawValue && $0.bookID == bookID }
            .max { $0.updatedAt < $1.updatedAt }
    }

    @discardableResult
    func begin(kind: ProcessingTaskKind, bookID: UUID?) -> ProcessingTask {
        let task = task(for: kind, bookID: bookID)
            ?? ProcessingTask(bookID: bookID, kind: kind)
        if task.modelContext == nil {
            context.insert(task)
        }
        task.state = .running
        task.progress = 0
        task.attemptCount += 1
        task.errorMessage = nil
        task.nextAttemptAt = nil
        task.updatedAt = .now
        save()
        return task
    }

    func updateProgress(_ progress: Double, for task: ProcessingTask) {
        task.progress = min(max(progress, 0), 1)
        task.updatedAt = .now
    }

    func succeed(_ task: ProcessingTask) {
        task.state = .succeeded
        task.progress = 1
        task.errorMessage = nil
        task.nextAttemptAt = nil
        task.updatedAt = .now
        save()
    }

    /// 失败：还有额度就排到退避之后重试，否则记为终态失败。
    func fail(_ task: ProcessingTask, error: String) {
        task.errorMessage = error
        task.state = ProcessingTaskRules.stateAfterFailure(
            attemptCount: task.attemptCount,
            maximumAttempts: task.maximumAttempts
        )
        task.nextAttemptAt = task.state == .queued
            ? ProcessingTaskRules.nextAttemptDate(after: task.attemptCount)
            : nil
        task.updatedAt = .now
        save()
    }

    func cancel(_ task: ProcessingTask) {
        task.state = .cancelled
        task.nextAttemptAt = nil
        task.updatedAt = .now
        save()
    }

    /// 删除书籍时同步删除其任务历史，避免留下无法归属的任务记录。
    func deleteTasks(for bookID: UUID) {
        let tasks = (try? context.fetch(FetchDescriptor<ProcessingTask>())) ?? []
        for task in tasks where task.bookID == bookID {
            context.delete(task)
        }
        save()
    }

    /// 是否还能重试，供界面决定要不要显示「重试」。
    func canRetry(_ task: ProcessingTask) -> Bool {
        ProcessingTaskRules.canRetry(
            state: task.state,
            attemptCount: task.attemptCount,
            maximumAttempts: task.maximumAttempts
        )
    }

    private func save() {
        try? context.save()
    }
}
