import PDFKit
import PencilKit
import SwiftUI
import SwiftData

struct PDFReader: View {
    let document: PDFDocument
    let book: Book

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var showsTools = true
    @State private var markup = PDFMarkup()
    @State private var controls = PDFControls()
    @State private var sheet: Sheet?
    private enum Sheet: Int, Identifiable {
        case contents, search
        var id: Int { rawValue }
    }
    @State private var saveFailed = false
    @State private var pageIndex = 0
    /// 重新打开时恢复的页码（nil 表示从头开始）。
    private let initialPage: Int?
    @State private var speech = SpeechReader()

    init(document: PDFDocument, book: Book) {
        self.document = document
        self.book = book
        if let saved = ReadingProgress.load(for: book.id)?.page,
           saved >= 0, saved < document.pageCount {
            self.initialPage = saved
            _pageIndex = State(initialValue: saved)
        } else {
            self.initialPage = nil
        }
    }
    @State private var confirmsSpeechConsent = false
    @State private var showsMissingKeyAlert = false
    @AppStorage("speech.rate") private var speechRate = 1.0
    @AppStorage("speech.voice") private var speechVoice = FishAudioClient.defaultVoiceID

    var body: some View {
        PDFPages(document: document, book: book, controls: controls, markup: markup, editing: markup.isEditing,
                 showPalette: markup.isEditing && markup.showsPalette,
                 onTap: { if !markup.isEditing { showsTools.toggle() } },
                 onPage: { index in
                     if pageIndex != index, !voiceOver, !markup.isEditing { showsTools = false }
                     pageIndex = index
                     ReadingProgress.save(ReadingProgress.Record(page: index), for: book.id)
                 },
                 initialPage: initialPage)
        .onAppear { pageIndex = initialPage ?? 0 }
        .ignoresSafeArea(.container)
        .overlay(alignment: .topTrailing) {
            if markup.isEditing {
                editingToolbar
            } else if showsTools {
                VStack(alignment: .trailing, spacing: Spacing.sm) {
                    toolbar
                    Text("\(pageIndex + 1) / \(document.pageCount)")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, Spacing.sm)
                        .padding(.vertical, Spacing.xxs)
                        .glassEffect()
                        .allowsHitTesting(false)
                }
                .padding(.horizontal, Spacing.md)
                .padding(.top, Spacing.xxs)
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if markup.isEditing && !markup.showsPalette {
                Button("展开画笔工具", systemImage: "pencil.tip") { markup.showsPalette = true }
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .buttonStyle(ReaderToolStyle())
                    .padding(Spacing.md)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsTools)
        .fullScreenCover(item: $sheet) { item in
            switch item {
            case .contents:
                PDFContents(document: document, book: book, current: pageIndex) { index in
                    if let page = document.page(at: index) { controls.view?.go(to: page) }
                    if !voiceOver { showsTools = false }
                }
            case .search:
                PDFSearchSheet(document: document) { match in
                    guard let page = document.page(at: match.page),
                          let selection = page.selection(for: match.range) else { return }
                    controls.view?.setCurrentSelection(selection, animate: !reduceMotion)
                    controls.view?.go(to: selection)
                    if !voiceOver { showsTools = false }
                }
            }
        }
        .alert("无法保存收藏", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        }
        .alert("无法保存笔迹", isPresented: $markup.saveFailed) {
            Button("好", role: .cancel) {}
        }
        .onDisappear { speech.stop() }
        .task(id: showsTools && !voiceOver && sheet == nil && !markup.isEditing) {
            guard showsTools, !voiceOver, sheet == nil, !markup.isEditing else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { showsTools = false }
        }
    }

    private var editingToolbar: some View {
        GlassEffectContainer(spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                Button("完成手写", systemImage: "xmark") {
                    markup.endEditing()
                }
                    .buttonStyle(ReaderToolStyle())
                Spacer()
                HStack(spacing: Spacing.xs) {
                    Button("撤销", systemImage: "arrow.uturn.backward", action: markup.undo)
                        .disabled(!markup.canUndo)
                    Button("重做", systemImage: "arrow.uturn.forward", action: markup.redo)
                        .disabled(!markup.canRedo)
                }
                .buttonStyle(PDFActionStyle())
                .padding(.horizontal, Spacing.xs)
                .glassEffect()
                Button(markup.showsPalette ? "收起画笔工具" : "展开画笔工具",
                       systemImage: markup.showsPalette ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle") {
                    markup.showsPalette.toggle()
                }
                .buttonStyle(ReaderToolStyle())
            }
            .labelStyle(.iconOnly)
            .font(.title3.weight(.medium))
        }
        .padding(.horizontal, Spacing.md)
        .padding(.top, Spacing.xxs)
    }

