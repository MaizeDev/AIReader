import PDFKit
import ReadiumNavigator
import ReadiumShared
import SwiftUI

/// 混合 PDFKit 与 ReadiumShared 时消解 PDFDocument 歧义。
private typealias PDFDocument = PDFKit.PDFDocument

struct ReaderView: View {
    let book: Book

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var baseFontSize: CGFloat = 23
    /// 阅读时手动调节的字号倍率（0.8–1.6），与系统动态字体叠加。
    @AppStorage("reader.fontScale") private var fontScale = 1.0
    private var fontSize: CGFloat { baseFontSize * fontScale }
    @State private var content: Content = .loading
    @State private var showsTools = true
    @State private var position: ReaderPosition?
    @Environment(SpeechReader.self) private var speech
    private var speechSource: SpeechSource { SpeechSource(book: book) }
    private var speechLocation: Int? { speech.location(for: speechSource) }
    @State private var speechText = ""
    @State private var speechPrompt: SpeechReader.Prompt?
    @State private var lastEPUBAnchorOffset: Int?
    @State private var epubFollowTask: Task<Void, Never>?
    @State private var isProgrammaticEPUBTurn = false
    @State private var epubFollowGeneration = 0
    @State private var epubContents: [EPUBTOCEntry] = []
    @State private var showsEPUBContents = false
    @AppStorage("speech.voice") private var speechVoice = FishAudioClient.defaultVoiceID

