import SwiftUI
import UIKit
import Vision
import WidgetKit

// MARK: - Widget publisher (app side)
//
// Yingxia's shape (App/WidgetPublisher.swift): watch the player,
// write the now-playing snapshot (title / artist / collection /
// artwork / isPlaying / canPlay, :269-284) into the App Group,
// fetch the artwork into the group container, and reload the
// widget timelines throttled (music reloads debounce 0.2 s, at
// most one a second, :19-20). The colour theme rides along
// (accent/canvas/panel light+dark, :245-258) so the widgets
// follow the app's theme. Widget buttons write a command to the
// App Group and post a Darwin notification; this publisher
// executes it on the player (Yingxia App/WidgetLinks.swift:
// 32-45).
//
// App target only: the Gnoix plugin has no widget. When the App
// Group is not provisioned (unsigned sideload without the
// entitlement, LiveContainer), every write no-ops and the
// widgets simply show the not-playing state.

@MainActor
final class AlohaWidgetPublisher {
    static let shared = AlohaWidgetPublisher()

    private weak var player: PlayerViewModel?
    private weak var settingsStore: PluginSettingsStore?
    private var watchTask: Task<Void, Never>?
    private var lastPublished: AlohaWidgetState?
    /// Identity of the cover the current track needs: track id
    /// plus the cover address. The address belongs in the key —
    /// a track can start with no cover (or a placeholder one)
    /// and be enriched in place under the same id, and an
    /// id-only key then never fetched again (Jack 2026-12-18,
    /// both widgets stuck on the placeholder note while title
    /// and controls updated).
    private var artworkKey: String?
    /// The key whose JPEG is actually written in the container.
    /// State points at the artwork file only for this key, so a
    /// fetch in flight never publishes the previous track's
    /// cover (or a file a failed fetch deleted) as this track's.
    private var artworkReadyKey: String?
    private var artworkTask: Task<Void, Never>?
    /// Face focal point per artwork key, detected once when a
    /// cover is fetched and cached (empty = no face found), so
    /// the poll loop and repeat tracks never re-run Vision
    /// (Jack 2026-12-19: 封面优先显示人脸，注意发热).
    private var focusCache: [String: [Double]] = [:]
    /// A failed fetch retries, but not on every 500 ms tick.
    private var artworkRetryAfter = Date.distantPast
    /// Consecutive artwork fetch failures per key, for
    /// exponential backoff (heat audit 2026-12-27: a dead
    /// cover link retried every ~9-15 s for the whole song).
    private var artworkFailures: [String: Int] = [:]
    private var lastReload = Date.distantPast
    private var reloadTask: Task<Void, Never>?
    private var commandObserver: UnsafeMutableRawPointer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// Palette RGBs cached by theme identity (Jack 2026-12-19
    /// heat): resolving eight colours every poll tick was
    /// pure waste — they only change with the theme.
    private var paletteKey: String?
    private var paletteRGBs: [[Double]] = []

