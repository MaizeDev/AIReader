import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 导入书籍。
extension LibraryView {
    /// 多选导入：逐个处理，单个文件失败不影响其余文件；结束后给出逐本结果。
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

            var report = ImportReport()
            importProgress = (0, urls.count)

            let outcomes = await BookBatchImporter().run(
                urls: urls,
                knownFingerprints: Set(books.compactMap(\.contentFingerprint))
            ) { completed in
                importProgress = (completed, urls.count)
            }

            // 单本失败不打断整批：其余文件照常导入，失败原因逐条上报。
            for outcome in outcomes {
                switch outcome {
                case .imported(let metadata):
                    modelContext.insert(Book(
                        title: metadata.title,
                        author: metadata.author,
                        format: metadata.format,
                        storedFileName: metadata.storedFileName,
                        coverFileName: metadata.coverFileName,
                        pageCount: metadata.pageCount,
                        contentFingerprint: metadata.contentFingerprint
                    ))
                    report.append(.imported(title: metadata.title))
                case .duplicate(let title):
                    report.append(.duplicate(title: title))
                case .failed(let fileName, let reason):
                    report.append(.failed(fileName: fileName, reason: reason))
                }
            }

            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                importError = error.localizedDescription
            }
            importProgress = nil

            if report.importedCount > 0 || report.failureCount > 0 || !report.isSingleOutcome {
                importReport = report
            } else if report.duplicateCount == 1 {
                duplicateMessage = "《\(report.duplicates[0])》已经在书架上，没有重复导入。"
            }
        }
    }
}
