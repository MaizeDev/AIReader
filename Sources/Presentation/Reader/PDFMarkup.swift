import PDFKit
import PencilKit
import SwiftData
import SwiftUI

@MainActor @Observable
final class PDFMarkup: NSObject, @MainActor PDFPageOverlayViewProvider, PKCanvasViewDelegate {
    private struct Edit {
        let page: Int
        let before: PKDrawing
        let after: PKDrawing
    }

    @ObservationIgnored private var overlays: [Int: PDFInkOverlay] = [:]
    @ObservationIgnored private var book: Book?
    @ObservationIgnored var saveContext: ((ModelContext) throws -> Void)?
    private var undoStack: [Edit] = []
    private var redoStack: [Edit] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var saveFailed = false
    var isEditing = false
    var showsPalette = true
    @ObservationIgnored private lazy var picker: PKToolPicker = {
        let picker = PKToolPicker()
        picker.showsDrawingPolicyControls = false
        picker.colorUserInterfaceStyle = .light
        return picker
    }()

    func updatePalette(visible: Bool) {
        for overlay in overlays.values {
            let canvas = overlay.canvas
            picker.setVisible(visible, forFirstResponder: canvas)
            if !visible, canvas.isFirstResponder { canvas.resignFirstResponder() }
        }
        if visible { focusCanvasIfNeeded() }
    }

    private func focusCanvasIfNeeded() {
        guard isEditing, showsPalette, !overlays.values.contains(where: { $0.canvas.isFirstResponder }) else { return }
        overlays.values.first { $0.window != nil }?.canvas.becomeFirstResponder()
    }

    func attach(to view: PDFView, book: Book) {
        self.book = book
        view.pageOverlayViewProvider = self
    }

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        guard let document = page.document else { return nil }
        let index = document.index(for: page)
        let overlay = PDFInkOverlay(page: page, index: index)
        if let data = ink(at: index)?.data, let drawing = try? PKDrawing(data: data) {
            overlay.setDrawing(drawing)
        }
        picker.addObserver(overlay.canvas)
        picker.setVisible(isEditing && showsPalette, forFirstResponder: overlay.canvas)
        overlay.onDisplay = { [weak self] in self?.focusCanvasIfNeeded() }
        overlay.canvas.delegate = self
        overlays[index] = overlay
        return overlay
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        guard let overlay = overlayView as? PDFInkOverlay else { return }
        overlay.onDisplay = nil
        overlay.canvas.delegate = nil
        picker.setVisible(false, forFirstResponder: overlay.canvas)
        picker.removeObserver(overlay.canvas)
        overlay.canvas.resignFirstResponder()
        if overlays[overlay.index] === overlay { overlays[overlay.index] = nil }
        focusCanvasIfNeeded()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard let overlay = canvasView.superview as? PDFInkOverlay else { return }
        let index = overlay.index
        let before = overlay.lastDrawing
        let after = canvasView.drawing
        guard !(before.strokes.isEmpty && after.strokes.isEmpty), before != after else { return }
        guard store(after, at: index) else {
            overlay.setDrawing(before)
            return
        }
        overlay.lastDrawing = after
        undoStack.append(Edit(page: index, before: before, after: after))
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        guard let edit = undoStack.last, store(edit.before, at: edit.page) else { return }
        redoStack.append(undoStack.removeLast())
        overlays[edit.page]?.setDrawing(edit.before)
    }

    func redo() {
        guard let edit = redoStack.last, store(edit.after, at: edit.page) else { return }
        undoStack.append(redoStack.removeLast())
        overlays[edit.page]?.setDrawing(edit.after)
    }

    private func ink(at index: Int) -> PDFInk? {
        book?.pdfInk.first { $0.pageIndex == index }
    }

    private func store(_ drawing: PKDrawing, at index: Int) -> Bool {
        guard let book, let context = book.modelContext else { return false }
        let existingInk = ink(at: index)
        let previousData = existingInk?.data
        var insertedInk: PDFInk?
        if drawing.strokes.isEmpty {
            if let existingInk {
                context.delete(existingInk)
                book.pdfInk.removeAll { $0 === existingInk }
            }
        } else if let existingInk {
            existingInk.data = drawing.dataRepresentation()
        } else {
            let newInk = PDFInk(pageIndex: index, data: drawing.dataRepresentation())
            insertedInk = newInk
            book.pdfInk.append(newInk)
        }
        do {
            if let saveContext {
                try saveContext(context)
            } else {
                try context.save()
            }
            return true
        } catch {
            // Revert only this page's mutation. A context-wide rollback could discard
            // unrelated unsaved edits owned by the reader or another screen.
            if let existingInk {
                if drawing.strokes.isEmpty, let previousData {
                    // A pending ModelContext.delete cannot be safely cancelled by
                    // restoring fields on the same model. Replace it with a fresh
                    // model so a later context save preserves the original drawing.
                    book.pdfInk.removeAll { $0 === existingInk }
                    let restoredInk = PDFInk(pageIndex: index, data: previousData)
                    context.insert(restoredInk)
                    book.pdfInk.append(restoredInk)
                } else if let previousData {
                    existingInk.data = previousData
                }
            }
            if let insertedInk {
                book.pdfInk.removeAll { $0 === insertedInk }
                context.delete(insertedInk)
            }
            saveFailed = true
            return false
        }
    }
}

// Keep strokes in page units, independent of the screen, zoom and scroll offset.
final class PDFInkOverlay: UIView {
    let canvas = PKCanvasView()
    let index: Int
    var lastDrawing = PKDrawing()
    var onDisplay: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onDisplay?() }
    }

    func setDrawing(_ drawing: PKDrawing) {
        lastDrawing = drawing
        canvas.drawing = drawing
    }

    init(page: PDFPage, index: Int) {
        self.index = index
        super.init(frame: .zero)
        let size = page.bounds(for: .cropBox).size
        canvas.bounds.size = page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
        canvas.contentSize = canvas.bounds.size
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.isScrollEnabled = false
        canvas.overrideUserInterfaceStyle = .light
        addSubview(canvas)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard canvas.bounds.width > 0, canvas.bounds.height > 0, !bounds.isEmpty else { return }
        canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CGAffineTransform(scaleX: bounds.width / canvas.bounds.width,
                                             y: bounds.height / canvas.bounds.height)
    }
}
