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
                if let cachedPrepared {
                    apply(cachedPrepared)
                } else {
                    textPreview = try await Task.detached(priority: .userInitiated) {
                        try PlainTextDocumentService().preview(at: url, maximumCharacters: 32_000)
                    }.value
                    isLoading = false
                    prepareSpeechDocument(cacheIsKnownMiss: true)
                }

            case .pdf:
                guard FileManager.default.fileExists(atPath: url.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                if let sourceLocator = readingProgress?.sourceLocator,
                   let page = SourceLocator.pdfPageNumber(from: sourceLocator) {
                    activePDFPageIndex = page
                } else {
                    activePDFPageIndex = readingProgress?.pdfPageIndex ?? 0
                }
                isLoading = false
                prepareSpeechDocument()

            case .epub:
                let session = try await readiumService.makeEPUBReader(
                    for: url,
                    savedLocation: readingProgress?.sourceLocator,
                    preferences: epubPreferences
                )
                epubNavigator = session.navigator
                epubContents = session.contents
                epubPositions = session.positions
                let observer = ReadiumLocationObserver(
                    onLocationChange: { locator in
                        visibleEPUBLocation = locator
                        if let target = pendingEPUBTarget, target.matches(locator) {
                            pendingEPUBTarget = nil
                        } else if playbackController.ownsPlaybackContext(for: book.id) {
                            followsPlayback = false
                        }
                        if let json = try? locator.jsonString() {
                            queueProgressSave(ProgressCheckpoint(sourceLocator: json))
                        }
                    },
                    onError: { message in
                        errorMessage = message
                    }
                )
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
        speechPreparationTask?.cancel()
        isPreparingSpeechContent = true
        speechAvailabilityMessage = nil

        // 解析任务落一条记录：失败时能带原因，额度内可以重试。
        let taskStore = ProcessingTaskStore(context: modelContext)
        let parseTask = taskStore.begin(kind: .documentParsing, bookID: book.id)

        let url = bookFileURL
        let bookID = book.id
        let title = book.title
        let format = book.format
        let cache = PublicationDocumentCacheService()
        speechPreparationTask = Task { @MainActor in
            do {
                let result = try await Task.detached(priority: .userInitiated) { () -> (PreparedDocument, Bool) in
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
                    return (PublicationPreparer.prepare(document: parsedDocument, format: format), false)
                }.value

                guard !Task.isCancelled else { return }
                let (prepared, wasCached) = result
                apply(prepared)
                speechPreparationTask = nil
                isPreparingSpeechContent = false
                speechAvailabilityMessage = format == .pdf && prepared.index.isEmpty
                    ? "此 PDF 没有可朗读的文字。" : nil
                taskStore.succeed(parseTask)

                if !wasCached {
                    Task.detached(priority: .utility) {
                        try? cache.store(prepared.document, sourceURL: url)
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                speechPreparationTask = nil
                isPreparingSpeechContent = false
                speechAvailabilityMessage = error.localizedDescription
                taskStore.fail(parseTask, error: error.localizedDescription)
            }
        }
    }
}
