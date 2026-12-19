import SwiftData
import XCTest

@testable import AIReader

final class ProcessingTaskRulesTests: XCTestCase {
    // MARK: - 进度

    func testProgressIsRatioAndClamped() {
        XCTAssertEqual(ProcessingTaskRules.progress(completed: 0, total: 4), 0)
        XCTAssertEqual(ProcessingTaskRules.progress(completed: 2, total: 4), 0.5)
        XCTAssertEqual(ProcessingTaskRules.progress(completed: 4, total: 4), 1)
        XCTAssertEqual(ProcessingTaskRules.progress(completed: 9, total: 4), 1)
        XCTAssertEqual(ProcessingTaskRules.progress(completed: -1, total: 4), 0)
    }

    func testProgressWithZeroTotalIsZero() {
        XCTAssertEqual(ProcessingTaskRules.progress(completed: 3, total: 0), 0)
        XCTAssertEqual(ProcessingTaskRules.progress(completed: 3, total: -2), 0)
    }

    // MARK: - 状态

    func testTerminalStates() {
        XCTAssertTrue(ProcessingTaskState.succeeded.isTerminal)
        XCTAssertTrue(ProcessingTaskState.failed.isTerminal)
        XCTAssertTrue(ProcessingTaskState.cancelled.isTerminal)
        XCTAssertFalse(ProcessingTaskState.queued.isTerminal)
        XCTAssertFalse(ProcessingTaskState.running.isTerminal)
    }

    func testFailureGoesBackToQueueWhileAttemptsRemain() {
        XCTAssertEqual(
            ProcessingTaskRules.stateAfterFailure(attemptCount: 1, maximumAttempts: 3),
            .queued
        )
        XCTAssertEqual(
            ProcessingTaskRules.stateAfterFailure(attemptCount: 2, maximumAttempts: 3),
            .queued
        )
        XCTAssertEqual(
            ProcessingTaskRules.stateAfterFailure(attemptCount: 3, maximumAttempts: 3),
            .failed
        )
    }

    func testCanRetryOnlyForRecoverableStatesWithinBudget() {
        XCTAssertTrue(ProcessingTaskRules.canRetry(state: .failed, attemptCount: 1, maximumAttempts: 3))
        XCTAssertTrue(ProcessingTaskRules.canRetry(state: .queued, attemptCount: 0, maximumAttempts: 3))
        XCTAssertTrue(ProcessingTaskRules.canRetry(state: .cancelled, attemptCount: 1, maximumAttempts: 3))
        XCTAssertFalse(ProcessingTaskRules.canRetry(state: .failed, attemptCount: 3, maximumAttempts: 3))
        XCTAssertFalse(ProcessingTaskRules.canRetry(state: .succeeded, attemptCount: 1, maximumAttempts: 3))
        XCTAssertFalse(ProcessingTaskRules.canRetry(state: .running, attemptCount: 1, maximumAttempts: 3))
    }

    // MARK: - 退避

    func testBackoffGrowsExponentiallyAndCaps() {
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 1), 2)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 2), 4)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 3), 8)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 4), 16)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 5), 32)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 6), 60)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 20), 60)
    }

    func testBackoffOfZeroAttemptsIsImmediate() {
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: 0), 0)
        XCTAssertEqual(ProcessingTaskRules.backoffDelay(forAttempt: -3), 0)
    }

    func testNextAttemptDateOffsetsByBackoff() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(
            ProcessingTaskRules.nextAttemptDate(after: 1, now: now),
            now.addingTimeInterval(2)
        )
        XCTAssertEqual(
            ProcessingTaskRules.nextAttemptDate(after: 3, now: now),
            now.addingTimeInterval(8)
        )
    }

    func testQueuedTaskWaitsForBackoffWindow() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(ProcessingTaskRules.isReady(state: .queued, nextAttemptAt: now.addingTimeInterval(5), now: now))
        XCTAssertTrue(ProcessingTaskRules.isReady(state: .queued, nextAttemptAt: now.addingTimeInterval(-1), now: now))
        XCTAssertTrue(ProcessingTaskRules.isReady(state: .queued, nextAttemptAt: nil, now: now))
        // 只有排队中的任务需要等退避；其它状态按原样返回。
        XCTAssertTrue(ProcessingTaskRules.isReady(state: .running, nextAttemptAt: now.addingTimeInterval(5), now: now))
        XCTAssertFalse(ProcessingTaskRules.isReady(state: .failed, nextAttemptAt: nil, now: now))
    }
}

@MainActor
final class ProcessingTaskStoreTests: XCTestCase {
    /// 容器必须活到测试结束：ModelContext 依赖 ModelContainer，
    /// 只解构出 store 而把容器丢给 `_` 会让它在 fetch 时 trap。
    private struct Harness {
        let container: ModelContainer
        let store: ProcessingTaskStore
        let bookID: UUID
    }

