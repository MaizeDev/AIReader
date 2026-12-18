import SwiftData
import SwiftUI

@main
struct AIReaderApp: App {
    @StateObject private var bootstrap: AppModelContainerBootstrap
    @StateObject private var playbackController = ReadingPlaybackController()

    init() {
        let bootstrap = AppModelContainerBootstrap()
        _bootstrap = StateObject(wrappedValue: bootstrap)
        if let container = bootstrap.container {
            Self.importSampleBooksIfRequested(container: container)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let container = bootstrap.container {
                    MainTabView()
                        .modelContainer(container)
                        .environmentObject(playbackController)
                } else {
                    ModelContainerRecoveryView(
                        errorMessage: bootstrap.errorMessage,
                        retry: bootstrap.retry
                    )
                }
            }
        }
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

private struct ModelContainerRecoveryView: View {
    let errorMessage: String?
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("无法打开本地书架", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("数据存储初始化失败。你的书籍文件不会被删除；请重试，或重新启动 App。")
            if let errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } actions: {
            Button("重试") { retry() }
                .buttonStyle(.borderedProminent)
        }
    }
}

import Combine
import SwiftData

/// 创建并持有应用数据容器；启动失败可由界面触发安全重试，而不是终止进程。
@MainActor
final class AppModelContainerBootstrap: ObservableObject {
    @Published private(set) var container: ModelContainer?
    @Published private(set) var errorMessage: String?

    private let createContainer: @MainActor () throws -> ModelContainer

    convenience init() {
        self.init(createContainer: { try Self.makePersistentContainer() })
    }

    init(createContainer: @escaping @MainActor () throws -> ModelContainer) {
        self.createContainer = createContainer
        retry()
    }

    func retry() {
        do {
            container = try createContainer()
            errorMessage = nil
        } catch {
            container = nil
            errorMessage = error.localizedDescription
        }
    }

    private static func makePersistentContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Book.self,
            ReadingProgress.self,
            ListeningProgress.self,
            ReadingBookmark.self,
            ShelfGroup.self,
            ProcessingTask.self
        )
    }
}
