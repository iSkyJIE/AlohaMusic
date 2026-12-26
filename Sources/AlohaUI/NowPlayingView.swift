// MARK: - Full-screen Now Playing (1.0.26 faithful port)
//
// The standard page is a line-for-line port of Yingxia's
// `MusicNowPlayingScreen.standard` (GPL-3.0, jo32/tvbox-silicon;
// this plugin is AGPL-3.0), not a redraw: the same Group, the
// same overlay order, the same numbers. 1.0.9–1.0.25 each redrew
// the layout and Jack rejected all fifteen on device, so 1.0.26
// copies Yingxia's code and adapts only type names (Yingxia's
// store -> PlayerViewModel), unavailable APIs, and Jack's rule
// that glass/studio stay themselves sideways (Yingxia forces
// standard sideways except turntable; Jack explicitly rejects
// that for Aloha).
//
// Yingxia's structure, in order:
//   - `sideways` is `verticalSizeClass == .compact` from the
//     environment — no GeometryReader, no container frame, no
//     passed sizes, no safe-area ignore on the page. The page
//     is laid out by the presentation itself.
//   - Portrait: VStack(spacing: 0) { panel ? compact header +
//     panel : Spacer(12) + EMPTY square placeholder + Spacer(12)
//     + full header; controls }. Landscape: HStack(spacing: 28)
//     { placeholder | right column; panel ? left column +
//     panel }.
//   - The cover is an EMPTY `Color.clear.aspectRatio(1, .fit)`
//     placeholder holding the matched-geometry source; the
//     artwork is drawn ONCE in a Group-level `.overlay`, before
//     padding, with `matchedGeometryEffect(isSource: false)`.
//     No image ever lives inside a box: 1.0.25 put the
//     AsyncImage inside the square box and the loaded image's
//     intrinsic 16:9 drove the layout on device
//     (place 490x274 / 530x297 / 832x465 / 774x433).
//   - Padding: horizontal 28, top 56 sideways-or-panel / 30,
//     bottom 6. Close chevron + grabber in a top overlay (16
//     horizontal, 8 top; grabber itself +8 top). Background:
//     blurred cover + average-colour gradient (black 0.2 top
//     -> 0.62 bottom), ignoresSafeArea. Forced dark, white
//     foreground/tint. `.presentationDragIndicator(.visible)`.
//     (Yingxia's `.presentationBackground` is sheet-only and
//     dead in our fullScreenCover; the gradient is already the
//     page background.)
//   - Controls in Yingxia's order/paddings: scrubber top 16,
//     status row (26pt fixed, top 2), transport (84pt, 72pt
//     control frames), volume top 4, bottom bar 50pt.
//   - The opening is Yingxia's `MusicNowPlayingOpening` +
//     `PresentationLanded`: the player is built only once the
//     presented screen has come to rest (transition
//     coordinator / display link following the window layer to
//     within 1.5pt of full size / viewDidAppear / 1s fallback),
//     never after a fixed sleep. 1.0.25 built after a fixed
//     0.25s sleep — mid-transition, at a half-way size.
//   - The 1.0.23 diagnostic readout (yellow DBG numbers
//     on black, fed by background GeometryReaders) was
//     removed in 1.0.40 (Jack 2026-12-08 15:58 HST: it was
//     for testing and never left): Yingxia has no such
//     readout, and the layout was proven on device.
//   - Skins (glass / studio / turntable) live in
//     MusicPlayerSkins.swift, ported the same way; this file
//     keeps the standard page plus the shared subviews the
//     skins reuse (SeekBar, VolumeBar, AirPlayButton,
//     UpNextPanelView).
//
// Known gaps vs Yingxia (not claimed): no crossfade in the
// artwork (AsyncImage, no MusicLargeArtwork fades); no
// audio-level tap for the studio wave (an HLS stream reads
// nothing through Yingxia's tap either, so the wave's
// middling motion matches). The zoom from the mini player,
// the lyrics' timing bar and the wait screen's BreathingField
// dots landed in 1.0.101.
// PlayerViewModel stays the single source of truth; this view
// only reads and sends commands.

import SwiftUI
import UIKit
import AVFoundation
import AVKit
import MediaPlayer

/// The appearance Studio follows, resolved explicitly
/// (Jack 2026-12-20: light system, Studio still dark).
/// `preferredColorScheme(nil)` does not undo the `.dark`
/// the other skins force on this same cover — switching
/// style inside the cover left the hosting traits dark,
/// so StudioPalette's dynamic colours all resolved dark.
/// Resolve the same way the app root does (Custom's
/// scheme, else the appearance pick, else the system)
/// and hand Studio the concrete scheme.
enum StudioAppearance {
    static func resolved(settings: PluginSettings) -> ColorScheme {
        if let custom = settings.customScheme { return custom }
        switch UserDefaults.standard.string(forKey: "aloha.appearance") {
        case "light": return .light
        case "dark": return .dark
        default:
            return UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light
        }
    }
}

/// Duo corner avoidance (Jack 2026-12-21): the only
/// place that must stay clear is the camera corner —
/// portrait top-right, landscape rotated one way
/// top-left, rotated the other way bottom-right.
/// Everything else fills. The old landscape-only fill
/// padded the whole camera-side column full height and
/// portrait honoured the side safe area, so every skin
/// left a tall empty band. Now the player root ignores
/// the horizontal safe area in every Duo morphology
/// (outer 466x678 either way round, inner wide/tall)
/// and hands the corner down through the environment;
/// each skin pads only its top row (top corners) or
/// bottom row (bottom corner) on the camera side.
/// Backgrounds and artwork fill under the corner;
/// buttons and text rows stay clear of it. The corner
/// comes from ReservedRegion occlusion (iOS 27.1+,
/// frame includes its margins) when the system reports
/// one; portrait is always top-right (the status column
/// sits there whether or not the camera reports), and
/// pre-27.1 landscape falls back to device orientation
/// (landscapeLeft puts the portrait top-right camera at
/// the top-left, landscapeRight at the bottom-right).
/// Inner landscape with the camera hidden reports no
/// occlusion and fills edge to edge with no padding.
struct DuoCornerAvoidance: Equatable {
    enum Corner: Equatable {
        case none, topLeading, topTrailing, bottomLeading, bottomTrailing
    }
    var corner: Corner = .none
    /// Extra padding for the corner row, beyond the
    /// ~16pt every skin already carries.
    var inset: CGFloat = 0
    var topLeadingInset: CGFloat { corner == .topLeading ? inset : 0 }
    var topTrailingInset: CGFloat { corner == .topTrailing ? inset : 0 }
    var bottomLeadingInset: CGFloat { corner == .bottomLeading ? inset : 0 }
    var bottomTrailingInset: CGFloat { corner == .bottomTrailing ? inset : 0 }
}

private struct DuoCornerKey: EnvironmentKey {
    static let defaultValue = DuoCornerAvoidance()
}

extension EnvironmentValues {
    var duoCorner: DuoCornerAvoidance {
        get { self[DuoCornerKey.self] }
        set { self[DuoCornerKey.self] = newValue }
    }
}

private struct DuoCameraFill<Content: View>: View {
    @ViewBuilder var content: (DuoCornerAvoidance) -> Content

    var body: some View {
        GeometryReader { proxy in
            let corner = cornerAvoidance(size: proxy.size, proxy: proxy)
            content(corner)
                .environment(\.duoCorner, corner)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container,
                         edges: isDuo(windowSize) ? .horizontal : [])
    }

    private var windowSize: CGSize {
        UIApplication.shared.appWindowScene?.keyWindow?.bounds.size ?? .zero
    }

    /// Outer (466x678 either orientation) or inner
    /// (short side over 520, long side over 680), phone
    /// idiom only — ordinary phones and iPads keep their
    /// safe area untouched.
    private func isDuo(_ size: CGSize) -> Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        let short = min(size.width, size.height)
        let long = max(size.width, size.height)
        let outer = (430...500).contains(short) && (600...730).contains(long)
        let inner = short > 520 && long > 680
        return outer || inner
    }

    private func cornerAvoidance(size: CGSize,
                                 proxy: GeometryProxy) -> DuoCornerAvoidance {
        guard isDuo(size) else { return DuoCornerAvoidance() }
        let window = UIApplication.shared.appWindowScene?.keyWindow
        let leftInset = window?.safeAreaInsets.left ?? 0
        let rightInset = window?.safeAreaInsets.right ?? 0
        let frames = occlusionFrames(proxy: proxy)
        func avoidance(_ corner: DuoCornerAvoidance.Corner,
                       extent: CGFloat) -> DuoCornerAvoidance {
            let extent = extent > 0 ? extent : 84
            return DuoCornerAvoidance(
                corner: corner,
                inset: max(0, min(extent, 84) - 16))
        }
        if size.height >= size.width {
            // Portrait: camera/status column top-right.
            var extent = rightInset
            for frame in frames ?? []
            where frame.intersects(CGRect(origin: .zero, size: size)) {
                extent = max(extent, size.width - frame.minX)
            }
            return avoidance(.topTrailing, extent: extent)
        }
        if let frames {
            // No occlusion reported: inner camera hidden,
            // fill everything.
            guard let frame = frames
                .filter({ $0.intersects(CGRect(origin: .zero, size: size)) })
                .max(by: { $0.width * $0.height < $1.width * $1.height })
            else { return DuoCornerAvoidance() }
            let leading = frame.midX < size.width / 2
            let top = frame.midY < size.height / 2
            let corner: DuoCornerAvoidance.Corner =
                top ? (leading ? .topLeading : .topTrailing)
                    : (leading ? .bottomLeading : .bottomTrailing)
            return avoidance(corner,
                             extent: leading ? frame.maxX
                                             : size.width - frame.minX)
        }
        // Pre-27.1: orientation names the corner.
        switch UIDevice.current.orientation {
        case .landscapeLeft:
            return avoidance(.topLeading, extent: leftInset)
        case .landscapeRight:
            return avoidance(.bottomTrailing, extent: rightInset)
        default:
            return leftInset >= rightInset
                ? avoidance(.topLeading, extent: leftInset)
                : avoidance(.bottomTrailing, extent: rightInset)
        }
    }

    /// nil before iOS 27.1 (no ReservedRegion); an empty
    /// array means no active occlusion (inner camera
    /// hidden), which fills fully in landscape.
    private func occlusionFrames(proxy: GeometryProxy) -> [CGRect]? {
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .occlusion).map(\.frame)
        }
        return nil
    }
}

struct NowPlayingView: View {
    let player: PlayerViewModel
    /// The home view model (1.0.114), for the menu's Add to
    /// Playlist submenu and the album-on-screen check. A plain
    /// `let`: this page must not re-run when the home model
    /// publishes — the menu observes it itself.
    let viewModel: AlohaViewModel

    /// Which panel replaces the cover position (none = cover).
    private enum Panel {
        case none
        case lyrics
        case upNext
    }

    @State private var panel: Panel = .none
    /// Music Settings › Auto-Hide Controls in Lyrics (#8165, Yingxia
    /// `MusicNowPlayingScreen.swift:19-20`): off unless switched on.
    @AppStorage("aloha.musicLyricsAutoHide") private var lyricsAutoHide = false
    @AppStorage("aloha.musicLyricsAutoHideSeconds") private var lyricsAutoHideSeconds = 3
    /// Full-height lyrics: the title's and controls' measured heights, and the safe area the lines run into
    /// (Yingxia :21-23).
    @State private var lyricsHeader: CGFloat = 0
    @State private var lyricsControls: CGFloat = 0
    @State private var lyricsInsets = EdgeInsets()
    /// With the lyrics open and the song playing, the title, the scrubber and the buttons fade after a few
    /// seconds untouched, leaving the lines alone (#8165); a tap anywhere brings them back (Yingxia :39-40).
    @State private var lyricsAlone = false
    @State private var lyricsIdle: Task<Void, Never>?
    /// Whether the lyrics' timing bar is up over the panel (Yingxia `showsTiming`, `MusicNowPlayingScreen.swift:28`).
    @State private var showsTiming = false
    /// The cover shrunk to 48px for the standard backdrop's two turning layers (Yingxia `MusicArtworkBackdrop.thumbnail`).
    @State private var backdropThumbnail: (url: URL, image: CGImage)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Which sheet the "..." menu opened (song info, lyrics editor, lyrics timing, channels): owned
    /// here, not by the menu — Yingxia owns the same states on its screen (`showsChannels` /
    /// `showsSongInfo` / `showsLyricsPicker` / `showsTiming`, `MusicNowPlayingScreen.swift:19-26`).
    /// A presented sheet stays put across parent re-renders: sheet presentation is driven by this
    /// item's presence, not by body evaluation, so the 0.5s playback ticks cannot disturb it.
    @State private var menuSheet: MoreMenuSheet?
    @StateObject private var averageColor = CoverAverageColor()
    /// Yingxia's matched-geometry namespace for the cover:
    /// the empty placeholder (and the 72pt compact slot)
    /// are the source, the page-level artwork overlay is
    /// `isSource: false`.
    @Namespace private var cover
    /// Yingxia's `sideways`, verbatim: the environment
    /// vertical size class. 1.0.21/1.0.22 read it from a
    /// GeometryReader / live traits instead, on the theory
    /// the environment class goes stale on Duo after
    /// unfolding — but the container-geometry sideways was
    /// itself a deviation, and 1.0.25 (which used it, plus a
    /// root GeometryReader, explicit frames and passed sizes)
    /// still failed on device in every morphology. 1.0.26
    /// copies Yingxia: the environment class, nothing else.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    // No @Environment(\.duoCorner) here: this view sits outside
    // DuoCameraFill, so that read was always the default; the
    // corner is threaded into content(corner:) instead.

    private var sideways: Bool { verticalSizeClass == .compact }

    /// The panel actually shown: landscape always carries lyrics unless Up Next is chosen.
    private var effectivePanel: Panel { sideways && panel == .none ? .lyrics : panel }
    /// Upright lyrics whose controls hide by themselves take the whole height; with the controls always up,
    /// the lines stay between the title and them (Yingxia :216).
    private var fullLyrics: Bool { lyricsAutoHide && !sideways && panel == .lyrics }
    /// How far the title reaches down, and the controls up, over full-height lyrics (Yingxia
    /// `MusicNowPlayingScreen.swift:229-232`: panelTop 56 / bottom 6).
    private var lyricsTop: CGFloat { lyricsInsets.top + 56 + lyricsHeader }
    private var lyricsBottom: CGFloat { lyricsInsets.bottom + 6 + lyricsControls }

