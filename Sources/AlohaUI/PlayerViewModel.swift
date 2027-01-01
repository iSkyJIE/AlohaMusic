import AVFoundation
import Combine
import Foundation
import MediaPlayer
import SwiftUI
import UIKit

extension PlayerStyle {
    /// Skins offered in the current style (Jack
    /// 2026-12-26: default follows Yingxia, whose
    /// skins are standard/glass/studio/turntable,
    /// App/MusicPlayerSkins.swift:14-22, with the
    /// offered/shown shape at :43-51; the immersive
    /// skin is offered only in immersive).
    static var offeredNow: [PlayerStyle] {
        // Absent key = the AppStorage default `.coda`
        // (same read as `restoreSavedSessionIfImmersive`):
        // a fresh Gnoix plugin install has never written
        // the style pick, and `== .coda` there dropped
        // the immersive skin from every picker and fell
        // the presented style back to standard — the
        // plugin form missing the immersive player
        // (Jack 2026-12-29).
        UserDefaults.standard.string(forKey: AlohaMiniBarStyle.key)
            != AlohaMiniBarStyle.aloha.rawValue
            ? allCases
            : [.standard, .glass, .studio, .turntable]
    }

    /// The stored skin as shown now: a skin outside
    /// the offered set shows as standard, the stored
    /// value untouched (Yingxia `shown(_:)`,
    /// App/MusicPlayerSkins.swift:43-51).
    var shownNow: PlayerStyle {
        Self.offeredNow.contains(self) ? self : .standard
    }
}

// MARK: - Player view model (AVPlayer)
//
// Owns the AVPlayer and the play queue. Audio URLs are resolved fresh
// here, at play time, from the InnerTube player call — one URL per
// track, held only in memory while that track plays, never written to
// disk (see AlohaCore: the track model has no audio-URL field).
//
// Behaviour on a track that cannot be resolved (deleted / private /
// region-blocked video inside an otherwise public list): skip ahead
// automatically, up to 3 tracks in a row, then stop and show the error
// instead of silently marching through a dead list.
//
// Two playback paths (see `playCurrent`): YouTube / Spotify tracks
// resolve through InnerTube as before; sourced tracks (QQ / NetEase /
// Kuwo / Migu, from search or a saved sourced playlist) resolve
// through the music-source channel chain at play time
// (`SourceResolver`), with the channel's upstream shown as the audio
// source label. The chain is the user's imported LX sources,
// extensions and platform plugins (incl. the 官方源 plugin's
// channels) — no host channels from an added address
// (Jack 2026-12-14).
// Sourced tracks have no video: `showsVideoAction` is
// false for them and the video player never opens.

/// Holds the observation tokens the player registers (the
/// periodic time observer, the play-to-end + interruption
/// notification observers, the remote-command targets) plus the
/// AVPlayer they belong to. A plain non-actor class on purpose:
/// `deinit` is a nonisolated context in Swift 6, so
/// `PlayerViewModel.deinit` cannot touch the view model's own
/// `@MainActor`-isolated properties — but this holder's own
/// `deinit` runs when the view model releases it during
/// teardown, and can invalidate everything it holds. The
/// cleanup is identical to the old `deinit` body: remove the
/// time observer, both notification observers and every
/// remote-command target, and clear the Now Playing info.
/// The holder is only ever touched from `@MainActor` code (the
/// view model's init / setup / remote-command registration);
/// the weak player reference is nil-safe if the player is
/// released first — then its observers die with it anyway.
private final class PlayerObservationTokens {
    weak var player: AVPlayer?
    var timeObserver: Any?
    var endObserver: NSObjectProtocol?
    /// Item-failure observer (1.0.85): AVPlayer posts
    /// `AVPlayerItemFailedToPlayToEndTime` when the current item
    /// cannot be played (its status became .failed) — the only
    /// signal a resolved-but-dead stream leaves behind. Without
    /// it a dead item sits on screen with `isPlaying == true`
    /// and a frozen progress bar, and nothing ever fails the
    /// track.
    var itemFailedObserver: NSObjectProtocol?
    /// Audio-session interruption observer (1.0.12): re-activate
    /// the session when an interruption ends, so the status bar
    /// does not stay empty after a call.
    var interruptionObserver: NSObjectProtocol?
    /// Background / foreground observers for downloads (1.0.80):
    /// backgrounding starts (or keeps) the background task so
    /// transfers keep going; foregrounding wakes the queue so
    /// anything suspended resumes from its breakpoint.
    var backgroundObserver: NSObjectProtocol?
    var foregroundObserver: NSObjectProtocol?
    /// Memory-warning observer (batchMZ): drop the
    /// recreatable artwork caches before the system
    /// jetsams the process (Apple,
    /// UIApplication.didReceiveMemoryWarningNotification).
    var memoryWarningObserver: NSObjectProtocol?
    /// (command, token) pairs from MPRemoteCommand.addTarget(handler:);
    /// the token is per-command, so it must be removed from the same
    /// command that issued it. Removing every target of a shared
    /// command (removeTarget(nil)) would also drop the host's or
    /// another plugin's handlers — never do that.
    /// The token is `Any` because addTarget(handler:) returns `Any`
    /// (an `Any` does not implicitly convert to NSObjectProtocol).
    var remoteCommandTokens: [(command: MPRemoteCommand, token: Any)] = []

    deinit {
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let itemFailedObserver { NotificationCenter.default.removeObserver(itemFailedObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
        if let memoryWarningObserver { NotificationCenter.default.removeObserver(memoryWarningObserver) }
        for (command, token) in remoteCommandTokens {
            command.removeTarget(token)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

/// Holds the app alive in the background while a song is
/// found or loaded (1.0.104, wave 2, G16): without it, iOS
/// may suspend the app mid-resolve and the song never starts.
/// Yingxia `BackgroundGrace`
/// (`App/MusicPlaybackSession.swift:1846-1866`): held while
/// resolving/loading, released once the song plays, pauses,
/// stops or fails.
@MainActor private final class BackgroundGrace {
    private let name: String
    private var task: UIBackgroundTaskIdentifier = .invalid
    init(name: String) { self.name = name }
    func hold() {
        guard task == .invalid else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.release() }
        }
    }
    func release() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

/// The expected-quality stops of Coda's 音源优选 sliders
/// (PlaybackPreferenceSections.swift `QualitySliderRow`,
/// SettingsManager.swift:149-189 `PlaybackQualityLevel`):
/// 标准 / 较高 / 极高 / 无损 / Hi-Res / 母带 / 最高. Aloha's
/// Each stop asks the resolver for its own tier
/// (MusicQualityPreference.higher/hires/master/highest,
/// Coda SettingsManager.swift:149-189): ranking picks
/// nearest-192k / Hi-Res / master-claimed / highest
/// among what channels answer. Channels that name no
/// master/spatial tier simply never win those ranks.
public enum AlohaExpectedQualityLevel: String, CaseIterable, Identifiable {
    case standard, higher, exhigh, lossless, hires
    /// 高清臻音 (Coda .jyeffect) and 全景声 (Coda .sky): tiers
    /// a platform/LX row can name, never slider stops — the
    /// slider keeps Coda's seven stops and spatial rides its
    /// own toggle (SettingsManager.swift:4-13, :149-189).
    /// Raw values are Coda's quality names, as plugin
    /// qualityOptions and cache metadata spell them.
    case effect = "jyeffect"
    case sky
    case master, highest

    /// The 期望音质 slider's seven stops, in order
    /// (PlaybackQualityLevel.allCases,
    /// SettingsManager.swift:149-151).
    static let sliderLevels: [AlohaExpectedQualityLevel] = [
        .standard, .higher, .exhigh, .lossless, .hires,
        .master, .highest,
    ]

    /// Comparable tiers (DownloadSourceSearch.rank,
    /// DownloadSourceSearch.swift:181-190): the spatial mix
    /// and the effect tier sit with the master tier — none
    /// is better than the others. 最高 is a slider stop, not
    /// a served tier; it ranks above master so a current-row
    /// comparison never demotes it.
    var codaRank: Int {
        switch self {
        case .standard: return 0
        case .higher: return 1
        case .exhigh: return 2
        case .lossless: return 3
        case .hires: return 4
        case .effect, .sky, .master: return 5
        case .highest: return 6
        }
    }

    /// Orders the tiers for "best" (PlaybackSourcePicker
    /// .preference, PlaybackSourcePicker.swift:548-560):
    /// master, effect and surround share the top rank;
    /// among them the master stereo file wins, or the
    /// surround mix when spatial audio is preferred.
    func bestPreference(preferSpatial: Bool) -> Int {
        let top: Int
        switch self {
        case .sky: top = preferSpatial ? 3 : 0
        case .master: top = 2
        case .effect: top = 1
        default: top = 0
        }
        return codaRank * 10 + top
    }

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return L.string("coda.quality.level.standard")
        case .higher: return L.string("coda.quality.level.higher")
        case .exhigh: return L.string("coda.quality.level.exhigh")
        case .lossless: return L.string("coda.quality.level.lossless")
        case .hires: return L.string("coda.quality.level.hires")
        case .effect: return L.string("coda.quality.level.effect")
        case .sky: return L.string("coda.quality.level.sky")
        case .master: return L.string("coda.quality.level.master")
        case .highest: return L.string("coda.quality.level.highest")
        }
    }

    var detail: String {
        switch self {
        case .standard: return L.string("coda.quality.level.standard.detail")
        case .higher: return L.string("coda.quality.level.higher.detail")
        case .exhigh: return L.string("coda.quality.level.exhigh.detail")
        case .lossless: return L.string("coda.quality.level.lossless.detail")
        case .hires: return L.string("coda.quality.level.hires.detail")
        case .effect: return L.string("coda.quality.level.effect.detail")
        case .sky: return L.string("coda.quality.level.sky.detail")
        case .master: return L.string("coda.quality.level.master.detail")
        case .highest: return L.string("coda.quality.level.highest.detail")
        }
    }

    /// Short spec for a tier row title (Coda unifiedTitle,
    /// Models.swift:864-878: name + bitrate/spec only).
    /// The long `detail` is the slider stop's label
    /// (SettingsManager.swift:166-177), never a row title:
    /// 母带 · 母带音质，没有时取最好的一档 wrapped the row
    /// (Jack 2026-12-21).
    var rowSpec: String? {
        switch self {
        case .standard: return "128 kbps"
        case .higher: return "192 kbps"
        case .exhigh: return "320 kbps"
        case .lossless: return "16 bit / 44.1 kHz"
        case .hires, .effect, .sky, .master: return "24 bit"
        case .highest: return nil
        }
    }
    var rowTitle: String {
        rowSpec.map { "\(title) · \($0)" } ?? title
    }

    /// What the resolver is asked for at this stop.
    var preference: MusicQualityPreference {
        switch self {
        case .standard: return .standard
        case .higher: return .higher
        case .exhigh: return .high
        case .lossless: return .losslessPreferred
        case .hires: return .hires
        case .effect: return .effect
        case .sky: return .spatial
        case .master: return .master
        case .highest: return .highest
        }
    }

    /// The slider stop the removed 音质 setting migrates to,
    /// once, when a network has no stored stop yet (Jack
    /// 2026-12-21: 音质项去除，全用 Coda 音源优选；Coda
    /// SettingsManager.swift:505-512 likewise seeds both
    /// sliders from the single legacy preference). 高 shows
    /// as 极高 and both lossless tiers as 无损；仅无损 no
    /// longer overrides the slider, which is what kept
    /// 母带 from ever being asked for.
    static func level(for quality: AudioQualityPreference) -> AlohaExpectedQualityLevel {
        switch quality {
        case .standard: return .standard
        case .high: return .exhigh
        case .losslessFirst, .losslessOnly: return .lossless
        }
    }

    /// The tier a playing stream's format actually is, for
    /// the badge under the scrubber: Hi-Res when the file
    /// itself is above CD depth/rate, else 无损 / 极高 /
    /// 较高 / 标准 by bitrate. Nil while unconfirmed.
    static func actual(format: MusicAudioFormat?) -> AlohaExpectedQualityLevel? {
        guard let format, format.codec != .unknown else { return nil }
        if format.isLossless {
            if (format.bitDepth ?? 16) > 16 || (format.sampleRate ?? 44_100) > 48_000 {
                return .hires
            }
            return .lossless
        }
        guard let bitrate = format.bitrate else { return nil }
        // AudioQualityCheck.lossyTier (AudioQualityCheck
        // .swift:10-17): at or below 128k standard, at or
        // below 192k higher, above that exhigh.
        if bitrate <= 128 { return .standard }
        if bitrate <= 192 { return .higher }
        return .exhigh
    }

    /// The tier a channel claimed for its stream
    /// (`ResolvedSourceStream.claimedQuality`: "999", "flac",
    /// "exhigh", "320", "PQ"…), when the file itself has not
    /// been probed (plugin streams). Nil for a claim that
    /// names no tier.
    static func claimed(_ claim: String?) -> AlohaExpectedQualityLevel? {
        guard let claim else { return nil }
        let text = claim.lowercased()
        // Spatial/effect claims name their own tier (Coda
        // AudioQuality .sky/.jyeffect, SettingsManager
        // .swift:4-13); dropping them left sky/effect rows
        // out of the picker entirely.
        if text.contains("sky") || text.contains("spatial")
            || text.contains("atmos") || text.contains("dolby")
            || text.contains("全景") { return .sky }
        if text.contains("jyeffect") || text.contains("臻音") {
            return .effect
        }
        if text.contains("master") || text.contains("母带") { return .master } // jymaster too
        if text.contains("hires") || text.contains("hi-res") || text.contains("24bit") { return .hires }
        if text.contains("lossless") || text.contains("flac") || text.contains("alac")
            || text.contains("wav") || text == "999" { return .lossless }
        if text.contains("exhigh") || text.contains("320") { return .exhigh }
        if text.contains("higher") || text.contains("192") { return .higher }
        if text.contains("standard") || text.contains("128") { return .standard }
        return nil
    }
}

/// 下载音质 (Coda DownloadQuality,
/// SettingsManager.swift:46-75): 跟随播放音质 or one fixed
/// tier, persisted under Coda's `settings.downloadQuality`.
enum AlohaDownloadQuality: String, CaseIterable, Identifiable {
    case followPlayback, standard, higher, exhigh, lossless, hires, master
    var id: String { rawValue }
    /// The fixed stop, or nil following playback (:58-68).
    var fixedLevel: AlohaExpectedQualityLevel? {
        switch self {
        case .followPlayback: return nil
        case .standard: return .standard
        case .higher: return .higher
        case .exhigh: return .exhigh
        case .lossless: return .lossless
        case .hires: return .hires
        case .master: return .master
        }
    }
    var title: String {
        // Coda DownloadQuality.displayName
        // (SettingsManager.swift:70-72): the unified
        // name alone, no spec suffix.
        fixedLevel?.title ?? L.string("storage.downloadQuality.followPlayback")
    }
    /// The submenu tiers (Coda fixedChoices, :74).
    static var fixedChoices: [AlohaDownloadQuality] {
        allCases.filter { $0 != .followPlayback }
    }
}

/// 音源模式 (Coda PlaybackSourceMode,
/// SettingsManager.swift:117-147).
enum AlohaPlaybackSourceMode: String, CaseIterable, Identifiable {
    case auto, official, custom
    var id: String { rawValue }
    var usesOfficial: Bool { self != .custom }
    var usesCustom: Bool { self != .official }
}

@MainActor @Observable
public final class PlayerViewModel {
    private let settingsStore: PluginSettingsStore?
    /// The theme's highlight and failure amber for the player
    /// views (1.0.35): they observe this view model, not the
    /// settings store, so the colours are read through here.
    /// Classic takes its palette accent, as everywhere (1.0.125).
    /// (1.0.45) Read from the tracked `themeSettings` below,
    /// not from the settings store directly: the store is an
    /// `ObservableObject`, and Observation does not track
    /// reads through it — a theme pick would stop redrawing
    /// the player views.
    var themeAccent: Color { themeSettings.themeAccent }
    var themeAmber: Color { themeSettings.themeAmber }
    /// The settings store for the player … menu pages: they
    /// paint the whole page in the colour theme (glass cards
    /// on the theme canvas, Jack 2026-12-24), observing the
    /// store so a theme pick recolours them at once — the
    /// explicit threading settings pages use (1.0.128).
    var themeSettingsStore: PluginSettingsStore? { settingsStore }
    /// The song-info sheet's probe (Yingxia
    /// `MusicSongInfoView` reads `music.selection.probe`,
    /// `MusicSongInfoView.swift:15-16`): format, file size,
    /// duration and completeness of the stream now playing.
    /// Nil for YouTube / plugin playback with no probe —
    /// the sheet shows Unavailable, as Yingxia does with
    /// no selection.
    var songInfoProbe: MusicProbeResult? { currentProbe }
    /// The song-info sheet's Source value (Yingxia
    /// `selection.candidate.name`,
    /// `MusicSongInfoView.swift:48`): the upstream that
    /// served the stream, when a channel served it.
    var songInfoSourceName: String? { resolvedChannelLabel }
    /// Whether a sourced selection is playing, for the
    /// sheet's Lossy fallback tile (Yingxia shows it only
    /// with a selection, `MusicSongInfoView.swift:37`).
    var songInfoHasSelection: Bool { currentProbe != nil || currentResolved != nil }
    /// The whole theme settings, for the pages that observe this
    /// view model instead of the home view model (the downloads
    /// page paints its canvas from it). (1.0.45) A tracked
    /// STORED property, not a computed read of the settings
    /// store: the store is an `ObservableObject`, so a computed
    /// read of it registers no Observation tracking and a theme
    /// pick would redraw the picker page only. The settings
    /// sink in `init` keeps this in step with the store.
    var themeSettings: PluginSettings = PluginSettings()
    /// Colour-theme forwarding (1.0.35): same reason as the home
    /// view model — the player views observe this view model, so
    /// a theme pick must redraw them (standard page seek fill,
    /// failure amber) instead of only the picker page.
    private var cancellables = Set<AnyCancellable>()
    private let subscription: CloudMusicSubscription?
    /// Imported LX sources (Phase 2): their providers are appended
    /// after the subscription channels in the resolver, as the
    /// fallback. Nil when the module was created without them.
    private let lxSources: LXSourceLibraryStore?
    /// Liked songs (Phase 3): the same store the home view model
    /// owns, so Now Playing can like the current track and the
    /// Favorites page sees it. Nil when the module was created
    /// without it (older call sites).
    private let favoritesStore: FavoritesStore?
    /// Imported extensions (Phase 4): their providers are appended
    /// after the LX sources in the resolver, as the last fallback.
    /// Nil when the module was created without them.
    private let extSources: ExtLibraryStore?
    /// Playback history + resume points (Phase 4): the same store
    /// the home view model owns, so the home page can show recent
    /// plays. Nil when the module was created without it.
    private let historyStore: PlaybackHistoryStore?
    /// Coda listening-report recorder (LocalHistoryRecorder).
    private let listeningRecorder = AlohaListeningRecorder()
    /// Source health (Phase 4): the resolver records each
    /// channel's outcome here (see SourceResolver). Nil when the
    /// module was created without it.
    private let healthStore: SourceHealthStore?
    /// Lyrics (Phase 4): loaded for each track as it starts, so
    /// the Now Playing panel just displays. Nil when the module
    /// was created without it (then the lyrics toggle is hidden).
    /// Internal: LyricsStore is a plugin-internal type, and every
    /// reader (Now Playing panel) is in this module.
    let lyricsStore: LyricsStore?
    /// Downloads library (1.0.9): where `download(track:)` stores
    /// finished files. Nil when the module was created without one
    /// — download / local playback then report "not ready".
    /// Internal: DownloadsStore is a plugin-internal type.
    let downloadsStore: DownloadsStore?
    /// The pending-download queue (1.0.76): where `download(track:)`
    /// enqueues a song instead of downloading it one-shot. Nil
    /// when there is no downloads store. The view reads its
    /// `pending` list for the "Caching" section. A `var` (not a
    /// `let`) so the queue can be created at the end of init: its
    /// closures capture self, which a `let` assigned in the same
    /// statement could not do.
    public private(set) var downloadQueue: DownloadQueue? = nil
    /// Background task keeping downloads going after the app
    /// backgrounds (1.0.80) — Yingxia `onStart`
    /// (`MusicDownloads.swift:64-65`). `.invalid` when no task is
    /// active. Private: only the background-task helpers touch it.
    private var downloadBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// Called after the player records a history entry, so the
    /// home view model can reload its published recent list. Set
    /// by the view model that owns the player.
    @ObservationIgnored public var onHistoryChanged: (() -> Void)?
    /// Navigation hooks the home view model may set (1.0.9): Now
    /// Playing's "more" menu shows "View Artist" / "View Album" /
    /// "Add to Playlist" only when the corresponding hook is set —
    /// the player itself owns no navigation.
    /// The artist name to open (1.0.114): the menu lists each
    /// artist of a multi-artist song separately (Yingxia
    /// `MusicArtistMenu`, `App/MusicView.swift:722-748`), so the
    /// hook carries the chosen name, not the whole track.
    @ObservationIgnored public var onViewArtist: ((String) -> Void)?
    @ObservationIgnored public var onViewAlbum: ((PlaylistTrack) -> Void)?
    /// The style actually shown this presentation: the settings
    /// style. All four styles are free (1.0.10: the Yingxia Pro
    /// trial is removed — this plugin has no Pro membership, so
    /// the 3-try limit only locked the user out with no way to pay).
    public private(set) var presentedStyle: PlayerStyle = .standard
    /// Sleep timer countdown in seconds (1.0.9); nil = no timer.
    /// Hits zero → `stop()` and back to nil.
    public private(set) var sleepTimerRemaining: Int?
    /// "End of Song" sleep mode (1.0.42): instead of a countdown,
    /// stop after the current song finishes, with the next song
    /// cued at its start (Yingxia `SleepTimer.endsWithItem`,
    /// `SleepTimer.swift:22-23, 128-175`). Mutually exclusive
    /// with `sleepTimerRemaining`.
    public private(set) var sleepEndsWithItem = false
    /// The minutes picked for the running countdown (1.0.114),
    /// so the menu ticks the choice that was made while it runs
    /// (Yingxia `SleepTimer.minutes`, `App/SleepTimer.swift:31-32`);
    /// nil when no countdown is armed. The remaining seconds
    /// alone cannot say which choice it was once some have run.
    public private(set) var sleepTimerMinutes: Int?
    /// When the running countdown stops playback (1.0.114), for
    /// the menu's "Until …" subtitle (Yingxia
    /// `SleepTimer.status`, `App/SleepTimer.swift:102-108`): a
    /// fixed moment, so the menu label does not re-render every
    /// second the way reading `sleepTimerRemaining` would.
    public private(set) var sleepTimerDeadline: Date?
    /// A download is in progress (1.0.9).
    public private(set) var isDownloading = false
    private var sleepTimerTask: Task<Void, Never>?
    /// The next song's channel, found while this one ends
    /// (1.0.104, wave 2, G13): the next track starts without a
    /// resolve pause. Yingxia `MusicPreparedSelection`
    /// (`MusicResolution.swift:245-274`): prepared once per
    /// next song, consumed once by `playCurrent`, dropped on
    /// playlist change / stop.
    private var prepared: MusicPreparedSelection?
    /// The track `prepared` was found for; preparation runs
    /// once per next song.
    private var preparedFor: String?
    private var prepareTask: Task<Void, Never>?
    /// When the current preparation started; inside the lead
    /// window an aged preparation is refreshed once, not kept
    /// stale against address expiry.
    private var preparedStartedAt: Date?
    /// Stall-gate diagnostics (batchOC supplement):
    /// one defer/release line per work+track, so a
    /// device log shows buffered-ahead at each
    /// auxiliary start without tick spam. The 8 s
    /// forward buffer itself is unchanged -- 8->16
    /// needs a device A/B, not a guess.
    private var stallGateLogged: Set<String> = []
    /// The next own song's stream, found while this one ends
    /// (1.0.106): Yingxia prepares an own song's selection too
    /// (`MusicPlaybackSession.prepareNextIfDue`,
    /// `App/MusicPlaybackSession.swift:759-763`), so a crossfade
    /// can reach it; Aloha's prepared selection carries only a
    /// channel source or YouTube media, so the own stream rides
    /// beside it, for `preparedFor`'s track.
    private var preparedOwnStream: ResolvedSourceStream?
    /// Sound (1.0.106): the equalizer / effects / levelling /
    /// crossfade controller (Yingxia `MusicPlaybackSession.sound`,
    /// `App/MusicPlaybackSession.swift:216`). Shared, as Yingxia's
    /// is: the settings page and Now Playing's menu read the same
    /// one the player pushes songs through.
    @ObservationIgnored let sound = MusicSoundController.shared
    /// The crossfade's fading-out song on its old player, its
    /// tap, and the task that lets it go (Yingxia
    /// `MusicPlaybackSession.tail` / `tailTap` / `tailEnd`,
    /// `App/MusicPlaybackSession.swift:218-220`).
    private var tail: AVPlayer?
    private var tailTap: MusicAudioTap?
    private var tailEnd: Task<Void, Never>?
    /// The next song set on its own player for a crossfade
    /// (Yingxia `MusicPlaybackSession.incoming`, `:222`).
    private var incoming: MusicCrossfadeHandoff?
    /// Set by `crossfadeIfDue` as it advances: the load it starts
    /// takes the incoming song over instead of dropping it (every
    /// other load drops it in `stageCurrentTrack`).
    private var crossfadeHandoffPending = false
    /// Song cache (Coda AudioCache): the store/writer over
    /// dataDirectory/AudioCache, built lazily from the
    /// downloads directory's parent; the lease on the cached
    /// file now playing, released when the track changes.
    private var songCacheStore: SongCacheStore?
    private let songCacheSettings = SongCacheSettings()
    /// The playback tees still able to fetch, by item: the
    /// current song, the crossfade incoming/tail and the audio
    /// item kept under the video. Pruned at every mount; a
    /// pruned tee cancels and discards its incomplete partial.
    private var songCacheHandles: [ObjectIdentifier: SongCachePlaybackHandle] = [:]
    private var songCacheLease: UUID?
    /// The address now playing, for AutoMix analysis of the
    /// outgoing song (Coda analyzes the resolved stream).
    private var currentPlaybackURL: URL?
    private var currentPlaybackHeaders: [String: String] = [:]
    /// The AutoMix volume/rate ramp for a planned transition
    /// (Coda AutoMixDeckTransitionController envelope).
    private let autoMixRamp = AlohaAutoMixFadeRamp()
    /// The MV's media while a music video plays (Phase 4), and
    /// the audio item to swap back to when it closes.
    private var mvMedia: ResolvedMedia?
    private var audioItemBeforeVideo: AVPlayerItem?
    /// The current track's music video, once the lookup has
    /// found one (1.0.114): Now Playing's menu shows Play MV
    /// only then (Yingxia `MusicVideoLookup` +
    /// `MusicVideoButton`, `App/MusicVideoViews.swift:25-51`;
    /// the item is `if let video` in the menu,
    /// `App/MusicNowPlayingScreen.swift:309`). The track id is
    /// the observable half the menu reads; the media rides
    /// beside it so tapping opens the found video at once.
    public private(set) var foundMusicVideoTrackId: String?
    private var foundMusicVideoMedia: ResolvedMedia?
    /// Whether the current track is liked (for Now Playing's more
    /// menu). Refreshed on track change and after a toggle.
    public private(set) var isCurrentTrackLiked = false
    /// The zoom namespace for Now Playing (Yingxia `nowPlayingZoom`, `App/RootView.swift:82` +
    /// `App/MusicNowPlayingScreen.swift:621`): the strip and the presenter live in separate host mount points
    /// with no shared Aloha ancestor, so the ID travels through the shared view model instead of the
    /// environment. Set by the strip on appear; observed, so the strip and the presenter pick it up.
    public var zoomNamespace: Namespace.ID?
    /// Called when the current track actually changes (see
    /// `currentTrack` above), so the home view model can
    /// redraw the continue card. Set by the view model that
    /// owns the player.
    @ObservationIgnored public var onCurrentTrackChanged: (() -> Void)?
    /// Called after the player toggles a like itself (Now Playing's
    /// menu), so the home view model can reload its published
    /// favorites list. Set by the view model that owns the player.
    @ObservationIgnored public var onFavoritesChanged: (() -> Void)?
    private let log: (String) -> Void

    public var player = AVPlayer()

    /// Coda's deck starts every load and seek muted and only
    /// unmutes once the player reports playing
    /// (`AudioPlaybackDeck.swift:127-128` load sets
    /// `player.volume = 0`, `:160-168` seek does the same,
    /// `:219-230` the playing state restores
    /// `outputVolume`), so decoder start/seek garbage and
    /// the waveform discontinuity never reach the speaker
    /// as a pop (Jack 2026-12-23: 歌曲爆音）. Aloha's
    /// AVPlayer had no such gate: a new item and a seek
    /// sounded at full volume from the first sample.
    /// `settleMuteGeneration` invalidates a stale restore
    /// when a newer load/seek supersedes it.
    @ObservationIgnored private var settleMuteGeneration = 0
    @ObservationIgnored private var settleMuteTask: Task<Void, Never>?

    /// Mute now; once `item` is the current item and the
    /// player reports playing, ramp back to full over
    /// ~80 ms (Coda's mixer smooths its volume steps; an
    /// AVPlayer volume jump at an arbitrary waveform point
    /// is itself a discontinuity). A paused intent
    /// restores at once — nothing is sounding — and a
    /// 10 s ceiling keeps a stuck item from staying muted
    /// if it later starts without a new mount.
    private func muteUntilSettled(item: AVPlayerItem) {
        settleMuteGeneration += 1
        let generation = settleMuteGeneration
        settleMuteTask?.cancel()
        player.volume = 0
        settleMuteTask = Task { @MainActor [weak self, weak item] in
            let deadline = Date().addingTimeInterval(10)
            while !Task.isCancelled {
                guard let self, self.settleMuteGeneration == generation else { return }
                guard let item, self.player.currentItem === item else { return }
                if !self.isPlaying || self.player.timeControlStatus == .playing
                    || Date() >= deadline {
                    break
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let self, self.settleMuteGeneration == generation,
                  let item, self.player.currentItem === item else { return }
            // ~80 ms ramp in 8 steps.
            for step in 1...8 {
                if Task.isCancelled || self.settleMuteGeneration != generation { return }
                self.player.volume = Float(step) / 8
                try? await Task.sleep(for: .milliseconds(10))
            }
            self.player.volume = 1
        }
    }

    public private(set) var playlist: SavedPlaylist?
    public private(set) var queue: PlaybackQueue?
    /// The album or playlist the CURRENT track is playing from
    /// (Yingxia `MusicQueue.collection`, `MusicQueue.swift:11`),
    /// set when a track starts and read by
    /// `recordHistoryPosition`: a track of a collection is not
    /// recorded on its own — the collection is recorded instead.
    /// It follows `currentTrack`, not `queue`: `recordHistoryPosition`
    /// runs for the outgoing track before the new queue is in place,
    /// so it must read the collection the outgoing track played
    /// from, not the new queue's.
    private var currentCollection: MusicCollection?
    /// The saved list the current track plays from, if any — the
    /// saved-list half of `currentCollection` (1.0.54, Task H).
    /// Read by the history-position guard for the same reason.
    private var currentSavedPlaylist: SavedPlaylist?
    /// (1.0.45) `didSet` notifies the home view model when
    /// the track actually changes, so the continue card can
    /// hide while playing without the old Combine bridge
    /// (`player.$currentTrack`, gone with `@Published`):
    /// the home view model sets `onCurrentTrackChanged`
    /// like `onFavoritesChanged` below. The videoId guard
    /// keeps a same-track re-set from firing it.
    public private(set) var currentTrack: PlaylistTrack? {
        didSet {
            if oldValue?.videoId != currentTrack?.videoId {
                onCurrentTrackChanged?()
            }
        }
    }
    public private(set) var isPlaying = false
    public private(set) var isResolving = false
    public private(set) var errorKey: String?
    /// A short notice shown in Now Playing's status row (Yingxia
    /// `MusicPlaybackSession.notice`,
    /// `MusicPlaybackSession.swift:49`): a refusal or a wait,
    /// cleared after 3 s by `flash(_:)`.
    public private(set) var notice: String?

    /// Similar Songs run (Yingxia `MusicRadioRun`, `MusicRadioViews.swift:5-13`):
    /// the seed, for the next batch. Nil when no radio plays.
    private var radioSeed: PlaylistTrack?
    private var radioTask: Task<Void, Never>?
    /// Continuous-mix refill session (batchOC):
    /// the source the recommend big card started,
    /// its in-flight refill, and whether the last
    /// refill drained (play key then retries the
    /// refill instead of resuming the last song,
    /// Coda PlayerService.swift:700-703).
    private var mixSource: AlohaContinuousMixSource?
    private var mixTask: Task<Void, Never>?
    private var mixDrained = false
    private var mixPrefetchLatchTail: Int?
    public private(set) var isRefillingMix = false
    /// Instrumental versions found, offered to pick from (Yingxia
    /// `MusicInstrumentalChoice`, `MusicRadioViews.swift:16-20`).
    public var instrumentalChoice: (original: PlaylistTrack, versions: [PlaylistTrack])?
    /// Whether a per-song quality switch is in flight (Yingxia
    /// `MusicPlaybackSession.changingQuality`): the More menu
    /// shows an hourglass on the Quality row while it lasts.
    public private(set) var changingQuality = false
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 0
    /// Full-screen Now Playing (Apple Music style) presentation.
    /// Public setter: SwiftUI's fullScreenCover binding writes it
    /// on interactive dismiss.
    public var nowPlayingPresented = false
    /// Full-screen video player presentation. The video player plays
    /// one URL — the track's HLS master, which carries H.264 video
    /// variants plus AAC audio — on the shared AVPlayer, then swaps
    /// back to the audio-only item when it closes.
    public var videoPresented = false
    /// Set when "Play Video" is tapped but the track has no HLS
    /// master to play: the message shows in Now Playing and the
    /// audio keeps playing.
    public private(set) var videoErrorKey: String?
    /// "No music video was found for this song." is being shown
    /// (Jack 2026-12-19): a Play MV tap whose lookup found no
    /// MV says so — 暂时无法完成 / 没有找到这首歌的 MV。/ 好 —
    /// instead of failing silently. Yingxia's form is
    /// `store.error` under the same alert (`App/RootView.swift:
    /// 231-233`); Aloha's alert host is `MusicVideoNotFoundAlert`
    /// at the root. The MV page has its own alert and reads
    /// `playMusicVideo`'s Bool instead, so it never sets this.
    public var mvNotFoundPresented = false
    /// Guards the delayed video open (Now Playing must finish
    /// closing first): a track change, a stop, or a close bumps it
    /// and the pending open is discarded.
    private var videoOpenGeneration = 0
    /// Guards a track load (1.0.58, Yingxia
    /// `MusicPlaybackSession.generation`,
    /// `MusicPlaybackSession.swift:157`): `playCurrent` claims a run
    /// at its start and checks it after every await; a stop — or a
    /// newer load — bumps it, and the in-flight load discards its
    /// result instead of starting playback under a stopped or
    /// superseded track. Same pattern as `videoOpenGeneration`.
    private var playGeneration = 0
    /// The in-flight load (1.0.129): a new load cancels the
    /// previous one, as Yingxia cancels its `task` on every
    /// load and stop (`MusicPlaybackSession.swift:664,733,825`).
    /// Without this a superseded selection ran to completion —
    /// every rapid switch burned a full wave of channel and LX
    /// request budgets for a song nobody was waiting for, until
    /// the budgets ran out and playback stopped (Jack,
    /// 2026-12-11).
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    /// Start loading the queue's current track, cancelling any
    /// load still resolving the previous one.
    private func launchLoad(resumePosition: Double? = nil) {
        loadTask?.cancel()
        // Stage synchronously on EVERY entry point, not
        // only `play()`/`playLocalTracks`: shuffle play,
        // queue jumps, next/previous, retry and resume
        // launched unstaged, leaving a window where
        // `stagedRun == nil && !isResolving` read as
        // settled while the load had not even started —
        // a mini-bar tap there opened the immersive skin
        // with every loading gate open (Jack 2026-12-25,
        // seventh loading-open crash report). Staging
        // here is the same prologue `playCurrent` ran
        // first thing; it now just runs in the caller's
        // transaction, as `play()` always did.
        if stagedRun == nil {
            stagedRun = stageCurrentTrack()
        }
        loadTask = Task { await playCurrent(resumePosition: resumePosition) }
    }
    /// The per-item `status` KVO (1.0.86, Yingxia `setItem`,
    /// `MusicPlaybackSession.swift:884-896`): held here, not in
    /// `PlayerObservationTokens`, because it is replaced with every
    /// new item — assigning a new observation invalidates the old
    /// one, so a stale item can never fail a newer track. Nil in
    /// `stop()` / `giveUpOnCurrentTrack()` and in `playCurrent`'s
    /// prologue, before the next item is created.
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    /// The start watchdog task (1.0.86, Yingxia `startWatch`,
    /// `MusicPlaybackSession.swift:148,174,911-916`): armed when an
    /// item is set, cancelled on real playback, on pause, on stop,
    /// and when a newer load supersedes this one.
    @ObservationIgnored private var startWatch: Task<Void, Never>?
    /// AVError.mediaServicesWereReset (Yingxia
    /// `MusicPlaybackSession.swift:920`): the system's media
    /// services restarted and the player itself is dead.
    private static let mediaServicesWereReset = -11819
    /// The run claimed by the synchronous staging of the current
    /// track (1.0.64, see `stageCurrentTrack`): `play()` stages
    /// in the tap's own transaction, and the async `playCurrent()`
    /// launched from it picks this run up instead of claiming a
    /// second one. Nil when nothing is staged — every other
    /// entry point stages at `playCurrent` start, as before.
    private var stagedRun: Int?

    /// The observation tokens (see `PlayerObservationTokens`):
    /// held in a plain non-actor holder because `deinit` is a
    /// nonisolated context in Swift 6 and cannot touch this
    /// `@MainActor` class's own properties — the holder's own
    /// `deinit` does the cleanup when the view model releases it.
    private let observationTokens = PlayerObservationTokens()
    /// Heat (Jack 2026-12-20): screen-off playback needs no
    /// half-second tick — nothing is on screen, and the lock
    /// screen extrapolates. Background ticks every 2 s (end
    /// detection, next-song preparation and crossfade checks
    /// all tolerate it; they are armed seconds ahead), back
    /// to 0.5 s in the foreground for the seek bar and lyrics.
    @ObservationIgnored private var tickInBackground = false
    private var consecutiveFailures = 0
    private static let maxConsecutiveFailures = 3
    /// Position of the last saved resume point (Yingxia
    /// `MusicPlaybackSession.lastSavedPosition`): the periodic
    /// save only writes once playback moved 5 s past it.
    private var lastSavedResumePosition: Double = 0
    /// Position of the session restored paused at launch
    /// (Coda `restoreState`, PlayerService.swift:506,
    /// :3041-3085): no item is loaded until Play, which
    /// re-resolves and starts at this second (Coda
    /// `togglePlayPause`, :699-710). Cleared by any load
    /// staging, stop, or give-up.
    private var restoredResumePosition: Double?

    /// The media resolved for the current track (audio source, HLS
    /// master URL for the video player, true length), in memory
    /// only — never persisted.
    private var resolvedMedia: ResolvedMedia?
    /// Known true length of the current track
    /// (`videoDetails.lengthSeconds`, else the listing duration).
    /// The display trusts this over the item clock (see
    /// PlaybackTimeline): the progressive itag-140 fallback can
    /// report ~2x the real duration with silence in the second half.
    private var trustedDuration: Double?
    /// The probe that verified the current channel stream (its
    /// format, duration and completeness, read from the file
    /// itself): the per-song quality switch asks whether the new
    /// stream can resume where this one is
    /// (`MusicRecovery.canResume`, 1.0.103). Nil for YouTube /
    /// own / local-file playback, which has no channel stream.
    private var currentProbe: MusicProbeResult?
    /// The channel stream now playing (nil for YouTube / own /
    /// local-file playback). The per-song quality switch compares
    /// the new stream's address against this one.
    private var currentResolvedStream: ResolvedSourceStream?
    /// The whole sourced selection now playing (stream + probe
    /// + candidate + untried routes): recovery (1.0.104, G11)
    /// refreshes and switches from it. Nil for YouTube / own /
    /// local-file playback.
    private var currentResolved: ResolvedSource?
    /// Whether the current stream is lossy while the settings
    /// wanted lossless (Yingxia `MusicPlaybackSelection.degraded`,
    /// `MusicResolution.swift:499`): the Now Playing status
    /// shows "Lossy quality" for it. Set on every mount.
    var currentDegraded = false
    /// The recovery machine for the current load (1.0.104,
    /// G11): at most two extra resolves per failed stream —
    /// refresh the same channel once, then switch to an
    /// untried one. Reset in `playCurrent`'s prologue.
    private var recovery = MusicRecovery()
    /// Providers whose mounted stream died on this load.
    /// Recovery's untried list is empty once every LX route
    /// has raced, so giving up re-selects with these
    /// excluded instead of stopping on the song (Jack
    /// 2026-12-27: 播放失败不会选其他音源).
    private var deadSourceProviders: Set<String> = []
    /// A dead YouTube item already retried on its other
    /// address form (HLS <-> progressive, plain mount with
    /// no cache tee) for this load.
    private var deadItemRetriedAlternate = false
    /// A dead YouTube item already fell back to title
    /// matching for this load (direct first, matching kept
    /// as the fallback -- Jack 2026-12-20: 匹配也是没错的，
    /// 不能去除).
    private var deadItemTriedMatching = false
    /// What the current mount is, for the dead-item
    /// diagnostic line ("YouTube HLS", "YouTube progressive",
    /// a channel upstream…).
    private var currentMountLabel: String?
    /// Whether this track's play is already in Recently Played
    /// (1.0.104, G14): Yingxia `MusicPlaybackSession.recordedPlay`
    /// (`MusicPlaybackSession.swift:177`): recorded once, when
    /// the player first reports `.playing` — not at mount, or a
    /// song that never sounded counts as played.
    private var recordedPlay = false
    /// When the player was last rebuilt after a media-services
    /// reset (1.0.104, G15): not again within a minute.
    private var playerReplacedAt: Date?
    /// The background grace held while a song resolves or
    /// loads (1.0.104, G16): released once it plays, pauses,
    /// stops or fails.
    private let backgroundGrace = BackgroundGrace(name: "Next song")
    /// The stall-at-end watch (1.0.104, G16): armed when the
    /// player starts waiting within 3 s of the end, it ends the
    /// song after 3 s of no sound there.
    private var endStallTask: Task<Void, Never>?
    /// Whether the player was waiting at the end on the last
    /// tick: the watch arms on the transition into waiting,
    /// not on every tick while waiting.
    private var wasWaitingAtEnd = false
    /// The in-flight per-song quality switch, if any (Yingxia
    /// `MusicPlaybackSession.qualityTask`): a new switch cancels
    /// the old one, and a track change or a stop cancels it too.
    private var qualityTask: Task<Void, Never>?
    /// Guard so the synthesized end-of-track fires once per track.
    private var hasSynthesizedEnd = false
    /// Whether this track's play has already been counted on its
    /// server (1.0.93, Yingxia `MusicServerScrobble`,
    /// `MusicServers.swift:773-785`, 65b207d): reset with
    /// `hasSynthesizedEnd` whenever a new track loads. The tick
    /// sets it when the due point is reached; the play-start
    /// scrobble (`submission: false`) does not set it — it is a
    /// now-playing notice, not the counted play.
    private var scrobbleSubmitted = false
    /// The current track's own lyric, fetched before the panel
    /// loads (1.0.93): the `savedLyrics` baseline for an own
    /// track, keyed by the mirror key so a stale fetch can never
    /// serve the wrong track. Only the current track is kept.
    private var ownLyricsKey: String?
    private var ownLyricsValue: Lyrics?
    /// Spotify tracks resolved to YouTube videoIds, in memory for
    /// the session only (track id -> YouTube videoId).
    private var resolvedVideoIDs: [String: String] = [:]
    /// Songs whose MV fell back to YouTube (Jack 2026-12-19),
    /// resolved to the videoId that matched, in memory for the
    /// session only ("source:track id" -> YouTube videoId).
    /// Separate from `resolvedVideoIDs`: that one is Spotify
    /// playback matching, this one is the MV lookup, and the
    /// two must not serve each other's answers. The misses are
    /// kept too, so the per-track MV lookup does not re-run a
    /// YouTube search for a song that already had none.
    private var resolvedMusicVideoYouTubeIDs: [String: String] = [:]
    private var musicVideoYouTubeMisses: Set<String> = []
    /// The channel upstream that resolved the current sourced track
    /// ("vkeys · QQ"), shown as the audio source label; nil for
    /// YouTube / Spotify tracks (their label comes from
    /// `resolvedMedia`).
    private var resolvedChannelLabel: String?
    /// The display name of a channel / LX source / extension for
    /// the Channels sheet: the subscription's channel name, the
    /// LX source's name, the extension's name — falling back to
    /// the raw provider id when the source is gone.
    func channelDisplayName(for provider: String) -> String {
        // Known channels first: their proper names follow the
        // app language (咪咕音乐/念心/GD音乐台/星海 in
        // Simplified), never the system locale.
        let knownBare = provider.hasPrefix("plugin:")
            ? String(provider.dropFirst("plugin:".count)) : provider
        if let known = Self.knownChannelName(knownBare) { return known }
        if let channel = subscription?.displayListing.channels.first(where: { $0.id == provider }) {
            let name = channel.displayName(
                languageCode: AppLanguage.resolvedLanguage())
            if name != provider { return name }
        }
        if provider.hasPrefix("lx:"), let source = lxSources?.sources.first(where: { "lx:\($0.id)" == provider }) {
            return source.info.name
        }
        if provider.hasPrefix("ext:"), let ext = extSources?.extensions.first(where: { "ext:\($0.id)" == provider }) {
            return ext.name
        }
        // Plugin stream providers answer as "plugin:<source>"
        // (AlohaPluginStreamProvider / AlohaForeignStreamProvider);
        // the list shows the source's manifest name, never the
        // raw id (Jack 2026-12-13).
        let bare = provider.hasPrefix("plugin:")
            ? String(provider.dropFirst("plugin:".count)) : provider
        if let owner = AlohaPluginManager.shared.owner(ofSource: bare),
           let source = owner.manifest.sources.first(where: { $0.id == bare }) {
            let name = source.name.localized
            if !name.isEmpty { return name }
        }
        return Self.knownChannelName(bare) ?? bare
    }

    /// Proper names for the ids playback answers with when no
    /// listing or manifest names them: the 官方源 six channels
    /// (original-plugin plugin.json: 咪咕/念心/VKeys/GD音乐台/
    /// 星海/HYW) and the platforms a plugin source id names.
    static func knownChannelName(_ id: String) -> String? {
        switch id {
        case "migu", "aloha-migu": return L.string("music.platform.migu")
        case "nianxin": return L.string("coda.channel.nianxin")
        case "vkeys": return "VKeys"
        case "gdstudio": return L.string("coda.channel.gdstudio")
        case "xinghai": return L.string("coda.channel.xinghai")
        case "hyw": return "HYW"
        case "netease", "aloha-netease": return L.string("music.platform.netease")
        case "qq", "aloha-qq": return L.string("music.platform.qq")
        case "kuwo", "aloha-kuwo": return L.string("music.platform.kuwo")
        case "youtube", "aloha-youtube": return "YouTube"
        case "spotify": return "Spotify"
        case "kugou", "aloha-kugou": return L.string("coda.channel.kugou")
        case "bodian": return L.string("coda.channel.bodian")
        case "qishui": return L.string("coda.channel.qishui")
        case "apple", "aloha-apple": return "Apple Music"
        case "aloha-original", "aloha-channels": return AlohaPluginManager.shared.officialSourceDisplayName
        default: return nil
        }
    }

    /// The 官方源 six channel ids, in the plugin's own order
    /// (original-plugin plugin.json), for the 播放渠道 list:
    /// the added source's / plugin's listing when it has
    /// loaded, else the six while the 官方源 plugin is
    /// installed. Empty without the official source — nothing
    /// is built in.
    var officialChannelIDs: [String] {
        let known = ["migu", "nianxin", "vkeys", "gdstudio", "xinghai", "hyw"]
        if let subscription {
            let listed = subscription.displayListing.channels.map(\.id)
                .filter { known.contains($0) }
            if !listed.isEmpty { return listed }
            if subscription.hasOfficialSource
                || AlohaPluginManager.shared.officialSourcePluginInstalled {
                return known
            }
        }
        return []
    }

    /// Load the 官方源 plugin's channel listing for display
    /// (no-op with an added address or no plugin).
    func loadOfficialChannels() async {
        await subscription?.loadPluginChannels()
    }
    /// The last sourced resolution's per-channel outcomes (the
    /// Channels sheet's rows): set when the current track
    /// resolves, cleared with the track. Prefetch does not touch
    /// it — the sheet is about the playing track, not the next.
    var channelAttempts: [ResolveAttempt] = []
    /// One answered tier for one platform, from asking a
    /// channel at that tier on purpose (Jack 2026-12-21:
    /// 逐档真问渠道做全表，有答才列）. Channels take three
    /// distinct requests （标准/极高/无损）; the answer is
    /// classified on the seven-stop scale by its probed
    /// format or claim, so Hi-Res/母带 rows appear only
    /// when a channel really answered one.
    struct PlatformTierAnswer: Identifiable {
        let provider: String
        let platform: MusicPlatform
        let songID: String
        /// The tier the source names (Coda
        /// AudioQualityOption.quality, Models.swift:750-754).
        let level: AlohaExpectedQualityLevel
        /// The plugin's own row title (Coda option.title),
        /// nil for a probed answer.
        var title: String? = nil
        /// Why the account cannot play this tier, when the
        /// source refused it (Coda option.restriction,
        /// Models.swift:758-765): a locked row, excluded
        /// from best, never dropped.
        var restriction: String? = nil
        /// The tier the stream actually holds, when a check
        /// found it below `level` (Coda option.actual,
        /// Models.swift:755-764): best compares this, the
        /// row warns 标称与实际不符.
        var actualLevel: AlohaExpectedQualityLevel? = nil
        var isPlayable: Bool { restriction == nil }
        /// What "best" compares: the tier the file holds,
        /// not the one named (Coda effectiveQuality,
        /// Models.swift:762-764).
        var effectiveLevel: AlohaExpectedQualityLevel {
            actualLevel ?? level
        }
        var id: String { "\(platform.rawValue)|\(provider)|\(level.rawValue)" }
    }
    private(set) var platformTierAnswers: [PlatformTierAnswer] = []
    private(set) var isLoadingPlatformTiers = false
    private var platformTierTrackID: String?
    private var platformTierLoadDone = false
    /// The provider the Channels sheet's row tap chose: the next
    /// resolution asks it first, then clears this (one-shot).
    private var preferredProviderForNextResolve: String?
    /// The channel-chain resolver for the current listing + settings.
    /// Rebuilt when the listing or the relevant settings change
    /// (rebuilding resets the in-memory request budgets — rare, and
    /// documented in SourceResolver).
    private var cachedResolver: SourceResolver?
    private var cachedResolverFingerprint = ""
    /// The track currently playing after it was removed upstream by
    /// a background sync: it plays to its end, then the player
    /// continues with the fresh queue.
    private var detachedTrack: PlaylistTrack?

    // MARK: - Now Playing (lock screen / Control Center / Dynamic Island)
    //
    // The upstream MusicPlugin drives exactly this surface
    // (AVAudioSessionCategoryPlayback + MPNowPlayingInfoCenter +
    // MPRemoteCommandCenter); 1.0.0 had none of it, so audio kept
    // playing in the background with nothing shown anywhere.
    private var audioSessionConfigured = false
    /// Cover art, in memory only, keyed by videoId. Never persisted:
    /// the track model stores only the cover URL, not image data.
    private var artworkCache: [String: MPMediaItemArtwork] = [:]
    private var lastNowPlayingUpdate = Date.distantPast
    private var lastNowPlayingLyricIndex: Int?
    private static let nowPlayingUpdateInterval: TimeInterval = 1.0

    init(
        settingsStore: PluginSettingsStore? = nil,
        subscription: CloudMusicSubscription? = nil,
        lxSources: LXSourceLibraryStore? = nil,
        favoritesStore: FavoritesStore? = nil,
        extSources: ExtLibraryStore? = nil,
        historyStore: PlaybackHistoryStore? = nil,
        healthStore: SourceHealthStore? = nil,
        lyricsStore: LyricsStore? = nil,
        downloadsStore: DownloadsStore? = nil,
        log: @escaping (String) -> Void = { _ in }
    ) {
        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
        self.favoritesStore = favoritesStore
        self.extSources = extSources
        self.historyStore = historyStore
        if let historyStore { AlohaListeningLog.shared.configure(directory: historyStore.directory) }
        self.healthStore = healthStore
        self.lyricsStore = lyricsStore
        self.downloadsStore = downloadsStore
        self.log = log
        self.themeSettings = settingsStore?.settings ?? PluginSettings()
        // The lyrics store reads the online-TTML switch + mirror
        // URL from the same settings (1.0.9).
        self.lyricsStore?.settingsStore = settingsStore
        // (1.0.81) A cached song's own lyric is the baseline the
        // panel shows at once — Yingxia `loadLyrics`
        // (`App/MusicPlaybackSession.swift:1126-1148`). This
        // closure captures self, so it sits here, AFTER every
        // stored property is assigned: at its old place (before
        // `self.log = log`) Build #341 failed with "variable
        // 'self.log' used before being initialized" — a closure
        // may not capture self while any stored property is
        // still unassigned.
        self.lyricsStore?.onlineWorkGate = { [weak self] track in
            guard let self else { return true }
            return await self.waitForStablePlayback(
                trackID: track.videoId, work: "lyrics")
        }
        self.lyricsStore?.savedLyrics = { [weak self] track in
            self?.downloadsStore?.lyrics(for: track)
                ?? self?.ownLyrics(for: track)
        }
        // Colour-theme forwarding (1.0.35, reworked 1.0.45):
        // the theme lives in the settings store, while the
        // player views observe this view model. The store is
        // an `ObservableObject`, so the old
        // `objectWillChange.send()` cannot stay — this model
        // is `@Observable` now and has no `objectWillChange`.
        // Instead the sink copies the settings into the
        // tracked `themeSettings` above, which is what the
        // views read (through `themeAccent` / `themeAmber`),
        // so a theme pick redraws the player views.
        // (1.0.69) The sink used to hang on
        // `settingsStore.objectWillChange`: Combine fires
        // `objectWillChange` in the @Published property's
        // `willSet`, BEFORE the new value is stored, so the
        // copy above always read the PREVIOUS theme — every
        // player-observed page (Now Playing, mini bar,
        // downloads, lyrics, search facet chips) lagged one
        // theme pick behind and only caught up after a
        // container restart re-read the persisted value in
        // `init`. `$settings` publishes AFTER the new value
        // lands, so the copy is the new theme and the pages
        // redraw at once. (Yingxia: `choose` assigns
        // `current` before persisting, App/ColorThemes.swift:
        // 412-416 — readers must see the new value.)
        settingsStore?.$settings.sink { [weak self] settings in
            guard let self else { return }
            self.themeSettings = settings
        }.store(in: &cancellables)
        // The holder needs the player to remove the time
        // observer in its own deinit (see PlayerObservationTokens).
        observationTokens.player = player
        configurePlayer()
        observationTokens.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil, queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            Task { @MainActor in
                guard let item = notification.object as? AVPlayerItem,
                      item == self.player.currentItem else { return }
                await self.handleTrackEnded()
            }
        }
        // (1.0.85) A resolved stream can still be a dead item:
        // a fast low-priority source can answer an address the
        // prober passes (`MusicProber` passes .m3u8, short
        // answers and network errors) that AVPlayer then cannot
        // play. Nothing watched the item's status, so the play
        // tail ran (replaceCurrentItem, player.play(),
        // isPlaying = true) and the dead item faked "playing"
        // forever — no sound, frozen progress, no error. The
        // player posts AVPlayerItemFailedToPlayToEndTime when an
        // item fails to play, so this observer — the same shape
        // as the end observer above, registered once in init —
        // routes that failure through the existing resolve
        // failure path (see handleItemFailed): the track shows
        // its error, and after two consecutive failures the
        // player gives up on it, exactly as a failed resolve
        // does. The guard keeps stale items out: a stop or a
        // newer tap replaces the current item first, so a late
        // failure from an old item never matches.
        observationTokens.itemFailedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil, queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            Task { @MainActor in
                guard let item = notification.object as? AVPlayerItem,
                      item == self.player.currentItem else { return }
                await self.handleItemFailed()
            }
        }
        // Audio-session interruptions (phone call, Siri, alarm):
        // when the interruption ends and the system says resume,
        // re-activate the session and re-push the Now Playing
        // info — otherwise the status bar / Dynamic Island can
        // stay empty after the call even though playback resumes.
        observationTokens.interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            Task { @MainActor in
                guard let userInfo = notification.userInfo,
                      let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: typeValue),
                      type == .ended else { return }
                let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                guard options.contains(.shouldResume) else { return }
                try? AVAudioSession.sharedInstance().setActive(true)
                self.updateNowPlaying()
            }
        }
        // Downloads across backgrounding (1.0.80): backgrounding
        // starts (or keeps) the background task so transfers keep
        // going — the task is what keeps the app alive to finish
        // them, and it ends when the system ends it (see
        // `beginDownloadBackgroundTask`'s expiration handler, which
        // suspends the queue). Foregrounding wakes the queue so
        // anything suspended resumes from its breakpoint, and ends
        // the task — a foreground app does not need it. If the app
        // is killed while backgrounded, the relaunch resumes the
        // same way from `downloads-pending.json` (Yingxia `suspend`/
        // `wake`, `MusicDownloads.swift:185-193`).
        observationTokens.backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.setTickInBackground(true)
                self.listeningRecorder.checkpoint()
                self.beginDownloadBackgroundTask()
            }
        }
        observationTokens.foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.setTickInBackground(false)
                self.downloadQueue?.wake()
                self.endDownloadBackgroundTask()
            }
        }
        // batchMZ (Jack 2026-12-30 03:49 HST: 运行一会
        // 闪退): no memory-warning handling existed
        // anywhere; the lock-screen artwork/preview
        // caches below only grew, one 768x1024 preview
        // bitmap per album played. On the system's
        // warning, drop every recreatable artwork
        // cache; the next updateNowPlaying rebuilds
        // the current track's.
        observationTokens.memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.artworkCache.removeAll()
                self.lockMotionCache.removeAll()
                self.lockMotionKeys.removeAll()
                self.lockMotionPreview.removeAll()
            }
        }
        // The legacy remote-control registration the upstream
        // MusicPlugin also calls: make this app the remote-event
        // receiver alongside MPRemoteCommandCenter below.
        UIApplication.shared.beginReceivingRemoteControlEvents()
        registerRemoteCommands()
        // The pending-download queue (1.0.76): the transfer resolves
        // the track's direct audio URL and streams its bytes into a
        // `.part` file; the finisher adopts the file into the store.
        // Created here, at the end of init, so the closures can
        // capture self — and the queue's own init resumes whatever
        // was queued when the app last ran.
        downloadQueue = downloadsStore.map { store in
            DownloadQueue(
                directory: store.directory,
                transfer: { [weak self] item, report in
                    guard let self else { throw CancellationError() }
                    return try await self.downloadTransfer(item: item, report: report)
                },
                onFinished: { [weak self] item, result in
                    guard let self, let store = self.downloadsStore else { return }
                    // (1.0.79) An HLS result is a folder, adopted in
                    // place — the store only records it. A file
                    // result is a temp file, adopted by copy.
                    // (1.0.90) The probe is recorded HERE, at
                    // download time — Yingxia `resolve`
                    // (`MusicDownloads.swift:247`): the finished
                    // file's own head is sniffed once, and the
                    // extension is named from it
                    // (`Transfer.fileExtension`,
                    // `DownloadTransfer.swift:468-496`) — the same
                    // head `prepare` (`:161`) reads before the
                    // transfer, only later: the bytes are the
                    // stream's first bytes either way. The
                    // candidate is the one the resolve won (on
                    // the queue item since `downloadTransfer`).
                    // No extra request is made for either.
                    let queued = self.downloadQueue?.item(id: item.track.videoId)
                    let candidate = queued?.candidate
                    // (1.0.104, G18) The resolve's probe, when the
                    // run won one: the finisher records the full
                    // probe (codec, duration, completeness,
                    // evidence) with the song, not just the head
                    // sniff's container. Without one — own and
                    // YouTube runs — the old container-only record.
                    let queuedProbe = queued?.probe
                    let saved: DownloadedTrack
                    if let media = result.media {
                        let probe = queuedProbe.map { DownloadProbe(probe: $0, container: nil, isHLS: true) }
                            ?? DownloadProbe(container: nil, isHLS: true, byteLength: nil)
                        saved = try store.saveHLS(track: item.track, folder: result.fileURL, media: media, candidate: candidate, probe: probe)
                    } else {
                        let head = Self.transferHead(of: result.fileURL)
                        let ext = DownloadsStore.fileExtension(url: result.fileURL, mimeType: result.mimeType, head: head)
                        let byteLength = (try? FileManager.default.attributesOfItem(atPath: result.fileURL.path))?[.size] as? NSNumber
                        let container = MusicProber.sniff([UInt8](head))
                        let probe = queuedProbe.map { DownloadProbe(probe: $0, container: container, isHLS: false, byteLength: byteLength?.int64Value) }
                            ?? DownloadProbe(container: container, isHLS: false, byteLength: byteLength?.int64Value)
                        saved = try await store.save(
                            track: item.track,
                            from: result.fileURL,
                            fileExtension: ext,
                            candidate: candidate,
                            probe: probe
                        )
                    }
                    // (1.0.81) The lyric and the cover are saved
                    // beside the song — never allowed to fail the
                    // download itself (see `saveDownloadExtras`).
                    await self.saveDownloadExtras(for: item.track, saved: saved)
                }
            )
        }
        // `isDownloading` follows the queue (the Now Playing
        // download button disables while anything is on its way,
        // 1.0.9) — including whatever the queue resumed in its init.
        downloadQueue?.onPendingChange = { [weak self] in
            guard let self else { return }
            self.isDownloading = !(self.downloadQueue?.pending.isEmpty ?? true)
            // Nothing left on its way: the background task may end
            // — there is nothing to keep alive for.
            if self.downloadQueue?.pending.isEmpty == true {
                self.endDownloadBackgroundTask()
            }
        }
        isDownloading = !(downloadQueue?.pending.isEmpty ?? true)
        // (1.0.80) A download starts running: start the background
        // task that keeps it going after the app backgrounds —
        // Yingxia `onStart` (`MusicDownloads.swift:64-65`). The
        // queue's own init already resumed whatever was queued, so
        // a task is also started now when anything is already
        // running; later starts go through `onStart`.
        downloadQueue?.onStart = { [weak self] in
            guard let self else { return }
            self.beginDownloadBackgroundTask()
        }
        if downloadQueue?.pending.contains(where: \.isActive) == true {
            beginDownloadBackgroundTask()
        }
        restoreSavedSessionIfImmersive()
    }

    /// Coda launch restore (PlayerService.swift:506 init
    /// `restoreState()`, :3041-3085): the saved queue,
    /// current track and position come back paused, so
    /// the mini bar shows the last song and Play resumes
    /// at the breakpoint. 沉浸 only (Jack 2026-12-27
    /// 沉浸就是按 Coda; 默认映匣不动 — its Continue card
    /// stays the way back), and only while the resume
    /// setting is on (the same `resumePlayback` gate as
    /// `resumeFromPoint`). Nothing loads or sounds here:
    /// the stream resolves on Play (`resume()`), exactly
    /// as Coda's restored session re-resolves in
    /// `togglePlayPause` (:699-710). A tap that starts
    /// something first wins — the guards re-check after
    /// the store read.
    private func restoreSavedSessionIfImmersive() {
        // Absent key = the AppStorage default `.coda`.
        guard UserDefaults.standard.string(forKey: AlohaMiniBarStyle.key)
                != AlohaMiniBarStyle.aloha.rawValue,
              settingsStore?.settings.resumePlayback ?? true,
              let historyStore else { return }
        Task { [weak self] in
            guard let self,
                  let point = await historyStore.resumePoint(),
                  point.isResumable, let track = point.currentTrack,
                  currentTrack == nil, queue == nil,
                  !isPlaying, stagedRun == nil else { return }
            playlist = SavedPlaylist(
                playlistId: "resume",
                title: point.source ?? L.string("history.title"),
                sourceInput: "",
                isComplete: true,
                tracks: point.tracks,
                source: point.tracks.first?.source
            )
            detachedTrack = nil
            dropPrepared()
            lastSavedResumePosition = point.position
            restoredResumePosition = point.position
            queue = PlaybackQueue(
                tracks: point.tracks,
                startIndex: point.currentIndex,
                isShuffling: point.isShuffling,
                order: point.order,
                collection: point.collection
            )
            currentTrack = track
            currentCollection = point.collection
            currentSavedPlaylist = nil
            currentTime = max(0, point.position)
            duration = track.durationSeconds ?? 0
            isPlaying = false
            updateNowPlaying()
            // Coda loads the restored track's lyrics before
            // the player first opens (PlayerService.swift:
            // 507-510).
            Task { await lyricsStore?.load(for: track) }
        }
    }

    /// The player's settings and observers, again for each new player
    /// (1.0.104, G15): the -11819 rebuild calls this on the fresh
    /// player, so the tick, the volume rule and the AirPlay rule
    /// follow it. Yingxia `MusicPlaybackSession.configurePlayer`
    /// (`MusicPlaybackSession.swift:281-295`): volume, default rate,
    /// `allowsExternalPlayback = false` (AirPlay hands the address
    /// to a receiver that may play the FLAC itself, with static
    /// or not at all — #376), the time observer and the rate
    /// observation. Aloha has no volume or audiobook-speed setting,
    /// so those two lines have no counterpart here; the AirPlay
    /// rule and the time observer are the ported part. (The rate
    /// observation Yingxia adds has no Aloha counterpart either:
    /// Aloha reads `timeControlStatus` in the tick instead.)
    private func configurePlayer() {
        player.allowsExternalPlayback = false
        observationTokens.player = player
        installTimeObserver()
    }

    /// (Re)installs the periodic tick at the foreground /
    /// background interval (see `tickInBackground`).
    private func installTimeObserver() {
        if let old = observationTokens.timeObserver {
            player.removeTimeObserver(old)
        }
        observationTokens.timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: tickInBackground ? 2 : 0.5,
                                preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            Task { @MainActor in await self.tick(time) }
        }
    }

    private func setTickInBackground(_ background: Bool) {
        guard background != tickInBackground else { return }
        tickInBackground = background
        installTimeObserver()
    }

    /// The 0.5 s tick: position / duration display, history on
    /// first `.playing`, the next song's preparation, the server
    /// scrobble due point, the synthesized end, and the end-stall
    /// watch. Runs on the main actor; never touches `isPlaying`
    /// (the 1.0.45 lesson).
    private func tick(_ time: CMTime) async {
        // Launch-restored paused session: no item, no
        // clock — the tick must not reconcile the
        // restored position/duration back to zero
        // before Play loads the stream.
        if restoredResumePosition != nil, player.currentItem == nil { return }
        // Display trusts the known true duration, not the item
        // clock: the progressive itag-140 fallback reports
        // ~2x the real length with silence in the second half
        // (see PlaybackTimeline). Reaching the true length
        // counts as the natural end, so auto-next fires on
        // time instead of waiting out the silent pad.
        let reconciled = reconciledPlayback(
            itemCurrentTime: time.seconds,
            itemDuration: self.player.currentItem?.duration.seconds,
            trustedDuration: self.trustedDuration
        )
        // Assign only on change: `@Observable` notifies on every
        // set, equal or not, and `duration` is the same on
        // almost every tick — each needless set re-ran every
        // view reading it (seek bars, lyric columns) twice a
        // second for nothing. Same for a paused clock.
        if self.currentTime != reconciled.displayTime {
            self.currentTime = reconciled.displayTime
        }
        if self.duration != reconciled.displayDuration {
            self.duration = reconciled.displayDuration
        }
        self.listeningRecorder.sample(track: self.currentTrack, position: reconciled.displayTime, advancing: self.player.timeControlStatus == .playing)
        // (1.0.86) Real playback cancels the start watchdog:
        // the player reporting `.playing` is the sound
        // Yingxia's `statusChanged` waits for
        // (`MusicPlaybackSession.swift:1414-1419`, phase
        // `.loading` -> `.playing`, watch cancelled). This
        // only cancels a task — it does NOT set `isPlaying`
        // (the 1.0.45 lesson: the tick must not touch the
        // playing state, or NowPlayingView re-renders twice
        // a second). (1.0.104, G14/G16) The same first
        // `.playing` is where history is recorded (once per
        // track), the failure count resets and the notice
        // clears, the background grace is released, and
        // the next song's preparation is due-checked.
        if self.player.timeControlStatus == .playing {
            self.cancelStartWatch()
            self.backgroundGrace.release()
            if !self.recordedPlay, let track = self.currentTrack {
                self.recordedPlay = true
                self.consecutiveFailures = 0
                self.notice = nil
                self.recordStartedPlaying()
            }
            self.prepareNextIfDue()
            self.refillRadioIfDue()
            self.refillMixIfDue()
            // (1.0.106) Levelling follows the loudness heard so
            // far, and a crossfade may be due (Yingxia tick:
            // `sound.follow(player.currentItem)` and
            // `crossfadeIfDue()`, `MusicPlaybackSession.swift`
            // tick). Both no-op while Sound is off.
            self.sound.follow(self.player.currentItem)
            self.crossfadeIfDue()
        }
        // (1.0.45) The tick does NOT set `isPlaying` any
        // more. It used to assign
        // `timeControlStatus == .playing` here on every
        // 0.5s tick — and `NowPlayingView` reads
        // `isPlaying` in its own body (artwork scale,
        // transport glyph), so the page re-ran — and
        // re-created the "..." menu — twice a second.
        // Yingxia's tick never touches its playing
        // state (`MusicPlaybackSession.tick`,
        // `MusicPlaybackSession.swift:1325-1337`: only
        // `position` / `duration`; `isPlaying` is
        // computed from `phase`, which changes only on
        // real transitions). `isPlaying` is still set
        // on every real transition below (pause /
        // resume / play / stop / track end), so
        // play/pause UI still follows immediately.
        // Save where listening is every few seconds of
        // playback (Yingxia `MusicPlaybackSession`
        // time-callback `saveResumePoint(force: false)`,
        // :1337): without this, killing the app mid-track
        // leaves a point for the previous track.
        if self.isPlaying {
            self.saveResumePoint(force: false)
        }
        // (1.0.93) A server play is counted once the song
        // is due — half of it, or 240 s into a long one
        // (Yingxia `MusicServerScrobble`,
        // `MusicServers.swift:773-785`, 65b207d; the due
        // point itself, `MusicPlaybackSession.swift:1445-1447`).
        // Once per track (`scrobbleSubmitted`, reset when
        // a new track loads); failures are silent.
        if !self.scrobbleSubmitted, let track = self.currentTrack,
           track.catalogIDs?[.server] != nil,
           MusicServerScrobble.isDue(position: reconciled.displayTime,
                                     duration: self.trustedDuration ?? reconciled.displayDuration) {
            self.scrobbleSubmitted = true
            MusicServerLibrary.shared.scrobble(track, submission: true)
        }
        if reconciled.hasEnded, !self.hasSynthesizedEnd, self.currentTrack != nil {
            self.hasSynthesizedEnd = true
            await self.handleTrackEnded()
        }
        // End stall (#3677, #3678 — Yingxia
        // `MusicPlaybackSession.watchForStallAtEnd` /
        // `MusicQueue.isAtEnd` + `isPastEnd`): AVPlayer can
        // stop a moment before a stream's end and wait there
        // for data that never comes, or run its clock past
        // the length after a seek — the song then neither
        // ends nor goes on. A clock past the length by the
        // clock lead ends the song at once; waiting within
        // the margin of the end arms a 3 s watch
        // (`watchForStallAtEnd`, 1.0.104, G16) — the tick
        // no longer counts the wait itself. Only while the
        // player is waiting to play (a real pause reports
        // `.paused`, and buffering at the start sits far
        // from the end), and only once per track
        // (`hasSynthesizedEnd`).
        if !self.hasSynthesizedEnd, self.currentTrack != nil,
           MusicEndStall.isPastEnd(position: reconciled.displayTime, duration: reconciled.displayDuration) {
            self.hasSynthesizedEnd = true
            await self.handleTrackEnded()
        } else if !self.hasSynthesizedEnd, self.currentTrack != nil {
            let waitingAtEnd = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                && MusicEndStall.isAtEnd(position: reconciled.displayTime, duration: reconciled.displayDuration)
            if waitingAtEnd, !self.wasWaitingAtEnd {
                self.watchForStallAtEnd()
            } else if !waitingAtEnd {
                self.endStallTask?.cancel()
                self.endStallTask = nil
            }
            self.wasWaitingAtEnd = waitingAtEnd
        }
        // Heat (Jack 2026-12-19): the lock screen extrapolates
        // progress from elapsed + rate, so republishing the
        // whole info dictionary every second (IPC to the
        // system, background included) bought nothing. Only
        // the lyrics-in-Now-Playing line needs the tick, and
        // only when the line actually changes; a 30 s safety
        // refresh re-anchors elapsed after a long stall.
        // Pause / seek / track change still publish at once.
        if self.settingsStore?.settings.lyricsInNowPlaying == true,
           let lyrics = self.lyricsStore?.lyrics, lyrics.synced {
            let index = lyrics.lineIndex(at: self.currentTime + (self.lyricsStore?.timeOffset ?? 0))
            // CarPlay Scrolling (Yingxia MusicRemoteControl
            // .swift:128-165): the slice moves within the
            // line, so the tick republishes while it does.
            let scrolling = UserDefaults.standard.string(forKey: "aloha.lyricsInNowPlayingMode") == "scrolling"
                && AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }
            if index != self.lastNowPlayingLyricIndex || scrolling {
                self.lastNowPlayingLyricIndex = index
                self.updateNowPlaying()
            }
        } else if Date().timeIntervalSince(self.lastNowPlayingUpdate) >= 30 {
            self.updateNowPlaying()
        }
    }

    /// Ends the song when the player waits at its very end and no
    /// sound comes (1.0.104, G16): Yingxia
    /// `MusicPlaybackSession.watchForStallAtEnd`
    /// (`MusicPlaybackSession.swift:1558-1569`): 3 s wait within 3 s
    /// of the end. Aloha has no `phase` / `seekingTo` to guard on
    /// (stated gap): the generation, the waiting state, the
    /// at-end check and `hasSynthesizedEnd` guard instead.
    private func watchForStallAtEnd() {
        endStallTask?.cancel()
        let run = playGeneration
        endStallTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(MusicEndStall.endStallWait))
            guard let self, !Task.isCancelled, self.playGeneration == run,
                  !self.hasSynthesizedEnd, self.currentTrack != nil,
                  self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                  MusicEndStall.isAtEnd(position: self.currentTime, duration: self.duration) else { return }
            self.log("Stuck at \(self.currentTime)s of \(self.duration)s: the song ends here")
            self.hasSynthesizedEnd = true
            await self.handleTrackEnded()
        }
    }

    // MARK: - Playback entry points

    /// Start a playlist at a track index. `collection` is the
    /// album or playlist the tracks come from (Yingxia
    /// `MusicQueue.collection`, `MusicQueue.swift:11`): when set,
    /// Recently Played records the collection instead of each song.
    /// Nil for loose track lists (search results, saved playlists,
    /// history) — those record the track.
    public func play(playlist: SavedPlaylist, at index: Int, collection: MusicCollection? = nil, savedPlaylist: SavedPlaylist? = nil) {
        endContinuousMix()
        self.playlist = playlist
        detachedTrack = nil
        dropPrepared()
        // PlaybackQueue's init already positions at `index`.
        self.queue = PlaybackQueue(tracks: playlist.tracks, startIndex: index, collection: collection, savedPlaylist: savedPlaylist)
        // (1.0.64) Stage the track synchronously, in the tap's own
        // transaction (see `stageCurrentTrack`): the Continue card
        // leaving and the mini bar appearing are one view update
        // with the tap, as in Yingxia — the async Task below only
        // resolves the stream, it no longer publishes the track.
        stagedRun = stageCurrentTrack()
        launchLoad()
    }

    /// Shuffle play (1.0.42): the whole list is shuffled and a
    /// random track starts — Yingxia `MusicQueue.shuffled(tracks)`
    /// (`MusicQueue.swift:22-26`). Not "play track 0, then
    /// shuffle the rest": the first track is random too. (The
    /// mid-playback `toggleShuffle` still keeps the current track
    /// first — that one matches Yingxia and stays.)
    public func playShuffled(playlist: SavedPlaylist, collection: MusicCollection? = nil, savedPlaylist: SavedPlaylist? = nil) {
        endContinuousMix()
        self.playlist = playlist
        detachedTrack = nil
        dropPrepared()
        var order = Array(playlist.tracks.indices)
        order.shuffle()
        self.queue = PlaybackQueue(
            tracks: playlist.tracks,
            startIndex: order.first ?? 0,
            isShuffling: true,
            order: order,
            collection: collection,
            savedPlaylist: savedPlaylist)
        launchLoad()
    }

    /// Play the downloaded table from a track (1.0.77). Yingxia
    /// `MusicDownloadsView.list` (`App/MusicDownloadsView.swift:90`):
    /// `store.music.play(MusicQueue(tracks: tracks, start: index,
    /// source: Self.title))` — the whole table is the queue, so
    /// Next / Previous keep working and each song plays from its
    /// file (`playCurrent`'s local branch, Yingxia `loadCurrent`,
    /// `MusicPlaybackSession.swift:784-790`). The synthetic
    /// playlist is the collection pages' pattern
    /// (`MusicCollectionView`, `playTracks(from:)`): it only names
    /// the queue, so the resume point reads "Cached Songs"
    /// instead of a stale playlist's title.
    public func playLocalTracks(_ tracks: [PlaylistTrack], at index: Int) {
        guard !tracks.isEmpty else { return }
        endContinuousMix()
        playlist = SavedPlaylist(
            playlistId: "downloads",
            title: L.string("downloads.title"),
            sourceInput: "",
            isComplete: true,
            tracks: tracks,
            source: tracks.first?.source
        )
        detachedTrack = nil
        dropPrepared()
        self.queue = PlaybackQueue(tracks: tracks, startIndex: index)
        // (1.0.64) Stage the track synchronously, in the tap's own
        // transaction, like `play(playlist:at:)`.
        stagedRun = stageCurrentTrack()
        launchLoad()
    }

    /// Shuffle the downloaded table (1.0.77). Yingxia header
    /// (`App/MusicDownloadsView.swift:145-147`):
    /// `MusicQueue.shuffled(tracks, source: Self.title)` — the
    /// whole list shuffled, first track random too
    /// (`playShuffled`'s shape, 1.0.42).
    public func playLocalTracksShuffled(_ tracks: [PlaylistTrack]) {
        endContinuousMix()
        guard !tracks.isEmpty else { return }
        playlist = SavedPlaylist(
            playlistId: "downloads",
            title: L.string("downloads.title"),
            sourceInput: "",
            isComplete: true,
            tracks: tracks,
            source: tracks.first?.source
        )
        detachedTrack = nil
        dropPrepared()
        var order = Array(tracks.indices)
        order.shuffle()
        self.queue = PlaybackQueue(
            tracks: tracks,
            startIndex: order.first ?? 0,
            isShuffling: true,
            order: order)
        stagedRun = stageCurrentTrack()
        launchLoad()
    }

    /// Jump to a track inside the current queue.
    public func playTrack(at index: Int) {
        guard var queue else { return }
        guard queue.jump(to: index) != nil else { return }
        detachedTrack = nil
        self.queue = queue
        launchLoad()
    }

    /// Whether the current queue is exactly this track list
    /// (same id set, current track inside it) — the 沉浸
    /// album/playlist Play capsule shows Pause only then
    /// (Jack 2026-12-20); another list holding the same song
    /// does not match.
    public func isCurrentQueue(trackIDs: [String]) -> Bool {
        guard let queue, !trackIDs.isEmpty,
              queue.tracks.count == trackIDs.count,
              let currentTrack else { return false }
        let ids = Set(trackIDs)
        return ids.contains(currentTrack.videoId)
            && queue.tracks.allSatisfy { ids.contains($0.videoId) }
    }

    public func togglePlayPause() {
        // Drained mix: play retries the refill,
        // pause cancels an in-flight one (Coda
        // PlayerService.swift:693-703).
        if mixDrained, player.timeControlStatus != .playing {
            mixDrained = false
            if advanceByMixRefill() { return }
        }
        if player.timeControlStatus == .playing {
            pause()
        } else if !isResolving, stagedRun == nil {
            // While a load is staged or resolving there is
            // no item to resume yet; `resume()` would launch
            // a second load over the in-flight one (the mini
            // bar shows the loading mark instead of play
            // while resolving, but the compact capsule and
            // remote commands can still reach here — Jack
            // 2026-12-24: tapping the mini bar while a song
            // was loading crashed). The staged half was
            // missing: between `play()` staging the run and
            // `playCurrent` consuming it, `isResolving` is
            // still false, so a tap in that window launched
            // the second load this guard exists to refuse.
            resume()
        }
    }

    private func pause() {
        if mixTask != nil {
            mixTask?.cancel(); mixTask = nil
            isRefillingMix = false
            if mixSource != nil { mixDrained = true }
        }
        // (1.0.106) A fading-out tail ends now, faded away
        // within 80 ms rather than cut (Yingxia `pause`,
        // `MusicPlaybackSession.swift:694-701`).
        endTail(quick: true)
        player.pause()
        isPlaying = false
        // (1.0.86) A user pause inside the start window must not
        // count as a failure: the watchdog is cancelled outright,
        // and its fire condition also requires `isPlaying`.
        cancelStartWatch()
        // (1.0.104, G16) A pause releases the background grace:
        // nothing is resolving or loading while paused.
        backgroundGrace.release()
        recordHistoryPosition()
        saveResumePoint(force: true)
        // Listening report: log heard seconds now, not only
        // every 30 s / on track change (Coda
        // checkpointPlayback, PlayerService.swift:3011) —
        // otherwise pausing then opening the report (or the
        // app being killed) loses the last partial chunk.
        listeningRecorder.checkpoint()
        updateNowPlaying()
    }

    private func resume() {
        configureAudioSession()
        if player.currentItem != nil {
            player.play()
            isPlaying = true
        } else {
            // No item: a launch-restored session (or a
            // give-up retry) re-resolves from here, at
            // the restored breakpoint when there is one
            // (Coda PlayerService.swift:708-710
            // `startPlaying(track, resumeAt: progress)`).
            let position = restoredResumePosition
            restoredResumePosition = nil
            launchLoad(resumePosition: position)
        }
        updateNowPlaying()
    }


    // MARK: - Similar Songs & instrumental (Yingxia, Jack 2026-12-24)

    /// Starts a queue from `seed` that keeps filling with songs like
    /// it (Yingxia `startRadio`, `MusicPlaybackSession.swift:739-754`):
    /// the seed playing now plays on, radio songs after it.
    public func startRadio(from seed: PlaylistTrack) {
        endContinuousMix()
        if let current = currentTrack, current.videoId == seed.videoId, isPlaying || queue != nil {
            dropPrepared(); dropIncoming()
            playlist = SavedPlaylist(playlistId: "similar", title: L.string("nowplaying.similar.title"),
                                     sourceInput: "", isComplete: true, tracks: [current], source: current.source)
            queue = PlaybackQueue(tracks: [current], startIndex: 0)
        } else {
            play(playlist: SavedPlaylist(playlistId: "similar", title: L.string("nowplaying.similar.title"),
                                         sourceInput: "", isComplete: true, tracks: [seed], source: seed.source), at: 0)
        }
        radioSeed = seed
        flash(L.string("nowplaying.similar.finding"))
        refillRadioIfDue()
    }

    private func endRadio() {
        radioTask?.cancel(); radioTask = nil; radioSeed = nil
    }

    /// Finds the radio's next songs once few are left after the one
    /// playing (Yingxia `refillRadioIfDue`, `:763-785`). Recent-history
    /// avoidance is Yingxia's; Aloha's history store is async, so the
    /// queue itself is the avoiding set here (stated gap).
    private func refillRadioIfDue() {
        guard let seed = radioSeed, radioTask == nil, let queue,
              queue.tracks.count - queue.currentIndex - 1 < MusicRadio.lowWater else { return }
        let seeds = [queue.currentTrack, seed].compactMap { $0 }
        let avoiding = queue.tracks
        let radio = MusicRadio()
        radioTask = Task { [weak self] in
            let found = await radio.more(seeds: seeds, avoiding: avoiding)
            guard let self, !Task.isCancelled, self.radioSeed?.videoId == seed.videoId else { return }
            self.radioTask = nil
            guard !found.isEmpty else {
                self.endRadio()
                self.flash(L.string("nowplaying.similar.none"))
                return
            }
            self.enqueue(tracks: found)
            self.refillRadioIfDue()
        }
    }

    // MARK: - Continuous-mix refill (batchOC)

    /// The recommend big card hands its source over
    /// after the first batch is queued (Coda
    /// startFM / playQishuiScene state,
    /// PlayerService.swift:1403-1427, :642-668).
    /// Aloha keeps its queue form (previous /
    /// shuffle / repeat stay -- stated deviation
    /// from Coda's FM stream); only refill is new.
    func beginContinuousMix(_ source: AlohaContinuousMixSource) {
        mixTask?.cancel(); mixTask = nil
        mixSource = source
        mixDrained = false
        mixPrefetchLatchTail = nil
        isRefillingMix = false
        endRadio()
    }

    private func endContinuousMix() {
        mixTask?.cancel(); mixTask = nil
        mixSource = nil
        mixDrained = false
        mixPrefetchLatchTail = nil
        isRefillingMix = false
    }

    /// Next is reachable past the queue end while
    /// a mix session can refill (Coda advance plan
    /// FM / qishuiFeed.hasMore,
    /// PlaybackQueuePlan.swift:219-233).
    public var canAdvanceToNext: Bool {
        if queue?.hasNext == true { return true }
        guard let mixSource else { return false }
        return mixSource.hasMore
    }

    private var mixAtQueueEnd: Bool {
        mixSource != nil && upNextTracks.isEmpty
    }

    /// FM prefetch (Coda fmAdvance :1457-1467),
    /// stall-gated (batchOC supplement): Coda
    /// fetches as soon as the last song starts,
    /// which is the early shape NH removed for
    /// the next-song resolve -- a plugin batch
    /// racing the head buffer brought the stall
    /// back. Aloha fetches only inside the lead
    /// window with a stable buffer, at utility
    /// priority; the advance fallback still
    /// refills at the end whatever the buffer.
    /// Failure latches
    /// on this queue tail so the tick does not
    /// hammer the plugin -- the advance fallback
    /// below retries properly. Scenes never
    /// prefetch (Coda loads only past the end).
    private func refillMixIfDue() {
        guard let source = mixSource, source.kind == .fm,
              mixTask == nil, !mixDrained, let queue,
              upNextTracks.isEmpty,
              mixPrefetchLatchTail != queue.tracks.count,
              MusicPreparedSelection.isDue(
                position: currentTime, duration: duration),
              playbackBufferStable
        else { return }
        if let currentID = currentTrack?.videoId {
            stallGateLog("mix-refill", trackID: currentID,
                         phase: "release")
        }
        let tail = queue.tracks.count
        let currentID = currentTrack?.videoId
        mixTask = Task(priority: .utility) { [weak self] in
            let songs = try? await source.nextBatch(
                queueTracks: queue.tracks)
            guard let self, !Task.isCancelled,
                  self.mixSource === source else { return }
            self.mixTask = nil
            guard self.currentTrack?.videoId == currentID,
                  let songs, self.appendMixSongs(songs) > 0
            else {
                self.mixPrefetchLatchTail = tail
                return
            }
        }
    }

    /// Append a refill batch order-kept, deduped
    /// against the whole queue (a repeated
    /// videoId would break jump/remove firstIndex
    /// assumptions -- stated deviation from
    /// Coda's no-dedupe). New songs are
    /// remembered before queueing so plugin data
    /// survives resolution.
    @discardableResult
    private func appendMixSongs(_ songs: [AlohaPluginSong]) -> Int {
        guard var queue else { return 0 }
        let hadNext = !upNextTracks.isEmpty
        let known = Set(queue.tracks.map(\.videoId))
        let fresh = songs.filter {
            !known.contains($0.playlistTrack.videoId)
        }
        guard !fresh.isEmpty else { return 0 }
        AlohaPluginSongRegistry.shared.remember(fresh)
        let added = queue.appendTracks(fresh.map(\.playlistTrack))
        self.queue = queue
        if !hadNext { dropPrepared() }
        return added
    }

    /// Advance past the queue end by refilling
    /// (Coda fmAdvance fallback :1448-1456, three
    /// tries a second apart; loadMoreQishui
    /// :1508-1528, single try, pause while
    /// loading). Returns true when it took over
    /// the advance; false leaves the caller's
    /// end-of-queue behaviour. Repeat-all does
    /// not wrap a mix queue (Coda :232).
    @discardableResult
    private func advanceByMixRefill() -> Bool {
        guard let source = mixSource, mixAtQueueEnd,
              source.hasMore else { return false }
        if mixTask != nil { return true }
        if let track = currentTrack {
            source.recordPlayed(track: track,
                                position: currentTime)
        }
        let currentID = currentTrack?.videoId
        isRefillingMix = true
        mixTask = Task { [weak self] in
            var added = 0
            var failure: Error?
            let attempts = source.kind == .fm ? 3 : 1
            for attempt in 0..<attempts {
                if attempt > 0 {
                    try? await Task.sleep(
                        nanoseconds: 1_000_000_000)
                }
                guard let self, !Task.isCancelled,
                      self.mixSource === source else { return }
                do {
                    let songs = try await source.nextBatch(
                        queueTracks: self.queue?.tracks ?? [])
                    guard self.mixSource === source,
                          self.currentTrack?.videoId == currentID
                    else { return }
                    added = self.appendMixSongs(songs)
                    if added > 0 { break }
                    failure = nil
                } catch {
                    failure = error
                }
            }
            guard let self, !Task.isCancelled,
                  self.mixSource === source else { return }
            self.mixTask = nil
            self.isRefillingMix = false
            if added > 0 {
                self.mixDrained = false
                self.mixPrefetchLatchTail = nil
                guard var queue = self.queue,
                      queue.next() != nil else { return }
                self.queue = queue
                self.launchLoad()
                return
            }
            self.mixDrained = true
            self.player.pause()
            self.isPlaying = false
            if let failure {
                self.flash(failure.localizedDescription)
            } else if source.kind == .fm {
                self.flash(L.string("coda.mixRefillFailed"))
            } else {
                self.flash(L.string("coda.sceneNoMore"))
            }
            self.saveResumePoint(force: true)
            self.updateNowPlaying()
        }
        return true
    }

    /// Looks for a song's instrumental version and plays it (Yingxia
    /// `MusicInstrumentalSearch.start`, `MusicRadioViews.swift:47-58`):
    /// at once when one fits, the listener's pick when several do.
    public func findInstrumental(for track: PlaylistTrack) {
        flash(L.string("nowplaying.instrumental.finding"))
        Task { [weak self] in
            let found = await MusicInstrumentalFinder.shared.versions(of: track)
            guard let self else { return }
            switch found.count {
            case 0: flash(L.string("nowplaying.instrumental.none"))
            case 1: playNow(found[0])
            default: instrumentalChoice = (original: track, versions: found)
            }
        }
    }

    /// Plays `track` now, the rest of the queue still after it
    /// (Yingxia `playNow`, `MusicPlaybackSession.swift:816-820`).
    public func playNow(_ track: PlaylistTrack) {
        endRadio()
        guard queue?.currentTrack != nil else {
            play(playlist: SavedPlaylist(playlistId: "instrumental", title: track.title,
                                         sourceInput: "", isComplete: true, tracks: [track], source: track.source), at: 0)
            return
        }
        playNext(track: track)
        nextTrack()
    }

    public func nextTrack() {
        // Detached track (removed upstream by a background sync):
        // finish it, then continue with the fresh queue from its start.
        if detachedTrack != nil {
            detachedTrack = nil
            launchLoad()
            return
        }
        if let mixSource, let track = currentTrack {
            mixSource.recordPlayed(track: track,
                                   position: currentTime)
        }
        // Continuous mix: past the end refills
        // instead of wrapping / stopping (batchOC).
        if mixAtQueueEnd, advanceByMixRefill() { return }
        guard var queue else { return }
        guard queue.next() != nil else {
            // Nowhere to move to (the end, with repeat off or
            // Repeat One at the last track): nothing happens —
            // Yingxia's `advance` just returns there
            // (`MusicPlaybackSession.swift:522-524`). The Next
            // button is disabled in this state anyway
            // (`hasNext`), so this only answers a stray remote
            // command; ending the queue is `handleTrackEnded`'s
            // job, not Next's.
            self.queue = queue
            return
        }
        self.queue = queue
        launchLoad()
    }

    public func previousTrack() {
        // Detached track: "previous" just restarts it.
        if detachedTrack != nil {
            seek(to: 0)
            return
        }
        guard var queue else { return }
        // Yingxia Previous Always Goes to Previous Song
        // (MusicPlayerViews.swift:1312-1319): on, Previous
        // goes to the song before however far into this
        // one; off, within the first 3 seconds it restarts
        // the track, past them it restarts too.
        if currentTime > 3,
           !UserDefaults.standard.bool(forKey: "aloha.musicPreviousAlwaysTrack") {
            seek(to: 0)
            return
        }
        guard queue.previous() != nil else { return }
        self.queue = queue
        launchLoad()
    }

    public func toggleShuffle() {
        guard var queue else { return }
        queue.toggleShuffle()
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    public func cycleRepeatMode() {
        guard var queue else { return }
        queue.cycleRepeatMode()
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    /// Set the repeat mode directly (1.0.9): PlaybackQueue only
    /// exposes cycling, so cycle until it matches (at most two
    /// steps) instead of touching the core type.
    public func setRepeatMode(_ mode: RepeatMode) {
        guard var queue else { return }
        while queue.repeatMode != mode { queue.cycleRepeatMode() }
        self.queue = queue
    }

    /// Tracks still to play, in play order, with their playlist
    /// index (1.0.9): the Up Next panel and the turntable rack.
    public var upNextTracks: [(index: Int, track: PlaylistTrack)] {
        guard let queue else { return [] }
        let position = queue.order.firstIndex(of: queue.currentIndex) ?? 0
        return queue.order.dropFirst(position + 1).map { (index: $0, track: queue.tracks[$0]) }
    }

    /// Remove a track from the queue (1.0.9, Up Next long-press).
    /// Removing the current track advances first; the queue is
    /// rebuilt through `replaceTracks` (the core type has no
    /// remove), keeping shuffle / repeat settings. Removing the
    /// last track stops playback.
    public func removeFromQueue(trackIndex: Int) {
        guard let queue, queue.tracks.indices.contains(trackIndex) else { return }
        let removedVideoId = queue.tracks[trackIndex].videoId
        if trackIndex == queue.currentIndex { nextTrack() }
        guard var updated = self.queue else { return }
        var tracks = updated.tracks
        guard let idx = tracks.firstIndex(where: { $0.videoId == removedVideoId }) else { return }
        tracks.remove(at: idx)
        if tracks.isEmpty {
            stop()
            return
        }
        _ = updated.replaceTracks(tracks)
        self.queue = updated
        dropPrepared()
        dropIncoming()
    }

    /// Move upcoming tracks (Coda queue drag reorder,
    /// IOSPlaybackQueueView.swift:34-40): offsets/destination
    /// relative to `upNextTracks`. False when the queue refused
    /// (stale rows), so the panel can reconcile instead.
    @discardableResult
    public func moveUpNext(fromOffsets offsets: IndexSet, toOffset destination: Int) -> Bool {
        guard var queue, queue.moveUpcoming(fromOffsets: offsets,
                                            toOffset: destination) else { return false }
        self.queue = queue
        dropPrepared()
        dropIncoming()
        return true
    }

    /// Remove one upcoming track by playlist index (Coda queue
    /// context menu, IOSPlaybackQueueView.swift:110-116),
    /// preserving the remaining play order.
    public func removeUpNext(trackIndex: Int) {
        guard var queue, queue.removeUpcoming(trackIndex: trackIndex) else { return }
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    /// Insert a track right after the current one (1.0.9,
    /// search long-press "Play Next"). The insert is in the
    /// canonical track list, so with shuffle off it is exactly
    /// next; with shuffle on, the rebuilt order keeps the
    /// current track first and the inserted one near the front.
    public func playNext(track: PlaylistTrack) {
        guard var queue else { return }
        var tracks = queue.tracks
        if let dup = tracks.firstIndex(where: { $0.videoId == track.videoId }) {
            tracks.remove(at: dup)
        }
        let at = min(queue.currentIndex + 1, tracks.count)
        tracks.insert(track, at: at)
        _ = queue.replaceTracks(tracks)
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    /// Play several tracks next, in their order (1.0.93, the picker's "Play Next" —
    /// Yingxia `MusicPickerActions` plays the picked songs with `store.music.playNext(picked)`).
    /// The batch goes in right after the current track, in order; tracks already in the queue
    /// are not duplicated (the `enqueue(tracks:)` rule, 1.0.40).
    public func playNext(tracks newTracks: [PlaylistTrack]) {
        guard var queue else { return }
        var tracks = queue.tracks
        let fresh = newTracks.filter { track in
            !tracks.contains(where: { $0.videoId == track.videoId })
        }
        guard !fresh.isEmpty else { return }
        let at = min(queue.currentIndex + 1, tracks.count)
        tracks.insert(contentsOf: fresh, at: at)
        _ = queue.replaceTracks(tracks)
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    /// Append a track to the end of the queue (1.0.9, search
    /// long-press "Add to Up Next"). A track already in the
    /// queue is not duplicated.
    public func enqueue(track: PlaylistTrack) {
        guard var queue else { return }
        guard !queue.tracks.contains(where: { $0.videoId == track.videoId }) else { return }
        var tracks = queue.tracks
        tracks.append(track)
        _ = queue.replaceTracks(tracks)
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    /// Append tracks to the end of the queue (1.0.40, liked-songs
    /// "Add to Up Next" — Yingxia `MusicLikedView.header` adds the
    /// shown list with `store.music.addToUpNext(tracks)`). Tracks
    /// already in the queue are not duplicated.
    public func enqueue(tracks newTracks: [PlaylistTrack]) {
        guard var queue else { return }
        var tracks = queue.tracks
        for track in newTracks where !tracks.contains(where: { $0.videoId == track.videoId }) {
            tracks.append(track)
        }
        _ = queue.replaceTracks(tracks)
        self.queue = queue
        dropPrepared()
        dropIncoming()
    }

    /// Retry the current track (1.0.9): the transport's retry
    /// button when a track failed to resolve.
    public func retryCurrentTrack() {
        guard currentTrack != nil else { return }
        consecutiveFailures = 0
        errorKey = nil
        launchLoad()
    }

    public func seek(to seconds: Double) {
        guard player.currentItem != nil else {
            // Restored paused, nothing loaded yet: the
            // seek moves the breakpoint Play will start
            // from (Coda's `progress` is the same value
            // its seek writes, PlayerService.swift:710).
            if restoredResumePosition != nil {
                restoredResumePosition = seconds
                currentTime = seconds
                updateNowPlaying()
            }
            return
        }
        listeningRecorder.discontinuity()
        if mixSource?.kind == .scene, mixTask != nil {
            mixTask?.cancel(); mixTask = nil
            isRefillingMix = false
            mixDrained = false
        }
        // (1.0.106) Yingxia `seek` ends the tail
        // (`MusicPlaybackSession.swift:703-706`); the incoming
        // crossfade song was timed for the old position, so it
        // goes too and is remade if the new position is due.
        endTail(quick: true)
        dropIncoming()
        // Coda seek mutes until playing again
        // (`AudioPlaybackDeck.swift:160-168,219-230`).
        if let item = player.currentItem { muteUntilSettled(item: item) }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentTime = seconds
        updateNowPlaying()
    }

    public func stop() {
        restoredResumePosition = nil
        endRadio()
        endContinuousMix()
        listeningRecorder.finish()
        recordHistoryPosition()
        saveResumePoint(force: true)
        // (1.0.58) Invalidate any in-flight load: a track still
        // resolving when the listener hits Stop must not start
        // playing once its stream arrives (Jack 2026-12-09 03:14 HST:
        // the song played with no mini bar). Yingxia
        // `MusicPlaybackSession.stop()`
        // (`MusicPlaybackSession.swift:724-726`) rotates its
        // `generation` the same way; `playCurrent` checks it after
        // every await. The resolving spinner ends here too, so the
        // stale load's `defer` (guarded on the same generation)
        // cannot leave it stuck on — or clear a newer load's.
        playGeneration += 1
        loadTask?.cancel()
        loadTask = nil
        isResolving = false
        cancelStartWatch()
        itemStatusObservation = nil
        endStallTask?.cancel()
        endStallTask = nil
        wasWaitingAtEnd = false
        backgroundGrace.release()
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerRemaining = nil
        sleepTimerMinutes = nil
        sleepTimerDeadline = nil
        sleepEndsWithItem = false
        // (1.0.106) Yingxia `stop`: tear the item down (the
        // sound tap finishes, keeping a nearly-heard measure)
        // and drop the incoming crossfade song
        // (`MusicPlaybackSession.swift:724-731`).
        endTail(quick: true)
        dropIncoming()
        sound.finish(player.currentItem)
        player.pause()
        player.replaceCurrentItem(with: nil)
        pruneSongCacheHandles()
        isPlaying = false
        currentTrack = nil
        currentTime = 0
        duration = 0
        videoErrorKey = nil
        videoPresented = false
        videoOpenGeneration += 1
        nowPlayingPresented = false
        detachedTrack = nil
        resolvedMedia = nil
        resolvedChannelLabel = nil
        trustedDuration = nil
        currentProbe = nil
        currentResolvedStream = nil
        currentResolved = nil
        // Yingxia clears attempts at load start
        // (`MusicPlaybackSession.swift:817`); the sourced
        // start below refills them from the selection.
        channelAttempts = []
        currentDegraded = false
        qualityTask?.cancel()
        qualityTask = nil
        notice = nil
        mvMedia = nil
        foundMusicVideoTrackId = nil
        foundMusicVideoMedia = nil
        audioItemBeforeVideo = nil
        dropPrepared()
        clearNowPlaying()
    }

    /// Give up on the current track after repeated resolution
    /// failures — WITHOUT clearing it (Jack 2026-12-08 10:11 HST:
    /// a tapped search song showed the mini bar, never played,
    /// and the bar vanished with no explanation). `stop()` used
    /// to run here: it nils `currentTrack`, which hides the mini
    /// bar, closes Now Playing, and makes the transport retry
    /// (which guards on `currentTrack != nil`) unreachable — so
    /// the failure was invisible and unrecoverable. This keeps
    /// the audio stopped and the error (`errorKey`, set by the
    /// caller to the failure's own localization key) on screen:
    /// the bar stays, Now Playing stays open on the error, and
    /// the retry button can try the same track again.
    private func giveUpOnCurrentTrack() {
        restoredResumePosition = nil
        recordHistoryPosition()
        saveResumePoint(force: true)
        cancelStartWatch()
        itemStatusObservation = nil
        endStallTask?.cancel()
        endStallTask = nil
        wasWaitingAtEnd = false
        backgroundGrace.release()
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerRemaining = nil
        sleepTimerMinutes = nil
        sleepTimerDeadline = nil
        endTail(quick: true)
        dropIncoming()
        sound.finish(player.currentItem)
        player.pause()
        player.replaceCurrentItem(with: nil)
        pruneSongCacheHandles()
        isPlaying = false
        currentTime = 0
        duration = 0
        videoErrorKey = nil
        videoPresented = false
        videoOpenGeneration += 1
        detachedTrack = nil
        resolvedMedia = nil
        resolvedChannelLabel = nil
        trustedDuration = nil
        currentProbe = nil
        currentResolvedStream = nil
        currentResolved = nil
        currentDegraded = false
        qualityTask?.cancel()
        qualityTask = nil
        notice = nil
        mvMedia = nil
        foundMusicVideoTrackId = nil
        foundMusicVideoMedia = nil
        audioItemBeforeVideo = nil
        dropPrepared()
        clearNowPlaying()
        // currentTrack, errorKey and nowPlayingPresented stay:
        // the failure stays visible with its retry.
    }

    /// Count one play failure and either give up on the track
    /// (three in a row — the 1.0.32 rule: the failed track stays
    /// on screen with its error and the retry, instead of being
    /// cleared) or advance to the next track after a 1.5 s pause.
    /// Shared by the resolve-failure catches in `playCurrent`
    /// and by `handleItemFailed`, so a dead item follows exactly
    /// the same path as a failed resolve. `run` is the load
    /// generation that failed (1.0.58): a newer load or a stop
    /// in the meantime abandons the count and the advance.
    /// `stopAtOnce` is the no-channels case (Yingxia
    /// `MusicQueue.skipsAfterFailure`, `MusicQueue.swift:95-98`):
    /// no channel exists and nothing was even asked, so there is
    /// nothing to advance to — give up at once without counting.
    /// (1.0.103: threshold 2 → 3, delay 1 s → 1.5 s, per Yingxia
    /// `MusicQueue.failuresBeforeStopping` / `songFailed`.)
    private func notePlayFailure(run: Int, stopAtOnce: Bool = false) async {
        guard playGeneration == run else { return }
        if stopAtOnce {
            giveUpOnCurrentTrack()
            return
        }
        consecutiveFailures += 1
        if consecutiveFailures >= 3 {
            log("Three consecutive play failures - stopping auto-advance")
            giveUpOnCurrentTrack()
        } else {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard playGeneration == run else { return }
            nextTrack()
        }
    }

    /// A notice that only confirms a tap: shown for a few seconds,
    /// not until the next song (Yingxia
    /// `MusicPlaybackSession.flash`,
    /// `MusicPlaybackSession.swift:609-616`).
    private func flash(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if notice == text { notice = nil }
        }
    }

    /// (1.0.85) The current item failed to play: the address a
    /// route resolved cannot be played (dead link, unsupported
    /// container, expired address the prober passed through).
    /// This is a resolve failure in everything but timing — the
    /// stream was trusted, the item was mounted, `isPlaying` was
    /// set — so it goes through the same path: show the
    /// no-resource error, count the failure, and either advance
    /// or give up. The `isPlaying` guard keeps a paused dead
    /// item from auto-advancing: pausing does not move the
    /// generation, so without it a failure surfacing after a
    /// manual pause would still jump to the next track.
    /// (1.0.86) Now delegates to `handleDeadItem`, so a failed
    /// item first gets the one automatic re-resolve before the
    /// error/advance path runs.
    private func handleItemFailed() async {
        guard isPlaying else { return }
        await handleDeadItem(run: playGeneration)
    }

    /// Cancel the start watchdog without firing it (1.0.86).
    private func cancelStartWatch() {
        startWatch?.cancel()
        startWatch = nil
    }

    /// Arm the start watchdog for this run (1.0.86) — Yingxia
    /// `MusicPlaybackSession.setItem`
    /// (`MusicPlaybackSession.swift:911-916`, baseline 36053c0):
    /// after the item is set, 10 seconds (`startWindow`, :174)
    /// with no sound counts as a play failure ("no sound within
    /// 10 s"). The decision itself is `PlaybackStartWatch`: the
    /// player must still be waiting (not `.playing`, not
    /// `.paused`) and the item clock must not have moved 1 s from
    /// where it was armed. A user pause cancels the watch
    /// outright (see `pause()`), so a pause inside the window
    /// can never fire it; a `.waitingToPlayAtSpecifiedRate`
    /// state keeps it alive, per Yingxia `statusChanged`
    /// (:1414-1419, waiting sends the phase back to `.loading`).
    private func armStartWatch(run: Int) {
        cancelStartWatch()
        let armedAt = Date()
        let itemTime = player.currentItem?.currentTime().seconds ?? 0
        let watch = PlaybackStartWatch(armedItemTime: itemTime)
        startWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PlaybackStartWatch.defaultWindowSeconds))
            guard let self, !Task.isCancelled else { return }
            guard self.playGeneration == run, self.isPlaying else { return }
            let state: PlaybackStartWatch.StartState
            switch self.player.timeControlStatus {
            case .playing: state = .playing
            case .paused: state = .paused
            case .waitingToPlayAtSpecifiedRate: state = .waiting
            @unknown default: state = .waiting
            }
            let now = self.player.currentItem?.currentTime().seconds ?? 0
            guard watch.isStalled(
                state: state, itemTime: now,
                elapsedSeconds: Date().timeIntervalSince(armedAt)
            ) else { return }
            self.log("Start watchdog: no sound within 10 s for \(self.currentTrack?.videoId ?? "?")")
            await self.handleStartStall(run: run)
        }
    }

    /// Watch this item's `status` (1.0.86) — Yingxia
    /// `MusicPlaybackSession.setItem`
    /// (`MusicPlaybackSession.swift:884-896`, baseline 36053c0):
    /// `item.observe(\.status)` fails the track on `.failed`.
    /// A stalled item (status `.unknown` or `.readyToPlay`, empty
    /// buffer, `timeControlStatus` stuck waiting) never posts the
    /// 1.0.85 end-time notification, so without this KVO it sat
    /// on screen faking "playing" forever. The observation is
    /// replaced with every new item (see `itemStatusObservation`),
    /// and the handler checks the item is still the current one
    /// and the run is still live, so a late failure from an old
    /// item never touches a newer track.
    private func observeItemStatus(_ item: AVPlayerItem, run: Int) {
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      item == self.player.currentItem,
                      self.playGeneration == run,
                      self.isPlaying else { return }
                let code = (item.error as NSError?)?.code
                if code == Self.mediaServicesWereReset {
                    // -11819: the system's media services restarted
                    // and the player itself is dead — Yingxia
                    // rebuilds the player (`replacePlayer`,
                    // `MusicPlaybackSession.swift:1029-1050`) and
                    // sets the song again where it was, paused if
                    // it was; not again within a minute, and when
                    // the services fail again that soon it stops on
                    // the song instead (`mediaServicesStillDown`,
                    // `:1052-1060`). Ported here (1.0.104, G15):
                    // the player is a `var` now, and
                    // `configurePlayer` re-wires the time observer
                    // onto the fresh one; the end / failure /
                    // interruption observers watch `object: nil`
                    // and the remote commands target the shared
                    // command center, so neither is player-bound.
                    self.log("Item failed: media services were reset (-11819); rebuilding the player")
                    if self.replacePlayer(run: run) { return }
                    await self.mediaServicesStillDown(run: run)
                    return
                }
                self.log("Item failed: status .failed (\(code.map(String.init) ?? "-"))")
                await self.handleDeadItem(run: run)
            }
        }
    }

    /// The system's media services restarted (-11819): the player
    /// is dead, and every song set on it fails at once, on every
    /// channel and even from a download, until the app is quit.
    /// Makes a new player and sets the song again where it was,
    /// paused if it was. Not again within a minute, so a player
    /// that fails the same way at once takes the usual way of a
    /// failure. Yingxia `MusicPlaybackSession.replacePlayer`
    /// (`MusicPlaybackSession.swift:1029-1050`). Returns false
    /// when the minute is not up yet (the caller then stops on
    /// the song instead).
    private func replacePlayer(run: Int) -> Bool {
        guard playerReplacedAt.map({ Date().timeIntervalSince($0) > 60 }) ?? true else { return false }
        playerReplacedAt = Date()
        let at = currentTime > 1 ? currentTime : 0
        let paused = player.timeControlStatus == .paused
        log("Media services were reset: new player at \(at)s")
        cancelStartWatch()
        // The old player's time observer dies with it: remove it
        // before the swap, exactly as Yingxia does, so the tokens
        // holder never points a stale observer at the new player.
        if let timeObserver = observationTokens.timeObserver, let oldPlayer = observationTokens.player {
            oldPlayer.removeTimeObserver(timeObserver)
        }
        observationTokens.timeObserver = nil
        itemStatusObservation = nil
        // (1.0.106) Yingxia `replacePlayer` tears the item down
        // and drops the incoming song before the swap
        // (`MusicPlaybackSession.swift:1036-1042`).
        endTail(quick: true)
        dropIncoming()
        sound.finish(player.currentItem)
        player.pause()
        player.replaceCurrentItem(with: nil)
        pruneSongCacheHandles()
        player = AVPlayer()
        configurePlayer()
        let resumeAt = at >= 1 ? at : nil
        if let resolved = currentResolved {
            // The same channel stream, on the new player, at the
            // same second.
            switchStream(to: resolved, at: resumeAt, run: run)
        } else if let media = resolvedMedia, let track = currentTrack {
            // The same YouTube audio, on the new player, at the
            // same second.
            let item = songCacheItem(
                url: media.audio.url, isHLS: media.audio.isHLS,
                track: track, requestedQuality: "standard",
                servedQuality: nil, source: "youtube")
                ?? AVPlayerItem(url: media.audio.url)
            observeItemStatus(item, run: run)
            let deferred = attachSound(to: item, track: track,
                                       duration: media.trueDurationSeconds ?? track.durationSeconds,
                                       url: media.audio.url, run: run)
            player.replaceCurrentItem(with: item)
            pruneSongCacheHandles()
            trustedDuration = media.trueDurationSeconds ?? track.durationSeconds
            currentTime = resumeAt ?? 0
            duration = trustedDuration ?? 0
            if !deferred { player.play() }
            armStartWatch(run: run)
            isPlaying = true
            if let resumeAt { player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600)) }
            updateNowPlaying()
        } else if let track = currentTrack, let selection = localSelection(for: track) {
            // A cached file, on the new player, at the same second.
            startLocalFile(selection: selection, track: track, resumePosition: resumeAt, run: run)
        } else if currentTrack != nil {
            // An own track: no stream is kept, so load it again at
            // the same second.
            launchLoad(resumePosition: resumeAt)
        } else { return true }
        if paused {
            player.pause()
            isPlaying = false
        }
        return true
    }

    /// The media services failed again within a minute of the new
    /// player: every channel and every song fails the same way at
    /// once while they are down, so trying the other channels and
    /// then the next songs only skips through the queue. Stop on
    /// this song instead; playing it again tries again, with a new
    /// player once the minute is up. Yingxia
    /// `MusicPlaybackSession.mediaServicesStillDown`
    /// (`MusicPlaybackSession.swift:1052-1060`).
    private func mediaServicesStillDown(run: Int) async {
        guard playGeneration == run else { return }
        log("Media services still reset: stopped on the song")
        cancelStartWatch()
        errorKey = "play.mediaServicesStopped"
        giveUpOnCurrentTrack()
    }

    /// The start watchdog fired (1.0.86): the item never sounded
    /// within 10 s. Same dead-item path as a failed status.
    private func handleStartStall(run: Int) async {
        await handleDeadItem(run: run)
    }

    /// A set item turned out dead — status `.failed` (the KVO
    /// above), the start watchdog (no sound within 10 s), or the
    /// existing FailedToPlayToEndTime observer (1.0.85).
    /// (1.0.104, G11) Yingxia `MusicPlaybackSession.playbackFailed`
    /// (`MusicPlaybackSession.swift:1355-1396`): refresh the same
    /// channel once (its address may have expired), then switch to
    /// a channel not tried yet, with at most two resolutions per
    /// recovery; then stop and offer Retry. A refreshed stream
    /// resumes at the same second when it is the same recording
    /// (`MusicRecovery.canContinue`); another version must not
    /// take over at the same second — the song fails with
    /// "different version, choose a channel" instead. A dead
    /// YouTube / own / local item has no channel to recover
    /// through, so it fails straight through `notePlayFailure`.
    /// A failed refresh advances the machine the same way
    /// (`playbackFailedAgain`, `:1400-1405`).
    /// The real reason a mounted item died, as a literal
    /// error line: mount kind, the item error, and the last
    /// HTTP status AVPlayer logged (a signed video-CDN
    /// address is IP-bound; a 403 here is that, not "这个
    /// 渠道没有这首歌的音频" -- Jack 2026-12-20).
    private func deadItemDiagnostic() -> String {
        var parts = ["播放失败"]
        if let currentMountLabel { parts.append(currentMountLabel) }
        if let media = resolvedMedia, let diagnostic = media.diagnostic {
            parts.append(diagnostic)
        }
        if let item = player.currentItem {
            if let event = item.errorLog()?.events.last, event.errorStatusCode != 0 {
                parts.append("HTTP \(event.errorStatusCode)")
            }
            if let error = item.error as NSError? {
                parts.append("\(error.domain) \(error.code)")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func handleDeadItem(run: Int) async {
        guard playGeneration == run, isPlaying, let track = currentTrack else { return }
        guard let resolved = currentResolved, let failed = resolved.candidate.musicCandidate else {
            // A dead YouTube item: retry once on the other
            // address form, mounted plain -- no song-cache
            // tee, whose HLS loopback proxy is one more thing
            // that can kill a signed address. HLS rendition
            // dead -> progressive file; progressive dead ->
            // HLS master. Only then fail, with the real
            // reason on screen.
            if let media = resolvedMedia, !deadItemRetriedAlternate {
                deadItemRetriedAlternate = true
                let alternate: (url: URL, label: String)?
                if media.audio.isHLS, let progressive = media.progressiveAudioURL {
                    alternate = (progressive, "YouTube progressive")
                } else if !media.audio.isHLS, let master = media.hlsMasterURL {
                    alternate = (master, "YouTube HLS")
                } else { alternate = nil }
                if let alternate {
                    log("Dead YouTube item; retrying \(alternate.label) plain")
                    currentMountLabel = alternate.label
                    currentPlaybackURL = alternate.url
                    currentPlaybackHeaders = [:]
                    let item = AVPlayerItem(url: alternate.url)
                    observeItemStatus(item, run: run)
                    let deferred = attachSound(
                        to: item, track: track,
                        duration: media.trueDurationSeconds ?? track.durationSeconds,
                        url: alternate.url, run: run)
                    player.replaceCurrentItem(with: item)
                    pruneSongCacheHandles()
                    currentTime = 0
                    if !deferred { player.play() }
                    armStartWatch(run: run)
                    isPlaying = true
                    updateNowPlaying()
                    return
                }
            }
            // Both direct address forms dead (or no alternate
            // form): title matching is the fallback, kept --
            // direct first does not remove matching (Jack
            // 2026-12-20). A saved 我的歌单 YouTube track
            // mounts unprobed here, while the same song in
            // the plugin library goes through the resolver's
            // probe + channel recovery, which is why only
            // the saved list read as unplayable. Matching
            // runs once; its mount carries a channel
            // candidate, so a further dead item recovers
            // through the channel machine below.
            if resolvedMedia != nil, !deadItemTriedMatching {
                deadItemTriedMatching = true
                log("Dead YouTube item; matching by title as fallback")
                do {
                    let resolved = try await resolveSourced(track)
                    guard playGeneration == run else { return }
                    startResolved(resolved, track: track,
                                  resumePosition: nil, run: run)
                    return
                } catch {
                    guard playGeneration == run else { return }
                    log("Title matching fallback failed: \(error)")
                }
            }
            errorKey = deadItemDiagnostic()
            log("Play failed: dead item with no channel to recover through")
            await notePlayFailure(run: run)
            return
        }
        let at = currentTime
        let previous = currentProbe
        cancelStartWatch()
        deadSourceProviders.insert(failed.provider)
        // -11828 is AVError.fileFormatNotRecognized: this
        // channel's format cannot be opened, so refreshing
        // the same channel only fails the same way.
        let formatDead = (player.currentItem?.error as NSError?)?.code == -11828
        switch recovery.next(failed: failed, untried: resolved.untried, skipRefresh: formatDead) {
        case .giveUp:
            // Untried is empty once every LX route has raced
            // and the winner died: re-select with every dead
            // provider excluded, so another source gets the
            // song before it is given up on.
            if await fallbackReselect(track: track, at: at, run: run) { return }
            errorKey = deadItemDiagnostic()
            giveUpOnCurrentTrack()
        case .refresh(let candidate), .switchTo(let candidate):
            let settings = settingsStore?.settings ?? PluginSettings()
            guard let resolver = resolver(for: settings) else {
                errorKey = deadItemDiagnostic()
                await notePlayFailure(run: run)
                return
            }
            let preference = effectiveQualityPreference(settings)
            let isRefresh = candidate == failed
            do {
                var chosen = try await resolver.refresh(
                    candidate: candidate, track: track, preference: preference,
                    key: settings.key(for: "hyw"),
                    requireCompleteLossless: preference == .losslessOnly,
                    preferSpatial: preferSpatialAudio)
                guard playGeneration == run else { return }
                // The tried candidate leaves the untried list, as
                // Yingxia's `chosen.untried = alternatives.filter
                // { $0 != candidate }` does.
                chosen = ResolvedSource(
                    stream: chosen.stream, candidate: chosen.candidate, probe: chosen.probe,
                    untried: resolved.untried.filter { $0 != candidate }, degraded: chosen.degraded,
                    attempts: chosen.attempts)
                if isRefresh {
                    // The same channel, a fresh address: resume
                    // where it stopped, as Yingxia does for a
                    // refresh (`candidate == selection.candidate`).
                    switchStream(to: chosen, at: at >= 1 ? at : nil, run: run)
                } else if let previous, let nextProbe = chosen.probe,
                          MusicRecovery.canContinue(at: at, from: previous, to: nextProbe) {
                    switchStream(to: chosen, at: at >= 1 ? at : nil, run: run)
                } else if chosen.probe == nil || previous == nil {
                    // No probe to judge the version by (the resolver
                    // was built without a prober): switch, but from
                    // the start — the `playQuality` pattern for an
                    // unknown probe, not the different-version error.
                    switchStream(to: chosen, at: nil, run: run)
                } else {
                    // Another version must not take over at the same
                    // second: the viewer decides. The new selection
                    // is kept, so the Channels sheet can pick it.
                    currentResolved = chosen
                    currentProbe = chosen.probe
                    currentResolvedStream = chosen.stream
                    resolvedChannelLabel = chosen.stream.upstream
                    currentDegraded = chosen.degraded
                    sound.finish(player.currentItem)
                    player.pause()
                    player.replaceCurrentItem(with: nil)
                    pruneSongCacheHandles()
                    isPlaying = false
                    errorKey = "play.differentRecording"
                }
                await refreshChannelAttempts()
            } catch {
                guard playGeneration == run else { return }
                log("Recovery resolve failed for \(candidate.provider): \(error)")
                await handleDeadItemAgain(candidate: candidate, run: run)
            }
        }
    }

    /// A recovery resolve failed: the machine advances with the
    /// failed candidate recorded, exactly as Yingxia's
    /// `playbackFailedAgain` does
    /// (`MusicPlaybackSession.swift:1400-1405`).
    private func handleDeadItemAgain(candidate: MusicCandidate, run: Int) async {
        guard playGeneration == run, isPlaying, currentTrack != nil else { return }
        if let resolved = currentResolved {
            currentResolved = ResolvedSource(
                stream: resolved.stream, candidate: candidate.downloadCandidate, probe: resolved.probe,
                untried: resolved.untried, degraded: resolved.degraded,
                attempts: resolved.attempts)
        }
        await handleDeadItem(run: run)
    }

    /// Recovery ran out of untried channels: select again
    /// with every provider that already died on this load
    /// excluded. Each round excludes at least one more
    /// provider, so this ends; the cap only bounds a
    /// pathological listing. False when no other source
    /// can play the song — the caller then shows the
    /// failure.
    private func fallbackReselect(track: PlaylistTrack, at: Double, run: Int) async -> Bool {
        guard deadSourceProviders.count <= 8 else { return false }
        let settings = settingsStore?.settings ?? PluginSettings()
        guard let resolver = resolver(for: settings) else { return false }
        do {
            let chosen = try await resolver.select(
                trackIDs: track.allSongIDs,
                track: track,
                preference: effectiveQualityPreference(settings),
                key: settings.key(for: "hyw"),
                disabledProviders: settings.disabledChannels.union(deadSourceProviders),
                preferSpatial: preferSpatialAudio)
            guard playGeneration == run, isPlaying else { return true }
            guard !deadSourceProviders.contains(chosen.candidate.provider) else { return false }
            log("Dead item; re-selected from \(chosen.candidate.provider) excluding \(deadSourceProviders.sorted())")
            recovery = MusicRecovery()
            let resume: Double?
            if at >= 1, let previous = currentProbe, let next = chosen.probe,
               MusicRecovery.canContinue(at: at, from: previous, to: next) {
                resume = at
            } else { resume = nil }
            startResolved(chosen, track: track, resumePosition: resume, run: run)
            await refreshChannelAttempts()
            return true
        } catch {
            guard playGeneration == run else { return true }
            log("Fallback re-select failed: \(error)")
            return false
        }
    }

    public func clearError() {
        errorKey = nil
    }

    // MARK: - Download, local playback, sleep timer (1.0.9)

    /// Download a track's audio as a direct file (1.0.9): resolve
    /// the track through the normal chain and save the direct
    /// link into the downloads library. An HLS-only resolution is
    /// cached as a folder — master followed, playlist localized,
    /// segments downloaded beside it (1.0.79, audit item 7). The
    /// saved extension comes from the download response's MIME type
    /// (1.0.71): the temp file is `CFNetworkDownload_*.tmp` and its
    /// URL carries no usable extension.
    /// Queue a track's audio for caching (1.0.76): the song joins
    /// the downloads queue (`DownloadQueue`) and the queue fetches
    /// it two at a time, with progress on the downloads page. The
    /// call returns once the song is queued — it no longer waits
    /// for the file. A direct (progressive / file) link streams
    /// into a `.part` file; an HLS media playlist downloads as a
    /// folder — master followed, playlist localized, segments
    /// fetched four at a time (1.0.79). Either way a failed song
    /// lands on the queue's failed row with its reason, and a retry
    /// starts it again.
    /// extension comes from the download response's MIME type
    /// (1.0.71).
    /// Queue a download, optionally from the source/tier the
    /// user picked in the download source picker (Coda
    /// `DownloadManager.enqueue(track:quality:pin:)`,
    /// DownloadSourcePicker.swift:75-82). No pick is the
    /// automatic download every other entry makes.
    public func download(track: PlaylistTrack,
                         quality: AlohaExpectedQualityLevel? = nil,
                         pin: DownloadPin? = nil) async {
        guard let queue = downloadQueue else {
            errorKey = "download.notReady"
            return
        }
        // (1.0.100) Already saved is not downloaded again — Yingxia
        // `download(_:from:)` (`Sources/TVCore/MusicDownloads.swift:106-122`)
        // skips an existing item unless it failed or is paused. The
        // queue's `enqueue` already dedupes songs on their way; this
        // is the saved side, and it must not require the recorded
        // probe: a pre-1.0.90 entry carries a record and a file but
        // no probe, so `localFileURL` refuses it and it would
        // re-download on every tap. A record whose file is gone is
        // not saved — it re-downloads (Yingxia `forgetMissing`,
        // `:157-162`).
        if let store = downloadsStore,
           let saved = store.tracks.first(where: { $0.id == track.videoId }),
           FileManager.default.fileExists(atPath: store.fileURL(for: saved).path) {
            log("Already cached \(track.videoId), skipping download")
            return
        }
        queue.enqueue(track, pin: pin, qualityRaw: quality?.rawValue)
        log("Queued \(track.videoId) for download")
    }

    /// What a track resolves to for download (1.0.79): either a
    /// direct file, or an HLS playlist. The two used to be one URL
    /// with an `.hlsOnly` throw for the second — now the transfer
    /// dispatches on the kind.
    private enum DownloadSource {
        case file(url: URL, headers: [String: String])
        case hls(url: URL, headers: [String: String])

        /// The stored form, so a pause or a relaunch resumes
        /// against the same address — Yingxia `TransferPlan`
        /// (`Sources/TVCore/DownloadTransfer.swift:3-4, 38-43`).
        var ref: DownloadSourceRef {
            switch self {
            case .file(let url, let headers): return DownloadSourceRef(url: url.absoluteString, headers: headers, isHLS: false)
            case .hls(let url, let headers): return DownloadSourceRef(url: url.absoluteString, headers: headers, isHLS: true)
            }
        }
    }

    /// The queue's byte transfer (1.0.76): resolve the track as the
    /// old one-shot `download()` did, then fetch it — a direct file
    /// streams into a `.part` file, an HLS playlist downloads as a
    /// folder (1.0.79). The queue deletes the part file once the
    /// finisher has adopted it (or failed to); an HLS folder stays —
    /// it is the saved song. Cancelling the task ends the transfer
    /// with `CancellationError` — that is how pausing and cancelling
    /// stop a transfer.
    ///
    /// (1.0.80) Resume and renewal, Yingxia `Transfer.run` and
    /// `renew` (`Sources/TVCore/DownloadTransfer.swift:110-141, 212-230`):
    /// a run prefers the address the last run resolved (stored in
    /// the queue item — Yingxia `plan.json`, `DownloadTransfer.swift:3-4`),
    /// so a pause or a relaunch resumes against the same address
    /// instead of resolving a new one (a re-resolve can return a
    /// different URL, and resuming a byte prefix against a different
    /// file would corrupt it). A fresh resolve stores its address
    /// for the next run. When a request answers 401/403/404/410 the
    /// link expired: the stored address is cleared, the track is
    /// resolved again, and the transfer continues from the bytes
    /// already down — up to 2 renewals, as Yingxia caps them
    /// (`:135`). The file/HLS transfer itself checks the fresh
    /// media is the same (Content-Range total, playlist text) and
    /// starts over when it is not. A renewal is not a failure: the
    /// row keeps showing its progress, it does not go to the failed
    /// list.
    private func downloadTransfer(item: PendingDownload, report: @escaping (Int64, Int64?) -> Void) async throws -> DownloadTransferResult {
        let track = item.track
        var renewals = 0
        var source = storedSource(for: track)
        while true {
            if source == nil {
                let fresh = try await downloadSource(
                    for: track, pin: item.pin,
                    quality: item.qualityRaw.flatMap(AlohaExpectedQualityLevel.init(rawValue:)))
                downloadQueue?.setSource(fresh.source.ref, for: track.videoId)
                downloadQueue?.setCandidate(fresh.candidate, for: track.videoId)
                if let probe = fresh.probe { downloadQueue?.setProbe(probe, for: track.videoId) }
                source = fresh.source
            }
            do {
                switch source! {
                case .file(let url, let headers):
                    return try await downloadFile(
                        track: track, url: url, headers: headers,
                        expectedLength: downloadQueue?.item(id: track.videoId)?.expected,
                        report: report)
                case .hls(let url, let headers):
                    return try await downloadHLS(track: track, playlistURL: url, headers: headers, report: report)
                }
            } catch let error as PlaylistError where error.isExpiredLink {
                guard renewals < 2 else { throw error }
                renewals += 1
                downloadQueue?.clearSource(for: track.videoId)
                source = nil
            }
        }
    }

    /// The address a run resolved, as the queue stored it — nil
    /// until a run resolves, and after an expired link clears it.
    private func storedSource(for track: PlaylistTrack) -> DownloadSource? {
        guard let ref = downloadQueue?.item(id: track.videoId)?.source,
              let url = URL(string: ref.url) else { return nil }
        return ref.isHLS ? .hls(url: url, headers: ref.headers) : .file(url: url, headers: ref.headers)
    }

    /// Stream a direct file into a `.part` file in the downloads
    /// directory, resuming from the bytes already on disk — Yingxia
    /// `Transfer.fetch(file:)` (`Sources/TVCore/DownloadTransfer.swift:303-361`):
    /// a range request for the missing tail, `FileWriter` at the
    /// offset, finished ranges marked in the plan. Aloha fetches one
    /// sequential range instead of Yingxia's 4 MB chunks on 4
    /// connections (`:98`, `:100`) — the same resume semantics, one
    /// range. The part file is the plan: its size is the resume
    /// point, and the resolved address is stored in the queue item
    /// (`DownloadSourceRef`), so a pause or a relaunch asks the
    /// same address again.
    ///
    /// The response decides what happens next (`DownloadRangeDecision`,
    /// Yingxia `Receiver.accept`, `:388-404`): 206 continues the
    /// range — but only when the range starts where the part file
    /// ends and the file is the same length the part came from
    /// (Yingxia `renew`, `:212-230`); otherwise the part is dropped
    /// and the file starts over. A 200 to a range request, or a 416,
    /// means the server will not resume (`rangeLost`, `:80`) and
    /// also starts over. 401/403/404/410 throw `PlaylistError.httpStatus`
    /// so `downloadTransfer` resolves again. (1.0.79 and earlier did
    /// not check the status at all — a 403 body would have been
    /// saved as the audio file.)
    private func downloadFile(track: PlaylistTrack, url: URL, headers: [String: String], expectedLength: Int64?, report: @escaping (Int64, Int64?) -> Void) async throws -> DownloadTransferResult {
        guard let store = downloadsStore else { throw CancellationError() }
        let partURL = DownloadQueue.partURL(for: track.videoId, in: store.directory)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        // A stale HLS folder for this track — an earlier run
        // resolved it as a playlist — is not this download's file.
        // Clear it, but only when the track is not already saved:
        // a saved HLS song's folder must never be touched here.
        if !store.tracks.contains(where: { $0.id == track.videoId }) {
            try? FileManager.default.removeItem(at: DownloadQueue.folderURL(for: track.videoId, in: store.directory))
        }
        let offset = (try? FileManager.default.attributesOfItem(atPath: partURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        var request = URLRequest(url: url)
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
        }
        // Chunked delegate transfer on a background queue
        // (`ChunkedDownload`): the old `URLSession.bytes` loop
        // iterated one byte at a time on the main actor — millions
        // of iterations per song, which capped the speed and kept
        // the CPU hot for the whole download.
        switch try await ChunkedDownload.file(request: request, partURL: partURL, offset: offset, expectedLength: expectedLength, report: report) {
        case .finished(let mimeType):
            return DownloadTransferResult(fileURL: partURL, mimeType: mimeType)
        case .restart:
            try? FileManager.default.removeItem(at: partURL)
            return try await downloadFile(track: track, url: url, headers: headers, expectedLength: expectedLength, report: report)
        case .expired(let status), .http(let status):
            throw PlaylistError.httpStatus(status)
        }
    }

    /// Cache an HLS song (1.0.79) — Yingxia `Transfer.prepareHLS`
    /// + `fetch(.hls)` + `finish(.hls)`
    /// (`Sources/TVCore/DownloadTransfer.swift:196, 269, 419`):
    /// follow the master up to 3 levels, take the best variant by
    /// bandwidth, localize the media playlist to files under
    /// `parts/`, download the parts four at a time (skipping the
    /// ones already on disk, so a retry resumes where the last run
    /// stopped), and write the localized playlist as `index.m3u8`.
    /// The folder is the result (`media: "index.m3u8"`) — the queue
    /// keeps it and the store records it. Progress reports bytes
    /// landed, with no expected total — Yingxia's `TransferPlan`
    /// has no `expected` for HLS, so the downloads row shows its
    /// "caching" text and a sliver ring, as for any unknown-size
    /// download. A live playlist or a protected one fails with a
    /// translated reason.
    ///
    /// (1.0.80) Renewal and resume, Yingxia `renew`
    /// (`DownloadTransfer.swift:212-230`): the localized playlist
    /// text is stored in the queue item (`TransferPlan.playlist`,
    /// `:43`) as soon as it is written, so a renewal — or a
    /// relaunch — can tell whether the fresh playlist is the same
    /// media: equal keeps the parts already down and fetches only
    /// the missing ones; different deletes `parts/` and starts
    /// over, because the old parts belong to other segments. The
    /// progress counter starts at the bytes already on disk, so a
    /// resume does not drop the row's count back to zero. A part
    /// that fails 401/403/404/410 throws `PlaylistError.httpStatus`
    /// (see `fetchHLSPart`), so `downloadTransfer` resolves the
    /// track again and this function runs again against the new
    /// playlist — the parts already down are kept when the playlist
    /// matches. A stale `.part` file for this track (an earlier run
    /// resolved it as a file) is cleared at the start.
    private func downloadHLS(track: PlaylistTrack, playlistURL: URL, headers: [String: String], report: @escaping (Int64, Int64?) -> Void) async throws -> DownloadTransferResult {
        guard let store = downloadsStore else { throw CancellationError() }
        let folder = DownloadQueue.folderURL(for: track.videoId, in: store.directory)
        let partsFolder = folder.appendingPathComponent("parts", isDirectory: true)
        try FileManager.default.createDirectory(at: partsFolder, withIntermediateDirectories: true)
        // A stale `.part` file for this track is not this
        // download's folder — clear it (a `.part` file is never a
        // saved song, so this cannot touch one).
        try? FileManager.default.removeItem(at: DownloadQueue.partURL(for: track.videoId, in: store.directory))

        // A master playlist: take the best variant (by bandwidth),
        // which may itself be a master — Yingxia `prepareHLS`
        // (`DownloadTransfer.swift:196`).
        var (text, base) = try await Self.fetchHLSPlaylist(url: playlistURL, headers: headers)
        for _ in 0..<3 {
            guard let best = HLSPlaylist.variants(text, baseURL: base).max(by: { $0.bandwidth < $1.bandwidth }) else { break }
            (text, base) = try await Self.fetchHLSPlaylist(url: best.url, headers: headers)
        }
        let localized: HLSPlaylist.LocalizedPlaylist
        do {
            localized = try HLSPlaylist.localize(text, baseURL: base)
        } catch let error as HLSError {
            throw DownloadFailure(hlsError: error)
        }
        // Same media or not — Yingxia `renew`
        // (`DownloadTransfer.swift:212-230`): the stored playlist
        // text is the last run's; a different fresh playlist means
        // the old parts belong to other segments, so they go.
        // The new text is stored at once, so a later renewal (or a
        // relaunch) compares against this run's playlist, not the
        // previous run's.
        if let previous = downloadQueue?.item(id: track.videoId)?.hlsPlaylist,
           localized.text != previous {
            try? FileManager.default.removeItem(at: partsFolder)
            try FileManager.default.createDirectory(at: partsFolder, withIntermediateDirectories: true)
        }
        downloadQueue?.setHLSPlaylist(localized.text, for: track.videoId)

        // Only the parts missing on disk, four at a time — Yingxia
        // `fetch(.hls)` (`DownloadTransfer.swift:269`). The
        // workers only touch Sendable counters; progress is
        // reported from here, since the queue's `report` touches
        // MainActor state. The queue ticks once a second anyway,
        // so a half-second poll is plenty.
        let pending = localized.parts.filter { part in
            !FileManager.default.fileExists(atPath: folder.appendingPathComponent(part.name).path)
        }
        let received = HLSByteCounter()
        // The parts already on disk count from the start, so a
        // resume does not drop the row's byte count back to zero.
        for part in localized.parts where !pending.contains(where: { $0.name == part.name }) {
            if let size = try? folder.appendingPathComponent(part.name).resourceValues(forKeys: [.fileSizeKey]).fileSize {
                _ = received.add(Int64(size))
            }
        }
        report(received.total(), nil)
        let progress = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { report(received.total(), nil) }
            }
        }
        defer { progress.cancel() }
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                let workQueue = HLSWorkQueue(parts: pending)
                for _ in 0..<min(4, pending.count) {
                    group.addTask {
                        while let part = workQueue.next() {
                            try Task.checkCancellation()
                            let data = try await Self.fetchHLSPart(part, headers: headers)
                            try data.write(to: folder.appendingPathComponent(part.name), options: .atomic)
                            _ = received.add(Int64(data.count))
                        }
                    }
                }
                try await group.waitForAll()
            }
        } catch {
            report(received.total(), nil)
            throw error
        }
        report(received.total(), nil)

        // The localized playlist, beside its parts — Yingxia
        // `finish(.hls)` (`DownloadTransfer.swift:419`).
        try Data(localized.text.utf8).write(
            to: folder.appendingPathComponent("index.m3u8"), options: .atomic)
        return DownloadTransferResult(fileURL: folder, mimeType: nil, media: "index.m3u8")
    }

    /// Fetch one playlist, checking it really is one — Yingxia
    /// `prepareHLS` (`DownloadTransfer.swift:196-208`, fresh pull
    /// of 36053c0): an expired link answers HTML, not `#EXTM3U`,
    /// and that is `.notMedia`, not a live stream (`:203`).
    /// Returns the text and the final address
    /// (after redirects) as the base for relative segment URLs.
    private static func fetchHLSPlaylist(url: URL, headers: [String: String]) async throws -> (text: String, base: URL) {
        var request = URLRequest(url: url)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        let (data, response) = try await URLSession.shared.fetchData(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PlaylistError.httpStatus(http.statusCode)
        }
        guard HLSPlaylist.isPlaylist(data) else { throw DownloadFailure.hlsNotMedia }
        return (String(decoding: data, as: UTF8.self), response.url ?? url)
    }

    /// Fetch one part, retrying network failures — Yingxia `get`
    /// (`DownloadTransfer.swift:707-755`): up to 3 attempts, a
    /// `2s × attempt` pause between them. A byte range becomes a
    /// `Range` header, and the whole range is saved as one file.
    /// The transport-stream sniff runs on TS parts (`fetch(.hls)`,
    /// `:563-565`). A refused link (401/403/404/410) is not
    /// retried — the link is dead, not the network; other HTTP
    /// errors and network failures are, and after the last attempt
    /// the failure is thrown, so the queue's failed row names it.
    private static func fetchHLSPart(_ part: HLSPlaylist.Part, headers: [String: String]) async throws -> Data {
        var failure: Error = PlaylistError.networkFailure("No response")
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .seconds(2 * attempt)) }
            do {
                var request = URLRequest(url: part.url)
                for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
                if let range = part.range {
                    request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
                }
                let (data, response) = try await URLSession.shared.fetchData(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    if [401, 403, 404, 410].contains(http.statusCode) { throw PlaylistError.httpStatus(http.statusCode) }
                    failure = PlaylistError.httpStatus(http.statusCode)
                    continue
                }
                return part.transportStream ? HLSPlaylist.transportStream(data) : data
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch let error as PlaylistError {
                // Only a refused link is final (Yingxia `get`
                // throws a non-retriable `expired` at once); any
                // other failure is retried below.
                if case .httpStatus = error { throw error }
                failure = error
            } catch {
                failure = error
            }
        }
        throw failure
    }

    private enum DownloadFailure: Error, LocalizedError {
        /// The playlist is still live (no `#EXT-X-ENDLIST`).
        case hlsLive
        /// SAMPLE-AES / FairPlay, or a non-http(s) address.
        case hlsProtected
        /// The fetched text is not a playlist at all.
        case hlsNotMedia

        init(hlsError: HLSError) {
            switch hlsError {
            case .live: self = .hlsLive
            case .protected: self = .hlsProtected
            case .notMedia: self = .hlsNotMedia
            }
        }

        /// The failure text the queue's row shows:
        /// `localizedDescription` is what the queue stores
        /// (`DownloadQueue.fail`).
        var errorDescription: String? {
            switch self {
            case .hlsLive: return L.string("download.hlsLive")
            case .hlsProtected: return L.string("download.hlsProtected")
            case .hlsNotMedia: return L.string("download.hlsNotMedia")
            }
        }
    }

    /// What a track resolves to for download, with the request
    /// headers its channel needs (Migu's referer, Nianxin's user
    /// agent). A progressive file is a file; an HLS-only
    /// resolution is a playlist, downloaded as a folder (1.0.79).
    /// Resolve a track to its download address AND the winning
    /// candidate — Yingxia `resolve`
    /// (`Sources/TVCore/MusicDownloads.swift:242-250`): the
    /// selection's candidate is recorded with the download
    /// (`:247`). The candidate travels on the queue item (see
    /// `downloadTransfer`) to the finisher, which stores it
    /// with the song. A YouTube/Spotify direct download records
    /// a candidate with no platform (`MusicPlatform` has no
    /// youtube case) and provider `"youtube"`.
    private func downloadSource(for track: PlaylistTrack,
                                pin: DownloadPin? = nil,
                                quality: AlohaExpectedQualityLevel? = nil) async throws -> (source: DownloadSource, candidate: DownloadCandidate, probe: MusicProbeResult?) {
        // (1.0.93) Own tracks never go through the catalog
        // resolver here either (plan §5.6): a server song caches
        // its stream at original quality
        // (`MusicServerLibrary.selection(download:)`), and a
        // local file cannot be cached at all
        // (`MusicOwnLibraries.swift:66-67`, 65b207d) — its
        // selection with `download: true` is nil, so the
        // transfer fails instead of caching a wrong song.
        if track.isOwn {
            guard let stream = try await MusicOwnPlayback.selection(for: track, download: true) else {
                throw SourceError.noResource
            }
            let source = try await sniffDownloadSource(url: stream.url, headers: stream.headers)
            let candidate = DownloadCandidate(platform: .server,
                                              songID: track.catalogIDs?[.server] ?? "",
                                              provider: stream.upstream ?? "server")
            // An own selection carries no probe (its stream is a
            // bare address from the server or folder), so the
            // finisher records the head sniff alone.
            return (source, candidate, nil)
        }
        switch track.effectiveSource {
        case .youtube, .spotify:
            let videoId = try await youTubeVideoID(for: track)
            let media = try await AlohaYouTubePlugin.media(videoId: videoId, preferHighQuality: preferHighQuality)
            let candidate = DownloadCandidate(platform: nil, songID: videoId, provider: "youtube")
            // The progressive file first; otherwise the HLS audio
            // playlist itself — the default audio rendition of the
            // master, not the master: following the master would
            // pick the best *video* variant.
            if let progressive = media.progressiveAudioURL { return (.file(url: progressive, headers: [:]), candidate, nil) }
            if case .progressive(let url, _) = media.audio { return (.file(url: url, headers: [:]), candidate, nil) }
            if case .hls(let url) = media.audio { return (.hls(url: url, headers: [:]), candidate, nil) }
            throw PlaylistError.noAudioFormat
        case .qq, .netease, .kuwo, .migu, .ext:
            // (1.0.100) LX sources asked and nothing to play —
            // Yingxia `resolve` (`Sources/TVCore/MusicDownloads.swift:242-262`,
            // #5175) catches `noChannels` where the resolver has
            // channels and throws `NoSourceCouldPlay` ("No LX Music
            // source could play it.") instead of the generic "none
            // of your subscriptions lists music channels", which
            // sent listeners looking for a subscription. The
            // generic `noChannels` stays when there is nothing to
            // ask at all (no subscription, no LX source, no
            // extension).
            let resolved: ResolvedSource
            if let pin, let platform = MusicPlatform(rawValue: pin.platform) {
                // The picked custom source alone (Coda pin,
                // DownloadSourcePicker.swift:75-82): ask that
                // one route at the picked tier, the same ask
                // the picker's row made (`queryCustomRow`).
                // A failure fails the download row with its
                // reason; it never silently goes automatic.
                let settings = settingsStore?.settings ?? PluginSettings()
                guard let resolver = resolver(for: settings) else {
                    throw SourceError.noChannels
                }
                var asked = track
                if asked.allSongIDs[platform] == nil,
                   let wider = await resolver.widenedTrack(track) {
                    asked = wider
                }
                guard let songID = asked.allSongIDs[platform] else {
                    throw SourceError.noResource
                }
                let tier = LXQuality(rawValue: pin.quality)
                let preference = quality?.preference
                    ?? tier.map { CustomSourceRow(provider: pin.provider, platform: platform, quality: $0).preference }
                    ?? downloadQualityLevel.preference
                resolved = try await resolver.refresh(
                    candidate: MusicCandidate(
                        route: MusicRoutes.Route(platform, pin.provider),
                        songID: songID),
                    track: asked, preference: preference,
                    key: settings.key(for: "hyw"))
            } else {
                do {
                    resolved = try await resolveSourcedTrack(
                        track, preference: (quality ?? downloadQualityLevel).preference)
                } catch SourceError.noChannels where resolverHasProviders {
                    throw SourceError.noSourceCouldPlay
                }
            }
            let stream = resolved.stream
            let source = try await sniffDownloadSource(url: stream.url, headers: stream.headers)
            return (source, resolved.candidate, resolved.probe)
        }
    }

    /// What a resolved non-YouTube address IS, from its content
    /// (1.0.89) — Yingxia `Transfer.prepare`
    /// (`Sources/TVCore/DownloadTransfer.swift:152-179`, baseline
    /// 36053c0): fetch the first 64 KB (`range: 0...65_535,
    /// limit: 65_536`, `:161`); `#EXTM3U` → HLS (`:163`);
    /// MIME `text/html` or `application/json` → `.notMedia`
    /// (`:173`). The decision is the Core pure function
    /// `MusicProber.classifyDownloadHead` — the URL string is
    /// not consulted at all (the old code classified by
    /// `.m3u8` in the URL, so a signed QQ/NetEase/LX address
    /// whose content is a playlist was saved as a `.m4a` file
    /// of playlist text). The head fetch reads at most 64 KB
    /// and stops (chunked delegate fetch, as `downloadFile` does):
    /// a 200 answer without range support is read only to the
    /// cap, never to the end of the file. A refused link
    /// (401/403/404/410) throws `PlaylistError.httpStatus`, so
    /// `downloadTransfer` renews it like any expired link;
    /// any other non-2xx throws the same way. A not-media
    /// answer throws `DownloadFailure.hlsNotMedia` — the row
    /// shows the download's not-media text and the run does
    /// NOT renew, exactly Yingxia's `prepare`: only `expired`
    /// renews (`DownloadTransfer.swift:132-138`). Stored
    /// addresses from before the sniff existed are NOT
    /// re-sniffed here: the reverted 1.0.88 re-sniffed them in
    /// `downloadTransfer`, an extra round-trip that could fail
    /// downloads that used to work — out of scope for this
    /// version; a stored address is re-resolved fresh once its
    /// link expires, and the fresh resolve IS sniffed.
    private func sniffDownloadSource(url: URL, headers: [String: String]) async throws -> DownloadSource {
        var request = URLRequest(url: url)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
        // Chunked delegate fetch (`ChunkedDownload`), capped at
        // the head size — not a byte-at-a-time loop on the main
        // actor (see `downloadFile`).
        let (head, mimeType) = try await ChunkedDownload.head(request: request, limit: 65536)
        switch MusicProber.classifyDownloadHead(head, mimeType: mimeType) {
        case .file: return .file(url: url, headers: headers)
        case .hls: return .hls(url: url, headers: headers)
        case .notMedia: throw DownloadFailure.hlsNotMedia
        }
    }

    /// The first bytes of a finished transfer file, for the
    /// download-time sniff in `onFinished` — Yingxia `prepare`
    /// reads the head the same way (`DownloadTransfer.swift:161`,
    /// 64 KB cap). Empty when the file cannot be read; the
    /// finisher then records an unplaced probe, and the song
    /// plays from the network until it is downloaded again.
    private static func transferHead(of url: URL) -> Data {
        guard let handle = FileHandle(forReadingAtPath: url.path) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 65536)) ?? Data()
    }

    /// Starts the background task that keeps downloads going after
    /// the app backgrounds — Yingxia `MusicDownloadLibrary.onStart`
    /// (`Sources/TVCore/MusicDownloads.swift:64-65`): "Called each
    /// time a download starts running. The iOS app uses it to keep
    /// downloads going in the background." One task covers all
    /// running downloads; it ends when the queue empties, when the
    /// app foregrounds, or when the system ends it — then the queue
    /// suspends, keeping its partials (`suspend`, `:187-189`), so
    /// foregrounding resumes from the breakpoint. A no-op when a
    /// task is already active or nothing is on its way.
    private func beginDownloadBackgroundTask() {
        guard downloadBackgroundTask == .invalid else { return }
        guard !(downloadQueue?.pending.isEmpty ?? true) else { return }
        downloadBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Aloha downloads") { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                self.downloadQueue?.suspend()
                self.endDownloadBackgroundTask()
            }
        }
    }

    /// Ends the downloads background task, if one is active. Called
    /// when the queue empties, when the app foregrounds, and when
    /// the system ends the task (after suspending the queue).
    private func endDownloadBackgroundTask() {
        guard downloadBackgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(downloadBackgroundTask)
        downloadBackgroundTask = .invalid
    }

    /// Play a downloaded local file (1.0.9): the file URL becomes
    /// the current track's source on the same AVPlayer chain. The
    /// track joins (or jumps inside) the queue so next / previous
    /// keep working; a failure reports `play.error`.
    public func playLocalFile(url: URL, track: PlaylistTrack) {
        guard downloadsStore != nil else {
            errorKey = "download.notReady"
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            errorKey = "play.error"
            return
        }
        // (1.0.77) The outgoing track's position, before anything
        // changes — the `stageCurrentTrack` order (`playCurrent`
        // stages it; this path does not stage).
        recordHistoryPosition()
        configureAudioSession()
        if let queue, let index = queue.tracks.firstIndex(where: { $0.videoId == track.videoId }) {
            var copy = queue
            _ = copy.jump(to: index)
            self.queue = copy
        } else {
            self.queue = PlaybackQueue(tracks: [track], startIndex: 0)
        }
        detachedTrack = nil
        dropPrepared()
        currentTrack = track
        errorKey = nil
        isResolving = false
        hasSynthesizedEnd = false
        endStallTask?.cancel()
        endStallTask = nil
        wasWaitingAtEnd = false
        recordedPlay = false
        resolvedMedia = nil
        resolvedChannelLabel = nil
        currentResolved = nil
        currentResolvedStream = nil
        // (1.0.104, G17) The recorded probe, when this file is the
        // track's saved download: duration and degraded from it,
        // as `startLocalFile` does. A bare URL with no record keeps
        // the catalog duration and no degraded flag.
        if let selection = localSelection(for: track), selection.url == url {
            currentProbe = selection.probe.probeResult()
            let settings = settingsStore?.settings ?? PluginSettings()
            currentDegraded = effectiveQualityPreference(settings).wantsLossless && !selection.probe.isLossless
            trustedDuration = selection.probe.duration ?? track.durationSeconds
        } else {
            currentProbe = nil
            currentDegraded = false
            trustedDuration = track.durationSeconds
        }
        videoOpenGeneration += 1
        videoPresented = false
        mvMedia = nil
        foundMusicVideoTrackId = nil
        foundMusicVideoMedia = nil
        audioItemBeforeVideo = nil
        Task { await lyricsStore?.load(for: track) }
        Task { await refreshLikedState() }
        // (1.0.89) Mount with start detection, like the network
        // branches: a dead cached file must fail loudly instead
        // of faking "playing". This path never stages a run
        // (`playCurrent` does that), so the current generation
        // is the run — the guards pass until a newer load bumps
        // it. Drop the outgoing item's watch / KVO first: a
        // stale watchdog armed on the old item's clock would
        // otherwise fire on this item (its guard only checks
        // the generation, which this path never bumps).
        cancelStartWatch()
        itemStatusObservation = nil
        dropIncoming()
        endTail(quick: true)
        let item = AVPlayerItem(url: url)
        observeItemStatus(item, run: playGeneration)
        let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: url, run: playGeneration)
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        currentTime = 0
        duration = trustedDuration ?? 0
        if !deferred { player.play() }
        armStartWatch(run: playGeneration)
        isPlaying = true
        resumeIfNeeded(for: track)
        updateNowPlaying()
        fetchArtwork(for: track)
        log("Playing local file for \(track.videoId)")
    }

    /// The saved file for a track, when it is on this device
    /// (1.0.77) — the store's `localFileURL(for:)`, Yingxia
    /// `MusicDownloadLibrary.localSelection(for:)` (`Sources/TVCore/MusicDownloads.swift:299-306`).
    private func localFileURL(for track: PlaylistTrack) -> URL? {
        downloadsStore?.localFileURL(for: track)
    }

    /// The saved file as the song's channel, when it is on this
    /// device (1.0.104, G17): the full local selection — file,
    /// candidate and probe — from the store's `localSelection(for:)`.
    private func localSelection(for track: PlaylistTrack) -> (url: URL, candidate: DownloadCandidate, probe: DownloadProbe)? {
        downloadsStore?.localSelection(for: track)
    }

    /// The current track's own lyric, when it was fetched for
    /// this track (1.0.93): the panel's `savedLyrics` baseline
    /// (see `playCurrent`). The key check keeps a stale fetch
    /// from serving the wrong track after a fast track change.
    private func ownLyrics(for track: PlaylistTrack) -> Lyrics? {
        guard let key = ownLyricsKey, key == LyricsMirrorStore.trackKey(track) else { return nil }
        return ownLyricsValue
    }

    /// Save a finished download's lyric and cover beside it
    /// (1.0.81) — Yingxia `MusicDownloads.start`
    /// (`Sources/TVCore/MusicDownloads.swift:222-227`): the lyric
    /// goes to `lyrics.json` in the song's folder (or the
    /// sidecar beside a single file) and the cover to the shared
    /// artwork file. Both are extras: a fetch that finds nothing
    /// or fails only logs, and the song stays saved without
    /// them. The lyric fetch is the playback loader itself
    /// (`LyricsStore.fetchLyrics`), so the saved lyric is the
    /// one the panel would have shown.
    private func saveDownloadExtras(for track: PlaylistTrack, saved: DownloadedTrack) async {
        guard let store = downloadsStore else { return }
        // (1.0.93) An own track's lyric comes from where the song
        // lives first (Yingxia `loadLyrics`,
        // `App/MusicPlaybackSession.swift:1139`): the server's
        // lyric for a cached server song, before the catalog
        // lookup by title and artist. A local song is never
        // downloaded, so this branch never fires for one.
        if let lyrics = await MusicOwnPlayback.lyrics(for: track) {
            store.saveLyrics(lyrics, for: saved)
        } else if let lyrics = await lyricsStore?.fetchLyrics(for: track) {
            store.saveLyrics(lyrics, for: saved)
        }
        if let coverURL = track.coverURL {
            // (1.0.100) An own address (`yingxia-music://`) cannot
            // be fetched by plain URLSession — Yingxia `saveArtwork`
            // (`Sources/TVCore/MusicDownloads.swift:338-345`)
            // fetches it through `MusicOwnArtwork.data(for:)` when
            // handled, and the network otherwise. Without this a
            // cached own-server song kept its placeholder cover.
            if MusicOwnArtwork.handles(coverURL) {
                if let data = await MusicOwnArtwork.data(for: coverURL) {
                    store.saveArtwork(data, for: coverURL)
                }
            } else if let (data, _) = try? await URLSession.shared.data(from: coverURL) {
                store.saveArtwork(data, for: coverURL)
            }
        }
    }

    /// The saved cover file for a track, when it is on this
    /// device — the artwork loader's first look, before the
    /// network (Yingxia `PosterLoader`,
    /// `App/GlassKit.swift:1471`).
    public func localCoverURL(for track: PlaylistTrack) -> URL? {
        downloadsStore?.localArtworkURL(for: track)
    }

    /// The cover to show for a track: the saved file when this
    /// track is cached, else the listing's remote URL — same
    /// Yingxia rule as `localCoverURL(for:)`.
    public func coverURL(for track: PlaylistTrack) -> URL? {
        if let local = localCoverURL(for: track) { return local }
        return track.coverURL
    }

    /// The current track's cover, same rule — for the player
    /// UI's cover loads (skins, average colour, glass scene).
    public var currentCoverURL: URL? {
        guard let track = currentTrack else { return nil }
        return coverURL(for: track)
    }

    /// The current track's saved cover file, when it is cached
    /// — for the player UI's `SavedCoverImage` sites, which
    /// need the local file apart from the remote URL.
    public var currentLocalCoverURL: URL? {
        guard let track = currentTrack else { return nil }
        return localCoverURL(for: track)
    }

    /// Start a downloaded file for the queue's current track
    /// (1.0.77): the `playLocalFile` tail, without its queue
    /// handling — the queue is already the whole table (or whatever
    /// the listener was playing), and `playCurrent` staged the
    /// track. Mirrors the network branches' success tail: play,
    /// resume position, Now Playing, artwork. No channel lookup,
    /// no preparation of the next track's stream — the next song
    /// takes this same branch when it is saved too
    /// (`prepareNextIfDue` skips saved tracks). Recently Played
    /// is recorded by the tick on first `.playing` (G14).
    ///
    /// (1.0.89) Mounts with start detection, like the network
    /// branches: status KVO + 10 s start watchdog on the local
    /// item, so a dead cached file fails loudly (and its
    /// one-time re-resolve falls through to the network, because
    /// the probe in `localFileURL` refuses the dead file on the
    /// retry) instead of faking "playing" forever. Only this
    /// local tail changes — the two network tails are left
    /// byte-identical (no shared mount helper: the reverted
    /// 1.0.88 routed all three tails through one shared helper
    /// and is a prime suspect for its breakage).
    /// Play a downloaded song from its file (1.0.104, G17): the
    /// full local selection — file plus the candidate and probe
    /// recorded at download time. Yingxia
    /// `MusicDownloadLibrary.localSelection(for:)`
    /// (`MusicDownloads.swift:315-320`) returns a full
    /// `MusicPlaybackSelection` with candidate + probe, and
    /// `start` takes the duration from the probe
    /// (`MusicPlaybackSession.swift:895`: `duration =
    /// selection.probe.duration ?? track.duration`); the degraded
    /// flag comes from the probe the same way as for a channel
    /// stream. History moves to the tick (G14).
    private func startLocalFile(selection: (url: URL, candidate: DownloadCandidate, probe: DownloadProbe), track: PlaylistTrack, resumePosition: Double? = nil, run: Int) {
        detachedTrack = nil
        dropPrepared()
        consecutiveFailures = 0
        resolvedMedia = nil
        resolvedChannelLabel = nil
        currentResolved = nil
        currentResolvedStream = nil
        currentProbe = selection.probe.probeResult()
        let settings = settingsStore?.settings ?? PluginSettings()
        currentDegraded = effectiveQualityPreference(settings).wantsLossless && !selection.probe.isLossless
        trustedDuration = selection.probe.duration ?? track.durationSeconds
        currentPlaybackURL = selection.url
        currentPlaybackHeaders = [:]
        let item = AVPlayerItem(url: selection.url)
        observeItemStatus(item, run: run)
        let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: selection.url, run: run)
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        currentTime = 0
        duration = trustedDuration ?? 0
        if !deferred { player.play() }
        armStartWatch(run: run)
        isPlaying = true
        resumeIfNeeded(for: track, at: resumePosition)
        updateNowPlaying()
        fetchArtwork(for: track)
        log("Playing local file for \(track.videoId)")
    }

    /// The song-cache store, built once from the downloads
    /// directory's parent (Downloads sits in dataDirectory;
    /// the cache directory is dataDirectory/AudioCache, the
    /// one the storage page measures).
    private func songCache() -> SongCacheStore? {
        if let songCacheStore { return songCacheStore }
        guard let downloadsStore else { return nil }
        let store = SongCacheStore(dataDirectory: downloadsStore.directory.deletingLastPathComponent())
        songCacheStore = store
        // Warm the HLS loopback proxy while this track resolves.
        SongCachePlayback.warmHLSProxy()
        return store
    }

    /// A player item whose playback fetch tees into the song
    /// cache (边播边写）, or nil when the cache is off or the
    /// address is not cacheable — the caller mounts its plain
    /// item then, exactly as before.
    private func songCacheItem(
        url: URL, headers: [String: String] = [:], isHLS: Bool = false,
        track: PlaylistTrack, requestedQuality: String,
        servedQuality: String?, source: String?
    ) -> AVPlayerItem? {
        guard let store = songCache(),
              let made = SongCachePlayback.makeAsset(
                url: url, headers: headers, isHLS: isHLS,
                trackKey: SongCacheKey.key(for: track),
                requestedQuality: requestedQuality,
                servedQuality: servedQuality, source: source,
                store: store, settings: songCacheSettings)
        else { return nil }
        let item = AVPlayerItem(asset: made.asset)
        songCacheHandles[ObjectIdentifier(item)] = made.handle
        return item
    }

    /// Cancel every tee whose item can no longer fetch. Called
    /// after a mount settles (current/incoming/tail/video-kept
    /// items are the keepers), never mid-handoff.
    private func pruneSongCacheHandles() {
        var keep: Set<ObjectIdentifier> = []
        if let item = player.currentItem { keep.insert(ObjectIdentifier(item)) }
        if let item = incoming?.item { keep.insert(ObjectIdentifier(item)) }
        if let item = tail?.currentItem { keep.insert(ObjectIdentifier(item)) }
        if let item = audioItemBeforeVideo { keep.insert(ObjectIdentifier(item)) }
        for (id, handle) in songCacheHandles where !keep.contains(id) {
            handle.cancel()
            songCacheHandles[id] = nil
        }
    }

    private func releaseSongCacheLease() {
        guard let lease = songCacheLease else { return }
        songCacheLease = nil
        if let store = songCacheStore {
            Task { try? await store.release(lease) }
        }
    }

    /// Play a song from the song cache (Coda PlayerService
    /// cache-first, :1711-1720): a complete local copy at a
    /// serving quality, leased while it plays.
    private func startCachedFile(url: URL, lease: UUID, track: PlaylistTrack,
                                 resumePosition: Double?, run: Int) {
        detachedTrack = nil
        dropPrepared()
        consecutiveFailures = 0
        resolvedMedia = nil
        resolvedChannelLabel = nil
        currentResolved = nil
        currentResolvedStream = nil
        currentProbe = nil
        currentDegraded = false
        trustedDuration = track.durationSeconds
        songCacheLease = lease
        currentPlaybackURL = url
        currentPlaybackHeaders = [:]
        let item = AVPlayerItem(url: url)
        observeItemStatus(item, run: run)
        let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: url, run: run)
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        currentTime = 0
        duration = trustedDuration ?? 0
        if !deferred { player.play() }
        armStartWatch(run: run)
        isPlaying = true
        resumeIfNeeded(for: track, at: resumePosition)
        updateNowPlaying()
        fetchArtwork(for: track)
        log("Playing cached file for \(track.videoId)")
    }

    /// Arm (or clear) the sleep timer (1.0.9): `minutes` counts
    /// down in seconds; at zero the player stops and the timer
    /// clears itself. `nil` (or 0) cancels a running timer — and
    /// any "End of Song" mode. Durations are Yingxia's
    /// (`SleepTimer.swift:22-23`): 15/30/45/60/90 minutes.
    public func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepEndsWithItem = false
        guard let minutes, minutes > 0 else {
            sleepTimerRemaining = nil
            sleepTimerMinutes = nil
            sleepTimerDeadline = nil
            return
        }
        sleepTimerRemaining = minutes * 60
        sleepTimerMinutes = minutes
        sleepTimerDeadline = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTimerTask = Task {
            while let remaining = sleepTimerRemaining, remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                sleepTimerRemaining = remaining - 1
            }
            guard !Task.isCancelled else { return }
            sleepTimerRemaining = nil
            stop()
        }
    }

    /// "End of Song" sleep mode (1.0.42, Yingxia
    /// `SleepTimer.endsWithItem`, `SleepTimer.swift:22-23,
    /// 128-175`): when the current song ends, cue the next song
    /// and stop there — the listener wakes to the next track at
    /// its start, never mid-song. Cancels any countdown timer.
    public func setSleepTimerEndOfSong() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerRemaining = nil
        sleepTimerMinutes = nil
        sleepTimerDeadline = nil
        sleepEndsWithItem = true
    }

    /// Like or unlike the current track (Now Playing's more menu).
    /// No-ops with no current track.
    public func toggleLikeCurrentTrack() {
        guard let track = currentTrack else { return }
        Task {
            if let updated = try? await favoritesStore?.toggle(track: track) {
                isCurrentTrackLiked = updated.1
                onFavoritesChanged?()
            }
        }
    }

    /// Re-read whether the current track is liked (after the home
    /// view model toggled it from a row menu).
    public func refreshLikedState() async {
        guard let track = currentTrack else {
            isCurrentTrackLiked = false
            return
        }
        isCurrentTrackLiked = await favoritesStore?.isLiked(track: track) ?? false
    }

    // MARK: - Internals

    /// Synchronously stage the queue's current track (1.0.64):
    /// record the outgoing track's position, claim this load's
    /// run, configure audio, and publish the new current track —
    /// all in the caller's transaction, with nothing awaited.
    /// Yingxia does the same shape: `play(_ queue:)` sets
    /// `self.queue` synchronously in the tap
    /// (`MusicPlaybackSession.swift:900-932`, `:918/:924`) and
    /// the track is a computed property of the queue (`:57`), so
    /// the Continue card leaving and the mini bar appearing are
    /// one view update with the tap; only the stream lookup runs
    /// later (`loadCurrent`). Aloha's `currentTrack` is stored
    /// state, so the tap has to publish it here — leaving it to
    /// the async load put the card and
    /// the strip in two different transactions, which is what
    /// blanked the page (1.0.61/1.0.62 chased the jump with a
    /// `.scrollPosition` anchor instead; the jump is Yingxia's
    /// too — only the blank is the bug — and the anchor raced
    /// the layout, so it is gone). Returns the claimed run, or
    /// nil when the queue has no track. The order below is
    /// `playCurrent`'s old prologue, unchanged: the outgoing
    /// position is recorded before anything changes (it reads
    /// `currentCollection` / `currentSavedPlaylist` /
    /// `currentTrack`, which still describe the outgoing track
    /// here), and the generation claim is what `stop()` (1.0.58)
    /// invalidates.
    private func stageCurrentTrack() -> Int? {
        // Any load supersedes the launch-restored
        // breakpoint; `resume()` already captured it
        // into the load's `resumePosition`.
        restoredResumePosition = nil
        recordHistoryPosition()
        // (1.0.106) A new load drops the incoming crossfade song
        // and ends any fading tail — unless this load IS the
        // crossfade's advance, which takes the incoming song
        // over in `playCurrent` (Yingxia `loadCurrent` /
        // `takeIncoming`, `MusicPlaybackSession.swift:800-820`).
        if crossfadeHandoffPending {
            crossfadeHandoffPending = false
        } else {
            dropIncoming()
            endTail(quick: true)
            autoMixRamp.cancel()
            AlohaAutoMixPlanner.cancelPreparation()
            releaseSongCacheLease()
        }
        guard let track = queue?.currentTrack else { return nil }
        playGeneration += 1
        let run = playGeneration
        configureAudioSession()
        currentTrack = track
        currentCollection = queue?.collection
        currentSavedPlaylist = queue?.savedPlaylist
        return run
    }

    private func playCurrent(resumePosition: Double? = nil, budgetRetriesUsed: Int = 0) async {
        // (1.0.64) The load's run comes from the synchronous
        // staging in the tap (`play()`), or is staged here when
        // this load was launched from anywhere else (Next /
        // Previous / shuffle / resume): the prologue runs exactly
        // once per load either way. A staged run is only valid
        // while nothing has bumped the generation since — a stop,
        // or a newer tap, already claimed past it, so this load
        // was cancelled before it started: abandon before
        // touching the player, so a stopped track can never
        // restart from its own pending Task.
        let run: Int
        if let staged = stagedRun {
            stagedRun = nil
            guard staged == playGeneration else { return }
            run = staged
        } else if let fresh = stageCurrentTrack() {
            run = fresh
        } else {
            return
        }
        guard let track = queue?.currentTrack else { return }
        // The queue may have moved between the synchronous
        // staging and this Task starting (a second tap, Next):
        // the load resolves the queue's current track, so publish
        // it when it differs from the staged one.
        if currentTrack?.videoId != track.videoId {
            currentTrack = track
            currentCollection = queue?.collection
            currentSavedPlaylist = queue?.savedPlaylist
        }
        // Lyrics follow the track (Phase 4): the panel displays
        // whatever this loads, or nothing when there is no lyric.
        // (1.0.93) An own track's lyric comes from where the song
        // lives first — Yingxia `loadLyrics`
        // (`App/MusicPlaybackSession.swift:1139`): the server's
        // lyric, or the file's sibling `.lrc` / tags, before any
        // catalog lookup by title and artist. It is fetched here
        // and stashed for the panel's `savedLyrics` baseline, so
        // it shows at once; (1.0.100) the baseline now wins
        // outright — `LyricsStore.load` skips the catalog lookup
        // when a saved/own lyric exists, so the keyword search
        // can no longer replace it (only a mirrored lyric or a
        // fresh online TTML lyric may).
        Task {
            if track.isOwn, let own = await MusicOwnPlayback.lyrics(for: track) {
                ownLyricsKey = LyricsMirrorStore.trackKey(track)
                ownLyricsValue = own
            }
            await lyricsStore?.load(for: track)
        }
        errorKey = nil
        isResolving = true
        hasSynthesizedEnd = false
        endStallTask?.cancel()
        endStallTask = nil
        wasWaitingAtEnd = false
        scrobbleSubmitted = false
        recordedPlay = false
        // A fresh load is a fresh stream: the previous track's
        // probe and channel stream (and any quality switch for
        // it) do not carry over, and recovery starts over.
        currentProbe = nil
        currentResolvedStream = nil
        currentResolved = nil
        currentDegraded = false
        recovery = MusicRecovery()
        deadSourceProviders = []
        deadItemRetriedAlternate = false
        deadItemTriedMatching = false
        currentMountLabel = nil
        qualityTask?.cancel()
        qualityTask = nil
        // (1.0.104, G16) A fresh load holds the background grace
        // until the song sounds, pauses, stops or fails; any
        // watchdog / status KVO from the outgoing item is dropped
        // before the next item is created.
        backgroundGrace.hold()
        cancelStartWatch()
        itemStatusObservation = nil
        // The liked flag follows the track (see toggleLikeCurrentTrack).
        Task { await refreshLikedState() }
        // Video is per-track and explicit: a track change closes
        // the video player (if open) and invalidates a pending
        // video open, so an old track's master URL can never be
        // swapped in under the new track.
        videoOpenGeneration += 1
        videoPresented = false
        mvMedia = nil
        foundMusicVideoTrackId = nil
        foundMusicVideoMedia = nil
        audioItemBeforeVideo = nil
        // (1.0.58) Only this run clears the spinner: a stale load
        // returning at a guard below must not clear a newer load's
        // spinner — and a plain stop clears it in `stop()` itself.
        defer { if playGeneration == run { isResolving = false } }
        // (1.0.106) The song already set on its own player for a
        // crossfade takes over; the one playing fades out under
        // it (Yingxia `loadCurrent` / `takeIncoming`,
        // `MusicPlaybackSession.swift:800-820`).
        if let handoff = takeIncoming(for: track.videoId, at: resumePosition) {
            startHandoff(handoff, track: track, run: run)
            return
        }
        // (1.0.77) A downloaded song plays from its file, with no
        // channel to find — Yingxia `loadCurrent`
        // (`App/MusicPlaybackSession.swift:784-790`):
        // `MusicDownloadLibrary.shared.localSelection(for: track)`,
        // checked before any channel lookup. The queue stays the
        // whole table, so the next song takes the same branch.
        if let selection = localSelection(for: track) {
            // Coda downloadFilter (PlayerService.swift
            // :2694-2705): online a downloaded copy plays
            // first only when it meets the 音源优选 tier;
            // below it the sources are asked (a 母带 slider
            // over a Hi-Res download never resolved at all
            // before). Offline any copy plays. A failed
            // resolve falls back to the file in the catches
            // below.
            let settings = settingsStore?.settings ?? PluginSettings()
            let wanted = SongCacheQuality.tier(
                forRequested: effectiveQualityPreference(settings).requested)
            let served = SongCacheQuality.tier(
                forFormat: selection.probe.probeResult()?.format)
            if !MusicNetworkPath.shared.connected
                || SongCacheQuality.serves(served, wanted) {
                startLocalFile(selection: selection, track: track, resumePosition: resumePosition, run: run)
                return
            }
        }
        // Song cache (Coda cache-first): a complete cached
        // copy at a serving quality plays locally, no resolve.
        // Own tracks keep their own branch below.
        if !track.isOwn, songCacheSettings.isEnabled, let store = songCache() {
            let settings = settingsStore?.settings ?? PluginSettings()
            let requested = (track.effectiveSource == .youtube || track.effectiveSource == .spotify)
                ? "standard"
                : SongCacheQuality.tier(forRequested: effectiveQualityPreference(settings).requested)
            if let hit = try? await store.cachedFile(
                trackKey: SongCacheKey.key(for: track), requestedQuality: requested) {
                guard playGeneration == run else {
                    Task { try? await store.release(hit.leaseID) }
                    return
                }
                startCachedFile(url: hit.url, lease: hit.leaseID, track: track,
                                resumePosition: resumePosition, run: run)
                return
            }
        }
        // (1.0.90) No local file — the song may still be cached
        // as a dead file, or as an entry saved before 1.0.90
        // with no recorded candidate+probe: `localFileURL`
        // refuses both, so the tap falls through to the network
        // below and plays instead of fake-playing.
        // The dead file is deliberately NOT deleted here:
        // Yingxia has no such mechanism — `localSelection`
        // (`MusicDownloads.swift:299-306`) only refuses to
        // select a song without a recorded candidate+probe, and
        // `forgetMissing` (`:157-162`) only forgets entries
        // whose file is GONE. The entry stays on the cache page
        // until the user deletes it or re-downloads over it
        // (the missing probe makes `localFileURL` return nil, so
        // the re-download is no longer skipped as "already
        // cached"). A lazy tap-time delete was in the first
        // 1.0.89 draft and was removed: it was invented, with
        // no Yingxia source.
        do {
            // (1.0.93) An own track plays from where it lives —
            // Yingxia `loadCurrent`
            // (`App/MusicPlaybackSession.swift:840-850`): the
            // cached-download branch above already had its turn,
            // and the own branch runs BEFORE any network resolve —
            // own tracks never go through the catalog resolver.
            // `MusicOwnPlayback.selection` is the server's stream
            // at the quality for this network, or the local file
            // on disk; the mount is the sourced tail below (an
            // `AVURLAsset` mounts a file URL as well as a stream),
            // with the provider's own name as the channel label.
            if track.isOwn {
                let stream: ResolvedSourceStream
                if preparedFor == track.videoId, let ready = preparedOwnStream {
                    stream = ready
                    dropPrepared()
                } else if let found = try await MusicOwnPlayback.selection(for: track) {
                    stream = found
                } else {
                    throw SourceError.noResource
                }
                // (1.0.58) Same generation guard as the branches
                // below (Yingxia `loadCurrent`,
                // `MusicPlaybackSession.swift:906`): stopped or
                // superseded while resolving.
                guard playGeneration == run else { return }
                consecutiveFailures = 0
                resolvedMedia = nil
                resolvedChannelLabel = stream.upstream
                currentDegraded = false
                trustedDuration = track.durationSeconds
                currentPlaybackURL = stream.url
                currentPlaybackHeaders = [:]
                let item = AVPlayerItem(asset: stream.headers.isEmpty ? AVURLAsset(url: stream.url) : AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]))
                // (1.0.86) Watch this item's status and arm the
                // start watchdog (see observeItemStatus /
                // armStartWatch): a resolved-but-dead address must
                // fail loudly instead of faking "playing".
                observeItemStatus(item, run: run)
                let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: stream.url, run: run)
                player.replaceCurrentItem(with: item)
                pruneSongCacheHandles()
                currentTime = 0
                duration = trustedDuration ?? 0
                if !deferred { player.play() }
                armStartWatch(run: run)
                isPlaying = true
                resumeIfNeeded(for: track, at: resumePosition)
                updateNowPlaying()
                fetchArtwork(for: track)
                log("Playing own track \(track.videoId) via \(stream.upstream ?? "own library")")
                return
            }
            switch playSource(for: track) {
            case .youtube, .spotify:
              do {
                let videoId = try await youTubeVideoID(for: track)
                // (1.0.58) Stopped or superseded while resolving:
                // drop the result — never start playback under a
                // stopped track (Yingxia `loadCurrent`,
                // `MusicPlaybackSession.swift:854`: `guard
                // self.generation == run else { return }`).
                guard playGeneration == run else { return }
                // A prepared resolution (1.0.104, G13) skips the
                // InnerTube call entirely: the next song was found
                // while this one ended, and the preparation still
                // holds (`usable(for:)`).
                await awaitPrepared(for: track.videoId)
                guard playGeneration == run else { return }
                let media: ResolvedMedia
                if let ready = prepared.flatMap({ $0.usable(for: track.videoId) ? $0 : nil }),
                   let readyMedia = ready.media {
                    media = readyMedia
                    dropPrepared()
                } else {
                    media = try await AlohaYouTubePlugin.media(videoId: videoId, preferHighQuality: preferHighQuality)
                    guard playGeneration == run else { return }
                }
                consecutiveFailures = 0
                resolvedMedia = media
                currentMountLabel = media.audio.isHLS ? "YouTube HLS" : "YouTube progressive"
                resolvedChannelLabel = nil
                currentDegraded = false
                trustedDuration = media.trueDurationSeconds ?? track.durationSeconds
                currentPlaybackURL = media.audio.url
                currentPlaybackHeaders = [:]
                // Song cache tee: the playing stream itself is
                // written as it fetches — progressive through
                // the resource loader, HLS segments through the
                // loopback proxy. No second download.
                let item = songCacheItem(
                    url: media.audio.url, isHLS: media.audio.isHLS,
                    track: track, requestedQuality: "standard",
                    servedQuality: nil, source: "youtube")
                    ?? AVPlayerItem(url: media.audio.url)
                // (1.0.86) Watch this item's status and arm the
                // start watchdog (see observeItemStatus /
                // armStartWatch): a resolved-but-dead address must
                // fail loudly instead of faking "playing".
                observeItemStatus(item, run: run)
                let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: media.audio.url, run: run)
                player.replaceCurrentItem(with: item)
                pruneSongCacheHandles()
                currentTime = 0
                duration = trustedDuration ?? 0
                if !deferred { player.play() }
                armStartWatch(run: run)
                isPlaying = true
                resumeIfNeeded(for: track, at: resumePosition)
                updateNowPlaying()
                fetchArtwork(for: track)
                log("Playing \(track.videoId) -> \(videoId) (\(media.audio.label), resolved at play time)")
              } catch {
                // YouTube direct first (Jack 2026-12-14): only
                // when it cannot connect does the title get
                // matched against our sources. The resolver's
                // companion lookup does that matching (a
                // YouTube track carries no catalog IDs, so it
                // searches the catalogs by name); its error is
                // the one that surfaces when the fallback also
                // has nothing.
                guard playGeneration == run, !Task.isCancelled else { throw error }
                log("YouTube direct failed for \(track.videoId): \(error); matching by title")
                do {
                    let resolved = try await resolveSourced(track)
                    guard playGeneration == run else { return }
                    startResolved(resolved, track: track, resumePosition: resumePosition, run: run)
                } catch let fallbackError as SourceError {
                    // The fallback's generic noResource masked
                    // why direct failed (plugin missing /
                    // bot-check / network), so the screen said
                    // "这个渠道没有这首歌的音频" for a whole
                    // public playlist (Jack 2026-12-20). When
                    // matching found nothing, the direct
                    // error is the honest one to show.
                    if fallbackError == .noResource || fallbackError == .noChannels {
                        throw error
                    }
                    throw fallbackError
                }
              }
            case .qq, .netease, .kuwo, .migu, .ext:
                await awaitPrepared(for: track.videoId)
                guard playGeneration == run else { return }
                let resolved: ResolvedSource
                if let ready = prepared.flatMap({ $0.usable(for: track.videoId) ? $0 : nil }),
                   let readySource = ready.source {
                    resolved = readySource
                    dropPrepared()
                    resolvedChannelLabel = resolved.stream.upstream
                } else {
                    resolved = try await resolveSourced(track)
                    // (1.0.58) Same guard as the YouTube branch above:
                    // stopped or superseded while resolving.
                    guard playGeneration == run else { return }
                }
                startResolved(resolved, track: track, resumePosition: resumePosition, run: run)
            }
        } catch let error as PlaylistError {
            // (1.0.58) A stopped or superseded load must not count
            // this failure, give up, or advance to the next track
            // (Yingxia `loadCurrent`, `MusicPlaybackSession.swift:859`:
            // the catch path guards the generation too). The
            // counting/advance itself lives in `notePlayFailure`
            // (1.0.85), shared with `handleItemFailed`.
            guard playGeneration == run else { return }
            if let selection = localSelection(for: track) {
                startLocalFile(selection: selection, track: track, resumePosition: resumePosition, run: run)
                return
            }
            errorKey = error.localizationKey
            log("Play failed: \(error)")
            await notePlayFailure(run: run)
        } catch let error as SourceError {
            guard playGeneration == run else { return }
            log("Play failed: \(error)")
            // The channels only ran out of requests: wait for the
            // budget to free up and ask again, instead of skipping
            // the song (Yingxia `MusicQueue.budgetWait`,
            // `MusicQueue.swift:104-111`, #1309). At most
            // `budgetRetries` waits per song, and never past 90 s.
            // During the wait Yingxia shows only the busy notice
            // (`MusicPlaybackSession.songFailed`, :1352-1362), not
            // the error: every channel was already tried inside
            // the selection, so an error line claiming the next
            // channel is being tried would be false for the whole
            // wait (Jack, 2026-12-11). The notice stays up for
            // the wait instead of flashing for three seconds.
            if case .rateLimited(let until) = error,
               let wait = SourceResolver.budgetWait(after: until, retries: budgetRetriesUsed) {
                errorKey = nil
                notice = String(format: L.string("play.budgetWait"), Int(wait.rounded(.up)))
                try? await Task.sleep(for: .seconds(wait))
                guard playGeneration == run, !Task.isCancelled else { return }
                notice = nil
                await playCurrent(resumePosition: resumePosition, budgetRetriesUsed: budgetRetriesUsed + 1)
                return
            }
            if let selection = localSelection(for: track) {
                startLocalFile(selection: selection, track: track, resumePosition: resumePosition, run: run)
                return
            }
            // A detail-carrying error shows its detail (HTTP
            // status, plugin diagnostic): the generic line
            // masked the real reason (Jack 2026-12-20).
            switch error {
            case .invalidResponse(let detail), .network(let detail)
                where !detail.isEmpty:
                errorKey = detail
            default:
                errorKey = error.localizationKey
            }
            // No channels at all, and nothing was even asked: there
            // is nothing to advance to — stop at once (Yingxia
            // `MusicQueue.skipsAfterFailure`). The Channels sheet's
            // rows were refreshed by `resolveSourced` before the
            // throw, so an outcome other than `.notTried` means a
            // channel was asked.
            let stopAtOnce = error == .noChannels && !channelAttempts.contains { $0.outcome != .notTried }
            await notePlayFailure(run: run, stopAtOnce: stopAtOnce)
        } catch {
            guard playGeneration == run else { return }
            // A plugin's own error text (the YouTube direct
            // resolve carries the per-client playability
            // diagnostic) is shown as-is: `L.string` returns
            // an unknown key unchanged, so the literal rides
            // errorKey. The generic line masked why direct
            // play failed (Jack 2026-12-20).
            if let pluginError = error as? AlohaPluginError,
               !pluginError.message.isEmpty {
                errorKey = pluginError.message
            } else {
                errorKey = "play.error"
            }
            log("Play failed: \(error)")
            await notePlayFailure(run: run)
        }
    }

    /// Resolve a sourced track through the channel chain, in
    /// subscription order, skipping channels the user disabled.
    /// Returns the whole selection (stream + probe + candidate):
    /// the player mounts the stream and keeps the probe for a
    /// later per-song quality switch. Throws the last channel's
    /// `SourceError` (or `.noChannels` when nothing could even
    /// be attempted). Either way the Channels sheet's rows are
    /// refreshed from the resolver.
    /// Mount a resolved channel stream: the sourced branch's
    /// tail, shared with the YouTube-direct-failed fallback.
    private func startResolved(_ resolved: ResolvedSource, track: PlaylistTrack,
                               resumePosition: Double?, run: Int) {
        let stream = resolved.stream
        consecutiveFailures = 0
        resolvedMedia = nil
        // The probe is the stream's true length (Yingxia
        // `MusicPlaybackSession.start`, `:892`: `duration
        // = probe.duration ?? track.duration`); the catalog
        // duration is the fallback when the probe could not
        // say (HLS). The probe is also what a later
        // per-song quality switch resumes against.
        currentProbe = resolved.probe
        currentResolvedStream = stream
        currentResolved = resolved
        if !resolved.attempts.isEmpty { channelAttempts = resolved.attempts }
        currentMountLabel = stream.upstream ?? resolved.candidate.provider
        currentDegraded = resolved.degraded
        trustedDuration = resolved.probe?.duration ?? track.durationSeconds
        // Channel streams may need request headers (Migu's
        // referer, Nianxin's user agent): AVURLAsset carries
        // them, a bare AVPlayerItem(url:) cannot.
        let asset: AVURLAsset
        if !stream.headers.isEmpty {
            asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
        } else {
            asset = AVURLAsset(url: stream.url)
        }
        currentPlaybackURL = stream.url
        currentPlaybackHeaders = stream.headers
        // Song cache tee: the stream AVPlayer fetches is the
        // copy that lands in the cache (a `.m3u8` channel
        // stream takes the HLS proxy path).
        let settings = settingsStore?.settings ?? PluginSettings()
        let item = songCacheItem(
            url: stream.url, headers: stream.headers, track: track,
            requestedQuality: SongCacheQuality.tier(
                forRequested: effectiveQualityPreference(settings).requested),
            servedQuality: SongCacheQuality.tier(
                format: resolved.probe?.format, claim: stream.claimedQuality),
            source: stream.upstream)
            ?? AVPlayerItem(asset: asset)
        // (1.0.86) Watch this item's status and arm the
        // start watchdog (see observeItemStatus /
        // armStartWatch): a resolved-but-dead address must
        // fail loudly instead of faking "playing".
        observeItemStatus(item, run: run)
        let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: stream.url, run: run)
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        currentTime = 0
        duration = trustedDuration ?? 0
        if !deferred { player.play() }
        armStartWatch(run: run)
        isPlaying = true
        resumeIfNeeded(for: track, at: resumePosition)
        updateNowPlaying()
        fetchArtwork(for: track)
        log("Playing \(track.videoId) via \(stream.upstream ?? "unknown") (resolved at play time)")
    }

    private func resolveSourced(_ track: PlaylistTrack) async throws -> ResolvedSource {
        do {
            let resolved = try await resolveSourcedTrack(track)
            resolvedChannelLabel = resolved.stream.upstream
            await refreshChannelAttempts()
            return resolved
        } catch {
            await refreshChannelAttempts()
            throw error
        }
    }

    /// Read the resolver's last per-channel outcomes into the
    /// Channels sheet's rows.
    private func refreshChannelAttempts() async {
        let settings = settingsStore?.settings ?? PluginSettings()
        guard let resolver = resolver(for: settings) else { return }
        let attempts = await resolver.lastResolveAttempts()
        // Preparing the next song overwrites the resolver's
        // last attempts; never let another song's rows replace
        // the playing song's.
        if !channelAttempts.isEmpty, let track = currentTrack {
            let ids = Set(track.allSongIDs.values)
            let mine = currentResolved.map { [$0.candidate.songID] } ?? []
            if !attempts.contains(where: { ids.contains($0.songID) || mine.contains($0.songID) }) {
                return
            }
        }
        channelAttempts = attempts
    }

    /// Channels sheet opened with no rows — the song is
    /// playing from cache / a local file / YouTube direct, so
    /// no channel was ever asked. Ask them now (the listener
    /// opened the sheet to switch) and fill the rows; the
    /// playing stream is untouched until a row is tapped.
    func loadChannelAttemptsIfNeeded() async {
        guard channelAttempts.isEmpty, let track = currentTrack,
              !track.isOwn else { return }
        do {
            let resolved = try await resolveSourcedTrack(track)
            guard currentTrack?.videoId == track.videoId else { return }
            if !resolved.attempts.isEmpty {
                channelAttempts = resolved.attempts
            } else {
                await refreshChannelAttempts()
            }
        } catch {
            guard currentTrack?.videoId == track.videoId else { return }
            await refreshChannelAttempts()
        }
    }

    /// Play a channel the viewer picked, at the same second when
    /// it is the same recording (1.0.104, G12): Yingxia
    /// `MusicPlaybackSession.choose`
    /// (`MusicPlaybackSession.swift:654-668`): the picked
    /// candidate is re-resolved, then started at the current
    /// second when the probe says it is the same recording.
    /// The prepared next song (if any) is dropped so the new
    /// choice is actually used. A track with no channel stream
    /// (YouTube / own / local, or a resolver built without a
    /// prober) keeps the old behaviour: the next resolution asks
    /// that provider first and the track restarts.
    func chooseChannel(provider: String,
                              level: AlohaExpectedQualityLevel? = nil,
                              platform: MusicPlatform? = nil,
                              songID: String? = nil,
                              lxToken: LXQuality? = nil) {
        // Coda switchStream guard + page disable
        // (PlayerService.swift:922, PlaybackSourcePicker
        // .swift:131-139): one switch at a time.
        guard let track = queue?.currentTrack, !changingQuality else { return }
        // A non-custom pick ends the custom pin; the check
        // must not stay on a row that no longer plays.
        if lxToken == nil {
            pinnedCustomRowID = nil
            pinnedCustomTrackID = nil
        }
        dropPrepared()
        dropIncoming()
        // A cached/local copy has no currentResolved, but the
        // Channels sheet's row carries its platform + songID:
        // switching from the file to that channel is the
        // sheet's whole job (Jack 2026-12-24: empty sheet, no
        // function). Only a pick with neither a resolved
        // stream nor a named platform fails.
        guard let platform = platform ?? currentResolved?.candidate.platform else {
            // Coda switch failure keeps the playing stream
            // (PlayerService.swift:835-843,961): never
            // restart the song for a failed pick.
            flash(L.string("coda.sourcePicker.switchFailed"))
            return
        }
        let settings = settingsStore?.settings ?? PluginSettings()
        guard let resolver = resolver(for: settings) else { return }
        let preference = level?.preference ?? effectiveQualityPreference(settings)
        let candidate = MusicCandidate(
            route: MusicRoutes.Route(platform, provider),
            songID: songID ?? track.allSongIDs[platform]
                ?? currentResolved?.candidate.songID ?? track.videoId)
        let at = currentTime
        let run = playGeneration
        changingQuality = true
        Task {
            do {
                var chosen = try await resolver.refresh(
                    candidate: candidate, track: track, preference: preference,
                    key: settings.key(for: "hyw"),
                    // An explicit tier row （母带/最佳） is asked
                    // exactly; spatial only rides the slider.
                    preferSpatial: level == nil && preferSpatialAudio,
                    lxToken: lxToken)
                guard self.playGeneration == run else { return }
                self.changingQuality = false
                // Exact tier row (Coda PlayerService
                // .swift:978,1002-1003): a preference ask
                // landing on another tier is a failed
                // pick, not a silent different row. A
                // master claim satisfies hires/master.
                if let level, level != .highest {
                    let claimedLevel = AlohaExpectedQualityLevel
                        .claimed(chosen.stream.claimedQuality)
                    let actualLevel = AlohaExpectedQualityLevel
                        .actual(format: chosen.probe?.format)
                    // Coda labelled: a master ask served at
                    // high resolution is master; a spatial
                    // ask served lossless is the mix (no
                    // channel count in Aloha's probe — the
                    // stated gap). An LX token claim is the
                    // token asked, so it never outranks a
                    // probed tier below it.
                    let served: AlohaExpectedQualityLevel?
                    if claimedLevel == .master,
                       lxToken == nil || actualLevel == .hires {
                        // A plugin's master claim is its
                        // served tier (Jack 2026-12-21); an
                        // LX token claim is only the token
                        // asked, so it needs the 24-bit file.
                        served = .master
                    } else if level == .sky,
                              chosen.probe?.format.isLossless == true {
                        served = .sky
                    } else {
                        served = actualLevel ?? claimedLevel
                    }
                    let exact = served.map {
                        // Master/effect/sky share the top rank
                        // but are different versions: each
                        // row is satisfied only by itself
                        // (DownloadSourceSearch.rank).
                        if level.codaRank == 5 {
                            return $0 == level
                        }
                        return $0.codaRank >= level.codaRank
                            && (level == .lossless || level == .hires
                                || $0 == level)
                    } ?? false
                    guard exact else {
                        self.flash(L.string("coda.sourcePicker.switchFailed"))
                        return
                    }
                }
                chosen = ResolvedSource(
                    stream: chosen.stream, candidate: chosen.candidate, probe: chosen.probe,
                    untried: (self.currentResolved?.untried ?? []).filter { $0 != candidate }, degraded: chosen.degraded,
                    attempts: chosen.attempts)
                // Coda resumeAt: position, unconditional
                // (PlayerService.swift:1045,1085).
                let resumeAt: Double? = at > 1 ? at : nil
                self.switchStream(to: chosen, at: resumeAt, run: run)
                await self.refreshChannelAttempts()
            } catch {
                guard self.playGeneration == run else { return }
                self.changingQuality = false
                // Coda: toast, old stream keeps playing
                // (PlayerService.swift:961,978,1035).
                self.log("Choose channel failed: \(error)")
                self.flash(L.string("coda.sourcePicker.switchFailed"))
            }
        }
    }

    /// Whether this song can be played at another quality: a
    /// channel's stream, not a file or a source's (Yingxia
    /// `MusicPlaybackSession.offersQuality`,
    /// `MusicPlaybackSession.swift:1790-1796`).
    var offersQuality: Bool {
        guard let track = currentTrack,
              let stream = currentResolvedStream, !stream.url.isFileURL else { return false }
        switch track.effectiveSource {
        case .qq, .netease, .kuwo, .migu, .ext: return true
        default: return false
        }
    }

    /// The current channel stream's format, read from the audio
    /// itself (nil when unverified or not a channel stream): the
    /// More menu's Quality row shows its label, or "Quality to
    /// be confirmed".
    var currentQualityFormat: MusicAudioFormat? { currentProbe?.format }

    /// The legacy 音质 tier's slider stop, for seeding a
    /// network that has no stored stop yet (migration only;
    /// nothing reads the removed setting afterwards).
    var migratedExpectedQualityLevel: AlohaExpectedQualityLevel {
        // The removed 音质 tier no longer seeds anything
        // (Jack 2026-12-21: 音源优选是否被之前的音质写死).
        // A network with no stored stop shows/asks 无损
        // until its slider is moved; after that the stored
        // slider alone decides.
        .lossless
    }

    /// Write one network's slider stop only; the other
    /// network's stop is untouched (Jack 2026-12-21).
    func writeExpectedQualitySlider(_ level: AlohaExpectedQualityLevel,
                                    metered: Bool) {
        UserDefaults.standard.set(level.rawValue,
            forKey: metered ? "settings.cellularPlaybackQuality"
                            : "settings.wifiPlaybackQuality")
    }

    /// Pin the other network's slider at the stop it
    /// currently shows when it has no stored stop yet, so
    /// changing this network cannot move it through the
    /// legacy migration fallback.
    func materializeOtherExpectedQualitySlider(thanMetered metered: Bool) {
        guard expectedQuality(metered: !metered) == nil else { return }
        writeExpectedQualitySlider(migratedExpectedQualityLevel,
                                  metered: !metered)
    }

    // MARK: Expected quality (Coda 音源优选 sliders)
    //
    // Persisted under Coda's own keys
    // (SettingsManager.swift:215-219): the Wi-Fi and cellular
    // stops and the spatial-audio preference. The two
    // stops are independent (Jack 2026-12-21) and are the
    // only quality setting left: the 音质 item is gone.

    /// Whether the current network is metered, so the cellular
    /// slider applies (Coda `usesCellularQuality`): an
    /// expensive path — cellular or a phone hotspot.
    var usesCellularQuality: Bool { MusicNetworkPath.shared.expensive }

    func expectedQuality(metered: Bool) -> AlohaExpectedQualityLevel? {
        UserDefaults.standard.string(forKey: metered
            ? "settings.cellularPlaybackQuality"
            : "settings.wifiPlaybackQuality")
            .flatMap(AlohaExpectedQualityLevel.init(rawValue:))
    }

    /// The active network's expected stop, when one is set.
    var activeExpectedQuality: AlohaExpectedQualityLevel? {
        expectedQuality(metered: usesCellularQuality)
    }

    /// Store a slider stop for that network only: the
    /// other network's slider never moves (Jack
    /// 2026-12-21). Nothing else is written — the slider
    /// is the quality setting (Coda
    /// PlaybackPreferenceSections.swift:140-151). The
    /// caller moves the playing song.
    func setExpectedQuality(_ level: AlohaExpectedQualityLevel, metered: Bool) {
        materializeOtherExpectedQualitySlider(thanMetered: metered)
        writeExpectedQualitySlider(level, metered: metered)
        // Anything already resolved for the next song was
        // asked at the old stop; keeping it would play the
        // old tier under the new slider (Jack 2026-12-21:
        // 音源优选没有用到).
        dropPrepared()
        dropIncoming()
    }

    /// 下载音质 (Coda SettingsManager.swift:359-368):
    /// 跟随播放音质 or a fixed tier, under Coda's key.
    var downloadQuality: AlohaDownloadQuality {
        get {
            UserDefaults.standard.string(forKey: "settings.downloadQuality")
                .flatMap(AlohaDownloadQuality.init(rawValue:)) ?? .followPlayback
        }
        set {
            UserDefaults.standard.set(newValue.rawValue,
                                      forKey: "settings.downloadQuality")
        }
    }

    /// One download-all choice's tier, while its songs are
    /// still queued or resolving (Coda DownloadQualityMenu,
    /// TrackDownloadButton.swift:138-157: a choice applies
    /// to this download only and leaves the setting alone).
    var downloadQualityOverride: AlohaExpectedQualityLevel?

    /// The stop new downloads ask for: the override, else
    /// the fixed 下载音质， else the active slider — with
    /// 最高 capped at Hi-Res, as Coda's
    /// preferredDownloadQuality caps always-highest
    /// (SettingsManager.swift:364-368).
    var downloadQualityLevel: AlohaExpectedQualityLevel {
        if let downloadQualityOverride { return downloadQualityOverride }
        if let fixed = downloadQuality.fixedLevel { return fixed }
        let active = activeExpectedQuality ?? migratedExpectedQualityLevel
        return active == .highest ? .hires : active
    }

    /// 优先全景声 (Coda `settings.preferSpatialAudio`):
    /// wired through effectiveQualityPreference ->
    /// MusicQualityPreference.spatial ranking.
    var preferSpatialAudio: Bool {
        get { UserDefaults.standard.bool(forKey: "settings.preferSpatialAudio") }
        set { UserDefaults.standard.set(newValue, forKey: "settings.preferSpatialAudio") }
    }

    /// 音源模式 (Coda PlaybackSourceMode,
    /// SettingsManager.swift:117-147; section
    /// PlaybackPreferenceSections.swift:6-38): auto asks
    /// official plugin channels and custom (LX/ext)
    /// sources, official only the former, custom only
    /// the latter. Persisted under Coda's key.
    var playbackSourceMode: AlohaPlaybackSourceMode {
        get {
            UserDefaults.standard.string(forKey: "settings.playbackSourceMode")
                .flatMap(AlohaPlaybackSourceMode.init(rawValue:)) ?? .auto
        }
        set {
            UserDefaults.standard.set(newValue.rawValue,
                                      forKey: "settings.playbackSourceMode")
            cachedResolver = nil
        }
    }

    /// Whether any custom (LX) source is enabled; the
    /// mode section shows only then, or to undo a
    /// custom-only setting (PlaybackSourcePicker
    /// .swift:86-88).
    var hasEnabledCustomSources: Bool {
        lxSources?.sources.contains { $0.enabled } ?? false
    }

    /// One custom source's declared platform/tier rows
    /// (DownloadSourcePicker.swift:88-175
    /// CustomSourceSections): one section per enabled
    /// LX source, one row per platform and declared
    /// tier. Unqueried until the user asks.
    struct CustomSourceRow: Identifiable {
        let provider: String
        let platform: MusicPlatform
        let quality: LXQuality
        /// The pin naming source + platform + asked token
        /// (Coda CustomSourcePin, DownloadSourceSearch
        /// .swift:6-11): the row's identity, its check and
        /// its recorded answer all key by this, never by
        /// provider alone.
        var id: String { "\(provider)|\(platform.rawValue)|\(quality.rawValue)" }
        /// The tier the token asks for (LXQualityToken.tier,
        /// LXQualityToken.swift:41-56).
        var level: AlohaExpectedQualityLevel {
            switch quality {
            case .q128k: return .standard
            case .q192k: return .higher
            case .q320k: return .exhigh
            case .flac: return .lossless
            case .flac24bit, .q24bit, .hires: return .hires
            case .jyeffect: return .effect
            case .spatial, .sky, .atmos, .atmosPlus: return .sky
            case .master, .jymaster: return .master
            }
        }
        var preference: MusicQualityPreference {
            switch level {
            case .standard: return .standard
            case .higher: return .higher
            case .exhigh: return .high
            case .lossless: return .losslessPreferred
            case .hires: return .hires
            case .effect: return .effect
            case .sky: return .spatial
            case .master, .highest: return .master
            }
        }
    }
    struct CustomSourceSection: Identifiable {
        let id: String
        let name: String
        let rows: [CustomSourceRow]
    }
    var customSourceSections: [CustomSourceSection] {
        // Platforms the script declares and the song can be
        // found on, the track's own first, then Coda's
        // searchable order wy/tx/kg/kw/mg/qs
        // (CustomAudioSource.platforms,
        // CustomAudioSource.swift:430-441;
        // searchablePlatforms :17). Aloha has no kg/qs
        // catalog, so those platforms list no rows — a
        // stated gap, not a filled one. Tiers highest
        // first, each token once in the script's own word
        // (DownloadSourceSearch.tokens,
        // DownloadSourceSearch.swift:372-376;
        // LXQualityToken.effective).
        let searchable: [MusicPlatform] = [.netease, .qq, .kuwo, .migu]
        let own = currentTrack.flatMap {
            MusicPlatform(rawValue: $0.effectiveSource.rawValue)
        }
        let platforms = (own.map { [$0] } ?? [])
            + searchable.filter { $0 != own }
        return (lxSources?.sources ?? []).filter(\.enabled).map { source in
            var rows: [CustomSourceRow] = []
            for platform in platforms {
                guard let key = LXSourceKey.key(for: platform) else { continue }
                let declared = source.declaredQualities(for: key)
                let tokens = LXQuality.effective(declared)
                // LX's basic four when it lists none Coda
                // knows (DownloadSourceSearch.tokens).
                let shown = (tokens.isEmpty && !declared.isEmpty)
                    ? LXQuality.basicTokens : tokens
                for quality in shown.reversed() {
                    rows.append(CustomSourceRow(
                        provider: "lx:\(source.id)", platform: platform, quality: quality))
                }
            }
            return CustomSourceSection(id: source.id, name: source.info.name, rows: rows)
        }
    }

    // MARK: - Custom pin + recorded answers
    // (Coda CustomSourceResults, CustomSourceResults
    // .swift:12-60: what one script answered for one
    // platform and tier of a song, kept in memory for
    // every reader, so a request is never sent twice for
    // the same answer and the page opens without asking
    // anything. Addresses expire within minutes and are
    // not written to disk.)

    /// How long an answer is reused (addressLifetime /
    /// failureLifetime, CustomSourceResults.swift:15-18).
    private static let customAnswerLifetime: TimeInterval = 10 * 60
    /// Records kept at most (capacity, :19-20).
    private static let customAnswerCapacity = 500

    struct CustomRowAnswer {
        let claim: String?
        let detail: String
        let heldTitle: String
        /// The tier the found file holds (Coda
        /// DownloadCandidateResult.Found.quality).
        let heldLevel: AlohaExpectedQualityLevel
        let byteCount: Int64?
        /// The resolved stream itself, so picking the row
        /// reuses the address already on record instead of
        /// asking again (CustomAudioSource.resolve,
        /// DownloadSourceSearch.swift:359-379).
        let resolved: ResolvedSource
        let at: Date
    }
    private var customAnswers: [String: CustomRowAnswer] = [:]
    private var customFailures: [String: (reason: String, at: Date)] = [:]
    /// The pin the current song is playing from (Coda
    /// pinnedSource, PlaybackSourcePicker.swift:454-458;
    /// CustomSourceResults.choose/lastChosen).
    private(set) var pinnedCustomRowID: String?
    private var pinnedCustomTrackID: String?

    private func customAnswerKey(_ row: CustomSourceRow) -> String? {
        guard let track = currentTrack else { return nil }
        // Song identity as Coda keys it: title, artists,
        // duration seconds (CustomSourceResults.song,
        // CustomSourceResults.swift:62-64), then the pin.
        let song = "\(track.title)|\(track.artist ?? "")|\(Int(track.durationSeconds ?? 0))"
        return song + "|" + row.id
    }

    /// The fresh recorded answer for a row, if there is
    /// one (CustomSourceResults.outcome/found, :72-90).
    func recordedCustomAnswer(_ row: CustomSourceRow)
        -> CustomRowAnswer? {
        guard let key = customAnswerKey(row),
              let answer = customAnswers[key] else { return nil }
        guard Date().timeIntervalSince(answer.at)
            < Self.customAnswerLifetime else {
            customAnswers[key] = nil
            return nil
        }
        return answer
    }

    /// The fresh recorded failure for a row, if there is
    /// one (failureLifetime, :17-18).
    func recordedCustomFailure(_ row: CustomSourceRow) -> String? {
        guard let key = customAnswerKey(row),
              let failure = customFailures[key] else { return nil }
        guard Date().timeIntervalSince(failure.at)
            < Self.customAnswerLifetime else {
            customFailures[key] = nil
            return nil
        }
        return failure.reason
    }

    private func recordCustomAnswer(_ row: CustomSourceRow,
                                    _ answer: CustomRowAnswer) {
        guard let key = customAnswerKey(row) else { return }
        customAnswers[key] = answer
        customFailures[key] = nil
        if customAnswers.count > Self.customAnswerCapacity {
            let excess = customAnswers.count
                - Self.customAnswerCapacity
            for old in customAnswers.sorted(by: {
                $0.value.at < $1.value.at
            }).prefix(excess).map(\.key) {
                customAnswers[old] = nil
            }
        }
    }

    private func recordCustomFailure(_ row: CustomSourceRow,
                                     reason: String) {
        guard let key = customAnswerKey(row) else { return }
        customFailures[key] = (reason, Date())
        customAnswers[key] = nil
    }

    /// Whether this exact pin is the one playing (Coda
    /// candidateRow: row.pin == currentPin,
    /// DownloadSourcePicker.swift:126). The recorded pin
    /// decides; a stream that arrived by the general race
    /// names its token in the attempt's claim, which is
    /// the same pin spelled out.
    func isPinnedCustomRow(_ row: CustomSourceRow) -> Bool {
        guard !isPlayingLocalFile,
              pinnedCustomTrackID == currentTrack?.videoId,
              let pinned = pinnedCustomRowID else { return false }
        return pinned == row.id
    }

    func pinCustomRow(_ row: CustomSourceRow) {
        pinnedCustomRowID = row.id
        pinnedCustomTrackID = currentTrack?.videoId
    }

    /// Ask one custom row; returns its claim plus the
    /// detail line and held-tier title in Coda's words
    /// (DownloadSourcePicker.detail, :146-167: 档名 ·
    /// 约kbps · 格式 · 大小 · 秒数， the title dropped
    /// when the file holds less than asked, that case
    /// told in the red warning instead).
    ///
    /// The row is a pin: the script is asked that exact
    /// token (Coda ask(pin), DownloadSourceSearch
    /// .swift:323-347), and a fresh recorded answer is
    /// reused without asking again
    /// (CustomSourceResults.outcome, :72-83). A failure
    /// is recorded the same way, so reopening the page
    /// shows it instead of re-asking every row.
    func queryCustomRow(_ row: CustomSourceRow) async throws
        -> (claim: String?, detail: String, heldTitle: String) {
        if let recorded = recordedCustomAnswer(row) {
            return (recorded.claim, recorded.detail,
                    recorded.heldTitle)
        }
        guard let track = currentTrack else {
            throw SourceError.noResource
        }
        return try await queryCustomRow(row, for: track)
    }

    /// The same row ask for a song that is not playing — the
    /// download source picker's rows (DownloadSourcePicker
    /// .swift:110-145: tapping an unasked row asks it, one
    /// request). A platform the song has no ID for is matched
    /// into its catalog first, as the platform catalogue does
    /// (`loadPlatformCatalogue` widenedTrack).
    func queryCustomRow(_ row: CustomSourceRow, for track: PlaylistTrack) async throws
        -> (claim: String?, detail: String, heldTitle: String) {
        let settings = settingsStore?.settings ?? PluginSettings()
        guard let resolver = resolver(for: settings) else { throw SourceError.noChannels }
        var track = track
        if track.allSongIDs[row.platform] == nil,
           let wider = await resolver.widenedTrack(track) {
            track = wider
        }
        guard let songID = track.allSongIDs[row.platform] else {
            throw SourceError.noResource
        }
        let candidate = MusicCandidate(
            route: MusicRoutes.Route(row.platform, row.provider), songID: songID)
        let started = Date()
        let found: ResolvedSource
        do {
            found = try await resolver.refresh(
                candidate: candidate, track: track, preference: row.preference,
                key: settings.key(for: "hyw"), lxToken: row.quality)
        } catch {
            recordCustomFailure(row, reason: L.errorText(error))
            throw error
        }
        let elapsed = Date().timeIntervalSince(started)
        // Channel attempts describe the playing song only; a
        // download picker's ask must not rewrite them.
        if currentTrack?.videoId == track.videoId {
            await refreshChannelAttempts()
        }
        // The tier the file holds (Coda labelled,
        // CustomAudioSource.swift:501-513): a master
        // request served at high resolution is the master
        // tier; served below that it is what it is, never
        // the token's name. A spatial token served as a
        // surround file is the mix; a stereo file is the
        // script stepping down. Aloha's probe carries no
        // channel count, so a spatial claim stands only
        // when the file is lossless — the stated gap.
        let claimed = AlohaExpectedQualityLevel
            .claimed(found.stream.claimedQuality)
        let actual = AlohaExpectedQualityLevel
            .actual(format: found.probe?.format)
        let held: AlohaExpectedQualityLevel
        if row.level == .master, actual == .hires {
            held = .master
        } else if row.level == .sky,
                  found.probe?.format.isLossless == true {
            held = .sky
        } else {
            held = actual ?? claimed ?? row.level
        }
        let duration = found.probe?.duration ?? track.durationSeconds
        var kbps: Double?
        if let bytes = found.probe?.byteLength, bytes > 0,
           let duration, duration > 0 {
            kbps = Double(bytes) * 8 / duration / 1000
        } else if let rate = found.probe?.format.bitrate {
            kbps = Double(rate)
        }
        var heldTitle = held.title
        if let kbps, kbps > 0 {
            let rounded = String(format: "%.1f", kbps)
            let text = rounded.hasSuffix(".0")
                ? String(rounded.dropLast(2)) : rounded
            heldTitle += " · " + L.string("coda.sourcePicker.approx")
                + text + " kbps"
        }
        var parts = [heldTitle]
        if let codec = found.probe?.format.codec, codec != .unknown {
            parts.append(codec.rawValue.uppercased())
        }
        if let bytes = found.probe?.byteLength, bytes > 0 {
            parts.append(ByteCountFormatter.string(
                fromByteCount: Int64(bytes), countStyle: .file))
        }
        if elapsed > 0 {
            parts.append(String(
                format: L.string("coda.sourcePicker.seconds"), elapsed))
        }
        if held.codaRank < row.level.codaRank {
            parts.removeFirst()
        }
        let answer = CustomRowAnswer(
            claim: found.stream.claimedQuality,
            detail: parts.joined(separator: " · "),
            heldTitle: heldTitle, heldLevel: held,
            byteCount: found.probe?.byteLength.map(Int64.init),
            resolved: found, at: Date())
        recordCustomAnswer(row, answer)
        return (answer.claim, answer.detail, answer.heldTitle)
    }

    /// Pick a custom row (Coda choose(.custom(pin)) ->
    /// CustomAudioSource.resolve, DownloadSourceSearch
    /// .swift:359-379): the address already on record
    /// while it is fresh, else one request for that pin.
    /// The pin is recorded as the one playing, so the
    /// check lands on this row alone.
    func chooseCustomRow(_ row: CustomSourceRow) {
        guard let track = currentTrack, !changingQuality else { return }
        pinCustomRow(row)
        if let recorded = recordedCustomAnswer(row) {
            dropPrepared()
            dropIncoming()
            let at = currentTime
            switchStream(to: recorded.resolved,
                         at: at > 1 ? at : nil, run: playGeneration)
            Task { await refreshChannelAttempts() }
            return
        }
        chooseChannel(provider: row.provider, level: row.level,
                      platform: row.platform, lxToken: row.quality)
    }

    /// 查询其余 (PlaybackSourcePicker.swift:119-127):
    /// ask every custom row not yet answered, stopping
    /// per platform once a usable tier is found.
    func queryRemainingCustomRows(_ rows: [CustomSourceRow]) async {
        var satisfied: Set<String> = []
        for row in rows {
            let key = "\(row.provider)|\(row.platform.rawValue)"
            if satisfied.contains(key) { continue }
            if (try? await queryCustomRow(row)) != nil { satisfied.insert(key) }
        }
    }

    /// Ask every platform's channels tier by tier, so
    /// each platform section lists its full tier table
    /// (Coda loadPlatforms/loadOfficial on open,
    /// PlaybackSourcePicker.swift:241-360; Jack
    /// 2026-12-21 逐档真问、有答才列）. Per platform and
    /// tier, channels are asked in order until one
    /// answers that tier; an answer at another tier is
    /// recorded at its real tier and the hunt for the
    /// asked tier continues. Answers publish as they
    /// land. Cached per track so reopening the sheet
    /// does not burn channel budgets again.
    func loadPlatformCatalogue() async {
        guard let current = currentTrack else { return }
        var track = current
        // Coda reloads on every open
        // (PlaybackSourcePicker.swift:145-147,605-608):
        // a cached table never refreshes after login
        // changes, and a cancelled half-table must not
        // pin itself as done.
        if platformTierTrackID != track.videoId {
            platformTierTrackID = track.videoId
            platformTierAnswers = []
            platformTierLoadDone = false
        }
        guard !isLoadingPlatformTiers else { return }
        let settings = settingsStore?.settings ?? PluginSettings()
        guard let resolver = resolver(for: settings) else { return }
        isLoadingPlatformTiers = true
        defer {
            isLoadingPlatformTiers = false
            if platformTierTrackID == track.videoId, !Task.isCancelled {
                platformTierLoadDone = true
            }
        }
        let attemptsSnapshot = channelAttempts
        // No-ID platforms: companion-match the song into
        // the catalogs it lacks an ID for first, so those
        // sections ask tiers too instead of grey-lining.
        if [MusicPlatform.qq, .netease, .kuwo, .migu]
            .contains(where: { track.allSongIDs[$0] == nil }),
           let wider = await resolver.widenedTrack(track),
           platformTierTrackID == track.videoId {
            track = wider
        }
        // Groups to ask: each catalog platform the song
        // has an ID for (its channels), plus each
        // extension platform serving the song (its own
        // provider, e.g. Apple Music).
        struct Group { let platform: MusicPlatform; let songID: String; var providers: [String] }
        var groups: [Group] = []
        func addGroup(platform: MusicPlatform, songID: String, providers: [String]) {
            var seen: Set<String> = []
            let unique = providers.filter { !$0.hasPrefix("lx:") && seen.insert($0).inserted }
            guard !unique.isEmpty else { return }
            if let index = groups.firstIndex(where: { $0.platform == platform && $0.songID == songID }) {
                for provider in unique where !groups[index].providers.contains(provider) {
                    groups[index].providers.append(provider)
                }
            } else {
                groups.append(Group(platform: platform, songID: songID, providers: unique))
            }
        }
        for platform in [MusicPlatform.qq, .netease, .kuwo, .migu] {
            guard let songID = track.allSongIDs[platform] else { continue }
            addGroup(platform: platform, songID: songID,
                     providers: channelAttempts.filter { $0.platform == platform }.map(\.provider)
                        + officialChannelIDs)
        }
        for attempt in channelAttempts where attempt.platform == .ext {
            addGroup(platform: .ext, songID: attempt.songID, providers: [attempt.provider])
        }
        // Browsing platforms the song is not from: match
        // it there by title/artist (same pick playback's
        // cross-platform fallback uses), remember the
        // matched song, and ask its tiers on the .ext
        // route — grey line only when truly no match.
        let knownExt = Set(groups.filter { $0.platform == .ext }
            .flatMap(\.providers))
        // Match browsing platforms in parallel (Coda
        // loadPlatforms task group, PlaybackSourcePicker
        // .swift:368-390): serial searches made the
        // sheet crawl before any tier showed.
        let toMatch = AlohaPluginManager.shared.browsingPlatforms.filter {
            !knownExt.contains("plugin:\($0.provider)") && $0.provider != "youtube"
        }
        let keyword = AlohaPluginStreamProvider.searchKeyword(track: track)
        let matched = await withTaskGroup(
            of: (String, AlohaPluginSong?).self
        ) { group in
            for platform in toMatch {
                group.addTask {
                    let songs = try? await AlohaPluginManager.shared
                        .searchSongs(provider: platform.provider,
                                     keyword: keyword, limit: 10)
                    return (platform.provider,
                            songs.flatMap { AlohaPluginStreamProvider.bestMatch($0, track: track) })
                }
            }
            var out: [(String, AlohaPluginSong?)] = []
            for await pair in group { out.append(pair) }
            return out
        }
        guard platformTierTrackID == track.videoId else { return }
        for (provider, match) in matched {
            guard let match else { continue }
            AlohaPluginSongRegistry.shared.remember([match])
            addGroup(platform: .ext,
                     songID: provider + "\u{1}" + match.id,
                     providers: ["plugin:\(provider)"])
        }
        // Fast path (Coda qualityOptions, Jack
        // 2026-12-21): one plugin call returns the
        // whole tier table, master included, for every
        // platform in parallel — instant rows and best
        // picks the highest （母带）. Groups answered
        // this way skip tier-by-tier probing entirely;
        // only groups with no plugin table probe below.
        var tableDone: Set<String> = []
        let tableGroups = groups
        await withTaskGroup(
            of: (Int, String,
                 [(level: AlohaExpectedQualityLevel,
                   title: String?, restriction: String?,
                   actualLevel: AlohaExpectedQualityLevel?)]).self
        ) { group in
            for (index, entry) in tableGroups.enumerated() {
                for provider in entry.providers where provider.hasPrefix("plugin:") {
                    let sourceID = String(provider.dropFirst("plugin:".count))
                    group.addTask { @MainActor in
                        guard let platform = AlohaPluginManager.shared
                                .platform(forSource: sourceID) else {
                            return (index, provider, [])
                        }
                        let bareID = entry.platform == .ext
                            ? String(entry.songID.split(separator: "\u{1}", maxSplits: 1).last ?? "")
                            : entry.songID
                        let song = AlohaPluginSongRegistry.shared
                            .song(provider: sourceID, id: bareID)
                            ?? AlohaPluginSong(
                                id: bareID, title: track.title,
                                artists: track.artist ?? "",
                                album: track.album ?? "", coverURL: nil,
                                duration: track.durationSeconds ?? 0,
                                fee: 0, data: [:], provider: sourceID)
                        let levels = await platform.qualityOptionLevels(song: song)
                            .compactMap { option in
                                AlohaExpectedQualityLevel.claimed(option.quality)
                                    .map { (level: $0, title: option.title,
                                            restriction: option.restriction,
                                            actualLevel: AlohaExpectedQualityLevel
                                                .claimed(option.actual)) }
                            }
                        return (index, provider, levels)
                    }
                }
            }
            // Publish each platform's table the moment it
            // lands (Coda loadPlatforms, PlaybackSourcePicker
            // .swift:368-390): collecting every table first
            // left the sheet blank until the slowest plugin
            // answered (Jack 2026-12-21).
            for await (index, provider, levels) in group
            where !levels.isEmpty {
                guard platformTierTrackID == track.videoId else { continue }
                let entry = tableGroups[index]
                tableDone.insert("\(entry.platform.rawValue)|\(entry.songID)")
                for option in levels {
                    let answer = PlatformTierAnswer(
                        provider: provider, platform: entry.platform,
                        songID: entry.songID, level: option.level,
                        title: option.title,
                        restriction: option.restriction,
                        actualLevel: option.actualLevel)
                    if !platformTierAnswers.contains(where: { $0.id == answer.id }) {
                        platformTierAnswers.append(answer)
                    }
                }
            }
        }
        guard platformTierTrackID == track.videoId else { return }
        // The playing channel first in its group, so the
        // playing tier is confirmed before the rest.
        let playingProvider = channelAttempts.first {
            if case .succeeded = $0.outcome { return true }
            return false
        }?.provider
        // 较高 asked too (Jack 2026-12-21): the higher
        // preference ranks nearest 192k
        // (SourceResolver.swift:1081), so a real 192k
        // answer lists as its own row; a 320k answer to
        // the higher ask records at 极高 and the hunt
        // continues, never relabelled.
        // Hires/master asked too: channels answering
        // master only when asked jymaster otherwise
        // never list a master row (Coda one-call table
        // ScriptAudioSource.swift:52-66).
        let tiers: [(AlohaExpectedQualityLevel, MusicQualityPreference)] = [
            (.standard, .standard), (.higher, .higher),
            (.exhigh, .high), (.lossless, .losslessPreferred),
            (.hires, .hires), (.master, .master),
        ]
        for group in groups where !tableDone.contains("\(group.platform.rawValue)|\(group.songID)") {
            let providers = group.providers.sorted {
                ($0 == playingProvider ? 0 : 1) < ($1 == playingProvider ? 0 : 1)
            }
            for (asked, preference) in tiers {
                if platformTierAnswers.contains(where: {
                    $0.platform == group.platform && $0.songID == group.songID && $0.level == asked
                }) { continue }
                for provider in providers {
                    guard platformTierTrackID == track.videoId else { return }
                    let candidate = MusicCandidate(
                        route: MusicRoutes.Route(group.platform, provider), songID: group.songID)
                    guard let found = try? await resolver.refresh(
                        candidate: candidate, track: track, preference: preference,
                        key: settings.key(for: "hyw")) else { continue }
                    guard platformTierTrackID == track.videoId else { return }
                    // A 母带 claim outranks the probed
                    // format, as in currentQualityLevel:
                    // the file only ever probes Hi-Res
                    // (24 bit), so actual-first recorded
                    // every probed 母带 answer as Hi-Res
                    // and the platform section never had
                    // a 母带 row for the check to land on
                    // while 当前行 read QQ音乐 · 母带
                    // (Jack 2026-12-21).
                    let claimed = AlohaExpectedQualityLevel
                        .claimed(found.stream.claimedQuality)
                    let level = claimed == .master ? .master
                        : AlohaExpectedQualityLevel.actual(format: found.probe?.format)
                        ?? claimed
                        ?? asked
                    let answer = PlatformTierAnswer(
                        provider: provider, platform: group.platform,
                        songID: group.songID, level: level)
                    if !platformTierAnswers.contains(where: { $0.id == answer.id }) {
                        platformTierAnswers.append(answer)
                    }
                    // Asked tier answered (a Hi-Res/母带
                    // answer satisfies the 无损 ask); an
                    // answer at another tier is recorded
                    // above and the next channel is asked.
                    if level == asked
                        || (asked == .lossless && (level == .hires || level == .master))
                        || (asked == .hires && level == .master) {
                        break
                    }
                }
            }
        }
        // Tier probing overwrote the resolver's attempt
        // rows; the sheet's playing row reads the
        // pre-probe attempts, so restore them.
        if !attemptsSnapshot.isEmpty { channelAttempts = attemptsSnapshot }
    }

    /// A local copy of the current song (Coda local
    /// section, PlaybackSourcePicker.swift:148-232):
    /// the downloaded file and/or the cached file.
    struct LocalCopy: Identifiable {
        let id: String
        let url: URL
        let isCached: Bool
        let level: AlohaExpectedQualityLevel?
        let formatLabel: String?
    }
    /// Refreshed by `refreshLocalCopies()` when the source
    /// picker opens: the cached copy lives behind the
    /// `SongCacheStore` actor, so it cannot be read from a
    /// synchronous computed property (Build #439).
    private(set) var localCopies: [LocalCopy] = []
    func refreshLocalCopies() async {
        guard let track = currentTrack else { localCopies = []; return }
        var copies: [LocalCopy] = []
        if let selection = localSelection(for: track) {
            copies.append(LocalCopy(
                id: "downloaded", url: selection.url, isCached: false,
                level: AlohaExpectedQualityLevel.actual(format: selection.probe.probeResult()?.format),
                formatLabel: selection.probe.probeResult()?.format.label))
        }
        if let store = songCache(),
           let entry = try? await store.storedEntry(trackKey: SongCacheKey.key(for: track)),
           entry.fileURL != copies.first?.url {
            let tier = entry.metadata.servedQuality ?? entry.metadata.requestedQuality
            copies.append(LocalCopy(
                id: "cached", url: entry.fileURL, isCached: true,
                level: AlohaExpectedQualityLevel(rawValue: tier == "jymaster" ? "master" : tier),
                formatLabel: entry.metadata.source))
        }
        guard currentTrack?.videoId == track.videoId else { return }
        localCopies = copies
    }
    func isPlayingLocal(_ copy: LocalCopy) -> Bool {
        currentPlaybackURL == copy.url
    }
    /// Playing a local file (downloaded/cached), known
    /// before localCopies refresh: Coda's platform
    /// check guards on playsDownloadedCopy /
    /// playsCachedCopy (PlaybackSourcePicker.swift
    /// :363-375), so no platform row is checked or
    /// injected while a local copy plays.
    var isPlayingLocalFile: Bool {
        currentPlaybackURL?.isFileURL == true
    }
    /// Switch playback to a local copy at the current
    /// position (Coda choose(.downloaded/.cached)).
    func chooseLocal(_ copy: LocalCopy) {
        guard let track = currentTrack, !isPlayingLocal(copy),
              !changingQuality else { return }
        changingQuality = true
        let at = currentTime
        if copy.isCached, let store = songCache() {
            // storedEntry/retain are actor-isolated on
            // SongCacheStore (Build #439): hop, then re-check
            // the track is still current before mounting.
            Task { @MainActor in
                guard let entry = try? await store.storedEntry(
                        trackKey: SongCacheKey.key(for: track)) else { return }
                let lease = await store.retain(entry)
                guard currentTrack?.videoId == track.videoId,
                      !isPlayingLocal(copy) else {
                    changingQuality = false
                    try? await store.release(lease)
                    return
                }
                dropPrepared(); dropIncoming()
                changingQuality = false
                startCachedFile(url: entry.fileURL, lease: lease,
                                track: track,
                                resumePosition: at > 1 ? at : nil,
                                run: playGeneration)
            }
        } else if let selection = localSelection(for: track) {
            dropPrepared(); dropIncoming()
            changingQuality = false
            startLocalFile(selection: selection, track: track,
                           resumePosition: at > 1 ? at : nil,
                           run: playGeneration)
        } else {
            changingQuality = false
        }
    }

    /// Measured bitrate of what is playing, kbps
    /// (Coda currentBitrate, PlaybackSourcePicker
    /// .swift:520-534): probed format first, else the
    /// local/cache file size over duration.
    var currentMeasuredBitrateKbps: Int? {
        if let rate = currentProbe?.format.bitrate { return rate }
        guard duration > 0, let url = currentPlaybackURL, url.isFileURL,
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber
        else { return nil }
        return Int((size.doubleValue * 8 / duration / 1000).rounded())
    }
    /// Coda PlaybackBitrate.average/byteCount
    /// (PlaybackBitrate.swift:17-38), measured by the
    /// 音源优选 page on open (measureBitrate,
    /// PlaybackSourcePicker.swift:474-487): a remote
    /// stream's size from a one-byte range, over the
    /// duration. The probe alone never carried it for
    /// Apple Music, so 当前行 showed 母带 · 24 bit where
    /// Coda shows 母带 · 837 kbps (Jack 2026-12-21).
    func measureCurrentBitrateKbps() async -> Int? {
        if let rate = currentMeasuredBitrateKbps { return rate }
        guard duration > 0, let url = currentPlaybackURL,
              !url.isFileURL else { return nil }
        var request = URLRequest(url: url)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        for (field, value) in currentPlaybackHeaders {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 6
        let session = URLSession(configuration: config)
        guard let (bytes, response) = try? await session.bytes(for: request)
        else { return nil }
        bytes.task.cancel()
        guard let http = response as? HTTPURLResponse else { return nil }
        let total: Int64?
        if http.statusCode == 206 {
            total = http.value(forHTTPHeaderField: "Content-Range")?
                .split(separator: "/").last.flatMap { Int64($0) }
        } else {
            total = http.statusCode == 200 && http.expectedContentLength > 0
                ? http.expectedContentLength : nil
        }
        guard let total, total > 0 else { return nil }
        return Int((Double(total) * 8 / duration / 1000).rounded())
    }
    /// The tier the playing file's measured bitrate
    /// allows when it is below the named tier (Coda
    /// AudioQualityOption.bitrateCeiling, Models
    /// .swift:801-813, checked :787-790): a "lossless"
    /// stream averaging 320 kbps is not lossless, and a
    /// "320k" one averaging 128 kbps is not 320k. A
    /// lossless claim at or above 360 kbps is not
    /// second-guessed — a FLAC's resolution needs its
    /// header, so lossless and Hi-Res are not told apart
    /// here. Nil when the file holds its tier.
    var currentQualityWarningLevel: AlohaExpectedQualityLevel? {
        guard let level = currentQualityLevel,
              let kbps = currentMeasuredBitrateKbps, kbps > 0
        else { return nil }
        let lossless = level.codaRank
            >= AlohaExpectedQualityLevel.lossless.codaRank
        if lossless, kbps >= 360 { return nil }
        // AudioQualityCheck.lossyTier (AudioQualityCheck
        // .swift:10-17).
        let tier: AlohaExpectedQualityLevel = kbps <= 128
            ? .standard : kbps <= 192 ? .higher : .exhigh
        return tier.codaRank < level.codaRank ? tier : nil
    }

    /// What a resolve asks for: the active network's
    /// 音源优选 slider stop, and nothing else (Jack
    /// 2026-12-21: 音质项去除，全用 Coda 音源优选）. A
    /// network with no stored stop yet is seeded once
    /// from the removed 音质 tier (Coda
    /// SettingsManager.swift:505-512), after which the
    /// slider alone decides — the old 仅无损 tier used to
    /// override a 最高 slider here, so 母带 was never
    /// asked for while Coda, same plugin and song,
    /// played it.
    func effectiveQualityPreference(_ settings: PluginSettings) -> MusicQualityPreference {
        // 优先全景声 is a separate flag, never the expected
        // tier itself (Coda QualityRace.Goal.current,
        // AudioSourceResolver.swift:370-380: wanted is the
        // slider tier, spatial rides beside it; official()
        // PlaybackSourceResolver.swift:126-133 asks sky alone
        // first and only a true sky answer wins, else the
        // slider's own request decides). Returning .spatial
        // here asked every channel for "sky" instead of
        // "jymaster" under 最高， so a plugin holding 母带
        // answered Hi-Res and 母带 never played while Coda,
        // same plugin/song, played 母带 (Jack 2026-12-21).
        // Callers pass preferSpatialAudio to the resolver
        // beside this preference.
        _ = settings
        // 音源优选 only: the removed 音质 tier
        // (settings.audioQuality) is never read here, not
        // even to seed a network with no stored stop
        // (Jack 2026-12-21). Unstored = 无损, the stop
        // both sliders show until moved.
        return (activeExpectedQuality ?? .lossless).preference
    }

    /// The playing stream's actual tier for the quality badge:
    /// probed format first, then the channel's claim, then
    /// the expected stop — the badge names a tier, not the
    /// static 音质, and follows quality/source switches
    /// because every switch replaces the probe/stream.
    var currentQualityLevel: AlohaExpectedQualityLevel? {
        // A 母带 claim outranks the probed format: the file
        // itself only ever probes as Hi-Res (24 bit), so
        // actual-first capped the badge and the 音源优选
        // current row/check at Hi-Res while 母带 was
        // playing (Coda badge reads the served level,
        // PlayerService.swift:2484; Jack 2026-12-21).
        if AlohaExpectedQualityLevel.claimed(currentResolvedStream?.claimedQuality) == .master {
            // An LX master token is the token asked, not a
            // served tier (Coda labelled,
            // CustomAudioSource.swift:501-513): it is
            // master only on a high-resolution file.
            let playingLX = channelAttempts.first {
                if case .succeeded = $0.outcome { return true }
                return false
            }?.provider.hasPrefix("lx:") == true
            if !playingLX
                || AlohaExpectedQualityLevel.actual(
                    format: currentQualityFormat) == .hires
                || currentQualityFormat == nil {
                return .master
            }
        }
        // Unknown stays unknown (Coda servedQuality nil
        // -> 未知音质, PlaybackSourcePicker.swift:491);
        // the slider stop must not pose as served.
        return AlohaExpectedQualityLevel.actual(format: currentQualityFormat)
            ?? AlohaExpectedQualityLevel.claimed(currentResolvedStream?.claimedQuality)
    }

    /// Play the current song at another quality, from the same
    /// second when it is the same recording (Yingxia
    /// `MusicPlaybackSession.playQuality`,
    /// `MusicPlaybackSession.swift:1766-1788`, #4882): the song
    /// plays on while the channels are asked again, and stays as
    /// it is when none has it at that quality. Not for a
    /// downloaded song, which is its file.
    func playQuality(_ preference: MusicQualityPreference) {
        guard let track = currentTrack, offersQuality,
              let playing = currentProbe, let playingStream = currentResolvedStream else { return }
        qualityTask?.cancel()
        changingQuality = true
        let trackID = track.videoId
        let run = playGeneration
        qualityTask = Task { [weak self] in
            guard let self else { return }
            let settings = self.settingsStore?.settings ?? PluginSettings()
            guard let resolver = self.resolver(for: settings) else {
                self.changingQuality = false
                return
            }
            let found = try? await resolver.select(
                trackIDs: track.allSongIDs,
                track: track,
                preference: preference,
                key: settings.key(for: "hyw"),
                disabledProviders: settings.disabledChannels,
                hedgeSlowLX: preference == .losslessOnly,
                preferSpatial: self.preferSpatialAudio)
            // A cancelled switch never touches the flag: the newer
            // switch owns it now (Yingxia's guard order).
            guard !Task.isCancelled, self.currentTrack?.videoId == trackID, self.playGeneration == run else { return }
            self.changingQuality = false
            // Same file, higher claim: Apple serves 母带 and
            // Hi-Res from one URL, so the switch found the
            // playing address again and the old guard kept
            // the Hi-Res claim/badge/check forever. Take the
            // new claim; the stream itself need not restart.
            if let found, found.stream.url == playingStream.url,
               SongCacheQuality.rank(SongCacheQuality.tier(forClaim: found.stream.claimedQuality))
                   > SongCacheQuality.rank(SongCacheQuality.tier(forClaim: playingStream.claimedQuality)) {
                var stream = playingStream
                stream.claimedQuality = found.stream.claimedQuality
                currentResolvedStream = stream
                if let resolved = currentResolved {
                    currentResolved = ResolvedSource(
                        stream: stream, candidate: resolved.candidate,
                        probe: resolved.probe, untried: resolved.untried,
                        degraded: resolved.degraded, attempts: resolved.attempts)
                }
                updateNowPlaying()
                return
            }
            guard let found, found.stream.url != playingStream.url,
                  !(preference.wantsLossless && !(found.probe?.format.isLossless ?? false)) else {
                self.flash(found == nil || preference.wantsLossless
                    ? L.string("play.quality.unavailable")
                    : L.string("play.quality.same"))
                return
            }
            let at = self.currentTime
            let resumeAt = (found.probe.map { MusicRecovery.canResume(from: playing, to: $0) } ?? false) && at > 1 ? at : nil
            self.switchStream(to: found, at: resumeAt, run: run)
            await self.refreshChannelAttempts()
        }
    }

    /// Mount a new stream for the SAME song (the per-song quality
    /// switch): the song plays on from `seconds` when the new
    /// stream can resume there, else from the start. Unlike
    /// `playCurrent`, nothing about the track resets — the lyrics,
    /// the liked flag and the failure count all belong to the
    /// song, not the stream. The seek is unconditional: this is
    /// the switch's own resume, not the resume setting
    /// (`resumeIfNeeded` honours the setting and must not gate
    /// it). Yingxia `MusicPlaybackSession.start(selection, at:)`
    /// (`MusicPlaybackSession.swift:892`).
    private func switchStream(to resolved: ResolvedSource, at seconds: Double?, run: Int) {
        guard playGeneration == run, let track = currentTrack else { return }
        let stream = resolved.stream
        let asset: AVURLAsset
        if !stream.headers.isEmpty {
            asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
        } else {
            asset = AVURLAsset(url: stream.url)
        }
        let settings = settingsStore?.settings ?? PluginSettings()
        let item = songCacheItem(
            url: stream.url, headers: stream.headers, track: track,
            requestedQuality: SongCacheQuality.tier(
                forRequested: effectiveQualityPreference(settings).requested),
            servedQuality: SongCacheQuality.tier(
                format: resolved.probe?.format, claim: stream.claimedQuality),
            source: stream.upstream)
            ?? AVPlayerItem(asset: asset)
        observeItemStatus(item, run: run)
        let deferred = attachSound(to: item, track: track,
                                   duration: resolved.probe?.duration ?? track.durationSeconds,
                                   url: stream.url, run: run)
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        trustedDuration = resolved.probe?.duration ?? track.durationSeconds
        currentProbe = resolved.probe
        currentResolvedStream = stream
        currentResolved = resolved
        // Merge the switch's outcomes into the sheet's rows:
        // a refresh only re-asks one candidate, the other
        // rows keep their outcomes.
        for attempt in resolved.attempts {
            if let index = channelAttempts.firstIndex(where: {
                $0.provider == attempt.provider && $0.platform == attempt.platform
                    && $0.songID == attempt.songID
            }) {
                channelAttempts[index].outcome = attempt.outcome
            } else if channelAttempts.isEmpty {
                channelAttempts = resolved.attempts
                break
            }
        }
        currentDegraded = resolved.degraded
        resolvedChannelLabel = stream.upstream
        currentTime = seconds ?? 0
        duration = trustedDuration ?? 0
        if !deferred { player.play() }
        armStartWatch(run: run)
        isPlaying = true
        if let seconds {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        updateNowPlaying()
    }

    /// Resolve a sourced track without touching player state -
    /// prepare-next (1.0.104, G13) uses this so the next track's
    /// channel label is not shown before the track actually plays.
    private func resolveSourcedTrack(
        _ track: PlaylistTrack,
        preference: MusicQualityPreference? = nil
    ) async throws -> ResolvedSource {
        let settings = settingsStore?.settings ?? PluginSettings()
        guard let resolver = resolver(for: settings) else { throw SourceError.noChannels }
        let preferred = preferredProviderForNextResolve
        preferredProviderForNextResolve = nil
        let disabled = settings.disabledChannels
        return try await resolver.select(
            trackIDs: track.allSongIDs,
            track: track,
            preference: preference ?? effectiveQualityPreference(settings),
            key: settings.key(for: "hyw"),
            disabledProviders: disabled,
            preferredProvider: preferred,
            preferSpatial: preferSpatialAudio
        )
    }

    /// The channel-chain resolver for the current listing +
    /// settings, cached so the per-channel request budgets survive
    /// across tracks. Rebuilt when the channel list, the LX source
    /// list, or the relevant settings change.
    private func resolver(for settings: PluginSettings) -> SourceResolver? {
        guard let subscription else { return nil }
        let mode = playbackSourceMode
        let lxAll = lxSources?.providersAndRoutes() ?? ([], [])
        let extAll = extSources?.providersAndRoutes() ?? ([], [])
        let lx: ([any MusicStreamProvider], [MusicRoutes.Route]) =
            mode.usesCustom ? lxAll : ([], [])
        let ext: ([any MusicStreamProvider], [MusicRoutes.Route]) =
            mode.usesCustom ? extAll : ([], [])
        // Platform plugins play their own songs through
        // `playback.audio@1.getAudioSource` (Coda
        // ScriptAudioSource), on the `.ext` route after LX/ext.
        let pluginAll = AlohaPluginManager.shared.streamProvidersAndRoutes(
            disabledChannels: settings.disabledChannels,
            channelKeys: settings.channelKeys,
            lossyFirstProviders: settings.lossyFirstProviders)
        let plugin: ([any MusicStreamProvider], [MusicRoutes.Route]) =
            mode.usesOfficial ? pluginAll : ([], [])
        // Typed array + precomputed pieces: the untyped
        // 14-element literal is a type-checker timeout
        // candidate (Build #313).
        let channelKeysPart: String = settings.channelKeys
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ",")
        let fingerprintParts: [String] = [
            // No host channels from the added listing (Jack
            // 2026-12-14); the companion catalogs below are
            // the channel/global plugins, so their presence
            // is part of the fingerprint.
            AlohaChannelPlugin.ids.filter { AlohaChannelPlugin.isAvailable($0) }
                .joined(separator: ","),
            AlohaGlobalPlugin.platforms.map(\.provider).joined(separator: ","),
            lx.0.map(\.id).joined(separator: ","),
            lx.1.map { "\($0.platform.rawValue):\($0.provider)" }.joined(separator: ","),
            ext.0.map(\.id).joined(separator: ","),
            ext.1.map { "\($0.platform.rawValue):\($0.provider)" }.joined(separator: ","),
            plugin.0.map(\.id).joined(separator: ","),
            AlohaAggregateMode.shared.guestOffProviders.sorted().joined(separator: ","),
            // Signed-in card off / guest card on change the
            // foreign routes streamProvidersAndRoutes builds;
            // without them a cached resolver kept asking a
            // platform the listener had switched off.
            AlohaAggregateMode.shared.disabledProviders.sorted().joined(separator: ","),
            AlohaAggregateMode.shared.guestProviders.sorted().joined(separator: ","),
            channelKeysPart,
            settings.disabledChannels.sorted().joined(separator: ","),
            settings.lossyFirstProviders.sorted().joined(separator: ","),
            settings.hywKey.isEmpty ? "" : "key",
            (activeExpectedQuality ?? migratedExpectedQualityLevel).rawValue,
            mode.rawValue,
            MusicPlayOrder.fingerprintComponent()
        ]
        let fingerprint = fingerprintParts.joined(separator: "|")
        if cachedResolver == nil || cachedResolverFingerprint != fingerprint {
            cachedResolver = subscription.makeResolver(
                settings: settings, extraProviders: lx.0 + ext.0 + plugin.0,
                extraOrder: MusicPlayOrder.arrangedOrder(lx.1 + ext.1 + plugin.1),
                // Catalog companion lookup: channel plugin in
                // use, else host Yingxia catalog behind the
                // gate (Jack 2026-12-14 15:44 HST), plus the
                // global platform plugins.
                catalogs: [MusicPlatform.qq, .netease, .kuwo, .migu]
                    .filter { AlohaChannelPlugin.isAvailable($0) }
                    .map { AlohaChannelCatalog(platform: $0) as any MusicCatalogSource }
                    + AlohaGlobalPlugin.catalogs,
                health: healthStore)
            cachedResolverFingerprint = fingerprint
        }
        return cachedResolver
    }

    /// Whether the resolver has any provider to ask at all —
    /// Yingxia `MusicResolver.hasChannels`
    /// (`Sources/TVCore/MusicResolution.swift:298`): any channel
    /// (a listed one, an LX Music source or a music extension).
    /// The same inputs `resolver(for:)` feeds `makeResolver`,
    /// so this answers for the resolver that just failed. Used
    /// by the download resolve (1.0.100): `noChannels` with
    /// providers means the LX sources were asked and had nothing
    /// (`NoSourceCouldPlay`), without them it means there is
    /// nothing to ask at all.
    private var resolverHasProviders: Bool {
        guard subscription != nil else { return false }
        // The added listing builds no host providers any more
        // (Jack 2026-12-14); only LX/ext/plugin routes count.
        if let lx = lxSources, !lx.providersAndRoutes().0.isEmpty { return true }
        if let ext = extSources, !ext.providersAndRoutes().0.isEmpty { return true }
        if !AlohaPluginManager.shared.streamProvidersAndRoutes().0.isEmpty { return true }
        return false
    }

    /// Whether the HLS rendition picker prefers the high (LC-AAC)
    /// rendition — from the 音源优选 slider: every stop above
    /// 标准 asks for the high rendition.
    private var preferHighQuality: Bool {
        (activeExpectedQuality ?? migratedExpectedQualityLevel) != .standard
    }

    /// The Now Playing style from settings (standard blurred-cover
    /// / glass heavier Liquid Glass). Defaults to standard.
    public var playerStyle: PlayerStyle {
        settingsStore?.settings.playerStyle ?? .standard
    }

    /// The glass tint from settings, for an appearance (1.0.102,
    /// Yingxia `LiquidGlass`: the skins read `scheme == .dark ?
    /// darkTint : lightTint`, `App/MusicPlayerSkins.swift:509`):
    /// the glass skin tints its panel with it. Default 1.0 (the
    /// material as designed).
    public func glassTint(for scheme: ColorScheme) -> Double {
        settingsStore?.settings.glassTint(dark: scheme == .dark) ?? 1.0
    }

    /// Open the full-screen Now Playing view. All four styles
    /// are free (1.0.10: no Pro trial, no counting, no refusal).
    public func openNowPlaying() {
        presentedStyle = (settingsStore?.settings.playerStyle ?? .standard).shownNow
        nowPlayingPresented = true
    }

    /// Switch the Now Playing style: from the settings Picker,
    /// the home toolbar palette menu, or the track "more" menu.
    /// Applies at once while Now Playing is open; otherwise the
    /// choice waits for the next open.
    public func setPlayerStyle(_ style: PlayerStyle) {
        settingsStore?.settings.playerStyle = style
        presentedStyle = style.shownNow
    }

    /// Whether the lyrics toggle shows in Now Playing (Phase 4).
    public var lyricsEnabled: Bool {
        settingsStore?.settings.lyricsEnabled ?? true
    }

    /// Whether the "Play Video" action applies to the current
    /// track: only YouTube / Spotify tracks have an HLS master to
    /// play. Sourced tracks are audio-only.
    public var showsVideoAction: Bool {
        guard let track = currentTrack else { return false }
        return track.effectiveSource == .youtube || track.effectiveSource == .spotify
    }

    /// Whether the "Play MV" action applies to the current track:
    /// sourced tracks are audio-only, so their video is the
    /// song's MV — QQ, then NetEase, then YouTube (Jack
    /// 2026-12-19; Yingxia's finder is the QQ leg,
    /// `MusicVideoFinder`, `Sources/TVCore/MusicVideos.swift:
    /// 15-118`). YouTube / Spotify tracks already have their
    /// own video.
    public var showsMVAction: Bool {
        guard let track = currentTrack else { return false }
        switch track.effectiveSource {
        case .qq, .netease, .kuwo, .migu, .ext: return true
        case .youtube, .spotify: return false
        }
    }

    // MARK: - Prepared next, history, resume (Phase 4)


    // MARK: - Sound and crossfade (1.0.106)
    //
    // Yingxia `MusicPlaybackSession` sound wiring
    // (`App/MusicPlaybackSession.swift`, HEAD 1e1ac37): `setItem`
    // puts the tap on before the song plays (`:951-980`),
    // `crossfadeIfDue` / `makeIncoming` / `takeIncoming` /
    // `retirePlayer` / `endTail` run the fade (`:1625-1760`), and
    // the handoff class sits at `:1870-1891`. Aloha's mounts are
    // per-tail (the 1.0.88 shared-mount lesson, pinned in
    // check-project.py), so each tail calls `attachSound` beside
    // its own `observeItemStatus` instead of one shared mount.

    /// Put Sound on a song about to play (Yingxia `setItem`'s
    /// tap half, `MusicPlaybackSession.swift:951-980`): the
    /// outgoing item's tap finishes first (its measure is kept
    /// when nearly all of it was heard), the controller learns
    /// the song even while Sound is off (so turning it on
    /// mid-song reaches it), and when a tap is needed the song
    /// is played once the tap is on — what installing waits for,
    /// the asset's tracks, is what playing waits for anyway.
    /// Returns true when the play is deferred to that install;
    /// the caller then skips its own `player.play()`. With Sound
    /// off there is no tap and nothing is deferred: the song
    /// plays untouched, exactly as before this version.
    private func attachSound(to item: AVPlayerItem, track: PlaylistTrack, duration: Double?, url: URL, run: Int) -> Bool {
        // Coda's pipeline alignment (Jack 2026-12-23 爆音）:
        // an 8 s forward buffer (its deck's
        // `bufferDuration`, `AudioPlaybackDeck.swift:127-128`
        // configuration `bufferSizeInSeconds: max(bufferDuration, 8)`,
        // called with 8/16 from `PlayerService.swift:2008`)
        // instead of AVPlayer's small default, which
        // underran into audible gaps/pops on lossless
        // streams; and the load starts muted until playing
        // (deck `:127-128` + `:219-230`, see
        // `muteUntilSettled`). Every new-song mount calls
        // here beside its `replaceCurrentItem`, so this is
        // the one place both apply; continuity switches
        // (video, crossfade hand-over) do not call here
        // and stay unmuted.
        item.preferredForwardBufferDuration = 8
        muteUntilSettled(item: item)
        if let old = player.currentItem, old !== item {
            sound.finish(old)
        }
        // HLS items cannot be tapped for the fluid backdrop;
        // the cache tee's handle knows where its fetched
        // parts are (nil when the cache is off / direct).
        let hlsAnalysis = songCacheHandles[ObjectIdentifier(item)]?.hlsAnalysisSource
        guard let tap = sound.playing(item, track: track, duration: duration, url: url,
                                      hlsAnalysis: hlsAnalysis) else { return false }
        Task { [weak self] in
            guard let self else { return }
            // Cap the wait: a slow HLS loadTracks must not hold
            // the song silent; the tap finishes installing
            // beside playback (Coda starts at 0.3 s buffered,
            // AudioPlaybackDeck.swift:220-245).
            let installing = Task { await self.sound.install(tap, on: item, url: url) }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await installing.value }
                group.addTask { try? await Task.sleep(for: .seconds(2)) }
                _ = await group.next()
                group.cancelAll()
            }
            guard self.playGeneration == run, self.player.currentItem === item, self.isPlaying else { return }
            self.player.play()
        }
        return true
    }

    /// Whether the next song should fade in over this one, and
    /// starting it (Yingxia `crossfadeIfDue`,
    /// `MusicPlaybackSession.swift:1625-1655`): only with
    /// crossfade on, playing, not Repeat One, not when the Sleep
    /// Timer stops at this song's end, not between tracks of an
    /// album played in order, and only into a song ready by
    /// then — one that isn't starts when this one ends, as
    /// without crossfade. Aloha has no `phase` / `seekingTo` /
    /// cued state to guard on; `isPlaying`, the player's own
    /// status and the video flag guard instead (stated gap).
    private func crossfadeIfDue() {
        let settings = sound.settings
        // AutoMix (Coda) drives the same engine when on.
        let autoMixSeconds = AlohaAutoMixPreferences.shared.transitionSeconds
        guard settings.crossfade || autoMixSeconds != nil, isPlaying, !isResolving, !videoPresented,
              player.timeControlStatus == .playing, !sleepEndsWithItem,
              detachedTrack == nil,
              let track = currentTrack, let queue,
              let item = player.currentItem, let tap = sound.tap(for: item), tap.prepared
        else { return }
        var copy = queue
        guard let next = copy.next() else { return }
        let duration = trustedDuration ?? self.duration
        guard duration > 0 else { return }
        // AutoMix smart plan (Coda AutoMixTransitionPlanner):
        // prepare analysis preloadLeadTime (smart at least
        // 60s) before the end; a ready plan replaces the
        // fallback seconds, inner nil is an ordinary cut.
        var autoMixPlan: AlohaAutoMixPlan?
        var autoMixDecidedNoFade = false
        if AlohaAutoMixPreferences.shared.enabled {
            let configuration = AlohaAutoMixPreferences.shared.configuration
            // Stall supplement: analysis downloads
            // the streams at utility priority
            // (AlohaAutoMixPlanner.prepare) and
            // never starts on a thin buffer or in
            // the same moment as the lead resolve;
            // the tick retries. AutoMix itself is
            // not degraded -- only its download
            // timing moves.
            if duration - currentTime <= max(configuration.preloadLeadTime, 60) + 12,
               prepareTask == nil,
               (bufferedAheadSeconds ?? 0) >= 4
                || playbackBufferStable,
               let nextInput = autoMixInput(for: next) {
                AlohaAutoMixPlanner.prepare(
                    current: AlohaAutoMixTrackInput(
                        id: track.videoId, url: currentPlaybackURL,
                        headers: currentPlaybackHeaders, duration: duration),
                    next: nextInput, configuration: configuration)
            }
            if let ready = AlohaAutoMixPlanner.readyPlan(
                currentID: track.videoId, nextID: next.videoId,
                configuration: configuration) {
                if let plan = ready { autoMixPlan = plan } else { autoMixDecidedNoFade = true }
            } else if duration - currentTime > (autoMixSeconds ?? settings.crossfadeSeconds)
                        + MusicCrossfade.quietWindow + MusicCrossfade.preroll + 2 {
                return // still analyzing; the fade can wait
            }
        }
        if autoMixDecidedNoFade { dropIncoming(); return }
        let seconds = autoMixPlan?.duration ?? autoMixSeconds ?? settings.crossfadeSeconds
        guard MusicCrossfade.applies(current: track, next: next, queue: queue,
                                     shuffled: queue.isShuffling,
                                     repeatOne: queue.repeatMode == .one,
                                     duration: duration, seconds: seconds)
        else { return }
        // Made once an early start could come: silence counts
        // from `quietWindow` before the planned fade.
        let makeFrom = (autoMixPlan?.outgoingStartTime ?? duration - seconds)
            - MusicCrossfade.quietWindow - MusicCrossfade.preroll
            - (autoMixPlan == nil && autoMixSeconds != nil
               ? max(0, AlohaAutoMixPreferences.shared.preloadLeadTime - 90) : 0)
        if currentTime < makeFrom - 10 { dropIncoming(); return }
        if incoming?.trackID != next.videoId, currentTime >= makeFrom {
            makeIncoming(next, seconds: seconds, autoMixPlan: autoMixPlan)
        }
        // The time the tap has processed to runs ahead of what
        // is heard: the fade starts there, never on sound
        // already gone out at full level.
        let now = tap.processor.processedTime ?? currentTime
        guard let incoming, incoming.trackID == next.videoId, incoming.ready,
              incoming.item.status == .readyToPlay
        else { return }
        let start: Double
        if let plan = incoming.autoMixPlan {
            // Planned start in outgoing song-time; a quiet
            // tail may still pull it earlier, never later.
            let quiet = MusicCrossfade.start(duration: duration, seconds: seconds,
                                             quietSince: tap.processor.quietSince, now: now)
            start = min(plan.outgoingStartTime, quiet ?? plan.outgoingStartTime)
            guard now >= start else { return }
        } else if let planned = MusicCrossfade.start(
            duration: duration, seconds: seconds,
            quietSince: tap.processor.quietSince, now: now) {
            start = planned
        } else { return }
        let length = min(seconds, max(0.5, duration - start))
        if incoming.autoMixPlan == nil {
            tap.processor.fadeOut(from: start, over: length)
        }
        incoming.fading = length
        incoming.outgoing = tap
        log("Crossfade at \(start)s of \(duration)s over \(length)s")
        // Advance: the queue moves to the incoming song and
        // `playCurrent` takes it over (the pending flag keeps
        // staging from dropping it).
        var advanced = queue
        guard advanced.next()?.videoId == next.videoId else {
            dropIncoming()
            return
        }
        self.queue = advanced
        crossfadeHandoffPending = true
        launchLoad()
    }

    /// The next song on its own player, paused, its tap fading
    /// it in from its first sound (Yingxia `makeIncoming`,
    /// `MusicPlaybackSession.swift:1657-1688`). Needs its
    /// channel found (`prepared`), its own address, or its file
    /// downloaded; otherwise tried again on the next tick. The
    /// payload carries what `playCurrent`'s branch for the song
    /// would have set, so taking it over sets the same state.
    /// The next song as AutoMix analysis input, from the
    /// same branches makeIncoming mounts (no consumption).
    private func autoMixInput(for next: PlaylistTrack) -> AlohaAutoMixTrackInput? {
        if let selection = localSelection(for: next) {
            return AlohaAutoMixTrackInput(
                id: next.videoId, url: selection.url,
                duration: selection.probe.duration ?? next.durationSeconds ?? 0)
        }
        if preparedFor == next.videoId, let stream = preparedOwnStream {
            return AlohaAutoMixTrackInput(
                id: next.videoId, url: stream.url,
                duration: next.durationSeconds ?? 0)
        }
        if let ready = prepared.flatMap({ $0.usable(for: next.videoId) ? $0 : nil }),
           let source = ready.source {
            return AlohaAutoMixTrackInput(
                id: next.videoId, url: source.stream.url,
                headers: source.stream.headers,
                duration: source.probe?.duration ?? next.durationSeconds ?? 0)
        }
        if let ready = prepared.flatMap({ $0.usable(for: next.videoId) ? $0 : nil }),
           let media = ready.media {
            return AlohaAutoMixTrackInput(
                id: next.videoId,
                url: media.audio.isHLS ? media.progressiveAudioURL : media.audio.url,
                duration: media.trueDurationSeconds ?? next.durationSeconds ?? 0)
        }
        return nil
    }

    private func makeIncoming(_ next: PlaylistTrack, seconds: Double,
                              autoMixPlan: AlohaAutoMixPlan? = nil) {
        dropIncoming()
        let payload: MusicCrossfadeHandoff.Payload
        let item: AVPlayerItem
        let url: URL
        let duration: Double?
        if let selection = localSelection(for: next) {
            payload = .local(selection)
            item = AVPlayerItem(url: selection.url)
            url = selection.url
            duration = selection.probe.duration ?? next.durationSeconds
        } else if preparedFor == next.videoId, let stream = preparedOwnStream {
            payload = .own(stream)
            item = AVPlayerItem(asset: AVURLAsset(url: stream.url))
            url = stream.url
            duration = next.durationSeconds
        } else if let ready = prepared.flatMap({ $0.usable(for: next.videoId) ? $0 : nil }),
                  let source = ready.source {
            payload = .source(source)
            let asset = source.stream.headers.isEmpty
                ? AVURLAsset(url: source.stream.url)
                : AVURLAsset(url: source.stream.url,
                             options: ["AVURLAssetHTTPHeaderFieldsKey": source.stream.headers])
            // The crossfade buffers this item before it plays;
            // the tee writes those same bytes, so the song is
            // cached by the time it takes over.
            let settings = settingsStore?.settings ?? PluginSettings()
            item = songCacheItem(
                url: source.stream.url, headers: source.stream.headers,
                track: next,
                requestedQuality: SongCacheQuality.tier(
                    forRequested: effectiveQualityPreference(settings).requested),
                servedQuality: SongCacheQuality.tier(
                    format: source.probe?.format, claim: source.stream.claimedQuality),
                source: source.stream.upstream)
                ?? AVPlayerItem(asset: asset)
            url = source.stream.url
            duration = source.probe?.duration ?? next.durationSeconds
        } else if let ready = prepared.flatMap({ $0.usable(for: next.videoId) ? $0 : nil }),
                  let media = ready.media {
            payload = .media(media)
            item = songCacheItem(
                url: media.audio.url, isHLS: media.audio.isHLS,
                track: next, requestedQuality: "standard",
                servedQuality: nil, source: "youtube")
                ?? AVPlayerItem(url: media.audio.url)
            url = media.audio.url
            duration = media.trueDurationSeconds ?? next.durationSeconds
        } else { return }
        guard let tap = sound.makeTap(for: item, track: next, duration: duration) else { return }
        // A planned transition runs its curve/rate through
        // the volume ramp, not the tap fades (the kernel
        // only knows unsmoothed equal-power).
        if autoMixPlan == nil { tap.processor.fadeIn(over: seconds) }
        let player = AVPlayer()
        player.allowsExternalPlayback = false
        if let autoMixPlan {
            player.volume = 0
            item.audioTimePitchAlgorithm = .spectral
        }
        let handoff = MusicCrossfadeHandoff(trackID: next.videoId, payload: payload,
                                            player: player, item: item, tap: tap, url: url)
        handoff.autoMixPlan = autoMixPlan
        incoming = handoff
        if let autoMixPlan, autoMixPlan.incomingStartTime > 0 {
            player.seek(to: CMTime(seconds: autoMixPlan.incomingStartTime,
                                   preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
        // Set on its player it loads and buffers while paused;
        // the tap goes on before it plays.
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        handoff.task = Task { [weak self, weak handoff] in
            guard let self, let handoff else { return }
            // A stream the tap can't reach (HLS) can't fade in:
            // it waits for this song's end instead.
            let tapped = await self.sound.install(tap, on: handoff.item, url: url)
            guard !Task.isCancelled else { return }
            handoff.ready = tapped
            self.log("Crossfade: next song \(tapped ? "ready" : "not tappable")")
        }
    }

    private func dropIncoming() {
        guard let handoff = incoming else { return }
        incoming = nil
        pruneSongCacheHandles()
        handoff.task?.cancel()
        handoff.player.pause()
        handoff.player.replaceCurrentItem(with: nil)
        sound.finish(handoff.item)
    }

    /// The crossfade's song, when it is the one to play now,
    /// from its start, and ready; dropped otherwise (Yingxia
    /// `takeIncoming`, `MusicPlaybackSession.swift:1695-1703`).
    private func takeIncoming(for trackID: String, at resumeAt: Double?) -> MusicCrossfadeHandoff? {
        guard let handoff = incoming else { return nil }
        guard handoff.trackID == trackID, resumeAt == nil, handoff.ready,
              handoff.item.status == .readyToPlay else {
            dropIncoming()
            return nil
        }
        incoming = nil
        return handoff
    }

    /// The crossfade's song becomes the player's song (Yingxia
    /// `retirePlayer` + `loadCurrent`'s handoff start,
    /// `MusicPlaybackSession.swift:1705-1743`): the old player
    /// plays its fade out and is let go, or, when the song ended
    /// before a fade, stops now and the new one starts without
    /// fading in. The state set is the branch's own, from the
    /// payload `makeIncoming` carried.
    private func startHandoff(_ handoff: MusicCrossfadeHandoff, track: PlaylistTrack, run: Int) {
        endTail(quick: true)
        if let timeObserver = observationTokens.timeObserver, let oldPlayer = observationTokens.player {
            oldPlayer.removeTimeObserver(timeObserver)
        }
        observationTokens.timeObserver = nil
        itemStatusObservation = nil
        let old = player
        sound.finish(old.currentItem)
        if handoff.fading > 0, let outgoing = handoff.outgoing {
            tail = old
            tailTap = outgoing
            let wait = handoff.fading + 1
            tailEnd = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                self?.endTail(quick: false)
            }
        } else {
            old.pause()
            old.replaceCurrentItem(with: nil)
            handoff.tap.processor.fadeIn(over: 0)
        }
        player = handoff.player
        configurePlayer()
        dropPrepared()
        consecutiveFailures = 0
        switch handoff.payload {
        case .local(let selection):
            resolvedMedia = nil
            resolvedChannelLabel = nil
            currentResolved = nil
            currentResolvedStream = nil
            currentProbe = selection.probe.probeResult()
            let settings = settingsStore?.settings ?? PluginSettings()
            currentDegraded = effectiveQualityPreference(settings).wantsLossless
                && !selection.probe.isLossless
            trustedDuration = selection.probe.duration ?? track.durationSeconds
        case .own(let stream):
            resolvedMedia = nil
            resolvedChannelLabel = stream.upstream
            currentResolved = nil
            currentResolvedStream = nil
            currentDegraded = false
            trustedDuration = track.durationSeconds
        case .media(let media):
            resolvedMedia = media
            resolvedChannelLabel = nil
            currentResolved = nil
            currentResolvedStream = nil
            currentDegraded = false
            trustedDuration = media.trueDurationSeconds ?? track.durationSeconds
        case .source(let resolved):
            resolvedMedia = nil
            resolvedChannelLabel = resolved.stream.upstream
            currentProbe = resolved.probe
            currentResolvedStream = resolved.stream
            currentResolved = resolved
            if !resolved.attempts.isEmpty { channelAttempts = resolved.attempts }
            currentDegraded = resolved.degraded
            trustedDuration = resolved.probe?.duration ?? track.durationSeconds
        }
        // The tap is already on; this only tells the controller
        // the song is the current one now.
        _ = sound.playing(handoff.item, track: track, duration: trustedDuration, url: handoff.url,
                          hlsAnalysis: songCacheHandles[ObjectIdentifier(handoff.item)]?.hlsAnalysisSource)
        observeItemStatus(handoff.item, run: run)
        currentPlaybackURL = handoff.url
        currentPlaybackHeaders = [:]
        if case .source(let resolved) = handoff.payload {
            currentPlaybackHeaders = resolved.stream.headers
            // The tee rode in on the incoming item (makeIncoming);
            // nothing extra to start here.
        }
        currentTime = handoff.autoMixPlan?.incomingStartTime ?? 0
        duration = trustedDuration ?? 0
        player.play()
        if let plan = handoff.autoMixPlan, handoff.fading > 0 {
            // The EQ bass-swap rides both songs' tap
            // processors (Coda AutoMixEqualizerEnvelope).
            autoMixRamp.start(plan: plan, outgoing: old, incoming: player,
                              outgoingProcessor: handoff.outgoing?.processor,
                              incomingProcessor: handoff.tap.processor)
        }
        armStartWatch(run: run)
        isPlaying = true
        updateNowPlaying()
        fetchArtwork(for: track)
        pruneSongCacheHandles()
        log("Playing \(track.videoId) (crossfade handoff over \(handoff.fading)s)")
    }

    /// Lets the fading song go (Yingxia `endTail`,
    /// `MusicPlaybackSession.swift:1745-1760`): once its fade is
    /// over, or, `quick`, now (a skip, pause or seek), faded
    /// away within 80 ms from wherever its fade is rather than
    /// cut, which would click.
    private func endTail(quick: Bool) {
        tailEnd?.cancel()
        tailEnd = nil
        if quick { autoMixRamp.cancel() }
        guard let tail else { return }
        // Never pull a fading tail back to full volume: under
        // AutoMix its volume IS the fade (Coda's cancel stops
        // the discarded deck, AutoMixDeckTransitionController
        // .swift:142-176); restoring 1.0 here blasted the old
        // song back at +12…27 dB until the tap fade caught up
        // (Jack's popping, 2026-12-22). It fades away from
        // wherever it is.
        self.tail = nil
        let tap = tailTap
        tailTap = nil
        if quick, tail.rate > 0, let tap, let at = tap.processor.processedTime {
            tap.processor.fadeAway(at: at, within: 0.08)
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                tail.pause()
                tail.replaceCurrentItem(with: nil)
            }
        } else {
            tail.pause()
            tail.replaceCurrentItem(with: nil)
        }
    }

    /// Drop the prepared next song (1.0.104, G13): Yingxia
    /// `MusicPlaybackSession.dropPrepared` — the preparation is
    /// consumed once by `playCurrent`, and dropped whenever the
    /// queue changes, playback stops, or a new choice is made.
    private func dropPrepared() {
        prepareTask?.cancel()
        prepareTask = nil
        prepared = nil
        preparedFor = nil
        preparedOwnStream = nil
        preparedStartedAt = nil
    }

    /// A manual switch to the song being prepared waits for
    /// that preparation instead of starting a second resolve
    /// of the same song beside it (double budget, double
    /// probe traffic, slower both).
    private func awaitPrepared(for trackID: String) async {
        guard preparedFor == trackID, prepared == nil, preparedOwnStream == nil,
              let task = prepareTask else { return }
        await task.value
    }

    /// Seconds of audio loaded ahead of the playhead
    /// in the range containing it (AVPlayerItem
    /// loadedTimeRanges tail). Nil with no item or
    /// no range covering the playhead.
    private var bufferedAheadSeconds: Double? {
        guard let item = player.currentItem else { return nil }
        let now = item.currentTime().seconds
        guard now.isFinite else { return nil }
        var best: Double?
        for value in item.loadedTimeRanges {
            let range = value.timeRangeValue
            let start = range.start.seconds
            let end = start + range.duration.seconds
            guard start.isFinite, end.isFinite else { continue }
            if now >= start - 0.5, now <= end {
                best = max(best ?? 0, end - now)
            }
        }
        return best
    }

    /// Buffer stable enough for auxiliary network
    /// work (batchOC stall supplement): actually
    /// playing, and either most of the 8 s forward
    /// buffer is loaded ahead or the loaded range
    /// already reaches the song's end (short /
    /// fully-buffered songs never wait forever).
    var playbackBufferStable: Bool {
        guard player.timeControlStatus == .playing else { return false }
        guard let ahead = bufferedAheadSeconds else { return false }
        if ahead >= 6 { return true }
        let remaining = duration - currentTime
        return remaining > 0 && ahead >= remaining - 0.5
    }

    private func stallGateLog(_ work: String, trackID: String,
                              phase: String) {
        let key = work + "|" + trackID + "|" + phase
        guard stallGateLogged.insert(key).inserted else { return }
        if stallGateLogged.count > 256 { stallGateLogged.removeAll() }
        let ahead = bufferedAheadSeconds.map {
            String(format: "%.1f", $0)
        } ?? "nil"
        log("Stall gate \(phase) \(work) track=\(trackID) "
            + "pos=\(String(format: "%.1f", currentTime)) "
            + "bufferedAhead=\(ahead) "
            + "status=\(player.timeControlStatus.rawValue)")
    }

    /// Wait (utility work only) until the current
    /// song is playing with a stable buffer before
    /// starting auxiliary downloads that used to
    /// race the first seconds: all-provider lyrics,
    /// motion-cover search/download, 1024 artwork.
    /// False when the track changed / playback
    /// stopped / 30 s passed with no stable buffer
    /// (then the caller proceeds anyway -- a song
    /// on a poor network must not lose lyrics and
    /// artwork for its whole length; the deferral
    /// only covers the fragile head).
    func waitForStablePlayback(trackID: String,
                               work: String) async -> Bool {
        if playbackBufferStable { return true }
        // Restored / paused: nothing is competing,
        // do not hold the work hostage.
        guard isPlaying else { return true }
        stallGateLog(work, trackID: trackID, phase: "defer")
        let deadline = Date().addingTimeInterval(30)
        while !Task.isCancelled {
            guard currentTrack?.videoId == trackID else { return false }
            if playbackBufferStable || !isPlaying
                || Date() >= deadline {
                stallGateLog(work, trackID: trackID, phase: "release")
                return currentTrack?.videoId == trackID
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    /// Find the next song's channel during the last seconds of
    /// this one, so it plays as soon as this one ends (1.0.104,
    /// G13): the search of the channels took seconds of silence
    /// between songs. Yingxia
    /// `MusicPlaybackSession.prepareNextIfDue`
    /// (`MusicPlaybackSession.swift:741-770`): once for each next
    /// song; not when this song repeats, and not for a downloaded
    /// song (its file), an own song (its source) or when the Sleep
    /// Timer stops at this song's end. The tick calls this on
    /// every `.playing` tick; the guards make it run once per
    /// next song. (Yingxia also skips a TVBox episode source,
    /// `next.source == nil` — Aloha has no episode tracks, so
    /// that guard has no counterpart here.)
    private func prepareNextIfDue() {
        // (1.0.106) Earlier with crossfade on, whose fade may
        // start once the song has gone quiet, up to `quietWindow`
        // before the planned fade, with the next song's player
        // made `preroll` before (Yingxia `prepareLead`,
        // `MusicPlaybackSession.swift:773-778`).
        let soundSettings = sound.settings
        var lead = soundSettings.crossfade
            ? max(MusicPreparedSelection.lead,
                  soundSettings.crossfadeSeconds + MusicCrossfade.quietWindow + MusicCrossfade.preroll + 12)
            : MusicPreparedSelection.lead
        // AutoMix smart analysis needs the next song resolved
        // preloadLeadTime (at least 60s) before the end (Coda
        // AutoMixPlaybackCoordinator prepare timing).
        if AlohaAutoMixPreferences.shared.enabled {
            lead = max(lead, max(AlohaAutoMixPreferences.shared.preloadLeadTime, 60) + 12)
        }
        // Lead window only, as Yingxia (above). An early
        // prepare at 5 s into the song (buffered 8 s ahead)
        // was tried for instant manual switches and removed
        // (Jack 2026-12-30: every song stalled a few seconds
        // in, then went on): the next song's channel race —
        // parallel routes, companion catalog lookup, stream
        // probes — started at that same 5 s mark on every
        // track and competed with the playing stream's
        // 8 s forward buffer (`attachSound`) until it ran
        // dry. Inside the lead window the playing song is
        // nearly all buffered, so the race there costs the
        // listener nothing.
        guard isPlaying, let queue, queue.repeatMode != .one,
              MusicPreparedSelection.isDue(position: currentTime, duration: duration, lead: lead)
        else { return }
        var copy = queue
        guard let next = copy.next() else { return }
        // Stall supplement: even inside the lead
        // window, do not start the channel race
        // while the playing song's loaded range
        // tail is thin -- the race then eats the
        // last buffered seconds. The tick retries;
        // a range reaching the song end always
        // passes. Half the 8 s forward buffer.
        if preparedFor != next.videoId {
            let ahead = bufferedAheadSeconds ?? 0
            let remaining = duration - currentTime
            let reachesEnd = remaining > 0
                && ahead >= remaining - 0.5
            guard ahead >= 4 || reachesEnd else {
                stallGateLog("lead-resolve",
                             trackID: next.videoId,
                             phase: "defer")
                return
            }
            stallGateLog("lead-resolve",
                         trackID: next.videoId,
                         phase: "release")
        }
        if preparedFor == next.videoId {
            // Inside the lead window an aged selection
            // refreshes once, against address expiry; a
            // fresh one stands (heat, Jack 2026-12-27).
            let fresh = preparedStartedAt.map { Date().timeIntervalSince($0) < 90 } ?? false
            if fresh { return }
        }
        guard !sleepEndsWithItem, localFileURL(for: next) == nil else { return }
        prepareTask?.cancel()
        prepareTask = nil
        prepared = nil
        preparedOwnStream = nil
        preparedFor = next.videoId
        preparedStartedAt = Date()
        prepareTask = Task {
            // (1.0.106) A song of the listener's own server or
            // folder: its address there, so a crossfade can reach
            // it too (Yingxia `prepareNextIfDue`, `:759-763`).
            if next.isOwn {
                guard let stream = try? await MusicOwnPlayback.selection(for: next),
                      !Task.isCancelled else { return }
                self.preparedOwnStream = stream
                return
            }
            switch playSource(for: next) {
            case .youtube, .spotify:
                guard let videoId = try? await youTubeVideoID(for: next),
                      let media = try? await AlohaYouTubePlugin.media(videoId: videoId, preferHighQuality: preferHighQuality),
                      !Task.isCancelled else { return }
                self.prepared = MusicPreparedSelection(trackID: next.videoId, source: nil, media: media, cache: nil)
            case .qq, .netease, .kuwo, .migu, .ext:
                guard let resolved = try? await resolveSourcedTrack(next),
                      !Task.isCancelled else { return }
                self.prepared = MusicPreparedSelection(trackID: next.videoId, source: resolved, media: nil, cache: nil)
            }
        }
    }

    /// Record what started playing in Recently Played (Yingxia
    /// `MusicPlaybackSession.statusChanged`,
    /// `App/MusicPlaybackSession.swift:1536-1539`: on `.playing`,
    /// once per track — `if let collection = queue?.collection {
    /// library.recordPlay(collection) } else if track.source == nil
    /// { library.recordPlay(track) }`). A song of an album or
    /// playlist records the album or playlist instead of the song
    /// (`MusicQueue.collection`, `MusicQueue.swift:11`). Only on
    /// success: a track that failed to resolve records nothing.
    /// (1.0.104, G14) Called only from the tick's first
    /// `.playing` for the track (`recordedPlay` guards it);
    /// the mount-time calls are gone, so a song that never
    /// sounded counts as nothing.
    /// (1.0.54, Task G) Yingxia's `track.source` there is
    /// `MusicSourceEpisode?` (`MusicModels.swift:64`) — set only
    /// for an episode of a TVBox source, so nil for every ordinary
    /// song. Our `PlaylistTrack.source` is `PlaylistSource?`, the
    /// catalog platform, non-nil for every track — the copied
    /// condition was false for every ordinary song, so standalone
    /// songs were never recorded at play start (1.0.53) and
    /// Recently Played filled with collection rows. This plugin
    /// has no episode tracks, so no-collection -> record the
    /// track is the faithful port of Yingxia's condition.
    private func recordStartedPlaying() {
        guard let track = currentTrack else { return }
        // (1.0.93) A server play is told to the server at once
        // (`submission: false` = now playing, not the counted
        // play — Yingxia `MusicPlaybackSession.swift:1538`).
        // Failures are silent (`MusicServerLibrary.scrobble`);
        // a non-server track no-ops there.
        MusicServerLibrary.shared.scrobble(track, submission: false)
        Task {
            if let collection = queue?.collection {
                try? await historyStore?.record(collection: collection)
            } else if let savedPlaylist = queue?.savedPlaylist {
                try? await historyStore?.record(savedPlaylistID: savedPlaylist.playlistId)
            } else {
                try? await historyStore?.recordPlay(track: track)
            }
            onHistoryChanged?()
        }
    }

    /// Record the current track's position in the history store
    /// (its resume point). Called on pause, stop, and track
    /// change. A finished track (last 10 s) has no resume point -
    /// see PlaybackHistoryStore. (1.0.53) A track of an album or
    /// playlist is NOT recorded on its own — Yingxia records the
    /// collection instead of each song (`MusicQueue.collection`,
    /// `MusicQueue.swift:11`); the position lives in the resume
    /// point (`PlaybackResumePoint`), not in a per-track entry.
    /// (1.0.54, Task H) The same holds for a track of a saved
    /// list — the list is recorded instead, the position lives in
    /// the resume point.
    private func recordHistoryPosition() {
        guard currentCollection == nil, currentSavedPlaylist == nil else { return }
        guard let track = currentTrack, currentTime > 0 else { return }
        let position = currentTime
        Task {
            try? await historyStore?.record(track: track, position: position)
            onHistoryChanged?()
        }
    }

    /// Save where listening is: the WHOLE queue, the current
    /// index, the position, and the shuffle state (Yingxia
    /// `MusicPlaybackSession.saveResumePoint`, :1406-1412 —
    /// `library.saveResumePoint(MusicResumePoint(queue: queue,
    /// position: position, shuffled: shuffled, unshuffled:
    /// unshuffled))`). Called at once on pause and stop, and
    /// every few seconds of playback from the time observer
    /// (force: false). The per-track history entry keeps its own
    /// position separately (see `recordHistoryPosition`); the
    /// point is what the continue card restores. A finished
    /// track has no resume point — that rule lives at read time
    /// (`PlaybackResumePoint.isResumable`), as it does for
    /// `PlaybackHistoryStore.resumePosition`.
    private func saveResumePoint(force: Bool) {
        guard let queue, queue.currentTrack != nil else { return }
        let position = currentTime
        // Heat (Jack 2026-12-19): every 5 s this rewrote the
        // whole history file and reloaded the home history,
        // background included. Ten seconds still bounds the
        // loss if the app is killed mid-track; pause / stop /
        // track change save at once (force). Screen-off
        // (2026-12-20) stretches it to 30 s: the forced saves
        // still cover every real stop.
        let interval = tickInBackground ? 30.0 : 10.0
        guard force || abs(position - lastSavedResumePosition) >= interval else { return }
        lastSavedResumePosition = position
        let point = PlaybackResumePoint(
            tracks: queue.tracks,
            currentIndex: queue.currentIndex,
            position: position,
            isShuffling: queue.isShuffling,
            order: queue.order,
            source: playlist?.displayTitle,
            collection: queue.collection
        )
        Task {
            try? await historyStore?.saveResumePoint(point)
            // The periodic position save must not reload the
            // home history (heat, Jack 2026-12-19): while a
            // track is current the continue card is not on
            // screen. Forced saves (pause / stop) still do.
            if force { onHistoryChanged?() }
        }
    }

    /// Continue where listening stopped: restore the whole saved
    /// queue at its position (Yingxia
    /// `MusicPlaybackSession.resume`, :512-518 — `play(point.queue,
    /// at: point.position, keepingOrder: true)`, then shuffle
    /// state back). The queue is restored as it was — the same
    /// tracks, index, and play order — so the tracks after the
    /// resumed one play when it ends. The saved position reaches
    /// the track through `playCurrent(resumePosition:)` (the
    /// per-track history entry alone cannot be trusted: it is
    /// only written on pause/stop/track-change, so an app killed
    /// mid-track would resume the stopped track from its start).
    /// A no-op when the point is empty or resume is switched off
    /// (same `resumePlayback` gate as a fresh play).
    public func resumeFromPoint(_ point: PlaybackResumePoint) {
        guard settingsStore?.settings.resumePlayback ?? true else { return }
        guard !point.tracks.isEmpty, point.currentTrack != nil else { return }
        playlist = SavedPlaylist(
            playlistId: "resume",
            title: point.source ?? L.string("history.title"),
            sourceInput: "",
            isComplete: true,
            tracks: point.tracks,
            source: point.tracks.first?.source
        )
        detachedTrack = nil
        dropPrepared()
        lastSavedResumePosition = point.position
        queue = PlaybackQueue(
            tracks: point.tracks,
            startIndex: point.currentIndex,
            isShuffling: point.isShuffling,
            order: point.order,
            collection: point.collection
        )
        launchLoad(resumePosition: point.position)
    }

    /// Resume from the saved position, when the setting is on and
    /// a resume point exists for this track. The guard keeps a
    /// stale seek from landing on a track that has since changed.
    /// (1.0.104, G12) The position only applies when it is more
    /// than 5 s before the end — Yingxia `loadCurrent`
    /// (`MusicPlaybackSession.swift:846,857,871,883,903`):
    /// `resumeAt.flatMap { seconds < length - 5 ? seconds : nil }`.
    /// A point at the very end would resume into the end stall.
    private func resumeIfNeeded(for track: PlaylistTrack, at override: Double? = nil) {
        guard settingsStore?.settings.resumePlayback ?? true else { return }
        Task {
            let position: Double?
            if let override, override > 0 {
                position = override
            } else {
                position = await historyStore?.resumePosition(for: track)
            }
            let length = trustedDuration ?? track.durationSeconds
            guard let position, position > 0,
                  length.map({ position < $0 - 5 }) == true,
                  currentTrack?.videoId == track.videoId else { return }
            await player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            currentTime = position
            updateNowPlaying()
        }
    }

    /// The YouTube videoId to play for a track. YouTube tracks carry
    /// their own; Spotify tracks are matched by InnerTube search
    /// ("<title> <artist>", first video result), cached in memory
    /// for the session so a track is only searched once. A failed
    /// search or no match throws `.noAudioFormat`, so the caller
    /// skips the track under the existing skip rule.
    /// Whether the Spotify track now playing was matched to a
    /// YouTube video no candidate verified (1.0.42): the first
    /// result plays, but its title/artist/duration did not
    /// confirm it is the same recording. Reset on every new
    /// match; false for YouTube tracks (no matching involved).
    var spotifyMatchUnverified = false

    /// The source a tap actually plays through: an old
    /// `.ext` YouTube track (plugin-library saves before
    /// 2026-12-20) is a YouTube track -- direct first, title
    /// matching only as the fallback when direct fails
    /// (Jack 2026-12-20: 直连优先，匹配不能去除).
    private func playSource(for track: PlaylistTrack) -> PlaylistSource {
        if track.effectiveSource == .ext,
           track.catalogIDs?[.ext]?.hasPrefix("youtube\u{1}") == true {
            return .youtube
        }
        return track.effectiveSource
    }

    private func youTubeVideoID(for track: PlaylistTrack) async throws -> String {
        if track.effectiveSource == .ext,
           let catalog = track.catalogIDs?[.ext],
           catalog.hasPrefix("youtube\u{1}") {
            spotifyMatchUnverified = false
            return String(catalog.dropFirst("youtube\u{1}".count))
        }
        guard track.effectiveSource == .spotify else {
            spotifyMatchUnverified = false
            return track.videoId
        }
        if let cached = resolvedVideoIDs[track.videoId] { return cached }
        let query = [track.title, track.artist].compactMap { $0 }.joined(separator: " ")
        let candidates = try await AlohaYouTubePlugin.searchTracks(query: query, limit: 10)
        guard let first = candidates.first else {
            throw PlaylistError.noAudioFormat
        }
        // Verify, don't trust the first result (1.0.42): a live
        // version, remix, cover, or wrong-artist video must not
        // play silently under the Spotify track's title.
        // YouTube titles are built as "Artist - Title
        // (Official Video)": strip the artist prefix first, so
        // the title compares clean; the channel name counts as
        // the artist when it contains the track's artist.
        // `sameRecording` then checks title + artist set +
        // version tags + duration within `max(3s, 2%)`.
        let verified = candidates.first { candidate in
            var title = candidate.title
            if let artist = track.artist, !artist.isEmpty,
               title.lowercased().hasPrefix(artist.lowercased() + " - ") {
                title = String(title.dropFirst(artist.count + 3))
            }
            var artist = candidate.artist
            if let trackArtist = track.artist, !trackArtist.isEmpty,
               let channel = candidate.artist,
               MusicMatching.normalize(channel).contains(MusicMatching.normalize(trackArtist)) {
                artist = trackArtist
            }
            let cleaned = PlaylistTrack(
                videoId: candidate.videoId, title: title, artist: artist,
                durationSeconds: candidate.durationSeconds, coverURLString: nil, source: .youtube)
            return MusicMatching.sameRecording(cleaned, track) != nil
        }
        let chosen = verified ?? first
        spotifyMatchUnverified = verified == nil
        if verified == nil {
            log("Spotify match unverified for '\(track.title)' — playing first result \(first.videoId)")
        }
        resolvedVideoIDs[track.videoId] = chosen.videoId
        return chosen.videoId
    }

    /// Background sync replaced the track list of the playlist
    /// currently playing. The current track keeps playing (matched
    /// by videoId); if it was removed upstream it plays to its end
    /// detached, then the player continues with the fresh queue.
    /// No-ops when another playlist (or nothing) is playing.
    public func syncQueue(playlistId: String, tracks: [PlaylistTrack]) {
        guard self.playlist?.playlistId == playlistId else { return }
        guard var queue else { return }
        let stillPresent = queue.replaceTracks(tracks)
        self.queue = queue
        dropPrepared()
        dropIncoming()
        if stillPresent {
            detachedTrack = nil
        } else if let current = currentTrack {
            detachedTrack = current
        }
    }

    private func handleTrackEnded() async {
        // Detached track (removed upstream): continue with the fresh
        // queue from its start.
        if detachedTrack != nil {
            detachedTrack = nil
            launchLoad()
            return
        }
        guard var queue else { return }
        // "End of Song" sleep mode (Yingxia `SleepTimer.endsWithItem`,
        // `SleepTimer.swift:128-175`): the song that just ended was
        // the last one — cue the next song and stop there, so the
        // listener wakes to it at its start instead of mid-song
        // (`cueNext` + `stopAtEndOfItem`). The cued track stays in
        // the queue and the saved point, so Continue offers it.
        if sleepEndsWithItem {
            sleepEndsWithItem = false
            if queue.next() != nil {
                self.queue = queue
                currentTime = 0
                saveResumePoint(force: true)
            }
            stop()
            return
        }
        if queue.repeatMode == .one {
            // Same track again is a new play in the report
            // (Coda finish+begin at track end,
            // PlayerService.swift:2882-2883,2873); without
            // this, repeat-one merges into one event and
            // plays undercount.
            listeningRecorder.finish()
            seek(to: 0)
            player.play()
            isPlaying = true
            // The same track plays again: its play is recorded
            // again on the next first `.playing` (G14).
            recordedPlay = false
            return
        }
        if let mixSource, let track = currentTrack {
            mixSource.recordPlayed(track: track,
                                   position: duration)
        }
        if mixAtQueueEnd, advanceByMixRefill() { return }
        guard queue.next() != nil else {
            // The queue is over: pause at the start of the last
            // track and save that as the resume point, so stopping
            // now offers Continue from the top of the last track
            // (Yingxia `songEnded` `.stop`,
            // `MusicPlaybackSession.swift:1170-1174` — phase
            // paused, seek to 0, save the point).
            player.pause()
            isPlaying = false
            seek(to: 0)
            saveResumePoint(force: true)
            updateNowPlaying()
            self.queue = queue
            return
        }
        self.queue = queue
        launchLoad()
    }

    // MARK: - Now Playing (MPNowPlayingInfoCenter / MPRemoteCommandCenter)

    /// One-time audio session setup, mirroring the upstream
    /// MusicPlugin: playback category + default mode, activated so the
    /// system treats this as media playback (background audio + Now
    /// Playing surface). A failure only logs — playback itself must
    /// never crash because the session refused. The configured flag
    /// is set only on success (1.0.12): setting it before the try
    /// meant one failed activation (e.g. a call holding the
    /// session) silently disabled every later retry.
    private func configureAudioSession() {
        guard !audioSessionConfigured else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            // Coda's session (`PlayerService.swift:535-540`):
            // long-form audio policy, not the default —
            // the system treats this as long-form playback
            // for routing/buffering instead of short media.
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            try session.setActive(true)
            audioSessionConfigured = true
            log("Audio session configured: playback category")
        } catch {
            log("Audio session setup failed: \(error.localizedDescription)")
        }
    }

    /// The line for Now Playing, sliced for the car in
    /// Scrolling mode (Yingxia `MusicRemoteControl.line`,
    /// App/MusicRemoteControl.swift:128-165): measured
    /// against the 153pt car title width budget, the
    /// window sliding across the line as it is sung.
    /// Full Line, and off the car, the line is whole.
    private static func nowPlayingLyricLine(lyrics: Lyrics, index: Int, at time: Double) -> String {
        let text = lyrics.lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              UserDefaults.standard.string(forKey: "aloha.lyricsInNowPlayingMode") == "scrolling",
              AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.portType == .carAudio })
        else { return text }
        let font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        let budget: CGFloat = 153
        let characters = Array(text)
        let totalWidth = (text as NSString).size(withAttributes: [.font: font]).width
        guard totalWidth > budget else { return text }
        let start = lyrics.lines[index].time
        let rawEnd = lyrics.lines[index].endTime
            ?? (index + 1 < lyrics.lines.count ? lyrics.lines[index + 1].time : start + 4)
        let end = rawEnd > start ? rawEnd : start + 4
        let elapsed = time - start
        let duration = min(end - start, max(2, Double(characters.count) * 0.25))
        let ratio = elapsed.isFinite && duration.isFinite && duration > 0
            ? min(max(elapsed / duration, 0), 1) : 0
        func fits(_ range: Range<Int>) -> Bool {
            (String(characters[range]) as NSString).size(withAttributes: [.font: font]).width <= budget
        }
        func slice(from offset: Int) -> String {
            var sliceEnd = offset + 1
            while sliceEnd < characters.count, fits(offset..<(sliceEnd + 1)) { sliceEnd += 1 }
            return String(characters[offset..<sliceEnd])
        }
        var maxOffset = 0
        while maxOffset < characters.count - 1, !fits(maxOffset..<characters.count) { maxOffset += 1 }
        let hold = 0.15
        let t = min(max((ratio - hold) / (1 - 2 * hold), 0), 1)
        return slice(from: min(Int(t * Double(maxOffset + 1)), maxOffset))
    }

    /// Push the current track + position to the lock screen / Control
    /// Center / Dynamic Island. No-ops when nothing is playing.
    private func updateNowPlaying() {
        // Remote-command state rides along (Yingxia
        // `MusicRemoteControl.swift:177-230`): Next/Previous grey
        // out at the ends of the list, and the lock screen shows
        // the real repeat / shuffle mode. This runs even with no
        // track, so a stopped player leaves no stale state.
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = canAdvanceToNext
        center.previousTrackCommand.isEnabled = queue?.hasPrevious ?? false
        switch queue?.repeatMode {
        case .one: center.changeRepeatModeCommand.currentRepeatType = .one
        case .all: center.changeRepeatModeCommand.currentRepeatType = .all
        default: center.changeRepeatModeCommand.currentRepeatType = .off
        }
        center.changeShuffleModeCommand.currentShuffleType = (queue?.isShuffling == true) ? .items : .off
        guard let track = currentTrack else { return }
        // The lock screen duration is the trusted length: when the
        // listing has none (live video, or a Spotify track before its
        // match resolves), use the resolved video's true length.
        var infoTrack: PlaylistTrack
        if track.durationSeconds == nil, let trusted = trustedDuration {
            infoTrack = PlaylistTrack(
                videoId: track.videoId, title: track.title, artist: track.artist,
                durationSeconds: trusted, coverURLString: track.coverURLString, source: track.source)
        } else {
            infoTrack = track
        }
        // "Lyrics in Now Playing" (Yingxia `MusicRemoteControl`,
        // #5249): when on and the loaded lyric is synced, the
        // line being sung takes the title's place, the song title
        // drops to the artist slot, and the artist line becomes
        // the album — the same swap Yingxia writes
        // (`MPMediaItemPropertyTitle: line`, artist: track
        // title, album: artist line). Between lines, or with no
        // synced lyric, the info is the plain track.
        var infoAlbumTitle = playlist?.title
        if settingsStore?.settings.lyricsInNowPlaying == true,
           let lyrics = lyricsStore?.lyrics, lyrics.synced,
           let index = lyrics.lineIndex(at: currentTime + (lyricsStore?.timeOffset ?? 0)),
           lyrics.lines.indices.contains(index) {
            let line = Self.nowPlayingLyricLine(
                lyrics: lyrics, index: index,
                at: currentTime + (lyricsStore?.timeOffset ?? 0))
            if !line.isEmpty {
                infoTrack = PlaylistTrack(
                    videoId: track.videoId, title: line, artist: track.title,
                    durationSeconds: infoTrack.durationSeconds, coverURLString: track.coverURLString, source: track.source)
                infoAlbumTitle = track.displayArtist
            }
        }
        var info = nowPlayingInfo(
            for: infoTrack,
            albumTitle: infoAlbumTitle,
            elapsedSeconds: currentTime,
            // The island / status bar follows the rate: report
            // playing while the player is buffering the next
            // stretch (`waitingToPlayAtSpecifiedRate`) as well as
            // while it is actually playing — a buffering stall
            // must not end the Now Playing activity (1.0.12).
            // A real pause still reports 0.
            playbackRate: (isPlaying || player.timeControlStatus == .waitingToPlayAtSpecifiedRate) ? 1.0 : 0.0
        )
        if let artwork = artworkCache[track.videoId] {
            info[NowPlayingInfoKey.artwork] = artwork
        }
        // Lock-screen animated artwork (Apple MediaPlayer,
        // iOS 26; "Providing animated artwork for media
        // items"): MPMediaItemAnimatedArtwork under the key
        // matching the video's aspect — 1x1 square or 3x4
        // tall; the system ignores a variant whose key it
        // does not support, and a square file under the 3x4
        // key never engages. Our extraction prefers the
        // square cut (AlohaMotionCover.swift:308), so the
        // old 3x4-only wiring silently never showed. Local
        // file only, preview = first frame. iOS 17-25 keep
        // the static 1024 artwork above.
        if #available(iOS 26.0, *),
           // Default matches Settings @AppStorage = true;
           // bool(forKey:) read false until first toggle,
           // so the switch showed on while lock stayed off.
           AlohaMotionCoverSwitch.isEnabled,
           AlohaThermalState.shared.motionFetchAllowed,
           !UIAccessibility.isReduceMotionEnabled {
            if let (key, animated) = lockMotionArtwork(for: track),
               MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
                   .contains(key) {
                info[key] = animated
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        lastNowPlayingUpdate = Date()
    }

    private func clearNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Now Playing presentation + video player
    //
    // Video is an explicit action, not automatic: "Play Video" in
    // Now Playing (button + menu item) opens a full-screen video
    // player with ONE URL — the track's HLS master, which carries
    // H.264 video variants plus AAC audio, so AVPlayer plays it
    // directly with adaptive quality. No AVMutableComposition: the
    // 1.0.2/1.0.3 composition of a video-only itag with itag-140
    // audio was deleted in 1.0.4 after verifying live that the
    // master carries video (see VERIFICATION.md §12).
    //
    // The open follows Yingxia's MusicVideoViews pattern: Now
    // Playing closes first, then the video player opens after a
    // short delay so the two presentations never overlap. Closing
    // the video player swaps back to the audio-only item at the
    // same position and keeps playing.

    /// "3/12" for the Now Playing subtitle (Yingxia's queue line);
    /// nil for a one-track queue.
    public var queuePositionText: String? {
        guard let queue, queue.tracks.count > 1 else { return nil }
        let position = queue.queuePosition
        return "\(position.index)/\(position.total)"
    }

    /// Audio quality label for the Now Playing status row
    /// ("HLS" / "itag 140" for YouTube tracks; the channel upstream
    /// — e.g. "vkeys · QQ" — for sourced tracks); nil while nothing
    /// is resolved.
    public var audioSourceLabel: String? {
        resolvedChannelLabel ?? resolvedMedia?.audio.label
    }

    /// Whether the playing track's length is unconfirmed (Yingxia `MusicResolution.completeness(duration:expected:)`,
    /// `Sources/TVCore/MusicResolution.swift:60-63` — `.unknown` when either side is unknown): the listed duration
    /// is missing while audio is resolved. Only the expected-unknown half is ported: Aloha has no probed duration
    /// at play time (`MusicProber.probe` only verifies pass/fail), and `player.duration` is the listed duration
    /// itself (`trustedDuration`), so it cannot serve as the probed one — that check would be circular. Shown as
    /// "· Length unconfirmed" after the format label in the panel status row.
    public var isLengthUnconfirmed: Bool {
        audioSourceLabel != nil && currentTrack?.durationSeconds == nil
    }

    /// The playing channel's credit line for the Now Playing status
    /// row (Yingxia `MusicNowPlaying.source`,
    /// `MusicPlayerViews.swift:178-182`: a channel that asks to be
    /// named when its audio plays). The succeeded resolve attempt is
    /// the channel now playing (see `ChannelsSheet`); its
    /// subscription channel carries the credit, if any. nil when
    /// nothing is resolved, the track failed, or the channel asks
    /// for no credit — YouTube / Spotify tracks have no channel, so
    /// they never show one, as in Yingxia.
    public var currentChannelCredit: String? {
        guard errorKey == nil else { return nil }
        guard let attempt = channelAttempts.first(where: {
            if case .succeeded = $0.outcome { return true }
            return false
        }),
        let channel = subscription?.listing.channels.first(where: { $0.id == attempt.provider }) else {
            return nil
        }
        let language = AppLanguage.isCurrentlyEnglish() ? "en" : "zh-Hans"
        return channel.credit(languageCode: language)
    }

    /// Close it from the chevron button.
    public func closeNowPlaying() {
        nowPlayingPresented = false
    }

    /// Open the full-screen video player for the current track.
    /// No HLS master (or nothing resolved yet while the track is
    /// still resolving) -> the "video unavailable" message in Now
    /// Playing and the audio keeps playing.
    public func openVideoPlayer() {
        // Still resolving: stay silent — there is nothing to
        // report yet, and the media will be in shortly.
        guard let media = resolvedMedia else { return }
        openVideoPlayer(with: media)
    }

    /// The MV's MP4 as the media the video player opens: the
    /// direct MP4 address rides in `hlsMasterURL` — the one
    /// playable-video-URL slot `openVideoPlayer(with:)` reads —
    /// and AVPlayer plays the MP4 from it exactly as it plays a
    /// YouTube HLS master. The audio side is the same file; it
    /// is never mounted as audio (closing swaps back to the
    /// saved audio item).
    private func musicVideoMedia(_ video: MusicVideo, for track: PlaylistTrack) -> ResolvedMedia {
        ResolvedMedia(audio: .progressive(video.url, itag: 0),
                      progressiveAudioURL: nil,
                      hlsMasterURL: video.url,
                      trueDurationSeconds: track.durationSeconds)
    }

    /// The song's MV media, in Jack's order (2026-12-19): QQ,
    /// then NetEase — both inside Core's `MusicVideoFinder` —
    /// then YouTube here, because Core has no plugins. Nil
    /// only when every leg came up empty (or YouTube has no
    /// plugin / no match / no HLS master); only then does the
    /// caller report "no MV". Kuwo / Migu have no anonymous
    /// MV endpoint, so there is no leg for them.
    private func resolvedMusicVideoMedia(for track: PlaylistTrack) async -> ResolvedMedia? {
        if let video = await MusicVideoFinder.shared.video(for: track) {
            return musicVideoMedia(video, for: track)
        }
        guard !Task.isCancelled else { return nil }
        return await youTubeMusicVideoMedia(for: track)
    }

    /// The YouTube leg of the MV lookup (Jack 2026-12-19):
    /// search "<title> <artist> MV" through the YouTube
    /// plugin and open a match's playable video (HLS master
    /// or a direct muxed file the plugin hands over in the
    /// same slot). Candidates are tried in rank order —
    /// verified same-recording first (the `youTubeVideoID`
    /// matching: strip the "Artist - " title prefix, the
    /// channel counts as the artist when it names them,
    /// `sameRecording` decides), then titles containing the
    /// song's name, then the rest of the search order — and
    /// a candidate whose media has no video stream (the
    /// plugin's direct resolve often returns only the
    /// progressive AAC, no `hlsManifestUrl`) no longer ends
    /// the leg: the next candidate is tried, then a second
    /// "video:" search, which the plugin answers with
    /// actual videos. Jack wants an MV, not silence
    /// (2026-12-19 真机：兜底了也没 MV — the old leg picked
    /// one candidate, required its HLS master, and cached
    /// the miss for the session). Only a search that
    /// answers with nothing at all is cached as a miss; a
    /// cached videoId that stops resolving is evicted and
    /// the search runs again.
    private func youTubeMusicVideoMedia(for track: PlaylistTrack) async -> ResolvedMedia? {
        guard !track.isOwn, AlohaYouTubePlugin.isAvailable else { return nil }
        let key = "\(track.effectiveSource.rawValue):\(track.videoId)"
        if musicVideoYouTubeMisses.contains(key) { return nil }
        // A cached match first; if it no longer resolves to
        // a video, forget it and search afresh below.
        if let cached = resolvedMusicVideoYouTubeIDs[key] {
            if let media = try? await AlohaYouTubePlugin.media(videoId: cached),
               media.hlsMasterURL != nil {
                return media
            }
            resolvedMusicVideoYouTubeIDs[key] = nil
            guard !Task.isCancelled else { return nil }
        }
        let artist = MusicMatching.artistNames(track).prefix(1)
        let queries = [
            ([track.title] + artist + ["MV"]).joined(separator: " "),
            "video:" + ([track.title] + artist).joined(separator: " "),
        ]
        var tried: Set<String> = []
        var sawAnyCandidate = false
        for query in queries {
            guard let candidates = try? await AlohaYouTubePlugin.searchTracks(query: query, limit: 10),
                  !Task.isCancelled else { continue }
            if !candidates.isEmpty { sawAnyCandidate = true }
            let wanted = MusicMatching.normalize(MusicMatching.baseTitle(track.title))
            func rank(_ candidate: PlaylistTrack) -> Int {
                var title = candidate.title
                if let trackArtist = track.artist, !trackArtist.isEmpty,
                   title.lowercased().hasPrefix(trackArtist.lowercased() + " - ") {
                    title = String(title.dropFirst(trackArtist.count + 3))
                }
                var candidateArtist = candidate.artist
                if let trackArtist = track.artist, !trackArtist.isEmpty,
                   let channel = candidate.artist,
                   MusicMatching.normalize(channel).contains(MusicMatching.normalize(trackArtist)) {
                    candidateArtist = trackArtist
                }
                let cleaned = PlaylistTrack(
                    videoId: candidate.videoId, title: title, artist: candidateArtist,
                    durationSeconds: candidate.durationSeconds, coverURLString: nil, source: .youtube)
                if MusicMatching.sameRecording(cleaned, track) != nil { return 0 }
                if !wanted.isEmpty,
                   MusicMatching.normalize(candidate.title).contains(wanted) { return 1 }
                return 2
            }
            let ordered = candidates.enumerated()
                .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
                .map(\.element)
            for candidate in ordered.prefix(6) {
                guard tried.insert(candidate.videoId).inserted,
                      !Task.isCancelled else { continue }
                guard let media = try? await AlohaYouTubePlugin.media(videoId: candidate.videoId),
                      media.hlsMasterURL != nil else { continue }
                if resolvedMusicVideoYouTubeIDs.count > 200 { resolvedMusicVideoYouTubeIDs.removeAll() }
                resolvedMusicVideoYouTubeIDs[key] = candidate.videoId
                return media
            }
        }
        if !sawAnyCandidate {
            if musicVideoYouTubeMisses.count > 200 { musicVideoYouTubeMisses.removeAll() }
            musicVideoYouTubeMisses.insert(key)
        }
        return nil
    }

    /// Look up the current track's music video, as Yingxia's
    /// `MusicVideoLookup` does whenever the track changes
    /// (`App/MusicVideoViews.swift:25-40`): nil while looking
    /// and when there is none, so the menu item appears only
    /// once a video is found. The order is QQ → NetEase →
    /// YouTube (Jack 2026-12-19; Yingxia's finder is the QQ
    /// leg, `MusicVideoFinder`, `Sources/TVCore/MusicVideos.
    /// swift:15-118`) — see `resolvedMusicVideoMedia`. The
    /// YouTube leg runs only when QQ and NetEase both missed
    /// and the plugin is there, and its answer is cached per
    /// track, so this per-song lookup does not search YouTube
    /// again for a song it already answered. Run from Now
    /// Playing's `.task(id:)`, so a track change or the page
    /// closing cancels the lookup.
    public func lookupMusicVideoForCurrentTrack() async {
        guard let track = currentTrack, showsMVAction else {
            foundMusicVideoTrackId = nil
            foundMusicVideoMedia = nil
            return
        }
        if foundMusicVideoTrackId == track.videoId { return }
        foundMusicVideoTrackId = nil
        foundMusicVideoMedia = nil
        guard let media = await resolvedMusicVideoMedia(for: track),
              !Task.isCancelled, currentTrack?.videoId == track.videoId else { return }
        foundMusicVideoMedia = media
        foundMusicVideoTrackId = track.videoId
    }

    /// Play the current track's music video: the one the lookup
    /// found, opened through the same delayed-open path; with
    /// none found yet (a row menu starting the song first, where
    /// no lookup has run), look it up now — QQ → NetEase →
    /// YouTube (Jack 2026-12-19). A YouTube track's MV is its
    /// own video. No MV on any leg — or the YouTube video has
    /// no HLS master — is said out loud (`mvNotFoundPresented`,
    /// Jack 2026-12-19), never silently swallowed; the audio
    /// keeps playing either way. Closing swaps back to the
    /// saved audio item.
    public func openMusicVideo() {
        guard let track = currentTrack else { return }
        videoErrorKey = nil
        if foundMusicVideoTrackId == track.videoId, let media = foundMusicVideoMedia {
            Task { await openMusicVideoAfterLoadSettles(media, for: track) }
            return
        }
        if track.effectiveSource == .youtube {
            Task {
                // The master resolves with the audio; wait for
                // the load to settle rather than opening on
                // nothing (`openVideoPlayer` stays silent while
                // resolving). Settled with no master is a
                // failure — no master is coming.
                guard await waitForLoadToSettle(trackId: track.videoId) else {
                    if currentTrack?.videoId == track.videoId {
                        mvNotFoundPresented = true
                    }
                    return
                }
                if resolvedMedia?.hlsMasterURL != nil {
                    openVideoPlayer()
                } else {
                    mvNotFoundPresented = true
                }
            }
            return
        }
        Task {
            guard let media = await resolvedMusicVideoMedia(for: track) else {
                if currentTrack?.videoId == track.videoId {
                    mvNotFoundPresented = true
                }
                return
            }
            guard currentTrack?.videoId == track.videoId else { return }
            await openMusicVideoAfterLoadSettles(media, for: track)
        }
    }

    /// Play the MV of a song listed on the MV page (Yingxia
    /// `MusicVideosView.play`, App/MusicVideoViews.swift:
    /// 190-204): look the video up first — the row spins while
    /// looking — and only then start the song, so a song with
    /// no MV is reported by the page instead of starting audio
    /// and failing silently. The lookup runs QQ → NetEase →
    /// YouTube (Jack 2026-12-19; Yingxia's finder is the QQ
    /// leg). A YouTube track's MV is its own video, so it
    /// starts playing and opens once its HLS master resolves;
    /// no master is a failure, not a silent audio start.
    /// Returns whether a video opened.
    public func playMusicVideo(for track: PlaylistTrack,
                               queue tracks: [PlaylistTrack],
                               at index: Int) async -> Bool {
        videoErrorKey = nil
        if track.effectiveSource == .youtube {
            if currentTrack?.videoId != track.videoId {
                play(playlist: SavedPlaylist(
                    playlistId: "music-videos",
                    title: L.string("home.library.mv"),
                    sourceInput: "", isComplete: true,
                    tracks: tracks, source: tracks.first?.source), at: index)
            }
            // The master resolves with the audio; wait for
            // the load to settle rather than opening on
            // nothing (`openVideoPlayer` stays silent while
            // resolving). Settled with no master fails.
            guard await waitForLoadToSettle(trackId: track.videoId),
                  resolvedMedia?.hlsMasterURL != nil else { return false }
            openVideoPlayer()
            return true
        }
        guard let media = await resolvedMusicVideoMedia(for: track) else { return false }
        if currentTrack?.videoId != track.videoId {
            play(playlist: SavedPlaylist(
                playlistId: "music-videos",
                title: L.string("home.library.mv"),
                sourceInput: "", isComplete: true,
                tracks: tracks, source: tracks.first?.source), at: index)
        }
        // One tap opens the video (Jack 2026-12-20): the
        // audio load `play` just launched must settle — or be
        // set aside — before the video opens, or its prologue
        // clears the MV state and invalidates the pending
        // open, and the first tap only plays the song.
        if await waitForLoadToSettle(trackId: track.videoId) {
            foundMusicVideoMedia = media
            foundMusicVideoTrackId = track.videoId
            mvMedia = media
            openVideoPlayer(with: media)
            return true
        }
        // The load timed out, or the audio failed and the
        // queue advanced: the MV tap still wins — stage the
        // song again, set its audio load aside, and open the
        // video directly. Closing loads the audio then.
        play(playlist: SavedPlaylist(
            playlistId: "music-videos",
            title: L.string("home.library.mv"),
            sourceInput: "", isComplete: true,
            tracks: tracks, source: tracks.first?.source), at: index)
        setAudioLoadAside(for: track)
        foundMusicVideoMedia = media
        foundMusicVideoTrackId = track.videoId
        mvMedia = media
        openVideoPlayer(with: media, keepAudioItem: false)
        return true
    }

    /// Play a listed MV from the latest shelf (Yingxia
    /// `MusicVideoShelf.play`, App/MusicVideoViews.swift:
    /// 262-278): ask for its address first, then start it as
    /// the current track and open the video; no address is a
    /// failure the shelf reports, not a silent audio start.
    public func playMusicVideo(_ listing: MusicVideoListing) async -> Bool {
        videoErrorKey = nil
        guard let video = await MusicVideoFinder.shared.video(vid: listing.id) else { return false }
        let track = PlaylistTrack(
            videoId: "mv:\(listing.id)", title: listing.title,
            artist: listing.artist, durationSeconds: nil,
            coverURLString: listing.artwork?.absoluteString, source: .qq)
        play(playlist: SavedPlaylist(
            playlistId: "music-videos", title: L.string("home.library.mv"),
            sourceInput: "", isComplete: true, tracks: [track], source: .qq), at: 0)
        let media = musicVideoMedia(video, for: track)
        // Same one-tap rule as the MV page: settle or set
        // aside the audio load `play` launched, then open.
        if await waitForLoadToSettle(trackId: track.videoId) {
            foundMusicVideoMedia = media
            foundMusicVideoTrackId = track.videoId
            mvMedia = media
            openVideoPlayer(with: media)
            return true
        }
        play(playlist: SavedPlaylist(
            playlistId: "music-videos", title: L.string("home.library.mv"),
            sourceInput: "", isComplete: true, tracks: [track], source: .qq), at: 0)
        setAudioLoadAside(for: track)
        foundMusicVideoMedia = media
        foundMusicVideoTrackId = track.videoId
        mvMedia = media
        openVideoPlayer(with: media, keepAudioItem: false)
        return true
    }

    /// Whether the audio load for `trackId` has settled:
    /// its prologue ran (`stagedRun` consumed) and resolving
    /// finished. A load that has not started yet still holds
    /// `stagedRun`, and one still resolving holds
    /// `isResolving` — neither is settled, and opening a
    /// video over either loses to the load: the prologue
    /// clears the MV state and bumps `videoOpenGeneration`,
    /// and a late audio mount replaces the video item. That
    /// is why the MV page's first tap only played the song
    /// and the second opened the video (Jack 2026-12-20).
    /// False on timeout or when the track is no longer
    /// current (the queue advanced past a failed load).
    private func waitForLoadToSettle(trackId: String,
                                     timeout: TimeInterval = 10) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            guard currentTrack?.videoId == trackId else { return false }
            if stagedRun == nil && !isResolving { return true }
            if Date() >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return false }
        }
    }

    /// Set the current track's pending audio load aside so
    /// its MV can open now: rotate the generation the way
    /// `stop()` does, so the load abandons at its next guard
    /// instead of clearing the MV state or mounting audio
    /// over the video. `stagedRun` is left in place — the
    /// load consumes it and abandons on the generation
    /// mismatch; clearing it here would let the load stage
    /// itself afresh. Closing the video loads the audio.
    private func setAudioLoadAside(for track: PlaylistTrack) {
        playGeneration += 1
        loadTask?.cancel()
        loadTask = nil
        isResolving = false
        errorKey = nil
        notice = nil
        cancelStartWatch()
        itemStatusObservation = nil
        backgroundGrace.release()
        resolvedMedia = nil
        resolvedChannelLabel = nil
        trustedDuration = track.durationSeconds
        duration = track.durationSeconds ?? 0
        currentTime = 0
        Task { await lyricsStore?.load(for: track) }
    }

    /// Open `media` for the current track once its audio
    /// load settles; a load that will not settle is set
    /// aside and the video opens directly. A track change
    /// while waiting abandons the open.
    private func openMusicVideoAfterLoadSettles(_ media: ResolvedMedia,
                                                for track: PlaylistTrack) async {
        if await waitForLoadToSettle(trackId: track.videoId) {
            foundMusicVideoMedia = media
            foundMusicVideoTrackId = track.videoId
            mvMedia = media
            openVideoPlayer(with: media)
            return
        }
        guard currentTrack?.videoId == track.videoId else { return }
        setAudioLoadAside(for: track)
        foundMusicVideoMedia = media
        foundMusicVideoTrackId = track.videoId
        mvMedia = media
        openVideoPlayer(with: media, keepAudioItem: false)
    }

    /// The delayed open shared by the track's own video and by an
    /// MV: Now Playing closes first; the video player opens after
    /// the dismissal finishes, so the presentations never overlap
    /// (Yingxia's playMusicVideo does the same 700 ms wait; 500 ms
    /// is enough for our cover animation).
    private func openVideoPlayer(with media: ResolvedMedia,
                                 keepAudioItem: Bool = true) {
        guard let masterURL = media.hlsMasterURL else {
            videoErrorKey = "nowplaying.videoUnavailable"
            return
        }
        videoErrorKey = nil
        nowPlayingPresented = false
        videoOpenGeneration += 1
        let generation = videoOpenGeneration
        let track = currentTrack
        // Remember the audio item so closing swaps back to it. A
        // sourced track has no resolvedMedia to rebuild from, so
        // the MV path depends on this; the YouTube path keeps its
        // rebuild fallback below.
        if keepAudioItem {
            if audioItemBeforeVideo == nil { audioItemBeforeVideo = player.currentItem }
        } else {
            // No audio item of this track's to swap back to
            // (its load was set aside): closing loads the
            // audio instead of swapping in the previous
            // song's item.
            audioItemBeforeVideo = nil
        }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            // A track change, a stop, or a close while waiting
            // invalidates this open — never swap an old track's
            // master in under a new track.
            guard generation == videoOpenGeneration,
                  let track, currentTrack?.videoId == track.videoId else { return }
            let position = currentTime
            // (1.0.106) The video is HLS and carries no sound tap;
            // the audio item (and its tap) is kept for the swap
            // back, but a crossfade tail/incoming cannot run
            // under it.
            self.endTail(quick: true)
            self.dropIncoming()
            let item = AVPlayerItem(url: masterURL)
            player.replaceCurrentItem(with: item)
            pruneSongCacheHandles()
            hasSynthesizedEnd = false
            endStallTask?.cancel()
            endStallTask = nil
            wasWaitingAtEnd = false
            if position > 0 {
                await player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            }
            player.play()
            isPlaying = true
            videoPresented = true
            updateNowPlaying()
            log("Video player opened for \(track.videoId) (video URL, at \(Int(position))s)")
        }
    }

    /// Close the video player and swap back to the audio-only item
    /// at the same position. Playback continues.
    public func closeVideoPlayer() {
        videoOpenGeneration += 1
        videoPresented = false
        let position = currentTime
        if let audioItem = audioItemBeforeVideo {
            audioItemBeforeVideo = nil
            mvMedia = nil
            player.replaceCurrentItem(with: audioItem)
            pruneSongCacheHandles()
            hasSynthesizedEnd = false
            endStallTask?.cancel()
            endStallTask = nil
            wasWaitingAtEnd = false
            if position > 0 {
                player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            }
            if isPlaying { player.play() }
            updateNowPlaying()
            return
        }
        guard let media = resolvedMedia, let track = currentTrack else {
            // The MV opened with the audio load set aside, so
            // there is no item to swap back to: load the
            // song's audio now, resuming where the video
            // stopped. `stagedRun` is cleared so the load
            // stages itself afresh.
            if mvMedia != nil, currentTrack != nil {
                mvMedia = nil
                stagedRun = nil
                launchLoad(resumePosition: position > 0 ? position : nil)
            }
            return
        }
        let item = songCacheItem(
            url: media.audio.url, isHLS: media.audio.isHLS,
            track: track, requestedQuality: "standard",
            servedQuality: nil, source: "youtube")
            ?? AVPlayerItem(url: media.audio.url)
        observeItemStatus(item, run: playGeneration)
        let deferred = attachSound(to: item, track: track, duration: trustedDuration, url: media.audio.url, run: playGeneration)
        player.replaceCurrentItem(with: item)
        pruneSongCacheHandles()
        hasSynthesizedEnd = false
        endStallTask?.cancel()
        endStallTask = nil
        wasWaitingAtEnd = false
        if position > 0 {
            player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        }
        if isPlaying, !deferred { player.play() }
        updateNowPlaying()
    }

    /// Wire the lock screen / headset / Control Center commands to the
    /// existing playback methods. Registered once in init; the tokens
    /// are removed by `PlayerObservationTokens.deinit` when the view
    /// model is released (see that class — never
    /// removeTarget(nil) on the shared center).
    ///
    /// The handlers use the explicit `addTarget(handler:)` form with
    /// fully typed closures: the trailing-closure form is ambiguous
    /// between MPRemoteCommand's two addTarget overloads (target/action
    /// vs handler) and Swift refuses it with "ambiguous expression,
    /// needs type annotation" (CI Build #11, one error per command).
    /// The handler signature is exactly
    /// `(MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus`; the
    /// change-position command downcasts the event to
    /// MPChangePlaybackPositionCommandEvent, as in Apple's own examples.
    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        // Enabled explicitly (1.0.12): the system only treats the
        // app as the Now Playing app while at least one command
        // is enabled; relying on the addTarget default is what
        // the upstream MusicPlugin avoids by registering the
        // same way. The full set is Yingxia's
        // (`MusicRemoteControl.swift:177-230`): play, pause,
        // togglePlayPause, next, previous, changeRepeatMode,
        // changeShuffleMode, changePlaybackPosition. The
        // next/previous enabled state and the current
        // repeat/shuffle types are refreshed on every
        // `updateNowPlaying()` — the lock screen then greys Next
        // out at the end of the list and shows the real repeat
        // / shuffle state instead of a stale one.
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changeRepeatModeCommand.isEnabled = true
        center.changeShuffleModeCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        observationTokens.remoteCommandTokens.append((center.playCommand, center.playCommand.addTarget(handler: { [weak self] (_: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.resume() }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.pauseCommand, center.pauseCommand.addTarget(handler: { [weak self] (_: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.pause() }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget(handler: { [weak self] (_: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.togglePlayPause() }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.nextTrackCommand, center.nextTrackCommand.addTarget(handler: { [weak self] (_: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            guard self.canAdvanceToNext else { return .noSuchContent }
            Task { @MainActor in self.nextTrack() }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.previousTrackCommand, center.previousTrackCommand.addTarget(handler: { [weak self] (_: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            guard self.queue?.hasPrevious == true else { return .noSuchContent }
            Task { @MainActor in self.previousTrack() }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.changeRepeatModeCommand, center.changeRepeatModeCommand.addTarget(handler: { [weak self] (commandEvent: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            guard let event = commandEvent as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            let mode: RepeatMode
            switch event.repeatType {
            case .off: mode = .off
            case .one: mode = .one
            case .all: mode = .all
            @unknown default: return .commandFailed
            }
            Task { @MainActor in
                self.setRepeatMode(mode)
                self.updateNowPlaying()
            }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.changeShuffleModeCommand, center.changeShuffleModeCommand.addTarget(handler: { [weak self] (commandEvent: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            guard let event = commandEvent as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            let enabled: Bool
            switch event.shuffleType {
            case .off: enabled = false
            case .items: enabled = true
            @unknown default: return .commandFailed
            }
            Task { @MainActor in
                guard var queue = self.queue else { return }
                queue.setShuffling(enabled)
                self.queue = queue
                self.updateNowPlaying()
            }
            return .success
        })))
        observationTokens.remoteCommandTokens.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget(handler: { [weak self] (commandEvent: MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus in
            guard let self else { return .commandFailed }
            guard let event = commandEvent as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self.seek(to: position) }
            return .success
        })))
    }

    /// Fetch the track cover for the Now Playing artwork, in memory
    /// only (see `artworkCache`). A failure only logs — playback and
    /// the rest of the Now Playing info are unaffected.
    /// 1024px lock-screen artwork (Coda NowPlayingManager.swift:
    /// 154-168): tap-to-fullscreen presentation needs
    /// high-resolution art to engage. Known CDNs are asked
    /// for their 1024 tier (Coda Models.swift:648-693
    /// resizedImageURL); anything smaller is rendered up to
    /// a 1024 square so the system still engages.
    private static func lockScreenArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        let side: CGFloat = 1024
        let scale = max(side / max(image.size.width, 1),
                        side / max(image.size.height, 1))
        let drawn = CGSize(width: image.size.width * scale,
                           height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side), format: format
        ).image { _ in
            image.draw(in: CGRect(x: (side - drawn.width) / 2,
                                  y: (side - drawn.height) / 2,
                                  width: drawn.width, height: drawn.height))
        }
        return MPMediaItemArtwork(
            boundsSize: CGSize(width: side, height: side)) { _ in rendered }
    }

    /// Coda resizedImageURL(1024) for the CDNs Aloha covers
    /// come from; unknown hosts keep their URL (signed
    /// queries must not be touched) and rely on the render.
    private static func artwork1024URL(_ url: URL) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        if c.scheme == "http" { c.scheme = "https" }
        let host = c.host?.lowercased() ?? ""
        // QQ tiers (Coda :648-678): smallest tier >= 1024.
        if host == "y.gtimg.cn" || host.hasSuffix(".qpic.cn") {
            c.path = c.path.replacingOccurrences(
                of: #"(T00[12])(?:R\d+x\d+)?(M000)"#,
                with: "$1R1200x1200$2", options: .regularExpression)
            return c.url ?? url
        }
        if host == "kugou.com" || host.hasSuffix(".kugou.com") {
            var seg = c.path.components(separatedBy: "/")
            if seg.count > 3, ["stdmusic", "softhead", "custom"].contains(seg[1]),
               Int(seg[2]) != nil { seg[2] = "1024"; c.path = seg.joined(separator: "/") }
            c.path = c.path.replacingOccurrences(of: "{size}", with: "1024")
            return c.url ?? url
        }
        // NetEase imageView param (Coda :686-693), preserving
        // the rest of the pipeline byte for byte.
        if host.hasSuffix("music.126.net") || host.hasSuffix("music.127.net") {
            var items = c.percentEncodedQuery?.components(separatedBy: "&").filter {
                $0.components(separatedBy: "=").first?.removingPercentEncoding != "param"
            } ?? []
            items.append("param=1024y1024")
            c.percentEncodedQuery = items.joined(separator: "&")
            return c.url ?? url
        }
        // Apple Music mzstatic size token, YouTube thumbs.
        if host.hasSuffix("mzstatic.com") {
            c.path = c.path.replacingOccurrences(
                of: #"\d+x\d+(bb)?\.(jpg|png)"#, with: "1024x1024bb.$2",
                options: .regularExpression)
            return c.url ?? url
        }
        if host.hasSuffix("googleusercontent.com") {
            c.path = c.path.replacingOccurrences(
                of: #"=w\d+-h\d+.*$"#, with: "=w1024-h1024-l90-rj",
                options: .regularExpression)
            return c.url ?? url
        }
        return url
    }

    private var lockMotionCache: [String: NSObject] = [:]
    private var lockMotionKeys: [String: String] = [:]
    private var lockMotionPreview: [String: UIImage] = [:]
    private var lockMotionAttempted: Set<String> = []

    @available(iOS 26.0, *)
    private func lockMotionArtwork(
        for track: PlaylistTrack
    ) -> (String, MPMediaItemAnimatedArtwork)? {
        let baseID = "\(track.artist ?? "")|\(track.album ?? track.title)"
        // Tall 3x4 cut first: extraction prefers square
        // for detail, and supplying only 1x1 left the
        // lock screen on static artwork (Jack #636).
        // Square cache is interim only; still fetch tall.
        let tall = AlohaMotionCoverStore.shared.cachedLock(for: track)
        // batchMZ: the attempted set also only grew;
        // clearing it re-allows one bounded retry per
        // album (the store negative-caches misses).
        if lockMotionAttempted.count > 512 {
            lockMotionAttempted.removeAll()
        }
        if tall == nil, lockMotionAttempted.insert(baseID).inserted {
            Task(priority: .utility) { [weak self] in
                // Stall supplement: motion search +
                // download after the buffer settles.
                guard let self,
                      await self.waitForStablePlayback(
                        trackID: track.videoId, work: "lock-motion")
                else { return }
                let got = await AlohaMotionCoverStore.shared.lockVideo(for: track)
                // Heat (Jack 2026-12-27): a miss used to clear
                // the attempt mark and refresh Now Playing,
                // which re-entered here at once — a busy loop
                // (negative-cache hit) or unspaced network
                // retries (unmatched). Keep the mark; only a
                // landed tall cut needs the refresh.
                if got != nil { self.updateNowPlaying() }
            }
        }
        guard let video = tall
            ?? AlohaMotionCoverStore.shared.cached(for: track) else {
            return nil
        }
        // Cache per cut file, so tall landing replaces
        // the interim square instead of hitting its entry.
        let id = baseID + "|" + video.lastPathComponent
        if let cached = lockMotionCache[id] as? MPMediaItemAnimatedArtwork,
           let key = lockMotionKeys[id] {
            return (key, cached)
        }
        guard let preview = lockMotionPreview[id] else {
            if lockMotionAttempted.insert("preview|" + id).inserted {
                Task { [weak self] in
                    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: video))
                    gen.maximumSize = CGSize(width: 768, height: 1024)
                    if let frame = try? await gen.image(at: .zero).image {
                        // batchMZ: cap like artworkCache
                        // (8); unbounded previews were
                        // ~3 MB decoded per album, kept
                        // for the process life.
                        if let self, self.lockMotionPreview.count >= 8 {
                            self.lockMotionPreview.removeAll()
                            self.lockMotionCache.removeAll()
                            self.lockMotionKeys.removeAll()
                        }
                        self?.lockMotionPreview[id] = UIImage(cgImage: frame)
                        self?.updateNowPlaying()
                    }
                    // Preview miss keeps its mark too: the
                    // 30 s safety refresh would otherwise
                    // re-generate every half minute forever.
                }
            }
            return nil
        }
        // Key by the video's own aspect (preview frame):
        // near-square goes 1x1, tall goes 3x4. artworkID
        // carries the variant so the system detects a
        // change of cut for the same album.
        let aspect = preview.size.height > 0
            ? preview.size.width / preview.size.height : 1
        let key = aspect > 0.875
            ? MPNowPlayingInfoProperty1x1AnimatedArtwork
            : MPNowPlayingInfoProperty3x4AnimatedArtwork
        let animated = MPMediaItemAnimatedArtwork(
            artworkID: id + "|" + key,
            previewImageRequestHandler: { _ in preview },
            videoAssetFileURLRequestHandler: { _ in video })
        lockMotionCache[id] = animated
        lockMotionKeys[id] = key
        return (key, animated)
    }

    private func fetchArtwork(for track: PlaylistTrack) {
        if artworkCache[track.videoId] != nil {
            updateNowPlaying()
            return
        }
        // (1.0.81) A cached song's own cover file first — Yingxia
        // `PosterLoader` (`App/GlassKit.swift:1471`): "Saved songs
        // keep their covers, for listening with no connection."
        if let local = localCoverURL(for: track),
           let data = try? Data(contentsOf: local),
           let image = UIImage(data: data) {
            // Heat audit: 1024 artwork per song was kept
            // for the whole session; cap the cache.
            if artworkCache.count >= 8 { artworkCache.removeAll() }
            artworkCache[track.videoId] = Self.lockScreenArtwork(image)
            if currentTrack?.videoId == track.videoId {
                updateNowPlaying()
            }
            return
        }
        guard let url = track.coverURL else { return }
        Task(priority: .utility) { [weak self] in
            // Stall supplement: the 1024 download
            // waits for a stable buffer instead of
            // racing the song's first seconds.
            guard let self,
                  await self.waitForStablePlayback(
                    trackID: track.videoId, work: "artwork1024")
            else { return }
            // 1024 tier first, original as fallback.
            for candidate in [Self.artwork1024URL(url), url] {
                let data: Data?
                if MusicOwnArtwork.handles(candidate) {
                    data = await MusicOwnArtwork.data(for: candidate)
                } else {
                    data = try? await URLSession.shared.data(from: candidate).0
                }
                guard let data, let image = UIImage(data: data) else { continue }
                if artworkCache.count >= 8 { artworkCache.removeAll() }
                artworkCache[track.videoId] = Self.lockScreenArtwork(image)
                if currentTrack?.videoId == track.videoId {
                    updateNowPlaying()
                }
                return
            }
            log("Artwork fetch failed for \(track.videoId)")
        }
    }
}

// MARK: - HLS download helpers (1.0.79)
//
// Shared by the four workers of `downloadHLS`'s task group: a lock
// each, so the workers need no `await` to count bytes or take the
// next part, and no MainActor state is touched off the main actor
// (the queue's `report` is only called from `downloadHLS` itself).

/// Bytes landed for one HLS download.
private final class HLSByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int64 = 0

    func add(_ count: Int64) -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        value += count
        return value
    }

    func total() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// Chunked file/head fetch on a background delegate queue — the
/// transfer half of `downloadFile` / `sniffDownloadSource`.
///
/// Why not `URLSession.bytes`: that sequence yields one byte at a
/// time, and from the `@MainActor` player every byte was an async
/// iteration on the main actor — millions per song. That capped
/// download speed at main-actor scheduling pace and kept a core
/// busy (and the phone hot) for the whole transfer, two songs at
/// a time. A data-task delegate instead receives network-sized
/// `Data` chunks on its own serial queue and writes them straight
/// to the `.part` file; the main actor only hears progress, at
/// most every 256 KB (the queue ticks once a second anyway).
///
/// Semantics are the old ones, unchanged: the response decision
/// (`DownloadRangeDecision`) runs before any byte is written —
/// 206 resumes at the part file's end only when the range start
/// and total match the part's file, a 200 to a range request or a
/// 416 restarts, 401/403/404/410 report expired so the caller
/// re-resolves. Cancelling the awaiting task cancels the data
/// task and throws `CancellationError`, keeping the partial file
/// for resume (pause/cancel in `DownloadQueue`).
private final class ChunkedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum FileOutcome {
        case finished(mimeType: String?)
        case restart
        case expired(Int)
        case http(Int)
    }

    private enum Sink {
        case file(partURL: URL, offset: Int64, expectedLength: Int64?)
        case head(limit: Int)
    }

    private let sink: Sink
    private let report: (@MainActor @Sendable (Int64, Int64?) -> Void)?
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Any, Error>?
    private var task: URLSessionDataTask?
    private var session: URLSession?
    private var cancelled = false
    // Delegate-queue state (serial queue, so no lock needed).
    private var handle: FileHandle?
    private var headData = Data()
    private var mimeType: String?
    private var received: Int64 = 0
    private var expected: Int64?
    private var lastReported: Int64 = 0
    private var preset: Result<Any, Error>?

    private init(sink: Sink, report: (@MainActor @Sendable (Int64, Int64?) -> Void)?) {
        self.sink = sink
        self.report = report
    }

    static func file(request: URLRequest, partURL: URL, offset: Int64, expectedLength: Int64?,
                     report: @escaping (Int64, Int64?) -> Void) async throws -> FileOutcome {
        let download = ChunkedDownload(sink: .file(partURL: partURL, offset: offset, expectedLength: expectedLength),
                                       report: { received, expected in report(received, expected) })
        return try await download.run(request: request) as! FileOutcome
    }

    /// First `limit` bytes plus the response MIME type; a non-2xx
    /// answer throws `PlaylistError.httpStatus` before its body is
    /// read, as the old sniff did.
    static func head(request: URLRequest, limit: Int) async throws -> (Data, String?) {
        let download = ChunkedDownload(sink: .head(limit: limit), report: nil)
        return try await download.run(request: request) as! (Data, String?)
    }

    private func run(request: URLRequest) async throws -> Any {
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

    private func finish(_ result: Result<Any, Error>) {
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

    private func sendReport(_ received: Int64, _ expected: Int64?) {
        guard let report else { return }
        // FIFO on the main queue, so the meter never goes backwards.
        DispatchQueue.main.async { MainActor.assumeIsolated { report(received, expected) } }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            preset = .failure(PlaylistError.httpStatus(0))
            completionHandler(.cancel)
            return
        }
        mimeType = http.mimeType
        switch sink {
        case .head:
            guard (200..<300).contains(http.statusCode) else {
                preset = .failure(PlaylistError.httpStatus(http.statusCode))
                completionHandler(.cancel)
                return
            }
            completionHandler(.allow)
        case .file(let partURL, let offset, let expectedLength):
            switch DownloadRangeDecision.decide(statusCode: http.statusCode, requestedRange: offset > 0) {
            case .proceed:
                if offset > 0 {
                    let total = DownloadRangeDecision.total(fromContentRange: http.value(forHTTPHeaderField: "Content-Range"))
                    let start = DownloadRangeDecision.start(fromContentRange: http.value(forHTTPHeaderField: "Content-Range"))
                    guard start == offset, expectedLength == nil || total == expectedLength else {
                        // Not the same file the part came from.
                        preset = .success(FileOutcome.restart)
                        completionHandler(.cancel)
                        return
                    }
                    expected = total ?? expectedLength
                } else {
                    expected = http.expectedContentLength > 0 ? http.expectedContentLength : nil
                }
                if !FileManager.default.fileExists(atPath: partURL.path) {
                    _ = FileManager.default.createFile(atPath: partURL.path, contents: nil)
                }
                guard let handle = FileHandle(forWritingAtPath: partURL.path) else {
                    preset = .failure(URLError(.cannotWriteToFile))
                    completionHandler(.cancel)
                    return
                }
                self.handle = handle
                do {
                    if offset > 0 { try handle.seekToEnd() } else { try handle.truncate(atOffset: 0) }
                } catch {
                    preset = .failure(error)
                    completionHandler(.cancel)
                    return
                }
                received = offset
                lastReported = offset
                // The meter starts where the part ends, so the row
                // does not drop back to zero on a resume.
                if offset > 0 { sendReport(offset, expected) }
                completionHandler(.allow)
            case .restart:
                preset = .success(FileOutcome.restart)
                completionHandler(.cancel)
            case .expired(let status):
                preset = .success(FileOutcome.expired(status))
                completionHandler(.cancel)
            case .http(let status):
                preset = .success(FileOutcome.http(status))
                completionHandler(.cancel)
            }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        switch sink {
        case .head(let limit):
            headData.append(data.prefix(limit - headData.count))
            if headData.count >= limit { dataTask.cancel() }
        case .file:
            do {
                try handle?.write(contentsOf: data)
            } catch {
                preset = .failure(error)
                dataTask.cancel()
                return
            }
            received += Int64(data.count)
            if received - lastReported >= 256 * 1024 {
                lastReported = received
                sendReport(received, expected)
            }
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
            // Head mode cancels itself once it has enough bytes;
            // that cancel is success, not failure.
            if case .head(let limit) = sink, headData.count >= limit {
                finish(.success((headData, mimeType)))
            } else if wasCancelled || (error as? URLError)?.code == .cancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
            return
        }
        switch sink {
        case .head:
            finish(.success((headData, mimeType)))
        case .file:
            sendReport(received, expected)
            finish(.success(FileOutcome.finished(mimeType: mimeType)))
        }
    }
}

/// Parts handed out one at a time to the four workers — Yingxia
/// `WorkQueue` (`Sources/TVCore/DownloadTransfer.swift:1286-1328`).
private final class HLSWorkQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var parts: [HLSPlaylist.Part]
    private var position = 0

    init(parts: [HLSPlaylist.Part]) { self.parts = parts }

    func next() -> HLSPlaylist.Part? {
        lock.lock()
        defer { lock.unlock() }
        guard position < parts.count else { return nil }
        defer { position += 1 }
        return parts[position]
    }
}

/// The next song's player, item and tap, made before a crossfade
/// (Yingxia `MusicCrossfadeHandoff`,
/// `App/MusicPlaybackSession.swift:1870-1891`). The payload is
/// Aloha's counterpart of Yingxia's selection: what the branch
/// that would have loaded the song sets on the player.
@MainActor private final class MusicCrossfadeHandoff {
    enum Payload {
        case local((url: URL, candidate: DownloadCandidate, probe: DownloadProbe))
        case own(ResolvedSourceStream)
        case media(ResolvedMedia)
        case source(ResolvedSource)
    }

    let trackID: String
    let payload: Payload
    let player: AVPlayer
    let item: AVPlayerItem
    let tap: MusicAudioTap
    let url: URL
    /// The tap is on, so the song can fade in.
    var ready = false
    var task: Task<Void, Never>?
    /// Set when the fade starts: its length, and the outgoing
    /// song's tap.
    var fading = 0.0
    var outgoing: MusicAudioTap?
    /// The AutoMix plan this transition runs, when planned.
    var autoMixPlan: AlohaAutoMixPlan?

    init(trackID: String, payload: Payload, player: AVPlayer, item: AVPlayerItem,
         tap: MusicAudioTap, url: URL) {
        self.trackID = trackID
        self.payload = payload
        self.player = player
        self.item = item
        self.tap = tap
        self.url = url
    }
}
