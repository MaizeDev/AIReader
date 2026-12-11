import Foundation
import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import UIKit

@MainActor
struct ReadiumPublicationService {
    func makeEPUBReader(
        for fileURL: URL,
        savedLocation: String?,
        fontSize: Double = 1.0,
        lineHeight: Double? = nil,
        theme: ReadiumNavigator.Theme = .light
    ) async throws -> EPUBReaderSession {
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

        var initialLocation: Locator?
        if let savedLocation {
            initialLocation = try? Locator(jsonString: savedLocation)
        }
        // Readium 默认用窗口 safeArea 与 contentInset 的较大值作为正文内边距，
        // SwiftUI 已经让出导航栏，两层叠加会形成约 250pt 的空白，这里统一归零，
        // 由阅读页通过 navigatorContentInset 提供实际需要的少量留白。
        var contentInset: [UIUserInterfaceSizeClass: EPUBContentInsets] = [:]
        for sizeClass in [UIUserInterfaceSizeClass.compact, .regular, .unspecified] {
            contentInset[sizeClass] = (top: 0, bottom: 0)
        }
        let navigator = try EPUBNavigatorViewController(
            publication: publication,
            initialLocation: initialLocation,
            config: .init(
                preferences: EPUBPreferences(fontSize: fontSize, lineHeight: lineHeight, theme: theme),
                contentInset: contentInset
            )
        )
        return EPUBReaderSession(navigator: navigator, publication: publication)
    }
}

struct EPUBReaderSession {
    let navigator: EPUBNavigatorViewController
    let publication: Publication
}

enum EPUBTextExtractionError: LocalizedError {
    case contentServiceUnavailable
    case noReadableText

    var errorDescription: String? {
        switch self {
        case .contentServiceUnavailable:
            "这个 EPUB 暂时无法提取文字，无法开启朗读。"
        case .noReadableText:
            "这个 EPUB 中没有可提取的文字，可能是图片扫描版。"
        }
    }
}

struct EPUBTextExtractionService {
    func document(at fileURL: URL, bookID: UUID, title: String) async throws -> PublicationDocument {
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

        guard let content = publication.content() else {
            throw EPUBTextExtractionError.contentServiceUnavailable
        }

        let elements = await content.elements()
        let readingOrder = publication.readingOrder
        var blocksByResource = Array(repeating: [SourceTextBlock](), count: readingOrder.count)
        var headingsByResource: [Int: String] = [:]

        // 预建 href → 阅读顺序下标，避免每个元素都线性扫描一次 readingOrder。
        var indexByHref: [String: Int] = [:]
        for (index, link) in readingOrder.enumerated() {
            indexByHref[link.url().string] = index
        }

        for element in elements {
            guard let textElement = element as? TextContentElement,
                  let text = textElement.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty,
                  let resourceIndex = indexByHref[element.locator.href.string],
                  let locator = try? element.locator.jsonString() else { continue }
            blocksByResource[resourceIndex].append(SourceTextBlock(text: text, locator: locator))
            if headingsByResource[resourceIndex] == nil, isHeading(textElement.role) {
                headingsByResource[resourceIndex] = text
            }
        }

        let chapters = readingOrder.enumerated().compactMap { index, link -> SourceChapter? in
            let blocks = blocksByResource[index]
            guard !blocks.isEmpty else { return nil }
            return SourceChapter(
                title: link.title ?? headingsByResource[index] ?? "\(title) · \(index + 1)",
                locator: link.url().string,
                paragraphs: blocks
            )
        }
        guard chapters.contains(where: { !$0.paragraphs.isEmpty }) else {
            throw EPUBTextExtractionError.noReadableText
        }

        return SentenceSegmentationService().makeDocument(
            bookID: bookID,
            chapters: chapters,
            // locator 只保留 Readium 原始定位，不再为每句嵌入前后 50 字上下文：
            // 那会让缓存体积远超正文本身，解码也慢。高亮需要时再按句子文本重建。
            sentenceLocator: { _, baseLocator, _, _ in baseLocator }
        )
    }

    private func isHeading(_ role: TextContentElement.Role) -> Bool {
        if case .heading = role { return true }
        return false
    }
}
