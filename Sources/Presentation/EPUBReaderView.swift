import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit

/// 承载 Readium EPUB 导航器的容器控制器。
///
/// `EPUBNavigatorViewController` 的指定构造器是 private，子类无法构造，
/// 而选中文字后「高亮」这个编辑菜单项要求 selector 出现在响应链上，
/// 所以由外层容器控制器承担，并把结果回调给阅读页。
final class ReaderEPUBNavigatorContainer: UIViewController {
    let navigator: EPUBNavigatorViewController
    var onHighlight: ((ReaderHighlight) -> Void)?
    var appliedPreferences: EPUBPreferences?
    private let markButton = UIButton(configuration: .glass())
    private var markPosition: NSLayoutConstraint?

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

        // WebKit 长按有时只显示选区手柄，不弹编辑菜单。和 PDF 一样提供独立操作。
        markButton.translatesAutoresizingMaskIntoConstraints = false
        markButton.setTitle("高亮", for: .normal)
        markButton.setImage(UIImage(systemName: "highlighter"), for: .normal)
        markButton.isHidden = true
        markButton.addTarget(self, action: #selector(markSelection(_:)), for: .touchUpInside)
        view.addSubview(markButton)
        NSLayoutConstraint.activate([
            markButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            markButton.heightAnchor.constraint(greaterThanOrEqualToConstant: Spacing.minimumTouch)
        ])
    }

    func updateMarkButton(for selection: ReadiumNavigator.Selection?) {
        guard isViewLoaded else { return }
        markButton.isHidden = selection?.locator.text.highlight?.isEmpty != false
        guard !markButton.isHidden else { return }
        markPosition?.isActive = false
        let atBottom = (selection?.frame?.midY ?? 0) > view.bounds.midY
        markPosition = atBottom
            ? markButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Spacing.xs)
            : markButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -Spacing.xs)
        markPosition?.isActive = true
    }

    @objc func markSelection(_ sender: Any?) {
        markButton.isHidden = true
        guard let locator = navigator.currentSelection?.locator,
              let text = locator.text.highlight, !text.isEmpty,
              let json = try? locator.jsonString() else { return }
        onHighlight?(ReaderHighlight(excerpt: text, location: .epub(locator: json)))
        navigator.clearSelection()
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
    var onTap: ((CGFloat) -> Void)?

    weak var selectionHost: ReaderEPUBNavigatorContainer?

    func navigator(_ navigator: SelectableNavigator, shouldShowMenuForSelection selection: ReadiumNavigator.Selection) -> Bool {
        selectionHost?.updateMarkButton(for: selection)
        return true
    }

    func navigator(_ navigator: VisualNavigator, didTapAt point: CGPoint) {
        // WebKit 长按选词也可能上报一次点击。等 Readium 异步传回选区，避免误翻页或收起编辑菜单。
        guard let epub = navigator as? EPUBNavigatorViewController else { return }
        let hadSelection = epub.currentSelection != nil
        let fraction = point.x / max(1, navigator.view.bounds.width)
        Task { @MainActor [weak self, weak epub] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let epub, epub.viewIfLoaded?.window != nil else { return }
            self?.selectionHost?.updateMarkButton(for: epub.currentSelection)
            if !hadSelection && epub.currentSelection == nil { self?.onTap?(fraction) }
        }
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
        selectionHost?.updateMarkButton(for: nil)
        onLocationChange(locator)
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        onError(String(describing: error))
    }
}
