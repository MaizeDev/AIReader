import SwiftUI

struct ReadingPlayerBar: View {
    @ObservedObject var controller: ReadingPlaybackController
    let sentences: [Sentence]
    let startingSentenceID: UUID?

    var body: some View {
        VStack(spacing: 8) {
            if let errorMessage = controller.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 32) {
                Button("上一句", systemImage: "backward.end.fill") {
                    controller.previous()
                }
                .accessibilityLabel("上一句")

                Button {
                    controller.togglePlayback(sentences: sentences, startingAt: startingSentenceID)
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .background(Color(red: 0.25, green: 0.39, blue: 0.30), in: Circle())
                        .foregroundStyle(.white)
                }
                .accessibilityLabel(controller.isPlaying ? "暂停朗读" : controller.isPaused ? "继续朗读" : "开始朗读")

                Button("下一句", systemImage: "forward.end.fill") {
                    controller.next()
                }
                .accessibilityLabel("下一句")
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .medium))
            .tint(Color(red: 0.23, green: 0.29, blue: 0.24))

            HStack(spacing: 12) {
                Image(systemName: "tortoise")
                    .accessibilityHidden(true)
                Slider(
                    value: Binding(
                        get: { Double(controller.rate) },
                        set: { controller.setRate(Float($0)) }
                    ),
                    in: 0.4...0.7
                )
                .accessibilityLabel("朗读速度")
                .accessibilityValue(controller.speedDescription)
                Text(controller.speedDescription)
                    .font(.caption)
                    .frame(width: 38, alignment: .trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.regularMaterial)
    }
}
