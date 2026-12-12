import CryptoKit
import Foundation
import NaturalLanguage

struct SentenceSegmentationService: Sendable {
    func makeDocument(
        bookID: UUID,
        chapters sourceChapters: [SourceChapter],
        sentenceLocator: (@Sendable (_ text: String, _ baseLocator: String, _ utf16Offset: Int, _ utf16Length: Int) -> String)? = nil
    ) -> PublicationDocument {
        // 整本书的主导语言：短句/短标题逐句识别会认错（中文标题常被判成别的语言），
        // 先算一次全书语言，段落太短时用它兜底。
        let documentLanguage = Self.dominantLanguage(
            in: sourceChapters.lazy.flatMap(\.paragraphs).map(\.text).joined(separator: "\n")
        )

        let chapters = sourceChapters.enumerated().map { chapterIndex, sourceChapter in
            let chapterID = stableID("\(bookID.uuidString)|chapter|\(chapterIndex)|\(sourceChapter.locator ?? "")")
            let paragraphs = sourceChapter.paragraphs.enumerated().map { paragraphIndex, block in
                let paragraphID = stableID("\(chapterID.uuidString)|paragraph|\(paragraphIndex)|\(block.text)")
                let sentences = splitSentences(
                    block.text,
                    language: Self.language(for: block.text, fallback: documentLanguage),
                    bookID: bookID,
                    chapterID: chapterID,
                    paragraphIndex: paragraphIndex,
                    locator: block.locator,
                    sentenceLocator: sentenceLocator
                )
                return Paragraph(
                    id: paragraphID,
                    orderIndex: paragraphIndex,
                    originalText: block.text,
                    sourceLocator: block.locator,
                    sentences: sentences
                )
            }
            return Chapter(
                id: chapterID,
                orderIndex: chapterIndex,
                title: sourceChapter.title,
                sourceLocator: sourceChapter.locator,
                paragraphs: paragraphs
            )
        }
        return PublicationDocument(bookID: bookID, chapters: chapters)
    }

    private func splitSentences(
        _ text: String,
        language: String,
        bookID: UUID,
        chapterID: UUID,
        paragraphIndex: Int,
        locator: String,
        sentenceLocator: (@Sendable (_ text: String, _ baseLocator: String, _ utf16Offset: Int, _ utf16Length: Int) -> String)?
    ) -> [Sentence] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var ranges: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            ranges.append(range)
            return true
        }
        if ranges.isEmpty, !text.isEmpty { ranges = [text.startIndex..<text.endIndex] }

        return ranges.enumerated().compactMap { sentenceIndex, range in
            let originalText = String(text[range])
            guard !originalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let utf16Offset = text[..<range.lowerBound].utf16.count
            let utf16Length = originalText.utf16.count
            let location = sentenceLocator?(text, locator, utf16Offset, utf16Length) ?? locator
            let identity = [
                bookID.uuidString,
                chapterID.uuidString,
                location,
                String(paragraphIndex),
                String(sentenceIndex),
                normalizedIdentityText(originalText),
                String(Sentence.segmentationVersion)
            ].joined(separator: "|")
            return Sentence(
                id: stableID(identity),
                orderIndex: sentenceIndex,
                originalText: originalText,
                languageCode: language,
                sourceLocator: location,
                sourceUTF16Offset: utf16Offset,
                sourceUTF16Length: utf16Length,
                segmentationVersion: Sentence.segmentationVersion
            )
        }
    }

    /// 段落级语言：只有足够长的段落才重新识别，其余沿用整本书的主导语言。
    private static func language(for text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 20 else { return fallback }
        return dominantLanguage(in: trimmed, fallback: fallback)
    }

    private static func dominantLanguage(in text: String, fallback: String = "und") -> String {
        let sample = String(text.prefix(4000))
        guard !sample.isEmpty else { return fallback }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        return recognizer.dominantLanguage?.rawValue ?? fallback
    }

    private func normalizedIdentityText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private func stableID(_ value: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(value.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
