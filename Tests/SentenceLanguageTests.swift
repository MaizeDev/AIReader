import XCTest

@testable import AIReader

final class SentenceLanguageTests: XCTestCase {
    private let chineseParagraph = "这是第1章的第1段正文，用来把页面撑得足够长，验证目录跳转和滚动定位是否真的生效。"
    private let englishParagraph = "This paragraph is long enough for the language recognizer to tell it apart from Chinese text."

    private func makeDocument(paragraphs: [String]) -> PublicationDocument {
        SentenceSegmentationService().makeDocument(
            bookID: UUID(),
            chapters: [
                SourceChapter(
                    title: "章 0",
                    locator: "txt://chapter/0",
                    paragraphs: paragraphs.enumerated().map { index, text in
                        SourceTextBlock(text: text, locator: "txt://paragraph/\(index)")
                    }
                )
            ]
        )
    }

    private func languagePrefixes(in document: PublicationDocument) -> [String] {
        document.chapters
            .flatMap(\.paragraphs)
            .flatMap(\.sentences)
            .map { SpeechLanguage.prefix(of: $0.languageCode) }
    }

    func testShortHeadingUsesDocumentLanguageInsteadOfPerSentenceGuess() {
        // 短标题逐句识别会被判成别的语言（中文标题曾出现匈牙利语），必须跟着全书语言走。
        let document = makeDocument(paragraphs: [
            "第1章 章节标题",
            chineseParagraph,
            chineseParagraph,
        ])

        let prefixes = Set(languagePrefixes(in: document))
        XCTAssertEqual(prefixes, ["zh"])
    }

    func testSentencesInOneParagraphShareTheParagraphLanguage() {
        let document = makeDocument(paragraphs: [chineseParagraph])
        let languages = Set(document.chapters[0].paragraphs[0].sentences.map(\.languageCode))

        XCTAssertEqual(languages.count, 1)
    }

    func testEnglishParagraphKeepsItsOwnLanguage() {
        let document = makeDocument(paragraphs: [
            chineseParagraph,
            englishParagraph,
            chineseParagraph,
        ])

        let englishParagraphIndex = 1
        let sentences = document.chapters[0].paragraphs[englishParagraphIndex].sentences
        XCTAssertFalse(sentences.isEmpty)
        XCTAssertTrue(sentences.allSatisfy { SpeechLanguage.prefix(of: $0.languageCode) == "en" })
    }

    func testChineseParagraphStaysChineseNextToEnglish() {
        let document = makeDocument(paragraphs: [englishParagraph, chineseParagraph])

        let chineseSentences = document.chapters[0].paragraphs[1].sentences
        XCTAssertFalse(chineseSentences.isEmpty)
        XCTAssertTrue(chineseSentences.allSatisfy { SpeechLanguage.prefix(of: $0.languageCode) == "zh" })
    }

    func testEmptyDocumentDoesNotCrash() {
        let document = makeDocument(paragraphs: [])
        XCTAssertTrue(document.chapters[0].paragraphs.isEmpty)
    }
}