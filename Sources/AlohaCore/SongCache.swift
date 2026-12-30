import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Song cache （歌曲缓存）
//
// Ported from Coda 0.1.7 (Wow-CaiCai/Coda, `~/workspace/coda-wow`):
// `Core/Storage/AudioCache.swift` (the disk store: entry /
// storedEntry / fallbackEntry :160-232, retain/release lease
// :234-246, beginWrite/commitAndRetain/discard :248-390, enforce
// :392-395,425-434, usage/clear :397-423, rank/serves :196-213),
// `Core/Player/StreamingAudioCacheWriter.swift` (the enabled/limit
// gate :12-14, extension from MIME :16-17,55-60, commit-or-discard
// :24-43), `Core/Player/StreamingAudioCacheFile.swift` (utility
// write queue :77, chunk validation :104-111, complete-only commit
// :126-129) and `Core/Storage/AutomaticCacheLimit.swift`
// (automatic limit :6-26, effective limit :35-47). Playback use
// follows `Core/Player/PlayerService.swift`: cache-first when the
// copy is good enough (:1711-1720), fallback copy when resolution
// fails or serves worse (:1889-1916), offline availability
// (:2835), enforce at launch (:504), writer started with the
// stream (:1976-1991). Storage accounting follows
// `Core/Storage/StorageSpaceModel.swift:25-28` (the cache
// directory is what the storage page measures) and :150 (clear
// goes through the cache).
//
// Aloha mapping, and the gaps stated plainly:
// - The directory is `dataDirectory/AudioCache`, the folder the
//   storage page already measures/enforces/clears
//   (`SettingsView.swift` `musicCacheDirectory`). Coda's own
//   folder is `caches/<namespace>/audio` (AudioCache.swift:154-157);
//   Aloha's page fixed the location first, so the store takes the
//   directory from its caller instead of choosing one.
// - The writer only receives bytes already fetched for playback
//   (StreamingAudioCacheFile.swift:68-70), never a second download
//   of the same address. Coda's own engine hands its network
//   bytes to the writer (`httpDataSink`, PlayerService.swift
//   :1976-1991); Aloha plays with AVPlayer, so the tee sits in
//   `SongCachePlayback` (AlohaUI): a progressive stream plays
//   through an `AVAssetResourceLoaderDelegate` on a custom scheme
//   — Coda's `CachingAudioResourceLoader` pattern (custom scheme
//   :162, range requests :310-343, sparse-file writes :715-726,
//   complete-ranges commit :870-935, redirect bypass :648-696) —
//   and the same bytes AVPlayer asked for are written at their
//   offsets into the partial file (`SongCacheByteRanges` is
//   Coda's `ByteRangePlanner`). A server that will not answer
//   ranges, an unknown format or a file over the limit bypasses
//   to direct playback; nothing is fetched twice.
// - HLS has no Coda source (Coda's tree has no HLS audio path at
//   all) and AVPlayer will not take HLS segments from a resource
//   loader (CoreMedia -12881), so HLS plays through a loopback
//   reverse proxy — the StyleShare/HLSCachingReverseProxyServer
//   pattern (playlist URIs rewritten to 127.0.0.1, segments
//   fetched once, served to AVPlayer and written to disk). The
//   cached entry is a folder (`index.m3u8` + `parts/…`), the
//   shape Yingxia's HLS downloads already use
//   (`HLSPlaylist.localize`); a hit plays that local playlist
//   directly. Live/protected playlists are proxied through
//   uncached. Local files and own-library (server/local) tracks
//   are not cached: they already live on the device or the
//   listener's own server.
// - No `bestFor`/`bestLifetime` (AudioCache.swift:58-62,172-194)
//   and no `confirmBest`: those belong to Coda's QualityRace,
//   which Aloha does not have. A cached copy serves when its
//   served tier meets the tier asked for (`serves`, :209-213);
//   the requested-quality equality of `entry(for:requestedQuality:)`
//   (:160-170) is not kept, because Aloha's ask varies with the
//   network (Wi-Fi/cellular sliders) and a better copy must serve
//   a lower ask without re-resolving.
// - Track identity is a string key (`SongCacheKey`), not Coda's
//   `Int` track id: Aloha tracks are YouTube videoIds, catalog
//   song IDs and Spotify ids in one `videoId` field, so the key
//   carries the source beside the id. Metadata files are named by
//   the key's SHA-256 (Core already ships SHA-256) instead of
//   Coda's `<trackID>.json` (:568-570); the key itself is inside
//   the metadata, and a mismatch is rejected the same way
//   (:490-494).
// - The storage page's existing enforce/clear delete files
//   directly under this directory. The store therefore re-reads
//   metadata from disk on every lookup (as Coda's `loadEntry`
//   does, :475-514) and rebuilds its index from disk for
//   usage/enforce/clear instead of trusting a cached index
//   (Coda caches it, :436-451, because nothing else deletes its
//   files). An entry whose file the page deleted is forgotten on
//   next lookup; an orphaned audio file whose metadata the page
//   deleted is removed on the next index rebuild (:554-564).

// MARK: Quality tiers (Coda `AudioQuality` + rank)

/// The quality tiers a cached copy is judged by. Raw values are
/// Coda's `AudioQuality` raw values (SettingsManager.swift:4-13),
/// so a tier name means the same thing in both apps; Aloha only
/// ever produces `standard`/`higher`/`exhigh`/`lossless`/`hires`
/// (its channels answer 128k/320k/lossless, and the probe can say
/// Hi-Res), but the full table is kept so rank stays Coda's.
public enum SongCacheQuality {
    /// Coda `DownloadSourceSearch.rank` (DownloadSourceSearch.swift:181-190):
    /// comparable tiers in slider order; the spatial/effect/master
    /// tiers sit together at the top. Unknown tiers rank lowest
    /// (AudioCache.swift:196-205).
    public static func rank(_ quality: String?) -> Int {
        switch quality {
        case "standard": return 0
        case "higher": return 1
        case "exhigh": return 2
        case "lossless": return 3
        case "hires": return 4
        case "jyeffect", "sky", "jymaster": return 5
        default: return -1
        }
    }

    /// Coda `AudioCache.serves` (AudioCache.swift:207-213): a copy
    /// served at `served` meets the tier asked for when it is that
    /// tier or better; a copy whose tier is unknown does not.
    public static func serves(_ served: String?, _ requested: String) -> Bool {
        guard rank(served) >= 0 else { return false }
        guard rank(requested) >= 0 else { return served == requested }
        return rank(served) >= rank(requested)
    }

    /// The tier a channel ask corresponds to: 128k is 标准， 320k
    /// is 极高 (Coda's names for the same bitrates), lossless is
    /// 无损. This is what `requestedQuality` stores.
    public static func tier(forRequested quality: MusicAudioQuality) -> String {
        // A 母带 ask records "jymaster", so a cached 无损
        // copy does not serve it (`serves` ranks it below).
        quality == .high ? "exhigh" : quality.rawValue
    }

