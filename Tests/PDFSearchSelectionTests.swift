import PDFKit
import XCTest

@testable import AIReader

/// 与 PDFPages.Coordinator.changed 相同的页变更清理，接收真实 PDFKit 通知。
@MainActor
private final class PageSelectionObserver: NSObject {
    let document: PDFDocument
    var pages: [Int] = []
    var selectedTextAtChange: [String?] = []

    init(view: PDFView, document: PDFDocument) {
        self.document = document
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)),
                                               name: .PDFViewPageChanged, object: view)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func changed(_ notification: Notification) {
        guard let view = notification.object as? PDFView, let page = view.currentPage else { return }
        let index = document.index(for: page)
        guard index < document.pageCount else { return }
        pages.append(index)
        selectedTextAtChange.append(view.currentSelection?.string)
        view.clearSelection()
    }
}

@MainActor
final class PDFSearchSelectionTests: XCTestCase {
    private func reader() throws -> (ContinuousPDFView, PDFDocument, PageSelectionObserver) {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let data = renderer.pdfData { context in
            for index in 1...5 {
                context.beginPage()
                ("Page \(index) echo echo" as NSString).draw(at: CGPoint(x: 50, y: 50), withAttributes: nil)
            }
        }
        let document = try XCTUnwrap(PDFDocument(data: data))
        let view = ContinuousPDFView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        view.display(document)
        view.layoutIfNeeded()
        view.go(to: try XCTUnwrap(document.page(at: 0)))
        return (view, document, PageSelectionObserver(view: view, document: document))
    }

    private func match(_ document: PDFDocument, page: Int, query: String, occurrence: Int = 0) throws -> PDFMatch {
        let text = try XCTUnwrap(document.page(at: page)?.string)
        let results = PDFSearch.scan(text as NSString, on: page, query: query, limit: 10).matches
        return try XCTUnwrap(results.dropFirst(occurrence).first)
    }

    private func assertSelection(_ view: PDFView, document: PDFDocument, match: PDFMatch,
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let page = try XCTUnwrap(document.page(at: match.page), file: file, line: line)
        let selection = try XCTUnwrap(view.currentSelection, file: file, line: line)
        XCTAssertTrue(view.currentPage === page, file: file, line: line)
        XCTAssertEqual(selection.string, page.selection(for: match.range)?.string, file: file, line: line)
        XCTAssertEqual(selection.pages.count, 1, file: file, line: line)
        XCTAssertTrue(selection.pages.first === page, file: file, line: line)
        XCTAssertEqual(selection.numberOfTextRanges(on: page), 1, file: file, line: line)
        guard selection.numberOfTextRanges(on: page) == 1 else { return }
        XCTAssertEqual(selection.range(at: 0, on: page), match.range, file: file, line: line)
    }

    func testCrossPageSearchKeepsHighlightAfterPageNotification() async throws {
        let (view, document, observer) = try reader()
        for (page, animate) in [(3, false), (1, true)] {
            let result = try match(document, page: page, query: "Page \(page + 1)")
            let previousEvents = observer.pages.count
            XCTAssertTrue(view.select(result, animate: animate))
            XCTAssertGreaterThan(observer.pages.count, previousEvents, "必须实际执行跨页清理，不能仅测裸 PDFView")
            XCTAssertEqual(observer.pages.last, page)
            print("R2-13 pageChanged selectedText=\(String(describing: observer.selectedTextAtChange.last))")
            try assertSelection(view, document: document, match: result)
            try await Task.sleep(for: .milliseconds(200))
            try assertSelection(view, document: document, match: result)
        }
        withExtendedLifetime(observer) {}
    }

    func testOrdinaryPageChangeClearsSearchAndManualSelection() async throws {
        let (view, document, observer) = try reader()
        let result = try match(document, page: 3, query: "echo", occurrence: 1)
        XCTAssertTrue(view.select(result, animate: false))
        try assertSelection(view, document: document, match: result)
        let count = observer.pages.count
        view.go(to: try XCTUnwrap(document.page(at: 2)))
        XCTAssertGreaterThan(observer.pages.count, count)
        XCTAssertNil(view.currentSelection)
        let page = try XCTUnwrap(document.page(at: 2))
        view.setCurrentSelection(page.selection(for: NSRange(location: 0, length: 4)), animate: false)
        XCTAssertNotNil(view.currentSelection)
        view.go(to: try XCTUnwrap(document.page(at: 0)))
        XCTAssertNil(view.currentSelection)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(view.currentSelection)
        withExtendedLifetime(observer) {}
    }

    func testSamePageRepeatedSearchAndExplicitClearDoNotRestoreOldHighlight() async throws {
        let (view, document, observer) = try reader()
        for occurrence in [0, 1] {
            let result = try match(document, page: 0, query: "echo", occurrence: occurrence)
            XCTAssertTrue(view.select(result, animate: false))
            try assertSelection(view, document: document, match: result)
        }
        // 工具栏进入手写及点击页面均调用此清理入口。
        view.clearSelection()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(view.currentSelection)
        let result = try match(document, page: 4, query: "Page 5")
        XCTAssertTrue(view.select(result, animate: false))
        try assertSelection(view, document: document, match: result)
        withExtendedLifetime(observer) {}
    }
}