    private var toolbar: some View {
        GlassEffectContainer(spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                Button("返回书架", systemImage: "chevron.backward") { dismiss() }
                    .buttonStyle(ReaderToolStyle())
                Button("目录", systemImage: "list.bullet") { sheet = .contents }
                    .buttonStyle(ReaderToolStyle())
                Spacer(minLength: 0)
                HStack(spacing: Spacing.sm) {
                    Button("手写", systemImage: "pencil.tip.crop.circle") {
                        controls.view?.clearSelection()
                        markup.showsPalette = true
                        markup.isEditing = true
                    }
                    Button("搜索", systemImage: "magnifyingglass") {
                        sheet = .search
                    }
                    Button(speechActionLabel, systemImage: speechIcon) {
                        if speech.state == .idle {
                            if SpeechKeychain.load() == nil {
                                showsMissingKeyAlert = true
                            } else {
                                confirmsSpeechConsent = true
                            }
                        } else if let text = document.page(at: pageIndex)?.string {
                            speech.toggle(text: text, bookId: book.id)
                        }
                    }
                    .contextMenu {
                        Button("从头重读", systemImage: "backward.end.fill") {
                            guard let text = document.page(at: pageIndex)?.string else { return }
                            speech.stop()
                            speech.updateRate(Float(speechRate))
                            speech.voice = speechVoice
                            speech.start(text: text, bookId: book.id)
                        }
                        Button("停止朗读", systemImage: "stop.fill") {
                            speech.stop()
                        }
                    }
                    let saved = book.hasBookmark(at: pageIndex)
                    Button(saved ? "取消收藏" : "收藏当前页", systemImage: saved ? "bookmark.fill" : "bookmark") {
                        let previous = book.pdfBookmarks
                        book.toggleBookmark(at: pageIndex)
                        do { try modelContext.save() } catch {
                            // 只恢复数组还不够：SwiftData 的 change 集中仍挂着
                            // toggle 后的修改，后续任何 save 都可能把它写回。
                            // 与 PDFMarkup 的做法一致，不用全局 rollback（会丢弃
                            // 其他待保存编辑），恢复数组后再尝试保存清空 change 集。
                            book.pdfBookmarks = previous
                            try? modelContext.save()
                            saveFailed = true
                        }
                    }
                }
                .buttonStyle(PDFActionStyle())
                .padding(.horizontal, Spacing.xs)
                .glassEffect()
            }
            .labelStyle(.iconOnly)
            .font(.title3.weight(.medium))
        }
        .alert("朗读失败", isPresented: speechFailure) {
            if speechFailureNeedsSettings {
                Button("前往设置") {
                    AppRouter.shared.selectedTab = .settings
                    dismiss()
                }
            }
            Button("好", role: .cancel) {}
        } message: {
            if case .failed(let message) = speech.state { Text(message) }
        }
        .alert("还没有填写朗读 API Key", isPresented: $showsMissingKeyAlert) {
            Button("前往设置") {
                AppRouter.shared.selectedTab = .settings
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("朗读需要 Fish Audio API Key。前往「设置」填写并测试后，回到这本书再点朗读即可。")
        }
        .confirmationDialog("使用 Fish Audio 朗读", isPresented: $confirmsSpeechConsent, titleVisibility: .visible) {
            Button("同意并开始朗读") {
                if let text = document.page(at: pageIndex)?.string {
                    speech.updateRate(Float(speechRate))
                    speech.voice = speechVoice
                    speech.start(text: text, bookId: book.id)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前页文字会发送到 Fish Audio 进行语音合成。API Key 只保存在本机钥匙串。")
        }
    }

    private var speechIcon: String {
        switch speech.state {
        case .playing: "speaker.wave.2.fill"
        case .loading: "hourglass"
        case .paused: "speaker.slash"
        case .idle, .failed: "speaker.wave.2"
        }
    }

    /// 按钮标签随播放状态变化：未朗读时为「朗读当前页」，播放中/暂停时切换为对应操作。
    private var speechActionLabel: String {
        switch speech.state {
        case .playing: "暂停朗读"
        case .paused: "继续朗读"
        case .loading: "停止"
        case .idle, .failed: "朗读当前页"
        }
    }

    private var speechFailure: Binding<Bool> {
        Binding(
            get: { if case .failed = speech.state { true } else { false } },
            set: { if !$0 { if case .failed = speech.state { speech.state = .idle } } }
        )
    }

    private var speechFailureNeedsSettings: Bool {
        guard case .failed(let message) = speech.state else { return false }
        return message.contains("API Key") || message.contains("Key") || message.contains("tts:write") || message.contains("额度")
    }
}

private struct PDFActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.35)
    }
}

