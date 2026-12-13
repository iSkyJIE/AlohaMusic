// MARK: - Coda player skin (Jack 2026-12-13)
//
// Port of Coda's iOS Now Playing page (iSkyJIE/Coda 0.1.6,
// Sources/Coda/Features/Player/NowPlayingView.swift) as a fifth
// player style, selectable in the player's "…" menu beside
// standard / glass / studio / turntable. Sizes and layout follow
// the source; only the colour follows Aloha's colour theme
// (active states / accent), the rest stays Coda's white-on-dark.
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
//   utility gap 4, utility 50, track 7, total 280 (:246-261).
//   Layers offset 180/165/148/128 with delays when auto-hidden
//   (:263-285); controls auto-hide after 3s over lyrics while
//   playing, tap blank space toggles (:395-405, :692-721).
// - Transport: five equal columns; shuffle/repeat 17, prev/next
//   28, play/pause 40, glyph scale min(1, width/280); active
//   rounded-8 white 0.14 behind size+16 x size+12
//   (PlayerBar.swift:978-1090).
// - Utility bar: device (AirPlay) left, panel buttons right,
//   spacing 8; button glyph 20 medium in 44, selected white /
//   unselected white 0.65, selected bg white 0.16 radius 10
//   inset 3 (:723-775, :1069-1097). Spacing tokens small 8 /
//   control 12 / component 16 (DesignSystem/Theme.swift:47-63).
// - Landscape split: left artwork + metadata (spacing 14),
//   right lyrics/queue with controls floating at the bottom,
//   control scale by height clamp(content*0.62/280, .72, 1)
//   (:866-1025).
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
//
// Gaps (stated, not invented): no audio-reactive spectrum
// bands/onsets in the fluid backdrop (flow + cover crossfade
// only); no add-to-playlist panel (favorite toggles like, as
// Aloha's other skins); lyrics render through
// Aloha's LyricsPanelView (no karaoke glyph renderer / romaji /
// translation annotation buttons); no artwork swipe-to-change
// track; scrubber/volume reuse Aloha's SeekBar/VolumeBar (no
// quality badge in the scrubber row); artwork/metadata do not
// morph between header and large page (crossfade instead).

import Combine
import CoreImage
import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import os

struct CodaPlayerSkinView: View {
    let player: PlayerViewModel
    /// The shared "…" menu, passed in like the other skins; its
    /// label is Coda's (title3 semibold ellipsis in 40pt).
    let menu: NowPlayingMoreMenu

    private enum Panel { case lyrics, queue, comments }

