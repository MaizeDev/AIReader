#if DEBUG
import Foundation
import SwiftData

/// Xcode Canvas 专用书架数据。只读取文件名，不复制或解析书籍内容。
@MainActor
enum PreviewLibrary {
    static let bookFolder = URL(fileURLWithPath: "/Users/Shared/books", isDirectory: true)
    static let bookPaths: [URL] = []

    static func makeContainer() -> ModelContainer {
        do {
            let container = try ModelContainer(
                for: Book.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
            let context = container.mainContext
            let urls = bookPaths + folderBookURLs()

            if urls.isEmpty {
                for (title, author, format) in fallbackBooks {
                    context.insert(Book(
                        title: title,
                        author: author,
                        format: format,
                        storedFileName: "preview.\(format.rawValue)"
                    ))
                }
            } else {
                for url in urls {
                    guard let format = BookFormat(rawValue: url.pathExtension.lowercased()) else { continue }
                    context.insert(Book(
                        title: url.deletingPathExtension().lastPathComponent,
                        format: format,
                        storedFileName: url.lastPathComponent
                    ))
                }
            }
            try context.save()
            return container
        } catch {
            fatalError("无法创建书架预览数据库：\(error)")
        }
    }

    private static func folderBookURLs() -> [URL] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: bookFolder,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return files.filter { url in
            ["epub", "pdf", "txt"].contains(url.pathExtension.lowercased())
                && (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))?.isRegularFile == true
                && (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))?.isSymbolicLink != true
        }.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    private static let fallbackBooks: [(String, String, BookFormat)] = [
        ("卡拉马佐夫兄弟", "陀思妥耶夫斯基", .epub),
        ("投资战略", "李大霄", .pdf),
        ("城南旧事", "林海音", .txt),
        ("百年孤独", "加西亚·马尔克斯", .epub),
    ]
}
#endif
