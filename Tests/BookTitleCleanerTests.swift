import XCTest

@testable import AIReader

final class BookTitleCleanerTests: XCTestCase {
    func testZLibraryTitleWithEmbeddedAuthor() {
        let result = BookTitleCleaner.clean(
            title: "控制论与科学方法论 (金观涛  [美] 华国凡) (z-library.sk, 1lib.sk, z-lib.sk)",
            author: ""
        )
        XCTAssertEqual(result.title, "控制论与科学方法论")
        XCTAssertEqual(result.author, "金观涛")
    }

    func testBareAdSuffixIsRemoved() {
        XCTAssertEqual(BookTitleCleaner.clean(title: "活着 - z-library.sk", author: "余华").title, "活着")
        XCTAssertEqual(BookTitleCleaner.clean(title: "活着_Z-Library", author: "余华").title, "活着")
    }

    func testAnnasArchiveStyle() {
        let result = BookTitleCleaner.clean(
            title: "三体 -- 刘慈欣 -- 重庆出版社 -- 978 -- Anna’s Archive",
            author: ""
        )
        XCTAssertEqual(result.title, "三体")
        XCTAssertEqual(result.author, "刘慈欣")
    }

    func testRealAuthorMetadataWins() {
        let result = BookTitleCleaner.clean(title: "活着 (www.example.com)", author: "余华")
        XCTAssertEqual(result.title, "活着")
        XCTAssertEqual(result.author, "余华")
    }

    func testNormalTitlesAreUntouched() {
        XCTAssertEqual(BookTitleCleaner.clean(title: "三体（纪念版）", author: "刘慈欣").title, "三体（纪念版）")
        XCTAssertEqual(BookTitleCleaner.clean(title: "Dune", author: "Frank Herbert").title, "Dune")
    }

    func testAuthorWithSpaceSeparatedCJKNames() {
        XCTAssertEqual(BookDisplayMetadata.author(from: "金观涛 华国凡"), "金观涛")
    }

    @MainActor
    func testDisplayMetadataIsConsistentAcrossRepeatedReads() {
        // Book.displayMetadata 走 title+author 缓存：同一组合多次访问应返回一致结果。
        let title = "潮声（第 06 卷） (z-lib.sk)"
        let author = "叶岚、江草"
        let direct = BookTitleCleaner.clean(title: title, author: author)
        let book = Book(title: title, author: author, format: .txt, storedFileName: "cache.txt")
        XCTAssertEqual(book.displayMetadata, direct)
        XCTAssertEqual(book.displayMetadata, direct)
        let other = Book(title: title, author: author, format: .txt, storedFileName: "cache-2.txt")
        XCTAssertEqual(other.displayMetadata, direct)
    }
}

extension BookTitleCleanerTests {
    func testRemovingSourceDoesNotEatEditionVolumesOrGuessUnmarkedAuthors() {
        for title in ["潮声（纪念版）", "潮声（第 06 卷）", "潮声（上）", "潮声（典藏版）", "潮声（全集·下册）", "潮声 (Revised Edition)", "北岸 (余音)"] {
            let display = BookTitleCleaner.clean(title: title + " (www.example.com)", author: "")
            XCTAssertEqual(display.title, title)
            XCTAssertTrue(display.author.isEmpty, "不应把版本或副标题识别成作者：\(title)")
        }
        XCTAssertEqual(BookTitleCleaner.clean(title: "潮声（第 01 卷） (叶岚 著) (z-lib.sk)", author: "").title, "潮声（第 01 卷）")
        XCTAssertEqual(BookTitleCleaner.clean(title: "潮声（第 01 卷） (叶岚 著) (z-lib.sk)", author: "").author, "叶岚")
    }

