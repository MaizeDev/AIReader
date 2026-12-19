import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class LibraryRemovalTests: XCTestCase {
    private let fm = FileManager.default

    private func storeURL() throws -> URL {
        let folder = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appending(path: "books.store")
    }

    private func open(_ url: URL, writable: Bool = true) throws -> ModelContainer {
        try ModelContainer(for: Book.self, ReadingProgress.self, ListeningProgress.self, ReadingBookmark.self,
                           ProcessingTask.self, configurations: ModelConfiguration(url: url, allowsSave: writable))
    }

    private func makeBook() -> Book {
        Book(title: "原名", format: .txt, storedFileName: "\(UUID()).txt", coverFileName: "\(UUID()).jpg")
    }

    private enum File: Int, CaseIterable { case text, cover, parsed, highlights }

    private func seed(_ book: Book, in context: ModelContext) throws -> [URL] {
        let root = try BookStorage.directory(createIfNeeded: true)
        let source = root.appending(component: book.storedFileName)
        let cover = root.appending(component: try XCTUnwrap(book.coverFileName))
        let cache = PublicationDocumentCacheService()
        let highlights = try ReaderHighlightStore(bookID: book.id)
        let files = [source, cover, cache.directoryURL.appending(component: "\(book.id).plist"), highlights.url]
        addTeardownBlock {
            for url in files {
                try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: url.path)
                try? FileManager.default.removeItem(at: url)
            }
        }
        try Data("自制样本".utf8).write(to: source)
        try Data([2]).write(to: cover)
        try fm.createDirectory(at: cache.directoryURL, withIntermediateDirectories: true)
        try Data([3]).write(to: files[File.parsed.rawValue])
        try highlights.save([ReaderHighlight(excerpt: "标注", location: .epub(locator: "位置"))])
        context.insert(book)
        let sentence = Sentence(id: UUID(), orderIndex: 0, originalText: "测试", languageCode: "zh-CN",
                                sourceLocator: "chapter", sourceUTF16Offset: 0, sourceUTF16Length: 2,
                                segmentationVersion: Sentence.segmentationVersion)
        context.insert(ListeningProgress(bookID: book.id, sentence: sentence))
        context.insert(ReadingProgress(bookID: book.id, txtParagraphIndex: 7))
        context.insert(ReadingBookmark(bookID: book.id, title: "书签"))
        context.insert(ProcessingTask(bookID: book.id, kind: .documentParsing))
        try context.save()
        return files
    }

    func testReadOnlyStorePreservesAllFilesRecordsAndUnrelatedEdits() throws {
        let url = try storeURL()
        let files = try autoreleasepool {
            let context = ModelContext(try open(url))
            context.insert(makeBook())
            let target = makeBook()
            target.title = "移除"
            return try seed(target, in: context)
        }
        let before = try files.map { try Data(contentsOf: $0) }
        let shared = ModelContext(try open(url, writable: false))
        let books = try shared.fetch(FetchDescriptor<Book>())
        let a = try XCTUnwrap(books.first { $0.title == "移除" })
        let b = try XCTUnwrap(books.first { $0.title == "原名" })
        b.title = "未保存"
        XCTAssertThrowsError(try LibraryRemoval.remove([a], in: shared))
        let check = ModelContext(shared.container)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<Book>()), 2)
        XCTAssertEqual(try check.fetch(FetchDescriptor<ReadingProgress>()).first?.txtParagraphIndex, 7)
        XCTAssertEqual(try check.fetch(FetchDescriptor<ListeningProgress>()).first?.bookID, a.id)
        XCTAssertFalse(fm.fileExists(atPath: url.appendingPathExtension("pending-removal.json").path))
        XCTAssertEqual(try check.fetch(FetchDescriptor<ReadingBookmark>()).first?.title, "书签")
        XCTAssertEqual(try check.fetch(FetchDescriptor<ProcessingTask>()).first?.bookID, a.id)
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, before)
        XCTAssertEqual(b.title, "未保存")
        XCTAssertTrue(shared.hasChanges)
    }

    func testRemovalDoesNotCommitOtherEditsOrDeleteSharedCopies() throws {
        let context = ModelContext(try open(storeURL()))
        let a = makeBook()
        let b = Book(title: "保留", format: .txt, storedFileName: a.storedFileName, coverFileName: a.coverFileName)
        context.insert(b)
        let files = try seed(a, in: context)
        b.title = "未提交的改名"
        try LibraryRemoval.remove([a, a], in: context)
        XCTAssertEqual(try LibraryRemoval.remove([a], in: context), .complete)
        let remaining = try ModelContext(context.container).fetch(FetchDescriptor<Book>())
        XCTAssertEqual(remaining.map(\.title), ["保留"])
        XCTAssertEqual(b.title, "未提交的改名")
        XCTAssertTrue(context.hasChanges)
        XCTAssertEqual(files.filter { fm.fileExists(atPath: $0.path) }, Array(files.prefix(2)))
        try LibraryRemoval.remove(remaining, in: context)
        XCTAssertFalse(files.contains { fm.fileExists(atPath: $0.path) })
    }

    func testDelayedCacheWriteAfterRemovalDoesNotRecreateDeletedBooksCache() async throws {
        let container = try open(storeURL())
        let context = ModelContext(container)
        let book = makeBook()
        let other = Book(title: "共用原件", format: .txt, storedFileName: book.storedFileName)
        context.insert(other)
        let files = try seed(book, in: context)
        let source = files[File.text.rawValue]
        let document = PublicationDocument(bookID: book.id, chapters: [])
        let cache = PublicationDocumentCacheService()
        XCTAssertEqual(try LibraryRemoval.remove([book], in: context), .complete)
        // 解析已返回，写缓存任务调度在删除提交之后；同名原件仍在，不能只检查文件。
        try await cache.store(document, sourceURL: source, in: container)
        XCTAssertFalse(fm.fileExists(atPath: files[File.parsed.rawValue].path))
        XCTAssertEqual(try Data(contentsOf: source), Data("自制样本".utf8))
        let kept = PublicationDocument(bookID: other.id, chapters: [])
        defer { cache.remove(bookID: other.id) }
        try await cache.store(kept, sourceURL: source, in: container)
        XCTAssertEqual(try cache.load(bookID: other.id, sourceURL: source)?.bookID, other.id)
    }

    func testLockedSource() throws { try checkRetry([.text]) }
    func testLockedCover() throws { try checkRetry([.cover]) }
    func testLockedParsedDocument() throws { try checkRetry([.parsed]) }
    func testLockedHighlights() throws { try checkRetry([.highlights]) }
    func testLockedCacheAndHighlights() throws { try checkRetry([.parsed, .highlights]) }

    private func checkRetry(_ locked: [File]) throws {
        let url = try storeURL()
        let leftovers: [URL] = try autoreleasepool {
            let context = ModelContext(try open(url))
            let book = makeBook()
            let files = try seed(book, in: context)
            let leftovers = locked.map { files[$0.rawValue] }
            for file in leftovers {
                try fm.setAttributes([.immutable: true], ofItemAtPath: file.path)
                XCTAssertThrowsError(try fm.removeItem(at: file))
            }
            XCTAssertEqual(try LibraryRemoval.remove([book], in: context), .pending(locked.count))
            XCTAssertEqual(try ModelContext(context.container).fetchCount(FetchDescriptor<Book>()), 0)
            XCTAssertEqual(files.filter { fm.fileExists(atPath: $0.path) }, leftovers)
            return leftovers
        }
        let reopened = ModelContext(try open(url))
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: reopened), .pending(locked.count))
        for file in leftovers { try fm.setAttributes([.immutable: false], ofItemAtPath: file.path) }
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: reopened), .complete)
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: reopened), .complete)
        XCTAssertFalse(leftovers.contains { fm.fileExists(atPath: $0.path) }, "重开后无法重试清理")
    }

    func testInterruptedBeforeSaveAndReusedNamesAreCheckedAgainstCurrentStore() throws {
        let url = try storeURL()
        let context = ModelContext(try open(url))
        let book = makeBook()
        let files = try seed(book, in: context)
        let before = try files.map { try Data(contentsOf: $0) }
        let queue = try LibraryRemovalCleanup(in: context.container)
        try queue.prepare([book])
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: context), .complete)
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, before)
        for file in files { try fm.setAttributes([.immutable: true], ofItemAtPath: file.path) }
        let replacement = Book(id: book.id, title: "恢复的书", format: .txt, storedFileName: book.storedFileName,
                               coverFileName: book.coverFileName)
        XCTAssertEqual(try LibraryRemoval.remove([book], in: context), .pending(4))
        for file in files { try fm.setAttributes([.immutable: false], ofItemAtPath: file.path) }
        let writer = ModelContext(context.container)
        writer.insert(replacement)
        try writer.save()
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: context), .complete)
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, before)
    }

    func testPendingInsertDefersCleanupUntilReferenceIsSettled() throws {
        let context = ModelContext(try open(storeURL()))
        let a = makeBook()
        let files = try seed(a, in: context)
        let b = Book(title: "尚未保存", format: .txt, storedFileName: a.storedFileName)
        context.insert(b)
        XCTAssertEqual(try LibraryRemoval.remove([a], in: context), .pending(1))
        XCTAssertTrue(fm.fileExists(atPath: files[0].path))
        XCTAssertEqual(try ModelContext(context.container).fetchCount(FetchDescriptor<Book>()), 0)
        context.rollback()
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: context), .complete)
        XCTAssertFalse(fm.fileExists(atPath: files[0].path))
    }

    func testDirectoryAndSymlinkAreNeverRemovedAndMissingFilesFinishRetry() throws {
        let context = ModelContext(try open(storeURL()))
        let book = makeBook()
        let files = try seed(book, in: context)
        let folder = files[File.highlights.rawValue]
        let link = files[File.cover.rawValue]
        let child = folder.appending(component: "保留")
        try fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data([1]).write(to: child)
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: child)
        XCTAssertEqual(try LibraryRemoval.remove([book], in: context), .pending(2))
        XCTAssertEqual(try Data(contentsOf: link), Data([1]))
        try fm.removeItem(at: link)
        try fm.removeItem(at: folder)
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: context), .complete)
    }

    func testQueueWriteFailureKeepsBooksAndEarlierPendingItems() throws {
        let url = try storeURL()
        let context = ModelContext(try open(url))
        let a = makeBook(), b = makeBook()
        let first = try seed(a, in: context)[0]
        let second = try seed(b, in: context)
        try fm.setAttributes([.immutable: true], ofItemAtPath: first.path)
        XCTAssertEqual(try LibraryRemoval.remove([a], in: context), .pending(1))
        let queue = url.appendingPathExtension("pending-removal.json")
        let before = try Data(contentsOf: queue)
        try fm.setAttributes([.immutable: true], ofItemAtPath: queue.path)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: queue.path) }
        XCTAssertThrowsError(try LibraryRemoval.remove([b], in: context))
        XCTAssertEqual(try ModelContext(context.container).fetch(FetchDescriptor<Book>()).map(\.id), [b.id])
        XCTAssertTrue(second.allSatisfy { fm.fileExists(atPath: $0.path) })
        XCTAssertEqual(try Data(contentsOf: queue), before)
        try fm.setAttributes([.immutable: false], ofItemAtPath: first.path)
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: context), .unavailable)
        XCTAssertFalse(fm.fileExists(atPath: first.path))
        try fm.setAttributes([.immutable: false], ofItemAtPath: queue.path)
        XCTAssertEqual(LibraryRemovalCleanup.retry(in: context), .complete)
        XCTAssertFalse(fm.fileExists(atPath: queue.path))
    }

    func testUnreadableQueuePreventsRemoval() throws {
        let url = try storeURL()
        let context = ModelContext(try open(url))
        let book = makeBook()
        let files = try seed(book, in: context)
        let queue = url.appendingPathExtension("pending-removal.json")
        let original = Data("损坏的清单".utf8)
        try original.write(to: queue)
        XCTAssertThrowsError(try LibraryRemoval.remove([book], in: context))
        XCTAssertEqual(try ModelContext(context.container).fetchCount(FetchDescriptor<Book>()), 1)
        XCTAssertTrue(files.allSatisfy { fm.fileExists(atPath: $0.path) })
        XCTAssertEqual(try Data(contentsOf: queue), original)
    }

    func testRejectsPathOutsideBooks() throws {
        let context = ModelContext(try open(storeURL()))
        let outside = try BookStorage.directory(createIfNeeded: true).deletingLastPathComponent()
            .appending(component: "\(UUID()).txt")
        try Data([3]).write(to: outside)
        defer { try? fm.removeItem(at: outside) }
        let book = Book(title: "异常路径", format: .txt, storedFileName: "../\(outside.lastPathComponent)")
        context.insert(book)
        try context.save()
        XCTAssertThrowsError(try LibraryRemoval.remove([book], in: context))
        XCTAssertEqual(try Data(contentsOf: outside), Data([3]))
    }

    func testDeletingOneBookKeepsAudioSharedByDifferentSentences() throws {
        let context = ModelContext(try open(storeURL()))
        let a = makeBook(), b = makeBook()
        context.insert(a)
        context.insert(b)
        let text = "共同内容\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))。"
        let requests = try [a, b].map { book in
            let chapter = SourceChapter(title: "章", locator: nil, paragraphs: [.init(text: text, locator: "p")])
            let document = SentenceSegmentationService().makeDocument(bookID: book.id, chapters: [chapter])
            let sentence = try XCTUnwrap(document.chapters.first?.paragraphs.first?.sentences.first)
            context.insert(ListeningProgress(bookID: book.id, sentence: sentence))
            return TTSRequest(sentenceID: sentence.id, text: sentence.originalText, languageCode: "zh-CN", rate: 0.5)
        }
        try context.save()
        XCTAssertNotEqual(requests[0].sentenceID, requests[1].sentenceID)
        let keys = requests.map {
            AudioCacheKey(request: $0, providerID: "test", providerVersion: "1", resolvedVoiceIdentifier: nil)
        }
        XCTAssertEqual(keys[0], keys[1])
        let cache = AudioCache(totalBytes: .max)
        let stub = fm.temporaryDirectory.appending(component: UUID().uuidString)
        try Data([4]).write(to: stub)
        defer { try? fm.removeItem(at: stub); cache.remove(for: keys[0]) }
        try cache.store(audioAt: stub, for: keys[0], durationSeconds: 1)
        let audio = cache.audioURL(for: keys[0])
        let metadata = audio.appendingPathExtension("json")
        let before = try Data(contentsOf: metadata)
        try LibraryRemoval.remove([a], in: context)
        let remaining = try ModelContext(context.container).fetch(FetchDescriptor<ListeningProgress>())
        XCTAssertEqual(remaining.map(\.bookID), [b.id])
        XCTAssertEqual(cache.existingAudioURL(for: keys[1], refreshAccessTime: false), audio)
        XCTAssertEqual(try Data(contentsOf: audio), Data([4]))
        XCTAssertEqual(try Data(contentsOf: metadata), before)
    }
}