    private enum Content {
        case loading
        case epub(EPUBNavigatorViewController)
        case pdf(PDFDocument)
        case text(NSString)
        case failed
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isPDF { bar(isTop: true) }
            pages.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !isPDF { bar(isTop: false) }
        }
        .background(SwiftUI.Color(uiColor: .systemBackground).ignoresSafeArea())
        .toolbarVisibility(.hidden, for: .navigationBar, .tabBar)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsTools)
        .accessibilityAction(.escape) { dismiss() }
        .task { await open() }
        .onDisappear {
            epubFollowTask?.cancel()
            epubFollowTask = nil
        }
        .onChange(of: voiceOver) {
            if voiceOver { showsTools = true }
        }
        .onChange(of: speechLocation) {
            guard speechLocation != nil else {
                epubFollowTask?.cancel()
                lastEPUBAnchorOffset = nil
                return
            }
            followEPUBIfNeeded()
        }
        .overlay(alignment: .bottomTrailing) {
            if speechAvailable {
                speechButton
                    .containerRelativeFrame(.horizontal, count: 3, span: 1, spacing: 0, alignment: .trailing)
                    .padding(Spacing.md)
            }
        }
        .sheet(isPresented: $showsEPUBContents) {
            EPUBContents(entries: epubContents) { link in
                guard case .epub(let navigator) = content else { return }
                Task { _ = await navigator.go(to: link) }
            }
        }
        .task(id: showsTools && position != nil && !voiceOver && speechPrompt == nil) {
            guard showsTools, position != nil, !voiceOver, speechPrompt == nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            showsTools = false
        }
    }

    private var isPDF: Bool {
        if case .pdf = content { return true }
        return false
    }

    private var speechAvailable: Bool {
        if case .epub = content { return true }
        return !speechText.isEmpty
    }

    @ViewBuilder
    private var pages: some View {
        switch content {
        case .pdf(let document):
            PDFReader(document: document, book: book)
        case .loading:
            ProgressView("正在打开…")
        case .failed:
            ContentUnavailableView {
                Label("无法打开书籍", systemImage: "book.closed")
            } description: {
                Text("请检查本机文件是否完整、格式是否受支持。")
            } actions: {
                Button("重试") {
                    content = .loading
                    Task { await open() }
                }
                .buttonStyle(.borderedProminent)
                Button("返回书架") { dismiss() }
            }
        case .epub(let navigator):
            EPUBPages(
                navigator: navigator,
                preferences: preferences,
                onTap: toggleTools,
                onPosition: { newPosition in
                    updatePosition(newPosition)
                    if case .progress(let fraction) = newPosition {
                        ReadingProgress.save(ReadingProgress.Record(progression: fraction), for: book.id)
                    }
                },
                onLocationChange: { locator in
                    handleEPUBLocationChange(locator)
                }
            )
                .padding(.horizontal, Spacing.sm)
        case .text(let text):
            TextPages(
                text: text,
                fontSize: fontSize,
                onTap: toggleTools,
                onPosition: updatePosition,
                onPageTurn: { offset in
                    speech.pageTurn(to: offset, for: speechSource)
                },
                speechLocation: speechLocation,
                initialOffset: speechLocation ?? ReadingProgress.load(for: book.id)?.offset,
                onOffsetChange: { offset in
                    ReadingProgress.save(ReadingProgress.Record(offset: offset), for: book.id)
                }
            )
                .padding(.horizontal, Spacing.xl)
                .padding(.vertical, Spacing.xs)
        }
    }

    // 两种状态占用相同高度，显隐控件不会让正文重新分页。
    private func bar(isTop: Bool) -> some View {
        ZStack {
            Text(isTop ? book.displayTitle : position?.label(expanded: showsTools) ?? "")
                .font(isTop ? .subheadline.weight(.medium) : .body.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, Spacing.minimumTouch + Spacing.sm)
                .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch)
                .contentShape(Rectangle())
                .onTapGesture(perform: toggleTools)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("显示或隐藏阅读工具")
            if showsTools {
                GlassEffectContainer {
                    HStack {
                        if isTop {
                            Button("返回书架", systemImage: "chevron.backward") { dismiss() }
                        } else {
                            // 字号控件放左侧，避开右下角的朗读悬浮按钮。
                            Button("缩小字号", systemImage: "textformat.size.smaller") {
                                fontScale = max(0.8, (fontScale * 10 - 1).rounded() / 10)
                            }
                            .disabled(fontScale <= 0.81)
                            Button("放大字号", systemImage: "textformat.size.larger") {
                                fontScale = min(1.6, (fontScale * 10 + 1).rounded() / 10)
                            }
                            .disabled(fontScale >= 1.59)
                        }
                        Spacer()
                        if isTop, case .epub = content {
                            Button("目录", systemImage: "list.bullet") { showsEPUBContents = true }
                        }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.medium))
                    .buttonStyle(ReaderToolStyle())
                }
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .frame(height: Spacing.minimumTouch + Spacing.sm)
        .padding(.horizontal, Spacing.md)
    }

    private func toggleTools() {
        guard position != nil else { return }
        showsTools.toggle()
    }

    private func updatePosition(_ newPosition: ReaderPosition) {
        if position != nil, position != newPosition, !voiceOver { showsTools = false }
        position = newPosition
    }

    private var preferences: EPUBPreferences {
        EPUBPreferences(fontSize: fontSize / 16, lineHeight: 1.7, publisherStyles: false,
                        scroll: false, theme: colorScheme == .dark ? .dark : .light)
    }

    private func open() async {
        do {
            var url = try BookStorage.fileURL(named: book.storedFileName)
            #if DEBUG
            url = PreviewLibrary.sourceURL(for: book.id) ?? url
            #endif
            let loaded: Content
            switch book.format {
            case .epub:
                let service = ReadiumPublicationService()
                let opened = try await service.openEPUB(at: url, restoringProgression: ReadingProgress.load(for: book.id)?.progression)
                try Task.checkCancellation()
                let publication = opened.publication
                guard !publication.readingOrder.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                let anchor = speechLocation == nil ? nil : speech.currentAnchor
                lastEPUBAnchorOffset = anchor?.offset
                let start = anchor?.locator ?? opened.restoredLocator ?? service.initialLocation(in: publication)
                loaded = .epub(try EPUBNavigatorViewController(
                    publication: publication, initialLocation: start,
                    config: .init(preferences: preferences, preloadPreviousPositionCount: 1, preloadNextPositionCount: 2)
                ))
                var counter = 0
                epubContents = EPUBTOCEntry.flatten(publication.manifest.tableOfContents, counter: &counter)
            case .pdf:
                loaded = .pdf(try await ReaderFile.pdf(at: url))
            case .txt:
                let text = try await ReaderFile.text(at: url)
                loaded = .text(text)
                speechText = text as String
            }
            guard !Task.isCancelled else { return }
            content = loaded
        } catch {
            guard !Task.isCancelled else { return }
            content = .failed
        }
    }

    private var speechButton: some View {
        Button {
            speechPrompt = speech.request(for: speechSource)
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: speechIcon)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .font(.title3.weight(.medium))
                if speech.totalSegments > 1, speechLocation != nil {
                    Text("\(speech.currentSegment + 1)/\(speech.totalSegments)")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .lineLimit(2).minimumScaleFactor(0.4)
                }
            }
            .padding(.horizontal, Spacing.xs)
            .frame(minWidth: Spacing.minimumTouch, minHeight: Spacing.minimumTouch)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(speechLabel)
        .accessibilityValue(speech.totalSegments > 1 && speechLocation != nil ? "第 \(speech.currentSegment + 1) 段，共 \(speech.totalSegments) 段" : "")
        .accessibilityHint("使用 Fish Audio 朗读本书")
        .contextMenu {
            Button("从头重读", systemImage: "backward.end.fill") {
                speechPrompt = speech.request(.restart, for: speechSource)
            }
            if speech.source?.matches(speechSource) == true {
                Button("停止朗读", systemImage: "stop.fill") {
                    if speech.source?.matches(speechSource) == true { speech.stop() }
                }
            }
        }
        .modifier(SpeechStartDialogs(speech: speech, prompt: $speechPrompt, source: speechSource, onConfirm: beginSpeech))
    }

    private var speechIcon: String {
        switch speech.state(for: speechSource) {
        case .playing: "speaker.wave.2.fill"
        case .loading: "hourglass"
        case .paused: "speaker.slash"
        case .idle, .failed: "speaker.wave.2"
        }
    }

    private var speechLabel: String {
        switch speech.state(for: speechSource) {
        case .playing: "暂停朗读"
        case .loading: "停止朗读"
        case .paused: "继续朗读"
        case .idle: "朗读本书"
        case .failed: "朗读失败"
        }
    }

    private func beginSpeech(_ mode: SpeechReader.StartMode) {
        if book.format == .epub {
            // 异步任务只捕获文件地址；退出阅读页不取消已经授权的提取。
            let url = try? BookStorage.fileURL(named: book.storedFileName)
            let source = SpeechSource(book: book, chapterTitles: EPUBTOCEntry.chapterTitles(epubContents))
            speech.startEPUBAfterConsent(mode, source: source, voice: speechVoice, extract: {
                guard let url else { return nil }
                return await ReadiumPublicationService().extractSpeechContent(at: url)
            })
        } else {
            speech.startAfterConsent(mode, text: speechText, source: speechSource, voice: speechVoice)
        }
    }

    /// EPUB 朗读时跟随当前分段位置跳转到对应章节。
    private func followEPUBIfNeeded() {
        guard book.format == .epub, let anchor = speech.currentAnchor else { return }
        guard anchor.offset != lastEPUBAnchorOffset else { return }
        lastEPUBAnchorOffset = anchor.offset
        if case .epub(let navigator) = content {
            epubFollowTask?.cancel()
            epubFollowGeneration += 1
            let generation = epubFollowGeneration
            isProgrammaticEPUBTurn = true
            epubFollowTask = Task {
                defer {
                    if generation == epubFollowGeneration { isProgrammaticEPUBTurn = false }
                }
                _ = await navigator.go(to: anchor.locator)
            }
        }
    }

    /// 用户手动翻页（或目录跳转）后，朗读跳到新位置对应的文本继续。
    private func handleEPUBLocationChange(_ locator: Locator) {
        guard speechLocation != nil, book.format == .epub else { return }
        guard !isProgrammaticEPUBTurn else { return }
        guard let anchor = EPUBSpeechAnchor.nearest(to: locator, in: speech.epubAnchors) else { return }
        // 程序自身跳转到达的目标锚点不触发朗读跳转，避免与 go(to:) 形成回环。
        guard anchor.offset != lastEPUBAnchorOffset else { return }
        lastEPUBAnchorOffset = anchor.offset
        speech.pageTurn(to: anchor.offset, for: speechSource)
    }
}

enum ReaderPosition: Equatable {
    case page(Int, total: Int?)
    case progress(Double)

    func label(expanded: Bool) -> String {
        switch self {
        case let .page(number, total):
            if expanded, let total { return "\(number) / \(total)" }
            return String(number)
        case .progress(let fraction):
            return fraction.formatted(.percent.precision(.fractionLength(0)))
        }
    }
}

struct ReaderToolStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(.primary)
            .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
            .contentShape(Circle())
            .glassEffect(.regular.interactive(isEnabled), in: .circle)
            // 禁用时降低不透明度，让到达边界（如字号最小/最大）的按钮一眼可辨。
            .opacity(isEnabled ? 1 : 0.35)
    }
}
