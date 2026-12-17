import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import AlohaCore

// The song cache （歌曲缓存）: Coda `AudioCache` /
// `StreamingAudioCacheWriter` / `AutomaticCacheLimit` ported to
// AlohaCore. New code with no old behaviour to fail against, so
// these pin the contract: tier rank/serves, key, eligibility,
// enforce choice, the store's write/commit/lookup/lease/clear
// against a real temp directory, and the writer against a fake
// fetch (never the network). `await` is never written inside an
// XCTAssert autoclosure: every awaited value is bound first.
final class SongCacheTests: XCTestCase {

    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func remove(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Quality tiers

    func testRankIsCodaOrderWithUnknownLowest() {
        XCTAssertEqual(SongCacheQuality.rank("standard"), 0)
        XCTAssertEqual(SongCacheQuality.rank("higher"), 1)
        XCTAssertEqual(SongCacheQuality.rank("exhigh"), 2)
        XCTAssertEqual(SongCacheQuality.rank("lossless"), 3)
        XCTAssertEqual(SongCacheQuality.rank("hires"), 4)
        XCTAssertEqual(SongCacheQuality.rank("jymaster"), 5)
        XCTAssertEqual(SongCacheQuality.rank("sky"), 5)
        XCTAssertEqual(SongCacheQuality.rank(nil), -1)
        XCTAssertEqual(SongCacheQuality.rank("bogus"), -1)
    }

    func testServesNeedsKnownServedAtOrAboveAsk() {
        XCTAssertTrue(SongCacheQuality.serves("lossless", "exhigh"))
        XCTAssertTrue(SongCacheQuality.serves("exhigh", "exhigh"))
        XCTAssertFalse(SongCacheQuality.serves("standard", "exhigh"))
        XCTAssertFalse(SongCacheQuality.serves(nil, "standard"))
        XCTAssertFalse(SongCacheQuality.serves("bogus", "standard"))
    }

    func testTierForRequestedClaimAndFormat() {
        XCTAssertEqual(SongCacheQuality.tier(forRequested: .standard), "standard")
        XCTAssertEqual(SongCacheQuality.tier(forRequested: .high), "exhigh")
        XCTAssertEqual(SongCacheQuality.tier(forRequested: .lossless), "lossless")

        XCTAssertEqual(SongCacheQuality.tier(forClaim: "flac"), "lossless")
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "999"), "lossless")
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "flac24bit"), "hires")
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "320k"), "exhigh")
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "128k"), "standard")
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "母带"), "jymaster")
        XCTAssertNil(SongCacheQuality.tier(forClaim: "PQ"))
        XCTAssertNil(SongCacheQuality.tier(forClaim: nil))

        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .flac, sampleRate: 44_100, bitDepth: 16)), "lossless")
        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .flac, sampleRate: 96_000, bitDepth: 24)), "hires")
        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .mp3, bitrate: 320)), "exhigh")
        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .aac, bitrate: 192)), "higher")
        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .aac, bitrate: 128)), "standard")
        XCTAssertNil(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .unknown, bitrate: 320)))
        XCTAssertNil(SongCacheQuality.tier(forFormat: nil))
    }

    func testKeyCarriesSourceBesideID() {
        let youtube = PlaylistTrack(videoId: "abc", title: "t")
        let qq = PlaylistTrack(videoId: "abc", title: "t", source: .qq)
        XCTAssertEqual(SongCacheKey.key(for: youtube), "youtube:abc")
        XCTAssertEqual(SongCacheKey.key(for: qq), "qq:abc")
        XCTAssertNotEqual(SongCacheKey.fileStem(forKey: "youtube:abc"),
                          SongCacheKey.fileStem(forKey: "qq:abc"))
    }

    // MARK: Eligibility / extension / content type

    func testEligibilityRefusesHLSAndLocalFiles() {
        XCTAssertTrue(SongCacheEligibility.shouldCache(
            url: URL(string: "https://cdn.example/song.mp3?sig=1")!))
        XCTAssertTrue(SongCacheEligibility.shouldCache(
            url: URL(string: "https://cdn.example/opaque?sig=1")!))
        XCTAssertFalse(SongCacheEligibility.shouldCache(
            url: URL(string: "https://cdn.example/master.m3u8")!))
        XCTAssertFalse(SongCacheEligibility.shouldCache(
            url: URL(fileURLWithPath: "/tmp/song.mp3")))
    }

    func testFileExtensionFromURLThenMIME() {
        XCTAssertEqual(SongCacheEligibility.fileExtension(
            url: URL(string: "https://cdn.example/song.FLAC?sig=1")!,
            contentType: "audio/mpeg"), "flac")
        XCTAssertEqual(SongCacheEligibility.fileExtension(
            url: URL(string: "https://cdn.example/opaque")!,
            contentType: "audio/mp4; codecs=mp4a"), "m4a")
        XCTAssertEqual(SongCacheEligibility.fileExtension(
            url: URL(string: "https://cdn.example/opaque")!,
            contentType: "audio/x-flac"), "flac")
        XCTAssertNil(SongCacheEligibility.fileExtension(
            url: URL(string: "https://cdn.example/opaque")!,
            contentType: "application/octet-stream"))
        XCTAssertNil(SongCacheEligibility.fileExtension(
            url: URL(string: "https://cdn.example/opaque")!, contentType: nil))
    }

    func testAcceptsContentTypeRefusesErrorPagesAndPlaylists() {
        XCTAssertTrue(SongCacheEligibility.acceptsContentType("audio/mpeg"))
        XCTAssertTrue(SongCacheEligibility.acceptsContentType(nil))
        XCTAssertFalse(SongCacheEligibility.acceptsContentType("text/html"))
        XCTAssertFalse(SongCacheEligibility.acceptsContentType("application/json"))
        XCTAssertFalse(SongCacheEligibility.acceptsContentType(
            "application/vnd.apple.mpegurl"))
    }

    // MARK: Enforce choice + automatic limit (pure)

    func testEnforceVictimsOldestFirstSkippingLeased() {
        let base = Date(timeIntervalSince1970: 1_000)
        let candidates = [
            SongCacheEnforce.Candidate(trackKey: "new", bytes: 100,
                                       modifiedAt: base.addingTimeInterval(30), isLeased: false),
            SongCacheEnforce.Candidate(trackKey: "old", bytes: 100,
                                       modifiedAt: base, isLeased: false),
            SongCacheEnforce.Candidate(trackKey: "playing", bytes: 100,
                                       modifiedAt: base.addingTimeInterval(10), isLeased: true),
        ]
        XCTAssertEqual(SongCacheEnforce.victims(
            candidates: candidates, totalBytes: 300, limitBytes: 300), [])
        XCTAssertEqual(SongCacheEnforce.victims(
            candidates: candidates, totalBytes: 300, limitBytes: 250), ["old"])
        // The leased entry is skipped even though it is next-oldest;
        // the pass keeps going to the newer one.
        XCTAssertEqual(SongCacheEnforce.victims(
            candidates: candidates, totalBytes: 300, limitBytes: 100), ["old", "new"])
    }

    func testAutomaticLimitIsCodaFormula() {
        // A tenth of recoverable, floored at 2 GB.
        XCTAssertEqual(SongCacheAutomaticLimit.megabytes(
            freeBytes: 10_000_000_000, cacheBytes: 0), 2_000)
        XCTAssertEqual(SongCacheAutomaticLimit.megabytes(
            freeBytes: 100_000_000_000, cacheBytes: 0), 10_000)
        // Capped at 30 GB, and never into the last gigabyte.
        XCTAssertEqual(SongCacheAutomaticLimit.megabytes(
            freeBytes: 1_000_000_000_000, cacheBytes: 0), 30_000)
        XCTAssertEqual(SongCacheAutomaticLimit.megabytes(
            freeBytes: 1_500_000_000, cacheBytes: 0), 500)
        XCTAssertEqual(SongCacheAutomaticLimit.megabytes(
            freeBytes: 0, cacheBytes: 0), 0)
        // Cache usage is added back: filling the cache does not
        // shrink its own allowance.
        XCTAssertEqual(SongCacheAutomaticLimit.megabytes(
            freeBytes: 90_000_000_000, cacheBytes: 10_000_000_000), 10_000)
    }

    func testMetadataRoundTrips() throws {
        let metadata = SongCacheMetadata(
            trackKey: "qq:mid", requestedQuality: "lossless",
            servedQuality: "exhigh", source: "lx", contentType: "audio/mpeg",
            fileName: "stem-uuid.mp3", byteCount: 123,
            completedAt: Date(timeIntervalSince1970: 42), servedBitrate: 320_000)
        let decoded = try JSONDecoder().decode(
            SongCacheMetadata.self, from: JSONEncoder().encode(metadata))
        XCTAssertEqual(decoded, metadata)
    }

    // MARK: Store

    /// Write one complete entry straight through the store.
    private func commit(_ store: SongCacheStore, key: String,
                        requested: String = "exhigh", served: String? = "exhigh",
                        bytes: Int = 64, limitMB: Int = 500) async throws {
        let session = try await store.beginWrite(
            trackKey: key, requestedQuality: requested, servedQuality: served,
            source: "test", fileExtension: "mp3", maximumSizeMB: limitMB)
        try Data(repeating: 7, count: bytes).write(to: session.partialFileURL)
        let result = try await store.commitAndRetain(
            session, byteCount: Int64(bytes), contentType: "audio/mpeg")
        guard case .retained(_, let leaseID) = result else {
            XCTFail("commit was not retained")
            return
        }
        try await store.release(leaseID)
    }

    func testCommitThenLookupServesLowerAskMissesHigher() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "qq:a", requested: "lossless", served: "exhigh")

        let exact = try await store.entry(trackKey: "qq:a", requestedQuality: "exhigh")
        XCTAssertNotNil(exact)
        XCTAssertEqual(exact?.metadata.servedQuality, "exhigh")
        XCTAssertEqual(exact?.metadata.byteCount, 64)
        let lower = try await store.cachedFile(trackKey: "qq:a", requestedQuality: "standard")
        XCTAssertNotNil(lower)
        if let lower { try await store.release(lower.leaseID) }
        // A 320k copy does not serve a lossless ask; the fallback
        // still finds it for when resolution fails.
        let higher = try await store.entry(trackKey: "qq:a", requestedQuality: "lossless")
        XCTAssertNil(higher)
        let fallback = try await store.fallbackEntry(trackKey: "qq:a")
        XCTAssertNotNil(fallback)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, ["qq:a"])
        let usage = try await store.usageBytes()
        XCTAssertGreaterThan(usage, 64) // audio + metadata, as the page measures
        // Restart: a fresh store on the same directory reads it back.
        let reopened = SongCacheStore(dataDirectory: dir)
        let reread = try await reopened.storedEntry(trackKey: "qq:a")
        XCTAssertEqual(reread?.metadata.trackKey, "qq:a")
    }

    func testUnknownServedTierServesOnlySameAsk() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "youtube:v", requested: "exhigh", served: nil)
        let same = try await store.entry(trackKey: "youtube:v", requestedQuality: "exhigh")
        XCTAssertNotNil(same)
        let lower = try await store.entry(trackKey: "youtube:v", requestedQuality: "standard")
        XCTAssertNil(lower)
    }

    func testBetterCopyKeptWorseNeverReplaces() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "qq:a", requested: "lossless", served: "lossless")
        do {
            _ = try await store.beginWrite(
                trackKey: "qq:a", requestedQuality: "exhigh", servedQuality: "exhigh",
                source: nil, fileExtension: "mp3", maximumSizeMB: 500)
            XCTFail("beginWrite should refuse a worse copy")
        } catch SongCacheError.keepsBetterCopy {}
        let keeps = try await store.keeps(trackKey: "qq:a", served: "lossless")
        XCTAssertTrue(keeps)
        // Equal replaces (a fresh copy of the same tier).
        try await commit(store, key: "qq:a", requested: "lossless", served: "lossless", bytes: 32)
        let entry = try await store.storedEntry(trackKey: "qq:a")
        XCTAssertEqual(entry?.metadata.byteCount, 32)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, ["qq:a"])
    }

    func testEnforceTrimsOldestAndSparesLeased() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "qq:old")
        try await commit(store, key: "qq:playing")
        // Backdate both, oldest first.
        for (key, age) in [("qq:old", 200.0), ("qq:playing", 100.0)] {
            let entry = try await store.storedEntry(trackKey: key)
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(-age)],
                ofItemAtPath: try XCTUnwrap(entry).fileURL.path)
        }
        let playing = try await store.fallbackEntry(trackKey: "qq:playing")
        let lease = await store.retain(try XCTUnwrap(playing))
        // A zero limit takes everything it may: the leased file stays.
        try await store.enforce(maximumSizeMB: 0)
        var keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, ["qq:playing"])
        // Releasing the lease re-enforces the last limit.
        try await store.release(lease)
        keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
    }

    func testClearDefersLeasedAndDiscardsInFlight() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "qq:a")
        let entry = try await store.fallbackEntry(trackKey: "qq:a")
        let lease = await store.retain(try XCTUnwrap(entry))
        let session = try await store.beginWrite(
            trackKey: "qq:b", requestedQuality: "exhigh", servedQuality: "exhigh",
            source: nil, fileExtension: "mp3", maximumSizeMB: 500)
        try await store.clear()
        // The in-flight write may not resurrect a cleared cache.
        try Data(repeating: 1, count: 16).write(to: session.partialFileURL)
        let result = try await store.commitAndRetain(
            session, byteCount: 16, contentType: "audio/mpeg")
        guard case .deferredDiscard = result else {
            XCTFail("commit after clear should defer-discard")
            return
        }
        try await store.discard(session)
        // The leased entry survived the clear, then goes on release.
        var keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, ["qq:a"])
        try await store.release(lease)
        keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
    }

    func testExternalDeletionIsTolerated() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "qq:a")
        try await commit(store, key: "qq:b")
        // The storage page deletes files directly: audio gone,
        // metadata left behind.
        let a = try await store.storedEntry(trackKey: "qq:a")
        try FileManager.default.removeItem(at: XCTUnwrap(a).fileURL)
        let missing = try await store.entry(trackKey: "qq:a", requestedQuality: "standard")
        XCTAssertNil(missing)
        // Metadata gone, audio left behind: the orphan is swept.
        let b = try await store.storedEntry(trackKey: "qq:b")
        let metadataURL = store.directory.appendingPathComponent(
            "\(SongCacheKey.fileStem(forKey: "qq:b")).json")
        try FileManager.default.removeItem(at: metadataURL)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: try XCTUnwrap(b).fileURL.path))
    }

    func testIncompleteFileIsRejectedAndRemoved() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "qq:a", bytes: 64)
        let entry = try await store.storedEntry(trackKey: "qq:a")
        try Data(repeating: 1, count: 10).write(to: XCTUnwrap(entry).fileURL)
        let reread = try await store.storedEntry(trackKey: "qq:a")
        XCTAssertNil(reread)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
    }

    func testDiscardLeavesNoPartial() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        let session = try await store.beginWrite(
            trackKey: "qq:a", requestedQuality: "exhigh", servedQuality: "exhigh",
            source: nil, fileExtension: "mp3", maximumSizeMB: 500)
        try Data(repeating: 1, count: 16).write(to: session.partialFileURL)
        try await store.discard(session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.partialFileURL.path))
        let usage = try await store.usageBytes()
        XCTAssertEqual(usage, 0)
    }

    // MARK: Settings

    func testSettingsDefaultsAndManualLimit() {
        let suite = "SongCacheTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SongCacheSettings(defaults: defaults)
        XCTAssertTrue(settings.isEnabled)
        XCTAssertTrue(settings.isAutomatic)
        XCTAssertEqual(settings.manualSizeMB, 500)
        defaults.set(false, forKey: SongCacheSettings.enableKey)
        defaults.set(false, forKey: SongCacheSettings.automaticKey)
        defaults.set(123, forKey: SongCacheSettings.sizeMBKey)
        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.effectiveSizeMB(cacheBytes: 0), 123)
    }

    // MARK: Writer

    private actor FetchLog {
        private(set) var requests: [URLRequest] = []
        var result: Result<(byteCount: Int64, contentType: String?), Error>
        var payload = Data(repeating: 9, count: 48)
        init(result: Result<(byteCount: Int64, contentType: String?), Error>) {
            self.result = result
        }
        func fetch(_ request: URLRequest, _ partial: URL, _ maximum: Int64)
            async throws -> (byteCount: Int64, contentType: String?) {
            requests.append(request)
            let outcome = try result.get()
            try payload.write(to: partial)
            return outcome
        }
    }

    private func writer(store: SongCacheStore, log: FetchLog,
                        enabled: Bool = true, automatic: Bool = false,
                        sizeMB: Int = 500) -> SongCacheWriter {
        let suite = "SongCacheTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(enabled, forKey: SongCacheSettings.enableKey)
        defaults.set(automatic, forKey: SongCacheSettings.automaticKey)
        defaults.set(sizeMB, forKey: SongCacheSettings.sizeMBKey)
        return SongCacheWriter(
            store: store, settings: SongCacheSettings(defaults: defaults),
            fetch: { request, partial, maximum in
                try await log.fetch(request, partial, maximum)
            })
    }

    func testWriterCachesWholeFileWithHeadersMinusRange() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        let log = FetchLog(result: .success((byteCount: 48, contentType: "audio/mpeg")))
        let writer = writer(store: store, log: log)
        let cached = await writer.cache(
            trackKey: "qq:a",
            url: URL(string: "https://cdn.example/opaque?sig=1")!,
            headers: ["Referer": "https://example/", "Range": "bytes=0-"],
            requestedQuality: "lossless", servedQuality: "exhigh", source: "lx")
        XCTAssertTrue(cached)
        let requests = await log.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.value(forHTTPHeaderField: "Referer"),
                       "https://example/")
        XCTAssertNil(requests.first?.value(forHTTPHeaderField: "Range"))
        let entry = try await store.storedEntry(trackKey: "qq:a")
        XCTAssertEqual(entry?.metadata.byteCount, 48)
        XCTAssertEqual(entry?.metadata.servedQuality, "exhigh")
        XCTAssertEqual(entry?.fileURL.pathExtension, "mp3") // from MIME
        let data = try Data(contentsOf: XCTUnwrap(entry).fileURL)
        XCTAssertEqual(data.count, 48)
    }

    func testWriterGatesSwitchHLSAndBetterCopy() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        let log = FetchLog(result: .success((byteCount: 48, contentType: "audio/mpeg")))

        let off = writer(store: store, log: log, enabled: false)
        var cached = await off.cache(
            trackKey: "qq:a", url: URL(string: "https://cdn.example/a.mp3")!,
            requestedQuality: "exhigh", servedQuality: "exhigh")
        XCTAssertFalse(cached)

        let on = writer(store: store, log: log)
        cached = await on.cache(
            trackKey: "youtube:v", url: URL(string: "https://cdn.example/master.m3u8")!,
            requestedQuality: "exhigh", servedQuality: "exhigh")
        XCTAssertFalse(cached)
        var requests = await log.requests
        XCTAssertEqual(requests.count, 0)

        // A better copy already stored: no fetch, counts as cached.
        try await commit(store, key: "qq:a", requested: "lossless", served: "lossless")
        cached = await on.cache(
            trackKey: "qq:a", url: URL(string: "https://cdn.example/a.mp3")!,
            requestedQuality: "exhigh", servedQuality: "exhigh")
        XCTAssertTrue(cached)
        requests = await log.requests
        XCTAssertEqual(requests.count, 0)
    }

    func testWriterFailureDiscardsPartial() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        let log = FetchLog(result: .failure(URLError(.timedOut)))
        let writer = writer(store: store, log: log)
        let cached = await writer.cache(
            trackKey: "qq:a", url: URL(string: "https://cdn.example/a.mp3")!,
            requestedQuality: "exhigh", servedQuality: "exhigh")
        XCTAssertFalse(cached)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
        let usage = try await store.usageBytes()
        XCTAssertEqual(usage, 0)
    }

    func testWriterRefusesErrorPageAndUnknownFormat() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        let html = FetchLog(result: .success((byteCount: 48, contentType: "text/html")))
        var cached = await writer(store: store, log: html).cache(
            trackKey: "qq:a", url: URL(string: "https://cdn.example/a.mp3")!,
            requestedQuality: "exhigh", servedQuality: "exhigh")
        XCTAssertFalse(cached)
        let unknown = FetchLog(result: .success(
            (byteCount: 48, contentType: "application/octet-stream")))
        cached = await writer(store: store, log: unknown).cache(
            trackKey: "qq:b", url: URL(string: "https://cdn.example/opaque")!,
            requestedQuality: "exhigh", servedQuality: "exhigh")
        XCTAssertFalse(cached)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
        let usage = try await store.usageBytes()
        XCTAssertEqual(usage, 0)
    }
}
