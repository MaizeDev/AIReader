import Foundation

/// 解析完成后一次性建好的扁平索引。
///
/// 阅读页的所有查找都走这里，避免在 `ForEach` 里反复 `flatMap` 整本书。
struct DocumentIndex: Sendable {
    struct SentenceLocation: Sendable, Equatable {
        let chapterIndex: Int
        let chapterID: UUID
        /// 扁平的段落下标，和 TXT 阅读器的 `ScrollView` 一致。
        let paragraphIndex: Int
    }

    let document: PublicationDocument?
    let paragraphs: [Paragraph]
    let sentences: [Sentence]
    let locationsBySentenceID: [UUID: SentenceLocation]
    let firstSentenceIDByPDFPage: [Int: UUID]
    let paragraphRangeByChapterID: [UUID: Range<Int>]

    static let empty = DocumentIndex(document: nil)

    init(document: PublicationDocument?) {
        var paragraphs: [Paragraph] = []
        var sentences: [Sentence] = []
        var locations: [UUID: SentenceLocation] = [:]
        var firstSentenceByPage: [Int: UUID] = [:]
        var paragraphRanges: [UUID: Range<Int>] = [:]

        if let document {
            paragraphs.reserveCapacity(document.chapters.reduce(0) { $0 + $1.paragraphs.count })
            for (chapterIndex, chapter) in document.chapters.enumerated() {
                let chapterStart = paragraphs.count
                for paragraph in chapter.paragraphs {
                    let paragraphIndex = paragraphs.count
                    paragraphs.append(paragraph)
                    for sentence in paragraph.sentences {
                        sentences.append(sentence)
                        locations[sentence.id] = SentenceLocation(
                            chapterIndex: chapterIndex,
                            chapterID: chapter.id,
                            paragraphIndex: paragraphIndex
                        )
                        if let page = SourceLocator.pdfPageNumber(from: sentence.sourceLocator),
                           firstSentenceByPage[page] == nil {
                            firstSentenceByPage[page] = sentence.id
                        }
                    }
                }
                paragraphRanges[chapter.id] = chapterStart..<paragraphs.count
            }
        }

        self.document = document
        self.paragraphs = paragraphs
        self.sentences = sentences
        self.locationsBySentenceID = locations
        self.firstSentenceIDByPDFPage = firstSentenceByPage
        self.paragraphRangeByChapterID = paragraphRanges
    }

    func nextReadablePDFPage(after page: Int) -> Int? {
        firstSentenceIDByPDFPage.keys.lazy.filter { $0 > page }.min()
    }

    var isEmpty: Bool { sentences.isEmpty }

    func location(of sentenceID: UUID) -> SentenceLocation? {
        locationsBySentenceID[sentenceID]
    }

    /// 句子所在章节标题，播放条与播放页用来显示当前位置。
    func chapterTitle(for sentenceID: UUID) -> String? {
        guard let location = locationsBySentenceID[sentenceID],
              let document,
              document.chapters.indices.contains(location.chapterIndex) else { return nil }
        return document.chapters[location.chapterIndex].title
    }

    /// TXT 目录跳转：章节第一个段落的扁平下标。
    func firstParagraphIndex(ofChapter chapterID: UUID) -> Int? {
        paragraphRangeByChapterID[chapterID]?.lowerBound
    }

    /// 某一段中优先使用正在朗读的句子，否则用第一句。
    func progressSentence(inParagraph paragraphIndex: Int, activeSentenceID: UUID?) -> Sentence? {
        guard paragraphs.indices.contains(paragraphIndex) else { return nil }
        let paragraph = paragraphs[paragraphIndex]
        if let activeSentenceID,
           let sentence = paragraph.sentences.first(where: { $0.id == activeSentenceID }) {
            return sentence
        }
        return paragraph.sentences.first
    }
}
