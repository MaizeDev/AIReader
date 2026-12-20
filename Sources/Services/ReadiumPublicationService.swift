import Foundation
import ReadiumShared
import ReadiumStreamer

/// 导入和阅读共用 EPUB 打开流程，阅读时不再解码封面。
@MainActor
struct ReadiumPublicationService {
    @concurrent func openEPUB(at fileURL: URL) async throws -> sending Publication {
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

        return publication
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
}

struct EPUBImportMetadata: Sendable {
    let title: String?
    let authors: [String]
    let coverJPEG: Data?
}
