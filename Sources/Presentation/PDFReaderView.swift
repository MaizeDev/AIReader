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
struct PDFReaderView: UIViewRepresentable {
    let url: URL
    @Binding var pageIndex: Int
    let highlight: PDFHighlight?
    let theme: ReaderTheme

    func makeCoordinator() -> Coordinator {
        Coordinator(pageIndex: $pageIndex)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = UIEdgeInsets(
            top: Spacing.sm,
            left: 0,
            bottom: Spacing.sm,
            right: 0
        )
        pdfView.backgroundColor = theme.backgroundUIColor
        pdfView.document = PDFDocument(url: url)

        let coordinator = context.coordinator
        coordinator.attach(pdfView)
        coordinator.go(to: pageIndex)
        coordinator.applyHighlight(highlight, color: theme.highlightUIColor)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        let coordinator = context.coordinator
        coordinator.pageIndex = $pageIndex
        if pdfView.backgroundColor != theme.backgroundUIColor {
            pdfView.backgroundColor = theme.backgroundUIColor
        }
        coordinator.go(to: pageIndex)
        coordinator.applyHighlight(highlight, color: theme.highlightUIColor)
    }

    @MainActor
    final class Coordinator: NSObject {
        var pageIndex: Binding<Int>
        private weak var pdfView: PDFView?
        private var pageObserver: NSObjectProtocol?
        private var lastHighlightKey: String?
        private var appliedAnnotations: [PDFAnnotation] = []

        init(pageIndex: Binding<Int>) {
            self.pageIndex = pageIndex
            super.init()
        }

        func attach(_ pdfView: PDFView) {
            self.pdfView = pdfView
            pageObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncPageIndex()
                }
            }
        }

        func go(to index: Int) {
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
            guard index != pageIndex.wrappedValue else { return }
            pageIndex.wrappedValue = index
        }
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
