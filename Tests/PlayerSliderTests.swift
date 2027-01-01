import AVFoundation
import SwiftUI
import UIKit
import XCTest

@testable import AIReader

@MainActor
final class PlayerSliderTests: XCTestCase {
    func testContinuousEndpointsPreviewAndCommitExactDoubleBounds() {
        for bounds in [0.1...60.1, -0.1...10.1] {
            let probe = SliderProbe(bounds: bounds)
            for endpoint in [bounds.lowerBound, bounds.upperBound] {
                probe.slider.value = Float(endpoint)
                probe.coordinator.drag(probe.slider)
                XCTAssertEqual(probe.preview, endpoint)
                XCTAssertTrue(probe.commits.isEmpty)
                probe.coordinator.finish(probe.slider)
                XCTAssertNil(probe.preview)
                XCTAssertEqual(probe.commits, [endpoint])
                probe.commits = []
            }
        }
    }

    func testInteriorAndAdjacentFloatValuesAreNotSnappedToEndpoints() {
        let probe = SliderProbe(bounds: 0.1...60.1)
        for value in [probe.slider.minimumValue.nextUp, Float(23.7), probe.slider.maximumValue.nextDown] {
            probe.slider.value = value
            probe.coordinator.drag(probe.slider)
            XCTAssertEqual(probe.preview, Double(value))
            probe.coordinator.finish(probe.slider)
            XCTAssertEqual(probe.commits.last, Double(value))
        }
    }

    func testDiscreteRoundingEndpointsAndSingleSegmentRemainUnchanged() {
        let probe = SliderProbe(bounds: 1...5, discrete: true)
        for value: Float in [1, 2.6, 5] {
            probe.slider.value = value
            probe.coordinator.finish(probe.slider)
            XCTAssertEqual(probe.commits.last, Double(value.rounded()))
        }
        let single = SliderProbe(bounds: 1...1, discrete: true)
        single.coordinator.drag(single.slider)
        XCTAssertEqual(single.preview, 1)
        single.coordinator.finish(single.slider)
        XCTAssertEqual(single.commits, [1])
    }

    func testCancelClearsPreviewWithoutCommitting() {
        let probe = SliderProbe(bounds: 0...60.1)
        probe.slider.value = probe.slider.maximumValue
        probe.coordinator.drag(probe.slider)
        probe.coordinator.cancel()
        XCTAssertNil(probe.preview)
        XCTAssertTrue(probe.commits.isEmpty)
    }

    func testHostedSliderUsesRealDragCancelAndValueChangedWiring() async throws {
        let probe = SliderProbe(bounds: 0...60.1)
        let host = UIHostingController(rootView: probe.view)
        let (slider, window) = try await hostedSlider(in: host)
        defer { window.isHidden = true; window.rootViewController = nil }
        XCTAssertFalse(slider.isContinuous)
        XCTAssertEqual(slider.maximumValue, Float(60.1))
        slider.value = slider.maximumValue
        slider.sendActions(for: .touchDragInside)
        XCTAssertEqual(probe.preview, 60.1)
        XCTAssertTrue(probe.commits.isEmpty)
        slider.sendActions(for: .touchCancel)
        XCTAssertNil(probe.preview)
        slider.sendActions(for: .valueChanged)
        XCTAssertEqual(probe.commits, [60.1])
        XCTAssertNil(probe.preview)
    }

    func testHostedDiscreteAccessibilityStepsOneSegmentAndClamps() async throws {
        let probe = SliderProbe(bounds: 1...3, discrete: true)
        let host = UIHostingController(rootView: probe.view)
        let (slider, window) = try await hostedSlider(in: host)
        defer { window.isHidden = true; window.rootViewController = nil }
        slider.accessibilityIncrement()
        slider.accessibilityIncrement()
        slider.accessibilityIncrement()
        slider.accessibilityDecrement()
        slider.accessibilityDecrement()
        slider.accessibilityDecrement()
        XCTAssertEqual(probe.commits, [2, 3, 3, 2, 1, 1])
    }

    func testMaximumOfNonIntegerDurationAdvancesPlayingReader() async throws {
        let fixture = SliderReaderFixture()
        defer { fixture.stop() }
        try await fixture.start(text: "甲。\n乙。")
        let probe = SliderProbe(bounds: 0...60.1, commit: fixture.reader.seek)
        probe.slider.value = probe.slider.maximumValue
        probe.coordinator.finish(probe.slider)
        XCTAssertEqual(fixture.reader.currentSegment, 1)
        try await waitUntil { fixture.reader.isPlaying && fixture.audio.players.count == 2 }
        XCTAssertEqual(fixture.audio.players.map(\.plays), [1, 1])
    }

    func testMaximumAdvancesPausedReaderWithoutPlayingUntilResume() async throws {
        let fixture = SliderReaderFixture()
        defer { fixture.stop() }
        try await fixture.start(text: "甲。\n乙。")
        fixture.reader.pause()
        let probe = SliderProbe(bounds: 0...60.1, commit: fixture.reader.seek)
        probe.slider.value = probe.slider.maximumValue
        probe.coordinator.finish(probe.slider)
        XCTAssertEqual(fixture.reader.currentSegment, 1)
        try await waitUntil { fixture.reader.state == .paused && fixture.audio.players.count == 2 }
        XCTAssertEqual(fixture.audio.players.map(\.plays), [1, 0])
        fixture.reader.resume()
        try await waitUntil { fixture.reader.isPlaying }
        XCTAssertEqual(fixture.audio.players.map(\.plays), [1, 1])
    }

