import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @State private var isImporting = false
    @State private var importError: String?
    @State private var selectedBook: Book?
    @State private var searchText = ""

    private let importService = BookImportService()
    private let columns = [GridItem(.adaptive(minimum: 148), spacing: 22, alignment: .top)]

    var body: some View {
        NavigationStack {
            Group {
                if books.isEmpty {
                    emptyLibrary
                } else {
                    bookshelf
                }
            }
            .background(AIReaderPalette.paper.ignoresSafeArea())
            .navigationTitle("书架")
            .searchable(text: $searchText, prompt: "搜索书名或作者")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入书籍", systemImage: "plus")
                    }
                    .tint(AIReaderPalette.moss)
                    .accessibilityHint("从文件中选择 EPUB、PDF 或 TXT")
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.epub, .pdf, .plainText],
                allowsMultipleSelection: true,
                onCompletion: handleImport
            )
            .alert("导入失败", isPresented: importErrorPresented) {
                Button("好", role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "请稍后重试。")
            }
            .navigationDestination(item: $selectedBook) { book in
                BookDetailView(book: book)
            }
        }
        .tint(AIReaderPalette.moss)
    }

    private var emptyLibrary: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "book.closed")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AIReaderPalette.moss)
                .padding(.bottom, 24)
            Text("给自己留一页安静")
                .font(.system(.title2, design: .serif, weight: .medium))
                .foregroundStyle(AIReaderPalette.ink)
                .padding(.bottom, 9)
            Text("导入 EPUB、PDF 或 TXT，\n从上次停下的地方继续读。")
                .font(.body)
                .foregroundStyle(AIReaderPalette.secondaryInk)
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
            .tint(AIReaderPalette.moss)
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
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
                        ForEach(visibleBooks) { book in
                            Button {
                                selectedBook = book
                            } label: {
                                BookShelfItem(book: book)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(book.title)，\(book.format.displayName)")
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                }
            }
        }
    }

    private var visibleBooks: [Book] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return books }
        return books.filter {
            $0.title.localizedStandardContains(query) || $0.author.localizedStandardContains(query)
        }
    }

    private var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        Task { @MainActor in
            do {
                for sourceURL in try result.get() {
                    let metadata = try await importService.importBook(from: sourceURL)
                    modelContext.insert(Book(
                        title: metadata.title,
                        author: metadata.author,
                        format: metadata.format,
                        storedFileName: metadata.storedFileName,
                        coverFileName: metadata.coverFileName,
                        pageCount: metadata.pageCount
                    ))
                }
                try modelContext.save()
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct BookShelfItem: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                if let coverFileName = book.coverFileName,
                   let booksURL = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false).appending(path: "Books", directoryHint: .isDirectory),
                   let image = UIImage(contentsOfFile: booksURL.appending(path: coverFileName).path) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(AIReaderPalette.cover(for: book.title))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(book.format.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer(minLength: 8)
                    Text(book.title)
                        .font(.system(.headline, design: .serif, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                    }
                }
                .padding(14)
            }
            .aspectRatio(0.7, contentMode: .fit)
            .shadow(color: .black.opacity(0.09), radius: 8, x: 2, y: 4)

            Text(book.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AIReaderPalette.ink)
                .lineLimit(2)
            if !book.author.isEmpty {
                Text(book.author)
                    .font(.caption)
                    .foregroundStyle(AIReaderPalette.secondaryInk)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private extension UTType {
    static let epub = UTType(filenameExtension: "epub") ?? .data
}

private enum AIReaderPalette {
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.105, blue: 0.095, alpha: 1)
            : UIColor(red: 0.965, green: 0.957, blue: 0.925, alpha: 1)
    })
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.91, green: 0.91, blue: 0.86, alpha: 1)
            : UIColor(red: 0.16, green: 0.19, blue: 0.16, alpha: 1)
    })
    static let secondaryInk = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0.39, green: 0.42, blue: 0.38, alpha: 1)
    })
    static let moss = Color(red: 0.25, green: 0.39, blue: 0.30)

    static func cover(for title: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.25, green: 0.36, blue: 0.31),
            Color(red: 0.42, green: 0.31, blue: 0.25),
            Color(red: 0.30, green: 0.35, blue: 0.45),
            Color(red: 0.48, green: 0.38, blue: 0.26),
            Color(red: 0.35, green: 0.34, blue: 0.40)
        ]
        let index = abs(title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % palette.count
        return palette[index]
    }
}
