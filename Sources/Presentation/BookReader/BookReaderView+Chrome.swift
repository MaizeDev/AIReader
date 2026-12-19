import SwiftUI

// 阅读页浮层：对齐原生 Apple Books —— 正文是一整张圆角纸页，控件只有顶部一条
// （× / 上下文标题 / 书签）与底部一条（细进度条 + 页码 + 「…」），两条都直接浮在
// 纸页上，不再各自铺一条背景色带。
extension BookReaderView {
    /// 控件是否可见（VoiceOver 打开时始终可见，否则焦点会被藏起来）。
    var showsChrome: Bool {
        controlsVisible || voiceOver || isLoading || errorMessage != nil
    }

    var readerChrome: some View {
        VStack(spacing: 0) {
            readerTopBar
                .padding(.horizontal, ReaderChromeMetrics.horizontalInset)
            Spacer(minLength: 0)
            if !isLoading, errorMessage == nil {
                readerBottomBar
                    .padding(.bottom, Spacing.xs)
            }
        }
    }

    // MARK: - 顶部

    var readerTopBar: some View {
        ZStack {
            if !isLoading, errorMessage == nil {
                contextTitle
                    .padding(.horizontal, ReaderChromeMetrics.button * 2 + Spacing.sm)
            }
            HStack(spacing: Spacing.xs) {
                closeButton
                Spacer(minLength: 0)
                if !isLoading, errorMessage == nil {
                    bookmarkButton
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: ReaderChromeMetrics.topBar)
    }

    /// 顶部中间：「本章还剩 N 页」或「书签已添加」这类即时上下文（Apple Books 同款）。
    var contextTitle: some View {
        Text(contextTitleText)
            .font(.headline)
            .foregroundStyle(notice == nil ? theme.secondaryForeground : theme.foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
            .accessibilityLabel(contextTitleText)
    }

    var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Label("关闭阅读", systemImage: "xmark")
        }
        .readerCircleButton(diameter: ReaderChromeMetrics.button,
                            tint: theme.foreground,
                            fill: theme.chromeFill,
                            ring: theme.chromeRing)
    }

    var bookmarkButton: some View {
        Button {
            let adding = currentBookmark == nil
            toggleBookmark()
            if bookmarkError == nil {
                notice = adding ? "书签已添加" : "书签已移除"
            }
        } label: {
            Label(currentBookmark == nil ? "添加书签" : "移除书签",
                  systemImage: currentBookmark == nil ? "bookmark" : "bookmark.fill")
                .foregroundStyle(currentBookmark == nil ? theme.foreground : theme.bookmarkActive)
        }
        .disabled(!canAddBookmark)
        .accessibilityValue(currentBookmark == nil ? "未添加" : "已添加")
        .readerCircleButton(diameter: ReaderChromeMetrics.button,
                            tint: theme.foreground,
                            fill: theme.chromeFill,
                            ring: theme.chromeRing)
    }

    // MARK: - 底部

    var readerBottomBar: some View {
        ZStack {
            if pageCount > 0 {
                ReaderProgressBar(
                    theme: theme,
                    page: currentPage,
                    count: pageCount,
                    title: pageTitle,
                    isPosition: book.format == .epub,
                    seek: seek
                )
                .padding(.horizontal, ReaderChromeMetrics.moreButton + Spacing.xs)
            } else if isPreparingSpeechContent && book.format == .txt {
                ProgressView()
                    .accessibilityLabel("正在准备全文")
            }
            HStack {
                if returnPosition != nil {
                    Button(canGoForward ? "前往跳转后的位置" : "返回跳转前的位置",
                           systemImage: canGoForward ? "arrow.uturn.forward" : "arrow.uturn.backward",
                           action: restorePosition)
                        .readerCircleButton(diameter: ReaderChromeMetrics.button, tint: theme.foreground,
                                            fill: theme.chromeFill, ring: theme.chromeRing)
                }
                Spacer(minLength: 0)
                moreButton
            }
        }
        .frame(height: ReaderChromeMetrics.moreButton)
        .padding(.horizontal, ReaderChromeMetrics.horizontalInset)
    }

    var moreButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                isShowingMoreMenu.toggle()
                isShowingAppearance = false
            }
        } label: {
            Label("更多阅读选项", systemImage: "ellipsis")
                .font(.system(size: 18, weight: .bold))
        }
        .readerCircleButton(diameter: ReaderChromeMetrics.moreButton,
                            tint: theme.foreground,
                            fill: theme.chromeFill,
                            ring: theme.chromeRing)
        .accessibilityAddTraits(isShowingMoreMenu ? .isSelected : [])
        .accessibilityValue(isShowingMoreMenu ? "已展开" : "")
    }

    // MARK: - 外观面板

    var appearancePanel: some View {
        ReaderAppearancePanel(
            theme: themeBinding,
            fontScale: fontSizeBinding,
            lineSpacing: lineSpacingBinding,
            marginRaw: marginBinding,
            serif: serifBinding,
            bold: boldBinding,
            verticalScroll: verticalScrollBinding,
            brightness: $readerBrightness,
            baseFontSize: baseFontSize,
            allowsTextLayout: book.format != .pdf,
            isCustomizing: $isCustomizingTheme,
            close: closeAppearancePanel
        )
    }

    /// 主题与设置面板浮层：正文与顶栏整体压暗，面板从底部盖住底部进度条（原生 Books 的行为）。
    @ViewBuilder var appearanceOverlay: some View {
        if isShowingAppearance {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.20)
                    .ignoresSafeArea()
                    .onTapGesture { closeAppearancePanel() }
                    .accessibilityHidden(true)
                appearancePanel
                    .padding(.horizontal, Spacing.xs)
                    .padding(.bottom, Spacing.xs)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    func closeAppearancePanel() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
            isShowingAppearance = false
            isCustomizingTheme = false
        }
    }

    // MARK: - 更多菜单

    @ViewBuilder var guideOverlay: some View {
        if guideEnabled, !isLoading, errorMessage == nil {
            ReaderLineGuide(theme: theme, dimming: dimming,
                            height: guideHeight,
                            margin: max(Spacing.xs, readerMargin.horizontal - Spacing.sm),
                            topEdge: $guideFraction)
                .padding(.top, ReaderChromeMetrics.topReserve)
                .padding(.bottom, ReaderChromeMetrics.bottomReserve)
                .transition(.opacity)
        }
    }

    @ViewBuilder var moreMenuOverlay: some View {
        if isShowingMoreMenu && showsChrome {
            ReaderMoreMenu(
                theme: theme,
                guideEnabled: guideEnabled,
                dimming: $dimming,
                bookTitle: book.displayTitle,
                canListen: !index.isEmpty,
                isPreparingSpeech: isPreparingSpeechContent,
                speechMessage: speechAvailabilityMessage,
                transport: playbackController.readerTransportAction(for: book.id),
                openPDFPages: book.format == .pdf ? {
                    isShowingMoreMenu = false
                    isShowingPDFPages = true
                } : nil,
                toggleGuide: {
                    guideEnabled.toggle()
                    isShowingMoreMenu = false
                },
                openContents: {
                    isShowingMoreMenu = false
                    isShowingContents = true
                },
                openBookmarks: {
                    isShowingMoreMenu = false
                    isShowingBookmarks = true
                },
                openSearch: {
                    isShowingMoreMenu = false
                    isShowingSearch = true
                },
                openAppearance: {
                    isShowingMoreMenu = false
                    isCustomizingTheme = false
                    isShowingAppearance = true
                },
                startPlayback: {
                    isShowingMoreMenu = false
                    startPlaybackFromVisiblePosition()
                },
                togglePlayback: { action in
                    isShowingMoreMenu = false
                    playbackController.performReaderTransport(action, for: book.id)
                },
                openPlaybackDetail: {
                    isShowingMoreMenu = false
                    isShowingPlaybackDetail = true
                },
                retryParsing: {
                    isShowingMoreMenu = false
                    prepareSpeechDocument()
                },
                dismiss: {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) { isShowingMoreMenu = false }
                }
            )
            .zIndex(2)
        }
    }
}

extension View {
    /// 阅读页功能层的圆形按钮：原生 Books 的细环浅底圆钮，不用玻璃胶囊。
    func readerCircleButton(diameter: CGFloat, tint: Color, fill: Color, ring: Color) -> some View {
        self
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: diameter, height: diameter)
            .foregroundStyle(tint)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(ring, lineWidth: 0.75))
            .contentShape(Circle())
            .buttonStyle(.plain)
    }
}
