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

struct ImportedBookMetadata {
    let title: String
    let author: String
    let format: BookFormat
    let storedFileName: String
    let coverFileName: String?
    let pageCount: Int?
}

@MainActor
struct BookImportService {
    func importBook(from sourceURL: URL) async throws -> ImportedBookMetadata {
        guard let format = BookFormat(rawValue: sourceURL.pathExtension.lowercased()) else {
            throw BookImportError.unsupportedFormat
        }

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let fileManager = FileManager.default
        let booksDirectory = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appending(path: "Books", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: booksDirectory, withIntermediateDirectories: true)

        var title = sourceURL.deletingPathExtension().lastPathComponent
        var author = ""
        var pageCount: Int?
        var coverFileName: String?

        if format == .pdf {
            guard let document = PDFDocument(url: sourceURL) else { throw BookImportError.unableToReadPDF }
            title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String ?? title
            author = document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String ?? ""
            pageCount = document.pageCount
        }

        let storedFileName = "\(UUID().uuidString).\(format.rawValue)"
        let destinationURL = booksDirectory.appending(path: storedFileName)
        var coverURL: URL?
        var importCompleted = false
        defer {
            if !importCompleted {
                try? fileManager.removeItem(at: destinationURL)
                if let coverURL { try? fileManager.removeItem(at: coverURL) }
            }
        }
        try fileManager.copyItem(at: sourceURL, to: destinationURL)

        if format == .epub {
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
                coverURL = destinationCoverURL
                coverFileName = filename
            }
        }

        let importedBook = ImportedBookMetadata(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? sourceURL.deletingPathExtension().lastPathComponent
                : title,
            author: author,
            format: format,
            storedFileName: storedFileName,
            coverFileName: coverFileName,
            pageCount: pageCount
        )
        importCompleted = true
        return importedBook
    }
}
