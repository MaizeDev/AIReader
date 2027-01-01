import CoreText
import SwiftUI

/// 用同一份 Core Text 布局测量、绘制；只排当前页附近的文字，不创建全书布局。
struct TextPage {
    let frame: CTFrame
    let range: NSRange

    init?(text: NSString, start: Int, size: CGSize, fontSize: CGFloat) {
        guard start >= 0, start < text.length, size.width > 0, size.height > 0 else { return nil }
        // 恢复位置或反向估算可能落在代理对、组合字素内部，布局和公开范围必须共用同一起点。
        var pageStart = text.rangeOfComposedCharacterSequence(at: start).location
        // Foundation 在 iOS 上可能分开返回 CR 与 LF，恢复时仍将 CRLF 作为完整换行。
        if pageStart > 0, text.character(at: pageStart) == 0x0A, text.character(at: pageStart - 1) == 0x0D {
            pageStart -= 1
        }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = fontSize * 0.52
        style.paragraphSpacing = fontSize * 0.7
        style.alignment = .justified
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .light),
            .paragraphStyle: style,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        let path = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        var length = min(4096, text.length - pageStart)
        // 倍增窗口的最大轮次：超长文本下防止反复对越来越大的窗口做全文布局而陷入死循环。
        // 正常分页在达到上限前已收敛；达到上限后返回当前可见范围作为一页，翻页仍可继续推进。
        let maxRounds = 8
        var rounds = 0
        while true {
            let window = text.rangeOfComposedCharacterSequences(for: NSRange(location: pageStart, length: length))
            let source = NSAttributedString(string: text.substring(with: window), attributes: attributes)
            let setter = CTFramesetterCreateWithAttributedString(source)
            let layout = CTFramesetterCreateFrame(setter, CFRange(), path, nil)
            let count = CTFrameGetVisibleStringRange(layout).length
            guard count > 0 else { return nil }
            if count < window.length || NSMaxRange(window) == text.length {
                frame = layout
                range = NSRange(location: window.location, length: count)
                return
            }
            rounds += 1
            guard rounds < maxRounds else {
                // 达到最大倍增轮次仍未收敛：用当前可见范围作为一页返回，保证翻页能继续推进，不死循环。
                frame = layout
                range = NSRange(location: window.location, length: count)
                return
            }
            length = min(length * 2, text.length - pageStart)
        }
    }

    /// 重排保留实际阅读起点；旧布局的历史偏移不能用于新布局的回退。
    static func relayout(
        text: NSString, current: TextPage?, initialOffset: Int?, starts: inout [Int],
        size: CGSize, fontSize: CGFloat
    ) -> TextPage? {
        let start: Int
        if let current {
            start = current.range.location
        } else if let initialOffset, initialOffset > 0, initialOffset < text.length {
            start = initialOffset
        } else {
            start = starts.last ?? 0
        }
        guard let next = TextPage(text: text, start: start, size: size, fontSize: fontSize) else { return nil }
        starts = [next.range.location]
        return next
    }

    /// 从记忆位置打开后页栈只有当前页，向前翻页时推算上一页的起始偏移：
    /// 以当前页长度回退估算，再做少量前向修正，找到一页使其覆盖到当前页起点之前。
    static func previousStart(
        text: NSString,
        currentStart: Int,
        currentLength: Int,
        size: CGSize,
        fontSize: CGFloat
    ) -> Int? {
        guard currentStart > 0 else { return nil }
        var candidate = max(0, currentStart - max(currentLength, 1))
        var best: Int?
        var attempts = 0
        while candidate < currentStart, attempts < 128 {
            attempts += 1
            guard let page = TextPage(text: text, start: candidate, size: size, fontSize: fontSize) else { break }
            let end = NSMaxRange(page.range)
            best = page.range.location
            if end >= currentStart { break }
            candidate = end
        }
        return best
    }
    /// 根据朗读偏移选择正文页；页栈与返回页共用实际布局起点。
    static func following(
        _ location: Int, text: NSString, current: TextPage, starts: inout [Int],
        size: CGSize, fontSize: CGFloat
    ) -> TextPage? {
        guard location >= 0, location < text.length, !starts.isEmpty else { return nil }
        if NSLocationInRange(location, current.range) { return current }
        var page = current
        if location >= NSMaxRange(current.range) {
            guard let next = TextPage(text: text, start: NSMaxRange(current.range),
                                     size: size, fontSize: fontSize) else { return nil }
            if NSLocationInRange(location, next.range) {
                starts.append(next.range.location)
                return next
            }
            // 远距离跳段直接从目标排版，不在主线程逐页重建中间历史。
            guard let target = TextPage(text: text, start: location, size: size, fontSize: fontSize) else { return nil }
            starts = [target.range.location]
            return target
        } else {
            while starts.count > 1, let last = starts.last, location < last {
                starts.removeLast()
            }
            // 从中间恢复的栈底未覆盖更早正文：直接从目标排版，并丢弃旧分支。
            if let first = starts.first, location < first {
                guard let target = TextPage(text: text, start: location, size: size, fontSize: fontSize) else { return nil }
                starts = [target.range.location]
                return target
            }
            if let last = starts.last,
               let target = TextPage(text: text, start: last, size: size, fontSize: fontSize) {
                page = target
            }
        }
        return page
    }

}

