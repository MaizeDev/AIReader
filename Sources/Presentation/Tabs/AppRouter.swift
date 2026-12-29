import Observation

/// 跨页面切换底部 Tab 的轻量路由（如朗读失败提示里的「前往设置」）。
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()
    var selectedTab: AppTab = .shelf
}
