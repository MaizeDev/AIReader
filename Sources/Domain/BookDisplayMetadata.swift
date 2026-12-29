import Foundation

/// 展示层使用的书名与作者清理规则，原始元数据保持不动。
enum BookDisplayMetadata {
    private static let seriesSuffixes = [
        "丛书", "译丛", "文库", "文集", "全集", "系列", "典藏",
        "选集", "作品集", "套装", "书系", "读本", "合集",
    ]
    private static let brackets: [Character: Character] = ["（": "）", "(": ")", "【": "】", "[": "]"]
    private static let roles = ["编著", "主编", "著", "译", "编", "绘", "等"]

    /// 跳过没有配对的括号或含同类嵌套的副标题，宁可不清理也不从中间截断。
    static func trailingGroup(in value: String) -> (prefix: String, inner: String)? {
        guard !value.isEmpty,
              let end = value.last,
              let start = brackets.first(where: { $0.value == end })?.key,
              let open = value.lastIndex(of: start),
              value.index(after: open) <= value.index(before: value.endIndex)
        else { return nil }
        let inner = value[value.index(after: open)..<value.index(before: value.endIndex)]
        let prefix = value[..<open]
        guard !inner.contains(end), prefix.last(where: { $0 == start || $0 == end }) != start else { return nil }
        return (prefix.trimmingCharacters(in: .whitespacesAndNewlines),
                inner.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 只去掉丛书后缀，“典藏版”“全集·下册”等包含版本身份的括号保留。
    static func title(from raw: String) -> String {
        var value = raw.replacingOccurrences(of: "\u{3000}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        while let group = trailingGroup(in: value), seriesSuffixes.contains(where: group.inner.hasSuffix) {
            value = group.prefix
        }
        return value.isEmpty ? raw : value
    }

    static func hasCreditMarker(_ text: String) -> Bool {
        if roles.contains(where: { text.hasSuffix(" " + $0) }) { return true }
        // 标注国籍或朝代的作者，例如 “金观涛 [美] 华国凡”。
        return text.contains { brackets[$0] != nil } && removingNationality(from: text) != text
    }

    /// 只取第一作者，角色只在末尾剥离，避免把“黄译文”等人名截成一个字。
    static func author(from raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var value = raw.replacingOccurrences(of: "\u{3000}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if let separator = value.rangeOfCharacter(from: CharacterSet(charactersIn: "、,，;；/／&")) {
            value = String(value[..<separator.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        value = removingNationality(from: value)
        // 纯中文多作者用空格分隔；保留西文人名中的空格。
        if value.contains(" "), value.allSatisfy({ $0 == " " || $0 == "·" || $0.isCJK }) {
            value = String(value.split(separator: " ").first ?? "")
        }
        if let role = roles.first(where: value.hasSuffix) {
            let name = value.dropLast(role.count)
            if name.count >= 2 { value = String(name) }
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " :：·.").union(.whitespacesAndNewlines))
    }

    // 短括号也可能是版本、笔名或组织名。只剥离能明确辨认的国籍与朝代。
    private static let origins: Set<String> = [
        "中", "英", "美", "法", "俄", "日", "德", "意", "韩", "加", "西", "澳", "苏", "苏联", "古希腊", "古罗马",
        "中国", "英国", "美国", "法国", "俄国", "俄罗斯", "日本", "德国", "意大利", "韩国", "加拿大", "西班牙",
        "汉", "晋", "唐", "宋", "元", "明", "清", "民国",
    ]

    private static func removingNationality(from raw: String) -> String {
        var value = raw
        while let open = value.firstIndex(where: { brackets[$0] != nil }),
              let end = brackets[value[open]], let close = value[open...].firstIndex(of: end) {
            let inner = value[value.index(after: open)..<close]
            let rest = value[value.index(after: close)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard origins.contains(String(inner)), !rest.isEmpty else { break }
            if open != value.startIndex {
                guard value[value.index(before: open)].isWhitespace else { break }
                return value[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            value = rest
        }
        return value
    }
}

private extension Character {
    var isCJK: Bool {
        unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
    }
}
