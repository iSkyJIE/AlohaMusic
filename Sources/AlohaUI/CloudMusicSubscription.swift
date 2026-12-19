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
// `yingxiaMusic`). Jack 2026-12-14 15:44 HST: 映匣是怎样的，
// 我们本身的音乐就是怎样 — the host catalogs are Yingxia's
// again (QQ/NetEase/Kuwo/Migu/Apple search, shelves, albums,
// artists, lyrics), and adding the tvbox address alone gives
// content, as before; playback resolution stays in the 官方源
// plugin (tvbox six channels, parse only). A real platform
// plugin still wins over the host catalog for its channel.
// The added
// address + last good copy are cached in the data
// directory for the 来源与账号 row/detail only; removing
// the source clears both and the listing goes empty again.
// User-added LX sources, extensions, platform plugins,
// local/server libraries and pasted playlist links are
// separate and keep working without it.

@MainActor
final class CloudMusicSubscription: ObservableObject {
    static let cacheFileName = "tvbox-music.json"

    @Published private(set) var listing: CloudMusicListing = .empty
    @Published private(set) var lastRefresh: Date?
    /// The official source the listener added; nil = no
    /// built-in channels/catalogs at all.
    @Published private(set) var officialSourceURL: URL?
    var hasOfficialSource: Bool {
        // 单加 tvbox 地址就有内容 (Jack 2026-12-14 15:44 HST):
        // the added address alone unlocks the host Yingxia
        // catalogs. Installing the 官方源 plugin (parse only)
        // with its account card （使用此音源， aloha-original
        // aggregate state) switched on unlocks them too, so
        // either entry works alone; neither = no catalog
        // content (渠道不内置、添加源才有).
        officialSourceURL != nil
            || (AlohaAggregateMode.shared.isUsingGuest("aloha-original", noAuth: true)
                && AlohaPluginManager.shared.officialSourcePluginActive)
    }

    /// The live subscription, for the channel seam
    /// (`AlohaChannelPlugin.hostEnabled`) which has no view
    /// model to ask. Set by every init; app and plugin each
    /// build one over the same data directory.
    @MainActor static weak var shared: CloudMusicSubscription?
    /// Channel listing for the 推荐音源 page when the
    /// source came from the 映匣 plugin instead of an
    /// added address: loaded from the plugin's declared
    /// document address (`loadPluginChannels`), cached
    /// for offline. Display/toggles/count only: playback
    /// still goes through the plugin, so this never
    /// feeds `makeResolver` (no duplicate host channels
    /// beside the plugin's).
    @Published private(set) var pluginListing: CloudMusicListing = .empty
    @Published private(set) var pluginChannelsLoading = false

    /// What 播放渠道 shows: the added source's channels,
    /// else the plugin's.
    var displayListing: CloudMusicListing {
        listing.channels.isEmpty ? pluginListing : listing
    }

    /// The `sites` of the retained subscription document,
    /// for 爬虫音乐源 (Yingxia `MusicSpiderRows` over
    /// `store.subscription.sites`, MusicSourcePages.swift:
    /// 65-78). Aloha retains exactly one document — the
    /// official source the listener added (or the plugin's
    /// last cached copy) — so these are its sites, parsed
    /// from the same bytes as the channel listing. A
    /// channels-only document has none; nothing is bundled
    /// and no other subscription is kept (stated gap: a
    /// tvbox address that is not the official source is not
    /// retained anywhere in Aloha today).
    @Published private(set) var spiderSites: [MusicSpiderSite] = []
    /// The document `spiderSites` came from; nil with no
    /// added address and no cached plugin copy. The origin
    /// is half of a site's mark id.
    @Published private(set) var spiderOrigin: URL?
    /// The document's `parses` services, for a marked
    /// source's web-page playback (Yingxia
    /// `Subscription.parseServices`, `WebPlayback.swift:19-34`).
    @Published private(set) var spiderParses: [MusicSpiderParseService] = []

    /// The marked sources, refreshed into the shared
    /// registry whenever the document or a mark changes
    /// (Yingxia `Store.refreshMusicSpiders`,
    /// `App/Store.swift:751-754`).
    func refreshSpiderRegistry() {
        MusicSpiderRegistry.shared.refresh(
            sites: spiderSites, origin: spiderOrigin,
            parses: spiderParses,
            jsFactory: { site, origin, parses in
                JSSpiderClient(site: site, origin: origin, parses: parses)
            })
    }

