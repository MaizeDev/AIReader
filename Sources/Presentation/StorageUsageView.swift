import SwiftUI

struct StorageUsageView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var usage = BookStorageUsage()

    var body: some View {
        NavigationStack {
            List {
                Section("本机书籍") {
                    LabeledContent("书籍与封面", value: usage.formattedSize)
                    LabeledContent("文件数量", value: "\(usage.fileCount)")
                    Text("书籍和封面保存在本机。移除书籍请在书架中选择后操作。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("存储空间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { usage = BookStorageUsageService.snapshot() }
        }
    }
}
