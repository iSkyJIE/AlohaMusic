import Foundation
import Combine

// MARK: - LX source library store (Yingxia `LXSourceLibrary` UI half)
//
// The ObservableObject the settings UI and the player share. It
// owns the core `LXSourceLibrary` (metadata + scripts on disk) and
// the `JSCSourceRuntime` (loaded sessions), and translates between
// them:
//
// - Import (URL / pasted text / file data): download or take the
//   text, store the script, load it in the runtime to discover
//   its declared platforms — a script that cannot load is not
//   saved. A failed import never leaves a half-added source.
// - Management: enable / disable / move-to-top / delete / update
//   from the script's @updateUrl (else the import origin). An
//   update that downloads the same version and bytes again is a
//   no-op; a startup check and an "Update All" entry cover every
//   source at once (see `checkForUpdates`).
// - Playback: `providersAndRoutes()` builds one `LXMusicProvider`
//   per enabled source plus its routes, in list order, to be
//   appended after the subscription channels in the resolver.
//   Sources that never loaded (empty declared platforms) are
//   skipped — they cannot resolve anything.
//
// Import errors are `LXImportError` with a localization key; the
// UI shows the key, never the script's own text.

enum LXImportError: Error {
    case invalidURL
    case downloadFailed
    case notText
    case tooLarge
    case loadFailed
    case noOrigin
    /// The script loaded but plays none of the catalogs Yingxia
    /// searches (QQ Music, NetEase Cloud Music, Kuwo, Migu)
    /// (Yingxia `MusicLXSources.swift:178-193`).
    case declaresNothing

    var localizationKey: String {
        switch self {
        case .invalidURL: return "lx.import.invalidURL"
        case .downloadFailed: return "lx.import.downloadFailed"
        case .notText: return "lx.import.notText"
        case .tooLarge: return "lx.import.tooLarge"
        case .loadFailed: return "lx.import.loadFailed"
        case .noOrigin: return "lx.import.noOrigin"
        case .declaresNothing: return "lx.import.declaresNothing"
        }
    }
}

/// One source's outcome in an update check.
private enum LXUpdateCheckOutcome: Sendable {
    case updated
    case upToDate
    case failed
}

/// The outcome of one update check over the sources that have an
/// update address (their script's @updateUrl, else their import
/// origin). Sources with no update address are not counted — they
/// cannot be updated, which is expected, not a failure.
/// Outcome of installing the whole catalog set
/// (pdone/lx-music-source + liuyunss/LX-source).
struct LXAllInstallResult: Equatable, Sendable {
    var installed: Int = 0
    var skipped: Int = 0
    var failed: Int = 0
}

/// One source's latency check (Coda `CustomSourceStore.Latency`,
/// CustomSourceStore.swift:40-44); not stored.
enum LXLatency: Equatable {
    case measuring
    case measured(milliseconds: Int)
    case failed(String)
}

struct LXUpdateCheckResult: Equatable, Sendable {
    var updated: Int = 0
    var upToDate: Int = 0
    var failed: Int = 0
    var checkedAt: Date = Date()
}

@MainActor
final class LXSourceLibraryStore: ObservableObject {
    /// Download timeout for an import from a URL.
    static let importTimeout: TimeInterval = 10

    @Published private(set) var sources: [LXSource] = []
    /// The outcome of the last update check (startup or "Update
    /// All"), so the settings page can keep failures visible.
    @Published private(set) var lastCheckResult: LXUpdateCheckResult?
    /// Source ids whose script failed to load at the last
    /// `refresh()` (their stored platforms stay listed, so the
    /// resolver still asks them — the settings row shows the
    /// failure instead of hiding it, 1.0.103 audit Area 7 G23).
    @Published private(set) var loadFailedIDs: Set<String> = []
    /// Health store the refresh records load failures in (set
    /// by the module; nil = no recording).
    var health: SourceHealthStore?

