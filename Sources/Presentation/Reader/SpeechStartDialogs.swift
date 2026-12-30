import SwiftUI

/// 取消或点按弹窗外部仅丢弃请求。只有明确同意后才准备正文并启动合成。
struct SpeechStartDialogs: ViewModifier {
    @Binding var prompt: SpeechReader.Prompt?
    let scope: String
    let onConfirm: (SpeechReader.StartMode) -> Void
    @Environment(\.dismiss) private var dismiss

    private var mode: SpeechReader.StartMode? {
        if case .confirm(let mode) = prompt { return mode }
        return nil
    }

    var isConfirming: Binding<Bool> {
        Binding(get: { mode != nil }, set: { if !$0 { prompt = nil } })
    }

    func body(content: Content) -> some View {
        content
            .alert("还没有填写朗读 API Key", isPresented: Binding(
                get: { prompt == .missingKey },
                set: { if !$0 { prompt = nil } }
            )) {
                Button("前往设置") {
                    AppRouter.shared.selectedTab = .settings
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("朗读需要 Fish Audio API Key。前往「设置」填写并测试后，回到这本书再点朗读即可。")
            }
            .confirmationDialog("使用 Fish Audio 朗读", isPresented: isConfirming,
                                titleVisibility: .visible, presenting: mode) { mode in
                Button(mode == .restart ? "同意并从头重读" : "同意并开始朗读") { onConfirm(mode) }
                Button("取消", role: .cancel) {}
            } message: { _ in
                Text("\(scope)会发送到 Fish Audio 进行语音合成。API Key 只保存在本机钥匙串。")
            }
    }
}
