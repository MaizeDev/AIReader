import PDFKit
import ReadiumShared
import XCTest

@testable import AIReader

@MainActor
final class ReaderTests: XCTestCase {
    func testSpeechLongDistanceJumpUsesTargetAnchorAndCanContinue() throws {
        let text = String(repeating: "自造长篇正文，检查远距离跳段响应与定位。\n", count: 25_000) as NSString
        let size = CGSize(width: 220, height: 320)
        let first = try XCTUnwrap(TextPage(text: text, start: 0, size: size, fontSize: 23))
        for location in [text.length / 10, text.length - 1] {
            var starts = [first.range.location]
            let began = ProcessInfo.processInfo.systemUptime
            let target = try XCTUnwrap(TextPage.following(
                location, text: text, current: first, starts: &starts, size: size, fontSize: 23
            ))
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            print("R2-10 jump utf16=\(text.length) target=\(location) start=\(target.range.location) length=\(target.range.length) history=\(starts.count) seconds=\(elapsed)")
            XCTAssertTrue(NSLocationInRange(location, target.range))
            XCTAssertEqual(target.range.location, location)
            XCTAssertEqual(starts, [target.range.location])
            XCTAssertLessThanOrEqual(NSMaxRange(target.range), text.length)
            if NSMaxRange(target.range) < text.length {
                let next = try XCTUnwrap(TextPage.following(
                    NSMaxRange(target.range), text: text, current: target, starts: &starts, size: size, fontSize: 23
                ))
                XCTAssertEqual(starts, [target.range.location, next.range.location])
                let back = try XCTUnwrap(TextPage.following(
                    target.range.location, text: text, current: next, starts: &starts, size: size, fontSize: 23
                ))
                XCTAssertEqual(back.range, target.range)
            }
            let early = try XCTUnwrap(TextPage.following(
                0, text: text, current: target, starts: &starts, size: size, fontSize: 23
            ))
            XCTAssertEqual(early.range, first.range)
            XCTAssertEqual(starts, [0])
        }
    }

    func testSpeechDistantUnicodeJumpKeepsWholeCharacterAndRelayoutAnchor() throws {
        let prefix = String(repeating: "甲", count: 5000)
        let size = CGSize(width: 180, height: 200)
        for character in ["😀", "e\u{301}", "👩🏽‍💻", "🇨🇳", "\r\n"] {
            let text = (prefix + character + String(repeating: "乙，继续阅读。", count: 100)) as NSString
            let first = try XCTUnwrap(TextPage(text: text, start: 0, size: size, fontSize: 23))
            for inside in 1..<character.utf16.count {
                var starts = [0]
                let location = prefix.utf16.count + inside
                let target = try XCTUnwrap(TextPage.following(
                    location, text: text, current: first, starts: &starts, size: size, fontSize: 23
                ))
                XCTAssertEqual(target.range.location, prefix.utf16.count)
                XCTAssertTrue(NSLocationInRange(location, target.range))
                XCTAssertEqual(target.range, text.rangeOfComposedCharacterSequences(for: target.range))
                XCTAssertEqual(starts, [target.range.location])
                let changed = try XCTUnwrap(TextPage.relayout(
                    text: text, current: target, initialOffset: 0, starts: &starts, size: size, fontSize: 30
                ))
                XCTAssertEqual(changed.range.location, target.range.location)
                XCTAssertEqual(starts, [changed.range.location])
            }
        }
    }

