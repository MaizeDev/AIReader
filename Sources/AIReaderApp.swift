import Combine
import SwiftData
import SwiftUI

@main
struct AIReaderApp: App {
    @State private var speech = SpeechReader()
    @StateObject private var bootstrap = AppModelContainerBootstrap()

    var body: some Scene {
        WindowGroup {
            if let container = bootstrap.container {
                MainTabView()
                    .environment(speech)
                    .modelContainer(container)
            } else {
                ModelContainerRecoveryView(
                    errorMessage: bootstrap.errorMessage,
                    retry: bootstrap.retry
                )
            }
        }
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
            Button("重试", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }
}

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
            for: Schema(versionedSchema: AIReaderSchemaV1.self),
            migrationPlan: AIReaderMigrationPlan.self
        )
    }
}
