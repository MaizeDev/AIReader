import PDFKit
import SwiftUI
import UIKit

/// PDF 朗读高亮请求。文字来自切句结果，页码来自句子 locator。
struct PDFHighlight: Equatable, Sendable {
    let pageIndex: Int
    let text: String
}

/// PDFKit 阅读视图。
///
/// - 页面左右留白、页间留白，避免页面贴满屏幕。
/// - 背景跟随阅读主题，不再是系统灰。
/// - 朗读时跟随当前句翻页，并尽力高亮该句（PDFKit 无法精确定位时至少保证页码跟随）。
/// 承载 PDFView 的容器，在尺寸变化后回调重新计算页面缩放。
final class PDFContainerView: UIView {
    let pdfView = PDFView()
    let markButton = UIButton(configuration: .glass())
    var onLayout: (() -> Void)?
    private var lastLayoutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pdfView)
        markButton.translatesAutoresizingMaskIntoConstraints = false
        markButton.setTitle("高亮", for: .normal)
        markButton.setImage(UIImage(systemName: "highlighter"), for: .normal)
        markButton.isHidden = true
        addSubview(markButton)
        NSLayoutConstraint.activate([
            markButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            markButton.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -Spacing.xs),
            markButton.heightAnchor.constraint(greaterThanOrEqualToConstant: Spacing.minimumTouch),
            pdfView.topAnchor.constraint(equalTo: topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: bottomAnchor),
            pdfView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastLayoutSize, bounds.width > 1, bounds.height > 1 else { return }
        lastLayoutSize = bounds.size
        onLayout?()
    }
}

struct PDFReaderView: UIViewRepresentable {
    let url: URL
    @Binding var pageIndex: Int
    let highlight: PDFHighlight?
    let highlights: [ReaderHighlight]
    let onHighlight: ([ReaderHighlight]) -> Void
    let theme: ReaderTheme
    /// 页面左右留白，与 TXT / EPUB 共用同一份阅读设置。
    var horizontalMargin: CGFloat = Spacing.readerHorizontal

    func makeCoordinator() -> Coordinator {
        Coordinator(pageIndex: $pageIndex)
    }

    func makeUIView(context: Context) -> PDFContainerView {
        let container = PDFContainerView()
        let pdfView = container.pdfView
        container.backgroundColor = theme.backgroundUIColor
        pdfView.autoScales = false
        // 不用 autoScales：它会把页面横向撑满，正文贴住屏幕两侧。
        // 改用手动 scale + 内容内边距，让页面顶部靠近导航栏、左右留边。
        pdfView.autoScales = false
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = UIEdgeInsets(
            top: Spacing.xs,
            left: 0,
            bottom: Spacing.xs,
            right: 0
        )
        pdfView.backgroundColor = theme.backgroundUIColor
        pdfView.document = PDFDocument(url: url)

        let coordinator = context.coordinator
        coordinator.horizontalMargin = horizontalMargin
        coordinator.attach(pdfView)
        let saveSelection = onHighlight
        container.markButton.addAction(UIAction { [weak pdfView] _ in
            guard let selection = pdfView?.currentSelection, let document = pdfView?.document else { return }
            let selectedLines = selection.selectionsByLine()
            var marks: [ReaderHighlight] = []
            for page in selection.pages {
                let index = document.index(for: page)
                guard (0..<document.pageCount).contains(index) else { return }
                let pageLines = selectedLines.filter { $0.pages.contains(page) }
                let excerpt = pageLines.compactMap(\.string).joined(separator: "\n")
                let lines = pageLines.map { $0.bounds(for: page) }.filter { !$0.isEmpty }
                guard !lines.isEmpty, !excerpt.isEmpty else { continue }
                marks.append(ReaderHighlight(excerpt: excerpt, location: .pdf(page: index, lines: lines)))
            }
            // 一次选择只做一次原子写入；不能颠倒页序，也不让某一页单独保存成功。
            guard !marks.isEmpty else { return }
            saveSelection(marks)
            pdfView?.clearSelection()
        }, for: .touchUpInside)
        NotificationCenter.default.addObserver(container, selector: #selector(PDFContainerView.updateMarkButton),
                                               name: .PDFViewSelectionChanged, object: pdfView)
        container.onLayout = { [weak coordinator] in
            coordinator?.layoutAndNavigate()
        }
        coordinator.applyHighlight(highlight, color: theme.highlightUIColor)
        return container
    }

