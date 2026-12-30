import Combine
import CryptoKit
import Foundation
import os.log

// MARK: - Plugin manager
//
// Adapted from Coda 0.1.6 (575e364)
// `Sources/Coda/Core/Plugins/PluginManager.swift:1-836`.
// Kept, following the source: source states
// (enabled/matchOnly/disabled, :8-18), the installed/staged/
// index records (:21-98), registry load/save, bootstrap with
// the crashed-while-starting guard (:191-228), start/stop/
// restart with registration handling (:322-433), state
// changes and approval binding to the package digest
// (:447-485), staging/install/discard/file/remote install
// (:487-589), uninstall/clear-data (:591-614), plugin
// indexes and update checks (:616-677), the log store
// (:142-160) and `PluginSourceDirectory` (:826-836).
//
// Adaptations, stated:
// - No `PlatformRegistry`/`AudioSourceResolver` to register
//   into: a registered source becomes an
//   `AlohaScriptPlatform` held here; enabled sources are
//   what accounts/login show, matchOnly sources stay
//   available to `runtime(forSource:)` (search/lyrics
//   helpers below) but are not shown as platforms — the
//   same distinction Coda draws (:387-418). Foreign/stream
//   sources are recorded (`foreignSourceIDs`) but Aloha's
//   playback does not consume them yet (gap).
// - No sync (`SyncedPlugin`, :679-793) and no
//   awaiting-approval queue: Aloha has no device sync for
//   plugins (gap). Development plugins (:795-824) keep
//   working under `ALOHA_PLUGIN_DEV_DIR` in DEBUG.
// - Logs also go to `AlohaDiagnostics` (Coda: `RunLog`).
// - On first bootstrap the pre-0.1.6 Aloha layout
//   (`ApplicationSupport/Aloha/PlatformPlugins/<id>/` +
//   `aloha.platformPlugins.enabled`) is migrated into the
//   registry, storage and secret slots included, so an
//   installed plugin survives the redo.

/// How a plugin source takes part: everywhere, only for matching (streams and
/// lyrics for other platforms' songs), or not at all (folia's three states).
/// (Coda `PluginSourceState`, `PluginManager.swift:8-18`.)
enum AlohaPluginSourceState: String, Codable, CaseIterable, Sendable {
    case enabled, matchOnly, disabled

    var title: String {
        switch self {
        case .enabled: L.string("plugin.state.enabled")
        case .matchOnly: L.string("plugin.state.matchOnly")
        case .disabled: L.string("plugin.state.disabled")
        }
    }
}

/// One installed plugin, as the registry keeps it.
/// (Coda `InstalledPlugin`, `PluginManager.swift:21-67`.)
struct AlohaInstalledPlugin: Codable, Identifiable, Hashable, Sendable {
    enum Origin: Codable, Hashable, Sendable {
        case file(String)
        case url(String)
        case index(index: String, url: String)
        case development(String)

        var title: String {
            switch self {
            case .file(let name): String(format: L.string("plugin.origin.file"), name)
            case .url(let url): String(format: L.string("plugin.origin.url"), url)
            case .index(let index, _): String(format: L.string("plugin.origin.index"), index)
            case .development(let path): String(format: L.string("plugin.origin.development"), path)
            }
        }
    }

    enum SignatureState: Hashable, Sendable {
        case unsigned, pinned, mismatch
    }

    var manifest: AlohaPluginManifest
    var digest: String
    var origin: Origin
    var installedAt: Date
    /// The author's public key, recorded at the first signed install.
    var pinnedKey: String?
    /// The digest the user confirmed when enabling; a changed package waits for a new confirmation.
    var approvedDigest: String?
    /// Old platforms whose saved data the user handed to this plugin.
    var legacyGrants: [String] = []
    var signedBy: String?

    var id: String { manifest.id }
    var isApproved: Bool { approvedDigest == digest }
    var isDevelopment: Bool { if case .development = origin { true } else { false } }

    var signatureState: SignatureState {
        guard let signedBy else { return pinnedKey == nil ? .unsigned : .mismatch }
        return pinnedKey == nil || pinnedKey == signedBy ? .pinned : .mismatch
    }

    /// The old keychain items this plugin may read.
    var legacyKeys: Set<String> {
        Set(legacyGrants.flatMap { manifest.legacy?[$0]?.keychain ?? [] })
    }
}

/// A plugin unpacked and checked, waiting to be installed.
/// (Coda `StagedPlugin`, `PluginManager.swift:70-79`.)
struct AlohaStagedPlugin: Identifiable, Sendable {
    let id = UUID()
    let manifest: AlohaPluginManifest
    let directory: URL
    let digest: String
    let origin: AlohaInstalledPlugin.Origin
    let signature: AlohaPluginArchive.Signature?
    /// The installed version this replaces.
    let replacing: AlohaInstalledPlugin?
}

/// A user-added plugin index (similar to an AltStore source).
/// (Coda `PluginIndex`, `PluginManager.swift:82-98`.)
struct AlohaPluginIndex: Codable, Identifiable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Sendable, Identifiable {
        var id: String
        var name: String
        var version: String
        var description: String?
        var author: String?
        var url: String
        var sha256: String?
    }

    var url: String
    var name: String
    var entries: [Entry]
    var fetchedAt: Date?
    var id: String { url }
}

/// Installs, enables and runs plugins, and registers what they serve.
/// Aloha ships no plugin and no plugin source: indexes exist only
/// where the user added the address.
/// (Coda `PluginManager`, `PluginManager.swift:100-836`.)
@MainActor
final class AlohaPluginManager: ObservableObject {
    static let shared = AlohaPluginManager()
    private static let log = Logger(subsystem: "aloha", category: "plugins")

