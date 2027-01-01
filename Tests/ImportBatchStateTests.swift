import XCTest

@testable import AIReader

final class ImportBatchStateTests: XCTestCase {
    private func report(_ results: [ImportItemResult], cleanup: Int = 0) -> ImportReport {
        var value = ImportReport()
        for result in results { value.append(result) }
        value.pendingCleanupCount = cleanup
        return value
    }

    func testSingleCleanSuccessReturnsNoticeAndEndsProgress() {
        var state = ImportBatchState()
        let id = state.begin(total: 1)
        XCTAssertEqual(state.progress?.completed, 0)
        XCTAssertEqual(state.progress?.total, 1)
        XCTAssertEqual(state.finish(id, report: report([.imported(title: "甲")])), "甲")
        XCTAssertNil(state.report)
        XCTAssertNil(state.progress)
    }

    func testProgressIncludesFinishedBatchesUntilAllCommitsComplete() {
        var state = ImportBatchState()
        let a = state.begin(total: 2)
        let b = state.begin(total: 1)
        state.update(a, completed: 1)
        XCTAssertEqual(state.progress?.completed, 1)
        XCTAssertEqual(state.progress?.total, 3)
        XCTAssertNil(state.finish(a, report: report([.imported(title: "甲"), .imported(title: "乙")])))
        XCTAssertEqual(state.progress?.completed, 2)
        XCTAssertNil(state.report)
        state.update(b, completed: 1)
        XCTAssertEqual(state.progress?.completed, 3)
        XCTAssertNotNil(state.progress)
        XCTAssertNil(state.finish(b, report: report([.imported(title: "丙")])))
        XCTAssertNil(state.progress)
        XCTAssertEqual(state.report?.importedTitles, ["甲", "乙", "丙"])
    }

    func testReverseCompletionKeepsFailureAndSelectionOrder() {
        var state = ImportBatchState()
        let a = state.begin(total: 2)
        let b = state.begin(total: 1)
        let first: [ImportItemResult] = [.failed(fileName: "坏书", reason: "读取失败"), .duplicate(title: "旧书")]
        _ = state.finish(b, report: report([.imported(title: "新书")], cleanup: 4))
        XCTAssertNil(state.report)
        _ = state.finish(a, report: report(first, cleanup: 1))
        XCTAssertEqual(state.report?.results, first + [.imported(title: "新书")])
        XCTAssertEqual(state.report?.pendingCleanupCount, 1)
    }

    func testUnacknowledgedReportSurvivesNextSingleSuccessWithCurrentCleanup() {
        var state = ImportBatchState()
        let a = state.begin(total: 1)
        let failure = ImportItemResult.failed(fileName: "坏书", reason: "保存失败")
        _ = state.finish(a, report: report([failure], cleanup: 5))
        let b = state.begin(total: 1)
        XCTAssertEqual(state.report?.results, [failure])
        XCTAssertNil(state.finish(b, report: report([.imported(title: "新书")], cleanup: 0)))
        XCTAssertEqual(state.report?.results, [failure, .imported(title: "新书")])
        XCTAssertEqual(state.report?.pendingCleanupCount, 0)
    }

    func testExplicitDismissalDuringNewImportDoesNotResurrectOldReport() {
        var state = ImportBatchState()
        let a = state.begin(total: 1)
        _ = state.finish(a, report: report([.failed(fileName: "坏书", reason: "失败")]))
        let b = state.begin(total: 1)
        state.dismissReport()
        XCTAssertEqual(state.finish(b, report: report([.imported(title: "新书")])), "新书")
        XCTAssertNil(state.report)
    }

    func testLateCallbacksAndRepeatedFinishCannotAlterNewSession() {
        var state = ImportBatchState()
        let a = state.begin(total: 1)
        _ = state.finish(a, report: report([.imported(title: "甲")]))
        let b = state.begin(total: 1)
        state.update(a, completed: 100)
        XCTAssertNil(state.finish(a, report: report([.failed(fileName: "迟到", reason: "忽略")], cleanup: 9)))
        XCTAssertEqual(state.progress?.completed, 0)
        XCTAssertEqual(state.progress?.total, 1)
        XCTAssertEqual(state.finish(b, report: report([.imported(title: "乙")])), "乙")
        XCTAssertNil(state.report)
    }

    func testThirdBatchJoinsAfterFirstFinishesAndProgressDoesNotRegress() {
        var state = ImportBatchState()
        let a = state.begin(total: 1)
        let b = state.begin(total: 2)
        _ = state.finish(a, report: report([.imported(title: "甲")]))
        let c = state.begin(total: 1)
        state.update(b, completed: 1)
        state.update(b, completed: 0)
        state.update(c, completed: -1)
        XCTAssertEqual(state.progress?.completed, 2)
        XCTAssertEqual(state.progress?.total, 4)
        state.update(b, completed: 100)
        _ = state.finish(c, report: report([.failed(fileName: "丙", reason: "失败")]))
        state.update(c, completed: 0)
        _ = state.finish(c, report: report([.imported(title: "迟到")]))
        XCTAssertEqual(state.progress?.completed, 4)
        _ = state.finish(b, report: report([.duplicate(title: "乙"), .imported(title: "丁")]))
        XCTAssertEqual(state.report?.results, [.imported(title: "甲"), .duplicate(title: "乙"),
                                              .imported(title: "丁"), .failed(fileName: "丙", reason: "失败")])
        XCTAssertNil(state.progress)
    }

    func testFailureDuplicateCleanupAndMultiFileSuccessKeepReport() {
        let examples = [report([.failed(fileName: "坏书", reason: "失败")]), report([.duplicate(title: "旧书")]),
                        report([.imported(title: "新书")], cleanup: 2),
                        report([.imported(title: "甲"), .imported(title: "乙")])]
        for expected in examples {
            var state = ImportBatchState()
            let id = state.begin(total: expected.results.count)
            XCTAssertNil(state.finish(id, report: expected))
            XCTAssertEqual(state.report, expected)
            XCTAssertNil(state.progress)
        }
    }
}
