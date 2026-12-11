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

        for element in elements {
            guard let textElement = element as? TextContentElement,
                  let text = textElement.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty,
                  let resourceIndex = readingOrder.firstIndex(where: {
                      $0.url().isEquivalentTo(element.locator.href)
                  }),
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
            sentenceLocator: { text, baseLocator, offset, length in
                guard let locator = try? Locator(jsonString: baseLocator),
                      let range = Range(NSRange(location: offset, length: length), in: text) else {
                    return baseLocator
                }
                let before = String(text[..<range.lowerBound].suffix(50))
                let after = String(text[range.upperBound...].prefix(50))
                let highlight = String(text[range])
                return (try? locator.copy(text: { quote in
                    quote.after = after
                    quote.before = before
                    quote.highlight = highlight
                }).jsonString())
                    ?? baseLocator
            }
        )
    }

    private func isHeading(_ role: TextContentElement.Role) -> Bool {
        if case .heading = role { return true }
        return false
    }
}
