import Foundation

/// 展示层使用的书名与作者清理规则。
///
/// 原始元数据保持不动，只在界面显示时处理，避免破坏搜索与重新导入。
enum BookDisplayMetadata {
    /// 丛书类括号内容的关键词。命中才去掉，避免误删书名自带的括号。
    private static let seriesKeywords = [
        "丛书", "译丛", "文库", "文集", "全集", "系列", "典藏",
        "选集", "作品集", "套装", "书系", "读本", "合集",
    ]

    private static let bracketPairs: [(open: Character, close: Character)] = [
        ("（", "）"), ("(", ")"), ("【", "】"), ("[", "]"),
    ]

    /// 去掉末尾的丛书名括号，例如“卡拉马佐夫兄弟（中国翻译家译丛）”。
    static func title(from raw: String) -> String {
        var value = raw
            .replacingOccurrences(of: "\u{3000}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var didStrip = true
        while didStrip {
            didStrip = false
            for pair in bracketPairs {
                guard value.last == pair.close,
                      let openIndex = value.lastIndex(of: pair.open),
                      openIndex < value.index(before: value.endIndex) else { continue }
                let inner = value[value.index(after: openIndex)..<value.index(before: value.endIndex)]
                if seriesKeywords.contains(where: { inner.contains($0) }) {
                    value = String(value[..<openIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                    didStrip = true
                }
            }
        }

        return value.isEmpty ? raw : value
    }

    /// 只取第一作者，并去掉国籍括号与“著/译”等角色后缀。
    static func author(from raw: String) -> String {
        var value = raw
            .replacingOccurrences(of: "\u{3000}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }

        value = removingLeadingNationality(from: value)

        // 多作者时只取第一个。
        let separators = CharacterSet(charactersIn: "、,，;；/／&")
        if let range = value.rangeOfCharacter(from: separators) {
            value = String(value[..<range.lowerBound])
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)

        // 去掉角色后缀。
        let roleMarkers = ["编著", "主编", "著", "译", "编", "绘", "等"]
        for marker in roleMarkers {
            if let range = value.range(of: marker) {
                let prefix = String(value[..<range.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty {
                    value = prefix
                    break
                }
            }
        }

        value = value
            .trimmingCharacters(in: CharacterSet(charactersIn: " :：·."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }

    /// 去掉开头的国籍/朝代括号，例如“（俄）”“[英]”。
    private static func removingLeadingNationality(from raw: String) -> String {
        var value = raw
        var didStrip = true
        while didStrip {
            didStrip = false
            for pair in bracketPairs {
                guard value.first == pair.open,
                      let closeIndex = value.firstIndex(of: pair.close),
                      closeIndex > value.startIndex else { continue }
                let inner = value[value.index(after: value.startIndex)..<closeIndex]
                // 国籍/朝代标注一般很短，长括号内容可能是书名的一部分。
                if inner.count <= 6 {
                    value = String(value[value.index(after: closeIndex)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    didStrip = true
                }
            }
        }
        return value
    }
}
