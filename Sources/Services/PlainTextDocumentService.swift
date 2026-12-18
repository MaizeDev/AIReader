import CoreFoundation
import Foundation

/// TXT 解析：解码 → 分段 → 章节识别 → 切句。
struct PlainTextDocumentService: Sendable {
    private let segmentationService = SentenceSegmentationService()

    func document(at url: URL, bookID: UUID, title: String) throws -> PublicationDocument {
        let text = try decodedText(at: url)
        let blocks = Self.paragraphs(from: text)
            .enumerated()
            .map { index, value in
                SourceTextBlock(text: value, locator: SourceLocator.txtParagraph(index))
            }

        try Task.checkCancellation()
        let chapters = splitIntoChapters(blocks, fallbackTitle: title)
        try Task.checkCancellation()

        return segmentationService.makeDocument(
            bookID: bookID,
            chapters: chapters
        )
    }

    func preview(at url: URL, maximumCharacters: Int) throws -> String {
        String(try decodedText(at: url).prefix(maximumCharacters))
    }

    private func decodedText(at url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard let text = Self.decodeText(data) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    // MARK: - 分段

    /// 把原文切成段落。
    ///
    /// 中文小说常见两种排版：
    /// 1. 一行一段、几乎没有空行 → 每行一段。
    /// 2. 段落之间用空行分隔，段内是硬换行 → 空行分段，段内合并。
    ///
    /// 旧实现无条件把相邻非空行用空格拼起来，会让「一行一段」的书整章变成
    /// 一个巨型段落，并在中文之间插入空格，这里按排版自适应。
    static func paragraphs(from text: String) -> [String] {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let nonEmpty = lines.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return [] }

        // 判断排版类型：中文小说常见的「一行一段」里，绝大多数正文行本身就以句末标点收尾。
        // 若是这样，空行只是视觉间隔，不能当作段落边界去合并；否则按空行分段、段内合并。
        // 章节标题行不在正文之列，判断时先排除。
        let bodyLines = nonEmpty.filter { !Self.isChapterHeadingText($0) }
        let sentenceEndedLines = bodyLines.filter { TextLineJoiner.endsParagraph($0) }.count
        let looksLikeOneLinePerParagraph = bodyLines.count > 1
            && sentenceEndedLines * 10 >= bodyLines.count * 6
        let blankLineCount = lines.count - nonEmpty.count
        let usesBlankLineSeparators = blankLineCount > 0 && !looksLikeOneLinePerParagraph

        guard usesBlankLineSeparators else {
            return nonEmpty
        }

        var paragraphs: [String] = []
        var buffer: [String] = []
        for line in lines {
            if line.isEmpty {
                if !buffer.isEmpty {
                    paragraphs.append(TextLineJoiner.join(buffer))
                    buffer = []
                }
            } else {
                buffer.append(line)
            }
        }
        if !buffer.isEmpty {
            paragraphs.append(TextLineJoiner.join(buffer))
        }
        return paragraphs
    }

    // MARK: - 章节

    private func splitIntoChapters(_ paragraphs: [SourceTextBlock], fallbackTitle: String) -> [SourceChapter] {
        var chapters: [SourceChapter] = []
        var currentTitle = fallbackTitle
        var currentParagraphs: [SourceTextBlock] = []

        for paragraph in paragraphs {
            if isChapterHeading(paragraph.text), !currentParagraphs.isEmpty {
                chapters.append(SourceChapter(
                    title: currentTitle,
                    locator: SourceLocator.txtChapter(chapters.count),
                    paragraphs: currentParagraphs
                ))
                currentTitle = paragraph.text
                currentParagraphs = [paragraph]
            } else {
                if currentParagraphs.isEmpty, isChapterHeading(paragraph.text) {
                    currentTitle = paragraph.text
                }
                currentParagraphs.append(paragraph)
            }
        }

        if !currentParagraphs.isEmpty {
            chapters.append(SourceChapter(
                title: currentTitle,
                locator: SourceLocator.txtChapter(chapters.count),
                paragraphs: currentParagraphs
            ))
        }
        return chapters.isEmpty
            ? [SourceChapter(title: fallbackTitle, locator: "txt://document", paragraphs: [])]
            : chapters
    }

    private func isChapterHeading(_ text: String) -> Bool {
        Self.isChapterHeadingText(text)
    }

