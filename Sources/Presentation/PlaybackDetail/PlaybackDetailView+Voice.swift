import SwiftUI
import UIKit

// 语速与声音选择。
extension PlaybackDetailView {
    var speedControl: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "tortoise")
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Palette.playbackSecondary)
                .accessibilityHidden(true)

            Slider(
                value: Binding(
                    get: { Double(controller.rate) },
                    set: { controller.setRate(Float($0)) }
                ),
                in: Double(SpeechRate.minimum)...Double(SpeechRate.maximum)
            )
            .tint(Palette.playbackInk)
            .accessibilityLabel("朗读速度")
            .accessibilityValue(controller.speedDescription)

            Image(systemName: "hare")
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Palette.playbackSecondary)
                .accessibilityHidden(true)

            Text(controller.rateLabel)
                .font(Typography.playerValue)
                .foregroundStyle(Palette.playbackSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    @ViewBuilder
    var voiceList: some View {
        if !voiceLanguages.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(voiceLanguages.enumerated()), id: \.element) { offset, language in
                    if offset > 0 {
                        Divider()
                            .overlay(.white.opacity(0.12))
                            .padding(.leading, Spacing.md)
                    }
                    voiceRow(for: language)
                }
            }
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
    }

    func voiceRow(for language: String) -> some View {
        metadataLayout {
            Text(SpeechLanguage.displayName(for: language))
                .font(.subheadline)
                .foregroundStyle(Palette.playbackInk)

            if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.xs) }

            Menu {
                menuContent(for: language)
            } label: {
                HStack(spacing: Spacing.xxs) {
                    Text(controller.selectedVoice(for: language)?.menuTitle ?? "系统默认")
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(Palette.playbackSecondary)
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 190, minHeight: Spacing.minimumTouch,
                       alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
            }
            .accessibilityLabel("\(SpeechLanguage.displayName(for: language))朗读声音")
            .accessibilityValue(controller.selectedVoice(for: language)?.menuTitle ?? "系统默认")
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
    }

    /// 声音菜单：先给一个「系统默认」，再按引擎分节。
    ///
    /// 只有一个引擎时不分节，避免日志式的一层套一层；接上开源模型后，
    /// 同一个语言下系统声音与本地模型声音会各自成组，方便对比试听。
    @ViewBuilder
    func menuContent(for language: String) -> some View {
        let engines = SpeechVoiceCatalog.engines(in: controller.voices(for: language))

        Button {
            controller.selectVoice(identifier: nil, for: language)
        } label: {
            if controller.isUsingDefaultVoice(for: language) {
                Label("系统默认", systemImage: "checkmark")
            } else {
                Text("系统默认")
            }
        }

        if engines.count > 1 {
            ForEach(engines, id: \.self) { engine in
                Section(engine.displayName) {
                    ForEach(controller.voices(for: language, engine: engine)) { voice in
                        voiceButton(voice, language: language)
                    }
                }
            }
        } else {
            ForEach(controller.voices(for: language)) { voice in
                voiceButton(voice, language: language)
            }
        }
    }

    func voiceButton(_ voice: SpeechVoice, language: String) -> some View {
        Button {
            controller.selectVoice(identifier: voice.id, for: language)
        } label: {
            if controller.isVoiceSelected(voice) {
                Label(voice.menuTitle, systemImage: "checkmark")
            } else {
                Text(voice.menuTitle)
            }
        }
    }
}