    func testSpeechForwardFollowKeepsAdjacentHistoryAndFailedJumpLeavesItUnchanged() throws {
        let text = String(repeating: "短距离跟随保留已经访问的页。\n", count: 500) as NSString
        let size = CGSize(width: 180, height: 200)
        let first = try XCTUnwrap(TextPage(text: text, start: 0, size: size, fontSize: 23))
        let expectedNext = try XCTUnwrap(TextPage(text: text, start: NSMaxRange(first.range), size: size, fontSize: 23))
        var starts = [0]
        let next = try XCTUnwrap(TextPage.following(
            NSMaxRange(expectedNext.range) - 1, text: text, current: first, starts: &starts, size: size, fontSize: 23
        ))
        XCTAssertEqual(next.range, expectedNext.range)
        XCTAssertEqual(starts, [0, next.range.location])
        let history = starts
        XCTAssertNil(TextPage.following(
            text.length - 1, text: text, current: next, starts: &starts, size: .zero, fontSize: 23
        ))
        XCTAssertEqual(starts, history)
        let back = try XCTUnwrap(TextPage.following(
            first.range.location, text: text, current: next, starts: &starts, size: size, fontSize: 23
        ))
        XCTAssertEqual(back.range, first.range)
        XCTAssertEqual(starts, [0])
    }

    func testTextRelayoutDiscardsHistoryForFontAndViewportChanges() throws {
        let text = String(repeating: "　　雨后👩🏽‍💻，Café e\u{301}。\r\n下一段正文，继续阅读。\n", count: 300) as NSString
        let originalSize = CGSize(width: 280, height: 420)
        let changes: [(CGSize, CGFloat)] = [
            (originalSize, 34), (originalSize, 16),
            (CGSize(width: 180, height: 420), 23), (CGSize(width: 280, height: 680), 23)
        ]
        var original = try XCTUnwrap(TextPage(text: text, start: 0, size: originalSize, fontSize: 23))
        var history = [original.range.location]
        for _ in 0..<4 {
            original = try XCTUnwrap(TextPage(text: text, start: NSMaxRange(original.range),
                                              size: originalSize, fontSize: 23))
            history.append(original.range.location)
        }
        for (size, font) in changes {
            var starts = history
            let page = try XCTUnwrap(TextPage.relayout(
                text: text, current: original, initialOffset: 0, starts: &starts, size: size, fontSize: font
            ))
            XCTAssertEqual(page.range.location, original.range.location)
            XCTAssertEqual(starts, [page.range.location])
            XCTAssertEqual(page.range, text.rangeOfComposedCharacterSequences(for: page.range))
            let next = try XCTUnwrap(TextPage.following(
                NSMaxRange(page.range), text: text, current: page, starts: &starts, size: size, fontSize: font
            ))
            XCTAssertEqual(next.range.location, NSMaxRange(page.range))
            let back = try XCTUnwrap(TextPage.following(
                page.range.location, text: text, current: next, starts: &starts, size: size, fontSize: font
            ))
            XCTAssertEqual(back.range, page.range)
            XCTAssertEqual(starts, [page.range.location])
            let previous = try XCTUnwrap(TextPage.previousStart(
                text: text, currentStart: page.range.location, currentLength: page.range.length,
                size: size, fontSize: font
            ))
            let earlier = try XCTUnwrap(TextPage(text: text, start: previous, size: size, fontSize: font))
            XCTAssertLessThan(earlier.range.location, page.range.location)
            // 恢复位置的反向估算可重叠，但必须覆盖当前锚点，不能留下旧布局的空洞。
            XCTAssertGreaterThanOrEqual(NSMaxRange(earlier.range), page.range.location)
        }
    }

