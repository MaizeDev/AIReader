import Foundation

/// 阅读页排版偏好的纯函数部分。
///
/// 抽出来是为了让「用户设置 → 各格式实际排版参数」的换算可被单元测试覆盖，
/// 也避免同一套换算在 TXT / EPUB / PDF 三条路径里各写一遍。
enum ReaderTypographyRules {
    /// TXT 行距是点数，EPUB 行高是倍数：把 4…20pt 映射到约 1.1…2.0 倍，两者观感一致。
    static func epubLineHeight(forPointSpacing pointSpacing: Double) -> Double {
        let normalized = min(max((pointSpacing - 4) / 16, 0), 1)
        return 1.1 + normalized * 0.9
    }
}
