import SwiftData
import SwiftUI

/// 笔记 Tab：列出有 PDF 手写或收藏页的书籍，点按进入阅读位置。
struct NotesTabView: View {
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]
    @State private var readingBook: Book?

    /// 只展示有手写笔迹或收藏页的书。
    private var annotatedBooks: [Book] {
        books.filter { !$0.pdfInk.isEmpty || !($0.pdfBookmarks ?? []).isEmpty }
    }

    var body: some View {
        NavigationStack {
            Group {
                if annotatedBooks.isEmpty {
                    ContentUnavailableView(
                        "还没有笔记",
                        systemImage: "note.text",
                        description: Text("在 PDF 中用笔尖手写或收藏页面后，会出现在这里。")
                    )
                } else {
                    List(annotatedBooks) { book in
                        Button {
                            // 进入这本书时定位到第一处有笔记或收藏的页。
                            if let page = firstAnnotatedPage(for: book) {
                                ReadingProgress.save(ReadingProgress.Record(page: page), for: book.id)
                            }
                            readingBook = book
                        } label: {
                            HStack(spacing: Spacing.sm) {
                                BookCoverThumbnail(book: book, side: 44)
                                VStack(alignment: .leading, spacing: Spacing.xxs) {
                                    Text(book.displayTitle)
                                        .lineLimit(2)
                                        .foregroundStyle(Palette.ink)
                                    Text(summary(for: book))
                                        .font(.caption)
                                        .foregroundStyle(Palette.secondaryInk)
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
                        .accessibilityValue(summary(for: book))
                        .accessibilityHint("打开这本书查看手写与收藏")
                    }
                    .listStyle(.plain)
                }
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("笔记")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(item: $readingBook) { book in
                ReaderView(book: book)
            }
        }
        .tint(Palette.accent)
    }

    /// 第一处有手写或收藏的页码。
    private func firstAnnotatedPage(for book: Book) -> Int? {
        let ink = book.pdfInk.map(\.pageIndex)
        let marks = book.pdfBookmarks ?? []
        return (ink + marks).min()
    }

    /// 每本书的笔迹页数、收藏页数摘要。
    private func summary(for book: Book) -> String {
        var parts: [String] = []
        let inkPages = Set(book.pdfInk.map(\.pageIndex)).count
        if inkPages > 0 { parts.append("手写 \(inkPages) 页") }
        let bookmarks = (book.pdfBookmarks ?? []).count
        if bookmarks > 0 { parts.append("收藏 \(bookmarks) 页") }
        return parts.joined(separator: " · ")
    }
}