    /// The tier a provider's claim names
    /// (`ResolvedSourceStream.claimedQuality`: "999", "flac",
    /// "exhigh", "320", "PQ"…), or nil when the claim names no
    /// tier. The claim vocabulary is the one the player already
    /// reads for its quality badge
    /// (`AlohaExpectedQualityLevel.claimed`, PlayerViewModel.swift),
    /// mapped onto Coda's tier names （母带 is `jymaster`).
    public static func tier(forClaim claim: String?) -> String? {
        guard let claim else { return nil }
        let text = claim.lowercased()
        if text.contains("sky") || text.contains("spatial")
            || text.contains("atmos") || text.contains("dolby")
            || text.contains("全景") { return "sky" }
        if text.contains("jyeffect") || text.contains("臻音") {
            return "jyeffect"
        }
        if text.contains("master") || text.contains("母带") { return "jymaster" }
        if text.contains("hires") || text.contains("hi-res") || text.contains("24bit") { return "hires" }
        if text.contains("lossless") || text.contains("flac") || text.contains("alac")
            || text.contains("wav") || text == "999" { return "lossless" }
        if text.contains("exhigh") || text.contains("320") { return "exhigh" }
        if text.contains("higher") || text.contains("192") { return "higher" }
        if text.contains("standard") || text.contains("128") { return "standard" }
        return nil
    }

    /// The tier a probed format actually is, or nil while
    /// unconfirmed — the player's badge rule
    /// (`AlohaExpectedQualityLevel.actual`, PlayerViewModel.swift):
    /// Hi-Res when the file itself is above CD depth/rate, else
    /// 无损 / 极高 / 较高 / 标准 by bitrate. The probe is preferred
    /// over the claim wherever both exist: the codec and bitrate
    /// come from the file itself, never from what a provider
    /// claimed (MusicProbe.swift).
    /// The tier a served stream records: a 母带 claim wins
    /// over the probed format, which only ever reads
    /// Hi-Res (24 bit) for a master file — recording
    /// "hires" meant the cache never served a 母带 ask
    /// and the local row capped at Hi-Res.
    public static func tier(format: MusicAudioFormat?, claim: String?) -> String? {
        let claimed = tier(forClaim: claim)
        // A top-tier claim stands only on a lossless
        // file (Coda labelled, CustomAudioSource
        // .swift:501-513): an LX token claim names the
        // token asked, and a lossy file served for it
        // must not be cached as master/sky/effect.
        if claimed == "jymaster" || claimed == "sky"
            || claimed == "jyeffect",
           format == nil || format?.isLossless == true {
            return claimed
        }
        return tier(forFormat: format) ?? claimed
    }

    public static func tier(forFormat format: MusicAudioFormat?) -> String? {
        guard let format, format.codec != .unknown else { return nil }
        if format.isLossless {
            if (format.bitDepth ?? 16) > 16 || (format.sampleRate ?? 44_100) > 48_000 {
                return "hires"
            }
            return "lossless"
        }
        guard let bitrate = format.bitrate else { return nil }
        // AudioQualityCheck.lossyTier: <=128k standard,
        // <=192k higher, above exhigh.
        if bitrate <= 128 { return "standard" }
        if bitrate <= 192 { return "higher" }
        return "exhigh"
    }
}

// MARK: Track key

/// Which song a cache entry belongs to. Coda keys by its `Int`
/// track id (AudioCache.swift:42-43); Aloha's `videoId` holds a
/// YouTube videoId, a Spotify id or a catalog song ID depending on
/// the track's source (Models.swift `PlaylistTrack`), and the
/// same string can name different songs on different platforms,
/// so the key is `<source>:<videoId>`. The same recording found
/// through two platforms is two entries — downloads already key
/// by `videoId` alone (`DownloadsStore.localSelection`), and no
/// cross-platform identity exists to key by instead.
public enum SongCacheKey {
    public static func key(for track: PlaylistTrack) -> String {
        "\(track.effectiveSource.rawValue):\(track.videoId)"
    }

    /// The file stem an entry's metadata and audio share: the
    /// key's SHA-256, so any id characters stay out of file names.
    public static func fileStem(forKey key: String) -> String {
        SHA256.hex(key)
    }
}

// MARK: Metadata / entry / session shapes

/// What is known about a cached file, persisted beside it as
/// JSON — Coda `AudioCacheMetadata` (AudioCache.swift:42-63)
/// minus the QualityRace fields (`pin`, `bestFor`,
/// `bestCheckedAt`; see the header gap note). `source` is the
/// upstream/provider label the stream came from, for display and
/// diagnostics; Coda's `AudioCacheSource` enum (:3-40) names its
/// own platforms and does not map onto Aloha's providers.
public struct SongCacheMetadata: Codable, Equatable, Sendable {
    public let trackKey: String
    public let requestedQuality: String
    public let servedQuality: String?
    public let source: String?
    public let contentType: String?
    public let fileName: String
    public let byteCount: Int64
    public let completedAt: Date
    /// Bits per second the source reported for this stream, when
    /// it reported one (Coda :51-53).
    public var servedBitrate: Int? = nil
    /// True when the entry is an HLS folder (`fileName` is
    /// `<folder>/index.m3u8` and `byteCount` is the folder's
    /// whole size). Optional so metadata written before HLS
    /// caching decodes as a plain file.
    public var isHLS: Bool? = nil

    public init(trackKey: String, requestedQuality: String, servedQuality: String?,
                source: String?, contentType: String?, fileName: String,
                byteCount: Int64, completedAt: Date, servedBitrate: Int? = nil,
                isHLS: Bool? = nil) {
        self.trackKey = trackKey
        self.requestedQuality = requestedQuality
        self.servedQuality = servedQuality
        self.source = source
        self.contentType = contentType
        self.fileName = fileName
        self.byteCount = byteCount
        self.completedAt = completedAt
        self.servedBitrate = servedBitrate
        self.isHLS = isHLS
    }
}

/// A complete cached copy on disk (Coda `AudioCacheEntry`,
/// AudioCache.swift:74-77).
public struct SongCacheEntry: Sendable {
    public let fileURL: URL
    public let metadata: SongCacheMetadata

    public init(fileURL: URL, metadata: SongCacheMetadata) {
        self.fileURL = fileURL
        self.metadata = metadata
    }
}

/// One in-flight write (Coda `AudioCacheWriteSession`,
/// AudioCache.swift:79-89, minus the origin).
public struct SongCacheWriteSession: Sendable {
    public let id: UUID
    public let partialFileURL: URL
    public let finalFileURL: URL
    public let trackKey: String
    public let requestedQuality: String
    public let servedQuality: String?
    public let source: String?
    public var servedBitrate: Int? = nil
    /// True for an HLS write: `partialFileURL`/`finalFileURL` are
    /// folders holding `index.m3u8` + `parts/…`.
    public var isHLS: Bool = false
}

/// How a commit ended (Coda `AudioCacheCommitResult`,
/// AudioCache.swift:91-99). The deferred/rejected partial is
/// simply discarded by the caller; the cases stay so the store
/// never silently keeps what the limit rejects.
public enum SongCacheCommitResult: Sendable {
    case retained(entry: SongCacheEntry, leaseID: UUID)
    /// The cache was cleared while this was being written.
    case deferredDiscard
    /// The current limit rejects an entry this large.
    case rejectedForCurrentLimit
}

public enum SongCacheError: LocalizedError, Equatable {
    case emptyFile
    case invalidFileName
    case missingWriteSession
    case writeFileCreationFailed(String)
    /// The song's cached copy is better than this stream: it is kept.
    case keepsBetterCopy

    public var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "Audio cache rejected an empty response."
        case .invalidFileName:
            return "Audio cache metadata contains an invalid file name."
        case .missingWriteSession:
            return "Audio cache write session is no longer active."
        case .writeFileCreationFailed(let name):
            return "Audio cache could not create \(name)."
        case .keepsBetterCopy:
            return "Audio cache already holds a better copy of this track."
        }
    }
}

// MARK: Enforce selection (pure)

