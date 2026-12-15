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
        queueProgressSave(ProgressCheckpoint(
            chapterID: location.chapterID,
            sentenceID: sentence.id,
            sourceLocator: book.format == .txt
                ? TextAnchor(location.paragraphIndex, offset: sentence.sourceUTF16Offset).locator
                : sentence.sourceLocator,
            txtParagraphIndex: book.format == .txt ? location.paragraphIndex : nil,
            pdfPageIndex: book.format == .pdf ? SourceLocator.pdfPageNumber(from: sentence.sourceLocator) : nil
        ))

        switch book.format {
        case .txt:
            textAnchor = TextAnchor(location.paragraphIndex, offset: sentence.sourceUTF16Offset)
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
        followsPlayback = true
        playbackController.startPlayback(book: book, index: index, theme: theme, startingAt: startingSentenceID)
    }

    /// 朗读跟随：只在目标句子不在可见区域时跳转，避免每句都拉动用户正在看的位置。
    func followEPUB(_ locator: Locator) {
        guard let epubNavigator else { return }
        if let viewport = epubNavigator.viewport,
           let progression = locator.locations.progression,
           viewport.progression.contains(progression) {
            return
        }
        jumpEPUB(to: locator)
    }

    func jumpEPUB(to locator: Locator, text: String? = nil) {
        guard let epubNavigator else { return }
        let target = text.map { Self.locator(withTextQuote: $0, from: locator) } ?? locator
        pendingEPUBTarget = EPUBNavigationTarget(locator: target)
        Task { @MainActor in
            _ = await epubNavigator.go(to: target, options: .init(animated: false))
        }
    }
}