    func updateUIView(_ container: PDFContainerView, context: Context) {
        let pdfView = container.pdfView
        let coordinator = context.coordinator
        coordinator.pageIndex = $pageIndex
        if container.backgroundColor != theme.backgroundUIColor {
            container.backgroundColor = theme.backgroundUIColor
            pdfView.backgroundColor = theme.backgroundUIColor
        }
        coordinator.horizontalMargin = horizontalMargin
        coordinator.layoutAndNavigate()
        coordinator.applyMarks(highlights)
        coordinator.applyHighlight(highlight, color: theme.highlightUIColor)
    }

    @MainActor
    final class Coordinator: NSObject {
        var pageIndex: Binding<Int>
        private weak var pdfView: PDFView?
        var horizontalMargin: CGFloat = 0
        private var lastPageIndex: Int?
        private var lastHighlightKey: String?
        private var appliedAnnotations: [PDFAnnotation] = []
        private var marks: [ReaderHighlight] = []
        private var markAnnotations: [PDFAnnotation] = []

        func applyMarks(_ items: [ReaderHighlight]) {
            guard items != marks, let document = pdfView?.document else { return }
            for annotation in markAnnotations { annotation.page?.removeAnnotation(annotation) }
            markAnnotations.removeAll()
            marks = items
            for item in items {
                guard case let .pdf(index, lines) = item.location, (0..<document.pageCount).contains(index),
                      let page = document.page(at: index) else { continue }
                for line in lines {
                    let mark = PDFAnnotation(bounds: line, forType: .highlight, withProperties: nil)
                    mark.color = .systemYellow.withAlphaComponent(0.45)
                    mark.shouldPrint = false
                    page.addAnnotation(mark)
                    markAnnotations.append(mark)
                }
            }
        }

        init(pageIndex: Binding<Int>) {
            self.pageIndex = pageIndex
            super.init()
        }

        func attach(_ pdfView: PDFView) {
            self.pdfView = pdfView
            NotificationCenter.default.addObserver(
                self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView
            )
        }

        @objc nonisolated private func pageChanged() {
            Task { @MainActor [weak self] in self?.syncPageIndex() }
        }

        // PDFKit 在零尺寸时也接受跳页，但首次缩放会重置可见页；只在布局完成后定位。
        func layoutAndNavigate() {
            guard let pdfView, pdfView.bounds.width > 1, pdfView.bounds.height > 1,
                  let document = pdfView.document, document.pageCount > 0 else { return }
            applyLayout(horizontalMargin: horizontalMargin)
            let target = pageIndex.wrappedValue
            guard lastPageIndex != target else { return }
            pdfView.layoutIfNeeded()
            lastPageIndex = target
            go(to: target)
        }

        /// 上下留一点页间距；左右由阅读设置里的留白决定。
        private static let verticalBreakMargin: CGFloat = Spacing.xs

        /// 按当前视图尺寸把页面缩放到「刚好放进内容区域」。
        ///
        /// 只用 `pageBreakMargins` 控制左右留白，不再叠加 `contentInset`，
        /// 否则可用宽度会被扣两次，页面右侧被裁掉。
        private func applyLayout(horizontalMargin: CGFloat) {
            guard let pdfView, let document = pdfView.document, document.pageCount > 0 else { return }
            let side = max(horizontalMargin, 0)
            let insets = UIEdgeInsets(
                top: Self.verticalBreakMargin,
                left: side,
                bottom: Self.verticalBreakMargin,
                right: side
            )
            if pdfView.pageBreakMargins != insets {
                pdfView.pageBreakMargins = insets
            }

            guard let page = document.page(at: 0), pdfView.bounds.width > 1 else { return }
            let pageBounds = page.bounds(for: .cropBox)
            guard pageBounds.width > 0, pageBounds.height > 0 else { return }

            let availableWidth = pdfView.bounds.width - insets.left - insets.right
            let availableHeight = pdfView.bounds.height - insets.top - insets.bottom
            guard availableWidth > 1, availableHeight > 1 else { return }

            let scale = min(availableWidth / pageBounds.width, availableHeight / pageBounds.height)
            if abs(pdfView.scaleFactor - scale) > 0.002 {
                pdfView.autoScales = false
                pdfView.minScaleFactor = scale * 0.5
                pdfView.maxScaleFactor = scale * 4
                pdfView.scaleFactor = scale
            }
        }

