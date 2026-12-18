import Foundation
import SwiftData

@Model
final class ListeningProgress {
    @Attribute(.unique) var bookID: UUID
    var sentenceID: UUID
    var sourceLocator: String
    var sourceUTF16Offset: Int

    init(bookID: UUID, sentence: Sentence) {
        self.bookID = bookID
        sentenceID = sentence.id
        sourceLocator = sentence.sourceLocator
        sourceUTF16Offset = sentence.sourceUTF16Offset
    }
}

extension ListeningProgress {
    func resumeID(in index: DocumentIndex) -> UUID? {
        guard index.document?.bookID == bookID else { return nil }
        if index.location(of: sentenceID) != nil { return sentenceID }
        return index.sentences.first {
            $0.sourceLocator == sourceLocator && $0.sourceUTF16Offset == sourceUTF16Offset
        }?.id
    }
}
