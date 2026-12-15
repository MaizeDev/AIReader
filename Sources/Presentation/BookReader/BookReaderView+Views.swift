import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// 阅读页子视图：底部播放入口、工具栏、阅读设置、正文区。
extension BookReaderView {
    @ViewBuilder
    var bottomInset: some View {
        if !index.sentences.isEmpty {
            ReadingPlayerBar(
                controller: playbackController,
                book: book,
                theme: theme,
                index: index,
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
    var readerToolbar: some ToolbarContent {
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
            Button(action: toggleBookmark) {
                Label(
                    currentBookmark == nil ? "添加书签" : "移除书签",
                    systemImage: currentBookmark == nil ? "bookmark" : "bookmark.fill"
                )
            }
            .disabled(!canAddBookmark)
        }

        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("书签列表", systemImage: "bookmark.square") { isShowingBookmarks = true }
                    .disabled(bookmarks.isEmpty)
                Button("从这里朗读", systemImage: "play.circle", action: startPlaybackFromVisiblePosition)
                    .disabled(index.isEmpty)
                readingSettingsMenu
            } label: {
                Label("更多阅读选项", systemImage: "ellipsis.circle")
            }
        }
    }

    var readingSettingsMenu: some View {
        Menu {
            if book.format != .pdf {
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
            }
            if book.format != .epub {
                Picker("左右留白", selection: marginBinding) {
                    ForEach(ReaderMargin.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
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
    var readerContent: some View {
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

    var textReader: some View {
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

    var textDocumentReader: some View {
        GeometryReader { proxy in
            let layout = ReaderPagination.Layout(
                size: proxy.size, fontSize: baseFontSize * fontScale, spacing: readerLineSpacing,
                bold: boldText, serif: serifText, indent: indentText
            )
            Group {
                if let pagination, !pagination.pages.isEmpty {
                    textPages(pagination)
                } else {
                    ProgressView("正在分页…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .task(id: layout) {
                guard layout != pagination?.layout, layout.size.width > 0, layout.size.height > 0 else { return }
                if pagination != nil { try? await Task.sleep(for: .milliseconds(160)) }
                guard !Task.isCancelled,
                      let result = try? await ReaderPagination.paginate(index, layout: layout),
                      !Task.isCancelled, !result.pages.isEmpty else { return }
                pagination = result
            }
        }
        .padding(.horizontal, readerMargin.horizontal)
    }

    func textPages(_ pagination: ReaderPagination) -> some View {
        let position = Binding<Int?>(get: { currentPage }, set: { value in
            guard let value, value != currentPage, pagination.pages.indices.contains(value) else { return }
            moveToText(pagination.pages[value].start)
        })
        let pages = ForEach(pagination.pages.indices, id: \.self) { number in
            ReaderTextPage(text: pageText(pagination.pages[number], layout: pagination.layout))
                .frame(width: pagination.layout.size.width, height: pagination.layout.size.height)
                .id(number)
        }
        return ScrollView(verticalScroll ? .vertical : .horizontal) {
            if verticalScroll {
                LazyVStack(spacing: 0) { pages }.scrollTargetLayout()
            } else {
                LazyHStack(spacing: 0) { pages }.scrollTargetLayout()
            }
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: position, anchor: .center)
        .id(verticalScroll)
    }
}