    enum Status: Equatable {
        case stopped
        case starting
        case running
        case failed(String)
    }

    struct LogEntry: Identifiable, Hashable {
        let id = UUID()
        let date: Date
        let level: String
        let message: String
    }

    enum InstallError: LocalizedError {
        case missingMain
        case sourceTaken(String, by: String)
        case signatureMismatch
        case digestMismatch
        case download(String)
        case notFound

        var errorDescription: String? {
            switch self {
            case .missingMain: L.string("plugin.error.noMain")
            case .sourceTaken(let id, let plugin): String(format: L.string("plugin.error.sourceTaken"), id, plugin)
            case .signatureMismatch: L.string("plugin.error.signatureMismatch")
            case .digestMismatch: L.string("plugin.error.digestMismatch")
            case .download(let message): String(format: L.string("plugin.error.download"), message)
            case .notFound: L.string("plugin.error.notFound")
            }
        }
    }

    /// Isolated from the manager so plugin warning/error log writes never
    /// invalidate unrelated chrome that observes the manager.
    @MainActor
    final class LogStore: ObservableObject {
        static let shared = LogStore()
        @Published fileprivate(set) var entriesByPlugin: [String: [LogEntry]] = [:]
    }

    @Published private(set) var plugins: [AlohaInstalledPlugin] = []
    @Published private(set) var states: [String: AlohaPluginSourceState] = [:]
    @Published private(set) var statuses: [String: Status] = [:]
    var logs: [String: [LogEntry]] { LogStore.shared.entriesByPlugin }
    @Published private(set) var indexes: [AlohaPluginIndex] = []
    @Published private(set) var updates: [String: AlohaPluginIndex.Entry] = [:]
    /// Active plugin sources (`enabled` or `matchOnly`) that provide `lyrics@1`.
    @Published private(set) var lyricProviders: [String] = []
    /// Plugins that were starting when the app last quit unexpectedly:
    /// skipped until the user starts them again.
    @Published private(set) var crashedPlugins: Set<String> = []
    /// Registered platforms by source id (enabled and matchOnly;
    /// only enabled ones are shown as platforms).
    @Published private(set) var platforms: [String: AlohaScriptPlatform] = [:]

    private var runtimes: [String: AlohaPluginRuntime] = [:]
    /// The LX custom-source store, linked by the module / app
    /// model once it exists. Installing or approving the
    /// 默认音源 plugin installs the whole LX source set into
    /// it (Jack 2026-12-20).
    weak var lxSources: LXSourceLibraryStore?

    func linkLXSources(_ store: LXSourceLibraryStore) {
        lxSources = store
    }

    /// A plugin that declares `lxSources` in its manifest
    /// (the 默认音源 plugin carries the LX catalog) has
    /// those scripts fetched into the LX custom-source
    /// list when it is installed or approved — adding a
    /// source later is a plugin-only update, no host
    /// change (Jack 2026-12-20). Any plugin may declare,
    /// but this only runs on the user's own install /
    /// approve action, the scripts land in the visible LX
    /// list like a manual import, and existing switches
    /// are never touched. A plugin too old to declare
    /// (aloha-channels before the list moved into it)
    /// falls back to the host table.
    private func installLXAllIfDefaultSource(_ id: String) {
        guard let lxSources, let manifest = plugin(id)?.manifest else { return }
        if let decls = manifest.lxSources, !decls.isEmpty {
            let entries = decls.map { (url: $0.url, enabled: $0.enabled ?? false) }
            Task { @MainActor in _ = await lxSources.installDeclaredLXSources(entries) }
        } else if id == "aloha-channels" {
            Task { @MainActor in _ = await lxSources.installAllLXSources() }
        }
    }
    /// Stream sources of source-only plugins, by source id.
    /// Recorded as Coda does; Aloha playback does not consume
    /// them yet (stated gap).
    /// Published: the 官方源 card / catalog gate read this
    /// through `cardSources`; without publishing, a fresh
    /// sandbox install registered the source but the home
    /// page never re-rendered and stayed sourceless
    /// (Jack 2026-12-17, LiveContainer sandbox).
    @Published private(set) var foreignSourceIDs: Set<String> = []
    private var bootstrapTask: Task<Void, Never>?
    private var isBootstrapped = false

    /// One-time cleanup of the index an earlier build seeded by
    /// default (removed 2026-12-12: no built-in source). The address
    /// is kept only to recognize that seeded entry; it is never
    /// added or fetched unless the user adds it themselves, and
    /// adding it after the cleanup sticks.
    private static let legacySeededIndexURL = "https://cdn.jsdelivr.net/gh/iSkyJIE/AppData@main/AlohaMusic/index.json"
    private static let legacySeedCleanupKey = "aloha.plugins.legacySeededIndexCleanupDone"
    private static let registryFile = "registry.json"
    private static let startingKey = "aloha.plugins.startingPlugin"

    private struct Registry: Codable {
        var plugins: [AlohaInstalledPlugin] = []
        var states: [String: AlohaPluginSourceState] = [:]
        var indexes: [AlohaPluginIndex] = []
    }

    private init() {}

    // MARK: - Lifecycle (PluginManager.swift:186-252)

