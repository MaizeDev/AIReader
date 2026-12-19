import SwiftData
import SwiftUI

extension LibraryView {
    var selectionBooks: [Book] {
        visibleBooks.filter { selectionIDs.contains($0.id) }
    }

    func finishSelection() {
        selectionIDs.removeAll()
        isSelecting = false
    }

    func removeBooks(_ targets: [Book]) {
        let removesActiveBook = playbackController.activeBook.map { active in
            targets.contains { $0.id == active.id }
        } ?? false
        do {
            removalCleanup = try LibraryRemoval.remove(targets, in: modelContext)
            if removesActiveBook { playbackController.stop() }
            finishSelection()
        } catch {
            importError = error.localizedDescription
        }
    }

    func retryRemovalCleanup() {
        removalCleanup = LibraryRemovalCleanup.retry(in: modelContext)
        switch removalCleanup {
        case .complete:
            AccessibilityNotification.Announcement("已清理移除书籍的文件").post()
        case .pending(let count):
            importError = "仍有 \(count) 个文件未能清理。请稍后重试，不必再次移除书籍。"
        case .unavailable:
            importError = "无法读取或更新移除清单。请检查设备存储空间，稍后重试。"
        }
    }

    func moveSelection(to group: ShelfGroup?, create: Bool = false) {
        let targets = selectionBooks
        guard !targets.isEmpty else { return }
        if create, let group { modelContext.insert(group) }
        for book in targets { book.groupID = group?.id }
        do {
            try modelContext.save()
            finishSelection()
        } catch {
            modelContext.rollback()
            importError = error.localizedDescription
        }
    }

    func selectionCover(_ book: Book, progress: ReadingProgress?) -> some View {
        let selected = selectionIDs.contains(book.id)
        return Button {
            if !selectionIDs.insert(book.id).inserted { selectionIDs.remove(book.id) }
        } label: {
            if layout == .list {
                HStack(spacing: 0) {
                    BookShelfRow(book: book, progress: progress, transition: bookTransition)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(Palette.accent)
                        .frame(width: Spacing.minimumTouch)
                }
                .contentShape(Rectangle())
            } else {
                BookCoverArtwork(book: book, showsFormatBadge: false)
                    .shadow(color: Palette.shelfShadow, radius: 8, x: 2, y: 4)
                    .opacity(selected ? 1 : 0.55)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(.white, .black)
                            .background(selected ? Color.black : Color.clear, in: Circle())
                            .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                            .shadow(radius: 2)
                            .padding(Spacing.xs)
                    }
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(book.displayTitle + "，" + book.format.displayName)
        .accessibilityValue(selected ? "已选择" : "未选择")
    }

    @ToolbarContentBuilder
    var selectionToolbar: some ToolbarContent {
        let visible = visibleBooks
        let targets = visible.filter { selectionIDs.contains($0.id) }
        let allSelected = !visible.isEmpty && targets.count == visible.count
        let urls = targets.compactMap { try? BookStorage.fileURL(named: $0.storedFileName) }
        ToolbarItem(placement: .topBarTrailing) {
            Button(allSelected ? "取消全选" : "全选") {
                selectionIDs = allSelected ? [] : Set(visible.map(\.id))
            }
            .disabled(visible.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button("完成", systemImage: "checkmark", action: finishSelection)
                .buttonStyle(.borderedProminent)
                .tint(.primary)
        }
        ToolbarItem(placement: .bottomBar) {
            Button("移除所选书籍", systemImage: "trash") { pendingRemoval = targets }
                .disabled(targets.isEmpty)
                .accessibilityValue("已选择 \(targets.count) 本")
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Menu {
                Button("新建分组", systemImage: "plus") {
                    selectionGroupName = ""
                    isCreatingSelectionGroup = true
                }
                ForEach(groups) { group in
                    Button(group.name) { moveSelection(to: group) }
                }
                Button("未分类", systemImage: "tray") { moveSelection(to: nil) }
            } label: {
                HStack(spacing: Spacing.xs) {
                    Image(systemName: "text.badge.plus").accessibilityHidden(true)
                    Text("添加到…")
                }
            }
            .disabled(targets.isEmpty)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            ShareLink(items: urls) { Label("分享书籍", systemImage: "square.and.arrow.up") }
                .disabled(urls.isEmpty || urls.count != targets.count)
        }
    }
}
