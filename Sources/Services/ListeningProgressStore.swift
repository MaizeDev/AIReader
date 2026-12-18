import Foundation
import SwiftData

/// 由应用级播放器持有。每次换书重新读取，阅读页退出不会中断记录。
@MainActor
final class ListeningProgressStore {
    static let failureMessage = "听书进度暂时无法保存。"
    private var currentBookID: UUID?
    private var context: ModelContext?
    private var position: ListeningProgress?

    func record(_ sentence: Sentence, for book: Book) throws {
        guard let container = book.modelContext?.container else { return }
        let bookID = book.id
        if currentBookID != bookID || context?.container !== container {
            let writer = ModelContext(container)
            let request = FetchDescriptor<ListeningProgress>(predicate: #Predicate { $0.bookID == bookID })
            let existing = try writer.fetch(request).first
            currentBookID = bookID
            context = writer
            position = existing
        }
        guard let context else { return }
        if let position {
            position.sentenceID = sentence.id
            position.sourceLocator = sentence.sourceLocator
            position.sourceUTF16Offset = sentence.sourceUTF16Offset
        } else {
            let row = ListeningProgress(bookID: bookID, sentence: sentence)
            context.insert(row)
            position = row
        }
        try context.save()
    }
}