/// Which entries an enforce pass removes: oldest first until the
/// total fits, never a leased (playing) entry — Coda
/// `AudioCache.enforce(maximumBytes:)` (AudioCache.swift:425-434),
/// split out pure so the choice is testable without a disk.
/// `totalBytes` is everything under the cache directory (audio,
/// metadata, partials), which is the number the storage page
/// shows; removing an entry frees its audio and metadata bytes.
public enum SongCacheEnforce {
    public struct Candidate: Equatable, Sendable {
        public let trackKey: String
        /// Audio + metadata allocated bytes this entry frees.
        public let bytes: Int64
        public let modifiedAt: Date
        public let isLeased: Bool

        public init(trackKey: String, bytes: Int64, modifiedAt: Date, isLeased: Bool) {
            self.trackKey = trackKey
            self.bytes = bytes
            self.modifiedAt = modifiedAt
            self.isLeased = isLeased
        }
    }

    public static func victims(candidates: [Candidate], totalBytes: Int64,
                               limitBytes: Int64) -> [String] {
        guard totalBytes > limitBytes else { return [] }
        var bytes = totalBytes
        var victims: [String] = []
        for candidate in candidates.sorted(by: { $0.modifiedAt < $1.modifiedAt })
        where bytes > limitBytes {
            guard !candidate.isLeased else { continue }
            victims.append(candidate.trackKey)
            bytes -= candidate.bytes
        }
        return victims
    }
}

// MARK: Automatic limit (Coda `AutomaticCacheLimit`)

/// The song cache limit when the listener leaves sizing to the
/// app: a tenth of what the volume could hold for it, between two
/// and thirty gigabytes, and never into the last gigabyte of the
/// disk (AutomaticCacheLimit.swift:6-26).
public enum SongCacheAutomaticLimit {
    public static let minimumMB = 2_000
    public static let maximumMB = 30_000
    /// Space the cache never eats into, so the device keeps working.
    public static let reserveBytes: Int64 = 1_000_000_000
    /// How long a computed limit is trusted before free space is read again.
    public static let refreshInterval: TimeInterval = 600

    public static func megabytes(freeBytes: Int64, cacheBytes: Int64) -> Int {
        // Cache usage is added back so filling the cache never shrinks its own allowance.
        let recoverable = max(0, freeBytes) + max(0, cacheBytes)
        let allowance = max(0, recoverable - reserveBytes) / 1_000_000
        let wanted = min(Int64(maximumMB), max(Int64(minimumMB), recoverable / 10 / 1_000_000))
        return Int(min(wanted, allowance))
    }

    public static func freeBytes() -> Int64 {
        let volume = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if canImport(Darwin)
        let values = try? volume.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0)
        #else
        // Linux (core tests): no important-usage capacity key.
        let values = try? volume.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return Int64(values?.volumeAvailableCapacity ?? 0)
        #endif
    }
}

// MARK: Settings (the storage page's toggle + limit)

/// The song-cache switch and limit, read from the same defaults
/// keys the storage page writes (`@AppStorage`
/// `aloha.enableAudioCache` / `aloha.audioCacheAutomatic` /
/// `aloha.audioCacheSizeMB`, SettingsView.swift storage detail;
/// defaults on / automatic / 500 MB, Coda
/// `AudioCache.defaultMaximumSizeMB`, AudioCache.swift:130).
/// The player already reads `UserDefaults.standard` directly for
/// the quality sliders, so this does the same; the defaults
/// object is injectable for tests.
public final class SongCacheSettings: @unchecked Sendable {
    public static let enableKey = "aloha.enableAudioCache"
    public static let automaticKey = "aloha.audioCacheAutomatic"
    public static let sizeMBKey = "aloha.audioCacheSizeMB"
    public static let defaultMaximumSizeMB = 500

    private let defaults: UserDefaults
    private let lock = NSLock()
    /// The automatic limit last computed, so starting a song does
    /// not scan the cache every time (AutomaticCacheLimit.swift:29-33).
    private var automaticLimit: (megabytes: Int, at: Date)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isEnabled: Bool {
        defaults.object(forKey: Self.enableKey) as? Bool ?? true
    }

    public var isAutomatic: Bool {
        defaults.object(forKey: Self.automaticKey) as? Bool ?? true
    }

    public var manualSizeMB: Int {
        defaults.object(forKey: Self.sizeMBKey) as? Int ?? Self.defaultMaximumSizeMB
    }

    /// The limit the song cache is held to right now
    /// (AutomaticCacheLimit.swift:35-47): the manual size, or the
    /// automatic size from free space plus current cache usage,
    /// trusted for `refreshInterval`. `cacheBytes` is the store's
    /// usage; the free-space query can block on the file system,
    /// so callers run this off the main actor.
    public func effectiveSizeMB(cacheBytes: Int64, now: Date = Date()) -> Int {
        guard isAutomatic else { return manualSizeMB }
        lock.lock()
        if let known = automaticLimit,
           now.timeIntervalSince(known.at) < SongCacheAutomaticLimit.refreshInterval {
            lock.unlock()
            return known.megabytes
        }
        lock.unlock()
        let megabytes = SongCacheAutomaticLimit.megabytes(
            freeBytes: SongCacheAutomaticLimit.freeBytes(), cacheBytes: cacheBytes)
        lock.lock()
        automaticLimit = (megabytes, now)
        lock.unlock()
        return megabytes
    }
}

// MARK: The store (Coda `AudioCache` actor)

