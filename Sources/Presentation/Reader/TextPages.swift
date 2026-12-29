import CoreText
import SwiftUI

/// 用同一份 Core Text 布局测量、绘制；只排当前页附近的文字，不创建全书布局。
struct TextPage {
    let frame: CTFrame
    let range: NSRange

    init?(text: NSString, start: Int, size: CGSize, fontSize: CGFloat) {
        guard start >= 0, start < text.length, size.width > 0, size.height > 0 else { return nil }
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
        var length = min(4096, text.length - start)
        while true {
            let window = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: length))
            let source = NSAttributedString(string: text.substring(with: window), attributes: attributes)
            let setter = CTFramesetterCreateWithAttributedString(source)
            let layout = CTFramesetterCreateFrame(setter, CFRange(), path, nil)
            let count = CTFrameGetVisibleStringRange(layout).length
            guard count > 0 else { return nil }
            if count < window.length || NSMaxRange(window) == text.length {
                frame = layout
                range = NSRange(location: start, length: count)
                return
            }
            length = min(length * 2, text.length - start)
        }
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

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .transition(.push(from: isForward ? .trailing : .leading))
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
                show(start: starts.last ?? 0, size: size)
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
            guard starts.count > 1 else { return }
            starts.removeLast()
        }
        isForward = forward
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            show(start: starts.last ?? 0, size: size)
        }
        onPageTurn?(page.range.location)
    }

    private func show(start: Int, size: CGSize) {
        guard let next = TextPage(text: text, start: start, size: size, fontSize: fontSize) else { return }
        page = next
        onPosition(.page(starts.count, total: NSMaxRange(next.range) == text.length ? starts.count : nil))
    }

    /// 朗读到某段时，把当前页翻到包含该文本偏移的页。
    private func follow(_ location: Int, size: CGSize) {
        guard let current = page else { return }
        if NSLocationInRange(location, current.range) { return }
        if location >= NSMaxRange(current.range) {
            isForward = true
            var start = NSMaxRange(current.range)
            while start < text.length,
                  let next = TextPage(text: text, start: start, size: size, fontSize: fontSize) {
                starts.append(start)
                page = next
                if NSLocationInRange(location, next.range) { break }
                start = NSMaxRange(next.range)
            }
        } else {
            while starts.count > 1, let last = starts.last, location < last {
                starts.removeLast()
                isForward = false
            }
            if let last = starts.last,
               let target = TextPage(text: text, start: last, size: size, fontSize: fontSize) {
                page = target
            }
        }
        if let newPage = page {
            onPosition(.page(starts.count, total: NSMaxRange(newPage.range) == text.length ? starts.count : nil))
        }
    }
}
