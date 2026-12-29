import SwiftData
import XCTest

@testable import AIReader

@MainActor
final class BookSchemaTests: XCTestCase {
    func testVersionedSchemaDeclaresExpectedVersionAndModels() {
        XCTAssertEqual(AIReaderSchemaV1.versionIdentifier, Schema.Version(1, 0, 0))
        let names = Set(AIReaderSchemaV1.models.map { String(describing: $0) })
        XCTAssertEqual(names, ["Book", "PDFInk"])
        XCTAssertEqual(AIReaderMigrationPlan.schemas.count, 1)
        XCTAssertTrue(AIReaderMigrationPlan.schemas[0] == AIReaderSchemaV1.self)
        XCTAssertTrue(AIReaderMigrationPlan.stages.isEmpty)
    }

    func testInMemoryContainerBuiltFromVersionedSchemaAndMigrationPlanPersistsBookAndInk() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: AIReaderSchemaV1.self),
            migrationPlan: AIReaderMigrationPlan.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        XCTAssertEqual(container.schema.version, Schema.Version(1, 0, 0))

        let context = ModelContext(container)
        let book = Book(title: "版本化样书", format: .pdf, storedFileName: "sample.pdf")
        context.insert(book)
        let ink = PDFInk(pageIndex: 2, data: Data([1, 2, 3]))
        book.pdfInk.append(ink)
        try context.save()

        let verification = ModelContext(container)
        let restored = try XCTUnwrap(verification.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(restored.title, "版本化样书")
        XCTAssertEqual(restored.pdfInk.map(\.pageIndex), [2])
        XCTAssertEqual(restored.pdfInk.first?.data, Data([1, 2, 3]))
    }

    func testStoreCreatedByLegacyUnversionedContainerOpensWithVersionedContainer() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "AIReaderSchemaTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "Legacy.store")

        // 模拟旧版 App 的未版本化容器写入的数据。
        let legacy = try ModelContainer(
            for: Book.self,
            configurations: ModelConfiguration(url: storeURL)
        )
        let legacyContext = ModelContext(legacy)
        let legacyBook = Book(title: "旧书", format: .txt, storedFileName: "old.txt")
        legacyContext.insert(legacyBook)
        legacyBook.pdfInk.append(PDFInk(pageIndex: 0, data: Data([9])))
        try legacyContext.save()

        // 新版容器使用版本化 Schema + 迁移计划直接打开，无需迁移阶段。
        let versioned = try ModelContainer(
            for: Schema(versionedSchema: AIReaderSchemaV1.self),
            migrationPlan: AIReaderMigrationPlan.self,
            configurations: ModelConfiguration(url: storeURL)
        )
        let context = ModelContext(versioned)
        let books = try context.fetch(FetchDescriptor<Book>())
        XCTAssertEqual(books.map(\.title), ["旧书"])
        XCTAssertEqual(books.first?.pdfInk.map(\.pageIndex), [0])
    }
}
