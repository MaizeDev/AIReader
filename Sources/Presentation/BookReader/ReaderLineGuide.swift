import SwiftUI

enum GuideDimming: String, CaseIterable {
    case high = "高", medium = "中", low = "低", off = "无"

    var opacity: Double {
        switch self {
        case .high: 0.74
        case .medium: 0.48
        case .low: 0.22
        case .off: 0
        }
    }
}

struct ReaderLineGuide: View {
    let theme: ReaderTheme
    let dimming: GuideDimming
    let height: CGFloat
    let margin: CGFloat
    @Binding var fraction: CGFloat
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let travel = max(1, proxy.size.height - height)
            let top = min(max(travel * fraction + drag, 0), travel)
            let window = CGRect(x: margin, y: top, width: max(1, proxy.size.width - margin * 2), height: height)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: proxy.size))
                path.addRoundedRect(in: window, cornerSize: CGSize(width: height / 2, height: height / 2))
            }
            .fill(theme.background.opacity(dimming.opacity), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            Capsule()
                .strokeBorder(theme.foreground.opacity(0.18), lineWidth: 1)
                .shadow(color: theme.foreground.opacity(0.32), radius: 3)
                .frame(width: window.width, height: height)
                .frame(minHeight: Spacing.minimumTouch)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .updating($drag) { value, state, _ in state = value.translation.height }
                    .onEnded { value in fraction = min(max(fraction + value.translation.height / travel, 0), 1) })
                .accessibilityLabel("阅读辅助线")
                .accessibilityValue("\(Int(top / travel * 100))%")
                .accessibilityAdjustableAction { direction in
                    fraction = min(max(fraction + (direction == .increment ? height : -height) / travel, 0), 1)
                }
                .position(x: window.midX, y: window.midY)
        }
    }
}
