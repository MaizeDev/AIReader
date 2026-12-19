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

        var headingFont: UIFont {
            // 章名仍属于原文。只改变原有段落的字形，不插入重复标题或空行。
            UIFont.systemFont(ofSize: fontSize * 1.22, weight: bold ? .bold : .semibold)
        }

        func paragraphGap(heading: Bool) -> CGFloat {
            heading ? 16 : 3
        }

        func style(continuation: Bool, heading: Bool = false, measuring: Bool = false) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            if !measuring {
                style.lineSpacing = spacing
                style.paragraphSpacing = paragraphGap(heading: heading)
            }
            // 保留中文避头尾规则，不拉开数字、外文和标点来强行填满一行。
            style.alignment = .natural
            if indent && !heading && !continuation { style.firstLineHeadIndent = min(fontSize * 2, size.width / 3) }
            return style
        }
    }

    static func isHeading(_ id: Int, chapter: Chapter, index: DocumentIndex) -> Bool {
        id == index.firstParagraphIndex(ofChapter: chapter.id)
            && chapter.title == index.paragraphs[id].originalText
            && PlainTextDocumentService.isChapterHeadingText(chapter.title)
    }

    let id = UUID()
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
        let headingAttributes: [NSAttributedString.Key: Any] = [
            .font: layout.headingFont, .paragraphStyle: layout.style(continuation: false, heading: true, measuring: true),
        ]
        for (chapterIndex, chapter) in (index.document?.chapters ?? []).enumerated() {
            guard let paragraphs = index.paragraphRangeByChapterID[chapter.id] else { continue }
            let firstPage = result.pages.count
            var used: CGFloat = 0
            var gap: CGFloat = 0
            for id in paragraphs {
                try Task.checkCancellation()
                try autoreleasepool {
                    let heading = isHeading(id, chapter: chapter, index: index)
                    storage.setAttributedString(NSAttributedString(string: index.paragraphs[id].originalText,
                                                                    attributes: heading ? headingAttributes : attributes))
                    let count = manager.numberOfGlyphs
                    var glyph = 0
                    var lines: [Line] = []
                    while glyph < count {
                        try Task.checkCancellation()
                        var line = NSRange()
                        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
                        guard line.length > 0 else { break }
                        let chars = manager.characterRange(forGlyphRange: line, actualGlyphRange: nil)
                        lines.append(Line(range: chars, height: rect.height))
                        glyph = NSMaxRange(line)
                    }
                    result.place(lines, in: id, chapter: chapterIndex, used: &used, gap: gap)
                    gap = layout.paragraphGap(heading: heading)
                }
            }
            if firstPage < result.pages.count { result.chapterPages[chapterIndex] = firstPage..<result.pages.count }
        }
        return result
    }

    private struct Line {
        let range: NSRange
        let height: CGFloat
    }

    /// 段距只算在两个段落之间；同段跨页不加段距。尽量不让多行段落单独挂一行在页首或页尾。
    private mutating func place(_ lines: [Line], in id: Int, chapter: Int, used: inout CGFloat, gap: CGFloat) {
        var start = 0
        while start < lines.count {
            var end = start
            var height = used + (used > 0 ? gap : 0)
            while end < lines.count {
                let next = height + (height > 0 ? layout.spacing : 0) + lines[end].height
                guard next <= layout.size.height || height == 0 else { break }
                height = next
                end += 1
            }
            if end < lines.count {
                let taken = end - start
                if used > 0, taken < 2 || (taken == 2 && end + 1 == lines.count) {
                    used = 0
                    continue
                }
                if taken >= 3 && end + 1 == lines.count {
                    end -= 1
                    height -= lines[end].height + layout.spacing
                }
            }
            let last = TextAnchor(id, offset: NSMaxRange(lines[end - 1].range))
            if used == 0 {
                pages.append(Page(chapter: chapter, start: TextAnchor(id, offset: lines[start].range.location), end: last))
            } else {
                pages[pages.count - 1].end = last
            }
            start = end
            used = end == lines.count ? height : 0
        }
    }
}
