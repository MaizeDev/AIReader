import Foundation

/// 保存原文坐标，不保存随字号变化的屏幕页码，也不改写导入的文件。
struct ReaderHighlight: Codable, Identifiable, Equatable, Sendable {
    enum Location: Codable, Equatable, Sendable {
        case text(Range<TextAnchor>)
        case pdf(page: Int, lines: [CGRect])
        case epub(locator: String)
    }

    var id = UUID()
    let excerpt: String
    let location: Location
}

extension ReaderPagination.Page {
    /// UITextView 的选区含段落之间插入的一个换行符，原文坐标不含它。
    func selection(_ range: NSRange, in index: DocumentIndex) -> Range<TextAnchor>? {
        guard range.location >= 0, range.length > 0, range.location <= Int.max - range.length,
              index.paragraphs.indices.contains(start.paragraph),
              index.paragraphs.indices.contains(end.paragraph), start < end else { return nil }
        var cursor = 0
        var first: TextAnchor?, last: TextAnchor?
        for id in start.paragraph...end.paragraph {
            let fragment = self.range(in: id, length: index.paragraphs[id].originalText.utf16.count)
            let overlap = NSIntersectionRange(range, NSRange(location: cursor, length: fragment.length))
            if overlap.length > 0 {
                let offset = fragment.location + overlap.location - cursor
                let selected = NSRange(location: offset, length: overlap.length)
                let original = index.paragraphs[id].originalText as NSString
                guard original.rangeOfComposedCharacterSequences(for: selected) == selected else { return nil }
                if first == nil { first = TextAnchor(id, offset: offset) }
                last = TextAnchor(id, offset: offset + overlap.length)
            }
            cursor += fragment.length + 1
        }
        guard NSMaxRange(range) < cursor, let first, let last else { return nil }
        return first..<last
    }
}

struct ReaderHighlightStore {
    let url: URL

    init(bookID: UUID, directory: URL? = nil) throws {
        let folder = try directory ?? BookStorage.directory(createIfNeeded: true)
        url = folder.appending(path: "\(bookID.uuidString).highlights.json")
    }

    // 文件损坏或不可读不等于没有标记。只有明确不存在时才当作空列表，
    // 避免把一个同名目录当成文件递归删除。
    private func hasRegularFile() throws -> Bool {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return true
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return false
        }
    }

    private func validate(_ items: [ReaderHighlight]) throws {
        var ids = Set<UUID>()
        for item in items {
            guard ids.insert(item.id).inserted else { throw CocoaError(.fileReadCorruptFile) }
            let valid: Bool = switch item.location {
            case .text(let span):
                !span.isEmpty && span.lowerBound.paragraph >= 0 && span.lowerBound.offset >= 0 && span.upperBound.offset >= 0
            case .pdf(let page, let lines):
                page >= 0 && !lines.isEmpty && lines.allSatisfy {
                    !$0.isEmpty && $0.minX.isFinite && $0.maxX.isFinite && $0.minY.isFinite && $0.maxY.isFinite
                }
            case .epub(let locator): !locator.isEmpty
            }
            guard valid else { throw CocoaError(.fileReadCorruptFile) }
        }
    }

    func load() throws -> [ReaderHighlight] {
        guard try hasRegularFile() else { return [] }
        let items = try JSONDecoder().decode([ReaderHighlight].self, from: Data(contentsOf: url))
        try validate(items)
        return items
    }

    func save(_ items: [ReaderHighlight]) throws {
        let exists = try hasRegularFile()
        if items.isEmpty {
            if exists { try FileManager.default.removeItem(at: url) }
        } else {
            try validate(items)
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
        }
    }
}
