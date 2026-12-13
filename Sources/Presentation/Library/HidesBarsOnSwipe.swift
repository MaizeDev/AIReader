import SwiftUI
import UIKit

/// 让所在的导航栏随滑动隐藏（往上滑隐藏，往回滑显示），用的是 UIKit 自带的 `hidesBarsOnSwipe`。
/// 离开当前页（进入书籍详情等）时会关闭，避免影响其他页面。
struct HidesBarsOnSwipe: UIViewControllerRepresentable {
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
