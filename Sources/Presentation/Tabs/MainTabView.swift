import SwiftUI
import SwiftData

/// App 根视图：系统 TabView（iOS 26 Liquid Glass，搜索为右侧独立圆形按钮）。
/// 迷你播放条放在系统的 bottom accessory 里。
struct MainTabView: View {
    @EnvironmentObject private var playbackController: ReadingPlaybackController

    @State private var selectedTab: AppTab = .shelf
    @State private var isShowingPlaybackDetail = false

    private var hasActivePlayback: Bool {
        playbackController.activeBook != nil && !playbackController.sentences.isEmpty
    }

    var body: some View {
        // iOS 26：.search 角色的 tab 自动是右侧独立圆形按钮。
        // iOS 27：.search 默认并入 tab 栏，改用 .prominent 才能得到同样的独立圆形按钮。
        Group {
            if #available(iOS 27.0, *) {
                tabView(searchRole: .prominent)
            } else {
                tabView(searchRole: .search)
            }
        }
        .tint(Palette.tabHighlight)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: hasActivePlayback && !playbackController.isReaderVisible) {
            playerBar
        }
        .sheet(isPresented: $isShowingPlaybackDetail) {
            if let book = playbackController.activeBook {
                PlaybackDetailView(
                    controller: playbackController,
                    book: book,
                    index: playbackController.documentIndex,
                    theme: playbackController.readerTheme,
                    startingSentenceID: playbackController.activeSentenceID
                )
            }
        }
    }

    private func tabView(searchRole: TabRole) -> some View {
        TabView(selection: $selectedTab) {
            Tab("书架", systemImage: "books.vertical", value: AppTab.shelf) {
                LibraryView()
            }

            Tab("笔记", systemImage: "note.text", value: AppTab.notes) {
                NotesTabView()
            }

            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                SettingsTabView()
            }

            Tab("搜索", systemImage: "magnifyingglass", value: AppTab.search, role: searchRole) {
                SearchTabView()
            }
        }
    }

    @ViewBuilder
    private var playerBar: some View {
        if let book = playbackController.activeBook {
            ReadingPlayerBar(
                controller: playbackController,
                book: book,
                theme: playbackController.readerTheme,
                index: playbackController.documentIndex,
                startingSentenceID: playbackController.activeSentenceID,
                chapterTitle: playbackController.activeSentenceID.flatMap {
                    playbackController.documentIndex.chapterTitle(for: $0)
                },
                onOpenDetail: { isShowingPlaybackDetail = true },
                isInAccessory: true
            )
        }
    }
}

#if DEBUG
#Preview {
    MainTabView()
        .modelContainer(PreviewLibrary.makeContainer())
        .environmentObject(ReadingPlaybackController())
}
#endif
