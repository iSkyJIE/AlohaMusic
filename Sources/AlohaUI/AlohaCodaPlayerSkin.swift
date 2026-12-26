// MARK: - Coda player skin (Jack 2026-12-13)
//
// Jack 2026-12-25: entry/first frame redone against
// Coda source. Coda mounts every surface at once —
// touch shield, fluid backdrop, layout
// (NowPlayingView.swift:85-102), artwork/lyrics/
// motion tasks (:133-150) — with no loading gate
// anywhere, and a settled Aloha open does the same.
// A loading open is the one stated exception, kept
// on device evidence, not preference: plain
// presentation + static shell did not crash (606),
// plain + full skin crashed instantly (608), so the
// full skin's first-frame live mounts during the
// load are the isolated suspect set. batchGW then
// kept the full layout and deferred only the live
// sub-mounts (mountReady) — Jack's eleventh report
// (610) crashed instantly again, so the full layout
// body itself is inside the suspect set and no
// further first-frame mount is guessed at. A
// loading open therefore mounts only the proven
// static shell (batchGO's gate, 606) until settle,
// redrawn opaque in Coda's own metrics: palette
// fallback gradient backdrop (NowPlayingView.swift:
// 201-217), artwork, title/artist, transport. The
// translucent invented shell Jack rejected in 606
// is gone; the full skin replaces the shell once
// the load settles, as it did in 606 without
// crashing. Settled opens never see the shell.
//
// Port of Coda's iOS Now Playing page (Wow-CaiCai/Coda 0.1.7,
// Sources/Coda/Features/Player/NowPlayingView.swift) as a fifth
// player style, selectable in the player's "…" menu beside
// standard / glass / studio / turntable. Sizes and layout follow
// the source, in Coda's white-on-dark: transport / panel /
// seek / volume / favorite are white (active transport glyph
// white over white 0.14, panel selected white, seek fill
// white, volume row white 0.6); the fluid backdrop's fallback
// gradient is the artwork palette (ArtworkPalette.swift).
//
// Source map:
// - Portrait when width < 600 or taller than wide
//   (NowPlayingView.swift:350-356 `usesPortraitLayout`).
// - Portrait insets: narrow 24, wide min(72, 6% width), content
//   capped 960; phone controls width min(available-16, 420);
//   top 34 phone / 64 pad, bottom 8 (:431-436, :564-565, :688-691).
// - Header: 72pt artwork radius 12, spacing 12, title
//   .title3 semibold, artist .title3 white 0.62, spacing 2,
//   favorite 22pt in 44, more .title3 semibold in 40/44
//   (:358-379, :1479-1577, NowPlayingPortraitArtwork.swift:8-43).
// - Large artwork page: cover = min(width, height - controls
//   - metadata 56 - 32), metadata padding top 20 bottom 12,
//   paused inset to 0.74 scale, shadow black .34/.18 r26/14
//   y15/8 (:594-636, NowPlayingPortraitArtwork.swift:45-48).
// - Controls metrics: scale clamp(width/356, .95, 1.15);
//   progress 52, gap 24, transport 82, gap 36, volume 32,
//   utility gap 4, utility 50, track 7*scale, total 280
//   (:281-294). Layers offset 180/165/148/128, show delays
//   0.025/0.05/0.075/0.10 top-to-bottom, hide reversed
//   0.075/0.05/0.025/0, collapsed opacity 0 (:296-335,
//   :714-723); controls auto-hide after 3s over lyrics while
//   playing, tap blank space toggles even paused (:394-429,
//   :693-771), interaction in the controls holds them.
// - Scrubber: NowPlayingScrubber (:1890-2061) + PlayerSlider /
//   rail (DesignSystem/Components.swift:252-402): VStack
//   spacing 5, slider row 24, capsule white fill / white 0.25
//   track at 7*scale, drag thumb 13 white with shadow,
//   absolute-position drag with cancel handling, footnote
//   monospacedDigit white 0.55 labels, remaining with U+2212,
//   quality badge spatial-tap fallback in the named row space
//   (:1935-1967, NowPlayingQualityControl.swift:57-64,84-122).
// - Volume row (:1194-1212): speaker.fill 13, slider track
//   7*scale white, dynamic speaker.slash/wave.1/2/3.fill 15
//   in width 22 (PlayerBar.swift:848-868), row white 0.6,
//   height 32*scale, spacing 12, over Aloha's hidden
//   MPVolumeView plumbing (IOSSystemVolumeSlider.swift).
// - Transport press style scale 0.9 + white 0.1 circle
//   min(w,h,size+16) scale 0.94, easeOut 0.1/0.24, Reduce
//   Motion gated; symbol replace speed 1.6 easeInOut 0.22;
//   active background easeInOut 0.2 (ButtonStyles.swift:
//   324-341,378-396; PlayerBar.swift:1043-1105). Panel
//   buttons pressable scale 0.9 dim 0.7 (ButtonStyles.swift:
//   62-179,241-249).
// - Transport: five equal columns; shuffle/repeat 17, prev/next
//   28, play/pause 40, glyph scale min(1, width/280); active
//   rounded-8 white 0.14 behind size+16 x size+12
//   (PlayerBar.swift:978-1107).
// - Utility bar: device (AirPlay) left, panel buttons right,
//   spacing 8; button glyph 20 medium in 44, selected white /
//   unselected white 0.65, selected bg white 0.16 radius 10
//   inset 3 (:773-832, :1121-1148). Spacing tokens small 8 /
//   control 12 / component 16 (DesignSystem/Theme.swift:47-63).
// - Landscape idiom split (:338-348): phone ->
//   phoneRegularLayout (:916-976), pad -> iPadRegularLayout +
//   playbackControlColumn (:875-913, :1150-1192). Phone:
//   handle 60, halfWidth (w-60)/2, top 29, content h-37,
//   preferred inset 20 (dynamic), cover min(playerWidth,
//   content-rowHeight), metadata row centred on the utility
//   bar (rowBottomInset max(-8, (utility-metadata)/2)),
//   controls min(right, 420) floating at the right column's
//   bottom, scale clamp(content*0.62/280, .72, 1), annotation
//   overlay bottom-trailing, auto-hide as portrait. Pad:
//   NowPlayingSplitGeometry/Plan (handle 44, top 45, content
//   h-53, inset preferred min(72, max(24, 5%w)) shrinkable,
//   cover/scale solved base 420 scale clamp .9-1.2); left
//   cover -> gap 32*gapScale -> metadata 17/15*metadataScale
//   -> scrubber 52*scale -> transport 64*scale (glyph max
//   plan scale) -> volume 32*scale -> spacer min 16 ->
//   footer 44 (device left, panel buttons right, width =
//   cover), controls always visible; right panel flush +
//   footer 44 right-aligned annotation buttons, column
//   spacing 8. Landscape artwork: corner
//   min(18, max(6, size*18/340)), shadow black .45 r36 y18,
//   paused scale .95 bouncy, swipe prev/next, tap opens the
//   album via player.onViewAlbum when set (else no-op
//   landscape; portrait large artwork keeps the lyrics
//   toggle then, and also swipes). Landscape metadata:
//   phone headline/subheadline spacing 4, pad scaled as
//   above; portrait title3 stays. The landscape lyrics
//   button only switches panel, never the persisted
//   showsLyrics. Translation annotation button only when
//   the lyrics carry a translation (romaji: no Aloha data,
//   omitted); it toggles Coda's settings.showLyricsTranslation.
// - No-lyrics empty state: quote.bubble 32 light + 暂无歌词
//   subheadline, white 0.5, spacing 12 (:862-872) — Aloha's
//   localized string instead of the literal.
//
// - Fluid Metal backdrop: NowPlayingFluidBackground.swift
//   (motion model, shader, preparation, texture cache, frame
//   producer, native view) ported below; bands/onsets fed
//   from the song's audio tap (AlohaFluidSpectrum in
//   MusicAudioTap.swift, Coda AudioSpectrum.swift), resting
//   at zero on untappable HLS, which the shader defines as
//   the original artwork flow.
// - Comments panel: SongCommentsColumn.swift + store/model
//   (SongCommentsStore.swift, SongComment.swift,
//   SongCommentSources.swift) over the plugin
//   `coda.comments@1` capability
//   (ScriptPlatform+Capabilities.swift:378-419); utility order
//   comments / queue / lyrics (NowPlayingView.swift:773-832).
// - Page motion: PortraitPageMotion (:8-33), artwork offset
//   -300 / header offset 40 / panel scale 0.90 (:449-496),
//   panel crossfade easeInOut 0.24 (:834-860); non-lyrics
//   panels keep only the utility bar (:497-508, :1006-1017).
//   One shared artwork overlay travels between the large page
//   frame and the 72pt header at top-leading (Jack 2026-12-13:
//   cover shrinks to top-left, lyrics expand from bottom-
//   right), smooth 0.30, paused inset 0.74 when expanded and
//   not playing, bounce on play (portraitSharedArtwork
//   :638-658 + NowPlayingPortraitArtwork.swift); lyrics
//   entrance is delayed 0.07 prepared / 0.35 otherwise, task
//   keyed by artwork + track + prepared, and reverses an
//   unfinished (<0.18s) exit immediately (:442-444,
//   :543-592). Panel scale anchors centre (:492-496); the
//   annotation buttons overlay the panel bottom-trailing
//   (:473-486); portrait artwork tap opens the album only,
//   never swipes/toggles (:660-682); blank lyric space alone
//   toggles the controls (AppleMusicLyricsColumn.swift
//   :178-188); panel crossfade only when neither artwork nor
//   just-was-artwork (:456-462); metadata height is
//   ScaledMetric 56 (:54);
//   measured controls height (initial 320) pads the panel
//   (:67, :396-398, :472, :510-515). No close chevron:
//   Coda's own handle only, system drag indicator hidden,
//   preferredColorScheme nil on iPad / dark on phone, keyboard
//   safe area ignored at the bottom (:120-132,
//   NowPlayingPresentation.swift:84-114).
// - Pull-down dismiss: the host's system zoom presentation
//   owns it (NowPlayingPresentation.swift:117-122, metrics
//   :8-12: dismiss past 110pt, or predicted past 190pt);
//   the skin carries no drag of its own (layering one over
//   the zoom deformed the page, Jack 2026-12-14).
// - Utility device button: PlaybackDeviceButton.swift
//   CurrentPlaybackDeviceButton (icon + name following the
//   audio route, route picker over the whole label). Built-in
//   output names the device: iPhone Duo only for built-in
//   output on Duo hardware (detected from live window/scene
//   geometry, never hardcoded; folded-phone glyph drawn
//   locally - portrait outline with
//   the home line, per Jack's screenshot; no SF name is
//   known for it), other iPhones the iphone slab glyph +
//   "iPhone", iPad the ipad glyph + "iPad" (UIDevice model);
//   external outputs keep Coda's symbol mapping (:88-114)
//   and never show the Duo glyph/name. Initial state reads
//   the actual route, not a hardcoded local default.
//   The private MPMediaControls picker is not ported (Coda
//   notes it is not App Store safe); the public
//   AVRoutePickerView covers the label instead.
//
// - Favorite star + add-to-playlist panel (PlayerBar.swift:
//   733-825, NowPlayingAddToPlaylistColumn.swift): Coda's
//   per-platform sections, cross-platform matching and
//   platform creation over the plugins' library@1 /
//   mutations@1, with Aloha's local playlists / favorites
//   below them; artist links
//   (NowPlayingTrackDestinationLinks.swift) through
//   player.onViewArtist; queue panel
//   (IOSPlaybackQueueView.swift, no PlaybackHandoffList —
//   Aloha has no handoff); portraitPageBehindArtwork
//   (NowPlayingView.swift:70-73,447,543-570).
//
// Gaps (stated, not invented): no motion cover (0.1.7
// experimental, default off; NowPlayingView.swift:243-251,
// NowPlayingMotionCover.swift — Aloha has no Apple Music
// motion-cover source); no simulator in-app volume gain
// (NowPlayingView.swift:1199-1208 — Aloha exposes no
// player.volume, so the native MPVolumeView stands); no
// offline / metered-download alerts on the player
// (NowPlayingView.swift:128-132 — no Aloha data source in
// this skin); landscape cover arrival has no easeIn 0.25
// fade (NowPlayingView.swift:1313-1335 — host cached
// SavedCoverImage instead of the loaded artwork image);
// the "…" menu's tint / dark scheme / immersiveMoreMenu id
// (NowPlayingView.swift:1633-1643) live in
// NowPlayingMoreMenu (NowPlayingView.swift, Aloha tree),
// outside this file. LyricsRomaji / LyricsTiming* assets are not in
// Aloha (SF glyphs at the same sizes; romaji button
// omitted with its data); no
// handoff / FM / AutoMix (Aloha has no
// beat-matched hand-over or transition status; its crossfade
// is the sound setting); fluid bands rest on HLS (AVPlayer
// runs no tap there, Coda's deck always has PCM); lyrics use
// Coda's column (AppleMusicLyricsColumn.swift, audited
// against Wow-CaiCai/Coda 0.1.7) with its MeloX cascade,
// scroll tracking and karaoke glyph renderer over Aloha's
// word timings, without romaji / furigana / background
// vocals (Aloha lines carry none of that data);
// no motion cover (Aloha has no motion-cover video source,
// NowPlayingMotionCover.swift); (Coda's LyricsLanguages
// asset copied verbatim, and no initial-focus
// callback, so "prepared" is marked when the track's lyrics
// are present in the panel); scrubber position follows
// Aloha's player tick, not
// Coda's live clock; volume rail is drawn over Aloha's hidden
// MPVolumeView, not Coda's native compact MPVolumeView
// slider; play button spinner follows isResolving only
// (Aloha exposes no buffering flag), error retry is Aloha's
// necessity.

import AVKit
import Combine
import CoreImage
import CoreText
import MediaPlayer
import MetalKit
import NaturalLanguage
import QuartzCore
import SwiftUI
import UIKit
import os

struct CodaPlayerSkinView: View {
    let player: PlayerViewModel
    /// Aloha's local playlists / favorites for the collect
    /// panel, and the settings store for the comments login
    /// sheet. Observed so playlist edits redraw the panel.
    @ObservedObject var viewModel: AlohaViewModel
    /// The shared "…" menu, passed in like the other skins; its
    /// label is Coda's (title3 semibold ellipsis in 40pt).
    let menu: NowPlayingMoreMenu

    init(player: PlayerViewModel, viewModel: AlohaViewModel,
         menu: NowPlayingMoreMenu) {
        self.player = player
        _viewModel = ObservedObject(wrappedValue: viewModel)
        self.menu = menu
        _heavyReady = State(initialValue: !player.loadInFlight)
        _mountReady = State(initialValue: !player.openedWhileLoading)
    }

    private enum Panel { case lyrics, queue, comments, playlist }

    /// Coda remembers the lyrics/artwork choice across launches
    /// (`player.singleColumnLyricsVisible`, default true).
    @AppStorage("player.singleColumnLyricsVisible") private var showsLyrics = true
    /// Coda's translation switch (SettingsManager
    /// `settings.showLyricsTranslation`, default true).
    @AppStorage("settings.showLyricsTranslation") private var showLyricsTranslation = true
    @AppStorage("aloha.motionCoverEnabled") private var motionCoverEnabled = false
    @StateObject private var motionCover = AlohaMotionCoverModel()
    /// Jack 2026-12-22: immersive controls follow the shared
    /// lyrics auto-hide switch + selectable seconds (default 3s,
    /// Coda NowPlayingView.swift:394-429); tap blank space still
    /// toggles (:696-708).
    @AppStorage("aloha.musicLyricsAutoHide") private var lyricsAutoHide = false
    @AppStorage("aloha.musicLyricsAutoHideSeconds") private var lyricsAutoHideSeconds = 3
    @State private var panel: Panel = .lyrics
    /// Panel to return to when the collect panel closes
    /// (Coda keeps `iPadPanel` under `playlistTrack`).
    @State private var panelBeforePlaylist: Panel = .lyrics
    /// Page mounted behind the portrait artwork
    /// (`portraitPageBehindArtwork`, NowPlayingView.swift:72):
    /// the last panel shown, reset to lyrics 0.6s after the
    /// artwork settles (:527-533).
    @State private var portraitPageBehindArtwork: Panel = .lyrics
    @State private var commentsStore: AlohaSongCommentsStore?
    /// Comments login sheet (AlohaAccounts' AlohaLoginSheet).
    @StateObject private var loginSession = AlohaPlatformLoginSession()
    @State private var loginRequest: AlohaCodaLoginRequest?
    /// Toasts over the player cover: the plugin toast host
    /// sits in Settings, under this cover, so the skin renders
    /// the same center itself.
    @ObservedObject private var toasts = AlohaPluginToastCenter.shared
    @State private var artworkImage: UIImage?
    /// Heavy mounts (fluid Metal backdrop, spectrum tap,
    /// motion-cover video) wait for the load to settle when
    /// the skin opens mid-load (Jack 2026-12-25, eighth
    /// loading-open crash). The shell, artwork, lyrics and
    /// controls mount at once exactly as Coda builds them;
    /// only the three mounts that race the item swap
    /// (Metal surface + display link, audio-tap install on
    /// the incoming item, a second AVPlayer for the motion
    /// cover) wait until `loadInFlight` — staged, resolving
    /// AND buffering — has been clear for 0.9s. The earlier
    /// gates keyed on `stagedRun == nil && !isResolving`,
    /// which reads settled through buffering, so they
    /// never engaged at his tap; the corrected gate was
    /// overwritten before it ever built. Settled opens are
    /// unchanged: heavyReady starts true, first frame full.
    @State private var heavyReady: Bool
    @State private var heavyGeneration = 0
    /// Live sub-mounts of the full skin (lyrics column,
    /// MPVolumeView bridge, AVRoutePickerView, controls
    /// touch observer, artwork swipe surface, header menu,
    /// artwork load task) wait for settle on a loading
    /// open only (Jack 2026-12-25, tenth instant crash).
    /// Device evidence: batchGO plain + static shell did
    /// not crash (606, interface invented/translucent);
    /// batchGT plain + full skin crashed instantly again
    /// (608). Plain presentation is therefore not the
    /// culprit — the full skin's first-frame live mounts
    /// during the load are. This keeps the full Coda
    /// layout, metrics and opaque backdrop from the first
    /// frame and defers only those live mounts, drawn in
    /// their exact places, until the load has been clear
    /// 0.9s. Settled opens and track switches with the
    /// skin already open mount everything at once,
    /// unchanged.
    @State private var mountReady: Bool
    /// The loading shell has handed over to the full
    /// skin once (batchGO gate): a later track switch
    /// re-gating heavyReady never brings the shell
    /// back over an open player.
    @State private var loadingShellDone = false
    @State private var controlsCollapsed = false
    /// Lyrics entrance state machine (NowPlayingView.swift:63-65,
    /// :507-555): the panel scales/fades in only once presented.
    @State private var lyricsEntrancePresented = true
    @State private var lyricsEntranceStartedAt: ContinuousClock.Instant?
    @State private var lyricsExitStartedAt: ContinuousClock.Instant?
    /// Measured large-artwork frame for the shared overlay
    /// (PortraitArtworkFrameKey, :495-506).
    @State private var artworkPageFrame: CGRect = .zero
    @State private var controlsGeneration = 0
    /// Measured controls height (NowPlayingView.swift:66,
    /// :351-353); 320 until the first measurement lands.
    @State private var controlsHeight: CGFloat = 272
    /// Touches inside the controls (scrubbing, volume drag,
    /// long press), counted per source so overlapping reports
    /// cannot clear each other (:68, :652-661).
    @State private var controlsInteractionCount = 0
    /// Artwork state before the current update (:69-75).
    @State private var artworkWasShown = false
    /// Track whose lyrics are prepared in the panel (:63).
    @State private var preparedLyricsTrackID: String?
    /// Bumped when the lyrics store publishes, so
    /// `lyricsInterface` re-evaluates (the store is not
    /// observed through the player).
    @State private var lyricsRevision = 0
    @ScaledMetric(relativeTo: .title3) private var metadataHeight: CGFloat = 56
    /// 音源优选 sheet, opened from the quality badge under the
    /// scrubber (NowPlayingQualityControl.open).
    @State private var showsSourcePicker = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.duoCorner) private var duoCorner

    private var accent: Color { player.themeAccent }
    private var showsArtwork: Bool { !showsLyrics && panel == .lyrics }
    /// Coda motionCoverEnabled (NowPlayingView.swift:243-245):
    /// phone only, setting on, Reduce Motion off.
    private var motionCoverActive: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            && motionCoverEnabled && !reduceMotion
    }
    /// Coda showsMotionCover (:249-251): ready + artwork page
    /// + portrait layout. Until first frame, still cover.
    private func showsMotionCover(portraitLayout: Bool) -> Bool {
        motionCover.isReady(for: player.currentTrack)
            && showsArtwork && portraitLayout
    }
    private var lyricsInterface: Bool {
        panel == .lyrics && player.lyricsStore?.lyrics?.lines.isEmpty == false
    }
    private var controlsInteractionActive: Bool { controlsInteractionCount > 0 }

    var body: some View {
        // Coda mounts the full skin on the first frame
        // (NowPlayingView.swift:85-102); a loading open
        // does the same. The invented static shell that
        // briefly replaced it (batchGO) showed a
        // translucent invented layout over the page
        // beneath (Jack 2026-12-25 screenshot) — removed.
        // Crash isolation kept: plain presentation with
        // no zoom while loading (see
        // `PlayerViewModel.openedWhileLoading`), the
        // heavy-mount gate below, and the live-mount gate
        // (`mountReady`). batchGT proved plain + full
        // skin still crashes instantly (608), batchGW
        // proved plain + full layout with live mounts
        // deferred still crashes instantly (610, eleventh
        // report), batchGO proved plain + static shell
        // does not (606) and that the settle swap to the
        // full skin does not either. So a loading open
        // mounts only the shell — opaque, Coda metrics —
        // until settle; no eleventh guess at which
        // first-frame mount traps without a crash log.
        Group {
            if player.openedWhileLoading && !heavyReady && !loadingShellDone {
                loadingShell
            } else {
                fullBody
            }
        }
        .task(id: "mountReady") {
            guard !mountReady else { return }
            while !Task.isCancelled {
                while player.loadInFlight {
                    do { try await Task.sleep(for: .milliseconds(200)) }
                    catch { return }
                }
                do { try await Task.sleep(for: .milliseconds(900)) }
                catch { return }
                if !player.loadInFlight { break }
            }
            guard !Task.isCancelled else { return }
            mountReady = true
        }
        // Buffering has no observable flip
        // (timeControlStatus is not published), so poll
        // the full loadInFlight definition; then hold
        // 0.9s past settle so the presentation and the
        // item swap are both done before the full skin
        // and its heavy mounts land.
        .task(id: heavyGeneration) {
            guard !heavyReady else { return }
            while player.loadInFlight {
                do { try await Task.sleep(for: .milliseconds(200)) }
                catch { return }
            }
            do { try await Task.sleep(for: .milliseconds(900)) }
            catch { return }
            guard !Task.isCancelled, !player.loadInFlight else {
                heavyGeneration += 1
                return
            }
            heavyReady = true
        }
        .onChange(of: player.currentTrack?.videoId) { _ in
            // Switching tracks with the skin open re-gates
            // the heavy mounts for the incoming load, same
            // as a loading open; a settled switch keeps
            // them up.
            if player.loadInFlight, heavyReady {
                heavyReady = false
                heavyGeneration += 1
            }
        }
        .onChange(of: heavyReady) { _, ready in
            if ready { loadingShellDone = true }
            MusicSoundController.shared.setFluidSpectrumWanted(ready && !reduceMotion)
        }
    }

    /// Static shell for a loading open, batchGO's proven
    /// gate (606: no crash) redrawn opaque in Coda's
    /// metrics — the 606 shell's translucent black
    /// gradient showed the page and mini bar beneath
    /// and its layout was invented (Jack 2026-12-25
    /// screenshot). Backdrop is Coda's fallback palette
    /// gradient, fully opaque (NowPlayingView.swift:
    /// 201-217; ArtworkPalette.swift:6-13); artwork,
    /// title .title3 semibold / artist .title3 white
    /// 0.62 spacing 2 (:358-379); transport glyphs
    /// prev/next 28, play 40 (PlayerBar.swift:978-1107).
    /// Nothing else mounts: no lyrics column, volume
    /// bridge, route picker, artwork task, fluid or
    /// motion cover — the full skin's first-frame
    /// mounts, inside the suspect set the eleventh
    /// instant crash (610) left. Tappable at once;
    /// dismissal is the indicator tap (plain cover, no
    /// zoom drag), kept for the session by
    /// `handleTapDismisses`. The full skin replaces
    /// the shell at settle + 0.9s (heavyReady), the
    /// swap 606 already survived on device.
    private var loadingShell: some View {
        ZStack {
            LinearGradient(
                colors: [AlohaReportArtworkColors.fallback.primary,
                         AlohaReportArtworkColors.fallback.secondary],
                startPoint: .zero, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(spacing: 24) {
                Group {
                    if let cover = player.currentCoverURL {
                        CachedCoverImage(url: cover) {
                            $0.resizable().scaledToFill()
                        } placeholder: {
                            Color.white.opacity(0.14)
                        }
                    } else {
                        Color.white.opacity(0.14)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12,
                                            style: .continuous))
                VStack(spacing: 2) {
                    Text(player.currentTrack?.title ?? "")
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    Text(player.currentTrack?.displayArtist ?? "")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
                HStack(spacing: 44) {
                    Button { player.previousTrack() } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 28, weight: .semibold))
                    }
                    if player.isResolving && !player.isPlaying {
                        AlohaLoadingMark(size: 40, color: .white)
                            .frame(width: 44, height: 44)
                    } else {
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying
                                  ? "pause.fill" : "play.fill")
                                .font(.system(size: 40, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                    }
                    Button { player.nextTrack() } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 28, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 460)
        }
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(UIDevice.current.userInterfaceIdiom == .pad ? nil : .dark)
        .presentationDragIndicator(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            Capsule()
                .fill(.white.opacity(0.52))
                .frame(width: 60, height: 5)
                .padding(.top, 8)
                .frame(width: 180, height: 44, alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { player.closeNowPlaying() }
                .accessibilityLabel(L.string("coda.player.dismissIndicator"))
                .accessibilityAction(named: Text(L.string("coda.player.closePlayer"))) {
                    player.closeNowPlaying()
                }
        }
    }

    private var fullBody: some View {
        // Re-evaluate `lyricsInterface` when the lyrics store
        // publishes; it is not observed through the player.
        let _ = lyricsRevision
        return GeometryReader { geo in
            // Coda's portrait rule (NowPlayingView.swift:350-356)
            // reads its GeometryReader, which in Coda's own app
            // spans the window. Aloha's reader sits inside the
            // host safe area: on Duo outer landscape the system
            // sidebar strip shrinks it under 600pt (window
            // 678pt wide), so the rule fell into the portrait
            // layout sideways and the cover collapsed. Decide
            // on the live window width (LiveScene.swift
            // appWindowScene); the layout itself stays inside
            // geo, so controls still clear the sidebar strip.
            // keyWindow.bounds can still report the portrait
            // size on Duo outer landscape (Jack 2026-12-15
            // screenshot: portrait column sideways, cover
            // overlapping controls, empty sides), so a
            // landscape geo decides on the window's long edge.
            let windowSize = UIApplication.shared.appWindowScene?
                .keyWindow?.bounds.size ?? geo.size
            let windowWidth = geo.size.width > geo.size.height
                ? max(windowSize.width, windowSize.height)
                : windowSize.width
            let decisionWidth = max(geo.size.width, windowWidth)
            let portraitLayout = decisionWidth < 600
                || geo.size.height > decisionWidth
            // Every landscape window uses the split layout
            // (Coda iPadRegularLayout, NowPlayingView.swift:
            // 875-913): cover, song row and playback controls
            // in the left column, lyrics panel on the right.
            // Jack 2026-12-18 directed this for outer, inner
            // and split-screen landscape alike, superseding
            // Coda's phone-landscape form (controls floating
            // over the right-hand lyrics, :913-976). Portrait
            // is unchanged. Short landscape heights take the
            // compact column plan below.
            let splitLayout = !portraitLayout
            controlsAutoHide(
                ZStack {
                    // Inert-space hit target under everything, so
                    // blank taps cannot reach the browsing page
                    // underneath (NowPlayingView.swift:89-91,
                    // NowPlayingTouchShield.swift:8-19).
                    AlohaCodaTouchShield()
                        .ignoresSafeArea()
                    // Coda backdrop sits in the ZStack between
                    // shield and layout (NowPlayingView.swift:
                    // 89-102), not in .background.
                    backdrop(portraitLayout: portraitLayout)
                    // Backdrop bleeds past the safe area to the
                    // full Duo window (Jack 2026-12-14: right/
                    // bottom strips uncovered); controls stay
                    // inside geo (safe area). Coda backdrop
                    // ignoresSafeArea (NowPlayingView.swift:89,921)
                    // but our container clip below cropped it.
                    if portraitLayout {
                        // Jack 2026-12-24 correction: the
                        // controls are deliberately adapted
                        // to fill the Duo window — narrow
                        // portrait takes the full geo width
                        // (DuoCameraFill), not Coda's
                        // safe-area width. batchBW shrank it
                        // to the safe area; that is reverted.
                        // The controls shrink downward in
                        // portrait() — row heights and gaps
                        // together — restoring the cover.
                        // Wide portrait keeps Jack
                        // 2026-12-21: expands right into
                        // the side strip, 16pt clear of
                        // the status column.
                        let reclaim = geo.size.width >= 600
                            ? max(0, geo.safeAreaInsets.trailing - 16) : 0
                        portrait(size: CGSize(
                            width: geo.size.width + reclaim,
                            height: geo.size.height))
                            .offset(x: reclaim / 2)
                    } else {
                        iPadRegularLayout(size: geo.size)
                    }
                    if mountReady, let store = player.lyricsStore {
                        Color.clear.frame(width: 0, height: 0)
                            .onReceive(store.objectWillChange.receive(on: RunLoop.main)) { _ in
                                lyricsRevision &+= 1
                            }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                // Dismiss indicator at Coda's own position
                // (NowPlayingPresentation.swift:8-12 metrics,
                // :95-107 placement, :124-131 capsule): phone
                // 60x5 white 0.52, 8pt from the top, centred in
                // a 180-wide hit area 44 high portrait / 82
                // landscape; iPad 44x5 white 0.38, 1pt inside a
                // full-width 44-high area offset by the split
                // geometry. Not the Yingxia 36x5 grabber the
                // other skins carry. No close chevron: Coda
                // dismisses by drag/handle only.
                .overlay(alignment: .top) { dismissIndicator(size: geo.size) }
                .overlay(alignment: .top) {
                    // Coda surfaces playback failure as a top
                    // toast (PlayerService.swift:961,978,1035
                    // ToastCenter.show; ToastView
                    // MainWindow.swift:1192-1205, ToastOverlay
                    // :1210-1228 hosted by the now-playing page
                    // itself). Aloha's failure lives in
                    // player.errorKey — the same copy the
                    // standard player's status row shows
                    // (NowPlayingView NowPlayingStatusRow) — so
                    // it rides this same capsule, stacked under
                    // any plugin toast (PlayerChromeTopOverlay
                    // VStack spacing 8, IOSMainWindow.swift:
                    // 1567-1585), and stays while the error
                    // stands instead of auto-dismissing.
                    // Playback error no longer rides the top
                    // capsule: Jack 2026-12-20 placed it on
                    // the line under the 音源优选 badge
                    // (errorLine below). Plugin toasts stay.
                    VStack(spacing: 8) {
                        if let toast = toasts.current {
                            topCapsule(toast.message)
                        }
                    }
                    .padding(.top, 48)
                    .allowsHitTesting(false)
                }
                .animation(.spring(duration: 0.35), value: toasts.current)
                .animation(.spring(duration: 0.35), value: player.errorKey),
                showsArtwork: portraitLayout && showsArtwork,
                autoHide: !splitLayout && lyricsAutoHide)
            // Coda: system zoom presentation owns pull-down
            // dismiss (IOSMainWindow.swift:925-938 zoom,
            // NowPlayingPresentation.swift:117-122). No custom
            // drag/scale/clip: layering ours over the system
            // zoom deformed the page into a double layer
            // (Jack 2026-12-14 screenshots).
        }
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        // The iPad player is an overlay; a preferredColorScheme
        // would escape to the app window (NowPlayingView.swift:
        // 118-128).
        .preferredColorScheme(UIDevice.current.userInterfaceIdiom == .pad ? nil : .dark)
        .presentationDragIndicator(.hidden)
        // Panels with text fields avoid the keyboard themselves;
        // a leftover keyboard inset must not lift the page
        // (NowPlayingPresentation.swift:112-114).
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // Coda NowPlayingView.swift:85-109: the
        // GeometryReader respects the safe area (only
        // the touch shield/backdrop ignore it), so
        // controls never exceed the Duo safe area.
        // Whole-page ignoresSafeArea pushed content
        // past it (Jack 2026-12-13); backdrop alone
        // bleeds full-window below.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: player.currentCoverURL) { _ in
            // No stale cover on a track change; the backdrop
            // task reloads for the new URL.
            artworkImage = nil
        }
        .task(id: "\(motionCoverActive)|\(player.currentTrack?.videoId ?? "")|\(player.nowPlayingPresented)|\(heavyReady)") {
            // Coda MotionCoverRequest task (NowPlayingView.swift:
            // 140-146): browsing never triggers a lookup.
            guard player.nowPlayingPresented, heavyReady else { return }
            await motionCover.load(motionCoverActive ? player.currentTrack : nil)
        }
        // 音源优选 sheet for the quality badge, shared by the
        // floating controls and the iPad split column.
        .sheet(isPresented: $showsSourcePicker) {
            AlohaSourcePickerSheet(player: player)
        }
        .onChange(of: player.currentTrack?.videoId) { _ in
            // PlaybackSourcePicker dismisses when the song moves on.
            showsSourcePicker = false
        }
        .onChange(of: currentTrackKey) { _ in
            // Comments follow the song while their panel is open:
            // rebuild the store for the new track (Coda keys the
            // column by track id, NowPlayingView.swift:792-797).
            if panel == .comments { rebuildCommentsStore() }
            if player.currentTrack == nil, panel == .playlist {
                panel = panelBeforePlaylist
            }
        }
        .sheet(item: $loginRequest, onDismiss: { loginSession.end() }) { request in
            AlohaLoginSheet(settingsStore: viewModel.settingsStore,
                            initialSource: request.source,
                            addsAccount: true, session: loginSession)
        }
        // LyricBlurGate (AppleMusicLyricsColumn.swift:755-803):
        // rows render sharp while the player zooms in and while
        // the app is inactive (switcher scaling).
        .onAppear { AlohaLyricBlurGate.shared.beginTransition() }
        // The settle gate task and its onChanges live on
        // the body wrapper, so they also run while only
        // the loading shell is mounted.
        .onDisappear { AlohaLyricBlurGate.shared.beginTransition() }
        .onChange(of: scenePhase) { phase in
            AlohaLyricBlurGate.shared.setInactive(phase != .active)
        }
        .onChange(of: loginSession.isFinished) { finished in
            if finished {
                loginRequest = nil
                if let commentsStore {
                    Task { await commentsStore.reload() }
                }
            }
        }
    }


    /// Coda's ToastView capsule (MainWindow.swift:1192-1205).
    private func topCapsule(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            .frame(maxWidth: 460)
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// Playback error on the line under the 音源优选 badge
    /// (Jack 2026-12-20), centred in the existing gap below
    /// the scrubber so appearing/clearing never shifts the
    /// controls. Inline like the standard player's status
    /// row (NowPlayingStatusRow: caption semibold in
    /// themeAmber, no background) — Jack 2026-12-20: not a
    /// floating capsule. Stays while the error stands.
    @ViewBuilder
    private var errorLine: some View {
        if let errorKey = player.errorKey {
            Text(L.string(errorKey))
                .font(.caption.weight(.semibold))
                .foregroundStyle(player.themeAmber)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    private var currentTrackKey: String? {
        player.currentTrack.map { AlohaSongCommentsStore.key(for: $0) }
    }

    private func rebuildCommentsStore() {
        guard let track = player.currentTrack else {
            commentsStore = nil
            return
        }
        if commentsStore?.trackKey != AlohaSongCommentsStore.key(for: track) {
            commentsStore = AlohaSongCommentsStore(track: track)
        }
    }

    /// Favorite opens the collect panel straight from wherever
    /// it was tapped — artwork included, never via the lyrics
    /// (NowPlayingView.swift:398-399); closing returns to the
    /// panel (or artwork) it came from.
    private func openPlaylistPanel() {
        if panel != .playlist { panelBeforePlaylist = panel }
        panel = .playlist
        registerActivity()
    }

    /// Login sheet for the comments platform when it is an
    /// enabled source, else the first enabled source (the
    /// sheet shows its no-plugin state when there are none).
    private func openCommentsLogin(_ store: AlohaSongCommentsStore) {
        let enabled = AlohaPluginManager.shared.enabledSources.map(\.source.id)
        let source = store.provider?.provider
        loginRequest = AlohaCodaLoginRequest(
            source: source.flatMap { enabled.contains($0) ? $0 : nil }
                ?? enabled.first ?? source ?? "")
    }

    private func closePlaylistPanel() {
        panel = panelBeforePlaylist
        registerActivity()
    }

    /// The playback controls float over the lyrics and fade out
    /// after 3s of inactivity while playing; shared by portrait
    /// and phone landscape (portraitControlsAutoHide,
    /// NowPlayingView.swift:394-429; phoneRegularLayout
    /// returns it at :975). The iPad split layout mounts no
    /// such wrapper (iPadRegularLayout, :875-913;
    /// playbackControlColumn, :1150-1192): its controls are
    /// always visible and a
    /// collapse remembered from portrait stays remembered, so
    /// with `autoHide` off every activity handler below is
    /// inert and only the height measurement runs.
    private func controlsAutoHide<Content: View>(_ content: Content,
                                                 showsArtwork: Bool,
                                                 autoHide: Bool) -> some View {
        content
            .onPreferenceChange(AlohaCodaControlsHeightKey.self) { height in
                if height > 0 { controlsHeight = height }
            }
            // Rotation swaps the layout subtree; keep the
            // remembered collapse state and only restart the
            // idle timer. Artwork mode always shows them.
            .onAppear {
                guard autoHide else { return }
                if showsArtwork { registerActivity() } else { restartIdleTimer() }
                if lyricsInterface { preparedLyricsTrackID = player.currentTrack?.videoId }
            }
            .onChange(of: player.nowPlayingPresented) { shown in
                if autoHide, shown { registerActivity() }
            }
            .onChange(of: panel) { _ in if autoHide { registerActivity() } }
            .onChange(of: lyricsInterface) { usesLyrics in
                guard autoHide else { return }
                if usesLyrics { preparedLyricsTrackID = player.currentTrack?.videoId }
                // A track change clears lyrics while the next
                // ones load; keep collapsed controls hidden
                // then. Reveal only for a song without lyrics.
                if usesLyrics || player.lyricsStore?.lyrics == nil {
                    restartIdleTimer()
                } else {
                    registerActivity()
                }
            }
            .onChange(of: player.currentTrack?.videoId) { _ in
                if autoHide { restartIdleTimer() }
            }
            .onChange(of: player.isPlaying) { _ in
                if autoHide { registerActivity() }
            }
            .onChange(of: voiceOver) { _ in
                if autoHide { registerActivity() }
            }
            .onChange(of: lyricsAutoHide) { _ in registerActivity() }
            .onChange(of: lyricsAutoHideSeconds) { _ in registerActivity() }
            .task(id: controlsGeneration) {
                guard autoHide, !showsArtwork, player.isPlaying, lyricsInterface,
                      !controlsCollapsed, !voiceOver,
                      !controlsInteractionActive else { return }
                do { try await Task.sleep(for: .seconds(min(60, max(1, lyricsAutoHideSeconds)))) } catch { return }
                guard !Task.isCancelled, autoHide, lyricsInterface, player.isPlaying,
                      !controlsCollapsed, !voiceOver,
                      !controlsInteractionActive else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
                    controlsCollapsed = true
                }
            }
    }

    private func dismissIndicator(size: CGSize) -> some View {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        return Capsule()
            .fill(.white.opacity(isPad ? 0.38 : 0.52))
            .frame(width: isPad ? 44 : 60, height: 5)
            .padding(.top, isPad ? 1 : 8)
            .accessibilityIdentifier("nowPlayingDismissIndicator")
            .frame(width: isPad ? size.width : 180,
                   height: isPad || size.height > size.width ? 44 : 82,
                   alignment: .top)
            .contentShape(Rectangle())
            .padding(.top, isPad
                ? (size.height > size.width
                    ? min(32, max(24, size.height * 0.04)) : 8) - 1
                : 0)
            // Coda: tap-to-dismiss only before iOS 18, where
            // the cover has no system drag (handleTapDismisses,
            // NowPlayingPresentation.swift:117-122).
            .simultaneousGesture(
                TapGesture().onEnded { player.closeNowPlaying() },
                including: handleTapDismisses ? .all : .none
            )
            .accessibilityLabel(L.string("coda.player.dismissIndicator"))
            .accessibilityAction(named: Text(L.string("coda.player.closePlayer"))) {
                player.closeNowPlaying()
            }
    }

    private var handleTapDismisses: Bool {
        // A loading open presented plainly (no zoom), so
        // it has no system drag to dismiss by; the
        // indicator tap is that session's way out.
        if player.openedWhileLoading { return true }
        if #available(iOS 18.0, *) { return false }
        return true
    }

    // MARK: Backdrop (Coda fluid Metal field)

    private func backdrop(portraitLayout: Bool) -> some View {
        // Fallback gradient is the artwork palette, fallback
        // colours without artwork (NowPlayingView.swift:
        // 201-217,257-275; ArtworkPalette.swift:6-13) — not
        // the theme accent.
        let colors = artworkImage.map {
            AlohaReportArtworkPalette.extract(
                from: $0, cacheKey: player.currentCoverURL?.absoluteString ?? "")
        } ?? .fallback
        let immersive = heavyReady && showsMotionCover(portraitLayout: portraitLayout)
        // The flowing background rests while the motion cover
        // hides it (Coda backdrop :211-232). While a loading
        // open settles, the backdrop is the artwork-palette
        // gradient alone — no Metal surface, no display
        // link, no motion-cover player racing the item swap.
        if !heavyReady {
            return AnyView(
                LinearGradient(colors: [colors.primary, colors.secondary],
                               startPoint: .zero, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                    .task(id: "\(mountReady)|\(player.currentCoverURL?.absoluteString ?? "")") {
                        guard mountReady else { return }
                        await loadArtwork()
                    })
        }
        return AnyView(AlohaFluidBackground(artwork: artworkImage,
                                     artworkKey: player.currentCoverURL?.absoluteString,
                                     colors: colors,
                                     playing: player.isPlaying && !immersive)
            .overlay {
                if let cover = motionCover.cover, portraitLayout {
                    // Mounted but paused behind the lyrics, so
                    // returning to artwork shows a frame at once.
                    AlohaNowPlayingMotionCover(
                        cover: cover,
                        playing: immersive && player.isPlaying
                            && player.nowPlayingPresented,
                        onReady: { motionCover.markReady(cover) })
                        .opacity(immersive ? 1 : 0)
                        .animation(.easeInOut(duration: 0.45), value: immersive)
                        .id(cover.url)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.45), value: motionCover.cover)
            // Coda backdrop follows the app appearance, not
            // the player's forced dark chrome
            // (NowPlayingView.swift:216-218
            // backgroundColorScheme, IOSMainWindow.swift:
            // 826-828 resolvedColorScheme): light appearance
            // keeps the bright grading (darkness 0), dark
            // appearance the dark grading. Aloha resolves
            // the same way as Studio (StudioAppearance).
            .environment(\.colorScheme,
                         StudioAppearance.resolved(settings: player.themeSettings))
            .ignoresSafeArea()
            .task(id: "\(mountReady)|\(player.currentCoverURL?.absoluteString ?? "")") {
                        guard mountReady else { return }
                await loadArtwork()
            }
            // Music-reactive bands only while this skin is on
            // screen (Coda sampling gate, PlayerService.swift:
            // 1223-1225); Reduce Motion keeps the tap off.
            // On a loading open the tap waits with the
            // other heavy mounts (heavyReady, above).
            .onAppear {
                MusicSoundController.shared.setFluidSpectrumWanted(heavyReady && !reduceMotion)
            }
            .onDisappear {
                MusicSoundController.shared.setFluidSpectrumWanted(false)
            }
            .onChange(of: reduceMotion) { _, reduced in
                MusicSoundController.shared.setFluidSpectrumWanted(heavyReady && !reduced)
            })
    }

    private func loadArtwork() async {
        // Clear first: no stale cover while the new one loads
        // (NowPlayingView.swift:212-224 loadArtwork).
        artworkImage = nil
        let remote = player.currentCoverURL
        let local = player.currentLocalCoverURL
        let image = await Task.detached(priority: .utility) { () -> UIImage? in
            if let local, let data = try? Data(contentsOf: local),
               let image = CoverDecode.image(from: data) { return image }
            guard let remote else { return nil }
            if MusicOwnArtwork.handles(remote) {
                guard let data = await MusicOwnArtwork.data(for: remote) else { return nil }
                return CoverDecode.image(from: data)
            }
            guard let (data, _) = try? await URLSession.shared.data(from: remote) else { return nil }
            return CoverDecode.image(from: data)
        }.value
        guard !Task.isCancelled, player.currentCoverURL == remote else { return }
        artworkImage = image
    }

    // MARK: Portrait

    private func portrait(size: CGSize) -> some View {
        let isNarrow = size.width < 600
        // Coda inset (NowPlayingView.swift:433): narrow 24,
        // wide min(72, width * 0.06). Duo inner portrait
        // (phone idiom, wide) keeps Jack 2026-12-21 fill:
        // min(32, width * 0.04).
        let inset: CGFloat = isNarrow ? 24
            : UIDevice.current.userInterfaceIdiom == .pad
                ? min(72, size.width * 0.06)
                : min(32, size.width * 0.04)
        let width = max(0, min(size.width - inset * 2, 960))
        // Coda portraitControlsWidth (NowPlayingView.swift:
        // 688-691): phone controls are min(width - 16, 420),
        // header/panel share that width (:436,494); iPad
        // takes the full width. Duo inner portrait is
        // phone-idiom but wide — Jack 2026-12-21: it fills
        // the width, no 420 cap leaving the right empty —
        // so the Coda cap applies only in the narrow form.
        let controlsWidth = isNarrow
            ? max(0, min(width - 16, 420)) : width
        // Jack 2026-12-24: the control spacing is too
        // large — shrink the spacing and the height,
        // downward. Gaps are the tightened 8/12/2 in
        // Metrics below, and the whole metric set (row
        // heights and gaps together) scales by 0.92,
        // anchored at the bottom of the ZStack below,
        // so the progress row drops ~69pt from the
        // full-height Coda metrics at outer fill width
        // and the cover regains that height. The Duo
        // fill width above is deliberate and stays;
        // narrowing to Coda's safe-area width (batchBW)
        // stays reverted. Duo forms
        // only (outer 466x678 range or inner short side
        // over 520, phone idiom — same test as
        // DuoCameraFill.isDuo in NowPlayingView.swift);
        // straight iPhone and iPad keep the unshrunk set.
        let shortSide = min(size.width, size.height)
        let longSide = max(size.width, size.height)
        let isDuoPortrait = UIDevice.current.userInterfaceIdiom == .phone
            && (((430...500).contains(shortSide)
                    && (600...730).contains(longSide))
                || shortSide > 520)
        let metrics = Metrics(scale: Metrics(width: controlsWidth).scale
            * (isDuoPortrait ? 0.92 : 1))
        let lyricsVisible = !showsArtwork && lyricsEntrancePresented
        // The page behind the artwork stays mounted during the
        // switch, then resets to lyrics (see the task below).
        let displayedPage = showsArtwork ? portraitPageBehindArtwork : panel
        let trackID = player.currentTrack?.videoId
        // Prepared once the track's lyrics are in the panel;
        // no lyrics / still loading counts as prepared
        // (NowPlayingView.swift:399-401).
        let lyricsPrepared = panel != .lyrics
            || player.lyricsStore?.lyrics?.lines.isEmpty != false
            || preparedLyricsTrackID == trackID
        return ZStack(alignment: .bottom) {
            VStack(spacing: isNarrow ? 8 : 16) {
                header(width: controlsWidth, artworkSize: 72)
                    .offset(y: showsArtwork && !reduceMotion ? 40 : 0)
                    .opacity(showsArtwork ? 0 : 1)
                    .animation(CodaPageMotion.header(presented: !showsArtwork, reduced: reduceMotion),
                               value: showsArtwork)
                // Pages crossfade only while the panel is on
                // screen; a page chosen from the artwork is in
                // place before the panel appears (:412-415).
                panelContent(page: displayedPage,
                             animated: !showsArtwork && !artworkWasShown,
                             lyricsPresented: !showsArtwork,
                             onLyricsControlsVisibilityChange: setControlsVisible)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, lyricsInterface ? 0 : controlsHeight)
                    // Annotation buttons over the panel's
                    // bottom-trailing corner, riding above the
                    // floating controls and collapsing with them
                    // (NowPlayingView.swift:440-453).
                    .overlay(alignment: .bottomTrailing) {
                        // Jack 2026-12-23: only while lyrics
                        // are open, not over the artwork.
                        if panel == .lyrics && !showsArtwork {
                            annotationButtons(vertical: true)
                                .offset(y: controlsCollapsed ? 64 : -controlsHeight)
                                .scaleEffect(controlsCollapsed ? 0.82 : 1)
                                .opacity(controlsCollapsed ? 0 : 1)
                                .allowsHitTesting(!controlsCollapsed)
                                .accessibilityHidden(controlsCollapsed)
                                .animation(reduceMotion ? nil
                                           : .smooth(duration: 0.24)
                                               .delay(controlsCollapsed ? 0.10 : 0),
                                           value: controlsCollapsed)
                        }
                    }
                    .layoutPriority(-1)
                    .scaleEffect(!lyricsVisible && !reduceMotion ? 0.90 : 1)
                    .animation(CodaPageMotion.lyricsSpatial(reduced: reduceMotion), value: lyricsVisible)
                    .opacity(lyricsVisible ? 1 : 0)
                    .animation(CodaPageMotion.opacity(reduced: reduceMotion), value: lyricsVisible)
                    .allowsHitTesting(!showsArtwork)
            }
            .frame(width: controlsWidth)
            .allowsHitTesting(!showsArtwork)
            .accessibilityHidden(showsArtwork)

            artworkPage(width: width, controlsWidth: controlsWidth, metrics: metrics)
                .offset(y: showsArtwork || reduceMotion ? 0 : -300)
                .opacity(showsArtwork ? 1 : 0)
                .allowsHitTesting(showsArtwork)
                .accessibilityHidden(!showsArtwork)
                .animation(reduceMotion ? nil : .smooth(
                    duration: showsArtwork ? 0.22 : 0.24).delay(showsArtwork ? 0.07 : 0),
                    value: showsArtwork)

            controls(width: controlsWidth, metrics: metrics, allowsArtwork: true)
                .background {
                    GeometryReader { controls in
                        Color.clear.preference(key: AlohaCodaControlsHeightKey.self,
                                               value: controls.size.height)
                    }
                }
                .allowsHitTesting(panel != .lyrics || !controlsCollapsed)
                .accessibilityHidden(panel == .lyrics && controlsCollapsed)
        }
        .frame(width: width)
        .background {
            // Stationary measurement copy of the artwork page
            // (NowPlayingView.swift:486-494).
            artworkPage(width: width, controlsWidth: controlsWidth,
                        metrics: metrics, measuresArtwork: true)
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay {
            sharedArtwork(expanded: showsArtwork,
                          headerLeading: (width - controlsWidth) / 2)
        }
        .coordinateSpace(name: "AlohaCodaPortraitArtwork")
        .onPreferenceChange(AlohaPortraitArtworkFrameKey.self) { frame in
            guard frame.width > 0, frame.height > 0,
                  frame.minX.isFinite, frame.minY.isFinite,
                  frame.width.isFinite, frame.height.isFinite else { return }
            if abs(frame.minX - artworkPageFrame.minX) > 0.5
                || abs(frame.minY - artworkPageFrame.minY) > 0.5
                || abs(frame.width - artworkPageFrame.width) > 0.5
                || abs(frame.height - artworkPageFrame.height) > 0.5 {
                artworkPageFrame = frame
            }
        }
        // Top 34 phone / 64 pad, bottom 8 (Coda
        // NowPlayingView.swift:535-536), as in Jack's
        // Duo-adapted layout before batchBJ/BQ/BW; the
        // lifted controls came from full-height metrics
        // at fill width, shrunk downward above.
        .padding(.top, UIDevice.current.userInterfaceIdiom == .pad ? 64 : 34)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onAppear {
            artworkWasShown = showsArtwork
            // Rotation swaps the layout subtree; keep the
            // remembered collapse state and only restart the
            // idle timer. Artwork mode always shows them
            // (NowPlayingView.swift:399-403).
            if showsArtwork { registerActivity() } else { restartIdleTimer() }
        }
        .accessibilityIdentifier("portraitNowPlaying")
        .onChange(of: showsArtwork) { expanded in
            artworkWasShown = expanded
            if !expanded { portraitPageBehindArtwork = panel }
            registerActivity()
            if expanded {
                lyricsExitStartedAt = .now
                lyricsEntrancePresented = false
                lyricsEntranceStartedAt = nil
            } else {
                // Reversing an unfinished exit continues immediately.
                let reversesExit = lyricsExitStartedAt.map {
                    $0.duration(to: .now) < .seconds(0.18)
                } ?? false
                lyricsEntrancePresented = reversesExit || reduceMotion
                lyricsEntranceStartedAt = .now
            }
        }
        .onChange(of: panel) { page in
            if !showsArtwork { portraitPageBehindArtwork = page }
        }
        .task(id: showsArtwork) {
            guard showsArtwork, portraitPageBehindArtwork != .lyrics else { return }
            do { try await Task.sleep(for: .seconds(0.6)) } catch { return }
            guard showsArtwork else { return }
            portraitPageBehindArtwork = .lyrics
        }
        .task(id: AlohaLyricsEntranceID(expanded: showsArtwork,
                                         trackID: trackID,
                                         prepared: lyricsPrepared)) {
            guard !showsArtwork, !lyricsEntrancePresented else { return }
            await Task.yield()
            let start = lyricsEntranceStartedAt ?? .now
            let deadline = start.advanced(
                by: .seconds(reduceMotion ? 0 : lyricsPrepared ? 0.07 : 0.35))
            do {
                let remaining = ContinuousClock.now.duration(to: deadline)
                if remaining > .zero { try await Task.sleep(for: remaining) }
                try Task.checkCancellation()
            } catch { return }
            lyricsEntrancePresented = true
        }
    }

    /// One overlay travels between the stationary artwork-page
    /// measurement and the 72pt song header at top-leading; page
    /// details animate independently underneath it
    /// (NowPlayingView.swift:565-583 portraitSharedArtwork).
    @ViewBuilder
    private func sharedArtwork(expanded: Bool, headerLeading: CGFloat) -> some View {
        if artworkPageFrame.width > 0 {
            let frame = expanded ? artworkPageFrame
                : CGRect(x: headerLeading, y: 0, width: 72, height: 72)
            let pausedInset = expanded && !player.isPlaying
                ? frame.width * (1 - 0.74) / 2 : 0
            let displayed = frame.insetBy(dx: pausedInset, dy: pausedInset)
            // The motion cover takes over the page full-bleed
            // in the backdrop; the still cover fades out and
            // comes back as it travels to the lyrics header
            // (Coda portraitSharedArtwork :643-655).
            AlohaCodaPortraitArtwork(image: artworkImage,
                                     coverURL: player.currentCoverURL,
                                     localCoverURL: player.currentLocalCoverURL,
                                     isArtworkPage: expanded,
                                     isPlaying: player.isPlaying)
                .opacity(expanded
                    && motionCover.isReady(for: player.currentTrack) ? 0 : 1)
                .animation(.easeInOut(duration: 0.35),
                           value: expanded
                               && motionCover.isReady(for: player.currentTrack))
                .frame(width: displayed.width, height: displayed.height)
                .position(x: displayed.midX, y: displayed.midY)
                .animation(CodaPageMotion.artwork(reduced: reduceMotion),
                           value: expanded)
                .animation(reduceMotion ? nil : .smooth(duration: 0.48),
                           value: player.isPlaying)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Large artwork above metadata and the same controls.
    private func artworkPage(width: CGFloat, controlsWidth: CGFloat, metrics: Metrics,
                             measuresArtwork: Bool = false) -> some View {
        GeometryReader { available in
            let coverSize = max(0, min(width,
                available.size.height - metrics.totalHeight - metadataHeight - 32))
            VStack(spacing: 0) {
                // The cover itself is the shared overlay; this is
                // its stationary slot / tap area
                // (portraitArtworkLink, :610-630): tap opens the
                // album when the host set onViewAlbum, else the
                // slot is inert. Coda portrait artwork does not
                // swipe and does not toggle the lyrics; the
                // utility lyrics button returns to them.
                portraitArtworkLink(size: coverSize, expanded: true)
                    .background {
                        if measuresArtwork {
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: AlohaPortraitArtworkFrameKey.self,
                                    value: geometry.frame(
                                        in: .named("AlohaCodaPortraitArtwork")))
                            }
                        }
                    }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                trackInfoRow(width: controlsWidth)
                    .frame(width: controlsWidth, alignment: .leading)
                    .frame(minHeight: metadataHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
                Color.clear.frame(height: metrics.totalHeight)
                    .accessibilityHidden(true)
            }
            .frame(width: width, height: available.size.height)
        }
    }

    // MARK: Landscape / split

    /// Tap-to-album, when the host wired it (Coda opens the
    /// album from the artwork, :1224-1262); nil = no-op tap
    /// landscape, lyrics toggle on the portrait artwork page.
    private var openAlbumAction: (() -> Void)? {
        guard let track = player.currentTrack,
              let handler = player.onViewAlbum else { return nil }
        return { handler(track) }
    }

    private var albumArtworkLabel: String {
        if openAlbumAction != nil, let album = player.currentTrack?.album,
           !album.isEmpty {
            return String(format: L.string("coda.player.openAlbum"), album)
        }
        return L.string("coda.player.albumArtwork")
    }

    private var hasLyricsTranslation: Bool {
        player.lyricsStore?.lyrics?.lines.contains { line in
            guard let translation = line.translation else { return false }
            return !translation.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
        } == true
    }

    /// iPhone landscape (phoneRegularLayout, :866-926): left
    /// artwork + song row, right panel with the controls
    /// floating over it and auto-hiding as in portrait.
    private func phoneRegularLayout(size: CGSize) -> some View {
        let metadataSpacing: CGFloat = 14
        func geometry(reserving reserved: CGFloat) -> AlohaSplitGeometry {
            AlohaSplitGeometry(size: size, reservedLeftHeight: reserved,
                               handleWidth: 60, handleToContentSpacing: 16,
                               preferredHorizontalInset: 20)
        }
        let contentHeight = geometry(reserving: 0).contentHeight
        let metrics = Metrics(scale: min(1, max(0.72,
                                                contentHeight * 0.62 / 280)))
        // The song row shares its centre line with the right
        // column's utility bar; a taller row may reach into the
        // bottom inset rather than shrink the cover.
        let rowBottomInset = max(-8, (metrics.utilityHeight - metadataHeight) / 2)
        let rowHeight = metadataHeight + metadataSpacing + rowBottomInset
        let layout = geometry(reserving: rowHeight)
        let coverSize = max(0, min(layout.playerWidth, contentHeight - rowHeight))
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                landscapeArtwork(size: coverSize)
                    .accessibilityIdentifier("landscapePlayerArtwork")
                Spacer(minLength: metadataSpacing)
                trackInfoRow(width: coverSize, titleFont: .headline,
                             subtitleFont: .subheadline, spacing: 4)
                    .frame(width: coverSize, height: metadataHeight)
                    .offset(y: -rowBottomInset)
            }
            .frame(width: layout.halfWidth, height: contentHeight)
            landscapePanelColumn(width: layout.panelWidth, metrics: metrics)
                .frame(width: layout.panelWidth, height: contentHeight)
                .padding(.trailing, layout.horizontalInset)
        }
        .frame(width: size.width, height: contentHeight, alignment: .top)
        .padding(.top, layout.top)
        .padding(.bottom, layout.verticalInset)
        .frame(width: size.width, height: size.height, alignment: .top)
        .background {
            // Blank page space toggles the controls like blank
            // lyric space; artwork, buttons and lyric lines
            // keep their own taps (:908-918).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { toggleControlsFromTap() }
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .accessibilityIdentifier("landscapeNowPlaying")
        .onAppear { restartIdleTimer() }
    }

    /// Right column of phone landscape (landscapeLyricsColumn,
    /// :928-963): flush panel, annotation overlay above the
    /// floating controls, controls min(right, 420) wide.
    private func landscapePanelColumn(width: CGFloat,
                                      metrics: Metrics) -> some View {
        ZStack(alignment: .bottom) {
            panelContent(page: panel, animated: true,
                         onLyricsControlsVisibilityChange: setControlsVisible)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, lyricsInterface ? 0 : controlsHeight)
                .overlay(alignment: .bottomTrailing) {
                    if panel == .lyrics {
                        annotationButtons(vertical: true)
                            .offset(y: controlsCollapsed ? 64 : -controlsHeight)
                            .scaleEffect(controlsCollapsed ? 0.82 : 1)
                            .opacity(controlsCollapsed ? 0 : 1)
                            .allowsHitTesting(!controlsCollapsed)
                            .accessibilityHidden(controlsCollapsed)
                            .animation(reduceMotion ? nil
                                       : .smooth(duration: 0.24)
                                           .delay(controlsCollapsed ? 0.10 : 0),
                                       value: controlsCollapsed)
                    }
                }
            controls(width: min(width, 420), metrics: metrics,
                     allowsArtwork: false)
                .background {
                    GeometryReader { controls in
                        Color.clear.preference(key: AlohaCodaControlsHeightKey.self,
                                               value: controls.size.height)
                    }
                }
                .allowsHitTesting(panel != .lyrics || !controlsCollapsed)
                .accessibilityHidden(panel == .lyrics && controlsCollapsed)
        }
    }

    /// iPad split (iPadRegularLayout, :825-860): cover and
    /// controls solved together by the column plan; controls
    /// always visible, panel flush, annotation at the
    /// lyrics' bottom-trailing corner.
    private func iPadRegularLayout(size: CGSize) -> some View {
        let plan = AlohaSplitColumnPlan(size: size,
                                        metadataHeight: metadataHeight)
        let layout = plan.geometry
        return HStack(spacing: 0) {
            playbackControlColumn(plan: plan, columnWidth: layout.halfWidth)
                .frame(height: layout.contentHeight, alignment: .top)
            VStack(spacing: 8) {
                panelContent(page: panel, animated: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: .topLeading)
                    // Jack 2026-12-23: the immersive lyrics
                    // translation button sits at the lyrics'
                    // bottom-trailing corner, as in portrait
                    // (Coda NowPlayingView.swift:476-488
                    // bottomTrailing overlay), not in a
                    // footer row under the panel (Coda split
                    // footer, :895-901).
                    .overlay(alignment: .bottomTrailing) {
                        if panel == .lyrics {
                            annotationButtons(vertical: true)
                                .padding(.trailing,
                                         duoCorner.bottomTrailingInset)
                        }
                    }
                HStack(spacing: 8) {
                    if !plan.showsLeftFooter {
                        // Compact landscape: the left column has
                        // no room for its footer, so the device
                        // and panel buttons sit in this footer.
                        AlohaPlaybackDeviceButton(live: mountReady)
                        panelButtons(allowsArtwork: false, split: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: plan.showsLeftFooter ? 0 : plan.footerHeight,
                       alignment: .bottom)
                // Duo bottom corner: footer buttons clear it.
                .padding(.trailing, duoCorner.bottomTrailingInset)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("splitPlayerRightFooter")
            }
            .frame(width: layout.panelWidth, height: layout.contentHeight)
            .padding(.trailing, layout.horizontalInset)
        }
        .frame(width: size.width, height: layout.contentHeight, alignment: .top)
        .padding(.top, layout.top)
        .padding(.bottom, layout.verticalInset)
        .frame(width: size.width, height: size.height, alignment: .top)
        // Split controls never auto-hide and carry no collapse
        // layer; a collapse remembered from portrait stays
        // remembered for the return (NowPlayingView.swift:
        // 399-400, 875-915).
    }

    /// Left split column (playbackControlColumn, :1100-1142),
    /// reusing the chunk-1 scrubber / transport / volume with
    /// the plan's metrics.
    private func playbackControlColumn(plan: AlohaSplitColumnPlan,
                                       columnWidth: CGFloat) -> some View {
        let controlsWidth = plan.controlsWidth
        let trackHeight = 7 * min(1.1, plan.scale)
        let metadataScale = max(plan.scale, 0.85) * metadataHeight / 56
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: plan.topPadding)
            // Jack 2026-12-21: the height-limited cover is
            // narrower than the controls, so centre it in the
            // controls width instead of pinning it to the
            // leading edge.
            landscapeArtwork(size: plan.coverSize)
                .accessibilityIdentifier("splitPlayerArtwork")
                .frame(width: controlsWidth, alignment: .center)
                // Duo landscape top-left corner: nudge the
                // cover clear of the camera; controls below
                // keep the full column width.
                .offset(x: duoCorner.topLeadingInset / 2)
                .padding(.bottom, plan.artworkGap)
            VStack(spacing: 0) {
                trackInfoRow(width: controlsWidth,
                             titleFont: .system(size: 17 * metadataScale,
                                                weight: .semibold),
                             subtitleFont: .system(size: 15 * metadataScale),
                             spacing: 4)
                    .frame(height: plan.metadataHeight)
                    .padding(.bottom, plan.metadataGap)
                AlohaCodaScrubber(player: player,
                                  rowHeight: plan.progressHeight,
                                  trackHeight: trackHeight,
                                  onInteractionChange: setControlsInteraction,
                                  onQualityTap: openQualityPicker) {
                    qualityBadge
                }
                .padding(.bottom, plan.progressGap)
                .overlay(alignment: .bottom) {
                    errorLine.offset(y: -plan.progressGap / 2)
                }
                transport(width: controlsWidth, height: plan.transportHeight,
                          maxGlyphScale: plan.scale)
                if plan.showsVolume {
                    AlohaCodaVolumeRow(live: mountReady, rowHeight: plan.volumeHeight,
                                       trackHeight: trackHeight,
                                       onInteractionChange: setControlsInteraction)
                        .padding(.top, plan.transportGap)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: controlsWidth)
            Spacer(minLength: 16)
            if plan.showsLeftFooter {
                HStack {
                    AlohaPlaybackDeviceButton(live: mountReady)
                        .layoutPriority(-1)
                    Spacer(minLength: 0)
                    panelButtons(allowsArtwork: false, split: true)
                }
                .frame(width: controlsWidth, height: 44)
                .padding(.leading, duoCorner.bottomLeadingInset)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("splitPlayerLeftFooter")
            }
        }
        // Jack 2026-12-21: the left column sat too close to
        // the edge; its leading margin matches the right
        // column's trailing horizontalInset (24pt), so the
        // two outer margins align.
        .padding(.leading, plan.geometry.horizontalInset)
        .frame(width: columnWidth, alignment: .leading)
    }

    /// Lyrics annotation buttons (:1023-1063): translation
    /// only when the lyrics carry one; romaji has no Aloha
    /// data and is omitted. Bottom-trailing overlay on the
    /// lyrics panel in every form.
    @ViewBuilder
    private func annotationButtons(vertical: Bool) -> some View {
        let content = Group {
            if panel == .lyrics && hasLyricsTranslation {
                panelButton("translate",
                            label: L.string("coda.player.lyricsTranslation"),
                            selected: showLyricsTranslation,
                            customIcon: IconStyle.image("LyricsLanguages")
                                .renderingMode(.template)) {
                    showLyricsTranslation.toggle()
                }
                .accessibilityValue(L.string(showLyricsTranslation
                    ? "coda.player.shown" : "coda.player.hidden"))
                .accessibilityHint(L.string("coda.player.lyricsTranslationHint"))
                .accessibilityIdentifier("iPadLyricsTranslationButton")
            }
        }
        if vertical {
            VStack(spacing: 8) { content }
        } else {
            HStack(spacing: 8) { content }
                .frame(height: 44)
                .accessibilityIdentifier("splitLyricsAnnotationControls")
        }
    }

    /// Landscape / split artwork (artworkView + artworkSurface,
    /// :1208-1285): swipe prev/next, tap opens the album.
    @ViewBuilder
    private func landscapeArtwork(size: CGFloat) -> some View {
        if player.currentTrack == nil {
            artworkSurface(size: size)
        } else {
        AlohaCodaArtworkSwipe(
            gesturesEnabled: mountReady,
            cardWidth: size,
            canGoPrevious: player.queue?.hasPrevious == true,
            onOpen: openAlbumAction,
            onPrevious: { player.previousTrack() },
            onNext: { player.nextTrack() }) {
            artworkSurface(size: size)
        }
        .accessibilityLabel(albumArtworkLabel)
        .accessibilityHint(L.string("coda.player.artworkSwipeHint"))
        }
    }

    private func artworkSurface(size: CGFloat) -> some View {
        let corner = min(18, max(6, size * 18 / 340))
        return Rectangle().fill(.white.opacity(0.06))
            .overlay {
                if let coverURL = player.currentCoverURL {
                    SavedCoverImage(remote: coverURL, local: player.currentLocalCoverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "music.note")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(.white.opacity(0.3))
                    }
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 36, y: 18)
            .scaleEffect(player.isPlaying ? 1 : 0.95)
            .animation(.spring(response: 0.4, dampingFraction: 0.6),
                       value: player.isPlaying)
    }

    // MARK: Header / metadata

    /// Portrait artwork tap slot (portraitArtworkLink,
    /// NowPlayingView.swift:610-630): a clear square under the
    /// shared overlay; tap opens the album, no album = inert.
    @ViewBuilder
    private func portraitArtworkLink(size: CGFloat, expanded: Bool) -> some View {
        if let openAlbumAction {
            Button(action: openAlbumAction) {
                Color.clear
                    .frame(width: size, height: size)
                    .contentShape(RoundedRectangle(cornerRadius: 12,
                                                   style: .continuous))
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel(albumArtworkLabel)
            .accessibilityIdentifier(expanded ? "portraitLargeArtwork"
                                              : "portraitSmallArtwork")
        } else {
            Color.clear.frame(width: size, height: size)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func header(width: CGFloat, artworkSize: CGFloat) -> some View {
        // Duo portrait top-right corner: the header row
        // ends clear of the status column; lyrics and
        // controls below fill the full width. The corner
        // inset must shrink the metadata row itself, not
        // just the outer frame: with the row still sized
        // for the full width, the HStack compressed the
        // artwork slot and the title slid under the
        // shared artwork overlay (Jack 2026-12-21). The
        // extra 8pt moves the star / more buttons a
        // little further left, clear of the status
        // column, as Jack asked the same day.
        let cornerInset = duoCorner.topTrailingInset
        let headerWidth = max(0, width - cornerInset
                              - (cornerInset > 0 ? 8 : 0))
        return HStack(spacing: 12) {
            // Slot for the shared artwork overlay (72pt header).
            portraitArtworkLink(size: artworkSize, expanded: false)
                .frame(width: artworkSize, height: artworkSize)
                .fixedSize()
            trackInfoRow(width: max(0, headerWidth - artworkSize - 12))
                .frame(width: max(0, headerWidth - artworkSize - 12))
        }
        .frame(width: headerWidth, alignment: .leading)
        .frame(width: width, alignment: .leading)
        .frame(minHeight: max(72, metadataHeight))
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Metadata row (NowPlayingTrackInfoRow, :1429-1535):
    /// portrait title3 / spacing 2; phone landscape headline /
    /// subheadline, iPad 17/15 scaled, both spacing 4.
    private func trackInfoRow(width: CGFloat,
                              titleFont: Font = .title3.weight(.semibold),
                              subtitleFont: Font = .title3,
                              spacing: CGFloat = 2) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: spacing) {
                Text(player.currentTrack?.title ?? "")
                    .font(titleFont)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                // No track, no artist row (Coda metadata,
                // NowPlayingView.swift:1505-1513).
                if let track = player.currentTrack {
                    artistLinks(track, font: subtitleFont)
                }
            }
            // Actions reserve (88 + 2*8) only while a track is
            // present (portraitMetadataActionsWidth,
            // NowPlayingView.swift:680-682); no track, the
            // metadata takes the whole row.
            .frame(width: max(0, width - (player.currentTrack == nil ? 0 : 88 + 16)),
                   alignment: .leading)
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("immersiveTrackMetadata")
            if let track = player.currentTrack {
                // Coda's star opens the collect panel; it never
                // toggles the like itself (PlayerBar.swift:
                // 755-823). Selected while that panel is open.
                AlohaCodaFavoriteButton(liked: player.isCurrentTrackLiked,
                                        selected: panel == .playlist) {
                    if panel == .playlist { closePlaylistPanel() }
                    else { openPlaylistPanel() }
                }
                .id(AlohaSongCommentsStore.key(for: track))
                .accessibilityIdentifier("iPadAddToPlaylistButton")
                if mountReady {
                    menu.equatable().frame(width: 44, height: 44)
                } else {
                    // Same 44pt slot, Coda's ellipsis drawn
                    // statically until settle (mountReady).
                    Image(systemName: "ellipsis")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
            }
        }
    }

    /// Artist links (NowPlayingTrackDestinationLinks.swift):
    /// each artist tappable through player.onViewArtist,
    /// " / " between, vertical padding 3. Aloha tracks carry
    /// one artist string, split by MusicMatching.artistNames;
    /// no names (or no handler) falls back to the plain
    /// display artist, as Coda falls back to artistNames.
    @ViewBuilder
    private func artistLinks(_ track: PlaylistTrack, font: Font) -> some View {
        let names = MusicMatching.artistNames(track).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        if let onViewArtist = player.onViewArtist, !names.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    if index > 0 { Text(" / ") }
                    Button {
                        onViewArtist(name)
                    } label: {
                        Text(name)
                            .contentShape(Rectangle())
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(format: L.string("coda.player.openArtist"), name))
                }
            }
            .font(font)
            .foregroundStyle(.white.opacity(0.62))
            .lineLimit(1)
            .accessibilityElement(children: .contain)
        } else if let artist = track.displayArtist {
            Text(artist)
                .font(font)
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
        }
    }

    // MARK: Panels

    /// `onLyricsControlsVisibilityChange` is
    /// `NowPlayingLyricsInterface.onVisibilityChange`
    /// (AppleMusicLyricsColumn.swift:18-23), injected only by
    /// the portrait (:466-471) and phone-landscape (:985-990)
    /// layouts; the iPad split injects nil, so its lyrics
    /// scroll never hides or reveals the always-visible
    /// controls. Coda also gates the injection on
    /// `usesPortraitLyricsInterface` (lyrics panel with
    /// non-empty lyrics, NowPlayingView.swift:684-686); here
    /// `lyricsPage` only builds the column in that state.
    private func panelContent(page: Panel, animated: Bool,
                              lyricsPresented: Bool = true,
                              onLyricsControlsVisibilityChange: ((Bool) -> Void)? = nil) -> some View {
        ZStack {
            panelPage(page, lyricsPresented: lyricsPresented,
                      onLyricsControlsVisibilityChange: onLyricsControlsVisibilityChange)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(animated ? .easeInOut(duration: 0.24) : nil,
                   value: page)
    }

    @ViewBuilder
    private func panelPage(_ page: Panel,
                           lyricsPresented: Bool,
                           onLyricsControlsVisibilityChange: ((Bool) -> Void)?) -> some View {
        if !mountReady {
            // Loading open: the panel area holds its exact
            // frame, empty, until settle (see mountReady).
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
        switch page {
        case .playlist:
            if let track = player.currentTrack {
                AlohaCodaAddToPlaylistColumn(track: track, viewModel: viewModel,
                                             accent: accent,
                                             onClose: closePlaylistPanel)
                    .id(AlohaSongCommentsStore.key(for: track))
                    .transition(.opacity)
                    .accessibilityIdentifier("nowPlayingAddToPlaylist")
            }
        case .comments:
            if let track = player.currentTrack, let commentsStore,
               commentsStore.trackKey == AlohaSongCommentsStore.key(for: track) {
                AlohaSongCommentsColumn(track: track, model: commentsStore, accent: accent,
                                        onLogin: { openCommentsLogin(commentsStore) })
                    .id(commentsStore.trackKey)
                    .transition(.opacity)
            }
        case .queue:
            AlohaCodaQueueView(player: player)
                .transition(.opacity)
        case .lyrics:
            lyricsPage(presented: lyricsPresented,
                       onControlsVisibilityChange: onLyricsControlsVisibilityChange)
                .transition(.opacity)
        }
        }
    }

    /// Lyrics page, rebuilt per track (Coda keys its column by
    /// track id, NowPlayingView.swift:1340-1342): spinner while
    /// loading with nothing to show (:1369), quote.bubble
    /// 32 light + 暂无歌词 subheadline, white 0.5, spacing 12
    /// when empty (:861-873). Gaps: Aloha's store exposes no
    /// load-failed or instrumental state (no `lyricsLoadFailed`
    /// / `isInstrumental` in AlohaCore), so Coda's 歌词加载失败
    /// + 重新加载 (:1360-1368) and music.quarternote.3 +
    /// 纯音乐，请欣赏 (:1343-1352) have no data source here;
    /// both fall through to the empty state.
    @ViewBuilder
    private func lyricsPage(presented: Bool,
                            onControlsVisibilityChange: ((Bool) -> Void)?) -> some View {
        if let track = player.currentTrack, let store = player.lyricsStore {
            let key = AlohaSongCommentsStore.key(for: track)
            if store.lyrics?.lines.isEmpty == false {
                AlohaCodaLyricsColumn(
                    store: store, player: player,
                    showsTranslation: showLyricsTranslation,
                    controlsHeight: controlsHeight,
                    controlsVisible: !controlsCollapsed,
                    isPresented: presented,
                    onBlankTap: toggleControlsFromTap,
                    onControlsVisibilityChange: onControlsVisibilityChange)
                    .id(key)
            } else if store.isLoading {
                AlohaLoadingMark(size: 44, color: accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(key)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 32, weight: .light))
                    Text(L.string("coda.player.noLyrics"))
                        .font(.subheadline)
                }
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(key)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 32, weight: .light))
                Text(L.string("coda.player.noLyrics"))
                    .font(.subheadline)
            }
            .foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Controls

    private struct Metrics {
        // Rows 52/82/32/50 from Coda ControlMetrics
        // (NowPlayingView.swift:281-295), gaps tightened
        // to 8/12/2 instead of Coda's 24/36/4 — Jack
        // 2026-12-24: the spacing is too large, shrink
        // the spacing and the height downward. The Duo
        // portrait caller additionally scales this whole
        // set by 0.92 (see portrait()), so row heights
        // and gaps shrink together, anchored at the
        // bottom, while the fill width stays. Total
        // 238*scale before that shrink.
        let scale: CGFloat
        init(width: CGFloat) { scale = min(1.15, max(0.95, width / 356)) }
        init(scale: CGFloat) { self.scale = scale }
        var progressHeight: CGFloat { 52 * scale }
        var progressGap: CGFloat { 8 * scale }
        var transportHeight: CGFloat { 82 * scale }
        var transportGap: CGFloat { 12 * scale }
        var volumeHeight: CGFloat { 32 * scale }
        var utilityGap: CGFloat { 2 * scale }
        var utilityHeight: CGFloat { 50 * scale }
        var trackHeight: CGFloat { 7 * scale }
        var totalHeight: CGFloat { 238 * scale }
    }

    private func controls(width: CGFloat, metrics: Metrics,
                          allowsArtwork: Bool) -> some View {
        VStack(spacing: 0) {
            if panel == .lyrics {
                layer(offset: 180, showDelay: 0.025, hideDelay: 0.075) {
                    AlohaCodaScrubber(player: player,
                                      rowHeight: metrics.progressHeight,
                                      trackHeight: metrics.trackHeight,
                                      onInteractionChange: setControlsInteraction,
                                      onQualityTap: openQualityPicker) {
                        qualityBadge
                    }
                }
                Color.clear.frame(height: metrics.progressGap)
                    .overlay {
                        errorLine.opacity(controlsCollapsed ? 0 : 1)
                    }
                layer(offset: 165, showDelay: 0.05, hideDelay: 0.05) {
                    transport(width: width, height: metrics.transportHeight)
                }
                Color.clear.frame(height: metrics.transportGap)
                layer(offset: 148, showDelay: 0.075, hideDelay: 0.025) {
                    AlohaCodaVolumeRow(live: mountReady, rowHeight: metrics.volumeHeight,
                                       trackHeight: metrics.trackHeight,
                                       onInteractionChange: setControlsInteraction)
                }
                Color.clear.frame(height: metrics.utilityGap)
                layer(offset: 128, showDelay: 0.10, hideDelay: 0) {
                    utilityBar(allowsArtwork: allowsArtwork)
                        .frame(height: metrics.utilityHeight)
                }
            } else {
                // Non-lyrics panels keep only the utility bar,
                // unlayered so it never auto-hides
                // (NowPlayingView.swift:461-470).
                utilityBar(allowsArtwork: allowsArtwork)
                    .frame(height: metrics.utilityHeight)
            }
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            // Swallow taps in the controls' gaps so they do
            // not toggle the controls from the page tap
            // (NowPlayingView.swift:699-701). The utility-only
            // bar has neither this nor the observer (:506-522).
            if panel == .lyrics {
                Color.clear.contentShape(Rectangle()).onTapGesture {}
            }
        }
        .background {
            // Observe control touches (scrubbing, volume
            // dragging, long press) without cancelling the
            // buttons' own touches (NowPlayingView.swift:
            // 702-711, NowPlayingTouchShield.swift:21-104).
            if panel == .lyrics, mountReady {
                AlohaCodaControlsTouchObserver(isEnabled: !controlsCollapsed) { active in
                    setControlsInteraction(active)
                }
            }
        }
    }

    private func openQualityPicker() {
        guard player.currentTrack != nil, !player.changingQuality else { return }
        showsSourcePicker = true
    }

    // MARK: Quality badge / 音源优选

    /// The served-quality badge under the scrubber
    /// (NowPlayingQualityControl.swift:84-117): tapping opens
    /// 音源优选. The title is the actual tier of what is
    /// playing （极高 / 无损 / Hi-Res…, read from the probed
    /// format, else the channel's claim, else the expected
    /// stop), so it follows quality and source switches;
    /// 音质 only while nothing is known. Lossless and above
    /// carry the wave mark, a switch in flight the spinner.
    @ViewBuilder
    private var qualityBadge: some View {
        if player.currentTrack != nil {
            let level = player.currentQualityLevel
            Button {
                guard !player.changingQuality else { return }
                showsSourcePicker = true
            } label: {
                HStack(spacing: 4) {
                    if player.changingQuality {
                        AlohaLoadingMark(size: 12, color: accent)
                    } else if level == .lossless || level == .hires || level == .master
                        || level == .highest {
                        AlohaQualityWaveMark()
                            .stroke(style: StrokeStyle(lineWidth: 0.85, lineCap: .round, lineJoin: .round))
                            .frame(width: 15, height: 11)
                    }
                    Text(qualityBadgeTitle(level))
                        .lineLimit(1)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.70))
                .padding(.horizontal, 7)
                .frame(height: 21)
                .overlay {
                    Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.75)
                }
                .fixedSize(horizontal: true, vertical: false)
                // Taps count only on the drawn capsule, not
                // the wider slot; its frame in the scrubber
                // row feeds the spatial-tap fallback
                // (NowPlayingQualityControl.swift:84-117).
                .contentShape(Capsule())
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: AlohaCodaQualityBadgeFrameKey.self,
                            value: geometry.frame(
                                in: .named(AlohaCodaScrubberRow.space)))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 24)
            }
            .buttonStyle(.plain)
            .disabled(player.changingQuality)
            .accessibilityLabel(L.string("coda.sourcePicker.currentQuality"))
            .accessibilityValue(qualityBadgeTitle(level))
            .accessibilityHint(L.string("coda.sourcePicker.hint"))
            .accessibilityIdentifier("nowPlayingAudioQuality")
            // Badge fades/scales in and out in its slot, but
            // Coda's animation is keyed to the AutoMix swap
            // alone (NowPlayingQualityControl.swift:46-57);
            // Aloha has no AutoMix pill (stated gap), so no
            // track-change animation is invented here.
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
    }

    private func qualityBadgeTitle(_ level: AlohaExpectedQualityLevel?) -> String {
        level?.title ?? L.string("play.quality.title")
    }

    /// One auto-hiding control layer (NowPlayingView.swift:
    /// 664-673): show delays run top-to-bottom, hide reversed.
    private func layer<Content: View>(offset: CGFloat, showDelay: Double,
                                      hideDelay: Double,
                                      @ViewBuilder content: () -> Content) -> some View {
        content()
            .offset(y: controlsCollapsed && !reduceMotion ? offset : 0)
            .opacity(controlsCollapsed ? 0 : 1)
            .animation(reduceMotion ? nil
                       : .smooth(duration: 0.24)
                           .delay(controlsCollapsed ? hideDelay : showDelay),
                       value: controlsCollapsed)
    }

    /// Glyph scale min(maxGlyphScale, width/280)
    /// (PlayerBar.swift:980-987): phone max 1, iPad split
    /// max = plan scale (up to 1.2). Nothing here is
    /// disabled: Coda disables only previous / repeat in FM
    /// mode (PlayerBar.swift:1015-1034), which Aloha has
    /// none of; at the queue ends the actions are no-ops.
    private func transport(width: CGFloat, height: CGFloat,
                           maxGlyphScale: CGFloat = 1) -> some View {
        // Coda glyphScale (PlayerBar.swift:987):
        // min(maxGlyphScale, width / 280) — portrait
        // maxGlyphScale is 1, so glyphs never grow past
        // 17/28/40; the split player passes its plan scale.
        let glyph = min(maxGlyphScale, width / 280)
        return HStack(spacing: 0) {
            transportButton(icon: "shuffle", label: L.string("nowplaying.shuffle"),
                            size: 17 * glyph, width: width / 5, height: height,
                            active: player.queue?.isShuffling == true) {
                player.toggleShuffle()
            }
            transportButton(icon: "backward.fill", label: L.string("player.previous"),
                            size: 28 * glyph, width: width / 5, height: height) {
                player.previousTrack()
            }
            Group {
                if player.errorKey != nil {
                    // Aloha necessity: a failed song retries
                    // from the play slot.
                    transportButton(icon: "arrow.clockwise", label: L.string("player.retry"),
                                    size: 36 * glyph, width: width / 5, height: height) {
                        player.retryCurrentTrack()
                    }
                } else {
                    playPauseButton(size: 40 * glyph,
                                    width: width / 5, height: height)
                }
            }
            transportButton(icon: "forward.fill", label: L.string("player.next"),
                            size: 28 * glyph, width: width / 5, height: height) {
                player.nextTrack()
            }
            transportButton(icon: player.queue?.repeatMode == .one ? "repeat.1" : "repeat",
                            label: L.string("coda.player.repeatMode"),
                            size: 17 * glyph, width: width / 5, height: height,
                            active: player.queue?.repeatMode != .off) {
                player.cycleRepeatMode()
            }
        }
    }

    private func transportButton(icon: String, label: String, size: CGFloat,
                                 width: CGFloat, height: CGFloat,
                                 active: Bool = false, disabled: Bool = false,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .modifier(AlohaCodaSymbolTransition(symbol: icon))
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: width, height: height)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.white.opacity(active ? 0.14 : 0))
                        .frame(width: min(width, size + 16), height: min(height, size + 12))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(AlohaCodaTransportButtonStyle(
            diameter: min(width, height, size + 16)))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: active)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityValue(active ? L.string("coda.player.enabled") : "")
    }

    /// Play/pause with Aloha's loading mark (Settings
    /// dots/Classic, theme accent) inside the button,
    /// still tappable while resolving — including while
    /// playing (PlayerBar.swift:1078-1105). Aloha exposes no
    /// buffering flag, so resolving is the loading signal.
    private func playPauseButton(size: CGFloat, width: CGFloat,
                                 height: CGFloat) -> some View {
        let loading = player.isResolving
        let icon = player.isPlaying ? "pause.fill" : "play.fill"
        return Button {
            player.togglePlayPause()
        } label: {
            ZStack {
                if loading {
                    AlohaLoadingMark(size: size, color: accent)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: size, weight: .semibold))
                        .modifier(AlohaCodaSymbolTransition(symbol: icon))
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .foregroundStyle(.white)
        }
        .buttonStyle(AlohaCodaTransportButtonStyle(
            diameter: min(width, height, size + 16)))
        // Never disabled, no dimming (PlayerPlayPauseButton,
        // PlayerBar.swift:1080-1106).
        .accessibilityIdentifier("iPadPlayPauseButton")
        .accessibilityLabel(loading ? L.string("coda.player.loading")
                            : L.string(player.isPlaying ? "player.pause" : "player.play"))
    }

    private func utilityBar(allowsArtwork: Bool) -> some View {
        HStack(spacing: 0) {
            AlohaPlaybackDeviceButton(live: mountReady)
                .layoutPriority(-1)
            Spacer(minLength: 12)
            panelButtons(allowsArtwork: allowsArtwork)
        }
    }

    /// Comments / queue / lyrics panel buttons, shared by the
    /// utility bar and the iPad split left footer. Landscape
    /// (`allowsArtwork` false): the lyrics button only switches
    /// panel, never the persisted showsLyrics (:741-757).
    private func panelButtons(allowsArtwork: Bool, split: Bool = false) -> some View {
        HStack(spacing: 8) {
                panelButton("text.bubble", label: L.string("coda.comments.title"),
                            selected: panel == .comments) {
                    rebuildCommentsStore()
                    panel = panel == .comments ? .lyrics : .comments
                }
                .disabled(player.currentTrack == nil)
                // Split footer label 播放队列; the portrait /
                // phone utility bar reads 待播清单
                // (NowPlayingView.swift:1048 vs :801).
                panelButton("list.bullet",
                            label: L.string(split ? "coda.player.queueSplit"
                                                  : "nowplaying.upNext"),
                            selected: panel == .queue) {
                    panel = panel == .queue ? .lyrics : .queue
                }
                panelButton("quote.bubble", label: L.string("lyrics.title"),
                            selected: panel == .lyrics
                                && (!allowsArtwork || showsLyrics)) {
                    // Only the resident page layers animate.
                    // Do not propagate a layout animation into
                    // the lyric glyphs or volume slider
                    // (NowPlayingView.swift:741-757).
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        controlsCollapsed = false
                    }
                    if allowsArtwork {
                        showsLyrics = panel == .lyrics ? !showsLyrics : true
                    }
                    panel = .lyrics
                }
                .accessibilityValue(panel == .lyrics
                    && (!allowsArtwork || showsLyrics)
                    ? L.string("coda.player.lyricsShown")
                    : L.string("coda.player.lyricsHidden"))
                .accessibilityHint(allowsArtwork
                    ? L.string("coda.player.lyricsToggleHint")
                    : L.string("coda.player.lyricsShowHint"))
                // The split footer's lyrics button carries no
                // identifier (playbackPanelButtons,
                // NowPlayingView.swift:1036-1061); only the
                // utility bar's does (:773-813).
                .accessibilityIdentifier(split ? "" : "portraitLyricsToggle")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func panelButton(_ icon: String, label: String, selected: Bool,
                             customIcon: Image? = nil,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let customIcon {
                    customIcon.resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 20)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .medium))
                }
            }
                .foregroundStyle(.white.opacity(selected ? 1 : 0.65))
                .frame(width: 44, height: 44)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(selected ? 0.16 : 0))
                        .padding(3)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(AlohaCodaPressableStyle())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selected)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: Auto-hide

    private func registerActivity() {
        controlsGeneration &+= 1
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
            controlsCollapsed = false
        }
    }

    /// Restarts the 3s idle interval without revealing
    /// collapsed controls (:691-694).
    private func restartIdleTimer() {
        controlsGeneration &+= 1
    }

    /// Interaction inside the controls: cancel the pending
    /// hide on touch-down; start a fresh idle interval on
    /// release, even after a long hold (:657-661).
    private func setControlsInteraction(_ active: Bool) {
        controlsInteractionCount = max(0, controlsInteractionCount + (active ? 1 : -1))
        registerActivity()
    }

    /// A tap on blank lyric space toggles the controls.
    /// Hiding by hand also works while paused; VoiceOver
    /// keeps them visible (:696-708).
    private func toggleControlsFromTap() {
        guard !controlsCollapsed, lyricsInterface, !voiceOver,
              !controlsInteractionActive else {
            registerActivity()
            return
        }
        controlsGeneration &+= 1
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
            controlsCollapsed = true
        }
    }

    /// Lyrics-scroll visibility (`setPortraitControlsVisible`,
    /// NowPlayingView.swift:760-771): scrolling back down
    /// reveals collapsed controls and restarts the idle timer;
    /// scrolling up past the tracker's threshold hides them,
    /// only while playing over the lyrics interface.
    private func setControlsVisible(_ visible: Bool) {
        if visible {
            registerActivity()
        } else {
            guard player.isPlaying, lyricsInterface, !voiceOver,
                  !controlsCollapsed, !controlsInteractionActive else { return }
            controlsGeneration &+= 1
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
                controlsCollapsed = true
            }
        }
    }
}

// MARK: - Lyrics column (AppleMusicLyricsColumn.swift)

/// Coda's synced-lyrics column (AppleMusicLyricsColumn.swift,
/// Wow-CaiCai/Coda 0.1.7), not Yingxia's panel: primary size
/// `min(48, max(36, 36 + (width-600)*0.035))` whole points
/// (:111-114), row spacing `25*size/36` (:121), top/bottom
/// spacers at the 0.36 anchor (:122,165), flush horizontal
/// edges (every iOS call site sets flushPanelEdges, so the
/// :167 padding is 0), blank-space tap toggles the controls
/// (:178-188), lyrics scroll hides/reveals them through the
/// interface observer (:189-193, :645-755) and visibility
/// tracker (LyricsScrollInterfaceVisibilityTracker.swift:
/// 5-33), viewport mask fading above the floating
/// controls (:347-361), tap a line to seek by the timing
/// offset (:132-139), MeloX cascade follow (:364-421,
/// :481-516) with the timed-word spring (:519-530) when both
/// lines carry word timings and the previous line's end, and
/// scroll tracking with the 3s browse hold
/// (LyricsScrollTracking.swift:11-84). Rows follow
/// AppleMusicLyricRow (:805-937): bold primary, verbatim
/// karaoke wipe on the active word-timed line
/// (NowPlayingView.swift:1389-1470, KaraokeLyricLine.swift,
/// KaraokeGlyphRenderer.swift), resting ink white 0.25,
/// translation in Title 3 bold white 0.76 active / 0.25
/// inactive with top 7 / bottom 4, opacity and blur by
/// distance (blur gated while the player zooms / app is
/// inactive, :755-803), 0.98 scale inactive, active glow
/// only without word timings, press background white 0.12
/// radius 16. Line focus leads by 0.2s only when no line has
/// word timings (PlayerService.swift:756-759); overlapping
/// precise lines stay active together
/// (LyricPlaybackTimeline.swift:39-71; no duet agent in Aloha
/// data, so focus is the last active line). Gaps (stated):
/// no romaji / furigana / background vocals (Aloha `LyricLine`
/// has no such fields), no initial-focus callback, and no
/// seek revision from the player — an external seek is
/// detected from a >1s playhead jump and restored unanimated
/// (:286-318), smaller jumps follow animated. Unsynced
/// lyrics (Aloha-only state) browse at full ink with no
/// follow, seek or karaoke.
private struct AlohaCodaLyricsColumn: View {
    @ObservedObject var store: LyricsStore
    let player: PlayerViewModel
    let showsTranslation: Bool
    let controlsHeight: CGFloat
    let controlsVisible: Bool
    /// `nowPlayingLyricsPresented`: false while the portrait
    /// artwork page covers the panel (:461 in NowPlayingView).
    let isPresented: Bool
    let onBlankTap: () -> Void
    /// `NowPlayingLyricsInterface.onVisibilityChange`
    /// (AppleMusicLyricsColumn.swift:21); nil in the iPad
    /// split, where Coda injects no lyrics interface.
    let onControlsVisibilityChange: ((Bool) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject private var blurGate = AlohaLyricBlurGate.shared
    @State private var isBrowsing = false
    @State private var seekTarget: Int?
    @State private var seekFeedbackID: UUID?
    @State private var seekFeedbackRevision: UInt?
    /// `cursor.seekRevision`: bumped by lyric taps, timing
    /// offset changes and detected external seeks.
    @State private var seekRevision: UInt = 0
    // MeloX cascade state (AppleMusicLyricsColumn.swift:62-70).
    @State private var scrollGeometry = AlohaLyricScrollGeometry()
    @State private var movement: AlohaLyricScrollMovement?

    private let anchor = UnitPoint(x: 0.5, y: 0.36)

    private var lyrics: Lyrics? { store.lyrics }

    /// Any word timing anywhere turns the 0.2s line lead off
    /// (PlayerService.swift:257,756-759).
    private var hasWordTiming: Bool {
        lyrics?.lines.contains { !$0.words.isEmpty } == true
    }

    /// Focus position: playhead + timing offset + lead
    /// (LyricsCursor.swift:85-86).
    private var focusTime: TimeInterval {
        player.currentTime + store.timeOffset
            + (hasWordTiming ? 0 : 0.2)
    }

    /// A line's authored end: its explicit end, else its last
    /// word's end. Nil when neither is known (plain LRC).
    private func lineEnd(_ line: LyricLine) -> TimeInterval? {
        line.endTime ?? line.words.last?.endTime
    }

    /// Highlighted line + every overlapping active line
    /// (LyricPlaybackTimeline.swift:39-71, minus duet agents):
    /// a precise line (word timings or an authored end) stays
    /// active until its end; otherwise only the latest started
    /// line is active, and it stays highlighted through gaps.
    private var activeLines: (highlighted: Int?, active: Set<Int>) {
        guard let lyrics, lyrics.synced else { return (nil, []) }
        let time = focusTime
        var latest: Int?
        for (index, line) in lyrics.lines.enumerated() {
            if line.time <= time { latest = index } else { break }
        }
        guard let latest else { return (nil, []) }
        var active = Set<Int>()
        for index in 0...latest {
            let line = lyrics.lines[index]
            if !line.words.isEmpty || line.endTime != nil {
                if let end = lineEnd(line), end > line.time {
                    if time < end { active.insert(index) }
                } else if index == latest {
                    active.insert(index)
                }
            } else if index == latest {
                active.insert(index)
            }
        }
        if active.isEmpty { active = [latest] }
        return (active.max() ?? latest, active)
    }

    private var activeIndex: Int? { activeLines.highlighted }

    /// One Aloha word as a karaoke syllable. The end is the
    /// word's authored end, else the next word's start (a word
    /// ends when the next starts, MusicLyrics.swift:63-65),
    /// else the line's end / next line's start, else its own
    /// start (instant reveal; no data says more).
    private func syllables(for line: LyricLine,
                           nextLineTime: TimeInterval?)
        -> [AlohaLyricSyllable] {
        line.words.enumerated().map { index, word in
            let end = word.endTime
                ?? (index + 1 < line.words.count
                    ? line.words[index + 1].time
                    : line.endTime ?? nextLineTime ?? word.time)
            return AlohaLyricSyllable(
                text: store.displayText(word.text),
                startTime: word.time,
                endTime: max(end, word.time))
        }
    }

    var body: some View {
        // Found once per render, handed to each row: a row
        // reading `activeIndex` itself re-ran the linear
        // `lineIndex(at:)` scan per realised line per tick.
        let active = activeLines
        GeometryReader { viewport in
            // 2026-12-14 Jack: 简约歌词套我们歌词样式——字号按
            // LyricsLook.scale 缩放本列自身字号（同 LyricsView
            // scaledFontSize，映匣 MusicLyricsLook.scale）。
            let fontSize = (min(48, max(36, 36 + (viewport.size.width - 600) * 0.035)).rounded()) * LyricsLook.shared.scale
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 25 * fontSize / 36 * LyricsLook.shared.lineSpacing) {
                        Color.clear.frame(height: viewport.size.height * anchor.y)
                        if let lyrics {
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                row(line, index: index, fontSize: fontSize,
                                    synced: lyrics.synced,
                                    activeIndex: active.highlighted,
                                    isActive: active.active.contains(index),
                                    nextLineTime: index + 1 < lyrics.lines.count
                                        ? lyrics.lines[index + 1].time : nil,
                                    proxy: proxy, viewportHeight: viewport.size.height)
                                    .modifier(AlohaLyricScrollPosition(
                                        index: index, movement: movement,
                                        geometry: scrollGeometry))
                                    .onGeometryChange(for: CGRect.self) { row in
                                        row.frame(in: .named("appleMusicLyricContent"))
                                    } action: { frame in
                                        scrollGeometry.measured[index] = frame
                                    }
                                    .onAppear { scrollGeometry.mounted.insert(index) }
                                    .onDisappear { scrollGeometry.mounted.remove(index) }
                                    .id(index)
                            }
                        }
                        Color.clear.frame(height: viewport.size.height * (1 - anchor.y))
                    }
                    .padding(.horizontal, 0)
                    .coordinateSpace(name: "appleMusicLyricContent")
                    .background {
                        GeometryReader { content in
                            Color.clear.preference(
                                key: AlohaLyricsScrollOffset.self,
                                value: content.frame(in: .named("appleMusicLyricViewport")).minY
                            )
                        }
                    }
                    .background {
                        // A background receives only unclaimed
                        // taps, which toggle the controls; lyric
                        // buttons only seek (:182-188).
                        Color.clear
                            .contentShape(Rectangle())
                            // No lyrics interface in the iPad split:
                            // blank space there toggles nothing
                            // (AppleMusicLyricsColumn.swift:178-188).
                            .onTapGesture {
                                if onControlsVisibilityChange != nil { onBlankTap() }
                            }
                            .accessibilityHidden(true)
                    }
                    .background {
                        // Scrolling the lyrics hides/reveals the
                        // floating controls (:189-193); mounted
                        // only while presented, so the page behind
                        // the artwork cannot drive them.
                        if let onControlsVisibilityChange, isPresented {
                            AlohaLyricsInterfaceScrollObserver(
                                isVisible: controlsVisible,
                                onVisibilityChange: onControlsVisibilityChange)
                        }
                    }
                }
                .coordinateSpace(name: "appleMusicLyricViewport")
                .contentShape(Rectangle())
                .clipped()
                .accessibilityIdentifier("syncedLyricsScroll")
                .mask { viewportMask(height: viewport.size.height) }
                .task(id: movement?.id) {
                    // AppleMusicLyricsColumn.swift:210-215 (iOS): a revised
                    // lazy height can end the native scroll short of the
                    // destination; never leave rows displaced afterwards.
                    guard let current = movement else { return }
                    do { try await Task.sleep(for: .seconds(current.duration + 0.4)) } catch { return }
                    if movement?.id == current.id { movement = nil }
                }
                .onPreferenceChange(AlohaLyricsScrollOffset.self) { offset in
                    scrollGeometry.offset = offset
                    if let movement {
                        scrollGeometry.movingOffset = offset
                        if let offset, movement.hasArrived(at: offset) {
                            self.movement = nil
                        }
                    }
                }
                .task(id: seekFeedbackID) {
                    // Seek confirmation lifecycle (:228-249): keep it through
                    // the scroll spring until the row lands on the anchor
                    // (380ms, 150ms reduced, then poll 40 x 50ms).
                    guard let feedbackID = seekFeedbackID, let target = seekTarget else { return }
                    do {
                        try await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 380))
                        for _ in 0..<40 {
                            try Task.checkCancellation()
                            guard seekFeedbackID == feedbackID else { return }
                            if let frame = scrollGeometry.frames[target],
                               let offset = scrollGeometry.offset,
                               activeIndex == target,
                               abs(frame.minY + frame.height * anchor.y + offset
                                   - viewport.size.height * anchor.y) <= 2 {
                                break
                            }
                            try await Task.sleep(for: .milliseconds(50))
                        }
                    } catch { return }
                    guard seekFeedbackID == feedbackID else { return }
                    seekTarget = nil
                    seekFeedbackID = nil
                    seekFeedbackRevision = nil
                }
                .onChange(of: isBrowsing) { browsing in
                    if browsing {
                        seekTarget = nil
                        seekFeedbackID = nil
                        seekFeedbackRevision = nil
                        movement = nil
                    }
                }
                .onDisappear {
                    seekTarget = nil
                    seekFeedbackID = nil
                    seekFeedbackRevision = nil
                    movement = nil
                }
                .onChange(of: isPresented) { visible in
                    // (:258-266) Re-presenting restores the current
                    // line unanimated; hiding drops feedback and
                    // any cascade.
                    seekTarget = nil
                    seekFeedbackID = nil
                    seekFeedbackRevision = nil
                    if visible {
                        follow(activeIndex, proxy: proxy,
                               height: viewport.size.height,
                               animated: false)
                    } else {
                        movement = nil
                    }
                }
                .onChange(of: player.currentTime) { time in
                    // External seek detection (no seekRevision in
                    // Aloha): a playhead jump over 1s beyond the
                    // elapsed playing time is a seek, restored
                    // unanimated like Coda's revision path
                    // (:304-318). Lyric taps set their feedback
                    // revision first, so they are recognised.
                    let now = Date()
                    defer {
                        scrollGeometry.sampledTime = time
                        scrollGeometry.sampledAt = now
                        scrollGeometry.sampledPlaying = player.isPlaying
                    }
                    guard let last = scrollGeometry.sampledTime,
                          let lastAt = scrollGeometry.sampledAt else {
                        return
                    }
                    let elapsed = now.timeIntervalSince(lastAt)
                    // A long gap is a stall / backgrounding, not
                    // a seek: resample and move on.
                    guard elapsed < 1.5 else { return }
                    let expected = last + (scrollGeometry.sampledPlaying
                        ? elapsed : 0)
                    guard abs(time - expected) > 1 else { return }
                    seekRevision &+= 1
                    handleSeekRevision(proxy: proxy,
                                       height: viewport.size.height)
                }
                .onChange(of: store.timeOffset) { _ in
                    // Timing adjustment bumps the seek revision
                    // (PlayerService.swift:135-140).
                    seekRevision &+= 1
                    handleSeekRevision(proxy: proxy,
                                       height: viewport.size.height)
                }
                .onChange(of: reduceMotion) { reduced in
                    if reduced { movement = nil }
                }
                .onAppear {
                    scrollGeometry.followedIndex = activeIndex
                    // Wait for the scroll view to lay out before restoring
                    // position (:271-282; no initial-focus callback in Aloha).
                    DispatchQueue.main.async {
                        follow(activeIndex, proxy: proxy,
                               height: viewport.size.height, animated: false)
                    }
                }
                .onChange(of: activeIndex) { index in
                    guard isPresented else { return }
                    // The tap already requested its scroll; do not
                    // restart that animation when the cursor
                    // catches up (:283-302). A detected seek was
                    // already restored unanimated by
                    // `handleSeekRevision`.
                    if scrollGeometry.seekRestored {
                        scrollGeometry.seekRestored = false
                        return
                    }
                    if let seekTarget {
                        if index == seekTarget { return }
                        self.seekTarget = nil
                        seekFeedbackID = nil
                        seekFeedbackRevision = nil
                    }
                    if isBrowsing {
                        scrollGeometry.followedIndex = index
                    } else if index != scrollGeometry.followedIndex {
                        follow(index, proxy: proxy,
                               height: viewport.size.height, animated: true)
                    }
                }
                .onChange(of: lyrics) { _ in
                    seekTarget = nil
                    seekFeedbackID = nil
                    seekFeedbackRevision = nil
                    follow(activeIndex, proxy: proxy,
                           height: viewport.size.height, animated: false)
                }
                .onChange(of: viewport.size) { _ in
                    DispatchQueue.main.async {
                        if !isBrowsing {
                            follow(scrollGeometry.followedIndex, proxy: proxy,
                                   height: viewport.size.height, animated: false)
                        }
                    }
                }
                .alohaLyricsScrollTracking(isUserScrolling: $isBrowsing) {
                    follow(activeIndex, proxy: proxy,
                           height: viewport.size.height, animated: true,
                           isBrowsingReturn: true)
                }
            }
        }
    }

    /// `onChange(of: cursor.seekRevision)` (:304-318): a resync
    /// that keeps the same line does not cut a running scroll or
    /// pull a browsing reader back; anything else restores the
    /// current line unanimated.
    private func handleSeekRevision(proxy: ScrollViewProxy,
                                    height: CGFloat) {
        if let seekTarget,
           seekFeedbackRevision == seekRevision
            || seekTarget == activeIndex {
            return
        }
        if activeIndex == scrollGeometry.followedIndex,
           isBrowsing || movement != nil {
            return
        }
        seekTarget = nil
        seekFeedbackID = nil
        seekFeedbackRevision = nil
        scrollGeometry.seekRestored = true
        // Only the paired active-index change of this same
        // update may consume the flag; clear it next runloop
        // turn so a later line change still follows.
        DispatchQueue.main.async {
            scrollGeometry.seekRestored = false
        }
        follow(activeIndex, proxy: proxy, height: height,
               animated: false)
    }

    /// AppleMusicLyricsColumn.swift:364-421 (iOS branch).
    /// `remaining` is Coda's `cursor.timeUntilFocus(next.time)`
    /// (LyricsCursor.swift:37-40) at Aloha's fixed rate 1, nil
    /// while paused; the timed-word spring (:519-530) applies
    /// when both lines carry word timings and the previous
    /// line's authored end is known.
    private func follow(
        _ index: Int?, proxy: ScrollViewProxy, height: CGFloat, animated: Bool,
        isManualSeek: Bool = false, isBrowsingReturn: Bool = false
    ) {
        // Unsynced lyrics never follow: no line to focus, and a
        // browse must not be yanked back to the top.
        guard lyrics?.synced == true else {
            movement = nil
            return
        }
        let previous = scrollGeometry.followedIndex
        scrollGeometry.followedIndex = index
        guard let index, let lyrics, lyrics.lines.indices.contains(index) else {
            movement = nil
            if let lyrics, !lyrics.lines.isEmpty {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = !animated
                withTransaction(transaction) {
                    proxy.scrollTo(0, anchor: anchor)
                }
            }
            return
        }
        let allowsMotion = animated && !reduceMotion
        let next = index + 1
        let remaining: TimeInterval? = !isManualSeek && player.isPlaying
            && lyrics.lines.indices.contains(next)
            ? lyrics.lines[next].time - focusTime
            : nil
        let hasTime = remaining.map { $0 >= 0.12 } ?? true
        let nextMovement = allowsMotion && hasTime
            ? makeMovement(to: index, from: previous, height: height,
                           remaining: remaining,
                           forced: isManualSeek || isBrowsingReturn)
            : nil
        var transaction = Transaction(animation: nil)
        if let nextMovement {
            transaction.animation = nextMovement.animation
        } else if allowsMotion {
            // Even without mounted geometry, let the native scroll view
            // move continuously during playback and lyric taps.
            transaction.animation = .easeInOut(
                duration: min(0.35, max(0.10, remaining ?? 0.35)))
        } else {
            transaction.disablesAnimations = true
        }
        if nextMovement != nil { scrollGeometry.movingOffset = scrollGeometry.offset }
        movement = nextMovement
        withTransaction(transaction) {
            proxy.scrollTo(index, anchor: anchor)
        }
    }

    /// AppleMusicLyricsColumn.swift:481-516 (iOS makeMovement),
    /// with the timed-word spring from `timedWordGap` (:519-530).
    private func makeMovement(
        to index: Int, from previous: Int?, height: CGFloat,
        remaining: TimeInterval?, forced: Bool
    ) -> AlohaLyricScrollMovement? {
        guard height > 0, let offset = scrollGeometry.offset,
              let target = scrollGeometry.frames[index] else {
            return nil
        }
        let destination = (height - target.height) * anchor.y - target.minY
        let distance = offset - destination
        // Distant targets use the native animation without per-row lag.
        guard abs(distance) >= 1, abs(distance) < height * 0.75 else { return nil }

        let frames = scrollGeometry.frames
        let visible = frames.keys.filter { row in
            guard let frame = frames[row] else { return false }
            let carried = movement?.offset(for: row, scrollOffset: offset) ?? 0
            let currentY = frame.minY + offset + carried
            let targetY = frame.minY + destination
            return (currentY < height && currentY + frame.height > 0)
                || (targetY < height && targetY + frame.height > 0)
        }
        guard let first = visible.min(), let last = visible.max() else { return nil }
        let rows = frames.keys.filter { (first...last).contains($0) }.sorted()
        let orderedRows = distance < 0 ? Array(rows.reversed()) : rows
        let spring = timedWordGap(from: previous, to: index, forced: forced)
            .map(AlohaLyricScrollSpring.timedWord) ?? .lineChange
        return AlohaLyricScrollMovement(
            origin: offset,
            destination: destination,
            rows: orderedRows,
            delayStep: distance < 0 ? 0.025 : 0.05,
            spring: spring,
            maximumDuration: remaining.map { $0 * 0.8 }
        ) { row in
            movement?.offset(for: row, scrollOffset: offset) ?? 0
        }
    }

    /// `timedWordGap` (:519-530): the silence between the
    /// previous precise line's end and this line's start, only
    /// for an unforced follow between two word-timed lines.
    private func timedWordGap(from previous: Int?, to index: Int,
                              forced: Bool) -> TimeInterval? {
        guard !forced, let previous, let lyrics,
              lyrics.lines.indices.contains(previous),
              lyrics.lines.indices.contains(index),
              !lyrics.lines[previous].words.isEmpty,
              !lyrics.lines[index].words.isEmpty,
              let end = lineEnd(lyrics.lines[previous]) else {
            return nil
        }
        let duration = end - lyrics.lines[previous].time
        guard duration.isFinite, duration >= 0 else { return nil }
        let gap = lyrics.lines[index].time - end
        return gap.isFinite ? gap : nil
    }

    /// `lyricsViewportMask` (:347-361).
    private func viewportMask(height: CGFloat) -> some View {
        // No interface (iPad split) means no bottom overlay to
        // fade above (AppleMusicLyricsColumn.swift:347-361).
        let overlay = onControlsVisibilityChange == nil
            ? 0 : (controlsVisible ? controlsHeight : 0)
        let bottom = min(1, max(0.12, (height - overlay) / max(height, 1)))
        return LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: min(0.10, bottom * 0.2)),
            .init(color: .black, location: max(0.10, bottom - 0.10)),
            .init(color: .clear, location: bottom),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.34), value: bottom)
    }

    /// AppleMusicLyricRow (:805-937): opacity / blur / scale /
    /// glow by distance from the highlighted line, karaoke on
    /// the active word-timed line, translation under it.
    /// Romaji above (:861-870) and background vocals below
    /// (:874-892) have no Aloha data and stay out.
    private func row(_ line: LyricLine, index: Int, fontSize: CGFloat,
                     synced: Bool, activeIndex: Int?, isActive: Bool,
                     nextLineTime: TimeInterval?,
                     proxy: ScrollViewProxy, viewportHeight: CGFloat) -> some View {
        let isActive = synced && isActive
        let distance = index - (activeIndex ?? 0)
        let browsing = isBrowsing || !synced
        // Lyrics appearance fully applies here (Jack 2026-12-22):
        // blur strength multiplies Coda's distance blur (1 = Coda
        // original, 0 = off; Yingxia MusicLyricsAppearance.swift:
        // 56-71,118-130), and Show Next Line keeps the next line
        // sharp/full-ink (Yingxia MusicLyricsSettings.swift:196-235
        // one/two-line rule adapted to the full column).
        let showsNext = LyricsLook.shared.showsNextLine && distance == 1 && !browsing
        let opacity: Double = isActive || seekTarget == index ? 1
            : showsNext ? 0.85
            : (browsing || contrast == .increased ? 0.72
               : distance < 0 ? 0.30 : max(0.30, 0.58 - Double(abs(distance)) * 0.055))
        let blur: CGFloat = !isActive && seekTarget != index && !browsing && !showsNext
            && contrast != .increased && !blurGate.suppressed
            ? min(3.5, CGFloat(abs(distance)) * 0.65)
                * CGFloat(LyricsLook.shared.appearance.blurStrength) : 0
        // Karaoke glyphs carry their own glow; the row shadow
        // is only for active lines without word timings (:841-844).
        let glows = isActive && line.words.isEmpty
        return Button {
            guard synced else { return }
            seekTarget = index
            seekFeedbackID = UUID()
            seekFeedbackRevision = seekRevision &+ 1
            player.seek(to: line.time - store.timeOffset)
            isBrowsing = false
            follow(index, proxy: proxy, height: viewportHeight,
                   animated: true, isManualSeek: true)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                // Unsynced lines read at full ink like a browsing
                // page; synced lines follow LyricMainText.
                AlohaLyricMainText(
                    text: store.displayText(line.text.isEmpty ? "♪" : line.text),
                    syllables: synced
                        ? syllables(for: line, nextLineTime: nextLineTime)
                        : [],
                    isActive: isActive || !synced,
                    size: fontSize, weight: .bold,
                    lyricTime: player.currentTime + store.timeOffset,
                    playing: isPresented && player.isPlaying,
                    revision: seekRevision)
                if showsTranslation, let translation = line.translation,
                   !translation.isEmpty {
                    Text(store.displayText(translation))
                        .font(LyricsLook.shared.font(
                            size: UIFont.preferredFont(forTextStyle: .title3).pointSize * LyricsLook.shared.scale,
                            weight: .bold))
                        .padding(.top, 7)
                        .padding(.bottom, 4)
                        .foregroundStyle(isActive
                            ? LyricsLook.shared.sung(.white.opacity(0.76))
                            : LyricsLook.shared.upcoming(.white.opacity(0.25)))
                }
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(opacity)
            .scaleEffect(isActive || browsing || seekTarget == index ? 1 : 0.98,
                         anchor: .leading)
            .shadow(color: LyricsLook.shared.sung(.white).opacity(glows ? 0.14 : 0),
                    radius: glows ? 12 : 0)
            .animation(reduceMotion ? nil
                       : .interpolatingSpring(mass: 1, stiffness: 100, damping: 18),
                       value: opacity)
            .blur(radius: blur)
            // Drop blur instantly when a transition starts; ease
            // it back afterwards (:926-928).
            .animation(reduceMotion || blurGate.suppressed ? nil
                       : .timingCurve(0.33, 0, 0.2, 0.1, duration: 0.12),
                       value: blur)
            .contentShape(Rectangle())
        }
        .buttonStyle(AlohaCodaLyricPressStyle(isSeekTarget: seekTarget == index))
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
        .accessibilityHint(L.string("coda.lyrics.seekHint"))
        .accessibilityIdentifier("syncedLyricLine-\(index)")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: browsing)
    }
}

/// LyricPressButtonStyle (AppleMusicLyricsColumn.swift:939-962),
/// flush edges: background padding horizontal 0, vertical -8.
private struct AlohaCodaLyricPressStyle: ButtonStyle {
    let isSeekTarget: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(configuration.isPressed || isSeekTarget ? 0.12 : 0))
                    .padding(.horizontal, 0)
                    .padding(.vertical, -8)
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil
                       : .easeOut(duration: configuration.isPressed ? 0.10 : 0.38),
                       value: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.28),
                       value: isSeekTarget)
    }
}


/// LyricBlurGate (AppleMusicLyricsColumn.swift:755-803): each
/// blurred row is its own offscreen pass, re-rendered every frame
/// while the player zooms or the app switcher scales the window,
/// so rows render sharp until the motion settles. Coda keys the
/// transition off `PlayerService.$showNowPlaying` and the inactive
/// state off `MainWindowVisibility`; Aloha's equivalents are this
/// skin appearing/disappearing and the scene phase, wired in
/// `CodaPlayerSkinView.body`.
@MainActor
private final class AlohaLyricBlurGate: ObservableObject {
    static let shared = AlohaLyricBlurGate()
    @Published private(set) var suppressed = false

    private var transitioning = false
    private var inactive = false
    private var settle: Task<Void, Never>?

    func beginTransition() {
        transitioning = true
        refresh()
        settle?.cancel()
        settle = Task { [weak self] in
            // The zoom presentation runs about half a second; allow it to land.
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let self else { return }
            self.transitioning = false
            self.refresh()
        }
    }

    func setInactive(_ inactive: Bool) {
        self.inactive = inactive
        refresh()
    }

    private func refresh() {
        let next = transitioning || inactive
        if next != suppressed { suppressed = next }
    }
}

/// LyricMainText (NowPlayingView.swift:1389-1420) with verbatim
/// always on (SettingsManager.swift:437,544: word-by-word lyrics
/// are always enabled, no switch): a word-timed line rests in the
/// same Core Text typesetting the karaoke overlay draws, at white
/// 0.25 (`min(inactiveOpacity, 0.25)`, inactiveOpacity 1 in the
/// column), and the active word-timed line swaps to the glyph
/// wipe. Lines without word timings stay a plain `Text`, white
/// when active. No furigana: Aloha lines carry none, so the
/// segment is always the plain text (LyricText.swift:26-38 gap).
// Internal, not private: the standard / turntable panel
// (`LyricsPanelView`) reuses this exact wipe (Jack
// 2026-12-21: 标准+黑胶逐字歌词要简约那种连续扫过,
// not the old single-word jump), and so do the glass /
// studio skins (`MusicSkinLyrics`, Jack 2026-12-21:
// 4套播放器的歌词和逐字歌词都修改成简约播放器那种).
// `lit` / `dim` are the skin's own inks (studio light mode
// reads dark on pale); the defaults are the 简约 column's
// white / white 0.25, so existing callers are unchanged.
struct AlohaLyricMainText: View {
    let text: String
    let syllables: [AlohaLyricSyllable]
    let isActive: Bool
    let size: CGFloat
    let weight: Font.Weight
    var lit: Color = .white
    var dim: Color = .white.opacity(0.25)
    /// Playback position in lyric time (playhead + timing
    /// offset), sampled when this view last updated; the karaoke
    /// host extrapolates from it between Aloha's 0.5s ticks.
    let lyricTime: TimeInterval
    let playing: Bool
    let revision: UInt

    var body: some View {
        let wordTimed = !syllables.isEmpty
        let karaoke = isActive && wordTimed
        Group {
            if wordTimed {
                AlohaRubyText(
                    segments: [AlohaRubySegment(text)],
                    size: size, weight: weight,
                    color: LyricsLook.shared.upcoming(dim),
                    rubyColor: LyricsLook.shared.upcoming(dim.opacity(0.72)),
                    rounded: LyricsLook.shared.face == .rounded
                )
            } else {
                Text(text)
                    .font(LyricsLook.shared.font(size: size, weight: weight))
                    .foregroundStyle(isActive
                        ? LyricsLook.shared.sung(lit)
                        : LyricsLook.shared.upcoming(dim))
            }
        }
        .opacity(karaoke ? 0 : 1)
        .overlay(alignment: .topLeading) {
            if karaoke {
                // ActiveKaraokeLyricText (NowPlayingView.swift:
                // 1441-1472): native display-link drawing, playing
                // only while presented and playing.
                AlohaKaraokeLyricLine(
                    text: text, syllables: syllables, size: size,
                    weight: weight,
                    color: LyricsLook.shared.highlight ?? LyricsLook.shared.sung(lit),
                    rounded: LyricsLook.shared.face == .rounded,
                    revision: revision,
                    playing: playing, lyricTime: lyricTime)
                    .padding(-8) // Native drawing reserves room for glow and lifted ascenders.
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityRepresentation { Text(text) }
    }
}

/// KaraokeLyricLine (KaraokeLyricLine.swift:5-64, iOS branch):
/// cached Core Text glyphs at display cadence; reveal, glow,
/// lift and long-note emphasis never change the row's geometry.
private struct AlohaKaraokeLyricLine: UIViewRepresentable {
    let text: String
    let syllables: [AlohaLyricSyllable]
    let size: CGFloat
    let weight: Font.Weight
    var color: Color = .white
    var alignment: NSTextAlignment = .left
    var rounded: Bool = false
    /// Bumped by seeks and resyncs: forces one full redraw at the
    /// new time. Recreating the view instead would leave the line
    /// blank until it draws.
    var revision: UInt = 0
    /// The wipe only advances while this reads true; otherwise the
    /// line stays frozen exactly where it was.
    let playing: Bool
    /// Lyric-time position at the last update (see
    /// `AlohaLyricMainText.lyricTime`); Coda reads its cursor's
    /// projected clock in `draw`, Aloha extrapolates from this.
    let lyricTime: TimeInterval

    func makeUIView(context: Context) -> AlohaKaraokeLineView {
        let view = AlohaKaraokeLineView()
        view.update(text: text, syllables: syllables, size: size,
                    weight: weight, color: color, alignment: alignment,
                    rounded: rounded, revision: revision,
                    playing: playing, lyricTime: lyricTime)
        return view
    }

    func updateUIView(_ view: AlohaKaraokeLineView, context: Context) {
        view.update(text: text, syllables: syllables, size: size,
                    weight: weight, color: color, alignment: alignment,
                    rounded: rounded, revision: revision,
                    playing: playing, lyricTime: lyricTime)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AlohaKaraokeLineView,
                      context: Context) -> CGSize? {
        AlohaKaraokeLineView.fittedSize(text: text, size: size, weight: weight,
                                        alignment: alignment, rounded: rounded,
                                        width: proposal.width)
    }
}

/// KaraokeLineContent (KaraokeLyricLine.swift:65-163), minus the
/// furigana segment choice (no Aloha data): shared cached
/// typography and animation invalidation.
@MainActor
private struct AlohaKaraokeLineContent {
    private var renderer = AlohaKaraokeGlyphRenderer()
    private var inputs: Inputs?

    /// Everything that shapes the cached typesetting. SwiftUI
    /// calls `updateUIView` on every parent invalidation;
    /// rebuilding the Core Text layout and glyph tiles there is
    /// what made line changes stutter.
    private struct Inputs: Equatable {
        let text: String
        let syllables: [AlohaLyricSyllable]
        let size: CGFloat
        let weight: Font.Weight
        let color: UIColor
        let alignment: NSTextAlignment
        let rounded: Bool
    }

    /// Returns false when nothing about the typesetting changed.
    @discardableResult
    mutating func update(text: String, syllables: [AlohaLyricSyllable],
                         size: CGFloat, weight: Font.Weight,
                         color: UIColor, alignment: NSTextAlignment,
                         rounded: Bool) -> Bool {
        let next = Inputs(text: text, syllables: syllables, size: size,
                          weight: weight, color: color,
                          alignment: alignment, rounded: rounded)
        guard next != inputs else { return false }
        inputs = next
        let style = AlohaRubyAttributedString.Style(
            size: size,
            weight: weight.uiWeight,
            color: color,
            rubyColor: color.withAlphaComponent(color.cgColor.alpha * 0.72),
            rubyScale: 0.5,
            alignment: alignment,
            rounded: rounded
        )
        renderer.update(text: text, words: syllables,
                        segments: [AlohaRubySegment(text)], style: style)
        return true
    }

    mutating func draw(in bounds: CGRect, context: CGContext,
                       at time: TimeInterval, scale: CGFloat) {
        renderer.draw(in: bounds, context: context, at: time, scale: scale)
    }

    /// The area whose glyphs changed since the last check, or nil.
    mutating func invalidatedRect(at time: TimeInterval) -> CGRect? {
        renderer.invalidatedRect(at: time)
    }

    /// Measures the line without building glyph tiles. Results are
    /// cached: SwiftUI asks for the size several times per layout
    /// pass, and the lazy stack measures again whenever a row
    /// re-enters the viewport.
    static func fittedSize(text: String, size: CGFloat, weight: Font.Weight,
                           alignment: NSTextAlignment, rounded: Bool,
                           width: CGFloat?) -> CGSize {
        let proposed = width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let segments = [AlohaRubySegment(text)]
        let key = SizeKey(segments: segments, size: size, weight: weight,
                          alignment: alignment, rounded: rounded, width: proposed)
        if let cached = sizeCache[key] { return cached }
        let style = AlohaRubyAttributedString.Style(
            size: size, weight: weight.uiWeight, color: .white,
            rubyColor: .white, rubyScale: 0.5,
            alignment: alignment, rounded: rounded
        )
        let attributed = AlohaRubyAttributedString.make(segments, style: style)
        let result: CGSize
        if let proposed {
            let fitted = AlohaRubyAttributedString.fittedSize(attributed, width: proposed)
            result = CGSize(width: proposed, height: ceil(fitted.height))
        } else {
            let fitted = AlohaRubyAttributedString.fittedSize(
                attributed, width: .greatestFiniteMagnitude)
            result = CGSize(width: ceil(fitted.width), height: ceil(fitted.height))
        }
        if sizeCache.count >= 256 { sizeCache.removeAll(keepingCapacity: true) }
        sizeCache[key] = result
        return result
    }

    private struct SizeKey: Hashable {
        let segments: [AlohaRubySegment]
        let size: CGFloat
        let weight: Font.Weight
        let alignment: NSTextAlignment
        let rounded: Bool
        let width: CGFloat?
    }

    private static var sizeCache: [SizeKey: CGSize] = [:]
}

/// KaraokeLineView (KaraokeLyricLine.swift:317-453, iOS): draws
/// the line, and runs a display link that redraws the moving
/// glyphs at up to 60 fps while the wipe is advancing. Coda reads
/// `lyricsCursor.playbackTime` in `draw`; Aloha's playhead ticks
/// every 0.5s, so the host anchors the sampled lyric time and
/// extrapolates while playing, re-anchoring only when the sample
/// itself moves (tick, seek, pause) so unrelated parent updates
/// never rewind the wipe.
@MainActor
private final class AlohaKaraokeLineLinkTarget: NSObject {
    weak var view: AlohaKaraokeLineView?
    @objc func step(_ link: CADisplayLink) { view?.step(link) }
}

private final class AlohaKaraokeLineView: UIView {
    private var content = AlohaKaraokeLineContent()
    private var playing = false
    private var displayLink: CADisplayLink?
    private var revision: UInt = 0
    private var drawnSize = CGSize.zero
    private let linkTarget = AlohaKaraokeLineLinkTarget()
    private var anchoredTime: TimeInterval = 0
    private var anchoredAt = Date()
    private var sampledTime: TimeInterval?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // Never stretch a stale bitmap while the frame animates.
        contentMode = .topLeft
        // The wipe repaints at up to 60 fps; rasterizing the glyph
        // images, glows and gradient masks took some 40% of the
        // main thread inside the Core Animation commit. Recorded
        // here, it is drawn off it.
        layer.drawsAsynchronously = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(suspendRendering),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(resumeRendering),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        displayLink?.invalidate()
    }

    @objc private func suspendRendering() { stopDisplayLink() }

    @objc private func resumeRendering() {
        // A display link may have missed an entire line while
        // suspended. Redraw even when playback is now paused or
        // the wipe is unchanged.
        if playing { startDisplayLink() }
        setNeedsDisplay()
    }

    private var currentLyricTime: TimeInterval {
        // Extrapolate at most two playhead ticks: a buffering
        // stall (no Aloha flag reaches here) must not run the
        // wipe seconds ahead of the audio.
        playing ? anchoredTime
            + min(Date().timeIntervalSince(anchoredAt), 1)
            : anchoredTime
    }

    func update(text: String, syllables: [AlohaLyricSyllable], size: CGFloat,
                weight: Font.Weight, color: Color,
                alignment: NSTextAlignment, rounded: Bool,
                revision: UInt, playing: Bool, lyricTime: TimeInterval) {
        let typesettingChanged = content.update(
            text: text, syllables: syllables, size: size, weight: weight,
            color: UIColor(color), alignment: alignment, rounded: rounded)
        let playingChanged = playing != self.playing
        let revisionChanged = revision != self.revision
        self.revision = revision
        if playingChanged || revisionChanged || sampledTime != lyricTime {
            sampledTime = lyricTime
            anchoredTime = lyricTime
            anchoredAt = Date()
        }
        if playingChanged {
            self.playing = playing
            if playing {
                startDisplayLink()
            } else {
                stopDisplayLink()
            }
        }
        // A running display link already redraws whenever the wipe moves.
        if typesettingChanged || playingChanged || revisionChanged || !playing {
            setNeedsDisplay()
        }
    }

    static func fittedSize(text: String, size: CGFloat, weight: Font.Weight,
                           alignment: NSTextAlignment, rounded: Bool,
                           width: CGFloat?) -> CGSize? {
        let fitted = AlohaKaraokeLineContent.fittedSize(
            text: text, size: size, weight: weight,
            alignment: alignment, rounded: rounded,
            width: width.map { max(1, $0 - 16) })
        return CGSize(width: fitted.width + 16, height: fitted.height + 16)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopDisplayLink()
        } else if playing {
            startDisplayLink()
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.textMatrix = .identity
        // Core Text draws bottom-up; UIKit hands over a top-down context.
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        content.draw(in: bounds.insetBy(dx: 8, dy: 8), context: context,
                     at: currentLyricTime,
                     scale: max(2, traitCollection.displayScale))
        context.restoreGState()
    }

    private func startDisplayLink() {
        guard displayLink == nil, window != nil,
              UIApplication.shared.applicationState != .background else { return }
        linkTarget.view = self
        let link = CADisplayLink(
            target: linkTarget,
            selector: #selector(AlohaKaraokeLineLinkTarget.step(_:)))
        // The link alone sets the cadence: a second timer check
        // here dropped every callback that arrived a fraction
        // early, halving the rate.
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func step(_ link: CADisplayLink) {
        guard let dirty = content.invalidatedRect(at: currentLyricTime) else { return }
        // The renderer works bottom-up.
        let visible = CGRect(x: dirty.minX, y: bounds.height - dirty.maxY,
                             width: dirty.width, height: dirty.height)
            .intersection(bounds)
        if !visible.isEmpty { setNeedsDisplay(visible) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != drawnSize else { return }
        drawnSize = bounds.size
        setNeedsDisplay()
    }
}

/// RubySegment (Core/Models/Furigana/RubyAligner.swift:4-12).
/// Aloha lines carry no furigana, so `ruby` is always nil here;
/// the segment type stays so the typesetting below is Coda's.
private struct AlohaRubySegment: Hashable {
    let text: String
    let ruby: String?

    init(_ text: String, ruby: String? = nil) {
        self.text = text
        self.ruby = ruby
    }
}

/// RubyText.swift (DesignSystem/RubyText.swift:1-288), iOS only:
/// Core Text typesetting shared by resting word-timed lines and
/// the karaoke overlay, so a line never rewraps on activation.
/// Builds the Core Text attributed string that carries the ruby annotations.
private enum AlohaRubyAttributedString {
    struct Style {
        var size: CGFloat
        var weight: UIFont.Weight
        var color: UIColor
        var rubyColor: UIColor
        var rubyScale: CGFloat
        var alignment: NSTextAlignment
        var rounded: Bool
    }

    /// `alphas` carries one opacity per character of the base text, for the
    /// karaoke wipe. A reading follows the dimmest character it sits over, so
    /// it never lights up ahead of the kanji it belongs to.
    static func make(
        _ segments: [AlohaRubySegment], style: Style, alphas: [Double]? = nil
    ) -> NSAttributedString {
        let baseFont = font(style.size, style.weight, style.rounded)
        let rubyFont = font(style.size * style.rubyScale, .medium, style.rounded)

        // The framesetter measures the ruby: an annotated line reports a
        // taller box than the same text without it, and a wrapped line leaves
        // room for the ruby of the line below. Adding headroom on top of that
        // just leaves a dead band above the text.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = style.alignment

        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: style.color,
            .paragraphStyle: paragraph,
        ]

        let output = NSMutableAttributedString()
        var cursor = 0
        for segment in segments {
            let start = cursor
            cursor += segment.text.count
            let span = alphas.map { a in (start..<cursor).map { $0 < a.count ? a[$0] : 1 } }

            guard let ruby = segment.ruby, !ruby.isEmpty else {
                output.append(tinted(segment.text, baseAttributes, span, style.color))
                continue
            }
            // An annotated run has to stay a *single* attribute run. Core Text
            // draws the annotation once per run, so colouring 気 and 分
            // separately as the wipe passes between them repeats きぶん over
            // each of them and prises the pair apart. The run fades as a whole
            // instead, on the mean of the characters it covers.
            let level = span.map { $0.reduce(0, +) / Double(max($0.count, 1)) } ?? 1

            // `.auto` alignment spreads the reading evenly across its base,
            // which at lyric sizes reads as loose tracking: あなた over 貴方
            // comes out あ な た. Centring keeps it together.
            //
            // A reading too wide for its base still has to go somewhere, and
            // overhanging the neighbouring kana is what Japanese typesetting
            // does. Scaling it down to fit instead would keep every line at its
            // unannotated width, but the reading size would then swing with the
            // ratio: なみだ over 涙 would render two thirds the size of あじ
            // over 味, in the same line. Ruby is set at one size.
            let annotation = CTRubyAnnotationCreateWithAttributes(
                .center, .auto, .before, ruby as CFString,
                [
                    kCTFontAttributeName: rubyFont,
                    kCTForegroundColorAttributeName: style.rubyColor.faded(to: level),
                ] as CFDictionary
            )
            var attributes = baseAttributes
            attributes[.foregroundColor] = style.color.faded(to: level)
            attributes[NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)] = annotation
            output.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        return output
    }

    /// Unannotated text can be coloured character by character; splitting the
    /// run there costs nothing.
    private static func tinted(
        _ text: String, _ attributes: [NSAttributedString.Key: Any],
        _ alphas: [Double]?, _ color: UIColor
    ) -> NSAttributedString {
        let piece = NSMutableAttributedString(string: text, attributes: attributes)
        guard let alphas else { return piece }
        var location = 0
        for (index, character) in text.enumerated() {
            let length = (String(character) as NSString).length
            if index < alphas.count {
                piece.addAttribute(.foregroundColor, value: color.faded(to: alphas[index]),
                                   range: NSRange(location: location, length: length))
            }
            location += length
        }
        return piece
    }

    private static func font(
        _ size: CGFloat, _ weight: UIFont.Weight, _ rounded: Bool
    ) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard rounded, let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    /// Size the text needs when laid out no wider than `width`.
    static func fittedSize(_ string: NSAttributedString, width: CGFloat) -> CGSize {
        guard width > 0, string.length > 0 else { return .zero }
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        return CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRangeMake(0, 0), nil,
            CGSize(width: width, height: .greatestFiniteMagnitude), nil
        )
    }

    /// Draws into a context whose origin is already bottom-left.
    ///
    /// The path is pinned to the top of `rect` and allowed to run past its
    /// bottom, because Core Text keeps whole lines or none: a rect a point too
    /// short for the text drops the line entirely instead of clipping it, and
    /// an empty line is a far worse answer than a trimmed one.
    static func draw(_ string: NSAttributedString, in rect: CGRect, context: CGContext) {
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRangeMake(0, 0), nil,
            CGSize(width: rect.width, height: .greatestFiniteMagnitude), nil
        )
        let height = max(rect.height, ceil(fitted.height))
        let path = CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height)
        let frame = CTFramesetterCreateFrame(
            framesetter, CFRangeMake(0, 0), CGPath(rect: path, transform: nil), nil
        )
        CTFrameDraw(frame, context)
    }
}

/// Draws a lyric line with furigana over the kanji.
///
/// SwiftUI's `Text` has no ruby support and TextKit ignores CTRubyAnnotation,
/// so the line is drawn with Core Text inside a `Canvas`. A `Layout` wrapper
/// asks the framesetter how tall the line will be at the proposed width, which
/// keeps the view participating in normal SwiftUI sizing and wrapping.
private struct AlohaRubyText: View, Animatable {
    private var segments: [AlohaRubySegment]
    private var size: CGFloat
    private var weight: Font.Weight
    private var color: Color
    private var rubyColor: Color
    private var rubyScale: CGFloat
    private var alignment: NSTextAlignment
    private var rounded: Bool
    private var alphas: [Double]?

    init(
        segments: [AlohaRubySegment],
        size: CGFloat,
        weight: Font.Weight = .regular,
        color: Color = .primary,
        rubyColor: Color? = nil,
        rubyScale: CGFloat = 0.5,
        alignment: NSTextAlignment = .left,
        rounded: Bool = false,
        alphas: [Double]? = nil
    ) {
        self.segments = segments
        self.size = size
        self.weight = weight
        self.color = color
        self.rubyColor = rubyColor ?? color.opacity(0.75)
        self.rubyScale = rubyScale
        self.alignment = alignment
        self.rounded = rounded
        self.alphas = alphas
    }

    /// The glyphs are drawn by hand, so SwiftUI cannot interpolate them the way
    /// it does the ones inside a `Text`. Left to itself it animates the frame
    /// this view reports while the string jumps straight to its new size, and a
    /// frame shorter than one line of that string draws *nothing*: Core Text
    /// keeps whole lines or none. That is what makes a lyric blink out of
    /// existence for the length of the highlight animation. Animating the size
    /// instead rebuilds the string at every step, so the text and the space it
    /// was given are never out of step.
    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    var body: some View {
        let style = AlohaRubyAttributedString.Style(
            size: size,
            weight: weight.uiWeight,
            color: UIColor(color),
            rubyColor: UIColor(rubyColor),
            rubyScale: rubyScale,
            alignment: alignment,
            rounded: rounded
        )
        let attributed = AlohaRubyAttributedString.make(segments, style: style, alphas: alphas)

        return AlohaRubyTextLayout(attributed: attributed) {
            Canvas(rendersAsynchronously: false) { context, canvasSize in
                context.withCGContext { cgContext in
                    cgContext.saveGState()
                    cgContext.textMatrix = .identity
                    // Core Text draws bottom-up; SwiftUI hands over a top-down context.
                    cgContext.translateBy(x: 0, y: canvasSize.height)
                    cgContext.scaleBy(x: 1, y: -1)
                    AlohaRubyAttributedString.draw(
                        attributed,
                        in: CGRect(origin: .zero, size: canvasSize),
                        context: cgContext
                    )
                    cgContext.restoreGState()
                }
            }
        }
    }
}

/// `Layout` is `Sendable`, and `NSAttributedString` is not. The string is built
/// once and only ever read, so carrying it in a box is enough.
private final class AlohaAttributedBox: @unchecked Sendable {
    let string: NSAttributedString
    init(_ string: NSAttributedString) { self.string = string }
}

private struct AlohaRubyTextLayout: Layout {
    private let box: AlohaAttributedBox

    init(attributed: NSAttributedString) {
        box = AlohaAttributedBox(attributed)
    }

    func makeCache(subviews: Subviews) -> [CGFloat: CGSize] { [:] }
    func updateCache(_ cache: inout [CGFloat: CGSize], subviews: Subviews) { cache = [:] }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGFloat: CGSize]) -> CGSize {
        // No width offered means the caller wants the natural one — under
        // `fixedSize` the line must not stretch to some arbitrary default.
        let proposed = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let width = proposed ?? .greatestFiniteMagnitude
        // Layout asks several times per pass; typeset each width only once.
        let fitted: CGSize
        if let cached = cache[width] {
            fitted = cached
        } else {
            fitted = AlohaRubyAttributedString.fittedSize(box.string, width: width)
            cache[width] = fitted
        }
        return CGSize(width: proposed ?? ceil(fitted.width), height: ceil(fitted.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGFloat: CGSize]) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

private extension Font.Weight {
    var uiWeight: UIFont.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }
}

private extension UIColor {
    func faded(to level: Double) -> UIColor {
        withAlphaComponent(cgColor.alpha * CGFloat(level))
    }
}

/// LyricTimingTextAttribute.swift:8-22.
private struct AlohaLyricTimingTextAttribute: Hashable, Sendable {
    let startTime: TimeInterval
    let endTime: TimeInterval
    let syllableStartTime: TimeInterval
    let syllableEndTime: TimeInterval
    let characterIndex: Int
    let characterCount: Int
    let wordStartTime: TimeInterval
    let wordEndTime: TimeInterval
    let wordCharacterIndex: Int
    let wordCharacterCount: Int
    let usesWordTimingForLongTone: Bool
    let isWhitespace: Bool
}

private enum AlohaLyricsLongSyllableDetectionMode { case word, character }

/// LyricSyllable (Core/Player/Lyrics/LyricModels.swift:8-16):
/// one Aloha word with its resolved end (see `syllables(for:)`).
struct AlohaLyricSyllable: Identifiable, Hashable, Sendable {
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval

    var id: String {
        "\(startTime)-\(endTime)-\(text)"
    }
}

/// LyricWordSegmenter.swift:8-158.
/// Produces contiguous character ranges for lyric lift animation blocks.
/// Tokenizing each whitespace-delimited phrase separately keeps code-switched
/// lyrics covered when the system tokenizer changes languages within a line.
private enum AlohaLyricWordSegmenter {
    static func blockRanges(in text: String) -> [Range<Int>] {
        guard !text.isEmpty else { return [] }

        let textLength = text.count
        let phraseRanges = nonWhitespaceRanges(in: text)
        let segmentedRanges = phraseRanges.flatMap {
            tokenRanges(in: text, phraseRange: $0)
        }
        guard !segmentedRanges.isEmpty else {
            return [0..<textLength]
        }

        return rangesCoveringWhitespace(
            between: segmentedRanges,
            textLength: textLength
        )
    }

    private static func nonWhitespaceRanges(
        in text: String
    ) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var phraseStart: String.Index?

        for index in text.indices {
            if text[index].isWhitespace {
                if let start = phraseStart {
                    result.append(start..<index)
                    phraseStart = nil
                }
            } else if phraseStart == nil {
                phraseStart = index
            }
        }

        if let phraseStart {
            result.append(phraseStart..<text.endIndex)
        }
        return result
    }

    private static func tokenRanges(
        in text: String,
        phraseRange: Range<String.Index>
    ) -> [Range<Int>] {
        let phrase = String(text[phraseRange])
        let phraseOffset = text.distance(
            from: text.startIndex,
            to: phraseRange.lowerBound
        )
        let phraseLength = phrase.count
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = phrase

        var rawRanges: [Range<Int>] = []
        tokenizer.enumerateTokens(
            in: phrase.startIndex..<phrase.endIndex
        ) { tokenRange, _ in
            let lowerBound = phrase.distance(
                from: phrase.startIndex,
                to: tokenRange.lowerBound
            )
            let upperBound = phrase.distance(
                from: phrase.startIndex,
                to: tokenRange.upperBound
            )
            if lowerBound < upperBound {
                rawRanges.append(
                    (phraseOffset + lowerBound)..<(phraseOffset + upperBound)
                )
            }
            return true
        }

        let phraseCharacterRange =
            phraseOffset..<(phraseOffset + phraseLength)
        return rangesCoveringPunctuation(
            between: rawRanges,
            phraseRange: phraseCharacterRange
        )
    }

    private static func rangesCoveringPunctuation(
        between tokenRanges: [Range<Int>],
        phraseRange: Range<Int>
    ) -> [Range<Int>] {
        let sortedRanges = tokenRanges
            .filter {
                $0.lowerBound >= phraseRange.lowerBound
                    && $0.upperBound <= phraseRange.upperBound
            }
            .sorted { $0.lowerBound < $1.lowerBound }
        guard let firstRange = sortedRanges.first else {
            return [phraseRange]
        }

        // NLTokenizer omits punctuation. Leading punctuation joins the first
        // word; punctuation between or after words joins the preceding word.
        var result = [
            phraseRange.lowerBound..<firstRange.upperBound
        ]
        for range in sortedRanges.dropFirst() {
            guard let previous = result.last,
                  range.lowerBound >= previous.upperBound else {
                continue
            }
            result[result.count - 1] =
                previous.lowerBound..<range.lowerBound
            result.append(range)
        }

        if let last = result.last {
            result[result.count - 1] =
                last.lowerBound..<phraseRange.upperBound
        }
        return result
    }

    private static func rangesCoveringWhitespace(
        between tokenRanges: [Range<Int>],
        textLength: Int
    ) -> [Range<Int>] {
        var result: [Range<Int>] = []

        for range in tokenRanges.sorted(by: {
            $0.lowerBound < $1.lowerBound
        }) {
            guard range.lowerBound < range.upperBound else { continue }

            if let previous = result.last {
                guard range.lowerBound >= previous.upperBound else {
                    continue
                }
                result[result.count - 1] =
                    previous.lowerBound..<range.lowerBound
                result.append(range)
            } else {
                result.append(0..<range.upperBound)
            }
        }

        if let last = result.last {
            result[result.count - 1] =
                last.lowerBound..<textLength
        }
        return result
    }
}

/// TimedLyricTextBuilder.swift:8-148.
@MainActor
private enum AlohaTimedLyricTextBuilder {
    private static var cache: [[AlohaLyricSyllable]: [AlohaLyricTimingTextAttribute]] = [:]
    static func attributes(from syllables: [AlohaLyricSyllable]) -> [AlohaLyricTimingTextAttribute] {
        if let cached = cache[syllables] { return cached }
        let characters = timedCharacters(from: syllables)
        let words = wordTimings(for: characters, source: characters.map(\.text).joined())
        let result = characters.enumerated().map { index, character in
            let word = words[index]
            return AlohaLyricTimingTextAttribute(
                startTime: character.startTime, endTime: character.endTime,
                syllableStartTime: character.syllableStartTime, syllableEndTime: character.syllableEndTime,
                characterIndex: character.characterIndex, characterCount: character.characterCount,
                wordStartTime: word.startTime, wordEndTime: word.endTime,
                wordCharacterIndex: word.characterIndex, wordCharacterCount: word.characterCount,
                usesWordTimingForLongTone: word.usesWordTimingForLongTone, isWhitespace: character.isWhitespace)
        }
        if cache.count >= 256, let first = cache.keys.first { cache.removeValue(forKey: first) }
        cache[syllables] = result
        return result
    }
    private static func wordTimings(
        for characters: [TimedCharacter],
        source: String
    ) -> [WordTiming] {
        var result = characters.map { character in
            WordTiming(
                startTime: character.startTime,
                endTime: character.endTime,
                characterIndex: 0,
                characterCount: 1,
                usesWordTimingForLongTone: false
            )
        }

        for range in AlohaLyricWordSegmenter.blockRanges(in: source) {
            guard range.lowerBound >= characters.startIndex,
                  range.upperBound <= characters.endIndex,
                  range.lowerBound < range.upperBound else {
                continue
            }

            let timedIndices = range.filter {
                !characters[$0].isWhitespace
            }
            guard let startTime = timedIndices
                .map({ characters[$0].startTime })
                .min(),
                let endTime = timedIndices
                    .map({ characters[$0].endTime })
                    .max() else {
                continue
            }
            let characterPositions = Dictionary(
                uniqueKeysWithValues: timedIndices.enumerated().map {
                    ($0.element, $0.offset)
                }
            )
            let usesWordTimingForLongTone =
                timedIndices.count > 1
                    && timedIndices.allSatisfy {
                        characters[$0].isLatinLetter
                    }
            for index in range {
                result[index] = WordTiming(
                    startTime: startTime,
                    endTime: endTime,
                    characterIndex:
                        characterPositions[index]
                            ?? max(timedIndices.count - 1, 0),
                    characterCount: max(timedIndices.count, 1),
                    usesWordTimingForLongTone:
                        usesWordTimingForLongTone
                )
            }
        }
        return result
    }

    private static func timedCharacters(
        from syllables: [AlohaLyricSyllable]
    ) -> [TimedCharacter] {
        syllables.flatMap { syllable -> [TimedCharacter] in
            let characters = Array(syllable.text)
            guard !characters.isEmpty else { return [] }

            let duration = max(
                syllable.endTime - syllable.startTime,
                0
            )
            let characterDuration = duration / Double(characters.count)

            return characters.enumerated().map { entry in
                let startTime = syllable.startTime
                    + Double(entry.offset) * characterDuration
                let endTime = entry.offset == characters.count - 1
                    ? max(syllable.endTime, startTime)
                    : startTime + characterDuration
                return TimedCharacter(
                    text: String(entry.element),
                    startTime: startTime,
                    endTime: endTime,
                    syllableStartTime: syllable.startTime,
                    syllableEndTime: syllable.endTime,
                    characterIndex: entry.offset,
                    characterCount: characters.count
                )
            }
        }
    }


    struct WordTiming {
        let startTime: TimeInterval
        let endTime: TimeInterval
        let characterIndex: Int
        let characterCount: Int
        let usesWordTimingForLongTone: Bool
    }

    struct TimedCharacter {
        let text: String
        let startTime: TimeInterval
        let endTime: TimeInterval
        let syllableStartTime: TimeInterval
        let syllableEndTime: TimeInterval
        let characterIndex: Int
        let characterCount: Int

        var isWhitespace: Bool {
            text.allSatisfy(\.isWhitespace)
        }

        var isLatinLetter: Bool {
            !text.isEmpty
                && text.unicodeScalars.allSatisfy { scalar in
                    (65...90).contains(scalar.value)
                        || (97...122).contains(scalar.value)
                }
        }
    }
}

/// LyricLongToneEmphasis.swift:12-250.
/// Produces the Apple Music-style long-tone emphasis for one lyric glyph.
///
/// Glyphs share the timing of their source syllable or word, but receive
/// staggered animation starts. The final glyph enters just after the first
/// glyph passes its peak, creating a continuous swell instead of a simultaneous
/// word-scale pulse.
private enum AlohaLyricLongToneEmphasis {
    struct State {
        let isLongTone: Bool
        let envelope: Double
        let expansionAmount: Double
        let glowAmount: Double
        private let characterIndex: Int
        private let characterCount: Int

        init(
            isLongTone: Bool,
            envelope: Double,
            expansionAmount: Double,
            glowAmount: Double,
            characterIndex: Int,
            characterCount: Int
        ) {
            self.isLongTone = isLongTone
            self.envelope = envelope
            self.expansionAmount = expansionAmount
            self.glowAmount = glowAmount
            self.characterIndex = characterIndex
            self.characterCount = characterCount
        }

        static let inactive = State(
            isLongTone: false,
            envelope: 0,
            expansionAmount: 0,
            glowAmount: 0,
            characterIndex: 0,
            characterCount: 1
        )

    }

    static func state(
        playbackTime: TimeInterval,
        timing: AlohaLyricTimingTextAttribute,
        detectionMode: AlohaLyricsLongSyllableDetectionMode,
        durationThreshold: TimeInterval
    ) -> State {
        let group = timingGroup(
            for: timing,
            detectionMode: detectionMode
        )
        let duration = max(group.endTime - group.startTime, 0)
        guard qualifiesAsLongTone(
            timing: timing,
            duration: duration,
            durationThreshold: durationThreshold
        ) else {
            return .inactive
        }

        let count = max(group.characterCount, 1)
        let index = min(max(group.characterIndex, 0), count - 1)
        let staggerDelay: TimeInterval
        if count > 1 {
            staggerDelay = duration
                * Metrics.staggerSpanRatio
                * Double(index)
                / Double(count - 1)
        } else {
            staggerDelay = 0
        }

        let animationDuration = max(
            duration,
            Metrics.minimumAnimationDuration
        )
        let progress = (
            playbackTime - group.startTime - staggerDelay
        ) / animationDuration

        return State(
            isLongTone: true,
            envelope: emphasisEnvelope(progress),
            expansionAmount: expansionAmount(
                duration: duration,
                threshold: durationThreshold
            ),
            glowAmount: glowAmount(
                duration: duration,
                threshold: durationThreshold
            ),
            characterIndex: index,
            characterCount: count
        )
    }

    static func isLongTone(
        timing: AlohaLyricTimingTextAttribute,
        detectionMode: AlohaLyricsLongSyllableDetectionMode,
        durationThreshold: TimeInterval
    ) -> Bool {
        let group = timingGroup(
            for: timing,
            detectionMode: detectionMode
        )
        return qualifiesAsLongTone(
            timing: timing,
            duration: max(group.endTime - group.startTime, 0),
            durationThreshold: durationThreshold
        )
    }

    private static func qualifiesAsLongTone(
        timing: AlohaLyricTimingTextAttribute,
        duration: TimeInterval,
        durationThreshold: TimeInterval
    ) -> Bool {
        !timing.isWhitespace
            && duration >= max(durationThreshold, 0)
    }

    private static func timingGroup(
        for timing: AlohaLyricTimingTextAttribute,
        detectionMode: AlohaLyricsLongSyllableDetectionMode
    ) -> TimingGroup {
        if timing.usesWordTimingForLongTone {
            return TimingGroup(
                startTime: timing.wordStartTime,
                endTime: timing.wordEndTime,
                characterIndex: timing.wordCharacterIndex,
                characterCount: timing.wordCharacterCount
            )
        }

        return switch detectionMode {
        case .word:
            TimingGroup(
                startTime: timing.wordStartTime,
                endTime: timing.wordEndTime,
                characterIndex: timing.wordCharacterIndex,
                characterCount: timing.wordCharacterCount
            )
        case .character:
            TimingGroup(
                startTime: timing.syllableStartTime,
                endTime: timing.syllableEndTime,
                characterIndex: timing.characterIndex,
                characterCount: timing.characterCount
            )
        }
    }

    private static func emphasisEnvelope(_ value: Double) -> Double {
        let progress = unitProgress(value)
        if progress <= Metrics.peakProgress {
            return smootherStep(progress / Metrics.peakProgress)
        }
        return 1 - smootherStep(
            (progress - Metrics.peakProgress)
                / (1 - Metrics.peakProgress)
        )
    }

    private static func expansionAmount(
        duration: TimeInterval,
        threshold: TimeInterval
    ) -> Double {
        emphasisAmount(
            duration: duration,
            threshold: threshold,
            fullStrengthDuration: Metrics.fullExpansionDuration,
            minimumAmount: Metrics.minimumExpansionAmount,
            maximumAmount: Metrics.maximumExpansionAmount
        )
    }

    private static func glowAmount(
        duration: TimeInterval,
        threshold: TimeInterval
    ) -> Double {
        emphasisAmount(
            duration: duration,
            threshold: threshold,
            fullStrengthDuration: Metrics.fullGlowDuration,
            minimumAmount: Metrics.minimumGlowAmount,
            maximumAmount: Metrics.maximumGlowAmount
        )
    }

    private static func emphasisAmount(
        duration: TimeInterval,
        threshold: TimeInterval,
        fullStrengthDuration: TimeInterval,
        minimumAmount: Double,
        maximumAmount: Double
    ) -> Double {
        let minimumDuration = max(threshold, 0)
        let fullStrengthDuration = max(
            fullStrengthDuration,
            minimumDuration + 0.001
        )
        let progress = smootherStep(
            (duration - minimumDuration)
                / (fullStrengthDuration - minimumDuration)
        )
        return minimumAmount
            + (maximumAmount - minimumAmount)
                * progress
    }

    private static func smootherStep(_ value: Double) -> Double {
        let progress = unitProgress(value)
        return progress * progress * progress
            * (progress * (progress * 6 - 15) + 10)
    }

    private static func unitProgress(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

private extension AlohaLyricLongToneEmphasis {
    struct TimingGroup {
        let startTime: TimeInterval
        let endTime: TimeInterval
        let characterIndex: Int
        let characterCount: Int
    }

    enum Metrics {
        static let minimumAnimationDuration: TimeInterval = 1
        static let staggerSpanRatio = 0.55
        static let peakProgress = 0.5
        static let fullExpansionDuration: TimeInterval = 2.8
        static let minimumExpansionAmount = 0.7
        static let maximumExpansionAmount = 1.0
        static let fullGlowDuration: TimeInterval = 2.8
        static let minimumGlowAmount = 0.32
        static let maximumGlowAmount = 0.7
    }
}

/// LyricHighlightRevealProgress.swift:12-99.
/// Maps playback time to the horizontal lyric highlight front.
///
/// Regular glyphs track their timing continuously. A long-held glyph reveals
/// most of itself quickly, keeps drifting near its trailing edge, then completes
/// shortly before the next glyph. This avoids leaving a slow syllable visibly
/// split or frozen for most of its duration.
private enum AlohaLyricHighlightRevealProgress {
    static func progress(
        playbackTime: TimeInterval,
        timing: AlohaLyricTimingTextAttribute,
        detectionMode: AlohaLyricsLongSyllableDetectionMode,
        durationThreshold: TimeInterval,
        lineFinishProgressAnimationDuration: TimeInterval? = nil
    ) -> Double {
        let finishDuration = resolvedFinishDuration(
            lineFinishProgressAnimationDuration
        )
        let duration = timing.endTime - timing.startTime
        let rawProgress = playedProgress(
            playbackTime: playbackTime,
            timing: timing,
            duration: duration
        )
        let regularProgress = smootherStep(rawProgress)
        guard duration > Metrics.attackDuration + finishDuration else {
            return regularProgress
        }

        guard AlohaLyricLongToneEmphasis.isLongTone(
            timing: timing,
            detectionMode: detectionMode,
            durationThreshold: durationThreshold
        ) else {
            return regularProgress
        }

        let elapsed = max(playbackTime - timing.startTime, 0)
        let attackProgress = smootherStep(
            elapsed / Metrics.attackDuration
        )
        let releaseStartTime = timing.endTime - finishDuration
        let releaseProgress = smootherStep(
            (playbackTime - releaseStartTime) / finishDuration
        )
        return unitProgress(
            Metrics.attackContribution * attackProgress
                + Metrics.continuousContribution * rawProgress
                + Metrics.releaseContribution * releaseProgress
        )
    }

    private static func resolvedFinishDuration(
        _ duration: TimeInterval?
    ) -> TimeInterval {
        guard let duration, duration.isFinite, duration > 0 else {
            return Metrics.releaseDuration
        }
        return duration
    }

    private static func playedProgress(
        playbackTime: TimeInterval,
        timing: AlohaLyricTimingTextAttribute,
        duration: TimeInterval
    ) -> Double {
        guard playbackTime >= timing.startTime else { return 0 }
        guard playbackTime < timing.endTime else { return 1 }
        guard duration > 0 else { return 1 }
        return unitProgress(
            (playbackTime - timing.startTime) / duration
        )
    }

    private static func smootherStep(_ value: Double) -> Double {
        let progress = unitProgress(value)
        return progress * progress * progress
            * (progress * (progress * 6 - 15) + 10)
    }

    private static func unitProgress(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

private extension AlohaLyricHighlightRevealProgress {
    enum Metrics {
        static let attackDuration: TimeInterval = 0.3
        static let releaseDuration: TimeInterval = 0.16
        static let attackContribution = 0.82
        static let continuousContribution = 0.08
        static let releaseContribution = 0.1
    }
}

/// KaraokeGlyphRenderer.swift:5-291.
/// Cached strips of the original Core Text layout preserve shaping, wrapping,
/// emoji and ruby. Only compositing changes at playback cadence; no retypesetting.
@MainActor
private struct AlohaKaraokeGlyphRenderer {
    struct Tile {
        let image: CGImage
        let rect: CGRect
        let timings: [AlohaLyricTimingTextAttribute]
        /// Outside this span the glyph is wholly unsung or wholly settled.
        let begin: TimeInterval
        let finish: TimeInterval
        /// Blurred silhouette, rendered once per tile. Applying `setShadow` per
        /// frame made Core Graphics run a CPU Gaussian blur on the main thread.
        let glow = GlowCache()

        init(image: CGImage, rect: CGRect, timings: [AlohaLyricTimingTextAttribute]) {
            self.image = image
            self.rect = rect
            self.timings = timings
            begin = timings.map { min($0.startTime, $0.syllableStartTime, $0.wordStartTime) }.min() ?? 0
            finish = timings.map { timing in
                let span = max(timing.wordEndTime - timing.wordStartTime,
                               timing.syllableEndTime - timing.syllableStartTime, 0)
                return max(timing.endTime, timing.syllableEndTime, timing.wordEndTime) + span * 0.55 + 1
            }.max() ?? 0
        }

        func phase(at time: TimeInterval, reduced: Bool) -> AlohaKaraokeGlyphVisualState.State {
            if timings.isEmpty { return .init(reveal: 1, lift: 0, emphasis: 0, glow: 0) }
            if time < begin { return .init(reveal: 0, lift: 0, emphasis: 0, glow: 0) }
            if time > finish { return .init(reveal: 1, lift: reduced ? 0 : 1, emphasis: 0, glow: 0) }
            let states = timings.map { AlohaKaraokeGlyphVisualState.state(timing: $0, at: time) }
            return .init(
                reveal: states.map(\.reveal).reduce(0, +) / Double(states.count),
                lift: reduced ? 0 : (states.map(\.lift).max() ?? 0),
                emphasis: reduced ? 0 : (states.map(\.emphasis).max() ?? 0),
                glow: reduced ? 0 : (states.map(\.glow).max() ?? 0)
            )
        }
    }
    /// Lazily built, shared by reference so tiles stay immutable values.
    final class GlowCache {
        struct Glow { let image: CGImage; let rect: CGRect }
        private var built = false
        private var value: Glow?

        func glow(for tile: Tile, blur: CGFloat, scale: CGFloat) -> Glow? {
            if built { return value }
            built = true
            let pad = ceil(blur * 1.5 * scale)
            let width = Int(ceil(tile.rect.width * scale) + pad * 2)
            let height = Int(ceil(tile.rect.height * scale) + pad * 2)
            guard width > 0, height > 0, width < 8192, height < 8192,
                  let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            // Drawn in place: Core Graphics culls off-canvas draws together with
            // their shadow. The glyph ink is covered by the white glyph drawn
            // on top, or masked with it by the wipe.
            bitmap.setShadow(offset: .zero, blur: blur * scale, color: CGColor(gray: 1, alpha: 1))
            bitmap.draw(tile.image, in: CGRect(x: pad, y: pad, width: CGFloat(tile.image.width),
                                               height: CGFloat(tile.image.height)))
            guard let image = bitmap.makeImage() else { return nil }
            let inset = pad / scale
            value = Glow(image: image, rect: tile.rect.insetBy(dx: -inset, dy: -inset))
            return value
        }
    }

    private var lastPhases: [SIMD4<Int16>] = []
    private var cachedScale: CGFloat = 0
    private var tiles: [Tile] = []
    private var cachedBounds: CGRect = .null
    private var attributed: NSAttributedString?
    private var timing: [AlohaLyricTimingTextAttribute] = []
    private var ranges: [NSRange] = []
    private var size: CGFloat = 0

    mutating func update(text: String, words: [AlohaLyricSyllable], segments: [AlohaRubySegment],
                         style: AlohaRubyAttributedString.Style) {
        attributed = AlohaRubyAttributedString.make(segments, style: style)
        size = style.size
        cachedBounds = .null
        tiles = []
        let source = AlohaTimedLyricTextBuilder.attributes(from: words)
        // Word sources routinely differ from line text only by spaces or
        // punctuation placement. Exact equality used to discard every
        // timing, lighting whole line at once. Align non-whitespace
        // characters sequentially; whitespace inherits neighbour timing.
        let sourceChars = Array(words.map(\.text).joined())
        var aligned: [AlohaLyricTimingTextAttribute?] = Array(repeating: nil, count: text.count)
        var si = 0
        for (ti, ch) in text.enumerated() {
            if ch.isWhitespace { continue }
            while si < sourceChars.count, sourceChars[si].isWhitespace { si += 1 }
            guard si < source.count else { break }
            aligned[ti] = source[si]; si += 1
        }
        if source.isEmpty {
            timing = []
        } else {
            var last = source.first
            timing = aligned.map { item in
                if let item { last = item; return item }
                return last ?? source[0]
            }
        }
        ranges = []
        var location = 0
        for segment in segments {
            // Keep a ruby annotation and its base together to avoid tearing readings.
            let pieces = segment.ruby == nil ? segment.text.map(String.init) : [segment.text]
            for piece in pieces {
                let length = (piece as NSString).length
                ranges.append(NSRange(location: location, length: length))
                location += length
            }
        }
    }

    /// Union of the glyphs whose visible state moved since the last call. Only
    /// these need repainting; nil when the frame would be identical.
    mutating func invalidatedRect(at time: TimeInterval) -> CGRect? {
        let reduced = UIAccessibility.isReduceMotionEnabled
        let phases = tiles.map { tile in
            let state = tile.phase(at: time, reduced: reduced)
            return SIMD4<Int16>([state.reveal, state.lift, state.emphasis, state.glow]
                .map { Int16(($0 * 128).rounded()) })
        }
        guard lastPhases.count == phases.count else {
            lastPhases = phases
            return tiles.isEmpty ? nil : cachedBounds.insetBy(dx: -size, dy: -size)
        }
        var dirty = CGRect.null
        for index in phases.indices where phases[index] != lastPhases[index] {
            dirty = dirty.union(paintedRect(tiles[index]))
        }
        lastPhases = phases
        return dirty.isNull ? nil : dirty.integral
    }

    /// Covers the glyph with its lift, swell and glow.
    private func paintedRect(_ tile: Tile) -> CGRect {
        tile.rect.insetBy(dx: -(size * 0.38 + tile.rect.width * 0.04 + 2),
                          dy: -(size * 0.37 + tile.rect.height * 0.04 + 2))
    }

    mutating func draw(in bounds: CGRect, context: CGContext, at time: TimeInterval, scale tileScale: CGFloat = 2) {
        guard let attributed, bounds.width > 0, bounds.height > 0 else { return }
        if cachedBounds != bounds || cachedScale != tileScale {
            cachedBounds = bounds
            cachedScale = tileScale
            lastPhases = []
            tiles = makeTiles(attributed, bounds: bounds, scale: tileScale)
        }
        guard !tiles.isEmpty else {
            AlohaRubyAttributedString.draw(attributed, in: bounds, context: context)
            return
        }
        let reduced = UIAccessibility.isReduceMotionEnabled
        let clip = context.boundingBoxOfClipPath
        for tile in tiles where paintedRect(tile).intersects(clip) {
            let state = tile.phase(at: time, reduced: reduced)
            context.saveGState()
            let scale = 1 + CGFloat(state.emphasis) * 0.075
            context.translateBy(x: tile.rect.midX, y: tile.rect.midY + CGFloat(state.lift) * size * 0.065)
            context.scaleBy(x: scale, y: scale)
            let rect = CGRect(x: -tile.rect.width / 2, y: -tile.rect.height / 2,
                              width: tile.rect.width, height: tile.rect.height)
            context.setAlpha(0.28)
            context.draw(tile.image, in: rect)
            if state.reveal > 0 {
                let glow = state.glow > 0.004
                    ? tile.glow.glow(for: tile, blur: size * 0.24, scale: tileScale) : nil
                // Glow rect in the same translated/scaled space as `rect`.
                let glowRect = glow.map {
                    CGRect(x: $0.rect.minX - tile.rect.midX, y: $0.rect.minY - tile.rect.midY,
                           width: $0.rect.width, height: $0.rect.height)
                }
                if state.reveal >= 1 {
                    if let glow, let glowRect {
                        context.setAlpha(CGFloat(state.glow * 0.65))
                        context.draw(glow.image, in: glowRect)
                    }
                    context.setAlpha(1)
                    context.draw(tile.image, in: rect)
                } else {
                    // The layer is composited with the alpha current at begin:
                    // reset it from the 0.28 unsung ink first.
                    context.setAlpha(1)
                    // Bounded: an open-ended layer covers the whole line per glyph.
                    context.beginTransparencyLayer(in: glowRect ?? rect, auxiliaryInfo: nil)
                    if let glow, let glowRect {
                        context.setAlpha(CGFloat(state.glow * 0.65))
                        context.draw(glow.image, in: glowRect)
                    }
                    context.setAlpha(1)
                    context.draw(tile.image, in: rect)
                    context.setBlendMode(.destinationIn)
                    let feather = min(rect.width * 0.45, size * 0.22)
                    let front = rect.minX - feather + (rect.width + 2 * feather) * state.reveal
                    context.drawLinearGradient(Self.wipeGradient,
                        start: CGPoint(x: front - feather, y: 0), end: CGPoint(x: front + feather, y: 0),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    context.endTransparencyLayer()
                }
            }
            context.restoreGState()
        }
    }

    private static let wipeGradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceGray(),
        colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)] as CFArray,
        locations: [0, 1])!

    private func makeTiles(_ string: NSAttributedString, bounds: CGRect, scale: CGFloat) -> [Tile] {
        let fitted = AlohaRubyAttributedString.fittedSize(string, width: bounds.width)
        let height = max(bounds.height, ceil(fitted.height))
        let width = bounds.width
        guard width.isFinite, height.isFinite, width < 8192, height < 16384,
              let bitmap = CGContext(data: nil, width: Int(ceil(width * scale)), height: Int(ceil(height * scale)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.textMatrix = .identity
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        let frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0),
            CGPath(rect: CGRect(x: 0, y: 0, width: width, height: height), transform: nil), nil)
        CTFrameDraw(frame, bitmap)
        guard let image = bitmap.makeImage() else { return [] }
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), &origins)
        var characterRanges: [NSRange] = []
        var offset = 0
        for character in string.string {
            let length = String(character).utf16.count
            characterRanges.append(NSRange(location: offset, length: length))
            offset += length
        }
        var result: [Tile] = []
        var top = height
        for (index, line) in lines.enumerated() {
            let origin = origins[index]
            var descent: CGFloat = 0
            CTLineGetTypographicBounds(line, nil, &descent, nil)
            let bottom = index == lines.count - 1 ? 0 : max(0, origin.y - descent - 1)
            let lineRange = CTLineGetStringRange(line)
            let nsLine = NSRange(location: lineRange.location, length: lineRange.length)
            for range in ranges {
                let intersection = NSIntersectionRange(range, nsLine)
                guard intersection.length > 0,
                      !(string.string as NSString).substring(with: intersection).allSatisfy(\.isWhitespace) else { continue }
                let first = CTLineGetOffsetForStringIndex(line, intersection.location, nil) + origin.x
                let last = CTLineGetOffsetForStringIndex(line, NSMaxRange(intersection), nil) + origin.x
                let left = max(0, floor(min(first, last) * scale))
                let right = min(CGFloat(image.width), ceil(max(first, last) * scale))
                let crop = CGRect(x: left, y: floor((height - top) * scale),
                                  width: right - left, height: ceil((top - bottom) * scale))
                guard crop.width > 0, crop.height > 0, let piece = image.cropping(to: crop) else { continue }
                let indices = characterRanges.indices.filter {
                    NSIntersectionRange(characterRanges[$0], intersection).length > 0
                }
                let times = indices.compactMap { $0 < timing.count ? timing[$0] : nil }
                result.append(Tile(image: piece,
                    rect: CGRect(x: bounds.minX + crop.minX / scale, y: bounds.maxY - crop.maxY / scale,
                                 width: crop.width / scale, height: crop.height / scale), timings: times))
            }
            top = bottom
        }
        return result
    }
}

/// Timing is absolute: pause and seek never leave an independent animation running.
private enum AlohaKaraokeGlyphVisualState {
    struct State {
        let reveal: Double
        let lift: Double
        let emphasis: Double
        let glow: Double
    }

    static func state(timing: AlohaLyricTimingTextAttribute, at time: TimeInterval) -> State {
        guard !timing.isWhitespace else { return State(reveal: time >= timing.startTime ? 1 : 0, lift: 0, emphasis: 0, glow: 0) }
        let reveal = AlohaLyricHighlightRevealProgress.progress(playbackTime: time, timing: timing,
            detectionMode: .character, durationThreshold: 0.95)
        let progress = min(1, max(0, (time - timing.startTime) / max(0.001, timing.endTime - timing.startTime + 0.32)))
        let lift = progress * progress * (3 - 2 * progress)
        let emphasis = AlohaLyricLongToneEmphasis.state(playbackTime: time, timing: timing,
            detectionMode: .character, durationThreshold: 0.95)
        let attack = min(1, max(0, (time - timing.startTime) / 0.12))
        let tail = min(1, max(0, 1 - (time - timing.endTime) / 0.55))
        return State(reveal: reveal, lift: lift,
                     emphasis: emphasis.envelope * emphasis.expansionAmount,
                     glow: max(emphasis.envelope * emphasis.glowAmount, attack * tail * 0.48))
    }
}

/// LyricScrollGeometry (AppleMusicLyricsColumn.swift:532-544).
private final class AlohaLyricScrollGeometry: ObservableObject {
    var measured: [Int: CGRect] = [:]
    var mounted: Set<Int> = []
    var frames: [Int: CGRect] { measured.filter { mounted.contains($0.key) } }
    /// The line the column last moved to. Read back within one update,
    /// where `@State` may still hold the old value.
    var followedIndex: Int?
    var offset: CGFloat?
    @Published var movingOffset: CGFloat?
    /// Last playhead sample, for external-seek detection.
    var sampledTime: TimeInterval?
    var sampledAt: Date?
    var sampledPlaying = false
    /// A detected seek already restored the scroll; the paired
    /// active-index change must not follow again.
    var seekRestored = false
}

/// LyricScrollMovement (AppleMusicLyricsColumn.swift:547-592, iOS).
private struct AlohaLyricScrollMovement {
    let id = UUID()
    let duration: TimeInterval
    private struct Row {
        let initialOffset: CGFloat
        let lag: CGFloat
    }

    func hasArrived(at offset: CGFloat) -> Bool {
        (origin > destination ? offset - destination : destination - offset) <= 0.5
    }

    private let origin: CGFloat
    private let destination: CGFloat
    private let rows: [Int: Row]
    let animation: Animation

    init(
        origin: CGFloat, destination: CGFloat, rows: [Int], delayStep: TimeInterval,
        spring: AlohaLyricScrollSpring, maximumDuration: TimeInterval?,
        initialOffset: (Int) -> CGFloat
    ) {
        self.origin = origin
        self.destination = destination
        self.rows = Dictionary(uniqueKeysWithValues: rows.enumerated().map { order, index in
            let delay = Double(max(order - 1, 0)) * delayStep
            return (index, Row(initialOffset: initialOffset(index),
                               lag: min(delay / spring.duration, 0.8)))
        })
        let fullDuration = spring.duration + Double(max(rows.count - 2, 0)) * delayStep
        let duration = min(fullDuration, maximumDuration ?? fullDuration)
        self.duration = duration
        animation = spring.animation(duration: duration)
    }

    func offset(for index: Int, scrollOffset: CGFloat?) -> CGFloat {
        guard let row = rows[index], let scrollOffset else { return 0 }
        let distance = origin - destination
        let progress = min(max((origin - scrollOffset) / distance, 0), 1)
        guard progress > 0 else { return row.initialOffset }
        guard progress < 1 else { return 0 }
        // Remap native progress so trailing rows start slower and catch up.
        let rowProgress = progress * progress / (progress + row.lag * (1 - progress))
        return distance * (progress - rowProgress) + row.initialOffset * (1 - rowProgress)
    }
}

/// LyricScrollSpring (AppleMusicLyricsColumn.swift:596-625): MeloX's
/// line-change and timed-word spring parameters.
private struct AlohaLyricScrollSpring {
    static let lineChange = Self(frequency: 10, dampingRatio: 0.9)

    private let attenuation: Double
    private let frequency: Double
    let duration: TimeInterval

    private init(frequency: Double, dampingRatio: Double) {
        self.frequency = frequency
        attenuation = frequency * dampingRatio
        let oscillation = frequency * sqrt(1 - dampingRatio * dampingRatio)
        let envelope = hypot(1, attenuation / oscillation)
        duration = log(envelope / 0.005) / attenuation
    }

    static func timedWord(gap: TimeInterval) -> Self {
        guard gap.isFinite else { return .lineChange }
        let progress = min(max((gap - 0.20) / 0.55, 0), 1)
        let period = 0.48 + progress * 0.27
        return Self(frequency: 2 * .pi / period, dampingRatio: 0.90 - progress * 0.12)
    }

    func animation(duration: TimeInterval) -> Animation {
        let speed = self.duration / duration
        let scaledFrequency = frequency * speed
        return .interpolatingSpring(
            mass: 1, stiffness: scaledFrequency * scaledFrequency,
            damping: 2 * attenuation * speed
        )
    }
}

/// LyricScrollPosition (AppleMusicLyricsColumn.swift:627-638).
private struct AlohaLyricScrollPosition: ViewModifier {
    let index: Int
    let movement: AlohaLyricScrollMovement?
    @ObservedObject var geometry: AlohaLyricScrollGeometry

    func body(content: Content) -> some View {
        let offset = movement?.offset(for: index, scrollOffset: geometry.movingOffset) ?? 0
        content
            .offset(y: offset)
            .animation(nil, value: offset)
    }
}

/// LyricsScrollTracking (LyricsScrollTracking.swift:11-84): keeps
/// `isUserScrolling` true while scrolling by hand and for 3s after
/// rest; scroll phases on iOS 18+, DragGesture fallback below.
private struct AlohaLyricsScrollTracking: ViewModifier {
    @Binding var isUserScrolling: Bool
    let onResume: () -> Void

    @State private var resumeTask: Task<Void, Never>?

    private static let holdDuration: Duration = .seconds(3)

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 18, *) {
                content.onScrollPhaseChange { _, phase in
                    switch phase {
                    case .interacting, .decelerating:
                        resumeTask?.cancel()
                        isUserScrolling = true
                    case .tracking:
                        // A touch that may still turn out to be a tap on a
                        // line, so it only holds a scroll already under way.
                        if isUserScrolling { resumeTask?.cancel() }
                    case .idle, .animating:
                        if isUserScrolling { scheduleResume() }
                    @unknown default:
                        break
                    }
                }
            } else {
                content.simultaneousGesture(
                    DragGesture().onChanged { _ in
                        isUserScrolling = true
                        scheduleResume()
                    }.onEnded { _ in
                        scheduleResume()
                    }
                )
            }
        }
        .onPreferenceChange(AlohaLyricsScrollOffset.self) { _ in
            // Inertia is still manual browsing: count the three seconds
            // from the last actual movement.
            if isUserScrolling { scheduleResume() }
        }
        .onDisappear {
            resumeTask?.cancel()
            isUserScrolling = false
        }
    }

    private func scheduleResume() {
        resumeTask?.cancel()
        resumeTask = Task { @MainActor in
            try? await Task.sleep(for: Self.holdDuration)
            guard !Task.isCancelled else { return }
            guard isUserScrolling else { return }
            isUserScrolling = false
            onResume()
        }
    }
}

private extension View {
    func alohaLyricsScrollTracking(
        isUserScrolling: Binding<Bool>,
        onResume: @escaping () -> Void = {}
    ) -> some View {
        modifier(AlohaLyricsScrollTracking(
            isUserScrolling: isUserScrolling, onResume: onResume))
    }
}

/// LyricsScrollOffset (LyricsScrollTracking.swift:88-96).
private struct AlohaLyricsScrollOffset: PreferenceKey {
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// LyricsScrollInterfaceVisibilityTracker
/// (Core/Player/Lyrics/LyricsScrollInterfaceVisibilityTracker
/// .swift:5-33): any scroll back toward the top (negative
/// offset delta, finger swiping down) reveals hidden controls
/// at once; scrolling up hides them only after the cumulative
/// downward offset passes the threshold.
private struct AlohaLyricsScrollInterfaceVisibilityTracker {
    private var downwardDistance: CGFloat = 0
    private var isInterfaceVisible = true

    mutating func begin(isInterfaceVisible: Bool) {
        downwardDistance = 0
        self.isInterfaceVisible = isInterfaceVisible
    }

    mutating func update(offsetDelta: CGFloat, hideThreshold: CGFloat) -> Bool? {
        guard offsetDelta.isFinite, hideThreshold.isFinite else { return nil }
        if offsetDelta < 0 {
            downwardDistance = 0
            guard !isInterfaceVisible else { return nil }
            isInterfaceVisible = true
            return true
        }
        guard offsetDelta > 0, isInterfaceVisible else { return nil }
        downwardDistance += offsetDelta
        guard downwardDistance >= max(hideThreshold, 1) else { return nil }
        downwardDistance = 0
        isInterfaceVisible = false
        return false
    }

    mutating func end() {
        downwardDistance = 0
    }
}

/// LyricsInterfaceScrollObserver (AppleMusicLyricsColumn
/// .swift:645-755): bridges normalized scroll-offset tracking
/// to iOS 16. Observing the existing scroll view avoids an
/// extra recognizer competing with lyric taps. The interface's
/// `isVisible` / `onVisibilityChange` arrive as plain
/// properties, matching how this column already receives
/// `controlsVisible` / `onBlankTap` for the interface's
/// `isVisible` / `onInteraction` (:18-23).
private struct AlohaLyricsInterfaceScrollObserver: UIViewRepresentable {
    let isVisible: Bool
    let onVisibilityChange: (Bool) -> Void

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.isVisible = isVisible
        view.onVisibilityChange = onVisibilityChange
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        if view.isVisible != isVisible {
            view.tracker.begin(isInterfaceVisible: isVisible)
        }
        view.isVisible = isVisible
        view.onVisibilityChange = onVisibilityChange
        view.connect()
    }

    static func dismantleUIView(_ view: Probe, coordinator: ()) {
        view.disconnect()
    }

    final class Probe: UIView {
        var isVisible = true
        var onVisibilityChange: ((Bool) -> Void)?
        private var lastViewportSize = CGSize.zero
        var tracker = AlohaLyricsScrollInterfaceVisibilityTracker()
        private weak var scrollView: UIScrollView?
        private var observation: NSKeyValueObservation?
        private var lastOffset: CGFloat = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { disconnect() } else { connect() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            connect()
        }

        func connect() {
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let scroll = view as? UIScrollView {
                    guard scrollView !== scroll else { return }
                    disconnect()
                    scrollView = scroll
                    lastOffset = normalizedOffset(scroll)
                    lastViewportSize = scroll.bounds.size
                    scroll.panGestureRecognizer.addTarget(self, action: #selector(didPan(_:)))
                    observation = scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                        self?.didScroll(scroll)
                    }
                    return
                }
                ancestor = view.superview
            }
        }

        func disconnect() {
            scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(didPan(_:)))
            observation = nil
            scrollView = nil
            tracker.end()
        }

        private func normalizedOffset(_ scroll: UIScrollView) -> CGFloat {
            let insets = scroll.adjustedContentInset
            let maximum = max(scroll.contentSize.height + insets.top + insets.bottom - scroll.bounds.height, 0)
            return min(max(scroll.contentOffset.y + insets.top, 0), maximum)
        }

        @objc private func didPan(_ gesture: UIPanGestureRecognizer) {
            if gesture.state == .began, let scrollView {
                lastOffset = normalizedOffset(scrollView)
                tracker.begin(isInterfaceVisible: isVisible)
            } else if gesture.state == .cancelled || gesture.state == .failed {
                tracker.end()
            }
        }

        private func didScroll(_ scroll: UIScrollView) {
            let offset = normalizedOffset(scroll)
            guard lastViewportSize == scroll.bounds.size else {
                lastViewportSize = scroll.bounds.size
                lastOffset = offset
                return
            }
            let delta = offset - lastOffset
            lastOffset = offset
            // Retain manual browsing through inertia. Automatic
            // following and edge rubber-banding cannot hide or reveal controls.
            guard scroll.isDragging || scroll.isDecelerating else {
                tracker.end()
                return
            }
            if let visible = tracker.update(offsetDelta: delta, hideThreshold: 200) {
                onVisibilityChange?(visible)
            }
        }
    }
}

// MARK: - Split geometry (NowPlayingSplitGeometry.swift)

/// Shared bounds for the split player, measured inside system
/// safe areas (NowPlayingSplitGeometry.swift:4-40).
private struct AlohaSplitGeometry: Equatable {
    let size: CGSize
    let reservedLeftHeight: CGFloat
    /// Phone landscape sits closer to its wider handle.
    var handleWidth: CGFloat = 44
    var handleToContentSpacing: CGFloat = 32
    var preferredHorizontalInset: CGFloat? = nil
    /// Set by `AlohaSplitColumnPlan`, which solves the inset
    /// together with the cover and control sizes.
    var fixedHorizontalInset: CGFloat? = nil

    static let handleHeight: CGFloat = 5
    var verticalInset: CGFloat { 8 }
    var top: CGFloat { verticalInset + Self.handleHeight + handleToContentSpacing }
    var contentHeight: CGFloat { max(0, size.height - top - verticalInset) }
    // The shared visual handle is centred; its leading edge is the divider.
    var halfWidth: CGFloat { max(0, (size.width - handleWidth) * 0.5) }
    var horizontalInset: CGFloat {
        if let fixedHorizontalInset { return min(halfWidth * 0.5, fixedHorizontalInset) }
        let preferred = preferredHorizontalInset ?? min(40, max(24, size.width * 0.03))
        // Increase the equal side margins when a short viewport
        // limits the square cover.
        let availableCoverHeight = max(0, contentHeight - reservedLeftHeight)
        return min(halfWidth * 0.5, max(preferred, (halfWidth - availableCoverHeight) * 0.5))
    }
    var playerWidth: CGFloat { max(0, halfWidth - horizontalInset * 2) }
    var panelWidth: CGFloat { max(0, size.width - halfWidth - horizontalInset) }
}

/// Left column of the iPad split player, solved for the whole
/// viewport (NowPlayingSplitGeometry.swift:42-171, volume
/// always shown on iOS): cover, controls and gaps scale
/// together; leftover height is shared between the inner gaps
/// (capped) and equal space above/below, centring the block
/// between handle and footer.
private struct AlohaSplitColumnPlan: Equatable {
    static let referenceCover: CGFloat = 420
    static let minimumScale: CGFloat = 0.9
    static let maximumScale: CGFloat = 1.2
    static let baseMetadataHeight: CGFloat = 56
    static let baseProgressHeight: CGFloat = 52
    static let baseTransportHeight: CGFloat = 64
    static let baseVolumeHeight: CGFloat = 32
    static let baseArtworkGap: CGFloat = 32
    static let baseMetadataGap: CGFloat = 12
    static let baseProgressGap: CGFloat = 12
    static let baseTransportGap: CGFloat = 25
    static let footerHeight: CGFloat = 44
    static let minimumFooterGap: CGFloat = 16
    static let comfortableSurplus: CGFloat = 40
    static let gapSurplusShare: CGFloat = 0.35
    static let maximumGapGrowth: CGFloat = 0.5

    let geometry: AlohaSplitGeometry
    let coverSize: CGFloat
    let scale: CGFloat
    let metadataHeight: CGFloat
    let progressHeight: CGFloat
    let transportHeight: CGFloat
    let volumeHeight: CGFloat
    let artworkGap: CGFloat
    let metadataGap: CGFloat
    let progressGap: CGFloat
    let transportGap: CGFloat
    let topPadding: CGFloat
    let footerGap: CGFloat
    /// Short landscape (Duo outer): volume row and the left
    /// footer give way so cover + controls fit the height,
    /// as Coda's plan hides volume on short windows
    /// (NowPlayingSplitGeometry.swift, allowsHidingVolume).
    let showsVolume: Bool
    let showsLeftFooter: Bool
    private let controlsWidthValue: CGFloat

    var footerHeight: CGFloat { Self.footerHeight }
    var controlsWidth: CGFloat { controlsWidthValue }

    init(size: CGSize, metadataHeight: CGFloat = Self.baseMetadataHeight) {
        let base = AlohaSplitGeometry(size: size, reservedLeftHeight: 0,
                                     handleToContentSpacing: 16)
        let content = base.contentHeight
        let half = base.halfWidth
        let preferredInset = min(40, max(24, size.width * 0.03))
        let minimumInset = min(preferredInset, max(32, size.width * 0.03))

        // Compact when the content height cannot carry the
        // iPad column at its minimum scale with a usable
        // cover (Duo outer landscape).
        let compact = content < 520
        func stack(_ s: CGFloat) -> CGFloat {
            let rows = metadataHeight + Self.baseProgressHeight
                + Self.baseTransportHeight
                + (compact ? 0 : Self.baseVolumeHeight)
            let gaps = Self.baseArtworkGap + Self.baseMetadataGap
                + Self.baseProgressGap
                + (compact ? 0 : Self.baseTransportGap)
            let gapScale = compact ? s * 0.45 : s
            return rows * s + gaps * gapScale
                + (compact ? 8 : Self.minimumFooterGap) + Self.footerHeight
        }
        func clampScale(_ cover: CGFloat) -> CGFloat {
            if compact {
                return min(0.78, max(0.58, content / 430))
            }
            return min(Self.maximumScale, max(Self.minimumScale, cover / Self.referenceCover))
        }
        func cover(scale s: CGFloat) -> CGFloat {
            let heightLimit = content - stack(s)
            let preferred = min(half - preferredInset * 2, heightLimit)
            // Grow into the leftover height beyond a comfortable margin.
            let growth = max(0, heightLimit - preferred - Self.comfortableSurplus)
            let widest = half - minimumInset * 2
            return max(0, min(widest, heightLimit, preferred + growth))
        }
        // Cover and scale depend on each other; the loop
        // contracts quickly.
        var s: CGFloat = 1
        var c: CGFloat = 0
        for _ in 0..<8 {
            c = cover(scale: s)
            s = clampScale(c)
        }
        let coverSize = cover(scale: s)
        let surplus = max(0, content - coverSize - stack(s))
        let baseGaps = (Self.baseArtworkGap + Self.baseMetadataGap
            + Self.baseProgressGap
            + (compact ? 0 : Self.baseTransportGap))
            * (compact ? s * 0.45 : s)
        let gapGrowth = baseGaps > 0
            ? min(surplus * Self.gapSurplusShare,
                  baseGaps * Self.maximumGapGrowth) / baseGaps : 0
        let gapScale = (compact ? s * 0.45 : s) * (1 + gapGrowth)
        let remaining = surplus - baseGaps * gapGrowth

        self.geometry = AlohaSplitGeometry(
            size: size, reservedLeftHeight: 0, handleToContentSpacing: 16,
            fixedHorizontalInset: 24)
        self.coverSize = coverSize
        self.scale = s
        self.metadataHeight = metadataHeight * s
        self.progressHeight = Self.baseProgressHeight * s
        self.transportHeight = Self.baseTransportHeight * s
        self.volumeHeight = compact ? 0 : Self.baseVolumeHeight * s
        self.artworkGap = Self.baseArtworkGap * gapScale
        self.metadataGap = Self.baseMetadataGap * gapScale
        self.progressGap = Self.baseProgressGap * gapScale
        self.transportGap = compact ? 0 : Self.baseTransportGap * gapScale
        self.topPadding = remaining * 0.5
        self.footerGap = (compact ? 8 : Self.minimumFooterGap) + remaining * 0.5
        self.showsVolume = !compact
        self.showsLeftFooter = true
        // Jack 2026-12-21: controls span the left column in
        // every landscape; progress, transport and footer
        // share this width instead of the narrower
        // height-limited cover width, and the cover centres
        // within it. The leading margin matches the right
        // column's trailing inset (geometry.horizontalInset,
        // 24pt) so the outer margins align, keeping the 8pt
        // gap to the divider.
        self.controlsWidthValue = max(
            0, half - min(half * 0.5, 24) - 8)
    }
}

// MARK: - Artwork swipe (NowPlayingArtworkSwipe.swift)

/// The artwork card that skips tracks with a horizontal swipe:
/// left for the next song, right for the previous one; a tap
/// still opens the album. UIKit recognizers rather than a
/// SwiftUI DragGesture: the pan only begins when mostly
/// horizontal, so a vertical drag still reaches the sheet's
/// swipe-to-dismiss.
private struct AlohaCodaArtworkSwipe<Content: View>: View {
    var gesturesEnabled = true
    let cardWidth: CGFloat
    let canGoPrevious: Bool
    let onOpen: (() -> Void)?
    let onPrevious: () -> Void
    let onNext: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var isSettling = false

    var body: some View {
        content()
            .overlay {
                if gesturesEnabled {
                AlohaArtworkSwipeGestureSurface(
                    isEnabled: !isSettling,
                    onTap: onOpen,
                    onChanged: dragChanged,
                    onEnded: dragEnded)
                .accessibilityHidden(true)
                }
            }
            .scaleEffect(1 - min(0.06, abs(offset) / max(cardWidth, 1) * 0.08))
            .opacity(Double(max(0, 1 - abs(offset) / max(cardWidth * 1.15, 1))))
            .offset(x: offset)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(onOpen == nil ? [] : .isButton)
            .accessibilityAction { onOpen?() }
            .accessibilityAction(named: Text(L.string("player.next"))) { onNext() }
            .accessibilityAction(named: Text(L.string("player.previous"))) {
                if canGoPrevious { onPrevious() }
            }
    }

    private var travel: CGFloat { cardWidth + 80 }

    private func dragChanged(_ dx: CGFloat) {
        guard !isSettling else { return }
        // No previous song: resist like a scroll view at its edge.
        offset = dx > 0 && !canGoPrevious ? dx * 0.3 : dx
    }

    private func dragEnded(_ dx: CGFloat, _ vx: CGFloat) {
        guard !isSettling else { return }
        let projected = dx + vx * 0.2
        let threshold = min(110, cardWidth * 0.3)
        let commits = dx != 0
            && (abs(dx) > threshold
                || (abs(projected) > cardWidth * 0.55 && (vx < 0) == (dx < 0)))
        let direction: CGFloat = dx < 0 ? -1 : 1
        guard commits, direction < 0 || canGoPrevious else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                offset = 0
            }
            return
        }
        let action = direction < 0 ? onNext : onPrevious
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isSettling = true
        if reduceMotion {
            action()
            withAnimation(.easeOut(duration: 0.2)) { offset = 0 }
            isSettling = false
            return
        }
        let outDuration = 0.18
        withAnimation(.easeIn(duration: outDuration)) {
            offset = direction * travel
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + outDuration) {
            action()
            var jump = Transaction()
            jump.disablesAnimations = true
            withTransaction(jump) { offset = -direction * travel }
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.46, dampingFraction: 0.86)) {
                    offset = 0
                }
                isSettling = false
            }
        }
    }
}

/// Tap and horizontal pan recognizers over the artwork card.
private struct AlohaArtworkSwipeGestureSurface: UIViewRepresentable {
    var isEnabled: Bool
    var onTap: (() -> Void)?
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:)))
        tap.require(toFail: pan)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: AlohaArtworkSwipeGestureSurface

        init(parent: AlohaArtworkSwipeGestureSurface) { self.parent = parent }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, parent.isEnabled else { return }
            parent.onTap?()
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            // Window coordinates: the card itself moves with the finger.
            let dx = gesture.translation(in: nil).x
            switch gesture.state {
            case .changed:
                parent.onChanged(dx)
            case .ended:
                parent.onEnded(dx, gesture.velocity(in: nil).x)
            case .cancelled, .failed:
                parent.onEnded(0, 0)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(
            _ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            guard parent.isEnabled else { return false }
            let velocity = pan.velocity(in: nil)
            return abs(velocity.x) > abs(velocity.y) * 1.2
        }
    }
}

// MARK: - Page motion (NowPlayingView.swift:8-33)

private enum CodaPageMotion {
    static func artwork(reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        return .smooth(duration: 0.30)
    }
    static func lyricsSpatial(reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        return .interpolatingSpring(mass: 1, stiffness: 350, damping: 40, initialVelocity: 0)
    }
    static func opacity(reduced: Bool) -> Animation? {
        reduced ? nil : .timingCurve(0.42, 0, 0.58, 1, duration: 0.18)
    }
    static func header(presented: Bool, reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        return .smooth(duration: presented ? 0.40 : 0.24).delay(presented ? 0.08 : 0)
    }
}

// MARK: - Control styles (ButtonStyles.swift:62-179,241-249,324-396)

/// Shared symbol changes (ButtonStyles.swift:324-341); Aloha's
/// iOS 17 floor needs no opacity fallback. Internal: the
/// 沉浸 mini bar's transport buttons share it
/// (GlassTabBar.swift:275-289 via PlayerBar.swift:1045-1103).
struct AlohaCodaSymbolTransition: ViewModifier {
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity
                               : .symbolEffect(.replace, options: .speed(1.6)))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22),
                       value: symbol)
    }
}

/// Feedback lives inside the existing hit area, so controls do
/// not move or resize (ButtonStyles.swift:378-396). Internal
/// with Coda's `tint` (PlayerBar.swift:1049,1068): the
/// player's disc is white on its dark ground (the default,
/// unchanged), the 沉浸 mini bar passes its ink.
struct AlohaCodaTransportButtonStyle: ButtonStyle {
    var diameter: CGFloat = 44
    var tint: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .background {
                Circle()
                    .fill(tint.opacity(configuration.isPressed ? 0.1 : 0))
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            }
            .animation(reduceMotion ? nil
                       : .easeOut(duration: configuration.isPressed ? 0.1 : 0.24),
                       value: configuration.isPressed)
    }
}

/// PressableButtonStyle (ButtonStyles.swift:241-249): scale
/// 0.9, dimming 0.7; quick taps pulse too, since a tap inside
/// a scroll view never publishes `isPressed` (:62-179).
struct AlohaCodaPressableStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AlohaCodaPulseButton(configuration: configuration)
    }
}

private struct AlohaCodaPulseButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @State private var pulsing = false
    @State private var pulseTask: Task<Void, Never>?

    var body: some View {
        Button(role: configuration.role, action: tap) { configuration.label }
            .buttonStyle(AlohaCodaPulseReader(pulsing: pulsing))
            .onDisappear {
                pulseTask?.cancel()
                pulseTask = nil
                pulsing = false
            }
    }

    private func tap() {
        pulseTask?.cancel()
        pulsing = true
        configuration.trigger()
        pulseTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
            pulsing = false
        }
    }
}

private struct AlohaCodaPulseReader: ButtonStyle {
    let pulsing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        // TouchPressEffect (:164-179): dip on press, springy
        // release; Reduce Motion keeps only the dimming.
        let pressed = configuration.isPressed || pulsing
        return configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.9 : 1)
            .opacity(pressed ? 0.7 : 1)
            .animation(pressed ? .easeOut(duration: 0.12)
                       : (reduceMotion ? .easeOut(duration: 0.15)
                                       : .spring(response: 0.35, dampingFraction: 0.7)),
                       value: pressed)
    }
}

// MARK: - Slider rail (DesignSystem/Components.swift:252-402)

/// Visual values shared by the scrubber and volume rails.
private enum AlohaCodaSliderStyle {
    static let trackOpacity: Double = 0.25
    static let draggingThumbDiameter: CGFloat = 13
    static let hoveringThumbDiameter: CGFloat = 11
    static let thumbShadowOpacity: Double = 0.3
    static let thumbShadowRadius: CGFloat = 2
    static let thumbShadowOffset: CGFloat = 1
}

/// Shared drawing only; each control keeps its own interaction.
private struct AlohaCodaSliderRail: View {
    var fraction: Double
    var trackHeight: CGFloat
    var thumbDiameter: CGFloat = AlohaCodaSliderStyle.draggingThumbDiameter
    var showsThumb = false

    var body: some View {
        GeometryReader { geometry in
            let length = max(0, geometry.size.width)
            let value = fraction.isFinite ? min(max(fraction, 0), 1) : 0
            let filledLength = length * value
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(AlohaCodaSliderStyle.trackOpacity))
                    .frame(width: length, height: trackHeight)
                Capsule()
                    .fill(.white)
                    .frame(width: filledLength, height: trackHeight)
                    .opacity(value > 0 ? 1 : 0)
                Circle()
                    .fill(.white)
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    // Animate the thumb size without springing
                    // its final position.
                    .animation(.spring(response: 0.24, dampingFraction: 0.72),
                               value: thumbDiameter)
                    .shadow(color: .black.opacity(AlohaCodaSliderStyle.thumbShadowOpacity),
                            radius: AlohaCodaSliderStyle.thumbShadowRadius,
                            y: AlohaCodaSliderStyle.thumbShadowOffset)
                    .offset(x: filledLength - thumbDiameter / 2)
                    .opacity(showsThumb ? 1 : 0)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// Shared rail, hit testing, absolute-position drag mapping
/// and pointer feedback. A drag that starts outside the row
/// is not accepted; cancellation reports through onCancelled.
private struct AlohaCodaPlayerSlider: View {
    var fraction: Double
    var trackHeight: CGFloat
    var onChanged: (Double) -> Void
    var onEnded: (Double) -> Void = { _ in }
    var onCancelled: () -> Void = {}

    @State private var isHovering = false
    @State private var isDragging = false
    @State private var acceptedGesture = false
    @GestureState private var gestureIsActive = false

    var body: some View {
        GeometryReader { geometry in
            AlohaCodaSliderRail(
                fraction: fraction, trackHeight: trackHeight,
                thumbDiameter: isDragging
                    ? AlohaCodaSliderStyle.draggingThumbDiameter
                    : AlohaCodaSliderStyle.hoveringThumbDiameter,
                showsThumb: isDragging || isHovering)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($gestureIsActive) { _, active, _ in active = true }
                    .onChanged { value in
                        guard acceptedGesture
                                || CGRect(origin: .zero, size: geometry.size)
                                    .contains(value.startLocation),
                              let fraction = fraction(at: value.location,
                                                      size: geometry.size)
                        else { return }
                        acceptedGesture = true
                        isDragging = true
                        onChanged(fraction)
                    }
                    .onEnded { value in
                        if acceptedGesture,
                           let fraction = fraction(at: value.location,
                                                   size: geometry.size) {
                            onEnded(fraction)
                        }
                        isDragging = false
                        acceptedGesture = false
                    }
            )
        }
        .onHover { isHovering = $0 }
        .onChange(of: gestureIsActive) { active in
            guard !active else { return }
            DispatchQueue.main.async {
                guard !gestureIsActive else { return }
                if acceptedGesture { onCancelled() }
                acceptedGesture = false
                isDragging = false
            }
        }
        .onDisappear {
            if acceptedGesture { onCancelled() }
            acceptedGesture = false
            isDragging = false
        }
    }

    private func fraction(at point: CGPoint, size: CGSize) -> Double? {
        guard size.width.isFinite, size.width > 0, point.x.isFinite else { return nil }
        return Double(min(max(point.x / size.width, 0), 1))
    }
}

// MARK: - Scrubber (NowPlayingView.swift:1840-2007)

/// The scrubber row's coordinate space, in which the badge
/// frame is reported (NowPlayingQualityControl.rowSpace).
private enum AlohaCodaScrubberRow {
    static let space = "nowPlayingScrubberRow"
}

/// The drawn quality capsule's frame in the scrubber row.
private struct AlohaCodaQualityBadgeFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .null
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isNull { value = next }
    }
}

/// Coda's scrubber, white-on-dark, with the quality badge
/// outside the seek gesture's subtree and a spatial-tap
/// fallback for finger taps the drag gesture steals.
private struct AlohaCodaScrubber<Badge: View>: View {
    let player: PlayerViewModel
    var rowHeight: CGFloat
    var trackHeight: CGFloat
    var onInteractionChange: (Bool) -> Void
    var onQualityTap: () -> Void
    @ViewBuilder var badge: () -> Badge

    @State private var isDragging = false
    @State private var dragProgress: Double = 0
    @State private var dragDuration: TimeInterval = 0
    @State private var dragTrackID: String?
    @State private var cancelledDuringGesture = false
    /// The quality badge's drawn capsule in the row; `.null`
    /// when hidden.
    @State private var qualityBadgeFrame: CGRect = .null

    var body: some View {
        let duration = isDragging ? dragDuration : player.duration
        let position = isDragging ? dragProgress : player.currentTime
        let elapsed = position.isFinite ? max(position, 0) : 0
        let fraction = duration.isFinite && duration > 0
            ? min(elapsed / duration, 1) : 0
        return scrubber(fraction: fraction, elapsed: elapsed, duration: duration)
            // A finger's contact radius on the quality badge
            // reaches the seek bar right above it, so the
            // touch can land on the slider and the badge's
            // Button never fires. This row is not on the
            // badge's hit path, so when the badge takes the
            // tap itself this does not run; only a tap whose
            // point is on the drawn badge counts (:1881-1893).
            .contentShape(Rectangle())
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .named(AlohaCodaScrubberRow.space))
                    .onEnded { value in
                        guard qualityBadgeFrame.contains(value.location)
                        else { return }
                        onQualityTap()
                    })
            .frame(height: rowHeight)
            // Keep the quality badge outside the seek
            // gesture's subtree, centred in a 148x24 slot at
            // the row's bottom edge (:1904-1913).
            .overlay(alignment: .bottom) {
                badge().frame(width: 148, height: 24)
            }
            .coordinateSpace(name: AlohaCodaScrubberRow.space)
            .onPreferenceChange(AlohaCodaQualityBadgeFrameKey.self) { frame in
                qualityBadgeFrame = frame
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("nowPlayingProgress")
            .onChange(of: player.currentTrack?.videoId) { _ in
                if isDragging {
                    cancelledDuringGesture = true
                    cancelScrubbing()
                }
            }
            .onDisappear { cancelScrubbing() }
    }

    private func scrubber(fraction: Double, elapsed: TimeInterval,
                          duration: TimeInterval) -> some View {
        VStack(spacing: 5) {
            AlohaCodaPlayerSlider(fraction: fraction, trackHeight: trackHeight,
                                  onChanged: { value in
                guard !cancelledDuringGesture else { return }
                if !isDragging {
                    guard player.duration.isFinite, player.duration > 0 else { return }
                    dragDuration = player.duration
                    dragTrackID = player.currentTrack?.videoId
                    isDragging = true
                    onInteractionChange(true)
                }
                guard dragTrackID == player.currentTrack?.videoId else {
                    cancelledDuringGesture = true
                    cancelScrubbing()
                    return
                }
                dragProgress = value * dragDuration
            }, onEnded: { value in
                if isDragging, dragTrackID == player.currentTrack?.videoId {
                    player.seek(to: value * dragDuration)
                }
                cancelScrubbing()
                cancelledDuringGesture = false
            }, onCancelled: {
                cancelScrubbing()
                cancelledDuringGesture = false
            })
            .frame(height: 24)
            // Aloha necessity: VoiceOver adjusts ±10s, as
            // Aloha's SeekBar did.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L.string("player.scrubber"))
            .accessibilityValue(formatTime(elapsed) + " / " + formatTime(duration))
            .accessibilityAdjustableAction { direction in
                player.seek(to: min(max(0, player.currentTime
                                        + (direction == .increment ? 10 : -10)),
                                    max(player.duration, 0)))
            }

            timeLabels(elapsed: elapsed, duration: duration)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func timeLabels(elapsed: TimeInterval,
                            duration: TimeInterval) -> some View {
        HStack {
            Text(formatTime(elapsed))
                .accessibilityIdentifier("nowPlayingElapsedTime")
            Spacer()
            Text("\u{2212}" + formatTime(max(0, duration - elapsed)))
                .accessibilityIdentifier("nowPlayingRemainingTime")
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.white.opacity(0.55))
    }

    private func cancelScrubbing() {
        guard isDragging else { return }
        isDragging = false
        dragTrackID = nil
        dragDuration = 0
        onInteractionChange(false)
    }
}

// MARK: - Volume row (NowPlayingView.swift:1144-1162,
// IOSSystemVolumeSlider.swift:1-203, PlayerBar.swift:848-868)

/// Speaker, native MPVolumeView slider, dynamic level icon,
/// whole row white 0.6. MPVolumeView owns value/touch/
/// VoiceOver (IOSSystemVolumeSlider.swift:23-54); rail drawn
/// like Coda :61-180, thumb only highlighted.
private struct AlohaCodaVolumeRow: View {
    /// False on a loading open until settle: the row is
    /// drawn in place without the MPVolumeView bridge
    /// (see CodaPlayerSkinView.mountReady).
    var live = true
    var rowHeight: CGFloat
    var trackHeight: CGFloat
    var onInteractionChange: (Bool) -> Void
    @State private var level = Double(AVAudioSession.sharedInstance().outputVolume)
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 13))
            if live {
                AlohaSystemVolumeBridge(trackHeight: trackHeight,
                                        onInteractionChange: onInteractionChange)
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                    .frame(height: rowHeight)
            } else {
                // Coda's rail drawn statically at the same
                // height/fill until the bridge mounts.
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(.white)
                            .frame(width: geo.size.width
                                   * min(max(level, 0), 1))
                    }
                    .frame(height: trackHeight)
                    .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                .frame(height: rowHeight)
            }
            volumeIcon
        }
        .foregroundStyle(.white.opacity(0.6))
        .frame(height: rowHeight)
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume)) {
            level = Double($0)
        }
    }
    private var volumeIcon: some View {
        let symbol: String = switch level {
        case ...0.001: "speaker.slash.fill"
        case ..<0.35: "speaker.wave.1.fill"
        case ..<0.7: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
        return Image(systemName: symbol)
            .font(.system(size: 15))
            .modifier(AlohaCodaSymbolTransition(symbol: symbol))
            .frame(width: 22)
            .accessibilityHidden(true)
    }
}

private struct AlohaSystemVolumeBridge: UIViewRepresentable {
    let trackHeight: CGFloat
    var onInteractionChange: (Bool) -> Void
    func makeUIView(context: Context) -> AlohaCompactVolumeView {
        let view = AlohaCompactVolumeView(trackHeight: trackHeight)
        view.onInteractionChange = onInteractionChange
        return view
    }
    func updateUIView(_ view: AlohaCompactVolumeView, context: Context) {
        view.applyStyle(trackHeight: trackHeight)
        view.onInteractionChange = onInteractionChange
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AlohaCompactVolumeView,
                      context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: proposal.height ?? 44)
    }
}

private final class AlohaCompactVolumeView: MPVolumeView {
    private static let thumbInset: CGFloat = 3
    private static var thumbWidth: CGFloat {
        AlohaCodaSliderStyle.draggingThumbDiameter + thumbInset * 2
    }
    var onInteractionChange: ((Bool) -> Void)?
    private let rail = UIView()
    private let trackLayer = CALayer()
    private let fillLayer = CALayer()
    private var trackHeight: CGFloat
    private var styledTrackHeight: CGFloat?
    private weak var trackedSlider: UISlider?
    private var volumeObservation: NSKeyValueObservation?
    private var lastSliderChange = Date.distantPast
    init(trackHeight: CGFloat) {
        self.trackHeight = trackHeight
        super.init(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        backgroundColor = .clear
        showsRouteButton = false
        showsVolumeSlider = true
        rail.isUserInteractionEnabled = false
        rail.backgroundColor = .clear
        trackLayer.backgroundColor = UIColor.white
            .withAlphaComponent(AlohaCodaSliderStyle.trackOpacity).cgColor
        fillLayer.backgroundColor = UIColor.white.cgColor
        rail.layer.addSublayer(trackLayer)
        rail.layer.addSublayer(fillLayer)
        addSubview(rail)
        applyStyle(trackHeight: trackHeight)
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) {
            [weak self] _, _ in DispatchQueue.main.async { self?.updateRail() }
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
        bounds.insetBy(dx: -Self.thumbWidth / 2, dy: 0)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        sendSubviewToBack(rail)
        rail.frame = bounds
        if let slider = volumeSlider, slider !== trackedSlider {
            trackedSlider = slider
            slider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
            slider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
            slider.addTarget(self, action: #selector(sliderTouchUp),
                             for: [.touchUpInside, .touchUpOutside, .touchCancel])
            slider.accessibilityLabel = L.string("player.volume")
        }
        updateRail()
    }
    func applyStyle(trackHeight: CGFloat) {
        let height = max(1, trackHeight)
        guard styledTrackHeight != height else { return }
        styledTrackHeight = height
        self.trackHeight = height
        let clearTrack = Self.clearTrackImage()
        let thumb = Self.thumbImage(visible: true)
        let hiddenThumb = Self.thumbImage(visible: false)
        for state: UIControl.State in [.normal, .highlighted, .disabled] {
            setMinimumVolumeSliderImage(clearTrack, for: state)
            setMaximumVolumeSliderImage(clearTrack, for: state)
            setVolumeThumbImage(state == .highlighted ? thumb : hiddenThumb, for: state)
        }
        volumeSlider?.accessibilityLabel = L.string("player.volume")
        setNeedsLayout()
    }
    private var volumeSlider: UISlider? { subviews.compactMap { $0 as? UISlider }.first }
    @objc private func sliderValueChanged() { lastSliderChange = Date(); updateRail() }
    @objc private func sliderTouchDown() { onInteractionChange?(true) }
    @objc private func sliderTouchUp() { onInteractionChange?(false) }
    private func updateRail() {
        let width = bounds.width
        let height = min(trackHeight, bounds.height)
        let y = (bounds.height - height) / 2
        let value: Float
        if let slider = volumeSlider,
           slider.isTracking || Date().timeIntervalSince(lastSliderChange) < 0.5 {
            let span = slider.maximumValue - slider.minimumValue
            value = span > 0 ? (slider.value - slider.minimumValue) / span : 0
        } else { value = AVAudioSession.sharedInstance().outputVolume }
        let fraction = CGFloat(value.isFinite ? min(max(value, 0), 1) : 0)
        let filled = fillEnd(fraction: fraction, width: width)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        trackLayer.frame = CGRect(x: 0, y: y, width: width, height: height)
        trackLayer.cornerRadius = height / 2
        fillLayer.frame = CGRect(x: 0, y: y, width: filled, height: height)
        fillLayer.cornerRadius = min(filled, height) / 2
        fillLayer.isHidden = fraction <= 0 || filled <= 0
        CATransaction.commit()
    }
    private func fillEnd(fraction: CGFloat, width: CGFloat) -> CGFloat {
        guard let slider = volumeSlider, slider.bounds.width > 0 else { return width * fraction }
        let span = slider.maximumValue - slider.minimumValue
        let value = slider.minimumValue + Float(fraction) * span
        let thumb = slider.thumbRect(forBounds: slider.bounds,
                                     trackRect: slider.trackRect(forBounds: slider.bounds),
                                     value: value)
        let centre = slider.convert(CGPoint(x: thumb.midX, y: thumb.midY), to: self).x
        return min(max(centre, 0), width)
    }
    private static func clearTrackImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 3, height: 1)).image { _ in }
            .resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 1, bottom: 0, right: 1))
    }
    private static func thumbImage(visible: Bool) -> UIImage {
        let diameter = AlohaCodaSliderStyle.draggingThumbDiameter
        let inset = thumbInset
        let size = CGSize(width: diameter + inset * 2, height: diameter + inset * 2)
        return UIGraphicsImageRenderer(size: size).image { renderer in
            guard visible else { return }
            renderer.cgContext.setShadow(
                offset: CGSize(width: 0, height: AlohaCodaSliderStyle.thumbShadowOffset),
                blur: AlohaCodaSliderStyle.thumbShadowRadius,
                color: UIColor.black.withAlphaComponent(AlohaCodaSliderStyle.thumbShadowOpacity).cgColor)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: inset, y: inset, width: diameter, height: diameter)).fill()
        }
    }
}

// MARK: - Touch shield (NowPlayingTouchShield.swift:8-19)

/// A real UIKit hit target for inert player space, so a blank
/// tap cannot reach a browsing control underneath; interactive
/// player controls stay above it in the ZStack.
private struct AlohaCodaTouchShield: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

// MARK: - Controls touch observer (NowPlayingTouchShield.swift:21-104)

/// Observe control touches without letting a SwiftUI drag
/// cancel UIKit buttons.
private struct AlohaCodaControlsTouchObserver: UIViewRepresentable {
    /// Collapsed controls keep their frame; ignore touches
    /// there so taps on the lyrics underneath do not count
    /// as control activity.
    var isEnabled = true
    let onInteractionChange: (Bool) -> Void

    final class ObserverView: UIView, UIGestureRecognizerDelegate {
        var onInteractionChange: ((Bool) -> Void)?
        var isEnabled = true
        private(set) var isTracking = false
        private weak var observedWindow: UIWindow?
        private lazy var observer: UILongPressGestureRecognizer = {
            let gesture = UILongPressGestureRecognizer(
                target: self, action: #selector(touchChanged(_:)))
            gesture.minimumPressDuration = 0
            gesture.allowableMovement = .greatestFiniteMagnitude
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesBegan = false
            gesture.delaysTouchesEnded = false
            gesture.delegate = self
            return gesture
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            if let window {
                window.addGestureRecognizer(observer)
                observedWindow = window
            }
        }

        func detach() {
            observedWindow?.removeGestureRecognizer(observer)
            observedWindow = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldReceive touch: UITouch) -> Bool {
            guard isEnabled, !isHidden, window != nil else { return false }
            return bounds.contains(touch.location(in: self))
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func touchChanged(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                isTracking = true
                onInteractionChange?(true)
            case .ended, .cancelled, .failed:
                guard isTracking else { break }
                isTracking = false
                onInteractionChange?(false)
            default: break
            }
        }
    }

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.isUserInteractionEnabled = false
        view.onInteractionChange = onInteractionChange
        view.isEnabled = isEnabled
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.onInteractionChange = onInteractionChange
        view.isEnabled = isEnabled
    }

    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        // A control can remove this view mid-touch (e.g.
        // switching to the queue panel). Report the release
        // so the interaction never sticks.
        if view.isTracking, let onInteractionChange = view.onInteractionChange {
            DispatchQueue.main.async { onInteractionChange(false) }
        }
        view.onInteractionChange = nil
        view.detach()
    }
}

// MARK: - Portrait keys (NowPlayingView.swift:2057-2064,
// NowPlayingPortraitArtwork.swift:81-85)

private struct AlohaCodaControlsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct AlohaLyricsEntranceID: Equatable {
    let expanded: Bool
    let trackID: String?
    let prepared: Bool
}

// MARK: - Shared portrait artwork (NowPlayingPortraitArtwork.swift)

/// Portrait artwork backed by the already-loaded cover image; the
/// rectangle sets the square bounds and the cover fills it from an
/// overlay so non-square artwork is center-cropped.
private struct AlohaCodaPortraitArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let image: UIImage?
    let coverURL: URL?
    let localCoverURL: URL?
    let isArtworkPage: Bool
    let isPlaying: Bool
    @State private var bounceScale: CGFloat = 1

    var body: some View {
        Rectangle().fill(.white.opacity(0.06))
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else if let coverURL {
                    SavedCoverImage(remote: coverURL, local: localCoverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "music.note")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(.white.opacity(0.3))
                    }
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(bounceScale)
            .shadow(color: .black.opacity(shadowOpacity),
                    radius: shadowRadius, y: shadowOffset)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3),
                       value: isPlaying)
            .task(id: shouldBounce) { await animateBounce() }
            .onChange(of: reduceMotion) { reduced in
                if reduced { resetBounce() }
            }
    }

    private var shouldBounce: Bool { isArtworkPage && isPlaying && !reduceMotion }
    private var shadowOpacity: Double { isArtworkPage ? (isPlaying ? 0.34 : 0.18) : 0 }
    private var shadowRadius: CGFloat { isArtworkPage ? (isPlaying ? 26 : 14) : 0 }
    private var shadowOffset: CGFloat { isArtworkPage ? (isPlaying ? 15 : 8) : 0 }

    private func resetBounce() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { bounceScale = 1 }
    }

    private func animateBounce() async {
        resetBounce()
        guard shouldBounce else { return }
        await Task.yield()
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.17)) { bounceScale = 1.055 }
        do { try await Task.sleep(for: .milliseconds(170)) }
        catch { return }
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.42, bounce: 0.24)) { bounceScale = 1 }
    }
}

private struct AlohaPortraitArtworkFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 { value = next }
    }
}

// MARK: - Playback device button (PlaybackDeviceButton.swift
// CurrentPlaybackDeviceButton, iOS branch)

/// The device label follows the audio session's actual output,
/// including AirPods and AirPlay. The picker covers the full
/// label's tap area. Built-in output is named for the device
/// itself (Jack 2026-12-13): iPhone Duo shows its foldable glyph
/// and name, other iPhones the slab glyph and "iPhone", iPad
/// likewise; Coda's source reads UIDevice.current.model and the
/// iphone/ipad symbols, which cannot tell a Duo from a slab.
private struct AlohaPlaybackDeviceButton: View {
    /// False on a loading open until settle: label drawn
    /// in place, no AVRoutePickerView mounted yet (see
    /// CodaPlayerSkinView.mountReady).
    var live = true
    // Initial state reads the actual route, so an external
    // output never flashes the Duo glyph / local name and a
    // slab iPhone / iPad never shows them at all: the Duo
    // glyph and name appear only for built-in output on Duo
    // hardware (isIPhoneDuo below).
    @State private var deviceName = AlohaPlaybackDeviceButton.routeName
    @State private var deviceSymbol: String? = AlohaPlaybackDeviceButton.routeSymbol
    @State private var showsDuoGlyph = AlohaPlaybackDeviceButton.routeShowsDuoGlyph
    #if targetEnvironment(simulator)
    @State private var showsSimulatorRouteNotice = false
    #endif
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if showsDuoGlyph {
                    // Apple's own Duo symbol (SF Symbols,
                    // iOS 27.2: "iphone.duo", the closed
                    // portrait pose; open/partial/standing/
                    // seated variants are iphone.duo.open.*,
                    // iphone.duo.open.partial.*,
                    // iphone.duo.standing.*, iphone.duo.seated).
                    // The route label names the device, so the
                    // base closed glyph matches the system
                    // route picker's iPhone-speaker icon Jack
                    // pointed at (2026-12-19). Older systems
                    // have no such symbol: fall back to the
                    // hand-drawn glyph instead of a blank.
                    if #available(iOS 27.2, *),
                       UIImage(systemName: "iphone.duo") != nil {
                        Image(systemName: "iphone.duo")
                            .font(.system(size: 19, weight: .medium))
                    } else {
                        AlohaDuoGlyph()
                    }
                } else {
                    Image(systemName: deviceSymbol ?? "iphone")
                        .font(.system(size: 19, weight: .medium))
                }
            }
            .frame(width: 24)
            Text(deviceName)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 8)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityHidden(true)
        .overlay {
            if live {
            #if targetEnvironment(simulator)
            // The simulator's remote route UI can fail to launch
            // and never invoke the dismissal handler, so it gets
            // a notice instead (PlaybackDeviceButton.swift:47-62,
            // Coda's wording verbatim).
            Button {
                showsSimulatorRouteNotice = true
            } label: {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                String(format: L.string("coda.player.airPlayCurrentDevice"),
                       deviceName))
            .accessibilityIdentifier("iPadAirPlayButton")
            .alert("播放设备", isPresented: $showsSimulatorRouteNotice) {
                Button(L.string("coda.comments.ok"), role: .cancel) {}
            } message: {
                Text("当前为 iOS 模拟器，声音通过 Mac 输出。请在 Mac 的声音设置中切换输出设备；AirPlay 和蓝牙设备选择需在 iPhone 或 iPad 真机上使用。")
            }
            #else
            AlohaRoutePicker()
                .accessibilityLabel(
                    String(format: L.string("coda.player.airPlayCurrentDevice"),
                           deviceName))
                .accessibilityIdentifier("iPadAirPlayButton")
            #endif
            }
        }
        .onAppear(perform: updateDeviceName)
        .onChange(of: horizontalSizeClass) { _ in updateDeviceName() }
        .onChange(of: verticalSizeClass) { _ in updateDeviceName() }
        .onReceive(NotificationCenter.default.publisher(
            for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            updateDeviceName()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification)) { _ in
            updateDeviceName()
        }
    }

    private func updateDeviceName() {
        deviceName = Self.routeName
        showsDuoGlyph = Self.routeShowsDuoGlyph
        deviceSymbol = Self.routeSymbol
    }

    private static var routeOutputs: [AVAudioSessionPortDescription] {
        AVAudioSession.sharedInstance().currentRoute.outputs
    }

    private static var routeShowsDuoGlyph: Bool {
        let builtIn = routeOutputs.first.map {
            $0.portType == .builtInSpeaker || $0.portType == .builtInReceiver
        } ?? true
        return builtIn && isIPhoneDuo
    }

    private static var routeName: String {
        var seen = Set<String>()
        let names = routeOutputs.map { output in
            output.portType == .builtInSpeaker || output.portType == .builtInReceiver
                ? localDeviceName : output.portName
        }.filter { !$0.isEmpty && seen.insert($0).inserted }
        return names.isEmpty ? localDeviceName : names.joined(separator: "、")
    }

    private static var routeSymbol: String {
        routeOutputs.first.map(symbol(for:))
            ?? (UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
    }

    /// "iPhone Duo" on the foldable, else UIDevice's model
    /// ("iPhone" / "iPad"), as Coda reads it.
    private static var localDeviceName: String {
        isIPhoneDuo ? "iPhone Duo" : UIDevice.current.model
    }

    /// iPhone Duo detection (Jack 2026-12-13: the guessed
    /// hardware id never matched his Duo, so it showed the
    /// slab icon + "iPhone"). No slab iPhone is regular
    /// width or has a >=500pt short screen side; the Duo
    /// inner display is both. Only then the folded glyph +
    /// "iPhone Duo"; other iPhones keep slab + "iPhone".
    private static var isIPhoneDuo: Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        // Live window/scene geometry, not UIScreen.main
        // (stale outer-display bounds on Duo inner screen
        // showed slab + "iPhone", Jack 2026-12-14).
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            if scene.traitCollection.horizontalSizeClass == .regular { return true }
            let sb = scene.screen.bounds
            if min(sb.width, sb.height) >= 500 { return true }
            for window in scene.windows {
                let b = window.bounds
                if min(b.width, b.height) >= 500 { return true }
                // Duo inner portrait carries a large side
                // safe-area strip; slab portrait has none.
                if b.height > b.width,
                   max(window.safeAreaInsets.left, window.safeAreaInsets.right) > 20 {
                    return true
                }
            }
        }
        let bounds = UIScreen.main.bounds
        return min(bounds.width, bounds.height) >= 500
    }

    private static func symbol(for output: AVAudioSessionPortDescription) -> String {
        let name = output.portName.lowercased()
            .filter { !$0.isWhitespace && $0 != "-" }
        switch output.portType {
        case .builtInSpeaker, .builtInReceiver:
            return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            if name.contains("airpodsmax") { return "airpodsmax" }
            if name.contains("airpodspro") { return "airpodspro" }
            if name.contains("airpods") { return "airpods" }
            return "headphones"
        case .headphones:
            return "headphones"
        case .airPlay:
            if name.contains("homepodmini") { return "homepodmini" }
            if name.contains("homepod") { return "homepod" }
            if name.contains("appletv") { return "appletv" }
            if name.contains("macbook") { return "laptopcomputer" }
            if name.contains("mac") { return "desktopcomputer" }
            return "hifispeaker"
        case .HDMI, .displayPort:
            return "display"
        default:
            return "hifispeaker"
        }
    }
}

/// Folded-phone glyph for the iPhone Duo (Jack's screenshot,
/// 2026-12-14, the system route picker's "iPhone扬声器" icon):
/// a wide folded body — much wider than SF `iphone` — with
/// near-square left corners, larger rounded right corners, the
/// camera dot inside the top right, and the small horizontal
/// home line centered near the bottom. Fallback only, for
/// systems before iOS 27.2, which have no "iphone.duo"
/// SF Symbol (an unknown name would render blank); sized to
/// sit beside the 19pt SF device symbols.
private struct AlohaDuoGlyph: View {
    var body: some View {
        ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: 2, bottomLeadingRadius: 2,
                bottomTrailingRadius: 5, topTrailingRadius: 5,
                style: .continuous)
                .stroke(lineWidth: 1.6)
                .frame(width: 16.5, height: 20)
            Circle()
                .frame(width: 2.6, height: 2.6)
                .offset(x: 4.6, y: -6.4)
            Capsule()
                .frame(width: 5, height: 1.6)
                .offset(y: 7.2)
        }
        .frame(width: 24, height: 21)
    }
}

/// Public route picker stretched over the device label, its own
/// glyph cleared so only the label shows (Coda's fallback path;
/// its private MPMediaControls presentation is not ported).
private struct AlohaRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .clear
        picker.activeTintColor = .clear
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Song comments (SongCommentsColumn.swift, SongCommentsStore.swift,
// SongComment.swift, SongCommentSources.swift; plugin capability
// ScriptPlatform+Capabilities.swift:378-419)

enum AlohaSongCommentSort: String, CaseIterable { case hot, latest }

struct AlohaSongComment: Identifiable, Equatable {
    struct Author: Equatable { let userID: Int; let nickname: String; let avatarURL: String? }
    struct Reply: Equatable { let nickname: String?; let content: String? }
    let id: String
    let user: Author
    let content: String
    let time: Double
    var likedCount: Int
    var liked: Bool
    let beReplied: [Reply]
    var date: Date { Date(timeIntervalSince1970: time / 1000) }
}

@MainActor
final class AlohaSongCommentsStore: ObservableObject {
    let track: PlaylistTrack
    let trackKey: String
    /// Browsing platforms serving `coda.comments@1`, own first.
    let providers: [AlohaScriptPlatform]
    @Published private(set) var provider: AlohaScriptPlatform?
    @Published private(set) var sort: AlohaSongCommentSort = .hot
    @Published private(set) var comments: [AlohaSongComment] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isUnavailable = false
    @Published private(set) var refreshError: String?
    @Published private(set) var loadMoreError: String?
    @Published private(set) var busyCommentIDs: Set<String> = []
    @Published private(set) var isSubmitting = false
    @Published var actionError: String?
    @Published var draft = ""
    @Published var replyingTo: AlohaSongComment?

    private var songs: [String: AlohaPluginSong] = [:]
    private var missing: Set<String> = []
    private var generation = UUID()
    private var offset = 0
    private var before: Double = 0

    static func key(for track: PlaylistTrack) -> String {
        "\(track.effectiveSource.rawValue):\(track.videoId)"
    }

    init(track: PlaylistTrack) {
        self.track = track
        trackKey = Self.key(for: track)
        let all = AlohaPluginManager.shared.browsingPlatforms
            .filter { $0.descriptor.supports("comments") }
        let own = Self.ownProviderID(for: track)
        providers = all.sorted { ($0.provider == own ? 0 : 1) < ($1.provider == own ? 0 : 1) }
        provider = providers.first
    }

    static func ownProviderID(for track: PlaylistTrack) -> String? {
        if let ext = track.catalogIDs?[.ext] {
            return ext.split(separator: "\u{1}", maxSplits: 1).first.map(String.init)
        }
        switch track.effectiveSource {
        case .qq: return "aloha-qq"
        case .netease: return "aloha-netease"
        case .kuwo: return "aloha-kuwo"
        case .migu: return "aloha-migu"
        default: return nil
        }
    }

    var acceptsChanges: Bool {
        provider?.has("coda.comments@1", "postComment") == true && providerSong != nil
    }
    var isProviderLoggedIn: Bool { provider?.isSignedIn == true }
    /// `descriptor.commentsNeedLogin`: the plugin's declared
    /// `needsLogin` value, defaulting to NetEase only
    /// (ScriptPlatform.swift:220); gates the error state's
    /// login button (SongCommentsColumn.swift:156-158).
    var commentsNeedLogin: Bool {
        guard let provider else { return false }
        return provider.registration.value("coda.comments@1", "needsLogin")?.bool
            ?? (provider.provider == "aloha-netease" || provider.provider == "netease")
    }
    var providerAccountID: Int? {
        provider.flatMap { Int($0.activeUserID) }
    }
    private var providerSong: AlohaPluginSong? {
        provider.flatMap { songs[$0.provider] }
    }
    func isMissing(_ platform: AlohaScriptPlatform) -> Bool {
        platform.provider != provider?.provider && missing.contains(platform.provider)
    }

    func select(platform: AlohaScriptPlatform) async {
        guard platform.provider != provider?.provider, !isSubmitting else { return }
        provider = platform
        draft = ""; replyingTo = nil; actionError = nil
        resetList()
        await reload()
    }

    func select(_ sort: AlohaSongCommentSort) async {
        guard self.sort != sort else { return }
        self.sort = sort
        resetList()
        await reload()
    }

    func reload() async {
        guard let provider else {
            isUnavailable = true
            errorMessage = L.string("coda.comments.unavailable")
            return
        }
        let request = UUID()
        generation = request
        errorMessage = nil; isUnavailable = false
        refreshError = nil; loadMoreError = nil
        isLoadingMore = false; isLoading = true
        defer { if generation == request { isLoading = false } }
        do {
            let song = try await resolveSong(on: provider)
            guard !Task.isCancelled, generation == request else { return }
            let page = try await fetch(provider: provider, song: song, offset: 0, before: 0)
            guard !Task.isCancelled, generation == request else { return }
            resetList()
            append(page)
        } catch {
            guard !Task.isCancelled, generation == request else { return }
            isUnavailable = missing.contains(provider.provider)
            if comments.isEmpty { errorMessage = L.errorText(error) }
            else { refreshError = L.errorText(error) }
        }
    }

    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore,
              let provider, let song = providerSong else { return }
        let request = generation
        isLoadingMore = true; loadMoreError = nil
        defer { if generation == request { isLoadingMore = false } }
        do {
            let page = try await fetch(provider: provider, song: song, offset: offset, before: before)
            guard !Task.isCancelled, generation == request else { return }
            append(page)
        } catch {
            guard !Task.isCancelled, generation == request else { return }
            loadMoreError = L.errorText(error)
        }
    }

    private func resetList() {
        comments = []; offset = 0; before = 0; hasMore = false
    }

    private func append(_ page: (items: [AlohaSongComment], hasMore: Bool)) {
        var seen = Set(comments.map(\.id))
        let unique = page.items.filter { seen.insert($0.id).inserted }
        comments.append(contentsOf: unique)
        offset += page.items.count
        before = offset >= 5000 ? (page.items.last?.time ?? before) : 0
        hasMore = !unique.isEmpty && page.hasMore
    }

    /// The track on this platform: registry/catalog id first,
    /// else a title+artist search (SongCommentSources.swift).
    private func resolveSong(on platform: AlohaScriptPlatform) async throws -> AlohaPluginSong {
        if let known = songs[platform.provider] { return known }
        if missing.contains(platform.provider) { throw notFound(platform) }
        let channel = platform.provider.hasPrefix("aloha-")
            ? String(platform.provider.dropFirst(6)) : platform.provider
        var knownID: String?
        if let ext = track.catalogIDs?[.ext],
           ext.hasPrefix(platform.provider + "\u{1}") {
            knownID = String(ext.dropFirst(platform.provider.count + 1))
        } else if let platformID = MusicPlatform(rawValue: channel) {
            knownID = track.songID(for: platformID)
        }
        if let knownID {
            let song = AlohaPluginSongRegistry.shared.song(provider: platform.provider, id: knownID)
                ?? AlohaPluginSong(id: knownID, title: track.title,
                                   artists: track.displayArtist ?? "",
                                   album: track.album ?? "",
                                   coverURL: track.coverURL,
                                   duration: track.durationSeconds ?? 0,
                                   fee: 0, data: [:], provider: platform.provider)
            songs[platform.provider] = song
            return song
        }
        guard platform.descriptor.supports("searchSongs") else {
            missing.insert(platform.provider)
            throw notFound(platform)
        }
        let keyword = [track.title, track.displayArtist].compactMap { $0 }.joined(separator: " ")
        let hits = try await platform.searchSongs(keyword: keyword, limit: 20)
        // Ranked same-recording pick, never the first hit
        // (SongCommentSources.swift search: identity, then
        // ranked hits; Aloha's bestMatch is that ranking).
        guard let best = AlohaPluginStreamProvider.bestMatch(hits, track: track) else {
            missing.insert(platform.provider)
            throw notFound(platform)
        }
        AlohaPluginSongRegistry.shared.remember([best])
        songs[platform.provider] = best
        return best
    }

    private func notFound(_ platform: AlohaScriptPlatform) -> Error {
        NSError(domain: "AlohaSongComments", code: 404, userInfo: [
            NSLocalizedDescriptionKey: String(format: L.string("coda.comments.notFound"),
                                              platform.descriptor.name)])
    }

    private func fetch(provider: AlohaScriptPlatform, song: AlohaPluginSong,
                       offset: Int, before: Double) async throws
        -> (items: [AlohaSongComment], hasMore: Bool) {
        let value = try await provider.call(
            "coda.comments@1", "getComments", AlohaPluginModels.json(song),
            .string(sort.rawValue), .number(Double(offset)), .number(20), .number(before))
        func mapped(_ list: AlohaJSONValue?) -> [AlohaSongComment] {
            (list?.array ?? []).map { comment in
                var replies: [AlohaSongComment.Reply] = []
                if let reply = comment["replyTo"] {
                    replies = [.init(nickname: reply["nickname"]?.string,
                                     content: reply["content"]?.string)]
                }
                return AlohaSongComment(
                    id: comment["id"]?.string ?? comment["id"]?.int.map(String.init) ?? UUID().uuidString,
                    user: .init(userID: comment["user"]?["id"]?.int ?? 0,
                                nickname: comment["user"]?["nickname"]?.string ?? "",
                                avatarURL: comment["user"]?["avatarUrl"]?.string),
                    content: comment["content"]?.string ?? "",
                    time: comment["time"]?.double ?? 0,
                    likedCount: comment["likedCount"]?.int ?? 0,
                    liked: comment["liked"]?.bool ?? false,
                    beReplied: replies)
            }
        }
        let list = mapped(value["comments"])
        let items = sort == .hot ? (value["hotComments"].map(mapped) ?? list) : list
        return (items, value["hasMore"]?.bool ?? (items.count >= 20))
    }

    func toggleLike(_ comment: AlohaSongComment) async {
        guard !busyCommentIDs.contains(comment.id), acceptsChanges,
              let provider, let song = providerSong,
              provider.has("coda.comments@1", "likeComment") else { return }
        busyCommentIDs.insert(comment.id)
        defer { busyCommentIDs.remove(comment.id) }
        do {
            _ = try await provider.call("coda.comments@1", "likeComment",
                                        AlohaPluginModels.json(song),
                                        .string(comment.id), .bool(!comment.liked))
            if let index = comments.firstIndex(where: { $0.id == comment.id }) {
                comments[index].liked = !comment.liked
                comments[index].likedCount = max(0, comment.likedCount + (comment.liked ? -1 : 1))
            }
        } catch { actionError = L.errorText(error) }
    }

    @discardableResult
    func send() async -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSubmitting, acceptsChanges,
              let provider, let song = providerSong else { return false }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            _ = try await provider.call("coda.comments@1", "postComment",
                                        AlohaPluginModels.json(song), .string(text),
                                        replyingTo.map { .string($0.id) } ?? .null)
            draft = ""; replyingTo = nil
            if sort != .latest { sort = .latest; resetList() }
            await reload()
            return true
        } catch {
            actionError = L.errorText(error)
            return false
        }
    }

    func delete(_ comment: AlohaSongComment) async {
        guard !busyCommentIDs.contains(comment.id), acceptsChanges,
              let provider, let song = providerSong,
              provider.has("coda.comments@1", "deleteComment") else { return }
        busyCommentIDs.insert(comment.id)
        defer { busyCommentIDs.remove(comment.id) }
        do {
            _ = try await provider.call("coda.comments@1", "deleteComment",
                                        AlohaPluginModels.json(song), .string(comment.id))
            comments.removeAll { $0.id == comment.id }
            offset = max(0, offset - 1)
            await reload()
        } catch { actionError = L.errorText(error) }
    }
}

struct AlohaSongCommentsColumn: View {
    let track: PlaylistTrack
    @ObservedObject var model: AlohaSongCommentsStore
    /// Colour-theme accent for the loading mark.
    let accent: Color
    /// Opens the existing login sheet for this platform when
    /// signed out; nil keeps the plain login hint.
    var onLogin: (() -> Void)? = nil
    @Environment(\.duoCorner) private var duoCorner
    @FocusState private var isComposing: Bool
    @State private var deleting: AlohaSongComment?

    var body: some View {
        column
            .modifier(AlohaPlayerPanelKeyboardInset())
            .task(id: model.provider?.provider ?? "") { await model.reload() }
            .alert(L.string("coda.comments.actionFailed"), isPresented: Binding(
                get: { model.actionError != nil },
                set: { if !$0 { model.actionError = nil } })) {
                Button(L.string("coda.comments.ok"), role: .cancel) { model.actionError = nil }
            } message: { Text(model.actionError ?? "") }
            .confirmationDialog(L.string("coda.comments.deleteConfirm"), isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible) {
                if let comment = deleting {
                    Button(L.string("coda.comments.delete"), role: .destructive) {
                        Task { await model.delete(comment) }
                        deleting = nil
                    }
                }
                Button(L.string("coda.comments.cancel"), role: .cancel) { deleting = nil }
            }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                Text(L.string("coda.comments.title"))
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                Picker(L.string("coda.comments.sort"), selection: Binding(
                    get: { model.sort },
                    set: { sort in Task { await model.select(sort) } })) {
                    Text(L.string("coda.comments.hot")).tag(AlohaSongCommentSort.hot)
                    Text(L.string("coda.comments.latest")).tag(AlohaSongCommentSort.latest)
                }
                .pickerStyle(.segmented)
                .frame(width: 164)
                .disabled(model.isSubmitting || model.isUnavailable)
            }
            // Duo portrait top-right corner: only this title
            // row moves left, so the hot/latest buttons clear
            // the camera/status column like the header star /
            // more buttons above (Jack 2026-12-21); the
            // comment list below still fills the full width.
            .padding(.trailing, duoCorner.topTrailingInset > 0
                     ? duoCorner.topTrailingInset + 8 : 0)
            if model.providers.count > 1 { platformBar }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if model.acceptsChanges {
                composer
            }
        }
        .foregroundStyle(.white)
        // Flush panel edges: no own padding
        // (SongCommentsColumn.swift:100-110).
    }

    private var platformBar: some View {
        HStack(spacing: 8) {
            ForEach(model.providers, id: \.provider) { platform in
                let selected = platform.provider == model.provider?.provider
                let missing = model.isMissing(platform)
                Button {
                    Task { await model.select(platform: platform) }
                } label: {
                    AlohaPlatformMark(provider: platform.provider,
                                      glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 18)
                        .foregroundStyle(.white.opacity(selected ? 1 : missing ? 0.2 : 0.5))
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(selected ? 0.18 : 0), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(missing || model.isSubmitting)
                .help(platform.descriptor.name)
                .accessibilityLabel(platform.descriptor.name)
                .accessibilityValue(selected
                    ? L.string("coda.comments.selected")
                    : missing ? L.string("coda.comments.missingSong") : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L.string("coda.comments.platform"))
        .accessibilityIdentifier("commentPlatformBar")
    }

    private var content: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 20) {
                if model.comments.isEmpty {
                    if model.isLoading {
                        AlohaLoadingMark(size: 44, color: accent)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else if let error = model.errorMessage {
                        VStack(spacing: 16) {
                            Text(error).foregroundStyle(.white.opacity(0.65))
                            if !model.isUnavailable {
                                Button(L.string("coda.comments.load")) {
                                    Task { await model.reload() }
                                }
                                .buttonStyle(.bordered)
                            }
                            if model.commentsNeedLogin, !model.isProviderLoggedIn,
                               let provider = model.provider {
                                Button(String(format: L.string("accounts.loginPlatform"),
                                              provider.descriptor.name)) {
                                    onLogin?()
                                }
                            }
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        Text(L.string("coda.comments.empty"))
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, minHeight: 140)
                    }
                }
                if let error = model.refreshError {
                    VStack(spacing: 8) {
                        Text(error).font(.footnote).foregroundStyle(.white.opacity(0.6))
                        Button(L.string("coda.comments.reload")) { Task { await model.reload() } }
                    }
                    .frame(maxWidth: .infinity)
                }
                ForEach(model.comments) { comment in commentRow(comment) }
                if model.hasMore {
                    VStack(spacing: 8) {
                        if let error = model.loadMoreError {
                            Text(error).font(.footnote).foregroundStyle(.white.opacity(0.6))
                        }
                        Button {
                            Task { await model.loadMore() }
                        } label: {
                            if model.isLoadingMore { AlohaLoadingMark(size: 24, color: accent) }
                            else {
                                Text(L.string(model.loadMoreError == nil
                                              ? "coda.comments.loadMore" : "coda.comments.retry"))
                            }
                        }
                        .disabled(model.isLoading || model.isLoadingMore)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await model.reload() }
    }

    private func commentRow(_ comment: AlohaSongComment) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CachedCoverImage(url: comment.user.avatarURL.flatMap(URL.init(string:))) { image in
                image.resizable().scaledToFill()
            } placeholder: { Color.white.opacity(0.08) }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(comment.user.nickname)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        Text(comment.date, style: .date)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.4))
                    }
                    Spacer(minLength: 4)
                    Button {
                        if requiresLogin() { return }
                        Task { await model.toggleLike(comment) }
                    } label: {
                        HStack(spacing: 4) {
                            Text(comment.likedCount.formatted()).font(.footnote)
                            Image(systemName: comment.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.system(size: 14))
                        }
                        .foregroundStyle(.white.opacity(comment.liked ? 1 : 0.5))
                        .frame(minWidth: 44, minHeight: 34)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busyCommentIDs.contains(comment.id))
                    .disabled(!model.acceptsChanges)
                    .accessibilityLabel(L.string(comment.liked
                                                 ? "coda.comments.unlike" : "coda.comments.like"))
                }
                Text(comment.content)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.9))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(comment.beReplied.enumerated()), id: \.offset) { _, reply in
                    Text((reply.nickname.map { "@\($0)：" } ?? "")
                         + (reply.content ?? L.string("coda.comments.deleted")))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 8))
                }
                Button(L.string("coda.comments.reply")) {
                    if requiresLogin() { return }
                    model.replyingTo = comment
                    isComposing = true
                }
                .disabled(!model.acceptsChanges)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .buttonStyle(.plain)
            }
        }
        .contextMenu {
            Button(L.string("coda.comments.reply")) {
                if requiresLogin() { return }
                model.replyingTo = comment
                isComposing = true
            }
            .disabled(!model.acceptsChanges)
            if model.acceptsChanges, let uid = model.providerAccountID,
               uid == comment.user.userID {
                Button(L.string("coda.comments.delete"), role: .destructive) {
                    deleting = comment
                }
            }
        }
    }

    /// Signed-out like/reply opens login instead of doing
    /// nothing (SongCommentsColumn.swift:335-341).
    private func requiresLogin() -> Bool {
        guard model.isProviderLoggedIn else {
            onLogin?()
            return true
        }
        return false
    }

    @ViewBuilder
    private var composer: some View {
        if !model.isProviderLoggedIn {
            Button {
                onLogin?()
            } label: {
                Text(L.string("coda.comments.loginToComment"))
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(onLogin == nil)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let reply = model.replyingTo {
                    HStack {
                        Text(String(format: L.string("coda.comments.replyTo"), reply.user.nickname))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                        Spacer()
                        Button { model.replyingTo = nil } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(L.string("coda.comments.cancelReply"))
                    }
                }
                HStack(alignment: .bottom, spacing: 12) {
                    TextField(L.string("coda.comments.placeholder"), text: $model.draft, axis: .vertical)
                        .font(.body)
                        .lineLimit(1...4)
                        .focused($isComposing)
                        .disabled(model.isSubmitting)
                        .padding(12)
                        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                    Button {
                        Task {
                            if await model.send() {
                                isComposing = false
                                AlohaPluginToastCenter.shared.show(
                                    L.string("coda.comments.sent"))
                            }
                        }
                    } label: {
                        Group {
                            if model.isSubmitting { AlohaLoadingMark(size: 24, color: accent) }
                            else { Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)) }
                        }
                        .frame(width: 42, height: 42)
                        .background(.white.opacity(0.15), in: Circle())
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSubmitting
                              || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(L.string(model.replyingTo == nil
                                                 ? "coda.comments.send" : "coda.comments.sendReply"))
                }
            }
        }
    }
}

/// PlayerPanelKeyboardInset (SongCommentsColumn.swift:341-409), iOS only.
struct AlohaPlayerPanelKeyboardInset: ViewModifier {
    @State private var keyboardFrame = CGRect.null
    @State private var keyboardWindow = CGRect.zero

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content.padding(.bottom, Self.bottomInset(
                column: geometry.frame(in: .global),
                keyboard: keyboardFrame, window: keyboardWindow))
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIResponder.keyboardWillChangeFrameNotification)) { update($0) }
        .onReceive(NotificationCenter.default.publisher(
            for: UIResponder.keyboardWillHideNotification)) { update($0, hiding: true) }
    }

    static func bottomInset(column: CGRect, keyboard: CGRect, window: CGRect) -> CGFloat {
        guard !keyboard.isNull, !keyboard.isEmpty, !window.isEmpty,
              keyboard.width >= window.width * 0.9,
              keyboard.maxY >= window.maxY - 1,
              column.intersects(keyboard) else { return 0 }
        return min(column.height, max(0, column.maxY - keyboard.minY + 12))
    }

    private func update(_ notification: Notification, hiding: Bool = false) {
        let info = notification.userInfo ?? [:]
        let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let screenFrame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .null
        guard !hiding, !screenFrame.isNull else {
            withAnimation(.easeOut(duration: duration)) { keyboardFrame = .null }
            return
        }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .filter({ $0.activationState == .foregroundActive })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        withAnimation(.easeOut(duration: duration)) {
            keyboardWindow = window.bounds
            keyboardFrame = window.convert(screenFrame, from: window.screen.coordinateSpace)
        }
    }
}

// MARK: - Favorite star (PlayerBar.swift:733-823)

/// Coda's collect glyph: star / star.fill crossfade
/// easeInOut 0.18, bounce on like (PlayerSymbolBounce,
/// ButtonStyles.swift:344-356), selected background
/// rounded-10 white 0.16 inset 3 while the collect panel is
/// open, pressable. Tapping opens the panel, never toggles.
private struct AlohaCodaFavoriteButton: View {
    let liked: Bool
    let selected: Bool
    let action: () -> Void
    @State private var feedbackTrigger = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                Image(systemName: "star").opacity(liked ? 0 : 1)
                Image(systemName: "star.fill").opacity(liked ? 1 : 0)
            }
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(.white)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: liked)
            .modifier(AlohaCodaSymbolBounce(trigger: feedbackTrigger))
            .accessibilityHidden(true)
            .frame(width: 44, height: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(0.16))
                        .padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AlohaCodaPressableStyle())
        .onChange(of: liked) { if $0 { feedbackTrigger += 1 } }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(L.string("coda.player.favorite"))
        .accessibilityValue(liked ? L.string("coda.player.favoriteLiked") : "")
    }
}

/// PlayerSymbolBounce (ButtonStyles.swift:344-375): symbol
/// bounce at speed 1.3 on iOS 17+, scale fallback below.
private struct AlohaCodaSymbolBounce: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fallbackScale: CGFloat = 1
    @State private var fallbackTask: Task<Void, Never>?

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content
                .symbolEffect(.bounce, options: .speed(1.3), value: trigger)
                .symbolEffectsRemoved(reduceMotion)
        } else {
            content
                .scaleEffect(reduceMotion ? 1 : fallbackScale)
                .onChange(of: trigger) { _ in
                    fallbackTask?.cancel()
                    guard !reduceMotion else { fallbackScale = 1; return }
                    fallbackTask = Task { @MainActor in
                        withAnimation(.easeOut(duration: 0.1)) { fallbackScale = 1.12 }
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.6)) {
                            fallbackScale = 1
                        }
                    }
                }
                .onDisappear {
                    fallbackTask?.cancel()
                    fallbackTask = nil
                    fallbackScale = 1
                }
        }
    }
}

private struct AlohaCodaLoginRequest: Identifiable {
    let source: String
    var id: String { source }
}

// MARK: - Add to playlist (NowPlayingAddToPlaylistColumn.swift)
//
// Coda's panel: one section per signed-in platform that can
// save songs, the song's own first (:46-51), each with its
// 「我喜欢」 row and created playlists, cross-platform song
// matching with the header status (:164-187), membership
// loaded per playlist (:460-478), the plus menu choosing a
// creation platform (:197-243), and mutations@1 writes
// (ScriptPlatform+Capabilities.swift:496-538). Aloha's local
// playlists / favorites stay below the platform sections
// (Aloha's own data; Coda has no local list), and local
// creation stays in the plus menu under the platforms.

private struct AlohaCodaAddToPlaylistColumn: View {
    let track: PlaylistTrack
    @ObservedObject var viewModel: AlohaViewModel
    let accent: Color
    let onClose: () -> Void
    /// Coda AddToPlaylistContent isPlayerPanel: the player
    /// panel is white-on-artwork; the long-press sheet
    /// (TrackList.swift:558-561,1069-1112) is primary on
    /// barMaterial. Same content, two presentations.
    var isPlayerPanel = true
    @Environment(\.duoCorner) private var duoCorner

    private var foreground: Color { isPlayerPanel ? .white : .primary }
    private var secondaryForeground: Color {
        isPlayerPanel ? .white.opacity(0.6) : .secondary
    }
    private var separator: Color {
        isPlayerPanel ? .white.opacity(0.08) : .primary.opacity(0.08)
    }
    @State private var query = ""
    @State private var newName = ""
    @State private var isCreating = false
    /// The platform a new playlist is being named for, chosen
    /// from the plus menu (NowPlayingAddToPlaylistColumn:24).
    @State private var createPlatform: AlohaScriptPlatform?
    @State private var isSaving = false
    @FocusState private var isNameFocused: Bool
    /// Created + liked playlists per platform provider.
    @State private var platformLists: [String: [AlohaPluginPlaylist]] = [:]
    @State private var platformLoaded: Set<String> = []
    /// "provider:playlistID" the song is already in.
    @State private var included: Set<String> = []
    /// Providers whose 「我喜欢」 already holds the song.
    @State private var likedOn: Set<String> = []
    /// The same recording on each platform, once matched.
    @State private var matches: [String: AlohaPluginSong] = [:]
    @State private var unmatched: Set<String> = []

    private var liked: Bool { viewModel.isLikedSync(track: track) }
    private var likedName: String { L.string("coda.playlist.likedName") }
    private var showsLiked: Bool {
        query.isEmpty || likedName.localizedStandardContains(query)
    }
    private var playlists: [SavedPlaylist] {
        viewModel.playlists.filter {
            query.isEmpty || $0.displayTitle.localizedStandardContains(query)
        }
    }
    private func contains(_ playlist: SavedPlaylist) -> Bool {
        playlist.tracks.contains {
            $0.videoId == track.videoId && $0.effectiveSource == track.effectiveSource
        }
    }

    /// The song's own platform provider id, when it has one.
    private var ownProvider: String? {
        AlohaSongCommentsStore.ownProviderID(for: track)
    }

    /// Every signed-in platform that can save songs, the
    /// song's own first (NowPlayingAddToPlaylistColumn:46-51).
    private var platforms: [AlohaScriptPlatform] {
        let all = AlohaPluginManager.shared.browsingPlatforms.filter {
            $0.isSignedIn
                && ($0.descriptor.supports("favoriteChanges")
                    || $0.descriptor.supports("playlistTrackAddition"))
        }
        return all.filter { $0.provider == ownProvider }
            + all.filter { $0.provider != ownProvider }
    }

    private var showsPlatformHeaders: Bool {
        // Local section above (Jack 2026-12-22) means the
        // platform header always shows, to tell the two apart.
        platforms.count > 1 || platforms.first?.provider != ownProvider
            || showsLiked || !playlists.isEmpty
    }

    /// Signed-in platforms that can create a playlist and add
    /// the song to it (:71-74).
    private var creationPlatforms: [AlohaScriptPlatform] {
        platforms.filter {
            $0.descriptor.supports("playlistCreation")
                && $0.descriptor.supports("playlistTrackAddition")
        }
    }

    private func isLikedList(_ playlist: AlohaPluginPlaylist) -> Bool {
        playlist.title.contains("喜欢")
            || playlist.data[AlohaPluginModels.likedKey]?.bool == true
    }

    private func createdPlaylists(on platform: AlohaScriptPlatform)
        -> [AlohaPluginPlaylist] {
        guard platform.descriptor.supports("playlistTrackAddition") else { return [] }
        return (platformLists[platform.provider] ?? []).filter {
            $0.isOwned == true && !isLikedList($0)
                && (query.isEmpty || $0.title.localizedStandardContains(query))
        }
    }

    private func likedPlaylist(on platform: AlohaScriptPlatform)
        -> AlohaPluginPlaylist? {
        (platformLists[platform.provider] ?? []).first { isLikedList($0) }
    }

    private func showsLikedRow(on platform: AlohaScriptPlatform) -> Bool {
        // Shown at once, before membership loads
        // (NowPlayingAddToPlaylistColumn.swift:63-66).
        platform.descriptor.supports("favoriteChanges")
            && (query.isEmpty
                || (likedPlaylist(on: platform)?.title ?? likedName)
                    .localizedStandardContains(query))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L.string("coda.playlist.title"))
                    .font(.title2.weight(.bold))
                Spacer()
                createMenu
                Button {
                    isNameFocused = false
                    onClose()
                } label: {
                    // Coda's PlaylistClose asset at 22pt
                    // (NowPlayingAddToPlaylistColumn.swift:97-107).
                    IconStyle.image("PlaylistClose")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(foreground)
                        .frame(width: 36, height: 36)
                        .modifier(AlohaPlaylistControlSurface(
                            isPlayerPanel: isPlayerPanel,
                            playerFill: .white.opacity(0.08),
                            shape: Circle(), interactive: true))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AlohaCodaPressableStyle())
                .accessibilityLabel(L.string("coda.playlist.close"))
                .disabled(isSaving)
            }
            // Duo portrait top-right corner: only this title
            // row moves left, so the plus / close buttons
            // clear the camera/status column like the header
            // star / more buttons above (Jack 2026-12-21);
            // the search field and list below still fill the
            // full width.
            .padding(.trailing, duoCorner.topTrailingInset > 0
                     ? duoCorner.topTrailingInset + 8 : 0)

            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                TextField(L.string("coda.playlist.search"), text: $query)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .accessibilityLabel(L.string("coda.playlist.clearSearch"))
                }
            }
            .foregroundStyle(secondaryForeground)
            .padding(12)
            .modifier(AlohaPlaylistControlSurface(
                isPlayerPanel: isPlayerPanel,
                playerFill: .black.opacity(0.18), shape: Capsule()))

            ScrollView(showsIndicators: false) {
                // Not LazyVStack: platform playlists arrive
                // asynchronously after the local section, and
                // lazy height estimation left a screen-sized
                // blank gap hiding a playlist until scrolled
                // (Jack dev495). The list is short; a plain
                // VStack lays every row out continuously.
                VStack(alignment: .leading, spacing: 0) {
                    if isCreating || createPlatform != nil {
                        creationEditor
                        Divider().overlay(separator)
                    }
                    // Jack 2026-12-22: local first with its
                    // own header, so 「我喜欢」/我的歌单 are
                    // visible above the platform sections
                    // instead of below a long platform list;
                    // both toggle collect/cancel in place.
                    if showsLiked || !playlists.isEmpty {
                        HStack(spacing: 4) {
                            Text(L.string("coda.sourcePicker.local"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(foreground)
                        }
                        .padding(.top, 16)
                        .padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    }
                    if showsLiked {
                        likedRow
                        Divider().overlay(separator)
                    }
                    ForEach(playlists) { playlist in
                        playlistRow(playlist)
                        Divider().overlay(separator)
                    }
                    ForEach(platforms, id: \.provider) { platform in
                        platformSection(platform)
                    }
                    if query.isEmpty && playlists.isEmpty && platforms.isEmpty {
                        Text(L.string("coda.playlist.empty"))
                            .foregroundStyle(secondaryForeground)
                            .frame(maxWidth: .infinity, minHeight: 100)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .buttonStyle(.plain)
        .foregroundStyle(foreground)
        // Panel flush edges; sheet contentInset/component/
        // small (NowPlayingAddToPlaylistColumn.swift:145-152,
        // Theme.swift:43-60,97-104: phone 20, pad 24).
        .padding(.horizontal, isPlayerPanel ? 0
                 : UIDevice.current.userInterfaceIdiom == .phone ? 20 : 24)
        .padding(.top, isPlayerPanel ? 0 : 16)
        .padding(.bottom, isPlayerPanel ? 0 : 8)
        .modifier(AlohaPlayerPanelKeyboardInset())
        .disabled(isSaving)
        .overlay { if isSaving { AlohaLoadingMark(size: 36, color: accent) } }
        .task(id: platforms.map(\.provider).joined(separator: "|")) {
            await loadPlatforms()
        }
        .onDisappear { isNameFocused = false }
    }

    // MARK: Platform sections (:164-187)

    @ViewBuilder
    private func platformSection(_ platform: AlohaScriptPlatform) -> some View {
        let lists = createdPlaylists(on: platform)
        let showsLiked = showsLikedRow(on: platform)
        if showsPlatformHeaders && (query.isEmpty || showsLiked || !lists.isEmpty) {
            platformHeader(platform)
        }
        if showsLiked {
            platformLikedRow(platform)
            Divider().overlay(separator)
        }
        ForEach(lists) { playlist in
            platformPlaylistRow(playlist, on: platform)
            Divider().overlay(separator)
        }
        if query.isEmpty && lists.isEmpty
            && platformLoaded.contains(platform.provider)
            && platform.descriptor.supports("playlistTrackAddition")
            && !showsPlatformHeaders {
            Text(L.string("coda.playlist.empty"))
                .foregroundStyle(secondaryForeground)
                .frame(maxWidth: .infinity, minHeight: 100)
        }
    }

    private func platformHeader(_ platform: AlohaScriptPlatform) -> some View {
        HStack(spacing: 4) {
            Text(platform.descriptor.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(foreground)
            if platform.provider != ownProvider {
                Text(unmatched.contains(platform.provider)
                     ? L.string("coda.playlist.notFoundSong")
                     : matches[platform.provider] == nil
                     ? L.string("coda.playlist.matching")
                     : L.string("coda.playlist.matched"))
                    .font(.subheadline)
                    .foregroundStyle(secondaryForeground)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }

    /// The plus beside close: pick a signed-in platform, then
    /// name the playlist (:197-243); Aloha's local creation
    /// stays under the platforms.
    private var createMenu: some View {
        Menu {
            ForEach(creationPlatforms, id: \.provider) { platform in
                Button(platform.descriptor.name) {
                    beginCreating(on: platform)
                }
            }
            if !creationPlatforms.isEmpty { Divider() }
            Button(L.string("coda.playlist.createTitle")) {
                newName = ""
                createPlatform = nil
                isCreating = true
                isNameFocused = true
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: 36, height: 36)
                .modifier(AlohaPlaylistControlSurface(
                    isPlayerPanel: isPlayerPanel,
                    playerFill: .white.opacity(0.08),
                    shape: Circle(), interactive: true))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(isSaving)
        .accessibilityLabel(L.string("coda.playlist.new"))
        .accessibilityIdentifier("createPlaylistMenu")
    }

    private func beginCreating(on platform: AlohaScriptPlatform) {
        newName = ""
        isCreating = false
        createPlatform = platform
        isNameFocused = true
    }

    private var creationEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(createPlatform.map {
                String(format: L.string("coda.playlist.createOnPlatform"),
                       $0.descriptor.name)
            } ?? L.string("coda.playlist.createTitle"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(secondaryForeground)
            HStack(spacing: 16) {
                TextField(L.string("coda.playlist.name"), text: $newName)
                    .foregroundStyle(foreground)
                    .tint(foreground)
                    .font(.body.weight(.semibold))
                    .textFieldStyle(.plain)
                    .focused($isNameFocused)
                    .submitLabel(.done)
                    .onSubmit { create() }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("newPlaylistName")
                    .onAppear { isNameFocused = true }
                Button {
                    isNameFocused = false
                    isCreating = false
                    createPlatform = nil
                    newName = ""
                } label: {
                    // PlaylistClose asset at 24pt
                    // (NowPlayingAddToPlaylistColumn.swift:281-287).
                    IconStyle.image("PlaylistClose")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(accent)
                .accessibilityLabel(L.string("coda.playlist.cancelCreate"))
                Button { create() } label: {
                    // PlaylistConfirm asset at 24pt
                    // (NowPlayingAddToPlaylistColumn.swift:288-294).
                    IconStyle.image("PlaylistConfirm")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(accent)
                .accessibilityLabel(L.string("coda.playlist.createConfirm"))
                .disabled(newName.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 12)
    }

    // MARK: Platform rows (:297-340)

    /// Tapping toggles 「我喜欢」 on that platform.
    private func platformLikedRow(_ platform: AlohaScriptPlatform) -> some View {
        let contains = likedOn.contains(platform.provider)
        let likedList = likedPlaylist(on: platform)
        return Button { toggleLiked(on: platform) } label: {
            row(name: likedList?.title ?? likedName,
                detail: likedList.map {
                    String(format: L.string("home.likedSongsCount"),
                           $0.trackCount)
                } ?? L.string("coda.playlist.likedDetail"),
                contains: contains) {
                if let cover = likedList?.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { separator }
                } else {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(accent)
                }
            }
        }
        .accessibilityIdentifier("collectLikedPlaylist-\(platform.provider)")
        .accessibilityValue(contains ? L.string("coda.playlist.contains")
                                     : L.string("coda.playlist.notCollected"))
    }

    private func platformPlaylistRow(_ playlist: AlohaPluginPlaylist,
                                     on platform: AlohaScriptPlatform) -> some View {
        let contains = included.contains("\(platform.provider):\(playlist.id)")
        return Button {
            if contains { remove(from: playlist, on: platform) }
            else { save(to: playlist, on: platform) }
        } label: {
            row(name: playlist.title,
                detail: String(format: L.string("home.likedSongsCount"),
                               playlist.trackCount),
                contains: contains) {
                if let cover = playlist.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { separator }
                } else {
                    Image(systemName: "music.note")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(separator)
                }
            }
        }
        .accessibilityValue(contains ? L.string("coda.playlist.contains")
                                     : L.string("coda.playlist.notCollected"))
    }

    // MARK: Local rows

    /// Tapping toggles 「我喜欢」, the same as the old heart did.
    private var likedRow: some View {
        Button { toggleLiked() } label: {
            row(name: likedName,
                detail: String(format: L.string("home.likedSongsCount"),
                               viewModel.favorites.tracks.count),
                contains: liked) {
                if let cover = viewModel.favorites.tracks.first?.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { separator }
                } else {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(accent)
                }
            }
        }
        .accessibilityIdentifier("collectLikedPlaylist")
        .accessibilityValue(liked ? L.string("coda.playlist.contains")
                                  : L.string("coda.playlist.notCollected"))
    }

    private func playlistRow(_ playlist: SavedPlaylist) -> some View {
        let included = contains(playlist)
        return Button {
            if included { remove(from: playlist) } else { add(to: playlist) }
        } label: {
            row(name: playlist.displayTitle,
                detail: String(format: L.string("home.likedSongsCount"),
                               playlist.tracks.count),
                contains: included) {
                PlaylistArtwork(playlistId: playlist.playlistId,
                                directory: viewModel.context.dataDirectory,
                                size: 48, revision: viewModel.artworkRevision) {
                    if let cover = playlist.tracks.first?.coverURL {
                        CachedCoverImage(url: cover) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { separator }
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        Image(systemName: "music.note")
                            .frame(width: 48, height: 48)
                            .background(separator)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                }
            }
        }
        .accessibilityValue(included ? L.string("coda.playlist.contains")
                                     : L.string("coda.playlist.notCollected"))
    }

    private func row<Artwork: View>(name: String, detail: String, contains: Bool,
                                    @ViewBuilder artwork: () -> Artwork) -> some View {
        HStack(spacing: 16) {
            artwork()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.body.weight(.semibold))
                Text(detail + (contains
                               ? " · " + L.string("coda.playlist.contains") : ""))
                    .font(.subheadline).foregroundStyle(secondaryForeground)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if contains {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 25, weight: .regular))
                    .foregroundStyle(accent)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.vertical, 12)
        .frame(height: 72)
        .contentShape(Rectangle())
    }

    // MARK: Platform loading / matching (:342-478)

    private func loadPlatforms() async {
        for platform in platforms {
            guard !Task.isCancelled else { return }
            if platformLists[platform.provider] == nil,
               platform.has("library@1", "getUserPlaylists") {
                platformLists[platform.provider] =
                    (try? await platform.userPlaylists()) ?? []
            }
            platformLoaded.insert(platform.provider)
            guard let target = await target(on: platform) else { continue }
            if let likedList = likedPlaylist(on: platform),
               let songs = try? await platform.playlistSongs(likedList),
               songs.contains(where: { $0.id == target.id }) {
                likedOn.insert(platform.provider)
            }
            for playlist in createdPlaylists(on: platform) {
                guard !Task.isCancelled else { return }
                if let songs = try? await platform.playlistSongs(playlist),
                   songs.contains(where: { $0.id == target.id }) {
                    included.insert("\(platform.provider):\(playlist.id)")
                }
            }
        }
    }

    /// The song as the platform knows it; searches that
    /// platform once (:343-363, exact-title match as the
    /// comments store resolves it).
    private func target(on platform: AlohaScriptPlatform) async -> AlohaPluginSong? {
        if let match = matches[platform.provider] { return match }
        if unmatched.contains(platform.provider) { return nil }
        let channel = platform.provider.hasPrefix("aloha-")
            ? String(platform.provider.dropFirst(6)) : platform.provider
        var knownID: String?
        if let ext = track.catalogIDs?[.ext],
           ext.hasPrefix(platform.provider + "\u{1}") {
            knownID = String(ext.dropFirst(platform.provider.count + 1))
        } else if let platformID = MusicPlatform(rawValue: channel) {
            knownID = track.songID(for: platformID)
        }
        if let knownID {
            let song = AlohaPluginSongRegistry.shared.song(
                provider: platform.provider, id: knownID)
                ?? AlohaPluginSong(id: knownID, title: track.title,
                                   artists: track.displayArtist ?? "",
                                   album: track.album ?? "",
                                   coverURL: track.coverURL,
                                   duration: track.durationSeconds ?? 0,
                                   fee: 0, data: [:], provider: platform.provider)
            matches[platform.provider] = song
            return song
        }
        guard platform.descriptor.supports("searchSongs") else {
            unmatched.insert(platform.provider)
            return nil
        }
        let keyword = [track.title, track.displayArtist]
            .compactMap { $0 }.joined(separator: " ")
        // candidateLimit 10 + strict same-recording pick
        // (NowPlayingAddToPlaylistColumn.swift:380-395,
        // AudioSourceTrackMatcher.swift:9-17; Aloha's
        // bestMatch is that ranking).
        let hits = (try? await platform.searchSongs(keyword: keyword, limit: 10)) ?? []
        guard let best = AlohaPluginStreamProvider.bestMatch(hits, track: track) else {
            unmatched.insert(platform.provider)
            return nil
        }
        AlohaPluginSongRegistry.shared.remember([best])
        matches[platform.provider] = best
        return best
    }

    /// Runs a change against the platform's copy of the song
    /// (:365-383).
    private func perform(on platform: AlohaScriptPlatform,
                         _ change: @escaping @MainActor (AlohaPluginSong) async -> Void) {
        guard !isSaving else { return }
        guard platform.isSignedIn else {
            AlohaPluginToastCenter.shared.show(L.string("coda.playlist.loginFirst"))
            return
        }
        isNameFocused = false
        isSaving = true
        Task { @MainActor in
            defer { isSaving = false }
            guard let target = await target(on: platform) else {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.notFoundOn"),
                    platform.descriptor.name))
                return
            }
            await change(target)
        }
    }

    private func toggleLiked(on platform: AlohaScriptPlatform) {
        let name = likedPlaylist(on: platform)?.title ?? likedName
        let wasLiked = likedOn.contains(platform.provider)
        perform(on: platform) { target in
            do {
                _ = try await platform.call(
                    "mutations@1", "likeSong",
                    AlohaPluginModels.json(target), .bool(!wasLiked))
            } catch {
                AlohaPluginToastCenter.shared.show(L.errorText(error))
                return
            }
            if wasLiked { likedOn.remove(platform.provider) }
            else { likedOn.insert(platform.provider) }
            AlohaPluginToastCenter.shared.show(String(
                format: L.string(wasLiked ? "coda.playlist.removed"
                                          : "coda.playlist.added"), name))
            onClose()
        }
    }

    private func save(to playlist: AlohaPluginPlaylist,
                      on platform: AlohaScriptPlatform) {
        perform(on: platform) { target in
            do {
                _ = try await platform.call(
                    "mutations@1", "updatePlaylistTracks",
                    AlohaPluginModels.json(playlist),
                    .array([AlohaPluginModels.json(target)]), .bool(true))
                included.insert("\(platform.provider):\(playlist.id)")
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.added"), playlist.title))
                onClose()
            } catch {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.saveFailedDetail"),
                    L.errorText(error)))
            }
        }
    }

    private func remove(from playlist: AlohaPluginPlaylist,
                        on platform: AlohaScriptPlatform) {
        guard platform.descriptor.supports("playlistChanges") else {
            AlohaPluginToastCenter.shared.show(
                L.string("coda.playlist.alreadyContains"))
            onClose()
            return
        }
        perform(on: platform) { target in
            do {
                _ = try await platform.call(
                    "mutations@1", "updatePlaylistTracks",
                    AlohaPluginModels.json(playlist),
                    .array([AlohaPluginModels.json(target)]), .bool(false))
                included.remove("\(platform.provider):\(playlist.id)")
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.removed"), playlist.title))
                onClose()
            } catch {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.removeFailedDetail"),
                    L.errorText(error)))
            }
        }
    }

    // MARK: Local changes

    private func perform(_ change: @escaping @MainActor () async -> Void) {
        guard !isSaving else { return }
        isNameFocused = false
        isSaving = true
        Task { @MainActor in
            defer { isSaving = false }
            await change()
        }
    }

    private func toggleLiked() {
        let wasLiked = liked
        perform {
            await viewModel.toggleLike(track: track)
            guard viewModel.isLikedSync(track: track) != wasLiked else {
                AlohaPluginToastCenter.shared.show(L.string("coda.playlist.addFailed"))
                return
            }
            AlohaPluginToastCenter.shared.show(String(
                format: L.string(wasLiked ? "coda.playlist.removed"
                                          : "coda.playlist.added"), likedName))
            onClose()
        }
    }

    private func add(to playlist: SavedPlaylist) {
        perform {
            if await viewModel.addTrack(track, to: playlist) {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.added"), playlist.displayTitle))
                onClose()
            } else {
                AlohaPluginToastCenter.shared.show(L.string("coda.playlist.addFailed"))
            }
        }
    }

    private func remove(from playlist: SavedPlaylist) {
        perform {
            await viewModel.removeTrack(track, from: playlist)
            // removeTrack reports nothing; verify against the
            // published list before claiming success.
            if let updated = viewModel.playlists.first(
                where: { $0.playlistId == playlist.playlistId }),
               !contains(updated) {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.removed"), playlist.displayTitle))
                onClose()
            } else {
                AlohaPluginToastCenter.shared.show(L.string("coda.playlist.removeFailed"))
            }
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            AlohaPluginToastCenter.shared.show(L.string("coda.playlist.enterName"))
            return
        }
        if let platform = createPlatform {
            perform(on: platform) { target in
                do {
                    let value = try await platform.call(
                        "mutations@1", "createPlaylist",
                        .string(name), .bool(false))
                    guard let created = AlohaPluginModels.playlist(
                        value, provider: platform.provider) else {
                        AlohaPluginToastCenter.shared.show(
                            L.string("coda.playlist.createFailed"))
                        return
                    }
                    _ = try await platform.call(
                        "mutations@1", "updatePlaylistTracks",
                        AlohaPluginModels.json(created),
                        .array([AlohaPluginModels.json(target)]), .bool(true))
                    AlohaPluginToastCenter.shared.show(String(
                        format: L.string("coda.playlist.added"), name))
                    onClose()
                } catch {
                    AlohaPluginToastCenter.shared.show(String(
                        format: L.string("coda.playlist.saveFailedDetail"),
                        L.errorText(error)))
                }
            }
            return
        }
        perform {
            if await viewModel.createPlaylist(
                name: name, fallback: name, tracks: [track]) != nil {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.playlist.added"), name))
                onClose()
            } else {
                AlohaPluginToastCenter.shared.show(L.string("coda.playlist.createFailed"))
            }
        }
    }
}

/// Coda PlaylistControlSurface
/// (NowPlayingAddToPlaylistColumn.swift:514-527): player
/// panel flat fill, sheet glass.
private struct AlohaPlaylistControlSurface<S: Shape>: ViewModifier {
    let isPlayerPanel: Bool
    let playerFill: Color
    let shape: S
    var interactive = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if isPlayerPanel {
            content.background(playerFill, in: shape)
        } else {
            content.glassSurface(interactive ? .regular.interactive() : .regular,
                                 in: shape)
        }
    }
}

/// Coda AddToPlaylistSheet (TrackList.swift:1084-1112):
/// the long-press 收藏… destination — same content as the
/// player panel, medium/large detents, drag indicator,
/// barMaterial (.regular, Theme.swift:11) background.
struct AlohaCodaAddToPlaylistSheet: View {
    let track: PlaylistTrack
    @ObservedObject var viewModel: AlohaViewModel
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AlohaCodaAddToPlaylistColumn(track: track, viewModel: viewModel,
                                     accent: accent,
                                     onClose: { dismiss() },
                                     isPlayerPanel: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .top)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(.regularMaterial)
    }
}

// MARK: - Queue (IOSPlaybackQueueView.swift)
//
// Coda's inline queue in the 简约 skin only; other skins keep
// UpNextPanelView. No PlaybackHandoffList (Aloha has no
// handoff), no FM/AutoMix rows.

private struct AlohaCodaQueueView: View {
    let player: PlayerViewModel
    @State private var rows: [AlohaCodaQueueItem] = []

    private var upcomingKey: [String] {
        player.upNextTracks.map { "\($0.index):\($0.track.effectiveSource.rawValue):\($0.track.videoId)" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.string("nowplaying.upNext"))
                        .font(.title2.weight(.bold))
                    Text(String(format: L.string("coda.queue.count"),
                                player.upNextTracks.count))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 8)
            }
            List {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    queueRow(item, upcomingIndex: index)
                        .listRowInsets(EdgeInsets(top: 7, leading: 0, bottom: 7, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .onMove { offsets, destination in
                    if player.moveUpNext(fromOffsets: offsets, toOffset: destination) {
                        rows.move(fromOffsets: offsets, toOffset: destination)
                    } else {
                        reconcile()
                    }
                }
                if rows.isEmpty {
                    Text(L.string(player.currentTrack == nil
                                  ? "coda.queue.emptyQueue"
                                  : "nowplaying.upNext.empty"))
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity, minHeight: 140)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.025),
                    .init(color: .black, location: 0.91),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .foregroundStyle(.white)
        .accessibilityIdentifier("inlinePlaybackQueue")
        .onAppear { reconcile() }
        .onChange(of: upcomingKey) { _ in reconcile() }
    }

    /// Distinct identity per occurrence, duplicates included,
    /// so drag reordering moves the same row throughout.
    private func reconcile() {
        var available = Dictionary(grouping: rows, by: { $0.key })
        rows = player.upNextTracks.map { entry in
            let key = "\(entry.track.effectiveSource.rawValue):\(entry.track.videoId)"
            if var matches = available[key], !matches.isEmpty {
                var item = matches.removeFirst()
                available[key] = matches
                item.track = entry.track
                item.trackIndex = entry.index
                return item
            }
            return AlohaCodaQueueItem(track: entry.track, trackIndex: entry.index)
        }
    }

    private func queueRow(_ item: AlohaCodaQueueItem, upcomingIndex: Int) -> some View {
        Button {
            player.playTrack(at: item.trackIndex)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let cover = item.track.coverURL {
                        SavedCoverImage(remote: cover,
                                        local: player.localCoverURL(for: item.track)) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { Color.white.opacity(0.08) }
                    } else {
                        Image(systemName: "music.note")
                            .foregroundStyle(.white.opacity(0.4))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.white.opacity(0.08))
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.track.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white.opacity(0.95))
                    // Artist line always present, even empty
                    // (IOSPlaybackQueueView.swift:100-107).
                    Text(item.track.displayArtist ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                player.removeUpNext(trackIndex: item.trackIndex)
            } label: {
                Label(L.string("coda.queue.remove"), menuIcon: "minus.circle")
            }
        }
        .accessibilityAction(named: Text(L.string("coda.queue.moveUp"))) {
            if upcomingIndex > 0 { moveRow(at: upcomingIndex, to: upcomingIndex - 1) }
        }
        .accessibilityAction(named: Text(L.string("coda.queue.moveDown"))) {
            if upcomingIndex + 1 < rows.count {
                moveRow(at: upcomingIndex, to: upcomingIndex + 2)
            }
        }
    }

    private func moveRow(at index: Int, to destination: Int) {
        let offsets = IndexSet(integer: index)
        if player.moveUpNext(fromOffsets: offsets, toOffset: destination) {
            withAnimation(.easeInOut(duration: 0.2)) {
                rows.move(fromOffsets: offsets, toOffset: destination)
            }
        }
    }
}

private struct AlohaCodaQueueItem: Identifiable {
    let id = UUID()
    var track: PlaylistTrack
    var trackIndex: Int
    var key: String { "\(track.effectiveSource.rawValue):\(track.videoId)" }
}

// MARK: - Fluid background (NowPlayingFluidBackground.swift, iOS only;
// spectrum bands/onsets from AlohaFluidSpectrum over the
// song's audio tap; zero on untappable HLS)

struct AlohaFluidBackground: View {
    let artwork: UIImage?
    let artworkKey: String?
    let colors: AlohaReportArtworkColors
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        AlohaFluidSurface(artwork: artwork, artworkKey: artworkKey, colors: colors,
                          running: playing && !reduceMotion,
                          dark: colorScheme == .dark,
                          increasedContrast: contrast == .increased,
                          reduceMotion: reduceMotion)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .ignoresSafeArea()
    }
}

private struct AlohaFluidSurface: UIViewRepresentable {
    let artwork: UIImage?
    let artworkKey: String?
    let colors: AlohaReportArtworkColors
    let running: Bool
    let dark: Bool
    let increasedContrast: Bool
    let reduceMotion: Bool

    func makeUIView(context: Context) -> AlohaFluidNativeView {
        let view = AlohaFluidNativeView(frame: .zero)
        update(view)
        return view
    }
    func updateUIView(_ view: AlohaFluidNativeView, context: Context) { update(view) }
    private func update(_ view: AlohaFluidNativeView) {
        view.update(artwork: artwork, artworkKey: artworkKey, colors: colors,
                    running: running, dark: dark,
                    increasedContrast: increasedContrast,
                    reduceMotion: reduceMotion)
    }
}

struct FluidBackgroundMotion {
    static let bandCount = 6

    private(set) var time: Double = 0
    /// Smoothed spot levels, `0...1`, one per background band.
    private(set) var bands = [Double](repeating: 0, count: bandCount)
    /// Slow average across all bands, for a barely perceptible overall breath.
    private(set) var energy: Double = 0
    private var envelopes = [Double](repeating: 0, count: bandCount)
    /// Kick and melodic-note accents carried over from the original design at
    /// reduced strength. Each eases toward its onset envelope over a few frames
    /// instead of taking the peak in one.
    private(set) var pulse: Double = 0
    private(set) var melodyPulse: Double = 0
    /// Sustained melodic level and treble, smoothed.
    private(set) var melody: Double = 0
    private(set) var detail: Double = 0
    private var pulseTarget: Double = 0
    private var melodyPulseTarget: Double = 0

    /// Kick and bass breathe slowest; air is quickest but drawn smallest.
    private static let rise: [Double] = [0.06, 0.06, 0.07, 0.07, 0.05, 0.05]
    private static let fall: [Double] = [0.32, 0.30, 0.34, 0.34, 0.26, 0.22]
    private static let settle: [Double] = [0.07, 0.07, 0.08, 0.08, 0.06, 0.06]
    /// Base pace of the flow, relative to the original artwork-flow design.
    static let flowRate = 1.47
    /// How much the full overall energy speeds the flow up.
    private static let flowBoost = 0.55
    /// How much a kick briefly speeds the flow up.
    private static let pulseBoost = 0.16
    /// Time for an accent to ease toward a new onset peak.
    private static let accentRise = 0.05
    /// The adaptive spectrum window keeps every band moving across `0...1`;
    /// the bottom of that range is a band idling, and must not shimmer.
    private static let floor = 0.12

    /// True once every spot has come to rest, so a paused player can stop drawing.
    var isAtRest: Bool {
        energy < 0.001 && pulse < 0.001 && melodyPulse < 0.001 && melody < 0.001 && detail < 0.001
            && bands.allSatisfy { $0 < 0.001 }
    }

    /// - Parameters:
    ///   - levels: Raw band levels; missing or invalid entries count as silence.
    ///   - bassOnset: Kick onset strength from the audio thread, `0...1`.
    ///   - melodyOnset: Melodic onset strength from the audio thread, `0...1`.
    ///   - flowing: False while paused: the spots settle but the flow holds its place.
    mutating func advance(delta: Double, levels: [Double], bassOnset: Double = 0, melodyOnset: Double = 0,
                          flowing: Bool = true) {
        guard delta.isFinite else { return }
        let dt = min(max(delta, 0), 0.1)
        guard dt > 0 else { return }
        func unit(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        func level(_ i: Int) -> Double { i < levels.count ? unit(levels[i]) : 0 }
        // Onset envelopes as in the original design, then eased so a kick
        // swells over two or three frames rather than landing in one.
        pulseTarget = max(unit(bassOnset), pulseTarget * exp(-dt / 0.23))
        melodyPulseTarget = max(unit(melodyOnset), melodyPulseTarget * exp(-dt / 0.28))
        pulse += (pulseTarget - pulse) * (1 - exp(-dt / (pulseTarget > pulse ? Self.accentRise : 0.08)))
        melodyPulse += (melodyPulseTarget - melodyPulse)
            * (1 - exp(-dt / (melodyPulseTarget > melodyPulse ? Self.accentRise : 0.08)))
        let melodicSample = level(2) * 0.35 + level(3) * 0.65
        melody += (melodicSample - melody) * (1 - exp(-dt / (melodicSample > melody ? 0.22 : 0.65)))
        let treble = (level(4) + level(5)) * 0.5
        detail += (treble - detail) * (1 - exp(-dt / (treble > detail ? 0.18 : 0.40)))
        if flowing {
            time += dt * Self.flowRate * (1 + energy * Self.flowBoost + pulse * Self.pulseBoost)
        }
        var total = 0.0
        for i in 0..<Self.bandCount {
            let raw = i < levels.count && levels[i].isFinite ? min(max(levels[i], 0), 1) : 0
            let target = max(0, raw - Self.floor) / (1 - Self.floor)
            let envelope = envelopes[i]
            let constant = target > envelope ? Self.rise[i] : Self.fall[i]
            envelopes[i] = envelope + (target - envelope) * (1 - exp(-dt / constant))
            bands[i] += (envelopes[i] - bands[i]) * (1 - exp(-dt / Self.settle[i]))
            total += bands[i]
        }
        let overall = total / Double(Self.bandCount)
        energy += (overall - energy) * (1 - exp(-dt / 0.8))
    }

    /// Drops every spot to rest at once (Reduce Motion). The flow keeps its place.
    mutating func silence() {
        bands = [Double](repeating: 0, count: Self.bandCount)
        envelopes = bands
        energy = 0
        pulse = 0
        melodyPulse = 0
        pulseTarget = 0
        melodyPulseTarget = 0
        melody = 0
        detail = 0
    }
}

final class ArtworkFlowRenderer: @unchecked Sendable {
    // Creating the first device/library/pipeline can take hundreds of milliseconds.
    // Even the first caller only creates a task; compilation never runs on the UI thread.
    private static let preparation = Task.detached(priority: .userInitiated) { ArtworkFlowRenderer() }
    static func prepared() async -> ArtworkFlowRenderer { await preparation.value }
    let preparedOnMainThread: Bool
    let device: MTLDevice?
    let queue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?
    private let slots = DispatchSemaphore(value: 3)
    private static let logger = Logger(subsystem: "com.aloha.music", category: "ArtworkFlow")

    /// Mirrors the MSL `Uniforms`; both sides align the SIMD4 fields to 16 bytes.
    struct Uniforms {
        var size: SIMD2<Float>
        var time: Float
        var darkness: Float
        var blend: Float
        var contrast: Float
        var energy: Float = 0
        var pulse: Float = 0
        /// Spot levels for background bands 0–3 and 4–5 (`z`/`w` unused).
        var bandsLow: SIMD4<Float> = .zero
        var bandsHigh: SIMD4<Float> = .zero
        var melodyPulse: Float = 0
        var melody: Float = 0
        var detail: Float = 0

        init(size: SIMD2<Float>, time: Float, darkness: Float, blend: Float, contrast: Float,
             energy: Float = 0, bands: [Float] = [], pulse: Float = 0, melodyPulse: Float = 0,
             melody: Float = 0, detail: Float = 0) {
            self.size = size
            self.time = time
            self.darkness = darkness
            self.blend = blend
            self.contrast = contrast
            self.energy = energy
            self.pulse = pulse
            self.melodyPulse = melodyPulse
            self.melody = melody
            self.detail = detail
            func band(_ i: Int) -> Float { i < bands.count ? bands[i] : 0 }
            bandsLow = SIMD4(band(0), band(1), band(2), band(3))
            bandsHigh = SIMD4(band(4), band(5), 0, 0)
        }
    }

    private init() {
        preparedOnMainThread = Thread.isMainThread
        let device = MTLCreateSystemDefaultDevice()
        self.device = device
        queue = device?.makeCommandQueue()
        do {
            let library = try device?.makeLibrary(source: Self.shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library?.makeFunction(name: "artworkFlowVertex")
            descriptor.fragmentFunction = library?.makeFunction(name: "artworkFlowFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device?.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            pipeline = nil
            Self.logger.error("Artwork background pipeline failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    var isAvailable: Bool { pipeline != nil && queue != nil }

    func texture(from image: CGImage) throws -> MTLTexture? {
        guard let device else { return nil }
        return try MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
            .SRGB: false, .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
        ])
    }

    /// Returns the command buffer so host checks can read the real rendered pixels.
    @discardableResult
    func render(target: MTLTexture, current: MTLTexture, previous: MTLTexture?,
                uniforms: Uniforms, drawable: CAMetalDrawable? = nil) -> MTLCommandBuffer? {
        guard let pipeline, let queue, slots.wait(timeout: .now()) == .success else { return nil }
        guard let command = queue.makeCommandBuffer() else { slots.signal(); return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            slots.signal()
            return nil
        }
        var uniforms = uniforms
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(current, index: 0)
        encoder.setFragmentTexture(previous ?? current, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let drawable { command.present(drawable) }
        let slots = slots
        command.addCompletedHandler { _ in slots.signal() }
        command.commit()
        return command
    }

    /// Keeping MSL as a library source also supports this shared Swift package on
    /// iPadOS 16, without SwiftUI's iOS 17+ layerEffect or a bundled metallib lookup.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 position [[position]]; float2 uv; };
    struct Uniforms {
        float2 size;
        float time, darkness, blend, contrast, energy, pulse;
        float4 bandsLow, bandsHigh;
        float melodyPulse, melody, detail;
    };
    vertex Vertex artworkFlowVertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        return { float4(p * 2.0 - 1.0, 0.0, 1.0), float2(p.x, 1.0 - p.y) };
    }
    float2 rotatePoint(float2 p, float angle) {
        float s = sin(angle), c = cos(angle);
        return float2(c * p.x + s * p.y, c * p.y - s * p.x);
    }
    // The kick and bass, already eased by the motion model, give the whole
    // picture a swell. It rises over a beat, never in a single frame.
    float lowSwell(constant Uniforms &u) {
        return u.bandsLow.x * 0.6 + u.bandsLow.y * 0.4;
    }
    /// The colours come only from here: the original design's free-rotating
    /// cover layers. Bands never tint or lighten them, they only bend them.
    float3 coverLayers(texture2d<float> image, float2 uv, constant Uniforms &u) {
        constexpr sampler sampling(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 point = (uv - 0.5) * u.size;
        float side = max(u.size.x, u.size.y);
        float t = u.time;
        float zoom = 1.0 + u.energy * 0.02 + lowSwell(u) * 0.053 + u.pulse * 0.06 + u.melodyPulse * 0.03;
        // Independent, slow rotations reveal several regions of the same cover.
        // The diagonal-sized base never exposes a corner in either orientation.
        float2 base = rotatePoint(point, t * 0.065) / (length(u.size) * zoom) + 0.5;
        float3 color = image.sample(sampling, base).rgb;
        for (uint i = 1; i < 3; ++i) {
            float angle = i == 1 ? -t * 0.085 + 1.7 : t * 0.055 + 3.8;
            float2 offset = i == 1 ? float2(-0.36, -0.27) : float2(0.32, 0.30);
            offset += float2(sin(t * 0.09 + i), cos(t * 0.07 + i)) * (0.12 + u.melody * 0.045);
            float2 sampleUV = rotatePoint(point / (side * zoom) - offset, angle) + 0.5;
            float edge = min(min(sampleUV.x, sampleUV.y), min(1.0 - sampleUV.x, 1.0 - sampleUV.y));
            float alpha = smoothstep(0.0, 0.24, edge) * 0.78;
            color = mix(color, image.sample(sampling, sampleUV).rgb, alpha);
        }
        return color;
    }
    // One soft lens per background band. Low bands are large and near the
    // bottom, high bands small and near the top. A band moves its region purely
    // through shape: the artwork under it magnifies, twists and stretches along
    // an ellipse while the lens drifts outward. With every band at rest the
    // picture is exactly the original artwork flow.
    constant float2 spotHome[6] = {
        float2(0.24, 0.82), float2(0.78, 0.76), float2(0.30, 0.48),
        float2(0.72, 0.42), float2(0.46, 0.20), float2(0.82, 0.14)
    };
    constant float spotRadius[6] = { 0.60, 0.54, 0.46, 0.42, 0.37, 0.32 };
    /// How strongly each band magnifies the artwork under its lens.
    constant float spotLens[6] = { 0.413, 0.387, 0.333, 0.32, 0.307, 0.307 };
    /// How far each band twists it, in radians, alternating direction.
    constant float spotTwist[6] = { 0.336, -0.304, 0.288, -0.288, 0.304, -0.32 };
    float spotLevel(uint i, constant Uniforms &u) {
        return i < 4 ? u.bandsLow[i] : u.bandsHigh[i - 4];
    }
    float2 spotCenter(uint i, float level, constant Uniforms &u) {
        float phase = float(i) * 1.7;
        float2 outward = normalize(spotHome[i] - 0.5);
        return spotHome[i] + float2(sin(u.time * 0.07 + phase), cos(u.time * 0.06 + phase * 1.3)) * 0.07
            + outward * level * 0.12;
    }
    float2 spotLensUV(float2 screenUV, constant Uniforms &u) {
        float2 aspect = u.size / min(u.size.x, u.size.y);
        float2 shift = float2(0.0);
        float pull = 0.0;
        for (uint i = 0; i < 6; ++i) {
            float level = spotLevel(i, u);
            if (level < 0.001) continue;
            float2 delta = (screenUV - spotCenter(i, level, u)) * aspect;
            // Stretched along a slowly turning axis: a loud band bends an ellipse.
            float2 local = rotatePoint(delta, u.time * 0.05 + float(i) * 1.1);
            local *= float2(1.0 / (1.0 + level * 0.60), 1.0 + level * 0.20);
            float radius = spotRadius[i] * (0.9 + level * 0.15);
            float falloff = exp(-dot(local, local) / (radius * radius)) * level;
            float2 twisted = rotatePoint(delta, spotTwist[i] * falloff);
            float weight = falloff * spotLens[i];
            shift += (twisted * (1.0 - weight) - delta) / aspect;
            pull += weight;
        }
        // Where loud lenses overlap, cap the combined pull so the artwork never
        // folds over itself; it only magnifies harder.
        return screenUV + shift * min(1.0, 0.44 / max(pull, 0.001));
    }
    float3 artworkComposition(texture2d<float> image, float2 lensUV, float2 flowUV, constant Uniforms &u) {
        constexpr sampler sampling(coord::normalized, address::clamp_to_edge, filter::linear);
        float3 flow = coverLayers(image, flowUV, u);
        // Drift and tilt the softened cover without warping its large shapes.
        float2 imageSize = float2(image.get_width(), image.get_height());
        float shortSide = min(u.size.x, u.size.y);
        float2 motifSize = imageSize / max(imageSize.x, imageSize.y) * shortSide * 1.42;
        float wide = smoothstep(1.0, 1.6, u.size.x / u.size.y);
        float2 center = float2(mix(0.5, 0.65, wide), 0.48);
        float t = u.time;
        float2 drift = float2(sin(t * 0.27) * 0.085, sin(t * 0.21) * 0.055) * shortSide;
        float tilt = sin(t * 0.19) * 0.11;
        float breathing = 1.0 + u.energy * 0.013 + lowSwell(u) * 0.06 + u.pulse * 0.027;
        float2 point = (lensUV - center) * u.size - drift;
        float2 motifUV = rotatePoint(point, tilt) / (motifSize * breathing) + 0.5;
        // Feather the cover into the moving colors so its rectangular edge disappears.
        float2 margin = min(motifUV, 1.0 - motifUV);
        float2 feather = smoothstep(float2(0.0), float2(0.18), margin);
        return mix(flow, image.sample(sampling, motifUV).rgb, 0.54 * feather.x * feather.y);
    }
    fragment float4 artworkFlowFragment(Vertex v [[stage_in]],
        constant Uniforms &u [[buffer(0)]], texture2d<float> current [[texture(0)]],
        texture2d<float> previous [[texture(1)]]) {
        // The band lenses bend both the flowing layers and the motif. Shading
        // below keeps using the unbent screen position, so it never pumps.
        float2 lensUV = spotLensUV(v.uv, u);
        float2 uv = lensUV;
        float2 p = uv - 0.5;
        float t = u.time;
        // A continuous warp stretches the cover into broad folds at a steady
        // pace; the slow overall energy and the eased low end deepen it.
        // Kicks and melodic notes fold at about 60% of the original accents'
        // strength, eased by the motion model.
        float fold = 0.065 + u.energy * 0.02 + lowSwell(u) * 0.08
            + u.pulse * 0.06 + u.melody * 0.04 + u.melodyPulse * 0.028;
        // Treble adds a small local ripple, never whole-surface expansion.
        uv += float2(sin(p.y * 7.0 + t * 0.31), cos(p.x * 6.0 - t * 0.27)) * (u.detail * 0.008);
        uv += float2(sin(p.y * 4.8 + t * 0.13), cos(p.x * 4.1 - t * 0.11)) * fold;
        uv = rotatePoint(uv - 0.5, sin(t * 0.10) * 0.13 + u.pulse * 0.04) * 0.84 + 0.5;
        float3 color;
        if (u.blend >= 0.999) color = artworkComposition(current, lensUV, uv, u);
        else if (u.blend <= 0.001) color = artworkComposition(previous, lensUV, uv, u);
        else color = mix(artworkComposition(previous, lensUV, uv, u),
                         artworkComposition(current, lensUV, uv, u), u.blend);
        float luminance = dot(color, float3(0.299, 0.587, 0.114));
        color = clamp(luminance + (color - luminance) * 1.65, 0.0, 1.0);
        // The system appearance controls brightness, keeping the cover's hue.
        color *= mix(0.98, 0.73, u.darkness);
        // Compress near-white covers to leave room for the white player chrome.
        float peak = max(color.r, max(color.g, color.b));
        float brightness = dot(color, float3(0.299, 0.587, 0.114));
        // In light appearance a saturated channel can stay brighter than a near-white region.
        float colorAllowance = 0.65 * (1.0 - u.darkness) * (1.0 - u.contrast);
        float highlight = mix(peak, brightness, colorAllowance);
        float ceiling = mix(0.80, 0.68, u.darkness) - u.contrast * 0.10;
        color *= min(1.0, ceiling / max(highlight, 0.001));
        float lightBottomShade = smoothstep(0.55, 1.0, v.uv.y) * 0.05;
        float darkBottomShade = smoothstep(0.15, 1.0, v.uv.y) * 0.14;
        float bottomShade = mix(lightBottomShade, darkBottomShade, u.darkness);
        float edgeShade = smoothstep(0.28, 0.75, length(v.uv - 0.5)) * (0.10 * u.darkness);
        color *= 1.0 - bottomShade - edgeShade - u.contrast * 0.10;
        // Break up 8-bit output bands after all grading/shading. Screen-space
        // noise stays fixed when paused/reduced-motion and never flickers with time.
        float noise = fract(52.9829189 * fract(dot(v.position.xy,
            float2(0.06711056, 0.00583715)))) - 0.5;
        color = clamp(max(color, 0.015) + noise / 255.0, 0.0, 1.0);
        return float4(color, 1.0);
    }
    """
}

enum ArtworkFlowPreparation {
    private static let context = CIContext(options: [
        .cacheIntermediates: false, .workingFormat: CIFormat.RGBAh.rawValue
    ])

    private static func softenedImage(_ image: CGImage) -> CIImage {
        let fit = min(1, 320 / CGFloat(max(image.width, image.height)))
        let width = max(1, (CGFloat(image.width) * fit).rounded())
        let height = max(1, (CGFloat(image.height) * fit).rounded())
        let source = CIImage(cgImage: image).transformed(by: CGAffineTransform(
            scaleX: width / CGFloat(image.width), y: height / CGFloat(image.height)))
        return source.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [
            kCIInputRadiusKey: 14.0
        ]).cropped(to: source.extent)
    }

    static func soften(_ image: CGImage) -> CGImage? {
        let softened = softenedImage(image)
        return context.createCGImage(softened, from: softened.extent)
    }

    /// Keep blurred gradients in half-float precision until the final display pass.
    /// Upload directly: the ordinary CGImage texture-loader path quantizes to 8 bits.
    static func texture(_ image: CGImage, renderer: ArtworkFlowRenderer) -> MTLTexture? {
        guard let device = renderer.device else { return nil }
        let softened = softenedImage(image)
        let width = max(1, Int(ceil(softened.extent.width)))
        let height = max(1, Int(ceil(softened.extent.height)))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
            width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let rowBytes = width * 8
        var pixels = [UInt16](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { return }
            context.render(softened, toBitmap: address, rowBytes: rowBytes,
                bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAh,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: address, bytesPerRow: rowBytes)
        }
        return texture
    }
}

/// A small bounded cache survives closing the player. Returning to the same cover
/// reuses the softened GPU texture rather than competing with the transition again.
actor ArtworkFlowTextureCache {
    static let shared = ArtworkFlowTextureCache()
    private var tasks: [String: Task<MTLTexture?, Never>] = [:]
    private var order: [String] = []

    func texture(for image: CGImage, key: String?, renderer: ArtworkFlowRenderer) async -> MTLTexture? {
        let key = key.map { "\($0):\(image.width)x\(image.height)" }
        if let key, let task = tasks[key] { return await task.value }
        let task = Task.detached(priority: .userInitiated) {
            ArtworkFlowPreparation.texture(image, renderer: renderer)
        }
        if let key {
            tasks[key] = task
            order.append(key)
            while order.count > 4 { tasks.removeValue(forKey: order.removeFirst()) }
        }
        let texture = await task.value
        if texture == nil, let key {
            tasks.removeValue(forKey: key)
            order.removeAll { $0 == key }
        }
        return texture
    }
}

final class ArtworkFlowFrameProducer: @unchecked Sendable {
    // Only nextDrawable/present touch this layer on the worker. Geometry stays
    // on the main actor; the command retains its textures through completion.
    struct Frame: @unchecked Sendable {
        let surface: CAMetalLayer
        let renderer: ArtworkFlowRenderer
        let current: MTLTexture
        let previous: MTLTexture?
        let uniforms: ArtworkFlowRenderer.Uniforms

        func draw() {
            guard let drawable = surface.nextDrawable() else { return }
            renderer.render(target: drawable.texture, current: current, previous: previous,
                            uniforms: uniforms, drawable: drawable)
        }
    }

    private let queue = DispatchQueue(label: "wow.caicai.coda.artwork-flow", qos: .userInitiated,
                                      autoreleaseFrequency: .workItem)
    private let available = DispatchSemaphore(value: 1)

    @discardableResult
    func submit(_ frame: @escaping @Sendable () -> Void) -> Bool {
        guard available.wait(timeout: .now()) == .success else { return false }
        queue.async { [self] in
            defer { available.signal() }
            frame()
        }
        return true
    }
}


@MainActor
private final class AlohaFluidLinkTarget: NSObject {
    weak var view: AlohaFluidNativeView?
    @objc func step(_ link: CADisplayLink) { view?.step(link) }
}

@MainActor
final class AlohaFluidNativeView: UIView {
    private var renderer: ArtworkFlowRenderer?
    private var surface: CAMetalLayer?
    private let producer = ArtworkFlowFrameProducer()
    private let fallback = CAGradientLayer()
    private let target = AlohaFluidLinkTarget()
    private var initialization: Task<Void, Never>?
    private var pendingArtwork: (image: CGImage, id: ObjectIdentifier, key: String?)?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    private var running = false
    private var needsFrame = false
    private var reducedMotion = false
    private var motion = FluidBackgroundMotion()
    private var artworkID: ObjectIdentifier?
    private var preparation: Task<Void, Never>?
    private var current: MTLTexture?
    private var previous: MTLTexture?
    private var transitionStart: CFTimeInterval?
    private var dark: Float = 0
    private var targetDark: Float = 0
    private var increasedContrast = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        layer.addSublayer(fallback)
        NotificationCenter.default.addObserver(self, selector: #selector(suspendRendering),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumeRendering),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        target.view = self
        initialization = Task { [weak self] in
            let renderer = await ArtworkFlowRenderer.prepared()
            guard !Task.isCancelled, let self, renderer.isAvailable else { return }
            self.renderer = renderer
            let surface = CAMetalLayer()
            surface.device = renderer.device
            surface.pixelFormat = .bgra8Unorm
            surface.framebufferOnly = true
            surface.isOpaque = true
            surface.isHidden = true
            surface.presentsWithTransaction = false
            self.layer.addSublayer(surface)
            self.surface = surface
            self.layoutSurface()
            if let pending = self.pendingArtwork {
                self.pendingArtwork = nil
                self.prepare(pending.image, id: pending.id, key: pending.key)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit {
        NotificationCenter.default.removeObserver(self)
        link?.invalidate()
        initialization?.cancel()
        preparation?.cancel()
    }

    @objc private func suspendRendering() {
        link?.invalidate(); link = nil; lastTime = nil
        // Heat (Jack 2026-12-20): screen off, the spectrum
        // listener — and a fluid-only tap — come off entirely
        // rather than sampling behind a gate all night.
        Task { @MainActor in MusicSoundController.shared.suspendFluidSpectrum() }
    }
    @objc private func resumeRendering() {
        Task { @MainActor in MusicSoundController.shared.resumeFluidSpectrum() }
        lastTime = nil; updateLink(); drawFrame()
    }

    func update(artwork: UIImage?, artworkKey: String?, colors: AlohaReportArtworkColors, running: Bool,
                dark: Bool, increasedContrast: Bool, reduceMotion: Bool) {
        let redraw = self.running != running || self.increasedContrast != increasedContrast
            || self.reducedMotion != reduceMotion
            || (reduceMotion && targetDark != (dark ? 1 : 0))
        self.running = running
        self.reducedMotion = reduceMotion
        self.increasedContrast = increasedContrast
        targetDark = dark ? 1 : 0
        if reduceMotion || window == nil { self.dark = targetDark }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // NowPlayingFluidBackground.swift:670-673.
        fallback.colors = [UIColor(colors.primary).cgColor,
                           UIColor(colors.secondary).cgColor]
        fallback.startPoint = .zero
        fallback.endPoint = CGPoint(x: 1, y: 1)
        fallback.opacity = dark ? 0.73 : 0.98
        CATransaction.commit()
        if let artwork {
            let id = ObjectIdentifier(artwork)
            if id != artworkID, let image = artwork.cgImage {
                artworkID = id
                if renderer != nil { prepare(image, id: id, key: artworkKey) }
                else { pendingArtwork = (image, id, artworkKey) }
            }
        }
        if reduceMotion { motion.silence(); previous = nil; transitionStart = nil }
        updateLink()
        if redraw { drawFrame() }
    }

    private func prepare(_ image: CGImage, id: ObjectIdentifier, key: String?) {
        preparation?.cancel()
        guard let renderer else { return }
        preparation = Task { [weak self] in
            let texture = await ArtworkFlowTextureCache.shared.texture(for: image, key: key, renderer: renderer)
            guard !Task.isCancelled, let self, self.artworkID == id, let texture else { return }
            self.previous = self.reducedMotion ? nil : self.current
            self.current = texture
            self.transitionStart = self.previous == nil ? nil : CACurrentMediaTime()
            self.updateLink()
            self.drawFrame()
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    override func layoutSubviews() { super.layoutSubviews(); layoutSurface() }
    override func didMoveToWindow() { super.didMoveToWindow(); updateLink(); drawFrame() }

    private func layoutSurface() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if fallback.frame != bounds { fallback.frame = bounds }
        if surface?.frame != bounds { surface?.frame = bounds }
        CATransaction.commit()
        guard let surface, bounds.width > 0, bounds.height > 0 else { return }
        // Coda drawable cap (NowPlayingFluidBackground.swift:
        // 719): 960 on the long side, 640 in Low Power.
        // The 640/480 heat cap (2026-12-19) softened the
        // field's detail against Coda (Jack 2026-12-23:
        // dynamic background less accurate); restored.
        let limit: CGFloat = ProcessInfo.processInfo.isLowPowerModeEnabled ? 640 : 960
        let fit = min(1, limit / max(bounds.width, bounds.height))
        let size = CGSize(width: max(1, (bounds.width * fit).rounded()),
                          height: max(1, (bounds.height * fit).rounded()))
        guard surface.drawableSize != size else { return }
        surface.drawableSize = size
        drawFrame()
    }

    private func updateLink() {
        guard UIApplication.shared.applicationState != .background else {
            suspendRendering(); return
        }
        guard window != nil, surface != nil, current != nil,
              running || needsFrame || previous != nil
                || abs(dark - targetDark) > 0.001
                || (!reducedMotion && !motion.isAtRest) else {
            link?.invalidate(); link = nil; lastTime = nil
            return
        }
        guard link == nil else { return }
        let display = CADisplayLink(target: target, selector: #selector(AlohaFluidLinkTarget.step(_:)))
        display.preferredFramesPerSecond = 30
        display.add(to: .main, forMode: .common)
        link = display
    }

    fileprivate func step(_ display: CADisplayLink) {
        let now = CACurrentMediaTime()
        guard let lastTime else { self.lastTime = now; return }
        guard now - lastTime >= 1.0 / 32 else { return }
        let delta = min(now - lastTime, 0.1)
        self.lastTime = now
        dark += (targetDark - dark) * Float(1 - exp(-delta / 0.25))
        // Coda step (NowPlayingFluidBackground.swift:773-782):
        // live tap levels/onsets drive energy/pulse/spot
        // levels; paused or untappable (HLS) rests at zero
        // and the flow holds / time-flows as before.
        let spectrum = AlohaFluidSpectrum.shared.snapshot()
        let live = running && spectrum.live
        motion.advance(delta: delta,
                       levels: live ? spectrum.levels
                                    : [Double](repeating: 0, count: FluidBackgroundMotion.bandCount),
                       bassOnset: live ? spectrum.bassOnset : 0,
                       melodyOnset: live ? spectrum.melodyOnset : 0,
                       flowing: running)
        drawFrame()
        updateLink()
    }

    private func drawFrame() {
        guard UIApplication.shared.applicationState != .background else { return }
        guard window != nil, let renderer, let surface, let current,
              bounds.width > 0, bounds.height > 0 else { return }
        let blend = transitionStart.map { min(1, max(0, (CACurrentMediaTime() - $0) / 0.6)) } ?? 1
        let uniforms = ArtworkFlowRenderer.Uniforms(
            size: SIMD2(Float(bounds.width), Float(bounds.height)),
            time: Float(motion.time), darkness: dark,
            blend: Float(blend * blend * (3 - 2 * blend)),
            contrast: increasedContrast ? 1 : 0, energy: Float(motion.energy),
            bands: motion.bands.map(Float.init), pulse: Float(motion.pulse),
            melodyPulse: Float(motion.melodyPulse), melody: Float(motion.melody),
            detail: Float(motion.detail))
        let previous = previous
        if surface.isHidden {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.isHidden = false
            CATransaction.commit()
        }
        let frame = ArtworkFlowFrameProducer.Frame(surface: surface, renderer: renderer,
            current: current, previous: previous, uniforms: uniforms)
        needsFrame = !producer.submit { frame.draw() }
        if needsFrame { updateLink() }
        if blend >= 1 { self.previous = nil; transitionStart = nil }
    }
}


/// Three flowing strokes identify lossless audio
/// (NowPlayingQualityControl.swift `QualityWaveMark`, verbatim
/// geometry).
private struct AlohaQualityWaveMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width * 0.72
        for wave in 0..<3 {
            let offset = CGFloat(wave) * rect.width * 0.14
            for step in 0...32 {
                let t = CGFloat(step) / 32
                let point = CGPoint(
                    x: rect.minX + offset + width * t,
                    y: rect.midY - sin(t * .pi * 2) * rect.height * 0.38
                )
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }
}

/// 音源优选 (PlaybackSourcePicker.swift:12-147 +
/// PlaybackPreferenceSections.swift), opened from the quality
/// badge under the scrubber. Section order is Coda's: song +
/// 当前：平台 · 音质 header, 期望音质 (Wi-Fi / 蜂窝网络 sliders,
/// 当前网络 badge, 优先全景声， Coda footer), 切换到最佳音源 with
/// its footer, then one section per platform whose header is
/// 平台 · 账号/未登录 (PlaybackSourceAccountHeader :642-707)
/// and whose rows are SourceOptionLabel (DownloadSourcePicker
/// .swift:177-221) tier rows with 最佳 badge / checkmark /
/// chevron. Form is grouped; on iPad the page-form rows/style
/// apply (PageFormStyle.swift:29-56). Coda's accent is
/// Aloha's colour-theme accent here, not Coda red.
///
/// Aloha mapping: 音源 mode (PlaybackPreferenceSections
/// .swift:6-38), 本地 section (:148-172), custom-source
/// sections + 查询其余 (DownloadSourcePicker.swift:88-175,
/// PlaybackSourcePicker.swift:119-127), measured-bitrate
/// warning (:520-534) and platform catalogue load on
/// open (:241-360) are wired to Aloha's resolver/LX/
/// downloads/cache. A channel answers one stream per
/// ask, so a platform's catalogue is its channels'
/// answers; no tier is invented. Membership badge:
/// Aloha account records carry no membership tier, so
/// it shows only when a plugin profile reports one
/// (vipType). 扩展 channels group per platform
/// (Jack 2026-12-21), failed platforms show one
/// grey line, never stacked red channel errors.
/// Platform sections show answered tier rows only
/// (Jack 2026-12-21, Coda screenshot): untried parse
/// channels never stack into the song's section.
/// Tiers are asked one by one per platform
/// (loadPlatformCatalogue), so a platform lists
/// 标准/极高/无损/… rows only where a channel really
/// answered that tier, like Coda's Apple Music table.
/// Whole page re-audited item by item against Coda
/// (Jack 2026-12-21 完全一样): parallel loads
/// (:145-147), dismiss on track change (:150-152),
/// 查询其余 disabled/help (:119-127), best over
/// local+platforms+queried custom (:537-601),
/// current description (:520-534), row details
/// （期望音质 own section only, 正在播放 platform,
/// 已缓存 mark, :241-360), custom rows
/// (DownloadSourcePicker.swift:110-145). Data gaps
/// Aloha cannot fill are stated in the report, not
/// invented: a channel that answers one stream with
/// no permission table lists no restricted row (only
/// a plugin qualityOptions restriction locks a row),
/// membership name is 会员/非会员 (plugin reports
/// vipType only), and a spatial file's channel count
/// is not probed, so a sky claim stands on a lossless
/// file alone.
struct AlohaSourcePickerSheet: View {
    let player: PlayerViewModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var accounts = AlohaAccountStore.shared
    /// 优先全景声 mirror: the preference lives in UserDefaults
    /// (player.preferSpatialAudio), which Observation does not
    /// track, so the toggle drives this state and writes through.
    @State private var preferSpatialAudio: Bool
    /// Whether the cellular slider is the active one; polled
    /// while the page is open so the 当前网络 badge follows a
    /// network change.
    @State private var usesCellular: Bool
    /// Bumped on a slider commit so the stored stops redraw.
    @State private var qualityRevision = 0
    @State private var sourceMode: AlohaPlaybackSourceMode
    /// Custom row answers: "ok:<claim>" / "err:<reason>"
    /// (Coda DownloadCandidateResult found/failed).
    @State private var queriedCustom: [String: String] = [:]
    @State private var queryingCustom: Set<String> = []
    @State private var isQueryingRest = false
    @State private var queryRestTask: Task<Void, Never>?
    /// Coda localLoaded (:31, :145-147): best compares
    /// only once the local copies are in.
    @State private var localLoaded = false
    /// Coda currentBitrate (:25, measureBitrate
    /// :474-487): measured on open, shown in 当前行.
    @State private var measuredKbps: Int?
    /// Local copy file sizes by path, filled once after
    /// the local refresh: localTitle used to stat the
    /// file on every body pass, and this page's body
    /// re-runs on every query answer while scrolling
    /// (Jack 2026-12-23: 音源优选滑动卡).
    @State private var localFileSizes: [String: Double] = [:]
    /// The song the sheet opened for (Coda track, :13);
    /// playback moving on dismisses it (:150-152).
    private let openedTrackID: String?

    init(player: PlayerViewModel) {
        self.player = player
        self.openedTrackID = player.currentTrack?.videoId
        _preferSpatialAudio = State(initialValue: player.preferSpatialAudio)
        _usesCellular = State(initialValue: player.usesCellularQuality)
        _sourceMode = State(initialValue: player.playbackSourceMode)
    }

    var body: some View {
        // Stored stops are read from UserDefaults; a commit
        // bumps the revision to redraw them.
        let _ = qualityRevision
        // One snapshot per body pass (Jack 2026-12-23:
        // 音源优选滑动卡): platform/custom sections, best,
        // the checked row and the playing custom row used
        // to be recomputed inside every row — platformSections
        // alone ran once per channel row (currentRowID,
        // best) and customSourceSections once per custom
        // row (isPlayingCustomRow), so one scroll frame
        // rebuilt the whole catalogue dozens of times.
        let snap = makeSnapshot()
        return NavigationStack {
            Form {
                Group {
                if let track = player.currentTrack {
                    Section {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.title).font(.headline).lineLimit(2)
                            Text(snap.currentDescription)
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            if let warning = snap.currentWarning {
                                Text(warning).font(.caption).foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                if player.hasEnabledCustomSources || sourceMode == .custom {
                    sourceModeSection
                }
                expectedQualitySection
                bestSection(snap)
                localSection(snap)
                ForEach(snap.platformSections) { section in
                    platformSection(section, snap)
                }
                ForEach(snap.customSections) { section in
                    customSection(section, snap)
                }
                }
                .settingsGlassRows(store: player.themeSettingsStore)
            }
            // Whole page in the colour theme (Jack
            // 2026-12-24): glass rows on the theme canvas
            // + glow, theme accent tint — the settings
            // pages' construction. This replaces Coda's
            // pageFormRows/pageFormStyle system ground
            // (PageFormStyle.swift:29-56); the grouped
            // form and every row are unchanged.
            .settingsGlassPage(store: player.themeSettingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                }
                if player.hasEnabledCustomSources {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            startQueryingCustom()
                        } label: {
                            Label(L.string("coda.sourcePicker.queryRest"),
                                  systemImage: "magnifyingglass")
                        }
                        .disabled(isQueryingRest || !snap.hasUnaskedCustom)
                        .help(L.string("coda.sourcePicker.queryRestHelp"))
                    }
                }
            }
            .disabled(player.changingQuality)
            .overlay {
                if player.changingQuality {
                    VStack(spacing: 12) {
                        AlohaLoadingMark(size: 36, color: player.themeAccent)
                        Text(L.string("coda.sourcePicker.switching"))
                    }
                    .padding(16)
                        .background(player.themeSettings.themePanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            // Coda's separate tasks (:145-147): official +
            // platforms, local, bitrate — none waits on
            // another, so tiers list the moment a platform
            // answers.
            .task {
                Task { await accounts.refreshProfiles() }
                // Coda reloadOfficial spawns both loads
                // in parallel (:605-608), neither waits.
                async let official: Void = player.loadOfficialChannels()
                async let catalogue: Void = player.loadPlatformCatalogue()
                _ = await (official, catalogue)
            }
            .task {
                measuredKbps = await player.measureCurrentBitrateKbps()
            }
            // Custom rows ask themselves on open (Jack
            // 2026-12-21: no row sits at unqueried waiting
            // for a tap). Coda's own page seeds rows from
            // playback's recorded answers and asks the
            // rest only on query-rest
            // (PlaybackSourcePicker.swift:3-9,
            // DownloadSourceSearch.refresh/start); Aloha
            // keeps no such record, so opening asks, in
            // Coda's asking shape (askRemaining: one task
            // per platform, tiers highest first).
            .task {
                startQueryingCustom()
            }
            .task {
                await player.refreshLocalCopies()
                var sizes: [String: Double] = [:]
                for copy in player.localCopies {
                    if let size = (try? FileManager.default
                        .attributesOfItem(atPath: copy.url.path)[.size])
                        as? NSNumber {
                        sizes[copy.url.path] = size.doubleValue
                    }
                }
                if sizes != localFileSizes { localFileSizes = sizes }
                localLoaded = true
            }
            .task {
                while !Task.isCancelled {
                    // Write only on change: an @State write
                    // every 2s re-ran the whole page body
                    // mid-scroll even when nothing moved.
                    let cellular = player.usesCellularQuality
                    if cellular != usesCellular {
                        usesCellular = cellular
                    }
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            .onDisappear { queryRestTask?.cancel() }
            .onChange(of: player.currentTrack?.videoId) { id in
                if id != openedTrackID { dismiss() }
            }
        }
    }

    /// Everything one body pass renders, computed once
    /// (see body). Rows read these values instead of
    /// recomputing sections/best/checks per row.
    private struct PickerSnapshot {
        let platformSections: [PlatformSection]
        let customSections: [PlayerViewModel.CustomSourceSection]
        let best: BestCandidate?
        let currentRowID: String?
        let ownKey: String
        let playingCustomRowIDs: Set<String>
        let currentDescription: String
        let currentWarning: String?
        /// Coda search.hasUnasked (:124): a custom row
        /// not yet asked remains.
        let hasUnaskedCustom: Bool
        let isComparing: Bool
        /// Browsing platforms' signed-in profiles in
        /// order, for account headers: browsingPlatforms
        /// filters + sorts on every access, and every
        /// section header used to pay for it per pass.
        let browsingProfiles: [(provider: String,
                                profile: AlohaPlatformProfile?)]
    }

    private func makeSnapshot() -> PickerSnapshot {
        let custom = player.customSourceSections
        let platform = computePlatformSections(customSections: custom)
        let playingIDs = Set(custom.flatMap(\.rows)
            .filter { isPlayingCustomRow($0, customSections: custom) }
            .map(\.id))
        let currentRow = computeCurrentRowID(
            platformSections: platform, customSections: custom)
        return PickerSnapshot(
            platformSections: platform,
            customSections: custom,
            best: computeBest(platformSections: platform,
                              customSections: custom,
                              playingCustomRowIDs: playingIDs,
                              currentRowID: currentRow),
            currentRowID: currentRow,
            ownKey: ownSectionKey,
            playingCustomRowIDs: playingIDs,
            currentDescription: computeCurrentDescription(
                platformSections: platform, customSections: custom),
            currentWarning: currentWarning,
            hasUnaskedCustom: custom.flatMap(\.rows)
                .contains { queriedCustom[$0.id] == nil },
            isComparing: isComparing,
            browsingProfiles: AlohaPluginManager.shared
                .browsingPlatforms.map {
                    (provider: $0.provider, profile: $0.signedInProfile)
                })
    }

    // MARK: - 音源模式 (PlaybackPreferenceSections.swift:6-38)

    private var sourceModeSection: some View {
        Section {
            Picker(L.string("coda.sourcePicker.mode"), selection: Binding(
                get: { sourceMode },
                set: { sourceMode = $0; player.playbackSourceMode = $0 }
            )) {
                ForEach(AlohaPlaybackSourceMode.allCases) { mode in
                    Text(L.string(mode == .auto ? "coda.sourcePicker.mode.auto"
                        : mode == .official ? "coda.sourcePicker.mode.official"
                        : "coda.sourcePicker.mode.custom")).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("playbackSourceMode")
        } header: {
            Text(L.string("coda.sourcePicker.mode"))
        } footer: {
            Text(modeFooter)
        }
    }
    private var modeFooter: String {
        var text = L.string(sourceMode == .auto ? "coda.sourcePicker.mode.auto.summary"
            : sourceMode == .official ? "coda.sourcePicker.mode.official.summary"
            : "coda.sourcePicker.mode.custom.summary")
        if sourceMode.usesCustom, !player.hasEnabledCustomSources {
            text += L.string(sourceMode == .custom
                ? "coda.sourcePicker.mode.noCustomCustom"
                : "coda.sourcePicker.mode.noCustomAuto")
        }
        return text + L.string("coda.sourcePicker.mode.localFirst")
    }

    /// Ask every custom row not yet answered: on open
    /// automatically, and from query-rest for any row a
    /// cancelled pass left behind. Coda's asking shape
    /// (DownloadSourceSearch.askRemaining): one task per
    /// source+platform, its tiers highest first, so the
    /// best data (and the playing row's) lands first;
    /// unlike Coda's first-found stop, every tier is
    /// asked, so no row is left showing unqueried.
    /// Answers land in their rows as they arrive;
    /// leaving the page cancels the pass (onDisappear).
    private func startQueryingCustom() {
        guard !isQueryingRest, player.hasEnabledCustomSources,
              player.currentTrack != nil else { return }
        // Rows show what playback and earlier looks
        // already found before anything is asked
        // (DownloadSourceSearch.refresh,
        // DownloadSourceSearch.swift:200-235;
        // CustomSourceResults): a fresh recorded answer
        // or failure seeds its row, so reopening the
        // page does not re-ask every script.
        let customSections = player.customSourceSections
        let allCustomRows = customSections.flatMap(\.rows)
        for row in allCustomRows
        where queriedCustom[row.id] == nil {
            if let recorded = player.recordedCustomAnswer(row) {
                queriedCustom[row.id] = "ok:"
                    + (recorded.claim ?? "") + "\u{1}"
                    + recorded.detail + "\u{1}"
                    + recorded.heldTitle
            } else if let failure = player.recordedCustomFailure(row),
                      !isPlayingCustomRow(row, customSections: customSections) {
                queriedCustom[row.id] = "err:" + failure
            }
        }
        // Playback itself is the playing row's answer:
        // seed it instead of re-asking the source, whose
        // fresh check can fail (matched ID not in
        // allSongIDs, source now refusing) and leave
        // 正在播放 beside 本次查询失败. Coda seeds rows
        // from playback's recorded answers
        // (DownloadSourceSearch.refresh/start).
        for row in allCustomRows
        where isPlayingCustomRow(row, customSections: customSections)
            && queriedCustom[row.id] == nil {
            var detail = (player.currentQualityLevel ?? row.level).title
            if let kbps = player.currentMeasuredBitrateKbps {
                detail += " · " + L.string("coda.sourcePicker.approx")
                    + "\(kbps) kbps"
            }
            queriedCustom[row.id] = "ok:\u{1}" + detail + "\u{1}" + detail
        }
        var groups: [String: [PlayerViewModel.CustomSourceRow]] = [:]
        var order: [String] = []
        for row in allCustomRows
        where queriedCustom[row.id] == nil
            && !queryingCustom.contains(row.id)
            // The playing row is seeded from playback
            // above; never re-ask it (Jack 2026-12-23).
            && !isPlayingCustomRow(row, customSections: customSections) {
            let key = "\(row.provider)|\(row.platform.rawValue)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(row)
        }
        guard !order.isEmpty else { return }
        isQueryingRest = true
        queryRestTask = Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                for key in order {
                    let rows = (groups[key] ?? []).sorted {
                        rank($0.level) > rank($1.level)
                    }
                    group.addTask { @MainActor in
                        for row in rows {
                            if Task.isCancelled { break }
                            await askCustomRow(row)
                        }
                    }
                }
            }
            isQueryingRest = false
        }
    }

    /// Ask one custom row and land its answer in the row
    /// (Coda search.query/ask): found shows its detail,
    /// failed shows its reason and can be asked again.
    @MainActor
    private func askCustomRow(_ row: PlayerViewModel.CustomSourceRow) async {
        // The playing row's seed is playback's own
        // answer; a query never overwrites it, not
        // even by tapping the row (Jack 2026-12-23).
        if isPlayingCustomRow(row),
           queriedCustom[row.id]?.hasPrefix("ok:") == true {
            return
        }
        queryingCustom.insert(row.id)
        do {
            let answer = try await player.queryCustomRow(row)
            queriedCustom[row.id] = "ok:" + (answer.claim ?? "")
                + "\u{1}" + answer.detail
                + "\u{1}" + answer.heldTitle
        } catch {
            // A failed re-ask never replaces the playing
            // row's seed with 本次查询失败 beside
            // 正在播放 (Jack 2026-12-23).
            if !(isPlayingCustomRow(row)
                 && queriedCustom[row.id]?.hasPrefix("ok:") == true) {
                // The one error entry (L.errorText): a core
                // SourceError follows the interface language,
                // never its English errorDescription.
                queriedCustom[row.id] = "err:" + L.errorText(error)
            }
        }
        queryingCustom.remove(row.id)
    }

    // MARK: - 本地 (PlaybackSourcePicker.swift:148-172)

    @ViewBuilder
    private func localSection(_ snap: PickerSnapshot) -> some View {
        if !player.localCopies.isEmpty {
            Section {
                ForEach(player.localCopies) { copy in
                    let current = player.isPlayingLocal(copy)
                    Button { if !current { player.chooseLocal(copy) } } label: {
                        AlohaSourceOptionLabel(
                            title: localTitle(copy),
                            // Coda localRow (:165-172):
                            // 已下载 · FORMAT / 已缓存 · 来源，
                            // then 正在播放； the playing copy
                            // carries the measured warning.
                            detail: localDetail(copy, current: current),
                            warning: current ? snap.currentWarning : nil,
                            isBest: snap.best?.localID == copy.id,
                            isCurrent: current, accent: player.themeAccent)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(L.string("coda.sourcePicker.local"))
            } footer: {
                Text(L.string("coda.sourcePicker.localFooter"))
            }
        }
    }

    private func localDetail(_ copy: PlayerViewModel.LocalCopy,
                             current: Bool) -> String {
        var detail = L.string(copy.isCached
            ? "coda.sourcePicker.cached" : "coda.sourcePicker.downloaded")
        if let label = copy.formatLabel, !label.isEmpty {
            detail += " · " + (copy.isCached
                ? player.channelDisplayName(for: label)
                : label.uppercased())
        }
        if current {
            detail += " · " + L.string("coda.sourcePicker.playing")
        }
        return detail
    }

    // MARK: - 自定义音源 (DownloadSourcePicker.swift:88-175)

    private func customSection(_ section: PlayerViewModel.CustomSourceSection,
                               _ snap: PickerSnapshot) -> some View {
        Section {
            if section.rows.isEmpty {
                Text(L.string("coda.sourcePicker.customNotLoaded"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(section.rows) { row in
                customRow(row, snap)
            }
        } header: {
            // Coda header (:102-107): name, mini spinner
            // while the source loads.
            HStack(spacing: 6) {
                Text(section.name)
                if section.rows.contains(where: {
                    queryingCustom.contains($0.id)
                }) {
                    AlohaLoadingMark(size: 14)
                }
            }
            .textCase(nil)
        }
    }
    private func customRow(_ row: PlayerViewModel.CustomSourceRow,
                           _ snap: PickerSnapshot) -> some View {
        // Coda candidateRow (DownloadSourcePicker.swift
        // :110-145): unasked tap asks (one request),
        // found tap picks it, failed shows its reason
        // and can be asked again.
        let answer = queriedCustom[row.id]
        let found = answer?.hasPrefix("ok:") == true
        let isCurrent = snap.playingCustomRowIDs.contains(row.id)
        let querying = queryingCustom.contains(row.id)
        let canAsk = !found && !querying
        return Button {
            if found {
                // Picking the pin reuses its recorded
                // address (Coda choose(.custom(pin))).
                player.chooseCustomRow(row)
            } else if canAsk {
                Task { @MainActor in await askCustomRow(row) }
            }
        } label: {
            AlohaSourceOptionLabel(
                title: "\(platformName(row.platform)) · \(customTokenTitle(row))",
                detail: customDetail(row, answer: answer,
                                     isCurrent: isCurrent, querying: querying),
                warning: customWarning(row, answer: answer),
                isLoading: querying,
                isAvailable: found || isCurrent || canAsk,
                isBest: snap.best?.customRowID == row.id,
                isCurrent: isCurrent, accent: player.themeAccent)
        }
        .buttonStyle(.plain)
        .disabled(!found && !canAsk)
    }

    /// The tier a found custom row holds: the recorded
    /// answer's held tier (Coda Found.quality), else the
    /// tier it was asked for. The claim alone is the
    /// token asked, which a stepping-down script does
    /// not hold.
    private func customLevel(_ row: PlayerViewModel.CustomSourceRow)
        -> AlohaExpectedQualityLevel {
        player.recordedCustomAnswer(row)?.heldLevel ?? row.level
    }

    private func customDetail(_ row: PlayerViewModel.CustomSourceRow,
                              answer: String?, isCurrent: Bool,
                              querying: Bool) -> String {
        if querying { return L.string("coda.sourcePicker.querying") }
        guard let answer else {
            return L.string("coda.sourcePicker.notQueried")
        }
        if answer.hasPrefix("err:") {
            // The playing row never shows a query
            // failure: playback is its answer, seeded
            // above, and a failed re-ask must not
            // contradict 当前行 (Jack 2026-12-23:
            // 网易 · 母带 playing, 网易 rows all
            // 限制请求）. Show the playing tier.
            if isCurrent {
                var detail = (player.currentQualityLevel
                    ?? row.level).title
                if let kbps = player.currentMeasuredBitrateKbps {
                    detail += " · "
                        + L.string("coda.sourcePicker.approx")
                        + "\(kbps) kbps"
                }
                return detail
            }
            return String(answer.dropFirst(4))
        }
        // Coda detail (:146-167), formatted where the
        // probe data is (queryCustomRow): 档名 · 约kbps
        // · 格式 · 大小 · 秒数. The check alone marks
        // the playing row; no 正在播放 suffix.
        let fields = answer.dropFirst(3)
            .split(separator: "\u{1}", omittingEmptySubsequences: false)
        return fields.count > 1 ? String(fields[1])
            : customLevel(row).title
    }

    /// Coda tokenTitle (LXQualityToken.swift:35-38,
    /// :41-56): the tier's unified name, branded where
    /// the token names a distinct product — flac24bit
    /// reads Hi-Res（24bit）, the spatial mixes keep
    /// 空间音频/沉浸环绕声/杜比全景声/臻品全景声 beside
    /// 全景声.
    private func customTokenTitle(
        _ row: PlayerViewModel.CustomSourceRow) -> String {
        let name: String?
        switch row.quality {
        case .flac24bit, .q24bit: name = "24bit"
        case .spatial: name = L.string("coda.quality.brand.spatial")
        case .sky: name = L.string("coda.quality.brand.sky")
        case .atmos: name = L.string("coda.quality.brand.atmos")
        case .atmosPlus: name = L.string("coda.quality.brand.atmosPlus")
        default: name = nil
        }
        guard let name else { return row.level.title }
        return row.level.title + "（" + name + "）"
    }

    /// Coda localRow title (unifiedLocal, Models.swift
    /// :826-830): the tier name with its measured
    /// bitrate, estimated from size over duration.
    private func localTitle(_ copy: PlayerViewModel.LocalCopy) -> String {
        guard let level = copy.level else {
            return L.string("coda.sourcePicker.local")
        }
        var title = level.title
        let duration = player.currentTrack?.durationSeconds ?? 0
        if duration > 0,
           let size = localFileSizes[copy.url.path], size > 0 {
            let kbps = size * 8 / duration / 1000
            let rounded = String(format: "%.1f", kbps)
            let text = rounded.hasSuffix(".0")
                ? String(rounded.dropLast(2)) : rounded
            title += " · " + L.string("coda.sourcePicker.approx")
                + text + " kbps"
        }
        return title
    }

    /// Red line when the found file holds less than the
    /// tier asked for (Coda warning, :161-167).
    private func customWarning(_ row: PlayerViewModel.CustomSourceRow,
                               answer: String?) -> String? {
        guard let answer, answer.hasPrefix("ok:") else { return nil }
        let held = customLevel(row)
        guard held.codaRank < row.level.codaRank else { return nil }
        // Coda warning (Models.swift:767-773):
        // 标称音质与实际不符：实际为<held title>.
        let fields = answer.dropFirst(3)
            .split(separator: "\u{1}", omittingEmptySubsequences: false)
        let heldTitle = fields.count > 2 ? String(fields[2]) : held.title
        return String(format: L.string("coda.sourcePicker.belowTier"),
                      heldTitle)
    }

    // MARK: - 期望音质 (PlaybackPreferenceSections.swift:40-151)

    private var expectedQualitySection: some View {
        Section {
            qualitySliderRow(metered: false)
            qualitySliderRow(metered: true)
            Toggle(isOn: Binding(
                get: { preferSpatialAudio },
                set: {
                    preferSpatialAudio = $0
                    player.preferSpatialAudio = $0
                }
            )) {
                Label(L.string("coda.sourcePicker.preferSpatial"),
                      systemImage: "headphones")
            }
            .accessibilityIdentifier("preferSpatialAudio")
        } header: {
            Text(L.string("coda.sourcePicker.expectedQuality"))
        } footer: {
            Text(L.string("coda.sourcePicker.expectedFooter"))
        }
    }

    /// The stop a slider shows: the stored stop, else the
    /// removed 音质 tier's migration stop （高 -> 极高，
    /// 无损优先 -> 无损）, so the page opens on what
    /// playback asks for.
    private func shownLevel(metered: Bool) -> AlohaExpectedQualityLevel {
        player.expectedQuality(metered: metered)
            ?? player.migratedExpectedQualityLevel
    }

    private func qualitySliderRow(metered: Bool) -> some View {
        AlohaQualitySliderRow(
            title: L.string(metered
                ? "coda.sourcePicker.cellular" : "coda.sourcePicker.wifi"),
            symbol: metered ? "antenna.radiowaves.left.and.right" : "wifi",
            isActive: usesCellular == metered,
            accent: player.themeAccent,
            stored: shownLevel(metered: metered)
        ) { level in
            commit(level, metered: metered)
        }
    }

    /// Coda's commit: store the stop; the active network's
    /// slider also moves the song that is playing to it.
    private func commit(_ level: AlohaExpectedQualityLevel, metered: Bool) {
        guard player.expectedQuality(metered: metered) != level else { return }
        player.setExpectedQuality(level, metered: metered)
        qualityRevision &+= 1
        if usesCellular == metered, player.currentTrack != nil, player.offersQuality {
            player.playQuality(level.preference)
        }
    }

    // MARK: - 切换到最佳音源 (PlaybackSourcePicker.swift:94-102,
    // :441-601 best / bestDescription / isPlaying)

    /// One candidate for best: a succeeded attempt with a
    /// known tier, or the lossless request when the song can
    /// switch quality and is not there yet.
    private struct BestCandidate {
        let rowID: String?
        let provider: String?
        let platformName: String
        /// The tier to ask for when this candidate wins.
        let level: AlohaExpectedQualityLevel
        /// The tier the file holds (Coda effectiveQuality,
        /// Models.swift:762-764): what best compares,
        /// never the name a source gives it.
        var effectiveLevel: AlohaExpectedQualityLevel? = nil
        let isCurrent: Bool
        var localID: String? = nil
        var customRowID: String? = nil
        var customRow: PlayerViewModel.CustomSourceRow? = nil
        var platform: MusicPlatform? = nil
        /// Custom tie-break (DownloadSourceSearch.bestPin,
        /// :156-168): larger file wins at one tier.
        var byteCount: Int64 = 0
        var held: AlohaExpectedQualityLevel {
            effectiveLevel ?? level
        }
    }

    /// Coda isComparing (:513-517): platforms, the
    /// custom search the user asked for, local load.
    private var isComparing: Bool {
        player.isLoadingPlatformTiers || !localLoaded
            || isQueryingRest || !queryingCustom.isEmpty
    }

    private func computeBest(
        platformSections: [PlatformSection],
        customSections: [PlayerViewModel.CustomSourceSection],
        playingCustomRowIDs: Set<String>,
        currentRowID: String?
    ) -> BestCandidate? {
        var candidates: [BestCandidate] = []
        // Local first: a local file wins a tie
        // (PlaybackSourcePicker.swift:521-546). The
        // playing copy is checked against its measured
        // bitrate (checkedAgainstPlayback, :428-431).
        for copy in player.localCopies {
            if let level = copy.level {
                let current = player.isPlayingLocal(copy)
                candidates.append(BestCandidate(
                    rowID: nil, provider: nil,
                    platformName: L.string(copy.isCached
                        ? "coda.sourcePicker.cachedFile" : "coda.sourcePicker.downloadedFile"),
                    level: level,
                    effectiveLevel: current
                        ? player.currentQualityWarningLevel ?? level
                        : level,
                    isCurrent: current,
                    localID: copy.id))
            }
        }
        // Platform rows in section order — own platform,
        // then the other platforms in fixed order — with
        // restricted tiers left out (best filters
        // isPlayable, :530-538) and the playing row
        // checked against playback.
        for row in platformSections.flatMap(\.rows) {
            guard let level = row.level, row.isPlayable else { continue }
            let current = row.id == currentRowID
            candidates.append(BestCandidate(
                rowID: row.id, provider: row.provider,
                platformName: player.channelDisplayName(for: row.provider),
                level: level,
                effectiveLevel: current
                    ? player.currentQualityWarningLevel
                        ?? row.effectiveLevel
                    : row.effectiveLevel,
                isCurrent: current))
        }
        // Queried custom sources join the comparison
        // (Coda best :521-546, search.best); unqueried
        // rows never count. Only the best custom answer
        // joins (search.best is one pin): higher held
        // tier, then larger file (bestPin, :156-168).
        var customBest: BestCandidate?
        for section in customSections {
            for row in section.rows
            where queriedCustom[row.id]?.hasPrefix("ok:") == true {
                let recorded = player.recordedCustomAnswer(row)
                let candidate = BestCandidate(
                    rowID: nil, provider: row.provider,
                    platformName: section.name + " · "
                        + platformName(row.platform),
                    level: row.level,
                    effectiveLevel: customLevel(row),
                    isCurrent: playingCustomRowIDs.contains(row.id),
                    customRowID: row.id, customRow: row,
                    platform: row.platform,
                    byteCount: recorded?.byteCount ?? 0)
                if let kept = customBest {
                    let keptRank = kept.held.codaRank
                    let rank = candidate.held.codaRank
                    if rank > keptRank
                        || rank == keptRank
                            && candidate.byteCount > kept.byteCount {
                        customBest = candidate
                    }
                } else {
                    customBest = candidate
                }
            }
        }
        if let customBest { candidates.append(customBest) }
        // Strictly-greater preference wins, so a tie
        // keeps the earlier candidate: local, own
        // platform, the other platforms in order, then
        // custom (best, :521-546; preference, :548-560).
        var result: BestCandidate?
        for candidate in candidates
        where result.map({
            candidate.held.bestPreference(
                preferSpatial: preferSpatialAudio)
                > $0.held.bestPreference(
                    preferSpatial: preferSpatialAudio)
        }) ?? true {
            result = candidate
        }
        return result
    }

    private func rank(_ level: AlohaExpectedQualityLevel) -> Int {
        level.codaRank
    }

    private func bestDescription(_ snap: PickerSnapshot) -> String {
        guard let best = snap.best else {
            return snap.isComparing
                ? L.string("coda.sourcePicker.bestComparing")
                : L.string("coda.sourcePicker.bestNone")
        }
        // Coda bestDescription (:567-589): platform ·
        // unifiedTitle, the name alone (Apple Music ·
        // 母带, never 母带 · 24 bit).
        return "\(best.platformName) · \(best.held.title)"
    }

    private func bestSection(_ snap: PickerSnapshot) -> some View {
        Section {
            Button {
                guard let best = snap.best, !best.isCurrent else { return }
                if let localID = best.localID,
                   let copy = player.localCopies.first(where: { $0.id == localID }) {
                    player.chooseLocal(copy)
                } else if let customRow = best.customRow {
                    player.chooseCustomRow(customRow)
                } else if let provider = best.provider {
                    let row = snap.platformSections.flatMap(\.rows)
                        .first { $0.id == best.rowID }
                    player.chooseChannel(provider: provider, level: best.level,
                                         platform: row?.platform ?? best.platform,
                                         songID: row?.songID)
                }
            } label: {
                AlohaSourceOptionLabel(
                    title: L.string("coda.sourcePicker.best"),
                    detail: bestDescription(snap),
                    isLoading: snap.isComparing && snap.best == nil,
                    isAvailable: snap.best != nil && snap.best?.isCurrent != true,
                    accent: player.themeAccent)
            }
            .buttonStyle(.plain)
            .disabled(snap.best == nil || snap.best?.isCurrent == true)
        } footer: {
            Text(L.string(player.hasEnabledCustomSources
                ? "coda.sourcePicker.bestFooterCustom"
                : "coda.sourcePicker.bestFooter"))
        }
    }

    // MARK: - Platform sections (officialSection :241-296,
    // platformSection :322-360)

    /// One row: a resolver attempt, or an official channel
    /// the resolver has not tried for this song.
    private struct ChannelRow: Identifiable {
        let provider: String
        let platform: MusicPlatform
        let attempt: ResolveAttempt?
        /// Set for a row from tier-by-tier probing: the
        /// tier that channel really answered.
        var tierLevel: AlohaExpectedQualityLevel? = nil
        /// The plugin's own row title (Coda option.title),
        /// when the tier table carried one.
        var title: String? = nil
        /// Why the account cannot play this tier (Coda
        /// option.restriction, Models.swift:758-765).
        var restriction: String? = nil
        /// The tier the file actually holds when below
        /// the named tier (Coda option.actual).
        var actualLevel: AlohaExpectedQualityLevel? = nil
        var songID: String? = nil
        var id: String { "\(platform.rawValue)|\(provider)|\(level?.rawValue ?? "")" }
        var level: AlohaExpectedQualityLevel? {
            if let tierLevel { return tierLevel }
            guard case .succeeded(let format) = attempt?.outcome else { return nil }
            return AlohaExpectedQualityLevel.claimed(format)
        }
        /// What best compares (Coda effectiveQuality).
        var effectiveLevel: AlohaExpectedQualityLevel? {
            actualLevel ?? level
        }
        var isPlayable: Bool {
            if restriction != nil { return false }
            if tierLevel != nil { return true }
            if case .succeeded = attempt?.outcome { return true }
            return attempt == nil
        }
        /// The red line under the row (Coda
        /// AudioQualityOption.warning, Models
        /// .swift:767-774): a refusal, or a named tier
        /// the file does not hold.
        var warning: String? {
            if let restriction { return restriction }
            guard let actualLevel, let level,
                  actualLevel.codaRank < level.codaRank
            else { return nil }
            return String(format: L.string(
                "coda.sourcePicker.belowTier"), actualLevel.title)
        }
    }

    /// One platform's section (Coda platformSection
    /// :298-330, Jack 2026-12-21): 扩展 channels each
    /// belong to their own platform (QQ/YouTube/波点/
    /// 酷狗/酷我/咪咕/汽水/网易…), never one 扩展
    /// section stacking every channel.
    private struct PlatformSection: Identifiable {
        let key: String
        let title: String
        let rows: [ChannelRow]
        var id: String { key }
    }

    /// The platform a channel belongs to: a plugin
    /// source id naming a platform (qq/aloha-qq/…)
    /// is that platform; catalog attempts group by
    /// their catalog platform; anything else is its
    /// own section under its channel name.
    private func sectionKey(provider: String, platform: MusicPlatform) -> String {
        var bare = provider.hasPrefix("plugin:")
            ? String(provider.dropFirst("plugin:".count)) : provider
        if bare.hasPrefix("aloha-") { bare = String(bare.dropFirst("aloha-".count)) }
        let platforms: Set<String> = ["qq", "netease", "kuwo", "migu",
                                      "kugou", "bodian", "qishui",
                                      "youtube", "spotify", "apple"]
        if platforms.contains(bare) { return bare }
        if platform != .ext { return platform.rawValue }
        return bare
    }

    private func sectionTitle(key: String) -> String {
        if let platform = MusicPlatform(rawValue: key) {
            return platformName(platform)
        }
        return player.channelDisplayName(for: key)
    }

    /// The song's own platform first (Coda's official
    /// section), then every other platform tried, in
    /// attempt order. Untried 官方源 channels join the
    /// song's platform section.
    private func computePlatformSections(
        customSections: [PlayerViewModel.CustomSourceSection]
    ) -> [PlatformSection] {
        var order: [String] = []
        var grouped: [String: [ChannelRow]] = [:]
        func add(_ key: String, _ row: ChannelRow) {
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(row)
        }
        for answer in player.platformTierAnswers {
            add(sectionKey(provider: answer.provider, platform: answer.platform),
                ChannelRow(provider: answer.provider,
                           platform: answer.platform, attempt: nil,
                           tierLevel: answer.level,
                           title: answer.title,
                           restriction: answer.restriction,
                           actualLevel: answer.actualLevel,
                           songID: answer.songID))
        }
        for attempt in player.channelAttempts where !attempt.provider.hasPrefix("lx:") {
            // The playing attempt stays as a fallback row
            // until probing confirms its tier; other
            // attempts are superseded by tier answers.
            guard case .succeeded = attempt.outcome else { continue }
            let key = sectionKey(provider: attempt.provider, platform: attempt.platform)
            let level = AlohaExpectedQualityLevel.claimed(
                { if case .succeeded(let format) = attempt.outcome { return format }
                  return nil }())
            if grouped[key]?.contains(where: { $0.level == level && level != nil }) == true {
                continue
            }
            add(key, ChannelRow(provider: attempt.provider,
                                platform: attempt.platform, attempt: attempt,
                                songID: attempt.songID))
        }
        let own = ownSectionKey
        // Coda platformIDs (:298-305): every enabled
        // browsing platform gets a section, even before
        // it answers; an empty one shows the grey
        // no-quality line. Parse channels （咪咕/念心/
        // VKeys/GD音乐台/星海/HYW) are not platforms and
        // never appear as rows (Jack 2026-12-21).
        let browsing = AlohaPluginManager.shared.browsingPlatforms
        for platform in browsing {
            let key = sectionKey(provider: platform.provider, platform: .ext)
            if grouped[key] == nil { order.append(key); grouped[key] = [] }
        }
        // Every catalog platform the song has an ID for
        // gets a section (loadPlatforms :322-360), even
        // before its channels answer.
        for platform in [MusicPlatform.qq, .netease, .kuwo, .migu]
        where player.currentTrack?.allSongIDs[platform] != nil
            && !order.contains(platform.rawValue) {
            order.append(platform.rawValue)
        }
        if !order.contains(own) { order.insert(own, at: 0) }
        // Fixed platform order, never answer-arrival
        // order: the song's own platform first (Coda's
        // official section), then the other enabled
        // platforms in the user's order
        // (platformIDs, PlaybackSourcePicker
        // .swift:284-295, over browsingProviders in
        // AggregateMode.order), then the catalog
        // platforms in Coda's searchable order
        // wy/tx/kw/mg (CustomAudioSource.swift:17),
        // then any other section by key. Sections used
        // to jump as tier answers landed.
        let browsingOrder = browsing.map {
            sectionKey(provider: $0.provider, platform: .ext)
        }
        let catalogOrder = ["netease", "qq", "kuwo", "migu"]
        func sectionRank(_ key: String) -> (Int, Int, String) {
            if key == own { return (0, 0, "") }
            if let index = browsingOrder.firstIndex(of: key) {
                return (1, index, "")
            }
            if let index = catalogOrder.firstIndex(of: key) {
                return (2, index, "")
            }
            return (3, 0, key)
        }
        order.sort {
            let a = sectionRank($0), b = sectionRank($1)
            if a.0 != b.0 { return a.0 < b.0 }
            if a.1 != b.1 { return a.1 < b.1 }
            return a.2 < b.2
        }
        var sections = order.map {
            PlatformSection(key: $0, title: sectionTitle(key: $0),
                            rows: tierRows(grouped[$0] ?? []))
        }
        // Coda platformOptions (:340-360): the served
        // tier is appended to its platform's options
        // when the loaded table lacks it, so the check
        // always has its row. Aloha's table comes from
        // tier probing / qualityOptions, which can
        // miss the playing tier entirely (a 母带
        // stream served by an official channel probing
        // only up to 无损 recorded Hi-Res), leaving
        // 当前行 reading QQ音乐 · 母带 · 1591 kbps
        // with no checked row below (Jack 2026-12-21).
        if let key = playingSectionKey(customSections: customSections),
           let level = player.currentQualityLevel, level != .highest,
           let index = sections.firstIndex(where: { $0.key == key }),
           !sections[index].rows.contains(where: { $0.level == level }) {
            let attempt = playingAttempt
            let row = ChannelRow(
                provider: attempt?.provider
                    ?? sections[index].rows.first?.provider ?? key,
                platform: attempt?.platform ?? ownPlatform,
                attempt: attempt, tierLevel: level,
                songID: attempt?.songID)
            sections[index] = PlatformSection(
                key: key, title: sections[index].title,
                rows: tierRows(sections[index].rows + [row]))
        }
        return sections
    }

    /// The succeeded attempt serving playback.
    private var playingAttempt: ResolveAttempt? {
        player.channelAttempts.first {
            if case .succeeded = $0.outcome { return true }
            return false
        }
    }

    /// The section the playing stream belongs to, for
    /// the check (Coda isCurrentPlatform /
    /// isCurrentOfficial, :363-375: the serving
    /// platform at the served tier, never while a
    /// local copy plays). A custom (LX) stream checks
    /// in its custom section instead; one with no
    /// custom row falls back to the song's own
    /// section, where 当前行 names it.
    private func playingSectionKey(
        customSections: [PlayerViewModel.CustomSourceSection]
    ) -> String? {
        guard player.currentTrack != nil,
              !player.isPlayingLocalFile else { return nil }
        // No succeeded attempt, no known serving
        // channel: currentQualityLevel then falls
        // back to the slider stop, which must not
        // invent a checked row.
        guard let attempt = playingAttempt else { return nil }
        if attempt.provider.hasPrefix("lx:"),
           customSections.contains(where: {
               $0.rows.contains { $0.provider == attempt.provider }
           }) {
            return nil
        }
        return sectionKey(provider: attempt.provider,
                          platform: attempt.platform)
    }

    /// Coda platform rows are tiers only (:322-360):
    /// one row per answered tier, ascending （标准/
    /// 极高/无损/母带）, best badge + check on the
    /// playing/best tier. Untried and failed channels
    /// never show as rows; a platform with no answered
    /// tier shows one grey line instead.
    private func tierRows(_ rows: [ChannelRow]) -> [ChannelRow] {
        var byLevel: [AlohaExpectedQualityLevel: ChannelRow] = [:]
        for row in rows {
            guard let level = row.level else { continue }
            if let kept = byLevel[level] {
                // A playable row wins over a locked one at
                // the same tier (Coda unified keeps the
                // first option per tier, Models
                // .swift:885-892; Aloha's table merges
                // several channels, so a refusal from one
                // must not lock a tier another serves).
                // Then the playing channel keeps its tier
                // row; otherwise the plugin-titled row
                // wins over a probed spec title.
                if (!kept.isPlayable && row.isPlayable)
                    || (kept.isPlayable == row.isPlayable
                        && kept.provider != playingProvider
                        && (row.provider == playingProvider
                            || (kept.title == nil && row.title != nil))) {
                    byLevel[level] = row
                }
            } else {
                byLevel[level] = row
            }
        }
        // Ascending in Coda AudioQuality order
        // (SettingsManager.swift:4-13): effect and sky
        // sit between hires and master, not on it.
        let order: [AlohaExpectedQualityLevel] = [
            .standard, .higher, .exhigh, .lossless, .hires,
            .effect, .sky, .master, .highest,
        ]
        return byLevel.values.sorted {
            (order.firstIndex(of: $0.level!) ?? 0)
                < (order.firstIndex(of: $1.level!) ?? 0)
        }
    }

    /// The one custom row serving playback (Coda
    /// candidateRow, DownloadSourcePicker.swift:126:
    /// row.pin == currentPin, the pin naming source +
    /// platform + asked quality token). Matching the
    /// provider alone lit every row of the section —
    /// all rows of one LX source share its provider
    /// (Jack 2026-12-21: 安妮独家音源 every QQ/网易/
    /// 酷我 row checked under a QQ 母带 当前行).
    ///
    /// The recorded pin decides first. A stream that
    /// arrived by the general race names the token it
    /// was asked in the attempt's claim (the LX
    /// provider's claim is the token), so that row —
    /// and only that row — carries the check: a
    /// flac24bit answer does not check the hires row
    /// beside it. Only a claim naming no declared
    /// token falls back to the tier, and then only
    /// when one row of that source+platform holds it.
    /// Never while a local copy plays (Coda currentPin
    /// guard, PlaybackSourcePicker.swift:454-458).
    private func isPlayingCustomRow(
        _ row: PlayerViewModel.CustomSourceRow) -> Bool {
        isPlayingCustomRow(row,
                           customSections: player.customSourceSections)
    }

    private func isPlayingCustomRow(
        _ row: PlayerViewModel.CustomSourceRow,
        customSections: [PlayerViewModel.CustomSourceSection]) -> Bool {
        guard !player.isPlayingLocalFile else { return false }
        if player.isPinnedCustomRow(row) { return true }
        if player.pinnedCustomRowID != nil { return false }
        guard let attempt = playingAttempt,
              attempt.provider == row.provider,
              attempt.platform == row.platform,
              case .succeeded(let format) = attempt.outcome
        else { return false }
        let siblings = customSections
            .flatMap(\.rows).filter {
                $0.provider == row.provider
                    && $0.platform == row.platform
            }
        if let token = format.flatMap(LXQuality.init(rawValue:)),
           siblings.contains(where: { $0.quality == token }) {
            return row.quality == token
        }
        // The claim names a tier the script never
        // declared a row for — a 母带 stream from a
        // source whose rows top out at Hi-Res (安妮
        // 独家音源， Jack 2026-12-23: 当前行 网易 ·
        // 母带 · 1492 kbps, every 网易 row below
        // 限制请求 because no row was seeded as
        // playing and all were re-asked). Playback
        // itself is that source+platform's answer, so
        // its highest row at or below the playing
        // tier carries the seed and the check; a
        // query must never overwrite it.
        guard let level = player.currentQualityLevel else {
            return false
        }
        let atOrBelow = siblings.filter {
            $0.level.codaRank <= level.codaRank
        }
        guard let top = atOrBelow.map(\.level.codaRank).max()
        else { return false }
        return atOrBelow.first { $0.level.codaRank == top }?.id
            == row.id
    }

    /// The playing channel before tier dedupe.
    private var playingProvider: String? {
        player.channelAttempts.first {
            if case .succeeded = $0.outcome { return true }
            return false
        }?.provider
    }

    private var ownPlatform: MusicPlatform {
        if let raw = player.currentTrack?.effectiveSource.rawValue,
           let platform = MusicPlatform(rawValue: raw) {
            return platform
        }
        return player.channelAttempts.first?.platform ?? .netease
    }

    /// The song's own section key: its catalog
    /// platform, or the plugin platform serving it.
    private var ownSectionKey: String {
        if ownPlatform != .ext { return ownPlatform.rawValue }
        if let ext = player.currentTrack?.catalogIDs?[.ext],
           let first = ext.split(separator: "\u{1}").first, !first.isEmpty {
            return sectionKey(provider: String(first), platform: .ext)
        }
        if let videoId = player.currentTrack?.videoId,
           videoId.hasPrefix("plugin:") {
            let parts = videoId.split(separator: ":", maxSplits: 2)
            if parts.count == 3 {
                return sectionKey(provider: String(parts[1]), platform: .ext)
            }
        }
        return player.channelAttempts.first.map {
            sectionKey(provider: $0.provider, platform: $0.platform)
        } ?? ownPlatform.rawValue
    }

    /// The playing row (Coda isCurrentPlatform /
    /// isCurrentOfficial, :363-375): the serving
    /// section's row at the tier actually playing.
    /// Matching the exact provider string failed
    /// whenever the section's tier row was answered
    /// by another channel of the same platform (QQ
    /// section rows from probing channels, playback
    /// served by a different one), and the old
    /// fallback — first succeeded attempt row — was
    /// usually deduped away, so no row was checked
    /// at all under a 母带 当前行 (Jack 2026-12-21).
    /// No arbitrary fallback: a wrong check is worse
    /// than none, and platformSections injects the
    /// served tier row when the table lacks it.
    private func computeCurrentRowID(
        platformSections: [PlatformSection],
        customSections: [PlayerViewModel.CustomSourceSection]
    ) -> String? {
        guard let key = playingSectionKey(customSections: customSections),
              let level = player.currentQualityLevel,
              let section = platformSections.first(where: { $0.key == key })
        else { return nil }
        let atLevel = section.rows.filter { $0.level == level }
        return (atLevel.first { $0.provider == playingProvider }
            ?? atLevel.first)?.id
    }

    private func platformSection(_ section: PlatformSection,
                                 _ snap: PickerSnapshot) -> some View {
        // Failed channels are not stacked as red rows
        // (Coda :307): a platform with no playable tier
        // shows one grey line in its section.
        let shown = section.rows
        return Section {
            if !shown.isEmpty, !shown.contains(where: \.isPlayable) {
                // Every tier refused: the lock line above
                // the locked rows (Coda :255-258, :307-310;
                // restrictionNotice :434-439).
                Label(L.string("coda.sourcePicker.noPermission"),
                      systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if shown.isEmpty {
                if player.isLoadingPlatformTiers {
                    HStack(spacing: 8) {
                        AlohaLoadingMark(size: 18)
                        Text(L.string("coda.sourcePicker.loadingQuality"))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // Own platform: 官方音源暂无可播放音质
                    // (Coda :256); other platforms:
                    // 没有找到这首歌或暂无可播放音质 (:328).
                    Text(L.string(section.key == snap.ownKey
                        ? "coda.sourcePicker.officialNoQuality"
                        : "coda.sourcePicker.noQuality"))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(shown) { row in
                channelRow(row, in: section, snap)
            }
        } header: {
            accountHeader(section: section, snap)
        } footer: {
            if section.key == snap.ownKey {
                Text(L.string("coda.sourcePicker.officialFooter"))
            }
        }
    }

    private func channelRow(_ row: ChannelRow, in section: PlatformSection,
                            _ snap: PickerSnapshot) -> some View {
        let isCurrent = row.id == snap.currentRowID
        let isBest = snap.best?.rowID == row.id
        return Button {
            // Coda: a platform's playing row does nothing
            // (:335); the own platform's row still sets
            // the expected tier (:627-638).
            guard !isCurrent || section.key == snap.ownKey else { return }
            // The song's own platform: picking a tier also
            // sets the active network's expected quality
            // (chooseOfficial, :627-638).
            if section.key == snap.ownKey, let level = row.level,
               AlohaExpectedQualityLevel.sliderLevels.contains(level) {
                player.setExpectedQuality(level, metered: usesCellular)
                qualityRevision &+= 1
            }
            player.chooseChannel(provider: row.provider, level: row.level,
                                 platform: row.platform, songID: row.songID)
        } label: {
            AlohaSourceOptionLabel(
                // Coda option.title verbatim where the
                // plugin named it; a probed row keeps the
                // short spec title.
                title: row.title ?? row.level?.rowTitle ?? "",
                detail: rowDetail(row, in: section, isCurrent: isCurrent,
                                  ownKey: snap.ownKey),
                // Restriction/actual warning first (Coda
                // shown.warning); the playing row's
                // measured warning when it has neither.
                warning: row.warning
                    ?? (isCurrent ? snap.currentWarning : nil),
                isAvailable: row.isPlayable || isCurrent,
                isBest: isBest, isCurrent: isCurrent,
                accent: player.themeAccent)
        }
        .buttonStyle(.plain)
        .disabled(!row.isPlayable)
    }

    /// Coda row details (:266-273 official, :338-343
    /// platform): the own platform marks 期望音质，
    /// other platforms mark 正在播放， and a row whose
    /// stream is the cached file says 已缓存.
    private func rowDetail(_ row: ChannelRow, in section: PlatformSection,
                           isCurrent: Bool, ownKey: String) -> String {
        var detail = ""
        if section.key == ownKey {
            if let level = row.level,
               level == player.activeExpectedQuality {
                detail = L.string("coda.sourcePicker.expectedTier")
            }
        } else if isCurrent {
            detail = L.string("coda.sourcePicker.playing")
        }
        let cached = player.localCopies.contains {
            $0.isCached && $0.level != nil && $0.level == row.level
                && $0.formatLabel == row.provider
        }
        if cached {
            let mark = L.string("coda.sourcePicker.cached")
            detail = detail.isEmpty ? mark : detail + " · " + mark
        }
        return detail
    }

    // MARK: - Account header (PlaybackSourceAccountHeader
    // :642-707; avatar 18, spacing 6, 未登录 tertiary,
    // membership badge only with profile data)

    private func platformName(_ platform: MusicPlatform) -> String {
        switch platform {
        case .qq: return L.string("music.platform.qq")
        case .netease: return L.string("music.platform.netease")
        case .migu: return L.string("music.platform.migu")
        case .kuwo: return L.string("music.platform.kuwo")
        case .ext: return L.string("music.platform.ext")
        case .server: return L.string("music.platform.server")
        case .local: return L.string("music.platform.local")
        }
    }

    private func accountHeader(section: PlatformSection,
                               _ snap: PickerSnapshot) -> some View {
        let keys = [section.key, "aloha-\(section.key)",
                    "plugin:\(section.key)", "plugin:aloha-\(section.key)"]
            + section.rows.map(\.provider)
            + section.rows.map {
                $0.provider.hasPrefix("plugin:")
                    ? String($0.provider.dropFirst("plugin:".count))
                    : $0.provider
            }
        let record = keys.lazy.compactMap { accounts.accounts[$0] }.first
        let profile = snap.browsingProfiles
            .first { keys.contains($0.provider) }?.profile
        let nickname = profile?.nickname.isEmpty == false
            ? profile?.nickname : record?.nickname
        let avatar = profile?.avatarURL ?? record?.avatarURL
        return HStack(spacing: 6) {
            Text(section.title)
            Text("·").accessibilityHidden(true)
            if let nickname, !nickname.isEmpty {
                CachedCoverImage(
                    url: avatar.flatMap { $0.isEmpty ? nil : URL(string: $0) }
                ) { $0.resizable().scaledToFill() } placeholder: {
                    ZStack {
                        Circle().fill(.secondary.opacity(0.25))
                        Text(String(nickname.prefix(1)))
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .frame(width: 18, height: 18)
                .clipShape(Circle())
                .accessibilityHidden(true)
                Text(nickname).lineLimit(1).truncationMode(.tail)
                // Badge only on reported membership: live
                // profile first, else the persisted record.
                if let vip = profile?.vipKnown == true
                        ? profile?.vipType : record?.vipType {
                    membershipBadge(isMember: vip > 0)
                }
            } else {
                Text(L.string("accounts.notLoggedIn")).foregroundStyle(.tertiary)
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }

    /// Membership badge (Coda :696-707): accent when a
    /// member, secondary otherwise, 1pt rounded outline.
    private func membershipBadge(isMember: Bool) -> some View {
        let tint = isMember ? player.themeAccent : Color.secondary
        return Text(L.string(isMember
            ? "coda.sourcePicker.member" : "coda.sourcePicker.nonMember"))
            .font(.caption2.weight(.bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(tint.opacity(0.8), lineWidth: 1)
            )
    }

    // MARK: - Current (currentDescription :520-534)

    private func computeCurrentPlatformName(
        platformSections: [PlatformSection],
        customSections: [PlayerViewModel.CustomSourceSection]
    ) -> String {
        // Serving platform, same source as the check
        // (Coda currentDescription :489-502): a QQ song
        // matched and played by Apple names Apple here,
        // not QQ.
        if let key = playingSectionKey(customSections: customSections),
           let section = platformSections.first(where: { $0.key == key }) {
            return section.title
        }
        guard let track = player.currentTrack else { return "" }
        let provider: String
        if let ext = track.catalogIDs?[.ext],
           let first = ext.split(separator: "\u{1}").first, !first.isEmpty {
            provider = String(first)
        } else if track.videoId.hasPrefix("plugin:") {
            let parts = track.videoId.split(separator: ":", maxSplits: 2)
            provider = parts.count == 3 ? String(parts[1])
                : track.effectiveSource.rawValue
        } else {
            provider = track.effectiveSource.rawValue
        }
        return player.channelDisplayName(for: provider)
    }

    /// 当前：平台 · 音质 — the song's platform and the tier
    /// actually playing.
    private var currentWarning: String? {
        guard let actual = player.currentQualityWarningLevel,
              let kbps = player.currentMeasuredBitrateKbps else { return nil }
        // Coda currentWarning (PlaybackSourcePicker
        // .swift:504-509, Models.swift:767-774 checked):
        // 标称音质与实际不符：实际为<ceiling tier ·
        // 约kbps>, the ceiling read off the measured
        // bitrate by bitrateCeiling's thresholds.
        return String(format: L.string("coda.sourcePicker.belowTier"),
                      actual.title + " · "
                          + L.string("coda.sourcePicker.approx")
                          + "\(kbps) kbps")
    }
    /// Coda currentDescription (:520-534): 当前：来源 ·
    /// 音质 · 实测码率， local and custom sources named
    /// as themselves.
    private func computeCurrentDescription(
        platformSections: [PlatformSection],
        customSections: [PlayerViewModel.CustomSourceSection]
    ) -> String {
        guard player.currentTrack != nil else { return "" }
        // Coda unifiedTitle is the name alone; the
        // measured kbps follows it (母带 · 837 kbps).
        // Unmeasured, Aloha's spec title stands.
        let kbps = measuredKbps ?? player.currentMeasuredBitrateKbps
        // Coda currentDescription (:488-502): the unified
        // name alone, measured kbps after it — no spec
        // suffix whether measured or not.
        var tier = player.currentQualityLevel?.title
            ?? L.string("coda.sourcePicker.unknownQuality")
        if let kbps {
            tier += " · \(kbps) kbps"
        }
        let source: String
        if let copy = player.localCopies.first(where: {
            player.isPlayingLocal($0)
        }) {
            source = L.string(copy.isCached
                ? "coda.sourcePicker.cachedFile"
                : "coda.sourcePicker.downloadedFile")
        } else if let provider = playingProvider,
                  provider.hasPrefix("lx:"),
                  let section = customSections.first(where: {
                      $0.rows.contains { $0.provider == provider }
                  }),
                  let row = section.rows.first(where: {
                      $0.provider == provider
                  }) {
            source = section.name + " · " + platformName(row.platform)
        } else {
            source = computeCurrentPlatformName(
                platformSections: platformSections,
                customSections: customSections)
        }
        return L.string("coda.sourcePicker.current")
            + source + " · " + tier
    }
}

/// SourceOptionLabel (DownloadSourcePicker.swift:177-221):
/// title with 最佳 capsule, caption detail, red warning,
/// trailing spinner / checkmark / chevron. Accent is Aloha's
/// theme accent in place of Coda's Theme.accent.
struct AlohaSourceOptionLabel: View {
    let title: String
    let detail: String
    var warning: String? = nil
    var isLoading = false
    var isAvailable = true
    var isBest = false
    var isCurrent = false
    let accent: Color

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).foregroundStyle(isAvailable || isLoading ? .primary : .secondary)
                    if isBest {
                        Text(L.string("coda.sourcePicker.bestBadge"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(accent.opacity(0.12), in: Capsule())
                    }
                }
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let warning, !warning.isEmpty {
                    Text(warning).font(.caption).foregroundStyle(.red).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if isLoading {
                AlohaLoadingMark(size: 20, color: accent)
            } else if isCurrent {
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(accent)
            } else if isAvailable {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// pageFormRows + pageFormStyle, iOS branch
/// (PageFormStyle.swift:29-56).
struct AlohaCodaPageFormStyle: ViewModifier {
    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content
                .listRowBackground(Color(uiColor: .secondarySystemBackground))
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
        } else {
            content.formStyle(.grouped)
        }
    }
}

/// One 期望音质 slider row (PlaybackPreferenceSections.swift
/// QualitySliderRow): network label with the 当前网络 badge
/// on the active network, the stop's name at the right, a
/// stepped slider, and the seven stop names under it. The
/// badge and slider take Aloha's theme accent, not Coda red.
private struct AlohaQualitySliderRow: View {
    let title: String
    let symbol: String
    let isActive: Bool
    let accent: Color
    let stored: AlohaExpectedQualityLevel
    let onCommit: (AlohaExpectedQualityLevel) -> Void

    @State private var draft: Double?
    @State private var isEditing = false

    private static let levels = AlohaExpectedQualityLevel.sliderLevels

    private var shown: AlohaExpectedQualityLevel {
        draft.map { Self.levels[Self.index($0)] } ?? stored
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(title, systemImage: symbol)
                if isActive {
                    Text(L.string("coda.sourcePicker.currentNetwork"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(accent.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 8)
                Text(shown.title).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: Binding(
                get: { draft ?? Double(Self.levels.firstIndex(of: stored) ?? 0) },
                set: { value in
                    draft = value
                    // Keyboard and VoiceOver adjust without an editing session.
                    if !isEditing { commit() }
                }
            ), in: 0...Double(Self.levels.count - 1), step: 1) { editing in
                isEditing = editing
                if !editing { commit() }
            }
            .tint(accent)
            .accessibilityLabel(title)
            .accessibilityValue("\(shown.title)，\(shown.detail)")
            HStack(spacing: 0) {
                ForEach(Array(Self.levels.enumerated()), id: \.offset) { index, level in
                    Text(level.title)
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(level == shown ? .primary : .secondary)
                        .frame(maxWidth: .infinity, alignment: alignment(index))
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }

    private func alignment(_ index: Int) -> Alignment {
        index == 0 ? .leading : index == Self.levels.count - 1 ? .trailing : .center
    }

    private static func index(_ value: Double) -> Int {
        min(max(Int(value.rounded()), 0), levels.count - 1)
    }

    private func commit() {
        guard let draft else { return }
        let level = Self.levels[Self.index(draft)]
        self.draft = nil
        onCommit(level)
    }
}
