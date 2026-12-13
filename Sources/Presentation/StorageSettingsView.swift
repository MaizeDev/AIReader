import SwiftUI

/// 存储与缓存管理。
///
/// 只提供「可再生成数据」的清理入口：解析缓存和朗读音频。
/// 书籍文件、阅读进度、书签都不在这里删除——删书要走书架的移除流程。
struct StorageSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var usage: StorageUsage?
    @State private var isBusy = false
    @State private var errorMessage: String?

    private let service = StorageUsageService()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let usage {
                        row(title: "书籍文件", value: usage.books.formattedSize)
                        Text("书籍与封面保存在本机，删除请到书架长按这本书。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                } header: {
                    Text("本机书籍")
                }

                Section {
                    if let usage {
                        row(title: "解析缓存", value: usage.parsedCache.formattedSize)
                        Text("打开过的书的段落与句子索引。清除后首次打开会重新解析。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            clear(.parsedCache)
                        } label: {
                            Label("清除解析缓存", systemImage: "trash")
                        }
                        .disabled(isBusy || usage.parsedCache.isEmpty)
                    }
                } header: {
                    Text("解析缓存")
                }

                Section {
                    if let usage {
                        row(title: "朗读音频", value: usage.audioCache.formattedSize)
                        Text("已缓存的句子音频，清除后需要时会重新合成。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            clear(.audioCache)
                        } label: {
                            Label("清除朗读音频", systemImage: "trash")
                        }
                        .disabled(isBusy || usage.audioCache.isEmpty)
                    }
                } header: {
                    Text("朗读音频")
                }
            }
            .navigationTitle("存储与缓存")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await refresh() }
            .alert("清理失败", isPresented: errorPresented) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "请稍后重试。")
            }
        }
    }

    private enum ClearTarget {
        case parsedCache
        case audioCache
    }

    private func row(title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: Spacing.sm)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(value)
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    @MainActor
    private func refresh() async {
        let snapshot = await Task.detached(priority: .userInitiated) {
            service.snapshot()
        }.value
        usage = snapshot
    }

    private func clear(_ target: ClearTarget) {
        isBusy = true
        Task { @MainActor in
            await Task.detached(priority: .userInitiated) {
                switch target {
                case .parsedCache: service.clearParsedCache()
                case .audioCache: service.clearAudioCache()
                }
            }.value
            isBusy = false
            await refresh()
        }
    }
}