/// Disk-backed, size-bounded song cache. Completed entries are
/// keyed by track key, while their metadata preserves the
/// requested quality and the source the file came from
/// (AudioCache.swift:125-128). One entry per track: a better or
/// equal copy replaces, a worse one never does (:196-201).
public actor SongCacheStore {
    private let fileManager: FileManager
    private let cacheDirectory: URL
    private let partialDirectory: URL
    private var activeWrites: [UUID: SongCacheWriteSession] = [:]
    private var clearAfterWrite: Set<UUID> = []
    private var leases: [UUID: URL] = [:]
    private var clearAfterRelease: Set<URL> = []
    private var maximumSizeMB = SongCacheSettings.defaultMaximumSizeMB

    /// Where the cache lives, for storage accounting
    /// (AudioCache.swift:149-150): `dataDirectory/AudioCache`,
    /// the folder the storage page measures.
    public nonisolated var directory: URL { cacheDirectory }

    public init(dataDirectory: URL, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.cacheDirectory = dataDirectory.appendingPathComponent("AudioCache", isDirectory: true)
        self.partialDirectory = cacheDirectory.appendingPathComponent("partial", isDirectory: true)
    }

    /// Directly on the cache folder, for callers that already
    /// hold it (tests, the storage page).
    public init(cacheDirectory: URL, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.cacheDirectory = cacheDirectory
        self.partialDirectory = cacheDirectory.appendingPathComponent("partial", isDirectory: true)
    }

    // MARK: Lookup

    /// The song's cached copy when it serves the tier asked for
    /// (AudioCache.swift:175-184 judged by `serves`, :209-213; see
    /// the header note on why requested-quality equality is not
    /// kept). Counts as a use: the file is touched, so enforce
    /// trims what has not played longest (:168,590-596).
    public func entry(trackKey: String, requestedQuality: String) throws -> SongCacheEntry? {
        guard let entry = try loadEntry(trackKey: trackKey),
              SongCacheQuality.serves(entry.metadata.servedQuality, requestedQuality)
                || (entry.metadata.servedQuality == nil
                    && entry.metadata.requestedQuality == requestedQuality)
        else { return nil }
        try touch(entry.fileURL)
        return entry
    }

    /// Any complete cached copy of the song, whatever its tier —
    /// the fallback when resolution fails or serves worse
    /// (AudioCache.swift:215-219, PlayerService.swift:1889-1916).
    /// Counts as a use.
    public func fallbackEntry(trackKey: String) throws -> SongCacheEntry? {
        guard let entry = try loadEntry(trackKey: trackKey) else { return nil }
        try touch(entry.fileURL)
        return entry
    }

    /// The song's cached copy without counting as a use
    /// (AudioCache.swift:221-225): for showing, and for judging
    /// whether a fresh stream beats it.
    public func storedEntry(trackKey: String) throws -> SongCacheEntry? {
        try loadEntry(trackKey: trackKey)
    }

    /// Whether a stream served at `served` would replace the
    /// song's cached copy: never with a worse one
    /// (AudioCache.swift:196-201).
    public func keeps(trackKey: String, served: String?) throws -> Bool {
        guard let previous = try loadEntry(trackKey: trackKey) else { return true }
        return SongCacheQuality.rank(served) >= SongCacheQuality.rank(previous.metadata.servedQuality)
    }

    /// Tracks with a complete cached copy, for offline
    /// availability (AudioCache.swift:227-232).
    public func cachedTrackKeys() throws -> Set<String> {
        Set(try completedEntries().map(\.metadata.trackKey))
    }

    /// The playback lookup in one call: the cached file serving
    /// `requestedQuality`, retained so enforce/clear cannot take
    /// it while it plays (PlayerService.swift:1711-1720). Release
    /// the lease when the track stops or changes.
    public func cachedFile(trackKey: String, requestedQuality: String) throws -> (url: URL, leaseID: UUID)? {
        guard let entry = try entry(trackKey: trackKey, requestedQuality: requestedQuality)
        else { return nil }
        return (entry.fileURL, retain(entry))
    }

    /// The fallback lookup in one call, retained the same way
    /// (PlayerService.swift:1914-1916).
    public func fallbackFile(trackKey: String) throws -> (url: URL, leaseID: UUID)? {
        guard let entry = try fallbackEntry(trackKey: trackKey) else { return nil }
        return (entry.fileURL, retain(entry))
    }

    // MARK: Leases

    /// Hold an entry against enforce/clear while it plays
    /// (AudioCache.swift:234-238).
    public func retain(_ entry: SongCacheEntry) -> UUID {
        let leaseID = UUID()
        leases[leaseID] = entry.fileURL
        return leaseID
    }

    /// Let a lease go; a file cleared or replaced while leased is
    /// removed now, and the limit is re-enforced
    /// (AudioCache.swift:240-246).
    public func release(_ leaseID: UUID) throws {
        guard let fileURL = leases.removeValue(forKey: leaseID) else { return }
        if !leases.values.contains(fileURL), clearAfterRelease.remove(fileURL) != nil {
            try removeCompletedFile(at: fileURL)
        }
        try enforce(maximumBytes: Int64(maximumSizeMB) * 1_000_000)
    }

    // MARK: Writing

    /// Start writing a copy. Throws `keepsBetterCopy` when the
    /// cached copy already serves a better tier than this stream
    /// (AudioCache.swift:248-289, minus `confirmBest`).
    public func beginWrite(
        trackKey: String,
        requestedQuality: String,
        servedQuality: String?,
        source: String?,
        servedBitrate: Int? = nil,
        fileExtension: String,
        maximumSizeMB: Int
    ) throws -> SongCacheWriteSession {
        try begin(trackKey: trackKey, requestedQuality: requestedQuality,
                  servedQuality: servedQuality, source: source,
                  servedBitrate: servedBitrate,
                  fileExtension: try sanitizedFileExtension(fileExtension),
                  isHLS: false, maximumSizeMB: maximumSizeMB)
    }

    /// Start writing an HLS copy: the partial is a folder the
    /// proxy fills with `parts/…` as AVPlayer fetches them, and
    /// `index.m3u8` joins it before commit. Same better-copy
    /// refusal as a whole file.
    public func beginHLSWrite(
        trackKey: String,
        requestedQuality: String,
        servedQuality: String?,
        source: String?,
        servedBitrate: Int? = nil,
        maximumSizeMB: Int
    ) throws -> SongCacheWriteSession {
        try begin(trackKey: trackKey, requestedQuality: requestedQuality,
                  servedQuality: servedQuality, source: source,
                  servedBitrate: servedBitrate,
                  fileExtension: nil, isHLS: true,
                  maximumSizeMB: maximumSizeMB)
    }

    private func begin(
        trackKey: String,
        requestedQuality: String,
        servedQuality: String?,
        source: String?,
        servedBitrate: Int?,
        fileExtension: String?,
        isHLS: Bool,
        maximumSizeMB: Int
    ) throws -> SongCacheWriteSession {
        self.maximumSizeMB = max(maximumSizeMB, 0)
        try ensureDirectories()
        if let previous = try loadEntry(trackKey: trackKey),
           SongCacheQuality.rank(servedQuality) < SongCacheQuality.rank(previous.metadata.servedQuality) {
            throw SongCacheError.keepsBetterCopy
        }
        try removeInactivePartialFiles()
        let id = UUID()
        let partialFileURL: URL
        let finalFileURL: URL
        if isHLS {
            partialFileURL = partialDirectory.appendingPathComponent(
                id.uuidString, isDirectory: true)
            try fileManager.createDirectory(
                at: partialFileURL.appendingPathComponent("parts", isDirectory: true),
                withIntermediateDirectories: true)
            finalFileURL = cacheDirectory.appendingPathComponent(
                "\(SongCacheKey.fileStem(forKey: trackKey))-\(id.uuidString)",
                isDirectory: true)
        } else {
            partialFileURL = partialDirectory.appendingPathComponent("\(id.uuidString).part")
            guard fileManager.createFile(atPath: partialFileURL.path, contents: nil) else {
                throw SongCacheError.writeFileCreationFailed(partialFileURL.lastPathComponent)
            }
            finalFileURL = cacheDirectory.appendingPathComponent(
                "\(SongCacheKey.fileStem(forKey: trackKey))-\(id.uuidString).\(fileExtension ?? "audio")"
            )
        }
        var session = SongCacheWriteSession(
            id: id,
            partialFileURL: partialFileURL,
            finalFileURL: finalFileURL,
            trackKey: trackKey,
            requestedQuality: requestedQuality,
            servedQuality: servedQuality,
            source: source,
            servedBitrate: servedBitrate
        )
        session.isHLS = isHLS
        activeWrites[id] = session
        return session
    }

    /// Whether this track is already being written, so two
    /// playbacks of the same song (crossfade overlap) never write
    /// two partials for it at once.
    public func isWriting(trackKey: String) -> Bool {
        activeWrites.values.contains { $0.trackKey == trackKey }
    }

    /// Move a complete partial into place, write its metadata,
    /// drop the copy it replaces (unless leased) and enforce the
    /// limit (AudioCache.swift:291-384). The partial is renamed,
    /// never copied, so a crash mid-commit leaves either the old
    /// entry or an orphan the next index rebuild removes.
    public func commitAndRetain(
        _ session: SongCacheWriteSession,
        byteCount: Int64,
        contentType: String?,
        fileExtension: String? = nil
    ) throws -> SongCacheCommitResult {
        guard activeWrites[session.id] != nil else {
            throw SongCacheError.missingWriteSession
        }
        guard byteCount > 0 else {
            activeWrites.removeValue(forKey: session.id)
            clearAfterWrite.remove(session.id)
            try removePartialFile(at: session.partialFileURL)
            throw SongCacheError.emptyFile
        }
        guard !clearAfterWrite.contains(session.id) else {
            return .deferredDiscard
        }
        guard byteCount <= Int64(maximumSizeMB) * 1_000_000 else {
            return .rejectedForCurrentLimit
        }
        activeWrites.removeValue(forKey: session.id)
        clearAfterWrite.remove(session.id)

        try ensureDirectories()
        let finalFileURL: URL
        let fileName: String
        if session.isHLS {
            // The folder moves as one; the entry's file is the
            // playlist inside it, which is what a hit plays.
            finalFileURL = session.finalFileURL
            fileName = "\(finalFileURL.lastPathComponent)/index.m3u8"
        } else if let fileExtension {
            finalFileURL = session.finalFileURL.deletingPathExtension()
                .appendingPathExtension(try sanitizedFileExtension(fileExtension))
            fileName = finalFileURL.lastPathComponent
        } else {
            finalFileURL = session.finalFileURL
            fileName = finalFileURL.lastPathComponent
        }
        let previousEntry = try loadEntry(trackKey: session.trackKey)
        if let previousEntry,
           SongCacheQuality.rank(session.servedQuality) < SongCacheQuality.rank(previousEntry.metadata.servedQuality) {
            // A better copy arrived while this one was being written.
            try removePartialFile(at: session.partialFileURL)
            throw SongCacheError.keepsBetterCopy
        }

        try fileManager.moveItem(at: session.partialFileURL, to: finalFileURL)
        let entryFileURL = session.isHLS
            ? finalFileURL.appendingPathComponent("index.m3u8")
            : finalFileURL
        let metadata = SongCacheMetadata(
            trackKey: session.trackKey,
            requestedQuality: session.requestedQuality,
            servedQuality: session.servedQuality,
            source: session.source,
            contentType: contentType,
            fileName: fileName,
            byteCount: byteCount,
            completedAt: Date(),
            servedBitrate: session.servedBitrate,
            isHLS: session.isHLS ? true : nil
        )
        do {
            try JSONEncoder().encode(metadata).write(
                to: metadataURL(forKey: session.trackKey), options: .atomic
            )
        } catch {
            try? fileManager.removeItem(at: finalFileURL)
            throw error
        }

        if let previousEntry, previousEntry.fileURL != entryFileURL {
            if leases.values.contains(previousEntry.fileURL) {
                clearAfterRelease.insert(previousEntry.fileURL)
            } else {
                try removeFileIfPresent(at: previousEntry.fileURL)
            }
        }
        let entry = SongCacheEntry(fileURL: entryFileURL, metadata: metadata)
        let leaseID = retain(entry)
        do {
            try enforce(maximumBytes: Int64(maximumSizeMB) * 1_000_000)
        } catch {
            // Committed but not trimmed: the next enforce pass
            // (launch, storage page, next commit) trims it.
        }
        return .retained(entry: entry, leaseID: leaseID)
    }

    /// Abandon a write and remove its partial
    /// (AudioCache.swift:386-390). A failed or cancelled download
    /// leaves nothing behind.
    public func discard(_ session: SongCacheWriteSession) throws {
        activeWrites.removeValue(forKey: session.id)
        clearAfterWrite.remove(session.id)
        try removePartialFile(at: session.partialFileURL)
    }

    // MARK: Limit / usage / clear

    /// Trim oldest entries until the directory fits the limit
    /// (AudioCache.swift:392-395). The storage page's own enforce
    /// does the same by modification date over the same folder;
    /// this one also removes each victim's metadata with its
    /// audio and never takes a leased (playing) file.
    public func enforce(maximumSizeMB: Int) throws {
        self.maximumSizeMB = max(maximumSizeMB, 0)
        try enforce(maximumBytes: Int64(self.maximumSizeMB) * 1_000_000)
    }

    /// Everything under the cache directory, allocated bytes —
    /// the number the storage page shows for 歌曲缓存， so the two
    /// never disagree. (Coda's `usage()` counts indexed audio
    /// only, AudioCache.swift:397-401; its page measures the
    /// folder too, StorageSpaceModel.swift:25-28.) Inactive
    /// partials are swept first, as Coda's does.
    public func usageBytes() throws -> Int64 {
        try removeInactivePartialFiles()
        return directoryBytes()
    }

    /// Remove every entry (leased files when their lease goes)
    /// and every inactive partial (AudioCache.swift:403-423).
    /// Writes in flight are marked so their commit discards
    /// instead of resurrecting a cleared cache.
    public func clear() throws {
        for entry in try completedEntries() {
            if leases.values.contains(entry.fileURL) {
                clearAfterRelease.insert(entry.fileURL)
            } else {
                try removeEntry(entry)
            }
        }
        clearAfterWrite.formUnion(activeWrites.keys)
        try ensureDirectories()
        let activePartialFilePaths = activePartialFilePaths()
        for partialFile in try fileManager.contentsOfDirectory(
            at: partialDirectory, includingPropertiesForKeys: nil
        ) where !activePartialFilePaths.contains(partialFile.resolvingSymlinksInPath().path) {
            try fileManager.removeItem(at: partialFile)
        }
    }

    private func enforce(maximumBytes: Int64) throws {
        let entries = try completedEntries()
        let total = directoryBytes()
        let candidates = entries.map { entry in
            SongCacheEnforce.Candidate(
                trackKey: entry.metadata.trackKey,
                bytes: entryAllocatedBytes(entry)
                    + ((try? allocatedSize(of: metadataURL(forKey: entry.metadata.trackKey))) ?? 0),
                modifiedAt: (try? modificationDate(of: entry.fileURL)) ?? entry.metadata.completedAt,
                isLeased: leases.values.contains(entry.fileURL))
        }
        let victims = Set(SongCacheEnforce.victims(
            candidates: candidates, totalBytes: total, limitBytes: maximumBytes))
        for entry in entries where victims.contains(entry.metadata.trackKey) {
            try removeEntry(entry)
        }
    }

    /// Allocated bytes of everything under the cache directory,
    /// partials included — the storage page's measure.
    private func directoryBytes() -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: cacheDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        ) else { return 0 }
        var sum: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]),
                values.isRegularFile == true else { continue }
            sum += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return sum
    }

    // MARK: On-disk shape

    private func ensureDirectories() throws {
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: partialDirectory, withIntermediateDirectories: true)
    }

    /// Read one entry from disk, validating metadata, file
    /// presence and exact size; anything invalid is removed and
    /// reported as no entry (AudioCache.swift:475-514). Reading
    /// from disk every time is what keeps the store correct when
    /// the storage page deletes files directly.
    private func loadEntry(trackKey: String) throws -> SongCacheEntry? {
        try ensureDirectories()
        let metadataURL = metadataURL(forKey: trackKey)
        guard fileManager.fileExists(atPath: metadataURL.path) else { return nil }
        let metadata: SongCacheMetadata
        do {
            metadata = try JSONDecoder().decode(
                SongCacheMetadata.self, from: Data(contentsOf: metadataURL))
        } catch {
            try fileManager.removeItem(at: metadataURL)
            return nil
        }
        guard metadata.trackKey == trackKey else {
            try fileManager.removeItem(at: metadataURL)
            return nil
        }
        let fileURL: URL
        do {
            fileURL = try completedFileURL(for: metadata)
        } catch {
            try fileManager.removeItem(at: metadataURL)
            return nil
        }
        guard fileManager.fileExists(atPath: fileURL.path) else {
            try fileManager.removeItem(at: metadataURL)
            return nil
        }
        let entry = SongCacheEntry(fileURL: fileURL, metadata: metadata)
        guard try entryByteCount(entry) == metadata.byteCount else {
            try removeEntry(entry)
            return nil
        }
        // A folder entry localized before the packed-audio fix
        // names ID3-ADTS AAC parts `.ts`; AVPlayer parses them
        // as MPEG-TS and the item dies on every mount, and the
        // cache-first lookup would serve that copy forever
        // (Jack 2026-12-20: saved public playlists unplayable).
        // Such an entry is invalid: drop it, resolve fresh.
        if Self.isMisnamedPackedAudio(entry, fileManager: fileManager) {
            try removeEntry(entry)
            return nil
        }
        return entry
    }

    /// An HLS folder whose playlist names `.ts` parts that are
    /// really packed audio (ID3 tag or ADTS sync at the head).
    private static func isMisnamedPackedAudio(
        _ entry: SongCacheEntry, fileManager: FileManager
    ) -> Bool {
        guard entry.fileURL.lastPathComponent == "index.m3u8",
              let text = try? String(contentsOf: entry.fileURL, encoding: .utf8)
        else { return false }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasSuffix(".ts"), !line.hasPrefix("#") else { continue }
            let partURL = entry.fileURL.deletingLastPathComponent()
                .appendingPathComponent(line)
            guard let handle = try? FileHandle(forReadingFrom: partURL),
                  let head = try? handle.read(upToCount: 4), head.count >= 2
            else { continue }
            try? handle.close()
            let bytes = [UInt8](head)
            if bytes.count >= 3, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
                return true // "ID3"
            }
            if bytes[0] == 0xFF, (bytes[1] & 0xF6) == 0xF0 {
                return true // ADTS sync
            }
            return false
        }
        return false
    }

    /// Every complete entry on disk, sweeping invalid metadata,
    /// incomplete files and orphans (AudioCache.swift:516-566).
    /// Rebuilt from disk on each call (see the header note on the
    /// storage page deleting files directly).
    private func completedEntries() throws -> [SongCacheEntry] {
        try ensureDirectories()
        let cacheContents = try fileManager.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: [.isDirectoryKey])
        let metadataFiles = cacheContents.filter { $0.pathExtension == "json" }
        var entries: [SongCacheEntry] = []
        for metadataFile in metadataFiles {
            do {
                let metadata = try JSONDecoder().decode(
                    SongCacheMetadata.self, from: Data(contentsOf: metadataFile))
                guard metadataFile.lastPathComponent
                        == "\(SongCacheKey.fileStem(forKey: metadata.trackKey)).json" else {
                    throw SongCacheError.invalidFileName
                }
                let fileURL = try completedFileURL(for: metadata)
                guard fileManager.fileExists(atPath: fileURL.path) else {
                    try fileManager.removeItem(at: metadataFile)
                    continue
                }
                let entry = SongCacheEntry(fileURL: fileURL, metadata: metadata)
                let hasExpectedSize = leases.values.contains(fileURL)
                    ? true
                    : try entryByteCount(entry) == metadata.byteCount
                guard hasExpectedSize else {
                    try removeEntry(entry)
                    continue
                }
                entries.append(entry)
            } catch {
                try removeFileIfPresent(at: metadataFile)
            }
        }

        // Orphans go: a file or an HLS folder whose metadata the
        // storage page deleted, never a live entry (its folder
        // counts as protected beside its playlist), a leased
        // file, or the partial directory.
        var protectedPaths = Set(leases.values.map { $0.resolvingSymlinksInPath().path })
        // A leased HLS playlist protects its folder too, even if
        // the storage page deleted the metadata mid-play.
        for leased in leases.values where leased.lastPathComponent == "index.m3u8" {
            protectedPaths.insert(
                leased.deletingLastPathComponent().resolvingSymlinksInPath().path)
        }
        for entry in entries {
            protectedPaths.insert(entry.fileURL.resolvingSymlinksInPath().path)
            if entry.metadata.isHLS == true {
                protectedPaths.insert(
                    entry.fileURL.deletingLastPathComponent().resolvingSymlinksInPath().path)
            }
        }
        for fileURL in cacheContents where fileURL.pathExtension != "json" {
            guard fileURL.lastPathComponent != "partial",
                  !protectedPaths.contains(fileURL.resolvingSymlinksInPath().path)
            else { continue }
            try fileManager.removeItem(at: fileURL)
        }
        return entries
    }

    private func metadataURL(forKey trackKey: String) -> URL {
        cacheDirectory.appendingPathComponent("\(SongCacheKey.fileStem(forKey: trackKey)).json")
    }

    private func completedFileURL(for metadata: SongCacheMetadata) throws -> URL {
        let components = metadata.fileName.split(separator: "/").map(String.init)
        if metadata.isHLS == true {
            guard components.count == 2, components[1] == "index.m3u8",
                  !components[0].isEmpty, components[0] != ".." else {
                throw SongCacheError.invalidFileName
            }
        } else {
            guard components.count == 1,
                  metadata.fileName == URL(fileURLWithPath: metadata.fileName).lastPathComponent,
                  !metadata.fileName.isEmpty else {
                throw SongCacheError.invalidFileName
            }
        }
        return components.reduce(cacheDirectory) { $0.appendingPathComponent($1) }
    }

    /// An entry's true size: the file, or every file in its HLS
    /// folder — the number `byteCount` was committed with.
    private func entryByteCount(_ entry: SongCacheEntry) throws -> Int64 {
        guard entry.metadata.isHLS == true else {
            return try fileSize(of: entry.fileURL)
        }
        return folderBytes(entry.fileURL.deletingLastPathComponent(), allocated: false)
    }

    private func entryAllocatedBytes(_ entry: SongCacheEntry) -> Int64 {
        guard entry.metadata.isHLS == true else {
            return (try? allocatedSize(of: entry.fileURL)) ?? entry.metadata.byteCount
        }
        return folderBytes(entry.fileURL.deletingLastPathComponent(), allocated: true)
    }

    private func folderBytes(_ folder: URL, allocated: Bool) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        ) else { return 0 }
        var sum: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .fileSizeKey,
                          .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]),
                values.isRegularFile == true else { continue }
            sum += allocated
                ? Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                : Int64(values.fileSize ?? 0)
        }
        return sum
    }

    private func sanitizedFileExtension(_ value: String) throws -> String {
        let allowed = CharacterSet.alphanumerics
        guard !value.isEmpty,
              value.count <= 10,
              value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw SongCacheError.invalidFileName
        }
        return value.lowercased()
    }

    private func touch(_ fileURL: URL) throws {
        try fileManager.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: fileURL.path)
    }

    private func modificationDate(of fileURL: URL) throws -> Date {
        let values = try fileURL.resourceValues(forKeys: [.contentModificationDateKey])
        return values.contentModificationDate ?? .distantPast
    }

    private func allocatedSize(of fileURL: URL) throws -> Int64 {
        let values = try fileURL.resourceValues(forKeys: [.fileAllocatedSizeKey, .fileSizeKey])
        return Int64(values.fileAllocatedSize ?? values.fileSize ?? 0)
    }

    private func fileSize(of fileURL: URL) throws -> Int64 {
        let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values.fileSize ?? 0)
    }

    private func removeEntry(_ entry: SongCacheEntry) throws {
        if entry.metadata.isHLS == true {
            // The whole folder, segments included — removing
            // only the playlist would leave the bytes the
            // storage page counts behind.
            let folder = entry.fileURL.deletingLastPathComponent()
            guard folder.deletingLastPathComponent().resolvingSymlinksInPath().path
                    == cacheDirectory.resolvingSymlinksInPath().path else {
                throw SongCacheError.invalidFileName
            }
            try removeFileIfPresent(at: folder)
        } else {
            try removeFileIfPresent(at: entry.fileURL)
        }
        let metadataURL = metadataURL(forKey: entry.metadata.trackKey)
        if fileManager.fileExists(atPath: metadataURL.path) {
            try fileManager.removeItem(at: metadataURL)
        }
    }

    private func removeCompletedFile(at fileURL: URL) throws {
        try removeFileIfPresent(at: fileURL)
        let metadataFiles = try fileManager.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "json" }
        for metadataFile in metadataFiles {
            guard let metadata = try? JSONDecoder().decode(
                SongCacheMetadata.self, from: Data(contentsOf: metadataFile)),
                let entryURL = try? completedFileURL(for: metadata),
                entryURL == fileURL else { continue }
            try removeEntry(SongCacheEntry(fileURL: entryURL, metadata: metadata))
            return
        }
    }

    private func removePartialFile(at fileURL: URL) throws {
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        try fileManager.removeItem(at: fileURL)
    }

    private func removeInactivePartialFiles() throws {
        try ensureDirectories()
        let activePartialFilePaths = activePartialFilePaths()
        let partialFiles = try fileManager.contentsOfDirectory(
            at: partialDirectory, includingPropertiesForKeys: nil)
        for partialFile in partialFiles
        where !activePartialFilePaths.contains(partialFile.resolvingSymlinksInPath().path) {
            try fileManager.removeItem(at: partialFile)
        }
    }

    private func activePartialFilePaths() -> Set<String> {
        Set(activeWrites.values.map { $0.partialFileURL.resolvingSymlinksInPath().path })
    }

    private func removeFileIfPresent(at fileURL: URL) throws {
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        try fileManager.removeItem(at: fileURL)
    }
}

