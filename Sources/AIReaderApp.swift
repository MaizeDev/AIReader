import SwiftData
import SwiftUI

@main
struct AIReaderApp: App {
    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
        .modelContainer(for: [Book.self, ReadingProgress.self, ReadingBookmark.self])
    }
}
