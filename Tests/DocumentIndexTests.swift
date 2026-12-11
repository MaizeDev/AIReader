import XCTest

@testable import AIReader

final class DocumentIndexTests: XCTestCase {
    private let bookID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!

    private func makeDocument() -> PublicationDocument {
        let chapters = [
            SourceChapter(
                title: "第一章",
                locator: SourceLocator.txtChapter(0),
                paragraphs: [
                    SourceTextBlock(text: "第一段第一句。第一段第二句。", locator: SourceLocator.txtParagraph(0)),
                    SourceTextBlock(text: "第二段第一句。", locator: SourceLocator.txtParagraph(1)),
                ]
            ),
            SourceChapter(
                title: "第二章",
                locator: SourceLocator.txtChapter(1),
                paragraphs: [
                    SourceTextBlock(text: "第三章第一句。", locator: SourceLocator.txtParagraph(2)),
                ]
            ),
        ]
        return SentenceSegmentationService().makeDocument(bookID: bookID, chapters: chapters)
    }

    func testFlatIndexMatchesChapters() {
        let document = makeDocument()
        let index = DocumentIndex(document: document)

        XCTAssertEqual(index.paragraphs.count, 3)
        XCTAssertEqual(index.sentences.count, 4)
        XCTAssertEqual(index.locationsBySentenceID.count, 4)
    }

    func testSentenceLocationsPointToChapterAndParagraph() {
        let document = makeDocument()
        let index = DocumentIndex(document: document)

        let lastSentence = try! XCTUnwrap(index.paragraphs.last?.sentences.first)
        let location = try! XCTUnwrap(index.location(of: lastSentence.id))

        XCTAssertEqual(location.chapterIndex, 1)
        XCTAssertEqual(location.paragraphIndex, 2)
        XCTAssertEqual(location.chapterID, document.chapters[1].id)
    }

    func testChapterJumpUsesFirstParagraphIndex() {
        let document = makeDocument()
        let index = DocumentIndex(document: document)

        XCTAssertEqual(index.firstParagraphIndex(ofChapter: document.chapters[1].id), 2)
    }

    func testProgressSentencePrefersActiveSentence() {
        let document = makeDocument()
        let index = DocumentIndex(document: document)
        let secondSentence = try! XCTUnwrap(index.paragraphs[0].sentences.dropFirst().first)

        XCTAssertEqual(
            index.progressSentence(inParagraph: 0, activeSentenceID: secondSentence.id)?.id,
            secondSentence.id
        )
        XCTAssertEqual(
            index.progressSentence(inParagraph: 0, activeSentenceID: UUID())?.id,
            index.paragraphs[0].sentences.first?.id
        )
    }

    func testEmptyDocumentIndexIsEmpty() {
        let index = DocumentIndex.empty
        XCTAssertTrue(index.isEmpty)
        XCTAssertNil(index.firstParagraphIndex(ofChapter: UUID()))
    }
}

final class SentenceSegmentationTests: XCTestCase {
    func testStableIDsAreReproducible() {
        let bookID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let chapters = [SourceChapter(
            title: "第一章",
            locator: "txt://chapter/0",
            paragraphs: [SourceTextBlock(text: "第一句。第二句。", locator: "txt://paragraph/0")]
        )]

        let first = SentenceSegmentationService().makeDocument(bookID: bookID, chapters: chapters)
        let second = SentenceSegmentationService().makeDocument(bookID: bookID, chapters: chapters)

        XCTAssertEqual(
            first.chapters[0].paragraphs[0].sentences.map(\.id),
            second.chapters[0].paragraphs[0].sentences.map(\.id)
        )
    }

    func testSegmentationVersionIsRecorded() {
        let bookID = UUID()
        let chapters = [SourceChapter(
            title: "章",
            locator: "txt://chapter/0",
            paragraphs: [SourceTextBlock(text: "一句。", locator: "txt://paragraph/0")]
        )]
        let document = SentenceSegmentationService().makeDocument(bookID: bookID, chapters: chapters)
        XCTAssertEqual(
            document.chapters[0].paragraphs[0].sentences.first?.segmentationVersion,
            Sentence.segmentationVersion
        )
    }

    func testSeparatorsAreInsertedOnlyAfterSentenceEnd() {
        let bookID = UUID()
        let chapters = [SourceChapter(
            title: "章",
            locator: "txt://chapter/0",
            paragraphs: [SourceTextBlock(text: "第一句。第二句！第三句？", locator: "txt://paragraph/0")]
        )]
        let sentences = SentenceSegmentationService()
            .makeDocument(bookID: bookID, chapters: chapters)
            .chapters[0].paragraphs[0].sentences

        XCTAssertEqual(sentences.count, 3)
        XCTAssertTrue(sentences[0].originalText.hasSuffix("。"))
    }
}
