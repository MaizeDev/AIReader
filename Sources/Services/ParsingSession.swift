import Foundation

@MainActor
final class ParsingSession {
    private var cancelCurrent: (() -> Void)?

    func cancel() {
        cancelCurrent?()
        cancelCurrent = nil
    }

    @discardableResult
    func start<Value: Sendable>(
        store: ProcessingTaskStore, bookID: UUID,
        parse: @escaping @Sendable () async throws -> Value,
        completion: @escaping (Result<Value, Error>) -> Void
    ) -> Task<Void, Never> {
        cancel()
        let record: ProcessingTask
        do {
            record = try store.begin(kind: .documentParsing, bookID: bookID)
        } catch {
            completion(.failure(error))
            return Task {}
        }
        let worker = Task.detached(priority: .userInitiated, operation: parse)
        let current = Task { @MainActor in
            let result = await worker.result
            guard !Task.isCancelled else { return }
            cancelCurrent = nil
            do {
                switch result {
                case .success: try store.succeed(record)
                case .failure(let error): try store.fail(record, error: error.localizedDescription)
                }
                completion(result)
            } catch {
                completion(.failure(error))
            }
        }
        // 离页时同步结束记录，避免旧任务迟到后取消刚重开的同书任务。
        cancelCurrent = {
            current.cancel()
            worker.cancel()
            do { try store.cancel(record) } catch { completion(.failure(error)) }
        }
        return current
    }
}
