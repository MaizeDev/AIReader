import SwiftUI

extension BookReaderView {
    var readerHeader: some View {
        ZStack {
            Text(headerTitle)
                .foregroundStyle(theme.secondaryForeground)
                .font(.subheadline.weight(.medium))
                .lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, Spacing.minimumTouch + Spacing.sm)
            HStack {
                if (controlsVisible && !scrubbing) || errorMessage != nil || isLoading || voiceOver {
                    Button("关闭阅读", systemImage: "xmark") { dismiss() }
                }
                Spacer()
                if controlsVisible && !scrubbing && errorMessage == nil && !isLoading {
                    Button {
                        let adding = currentBookmark == nil
                        toggleBookmark()
                        if bookmarkError == nil { notice = adding ? "书签：已添加" : "书签：已移除" }
                    } label: {
                        Label(currentBookmark == nil ? "添加书签" : "移除书签",
                              systemImage: currentBookmark == nil ? "bookmark" : "bookmark.fill")
                            .foregroundStyle(currentBookmark == nil ? theme.foreground : .red)
                    }
                    .disabled(!canAddBookmark)
                } else if currentBookmark != nil {
                    Image(systemName: "bookmark.fill").foregroundStyle(.red)
                        .frame(width: Spacing.minimumTouch).accessibilityLabel("已添加书签")
                }
            }
        }
        .readerControls()
    }

    var readingSurface: some View {
        GeometryReader { proxy in
            ZStack {
                if let errorMessage {
                    ContentUnavailableView("无法打开这本书", systemImage: "book.closed", description: Text(errorMessage))
                } else if isLoading {
                    ProgressView("正在打开…")
                } else {
                    if book.format == .epub {
                        readerContent
                    } else {
                        readerContent.contentShape(Rectangle())
                            .simultaneousGesture(SpatialTapGesture().onEnded { event in
                                handleTap(event.location.x / max(proxy.size.width, 1), y: event.location.y)
                            })
                    }
                    if guideEnabled {
                        ReaderLineGuide(theme: theme, dimming: dimming,
                                        height: guideHeight, margin: max(Spacing.xs, readerMargin.horizontal - Spacing.sm),
                                        fraction: $guideFraction)
                            .onTapGesture { withAnimation(reduceMotion ? nil : .snappy) { controlsVisible.toggle() } }
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { surfaceHeight = $0 }
        }
    }

    var readerFooter: some View {
        ZStack {
            if pageCount > 0 {
                if controlsVisible || voiceOver {
                    ReaderProgressBar(page: currentPage, count: pageCount, title: pageTitle,
                                      isPosition: book.format == .epub, isScrubbing: $scrubbing, seek: seek)
                } else {
                    Text("\(currentPage + 1)").font(.subheadline).foregroundStyle(theme.secondaryForeground)
                }
            } else if isPreparingSpeechContent && book.format == .txt {
                ProgressView().accessibilityLabel("正在准备全文")
            }
            if (controlsVisible || voiceOver) && !scrubbing && errorMessage == nil && !isLoading {
                HStack {
                    if returnPosition != nil {
                        Button(canGoForward ? "前往跳转后的位置" : "返回跳转前的位置",
                               systemImage: canGoForward ? "arrow.uturn.forward" : "arrow.uturn.backward", action: restorePosition)
                    }
                    Spacer()
                    Menu {
                        readerMenu.labelStyle(.titleAndIcon)
                    } label: {
                        Label("更多阅读选项", systemImage: "ellipsis")
                    }
                    .menuOrder(.fixed)
                }
            }
        }
        .readerControls()
    }

    @ViewBuilder var readerMenu: some View {
        ControlGroup {
            if guideEnabled {
                Menu("辅助线", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    Picker("背景调暗", selection: $dimming) {
                        ForEach(GuideDimming.allCases, id: \.self) { level in Text(level.rawValue).tag(level) }
                    }.pickerStyle(.inline)
                    Button("关闭阅读辅助线") {
                        guideEnabled = false
                        notice = "阅读辅助线：已关闭"
                    }
                }
            } else {
                Button("辅助线", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    guideEnabled = true
                    notice = "阅读辅助线：已开启"
                }
            }
            ShareLink(item: book.displayTitle) { Label("分享", systemImage: "square.and.arrow.up") }
        }
        .controlGroupStyle(.menu)
        Section {
            if book.format == .pdf {
                Button("页面一览", systemImage: "square.grid.2x2") { isShowingPDFPages = true }
            } else {
                Button("目录", systemImage: "book.closed") { isShowingContents = true }
            }
            Button("书签", systemImage: "bookmark") { isShowingBookmarks = true }
            readingSettingsMenu
        }
        Section {
            if !index.isEmpty {
                Menu("听书", systemImage: "headphones") {
                    Button("从这里朗读", systemImage: "play.circle", action: startPlaybackFromVisiblePosition)
                    if playbackController.ownsPlaybackContext(for: book.id) {
                        if playbackController.isPlaying {
                            Button("暂停", systemImage: "pause", action: playbackController.pause)
                        } else if playbackController.isPaused {
                            Button("继续朗读", systemImage: "play", action: playbackController.resume)
                        }
                    }
                    Button("播放详情", systemImage: "waveform") { isShowingPlaybackDetail = true }
                }
            } else if isPreparingSpeechContent {
                Label("正在准备朗读…", systemImage: "hourglass")
            } else if let speechAvailabilityMessage {
                Text(speechAvailabilityMessage)
                Button("重新解析", systemImage: "arrow.clockwise") { prepareSpeechDocument() }
            }
        }
    }
}

private extension View {
    func readerControls() -> some View {
        self.frame(height: 48)
            .padding(.horizontal, Spacing.md)
            .labelStyle(.iconOnly)
            .font(.title3.weight(.medium))
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(.primary)
    }
}
