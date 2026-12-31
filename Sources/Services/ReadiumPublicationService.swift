import Foundation
import ReadiumShared
import ReadiumStreamer

/// 导入和阅读共用 EPUB 打开流程，阅读时不再解码封面。
@MainActor
struct ReadiumPublicationService {
    @concurrent func openEPUB(at fileURL: URL) async throws -> sending Publication {
        let opened = try await openEPUB(at: fileURL, restoringProgression: nil)
        return opened.publication
    }

    /// 打开 EPUB；提供上次阅读进度（0...1）时同时解析出对应定位，定位失败不影响打开。
    @concurrent func openEPUB(at fileURL: URL, restoringProgression progression: Double?) async throws -> sending (publication: Publication, restoredLocator: Locator?) {
        let httpClient = DefaultHTTPClient()
        let assetRetriever = AssetRetriever(httpClient: httpClient)
        let publicationOpener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: httpClient,
                assetRetriever: assetRetriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )
        guard let absoluteURL = fileURL.anyURL.absoluteURL else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let asset = try await assetRetriever.retrieve(url: absoluteURL).get()
        let publication = try await publicationOpener
            .open(asset: asset, allowUserInteraction: false)
            .get()
        guard publication.conforms(to: .epub) else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        var restored: Locator?
        if let progression, (0...1).contains(progression) {
            restored = await publication.locate(progression: progression)
        }
        return (publication, restored)
    }

    /// 优先使用出版方标记的正文起点；没有标记时只跳过明确标记的封面和目录。
    func initialLocation(in publication: Publication) -> Locator? {
        let order = publication.readingOrder
        let start = publication.landmarks.firstWithRel(.start) ?? order.firstWithRel(.start)
        let link = start ?? order.first { !$0.rels.contains(.cover) && !$0.rels.contains(.contents) }
        guard let url = link?.url(), let target = order.firstWithHREF(url),
              let type = target.mediaType, target != order.first || url.fragment != nil else { return nil }
        return Locator(href: target.url(), mediaType: type,
                       locations: .init(fragments: url.fragment.map { [$0] } ?? []))
    }

    func importMetadata(for fileURL: URL) async throws -> EPUBImportMetadata {
        let publication = try await openEPUB(at: fileURL)
        let metadata = publication.metadata
        let coverResult = await publication.cover()
        let coverJPEG = try? coverResult.get()?.jpegData(compressionQuality: 0.85)
        return EPUBImportMetadata(
            title: metadata.title,
            authors: metadata.authors.map(\.name),
            coverJPEG: coverJPEG ?? nil
        )
    }

    /// 提取 EPUB 的纯文本供朗读使用；只读取本地内容，不写入磁盘。
    @concurrent func extractText(at fileURL: URL) async -> String? {
        guard let publication = try? await openEPUB(at: fileURL),
              let content = publication.content(from: nil) else { return nil }
        let text = await content.text(separator: "\n")
        return text?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 提取 EPUB 朗读文本，并返回每个内容元素在全书文本中的 UTF-16 偏移及章节定位。
    @concurrent func extractSpeechContent(at fileURL: URL) async -> EPUBSpeechContent? {
        guard !Task.isCancelled, let publication = try? await openEPUB(at: fileURL),
              !Task.isCancelled,
              let content = publication.content(from: nil) else { return nil }
        return await EPUBSpeechContent.extract(from: content)
    }
}

struct EPUBImportMetadata: Sendable {
    let title: String?
    let authors: [String]
    let coverJPEG: Data?
}


/// 一个 EPUB 内容元素在全书文本中的起点（UTF-16 偏移）及其章节定位。
struct EPUBSpeechAnchor: Equatable, Sendable {
    let offset: Int
    let locator: Locator

    static func at(_ offset: Int, in anchors: [EPUBSpeechAnchor]) -> EPUBSpeechAnchor? {
        var low = 0
        var high = anchors.count - 1
        var best: EPUBSpeechAnchor?
        while low <= high {
            let mid = (low + high) / 2
            if anchors[mid].offset <= offset {
                best = anchors[mid]
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }

    /// 找出与导航位置最接近的朗读锚点（按全书进度比较）。
    /// 导航位置没有全书进度时返回 nil，调用方应忽略本次位置变化。
    static func nearest(to locator: Locator, in anchors: [EPUBSpeechAnchor]) -> EPUBSpeechAnchor? {
        guard let target = locator.locations.totalProgression else { return nil }
        var best: EPUBSpeechAnchor?
        var bestDistance = Double.infinity
        var bestMatchesHref = false
        for anchor in anchors {
            guard let progression = anchor.locator.locations.totalProgression else { continue }
            let distance = abs(progression - target)
            let matchesHref = anchor.locator.href.anyURL.isEquivalentTo(locator.href)
            if distance < bestDistance || (distance == bestDistance && matchesHref && !bestMatchesHref) {
                best = anchor
                bestDistance = distance
                bestMatchesHref = matchesHref
            }
        }
        return best
    }
}

struct EPUBSpeechContent: Sendable {
    let text: String
    let anchors: [EPUBSpeechAnchor]

    /// 只保留正文和锚点。直接使用可抛错的迭代器，避免 Readium 的 sequence() 捕获取消后继续读取。
    static func extract(from content: any Content) async -> EPUBSpeechContent? {
        let iterator = content.iterator()
        var text = ""
        var anchors: [EPUBSpeechAnchor] = []
        var offset = 0
        do {
            while !Task.isCancelled, let element = try await iterator.next() {
                guard !Task.isCancelled else { return nil }
                guard let piece = (element as? TextualContentElement)?.text, !piece.isEmpty else { continue }
                if !text.isEmpty {
                    text += "\n"
                    offset += 1
                }
                anchors.append(EPUBSpeechAnchor(offset: offset, locator: element.locator))
                text += piece
                offset += piece.utf16.count
            }
        } catch {
            return nil
        }
        guard !Task.isCancelled else { return nil }
        return EPUBSpeechContent(text: text, anchors: anchors)
    }

    /// 返回距离给定文本偏移最近（不超过该偏移）的章节定位。
    func anchor(at offset: Int) -> EPUBSpeechAnchor? {
        EPUBSpeechAnchor.at(offset, in: anchors)
    }
}
