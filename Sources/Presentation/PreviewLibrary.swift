#if DEBUG
import SwiftData
import SwiftUI

/// 仅供 Xcode 预览使用：给预览的内存数据库放几本书。
enum PreviewLibrary {
    /// 预览时自动导入这个文件夹里的所有 EPUB / PDF / TXT。文件夹不存在或为空则使用占位书。
    static let bookFolder = "/Users/Shared/books"

    /// 也可以额外写单个文件的完整路径（Swift 字符串里不要加反斜杠转义）。
    static let bookPaths: [String] = []

    private static var allBookPaths: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: bookFolder)) ?? []
        let fromFolder = names
            .filter { ["epub", "pdf", "txt"].contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted()
            .map { (bookFolder as NSString).appendingPathComponent($0) }
        return bookPaths + fromFolder
    }

    @MainActor
    static func makeContainer() -> ModelContainer {
        let container = try! ModelContainer(
            for: Book.self,
            ReadingProgress.self,
            ListeningProgress.self,
            ReadingBookmark.self,
            ShelfGroup.self,
            ProcessingTask.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext

        let paths = allBookPaths
        if paths.isEmpty {
            let samples: [(String, String, BookFormat)] = [
                ("卡拉马佐夫兄弟", "陀思妥耶夫斯基", .epub),
                ("投资战略", "李大霄", .pdf),
                ("城南旧事", "林海音", .txt),
                ("百年孤独", "加西亚·马尔克斯", .epub),
            ]
            for (title, author, format) in samples {
                context.insert(Book(
                    title: title,
                    author: author,
                    format: format,
                    storedFileName: "preview.\(format.rawValue)"
                ))
            }
            try? context.save()
        } else {
            Task { @MainActor in
                let service = BookImportService()
                for path in paths {
                    guard let metadata = try? await service.importBook(from: URL(fileURLWithPath: path)) else { continue }
                    context.insert(Book(
                        title: metadata.title,
                        author: metadata.author,
                        format: metadata.format,
                        storedFileName: metadata.storedFileName,
                        coverFileName: metadata.coverFileName,
                        pageCount: metadata.pageCount
                    ))
                }
                try? context.save()
            }
        }
        return container
    }
}
#endif
