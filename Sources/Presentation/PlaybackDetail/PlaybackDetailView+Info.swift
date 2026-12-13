import SwiftUI
import UIKit

// 书名、当前句与进度区。
extension PlaybackDetailView {
    var titleBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(book.displayTitle)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(Palette.playbackInk)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Palette.playbackSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.displayTitle)，\(subtitle)")
    }

    var sentencePreview: some View {
        Text(currentSentenceText)
            .font(.callout)
            .foregroundStyle(Palette.playbackSecondary)
            .multilineTextAlignment(.leading)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("当前句")
            .accessibilityValue(currentSentenceText)
    }


    var metadataLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.xs))
    }

    var progress: some View {
        VStack(spacing: Spacing.xs) {
            CapsuleProgressBar(value: playbackProgress)

            metadataLayout {
                Text(chapterTitle ?? "全书")
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                // 音频缓存状态：让用户一眼看出这一句是离线可播还是现场合成。
                Label(cacheStatusLabel, systemImage: cacheStatusSymbol)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                Text(positionLabel)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.caption)
            .foregroundStyle(Palette.playbackSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("朗读进度")
        .accessibilityValue("\(chapterTitle ?? "全书")，\(positionLabel)，\(cacheStatusLabel)")
    }

    var cacheStatusLabel: String {
        ownsQueue && controller.isCurrentSentenceCached() ? "已缓存" : "现场合成"
    }

    var cacheStatusSymbol: String {
        ownsQueue && controller.isCurrentSentenceCached() ? "arrow.down.circle.fill" : "waveform"
    }
}