    /// Reads the registry and starts every approved plugin with a source in
    /// use, before accounts restore, so a saved login on a plugin platform
    /// finds its platform. Runs once.
    func bootstrap() async {
        if let bootstrapTask { return await bootstrapTask.value }
        let task = Task { @MainActor in
            AlohaPluginInterface.shared.install()
            load()
            migrateLegacyLayoutIfNeeded()
            #if DEBUG
            loadDevelopmentPlugins()
            #endif
            publishSourceNames()
            let crashed = Set(UserDefaults.standard.stringArray(forKey: Self.startingKey) ?? [])
            if !crashed.isEmpty {
                crashedPlugins = crashed
                UserDefaults.standard.removeObject(forKey: Self.startingKey)
                Self.log.error("plugins=\(crashed.sorted().joined(separator: ","), privacy: .public) were starting when the app quit; skipped")
                AlohaDiagnostics.shared.record(
                    String(format: L.string("plugin.crashed.log"), crashed.sorted().joined(separator: "、")),
                    level: "warn", tag: "plugin")
            }
            // LiveContainer kills the guest app without a
            // clean quit, so the crashed-while-starting guard
            // would skip the 官方源 plugin on every later
            // launch and leave the sandbox with no audio
            // source at all (Jack 2026-12-17). It is our own
            // parse-only plugin: always retry it; third-party
            // plugins keep Coda's skip-until-manual-start.
            let starts = plugins.filter {
                $0.isApproved && isInUse($0)
                    && (!crashed.contains($0.id) || $0.id == "aloha-channels")
            }.compactMap { start($0.id) }
            for start in starts { await start.value }
            isBootstrapped = true
            // Refresh user-added indexes (and with them update
            // offers) in the background on every launch,
            // unless Manage › Auto Update Sources is off
            // (manual checks on the plugin page still run).
            if AlohaSourceAutoUpdate.isOn {
                Task { @MainActor in
                    await refreshIndexes()
                    await checkUpdateURLs()
                }
            }
        }
        bootstrapTask = task
        await task.value
    }

    private func load() {
        let url = AlohaPluginDirectories.packages.appendingPathComponent(Self.registryFile)
        if let data = try? Data(contentsOf: url), let registry = try? JSONDecoder().decode(Registry.self, from: data) {
            plugins = registry.plugins.filter { FileManager.default.fileExists(atPath: AlohaPluginDirectories.package($0.id).path) }
            states = registry.states
            indexes = registry.indexes
        }
        cleanupLegacySeededIndexIfNeeded()
        migrateAlohaPluginsIndexIfNeeded()
    }

    /// The Aloha-plugins repo unified on Coda's extension and a
    /// single index (Jack 2026-12-22): an added `index.json`
    /// address for that repo becomes `coda-index.json`, and its
    /// cached entry URLs swap `.alohaPlugin` for `.codaplugin`
    /// so installs work before the next refresh. If both
    /// addresses were added, the duplicate goes.
    /// The one Aloha plugin source address (Jack
    /// 2026-12-22, unified on Coda's extension/index): the
    /// repo's `index.json` address is its old name and is
    /// canonicalized to this wherever it arrives — already
    /// added (migration below) or added now (`addIndex`).
    /// No source is seeded by default; the user adds it.
    static let alohaPluginsIndexURL =
        "https://raw.githubusercontent.com/TheSkyAloha/Aloha-plugins/main/coda-index.json"
    private static let legacyAlohaPluginsIndexURL =
        "https://raw.githubusercontent.com/TheSkyAloha/Aloha-plugins/main/index.json"

    private func migrateAlohaPluginsIndexIfNeeded() {
        let oldURL = Self.legacyAlohaPluginsIndexURL
        let newURL = Self.alohaPluginsIndexURL
        guard indexes.contains(where: { $0.url == oldURL }) else { return }
        if indexes.contains(where: { $0.url == newURL }) {
            indexes.removeAll { $0.url == oldURL }
        } else if let position = indexes.firstIndex(where: { $0.url == oldURL }) {
            indexes[position].url = newURL
            for entry in indexes[position].entries.indices {
                indexes[position].entries[entry].url = indexes[position].entries[entry].url
                    .replacingOccurrences(of: ".alohaPlugin?", with: ".codaplugin?")
            }
        }
        save()
    }