    func start(player: PlayerViewModel, settingsStore: PluginSettingsStore) {
        guard self.player == nil else { return }
        self.player = player
        self.settingsStore = settingsStore
        observeCommands()
        // A command left by a tap while the app was terminated is
        // stale (nothing was playing); takeCommand drops it.
        _ = AlohaWidgetShared.takeCommand()
        // Seed from the snapshot already in the container
        // (Yingxia attach reads writtenNowPlaying): a cold start
        // whose state matches the file publishes and reloads
        // nothing, instead of spending a WidgetKit reload on
        // every launch. A stale track left by the last session
        // differs, so it is replaced at once below.
        let snapshot = AlohaWidgetShared.loadSnapshot()
        if snapshot.status == .ok { lastPublished = snapshot.state }
        publishIfChanged()
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.publishIfChanged()
                // Heat (Jack 2026-12-19): the tile only changes
                // on track / play-state / theme, and reloads
                // already fire only on a real change below.
                // Polling twice a second forever — background
                // audio keeps the process alive — kept waking
                // the main actor for nothing. One second in
                // front; behind, fifteen (2026-12-20, was
                // four): a widget-button command and the
                // scenePhase flush still publish at once, so
                // only a lock-screen pause waits for the poll.
                // Heat (Jack 2026-12-26): one second in
                // front forever, playing or not, woke the
                // main actor to compare an unchanged
                // snapshot. The tile is not visible while
                // the app is in front; commands, the
                // scenePhase flush and publishNow still
                // land at once. Playing keeps a short
                // poll, idle stretches to the background
                // cadence.
                // Whole-project heat audit (Jack 2026-12-27):
                // foreground playing also 15 s — the tile is
                // off-screen in front, and track/play changes
                // publish at once via flush/publishNow/commands.
                try? await Task.sleep(for: .seconds(
                    15))
            }
        }
    }

    /// The app is leaving the screen (Yingxia flush(),
    /// WidgetPublisher.swift:42-61, called on scenePhase
    /// .background, TVBoxApp.swift:176): write the latest
    /// snapshot and reload at once, bypassing the throttle.
    /// The throttled reload waits in a sleeping task; a change
    /// made just before going Home — cold start, tap a song,
    /// Home — otherwise reached the widget only whenever the
    /// system next granted a timeline reload, and the tile sat
    /// on the launch snapshot （未在播放， no cover) while the
    /// song played (Jack 2026-12-18). A background-task
    /// assertion holds the app awake for the write + reload.
    func flush() {
        guard player != nil else { return }
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Widgets") { [weak self] in
                MainActor.assumeIsolated { self?.endBackgroundTask() }
            }
        }
        publishIfChanged(forceReload: true)
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// Foreground again: publish whatever changed while away
    /// (a widget-button command, a track that ended) without
    /// waiting for the next poll tick.
    func publishNow() {
        publishIfChanged(forceReload: true)
    }

    // MARK: Publishing

    private func publishIfChanged(forceReload: Bool = false) {
        guard let player, let settingsStore else { return }
        let track = player.currentTrack
        let coverKey = track.map { Self.artworkKey(track: $0, player: player) }
        artworkKey = coverKey
        var state = AlohaWidgetState(
            title: track?.title,
            artist: track?.displayArtist,
            collection: player.playlist?.title,
            artworkFile: coverKey != nil && artworkReadyKey == coverKey
                ? AlohaWidgetShared.artworkFileName : nil,
            isPlaying: player.isPlaying,
            canPlay: track != nil)
        if let coverKey, artworkReadyKey == coverKey,
           let focus = focusCache[coverKey], focus.count == 2 {
            state.artworkFocusX = focus[0]
            state.artworkFocusY = focus[1]
        }
        let settings = settingsStore.settings
        let key = settings.colorTheme + "|" + settings.customThemeColors
            .sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ",")
        if key != paletteKey || paletteRGBs.count != 8 {
            let palette = settings.themePalette
            paletteRGBs = [palette.accentLight, palette.accentDark,
                           palette.onAccentLight, palette.onAccentDark,
                           palette.backdropLight, palette.backdropDark,
                           palette.surfaceLight, palette.surfaceDark].map(Self.rgb)
            paletteKey = key
        }
        state.accentLight = paletteRGBs[0]
        state.accentDark = paletteRGBs[1]
        state.onAccentLight = paletteRGBs[2]
        state.onAccentDark = paletteRGBs[3]
        state.canvasLight = paletteRGBs[4]
        state.canvasDark = paletteRGBs[5]
        state.panelLight = paletteRGBs[6]
        state.panelDark = paletteRGBs[7]

        if let track, let coverKey, artworkReadyKey != coverKey,
           artworkTask == nil, Date() >= artworkRetryAfter {
            fetchArtwork(for: track, key: coverKey)
        }
        var comparable = state
        comparable.updatedAt = lastPublished?.updatedAt ?? .distantPast
        guard comparable != lastPublished else {
            // Nothing new to write, but a forced flush still
            // fires a reload left waiting in the throttle, so
            // the tile re-reads the file already saved.
            if forceReload, reloadTask != nil { reloadNow() }
            return
        }
        state.updatedAt = Date()
        lastPublished = state
        AlohaWidgetShared.saveState(state)
        if forceReload { reloadNow() } else { scheduleReload() }
    }

    private static func artworkKey(track: PlaylistTrack, player: PlayerViewModel) -> String {
        track.videoId + "|" + (player.coverURL(for: track)?.absoluteString ?? "")
    }

    /// The cover into the App Group container, downscaled — the
    /// widget extension reads the file, never the network
    /// (Yingxia saveImages/thumbnail, WidgetPublisher.swift:
    /// 231-243). Candidates in order: the saved local cover,
    /// then the listing's remote cover. Remote bytes go through
    /// `CoverImageCache` — the same memory/disk cache and
    /// mobile-Safari User-Agent every in-app cover uses. The
    /// publisher used a bare `URLSession` fetch before, which
    /// some image hosts answer 403 (the in-app cover showed,
    /// the widget's never arrived), and a failure deleted the
    /// file and left the placeholder with no working retry.
    /// A fetch that still fails retries with backoff, and the
    /// publish loop re-asks after `artworkRetryAfter` for as
    /// long as the track stays current.
    private func fetchArtwork(for track: PlaylistTrack, key: String) {
        guard let player, AlohaWidgetShared.containerURL != nil else {
            artworkRetryAfter = Date().addingTimeInterval(5)
            return
        }
        var candidates: [URL] = []
        for url in [player.localCoverURL(for: track), track.coverURL] {
            if let url, !candidates.contains(url) { candidates.append(url) }
        }
        guard !candidates.isEmpty else {
            // No cover address yet; the key changes when one is
            // enriched in, which re-triggers the fetch. The
            // backoff only stops a 500 ms busy loop meanwhile.
            artworkRetryAfter = Date().addingTimeInterval(5)
            return
        }
        artworkTask = Task { [weak self] in
            var jpeg: Data?
            for attempt in 0..<3 {
                if attempt > 0 {
                    try? await Task.sleep(for: .seconds(attempt == 1 ? 1 : 3))
                }
                guard !Task.isCancelled else { return }
                for url in candidates {
                    jpeg = await Self.artworkJPEG(from: url)
                    if jpeg != nil { break }
                }
                if jpeg != nil { break }
            }
            guard !Task.isCancelled, let self else { return }
            self.artworkTask = nil
            // The track (or its cover address) moved on while
            // fetching: drop the result; the publish loop
            // fetches the cover the current key needs.
            guard self.artworkKey == key else {
                self.publishIfChanged()
                return
            }
            // Face focal point, once per cover: the detection
            // runs off the main actor on the downscaled JPEG
            // and the result is cached by artwork key, so a
            // repeat track reuses it and the poll loop never
            // touches Vision.
            if let jpeg, self.focusCache[key] == nil {
                let focus = await Task.detached(priority: .utility) {
                    Self.faceFocus(jpeg: jpeg)
                }.value
                if self.focusCache.count > 50 { self.focusCache.removeAll() }
                self.focusCache[key] = focus ?? []
            }
            if let jpeg, let container = AlohaWidgetShared.containerURL,
               (try? jpeg.write(
                   to: container.appendingPathComponent(AlohaWidgetShared.artworkFileName),
                   options: .atomic)) != nil {
                // File first, state second: the republish below
                // is the first state naming the artwork file,
                // and the file is already complete (atomic).
                self.artworkReadyKey = key
                self.artworkRetryAfter = .distantPast
                self.artworkFailures[key] = nil
            } else {
                let failures = (self.artworkFailures[key] ?? 0) + 1
                self.artworkFailures[key] = failures
                self.artworkRetryAfter = Date().addingTimeInterval(
                    min(300, 5 * pow(2, Double(failures - 1))))
            }
            self.lastPublished = nil // republish with the artwork file set
            self.publishIfChanged()
        }
    }

    /// One candidate's cover as a downscaled JPEG, or nil.
    /// Bytes that do not decode as an image (a 403 page, a
    /// poisoned cache entry) fall through to a direct fetch
    /// with the cache's User-Agent and a status check, so one
    /// bad answer cannot pin the placeholder forever.
    private static func artworkJPEG(from url: URL) async -> Data? {
        func jpeg(_ data: Data?) -> Data? {
            guard let data, let image = UIImage(data: data) else { return nil }
            return downscaledJPEG(image, maxSide: 600)
        }
        if url.isFileURL {
            return jpeg(try? Data(contentsOf: url))
        }
        if MusicOwnArtwork.handles(url) {
            return jpeg(await MusicOwnArtwork.data(for: url))
        }
        if let cached = jpeg(await CoverImageCache.shared.data(for: url)) {
            return cached
        }
        var request = URLRequest(url: url)
        request.setValue(CoverImageCache.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return jpeg(data)
    }

    private static func downscaledJPEG(_ image: UIImage, maxSide: CGFloat) -> Data? {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        guard scale < 1 else { return image.jpegData(compressionQuality: 0.82) }
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let scaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return scaled.jpegData(compressionQuality: 0.82)
    }

    /// Centre of the faces in a cover JPEG, normalised 0...1
    /// from the top-left, or nil when Vision finds no face
    /// (the widget then crops centred). The union of all faces
    /// is used so a group cover keeps everyone in frame.
    /// Vision's bounding boxes are normalised with a
    /// bottom-left origin, hence the flipped y.
    nonisolated private static func faceFocus(jpeg: Data) -> [Double]? {
        guard let image = UIImage(data: jpeg) else { return nil }
        // Redraw upright first: the JPEG may carry an EXIF
        // orientation the widget honours, and the focal point
        // must be in the displayed image's coordinates.
        let upright = UIGraphicsImageRenderer(size: image.size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let cgImage = upright.cgImage else { return nil }
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage)
        guard (try? handler.perform([request])) != nil,
              let faces = request.results, !faces.isEmpty
        else { return nil }
        var union = faces[0].boundingBox
        for face in faces.dropFirst() { union = union.union(face.boundingBox) }
        return [Double(union.midX), Double(1 - union.midY)]
    }

    /// sRGB components of a theme colour (Yingxia `theme()`,
    /// WidgetPublisher.swift:245-258).
    private static func rgb(_ color: Color) -> [Double] {
        let resolved = color.resolve(in: EnvironmentValues())
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = resolved.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count >= 3
        else { return [0.5, 0.5, 0.5] }
        return [Double(parts[0]), Double(parts[1]), Double(parts[2])]
    }

    /// Reload both kinds debounced 0.2 s, at most once a second
    /// (Yingxia's music throttle, WidgetPublisher.swift:19-20:
    /// debounce 0.2, interval 1). The debounce coalesces the
    /// burst a track start publishes — track, isPlaying,
    /// artwork — into one reload; WidgetKit budgets reloads,
    /// and spending three per song is how the tile ends up
    /// deferred on a stale snapshot. A reload already waiting
    /// reads the latest file when it fires, so later publishes
    /// in the burst need no reload of their own.
    private func scheduleReload() {
        guard reloadTask == nil else { return }
        let wait = max(0.2, 1.0 - Date().timeIntervalSince(lastReload))
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.reloadTask = nil
            self?.reloadNow()
        }
    }

    private func reloadNow() {
        reloadTask?.cancel()
        reloadTask = nil
        lastReload = Date()
        for kind in AlohaWidgetShared.allKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    // MARK: Widget commands

    private func observeCommands() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        commandObserver = observer
        CFNotificationCenterAddObserver(
            center, observer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let publisher = Unmanaged<AlohaWidgetPublisher>.fromOpaque(observer).takeUnretainedValue()
                Task { @MainActor in publisher.executePendingCommand() }
            },
            AlohaWidgetShared.commandNotification as CFString, nil, .deliverImmediately)
    }

    private func executePendingCommand() {
        guard let player, let command = AlohaWidgetShared.takeCommand() else { return }
        switch command.action {
        case "toggle": player.togglePlayPause()
        case "next": player.nextTrack()
        case "previous": player.previousTrack()
        default: break
        }
        publishIfChanged()
    }
}
