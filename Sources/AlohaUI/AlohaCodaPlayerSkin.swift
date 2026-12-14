// MARK: - Coda player skin (Jack 2026-12-13)
//
// Port of Coda's iOS Now Playing page (iSkyJIE/Coda 0.1.6,
// Sources/Coda/Features/Player/NowPlayingView.swift) as a fifth
// player style, selectable in the player's "…" menu beside
// standard / glass / studio / turntable. Sizes and layout follow
// the source, in Coda's white-on-dark: transport / panel /
// seek / volume / favorite are white (active transport glyph
// white over white 0.14, panel selected white, seek fill
// white, volume row white 0.6); only the fluid backdrop's
// fallback accent follows Aloha's colour theme.
//
// Source map:
// - Portrait when width < 600 or taller than wide
//   (NowPlayingView.swift:341-347 `usesPortraitLayout`).
// - Portrait insets: narrow 24, wide min(72, 6% width), content
//   capped 960; phone controls width min(available-16, 420);
//   top 34 phone / 64 pad, bottom 8 (:385-390, :495-497, :626-629).
// - Header: 72pt artwork radius 12, spacing 12, title
//   .title3 semibold, artist .title3 white 0.62, spacing 2,
//   favorite 22pt in 44, more .title3 semibold in 40/44
//   (:356-372, :1429-1535, NowPlayingPortraitArtwork.swift:14-38).
// - Large artwork page: cover = min(width, height - controls
//   - metadata 56 - 32), metadata padding top 20 bottom 12,
//   paused inset to 0.74 scale, shadow black .34/.18 r26/14
//   y15/8 (:538-600, NowPlayingPortraitArtwork.swift:40-43).
// - Controls metrics: scale clamp(width/356, .95, 1.15);
//   progress 52, gap 24, transport 82, gap 36, volume 32,
//   utility gap 4, utility 50, track 7*scale, total 280
//   (:246-275). Layers offset 180/165/148/128, show delays
//   0.025/0.05/0.075/0.10 top-to-bottom, hide reversed
//   0.075/0.05/0.025/0, collapsed opacity 0 (:256-270,
//   :664-673); controls auto-hide after 3s over lyrics while
//   playing, tap blank space toggles even paused (:347-384,
//   :643-721), interaction in the controls holds them.
// - Scrubber: NowPlayingScrubber (:1840-2007) + PlayerSlider /
//   rail (DesignSystem/Components.swift:252-402): VStack
//   spacing 5, slider row 24, capsule white fill / white 0.25
//   track at 7*scale, drag thumb 13 white with shadow,
//   absolute-position drag with cancel handling, footnote
//   monospacedDigit white 0.55 labels, remaining with U+2212,
//   quality badge spatial-tap fallback in the named row space
//   (:1881-1913, NowPlayingQualityControl.swift:57-64,84-117).
// - Volume row (:1144-1162): speaker.fill 13, slider track
//   7*scale white, dynamic speaker.slash/wave.1/2/3.fill 15
//   in width 22 (PlayerBar.swift:848-868), row white 0.6,
//   height 32*scale, spacing 12, over Aloha's hidden
//   MPVolumeView plumbing (NowPlayingView.swift:1323-1425).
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
//   (PlayerBar.swift:978-1090).
// - Utility bar: device (AirPlay) left, panel buttons right,
//   spacing 8; button glyph 20 medium in 44, selected white /
//   unselected white 0.65, selected bg white 0.16 radius 10
//   inset 3 (:723-775, :1069-1097). Spacing tokens small 8 /
//   control 12 / component 16 (DesignSystem/Theme.swift:47-63).
// - Landscape idiom split (:292-300): phone ->
//   phoneRegularLayout (:866-926), pad -> iPadRegularLayout +
//   playbackControlColumn (:825-860, :1100-1142). Phone:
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
//   subheadline, white 0.5, spacing 12 (:813-823) — Aloha's
//   localized string instead of the literal.
//
// - Fluid Metal backdrop: NowPlayingFluidBackground.swift
//   (motion model, shader, preparation, texture cache, frame
//   producer, native view) ported below; bands rest at zero
//   (Aloha has no spectrum tap on this path), which the shader
//   defines as the original artwork flow.
// - Comments panel: SongCommentsColumn.swift + store/model
//   (SongCommentsStore.swift, SongComment.swift,
//   SongCommentSources.swift) over the plugin
//   `coda.comments@1` capability
//   (ScriptPlatform+Capabilities.swift:378-419); utility order
//   comments / queue / lyrics (NowPlayingView.swift:729-758).
// - Page motion: PortraitPageMotion (:8-33), artwork offset
//   -300 / header offset 40 / panel scale 0.90 (:415-463),
//   panel crossfade easeInOut 0.24 (:789-806); non-lyrics
//   panels keep only the utility bar (:462-469, :956-963).
//   One shared artwork overlay travels between the large page
//   frame and the 72pt header at top-leading (Jack 2026-12-13:
//   cover shrinks to top-left, lyrics expand from bottom-
//   right), smooth 0.30, paused inset 0.74 when expanded and
//   not playing, bounce on play (portraitSharedArtwork
//   :590-607 + NowPlayingPortraitArtwork.swift); lyrics
//   entrance is delayed 0.07 prepared / 0.35 otherwise, task
//   keyed by artwork + track + prepared, and reverses an
//   unfinished (<0.18s) exit immediately (:400-401,
//   :505-543). Panel scale anchors centre (:459-463); the
//   annotation buttons overlay the panel bottom-trailing
//   (:440-453); portrait artwork tap opens the album only,
//   never swipes/toggles (:610-630); blank lyric space alone
//   toggles the controls (AppleMusicLyricsColumn.swift
//   :182-188); panel crossfade only when neither artwork nor
//   just-was-artwork (:412-415); metadata height is
//   ScaledMetric 56 (:54);
//   measured controls height (initial 320) pads the panel
//   (:66, :351-353, :427, :443, :471-477). No close chevron:
//   Coda's own handle only, system drag indicator hidden,
//   preferredColorScheme nil on iPad / dark on phone, keyboard
//   safe area ignored at the bottom (:118-128,
//   NowPlayingPresentation.swift:112-114).
// - Pull-down dismiss: Coda's zoom presentation drags by
//   system (NowPlayingPresentation.swift:117-122, metrics
//   :8-12: dismiss past 110pt, or predicted past 190pt).
//   Aloha's cover only zooms on iOS 26 phones, so the skin
//   carries the drag itself: a window pan that begins on a
//   mostly-downward pull outside the controls (a scrolled
//   list keeps its pull until it is back at its top), the
//   page following the finger with scale + corner radius,
//   release past Coda's thresholds closing to the mini bar,
//   otherwise springing back.
// - Utility device button: PlaybackDeviceButton.swift
//   CurrentPlaybackDeviceButton (icon + name following the
//   audio route, route picker over the whole label). Built-in
//   output names the device: iPhone Duo only for built-in
//   output on Duo hardware (iPhone19,4 - the identifier in
//   this file; no other source in either tree names it;
//   folded-phone glyph drawn locally - portrait outline with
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
//   733-823, NowPlayingAddToPlaylistColumn.swift) over Aloha's
//   local playlists / favorites (no platform playlists: Aloha
//   has no account playlist write path, so Coda's per-platform
//   sections, cross-platform matching and platform creation
//   are the stated gap); artist links
//   (NowPlayingTrackDestinationLinks.swift) through
//   player.onViewArtist; queue panel
//   (IOSPlaybackQueueView.swift, no PlaybackHandoffList —
//   Aloha has no handoff); portraitPageBehindArtwork
//   (NowPlayingView.swift:72,398,506-533).
//
// Gaps (stated, not invented): no audio-reactive spectrum
// bands/onsets in the fluid backdrop (flow + cover crossfade
// only); no platform playlists in the collect panel (above);
// no handoff / FM / AutoMix (Aloha has none); lyrics use
// Coda's column (AppleMusicLyricsColumn.swift) with its
// MeloX cascade + scroll tracking, without the karaoke
// glyph renderer / romaji / background vocals (Aloha has
// no furigana/romaji/background data or verbatim setting);
// no motion cover (Aloha has no motion-cover video source,
// NowPlayingMotionCover.swift); (SF "translate" for Coda's LyricsLanguages
// asset, and no initial-focus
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
import MediaPlayer
import MetalKit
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

    private enum Panel { case lyrics, queue, comments, playlist }

    /// Coda remembers the lyrics/artwork choice across launches
    /// (`player.singleColumnLyricsVisible`, default true).
    @AppStorage("player.singleColumnLyricsVisible") private var showsLyrics = true
    /// Coda's translation switch (SettingsManager
    /// `settings.showLyricsTranslation`, default true).
    @AppStorage("settings.showLyricsTranslation") private var showLyricsTranslation = true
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
    @State private var controlsHeight: CGFloat = 320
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

    private var accent: Color { player.themeAccent }
    private var showsArtwork: Bool { !showsLyrics && panel == .lyrics }
    private var lyricsInterface: Bool {
        panel == .lyrics && player.lyricsStore?.lyrics?.lines.isEmpty == false
    }
    private var controlsInteractionActive: Bool { controlsInteractionCount > 0 }

    var body: some View {
        // Re-evaluate `lyricsInterface` when the lyrics store
        // publishes; it is not observed through the player.
        let _ = lyricsRevision
        return GeometryReader { geo in
            let portraitLayout = geo.size.width < 600 || geo.size.height > geo.size.width
            // Idiom split (NowPlayingView.swift:292-300): phone
            // landscape and pad split are different layouts.
            let splitLayout = !portraitLayout
                && UIDevice.current.userInterfaceIdiom != .phone
            controlsAutoHide(
                ZStack {
                    // Inert-space hit target under everything, so
                    // blank taps cannot reach the browsing page
                    // underneath (NowPlayingView.swift:89-91,
                    // NowPlayingTouchShield.swift:8-19).
                    AlohaCodaTouchShield()
                        .ignoresSafeArea()
                    // Backdrop bleeds past the safe area to the
                    // full Duo window (Jack 2026-12-14: right/
                    // bottom strips uncovered); controls stay
                    // inside geo (safe area). Coda backdrop
                    // ignoresSafeArea (NowPlayingView.swift:89,921)
                    // but our container clip below cropped it.
                    if portraitLayout {
                        portrait(size: geo.size)
                    } else if splitLayout {
                        iPadRegularLayout(size: geo.size)
                    } else {
                        phoneRegularLayout(size: geo.size)
                    }
                    if let store = player.lyricsStore {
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
                    if let toast = toasts.current {
                        Text(toast.message)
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
                            .padding(.top, 48)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.35), value: toasts.current),
                showsArtwork: portraitLayout && showsArtwork,
                autoHide: !splitLayout)
            // Coda: system zoom presentation owns pull-down
            // dismiss (IOSMainWindow.swift:925-938 zoom,
            // NowPlayingPresentation.swift:117-122). No custom
            // drag/scale/clip: layering ours over the system
            // zoom deformed the page into a double layer
            // (Jack 2026-12-14 screenshots).
            .background { backdrop.ignoresSafeArea() }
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
        .onChange(of: loginSession.isFinished) { finished in
            if finished {
                loginRequest = nil
                if let commentsStore {
                    Task { await commentsStore.reload() }
                }
            }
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
    /// and phone landscape (NowPlayingView.swift:347-384). The
    /// iPad split column's controls are always visible
    /// (:1100-1142), so `autoHide` is off there.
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
                if showsArtwork { registerActivity() } else { restartIdleTimer() }
                if lyricsInterface { preparedLyricsTrackID = player.currentTrack?.videoId }
            }
            .onChange(of: player.nowPlayingPresented) { shown in
                if shown { registerActivity() }
            }
            .onChange(of: panel) { _ in registerActivity() }
            .onChange(of: lyricsInterface) { usesLyrics in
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
            .onChange(of: player.currentTrack?.videoId) { _ in restartIdleTimer() }
            .onChange(of: player.isPlaying) { _ in registerActivity() }
            .onChange(of: voiceOver) { _ in registerActivity() }
            .task(id: controlsGeneration) {
                guard autoHide, !showsArtwork, player.isPlaying, lyricsInterface,
                      !controlsCollapsed, !voiceOver,
                      !controlsInteractionActive else { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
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
        if #available(iOS 18.0, *) { return false }
        return true
    }

    // MARK: Backdrop (Coda fluid Metal field)

    private var backdrop: some View {
        AlohaFluidBackground(artwork: artworkImage,
                             artworkKey: player.currentCoverURL?.absoluteString,
                             accent: accent, playing: player.isPlaying)
            .ignoresSafeArea()
            .task(id: player.currentCoverURL) { await loadArtwork() }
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
        let inset: CGFloat = isNarrow ? 24 : min(72, size.width * 0.06)
        let width = max(0, min(size.width - inset * 2, 960))
        let controlsWidth = UIDevice.current.userInterfaceIdiom == .pad
            ? width : max(0, min(width - 16, 420))
        let metrics = Metrics(width: controlsWidth)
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
                             animated: !showsArtwork && !artworkWasShown)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, lyricsInterface ? 0 : controlsHeight)
                    // Annotation buttons over the panel's
                    // bottom-trailing corner, riding above the
                    // floating controls and collapsing with them
                    // (NowPlayingView.swift:440-453).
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
            AlohaCodaPortraitArtwork(image: artworkImage,
                                     coverURL: player.currentCoverURL,
                                     localCoverURL: player.currentLocalCoverURL,
                                     isArtworkPage: expanded,
                                     isPlaying: player.isPlaying)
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
            panelContent(page: panel, animated: true)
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
    /// always visible, panel flush, annotation footer right.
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
                HStack {
                    Spacer(minLength: 0)
                    annotationButtons(vertical: false)
                }
                .frame(height: plan.footerHeight, alignment: .bottom)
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
        let metadataScale = plan.scale * metadataHeight / 56
        return VStack(spacing: 0) {
            Color.clear.frame(height: plan.topPadding)
            landscapeArtwork(size: plan.coverSize)
                .accessibilityIdentifier("splitPlayerArtwork")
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
                transport(width: controlsWidth, height: plan.transportHeight,
                          maxGlyphScale: plan.scale)
                AlohaCodaVolumeRow(rowHeight: plan.volumeHeight,
                                   trackHeight: trackHeight,
                                   onInteractionChange: setControlsInteraction)
                    .padding(.top, plan.transportGap)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: controlsWidth)
            Spacer(minLength: 16)
            HStack {
                AlohaPlaybackDeviceButton()
                    .layoutPriority(-1)
                Spacer(minLength: 0)
                panelButtons(allowsArtwork: false, split: true)
            }
            .frame(width: controlsWidth, height: 44)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("splitPlayerLeftFooter")
        }
        .frame(width: columnWidth)
    }

    /// Lyrics annotation buttons (:1023-1063): translation
    /// only when the lyrics carry one; romaji has no Aloha
    /// data and is omitted. Vertical overlay on phone
    /// landscape, horizontal footer row on iPad.
    @ViewBuilder
    private func annotationButtons(vertical: Bool) -> some View {
        let content = Group {
            if panel == .lyrics && hasLyricsTranslation {
                panelButton("translate",
                            label: L.string("coda.player.lyricsTranslation"),
                            selected: showLyricsTranslation) {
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
        HStack(spacing: 12) {
            // Slot for the shared artwork overlay (72pt header).
            portraitArtworkLink(size: artworkSize, expanded: false)
            trackInfoRow(width: max(0, width - artworkSize - 12))
                .frame(maxWidth: .infinity)
        }
        .frame(width: width)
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
            .frame(width: max(0, width - 88 - 16), alignment: .leading)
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
                menu.frame(width: 44, height: 44)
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

    private func panelContent(page: Panel, animated: Bool) -> some View {
        ZStack {
            panelPage(page).transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(animated ? .easeInOut(duration: 0.24) : nil,
                   value: page)
    }

    @ViewBuilder
    private func panelPage(_ page: Panel) -> some View {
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
                AlohaSongCommentsColumn(track: track, model: commentsStore,
                                        onLogin: { openCommentsLogin(commentsStore) })
                    .id(commentsStore.trackKey)
                    .transition(.opacity)
            }
        case .queue:
            AlohaCodaQueueView(player: player)
                .transition(.opacity)
        case .lyrics:
            lyricsPage.transition(.opacity)
        }
    }

    /// Lyrics page, rebuilt per track (Coda keys its column by
    /// track id): spinner while loading with nothing to show
    /// (NowPlayingView.swift:1371-1385), quote.bubble + 暂无歌词
    /// when empty (:860-873). Gap: Aloha's store exposes no
    /// load-failed or instrumental state, so Coda's
    /// 歌词加载失败 + 重新加载 (:1366-1373) and 纯音乐，请欣赏
    /// (:1343-1352) have no data source here.
    @ViewBuilder
    private var lyricsPage: some View {
        if let track = player.currentTrack, let store = player.lyricsStore {
            let key = AlohaSongCommentsStore.key(for: track)
            if store.lyrics?.lines.isEmpty == false {
                AlohaCodaLyricsColumn(
                    store: store, player: player,
                    showsTranslation: showLyricsTranslation,
                    controlsHeight: controlsHeight,
                    controlsVisible: !controlsCollapsed,
                    onBlankTap: toggleControlsFromTap)
                    .id(key)
            } else if store.isLoading {
                ProgressView().controlSize(.small).tint(.white)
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
        let scale: CGFloat
        init(width: CGFloat) { scale = min(1.15, max(0.95, width / 356)) }
        init(scale: CGFloat) { self.scale = scale }
        var progressHeight: CGFloat { 52 * scale }
        var progressGap: CGFloat { 24 * scale }
        var transportHeight: CGFloat { 82 * scale }
        var transportGap: CGFloat { 36 * scale }
        var volumeHeight: CGFloat { 32 * scale }
        var utilityGap: CGFloat { 4 * scale }
        var utilityHeight: CGFloat { 50 * scale }
        var trackHeight: CGFloat { 7 * scale }
        var totalHeight: CGFloat { 280 * scale }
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
                layer(offset: 165, showDelay: 0.05, hideDelay: 0.05) {
                    transport(width: width, height: metrics.transportHeight)
                }
                Color.clear.frame(height: metrics.transportGap)
                layer(offset: 148, showDelay: 0.075, hideDelay: 0.025) {
                    AlohaCodaVolumeRow(rowHeight: metrics.volumeHeight,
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
            if panel == .lyrics {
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
                        ProgressView().controlSize(.mini).tint(.white)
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
            // Badge fades/scales in and out in its slot
            // (NowPlayingQualityControl.swift:46-57); Aloha has
            // no AutoMix pill to swap with (stated gap).
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25),
                       value: player.currentTrack?.videoId)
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
    /// (PlayerBar.swift:980-985): phone max 1, iPad split
    /// max = plan scale (up to 1.2).
    private func transport(width: CGFloat, height: CGFloat,
                           maxGlyphScale: CGFloat = 1) -> some View {
        let glyph = min(maxGlyphScale, width / 280)
        return HStack(spacing: 0) {
            transportButton(icon: "shuffle", label: L.string("nowplaying.shuffle"),
                            size: 17 * glyph, width: width / 5, height: height,
                            active: player.queue?.isShuffling == true,
                            disabled: (player.queue?.tracks.count ?? 0) < 2) {
                player.toggleShuffle()
            }
            transportButton(icon: "backward.fill", label: L.string("player.previous"),
                            size: 28 * glyph, width: width / 5, height: height,
                            disabled: player.currentTrack == nil) {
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
                            size: 28 * glyph, width: width / 5, height: height,
                            disabled: player.queue?.hasNext != true) {
                player.nextTrack()
            }
            transportButton(icon: player.queue?.repeatMode == .one ? "repeat.1" : "repeat",
                            label: L.string("nowplaying.menu.repeat"),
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

    /// Play/pause with the loading spinner inside the button,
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
                    ProgressView().tint(.white)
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
        .disabled(player.currentTrack == nil)
        .opacity(player.currentTrack == nil ? 0.35 : 1)
        .accessibilityLabel(loading ? L.string("coda.player.loading")
                            : L.string(player.isPlaying ? "player.pause" : "player.play"))
    }

    private func utilityBar(allowsArtwork: Bool) -> some View {
        HStack(spacing: 0) {
            AlohaPlaybackDeviceButton()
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
                .accessibilityIdentifier("portraitLyricsToggle")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func panelButton(_ icon: String, label: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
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
}

// MARK: - Lyrics column (AppleMusicLyricsColumn.swift)

/// Coda's synced-lyrics column, not Yingxia's panel: primary
/// size `min(48, max(36, 36 + (width-600)*0.035))` whole points
/// (:110-118), row spacing `25*size/36` (:121), top/bottom
/// spacers at the 0.36 anchor (:123,165), flush horizontal
/// edges (:167), blank-space tap toggles the controls
/// (:182-188), viewport mask fading above the floating
/// controls (:347-362), tap a line to seek (:137-145). Rows
/// follow AppleMusicLyricRow (:806-960): bold primary,
/// translation in Title 3 bold white 0.76 active / 0.25
/// inactive with top 7 / bottom 4, opacity and blur by
/// distance, 0.98 scale inactive, active glow, press
/// background white 0.12 radius 16. Gaps (stated): no karaoke
/// glyph renderer / romaji / background vocals (Aloha lines
/// carry none of that data in this column), no MeloX cascade
/// movement; follow is a plain animated scroll to the anchor.
private struct AlohaCodaLyricsColumn: View {
    @ObservedObject var store: LyricsStore
    let player: PlayerViewModel
    let showsTranslation: Bool
    let controlsHeight: CGFloat
    let controlsVisible: Bool
    let onBlankTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isBrowsing = false
    @State private var seekTarget: Int?
    @State private var seekFeedbackID: UUID?
    // MeloX cascade state (AppleMusicLyricsColumn.swift:62-70).
    @State private var scrollGeometry = AlohaLyricScrollGeometry()
    @State private var movement: AlohaLyricScrollMovement?

    private let anchor = UnitPoint(x: 0.5, y: 0.36)

    private var lyrics: Lyrics? { store.lyrics }
    private var activeIndex: Int? {
        guard let lyrics, lyrics.synced else { return nil }
        return store.lineIndex(at: player.currentTime + store.timeOffset)
    }

    var body: some View {
        // Found once per render, handed to each row: a row
        // reading `activeIndex` itself re-ran the linear
        // `lineIndex(at:)` scan per realised line per tick.
        let active = activeIndex
        GeometryReader { viewport in
            let fontSize = min(48, max(36, 36 + (viewport.size.width - 600) * 0.035)).rounded()
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 25 * fontSize / 36) {
                        Color.clear.frame(height: viewport.size.height * anchor.y)
                        if let lyrics {
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                row(line, index: index, fontSize: fontSize,
                                    synced: lyrics.synced, activeIndex: active,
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
                            .onTapGesture { onBlankTap() }
                            .accessibilityHidden(true)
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
                }
                .onChange(of: isBrowsing) { browsing in
                    if browsing {
                        seekTarget = nil
                        seekFeedbackID = nil
                        movement = nil
                    }
                }
                .onDisappear {
                    seekTarget = nil
                    seekFeedbackID = nil
                    movement = nil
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
                    // The tap already requested its scroll; do not restart
                    // that animation when the cursor catches up (:291-302).
                    // No seekRevision in Aloha, so an external seek follows
                    // animated instead of Coda's unanimated restore (:295-296).
                    if let seekTarget {
                        if index == seekTarget { return }
                        self.seekTarget = nil
                        seekFeedbackID = nil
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

    /// AppleMusicLyricsColumn.swift:364-421 (iOS branch). `remaining`
    /// is Coda's `cursor.timeUntilFocus(next.time)` from Aloha's clock;
    /// the timed-word spring (:519-529) needs Coda's timeline
    /// timingKind/duration, which Aloha lines do not carry, so the
    /// line-change spring always applies.
    private func follow(
        _ index: Int?, proxy: ScrollViewProxy, height: CGFloat, animated: Bool,
        isManualSeek: Bool = false, isBrowsingReturn: Bool = false
    ) {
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
        let remaining: TimeInterval? = !isManualSeek
            && lyrics.lines.indices.contains(next)
            ? lyrics.lines[next].time - (player.currentTime + store.timeOffset)
            : nil
        let hasTime = remaining.map { $0 >= 0.12 } ?? true
        let nextMovement = allowsMotion && hasTime
            ? makeMovement(to: index, height: height, remaining: remaining)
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

    /// AppleMusicLyricsColumn.swift:481-516 (iOS makeMovement).
    private func makeMovement(
        to index: Int, height: CGFloat, remaining: TimeInterval?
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
        return AlohaLyricScrollMovement(
            origin: offset,
            destination: destination,
            rows: orderedRows,
            delayStep: distance < 0 ? 0.025 : 0.05,
            spring: .lineChange,
            maximumDuration: remaining.map { $0 * 0.8 }
        ) { row in
            movement?.offset(for: row, scrollOffset: offset) ?? 0
        }
    }

    private func viewportMask(height: CGFloat) -> some View {
        let overlay = controlsVisible ? controlsHeight : 0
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

    private func row(_ line: LyricLine, index: Int, fontSize: CGFloat,
                     synced: Bool, activeIndex: Int?,
                     proxy: ScrollViewProxy, viewportHeight: CGFloat) -> some View {
        let isActive = synced && activeIndex == index
        let distance = index - (activeIndex ?? 0)
        let browsing = isBrowsing || !synced
        let opacity: Double = isActive || seekTarget == index ? 1
            : (browsing || contrast == .increased ? 0.72
               : distance < 0 ? 0.30 : max(0.30, 0.58 - Double(abs(distance)) * 0.055))
        let blur: CGFloat = !isActive && seekTarget != index && !browsing
            && contrast != .increased
            ? min(3.5, CGFloat(abs(distance)) * 0.65) : 0
        return Button {
            guard synced else { return }
            seekTarget = index
            seekFeedbackID = UUID()
            player.seek(to: line.time - store.timeOffset)
            isBrowsing = false
            follow(index, proxy: proxy, height: viewportHeight,
                   animated: true, isManualSeek: true)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(store.displayText(line.text.isEmpty ? "♪" : line.text))
                    .font(.system(size: fontSize, weight: .bold))
                if showsTranslation, let translation = line.translation,
                   !translation.isEmpty {
                    Text(store.displayText(translation))
                        .font(.system(
                            size: UIFont.preferredFont(forTextStyle: .title3).pointSize,
                            weight: .bold))
                        .padding(.top, 7)
                        .padding(.bottom, 4)
                        .foregroundStyle(.white.opacity(isActive ? 0.76 : 0.25))
                }
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(opacity)
            .scaleEffect(isActive || browsing || seekTarget == index ? 1 : 0.98,
                         anchor: .leading)
            .shadow(color: .white.opacity(isActive ? 0.14 : 0),
                    radius: isActive ? 12 : 0)
            .animation(reduceMotion ? nil
                       : .interpolatingSpring(mass: 1, stiffness: 100, damping: 18),
                       value: opacity)
            .blur(radius: blur)
            .animation(reduceMotion ? nil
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

/// LyricPressButtonStyle (AppleMusicLyricsColumn.swift:940-960),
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
        let preferred = preferredHorizontalInset ?? min(72, max(24, size.width * 0.05))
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

    var footerHeight: CGFloat { Self.footerHeight }
    var controlsWidth: CGFloat { coverSize }

    init(size: CGSize, metadataHeight: CGFloat = Self.baseMetadataHeight) {
        let base = AlohaSplitGeometry(size: size, reservedLeftHeight: 0)
        let content = base.contentHeight
        let half = base.halfWidth
        let preferredInset = min(72, max(24, size.width * 0.05))
        let minimumInset = min(preferredInset, max(32, size.width * 0.03))

        func stack(_ s: CGFloat) -> CGFloat {
            let rows = metadataHeight + Self.baseProgressHeight
                + Self.baseTransportHeight + Self.baseVolumeHeight
            let gaps = Self.baseArtworkGap + Self.baseMetadataGap
                + Self.baseProgressGap + Self.baseTransportGap
            return (rows + gaps) * s + Self.minimumFooterGap + Self.footerHeight
        }
        func clampScale(_ cover: CGFloat) -> CGFloat {
            min(Self.maximumScale, max(Self.minimumScale, cover / Self.referenceCover))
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
            + Self.baseProgressGap + Self.baseTransportGap) * s
        let gapGrowth = baseGaps > 0
            ? min(surplus * Self.gapSurplusShare,
                  baseGaps * Self.maximumGapGrowth) / baseGaps : 0
        let gapScale = s * (1 + gapGrowth)
        let remaining = surplus - baseGaps * gapGrowth

        self.geometry = AlohaSplitGeometry(
            size: size, reservedLeftHeight: 0,
            fixedHorizontalInset: max(minimumInset, (half - coverSize) * 0.5))
        self.coverSize = coverSize
        self.scale = s
        self.metadataHeight = metadataHeight * s
        self.progressHeight = Self.baseProgressHeight * s
        self.transportHeight = Self.baseTransportHeight * s
        self.volumeHeight = Self.baseVolumeHeight * s
        self.artworkGap = Self.baseArtworkGap * gapScale
        self.metadataGap = Self.baseMetadataGap * gapScale
        self.progressGap = Self.baseProgressGap * gapScale
        self.transportGap = Self.baseTransportGap * gapScale
        self.topPadding = remaining * 0.5
        self.footerGap = Self.minimumFooterGap + remaining * 0.5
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
                AlohaArtworkSwipeGestureSurface(
                    isEnabled: !isSettling,
                    onTap: onOpen,
                    onChanged: dragChanged,
                    onEnded: dragEnded)
                .accessibilityHidden(true)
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
/// iOS 17 floor needs no opacity fallback.
private struct AlohaCodaSymbolTransition: ViewModifier {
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
/// not move or resize (ButtonStyles.swift:378-396).
private struct AlohaCodaTransportButtonStyle: ButtonStyle {
    var diameter: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .background {
                Circle()
                    .fill(.white.opacity(configuration.isPressed ? 0.1 : 0))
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
    var rowHeight: CGFloat
    var trackHeight: CGFloat
    var onInteractionChange: (Bool) -> Void
    @State private var level = Double(AVAudioSession.sharedInstance().outputVolume)
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 13))
            AlohaSystemVolumeBridge(trackHeight: trackHeight,
                                    onInteractionChange: onInteractionChange)
                .frame(height: rowHeight)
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
                    AlohaDuoGlyph()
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
                "\(L.string("nowplaying.airPlay")): \(deviceName)")
            .accessibilityIdentifier("iPadAirPlayButton")
            .alert("播放设备", isPresented: $showsSimulatorRouteNotice) {
                Button(L.string("coda.comments.ok"), role: .cancel) {}
            } message: {
                Text("当前为 iOS 模拟器，声音通过 Mac 输出。请在 Mac 的声音设置中切换输出设备；AirPlay 和蓝牙设备选择需在 iPhone 或 iPad 真机上使用。")
            }
            #else
            AlohaRoutePicker()
                .accessibilityLabel(
                    "\(L.string("nowplaying.airPlay")): \(deviceName)")
                .accessibilityIdentifier("iPadAirPlayButton")
            #endif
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
/// 2026-12-13): one portrait phone outline, taller than wide,
/// with the small horizontal home line near the bottom inside
/// — like SF `iphone`, for the Duo folded. Not the earlier
/// two-panel drawing. No SF Symbol name for the Duo is known,
/// so this is not invented symbol guessing (an unknown name
/// would render blank); sized to sit beside the 19pt SF
/// device symbols.
private struct AlohaDuoGlyph: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .stroke(lineWidth: 1.6)
                .frame(width: 12.5, height: 20)
            Capsule()
                .frame(width: 5, height: 1.6)
                .padding(.bottom, 2.6)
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

    private static func ownProviderID(for track: PlaylistTrack) -> String? {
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
    /// The platform can post at all (song resolution aside):
    /// gates the login affordance in the composer.
    var canPost: Bool { provider?.has("coda.comments@1", "postComment") == true }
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
            if comments.isEmpty { errorMessage = error.localizedDescription }
            else { refreshError = error.localizedDescription }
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
            loadMoreError = error.localizedDescription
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
        let wanted = track.title.lowercased()
        guard let best = hits.first(where: { $0.title.lowercased() == wanted }) ?? hits.first else {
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
        } catch { actionError = error.localizedDescription }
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
            actionError = error.localizedDescription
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
        } catch { actionError = error.localizedDescription }
    }
}

struct AlohaSongCommentsColumn: View {
    let track: PlaylistTrack
    @ObservedObject var model: AlohaSongCommentsStore
    /// Opens the existing login sheet for this platform when
    /// signed out; nil keeps the plain login hint.
    var onLogin: (() -> Void)? = nil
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
            if model.providers.count > 1 { platformBar }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if model.acceptsChanges || (model.canPost && !model.isProviderLoggedIn) {
                composer
            }
        }
        .foregroundStyle(.white)
        .padding(.bottom, 8)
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
                .accessibilityLabel(platform.descriptor.name)
                .accessibilityValue(selected ? L.string("coda.comments.selected") : "")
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
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else if let error = model.errorMessage {
                        VStack(spacing: 16) {
                            Text(error).foregroundStyle(.white.opacity(0.65))
                            if !model.isUnavailable {
                                Button(L.string("coda.comments.reload")) {
                                    Task { await model.reload() }
                                }
                                .buttonStyle(.bordered)
                            }
                            if model.canPost, !model.isProviderLoggedIn,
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
                            if model.isLoadingMore { ProgressView().tint(.white) }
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
                            if model.isSubmitting { ProgressView().tint(.white) }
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
                        withAnimation(.easeInOut(duration: 0.16)) { fallbackScale = 1 }
                    }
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
// Coda's panel over Aloha's local data: 「我喜欢」 plus the
// saved playlists. Gap, stated: no platform playlists —
// Aloha has no account playlist write path, so Coda's
// per-platform sections, cross-platform song matching and
// platform-side creation do not exist here; creation is a
// local playlist holding the track.

private struct AlohaCodaAddToPlaylistColumn: View {
    let track: PlaylistTrack
    @ObservedObject var viewModel: AlohaViewModel
    let accent: Color
    let onClose: () -> Void
    @State private var query = ""
    @State private var newName = ""
    @State private var isCreating = false
    @State private var isSaving = false
    @FocusState private var isNameFocused: Bool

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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L.string("coda.playlist.title"))
                    .font(.title2.weight(.bold))
                Spacer()
                Button {
                    newName = ""
                    isCreating = true
                    isNameFocused = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.08), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AlohaCodaPressableStyle())
                .accessibilityLabel(L.string("coda.playlist.new"))
                .accessibilityIdentifier("createPlaylistMenu")
                Button {
                    isNameFocused = false
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.08), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AlohaCodaPressableStyle())
                .accessibilityLabel(L.string("coda.playlist.close"))
            }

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
            .foregroundStyle(.white.opacity(0.6))
            .padding(12)
            .background(.black.opacity(0.18), in: Capsule())

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if isCreating {
                        creationEditor
                        Divider().overlay(.white.opacity(0.08))
                    }
                    if showsLiked {
                        likedRow
                        Divider().overlay(.white.opacity(0.08))
                    }
                    ForEach(playlists) { playlist in
                        playlistRow(playlist)
                        Divider().overlay(.white.opacity(0.08))
                    }
                    if query.isEmpty && playlists.isEmpty {
                        Text(L.string("coda.playlist.empty"))
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, minHeight: 100)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.bottom, 8)
        .modifier(AlohaPlayerPanelKeyboardInset())
        .disabled(isSaving)
        .overlay { if isSaving { ProgressView().tint(.white) } }
        .onDisappear { isNameFocused = false }
    }

    private var creationEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.string("coda.playlist.createTitle"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 16) {
                TextField(L.string("coda.playlist.name"), text: $newName)
                    .foregroundStyle(.white)
                    .tint(.white)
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
                    newName = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(accent)
                .accessibilityLabel(L.string("coda.playlist.cancelCreate"))
                Button { create() } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .semibold))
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
                    } placeholder: { Color.white.opacity(0.08) }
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
                        } placeholder: { Color.white.opacity(0.08) }
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        Image(systemName: "music.note")
                            .frame(width: 48, height: 48)
                            .background(Color.white.opacity(0.08))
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
                    .font(.subheadline).foregroundStyle(.white.opacity(0.6))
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
        .contentShape(Rectangle())
    }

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
                    if let artist = item.track.displayArtist {
                        Text(artist)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.55))
                    }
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
                Label(L.string("coda.queue.remove"), systemImage: "minus.circle")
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
// spectrum bands rest at zero — no tap on Aloha's playback path)

struct AlohaFluidBackground: View {
    let artwork: UIImage?
    let artworkKey: String?
    let accent: Color
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        AlohaFluidSurface(artwork: artwork, artworkKey: artworkKey, accent: accent,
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
    let accent: Color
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
        view.update(artwork: artwork, artworkKey: artworkKey, accent: accent,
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
    }
    @objc private func resumeRendering() {
        lastTime = nil; updateLink(); drawFrame()
    }

    func update(artwork: UIImage?, artworkKey: String?, accent: Color, running: Bool,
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
        fallback.colors = [UIColor(accent).cgColor, UIColor.black.cgColor]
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
        // No spectrum tap: bands/onsets rest at zero, flow runs.
        motion.advance(delta: delta, levels: [], flowing: running)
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
/// Aloha mapping (stated gaps, nothing invented): Aloha has
/// no PlaybackSourceMode setting, so the 音源 mode section
/// (shown in Coda only with custom sources, :86-88) is
/// omitted; no downloaded/cached copy list reaches this
/// sheet, so the 本地 section (:148-172) is omitted; a
/// channel answers one stream, so a platform section's rows
/// are the resolver's attempts for that platform titled by
/// the tier they claimed (channel name when no tier is
/// known), not a per-platform tier catalogue; picking a row
/// chooses that channel and, on the song's own platform,
/// also sets the active network's expected tier, as Coda's
/// official row does (:292-294, :627-638). Membership badge
/// has no Aloha data and is omitted from the header.
private struct AlohaSourcePickerSheet: View {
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

    init(player: PlayerViewModel) {
        self.player = player
        _preferSpatialAudio = State(initialValue: player.preferSpatialAudio)
        _usesCellular = State(initialValue: player.usesCellularQuality)
    }

    var body: some View {
        // Stored stops are read from UserDefaults; a commit
        // bumps the revision to redraw them.
        let _ = qualityRevision
        return NavigationStack {
            Form {
                if let track = player.currentTrack {
                    Section {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.title).font(.headline).lineLimit(2)
                            Text(currentDescription)
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .padding(.vertical, 2)
                    }
                }
                expectedQualitySection
                bestSection
                ForEach(platformSections) { section in
                    platformSection(section)
                }
            }
            // pageFormRows + pageFormStyle (PageFormStyle.swift
            // :29-56): grouped form; iPad rows on
            // secondarySystemBackground over a hidden backdrop.
            .modifier(AlohaCodaPageFormStyle())
            .tint(player.themeAccent)
            .navigationTitle(L.string("coda.sourcePicker.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                }
            }
            .disabled(player.changingQuality)
            .overlay {
                if player.changingQuality {
                    ProgressView(L.string("coda.sourcePicker.switching"))
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .task {
                await player.loadOfficialChannels()
                while !Task.isCancelled {
                    usesCellular = player.usesCellularQuality
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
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
    /// settings tier it corresponds to （高 -> 极高， 无损优先 ->
    /// 无损）, so the page opens on what playback asks for.
    private func shownLevel(metered: Bool) -> AlohaExpectedQualityLevel {
        if let stored = player.expectedQuality(metered: metered) { return stored }
        switch player.defaultAudioQuality {
        case .standard: return .standard
        case .high: return .exhigh
        case .losslessFirst, .losslessOnly: return .lossless
        }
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
        let level: AlohaExpectedQualityLevel
        let isCurrent: Bool
    }

    private var isComparing: Bool {
        player.isResolving || player.changingQuality
    }

    private var best: BestCandidate? {
        var candidates: [BestCandidate] = []
        for row in allRows {
            guard let level = row.level, row.isPlayable else { continue }
            candidates.append(BestCandidate(
                rowID: row.id, provider: row.provider,
                platformName: player.channelDisplayName(for: row.provider),
                level: level, isCurrent: row.id == currentRowID))
        }
        if candidates.allSatisfy({ $0.isCurrent }),
           player.offersQuality,
           let current = player.currentQualityLevel,
           rank(current) < rank(.lossless) {
            candidates.append(BestCandidate(
                rowID: nil, provider: nil, platformName: currentPlatformName,
                level: .lossless, isCurrent: false))
        }
        // Strictly-greater wins, so a tie keeps the earlier
        // candidate: own platform before the others, in row
        // order (PlaybackSourcePicker.swift:540-545).
        var result: BestCandidate?
        for candidate in candidates
        where result.map({ rank(candidate.level) > rank($0.level) }) ?? true {
            result = candidate
        }
        return result
    }

    private func rank(_ level: AlohaExpectedQualityLevel) -> Int {
        AlohaExpectedQualityLevel.allCases.firstIndex(of: level) ?? 0
    }

    private var bestDescription: String {
        guard let best else {
            return isComparing
                ? L.string("coda.sourcePicker.bestComparing")
                : L.string("coda.sourcePicker.bestNone")
        }
        return "\(best.platformName) · \(best.level.title)"
    }

    private var bestSection: some View {
        Section {
            Button {
                guard let best, !best.isCurrent else { return }
                if let provider = best.provider {
                    player.chooseChannel(provider: provider)
                } else {
                    player.playQuality(.losslessPreferred)
                }
            } label: {
                AlohaSourceOptionLabel(
                    title: L.string("coda.sourcePicker.best"),
                    detail: bestDescription,
                    isLoading: isComparing && best == nil,
                    isAvailable: best != nil && best?.isCurrent != true,
                    accent: player.themeAccent)
            }
            .buttonStyle(.plain)
            .disabled(best == nil || best?.isCurrent == true)
        } footer: {
            Text(L.string("coda.sourcePicker.bestFooter"))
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
        var id: String { "\(platform.rawValue)|\(provider)" }
        var level: AlohaExpectedQualityLevel? {
            guard case .succeeded(let format) = attempt?.outcome else { return nil }
            return AlohaExpectedQualityLevel.claimed(format)
        }
        var isPlayable: Bool {
            if case .succeeded = attempt?.outcome { return true }
            return attempt == nil
        }
    }

    private struct PlatformSection: Identifiable {
        let platform: MusicPlatform
        let rows: [ChannelRow]
        var id: String { platform.rawValue }
    }

    /// The song's own platform first (Coda's official
    /// section), then every other platform the resolver
    /// tried, in attempt order. Untried 官方源 channels join
    /// the song's platform section.
    private var platformSections: [PlatformSection] {
        var order: [MusicPlatform] = []
        var grouped: [MusicPlatform: [ChannelRow]] = [:]
        for attempt in player.channelAttempts {
            if grouped[attempt.platform] == nil { order.append(attempt.platform) }
            grouped[attempt.platform, default: []].append(
                ChannelRow(provider: attempt.provider,
                           platform: attempt.platform, attempt: attempt))
        }
        let own = ownPlatform
        let tried = Set(player.channelAttempts.map(\.provider))
        for id in player.officialChannelIDs where !tried.contains(id) {
            if grouped[own] == nil { order.append(own) }
            grouped[own, default: []].append(
                ChannelRow(provider: id, platform: own, attempt: nil))
        }
        if order.isEmpty { order = [own] }
        order.sort { $0 == own && $1 != own }
        return order.map { PlatformSection(platform: $0, rows: grouped[$0] ?? []) }
    }

    private var allRows: [ChannelRow] { platformSections.flatMap(\.rows) }

    private var ownPlatform: MusicPlatform {
        if let raw = player.currentTrack?.effectiveSource.rawValue,
           let platform = MusicPlatform(rawValue: raw) {
            return platform
        }
        return player.channelAttempts.first?.platform ?? .netease
    }

    /// The playing row: the first succeeded attempt.
    private var currentRowID: String? {
        allRows.first { if case .succeeded = $0.attempt?.outcome { return true }
                        return false }?.id
    }

    private func platformSection(_ section: PlatformSection) -> some View {
        Section {
            if section.rows.isEmpty {
                if isComparing {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L.string("coda.sourcePicker.loadingQuality"))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(L.string("coda.sourcePicker.noQuality"))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(section.rows) { row in
                channelRow(row, in: section)
            }
        } header: {
            accountHeader(platform: section.platform)
        } footer: {
            if section.platform == ownPlatform {
                Text(L.string("coda.sourcePicker.officialFooter"))
            }
        }
    }

    private func channelRow(_ row: ChannelRow, in section: PlatformSection) -> some View {
        let isCurrent = row.id == currentRowID
        let isBest = best?.rowID == row.id
        return Button {
            guard !isCurrent else { return }
            // The song's own platform: picking a tier also
            // sets the active network's expected quality
            // (chooseOfficial, :627-638).
            if section.platform == ownPlatform, let level = row.level {
                player.setExpectedQuality(level, metered: usesCellular)
                qualityRevision &+= 1
            }
            player.chooseChannel(provider: row.provider)
        } label: {
            AlohaSourceOptionLabel(
                title: row.level?.title
                    ?? player.channelDisplayName(for: row.provider),
                detail: rowDetail(row, isCurrent: isCurrent),
                warning: rowWarning(row),
                isAvailable: row.isPlayable || isCurrent,
                isBest: isBest, isCurrent: isCurrent,
                accent: player.themeAccent)
        }
        .buttonStyle(.plain)
        .disabled(!row.isPlayable)
    }

    private func rowDetail(_ row: ChannelRow, isCurrent: Bool) -> String {
        var parts: [String] = []
        if row.level != nil {
            parts.append(player.channelDisplayName(for: row.provider))
        }
        if isCurrent {
            parts.append(L.string("coda.sourcePicker.playing"))
        } else if let level = row.level,
                  level == player.activeExpectedQuality {
            parts.append(L.string("coda.sourcePicker.expectedTier"))
        }
        switch row.attempt?.outcome {
        case .notTried, nil:
            parts.append(L.string("nowplaying.channels.notTried"))
        case .succeeded, .failed:
            break
        }
        return parts.joined(separator: " · ")
    }

    private func rowWarning(_ row: ChannelRow) -> String? {
        if case .failed(let error) = row.attempt?.outcome {
            return L.sourceErrorText(error)
        }
        return nil
    }

    // MARK: - Account header (PlaybackSourceAccountHeader
    // :642-707; avatar 18, spacing 6, 未登录 tertiary)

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

    private func accountHeader(platform: MusicPlatform) -> some View {
        let record = accounts.accounts[platform.rawValue]
            ?? accounts.accounts["aloha-\(platform.rawValue)"]
        return HStack(spacing: 6) {
            Text(platformName(platform))
            Text("·").accessibilityHidden(true)
            if let record, !record.nickname.isEmpty {
                CachedCoverImage(
                    url: record.avatarURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }
                ) { $0.resizable().scaledToFill() } placeholder: {
                    ZStack {
                        Circle().fill(.secondary.opacity(0.25))
                        Text(String(record.nickname.prefix(1)))
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .frame(width: 18, height: 18)
                .clipShape(Circle())
                .accessibilityHidden(true)
                Text(record.nickname).lineLimit(1).truncationMode(.tail)
            } else {
                Text(L.string("accounts.notLoggedIn")).foregroundStyle(.tertiary)
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Current (currentDescription :520-534)

    private var currentPlatformName: String {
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
    private var currentDescription: String {
        guard player.currentTrack != nil else { return "" }
        let tier = player.currentQualityLevel?.title
            ?? L.string("play.quality.unconfirmed")
        return L.string("coda.sourcePicker.current")
            + currentPlatformName + " · " + tier
    }
}

/// SourceOptionLabel (DownloadSourcePicker.swift:177-221):
/// title with 最佳 capsule, caption detail, red warning,
/// trailing spinner / checkmark / chevron. Accent is Aloha's
/// theme accent in place of Coda's Theme.accent.
private struct AlohaSourceOptionLabel: View {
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
                ProgressView().controlSize(.small)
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
private struct AlohaCodaPageFormStyle: ViewModifier {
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

    private static let levels = AlohaExpectedQualityLevel.allCases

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
