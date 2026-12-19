import UIKit

/// 坐标独立于字号和屏幕尺寸；旧书签只记录了段落，按段首恢复。
struct TextAnchor: Comparable, Codable, Sendable {
    var paragraph: Int
    var offset: Int

    init(_ paragraph: Int, offset: Int = 0) {
        self.paragraph = max(0, paragraph)
        self.offset = max(0, offset)
    }

    init(paragraph: Int, locator: String?) {
        let prefix = SourceLocator.txtParagraph(paragraph) + "/utf16/"
        let offset = locator.flatMap { $0.hasPrefix(prefix) ? Int($0.dropFirst(prefix.count)) : nil }
        self.init(paragraph, offset: offset ?? 0)
    }

    var locator: String { SourceLocator.txtParagraph(paragraph) + "/utf16/\(offset)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.paragraph, lhs.offset) < (rhs.paragraph, rhs.offset)
    }
}

struct ReaderPagination: Sendable {
    struct Page: Sendable {
        let chapter: Int
        let start: TextAnchor
        var end: TextAnchor

        func range(in paragraph: Int, length: Int) -> NSRange {
            let lower = paragraph == start.paragraph ? start.offset : 0
            let upper = paragraph == end.paragraph ? end.offset : length
            return NSRange(location: lower, length: upper - lower)
        }
    }

    struct Layout: Equatable, Sendable {
        let size: CGSize
        let fontSize: CGFloat
        let spacing: CGFloat
        var bold = false
        var serif = false
        var indent = true

        var font: UIFont {
            let system = UIFont.systemFont(ofSize: fontSize, weight: bold ? .semibold : .regular)
            guard serif, let descriptor = system.fontDescriptor.withDesign(.serif) else { return system }
            return UIFont(descriptor: descriptor, size: fontSize)
        }

        func style(continuation: Bool, measuring: Bool = false) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            if !measuring {
                style.lineSpacing = spacing
                // TextKit 的行距已包含换段处的间距，再加段后距会把最后一行推到页外。
            }
            style.alignment = .justified
            if indent && !continuation { style.firstLineHeadIndent = min(fontSize * 2, size.width / 3) }
            return style
        }
    }

    let layout: Layout
    var pages: [Page] = []
    var chapterPages: [Int: Range<Int>] = [:]

    func page(at anchor: TextAnchor) -> Int {
        var lower = 0, upper = pages.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if pages[mid].start <= anchor { lower = mid + 1 } else { upper = mid }
        }
        return max(0, lower - 1)
    }

    /// 排版和 UITextView 共用 TextKit 1。只留每页的首尾坐标，不缓存整本书的富文本或视图。
    @concurrent static func paginate(_ index: DocumentIndex, layout: Layout) async throws -> Self {
        var result = Self(layout: layout)
        guard layout.size.width > 0, layout.size.height > 0 else { return result }
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: layout.size.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        let storage = NSTextStorage()
        storage.addLayoutManager(manager)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: layout.font, .paragraphStyle: layout.style(continuation: false, measuring: true),
        ]
        for (chapterIndex, chapter) in (index.document?.chapters ?? []).enumerated() {
            guard let paragraphs = index.paragraphRangeByChapterID[chapter.id] else { continue }
            let firstPage = result.pages.count
            var used: CGFloat = 0
            for id in paragraphs {
                try Task.checkCancellation()
                try autoreleasepool {
                    let text = index.paragraphs[id].originalText
                    storage.setAttributedString(NSAttributedString(string: text, attributes: attributes))
                    let count = manager.numberOfGlyphs
                    var glyph = 0
                    while glyph < count {
                        try Task.checkCancellation()
                        var line = NSRange()
                        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
                        guard line.length > 0 else { break }
                        let chars = manager.characterRange(forGlyphRange: line, actualGlyphRange: nil)
                        let end = TextAnchor(id, offset: NSMaxRange(chars))
                        if used == 0 || used + layout.spacing + rect.height > layout.size.height {
                            result.pages.append(Page(chapter: chapterIndex, start: TextAnchor(id, offset: chars.location), end: end))
                            used = rect.height
                        } else {
                            result.pages[result.pages.count - 1].end = end
                            used += rect.height + layout.spacing
                        }
                        glyph = NSMaxRange(line)
                    }
                }
            }
            if firstPage < result.pages.count { result.chapterPages[chapterIndex] = firstPage..<result.pages.count }
        }
        return result
    }
}
