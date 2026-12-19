import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// 书籍加载与朗读内容准备。
extension BookReaderView {
    @MainActor
    func loadBook() async {
        isLoading = true
        errorMessage = nil
        book.lastOpenedAt = .now
        let url = bookFileURL
        let bookID = book.id
        let format = book.format
        let cache = PublicationDocumentCacheService()

        do {
            switch format {
            case .txt:
                guard FileManager.default.fileExists(atPath: url.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let cachedPrepared = await Task.detached(priority: .userInitiated) { () -> PreparedDocument? in
                    guard let cached = try? cache.load(bookID: bookID, sourceURL: url) else { return nil }
                    return PublicationPreparer.prepare(document: cached, format: .txt)
                }.value
                guard !Task.isCancelled else { return }
                if let cachedPrepared {
                    apply(cachedPrepared)
                } else {
                    let preview = try await Task.detached(priority: .userInitiated) {
                        try PlainTextDocumentService().preview(at: url, maximumCharacters: 32_000)
                    }.value
                    guard !Task.isCancelled else { return }
                    textPreview = preview
                    isLoading = false
                    prepareSpeechDocument(cacheIsKnownMiss: true)
                }

            case .pdf:
                guard FileManager.default.fileExists(atPath: url.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let saved = readingProgress?.sourceLocator.flatMap(SourceLocator.pdfPageNumber(from:))
                    ?? readingProgress?.pdfPageIndex ?? 0
                activePDFPageIndex = PDFPageNavigation.clampedPage(saved, pageCount: pageCount)
                isLoading = false
                prepareSpeechDocument()

            case .epub:
                let initialPreferences = epubPreferences
                let session = try await readiumService.makeEPUBReader(
                    for: url,
                    savedLocation: readingProgress?.sourceLocator,
                    preferences: initialPreferences
                )
                guard !Task.isCancelled else { return }
                session.container.appliedPreferences = initialPreferences
                epubNavigator = session.navigator
                session.container.onHighlight = { mark in addHighlights([mark]) }
                epubContainer = session.container
                renderEPUBMarks()
                epubContents = session.contents
                epubPositions = session.positions
                let observer = ReadiumLocationObserver(
                    onLocationChange: { locator in
                        visibleEPUBLocation = locator
                        let target = pendingEPUBTarget.flatMap { $0.matches(locator) ? $0 : nil }
                        if target != nil {
                            pendingEPUBTarget = nil
                        } else if playbackController.ownsPlaybackContext(for: book.id) {
                            followsPlayback = false
                        }
                        if let json = try? locator.jsonString() {
                            queueProgressSave(ProgressCheckpoint(sourceLocator: json))
                            if target?.explicit == true { flushProgressSave() }
                        }
                    },
                    onError: { message in
                        errorMessage = message
                    }
                )
                observer.selectionHost = session.container
                observer.onTap = handleTap
                locationObserver = observer
                epubNavigator?.delegate = observer
                isLoading = false
                prepareSpeechDocument()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func apply(_ prepared: PreparedDocument) {
        index = prepared.index
        epubSentenceAnchors = prepared.epubAnchors
        isLoading = false
        textPreview = nil
        if book.format == .txt {
            guard !index.paragraphs.isEmpty else {
                errorMessage = "这本书没有可供阅读的文字。"
                return
            }
            textAnchor = TextAnchor(
                paragraph: min(readingProgress?.txtParagraphIndex ?? 0, max(index.paragraphs.count - 1, 0)),
                locator: readingProgress?.sourceLocator
            )
        }
        if playbackController.ownsPlaybackContext(for: book.id),
           let id = playbackController.activeSentenceID,
           let sentence = index.sentences.first(where: { $0.id == id }) {
            handleSentenceChange(sentence)
        }
    }

    func prepareSpeechDocument(cacheIsKnownMiss: Bool = false) {
        isPreparingSpeechContent = true
        speechAvailabilityMessage = nil

        // 解析任务落一条记录：失败时能带原因，额度内可以重试。
        let writer = ModelContext(modelContext.container)
        writer.autosaveEnabled = false
        let taskStore = ProcessingTaskStore(context: writer)
        let bookID = book.id

        let url = bookFileURL
        let title = book.title
        let format = book.format
        let cache = PublicationDocumentCacheService()
        parsingSession.start(store: taskStore, bookID: bookID) { () async throws -> (PreparedDocument, Bool) in
            try Task.checkCancellation()
            if !cacheIsKnownMiss,
               let cached = try? cache.load(bookID: bookID, sourceURL: url) {
                return (PublicationPreparer.prepare(document: cached, format: format), true)
            }

            let parsedDocument: PublicationDocument
            switch format {
            case .txt:
                parsedDocument = try PlainTextDocumentService().document(at: url, bookID: bookID, title: title)
            case .pdf:
                parsedDocument = try PDFDocumentService().document(at: url, bookID: bookID, title: title)
            case .epub:
                parsedDocument = try await EPUBTextExtractionService().document(at: url, bookID: bookID, title: title)
            }
            try Task.checkCancellation()
            return (PublicationPreparer.prepare(document: parsedDocument, format: format), false)
        } completion: { result in
            isPreparingSpeechContent = false
            switch result {
            case .success(let (prepared, wasCached)):
                apply(prepared)
                speechAvailabilityMessage = format == .pdf && prepared.index.isEmpty
                    ? "此 PDF 没有可朗读的文字。" : nil

                if !wasCached {
                    let library = modelContext.container
                    Task.detached(priority: .utility) {
                        try? await cache.store(prepared.document, sourceURL: url, in: library)
                    }
                }
            case .failure(let error):
                speechAvailabilityMessage = error.localizedDescription
            }
        }
    }
}