// MARK: Eligibility (Coda `StreamingAudioCacheWriter` gates)

/// Whether a stream address may enter the cache at all, and
/// under what extension. Pure, so the rules are testable.
public enum SongCacheEligibility {
    /// A whole audio file over http(s), tee'd through the
    /// resource loader. HLS playlists are not whole files —
    /// they take the proxy path (`isHLSPlaylist`). Local files
    /// are refused: they are already on the device.
    public static func shouldCache(url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        return !isHLSPlaylist(url: url)
    }

    /// An HLS playlist address over http(s): cached as a folder
    /// of segments through the loopback proxy. A playlist served
    /// from an extensionless signed address is not recognised
    /// here — the progressive loader's response check refuses
    /// its MIME type and playback bypasses uncached (the probe
    /// has the same extension rule, MusicProber.swift:216).
    public static func isHLSPlaylist(url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        return url.pathExtension.lowercased() == "m3u8"
    }

    /// The extension a cached file is stored under: the URL's
    /// own when it names an audio/container format the downloads
    /// store already recognises, else the response MIME type's —
    /// opaque CDN URLs carry no extension, so the MIME type
    /// supplies one (StreamingAudioCacheWriter.swift:16-17,55-60).
    /// Nil when neither names a format: the copy is discarded
    /// rather than stored under a guess AVPlayer may refuse.
    public static func fileExtension(url: URL, contentType: String?) -> String? {
        let pathExtension = url.pathExtension.lowercased()
        if DownloadsStore.audioExtensions.contains(pathExtension)
            || DownloadsStore.containerExtensions.contains(pathExtension) {
            return pathExtension
        }
        guard let contentType else { return nil }
        let mime = contentType.lowercased()
            .split(separator: ";").first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        switch mime {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": return "m4a"
        case "audio/aac", "audio/aacp": return "aac"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/ogg": return "ogg"
        case "audio/opus": return "opus"
        case "audio/wav", "audio/x-wav", "audio/wave": return "wav"
        case "audio/aiff", "audio/x-aiff": return "aiff"
        case "video/mp4": return "mp4"
        case "video/webm", "audio/webm": return "webm"
        default: return nil
        }
    }