    /// Coda remembers the lyrics/artwork choice across launches
    /// (`player.singleColumnLyricsVisible`, default true).
    @AppStorage("player.singleColumnLyricsVisible") private var showsLyrics = true
    @State private var panel: Panel = .lyrics
    @State private var commentsStore: AlohaSongCommentsStore?
    @State private var artworkImage: UIImage?
    @State private var controlsCollapsed = false
    @State private var controlsGeneration = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var accent: Color { player.themeAccent }
    private var showsArtwork: Bool { !showsLyrics && panel == .lyrics }
    private var lyricsInterface: Bool {
        panel == .lyrics && player.lyricsStore?.lyrics?.lines.isEmpty == false
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backdrop
                if geo.size.width < 600 || geo.size.height > geo.size.width {
                    portrait(size: geo.size)
                } else {
                    landscape(size: geo.size)
                }
                // Close chevron: Coda dismisses by drag/handle;
                // Aloha's skins close with the chevron top-left.
                VStack {
                    HStack {
                        Button { player.closeNowPlaying() } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 40, height: 40)
                                .background(.white.opacity(0.14), in: Circle())
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L.string("player.close"))
                        Spacer(minLength: 0)
                        Capsule().fill(.white.opacity(0.35))
                            .frame(width: 36, height: 5)
                            .padding(.top, 8)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                        Color.clear.frame(width: 40, height: 40)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Spacer(minLength: 0)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
        .onChange(of: player.isPlaying) { _ in registerActivity() }
        .onChange(of: panel) { _ in registerActivity() }
        .onChange(of: showsLyrics) { _ in registerActivity() }
        .task(id: controlsGeneration) {
            guard !showsArtwork, player.isPlaying, lyricsInterface,
                  !controlsCollapsed, !voiceOver else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, lyricsInterface, player.isPlaying else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
                controlsCollapsed = true
            }
        }
    }

    // MARK: Backdrop (Coda fluid Metal field)

    private var backdrop: some View {
        AlohaFluidBackground(artwork: artworkImage,
                             artworkKey: player.currentCoverURL?.absoluteString,
                             accent: accent, playing: player.isPlaying)
            .task(id: player.currentCoverURL) { await loadArtwork() }
    }

    private func loadArtwork() async {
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
        return ZStack(alignment: .bottom) {
            VStack(spacing: isNarrow ? 8 : 16) {
                header(width: controlsWidth, artworkSize: 72)
                    .offset(y: showsArtwork && !reduceMotion ? 40 : 0)
                    .opacity(showsArtwork ? 0 : 1)
                    .animation(CodaPageMotion.header(presented: !showsArtwork, reduced: reduceMotion),
                               value: showsArtwork)
                panelContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, lyricsInterface ? 0
                             : panel == .lyrics ? metrics.totalHeight : metrics.utilityHeight)
                    .scaleEffect(showsArtwork && !reduceMotion ? 0.90 : 1)
                    .animation(CodaPageMotion.lyricsSpatial(reduced: reduceMotion), value: showsArtwork)
                    .opacity(showsArtwork ? 0 : 1)
                    .animation(CodaPageMotion.opacity(reduced: reduceMotion), value: showsArtwork)
                    .allowsHitTesting(!showsArtwork)
            }
            .frame(width: controlsWidth)

            artworkPage(width: width, controlsWidth: controlsWidth, metrics: metrics)
                .offset(y: showsArtwork || reduceMotion ? 0 : -300)
                .opacity(showsArtwork ? 1 : 0)
                .allowsHitTesting(showsArtwork)
                .accessibilityHidden(!showsArtwork)
                .animation(reduceMotion ? nil : .smooth(
                    duration: showsArtwork ? 0.22 : 0.24).delay(showsArtwork ? 0.07 : 0),
                    value: showsArtwork)

            controls(width: controlsWidth, metrics: metrics)
                .allowsHitTesting(panel != .lyrics || !controlsCollapsed)
        }
        .frame(width: width)
        .padding(.top, UIDevice.current.userInterfaceIdiom == .pad ? 64 : 34)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { toggleControlsFromTap() }
    }

    /// Large artwork above metadata and the same controls.
    private func artworkPage(width: CGFloat, controlsWidth: CGFloat, metrics: Metrics) -> some View {
        GeometryReader { available in
            let coverSize = max(0, min(width,
                available.size.height - metrics.totalHeight - 56 - 32))
            VStack(spacing: 0) {
                artwork(size: coverSize, large: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                trackInfoRow(width: controlsWidth)
                    .frame(width: controlsWidth, alignment: .leading)
                    .frame(minHeight: 56)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
                Color.clear.frame(height: metrics.totalHeight)
                    .accessibilityHidden(true)
            }
            .frame(width: width, height: available.size.height)
        }
    }

    // MARK: Landscape split

    private func landscape(size: CGSize) -> some View {
        let metrics = Metrics(scale: min(1, max(0.72, size.height * 0.62 / 280)))
        let leftWidth = size.width / 2
        let rightWidth = max(0, size.width - leftWidth - 20)
        let coverSize = max(0, min(leftWidth - 40, size.height - 56 - 14 - 16))
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                artwork(size: coverSize, large: true)
                Spacer(minLength: 14)
                trackInfoRow(width: coverSize)
                    .frame(width: coverSize, height: 56)
            }
            .frame(width: leftWidth, height: size.height - 16)
            ZStack(alignment: .bottom) {
                panelContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, lyricsInterface ? 0 : panel == .lyrics ? metrics.totalHeight : metrics.utilityHeight)
                controls(width: rightWidth, metrics: metrics)
                    .allowsHitTesting(panel != .lyrics || !controlsCollapsed)
            }
            .frame(width: rightWidth, height: size.height - 16)
            .padding(.trailing, 20)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture { toggleControlsFromTap() }
    }

    // MARK: Header / metadata

    private func header(width: CGFloat, artworkSize: CGFloat) -> some View {
        HStack(spacing: 12) {
            artwork(size: artworkSize, large: false)
            trackInfoRow(width: max(0, width - artworkSize - 12))
                .frame(maxWidth: .infinity)
        }
        .frame(width: width)
        .frame(minHeight: max(72, 56))
    }

    private func trackInfoRow(width: CGFloat) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.title ?? "")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(player.currentTrack?.displayArtist ?? L.string("player.unknownArtist"))
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if player.currentTrack != nil {
                Button { player.toggleLikeCurrentTrack() } label: {
                    Image(systemName: player.isCurrentTrackLiked ? "heart.fill" : "heart")
                        .font(.system(size: 22))
                        .foregroundStyle(player.isCurrentTrackLiked ? accent : .white)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.string(player.isCurrentTrackLiked ? "favorites.unlike" : "favorites.like"))
                menu.frame(width: 44, height: 44)
            }
        }
    }

    private func artwork(size: CGFloat, large: Bool) -> some View {
        Rectangle().fill(.white.opacity(0.06))
            .overlay {
                if let coverURL = player.currentCoverURL {
                    SavedCoverImage(remote: coverURL, local: player.currentLocalCoverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Color.clear }
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(large && !player.isPlaying && !player.isResolving ? 0.74 : 1)
            .shadow(color: .black.opacity(large ? (player.isPlaying ? 0.34 : 0.18) : 0),
                    radius: large ? (player.isPlaying ? 26 : 14) : 0,
                    y: large ? (player.isPlaying ? 15 : 8) : 0)
            .animation(reduceMotion ? nil : .smooth(duration: 0.48), value: player.isPlaying)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture {
                if large { showsLyrics = true; panel = .lyrics }
            }
            .accessibilityHidden(true)
    }

    // MARK: Panels

    private var panelContent: some View {
        ZStack {
            panelPage.transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: panel)
    }

    @ViewBuilder
    private var panelPage: some View {
        switch panel {
        case .comments:
            if let track = player.currentTrack, let commentsStore,
               commentsStore.trackKey == AlohaSongCommentsStore.key(for: track) {
                AlohaSongCommentsColumn(track: track, model: commentsStore)
                    .id(commentsStore.trackKey)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 32, weight: .light))
                    Text(L.string("coda.comments.unavailable"))
                        .font(.subheadline)
                }
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .queue:
            UpNextPanelView(player: player)
                .transition(.opacity)
        case .lyrics:
            if let store = player.lyricsStore, player.currentTrack != nil {
                LyricsPanelView(store: store, player: player, fontSize: 28)
                    .transition(.opacity)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 32, weight: .light))
                    Text(L.string("lyrics.none"))
                        .font(.subheadline)
                }
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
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
        var totalHeight: CGFloat { 280 * scale }
    }

    private func controls(width: CGFloat, metrics: Metrics) -> some View {
        VStack(spacing: 0) {
            if panel == .lyrics {
                layer(offset: 180, delay: 0.025) {
                    SeekBar(player: player, fill: accent)
                        .frame(height: metrics.progressHeight)
                }
                Color.clear.frame(height: metrics.progressGap)
                layer(offset: 165, delay: 0.05) {
                    transport(width: width, height: metrics.transportHeight)
                }
                Color.clear.frame(height: metrics.transportGap)
                layer(offset: 148, delay: 0.075) {
                    VolumeBar()
                        .frame(height: metrics.volumeHeight)
                }
                Color.clear.frame(height: metrics.utilityGap)
            }
            layer(offset: 128, delay: 0.10) {
                utilityBar.frame(height: metrics.utilityHeight)
            }
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            Color.clear.contentShape(Rectangle()).onTapGesture { registerActivity() }
        }
    }

    private func layer<Content: View>(offset: CGFloat, delay: Double,
                                      @ViewBuilder content: () -> Content) -> some View {
        content()
            .offset(y: controlsCollapsed && !reduceMotion ? offset : 0)
            .opacity(controlsCollapsed && panel == .lyrics ? 0 : 1)
            .animation(reduceMotion ? nil
                       : .smooth(duration: 0.24).delay(controlsCollapsed ? delay : 0),
                       value: controlsCollapsed)
    }

    private func transport(width: CGFloat, height: CGFloat) -> some View {
        let glyph = min(1, width / 280)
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
                    transportButton(icon: "arrow.clockwise", label: L.string("player.retry"),
                                    size: 36 * glyph, width: width / 5, height: height) {
                        player.retryCurrentTrack()
                    }
                } else if player.isResolving && !player.isPlaying {
                    ProgressView().tint(.white)
                        .frame(width: width / 5, height: height)
                } else {
                    transportButton(icon: player.isPlaying ? "pause.fill" : "play.fill",
                                    label: L.string(player.isPlaying ? "player.pause" : "player.play"),
                                    size: 40 * glyph, width: width / 5, height: height,
                                    disabled: player.currentTrack == nil) {
                        player.togglePlayPause()
                    }
                    .playPauseSymbolTransition()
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
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? accent : .white)
                .frame(width: width, height: height)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.white.opacity(active ? 0.14 : 0))
                        .frame(width: min(width, size + 16), height: min(height, size + 12))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var utilityBar: some View {
        HStack(spacing: 0) {
            AirPlayButton()
                .frame(width: 44, height: 44)
                .accessibilityLabel(L.string("nowplaying.airPlay"))
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                panelButton("text.bubble", label: L.string("coda.comments.title"),
                            selected: panel == .comments) {
                    if let track = player.currentTrack,
                       commentsStore?.trackKey != AlohaSongCommentsStore.key(for: track) {
                        commentsStore = AlohaSongCommentsStore(track: track)
                    }
                    panel = panel == .comments ? .lyrics : .comments
                }
                .disabled(player.currentTrack == nil)
                .opacity(player.currentTrack == nil ? 0.35 : 1)
                panelButton("list.bullet", label: L.string("nowplaying.upNext"),
                            selected: panel == .queue) {
                    panel = panel == .queue ? .lyrics : .queue
                }
                panelButton("quote.bubble", label: L.string("lyrics.title"),
                            selected: panel == .lyrics && showsLyrics) {
                    if panel == .lyrics {
                        showsLyrics.toggle()
                    } else {
                        panel = .lyrics
                        showsLyrics = true
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func panelButton(_ icon: String, label: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(selected ? accent : .white.opacity(0.65))
                .frame(width: 44, height: 44)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(selected ? 0.16 : 0))
                        .padding(3)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: selected)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: Auto-hide

    private func registerActivity() {
        controlsGeneration &+= 1
        if controlsCollapsed {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
                controlsCollapsed = false
            }
        }
    }

    private func toggleControlsFromTap() {
        guard panel == .lyrics, lyricsInterface, !voiceOver else {
            registerActivity()
            return
        }
        if controlsCollapsed {
            registerActivity()
        } else if player.isPlaying {
            controlsGeneration &+= 1
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.34)) {
                controlsCollapsed = true
            }
        }
    }
}

