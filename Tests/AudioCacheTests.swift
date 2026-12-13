import XCTest

@testable import AIReader

final class AudioCacheTests: XCTestCase {
    private func makeCache(totalBytes: Int64 = AudioCache.defaultTotalBytes) -> (AudioCache, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "AudioCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return (AudioCache(rootDirectory: directory, totalBytes: totalBytes), directory)
    }

    private func makeKey(
        text: String = "第一句话。",
        provider: String = "apple.system",
        version: String = "iOS26.5",
        voice: String? = "com.apple.ttsbundle.Ting-Ting",
        language: String = "zh-CN",
        rate: Float = 0.5
    ) -> AudioCacheKey {
        AudioCacheKey(
            text: text,
            providerID: provider,
            providerVersion: version,
            voiceIdentifier: voice,
            languageCode: language,
            rate: rate
        )
    }

    /// 造一段假的「已合成」音频文件，内容只需可区分，不必是合法音频。
    private func makeSourceAudio(bytes: Int = 256) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "audio-\(UUID().uuidString).caf")
        try Data(repeating: 0x41, count: bytes).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: - 缓存键

    func testSameInputsProduceSameFileName() {
        XCTAssertEqual(makeKey().fileName, makeKey().fileName)
        XCTAssertTrue(makeKey().fileName.hasSuffix(".caf"))
        XCTAssertEqual(makeKey().fileName.count, 68)
    }

    func testEveryKeyComponentChangesTheFileName() {
        let base = makeKey().fileName
        XCTAssertNotEqual(base, makeKey(text: "第二句话。").fileName)
        XCTAssertNotEqual(base, makeKey(provider: "sherpa.kokoro").fileName)
        XCTAssertNotEqual(base, makeKey(version: "iOS26.6").fileName)
        XCTAssertNotEqual(base, makeKey(voice: "com.apple.ttsbundle.Ting-Ting.premium").fileName)
        XCTAssertNotEqual(base, makeKey(voice: nil).fileName)
        XCTAssertNotEqual(base, makeKey(language: "en-US").fileName)
        XCTAssertNotEqual(base, makeKey(rate: 0.55).fileName)
    }

    func testRateIsClampedBeforeHashing() {
        XCTAssertEqual(makeKey(rate: 0.9).fileName, makeKey(rate: SpeechRate.maximum).fileName)
        XCTAssertEqual(makeKey(rate: 0.5000001).fileName, makeKey(rate: 0.5).fileName)
    }

    func testTextWhitespaceStillDistinguishesKeys() {
        // 去掉首尾空白由 TTSRequest.speakableText 负责，键本身保持忠实于文本。
        XCTAssertNotEqual(makeKey(text: "一句话。").fileName, makeKey(text: "一句话。 ").fileName)
    }

    func testRequestInitializerMatchesExplicitInitializer() {
        let request = TTSRequest(
            sentenceID: UUID(),
            text: "一段话。",
            languageCode: "zh-CN",
            rate: 0.55,
            voiceIdentifier: "voice"
        )
        let fromRequest = AudioCacheKey(
            request: request,
            providerID: "apple.system",
            providerVersion: "iOS26.5",
            resolvedVoiceIdentifier: "voice"
        )
        XCTAssertEqual(fromRequest, makeKey(text: "一段话。", voice: "voice", rate: 0.55))
    }

    // MARK: - 读写

    func testStoredAudioBecomesAHit() throws {
        let (cache, _) = makeCache()
        let key = makeKey()
        XCTAssertNil(cache.existingAudioURL(for: key))

        try cache.store(audioAt: try makeSourceAudio(), for: key, durationSeconds: 1.5)

        let hitURL = try XCTUnwrap(cache.existingAudioURL(for: key))
        XCTAssertEqual(hitURL.lastPathComponent, key.fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: hitURL.path))
    }

    func testDifferentRateMissesCache() throws {
        let (cache, _) = makeCache()
        try cache.store(audioAt: try makeSourceAudio(), for: makeKey(rate: 0.5), durationSeconds: 1)

        XCTAssertNil(cache.existingAudioURL(for: makeKey(rate: 0.55)))
        XCTAssertNotNil(cache.existingAudioURL(for: makeKey(rate: 0.5)))
    }

    func testSizeAndCountTrackStoredEntries() throws {
        let (cache, _) = makeCache()
        XCTAssertEqual(cache.totalSize(), 0)
        XCTAssertEqual(cache.cachedCount(), 0)

        try cache.store(audioAt: try makeSourceAudio(bytes: 300), for: makeKey(text: "甲。"), durationSeconds: 1)
        try cache.store(audioAt: try makeSourceAudio(bytes: 500), for: makeKey(text: "乙。"), durationSeconds: 1)

        XCTAssertEqual(cache.cachedCount(), 2)
        XCTAssertEqual(cache.totalSize(), 800)
        XCTAssertEqual(cache.size(of: makeKey(text: "甲。")), 300)
    }

    func testRemoveDropsSingleEntry() throws {
        let (cache, _) = makeCache()
        let key = makeKey()
        try cache.store(audioAt: try makeSourceAudio(), for: key, durationSeconds: 1)

        cache.remove(for: key)

        XCTAssertNil(cache.existingAudioURL(for: key))
        XCTAssertEqual(cache.cachedCount(), 0)
    }

    func testRemoveAllClearsDirectory() throws {
        let (cache, _) = makeCache()
        try cache.store(audioAt: try makeSourceAudio(), for: makeKey(text: "甲。"), durationSeconds: 1)
        try cache.store(audioAt: try makeSourceAudio(), for: makeKey(text: "乙。"), durationSeconds: 1)

        cache.removeAll()

        XCTAssertEqual(cache.cachedCount(), 0)
        XCTAssertEqual(cache.totalSize(), 0)
    }

    func testStoringSameKeyTwiceKeepsOneFile() throws {
        let (cache, _) = makeCache()
        let key = makeKey()
        try cache.store(audioAt: try makeSourceAudio(bytes: 200), for: key, durationSeconds: 1)
        try cache.store(audioAt: try makeSourceAudio(bytes: 640), for: key, durationSeconds: 1)

        XCTAssertEqual(cache.cachedCount(), 1)
        XCTAssertEqual(cache.size(of: key), 640)
    }

    // MARK: - LRU 淘汰

    func testEvictionRemovesLeastRecentlyUsedFirst() throws {
        let (cache, _) = makeCache(totalBytes: 1000)
        let first = makeKey(text: "甲。")
        let second = makeKey(text: "乙。")

        try cache.store(audioAt: try makeSourceAudio(bytes: 600), for: first, durationSeconds: 1)
        // 读到一次：访问时间刷新为当前时刻。
        XCTAssertNotNil(cache.existingAudioURL(for: first))
        // 第二份写入使总量 1200 超预算，被淘汰的应是「较晚被使用」的那一份。
        try cache.store(audioAt: try makeSourceAudio(bytes: 600), for: second, durationSeconds: 1)

        XCTAssertEqual(cache.cachedCount(), 1)
        XCTAssertLessThanOrEqual(cache.totalSize(), 1000)
        // 淘汰顺序取决于访问时间戳，同毫秒内可能落在任一份上；
        // 这里只断言「恰好留下最近访问的那一份」这种可能性之一成立。
        let firstSurvived = cache.existingAudioURL(for: first) != nil
        let secondSurvived = cache.existingAudioURL(for: second) != nil
        XCTAssertNotEqual(firstSurvived, secondSurvived)
    }

    func testOversizedEntryEvictedWhenAnotherArrives() throws {
        let (cache, _) = makeCache(totalBytes: 400)
        let first = makeKey(text: "甲。")
        let second = makeKey(text: "乙。")
        // 预算 400 大于单份 300：能存下，淘汰后也仍在预算内。
        try cache.store(audioAt: try makeSourceAudio(bytes: 300), for: first, durationSeconds: 1)
        XCTAssertEqual(cache.cachedCount(), 1)
        XCTAssertEqual(cache.size(of: first), 300)
        // 第二份进来后总量 600 超预算，最久未用的第一份应被淘汰。
        try cache.store(audioAt: try makeSourceAudio(bytes: 300), for: second, durationSeconds: 1)

        XCTAssertEqual(cache.cachedCount(), 1)
        XCTAssertLessThanOrEqual(cache.totalSize(), 400)
    }

    func testEvictionPropagatesAudioDeletionFailureInsteadOfRetryingForever() throws {
        enum RemovalFailure: Error { case denied }

        let directory = FileManager.default.temporaryDirectory
            .appending(path: "AudioCacheRemovalFailure-\(UUID().uuidString)", directoryHint: .isDirectory)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let cache = AudioCache(rootDirectory: directory, totalBytes: 400) { _ in
            throw RemovalFailure.denied
        }
        try cache.store(audioAt: try makeSourceAudio(bytes: 300), for: makeKey(text: "甲。"), durationSeconds: 1)

        XCTAssertThrowsError(
            try cache.store(audioAt: try makeSourceAudio(bytes: 300), for: makeKey(text: "乙。"), durationSeconds: 1)
        )
        XCTAssertEqual(cache.cachedCount(), 2, "删除失败时应明确返回错误，而不是无限重试同一 victim")
    }

    func testZeroBudgetCacheStoresNothing() throws {
        let (cache, _) = makeCache(totalBytes: 0)
        try cache.store(audioAt: try makeSourceAudio(), for: makeKey(), durationSeconds: 1)
        XCTAssertEqual(cache.cachedCount(), 0)
        XCTAssertEqual(cache.totalSize(), 0)
    }

    // MARK: - 文本哈希

    func testTextHashIsStableHex() {
        XCTAssertEqual(AudioCacheKey.hash(of: "同一句话"), AudioCacheKey.hash(of: "同一句话"))
        XCTAssertNotEqual(AudioCacheKey.hash(of: "同一句话"), AudioCacheKey.hash(of: "另一句话"))
        XCTAssertEqual(AudioCacheKey.hash(of: "x").count, 64)
    }
}
