import ReadiumNavigator
import ReadiumShared
import SwiftUI

struct EPUBPages: UIViewControllerRepresentable {
    let navigator: EPUBNavigatorViewController
    let preferences: EPUBPreferences
    let onTap: () -> Void
    let onPosition: (ReaderPosition) -> Void
    /// 导航位置发生变化时回调（用户翻页或程序跳转均会触发）。
    let onLocationChange: (@MainActor (Locator) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> EPUBNavigatorViewController {
        navigator.delegate = context.coordinator
        return navigator
    }

    func updateUIViewController(_ controller: EPUBNavigatorViewController, context: Context) {
        let previous = context.coordinator.parent.preferences
        context.coordinator.parent = self
        if previous != preferences { controller.submitPreferences(preferences) }
    }

    @MainActor final class Coordinator: EPUBNavigatorDelegate {
        var parent: EPUBPages
        init(_ parent: EPUBPages) { self.parent = parent }

        func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
            parent.onLocationChange?(locator)
        }

        func navigatorContentInset(_ navigator: VisualNavigator) -> UIEdgeInsets? {
            // SwiftUI 已经为状态栏和工具栏预留空间。
            .zero
        }

        func navigator(_ navigator: VisualNavigator, didTapAt point: CGPoint) { parent.onTap() }

        func navigator(_ navigator: any ViewportObservingNavigator, viewportDidChange viewport: NavigatorViewport?) {
            // Readium 加载章节时会先报告 0...0；等到首屏包含可见内容才开始计时。
            guard let viewport, viewport.resources.contains(where: { $0.progression.upperBound > $0.progression.lowerBound }) else {
                return
            }
            parent.onPosition(.progress(viewport.progression.lowerBound))
        }

        func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
            // Readium 目前只报告禁止复制，不影响阅读。
            UIAccessibility.post(notification: .announcement, argument: "这本书不允许复制。")
        }
    }
}
