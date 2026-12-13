import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 排序、格式筛选、手动排序与可见书籍。
extension LibraryView {
    var sortOrder: LibrarySortOrder {
        LibrarySortOrder(rawValue: sortOrderRaw) ?? .recentlyRead
    }

    var formatFilter: LibraryFormatFilter {
        LibraryFormatFilter(rawValue: formatFilterRaw) ?? .all
    }

    /// 排序与格式筛选，状态持久化在 AppStorage 里。
    var libraryOptionsMenu: some View {
        Menu {
            Button("选择", systemImage: "checkmark.circle") {
                reorderDropTarget = nil
                isSelecting = true
            }
            .disabled(visibleBooks.isEmpty || importProgress != nil)
            Divider()

            Picker("排序方式", selection: $sortOrderRaw) {
                ForEach(LibrarySortOrder.allCases) { order in
                    Label(order.title, systemImage: order.systemImage).tag(order.rawValue)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Picker("只看格式", selection: $formatFilterRaw) {
                ForEach(LibraryFormatFilter.allCases) { filter in
                    Text(filter.title).tag(filter.rawValue)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Button {
                isShowingStorage = true
            } label: {
                Label("存储与缓存", systemImage: "internaldrive")
            }
        } label: {
            Label("更多选项", systemImage: "ellipsis")
        }
        .accessibilityHint("选择书籍、调整排序与格式筛选，或查看存储占用")
    }

    /// 仅在手动排序下接受拖拽，其它情况返回 false 让系统不显示放置提示。
    var canReorderBooks: Bool {
        sortOrder == .manual && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func handleReorder(draggedID: String?, before target: Book) -> Bool {
        guard canReorderBooks,
              let draggedID,
              let draggedUUID = UUID(uuidString: draggedID),
              draggedUUID != target.id else { return false }
        var ids = visibleBooks.map(\.id)
        guard let fromIndex = ids.firstIndex(of: draggedUUID),
              let toIndex = ids.firstIndex(of: target.id) else { return false }
        ids.remove(at: fromIndex)
        ids.insert(draggedUUID, at: toIndex)
        _ = LibraryFiltering.applyingManualOrder(books, orderedIDs: ids)
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
            return false
        }
    }

    var visibleBooks: [Book] {
        LibraryFiltering.apply(
            books: books,
            searchText: searchText,
            formatFilter: formatFilter,
            sortOrder: sortOrder,
            groupFilter: .all
        )
    }
}
