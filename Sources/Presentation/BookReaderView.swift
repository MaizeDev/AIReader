import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

/// 阅读页。
///
/// 性能约定：解析完成后一次性建立 `DocumentIndex`，正文渲染、进度、朗读跳转都查索引，
/// 不在 `ForEach` 里重复 `flatMap` 整本书。
struct BookReaderView: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var playbackController: ReadingPlaybackController
    @Environment(\.scenePhase) var scenePhase
    @Bindable var book: Book
    @AppStorage("reader.fontScale") var fontScale = 1.0
    @AppStorage("reader.lineSpacing") var readerLineSpacing = 9.0
    @AppStorage("reader.margin") var readerMarginRaw = ReaderMargin.default.rawValue
    @AppStorage("reader.theme") var readerThemeRaw = ReaderTheme.paper.rawValue
    @ScaledMetric(relativeTo: .body) var baseFontSize = 24.0
    @AppStorage("reader.bold") var boldText = false
    @AppStorage("reader.serif") var serifText = false
    @AppStorage("reader.indent") var indentText = true
    @AppStorage("reader.scroll") var verticalScroll = false
    @Query var allReadingProgress: [ReadingProgress]
    @Query var allBookmarks: [ReadingBookmark]

    @State var activeProgress: ReadingProgress?
    @State var isShowingBookmarks = false
    @State var isShowingContents = false
    @State var isShowingPDFPages = false
    @State var isShowingPlaybackDetail = false
    /// 迷你播放条与播放详情页共用的 zoom 过渡来源。
    @Namespace var playerTransition
    @State var bookmarkError: String?
    @State var index = DocumentIndex.empty
    @State var textPreview: String?
    @State var speechAvailabilityMessage: String?
    @State var isPreparingSpeechContent = false
    @State var speechPreparationTask: Task<Void, Never>?
    @State var epubSentenceAnchors: [EPUBSentenceAnchor] = []
    /// EPUB 自带目录；为空时退回切句模型里的章节列表。
    @State var epubContents: [PublicationContentsItem] = []
    @State var textAnchor = TextAnchor(0)
    @State var pagination: ReaderPagination?
    @State var epubPositions = EPUBPositions()
    @State var visibleEPUBLocation: Locator?
    @State var activePDFPageIndex = 0
    @State var pdfHighlight: PDFHighlight?
    @State var epubNavigator: EPUBNavigatorViewController?
    @State var locationObserver: ReadiumLocationObserver?
    @State var pendingEPUBTarget: EPUBNavigationTarget?
    @State var followsPlayback = true
    @State var progressError: String?
    @State var errorMessage: String?
    @State var isLoading = true
    @State var pendingProgressCheckpoint: ProgressCheckpoint?
    @State var progressSaveTask: Task<Void, Never>?
    let readiumService = ReadiumPublicationService()

    /// zoom 过渡的配对标识，播放条与播放详情页共用。
    static let playerTransitionID = "readingPlayerBar"

    var theme: ReaderTheme {
        ReaderTheme(rawValue: readerThemeRaw) ?? .paper
    }

    /// 左右留白偏好：TXT 直接参与排版，PDF 作为页面两侧留白。
    var readerMargin: ReaderMargin {
        ReaderMargin.resolved(readerMarginRaw)
    }

    var readingProgress: ReadingProgress? {
        activeProgress ?? allReadingProgress.first { $0.bookID == book.id }
    }

    var bookmarks: [ReadingBookmark] {
        allBookmarks.filter { $0.bookID == book.id }.sorted { $0.createdAt > $1.createdAt }
    }

    var canAddBookmark: Bool {
        guard readingProgress != nil else { return false }
        switch book.format {
        case .txt:
            return pagination != nil
        case .pdf:
            return true
        case .epub:
            return visibleEPUBLocation != nil
        }
    }

    var currentBookmark: ReadingBookmark? {
        switch book.format {
        case .txt:
            guard let pagination else { return nil }
            return bookmarks.first { bookmark in
                guard let position = bookmark.positionIndex else { return false }
                return pagination.page(at: TextAnchor(paragraph: position, locator: bookmark.sourceLocator)) == currentPage
            }
        case .pdf:
            return bookmarks.first { $0.positionIndex == activePDFPageIndex }
        case .epub:
            guard let visibleEPUBLocation else { return nil }
            return bookmarks.first { bookmark in
                guard let json = bookmark.sourceLocator, let locator = try? Locator(jsonString: json) else { return false }
                return locator.href.isEquivalentTo(visibleEPUBLocation.href) &&
                    abs((locator.locations.progression ?? 0) - (visibleEPUBLocation.locations.progression ?? 0)) < 0.0001
            }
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
        .background(theme.background.ignoresSafeArea())
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationTitle(book.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { readerToolbar }
        .sheet(isPresented: $isShowingBookmarks) {
            ReadingBookmarksSheet(bookmarks: bookmarks, onSelect: jump(to:))
        }
        .sheet(isPresented: $isShowingPDFPages) {
            PDFPagesSheet(
                url: bookFileURL,
                pageCount: max(book.pageCount ?? 0, activePDFPageIndex + 1),
                currentPage: activePDFPageIndex,
                onSelect: { page in
                    activePDFPageIndex = page
                }
            )
        }
        .sheet(isPresented: $isShowingContents) {
            if book.format == .epub {
                PublicationContentsSheet(items: displayContents, onSelect: jump(toContentsItem:))
            } else {
                ReadingContentsSheet(chapters: chapters, onSelect: jump(to:))
            }
        }
        // 播放详情整页覆盖，和 Apple Music 一样从播放条 zoom 展开。
        .fullScreenCover(isPresented: $isShowingPlaybackDetail) {
            let detail = PlaybackDetailView(
                controller: playbackController,
                book: book,
                index: index,
                theme: theme,
                startingSentenceID: startingSentenceID
            )
            if reduceMotion {
                detail
            } else {
                detail.navigationTransition(.zoom(sourceID: Self.playerTransitionID, in: playerTransition))
            }
        }
        .alert("书签保存失败", isPresented: bookmarkErrorPresented) {
            Button("好", role: .cancel) { bookmarkError = nil }
        } message: {
            Text(bookmarkError ?? "请稍后重试。")
        }
        .onAppear {
            playbackController.setReaderVisible(true)
            playbackController.onSentenceChange = handleSentenceChange
        }
        .onDisappear {
            flushProgressSave()
            speechPreparationTask?.cancel()
            playbackController.setReaderVisible(false)
            playbackController.onSentenceChange = nil
        }
        .onChange(of: scenePhase) { _, phase in
            // .inactive 也要保存：来电、下拉控制中心或系统直接挂起时可能不会先经过 .background。
            if phase == .background || phase == .inactive {
                flushProgressSave()
            }
        }
        .onChange(of: playbackController.isPlaying) { _, isPlaying in
            if isPlaying { followsPlayback = true }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomInset
        }
        .task(id: book.id.uuidString) {
            applyDebugThemeIfRequested()
            applyDebugMarginIfRequested()
            prepareProgress()
            await loadBook()
            // 声音目录不参与首屏布局：等正文出来再去后台扫描，避免首帧被枚举语音资源卡住。
            await playbackController.reloadVoices()
            openDebugPlaybackIfRequested()
            openDebugContentsIfRequested()
        }
    }
}
