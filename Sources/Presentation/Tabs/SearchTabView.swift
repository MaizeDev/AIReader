import SwiftData
import SwiftUI

/// 搜索书架中的书名和作者。搜索结果只展示书籍，不打开正文。
struct SearchTabView: View {
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @State private var searchText = ""

    private var results: [Book] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return books }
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
                if results.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List(results) { book in
                        HStack(spacing: Spacing.sm) {
                            BookCoverThumbnail(book: book, side: 44)
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(book.displayTitle)
                                    .lineLimit(2)
                                if !book.displayAuthor.isEmpty {
                                    Text(book.displayAuthor)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("搜索")
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $searchText, prompt: "搜索书名或作者")
        }
        .tint(Palette.accent)
    }
}
