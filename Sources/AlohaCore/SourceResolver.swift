import Foundation

// MARK: - Stream providers (plugin / LX / extension seam)
//
// No channel is built in (Jack 2026-12-14): turning a catalog
// song ID into a temporary audio address is the installed
// plugins', LX sources' and extensions' job. What stays in
// the host is this seam — the provider protocol the resolver
// asks, and the answer shape it asks for.

/// A temporary address from a provider. Its URL and headers stay in
/// resolution and playback: they often carry signatures, so logs only
/// ever name the host.
public struct ResolvedSourceStream: Hashable, Sendable {
    public var url: URL
    public var headers: [String: String]
    /// What the provider said the quality is; shown nowhere, since
    /// the player decides from the track itself.
    public var claimedQuality: String?
    /// The service the provider says it used, when it says.
    public var upstream: String?
    /// When the address stops working, when the provider says
    /// (Yingxia `MusicStreamCache` keys by the address + quality
    /// and expires 30 s early; nil means the lifetime is unknown
    /// and the stream is not cached — no provider sets this yet,
    /// 1.0.103).
    public var expiresAt: Date?
    /// The provider says this stream came from a source marked
    /// "Use Even If Lossy" inside it (one 推荐音源 channel in
    /// the 映匣 plugin, which the host cannot address as its
    /// own provider): under Lossless First the resolver treats
    /// a complete lossy stream carrying this like one from a
    /// marked provider (Yingxia MusicResolution.swift:511).
    public var lossyFirstAccepted: Bool

    public init(url: URL, headers: [String: String] = [:], claimedQuality: String? = nil, upstream: String? = nil, expiresAt: Date? = nil, lossyFirstAccepted: Bool = false) {
        self.url = url
        self.headers = headers
        self.claimedQuality = claimedQuality
        self.upstream = upstream
        self.expiresAt = expiresAt
        self.lossyFirstAccepted = lossyFirstAccepted
    }
}

