import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// 阅读进度的保存与恢复。
extension BookReaderView {
    /// 仅用于调试验证：`-AIReaderTheme night` 强制切换阅读底色，方便截图检查四种外观。
    func applyDebugThemeIfRequested() {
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
    func applyDebugMarginIfRequested() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-AIReaderMargin"),
              arguments.index(after: flagIndex) < arguments.endIndex else { return }
        readerMarginRaw = ReaderMargin.resolved(arguments[arguments.index(after: flagIndex)]).rawValue
        #endif
    }

    @MainActor
    func prepareProgress() {
        if let existing = allReadingProgress.first(where: { $0.bookID == book.id }) {
            activeProgress = existing
        } else {
            let progress = ReadingProgress(bookID: book.id)
            modelContext.insert(progress)
            activeProgress = progress
        }
    }

    func queueProgressSave(_ checkpoint: ProgressCheckpoint) {
        pendingProgressCheckpoint = checkpoint
        guard progressSaveTask == nil else { return }
        progressSaveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            flushProgressSave()
        }
    }

    func flushProgressSave() {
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
}