    static func isChapterHeadingText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 60 else { return false }
        let chinesePattern = #"^第[零〇一二三四五六七八九十百千万0-9]+[章节回卷部篇].{0,40}$"#
        let englishPattern = #"^(chapter|part|book)\s+([0-9]+|[ivxlcdm]+|one|two|three|four|five|six|seven|eight|nine|ten)\b.{0,50}$"#
        let standalonePattern = #"^(序章|楔子|前言|序言|后记|尾声|番外|附录)$"#
        return trimmed.range(of: chinesePattern, options: .regularExpression) != nil
            || trimmed.range(of: englishPattern, options: [.regularExpression, .caseInsensitive]) != nil
            || trimmed.range(of: standalonePattern, options: .regularExpression) != nil
    }

    // MARK: - 编码

    /// 识别常见中文编码。
    ///
    /// GB18030 几乎能解码任意字节，固定顺序会让 Big5 / Shift-JIS 分支永远走不到，
    /// 所以这里对候选编码解出的文本打分，选最合理的一个。
    static func decodeText(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if data.starts(with: [0xFF, 0xFE]) {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if data.starts(with: [0xFE, 0xFF]) {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        if let text = String(data: data, encoding: .utf8) { return text }

        if data.count >= 4 {
            let bytes = Array(data.prefix(256))
            let evenZeroes = stride(from: 0, to: bytes.count, by: 2).filter { bytes[$0] == 0 }.count
            let oddZeroes = stride(from: 1, to: bytes.count, by: 2).filter { bytes[$0] == 0 }.count
            if evenZeroes > bytes.count / 8 {
                return String(data: data, encoding: .utf16BigEndian)
            }
            if oddZeroes > bytes.count / 8 {
                return String(data: data, encoding: .utf16LittleEndian)
            }
        }

        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        let big5 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.big5.rawValue)
        ))
        let shiftJIS = String.Encoding.shiftJIS

        let candidates = [gb18030, big5, shiftJIS]
            .compactMap { encoding -> (String.Encoding, String)? in
                String(data: data, encoding: encoding).map { (encoding, $0) }
            }
        return candidates.max(by: { decodeQuality(of: $0.1) < decodeQuality(of: $1.1) })?.1
    }

    /// 解码质量评分：常用汉字占比越高越可信，替换字符和控制字符扣分。
    static func decodeQuality(of text: String) -> Double {
        let sample = text.prefix(4000)
        guard !sample.isEmpty else { return -.infinity }

        var common = 0
        var cjk = 0
        var replacement = 0
        var control = 0
        for scalar in sample.unicodeScalars {
            switch scalar.value {
            case 0xFFFD:
                replacement += 1
            case 0x4E00...0x9FFF:
                cjk += 1
                if commonChineseCharacters.contains(scalar) { common += 1 }
            case 0x3000...0x303F, 0xFF00...0xFFEF:
                cjk += 1
            case 0x00...0x1F where scalar.value != 9 && scalar.value != 10 && scalar.value != 13:
                control += 1
            default:
                break
            }
        }

        let total = Double(sample.unicodeScalars.count)
        return (Double(common) * 3 + Double(cjk)) / total
            - Double(replacement) * 60 / total
            - Double(control) * 20 / total
    }

    /// 高频汉字，用于判断解码结果是否是可读中文。
    private static let commonChineseCharacters: Set<Unicode.Scalar> = {
        let characters = "的一是了我不人在他有这个上们来到时大地为子中你说生国年着就那和要她出也得里后自以会家可下而过天去能对小多然于心学么之都好看起发当没成只如事把还用第样道想作种开美总从无情己面最女但现前些所同日手又行意动方期它头经长儿回位分爱老因很给名法间斯知世什两次使身者被高已亲其进此话常与活正感见明问力理尔点文几定本公特做外孩相西果走将月十实向声车全信重三机工物气每并别真打太新比才便夫再书部水像眼等体却加电主界门利海受听表德少克代员许先口由死安写性马光白或住难望教命花结乐色更拉东神记处让母父应直字场平报友关放至张认接告入笑内英军候民岁往何度山觉路带万男边风解叫任金快原吃妈变通师立象数四失满战远格士音轻目条呢病始达深完今提求清王化空业思切怎非找片罗钱吗语元喜曾离飞科言干流欢约各即指合反题必该论交终林请医晚制球决传画保读运及则房早院量苦火布品近坐产答星精视五连司巴"
        return Set(characters.unicodeScalars)
    }()
}
