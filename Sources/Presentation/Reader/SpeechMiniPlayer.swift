import SwiftUI

/// Tab 使用系统 accessory，隐藏 Tab 栏的阅读页在正文下方留出同一控件的空间。
struct SpeechMiniPlayer: View {
    let inReader: Bool
    @Environment(SpeechReader.self) private var speech
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @AppStorage("speech.voice") private var voice = FishAudioClient.defaultVoiceID
    @State private var prompt: SpeechReader.Prompt?
    @State private var showsPlayer = false
    @State private var pendingMode: SpeechReader.StartMode?
    @State private var longWaitSince: ContinuousClock.Instant?

    private var inline: Bool { !inReader && placement == .inline }

    var body: some View {
        if let source = speech.source {
            HStack(spacing: 0) {
                Button { showsPlayer = true } label: {
                    HStack(spacing: Spacing.sm) {
                        BookCoverThumbnail(title: source.title, coverFileName: source.coverFileName, side: inline ? 28 : 34)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(source.title).font(.subheadline.weight(.semibold))
                            Text(status(compact: true)).font(.caption).foregroundStyle(.primary.opacity(0.72))
                        }
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    }
                    .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(source.title)
                .accessibilityValue(status())
                .accessibilityHint("展开朗读播放器")
                .accessibilityAction(named: "停止朗读") { speech.stop() }
                controls(source)
            }
            .buttonStyle(.plain)
            .tint(.primary)
            .foregroundStyle(.primary)
            .padding(.leading, inline ? Spacing.xs : Spacing.md)
            .padding(.trailing, Spacing.sm)
            .accessibilityHidden(showsPlayer)
            .sheet(isPresented: $showsPlayer, onDismiss: {
                // 从原阅读页或 Tab 发起确认，保留「前往设置」先退出阅读器的顺序。
                guard let mode = pendingMode else { return }
                pendingMode = nil
                guard speech.source == source else { return }
                prompt = speech.request(mode, for: source)
            }) {
                SpeechPlayerView(source: source) { mode in
                    pendingMode = mode
                    showsPlayer = false
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .modifier(SpeechStartDialogs(speech: speech, prompt: $prompt, source: source, inReader: inReader) { mode in
                speech.reopenAfterConsent(mode, source: source, voice: voice)
            })
            .task(id: speech.loadingSince) {
                guard speech.state == .loading else { return }
                let since = speech.loadingSince
                try? await ContinuousClock().sleep(until: since + .seconds(10))
                guard !Task.isCancelled, speech.state == .loading else { return }
                longWaitSince = since
            }
        }
    }

    private func status(compact: Bool = false) -> String {
        let position = speech.positionLabel(compact: compact)
        switch speech.state {
        case .idle: return ""
        case .loading:
            if longWaitSince == speech.loadingSince {
                return speech.loadingStage == .synthesizing ? "仍在等待语音服务，可取消" : "\(speech.loadingStage.rawValue)，可取消"
            }
            return "\(speech.loadingStage.rawValue) · \(position)"
        case .playing: return "播放中 · \(position)"
        case .paused: return "已暂停 · \(position)"
        case .failed: return "\(speech.failureTitle) · 可重试"
        }
    }

    @ViewBuilder
    private func controls(_ source: SpeechSource) -> some View {
        switch speech.state {
        case .idle: EmptyView()
        case .loading:
            ProgressView().controlSize(.small).frame(width: Spacing.minimumTouch).accessibilityHidden(true)
            action("取消朗读", "xmark", speech.stop)
        case .playing, .paused:
            action(speech.actionLabel(forPage: source.pageIndex != nil),
                   speech.isPlaying ? "pause.fill" : "play.fill",
                   speech.isPlaying ? speech.pause : speech.resume)
                .accessibilityValue(speech.accessibilityStatus)
            action("快进 30 秒", "goforward.30", speech.skipForward)
                .disabled(speech.segmentTime == nil)
                .accessibilityHint("超过本段时跳至下一段开头，最后一段则结束朗读")
        case .failed:
            action("重试朗读", "arrow.clockwise") { prompt = speech.request(for: source) }
            action("关闭朗读", "xmark", speech.stop)
        }
    }

    private func action(_ title: String, _ icon: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }
}
