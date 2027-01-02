import PDFKit
import PencilKit
import SwiftData
import SwiftUI

@MainActor @Observable
final class PDFMarkup: NSObject, @MainActor PDFPageOverlayViewProvider, PKCanvasViewDelegate {
    /// 只保存值数据，不延长阅读器、画布或 SwiftData 模型的生命周期。
    /// 这是当前进程的失败恢复入口，不能替代磁盘保存。
    @MainActor final class RecoveryStore {
        static let shared = RecoveryStore()
        fileprivate var drafts: [UUID: RecoveryDraft] = [:]
    }

    fileprivate struct RecoveryPage {
        let savedData: Data?
        let drawingData: Data?
    }

    fileprivate struct RecoveryDraft {
        let modelID: PersistentIdentifier
        let importedAt: Date
        let pages: [Int: RecoveryPage]
    }

    private struct Edit {
        let page: Int
        let before: PKDrawing
        let after: PKDrawing
    }

    /// 某页自最近一次成功保存以来的回滚快照：
    /// 记录该页当时的笔迹模型与数据，保存失败时把整页恢复到该状态。
    private struct PendingPage {
        let index: Int
        let existingInk: PDFInk?
        let previousData: Data?
    }

    @ObservationIgnored private var overlays: [Int: PDFInkOverlay] = [:]
    @ObservationIgnored private var book: Book?
    @ObservationIgnored private let recoveryStore: RecoveryStore
    private var recoveryPages: [Int: RecoveryPage] = [:]
    var hasRecovery: Bool { !recoveryPages.isEmpty }
    @ObservationIgnored var saveContext: ((ModelContext) throws -> Void)?
    private var undoStack: [Edit] = []
    private var redoStack: [Edit] = []
    /// 撤销栈末尾尚未落盘的手写操作数，不含正在尝试的撤销或重做。
    @ObservationIgnored private var pendingEditCount = 0
    /// 防抖任务：连续书写时取消并重排，停笔约 0.6 秒后统一持久化。
    @ObservationIgnored private var pendingSaveTask: Task<Void, Never>?
    /// 有未保存内存变更的页面，保存失败时按页恢复到最近一次成功保存的状态。
    @ObservationIgnored private var pendingPages: [Int: PendingPage] = [:]
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var saveFailed = false
    var isEditing = false
    var showsPalette = true

    init(recoveryStore: RecoveryStore = .shared) {
        self.recoveryStore = recoveryStore
        super.init()
    }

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

    /// 仅手写模式允许页面覆盖层接收触摸。
    /// 浏览模式下触摸必须穿透到 PDFView 自身，否则单指滑动会被 PKCanvasView 当成书写。
    func setInteractionEnabled(_ enabled: Bool) {
        for overlay in overlays.values {
            overlay.isUserInteractionEnabled = enabled
            if !enabled, overlay.canvas.isFirstResponder { overlay.canvas.resignFirstResponder() }
        }
    }

    private func focusCanvasIfNeeded() {
        guard isEditing, showsPalette, !overlays.values.contains(where: { $0.canvas.isFirstResponder }) else { return }
        overlays.values.first { $0.window != nil }?.canvas.becomeFirstResponder()
    }

