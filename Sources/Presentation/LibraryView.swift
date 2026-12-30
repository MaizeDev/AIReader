import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var bookTransition
    @State private var openingBook: Book?
    @State private var readingBook: Book?
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]

    @AppStorage("library.sortOrder") private var sortOrderRaw = ShelfSortOrder.recentlyImported.rawValue
    @AppStorage("library.layout") private var layout: ShelfLayout = .grid
    @State private var isSelecting = false
    @State private var selectionIDs: Set<UUID> = []
    @State private var singleRemoval: Book?
    @State private var pendingRemoval: [Book] = []
    @State private var isShowingStorage = false
    @State private var isImporting = false
    @State private var importProgress: (completed: Int, total: Int)?
    @State private var importReport: ImportReport?
    @State private var importError: String?
    @State private var errorTitle: String = "操作失败"
    /// 移除书籍后的短暂反馈文案，自动消失。
    @State private var removalNotice: String?

    private let columns = [
        GridItem(
            .adaptive(minimum: Spacing.gridMinimumItemWidth, maximum: 220),
            spacing: Spacing.gridColumn,
            alignment: .top
        )
    ]

    private var sortOrder: ShelfSortOrder {
        ShelfSortOrder(rawValue: sortOrderRaw) ?? .recentlyImported
    }

    private var visibleBooks: [Book] {
        sortOrder.apply(to: books)
    }

    private var selectedBooks: [Book] {
        visibleBooks.filter { selectionIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if books.isEmpty {
                    emptyShelf
                } else {
                    shelf
                        .task(id: openingBook?.id) {
                            guard let book = openingBook else { return }
                            // 快速轻点时，滚动容器可能在同一帧内完成按下和松开。
                            try? await Task.sleep(for: .milliseconds(120))
                            guard !Task.isCancelled else { return }
                            openingBook = nil
                            if !isSelecting { readingBook = book }
                        }
                        .onDisappear { openingBook = nil }
                }
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("书架")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbarVisibility(isSelecting ? .hidden : .automatic, for: .tabBar)
            .task {
                // 首次出现时重试上次未清理成功的未入库副本。
                BookImportCommitter().performPendingCleanup(in: modelContext)
            }
            .toolbar {
                if isSelecting {
                    selectionToolbar
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("添加书籍", systemImage: "plus") {
                            isImporting = true
                        }
                        .tint(Palette.accent)
                        .accessibilityHint("从文件中选择 EPUB、PDF 或 TXT")
                    }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) {
                        optionsMenu
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let importProgress {
                    ProgressView("正在导入 \(importProgress.completed)/\(importProgress.total)")
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(Palette.canvas, in: Capsule())
                        .shadow(color: Palette.coverShadow, radius: 12, x: 0, y: 4)
                        .padding(.bottom, Spacing.lg)
                } else if let removalNotice {
                    Text(removalNotice)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(Palette.canvas, in: Capsule())
                        .shadow(color: Palette.coverShadow, radius: 12, x: 0, y: 4)
                        .padding(.bottom, Spacing.lg)
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            .task(id: removalNotice) {
                guard removalNotice != nil else { return }
                try? await Task.sleep(for: .seconds(2.4))
                guard !Task.isCancelled else { return }
                removalNotice = nil
            }
            .navigationDestination(item: $readingBook) { book in
                if reduceMotion {
                    ReaderView(book: book)
                } else {
                    ReaderView(book: book)
                        .navigationTransition(.zoom(sourceID: book.id, in: bookTransition))
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.epub, .pdf, .plainText],
                allowsMultipleSelection: true,
                onCompletion: handleImport
            )
            .sheet(isPresented: reportPresented) {
                if let importReport {
                    ImportReportView(report: importReport)
                }
            }
            .sheet(isPresented: $isShowingStorage) {
                StorageUsageView()
            }
            .alert("移除书籍？", isPresented: singleRemovalPresented, presenting: singleRemoval) { book in
                Button("移除书籍", role: .destructive) { removeBooks([book]) }
                Button("取消", role: .cancel) {}
            } message: { book in
                Text("将从书架和本机移除《\(book.displayTitle)》及其封面，移除后无法从 App 恢复。")
            }
            .alert(
                "移除所选的 \(pendingRemoval.count) 本书？",
                isPresented: removalConfirmationPresented
            ) {
                Button("移除书籍", role: .destructive) { removeBooks(pendingRemoval) }
                Button("取消", role: .cancel) { pendingRemoval = [] }
            } message: {
                Text("这些书籍仅保存在本机。移除后会从书架和此 iPhone 移除书籍及封面文件，无法从 App 恢复。")
            }
            .alert(errorTitle, isPresented: errorPresented) {
                Button("好", role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "请稍后重试。")
            }
        }
        .tint(Palette.accent)
    }

    private var emptyShelf: some View {
        ContentUnavailableView {
            Label("书架还是空的", systemImage: "books.vertical")
        } description: {
            Text("点按「添加书籍」导入 EPUB、PDF 或 TXT，可一次选择多本。")
        } actions: {
            Button("添加书籍", systemImage: "plus") {
                isImporting = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var shelf: some View {
        ScrollView {
            if layout == .grid {
                LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.gridRow) {
                    ForEach(visibleBooks) { book in
                        shelfItem(book)
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.md)
                .padding(.bottom, Spacing.xl)
            } else {
                LazyVStack(spacing: Spacing.md) {
                    ForEach(visibleBooks) { book in
                        shelfItem(book)
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.md)
                .padding(.bottom, Spacing.xl)
            }
        }
    }

    @ViewBuilder
    private func shelfItem(_ book: Book) -> some View {
        if isSelecting {
            Button { toggleSelection(book) } label: {
                shelfLabel(book)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(book.shelfIdentity)
            .accessibilityValue(selectionIDs.contains(book.id) ? "已选择" : "未选择")
        } else if sortOrder == .manual {
            bookActions(book)
                .draggable(book.id.uuidString) {
                    BookCoverArtwork(book: book).frame(width: layout == .grid ? 96 : 72)
                }
                .accessibilityAction(named: "上移") { moveBookUp(book) }
                .accessibilityAction(named: "下移") { moveBookDown(book) }
                .dropDestination(for: String.self) { items, _ in
                    return handleReorder(draggedID: items.first, before: book)
                }
        } else {
            bookActions(book)
        }
    }

    private func bookActions(_ book: Book) -> some View {
        Button {
            guard openingBook == nil, readingBook == nil else { return }
            if reduceMotion {
                readingBook = book
            } else {
                openingBook = book
            }
        } label: {
            shelfLabel(book)
        }
        .buttonStyle(BookPressStyle(isOpening: openingBook?.id == book.id))
        .accessibilityLabel(book.shelfIdentity)
        .accessibilityHint("打开阅读，长按可选择或移除书籍")
        .matchedTransitionSource(id: book.id, in: bookTransition)
        .contextMenu {
            if importProgress == nil {
                Button("选择", systemImage: "checkmark.circle") {
                    selectionIDs = [book.id]
                    isSelecting = true
                }
                Divider()
                if sortOrder == .manual {
                    let bookIndex = visibleBooks.firstIndex(where: { $0.id == book.id }) ?? visibleBooks.count
                    Button("上移一格", systemImage: "arrow.up") {
                        moveBookUp(book)
                    }
                    .disabled(bookIndex <= 0)
                    Button("下移一格", systemImage: "arrow.down") {
                        moveBookDown(book)
                    }
                    .disabled(bookIndex >= visibleBooks.count - 1)
                    Divider()
                }
                Button("移除书籍", systemImage: "trash", role: .destructive) {
                    singleRemoval = book
                }
            }
        }
    }

    @ViewBuilder
    private func shelfLabel(_ book: Book) -> some View {
        if layout == .grid {
            BookShelfItem(book: book)
                .overlay(alignment: .topTrailing) {
                    if isSelecting { selectionIndicator(for: book) }
                }
                .opacity(!isSelecting || selectionIDs.contains(book.id) ? 1 : 0.65)
        } else {
            bookRowContent(book)
        }
    }

    private func bookRowContent(_ book: Book) -> some View {
        HStack(spacing: Spacing.md) {
            BookCoverArtwork(book: book)
                .frame(width: 72)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(book.displayTitle)
                    .font(Typography.shelfTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if !book.displayAuthor.isEmpty {
                    Text(book.displayAuthor)
                        .font(Typography.shelfAuthor)
                        .foregroundStyle(Palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Text(book.format.displayName)
                    .font(Typography.detailBody)
                    .foregroundStyle(Palette.secondaryInk)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isSelecting {
                selectionIndicator(for: book)
            }
        }
        .padding(Spacing.sm)
        .contentShape(Rectangle())
        .background(Palette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md))
    }

    private func selectionIndicator(for book: Book) -> some View {
        let selected = selectionIDs.contains(book.id)
        return Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.title2)
            .symbolRenderingMode(.palette)
            // 未选中时描边用主色；选中时对勾压在主色实心圆上，保证两种模式下都清晰可辨。
            .foregroundStyle(selected ? Palette.canvas : Palette.accent, Palette.accent)
            .background(Circle().fill(Palette.canvas))
            .padding(Spacing.xs)
            .accessibilityHidden(true)
    }

    private var optionsMenu: some View {
        Menu {
            Button("选择", systemImage: "checkmark.circle") {
                selectionIDs.removeAll()
                isSelecting = true
            }
            .disabled(visibleBooks.isEmpty || importProgress != nil)

            Divider()

            Picker("排序方式", selection: $sortOrderRaw) {
                ForEach(ShelfSortOrder.allCases) { order in
                    Label(order.title, systemImage: order.systemImage).tag(order.rawValue)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Picker("展示方式", selection: $layout) {
                Label("网格", systemImage: "square.grid.2x2").tag(ShelfLayout.grid)
                Label("列表", systemImage: "list.bullet").tag(ShelfLayout.list)
            }
            .pickerStyle(.inline)

            Divider()

            Button("存储空间", systemImage: "internaldrive") {
                isShowingStorage = true
            }
        } label: {
            Label("更多选项", systemImage: "ellipsis")
        }
        .accessibilityHint("选择书籍、调整排序与展示方式，或查看本机存储占用")
    }

    @ToolbarContentBuilder
    private var selectionToolbar: some ToolbarContent {
        let allSelected = !visibleBooks.isEmpty && selectedBooks.count == visibleBooks.count
        ToolbarItem(placement: .topBarTrailing) {
            Button(allSelected ? "取消全选" : "全选") {
                selectionIDs = allSelected ? [] : Set(visibleBooks.map(\.id))
            }
            .disabled(visibleBooks.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button("完成", systemImage: "checkmark", action: finishSelection)
                .buttonStyle(.borderedProminent)
                .tint(.primary)
        }
        ToolbarItem(placement: .bottomBar) {
            Button("移除所选书籍", systemImage: "trash") {
                pendingRemoval = selectedBooks
            }
            .disabled(selectedBooks.isEmpty)
            .accessibilityValue("已选择 \(selectedBooks.count) 本")
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            ShareLink(items: selectedFileURLs) {
                Label("分享书籍", systemImage: "square.and.arrow.up")
            }
            .disabled(selectedFileURLs.isEmpty || selectedFileURLs.count != selectedBooks.count)
            .accessibilityHint(
                selectedFileURLs.isEmpty || selectedFileURLs.count != selectedBooks.count
                    ? "部分所选书籍的文件缺失，无法分享" : ""
            )
        }
    }


    private var selectedFileURLs: [URL] {
        selectedBooks.compactMap { try? BookStorage.fileURL(named: $0.storedFileName) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private var reportPresented: Binding<Bool> {
        Binding(
            get: { importReport != nil },
            set: { if !$0 { importReport = nil } }
        )
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private var singleRemovalPresented: Binding<Bool> {
        Binding(
            get: { singleRemoval != nil },
            set: { if !$0 { singleRemoval = nil } }
        )
    }

    private var removalConfirmationPresented: Binding<Bool> {
        Binding(
            get: { !pendingRemoval.isEmpty },
            set: { if !$0 { pendingRemoval = [] } }
        )
    }

    private func toggleSelection(_ book: Book) {
        if !selectionIDs.insert(book.id).inserted {
            selectionIDs.remove(book.id)
        }
    }

    private func finishSelection() {
        selectionIDs.removeAll()
        isSelecting = false
    }

    private func handleReorder(draggedID: String?, before target: Book) -> Bool {
        guard sortOrder == .manual,
              let draggedID,
              let draggedUUID = UUID(uuidString: draggedID),
              draggedUUID != target.id else { return false }
        var orderedIDs = visibleBooks.map(\.id)
        guard let fromIndex = orderedIDs.firstIndex(of: draggedUUID),
              let targetIndex = orderedIDs.firstIndex(of: target.id) else { return false }
        orderedIDs.remove(at: fromIndex)
        orderedIDs.insert(draggedUUID, at: targetIndex)
        return persistManualOrder(orderedIDs)
    }

    private func moveBookUp(_ book: Book) {
        moveBook(book, by: -1)
    }

    private func moveBookDown(_ book: Book) {
        moveBook(book, by: 1)
    }

    private func moveBook(_ book: Book, by offset: Int) {
        guard sortOrder == .manual else { return }
        var orderedIDs = visibleBooks.map(\.id)
        guard let index = orderedIDs.firstIndex(of: book.id) else { return }
        let targetIndex = index + offset
        guard orderedIDs.indices.contains(targetIndex) else { return }
        orderedIDs.swapAt(index, targetIndex)
        _ = persistManualOrder(orderedIDs)
    }

    @discardableResult
    private func persistManualOrder(_ orderedIDs: [UUID]) -> Bool {
        let positions = Dictionary(uniqueKeysWithValues: orderedIDs.enumerated().map { ($0.element, $0.offset) })
        for book in books {
            book.manualOrder = positions[book.id]
        }
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            errorTitle = "排序保存"
            importError = error.localizedDescription
            return false
        }
    }

    private func removeBooks(_ targets: [Book]) {
        let remainingBooks = books.filter { book in
            !targets.contains { $0.id == book.id }
        }
        let remainingStoredNames = Set(remainingBooks.map(\.storedFileName))
        let remainingCoverNames = Set(remainingBooks.compactMap(\.coverFileName))
        let fileNames = Set(targets.map(\.storedFileName).filter { !remainingStoredNames.contains($0) })
            .union(Set(targets.compactMap(\.coverFileName).filter { !remainingCoverNames.contains($0) }))

        for book in targets {
            modelContext.delete(book)
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            errorTitle = "移除书籍"
            importError = error.localizedDescription
            return
        }
        // 仅在删除真正落盘后再清理进度；保存失败回滚时保留书籍的阅读与朗读进度。
        for book in targets {
            SpeechProgress.clear(for: book.id)
            ReadingProgress.clear(for: book.id)
        }

        do {
            let directory = try BookStorage.directory()
            var failures: [String] = []
            for fileName in fileNames {
                // 只接受 App 生成的纯文件名，拒绝任何路径分隔或相对路径，避免越出书籍目录。
                guard !fileName.isEmpty, !fileName.contains("/"), !fileName.contains("\\"),
                      fileName != ".", fileName != ".." else { continue }
                let fileURL = directory.appending(path: fileName)
                guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
                do {
                    try FileManager.default.removeItem(at: fileURL)
                } catch {
                    failures.append(fileName)
                    // 文件删除失败时登记待清理，下次启动重试，避免残留孤儿文件。
                    BookImportCommitter.recordPendingCleanup(fileName, in: .standard)
                }
            }
            finishSelection()
            pendingRemoval = []
            // 移除成功后给出明确反馈（失败路径另有错误弹窗）。
            removalNotice = targets.count == 1
                ? "已移除《\(targets[0].displayTitle)》"
                : "已移除 \(targets.count) 本书"
            if !failures.isEmpty {
                errorTitle = "删除本地文件"
                importError = "书籍已从书架移除，但有 \(failures.count) 个本地文件未能删除。残留文件将在下次启动时自动清理。"
            }
        } catch {
            finishSelection()
            pendingRemoval = []
            errorTitle = "删除本地文件"
            importError = "书籍已从书架移除，但无法访问本地书籍目录：\(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorTitle = "导入书籍"
            importError = error.localizedDescription
        case .success(let urls):
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                await importBooks(urls)
            }
        }
    }

    @MainActor
    private func importBooks(_ urls: [URL]) async {
        importProgress = (0, urls.count)
        let knownFingerprints = Set(books.compactMap(\.contentFingerprint))
        let outcomes = await BookBatchImporter().run(
            urls: urls,
            knownFingerprints: knownFingerprints,
            onProgress: { completed in
                importProgress = (completed, urls.count)
            }
        )
        let report = await BookImportCommitter().commit(
            outcomes,
            in: modelContext,
            checkingLegacyBooks: books
        )
        // 单本干净成功时不必弹出整页结果清单，用底部短提示告知即可；其余情况保留清单页。
        if report.isSingleOutcome, report.failureCount == 0, report.duplicateCount == 0,
           report.pendingCleanupCount == 0, let title = report.importedTitles.first {
            removalNotice = "已添加《\(title)》"
            importReport = nil
        } else {
            importReport = report
        }
        importProgress = nil
    }
}
