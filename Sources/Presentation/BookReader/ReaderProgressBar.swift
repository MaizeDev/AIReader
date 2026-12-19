import SwiftUI

/// 阅读页底部的细进度条（Apple Books 同款）。
///
/// 居中一条 8pt 高的胶囊轨道：已读部分深色实心，其余浅灰；下方居中一行页码文字。
/// 直接拖动即可跳页，拖动时浮出进度气泡。整条不铺自己的背景，直接浮在阅读纸页上。
struct ReaderProgressBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    let theme: ReaderTheme
    let page: Int
    let count: Int
    let title: (Int) -> String
    let isPosition: Bool
    let seek: (Int) -> Void

    @GestureState private var preview: Int?

    /// x 坐标 → 目标页。拖动和 VoiceOver 都复用这一处换算。
    static func target(at x: CGFloat, width: CGFloat, count: Int) -> Int {
        guard width > 0, count > 1 else { return 0 }
        return Int((min(max(x / width, 0), 1) * CGFloat(count - 1)).rounded())
    }

    private var current: Int { preview ?? page }

    private var progress: CGFloat {
        CGFloat(current) / CGFloat(max(count - 1, 1))
    }

    static func label(for index: Int, count: Int, isPosition: Bool) -> String {
        isPosition ? "位置 \(index + 1) / \(count)" : "第 \(index + 1) 页，共 \(count) 页"
    }

    var body: some View {
        VStack(spacing: 2) {
            track
            Text(Self.label(for: current, count: count, isPosition: isPosition))
                .font(.subheadline)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .monospacedDigit()
                .foregroundStyle(theme.secondaryForeground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: ReaderChromeMetrics.trackWidth, minHeight: Spacing.minimumTouch)
        .contentShape(Rectangle())
        .overlay {
            if count > 1 {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($preview) { value, state, _ in
                                state = Self.target(at: value.location.x, width: proxy.size.width, count: count)
                            }
                            .onEnded { value in
                                seek(Self.target(at: value.location.x, width: proxy.size.width, count: count))
                            })
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: preview)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPosition ? "阅读位置" : "阅读页码")
        .accessibilityValue("\(current + 1) / \(count)")
        .accessibilityAdjustableAction { direction in
            seek(min(max(current + (direction == .increment ? 1 : -1), 0), max(count - 1, 0)))
        }
    }

    private var track: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.isDarkChrome(in: colorScheme) ? Color.white.opacity(0.22) : Color.black.opacity(0.085))
                Capsule()
                    .fill(theme.isDarkChrome(in: colorScheme) ? Color(white: 0.90) : Color(white: 0.22))
                    .frame(width: min(width, max(progress * width, 8)))
                if preview != nil {
                    Capsule()
                        .fill(theme.foreground)
                        .frame(width: ReaderChromeMetrics.scrubThumb, height: 26)
                        .offset(x: min(max(progress * width - ReaderChromeMetrics.scrubThumb / 2, -4), width - 14))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                }
            }
            .frame(height: ReaderChromeMetrics.trackHeight)
            .frame(maxHeight: .infinity)
            .opacity(count > 1 ? 1 : 0.4)
            .allowsHitTesting(count > 1)
            .overlay(alignment: .top) {
                if let preview {
                    bubble(for: preview)
                        .offset(y: -54)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 24)
    }

    private func bubble(for target: Int) -> some View {
        VStack(spacing: 2) {
            Text(title(target))
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
            Text(isPosition ? "位置 \(target + 1)" : "第 \(target + 1) 页")
                .font(.caption2)
                .foregroundStyle(theme.secondaryForeground)
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, Spacing.xs)
        .background(theme.controlBackground, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(theme.controlSeparator, lineWidth: 0.5)
        }
        .frame(maxWidth: 220)
        .fixedSize(horizontal: false, vertical: true)
    }
}
