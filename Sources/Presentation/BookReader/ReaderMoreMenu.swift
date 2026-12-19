import SwiftUI

/// 阅读页「…」菜单（Apple Books 的更多菜单）。
///
/// 正文压暗，右下角浮出一张圆角面板：顶部两个方形功能块（阅读辅助线、分享），
/// 下方是目录、搜索书籍、主题与设置，最后一行是听书入口。
struct ReaderMoreMenu: View {
    let theme: ReaderTheme
    let guideEnabled: Bool
    @Binding var dimming: GuideDimming
    let bookTitle: String
    let canListen: Bool
    let isPreparingSpeech: Bool
    let speechMessage: String?
    let transport: ReadingPlaybackController.ReaderTransportAction?
    let openPDFPages: (() -> Void)?
    let toggleGuide: () -> Void
    let openContents: () -> Void
    let openSearch: () -> Void
    let openAppearance: () -> Void
    let startPlayback: () -> Void
    let togglePlayback: (ReadingPlaybackController.ReaderTransportAction) -> Void
    let openPlaybackDetail: () -> Void
    let retryParsing: () -> Void
    let dismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var systemScheme

    private var panelScheme: ColorScheme {
        theme.chromeColorScheme ?? systemScheme
    }

    var body: some View {
        GeometryReader { proxy in
            let bottomGap = proxy.size.height < 520 ? Spacing.xs : ReaderChromeMetrics.bottomBar + Spacing.xs
            ZStack(alignment: .bottomTrailing) {
                Color.black.opacity(0.22)
                    .ignoresSafeArea()
                    .onTapGesture { dismiss() }
                    .accessibilityHidden(true)

                ViewThatFits(in: .vertical) {
                    card.fixedSize(horizontal: false, vertical: true)
                    ScrollView { card }.scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxWidth: typeSize.isAccessibilitySize ? 480 : 300)
                .padding(.horizontal, ReaderChromeMetrics.horizontalInset)
                .padding(.top, Spacing.xs)
                .padding(.bottom, bottomGap)

                // 用真实关闭按钮提供明确的命中区域，避免全屏遮罩的激活点落在卡片内。
                if proxy.size.height >= 520 {
                    Button("关闭更多菜单", systemImage: "xmark", action: dismiss)
                        .readerCircleButton(diameter: ReaderChromeMetrics.moreButton,
                                            tint: theme.foreground, fill: theme.chromeFill, ring: theme.chromeRing)
                        .padding(.trailing, ReaderChromeMetrics.horizontalInset)
                        .padding(.bottom, Spacing.xs)
                }
            }
        }
        .accessibilityAction(.escape, dismiss)
        .transition(.opacity)
        .environment(\.colorScheme, panelScheme)
        .tint(.primary)
    }

    private var card: some View {
        VStack(spacing: 0) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                tile(image: "text.alignleft", title: "阅读辅助线", isOn: guideEnabled, action: toggleGuide)
                ShareLink(item: bookTitle) {
                    tileLabel(image: "square.and.arrow.up", title: "分享")
                }
                .buttonStyle(.plain)
            }
            .padding(.top, typeSize.isAccessibilitySize ? Spacing.md : 0)
            divider
            if guideEnabled {
                Text("背景调暗")
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.md)
                    .padding(.top, Spacing.sm)
                    .accessibilityHidden(true)
                let picker = Picker("背景调暗", selection: $dimming) {
                    ForEach(GuideDimming.allCases.reversed(), id: \.self) { level in
                        Text(level.rawValue).tag(level)
                    }
                }
                Group {
                    if typeSize.isAccessibilitySize {
                        picker.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        picker.pickerStyle(.segmented)
                    }
                }
                .accessibilityLabel("背景调暗")
                .padding(.horizontal, Spacing.md)
                .frame(minHeight: 50)
                divider
            }
            if let openPDFPages {
                menuRow(image: "square.grid.2x2", title: "页面一览", action: openPDFPages)
            }
            menuRow(image: "list.bullet", title: "目录", action: openContents)
            menuRow(image: "magnifyingglass", title: "搜索书籍", action: openSearch)
            menuRow(image: "textformat.size", title: "主题与设置", action: openAppearance)
            divider
            listenRow
                .padding(.bottom, typeSize.isAccessibilitySize ? Spacing.md : 0)
        }
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(theme.panelSurface)
                .glassEffect(.regular, in: .rect(cornerRadius: 30))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(.white.opacity(panelScheme == .dark ? 0.10 : 0.40), lineWidth: 0.75)
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))

        .accessibilityElement(children: .contain)
    }

    private var divider: some View {
        Rectangle()
            .fill(.primary.opacity(0.08))
            .frame(height: 0.5)
            .padding(.horizontal, Spacing.md)
    }

    private func tileLabel(image: String, title: String) -> some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(HStackLayout(spacing: Spacing.md)) : AnyLayout(VStackLayout(spacing: Spacing.xs))
        return layout {
            Image(systemName: image).font(.system(size: 20)).frame(width: 24)
            Text(title).font(.footnote)
            if large { Spacer(minLength: 0) }
        }
        .padding(.horizontal, Spacing.md)
        .frame(maxWidth: .infinity, minHeight: large ? 56 : 84)
        .contentShape(Rectangle())
    }

    private func tile(image: String, title: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            tileLabel(image: isOn ? "checkmark.circle.fill" : image, title: title)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "已开启" : "未开启")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func menuRow(image: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.md) {
                Image(systemName: image)
                    .font(.system(size: 17, weight: .regular))
                    .frame(width: 24)
                Text(title)
                    .font(.body)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var listenRow: some View {
        if canListen {
            Menu {
                Button("从这里朗读", systemImage: "play.circle", action: startPlayback)
                if let transport {
                    Button(transport == .pause ? "暂停" : "继续朗读",
                           systemImage: transport == .pause ? "pause" : "play") {
                        togglePlayback(transport)
                    }
                }
                Button("播放详情", systemImage: "waveform", action: openPlaybackDetail)
            } label: {
                HStack(spacing: Spacing.md) {
                    Image(systemName: "headphones")
                        .font(.system(size: 19))
                        .frame(width: 24)
                    Text("听书").font(.body)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Spacing.md)
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if isPreparingSpeech {
            Label("正在准备朗读…", systemImage: "hourglass")
                .font(.subheadline)
                .padding(.horizontal, Spacing.md)
                .frame(minHeight: 50)
        } else if let speechMessage {
            HStack(spacing: Spacing.sm) {
                Text(speechMessage)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("重试", action: retryParsing)
                    .font(.footnote.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: 50)
        }
    }
}
