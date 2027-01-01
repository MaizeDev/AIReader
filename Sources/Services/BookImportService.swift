import Foundation
import PDFKit
import UIKit

enum BookImportError: LocalizedError {
    case unsupportedFormat
    case unableToReadPDF
    case passwordProtectedPDF

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            "请选择 EPUB、PDF 或 TXT 文件。"
        case .unableToReadPDF:
            "无法读取这个 PDF 文件。请确认文件未损坏。"
        case .passwordProtectedPDF:
            "这个 PDF 受密码保护，暂时无法添加。"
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
    var defaults: UserDefaults = .standard
    var directory: () throws -> URL = { try BookStorage.directory(createIfNeeded: true) }
    var removeFile: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }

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
        try Task.checkCancellation()
        guard let format = BookFormat(rawValue: sourceURL.pathExtension.lowercased()) else {
            throw BookImportError.unsupportedFormat
        }
        let booksDirectory = try directory()
        let storedFileName = "\(UUID().uuidString).\(format.rawValue)"
        let destinationURL = booksDirectory.appending(path: storedFileName)
        guard !FileManager.default.fileExists(atPath: destinationURL.path) else {
            throw CocoaError(.fileWriteFileExists)
        }
        try BookImportCommitter.beginImportCopy(storedFileName, in: defaults)

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }
        do {
            let fingerprint = try await Task.detached(priority: .userInitiated) {
                try BookFingerprint.copyAndFingerprint(from: sourceURL, to: destinationURL)
            }.value
            try Task.checkCancellation()
            return StagedImport(
                sourceURL: sourceURL,
                format: format,
                storedFileName: storedFileName,
                destinationURL: destinationURL,
                fingerprint: fingerprint
            )
        } catch {
            removeCopy(at: destinationURL)
            throw error
        }
    }

    /// 发现重复时丢掉已复制的文件。
    func discard(_ staged: StagedImport) {
        removeCopy(at: staged.destinationURL)
    }

    private func removeCopy(at url: URL) {
        BookImportCommitter.endImportCopy(url.lastPathComponent)
        do {
            try removeFile(url)
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
            return
        } catch {
            BookImportCommitter.recordPendingCleanup(url.lastPathComponent, in: defaults)
        }
    }

    /// 第二步：读取书名、作者、封面。失败时会清理已复制的文件。
    func finish(_ staged: StagedImport) async throws -> ImportedBookMetadata {
        let destinationURL = staged.destinationURL
        let sourceURL = staged.sourceURL

        var title = sourceURL.deletingPathExtension().lastPathComponent
        var author = ""
        var pageCount: Int?
        var coverFileName: String?
        var generatedCoverURL: URL?
        var importCompleted = false
        func storeCover(_ data: Data) throws -> String {
            let name = "\(UUID().uuidString).jpg"
            let url = destinationURL.deletingLastPathComponent().appending(component: name)
            guard !FileManager.default.fileExists(atPath: url.path) else {
                throw CocoaError(.fileWriteFileExists)
            }
            try BookImportCommitter.beginImportCopy(name, in: defaults)
            // 写入失败也保留可核对的归属，交给现有失败清理路径。
            generatedCoverURL = url
            try data.write(to: url, options: .atomic)
            return name
        }
        defer {
            if !importCompleted {
                removeCopy(at: destinationURL)
                if let generatedCoverURL { removeCopy(at: generatedCoverURL) }
            }
        }
        try Task.checkCancellation()

        switch staged.format {
        case .pdf:
            let pdfMetadata = try await Task.detached(priority: .userInitiated) { () throws -> (String?, String, Int) in
                guard let document = PDFDocument(url: destinationURL) else {
                    throw BookImportError.unableToReadPDF
                }
                guard !document.isLocked else { throw BookImportError.passwordProtectedPDF }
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
            if let data = coverService.makePDFCoverJPEG(for: destinationURL) {
                do {
                    coverFileName = try storeCover(data)
                } catch {
                    if let generatedCoverURL { removeCopy(at: generatedCoverURL) }
                    generatedCoverURL = nil
                }
            }

        case .epub:
            let metadata = try await ReadiumPublicationService().importMetadata(for: destinationURL)
            if let epubTitle = metadata.title, !epubTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = epubTitle
            }
            author = metadata.authors.joined(separator: "、")
            if let data = metadata.coverJPEG {
                coverFileName = try storeCover(data)
            }

        case .txt:
            _ = try await ReaderFile.text(at: destinationURL)
        }
        try Task.checkCancellation()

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
}
