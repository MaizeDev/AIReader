import ReadiumShared
import SwiftUI

/// EPUB 目录中的一项：保留 Readium 的 Link，供跳转与递归展开子章节。
struct EPUBTOCEntry: Identifiable {
    let id: Int
    let title: String
    let link: ReadiumShared.Link
    let depth: Int

    /// 没有精确章节定位时只使用指向整份资源的标题，不猜测同页的子节。
    static func chapterTitles(_ entries: [EPUBTOCEntry]) -> [String: String] {
        var titles: [String: String] = [:]
        for entry in entries {
            let href = entry.link.url()
            if href.fragment == nil, titles[href.string] == nil { titles[href.string] = entry.title }
        }
        return titles
    }

    /// 将 Readium 的嵌套目录展平成带层级的列表；限制深度避免异常数据无限递归。
    static func flatten(_ links: [ReadiumShared.Link], depth: Int = 0, counter: inout Int) -> [EPUBTOCEntry] {
        guard depth < 32 else { return [] }
        var result: [EPUBTOCEntry] = []
        for link in links {
            let id = counter
            counter += 1
            let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty {
                result.append(EPUBTOCEntry(id: id, title: title, link: link, depth: depth))
            }
            result.append(contentsOf: flatten(link.children, depth: depth + 1, counter: &counter))
        }
        return result
    }
}

/// EPUB 目录列表：轻点章节由导航器跳转并关闭。
struct EPUBContents: View {
    let entries: [EPUBTOCEntry]
    let goTo: (ReadiumShared.Link) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "这本书没有目录",
                        systemImage: "list.bullet",
                        description: Text("EPUB 未提供内置目录。")
                    )
                } else {
                    List(entries) { entry in
                        Button {
                            goTo(entry.link)
                            dismiss()
                        } label: {
                            Text(entry.title)
                                .font(entry.depth == 0 ? .headline : .body)
                                .padding(.leading, CGFloat(min(entry.depth, 4)) * Spacing.md)
                                .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}
