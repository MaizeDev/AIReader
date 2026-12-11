import Foundation
import ReadiumShared

/// EPUB 句子的轻量锚点：只保留资源 href 与 progression。
///
/// 打开书籍时一次性建好，避免每句朗读都重新解析 Locator JSON，
/// 也避免在句子里存前后各 50 字的上下文。
struct EPUBSentenceAnchor: Sendable {
    let id: UUID
    let href: AnyURL
    let progression: Double

    /// 按 (href, progression) 排序，查找时按 href 过滤 + 二分。
    static func make(from document: PublicationDocument) -> [EPUBSentenceAnchor] {
        var anchors: [EPUBSentenceAnchor] = []
        anchors.reserveCapacity(document.chapters.reduce(0) { $0 + $1.paragraphs.reduce(0) { $0 + $1.sentences.count } })
        for chapter in document.chapters {
            for paragraph in chapter.paragraphs {
                for sentence in paragraph.sentences {
                    guard let locator = try? Locator(jsonString: sentence.sourceLocator) else { continue }
                    anchors.append(EPUBSentenceAnchor(
                        id: sentence.id,
                        href: locator.href,
                        progression: locator.locations.progression ?? 0
                    ))
                }
            }
        }
        return anchors.sorted { lhs, rhs in
            if lhs.href.string != rhs.href.string { return lhs.href.string < rhs.href.string }
            return lhs.progression < rhs.progression
        }
    }

    /// 找到该位置之后的第一句；找不到时退回最后一句。
    static func sentenceID(for locator: Locator, in anchors: [EPUBSentenceAnchor]) -> UUID? {
        let candidates = anchors.filter { $0.href.isEquivalentTo(locator.href) }
        guard !candidates.isEmpty else { return nil }
        let target = locator.locations.progression ?? 0
        var low = 0
        var high = candidates.count
        while low < high {
            let mid = (low + high) / 2
            if candidates[mid].progression < target {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return candidates[min(low, candidates.count - 1)].id
    }
}

/// 解析结果 + 扁平索引 + EPUB 锚点。在后台线程一次算好再交回主线程。
struct PreparedDocument: Sendable {
    let document: PublicationDocument
    let index: DocumentIndex
    let epubAnchors: [EPUBSentenceAnchor]
}

enum PublicationPreparer {
    static func prepare(document: PublicationDocument, format: BookFormat) -> PreparedDocument {
        PreparedDocument(
            document: document,
            index: DocumentIndex(document: document),
            epubAnchors: format == .epub ? EPUBSentenceAnchor.make(from: document) : []
        )
    }
}
