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
    @Bindable private var markup: PDFMarkup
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
    @Environment(SpeechReader.self) private var speech
    private var speechSource: SpeechSource { SpeechSource(book: book, pageIndex: pageIndex) }
    @State private var requestedPage: Int?

    init(document: PDFDocument, book: Book, markup: PDFMarkup) {
        self.document = document
        self.book = book
        self.markup = markup
        if let saved = ReadingProgress.load(for: book.id)?.page,
           saved >= 0, saved < document.pageCount {
            self.initialPage = saved
            _pageIndex = State(initialValue: saved)
        } else {
            self.initialPage = nil
        }
    }
    @State private var speechPrompt: SpeechReader.Prompt?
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
            } else if showsTools || voiceOver {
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
                PDFSearchSheet(url: document.documentURL, pageCount: document.pageCount) {
                    [weak view = controls.view, reduceMotion, voiceOver, tools = $showsTools] match in
                    guard view?.select(match, animate: !reduceMotion) == true else { return }
                    if !voiceOver { tools.wrappedValue = false }
                }
            }
        }
        .alert("无法保存收藏", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        }
        .alert("无法保存笔迹", isPresented: $markup.saveFailed) {
            Button("重试保存") { markup.retryRecovery() }
            Button("留在阅读器", role: .cancel) {}
        } message: {
            Text("尚未保存的笔迹可在本次 App 运行期间重试恢复。请保存成功后再退出；关闭 App 可能丢失这些笔迹。")
        }
        .modifier(SpeechStartDialogs(speech: speech, prompt: $speechPrompt, source: speechSource) { mode in
            guard requestedPage == pageIndex else { return }
            let text = document.page(at: pageIndex)?.string ?? ""
            speech.startAfterConsent(mode, text: text, source: speechSource, voice: speechVoice)
        })
        .onChange(of: pageIndex) { speechPrompt = nil }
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
                if markup.hasRecovery {
                    Button("重试保存笔迹", systemImage: "arrow.clockwise") { markup.retryRecovery() }
                        .buttonStyle(ReaderToolStyle())
                }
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
                Button("返回书架", systemImage: "chevron.backward") {
                    if markup.prepareToClose() { dismiss() }
                }
                    .buttonStyle(ReaderToolStyle())
                Button("目录", systemImage: "list.bullet") { sheet = .contents }
                    .buttonStyle(ReaderToolStyle())
                Spacer(minLength: 0)
                if markup.hasRecovery {
                    Button("重试保存笔迹", systemImage: "arrow.clockwise") { markup.retryRecovery() }
                        .buttonStyle(ReaderToolStyle())
                }
                HStack(spacing: Spacing.sm) {
                    Button("手写", systemImage: "pencil.tip.crop.circle") {
                        controls.view?.clearSelection()
                        markup.showsPalette = true
                        markup.isEditing = true
                    }
                    Button("搜索", systemImage: "magnifyingglass") {
                        sheet = .search
                    }
                    if speech.source?.matches(speechSource) != true {
                        Button("朗读当前页", systemImage: "speaker.wave.2") {
                            requestSpeech(.resumeProgress)
                        }
                        .contextMenu {
                            Button("从头重读", systemImage: "backward.end.fill") {
                                requestSpeech(.restart)
                            }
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
    }

    private func requestSpeech(_ mode: SpeechReader.StartMode) {
        requestedPage = pageIndex
        speechPrompt = speech.request(mode, for: speechSource)
    }
}

private struct PDFActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.35)
    }
}

@MainActor private final class PDFControls {
    weak var view: ContinuousPDFView?
}

final class ContinuousPDFView: PDFView {
    func select(_ match: PDFMatch, animate: Bool) -> Bool {
        guard let page = document?.page(at: match.page),
              let selection = page.selection(for: match.range) else { return false }
        // 先完成跳页及其页变更清理，再显示命中选区。
        go(to: selection)
        setCurrentSelection(selection, animate: animate)
        return true
    }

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
        // 交互式返回等无法阻止的拆卸仍须捕获末笔；失败草稿由进程内恢复存储持有。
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
