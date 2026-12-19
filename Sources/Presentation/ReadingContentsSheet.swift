import SwiftUI

struct ReaderContentsRow: Identifiable {
    let id: UUID
    let title: String
    let target: ReaderPosition?
    let page: Int?
    var indent: CGFloat = 0
    var subtitle: String?
}

struct ReadingContentsSheet: View {
    private enum Tab: String, CaseIterable { case chapters = "章节", bookmarks = "书签", highlights = "高亮" }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tab = Tab.chapters
    let title: String
    let current: Int
    let count: Int
    let isPosition: Bool
    let loading: Bool
    let chapters: [ReaderContentsRow]
    let bookmarks: [ReaderContentsRow]
    let highlights: [ReaderContentsRow]
    let select: (ReaderPosition) -> Void
    let removeBookmark: (UUID) -> Void
    let removeHighlight: (UUID) -> Void

    private var rows: [ReaderContentsRow] {
        switch tab {
        case .chapters: chapters
        case .bookmarks: bookmarks
        case .highlights: highlights
        }
    }

    private var activeID: UUID? {
        guard tab == .chapters else { return nil }
        return chapters.last { ($0.page ?? Int.max) <= current }?.id
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.xs) {
                Picker("目录", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Spacing.lg)
                if rows.isEmpty {
                    if loading && tab == .chapters {
                        ProgressView("正在整理章节…").frame(maxHeight: .infinity)
                    } else {
                        ContentUnavailableView("暂无\(tab.rawValue)", systemImage: tab == .highlights ? "highlighter" :
                            (tab == .bookmarks ? "bookmark" : "book.closed"))
                    }
                } else {
                    let active = activeID
                    ScrollViewReader { proxy in
                        List(rows) { row in
                            rowView(row, selected: row.id == active)
                                .id(row.id)
                                .swipeActions {
                                    switch tab {
                                    case .bookmarks:
                                        Button("删除", systemImage: "trash", role: .destructive) { removeBookmark(row.id) }
                                    case .highlights:
                                        Button("删除", systemImage: "trash", role: .destructive) { removeHighlight(row.id) }
                                    case .chapters: EmptyView()
                                    }
                                }
                        }
                        .listStyle(.plain)
                        .onChange(of: active, initial: true) { _, id in
                            if let id { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭目录", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(title).font(.headline).lineLimit(1)
                        if count > 0 {
                            Text(ReaderProgressBar.label(for: current, count: count, isPosition: isPosition))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            }
        }
    }

    private func rowView(_ row: ReaderContentsRow, selected: Bool) -> some View {
        Button {
            if let target = row.target { select(target); dismiss() }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(row.title).lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                        .fontWeight(tab == .chapters && row.indent == 0 ? .medium : .regular)
                    if let subtitle = row.subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }.padding(.leading, row.indent)
                Spacer(minLength: 0)
                if let page = row.page {
                    Text(isPosition ? "位置 \(page + 1)" : "\(page + 1)")
                        .foregroundStyle(.secondary)
                }
                else if row.target == nil { Image(systemName: "location.slash").accessibilityLabel("无法定位") }
            }
            .frame(minHeight: Spacing.minimumTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(row.target == nil)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .listRowBackground(RoundedRectangle(cornerRadius: 16).fill(.primary.opacity(selected ? 0.09 : 0))
            .padding(.horizontal, Spacing.xs))
    }
}
