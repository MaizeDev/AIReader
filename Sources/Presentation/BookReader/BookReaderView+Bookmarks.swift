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
            modelContext.delete(existing)
            saveBookmarks()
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

        modelContext.insert(ReadingBookmark(
            bookID: book.id,
            title: label,
            sourceLocator: locator,
            positionIndex: position
        ))
        saveBookmarks()
    }

    func saveBookmarks() {
        do {
            try modelContext.save()
        } catch {
            bookmarkError = error.localizedDescription
        }
    }

    func jump(to bookmark: ReadingBookmark) {
        switch book.format {
        case .txt:
            guard let position = bookmark.positionIndex else { return }
            moveToText(TextAnchor(paragraph: position, locator: bookmark.sourceLocator))
        case .pdf:
            guard let position = bookmark.positionIndex else { return }
            activePDFPageIndex = position
        case .epub:
            guard let json = bookmark.sourceLocator,
                  let locator = try? Locator(jsonString: json) else { return }
            jumpEPUB(to: locator)
        }
    }

    /// EPUB 目录项跳转；locator 无法还原时不做任何事（条目本身也是禁用的）。
    func jump(toContentsItem item: PublicationContentsItem) {
        guard let json = item.locatorJSON,
              let locator = try? Locator(jsonString: json) else { return }
        followsPlayback = false
        jumpEPUB(to: locator)
    }

    /// 列表里展示的目录：优先出版物自带目录，没有就退回切句得到的章节。
    var displayContents: [PublicationContentsItem] {
        if !epubContents.isEmpty { return epubContents }
        guard book.format == .epub else { return [] }
        return chapters.compactMap { chapter in
            guard let locator = chapter.sourceLocator else { return nil }
            return PublicationContentsItem(title: chapter.title, depth: 0, locatorJSON: locator)
        }
    }

    func jump(to chapter: Chapter) {
        guard let firstParagraphIndex = index.firstParagraphIndex(ofChapter: chapter.id) else { return }
        moveToText(TextAnchor(firstParagraphIndex))
    }
}
