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
// Gaps (stated, not invented): no fluid Metal backdrop (blurred
// cover + theme gradient instead of NowPlayingFluidBackground);
// no comments panel and no add-to-playlist panel (favorite
// toggles like, as Aloha's other skins); lyrics render through
// Aloha's LyricsPanelView (no karaoke glyph renderer / romaji /
// translation annotation buttons); no artwork swipe-to-change
// track; scrubber/volume reuse Aloha's SeekBar/VolumeBar (no
// quality badge in the scrubber row); artwork/metadata do not
// morph between header and large page (crossfade instead).

import SwiftUI
import UIKit

struct CodaPlayerSkinView: View {
    let player: PlayerViewModel
    /// The shared "…" menu, passed in like the other skins; its
    /// label is Coda's (title3 semibold ellipsis in 40pt).
    let menu: NowPlayingMoreMenu

    private enum Panel { case lyrics, queue }

    /// Coda remembers the lyrics/artwork choice across launches
    /// (`player.singleColumnLyricsVisible`, default true).
    @AppStorage("player.singleColumnLyricsVisible") private var showsLyrics = true
    @State private var panel: Panel = .lyrics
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

    // MARK: Backdrop (gap: blurred cover, not Coda's fluid field)

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [accent.opacity(0.55), Color.black.opacity(0.92)],
                           startPoint: .top, endPoint: .bottom)
            if let coverURL = player.currentCoverURL {
                SavedCoverImage(remote: coverURL, local: player.currentLocalCoverURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: { Color.clear }
                .blur(radius: 60)
                .saturation(1.35)
                .opacity(0.75)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0),
                                   .init(color: .black.opacity(0.22), location: 0.45),
                                   .init(color: .black.opacity(0.5), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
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
                panelContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, lyricsInterface ? 0 : metrics.totalHeight)
                    .opacity(showsArtwork ? 0 : 1)
                    .allowsHitTesting(!showsArtwork)
            }
            .frame(width: controlsWidth)
            .animation(reduceMotion ? nil : .smooth(duration: 0.30), value: showsArtwork)

            if showsArtwork {
                artworkPage(width: width, controlsWidth: controlsWidth, metrics: metrics)
                    .transition(.opacity)
            }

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
                    .padding(.bottom, lyricsInterface ? 0 : metrics.totalHeight)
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

    @ViewBuilder
    private var panelContent: some View {
        switch panel {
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
