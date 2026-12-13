import Foundation

/// PDF 页码换算。
///
/// 界面上的页码从 1 开始，`PDFView`/进度模型里从 0 开始；换算集中在这里，避免各层各写一遍。
enum PDFPageNavigation {
    /// 把任意页码夹到 `0..<pageCount`。空文档返回 0。
    static func clampedPage(_ page: Int, pageCount: Int) -> Int {
        guard pageCount > 0 else { return 0 }
        return min(max(page, 0), pageCount - 1)
    }

    /// 解析用户输入的页码（1 起）。非数字、0、超出范围一律返回 nil，
    /// 界面据此禁用跳转按钮而不是悄悄跳到别处。
    static func pageIndex(fromInput text: String, pageCount: Int) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let entered = Int(trimmed),
              entered >= 1,
              entered <= pageCount else { return nil }
        return entered - 1
    }

    /// 展示用页码（1 起）。
    static func displayNumber(for pageIndex: Int, pageCount: Int) -> Int {
        clampedPage(pageIndex, pageCount: pageCount) + 1
    }
}