// MARK: - Page motion (NowPlayingView.swift:8-33)

private enum CodaPageMotion {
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
            if model.acceptsChanges { composer }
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
                    .disabled(model.busyCommentIDs.contains(comment.id) || !model.acceptsChanges
                              || !model.isProviderLoggedIn)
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
                if model.acceptsChanges {
                    Button(L.string("coda.comments.reply")) {
                        model.replyingTo = comment
                        isComposing = true
                    }
                    .disabled(!model.isProviderLoggedIn)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .buttonStyle(.plain)
                }
            }
        }
        .contextMenu {
            if model.acceptsChanges {
                Button(L.string("coda.comments.reply")) {
                    model.replyingTo = comment
                    isComposing = true
                }
                .disabled(!model.isProviderLoggedIn)
                if let uid = model.providerAccountID, uid == comment.user.userID {
                    Button(L.string("coda.comments.delete"), role: .destructive) {
                        deleting = comment
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var composer: some View {
        if !model.isProviderLoggedIn {
            Text(L.string("coda.comments.loginToComment"))
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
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
                            if await model.send() { isComposing = false }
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

// MARK: - Fluid background (NowPlayingFluidBackground.swift, iOS only;
// spectrum bands rest at zero — no tap on Aloha's playback path)

struct AlohaFluidBackground: View {
    let artwork: UIImage?
    let artworkKey: String?
    let accent: Color
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        AlohaFluidSurface(artwork: artwork, artworkKey: artworkKey, accent: accent,
                          running: playing && !reduceMotion,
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
                    running: running, increasedContrast: increasedContrast,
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
                increasedContrast: Bool, reduceMotion: Bool) {
        let redraw = self.running != running || self.increasedContrast != increasedContrast
            || self.reducedMotion != reduceMotion
        self.running = running
        self.reducedMotion = reduceMotion
        self.increasedContrast = increasedContrast
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fallback.colors = [UIColor(accent).cgColor, UIColor.black.cgColor]
        fallback.startPoint = .zero
        fallback.endPoint = CGPoint(x: 1, y: 1)
        fallback.opacity = 0.73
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
            time: Float(motion.time), darkness: 1,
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
