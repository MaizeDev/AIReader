import XCTest
import ReadiumShared

@testable import AIReader

@MainActor
final class ReaderSearchTests: XCTestCase {
    // 每个内层数组是一段，元素是原文中的句子；直接生成，排除分句与解析耗时。
    private func makeIndex(_ blocks: [[String]], locator source: String? = nil) -> DocumentIndex {
        let paragraphs = blocks.enumerated().map { p, texts in
            var offset = 0
            let locator = source ?? SourceLocator.txtParagraph(p)
            let sentences = texts.enumerated().map { s, text in
                let length = text.utf16.count
                defer { offset += length }
                return Sentence(id: UUID(), orderIndex: s, originalText: text, languageCode: "zh",
                                sourceLocator: locator, sourceUTF16Offset: offset, sourceUTF16Length: length,
                                segmentationVersion: Sentence.segmentationVersion)
            }
            return Paragraph(id: UUID(), orderIndex: p, originalText: texts.joined(),
                             sourceLocator: locator, sentences: sentences)
        }
        let chapter = Chapter(id: UUID(), orderIndex: 0, title: "自制样本", sourceLocator: nil, paragraphs: paragraphs)
        return DocumentIndex(document: PublicationDocument(bookID: UUID(), chapters: [chapter]))
    }

    func testRepeatedChineseAfterEmojiJumpsToSelectedOccurrence() async throws {
        let first = "序言🌙。"
        let prefix = "👩🏽‍🚀在"
        let middle = "目标和🇨🇳"
        let index = makeIndex([["另段。"], [first, prefix + middle + "目标。"]])
        let hits = try await ReaderSearchService.search(" 目标\n", in: index)
        XCTAssertEqual(Set(hits.map(\.id)).count, 2)
        XCTAssertEqual(hits.first?.textAnchor(in: index), TextAnchor(1, offset: (first + prefix).utf16.count))
        XCTAssertEqual(hits.last?.textAnchor(in: index), TextAnchor(1, offset: (first + prefix + middle).utf16.count))
    }

    func testRepeatedEmojiIsIndividuallySelectable() async throws {
        let index = makeIndex([["甲🌙乙🌙🌙"]])
        let hits = try await ReaderSearchService.search("🌙", in: index)
        XCTAssertEqual(hits.compactMap { $0.textAnchor(in: index)?.offset }, [1, 4, 6])
    }

    func testLateMatchInVeryLongSentence() async throws {
        let prefix = String(repeating: "春天的风🌸", count: 32_768)
        let index = makeIndex([[prefix + "长河落日"]])
        let hits = try await ReaderSearchService.search("长河", in: index)
        XCTAssertEqual(hits.first?.textAnchor(in: index), TextAnchor(0, offset: prefix.utf16.count))
    }

    func testCancelledQueryDoesNotReturnResults() async throws {
        let index = makeIndex([["目标"]])
        let task = Task { try await ReaderSearchService.search("目标", in: index) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("已取消的请求不能返回可发布的结果")
        } catch is CancellationError {}
    }

    func testSelectedMatchAndPreviewKeepOriginalCaseAndCanonicalLength() async throws {
        let index = makeIndex([["起Cafe\u{301}和CAFÉ尾"]])
        let hits = try await ReaderSearchService.search("café", in: index)
        XCTAssertEqual(hits.map(\.id.range), [NSRange(location: 1, length: 5), NSRange(location: 7, length: 4)])
        XCTAssertEqual(hits.map(\.match), ["Cafe\u{301}", "CAFÉ"])
        XCTAssertEqual(hits.last?.before, "起Cafe\u{301}和")
        XCTAssertEqual(hits.last?.after, "尾")
        XCTAssertNil(hits.first?.textAnchor(in: makeIndex([["另一份索引"]])))
    }