    /// Full-height lyrics fade out behind the title and controls while those show (Yingxia :224-235).
    private var lyricsMask: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: .clear, location: 0.8), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: lyricsTop)
                Color.black
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .clear, location: 0.12)], startPoint: .top, endPoint: .bottom)
                    .frame(height: lyricsBottom)
            }
            Color.black.opacity(lyricsAlone ? 1 : 0)
        }
    }

    /// Shows the controls again and, with the lyrics open and the song playing, fades them after three seconds
    /// untouched (#8165, Yingxia :312-322). Only with lines to read; never with VoiceOver, nor while the
    /// timing bar is up. Guard uses the effective panel so landscape lyrics hide too.
    private func wakeLyrics() {
        lyricsIdle?.cancel()
        if lyricsAlone { withAnimation(.smooth(duration: 0.3)) { lyricsAlone = false } }
        guard lyricsAutoHide, effectivePanel == .lyrics, player.isPlaying,
              player.lyricsStore?.lyrics?.lines.isEmpty == false, !showsTiming,
              !UIAccessibility.isVoiceOverRunning else { return }
        lyricsIdle = Task { @MainActor in
            try? await Task.sleep(for: .seconds(min(60, max(1, lyricsAutoHideSeconds))))
            guard !Task.isCancelled, lyricsAutoHide, effectivePanel == .lyrics, player.isPlaying,
                  player.lyricsStore?.lyrics?.lines.isEmpty == false, !showsTiming else { return }
            withAnimation(.smooth(duration: 0.6)) { lyricsAlone = true }
        }
    }

    // Duo landscape fill lives in DuoCameraFill below:
    // the full width is used and only the camera's
    // occlusion region is kept clear (Jack 2026-12-21).

    /// The page is always presented full-screen here, so
    /// Yingxia's `coversScreen` is true.
    private var coversScreen: Bool { true }

    /// The 1.0.23 diagnostic readout and its feeding
    /// GeometryReaders were removed in 1.0.40 (Jack
    /// 2026-12-08 15:58 HST: testing-only numbers, never
    /// to ship): Yingxia has no such readout. The state
    /// and the background readers fed only the readout
    /// and never fed layout, so removing them changes
    /// nothing about the layout.

    var body: some View {
        // 1.0.26: Yingxia's page has NO root GeometryReader,
        // no explicit container frame and no safe-area ignore
        // — the page is laid out by the presentation itself
        // (host-root fullScreenCover, see AlohaModule).
        // The 1.0.25 root GeometryReader + containerSize state
        // + explicit frames + passed sizes were a deviation
        // that did not control the layout on device.
        // 1.0.40 removed the last background GeometryReader
        // with the DBG readout: it fed only the readout.
        // The four sheets the "..." menu opens (song info,
        // lyrics editor, lyrics timing, channels) live on
        // this view as `menuSheet`, as on Yingxia's screen.
        DuoCameraFill { corner in content(corner: corner) }
        // Studio colour isolation (Jack 2026-12-23): the
        // skin scheme/foreground belong to the player page
        // only, applied BEFORE the sheet. After the sheet
        // they wrapped the menu pages too — Studio light
        // scheme + white foreground made every … menu page
        // white-on-white.
        .preferredColorScheme(player.presentedStyle == .studio
            ? StudioAppearance.resolved(settings: viewModel.settingsStore.settings)
            : .dark)
        .foregroundStyle(player.presentedStyle == .studio ? Color.primary : Color.white)
        .sheet(item: $menuSheet) { sheet in
            Group {
            switch sheet {
            case .songInfo:
                SongInfoSheet(player: player)
            case .lyricsEditor:
                if let track = player.currentTrack, let store = player.lyricsStore {
                    LyricsEditorView(store: store, track: track)
                }
            case .lyricsPicker:
                if let track = player.currentTrack, let store = player.lyricsStore {
                    LyricsPickerView(store: store, track: track, accent: player.themeAccent, amber: player.themeAmber)
                }
            case .lyricsAppearance:
                NavigationStack {
                    LyricsAppearanceView(settingsStore: viewModel.settingsStore)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L.string("settings.done")) { menuSheet = nil }
                            }
                        }
                }
            case .channels:
                ChannelsSheet(player: player)
            case .sourcePicker:
                AlohaSourcePickerSheet(player: player)
            case .sound:
                NavigationStack {
                    MusicSoundForm(accent: player.themeAccent, amber: player.themeAmber,
                                   settingsStore: viewModel.settingsStore)
                        .navigationTitle("")
                        .alohaHiddenNavigationBarBackground()
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L.string("settings.done")) { menuSheet = nil }
                            }
                        }
                }
            }
            }
            // Menu pages follow the app appearance, never
            // the skin's (Studio isolation above).
            .preferredColorScheme(StudioAppearance.resolved(settings: viewModel.settingsStore.settings))
            .foregroundStyle(.primary)
        }
        // Instrumental versions to pick from (Yingxia
        // `MusicInstrumentalChoiceHost`, `MusicRadioViews.swift:66-94`).
        .confirmationDialog(L.string("nowplaying.instrumental.title"),
                            isPresented: Binding(get: { player.instrumentalChoice != nil },
                                                 set: { if !$0 { player.instrumentalChoice = nil } }),
                            titleVisibility: .visible) {
            if let choice = player.instrumentalChoice {
                ForEach(choice.versions) { version in
                    Button(Self.instrumentalLabel(version)) {
                        player.instrumentalChoice = nil
                        player.playNow(version)
                    }
                }
            }
            Button(L.string("lyrics.cancel"), role: .cancel) {}
        } message: {
            if let choice = player.instrumentalChoice {
                Text(verbatim: choice.original.title + " · " + (choice.original.displayArtist ?? ""))
            }
        }
        .interactiveDismissDisabled(player.presentedStyle == .turntable)
        .onAppear {
            averageColor.load(url: player.currentCoverURL)
        }
        .onChange(of: player.currentTrack?.videoId) { _ in
            averageColor.load(url: player.currentCoverURL)
            // PlaybackSourcePicker dismisses when the song
            // moves on, as in the 简约 skin.
            if menuSheet == .sourcePicker { menuSheet = nil }
        }
        .onChange(of: panel) { _, _ in showsTiming = false }
        .task(id: player.currentTrack?.videoId) {
            // The song's music video is looked up while the page
            // is up, so the menu's Play MV appears only once one
            // is found (Yingxia `MusicVideoLookup`,
            // `App/MusicVideoViews.swift:25-40`).
            await player.lookupMusicVideoForCurrentTrack()
        }
        .task(id: player.currentTrack?.videoId) {
            // While this song plays, the next song's cover is fetched so its backdrop is ready
            // (Yingxia `MusicNowPlayingScreen.swift:66-71`: the average colour, then the next track's artwork).
            guard let next = player.upNextTracks.first?.track, let url = next.coverURL,
                  url != player.currentCoverURL, !url.isFileURL else { return }
            _ = await CoverImageCache.shared.data(for: url)
        }
    }

    // MARK: - Skin dispatch

    @ViewBuilder
    private func content(corner: DuoCornerAvoidance) -> some View {
        // 1.0.26: no forcing, no pinning. Yingxia forces the
        // standard layout sideways except turntable
        // (MusicNowPlayingScreen `shown`), but Jack wants the
        // chosen skin to stay itself in landscape — glass and
        // studio turning into standard on rotate is the bug he
        // reported (2026-12-08 01:53 / 01:55 HST). Each skin
        // lays out in both orientations, from its own
        // GeometryReader where Yingxia has one, and nothing is
        // passed down: the 1.0.25 pinning (root containerSize
        // + explicit frames + passed sizes) was a deviation
        // from Yingxia and did not control the layout.
        switch player.presentedStyle {
        case .standard:
            standardPage(corner: corner)
        case .glass:
            // Yingxia passes the same `moreMenu` in with the skin's own label (17pt in 34pt).
            GlassSkinView(player: player, menu: moreMenu(labelStyle: .glass))
        case .studio:
            // Yingxia passes the same `moreMenu` in with the skin's own label (15pt in 36pt).
            StudioSkinView(player: player, menu: moreMenu(labelStyle: .studio))
        case .turntable:
            // Yingxia passes the same `moreMenu` in with the skin's own label (17pt in 40pt).
            TurntableSkinView(player: player, menu: moreMenu(labelStyle: .turntable))
        case .coda:
            // Coda's own label: title3 semibold ellipsis in 40pt (NowPlayingView.swift:1625-1635).
            CodaPlayerSkinView(player: player, viewModel: viewModel, menu: moreMenu(labelStyle: .coda))
        }
    }

    // MARK: - Standard page (Yingxia `standard`, 1.0.26)

    /// Yingxia's `standard(music)`, verbatim in structure
    /// and numbers: the portrait/landscape stack in a Group,
    /// the artwork drawn ONCE in a Group-level overlay BEFORE
    /// padding, Yingxia's portrait padding (horizontal 28
    /// in portraitContent, top 30 / panel 56, bottom 6;
    /// landscape split geometry solved in
    /// landscapeContent), white foreground
    /// and tint, the close chevron + grabber in a top overlay
    /// (only when coversScreen — always true here), the
    /// blurred-cover background ignoring the safe area,
    /// forced dark, `.presentationDragIndicator(.visible)`.
    /// Yingxia's `.presentationBackground` is sheet-only and
    /// dead in our fullScreenCover; the same gradient is
    /// already the page background (see `standardBackground`).
    private func standardPage(corner: DuoCornerAvoidance) -> some View {
        Group {
            if sideways {
                landscapeContent(corner: corner)
            } else {
                portraitContent(corner: corner)
            }
        }
        .overlay { artworkOverlay.opacity(lyricsAlone ? 0 : 1) }
        // Any touch on the page wakes the faded controls, the buttons under it still taking theirs
        // (Yingxia :166-174).
        .simultaneousGesture(TapGesture().onEnded { wakeLyrics() })
        .onChange(of: panel) { _, _ in wakeLyrics() }
        .onChange(of: player.isPlaying) { _, _ in wakeLyrics() }
        .onChange(of: showsTiming) { _, _ in wakeLyrics() }
        .onChange(of: player.lyricsStore?.lyrics?.lines.count) { _, _ in wakeLyrics() }
        .onChange(of: lyricsAutoHide) { _, _ in wakeLyrics() }
        .onChange(of: lyricsAutoHideSeconds) { _, _ in wakeLyrics() }
        .onDisappear { lyricsIdle?.cancel() }
        // The full-screen close button sits in the top overlay
        // (8pt + 40pt). A sideways cover, or the small cover
        // beside the title with a panel open, starts at the
        // very top of the content, so both must clear that row:
        // otherwise the button lands on the artwork (#4532).
        // Portrait heights/spacings are Yingxia's
        // (`MusicNowPlayingScreen.swift:186-188`): top 30,
        // 56 with a panel open, bottom 6. Landscape solves
        // the minimal split geometry itself in
        // landscapeContent, so no page padding there.
        // Full-height lyrics carry that padding on their title and controls instead (Yingxia :181-182).
        .padding(.top, sideways || fullLyrics ? 0 : panel != .none ? 56 : 30)
        .padding(.bottom, sideways || fullLyrics ? 0 : 6)
        .foregroundStyle(.white)
        .tint(.white)
        .overlay(alignment: .top) {
            if coversScreen {
                // The grabber closes, and it is the only thing
                // that does (Yingxia 1.8.52,
                // `MusicNowPlayingScreen.swift:140-157`, #6645):
                // the chevron beside it closed the same screen,
                // a finger's width apart. The tap is on the
                // grabber's own row, wide enough for a thumb.
                Button { player.closeNowPlaying() } label: {
                    grabber
                        // 44pt tall hit row, capsule unchanged at top.
                        .frame(width: 120, height: 44, alignment: .top)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.string("player.close"))
                .accessibilityIdentifier("music.close")
                .padding(.top, 4)
            }
        }
        .background { standardBackground.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(coversScreen ? .dark : nil)
        .presentationDragIndicator(.visible)
    }

    /// The sheet's drag indicator, drawn where the
    /// full-screen form has none: a swipe down still closes
    /// it, and a tap on it closes too (Yingxia 1.8.52,
    /// `MusicNowPlayingScreen.swift:249-255`, #6645).
    private var grabber: some View {
        Capsule()
            .fill(.white.opacity(0.35))
            .frame(width: 36, height: 5)
            .accessibilityHidden(true)
    }

    // MARK: - Standard portrait

    /// Yingxia portrait: no panel — the EMPTY square cover
    /// placeholder between two spacers, then the full header,
    /// then the controls. Panel open — the compact header
    /// first, then the panel in the cover's place.
    private func portraitContent(corner: DuoCornerAvoidance) -> some View {
        // Yingxia portrait geometry
        // (`MusicNowPlayingScreen.swift:186`): horizontal
        // 28; header, cover, panel and controls all share
        // that one width. DuoCameraFill still fills the
        // Duo width and only the camera corner is avoided.
        GeometryReader { proxy in
            let inset: CGFloat = 28
            let width = max(0, proxy.size.width - inset * 2)
            Group {
                if fullLyrics {
                    // The lines run the whole height and the title and controls float over them, as in Music
                    // (Yingxia :131-150): over the lines they come and go without the panel changing height,
                    // so the line being sung stays put.
                    ZStack {
                        panelView
                            .mask { lyricsMask }
                            .ignoresSafeArea(.container, edges: .vertical)
                        VStack(spacing: 0) {
                            header(compact: true, corner: corner)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { lyricsHeader = $0 }
                                .modifier(AlohaChromeFade(hidden: lyricsAlone))
                            Spacer(minLength: 0)
                            VStack(spacing: 0) { controls(corner: corner) }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { lyricsControls = $0 }
                                .modifier(AlohaChromeFade(hidden: lyricsAlone))
                        }
                        .padding(.top, 56).padding(.bottom, 6)
                    }
                    .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { lyricsInsets = $0 }
                } else {
                    VStack(spacing: 0) {
                        if panel != .none {
                            header(compact: true, corner: corner)
                                .modifier(AlohaChromeFade(hidden: lyricsAlone))
                            panelView
                        } else {
                            Spacer(minLength: 12)
                            coverPlaceholder
                            Spacer(minLength: 12)
                            header(compact: false, corner: corner)
                        }
                        VStack(spacing: 0) { controls(corner: corner) }
                            .modifier(AlohaChromeFade(hidden: lyricsAlone))
                    }
                }
            }
            .frame(width: width, height: proxy.size.height)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    // MARK: - Standard landscape

    /// Yingxia landscape: two columns, 28pt apart. No panel —
    /// the EMPTY square cover placeholder on the left, title
    /// + controls on the right. Panel open — compact header +
    /// controls on the left, the panel on the right.
    private func landscapeContent(corner: DuoCornerAvoidance) -> some View {
        // Minimal split layout (Jack 2026-12-21, standard
        // follows minimal): cover + title + controls in
        // the left column, the panel (lyrics, or Up Next
        // when chosen) in the right column, always — the
        // old form put the cover alone on the left with
        // controls on the right, and flipped columns when
        // a panel opened, which is what squeezed the
        // title and cut the right edge in the two
        // rotations. Geometry is the minimal split's
        // (AlohaSplitGeometry / AlohaSplitColumnPlan):
        // half = (width - 44 handle) / 2, left leading
        // margin 24 matching the right trailing margin,
        // controls span half - 32 (24 margin + 8 to the
        // divider), panel takes the rest; top 17,
        // bottom 4 (tightened 2026-12-21 so the cover
        // is not height-starved). The cover is
        // height-limited by the fixed header + controls
        // stack and centred in the controls width, as in
        // the minimal column; surplus height splits
        // above/below the block.
        GeometryReader { proxy in
            let half = max(0, (proxy.size.width - 44) / 2)
            let controlsWidth = max(0, half - 32)
            let panelWidth = max(0, proxy.size.width - half - 24)
            // Jack 2026-12-21: landscape cover too small.
            // The fixed header + controls stack left it
            // height-starved (~143pt on Duo outer), so the
            // page top/bottom and the gaps around the stack
            // give their points to the cover; button sizes
            // and the controls width are untouched.
            let top: CGFloat = 17
            let contentHeight = max(0, proxy.size.height - top - 4)
            // Fixed stack under the cover: header (title3
            // title + artist + format badge) and the
            // compact controls (seek 2+42, status 28,
            // transport 64, bottom bar 2+50).
            // With lyrics up the format badge moves under the scrubber (Yingxia d5239f46e): the header
            // loses its badge line, the controls gain the reserved 22pt row.
            let headerHeight: CGFloat = effectivePanel == .lyrics ? 52 : 72
            let controlsHeight: CGFloat = effectivePanel == .lyrics ? 210 : 188
            let artworkGap: CGFloat = 8
            let coverSide = max(0, min(controlsWidth,
                contentHeight - headerHeight - controlsHeight - artworkGap))
            let surplus = max(0, contentHeight - coverSide - artworkGap
                              - headerHeight - controlsHeight)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: surplus / 2)
                    coverPlaceholder
                        .frame(width: coverSide, height: coverSide)
                        .frame(width: controlsWidth, alignment: .center)
                        // Duo top-left corner: nudge the
                        // cover clear of the camera, as the
                        // minimal column does; the title and
                        // controls below keep the full width.
                        .offset(x: corner.topLeadingInset / 2)
                    Color.clear.frame(height: artworkGap)
                    header(compact: false, corner: corner)
                        .frame(width: controlsWidth)
                        .modifier(AlohaChromeFade(hidden: lyricsAlone))
                    controls(corner: corner, compact: true)
                        .frame(width: controlsWidth)
                        .modifier(AlohaChromeFade(hidden: lyricsAlone))
                    Color.clear.frame(height: surplus / 2)
                }
                .padding(.leading, 24)
                .frame(width: half, height: contentHeight,
                       alignment: .topLeading)
                panelView
                    // Jack 2026-12-21: lyrics sat flush
                    // against the divider (8pt from the
                    // controls); a 24pt leading margin
                    // matches the outer margins.
                    .padding(.leading, 24)
                    .frame(width: panelWidth, height: contentHeight)
                    // Jack 2026-12-23: landscape translation
                    // button at the lyrics' bottom-trailing
                    // corner, referencing the immersive
                    // player's landscape placement
                    // (AlohaCodaPlayerSkin.swift:1055,1104
                    // bottomTrailing overlay on the lyrics
                    // panel; Coda NowPlayingView.swift:476-488).
                    // This replaces the header-row placement,
                    // which crowded the title. Only while
                    // lyrics show; the button itself hides
                    // when the lyrics carry no translation.
                    .overlay(alignment: .bottomTrailing) {
                        if effectivePanel == .lyrics {
                            LyricsTranslationButton(player: player, ink: .white, frame: 38)
                                .padding(.trailing, corner.bottomTrailingInset)
                        }
                    }
                    .padding(.trailing, 24)
            }
            .frame(width: proxy.size.width, height: contentHeight,
                   alignment: .top)
            .padding(.top, top)
            .padding(.bottom, 4)
            .frame(width: proxy.size.width, height: proxy.size.height,
                   alignment: .top)
        }
    }

    // MARK: - Cover / panels

    /// The scrubber, the status row, the transport and the
    /// row of Shuffle, Lyrics, AirPlay, Up Next and Repeat,
    /// in Yingxia's order and paddings (scrubber top 16,
    /// bottom bar top 18; no volume slider — Yingxia 1.8.52,
    /// `MusicNowPlayingScreen.swift:216-228`: the phone's
    /// buttons, Control Center and the AirPlay device set
    /// the volume). The scrubber fill is
    /// white — 0.78 at rest, 1 while dragging (Yingxia
    /// `MusicScrubber`, `MusicPlayerViews.swift:877`; the 1.0.35
    /// theme-accent fill was wrong).
    private func controls(corner: DuoCornerAvoidance,
                          compact: Bool = false) -> some View {
        // Compact is the landscape split column: a
        // tighter rhythm (progress gap 2, transport 64,
        // utility gap 2) so the cover
        // keeps usable height on the short Duo outer
        // landscape; portrait keeps the roomier stack.
        Group {
            SeekBar(player: player, timeSpacing: 6)
                .padding(.top, compact ? 2 : 16)
                // Jack 2026-12-23: in the standard lyrics
                // panel the translation button sits above
                // the scrubber's trailing end, like the
                // immersive player's annotation button over
                // its controls, not in the bottom bar.
                .overlay(alignment: .topTrailing) {
                    // Landscape: the header row sits directly
                    // above the scrubber, so this overlay landed
                    // on the "..." menu (Jack 2026-12-23
                    // screenshot); sideways the button sits at
                    // the lyrics' bottom-trailing corner, as
                    // the immersive player does in landscape
                    // (Jack 2026-12-23, see landscapeContent).
                    if effectivePanel == .lyrics && !compact {
                        LyricsTranslationButton(player: player, ink: .white, frame: 38)
                            .offset(y: -44)
                    }
                }
            if effectivePanel == .lyrics {
                // The format badge under the scrubber while lyrics are up, its row reserved while the
                // format is unavailable so the controls stay put (Yingxia :291-303, d5239f46e).
                ZStack {
                    if let format = player.currentQualityFormat, format.codec != .unknown {
                        Text(format.label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.middle)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 22)
            }
            statusRow
            transportRow(compact: compact)
            bottomBar(corner: corner).padding(.top, compact ? 2 : 18)
        }
    }

    /// Lyrics or Up Next, in the cover's place: under the
    /// title upright, the right-hand column sideways.
    @ViewBuilder
    private var panelView: some View {
        Group {
            // Landscape split: the right column always
            // carries a panel, as in the minimal split —
            // lyrics unless Up Next is chosen. Portrait
            // keeps the cover in the panel's place.
            switch sideways && panel == .none ? .lyrics : panel {
            case .none:
                EmptyView()
            case .lyrics:
                if let store = player.lyricsStore, player.currentTrack != nil {
                    LyricsPanelView(store: store, player: player, fontSize: 28,
                                    topRoom: fullLyrics ? lyricsTop : 0)
                        // The timing over the lines only when asked for in the menu: a tap on the lines or a
                        // scroll puts it away (Yingxia `MusicNowPlayingScreen.panelView`).
                        .simultaneousGesture(TapGesture().onEnded { hideTiming() })
                        .onUserScroll { hideTiming(); wakeLyrics() }
                        .overlay(alignment: .bottom) {
                            if showsTiming, store.lyrics?.synced == true {
                                LyricsTimingBar(store: store, isPresented: $showsTiming)
                                    .padding(.bottom, fullLyrics ? lyricsBottom : 4)
                                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                            }
                        }
                } else {
                    noLyricsEmptyState
                }
            case .upNext:
                UpNextPanelView(player: player)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .horizontal)
        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
    }

    /// Put the lyrics' timing away (Yingxia `MusicNowPlayingScreen.hideTiming`).
    private func hideTiming() {
        guard showsTiming else { return }
        withAnimation(.smooth) { showsTiming = false }
    }

    private var noLyricsEmptyState: some View {
        // Yingxia `MusicNowPlayingLyrics`
        // (`MusicNowPlayingPanels.swift:67`): no lyrics is an
        // `EmptyResults` filling the panel, not a bare line.
        emptyState(symbol: "quote.bubble", title: L.string("lyrics.none"), message: L.string("lyrics.noneMessage"),
                   settings: player.themeSettings)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Yingxia's cover slot: EMPTY. `Color.clear` with a 1:1
    /// aspect holds the matched-geometry source; the artwork
    /// is drawn by `artworkOverlay` over the whole page and
    /// lands here by matched geometry. Nothing in this slot
    /// has an image in it, so a loaded image's intrinsic
    /// size can never drive the layout — 1.0.25 put the
    /// AsyncImage inside the box and the 16:9 intrinsic size
    /// drove it on device (place 490x274 / 530x297 /
    /// 832x465 / 774x433). The background GeometryReader
    /// that used to report the slot's size for the DBG
    /// readout was removed with it in 1.0.40.
    private var coverPlaceholder: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .matchedGeometryEffect(id: "cover", in: cover)
    }

    /// Yingxia's `artwork(music)`: the cover, drawn once over
    /// the page at the place laid out for it — large above the
    /// title, or small beside it while a panel is open. Large
    /// = no panel: corner radius 12, shadow black 0.35 / r16 /
    /// y14; small: 8, 0.3 / r8 / y5. The large cover steps
    /// back to 0.84x while paused, on a spring (response 0.5,
    /// damping 0.72). It stays opaque and keeps its image
    /// while it moves between the two places. No crossfade:
    /// Yingxia's MusicLargeArtwork fades between lookups and
    /// we have no equivalent — AsyncImage swaps in place.
    /// 1.0.72: the artwork itself is Yingxia's square box
    /// (`MusicArtwork`, `App/MusicMiniPlayer.swift:6-37`): a
    /// clear 1:1 box with the image in its overlay, the clip
    /// on the box, matched geometry outside. Before, this was
    /// a bare AsyncImage proposed the whole page rect by the
    /// overlay, and matched geometry scaled it non-uniformly
    /// onto the square slot — a 16:9 YouTube thumbnail came
    /// out stretched past the frame. A square box maps
    /// square-to-square, and `scaledToFill` inside it crops
    /// the thumbnail to the square, as `PosterImage` does.
    private var artworkOverlay: some View {
        let large = sideways || panel == .none
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                // (1.0.81) A cached song's own cover file first —
                // Yingxia `PosterLoader`
                // (`App/GlassKit.swift:1471`).
                if let coverURL = player.currentTrack?.coverURL {
                    SavedCoverImage(remote: coverURL, local: player.currentLocalCoverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                } else {
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: large ? 12 : 8))
            .shadow(color: .black.opacity(large ? 0.35 : 0.3), radius: large ? 16 : 8, y: large ? 14 : 5)
            .scaleEffect(!large || player.isPlaying || player.isResolving ? 1 : 0.84)
            .animation(.spring(response: 0.5, dampingFraction: 0.72), value: player.isPlaying)
            .matchedGeometryEffect(id: "cover", in: cover, isSource: false)
            .allowsHitTesting(false)
    }

    // MARK: - Background

    /// The cover itself, blurred far past recognition, in two layers that turn slowly against each other while
    /// the song plays, over the cover's average colour, dimmed toward the controls so white text stays clear.
    /// A new song's cover fades in over the last. Still under Reduce Motion. (Yingxia `MusicArtworkBackdrop`,
    /// `App/MusicArtworkBackdrop.swift:8-48`.)
    private var standardBackground: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height) * 1.25
            ZStack {
                // The average-cover gradient (Aloha's stops: black mix 0.2 top → 0.62 bottom, as before).
                LinearGradient(
                    colors: [
                        averageColor.color.darkened(by: 0.2),
                        averageColor.color.darkened(by: 0.62),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if let thumbnail = backdropThumbnail {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !player.isPlaying)) { timeline in
                        let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 80) / 80 * 360
                        ZStack {
                            backdropLayer(thumbnail.image, side: side)
                                .rotationEffect(.degrees(reduceMotion ? 0 : turn))
                                .offset(x: -side * 0.18, y: -side * 0.22)
                            backdropLayer(thumbnail.image, side: side * 0.85)
                                .rotationEffect(.degrees(180 - (reduceMotion ? 0 : turn * 1.3)))
                                .offset(x: side * 0.22, y: side * 0.24)
                                .opacity(0.85)
                        }
                    }
                    .id(thumbnail.url)
                    .transition(.opacity)
                }
                // Darker toward the foot, where the controls are, and a little overall so a light cover keeps white text clear.
                LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0), .init(color: .black.opacity(0.22), location: 0.45),
                                       .init(color: .black.opacity(0.5), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .animation(.easeInOut(duration: 0.9), value: backdropThumbnail?.url)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .task(id: player.currentCoverURL) {
            guard let url = player.currentCoverURL, backdropThumbnail?.url != url else { return }
            guard let data = await CoverImageCache.shared.data(for: url), !Task.isCancelled else { return }
            guard let image = UIImage(data: data)?.cgImage else { return }
            let small = await Task.detached(priority: .utility) { Self.shrinkCover(image) }.value
            guard !Task.isCancelled, let small else { return }
            backdropThumbnail = (url, small)
        }
    }

    private func backdropLayer(_ image: CGImage, side: CGFloat) -> some View {
        Image(decorative: image, scale: 1).resizable().interpolation(.medium)
            .saturation(1.35)
            .frame(width: side, height: side)
            .blur(radius: side * 0.06, opaque: false)
    }

    /// The cover drawn at 48 × 48 with Core Graphics, on the CPU: never a Metal context, which the system stops an app
    /// for using in the background, where the song can change (Yingxia `MusicArtworkBackdrop.shrink`).
    private static func shrinkCover(_ image: CGImage) -> CGImage? {
        let side = 48
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    // MARK: - Title row

    /// Yingxia's `header` (`MusicNowPlayingScreen.swift:389-425`):
    /// title + artist on the left, heart + "..." menu on
    /// the right, HStack spacing 14. Compact (portrait
    /// panel open): the artwork in an explicit 64x64 frame
    /// holds the cover's small slot, headline/subheadline,
    /// heart 22pt, menu glyph 20pt, and 14pt bottom
    /// padding. Full: title3 bold / title3, heart 24pt,
    /// menu glyph 22pt.
    /// The "..." button is a 40pt circle (white 0.16) in both.
    /// 1.0.26: the small slot is an EMPTY clear frame
    /// holding the matched-geometry source (Yingxia verbatim)
    /// — the artwork overlay lands here while a panel is open.
    private func header(compact: Bool, corner: DuoCornerAvoidance) -> some View {
        HStack(spacing: 14) {
            if compact {
                Color.clear.frame(width: 64, height: 64)
                    .matchedGeometryEffect(id: "cover", in: cover)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.title ?? "")
                    .font(compact ? .headline : .title3.weight(.bold))
                    .lineLimit(1)
                Text(player.currentTrack?.displayArtist ?? L.string("player.unknownArtist"))
                    .font(compact ? .subheadline : .title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                // What the channel is sending (Yingxia 1.8.52,
                // `MusicNowPlayingScreen.swift:278-291`, #6644):
                // the other looks print the codec and rate
                // under the title. Aloha's format is the probed
                // one (`currentQualityFormat`); unknown codec
                // prints nothing, as the quality menu treats it.
                // With lyrics up the badge sits under the scrubber instead (Yingxia :388, d5239f46e).
                if effectivePanel != .lyrics, let format = player.currentQualityFormat, format.codec != .unknown {
                    Text(format.label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.white.opacity(0.14), in: Capsule())
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                player.toggleLikeCurrentTrack()
            } label: {
                Image(systemName: player.isCurrentTrackLiked ? "heart.fill" : "heart")
                    .font(.system(size: compact ? 22 : 24))
                    // Yingxia `FavoriteHeartButton`
                    // (`FavoriteControls.swift:4-25`, used in the
                    // standard header at
                    // `MusicNowPlayingScreen.swift:286-288`): rose
                    // when liked, secondary when not — not the
                    // system's red / white this used to draw.
                    .foregroundStyle(player.isCurrentTrackLiked ? player.themeAccent : .secondary)
                    // (1.0.112) Yingxia's heart label carries a
                    // 44pt frame (`artworkBadge(false)`,
                    // `FavoriteControls.swift:44-46`, HEAD
                    // 903fe33); the bare glyph answered only on
                    // the heart itself — the "..." menu's defect.
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .disabled(player.currentTrack == nil)
            .accessibilityLabel(L.string(player.isCurrentTrackLiked ? "favorites.unlike" : "favorites.like"))
            // Yingxia's standard label: the 20/22pt glyph in
            // a 40pt white-0.16 circle, whole round button
            // tappable (explicit content shape). The 40pt
            // frame below sizes the menu in this header.
            moreMenu(labelStyle: .standard(compact: compact)).equatable()
        }
        // Duo corner (Jack 2026-12-21): only the compact
        // header sits in a top corner (portrait panel top-
        // right, landscape panel top-left); the full header
        // is below the cover / in the right column and
        // fills. Everything else on the page fills too.
        // The corner is threaded in: this view sits outside
        // DuoCameraFill's environment, so reading duoCorner
        // here always gave no avoidance and the portrait
        // heart/... stayed under the camera/status column.
        // +8 past the inset, as the minimal skin's header,
        // so the two icons clear the column, not just touch it.
        // Landscape needs no corner padding here: the
        // header is the full row under the left column's
        // cover (minimal split), not a top-corner row;
        // the cover itself nudges clear of the top-left
        // camera in landscapeContent.
        .padding(.trailing, compact && !sideways && corner.topTrailingInset > 0
                 ? corner.topTrailingInset + 8 : 0)
        .padding(.bottom, compact ? 14 : 0)
    }

    /// Build the "..." menu for a skin: Yingxia's `moreMenu`
    /// (`MusicNowPlayingScreen.swift:292`), a plain SwiftUI
    /// `Menu` — see `NowPlayingMoreMenu` below for why the
    /// plain menu is correct here (1.0.45: the player is
    /// `@Observable` now, so this view's body does not
    /// re-run on playback ticks and the menu value is not
    /// re-created).
    private func moreMenu(labelStyle: NowPlayingMoreMenu.LabelStyle) -> NowPlayingMoreMenu {
        NowPlayingMoreMenu(player: player, viewModel: viewModel, labelStyle: labelStyle, menuSheet: $menuSheet) {
            // Yingxia's timing item (`MusicNowPlayingScreen.swift:315-318`): switch to the lyrics panel
            // and put the timing bar over it — not a sheet.
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { panel = .lyrics }
            withAnimation(.smooth) { showsTiming = true }
        }
    }


// MARK: - Status row

    /// Yingxia's `playbackStatus`: a fixed 26pt row (the
    /// repeat button's 44pt tap area overhangs it instead of
    /// pushing the transport down). Failure amber / "finding
    /// the best channel…" / a 20pt clear space when there is
    /// nothing to say; sleep timer badge; repeat on the right
    /// (Off = two hand-drawn right arrows, All / One = system
    /// symbols 15pt semibold, all white), tapping cycles
    /// Off → All → One. Hidden while Up Next is open — the
    /// queue has its own repeat button there.
    ///
    /// (1.0.45) Its own view struct, not a computed property
    /// on this view: the sleep timer counts
    /// `sleepTimerRemaining` down once a second while armed,
    /// and a computed property's reads are attributed to this
    /// view's body — the page would re-run every second and
    /// re-create the "..." menu. Yingxia isolates the same
    /// moving part as its own view (`SleepTimerBadge`,
    /// `MusicNowPlayingScreen.swift`), so the countdown
    /// re-renders only this row.
    private var statusRow: some View {
        NowPlayingStatusRow(player: player)
    }

    // MARK: - Transport row

    // MARK: - Transport row

    /// Yingxia's `transport`: 84pt, Spacers at both ends
    /// and between. Previous 30pt / play-pause 44pt / next
    /// 30pt, each in a 72pt frame (taps only near the glyph).
    /// On failure the middle becomes retry 36pt; while
    /// resolving and not yet playing it becomes a large
    /// spinner in a 72pt frame.
    private func transportRow(compact: Bool = false) -> some View {
        HStack {
            Spacer()
            transportControl("backward.fill", size: 30, frame: compact ? 56 : 72, label: L.string("player.previous")) {
                player.previousTrack()
            }
            .disabled(player.currentTrack == nil)
            Spacer()
            Group {
                if player.errorKey != nil {
                    transportControl("arrow.clockwise", size: 36, frame: compact ? 56 : 72, label: L.string("player.retry")) {
                        player.retryCurrentTrack()
                    }
                } else if player.isResolving && !player.isPlaying {
                    AlohaLoadingMark(size: 44, color: .white)
                        .frame(width: compact ? 56 : 72, height: compact ? 56 : 72)
                } else {
                    transportControl(player.isPlaying ? "pause.fill" : "play.fill", size: 44, frame: compact ? 56 : 72, label: L.string(player.isPlaying ? "player.pause" : "player.play")) {
                        player.togglePlayPause()
                    }
                    .playPauseSymbolTransition()
                }
            }
            .disabled(player.currentTrack == nil)
            Spacer()
            transportControl("forward.fill", size: 30, frame: compact ? 56 : 72, label: L.string("player.next")) {
                player.nextTrack()
            }
            // Yingxia disables Next when there is no next song
            // (`MusicPlaybackSession.swift:529`: `canAdvance` is
            // `nextIndex(repeat:) != nil`); our `hasNext` is the
            // same rule (`PlaybackQueue.swift`: a later track in
            // play order, or the first again under Repeat All).
            .disabled(player.queue?.hasNext != true)
            Spacer()
        }
        .frame(height: compact ? 64 : 84)
    }

    /// Yingxia's `control`: a 72pt frame for even spacing,
    /// but taps land only near the glyph — a full-frame hit
    /// area fired when viewers tapped well away from the
    /// button (#4064).
    private func transportControl(_ symbol: String, size: CGFloat, frame: CGFloat = 72, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white)
                .frame(width: frame, height: frame)
                .contentShape(Rectangle().inset(by: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Bottom bar

    /// Shuffle, Lyrics, AirPlay, Up Next and Repeat, evenly
    /// spaced (Yingxia 1.8.52, `MusicNowPlayingScreen.swift:
    /// 438-478`): Shuffle and Repeat left the status row for
    /// this one, as big as its other buttons and lit the same
    /// way when on. The Up Next panel has both too, so while
    /// it is open they step aside, keeping their places.
    /// Yingxia hides both for an audiobook (`offersRepeat`);
    /// Aloha has no audiobook, so the row always has them.
    private func bottomBar(corner: DuoCornerAvoidance) -> some View {
        HStack {
            Spacer()
            shuffleButton.modifier(MusicBarStepAside(hidden: panel == .upNext))
            Spacer()
            bottomBarToggle(.lyrics, symbol: "quote.bubble", label: L.string("lyrics.title"))
            Spacer()
            AirPlayButton().frame(width: 44, height: 44)
                .accessibilityLabel(L.string("nowplaying.airPlay"))
            Spacer()
            bottomBarToggle(.upNext, symbol: "list.bullet", label: L.string("nowplaying.upNext"))
            Spacer()
            repeatButton.modifier(MusicBarStepAside(hidden: panel == .upNext))
            Spacer()
        }
        .animation(.smooth, value: panel)
        .frame(height: 50)
        // Duo bottom corner: keep the row's end buttons
        // clear of the camera; the rest fills.
        .padding(.leading, corner.bottomLeadingInset)
        // Landscape: this bar sits in the left split
        // column, so the bottom-right camera corner
        // (right column) does not pad it.
        .padding(.trailing, sideways ? 0 : corner.bottomTrailingInset)
    }

    private func bottomBarToggle(_ target: Panel, symbol: String, label: String) -> some View {
        // Landscape split always shows a panel on the
        // right (lyrics unless Up Next), so there the
        // toggles switch panels instead of closing to
        // the cover; portrait toggles as before.
        let on = sideways
            ? (target == .lyrics ? panel != .upNext : panel == .upNext)
            : panel == target
        return Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                if sideways {
                    panel = target == .upNext && panel != .upNext
                        ? .upNext : .lyrics
                } else {
                    panel = on ? .none : target
                }
            }
        } label: {
            MusicBarFace(on: on, tint: averageColor.color) { Image(systemName: symbol).font(.body.weight(.semibold)) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Shuffle, at the start of the bottom row (Yingxia
    /// `MusicShuffleButton`, `MusicNowPlayingScreen.swift:
    /// 551-570`): lit when on; one song has nothing to shuffle.
    private var shuffleButton: some View {
        Button { player.toggleShuffle() } label: {
            MusicBarFace(on: player.queue?.isShuffling == true, tint: averageColor.color) {
                Image(systemName: "shuffle").font(.body.weight(.semibold))
            }
        }
        .buttonStyle(.plain)
        .disabled((player.queue?.tracks.count ?? 0) < 2)
        .accessibilityLabel(L.string("nowplaying.shuffle"))
        .accessibilityAddTraits(player.queue?.isShuffling == true ? .isSelected : [])
    }

    /// Repeat, at the end of the bottom row (Yingxia
    /// `MusicRepeatButton`, `MusicNowPlayingScreen.swift:
    /// 572-595`): a tap moves Off to All to One and back;
    /// Off is two arrows pointing right; All and One are lit
    /// as Shuffle is. Icon 17pt.
    private var repeatButton: some View {
        Button { player.cycleRepeatMode() } label: {
            MusicBarFace(on: (player.queue?.repeatMode ?? .off) != .off, tint: averageColor.color) { repeatSymbol }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("nowplaying.menu.repeat"))
        .accessibilityValue(repeatLabel)
    }

    @ViewBuilder
    private var repeatSymbol: some View {
        switch player.queue?.repeatMode ?? .off {
        case .off:
            RepeatOffIcon(size: 17)
        case .all:
            Image(systemName: "repeat").font(.system(size: 17, weight: .semibold))
        case .one:
            Image(systemName: "repeat.1").font(.system(size: 17, weight: .semibold))
        }
    }

    private var repeatLabel: String {
        switch player.queue?.repeatMode ?? .off {
        case .off: return L.string("nowplaying.repeat.off")
        case .all: return L.string("nowplaying.repeat.all")
        case .one: return L.string("nowplaying.repeat.one")
        }
    }

    // MARK: - Refusal toast

}

// MARK: - Now Playing opening (1.0.26)
//
// Yingxia's `MusicNowPlayingOpening` + `PresentationLanded`,
// ported verbatim where the platform allows: the player is
// built only once the presented screen has come to rest, so
// it is never laid out mid-transition at a half-way size.
// Until then the skin's own ground with a loading spinner —
// the user is never stuck on a blank screen. 1.0.25 built
// after a fixed 0.25s `Task.sleep`, i.e. mid-transition, at
// a half-way size — a concrete candidate for the stale/wrong
// frames on device. Two adaptations: `withAnimation
// (completion:)` is iOS 17+, so on iOS 16 the fade-out is
// timed by hand (0.25s); the wait screen uses a large
// ProgressView, not Yingxia's BreathingField dots (we have
// no dot field). No zoom transition from the mini player
// (iOS 26, no namespace wired here).
struct NowPlayingOpening: View {
    let player: PlayerViewModel
    let viewModel: AlohaViewModel
    /// The opening phase lives in a retained object, NOT in @State.
    /// The `landed` closure (stored on the display-link controller)
    /// and the fade Task both write the phase; if the view is
    /// dismantled while either is still alive, a @State write goes
    /// through dead SwiftUI graph storage (unowned load, SIGABRT —
    /// the 1.0.27 crash, and again in 1.0.28 despite the dismantle
    /// hook and the window guard, which only stop the link when
    /// the teardown actually delivers them). A write to this
    /// object is always safe: the closure retains the object, so
    /// it outlives the view, and with no observers left the
    /// @Published send is a no-op. Yingxia keeps `phase` in
    /// @State because in its app teardown always delivers
    /// viewWillDisappear; in the plugin/host environment it can
    /// bypass it, so the state ownership is the adaptation.
    @StateObject private var phaseStore = PhaseStore()
    @StateObject private var averageColor = CoverAverageColor()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The dots alone, then the player fading in over them,
    /// then the player alone (the spinner and its clock gone).
    /// Internal (not private): `PhaseStore.phase` is an internal
    /// @Published property, and Swift requires its type to be at
    /// least as visible (Build #229 failed on this otherwise).
    enum Phase { case opening, fading, open }

    /// Retained phase holder for the opening gate (see above).
    /// The fade clock lives here too, for the same reason: the
    /// `landed` closure cancels and stores it, so it must not
    /// be @State either.
    final class PhaseStore: ObservableObject {
        @Published var phase = Phase.opening
        var fadeTask: Task<Void, Never>?
        /// When the wait began leaving, for the reveal's
        /// clock (`DotLeaveMask`).
        var fadeStarted: Date?
    }

    /// How long the wait takes to leave: Classic (and
    /// Reduce Motion) fades in 0.25s as before; the dots
    /// open by the chosen reveal over the pattern's
    /// reveal time (Yingxia `PlaybackWaitLayer`,
    /// DotPatterns.swift:474-526: Classic/reduce-motion
    /// opacity, else `DotLeave` for `DotLeave.seconds`).
    private var leaveDuration: TimeInterval {
        if reduceMotion || LoadingStyle.isClassic { return 0.25 }
        return DotTuning.current(.current).revealTime
    }

    /// (Re)starts the 0.25s fade clock. A re-land while the
    /// phase is already `.fading`, or an appear after the clock
    /// was cancelled by `onDisappear`, must still reach `.open`:
    /// otherwise the wait view (black ground + spinner) stays
    /// in the stack under the player and its spinner shows
    /// through the turntable stage's clear middle (Jack's
    /// 2026-12-08 09:25 screenshot: player visible, spinner
    /// stuck in the middle).
    private func startFade() {
        phaseStore.fadeTask?.cancel()
        if phaseStore.fadeStarted == nil { phaseStore.fadeStarted = Date() }
        // The reveal clock starts when the cover appears
        // (below), so a late `landed` must only wait out
        // what is left of it, not restart the whole reveal
        // after the zoom (Jack 2026-12-24: every entry sat
        // on the loading dots, Coda is smooth).
        let elapsed = phaseStore.fadeStarted.map { Date().timeIntervalSince($0) } ?? 0
        let duration = max(0, leaveDuration - elapsed)
        phaseStore.fadeTask = Task {
            try? await Task.sleep(for: .seconds(duration))
            if phaseStore.phase == .fading { phaseStore.phase = .open }
        }
    }

    /// Whether this opening needs the wait: the classic
    /// (Standard) layout needs no initialization — no 3D
    /// deck to build — so it shows at once with no centered
    /// loading (Yingxia 1.8.52, `MusicNowPlayingScreen
    /// .swift:746-790`, #6177). The other styles keep the
    /// wait; 简约 keeps its own opening unchanged. This only
    /// gates what is visible: the phase machine still runs
    /// to `.open`, so switching style later cannot strand
    /// the player on the wait screen. (Yingxia also skips
    /// sideways Glass/Studio, which show the standard layout
    /// there; Aloha's skins stay themselves sideways, so
    /// they keep the wait.)
    private var needsWait: Bool {
        // 沉浸 is the Coda player: Coda builds its cover
        // directly with no wait layer (IOSMainWindow.swift
        // :1551-1553 `PlayerChromeCover`), the zoom itself
        // carries the player. Gating it behind the dots
        // was the every-entry loading screen Jack reported
        // 2026-12-24. Standard likewise (above).
        // An open tapped while loading gets no extra wait
        // either (Jack 2026-12-25 video: forcing the wait
        // on every skin made the screen jump — wait ground
        // first, skin inserted abruptly at `.open` — and
        // the interface dead until then, since the skin
        // was not built yet). The loading state shows in
        // the player itself; the crash guard is the toggle
        // guard, not a wait, and the zoom is Coda's plain
        // matched form (see the destination modifier).
        player.presentedStyle != .standard && player.presentedStyle != .coda
    }

    var body: some View {
        ZStack {
            // Opaque theme ground under every skin: the
            // zoom-to-mini transition snapshots this cover,
            // and any transparent area showed the cover's
            // default black as a black rectangle while
            // collapsing (Jack 2026-12-13 video).
            // 简约 ground is its fluid backdrop full-window;
            // theme layer under it showed as the purple
            // right/bottom strip (Jack 2026-12-14).
            if player.presentedStyle != .coda {
                ThemeBackdrop(settings: viewModel.settingsStore.settings)
                    .ignoresSafeArea()
            }
            // Built at once under the wait, as Coda builds
            // its cover: the reveal then opens onto a ready
            // player instead of serialising zoom -> build
            // -> reveal. The skins relayout on the live
            // geometry as the zoom lands. Built at once even
            // when opened while loading:
            // delaying the build to `.open` left a dead,
            // skinless screen for the whole reveal and then
            // inserted the player in one jump (Jack
            // 2026-12-25 video).
            NowPlayingView(player: player, viewModel: viewModel)
                .transition(.opacity)
            // The wait stays over the player while it
            // leaves, opening by the chosen reveal onto
            // it (Yingxia `PlaybackWaitLayer`).
            if needsWait && phaseStore.phase != .open {
                NowPlayingWait(player: player, tint: averageColor.color, settings: viewModel.settingsStore.settings,
                               leavingSince: phaseStore.phase == .fading ? phaseStore.fadeStarted : nil,
                               leaveDuration: leaveDuration)
                    // Never takes touches: it is a reveal over a
                    // ready player, and blocking hits while
                    // opening read as a dead interface.
                    .allowsHitTesting(false)
            }
        }
        .background {
            // Only the wait skins need the landed
            // signal. 沉浸/标准 mount the skin alone on
            // the first frame, as Coda mounts its cover
            // directly (IOSMainWindow.swift:1551-1553
            // PlayerChromeCover -> :1065 NowPlayingView):
            // no extra UIKit child, transition
            // coordinator or fallback task in the
            // presentation's first frame.
            if needsWait {
            PresentationLanded {
                guard phaseStore.phase != .open else { return }
                if phaseStore.phase == .opening {
                    // Classic fades the player in; the dots
                    // reveal it through the opening wait, so
                    // the player itself does not fade.
                    if reduceMotion || LoadingStyle.isClassic {
                        withAnimation(.easeOut(duration: 0.25)) { phaseStore.phase = .fading }
                    } else {
                        phaseStore.phase = .fading
                    }
                }
                startFade()
            }
            }
        }
        .onAppear {
            // Begin leaving as the cover appears, so the
            // reveal overlaps the zoom transition instead
            // of starting only once it has landed (Yingxia
            // lands early via its display link,
            // MusicNowPlayingScreen.swift:728-820, which
            // Aloha removed after the teardown crash; the
            // overlap recovers that head start safely).
            // `PresentationLanded` remains the backstop.
            if needsWait && phaseStore.phase == .opening {
                if reduceMotion || LoadingStyle.isClassic {
                    withAnimation(.easeOut(duration: 0.25)) { phaseStore.phase = .fading }
                } else {
                    phaseStore.phase = .fading
                }
                startFade()
            } else if phaseStore.phase == .fading { startFade() }
        }
        .onDisappear { phaseStore.fadeTask?.cancel() }
        // The average colour only tints the wait
        // layer; skins without the wait never load it.
        .onAppear {
            if needsWait {
                averageColor.load(url: player.currentCoverURL)
            }
        }
        .onChange(of: player.currentTrack?.videoId) { _ in
            if needsWait {
                averageColor.load(url: player.currentCoverURL)
            }
        }
        // Switching from a no-wait skin （沉浸/标准） to a
        // wait skin while open: the landed signal was
        // never mounted, so begin leaving at once
        // instead of stranding the wait over the
        // player; the tint loads with it.
        .onChange(of: player.presentedStyle) { _ in
            guard needsWait else { return }
            averageColor.load(url: player.currentCoverURL)
            if phaseStore.phase == .opening {
                if reduceMotion || LoadingStyle.isClassic {
                    withAnimation(.easeOut(duration: 0.25)) {
                        phaseStore.phase = .fading
                    }
                } else {
                    phaseStore.phase = .fading
                }
                startFade()
            }
        }
    }
}

/// The loading spinner on the ground the style draws on:
/// the cover's colour for Standard, black for Glass and
/// Turntable, Studio's light grey (Yingxia's
/// `MusicNowPlayingWait`, ground per `shown`). Jack's rule
/// (a): glass and studio stay themselves sideways, so the
/// ground follows the skin, not the sideways-forced standard.
private struct NowPlayingWait: View {
    let player: PlayerViewModel
    let tint: Color
    let settings: PluginSettings
    /// When the wait began leaving, nil while it is
    /// still the opening wait.
    var leavingSince: Date? = nil
    var leaveDuration: TimeInterval = 0.25
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Studio's ground is light only in the light appearance
    /// (Yingxia 1.8.52, `MusicNowPlayingScreen.swift:789-816`).
    private var light: Bool { player.presentedStyle == .studio && StudioAppearance.resolved(settings: settings) == .light }

    var body: some View {
        // Leaving: Classic/reduce-motion fades, the dots
        // open by the chosen reveal (Yingxia
        // `PlaybackWaitLayer`, DotPatterns.swift:495-505).
        if let leavingSince {
            TimelineView(.animation) { context in
                let progress = min(1, context.date.timeIntervalSince(leavingSince) / max(leaveDuration, 0.01))
                if reduceMotion || LoadingStyle.isClassic {
                    wait.opacity(1 - progress)
                } else {
                    let pattern = DotPattern.current
                    wait.mask {
                        DotLeaveMask(progress: progress, reveal: .current(for: pattern),
                                     tuning: .current(pattern))
                    }
                }
            }
        } else {
            wait
        }
    }

    private var wait: some View {
        ZStack {
            ground.ignoresSafeArea()
            if LoadingStyle.isClassic {
                ProgressView()
                    .controlSize(.large)
                    .tint(light ? .black : .white)
            } else if light {
                // The dots are white; on Studio's light ground they are drawn dark.
                BreathingField(pattern: .current).colorInvert().opacity(0.6).ignoresSafeArea()
            } else {
                BreathingField(pattern: .current).ignoresSafeArea()
            }
        }
        .preferredColorScheme(player.presentedStyle == .studio
            ? StudioAppearance.resolved(settings: settings)
            : .dark)
        .accessibilityElement()
        .accessibilityLabel(L.string("nowplaying.playingNow"))
    }

    @ViewBuilder private var ground: some View {
        switch player.presentedStyle {
        case .studio:
            StudioPalette.ground
        case .glass, .turntable, .coda:
            Color.black
        case .standard:
            LinearGradient(colors: [tint.darkened(by: 0.2), tint.darkened(by: 0.62)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Calls `landed` once the screen it is in has come to rest.
/// The zoom out of the mini player takes about a second to
/// report itself finished. UIKit's end of the presentation
/// (the transition coordinator's completion, `viewDidAppear`),
/// a screen that came on with no animation, or a second's
/// wait cover the landing. Yingxia ALSO followed the animated
/// window layer with a display link (`follow()`), to land a
/// few frames early — but that link is GONE here, on purpose:
/// it walked the whole window layer tree calling
/// `presentation()` on layers being torn down (opening
/// animation, skin switch), and `presentation()` on such a
/// layer loads an unowned Swift object through AnimationKit
/// and aborts (signal 6, `swift_unownedRetainStrong` inside
/// `follow()`, same +384 offset on 1.0.27, 1.0.28 and 1.0.29,
/// last seen when Jack switched player style 2026-12-08
/// 09:34 HST). The backtrace never reaches the `landed`
/// closure, so the 1.0.29 PhaseStore fix addressed the wrong
/// write. Landing a fraction later (coordinator / didAppear /
/// 1s fallback) is the safe trade; the player is still only
/// built once the cover has landed.
/// (Yingxia `PresentationLanded`, GPL-3.0, adapted: no
/// display link, no layer-tree walk.)
private struct PresentationLanded: UIViewControllerRepresentable {
    let landed: @MainActor () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller(landed: landed) }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.landed = landed }

    /// SwiftUI's teardown hook. Stops the fallback so a late
    /// `land()` cannot fire after the view is dismantled.
    /// (`viewWillDisappear` alone does not cover every
    /// dismantle path in the host.)
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.stop() }

    final class Controller: UIViewController {
        var landed: @MainActor () -> Void
        private var fallback: Task<Void, Never>?

        init(landed: @escaping @MainActor () -> Void) {
            self.landed = landed
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            // UIKit finds the presentation's coordinator from this child.
            if let coordinator = transitionCoordinator {
                coordinator.animate(alongsideTransition: nil) { [weak self] context in
                    if !context.isCancelled { self?.land() }
                }
            }
            // No display link here on purpose (see the struct note):
            // following the animated window layer crashed in
            // `follow()` on teardown. The 1-second fallback below
            // is the backstop.
            fallback?.cancel()
            fallback = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.land()
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            land()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stop()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            stop()
        }

        deinit {
            stop()
        }

        private func land() {
            stop()
            // A late fallback/coordinator call must not write to a view
            // that is no longer on screen (see dismantle note above).
            guard view.window != nil else { return }
            landed()
        }

        /// Stops the fallback. Internal (not private) so
        /// `dismantleUIViewController` can call it.
        func stop() {
            fallback?.cancel()
        }
    }
}

// MARK: - Status row

/// Yingxia's `playbackStatus` (`MusicNowPlayingScreen.swift:360-382`):
/// a fixed 26pt row — failure in amber / "finding the best
/// channel…" while resolving / a 20pt clear space when there is
/// nothing to say; the sleep timer badge; repeat on the right
/// (hidden while Up Next is open — the queue has its own repeat
/// button there). Its own view struct, not a computed property
/// on `NowPlayingView`: the sleep timer counts
/// `sleepTimerRemaining` down once a second, and a computed
/// property's reads are attributed to the page's body — the page
/// would re-run every second and re-create the "..." menu.
/// Yingxia isolates the same moving part as its own view
/// (`SleepTimerBadge`, `SleepTimer.swift:173`), so the countdown
/// re-renders only this row.
/// One of the bottom row's buttons: the glyph dim on its
/// own, or dark on a bright disc when on (a panel open,
/// Shuffle on, Repeat All or One), so the state reads at a
/// glance (Yingxia `MusicBarFace`, `MusicNowPlayingScreen
/// .swift:523-537`). 40-point discs in 44-point tap areas.
struct MusicBarFace<Glyph: View>: View {
    let on: Bool
    /// The cover's colour, which the glyph takes on the disc.
    let tint: Color
    @ViewBuilder var glyph: Glyph

    var body: some View {
        glyph
            .foregroundStyle(on ? AnyShapeStyle(tint.darkened(by: 0.4)) : AnyShapeStyle(.secondary))
            .frame(width: 40, height: 40)
            .background(on ? Color.white.opacity(0.9) : .clear, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .animation(.smooth(duration: 0.2), value: on)
    }
}

/// Shuffle and Repeat while the Up Next panel, which has
/// its own, is open: still there, so the row doesn't move
/// (Yingxia `MusicBarStepAside`, `:539-546`).
struct MusicBarStepAside: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        content.opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
    }
}

struct NowPlayingStatusRow: View {
    let player: PlayerViewModel

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let errorKey = player.errorKey {
                    Text(L.string(errorKey)).foregroundStyle(player.themeAmber)
                } else if let notice = player.notice {
                    Text(notice).foregroundStyle(.secondary)
                } else if player.isResolving {
                    Text(L.string("nowplaying.resolving")).foregroundStyle(.secondary)
                } else {
                    Color.clear.frame(width: 20)
                }
            }
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            sleepBadge
            Spacer(minLength: 0)
        }
        .animation(.smooth, value: player.sleepTimerRemaining != nil || player.sleepEndsWithItem)
        // A fixed height: the sleep badge's larger tap area
        // overhangs the row instead of pushing the transport
        // down, so the page doesn't move (Yingxia 1.8.52:
        // Shuffle and Repeat moved to the bottom row).
        .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 26, alignment: .leading)
        .padding(.top, 2)
    }

    /// Yingxia's `SleepTimerBadge` (`SleepTimer.swift:173-196`):
    /// the time left, ticking, with the moon, shown while a
    /// timer runs; a tap opens the same choices. The countdown
    /// already ticks once a second (`sleepTimerRemaining`), so
    /// no `TimelineView` is needed — this row re-renders on the
    /// countdown, nothing else. "End of Song" mode shows its
    /// label instead of a countdown (no seconds to count).
    @ViewBuilder
    private var sleepBadge: some View {
        if player.sleepTimerRemaining != nil || player.sleepEndsWithItem {
            Menu {
                // Yingxia's badge opens the same Sleep Timer
                // submenu, then Turn Off (`SleepTimerBadge`,
                // `App/SleepTimer.swift:168-196`).
                SleepTimerMenu(player: player)
                Button(L.string("nowplaying.sleep.off"), menuIcon: "xmark") { player.setSleepTimer(minutes: nil) }
            } label: {
                Label(sleepBadgeText, systemImage: "moon.zzz.fill")
                    .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.white.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.string("nowplaying.menu.sleepTimer"))
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    private var sleepBadgeText: String {
        if let remaining = player.sleepTimerRemaining {
            return formatTime(Double(remaining))
        }
        return L.string("nowplaying.sleep.endOfSong")
    }
}

// MARK: - Repeat Off icon

/// Two small hand-drawn right arrows (Yingxia's repeat-off
/// glyph, `MusicNowPlayingScreen.swift:468-505`): shafts
/// stroked, triangular heads filled, on a Canvas — 15pt.
struct RepeatOffIcon: View {
    var size: CGFloat = 15

    var body: some View {
        let arrowScale = size / 12
        Canvas { context, size in
            let lineWidth = 1.34 * arrowScale
            let start = lineWidth / 2
            let tip = size.width
            let headBase = tip - 4 * arrowScale
            let headHalfHeight = 3 * arrowScale
            let cornerRadius = 0.65 * arrowScale
            var shafts = Path()
            var heads = Path()
            for centerY in [size.height / 4, size.height * 3 / 4] {
                let center = CGPoint(x: headBase, y: centerY)
                let top = CGPoint(x: headBase, y: centerY - headHalfHeight)
                let point = CGPoint(x: tip, y: centerY)
                let bottom = CGPoint(x: headBase, y: centerY + headHalfHeight)
                shafts.move(to: CGPoint(x: start, y: centerY))
                shafts.addLine(to: CGPoint(x: headBase + start, y: centerY))
                heads.move(to: center)
                heads.addArc(tangent1End: top, tangent2End: point, radius: cornerRadius)
                heads.addArc(tangent1End: point, tangent2End: bottom, radius: cornerRadius)
                heads.addArc(tangent1End: bottom, tangent2End: center, radius: cornerRadius)
                heads.closeSubpath()
            }
            context.stroke(shafts, with: .foreground, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            context.fill(heads, with: .foreground)
        }
        .frame(width: 13 * arrowScale, height: 12 * arrowScale)
    }
}

// MARK: - AirPlay

/// The system route picker (white 0.6 when idle).
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = .white
        picker.tintColor = UIColor.white.withAlphaComponent(0.6)
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Volume

/// The device volume, after Yingxia's `MusicVolumeSlider`
/// (GPL-3.0), verbatim in mechanism: the system's own slider
/// lives in a hidden MPVolumeView and carries the changes, as
/// players do, and while it is on screen the system's volume
/// overlay stays away. 1.0.26's `VolumeBridge` wrapped the
/// MPVolumeView in a host UIView and looked its slider up in
/// `layoutSubviews`; that wrapper is gone — the representable
/// returns the MPVolumeView itself, and the slider is taken in
/// `makeUIView` (and again in `updateUIView` if it was nil).
/// The studio skin mounts this on every switch to the style,
/// so the mechanism is Yingxia's proven one, not a local
/// reconstruction.
enum MusicVolumeSlider {
    /// The system slider inside the hidden volume view, once it exists.
    @MainActor final class SystemSlider {
        weak var slider: UISlider?
        func set(_ value: Double) {
            guard let slider else { return }
            slider.setValue(Float(min(1, max(0, value))), animated: false)
            slider.sendActions(for: .valueChanged)
        }
    }

    /// A 1x1 MPVolumeView, hidden: its internal slider is what
    /// really changes the system volume.
    struct HiddenVolumeView: UIViewRepresentable {
        let system: SystemSlider

        func makeUIView(context: Context) -> MPVolumeView {
            let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            // Since iOS 26 the slider's knob is Liquid Glass, which shows through the near-zero opacity as a faint
            // capsule while the volume changes: in the middle of the player on every slide up or down. No knob, no capsule.
            view.setVolumeThumbImage(UIImage(), for: .normal)
            system.slider = view.subviews.compactMap { $0 as? UISlider }.first
            return view
        }

        func updateUIView(_ view: MPVolumeView, context: Context) {
            if system.slider == nil { system.slider = view.subviews.compactMap { $0 as? UISlider }.first }
        }
    }
}

/// Volume row, 40pt: speaker.fill + thin bar (7pt, 12pt while
/// dragging) + speaker.wave.3.fill. Dragging sets the volume
/// through the hidden MPVolumeView; tapping jumps to the point.
/// The plumbing is Yingxia's `MusicVolumeSlider`: a `@State`
/// level plus its `SystemSlider` (1.0.27; the old
/// `VolumeBridge` ObservableObject is gone).
struct VolumeBar: View {
    @State private var level = Double(AVAudioSession.sharedInstance().outputVolume)
    @State private var system = MusicVolumeSlider.SystemSlider()
    @State private var dragging: Double?

    /// `showIcons: false` for the glass skin: Yingxia's glass
    /// volume row draws the two speaker icons itself around
    /// the slider, so the bar must not draw its own (1.0.25
    /// doubled them).
    private let showIcons: Bool

    init(showIcons: Bool = true) {
        self.showIcons = showIcons
    }

    var body: some View {
        HStack(spacing: 12) {
            if showIcons {
                Image(systemName: "speaker.fill")
            }
            GeometryReader { proxy in
                let fraction = dragging ?? level
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Rectangle().fill(.white.opacity(dragging == nil ? 0.78 : 1))
                        .frame(width: max(0, proxy.size.width * fraction))
                }
                .frame(height: dragging == nil ? 7 : 12)
                .clipShape(Capsule())
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let width = proxy.size.width
                        guard width > 0 else { return }
                        let fraction = min(1, max(0, Double(value.location.x / width)))
                        dragging = fraction
                        level = fraction
                        system.set(fraction)
                    }
                    .onEnded { _ in dragging = nil })
                .animation(.easeOut(duration: 0.15), value: dragging == nil)
            }
            .frame(height: 22)
            if showIcons {
                Image(systemName: "speaker.wave.3.fill")
            }
            MusicVolumeSlider.HiddenVolumeView(system: system)
                .frame(width: 1, height: 1)
                .opacity(0)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(height: 40)
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume)) { volume in
            if dragging == nil { withAnimation(.easeOut(duration: 0.15)) { level = Double(volume) } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.string("player.volume"))
        .accessibilityValue("\(Int(level * 100))%")
        .accessibilityAdjustableAction { direction in
            level = min(1, max(0, level + (direction == .increment ? 0.0625 : -0.0625)))
            system.set(level)
        }
    }
}

// MARK: - Seek bar

/// Drag-from-origin seek bar, after Yingxia's MusicScrubber
/// (design studied, code written fresh): a drag moves from where
/// the song is by the finger's travel — a touch away from the
/// thumb does not jump there; only a tap goes to its point. The
/// fill is a rectangle clipped to the track's capsule, not a
/// capsule of its own: a capsule narrower than the bar's height
/// draws as a lens, so the fill's left end would come out
/// pointed. Elapsed on the left, -remaining on the right;
/// VoiceOver adjusts ±10 s.
struct SeekBar: View {
    let player: PlayerViewModel
    /// The fill: white — 0.78 at rest, 1 while dragging
    /// (Yingxia `MusicScrubber`, `MusicPlayerViews.swift:877`).
    /// The standard page used to pass the theme accent here
    /// (1.0.35); that was wrong, and every caller now takes
    /// the default.
    var fill: Color = .white
    /// Bar-to-time spacing: Yingxia's scrubber is 6
    /// (`MusicPlayerViews.swift:1427`); skins that took
    /// the tighter 4 keep it unless they ask.
    var timeSpacing: CGFloat = 4
    @State private var dragging: Double?
    @State private var origin: (fraction: Double, x: CGFloat)?

    var body: some View {
        let total = max(player.duration, 0)
        let position = dragging.map { $0 * total } ?? min(player.currentTime, total)
        let fraction = total > 0 ? min(1, max(0, position / total)) : 0
        VStack(spacing: timeSpacing) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Rectangle().fill(fill.opacity(dragging == nil ? 0.78 : 1))
                        .frame(width: max(0, proxy.size.width * fraction))
                }
                .frame(height: dragging == nil ? 7 : 12)
                .clipShape(Capsule())
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let width = proxy.size.width
                        guard total > 0, width > 0 else { return }
                        let start = origin ?? (fraction, value.startLocation.x)
                        origin = start
                        dragging = min(1, max(0, start.fraction + Double((value.location.x - start.x) / width)))
                    }
                    .onEnded { value in
                        defer { dragging = nil; origin = nil }
                        let width = proxy.size.width
                        guard total > 0, width > 0 else { return }
                        let tapped = hypot(value.translation.width, value.translation.height) < 6
                        let target = tapped ? min(1, max(0, Double(value.startLocation.x / width))) : dragging
                        if let target { player.seek(to: target * total) }
                    })
                .animation(.easeOut(duration: 0.15), value: dragging == nil)
            }
            .frame(height: 22)
            HStack {
                Text(formatTime(position))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                Text(total > 0 ? "-" + formatTime(total - position) : "--:--")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .disabled(player.currentTrack == nil || total == 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.string("player.scrubber"))
        .accessibilityValue(formatTime(position) + " / " + formatTime(total))
        .accessibilityAdjustableAction { direction in
            player.seek(to: min(max(0, player.currentTime + (direction == .increment ? 10 : -10)), total))
        }
    }
}