        private func go(to index: Int) {
            guard let pdfView, let document = pdfView.document, document.pageCount > 0 else { return }
            let clamped = min(max(index, 0), document.pageCount - 1)
            if let currentPage = pdfView.currentPage,
               document.index(for: currentPage) == clamped {
                return
            }
            guard let page = document.page(at: clamped) else { return }
            pdfView.go(to: page)
        }

        func applyHighlight(_ highlight: PDFHighlight?, color: UIColor) {
            let key = highlight.map { "\($0.pageIndex)|\($0.text)" }
            guard key != lastHighlightKey else { return }
            lastHighlightKey = key

            for annotation in appliedAnnotations {
                annotation.page?.removeAnnotation(annotation)
            }
            appliedAnnotations.removeAll()

            guard let highlight,
                  let pdfView,
                  let document = pdfView.document,
                  highlight.pageIndex >= 0,
                  highlight.pageIndex < document.pageCount,
                  let page = document.page(at: highlight.pageIndex),
                  let pageText = page.string,
                  let range = PDFTextSearch.range(of: highlight.text, in: pageText),
                  let selection = page.selection(for: range) else { return }

            let bounds = selection.bounds(for: page)
            guard !bounds.isEmpty else { return }

            let annotation = PDFAnnotation(
                bounds: bounds.insetBy(dx: -2, dy: -1),
                forType: .highlight,
                withProperties: nil
            )
            annotation.color = color.withAlphaComponent(0.55)
            annotation.shouldDisplay = true
            annotation.shouldPrint = false
            page.addAnnotation(annotation)
            appliedAnnotations.append(annotation)
        }

        private func syncPageIndex() {
            guard let pdfView, let page = pdfView.currentPage, let document = pdfView.document else { return }
            let index = document.index(for: page)
            // 旧通知不能覆盖 SwiftUI 刚刚请求、尚未送到 PDFKit 的新位置。
            guard lastPageIndex == pageIndex.wrappedValue, index != lastPageIndex,
                  index < document.pageCount else { return }
            lastPageIndex = index
            pageIndex.wrappedValue = index
        }
    }
}

private extension PDFContainerView {
    @objc func updateMarkButton() {
        markButton.isHidden = pdfView.currentSelection?.string?.isEmpty != false
    }
}

/// PDF 文本定位：忽略空白差异，把句子文本映射回页面字符区间。
enum PDFTextSearch {
    static func range(of needle: String, in haystack: String) -> NSRange? {
        let needleCharacters = needle.filter { !$0.isWhitespace }
        guard let firstNeedle = needleCharacters.first else { return nil }

        var matchStart: String.Index?
        var needleIndex = needleCharacters.startIndex
        var index = haystack.startIndex

        while index < haystack.endIndex {
            let character = haystack[index]

            if character.isWhitespace {
                index = haystack.index(after: index)
                continue
            }

            if character == needleCharacters[needleIndex] {
                if matchStart == nil { matchStart = index }
                let nextNeedle = needleCharacters.index(after: needleIndex)
                if nextNeedle == needleCharacters.endIndex {
                    return NSRange(matchStart!..<haystack.index(after: index), in: haystack)
                }
                needleIndex = nextNeedle
            } else {
                // 从当前字符重新尝试匹配。
                if character == firstNeedle {
                    matchStart = index
                    needleIndex = needleCharacters.index(after: needleCharacters.startIndex)
                } else {
                    matchStart = nil
                    needleIndex = needleCharacters.startIndex
                }
            }
            index = haystack.index(after: index)
        }
        return nil
    }
}