    /// Whether a response may be a song file at all: text and
    /// JSON answers are error pages wearing a 200
    /// (StreamingAudioCacheFile.swift:107-108), and an HLS
    /// playlist served from an extensionless URL is still HLS.
    public static func acceptsContentType(_ contentType: String?) -> Bool {
        guard let contentType else { return true }
        let mime = contentType.lowercased()
        if mime.hasPrefix("text/") { return false }
        if mime.hasPrefix("application/json") { return false }
        if mime.contains("mpegurl") { return false }
        return true
    }
}

/// Which byte ranges of the playing file are already on disk,
/// which are in flight, and which a new AVPlayer request still
/// needs — Coda `ByteRangePlanner` (ByteRangePlanner.swift)
/// verbatim in behaviour. The resource loader schedules only the
/// missing ranges, so a seek never re-downloads bytes already
/// written, and the copy commits only when the ranges cover the
/// whole file (StreamingAudioCacheFile.swift:126-129).
public struct SongCacheByteRanges {
    public struct ScheduledRange: Equatable, Sendable {
        public let id: UUID
        public let range: Range<Int64>
    }

    private var cachedRanges: [Range<Int64>] = []
    private var inFlightRanges: [UUID: Range<Int64>] = [:]

    public init() {}

    public mutating func scheduleMissingRanges(
        in requestedRange: Range<Int64>
    ) -> [ScheduledRange] {
        let coveredRanges = mergedRanges(cachedRanges + Array(inFlightRanges.values))
        let missingRanges = subtract(coveredRanges, from: requestedRange)
        let scheduledRanges = missingRanges.map { ScheduledRange(id: UUID(), range: $0) }
        for scheduledRange in scheduledRanges {
            inFlightRanges[scheduledRange.id] = scheduledRange.range
        }
        return scheduledRanges
    }

