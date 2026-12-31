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

    private static let terminators: Set<Character> = ["。", "！", "？", "!", "?", "；", ";", "…", "."]

    /// 按字素扫描，位置按原文 UTF-16 单元累加。取消时丢弃全部结果，不返回可播放的前缀。
    static func details(
        of text: String,
        maxLength: Int = defaultMaxLength,
        firstMaxLength: Int? = nil,
        isCancelled: () -> Bool = { Task.isCancelled }
    ) -> [SpeechSegment] {
        let regularLimit = max(1, maxLength)
        var limit = min(regularLimit, max(1, firstMaxLength ?? regularLimit))
        var result: [SpeechSegment] = []
        var current = ""
        var currentLength = 0
        var currentLocation = 0
        func flush() {
            guard currentLength > 0 else { return }
            result.append(SpeechSegment(text: current, location: currentLocation))
            limit = regularLimit
            current = ""
            currentLength = 0
        }

        var start = text.startIndex
        var index = start
        var offset = 0
        var location = 0
        var scanned = 0
        var paragraphStart = true
        while index < text.endIndex {
            if scanned.isMultiple(of: 512), isCancelled() { return [] }
            scanned += 1
            let character = text[index]
            // CRLF 是一个字素，但在原文中占两个 UTF-16 单元。
            let paragraphEnd = character == "\n" || character == "\r" || character == "\r\n"
            let before = index
            text.formIndex(after: &index)
            offset += character.utf16.count
            guard paragraphEnd || index == text.endIndex || terminators.contains(character) else { continue }

            var sentence = text[start..<(paragraphEnd ? before : index)]
            guard trim(&sentence, paragraphStart: paragraphStart, location: &location, isCancelled: isCancelled) else {
                return []
            }
            if !sentence.isEmpty {
                if currentLength > 0, sentence.prefix(limit - currentLength).endIndex < sentence.endIndex {
                    // 整句放不下时先输出当前段，再用新的段长重新处理该句。
                    flush()
                }
                if limit < regularLimit {
                    let first = sentence.prefix(limit)
                    if first.endIndex < sentence.endIndex {
                        result.append(SpeechSegment(text: String(first), location: location))
                        limit = regularLimit
                        location += first.utf16.count
                        sentence = sentence[first.endIndex...]
                    }
                }
                var chunk = sentence.prefix(limit)
                if chunk.endIndex < sentence.endIndex {
                    // 长句独立硬切，最后不足一段的尾句也不与下一句合并，保持已有断点索引。
                    flush()
                    while !chunk.isEmpty {
                        if isCancelled() { return [] }
                        result.append(SpeechSegment(text: String(chunk), location: location))
                        location += chunk.utf16.count
                        chunk = sentence[chunk.endIndex...].prefix(limit)
                    }
                } else {
                    let length = sentence.count
                    if currentLength == 0 { currentLocation = location }
                    // 裁剪句首空白后，组合符可能与前句末字素合并；仅在这种拼接时重新计数。
                    let joinsAfterTrim = currentLength > 0 && sentence.startIndex != start
                    current.append(contentsOf: sentence)
                    currentLength = joinsAfterTrim ? current.count : currentLength + length
                }
            }
            if paragraphEnd { flush() }
            paragraphStart = paragraphEnd
            start = index
            location = offset
        }
        flush()
        return isCancelled() ? [] : result
    }

    /// 兼容原断点：段首先略过普通空格、制表符和全角空格，句首偏移按 Character.isWhitespace
    /// 计算，而正文按 Foundation 空白集合裁剪（还包括 U+200B）。只移动切片边界，不复制整句。
    private static func trim(
        _ sentence: inout Substring, paragraphStart: Bool, location: inout Int, isCancelled: () -> Bool
    ) -> Bool {
        func isParagraphSpace(_ scalar: Unicode.Scalar) -> Bool {
            scalar == " " || scalar == "\t" || scalar == "　"
        }
        if paragraphStart {
            while let scalar = sentence.unicodeScalars.first, isParagraphSpace(scalar) {
                if isCancelled() { return false }
                sentence.unicodeScalars.removeFirst()
                location += 1
            }
        }
        // 只有段末可能以空白结尾，其他句子都以标点结尾。
        while let scalar = sentence.unicodeScalars.last, isParagraphSpace(scalar) {
            if isCancelled() { return false }
            sentence.unicodeScalars.removeLast()
        }
        for character in sentence {
            guard character.isWhitespace else { break }
            if isCancelled() { return false }
            location += character.utf16.count
        }
        let spaces = CharacterSet.whitespacesAndNewlines
        while let first = sentence.unicodeScalars.first, spaces.contains(first) {
            if isCancelled() { return false }
            sentence.unicodeScalars.removeFirst()
        }
        while let last = sentence.unicodeScalars.last, spaces.contains(last) {
            if isCancelled() { return false }
            sentence.unicodeScalars.removeLast()
        }
        return true
    }
}
