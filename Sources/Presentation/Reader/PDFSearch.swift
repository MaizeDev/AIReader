import PDFKit
import SwiftUI

struct PDFMatch: Identifiable, Equatable {
    let page: Int
    let range: NSRange
    let excerpt: String
    /// 同一页内的第几处匹配，用于生成唯一标识并排序展示。
    let occurrence: Int
    var id: String { "\(page)-\(occurrence)" }
}

/// 在独立文档中搜索，不与阅读器共享 PDFKit 对象。
actor PDFSearch {
    private var document: PDFDocument?
    /// 打不开（损坏/加锁）时置为 true，避免后续每页重复尝试打开整个文档。
    private var failedToOpen = false

    struct Page {
        var matches: [PDFMatch] = []
        var hasMore = false
    }

    func matches(on index: Int, query: String, url: URL, limit: Int) -> Page {
        guard !Task.isCancelled, !query.isEmpty, !failedToOpen else { return Page() }
        if document == nil {
            let opened = PDFDocument(url: url)
            guard let opened, !opened.isLocked else {
                failedToOpen = true
                return Page()
            }
            document = opened
        }
        guard !Task.isCancelled, let text = document?.page(at: index)?.string else { return Page() }
        return Self.scan(text as NSString, on: index, query: query, limit: limit)
    }

    static func scan(_ text: NSString, on index: Int, query: String, limit: Int,
                     isCancelled: () -> Bool = { Task.isCancelled }) -> Page {
        guard !query.isEmpty else { return Page() }
        var output = Page()
        var searchStart = 0
        while searchStart < text.length {
            guard !isCancelled() else { return Page() }
            let range = text.range(
                of: query,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: NSRange(location: searchStart, length: text.length - searchStart)
            )
            guard range.location != NSNotFound, range.length > 0 else { break }
            // 配额用完仍要确认下一处真实命中，但不为它生成摘要。
            guard output.matches.count < limit else {
                output.hasMore = true
                break
            }
            let start = max(0, range.location - 32)
            let end = min(text.length, NSMaxRange(range) + 48)
            let excerpt = text.substring(with: NSRange(location: start, length: end - start))
            output.matches.append(PDFMatch(
                page: index,
                range: range,
                excerpt: excerpt.replacingOccurrences(of: "\n", with: " "),
                occurrence: output.matches.count
            ))
            searchStart = NSMaxRange(range)
        }
        return isCancelled() ? Page() : output
    }

    /// 该页第一处匹配（保留给已有调用方与测试）。
    func match(on index: Int, query: String, url: URL) -> PDFMatch? {
        matches(on: index, query: query, url: url, limit: 1).matches.first
    }
}

@MainActor @Observable
final class PDFSearchState {
    static let maxResults = 500

    var query = "" {
        didSet { term = query.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    private(set) var term = ""
    @ObservationIgnored private var generation = 0
    private(set) var results: [PDFMatch] = []
    private(set) var truncated = false
    private(set) var searching = false
    private(set) var selection: PDFMatch?
    var isPresented = false

    func choose(_ match: PDFMatch) {
        guard selection == nil else { return }
        // 点结果时可能还在逐页扫描。先结束本次查询，再让面板处理跳转和关闭。
        generation += 1
        searching = false
        query = ""
        results = []
        truncated = false
        selection = match
        isPresented = false
    }

    func find(pageCount: Int, debounce: Duration = .milliseconds(250),
              loadPage: (Int, String, Int) async -> PDFSearch.Page) async {
        guard !Task.isCancelled else { return }
        generation += 1
        let current = generation
        let keyword = term
        results = []
        truncated = false
        searching = !keyword.isEmpty && pageCount > 0
        guard searching else { return }
        defer {
            // 旧查询晚返回时不能结束新查询的加载状态（包括 A → B → A）。
            if current == generation { searching = false }
        }
        var isCurrent: Bool { !Task.isCancelled && current == generation && keyword == term }
        try? await Task.sleep(for: debounce)
        for index in 0..<pageCount {
            guard isCurrent else { return }
            let page = await loadPage(index, keyword, Self.maxResults - results.count)
            guard isCurrent else { return }
            if !page.matches.isEmpty { results.append(contentsOf: page.matches) }
            if page.hasMore {
                truncated = true
                return
            }
        }
    }
}

struct PDFSearchSheet: View {
    let url: URL?
    let pageCount: Int
    let select: (PDFMatch) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = PDFSearch()
    @State private var state = PDFSearchState()

    var body: some View {
        NavigationStack {
            List {
                // 列表行可能比面板活得更久，不让它持有搜索会话或阅读器回调。
                ForEach(state.results) { [weak state] match in
                    Button {
                        state?.choose(match)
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
                if !state.results.isEmpty {
                    Text(state.truncated
                         ? "结果过多，仅显示前 \(PDFSearchState.maxResults) 条"
                         : "共找到 \(state.results.count) 处匹配")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .overlay {
                if state.results.isEmpty {
                    if state.searching { ProgressView("正在搜索…") }
                    else if !state.term.isEmpty {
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
            .searchable(text: $state.query, isPresented: $state.isPresented,
                        placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索文中内容")
            .onAppear { state.isPresented = true }
            .onChange(of: state.selection) { _, match in
                guard let match else { return }
                select(match)
                dismiss()
            }
            .task(id: state.term) {
                guard let url else { return }
                await state.find(pageCount: pageCount) { index, term, remaining in
                    await search.matches(on: index, query: term, url: url, limit: remaining)
                }
            }
        }
    }
}
