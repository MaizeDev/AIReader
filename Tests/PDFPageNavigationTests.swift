import XCTest

@testable import AIReader

final class PDFPageNavigationTests: XCTestCase {
    // MARK: - 页码夹紧

    func testClampingKeepsPageInRange() {
        XCTAssertEqual(PDFPageNavigation.clampedPage(0, pageCount: 10), 0)
        XCTAssertEqual(PDFPageNavigation.clampedPage(9, pageCount: 10), 9)
        XCTAssertEqual(PDFPageNavigation.clampedPage(99, pageCount: 10), 9)
        XCTAssertEqual(PDFPageNavigation.clampedPage(-5, pageCount: 10), 0)
    }

    func testEmptyDocumentClampsToZero() {
        XCTAssertEqual(PDFPageNavigation.clampedPage(3, pageCount: 0), 0)
    }

    // MARK: - 输入解析

    func testValidInputIsConvertedToZeroBasedIndex() {
        XCTAssertEqual(PDFPageNavigation.pageIndex(fromInput: "1", pageCount: 10), 0)
        XCTAssertEqual(PDFPageNavigation.pageIndex(fromInput: "10", pageCount: 10), 9)
        XCTAssertEqual(PDFPageNavigation.pageIndex(fromInput: "  7  ", pageCount: 10), 6)
    }

    func testOutOfRangeOrInvalidInputIsRejected() {
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "0", pageCount: 10))
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "11", pageCount: 10))
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "-3", pageCount: 10))
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "", pageCount: 10))
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "第三页", pageCount: 10))
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "3.5", pageCount: 10))
        XCTAssertNil(PDFPageNavigation.pageIndex(fromInput: "1", pageCount: 0))
    }

    // MARK: - 展示

    func testDisplayNumberIsOneBased() {
        XCTAssertEqual(PDFPageNavigation.displayNumber(for: 0, pageCount: 10), 1)
        XCTAssertEqual(PDFPageNavigation.displayNumber(for: 9, pageCount: 10), 10)
        // 越界时夹紧后再加一，不会出现「第 0 页」。
        XCTAssertEqual(PDFPageNavigation.displayNumber(for: -2, pageCount: 10), 1)
        XCTAssertEqual(PDFPageNavigation.displayNumber(for: 42, pageCount: 10), 10)
    }

    func testRoundTripThroughInput() {
        for pageIndex in [0, 3, 9] {
            let display = PDFPageNavigation.displayNumber(for: pageIndex, pageCount: 10)
            XCTAssertEqual(
                PDFPageNavigation.pageIndex(fromInput: String(display), pageCount: 10),
                pageIndex
            )
        }
    }
}
