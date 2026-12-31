import ReadiumShared
import XCTest

@testable import AIReader

final class EPUBSpeechContentTests: XCTestCase {
    func testMixedChaptersKeepOriginalTextAndLocators() async throws {
        let title = locator(1, 0)
        let body = locator(1, 1)
        let space = locator(1, 2)
        let image = locator(2, 0)
        let end = locator(2, 1)
        let elements: [any ContentElement] = [
            TextContentElement(locator: title, role: .heading(level: 1), segments: [
                .init(locator: title, text: "　第一章 "),
            ]),
            TextContentElement(locator: body, role: .body, segments: [
                .init(locator: body, text: "👩🏽‍💻e\u{301}"), .init(locator: body, text: "𠀋。\r\n下一行\r"),
            ]),
            TextContentElement(locator: space, role: .body, segments: [.init(locator: space, text: " \t　")]),
            SVGContentElement(locator: image, svg: "<svg/>", attributes: [.init(key: .accessibilityLabel, value: "图🎨")]),
            SVGContentElement(locator: end, svg: "<svg/>", caption: " 🇨🇳尾。 "),
        ]
        let value = await EPUBSpeechContent.extract(from: ScriptedEPUBContent { index in
            elements.indices.contains(index) ? elements[index] : nil
        })
        let result = try XCTUnwrap(value)
        let expected = "　第一章 \n👩🏽‍💻e\u{301}𠀋。\r\n下一行\r\n \t　\n图🎨\n 🇨🇳尾。 "
        XCTAssertEqual(Array(result.text.utf16), Array(expected.utf16))
        XCTAssertEqual(result.anchors.map(\.locator), [title, body, space, image, end])
        let offsets = [0, 6, 25, 29, 33]
        XCTAssertEqual(result.anchors.map(\.offset), offsets)
        for (index, offset) in offsets.enumerated() {
            XCTAssertEqual(result.anchor(at: offset), result.anchors[index])
            if index > 0 { XCTAssertEqual(result.anchor(at: offset - 1), result.anchors[index - 1]) }
        }
        let segments = SpeechSegmenter.details(of: result.text)
        XCTAssertEqual(segments.map(\.location), [1, 6, 20, 29, 34])
        XCTAssertEqual(segments.compactMap { result.anchor(at: $0.location)?.locator }, [title, body, body, image, end])
    }

    func testShortFirstSegmentStillFollowsEPUBAtOriginalUTF16Anchors() async throws {
        let first = locator(1, 0)
        let second = locator(2, 0)
        let paragraph = "　" + String(repeating: "𠮷", count: 120) + "。"
        let elements = [
            TextContentElement(locator: first, role: .body, segments: [.init(locator: first, text: paragraph)]),
            TextContentElement(locator: second, role: .body, segments: [.init(locator: second, text: "另一章。")]),
        ]
        let value = await EPUBSpeechContent.extract(from: ScriptedEPUBContent { index in
            elements.indices.contains(index) ? elements[index] : nil
        })
        let content = try XCTUnwrap(value)
        let segments = SpeechSegmenter.details(of: content.text, firstMaxLength: 100)
        XCTAssertEqual(segments.map(\.location), [1, 201, paragraph.utf16.count + 1])
        XCTAssertEqual(segments.compactMap { content.anchor(at: $0.location)?.locator }, [first, first, second])
    }

    func testSkipsNonTextNilAndEmptyWithoutExtraSeparators() async throws {
        let a = locator(1, 0)
        let b = locator(2, 0)
        let ignored: [any ContentElement] = [
            AnyEquatableContentElement(SVGContentElement(locator: a, svg: "<svg/>", caption: "隐藏")),
            SVGContentElement(locator: a, svg: "<svg/>"),
            TextContentElement(locator: a, role: .body, segments: []),
        ]
        let first = SVGContentElement(locator: a, svg: "<svg/>", caption: "甲")
        let last = SVGContentElement(locator: b, svg: "<svg/>", caption: "乙")
        for elements in [ignored, ignored + [first] + ignored + [last] + ignored] {
            let value = await EPUBSpeechContent.extract(from: ScriptedEPUBContent { index in
                elements.indices.contains(index) ? elements[index] : nil
            })
            let result = try XCTUnwrap(value)
            let empty = elements.count == ignored.count
            XCTAssertEqual(result.text, empty ? "" : "甲\n乙")
            XCTAssertEqual(result.anchors, empty ? [] : [.init(offset: 0, locator: a), .init(offset: 2, locator: b)])
        }
    }

    func testPreCancelledExtractionDoesNotRead() async {
        let result = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return await EPUBSpeechContent.extract(from: ScriptedEPUBContent { _ in
                XCTFail("取消后不应开始读取")
                return nil
            })
        }.value
        XCTAssertNil(result)
    }

    func testCancellationAtEndDiscardsPrefix() async {
        let start = locator(1, 0)
        let result = await Task.detached {
            await EPUBSpeechContent.extract(from: ScriptedEPUBContent { index in
                if index == 0 { return SVGContentElement(locator: start, svg: "<svg/>", caption: "已读") }
                withUnsafeCurrentTask { $0?.cancel() }
                return nil
            })
        }.value
        XCTAssertNil(result)
    }

    func testIteratorErrorDoesNotPublishPrefixOrRetry() async {
        let start = locator(1, 0)
        let result = await EPUBSpeechContent.extract(from: ScriptedEPUBContent { index in
            if index == 0 { return SVGContentElement(locator: start, svg: "<svg/>", caption: "已读") }
            if index == 1 { throw CocoaError(.fileReadCorruptFile) }
            XCTFail("出错后不应继续拼接剩余章节")
            return nil
        })
        XCTAssertNil(result)
    }

    private func locator(_ chapter: Int, _ paragraph: Int) -> Locator {
        Locator(href: URL(string: "chapter\(chapter).xhtml")!, mediaType: .xhtml,
                locations: .init(fragments: ["p\(paragraph)"], totalProgression: Double(chapter * 3 + paragraph) / 10))
    }
}

struct ScriptedEPUBContent: Content {
    let element: (Int) async throws -> (any ContentElement)?

    func iterator() -> any ContentIterator { Iterator(content: self) }

    private final class Iterator: ContentIterator {
        let content: ScriptedEPUBContent
        var index = 0

        init(content: ScriptedEPUBContent) { self.content = content }

        func next() async throws -> (any ContentElement)? {
            defer { index += 1 }
            return try await content.element(index)
        }

        func previous() async throws -> (any ContentElement)? { nil }
    }
}
