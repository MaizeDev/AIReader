import SwiftUI
import UIKit

struct ReaderTextPage: UIViewRepresentable {
    let text: NSAttributedString

    // 禁用滚动后 UITextView 的固有宽度可能是一整段。始终采用分页时的可用矩形。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.contentInsetAdjustmentBehavior = .never
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if !view.attributedText.isEqual(to: text) { view.attributedText = text }
    }
}

extension BookReaderView {
    func pageText(_ page: ReaderPagination.Page, layout: ReaderPagination.Layout) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let active = playbackController.activeSentenceID
        let activeParagraph = active.flatMap { index.location(of: $0)?.paragraphIndex }
        for id in page.start.paragraph...page.end.paragraph {
            let paragraph = index.paragraphs[id]
            let text = paragraph.originalText as NSString
            let range = page.range(in: id, length: text.length)
            let segment = NSMutableAttributedString(
                string: text.substring(with: range) + (id == page.end.paragraph ? "" : "\n"),
                attributes: [.font: layout.font, .foregroundColor: theme.foregroundUIColor,
                             .paragraphStyle: layout.style(continuation: range.location != 0)]
            )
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
