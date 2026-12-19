import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 导入书籍。
extension LibraryView {
    /// 多选导入结束后，只展示提交后的逐本结果。
    func handleImport(_ result: Result<[URL], Error>) {
        Task { @MainActor in
            let urls: [URL]
            do {
                urls = try result.get()
            } catch {
                importError = error.localizedDescription
                return
            }
            guard !urls.isEmpty else { return }

            importProgress = (0, urls.count)

            let outcomes = await BookBatchImporter().run(
                urls: urls,
                knownFingerprints: Set(books.compactMap(\.contentFingerprint))
            ) { completed in
                importProgress = (completed, urls.count)
            }

            let report = await BookImportCommitter().commit(outcomes, in: modelContext, checkingLegacyBooks: books)
            importProgress = nil

            if report.isSingleOutcome, report.duplicateCount == 1, report.pendingCleanupCount == 0 {
                duplicateMessage = "《\(report.duplicates[0])》已经在书架上，没有重复导入。"
            } else {
                importReport = report
            }
        }
    }
}
