import SwiftUI
import UIKit

/// 播放详情页。
///
/// 结构对齐 Apple Music 的「正在播放」：顶部抓手下拉关闭、大封面、书名与章节、
/// 当前句、进度胶囊、走带控制、语速与声音。
/// 整页固定深色外观，背景用封面平均色做自上而下的渐变，和阅读主题解耦——
/// 这是功能层，不跟随纸白/暖黄/夜间正文配色。
struct PlaybackDetailView: View {
    @ObservedObject var controller: ReadingPlaybackController
    let book: Book
    let index: DocumentIndex
    let theme: ReaderTheme
    private var sentences: [Sentence] { index.sentences }
    let startingSentenceID: UUID?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 先放已知的占位渐变，取色完成后替换，避免打开瞬间闪一下纯黑。
    @State private var gradientColors: [Color] = []
    @State private var dragOffset: CGFloat = 0

    private var ownsQueue: Bool { controller.ownsPlaybackContext(for: book.id) }
    private var isPlaying: Bool { ownsQueue && controller.isPlaying }
    private var isPaused: Bool { ownsQueue && controller.isPaused }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                background

                VStack(spacing: 0) {
                    grabber

                    ScrollView {
                        VStack(spacing: Spacing.md) {
                            // 上下的 Spacer 让封面在控制区之上的空间里居中，
                            // 控制区贴着底部，和 Apple Music 的分区一致。
                            Spacer(minLength: Spacing.md)
                            artwork(width: artworkWidth(for: proxy.size.width))
                            Spacer(minLength: Spacing.md)
                            titleBlock
                            sentencePreview
                            progress
                            transport
                            speedControl
                            voiceList
                        }
                        .frame(minHeight: proxy.size.height - 52)
                        .padding(.horizontal, Spacing.lg)
                        .padding(.bottom, Spacing.lg)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }

                closeButton
            }
        }
        .offset(y: dragOffset)
        .preferredColorScheme(.dark)
        .onAppear(perform: refreshGradient)
    }

    // MARK: - 背景

    private var background: some View {
        LinearGradient(
            colors: gradientColors.isEmpty ? fallbackGradient : gradientColors,
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        // 浅色封面也可能取到偏亮的渐变，压一层整体暗色再叠顶部暗角，
        // 保证白字在任何封面上都有对比度。
        .overlay {
            Palette.playbackDimmer
                .ignoresSafeArea()
        }
        .overlay {
            LinearGradient(
                colors: [.black.opacity(0.22), .clear],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    private var fallbackGradient: [Color] {
        CoverColorSampler.gradientColors(for: nil, fallback: Palette.cover(forTitle: book.title))
    }

    private func refreshGradient() {
        let image = book.coverFileName.flatMap { CoverImageCache.shared.image(named: $0) }
        gradientColors = CoverColorSampler.gradientColors(
            for: image,
            fallback: Palette.cover(forTitle: book.title)
        )
    }

    // MARK: - 顶部抓手与关闭

    private var grabber: some View {
        Capsule()
            .fill(.white.opacity(0.4))
            .frame(width: 36, height: 5)
            .padding(.top, Spacing.xs)
            .padding(.bottom, Spacing.md)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .gesture(dragToDismiss)
            .accessibilityElement()
            .accessibilityLabel("下拉关闭播放详情")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { dismiss() }
    }

    private var closeButton: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.playbackInk)
                    .frame(minWidth: Spacing.minimumTouch, minHeight: Spacing.minimumTouch)
                    .background(.white.opacity(0.18), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭播放详情")

            Spacer(minLength: 0)
        }
        .padding(.leading, Spacing.lg)
        .padding(.top, Spacing.xs)
    }

    private var dragToDismiss: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 120 || value.predictedEndTranslation.height > 240 {
                    dismiss()
                } else {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2)) { dragOffset = 0 }
                }
            }
    }

    // MARK: - 封面

    /// 封面宽度按屏宽取一个固定比例并夹紧，保证小屏也能一屏放下走带控制。
    private func artworkWidth(for available: CGFloat) -> CGFloat {
        min(max(available * 0.52, 170), 300)
    }

    private func artwork(width: CGFloat) -> some View {
        artworkCard(width: width)
            .shadow(color: Palette.artworkShadow, radius: 20, x: 0, y: 12)
            // Apple Music 暂停时封面略微缩小，播放时回弹到原尺寸。
            .scaleEffect(reduceMotion || isPlaying ? 1 : 0.92)
            .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: isPlaying)
            .padding(.top, Spacing.sm)
            .accessibilityHidden(true)
    }

    private func artworkCard(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
            .fill(placeholderFill)
            .frame(width: width, height: width / Spacing.coverAspectRatio)
            .overlay {
                if let image = coverImage {
                    GeometryReader { proxy in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    }
                } else {
                    // 占位封面只放一个记号，书名留在卡片下方，避免同一屏重复标题。
                    Image(systemName: "book.closed")
                        .font(.system(size: width * 0.15, weight: .light))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(.white.opacity(0.1), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    /// 没有封面时用同一套渐变填充，避免出现一块突兀的纯色方块。
    private var placeholderFill: LinearGradient {
        LinearGradient(
            colors: gradientColors.isEmpty ? fallbackGradient : gradientColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var coverImage: UIImage? {
        book.coverFileName.flatMap { CoverImageCache.shared.image(named: $0) }
    }

    // MARK: - 文字信息

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(book.displayTitle)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(Palette.playbackInk)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Palette.playbackSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.displayTitle)，\(subtitle)")
    }

    private var sentencePreview: some View {
        Text(currentSentenceText)
            .font(.callout)
            .foregroundStyle(Palette.playbackSecondary)
            .multilineTextAlignment(.leading)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("当前句")
            .accessibilityValue(currentSentenceText)
    }

    // MARK: - 进度

    private var metadataLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.xs))
    }

    private var progress: some View {
        VStack(spacing: Spacing.xs) {
            CapsuleProgressBar(value: playbackProgress)

            metadataLayout {
                Text(chapterTitle ?? "全书")
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                // 音频缓存状态：让用户一眼看出这一句是离线可播还是现场合成。
                Label(cacheStatusLabel, systemImage: cacheStatusSymbol)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                Text(positionLabel)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.caption)
            .foregroundStyle(Palette.playbackSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("朗读进度")
        .accessibilityValue("\(chapterTitle ?? "全书")，\(positionLabel)，\(cacheStatusLabel)")
    }

    private var cacheStatusLabel: String {
        ownsQueue && controller.isCurrentSentenceCached() ? "已缓存" : "现场合成"
    }

    private var cacheStatusSymbol: String {
        ownsQueue && controller.isCurrentSentenceCached() ? "arrow.down.circle.fill" : "waveform"
    }

    // MARK: - 走带控制

    private var transport: some View {
        HStack(spacing: Spacing.sm) {
            transportButton(symbol: "backward.end.fill", label: "上一句") {
                controller.previous()
            }

            Button {
                controller.togglePlayback(book: book, index: index, theme: theme, startingAt: startingSentenceID)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Palette.playbackInk)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 76, height: 76)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playAccessibilityLabel)

            transportButton(symbol: "forward.end.fill", label: "下一句") {
                controller.next()
            }

            // 「重读本句」：听不清时不用连点两次上一句。
            transportButton(symbol: "arrow.counterclockwise", label: "重读本句") {
                controller.replayCurrent()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.xxs)
    }

    private func transportButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(Palette.playbackInk)
                .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!ownsQueue)
        .accessibilityLabel(label)
    }

    // MARK: - 语速与声音

    private var speedControl: some View {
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
    private var voiceList: some View {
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

    private func voiceRow(for language: String) -> some View {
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
    private func menuContent(for language: String) -> some View {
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

    private func voiceButton(_ voice: SpeechVoice, language: String) -> some View {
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

    // MARK: - 派生数据

    private var subtitle: String {
        // 章节已经出现在进度行左侧，这里只放作者，避免同一行信息重复。
        if !book.displayAuthor.isEmpty { return book.displayAuthor }
        return book.format.displayName
    }

    private var displayIndex: Int {
        if ownsQueue, controller.activeSentenceID != nil { return controller.currentIndex }
        return startingSentenceID.flatMap { id in sentences.firstIndex { $0.id == id } } ?? 0
    }

    private var currentSentence: Sentence? {
        sentences.indices.contains(displayIndex) ? sentences[displayIndex] : nil
    }

    private var currentSentenceText: String {
        currentSentence?.originalText ?? "点按播放，从当前位置开始逐句朗读。"
    }

    private var chapterTitle: String? {
        guard let sentence = currentSentence else { return nil }
        let title = index.chapterTitle(for: sentence.id)
        return title?.isEmpty == false ? title : nil
    }

    private var positionLabel: String {
        let total = sentences.count
        guard total > 0 else { return "" }
        let position = min(displayIndex + 1, total)
        return "第 \(position) / \(total) 句"
    }

    private var playbackProgress: Double {
        guard !sentences.isEmpty else { return 0 }
        return Double(min(displayIndex, sentences.count - 1)) / Double(max(sentences.count - 1, 1))
    }

    private var voiceLanguages: [String] {
        let languages = SpeechLanguage.prefixes(in: sentences.map(\.languageCode))
        let candidates = languages.isEmpty ? ["zh"] : languages
        return candidates.filter { !controller.voices(for: $0).isEmpty }
    }

    private var playAccessibilityLabel: String {
        if isPlaying { return "暂停朗读" }
        if isPaused { return "继续朗读" }
        return "开始朗读"
    }
}

/// 播放页的进度胶囊：实心白条压在 25% 白底上，外观对齐 Apple Music。
private struct CapsuleProgressBar: View {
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
