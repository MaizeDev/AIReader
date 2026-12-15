import SwiftUI
import UIKit

struct ShelfNavigationBar: ViewModifier {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    let isSelecting: Bool

    func body(content: Content) -> some View {
        let canHide = !isSelecting && !voiceOverEnabled
        // 回滑时用书架底色挡住书名，收起与恢复仍由系统导航栏负责。
        let shelf = content
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbarBackground(Palette.canvas, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)

        if #available(iOS 27.0, *) {
            shelf.toolbarMinimizationBehavior(canHide ? .onScrollDown : .never, for: .navigationBar)
        } else {
            shelf.background {
                if canHide { HidesBarsOnSwipe() }
            }
        }
    }
}

/// iOS 26 的滑动隐藏由导航控制器管理，只在书架可见时启用。
private struct HidesBarsOnSwipe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.hidesBarsOnSwipe = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.hidesBarsOnSwipe = false
        }
    }
}
