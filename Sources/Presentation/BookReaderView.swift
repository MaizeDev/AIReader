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
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var readerColorScheme
    @Environment(\.accessibilityVoiceOverEnabled) var voiceOver
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var playbackController: ReadingPlaybackController
    @Environment(\.scenePhase) var scenePhase
    @Bindable var book: Book
    @AppStorage("reader.fontScale") var fontScale = 1.0
    @AppStorage("reader.lineSpacing") var readerLineSpacing = 9.0
    @AppStorage("reader.margin") var readerMarginRaw = ReaderMargin.wide.rawValue
    @AppStorage("reader.theme") var readerThemeRaw = ReaderTheme.paper.rawValue
    @ScaledMetric(relativeTo: .body) var baseFontSize = 24.0
    @AppStorage("reader.bold") var boldText = false
    @AppStorage("reader.serif") var serifText = false
    @AppStorage("reader.indent") var indentText = true
    @AppStorage("reader.scroll") var verticalScroll = false
    @AppStorage("reader.guide") var guideEnabled = false
    @AppStorage("reader.guideDim") var dimming = GuideDimming.low
    @State var controlsVisible = true
    @State var returnPosition: ReaderPosition?
    @State var canGoForward = false
    @State var guideFraction: CGFloat = 0
    @State var notice: String?
    @State var isShowingAppearance = false
    @State var isShowingMoreMenu = false
    @State var isCustomizingTheme = false
    @State var isShowingSearch = false
    @State var isShowingBookmarks = false
    @AppStorage("reader.brightness") var readerBrightness = 1.0
    @State var epubContainer: ReaderEPUBNavigatorContainer?
    @Query var allBookmarks: [ReadingBookmark]

    @State var progressWriter = ReadingProgressWriter()
    @State var isShowingContents = false
    @State var isShowingPDFPages = false
    @State var isShowingPlaybackDetail = false
    @State var bookmarkError: String?
    @State var index = DocumentIndex.empty
    @State var textPreview: String?
    @State var speechAvailabilityMessage: String?
    @State var isPreparingSpeechContent = false
    @State var parsingSession = ParsingSession()
    @State var epubSentenceAnchors: [EPUBSentenceAnchor] = []
    /// EPUB 自带目录；为空时退回切句模型里的章节列表。
    @State var epubContents: [PublicationContentsItem] = []
    @State var textAnchor = TextAnchor(0)
    @State var pagination: ReaderPagination?
    @State var epubPositions = EPUBPositions()
    @State var visibleEPUBLocation: Locator?
    @State var activePDFPageIndex = 0
    @State var showsUnreadablePDFPage = false
    @State var pdfHighlight: PDFHighlight?
    @State var epubNavigator: EPUBNavigatorViewController?
    @State var locationObserver: ReadiumLocationObserver?
    @State var pendingEPUBTarget: EPUBNavigationTarget?
    @State var followsPlayback = false
    @State var errorMessage: String?
    @State var isLoading = true
    @State var progressSaveTask: Task<Void, Never>?
    let readiumService = ReadiumPublicationService()

    var theme: ReaderTheme {
        ReaderTheme.legacy(readerThemeRaw) ?? .paper
    }

    /// 左右留白偏好：TXT 直接参与排版，PDF 作为页面两侧留白。
    var readerMargin: ReaderMargin {
        ReaderMargin.resolved(readerMarginRaw)
    }

    var readingProgress: ReadingProgress? {
        progressWriter.progress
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

    /// 搜索结果携带原句内的实际命中范围，不再从句首重新查找。
    func jumpToSentence(_ hit: ReaderSearchHit) {
        switch book.format {
        case .txt:
            guard let anchor = hit.textAnchor(in: index) else { return }
            rememberPosition()
            moveToText(anchor)
        case .pdf:
            guard let sentence = hit.sentence(in: index),
                  let page = SourceLocator.pdfPageNumber(from: sentence.sourceLocator) else { return }
            seek(to: page)
        case .epub:
            guard let locator = hit.epubLocator(in: index) else { return }
            rememberPosition()
            followsPlayback = false
            jumpEPUB(to: locator)
        }
    }

    var body: some View {
        ZStack {
            theme.pageBackdrop.ignoresSafeArea()
            // 整屏是一张圆角纸页（原生 Books 的纸页观感）：正文与控件都在这张纸页上。
            RoundedRectangle(cornerRadius: ReaderChromeMetrics.pageCornerRadius, style: .continuous)
                .fill(theme.background)
                .ignoresSafeArea()
                .shadow(color: .black.opacity(0.10), radius: 10, y: 2)
            ZStack {
                readingSurface
                if readerBrightness < 0.999 {
                    Color.black
                        .opacity((1 - readerBrightness) * 0.75)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                guideOverlay
                if showsChrome && !isShowingAppearance && !isShowingMoreMenu {
                    readerChrome
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityHidden(isShowingAppearance || isShowingMoreMenu)
            .allowsHitTesting(!isShowingAppearance && !isShowingMoreMenu)
            appearanceOverlay
                .accessibilityAddTraits(.isModal)
                .zIndex(3)
            moreMenuOverlay
                .accessibilityAddTraits(.isModal)
                .zIndex(4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Apple Books 阅读时状态栏与 Home 指示条保持可见。
        .toolbarVisibility(.hidden, for: .tabBar, .navigationBar)
        .navigationBarBackButtonHidden()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsChrome)
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: isShowingAppearance)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isShowingMoreMenu)
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { notice = nil }
        }
        .sheet(isPresented: $isShowingBookmarks) {
            ReadingBookmarksSheet(bookmarks: bookmarks, onSelect: jump(to:))
        }
        .sheet(isPresented: $isShowingPDFPages) {
            PDFPagesSheet(
                url: bookFileURL,
                pageCount: max(book.pageCount ?? 0, activePDFPageIndex + 1),
                currentPage: activePDFPageIndex,
                onSelect: { page in
                    seek(to: page)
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
        .sheet(isPresented: $isShowingSearch) {
            ReaderSearchSheet(index: index, bookTitle: book.displayTitle,
                              isPreparing: isPreparingSpeechContent, unavailableReason: speechAvailabilityMessage,
                              select: jumpToSentence)
        }
        .alert("本页没有可朗读的文字", isPresented: $showsUnreadablePDFPage) {
            if let next = index.nextReadablePDFPage(after: activePDFPageIndex),
               let sentence = index.firstSentenceIDByPDFPage[next] {
                Button("从第 \(next + 1) 页朗读") {
                    followsPlayback = true
                    playbackController.startPlayback(book: book, index: index, theme: theme, startingAt: sentence)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            if index.nextReadablePDFPage(after: activePDFPageIndex) == nil {
                Text("后面也没有可朗读的文字。请返回有文字的页面。")
            }
        }
        .fullScreenCover(isPresented: $isShowingPlaybackDetail) {
            PlaybackDetailView(
                controller: playbackController,
                book: book,
                index: index,
                theme: theme,
                startingSentenceID: startingSentenceID
            )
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
            guard !isShowingPlaybackDetail else { return }
            parsingSession.cancel()
            epubNavigator?.delegate = nil
            locationObserver = nil
            playbackController.setReaderVisible(false)
            playbackController.onSentenceChange = nil
        }
        .onChange(of: scenePhase) { _, phase in
            // .inactive 也要保存：来电、下拉控制中心或系统直接挂起时可能不会先经过 .background。
            if phase == .background || phase == .inactive {
                flushProgressSave()
            }
        }
        .task(id: book.id.uuidString) {
            guard isLoading else { return }
            applyDebugThemeIfRequested()
            applyDebugMarginIfRequested()
            progressWriter.prepare(bookID: book.id, in: modelContext)
            await loadBook()
            // 声音目录不参与首屏布局：等正文出来再去后台扫描，避免首帧被枚举语音资源卡住。
            await playbackController.reloadVoices()
            openDebugPlaybackIfRequested()
            openDebugContentsIfRequested()
            openDebugAppearanceIfRequested()
            openDebugMoreMenuIfRequested()
            openDebugSearchIfRequested()
        }
    }
}
