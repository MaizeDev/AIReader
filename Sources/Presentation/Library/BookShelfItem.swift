import SwiftUI
import UniformTypeIdentifiers

struct BookShelfItem: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let book: Book
    let transition: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            BookCoverArtwork(book: book, compact: true)
                .matchedTransitionSource(id: book.id, in: transition)
                .shadow(color: Palette.shelfShadow, radius: 8, x: 2, y: 4)

            Text(book.displayTitle)
                .font(Typography.shelfTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !book.displayAuthor.isEmpty {
                Text(book.displayAuthor)
                    .font(Typography.shelfAuthor)
                    .foregroundStyle(Palette.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

extension UTType {
    static let epub = UTType(filenameExtension: "epub") ?? .data
}

struct BookShelfRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let book: Book
    let progress: ReadingProgress?
    let transition: Namespace.ID

    var body: some View {
        HStack(spacing: Spacing.md) {
            BookCoverArtwork(book: book, showsFormatBadge: false)
                .frame(width: Spacing.listCoverWidth)
                .matchedTransitionSource(id: book.id, in: transition)
                .shadow(color: Palette.shelfShadow, radius: 3, y: 2)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(book.displayTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                if !book.displayAuthor.isEmpty {
                    Text(book.displayAuthor).font(.subheadline).lineLimit(1)
                }
                Text(book.shelfProgress(progress)).font(.footnote.monospacedDigit())
            }
            .foregroundStyle(Palette.secondaryInk)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.screenMargin)
        .contentShape(Rectangle())
    }
}
