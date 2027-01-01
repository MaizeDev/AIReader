import Darwin
import Foundation
import XCTest

@testable import AIReader

@MainActor
final class ReaderFileEncodingTests: XCTestCase {
    // 每个用例创建独占目录，仅写入自造字节；文件保留，不执行删除。
    private final class Fixture {
        let directory: URL
        let inode: UInt64

        init() throws {
            directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appending(path: "AIReader-Encoding-\(UUID())", directoryHint: .isDirectory)
            guard Darwin.mkdir(directory.path, 0o700) == 0 else { throw CocoaError(.fileWriteFileExists) }
            inode = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: directory.path)[.systemFileNumber]
                as? NSNumber).uint64Value
        }

        func write(_ data: Data) throws -> URL {
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
            guard directory.resolvingSymlinksInPath() == directory,
                  attributes[.type] as? FileAttributeType == .typeDirectory,
                  (attributes[.systemFileNumber] as? NSNumber)?.uint64Value == inode,
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
                throw CocoaError(.fileReadNoPermission)
            }
            let url = directory.appending(component: "\(UUID()).txt")
            try data.write(to: url, options: .withoutOverwriting)
            return url
        }
    }

    private func assertDecodes(_ data: Data, as expected: String, in fixture: Fixture,
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let url = try fixture.write(data)
        let actual = try await ReaderFile.text(at: url)
        XCTAssertEqual(actual as String, expected, file: file, line: line)
        XCTAssertEqual(try Data(contentsOf: url), data, file: file, line: line)
    }

    func testUTF8RussianAndGreekPreserveOriginalText() async throws {
        let fixture = try Fixture()
        for text in ["Привет", "Ελλάδα", "Привет мир\nΕλλάδα"] {
            try await assertDecodes(Data(text.utf8), as: text, in: fixture)
        }
    }

    func testAmbiguousUTF8AndGB18030BytesPreferUTF8() async throws {
        let fixture = try Fixture()
        let bytes = Data([0xce, 0xaa, 0xd2, 0xbb])
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        XCTAssertEqual(String(data: bytes, encoding: gb), "为一")
        XCTAssertEqual(String(data: bytes, encoding: .utf8), "Ϊһ")
        // 两种编码都合法，统一按 UTF-8 解释，不依据语言比例猜测作者意图。
        try await assertDecodes(bytes, as: "Ϊһ", in: fixture)
    }

    func testUTF8MixedScriptsAndBOMPreserveOriginalText() async throws {
        let fixture = try Fixture()
        for text in ["ASCII\r\ntext", "一本书第一章没有空白", "中文 Ελληνικά Русский العربية e\u{301} 👩🏽‍💻", "\u{fffd}\u{fffd}\u{fffd}x"] {
            try await assertDecodes(Data(text.utf8), as: text, in: fixture)
        }
        let text = "Привет Ελλάδα 中文"
        try await assertDecodes(Data([0xef, 0xbb, 0xbf]) + Data(text.utf8), as: text, in: fixture)
    }

    func testNonUTF8GB18030StillDecodes() async throws {
        let fixture = try Fixture()
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        for text in ["中文", "一本书\n第二章", "中文𠀀"] {
            let data = try XCTUnwrap(text.data(using: gb))
            XCTAssertNil(String(data: data, encoding: .utf8))
            try await assertDecodes(data, as: text, in: fixture)
        }
    }

    func testUTF16BOMKeepsBothByteOrders() async throws {
        let fixture = try Fixture()
        let text = "中文 Привет Ελλάδα 👩🏽‍💻\r\n下一行"
        let little = Data([0xff, 0xfe]) + (try XCTUnwrap(text.data(using: .utf16LittleEndian)))
        let big = Data([0xfe, 0xff]) + (try XCTUnwrap(text.data(using: .utf16BigEndian)))
        for data in [little, big, try XCTUnwrap(text.data(using: .utf16))] {
            try await assertDecodes(data, as: text, in: fixture)
        }
    }
}
