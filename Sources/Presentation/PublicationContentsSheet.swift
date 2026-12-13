import SwiftUI

/// EPUB 目录。
///
/// 数据来自出版物自带的 nav/NCX（`PublicationContentsItem`），
/// 点击后由阅读页把 locator JSON 还原成 Readium `Locator` 再跳转。
struct PublicationContentsSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    let items: [PublicationContentsItem]
    /// 定位失败的条目不可点，但仍要列出来，读者才知道书里确实有这一节。
    let onSelect: (PublicationContentsItem) -> Void

    var body: some View {
        NavigationStack {
            List(items) { item in
                let isNavigable = item.locatorJSON != nil
                Button {
                    onSelect(item)
                    dismiss()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                        Text(item.title)
                            .font(item.depth == 0 ? .body : .subheadline)
                            .foregroundStyle(isNavigable ? .primary : .secondary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            .padding(.leading, CGFloat(item.indentation))
                        Spacer(minLength: 0)
                        if !isNavigable {
                            Image(systemName: "location.slash")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .accessibilityLabel("无法定位")
                        }
                    }
                    .padding(.vertical, Spacing.xxs)
                }
                .disabled(!isNavigable)
            }
            .listStyle(.plain)
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
