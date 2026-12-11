import PDFKit
import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

struct BookReaderView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var book: Book
    @AppStorage("reader.fontScale") private var fontScale = 1.0
    @AppStorage("reader.lineSpacing") private var readerLineSpacing = 9.0
    @AppStorage("reader.theme") private var readerTheme = "paper"
    @ScaledMetric(relativeTo: .body) private var baseFontSize = 20.0
    @Query private var allReadingProgress: [ReadingProgress]
    @Query private var allBookmarks: [ReadingBookmark]
    @State private var activeProgress: ReadingProgress?
    @State private var isShowingBookmarks = false
    @State private var isShowingContents = false
    @State private var bookmarkError: String?
    @State private var document: PublicationDocument?
    @State private var textPreview: String?
    @State private var speechAvailabilityMessage: String?
    @State private var isPreparingSpeechContent = false
    @State private var speechPreparationTask: Task<Void, Never>?
    @State private var epubSentenceAnchors: [EPUBSentenceAnchor] = []
    @State private var currentParagraphID: Int?
    @State private var activePDFPageIndex = 0
    @State private var epubNavigator: EPUBNavigatorViewController?
    @State private var locationObserver: ReadiumLocationObserver?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var pendingProgressCheckpoint: ProgressCheckpoint?
    @State private var progressSaveTask: Task<Void, Never>?
    @StateObject private var playbackController = ReadingPlaybackController()

    private let readiumService = ReadiumPublicationService()

    private var readingProgress: ReadingProgress? {
        activeProgress ?? allReadingProgress.first { $0.bookID == book.id }
    }

    private var textParagraphs: [Paragraph] {
        document?.chapters.flatMap(\.paragraphs) ?? []
    }

    private var sentences: [Sentence] {
        textParagraphs.flatMap(\.sentences)
    }

    private var readerStartingSentenceID: UUID? {
        if let savedSentenceID = readingProgress?.sentenceID,
           sentences.contains(where: { $0.id == savedSentenceID }) {
            return savedSentenceID
        }
        guard book.format == .epub,
              let locatorJSON = readingProgress?.sourceLocator,
              let currentLocator = try? Locator(jsonString: locatorJSON) else {
            return book.format == .epub ? sentences.first?.id : nil
        }
        let candidates = epubSentenceAnchors.filter { $0.href.isEquivalentTo(currentLocator.href) }
        let progression = currentLocator.locations.progression ?? 0
        return candidates.first(where: { $0.progression >= progression })?.id ?? candidates.last?.id ?? sentences.first?.id
    }

    private var bookmarks: [ReadingBookmark] {
        allBookmarks.filter { $0.bookID == book.id }.sorted { $0.createdAt > $1.createdAt }
    }

    private var canAddBookmark: Bool {
        guard let readingProgress else { return false }
        switch book.format {
        case .txt:
            return !textParagraphs.isEmpty
        case .pdf:
            return true
        case .epub:
            return readingProgress.sourceLocator != nil
        }
    }

    var body: some View {
        Group {
            if let errorMessage {
                ContentUnavailableView(
                    "无法打开这本书",
                    systemImage: "book.closed",
                    description: Text(errorMessage)
                )
            } else if isLoading {
                ProgressView("正在打开…")
            } else {
                readerContent
            }
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: addBookmark) {
                    Label("添加书签", systemImage: "bookmark")
                }
                .disabled(!canAddBookmark)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingBookmarks = true
                } label: {
                    Label("书签列表", systemImage: "bookmark")
                }
                .disabled(bookmarks.isEmpty)
            }
            if book.format == .txt {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isShowingContents = true
                    } label: {
                        Label("目录", systemImage: "list.bullet")
                    }
                    .disabled(document?.chapters.isEmpty ?? true)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Section("文字大小") {
                            Slider(value: $fontScale, in: 0.8...1.6, step: 0.1)
                                .accessibilityLabel("文字大小")
                            Text("\(Int(baseFontSize * fontScale)) 点")
                                .font(.caption)
                        }
                        Section("行距") {
                            Slider(value: $readerLineSpacing, in: 4...20, step: 1)
                                .accessibilityLabel("行距")
                        }
                        Section("阅读底色") {
                            Picker("阅读底色", selection: $readerTheme) {
                                Text("纸白").tag("paper")
                                Text("暖黄").tag("sepia")
                                Text("夜间").tag("night")
                            }
                        }
                    } label: {
                        Label("阅读设置", systemImage: "textformat.size")
                    }
                }
            } else if book.format == .epub {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Section("文字大小") {
                            Slider(value: epubFontSizeBinding, in: 0.8...1.6, step: 0.1)
                                .accessibilityLabel("文字大小")
                            Text("\(Int(baseFontSize * fontScale)) 点")
                                .font(.caption)
                        }
                        Section("阅读底色") {
                            Picker("阅读底色", selection: epubThemeBinding) {
                                Text("纸白").tag("paper")
                                Text("暖黄").tag("sepia")
                                Text("夜间").tag("night")
                            }
                        }
                    } label: {
                        Label("阅读设置", systemImage: "textformat.size")
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingBookmarks) {
            ReadingBookmarksSheet(bookmarks: bookmarks, onSelect: jump(to:))
        }
        .sheet(isPresented: $isShowingContents) {
            ReadingContentsSheet(chapters: document?.chapters ?? [], onSelect: jump(to:))
        }
        .alert("书签保存失败", isPresented: bookmarkErrorPresented) {
            Button("好", role: .cancel) { bookmarkError = nil }
        } message: {
            Text(bookmarkError ?? "请稍后重试。")
        }
        .onAppear {
            playbackController.activateRemoteControls(title: book.title, author: book.author)
        }
        .onDisappear {
            flushProgressSave()
            speechPreparationTask?.cancel()
            playbackController.stop()
            playbackController.deactivateRemoteControls()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { flushProgressSave() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !sentences.isEmpty {
                ReadingPlayerBar(
                    controller: playbackController,
                    sentences: sentences,
                    startingSentenceID: readerStartingSentenceID
                )
            } else if isPreparingSpeechContent {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(book.format == .txt ? "正在准备全文与朗读…" : "正在准备朗读内容…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.regularMaterial)
            } else if let speechAvailabilityMessage {
                Label(speechAvailabilityMessage, systemImage: "speaker.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial)
            }
        }
        .task(id: book.id) {
            prepareProgress()
            playbackController.onSentenceChange = { sentence in
                let chapterID = document?.chapters.first(where: { chapter in
                    chapter.paragraphs.contains(where: { $0.sentences.contains(where: { $0.id == sentence.id }) })
                })?.id
                queueProgressSave(ProgressCheckpoint(
                    chapterID: chapterID,
                    sentenceID: sentence.id,
                    sourceLocator: sentence.sourceLocator,
                    txtParagraphIndex: book.format == .txt
                        ? textParagraphs.firstIndex(where: { $0.sentences.contains(where: { $0.id == sentence.id }) })
                        : nil,
                    pdfPageIndex: book.format == .pdf ? pdfPageIndex(from: sentence.sourceLocator) : nil
                ))
                if book.format == .epub,
                   let epubNavigator,
                   let locator = try? Locator(jsonString: sentence.sourceLocator) {
                    Task { @MainActor in
                        _ = await epubNavigator.go(to: locator)
                    }
                }
            }
            await loadBook()
        }
    }

    @ViewBuilder
    private var readerContent: some View {
        switch book.format {
        case .txt:
            textReader
        case .pdf:
            PDFKitReaderView(
                url: bookFileURL,
                pageIndex: Binding(
                    get: { activePDFPageIndex },
                    set: { newPageIndex in
                        activePDFPageIndex = newPageIndex
                        let pageLocator = "pdf://page/\(newPageIndex)"
                        let chapter = document?.chapters.first(where: { $0.sourceLocator == pageLocator })
                        queueProgressSave(ProgressCheckpoint(
                            chapterID: chapter?.id,
                            sentenceID: chapter?.paragraphs.first?.sentences.first?.id,
                            sourceLocator: pageLocator,
                            pdfPageIndex: newPageIndex
                        ))
                    }
                )
            )
            .ignoresSafeArea(edges: .bottom)
        case .epub:
            if let epubNavigator {
                EPUBNavigatorHost(navigator: epubNavigator)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ContentUnavailableView("EPUB 阅读器不可用", systemImage: "book.closed")
            }
        }
    }

    private var textReader: some View {
        Group {
            if !textParagraphs.isEmpty {
                textDocumentReader
            } else if let textPreview {
                ScrollView {
                    Text(textPreview)
                        .font(.system(size: baseFontSize * fontScale, design: .serif))
                        .foregroundStyle(readerForeground)
                        .lineSpacing(readerLineSpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.horizontal, 26)
                        .padding(.top, 28)
                        .padding(.bottom, 70)
                }
                .background(readerBackground)
            } else {
                ProgressView("正在打开文本…")
            }
        }
    }

    private var textDocumentReader: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(textParagraphs.indices, id: \.self) { index in
                    Text(attributedText(for: textParagraphs[index]))
                        .font(.system(size: baseFontSize * fontScale, design: .serif))
                        .foregroundStyle(readerForeground)
                        .lineSpacing(readerLineSpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .id(index)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 70)
        }
        .background(readerBackground)
        .scrollPosition(id: $currentParagraphID, anchor: .top)
        .onChange(of: currentParagraphID) { _, newValue in
            guard let newValue else { return }
            if let location = textLocation(at: newValue) {
                let activeSentence = location.paragraph.sentences.first(where: { $0.id == playbackController.activeSentenceID })
                let sentence = activeSentence ?? location.paragraph.sentences.first
                queueProgressSave(ProgressCheckpoint(
                    chapterID: location.chapter.id,
                    sentenceID: sentence?.id,
                    sourceLocator: sentence?.sourceLocator ?? location.paragraph.sourceLocator,
                    txtParagraphIndex: newValue
                ))
            }
        }
        .onChange(of: playbackController.activeSentenceID) { _, sentenceID in
            guard let sentenceID,
                  let paragraphIndex = textParagraphs.firstIndex(where: { $0.sentences.contains(where: { $0.id == sentenceID }) }) else { return }
            currentParagraphID = paragraphIndex
        }
    }

    private var readerBackground: SwiftUI.Color {
        switch readerTheme {
        case "sepia": Color(red: 0.96, green: 0.92, blue: 0.83)
        case "night": Color(red: 0.10, green: 0.11, blue: 0.10)
        default: Color(red: 0.98, green: 0.97, blue: 0.94)
        }
    }

    private var readerForeground: SwiftUI.Color {
        readerTheme == "night" ? Color(red: 0.88, green: 0.87, blue: 0.82) : Color(red: 0.15, green: 0.17, blue: 0.15)
    }

    private var epubFontSizeBinding: Binding<Double> {
        Binding(
            get: { fontScale },
            set: {
                fontScale = $0
                updateEPUBPreferences()
            }
        )
    }

    private var epubThemeBinding: Binding<String> {
        Binding(
            get: { readerTheme },
            set: {
                readerTheme = $0
                updateEPUBPreferences()
            }
        )
    }

    private var epubTheme: ReadiumNavigator.Theme {
        switch readerTheme {
        case "night": .dark
        case "sepia": .sepia
        default: .light
        }
    }

    private func updateEPUBPreferences() {
        epubNavigator?.submitPreferences(EPUBPreferences(fontSize: fontScale, theme: epubTheme))
    }

    private var bookmarkErrorPresented: Binding<Bool> {
        Binding(
            get: { bookmarkError != nil },
            set: { if !$0 { bookmarkError = nil } }
        )
    }

    private func addBookmark() {
        flushProgressSave()
        guard let progress = readingProgress else { return }
        let position: Int?
        let locator: String?
        var label: String
        switch book.format {
        case .txt:
            let index = currentParagraphID ?? progress.txtParagraphIndex
            position = index
            locator = textParagraphs.indices.contains(index) ? textParagraphs[index].sourceLocator : nil
            let excerpt = textParagraphs.indices.contains(index) ? textParagraphs[index].originalText : ""
            label = String(excerpt.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty { label = "段落 \(index + 1)" }
        case .pdf:
            position = progress.pdfPageIndex
            locator = "pdf://page/\(progress.pdfPageIndex)"
            label = "第 \(progress.pdfPageIndex + 1) 页"
        case .epub:
            position = nil
            locator = progress.sourceLocator
            label = "阅读位置 \(bookmarks.count + 1)"
        }

        modelContext.insert(ReadingBookmark(
            bookID: book.id,
            title: label,
            sourceLocator: locator,
            positionIndex: position
        ))
        do {
            try modelContext.save()
        } catch {
            bookmarkError = error.localizedDescription
        }
    }

    private func jump(to bookmark: ReadingBookmark) {
        switch book.format {
        case .txt:
            guard let index = bookmark.positionIndex else { return }
            currentParagraphID = min(max(index, 0), max(textParagraphs.count - 1, 0))
        case .pdf:
            guard let index = bookmark.positionIndex else { return }
            activePDFPageIndex = index
            queueProgressSave(ProgressCheckpoint(
                sourceLocator: "pdf://page/\(index)",
                pdfPageIndex: index
            ))
        case .epub:
            guard let json = bookmark.sourceLocator,
                  let locator = try? Locator(jsonString: json),
                  let epubNavigator else { return }
            Task { @MainActor in
                _ = await epubNavigator.go(to: locator)
            }
        }
    }

    private func jump(to chapter: Chapter) {
        var firstParagraphIndex = 0
        for currentChapter in document?.chapters ?? [] {
            if currentChapter.id == chapter.id {
                currentParagraphID = firstParagraphIndex
                return
            }
            firstParagraphIndex += currentChapter.paragraphs.count
        }
    }

    private var bookFileURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Books", directoryHint: .isDirectory)
        return directory.appending(path: book.storedFileName)
    }

    @MainActor
    private func prepareProgress() {
        if let existing = allReadingProgress.first(where: { $0.bookID == book.id }) {
            activeProgress = existing
        } else {
            let progress = ReadingProgress(bookID: book.id)
            modelContext.insert(progress)
            activeProgress = progress
        }
    }

    @MainActor
    private func loadBook() async {
        isLoading = true
        errorMessage = nil
        book.lastOpenedAt = .now
        do {
            switch book.format {
            case .txt:
                guard FileManager.default.fileExists(atPath: bookFileURL.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let url = bookFileURL
                let bookID = book.id
                let cache = PublicationDocumentCacheService()
                let cachedDocument = await Task.detached(priority: .userInitiated) {
                    try? cache.load(bookID: bookID, sourceURL: url)
                }.value
                if let cachedDocument {
                    document = cachedDocument
                    currentParagraphID = min(readingProgress?.txtParagraphIndex ?? 0, max(textParagraphs.count - 1, 0))
                    isLoading = false
                } else {
                    textPreview = try await Task.detached(priority: .userInitiated) {
                        try PlainTextDocumentService().preview(at: url, maximumCharacters: 32_000)
                    }.value
                    isLoading = false
                    prepareSpeechDocument(cacheIsKnownMiss: true)
                }
            case .pdf:
                guard FileManager.default.fileExists(atPath: bookFileURL.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                if let sourceLocator = readingProgress?.sourceLocator,
                   sourceLocator.hasPrefix("pdf://page/"),
                   let page = Int(sourceLocator.dropFirst("pdf://page/".count).prefix(while: \.isNumber)) {
                    activePDFPageIndex = page
                } else {
                    activePDFPageIndex = readingProgress?.pdfPageIndex ?? 0
                }
                isLoading = false
                prepareSpeechDocument()
            case .epub:
                let session = try await readiumService.makeEPUBReader(
                    for: bookFileURL,
                    savedLocation: readingProgress?.sourceLocator,
                    fontSize: fontScale,
                    theme: epubTheme
                )
                epubNavigator = session.navigator
                let observer = ReadiumLocationObserver(
                    onLocationChange: { locationJSON in
                        queueProgressSave(ProgressCheckpoint(sourceLocator: locationJSON))
                    },
                    onError: { message in
                        errorMessage = message
                    }
                )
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

    private func prepareSpeechDocument(cacheIsKnownMiss: Bool = false) {
        speechPreparationTask?.cancel()
        isPreparingSpeechContent = true
        speechAvailabilityMessage = nil

        let url = bookFileURL
        let bookID = book.id
        let title = book.title
        let format = book.format
        let cache = PublicationDocumentCacheService()
        speechPreparationTask = Task { @MainActor in
            do {
                let (preparedDocument, wasCached) = try await Task.detached(priority: .userInitiated) {
                    if !cacheIsKnownMiss,
                       let cached = try? cache.load(bookID: bookID, sourceURL: url) {
                        return (cached, true)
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
                    return (parsedDocument, false)
                }.value

                guard !Task.isCancelled else { return }
                document = preparedDocument
                textPreview = nil
                if format == .txt {
                    currentParagraphID = min(readingProgress?.txtParagraphIndex ?? 0, max(textParagraphs.count - 1, 0))
                }
                if format == .epub {
                    epubSentenceAnchors = sentences.compactMap { sentence in
                        guard let locator = try? Locator(jsonString: sentence.sourceLocator) else { return nil }
                        return EPUBSentenceAnchor(
                            id: sentence.id,
                            href: locator.href,
                            progression: locator.locations.progression ?? 0
                        )
                    }
                }
                speechPreparationTask = nil
                isPreparingSpeechContent = false
                speechAvailabilityMessage = nil

                if !wasCached {
                    Task.detached(priority: .utility) {
                        try? cache.store(preparedDocument, sourceURL: url)
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                speechPreparationTask = nil
                isPreparingSpeechContent = false
                speechAvailabilityMessage = error.localizedDescription
            }
        }
    }

    private func textLocation(at flattenedIndex: Int) -> (chapter: Chapter, paragraph: Paragraph)? {
        var remainingIndex = flattenedIndex
        for chapter in document?.chapters ?? [] {
            if remainingIndex < chapter.paragraphs.count {
                return (chapter, chapter.paragraphs[remainingIndex])
            }
            remainingIndex -= chapter.paragraphs.count
        }
        return nil
    }

    private func queueProgressSave(_ checkpoint: ProgressCheckpoint) {
        pendingProgressCheckpoint = checkpoint
        guard progressSaveTask == nil else { return }
        progressSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            flushProgressSave()
        }
    }

    private func flushProgressSave() {
        progressSaveTask?.cancel()
        progressSaveTask = nil
        guard let checkpoint = pendingProgressCheckpoint,
              let progress = readingProgress else { return }
        if let chapterID = checkpoint.chapterID { progress.chapterID = chapterID }
        if let sentenceID = checkpoint.sentenceID { progress.sentenceID = sentenceID }
        if let sourceLocator = checkpoint.sourceLocator { progress.sourceLocator = sourceLocator }
        if let txtParagraphIndex = checkpoint.txtParagraphIndex { progress.txtParagraphIndex = txtParagraphIndex }
        if let pdfPageIndex = checkpoint.pdfPageIndex { progress.pdfPageIndex = pdfPageIndex }
        progress.updatedAt = .now
        pendingProgressCheckpoint = nil
    }

    private func pdfPageIndex(from locator: String) -> Int? {
        guard locator.hasPrefix("pdf://page/") else { return nil }
        return Int(locator.dropFirst("pdf://page/".count).prefix(while: \.isNumber))
    }

    private func attributedText(for paragraph: Paragraph) -> AttributedString {
        var attributedText = AttributedString(paragraph.originalText)
        guard let activeSentenceID = playbackController.activeSentenceID,
              let sentence = paragraph.sentences.first(where: { $0.id == activeSentenceID }),
              let sourceRange = Range(
                NSRange(location: sentence.sourceUTF16Offset, length: sentence.sourceUTF16Length),
                in: paragraph.originalText
              ),
              let attributedRange = Range(sourceRange, in: attributedText) else {
            return attributedText
        }
        attributedText[attributedRange].backgroundColor = UIColor(red: 0.82, green: 0.87, blue: 0.76, alpha: 1)
        return attributedText
    }
}

private struct ProgressCheckpoint {
    var chapterID: UUID? = nil
    var sentenceID: UUID? = nil
    var sourceLocator: String? = nil
    var txtParagraphIndex: Int? = nil
    var pdfPageIndex: Int? = nil
}

private struct EPUBSentenceAnchor: Sendable {
    let id: UUID
    let href: AnyURL
    let progression: Double
}

@MainActor
private final class ReadiumLocationObserver: EPUBNavigatorDelegate {
    private let onLocationChange: (String) -> Void
    private let onError: (String) -> Void

    init(onLocationChange: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        self.onLocationChange = onLocationChange
        self.onError = onError
    }

    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        guard let locationJSON = try? locator.jsonString() else { return }
        onLocationChange(locationJSON)
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        onError(String(describing: error))
    }
}

private struct EPUBNavigatorHost: UIViewControllerRepresentable {
    let navigator: EPUBNavigatorViewController

    func makeUIViewController(context: Context) -> EPUBNavigatorViewController {
        navigator
    }

    func updateUIViewController(_ viewController: EPUBNavigatorViewController, context: Context) {}
}

private struct PDFKitReaderView: UIViewRepresentable {
    let url: URL
    @Binding var pageIndex: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(pageIndex: $pageIndex)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.usePageViewController(true, withViewOptions: nil)
        pdfView.document = PDFDocument(url: url)
        if let document = pdfView.document,
           let page = document.page(at: min(max(pageIndex, 0), max(document.pageCount - 1, 0))) {
            pdfView.go(to: page)
        }
        context.coordinator.observe(pdfView)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        if let document = pdfView.document,
           let currentPage = pdfView.currentPage,
           document.index(for: currentPage) != pageIndex,
           let page = document.page(at: min(max(pageIndex, 0), max(document.pageCount - 1, 0))) {
            pdfView.go(to: page)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        private var pageIndex: Binding<Int>
        private weak var pdfView: PDFView?

        init(pageIndex: Binding<Int>) {
            self.pageIndex = pageIndex
            super.init()
        }

        func observe(_ pdfView: PDFView) {
            self.pdfView = pdfView
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(pageDidChange(_:)),
                name: .PDFViewPageChanged,
                object: pdfView
            )
        }

        @objc private func pageDidChange(_ notification: Notification) {
            guard let pdfView, let page = pdfView.currentPage,
                  let document = pdfView.document else { return }
            pageIndex.wrappedValue = document.index(for: page)
        }
    }
}
