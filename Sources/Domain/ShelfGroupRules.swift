import Foundation

/// 书架分组的纯逻辑。
///
/// 分组名要被用户看懂，所以这里统一做三件事：去空白、拒绝空名、重名时自动加序号。
/// 放在纯函数里便于测试，也避免重名规则散落到 View 里。
enum ShelfGroupRules {
    /// 清洗用户输入的名称；返回 nil 表示这个名字不可用（空或全是空白）。
    static func normalizedName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        return trimmed.isEmpty ? nil : String(trimmed.prefix(20))
    }

    /// 在世界里找一个不与 `existing` 冲突的名字：重名时依次尝试「名称 2」「名称 3」。
    static func uniqueName(_ candidate: String, existing: [String]) -> String {
        guard let base = normalizedName(candidate) else { return "未命名分组" }
        let taken = Set(existing)
        guard taken.contains(base) else { return base }
        var suffix = 2
        while taken.contains("\(base) \(suffix)") {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    /// 删除分组后等同于「未分类」的书数量，用于确认弹窗文案。
    static func bookCount(in group: UUID, books: [Book]) -> Int {
        books.reduce(0) { $0 + ($1.groupID == group ? 1 : 0) }
    }

    /// 分组按显示顺序排序；顺序相同（例如旧数据）时按创建时间，最后按名称兜底。
    static func sorted(_ groups: [ShelfGroup]) -> [ShelfGroup] {
        groups.sorted { lhs, rhs in
            if lhs.sortIndex != rhs.sortIndex { return lhs.sortIndex < rhs.sortIndex }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// 改名后的最终名称：清洗失败时保留原名称，重名时加序号。
    static func renamed(_ raw: String, current: String, otherNames: [String]) -> String {
        guard let cleaned = normalizedName(raw) else { return current }
        return uniqueName(cleaned, existing: otherNames)
    }

    /// 调整分组顺序：把 `moved` 放到 `target` 之前。两者不在列表里时返回 nil。
    ///
    /// 返回新顺序，调用方据此把 `sortIndex` 重写成连续序号。
    static func moving(_ orderedIDs: [UUID], moved: UUID, before target: UUID) -> [UUID]? {
        guard moved != target,
              let fromIndex = orderedIDs.firstIndex(of: moved),
              orderedIDs.contains(target) else { return nil }
        var result = orderedIDs
        result.remove(at: fromIndex)
        // 从后往前拖时目标下标已经前移，直接用「目标在剩余数组里的位置」即可。
        guard let insertIndex = result.firstIndex(of: target) else { return nil }
        result.insert(moved, at: insertIndex)
        return result
    }

    /// 新建分组时使用的下一个序号。
    static func nextSortIndex(for groups: [ShelfGroup]) -> Int {
        (groups.map(\.sortIndex).max() ?? -1) + 1
    }
}
