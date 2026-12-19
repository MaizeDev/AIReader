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
    @Binding var topEdge: CGFloat
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let band = min(height, proxy.size.height)
            let travel = max(0, proxy.size.height - band)
            let top = min(max(travel * topEdge + drag, 0), travel)
            let window = CGRect(x: margin, y: top, width: max(1, proxy.size.width - margin * 2), height: band)
            let radius = min(margin, band / 3)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: proxy.size))
                path.addRoundedRect(in: window, cornerSize: CGSize(width: radius, height: radius))
            }
            .fill(Color.black.opacity(dimming.opacity), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            if dimming == .off {
                Rectangle()
                    .fill(theme.foreground.opacity(0.55))
                    .frame(width: window.width, height: 1)
                    .position(x: window.midX, y: window.maxY - 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            // 只让页边把手接收拖动，正文仍可选字、翻页和唤回工具栏。
            Capsule()
                .fill(theme.foreground)
                .frame(width: 5, height: 23)
                .frame(width: 44, height: 44, alignment: .trailing)
                .padding(.trailing, 6)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .updating($drag) { value, state, _ in state = value.translation.height }
                    .onEnded { value in
                        guard travel > 0 else { return }
                        topEdge = min(1, max(0, topEdge + value.translation.height / travel))
                    })
                .accessibilityElement()
                .accessibilityLabel("辅助线位置")
                .accessibilityValue(Text(Double(topEdge), format: .percent.precision(.fractionLength(0))))
                .accessibilityAdjustableAction { direction in
                    guard travel > 0 else { return }
                    topEdge = min(1, max(0, topEdge + (direction == .increment ? band : -band) / travel))
                }
                .position(x: proxy.size.width - 25, y: window.midY)
        }
    }
}
