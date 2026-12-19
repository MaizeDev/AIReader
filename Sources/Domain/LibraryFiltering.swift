import Foundation
import ReadiumShared

/// 书架排序方式。
enum LibrarySortOrder: String, CaseIterable, Identifiable {
    case manual
    case recentlyRead
    case recentlyImported
    case title
    case author

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: "手动排序"
        case .recentlyRead: "最近阅读"
        case .recentlyImported: "最近导入"
        case .title: "书名"
        case .author: "作者"
        }
    }

    var systemImage: String {
        switch self {
        case .manual: "hand.draw"
        case .recentlyRead: "clock"
        case .recentlyImported: "arrow.down.circle"
        case .title: "textformat.abc"
        case .author: "person"
        }
    }
}

/// 书架格式筛选。
enum LibraryFormatFilter: String, CaseIterable, Identifiable {
    case all
    case epub
    case pdf
    case txt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部"
        case .epub: "EPUB"
        case .pdf: "PDF"
        case .txt: "TXT"
        }
    }

    func matches(_ format: BookFormat) -> Bool {
        switch self {
        case .all: true
        case .epub: format == .epub
        case .pdf: format == .pdf
        case .txt: format == .txt
        }
    }
}

/// 书架分组筛选。
///
/// 与格式筛选并列：先按分组过滤，再按格式与搜索词过滤，最后排序。
enum LibraryGroupFilter: Equatable, Hashable {
    case all
    case ungrouped
    case group(UUID)

    /// 从「分组选择」持久化的字符串还原。空字符串、未知格式一律视为全部。
    static func decode(_ rawValue: String, knownGroupIDs: Set<UUID>) -> LibraryGroupFilter {
        switch rawValue {
        case "", "all":
            return .all
        case "ungrouped":
            return .ungrouped
        default:
            guard let id = UUID(uuidString: rawValue), knownGroupIDs.contains(id) else { return .all }
            return .group(id)
        }
    }

    /// 写入 `@AppStorage` 的稳定表示。
    var rawValue: String {
        switch self {
        case .all: "all"
        case .ungrouped: "ungrouped"
        case .group(let id): id.uuidString
        }
    }

    func matches(_ book: Book) -> Bool {
        switch self {
        case .all: true
        case .ungrouped: book.groupID == nil
        case .group(let id): book.groupID == id
        }
    }
}

/// 书架过滤与排序。
///
/// 抽成纯函数，便于单元测试，也避免把逻辑散落在 View 里。
enum LibraryFiltering {
    static func apply(
        books: [Book],
        searchText: String,
        formatFilter: LibraryFormatFilter,
        sortOrder: LibrarySortOrder,
        groupFilter: LibraryGroupFilter = .all
    ) -> [Book] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        let filtered = books.filter { book in
            guard groupFilter.matches(book) else { return false }
            guard formatFilter.matches(book.format) else { return false }
            guard !query.isEmpty else { return true }
            if book.title.localizedStandardContains(query) || book.author.localizedStandardContains(query) {
                return true
            }
            let display = book.displayMetadata
            return display.title.localizedStandardContains(query) || display.author.localizedStandardContains(query)
        }

