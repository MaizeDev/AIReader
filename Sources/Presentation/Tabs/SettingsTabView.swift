import Security
import SwiftUI

/// 设置页：配置 Fish Audio 朗读所需的 Scoped API Key。
struct SettingsTabView: View {
    @State private var apiKey = ""
    @State private var status: Status = .idle
    @State private var showsKey = false
    @State private var showsClearConfirmation = false
    @FocusState private var isKeyFieldFocused: Bool
    @AppStorage("speech.rate") private var speechRate = 1.0
    @AppStorage("speech.voice") private var speechVoice = FishAudioClient.defaultVoiceID

    private enum Status: Equatable {
        case idle
        case testing
        case valid(String)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if showsKey {
                        TextField("sk-fish-…", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isKeyFieldFocused)
                            .accessibilityLabel("Fish Audio API Key")
                    } else {
                        SecureField("sk-fish-…", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isKeyFieldFocused)
                            .accessibilityLabel("Fish Audio API Key")
                    }
                    Button("保存并测试") { saveAndTest() }
                        .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || status == .testing)
                    if !apiKey.isEmpty {
                        Button("清除 API Key", role: .destructive) {
                            isKeyFieldFocused = false
                            showsClearConfirmation = true
                        }
                    }
                } header: {
                    Text("Fish Audio API Key")
                } footer: {
                    Text("朗读时会把书籍文字发送到 Fish Audio 语音服务。建议使用仅含 tts:write 的 Scoped Key；密钥保存在本机钥匙串，不会写入代码或日志。")
                }

                Section {
                    switch status {
                    case .idle:
                        Label("未测试", systemImage: "circle.dashed")
                            .foregroundStyle(.secondary)
                    case .testing:
                        HStack {
                            ProgressView()
                            Text("正在连接 Fish Audio…")
                        }
                    case .valid(let detail):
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
                    Text("连接状态")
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
                } header: {
                    Text("朗读")
                } footer: {
                    Text("语速在本机播放时调整，不改变 Fish Audio 服务端生成，也不影响免费模型额度。自定义语音 ID 为空时使用默认声音。")
                }

                Section {
                    TextField("语音 ID（留空使用默认）", text: $speechVoice)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if speechVoice != FishAudioClient.defaultVoiceID {
                        Button("恢复默认语音") {
                            speechVoice = FishAudioClient.defaultVoiceID
                        }
                    }
                } header: {
                    Text("语音")
                } footer: {
                    Text("可在 Fish Audio 官网或设置页查找想要的语音模型 ID，填入后下次朗读立即生效。")
                }
            }
            .navigationTitle("设置")
            .toolbarTitleDisplayMode(.inlineLarge)
            .onAppear {
                if apiKey.isEmpty, let stored = SpeechKeychain.load() {
                    apiKey = stored
                }
            }
            .alert("清除 API Key？", isPresented: $showsClearConfirmation) {
                Button("清除", role: .destructive) {
                    apiKey = ""
                    SpeechKeychain.delete()
                    status = .idle
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将从本机钥匙串中移除已保存的 API Key。")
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

    private func saveAndTest() {
        isKeyFieldFocused = false
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        status = .testing
        Task {
            do {
                let info = try await FishAudioClient().inspectKey(trimmed)
                SpeechKeychain.save(trimmed)
                let type = info.keyType == "scoped" ? "Scoped（仅限当前范围）" : "Classic（完整权限）"
                let permission = info.canSynthesize ? "可朗读" : "缺少 tts:write"
                status = .valid("\(type) Key · \(permission)")
            } catch {
                status = .failed("\(error.localizedDescription)（验证失败，未保存该 Key）")
            }
        }
    }
}
