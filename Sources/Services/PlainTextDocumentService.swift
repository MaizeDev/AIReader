import Foundation
import CoreFoundation

struct PlainTextDocumentService: Sendable {
    private let segmentationService = SentenceSegmentationService()

    func document(at url: URL, bookID: UUID, title: String) throws -> PublicationDocument {
        let text = try decodedText(at: url)

        let paragraphBlocks = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .reduce(into: [String]()) { result, line in
                let value = line.trimmingCharacters(in: .whitespaces)
                if value.isEmpty {
                    if !result.isEmpty, result.last != "" { result.append("") }
                } else if result.isEmpty || result.last == "" {
                    result.append(value)
                } else {
                    result[result.count - 1] += " " + value
                }
            }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { index, value in
                SourceTextBlock(text: value, locator: "txt://paragraph/\(index)")
            }

        let chapters = splitIntoChapters(paragraphBlocks, fallbackTitle: title)

        return segmentationService.makeDocument(
            bookID: bookID,
            chapters: chapters
        )
    }

    func preview(at url: URL, maximumCharacters: Int) throws -> String {
        String(try decodedText(at: url).prefix(maximumCharacters))
    }

    private func decodedText(at url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard let text = decodeText(data) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    private func splitIntoChapters(_ paragraphs: [SourceTextBlock], fallbackTitle: String) -> [SourceChapter] {
        var chapters: [SourceChapter] = []
        var currentTitle = fallbackTitle
        var currentParagraphs: [SourceTextBlock] = []

        for paragraph in paragraphs {
            if isChapterHeading(paragraph.text), !currentParagraphs.isEmpty {
                chapters.append(SourceChapter(
                    title: currentTitle,
                    locator: "txt://chapter/\(chapters.count)",
                    paragraphs: currentParagraphs
                ))
                currentTitle = paragraph.text
                currentParagraphs = [paragraph]
            } else {
                if currentParagraphs.isEmpty, isChapterHeading(paragraph.text) {
                    currentTitle = paragraph.text
                }
                currentParagraphs.append(paragraph)
            }
        }

        if !currentParagraphs.isEmpty {
            chapters.append(SourceChapter(
                title: currentTitle,
                locator: "txt://chapter/\(chapters.count)",
                paragraphs: currentParagraphs
            ))
        }
        return chapters.isEmpty
            ? [SourceChapter(title: fallbackTitle, locator: "txt://document", paragraphs: [])]
            : chapters
    }

    private func isChapterHeading(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let chinesePattern = #"^第[零〇一二三四五六七八九十百千万0-9]+[章节回卷部篇].{0,40}$"#
        let englishPattern = #"^(chapter|part|book)\s+([0-9]+|[ivxlcdm]+|one|two|three|four|five|six|seven|eight|nine|ten)\b.{0,50}$"#
        let standalonePattern = #"^(序章|楔子|前言|序言|后记|尾声|番外|附录)$"#
        return trimmed.range(of: chinesePattern, options: .regularExpression) != nil
            || trimmed.range(of: englishPattern, options: [.regularExpression, .caseInsensitive]) != nil
            || trimmed.range(of: standalonePattern, options: .regularExpression) != nil
    }

    private func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        if let text = String(data: data, encoding: .utf8) { return text }

        if data.count >= 4 {
            let bytes = Array(data.prefix(128))
            let evenZeroes = stride(from: 0, to: bytes.count, by: 2).filter { bytes[$0] == 0 }.count
            let oddZeroes = stride(from: 1, to: bytes.count, by: 2).filter { bytes[$0] == 0 }.count
            if evenZeroes > bytes.count / 8 {
                return String(data: data, encoding: .utf16BigEndian)
            }
            if oddZeroes > bytes.count / 8 {
                return String(data: data, encoding: .utf16LittleEndian)
            }
        }

        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        let big5 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue)
        ))
        return String(data: data, encoding: gb18030)
            ?? String(data: data, encoding: big5)
            ?? String(data: data, encoding: .shiftJIS)
    }
}
