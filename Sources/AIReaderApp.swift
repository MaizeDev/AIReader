import SwiftData
import SwiftUI

@main
struct AIReaderApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Book.self, ReadingProgress.self, ReadingBookmark.self, ShelfGroup.self, ProcessingTask.self)
        } catch {
            fatalError("无法创建数据容器：\(error)")
        }
        Self.importSampleBooksIfRequested(container: container)
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
        .modelContainer(container)
    }

    /// 仅用于模拟器/调试验证：把 `-AIReaderImportSample <路径>` 指向的书籍导入书架，
    /// 以便在没有 XCUITest 的情况下用截图检查阅读页真实布局。Release 构建不会执行。
    private static func importSampleBooksIfRequested(container: ModelContainer) {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-AIReaderImportSample"),
              arguments.index(after: flagIndex) < arguments.endIndex else { return }
        let path = arguments[arguments.index(after: flagIndex)]

        let context = ModelContext(container)
        let existing = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        guard existing.isEmpty else { return }

        let service = BookImportService()
        Task { @MainActor in
            guard let metadata = try? await service.importBook(from: URL(fileURLWithPath: path)) else { return }
            context.insert(Book(
                title: metadata.title,
                author: metadata.author,
                format: metadata.format,
                storedFileName: metadata.storedFileName,
                coverFileName: metadata.coverFileName,
                pageCount: metadata.pageCount
            ))
            try? context.save()
        }
        #endif
    }
}
