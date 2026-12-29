import SwiftUI

extension Book {
    var shelfIdentity: String {
        [displayTitle, format.displayName, displayAuthor]
            .filter { !$0.isEmpty }
            .joined(separator: "，")
    }
}

struct BookShelfItem: View {
    let book: Book

    var body: some View {
        let metadata = book.displayMetadata
        VStack(alignment: .leading, spacing: Spacing.xs) {
            BookCoverArtwork(book: book)
                .shadow(color: Palette.shelfShadow, radius: 8, x: 2, y: 4)
            Text(metadata.title)
                .font(Typography.shelfTitle)
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
                .minimumScaleFactor(0.8)
            if !metadata.author.isEmpty {
                Text(metadata.author)
                    .font(Typography.shelfAuthor)
                    .foregroundStyle(Palette.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(book.shelfIdentity)
    }
}

struct BookPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let isOpening: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || isOpening
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.92 : 1)
            .opacity(pressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: pressed)
    }
}