        switch sortOrder {
        case .manual:
            // 手动顺序在前；没排过的书按导入时间接在后面，保证新书总能看到。
            let ordered = filtered
                .filter { $0.manualOrder != nil }
                .sorted { ($0.manualOrder ?? 0) < ($1.manualOrder ?? 0) }
            let unordered = filtered
                .filter { $0.manualOrder == nil }
                .sorted { $0.importedAt > $1.importedAt }
            return ordered + unordered
        case .recentlyRead:
            // 读过的书按最近打开时间排在前面；从未打开的书整体靠后，内部按导入时间排。
            let read = filtered
                .filter { $0.lastOpenedAt != nil }
                .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            let unread = filtered
                .filter { $0.lastOpenedAt == nil }
                .sorted { $0.importedAt > $1.importedAt }
            return read + unread
        case .recentlyImported:
            return filtered.sorted { $0.importedAt > $1.importedAt }
        case .title, .author:
            // 比较函数会反复访问同一本书。每次排序只为每本书做一次清洗，不缓存过期元数据。
            let keyed = filtered.map { book in
                (book: book, key: sortOrder == .title ? book.displayTitle : book.displayAuthor)
            }
            return keyed.sorted { lhs, rhs in
                if sortOrder == .author {
                    if lhs.key.isEmpty != rhs.key.isEmpty { return !lhs.key.isEmpty }
                    if lhs.key.isEmpty { return lhs.book.importedAt > rhs.book.importedAt }
                }
                return lhs.key.localizedStandardCompare(rhs.key) == .orderedAscending
            }.map(\.book)
        }
    }

    /// 拖拽结束后给整张书架重新编号。
    ///
    /// 只在「手动排序」下允许拖动，且拖动后所有书都拿到连续的手动序号，
    /// 避免新旧序号交叉导致顺序跳变。
    static func applyingManualOrder(_ books: [Book], orderedIDs: [UUID]) -> [Book] {
        let positions = Dictionary(uniqueKeysWithValues: orderedIDs.enumerated().map { ($0.element, $0.offset) })
        for book in books {
            book.manualOrder = positions[book.id]
        }
        return books
    }
}

/// 书架筛选结果为空时的说明，集中处理搜索、格式与分组筛选的组合状态。
enum LibraryEmptyState: Equatable {
    case noBooks
    case noSearchResults
    case noBooksInGroup
    case noBooksForFormat
    case noBooksMatchingFilters

    static func resolve(
        hasBooks: Bool,
        searchText: String,
        formatFilter: LibraryFormatFilter,
        groupFilter: LibraryGroupFilter
    ) -> LibraryEmptyState {
        guard hasBooks else { return .noBooks }
        let hasSearch = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasFormat = formatFilter != .all
        let hasGroup = groupFilter != .all

        if hasSearch, !hasFormat, !hasGroup { return .noSearchResults }
        if hasGroup, !hasSearch, !hasFormat { return .noBooksInGroup }
        if hasFormat, !hasSearch, !hasGroup { return .noBooksForFormat }
        return .noBooksMatchingFilters
    }

    var title: String {
        switch self {
        case .noBooks: "书架还是空的"
        case .noSearchResults: "没有找到相关书籍"
        case .noBooksInGroup: "这个分组还没有书"
        case .noBooksForFormat: "没有这种格式的书"
        case .noBooksMatchingFilters: "没有符合条件的书"
        }
    }

    var message: String {
        switch self {
        case .noBooks: "导入 EPUB、PDF 或 TXT 后，就可以在这里阅读。"
        case .noSearchResults: "试试其他书名或作者关键词。"
        case .noBooksInGroup: "可以把书移入这个分组，或切换到其他分组。"
        case .noBooksForFormat: "试试其他格式，或显示全部书籍。"
        case .noBooksMatchingFilters: "试试修改搜索关键词、格式或分组筛选。"
        }
    }

    var symbol: String {
        switch self {
        case .noBooks: "books.vertical"
        case .noSearchResults: "magnifyingglass"
        case .noBooksInGroup: "folder"
        case .noBooksForFormat: "doc"
        case .noBooksMatchingFilters: "line.3.horizontal.decrease.circle"
        }
    }

    var offersResetAction: Bool {
        self != .noBooks && self != .noSearchResults
    }
}

extension Book {
    func shelfProgress(_ progress: ReadingProgress?) -> String {
        guard let progress else { return "未读" }
        let fraction: Double
        switch format {
        case .pdf:
            let page = max(0, progress.pdfPageIndex) + 1
            guard let pageCount, pageCount > 0 else { return "第 \(page) 页" }
            fraction = Double(page) / Double(pageCount)
        case .epub:
            guard let json = progress.sourceLocator,
                  let locator = try? Locator(jsonString: json),
                  let total = locator.locations.totalProgression else { return "阅读中" }
            fraction = total
        case .txt:
            return "第 \(max(0, progress.txtParagraphIndex) + 1) 段"
        }
        return min(1, max(0, fraction)).formatted(.percent.precision(.fractionLength(0)))
    }
}
