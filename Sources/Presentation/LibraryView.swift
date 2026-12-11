import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @Query private var allProgress: [ReadingProgress]
    @Query private var allBookmarks: [ReadingBookmark]
    @State private var isImporting = false
    @State private var importError: String?
    @State private var pendingBookRemoval: Book?
    @State private var selectedBook: Book?
    @State private var searchText = ""
    @State private var duplicateMessage: String?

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
            .task {
                openDebugReaderIfRequested()
            }
        }
        .tint(Palette.accent)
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
                ContentUnavailableView.search(text: searchText)
            } else {
                ScrollView {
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
                                Button("移除书籍", systemImage: "trash", role: .destructive) {
                                    pendingBookRemoval = book
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.lg)
                    .padding(.bottom, Spacing.xl + Spacing.xs)
                }
            }
        }
    }

    private var visibleBooks: [Book] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return books
            .filter { book in
                query.isEmpty || book.title.localizedStandardContains(query) || book.author.localizedStandardContains(query)
            }
            .sorted {
                ($0.lastOpenedAt ?? $0.importedAt) > ($1.lastOpenedAt ?? $1.importedAt)
            }
    }

    private var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private var removalConfirmationPresented: Binding<Bool> {
        Binding(
            get: { pendingBookRemoval != nil },
            set: { if !$0 { pendingBookRemoval = nil } }
        )
    }

    private func removeBook(_ book: Book) {
        let bookFiles = [book.storedFileName, book.coverFileName].compactMap { $0 }
        do {
            for progress in allProgress where progress.bookID == book.id {
                modelContext.delete(progress)
            }
            for bookmark in allBookmarks where bookmark.bookID == book.id {
                modelContext.delete(bookmark)
            }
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

    private var duplicateMessagePresented: Binding<Bool> {
        Binding(
            get: { duplicateMessage != nil },
            set: { if !$0 { duplicateMessage = nil } }
        )
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        Task { @MainActor in
            var importedCount = 0
            var duplicates: [String] = []
            do {
                for sourceURL in try result.get() {
                    let metadata = try await importService.importBook(from: sourceURL)
                    if let fingerprint = metadata.contentFingerprint,
                       books.contains(where: { $0.contentFingerprint == fingerprint }) {
                        // 内容完全相同：清理这次刚复制的文件，不再插入第二条记录。
                        for fileName in [metadata.storedFileName, metadata.coverFileName].compactMap({ $0 }) {
                            BookStorage.deleteFile(named: fileName)
                        }
                        duplicates.append(metadata.title)
                        continue
                    }
                    modelContext.insert(Book(
                        title: metadata.title,
                        author: metadata.author,
                        format: metadata.format,
                        storedFileName: metadata.storedFileName,
                        coverFileName: metadata.coverFileName,
                        pageCount: metadata.pageCount,
                        contentFingerprint: metadata.contentFingerprint
                    ))
                    importedCount += 1
                }
                try modelContext.save()
                if !duplicates.isEmpty, importedCount == 0 {
                    duplicateMessage = duplicates.count == 1
                        ? "《\(duplicates[0])》已经在书架上，没有重复导入。"
                        : "这 \(duplicates.count) 本书已经在书架上，没有重复导入。"
                }
            } catch {
                modelContext.rollback()
                importError = error.localizedDescription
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

