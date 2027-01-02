import Darwin
import Foundation

// Run with the helper compiled using -D SIMULATOR_IMPORT_TESTING. Every fixture is retained.
@main
enum SimulatorImportCleanupTests {
    typealias Cleanup = SimulatorImportCleanup
    static var fm: FileManager { FileManager.default }

    static func require(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !value() { throw Cleanup.Failure(message) }
    }

    static func failure(_ body: () throws -> Void) throws -> String {
        do { try body() } catch { return String(describing: error) }
        throw Cleanup.Failure("Expected failure")
    }

    struct Fixture {
        let root: URL
        let container: URL
        let books: URL
        let target: URL
        let log: URL
        let retained: URL

        init(_ base: URL, _ name: String, existing: Bool = true) throws {
            root = base.appendingPathComponent(name, isDirectory: true)
            container = root.appendingPathComponent("Container", isDirectory: true)
            books = root.appendingPathComponent("Books", isDirectory: true)
            target = container.appendingPathComponent("Library/Caches/AIReaderSimulatorImport", isDirectory: true)
            log = root.appendingPathComponent("删除记录.md")
            retained = root.appendingPathComponent("RetainedMove", isDirectory: true)
            try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: container, withIntermediateDirectories: false)
            try fm.createDirectory(at: books, withIntermediateDirectories: false)
            if existing {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                try Data("old fixture only".utf8).write(to: target.appendingPathComponent("old.txt"), options: .withoutOverwriting)
            }
            try Data("Existing log prefix\n".utf8).write(to: log, options: .withoutOverwriting)
        }

        func run(logURL: URL? = nil, booksURL: URL? = nil,
                 move: (URL) throws -> URL?, append: ((String) throws -> Void)? = nil) throws -> URL {
            try Cleanup.prepare(container: container.path, books: (booksURL ?? books).path, work: root.path,
                                logURL: logURL ?? log, move: move, appendOverride: append)
        }

