import XCTest

@testable import AIReader

final class ImportReportTests: XCTestCase {
    func testSummaryListsEachOutcome() {
        var report = ImportReport()
        report.append(.imported(title: "甲"))
        report.append(.imported(title: "乙"))
        report.append(.duplicate(title: "丙"))
        report.append(.failed(fileName: "broken.epub", reason: "文件已损坏"))

        XCTAssertEqual(report.importedCount, 2)
        XCTAssertEqual(report.duplicateCount, 1)
        XCTAssertEqual(report.failureCount, 1)
        XCTAssertEqual(report.summary, "导入 2 本 · 1 本已在书架 · 1 本失败")
        XCTAssertEqual(report.importedTitles, ["甲", "乙"])
        XCTAssertEqual(report.duplicates, ["丙"])
        XCTAssertEqual(report.failures.first?.fileName, "broken.epub")
    }

    func testTitlePrefersFailureClaim() {
        var report = ImportReport()
        report.append(.imported(title: "甲"))
        report.append(.failed(fileName: "b.pdf", reason: "无法读取"))
        XCTAssertEqual(report.title, "部分书籍导入失败")
    }

    func testTitleWhenNothingNewWasAdded() {
        var report = ImportReport()
        report.append(.duplicate(title: "甲"))
        XCTAssertEqual(report.title, "没有导入新书")
    }

    func testTitleWhenEverythingWorked() {
        var report = ImportReport()
        report.append(.imported(title: "甲"))
        report.append(.imported(title: "乙"))
        XCTAssertEqual(report.title, "导入完成")
    }

    func testEmptyReportHasNoSummary() {
        let report = ImportReport()
        XCTAssertTrue(report.isEmpty)
        XCTAssertEqual(report.summary, "")
        XCTAssertEqual(report.title, "没有导入新书")
    }

    func testSingleOutcomeIsFlagged() {
        var single = ImportReport()
        single.append(.imported(title: "甲"))
        XCTAssertTrue(single.isSingleOutcome)

        var many = ImportReport()
        many.append(.imported(title: "甲"))
        many.append(.duplicate(title: "乙"))
        XCTAssertFalse(many.isSingleOutcome)
    }

    func testFailedItemFallsBackToFileName() {
        let failure = ImportItemResult.failed(fileName: "扫描件.pdf", reason: "没有文本层")
        XCTAssertEqual(failure.displayName, "扫描件.pdf")
    }

    func testSummaryIncludesPendingCleanupHint() {
        var report = ImportReport()
        report.append(.imported(title: "甲"))
        report.pendingCleanupCount = 2

        XCTAssertEqual(report.summary, "导入 1 本 · 还有 2 个副本未删除，下次导入时重试清理")
        XCTAssertTrue(report.summary.contains("下次导入时重试清理"))
    }

    func testOrderOfResultsIsPreserved() {
        var report = ImportReport()
        report.append(.failed(fileName: "a.txt", reason: "x"))
        report.append(.imported(title: "乙"))
        report.append(.duplicate(title: "丙"))

        XCTAssertEqual(report.results.map(\.displayName), ["a.txt", "乙", "丙"])
    }

    func testFriendlyReasonPassesThroughBookImportError() {
        XCTAssertEqual(BookBatchImporter.friendlyReason(BookImportError.unsupportedFormat),
                       "请选择 EPUB、PDF 或 TXT 文件。")
        XCTAssertEqual(BookBatchImporter.friendlyReason(BookImportError.unableToReadPDF),
                       "无法读取这个 PDF 文件。请确认文件未损坏。")
        XCTAssertEqual(BookBatchImporter.friendlyReason(BookImportError.passwordProtectedPDF),
                       "这个 PDF 受密码保护，暂时无法添加。")
    }

    func testFriendlyReasonMapsMissingFileAndEncodingCocoaErrors() {
        XCTAssertEqual(BookBatchImporter.friendlyReason(CocoaError(.fileReadNoSuchFile)),
                       "无法读取文件，可能已被移动或删除。")
        XCTAssertEqual(BookBatchImporter.friendlyReason(CocoaError(.fileReadUnknown)),
                       "无法读取文件，可能已被移动或删除。")
        XCTAssertEqual(BookBatchImporter.friendlyReason(CocoaError(.fileReadInapplicableStringEncoding)),
                       "文本编码无法识别，请转换为 UTF-8 后重试。")
    }

    func testFriendlyReasonFallsBackToLocalizedDescription() {
        let error = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "原样描述"])
        XCTAssertEqual(BookBatchImporter.friendlyReason(error), "原样描述")
    }
}
