import ReadiumShared
import UIKit
import WebKit
import XCTest

@testable import AIReader

/// 自造 HTML、真实 WebKit 排版，执行产品生成的同一脚本；无网络、书籍或测试文件清理。
@MainActor
final class EPUBVisibleSpeechAnchorTests: XCTestCase {
    func testLongParagraphAcrossViewportDoesNotJumpToShortTail() async throws {
        let text = (0..<200).map { "word\($0)" }.joined(separator: " ")
        let fixture = try WebFixture()
        defer { fixture.close() }
        try await load("<p id='long'>\(text)</p><p id='tail'>short tail</p><div style='height:300px'></div>", in: fixture)
        let anchors = [epubVisibleTestAnchor(0, selector: "#long", text: text, progression: 0),
                       epubVisibleTestAnchor(1500, selector: "#tail", text: "short tail", progression: 0.5)]
        let middleGeometry = try await scrollLongParagraphFixture(atTail: false, in: fixture)
        XCTAssertGreaterThan(middleGeometry.after.scrollY, 200)
        guard middleGeometry.after.hasVisibleLongText, !middleGeometry.after.hasVisibleTailText else {
            XCTFail("Middle-scroll fixture did not expose only the long paragraph; see geometry attachment")
            return
        }
        let middle = try await visible(anchors, in: fixture)
        XCTAssertEqual(middle.map(\.offset), [0])
        let tailGeometry = try await scrollLongParagraphFixture(atTail: true, in: fixture)
        guard tailGeometry.after.hasVisibleTailText, !tailGeometry.after.hasVisibleLongText else {
            XCTFail("Tail-scroll fixture did not expose only the tail; see geometry attachment")
            return
        }
        let tail = try await visible(anchors, in: fixture)
        XCTAssertEqual(tail.map(\.offset), [1500])
    }

    func testSameHrefFilterWinsOverNextChapterWithIdenticalSelectorAndText() async throws {
        let fixture = try WebFixture()
        defer { fixture.close() }
        try await load("<p>body</p>", in: fixture)
        let current = epubVisibleTestAnchor(10, progression: 0.490)
        let next = epubVisibleTestAnchor(20, href: "next.xhtml", progression: 0.500)
        let target = epubVisibleTestAnchor(0, progression: 0.499).locator
        let resolver = EPUBVisibleSpeechAnchors(at: target, anchors: [current, next])
        let result = try await fixture.web.evaluateJavaScript(try XCTUnwrap(resolver.script))
        XCTAssertEqual(resolver.visibleAnchors(from: try XCTUnwrap(result)), [current])
    }

    func testNestedParentBeforeAndAfterRangesDoNotIncludeChild() async throws {
        let fixture = try WebFixture()
        defer { fixture.close() }
        try await load("""
        <div id='outer'><span id='before' style='display:block;height:280px'>before</span><p id='child' style='height:280px'>child</p><span id='after' style='display:block;height:280px'>after</span></div>
        """, in: fixture)
        let anchors = [epubVisibleTestAnchor(0, selector: "#outer", text: "before"),
                       epubVisibleTestAnchor(10, selector: "#child", text: "child"),
                       epubVisibleTestAnchor(20, selector: "#outer", text: "after")]
        let childGeometry = try await scrollNestedFixture(to: "child", in: fixture)
        guard childGeometry.after.visibleTextIDs == ["child"] else {
            XCTFail("Child-scroll fixture did not expose only child text; see geometry attachment")
            return
        }
        let child = try await visible(anchors, in: fixture)
        XCTAssertEqual(child.map(\.offset), [10])
        let afterGeometry = try await scrollNestedFixture(to: "after", in: fixture)
        guard afterGeometry.after.visibleTextIDs == ["after"] else {
            XCTFail("After-scroll fixture did not expose only after text; see geometry attachment")
            return
        }
        let after = try await visible(anchors, in: fixture)
        XCTAssertEqual(after.map(\.offset), [20])
    }

    func testMultiColumnUsesRangeFragmentsNotBoundingBox() async throws {
        let fixture = try WebFixture()
        defer { fixture.close() }
        let text = (0..<240).map { "column\($0)" }.joined(separator: " ")
        try await load("<article style='width:320px;height:240px;column-width:320px;column-gap:0'><p id='long'>\(text)</p><p id='tail'>tail</p></article>", in: fixture)
        let anchors = [epubVisibleTestAnchor(0, selector: "#long", text: text), epubVisibleTestAnchor(2000, selector: "#tail", text: "tail")]
        _ = try await fixture.web.evaluateJavaScript("window.scrollTo(320,0)")
        let x = try await fixture.web.evaluateJavaScript("window.scrollX") as? Double
        XCTAssertGreaterThan(try XCTUnwrap(x), 300)
        let result = try await visible(anchors, in: fixture)
        XCTAssertEqual(result.map(\.offset), [0])
    }

