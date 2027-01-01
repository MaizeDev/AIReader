import Foundation

/// 书架导入的展示状态。每批保留到提交完成，结果按选择顺序汇总。
struct ImportBatchState {
    private struct Batch {
        let id: UUID
        let total: Int
        var completed = 0
        var report: ImportReport?
    }

    private var batches: [Batch] = []
    private(set) var report: ImportReport?

    var progress: (completed: Int, total: Int)? {
        guard !batches.isEmpty else { return nil }
        return (batches.reduce(0) { $0 + $1.completed }, batches.reduce(0) { $0 + $1.total })
    }

    /// 在创建异步任务前登记，避免已接收的批次还没开始就被上一批收口。
    mutating func begin(total: Int) -> UUID {
        let id = UUID()
        batches.append(Batch(id: id, total: total))
        return id
    }

    mutating func update(_ id: UUID, completed: Int) {
        guard let index = batches.firstIndex(where: { $0.id == id && $0.report == nil }) else { return }
        batches[index].completed = max(batches[index].completed, min(completed, batches[index].total))
    }

    /// 全部提交结束才发布结果。仅一次单本干净成功返回标题，供书架显示短提示。
    mutating func finish(_ id: UUID, report batchReport: ImportReport) -> String? {
        guard let index = batches.firstIndex(where: { $0.id == id && $0.report == nil }) else { return nil }
        batches[index].completed = batches[index].total
        batches[index].report = batchReport
        guard batches.allSatisfy({ $0.report != nil }) else { return nil }

        let hadPresentedReport = report != nil
        var combined = report ?? ImportReport()
        for batch in batches {
            for result in batch.report?.results ?? [] { combined.append(result) }
        }
        // 这是全局清理账本的最新提交快照，不能把各批次的数量相加。
        combined.pendingCleanupCount = batchReport.pendingCleanupCount
        let canShowNotice = !hadPresentedReport && batches.count == 1
        batches.removeAll()
        if canShowNotice, combined.isSingleOutcome, combined.failureCount == 0,
           combined.duplicateCount == 0, combined.pendingCleanupCount == 0,
           let title = combined.importedTitles.first {
            return title
        }
        report = combined
        return nil
    }

    mutating func dismissReport() {
        report = nil
    }
}
