import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import UIKit

// 书签与目录跳转。
extension BookReaderView {
    func toggleBookmark() {
        flushProgressSave()
        if let existing = currentBookmark {
            saveBookmark(.remove(id: existing.id))
            return
        }
        guard canAddBookmark else { return }

        let position: Int?
        let locator: String?
        var label: String
        switch book.format {
        case .txt:
            let anchor = pagination?.pages[currentPage].start ?? textAnchor
            let paragraphIndex = anchor.paragraph
            position = paragraphIndex
            locator = anchor.locator
            let excerpt = index.paragraphs.indices.contains(paragraphIndex)
                ? (index.paragraphs[paragraphIndex].originalText as NSString).substring(from: anchor.offset)
                : ""
            label = String(excerpt.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty { label = "段落 \(paragraphIndex + 1)" }
        case .pdf:
            position = activePDFPageIndex
            locator = SourceLocator.pdfPage(activePDFPageIndex)
            label = "第 \(activePDFPageIndex + 1) 页"
        case .epub:
            position = nil
            locator = try? visibleEPUBLocation?.jsonString()
            label = visibleEPUBLocation?.title ?? "位置 \(currentPage + 1)"
        }

        saveBookmark(.add(title: label, locator: locator, position: position))
    }

    func saveBookmark(_ change: ReadingBookmarkChange) {
        do {
            try change.commit(bookID: book.id, in: modelContext)
            bookmarkError = nil
        } catch {
            bookmarkError = error.localizedDescription
        }
    }

    func loadHighlights() {
        do {
            highlights = try ReaderHighlightStore(bookID: book.id).load()
            highlightLoadFailed = false
        } catch {
            highlightLoadFailed = true
            bookmarkError = "无法读取已有高亮。原标记文件已保留。"
        }
    }

    func addHighlights(_ marks: [ReaderHighlight]) {
        let newMarks = marks.filter { mark in !highlights.contains { $0.location == mark.location } }
        guard !newMarks.isEmpty else { return }
        saveHighlights(newMarks + highlights)
    }

    func saveHighlights(_ items: [ReaderHighlight]) {
        guard !highlightLoadFailed else {
            bookmarkError = "无法读取原标记，请重新打开书籍后再试。"
            return
        }
        do {
            try ReaderHighlightStore(bookID: book.id).save(items)
            highlights = items
            bookmarkError = nil
            renderEPUBMarks()
        } catch {
            bookmarkError = error.localizedDescription
        }
    }

    func renderEPUBMarks() {
        guard let epubNavigator else { return }
        let decorations = highlights.compactMap { mark -> Decoration? in
            guard case .epub(let json) = mark.location, let locator = try? Locator(jsonString: json) else { return nil }
            return Decoration(id: mark.id.uuidString, locator: locator, style: .highlight(tint: .systemYellow))
        }
        epubNavigator.apply(decorations: decorations, in: "user-marks")
    }

    func readerPosition(paragraph: Int?, locator: String?) -> ReaderPosition? {
        switch book.format {
        case .txt:
            guard let paragraph, index.paragraphs.indices.contains(paragraph) else { return nil }
            let anchor = TextAnchor(paragraph: paragraph, locator: locator)
            guard anchor.offset < index.paragraphs[paragraph].originalText.utf16.count else { return nil }
            return .text(anchor)
        case .pdf:
            guard let page = paragraph ?? locator.flatMap(SourceLocator.pdfPageNumber(from:)),
                  (0..<pageCount).contains(page) else { return nil }
            return .pdf(page)
        case .epub:
            guard let locator, let value = try? Locator(jsonString: locator) else { return nil }
            return .epub(value)
        }
    }

    private var chapterRows: [ReaderContentsRow] {
        if !epubContents.isEmpty {
            return epubContents.map { item in
                let target = readerPosition(paragraph: nil, locator: item.locatorJSON)
                return ReaderContentsRow(id: item.id, title: item.title, target: target,
                                         page: target.flatMap(pageNumber), indent: CGFloat(item.indentation))
            }
        }
        return chapters.map { chapter in
            let target = readerPosition(paragraph: book.format == .txt ? index.firstParagraphIndex(ofChapter: chapter.id) : nil,
                                        locator: chapter.paragraphs.first?.sourceLocator ?? chapter.sourceLocator)
            return ReaderContentsRow(id: chapter.id, title: chapter.title, target: target, page: target.flatMap(pageNumber))
        }
    }

    var contentsSheet: some View {
        let saved = bookmarks.map { bookmark in
            let target = readerPosition(paragraph: bookmark.positionIndex, locator: bookmark.sourceLocator)
            return ReaderContentsRow(id: bookmark.id, title: bookmark.title, target: target, page: target.flatMap(pageNumber),
                                     subtitle: bookmark.createdAt.formatted(date: .abbreviated, time: .shortened))
        }
        let marked = highlights.map { mark in
            let target: ReaderPosition? = switch (book.format, mark.location) {
            case (.txt, .text(let span)):
                readerPosition(paragraph: span.lowerBound.paragraph, locator: span.lowerBound.locator)
            case (.pdf, .pdf(let page, _)): readerPosition(paragraph: page, locator: nil)
            case (.epub, .epub(let json)): readerPosition(paragraph: nil, locator: json)
            default: nil
            }
            return ReaderContentsRow(id: mark.id, title: mark.excerpt, target: target, page: target.flatMap(pageNumber))
        }
        return ReadingContentsSheet(
            title: book.displayTitle, current: currentPage, count: pageCount,
            isPosition: book.format == .epub, loading: isPreparingSpeechContent,
            chapters: chapterRows, bookmarks: saved, highlights: marked, select: jump,
            removeBookmark: { saveBookmark(.remove(id: $0)) },
            removeHighlight: { id in saveHighlights(highlights.filter { $0.id != id }) }
        )
        .alert("阅读标记出错", isPresented: bookmarkErrorPresented) {
            Button("好", role: .cancel) { bookmarkError = nil }
        } message: {
            Text(bookmarkError ?? "请稍后重试。")
        }
    }
}
