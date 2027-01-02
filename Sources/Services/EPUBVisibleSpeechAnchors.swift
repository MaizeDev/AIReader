import CoreFoundation
import Foundation
import ReadiumShared

/// 提取元素序号的进度不等于阅读器的滚动进度。只在当前资源中按正文 Range 的实际几何定位。
struct EPUBVisibleSpeechAnchors {
    let candidates: [EPUBSpeechAnchor]

    init(at locator: Locator, anchors: [EPUBSpeechAnchor]) {
        candidates = anchors.filter {
            $0.locator.href.anyURL.isEquivalentTo(locator.href)
                && !($0.locator.locations.cssSelector ?? "").isEmpty
                && !($0.locator.text.highlight ?? "").isEmpty
        }
    }

    /// 动态数据全部作为 JSON 字面量；另转义 $，避免固定布局包装器将插值当成代码。
    var script: String? {
        struct Candidate: Encodable {
            let selector: String
            let text: String
        }
        let values = candidates.map { Candidate(selector: $0.locator.locations.cssSelector!, text: $0.locator.text.highlight!) }
        guard !values.isEmpty, let data = try? JSONEncoder().encode(values),
              let json = String(data: data, encoding: .utf8) else { return nil }
        let literal = json.replacingOccurrences(of: "$", with: "\\u0024")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return """
        (() => {
            const candidates = \(literal);
            const visible = [];
            for (let i = 0; i < candidates.length; i++) {
                try {
                    const candidate = candidates[i];
                    const elements = document.querySelectorAll(candidate.selector);
                    if (elements.length !== 1) continue;
                    const element = elements[0];
                    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
                    const nodes = [];
                    let node, text = '';
                    while ((node = walker.nextNode())) {
                        nodes.push({node, start: text.length, end: text.length + node.length});
                        text += node.data;
                    }
                    const start = text.indexOf(candidate.text);
                    // 精确且唯一；父容器前后文不能用包含子段的整个元素矩形代替。
                    if (start < 0 || text.indexOf(candidate.text, start + 1) !== -1) continue;
                    const end = start + candidate.text.length;
                    const first = nodes.find(n => n.end > start);
                    const last = nodes.find(n => n.end >= end);
                    if (!first || !last) continue;
                    const style = getComputedStyle(first.node.parentElement);
                    if (style.visibility !== 'visible') continue;
                    const range = document.createRange();
                    range.setStart(first.node, start - first.start);
                    range.setEnd(last.node, end - last.start);
                    if (Array.from(range.getClientRects()).some(r =>
                        r.width > 0 && r.height > 0 && r.right > 0 && r.bottom > 0 &&
                        r.left < window.innerWidth && r.top < window.innerHeight)) {
                        visible.push(i);
                    }
                } catch (_) { /* 无效 selector 等只忽略本项。 */ }
            }
            return visible;
        })()
        """
    }

    /// WebKit 的 NSNumber 也能代表 Bool，必须明确拒绝，并拒绝部分损坏的结果。
    func visibleAnchors(from result: Any) -> [EPUBSpeechAnchor]? {
        guard let values = result as? [Any] else { return nil }
        var indices: [Int] = []
        for value in values {
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            let double = number.doubleValue
            guard double.isFinite, double.rounded() == double, double >= 0, double < Double(candidates.count) else { return nil }
            let index = Int(double)
            guard indices.last.map({ $0 < index }) ?? true else { return nil }
            indices.append(index)
        }
        return indices.map { candidates[$0] }
    }

    /// 当前朗读段仍在页内时不回退到页首，亦防止迟到的程序跳页通知造成回环。
    static func pageTurnTarget(in visible: [EPUBSpeechAnchor], current: EPUBSpeechAnchor?) -> EPUBSpeechAnchor? {
        guard !visible.contains(where: { $0 == current }) else { return nil }
        return visible.first
    }
}

/// 取消只是节省工作；代次核验才保证已经进入 WebKit 的旧请求不会发布结果。
@MainActor
final class EPUBAnchorResolutionGate {
    private var generation: UInt64 = 0
    private var task: Task<Void, Never>?

    func invalidate() {
        generation &+= 1
        task?.cancel()
        task = nil
    }

    @discardableResult
    func resolve(
        _ operation: @escaping @MainActor () async -> [EPUBSpeechAnchor]?,
        apply: @escaping @MainActor ([EPUBSpeechAnchor]) -> Void
    ) -> Task<Void, Never> {
        invalidate()
        let revision = generation
        let pending = Task {
            let result = await operation()
            guard revision == generation, !Task.isCancelled else { return }
            task = nil
            if let result { apply(result) }
        }
        task = pending
        return pending
    }
}
