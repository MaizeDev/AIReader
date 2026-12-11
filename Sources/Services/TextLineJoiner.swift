import Foundation

/// 文本行合并规则，TXT 与 PDF 共用。
///
/// 中文行之间不插空格；英文单词之间补一个空格；英文行尾连字符断词时去掉连字符。
enum TextLineJoiner {
    static func join(_ lines: [String]) -> String {
        lines.reduce("") { partial, line in
            partial.isEmpty ? line : join(partial, line)
        }
    }

    static func join(_ left: String, _ right: String) -> String {
        guard let leftLast = left.last else { return right }
        guard let rightFirst = right.first else { return left }

        // 英文断词：processing-\nmethods -> processingmethods
        if leftLast == "-", left.count > 1 {
            let beforeHyphen = left[left.index(left.endIndex, offsetBy: -2)]
            if beforeHyphen.isASCII, beforeHyphen.isLetter,
               rightFirst.isASCII, rightFirst.isLowercase {
                return String(left.dropLast()) + right
            }
        }

        if isCJK(leftLast) && isCJK(rightFirst) {
            return left + right
        }
        return left + " " + right
    }

    /// 该行是否以段落级标点收尾。
    static func endsParagraph(_ line: String) -> Bool {
        guard let last = line.last else { return true }
        if "。！？!?…".contains(last) { return true }
        return false
    }

    static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x3000...0x303F:
            return true
        default:
            return false
        }
    }
}
