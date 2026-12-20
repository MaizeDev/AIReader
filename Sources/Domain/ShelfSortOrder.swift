import Foundation

enum ShelfSortOrder: String, CaseIterable, Identifiable {
    case manual
    case recentlyImported
    case title
    case author

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: "手动排序"
        case .recentlyImported: "最近导入"
        case .title: "书名"
        case .author: "作者"
        }
    }

    var systemImage: String {
        switch self {
        case .manual: "hand.draw"
        case .recentlyImported: "arrow.down.circle"
        case .title: "textformat.abc"
        case .author: "person"
        }
    }

    func apply(to books: [Book]) -> [Book] {
        switch self {
        case .manual:
            let ordered = books.filter { $0.manualOrder != nil }
                .sorted { ($0.manualOrder ?? 0) < ($1.manualOrder ?? 0) }
            let unordered = books.filter { $0.manualOrder == nil }
                .sorted { $0.importedAt > $1.importedAt }
            return ordered + unordered
        case .recentlyImported:
            return books.sorted { $0.importedAt > $1.importedAt }
        case .title:
            return books.sorted {
                let result = $0.displayTitle.localizedStandardCompare($1.displayTitle)
                return result == .orderedSame ? $0.importedAt > $1.importedAt : result == .orderedAscending
            }
        case .author:
            return books.sorted {
                if $0.displayAuthor.isEmpty != $1.displayAuthor.isEmpty {
                    return !$0.displayAuthor.isEmpty
                }
                let result = $0.displayAuthor.localizedStandardCompare($1.displayAuthor)
                return result == .orderedSame ? $0.importedAt > $1.importedAt : result == .orderedAscending
            }
        }
    }
}

enum ShelfLayout: String, CaseIterable, Identifiable {
    case grid
    case list

    var id: String { rawValue }
}
