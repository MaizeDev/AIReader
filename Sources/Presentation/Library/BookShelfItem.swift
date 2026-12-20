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
            if !metadata.author.isEmpty {
                Text(metadata.author)
                    .font(Typography.shelfAuthor)
                    .foregroundStyle(Palette.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(book.shelfIdentity)
    }
}

struct BookPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: configuration.isPressed)
    }
}
