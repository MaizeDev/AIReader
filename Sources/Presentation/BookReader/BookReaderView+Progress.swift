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
        guard let theme = ReaderTheme.legacy(rawValue) else { return }
        readerThemeRaw = theme.rawValue
        applyTypography(of: theme)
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

    var progressError: String? { progressWriter.errorMessage }

    func queueProgressSave(_ checkpoint: ProgressCheckpoint) {
        progressWriter.pending = checkpoint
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
        progressWriter.flush()
    }
}
