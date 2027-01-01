import SwiftUI

/// 与迷你条共用会话；收起播放器只结束界面上的时钟刷新。
struct SpeechPlayerView: View {
    let source: SpeechSource
    let requestConsent: (SpeechReader.StartMode) -> Void
    @Environment(SpeechReader.self) private var speech
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("speech.rate") private var rate = 1.0
    private var preference = SpeechVoicePreference()
    @State private var showsVoice = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: Spacing.md) {
                        artwork(height: min(320, max(150, proxy.size.height * 0.33)))
                        VStack(spacing: Spacing.xxs) {
                            Text(source.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            Text(speech.positionLabel).foregroundStyle(Palette.secondaryInk)
                        }
                        .multilineTextAlignment(.center)
                        playback
                        if speech.isActive, speech.totalSegments > 0 {
                            SegmentProgress(speech: speech, isPage: source.pageIndex != nil)
                        }
                        options
                        Button("停止朗读", systemImage: "stop.fill", role: .destructive, action: speech.stop)
                            .frame(minHeight: Spacing.minimumTouch)
                    }
                    .padding(.horizontal, Spacing.lg)
                    .padding(.vertical, Spacing.md)
                    .frame(maxWidth: 540, minHeight: proxy.size.height)
                    .frame(maxWidth: .infinity)
                }
            }
            .background {
                LinearGradient(colors: [Palette.cover(forTitle: source.title).opacity(0.25), .clear],
                               startPoint: .top, endPoint: .center)
                    .background(Palette.canvas).ignoresSafeArea()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("收起播放器", systemImage: "chevron.down") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("更多朗读选项", systemImage: "ellipsis") {
                        Button("从头重读", systemImage: "arrow.counterclockwise") { requestConsent(.restart) }
                        Button("停止朗读", systemImage: "stop.fill", role: .destructive, action: speech.stop)
                    }
                }
            }
        }
        .tint(Palette.accent)
        .sheet(isPresented: $showsVoice) { SpeechVoicePicker() }
    }

    private var title: String {
        switch speech.state {
        case .idle: "朗读"
        case .playing: "正在朗读"
        case .paused: "已暂停"
        case .loading: speech.loadingStage.rawValue
        case .failed: speech.failureTitle
        }
    }

    private func artwork(height: CGFloat) -> some View {
        let width = height * Spacing.coverAspectRatio
        return Palette.cover(forTitle: source.title)
            .frame(width: width, height: height)
            .overlay {
                if let file = source.coverFileName, let cover = CoverImageCache.shared.image(named: file) {
                    Image(uiImage: cover).resizable().scaledToFill().frame(width: width, height: height)
                } else {
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Image(systemName: "book.closed").font(.title2)
                        Spacer()
                        Text(source.title).font(.system(.title2, design: .serif, weight: .semibold))
                            .lineLimit(4).minimumScaleFactor(0.65)
                        Rectangle().frame(width: Spacing.xl, height: 1)
                        Text(source.format.displayName).font(.caption.weight(.medium))
                    }
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .foregroundStyle(.white)
                    .padding(Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.22)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .clipShape(.rect(cornerRadius: Radius.coverLarge))
            .shadow(color: Palette.artworkShadow, radius: Spacing.sm, y: Spacing.xs)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var playback: some View {
        switch speech.state {
        case .idle: EmptyView()
        case .failed(let message):
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("重试朗读", systemImage: "arrow.clockwise") { requestConsent(.resumeProgress) }
                .buttonStyle(.bordered).controlSize(.large)
        case .loading:
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let waiting = speech.loadingSince.duration(to: .now) >= .seconds(10)
                ProgressView(waiting && speech.loadingStage == .synthesizing ? "仍在等待语音服务，可停止朗读" : title)
            }
        case .playing, .paused:
            SegmentTimeline(speech: speech).id(speech.currentSegment)
            HStack(spacing: 0) {
                control("上一段", "backward.end.fill", size: 20) { speech.jump(toSegment: speech.currentSegment - 1) }
                    .disabled(speech.currentSegment == 0)
                Spacer(minLength: 0)
                control("快退 15 秒", "gobackward.15", action: speech.skipBackward)
                    .disabled(speech.segmentTime == nil)
                    .accessibilityHint("最多退到本段开头")
                Spacer(minLength: 0)
                if speech.isPlaying {
                    control("暂停朗读", "pause.fill", size: 46, action: speech.pause)
                } else {
                    control("继续朗读", "play.fill", size: 46, action: speech.resume)
                }
                Spacer(minLength: 0)
                control("快进 30 秒", "goforward.30", action: speech.skipForward)
                    .disabled(speech.segmentTime == nil)
                    .accessibilityHint("超过本段时跳至下一段开头，最后一段则结束朗读")
                Spacer(minLength: 0)
                control("下一段", "forward.end.fill", size: 20) { speech.jump(toSegment: speech.currentSegment + 1) }
                    .disabled(speech.currentSegment + 1 >= speech.totalSegments)
            }
            .buttonStyle(.plain)
        }
    }

    private func control(_ label: String, _ icon: String, size: CGFloat = 29, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .medium))
                .frame(minWidth: Spacing.minimumTouch, minHeight: Spacing.minimumTouch).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var options: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            Menu {
                Picker("语速", selection: $rate) {
                    ForEach(5...20, id: \.self) { value in
                        Text(String(format: "%.1f×", Double(value) / 10)).tag(Double(value) / 10)
                    }
                }
            } label: {
                Text(String(format: "%.1f×", rate)).bold().monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch)
            }
            .accessibilityLabel("语速").accessibilityValue(String(format: "%.1f 倍", rate))
            Button { showsVoice = true } label: {
                VStack(spacing: Spacing.xxs) {
                    Label("音色", systemImage: "waveform")
                    Text(preference.selected.title).font(.caption).lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch)
            }
            .accessibilityLabel("音色").accessibilityValue(preference.selected.title)
            Menu {
                ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) 分钟后暂停") { speech.setSleepTimer(after: .seconds(minutes * 60)) }
                }
                if speech.sleepDeadline != nil {
                    Button("取消定时", role: .destructive) { speech.setSleepTimer(after: nil) }
                }
            } label: {
                Group {
                    if let deadline = speech.sleepDeadline {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let seconds = max(0, ContinuousClock.now.duration(to: deadline).components.seconds)
                            Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).monospacedDigit()
                        }
                    } else {
                        Label("定时", systemImage: "moon.zzz")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch)
            }
            .accessibilityLabel("睡眠定时").disabled(!speech.isActive)
        }
        .font(.subheadline.weight(.semibold))
    }
}

