import SwiftUI

/// 阅读「主题与设置」面板（Apple Books 的 Themes & Settings）。
///
/// 从底部浮出的圆角面板：标题与关闭按钮、A/A 与翻页/主题两组胶囊、
/// 亮度滑块、六张主题卡片、自定义主题入口。所有改动即时生效并写入同一份阅读偏好。
/// 面板用中性黑白配色，不再跟随项目主色（苔绿）染色。
struct ReaderAppearancePanel: View {
    @Binding var theme: ReaderTheme
    @Binding var fontScale: Double
    @Binding var lineSpacing: Double
    @Binding var marginRaw: String
    @Binding var serif: Bool
    @Binding var bold: Bool
    @Binding var verticalScroll: Bool
    @Binding var brightness: Double
    let baseFontSize: CGFloat
    /// PDF 只有底色和留白可调，文字排版交给文档本身。
    let allowsTextLayout: Bool
    @Binding var isCustomizing: Bool
    /// 点标题栏的 × 收起整个面板（由阅读页把 isShowingAppearance 置回 false）。
    let close: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 面板自身的明暗只跟阅读主题走（与系统外观解耦），文字才不会在深色主题上变黑。
    private var panelScheme: ColorScheme {
        theme.chromeColorScheme ?? systemScheme
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            panelContent.fixedSize(horizontal: false, vertical: true)
            ScrollView { panelContent }
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: 560)
        .background(theme.panelSurface, in: .rect(cornerRadius: 40))
        .glassEffect(.regular, in: .rect(cornerRadius: 40))
        .environment(\.colorScheme, panelScheme)
        .accessibilityAction(.escape, close)
        .tint(.primary)
    }

    private var panelContent: some View {
        Group {
            if isCustomizing && allowsTextLayout {
                customizeContent
            } else {
                mainContent
            }
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.top, Spacing.md)
        .padding(.bottom, Spacing.lg)
        .frame(maxWidth: .infinity)
    }

    // MARK: - 主面板

    private var mainContent: some View {
        VStack(spacing: Spacing.md) {
            HStack(spacing: Spacing.sm) {
                closeButton(label: "关闭主题与设置", action: close)
                Text("主题与设置")
                    .font(.title2.bold())
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)

            if allowsTextLayout {
                controlsRow
            } else {
                Text("PDF 保留原页排版，可双指缩放。主题只改变页面周围的底色。")
                    .font(.footnote).foregroundStyle(.primary.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                marginPicker
            }
            brightnessRow
            themeGrid
            if allowsTextLayout { customizeButton }
        }
    }

    private func closeButton(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.primary.opacity(0.05)))
                .overlay(Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var controlsRow: some View {
        HStack(spacing: Spacing.sm) {
            HStack(spacing: 0) {
                fontStepButton(larger: false)
                Rectangle()
                    .fill(.primary.opacity(0.16))
                    .frame(width: 1, height: 30)
                fontStepButton(larger: true)
            }
            .background(.primary.opacity(0.06), in: Capsule())
            .overlay { Capsule().strokeBorder(.primary.opacity(0.05), lineWidth: 0.5) }

            HStack(spacing: 0) {
                Menu {
                    Picker("翻页方式", selection: $verticalScroll) {
                        Text("左右翻页").tag(false)
                        Text("上下滚动").tag(true)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: verticalScroll ? "arrow.up.and.down.square" : "arrow.left.and.right.square")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(minWidth: 44, maxWidth: 62, minHeight: 54)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("翻页方式")
                .accessibilityValue(verticalScroll ? "上下滚动" : "左右翻页")

                Menu {
                    Picker("阅读外观", selection: $theme) {
                        ForEach(ReaderTheme.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 22, weight: .regular))
                        .frame(minWidth: 44, maxWidth: 62, minHeight: 54)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("主题")
                .accessibilityValue(theme.title)
            }
            .background(.primary.opacity(0.06), in: Capsule())
            .overlay { Capsule().strokeBorder(.primary.opacity(0.05), lineWidth: 0.5) }

            Spacer(minLength: 0)
        }
        .frame(height: 54)
    }

    private func fontStepButton(larger: Bool) -> some View {
        let next = ReaderTypographyRules.steppedFontScale(fontScale, larger: larger)
        let available = next != fontScale
        return Button {
            fontScale = next
        } label: {
            Text("A")
                .font(larger ? Typography.readerFontStepLarge : Typography.readerFontStepSmall)
                .foregroundStyle(.primary)
                .frame(minWidth: 44, maxWidth: 62, minHeight: 54)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.35)
        .accessibilityLabel(larger ? "增大字号" : "减小字号")
        .accessibilityValue("\(Int(baseFontSize * fontScale)) 点")
    }

    private var brightnessRow: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: "sun.min.fill")
                .font(.body)
                .foregroundStyle(.primary)
            Slider(value: $brightness, in: 0.4...1.0, step: 0.05)
                .tint(.primary)
                .accessibilityLabel("亮度")
                .accessibilityValue("\(Int(brightness * 100))%")
            Image(systemName: "sun.max.fill")
                .font(.system(size: 19))
                .foregroundStyle(.primary)
        }
        .frame(minHeight: 44)
    }

    /// 六张主题卡片：卡片里直接预览该主题的正文观感（「大小」+ 主题名）。
    private var themeGrid: some View {
        let columns = [GridItem(.flexible(), spacing: Spacing.xs), GridItem(.flexible(), spacing: Spacing.xs),
                       GridItem(.flexible(), spacing: Spacing.xs)]
        return LazyVGrid(columns: columns, spacing: Spacing.xs) {
            ForEach(ReaderTheme.allCases) { option in
                themeCard(option)
            }
        }
    }

    private func themeCard(_ option: ReaderTheme) -> some View {
        let selected = option == theme
        let design: Font.Design = option.prefersSerif ? .serif : .default
        let weight: Font.Weight = option.prefersBold ? .bold : .regular
        return Button {
            theme = option
        } label: {
            VStack(spacing: 2) {
                HStack(alignment: .bottom, spacing: 1) {
                    Text("大")
                        .font(.system(size: 34, weight: weight, design: design))
                    Text("小")
                        .font(.system(size: 16, weight: weight, design: design))
                }
                Text(option.title)
                    .font(.subheadline.weight(option.prefersBold ? .bold : .regular))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .foregroundStyle(option.foreground)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 92)
            .background(option.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? Color.primary : Color.primary.opacity(0.06),
                                  lineWidth: selected ? 2.5 : 0.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var customizeButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { isCustomizing = true }
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "gearshape.2")
                    .font(.body.weight(.semibold))
                Text("自定义主题")
                    .font(.body.weight(.semibold))
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(.primary.opacity(0.07), in: Capsule())
        .overlay { Capsule().strokeBorder(.primary.opacity(0.05), lineWidth: 0.5) }
    }

    // MARK: - 自定义主题

    private var customizeContent: some View {
        VStack(spacing: Spacing.md) {
            HStack(spacing: Spacing.sm) {
                closeButton(label: "返回主题与设置") {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { isCustomizing = false }
                }
                Text("自定义主题")
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { isCustomizing = false }
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(panelScheme == .dark ? Color.black : Color.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(panelScheme == .dark ? Color.white : Color.black))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("完成自定义主题")
            }
            .frame(minHeight: 44)

            // 大号「大小」与一段正文预览
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(alignment: .bottom, spacing: 1) {
                    Text("大").font(.system(size: 46, weight: bold ? .bold : .regular, design: serif ? .serif : .default))
                    Text("小").font(.system(size: 23, weight: bold ? .bold : .regular, design: serif ? .serif : .default))
                }
                .foregroundStyle(theme.foreground)
                .padding(.bottom, Spacing.xs)

                Text("尽管它们每天出去觅食，但并不是每一次都有收获，经常有的蝙蝠觅食无果，吃不上东西。")
                    .font(.system(size: 17, weight: bold ? .bold : .regular, design: serif ? .serif : .default))
                    .foregroundStyle(theme.foreground)
                    .lineSpacing(readerPreviewSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.background, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            VStack(spacing: 0) {
                customRow(title: "字体") {
                    Menu {
                        Picker("字体", selection: $serif) {
                            Text("系统").tag(false)
                            Text("衬线").tag(true)
                        }.pickerStyle(.inline)
                    } label: {
                        Text(serif ? "衬线" : "系统")
                            .font(.body)
                            .foregroundStyle(.primary)
                    }
                }
                customDivider
                customRow(title: "粗体文本") {
                    Toggle("粗体文本", isOn: $bold)
                        .labelsHidden()
                        .tint(.primary)
                }
                customDivider
                customRow(title: "行距") {
                    Slider(value: $lineSpacing, in: 4...20, step: 1)
                        .frame(maxWidth: 170)
                        .tint(.primary)
                }
                customDivider
                customRow(title: "左右留白") {
                    marginPicker.frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 180)
                }
            }
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            Button {
                theme = .original
                fontScale = 1.0
                lineSpacing = ReaderTheme.original.prefersLineSpacing
                marginRaw = ReaderMargin.default.rawValue
                serif = ReaderTheme.original.prefersSerif
                bold = false
                verticalScroll = false
            } label: {
                Text("重置主题")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background(.primary.opacity(0.07), in: Capsule())
        }
    }

    private var readerPreviewSpacing: CGFloat {
        CGFloat(min(max(lineSpacing - 4, 0), 12))
    }

    private var customDivider: some View {
        Rectangle().fill(.primary.opacity(0.08)).frame(height: 0.5).padding(.leading, Spacing.md)
    }

    private var marginPicker: some View {
        Picker("左右留白", selection: $marginRaw) {
            ForEach(ReaderMargin.allCases) { option in
                Text(option.title).tag(option.rawValue)
            }
        }
        .pickerStyle(.segmented)
    }

    private func customRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Spacing.sm))
        return layout {
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            content()
        }
        .padding(.horizontal, Spacing.md)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .padding(.vertical, typeSize.isAccessibilitySize ? Spacing.sm : 0)
    }
}