    func testMaximumFinishesLastSegmentAndClearsProgressWhilePausedOrPlaying() async throws {
        for paused in [false, true] {
            let fixture = SliderReaderFixture()
            defer { fixture.stop() }
            try await fixture.start(text: "甲。")
            if paused { fixture.reader.pause() }
            XCTAssertNotNil(SpeechProgress.load(for: fixture.id))
            let probe = SliderProbe(bounds: 0...60.1, commit: fixture.reader.seek)
            probe.slider.value = probe.slider.maximumValue
            probe.coordinator.finish(probe.slider)
            XCTAssertEqual(fixture.reader.state, .idle)
            XCTAssertNil(SpeechProgress.load(for: fixture.id))
            XCTAssertEqual(fixture.audio.players.map(\.plays), [1])
        }
    }

    func testInteriorSeekKeepsSegmentAndPauseAndReaderRejectsNonfiniteValues() async throws {
        let fixture = SliderReaderFixture()
        defer { fixture.stop() }
        try await fixture.start(text: "甲。\n乙。")
        fixture.reader.pause()
        let probe = SliderProbe(bounds: 0...60.1, commit: fixture.reader.seek)
        probe.slider.value = probe.slider.maximumValue.nextDown
        probe.coordinator.finish(probe.slider)
        XCTAssertEqual(fixture.reader.currentSegment, 0)
        XCTAssertEqual(fixture.reader.segmentTime?.elapsed, Double(probe.slider.value))
        for value in [Double.nan, .infinity, -.infinity] { fixture.reader.seek(to: value) }
        XCTAssertEqual(fixture.reader.segmentTime?.elapsed, Double(probe.slider.value))
        XCTAssertEqual(fixture.reader.state, .paused)
        XCTAssertEqual(fixture.audio.players.map(\.plays), [1])
    }

    private func hostedSlider(in host: UIHostingController<PlayerSlider>) async throws -> (UISlider, UIWindow) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        func find(_ view: UIView) -> UISlider? {
            if let slider = view as? UISlider { return slider }
            return view.subviews.lazy.compactMap(find).first
        }
        do {
            try await waitUntil {
                host.view.layoutIfNeeded()
                return find(host.view) != nil
            }
            return (try XCTUnwrap(find(host.view)), window)
        } catch {
            window.isHidden = true
            window.rootViewController = nil
            throw error
        }
    }

    private func waitUntil(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

@MainActor
private final class SliderProbe {
    var preview: Double?
    var commits: [Double] = []
    let slider = UISlider()
    let bounds: ClosedRange<Double>
    let discrete: Bool
    let commit: (Double) -> Void
    init(bounds: ClosedRange<Double>, discrete: Bool = false, commit: @escaping (Double) -> Void = { _ in }) {
        self.bounds = bounds
        self.discrete = discrete
        self.commit = commit
        slider.minimumValue = Float(bounds.lowerBound)
        slider.maximumValue = Float(bounds.upperBound)
        slider.value = slider.minimumValue
    }
    var view: PlayerSlider {
        PlayerSlider(value: bounds.lowerBound, bounds: bounds,
                     preview: Binding(get: { self.preview }, set: { self.preview = $0 }),
                     label: "测试滑块", valueLabel: "测试值", discrete: discrete) { value in
            self.commits.append(value)
            self.commit(value)
        }
    }
    var coordinator: PlayerSlider.Coordinator { view.makeCoordinator() }
}

@MainActor
private final class SliderReaderFixture {
    let id = UUID()
    let audio = SliderAudioStub()
    private let session = SpeechAudioSession(setActive: { _ in })
    lazy var reader = SpeechReader(client: audio, loadKey: { "synthetic-test" },
                                   makePlayer: audio.makePlayer, session: session)
    func start(text: String) async throws {
        let book = Book(id: id, title: "自造测试", format: .txt, storedFileName: "unused")
        reader.startAfterConsent(.restart, text: text, source: SpeechSource(book: book))
        let deadline = ContinuousClock.now + .seconds(3)
        while !reader.isPlaying {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func stop() {
        reader.stop()
        SpeechProgress.clear(for: id)
    }
}

@MainActor
private final class SliderAudioStub: SpeechSynthesizing {
    var players: [SliderAudioPlayer] = []
    func synthesize(text: String, apiKey: String, voiceID: String, model: String) async throws -> Data {
        // 两个静音PCM采样，只供AVAudioPlayer初始化；不打开音频硬件。
        Data([
            0x52, 0x49, 0x46, 0x46, 40, 0, 0, 0, 0x57, 0x41, 0x56, 0x45,
            0x66, 0x6d, 0x74, 0x20, 16, 0, 0, 0, 1, 0, 1, 0,
            0x40, 0x1f, 0, 0, 0x80, 0x3e, 0, 0, 2, 0, 16, 0,
            0x64, 0x61, 0x74, 0x61, 4, 0, 0, 0, 0, 0, 0, 0,
        ])
    }
    func makePlayer(_ data: Data) throws -> AVAudioPlayer {
        let player = try SliderAudioPlayer(data: data)
        players.append(player)
        return player
    }
}

private final class SliderAudioPlayer: AVAudioPlayer, @unchecked Sendable {
    override var duration: TimeInterval { 60.1 }
    private var elapsed: TimeInterval = 0
    override var currentTime: TimeInterval { get { elapsed } set { elapsed = newValue } }
    var plays = 0
    override func prepareToPlay() -> Bool { true }
    override func play() -> Bool { plays += 1; return true }
    override func pause() {}
    override func stop() {}
}
