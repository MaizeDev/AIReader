import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 书架网格、空状态与导入进度条。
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
        Group {
            if visibleBooks.isEmpty {
                libraryEmptyResult
            } else {
                ScrollView {
                    LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : columns, alignment: .leading, spacing: Spacing.gridRow) {
                        ForEach(visibleBooks) { book in
                            if isSelecting {
                                selectionCover(book)
                            } else {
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
                                    Button("移除书籍", systemImage: "trash", role: .destructive) {
                                        pendingRemoval = [book]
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
                                .scaleEffect(!reduceMotion && reorderDropTarget == book.id ? 1.04 : 1)
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.md)
                    .padding(.bottom, Spacing.xl + Spacing.xs)
                }
            }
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
                    formatFilterRaw = LibraryFormatFilter.all.rawValue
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