/// Turns a catalog song ID into a temporary audio address.
public protocol MusicStreamProvider: Sendable {
    var id: String { get }
    var platforms: Set<MusicPlatform> { get }
    /// Asks for `quality`: lossless, or 320 or 128 kbps lossy audio.
    /// `key` is the user-entered key for a keyed channel;
    /// other providers ignore it.
    func resolve(_ songID: String, platform: MusicPlatform, quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream
    /// The same, for providers that also want the song's title and
    /// artist (LX Music sources). Providers that resolve by ID
    /// only use the default, which forwards to the base method.
    func resolve(_ songID: String, platform: MusicPlatform, track: PlaylistTrack?, quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream
    /// Ask an LX source for one exact declared token — the
    /// 音源优选 custom row's pin (Coda CustomSourcePin:
    /// source + platform + token, DownloadSourceSearch
    /// .swift:6-11; ask(pin) asks the script that token).
    /// A preference ask cannot name it: flac24bit and hires
    /// are one tier, 24bit/jymaster are aliases, and the
    /// spatial mixes share .sky. Only LX providers answer.
    func resolveExactLXToken(_ token: LXQuality, songID: String, platform: MusicPlatform, track: PlaylistTrack?) async throws -> ResolvedSourceStream
}

extension MusicStreamProvider {
    public func resolve(_ songID: String, platform: MusicPlatform, track: PlaylistTrack?, quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream {
        try await resolve(songID, platform: platform, quality: quality, key: key)
    }
    public func resolveExactLXToken(_ token: LXQuality, songID: String, platform: MusicPlatform, track: PlaylistTrack?) async throws -> ResolvedSourceStream {
        throw SourceError.noResource
    }
}

// MARK: - Shared HTTP

/// An http(s) URL string with a host, or nil. A provider's
/// answer only counts when its address passes this.
public func playableURL(_ value: Any?) -> URL? {
    guard let text = value as? String,
          let url = URL(string: text),
          let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
          url.host != nil else { return nil }
    return url
}

/// Fetch JSON. Maps HTTP status the way the public resolver script

// MARK: - Source budgets (Yingxia `MusicHealth.budgets`)
//
// Per-service request budgets inside a rolling window, counted
// before sending so a burst cannot overshoot. GD Studio allows 50
// requests per 5 minutes, Xinghai 30; a service with no limit here
// is unlimited. Pure value type, covered by tests. (Phase 3 adds
// cooling + persistence; Phase 1 only needs budgets.)

public struct SourceBudget: Sendable {
    private var requests: [String: [Date]] = [:]
    public static let window: TimeInterval = 5 * 60

    public init() {}

    /// Take one request from a service's budget, or throw
    /// `rateLimited` with when the oldest request in the window
    /// leaves it.
    public mutating func admit(service: String, limit: Int, now: Date = Date()) throws {
        var recent = (requests[service] ?? []).filter { now.timeIntervalSince($0) < Self.window }
        guard recent.count < limit else {
            requests[service] = recent
            throw SourceError.rateLimited(until: recent.min()?.addingTimeInterval(Self.window))
        }
        recent.append(now)
        requests[service] = recent
    }

    /// Requests left in a service's window, for diagnostics.
    public func remaining(service: String, limit: Int, now: Date = Date()) -> Int {
        limit - (requests[service] ?? []).filter { now.timeIntervalSince($0) < Self.window }.count
    }
}

// MARK: - Resolve attempts (Channels sheet)

/// One channel's outcome for one track: what the resolver asked
/// and what came back. Yingxia's `MusicChannelsView`
/// (`MusicPlayerViews.swift:468-528`) shows one row per
/// candidate — playable + format label, failed + error, or not
/// tried yet — and tapping a row switches to that channel
/// (`music.choose(candidate)`).
public struct ResolveAttempt: Sendable, Equatable {
    public var provider: String
    public var platform: MusicPlatform
    public var songID: String
    public enum Outcome: Sendable, Equatable {
        /// Answered with a playable address; `format` is the
        /// provider's quality claim (`"999"`, `"flac"`, ...).
        case succeeded(format: String?)
        /// Answered with an error.
        case failed(SourceError)
        /// The resolver never asked it (an earlier route won).
        case notTried
    }
    public var outcome: Outcome

    public init(provider: String, platform: MusicPlatform, songID: String, outcome: Outcome) {
        self.provider = provider
        self.platform = platform
        self.songID = songID
        self.outcome = outcome
    }
}

// MARK: - Candidates, cache, lookup gate (Yingxia `MusicResolution`, HEAD 1e1ac37)

/// One route to ask for a track: the route itself (platform +
/// provider, in subscription order) and the song ID for it.
/// Yingxia `MusicCandidate` (`MusicResolution.swift:340-346`),
/// plus the route, which is what `MusicRoutes.isPrimary` reads.
public struct MusicCandidate: Hashable, Sendable {
    public var route: MusicRoutes.Route
    public var songID: String
    public var provider: String { route.provider }
    public var platform: MusicPlatform { route.platform }
    /// `"provider|platform"`: the id the resolver, the cache and
    /// the recovery path all key by (Yingxia
    /// `MusicCandidate.id`).
    public var id: String { "\(route.provider)|\(route.platform.rawValue)" }

    public init(route: MusicRoutes.Route, songID: String) {
        self.route = route
        self.songID = songID
    }

    /// The same candidate in the shape a download records
    /// (Yingxia has one `MusicCandidate` for both jobs,
    /// `MusicModels.swift:192-202`).
    public var downloadCandidate: DownloadCandidate {
        DownloadCandidate(platform: platform, songID: songID, provider: provider)
    }
}

extension DownloadCandidate {
    /// The same candidate as a route to ask again, when it
    /// came from a catalog route. A direct YouTube/Spotify
    /// download records no platform, so it has no route and
    /// this is nil.
    public var musicCandidate: MusicCandidate? {
        platform.map { MusicCandidate(route: MusicRoutes.Route($0, provider), songID: songID) }
    }
}

/// The probe closure the resolver asks to verify a stream: the
/// stream, and the song's catalog length to judge completeness
/// against. Production passes `MusicProber.probeStream` (via
/// `makeResolver`); tests pass nil (unverified) or a canned
/// probe. Nil means "no prober": the stream is unverified —
/// unknown format, unknown length — it plays, ranks below every
/// complete stream, and fails the lossless-only gate.
public typealias MusicStreamProbe = @Sendable (ResolvedSourceStream, Double?) async throws -> MusicProbeResult

/// Addresses resolved during one playback, so switching channels
/// or recovering reuses them. A new song starts a new cache: an
/// address whose lifetime is unknown is resolved again next time
/// (Yingxia `MusicStreamCache`, `MusicResolution.swift:228-242`).
public actor MusicStreamCache {
    public struct Entry: Sendable { public var stream: ResolvedSourceStream; public var probe: MusicProbeResult }
    private var entries: [String: Entry] = [:]
    public init() {}
    public func get(_ id: String, now: Date = Date()) -> Entry? {
        guard let entry = entries[id] else { return nil }
        // Known lifetimes end 30 seconds early, so playback
        // doesn't start on a dying address.
        if let expires = entry.stream.expiresAt, expires.timeIntervalSince(now) < 30 { entries[id] = nil; return nil }
        return entry
    }
    public func put(_ id: String, _ entry: Entry) { entries[id] = entry }
    public func invalidate(_ id: String) { entries[id] = nil }
}

/// A lookup running beside the channels: told to start before
/// its delay is up, and whether it has finished, both read
/// without waiting for it. Once the first channel has answered,
/// an early start no longer opens it (Yingxia
/// `MusicLookupGate`, `MusicResolution.swift:736-744`).
final class MusicLookupGate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false, done = false, primaryFinished = false
    func open() { lock.withLock { opened = true } }
    func finishPrimary() { lock.withLock { primaryFinished = true } }
    func openWhilePrimaryPending() { lock.withLock { if !primaryFinished { opened = true } } }
    var isOpen: Bool { lock.withLock { opened } }
    func markDone() { lock.withLock { done = true } }
    var isDone: Bool { lock.withLock { done } }
}

/// Looks a track up in the catalogs that did not list it, by
/// title and first artist, and joins an entry only when
/// `MusicMatching.sameRecording` holds: title, artist, version,
/// and length or album (Yingxia `MusicCompanionFinder`,
/// `MusicResolution.swift:746-771`).
public struct MusicCompanionFinder: Sendable {
    public let catalogs: [any MusicCatalogSource]
    public init(catalogs: [any MusicCatalogSource]) { self.catalogs = catalogs }

    public func find(_ track: PlaylistTrack, timeout: TimeInterval = 6) async -> PlaylistTrack? {
        let missing = catalogs.filter { track.allSongIDs[$0.platform] == nil }
        guard !missing.isEmpty, timeout > 0.5 else { return nil }
        // Title + FIRST artist only: the full artist string
        // ("周杰伦, 费玉清") searches nothing on any catalog.
        let firstArtist = MusicMatching.artistNames(track).first
        let query = ([track.title] + (firstArtist.map { [$0] } ?? [])).joined(separator: " ")
        let answers = await withTaskGroup(of: (Int, [PlaylistTrack]?).self) { group in
            for (index, catalog) in missing.enumerated() {
                group.addTask { (index, try? await MusicTimeout.withTimeout(timeout) { try await catalog.search(query, page: 1) }) }
            }
            var found: [Int: [PlaylistTrack]] = [:]
            for await (index, results) in group { if let results { found[index] = results } }
            return found
        }
        var wider = track
        for (index, catalog) in missing.enumerated() {
            guard let results = answers[index],
                  let match = results.first(where: { MusicMatching.sameRecording(wider, $0) != nil }) else { continue }
            wider = MusicMatching.merge([[wider], [match]]).first ?? wider
        }
        return wider.allSongIDs.count > track.allSongIDs.count ? wider : nil
    }
}

/// What to do when playback of a selection fails: re-resolve
/// the same channel once (its address may have expired), then
/// move to a channel not tried yet, with at most two
/// resolutions per recovery; then stop and offer Retry.
/// Yingxia `MusicRecovery` (`MusicResolution.swift:803-840`).
public struct MusicRecovery: Sendable {
    public enum Step: Equatable, Sendable {
        case refresh(MusicCandidate)
        case switchTo(MusicCandidate)
        case giveUp
    }
    public private(set) var resolvesLeft: Int
    private var refreshed: Set<String> = []
    public init(resolves: Int = 2) { resolvesLeft = resolves }

    public mutating func next(failed: MusicCandidate, untried: [MusicCandidate], skipRefresh: Bool = false) -> Step {
        guard resolvesLeft > 0 else { return .giveUp }
        resolvesLeft -= 1
        // A format the player cannot open (AVError
        // .fileFormatNotRecognized, -11828) does not change
        // when the same channel is asked again: go straight
        // to another channel (Jack 2026-12-27).
        if skipRefresh { refreshed.insert(failed.id) }
        if !refreshed.contains(failed.id) { refreshed.insert(failed.id); return .refresh(failed) }
        if let next = untried.first(where: { !refreshed.contains($0.id) }) { refreshed.insert(next.id); return .switchTo(next) }
        return .giveUp
    }

    /// Whether playback may continue where it was on another
    /// stream: only when both are the same length within
    /// tolerance, since a different version must not take over
    /// at the same second.
    public static func canResume(from previous: MusicProbeResult, to next: MusicProbeResult) -> Bool {
        guard let a = previous.duration, let b = next.duration else { return false }
        return abs(a - b) <= MusicMatching.durationTolerance(max(a, b))
    }

    /// Whether another channel's stream may take over at
    /// `seconds`: before playback has started (`seconds < 1`)
    /// there is no mid-song position to preserve, so any
    /// playable stream starts cleanly from 0 even when a probe
    /// left its duration unknown.
    public static func canContinue(at seconds: Double, from previous: MusicProbeResult, to next: MusicProbeResult) -> Bool {
        seconds < 1 || canResume(from: previous, to: next)
    }
}

// MARK: - Source resolver (Yingxia `MusicResolver.select`, HEAD 1e1ac37)
//
// Picks the channel a track plays from: candidates in order
// (each catalog's primary provider, then fallbacks), at most two
// primaries at a time, each resolved and probed. The first
// complete, playable stream of the wanted kind wins at once;
// otherwise, when the budget or the candidates run out, the best
// found by completeness, losslessness and format, or a clear
// failure.
//
// What changed from the 1.0.68–1.0.85 resolver (1.0.103, audit
// Area 7 G1–G6, G8–G10, G19–G22):
//   - The wave is Yingxia's: primaries together (`parallel=2`),
//     fallbacks and cooling routes one at a time. The 1.0.85
//     order-grace is gone — in Yingxia's model there is no
//     first-success, so the grace has no place: the fast-bad-URL
//     root cause is rejected by the probe instead of held by the
//     grace. Best-of-found decides.
//   - ADAPTATION (Jack 2026-12-09 08:41 HST, "parallel, fastest
//     wins"; all 16 LX sources usable, no 3-session cap): LX
//     routes are NOT serialised the way Yingxia's fallbacks are.
//     When the queue's head is an LX route, the wave is the whole
//     run of consecutive LX routes — they race together, as
//     before. Only `ext:` routes stay serial fallbacks.
//   - Every route gets its own timeout (`min(8, remaining)`);
//     the shared 15 s budget still bounds the whole selection.
//   - Every resolved stream is probed (format, duration,
//     completeness, from the file itself — never from a
//     provider's claim); a preview or a different recording
//     fails the route, and the lossless gate reads the probe.
//   - Health is read, not just written: cooling routes go last
//     and are asked only when nothing ready could play the song.
//     Keys are Yingxia's `"provider|platform|resolve"`; LX
//     sources share one `"lx"` budget (60 per 5 minutes).
//   - The companion lookup runs beside the wave behind a gate,
//     wakes early when a channel answers, and returns a WIDER
//     track (merged across catalogs), not an IDs dict; the query
//     is title + first artist.
//   - Errors: `.noChannels` only when no provider exists at
//     all (or no subscription lists one); providers that exist
//     but have no ID for the song give `.noResource`, so
//     playback skips an ID-less track instead of stopping.
//     When every route fails, the soonest rate limit wins (the
//     player waits for it), else the ranked summary error.
//
// The resolver is an actor because it owns the mutable budget; all
// of its state is Sendable, so it can be used from any task.

/// What a resolve returns: the stream to play or download, the
/// route that won it as a download candidate, the probe that
/// verified it, and the routes left untried (for recovery —
/// wave 2, 1.0.104). Yingxia `MusicResolver.select` returns a
/// selection carrying the same (`MusicDownloads.resolve`
/// records `selection.candidate` + `selection.probe`,
/// `MusicDownloads.swift:247`). Playback uses the stream and
/// ignores the candidate; the download path records it on the
/// queue item so the finisher can store it with the song (1.0.90).
public struct ResolvedSource: Sendable {
    public let stream: ResolvedSourceStream
    public let candidate: DownloadCandidate
    /// The probe that verified the stream (nil when the resolver
    /// was built without a prober).
    public let probe: MusicProbeResult?
    /// Routes never asked (the queue that was left when the
    /// selection ended). Recovery (1.0.104) tries these first.
    public let untried: [MusicCandidate]
    /// Whether the stream is lossy while the preference wanted
    /// lossless (Yingxia `MusicPlaybackSelection.degraded`,
    /// `MusicResolution.swift:499`): the Now Playing status
    /// shows "Lossy quality" for it. False when the preference
    /// did not ask for lossless, or the probe says lossless.
    public let degraded: Bool
    /// Every candidate's outcome for THIS track (Yingxia
    /// `MusicPlaybackSelection.attempts`, assigned to the
    /// session on direct, prepared and handoff starts —
    /// `MusicPlaybackSession.swift:832,869,880`). Carried on
    /// the selection, not read back from the resolver: the
    /// resolver's last attempts are overwritten by preparing
    /// the NEXT song, so a prepared/handoff song showed the
    /// Channels sheet empty or the wrong song's rows
    /// (Jack 2026-12-24).
    public let attempts: [ResolveAttempt]

    public init(stream: ResolvedSourceStream, candidate: DownloadCandidate, probe: MusicProbeResult? = nil, untried: [MusicCandidate] = [], degraded: Bool = false, attempts: [ResolveAttempt] = []) {
        self.stream = stream
        self.candidate = candidate
        self.probe = probe
        self.untried = untried
        self.degraded = degraded
        self.attempts = attempts
    }
}

/// A prepared next track (1.0.104, wave 2): the next song
/// resolved early, while the current one still plays, so the
/// handover does not wait on the network. Yingxia
/// `MusicPreparedSelection` (`MusicResolution.swift:245-274`).
public struct MusicPreparedSelection: Sendable {
    /// How close to the end preparation starts (seconds).
    public static let lead: TimeInterval = 25
    /// How long a prepared selection stays usable (seconds).
    public static let lifetime: TimeInterval = 120

    public let trackID: String
    public let source: ResolvedSource?
    public let media: ResolvedMedia?
    public let cache: MusicStreamCache?
    public let preparedAt: Date

    public init(trackID: String, source: ResolvedSource?, media: ResolvedMedia?, cache: MusicStreamCache?, preparedAt: Date = Date()) {
        self.trackID = trackID
        self.source = source
        self.media = media
        self.cache = cache
        self.preparedAt = preparedAt
    }

    /// Whether preparation is due: within `lead` seconds of
    /// the track's end.
    public static func isDue(position: Double, duration: Double?, lead: TimeInterval = lead) -> Bool {
        guard let duration, duration > 0, position.isFinite else { return false }
        return duration - position <= lead
    }

    /// Whether this prepared selection may still serve the
    /// track: the same song, prepared less than `lifetime`
    /// ago, whose stream address still has at least 30 seconds
    /// of life (the stream cache's own expiry margin).
    public func usable(for trackID: String, now: Date = Date()) -> Bool {
        guard self.trackID == trackID, now.timeIntervalSince(preparedAt) < Self.lifetime else { return false }
        guard let stream = source?.stream else { return media != nil }
        if let expires = stream.expiresAt { return expires.timeIntervalSince(now) >= 30 }
        return true
    }
}

public actor SourceResolver {
    /// Overall budget for one selection, as in Yingxia.
    public static let selectionTimeout: TimeInterval = 15
    /// How long the song's own channels have before the other
    /// catalogs are searched for it: most answer well within it,
    /// and a search for every song played or prepared is more than
    /// the catalogs allow (Yingxia `MusicResolver.lookupDelay`,
    /// `MusicResolution.swift:288-292`, #2662).
    public static let companionLookupDelay: TimeInterval = 2.5
    /// The companion lookup's own cap (Yingxia
    /// `MusicResolution.swift:395`: `min(6, deadline - 1.5)`).
    public static let companionLookupTimeout: TimeInterval = 6
    /// How many primaries run together in one wave (Yingxia
    /// `MusicResolver.parallel`, `MusicResolution.swift:291`).
    private static let parallel = 2
    /// The lossless-only hedge's wait: a lone channel that is
    /// slow to answer gets one matched catalog's channel beside
    /// it after this long (Yingxia `parallelCatalogDelay`,
    /// `MusicResolution.swift:349`).
    private static let parallelCatalogDelay: Duration = .milliseconds(1_250)
    /// This selection's overall budget. Defaults to
    /// `selectionTimeout` (15 s, Yingxia's resolver budget);
    /// injectable so tests can pin the deadline without waiting
    /// out the real budget (1.0.68).
    private let timeout: TimeInterval

    private let providers: [String: any MusicStreamProvider]
    private let order: [MusicRoutes.Route]
    private let routes: MusicRoutes
    private let budgets: [String: Int]
    private var budget = SourceBudget()
    /// Catalogs for the companion lookup (empty = no companion).
    private let catalogs: [any MusicCatalogSource]
    private let companions: MusicCompanionFinder?
    /// Optional stream verifier (the Range prober). Nil = trust
    /// the provider's answer as-is. Only used when no `prober`
    /// is set — the legacy veto path, kept for the veto tests.
    /// A non-nil result is the veto error the resolver throws
    /// for that route (`.noResource` for a dead address,
    /// `.rateLimited` for a 429 — the latter counts against the
    /// channel's health).
    private let verifier: (@Sendable (URL, [String: String]) async -> SourceError?)?
    /// The detailed prober (nil = unverified; see
    /// `MusicStreamProbe`).
    private let prober: MusicStreamProbe?
    /// Health store the resolver records each route's outcome in
    /// (nil = no recording). Only counting failures (see
    /// `SourceError.countsAgainstChannel`) raise a channel's
    /// failure streak - a song a channel simply lacks never does.
    private let health: SourceHealthStore?
    /// Whether a subscription lists music channels. Without one
    /// only LX Music sources are asked, and when they find
    /// nothing the failure says what is missing rather than what
    /// the last source did (Yingxia `channelsListed`, #979).
    private let channelsListed: Bool
    /// Sources marked "Use Even If Lossy" (Yingxia
    /// `MusicResolver.lossyFirst`, MusicResolution.swift:388,
    /// fed from preferences :426): under Lossless First their
    /// complete lossy stream is wanted at its rank (:511).
    private let lossyFirstProviders: Set<String>

    /// The last selection's candidates with their outcomes (the
    /// Channels sheet's rows): set when a selection starts
    /// (every usable route as `.notTried`), updated by every
    /// attempt as it answers. Companion routes append.
    private var lastAttempts: [ResolveAttempt] = []

    public init(
        providers: [any MusicStreamProvider],
        order: [MusicRoutes.Route],
        budgets: [String: Int] = [:],
        catalogs: [any MusicCatalogSource] = [],
        verifier: (@Sendable (URL, [String: String]) async -> SourceError?)? = nil,
        health: SourceHealthStore? = nil,
        // Default is Self.selectionTimeout (15 s); `Self` cannot
        // be referenced from a default argument expression.
        selectionTimeout: TimeInterval = 15,
        routes: MusicRoutes? = nil,
        prober: MusicStreamProbe? = nil,
        channelsListed: Bool = true,
        lossyFirstProviders: Set<String> = []
    ) {
        var byID: [String: any MusicStreamProvider] = [:]
        for provider in providers { byID[provider.id] = provider }
        self.providers = byID
        self.order = order
        self.routes = routes ?? MusicRoutes(order: order, primaries: order.count)
        self.budgets = budgets
        self.catalogs = catalogs
        self.companions = catalogs.isEmpty ? nil : MusicCompanionFinder(catalogs: catalogs)
        self.verifier = verifier
        self.prober = prober
        self.health = health
        self.channelsListed = channelsListed
        self.lossyFirstProviders = lossyFirstProviders
        self.timeout = selectionTimeout
    }

    /// Companion lookup for 音源优选's tier table: a
    /// platform the song has no ID for is searched by
    /// title + first artist and joined only on a
    /// same-recording match, so its section can ask
    /// tiers instead of showing the grey line (Jack
    /// 2026-12-21 未做全做）. Nil when nothing wider.
    public func widenedTrack(_ track: PlaylistTrack) async -> PlaylistTrack? {
        guard let companions else { return nil }
        return await companions.find(track)
    }

    /// A song that channels turned down only because their
    /// request budgets ran out plays once the budgets free up, a
    /// few seconds to a few minutes later. Skipping it, as before,
    /// spent three songs in a row on the same wait and then
    /// stopped the queue (#1309). How long to wait before asking
    /// again, or nil to treat it as any other failure: the wait
    /// would be too long, or the song already waited
    /// `budgetRetries` times (Yingxia `MusicQueue.budgetWait`,
    /// `MusicQueue.swift:104-111`).
    public static let longestBudgetWait: TimeInterval = 90
    public static let budgetRetries = 2
    public static func budgetWait(after until: Date?, retries: Int, now: Date = Date()) -> TimeInterval? {
        guard retries < budgetRetries else { return nil }
        // A channel that gave no time is asked again after half a minute.
        let wait = max(2, (until ?? now.addingTimeInterval(30)).timeIntervalSince(now) + 1)
        return wait <= longestBudgetWait ? wait : nil
    }

    /// Whether the queue moves on after a failure (Yingxia
    /// `MusicQueue.skipsAfterFailure`,
    /// `MusicQueue.swift:95-98`): a `.noChannels` failure with
    /// nothing asked stops at once — there is nothing to advance
    /// to. Any other failure advances, until the consecutive
    /// threshold stops the queue.
    public static func skipsAfterFailure(_ error: SourceError, channelsAsked: Bool) -> Bool {
        error != .noChannels || channelsAsked
    }

    /// The last selection's candidates with their outcomes, in
    /// subscription order (the Channels sheet's rows). Empty
    /// before the first selection.
    public func lastResolveAttempts() -> [ResolveAttempt] { lastAttempts }

    /// Record one route's outcome in `lastAttempts` (called by
    /// the wave loop for every attempt; a companion route that
    /// was not a candidate appends a row).
    private func recordAttempt(provider: String, platform: MusicPlatform, songID: String, outcome: ResolveAttempt.Outcome) {
        if let index = lastAttempts.firstIndex(where: { $0.provider == provider && $0.platform == platform && $0.songID == songID }) {
            lastAttempts[index].outcome = outcome
        } else {
            lastAttempts.append(ResolveAttempt(provider: provider, platform: platform, songID: songID, outcome: outcome))
        }
    }

    /// The health key for a route (Yingxia `MusicHealth.key`,
    /// `MusicSourceHealth.swift:55`): provider, platform,
    /// operation. The old flat `"channel:<id>"` / `"lx:<id>"` /
    /// `"ext:<id>"` keys go stale in the persisted file and are
    /// ignored.
    private static func healthKey(provider: String, platform: MusicPlatform) -> String {
        "\(provider)|\(platform.rawValue)|resolve"
    }

    /// The budget service a provider draws from: all LX sources
    /// share one `"lx"` budget (Yingxia `MusicSourceHealth.swift:34`,
    /// `admit("lx")` at `MusicLXSources.swift:425`); channels draw
    /// from their own id.
    private static func budgetService(for providerID: String) -> String {
        providerID.hasPrefix("lx:") ? "lx" : providerID
    }

    /// Requests left in a service's budget (unlimited when the
    /// service has no budget configured).
    private func budgetRemaining(_ service: String) -> Int {
        guard let limit = budgets[service] else { return Int.max }
        return budget.remaining(service: service, limit: limit)
    }

    // MARK: - Selection

    /// Resolve a track to a playable stream.
    ///
    /// - Parameters:
    ///   - trackIDs: the track's song IDs by platform (its
    ///     `catalogIDs` plus its primary platform ID).
    ///   - track: the track itself, when known. Providers that
    ///     need more than an ID (LX sources need the title and
    ///     artist for `musicInfo`) receive it; the companion
    ///     lookup also needs it.
    ///   - preference: the quality to ask for (lossless first,
    ///     lossless only, or a lossy tier).
    ///   - key: the user-entered key for keyed channels (HYW).
    ///   - disabledProviders: channel ids the user switched off.
    ///   - preferredProvider: when set (the Channels sheet's
    ///     "switch channel"), routes of that provider are asked
    ///     first — Yingxia `music.choose(candidate)`.
    ///   - hedgeSlowLX: when true (only for `losslessOnly`, as
    ///     Yingxia passes it), a lone channel slow to answer
    ///     gets one matched catalog's channel beside it after
    ///     1,250 ms.
    ///   - cache: addresses resolved during this playback, so a
    ///     re-select (per-song quality, recovery) reuses them.
    /// - Returns: the best stream found: the first complete
    ///   stream of the wanted kind, else the best found by
    ///   completeness, losslessness and format.
    /// - Throws: `.noChannels` when no provider exists at all,
    ///   `.noResource` when providers exist but none has an ID
    ///   for the song, the soonest rate limit when every route
    ///   failed on one, else the ranked summary error, or
    ///   `.timeout` past the deadline.
    public func select(
        trackIDs: [MusicPlatform: String],
        track: PlaylistTrack? = nil,
        preference: MusicQualityPreference,
        key: String,
        disabledProviders: Set<String> = [],
        preferredProvider: String? = nil,
        hedgeSlowLX: Bool = false,
        cache: MusicStreamCache = MusicStreamCache(),
        // 优先全景声 beside the tier, never instead of it
        // (Coda QualityRace.Goal, AudioSourceResolver.swift
        // :370-393): a true sky answer wins at once, every
        // other answer is judged by the slider tier.
        preferSpatial: Bool = false
    ) async throws -> ResolvedSource {
        let deadline = Date().addingTimeInterval(timeout)
        // Coda spatialWindow (AudioSourceResolver.swift:315):
        // with a playable answer in hand, spatial hunting
        // stops 3 s in instead of draining every channel.
        let spatialDeadline = Date().addingTimeInterval(3)
        // Coda QualityRace.window (AudioSourceResolver.swift:313):
        // a playable answer below the wanted tier waits at most
        // 6 s for a better one, then plays. Without it the tier
        // race drained every slow channel (each up to its 8 s
        // cap, 15 s budget) before the best in hand could sound
        // — the many-seconds switch Jack reported.
        let raceWindowDeadline = Date().addingTimeInterval(6)
        let quality = preference.requested
        // Usable routes, in subscription order: a provider that
        // exists, covers the platform, has an ID for it, and is
        // not disabled. A chosen channel goes first (the Channels
        // sheet's switch); the rest keep subscription order.
        var list = candidates(for: trackIDs, disabledProviders: disabledProviders)
        if let preferredProvider {
            list.sort { ($0.provider == preferredProvider) && ($1.provider != preferredProvider) }
        }
        var (queue, cooling) = await pending(list, asked: [])
        // No channel that is on serves the song's own catalog:
        // the same recording is looked for in the catalogs whose
        // channels are on before giving up (Yingxia
        // `MusicResolution.swift:360-372`, #5297). It used to
        // fail here at once, before the lookup below could run.
        var currentIDs = trackIDs
        var currentTrack = track
        var lookedFirst = false
        if queue.isEmpty, list.isEmpty, let track, let companions,
           companions.catalogs.contains(where: { catalog in
               trackIDs[catalog.platform] == nil && providers.values.contains { $0.platforms.contains(catalog.platform) }
           }) {
            lookedFirst = true
            let timeout = min(Self.companionLookupTimeout, deadline.timeIntervalSinceNow - 1.5)
            if timeout >= 0.5, let more = await companions.find(track, timeout: timeout),
               more.allSongIDs.count > track.allSongIDs.count {
                currentIDs = more.allSongIDs
                currentTrack = more
                (queue, cooling) = await pending(candidates(for: currentIDs, disabledProviders: disabledProviders), asked: [])
            }
        }
        // The Channels sheet's rows start as "not tried" — set
        // before the guard below, so a selection that throws
        // before asking (no providers, no IDs) still leaves the
        // rows empty instead of stale from the previous song.
        lastAttempts = list.map {
            ResolveAttempt(provider: $0.provider, platform: $0.platform, songID: $0.songID, outcome: .notTried)
        }
        guard !queue.isEmpty else {
            if !channelsListed { throw SourceError.noChannels }
            throw providers.isEmpty ? SourceError.noChannels : SourceError.noResource
        }
        var found: [Found] = [], failures: [SourceError] = [], order = 0
        var askedIDs = Set<String>()
        var directFailed = false
        // YouTube direct first (Jack 2026-12-14): a YouTube
        // plugin song plays from YouTube itself; only when
        // that fails does the name get matched against the
        // other sources below. Without this the lossy direct
        // stream was held as "not wanted" under a lossless
        // preference while the companion lookup matched the
        // title elsewhere — slow, and sometimes another
        // recording won. Lossless-only still skips direct
        // (YouTube can never satisfy it), and an explicit
        // channel choice still wins.
        if preference != .losslessOnly,
           preferredProvider == nil || preferredProvider == "plugin:youtube",
           let direct = queue.first(where: {
               // Cooling must not demote direct-first: after
               // a few failures the route cools, direct was
               // skipped, and every later song went to title
               // matching first (Jack 2026-12-20).
               $0.provider == "plugin:youtube" && $0.songID.hasPrefix("youtube\u{1}")
           }) {
            queue.removeAll { $0.id == direct.id }
            let (_, result, _) = await attempt(
                direct, track: currentTrack, quality: quality,
                timeout: max(0.5, deadline.timeIntervalSinceNow), cache: cache, key: key)
            askedIDs.insert(direct.id)
            switch result {
            case .success(let (stream, probe)):
                recordAttempt(provider: direct.provider, platform: direct.platform,
                              songID: direct.songID, outcome: .succeeded(format: stream.claimedQuality))
                return selection(Found(candidate: direct, stream: stream, probe: probe, order: 0),
                                 untried: queue, preference: preference)
            case .failure(let error):
                recordAttempt(provider: direct.provider, platform: direct.platform,
                              songID: direct.songID, outcome: .failed(error))
                if error == .cancelled { throw SourceError.cancelled }
                directFailed = true
                failures.append(error)
                // Direct failed and nothing else is queued:
                // match the name in the other catalogs now
                // (the lookedFirst path above only runs when
                // no route existed at all).
                if queue.isEmpty, let track = currentTrack, let companions {
                    let timeout = min(Self.companionLookupTimeout, deadline.timeIntervalSinceNow - 1.5)
                    if timeout >= 0.5, let more = await companions.find(track, timeout: timeout),
                       more.allSongIDs.count > currentIDs.count {
                        currentIDs = more.allSongIDs
                        currentTrack = more
                        (queue, cooling) = await pending(
                            candidates(for: currentIDs, disabledProviders: disabledProviders),
                            asked: askedIDs)
                    }
                }
            }
        }
        // A song from an album or a playlist lists one catalog, so
        // only that catalog's channels can play it. The same
        // recording in the other catalogs is looked for alongside
        // them once they have had `companionLookupDelay` without an
        // answer, or at once when none is left to ask (Yingxia
        // `MusicResolution.swift:383-400`, #2505). A channel that
        // answers first cancels it before it asks any catalog.
        let looked = MusicLookupGate()
        let wider: Task<PlaylistTrack?, Never>? = lookedFirst ? nil : companions.map { finder in
            Task {
                defer { looked.markDone() }
                let due = Date().addingTimeInterval(Self.companionLookupDelay)
                while !looked.isOpen, Date() < due {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return nil }
                }
                // Inside the budget, however late it starts (#2531).
                let timeout = min(Self.companionLookupTimeout, deadline.timeIntervalSinceNow - 1.5)
                guard !Task.isCancelled, timeout >= 0.5, let track else { return nil }
                return await finder.find(track, timeout: timeout)
            }
        }
        // Direct already failed: matching starts now, not
        // after the companion delay.
        if directFailed { looked.open() }
        defer { wider?.cancel() }
        var widened = wider == nil, armedParallel = false

        while !queue.isEmpty {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0.5 else { break }
            // Coda starts every platform + custom entry at
            // once (PlaybackSourceResolver.resolveRace
            // :330-360) and only then applies the spatial
            // window. Aloha's serial waves let an LX 无损
            // answer land first and the 3 s spatial break
            // fired before the Apple plugin holding 母带
            // was ever asked (Jack 2026-12-21). Tier picks
            // therefore race the whole queue below, and
            // neither break may cut off unasked channels.
            let tierRace = preference == .hires
                || preference == .master || preference == .highest
            if preferSpatial, !tierRace, !found.isEmpty, Date() > spatialDeadline { break }
            if Task.isCancelled { throw SourceError.cancelled }
            if !tierRace, !found.isEmpty, let first = queue.first, cooling.contains(first) { break }
            // Each catalog's primary channel runs alongside the
            // other's; a fallback, or a channel cooling down, only
            // runs alone, after what came before it failed
            // (Yingxia `MusicResolution.swift:404-408`).
            // ADAPTATION: when the queue's head is an LX route, the
            // wave is the whole run of consecutive LX routes — Jack's
            // parallel-LX decision ("parallel, fastest wins",
            // 2026-12-09 08:41 HST; all 16 sources usable, no
            // 3-session cap). Only `ext:` routes stay serial
            // fallbacks.
            let wave: [MusicCandidate]
            if tierRace {
                // Whole-queue race (Coda QualityRace.run,
                // AudioSourceResolver.swift:440-470): the
                // first true 母带/Hi-Res answer wins and
                // cancels the rest; below-tier answers are
                // held as fallback while every channel —
                // official plugins included — is asked.
                wave = queue
            } else if routes.isPrimary(queue[0].route) && !cooling.contains(queue[0]) {
                let together = queue.prefix(Self.parallel).prefix { routes.isPrimary($0.route) && !cooling.contains($0) }
                wave = Array(together)
            } else if queue[0].provider.hasPrefix("lx:") {
                var group: [MusicCandidate] = [queue[0]]
                for next in queue.dropFirst() {
                    guard next.provider.hasPrefix("lx:") else { break }
                    group.append(next)
                }
                wave = group
            } else {
                wave = [queue[0]]
            }
            queue.removeFirst(wave.count)
            // (1.0.129) The LX wave races every source at once
            // (Jack's parallel decision), but the shared "lx"
            // budget is charged ONCE for the wave, not once per
            // source: Yingxia asks its sources in turn (at most
            // two racing, `MusicLXSources.swift:514-562`), so one
            // song costs it one or two lookups of the 60; charging
            // all sixteen here exhausted the budget in about four
            // song switches and playback stopped (Jack,
            // 2026-12-11). A refused wave is skipped whole — the
            // routes after it (ext, cooling) still get their turn.
            let lxWave = wave.contains { $0.provider.hasPrefix("lx:") }
            if lxWave, let limit = budgets["lx"] {
                if Task.isCancelled { throw SourceError.cancelled }
                do {
                    try budget.admit(service: "lx", limit: limit)
                } catch let error as SourceError {
                    for candidate in wave {
                        askedIDs.insert(candidate.id)
                        recordAttempt(provider: candidate.provider, platform: candidate.platform, songID: candidate.songID, outcome: .failed(error))
                    }
                    failures.append(error)
                    continue
                }
            }
            let askingIDs = currentIDs
            let askingTrack = currentTrack
            let first = wave[0]
            let checked = askedIDs.union(wave.map(\.id))
            let lookup = widened ? nil : wider
            let knownAlternate = queue.contains { $0.platform != first.platform && !cooling.contains($0) }
            let mayFindAlternate = lookup != nil && companions?.catalogs.contains { catalog in
                catalog.platform != first.platform && askingIDs[catalog.platform] == nil && providers.values.contains { $0.platforms.contains(catalog.platform) }
            } == true
            // Lossless Only: a channel running alone (a cooling one
            // too) that is slow to answer gets one matched catalog's
            // channel beside it after `parallelCatalogDelay` (Yingxia
            // `MusicResolution.swift:416-420`). `parallel` is 2, so
            // the `parallel > 1` check is trivially true.
            let parallelCatalog = hedgeSlowLX && preference.wantsLossless && wave.count == 1 && !armedParallel &&
                (knownAlternate || mayFindAlternate)
            armedParallel = armedParallel || parallelCatalog
            let winner: (Found, PlaylistTrack?)? = await withTaskGroup(of: WaveEvent.self) { group in
                for candidate in wave {
                    group.addTask {
                        defer { if parallelCatalog { looked.finishPrimary() } }
                        return .reply(await self.attemptPreferred(candidate, track: askingTrack, quality: quality, timeout: remaining, cache: cache, key: key, budgetPreAdmitted: lxWave, preferSpatial: preferSpatial))
                    }
                }
                let raceWindow = tierRace || preferSpatial
                    || preference == .losslessPreferred
                if raceWindow {
                    // Coda QualityRace window/spatialWindow
                    // (AudioSourceResolver.swift:313-315): the
                    // best playable answer plays when the window
                    // passes instead of draining every slow
                    // channel first.
                    let windowEnd = preferSpatial ? spatialDeadline : raceWindowDeadline
                    group.addTask {
                        let left = windowEnd.timeIntervalSinceNow
                        if left > 0 {
                            try? await Task.sleep(for: .seconds(left))
                        }
                        return .windowEnded
                    }
                }
                // Coda catchUp (PlaybackSourceResolver.swift:117,
                // QualityRace.run :518-521): once the platform
                // entries have all answered and one plays, the
                // custom sources get 2.5 s more to beat it.
                let leadIDs = Set(wave.filter { $0.provider.hasPrefix("plugin:") }.map(\.id))
                if parallelCatalog {
                    group.addTask {
                        guard let pick = await self.parallelPick(askingIDs, track: askingTrack, first: first, excluding: checked, deadline: deadline, lookup: lookup, gate: looked, wakeEarly: preference == .losslessOnly && mayFindAlternate, disabledProviders: disabledProviders) else { return .unavailable }
                        return .ready(pick: pick.candidate, alternateTrack: pick.track)
                    }
                }
                var startedAlternate = false
                var leadAnswered = Set<String>()
                var catchUpArmed = false
                for await event in group {
                    if case .ready(let pick, let alternateTrack) = event, !Task.isCancelled {
                        startedAlternate = true
                        group.addTask { await self.parallelAttempt((candidate: pick, track: alternateTrack), alongside: first, quality: quality, deadline: deadline, cache: cache, key: key) }
                    }
                    var windowDone = false
                    if case .windowEnded = event { windowDone = true }
                    if case .spatialWindowEnded = event { windowDone = true }
                    if windowDone {
                        // Window passed with a playable answer in
                        // hand: it plays (Coda QualityRace.run
                        // :536). Nothing playable yet: keep
                        // waiting for the channels still out.
                        let usable = Self.usable(found, for: preference)
                        if let best = usable.min(by: { better($0, than: $1, preference: preference, preferSpatial: preferSpatial) }) {
                            group.cancelAll(); return (best, nil)
                        }
                        continue
                    }
                    guard case .reply(let (candidate, result, _), let alternateTrack) = event else { continue }
                    switch result {
                    case .success(let (stream, probe)):
                        askedIDs.insert(candidate.id)
                        recordAttempt(provider: candidate.provider, platform: candidate.platform, songID: candidate.songID, outcome: .succeeded(format: stream.claimedQuality))
                        let item = Found(candidate: candidate, stream: stream, probe: probe, order: order); order += 1
                        found.append(item)
                        // The wanted kind of audio, complete:
                        // nothing left to compare. A marked
                        // "Use Even If Lossy" source's complete
                        // lossy stream is wanted under Lossless
                        // First only (Yingxia
                        // MusicResolution.swift:511); Lossless
                        // Only still takes only lossless.
                        let marked = lossyFirstProviders.contains(candidate.provider)
                            || stream.lossyFirstAccepted
                        // A tier pick （母带/Hi-Res/最高/全景声）
                        // is only "wanted" when the answer
                        // really is that tier: any complete
                        // lossless stream winning at once is
                        // how a 母带 ask played 无损 while
                        // another channel held 母带 (Jack
                        // 2026-12-21). Below-tier answers stay
                        // in `found` as the fallback best.
                        let claim = (stream.claimedQuality ?? "").lowercased()
                        let isSpatialClaim = Self.isSpatialClaim(claim)
                        let tierMet: Bool
                        switch preference {
                        case .master, .highest:
                            tierMet = claim.contains("master") || claim.contains("母带")
                        case .hires:
                            tierMet = claim.contains("master") || claim.contains("母带")
                                || claim.contains("hires") || claim.contains("hi-res")
                                || (probe.format.bitDepth ?? 16) > 16
                                || (probe.format.sampleRate ?? 44_100) > 48_000
                        case .spatial:
                            tierMet = isSpatialClaim
                        case .effect:
                            tierMet = claim.contains("jyeffect")
                                || claim.contains("臻音")
                        default:
                            tierMet = true
                        }
                        // Coda Goal.meets (AudioSourceResolver
                        // .swift:391-394): with spatial wanted,
                        // only sky wins at once; a 母带 answer
                        // is held as best while the spatial
                        // window runs, then plays.
                        let wanted: Bool
                        if preferSpatial && isSpatialClaim {
                            wanted = true
                        } else if preferSpatial && preference != .spatial {
                            wanted = false
                        } else {
                            wanted = preference.wantsLossless
                                ? tierMet && (probe.format.isLossless
                                    || (preference == .losslessPreferred && marked))
                                : !probe.format.isLossless
                        }
                        if wanted && probe.completeness == .complete { group.cancelAll(); return (item, alternateTrack) }
                    case .failure(let error):
                        askedIDs.insert(candidate.id)
                        recordAttempt(provider: candidate.provider, platform: candidate.platform, songID: candidate.songID, outcome: .failed(error))
                        failures.append(error)
                        // A cancelled selection stops here — it
                        // must not drain the queue wave by wave.
                        if error == .cancelled { group.cancelAll(); return nil }
                    }
                    if leadIDs.contains(candidate.id) { leadAnswered.insert(candidate.id) }
                    if raceWindow, !catchUpArmed, !leadIDs.isEmpty, leadAnswered.count >= leadIDs.count,
                       !Self.usable(found, for: preference).isEmpty {
                        catchUpArmed = true
                        group.addTask {
                            try? await Task.sleep(for: .seconds(2.5))
                            return .windowEnded
                        }
                    }
                    if parallelCatalog, !startedAlternate { group.cancelAll(); return nil }
                }
                return nil
            }
            if let (winner, alternateTrack) = winner {
                let asked = askedIDs
                if let alternateTrack {
                    // The matched catalog won: the cancelled first
                    // channel and the other matched catalogs stay
                    // for recovery.
                    let known = await pending(candidates(for: alternateTrack.allSongIDs, disabledProviders: disabledProviders), asked: asked).queue
                    let untried = await companionChannels(after: known, lookup: lookup, done: looked.isDone, track: alternateTrack, asked: asked)
                    return selection(winner, untried: untried, preference: preference)
                }
                let untried = await companionChannels(after: queue, lookup: lookup, done: looked.isDone, track: currentTrack, asked: asked)
                return selection(winner, untried: untried, preference: preference)
            }
            if Task.isCancelled { throw SourceError.cancelled }
            // Nothing wanted yet: once the lookup is back, or when
            // nothing else is left to ask, the other catalogs'
            // channels join, their first choices before this
            // catalog's fallbacks, as for a song found in every
            // catalog. The lookup stays inside the budget, so a
            // failing song never outruns iOS's background grace
            // (#2531).
            if !widened, !Task.isCancelled, let wider, queue.isEmpty || looked.isDone {
                widened = true
                looked.open()
                if let more = await wider.value, more.allSongIDs.count > currentIDs.count {
                    currentIDs = more.allSongIDs
                    currentTrack = more
                    (queue, cooling) = await pending(candidates(for: currentIDs, disabledProviders: disabledProviders), asked: askedIDs)
                }
            }
        }
        if Task.isCancelled { throw SourceError.cancelled }
        let usable = Self.usable(found, for: preference)
        guard let best = usable.min(by: { better($0, than: $1, preference: preference, preferSpatial: preferSpatial) }) else {
            if !found.isEmpty { throw SourceError.notLossless }
            // A channel that only ran out of requests answers again
            // soon: say so, so the player waits rather than
            // skipping, here or in the other catalog's channels
            // (#1309).
            if let limited = Self.soonestLimit(failures) { throw limited }
            if !channelsListed { throw SourceError.noChannels }
            throw Self.summary(failures, budgetSpent: !queue.isEmpty)
        }
        let untried = await companionChannels(after: queue, lookup: widened ? nil : wider, done: looked.isDone, track: currentTrack, asked: askedIDs)
        return selection(best, untried: untried, preference: preference)
    }

    /// The old quality + requiresLossless signature, kept for the
    /// download path and the tests that pin it: it maps onto the
    /// preference form (`losslessOnly` when the tier refuses lossy,
    /// else the tier itself — `lossless` asks lossless first).
    public func select(
        trackIDs: [MusicPlatform: String],
        track: PlaylistTrack? = nil,
        quality: MusicAudioQuality,
        key: String,
        disabledProviders: Set<String> = [],
        requiresLossless: Bool = false,
        preferredProvider: String? = nil
    ) async throws -> ResolvedSource {
        let preference: MusicQualityPreference
        if requiresLossless { preference = .losslessOnly }
        else {
            switch quality {
            case .lossless: preference = .losslessPreferred
            case .hires: preference = .hires
            case .jyeffect: preference = .effect
            case .jymaster: preference = .master
            case .sky: preference = .spatial
            case .higher: preference = .higher
            case .high: preference = .high
            case .standard: preference = .standard
            }
        }
        return try await select(trackIDs: trackIDs, track: track, preference: preference, key: key, disabledProviders: disabledProviders, preferredProvider: preferredProvider)
    }

    // MARK: - Candidates

    /// The routes to ask for a track's IDs, in subscription
    /// order: a provider that exists, covers the platform, has
    /// an ID for it, and is not disabled (Yingxia
    /// `MusicResolver.candidates`, `MusicResolution.swift:340-348`).
    /// (Yingxia appends an extension candidate for an `.ext` song
    /// here; Aloha's ext routes already sit in `order`, so there
    /// is nothing to append.)
    private func candidates(for trackIDs: [MusicPlatform: String], disabledProviders: Set<String> = []) -> [MusicCandidate] {
        var listed: [MusicCandidate] = []
        for route in order {
            guard !disabledProviders.contains(route.provider),
                  let songID = trackIDs[route.platform],
                  let provider = providers[route.provider],
                  provider.platforms.contains(route.platform) else { continue }
            listed.append(MusicCandidate(route: route, songID: songID))
        }
        return listed
    }

    /// The channels to ask for a candidate list, leaving out
    /// those in `asked`: those whose channel is cooling down
    /// after failures come last, and `cooling` lists them
    /// (Yingxia `MusicResolver.pending`,
    /// `MusicResolution.swift:566-575`). A cooling channel is
    /// only asked when nothing else is left: one probe, after
    /// the others.
    private func pending(_ list: [MusicCandidate], asked: Set<String>) async -> (queue: [MusicCandidate], cooling: [MusicCandidate]) {
        var ready: [MusicCandidate] = [], cooling: [MusicCandidate] = []
        for candidate in list where !asked.contains(candidate.id) {
            let key = Self.healthKey(provider: candidate.provider, platform: candidate.platform)
            if let health, await health.failing(key) { cooling.append(candidate) } else { ready.append(candidate) }
        }
        return (ready + cooling, cooling)
    }

    /// The song's channels left untried, then the other catalogs'
    /// channels for it when the lookup is already back. A song's
    /// own channel answering after the lookup had found the song
    /// elsewhere dropped what it found: when that stream then
    /// gave no sound, the player had no other channel to move to
    /// and skipped the song (Yingxia `companionChannels`,
    /// `MusicResolution.swift:553-561`, #4837).
    private func companionChannels(after untried: [MusicCandidate], lookup: Task<PlaylistTrack?, Never>?, done: Bool, track: PlaylistTrack?, asked: Set<String>) async -> [MusicCandidate] {
        guard done, let lookup, let track, let more = await lookup.value, more.allSongIDs.count > track.allSongIDs.count else { return untried }
        return untried + (await pending(candidates(for: more.allSongIDs), asked: asked.union(untried.map(\.id)))).queue
    }

    // MARK: - Attempts

    private struct Found: Sendable {
        var candidate: MusicCandidate
        var stream: ResolvedSourceStream
        var probe: MusicProbeResult
        var order: Int
    }

    private typealias Attempt = (MusicCandidate, Result<(ResolvedSourceStream, MusicProbeResult), SourceError>, Double)

    private enum WaveEvent: Sendable {
        case ready(pick: MusicCandidate, alternateTrack: PlaylistTrack?)
        case reply(Attempt, alternateTrack: PlaylistTrack? = nil)
        case unavailable
        case spatialWindowEnded
        case windowEnded
    }

    /// What can play: only lossless for lossless-only; for a
    /// lossy preference, lossy streams, with lossless kept as a
    /// fallback for a channel that ignored the request (Yingxia
    /// `MusicResolver.usable`, `MusicResolution.swift:578-587`).
    private static func usable(_ found: [Found], for preference: MusicQualityPreference) -> [Found] {
        switch preference {
        case .losslessOnly: return found.filter(\.probe.format.isLossless)
        case .losslessPreferred, .hires, .master, .highest, .spatial, .effect: return found
        case .high, .higher, .standard:
            let lossy = found.filter { !$0.probe.format.isLossless }
            return lossy.isEmpty ? found : lossy
        }
    }

    /// Complete first, then the kind of audio asked for, then the
    /// best within it, then what answered first (Yingxia
    /// `MusicResolver.better`, `MusicResolution.swift:611-630`).
    private func better(_ a: Found, than b: Found, preference: MusicQualityPreference, preferSpatial: Bool = false) -> Bool {
        func key(_ found: Found) -> [Int] {
            let format = found.probe.format
            let complete = found.probe.completeness == .complete ? 0 : 1
            switch preference {
            case .hires, .master, .highest, .spatial, .effect:
                // Coda preference() (PlaybackSourcePicker
                // .swift:551-569): master/effect/spatial
                // share the top rank; spatial wins that
                // rank only when preferred, else master.
                let claim = (found.stream.claimedQuality ?? "").lowercased()
                let isSpatial = claim.contains("sky") || claim.contains("spatial")
                    || claim.contains("atmos") || claim.contains("dolby") || claim.contains("全景")
                let isMaster = claim.contains("master") || claim.contains("母带")
                let isEffect = claim.contains("jyeffect") || claim.contains("臻音")
                let top: Int
                if preference == .spatial || preferSpatial { top = isSpatial ? 0 : isMaster ? 1 : 2 }
                else if preference == .effect { top = isEffect ? 0 : isMaster ? 1 : 2 }
                else if preference == .master { top = isMaster ? 0 : isSpatial ? 2 : 1 }
                else { top = isMaster ? 0 : isSpatial ? 2 : 1 }
                return [complete, format.isLossless ? 0 : 1, top,
                        -(format.bitDepth ?? 0), -(format.sampleRate ?? 0),
                        -(format.bitrate ?? 0), found.order]
            case .losslessPreferred, .losslessOnly:
                // A marked source's complete lossy stream ranks
                // with lossless at its play-order place under
                // Lossless First (Yingxia :511; its `best()` is
                // the highest-ranked wanted stream): when either
                // side is such a stream, route rank decides
                // before format. Unmarked, the key is unchanged.
                let markedLossy = preference == .losslessPreferred
                    && !format.isLossless && complete == 0
                    && (lossyFirstProviders.contains(found.candidate.provider)
                        || found.stream.lossyFirstAccepted)
                let wantedKind = format.isLossless || markedLossy
                let rank = order.firstIndex { $0.provider == found.candidate.provider && $0.platform == found.candidate.platform } ?? .max
                return [complete, wantedKind ? 0 : 1,
                        markedLossy || (format.isLossless && preference == .losslessPreferred && !lossyFirstProviders.isEmpty) ? rank : 0,
                        format.isLossless ? 0 : 1,
                        -(format.bitDepth ?? 0), -(format.sampleRate ?? 0), -(format.bitrate ?? 0), found.order]
            case .high:
                return [complete, format.isLossless ? 1 : 0,
                        -(format.bitrate ?? 0), -(format.sampleRate ?? 0), found.order]
            case .higher:
                // Nearest 192k, at-or-below first (Coda
                // preferredSongURL best at or below tier).
                let rate = format.bitrate ?? 0
                return [complete, format.isLossless ? 1 : 0,
                        rate == 0 ? 2 : rate <= 192 ? 0 : 1,
                        rate <= 192 ? -rate : rate, found.order]
            case .standard:
                // The lightest stream wins, and one whose rate the
                // header stated beats an unknown one.
                return [complete, format.isLossless ? 1 : 0, format.bitrate == nil ? 1 : 0, format.bitrate ?? 0, found.order]
            }
        }
        return key(a).lexicographicallyPrecedes(key(b))
    }

    /// The rate limit that ends first among `errors`, or nil when
    /// no channel was limited (Yingxia `soonestLimit`,
    /// `MusicResolution.swift:632-639`).
    static func soonestLimit(_ errors: [SourceError]) -> SourceError? {
        let limits = errors.compactMap { error -> Date?? in
            if case .rateLimited(let until) = error { return .some(until) }
            return nil
        }
        guard !limits.isEmpty else { return nil }
        return .rateLimited(until: limits.compactMap { $0 }.min())
    }

    /// The failure that best explains why nothing played (Yingxia
    /// `summary`, `MusicResolution.swift:641-653`).
    static func summary(_ errors: [SourceError], budgetSpent: Bool) -> SourceError {
        let ranked: [(SourceError) -> Bool] = [
            { if case .network = $0 { true } else { false } },
            { if case .rateLimited = $0 { true } else { false } },
            { $0 == .upstreamRisk }, { $0 == .authRequired },
            { if case .preview = $0 { true } else { false } },
            { if case .differentRecording = $0 { true } else { false } },
            { if case .unsupportedFormat = $0 { true } else { false } },
            { $0 == .timeout }, { if case .invalidResponse = $0 { true } else { false } },
        ]
        for matches in ranked { if let error = errors.first(where: matches) { return error } }
        return budgetSpent ? .timeout : .noResource
    }

    /// One route: budget, provider, probe. Throws the provider's
    /// error, `.rateLimited` when the budget refuses (with its
    /// `until` kept), `.preview` / `.differentRecording` /
    /// `.notLossless` when the probe says the stream is not the
    /// song at this quality. The track is passed through (LX
    /// providers need it for `musicInfo`); the default provider
    /// overload ignores it. Each quality gets its own cached
    /// address: a lossless resolution is no stand-in for a 128
    /// kbps request (Yingxia `MusicResolver.attempt`,
    /// `MusicResolution.swift:655-717`).
    /// A claim naming the spatial mix (Coda served == .sky,
    /// PlaybackSourceResolver.swift:128).
    static func isSpatialClaim(_ claim: String) -> Bool {
        let text = claim.lowercased()
        return text.contains("sky") || text.contains("spatial")
            || text.contains("atmos") || text.contains("dolby")
            || text.contains("全景")
    }

    /// One candidate asked the Coda way when 优先全景声 is
    /// on: an official platform plugin is asked for the
    /// spatial mix alone first and only a true sky answer
    /// is taken from that ask; anything else falls through
    /// to the slider tier's own ask on the same candidate
    /// (Coda official(), PlaybackSourceResolver.swift
    /// :124-136). An LX route is asked the same way: its
    /// spatial tokens come before the ladder when the mix
    /// is wanted (CustomAudioSource.tokens(for:spatial:),
    /// CustomAudioSource.swift:476-482), and only a true
    /// spatial claim is taken from that ask. Without
    /// this, "sky" was the only ask and a plugin holding
    /// 母带 answered Hi-Res (Jack 2026-12-21).
    private func attemptPreferred(
        _ candidate: MusicCandidate,
        track: PlaylistTrack?,
        quality: MusicAudioQuality,
        timeout: TimeInterval,
        cache: MusicStreamCache,
        requireCompleteLossless: Bool = false,
        key: String,
        budgetPreAdmitted: Bool = false,
        preferSpatial: Bool,
        lxToken: LXQuality? = nil
    ) async -> Attempt {
        // An exact-token pin ask is the ask itself; no
        // spatial pre-ask rides it.
        if let lxToken {
            return await attempt(candidate, track: track, quality: quality,
                                 timeout: timeout, cache: cache,
                                 requireCompleteLossless: requireCompleteLossless,
                                 key: key, budgetPreAdmitted: budgetPreAdmitted,
                                 lxToken: lxToken)
        }
        guard preferSpatial, quality != .sky,
              candidate.provider.hasPrefix("plugin:")
                || candidate.provider.hasPrefix("lx:") else {
            return await attempt(candidate, track: track, quality: quality,
                                 timeout: timeout, cache: cache,
                                 requireCompleteLossless: requireCompleteLossless,
                                 key: key, budgetPreAdmitted: budgetPreAdmitted)
        }
        let start = Date()
        let spatial = await attempt(candidate, track: track, quality: .sky,
                                    timeout: timeout, cache: cache,
                                    requireCompleteLossless: requireCompleteLossless,
                                    key: key, budgetPreAdmitted: budgetPreAdmitted)
        if case .success(let (stream, _)) = spatial.1,
           Self.isSpatialClaim(stream.claimedQuality ?? "") {
            return spatial
        }
        if Task.isCancelled { return spatial }
        let left = timeout - Date().timeIntervalSince(start)
        guard left > 0.5 else { return spatial }
        let slider = await attempt(candidate, track: track, quality: quality,
                                   timeout: left, cache: cache,
                                   requireCompleteLossless: requireCompleteLossless,
                                   key: key, budgetPreAdmitted: budgetPreAdmitted)
        // The slider ask decides (Coda :133-136); its failure
        // still leaves the spatial ask's playable answer.
        if case .failure = slider.1, case .success = spatial.1 {
            return spatial
        }
        return slider
    }

    private func attempt(
        _ candidate: MusicCandidate,
        track: PlaylistTrack?,
        quality: MusicAudioQuality,
        timeout: TimeInterval,
        cache: MusicStreamCache,
        requireCompleteLossless: Bool = false,
        key: String,
        budgetPreAdmitted: Bool = false,
        lxToken: LXQuality? = nil
    ) async -> Attempt {
        let start = Date()
        // Each quality gets its own address; an exact LX
        // token gets its own too (flac24bit is not hires).
        let cacheKey = candidate.id + "|" + quality.rawValue
            + (lxToken.map { "|lx:" + $0.rawValue } ?? "")
        if !requireCompleteLossless, let cached = await cache.get(cacheKey) {
            return (candidate, .success((cached.stream, cached.probe)), 0)
        }
        let healthKey = Self.healthKey(provider: candidate.provider, platform: candidate.platform)
        // A superseded selection spends no budget: cancellation
        // is checked before admitting, as Yingxia checks it
        // before `admit` (`MusicLXSources.swift:345-347`).
        if Task.isCancelled {
            return (candidate, .failure(.cancelled), Date().timeIntervalSince(start))
        }
        // Budget, before asking: one shared "lx" budget for
        // all LX sources; channels draw from their own id.
        // The budget's own rate limit keeps its `until` (G9).
        // A budget refusal is not recorded against the
        // channel's health — the channel was never asked, and
        // cooling it would keep it out long after the budget
        // freed up (Yingxia's LX `address` throws a rate limit
        // before recording, `MusicLXSources.swift:438-446`).
        // The LX wave pre-admits once for the whole wave
        // (1.0.129), so its attempts skip this.
        if !budgetPreAdmitted {
            let service = Self.budgetService(for: candidate.provider)
            if let limit = budgets[service] {
                do {
                    try budget.admit(service: service, limit: limit)
                } catch let error as SourceError {
                    return (candidate, .failure(error), Date().timeIntervalSince(start))
                } catch {
                    return (candidate, .failure(.network(error.localizedDescription)), Date().timeIntervalSince(start))
                }
            }
        }
        do {
            guard let provider = providers[candidate.provider] else { throw SourceError.authRequired }
            // The YouTube direct resolve races three clients
            // over visitorData rounds; on a slow network the
            // flat 8 s cap cut it off and title matching won
            // (Jack 2026-12-20). It gets the selection budget.
            let cap = candidate.provider == "plugin:youtube" ? timeout : min(8, timeout)
            var stream = try await MusicTimeout.withTimeout(cap) {
                if let lxToken {
                    return try await provider.resolveExactLXToken(
                        lxToken, songID: candidate.songID,
                        platform: candidate.platform, track: track)
                }
                return try await provider.resolve(candidate.songID, platform: candidate.platform, track: track, quality: quality, key: key)
            }
            // The channel answered: that is a success for its
            // health, even if the address it gave then proves
            // unplayable — an address that doesn't play is the
            // source's, not the channel's.
            try? await health?.recordSuccess(healthKey)
            let probe = try await playable(stream, track: track, requireCompleteLossless: requireCompleteLossless)
            // Coda labelled (CustomAudioSource.swift:505):
            // a master request served at high resolution is
            // the master tier. Plugins answer a "jymaster"
            // ask with quality "hires" (24 bit) while their
            // qualityOptions table lists 母带 and no Hi-Res
            // row, so the claim never named master, tierMet
            // never fired, and the badge/current row showed
            // Hi-Res with 母带 only marked 最佳 (Jack
            // 2026-12-21). Relabel before ranking/badge.
            if quality == .jymaster, probe.format.isLossless {
                let claim = (stream.claimedQuality ?? "").lowercased()
                if claim.contains("hires") || claim.contains("hi-res")
                    || claim.contains("24bit")
                    || (probe.format.bitDepth ?? 16) > 16
                    || (probe.format.sampleRate ?? 44_100) > 48_000 {
                    stream.claimedQuality = "jymaster"
                }
            }
            await cache.put(cacheKey, .init(stream: stream, probe: probe))
            return (candidate, .success((stream, probe)), Date().timeIntervalSince(start))
        } catch let error as SourceError {
            if error.countsAgainstChannel {
                try? await health?.recordFailure(healthKey, error: error)
            }
            return (candidate, .failure(error), Date().timeIntervalSince(start))
        } catch {
            // A task cancelled by the wave's first win is not a
            // network failure — it simply never answered. A
            // per-route timeout is a timeout, not a network
            // failure: the prober maps the same URLError the
            // same way (`MusicProber.swift:236-238`).
            let failure: SourceError
            if Task.isCancelled { failure = .cancelled }
            else if (error as? URLError)?.code == .timedOut { failure = .timeout }
            else { failure = .network(error.localizedDescription) }
            if failure.countsAgainstChannel {
                try? await health?.recordFailure(healthKey, error: failure)
            }
            return (candidate, .failure(failure), Date().timeIntervalSince(start))
        }
    }

    /// What `stream` serves, when it is the whole song (Yingxia
    /// `MusicResolver.playable`, `MusicResolution.swift:719-735`):
    /// a preview is not the song, an over-long different recording
    /// is not the song, and under lossless-only an unverified or
    /// lossy stream is not lossless. With no prober set the stream
    /// is unverified — unknown format, unknown length — it plays
    /// (unknown length is not a preview) and ranks below every
    /// complete stream. The legacy `verifier` veto runs only when
    /// no prober is set.
    private func playable(_ stream: ResolvedSourceStream, track: PlaylistTrack?, requireCompleteLossless: Bool = false) async throws -> MusicProbeResult {
        let probe: MusicProbeResult
        if let prober {
            probe = try await prober(stream, track?.durationSeconds)
        } else if let verifier, let veto = await verifier(stream.url, stream.headers) {
            throw veto
        } else {
            probe = MusicProbeResult(format: MusicAudioFormat(codec: .unknown), duration: nil, completeness: .unknown, evidence: [])
        }
        if probe.completeness == .preview { throw SourceError.preview(probe.duration ?? 0) }
        if let expected = track?.durationSeconds, expected > 0, let duration = probe.duration, duration > expected + MusicMatching.durationTolerance(expected) {
            throw SourceError.differentRecording(duration)
        }
        // A stream of unknown length is passed over only when the
        // song's own length is known: without it no probe is ever
        // complete, and the song could not recover at all.
        if requireCompleteLossless, !probe.format.isLossless || (probe.completeness != .complete && track?.durationSeconds != nil) {
            throw SourceError.notLossless
        }
        return probe
    }

    private func selection(_ found: Found, untried: [MusicCandidate], preference: MusicQualityPreference) -> ResolvedSource {
        ResolvedSource(
            stream: found.stream,
            candidate: found.candidate.downloadCandidate,
            probe: found.probe,
            untried: untried,
            degraded: preference.wantsLossless && !found.probe.format.isLossless,
            attempts: lastAttempts)
    }

    /// Re-resolve one candidate — the recovery refresh
    /// (1.0.104, wave 2): the same channel asked again for a
    /// fresh address, or an untried candidate tried for the
    /// first time. Yingxia `MusicResolver.refresh`
    /// (`MusicResolution.swift:589-603`).
    public func refresh(
        candidate: MusicCandidate, track: PlaylistTrack?,
        preference: MusicQualityPreference, key: String,
        cache: MusicStreamCache? = nil,
        requireCompleteLossless: Bool = false,
        preferSpatial: Bool = false,
        lxToken: LXQuality? = nil
    ) async throws -> ResolvedSource {
        let cache = cache ?? MusicStreamCache()
        let (_, result, _) = await attemptPreferred(
            candidate, track: track, quality: preference.requested,
            timeout: Self.selectionTimeout, cache: cache,
            requireCompleteLossless: requireCompleteLossless, key: key,
            preferSpatial: preferSpatial, lxToken: lxToken)
        switch result {
        case .success(let (stream, probe)):
            recordAttempt(provider: candidate.provider, platform: candidate.platform, songID: candidate.songID,
                          outcome: .succeeded(format: stream.claimedQuality))
            return ResolvedSource(
                stream: stream,
                candidate: candidate.downloadCandidate,
                probe: probe,
                untried: [],
                degraded: preference.wantsLossless && !probe.format.isLossless,
                attempts: lastAttempts)
        case .failure(let error):
            recordAttempt(provider: candidate.provider, platform: candidate.platform, songID: candidate.songID,
                          outcome: .failed(error))
            throw error
        }
    }

    // MARK: - Parallel-catalog hedge (lossless only)

    /// After `parallelCatalogDelay`, one matched catalog's
    /// channel beside a slow lone channel (Yingxia
    /// `parallelPick`, `MusicResolution.swift:504-534`): a
    /// different platform's ready channel from the song's own
    /// catalogs first, else from the companion lookup once it
    /// is back (woken early when the lookup may find one).
    private func parallelPick(
        _ trackIDs: [MusicPlatform: String], track: PlaylistTrack?,
        first: MusicCandidate, excluding: Set<String>, deadline: Date,
        lookup: Task<PlaylistTrack?, Never>?, gate: MusicLookupGate,
        wakeEarly: Bool, disabledProviders: Set<String>
    ) async -> (candidate: MusicCandidate, track: PlaylistTrack?)? {
        do { try await Task.sleep(for: Self.parallelCatalogDelay) } catch { return nil }
        func ready(_ ids: [MusicPlatform: String], _ track: PlaylistTrack?) async -> (candidate: MusicCandidate, track: PlaylistTrack?)? {
            guard !Task.isCancelled, deadline.timeIntervalSinceNow > 0.5 else { return nil }
            let (queue, cooling) = await pending(candidates(for: ids, disabledProviders: disabledProviders), asked: excluding)
            for candidate in queue where candidate.platform != first.platform && !cooling.contains(candidate) {
                if budgetRemaining(Self.budgetService(for: candidate.provider)) != 0 { return (candidate, track) }
            }
            return nil
        }
        if let known = await ready(trackIDs, track) { return known }
        guard let lookup else { return nil }
        if wakeEarly, !gate.isDone, deadline.timeIntervalSinceNow > 2, await hasReadyMissingCatalog(for: trackIDs, disabledProviders: disabledProviders),
           !Task.isCancelled, deadline.timeIntervalSinceNow > 2 { gate.openWhilePrimaryPending() }
        while !gate.isDone, deadline.timeIntervalSinceNow > 0.5 {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return nil }
        }
        guard gate.isDone, let matched = await lookup.value else { return nil }
        return await ready(matched.allSongIDs, matched)
    }