/// "0:00" / "61:01" for a number of seconds: Yingxia's
/// `MusicTime.text` (`MusicPlayerViews.swift:58-64`) — total
/// minutes, no hours branch; non-finite is "--:--". Shared by
/// the seek bar and the video player.
func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "--:--" }
    let total = Int(max(0, seconds).rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}

// MARK: - Up Next panel

/// The queue ahead, in play order: title "待播清单" + remaining
/// count + shuffle / repeat capsule toggles; each row is a 44pt
/// cover + title / artist + duration. Long-press removes a track
/// from the queue. Empty state: "没有待播歌曲".
struct UpNextPanelView: View {
    let player: PlayerViewModel
    // Duo corner (Jack 2026-12-21): in portrait this
    // panel's shuffle / repeat capsules are the top-right
    // two buttons and sat under the camera/status column;
    // the compact header above already avoids it, this row
    // did not. This view is inside DuoCameraFill, so the
    // environment value is live here.
    @Environment(\.duoCorner) private var duoCorner

    /// Right edge shared by the header's shuffle / repeat
    /// capsules and each row's duration (Jack 2026-12-24:
    /// the durations sat flush to the edge, right of the
    /// two buttons — move them left to align with the
    /// buttons' right edge). One value for both, so they
    /// cannot drift apart again.
    private var trailingInset: CGFloat {
        duoCorner.topTrailingInset > 0 ? duoCorner.topTrailingInset + 8 : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(L.string("nowplaying.upNext"))
                    .font(.headline)
                    .foregroundStyle(.white)
                // Yingxia shows the bare count (`MusicNowPlayingPanels.swift:96-110`):
                // a headline number in secondary, not a "N 首待播" caption.
                if !player.upNextTracks.isEmpty {
                    Text("\(player.upNextTracks.count)")
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                capsuleToggle(
                    symbol: "shuffle",
                    label: L.string("nowplaying.shuffle"),
                    isOn: player.queue?.isShuffling == true
                ) {
                    player.toggleShuffle()
                }
                .disabled((player.queue?.tracks.count ?? 0) < 2)
                capsuleToggle(
                    symbol: repeatIcon,
                    label: repeatLabel,
                    isOn: player.queue?.repeatMode != .off
                ) {
                    player.cycleRepeatMode()
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 6)
            .padding(.trailing, trailingInset)
            if player.upNextTracks.isEmpty {
                // Yingxia `MusicUpNext` (`MusicNowPlayingPanels.swift:86-88`):
                // no queue is an `EmptyResults` filling the panel.
                emptyState(symbol: "list.bullet", title: L.string("nowplaying.upNext.empty"),
                           message: L.string("nowplaying.upNext.emptyMessage"), settings: player.themeSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(player.upNextTracks, id: \.index) { entry in
                            upNextRow(entry.track, index: entry.index)
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
    }

    private var repeatIcon: String {
        switch player.queue?.repeatMode ?? .off {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    private var repeatLabel: String {
        switch player.queue?.repeatMode ?? .off {
        case .off: return L.string("nowplaying.repeat.off")
        case .all: return L.string("nowplaying.repeat.all")
        case .one: return L.string("nowplaying.repeat.one")
        }
    }

    /// Yingxia's Up Next mode button (`MusicNowPlayingPanels.swift:112-124`):
    /// icon only, 15pt semibold, 46x30 capsule — black on white 0.9 when on,
    /// white on white 0.14 when off.
    private func capsuleToggle(symbol: String, label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isOn ? Color.black : Color.white)
                .frame(width: 46, height: 30)
                .background(Capsule().fill(isOn ? Color.white.opacity(0.9) : Color.white.opacity(0.14)))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func upNextRow(_ track: PlaylistTrack, index: Int) -> some View {
        Button {
            player.playTrack(at: index)
        } label: {
            HStack(spacing: 12) {
                // (1.0.81) A cached song's own cover file first —
                // Yingxia `PosterLoader`
                // (`App/GlassKit.swift:1471`).
                if let cover = track.coverURL {
                    SavedCoverImage(remote: cover, local: player.localCoverURL(for: track)) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Image(systemName: "music.note")
                        .frame(width: 44, height: 44)
                        .background(Color.secondary.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let artist = track.displayArtist {
                        Text(artist)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let duration = track.durationSeconds {
                    Text(formatTime(duration))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.vertical, 6)
            // Duration's right edge aligns with the header
            // capsules' right edge (see `trailingInset`).
            .padding(.trailing, trailingInset)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                player.removeFromQueue(trackIndex: index)
            } label: {
                Label(L.string("nowplaying.upNext.remove"), menuIcon: "trash")
            }
        }
    }
}

// MARK: - Song info sheet

/// The "歌曲信息" sheet from the "..." menu, whole page
/// redone on Yingxia's layout (Jack 2026-12-24: 歌曲信息页
/// 没有按映匣的布局): cover header card, audio-spec tile
/// grid + status tiles, track-details and source sections
/// (`MusicSongInfoView.swift:12-176`). Card fills are the
/// theme glass veil over the theme canvas instead of
/// Yingxia's `.quaternary` (Jack 2026-12-24, menu pages
/// use the colour theme); every dimension, spacing, font
/// and symbol is Yingxia's.
struct SongInfoSheet: View {
    let player: PlayerViewModel
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]

    var body: some View {
        let track = player.currentTrack
        let probe = player.songInfoProbe
        let format = probe?.format

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    trackHeader(track)

                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeading("nowplaying.info.audioDetails", symbol: "waveform")
                        LazyVGrid(columns: columns, spacing: 10) {
                            specTile("nowplaying.info.audioFormat", value: format?.codec.name, symbol: "waveform")
                            specTile("nowplaying.info.fileSize", value: fileSize(probe?.byteLength), symbol: "externaldrive")
                            specTile("nowplaying.info.sampleRate", value: sampleRate(format?.sampleRate), symbol: "waveform")
                            if format?.isLossless == true {
                                specTile("nowplaying.info.bitDepth", value: format?.bitDepth.map { "\($0)-bit" }, symbol: "number")
                            } else {
                                specTile("nowplaying.info.bitrate", value: format?.bitrate.map { "\($0) kbps" }, symbol: "number")
                            }
                        }
                        HStack(spacing: 10) {
                            statusTile("nowplaying.info.completeness", value: completeness(probe?.completeness), symbol: "checkmark.seal")
                            statusTile("nowplaying.info.lossyFallback",
                                       value: player.songInfoHasSelection
                                           ? L.string(player.currentDegraded ? "nowplaying.info.yes" : "nowplaying.info.no")
                                           : nil,
                                       symbol: "waveform")
                        }
                    }

                    detailSection("nowplaying.info.trackDetails", symbol: "music.note.list") {
                        detailRow("nowplaying.info.album", value: track?.album, symbol: "square.stack")
                        Divider().padding(.leading, 32)
                        detailRow("nowplaying.info.duration", value: duration(track: track, probe: probe), symbol: "clock")
                    }

                    detailSection("nowplaying.info.source", symbol: "antenna.radiowaves.left.and.right") {
                        detailRow("nowplaying.info.source", value: player.songInfoSourceName ?? sourceCredit, symbol: "antenna.radiowaves.left.and.right")
                        if let credit = player.currentChannelCredit {
                            Divider().padding(.leading, 32)
                            detailRow("nowplaying.info.sourceCredit", value: credit, symbol: "quote.bubble")
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            // Whole page in the colour theme (Jack
            // 2026-12-24): theme canvas + glow under the
            // Yingxia layout, as the settings pages.
            .settingsGlassPage(store: player.themeSettingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(L.string("nowplaying.info.close"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func trackHeader(_ track: PlaylistTrack?) -> some View {
        HStack(spacing: 15) {
            // Yingxia `MusicArtwork(url:size: 72)`
            // (`MusicSongInfoView.swift:79`): square box,
            // radius size * 0.12 (`MusicMiniPlayer.swift:33`).
            Group {
                if let cover = track?.coverURL {
                    SavedCoverImage(remote: cover, local: player.currentLocalCoverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                } else {
                    Image(systemName: "music.note")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.secondary.opacity(0.2))
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 72 * 0.12, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(display(track?.title))
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(display(track?.displayArtist))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background { SettingsGlassRowView(onGlow: true) }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sectionHeading(_ title: String, symbol: String) -> some View {
        Label(L.string(title), systemImage: symbol)
            .font(.headline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 2)
    }

    private func specTile(_ title: String, value: String?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(L.string(title))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(display(value))
                .font(.body.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .padding(12)
        .background { SettingsGlassRowView(onGlow: true) }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statusTile(_ title: String, value: String?, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(L.string(title))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(display(value))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 12)
        .background { SettingsGlassRowView(onGlow: true) }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func detailSection<Content: View>(
        _ title: String,
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading(title, symbol: symbol)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 13)
                .background { SettingsGlassRowView(onGlow: true) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func detailRow(_ title: String, value: String?, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(L.string(title))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 12)
            Text(display(value))
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 9)
    }

    private func display(_ value: String?) -> String {
        value.flatMap { $0.isEmpty ? nil : $0 } ?? L.string("nowplaying.info.unavailable")
    }

    private func fileSize(_ bytes: Int?) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func sampleRate(_ rate: Int?) -> String? {
        guard let rate, rate > 0 else { return nil }
        let khz = Double(rate) / 1000
        return khz.formatted(.number.precision(.fractionLength(0...2))) + " kHz"
    }

    private func duration(track: PlaylistTrack?, probe: MusicProbeResult?) -> String? {
        guard let seconds = probe?.duration ?? track?.durationSeconds,
              seconds.isFinite, seconds > 0 else { return nil }
        return formatTime(seconds)
    }

    private func completeness(_ value: MusicCompleteness?) -> String? {
        guard let value else { return nil }
        return switch value {
        case .complete: L.string("nowplaying.info.complete")
        case .preview: L.string("nowplaying.info.preview")
        case .unknown: L.string("nowplaying.info.unknown")
        }
    }

    /// Aloha has no candidate name for YouTube / plugin
    /// playback (Yingxia `selection.candidate.name`,
    /// `MusicSongInfoView.swift:48`): the upstream label
    /// (`songInfoSourceName`) stands in when there is one,
    /// else the platform the track came from.
    private var sourceCredit: String {
        guard let track = player.currentTrack else { return "YouTube" }
        switch track.effectiveSource {
        case .youtube, .spotify: return "YouTube"
        case .qq: return L.platformName(.qq)
        case .netease: return L.platformName(.netease)
        case .kuwo: return L.platformName(.kuwo)
        case .migu: return L.platformName(.migu)
        case .ext: return L.platformName(.ext)
        }
    }
}

// MARK: - Cover average colour

/// The cover's average colour (1x1 draw), for the standard
/// background gradient. Falls back to dark grey with no cover.
@MainActor
final class CoverAverageColor: ObservableObject {
    @Published var color: Color = Color(white: 0.12)
    private var task: Task<Void, Never>?

    func load(url: URL?) {
        task?.cancel()
        guard let url else {
            color = Color(white: 0.12)
            return
        }
        task = Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data),
                  let cgImage = image.cgImage else { return }
            let uiColor = CoverAverageColor.averageColor(of: cgImage)
            guard !Task.isCancelled else { return }
            color = Color(uiColor)
        }
    }

    private static func averageColor(of cgImage: CGImage) -> UIColor {
        let width = 1
        let height = 1
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var pixel = [UInt8](repeating: 0, count: bytesPerPixel)
        guard let context = CGContext(
            data: &pixel,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return UIColor(white: 0.12, alpha: 1) }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return UIColor(
            red: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255,
            alpha: 1
        )
    }
}

extension Color {
    /// Mix this colour toward black by `amount` (0 = unchanged,
    /// 1 = black): the standard background gradient.
    func darkened(by amount: CGFloat) -> Color {
        let uiColor = UIColor(self)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return self }
        let factor = 1 - min(1, max(0, amount))
        return Color(red: Double(red * factor), green: Double(green * factor), blue: Double(blue * factor))
    }
}

// MARK: - Bare video layer

/// A bare video layer (no transport controls) for the full-screen
/// video player. It renders the shared AVPlayer; the video player
/// view owns the chrome (Done, scrubber, play/pause).
///
/// The view's backing layer IS the AVPlayerLayer, so UIKit resizes
/// the video layer automatically on every bounds change (rotation,
/// Duo fold/unfold, container resize). 1.0.2 added the layer as a
/// plain sublayer and only set its frame in updateUIView, which
/// SwiftUI does not reliably call on resize — the layer kept a
/// stale (often zero) frame and the video was invisible even
/// though the item was playing.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerVideoView {
        let view = PlayerVideoView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        // Letterbox: the video is usually 16:9 and the player view
        // is not — .resizeAspectFill would crop the sides off.
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerVideoView, context: Context) {
        uiView.playerLayer.player = player
    }

    final class PlayerVideoView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - The "..." menu (Yingxia `moreMenu`, one menu for every skin)

/// Which sheet the "..." menu opens, owned by `NowPlayingView` (not by the menu itself) —
/// Yingxia owns the same states on its screen (`showsChannels` / `showsSongInfo` /
/// `showsLyricsPicker` / `showsTiming`, `MusicNowPlayingScreen.swift:19-26`).
enum MoreMenuSheet: Identifiable {
    case songInfo
    case lyricsEditor
    case lyricsPicker
    case lyricsAppearance
    case channels
    case sound
    /// Coda's 音源优选 picker, for the four Yingxia skins
    /// (the 简约 skin opens it from its quality badge).
    case sourcePicker

    var id: Self { self }
}

/// The script submenu (Yingxia `MusicLyricsScriptPicker`, `App/MusicPlayerViews.swift:418-436`):
/// Automatic / Traditional / Simplified, shown when the lyric contains Chinese. Its own view so the
/// picker observes the lyrics store and the checkmark moves when the choice changes.
private struct LyricsScriptMenu: View {
    let store: LyricsStore

    var body: some View {
        Menu {
            Picker(L.string("nowplaying.convertScript"), selection: Binding(get: { store.script }, set: { store.script = $0 })) {
                ForEach(LyricsScript.allCases, id: \.self) { script in
                    Text(script.label).tag(script)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(L.string("nowplaying.convertScript"), menuIcon: "character")
        }
    }
}

/// Yingxia's `moreMenu(music)` (`MusicNowPlayingScreen.swift:292`): ONE menu for every skin — the
/// standard page uses it inline, and the glass, studio and turntable skins take it passed in
/// (1.0.34: the three skins used to carry their own short menus, so options were missing there).
/// Each skin keeps only its own "..." button look (Yingxia's sizes: standard 20/22pt in a 40pt
/// white-0.16 circle, glass 17pt in 34pt, studio 15pt in 36pt, turntable 17pt in 40pt).
///
/// WHY this plain SwiftUI `Menu` does not flicker here (1.0.45) — the structure Yingxia relies on,
/// ported instead of worked around:
///
/// Yingxia's session is `@Observable` (`MusicPlaybackSession.swift:14`), so only views that actually
/// read a property re-render when it changes. Its 0.25s tick sets only `position` / `duration`
/// (`MusicPlaybackSession.swift:1325-1337`); `isPlaying` is computed from `phase`. The screen's body
/// reads only the track, the style and the panel — never time — so the `Menu` value built in
/// `moreMenu(music)` is created once per track/style change, never on a tick, and the presented
/// `UIMenu` is never rebuilt while playing.
///
/// This plugin had the same plain `Menu` in 1.0.40/1.0.42 and it still flickered on device, because
/// the mechanism underneath was different in two places, both fixed in 1.0.45:
/// - The player was an `ObservableObject` with `@Published` time: every `@ObservedObject` view —
///   including `NowPlayingView`, whose body calls `moreMenu()` — re-ran twice a second, handing
///   SwiftUI a fresh menu value on every tick. The 1.0.42 `Equatable` gate could not save it: it
///   covered only the standard placement (`.equatable()` at the header call site); the three skin
///   placements passed a fresh `NowPlayingMoreMenu` on every tick, and a `.equatable()` wrapper
///   cannot be passed as the skins' `menu: NowPlayingMoreMenu` parameter anyway (different type).
///   The player is `@Observable` now (`PlayerViewModel`), so this view's body re-runs only when a
///   property it reads changes — and it reads none that move on a tick (see below).
/// - The 0.5s tick also assigned `isPlaying` on every tick, and this view reads `isPlaying` in its
///   own body (artwork scale, transport glyph). The tick no longer touches it (see
///   `PlayerViewModel`): `isPlaying` is set only on real transitions (pause / resume / play /
///   stop / track end), exactly as Yingxia's tick never touches `phase`.
/// - The sleep timer counts `sleepTimerRemaining` down once a second, and the status row read it
///   in this view's body — so an armed sleep timer would still re-run the page every second. The
///   status row is now its own view (`NowPlayingStatusRow` below), as Yingxia's sleep badge
///   (`SleepTimerBadge`) is its own view; the countdown re-renders only that row.
///
/// What this view's body reads, and why none of it moves on a tick: `player.currentTrack` (track
/// changes only), `player.presentedStyle` (style changes only), `panel` (`@State`), `isPlaying` /
/// `isResolving` / `errorKey` / `queue` (real transitions only), `themeAccent` / `themeAmber`
/// (theme picks only). `currentTime` / `duration` are read only by `SeekBar` and the studio
/// waveform — separate view structs, as Yingxia's `MusicScrubber` is its own view. The menu
/// content reads the track, the liked flag, the repeat mode, the style and the lyrics-store flags
/// — nothing time-varying — so an open menu is never rebuilt while playing. The player is held as
/// a plain `let` here, never `@ObservedObject`: with `@Observable`, reads in `body` track
/// without it.
struct NowPlayingMoreMenu: View, Equatable {
    /// The player, for actions and menu content — deliberately NOT `@ObservedObject`: observing it
    /// would re-run this body on every publish. With `@Observable`, the content closure's reads
    /// track only the properties it actually reads (track, liked, repeat, style, lyrics flags),
    /// none of which move on a playback tick.
    let player: PlayerViewModel
    /// The home view model (1.0.114): the Add to Playlist
    /// submenu reads its playlists, and Go to Album checks
    /// whether that album's page is already on screen.
    /// Plain, NOT `@ObservedObject` (2026-12-16, Jack: the
    /// open menu flickered and could not be used): the home
    /// model republishes for reasons that have nothing to do
    /// with this menu (plugin-manager / settings / aggregate
    /// forwarding in `AlohaViewModel.init`), and every publish
    /// re-ran this body and rebuilt the presented `UIMenu`.
    /// Playlist/album changes reach the menu through the
    /// snapshot below instead: the parent re-creates this
    /// value on its own re-renders, and `.equatable()` at
    /// every placement lets the body re-run only when a
    /// snapshot field the menu actually shows has changed.
    let viewModel: AlohaViewModel
    let labelStyle: LabelStyle
    @Binding var menuSheet: MoreMenuSheet?
    /// Show the lyrics' timing bar over the lyrics panel (Yingxia's timing item): set by the parent, which
    /// owns the panel and the bar's state — a closure capturing @State writes works like a Button action.
    let onShowLyricsTiming: () -> Void

    /// Everything the menu's rows actually show, captured
    /// when the parent builds this value. Equality is this
    /// snapshot alone, so playback ticks, skin re-renders and
    /// unrelated model publishes hand SwiftUI an equal menu
    /// and the presented menu is never rebuilt under the
    /// finger; a real change (track, like, repeat, style,
    /// lyrics state, download state, playlists, sleep,
    /// quality) still re-runs the body and updates the rows.
    private struct Snapshot: Equatable {
        var labelStyle: LabelStyle
        var track: PlaylistTrack?
        var liked: Bool
        var playlists: [String]
        var albumOnScreen: String?
        var foundMusicVideo: Bool
        var hasLyricsStore: Bool
        var hasSyncedLyrics: Bool
        var lyricsContainChinese: Bool
        var lyricsScript: LyricsScript?
        var lyricsPickedID: String?
        var lyricsImported: Bool
        var lyricsLoading: Bool
        var lyricsSource: String
        var lyricsWordTimed: Bool
        var lyricsHasLines: Bool
        var showsVideo: Bool
        var isResolving: Bool
        var changingQuality: Bool
        var qualityLevel: AlohaExpectedQualityLevel?
        var soundSummary: String
        var downloadSaved: Bool
        var downloadPending: PendingDownload.Status?
        var downloadLocal: Bool
        var shuffling: Bool
        var queueCount: Int
        var repeatMode: RepeatMode
        var presentedStyle: PlayerStyle
        var sleepEndsWithItem: Bool
        var sleepDeadline: Date?
        var sleepMinutes: Int?
        var hasViewAlbum: Bool
        var hasViewArtist: Bool
        var iconStyle: String
        var language: String
    }

    private let snapshot: Snapshot

    static func == (lhs: NowPlayingMoreMenu, rhs: NowPlayingMoreMenu) -> Bool {
        lhs.snapshot == rhs.snapshot
    }

    init(player: PlayerViewModel, viewModel: AlohaViewModel, labelStyle: LabelStyle,
         menuSheet: Binding<MoreMenuSheet?>, onShowLyricsTiming: @escaping () -> Void) {
        self.player = player
        self.viewModel = viewModel
        self.labelStyle = labelStyle
        self._menuSheet = menuSheet
        self.onShowLyricsTiming = onShowLyricsTiming
        let track = player.currentTrack
        let store = player.lyricsStore
        let saved = track.flatMap { t in
            player.downloadsStore?.tracks.first(where: { $0.id == t.videoId })
        }
        self.snapshot = Snapshot(
            labelStyle: labelStyle,
            track: track,
            liked: player.isCurrentTrackLiked,
            playlists: viewModel.playlists.map { $0.playlistId + "\u{1}" + $0.displayTitle },
            albumOnScreen: viewModel.albumDestination.flatMap { $0.kind == .album ? $0.title : nil },
            foundMusicVideo: track.map { player.foundMusicVideoTrackId == $0.videoId } ?? false,
            hasLyricsStore: store != nil,
            hasSyncedLyrics: store?.hasSyncedLyrics ?? false,
            lyricsContainChinese: store?.lyricsContainChinese ?? false,
            lyricsScript: store?.script,
            lyricsPickedID: store?.pickedCandidate?.id,
            lyricsImported: store?.hasImportedLyrics ?? false,
            lyricsLoading: store?.isLoading ?? false,
            lyricsSource: store?.sourceLabel ?? "",
            lyricsWordTimed: store?.lyrics?.lines.contains { $0.words.count > 1 } ?? false,
            lyricsHasLines: !(store?.lyrics?.lines.isEmpty ?? true),
            showsVideo: track.map {
                $0.effectiveSource == .youtube || $0.effectiveSource == .spotify
            } ?? false,
            isResolving: player.isResolving,
            changingQuality: player.changingQuality,
            qualityLevel: player.currentQualityLevel,
            soundSummary: MusicSoundController.shared.summary,
            downloadSaved: saved != nil,
            downloadPending: track.flatMap { player.downloadQueue?.item(id: $0.videoId)?.status },
            downloadLocal: track?.catalogIDs?[.local] != nil
                || saved?.candidate?.platform == .local,
            shuffling: player.queue?.isShuffling ?? false,
            queueCount: player.queue?.tracks.count ?? 0,
            repeatMode: player.queue?.repeatMode ?? .off,
            presentedStyle: player.presentedStyle,
            sleepEndsWithItem: player.sleepEndsWithItem,
            sleepDeadline: player.sleepTimerDeadline,
            sleepMinutes: player.sleepTimerMinutes,
            hasViewAlbum: player.onViewAlbum != nil,
            hasViewArtist: player.onViewArtist != nil,
            iconStyle: UserDefaults.standard.string(forKey: IconStyle.key) ?? "",
            language: UserDefaults.standard.string(forKey: "aloha.language") ?? "")
    }

    /// The skin's own "..." button look (Yingxia's sizes).
    enum LabelStyle: Equatable {
        /// Standard: 20pt when a panel is open, 22pt otherwise, in a 40pt white-0.16 circle.
        case standard(compact: Bool)
        /// Glass: 17pt (the skin frames it 34pt).
        case glass
        /// Studio: 17pt in a 44pt knob, 56pt tap frame.
        case studio
        /// Turntable: 17pt (the skin frames it 40pt).
        case turntable
        /// Coda: title3 semibold (the skin frames it 44pt).
        case coda
        /// Coda wide bottom bar: same menu and glyph, but on
        /// the bar's light glass — primary ink, no forced
        /// dark menu (Jack 2026-12-18: button and menu icons
        /// were white on the light bar, unreadable).
        case codaBar
    }

    private var isCodaStyle: Bool { labelStyle == .coda || labelStyle == .codaBar }

    var body: some View {
        if labelStyle == .glass {
            // Jack 2026-12-25: the glass skin's "…" still lagged
            // and still showed a translucent circle behind the
            // dots. Both are the SwiftUI Menu itself: on iOS 26
            // its morph draws a system highlight over the
            // label's content shape (black block 2026-12-24,
            // black circle, now translucent circle — no button
            // style removes it, DO's stated next step was
            // UIKit), and the morph snapshots the label inside
            // the liquid-glass slab. So glass alone presents a
            // UIKit UIMenu from a transparent button laid over
            // the SwiftUI dots: the dots keep the skin's ink,
            // the button draws nothing in any state, and the
            // menu anchors to the small button, not the slab.
            // Items mirror `yingxiaContent(coda: false)` below
            // item for item (`glassUIMenu`); every other skin
            // keeps Yingxia's plain SwiftUI Menu untouched.
            ZStack {
                label.allowsHitTesting(false)
                GlassMenuButton(menu: glassUIMenu)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(L.string("player.more"))
        } else {
            Menu {
                content
            } label: {
                label
            }
            // Coda's menu chrome (NowPlayingView.swift:1641-1653)
            // for 简约 only; other skins keep the system menu
            // behaviour and their own accessibility label.
            .modifier(AlohaCodaMenuStyle(enabled: isCodaStyle, onDark: labelStyle == .coda))
            // Yingxia 1.8.52 (`MusicNowPlayingScreen.swift:362-372`):
            // the menu keeps its written order.
            .menuOrder(.fixed)
            .accessibilityLabel(isCodaStyle
                                ? L.string("coda.moreActions")
                                : L.string("player.more"))
        }
    }

    /// The glass skin's menu as a UIMenu: the same items, in
    /// the same order, with the same conditions and actions
    /// as `yingxiaContent(coda: false)` — like, song info,
    /// add to playlist, artist, album, MV, similar,
    /// instrumental, lyrics, divider, video/channels, source
    /// picker, sound, download, repeat, style, sleep, stop.
    /// Icons go through `MenuIcon.uiImage`, the UIKit twin
    /// of the SwiftUI labels' `menuIcon`. Built when the
    /// body runs; the equatable snapshot gate at the skin
    /// placement keeps it from rebuilding on playback ticks,
    /// exactly as it protected the SwiftUI menu.
    private var glassUIMenu: UIMenu {
        let player = player
        let viewModel = viewModel
        let sheet = $menuSheet
        let showTiming = onShowLyricsTiming
        func action(_ title: String, _ symbol: String,
                    subtitle: String? = nil,
                    attributes: UIMenuElement.Attributes = [],
                    state: UIMenuElement.State = .off,
                    handler: @escaping () -> Void) -> UIAction {
            UIAction(title: title, subtitle: subtitle,
                     image: MenuIcon.uiImage(symbol),
                     attributes: attributes, state: state) { _ in handler() }
        }
        var groups: [[UIMenuElement]] = []
        var items: [UIMenuElement] = []
        if let track = player.currentTrack {
            items.append(action(
                L.string(player.isCurrentTrackLiked ? "favorites.unlike" : "favorites.like"),
                player.isCurrentTrackLiked ? "heart.slash" : "heart") {
                player.toggleLikeCurrentTrack()
            })
            items.append(action(L.string("nowplaying.menu.songInfo"), "info.circle") {
                sheet.wrappedValue = .songInfo
            })
            // Add to Playlist (`MusicPlaylistMenu`): New
            // Playlist… closes the player first, then each
            // playlist adds the track.
            var playlistItems: [UIMenuElement] = [
                action(L.string("search.newPlaylist"), "plus") {
                    player.nowPlayingPresented = false
                    viewModel.playlistPrompt = MusicPlaylistPrompt(.create([track], moveFrom: nil))
                }
            ]
            for playlist in viewModel.playlists {
                playlistItems.append(action(playlist.displayTitle, "music.note.list") {
                    Task { _ = await viewModel.addTrack(track, to: playlist) }
                })
            }
            items.append(UIMenu(title: L.string("search.addToPlaylist"),
                                image: MenuIcon.uiImage("text.badge.plus"),
                                children: playlistItems))
            // Go to Artist (`artistItems`): one item, or a
            // submenu naming each singer.
            let artists = MusicMatching.artistNames(track).reduce(into: [String]()) { names, name in
                if !names.contains(name) { names.append(name) }
            }
            if let viewArtist = player.onViewArtist, let first = artists.first {
                if artists.count == 1 {
                    items.append(action(L.string("nowplaying.menu.viewArtist"), "music.mic") {
                        viewArtist(first)
                    })
                } else {
                    items.append(UIMenu(
                        title: L.string("nowplaying.menu.viewArtist"),
                        image: MenuIcon.uiImage("music.mic"),
                        children: artists.map { artist in
                            action(artist, "music.mic") { viewArtist(artist) }
                        }))
                }
            }
            if let viewAlbum = player.onViewAlbum, showsAlbumItem(track) {
                items.append(action(L.string("nowplaying.menu.viewAlbum"), "square.stack") {
                    viewAlbum(track)
                })
            }
            if player.foundMusicVideoTrackId == track.videoId {
                items.append(action(L.string("nowplaying.playMV"), "music.note.tv") {
                    player.openMusicVideo()
                })
            }
            items.append(action(L.string("nowplaying.menu.similar"),
                                "dot.radiowaves.left.and.right") {
                player.startRadio(from: track)
            })
            if MusicInstrumental.canLook(track) {
                items.append(action(L.string("nowplaying.menu.instrumental"), "mic.slash") {
                    player.findInstrumental(for: track)
                })
            }
            if player.lyricsStore != nil {
                items.append(action(L.string("lyrics.choose"), "text.magnifyingglass") {
                    sheet.wrappedValue = .lyricsPicker
                })
                items.append(action(L.string("lyrics.editorTitle"), "text.quote") {
                    sheet.wrappedValue = .lyricsEditor
                })
                if player.lyricsStore?.hasSyncedLyrics == true {
                    items.append(action(L.string("nowplaying.lyricsTime"), "timer") {
                        showTiming()
                    })
                }
                if player.lyricsStore?.lyricsContainChinese == true,
                   let store = player.lyricsStore {
                    items.append(UIMenu(
                        title: L.string("nowplaying.convertScript"),
                        image: MenuIcon.uiImage("character"),
                        children: LyricsScript.allCases.map { script in
                            action(script.label, "character",
                                   state: store.script == script ? .on : .off) {
                                store.script = script
                            }
                        }))
                }
                items.append(action(L.string("lyrics.settings"), "paintpalette") {
                    sheet.wrappedValue = .lyricsAppearance
                })
            }
            // Yingxia's Divider: the track actions end here.
            groups.append(items)
            items = []
        }
        if showsVideoAction {
            items.append(action(L.string("nowplaying.menu.openInVideoPlayer"),
                                "play.rectangle",
                                attributes: player.isResolving ? .disabled : []) {
                player.openVideoPlayer()
            })
        } else {
            items.append(action(L.string("nowplaying.menu.channels"),
                                "antenna.radiowaves.left.and.right") {
                sheet.wrappedValue = .channels
            })
        }
        items.append(action(
            L.string("coda.sourcePicker.title"),
            player.changingQuality ? "hourglass" : "waveform",
            subtitle: player.currentQualityLevel?.title ?? L.string("play.quality.title"),
            attributes: player.changingQuality ? .disabled : []) {
            sheet.wrappedValue = .sourcePicker
        })
        items.append(action(L.string("sound.menu"), "slider.vertical.3",
                            subtitle: MusicSoundController.shared.summary) {
            sheet.wrappedValue = .sound
        })
        // Download / remove (`downloadItems`, snapshot state).
        if let track = player.currentTrack {
            if snapshot.downloadSaved && snapshot.downloadPending == nil {
                items.append(action(L.string("downloads.removeFromCache"), "trash",
                                    attributes: .destructive) {
                    removeDownload(track)
                })
            } else if snapshot.downloadSaved || snapshot.downloadPending != nil {
                items.append(action(L.string("downloads.cancelCaching"), "trash",
                                    attributes: .destructive) {
                    removeDownload(track)
                })
            } else if !snapshot.downloadLocal {
                items.append(action(L.string("search.download"), "arrow.down.circle") {
                    Task { await player.download(track: track) }
                })
            }
        }
        // Repeat picker, as a submenu with the mode in force
        // checked (`MusicRepeatPicker`).
        let repeatMode = player.queue?.repeatMode ?? .off
        items.append(UIMenu(
            title: L.string("nowplaying.menu.repeat"),
            image: MenuIcon.uiImage(repeatMode == .one ? "repeat.1" : "repeat"),
            children: [
                action(L.string("nowplaying.repeat.off"), "repeat",
                       state: repeatMode == .off ? .on : .off) {
                    player.setRepeatMode(.off)
                },
                action(L.string("nowplaying.repeat.all"), "repeat",
                       state: repeatMode == .all ? .on : .off) {
                    player.setRepeatMode(.all)
                },
                action(L.string("nowplaying.repeat.one"), "repeat.1",
                       state: repeatMode == .one ? .on : .off) {
                    player.setRepeatMode(.one)
                },
            ]))
        // Player style picker, current style checked.
        items.append(UIMenu(
            title: L.string("nowplaying.menu.playerStyle"),
            image: MenuIcon.uiImage("paintpalette"),
            children: PlayerStyle.allCases.map { style in
                action(playerStyleName(style), "paintpalette",
                       state: player.presentedStyle == style ? .on : .off) {
                    player.setPlayerStyle(style)
                }
            }))
        // Sleep timer (`SleepTimerMenu`): status subtitle
        // while armed, the choice in force checked.
        let sleepOn = player.sleepEndsWithItem || player.sleepTimerDeadline != nil
        let sleepStatus: String? = sleepOn
            ? (player.sleepEndsWithItem
               ? L.string("nowplaying.sleep.endOfSong")
               : String(format: L.string("nowplaying.sleep.until"),
                        (player.sleepTimerDeadline ?? Date())
                            .formatted(date: .omitted, time: .shortened)))
            : nil
        func sleepAction(_ title: String, minutes: Int?) -> UIAction {
            action(title, "moon.zzz",
                   state: !player.sleepEndsWithItem
                       && player.sleepTimerMinutes == minutes ? .on : .off) {
                player.setSleepTimer(minutes: minutes)
            }
        }
        items.append(UIMenu(
            title: L.string("nowplaying.menu.sleepTimer"),
            subtitle: sleepStatus,
            image: MenuIcon.uiImage(sleepOn ? "moon.zzz.fill" : "moon.zzz"),
            children: [
                sleepAction(L.string("nowplaying.sleep.offChoice"), minutes: nil),
                sleepAction(L.string("nowplaying.sleep.15"), minutes: 15),
                sleepAction(L.string("nowplaying.sleep.30"), minutes: 30),
                sleepAction(L.string("nowplaying.sleep.45"), minutes: 45),
                sleepAction(L.string("nowplaying.sleep.60"), minutes: 60),
                sleepAction(L.string("nowplaying.sleep.90"), minutes: 90),
                action(L.string("nowplaying.sleep.endOfSong"), "music.note",
                       state: player.sleepEndsWithItem ? .on : .off) {
                    player.setSleepTimerEndOfSong()
                },
            ]))
        items.append(action(L.string("player.stop"), "xmark",
                            attributes: .destructive) {
            player.stop()
        })
        groups.append(items)
        return UIMenu(children: groups.map {
            UIMenu(options: .displayInline, children: $0)
        })
    }

    /// The skin's own "..." button look (Yingxia's sizes).
    /// (1.0.112) Every label carries its own frame and content
    /// shape, as Yingxia's labels do (`MusicNowPlayingScreen.swift:40,47,54`,
    /// HEAD 903fe33, where the comment says it plainly: a menu
    /// answers only where its own label is, and the three dots
    /// alone are some 17 by 4 points, so most taps on the
    /// button did nothing). Aloha had the frame and content
    /// shape on the Menu from outside for glass / studio /
    /// turntable, which does not widen the menu's own tap
    /// area — Jack: the button needed many taps to answer.
    @ViewBuilder
    private var label: some View {
        switch labelStyle {
        case .standard(let compact):
            Image(systemName: "ellipsis")
                .font(.system(size: compact ? 20 : 22, weight: .bold))
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.16), in: Circle())
                // Jack 2026-12-20: every skin's top-row menu
                // answers over 44pt; the circle stays 40pt.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        case .glass:
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold))
                .frame(width: 34, height: 34)
                // Circular hit shape, not the rectangle whose
                // pressed fill showed as a black block over
                // the glass pane (Jack 2026-12-24); the 44pt
                // tap area stays.
                .frame(width: 44, height: 44).contentShape(Circle())
        case .studio:
            // Original size (Jack 2026-12-23: enlarged top
            // row too big); whole 44pt frame still answers,
            // not just the dots.
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold))
                .frame(width: 36, height: 36)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        case .turntable:
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold))
                .frame(width: 40, height: 40)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        case .coda:
            Image(systemName: "ellipsis").font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        case .codaBar:
            // Primary, not white: the 简约 skin forces a dark
            // environment (primary = white there), the wide
            // bar follows the theme (primary = dark on light).
            Image(systemName: "ellipsis").font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40).contentShape(Circle())
        }
    }

    /// 简约 takes Coda's portrait menu first
    /// (NowPlayingView.swift:1677-1708), then every other
    /// function of our player's menu (Yingxia
    /// `MusicNowPlayingScreen.swift:299-369`) — Jack
    /// 2026-12-14: 简约更多菜单接上我们播放器更多菜单全部
    /// 功能. Duplicates appear once, in Coda's form:
    /// go-to album/artist, lyrics timing, sleep timer,
    /// download. The other four skins keep Yingxia's
    /// menu below, unchanged.
    @ViewBuilder
    private var content: some View {
        if isCodaStyle {
            codaContent
            Divider()
            yingxiaContent(coda: true)
        } else {
            yingxiaContent(coda: false)
        }
    }

    /// The "..." menu (Yingxia `MusicNowPlayingScreen.moreMenu`, `App/MusicNowPlayingScreen.swift:292-360`):
    /// like, song info, add to playlist, view artist / album, play MV, choose lyrics, lyrics editor,
    /// lyric timing (synced lyrics only — it switches to the lyrics panel and puts the timing bar over it),
    /// Chinese script submenu (Chinese lyrics only), lyrics settings, then — with or without a track —
    /// video or channels, quality (a channel stream only, 1.0.103), download, repeat, style, sleep, stop.
    /// "Choose Lyrics…" is the candidate picker (1.0.102); the hand-edit editor keeps its own entry
    /// (Aloha's own feature — Yingxia has no hand-edit editor). Sound (1.0.106) follows Quality.
    @ViewBuilder
    private func yingxiaContent(coda: Bool) -> some View {
        if let track = player.currentTrack {
            Button {
                player.toggleLikeCurrentTrack()
            } label: {
                Label(
                    L.string(player.isCurrentTrackLiked ? "favorites.unlike" : "favorites.like"),
                    menuIcon: player.isCurrentTrackLiked ? "heart.slash" : "heart")
            }
            Button {
                menuSheet = .songInfo
            } label: {
                Label(L.string("nowplaying.menu.songInfo"), menuIcon: "info.circle")
            }
            // Add to Playlist is Yingxia's submenu (1.0.114),
            // not a sheet button: New Playlist… plus each
            // playlist, tapped to add (`MusicPlaylistMenu`,
            // `App/MusicPlaylistViews.swift:38-70`; the menu
            // item is `MusicNowPlayingScreen.swift:306`). The
            // sheet stays for the row menus that still use it.
            // New Playlist… closes the player first: the name
            // prompt is asked at the root, under this cover.
            MusicPlaylistMenu(tracks: [track], viewModel: viewModel, onCreate: { player.nowPlayingPresented = false })
            if !coda {
                artistItems(track)
            }
            if !coda, let viewAlbum = player.onViewAlbum, showsAlbumItem(track) {
                Button {
                    viewAlbum(track)
                } label: {
                    Label(L.string("nowplaying.menu.viewAlbum"), menuIcon: "square.stack")
                }
            }
            // Play MV only once the lookup has found one
            // (1.0.114; Yingxia `if let video`,
            // `MusicNowPlayingScreen.swift:309`) — not shown
            // by source and disabled while resolving.
            if player.foundMusicVideoTrackId == track.videoId {
                Button {
                    player.openMusicVideo()
                } label: {
                    Label(L.string("nowplaying.playMV"), menuIcon: "music.note.tv")
                }
            }
            // Play Similar Songs + Find Instrumental Version,
            // together after Play MV (Yingxia
            // `MusicSongFindMenuItems`, `MusicRadioViews.swift:22-44`;
            // Jack 2026-12-24). Instrumental left out for a song
            // that already is one.
            Button {
                player.startRadio(from: track)
            } label: {
                Label(L.string("nowplaying.menu.similar"), menuIcon: "dot.radiowaves.left.and.right")
            }
            .accessibilityIdentifier("music.row.similar")
            if MusicInstrumental.canLook(track) {
                Button {
                    player.findInstrumental(for: track)
                } label: {
                    Label(L.string("nowplaying.menu.instrumental"), menuIcon: "mic.slash")
                }
                .accessibilityIdentifier("music.row.instrumental")
            }
            if player.lyricsStore != nil {
                // (1.0.102) "Choose Lyrics…" is Yingxia's candidate
                // picker (`MusicLyricsPicker`,
                // `MusicNowPlayingScreen.swift:311-313`), not the
                // editor — the picker lives in `LyricsPickerView`.
                Button {
                    menuSheet = .lyricsPicker
                } label: {
                    Label(L.string("lyrics.choose"), menuIcon: "text.magnifyingglass")
                }
                // The hand-edit editor keeps its own entry:
                // Yingxia has no hand-edit editor, so this row has
                // no Yingxia source — it is Aloha's own feature,
                // kept rather than removed.
                Button {
                    menuSheet = .lyricsEditor
                } label: {
                    Label(L.string("lyrics.editorTitle"), menuIcon: "text.quote")
                }
                if !coda, player.lyricsStore?.hasSyncedLyrics == true {
                    Button {
                        onShowLyricsTiming()
                    } label: {
                        Label(L.string("nowplaying.lyricsTime"), menuIcon: "timer")
                    }
                }
                if player.lyricsStore?.lyricsContainChinese == true, let store = player.lyricsStore {
                    LyricsScriptMenu(store: store)
                }
                // (1.0.102) "Lyrics Settings…" opens the
                // lyrics-appearance page (Yingxia
                // `MusicNowPlayingScreen.swift:330`).
                Button {
                    menuSheet = .lyricsAppearance
                } label: {
                    Label(L.string("lyrics.settings"), menuIcon: "paintpalette")
                }
                .accessibilityIdentifier("music.lyricsLook.open")
            }
            // Yingxia's Divider sits here — after the track
            // actions, before the player controls
            // (`MusicNowPlayingScreen.swift:324`).
            Divider()
        }
        // Video or channels: a track with its own video opens it; anything else — including no track at all —
        // shows Channels (Yingxia `sourceStream == nil` → Channels; the sheet handles an empty attempt list).
        if showsVideoAction {
            Button {
                player.openVideoPlayer()
            } label: {
                Label(L.string("nowplaying.menu.openInVideoPlayer"), menuIcon: "play.rectangle")
            }
            .disabled(player.isResolving)
        } else {
            Button {
                menuSheet = .channels
            } label: {
                Label(L.string("nowplaying.menu.channels"), menuIcon: "antenna.radiowaves.left.and.right")
            }
        }
        // Coda's 音源优选 (PlaybackSourcePicker.swift:12-147),
        // which only the 简约 skin could open, from its quality
        // badge (NowPlayingQualityControl.swift:69-78). Jack
        // 2026-12-17: every skin gets it here in the "…" menu
        // too (简约 keeps its badge as well), so no skin's
        // layout changes. Jack 2026-12-21 removed the 音质
        // menu that sat above it: this is the only quality
        // item left. Shown unconditionally — the sheet
        // itself handles a missing current track — with the
        // served tier as the second line.
        Button {
            menuSheet = .sourcePicker
        } label: {
            Label(L.string("coda.sourcePicker.title"),
                  menuIcon: player.changingQuality ? "hourglass" : "waveform")
            Text(player.currentQualityLevel?.title
                 ?? L.string("play.quality.title"))
        }
        .disabled(player.changingQuality)
        .accessibilityIdentifier("music.sourcePicker")
        // (1.0.106) Sound, after Quality and before download
        // (Yingxia `MusicSoundMenuButton`,
        // `App/MusicSoundView.swift:501-510`): shown for every
        // song, channel stream or not — the page itself says
        // when the playing stream can't be tapped (HLS).
        MusicSoundMenuButton { menuSheet = .sound }
        if !coda {
            downloadItems
        }
        if coda {
            // Coda's playback controls (NowPlayingView.swift:
            // 1748-1762): shuffle toggle beside repeat.
            Toggle(isOn: Binding(
                get: { player.queue?.isShuffling == true },
                set: { _ in player.toggleShuffle() }
            )) {
                Label(L.string("nowplaying.shuffle"), menuIcon: "shuffle")
            }
            .disabled((player.queue?.tracks.count ?? 0) < 2)
        }
        // Yingxia's `MusicRepeatPicker`
        // (`MusicNowPlayingScreen.swift:468-478`): the label
        // carries the current mode's symbol (`repeat`, One's
        // `repeat.1` — `MusicRepeatMode.symbol`,
        // `Sources/TVCore/MusicQueue.swift:155`), each row its
        // own, `.pickerStyle(.menu)`.
        Picker(selection: Binding(
            get: { player.queue?.repeatMode ?? .off },
            set: { player.setRepeatMode($0) }
        )) {
            Label(L.string("nowplaying.repeat.off"), menuIcon: "repeat").tag(RepeatMode.off)
            Label(L.string("nowplaying.repeat.all"), menuIcon: "repeat").tag(RepeatMode.all)
            Label(L.string("nowplaying.repeat.one"), menuIcon: "repeat.1").tag(RepeatMode.one)
        } label: {
            Label(L.string("nowplaying.menu.repeat"),
                  menuIcon: player.queue?.repeatMode == .one ? "repeat.1" : "repeat")
        }
        .pickerStyle(.menu)
        // Yingxia's Player Style picker
        // (`MusicNowPlayingScreen.swift:357-363`): a
        // `paintpalette` label, `.pickerStyle(.menu)`. The
        // choices carry no lock here — the plugin has no Pro.
        Picker(selection: Binding(
            get: { player.presentedStyle },
            set: { player.setPlayerStyle($0) }
        )) {
            ForEach(PlayerStyle.allCases, id: \.self) { style in
                Text(playerStyleName(style)).tag(style)
            }
        } label: {
            Label(L.string("nowplaying.menu.playerStyle"), menuIcon: "paintpalette")
        }
        .pickerStyle(.menu)
        if !coda {
            SleepTimerMenu(player: player)
        }
        Button(role: .destructive) {
            player.stop()
        } label: {
            Label(L.string("player.stop"), menuIcon: "xmark")
        }
    }

    /// 简约's menu opens with Coda's portrait menu, in
    /// Coda's order (NowPlayingView.swift:1677-1708):
    /// lyrics source, lyrics timing, sleep timer, go to
    /// album / artist, share, download; `content` then
    /// appends the rest of our player's menu. Coda copy with
    /// no Aloha localization key yet is Coda's own literal
    /// (gap: Resources not touched here); album/share omit
    /// themselves when Aloha has nothing to open/share, as
    /// Coda's album/share omit themselves without an album id
    /// / share URL (:1692-1706). The skin mounts this menu
    /// only with a track, as Coda's menu requires one (:1581).
    @ViewBuilder
    private var codaContent: some View {
        if let track = player.currentTrack {
            if let store = player.lyricsStore {
                CodaLyricsSourceMenu(store: store, track: track)
            } else {
                // No lyrics store, no source to pick: Coda's
                // row, disabled (NowPlayingView.swift:2102).
                Menu {
                } label: {
                    Label(L.string("coda.menu.lyricsSource"), menuIcon: "quote.bubble")
                }
                .disabled(true)
                .accessibilityIdentifier("lyricsSourceMenu")
            }
            // Lyrics timing (NowPlayingView.swift:1684-1686,
            // 1772-1848): the ControlGroup stays open on tap
            // (menuActionDismissBehavior .disabled, iOS 16.4+).
            if #available(iOS 16.4, *) {
                codaLyricsTiming.menuActionDismissBehavior(.disabled)
            } else {
                codaLyricsTiming
            }
            Divider()
            codaSleepTimerMenu
            Divider()
            if let album = track.album, !album.isEmpty,
               let viewAlbum = player.onViewAlbum, showsAlbumItem(track) {
                Button {
                    viewAlbum(track)
                } label: {
                    Label(String(format: L.string("coda.menu.goToAlbum"), album),
                          menuIcon: "music.note.list")
                }
            }
            // Go to artist is always a submenu, even for one
            // artist (NowPlayingView.swift:1698-1702); Aloha
            // splits its one artist string the existing way.
            Menu {
                ForEach(codaArtistNames(track), id: \.self) { artist in
                    Button(artist) { player.onViewArtist?(artist) }
                }
            } label: {
                Label(L.string("coda.menu.goToArtist"), menuIcon: "music.mic")
            }
            .disabled(player.onViewArtist == nil)
            Divider()
            if let url = Self.shareURL(for: track) {
                ShareLink(item: url) {
                    Label(L.string("coda.menu.share"),
                          menuIcon: "square.and.arrow.up")
                }
            }
            codaDownloadItems(track)
        }
    }

    private func codaArtistNames(_ track: PlaylistTrack) -> [String] {
        MusicMatching.artistNames(track).reduce(into: [String]()) { names, name in
            if !names.contains(name) { names.append(name) }
        }
    }

    /// Coda's sleep timer submenu (SleepTimerMenu.swift:12-58)
    /// over Aloha's existing timer: status row while active,
    /// minute buttons, end-of-track, cancel while active; the
    /// label carries the remaining time and the timer icon.
    /// Remaining is read from the fixed deadline, never the
    /// per-second tick, so an open menu is not rebuilt.
    private var codaSleepTimerMenu: some View {
        Menu {
            if let status = codaSleepStatus {
                Label(status, menuIcon: "timer")
                    .disabled(true)
                Divider()
            }
            ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                Button(String(format: L.string("coda.menu.minutesFormat"), minutes)) {
                    player.setSleepTimer(minutes: minutes)
                }
                .disabled(player.currentTrack == nil)
            }
            Button {
                player.setSleepTimerEndOfSong()
            } label: {
                Label(L.string("coda.menu.stopAtSongEnd"), menuIcon: "music.note")
            }
            .disabled(player.currentTrack == nil)
            if codaSleepIsActive {
                Divider()
                Button("取消睡眠定时", role: .destructive) {
                    player.setSleepTimer(minutes: nil)
                }
            }
        } label: {
            Label(codaSleepTitle,
                  menuIcon: codaSleepIsActive ? "timer.circle.fill" : "timer")
        }
        .disabled(player.currentTrack == nil && !codaSleepIsActive)
    }

    private var codaSleepIsActive: Bool {
        player.sleepEndsWithItem || player.sleepTimerDeadline != nil
    }

    /// SleepTimerMenu.swift:46-58.
    private var codaSleepTitle: String {
        if player.sleepEndsWithItem { return "睡眠定时（本曲结束）" }
        if player.sleepTimerDeadline != nil {
            return String(format: L.string("coda.menu.sleepTimerRemaining"),
                          codaSleepRemaining)
        }
        return L.string("nowplaying.menu.sleepTimer")
    }

    /// SleepTimerMenu.swift:60-72.
    private var codaSleepStatus: String? {
        if player.sleepEndsWithItem { return "将在当前歌曲结束时停止" }
        if player.sleepTimerDeadline != nil {
            return String(format: L.string("coda.menu.remaining"),
                          codaSleepRemaining)
        }
        return nil
    }

    /// SleepTimerMenu.swift:74-77 with Coda's duration format
    /// (Models.swift:599-605: minutes:seconds).
    private var codaSleepRemaining: String {
        guard let deadline = player.sleepTimerDeadline else { return "" }
        let total = Int(max(0, deadline.timeIntervalSinceNow).rounded())
        let secs = total % 60
        return "\(total / 60):\(secs < 10 ? "0" : "")\(secs)"
    }

    /// Coda's download actions (DownloadedMusicView.swift:
    /// 393-429) over Aloha's cache: remove when saved, cancel
    /// while on its way, resume when paused/failed, else
    /// download. Gap: Aloha's queue pauses all downloads or
    /// none (DownloadQueue.pauseAll), so Coda's per-track
    /// 暂停下载 has no real action here and is omitted, not
    /// faked with pause-all. A local file is not a cache
    /// entry, so it has no item (as in `downloadItems`).
    @ViewBuilder
    private func codaDownloadItems(_ track: PlaylistTrack) -> some View {
        // Snapshot, not the observable queue: its progress
        // ticks must not rebuild an open menu.
        let pendingStatus = snapshot.downloadPending
        let isSaved = snapshot.downloadSaved
        let isLocalOwn = snapshot.downloadLocal
        if pendingStatus == .paused || pendingStatus == .failed {
            Button {
                player.downloadQueue?.retry(track.videoId)
            } label: {
                Label(L.string("coda.menu.resumeDownload"), menuIcon: "play")
            }
        } else if pendingStatus != nil {
            Button(role: .destructive) {
                removeDownload(track)
            } label: {
                Label(L.string("coda.menu.cancelDownload"), menuIcon: "xmark")
            }
        } else if isSaved {
            Button(role: .destructive) {
                removeDownload(track)
            } label: {
                Label(L.string("coda.menu.removeDownload"), menuIcon: "trash")
            }
        } else if !isLocalOwn {
            Button {
                Task { await player.download(track: track) }
            } label: {
                Label(L.string("coda.menu.downloadEllipsis"), menuIcon: "arrow.down.circle")
            }
        }
    }

    /// Lyrics timing buttons (NowPlayingView.swift:1823-1848):
    /// ±0.2s around reset, disabled with no lyrics. Aloha's
    /// offset is in seconds, so ±0.2 directly. Coda's
    /// LyricsTiming* assets (Kubai.xcassets) at the same
    /// 20pt size (:1850-1862), loaded the IconStyle way
    /// (KubaiIcons.swift:83-88) so the plugin bundle
    /// renders them too.
    private var codaLyricsTiming: some View {
        ControlGroup {
            Button {
                player.lyricsStore?.adjustTimeOffset(by: -0.2)
            } label: {
                codaTimingLabel("-0.2s", asset: "LyricsTimingEarlier")
            }
            .accessibilityLabel(L.string("coda.menu.lyricsEarlier"))
            Button {
                player.lyricsStore?.resetTimeOffset()
            } label: {
                codaTimingLabel(L.string("coda.menu.timingReset"),
                                asset: "LyricsTimingReset")
            }
            .accessibilityLabel(L.string("coda.menu.timingResetLabel"))
            Button {
                player.lyricsStore?.adjustTimeOffset(by: 0.2)
            } label: {
                codaTimingLabel("+0.2s", asset: "LyricsTimingLater")
            }
            .accessibilityLabel(L.string("coda.menu.lyricsLater"))
        }
        .disabled(player.lyricsStore?.lyrics?.lines.isEmpty != false)
    }

    private func codaTimingLabel(_ title: String, asset: String) -> some View {
        Label {
            Text(title).font(.system(size: 12))
        } icon: {
            IconStyle.image(asset)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                // Primary: white in the 简约 dark menu, dark
                // in the wide bar's light menu.
                .foregroundStyle(.primary)
        }
    }

    /// A shareable page for the track, from the ids it
    /// carries (Coda `musicShareURL`, Track.swift:199-207,
    /// plus YouTube/Spotify, which are Aloha's own sources).
    /// Nil — no ShareLink — for ext/server/local tracks and
    /// platforms with no known public song page.
    static func shareURL(for track: PlaylistTrack) -> URL? {
        func encoded(_ id: String) -> String? {
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return trimmed.addingPercentEncoding(
                withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_")))
        }
        switch track.effectiveSource {
        case .youtube:
            guard let id = encoded(track.videoId) else { return nil }
            return URL(string: "https://www.youtube.com/watch?v=\(id)")
        case .spotify:
            guard let id = encoded(track.videoId) else { return nil }
            return URL(string: "https://open.spotify.com/track/\(id)")
        default:
            break
        }
        if let id = track.songID(for: .netease).flatMap(encoded) {
            return URL(string: "https://music.163.com/#/song?id=\(id)")
        }
        if let id = track.songID(for: .qq).flatMap(encoded) {
            return URL(string: "https://y.qq.com/n/ryqq/songDetail/\(id)")
        }
        if let id = track.songID(for: .kuwo).flatMap(encoded) {
            return URL(string: "https://www.kuwo.cn/play_detail/\(id)")
        }
        return nil
    }

    /// Download, or Remove once the song is saved or on its way (Yingxia `MusicDownloadMenuItems`,
    /// `App/MusicDownloadsView.swift:493-510`): the check is the saved record plus the queue, not
    /// `localFileURL` — the same state logic as the cached page's `MusicDownloadTrackMenu`. A local file
    /// is not a cache entry, so it has no item at all.
    @ViewBuilder
    private var downloadItems: some View {
        if let track = player.currentTrack {
            // Snapshot, not the observable queue (see above).
            let isSaved = snapshot.downloadSaved
            let pendingStatus = snapshot.downloadPending
            let isLocalOwn = snapshot.downloadLocal
            if isSaved && pendingStatus == nil {
                Button(role: .destructive) {
                    removeDownload(track)
                } label: {
                    Label(L.string("downloads.removeFromCache"), menuIcon: "trash")
                }
            } else if isSaved || pendingStatus != nil {
                Button(role: .destructive) {
                    removeDownload(track)
                } label: {
                    Label(L.string("downloads.cancelCaching"), menuIcon: "trash")
                }
            } else if !isLocalOwn {
                Button {
                    Task { await player.download(track: track) }
                } label: {
                    Label(L.string("search.download"), menuIcon: "arrow.down.circle")
                }
            }
        }
    }

    /// Cancel a download on its way and drop the saved record, if any (the cached page's `removeDownload`).
    private func removeDownload(_ track: PlaylistTrack) {
        player.downloadQueue?.remove([track.videoId])
        if let store = player.downloadsStore, let saved = store.tracks.first(where: { $0.id == track.videoId }) {
            try? store.delete(saved)
        }
    }

    private func playerStyleName(_ style: PlayerStyle) -> String {
        switch style {
        case .standard: return L.string("settings.playerStyle.standard")
        case .glass: return L.string("settings.playerStyle.glass")
        case .studio: return L.string("settings.playerStyle.studio")
        case .turntable: return L.string("settings.playerStyle.turntable")
        case .coda: return L.string("settings.playerStyle.coda")
        }
    }

    /// Go to Artist (1.0.114, Yingxia `MusicArtistMenu`,
    /// `App/MusicView.swift:722-748`): one item for a single
    /// artist, a submenu naming each when several sing it,
    /// and no item at all when the song names no artist. The
    /// names come from Aloha's existing splitter
    /// (`MusicMatching.artistNames`), deduplicated in order.
    @ViewBuilder
    private func artistItems(_ track: PlaylistTrack) -> some View {
        let artists = MusicMatching.artistNames(track).reduce(into: [String]()) { names, name in
            if !names.contains(name) { names.append(name) }
        }
        if let viewArtist = player.onViewArtist, let first = artists.first {
            if artists.count == 1 {
                Button {
                    viewArtist(first)
                } label: {
                    Label(L.string("nowplaying.menu.viewArtist"), menuIcon: "music.mic")
                }
            } else {
                Menu {
                    ForEach(artists, id: \.self) { artist in
                        Button {
                            viewArtist(artist)
                        } label: {
                            Label(artist, menuIcon: "music.mic")
                        }
                    }
                } label: {
                    Label(L.string("nowplaying.menu.viewArtist"), menuIcon: "music.mic")
                }
            }
        }
    }

    /// Whether Go to Album shows (1.0.114, Yingxia
    /// `MusicAlbumMenu`, `App/MusicView.swift:750-763`): left
    /// out when there is no album to look for, and when that
    /// album's page is already the one on screen. Aloha's
    /// lookup predicate is the union `MusicAlbumLookup.find`
    /// itself uses — an album known from an ID the song
    /// carries (`known`, own-library albums included), or a
    /// named album a catalog search can find (not an own song:
    /// its album lives on its server or in its folder). The
    /// on-screen album is the root stack's pushed destination,
    /// compared normalized as Yingxia compares its
    /// `musicAlbumOnScreen`.
    private func showsAlbumItem(_ track: PlaylistTrack) -> Bool {
        let lookable = MusicAlbumLookup.known(track) != nil
            || (!track.isOwn && !(track.album ?? "").isEmpty)
        guard lookable else { return false }
        let onScreen = viewModel.albumDestination.flatMap { $0.kind == .album ? $0.title : nil }
        return onScreen.map(MusicMatching.normalize) != track.album.map(MusicMatching.normalize)
    }

    /// Whether the "Open in Video Player" action applies: YouTube / Spotify tracks already have their own
    /// video — the same rule as `PlayerViewModel.showsVideoAction` (PlayerViewModel.swift:949).
    private var showsVideoAction: Bool {
        guard let track = player.currentTrack else { return false }
        return track.effectiveSource == .youtube || track.effectiveSource == .spotify
    }
}

/// Coda's lyrics source submenu (NowPlayingView.swift:
/// 2063-2105) over Aloha's lyrics store: automatic first,
/// then each platform the track carries a song id for whose
/// lyrics Aloha can really fetch (QQ / NetEase / Kuwo,
/// MusicLyrics.swift:747-752), the current pick checked,
/// and the current source with its 逐字/逐行 format below.
/// Picking goes through the store's existing per-song choice
/// (`useLyrics` / `useFoundLyrics`, LyricsView.swift:
/// 371-394). Gaps, not faked: Aloha has no per-plugin or
/// LRCLIB source selection and no known-no-lyrics disabling
/// (Coda :2093), and no instrumental flag for 纯音乐
/// (:2072); an imported lyric shows in the status row with
/// no row of its own. Its own view observing the store, as
/// Coda's is its own view and `LyricsScriptMenu` above.
private struct CodaLyricsSourceMenu: View {
    let store: LyricsStore
    let track: PlaylistTrack

    /// Coda `menuSources` (`AlternativeLyricsAPI.swift:69-76`):
    /// automatic, AMLL (when enabled), every active lyrics
    /// plugin, LRCLIB, plus the picked provider when it is no
    /// longer active.
    private var providers: [String] {
        var list = store.menuLyricProviders()
        if let picked = store.pickedProvider, !list.contains(picked) {
            list.append(picked)
        }
        return list
    }

    private var isAutomatic: Bool {
        store.pickedCandidate == nil && store.pickedProvider == nil
            && !store.hasImportedLyrics
    }

    /// NowPlayingView.swift:2067-2074.
    private var selectedSourceTitle: String {
        if isAutomatic && store.isLoading { return "自动优选中…" }
        let source = store.sourceLabel
        guard !source.isEmpty, let lyrics = store.lyrics,
              !lyrics.lines.isEmpty else { return "" }
        let wordTimed = lyrics.lines.contains { $0.words.count > 1 }
        return String(format: L.string(wordTimed ? "coda.menu.currentSourceWord"
                                       : "coda.menu.currentSourceLine"),
                      sourceName(source))
    }

    private func sourceName(_ label: String) -> String {
        switch label {
        case "QQ": return L.platformName(.qq)
        case "NetEase": return L.platformName(.netease)
        case "Kuwo": return L.platformName(.kuwo)
        default: return label
        }
    }

    var body: some View {
        Menu {
            Button {
                Task { await store.useFoundLyrics(for: track) }
            } label: {
                if isAutomatic {
                    Label(L.string("coda.menu.autoBest"), menuIcon: "checkmark")
                } else {
                    Text(L.string("coda.menu.autoBest"))
                }
            }
            ForEach(providers, id: \.self) { provider in
                Button {
                    Task { await store.useLyricProvider(provider, for: track) }
                } label: {
                    if store.pickedProvider == provider {
                        Label(LyricsStore.lyricProviderName(provider),
                              menuIcon: "checkmark")
                    } else {
                        Text(LyricsStore.lyricProviderName(provider))
                    }
                }
                .disabled(store.sourcesWithoutLyrics.contains(provider))
            }
            if !selectedSourceTitle.isEmpty {
                Divider()
                Text(selectedSourceTitle)
            }
        } label: {
            Label(store.isLoading ? L.string("coda.menu.lyricsSourceLoading")
                  : L.string("coda.menu.lyricsSource"),
                  menuIcon: "quote.bubble")
        }
        .accessibilityIdentifier("lyricsSourceMenu")
    }
}

/// Coda menu chrome for the 简约 skin (NowPlayingView.swift:
/// 1641-1653): fixed order, white tint, forced dark,
/// pressable label, 44pt frame, the immersiveMoreMenu
/// identifier. The wide bottom bar (onDark false) keeps the
/// same chrome but primary tint and the ambient scheme, so
/// menu and submenu icons stay readable on its light glass
/// (Jack 2026-12-18). Disabled = untouched system menu for
/// the other four skins.
private struct AlohaCodaMenuStyle: ViewModifier {
    let enabled: Bool
    let onDark: Bool
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .menuOrder(.fixed)
                .tint(onDark ? .white : .primary)
                .preferredColorScheme(onDark ? .dark : nil)
                .buttonStyle(AlohaCodaPressableStyle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("immersiveMoreMenu")
        } else {
            content
        }
    }
}

/// The glass skin's "…" presenter (Jack 2026-12-25): a
/// transparent UIKit button showing a UIMenu as its primary
/// action, laid over the SwiftUI dots. No image, no
/// background in any state — the translucent circle the
/// SwiftUI Menu's morph drew behind the dots has no source
/// here, and the menu anchors to this 44pt button instead
/// of morphing out of the liquid-glass slab (the lag).
/// The menu value is rebuilt only when the equatable
/// snapshot at the placement changes, so an open menu is
/// never rebuilt under the finger.
private struct GlassMenuButton: UIViewRepresentable {
    let menu: UIMenu

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.backgroundColor = .clear
        button.tintColor = .clear
        button.showsMenuAsPrimaryAction = true
        button.menu = menu
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        button.menu = menu
    }
}

/// The Sleep Timer submenu (1.0.114, Yingxia `SleepTimerMenu`,
/// `App/SleepTimer.swift:128-160`): an inline picker — Off
/// first, then 15/30/45 minutes, 1 hour, 90 minutes, End of
/// Song — ticking the choice in force, under a label with the
/// moon (`moon.zzz.fill` while on) and, while on, the status
/// as its subtitle ("Until 1:45 AM", or End of Song). Shared
/// by the "..." menu and the status row's badge, as Yingxia
/// shares it. The status reads the fixed deadline, never the
/// ticking remaining seconds, so an open menu is not rebuilt
/// every second.
struct SleepTimerMenu: View {
    let player: PlayerViewModel

    var body: some View {
        Menu {
            Picker(L.string("nowplaying.menu.sleepTimer"), selection: selection) {
                Text(L.string("nowplaying.sleep.offChoice")).tag(Choice.off)
                ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                    Text(sleepLabel(minutes)).tag(Choice.minutes(minutes))
                }
                Text(L.string("nowplaying.sleep.endOfSong")).tag(Choice.endOfItem)
            }
            .pickerStyle(.inline)
        } label: {
            Label {
                Text(L.string("nowplaying.menu.sleepTimer"))
                if isOn { Text(status) }
            } icon: {
                Image(systemName: isOn ? "moon.zzz.fill" : "moon.zzz")
            }
        }
        .accessibilityIdentifier("sleepTimer.menu")
    }

    private enum Choice: Hashable { case off, minutes(Int), endOfItem }

    /// Yingxia `SleepTimer.label(minutes:)` wording
    /// (`App/SleepTimer.swift:110-114`), through Aloha's keys.
    private func sleepLabel(_ minutes: Int) -> String {
        switch minutes {
        case 15: return L.string("nowplaying.sleep.15")
        case 30: return L.string("nowplaying.sleep.30")
        case 45: return L.string("nowplaying.sleep.45")
        case 60: return L.string("nowplaying.sleep.60")
        default: return L.string("nowplaying.sleep.90")
        }
    }

    private var isOn: Bool { player.sleepEndsWithItem || player.sleepTimerDeadline != nil }

    /// Yingxia `SleepTimer.status` (`App/SleepTimer.swift:102-108`).
    private var status: String {
        if player.sleepEndsWithItem { return L.string("nowplaying.sleep.endOfSong") }
        guard let deadline = player.sleepTimerDeadline else { return L.string("nowplaying.sleep.offChoice") }
        return String(format: L.string("nowplaying.sleep.until"),
                      deadline.formatted(date: .omitted, time: .shortened))
    }

    private var selection: Binding<Choice> {
        Binding {
            if player.sleepEndsWithItem { return .endOfItem }
            return player.sleepTimerMinutes.map(Choice.minutes) ?? .off
        } set: { choice in
            switch choice {
            case .off: player.setSleepTimer(minutes: nil)
            case .minutes(let minutes): player.setSleepTimer(minutes: minutes)
            case .endOfItem: player.setSleepTimerEndOfSong()
            }
        }
    }
}

private extension View {
    /// Runs `action` when a finger starts scrolling the scroll view in here, not when it follows the song. iOS 17
    /// can't tell, so there only a tap or the time puts the lyrics' timing away.
    /// (Yingxia `MusicNowPlayingScreen.onUserScroll`, `App/MusicNowPlayingScreen.swift:841`.)
    @ViewBuilder func onUserScroll(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18, *) {
            onScrollPhaseChange { _, phase in if phase == .interacting { action() } }
        } else {
            self
        }
    }
}

/// "Channels" (Yingxia `MusicChannelsView`,
/// `MusicPlayerViews.swift:468-528`): one row per candidate the
/// resolver knows for the current track — playable with its
/// format label, failed with its error, or not tried yet.
/// Tapping a playable row switches the track to that channel
/// (`music.choose(candidate)`); tapping a failed row retries
/// it. The rows come from the player's last resolution, so
/// they are stable while playing — this sheet is NOT fed by
/// the 0.5s time observer.
struct ChannelsSheet: View {
    let player: PlayerViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Group {
                if player.channelAttempts.isEmpty {
                    Text(L.string("nowplaying.channels.empty"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(player.channelAttempts.enumerated()), id: \.offset) { _, attempt in
                        // Yingxia `MusicChannelsView`
                        // (`MusicPlayerViews.swift:505-518, 531-549`):
                        // the row's leading icon names its state —
                        // the channel now playing gets the speaker
                        // in the theme accent, a failed one the
                        // warning triangle in amber, an untried one
                        // the dashed circle in secondary — and the
                        // checkmark beside the current row is the
                        // theme accent, not green. The current row
                        // is disabled: it is already playing.
                        // The resolver stops at the first success,
                        // so the succeeded row is the channel now
                        // playing.
                        let isCurrent: Bool = {
                            if case .succeeded = attempt.outcome { return true }
                            return false
                        }()
                        Button {
                            player.chooseChannel(provider: attempt.provider,
                                                 platform: attempt.platform,
                                                 songID: attempt.songID)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: channelStatusSymbol(attempt, isCurrent: isCurrent))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(channelStatusTint(attempt, isCurrent: isCurrent))
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(player.channelDisplayName(for: attempt.provider))
                                    Text(channelStatusText(attempt))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isCurrent {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(player.themeAccent)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .disabled(isCurrent)
                    }
                }
                }
                .settingsGlassRows(store: player.themeSettingsStore)
            }
            // Whole page in the colour theme (Jack
            // 2026-12-24), as SongInfoSheet above.
            .settingsGlassPage(store: player.themeSettingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .task { await player.loadChannelAttemptsIfNeeded() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                }
            }
        }
    }

    /// Yingxia `MusicChannelsView.rows`
    /// (`MusicPlayerViews.swift:531-549`): the row's leading
    /// symbol — the speaker for the channel now playing, the
    /// warning triangle for a failed one, the dashed circle
    /// for one not tried yet.
    private func channelStatusSymbol(_ attempt: ResolveAttempt, isCurrent: Bool) -> String {
        if isCurrent { return "speaker.wave.2.fill" }
        switch attempt.outcome {
        case .failed: return "exclamationmark.triangle.fill"
        case .notTried: return "circle.dashed"
        case .succeeded: return "speaker.wave.2.fill"
        }
    }

    /// The symbol's tint, same source: the theme accent for
    /// the channel now playing, amber for a failed one,
    /// secondary for one not tried yet.
    private func channelStatusTint(_ attempt: ResolveAttempt, isCurrent: Bool) -> Color {
        if isCurrent { return player.themeAccent }
        switch attempt.outcome {
        case .failed: return player.themeAmber
        case .notTried: return .secondary
        case .succeeded: return player.themeAccent
        }
    }

    private func channelStatusText(_ attempt: ResolveAttempt) -> String {
        switch attempt.outcome {
        case .succeeded(let format):
            // `L.string` takes no format arguments, so the format
            // label is appended plainly.
            if let format, !format.isEmpty {
                return "\(L.string("nowplaying.channels.playable")) · \(format)"
            }
            return L.string("nowplaying.channels.playable")
        case .failed(let error):
            return L.sourceErrorText(error)
        case .notTried:
            return L.string("nowplaying.channels.notTried")
        }
    }
}


/// The title, scrubber and buttons beside the lyrics, faded while the lines are left alone (#8165,
/// Yingxia `MusicChromeFade`, `MusicNowPlayingScreen.swift:1096-1100`): they keep their places, so the
/// lines don't jump, and take no touches while hidden.
private struct AlohaChromeFade: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        content.opacity(hidden ? 0 : 1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
    }
}

extension NowPlayingView {
    /// "晴天 (伴奏) · 叶惠美 · 4:29" (Yingxia `MusicRadioViews.swift:90-94`).
    static func instrumentalLabel(_ version: PlaylistTrack) -> String {
        [version.title, version.album, version.durationSeconds.map { String(format: "%d:%02d", Int($0) / 60, Int($0) % 60) }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
