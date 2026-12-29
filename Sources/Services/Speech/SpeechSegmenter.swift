import Foundation

/// 一个朗读分段及其在原文本中的 UTF-16 起始位置（与 NSString / Core Text 的 NSRange 一致）。
struct SpeechSegment: Equatable {
    let text: String
    let location: Int
}

/// 将长文本切成适合单次 TTS 请求的片段，保持标点与 Unicode 字符完整。
enum SpeechSegmenter {
    static let defaultMaxLength = 600

    static func segments(of text: String, maxLength: Int = defaultMaxLength) -> [String] {
        details(of: text, maxLength: maxLength).map(\.text)
    }

    /// 返回带原文字符偏移的分段，供阅读器在朗读时同步翻页。
    static func details(of text: String, maxLength: Int = defaultMaxLength) -> [SpeechSegment] {
        let limit = max(1, maxLength)
        let source = text as NSString
        var result: [SpeechSegment] = []
        for paragraph in paragraphs(in: source) {
            var currentText = ""
            var currentLocation = 0
            func flush() {
                if !currentText.isEmpty {
                    result.append(SpeechSegment(text: currentText, location: currentLocation))
                    currentText = ""
                }
            }
            for sentence in sentenceUnits(in: paragraph.text, offset: paragraph.location) {
                if sentence.text.count > limit {
                    flush()
                    result.append(contentsOf: hardSplit(sentence, limit: limit))
                } else if currentText.isEmpty {
                    currentText = sentence.text
                    currentLocation = sentence.location
                } else if currentText.count + sentence.text.count <= limit {
                    currentText += sentence.text
                } else {
                    flush()
                    currentText = sentence.text
                    currentLocation = sentence.location
                }
            }
            flush()
        }
        return result
    }

    private static let terminators: Set<Character> = ["。", "！", "？", "!", "?", "；", ";", "…", "."]

    /// 按换行拆分段落，丢弃空段落，保留每段的 UTF-16 起点。
    private static func paragraphs(in source: NSString) -> [SpeechSegment] {
        var output: [SpeechSegment] = []
        var start = 0
        for index in 0..<source.length {
            let unit = source.character(at: index)
            if unit == 10 || unit == 13 {
                appendParagraph(source, start: start, end: index, to: &output)
                start = index + 1
            }
        }
        appendParagraph(source, start: start, end: source.length, to: &output)
        return output
    }

    private static func appendParagraph(_ source: NSString, start: Int, end: Int, to output: inout [SpeechSegment]) {
        guard end > start else { return }
        var begin = start
        while begin < end, isWhitespace(source.character(at: begin)) { begin += 1 }
        var finish = end
        while finish > begin, isWhitespace(source.character(at: finish - 1)) { finish -= 1 }
        guard finish > begin else { return }
        let text = source.substring(with: NSRange(location: begin, length: finish - begin))
        output.append(SpeechSegment(text: text, location: begin))
    }

    private static func isWhitespace(_ unit: unichar) -> Bool {
        unit == 9 || unit == 10 || unit == 13 || unit == 32 || unit == 0x3000
    }

    /// 段内按句末标点拆分；位置相对原文累加。
    private static func sentenceUnits(in paragraph: String, offset: Int) -> [SpeechSegment] {
        let source = paragraph as NSString
        var output: [SpeechSegment] = []
        var start = 0
        var index = 0
        while index < source.length {
            let range = source.rangeOfComposedCharacterSequence(at: index)
            let character = source.substring(with: range)
            index = NSMaxRange(range)
            if let first = character.first, terminators.contains(first) {
                appendSentence(source, start: start, end: index, offset: offset, to: &output)
                start = index
            }
        }
        appendSentence(source, start: start, end: source.length, offset: offset, to: &output)
        return output
    }

    private static func appendSentence(_ source: NSString, start: Int, end: Int, offset: Int, to output: inout [SpeechSegment]) {
        guard end > start else { return }
        let text = source.substring(with: NSRange(location: start, length: end - start))
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let leading = text.prefix { $0.isWhitespace }.utf16.count
        output.append(SpeechSegment(text: trimmed, location: offset + start + leading))
    }

    private static func hardSplit(_ unit: SpeechSegment, limit: Int) -> [SpeechSegment] {
        var output: [SpeechSegment] = []
        let source = unit.text as NSString
        var current = ""
        var currentLocation = unit.location
        var index = 0
        while index < source.length {
            let range = source.rangeOfComposedCharacterSequence(at: index)
            if current.count >= limit {
                output.append(SpeechSegment(text: current, location: currentLocation))
                current = ""
                currentLocation = unit.location + range.location
            }
            current += source.substring(with: range)
            index = NSMaxRange(range)
        }
        if !current.isEmpty {
            output.append(SpeechSegment(text: current, location: currentLocation))
        }
        return output
    }
}
