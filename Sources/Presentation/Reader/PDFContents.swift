import PDFKit
import SwiftUI

struct PDFChapter {
    let title: String
    let pageIndex: Int
    let depth: Int

    static func chapters(in document: PDFDocument) -> [Self] {
        guard let root = document.outlineRoot else { return [] }
        var chapters: [Self] = []
        var visited = Set<ObjectIdentifier>()
        func appendChildren(of parent: PDFOutline, depth: Int) {
            guard depth < 64, visited.insert(ObjectIdentifier(parent)).inserted else { return }
            for index in 0..<parent.numberOfChildren {
                guard let item = parent.child(at: index) else { continue }
                let destination = item.destination ?? (item.action as? PDFActionGoTo)?.destination
                if let page = destination?.page, page.document === document,
                   let title = item.label?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                    chapters.append(Self(title: title, pageIndex: document.index(for: page), depth: depth))
                }
                appendChildren(of: item, depth: depth + 1)
            }
        }
        appendChildren(of: root, depth: 0)
        return chapters
    }
}

struct PDFContents: View {
    let document: PDFDocument
    let book: Book
    let current: Int
    let goToPage: (Int) -> Void

    private enum Section { case pages, chapters, notes }
    @Environment(\.dismiss) private var dismiss
    @State private var section = Section.pages
    @State private var thumbnails = PDFThumbnails()
    @State private var chapters: [PDFChapter] = []

    var body: some View {
        NavigationStack {
            Group {
                switch section {
                case .pages: grid
                case .chapters: chapterList
                case .notes: notes
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("浏览方式", selection: $section) {
                        Image(systemName: "square.grid.3x3").accessibilityLabel("页面").tag(Section.pages)
                        Image(systemName: "list.bullet").accessibilityLabel("章节").tag(Section.chapters)
                        Image(systemName: "bookmark").accessibilityLabel("笔记与收藏").tag(Section.notes)
                    }
                    .pickerStyle(.segmented)
                    .frame(minWidth: Spacing.minimumTouch * 3)
                    .accessibilityLabel("浏览方式")
                    .accessibilityHint("切换页面、章节、笔记三种浏览方式")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task { chapters = PDFChapter.chapters(in: document) }
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 180), spacing: Spacing.md)],
                          spacing: Spacing.md) {
                    ForEach(0..<document.pageCount, id: \.self) { index in
                        Button { select(index) } label: {
                            PDFCard(index: index, url: document.documentURL, thumbnails: thumbnails,
                                    selected: current == index, bookmarked: book.hasBookmark(at: index))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("第 \(index + 1) 页")
                        .accessibilityValue(book.hasBookmark(at: index) ? "已收藏" : "")
                        .accessibilityAddTraits(current == index ? .isSelected : [])
                    }
                }
                .padding(Spacing.md)
            }
            .onAppear { proxy.scrollTo(current, anchor: .center) }
        }
    }

    @ViewBuilder private var chapterList: some View {
        if chapters.isEmpty {
            ContentUnavailableView("这份 PDF 没有内置目录", systemImage: "list.bullet",
                                   description: Text("可切换到页面预览，按缩略图跳转。"))
        } else {
            List(chapters.indices, id: \.self) { index in
                let chapter = chapters[index]
                Button { select(chapter.pageIndex) } label: {
                    HStack {
                        Text(chapter.title).font(chapter.depth == 0 ? .headline : .body)
                        Spacer()
                        Text("\(chapter.pageIndex + 1)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.leading, CGFloat(min(chapter.depth, 4)) * Spacing.md)
                    .frame(minHeight: Spacing.minimumTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder private var notes: some View {
        let inkPages = Set(book.pdfInk.map(\.pageIndex))
        let pages = inkPages.union(book.pdfBookmarks ?? []).sorted()
        if pages.isEmpty {
            ContentUnavailableView("还没有笔记或收藏", systemImage: "bookmark",
                                   description: Text("轻点工具栏的笔尖写笔记，或用书签收藏当前页。"))
        } else {
            List(pages, id: \.self) { index in
                Button { select(index) } label: {
                    HStack {
                        Text("第 \(index + 1) 页").monospacedDigit()
                        Spacer()
                        if inkPages.contains(index) {
                            Label("手写笔记", systemImage: "pencil.tip.crop.circle")
                        }
                        if book.hasBookmark(at: index) {
                            Label("已收藏", systemImage: "bookmark.fill")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .frame(minHeight: Spacing.minimumTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
    }

    private func select(_ index: Int) {
        goToPage(index)
        dismiss()
    }
}

// Keep thumbnail rendering off the main thread and separate from the live PDFView.
private actor PDFThumbnails {
    private var document: PDFDocument?

    func image(at index: Int, url: URL) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if document == nil { document = PDFDocument(url: url) }
        // 按自适应网格的最大单元格（180pt）× 2 倍以上渲染，避免 iPad 上缩略图发糊；
        // PDFKit 的 thumbnail(of:for:) 会保持页面宽高比，卡片用 scaledToFit 自适应缩放。
        return document?.page(at: index)?.thumbnail(of: CGSize(width: 320, height: 420), for: .cropBox)
    }
}

private struct PDFCard: View {
    let index: Int
    let url: URL?
    let thumbnails: PDFThumbnails
    let selected: Bool
    let bookmarked: Bool
    @State private var image: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.cover)
        Palette.card.aspectRatio(0.75, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFit() }
            }
            .overlay(alignment: .topTrailing) {
                if bookmarked {
                    Image(systemName: "bookmark.fill").foregroundStyle(Palette.accent).padding(.trailing, Spacing.xs)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Text("\(index + 1)").font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(.black)
                    .padding(Spacing.xxs)
                    .background(.white, in: .rect(cornerRadius: Radius.xs))
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(selected ? Palette.accent : Palette.coverShadow, lineWidth: selected ? 3 : 1) }
            .task(id: index) {
                guard let url else { return }
                let rendered = await thumbnails.image(at: index, url: url)
                if !Task.isCancelled { image = rendered }
            }
            .onDisappear { image = nil }
    }
}