    public mutating func recordCached(_ range: Range<Int64>) {
        cachedRanges = mergedRanges(cachedRanges + [range])
    }

    public mutating func finish(_ scheduledRangeID: UUID) {
        inFlightRanges.removeValue(forKey: scheduledRangeID)
    }

    public func cachedRange(containing offset: Int64) -> Range<Int64>? {
        cachedRanges.first { $0.lowerBound <= offset && offset < $0.upperBound }
    }

    public func isComplete(contentLength: Int64) -> Bool {
        cachedRanges.count == 1
            && cachedRanges[0].lowerBound == 0
            && cachedRanges[0].upperBound == contentLength
    }

    private func subtract(
        _ coveredRanges: [Range<Int64>], from requestedRange: Range<Int64>
    ) -> [Range<Int64>] {
        var missingRanges: [Range<Int64>] = []
        var nextOffset = requestedRange.lowerBound

        for coveredRange in coveredRanges where nextOffset < requestedRange.upperBound {
            guard coveredRange.upperBound > nextOffset else { continue }
            if coveredRange.lowerBound > nextOffset {
                missingRanges.append(nextOffset..<min(coveredRange.lowerBound, requestedRange.upperBound))
            }
            nextOffset = max(nextOffset, coveredRange.upperBound)
        }

        if nextOffset < requestedRange.upperBound {
            missingRanges.append(nextOffset..<requestedRange.upperBound)
        }
        return missingRanges
    }

