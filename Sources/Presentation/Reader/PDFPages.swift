import PDFKit
import SwiftUI

struct PDFReader: View {
    let document: PDFDocument

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var showsTools = true
    @State private var pageIndex = 0

    var body: some View {
        PDFPages(document: document, onTap: { showsTools.toggle() }) { index in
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
        .task(id: showsTools && !voiceOver) {
            guard showsTools, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { showsTools = false }
        }
    }

    private var toolbar: some View {
        GlassEffectContainer(spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                Button("返回书架", systemImage: "chevron.backward") { dismiss() }
                    .buttonStyle(ReaderToolStyle())
                Spacer(minLength: 0)
            }
            .labelStyle(.iconOnly)
            .font(.title3.weight(.medium))
        }
    }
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
