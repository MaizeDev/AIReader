import Foundation
import SwiftData

/// 当前 SwiftData 存储的版本化 Schema。
///
/// `Book` 与 `PDFInk` 保持顶层 `@Model` 声明，仅在 Schema 中列出类型；
/// 两者互相引用（`Book.pdfInk` 与 `PDFInk.book`），无需迁移阶段即可被同一 Schema 收录。
/// 当前落地版本与早期未版本化的 `ModelContainer(for: Book.self)` 存储结构一致，
/// 只是补上版本标识与迁移计划入口；本次不改变任何字段，因此已有数据零迁移。
enum AIReaderSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [Book.self, PDFInk.self]
    }
}

/// 从 V1 开始的 SwiftData 迁移计划。
///
/// 未来新增版本时，在 `schemas` 末尾追加新版本，并在 `stages` 中按顺序补充
/// `.lightweight(fromVersion:toVersion:)` 或 `.custom(...)` 阶段。
enum AIReaderMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [AIReaderSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
