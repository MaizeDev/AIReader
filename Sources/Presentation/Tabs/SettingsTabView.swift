import SwiftUI

/// 设置 tab。目前只有存储与缓存入口，后续再扩展。
struct SettingsTabView: View {
    @State private var isShowingStorage = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        isShowingStorage = true
                    } label: {
                        Label("存储与缓存", systemImage: "internaldrive")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("设置")
            .toolbarTitleDisplayMode(.inlineLarge)
            .sheet(isPresented: $isShowingStorage) {
                StorageSettingsView()
            }
        }
        .tint(Palette.accent)
    }
}
