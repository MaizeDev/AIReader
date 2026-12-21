import PDFKit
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
    @State private var controls = PDFControls()
    @State private var sheet: Sheet?
    private enum Sheet: Int, Identifiable {
        case contents, search
        var id: Int { rawValue }
    }
    @State private var saveFailed = false
    @State private var pageIndex = 0

    var body: some View {
        PDFPages(document: document, controls: controls, onTap: { showsTools.toggle() }) { index in
            if pageIndex != index, !voiceOver { showsTools = false }
            pageIndex = index
        }
        .ignoresSafeArea(.container)
        .overlay(alignment: .topTrailing) {
            if showsTools {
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
                .transition(.opacity)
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
        .task(id: showsTools && !voiceOver && sheet == nil) {
            guard showsTools, !voiceOver, sheet == nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { showsTools = false }
        }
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
                    Button("搜索", systemImage: "magnifyingglass") {
                        sheet = .search
                    }
                    let saved = book.hasBookmark(at: pageIndex)
                    Button(saved ? "取消收藏" : "收藏当前页", systemImage: saved ? "bookmark.fill" : "bookmark") {
                        let previous = book.pdfBookmarks
                        book.toggleBookmark(at: pageIndex)
                        do { try modelContext.save() } catch {
                            book.pdfBookmarks = previous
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
}

private struct PDFActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

@MainActor private final class PDFControls {
    weak var view: ContinuousPDFView?
}

final class ContinuousPDFView: PDFView {
    func display(_ document: PDFDocument) {
        backgroundColor = .systemBackground
        displayMode = .singlePageContinuous
        displayDirection = .vertical
        pageShadowsEnabled = false
        pageBreakMargins = .init(top: Spacing.xxs, left: 0, bottom: Spacing.xxs, right: 0)
        autoScales = true
        self.document = document
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // PDFKit owns the scrolling surface and can replace it during layout.
        for case let scroll as UIScrollView in subviews {
            scroll.showsHorizontalScrollIndicator = false
            scroll.showsVerticalScrollIndicator = false
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let document: PDFDocument
    let controls: PDFControls
    let onTap: () -> Void
    let onPage: (Int) -> Void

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
        view.display(document)
        return view
    }

    func updateUIView(_ view: ContinuousPDFView, context: Context) { context.coordinator.parent = self }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PDFPages
        init(_ parent: PDFPages) { self.parent = parent }

        @objc func tapped() { parent.onTap() }

        @objc func changed(_ notification: Notification) {
            guard let view = notification.object as? PDFView, let page = view.currentPage else { return }
            let index = parent.document.index(for: page)
            guard index < parent.document.pageCount else { return }
            Task { @MainActor [weak self] in self?.parent.onPage(index) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