@MainActor private final class PDFControls {
    weak var view: ContinuousPDFView?
}

final class ContinuousPDFView: PDFView {
    func display(_ document: PDFDocument) {
        backgroundColor = .black
        displaysPageBreaks = true
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        pageShadowsEnabled = false
        pageBreakMargins = .init(top: Spacing.xxs, left: 0, bottom: Spacing.xxs, right: 0)
        autoScales = true
        self.document = document
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // PDFKit 内部会重建嵌套的滚动视图，递归处理避免内层滚动指示器出现在页面中间。
        hideScrollIndicators(in: self)
    }

    private func hideScrollIndicators(in view: UIView) {
        for subview in view.subviews {
            if let scroll = subview as? UIScrollView {
                scroll.showsHorizontalScrollIndicator = false
                scroll.showsVerticalScrollIndicator = false
                // 布局中重建的 scrollView 会重置手势，按当前标注模式重设单/双指滚动。
                // 手写覆盖层的 PKCanvasView 也是 UIScrollView，不属于 PDF 滚动面，保持其手势配置不变。
                if !(scroll is PKCanvasView) {
                    scroll.panGestureRecognizer.minimumNumberOfTouches = isInMarkupMode ? 2 : 1
                }
            }
            hideScrollIndicators(in: subview)
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let document: PDFDocument
    let book: Book
    let controls: PDFControls
    let markup: PDFMarkup
    let editing: Bool
    let showPalette: Bool
    let onTap: () -> Void
    let onPage: (Int) -> Void
    /// 打开时要跳转到的初始页码；nil 表示保持文档默认位置。
    let initialPage: Int?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ContinuousPDFView {
        let view = ContinuousPDFView()
        let coordinator = context.coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = coordinator
        view.addGestureRecognizer(tap)
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.changed(_:)),
                                               name: .PDFViewPageChanged, object: view)
        controls.view = view
        markup.attach(to: view, book: book)
        view.display(document)
        if let initialPage, let page = document.page(at: initialPage) {
            // 布局完成前 go(to:) 可能被重置，延到下一轮主线程再恢复页码。
            DispatchQueue.main.async { [weak view] in
                view?.go(to: page)
            }
        }
        return view
    }

    func updateUIView(_ view: ContinuousPDFView, context: Context) {
        let previous = context.coordinator.parent
        context.coordinator.parent = self
        view.isInMarkupMode = editing
        markup.setInteractionEnabled(editing)
        for case let scroll as UIScrollView in view.subviews {
            scroll.panGestureRecognizer.minimumNumberOfTouches = editing ? 2 : 1
        }
        if previous.showPalette != showPalette { markup.updatePalette(visible: showPalette) }
    }

    static func dismantleUIView(_ view: ContinuousPDFView, coordinator: Coordinator) {
        // 关闭阅读器/拆卸视图前立即持久化未落盘的笔迹。
        coordinator.parent.markup.flush()
        coordinator.parent.markup.updatePalette(visible: false)
        view.pageOverlayViewProvider = nil
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PDFPages
        init(_ parent: PDFPages) { self.parent = parent }

        @objc func tapped() {
            // 点按翻页/唤出工具时清除文字选择，避免页面上残留一条选择光标。
            parent.controls.view?.clearSelection()
            parent.onTap()
        }

        @objc func changed(_ notification: Notification) {
            guard let view = notification.object as? PDFView, let page = view.currentPage else { return }
            let index = parent.document.index(for: page)
            guard index < parent.document.pageCount else { return }
            // 翻页后清除可能残留的文字选择光标，避免页面上出现一条竖线。
            view.clearSelection()
            Task { @MainActor [weak self] in self?.parent.onPage(index) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
