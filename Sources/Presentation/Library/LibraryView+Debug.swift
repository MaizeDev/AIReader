import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 仅用于调试验证的启动参数入口。
extension LibraryView {
    /// 仅用于调试验证：`-AIReaderOpenReader` 直接进入第一本书的阅读页，
    /// 方便在没有 XCUITest 的情况下截图检查阅读页真实布局。
    func openDebugReaderIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenReader"),
              selectedBook == nil,
              let firstBook = visibleBooks.first else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            selectedBook = firstBook
        }
        #endif
    }

    /// 仅用于调试验证：`-AIReaderOpenStorage` 直接打开存储与缓存页，方便截图。
    func openDebugStorageIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenStorage") else { return }
        isShowingStorage = true
        #endif
    }

    /// 仅用于调试验证：`-AIReaderOpenImportReport` 打开导入结果页。
    /// 报告内容是造出来的样例，只为在没有 UI 自动化时检查排版，不代表真实导入结果。
    func openDebugImportReportIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenImportReport") else { return }
        var sample = ImportReport()
        sample.append(.imported(title: "橙皮之下"))
        sample.append(.imported(title: "长夜将尽"))
        sample.append(.duplicate(title: "旧书重导"))
        sample.append(.failed(fileName: "damaged.epub", reason: "文件已损坏，无法解析书籍内容。"))
        importReport = sample
        #endif
    }
}
