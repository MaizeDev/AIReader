import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 书架展示、空状态与导入进度条。
extension LibraryView {
    var emptyLibrary: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "book.closed")
                .font(.largeTitle.weight(.light))
                .accessibilityHidden(true)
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

    var bookshelf: some View {
        let visible = visibleBooks
        let isList = layout == .list
        let progress = isList ? Dictionary(uniqueKeysWithValues: readingProgress.map { ($0.bookID, $0) }) : [:]
        return Group {
            if visible.isEmpty {
                libraryEmptyResult
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: isList || typeSize.isAccessibilitySize ? [GridItem(.flexible())] : columns,
                        alignment: .leading, spacing: isList ? 0 : Spacing.gridRow
                    ) {
                        ForEach(visible) { book in
                            VStack(spacing: 0) {
                                shelfEntry(book, progress: progress[book.id])
                                if isList, book.id != visible.last?.id { Divider() }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.md)
                    .padding(.bottom, Spacing.xl + Spacing.xs)
                }
                .modifier(ShelfNavigationBar(isSelecting: isSelecting))
            }
        }
    }

    @ViewBuilder
    private func shelfEntry(_ book: Book, progress: ReadingProgress?) -> some View {
        if isSelecting {
            selectionCover(book, progress: progress)
        } else {
            HStack(alignment: .bottom, spacing: 0) {
                Button {
                    selectedBook = book
                } label: {
                    if layout == .list {
                        BookShelfRow(book: book, progress: progress, transition: bookTransition)
                    } else {
                        BookShelfItem(book: book, transition: bookTransition)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(book.displayTitle)，\(book.format.displayName)"
                        + (book.displayAuthor.isEmpty ? "" : "，\(book.displayAuthor)")
                )
                .accessibilityValue(layout == .list ? book.shelfProgress(progress) : "")
                .contextMenu { bookActions(book) }
                .draggable(book.id.uuidString) {
                    BookCoverArtwork(book: book).frame(width: 96)
                }
                .dropDestination(for: String.self) { items, _ in
                    handleReorder(draggedID: items.first, before: book)
                } isTargeted: { isTargeted in
                    reorderDropTarget = isTargeted ? book.id : nil
                }
                .scaleEffect(!reduceMotion && reorderDropTarget == book.id ? 1.04 : 1)

                if layout == .list {
                    Menu {
                        bookActions(book)
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
                            .contentShape(Rectangle())
                    }
                    .tint(Palette.secondaryInk)
                    .accessibilityLabel("\(book.displayTitle)的更多选项")
                    .padding(.bottom, Spacing.xs)
                }
            }
        }
    }

    private func bookActions(_ book: Book) -> some View {
        Button("移除书籍", systemImage: "trash", role: .destructive) {
            pendingRemoval = [book]
        }
    }

    var libraryEmptyResult: some View {
        let state = LibraryEmptyState.resolve(
            hasBooks: !books.isEmpty,
            searchText: searchText,
            formatFilter: formatFilter,
            groupFilter: .all
        )
        return ContentUnavailableView {
            Label(state.title, systemImage: state.symbol)
        } description: {
            Text(state.message)
        } actions: {
            if state.offersResetAction {
                Button("清除筛选并显示全部") {
                    formatFilter = .all
                    searchText = ""
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
            }
        }
    }

    func importProgressBanner(_ progress: (completed: Int, total: Int)) -> some View {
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
        .shadow(color: Palette.coverShadow, radius: 12, x: 0, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在导入第 \(progress.completed) 本，共 \(progress.total) 本")
    }
}
