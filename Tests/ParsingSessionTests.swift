import SwiftData
import XCTest
@testable import AIReader

@MainActor
final class ParsingSessionTests: XCTestCase {
    func testFailedSaveRollsBackAndReportsStorageIssue() async throws {
        let container = try ModelContainer(for: ProcessingTask.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = ProcessingTaskStore(context: ModelContext(container), persist: { _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })
        var message: String?
        await ParsingSession().start(store: store, bookID: UUID()) { "未执行" } completion: { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }.value
        XCTAssertEqual(message, ProcessingTaskStore.Issue.storage.localizedDescription)
        XCTAssertFalse(store.context.hasChanges)
    }

    func testReopenAfterSuccessStartsFreshAndEarlyRetryDoesNotRun() async throws {
        let container = try ModelContainer(for: ProcessingTask.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = ProcessingTaskStore(context: container.mainContext)
        let book = UUID()
        let session = ParsingSession()
        for _ in 0..<3 {
            await session.start(store: store, bookID: book) { "缓存" } completion: { result in
                XCTAssertEqual(try? result.get(), "缓存")
            }.value
        }
        await session.start(store: store, bookID: book) { () throws -> String in
            throw CocoaError(.fileReadCorruptFile)
        } completion: { _ in }.value
        let row = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<ProcessingTask>()).first)
        XCTAssertEqual(row.attemptCount, 1)
        XCTAssertEqual(row.state, .queued)
        await session.start(store: store, bookID: book) { () -> String in "不应执行" } completion: { result in
            XCTAssertNil(try? result.get())
        }.value
        XCTAssertEqual(row.state, .queued)
    }

    func testExitAndImmediateReopenIgnoreLateResult() async throws {
        let container = try ModelContainer(for: ProcessingTask.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = ProcessingTaskStore(context: container.mainContext)
        let book = UUID()
        let session = ParsingSession()
        let (started, signal) = AsyncStream<Void>.makeStream()
        let gate = SlowParser()
        var applied: [String] = []
        let old = session.start(store: store, bookID: book) {
            await gate.wait(signal)
            return "旧内容"
        } completion: { result in
            if let text = try? result.get() { applied.append(text) }
        }
        for await _ in started { break }
        session.cancel()
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<ProcessingTask>()).first?.state, .cancelled)
        let fresh = ParsingSession()
        let current = fresh.start(store: store, bookID: book) { "新内容" } completion: { result in
            if let text = try? result.get() { applied.append(text) }
        }
        await current.value
        await gate.release()
        await old.value
        let cancelled = await gate.wasCancelled
        XCTAssertTrue(cancelled)
        XCTAssertEqual(applied, ["新内容"])
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<ProcessingTask>()).first?.state, .succeeded)
    }
}

private actor SlowParser {
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var wasCancelled = false

    func wait(_ signal: AsyncStream<Void>.Continuation) async {
        await withCheckedContinuation {
            continuation = $0
            signal.yield(())
        }
        wasCancelled = Task.isCancelled
    }

    func release() { continuation?.resume() }
}
