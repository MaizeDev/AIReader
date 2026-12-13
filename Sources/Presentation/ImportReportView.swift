import SwiftUI

/// 多选导入的结果清单。
///
/// 逐本列出「已导入 / 已在书架 / 失败（原因）」，失败项用系统图标区分，
/// 长标题与长错误信息允许换行，不截断成看不懂的一行。
struct ImportReportView: View {
    @Environment(\.dismiss) private var dismiss
    let report: ImportReport

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(report.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if !report.importedTitles.isEmpty {
                    Section("已导入") {
                        ForEach(Array(report.importedTitles.enumerated()), id: \.offset) { _, title in
                            Label(title, systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.primary)
                                .accessibilityLabel("已导入，\(title)")
                        }
                    }
                }

                if !report.duplicates.isEmpty {
                    Section("已在书架") {
                        ForEach(Array(report.duplicates.enumerated()), id: \.offset) { _, title in
                            Label(title, systemImage: "books.vertical.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("已在书架，\(title)")
                        }
                    }
                }

                if !report.failures.isEmpty {
                    Section("失败") {
                        ForEach(Array(report.failures.enumerated()), id: \.offset) { _, failure in
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Label(failure.fileName, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.primary)
                                Text(failure.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("导入失败，\(failure.fileName)，\(failure.reason)")
                        }
                    }
                }
            }
            .navigationTitle(report.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
