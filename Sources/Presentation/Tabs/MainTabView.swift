import SwiftData
import SwiftUI

extension EnvironmentValues {
    @Entry var readerVisible: Binding<Bool> = .constant(false)
}

/// App 的基础框架。书架负责书籍列表和导入，其余 Tab 先保留独立入口。
struct MainTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(SpeechReader.self) private var speech
    @AppStorage("speech.rate") private var speechRate = 1.0
    @State private var readerVisible = false
    @State private var router = AppRouter.shared
    @State private var didCheckSimulatorImport = false

    var body: some View {
        Group {
            if #available(iOS 27.0, *) {
                tabView(searchRole: .prominent)
            } else {
                tabView(searchRole: .search)
            }
        }
        .tint(Palette.tabHighlight)
        .tabBarMinimizeBehavior(.onScrollDown)
        // 隐藏 Tab 栏并不保证隐藏后来出现的 accessory，阅读页自行提供播放条。
        .environment(\.readerVisible, $readerVisible)
        .tabViewBottomAccessory(isEnabled: speech.source != nil && !readerVisible) {
            SpeechMiniPlayer(inReader: false)
        }
        .onChange(of: speechRate, initial: true) { speech.updateRate(Float(speechRate)) }
        .task { await importSimulatorBooksIfRequested() }
    }

    @MainActor
    private func importSimulatorBooksIfRequested() async {
        #if DEBUG
        guard !didCheckSimulatorImport else { return }
        didCheckSimulatorImport = true
        let arguments = ProcessInfo.processInfo.arguments
        guard let flagIndex = arguments.firstIndex(of: "-AIReaderImportBooks"),
              arguments.indices.contains(flagIndex + 1) else { return }
        let directory = URL(fileURLWithPath: arguments[flagIndex + 1], isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let urls = files.filter { url in
            ["epub", "pdf", "txt"].contains(url.pathExtension.lowercased())
                && (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))?.isRegularFile == true
                && (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]))?.isSymbolicLink != true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !urls.isEmpty else { return }

        let books = (try? modelContext.fetch(FetchDescriptor<Book>())) ?? []
        let outcomes = await BookBatchImporter().run(
            urls: urls,
            knownFingerprints: BookImportCommitter().knownFingerprints(for: books),
            onProgress: { _ in }
        )
        let report = await BookImportCommitter().commit(
            outcomes,
            in: modelContext,
            checkingLegacyBooks: books
        )
        print("[AIReader Simulator Import] completed: \(report.importedCount) imported, \(report.duplicateCount) duplicates, \(report.failureCount) failed")
        #endif
    }

    private func tabView(searchRole: TabRole) -> some View {
        TabView(selection: Binding(get: { router.selectedTab }, set: { router.selectedTab = $0 })) {
            Tab("书架", systemImage: "books.vertical", value: .shelf) {
                LibraryView()
                    .tint(Palette.accent)
            }
            Tab("笔记", systemImage: "note.text", value: .notes) {
                NotesTabView()
                    .tint(Palette.accent)
            }
            Tab("设置", systemImage: "gearshape", value: .settings) {
                SettingsTabView()
                    .tint(Palette.accent)
            }
            Tab("搜索", systemImage: "magnifyingglass", value: .search, role: searchRole) {
                SearchTabView()
                    .tint(Palette.accent)
            }
        }
    }
}

#if DEBUG
#Preview {
    MainTabView()
        .environment(SpeechReader())
        .modelContainer(PreviewLibrary.makeContainer())
}
#endif
