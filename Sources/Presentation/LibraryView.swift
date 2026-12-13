import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var playbackController: ReadingPlaybackController
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @Query private var allProgress: [ReadingProgress]
    @Query private var allBookmarks: [ReadingBookmark]
    @Query(sort: \ShelfGroup.sortIndex) private var groups: [ShelfGroup]
    @State private var isImporting = false
    @State private var importError: String?
    @State private var pendingBookRemoval: Book?
    @State private var selectedBook: Book?
    @State private var isShowingPlaybackDetail = false
    @State private var searchText = ""
    @State private var duplicateMessage: String?
    /// 当前有拖拽悬停在其上的书，用于给出轻量的放置反馈。
    @State private var reorderDropTarget: UUID?
    @State private var isNamingGroup = false
    @State private var newGroupName = ""
    @State private var pendingGroupDeletion: ShelfGroup?
    @State private var isShowingStorage = false
    /// 多选导入的进度（已完成, 总数）；nil 表示当前没有导入。
    @State private var importProgress: (completed: Int, total: Int)?
    /// 多选导入的结果清单；非 nil 时弹出报告页。
    @State private var importReport: ImportReport?
    /// 当前有分组被拖到其上的 chip，用于轻量高亮。
    @State private var groupDropTarget: UUID?
    /// 正在改名的分组；非 nil 时弹出改名输入框。
    @State private var groupBeingRenamed: ShelfGroup?
    @AppStorage("library.sortOrder") private var sortOrderRaw = LibrarySortOrder.recentlyRead.rawValue
    @AppStorage("library.formatFilter") private var formatFilterRaw = LibraryFormatFilter.all.rawValue
    /// 当前分组筛选。"all" / "ungrouped" / 分组 UUID。
    @AppStorage("library.groupFilter") private var groupFilterRaw = LibraryGroupFilter.all.rawValue

    private let importService = BookImportService()
    private let columns = [
        GridItem(
            .adaptive(minimum: Spacing.gridMinimumItemWidth, maximum: 220),
            spacing: Spacing.gridColumn,
            alignment: .top
        ),
    ]

    var body: some View {
        NavigationStack {
            Group {
                if books.isEmpty {
                    emptyLibrary
                } else {
                    bookshelf
                }
            }
            .background(Palette.canvas.ignoresSafeArea())
            .overlay(alignment: .bottom) {
                if let importProgress {
                    importProgressBanner(importProgress)
                        .padding(.bottom, Spacing.lg)
                }
            }
            .navigationTitle("书架")
            .searchable(text: $searchText, prompt: "搜索书名或作者")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入书籍", systemImage: "plus")
                    }
                    .tint(Palette.accent)
                    .accessibilityHint("从文件中选择 EPUB、PDF 或 TXT")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    libraryOptionsMenu
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.epub, .pdf, .plainText],
                allowsMultipleSelection: true,
                onCompletion: handleImport
            )
            .alert("操作失败", isPresented: importErrorPresented) {
                Button("好", role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "请稍后重试。")
            }
            .alert("这本书已经在书架上了", isPresented: duplicateMessagePresented) {
                Button("好", role: .cancel) { duplicateMessage = nil }
            } message: {
                Text(duplicateMessage ?? "")
            }
            .alert("新建分组", isPresented: $isNamingGroup) {
                TextField("分组名称", text: $newGroupName)
                Button("创建") { createGroup() }
                Button("取消", role: .cancel) { newGroupName = "" }
            } message: {
                Text("分组只影响书架显示，不影响阅读数据。")
            }
            .alert("重命名分组", isPresented: renamePresented) {
                TextField("分组名称", text: $newGroupName)
                Button("保存") { applyGroupRename() }
                Button("取消", role: .cancel) {
                    groupBeingRenamed = nil
                    newGroupName = ""
                }
            }
            .confirmationDialog("删除这个分组？", isPresented: groupDeletionPresented, titleVisibility: .visible) {
                Button("删除分组", role: .destructive) {
                    if let pendingGroupDeletion { deleteGroup(pendingGroupDeletion) }
                }
                Button("取消", role: .cancel) { pendingGroupDeletion = nil }
            } message: {
                Text(groupDeletionMessage)
            }
            .confirmationDialog("移除这本书？", isPresented: removalConfirmationPresented, titleVisibility: .visible) {
                Button("移除书籍及其阅读数据", role: .destructive) {
                    if let pendingBookRemoval { removeBook(pendingBookRemoval) }
                }
                Button("取消", role: .cancel) { pendingBookRemoval = nil }
            } message: {
                Text("书籍文件、阅读进度和书签都会从此设备移除。")
            }
            .navigationDestination(item: $selectedBook) { book in
                BookDetailView(book: book)
            }
            .sheet(isPresented: $isShowingStorage) {
                StorageSettingsView()
            }
            .sheet(isPresented: $isShowingPlaybackDetail) {
                if let book = playbackController.activeBook {
                    PlaybackDetailView(
                        controller: playbackController,
                        book: book,
                        index: playbackController.documentIndex,
                        sentences: playbackController.sentences,
                        startingSentenceID: playbackController.activeSentenceID,
                        onStartPlayback: { sentenceID in
                            playbackController.startPlayback(
                                book: book,
                                index: playbackController.documentIndex,
                                theme: playbackController.readerTheme,
                                startingAt: sentenceID
                            )
                        }
                    )
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                globalPlayerBar
            }
            .sheet(isPresented: importReportPresented) {
                if let importReport {
                    ImportReportView(report: importReport)
                }
            }
            .task {
                openDebugReaderIfRequested()
                openDebugStorageIfRequested()
                openDebugImportReportIfRequested()
            }
        }
        .tint(Palette.accent)
    }

    @ViewBuilder
    private var globalPlayerBar: some View {
        if !playbackController.isReaderVisible,
           let book = playbackController.activeBook,
           !playbackController.sentences.isEmpty {
            ReadingPlayerBar(
                controller: playbackController,
                book: book,
                theme: playbackController.readerTheme,
                sentences: playbackController.sentences,
                startingSentenceID: playbackController.activeSentenceID,
                chapterTitle: playbackController.activeSentenceID.flatMap {
                    playbackController.documentIndex.chapterTitle(for: $0)
                },
                onOpenDetail: { isShowingPlaybackDetail = true },
                onStartPlayback: { sentenceID in
                    playbackController.startPlayback(
                        book: book,
                        index: playbackController.documentIndex,
                        theme: playbackController.readerTheme,
                        startingAt: sentenceID
                    )
                }
            )
            .padding(.horizontal, Spacing.playerHorizontal)
            .padding(.top, Spacing.xxs)
            .padding(.bottom, Spacing.playerBottom)
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "book.closed")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Palette.accent)
                .padding(.bottom, 24)
            Text("给自己留一页安静")
                .font(.system(.title2, design: .serif, weight: .medium))
                .foregroundStyle(Palette.ink)
                .padding(.bottom, 9)
            Text("导入 EPUB、PDF 或 TXT，\n从上次停下的地方继续读。")
                .font(.body)
                .foregroundStyle(Palette.secondaryInk)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
                .padding(.bottom, 28)
            Button {
                isImporting = true
            } label: {
                Label("导入一本书", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accent)
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }

    private var bookshelf: some View {
        Group {
            if visibleBooks.isEmpty {
                libraryEmptyResult
            } else {
                ScrollView {
                    groupChips
                        .padding(.horizontal, Spacing.screenMargin)
                        .padding(.top, Spacing.sm)

                    LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.gridRow) {
                        ForEach(visibleBooks) { book in
                            Button {
                                selectedBook = book
                            } label: {
                                BookShelfItem(book: book)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(
                                "\(book.displayTitle)，\(book.format.displayName)"
                                    + (book.displayAuthor.isEmpty ? "" : "，\(book.displayAuthor)")
                            )
                            .contextMenu {
                                if !groups.isEmpty {
                                    Section("移入分组") {
                                        ForEach(groups) { group in
                                            Button(group.name, systemImage: book.groupID == group.id ? "checkmark" : "books.vertical") {
                                                assign(book, to: group.id)
                                            }
                                        }
                                        Button("未分类", systemImage: book.groupID == nil ? "checkmark" : "tray") {
                                            assign(book, to: nil)
                                        }
                                    }
                                }
                                Button("移除书籍", systemImage: "trash", role: .destructive) {
                                    pendingBookRemoval = book
                                }
                            }
                            // 只有手动排序允许拖动；其它排序下顺序由规则决定，拖了也会被覆盖。
                            .draggable(book.id.uuidString) {
                                BookCoverArtwork(book: book, compact: true)
                                    .frame(width: 96)
                            }
                            .dropDestination(for: String.self) { items, _ in
                                handleReorder(draggedID: items.first, before: book)
                            } isTargeted: { isTargeted in
                                reorderDropTarget = isTargeted ? book.id : nil
                            }
                            .scaleEffect(reorderDropTarget == book.id ? 1.04 : 1)
                        }
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.md)
                    .padding(.bottom, Spacing.xl + Spacing.xs)
                }
            }
        }
    }

    /// 分组筛选条：全部 / 未分类 / 各分组 + 新建入口。
    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.xs) {
                groupChip(
                    title: "全部",
                    systemImage: "square.grid.2x2",
                    isSelected: groupFilter == .all
                ) { groupFilterRaw = LibraryGroupFilter.all.rawValue }

                if !groups.isEmpty {
                    groupChip(
                        title: "未分类",
                        systemImage: "tray",
                        isSelected: groupFilter == .ungrouped
                    ) { groupFilterRaw = LibraryGroupFilter.ungrouped.rawValue }
                }

                ForEach(ShelfGroupRules.sorted(groups)) { group in
                    groupChip(
                        title: group.name,
                        systemImage: "books.vertical",
                        isSelected: groupFilter == .group(group.id)
                    ) { groupFilterRaw = LibraryGroupFilter.group(group.id).rawValue }
                    .draggable(group.id.uuidString) {
                        Label(group.name, systemImage: "books.vertical")
                            .font(.subheadline)
                            .padding(.horizontal, Spacing.sm)
                            .padding(.vertical, Spacing.xs)
                    }
                    .dropDestination(for: String.self) { items, _ in
                        guard let raw = items.first, let movedID = UUID(uuidString: raw) else { return false }
                        return moveGroup(movedID, before: group.id)
                    } isTargeted: { isTargeted in
                        groupDropTarget = isTargeted ? group.id : nil
                    }
                    .scaleEffect(groupDropTarget == group.id ? 1.06 : 1)
                    .contextMenu {
                        Button("重命名分组", systemImage: "pencil") {
                            renameGroup(group)
                        }
                        if groups.count > 1 {
                            Menu("调整顺序", systemImage: "arrow.up.arrow.down") {
                                Button("最前", systemImage: "arrow.up.to.line") {
                                    reorderGroup(group, to: .front)
                                }
                                Button("最后", systemImage: "arrow.down.to.line") {
                                    reorderGroup(group, to: .back)
                                }
                            }
                        }
                        Button("删除分组", systemImage: "trash", role: .destructive) {
                            pendingGroupDeletion = group
                        }
                    }
                }

                Button {
                    newGroupName = ""
                    isNamingGroup = true
                } label: {
                    Label("新建分组", systemImage: "plus")
                        .font(.subheadline)
                        .labelStyle(.iconOnly)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
                .accessibilityLabel("新建分组")
            }
            .padding(.vertical, Spacing.xxs)
        }
        .scrollClipDisabled()
    }

    private func groupChip(
        title: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .lineLimit(1)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(isSelected ? Palette.accent : Palette.secondaryInk)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var groupFilter: LibraryGroupFilter {
        LibraryGroupFilter.decode(groupFilterRaw, knownGroupIDs: Set(groups.map(\.id)))
    }

    private func assign(_ book: Book, to groupID: UUID?) {
        book.groupID = groupID
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
    }

    private func renameGroup(_ group: ShelfGroup) {
        newGroupName = group.name
        groupBeingRenamed = group
    }

    private func applyGroupRename() {
        guard let group = groupBeingRenamed else { return }
        let others = groups.filter { $0.id != group.id }.map(\.name)
        group.name = ShelfGroupRules.renamed(newGroupName, current: group.name, otherNames: others)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
        groupBeingRenamed = nil
        newGroupName = ""
    }

    private enum GroupMoveTarget { case front, back }

    private func reorderGroup(_ group: ShelfGroup, to target: GroupMoveTarget) {
        var ordered = ShelfGroupRules.sorted(groups).map(\.id)
        guard let fromIndex = ordered.firstIndex(of: group.id) else { return }
        ordered.remove(at: fromIndex)
        switch target {
        case .front: ordered.insert(group.id, at: 0)
        case .back: ordered.append(group.id)
        }
        applyGroupOrder(ordered)
    }

    /// 拖拽换序：把 `movedID` 放到 `targetID` 之前，然后整排重编号。
    private func moveGroup(_ movedID: UUID, before targetID: UUID) -> Bool {
        guard movedID != targetID else { return false }
        let ordered = ShelfGroupRules.sorted(groups).map(\.id)
        guard let newOrder = ShelfGroupRules.moving(ordered, moved: movedID, onto: targetID) else {
            return false
        }
        applyGroupOrder(newOrder)
        return true
    }

    /// 把新顺序写回连续的 `sortIndex` 并保存；失败回滚并提示。
    private func applyGroupOrder(_ ordered: [UUID]) {
        for (offset, id) in ordered.enumerated() {
            groups.first { $0.id == id }?.sortIndex = offset
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
    }

    private func createGroup() {
        let name = ShelfGroupRules.uniqueName(newGroupName, existing: groups.map(\.name))
        let group = ShelfGroup(
            name: name,
            sortIndex: ShelfGroupRules.nextSortIndex(for: groups)
        )
        modelContext.insert(group)
        do {
            try modelContext.save()
            groupFilterRaw = LibraryGroupFilter.group(group.id).rawValue
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
        newGroupName = ""
        isNamingGroup = false
    }

    /// 删除分组只删分组本身，书回到未分类；不删书、进度或书签。
    private func deleteGroup(_ group: ShelfGroup) {
        for book in books where book.groupID == group.id {
            book.groupID = nil
        }
        modelContext.delete(group)
        do {
            try modelContext.save()
            if groupFilter == .group(group.id) {
                groupFilterRaw = LibraryGroupFilter.all.rawValue
            }
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
        pendingGroupDeletion = nil
    }

    private var sortOrder: LibrarySortOrder {
        LibrarySortOrder(rawValue: sortOrderRaw) ?? .recentlyRead
    }

    private var formatFilter: LibraryFormatFilter {
        LibraryFormatFilter(rawValue: formatFilterRaw) ?? .all
    }

    /// 排序与格式筛选，状态持久化在 AppStorage 里。
    private var libraryOptionsMenu: some View {
        Menu {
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
            Label("排序与筛选", systemImage: "line.3.horizontal.decrease.circle")
        }
        .accessibilityHint("调整书架排序与格式筛选，或查看存储占用")
    }

    /// 仅在手动排序下接受拖拽，其它情况返回 false 让系统不显示放置提示。
    private var canReorderBooks: Bool {
        sortOrder == .manual && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func handleReorder(draggedID: String?, before target: Book) -> Bool {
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

    private var visibleBooks: [Book] {
        LibraryFiltering.apply(
            books: books,
            searchText: searchText,
            formatFilter: formatFilter,
            sortOrder: sortOrder,
            groupFilter: groupFilter
        )
    }

    private var libraryEmptyResult: some View {
        let state = LibraryEmptyState.resolve(
            hasBooks: !books.isEmpty,
            searchText: searchText,
            formatFilter: formatFilter,
            groupFilter: groupFilter
        )
        return ContentUnavailableView {
            Label(state.title, systemImage: state.symbol)
        } description: {
            Text(state.message)
        } actions: {
            if state.offersResetAction {
                Button("清除筛选并显示全部") {
                    formatFilterRaw = LibraryFormatFilter.all.rawValue
                    groupFilterRaw = LibraryGroupFilter.all.rawValue
                    searchText = ""
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
            }
        }
    }

    private var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private var renamePresented: Binding<Bool> {
        Binding(
            get: { groupBeingRenamed != nil },
            set: { if !$0 { groupBeingRenamed = nil; newGroupName = "" } }
        )
    }

    private var groupDeletionPresented: Binding<Bool> {
        Binding(
            get: { pendingGroupDeletion != nil },
            set: { if !$0 { pendingGroupDeletion = nil } }
        )
    }

    private var groupDeletionMessage: String {
        guard let pendingGroupDeletion else { return "" }
        let count = ShelfGroupRules.bookCount(in: pendingGroupDeletion.id, books: books)
        guard count > 0 else { return "分组会消失，书和阅读进度都保留。" }
        return "分组里的 \(count) 本书会回到「未分类」，书和阅读进度都保留。"
    }

    private var removalConfirmationPresented: Binding<Bool> {
        Binding(
            get: { pendingBookRemoval != nil },
            set: { if !$0 { pendingBookRemoval = nil } }
        )
    }

    private func removeBook(_ book: Book) {
        if playbackController.activeBook?.id == book.id {
            playbackController.stop()
        }
        let bookFiles = [book.storedFileName, book.coverFileName].compactMap { $0 }
        do {
            for progress in allProgress where progress.bookID == book.id {
                modelContext.delete(progress)
            }
            for bookmark in allBookmarks where bookmark.bookID == book.id {
                modelContext.delete(bookmark)
            }
            ProcessingTaskStore(context: modelContext).deleteTasks(for: book.id)
            modelContext.delete(book)
            try modelContext.save()
            for fileName in bookFiles {
                BookStorage.deleteFile(named: fileName)
            }
            PublicationDocumentCacheService().remove(bookID: book.id)
            pendingBookRemoval = nil
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
    }

    /// 仅用于调试验证：`-AIReaderOpenReader` 直接进入第一本书的阅读页，
    /// 方便在没有 XCUITest 的情况下截图检查阅读页真实布局。
    private func openDebugReaderIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenReader"),
              selectedBook == nil,
              let firstBook = visibleBooks.first else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            selectedBook = firstBook
        }
        #endif
    }

    /// 仅用于调试验证：`-AIReaderOpenStorage` 直接打开存储与缓存页，方便截图。
    private func openDebugStorageIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenStorage") else { return }
        isShowingStorage = true
        #endif
    }

    /// 仅用于调试验证：`-AIReaderOpenImportReport` 打开导入结果页。
    /// 报告内容是造出来的样例，只为在没有 UI 自动化时检查排版，不代表真实导入结果。
    private func openDebugImportReportIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderOpenImportReport") else { return }
        var sample = ImportReport()
        sample.append(.imported(title: "橙皮之下"))
        sample.append(.imported(title: "长夜将尽"))
        sample.append(.duplicate(title: "旧书重导"))
        sample.append(.failed(fileName: "damaged.epub", reason: "文件已损坏，无法解析书籍内容。"))
        importReport = sample
        #endif
    }

    private var importReportPresented: Binding<Bool> {
        Binding(
            get: { importReport != nil },
            set: { if !$0 { importReport = nil } }
        )
    }

    private var duplicateMessagePresented: Binding<Bool> {
        Binding(
            get: { duplicateMessage != nil },
            set: { if !$0 { duplicateMessage = nil } }
        )
    }

    private func importProgressBanner(_ progress: (completed: Int, total: Int)) -> some View {
        HStack(spacing: Spacing.sm) {
            ProgressView(
                value: Double(progress.completed),
                total: Double(max(progress.total, 1))
            )
            .frame(width: 90)

            Text("正在导入 \(progress.completed)/\(progress.total)")
                .font(Typography.playerLabel)
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .background(Palette.canvas, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Palette.secondaryInk.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在导入第 \(progress.completed) 本，共 \(progress.total) 本")
    }

    /// 多选导入：逐个处理，单个文件失败不影响其余文件；结束后给出逐本结果。
    private func handleImport(_ result: Result<[URL], Error>) {
        Task { @MainActor in
            let urls: [URL]
            do {
                urls = try result.get()
            } catch {
                importError = error.localizedDescription
                return
            }
            guard !urls.isEmpty else { return }

            var report = ImportReport()
            var knownFingerprints = Set(books.compactMap(\.contentFingerprint))
            importProgress = (0, urls.count)

            for (offset, sourceURL) in urls.enumerated() {
                do {
                    let fingerprint = try? await importService.contentFingerprint(for: sourceURL)
                    if let fingerprint, knownFingerprints.contains(fingerprint) {
                        report.append(.duplicate(title: sourceURL.deletingPathExtension().lastPathComponent))
                    } else {
                        let metadata = try await importService.importBook(
                            from: sourceURL,
                            knownFingerprint: fingerprint
                        )
                        modelContext.insert(Book(
                            title: metadata.title,
                            author: metadata.author,
                            format: metadata.format,
                            storedFileName: metadata.storedFileName,
                            coverFileName: metadata.coverFileName,
                            pageCount: metadata.pageCount,
                            contentFingerprint: metadata.contentFingerprint
                        ))
                        if let storedFingerprint = metadata.contentFingerprint {
                            knownFingerprints.insert(storedFingerprint)
                        }
                        report.append(.imported(title: metadata.title))
                    }
                } catch {
                    // 单本失败不打断整批：其余文件继续导入，失败原因逐条上报。
                    report.append(.failed(
                        fileName: sourceURL.lastPathComponent,
                        reason: error.localizedDescription
                    ))
                }
                importProgress = (offset + 1, urls.count)
            }

            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                importError = error.localizedDescription
            }
            importProgress = nil

            if report.importedCount > 0 || report.failureCount > 0 || !report.isSingleOutcome {
                importReport = report
            } else if report.duplicateCount == 1 {
                duplicateMessage = "《\(report.duplicates[0])》已经在书架上，没有重复导入。"
            }
        }
    }
}

private struct BookShelfItem: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            BookCoverArtwork(book: book, compact: true)
                .shadow(color: .black.opacity(0.09), radius: 8, x: 2, y: 4)

            Text(book.displayTitle)
                .font(Typography.shelfTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !book.displayAuthor.isEmpty {
                Text(book.displayAuthor)
                    .font(Typography.shelfAuthor)
                    .foregroundStyle(Palette.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

private extension UTType {
    static let epub = UTType(filenameExtension: "epub") ?? .data
}