    /// Removes the formerly seeded index once. It was inserted by
    /// the app, not added by the user, so it goes even though the
    /// launch refresh may have filled its entries; the done flag
    /// keeps a later manual add of the same address.
    private func cleanupLegacySeededIndexIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.legacySeedCleanupKey) else { return }
        defaults.set(true, forKey: Self.legacySeedCleanupKey)
        defaults.removeObject(forKey: "aloha.plugins.defaultIndexRemoved")
        let before = indexes.count
        indexes.removeAll { $0.url == Self.legacySeededIndexURL }
        if indexes.count != before { save() }
    }

    private func save() {
        publishSourceNames()
        let registry = Registry(plugins: plugins.filter { !$0.isDevelopment }, states: states, indexes: indexes)
        guard let data = try? JSONEncoder().encode(registry) else { return }
        try? data.write(to: AlohaPluginDirectories.packages.appendingPathComponent(Self.registryFile), options: .atomic)
    }

    func plugin(_ id: String) -> AlohaInstalledPlugin? { plugins.first { $0.id == id } }

    func state(of source: String) -> AlohaPluginSourceState { states[source] ?? .disabled }

    func status(of plugin: String) -> Status { statuses[plugin] ?? .stopped }

    private func isInUse(_ plugin: AlohaInstalledPlugin) -> Bool {
        plugin.manifest.sources.contains { state(of: $0.id) != .disabled }
    }

    /// The plugin that serves a source id, if one is installed.
    func owner(ofSource source: String) -> AlohaInstalledPlugin? {
        plugins.first { $0.manifest.sources.contains { $0.id == source } }
    }

    /// Sources shown as platforms: installed, approved, enabled
    /// and registered. No plugin, no platform.
    var enabledSources: [(plugin: AlohaInstalledPlugin, source: AlohaPluginManifest.Source)] {
        plugins.flatMap { plugin in
            plugin.manifest.sources
                .filter { state(of: $0.id) == .enabled && platforms[$0.id] != nil }
                .map { (plugin, $0) }
        }
    }

    /// Enabled platform sources plus source-only/foreign
    /// stream sources. Account cards are drawn from this
    /// minus the 默认音源 plugin (aloha-channels), which is
    /// parse-only and has no account card (Jack
    /// 2026-12-19); it stays in this list because
    /// `officialSourcePluginActive` gates on it.
    var cardSources: [(plugin: AlohaInstalledPlugin, source: AlohaPluginManifest.Source)] {
        plugins.flatMap { plugin in
            plugin.manifest.sources
                .filter { state(of: $0.id) == .enabled
                    && (platforms[$0.id] != nil || foreignSourceIDs.contains($0.id)
                        // Manifest-declared source-only (the
                        // 默认音源 requires playback only): the
                        // catalog gate must not
                        // wait on the runtime registration
                        // callback, or a fresh sandbox install
                        // shows no source until a restart
                        // (Jack 2026-12-17). Playback routes
                        // still require registration
                        // (`foreignStreamSources`).
                        || $0.requires.allSatisfy {
                            $0 == "playback.audio@1" || $0 == "lyrics@1" || $0.hasPrefix("x.")
                        }) }
                .map { (plugin, $0) }
        }
    }

    /// 默认音源 plugin (aloha-channels/aloha-original)
    /// installed, enabled and switched on （使用此音源 in
    /// 推荐音源）: counts as the default source for
    /// home/search/catalog content (Jack 2026-12-12),
    /// same as adding the source address.
    var officialSourcePluginActive: Bool {
        cardSources.contains { $0.plugin.id == "aloha-channels" && $0.source.id == "aloha-original" }
            && AlohaAggregateMode.shared.isBrowsing("aloha-original", signedIn: false, noAuth: true)
    }

    /// 默认音源 plugin installed, regardless of enabled
    /// state or the 使用此音源 toggle: 音乐类 推荐音源 in
    /// 来源与账号 corresponds to its channels (Jack
    /// 2026-12-12, 2026-12-19).
    var officialSourcePluginInstalled: Bool {
        plugins.contains { plugin in
            plugin.id == "aloha-channels"
                && plugin.manifest.sources.contains { $0.id == "aloha-original" }
        }
    }

    /// Display name for the parse-only source plugin
    /// (aloha-channels), read from the installed plugin's
    /// own manifest `name` in the interface language —
    /// like every Coda plugin, renaming the plugin renames
    /// it here with no host update (Jack 2026-12-20).
    /// Not installed (or an empty manifest name): the
    /// bundled fallback name, five languages.
    var officialSourceDisplayName: String {
        let name = plugin("aloha-channels")?.manifest.name.localized
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? L.string("sources.official") : name
    }

    /// Enabled foreign/source-only stream sources with their
    /// runtime, for the playback chain (Coda ScriptAudioSource
    /// foreign mode). Aggregate card toggle gates use.
    var foreignStreamSources: [(plugin: AlohaInstalledPlugin, source: AlohaPluginManifest.Source, runtime: AlohaPluginRuntime)] {
        plugins.flatMap { plugin in
            plugin.manifest.sources.compactMap { source in
                guard state(of: source.id) == .enabled,
                      foreignSourceIDs.contains(source.id),
                      let runtime = runtimes[plugin.id],
                      runtime.sourceRegistrations[source.id]?
                        .has("playback.audio@1", "getAudioSource") == true
                else { return nil }
                return (plugin, source, runtime)
            }
        }
    }

    /// The running platform for a source id, when enabled.
    func platform(forSource sourceID: String) -> AlohaScriptPlatform? {
        guard state(of: sourceID) == .enabled else { return nil }
        return platforms[sourceID]
    }

    /// The running runtime for a source id (enabled or matchOnly), if available.
    func runtime(forSource sourceID: String) -> AlohaPluginRuntime? {
        guard state(of: sourceID) != .disabled,
              let plugin = owner(ofSource: sourceID),
              let runtime = runtimes[plugin.id],
              runtime.sourceRegistrations[sourceID] != nil else { return nil }
        return runtime
    }

    /// Whether an active plugin (`enabled` or `matchOnly`) can fetch lyrics for `provider`.
    func canFetchLyrics(provider: String) -> Bool {
        runtime(forSource: provider)?
            .sourceRegistrations[provider]?
            .has("lyrics@1", "getLyrics") == true
    }

    /// Whether an active plugin (`enabled` or `matchOnly`) can search songs for `provider`.
    func canSearchSongs(provider: String) -> Bool {
        runtime(forSource: provider)?
            .sourceRegistrations[provider]?
            .has("search@1", "searchSongs") == true
    }

    /// Searches a platform via its installed plugin (enabled or matchOnly).
    /// (Coda `searchSongs`, `PluginManager.swift:268-275`; used
    /// by global search/import/lyrics matching since 2026-12-13.)
    func searchSongs(provider: String, keyword: String, limit: Int = 10) async throws -> [AlohaPluginSong] {
        guard let runtime = runtime(forSource: provider),
              runtime.sourceRegistrations[provider]?.has("search@1", "searchSongs") == true else { return [] }
        let value = try await runtime.invoke(source: provider, capability: "search@1", member: "searchSongs",
                                             [.string(keyword), .number(Double(limit)), .number(0)])
        return AlohaPluginModels.songs(value, provider: provider)
    }

    /// Fetches lyrics for a song via its installed plugin (enabled or matchOnly).
    /// (Coda `lyrics`, `PluginManager.swift:277-284`.)
    func lyrics(provider: String, song: AlohaPluginSong) async throws -> AlohaPluginLyrics? {
        guard let runtime = runtime(forSource: provider),
              runtime.sourceRegistrations[provider]?.has("lyrics@1", "getLyrics") == true else { return nil }
        let value = try await runtime.invoke(source: provider, capability: "lyrics@1", member: "getLyrics",
                                             [AlohaPluginModels.json(song)])
        return try AlohaPluginModels.lyrics(value)
    }

    /// Recomputes `lyricProviders` whenever plugins start, stop, register, or change state.
    private func refreshLyricProviders() {
        var candidates: [String] = []
        var seen = Set<String>()
        for plugin in plugins {
            guard let runtime = runtimes[plugin.id] else { continue }
            for source in plugin.manifest.sources {
                guard state(of: source.id) != .disabled,
                      runtime.sourceRegistrations[source.id]?.has("lyrics@1", "getLyrics") == true,
                      seen.insert(source.id).inserted else { continue }
                candidates.append(source.id)
            }
        }
        candidates.sort()
        guard candidates != lyricProviders else { return }
        lyricProviders = candidates
    }

    // MARK: - Running (PluginManager.swift:320-445)

    @discardableResult
    func start(_ id: String) -> Task<Void, Never>? {
        guard let plugin = plugin(id), plugin.isApproved, runtimes[id] == nil else { return nil }
        let directory = plugin.isDevelopment ? developmentDirectory(of: plugin) : AlohaPluginDirectories.package(id)
        let runtime = AlohaPluginRuntime(manifest: plugin.manifest, directory: directory, dataDirectory: AlohaPluginDirectories.data(id),
                                          legacyKeys: plugin.legacyKeys)
        runtime.onRegistration = { [weak self] source, registration in
            Task { @MainActor in self?.registered(source, registration, plugin: id) }
        }
        runtime.onLog = { [weak self] level, message in
            Task { @MainActor in self?.record(id, level, message) }
        }
        runtimes[id] = runtime
        statuses[id] = .starting
        crashedPlugins.remove(id)
        Self.markStarting(id, true)
        return Task {
            do {
                try await runtime.start()
                Self.markStarting(id, false)
                guard runtimes[id] === runtime else { return }
                statuses[id] = .running
                // Registrations made during activation arrive before this.
                for (source, registration) in runtime.sourceRegistrations { registered(source, registration, plugin: id) }
            } catch {
                Self.markStarting(id, false)
                let message = (error as? AlohaPluginError)?.message ?? error.localizedDescription
                record(id, "error", message)
                stop(id)
                statuses[id] = .failed(message)
            }
        }
    }

    private static func markStarting(_ id: String, _ starting: Bool) {
        var ids = Set(UserDefaults.standard.stringArray(forKey: startingKey) ?? [])
        if starting { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(ids.sorted(), forKey: startingKey)
    }

    func stop(_ id: String) {
        guard let runtime = runtimes.removeValue(forKey: id) else { return }
        for source in runtime.manifest.sources {
            platforms[source.id] = nil
            foreignSourceIDs.remove(source.id)
        }
        runtime.stop()
        statuses[id] = .stopped
        refreshLyricProviders()
    }

    func restart(_ id: String) {
        stop(id)
        start(id)
    }

    /// Interface language changed: setup.language is
    /// baked into each runtime at start
    /// (AlohaPluginRuntime.swift setupObject), so
    /// running plugins restart to re-register their
    /// titles/content in the new language; source
    /// names republish at once.
    func restartRunningForLanguageChange() {
        publishSourceNames()
        for id in Array(runtimes.keys) { restart(id) }
    }

    private func registered(_ source: String, _ registration: AlohaPluginSourceRegistration, plugin id: String) {
        guard let runtime = runtimes[id], let manifestSource = runtime.manifest.sources.first(where: { $0.id == source }) else { return }
        let foreign = registration.value("playback.audio@1", "foreignSongs")?.bool == true
        let isSourceOnly = registration.capabilities.keys.allSatisfy { $0 == "playback.audio@1" || $0 == "lyrics@1" || $0.hasPrefix("x.") }
        if foreign || isSourceOnly
            || (state(of: source) == .matchOnly && registration.has("search@1", "searchSongs")
                && registration.has("playback.audio@1", "getAudioSource")) {
            // Not shown as a platform: it only finds and plays other platforms' songs.
            foreignSourceIDs.insert(source)
        } else {
            foreignSourceIDs.remove(source)
        }
        if isSourceOnly {
            platforms[source] = nil
            refreshLyricProviders()
            return
        }
        if let existing = platforms[source], existing.runtime === runtime {
            existing.update(registration)
        } else {
            platforms[source] = AlohaScriptPlatform(runtime: runtime, source: manifestSource, registration: registration)
        }
        if state(of: source) == .enabled, let platform = platforms[source] {
            // A saved login on this platform finds its platform now.
            AlohaAccountStore.shared.restoreSession(onArrivalOf: platform)
        }
        refreshLyricProviders()
    }

    private func record(_ id: String, _ level: String, _ message: String) {
        var entries = LogStore.shared.entriesByPlugin[id] ?? []
        entries.append(LogEntry(date: Date(), level: level, message: String(message.prefix(2000))))
        if entries.count > 100 { entries.removeFirst(entries.count - 100) }
        LogStore.shared.entriesByPlugin[id] = entries
        let name = plugin(id)?.manifest.name.localized ?? id
        switch level {
        case "error": AlohaDiagnostics.shared.record("\(name)：\(message.prefix(500))", level: "error", tag: "plugin")
        case "warn": AlohaDiagnostics.shared.record("\(name)：\(message.prefix(500))", level: "warn", tag: "plugin")
        default: break
        }
    }

    private func publishSourceNames() {
        var names: [String: String] = [:]
        for plugin in plugins {
            for source in plugin.manifest.sources { names[source.id] = source.name.localized }
        }
        AlohaPluginSourceDirectory.names = names
    }

    // MARK: - States (PluginManager.swift:447-485)

    func setState(_ state: AlohaPluginSourceState, for source: String) {
        guard let plugin = owner(ofSource: source) else { return }
        states[source] = state
        save()
        if state == .disabled, !isInUse(plugin) {
            stop(plugin.id)
            return
        }
        guard plugin.isApproved else { return }
        if runtimes[plugin.id] == nil {
            start(plugin.id)
        } else if let runtime = runtimes[plugin.id], let registration = runtime.sourceRegistrations[source] {
            registered(source, registration, plugin: plugin.id)
        }
    }

    /// The user confirmed the plugin's platforms, permissions and hosts for
    /// this exact package; `legacy` lists the old platforms whose saved login
    /// it may take over.
    func approve(_ id: String, legacy: [String]) {
        guard let index = plugins.firstIndex(where: { $0.id == id }) else { return }
        plugins[index].approvedDigest = plugins[index].digest
        plugins[index].legacyGrants = legacy.filter { plugins[index].manifest.legacy?[$0] != nil }
        for source in plugins[index].manifest.sources where states[source.id] == nil || states[source.id] == .disabled {
            states[source.id] = .enabled
        }
        if id == "aloha-channels" {
            // Enabling the 官方源 must give parsing at once:
            // a fresh LiveContainer sandbox can carry a stale
            // card-off / disabled aggregate state (shared
            // defaults) while the plugin registry is new, and
            // that silently gated every route off
            // (Jack 2026-12-17). Clear it here; the card can
            // still be switched off afterwards.
            AlohaAggregateMode.shared.setUsingGuest(["aloha-original"], on: true)
            crashedPlugins.remove(id)
        }
        installLXAllIfDefaultSource(id)
        save()
        restart(id)
    }

    // MARK: - Installing (PluginManager.swift:487-614)

    /// Unpacks and checks a `.codaplugin` without installing it.
    nonisolated func stage(_ data: Data, origin: AlohaInstalledPlugin.Origin, expectedSHA256: String? = nil) async throws -> AlohaStagedPlugin {
        if let expectedSHA256, !expectedSHA256.isEmpty {
            guard Data(CryptoKit.SHA256.hash(data: data)).hexString == expectedSHA256.lowercased() else { throw InstallError.digestMismatch }
        }
        let directory = AlohaPluginDirectories.staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try AlohaPluginArchive.extract(data, to: directory)
            return try await stage(directory: directory, origin: origin)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    nonisolated func stage(directory: URL, origin: AlohaInstalledPlugin.Origin) async throws -> AlohaStagedPlugin {
        let manifestData = try Data(contentsOf: directory.appendingPathComponent("plugin.json"))
        let manifest = try JSONDecoder().decode(AlohaPluginManifest.self, from: manifestData)
        try manifest.validate()
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent(manifest.main).path) else {
            throw InstallError.missingMain
        }
        let digest = try AlohaPluginArchive.digest(of: directory)
        let signature = AlohaPluginArchive.signature(in: directory).flatMap { $0.verifies(digest: digest) ? $0 : nil }
        return try await MainActor.run {
            for source in manifest.sources {
                if let other = owner(ofSource: source.id), other.id != manifest.id { throw InstallError.sourceTaken(source.id, by: other.id) }
            }
            let replacing = plugin(manifest.id)
            if let pinned = replacing?.pinnedKey, signature?.publicKey != pinned { throw InstallError.signatureMismatch }
            return AlohaStagedPlugin(manifest: manifest, directory: directory, digest: digest, origin: origin,
                                     signature: signature, replacing: replacing)
        }
    }

    /// Moves a staged plugin into place. New plugins start disabled; an
    /// update of a running plugin keeps running only if its content is unchanged.
    @discardableResult
    func install(_ staged: AlohaStagedPlugin) throws -> AlohaInstalledPlugin {
        let id = staged.manifest.id
        stop(id)
        let target = AlohaPluginDirectories.package(id)
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: target.path) {
            _ = try fileManager.replaceItemAt(target, withItemAt: staged.directory)
        } else {
            try fileManager.moveItem(at: staged.directory, to: target)
        }
        var installed = AlohaInstalledPlugin(manifest: staged.manifest, digest: staged.digest, origin: staged.origin, installedAt: Date(),
                                             pinnedKey: staged.replacing?.pinnedKey ?? staged.signature?.publicKey,
                                             approvedDigest: staged.replacing?.approvedDigest, legacyGrants: staged.replacing?.legacyGrants ?? [],
                                             signedBy: staged.signature?.publicKey)
        if !installed.isApproved { installed.approvedDigest = staged.replacing?.approvedDigest }
        plugins.removeAll { $0.id == id }
        plugins.append(installed)
        plugins.sort { $0.manifest.name.localized.localizedStandardCompare($1.manifest.name.localized) == .orderedAscending }
        updates[id] = nil
        save()
        if installed.isApproved, isInUse(installed) { start(id) }
        installLXAllIfDefaultSource(id)
        return installed
    }

    func discard(_ staged: AlohaStagedPlugin) {
        try? FileManager.default.removeItem(at: staged.directory)
    }

    func stage(fileAt url: URL) async throws -> AlohaStagedPlugin {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if values.isDirectory == true {
            let directory = AlohaPluginDirectories.staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: AlohaPluginDirectories.staging, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: directory)
            do {
                return try await stage(directory: directory, origin: .file(url.lastPathComponent))
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
        }
        guard (values.fileSize ?? 0) <= AlohaPluginArchive.sizeLimit else { throw AlohaPluginArchive.Failure.tooLarge }
        return try await stage(try Data(contentsOf: url), origin: .file(url.lastPathComponent))
    }

    func stage(remote address: String, expectedSHA256: String? = nil, index: String? = nil) async throws -> AlohaStagedPlugin {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" else {
            throw InstallError.download(L.string("plugin.error.httpsOnly"))
        }
        let data = try await Self.download(url)
        let origin: AlohaInstalledPlugin.Origin = index.map { .index(index: $0, url: address) } ?? .url(address)
        return try await stage(data, origin: origin, expectedSHA256: expectedSHA256)
    }

    private nonisolated static func download(_ url: URL) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        // Index/package downloads must not serve a cached copy:
        // a stale index.json hides plugin updates entirely.
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw InstallError.download("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        guard data.count <= AlohaPluginArchive.sizeLimit else { throw AlohaPluginArchive.Failure.tooLarge }
        return data
    }

    func uninstall(_ id: String) {
        stop(id)
        guard let plugin = plugin(id) else { return }
        for source in plugin.manifest.sources { states[source.id] = nil }
        plugins.removeAll { $0.id == id }
        if !plugin.isDevelopment { try? FileManager.default.removeItem(at: AlohaPluginDirectories.package(id)) }
        clearData(id, restarting: false)
        LogStore.shared.entriesByPlugin[id] = nil
        statuses[id] = nil
        save()
    }

    /// Clears the plugin's storage, cookies and keychain slots. Old platform
    /// keychain items are never removed here.
    func clearData(_ id: String, restarting: Bool = true) {
        let running = runtimes[id] != nil
        stop(id)
        if let plugin = plugin(id) {
            AlohaPluginSecrets(pluginID: id, slots: plugin.manifest.secrets ?? [], legacyKeys: []).clear()
        }
        try? FileManager.default.removeItem(at: AlohaPluginDirectories.data.appendingPathComponent(id, isDirectory: true))
        if restarting, running { start(id) }
    }

    // MARK: - Plugin indexes and updates (PluginManager.swift:616-677)

    func addIndex(_ address: String) async throws {
        // The Aloha-plugins repo's old `index.json` address
        // lands on the unified `coda-index.json` at once,
        // not at the next launch's migration, so its entries
        // carry `.codaplugin` URLs from the first fetch.
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonical = trimmed == Self.legacyAlohaPluginsIndexURL
            ? Self.alohaPluginsIndexURL : trimmed
        guard let url = URL(string: canonical), url.scheme == "https" else {
            throw InstallError.download(L.string("plugin.error.httpsOnly"))
        }
        let index = try await Self.fetchIndex(url)
        indexes.removeAll { $0.url == index.url }
        indexes.append(index)
        save()
        refreshUpdates()
    }

    func removeIndex(_ url: String) {
        indexes.removeAll { $0.url == url }
        save()
        refreshUpdates()
    }

    func refreshIndexes() async {
        for index in indexes {
            guard let url = URL(string: index.url), let fresh = try? await Self.fetchIndex(url) else { continue }
            if let position = indexes.firstIndex(where: { $0.url == index.url }) { indexes[position] = fresh }
        }
        save()
        refreshUpdates()
    }

    private nonisolated static func fetchIndex(_ url: URL) async throws -> AlohaPluginIndex {
        struct Document: Decodable {
            var name: String?
            var plugins: [AlohaPluginIndex.Entry]
        }
        let data = try await download(url)
        let document = try JSONDecoder().decode(Document.self, from: data)
        return AlohaPluginIndex(url: url.absoluteString, name: document.name ?? url.host ?? url.absoluteString,
                                entries: document.plugins, fetchedAt: Date())
    }

    /// Newer versions offered by an index or `updateURL`, by plugin id.
    func refreshUpdates() {
        var found: [String: AlohaPluginIndex.Entry] = [:]
        for plugin in plugins where !plugin.isDevelopment {
            let installed = AlohaSemanticVersion(plugin.manifest.version)
            for index in indexes {
                guard let entry = index.entries.first(where: { $0.id == plugin.id }),
                      let offered = AlohaSemanticVersion(entry.version), let installed, offered > installed else { continue }
                if let current = found[plugin.id], let currentVersion = AlohaSemanticVersion(current.version), currentVersion >= offered { continue }
                found[plugin.id] = entry
            }
        }
        updates = found
    }

    /// Checks each plugin's own `updateURL` (`{ version, url, sha256 }`).
    func checkUpdateURLs() async {
        struct Offer: Decodable { var version: String; var url: String; var sha256: String? }
        for plugin in plugins where !plugin.isDevelopment && updates[plugin.id] == nil {
            guard let address = plugin.manifest.updateURL, let url = URL(string: address), url.scheme == "https",
                  let data = try? await Self.download(url), let offer = try? JSONDecoder().decode(Offer.self, from: data),
                  let offered = AlohaSemanticVersion(offer.version), let installed = AlohaSemanticVersion(plugin.manifest.version),
                  offered > installed else { continue }
            updates[plugin.id] = .init(id: plugin.id, name: plugin.manifest.name.localized, version: offer.version,
                                       url: offer.url, sha256: offer.sha256)
        }
    }

    // MARK: - Migration from the pre-0.1.6 Aloha layout

    /// The inferred runtime kept packages in
    /// `ApplicationSupport/Aloha/PlatformPlugins/<id>/`
    /// (`plugin.json` + `index.js` + `storage.json`), the
    /// enabled set in `aloha.platformPlugins.enabled`, and
    /// secrets in a JSON blob under `aloha-plugin-<id>`.
    /// Move each package into the registry once; an enabled
    /// plugin stays enabled (approved for its exact digest),
    /// storage and declared secret slots carry over.
    private func migrateLegacyLayoutIfNeeded() {
        let defaults = UserDefaults.standard
        let migrationKey = "aloha.plugins.migratedLegacyLayout"
        guard !defaults.bool(forKey: migrationKey) else { return }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let legacyRoot = base.appendingPathComponent("Aloha/PlatformPlugins", isDirectory: true)
        let enabled = Set(defaults.stringArray(forKey: "aloha.platformPlugins.enabled") ?? [])
        let directories = (try? FileManager.default.contentsOfDirectory(at: legacyRoot, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for directory in directories {
            guard let manifestData = try? Data(contentsOf: directory.appendingPathComponent("plugin.json")),
                  let manifest = try? JSONDecoder().decode(AlohaPluginManifest.self, from: manifestData),
                  plugin(manifest.id) == nil,
                  (try? manifest.validate()) != nil else { continue }
            let target = AlohaPluginDirectories.package(manifest.id)
            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where file.lastPathComponent != "storage.json" {
                let destination = target.appendingPathComponent(file.lastPathComponent)
                try? FileManager.default.removeItem(at: destination)
                try? FileManager.default.copyItem(at: file, to: destination)
            }
            // The old runtime always wrote the entry as index.js.
            if manifest.main != "index.js",
               !FileManager.default.fileExists(atPath: target.appendingPathComponent(manifest.main).path),
               FileManager.default.fileExists(atPath: target.appendingPathComponent("index.js").path) {
                try? FileManager.default.copyItem(at: target.appendingPathComponent("index.js"),
                                                  to: target.appendingPathComponent(manifest.main))
            }
            guard FileManager.default.fileExists(atPath: target.appendingPathComponent(manifest.main).path),
                  let digest = try? AlohaPluginArchive.digest(of: target) else {
                try? FileManager.default.removeItem(at: target)
                continue
            }
            let dataDirectory = AlohaPluginDirectories.data(manifest.id)
            let legacyStorage = directory.appendingPathComponent("storage.json")
            if FileManager.default.fileExists(atPath: legacyStorage.path) {
                try? FileManager.default.copyItem(at: legacyStorage,
                                                  to: dataDirectory.appendingPathComponent("storage.json"))
            }
            // Secret slots: old JSON blob -> one keychain item per slot.
            let blob = MusicServerKeychain(service: "aloha-plugin-" + manifest.id).passwords()
            let secrets = AlohaPluginSecrets(pluginID: manifest.id, slots: manifest.secrets ?? [], legacyKeys: [])
            for slot in manifest.secrets ?? [] {
                if let value = blob[slot] { try? secrets.set(slot, value) }
            }
            let wasEnabled = enabled.contains(manifest.id)
            plugins.append(AlohaInstalledPlugin(
                manifest: manifest, digest: digest, origin: .file(manifest.id + ".codaplugin"),
                installedAt: Date(), approvedDigest: wasEnabled ? digest : nil))
            if wasEnabled {
                for source in manifest.sources { states[source.id] = .enabled }
            }
            AlohaDiagnostics.shared.record("migrated platform plugin \(manifest.id)", level: "info", tag: "plugin")
        }
        plugins.sort { $0.manifest.name.localized.localizedStandardCompare($1.manifest.name.localized) == .orderedAscending }
        save()
        defaults.set(true, forKey: migrationKey)
    }

    // MARK: - Development plugins (PluginManager.swift:795-824)

    #if DEBUG
    /// DEBUG builds load every plugin folder under `ALOHA_PLUGIN_DEV_DIR`
    /// directly, approved and enabled, so scripts can be edited without packaging.
    private func loadDevelopmentPlugins() {
        guard let path = ProcessInfo.processInfo.environment["ALOHA_PLUGIN_DEV_DIR"], !path.isEmpty else { return }
        let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for folder in folders + [root] {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("plugin.json")),
                  let manifest = try? JSONDecoder().decode(AlohaPluginManifest.self, from: data) else { continue }
            do { try manifest.validate() } catch {
                Self.log.error("dev plugin \(folder.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                continue
            }
            plugins.removeAll { $0.id == manifest.id }
            let digest = (try? AlohaPluginArchive.digest(of: folder)) ?? UUID().uuidString
            plugins.append(AlohaInstalledPlugin(manifest: manifest, digest: digest, origin: .development(folder.path), installedAt: Date(),
                                                approvedDigest: digest, legacyGrants: Array((manifest.legacy ?? [:]).keys)))
            for source in manifest.sources where states[source.id] == nil { states[source.id] = .enabled }
        }
    }
    #endif

    private func developmentDirectory(of plugin: AlohaInstalledPlugin) -> URL {
        if case .development(let path) = plugin.origin { return URL(fileURLWithPath: path, isDirectory: true) }
        return AlohaPluginDirectories.package(plugin.id)
    }
}

/// Names of every installed plugin source, readable off the main actor.
/// (Coda `PluginSourceDirectory`, `PluginManager.swift:826-836`.)
enum AlohaPluginSourceDirectory {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var storage: [String: String] = [:]

    static var names: [String: String] {
        get { lock.withLock { storage } }
        set { lock.withLock { storage = newValue } }
    }

    static func name(_ id: String) -> String? { names[id] }
}