    /// The check already running, if any: a second caller awaits
    /// the same run instead of downloading everything twice.
    private var updateCheckTask: Task<LXUpdateCheckResult, Never>?
    private var installAllTask: Task<LXAllInstallResult, Never>?
    @Published private(set) var installingAll = false
    /// Last latency check per source (Coda
    /// CustomSourceStore.swift:67-68).
    @Published private(set) var latencies: [String: LXLatency] = [:]
    private var latencyTasks: [String: Task<Void, Never>] = [:]
    var isMeasuringLatency: Bool { latencies.values.contains(.measuring) }
    /// Whether the once-per-launch startup check already ran.
    private var didRunStartupUpdateCheck = false

    private let library: LXSourceLibrary
    private let runtime = JSCSourceRuntime()
    private let session = URLSession(configuration: .ephemeral)

    init(dataDirectory: URL) {
        self.library = LXSourceLibrary(directory: dataDirectory)
        wireScriptLoader()
    }

    /// Test / preview entry point: an explicit directory.
    init(library: LXSourceLibrary) {
        self.library = library
        wireScriptLoader()
    }

    /// Give the runtime a way to fetch a script on demand
    /// (`musicUrl` reloads a missing session instead of failing):
    /// the live record and its script, or nil when the source is
    /// gone or disabled. Weak capture — the store owns the runtime.
    private func wireScriptLoader() {
        // `setScriptLoader` is nonisolated: the runtime is a plain
        // actor and this runs in `init`, which cannot await.
        runtime.setScriptLoader { [weak self] id in
            guard let self else { return nil }
            guard let source = self.sources.first(where: { $0.id == id }),
                  source.enabled,
                  let script = await self.library.scriptText(id) else { return nil }
            return (source, script)
        }
    }

    // MARK: Refresh + session warm-up

    /// Reload the list from disk and warm the runtime sessions for
    /// every enabled source. A source that fails to load now (its
    /// script fetches remote config that is gone, or it throws at
    /// load) is simply skipped for playback until the user updates
    /// it — the failure never blocks the other sources.
    ///
    /// Loads run in parallel: a sequential pass costs up to 20 s
    /// per source (the `inited` wait), so 16 sources could keep
    /// playback resolution waiting for minutes; in parallel the
    /// whole warm-up costs roughly the slowest single load.
    /// Declared-platform writes are applied afterwards, one by
    /// one, so the metadata file is never written concurrently.
    func refresh() async {
        sources = await library.loadAll()
        let updates = await withTaskGroup(of: (String, [String: [String]])?.self) { group in
            for source in sources where source.enabled {
                group.addTask {
                    guard let script = await self.library.scriptText(source.id) else { return nil }
                    do {
                        let declared = try await self.runtime.load(source: source, script: script)
                        return (source.id, self.encodeDeclared(declared))
                    } catch {
                        return nil
                    }
                }
            }
            var collected: [(String, [String: [String]])] = []
            for await item in group {
                if let item { collected.append(item) }
            }
            return collected
        }
        // A source that loaded once but fails now keeps its stored
        // platforms and routes — and is retried on every tap. The
        // failure is recorded against its health (per stored
        // platform, under the resolver's key) and kept visible in
        // settings, instead of silently staying broken (audit
        // Area 7 G23; Yingxia records the load failure the same
        // way its resolver records a resolve failure).
        let loadedIDs = Set(updates.map(\.0))
        var failedIDs: Set<String> = []
        for source in sources where source.enabled && !loadedIDs.contains(source.id) {
            failedIDs.insert(source.id)
            if let health {
                for platform in source.platforms {
                    try? await health.recordFailure(
                        "lx:\(source.id)|\(platform.rawValue)|resolve",
                        error: .invalidResponse("LX source failed to load"))
                }
            }
        }
        loadFailedIDs = failedIDs
        var changed = false
        for (id, encoded) in updates {
            guard let current = sources.first(where: { $0.id == id }),
                  encoded != current.sources else { continue }
            if (try? await library.updateSources(id: id, sources: encoded)) != nil {
                changed = true
            }
        }
        if changed {
            sources = await library.loadAll()
        }
    }

    /// Ask one LX source for an audio address (the extension LX
    /// bridge's ask, 1.0.103 audit Area 7 G24): the script's
    /// `musicUrl` for `key` at `quality`. The bridge picks the
    /// quality per source (`LXSourceKey.quality`, lossless
    /// fallback) and asks enabled sources in turn; this only
    /// forwards to the runtime.
    func lxMusicURL(source: LXSource, key: LXSourceKey, quality: LXQuality, musicInfo: [String: Any]) async throws -> String {
        try await runtime.musicUrl(source: source, key: key, quality: quality, musicInfo: musicInfo)
    }

