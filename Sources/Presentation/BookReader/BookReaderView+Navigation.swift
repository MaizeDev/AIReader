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
        rememberPosition()
        moveToPage(page)
    }

    func rememberPosition() {
        returnPosition = position
        canGoForward = false
    }

    func restorePosition() {
        let previous = position
        switch returnPosition {
        case .text(let anchor): moveToText(anchor)
        case .pdf(let page):
            followsPlayback = false
            activePDFPageIndex = page
        case .epub(let locator):
            followsPlayback = false
            jumpEPUB(to: locator)
        case nil: break
        }
        returnPosition = previous
        canGoForward.toggle()
    }

    var guideHeight: CGFloat { min(surfaceHeight, baseFontSize * fontScale * 1.25 + readerLineSpacing * 0.6) }

    func handleTap(_ fraction: CGFloat, y: CGFloat) {
        let side = fraction < 0.22 ? -1 : fraction > 0.78 ? 1 : 0
        if guideEnabled, !controlsVisible, side == 0, !voiceOver {
            let travel = max(1, surfaceHeight - guideHeight)
            let delta = y - (travel * guideFraction + guideHeight / 2)
            if abs(delta) > guideHeight / 2 {
                let step = baseFontSize * fontScale * 1.2 + readerLineSpacing
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    guideFraction = min(1, max(0, guideFraction + (delta > 0 ? step : -step) / travel))
                }
                return
            }
        }
        if side == 0 || book.format == .pdf || verticalScroll || pageCount == 0 || voiceOver {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { controlsVisible.toggle() }
        } else if let epubNavigator {
            Task {
                let options = NavigatorGoOptions(animated: !reduceMotion)
                if side < 0 { await epubNavigator.goLeft(options: options) }
                else { await epubNavigator.goRight(options: options) }
            }
        } else {
            withAnimation(reduceMotion ? nil : .snappy) { moveToPage(currentPage + side) }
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

    var headerTitle: String {
        guard !scrubbing, controlsVisible else { return book.displayTitle }
        if let notice { return notice }
        if progressError != nil { return "阅读进度暂时无法保存" }
        if let pagination, let end = pagination.chapterPages[pagination.pages[currentPage].chapter]?.upperBound {
            return "本章还剩 \(end - currentPage - 1) 页"
        }
        if book.format == .pdf { return "还剩 \(max(0, pageCount - currentPage - 1)) 页" }
        return visibleEPUBLocation?.title ?? pageTitle(currentPage)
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

    func moveToPage(_ page: Int) {
        guard (0..<pageCount).contains(page) else { return }
        switch book.format {
        case .txt:
            if let pagination { moveToText(pagination.pages[page].start) }
        case .pdf:
            followsPlayback = false
            activePDFPageIndex = page
        case .epub:
            followsPlayback = false
            jumpEPUB(to: epubPositions.locations[page])
        }
    }
}
