import Foundation

struct PlainTextDocumentService: Sendable {
    private let segmentationService = SentenceSegmentationService()

    func document(at url: URL, bookID: UUID, title: String) throws -> PublicationDocument {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .utf16LittleEndian)
            ?? String(data: data, encoding: .utf16BigEndian)
        else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }

        let paragraphs = text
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

        return segmentationService.makeDocument(
            bookID: bookID,
            chapters: [SourceChapter(title: title, locator: "txt://document", paragraphs: paragraphs)]
        )
    }
}
