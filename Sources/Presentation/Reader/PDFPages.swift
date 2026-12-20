import PDFKit
import SwiftUI

struct PDFPages: UIViewRepresentable {
    let document: PDFDocument
    let onTap: () -> Void
    let onPosition: (ReaderPosition) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .systemBackground
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.usePageViewController(true)
        view.autoScales = true
        let coordinator = context.coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = coordinator
        view.addGestureRecognizer(tap)
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.changed(_:)),
                                               name: .PDFViewPageChanged, object: view)
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) { context.coordinator.parent = self }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PDFPages
        init(_ parent: PDFPages) { self.parent = parent }

        @objc func tapped() { parent.onTap() }

        @objc func changed(_ notification: Notification) {
            guard let view = notification.object as? PDFView, let page = view.currentPage else { return }
            let index = parent.document.index(for: page)
            guard index < parent.document.pageCount else { return }
            let position = ReaderPosition.page(index + 1, total: parent.document.pageCount)
            Task { @MainActor [weak self] in self?.parent.onPosition(position) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
