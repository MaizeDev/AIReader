import ReadiumShared
import XCTest

@testable import AIReader

@MainActor
final class EPUBSpeechFollowTests: XCTestCase {
    func testLatestTargetReplacesIntermediateTargetWithoutOverlappingNavigation() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.speech(epubVisibleTestAnchor(0)))
        await fulfillment(of: [first], timeout: 2)
        follow.request(.speech(epubVisibleTestAnchor(10)))
        follow.request(.speech(epubVisibleTestAnchor(20)))
        XCTAssertEqual(probe.targets.count, 1)
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        XCTAssertEqual(probe.targets, [.speech(epubVisibleTestAnchor(0)), .speech(epubVisibleTestAnchor(20))])
        probe.finish(1, true)
        await task?.value
        XCTAssertEqual(follow.confirmedAnchor?.offset, 20)
        XCTAssertNil(follow.pendingTarget)
        XCTAssertEqual(probe.maximumConcurrent, 1)
    }

    func testReturningToConfirmedAWhileBIsInFlightStillNavigatesBackToA() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let a = epubVisibleTestAnchor(0)
        let b = epubVisibleTestAnchor(10)
        follow.recordVisibleAnchor(a)
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.speech(b))
        await fulfillment(of: [first], timeout: 2)
        follow.request(.speech(a))
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        XCTAssertEqual(probe.targets, [.speech(b), .speech(a)])
        probe.finish(1, true)
        await task?.value
        XCTAssertEqual(follow.confirmedAnchor, a)
        XCTAssertEqual(probe.maximumConcurrent, 1)
    }

    func testABADuringFirstNavigationDoesNotPerformSupersededB() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let a = epubVisibleTestAnchor(0)
        let first = probe.expectStart(0)
        let task = follow.request(.speech(a))
        await fulfillment(of: [first], timeout: 2)
        follow.request(.speech(epubVisibleTestAnchor(10)))
        follow.request(.speech(a))
        probe.finish(0, true)
        await task?.value
        XCTAssertEqual(probe.targets, [.speech(a)])
        XCTAssertEqual(follow.confirmedAnchor, a)
    }

    func testFailureRetriesAreBoundedAndPendingTargetCanRetryWhenReady() async {
        let follow = EPUBSpeechFollowCoordinator()
        let navigator = NSObject()
        var attempts = 0
        follow.activate(navigator: navigator, navigate: { _ in
            attempts += 1
            return attempts > 2
        }, willNavigate: {})
        let target = EPUBSpeechFollowCoordinator.Target.speech(epubVisibleTestAnchor(10))
        await follow.request(target)?.value
        XCTAssertEqual(attempts, 2)
        XCTAssertNil(follow.confirmedAnchor)
        XCTAssertEqual(follow.pendingTarget, target)
        XCTAssertFalse(follow.isNavigating)
        await follow.request(target)?.value
        XCTAssertEqual(attempts, 3)
        XCTAssertEqual(follow.confirmedAnchor?.offset, 10)
        XCTAssertNil(follow.pendingTarget)
    }

    func testFailedNavigationDoesNotConfirmTargetOrTrustAnEarlierVisiblePage() async {
        let follow = EPUBSpeechFollowCoordinator()
        let navigator = NSObject()
        let a = epubVisibleTestAnchor(0)
        let b = epubVisibleTestAnchor(10)
        var targets: [EPUBSpeechFollowCoordinator.Target] = []
        follow.activate(navigator: navigator, navigate: { target in
            targets.append(target)
            return target == .speech(a)
        }, willNavigate: {})
        follow.recordVisibleAnchor(a)
        await follow.request(.speech(b))?.value
        XCTAssertEqual(follow.confirmedAnchor, a)
        XCTAssertEqual(follow.pendingTarget, .speech(b))
        await follow.request(.speech(a))?.value
        XCTAssertEqual(targets, [.speech(b), .speech(b), .speech(a)])
        XCTAssertEqual(follow.confirmedAnchor, a)
    }

    func testRequestBeforeNavigatorIsAvailableDoesNotMarkTargetAsCompleted() async {
        let follow = EPUBSpeechFollowCoordinator()
        let target = EPUBSpeechFollowCoordinator.Target.speech(epubVisibleTestAnchor(10))
        XCTAssertNil(follow.request(target))
        XCTAssertNil(follow.confirmedAnchor)
        let navigator = NSObject()
        var attempts = 0
        follow.activate(navigator: navigator, navigate: { _ in attempts += 1; return true }, willNavigate: {})
        await follow.request(target)?.value
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(follow.confirmedAnchor?.offset, 10)
    }

    func testRapidDisappearAndReappearWaitsForUncancellableOldNavigation() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.speech(epubVisibleTestAnchor(0)))
        await fulfillment(of: [first], timeout: 2)
        follow.deactivate()
        activate(follow, probe)
        follow.request(.speech(epubVisibleTestAnchor(10)))
        XCTAssertTrue(follow.isNavigating)
        XCTAssertEqual(probe.targets.count, 1)
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        XCTAssertNil(follow.confirmedAnchor, "old go must not confirm a new visibility session")
        probe.finish(1, true)
        await task?.value
        XCTAssertEqual(follow.confirmedAnchor?.offset, 10)
        XCTAssertEqual(probe.maximumConcurrent, 1)
    }

    func testReplacingNavigatorDoesNotAcceptOldCompletionOrStartConcurrentGo() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        let oldNavigator = NSObject()
        let newNavigator = NSObject()
        follow.activate(navigator: oldNavigator, navigate: probe.go, willNavigate: {})
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.speech(epubVisibleTestAnchor(0)))
        await fulfillment(of: [first], timeout: 2)
        follow.activate(navigator: newNavigator, navigate: probe.go, willNavigate: {})
        follow.request(.speech(epubVisibleTestAnchor(10)))
        XCTAssertEqual(probe.targets.count, 1)
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        XCTAssertNil(follow.confirmedAnchor)
        probe.finish(1, true)
        await task?.value
        XCTAssertEqual(follow.confirmedAnchor?.offset, 10)
        XCTAssertEqual(probe.maximumConcurrent, 1)
    }

    func testDisappearWithoutReplacementRejectsLateSuccess() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let task = follow.request(.speech(epubVisibleTestAnchor(0)))
        await fulfillment(of: [first], timeout: 2)
        follow.deactivate()
        probe.finish(0, true)
        await task?.value
        XCTAssertNil(follow.confirmedAnchor)
        XCTAssertNil(follow.pendingTarget)
        XCTAssertFalse(follow.isNavigating)
        XCTAssertNil(follow.request(.speech(epubVisibleTestAnchor(10))))
    }

    func testClearingSpeechRejectsLateGoButAllowsNewSpeechTarget() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.speech(epubVisibleTestAnchor(0)))
        await fulfillment(of: [first], timeout: 2)
        follow.clearSpeechTarget()
        follow.request(.speech(epubVisibleTestAnchor(20)))
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        XCTAssertNil(follow.confirmedAnchor)
        probe.finish(1, true)
        await task?.value
        XCTAssertEqual(follow.confirmedAnchor?.offset, 20)
        XCTAssertEqual(probe.maximumConcurrent, 1)
    }

    func testContentsNavigationWaitsForFollowAndInvalidatesConfirmedSpeechPage() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.speech(epubVisibleTestAnchor(0)))
        await fulfillment(of: [first], timeout: 2)
        let link = Link(href: "chapter.xhtml")
        follow.request(.contents(link))
        XCTAssertEqual(probe.targets.count, 1)
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        XCTAssertEqual(probe.targets.last, .contents(link))
        probe.finish(1, true)
        await task?.value
        XCTAssertNil(follow.confirmedAnchor)
        XCTAssertNil(follow.pendingTarget)
        XCTAssertEqual(probe.maximumConcurrent, 1)
    }

    func testClearingSpeechDuringContentsNavigationDoesNotRepeatTheContentsGo() async {
        let follow = EPUBSpeechFollowCoordinator()
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let link = Link(href: "chapter.xhtml")
        let task = follow.request(.contents(link))
        await fulfillment(of: [first], timeout: 2)
        follow.clearSpeechTarget()
        probe.finish(0, true)
        await task?.value
        XCTAssertEqual(probe.targets, [.contents(link)])
        XCTAssertNil(follow.pendingTarget)
    }

    func testFailedContentsNavigationKeepsPendingTargetAndAllowsNewSpeechTarget() async {
        let follow = EPUBSpeechFollowCoordinator()
        let navigator = NSObject()
        var attempts = 0
        follow.activate(navigator: navigator, navigate: { _ in attempts += 1; return false }, willNavigate: {})
        let contents = EPUBSpeechFollowCoordinator.Target.contents(Link(href: "chapter.xhtml"))
        await follow.request(contents)?.value
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(follow.pendingTarget, contents)
        XCTAssertNil(follow.confirmedAnchor)
        let probe = NavigationProbe()
        activate(follow, probe)
        let first = probe.expectStart(0)
        let last = probe.expectStart(1)
        let task = follow.request(.contents(Link(href: "chapter.xhtml")))
        await fulfillment(of: [first], timeout: 2)
        follow.request(.speech(epubVisibleTestAnchor(10)))
        probe.finish(0, true)
        await fulfillment(of: [last], timeout: 2)
        probe.finish(1, true)
        await task?.value
        XCTAssertEqual(follow.confirmedAnchor?.offset, 10)
    }

    func testVisibleAnchorAndAlreadyConfirmedTargetDoNotTriggerRedundantGo() async {
        let follow = EPUBSpeechFollowCoordinator()
        let navigator = NSObject()
        var attempts = 0
        follow.activate(navigator: navigator, navigate: { _ in attempts += 1; return true }, willNavigate: {})
        let a = epubVisibleTestAnchor(0)
        follow.recordVisibleAnchor(a)
        await follow.request(.speech(a))?.value
        XCTAssertEqual(attempts, 0)
        await follow.request(.speech(epubVisibleTestAnchor(10)))?.value
        await follow.request(.speech(epubVisibleTestAnchor(10)))?.value
        XCTAssertEqual(attempts, 1)
    }

    private func activate(_ follow: EPUBSpeechFollowCoordinator, _ probe: NavigationProbe) {
        follow.activate(navigator: probe, navigate: probe.go, willNavigate: {})
    }
}

@MainActor
private final class NavigationProbe {
    private(set) var targets: [EPUBSpeechFollowCoordinator.Target] = []
    private(set) var maximumConcurrent = 0
    private var concurrent = 0
    private var started: [Int: XCTestExpectation] = [:]
    private var continuations: [Int: CheckedContinuation<Bool, Never>] = [:]

    func expectStart(_ index: Int) -> XCTestExpectation {
        let expectation = XCTestExpectation(description: "navigation \(index) starts")
        started[index] = expectation
        return expectation
    }

    func go(_ target: EPUBSpeechFollowCoordinator.Target) async -> Bool {
        let index = targets.count
        targets.append(target)
        concurrent += 1
        maximumConcurrent = max(maximumConcurrent, concurrent)
        return await withCheckedContinuation {
            continuations[index] = $0
            started[index]?.fulfill()
        }
    }

    func finish(_ index: Int, _ result: Bool) {
        guard let continuation = continuations.removeValue(forKey: index) else {
            XCTFail("navigation \(index) did not start")
            return
        }
        concurrent -= 1
        continuation.resume(returning: result)
    }
}
