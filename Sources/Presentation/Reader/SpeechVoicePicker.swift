import SwiftUI

/// 保留旧版 ID 键，在线名称只在匹配同一 ID 时使用。
struct SpeechVoicePreference: DynamicProperty {
    @AppStorage("speech.voice") private var id = FishAudioClient.defaultVoiceID
    @AppStorage("speech.voice.online") private var online = Data()

    init(store: UserDefaults? = nil) {
        _id = AppStorage(wrappedValue: FishAudioClient.defaultVoiceID, "speech.voice", store: store)
        _online = AppStorage(wrappedValue: Data(), "speech.voice.online", store: store)
    }

    var selected: FishVoice { Self.resolve(id: id, online: online) }

    static func resolve(id: String, online: Data = Data()) -> FishVoice {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .defaultVoice }
        if let voice = FishVoice.builtIn(id: trimmed) { return voice }
        if let saved = try? JSONDecoder().decode(FishVoice.self, from: online), saved.id == trimmed { return saved }
        return FishVoice(id: trimmed, title: "自定义音色", languages: [], traits: [])
    }

    func save(_ voice: FishVoice) {
        online = FishVoice.builtIn(id: voice.id) == nil ? (try? JSONEncoder().encode(voice)) ?? Data() : Data()
        id = voice.id
    }
}

struct SpeechVoicePicker: View {
    private enum Tab: String, CaseIterable { case featured = "精选", online = "在线", custom = "高级" }
    @Environment(SpeechReader.self) private var speech
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    private var preference = SpeechVoicePreference()
    @State private var tab = Tab.featured
    @State private var search = FishVoiceSearch()
    @State private var draft = ""
    @State private var previewRequest: FishVoice?
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("音色来源", selection: $tab) {
                        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("已选：\(preference.selected.title)").font(.subheadline.bold())
                        if speech.isActive {
                            Text("已生成的本段保留原声。合成中换声会重新发送已授权的当前段。")
                        } else {
                            Text("点音色名称选用，点试听可先听一段示例。")
                        }
                    }
                }
                switch tab {
                case .featured:
                    Section("中文精选") { ForEach(FishVoice.featured) { row($0) } }
                    Section("默认音色") { row(.defaultVoice) }
                    Section("英语音色") { row(.sarah) }
                case .online: online
                case .custom: custom
                }
                Section {
                    Text("仅使用你有权使用的音色。平台授权标记不代表可任意商用。试听不会更改已选音色。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("朗读音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) { previewStatus }
            .alert("发送短句试听？", isPresented: Binding(get: { previewRequest != nil }, set: {
                if !$0 { previewRequest = nil }
            }), presenting: previewRequest) { voice in
                Button("确认试听") { speech.previewAfterConsent(voice) }
                Button("取消", role: .cancel) {}
            } message: { voice in
                Text("使用「\(voice.title)」和免费模型 s3-pro-free，凭已配置的 API Key 将音色 ID 和以下固定短句发送至 Fish Audio。试听不发送书籍，不切换到付费模型。\n\n「\(SpeechVoicePreview.sample)」\n\n试听将暂停朗读，结束后请手动继续。")
            }
        }
        .tint(Palette.accent)
        .onAppear { draft = preference.selected.id == FishAudioClient.defaultVoiceID ? "" : preference.selected.id }
        .onChange(of: tab) { reset() }
        .onChange(of: phase) { if phase == .background { reset() } }
        .onDisappear { reset() }
    }

    private func reset() {
        editing = false
        speech.preview.stop()
        search.reset()
    }

    @ViewBuilder private var online: some View {
        Section {
            TextField("音色名称（留空浏览热门）", text: $search.query)
                .focused($editing).autocorrectionDisabled().submitLabel(.search)
                .onSubmit(startSearch)
            Toggle("仅看中文", isOn: $search.chineseOnly)
            Button("搜索音色", systemImage: "magnifyingglass", action: startSearch)
                .disabled(search.loading)
        } footer: {
            Text("搜索时将关键词和筛选条件发送至 Fish Audio 公开目录，不发送 Key 或书籍。请勿输入私密信息。")
        }
        Section {
            ForEach(search.voices) { row($0) }
            if search.loading {
                HStack { ProgressView(); Text("正在查询音色…") }
            } else if let error = search.error {
                Text(error)
                Button("重试查询", action: load)
            } else if search.nextPage != 1 {
                if let message = search.emptyResultsMessage { Text(message) }
                if search.nextPage != nil { Button("加载更多音色", action: load) }
                if search.limited { Text("已到查询上限，请缩小搜索范围。") }
            }
        }
    }

    private func startSearch() {
        guard !search.loading else { return }
        search.reset()
        load()
    }

    private func load() {
        editing = false
        search.loadNext()
    }

    @ViewBuilder private var custom: some View {
        Section {
            TextField("语音 ID（留空使用默认）", text: $draft)
                .focused($editing).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityLabel("自定义语音 ID")
            let id = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            if id.isEmpty || (id.utf8.count == 32 && id.allSatisfy(\.isHexDigit)) || id == preference.selected.id {
                row(id == preference.selected.id ? preference.selected : SpeechVoicePreference.resolve(id: id))
            } else {
                Text("请输入 32 位十六进制语音 ID，不要填写 API Key。")
                    .foregroundStyle(.secondary)
            }
            Button("恢复默认语音") { select(.defaultVoice) }
        } header: {
            Text("自定义语音 ID")
        } footer: {
            Text("仅填入 Fish Audio 音色 ID，点音色名称保存。留空使用默认 \(FishVoice.defaultVoice.title)。")
        }
    }

    private func select(_ voice: FishVoice) {
        editing = false
        speech.preview.stop()
        preference.save(voice)
        speech.voice = voice.id
        draft = voice == .defaultVoice ? "" : voice.id
    }

    private func row(_ voice: FishVoice) -> some View {
        let selected = voice.id == preference.selected.id
        let details = (voice.languages.prefix(2).map { Locale(identifier: "zh-Hans").localizedString(forLanguageCode: $0) ?? $0 } + voice.traits)
            .joined(separator: " · ")
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Button { select(voice) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(voice.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                        if !details.isEmpty { Text(details).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent) }
                }
                .frame(minHeight: Spacing.minimumTouch).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("选择\(voice.title)").accessibilityValue(details)
            .accessibilityAddTraits(selected ? .isSelected : [])
            Button {
                editing = false
                speech.preview.stop()
                previewRequest = voice
            } label: {
                Label("试听", systemImage: "play.fill").labelStyle(.titleAndIcon)
                    .font(.subheadline).fixedSize()
                    .frame(minWidth: Spacing.minimumTouch, minHeight: Spacing.minimumTouch)
            }
            .buttonStyle(.borderless).accessibilityLabel("试听\(voice.title)")
        }
    }

    @ViewBuilder private var previewStatus: some View {
        let state = speech.preview.state
        if state != .idle {
            HStack {
                switch state {
                case .idle: EmptyView()
                case .loading(let voice):
                    ProgressView()
                    Text("正在生成试听：\(voice.title)")
                case .playing(let voice):
                    Image(systemName: "waveform")
                    Text("正在试听：\(voice.title)")
                case .failed(let message): Text(message)
                }
                Spacer()
                Button { speech.preview.stop() } label: {
                    if case .failed = state { Text("关闭") } else { Text("停止试听") }
                }
                .fixedSize().frame(minWidth: Spacing.minimumTouch, minHeight: Spacing.minimumTouch)
            }
            .font(.subheadline).padding(.horizontal).padding(.vertical, Spacing.xs)
            .background(.background)
        }
    }
}
