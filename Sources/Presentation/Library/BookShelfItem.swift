import SwiftUI
import UniformTypeIdentifiers

struct BookShelfItem: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            BookCoverArtwork(book: book, compact: true)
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
