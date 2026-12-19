import PDFKit
import SwiftData
import SwiftUI
import XCTest

@testable import AIReader

@MainActor
final class PDFReaderRestorationTests: XCTestCase {
    func testReopenImageAndTextPagesWithoutOverwritingProgress() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let container = try ModelContainer(
            for: Book.self, ReadingProgress.self, ListeningProgress.self, ReadingBookmark.self, ProcessingTask.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let book = Book(title: "恢复测试", format: .pdf, storedFileName: "\(UUID()).pdf", pageCount: 4)
        let url = try BookStorage.directory(createIfNeeded: true).appending(path: book.storedFileName)
        defer {
            try? FileManager.default.removeItem(at: url)
            PublicationDocumentCacheService().remove(bookID: book.id)
        }
        try writeSample(to: url)
        let document = try PDFDocumentService().document(at: url, bookID: book.id, title: book.title)
        let sentence = try XCTUnwrap(DocumentIndex(document: document).sentences.last)
        container.mainContext.insert(book)
        container.mainContext.insert(ListeningProgress(bookID: book.id, sentence: sentence))
        try container.mainContext.save()

        let suiteName = "PDFReaderRestorationTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let playback = ReadingPlaybackController(preferencesStore: SpeechPreferencesStore(defaults: defaults))
        func open() async throws -> PDFView {
            let reader = BookReaderView(book: book)
                .modelContainer(container)
                .defaultAppStorage(defaults)
                .environmentObject(playback)
            window.rootViewController = UIHostingController(rootView: reader)
            window.isHidden = false
            for _ in 0..<100 {
                if let view = findPDF(in: window), view.bounds.height > 1 {
                    // 首帧可能仍是预期页；须等到 PDFKit 完成首次缩放并回写通知后再检查。
                    try await Task.sleep(for: .milliseconds(450))
                    return view
                }
                try await Task.sleep(for: .milliseconds(30))
            }
            throw TestError.readerDidNotLayout
        }

        func close(expect index: Int) async throws {
            window.rootViewController = UIViewController()
            try await Task.sleep(for: .milliseconds(100))
            let context = ModelContext(container)
            let progress = try XCTUnwrap(context.fetch(FetchDescriptor<ReadingProgress>()).first)
            XCTAssertEqual(progress.pdfPageIndex, index)
            XCTAssertEqual(progress.sourceLocator, SourceLocator.pdfPage(index))
            XCTAssertEqual(try context.fetch(FetchDescriptor<ListeningProgress>()).first?.sentenceID, sentence.id)
        }

        for target in [1, 2, 0] {
            let reader = try await open()
            let page = try XCTUnwrap(reader.document?.page(at: target))
            reader.go(to: page)
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertEqual(reader.currentPage, page)
            try await close(expect: target)

            let reopened = try await open()
            let expected = try XCTUnwrap(reopened.document?.page(at: target))
            XCTAssertEqual(reopened.currentPage, expected, "重开后应显示第 \(target + 1) 页")
            XCTAssertTrue(reopened.visiblePages.contains(expected))
            try await close(expect: target)
        }
    }

    private enum TestError: Error { case readerDidNotLayout }

    private func findPDF(in view: UIView) -> PDFView? {
        if let pdf = view as? PDFView { return pdf }
        for child in view.subviews {
            if let pdf = findPDF(in: child) { return pdf }
        }
        return nil
    }

    private func writeSample(to url: URL) throws {
        let bounds = CGRect(x: 0, y: 0, width: 480, height: 760)
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for page in 1...4 {
                context.beginPage()
                if page == 2 {
                    UIColor.systemBlue.setFill()
                    context.cgContext.fillEllipse(in: bounds.insetBy(dx: 90, dy: 230))
                } else {
                    ("Page \(page)" as NSString).draw(at: CGPoint(x: 60, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 48)])
                }
            }
        }
    }
}
