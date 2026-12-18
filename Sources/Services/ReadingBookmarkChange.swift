import Foundation
import SwiftData

enum ReadingBookmarkChange {
    case add(title: String, locator: String?, position: Int?)
    case remove(id: UUID)

    /// 只操作独立上下文中的记录，避免失败的改动出现在阅读页或被其他保存带入数据库。
    @MainActor
    func commit(bookID: UUID, in shared: ModelContext,
                save: (ModelContext) throws -> Void = { try $0.save() }) throws {
        let context = ModelContext(shared.container)
        let request = FetchDescriptor<ReadingBookmark>(predicate: #Predicate { $0.bookID == bookID })
        let bookmarks = try context.fetch(request)
        switch self {
        case let .add(title, locator, position):
            guard !bookmarks.contains(where: { $0.positionIndex == position && $0.sourceLocator == locator }) else { return }
            context.insert(ReadingBookmark(bookID: bookID, title: title, sourceLocator: locator, positionIndex: position))
        case .remove(let id):
            guard let row = bookmarks.first(where: { $0.id == id }) else { return }
            context.delete(row)
        }
        do {
            try save(context)
        } catch {
            context.rollback()
            throw error
        }
    }
}
