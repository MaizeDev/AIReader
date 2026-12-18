import SwiftData
import XCTest
@testable import AIReader

@MainActor
final class ParsingSessionTests: XCTestCase {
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
