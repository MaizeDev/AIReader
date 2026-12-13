import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// TXT 正文的朗读高亮。
extension BookReaderView {
    func attributedText(for paragraph: Paragraph) -> AttributedString {
        var attributedText = AttributedString(paragraph.originalText)
        guard let activeSentenceID = playbackController.activeSentenceID,
              let sentence = paragraph.sentences.first(where: { $0.id == activeSentenceID }),
              let sourceRange = Range(
                NSRange(location: sentence.sourceUTF16Offset, length: sentence.sourceUTF16Length),
                in: paragraph.originalText
              ),
              let attributedRange = Range(sourceRange, in: attributedText) else {
            return attributedText
        }
        attributedText[attributedRange].backgroundColor = theme.highlightUIColor
        return attributedText
    }
}
