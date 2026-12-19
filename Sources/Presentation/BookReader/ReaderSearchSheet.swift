import SwiftUI

/// 输入变化时同步清空旧结果；即使 A → B → A，也不接受第一次 A 的迟到回调。
@MainActor @Observable
final class ReaderSearchState {
    struct Request: Equatable {
        let query: String
        let generation: Int
        let index: DocumentIndex

        // 不逐句比较，也不假定同一本书重建索引后内容不变。快照共享不可变数组。
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.generation == rhs.generation && lhs.query == rhs.query &&
                lhs.index.sentences.isTriviallyIdentical(to: rhs.index.sentences)
        }
    }

    var query = "" {
        didSet {
            guard query != oldValue else { return }
            generation &+= 1
            active = nil
            results = nil
        }
    }
    private var generation = 0
    private var active: Request?
    private var results: [ReaderSearchHit]?

    func request(in index: DocumentIndex) -> Request {
        Request(query: query.trimmingCharacters(in: .whitespacesAndNewlines), generation: generation, index: index)
    }

    func hits(for request: Request) -> [ReaderSearchHit]? {
        active == request ? results : nil
    }

    func run(_ request: Request, debounce: Duration = .milliseconds(150),
             scan: (String, DocumentIndex) async throws -> [ReaderSearchHit] = ReaderSearchService.search) async {
        guard !Task.isCancelled, request.generation == generation else { return }
        active = request
        results = nil
        guard !request.index.isEmpty, !request.query.isEmpty else { return }
        do {
            try await Task.sleep(for: debounce)
            guard !Task.isCancelled, active == request else { return }
            let hits = try await scan(request.query, request.index)
            guard !Task.isCancelled, active == request else { return }
            results = hits
        } catch {
            // 延时或扫描被取消，不能把它当作「无结果」发布。
            return
        }
    }
}

struct ReaderSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let index: DocumentIndex
    let bookTitle: String
    let isPreparing: Bool
    let unavailableReason: String?
    let select: (ReaderSearchHit) -> Void

    @State private var search = ReaderSearchState()
    @FocusState private var focused: Bool

    var body: some View {
        let request = search.request(in: index)
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                if index.isEmpty {
                    if isPreparing {
                        ProgressView("正在整理正文…").frame(maxHeight: .infinity)
                    } else {
                        ContentUnavailableView("这本书暂时无法搜索", systemImage: "magnifyingglass",
                                               description: Text(unavailableReason ?? "未找到可搜索的正文。"))
                    }
                } else if request.query.isEmpty {
                    ContentUnavailableView("搜索这本书", systemImage: "magnifyingglass",
                                           description: Text("输入关键词，在正文中查找句子。"))
                } else if let hits = search.hits(for: request) {
                    if hits.isEmpty {
                        ContentUnavailableView("没有找到“\(request.query)”", systemImage: "magnifyingglass",
                                               description: Text("换个关键词或减少字数再试。"))
                    } else {
                        if hits.count == ReaderSearchService.maximumHits {
                            Text("显示前 \(hits.count) 处匹配，可输入更多文字缩小范围。")
                                .font(.footnote).foregroundStyle(.secondary)
                                .padding(.horizontal, Spacing.md)
                        }
                        resultList(hits, for: request)
                    }
                } else {
                    ProgressView("正在搜索…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("搜索书籍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear { focused = true }
        .task(id: request) {
            await search.run(request)
        }
    }

    private func resultList(_ hits: [ReaderSearchHit], for request: ReaderSearchState.Request) -> some View {
        List(hits) { hit in
            Button {
                guard search.hits(for: request) != nil else { return }
                select(hit)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(hit.chapter ?? bookTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(hit.before)\(Text(hit.match).bold().underline())\(hit.after)")
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
    }

    private var searchField: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("在本书中搜索", text: $search.query)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !search.query.isEmpty {
                Button {
                    search.query = ""
                } label: {
                    Label("清除搜索", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Spacing.md)
        .frame(minHeight: 44)
        .background(.primary.opacity(0.07), in: Capsule())
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.xs)
    }
}