    func testDoesNotSplitEmojiAndClipsLongContext() async throws {
        let family = "👨‍👩‍👧‍👦"
        let text = String(repeating: family, count: 80) + "👩目标" + String(repeating: family, count: 80)
        let index = makeIndex([[text]])
        let hits = try await ReaderSearchService.search("👩", in: index)
        XCTAssertEqual(hits.count, 1)
        let hit = try XCTUnwrap(hits.first)
        XCTAssertEqual(hit.id.range.location, family.utf16.count * 80)
        XCTAssertTrue(hit.before.allSatisfy { $0 == Character(family) })
        XCTAssertTrue(hit.after.dropFirst(2).allSatisfy { $0 == Character(family) })
        XCTAssertLessThan(hit.before.utf16.count + hit.after.utf16.count, 96)
        let families = try await ReaderSearchService.search(family, in: index)
        guard families.count == 160 else { return XCTFail("应保留 160 处完整的家庭 emoji") }
        XCTAssertEqual(families[1].id.range.location, family.utf16.count)
    }

    func testOrderedNonOverlappingResultsAreLimitedAcrossSentences() async throws {
        let index = makeIndex([["哈哈哈", "哈"], [String(repeating: "哈", count: 500)]])
        let hits = try await ReaderSearchService.search("哈哈", in: index)
        guard hits.count == 200 else { return XCTFail("应当截取前 200 处命中") }
        XCTAssertEqual(Set(hits.map(\.id)).count, 200)
        XCTAssertEqual(hits[0].textAnchor(in: index), TextAnchor(0))
        XCTAssertEqual(hits[1].textAnchor(in: index), TextAnchor(1))
        XCTAssertEqual(hits.last?.textAnchor(in: index), TextAnchor(1, offset: 396))
        XCTAssertEqual(hits.first?.chapter, "自制样本")
    }

    func testClearingOrChangingQueryInvalidatesResultsEvenForABA() async throws {
        let index = makeIndex([["旧词和新词"]])
        let old = try await ReaderSearchService.search("旧词", in: index)
        let new = try await ReaderSearchService.search("新词", in: index)
        let state = ReaderSearchState()
        state.query = "旧词"
        let first = state.request(in: index)
        let (started, signal) = AsyncStream<Void>.makeStream()
        let (paused, gate) = AsyncStream<Void>.makeStream()
        let late = Task {
            await state.run(first, debounce: .zero) { _, _ in
                signal.yield(())
                for await _ in paused { break }
                return old
            }
        }
        for await _ in started { break }
        state.query = "新词"
        let second = state.request(in: index)
        await state.run(second, debounce: .zero) { _, _ in new }
        XCTAssertEqual(state.hits(for: second)?.first?.match, "新词")
        state.query = "旧词"
        let third = state.request(in: index)
        XCTAssertFalse(first == third)
        XCTAssertNil(state.hits(for: second))
        // 故意不取消第一次 A，且让它在第三次请求之后完成。
        await state.run(third, debounce: .zero) { _, _ in [] }
        gate.finish()
        await late.value
        XCTAssertEqual(state.hits(for: third)?.count, 0)
        XCTAssertNil(state.hits(for: first))
        state.query = ""
        XCTAssertNil(state.hits(for: third))
        await state.run(state.request(in: index), debounce: .zero) { _, _ in
            XCTFail("清空不应扫描")
            return []
        }
    }

    func testIndexReadyAndEmptyInput() async throws {
        let index = makeIndex([["正文"]])
        let state = ReaderSearchState()
        state.query = " 正文 "
        let parsing = state.request(in: .empty)
        let ready = state.request(in: index)
        XCTAssertFalse(parsing == ready)
        XCTAssertEqual(ready.query, "正文")
        await state.run(parsing, debounce: .zero) { _, _ in
            XCTFail("解析中不应扫描")
            return []
        }
        await state.run(ready, debounce: .zero)
        XCTAssertEqual(state.hits(for: ready)?.first?.match, "正文")
        XCTAssertNil(state.hits(for: state.request(in: makeIndex([["另一本书"]]))))
        let empty = try await ReaderSearchService.search("\n \t", in: index)
        let noIndex = try await ReaderSearchService.search("正文", in: .empty)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertTrue(noIndex.isEmpty)
    }