    func testTextRelayoutPreservesActualOffsetAfterRestoreAndSpeechFollow() throws {
        let text = (String(repeating: "甲", count: 99) + "👩🏽‍💻"
                    + String(repeating: "　段落 e\u{301}，继续朗读。\r\n", count: 400)) as NSString
        let size = CGSize(width: 220, height: 320)
        var starts = [0]
        let restored = try XCTUnwrap(TextPage.relayout(
            text: text, current: nil, initialOffset: 102, starts: &starts, size: size, fontSize: 23
        ))
        XCTAssertEqual(restored.range.location, 99)
        XCTAssertEqual(starts, [99])
        let followed = try XCTUnwrap(TextPage.following(
            NSMaxRange(restored.range), text: text, current: restored, starts: &starts, size: size, fontSize: 23
        ))
        XCTAssertGreaterThan(starts.count, 1)
        let changed = try XCTUnwrap(TextPage.relayout(
            text: text, current: followed, initialOffset: 102, starts: &starts, size: size, fontSize: 30
        ))
        XCTAssertEqual(changed.range.location, followed.range.location)
        XCTAssertEqual(starts, [changed.range.location])
        let early = try XCTUnwrap(TextPage.following(
            102, text: text, current: changed, starts: &starts, size: size, fontSize: 30
        ))
        XCTAssertEqual(early.range.location, 99)
        let repeated = try XCTUnwrap(TextPage.relayout(
            text: text, current: early, initialOffset: 4000, starts: &starts, size: size, fontSize: 23
        ))
        XCTAssertEqual(repeated.range.location, 99)
        XCTAssertEqual(starts, [99])
    }

    func testTextRelayoutFailurePreservesHistoryUntilValidSizeReturns() throws {
        let text = String(repeating: "用于窗口尺寸暂时无效的自造正文。\n", count: 400) as NSString
        let size = CGSize(width: 220, height: 320)
        let current = try XCTUnwrap(TextPage(text: text, start: 4000, size: size, fontSize: 23))
        var starts = [0, 1000, current.range.location]
        let history = starts
        XCTAssertNil(TextPage.relayout(
            text: text, current: current, initialOffset: 0, starts: &starts, size: .zero, fontSize: 23
        ))
        XCTAssertEqual(starts, history)
        let recovered = try XCTUnwrap(TextPage.relayout(
            text: text, current: current, initialOffset: 0, starts: &starts, size: size, fontSize: 30
        ))
        XCTAssertEqual(recovered.range.location, current.range.location)
        XCTAssertEqual(starts, [current.range.location])
    }

    func testTextPageBoundariesPreserveUnicodeAndParagraphs() throws {
        let text = String(repeating: "　　雨后，🌧️河面很平静。👨‍👩‍👦 Café e\u{301}。\r\n\n下一段...", count: 190) as NSString
        var offset = 0
        var reconstructed = ""
        let size = CGSize(width: 328, height: 640)
        while offset < text.length {
            let page = try XCTUnwrap(TextPage(text: text, start: offset, size: size, fontSize: 23))
            XCTAssertEqual(page.range.location, offset)
            XCTAssertEqual(text.rangeOfComposedCharacterSequences(for: page.range), page.range)
            XCTAssertGreaterThan(page.range.length, 0)
            reconstructed += text.substring(with: page.range)
            offset = NSMaxRange(page.range)
        }
        XCTAssertEqual(reconstructed, text as String)
        XCTAssertNil(TextPage(text: text, start: offset, size: size, fontSize: 23))
    }

    func testLargePageIsNotTruncatedAtWindowBoundary() throws {
        let text = String(repeating: "A", count: 5000) as NSString
        let page = try XCTUnwrap(TextPage(text: text, start: 0, size: .init(width: 1200, height: 1500), fontSize: 11))
        XCTAssertEqual(page.range.length, text.length)
    }

    func testRestoredTextPageStartKeepsWholeComposedCharacter() throws {
        let prefix = String(repeating: "甲", count: 99)
        let size = CGSize(width: 328, height: 640)
        for character in ["😀", "e\u{301}", "👩🏽‍💻", "🇨🇳", "\r\n"] {
            let suffix = character + "乙"
            let text = (prefix + suffix) as NSString
            for inside in 1..<character.utf16.count {
                let page = try XCTUnwrap(TextPage(text: text, start: prefix.utf16.count + inside,
                                                size: size, fontSize: 23))
                XCTAssertEqual(page.range.location, prefix.utf16.count)
                XCTAssertLessThanOrEqual(NSMaxRange(page.range), text.length)
                guard NSMaxRange(page.range) <= text.length else { continue }
                XCTAssertEqual(page.range, text.rangeOfComposedCharacterSequences(for: page.range))
                XCTAssertEqual(text.substring(with: page.range), suffix)
            }
        }
    }

