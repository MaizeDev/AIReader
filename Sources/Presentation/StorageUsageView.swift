import SwiftUI

struct StorageUsageView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var usage = BookStorageUsage()
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            List {
                Section("本机书籍") {
                    if loadFailed {
                        Text("无法读取存储目录")
                            .foregroundStyle(.secondary)
                    } else {
                        LabeledContent("书籍目录文件", value: usage.formattedSize)
                        LabeledContent("文件数量", value: "\(usage.fileCount)")
                        Text("统计本机书籍目录中的全部文件，可能包含待自动清理的残留文件。移除书籍请在书架中选择后操作。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("存储空间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                loadFailed = false
                guard let usage = BookStorageUsageService.snapshot() else {
                    loadFailed = true
                    return
                }
                self.usage = usage
            }
        }
    }
}
