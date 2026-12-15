import SwiftUI

struct ReaderProgressBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var preview: Int?
    let page: Int
    let count: Int
    let title: (Int) -> String
    let isPosition: Bool
    @Binding var isScrubbing: Bool
    let seek: (Int) -> Void

    static func target(at x: CGFloat, width: CGFloat, count: Int) -> Int {
        guard width > 0, count > 1 else { return 0 }
        return Int((min(max(x / width, 0), 1) * CGFloat(count - 1)).rounded())
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let expanded = preview != nil
            let track = expanded ? width : min(176, width * 0.55)
            let target = preview ?? page
            let progress = CGFloat(target) / CGFloat(max(count - 1, 1))
            VStack(spacing: Spacing.xxs) {
                ZStack(alignment: .leading) {
                    Capsule().fill(.secondary.opacity(0.21))
                    Rectangle().fill(.primary.opacity(0.75))
                        .frame(width: max(expanded ? 8 : 4, progress * track))
                }
                .frame(width: track, height: expanded ? 17 : 6)
                .clipShape(Capsule())
                .overlay(alignment: .bottom) {
                    if expanded {
                        let bubble = min(224, width)
                        VStack(spacing: 2) {
                            Text(title(target)).font(.subheadline.bold()).lineLimit(2)
                            Text(isPosition ? "位置 \(target + 1)" : "第 \(target + 1) 页").font(.footnote)
                        }
                        .multilineTextAlignment(.center)
                        .padding(Spacing.sm)
                        .frame(width: bubble)
                        .fixedSize(horizontal: false, vertical: true)
                        .glassEffect(.regular, in: .rect(cornerRadius: 20))
                        .offset(x: min(max(progress * width - width / 2, (bubble - width) / 2), (width - bubble) / 2), y: -30)
                        .allowsHitTesting(false)
                    }
                }
                Text("\(page + 1) / \(count)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration: 0.24, maximumDistance: 22)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating($preview) { value, state, _ in
                    guard case .second(true, let drag) = value else { return }
                    if let drag, abs(drag.translation.width) > 1 {
                        state = Self.target(at: drag.location.x, width: width, count: count)
                    } else { state = page }
                }
                .onEnded { value in
                    guard case .second(true, let drag?) = value, abs(drag.translation.width) > 1 else { return }
                    seek(Self.target(at: drag.location.x, width: width, count: count))
                }, including: count > 1 ? .all : .none)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: expanded)
            .onChange(of: expanded) { _, value in isScrubbing = value }
            .sensoryFeedback(.selection, trigger: expanded)
        }
        .onDisappear { isScrubbing = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isPosition ? "阅读位置" : "阅读页码")
        .accessibilityValue("\(page + 1) / \(count)")
        .accessibilityAdjustableAction { direction in seek(page + (direction == .increment ? 1 : -1)) }
    }
}
