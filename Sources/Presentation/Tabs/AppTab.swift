import Foundation

/// 底部 Tab。搜索用系统的 search 角色 tab，单独显示成右侧的圆形按钮。
enum AppTab: String, Hashable, Sendable {
    case shelf
    case notes
    case settings
    case search
}
