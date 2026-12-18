import Foundation

/// 单个文件的导入结果。
enum ImportItemResult: Equatable, Sendable {
    case imported(title: String)
    case duplicate(title: String)
    case failed(fileName: String, reason: String)

    var displayName: String {
        switch self {
        case .imported(let title): title
        case .duplicate(let title): title
        case .failed(let fileName, _): fileName
        }
    }
}

/// 一次（可能多选）导入的汇总。
///
/// 多选导入时用户需要知道「哪几本成功了、哪几本本来就在、哪几本失败了」，
/// 而不是只看到一句「操作失败」。汇总逻辑是纯函数，便于单元测试。
struct ImportReport: Equatable, Sendable {
    private(set) var results: [ImportItemResult] = []
    var pendingCleanupCount = 0

    var importedTitles: [String] {
        results.compactMap { if case .imported(let title) = $0 { return title } else { return nil } }
    }

    var duplicates: [String] {
        results.compactMap { if case .duplicate(let title) = $0 { return title } else { return nil } }
    }

    var failures: [(fileName: String, reason: String)] {
        results.compactMap {
            if case .failed(let fileName, let reason) = $0 { return (fileName, reason) } else { return nil }
        }
    }

    var importedCount: Int { importedTitles.count }
    var duplicateCount: Int { duplicates.count }
    var failureCount: Int { failures.count }
    var isEmpty: Bool { results.isEmpty }
    /// 只有一件事发生时不值得单独弹一页。
    var isSingleOutcome: Bool { results.count == 1 }

    /// 标题：一次导入里有失败就明确说出来，避免用户以为全成功。
    var title: String {
        if failureCount > 0 { return importedCount == 0 ? "书籍导入失败" : "部分书籍导入失败" }
        guard importedCount > 0 else { return "没有导入新书" }
        return "导入完成"
    }

    /// 一句话概要，用于列表头。
    var summary: String {
        var parts: [String] = []
        if importedCount > 0 { parts.append("导入 \(importedCount) 本") }
        if duplicateCount > 0 { parts.append("\(duplicateCount) 本已在书架") }
        if failureCount > 0 { parts.append("\(failureCount) 本失败") }
        if pendingCleanupCount > 0 {
            parts.append("还有 \(pendingCleanupCount) 个副本未删除，下次导入时重试清理")
        }
        return parts.joined(separator: " · ")
    }

    mutating func append(_ result: ImportItemResult) {
        results.append(result)
    }
}
