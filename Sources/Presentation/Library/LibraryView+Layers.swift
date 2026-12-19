import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 书架页面的修饰符分层（拆开是为了避免编译器类型检查超时）。
extension LibraryView {
    // 修饰符链拆成几段，避免编译器类型检查超时。
    var shelfContent: some View {
        Group {
            if books.isEmpty {
                ViewThatFits(in: .vertical) {
                    emptyLibrary
                    ScrollView { emptyLibrary }
                }
            } else {
                bookshelf
            }
        }
        .background(Palette.canvas.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let importProgress {
                importProgressBanner(importProgress)
                    .padding(.bottom, Spacing.lg)
            }
        }
        .task { removalCleanup = LibraryRemovalCleanup.retry(in: modelContext) }
        .safeAreaInset(edge: .bottom) {
            if removalCleanup != .complete {
                Button(action: retryRemovalCleanup) {
                    Group {
                        if case .pending(let count) = removalCleanup {
                            Text("还有 \(count) 个文件待清理，重试清理")
                        } else {
                            Text("无法更新移除清单，重试清理")
                        }
                    }
                    .font(Typography.detailBody)
                    .frame(maxWidth: .infinity, minHeight: Spacing.minimumTouch)
                    .contentShape(Rectangle())
                }
                .padding(.horizontal, Spacing.screenMargin)
                .background(Palette.canvas)
            }
        }
        .navigationTitle("书架")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbarVisibility(isSelecting ? .hidden : .automatic, for: .tabBar)
        .toolbar {
            if isSelecting {
                selectionToolbar
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入书籍", systemImage: "plus")
                    }
                    .tint(Palette.accent)
                    .accessibilityHint("从文件中选择 EPUB、PDF 或 TXT")
                }

                ToolbarSpacer(.fixed, placement: .topBarTrailing)

                ToolbarItem(placement: .topBarTrailing) {
                    libraryOptionsMenu
                }
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.epub, .pdf, .plainText],
            allowsMultipleSelection: true,
            onCompletion: handleImport
        )
    }

    func withAlerts(_ content: some View) -> some View {
        content
        .alert("操作失败", isPresented: importErrorPresented) {
            Button("好", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "请稍后重试。")
        }
        .alert("这本书已经在书架上了", isPresented: duplicateMessagePresented) {
            Button("好", role: .cancel) { duplicateMessage = nil }
        } message: {
            Text(duplicateMessage ?? "")
        }
    }

    func withDialogs(_ content: some View) -> some View {
        content
        .alert("新建分组", isPresented: $isCreatingSelectionGroup) {
            TextField("分组名称", text: $selectionGroupName)
            Button("创建并添加") {
                let name = ShelfGroupRules.uniqueName(selectionGroupName, existing: groups.map(\.name))
                let group = ShelfGroup(name: name, sortIndex: ShelfGroupRules.nextSortIndex(for: groups))
                moveSelection(to: group, create: true)
            }
            .disabled(ShelfGroupRules.normalizedName(selectionGroupName) == nil)
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("移除这 \(pendingRemoval.count) 本书？", isPresented: removalConfirmationPresented,
                            titleVisibility: .visible, presenting: pendingRemoval) { targets in
            Button("移除书籍及其阅读数据", role: .destructive) { removeBooks(targets) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("将从此设备移除所选书籍的文件、阅读进度和书签。此操作无法撤销。")
        }
    }

    func withNavigation(_ content: some View) -> some View {
        content
        .navigationDestination(item: $selectedBook) { book in
            if reduceMotion {
                BookReaderView(book: book)
            } else {
                BookReaderView(book: book)
                    .navigationTransition(.zoom(sourceID: book.id, in: bookTransition))
            }
        }
        .sheet(isPresented: $isShowingStorage) {
            StorageSettingsView()
        }
        .sheet(isPresented: importReportPresented) {
            if let importReport {
                ImportReportView(report: importReport)
            }
        }
        .task {
            openDebugReaderIfRequested()
            openDebugStorageIfRequested()
            openDebugImportReportIfRequested()
        }
    }
}