struct TextPages: View {
    let text: NSString
    let fontSize: CGFloat
    let onTap: () -> Void
    let onPosition: (ReaderPosition) -> Void
    /// 用户手动翻页时通知，供朗读跳段到新页对应的分段。
    var onPageTurn: ((Int) -> Void)?
    /// 朗读位置跟随：朗读到该 UTF-16 偏移时自动翻到对应页。nil 表示未在朗读。
    var speechLocation: Int?
    var followSpeech: Bool = true
    /// 上次阅读停留的页起始 UTF-16 偏移，用于重新打开时恢复位置。
    var initialOffset: Int?
    /// 当前页起始偏移变化时回调，供上层保存阅读位置。
    var onOffsetChange: ((Int) -> Void)?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // 页起始偏移栈：starts.count 同时被当作页码显示，后退翻页依赖 removeLast() 弹栈。
    // 相邻页跟随保留历史；远距离跳段与恢复位置一样重建栈底，后退时再估算上一页。
    @State private var starts = [0]
    @State private var page: TextPage?
    @State private var isForward = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                if let page {
                    Canvas { context, size in
                        context.withCGContext { cg in
                            cg.translateBy(x: 0, y: size.height)
                            cg.scaleBy(x: 1, y: -1)
                            cg.setFillColor((scheme == .dark ? UIColor.white : .black).cgColor)
                            cg.textMatrix = .identity
                            CTFrameDraw(page.frame, cg)
                        }
                    }
                    .id(page.range.location)
                    .transition(reduceMotion ? .identity : .push(from: isForward ? .trailing : .leading))
                    .accessibilityElement()
                    .accessibilityLabel(text.substring(with: page.range))
                    .accessibilityHint("左右边缘点按翻页，中间点按显示工具")
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                let width = size.width
                if value.location.x < width * 0.22 {
                    turn(forward: false, size: size)
                } else if value.location.x > width * 0.78 {
                    turn(forward: true, size: size)
                } else {
                    onTap()
                }
            })
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                let delta = value.translation
                guard abs(delta.width) > max(30, abs(delta.height)) else { return }
                turn(forward: delta.width < 0, size: size)
            })
            .accessibilityScrollAction { edge in
                if edge == .trailing || edge == .leading { turn(forward: edge == .trailing, size: size) }
            }
            .onChange(of: [size.width, size.height, fontSize], initial: true) {
                guard let next = TextPage.relayout(
                    text: text, current: page, initialOffset: initialOffset, starts: &starts,
                    size: size, fontSize: fontSize
                ) else { return }
                page = next
                onPosition(.page(starts.count, total: NSMaxRange(next.range) == text.length ? starts.count : nil))
                onOffsetChange?(next.range.location)
            }
            .onChange(of: speechLocation) { oldValue, newValue in
                guard followSpeech, let location = newValue else { return }
                follow(location, size: size)
            }
        }
    }

    private func turn(forward: Bool, size: CGSize) {
        guard let page else { return }
        if forward {
            let next = NSMaxRange(page.range)
            guard next < text.length else { return }
            starts.append(next)
        } else {
            if starts.count > 1 {
                starts.removeLast()
            } else if let previous = TextPage.previousStart(
                text: text, currentStart: page.range.location, currentLength: page.range.length,
                size: size, fontSize: fontSize
            ) {
                // 从记忆位置打开时页栈只有当前页：推算上一页起点并替换栈底。
                starts = [previous]
            } else {
                return
            }
        }
        isForward = forward
        let newOffset = withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            show(start: starts.last ?? 0, size: size)
        }
        if let newOffset { onPageTurn?(newOffset) }
    }

    @discardableResult
    private func show(start: Int, size: CGSize) -> Int? {
        guard let next = TextPage(text: text, start: start, size: size, fontSize: fontSize) else { return nil }
        starts[starts.count - 1] = next.range.location
        page = next
        onPosition(.page(starts.count, total: NSMaxRange(next.range) == text.length ? starts.count : nil))
        onOffsetChange?(next.range.location)
        return next.range.location
    }

    /// 朗读到某段时，把当前页翻到包含该文本偏移的页。
    private func follow(_ location: Int, size: CGSize) {
        guard let current = page else { return }
        if NSLocationInRange(location, current.range) { return }
        guard let target = TextPage.following(
            location, text: text, current: current, starts: &starts, size: size, fontSize: fontSize
        ) else { return }
        isForward = location >= NSMaxRange(current.range)
        page = target
        if let newPage = page {
            onPosition(.page(starts.count, total: NSMaxRange(newPage.range) == text.length ? starts.count : nil))
            onOffsetChange?(newPage.range.location)
        }
    }
}
