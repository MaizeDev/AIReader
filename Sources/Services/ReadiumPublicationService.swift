import Foundation
import ReadiumShared
import ReadiumStreamer

/// 只负责导入 EPUB 所需的元数据和封面，不创建阅读器或阅读会话。
@MainActor
struct ReadiumPublicationService {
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
