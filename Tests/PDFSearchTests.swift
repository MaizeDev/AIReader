import XCTest

@testable import AIReader

@MainActor
final class PDFSearchTests: XCTestCase {
    private func hits(_ count: Int) -> NSString {
        String(repeating: "x", count: count) as NSString
    }

    func testDensePageStopsAfterFirstExtraMatchEvenWithNoQuota() {
        let text = hits(100_000)
        for limit in [500, 1, 0] {
            var checks = 0
            let page = PDFSearch.scan(text, on: 4, query: "x", limit: limit) {
                checks += 1
                return false
            }
            XCTAssertTrue(page.hasMore)
            XCTAssertEqual(page.matches.count, limit)
            XCTAssertLessThanOrEqual(checks, limit + 2, "只探测额外一次命中并在返回前检查取消")
        }
    }

    func testExactlyFiveHundredAndOneMoreOnSamePage() {
        for count in [500, 501] {
            let page = PDFSearch.scan(hits(count), on: 2, query: "x", limit: 500)
            XCTAssertEqual(page.matches.count, 500)
            XCTAssertEqual(page.hasMore, count == 501)
            XCTAssertEqual(page.matches.last?.id, "2-499")
            XCTAssertEqual(page.matches.last?.range, NSRange(location: 499, length: 1))
        }
    }

