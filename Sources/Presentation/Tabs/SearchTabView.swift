import SwiftData
import SwiftUI

/// 搜索书架中的书名和作者。搜索结果可直接进入阅读。
struct SearchTabView: View {
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @State private var searchText = ""
    @State private var readingBook: Book?

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var results: [Book] {
        let query = trimmedQuery
        guard !query.isEmpty else { return [] }
        return books.filter { book in
            book.title.localizedCaseInsensitiveContains(query)
                || book.author.localizedCaseInsensitiveContains(query)
                || book.displayTitle.localizedCaseInsensitiveContains(query)
                || book.displayAuthor.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if trimmedQuery.isEmpty {
                    ContentUnavailableView(
                        "搜索书架",
                        systemImage: "magnifyingglass",
                        description: Text("输入书名或作者开始搜索。")
                    )
                } else if results.isEmpty {
                    ContentUnavailableView(
                        "没有找到「\(searchText)」",
                        systemImage: "magnifyingglass",
                        description: Text("没有匹配的书名或作者，请换个关键词试试。")
                    )
                } else {
                    List(results) { book in
                        Button { readingBook = book } label: {
                            HStack(spacing: Spacing.sm) {
                                BookCoverThumbnail(book: book, side: 44)
                                VStack(alignment: .leading, spacing: Spacing.xxs) {
                                    Text(book.displayTitle)
                                        .lineLimit(2)
                                        .foregroundStyle(Palette.ink)
                                    if !book.displayAuthor.isEmpty {
                                        Text(book.displayAuthor)
                                            .font(.caption)
                                            .foregroundStyle(Palette.secondaryInk)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Palette.secondaryInk)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(book.shelfIdentity)
                        .accessibilityHint("打开阅读")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("搜索")
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $searchText, prompt: "搜索书名或作者")
            .searchSuggestions {
                if trimmedQuery.isEmpty, books.isEmpty == false {
                    ForEach(books.prefix(5)) { book in
                        Text(book.displayTitle).searchCompletion(book.displayTitle)
                    }
                }
            }
            .navigationDestination(item: $readingBook) { book in
                ReaderView(book: book)
            }
        }
        .tint(Palette.accent)
    }
}