    func testRTLAndVerticalWritingKeepBodyOrder() async throws {
        for style in ["direction:rtl", "writing-mode:vertical-rl"] {
            let fixture = try WebFixture()
            defer { fixture.close() }
            try await load("<p id='first'>第一段正文</p><p id='second'>第二段正文</p>", css: "body { \(style); }", in: fixture)
            let anchors = [epubVisibleTestAnchor(0, selector: "#first", text: "第一段正文"),
                           epubVisibleTestAnchor(10, selector: "#second", text: "第二段正文")]
            let result = try await visible(anchors, in: fixture)
            XCTAssertEqual(result.map(\.offset), [0, 10])
        }
    }

    func testInvalidSelectorAmbiguousTextAndHiddenTextAreSafelyIgnored() async throws {
        let fixture = try WebFixture()
        defer { fixture.close() }
        try await load("<div id='duplicate'>repeat <b>repeat</b></div><p id='hidden' style='display:none'>hidden</p><p id='good'>good</p>", in: fixture)
        let anchors = [epubVisibleTestAnchor(0, selector: "[", text: "bad"),
                       epubVisibleTestAnchor(10, selector: "#duplicate", text: "repeat"),
                       epubVisibleTestAnchor(20, selector: "#hidden", text: "hidden"),
                       epubVisibleTestAnchor(30, selector: "#good", text: "good")]
        let result = try await visible(anchors, in: fixture)
        XCTAssertEqual(result.map(\.offset), [30])
    }

    func testImageOrBlankViewportDoesNotFallbackToLaterText() async throws {
        let fixture = try WebFixture()
        defer { fixture.close() }
        try await load("<svg width='320' height='300'><rect width='320' height='300'/></svg><p id='later'>later</p>", in: fixture)
        let result = try await visible([epubVisibleTestAnchor(0, selector: "#later", text: "later")], in: fixture)
        XCTAssertTrue(result.isEmpty)
    }

    func testExactUTF16TextAcrossNodesAndSafeJSONEncoding() async throws {
        let fixture = try WebFixture()
        defer { fixture.close() }
        try await load("<p id='safe'>😀 quote &quot; slash \\ tick &#96; &#36;{window.__injected = 1}<b>尾文</b></p>", in: fixture)
        let text = "😀 quote \" slash \\ tick \u{60} \u{24}{window.__injected = 1}尾文"
        let anchors = [epubVisibleTestAnchor(0, selector: "[id=\"safe\"]", text: text),
                       epubVisibleTestAnchor(10, selector: "[data-x=\"\\\\\u{60} \u{24}{window.__injected = 2}\"]", text: "no match")]
        let resolver = EPUBVisibleSpeechAnchors(at: anchors[0].locator, anchors: anchors)
        XCTAssertFalse(try XCTUnwrap(resolver.script).contains("\u{24}{"))
        let result = try await visible(anchors, in: fixture)
        XCTAssertEqual(result.map(\.offset), [0])
        let injected = try await fixture.web.evaluateJavaScript("typeof window.__injected") as? String
        XCTAssertEqual(injected, "undefined")
    }

    /// 显式滚到实际排版所得坐标，再等两帧；不靠 scrollIntoView 的默认对齐或固定 sleep。
    /// 保留滚动前后真实文本碎片，夹具不满足前提时直接失败，不放宽产品期望。
    private func scrollLongParagraphFixture(atTail: Bool, in fixture: WebFixture) async throws -> ScrollGeometry {
        let result = try await fixture.web.callAsyncJavaScript(
            """
            function snapshot() {
                const rects = id => {
                    const range = document.createRange();
                    range.selectNodeContents(document.getElementById(id));
                    return Array.from(range.getClientRects(), r => ({
                        left: r.left, right: r.right, top: r.top, bottom: r.bottom,
                        width: r.width, height: r.height
                    }));
                };
                return {
                    scrollY: window.scrollY, width: window.innerWidth, height: window.innerHeight,
                    scrollHeight: document.scrollingElement.scrollHeight,
                    longRects: rects('long'), tailRects: rects('tail')
                };
            }
            const before = snapshot();
            const tailTop = document.getElementById('tail').getBoundingClientRect().top + window.scrollY;
            // 向上取整避免尾段起点的亚像素舍入让上一段仍露出一条真实碎片。
            const requestedY = atTail ? Math.ceil(tailTop) : 300;
            window.scrollTo({left: 0, top: requestedY, behavior: 'instant'});
            await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            return JSON.stringify({before, requestedY, after: snapshot()});
            """,
            arguments: ["atTail": atTail], in: nil, contentWorld: .page
        )
        let json = try XCTUnwrap(result as? String)
        let attachment = XCTAttachment(string: json)
        attachment.name = atTail ? "tail-scroll-real-geometry" : "middle-scroll-real-geometry"
        attachment.lifetime = .keepAlways
        add(attachment)
        return try JSONDecoder().decode(ScrollGeometry.self, from: Data(json.utf8))
    }

