import PDFKit
import XCTest

@testable import AIReader

@MainActor
final class PDFReaderTests: XCTestCase {
    private func document() throws -> PDFDocument {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let data = renderer.pdfData { context in
            for number in 1...5 {
                context.beginPage()
                ("Page \(number)" as NSString).draw(at: CGPoint(x: 50, y: 50), withAttributes: nil)
            }
        }
        return try XCTUnwrap(PDFDocument(data: data))
    }

    func testVerticalLayoutFillsWidthAndHidesIndicators() throws {
        let pdf = try document()
        let view = ContinuousPDFView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        view.display(pdf)
        view.layoutIfNeeded()
        XCTAssertEqual(view.displayMode, .singlePageContinuous)
        XCTAssertEqual(view.displayDirection, .vertical)
        let first = try XCTUnwrap(pdf.page(at: 0))
        let rect = view.convert(first.bounds(for: .cropBox), from: first)
        XCTAssertEqual(rect.width, view.bounds.width, accuracy: 1)
        let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? UIScrollView }.first)
        XCTAssertFalse(scroll.showsHorizontalScrollIndicator)
        XCTAssertFalse(scroll.showsVerticalScrollIndicator)
    }
}
