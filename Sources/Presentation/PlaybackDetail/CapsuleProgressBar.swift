import SwiftUI

/// 播放页的进度胶囊：实心白条压在 25% 白底上，外观对齐 Apple Music。
struct CapsuleProgressBar: View {
    var value: Double
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule()
                    .fill(Palette.playbackInk)
                    .frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}
