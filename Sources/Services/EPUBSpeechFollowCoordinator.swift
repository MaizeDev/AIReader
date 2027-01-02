import Observation
import ReadiumShared

/// Readium 的 go 不保证响应 Task 取消。保留唯一 drain，等实际返回后再处理最新目标。
@MainActor
@Observable
final class EPUBSpeechFollowCoordinator {
    enum Target: Equatable {
        case speech(EPUBSpeechAnchor)
        case contents(Link)
    }

    private(set) var isNavigating = false
    private(set) var confirmedAnchor: EPUBSpeechAnchor?
    private(set) var pendingTarget: Target?
    private var navigatorID: ObjectIdentifier?
    private var generation: UInt64 = 0
    private var speechGeneration: UInt64 = 0
    private var navigate: (@MainActor (Target) async -> Bool)?
    private var willNavigate: (@MainActor () -> Void)?
    private var drainTask: Task<Void, Never>?
    private var needsNavigation = false

    func activate(
        navigator: AnyObject,
        navigate: @escaping @MainActor (Target) async -> Bool,
        willNavigate: @escaping @MainActor () -> Void
    ) {
        let identity = ObjectIdentifier(navigator)
        guard navigatorID != identity else { return }
        generation &+= 1
        navigatorID = identity
        self.navigate = navigate
        self.willNavigate = willNavigate
        pendingTarget = nil
        confirmedAnchor = nil
        needsNavigation = false
    }

    func deactivate() {
        generation &+= 1
        navigatorID = nil
        navigate = nil
        willNavigate = nil
        pendingTarget = nil
        confirmedAnchor = nil
        needsNavigation = false
        // 不取消或清空 drainTask；快速重新出现也必须等待旧 go 真正完成。
    }

    func clearSpeechTarget() {
        speechGeneration &+= 1
        if case .speech = pendingTarget { pendingTarget = nil }
        confirmedAnchor = nil
        needsNavigation = true
    }

    /// 手动翻页的正文已由实际可见 Range 核实，后续朗读回调无需再 go 到同一锚点。
    func recordVisibleAnchor(_ anchor: EPUBSpeechAnchor) {
        guard !isNavigating else { return }
        confirmedAnchor = anchor
        pendingTarget = nil
        needsNavigation = false
    }

    @discardableResult
    func request(_ target: Target) -> Task<Void, Never>? {
        guard navigatorID != nil else { return nil }
        pendingTarget = target
        guard drainTask == nil else { return drainTask }
        isNavigating = true
        let task = Task { await drain() }
        drainTask = task
        return task
    }

    private func drain() async {
        defer {
            drainTask = nil
            isNavigating = false
        }
        var attemptedTarget: Target?
        var failures = 0
        while navigatorID != nil, let target = pendingTarget, let navigate {
            if case .speech(let anchor) = target, anchor == confirmedAnchor, !needsNavigation {
                pendingTarget = nil
                continue
            }
            if target != attemptedTarget {
                attemptedTarget = target
                failures = 0
            }
            let revision = generation
            let speechRevision = speechGeneration
            let isSpeech: Bool
            if case .speech = target { isSpeech = true } else { isSpeech = false }
            needsNavigation = true
            willNavigate?()
            let succeeded = await navigate(target)
            guard revision == generation, !isSpeech || speechRevision == speechGeneration else {
                attemptedTarget = nil
                failures = 0
                continue
            }
            if succeeded {
                if case .speech(let anchor) = target {
                    confirmedAnchor = anchor
                } else {
                    confirmedAnchor = nil
                }
                needsNavigation = false
                if pendingTarget == target { pendingTarget = nil }
                attemptedTarget = nil
                failures = 0
            } else if pendingTarget == target {
                failures += 1
                // 未就绪或导航失败最多再试一次，保留目标等待下次明确的请求/就绪事件。
                if failures == 2 { return }
                await Task.yield()
            }
        }
    }
}
