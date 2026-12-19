import Foundation
import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import UIKit

@MainActor
struct ReadiumPublicationService {
    /// 导入阶段需要的元数据与封面。
    ///
    /// `Publication` 不是 `Sendable`，所以它只在 MainActor 内部存活，
    /// 交给导入流程的只有可发送的值。
    func importMetadata(for fileURL: URL) async throws -> EPUBImportMetadata {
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

        let metadata = publication.metadata
        var coverJPEG: Data?
        if let image = try? await publication.cover().get() {
            coverJPEG = image.jpegData(compressionQuality: 0.85)
        }
        return EPUBImportMetadata(
            title: metadata.title,
            authors: metadata.authors.map(\.name),
            coverJPEG: coverJPEG
        )
    }

    func makeEPUBReader(
        for fileURL: URL,
        savedLocation: String?,
        preferences: EPUBPreferences = EPUBPreferences()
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

        let positions = (try? await publication.positions().get()) ?? []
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
                preferences: preferences,
                editingActions: EditingAction.defaultActions + [
                    EditingAction(title: "高亮", action: #selector(ReaderEPUBNavigatorContainer.markSelection(_:)))
                ],
                contentInset: contentInset
            )
        )
        let contents = Self.contents(from: publication)
        let container = ReaderEPUBNavigatorContainer(navigator: navigator)
        return EPUBReaderSession(
            container: container,
            contents: contents,
            positions: EPUBPositions(positions)
        )
    }

    /// 把 Readium 的目录树摘成可跨任务传递的节点，再交给纯函数摊平。
    ///
    /// - 只读 manifest 里的 toc，不调用 `publication.locate(link)`：`Publication` 不是
    ///   `Sendable`，任何 `await` 到它的异步服务都会被 Swift 6 判为跨隔离域传递；
    ///   而目录跳转只需要「哪个资源 + 哪个片段」，用 readingOrder 就能算出来。
    /// - 摊平规则（层级、空标题、条目上限）在 `PublicationContentsFlattener` 里，有单测覆盖。
    private static func contents(from publication: Publication) -> [PublicationContentsItem] {
        PublicationContentsFlattener.flatten(makeNodes(from: publication.manifest.tableOfContents, in: publication))
    }

    private static func makeNodes(from links: [Link], in publication: Publication) -> [ContentsNode] {
        let readingOrder = publication.manifest.readingOrder
        let baseURL = publication.baseURL

        return links.map { link in
            var locatorJSON: String?
            let target = link.url(relativeTo: baseURL)
            if let index = readingOrder.firstIndex(where: { $0.url(relativeTo: baseURL).isEquivalentTo(target.removingFragment()) }) {
                let resource = readingOrder[index]
                let locator = Locator(
                    href: resource.url(),
                    mediaType: resource.mediaType ?? link.mediaType ?? .xhtml,
                    title: link.title,
                    locations: .init(
                        fragments: target.fragment.map { [$0] } ?? []
                    )
                )
                locatorJSON = try? locator.jsonString()
            }
            return ContentsNode(
                title: link.title ?? "",
                locatorJSON: locatorJSON,
                children: makeNodes(from: link.children, in: publication)
            )
        }
    }
}

struct EPUBReaderSession {
    let container: ReaderEPUBNavigatorContainer
    @MainActor var navigator: EPUBNavigatorViewController { container.navigator }
    /// 出版物自带目录。空数组表示这本书没有可用的 nav/NCX，界面需退回章节列表。
    let contents: [PublicationContentsItem]
    let positions: EPUBPositions
}

/// 导入阶段从 EPUB 取到的元数据，全部可跨任务传递。
struct EPUBImportMetadata: Sendable {
    let title: String?
    let authors: [String]
    let coverJPEG: Data?
}

/// 优先使用 Readium 全书位置。自建目录只保留资源和片段，不用资源序号冒充位置。
struct EPUBPositions: Sendable {
    let locations: [Locator]
    private var resources: [String: Range<Int>] = [:]

    init(_ locations: [Locator] = []) {
        self.locations = locations
        for (i, locator) in locations.enumerated() {
            let key = locator.href.removingFragment().string
            resources[key] = (resources[key]?.lowerBound ?? i)..<(i + 1)
        }
    }

    func index(of locator: Locator) -> Int? {
        guard let range = resources[locator.href.removingFragment().string] else { return nil }
        if let number = locator.locations.position, number > 0,
           range.contains(number - 1), locations[number - 1].locations.position == number {
            return number - 1
        }
        let progress = locator.locations.progression ?? 0
        var low = range.lowerBound, high = range.upperBound
        while low < high {
            let mid = (low + high) / 2
            if (locations[mid].locations.progression ?? 0) <= progress { low = mid + 1 } else { high = mid }
        }
        return max(range.lowerBound, low - 1)
    }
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
            try Task.checkCancellation()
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
