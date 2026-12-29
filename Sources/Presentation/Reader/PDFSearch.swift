import PDFKit
import SwiftUI

struct PDFMatch: Identifiable {
    let page: Int
    let range: NSRange
    let excerpt: String
    /// 同一页内的第几处匹配，用于生成唯一标识并排序展示。
    let occurrence: Int
    var id: String { "\(page)-\(occurrence)" }
}

// Search an independent document so the reader remains responsive and cancellation
// can stop a long scan between pages. Enumerates every occurrence on a matching page.
actor PDFSearch {
    private var document: PDFDocument?
    /// 打不开（损坏/加锁）时置为 true，避免后续每页重复尝试打开整个文档。
    private var failedToOpen = false

    /// 返回该页所有匹配；第一处等价于历史上的单结果行为。
    func matches(on index: Int, query: String, url: URL) -> [PDFMatch] {
        guard !Task.isCancelled, !query.isEmpty, !failedToOpen else { return [] }
        if document == nil {
            let opened = PDFDocument(url: url)
            guard let opened, !opened.isLocked else {
                failedToOpen = true
                return []
            }
            document = opened
        }
        guard let text = document?.page(at: index)?.string as NSString?, text.length > 0 else { return [] }
        var output: [PDFMatch] = []
        var searchStart = 0
        while searchStart < text.length {
            let range = text.range(
                of: query,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: NSRange(location: searchStart, length: text.length - searchStart)
            )
            guard range.location != NSNotFound else { break }
            let start = max(0, range.location - 32)
            let end = min(text.length, NSMaxRange(range) + 48)
            let excerpt = text.substring(with: NSRange(location: start, length: end - start))
            output.append(PDFMatch(
                page: index,
                range: range,
                excerpt: excerpt.replacingOccurrences(of: "\n", with: " "),
                occurrence: output.count
            ))
            searchStart = NSMaxRange(range)
        }
        return output
    }

    /// 该页第一处匹配（保留给已有调用方与测试）。
    func match(on index: Int, query: String, url: URL) -> PDFMatch? {
        matches(on: index, query: query, url: url).first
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
    @State private var truncated = false
    @FocusState private var focused: Bool

    /// 单次搜索最多展示的匹配条数，避免整本书数千条命中拖慢列表。
    private static let maxResults = 500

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
                            Text(match.excerpt.isEmpty ? "第 \(match.page + 1) 页" : "第 \(match.page + 1) 页 · 第 \(match.occurrence + 1) 处").font(.headline)
                            Text(verbatim: match.excerpt).foregroundStyle(.secondary).lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("第 \(match.page + 1) 页，\(match.excerpt)")
                }
                if !results.isEmpty {
                    Text(truncated
                         ? "结果过多，仅显示前 \(Self.maxResults) 条"
                         : "共找到 \(results.count) 处匹配")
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
        truncated = false
        guard !term.isEmpty, let url = document.documentURL else {
            searching = false
            return
        }
        searching = true
        defer { searching = false }
        try? await Task.sleep(for: .milliseconds(250))
        for index in 0..<document.pageCount {
            guard !Task.isCancelled else { return }
            let matches = await search.matches(on: index, query: term, url: url)
            guard !Task.isCancelled else { return }
            guard !matches.isEmpty else { continue }
            let remaining = Self.maxResults - results.count
            guard remaining > 0 else {
                truncated = true
                break
            }
            results.append(contentsOf: matches.prefix(remaining))
            if matches.count > remaining {
                truncated = true
                break
            }
        }
    }
}
