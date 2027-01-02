import XCTest

@testable import AIReader

@MainActor
final class EPUBAnchorResolutionGateTests: XCTestCase {
    func testOlderResultCannotOverrideNewerPageEvenWhenOperationIgnoresCancellation() async {
        let gate = EPUBAnchorResolutionGate()
        let old = SuspendedResolution()
        let started = expectation(description: "old request entered WebKit")
        var applied: [Int] = []
        let first = gate.resolve({
            await old.run(started: started)
        }, apply: { applied.append(contentsOf: $0.map(\.offset)) })
        await fulfillment(of: [started], timeout: 2)
        let second = gate.resolve({ [epubVisibleTestAnchor(20)] }, apply: { applied.append(contentsOf: $0.map(\.offset)) })
        await second.value
        old.finish([epubVisibleTestAnchor(10)])
        await first.value
        XCTAssertEqual(applied, [20])
    }

    func testInvalidationWithoutReplacementRejectsLateResult() async {
        // 退出、程序 go 开始、换书、朗读位置/字号/尺寸变化均走这个入口。
        let gate = EPUBAnchorResolutionGate()
        let pending = SuspendedResolution()
        let started = expectation(description: "request running")
        var applied = false
        let task = gate.resolve({ await pending.run(started: started) }, apply: { _ in applied = true })
        await fulfillment(of: [started], timeout: 2)
        gate.invalidate()
        pending.finish([epubVisibleTestAnchor(0)])
        await task.value
        XCTAssertFalse(applied)
    }

    func testCancelledTaskDoesNotPublishEvenWithoutNewGeneration() async {
        let gate = EPUBAnchorResolutionGate()
        let pending = SuspendedResolution()
        let started = expectation(description: "request running")
        var applied = false
        let task = gate.resolve({ await pending.run(started: started) }, apply: { _ in applied = true })
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        pending.finish([epubVisibleTestAnchor(0)])
        await task.value
        XCTAssertFalse(applied)
    }

    func testOldCompletionCannotClearOrPublishOverNewPendingRequest() async {
        let gate = EPUBAnchorResolutionGate()
        let old = SuspendedResolution()
        let latest = SuspendedResolution()
        let oldStarted = expectation(description: "old request running")
        let newStarted = expectation(description: "new request running")
        var applied = false
        let first = gate.resolve({ await old.run(started: oldStarted) }, apply: { _ in applied = true })
        await fulfillment(of: [oldStarted], timeout: 2)
        let second = gate.resolve({ await latest.run(started: newStarted) }, apply: { _ in applied = true })
        await fulfillment(of: [newStarted], timeout: 2)
        old.finish([epubVisibleTestAnchor(0)])
        await first.value
        // 若旧请求把新 task 清空，本次 invalidate 将不能取消新请求；代次仍须兜底。
        gate.invalidate()
        latest.finish([epubVisibleTestAnchor(20)])
        await second.value
        XCTAssertFalse(applied)
    }

    func testFailedEvaluationDoesNotApplyAndNextRequestStillWorks() async {
        let gate = EPUBAnchorResolutionGate()
        var applied: [Int] = []
        let failed = gate.resolve({ nil }, apply: { _ in XCTFail("failed evaluation applied") })
        await failed.value
        let valid = gate.resolve({ [epubVisibleTestAnchor(30)] }, apply: { applied = $0.map(\.offset) })
        await valid.value
        XCTAssertEqual(applied, [30])
    }
}

@MainActor
private final class SuspendedResolution {
    private var continuation: CheckedContinuation<[EPUBSpeechAnchor]?, Never>?

    func run(started: XCTestExpectation) async -> [EPUBSpeechAnchor]? {
        await withCheckedContinuation {
            continuation = $0
            started.fulfill()
        }
    }

    func finish(_ value: [EPUBSpeechAnchor]?) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