    private func makeHarness() throws -> Harness {
        let container = try ModelContainer(
            for: Book.self, ReadingProgress.self, ReadingBookmark.self,
            ShelfGroup.self, ProcessingTask.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let bookID = UUID()
        return Harness(
            container: container,
            store: ProcessingTaskStore(context: container.mainContext),
            bookID: bookID
        )
    }

    func testBeginReusesTheSameRecordForABook() throws {
        let harness = try makeHarness()

        let first = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)
        let second = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)

        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(second.attemptCount, 2)
        XCTAssertEqual(second.state, .running)
    }

    func testDifferentKindsKeepSeparateRecords() throws {
        let harness = try makeHarness()

        let parsing = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)
        let translation = try harness.store.begin(kind: .translation, bookID: harness.bookID)

        XCTAssertNotEqual(parsing.id, translation.id)
        XCTAssertEqual(parsing.attemptCount, 1)
        XCTAssertEqual(translation.attemptCount, 1)
    }

    func testSucceedMarksTerminalState() throws {
        let harness = try makeHarness()
        let task = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)

        try harness.store.succeed(task)

        XCTAssertEqual(task.state, .succeeded)
        XCTAssertEqual(task.progress, 1)
        XCTAssertNil(task.errorMessage)
        XCTAssertNil(task.nextAttemptAt)
    }

    func testFailureSchedulesRetryWhileBudgetRemains() throws {
        let harness = try makeHarness()
        let task = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)

        try harness.store.fail(task, error: "解析失败")

        XCTAssertEqual(task.state, .queued)
        XCTAssertEqual(task.errorMessage, "解析失败")
        XCTAssertNotNil(task.nextAttemptAt)
        XCTAssertTrue(harness.store.canRetry(task))
    }

    func testFailureStopsRetryingAfterLastAttempt() throws {
        let harness = try makeHarness()
        var store = harness.store
        var time = Date(timeIntervalSince1970: 100)
        store.now = { time }
        let task = try store.begin(kind: .documentParsing, bookID: harness.bookID)
        try store.fail(task, error: "第一次")
        for delay in [2.0, 4.0] {
            time.addTimeInterval(delay - 0.1)
            XCTAssertThrowsError(try store.begin(kind: .documentParsing, bookID: harness.bookID))
            time.addTimeInterval(0.1)
            let retry = try store.begin(kind: .documentParsing, bookID: harness.bookID)
            try store.fail(retry, error: "重试失败")
        }
        XCTAssertThrowsError(try store.begin(kind: .documentParsing, bookID: harness.bookID))

        XCTAssertEqual(task.attemptCount, 3)
        XCTAssertEqual(task.state, .failed)
        XCTAssertNil(task.nextAttemptAt)
        XCTAssertFalse(harness.store.canRetry(task))
    }

    func testCancelIsTerminalAndSucceededIsNotRetryable() throws {
        let harness = try makeHarness()
        let task = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)
        try harness.store.cancel(task)
        XCTAssertEqual(task.state, .cancelled)
        XCTAssertNil(task.nextAttemptAt)

        let succeeded = try harness.store.begin(kind: .translation, bookID: harness.bookID)
        try harness.store.succeed(succeeded)
        XCTAssertFalse(harness.store.canRetry(succeeded))
    }

    func testDeleteTasksRemovesOnlyTasksBelongingToBook() throws {
        let harness = try makeHarness()
        let otherBookID = UUID()
        let first = try harness.store.begin(kind: .documentParsing, bookID: harness.bookID)
        let second = try harness.store.begin(kind: .speechSynthesis, bookID: harness.bookID)
        let other = try harness.store.begin(kind: .translation, bookID: otherBookID)

        try harness.store.deleteTasks(for: harness.bookID)

        XCTAssertNil(first.modelContext)
        XCTAssertNil(second.modelContext)
        XCTAssertNotNil(other.modelContext)
        XCTAssertEqual(try harness.store.task(for: .translation, bookID: otherBookID)?.id, other.id)
    }

    func testCreationFailureIsRecoverableAndRetryCanSucceed() throws {
        var attempt = 0
        let bootstrap = AppModelContainerBootstrap {
            attempt += 1
            guard attempt > 1 else { throw TestFailure.unavailable }
            return try Self.makeInMemoryContainer()
        }

        XCTAssertNil(bootstrap.container)
        XCTAssertNotNil(bootstrap.errorMessage)

        bootstrap.retry()

        XCTAssertNotNil(bootstrap.container)
        XCTAssertNil(bootstrap.errorMessage)
        XCTAssertEqual(attempt, 2)
    }

    func testRetryFailureKeepsRecoveryState() {
        let bootstrap = AppModelContainerBootstrap {
            throw TestFailure.unavailable
        }

        bootstrap.retry()

        XCTAssertNil(bootstrap.container)
        XCTAssertNotNil(bootstrap.errorMessage)
    }

    private static func makeInMemoryContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Book.self,
            ReadingProgress.self,
            ReadingBookmark.self,
            ShelfGroup.self,
            ProcessingTask.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private enum TestFailure: LocalizedError {
        case unavailable

        var errorDescription: String? { "test container unavailable" }
    }

}
