import Foundation
import Observation

/// 输入与筛选只重置列表。仅点按查询或分页时才发出匿名请求。
@MainActor
@Observable
final class FishVoiceSearch {
    // 键盘收起时 TextField 可能回写相同的值，不能取消刚提交的查询。
    var query = "" { didSet { if query != oldValue { reset() } } }
    var chineseOnly = true { didSet { if chineseOnly != oldValue { reset() } } }
    private(set) var voices: [FishVoice] = []
    private(set) var nextPage: Int? = 1
    private(set) var limited = false
    private(set) var error: String?
    private(set) var loading = false
    @ObservationIgnored private var task: Task<Void, Never>?
    private let catalog: any FishVoiceSearching

    init(catalog: any FishVoiceSearching = FishVoiceCatalog()) {
        self.catalog = catalog
    }

    var emptyResultsMessage: String? {
        guard !loading, error == nil, voices.isEmpty, nextPage != 1 else { return nil }
        if nextPage != nil { return "已加载的页面暂无符合条件的音色，可继续加载。" }
        if limited { return "已加载的页面暂无符合条件的音色。" }
        return "暂未找到符合条件的音色"
    }

    func reset() {
        task?.cancel()
        task = nil
        voices = []
        nextPage = 1
        limited = false
        loading = false
        error = nil
    }

    func loadNext() {
        guard !loading, let page = nextPage else { return }
        guard !query.localizedCaseInsensitiveContains("sk-fish-") else {
            error = "请勿在公开搜索中输入 API Key。"
            return
        }
        loading = true
        error = nil
        task = Task { [weak self, catalog, query, chineseOnly] in
            do {
                try Task.checkCancellation()
                let result = try await catalog.search(query: query, chineseOnly: chineseOnly, page: page)
                guard let self, !Task.isCancelled else { return }
                voices = result.appending(to: voices)
                nextPage = result.nextPage
                limited = result.windowLimited && result.nextPage == nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = (error as? FishVoiceSearchError ?? .unavailable).localizedDescription
            }
            self?.loading = false
        }
    }
}
