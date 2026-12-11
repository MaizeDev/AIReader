import Foundation

struct PublicationDocument: Codable, Sendable {
    let bookID: UUID
    let chapters: [Chapter]
}

struct Chapter: Codable, Identifiable, Sendable {
    let id: UUID
    let orderIndex: Int
    let title: String
    let sourceLocator: String?
    let paragraphs: [Paragraph]
}

struct Paragraph: Codable, Identifiable, Sendable {
    let id: UUID
    let orderIndex: Int
    let originalText: String
    let sourceLocator: String
    let sentences: [Sentence]
}

struct Sentence: Codable, Identifiable, Sendable {
    static let segmentationVersion = 1

    let id: UUID
    let orderIndex: Int
    let originalText: String
    let languageCode: String
    let sourceLocator: String
    let sourceUTF16Offset: Int
    let sourceUTF16Length: Int
    let segmentationVersion: Int
}

struct SourceTextBlock: Sendable {
    let text: String
    let locator: String
}

struct SourceChapter: Sendable {
    let title: String
    let locator: String?
    let paragraphs: [SourceTextBlock]
}
