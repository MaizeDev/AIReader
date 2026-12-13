import SwiftUI

struct ReadingContentsSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    let chapters: [Chapter]
    let onSelect: (Chapter) -> Void

    var body: some View {
        NavigationStack {
            List(chapters) { chapter in
                Button {
                    onSelect(chapter)
                    dismiss()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                        Text(String(format: "%02d", chapter.orderIndex + 1))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(chapter.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    }
                    .padding(.vertical, Spacing.xxs)
                }
                .accessibilityLabel("第 \(chapter.orderIndex + 1) 章，\(chapter.title)")
                .accessibilityHint("跳到章节开头")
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

