import PDFKit
import SwiftUI

/// PDF 页码跳转与缩略图浏览。
///
/// 缩略图按页懒加载：只渲染当前屏幕附近的格子，几百页的 PDF 也不会一次性
/// 生成全部缩略图。没有文本层的扫描件同样能靠缩略图定位。
struct PDFPagesSheet: View {
    @Environment(\.dismiss) private var dismiss

    let url: URL
    let pageCount: Int
    /// 当前页（0 起），用于「当前」标记与默认填入的页码。
    let currentPage: Int
    let onSelect: (Int) -> Void

    @State private var document: PDFDocument?
    @State private var pageInput = ""
    @State private var loadFailed = false

    private let columns = [
        GridItem(.adaptive(minimum: 92, maximum: 130), spacing: Spacing.sm),
    ]

    var body: some View {
        NavigationStack {
            Group {
                if loadFailed {
                    ContentUnavailableView(
                        "无法读取 PDF 页",
                        systemImage: "doc.questionmark",
                        description: Text("文件可能已损坏，或已被移动。")
                    )
                } else if let document {
                    content(for: document)
                } else {
                    ProgressView("正在读取页…")
                }
            }
            .navigationTitle("跳到页码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { load() }
            .onAppear {
                pageInput = String(PDFPageNavigation.displayNumber(for: currentPage, pageCount: pageCount))
            }
        }
    }

    private func content(for document: PDFDocument) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                jumpField(actualPageCount: document.pageCount)

                LazyVGrid(columns: columns, spacing: Spacing.md) {
                    ForEach(0 ..< document.pageCount, id: \.self) { pageIndex in
                        pageCell(pageIndex: pageIndex, document: document)
                    }
                }
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.md)
        }
    }

    private func jumpField(actualPageCount: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                TextField("页码", text: $pageInput)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 110)
                    .accessibilityLabel("跳转页码")

                Button("跳转") {
                    guard let pageIndex = PDFPageNavigation.pageIndex(
                        fromInput: pageInput,
                        pageCount: actualPageCount
                    ) else { return }
                    onSelect(pageIndex)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(PDFPageNavigation.pageIndex(fromInput: pageInput, pageCount: actualPageCount) == nil)

                Spacer(minLength: 0)
            }

            Text("共 \(actualPageCount) 页，点缩略图也能直接跳转。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func pageCell(pageIndex: Int, document: PDFDocument) -> some View {
        Button {
            onSelect(pageIndex)
            dismiss()
        } label: {
            VStack(spacing: Spacing.xxs) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .fill(Palette.canvas)
                    PageThumbnail(document: document, pageIndex: pageIndex)
                }
                .frame(height: 128)
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                        .strokeBorder(
                            pageIndex == currentPage ? Palette.accent : .black.opacity(0.12),
                            lineWidth: pageIndex == currentPage ? 2 : 0.5
                        )
                }

                Text("\(pageIndex + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(pageIndex == currentPage ? Palette.accent : Palette.secondaryInk)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(pageIndex + 1) 页")
        .accessibilityAddTraits(pageIndex == currentPage ? [.isSelected] : [])
    }

    private func load() {
        guard document == nil else { return }
        if let loaded = PDFDocument(url: url) {
            document = loaded
        } else {
            loadFailed = true
        }
    }
}

/// 单页缩略图。PDFKit 不是线程安全的，这里在 cell 首次出现时同步生成，
/// 由 `LazyVGrid` 保证只对可见行触发。
private struct PageThumbnail: View {
    let document: PDFDocument
    let pageIndex: Int

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(Spacing.xxs)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .task(id: pageIndex) {
            guard image == nil,
                  let page = document.page(at: pageIndex) else { return }
            image = page.thumbnail(of: CGSize(width: 180, height: 240), for: .cropBox)
        }
    }
}