    func testRebuiltIndexWithSameFirstSentenceInvalidatesOldRows() async throws {
        let index = makeIndex([["开头"], ["原文"]])
        let document = try XCTUnwrap(index.document)
        let chapter = try XCTUnwrap(document.chapters.first)
        let changed = Chapter(id: chapter.id, orderIndex: 0, title: chapter.title, sourceLocator: nil,
                              paragraphs: [index.paragraphs[0], makeIndex([["新文"]]).paragraphs[0]])
        let rebuilt = DocumentIndex(document: PublicationDocument(bookID: document.bookID, chapters: [changed]))
        let state = ReaderSearchState()
        state.query = "原文"
        let old = state.request(in: index)
        await state.run(old, debounce: .zero)
        XCTAssertEqual(state.hits(for: old)?.count, 1)
        let current = state.request(in: rebuilt)
        XCTAssertFalse(old == current)
        XCTAssertNil(state.hits(for: current))
        await state.run(current, debounce: .zero)
        XCTAssertEqual(state.hits(for: current)?.count, 0)
        XCTAssertNil(state.hits(for: old))
    }

    func testCancellationAfterScanBeforePublication() async {
        let index = makeIndex([["正文"]])
        let state = ReaderSearchState()
        state.query = "正文"
        let request = state.request(in: index)
        let task = Task {
            await state.run(request, debounce: .zero) { query, index in
                let hits = try await ReaderSearchService.search(query, in: index)
                withUnsafeCurrentTask { $0?.cancel() }
                return hits
            }
        }
        await task.value
        XCTAssertTrue(task.isCancelled)
        XCTAssertNil(state.hits(for: request))
    }

    func testEPUBSelectionCarriesOriginalMatchAndContext() async throws {
        let locator = #"{"href":"a.xhtml","type":"application/xhtml+xml","locations":{"progression":0.3}}"#
        let index = makeIndex([["A🌙a尾"]], locator: locator)
        let hits = try await ReaderSearchService.search("a", in: index)
        let selected = try XCTUnwrap(hits.last?.epubLocator(in: index))
        XCTAssertEqual(selected.href.string, "a.xhtml")
        XCTAssertEqual(selected.locations.progression, 0.3)
        XCTAssertEqual(selected.text.before, "A🌙")
        XCTAssertEqual(selected.text.highlight, "a")
        XCTAssertEqual(selected.text.after, "尾")
    }

    func testBoundarySearchKeepsCrossingAndAdjacentHits() async throws {
        let prefix = String(repeating: "山", count: 16_383)
        for word in ["江南", "👩🏽‍🚀", "cafe\u{301}"] {
            let index = makeIndex([[prefix + word + word + prefix]])
            let hits = try await ReaderSearchService.search(word.precomposedStringWithCanonicalMapping, in: index)
            XCTAssertEqual(hits.map(\.id.range.location), [16_383, 16_383 + word.utf16.count])
        }
        let equivalent = try await ReaderSearchService.search("神", in: makeIndex([["神"]]))
        XCTAssertEqual(equivalent.count, 1)
    }

    func testActualSegmentationAndPageLookupForSecondMatch() async throws {
        let text = "序言。🌙命中" + String(repeating: "清风明月", count: 100) + "🌙命中。"
        let block = SourceTextBlock(text: text, locator: SourceLocator.txtParagraph(0))
        let document = SentenceSegmentationService().makeDocument(bookID: UUID(), chapters: [
            SourceChapter(title: "一", locator: nil, paragraphs: [block])
        ])
        let index = DocumentIndex(document: document)
        let hits = try await ReaderSearchService.search("命中", in: index)
        XCTAssertEqual(hits.count, 2)
        let first = try XCTUnwrap(hits.first?.textAnchor(in: index))
        let second = try XCTUnwrap(hits.last?.textAnchor(in: index))
        XCTAssertEqual(second.offset, (text as NSString).range(of: "命中", options: .backwards).location)
        let pages = try await ReaderPagination.paginate(index, layout: .init(
            size: CGSize(width: 260, height: 230), fontSize: 24, spacing: 9))
        XCTAssertGreaterThan(pages.page(at: second), pages.page(at: first))
    }

    func testPDFSelectionKeepsItsSourcePage() async throws {
        let locator = SourceLocator.pdfParagraph(page: 7, paragraph: 2)
        let index = makeIndex([["甲🌙甲"]], locator: locator)
        let hits = try await ReaderSearchService.search("甲", in: index)
        let selected = try XCTUnwrap(hits.last?.sentence(in: index))
        XCTAssertEqual(SourceLocator.pdfPageNumber(from: selected.sourceLocator), 7)
        XCTAssertNil(hits.last?.epubLocator(in: index))
    }
}
