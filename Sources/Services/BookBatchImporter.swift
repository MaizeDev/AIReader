import Foundation

/// 批量导入：同时处理几本，而不是一本接一本。
///
/// 每本书分两步：先复制并算指纹（遇到 iCloud 文件会在这里等下载），
/// 发现重复就立刻丢掉，否则再解析书名和封面。
/// 去重集合只在主线程读写，两本相同的书同时导入也不会都通过。
@MainActor
struct BookBatchImporter {
    /// 同时处理的书数量。
    static let maxConcurrent = 3

    enum Outcome: Sendable {
        case imported(ImportedBookMetadata)
        case duplicate(title: String, fingerprint: String? = nil)
        case failed(fileName: String, reason: String)
    }

    private struct IndexedOutcome: Sendable {
        let index: Int
        let outcome: Outcome
    }

    @MainActor
    private final class FingerprintSet {
        private var values: Set<String>

        init(_ values: Set<String>) { self.values = values }

        func contains(_ value: String) -> Bool { values.contains(value) }
        func insert(_ value: String) { values.insert(value) }
        func remove(_ value: String) { values.remove(value) }
    }

    private let service = BookImportService()

    /// 返回与 `urls` 同样顺序的结果。`onProgress` 每完成一本调用一次，参数是已完成数量。
    func run(
        urls: [URL],
        knownFingerprints: Set<String>,
        onProgress: (Int) -> Void
    ) async -> [Outcome] {
        guard !urls.isEmpty else { return [] }
        service.startDownloads(for: urls)

        let known = FingerprintSet(knownFingerprints)
        let service = self.service
        var outcomes = [Outcome?](repeating: nil, count: urls.count)
        var nextIndex = 0
        var completed = 0

        await withTaskGroup(of: IndexedOutcome.self) { group in
            while nextIndex < min(Self.maxConcurrent, urls.count) {
                let index = nextIndex
                let url = urls[index]
                nextIndex += 1
                group.addTask {
                    await BookBatchImporter.processIndexed(index, url: url, service: service, known: known)
                }
            }
            while let finished = await group.next() {
                outcomes[finished.index] = finished.outcome
                completed += 1
                onProgress(completed)
                if nextIndex < urls.count {
                    let index = nextIndex
                    let url = urls[index]
                    nextIndex += 1
                    group.addTask {
                        await BookBatchImporter.processIndexed(index, url: url, service: service, known: known)
                    }
                }
            }
        }

        return outcomes.enumerated().map { index, outcome in
            outcome ?? .failed(fileName: urls[index].lastPathComponent, reason: "导入被中断。")
        }
    }

    private static func processIndexed(
        _ index: Int,
        url: URL,
        service: BookImportService,
        known: FingerprintSet
    ) async -> IndexedOutcome {
        IndexedOutcome(index: index, outcome: await process(url, service: service, known: known))
    }

    private static func process(
        _ url: URL,
        service: BookImportService,
        known: FingerprintSet
    ) async -> Outcome {
        do {
            let staged = try await service.stage(from: url)
            if let fingerprint = staged.fingerprint {
                // 检查和登记之间没有 await，同一时刻只有一本能占用这个指纹。
                if known.contains(fingerprint) {
                    service.discard(staged)
                    return .duplicate(title: url.deletingPathExtension().lastPathComponent, fingerprint: fingerprint)
                }
                known.insert(fingerprint)
            }
            do {
                return .imported(try await service.finish(staged))
            } catch {
                if let fingerprint = staged.fingerprint { known.remove(fingerprint) }
                throw error
            }
        } catch {
            return .failed(fileName: url.lastPathComponent, reason: error.localizedDescription)
        }
    }
}
