import Foundation
import PDFKit
import UIKit

enum BookImportError: LocalizedError {
    case unsupportedFormat
    case unableToReadPDF

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            "请选择 EPUB、PDF 或 TXT 文件。"
        case .unableToReadPDF:
            "无法读取这个 PDF 文件。请确认文件未损坏或受密码保护。"
        }
    }
}

struct ImportedBookMetadata: Sendable {
    let title: String
    let author: String
    let format: BookFormat
    let storedFileName: String
    let coverFileName: String?
    let pageCount: Int?
    let contentFingerprint: String?
}

/// 已复制进 App、已算好指纹，但还没解析内容的书。
struct StagedImport: Sendable {
    let sourceURL: URL
    let format: BookFormat
    let storedFileName: String
    let destinationURL: URL
    let fingerprint: String?
}

@MainActor
struct BookImportService {
    private let coverService = BookCoverService()

    func contentFingerprint(for sourceURL: URL) async throws -> String {
        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }
        return try await Task.detached(priority: .userInitiated) {
            try BookFingerprint.make(for: sourceURL)
        }.value
    }

    /// 让系统提前开始下载这些 iCloud 文件，后面逐本处理时就不用再等。
    func startDownloads(for urls: [URL]) {
        for url in urls {
            let hasAccess = url.startAccessingSecurityScopedResource()
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }
    }

    /// 第一步：把源文件复制进 App，同时算内容指纹（只读一遍）。还没解析书籍内容。
    func stage(from sourceURL: URL) async throws -> StagedImport {
        guard let format = BookFormat(rawValue: sourceURL.pathExtension.lowercased()) else {
            throw BookImportError.unsupportedFormat
        }
        let booksDirectory = try BookStorage.directory(createIfNeeded: true)
        let storedFileName = "\(UUID().uuidString).\(format.rawValue)"
        let destinationURL = booksDirectory.appending(path: storedFileName)

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }
        do {
            let fingerprint = try await Task.detached(priority: .userInitiated) {
                try BookFingerprint.copyAndFingerprint(from: sourceURL, to: destinationURL)
            }.value
            return StagedImport(
                sourceURL: sourceURL,
                format: format,
                storedFileName: storedFileName,
                destinationURL: destinationURL,
                fingerprint: fingerprint
            )
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
    }

    /// 发现重复时丢掉已复制的文件。
    func discard(_ staged: StagedImport) {
        try? FileManager.default.removeItem(at: staged.destinationURL)
    }

    /// 第二步：读取书名、作者、封面。失败时会清理已复制的文件。
    func finish(_ staged: StagedImport) async throws -> ImportedBookMetadata {
        let fileManager = FileManager.default
        let booksDirectory = try BookStorage.directory(createIfNeeded: true)
        let destinationURL = staged.destinationURL
        let sourceURL = staged.sourceURL

        var title = sourceURL.deletingPathExtension().lastPathComponent
        var author = ""
        var pageCount: Int?
        var coverFileName: String?
        var generatedCoverURL: URL?
        var importCompleted = false
        defer {
            if !importCompleted {
                try? fileManager.removeItem(at: destinationURL)
                if let generatedCoverURL { try? fileManager.removeItem(at: generatedCoverURL) }
            }
        }

        switch staged.format {
        case .pdf:
            let pdfMetadata = try await Task.detached(priority: .userInitiated) { () throws -> (String?, String, Int) in
                guard let document = PDFDocument(url: destinationURL) else {
                    throw BookImportError.unableToReadPDF
                }
                guard !document.isLocked else { throw PDFDocumentServiceError.passwordProtected }
                let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
                let author = document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
                return (title, author ?? "", document.pageCount)
            }.value
            if let pdfTitle = pdfMetadata.0, !pdfTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = pdfTitle
            }
            author = pdfMetadata.1
            pageCount = pdfMetadata.2
            // 渲染第一页作为缩略封面，取代灰蓝占位卡。
            if let name = try? coverService.makePDFCover(for: destinationURL) {
                coverFileName = name
                generatedCoverURL = try? BookStorage.fileURL(named: name)
            }

        case .epub:
            let session = try await ReadiumPublicationService().makeEPUBReader(for: destinationURL, savedLocation: nil)
            let metadata = session.publication.metadata
            if let epubTitle = metadata.title, !epubTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = epubTitle
            }
            author = metadata.authors.map(\.name).joined(separator: "、")
            if let image = try? await session.publication.cover().get(),
               let data = image.jpegData(compressionQuality: 0.85) {
                let filename = "\(UUID().uuidString).jpg"
                let destinationCoverURL = booksDirectory.appending(path: filename)
                try data.write(to: destinationCoverURL, options: .atomic)
                generatedCoverURL = destinationCoverURL
                coverFileName = filename
            }

        case .txt:
            break
        }

        let importedBook = ImportedBookMetadata(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? sourceURL.deletingPathExtension().lastPathComponent
                : title,
            author: author,
            format: staged.format,
            storedFileName: staged.storedFileName,
            coverFileName: coverFileName,
            pageCount: pageCount,
            contentFingerprint: staged.fingerprint
        )
        importCompleted = true
        return importedBook
    }

    /// 单本导入（复制 + 解析）。批量导入请用 `BookBatchImporter`。
    func importBook(from sourceURL: URL, knownFingerprint: String? = nil) async throws -> ImportedBookMetadata {
        let staged = try await stage(from: sourceURL)
        return try await finish(staged)
    }

    /// 为已导入但还没有封面的 PDF 补一张缩略封面。返回封面文件名。
    func backfillCover(for book: Book) async -> String? {
        guard book.format == .pdf, book.coverFileName == nil,
              let url = try? BookStorage.fileURL(named: book.storedFileName),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? coverService.makePDFCover(for: url)
    }
}
