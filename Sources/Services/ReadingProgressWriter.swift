import Foundation
import SwiftData

@MainActor
struct ReadingProgressWriter {
    var pending: ProgressCheckpoint?
    private(set) var progress: ReadingProgress?
    private(set) var errorMessage: String?
    private var target: (bookID: UUID, context: ModelContext)?

    mutating func prepare(bookID: UUID, in shared: ModelContext) {
        if let target {
            if target.bookID == bookID, target.context.container === shared.container { return }
            self = Self()
        }
        let context = ModelContext(shared.container)
        context.autosaveEnabled = false
        target = (bookID, context)
        do {
            progress = try Self.load(bookID: bookID, in: context)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func load(bookID: UUID, in context: ModelContext) throws -> ReadingProgress {
        let request = FetchDescriptor<ReadingProgress>(predicate: #Predicate { $0.bookID == bookID })
        if let existing = try context.fetch(request).first { return existing }
        let row = ReadingProgress(bookID: bookID)
        context.insert(row)
        return row
    }

    /// 定时、转入后台和离页共用。失败的改动只留在本书的上下文，下一次刷新可直接重试。
    mutating func flush(save: (ModelContext) throws -> Void = { try $0.save() }) {
        guard let checkpoint = pending, let (bookID, context) = target else { return }
        do {
            let progress = try progress ?? Self.load(bookID: bookID, in: context)
            self.progress = progress
            if let chapterID = checkpoint.chapterID { progress.chapterID = chapterID }
            if let sentenceID = checkpoint.sentenceID { progress.sentenceID = sentenceID }
            if let sourceLocator = checkpoint.sourceLocator { progress.sourceLocator = sourceLocator }
            if let txtParagraphIndex = checkpoint.txtParagraphIndex { progress.txtParagraphIndex = txtParagraphIndex }
            if let pdfPageIndex = checkpoint.pdfPageIndex { progress.pdfPageIndex = pdfPageIndex }
            progress.updatedAt = .now
            try save(context)
            pending = nil
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
