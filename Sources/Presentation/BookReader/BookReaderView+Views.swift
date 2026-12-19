import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

extension BookReaderView {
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
                pageIndex: Binding(get: { activePDFPageIndex }, set: { page in
                    followsPlayback = false
                    activePDFPageIndex = page
                }),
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
            if let epubContainer {
                EPUBNavigatorHost(container: epubContainer, preferences: epubPreferences)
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
