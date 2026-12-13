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

    func importBook(from sourceURL: URL, knownFingerprint: String? = nil) async throws -> ImportedBookMetadata {
        guard let format = BookFormat(rawValue: sourceURL.pathExtension.lowercased()) else {
            throw BookImportError.unsupportedFormat
        }

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let fileManager = FileManager.default
        let booksDirectory = try BookStorage.directory(createIfNeeded: true)

        // 导入前先算内容指纹，书架用它做重复导入判断。
        let fingerprint: String?
        if let knownFingerprint {
            fingerprint = knownFingerprint
        } else {
            fingerprint = try? await Task.detached(priority: .userInitiated) {
                try BookFingerprint.make(for: sourceURL)
            }.value
        }

        var title = sourceURL.deletingPathExtension().lastPathComponent
        var author = ""
        var pageCount: Int?
        var coverFileName: String?

        let storedFileName = "\(UUID().uuidString).\(format.rawValue)"
        let destinationURL = booksDirectory.appending(path: storedFileName)
        var generatedCoverURL: URL?
        var importCompleted = false
        defer {
            if !importCompleted {
                try? fileManager.removeItem(at: destinationURL)
                if let generatedCoverURL { try? fileManager.removeItem(at: generatedCoverURL) }
            }
        }

        // 大文件复制放到后台，避免导入时卡住界面。
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        }.value

        switch format {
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
            format: format,
            storedFileName: storedFileName,
            coverFileName: coverFileName,
            pageCount: pageCount,
            contentFingerprint: fingerprint
        )
        importCompleted = true
        return importedBook
    }

    /// 为已导入但还没有封面的 PDF 补一张缩略封面。返回封面文件名。
    func backfillCover(for book: Book) async -> String? {
        guard book.format == .pdf, book.coverFileName == nil,
              let url = try? BookStorage.fileURL(named: book.storedFileName),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? coverService.makePDFCover(for: url)
    }
}
