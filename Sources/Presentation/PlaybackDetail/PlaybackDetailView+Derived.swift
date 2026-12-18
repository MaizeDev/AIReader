import SwiftUI
import UIKit

// 派生数据与无障碍文案。
extension PlaybackDetailView {
    var subtitle: String {
        // 章节已经出现在进度行左侧，这里只放作者，避免同一行信息重复。
        if !book.displayAuthor.isEmpty { return book.displayAuthor }
        return book.format.displayName
    }

    var displayIndex: Int {
        if ownsQueue, controller.activeSentenceID != nil { return controller.currentIndex }
        return playbackStartID.flatMap { id in sentences.firstIndex { $0.id == id } } ?? 0
    }

    var currentSentence: Sentence? {
        sentences.indices.contains(displayIndex) ? sentences[displayIndex] : nil
    }

    var currentSentenceText: String {
        currentSentence?.originalText ?? "点按播放，从当前位置开始逐句朗读。"
    }

    var chapterTitle: String? {
        guard let sentence = currentSentence else { return nil }
        let title = index.chapterTitle(for: sentence.id)
        return title?.isEmpty == false ? title : nil
    }

    var positionLabel: String {
        let total = sentences.count
        guard total > 0 else { return "" }
        let position = min(displayIndex + 1, total)
        return "第 \(position) / \(total) 句"
    }

    var playbackProgress: Double {
        guard !sentences.isEmpty else { return 0 }
        return Double(min(displayIndex, sentences.count - 1)) / Double(max(sentences.count - 1, 1))
    }

    var voiceLanguages: [String] {
        let languages = SpeechLanguage.prefixes(in: sentences.map(\.languageCode))
        let candidates = languages.isEmpty ? ["zh"] : languages
        return candidates.filter { !controller.voices(for: $0).isEmpty }
    }

    var playAccessibilityLabel: String {
        if isPlaying { return "暂停朗读" }
        if isPaused { return "继续朗读" }
        return resumeSentenceID == nil ? "开始朗读" : "从上次听到的句子继续"
    }
}
