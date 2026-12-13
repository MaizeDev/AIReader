import SwiftData
import SwiftUI

/// 书籍详情页。
///
/// 主按钮文案与阅读位置来自真实的 `ReadingProgress` 记录：
/// 有进度时显示“继续阅读 · 第 X 页 / 第 N 段”，否则显示“开始阅读”。
struct BookDetailView: View {
    @Query private var allProgress: [ReadingProgress]
    let book: Book

    @State private var isReading = false

    private var progress: ReadingProgress? {
        allProgress.first { $0.bookID == book.id }
    }

    private var hasProgress: Bool {
        guard let progress else { return false }
        switch book.format {
        case .pdf:
            return progress.pdfPageIndex > 0 || progress.sentenceID != nil
        case .txt:
            return progress.txtParagraphIndex > 0 || progress.sentenceID != nil
        case .epub:
            return progress.sourceLocator != nil
        }
    }

    private var primaryActionTitle: String {
        guard let position = readingPositionLabel else { return "开始阅读" }
        return "继续阅读 · \(position)"
    }

    private var readingPositionLabel: String? {
        guard hasProgress, let progress else { return nil }
        switch book.format {
        case .pdf:
            let page = progress.pdfPageIndex + 1
            if let pageCount = book.pageCount, pageCount > 0 {
                return "第 \(page) / \(pageCount) 页"
            }
            return "第 \(page) 页"
        case .txt:
            return "第 \(progress.txtParagraphIndex + 1) 段"
        case .epub:
            return progress.sourceLocator == nil ? nil : "上次位置"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                BookCoverArtwork(book: book, compact: false)
                    .accessibilityHidden(true)
                    .frame(maxWidth: 260)
                    .frame(maxWidth: .infinity)
                    .shadow(color: Palette.coverShadow, radius: 14, x: 0, y: 6)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(book.displayTitle)
                        .accessibilityAddTraits(.isHeader)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    if !book.displayAuthor.isEmpty {
                        Text(book.displayAuthor)
                            .font(Typography.detailBody)
                            .foregroundStyle(Palette.secondaryInk)
                    }
                }

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Label("已保存在此设备", systemImage: "checkmark.circle.fill")
                        .font(Typography.sectionTitle)
                        .foregroundStyle(Palette.accent)
                    Text(detailDescription)
                        .font(Typography.detailBody)
                        .foregroundStyle(Palette.secondaryInk)
                }
                .padding(.horizontal, Spacing.xxs)

                NavigationLink {
                    BookReaderView(book: book)
                } label: {
                    Label(primaryActionTitle, systemImage: "book")
                        .font(Typography.sectionTitle)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.md)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
            }
            .padding(Spacing.lg)
        }
        .background(Palette.canvas.ignoresSafeArea())
        .navigationTitle(book.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isReading) {
            BookReaderView(book: book)
        }
        .task {
            openDebugReaderIfRequested()
        }
    }

    /// 仅用于调试验证：`-AIReaderEnterBook` 直接从详情页进入阅读页，方便截图检查布局。
    private func openDebugReaderIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-AIReaderEnterBook"), !isReading else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            isReading = true
        }
        #endif
    }

    private var detailDescription: String {
        var parts: [String] = [book.format.displayName]
        if let pageCount = book.pageCount, pageCount > 0 {
            parts.append("共 \(pageCount) 页")
        }
        if let lastOpenedAt = book.lastOpenedAt {
            parts.append("上次阅读 \(lastOpenedAt.formatted(date: .abbreviated, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }
}