    private func scrollNestedFixture(to targetID: String, in fixture: WebFixture) async throws -> NestedScrollGeometry {
        let result = try await fixture.web.callAsyncJavaScript(
            """
            function snapshot() {
                const textRects = {};
                for (const id of ['before', 'child', 'after']) {
                    const range = document.createRange();
                    range.selectNodeContents(document.getElementById(id));
                    textRects[id] = Array.from(range.getClientRects(), r => ({
                        left: r.left, right: r.right, top: r.top, bottom: r.bottom,
                        width: r.width, height: r.height
                    }));
                }
                return {scrollY: window.scrollY, width: window.innerWidth, height: window.innerHeight,
                        scrollHeight: document.scrollingElement.scrollHeight, textRects};
            }
            const before = snapshot();
            const requestedY = Math.ceil(document.getElementById(targetID).getBoundingClientRect().top + window.scrollY);
            window.scrollTo({left: 0, top: requestedY, behavior: 'instant'});
            await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
            return JSON.stringify({before, requestedY, after: snapshot()});
            """,
            arguments: ["targetID": targetID], in: nil, contentWorld: .page
        )
        let json = try XCTUnwrap(result as? String)
        let attachment = XCTAttachment(string: json)
        attachment.name = "nested-\(targetID)-scroll-real-geometry"
        attachment.lifetime = .keepAlways
        add(attachment)
        let geometry = try JSONDecoder().decode(NestedScrollGeometry.self, from: Data(json.utf8))
        XCTAssertEqual(geometry.after.scrollY, geometry.requestedY, accuracy: 0.5)
        return geometry
    }

    private func visible(_ anchors: [EPUBSpeechAnchor], in fixture: WebFixture) async throws -> [EPUBSpeechAnchor] {
        let resolver = EPUBVisibleSpeechAnchors(at: anchors[0].locator, anchors: anchors)
        let result = try await fixture.web.evaluateJavaScript(try XCTUnwrap(resolver.script))
        return try XCTUnwrap(resolver.visibleAnchors(from: try XCTUnwrap(result)))
    }

    private func load(_ body: String, css: String = "", in fixture: WebFixture) async throws {
        let done = expectation(description: "local HTML loaded")
        fixture.didLoad = { done.fulfill() }
        fixture.web.loadHTMLString("""
        <!doctype html><html><head><meta name='viewport' content='width=device-width, initial-scale=1'>
        <style>html,body{margin:0;padding:0}body{font:20px/24px monospace}p{margin:0}\(css)</style>
        </head><body>\(body)</body></html>
        """, baseURL: nil)
        await fulfillment(of: [done], timeout: 10)
        // 排版刷新发生在真实 WebKit 进程，不伪造 rect 或 progression。
        _ = try await fixture.web.evaluateJavaScript("document.body.offsetHeight")
    }
}

private struct NestedScrollGeometry: Decodable {
    let before: NestedViewportGeometry
    let requestedY: Double
    let after: NestedViewportGeometry
}

private struct NestedViewportGeometry: Decodable {
    let scrollY: Double
    let width: Double
    let height: Double
    let scrollHeight: Double
    let textRects: [String: [TextRect]]

    var visibleTextIDs: [String] {
        ["before", "child", "after"].filter { id in
            textRects[id]?.contains { $0.intersects(width: width, height: height) } == true
        }
    }
}

private struct ScrollGeometry: Decodable {
    let before: ViewportGeometry
    let requestedY: Double
    let after: ViewportGeometry
}

private struct ViewportGeometry: Decodable {
    let scrollY: Double
    let width: Double
    let height: Double
    let scrollHeight: Double
    let longRects: [TextRect]
    let tailRects: [TextRect]

    var hasVisibleLongText: Bool { longRects.contains { $0.intersects(width: width, height: height) } }
    var hasVisibleTailText: Bool { tailRects.contains { $0.intersects(width: width, height: height) } }
}

private struct TextRect: Decodable {
    let left: Double
    let right: Double
    let top: Double
    let bottom: Double
    let width: Double
    let height: Double

    func intersects(width viewportWidth: Double, height viewportHeight: Double) -> Bool {
        width > 0 && height > 0 && right > 0 && bottom > 0 && left < viewportWidth && top < viewportHeight
    }
}

@MainActor
private final class WebFixture: NSObject, WKNavigationDelegate {
    let web: WKWebView
    let window: UIWindow
    var didLoad: (() -> Void)?

    init(testing: Void = ()) throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 240), configuration: configuration)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        super.init()
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(web)
        web.navigationDelegate = self
        window.isHidden = false
        host.view.layoutIfNeeded()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { didLoad?() }

    func close() {
        web.stopLoading()
        web.navigationDelegate = nil
        window.isHidden = true
        window.rootViewController = nil
    }
}
