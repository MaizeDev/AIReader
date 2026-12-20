import PDFKit
import ReadiumNavigator
import SwiftUI

struct ReaderView: View {
    let book: Book

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 23
    @State private var content: Content = .loading
    @State private var showsTools = true
    @State private var position: ReaderPosition?

    private enum Content {
        case loading
        case epub(EPUBNavigatorViewController)
        case pdf(PDFDocument)
        case text(NSString)
        case failed
    }

    var body: some View {
        VStack(spacing: 0) {
            bar(isTop: true)
            pages
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            bar(isTop: false)
        }
        .background(SwiftUI.Color(uiColor: .systemBackground).ignoresSafeArea())
        .toolbarVisibility(.hidden, for: .navigationBar, .tabBar)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsTools)
        .accessibilityAction(.escape) { dismiss() }
        .task { await open() }
        .task(id: showsTools && position != nil && !voiceOver) {
            guard showsTools, position != nil, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            showsTools = false
        }
    }

    @ViewBuilder
    private var pages: some View {
        switch content {
        case .loading:
            ProgressView("正在打开…")
        case .failed:
            ContentUnavailableView("无法打开书籍", systemImage: "book.closed",
                                   description: Text("请检查本机文件是否完整、格式是否受支持。"))
        case .epub(let navigator):
            EPUBPages(navigator: navigator, preferences: preferences, onTap: toggleTools, onPosition: updatePosition)
                .padding(.horizontal, Spacing.sm)
        case .pdf(let document):
            PDFPages(document: document, onTap: toggleTools, onPosition: updatePosition)
        case .text(let text):
            TextPages(text: text, fontSize: fontSize, onTap: toggleTools, onPosition: updatePosition)
                .padding(.horizontal, Spacing.xl)
                .padding(.vertical, Spacing.xs)
        }
    }

    // 两种状态占用相同高度，显隐控件不会让正文重新分页。
    private func bar(isTop: Bool) -> some View {
        ZStack {
            Text(isTop ? book.displayTitle : position?.label(expanded: showsTools) ?? "")
                .font(isTop ? .subheadline.weight(.medium) : .body.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, Spacing.minimumTouch + Spacing.sm)
                .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch)
                .contentShape(Rectangle())
                .onTapGesture(perform: toggleTools)
            if showsTools {
                GlassEffectContainer {
                    HStack {
                        if isTop {
                            Button("返回书架", systemImage: "chevron.backward") { dismiss() }
                        }
                        Spacer()
                        Button(isTop ? "收藏" : "更多", systemImage: isTop ? "bookmark" : "ellipsis") {}
                            .buttonStyle(ReaderPlaceholderStyle())
                            .disabled(true)
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.medium))
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .tint(.primary)
                }
                .transition(.opacity)
            }
        }
        .frame(height: Spacing.minimumTouch + Spacing.sm)
        .padding(.horizontal, Spacing.md)
    }

    private func toggleTools() {
        guard position != nil else { return }
        showsTools.toggle()
    }

    private func updatePosition(_ newPosition: ReaderPosition) {
        if position != nil, position != newPosition, !voiceOver { showsTools = false }
        position = newPosition
    }

    private var preferences: EPUBPreferences {
        EPUBPreferences(fontSize: fontSize / 16, lineHeight: 1.7, publisherStyles: false,
                        scroll: false, theme: colorScheme == .dark ? .dark : .light)
    }

    private func open() async {
        do {
            var url = try BookStorage.fileURL(named: book.storedFileName)
            #if DEBUG
            url = PreviewLibrary.sourceURL(for: book.id) ?? url
            #endif
            let loaded: Content
            switch book.format {
            case .epub:
                let service = ReadiumPublicationService()
                let publication = try await service.openEPUB(at: url)
                try Task.checkCancellation()
                guard !publication.readingOrder.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
                let start = service.initialLocation(in: publication)
                loaded = .epub(try EPUBNavigatorViewController(
                    publication: publication, initialLocation: start,
                    config: .init(preferences: preferences, preloadPreviousPositionCount: 1, preloadNextPositionCount: 2)
                ))
            case .pdf:
                loaded = .pdf(try await ReaderFile.pdf(at: url))
            case .txt:
                loaded = .text(try await ReaderFile.text(at: url))
            }
            guard !Task.isCancelled else { return }
            content = loaded
        } catch {
            guard !Task.isCancelled else { return }
            content = .failed
        }
    }
}

enum ReaderPosition: Equatable {
    case page(Int, total: Int?)
    case progress(Double)

    func label(expanded: Bool) -> String {
        switch self {
        case let .page(number, total):
            if expanded, let total { return "\(number) / \(total)" }
            return String(number)
        case .progress(let fraction):
            return fraction.formatted(.percent.precision(.fractionLength(0)))
        }
    }
}

private struct ReaderPlaceholderStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .frame(width: Spacing.minimumTouch, height: Spacing.minimumTouch)
            .glassEffect(.regular, in: .circle)
    }
}
