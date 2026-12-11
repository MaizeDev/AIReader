import SwiftUI

struct BookDetailView: View {
    let book: Book

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(red: 0.25, green: 0.36, blue: 0.31))
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(book.format.displayName.uppercased())
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.72))
                            Text(book.title)
                                .font(.system(.title, design: .serif, weight: .semibold))
                                .foregroundStyle(.white)
                            if !book.author.isEmpty {
                                Text(book.author)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                        }
                        .padding(24)
                    }
                    .aspectRatio(0.78, contentMode: .fit)
                    .frame(maxWidth: 260)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    Label("已保存在此设备", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(Color(red: 0.25, green: 0.39, blue: 0.30))
                    Text(book.pageCount.map { "共 \($0) 页" } ?? "书籍文件可离线使用。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)

                NavigationLink {
                    BookReaderView(book: book)
                } label: {
                    Label("开始阅读", systemImage: "book.open")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.25, green: 0.39, blue: 0.30))
            }
            .padding(24)
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
