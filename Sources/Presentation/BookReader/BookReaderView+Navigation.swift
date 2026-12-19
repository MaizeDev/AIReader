import ReadiumShared
import ReadiumNavigator
import SwiftUI

enum ReaderPosition {
    case text(TextAnchor), pdf(Int), epub(Locator)
}

extension BookReaderView {
    var position: ReaderPosition? {
        switch book.format {
        case .txt: .text(textAnchor)
        case .pdf: .pdf(activePDFPageIndex)
        case .epub: visibleEPUBLocation.map(ReaderPosition.epub)
        }
    }

    func seek(to page: Int) {
        guard page != currentPage, (0..<pageCount).contains(page) else { return }
        switch book.format {
        case .txt:
            if let pagination { jump(to: .text(pagination.pages[page].start)) }
        case .pdf: jump(to: .pdf(page))
        case .epub: jump(to: .epub(epubPositions.locations[page]))
        }
    }

    func rememberPosition() {
        returnPosition = position
        canGoForward = false
    }

    func restorePosition() {
        guard let returnPosition else { return }
        let previous = position
        navigate(to: returnPosition)
        self.returnPosition = previous
        canGoForward.toggle()
    }

    func jump(to target: ReaderPosition) {
        rememberPosition()
        navigate(to: target)
    }

    func navigate(to target: ReaderPosition) {
        switch target {
        case .text(let anchor):
            moveToText(anchor)
            flushProgressSave()
        case .pdf(let page):
            followsPlayback = false
            moveToPDFPage(page)
            flushProgressSave()
        case .epub(let locator):
            followsPlayback = false
            jumpEPUB(to: locator, explicit: true)
        }
    }

    func pageNumber(for target: ReaderPosition) -> Int? {
        switch target {
        case .text(let anchor): pagination?.page(at: anchor)
        case .pdf(let page): page
        case .epub(let locator): epubPositions.index(of: locator)
        }
    }

    var guideHeight: CGFloat { baseFontSize * fontScale * 1.25 + readerLineSpacing * 0.6 }

    func handleTap(_ fraction: CGFloat) {
        guard !isLoading, errorMessage == nil else { return }
        // 菜单 / 面板开着时，点正文先关掉它们（与原生 Books 一致）。
        if isShowingMoreMenu {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) { isShowingMoreMenu = false }
            return
        }
        if isShowingAppearance {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
                isShowingAppearance = false
                isCustomizingTheme = false
            }
            return
        }
        let side = fraction < 0.22 ? -1 : fraction > 0.78 ? 1 : 0
        if side == 0 || book.format == .pdf || verticalScroll || pageCount == 0 || voiceOver {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { controlsVisible.toggle() }
        } else if let epubNavigator {
            Task {
                let options = NavigatorGoOptions(animated: !reduceMotion)
                if side < 0 { await epubNavigator.goLeft(options: options) }
                else { await epubNavigator.goRight(options: options) }
            }
        } else {
            let page = currentPage + side
            guard let pagination, pagination.pages.indices.contains(page) else { return }
            withAnimation(reduceMotion ? nil : .snappy) { moveToText(pagination.pages[page].start) }
        }
    }

    func pageTitle(_ page: Int) -> String {
        if let pagination, pagination.pages.indices.contains(page) {
            return chapters[pagination.pages[page].chapter].title
        }
        if epubPositions.locations.indices.contains(page) {
            let locator = epubPositions.locations[page]
            return locator.title ?? chapters.first { $0.sourceLocator == locator.href.string }?.title ?? book.displayTitle
        }
        return book.displayTitle
    }

    /// 顶部中间的上下文标题：短提示优先，其次「本章还剩 N 页」，
    /// 再退回章节名或书名（Apple Books 的 “44 pages left in chapter”）。
    var contextTitleText: String {
        if let notice { return notice }
        if progressError != nil { return "阅读进度暂时无法保存" }
        switch book.format {
        case .txt:
            if let pagination, pagination.pages.indices.contains(currentPage) {
                let chapter = pagination.pages[currentPage].chapter
                if let range = pagination.chapterPages[chapter] {
                    // 计法同 Apple Books：含当前页在内的剩余页数。
                    let left = range.upperBound - currentPage
                    return "本章还剩 \(left) 页"
                }
            }
            return pageTitle(currentPage)
        case .pdf:
            let left = max(0, pageCount - currentPage - 1)
            return left > 0 ? "还剩 \(left) 页" : "最后一页"
        case .epub:
            if let title = visibleEPUBLocation?.title, !title.isEmpty { return title }
            return pageTitle(currentPage)
        }
    }

    var pageCount: Int {
        switch book.format {
        case .txt: pagination?.pages.count ?? 0
        case .pdf: book.pageCount ?? 0
        case .epub: epubPositions.locations.count
        }
    }

    var currentPage: Int {
        switch book.format {
        case .txt: pagination?.page(at: textAnchor) ?? 0
        case .pdf: activePDFPageIndex
        case .epub: visibleEPUBLocation.flatMap(epubPositions.index(of:)) ?? 0
        }
    }

    func moveToText(_ anchor: TextAnchor) {
        guard index.paragraphs.indices.contains(anchor.paragraph) else { return }
        followsPlayback = false
        textAnchor = anchor
        let id = startingSentenceID
        queueProgressSave(ProgressCheckpoint(
            chapterID: id.flatMap { index.location(of: $0)?.chapterID }, sentenceID: id,
            sourceLocator: anchor.locator, txtParagraphIndex: anchor.paragraph
        ))
    }

    // 与翻页、朗读共享同一检查点。显式跳转不能等下一帧的 onChange 才排队。
    func moveToPDFPage(_ page: Int) {
        guard page >= 0, page != activePDFPageIndex, pageCount == 0 || page < pageCount else { return }
        activePDFPageIndex = page
        let sentence = index.firstSentenceIDByPDFPage[page]
        queueProgressSave(ProgressCheckpoint(
            chapterID: sentence.flatMap { index.location(of: $0)?.chapterID }, sentenceID: sentence,
            sourceLocator: SourceLocator.pdfPage(page), pdfPageIndex: page
        ))
    }
}
