import ReadiumShared
import SwiftUI

extension BookReaderView {
    var pageCount: Int {
        switch book.format {
        case .txt: pagination?.pages.count ?? 0
        case .pdf: book.pageCount ?? 0
        case .epub: epubPositions.locations.count
        }
    }

    var currentPage: Int {
        switch book.format {
        case .txt: pagination?.page(at: textAnchor) ?? 0
        case .pdf: activePDFPageIndex
        case .epub: visibleEPUBLocation.flatMap(epubPositions.index(of:)) ?? 0
        }
    }

    func moveToText(_ anchor: TextAnchor) {
        guard index.paragraphs.indices.contains(anchor.paragraph) else { return }
        textAnchor = anchor
        let id = startingSentenceID
        queueProgressSave(ProgressCheckpoint(
            chapterID: id.flatMap { index.location(of: $0)?.chapterID }, sentenceID: id,
            sourceLocator: anchor.locator, txtParagraphIndex: anchor.paragraph
        ))
    }

    func moveToPage(_ page: Int) {
        guard (0..<pageCount).contains(page) else { return }
        switch book.format {
        case .txt:
            if let pagination { moveToText(pagination.pages[page].start) }
        case .pdf:
            activePDFPageIndex = page
        case .epub:
            followsPlayback = false
            jumpEPUB(to: epubPositions.locations[page])
        }
    }
}