    func testUTF16RangesAndExcerptsPreserveOriginalSpellingAndOrder() {
        let text: NSString = "𠮷🙂Café\nCAFE\u{301} 尾"
        let page = PDFSearch.scan(text, on: 7, query: "cafe", limit: 2)
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.matches.map(\.id), ["7-0", "7-1"])
        XCTAssertEqual(page.matches.map(\.range), [NSRange(location: 4, length: 4), NSRange(location: 9, length: 5)])
        XCTAssertEqual(page.matches.map(\.excerpt), Array(repeating: "𠮷🙂Café CAFE\u{301} 尾", count: 2))
        let before = String(repeating: "x", count: 40)
        let after = String(repeating: "y", count: 52)
        let window = PDFSearch.scan("\(before)!\(after)" as NSString, on: 0, query: "!", limit: 1)
        XCTAssertEqual(window.matches.first?.excerpt, "\(before.suffix(32))!\(after.prefix(48))")
    }

    func testFullQuotaStillProbesFollowingPagesUntilFirstActualHit() async {
        for hasExtra in [false, true] {
            let state = PDFSearchState()
            state.query = " x\n"
            let pages: [NSString] = [hits(499), "", "x尾", "无", hasExtra ? "末x" : "末", ""]
            var limits: [Int] = []
            await state.find(pageCount: pages.count, debounce: .zero) { index, query, limit in
                limits.append(limit)
                return PDFSearch.scan(pages[index], on: index, query: query, limit: limit)
            }
            XCTAssertEqual(limits, hasExtra ? [500, 1, 1, 0, 0] : [500, 1, 1, 0, 0, 0])
            XCTAssertEqual(state.results.count, 500)
            XCTAssertEqual(state.results.suffix(2).map(\.id), ["0-498", "2-0"])
            XCTAssertEqual(state.truncated, hasExtra)
            XCTAssertFalse(state.searching)
        }
    }

    func testLastSlotOnDenseNextPageStopsDocumentAndClearingResetsState() async {
        let state = PDFSearchState()
        state.query = "x"
        var limits: [Int] = []
        await state.find(pageCount: 3, debounce: .zero) { index, query, limit in
            limits.append(limit)
            return PDFSearch.scan(self.hits(index == 0 ? 499 : 100_000), on: index, query: query, limit: limit)
        }
        XCTAssertEqual(limits, [500, 1])
        XCTAssertEqual(state.results.count, 500)
        XCTAssertEqual(state.results.last?.id, "1-0")
        XCTAssertTrue(state.truncated)
        state.query = " \n"
        await state.find(pageCount: 3, debounce: .zero) { _, _, _ in
            XCTFail("清空后不能继续读页")
            return PDFSearch.Page()
        }
        XCTAssertTrue(state.results.isEmpty)
        XCTAssertFalse(state.truncated)
        XCTAssertFalse(state.searching)
    }

    func testCancellationDuringPageOrAtReturnDiscardsPrefixAndOverflow() {
        for stop in [1, 4, 12] {
            var checks = 0
            let page = PDFSearch.scan(hits(100), on: 0, query: "x", limit: 10) {
                checks += 1
                return checks == stop
            }
            XCTAssertEqual(checks, stop)
            XCTAssertTrue(page.matches.isEmpty)
            XCTAssertFalse(page.hasMore)
        }
    }

    func testCancelledTaskCannotPublishLatePageOrReadAnother() async {
        let state = PDFSearchState()
        state.query = "x"
        let task = Task {
            await state.find(pageCount: 2, debounce: .zero) { index, query, limit in
                XCTAssertEqual(index, 0)
                let page = PDFSearch.scan(self.hits(501), on: index, query: query, limit: limit)
                withUnsafeCurrentTask { $0?.cancel() }
                return page
            }
        }
        await task.value
        XCTAssertTrue(task.isCancelled)
        XCTAssertTrue(state.results.isEmpty)
        XCTAssertNil(state.selection)
        XCTAssertFalse(state.truncated)
        XCTAssertFalse(state.searching)
    }

    func testChoosingResultEndsQueryBeforeLaterPageReturns() async throws {
        let state = PDFSearchState()
        state.isPresented = true
        state.query = "x"
        let first = PDFSearch.scan("x x", on: 0, query: "x", limit: 2)
        let chosen = try XCTUnwrap(first.matches.last)
        await state.find(pageCount: 3, debounce: .zero) { index, query, limit in
            if index == 0 { return first }
            XCTAssertEqual(index, 1, "选中后不应读取第三页")
            XCTAssertEqual(state.results.last, chosen)
            state.choose(chosen)
            XCTAssertFalse(state.isPresented, "关闭面板前应退出系统搜索，而不只是移除焦点")
            XCTAssertFalse(state.searching)
            state.choose(first.matches[0])
            return PDFSearch.scan(self.hits(501), on: index, query: query, limit: limit)
        }
        XCTAssertEqual(state.selection, chosen, "重复点击和晚到的页都不能替换选区")
        XCTAssertTrue(state.term.isEmpty)
        XCTAssertTrue(state.results.isEmpty)
        XCTAssertFalse(state.truncated)
    }

    func testCancelledOldSearchCannotEndNewSearchWhileItIsLoading() async {
        let state = PDFSearchState()
        state.query = "old"
        let started = XCTestExpectation(description: "旧查询已读页，等待返回")
        var pending: CheckedContinuation<Void, Never>?
        let old = Task {
            await state.find(pageCount: 1, debounce: .zero) { index, query, limit in
                let page = PDFSearch.scan("old", on: index, query: query, limit: limit)
                await withCheckedContinuation {
                    pending = $0
                    started.fulfill()
                }
                return page
            }
        }
        await fulfillment(of: [started], timeout: 5)
        old.cancel()
        state.query = "new"
        await state.find(pageCount: 1, debounce: .zero) { index, query, limit in
            pending?.resume()
            await old.value
            XCTAssertTrue(state.searching)
            XCTAssertTrue(state.results.isEmpty)
            return PDFSearch.scan("new", on: index, query: query, limit: limit)
        }
        XCTAssertFalse(state.searching)
        XCTAssertEqual(state.results.map(\.excerpt), ["new"])
    }

    func testLatePageCannotReplaceRestartedQueryEvenWhenTermMatchesAgain() async {
        let state = PDFSearchState()
        state.query = "x"
        await state.find(pageCount: 1, debounce: .zero) { index, query, limit in
            let old = PDFSearch.scan(self.hits(501), on: index, query: query, limit: limit)
            state.query = "y"
            await state.find(pageCount: 1, debounce: .zero) { _, _, _ in
                PDFSearch.Page()
            }
            state.query = "x"
            await state.find(pageCount: 1, debounce: .zero) { index, query, limit in
                PDFSearch.scan("新x", on: index, query: query, limit: limit)
            }
            return old
        }
        XCTAssertEqual(state.results.map(\.excerpt), ["新x"])
        XCTAssertFalse(state.truncated)
        XCTAssertFalse(state.searching)
    }
}
