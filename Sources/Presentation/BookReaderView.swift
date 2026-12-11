import PDFKit
import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

struct BookReaderView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var book: Book
    @AppStorage("reader.fontScale") private var fontScale = 1.0
    @AppStorage("reader.lineSpacing") private var readerLineSpacing = 9.0
    @AppStorage("reader.theme") private var readerTheme = "paper"
    @ScaledMetric(relativeTo: .body) private var baseFontSize = 20.0
    @Query private var allReadingProgress: [ReadingProgress]
    @State private var activeProgress: ReadingProgress?
    @State private var document: PublicationDocument?
    @State private var currentParagraphID: Int?
    @State private var epubNavigator: EPUBNavigatorViewController?
    @State private var locationObserver: ReadiumLocationObserver?
    @State private var errorMessage: String?
    @State private var isLoading = true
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
            if book.format == .txt {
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
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !sentences.isEmpty {
                ReadingPlayerBar(
                    controller: playbackController,
                    sentences: sentences,
                    startingSentenceID: readingProgress?.sentenceID
                )
            }
        }
        .task(id: book.id) {
            prepareProgress()
            playbackController.onSentenceChange = { sentence in
                readingProgress?.sentenceID = sentence.id
                readingProgress?.sourceLocator = sentence.sourceLocator
                readingProgress?.chapterID = document?.chapters.first(where: { chapter in
                    chapter.paragraphs.contains(where: { $0.sentences.contains(where: { $0.id == sentence.id }) })
                })?.id
                readingProgress?.updatedAt = .now
                book.lastOpenedAt = .now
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
                    get: { readingProgress?.pdfPageIndex ?? 0 },
                    set: { newPageIndex in
                        readingProgress?.pdfPageIndex = newPageIndex
                        let pageLocator = "pdf://page/\(newPageIndex)"
                        readingProgress?.sourceLocator = pageLocator
                        if let chapter = document?.chapters.first(where: { $0.sourceLocator == pageLocator }) {
                            readingProgress?.chapterID = chapter.id
                            readingProgress?.sentenceID = chapter.paragraphs.first?.sentences.first?.id
                        }
                        readingProgress?.updatedAt = .now
                        book.lastOpenedAt = .now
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
            readingProgress?.txtParagraphIndex = newValue
            if let location = textLocation(at: newValue) {
                readingProgress?.chapterID = location.chapter.id
                let activeSentence = location.paragraph.sentences.first(where: { $0.id == playbackController.activeSentenceID })
                readingProgress?.sentenceID = activeSentence?.id ?? location.paragraph.sentences.first?.id
                readingProgress?.sourceLocator = activeSentence?.sourceLocator ?? location.paragraph.sourceLocator
            }
            readingProgress?.updatedAt = .now
            book.lastOpenedAt = .now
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
                let url = bookFileURL
                let bookID = book.id
                let title = book.title
                document = try await Task.detached(priority: .userInitiated) {
                    try PlainTextDocumentService().document(at: url, bookID: bookID, title: title)
                }.value
                currentParagraphID = min(readingProgress?.txtParagraphIndex ?? 0, max(textParagraphs.count - 1, 0))
            case .pdf:
                guard FileManager.default.fileExists(atPath: bookFileURL.path) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let url = bookFileURL
                let bookID = book.id
                let title = book.title
                document = try await Task.detached(priority: .userInitiated) {
                    try PDFDocumentService().document(at: url, bookID: bookID, title: title)
                }.value
                if let sourceLocator = readingProgress?.sourceLocator,
                   sourceLocator.hasPrefix("pdf://page/"),
                   let page = Int(sourceLocator.dropFirst("pdf://page/".count).prefix(while: \.isNumber)) {
                    readingProgress?.pdfPageIndex = page
                }
            case .epub:
                let session = try await readiumService.makeEPUBReader(
                    for: bookFileURL,
                    savedLocation: readingProgress?.sourceLocator
                )
                epubNavigator = session.navigator
                let observer = ReadiumLocationObserver(
                    onLocationChange: { locationJSON in
                        readingProgress?.sourceLocator = locationJSON
                        readingProgress?.updatedAt = .now
                        book.lastOpenedAt = .now
                    },
                    onError: { message in
                        errorMessage = message
                    }
                )
                locationObserver = observer
                epubNavigator?.delegate = observer
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