    func attach(to view: PDFView, book: Book) {
        self.book = book
        if let draft = recoveryStore.drafts[book.id] {
            // 删书后重新导入、跨存储或相同 UUID 的新记录均不能继承旧笔迹。
            if book.modelContext != nil, !book.isDeleted,
               draft.modelID == book.persistentModelID, draft.importedAt == book.importedAt {
                recoveryPages = draft.pages.filter { index, page in
                    Self.sameDrawing(book.pdfInk.first { $0.pageIndex == index }?.data, page.savedData)
                }
                redoStack = recoveryPages.keys.sorted().reversed().compactMap { index in
                    guard let page = recoveryPages[index],
                          let before = Self.drawing(from: page.savedData),
                          let after = Self.drawing(from: page.drawingData) else { return nil }
                    return Edit(page: index, before: before, after: after)
                }
                saveFailed = hasRecovery
            }
            updateRecoveryStore()
        }
        view.pageOverlayViewProvider = self
    }

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        guard let document = page.document else { return nil }
        let index = document.index(for: page)
        // 同页覆盖层若先重建再退场，新画布也要继承旧画布尚未回调的末笔。
        if let previous = overlays[index] { canvasViewDrawingDidChange(previous.canvas) }
        let overlay = PDFInkOverlay(page: page, index: index)
        overlay.isUserInteractionEnabled = isEditing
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
        flush()
        if overlays[overlay.index] === overlay { overlays[overlay.index] = nil }
        focusCanvasIfNeeded()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard let overlay = canvasView.superview as? PDFInkOverlay, overlays[overlay.index] === overlay else { return }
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
        // 未保存批次必须完整保留，失败回滚后才能从真实持久基线逐笔重做。
        // 成功保存后再裁剪历史，避免容量上限截断同页或跨页的恢复链。
        pendingEditCount += 1
        redoStack.removeAll()
        // 当前页开始新的编辑分支；其他页的失败草稿仍可独立重试。
        recoveryPages[index] = nil
        updateRecoveryStore()
        // 内存里逐笔记录（undoStack），SwiftData 保存延迟到停笔后，避免连续书写反复落盘。
        scheduleDebouncedSave()
    }

    func undo() {
        capturePendingDrawings()
        guard let edit = undoStack.last, store(edit.before, at: edit.page) else { return }
        // 撤销立即写盘：已落盘的操作在保存失败时仍可撤销。
        guard save() else { return }
        recoveryPages[edit.page] = nil
        updateRecoveryStore()
        redoStack.append(undoStack.removeLast())
        overlays[edit.page]?.setDrawing(edit.before)
    }

    func redo() {
        capturePendingDrawings()
        guard let edit = redoStack.last, store(edit.after, at: edit.page) else { return }
        // 重做立即写盘：保存失败则整页回滚并留在重做栈，不进入撤销。
        guard save(preservingRecovery: true) else { return }
        undoStack.append(redoStack.removeLast())
        trimUndoHistory()
        overlays[edit.page]?.setDrawing(edit.after)
    }

    private func trimUndoHistory() {
        if undoStack.count > 50 { undoStack.removeFirst(undoStack.count - 50) }
    }

    /// 退出手写模式并立即落盘（不等防抖窗口）。
    func endEditing() {
        isEditing = false
        flush()
    }

    /// 立即持久化所有待保存笔迹并取消防抖任务。
    /// 退出手写（endEditing）、页面 overlay 即将消失和阅读器拆卸时调用。
    @discardableResult
    func flush() -> Bool {
        capturePendingDrawings()
        return save()
    }

    /// 明确退出先保存；失败时由调用者留在阅读器，交互式返回则由 flush 兜底。
    func prepareToClose() -> Bool {
        capturePendingDrawings()
        return hasRecovery ? retryRecovery() : save()
    }

    /// 将失败批次的最终页面状态一起重试，不要求逐笔点重做。
    @discardableResult
    func retryRecovery() -> Bool {
        capturePendingDrawings()
        guard hasRecovery else { return save() }
        var edits: [Edit] = []
        for index in recoveryPages.keys.sorted() {
            guard let page = recoveryPages[index],
                  let before = Self.drawing(from: ink(at: index)?.data),
                  let after = Self.drawing(from: page.drawingData),
                  store(after, at: index) else {
                saveFailed = true
                return false
            }
            edits.append(Edit(page: index, before: before, after: after))
        }
        guard save(preservingRecovery: true) else { return false }
        for edit in edits { overlays[edit.page]?.setDrawing(edit.after) }
        undoStack.append(contentsOf: edits)
        redoStack.removeAll()
        trimUndoHistory()
        return true
    }

    private static func drawing(from data: Data?) -> PKDrawing? {
        guard let data else { return PKDrawing() }
        return try? PKDrawing(data: data)
    }

    private static func sameDrawing(_ first: Data?, _ second: Data?) -> Bool {
        if first == second { return true }
        guard let first = drawing(from: first), let second = drawing(from: second) else { return false }
        if first.strokes.isEmpty && second.strokes.isEmpty { return true }
        return first == second
    }

    private func updateRecoveryStore() {
        guard let book else { return }
        guard book.modelContext != nil, !book.isDeleted, hasRecovery else {
            recoveryStore.drafts[book.id] = nil
            return
        }
        recoveryStore.drafts[book.id] = RecoveryDraft(modelID: book.persistentModelID,
                                                    importedAt: book.importedAt, pages: recoveryPages)
    }

    private func capturePendingDrawings() {
        // 撤销、重做、换页或退出都可能早于最后一次回调，先按实际画布补齐历史。
        for overlay in overlays.values { canvasViewDrawingDidChange(overlay.canvas) }
    }

    private func ink(at index: Int) -> PDFInk? {
        book?.pdfInk.first { $0.pageIndex == index }
    }

    /// 把 drawing 写入内存模型与 SwiftData 上下文（不落盘），并登记该页回滚快照。
    /// 返回 false 表示 book/modelContext 不可用，未做任何变更。
    private func store(_ drawing: PKDrawing, at index: Int) -> Bool {
        guard let book, !book.isDeleted, let context = book.modelContext else { return false }
        if pendingPages[index] == nil {
            let existingInk = ink(at: index)
            pendingPages[index] = PendingPage(index: index, existingInk: existingInk, previousData: existingInk?.data)
        }
        if drawing.strokes.isEmpty {
            if let existingInk = ink(at: index) {
                context.delete(existingInk)
                book.pdfInk.removeAll { $0 === existingInk }
            }
        } else if let existingInk = ink(at: index) {
            existingInk.data = drawing.dataRepresentation()
        } else {
            book.pdfInk.append(PDFInk(pageIndex: index, data: drawing.dataRepresentation()))
        }
        return true
    }

    /// 持久化全部待保存变更；成功后清空回滚快照。
    /// 失败时把每个待保存页面恢复到最近一次成功保存的状态（含画布），并置 saveFailed。
    private func save(preservingRecovery: Bool = false) -> Bool {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        guard let book, !book.isDeleted, let context = book.modelContext else {
            // 上下文不可用（书籍记录已被移除）时不能静默丢弃未保存的笔迹。
            saveFailed = true
            updateRecoveryStore()
            return false
        }
        do {
            if let saveContext {
                try saveContext(context)
            } else {
                try context.save()
            }
            pendingEditCount = 0
            trimUndoHistory()
            pendingPages.removeAll()
            for (index, page) in recoveryPages {
                let savedData = ink(at: index)?.data
                if Self.sameDrawing(savedData, page.drawingData) {
                    recoveryPages[index] = nil
                } else {
                    recoveryPages[index] = RecoveryPage(savedData: savedData, drawingData: page.drawingData)
                }
            }
            updateRecoveryStore()
            if !hasRecovery { saveFailed = false }
            return true
        } catch {
            // 必须在回滚前复制目标页，之后即使 PDFMarkup 被释放也能重新恢复。
            for pending in pendingPages.values {
                if !preservingRecovery || recoveryPages[pending.index] == nil {
                    recoveryPages[pending.index] = RecoveryPage(savedData: pending.previousData,
                                                              drawingData: ink(at: pending.index)?.data)
                }
            }
            rollbackPendingPages()
            // 画布已回到上次保存状态，未落盘的笔画只能按原顺序重做，不能再撤销。
            redoStack.append(contentsOf: undoStack.suffix(pendingEditCount).reversed())
            undoStack.removeLast(pendingEditCount)
            pendingEditCount = 0
            saveFailed = true
            updateRecoveryStore()
            return false
        }
    }

    /// 保存失败后按页恢复内存模型与画布到最近一次成功保存的状态。
    private func rollbackPendingPages() {
        guard let book, let context = book.modelContext else {
            pendingPages.removeAll()
            return
        }
        for pending in pendingPages.values {
            let currentInk = ink(at: pending.index)
            if let originalInk = pending.existingInk {
                if currentInk === originalInk {
                    if let previousData = pending.previousData {
                        originalInk.data = previousData
                    }
                } else {
                    // 原模型已被删除或被替换：移除现存的，用新模型恢复原数据。
                    // 挂起的 ModelContext.delete 无法靠还原字段取消，只能重建。
                    if let currentInk {
                        book.pdfInk.removeAll { $0 === currentInk }
                        context.delete(currentInk)
                    }
                    if let previousData = pending.previousData {
                        let restoredInk = PDFInk(pageIndex: pending.index, data: previousData)
                        context.insert(restoredInk)
                        book.pdfInk.append(restoredInk)
                    }
                }
            } else if let currentInk {
                // 最近一次保存时该页无笔迹：移除本次新增的。
                book.pdfInk.removeAll { $0 === currentInk }
                context.delete(currentInk)
            }
            // 画布与 lastDrawing 一并恢复，后续笔画差异计算不受失败影响。
            if let previousData = pending.previousData, let drawing = try? PKDrawing(data: previousData) {
                overlays[pending.index]?.setDrawing(drawing)
            } else {
                overlays[pending.index]?.setDrawing(PKDrawing())
            }
        }
        pendingPages.removeAll()
    }

    /// 停笔约 0.6 秒后再持久化；连续书写时取消并重排任务。
    private func scheduleDebouncedSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            _ = self?.save()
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