    func testNamesAndSubtitlesContainingKeywordsAreNotAds() {
        for title in ["工具书（电子书制作）", "网络 -- 微信与阅读", "入门_下载与安装", "词典（校对版）", "The Web (example.com in 1999)", "写作（余华研究）", "刊物（第 6 卷）（校对）"] {
            XCTAssertEqual(BookTitleCleaner.clean(title: title, author: "余华").title, title)
        }
        XCTAssertEqual(BookTitleCleaner.clean(title: "制作手册", author: "电子书制作研究组").author, "电子书制作研究组")
        XCTAssertEqual(BookTitleCleaner.clean(title: "春风", author: "林桥 (www.example.com)").author, "林桥")
        XCTAssertEqual(BookTitleCleaner.clean(title: "春风（关注公众号：阅读）", author: "").title, "春风")
    }

    func testRolesAreSuffixesNotDelimitersInsideAName() {
        for name in ["黄译文", "林著书", "陈绘之", "王等闲", "吴编年", "张译", "方等"] {
            XCTAssertEqual(BookDisplayMetadata.author(from: name), name)
            XCTAssertEqual(BookDisplayMetadata.author(from: name + " 著"), name)
        }
        XCTAssertEqual(BookDisplayMetadata.author(from: "张译 著 李梅 译"), "张译")
        XCTAssertEqual(BookDisplayMetadata.author(from: "北岸（书屋）编辑部"), "北岸（书屋）编辑部")
        XCTAssertEqual(BookTitleCleaner.clean(title: "春风（林桥 著）", author: "林桥").title, "春风")
    }

    @MainActor
    func testDisplayCleanupLeavesRawSearchAndEditsIntact() {
        let title = "潮声（第 06 卷）（群岛丛书） (z-lib.sk)"
        let author = "叶岚、江草"
        let book = Book(title: title, author: author, format: .txt, storedFileName: "test.txt")
        XCTAssertEqual(book.displayTitle, "潮声（第 06 卷）")
        XCTAssertEqual(book.displayAuthor, "叶岚")
        XCTAssertEqual(book.title, title)
        XCTAssertEqual(book.author, author)
        for query in ["群岛丛书", "江草", "06 卷", "叶岚"] {
            XCTAssertTrue(
                book.title.localizedCaseInsensitiveContains(query)
                    || book.author.localizedCaseInsensitiveContains(query),
                "原始书名与作者应可搜索：\(query)"
            )
        }
        book.title = "晴空（第二部）"
        book.author = "黄译文"
        XCTAssertEqual(book.displayTitle, book.title)
        XCTAssertEqual(book.displayAuthor, book.author)
    }
}

extension BookTitleCleanerTests {
    func testNestedEditionsAndUnmarkedSubtitlesAreNotCredits() {
        for title in ["春（重印 [初版] 纪念册）", "春（上卷（第一版））", "春（合订本）", "春（上部 -- 新版）", "春（遇见 余华）"] {
            let cleaned = BookTitleCleaner.clean(title: title, author: "")
            XCTAssertEqual(cleaned.title, title)
            XCTAssertTrue(cleaned.author.isEmpty)
        }
        XCTAssertEqual(BookTitleCleaner.clean(title: "春（叶岚 著）", author: "沈星").author, "沈星")
        XCTAssertEqual(BookTitleCleaner.clean(title: "春（北岸工作室）", author: "北岸").title, "春（北岸工作室）")
        XCTAssertEqual(BookTitleCleaner.clean(title: "春（初版） (叶岚 著) (www.example.com)", author: "").title, "春（初版）")
    }

    func testPureSourceMarkerTitleFallsBackToPlaceholder() {
        // 整个标题只是来源标记时不能原样显示广告文本。
        for title in ["(z-library.sk)", "(www.example.com)", "(Anna’s Archive)"] {
            let result = BookTitleCleaner.clean(title: title, author: "")
            XCTAssertEqual(result.title, "未命名书籍")
            XCTAssertFalse(result.title.localizedCaseInsensitiveContains("z-library"))
            XCTAssertFalse(result.title.localizedCaseInsensitiveContains("example.com"))
            XCTAssertFalse(result.title.localizedCaseInsensitiveContains("archive"))
        }
    }
}
