import SwiftUI
import UIKit

struct BookCoverArtwork: View {
    let book: Book
    var compact = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            backgroundArtwork

            LinearGradient(
                colors: [.clear, .black.opacity(0.78)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: compact ? 7 : 10) {
                Text(book.format.displayName.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer(minLength: 8)
                Text(book.title)
                    .font(compact
                          ? .system(.headline, design: .serif, weight: .semibold)
                          : .system(.title, design: .serif, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(compact ? 4 : 6)
                    .multilineTextAlignment(.leading)
                if !book.author.isEmpty {
                    Text(book.author)
                        .font(compact ? .caption : .subheadline)
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(2)
                }
            }
            .padding(compact ? 14 : 24)
        }
        .clipShape(RoundedRectangle(cornerRadius: compact ? 7 : 9, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(book.title)，\(book.format.displayName)\(book.author.isEmpty ? "" : "，\(book.author)")")
    }

    @ViewBuilder
    private var backgroundArtwork: some View {
        if let coverFileName = book.coverFileName,
           let booksURL = try? FileManager.default.url(
               for: .applicationSupportDirectory,
               in: .userDomainMask,
               appropriateFor: nil,
               create: false
           ).appending(path: "Books", directoryHint: .isDirectory),
           let image = UIImage(contentsOfFile: booksURL.appending(path: coverFileName).path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            AIReaderPalette.cover(for: book.title)
        }
    }
}
