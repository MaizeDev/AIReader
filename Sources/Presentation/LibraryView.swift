import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum ShelfLayout: String {
    case grid
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.importedAt, order: .reverse) private var books: [Book]

    @State private var isImporting = false
    @State private var importProgress: (completed: Int, total: Int)?
    @State private var importReport: ImportReport?
    @State private var importError: String?

    private let columns = [
        GridItem(
            .adaptive(minimum: Spacing.gridMinimumItemWidth, maximum: 220),
            spacing: Spacing.gridColumn,
            alignment: .top
        )
    ]

    var body: some View {
        NavigationStack {
            Group {
                if books.isEmpty {
                    ContentUnavailableView {
                        Label("书架还是空的", systemImage: "books.vertical")
                    } description: {
                        Text("点击右上角的加号添加 EPUB、PDF 或 TXT 书籍。")
                    } actions: {
                        Button("添加书籍", systemImage: "plus") {
                            isImporting = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.gridRow) {
                            ForEach(books) { book in
                                BookShelfItem(book: book)
                            }
                        }
                        .padding(.horizontal, Spacing.screenMargin)
                        .padding(.top, Spacing.md)
                        .padding(.bottom, Spacing.xl)
                    }
                }
            }
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("书架")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加书籍", systemImage: "plus") {
                        isImporting = true
                    }
                    .tint(Palette.accent)
                    .accessibilityHint("从文件中选择 EPUB、PDF 或 TXT")
                }
            }
            .overlay(alignment: .bottom) {
                if let importProgress {
                    ProgressView("正在导入 \(importProgress.completed)/\(importProgress.total)")
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(Palette.canvas, in: Capsule())
                        .shadow(color: Palette.coverShadow, radius: 12, x: 0, y: 4)
                        .padding(.bottom, Spacing.lg)
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.epub, .pdf, .plainText],
                allowsMultipleSelection: true,
                onCompletion: handleImport
            )
            .sheet(isPresented: reportPresented) {
                if let importReport {
                    ImportReportView(report: importReport)
                }
            }
            .alert("导入失败", isPresented: errorPresented) {
                Button("好", role: .cancel) { importError = nil }
            } message: {
                Text(importError ?? "请稍后重试。")
            }
        }
        .tint(Palette.accent)
    }

    private var reportPresented: Binding<Bool> {
        Binding(
            get: { importReport != nil },
            set: { if !$0 { importReport = nil } }
        )
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                await importBooks(urls)
            }
        }
    }

    @MainActor
    private func importBooks(_ urls: [URL]) async {
        importProgress = (0, urls.count)
        let knownFingerprints = Set(books.compactMap(\.contentFingerprint))
        let outcomes = await BookBatchImporter().run(
            urls: urls,
            knownFingerprints: knownFingerprints,
            onProgress: { completed in
                importProgress = (completed, urls.count)
            }
        )
        importReport = await BookImportCommitter().commit(
            outcomes,
            in: modelContext,
            checkingLegacyBooks: books
        )
        importProgress = nil
    }
}
