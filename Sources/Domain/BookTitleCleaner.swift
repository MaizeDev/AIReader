import Foundation

/// 只清理展示字段，搜索仍保留原始书名和全部作者。
enum BookTitleCleaner {
    struct Result: Equatable {
        let title: String
        let author: String
    }

    // 只认完整的来源标记，不把“电子书制作”“微信”“校对版”等题材或版本当广告。
    private static let sourceMarker = try? NSRegularExpression(
        pattern: #"^(?:z-?lib(?:rary)?|1lib|libgen|library genesis|anna[’']?s archive|pdfdrive|epubee|bookdown|(?:https?://|www\.)\S+|[a-z0-9-]+\.(?:com|net|org|sk|io|cc|me|info|xyz|top|cn|ru|to|is|se|li)|(?:扫码关注|扫码|关注)(?:微信)?公众号[:：].+)$"#,
        options: .caseInsensitive
    )

    private static func isSource(_ text: String) -> Bool {
        guard !text.isEmpty, let sourceMarker else { return false }
        if !text.contains("."), !text.contains(":"), !text.contains("："), text.allSatisfy({ !$0.isASCII }) {
            return false
        }
        return text.components(separatedBy: CharacterSet(charactersIn: ",，、")).allSatisfy { part in
            let value = part.trimmingCharacters(in: .whitespacesAndNewlines)
            return sourceMarker.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        }
    }

    static func clean(title rawTitle: String, author rawAuthor: String) -> Result {
        var title = normalized(rawTitle)
        var author = removingSources(from: normalized(rawAuthor))
        if isSource(author) { author = "" }

        // 结构化的“书名 -- 作者 -- 出版信息 -- 来源”。只有最后一栏明确标注来源才拆分。
        if title.contains(" -- ") {
            let parts = title.components(separatedBy: " -- ")
            if parts.count >= 4, let last = parts.last, isSource(last), !parts[0].isEmpty {
                title = parts[0]
                if author.isEmpty, !isSource(parts[1]) { author = parts[1] }
            }
        }

        title = removingSources(from: title)
        var displayAuthor = BookDisplayMetadata.author(from: author)
        if let group = BookDisplayMetadata.trailingGroup(in: title) {
            let candidate = BookDisplayMetadata.author(from: group.inner)
            // 仅取明确署名或与已有作者相同的一组，不能因后面跟着来源就猜测卷名是作者。
            let isDuplicate = !displayAuthor.isEmpty && displayAuthor == candidate
            let isCredit = displayAuthor.isEmpty && BookDisplayMetadata.hasCreditMarker(group.inner)
            if !candidate.isEmpty, isDuplicate || isCredit {
                displayAuthor = candidate
                title = group.prefix
            }
        }
        // 清洗后为空时回退再清洗一次原名，仍为空说明只是来源标记，用占位标题。
        if title.isEmpty {
            title = removingSources(from: normalized(rawTitle))
        }
        return Result(title: BookDisplayMetadata.title(from: title.isEmpty ? "未命名书籍" : title), author: displayAuthor)
    }

    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{3000}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removingSources(from raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var value = raw
        for separator in [" -- ", " - ", "_", " | "] {
            if let split = value.range(of: separator, options: .backwards), isSource(String(value[split.upperBound...])) {
                value = String(value[..<split.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
        }
        while let group = BookDisplayMetadata.trailingGroup(in: value), isSource(group.inner) {
            value = group.prefix
        }
        return value
    }
}
