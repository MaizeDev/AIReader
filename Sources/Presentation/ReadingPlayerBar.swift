import Foundation
import SwiftUI

/// 悬浮朗读条。
///
/// - 默认收起成一行：上一句 / 播放暂停 / 下一句 / 当前倍速。
/// - 点倍速芯片展开速度滑块。
/// - 玻璃只用在控制层（播放条），正文保持实色。
struct ReadingPlayerBar: View {
    @ObservedObject var controller: ReadingPlaybackController
    let theme: ReaderTheme
    let sentences: [Sentence]
    let startingSentenceID: UUID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isExpanded = PlayerBarDebugState.expandedByDefault

    var body: some View {
        VStack(spacing: Spacing.xs) {
            if let errorMessage = controller.errorMessage {
                Text(errorMessage)
                    .font(Typography.playerLabel)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.playerHorizontal + Spacing.xs)
            }

            transportRow

            if isExpanded {
                expandedPanel
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.xs)
        .padding(.bottom, Spacing.playerBottom)
        // 减少动态效果时不展开/收起动画。
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: isExpanded)
    }

    private var transportRow: some View {
        // 倍速芯片必须和播放键并排参与布局，不能用 overlay 叠上去，
        // 否则两者的点击区域会重叠，点「下一句」会误触倍速。
        GlassEffectContainer(spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                Spacer(minLength: 0)

                Button {
                    controller.previous()
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityLabel("上一句")

                Button {
                    controller.togglePlayback(sentences: sentences, startingAt: startingSentenceID)
                } label: {
                    Image(systemName: playSymbol)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(theme.accent)
                .accessibilityLabel(playAccessibilityLabel)

                Button {
                    controller.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityLabel("下一句")

                Spacer(minLength: Spacing.md)

                rateChip
            }
            .padding(.horizontal, Spacing.playerHorizontal)
        }
    }

    private var rateChip: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: Spacing.xxs) {
                Text(controller.rateLabel)
                    .font(Typography.playerValue)
                Image(systemName: "chevron.up")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .padding(.horizontal, Spacing.xxs)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .accessibilityLabel("朗读速度")
        .accessibilityValue(controller.speedDescription)
        .accessibilityHint(isExpanded ? "收起速度调节" : "展开速度调节")
    }

    /// 展开后的面板：速度与声音同属次要控件，收在同一个玻璃胶囊里。
    private var expandedPanel: some View {
        VStack(spacing: Spacing.xs) {
            speedRow

            if !voiceLanguages.isEmpty {
                Divider()
                    .opacity(0.4)

                voiceRow
            }
        }
        .font(Typography.playerLabel)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Spacing.playerContent + Spacing.xxs)
        .padding(.vertical, Spacing.xs)
        .modifier(PlayerSurface(reduceTransparency: reduceTransparency))
        .padding(.horizontal, Spacing.playerHorizontal)
    }

    private var speedRow: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "tortoise")
                .accessibilityHidden(true)
            Slider(
                value: Binding(
                    get: { Double(controller.rate) },
                    set: { controller.setRate(Float($0)) }
                ),
                in: Double(SpeechRate.minimum)...Double(SpeechRate.maximum)
            )
            .tint(theme.accent)
            .accessibilityLabel("朗读速度")
            .accessibilityValue(controller.speedDescription)
            Image(systemName: "hare")
                .accessibilityHidden(true)
            Text(controller.rateLabel)
                .font(Typography.playerValue)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private var voiceRow: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "waveform")
                .accessibilityHidden(true)

            voiceMenu

            Spacer(minLength: 0)
        }
    }

    private var voiceMenu: some View {
        Menu {
            ForEach(voiceLanguages, id: \.self) { language in
                Section(SpeechLanguage.displayName(for: language)) {
                    ForEach(controller.voices(for: language)) { voice in
                        Button {
                            controller.selectVoice(identifier: voice.id, for: language)
                        } label: {
                            if controller.isVoiceSelected(voice) {
                                Label(voice.name, systemImage: "checkmark")
                            } else {
                                Text(voice.name)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: Spacing.xxs) {
                Text(voiceSummary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
        }
        .accessibilityLabel("朗读声音")
        .accessibilityValue(voiceSummary)
        .accessibilityHint("选择这本书使用的中文或英文声音")
    }

    /// 只列出本书实际出现的语言，并且该语言在系统里确实有可选声音。
    private var voiceLanguages: [String] {
        let languages = SpeechLanguage.prefixes(in: sentences.map(\.languageCode))
        let candidates = languages.isEmpty ? ["zh"] : languages
        return candidates.filter { !controller.voices(for: $0).isEmpty }
    }

    private var voiceSummary: String {
        let multipleLanguages = voiceLanguages.count > 1
        let names = voiceLanguages.compactMap { language -> String? in
            guard let voice = controller.selectedVoice(for: language) else { return nil }
            return multipleLanguages ? "\(SpeechLanguage.displayName(for: language))：\(voice.name)" : voice.name
        }
        return names.isEmpty ? "系统默认声音" : names.joined(separator: "  ")
    }

    /// 降低透明度开启时用实色胶囊代替玻璃，保证对比度。
    private struct PlayerSurface: ViewModifier {
        let reduceTransparency: Bool

        func body(content: Content) -> some View {
            if reduceTransparency {
                content
                    .background(.bar, in: Capsule())
            } else {
                content.glassEffect(.regular, in: .capsule)
            }
        }
    }

    private var playSymbol: String {
        controller.isPlaying ? "pause.fill" : "play.fill"
    }

    private var playAccessibilityLabel: String {
        if controller.isPlaying { return "暂停朗读" }
        if controller.isPaused { return "继续朗读" }
        return "开始朗读"
    }
}

/// 仅用于调试验证：`-AIReaderExpandPlayer` 让播放条启动即展开，
/// 便于在没有 UI 自动化后端时截图检查速度与声音面板。
private enum PlayerBarDebugState {
    static var expandedByDefault: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-AIReaderExpandPlayer")
        #else
        false
        #endif
    }
}
