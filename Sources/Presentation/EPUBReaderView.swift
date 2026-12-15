import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit

/// Readium EPUB Navigator 的 SwiftUI 容器。
struct EPUBNavigatorHost: UIViewControllerRepresentable {
    let navigator: EPUBNavigatorViewController

    func makeUIViewController(context: Context) -> EPUBNavigatorViewController {
        navigator
    }

    func updateUIViewController(_ viewController: EPUBNavigatorViewController, context: Context) {}
}

/// 统一的导航栏、内边距与错误回调。
///
/// Readium 默认用 `max(window.safeAreaInsets, config.contentInset)` 计算正文内边距，
/// 而 SwiftUI 已经把视图放在导航栏下方，两者叠加会留下约 250px 的空白。
/// 这里实现 `navigatorContentInset`，由阅读页显式给出实际需要的边距。
@MainActor
final class ReadiumLocationObserver: NSObject, EPUBNavigatorDelegate {
    var onLocationChange: (Locator) -> Void
    var onError: (String) -> Void
    var onTap: ((CGFloat, CGFloat) -> Void)?

    func navigator(_ navigator: VisualNavigator, didTapAt point: CGPoint) {
        onTap?(point.x / max(1, navigator.view.bounds.width), point.y)
    }

    /// 正文与导航栏、播放条之间的最小留白。
    var contentInset = UIEdgeInsets(top: Spacing.xs, left: 0, bottom: Spacing.xs, right: 0)

    init(onLocationChange: @escaping (Locator) -> Void, onError: @escaping (String) -> Void) {
        self.onLocationChange = onLocationChange
        self.onError = onError
    }

    func navigatorContentInset(_ navigator: any VisualNavigator) -> UIEdgeInsets? {
        contentInset
    }

    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        onLocationChange(locator)
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        onError(String(describing: error))
    }
}
