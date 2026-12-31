import SwiftUI

extension SpeechReader {
    /// 名称说明激活按钮的结果，状态单独播报，尤其在准备中点按会停止。
    func actionLabel(forPage: Bool) -> String {
        switch state {
        case .idle, .failed: forPage ? "朗读当前页" : "朗读本书"
        case .loading: "停止朗读"
        case .playing: "暂停朗读"
        case .paused: "继续朗读"
        }
    }

    var accessibilityStatus: String {
        let status: String
        switch state {
        case .idle: return ""
        case .failed: return "朗读失败"
        case .loading: status = "正在准备朗读"
        case .playing: status = "正在朗读"
        case .paused: status = "已暂停"
        }
        guard totalSegments > 1 else { return status }
        return "\(status)，第 \(currentSegment + 1) 段，共 \(totalSegments) 段"
    }
}

/// 取消或点按弹窗外部仅丢弃请求。只有明确同意后才准备正文并启动合成。
struct SpeechStartDialogs: ViewModifier {
    let speech: SpeechReader
    @Binding var prompt: SpeechReader.Prompt?
    let source: SpeechSource
    var inReader = true
    let onConfirm: (SpeechReader.StartMode) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var showSettingsAfterExit = false

    private var mode: SpeechReader.StartMode? {
        if case .confirm(let mode) = prompt { return mode }
        return nil
    }

    var isConfirming: Binding<Bool> {
        Binding(get: { mode != nil }, set: { if !$0 { prompt = nil } })
    }

    private var retryMessage: String? {
        guard mode == .resumeProgress, case .failed(let message) = speech.state(for: source) else { return nil }
        return message
    }

    private var consentMessage: String {
        let replacement = speech.isActive && speech.source?.matches(source) == false ? "确认后将停止当前朗读。" : ""
        let failure = retryMessage.map { $0 + "\n\n" } ?? ""
        return failure + replacement + "\(source.scope)会发送到 Fish Audio 进行语音合成。返回书架或切换标签后仍会继续，直到停止或读完。在设置中保存的 API Key 仅存于本机钥匙串。"
    }

    private func goToSettings() {
        guard inReader else { AppRouter.shared.selectedTab = .settings; return }
        // 保持阅读器所在 Tab 可见，等导航栈完成返回后再切换，避免中断封面缩放转场。
        showSettingsAfterExit = true
        dismiss()
    }

    func body(content: Content) -> some View {
        content
            .alert("还没有填写朗读 API Key", isPresented: Binding(
                get: { prompt == .missingKey },
                set: { if !$0 { prompt = nil } }
            )) {
                Button("前往设置", action: goToSettings)
                Button("取消", role: .cancel) {}
            } message: {
                Text("朗读需要 Fish Audio API Key。前往「设置」填写并测试后，回到这本书再点朗读即可。")
            }
            .confirmationDialog("使用 Fish Audio 朗读", isPresented: isConfirming,
                                titleVisibility: .visible, presenting: mode) { mode in
                if retryMessage != nil, speech.failureNeedsSettings {
                    Button("前往设置", action: goToSettings)
                }
                Button(mode == .restart ? "同意并从头重读" : (retryMessage == nil ? "同意并开始朗读" : "同意并重试")) {
                    onConfirm(mode)
                }
                Button("取消", role: .cancel) {}
            } message: { _ in
                Text(consentMessage)
            }
            .onDisappear {
                guard showSettingsAfterExit else { return }
                showSettingsAfterExit = false
                AppRouter.shared.selectedTab = .settings
            }
    }
}
