import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum ShelfLayout: String {
    case grid, list
}

struct LibraryView: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var typeSize
    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var playbackController: ReadingPlaybackController
    @Query(sort: \Book.importedAt, order: .reverse) var books: [Book]
    @Query(sort: \ShelfGroup.sortIndex) var groups: [ShelfGroup]
    @State var isSelecting = false
    @State var selectionIDs: Set<UUID> = []
    @State var pendingRemoval: [Book] = []
    @State var removalCleanup: LibraryRemovalCleanup.Status = .complete
    @State var isCreatingSelectionGroup = false
    @State var selectionGroupName = ""
    @State var isImporting = false
    @State var importError: String?
    @State var selectedBook: Book?
    @Namespace var bookTransition
    @State var searchText = ""
    @State var duplicateMessage: String?
    /// 当前有拖拽悬停在其上的书，用于给出轻量的放置反馈。
    @State var reorderDropTarget: UUID?
    @State var isShowingStorage = false
    /// 多选导入的进度（已完成, 总数）；nil 表示当前没有导入。
    @State var importProgress: (completed: Int, total: Int)?
    /// 多选导入的结果清单；非 nil 时弹出报告页。
    @State var importReport: ImportReport?
    @AppStorage("library.sortOrder") var sortOrderRaw = LibrarySortOrder.recentlyRead.rawValue
    @AppStorage("library.layout") var layout: ShelfLayout = .grid
    // 格式入口隐藏时不恢复旧偏好，避免部分书籍无法找回。
    @State var formatFilter: LibraryFormatFilter = .all
    @Query var readingProgress: [ReadingProgress]

    let columns = [
        GridItem(
            .adaptive(minimum: Spacing.gridMinimumItemWidth, maximum: 220),
            spacing: Spacing.gridColumn,
            alignment: .top
        ),
    ]

    var body: some View {
        NavigationStack {
            withNavigation(withDialogs(withAlerts(shelfContent)))
        }
        .tint(Palette.accent)
        // 标题栏收起时，避免书名和封面滚到系统时间下方。
        .overlay(alignment: .top) {
            if selectedBook == nil {
                Color.clear.frame(height: 0)
                    .background(Palette.canvas, ignoresSafeAreaEdges: .top)
                    .allowsHitTesting(false)
            }
        }
    }
}
