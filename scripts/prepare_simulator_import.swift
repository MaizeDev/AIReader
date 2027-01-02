import Darwin
import Foundation

// The command always uses this log. Tests inject a sandbox log and a move closure directly.
enum SimulatorImportCleanup {
    static let deletionLog = URL(fileURLWithPath: "/Users/wheat/Desktop/删除记录.md")
    static let importComponents = ["Library", "Caches", "AIReaderSimulatorImport"]
    static let header = "\n| 本地 ISO 8601 时间（含 UTC 偏移） | 每项唯一操作编号 | 项目或工作目录 | 原始绝对路径 | 类型 | 原因 | 状态 | 废纸篓路径或说明 |\n| --- | --- | --- | --- | --- | --- | --- | --- |\n"

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    struct Identity: Equatable {
        let device: dev_t
        let inode: ino_t
        init(_ info: stat) { device = info.st_dev; inode = info.st_ino }
    }

    static func info(_ path: String) throws -> stat? {
        var value = stat()
        guard lstat(path, &value) == 0 else {
            if errno == ENOENT { return nil }
            throw Failure("无法检查路径：\(path)（errno \(errno)）")
        }
        return value
    }

    // Inspect every existing component before standardizing; never follow a symbolic link.
    static func directory(_ path: String, allowMissing: Bool = false) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard path.hasPrefix("/"), !parts.contains("."), !parts.contains("..") else {
            throw Failure("路径必须为不含 . 或 .. 的绝对路径：\(path)")
        }
        var current = ""
        for part in parts {
            current += "/" + part
            guard let item = try info(current) else {
                if allowMissing { continue }
                throw Failure("目录不存在：\(current)")
            }
            guard item.st_mode & S_IFMT == S_IFDIR else {
                throw Failure("路径含符号链接或非目录：\(current)")
            }
        }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    static func overlaps(_ first: URL, _ second: URL) -> Bool {
        // Conservatively reject case-only overlap on case-insensitive volumes as well.
        let a = first.path.lowercased(), b = second.path.lowercased()
        return a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/") || a == "/" || b == "/"
    }

    static func paths(container: String, books: String) throws -> URL {
        let root = try directory(container)
        let source = try directory(books)
        var target = root
        for part in importComponents { target.appendPathComponent(part, isDirectory: true) }
        _ = try directory(target.path, allowMissing: true)
        guard !overlaps(source, target) else { throw Failure("书源与导入目录重叠，已停止：\(target.path)") }
        return target
    }

    static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    static func row(id: String, work: String, target: String, status: String, detail: String) -> String {
        let clock = ISO8601DateFormatter()
        clock.timeZone = .current
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fields = [clock.string(from: Date()), id, work, target, "目录", "替换模拟器样书导入缓存", status, detail]
        return "| " + fields.map(escaped).joined(separator: " | ") + " |\n"
    }

    static func trash(_ target: URL) throws -> URL? {
        var actual: NSURL?
        try FileManager.default.trashItem(at: target, resultingItemURL: &actual)
        return actual as URL?
    }

    // The same open log is locked throughout one attempt. Each append is fsync'd before proceeding.
    final class Log {
        private let fd: Int32
        private let path: String
        init(url: URL) throws {
            path = url.path
            _ = try directory(url.deletingLastPathComponent().path)
            guard let before = try info(path), before.st_mode & S_IFMT == S_IFREG,
                  before.st_nlink == 1, before.st_mode & 0o222 != 0,
                  FileManager.default.isWritableFile(atPath: path) else {
                throw Failure("统一删除日志缺失、非普通文件、存在链接或不可追加：\(path)")
            }
            let descriptor = open(path, O_WRONLY | O_APPEND | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { throw Failure("无法追加统一删除日志：\(path)（errno \(errno)）") }
            var opened = stat()
            guard fstat(descriptor, &opened) == 0, opened.st_mode & S_IFMT == S_IFREG,
                  opened.st_nlink == 1, Identity(opened) == Identity(before) else {
                close(descriptor)
                throw Failure("统一删除日志在打开时发生变化：\(path)")
            }
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
                close(descriptor)
                throw Failure("统一删除日志正在使用，已停止：\(path)")
            }
            fd = descriptor
        }
        deinit { close(fd) }

