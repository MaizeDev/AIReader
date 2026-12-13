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
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var playbackController: ReadingPlaybackController
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var book: Book
    @AppStorage("reader.fontScale") private var fontScale = 1.0
    @AppStorage("reader.lineSpacing") private var readerLineSpacing = 9.0
    @AppStorage("reader.margin") private var readerMarginRaw = ReaderMargin.default.rawValue
    @AppStorage("reader.theme") private var readerThemeRaw = ReaderTheme.paper.rawValue
    @ScaledMetric(relativeTo: .body) private var baseFontSize = 20.0
    @Query private var allReadingProgress: [ReadingProgress]
    @Query private var allBookmarks: [ReadingBookmark]

    @State private var activeProgress: ReadingProgress?
    @State private var isShowingBookmarks = false
    @State private var isShowingContents = false
    @State private var isShowingPDFPages = false
    @State private var isShowingPlaybackDetail = false
    /// 迷你播放条与播放详情页共用的 zoom 过渡来源。
    @Namespace private var playerTransition
    @State private var bookmarkError: String?
    @State private var index = DocumentIndex.empty
    @State private var textPreview: String?
    @State private var speechAvailabilityMessage: String?
    @State private var isPreparingSpeechContent = false
    @State private var speechPreparationTask: Task<Void, Never>?
    @State private var epubSentenceAnchors: [EPUBSentenceAnchor] = []
    /// EPUB 自带目录；为空时退回切句模型里的章节列表。
    @State private var epubContents: [PublicationContentsItem] = []
    @State private var currentParagraphID: Int?
    @State private var activePDFPageIndex = 0
    @State private var pdfHighlight: PDFHighlight?
    @State private var epubNavigator: EPUBNavigatorViewController?
    @State private var locationObserver: ReadiumLocationObserver?
    @State private var pendingEPUBTarget: EPUBNavigationTarget?
    @State private var followsPlayback = true
    @State private var progressError: String?
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var pendingProgressCheckpoint: ProgressCheckpoint?
    @State private var progressSaveTask: Task<Void, Never>?
    private let readiumService = ReadiumPublicationService()

    /// zoom 过渡的配对标识，播放条与播放详情页共用。
    private static let playerTransitionID = "readingPlayerBar"

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: readerThemeRaw) ?? .paper
    }

    /// 左右留白偏好：TXT 直接参与排版，PDF 作为页面两侧留白。
    private var readerMargin: ReaderMargin {
        ReaderMargin.resolved(readerMarginRaw)
    }

    private var readingProgress: ReadingProgress? {
        activeProgress ?? allReadingProgress.first { $0.bookID == book.id }
    }

    private var bookmarks: [ReadingBookmark] {
        allBookmarks.filter { $0.bookID == book.id }.sorted { $0.createdAt > $1.createdAt }
    }

    private var canAddBookmark: Bool {
        guard let readingProgress else { return false }
        switch book.format {
        case .txt:
            return !index.paragraphs.isEmpty
        case .pdf:
            return true
        case .epub:
            return readingProgress.sourceLocator != nil
        }
    }

    private var currentBookmark: ReadingBookmark? {
        switch book.format {
        case .txt:
            guard let paragraphIndex = currentParagraphID ?? readingProgress?.txtParagraphIndex else { return nil }
            return bookmarks.first { $0.positionIndex == paragraphIndex }
        case .pdf:
            return bookmarks.first { $0.positionIndex == activePDFPageIndex }
        case .epub:
            guard let locator = readingProgress?.sourceLocator else { return nil }
            return bookmarks.first { $0.sourceLocator == locator }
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
            PlaybackDetailView(
                controller: playbackController,
                book: book,
                index: index,
                sentences: index.sentences,
                startingSentenceID: startingSentenceID
            )
            .navigationTransition(.zoom(sourceID: Self.playerTransitionID, in: playerTransition))
        }
        .alert("书签保存失败", isPresented: bookmarkErrorPresented) {
            Button("好", role: .cancel) { bookmarkError = nil }
        } message: {
            Text(bookmarkError ?? "请稍后重试。")
        }
        .onAppear {
            playbackController.setReaderVisible(true)
            updatePlaybackSentenceCallback()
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
            playbackController.setPlaybackContext(book: book, index: index, theme: theme)
            updatePlaybackSentenceCallback()
            if playbackController.ownsPlaybackContext(for: book.id),
               let sentenceID = playbackController.activeSentenceID,
               let sentence = index.sentences.first(where: { $0.id == sentenceID }) {
                handleSentenceChange(sentence)
            }
            // 声音目录不参与首屏布局：等正文出来再去后台扫描，避免首帧被枚举语音资源卡住。
            await playbackController.reloadVoices()
            openDebugPlaybackIfRequested()
            openDebugContentsIfRequested()
        }
    }

    // MARK: - 子视图

    @ViewBuilder
    private var bottomInset: some View {
        if !index.sentences.isEmpty {
            ReadingPlayerBar(
                controller: playbackController,
                book: book,
                theme: theme,
                sentences: index.sentences,
                startingSentenceID: startingSentenceID,
                chapterTitle: currentChapterTitle,
                onOpenDetail: { isShowingPlaybackDetail = true }
            )
            .padding(.horizontal, Spacing.playerHorizontal)
            .padding(.top, Spacing.xxs)
            .padding(.bottom, Spacing.playerBottom)
            // 点播放条展开详情页时的 zoom 起点。
            .matchedTransitionSource(id: Self.playerTransitionID, in: playerTransition)
        } else if isPreparingSpeechContent {
            HStack(spacing: Spacing.xs) {
                ProgressView()
                Text(book.format == .txt ? "正在准备全文与朗读…" : "正在准备朗读内容…")
                    .font(Typography.playerLabel)
                    .foregroundStyle(theme.secondaryForeground)
            }
            .padding(.vertical, Spacing.sm)
        } else if let speechAvailabilityMessage {
            HStack(spacing: Spacing.sm) {
                Label(speechAvailabilityMessage, systemImage: "speaker.slash")
                    .font(Typography.playerLabel)
                    .foregroundStyle(theme.secondaryForeground)
                Button("重试") {
                    prepareSpeechDocument()
                }
                .font(Typography.playerLabel)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityHint("重新解析这本书，成功后即可朗读")
            }
            .padding(.vertical, Spacing.sm)
        } else if progressError != nil {
            Label("阅读进度暂时无法保存", systemImage: "exclamationmark.triangle")
                .font(Typography.playerLabel)
                .foregroundStyle(theme.secondaryForeground)
                .padding(.vertical, Spacing.sm)
        }
    }

    @ToolbarContentBuilder
    private var readerToolbar: some ToolbarContent {
        if book.format == .pdf {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isShowingPDFPages = true
                } label: {
                    Label("跳到页码", systemImage: "list.number")
                }
            }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isShowingContents = true
                } label: {
                    Label("目录", systemImage: "list.bullet")
                }
                .disabled(displayContents.isEmpty)
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isShowingBookmarks = true
            } label: {
                Label("书签列表", systemImage: "bookmark.square")
            }
            .disabled(bookmarks.isEmpty)
        }

        ToolbarSpacer(.fixed, placement: .topBarTrailing)

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: toggleBookmark) {
                Label(
                    currentBookmark == nil ? "添加书签" : "移除书签",
                    systemImage: currentBookmark == nil ? "bookmark" : "bookmark.fill"
                )
            }
            .disabled(!canAddBookmark)
        }

        if !index.sentences.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    startPlaybackFromVisiblePosition()
                } label: {
                    Label("开始朗读", systemImage: "play.circle")
                }
            }
        }

        if book.format != .pdf {
            ToolbarItem(placement: .topBarTrailing) {
                readingSettingsMenu
            }
        }
    }

    private var readingSettingsMenu: some View {
        Menu {
            Section("文字大小") {
                Slider(value: fontSizeBinding, in: 0.8...1.6, step: 0.1)
                    .accessibilityLabel("文字大小")
                Text("\(Int(baseFontSize * fontScale)) 点")
                    .font(.caption)
            }
            Section("行距") {
                Slider(value: lineSpacingBinding, in: 4...20, step: 1)
                    .accessibilityLabel("行距")
            }
            Section {
                Picker("左右留白", selection: marginBinding) {
                    ForEach(ReaderMargin.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
            } header: {
                Text("左右留白")
            } footer: {
                // EPUB 的实际版式由发布者样式决定，这里只对 TXT 与 PDF 生效。
                Text("作用于 TXT 与 PDF；EPUB 的排版由书籍自身样式控制。")
            }
            Section("阅读底色") {
                Picker("阅读底色", selection: themeBinding) {
                    ForEach(ReaderTheme.allCases) { themeOption in
                        Text(themeOption.title).tag(themeOption)
                    }
                }
            }
        } label: {
            Label("阅读设置", systemImage: "textformat.size")
        }
    }

    @ViewBuilder
    private var readerContent: some View {
        switch book.format {
        case .txt:
            textReader
        case .pdf:
            PDFReaderView(
                url: bookFileURL,
                pageIndex: $activePDFPageIndex,
                highlight: pdfHighlight,
                theme: theme,
                horizontalMargin: readerMargin.horizontal
            )
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onChange(of: activePDFPageIndex) { _, newValue in
                let sentenceID = index.firstSentenceIDByPDFPage[newValue]
                queueProgressSave(ProgressCheckpoint(
                    chapterID: sentenceID.flatMap { index.location(of: $0)?.chapterID },
                    sentenceID: sentenceID,
                    sourceLocator: SourceLocator.pdfPage(newValue),
                    pdfPageIndex: newValue
                ))
            }
        case .epub:
            if let epubNavigator {
                EPUBNavigatorHost(navigator: epubNavigator)
                    .scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                ContentUnavailableView("EPUB 阅读器不可用", systemImage: "book.closed")
            }
        }
    }

    private var textReader: some View {
        Group {
            if !index.paragraphs.isEmpty {
                textDocumentReader
            } else if let textPreview {
                ScrollView {
                    Text(textPreview)
                        .font(Typography.readerPreview(size: baseFontSize * fontScale))
                        .foregroundStyle(theme.foreground)
                        .lineSpacing(readerLineSpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.horizontal, readerMargin.horizontal)
                        .padding(.top, Spacing.readerTop)
                        .padding(.bottom, textBottomPadding)
                }
                .background(theme.background)
                .scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                ProgressView("正在打开文本…")
            }
        }
    }

    private var textDocumentReader: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(index.paragraphs.indices, id: \.self) { paragraphIndex in
                    let paragraph = index.paragraphs[paragraphIndex]
                    Text(attributedText(for: paragraph))
                        .font(Typography.readerBody(size: baseFontSize * fontScale))
                        .foregroundStyle(theme.foreground)
                        .lineSpacing(readerLineSpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        // 从正文直接开读：长按段落可选中「从这里朗读」。
                        .contextMenu {
                            if let firstSentenceID = paragraph.sentences.first?.id {
                                Button("从这里朗读", systemImage: "play.circle") {
                                    playbackController.setPlaybackContext(book: book, index: index, theme: theme, replacingCurrent: true)
                                    playbackController.play(
                                        sentences: index.sentences,
                                        jumpingTo: firstSentenceID
                                    )
                                }
                            }
                        }
                        .id(paragraphIndex)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, readerMargin.horizontal)
            .padding(.top, Spacing.readerTop)
            .padding(.bottom, textBottomPadding)
        }
        .background(theme.background)
        .scrollPosition(id: $currentParagraphID, anchor: .top)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onChange(of: currentParagraphID) { _, newValue in
            guard let newValue, index.paragraphs.indices.contains(newValue) else { return }
            let sentence = index.progressSentence(
                inParagraph: newValue,
                activeSentenceID: playbackController.activeSentenceID
            )
            let location = index.locationsBySentenceID[sentence?.id ?? UUID()]
            queueProgressSave(ProgressCheckpoint(
                chapterID: location?.chapterID,
                sentenceID: sentence?.id,
                sourceLocator: sentence?.sourceLocator ?? index.paragraphs[newValue].sourceLocator,
                txtParagraphIndex: newValue
            ))
        }
        .onChange(of: playbackController.activeSentenceID) { _, sentenceID in
            guard let sentenceID,
                  let location = index.location(of: sentenceID),
                  location.paragraphIndex != currentParagraphID else { return }
            currentParagraphID = location.paragraphIndex
        }
    }

    // MARK: - 绑定

    private var fontSizeBinding: Binding<Double> {
        Binding(
            get: { fontScale },
            set: {
                fontScale = $0
                updateEPUBPreferences()
            }
        )
    }

    private var lineSpacingBinding: Binding<Double> {
        Binding(
            get: { readerLineSpacing },
            set: {
                readerLineSpacing = $0
                updateEPUBPreferences()
            }
        )
    }

    private var themeBinding: Binding<ReaderTheme> {
        Binding(
            get: { theme },
            set: {
                readerThemeRaw = $0.rawValue
                updateEPUBPreferences()
            }
        )
    }

    private var marginBinding: Binding<String> {
        Binding(
            get: { readerMargin.rawValue },
            set: {
                readerMarginRaw = $0
                updateEPUBPreferences()
            }
        )
    }

    private func updateEPUBPreferences() {
        epubNavigator?.submitPreferences(
            EPUBPreferences(
                fontSize: fontScale,
                lineHeight: ReaderTypographyRules.epubLineHeight(forPointSpacing: readerLineSpacing),
                theme: theme.readiumTheme
            )
        )
    }

    private var bookmarkErrorPresented: Binding<Bool> {
        Binding(
            get: { bookmarkError != nil },
            set: { if !$0 { bookmarkError = nil } }
        )
    }

    /// 正文底部内边距。`safeAreaInset` 已经为播放条让出空间，这里只补一点视觉缓冲。
    private var textBottomPadding: CGFloat {
        Spacing.readerBottom + Spacing.sm
    }

    private var chapters: [Chapter] {
        index.document?.chapters ?? []
    }

    /// 当前朗读句所在章节标题，迷你播放条用它替代作者行。
    private var currentChapterTitle: String? {
        guard let sentenceID = playbackController.activeSentenceID ?? startingSentenceID else { return nil }
        return index.chapterTitle(for: sentenceID)
    }

    /// 仅用于调试验证：`-AIReaderOpenPlayback` 在打开阅读页后直接弹出播放详情页。
    private func openDebugPlaybackIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenPlayback") else { return }
        isShowingPlaybackDetail = true
        #endif
    }

    /// 仅用于调试验证：`-AIReaderOpenContents` 打开当前格式的导航面板
    /// （TXT/EPUB 是目录，PDF 是页码与缩略图），方便没有 UI 自动化时截图。
    private func openDebugContentsIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenContents") else { return }
        if book.format == .pdf {
            isShowingPDFPages = true
        } else if !displayContents.isEmpty {
            isShowingContents = true
        }
        #endif
    }

    private var bookFileURL: URL {
        (try? BookStorage.fileURL(named: book.storedFileName))
            ?? URL(fileURLWithPath: book.storedFileName)
    }

    /// 朗读起点：优先使用界面上正在看的位置，而不是 4 秒节流后才落盘的旧进度。
    private var startingSentenceID: UUID? {
        switch book.format {
        case .txt:
            let paragraphIndex = currentParagraphID ?? readingProgress?.txtParagraphIndex ?? 0
            return index.progressSentence(inParagraph: paragraphIndex, activeSentenceID: nil)?.id
                ?? index.sentences.first?.id
        case .pdf:
            return index.firstSentenceIDByPDFPage[activePDFPageIndex] ?? index.sentences.first?.id
        case .epub:
            if let savedID = readingProgress?.sentenceID,
               index.locationsBySentenceID[savedID] != nil {
                return savedID
            }
            if let locatorJSON = readingProgress?.sourceLocator,
               let locator = try? Locator(jsonString: locatorJSON),
               let sentenceID = EPUBSentenceAnchor.sentenceID(for: locator, in: epubSentenceAnchors) {
                return sentenceID
            }
            return index.sentences.first?.id
        }
    }

    // MARK: - 进度

    /// 仅用于调试验证：`-AIReaderTheme night` 强制切换阅读底色，方便截图检查四种外观。
    private func applyDebugThemeIfRequested() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-AIReaderTheme"),
              arguments.index(after: flagIndex) < arguments.endIndex else { return }
        let rawValue = arguments[arguments.index(after: flagIndex)]
        guard let theme = ReaderTheme(rawValue: rawValue) else { return }
        readerThemeRaw = theme.rawValue
        #endif
    }

    /// 仅用于调试验证：`-AIReaderMargin wide` 强制切换左右留白，方便截图对比三种边距。
    private func applyDebugMarginIfRequested() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-AIReaderMargin"),
              arguments.index(after: flagIndex) < arguments.endIndex else { return }
        readerMarginRaw = ReaderMargin.resolved(arguments[arguments.index(after: flagIndex)]).rawValue
        #endif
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
        // 必须显式保存：SwiftData 的自动保存有延迟，4 秒节流内退出会丢掉最后的位置。
        do {
            try modelContext.save()
        } catch {
            // 保存失败不打断阅读，下一次滚动会再次尝试。
            progressError = error.localizedDescription
        }
    }

    // MARK: - 朗读联动

    private func updatePlaybackSentenceCallback() {
        if playbackController.ownsPlaybackContext(for: book.id) {
            playbackController.onSentenceChange = handleSentenceChange
        } else {
            playbackController.onSentenceChange = nil
        }
    }

    private func handleSentenceChange(_ sentence: Sentence) {
        let location = index.location(of: sentence.id)
        queueProgressSave(ProgressCheckpoint(
            chapterID: location?.chapterID,
            sentenceID: sentence.id,
            sourceLocator: sentence.sourceLocator,
            txtParagraphIndex: book.format == .txt ? location?.paragraphIndex : nil,
            pdfPageIndex: book.format == .pdf ? SourceLocator.pdfPageNumber(from: sentence.sourceLocator) : nil
        ))

        switch book.format {
        case .txt:
            if let paragraphIndex = location?.paragraphIndex, paragraphIndex != currentParagraphID {
                currentParagraphID = paragraphIndex
            }
        case .pdf:
            guard let page = SourceLocator.pdfPageNumber(from: sentence.sourceLocator) else { return }
            pdfHighlight = PDFHighlight(pageIndex: page, text: sentence.originalText)
            if page != activePDFPageIndex {
                activePDFPageIndex = page
            }
        case .epub:
            guard let baseLocator = try? Locator(jsonString: sentence.sourceLocator) else { return }
            let locator = Self.locator(withTextQuote: sentence.originalText, from: baseLocator)
            applyEPUBHighlight(locator: locator)
            if followsPlayback {
                followEPUB(locator)
            }
        }
    }

    /// 把句子文本作为 quote 写进 locator，Readium 才能画出精确的高亮范围。
    private static func locator(withTextQuote text: String, from base: Locator) -> Locator {
        guard !text.isEmpty else { return base }
        return base.copy(text: { quote in
            quote.highlight = text
        })
    }

    private func applyEPUBHighlight(locator: Locator?) {
        guard let epubNavigator else { return }
        guard let locator else {
            epubNavigator.apply(decorations: [], in: "tts")
            return
        }
        let decoration = Decoration(
            id: "current-sentence",
            locator: locator,
            style: .highlight(tint: theme.highlightUIColor)
        )
        epubNavigator.apply(decorations: [decoration], in: "tts")
    }

    /// 从当前可见位置开始朗读。
    ///
    /// 已经在朗读/暂停时先继续当前句，不从头重来；否则按 `startingSentenceID` 起读，
    /// 它已经优先取用界面上正在看的位置，而不是 4 秒节流后才落盘的旧进度。
    private func startPlaybackFromVisiblePosition() {
        playbackController.setPlaybackContext(book: book, index: index, theme: theme, replacingCurrent: true)
        let target = startingSentenceID
        if let activeID = playbackController.activeSentenceID {
            playbackController.play(sentences: index.sentences, jumpingTo: activeID)
            return
        }
        playbackController.play(
            sentences: index.sentences,
            startingAt: target ?? index.sentences.first?.id
        )
    }

    /// 朗读跟随：只在目标句子不在可见区域时跳转，避免每句都拉动用户正在看的位置。
    private func followEPUB(_ locator: Locator) {
        guard let epubNavigator else { return }
        if let viewport = epubNavigator.viewport,
           let progression = locator.locations.progression,
           viewport.progression.contains(progression) {
            return
        }
        jumpEPUB(to: locator)
    }

    private func jumpEPUB(to locator: Locator, text: String? = nil) {
        guard let epubNavigator else { return }
        let target = text.map { Self.locator(withTextQuote: $0, from: locator) } ?? locator
        pendingEPUBTarget = EPUBNavigationTarget(locator: target)
        Task { @MainActor in
            _ = await epubNavigator.go(to: target, options: .init(animated: false))
        }
    }

    // MARK: - 加载

    @MainActor
    private func loadBook() async {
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
                    fontSize: fontScale,
                    lineHeight: ReaderTypographyRules.epubLineHeight(forPointSpacing: readerLineSpacing),
                    theme: theme.readiumTheme
                )
                epubNavigator = session.navigator
                epubContents = session.contents
                let observer = ReadiumLocationObserver(
                    onLocationChange: { locator in
                        if let target = pendingEPUBTarget, target.matches(locator) {
                            pendingEPUBTarget = nil
                        } else if playbackController.isPlaying {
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

    private func apply(_ prepared: PreparedDocument) {
        index = prepared.index
        epubSentenceAnchors = prepared.epubAnchors
        isLoading = false
        textPreview = nil
        if book.format == .txt {
            currentParagraphID = min(
                readingProgress?.txtParagraphIndex ?? 0,
                max(index.paragraphs.count - 1, 0)
            )
        }
    }

    private func prepareSpeechDocument(cacheIsKnownMiss: Bool = false) {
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
                index = prepared.index
                epubSentenceAnchors = prepared.epubAnchors
                textPreview = nil
                if format == .txt {
                    currentParagraphID = min(
                        readingProgress?.txtParagraphIndex ?? 0,
                        max(index.paragraphs.count - 1, 0)
                    )
                }
                speechPreparationTask = nil
                isPreparingSpeechContent = false
                speechAvailabilityMessage = nil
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

    // MARK: - 书签

    private func toggleBookmark() {
        flushProgressSave()
        if let existing = currentBookmark {
            modelContext.delete(existing)
            saveBookmarks()
            return
        }
        guard let progress = readingProgress else { return }

        let position: Int?
        let locator: String?
        var label: String
        switch book.format {
        case .txt:
            let paragraphIndex = currentParagraphID ?? progress.txtParagraphIndex
            position = paragraphIndex
            locator = index.paragraphs.indices.contains(paragraphIndex)
                ? index.paragraphs[paragraphIndex].sourceLocator
                : nil
            let excerpt = index.paragraphs.indices.contains(paragraphIndex)
                ? index.paragraphs[paragraphIndex].originalText
                : ""
            label = String(excerpt.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty { label = "段落 \(paragraphIndex + 1)" }
        case .pdf:
            position = activePDFPageIndex
            locator = SourceLocator.pdfPage(activePDFPageIndex)
            label = "第 \(activePDFPageIndex + 1) 页"
        case .epub:
            position = nil
            locator = progress.sourceLocator
            label = "阅读位置"
        }

        modelContext.insert(ReadingBookmark(
            bookID: book.id,
            title: label,
            sourceLocator: locator,
            positionIndex: position
        ))
        saveBookmarks()
    }

    private func saveBookmarks() {
        do {
            try modelContext.save()
        } catch {
            bookmarkError = error.localizedDescription
        }
    }

    private func jump(to bookmark: ReadingBookmark) {
        switch book.format {
        case .txt:
            guard let position = bookmark.positionIndex else { return }
            currentParagraphID = min(max(position, 0), max(index.paragraphs.count - 1, 0))
        case .pdf:
            guard let position = bookmark.positionIndex else { return }
            activePDFPageIndex = position
        case .epub:
            guard let json = bookmark.sourceLocator,
                  let locator = try? Locator(jsonString: json) else { return }
            jumpEPUB(to: locator)
        }
    }

    /// EPUB 目录项跳转；locator 无法还原时不做任何事（条目本身也是禁用的）。
    private func jump(toContentsItem item: PublicationContentsItem) {
        guard let json = item.locatorJSON,
              let locator = try? Locator(jsonString: json) else { return }
        followsPlayback = false
        jumpEPUB(to: locator)
    }

    /// 列表里展示的目录：优先出版物自带目录，没有就退回切句得到的章节。
    private var displayContents: [PublicationContentsItem] {
        if !epubContents.isEmpty { return epubContents }
        guard book.format == .epub else { return [] }
        return chapters.compactMap { chapter in
            guard let locator = chapter.sourceLocator else { return nil }
            return PublicationContentsItem(title: chapter.title, depth: 0, locatorJSON: locator)
        }
    }

    private func jump(to chapter: Chapter) {
        guard let firstParagraphIndex = index.firstParagraphIndex(ofChapter: chapter.id) else { return }
        currentParagraphID = firstParagraphIndex
    }

    // MARK: - 正文高亮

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
        attributedText[attributedRange].backgroundColor = theme.highlightUIColor
        return attributedText
    }
}

// MARK: - 辅助类型

private struct ProgressCheckpoint {
    var chapterID: UUID?
    var sentenceID: UUID?
    var sourceLocator: String?
    var txtParagraphIndex: Int?
    var pdfPageIndex: Int?
}

/// 等待 Readium 回传的跳转目标，用于区分「程序跳转」和「用户手动翻页」。
private struct EPUBNavigationTarget: Sendable {
    let href: AnyURL
    let progression: Double

    init(locator: Locator) {
        href = locator.href
        progression = locator.locations.progression ?? 0
    }

    func matches(_ locator: Locator) -> Bool {
        guard locator.href.isEquivalentTo(href) else { return false }
        return abs((locator.locations.progression ?? 0) - progression) < 0.03
    }
}

extension ReaderTheme {
    var readiumTheme: ReadiumNavigator.Theme {
        switch self {
        case .night: .dark
        case .sepia: .sepia
        case .paper: .light
        }
    }
}
