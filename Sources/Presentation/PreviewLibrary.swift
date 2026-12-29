#if DEBUG
import Foundation
import PDFKit
import SwiftData
import UIKit

/// Xcode Canvas 专用书架数据。直接读取样书与封面，不复制书籍文件。
@MainActor
enum PreviewLibrary {
    /// 可用环境变量覆盖样书目录，避免不同开发机的路径写死。
    static let bookFolder = URL(
        fileURLWithPath: ProcessInfo.processInfo.environment["AIREADER_PREVIEW_BOOKS_DIR"] ?? "/Users/Shared/books",
        isDirectory: true
    )
    static let bookPaths: [URL] = []

    private static let container: ModelContainer = {
        do {
            return try ModelContainer(
                for: Book.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true)
            )
        } catch {
            fatalError("无法创建书架预览数据库：\(error)")
        }
    }()
    private static var sourceURLsByBookID: [UUID: URL] = [:]
    private static var coverDataByName: [String: Data] = [:]
    private static var loadTask: Task<Void, Never>?

    static func makeContainer() -> ModelContainer {
        let context = container.mainContext
        if (try? context.fetchCount(FetchDescriptor<Book>())) == 0 {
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
                    let book = Book(
                        title: url.deletingPathExtension().lastPathComponent,
                        format: format,
                        storedFileName: url.lastPathComponent
                    )
                    context.insert(book)
                    sourceURLsByBookID[book.id] = url
                }
            }
            try? context.save()
        }
        if loadTask == nil { loadTask = Task { await loadCovers() } }
        return container
    }

    static func sourceURL(for bookID: UUID) -> URL? {
        sourceURLsByBookID[bookID]
    }

    static func coverImage(named fileName: String) -> UIImage? {
        guard let data = coverDataByName[fileName] else { return nil }
        return UIImage(data: data)
    }

    private static func loadCovers() async {
        let context = container.mainContext
        let books = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        for book in books {
            guard !Task.isCancelled,
                  let sourceURL = sourceURLsByBookID[book.id],
                  let data = await makeCoverData(for: sourceURL, format: book.format) else { continue }
            let name = "preview-\(book.id.uuidString).jpg"
            coverDataByName[name] = data
            book.coverFileName = name
        }
        try? context.save()
    }

    private static func makeCoverData(for url: URL, format: BookFormat) async -> Data? {
        switch format {
        case .pdf:
            guard let document = PDFDocument(url: url),
                  let page = document.page(at: 0) else { return nil }
            let bounds = page.bounds(for: .cropBox)
            let aspect = bounds.width > 0 ? bounds.height / bounds.width : 1.4
            let image = page.thumbnail(
                of: CGSize(width: 900, height: (900 * aspect).rounded()),
                for: .cropBox
            )
            return image.jpegData(compressionQuality: 0.86)
        case .epub:
            return (try? await ReadiumPublicationService().importMetadata(for: url))?.coverJPEG
        case .txt:
            return nil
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