    private func mergedRanges(_ ranges: [Range<Int64>]) -> [Range<Int64>] {
        var mergedRanges: [Range<Int64>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where !range.isEmpty {
            guard let lastRange = mergedRanges.last else {
                mergedRanges.append(range)
                continue
            }
            if range.lowerBound <= lastRange.upperBound {
                mergedRanges[mergedRanges.count - 1] =
                    lastRange.lowerBound..<max(lastRange.upperBound, range.upperBound)
            } else {
                mergedRanges.append(range)
            }
        }
        return mergedRanges
    }
}

// MARK: HLS proxy rewriting (pure)

/// The playlist rewriting the loopback HLS proxy serves: every
/// address AVPlayer would fetch from the origin is pointed back
/// at the proxy, which fetches it once, serves it, and writes
/// segments into the cache folder. The pattern is
/// StyleShare/HLSCachingReverseProxyServer's (origin URIs
/// replaced with localhost ones); the transforms are the
/// caller's, so this stays pure and testable.
public enum SongCacheHLSRewrite {
    /// An origin address carried in a proxy path: base64url, so
    /// signed query strings survive untouched.
    public static func encodeOrigin(_ url: URL) -> String {
        Data(url.absoluteString.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decodeOrigin(_ token: String) -> URL? {
        var base64 = token
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64.append("=") }
        guard let data = Data(base64Encoded: base64),
              let text = String(data: data, encoding: .utf8),
              let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { return nil }
        return url
    }

    /// An origin playlist with every fetchable address replaced
    /// by `proxyURL`: segment/variant lines and `URI="…"`
    /// attributes (keys, init sections, renditions). Everything
    /// else — tags, durations, byte ranges — is byte-identical,
    /// so AVPlayer sees the origin's playlist with local
    /// addresses. Used for master playlists and for pass-through
    /// (live/protected) media playlists.
    public static func rewriteOriginPlaylist(
        _ text: String, baseURL: URL, proxyURL: (URL) -> String
    ) -> String {
        text.components(separatedBy: "\n").map { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return raw }
            if line.hasPrefix("#") {
                guard let uri = uriAttribute(in: line),
                      let url = URL(string: uri, relativeTo: baseURL)?.absoluteURL
                else { return raw }
                return raw.replacingOccurrences(
                    of: "URI=\"\(uri)\"", with: "URI=\"\(proxyURL(url))\"")
            }
            guard let url = URL(string: line, relativeTo: baseURL)?.absoluteURL
            else { return raw }
            return proxyURL(url)
        }.joined(separator: "\n")
    }

    /// A localized playlist (`HLSPlaylist.localize`, naming
    /// `parts/…` files) with each part name replaced by
    /// `partURL(name)` for serving through the proxy. The text
    /// stored in the cache folder stays the localized original,
    /// so a hit plays it from disk with no proxy.
    public static func rewriteLocalizedPlaylist(
        _ text: String, partURL: (String) -> String
    ) -> String {
        text.components(separatedBy: "\n").map { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                guard let uri = uriAttribute(in: line), uri.hasPrefix("parts/")
                else { return raw }
                return raw.replacingOccurrences(
                    of: "URI=\"\(uri)\"", with: "URI=\"\(partURL(uri))\"")
            }
            guard line.hasPrefix("parts/") else { return raw }
            return partURL(line)
        }.joined(separator: "\n")
    }

    private static func uriAttribute(in line: String) -> String? {
        guard let start = line.range(of: "URI=\"") else { return nil }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }

    /// The byte range an HTTP `Range` header asks for, clamped
    /// to the body, or nil for no/invalid/unsatisfiable range
    /// (the proxy then serves the whole body). AVPlayer asks
    /// ranges of segments it seeks within; the segment is
    /// already whole on disk, so the answer is a slice.
    public static func byteRange(
        header: String?, totalLength: Int64
    ) -> Range<Int64>? {
        guard let header, totalLength > 0 else { return nil }
        let value = header.trimmingCharacters(in: .whitespaces).lowercased()
        guard value.hasPrefix("bytes=") else { return nil }
        let spec = value.dropFirst("bytes=".count)
        guard !spec.contains(",") else { return nil }
        let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }
        if bounds[0].isEmpty {
            // Suffix range: the last N bytes.
            guard let suffix = Int64(bounds[1]), suffix > 0 else { return nil }
            return max(0, totalLength - suffix)..<totalLength
        }
        guard let start = Int64(bounds[0]), start >= 0, start < totalLength
        else { return nil }
        if bounds[1].isEmpty { return start..<totalLength }
        guard let last = Int64(bounds[1]), last >= start else { return nil }
        return start..<min(last + 1, totalLength)
    }
}

// MARK: Storage-page trim (folder-aware)

/// The storage page's limit trim over the cache directory,
/// counting what the page shows: everything under the folder,
/// HLS segment folders included. Entries go as units — metadata
/// with its file or folder, oldest first — so the trim never
/// orphans segments or metadata the way deleting top-level
/// files one by one did. Orphaned files/folders (metadata the
/// page already deleted) are units of their own. The `partial`
/// directory is counted but never trimmed: a write in flight
/// owns it, and the commit's own enforce pass settles the limit
/// when it lands.
public enum SongCacheDirectoryTrim {
    /// Trim `directory` to `limitBytes`; returns the bytes left.
    @discardableResult
    public static func trim(directory: URL, limitBytes: Int64) -> Int64 {
        let manager = FileManager.default
        guard let contents = try? manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey])
        else { return 0 }

        var claimed: Set<String> = []
        var units: [(paths: [URL], bytes: Int64, modifiedAt: Date)] = []
        var total: Int64 = 0
        for item in contents {
            total += allocatedBytes(of: item, manager: manager)
        }
        guard total > limitBytes else { return total }

        // Entry units first: metadata claims its file/folder.
        for item in contents where item.pathExtension == "json" {
            var paths = [item]
            if let data = try? Data(contentsOf: item),
               let metadata = try? JSONDecoder().decode(
                   SongCacheMetadata.self, from: data) {
                let components = metadata.fileName.split(separator: "/").map(String.init)
                if (metadata.isHLS == true && components.count == 2)
                    || (metadata.isHLS != true && components.count == 1),
                   !components.contains("..") {
                    let target = components.reduce(directory) {
                        $0.appendingPathComponent($1)
                    }
                    let root = metadata.isHLS == true
                        ? target.deletingLastPathComponent() : target
                    paths.append(root)
                    claimed.insert(root.resolvingSymlinksInPath().path)
                }
            }
            claimed.insert(item.resolvingSymlinksInPath().path)
            units.append((paths,
                          paths.reduce(0) { $0 + allocatedBytes(of: $1, manager: manager) },
                          paths.map { modificationDate(of: $0) }.max() ?? .distantPast))
        }
        // Orphans: everything else except the partial directory.
        for item in contents
        where item.lastPathComponent != "partial"
            && !claimed.contains(item.resolvingSymlinksInPath().path) {
            units.append(([item], allocatedBytes(of: item, manager: manager),
                          modificationDate(of: item)))
        }

        for unit in units.sorted(by: { $0.modifiedAt < $1.modifiedAt })
        where total > limitBytes {
            var freed: Int64 = 0
            for path in unit.paths {
                let bytes = allocatedBytes(of: path, manager: manager)
                if (try? manager.removeItem(at: path)) != nil { freed += bytes }
            }
            total -= freed
        }
        return total
    }

    private static func allocatedBytes(of url: URL, manager: FileManager) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey,
                                         .totalFileAllocatedSizeKey,
                                         .fileAllocatedSizeKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize
                ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        }
        guard values.isDirectory == true,
              let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        else { return 0 }
        var sum: Int64 = 0
        for case let child as URL in enumerator {
            guard let childValues = try? child.resourceValues(forKeys: keys),
                  childValues.isRegularFile == true else { continue }
            sum += Int64(childValues.totalFileAllocatedSize
                ?? childValues.fileAllocatedSize ?? childValues.fileSize ?? 0)
        }
        return sum
    }

    private static func modificationDate(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
    }
}
