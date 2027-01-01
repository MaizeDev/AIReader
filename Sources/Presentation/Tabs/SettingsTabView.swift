import SwiftUI

/// 设置页：配置 Fish Audio 朗读所需的 Scoped API Key。
struct SettingsTabView: View {
    @Environment(SpeechReader.self) private var speech
    @State private var keySettings = SpeechKeySettings()
    @State private var showsKey = false
    @State private var showsClearConfirmation = false
    @FocusState private var isKeyFieldFocused: Bool
    @AppStorage("speech.rate") private var speechRate = 1.0
    private var preference = SpeechVoicePreference()
    @State private var showsVoice = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    switch keySettings.configuration {
                    case .saved:
                        Label("已保存 API Key", systemImage: "key.fill")
                    case .debugDefault:
                        Label("使用本机 Debug 配置（未保存）", systemImage: "key")
                    case .missing:
                        Label("未配置 API Key", systemImage: "key.slash")
                    case .unavailable:
                        Label("暂时无法确认已保存配置", systemImage: "lock")
                    }
                    if showsKey {
                        TextField("sk-fish-…", text: $keySettings.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isKeyFieldFocused)
                            .accessibilityLabel("Fish Audio API Key")
                    } else {
                        SecureField("sk-fish-…", text: $keySettings.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isKeyFieldFocused)
                            .accessibilityLabel("Fish Audio API Key")
                    }
                    Button("保存并测试") {
                        isKeyFieldFocused = false
                        keySettings.saveAndTest()
                    }
                    .disabled(!keySettings.canSave)
                    if keySettings.canClear {
                        Button("清除 API Key", role: .destructive) {
                            isKeyFieldFocused = false
                            showsClearConfirmation = true
                        }
                    }
                } header: {
                    Text("Fish Audio API Key")
                } footer: {
                    Text("输入框是待保存的新 Key；未保存草稿不会用于试听或朗读，清空输入不会清除已有配置。试听和新的朗读会话使用已配置的 Key；已确认的朗读会话保留确认时的配置，成功清除才会停止。朗读时会把书籍文字发送到 Fish Audio 语音服务。建议使用仅含 tts:write 的 Scoped Key；密钥保存在本机钥匙串，不会写入代码或日志。")
                }

                Section {
                    switch keySettings.status {
                    case .idle:
                        Label("草稿尚未测试或保存", systemImage: "circle.dashed")
                            .foregroundStyle(.secondary)
                    case .testing:
                        HStack {
                            ProgressView()
                            Text("正在连接 Fish Audio…")
                        }
                    case .cleared:
                        Label("已清除 API Key", systemImage: "checkmark.circle")
                    case .saved(let detail):
                        Label(detail, systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Palette.accent)
                    case .failed(let detail):
                        Label {
                            Text(detail)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                } header: {
                    Text("连接与保存状态")
                } footer: {
                    Text("免费模型：s3-pro-free。生成音频后由 App 在本机播放，不保存原始书籍音频。")
                }

                Section {
                    HStack {
                        Text("语速")
                        Slider(value: $speechRate, in: 0.5...2.0, step: 0.1)
                            .accessibilityLabel("语速")
                            .accessibilityValue("\(String(format: "%.1f", speechRate)) 倍，\(rateDescription)")
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "%.1fx", speechRate))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(rateDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 44, alignment: .trailing)
                    }
                    Button {
                        isKeyFieldFocused = false
                        showsVoice = true
                    } label: {
                        LabeledContent("朗读音色") {
                            HStack {
                                Text(preference.selected.title)
                                Image(systemName: "chevron.right").font(.caption)
                            }
                        }
                    }
                    .accessibilityLabel("朗读音色").accessibilityValue(preference.selected.title)
                } header: {
                    Text("朗读")
                } footer: {
                    Text("语速在本机调整。点朗读音色可试听中文精选、搜索在线音色或填写自定义语音 ID。")
                }
            }
            .sheet(isPresented: $showsVoice) { SpeechVoicePicker() }
            .navigationTitle("设置")
            .toolbarTitleDisplayMode(.inlineLarge)
            .onAppear {
                keySettings.refreshConfiguration()
            }
            .alert("清除 API Key？", isPresented: $showsClearConfirmation) {
                Button("清除", role: .destructive) {
                    keySettings.clear()
                    if keySettings.status == .cleared { speech.stop() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将从本机钥匙串中移除已保存的 API Key，并停止当前朗读。")
            }
        }
        .tint(Palette.accent)
    }

    private var rateDescription: String {
        let rounded = (speechRate * 10).rounded() / 10
        if rounded < 0.9 { return "较慢" }
        if rounded > 1.1 { return "较快" }
        return "正常"
    }
}
