import Foundation
import ReadiumShared

/// 结果按原句和原文 UTF-16 范围标识，同一句的不同命中可以独立选择。
struct ReaderSearchHit: Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        let sentenceID: UUID
        let range: NSRange
    }

    let id: ID
    let sentenceIndex: Int
    let chapter: String?
    let before: String
    let match: String
    let after: String

    func sentence(in index: DocumentIndex) -> Sentence? {
        guard index.sentences.indices.contains(sentenceIndex),
              index.sentences[sentenceIndex].id == id.sentenceID else { return nil }
        return index.sentences[sentenceIndex]
    }

    func textAnchor(in index: DocumentIndex) -> TextAnchor? {
        guard let sentence = sentence(in: index), let location = index.location(of: sentence.id) else { return nil }
        return TextAnchor(location.paragraphIndex, offset: sentence.sourceUTF16Offset + id.range.location)
    }

    func epubLocator(in index: DocumentIndex) -> Locator? {
        guard let sentence = sentence(in: index),
              let base = try? Locator(jsonString: sentence.sourceLocator) else { return nil }
        return base.copy(text: { quote in
            quote.before = before.isEmpty ? nil : before
            quote.highlight = match
            quote.after = after.isEmpty ? nil : after
        })
    }
}

enum ReaderSearchService {
    static let maximumHits = 200

    /// 直接用原文查找；大小写折叠和 Unicode 等价匹配后的长度不一定等于关键词长度。
    @concurrent static func search(_ rawQuery: String, in index: DocumentIndex) async throws -> [ReaderSearchHit] {
        try Task.checkCancellation()
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !index.isEmpty else { return [] }
        // 纯汉字不需要区域化大小写规则，仍用非 literal 匹配以保留 Unicode 等价关系。
        let locale = query.unicodeScalars.allSatisfy(\.properties.isUnifiedIdeograph) ? nil : Locale.current
        let stride = 16_384
        let overlap = query.utf16.count * 8
        var hits: [ReaderSearchHit] = []
        for (number, sentence) in index.sentences.enumerated() {
            let text = sentence.originalText as NSString
            var start = 0
            while start < text.length {
                try Task.checkCancellation()
                // 分窗让无标点长句也能响应取消。留出跨界匹配及 Unicode 分解所需的余量。
                let end = min(start + stride + overlap, text.length)
                let range = text.range(of: query, options: .caseInsensitive,
                                       range: NSRange(location: start, length: end - start), locale: locale)
                if end < text.length, range.location == NSNotFound || range.location >= start + stride {
                    start = NSMaxRange(text.rangeOfComposedCharacterSequence(at: start + stride - 1))
                    continue
                }
                guard range.location != NSNotFound, range.length > 0 else { break }
                let composed = text.rangeOfComposedCharacterSequences(for: range)
                start = NSMaxRange(composed)
                guard composed == range else { continue } // 不把组合 emoji 的一部分当作独立命中。

                // 上下文也按组合字符边界截取；列表和 EPUB 定位复用同一份原文。
                let lower = max(0, range.location - 16)
                let upper = min(text.length, start + 24)
                let context = text.rangeOfComposedCharacterSequences(for: NSRange(location: lower, length: upper - lower))
                hits.append(ReaderSearchHit(
                    id: .init(sentenceID: sentence.id, range: range), sentenceIndex: number,
                    chapter: index.chapterTitle(for: sentence.id),
                    before: text.substring(with: NSRange(location: context.location, length: range.location - context.location)),
                    match: text.substring(with: range),
                    after: text.substring(with: NSRange(location: start, length: NSMaxRange(context) - start))
                ))
                if hits.count == maximumHits {
                    try Task.checkCancellation()
                    return hits
                }
            }
        }
        try Task.checkCancellation()
        return hits
    }
}
