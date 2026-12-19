import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

extension BookReaderView {
    /// 正文区域：满屏铺开，控件浮在它上面，所以正文本身不带任何边框或卡片。
    var readingSurface: some View {
        GeometryReader { proxy in
            ZStack {
                if let errorMessage {
                    ContentUnavailableView("无法打开这本书", systemImage: "book.closed", description: Text(errorMessage))
                } else if isLoading {
                    ProgressView("正在打开…")
                } else {
                    if book.format == .epub {
                        readerContent
                    } else {
                        readerContent
                            .contentShape(Rectangle())
                            .simultaneousGesture(SpatialTapGesture().onEnded { event in
                                handleTap(event.location.x / max(proxy.size.width, 1))
                            })
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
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
                highlights: highlights,
                onHighlight: addHighlights,
                theme: theme,
                horizontalMargin: readerMargin.horizontal
            )
            // 上下让出控件区：PDF 是可滚动页面，不预留就会被顶部栏压住、被页码带盖住。
            .padding(.top, ReaderChromeMetrics.topReserve)
            .padding(.bottom, ReaderChromeMetrics.bottomReserve)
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
                    .padding(.top, ReaderChromeMetrics.topReserve)
                    .padding(.bottom, ReaderChromeMetrics.bottomReserve)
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
                        .padding(.top, ReaderChromeMetrics.topReserve)
                        .padding(.bottom, ReaderChromeMetrics.bottomReserve)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, readerMargin.horizontal)
            } else {
                ProgressView("正在打开文本…")
            }
        }
    }

    var textDocumentReader: some View {
        GeometryReader { proxy in
            let size = CGSize(
                width: proxy.size.width,
                height: max(proxy.size.height - ReaderChromeMetrics.topReserve - ReaderChromeMetrics.bottomReserve, 1)
            )
            let layout = ReaderPagination.Layout(
                size: size, fontSize: baseFontSize * fontScale, spacing: readerLineSpacing,
                bold: boldText, serif: serifText, indent: indentText
            )
            Group {
                if let pagination, !pagination.pages.isEmpty {
                    textPages(pagination)
                } else {
                    ProgressView("正在分页…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            // 顶部 / 底部功能条直接浮在纸页上，不铺自己的底色；正文按固定让位排版，
            // 控件显隐时不会重新分页。
            .padding(.top, ReaderChromeMetrics.topReserve)
            .padding(.bottom, ReaderChromeMetrics.bottomReserve)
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
            readerPage(number, pagination: pagination)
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

    /// 单页版式：只有正文。书名与页码由阅读页的静态浮层负责，页与页之间不再各画一套页眉页脚。
    @ViewBuilder
    func readerPage(_ number: Int, pagination: ReaderPagination) -> some View {
        let layout = pagination.layout
        ReaderTextPage(text: pageText(pagination.pages[number], layout: layout)) { range, excerpt in
            guard let span = pagination.pages[number].selection(range, in: index) else { return }
            addHighlights([ReaderHighlight(excerpt: excerpt, location: .text(span))])
        }
        .frame(width: layout.size.width, height: layout.size.height)
    }
}
