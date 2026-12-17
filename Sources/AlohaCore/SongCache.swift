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
// - Coda's writer only receives bytes already fetched for playback
//   (StreamingAudioCacheFile.swift:68-70) because Coda plays
//   through its own resource loader. Aloha plays with a bare
//   `AVPlayerItem`/`AVURLAsset`, which never hands the fetched
//   bytes back, so `SongCacheWriter` downloads the same URL a
//   second time in the background (utility queue, chunked
//   delegate writes — never `URLSession.bytes` on the main actor,
//   the dev293 download-heat lesson). That doubles the network
//   traffic for a first play; it is the price of caching without
//   a resource loader, and it is stated here rather than hidden.
// - HLS is not cached: a `.m3u8` playlist is not a song file and
//   its segments are not assembled (no Coda source assembles HLS
//   into the cache either — Coda's loader only ever sees whole
//   files). A YouTube track whose audio is HLS caches its
//   progressive audio URL instead when the plugin resolved one
//   (`ResolvedMedia.progressiveAudioURL`); with none, it is not
//   cached. Local files and own-library (server/local) tracks are
//   not cached either: they already live on the device or the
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
        switch quality {
        case .standard: return "standard"
        case .high: return "exhigh"
        case .lossless: return "lossless"
        }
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
    public static func tier(forFormat format: MusicAudioFormat?) -> String? {
        guard let format, format.codec != .unknown else { return nil }
        if format.isLossless {
            if (format.bitDepth ?? 16) > 16 || (format.sampleRate ?? 44_100) > 48_000 {
                return "hires"
            }
            return "lossless"
        }
        guard let bitrate = format.bitrate else { return nil }
        if bitrate >= 250 { return "exhigh" }
        if bitrate >= 160 { return "higher" }
        return "standard"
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

    public init(trackKey: String, requestedQuality: String, servedQuality: String?,
                source: String?, contentType: String?, fileName: String,
                byteCount: Int64, completedAt: Date, servedBitrate: Int? = nil) {
        self.trackKey = trackKey
        self.requestedQuality = requestedQuality
        self.servedQuality = servedQuality
        self.source = source
        self.contentType = contentType
        self.fileName = fileName
        self.byteCount = byteCount
        self.completedAt = completedAt
        self.servedBitrate = servedBitrate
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
}

/// How a commit ended (Coda `AudioCacheCommitResult`,
/// AudioCache.swift:91-99). Aloha's writer downloads beside
/// playback instead of feeding it, so the deferred/rejected
/// partial is simply discarded by the caller; the cases stay so
/// the store never silently keeps what the limit rejects.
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
        self.maximumSizeMB = max(maximumSizeMB, 0)
        try ensureDirectories()
        if let previous = try loadEntry(trackKey: trackKey),
           SongCacheQuality.rank(servedQuality) < SongCacheQuality.rank(previous.metadata.servedQuality) {
            throw SongCacheError.keepsBetterCopy
        }
        try removeInactivePartialFiles()
        let id = UUID()
        let normalizedFileExtension = try sanitizedFileExtension(fileExtension)
        let partialFileURL = partialDirectory.appendingPathComponent("\(id.uuidString).part")
        guard fileManager.createFile(atPath: partialFileURL.path, contents: nil) else {
            throw SongCacheError.writeFileCreationFailed(partialFileURL.lastPathComponent)
        }
        let session = SongCacheWriteSession(
            id: id,
            partialFileURL: partialFileURL,
            finalFileURL: cacheDirectory.appendingPathComponent(
                "\(SongCacheKey.fileStem(forKey: trackKey))-\(id.uuidString).\(normalizedFileExtension)"
            ),
            trackKey: trackKey,
            requestedQuality: requestedQuality,
            servedQuality: servedQuality,
            source: source,
            servedBitrate: servedBitrate
        )
        activeWrites[id] = session
        return session
    }

    /// Whether this track is already being written, so the writer
    /// does not download the same song twice at once. (Coda needs
    /// no such check: its writer only receives the playing
    /// stream's bytes.)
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
        if let fileExtension {
            finalFileURL = session.finalFileURL.deletingPathExtension()
                .appendingPathExtension(try sanitizedFileExtension(fileExtension))
        } else {
            finalFileURL = session.finalFileURL
        }
        let fileName = finalFileURL.lastPathComponent
        let previousEntry = try loadEntry(trackKey: session.trackKey)
        if let previousEntry,
           SongCacheQuality.rank(session.servedQuality) < SongCacheQuality.rank(previousEntry.metadata.servedQuality) {
            // A better copy arrived while this one was being written.
            try removePartialFile(at: session.partialFileURL)
            throw SongCacheError.keepsBetterCopy
        }

        try fileManager.moveItem(at: session.partialFileURL, to: finalFileURL)
        let metadata = SongCacheMetadata(
            trackKey: session.trackKey,
            requestedQuality: session.requestedQuality,
            servedQuality: session.servedQuality,
            source: session.source,
            contentType: contentType,
            fileName: fileName,
            byteCount: byteCount,
            completedAt: Date(),
            servedBitrate: session.servedBitrate
        )
        do {
            try JSONEncoder().encode(metadata).write(
                to: metadataURL(forKey: session.trackKey), options: .atomic
            )
        } catch {
            try? fileManager.removeItem(at: finalFileURL)
            throw error
        }

        if let previousEntry, previousEntry.fileURL != finalFileURL {
            if leases.values.contains(previousEntry.fileURL) {
                clearAfterRelease.insert(previousEntry.fileURL)
            } else {
                try removeFileIfPresent(at: previousEntry.fileURL)
            }
        }
        let entry = SongCacheEntry(fileURL: finalFileURL, metadata: metadata)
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
                bytes: ((try? allocatedSize(of: entry.fileURL)) ?? entry.metadata.byteCount)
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
        guard try fileSize(of: fileURL) == metadata.byteCount else {
            try removeEntry(entry)
            return nil
        }
        return entry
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
                    : try fileSize(of: fileURL) == metadata.byteCount
                guard hasExpectedSize else {
                    try removeEntry(entry)
                    continue
                }
                entries.append(entry)
            } catch {
                try removeFileIfPresent(at: metadataFile)
            }
        }

        let protectedFilePaths = Set(
            entries.map { $0.fileURL.resolvingSymlinksInPath().path }
                + leases.values.map { $0.resolvingSymlinksInPath().path }
        )
        for fileURL in cacheContents where fileURL.pathExtension != "json" {
            let values = try fileURL.resourceValues(forKeys: [.isDirectoryKey])
            guard values.isDirectory != true,
                  !protectedFilePaths.contains(fileURL.resolvingSymlinksInPath().path) else { continue }
            try fileManager.removeItem(at: fileURL)
        }
        return entries
    }

    private func metadataURL(forKey trackKey: String) -> URL {
        cacheDirectory.appendingPathComponent("\(SongCacheKey.fileStem(forKey: trackKey)).json")
    }

    private func completedFileURL(for metadata: SongCacheMetadata) throws -> URL {
        guard metadata.fileName == URL(fileURLWithPath: metadata.fileName).lastPathComponent,
              !metadata.fileName.isEmpty else {
            throw SongCacheError.invalidFileName
        }
        return cacheDirectory.appendingPathComponent(metadata.fileName)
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
        try removeFileIfPresent(at: entry.fileURL)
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
            try fileManager.removeItem(at: metadataFile)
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

// MARK: Writer (Coda `StreamingAudioCacheWriter`, adapted)

/// Whether a stream address may enter the cache at all, and
/// under what extension. Pure, so the rules are testable.
public enum SongCacheEligibility {
    /// A whole audio file over http(s). HLS playlists (`.m3u8`)
    /// are refused: segments are never assembled into a song
    /// file (see the header gap note). Local files are refused:
    /// they are already on the device. Everything else — a
    /// progressive YouTube audio URL, a channel stream — is a
    /// whole file the writer can fetch end to end.
    public static func shouldCache(url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        return url.pathExtension.lowercased() != "m3u8"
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

/// Fetch a whole file into `partialFileURL`, chunk by chunk, and
/// report its byte count and MIME type. Throws on any incomplete
/// or invalid transfer; the caller discards the partial.
/// `maximumBytes` is the cache limit: a file larger than the
/// whole cache is refused before it fills the disk
/// (StreamingAudioCacheFile.swift:104).
public typealias SongCacheFetch = @Sendable (
    _ request: URLRequest, _ partialFileURL: URL, _ maximumBytes: Int64
) async throws -> (byteCount: Int64, contentType: String?)

/// Downloads playing songs into the cache in the background, one
/// at a time, on a utility queue. Coda's writer receives the
/// playing stream's own bytes (StreamingAudioCacheWriter.swift);
/// Aloha's player cannot hand those back, so this fetches the
/// same URL again — see the header note. One at a time so cache
/// traffic never competes with itself, and utility QoS so it
/// yields to playback.
public actor SongCacheWriter {
    private let store: SongCacheStore
    private let settings: SongCacheSettings
    private let fetch: SongCacheFetch
    /// The tail of the serial chain: each job waits for the one
    /// before it, so at most one cache download runs at once.
    private var tail: Task<Bool, Never>?

    public init(store: SongCacheStore,
                settings: SongCacheSettings = SongCacheSettings(),
                fetch: @escaping SongCacheFetch = SongCacheWriter.chunkedFetch) {
        self.store = store
        self.settings = settings
        self.fetch = fetch
    }

    /// Cache this stream if the switch is on, the limit allows
    /// it, the address is a whole file and no better copy is
    /// already stored. Returns whether the song is cached when
    /// the job ends (already-cached counts). Never throws: a
    /// cache failure must not disturb playback, it only leaves
    /// the song uncached — the partial is discarded, no
    /// half-finished file is kept.
    @discardableResult
    public func cache(trackKey: String, url: URL, headers: [String: String] = [:],
                      requestedQuality: String, servedQuality: String?,
                      source: String? = nil, servedBitrate: Int? = nil) async -> Bool {
        let previous = tail
        let job = Task(priority: .utility) { [self] in
            _ = await previous?.value
            return await perform(trackKey: trackKey, url: url, headers: headers,
                                 requestedQuality: requestedQuality,
                                 servedQuality: servedQuality,
                                 source: source, servedBitrate: servedBitrate)
        }
        tail = job
        return await job.value
    }

    /// Fire-and-forget form for the player: start caching the
    /// stream that just started playing and return at once. The
    /// job is not tied to the track's lifetime — skipping the
    /// song does not cancel it (the bytes are already being
    /// fetched; finishing keeps the copy for next time), but the
    /// switch is re-read before commit, so turning the cache off
    /// mid-download discards the copy
    /// (StreamingAudioCacheWriter.swift:27-31).
    @discardableResult
    public nonisolated func cacheInBackground(
        trackKey: String, url: URL, headers: [String: String] = [:],
        requestedQuality: String, servedQuality: String?,
        source: String? = nil, servedBitrate: Int? = nil
    ) -> Task<Bool, Never> {
        Task(priority: .utility) {
            await cache(trackKey: trackKey, url: url, headers: headers,
                        requestedQuality: requestedQuality,
                        servedQuality: servedQuality,
                        source: source, servedBitrate: servedBitrate)
        }
    }

    private func perform(trackKey: String, url: URL, headers: [String: String],
                         requestedQuality: String, servedQuality: String?,
                         source: String?, servedBitrate: Int?) async -> Bool {
        // The gate (StreamingAudioCacheWriter.swift:12-14): switch
        // on and a positive limit, or nothing is written.
        guard settings.isEnabled, SongCacheEligibility.shouldCache(url: url) else {
            return false
        }
        let used = (try? await store.usageBytes()) ?? 0
        let limitMB = settings.effectiveSizeMB(cacheBytes: used)
        guard limitMB > 0 else { return false }
        guard await !store.isWriting(trackKey: trackKey) else { return false }

        let session: SongCacheWriteSession
        do {
            session = try await store.beginWrite(
                trackKey: trackKey,
                requestedQuality: requestedQuality,
                servedQuality: servedQuality,
                source: source,
                servedBitrate: servedBitrate,
                // The response MIME type supplies an extension for
                // opaque CDN URLs; "audio" holds the place until
                // commit re-derives it (:16-17).
                fileExtension: SongCacheEligibility.fileExtension(url: url, contentType: nil) ?? "audio",
                maximumSizeMB: limitMB)
        } catch SongCacheError.keepsBetterCopy {
            return true // a better copy is already cached
        } catch {
            return false
        }

        var request = URLRequest(url: url)
        // Whole file, always: a Range header would make the
        // answer a slice, and a cached slice is a broken song.
        // The stream's own headers (referer, user agent) ride
        // along, as they do for playback.
        for (field, value) in headers where field.lowercased() != "range" {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let fetched = try await fetch(
                request, session.partialFileURL, Int64(limitMB) * 1_000_000)
            guard settings.isEnabled,
                  SongCacheEligibility.acceptsContentType(fetched.contentType),
                  let ext = SongCacheEligibility.fileExtension(
                      url: url, contentType: fetched.contentType) else {
                try? await store.discard(session)
                return false
            }
            switch try await store.commitAndRetain(
                session, byteCount: fetched.byteCount,
                contentType: fetched.contentType, fileExtension: ext) {
            case .retained(_, let leaseID):
                // Playback already has its stream; the lease only
                // guarded the commit's enforce pass (:34-35).
                try? await store.release(leaseID)
                return true
            case .deferredDiscard, .rejectedForCurrentLimit:
                try? await store.discard(session)
                return false
            }
        } catch SongCacheError.keepsBetterCopy {
            return true
        } catch {
            try? await store.discard(session)
            return false
        }
    }

    /// The default fetch: a data-task delegate on its own serial
    /// utility queue receiving network-sized `Data` chunks and
    /// writing them straight to the partial file — never
    /// `URLSession.bytes`, whose byte-at-a-time sequence on the
    /// main actor capped speed and kept a core hot (the dev293
    /// download-heat lesson; StreamingAudioCacheFile.swift:77
    /// keeps disk work on a utility queue the same way).
    ///
    /// Integrity: only a 200 answer is a whole file (a 206 to a
    /// request that sent no Range is a slice, refused); text /
    /// JSON / playlist MIME types are refused before any byte is
    /// written; a declared length must match the received count
    /// exactly, and nothing larger than the cache limit is kept
    /// (StreamingAudioCacheFile.swift:104-111,126-129: complete
    /// ranges only, then commit).
    public static let chunkedFetch: SongCacheFetch = { request, partialFileURL, maximumBytes in
        try await SongCacheChunkedFetch.run(
            request: request, partialFileURL: partialFileURL, maximumBytes: maximumBytes)
    }
}

/// The chunked delegate transfer behind `SongCacheWriter.chunkedFetch`.
private final class SongCacheChunkedFetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let partialFileURL: URL
    private let maximumBytes: Int64
    private let lock = NSLock()
    private var continuation: CheckedContinuation<(byteCount: Int64, contentType: String?), Error>?
    private var task: URLSessionDataTask?
    private var session: URLSession?
    private var cancelled = false
    // Delegate-queue state (serial queue, so no lock needed).
    private var handle: FileHandle?
    private var mimeType: String?
    private var expected: Int64?
    private var received: Int64 = 0
    private var preset: Result<(byteCount: Int64, contentType: String?), Error>?

    private init(partialFileURL: URL, maximumBytes: Int64) {
        self.partialFileURL = partialFileURL
        self.maximumBytes = maximumBytes
    }

    static func run(request: URLRequest, partialFileURL: URL,
                    maximumBytes: Int64) async throws -> (byteCount: Int64, contentType: String?) {
        let fetch = SongCacheChunkedFetch(partialFileURL: partialFileURL, maximumBytes: maximumBytes)
        return try await fetch.run(request: request)
    }

    private func run(request: URLRequest) async throws -> (byteCount: Int64, contentType: String?) {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                self.continuation = continuation
                let alreadyCancelled = cancelled
                lock.unlock()
                if alreadyCancelled {
                    finish(.failure(CancellationError()))
                    return
                }
                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1
                queue.qualityOfService = .utility
                let session = URLSession(configuration: .default, delegate: self, delegateQueue: queue)
                let task = session.dataTask(with: request)
                lock.lock()
                self.session = session
                self.task = task
                let cancelNow = cancelled
                lock.unlock()
                task.resume()
                if cancelNow { task.cancel() }
            }
        } onCancel: {
            lock.lock()
            cancelled = true
            let task = self.task
            lock.unlock()
            task?.cancel()
        }
    }

    private func finish(_ result: Result<(byteCount: Int64, contentType: String?), Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let session = self.session
        self.session = nil
        self.task = nil
        lock.unlock()
        try? handle?.close()
        handle = nil
        session?.finishTasksAndInvalidate()
        continuation?.resume(with: result)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              SongCacheEligibility.acceptsContentType(http.mimeType) else {
            preset = .failure(URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }
        mimeType = http.mimeType
        expected = http.expectedContentLength > 0 ? http.expectedContentLength : nil
        if let expected, expected > maximumBytes {
            preset = .failure(URLError(.dataLengthExceedsMaximum))
            completionHandler(.cancel)
            return
        }
        guard let handle = FileHandle(forWritingAtPath: partialFileURL.path) else {
            preset = .failure(URLError(.cannotWriteToFile))
            completionHandler(.cancel)
            return
        }
        self.handle = handle
        do {
            try handle.truncate(atOffset: 0)
        } catch {
            preset = .failure(error)
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        received += Int64(data.count)
        guard received <= maximumBytes else {
            preset = .failure(URLError(.dataLengthExceedsMaximum))
            dataTask.cancel()
            return
        }
        do {
            try handle?.write(contentsOf: data)
        } catch {
            preset = .failure(error)
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let preset {
            finish(preset)
            return
        }
        lock.lock()
        let wasCancelled = cancelled
        lock.unlock()
        if let error {
            if wasCancelled || (error as? URLError)?.code == .cancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
            return
        }
        // Complete only when every declared byte arrived; an
        // undeclared length trusts the finished response but
        // still refuses an empty file.
        guard received > 0, expected == nil || expected == received else {
            finish(.failure(URLError(.cannotDecodeContentData)))
            return
        }
        try? handle?.synchronize()
        finish(.success((byteCount: received, contentType: mimeType)))
    }
}
