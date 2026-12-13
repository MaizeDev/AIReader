import SwiftUI

/// 笔记 tab（占位，后续再做）。
struct NotesTabView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "还没有笔记",
                systemImage: "note.text",
                description: Text("划线与笔记功能稍后加入。")
            )
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("笔记")
            .toolbarTitleDisplayMode(.inlineLarge)
        }
        .tint(Palette.accent)
    }
}
