import PDFKit
import SwiftUI

struct PDFMatch: Identifiable {
    let page: Int
    let range: NSRange
    let excerpt: String
    var id: Int { page }
}

// Search an independent document so the reader remains responsive and cancellation
// can stop a long scan between pages. Show the first occurrence on each matching page.
actor PDFSearch {
    private var document: PDFDocument?
    /// 打不开（损坏/加锁）时置为 true，避免后续每页重复尝试打开整个文档。
    private var failedToOpen = false

    func match(on index: Int, query: String, url: URL) -> PDFMatch? {
        guard !Task.isCancelled, !query.isEmpty, !failedToOpen else { return nil }
        if document == nil {
            let opened = PDFDocument(url: url)
            guard let opened, !opened.isLocked else {
                failedToOpen = true
                return nil
            }
            document = opened
        }
        guard let text = document?.page(at: index)?.string as NSString? else { return nil }
        let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
        guard range.location != NSNotFound else { return nil }
        let start = max(0, range.location - 32)
        let end = min(text.length, NSMaxRange(range) + 48)
        let excerpt = text.substring(with: NSRange(location: start, length: end - start))
        return PDFMatch(page: index, range: range, excerpt: excerpt.replacingOccurrences(of: "\n", with: " "))
    }
}

struct PDFSearchSheet: View {
    let document: PDFDocument
    let select: (PDFMatch) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = PDFSearch()
    @State private var query = ""
    @State private var results: [PDFMatch] = []
    @State private var searching = false
    @FocusState private var focused: Bool

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                ForEach(results) { match in
                    Button {
                        select(match)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("第 \(match.page + 1) 页").font(.headline)
                            Text(verbatim: match.excerpt).foregroundStyle(.secondary).lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("第 \(match.page + 1) 页，\(match.excerpt)")
                }
                if !results.isEmpty {
                    Text("每页显示第一处匹配")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .overlay {
                if results.isEmpty {
                    if searching { ProgressView("正在搜索…") }
                    else if !term.isEmpty {
                        ContentUnavailableView("没有找到结果", systemImage: "magnifyingglass",
                                               description: Text("仅搜索 PDF 中的文字，扫描图片可能无法搜索。"))
                    }
                }
            }
            .navigationTitle("搜索 PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索文中内容")
            .searchFocused($focused)
            .onAppear { focused = true }
            .task(id: term) { await find(term) }
        }
    }

    private func find(_ term: String) async {
        results = []
        guard !term.isEmpty, let url = document.documentURL else {
            searching = false
            return
        }
        searching = true
        defer { searching = false }
        try? await Task.sleep(for: .milliseconds(250))
        for index in 0..<document.pageCount {
            guard !Task.isCancelled else { return }
            let match = await search.match(on: index, query: term, url: url)
            guard !Task.isCancelled else { return }
            if let match { results.append(match) }
        }
    }
}
