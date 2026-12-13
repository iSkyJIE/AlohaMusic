import Foundation
import Combine

// MARK: - CloudMusic subscription (Yingxia `CloudSources` model)
//
// Nothing is built in (Jack 2026-12-12): no bundled channel
// snapshot, no subscription address fetched automatically —
// Yingxia `CloudSources.swift:3-5` ("No subscription address
// is bundled or fetched automatically"), channels nil until
// the listener enables a subscription
// (`MusicCloudChannels.swift:102-103`, `Store.swift:1443`).
// The listener adds the official source in 来源与账号
// (AddSourceSheet recognises a subscription document with
// `yingxiaMusic`); only then do channels, catalog search and
// browse shelves exist. The added address + last good copy
// are cached in the data directory; removing the source
// clears both and the listing goes empty again. User-added
// LX sources, extensions, platform plugins, local/server
// libraries and pasted playlist links are separate and keep
// working without it.

@MainActor
final class CloudMusicSubscription: ObservableObject {
    static let cacheFileName = "tvbox-music.json"

    @Published private(set) var listing: CloudMusicListing = .empty
    @Published private(set) var lastRefresh: Date?
    /// The official source the listener added; nil = no
    /// built-in channels/catalogs at all.
    @Published private(set) var officialSourceURL: URL?
    var hasOfficialSource: Bool {
        officialSourceURL != nil
            || AlohaPluginManager.shared.officialSourcePluginActive
    }
    /// 音乐类 listing only: show the 官方源 row whenever
    /// the plugin is installed (card toggle off included)
    /// or the address was added; content still requires
    /// `hasOfficialSource` (Jack 2026-12-12).
    var showsOfficialSourceRow: Bool {
        officialSourceURL != nil
            || AlohaPluginManager.shared.officialSourcePluginInstalled
    }

    private let dataDirectory: URL
    private let network: any AlohaNetworkMonitoring
    private let session: URLSession

    init(context: any AlohaContext) {
        self.dataDirectory = context.dataDirectory
        self.network = context.network
        self.session = URLSession(configuration: .ephemeral)
        loadCache()
    }