        func retainedMove(_ source: URL) throws -> URL? {
            try fm.moveItem(at: source, to: retained)
            return retained
        }
    }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Cleanup.Failure("Supply a new test sandbox directory") }
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        _ = try Cleanup.directory(base.deletingLastPathComponent().path)
        guard try Cleanup.info(base.path) == nil else { throw Cleanup.Failure("Test sandbox must not exist") }
        try fm.createDirectory(at: base, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var passed = 0
        func test(_ name: String, _ body: () throws -> Void) throws {
            do { try body(); passed += 1; print("PASS \(name)") }
            catch { throw Cleanup.Failure("FAIL \(name): \(error)") }
        }

        try test("new target requires no deletion or log") {
            let f = try Fixture(base, "new", existing: false)
            var moves = 0
            _ = try f.run(logURL: f.root.appendingPathComponent("missing"), move: { _ in moves += 1; return nil })
            try require(moves == 0 && fm.fileExists(atPath: f.target.path), "new target")
        }
        try test("record intent before one move and record actual path before replacement") {
            let f = try Fixture(base, "success|with\nnewline")
            var moves = 0
            _ = try f.run(move: { source in
                moves += 1
                let intent = try String(contentsOf: f.log, encoding: .utf8)
                try require(intent.hasPrefix("Existing log prefix\n") && intent.contains("待处理"), "intent must be durable/readable first")
                try require(!intent.contains("已移至废纸篓"), "no premature success")
                return try f.retainedMove(source)
            })
            let log = try String(contentsOf: f.log, encoding: .utf8)
            try require(moves == 1 && log.contains("已移至废纸篓"), "one successful move")
            try require(log.contains(Cleanup.escaped(f.retained.path)), "actual retained path")
            try require(log.contains("success\\|with\\nnewline"), "escape table pipes and newlines")
            let rows = log.split(separator: "\n").filter { $0.contains("待处理") || $0.contains("已移至废纸篓") }
            let ids = rows.map { $0.components(separatedBy: " | ")[1] }
            try require(rows.count == 2 && ids[0] == ids[1], "same operation ID")
            try require(try fm.contentsOfDirectory(atPath: f.target.path).isEmpty, "replacement is empty")
            try require(try String(contentsOf: f.retained.appendingPathComponent("old.txt"), encoding: .utf8) == "old fixture only", "fixture retained")
        }
        try test("move failure retains original and logs failure without retry") {
            let f = try Fixture(base, "moveFailure")
            var moves = 0
            _ = try failure { _ = try f.run(move: { _ in moves += 1; throw Cleanup.Failure("injected move failure") }) }
            let log = try String(contentsOf: f.log, encoding: .utf8)
            try require(moves == 1 && log.contains("失败") && !log.contains("已移至废纸篓"), "failed status")
            try require(fm.fileExists(atPath: f.target.appendingPathComponent("old.txt").path), "original kept")
        }
        try test("intent append failure prevents move") {
            let f = try Fixture(base, "intentFailure")
            var moves = 0
            _ = try failure { _ = try f.run(move: { _ in moves += 1; return nil }, append: { _ in throw Cleanup.Failure("log failed") }) }
            try require(moves == 0 && fm.fileExists(atPath: f.target.path), "must not move")
        }
        try test("result append failure reports actual path and keeps moved state") {
            let f = try Fixture(base, "resultFailure")
            var rows = 0, moves = 0
            let error = try failure { _ = try f.run(move: { source in moves += 1; return try f.retainedMove(source) }, append: { _ in
                rows += 1
                if rows == 2 { throw Cleanup.Failure("result append failed") }
            }) }
            try require(moves == 1 && rows == 2 && error.contains(f.retained.path) && error.contains("不要重试移动"), "report actual outcome")
            try require(!fm.fileExists(atPath: f.target.path) && fm.fileExists(atPath: f.retained.path), "do not recreate or retry")
        }
        try test("nil move path is pending verification") {
            let f = try Fixture(base, "nilResult")
            _ = try failure { _ = try f.run(move: { source in _ = try f.retainedMove(source); return nil }) }
            let log = try String(contentsOf: f.log, encoding: .utf8)
            try require(log.contains("待核实") && log.contains("路径未知") && !log.contains("已移至废纸篓"), "unknown result")
            try require(!fm.fileExists(atPath: f.target.path), "no replacement")
        }
        try test("move error after a move still records pending verification") {
            let f = try Fixture(base, "uncertainMove")
            _ = try failure { _ = try f.run(move: { source in _ = try f.retainedMove(source); throw Cleanup.Failure("late move error") }) }
            try require(try String(contentsOf: f.log, encoding: .utf8).contains("待核实"), "uncertain error status")
            try require(!fm.fileExists(atPath: f.target.path), "no replacement")
        }
        try test("post-move verification I/O error is recorded with returned path") {
            let f = try Fixture(base, "verificationIO")
            let file = f.root.appendingPathComponent("ordinary-file")
            try Data().write(to: file, options: .withoutOverwriting)
            let invalid = file.appendingPathComponent("not-a-directory")
            _ = try failure { _ = try f.run(move: { source in _ = try f.retainedMove(source); return invalid }) }
            let log = try String(contentsOf: f.log, encoding: .utf8)
            try require(log.contains("待核实") && log.contains(invalid.path) && log.contains("移动后核验失败"), "record verification failure")
        }
        try test("changed target after intent is skipped") {
            let f = try Fixture(base, "targetChanged")
            var rows = [String](), moves = 0
            _ = try failure { _ = try f.run(move: { _ in moves += 1; return nil }, append: { row in
                rows.append(row)
                if rows.count == 1 {
                    _ = try f.retainedMove(f.target)
                    try fm.createSymbolicLink(at: f.target, withDestinationURL: f.books)
                }
            }) }
            try require(moves == 0 && rows.count == 2 && rows[1].contains("已跳过"), "recheck before move")
        }
        try test("skip result append failure reports target and no move") {
            let f = try Fixture(base, "skipLogFailure")
            var rows = 0, moves = 0
            let error = try failure { _ = try f.run(move: { _ in moves += 1; return nil }, append: { _ in
                rows += 1
                if rows == 1 {
                    _ = try f.retainedMove(f.target)
                    try fm.createSymbolicLink(at: f.target, withDestinationURL: f.books)
                } else { throw Cleanup.Failure("skip result append failed") }
            }) }
            try require(moves == 0 && rows == 2, "no move attempted")
            try require(error.contains("已跳过、未移动") && error.contains(f.target.path) && error.contains("结果日志记录失败"), "accurate skipped outcome")
        }
        for kind in ["missing", "directory", "symlink", "readonly", "hardlink", "ancestorSymlink"] {
            try test("unsafe log rejected: " + kind) {
                let f = try Fixture(base, "log-" + kind)
                var log = f.root.appendingPathComponent("unsafe-log")
                switch kind {
                case "directory": try fm.createDirectory(at: log, withIntermediateDirectories: false)
                case "symlink": try fm.createSymbolicLink(at: log, withDestinationURL: f.log)
                case "readonly": try Data().write(to: log); try fm.setAttributes([.posixPermissions: 0o400], ofItemAtPath: log.path)
                case "hardlink": try fm.linkItem(at: f.log, to: log)
                case "ancestorSymlink":
                    let alias = f.root.appendingPathComponent("alias")
                    try fm.createSymbolicLink(at: alias, withDestinationURL: f.root)
                    log = alias.appendingPathComponent("删除记录.md")
                default: break
                }
                var moves = 0
                _ = try failure { _ = try f.run(logURL: log, move: { _ in moves += 1; return nil }) }
                try require(moves == 0 && fm.fileExists(atPath: f.target.path), "unsafe log cannot permit cleanup")
            }
        }
        try test("locked log rejected without moving") {
            let f = try Fixture(base, "lockedLog")
            let lock = try Cleanup.Log(url: f.log)
            try withExtendedLifetime(lock) {
                var moves = 0
                _ = try failure { _ = try f.run(move: { _ in moves += 1; return nil }) }
                try require(moves == 0, "locked log")
            }
        }
        try test("log ancestor changed to symlink after intent is rejected") {
            let f = try Fixture(base, "changedLogAncestor")
            let directory = f.root.appendingPathComponent("log-parent")
            let retained = f.root.appendingPathComponent("retained-log-parent")
            try fm.createDirectory(at: directory, withIntermediateDirectories: false)
            let log = directory.appendingPathComponent("log.md")
            try Data().write(to: log)
            let error = try failure { _ = try f.run(logURL: log, move: { source in
                _ = try f.retainedMove(source)
                try fm.moveItem(at: directory, to: retained)
                try fm.createSymbolicLink(at: directory, withDestinationURL: retained)
                return f.retained
            }) }
            try require(error.contains("结果日志记录失败") && error.contains(f.retained.path), "report already moved outcome")
            try require(!fm.fileExists(atPath: f.target.path), "no replacement")
        }
        for kind in ["target", "caches", "container", "source"] {
            try test("symlink path rejected: " + kind) {
                let f = try Fixture(base, "path-" + kind, existing: false)
                var container = f.container, source = f.books
                switch kind {
                case "target":
                    try fm.createDirectory(at: f.target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.createSymbolicLink(at: f.target, withDestinationURL: f.books)
                case "caches":
                    try fm.createDirectory(at: f.container.appendingPathComponent("Library"), withIntermediateDirectories: false)
                    try fm.createSymbolicLink(at: f.container.appendingPathComponent("Library/Caches"), withDestinationURL: f.books)
                case "container":
                    container = f.root.appendingPathComponent("container-alias")
                    try fm.createSymbolicLink(at: container, withDestinationURL: f.container)
                default:
                    source = f.root.appendingPathComponent("books-alias")
                    try fm.createSymbolicLink(at: source, withDestinationURL: f.books)
                }
                var moves = 0
                _ = try failure { _ = try Cleanup.prepare(container: container.path, books: source.path, work: f.root.path, logURL: f.log, move: { _ in moves += 1; return nil }) }
                try require(moves == 0, "no symlink traversal")
            }
        }
        for kind in ["same", "ancestor", "descendant"] {
            try test("source/target overlap rejected: " + kind) {
                let f = try Fixture(base, "overlap-" + kind)
                var source = f.target
                if kind == "ancestor" { source = f.container }
                if kind == "descendant" {
                    source = f.target.appendingPathComponent("nested-source")
                    try fm.createDirectory(at: source, withIntermediateDirectories: false)
                }
                var moves = 0
                _ = try failure { _ = try f.run(booksURL: source, move: { _ in moves += 1; return nil }) }
                try require(moves == 0 && fm.fileExists(atPath: f.target.path), "no overlapping cleanup")
            }
        }
        try test("prefix neighbors allowed but case-only/root overlap rejected") {
            let a = URL(fileURLWithPath: "/A/Import")
            try require(!Cleanup.overlaps(a, URL(fileURLWithPath: "/A/Import2")), "component boundaries")
            try require(Cleanup.overlaps(a, URL(fileURLWithPath: "/a/import/child")), "case overlap")
            try require(Cleanup.overlaps(a, URL(fileURLWithPath: "/")), "root overlap")
        }
        try test("regular file at target rejected without moving") {
            let f = try Fixture(base, "targetFile", existing: false)
            try fm.createDirectory(at: f.target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: f.target)
            var moves = 0
            _ = try failure { _ = try f.run(move: { _ in moves += 1; return nil }) }
            try require(moves == 0, "target must be directory")
        }
        print("\(passed) tests passed; all sandbox fixtures retained at \(base.path)")
    }
}