private struct SegmentTimeline: View {
    let speech: SpeechReader
    @State private var preview: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            if let time = speech.segmentTime {
                let elapsed = min(time.duration, max(0, preview ?? time.elapsed))
                VStack(spacing: 0) {
                    let segment = speech.currentSegment
                    PlayerSlider(value: elapsed, bounds: 0...time.duration, preview: $preview,
                                 label: "本段时间", valueLabel: "\(clock(elapsed))，共 \(clock(time.duration))") { target in
                        if speech.currentSegment == segment { speech.seek(to: target) }
                    }
                    .frame(height: Spacing.minimumTouch)
                    HStack {
                        Text(clock(elapsed))
                        Spacer()
                        Text("本段音频")
                        Spacer()
                        Text("−\(clock(time.duration - elapsed))")
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryInk).accessibilityHidden(true)
                }
            }
        }
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

private struct SegmentProgress: View {
    let speech: SpeechReader
    let isPage: Bool
    @State private var preview: Double?
    @State private var showJump = false
    @State private var input = ""

    private var target: Int? {
        guard let number = Int(input), number > 0, number <= speech.totalSegments else { return nil }
        return number - 1
    }

    var body: some View {
        let total = speech.totalSegments
        let number = Int(preview ?? Double(speech.currentSegment + 1))
        let scope = isPage ? "本页分段" : "全书分段"
        VStack(spacing: 0) {
            HStack {
                Text(scope)
                Spacer()
                if total > 1 {
                    Button {
                        input = ""
                        showJump = true
                    } label: {
                        HStack(spacing: Spacing.xxs) {
                            Text("\(number) / \(total)").monospacedDigit()
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .frame(minHeight: Spacing.minimumTouch)
                    }
                    .accessibilityLabel("跳至指定段")
                    .accessibilityValue("第 \(number) 段，共 \(total) 段")
                    .alert("跳至指定段", isPresented: $showJump) {
                        TextField("输入 1 到 \(total) 的段号", text: $input).keyboardType(.numberPad)
                        Button("跳转") {
                            if target == speech.currentSegment { speech.seek(to: 0) }
                            else if let target { speech.jump(toSegment: target) }
                        }.disabled(target == nil)
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("将从所选段开头朗读，可能需要等待生成语音。")
                    }
                } else {
                    Text("1 / 1")
                }
            }
            .font(.subheadline.weight(.medium))
            if total > 1 {
                PlayerSlider(value: Double(number), bounds: 1...Double(total), preview: $preview,
                             label: scope, valueLabel: "第 \(number) 段，共 \(total) 段", discrete: true) { value in
                    speech.jump(toSegment: Int(value) - 1)
                }
                .frame(height: Spacing.minimumTouch)
            }
            Text("快退至多到段首，快进越界到下一段或结束。")
                .font(.caption).foregroundStyle(Palette.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// SwiftUI 定时刷新时拖动结束回调可能丢失。使用系统滑块的非连续模式，
/// 拖动只预览，松手或通过辅助功能调整时才提交，不向服务逐段发请求。
struct PlayerSlider: UIViewRepresentable {
    let value: Double
    let bounds: ClosedRange<Double>
    @Binding var preview: Double?
    let label: String
    let valueLabel: String
    var discrete = false
    let commit: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISlider {
        let slider = discrete ? SegmentSlider() : UISlider()
        slider.isContinuous = false
        slider.tintColor = UIColor(Palette.accent)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.drag), for: [.touchDragInside, .touchDragOutside])
        slider.addTarget(context.coordinator, action: #selector(Coordinator.finish), for: .valueChanged)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.cancel),
                         for: [.touchCancel, .touchUpInside, .touchUpOutside])
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        context.coordinator.parent = self
        slider.accessibilityLabel = label
        slider.accessibilityValue = valueLabel
        guard !slider.isTracking else { return }
        slider.minimumValue = Float(bounds.lowerBound)
        slider.maximumValue = Float(bounds.upperBound)
        slider.value = Float(value)
    }

    /// 默认按量程百分比调节会漏段，短书还可能因取整而停在原段。
    private final class SegmentSlider: UISlider {
        override func accessibilityIncrement() { step(1) }
        override func accessibilityDecrement() { step(-1) }

        private func step(_ delta: Float) {
            value = min(maximumValue, max(minimumValue, value.rounded() + delta))
            sendActions(for: .valueChanged)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: PlayerSlider
        init(_ parent: PlayerSlider) { self.parent = parent }

        private func target(_ slider: UISlider) -> Double {
            // UISlider 用 Float 存值，端点还原原始 Double，避免段尾被向下舍入。
            if slider.value == slider.minimumValue { return parent.bounds.lowerBound }
            if slider.value == slider.maximumValue { return parent.bounds.upperBound }
            let value = Double(slider.value)
            return parent.discrete ? value.rounded() : value
        }

        @objc func drag(_ slider: UISlider) { parent.preview = target(slider) }
        @objc func cancel() { parent.preview = nil }
        @objc func finish(_ slider: UISlider) {
            parent.preview = nil
            parent.commit(target(slider))
        }
    }
}
