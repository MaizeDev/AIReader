import SwiftUI

/// App 的基础框架。书架负责书籍列表和导入，其余 Tab 先保留独立入口。
struct MainTabView: View {
    @State private var selectedTab: AppTab = .shelf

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
    }

    private func tabView(searchRole: TabRole) -> some View {
        TabView(selection: $selectedTab) {
            Tab("书架", systemImage: "books.vertical", value: .shelf) {
                LibraryView()
            }
            Tab("笔记", systemImage: "note.text", value: .notes) {
                NotesTabView()
            }
            Tab("设置", systemImage: "gearshape", value: .settings) {
                SettingsTabView()
            }
            Tab("搜索", systemImage: "magnifyingglass", value: .search, role: searchRole) {
                SearchTabView()
            }
        }
    }
}

#if DEBUG
#Preview {
    MainTabView()
        .modelContainer(for: Book.self, inMemory: true)
}
#endif
