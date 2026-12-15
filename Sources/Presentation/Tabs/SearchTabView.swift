import SwiftData
import SwiftUI

/// 搜索 tab：按书名或作者搜索书架。
struct SearchTabView: View {
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @State private var searchText = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var bookTransition

    private var results: [Book] {
        LibraryFiltering.apply(
            books: books,
            searchText: searchText,
            formatFilter: .all,
            sortOrder: .recentlyRead,
            groupFilter: .all
        )
    }

    var body: some View {
        NavigationStack {
            List(results) { book in
                NavigationLink(value: book) {
                    HStack(spacing: Spacing.sm) {
                        BookCoverThumbnail(book: book, side: 44)
                            .matchedTransitionSource(id: book.id, in: bookTransition)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text(book.displayTitle).lineLimit(2)
                            if !book.displayAuthor.isEmpty {
                                Text(book.displayAuthor)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("搜索")
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $searchText, prompt: "搜索书名或作者")
            .navigationDestination(for: Book.self) { book in
                if reduceMotion {
                    BookReaderView(book: book)
                } else {
                    BookReaderView(book: book)
                        .navigationTransition(.zoom(sourceID: book.id, in: bookTransition))
                }
            }
        }
        .tint(Palette.accent)
    }
}
