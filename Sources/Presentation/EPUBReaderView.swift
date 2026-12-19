import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit

/// 复用同一导航器，记录已提交的偏好，避免多余重排。
final class ReaderEPUBNavigatorContainer: UIViewController {
    let navigator: EPUBNavigatorViewController
    var appliedPreferences: EPUBPreferences?

    init(navigator: EPUBNavigatorViewController) {
        self.navigator = navigator
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(navigator)
        navigator.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navigator.view)
        NSLayoutConstraint.activate([
            navigator.view.topAnchor.constraint(equalTo: view.topAnchor),
            navigator.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            navigator.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navigator.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        navigator.didMove(toParent: self)
    }
}

/// Readium EPUB Navigator 的 SwiftUI 容器。
struct EPUBNavigatorHost: UIViewControllerRepresentable {
    let container: ReaderEPUBNavigatorContainer
    let preferences: EPUBPreferences

    func makeUIViewController(context: Context) -> ReaderEPUBNavigatorContainer {
        container
    }

    func updateUIViewController(_ viewController: ReaderEPUBNavigatorContainer, context: Context) {
        // 打开期间外观也可能变化。仅在偏好确实改变时更新，避免翻页回调反复清空 HTML 缓存。
        guard viewController.appliedPreferences != preferences else { return }
        viewController.appliedPreferences = preferences
        viewController.navigator.submitPreferences(preferences)
    }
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