    // MARK: Import

    /// Import from a URL the user pasted. Downloads the script
    /// (at most 9 MB), stores it, and loads it to discover its
    /// platforms. Returns the added source.
    func importFromURL(_ urlString: String) async throws -> LXSource {
        let text = try await downloadScript(from: urlString)
        return try await importScript(text, origin: urlString.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Download a script from a URL as UTF-8 text (at most 9 MB).
    private func downloadScript(from urlString: String) async throws -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host != nil else {
            throw LXImportError.invalidURL
        }
        var request = URLRequest(url: url, timeoutInterval: Self.importTimeout)
        request.setValue("AlohaMusic/1.0", forHTTPHeaderField: "User-Agent")
        let data: Data
        do {
            (data, _) = try await session.fetchData(for: request)
        } catch {
            throw LXImportError.downloadFailed
        }
        guard data.count <= LXSourceLibrary.maxScriptBytes else {
            throw LXImportError.tooLarge
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw LXImportError.notText
        }
        return text
    }

    /// Import pasted script text (or file data decoded as text).
    /// `origin` is the URL for updates, or nil for pasted/file
    /// imports (those cannot be updated from the network).
    func importScript(_ text: String, origin: String? = nil) async throws -> LXSource {
        // Dedupe (Yingxia MusicLXSources.swift:177-205): the
        // same script text is already added; a new script
        // from the same origin replaces it in place.
        let existing = await library.loadAll()
        let checksum = lxChecksum(Data(text.utf8))
        if let same = existing.first(where: { $0.checksum == checksum }) {
            sources = existing
            return same
        }
        if let origin, !origin.isEmpty,
           let prior = existing.first(where: { $0.origin == origin }) {
            do {
                let declared = try await runtime.load(source: prior, script: text)
                guard !declared.isEmpty else {
                    throw LXImportError.declaresNothing
                }
                let updated = try await library.update(
                    id: prior.id, script: text,
                    sources: encodeDeclared(declared)) ?? prior
                sources = await library.loadAll()
                return updated
            } catch let error as LXImportError {
                if let old = await library.scriptText(prior.id) {
                    _ = try? await runtime.load(source: prior, script: old)
                }
                throw error
            } catch {
                if let old = await library.scriptText(prior.id) {
                    _ = try? await runtime.load(source: prior, script: old)
                }
                throw LXImportError.loadFailed
            }
        }
        let added = try await library.add(script: text, origin: origin)
        do {
            let declared = try await runtime.load(source: added, script: text)
            // A script that plays none of the catalogs Yingxia
            // searches is not a source at all (Yingxia
            // `MusicLXSources.swift:178-193`): it is not saved.
            guard !declared.isEmpty else {
                _ = try? await library.remove(id: added.id)
                await runtime.drop(sourceID: added.id)
                throw LXImportError.declaresNothing
            }
            _ = try await library.updateSources(id: added.id, sources: encodeDeclared(declared))
        } catch let error as LXImportError {
            throw error
        } catch {
            // A script that cannot load is not saved: roll back.
            _ = try? await library.remove(id: added.id)
            await runtime.drop(sourceID: added.id)
            throw LXImportError.loadFailed
        }
        sources = await library.loadAll()
        return added
    }

    /// Import a file the user picked (`.fileImporter` hands over
    /// the bytes). The file must be UTF-8 script text. The file
    /// name is accepted for a future "import as" display and is
    /// not needed today.
    func importFileData(_ data: Data, fileName: String?) async throws -> LXSource {
        guard data.count <= LXSourceLibrary.maxScriptBytes else {
            throw LXImportError.tooLarge
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw LXImportError.notText
        }
        return try await importScript(text)
    }

    // MARK: Install all (pdone/lx-music-source + liuyunss/LX-source)

    /// Every bundled-catalog LX script, by raw GitHub path.
    /// The first 18 are pdone/lx-music-source (by directory);
    /// the last 7 are liuyunss/LX-source (root files, master):
    /// juhe 多源聚合， fish-music, xingchen 星尘， kh K×H,
    /// dialen, qingliang 轻量， sixyin 六音. fish-music
    /// carries the same script name (fish_music) as pdone's
    /// fish, so the name dedupe below skips whichever copy
    /// comes second. Only a few start enabled (the ones
    /// that still resolve; for liuyunss, its daily check
    /// had juhe/dialen answering on NetEase/QQ/Kugou);
    /// the rest install switched off so the ask chain stays
    /// short — the listener can switch any of them on in
    /// the LX list. HYW needs a key, so it starts off too.
    /// Scripts are fetched at install time, never bundled.
    static let allCatalog: [(path: String, enabledByDefault: Bool)] = [
        ("pdone/lx-music-source/main/changqing/latest.js", true),
        ("pdone/lx-music-source/main/doubao/latest.js", false),
        ("pdone/lx-music-source/main/feichangdao/latest.js", false),
        ("pdone/lx-music-source/main/fish/latest.js", true),
        ("pdone/lx-music-source/main/flower/latest.js", false),
        ("pdone/lx-music-source/main/grass/latest.js", false),
        ("pdone/lx-music-source/main/helloworld/latest.js", false),
        ("pdone/lx-music-source/main/huanyin/latest.js", false),
        ("pdone/lx-music-source/main/huibq/latest.js", true),
        ("pdone/lx-music-source/main/hyw/latest.js", false),
        ("pdone/lx-music-source/main/jiexiang/latest.js", false),
        ("pdone/lx-music-source/main/juhe/latest.js", false),
        ("pdone/lx-music-source/main/qdy/latest.js", false),
        ("pdone/lx-music-source/main/qingliang/latest.js", true),
        ("pdone/lx-music-source/main/suyin/latest.js", false),
        ("pdone/lx-music-source/main/xinghai/latest.js", true),
        ("pdone/lx-music-source/main/xinglan/latest.js", false),
        ("pdone/lx-music-source/main/yuningxi/latest.js", false),
        ("liuyunss/LX-source/master/juhe.js", true),
        ("liuyunss/LX-source/master/fish-music.js", false),
        ("liuyunss/LX-source/master/xingchen.js", false),
        ("liuyunss/LX-source/master/kh.js", false),
        ("liuyunss/LX-source/master/dialen.js", true),
        ("liuyunss/LX-source/master/qingliang.js", false),
        ("liuyunss/LX-source/master/sixyin-v1.2.1.js", false),
    ]

    /// Install every catalog script into the LX
    /// custom-source list, one by one. A source whose script
    /// name (or raw origin) is already in the list is skipped,
    /// so re-running only fills the gaps. The raw GitHub link
    /// is tried first and kept as the update origin; when it
    /// fails, the gh-proxy mirror is fetched instead. Newly
    /// installed sources start enabled only where the catalog
    /// says so; existing sources keep their switch state.
    /// Concurrent callers share one run.
    /// The LX catalog a plugin declared in its manifest
    /// (`lxSources`), remembered so the manual
    /// 「安装全部洛雪音源」 entry installs the same set
    /// without the plugin being reinstalled. Adding a
    /// source is then a plugin-only change: bump the
    /// 默认音源 plugin's list and version, the host does
    /// not change (Jack 2026-12-20).
    private static let declaredCatalogKey = "aloha.lx.declaredCatalog"

    private struct DeclaredEntry: Codable {
        var url: String
        var enabled: Bool
    }

    private var declaredCatalog: [DeclaredEntry] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.declaredCatalogKey),
                  let entries = try? JSONDecoder().decode([DeclaredEntry].self, from: data)
            else { return [] }
            return entries
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.declaredCatalogKey)
            }
        }
    }

    /// Records a plugin's declared LX catalog and installs
    /// it. Called when a plugin declaring `lxSources` is
    /// installed or approved.
    func installDeclaredLXSources(_ decls: [(url: String, enabled: Bool)]) async -> LXAllInstallResult {
        declaredCatalog = decls.map { DeclaredEntry(url: $0.url, enabled: $0.enabled) }
        return await installAllLXSources()
    }

    @discardableResult
    func installAllLXSources() async -> LXAllInstallResult {
        if let task = installAllTask { return await task.value }
        let task = Task { @MainActor [weak self] in
            guard let self else { return LXAllInstallResult() }
            self.installingAll = true
            let result = await self.runInstallAll()
            self.installingAll = false
            return result
        }
        installAllTask = task
        let result = await task.value
        installAllTask = nil
        return result
    }

    private func runInstallAll() async -> LXAllInstallResult {
        var result = LXAllInstallResult()
        let existing = await library.loadAll()
        sources = existing
        var names = Set(existing.map { Self.normalizedName($0.info.name) })
        let origins = Set(existing.compactMap(\.origin))
        // The plugin-declared catalog wins; the host table
        // below is only the fallback for a 默认音源 plugin
        // too old to declare one.
        let declared = declaredCatalog
        let catalog: [(url: String, enabledByDefault: Bool)] = declared.isEmpty
            ? Self.allCatalog.map { ("https://raw.githubusercontent.com/\($0.path)", $0.enabledByDefault) }
            : declared.map { ($0.url, $0.enabled) }
        for entry in catalog {
            let raw = entry.url
            if origins.contains(raw) {
                result.skipped += 1
                continue
            }
            do {
                let text: String
                do {
                    text = try await downloadScript(from: raw)
                } catch {
                    text = try await downloadScript(
                        from: "https://gh-proxy.org/" + raw)
                }
                let name = Self.normalizedName(
                    LXSourceInfo.parseHeader(script: text).name)
                if !name.isEmpty, names.contains(name) {
                    result.skipped += 1
                    continue
                }
                let added = try await importScript(text, origin: raw)
                if added.enabled != entry.enabledByDefault {
                    await setEnabled(added, enabled: entry.enabledByDefault)
                }
                if !name.isEmpty { names.insert(name) }
                result.installed += 1
            } catch {
                result.failed += 1
            }
        }
        sources = await library.loadAll()
        return result
    }

    private static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: Latency (Coda CustomSourceStore.swift:203-235,
    // CustomAudioSource.swift:670-728)

    /// Measures every enabled script. Only runs when the user
    /// asks: each check is a real request to the script's
    /// service (Coda CustomSourceStore.swift:207-211).
    func measureLatencies() {
        for source in sources where source.enabled {
            measureLatency(source)
        }
    }

    @discardableResult
    func measureLatency(_ source: LXSource) -> Task<Void, Never>? {
        if let running = latencyTasks[source.id] { return running }
        guard source.enabled else { return nil }
        latencies[source.id] = .measuring
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            let result: LXLatency
            do {
                result = .measured(milliseconds: try await self.measureLatency(of: source))
            } catch is CancellationError {
                return
            } catch {
                result = .failed(Self.latencyReason(error))
            }
            guard !Task.isCancelled else { return }
            self.latencyTasks[source.id] = nil
            self.latencies[source.id] = result
        }
        latencyTasks[source.id] = task
        return task
    }

    /// Milliseconds from asking the script for an address to
    /// the first audio bytes, on the first platform that
    /// answers (Coda CustomAudioSource.swift:683-728). The
    /// test song is Coda's: Beyond《海阔天空》, NetEase
    /// 347230 (CustomAudioSource.swift:672-680); other
    /// platforms find it in Aloha's catalog first, untimed,
    /// as Coda's own song search is untimed. Platform order
    /// follows Coda's searchable order wy/tx/kw/mg
    /// (CustomAudioSource.swift:17; kg/qs have no Aloha
    /// catalog). Standard tier, as Coda asks.
    private func measureLatency(of source: LXSource) async throws -> Int {
        let platforms: [MusicPlatform] = [.netease, .qq, .kuwo, .migu]
            .filter { source.platforms.contains($0) }
        guard !platforms.isEmpty else {
            throw SourceError.invalidResponse(L.string("lx.latency.noPlatform"))
        }
        var firstError: Error?
        for platform in platforms {
            try Task.checkCancellation()
            do {
                guard let key = LXSourceKey.key(for: platform),
                      let quality = LXSourceInfo.qualityFor(
                        requested: .standard,
                        declared: source.declaredQualities(for: key))
                else { continue }
                let track = try await Self.latencyTrack(platform)
                let clock = ContinuousClock()
                let start = clock.now
                let address = try await runtime.musicUrl(
                    source: source, key: key, quality: quality,
                    musicInfo: LXMusicInfo.build(track: track, platform: platform))
                guard let url = URL(string: address), url.host != nil else {
                    throw SourceError.invalidResponse(L.string("lx.latency.badAddress"))
                }
                try await Self.probeFirstBytes(url)
                let elapsed = (clock.now - start).components
                return max(1, Int(elapsed.seconds * 1000
                    + elapsed.attoseconds / 1_000_000_000_000_000))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if firstError == nil {
                    firstError = SourceError.invalidResponse(
                        "\(L.platformName(platform)) \(Self.latencyReason(error))")
                }
            }
        }
        throw firstError ?? SourceError.noResource
    }

    /// The test song on one platform. NetEase is Coda's known
    /// id; the rest search Aloha's catalog for the same
    /// recording (title + artist + near duration).
    private static func latencyTrack(_ platform: MusicPlatform) async throws -> PlaylistTrack {
        if platform == .netease {
            return PlaylistTrack(
                videoId: "347230", title: "海阔天空", artist: "Beyond",
                durationSeconds: 326, source: .netease,
                catalogIDs: [.netease: "347230"], album: "海阔天空")
        }
        let tracks = try await AlohaChannelPlugin.searchTracks(
            platform, query: "海阔天空 Beyond", limit: 20)
        let match = tracks.first {
            $0.title.contains("海阔天空")
                && ($0.artist ?? "").localizedCaseInsensitiveContains("Beyond")
        } ?? tracks.first { $0.title.contains("海阔天空") }
        guard let match else { throw SourceError.noResource }
        return match
    }

    /// First audio bytes of the resolved address (Coda
    /// `audioFile` probe, CustomAudioSource.swift:702-706):
    /// a ranged request, retried unranged when refused; a
    /// definite refusal or non-audio answer fails the check.
    private static func probeFirstBytes(_ url: URL) async throws {
        for ranged in [true, false] {
            var request = URLRequest(url: url, timeoutInterval: 8)
            if ranged { request.setValue("bytes=0-41", forHTTPHeaderField: "Range") }
            request.setValue(
                "Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36",
                forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral)
            guard let (bytes, response) = try? await session.bytes(for: request),
                  let http = response as? HTTPURLResponse else {
                throw SourceError.invalidResponse(L.string("lx.latency.noData"))
            }
            if (200...299).contains(http.statusCode) {
                let type = http.mimeType?.lowercased() ?? ""
                if type == "text/html" || type == "application/json" {
                    throw SourceError.invalidResponse(L.string("lx.latency.notAudio"))
                }
                for try await _ in bytes { return }
                throw SourceError.invalidResponse(L.string("lx.latency.noData"))
            }
            if ranged, (400...499).contains(http.statusCode) { continue }
            throw SourceError.invalidResponse(
                String(format: L.string("lx.latency.http"), http.statusCode))
        }
    }

    /// Failure text for the row. A script's own error text is
    /// never surfaced (it may carry API addresses or keys —
    /// JSCSourceRuntime.musicUrl), so reasons stay generic.
    private static func latencyReason(_ error: Error) -> String {
        if let sourceError = error as? SourceError {
            switch sourceError {
            case .invalidResponse(let detail): return detail
            case .timeout: return L.string("lx.latency.timeout")
            case .authRequired: return L.string("lx.latency.auth")
            case .noChannels: return L.string("lx.latency.loadFailed")
            default: return L.string("lx.latency.resolveFailed")
            }
        }
        return L.string("lx.latency.resolveFailed")
    }


    // MARK: Management

    func setEnabled(_ source: LXSource, enabled: Bool) async {
        sources = (try? await library.setEnabled(id: source.id, enabled: enabled)) ?? sources
        if !enabled {
            latencyTasks[source.id]?.cancel()
            latencyTasks[source.id] = nil
            latencies[source.id] = nil
            await runtime.drop(sourceID: source.id)
        } else if let script = await library.scriptText(source.id) {
            _ = try? await runtime.load(source: source, script: script)
        }
    }

    /// The stored script text for one source (plugin export,
    /// 1.0.141: Coda CustomSourcesSection export-to-clipboard
    /// on Aloha's LX store), or nil when it is not on disk.
    func scriptText(_ source: LXSource) async -> String? {
        await library.scriptText(source.id)
    }

    func moveToTop(_ source: LXSource) async {
        sources = (try? await library.moveToTop(id: source.id)) ?? sources
        // The one order: the saved Play Order takes the LX
        // library's new order (Yingxia
        // `MusicSearchOrder.followLX`,
        // MusicSearchOrder.swift:66-72).
        MusicPlayOrder.followLX(sources.map(\.id))
    }

    /// Play Order moved rows: the LX library keeps the same
    /// order of its sources, so its own page lists them so
    /// (Yingxia MusicSearchOrderView.swift:48-49).
    func arrange(_ ids: [String]) async {
        sources = (try? await library.arrange(ids)) ?? sources
    }

    func remove(_ source: LXSource) async {
        latencyTasks[source.id]?.cancel()
        latencyTasks[source.id] = nil
        latencies[source.id] = nil
        await runtime.drop(sourceID: source.id)
        sources = (try? await library.remove(id: source.id)) ?? sources
    }

    /// Re-download a source from its update address — the
    /// script's own @updateUrl first, else the URL it was
    /// imported from — and replace its script when the download
    /// is newer. Returns false when nothing changed (same version
    /// and same checksum — no-op). Throws when the source has no
    /// update address, the download fails, or the new script
    /// cannot load (the old script stays on disk in that case).
    /// A newer @version counts as an update even when the bytes
    /// happen to match; the same version with different bytes
    /// counts too (the author fixed something without bumping the
    /// version).
    @discardableResult
    func update(_ source: LXSource) async throws -> Bool {
        let url = source.updateURL
        guard !url.isEmpty else {
            throw LXImportError.noOrigin
        }
        let text = try await downloadScript(from: url)
        let newInfo = LXSourceInfo.parseHeader(script: text)
        let newChecksum = lxChecksum(Data(text.utf8))
        guard LXSourceInfo.isUpdate(
            newVersion: newInfo.version, newChecksum: newChecksum,
            oldVersion: source.info.version, oldChecksum: source.checksum
        ) else {
            // Checked, nothing new: record the check so the
            // settings detail shows it.
            _ = try? await library.recordUpdateCheck(id: source.id)
            sources = await library.loadAll()
            return false
        }
        // Drop the old session first: the runtime reuses a live
        // session by id, and the new script must be the one that
        // loads. If the new script fails to load, the old script
        // is still on disk and `refresh()` reloads it.
        await runtime.drop(sourceID: source.id)
        do {
            let declared = try await runtime.load(source: source, script: text)
            _ = try await library.update(id: source.id, script: text, sources: encodeDeclared(declared))
        } catch {
            _ = try? await library.recordUpdateCheck(id: source.id)
            throw LXImportError.loadFailed
        }
        sources = await library.loadAll()
        return true
    }

    // MARK: Update checks

    /// Check every source that has an update address for a newer
    /// script, in parallel, and install the updates found. A
    /// second caller while a check is running awaits the same
    /// run. The outcome is kept in `lastCheckResult` so the
    /// settings page can show failures; it is also returned for
    /// the "Update All" status line.
    @discardableResult
    func checkForUpdates() async -> LXUpdateCheckResult {
        if let task = updateCheckTask {
            // (1.0.73) Same forwarding as JSCSourceRuntime.load:
            // awaiting a task's value ignores the waiter's cancel.
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return LXUpdateCheckResult() }
            let result = await self.runUpdateCheck()
            self.lastCheckResult = result
            return result
        }
        updateCheckTask = task
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        updateCheckTask = nil
        return result
    }

    /// Manual "Update All" from the settings page: always runs a
    /// full check (the once-per-launch guard does not apply).
    @discardableResult
    func updateAll() async -> LXUpdateCheckResult {
        await checkForUpdates()
    }

    /// The once-per-launch background update check, called after
    /// `refresh()` at startup. Later calls are no-ops — the user
    /// can always run "Update All" from settings.
    func startupUpdateCheck() async {
        // Manage › Auto Update Sources off: no launch
        // check (manual Update All still runs).
        guard AlohaSourceAutoUpdate.isOn else { return }
        guard !didRunStartupUpdateCheck else { return }
        didRunStartupUpdateCheck = true
        _ = await checkForUpdates()
    }

    /// One check pass: download every candidate in parallel,
    /// install the newer scripts, record every check. Downloads
    /// are the only parallel part — a script is installed (and
    /// its session reloaded) by the task that downloaded it, and
    /// the library actor serializes the metadata writes.
    private func runUpdateCheck() async -> LXUpdateCheckResult {
        let all = await library.loadAll()
        let candidates = all.filter { !$0.updateURL.isEmpty }
        let outcomes = await withTaskGroup(of: LXUpdateCheckOutcome.self) { group in
            for source in candidates {
                group.addTask {
                    await self.checkOne(source)
                }
            }
            var collected: [LXUpdateCheckOutcome] = []
            for await outcome in group {
                collected.append(outcome)
            }
            return collected
        }
        var result = LXUpdateCheckResult(checkedAt: Date())
        for outcome in outcomes {
            switch outcome {
            case .updated: result.updated += 1
            case .upToDate: result.upToDate += 1
            case .failed: result.failed += 1
            }
        }
        sources = await library.loadAll()
        return result
    }

    /// Download one source and install it when it is newer.
    /// Every outcome records the check time on the record, so the
    /// settings detail shows when each source was last checked.
    private func checkOne(_ source: LXSource) async -> LXUpdateCheckOutcome {
        let text: String
        do {
            text = try await downloadScript(from: source.updateURL)
        } catch {
            _ = try? await library.recordUpdateCheck(id: source.id)
            return .failed
        }
        let newInfo = LXSourceInfo.parseHeader(script: text)
        let newChecksum = lxChecksum(Data(text.utf8))
        guard LXSourceInfo.isUpdate(
            newVersion: newInfo.version, newChecksum: newChecksum,
            oldVersion: source.info.version, oldChecksum: source.checksum
        ) else {
            _ = try? await library.recordUpdateCheck(id: source.id)
            return .upToDate
        }
        await runtime.drop(sourceID: source.id)
        do {
            let declared = try await runtime.load(source: source, script: text)
            _ = try await library.update(id: source.id, script: text, sources: encodeDeclared(declared))
            return .updated
        } catch {
            _ = try? await library.recordUpdateCheck(id: source.id)
            return .failed
        }
    }

    // MARK: Playback wiring

    /// One provider per enabled source, plus its routes, in list
    /// order (move-to-top reorders). The caller appends these after
    /// the subscription channels — LX sources are the fallback,
    /// asked only when the channels fail. Sources with no declared
    /// platforms are skipped: they cannot resolve anything.
    func providersAndRoutes() -> ([any MusicStreamProvider], [MusicRoutes.Route]) {
        var providers: [any MusicStreamProvider] = []
        var routes: [MusicRoutes.Route] = []
        for source in sources where source.enabled {
            let provider = LXMusicProvider(source: source, runtime: runtime)
            providers.append(provider)
            // Platform order follows the search merge (QQ first).
            for platform in [MusicPlatform.qq, .netease, .kuwo, .migu] {
                guard source.platforms.contains(platform) else { continue }
                routes.append(MusicRoutes.Route(platform, provider.id))
            }
        }
        return (providers, routes)
    }

    // MARK: Private

    /// Pure encoding — touches no actor state — so the parallel
    /// `withTaskGroup` loads in `refresh()` can call it from a
    /// background executor. (Build #305 failed here: `refresh()`'s
    /// `group.addTask` closure is not main-actor-isolated, and
    /// `encodeDeclared` was main-actor-isolated through the class.)
    private nonisolated func encodeDeclared(_ declared: [LXSourceKey: [LXQuality]]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (key, qualities) in declared {
            out[key.rawValue] = qualities.map(\.rawValue)
        }
        return out
    }
}
