import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// 朗读联动：句子切换、EPUB 高亮与跳转。
extension BookReaderView {
    func handleSentenceChange(_ sentence: Sentence) {
        guard playbackController.ownsPlaybackContext(for: book.id),
              let location = index.location(of: sentence.id) else { return }
        // 播放器独立保存续听位置。只有实际跟随的阅读页才更新阅读位置。
        guard followsPlayback else { return }
        switch book.format {
        case .txt:
            textAnchor = TextAnchor(location.paragraphIndex, offset: sentence.sourceUTF16Offset)
            queueProgressSave(ProgressCheckpoint(chapterID: location.chapterID, sentenceID: sentence.id,
                                                 sourceLocator: textAnchor.locator, txtParagraphIndex: location.paragraphIndex))
        case .pdf:
            guard let page = SourceLocator.pdfPageNumber(from: sentence.sourceLocator) else { return }
            pdfHighlight = PDFHighlight(pageIndex: page, text: sentence.originalText)
            moveToPDFPage(page)
        case .epub:
            guard let baseLocator = try? Locator(jsonString: sentence.sourceLocator) else { return }
            let locator = Self.locator(withTextQuote: sentence.originalText, from: baseLocator)
            applyEPUBHighlight(locator: locator)
            followEPUB(locator)
        }
    }

    /// 把句子文本作为 quote 写进 locator，Readium 才能画出精确的高亮范围。
    static func locator(withTextQuote text: String, from base: Locator) -> Locator {
        guard !text.isEmpty else { return base }
        return base.copy(text: { quote in
            quote.highlight = text
        })
    }

    func applyEPUBHighlight(locator: Locator?) {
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

    func startPlaybackFromVisiblePosition() {
        let start = startingSentenceID
        if book.format == .pdf, start == nil {
            showsUnreadablePDFPage = true
            return
        }
        followsPlayback = true
        playbackController.startPlayback(book: book, index: index, theme: theme, startingAt: start)
    }

    /// 朗读跟随：只在目标句子不在可见区域时跳转，避免每句都拉动用户正在看的位置。
    nonisolated static func isVisible(_ locator: Locator, in viewport: NavigatorViewport) -> Bool {
        guard let progression = locator.locations.progression else { return false }
        return viewport.resources.contains { resource in
            resource.href.removingFragment().isEquivalentTo(locator.href.removingFragment()) &&
                resource.progression.contains(progression)
        }
    }

    func followEPUB(_ locator: Locator) {
        guard let epubNavigator else { return }
        if let viewport = epubNavigator.viewport, Self.isVisible(locator, in: viewport) {
            return
        }
        jumpEPUB(to: locator)
    }

    func jumpEPUB(to locator: Locator, explicit: Bool = false) {
        guard let epubNavigator else { return }
        let request = EPUBNavigationTarget(locator: locator, explicit: explicit)
        pendingEPUBTarget = request
        Task { @MainActor in
            guard pendingEPUBTarget?.id == request.id else { return }
            let succeeded = await epubNavigator.go(to: locator, options: .init(animated: false))
            guard !succeeded, pendingEPUBTarget?.id == request.id else { return }
            pendingEPUBTarget = nil
            if explicit { notice = "未能跳到该位置" }
        }
    }
}
