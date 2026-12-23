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
// against a real temp directory, the HLS folder entry, the
// byte-range planner, the proxy playlist rewriting and the
// storage-page trim. `await` is never written inside an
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
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "atmos_plus"), "sky")
        XCTAssertEqual(SongCacheQuality.tier(forClaim: "jyeffect"), "jyeffect")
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
        // Coda lossyTier thresholds: 129-192 higher,
        // above 192 exhigh.
        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .aac, bitrate: 160)), "higher")
        XCTAssertEqual(SongCacheQuality.tier(forFormat:
            MusicAudioFormat(codec: .aac, bitrate: 256)), "exhigh")
        // A top-tier token claim on a lossy file is the
        // token asked, not the tier served.
        XCTAssertEqual(SongCacheQuality.tier(
            format: MusicAudioFormat(codec: .mp3, bitrate: 320),
            claim: "master"), "exhigh")
        XCTAssertEqual(SongCacheQuality.tier(
            format: MusicAudioFormat(codec: .flac, sampleRate: 96_000, bitDepth: 24),
            claim: "master"), "jymaster")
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
        // HLS is not a whole file: it takes the proxy path.
        XCTAssertFalse(SongCacheEligibility.shouldCache(
            url: URL(string: "https://cdn.example/master.m3u8")!))
        XCTAssertTrue(SongCacheEligibility.isHLSPlaylist(
            url: URL(string: "https://cdn.example/master.m3u8?sig=1")!))
        XCTAssertFalse(SongCacheEligibility.isHLSPlaylist(
            url: URL(string: "https://cdn.example/song.mp3")!))
        XCTAssertFalse(SongCacheEligibility.shouldCache(
            url: URL(fileURLWithPath: "/tmp/song.mp3")))
        XCTAssertFalse(SongCacheEligibility.isHLSPlaylist(
            url: URL(fileURLWithPath: "/tmp/master.m3u8")))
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

    // MARK: Byte ranges (the progressive tee's planner)

    func testByteRangesScheduleOnlyMissing() {
        var planner = SongCacheByteRanges()
        let first = planner.scheduleMissingRanges(in: 0..<100)
        XCTAssertEqual(first.map(\.range), [0..<100])
        // In flight counts as covered: a second ask for the same
        // span schedules nothing (no repeat download).
        XCTAssertEqual(planner.scheduleMissingRanges(in: 0..<100).count, 0)
        planner.recordCached(0..<40)
        planner.finish(first[0].id)
        // A seek into the unwritten tail schedules only the gap.
        let gap = planner.scheduleMissingRanges(in: 20..<100)
        XCTAssertEqual(gap.map(\.range), [40..<100])
        XCTAssertEqual(planner.cachedRange(containing: 39), 0..<40)
        XCTAssertNil(planner.cachedRange(containing: 40))
        XCTAssertFalse(planner.isComplete(contentLength: 100))
        planner.recordCached(40..<100)
        XCTAssertTrue(planner.isComplete(contentLength: 100))
        XCTAssertEqual(planner.cachedRange(containing: 99), 0..<100)
    }

    func testByteRangesMergeAndSplitAroundHoles() {
        var planner = SongCacheByteRanges()
        planner.recordCached(0..<10)
        planner.recordCached(30..<40)
        planner.recordCached(10..<30)
        XCTAssertEqual(planner.cachedRange(containing: 35), 0..<40)
        let missing = planner.scheduleMissingRanges(in: 0..<60)
        XCTAssertEqual(missing.map(\.range), [40..<60])
    }

    // MARK: HLS folder entries

    /// Write one complete HLS entry straight through the store,
    /// as the proxy does: parts first, playlist last, commit
    /// with the folder's whole size.
    private func commitHLS(_ store: SongCacheStore, key: String,
                           requested: String = "standard",
                           served: String? = nil,
                           partBytes: [Int] = [32, 48],
                           limitMB: Int = 500) async throws {
        let session = try await store.beginHLSWrite(
            trackKey: key, requestedQuality: requested, servedQuality: served,
            source: "youtube", maximumSizeMB: limitMB)
        XCTAssertTrue(session.isHLS)
        var total: Int64 = 0
        for (index, bytes) in partBytes.enumerated() {
            let name = String(format: "parts/%05d.ts", index)
            try Data(repeating: 3, count: bytes).write(
                to: session.partialFileURL.appendingPathComponent(name))
            total += Int64(bytes)
        }
        let playlist = Data("#EXTM3U\n#EXT-X-ENDLIST\n".utf8)
        try playlist.write(
            to: session.partialFileURL.appendingPathComponent("index.m3u8"))
        total += Int64(playlist.count)
        let result = try await store.commitAndRetain(
            session, byteCount: total,
            contentType: "application/vnd.apple.mpegurl")
        guard case .retained(_, let leaseID) = result else {
            XCTFail("HLS commit was not retained")
            return
        }
        try await store.release(leaseID)
    }

    func testHLSCommitLookupAndFolderSize() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commitHLS(store, key: "youtube:v")
        let hit = try await store.cachedFile(
            trackKey: "youtube:v", requestedQuality: "standard")
        let url = try XCTUnwrap(hit).url
        XCTAssertEqual(url.lastPathComponent, "index.m3u8")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: url.deletingLastPathComponent()
                .appendingPathComponent("parts/00001.ts").path))
        if let hit { try await store.release(hit.leaseID) }
        let entry = try await store.storedEntry(trackKey: "youtube:v")
        XCTAssertEqual(entry?.metadata.isHLS, true)
        XCTAssertEqual(entry?.metadata.byteCount, 32 + 48 + 23)
        let usage = try await store.usageBytes()
        XCTAssertGreaterThan(usage, 103) // parts + playlist + metadata
        // A segment deleted behind the store's back invalidates
        // the entry whole — folder and metadata go together.
        try FileManager.default.removeItem(
            at: url.deletingLastPathComponent()
                .appendingPathComponent("parts/00000.ts"))
        let reread = try await store.storedEntry(trackKey: "youtube:v")
        XCTAssertNil(reread)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: url.deletingLastPathComponent().path))
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
    }

    func testHLSEnforceAndClearRemoveWholeFolder() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commitHLS(store, key: "youtube:a")
        try await commit(store, key: "qq:b")
        try await store.enforce(maximumSizeMB: 0)
        var keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
        var usage = try await store.usageBytes()
        XCTAssertEqual(usage, 0)
        // Clear takes the folder too.
        try await commitHLS(store, key: "youtube:a")
        try await store.clear()
        keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
        usage = try await store.usageBytes()
        XCTAssertEqual(usage, 0)
    }

    func testHLSOrphanFolderSweptWhenMetadataDeleted() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commitHLS(store, key: "youtube:a")
        let entry = try await store.storedEntry(trackKey: "youtube:a")
        let folder = try XCTUnwrap(entry).fileURL.deletingLastPathComponent()
        let metadataURL = store.directory.appendingPathComponent(
            "\(SongCacheKey.fileStem(forKey: "youtube:a")).json")
        try FileManager.default.removeItem(at: metadataURL)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testHLSReplacesFileAndFileReplacesHLS() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commit(store, key: "youtube:v", requested: "standard",
                         served: nil)
        try await commitHLS(store, key: "youtube:v")
        var entry = try await store.storedEntry(trackKey: "youtube:v")
        XCTAssertEqual(entry?.metadata.isHLS, true)
        try await commit(store, key: "youtube:v", requested: "standard",
                         served: nil)
        entry = try await store.storedEntry(trackKey: "youtube:v")
        XCTAssertNil(entry?.metadata.isHLS)
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, ["youtube:v"])
        // No orphan folder or file left beside the live entry.
        let contents = try FileManager.default.contentsOfDirectory(
            atPath: store.directory.path)
        XCTAssertEqual(Set(contents).count, 3) // metadata, audio, partial/
    }

    func testOldMetadataWithoutHLSFlagDecodes() throws {
        let json = """
        {"trackKey":"qq:a","requestedQuality":"exhigh","servedQuality":"exhigh",
         "source":"lx","contentType":"audio/mpeg","fileName":"stem-uuid.mp3",
         "byteCount":64,"completedAt":42}
        """
        let metadata = try JSONDecoder().decode(
            SongCacheMetadata.self, from: Data(json.utf8))
        XCTAssertNil(metadata.isHLS)
        XCTAssertEqual(metadata.byteCount, 64)
    }

    // MARK: HLS proxy rewriting (pure)

    func testOriginEncodeDecodeRoundTripsSignedURL() {
        let url = URL(string: "https://cdn.example/a/b.m3u8?sig=x+y/z=&exp=1")!
        let token = SongCacheHLSRewrite.encodeOrigin(url)
        XCTAssertFalse(token.contains("/"))
        XCTAssertFalse(token.contains("+"))
        XCTAssertFalse(token.contains("="))
        XCTAssertEqual(SongCacheHLSRewrite.decodeOrigin(token), url)
        XCTAssertNil(SongCacheHLSRewrite.decodeOrigin("not-base64!!"))
        XCTAssertNil(SongCacheHLSRewrite.decodeOrigin(
            SongCacheHLSRewrite.encodeOrigin(URL(fileURLWithPath: "/tmp/x"))))
    }

    func testRewriteOriginPlaylistPointsEveryFetchAtProxy() {
        let text = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",URI="audio/main.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=128000,AUDIO="a"
        variant.m3u8
        #EXT-X-KEY:METHOD=AES-128,URI="key.bin"
        #EXTINF:6.0,
        seg-1.ts
        """
        let rewritten = SongCacheHLSRewrite.rewriteOriginPlaylist(
            text, baseURL: URL(string: "https://cdn.example/live/")!) { url in
            "http://127.0.0.1:1/p/\(url.lastPathComponent)"
        }
        XCTAssertTrue(rewritten.contains(
            "URI=\"http://127.0.0.1:1/p/main.m3u8\""))
        XCTAssertTrue(rewritten.contains("\nhttp://127.0.0.1:1/p/variant.m3u8\n"))
        XCTAssertTrue(rewritten.contains("URI=\"http://127.0.0.1:1/p/key.bin\""))
        XCTAssertTrue(rewritten.hasSuffix("http://127.0.0.1:1/p/seg-1.ts"))
        XCTAssertTrue(rewritten.contains("#EXTINF:6.0,"))
    }

    func testRewriteLocalizedPlaylistPointsPartsAtProxy() {
        let text = """
        #EXTM3U
        #EXT-X-MAP:URI="parts/init-0.mp4"
        #EXTINF:6.0,
        parts/00000.m4s
        #EXT-X-ENDLIST
        """
        let rewritten = SongCacheHLSRewrite.rewriteLocalizedPlaylist(text) { name in
            "http://127.0.0.1:1/part/\(name)"
        }
        XCTAssertTrue(rewritten.contains(
            "URI=\"http://127.0.0.1:1/part/parts/init-0.mp4\""))
        XCTAssertTrue(rewritten.contains(
            "\nhttp://127.0.0.1:1/part/parts/00000.m4s\n"))
        XCTAssertTrue(rewritten.contains("#EXT-X-ENDLIST"))
    }

    func testProxyByteRangeParsing() {
        XCTAssertEqual(SongCacheHLSRewrite.byteRange(
            header: "bytes=10-19", totalLength: 100), 10..<20)
        XCTAssertEqual(SongCacheHLSRewrite.byteRange(
            header: "bytes=90-", totalLength: 100), 90..<100)
        XCTAssertEqual(SongCacheHLSRewrite.byteRange(
            header: "bytes=-25", totalLength: 100), 75..<100)
        XCTAssertEqual(SongCacheHLSRewrite.byteRange(
            header: "bytes=0-999", totalLength: 100), 0..<100)
        XCTAssertNil(SongCacheHLSRewrite.byteRange(
            header: "bytes=100-", totalLength: 100))
        XCTAssertNil(SongCacheHLSRewrite.byteRange(
            header: "bytes=0-9,20-29", totalLength: 100))
        XCTAssertNil(SongCacheHLSRewrite.byteRange(
            header: nil, totalLength: 100))
        XCTAssertNil(SongCacheHLSRewrite.byteRange(
            header: "items=0-9", totalLength: 100))
    }

    // MARK: Storage-page trim

    func testDirectoryTrimCountsAndRemovesHLSFolderAsUnit() async throws {
        let dir = tempDir()
        defer { remove(dir) }
        let store = SongCacheStore(dataDirectory: dir)
        try await commitHLS(store, key: "youtube:old", partBytes: [4096, 4096])
        try await commit(store, key: "qq:new", bytes: 4096)
        // Backdate the HLS entry so it is the trim's first unit.
        let old = try await store.storedEntry(trackKey: "youtube:old")
        let oldFolder = try XCTUnwrap(old).fileURL.deletingLastPathComponent()
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-3600)],
            ofItemAtPath: try XCTUnwrap(old).fileURL.path)
        let before = try await store.usageBytes()
        // A limit just under the total must take the whole HLS
        // folder (segments included), not stop at its playlist.
        let left = SongCacheDirectoryTrim.trim(
            directory: store.directory, limitBytes: before - 1)
        XCTAssertLessThan(left, before - 4096)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFolder.path))
        let keys = try await store.cachedTrackKeys()
        XCTAssertEqual(keys, ["qq:new"])
        // Under the limit nothing moves.
        let again = SongCacheDirectoryTrim.trim(
            directory: store.directory, limitBytes: Int64.max)
        XCTAssertEqual(again, left)
    }
}
