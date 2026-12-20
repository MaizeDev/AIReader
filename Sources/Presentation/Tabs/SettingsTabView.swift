import SwiftUI

/// 设置框架入口，具体设置后续按当前产品范围逐项加入。
struct SettingsTabView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "设置",
                systemImage: "gearshape",
                description: Text("设置功能后续加入。")
            )
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("设置")
            .toolbarTitleDisplayMode(.inlineLarge)
        }
        .tint(Palette.accent)
    }
}