    /// Test / preview entry point: no host context.
    init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory
        self.network = OfflineNetwork()
        self.session = URLSession(configuration: .ephemeral)
        loadCache()
    }

    private final class OfflineNetwork: AlohaNetworkMonitoring {
        @MainActor var isConnected: Bool { false }
        @MainActor var isWiFi: Bool { false }
    }

    // MARK: Cache

    private var cacheURL: URL { dataDirectory.appendingPathComponent(Self.cacheFileName) }
    private var sourceURLFile: URL { dataDirectory.appendingPathComponent("official-source.txt") }

    private func loadCache() {
        // Only a source the listener added counts; a cache
        // from before this change (auto-fetched) is ignored
        // until they add the source themselves.
        guard let text = try? String(contentsOf: sourceURLFile, encoding: .utf8),
              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" || url.scheme == "http" else { return }
        officialSourceURL = url
        guard let data = try? Data(contentsOf: cacheURL),
              let listing = try? CloudMusicListing.parse(data) else { return }
        self.listing = listing
    }

    /// Add (or replace) the official source: fetch the
    /// subscription document, require a parseable
    /// `yingxiaMusic` listing, then persist address + copy.
    /// Throws leaving the previous state untouched.
    func addOfficialSource(_ url: URL) async throws {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.invalidResponse("official source: HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        let listing = try CloudMusicListing.parse(data)
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try? url.absoluteString.write(to: sourceURLFile, atomically: true, encoding: .utf8)
        try? data.write(to: cacheURL, options: .atomic)
        officialSourceURL = url
        self.listing = listing
        lastRefresh = Date()
    }

    /// Remove the official source: channels and catalogs go
    /// away; user data, playlists and cache stay.
    func removeOfficialSource() {
        officialSourceURL = nil
        listing = .empty
        lastRefresh = nil
        try? FileManager.default.removeItem(at: sourceURLFile)
        try? FileManager.default.removeItem(at: cacheURL)
    }

    // MARK: Refresh

    /// Re-fetch the added official source when online. No
    /// source added = nothing fetched, ever. A failure leaves
    /// the cached listing in place.
    func refresh() async {
        guard network.isConnected, let officialSourceURL else { return }
        var request = URLRequest(url: officialSourceURL)
        request.timeoutInterval = 10
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let listing = try? CloudMusicListing.parse(data) else { return }
            self.listing = listing
            self.lastRefresh = Date()
            try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
        } catch {
            return
        }
    }

    // MARK: Build

    /// The resolver for the current listing + settings: providers
    /// built from the listing, the subscription order, and the
    /// per-channel budgets. Called when the listing or the settings
    /// change; the player keeps the resolver it was given until
    /// then (cheap to rebuild, but rebuilding mid-track would
    /// reset the budget counters).
    ///
    /// `extraProviders` / `extraOrder` append fallback routes
    /// after the subscription order — LX sources (Phase 2) and
    /// extensions (Phase 4) are asked only when the channels fail.
    /// `catalogs` feeds the resolver's cross-platform companion
    /// lookup; `verifyStreams` turns on the Range prober (Phase 4).
    func makeResolver(
        settings: PluginSettings,
        extraProviders: [any MusicStreamProvider] = [],
        extraOrder: [MusicRoutes.Route] = [],
        catalogs: [any MusicCatalogSource] = [],
        verifyStreams: Bool = true,
        health: SourceHealthStore? = nil
    ) -> SourceResolver {
        let providers = ChannelProviders.build(listing: listing, session: session) + extraProviders
        var budgets: [String: Int] = [:]
        for channel in listing.channels {
            if let budget = channel.budget { budgets[channel.id] = budget }
        }
        // LX sources share ONE `lx` budget: 60 lookups per 5
        // minutes across all of them (Yingxia
        // `MusicSourceHealth.budgets["lx"] = 60`, admitted as
        // `admit("lx")` at `MusicLXSources.swift:425`). The old
        // code set 60 per source id — the mis-cited "60 lookups
        // per 5 minutes per source" — so sixteen sources could
        // spend 960 lookups in a window. (Per-route health is
        // already recorded centrally by the resolver for every
        // route, LX included.)
        if extraProviders.contains(where: { $0.id.hasPrefix("lx:") }) {
            budgets["lx"] = 60
        }
        // The ternary form does not type-check here: the compiler
        // cannot infer the closure's parameter types through the
        // `? : nil` unification, so build it in an if/else with
        // the closure's types written out.
        let verifier: (@Sendable (URL, [String: String]) async -> SourceError?)?
        if verifyStreams {
            verifier = { (url: URL, headers: [String: String]) async -> SourceError? in
                await MusicProber.probe(url, headers: headers)
            }
        } else {
            verifier = nil
        }
        // The detailed prober: format, duration and completeness
        // read from the file itself, with the AVFoundation
        // inspector for the headers the sniff cannot settle (MP4).
        // The legacy `verifier` veto stays as the fallback for
        // resolvers built without a prober; when the prober is
        // set the veto never runs. (1.0.104) The closure is typed
        // as a local first: a closure literal in a ternary with
        // nil on the other side has no type to infer from, so the
        // compiler calls the expression ambiguous.
        let probeClosure: MusicStreamProbe = { stream, expected in
            try await MusicProber.probeStream(stream, expected: expected, inspector: MusicProbeInspector.inspect)
        }
        let prober: MusicStreamProbe? = verifyStreams ? probeClosure : nil
        return SourceResolver(
            providers: providers,
            order: listing.routes.order + extraOrder,
            budgets: budgets,
            catalogs: catalogs,
            verifier: verifier,
            health: health,
            routes: listing.routes,
            prober: prober
        )
    }
}