    func testPreviousPageFromSpeechTailKeepsEmojiInsideTextBounds() throws {
        let text = (String(repeating: "甲", count: 99) + "😀乙") as NSString
        let size = CGSize(width: 328, height: 640)
        let segments = SpeechSegmenter.details(of: text as String, firstMaxLength: 100)
        let restored = try XCTUnwrap(segments.last).location
        XCTAssertEqual(restored, 101)
        let current = try XCTUnwrap(TextPage(text: text, start: restored, size: size, fontSize: 23))
        let previous = try XCTUnwrap(TextPage.previousStart(text: text, currentStart: restored,
                                                          currentLength: current.range.length,
                                                          size: size, fontSize: 23))
        XCTAssertEqual(previous, 99)
        let page = try XCTUnwrap(TextPage(text: text, start: previous, size: size, fontSize: 23))
        XCTAssertEqual(page.range.location, previous)
        XCTAssertLessThanOrEqual(NSMaxRange(page.range), text.length)
        guard NSMaxRange(page.range) <= text.length else { return }
        XCTAssertEqual(page.range, text.rangeOfComposedCharacterSequences(for: page.range))
        XCTAssertEqual(text.substring(with: page.range), "😀乙")
    }

    func testPagingForwardAfterRestoringInsideCharacterPreservesRemainingText() throws {
        let prefix = String(repeating: "甲", count: 99)
        let remaining = "👩🏽‍💻" + String(repeating: "　雨后，🌧️河面。e\u{301}🇨🇳\r\n", count: 50)
        let text = (prefix + remaining) as NSString
        let size = CGSize(width: 180, height: 200)
        var offset = prefix.utf16.count + 3
        var reconstructed = ""
        while offset < text.length {
            let page = try XCTUnwrap(TextPage(text: text, start: offset, size: size, fontSize: 23))
            XCTAssertLessThanOrEqual(NSMaxRange(page.range), text.length)
            guard NSMaxRange(page.range) <= text.length else { return }
            XCTAssertEqual(page.range, text.rangeOfComposedCharacterSequences(for: page.range))
            reconstructed += text.substring(with: page.range)
            let next = NSMaxRange(page.range)
            XCTAssertGreaterThan(next, offset)
            guard next > offset else { return }
            offset = next
        }
        XCTAssertEqual(reconstructed, remaining)
    }

    func testPreviousStartBacksUpFromRestoredMiddlePosition() throws {
        // 从中间偏移恢复时，向前翻页应能找到覆盖当前页起点的上一页。
        let text = String(repeating: "这是一段用于验证回退分页的中文正文内容。", count: 400) as NSString
        let size = CGSize(width: 328, height: 640)
        let middle = 4000
        let current = try XCTUnwrap(TextPage(text: text, start: middle, size: size, fontSize: 23))
        let previous = try XCTUnwrap(
            TextPage.previousStart(text: text, currentStart: middle, currentLength: current.range.length,
                                   size: size, fontSize: 23)
        )
        XCTAssertLessThan(previous, middle)
        let page = try XCTUnwrap(TextPage(text: text, start: previous, size: size, fontSize: 23))
        XCTAssertLessThanOrEqual(NSMaxRange(page.range), middle + current.range.length)
        XCTAssertGreaterThan(NSMaxRange(page.range), previous)
    }