        func append(_ text: String) throws {
            _ = try directory(URL(fileURLWithPath: path).deletingLastPathComponent().path)
            var opened = stat()
            guard let current = try SimulatorImportCleanup.info(path),
                  fstat(fd, &opened) == 0, current.st_mode & S_IFMT == S_IFREG,
                  current.st_nlink == 1, Identity(current) == Identity(opened) else {
                throw Failure("统一删除日志路径已变化：\(path)")
            }
            try Data(text.utf8).withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let count = write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else { throw Failure("统一删除日志追加失败：\(path)（errno \(errno)）") }
                    offset += count
                }
            }
            guard fsync(fd) == 0 else { throw Failure("统一删除日志同步失败：\(path)（errno \(errno)）") }
        }
    }

    @discardableResult
    static func prepare(container: String, books: String, work: String,
                        logURL: URL = deletionLog,
                        move: (URL) throws -> URL? = trash,
                        appendOverride: ((String) throws -> Void)? = nil) throws -> URL {
        let target = try paths(container: container, books: books)
        _ = try directory(work)
        if let original = try info(target.path) {
            let logger = try appendOverride == nil ? Log(url: logURL) : nil
            let append: (String) throws -> Void = appendOverride ?? { try logger!.append($0) }
            let id = UUID().uuidString
            try append(header + row(id: id, work: work, target: target.path, status: "待处理", detail: "尚未移动"))
            do {
                _ = try paths(container: container, books: books)
                guard let current = try info(target.path), Identity(current) == Identity(original) else {
                    throw Failure("待移动目录已变化")
                }
            } catch {
                let reason = String(describing: error)
                do {
                    try append(row(id: id, work: work, target: target.path, status: "已跳过", detail: reason))
                } catch {
                    throw Failure("已跳过、未移动：\(target.path)；\(reason)；结果日志记录失败：\(error)。请保留现场，不要重试移动。")
                }
                throw error
            }
            let result: URL?
            do { result = try move(target) } catch {
                let preserved = (try? info(target.path)) != nil
                let status = preserved ? "失败" : "待核实"
                let detail = "路径未知；移动报错：\(error)"
                do { try append(row(id: id, work: work, target: target.path, status: status, detail: detail)) } catch {
                    throw Failure("\(status)：\(target.path)；废纸篓路径未知；结果日志记录失败：\(error)。请核实现场，不要重试移动。")
                }
                throw Failure("\(status)：\(target.path)；\(detail)。已停止，请核实现场。")
            }
            let location = result?.path ?? "路径未知"
            var succeeded = false
            var detail = location
            do {
                let absent = try info(target.path) == nil
                let verified = try result.flatMap { try info($0.path) }.map { Identity($0) == Identity(original) } ?? false
                succeeded = absent && verified
                if !succeeded { detail += "；原路径缺失或返回目录身份未同时确认" }
            } catch {
                detail += "；移动后核验失败：\(error)"
            }
            let status = succeeded ? "已移至废纸篓" : "待核实"
            do {
                try append(row(id: id, work: work, target: target.path, status: status, detail: detail))
            } catch {
                throw Failure("\(status)：\(target.path)；实际移动返回路径：\(location)；结果日志记录失败：\(error)。请保留现场，不要重试移动。")
            }
            guard succeeded else { throw Failure("移动结果待核实：\(target.path)；返回路径：\(location)。已停止，请勿重试移动。") }
        }
        _ = try paths(container: container, books: books)
        guard try info(target.path) == nil else { throw Failure("导入目标已出现，已停止：\(target.path)") }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }
}

#if !SIMULATOR_IMPORT_TESTING
@main
enum PrepareSimulatorImport {
    static func main() {
        do {
            guard CommandLine.arguments.count == 4 else {
                throw SimulatorImportCleanup.Failure("Usage: PrepareSimulatorImport WORK_DIR APP_CONTAINER BOOKS_DIR")
            }
            let target = try SimulatorImportCleanup.prepare(container: CommandLine.arguments[2], books: CommandLine.arguments[3], work: CommandLine.arguments[1])
            print(target.path)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(1)
        }
    }
}
#endif
