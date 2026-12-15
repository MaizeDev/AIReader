import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// 阅读页的绑定、章节与调试入口等辅助属性。
extension BookReaderView {
    var fontSizeBinding: Binding<Double> {
        Binding(
            get: { fontScale },
            set: {
                fontScale = $0
                updateEPUBPreferences()
            }
        )
    }

    var lineSpacingBinding: Binding<Double> {
        Binding(
            get: { readerLineSpacing },
            set: {
                readerLineSpacing = $0
                updateEPUBPreferences()
            }
        )
    }

    var themeBinding: Binding<ReaderTheme> {
        Binding(
            get: { theme },
            set: {
                readerThemeRaw = $0.rawValue
                updateEPUBPreferences()
            }
        )
    }

    var marginBinding: Binding<String> {
        Binding(
            get: { readerMargin.rawValue },
            set: {
                readerMarginRaw = $0
                updateEPUBPreferences()
            }
        )
    }

    var epubPreferences: EPUBPreferences {
        EPUBPreferences(
            fontFamily: serifText ? .serif : nil,
            fontSize: baseFontSize / 16 * fontScale,
            fontWeight: boldText ? 1.5 : nil,
            lineHeight: ReaderTypographyRules.epubLineHeight(forPointSpacing: readerLineSpacing),
            pageMargins: readerMargin.horizontal / 24,
            paragraphIndent: indentText ? 2 : 0,
            publisherStyles: false,
            scroll: verticalScroll,
            theme: theme.readiumTheme
        )
    }

    func updateEPUBPreferences() {
        epubNavigator?.submitPreferences(epubPreferences)
    }

    var bookmarkErrorPresented: Binding<Bool> {
        Binding(
            get: { bookmarkError != nil },
            set: { if !$0 { bookmarkError = nil } }
        )
    }

    /// 正文底部内边距。`safeAreaInset` 已经为播放条让出空间，这里只补一点视觉缓冲。
    var textBottomPadding: CGFloat {
        Spacing.readerBottom + Spacing.sm
    }

    var chapters: [Chapter] {
        index.document?.chapters ?? []
    }

    /// 当前朗读句所在章节标题，迷你播放条用它替代作者行。
    var currentChapterTitle: String? {
        let activeID = playbackController.ownsPlaybackContext(for: book.id) ? playbackController.activeSentenceID : nil
        guard let sentenceID = activeID ?? startingSentenceID else { return nil }
        return index.chapterTitle(for: sentenceID)
    }

    /// 仅用于调试验证：`-AIReaderOpenPlayback` 在打开阅读页后直接弹出播放详情页。
    func openDebugPlaybackIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenPlayback") else { return }
        isShowingPlaybackDetail = true
        #endif
    }

    /// 仅用于调试验证：`-AIReaderOpenContents` 打开当前格式的导航面板
    /// （TXT/EPUB 是目录，PDF 是页码与缩略图），方便没有 UI 自动化时截图。
    func openDebugContentsIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenContents") else { return }
        if book.format == .pdf {
            isShowingPDFPages = true
        } else if !displayContents.isEmpty {
            isShowingContents = true
        }
        #endif
    }

    var bookFileURL: URL {
        (try? BookStorage.fileURL(named: book.storedFileName))
            ?? URL(fileURLWithPath: book.storedFileName)
    }

    /// 朗读起点：优先使用界面上正在看的位置，而不是 4 秒节流后才落盘的旧进度。
    var startingSentenceID: UUID? {
        switch book.format {
        case .txt:
            guard index.paragraphs.indices.contains(textAnchor.paragraph) else { return nil }
            let sentences = index.paragraphs[textAnchor.paragraph].sentences
            return sentences.first { $0.sourceUTF16Offset + $0.sourceUTF16Length > textAnchor.offset }?.id
                ?? sentences.last?.id
        case .pdf:
            return index.firstSentenceIDByPDFPage[activePDFPageIndex] ?? index.sentences.first?.id
        case .epub:
            if let visible = epubNavigator?.currentLocation,
               let id = EPUBSentenceAnchor.sentenceID(for: visible, in: epubSentenceAnchors) {
                return id
            }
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
}