    func testSpeechRereadFromRestoredMiddleDisplaysBeginning() throws {
        let text = String(repeating: "这是一段自造的朗读正文，验证正文与朗读位置一致。\n", count: 400) as NSString
        let size = CGSize(width: 328, height: 640)
        let current = try XCTUnwrap(TextPage(text: text, start: 4000, size: size, fontSize: 23))
        var starts = [current.range.location]
        let target = try XCTUnwrap(TextPage.following(0, text: text, current: current,
                                                     starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(target.range.location, 0)
        XCTAssertTrue(NSLocationInRange(0, target.range))
        XCTAssertEqual(starts, [0])
    }

    func testSpeechPreviousSegmentBeforeRestoredStackDisplaysTarget() throws {
        let text = String(repeating: "这是用于上一段和跳段的自造正文。\n", count: 500) as NSString
        let size = CGSize(width: 180, height: 200)
        let segments = SpeechSegmenter.details(of: text as String, firstMaxLength: 100)
        let index = try XCTUnwrap(segments.indices.first { segments[$0].location > 4000 })
        let current = try XCTUnwrap(TextPage(text: text, start: segments[index].location, size: size, fontSize: 23))
        for location in [segments[index - 1].location, segments[2].location] {
            var starts = [current.range.location]
            let target = try XCTUnwrap(TextPage.following(location, text: text, current: current,
                                                         starts: &starts, size: size, fontSize: 23))
            XCTAssertTrue(NSLocationInRange(location, target.range))
            XCTAssertEqual(starts, [target.range.location])
            XCTAssertLessThanOrEqual(target.range.location, location)
        }
    }

    func testSpeechJumpBeforeRestoredHistoryDiscardsOldBranchAndCanContinue() throws {
        let text = (String(repeating: "甲", count: 99) + "👩🏽‍💻" + String(repeating: "正文，继续朗读。", count: 1000)) as NSString
        let size = CGSize(width: 180, height: 200)
        let restored = try XCTUnwrap(TextPage(text: text, start: 4000, size: size, fontSize: 23))
        var starts = [restored.range.location]
        let advanced = try XCTUnwrap(TextPage.following(NSMaxRange(restored.range), text: text, current: restored,
                                                       starts: &starts, size: size, fontSize: 23))
        XCTAssertGreaterThan(starts.count, 1)
        let target = try XCTUnwrap(TextPage.following(102, text: text, current: advanced,
                                                     starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(target.range.location, 99)
        XCTAssertTrue(NSLocationInRange(102, target.range))
        XCTAssertEqual(starts, [99])
        let nextLocation = NSMaxRange(target.range)
        let next = try XCTUnwrap(TextPage.following(nextLocation, text: text, current: target,
                                                   starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(next.range.location, nextLocation)
        let back = try XCTUnwrap(TextPage.following(99, text: text, current: next,
                                                   starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(back.range, target.range)
        XCTAssertEqual(starts, [99])
    }

    func testSpeechFollowKeepsKnownPageAndRejectsInvalidOffsets() throws {
        let text = String(repeating: "自造正文，验证已知历史和页内朗读。", count: 400) as NSString
        let size = CGSize(width: 180, height: 200)
        let restored = try XCTUnwrap(TextPage(text: text, start: 4000, size: size, fontSize: 23))
        var starts = [restored.range.location]
        let advanced = try XCTUnwrap(TextPage.following(NSMaxRange(restored.range), text: text, current: restored,
                                                       starts: &starts, size: size, fontSize: 23))
        let history = starts
        let same = try XCTUnwrap(TextPage.following(advanced.range.location + 1, text: text, current: advanced,
                                                   starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(same.range, advanced.range)
        XCTAssertEqual(starts, history)
        XCTAssertNil(TextPage.following(-1, text: text, current: advanced, starts: &starts, size: size, fontSize: 23))
        XCTAssertNil(TextPage.following(text.length, text: text, current: advanced, starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(starts, history)
        let back = try XCTUnwrap(TextPage.following(4001, text: text, current: advanced,
                                                   starts: &starts, size: size, fontSize: 23))
        XCTAssertEqual(back.range, restored.range)
        XCTAssertEqual(starts, [4000])
    }

    func testTextDecodingAndBlankFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        for data in [Data("中文".utf8), try XCTUnwrap("中文".data(using: .utf16)), Data([0xd6, 0xd0, 0xce, 0xc4])] {
            try data.write(to: url)
            let text = try await ReaderFile.text(at: url)
            XCTAssertEqual(text as String, "中文")
        }
        try Data(" \n\t".utf8).write(to: url)
        do {
            _ = try await ReaderFile.text(at: url)
            XCTFail("空白文件不应进入阅读页")
        } catch CocoaError.fileReadInapplicableStringEncoding {}
    }

    func testUTF8ChineseTextWithoutWhitespaceDecodesCorrectly() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let text = "一本书第一章正文没有任何空白字符"
        try XCTUnwrap(text.data(using: .utf8)).write(to: url)
        let decoded = try await ReaderFile.text(at: url)
        XCTAssertEqual(decoded as String, text)
    }

    func testGB18030EncodedChineseTextDecodesCorrectly() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let gb18030Raw = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let gb18030 = String.Encoding(rawValue: gb18030Raw)
        let text = "一本书"
        try XCTUnwrap(text.data(using: gb18030)).write(to: url)
        let decoded = try await ReaderFile.text(at: url)
        XCTAssertEqual(decoded as String, text)
    }

    func testGB18030BytesThatLookLikeValidUTF8DecodeAsChinese() async throws {
        // “为一”的 GB18030 字节 ce aa d2 bb 恰为合法 UTF-8，旧逻辑会误按 UTF-8
        // 解成“Ϊһ”并直接返回，不再回退到 GB18030。
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let gb18030Raw = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let gb18030 = String.Encoding(rawValue: gb18030Raw)
        let text = "为一"
        try XCTUnwrap(text.data(using: gb18030)).write(to: url)
        let decoded = try await ReaderFile.text(at: url)
        XCTAssertEqual(decoded as String, text)
    }

    func testPDFPageCountAndInvalidFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 320, height: 480))
        try renderer.writePDF(to: url) { context in
            context.beginPage()
            context.beginPage()
        }
        let pdf = try await ReaderFile.pdf(at: url)
        XCTAssertEqual(pdf.pageCount, 2)
        try Data().write(to: url, options: .atomic)
        do {
            _ = try await ReaderFile.pdf(at: url)
            XCTFail("损坏的 PDF 不应进入阅读页")
        } catch BookImportError.unableToReadPDF {}
    }

    func testEPUBStartsAtBodyLandmarkWithoutDroppingEarlierPages() throws {
        let publication = try Publication(json: [
            "metadata": ["title": "样书"],
            "readingOrder": [
                ["href": "title.xhtml", "type": "application/xhtml+xml"],
                ["href": "chapter.xhtml", "type": "application/xhtml+xml"]
            ],
            "landmarks": [["href": "chapter.xhtml#start", "rel": ["start"]]]
        ] as JSONValue)
        let start = try XCTUnwrap(ReadiumPublicationService().initialLocation(in: publication))
        XCTAssertEqual(start.href.string, "chapter.xhtml")
        XCTAssertEqual(start.locations.fragments, ["start"])
        XCTAssertEqual(publication.readingOrder.count, 2)
    }

    func testTextPageNeverLoopsOnExtremelyLongText() throws {
        // 超长单段文本：分页窗口倍增应在有限轮次内收敛，不能因窗口持续增大而死循环。
        let text = String(repeating: "长句，没有任何空白字符。", count: 2000) as NSString
        let size = CGSize(width: 320, height: 568)
        var offset = 0
        var pages = 0
        while offset < text.length {
            guard let page = TextPage(text: text, start: offset, size: size, fontSize: 23) else { break }
            XCTAssertEqual(page.range.location, offset)
            XCTAssertGreaterThan(page.range.length, 0)
            offset = NSMaxRange(page.range)
            pages += 1
            XCTAssertLessThanOrEqual(pages, 10_000, "分页应在有限轮次内完成，不应死循环")
        }
        XCTAssertGreaterThan(pages, 0)
        XCTAssertEqual(offset, text.length)
    }
}
