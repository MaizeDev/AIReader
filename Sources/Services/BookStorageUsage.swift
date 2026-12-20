import Foundation

struct BookStorageUsage: Equatable, Sendable {
    var fileCount = 0
    var bytes: Int64 = 0

    var formattedSize: String {
        guard bytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

enum BookStorageUsageService {
    static func snapshot(directory: URL? = nil) -> BookStorageUsage {
        let resolvedDirectory = directory ?? (try? BookStorage.directory())
        guard let resolvedDirectory,
              let files = try? FileManager.default.contentsOfDirectory(
                at: resolvedDirectory,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
              ) else { return BookStorageUsage() }

        return files.reduce(into: BookStorageUsage()) { usage, file in
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { return }
            usage.fileCount += 1
            usage.bytes += Int64(values.fileSize ?? 0)
        }
    }
}
