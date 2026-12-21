import Foundation
import SwiftData

@Model
final class PDFInk {
    var pageIndex: Int
    @Attribute(.externalStorage) var data: Data
    var book: Book?

    init(pageIndex: Int, data: Data) {
        self.pageIndex = pageIndex
        self.data = data
    }
}
