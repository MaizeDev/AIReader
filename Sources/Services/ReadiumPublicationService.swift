import Foundation
import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer

@MainActor
struct ReadiumPublicationService {
    func makeEPUBReader(
        for fileURL: URL,
        savedLocation: String?,
        fontSize: Double = 1.0,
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
        let navigator = try EPUBNavigatorViewController(
            publication: publication,
            initialLocation: initialLocation,
            config: .init(preferences: EPUBPreferences(fontSize: fontSize, theme: theme))
        )
        return EPUBReaderSession(navigator: navigator, publication: publication)
    }
}

struct EPUBReaderSession {
    let navigator: EPUBNavigatorViewController
    let publication: Publication
}