    /// Whether a catalog the song was not found in has a ready
    /// channel for it (Yingxia `hasReadyMissingCatalog`,
    /// `MusicResolution.swift:536-544`). (Yingxia also checks an
    /// appended `.ext` route; Aloha's ext routes already sit in
    /// `order`.)
    private func hasReadyMissingCatalog(for trackIDs: [MusicPlatform: String], disabledProviders: Set<String>) async -> Bool {
        guard let companions else { return false }
        let searchable = Set(companions.catalogs.map(\.platform))
        for route in routes.order where searchable.contains(route.platform) && trackIDs[route.platform] == nil {
            guard providers[route.provider]?.platforms.contains(route.platform) == true else { continue }
            let key = Self.healthKey(provider: route.provider, platform: route.platform)
            if let health, await health.failing(key) { continue }
            if budgetRemaining(Self.budgetService(for: route.provider)) != 0 { return true }
        }
        return false
    }

    /// The matched catalog's attempt beside the slow lone channel
    /// (Yingxia `parallelAttempt`,
    /// `MusicResolution.swift:546-562`): only a verified complete
    /// lossless stream counts — anything else leaves the first
    /// channel to answer alone. (Yingxia's same-provider LX
    /// branch, `resolveForParallelCatalog`, has no equivalent
    /// here: Aloha has no serial LX provider to hedge within —
    /// LX routes already race in parallel — so every pick takes
    /// the generic `attempt` branch.)
    private func parallelAttempt(
        _ pick: (candidate: MusicCandidate, track: PlaylistTrack?),
        alongside first: MusicCandidate, quality: MusicAudioQuality,
        deadline: Date, cache: MusicStreamCache, key: String
    ) async -> WaveEvent {
        let start = Date(), candidate = pick.candidate
        guard deadline.timeIntervalSince(start) > 0.5,
              budgetRemaining(Self.budgetService(for: candidate.provider)) != 0,
              !Task.isCancelled else { return .unavailable }
        let result = await attempt(candidate, track: pick.track, quality: quality, timeout: deadline.timeIntervalSince(start), cache: cache, key: key)
        guard case .success(let (_, probe)) = result.1, probe.format.isLossless, probe.completeness == .complete,
              Date() < deadline else { return .unavailable }
        return .reply(result, alternateTrack: pick.track)
    }
}
