import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// 弹窗与对话框使用的绑定。
extension LibraryView {
    var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    var removalConfirmationPresented: Binding<Bool> {
        Binding(
            get: { !pendingRemoval.isEmpty },
            set: { if !$0 { pendingRemoval = [] } }
        )
    }

    var importReportPresented: Binding<Bool> {
        Binding(
            get: { importReport != nil },
            set: { if !$0 { importReport = nil } }
        )
    }

    var duplicateMessagePresented: Binding<Bool> {
        Binding(
            get: { duplicateMessage != nil },
            set: { if !$0 { duplicateMessage = nil } }
        )
    }
}
