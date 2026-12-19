import SwiftUI
import UIKit

struct ReaderTextPage: UIViewRepresentable {
    let text: NSAttributedString
    let onHighlight: (NSRange, String) -> Void

    final class Coordinator: NSObject, UITextViewDelegate {
        var onHighlight: ((NSRange, String) -> Void)?

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.location >= 0, range.length > 0,
                  range.location <= textView.textStorage.length - range.length else { return nil }
            let page = textView.textStorage.string
            let saveSelection = onHighlight
            let action = UIAction(title: "高亮", image: UIImage(systemName: "highlighter")) { [weak textView] _ in
                guard let textView, textView.selectedRange == range, textView.textStorage.string == page else { return }
                saveSelection?(range, (page as NSString).substring(with: range))
                textView.selectedTextRange = nil
            }
            return UIMenu(children: [action] + suggestedActions)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // 禁用滚动后 UITextView 的固有宽度可能是一整段。始终采用分页时的可用矩形。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.contentInsetAdjustmentBehavior = .never
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.onHighlight = onHighlight
        if !view.attributedText.isEqual(to: text) { view.attributedText = text }
    }
}

extension BookReaderView {
    func pageText(_ page: ReaderPagination.Page, layout: ReaderPagination.Layout) -> NSAttributedString {
        page.attributedText(in: index, layout: layout, theme: theme, highlights: highlights,
                            active: playbackController.activeSentenceID)
    }
}

extension ReaderPagination.Page {
    @MainActor
    func attributedText(in index: DocumentIndex, layout: ReaderPagination.Layout, theme: ReaderTheme,
                        highlights: [ReaderHighlight] = [], active: UUID? = nil) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let activeParagraph = active.flatMap { index.location(of: $0)?.paragraphIndex }
        let chapterInfo = index.document?.chapters[chapter]
        for id in start.paragraph...end.paragraph {
            let heading = chapterInfo.map { ReaderPagination.isHeading(id, chapter: $0, index: index) } ?? false
            let paragraph = index.paragraphs[id]
            let text = paragraph.originalText as NSString
            let range = self.range(in: id, length: text.length)
            let segment = NSMutableAttributedString(
                string: text.substring(with: range) + (id == end.paragraph ? "" : "\n"),
                attributes: [.font: heading ? layout.headingFont : layout.font, .foregroundColor: theme.foregroundUIColor,
                             .paragraphStyle: layout.style(continuation: range.location != 0, heading: heading)]
            )
            for mark in highlights {
                guard case .text(let span) = mark.location,
                      (span.lowerBound.paragraph...span.upperBound.paragraph).contains(id) else { continue }
                let lower = id == span.lowerBound.paragraph ? max(range.location, span.lowerBound.offset) : range.location
                let upper = id == span.upperBound.paragraph ? min(NSMaxRange(range), span.upperBound.offset) : NSMaxRange(range)
                if upper > lower {
                    segment.addAttribute(.backgroundColor, value: UIColor.systemYellow.withAlphaComponent(0.4),
                                         range: NSRange(location: lower - range.location, length: upper - lower))
                }
            }
            if id == activeParagraph, let sentence = paragraph.sentences.first(where: { $0.id == active }) {
                let highlight = NSIntersectionRange(range, NSRange(location: sentence.sourceUTF16Offset,
                                                                   length: sentence.sourceUTF16Length))
                if highlight.length > 0 {
                    segment.addAttribute(.backgroundColor, value: theme.highlightUIColor,
                                         range: NSRange(location: highlight.location - range.location, length: highlight.length))
                }
            }
            result.append(segment)
        }
        return result
    }
}
