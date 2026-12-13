import SwiftData
import SwiftUI

struct ReadingBookmarksSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    let bookmarks: [ReadingBookmark]
    let onSelect: (ReadingBookmark) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if bookmarks.isEmpty {
                    ContentUnavailableView(
                        "还没有书签",
                        systemImage: "bookmark",
                        description: Text("阅读时点按书签按钮保存位置。")
                    )
                } else {
                    List(bookmarks) { bookmark in
                        Button {
                            onSelect(bookmark)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(bookmark.title)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                Text(bookmark.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, Spacing.xxs)
                        }
                        .accessibilityHint("跳到这条书签保存的位置")
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("书签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