    private func applySpiderDocument(_ data: Data) {
        let document = MusicSpiderDocument.parse(data)
        spiderSites = document.sites
        spiderParses = document.parses
    }

    private let dataDirectory: URL
    private let network: any AlohaNetworkMonitoring
    private let session: URLSession

    init(context: any AlohaContext) {
        self.dataDirectory = context.dataDirectory
        self.network = context.network
        self.session = URLSession(configuration: .ephemeral)
        loadCache()
        Self.shared = self
    }

    /// Test / preview entry point: no host context.
    init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory
        self.network = OfflineNetwork()
        self.session = URLSession(configuration: .ephemeral)
        loadCache()
        Self.shared = self
    }

    private final class OfflineNetwork: AlohaNetworkMonitoring {
        @MainActor var isConnected: Bool { false }
        @MainActor var isWiFi: Bool { false }
    }

    // MARK: Cache

    private var cacheURL: URL { dataDirectory.appendingPathComponent(Self.cacheFileName) }
    private var sourceURLFile: URL { dataDirectory.appendingPathComponent("official-source.txt") }
    private var spiderURLFile: URL { dataDirectory.appendingPathComponent("spider-source.txt") }
    private var spiderCacheURL: URL { dataDirectory.appendingPathComponent("spider-source.json") }

    private func loadCache() {
        // Only a source the listener added counts; a cache
        // from before this change (auto-fetched) is ignored
        // until they add the source themselves.
        if let text = try? String(contentsOf: sourceURLFile, encoding: .utf8),
           let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme == "https" || url.scheme == "http" {
            officialSourceURL = url
            if let data = try? Data(contentsOf: cacheURL) {
                applySpiderDocument(data)
                spiderOrigin = url
                if let listing = try? CloudMusicListing.parse(data) {
                    self.listing = listing
                }
            }
        }
        // A 点播 (spider/CatPaw) subscription added on its
        // own (Jack 2026-12-18) is retained beside the
        // official source and wins the spider list.
        if let text = try? String(contentsOf: spiderURLFile, encoding: .utf8),
           let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme == "https" || url.scheme == "http",
           let data = try? Data(contentsOf: spiderCacheURL) {
            applySpiderDocument(data)
            spiderOrigin = url
        }
        refreshSpiderRegistry()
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
        applySpiderDocument(data)
        spiderOrigin = url
        refreshSpiderRegistry()
        lastRefresh = Date()
    }

    /// Add a 点播 subscription (tvbox / CatPaw, e.g. a
    /// `.js.md5` CatPawOpen bundle — Jack 2026-12-18: it
    /// was misread as an LX source). Fetched and retained
    /// as the spider document; a bundle with no JSON
    /// `sites` list is kept as one CatPawOpen site (its
    /// runtime is the stated unsupported gap, never LX).
    func addSpiderSubscription(_ url: URL) async throws {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.invalidResponse("spider source: HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        let document: Data
        if !MusicSpiderDocument.parse(data).sites.isEmpty {
            document = data
        } else {
            let site: [String: Any] = [
                "key": "catpaw", "name": url.host() ?? "CatPaw",
                "type": 3, "api": url.absoluteString,
                "catPawOpen": true,
            ]
            document = try JSONSerialization.data(
                withJSONObject: ["sites": [site]])
        }
        try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try? url.absoluteString.write(to: spiderURLFile, atomically: true, encoding: .utf8)
        try? document.write(to: spiderCacheURL, options: .atomic)
        applySpiderDocument(document)
        spiderOrigin = url
        refreshSpiderRegistry()
    }

    /// Remove the official source, however it arrived
    /// (Jack 2026-12-12: 官方源也要像洛雪音源一样有移除):
    /// the added address and its cache are cleared, and
    /// the 官方源 plugin is uninstalled when present, so
    /// the 音乐类 row, account card, channels and catalogs
    /// all go away; user data, playlists and cache stay.
    func removeOfficialSource() {
        officialSourceURL = nil
        listing = .empty
        pluginListing = .empty
        spiderSites = []
        spiderOrigin = nil
        spiderParses = []
        refreshSpiderRegistry()
        lastRefresh = nil
        try? FileManager.default.removeItem(at: sourceURLFile)
        try? FileManager.default.removeItem(at: cacheURL)
        try? FileManager.default.removeItem(at: pluginCacheURL)
        if AlohaPluginManager.shared.officialSourcePluginInstalled {
            AlohaPluginManager.shared.uninstall("aloha-channels")
        }
    }

    /// Load the 映匣 plugin's channel list so 推荐音源
    /// corresponds to the plugin's channels once it is
    /// installed (Jack 2026-12-17). The document address
    /// is the plugin's own declaration (manifest
    /// `sources[].address`), never hardcoded here; the
    /// last good copy is cached beside the added-source
    /// cache so the page is not empty offline. No-op
    /// when an address was added (its listing already
    /// has the channels) or the plugin is not installed.
    /// Display/toggles/count only: playback resolution
    /// still goes through the plugin itself, so this
    /// never feeds `makeResolver`.
    func loadPluginChannels() async {
        guard officialSourceURL == nil,
              AlohaPluginManager.shared.officialSourcePluginInstalled,
              !pluginChannelsLoading else { return }
        pluginChannelsLoading = true
        defer { pluginChannelsLoading = false }
        let declared = AlohaPluginManager.shared
            .plugin("aloha-channels")?.manifest.sources
            .first(where: { $0.id == "aloha-original" })?.address
            .flatMap { $0.isEmpty ? nil : URL(string: $0) }
        if pluginListing.channels.isEmpty,
           let data = try? Data(contentsOf: pluginCacheURL),
           let cached = try? CloudMusicListing.parse(data) {
            pluginListing = cached
            if spiderOrigin == nil, let declared {
                applySpiderDocument(data)
                spiderOrigin = declared
                refreshSpiderRegistry()
            }
        }
        guard let declared else { return }
        var request = URLRequest(url: declared)
        request.timeoutInterval = 10
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let parsed = try? CloudMusicListing.parse(data),
              !parsed.channels.isEmpty else { return }
        pluginListing = parsed
        applySpiderDocument(data)
        spiderOrigin = declared
        refreshSpiderRegistry()
        try? FileManager.default.createDirectory(
            at: dataDirectory, withIntermediateDirectories: true)
        try? data.write(to: pluginCacheURL, options: .atomic)
    }

    private var pluginCacheURL: URL {
        dataDirectory.appendingPathComponent("tvbox-plugin-channels.json")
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
            self.applySpiderDocument(data)
            self.spiderOrigin = officialSourceURL
            self.refreshSpiderRegistry()
            self.lastRefresh = Date()
            try? FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
        } catch {
            return
        }
    }

    // MARK: Build

    /// The resolver for the current settings. No host channel
    /// providers are built from the added address's listing
    /// (Jack 2026-12-14: parsing/playback live in plugins,
    /// none built in). The only providers are the caller's
    /// `extraProviders` / `extraOrder`: LX sources,
    /// extensions and platform plugins (incl. the 官方源
    /// plugin's channels), asked in that order.
    /// `catalogs` feeds the resolver's cross-platform companion
    /// lookup (plugin catalogs only, supplied by the caller);
    /// `verifyStreams` turns on the Range prober (Phase 4).
    func makeResolver(
        settings: PluginSettings,
        extraProviders: [any MusicStreamProvider] = [],
        extraOrder: [MusicRoutes.Route] = [],
        catalogs: [any MusicCatalogSource] = [],
        verifyStreams: Bool = true,
        health: SourceHealthStore? = nil
    ) -> SourceResolver {
        let providers = extraProviders
        var budgets: [String: Int] = [:]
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
            order: extraOrder,
            budgets: budgets,
            catalogs: catalogs,
            verifier: verifier,
            health: health,
            // No host primaries: LX runs its parallel wave,
            // ext/plugin routes stay serial fallbacks in
            // order, as they were behind the host channels.
            routes: MusicRoutes(order: extraOrder, primaries: 0),
            prober: prober,
            lossyFirstProviders: settings.lossyFirstProviders
        )
    }
}
