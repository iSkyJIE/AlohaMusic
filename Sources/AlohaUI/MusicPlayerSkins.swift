// MARK: - Player skins (1.0.9, Yingxia §6)
//
// Four Now Playing looks, after Yingxia `MusicPlayerSkins` /
// `MusicStudioSkin` / `Turntable/MusicTurntableSkin` (GPL-3.0 —
// structure studied and adapted; this plugin is AGPL-3.0):
//   - standard: the §3 page in NowPlayingView.swift.
//   - glass (Pro): cover fills the screen, blurred; a thick
//     glass panel floats near the bottom (width ≤ 560, height
//     420–620, corner radius 34): translucent glass on top
//     ("正在播放" + title 26pt bold + artist 16pt + album /
//     quality / failure / channel line + next-up line), near-
//     black panel below (big red time 40pt + thin scrubber +
//     transport + volume + 4 lyric lines). Close top-left,
//     AirPlay top-right. Tint follows the per-theme settings
//     glassTintLight / glassTintDark (1.0.102).
//     Ripple: Metal ripple is not available in the plugin, so a
//     tap does a small spring scale on the panel instead — see
//     the report; the gap is recorded there.
//   - studio (Pro): light console (#ECECF0 / ink #121212 / red
//     #EE3333), Yingxia's iPhone `MusicStudioPhone` 390x812
//     single column scaled to fit (scale min(1.15, w/390,
//     h/812), no floor): header (close / title / AirPlay /
//     Up Next / menu knobs, 36pt), 296pt turntable (the cover
//     as the record, tonearm swinging with the song, volume
//     knob, drag to seek), big time 58pt + "Ends in / Next
//     song in", lyrics over a dot wave (178pt, 2 lines) with
//     a red NOW line, transport (previous 56 / play 68 ink /
//     next 56 in a white capsule). Shuffle / Repeat are small
//     cards (red switch + next song / repeat mode). No volume
//     ruler on the phone — volume rides the turntable dial +
//     the hidden system slider.
//   - turntable (free): 2D approximation of Yingxia's 3D GLB
//     turntable — a spinning disc (cover as the label, turns
//     while playing, stops where it is on pause) + the queue as
//     a record-sleeve rack beside it (wide) or below it
//     (narrow): tap a sleeve to bring it forward, tap again to
//     play it. A glass panel below holds song / position /
//     transport. The panel has three states (rack / lyrics /
//     hidden), remembered across launches. Dragging turns the
//     disc, so swipe-to-dismiss is disabled — close only with
//     the chevron (see NowPlayingView
//     `.interactiveDismissDisabled`).
//
// The gap to Yingxia's 3D turntable (SceneKit + turntable.glb)
// is recorded in the parent's VERIFICATION, not here: this file
// is deliberately 2D.

import SwiftUI
import Combine
import UIKit
import AVKit
import AVFoundation
import CoreImage

// MARK: - Shared bits

private func skinStyleName(_ style: PlayerStyle) -> String {
    switch style {
    case .standard: return L.string("settings.playerStyle.standard")
    case .glass: return L.string("settings.playerStyle.glass")
    case .studio: return L.string("settings.playerStyle.studio")
    case .turntable: return L.string("settings.playerStyle.turntable")
    case .coda: return L.string("settings.playerStyle.coda")
    }
}

// MARK: - Glass skin (Pro)

/// Yingxia's `MusicGlassPhone`: the cover fills the screen
/// blurred; a thick glass panel floats near the bottom.
// MARK: - Glass skin

/// Yingxia's `MusicGlassPhone` (GPL-3.0 — structure copied with
/// attribution; this plugin is AGPL-3.0): the iPhone glass slab.
/// Card: width min(560, canvas.width - 24); height min(620,
/// max(420, canvas.height - top inset - 230)); bottom just above
/// the home indicator (canvas.height - max(bottom inset, 12) - 2),
/// centred horizontally. Inside, the song pane over the dark
/// control pane: "NOW PLAYING" 11pt semibold tracking 1.6, menu
/// 34pt, title 26 bold (2 lines when the card is roomy),
/// artist 16, icon info rows, Up Next button row opening a
/// sheet; control pane: 40pt red time, scrubber, transport
/// (shuffle 38 / prev 50 / 64pt white play / next 50 / repeat
/// 38), volume, 4 lyric lines (15pt, current 18pt) fading at
/// the foot. The card is a real glass lens (`.glassSurface`,
/// iOS 26 Liquid Glass, ultraThinMaterial below); the control
/// pane is near-black with a gradient fade into the glass
/// above. No tap ripples: Yingxia's ripple machinery
/// (LiquidGlassLook / sampler) is not ported — the lens, sizes
/// and rows are. (1.0.16 rebuild: the old panel was a plain
/// black 0.85 fill with a 36pt play glyph and no shuffle /
/// repeat — none of that is Yingxia's glass.)
/// The iPhone's Glass scene as one picture: the cover blurred to fill the screen, and the cover itself across the
/// top fading into it. Drawn once per cover and screen size: the slab draws its scene again inside its lens, where
/// a live blur and mask on that copy didn't come through (the cover ended in a hard line over black).
/// Yingxia `GlassPhoneScene` (`App/MusicPlayerSkins.swift:1212-1269`), verbatim — 1.0.72 ports it because the old
/// live scene drew the clear cover as a square of side canvas.width with no clip, so in landscape the square,
/// taller than the canvas, overflowed and the cover landed off its frame. A canvas-sized picture cannot overflow:
/// the cover is drawn centred in its top square (`top.midX - drawnSize.width / 2`), exactly as here.
enum GlassPhoneScene {
    nonisolated(unsafe) private static let context = CIContext(options: [.cacheIntermediates: false])

    nonisolated static func draw(_ cover: CGImage, size: CGSize, scale: CGFloat) -> CGImage? {
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0,
              let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        // The copy, filling the screen, blurred and a little livelier.
        let source = CIImage(cgImage: cover)
        let fill = max(canvas.width / source.extent.width, canvas.height / source.extent.height)
        let scaled = source.transformed(by: CGAffineTransform(scaleX: fill, y: fill))
        let centred = scaled.transformed(by: CGAffineTransform(translationX: (canvas.width - scaled.extent.width) / 2 - scaled.extent.minX,
                                                               y: (canvas.height - scaled.extent.height) / 2 - scaled.extent.minY))
        let blurred = centred.clampedToExtent()
            .applyingGaussianBlur(sigma: 20 * scale)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.2])
            .cropped(to: canvas)
        if let back = context.createCGImage(blurred, from: canvas) { bitmap.draw(back, in: canvas) }
        // The cover across the top, as wide as the screen (CoreGraphics' y runs up), fading out over its lower 45%.
        let side = canvas.width
        let top = CGRect(x: 0, y: canvas.height - side, width: side, height: side)
        if let mask = fade(height: Int(side)) {
            let coverSize = CGSize(width: cover.width, height: cover.height)
            let cover_fill = max(side / coverSize.width, side / coverSize.height)
            let drawnSize = CGSize(width: coverSize.width * cover_fill, height: coverSize.height * cover_fill)
            bitmap.saveGState()
            bitmap.clip(to: top, mask: mask)
            bitmap.interpolationQuality = .high
            bitmap.draw(cover, in: CGRect(x: top.midX - drawnSize.width / 2, y: top.midY - drawnSize.height / 2,
                                          width: drawnSize.width, height: drawnSize.height))
            bitmap.restoreGState()
        }
        return bitmap.makeImage()
    }

    /// White (shown) down to 55%, easing to black (hidden) at the foot.
    private nonisolated static func fade(height: Int) -> CGImage? {
        guard height > 0,
              let gray = CGContext(data: nil, width: 1, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                                        colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 1), CGColor(gray: 0.5, alpha: 1), CGColor(gray: 0, alpha: 1)] as CFArray,
                                        locations: [0, 0.55, 0.78, 1])
        else { return nil }
        gray.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(height)), end: .zero, options: [])
        return gray.makeImage()
    }
}

/// The lyrics as a skin shows them (Yingxia `MusicSkinLyrics`,
/// `App/MusicPlayerSkins.swift:367-435` at 903fe33): a few
/// lines around the one being sung, which is lit (with its
/// translation under it), the others dimmed; tap a line to go
/// to it. Lyrics without times show from the top, unlit. While
/// they load, and when there are none, one quiet line says so.
/// The listener's face, size, spacing and colours apply
/// (`LyricsLook`, Yingxia `MusicLyricsLook.shared` read at
/// `:384`): spacing `size * scale * 0.6 * lineSpacing`
/// (`:395`), font scaled (`:417`), sung/upcoming colours
/// (`:418`), Show Next Line moves the window to current+next
/// (`:390-394`).
///
/// (1.0.115) Glass and studio each hand-copied this before
/// (`glassLyrics` / `waveformLyrics`) without
/// `.fixedSize(horizontal: false, vertical: true)`
/// (Yingxia `:429`) and without the appearance: in the
/// glass panel's often-shorter-than-4-lines box SwiftUI
/// compressed each line vertically and the glyphs clipped at
/// half height (Jack 2026-12-11: glass lyrics' lower half
/// cut off). With `fixedSize` the lines keep full glyph
/// height and the overflow fades at the foot, as Yingxia's
/// container intends.
///
/// Stated gaps, not invented: Yingxia's romanization line and
/// Show Translation toggle (`:372-373,420-425`) — Aloha's
/// `LyricLine` has no romanization field, so translation
/// stays always-shown as before and there is no romanization.
/// Duet alignment and background-line scaling (`:389-393,410`)
/// — no data fields, lines stay leading-aligned at full
/// scale.
struct MusicSkinLyrics: View {
    let player: PlayerViewModel
    /// Lines shown, counting the current one, and how many of
    /// them come before it (Yingxia `:376-377`).
    var lines = 4
    var before = 1
    var size: CGFloat = 15
    var currentSize: CGFloat = 18
    var lit: Color
    var dim: Color
    var empty: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // LyricsStore is an ObservableObject nested in the
    // @Observable player, so reading it here does not
    // subscribe this view: lyrics arriving after the skin
    // opened never redrew until a page switch rebuilt it
    // (Jack 2026-12-23 studio). Subscribe explicitly.
    @State private var lyricsTick = 0
    @AppStorage("settings.showLyricsTranslation") private var showLyricsTranslation = true

    var body: some View {
        content
            .onReceive(player.lyricsStore?.objectWillChange.eraseToAnyPublisher() ?? Empty<Void, Never>().eraseToAnyPublisher()) { _ in
                lyricsTick += 1
            }
    }

    @ViewBuilder private var content: some View {
        // The listener's face, size, spacing and colours; each
        // is the style's own by default (Yingxia `:383-384`).
        let look = LyricsLook.shared
        let _ = lyricsTick
        if let store = player.lyricsStore,
           let lyrics = store.lyrics, !lyrics.lines.isEmpty {
            // Unsynced lyrics have no current line to follow.
            let current = lyrics.synced ? store.lineIndex(at: player.currentTime + store.timeOffset) : nil
            // Jack 2026-12-21: in the studio and glass skins
            // the line being sung sits on top and the unsung
            // lines below it — no already-sung line above,
            // even at the song's end (fewer lines show then).
            // Show Next Line (Yingxia `MusicLyrics.window`,
            // `Sources/TVCore/MusicLyricsAppearance.swift:163-170`,
            // consumed at `App/MusicPlayerSkins.swift:391-392`):
            // in a two-line view (studio, lines 2 before 1) the
            // toggle decides the pair — on: the line being sung
            // and the next; off: the line before and the one
            // being sung. Without this the studio always showed
            // current + next and the toggle did nothing there
            // (Jack 2026-12-23). Wider windows keep current on
            // top per Jack's 2026-12-21 rule above.
            let start: Int = {
                if lines <= 2, !look.showsNextLine, let current {
                    return min(max(0, current - before),
                               max(0, lyrics.lines.count - lines))
                }
                return min(max(0, current ?? 0), max(0, lyrics.lines.count - 1))
            }()
            VStack(alignment: .leading, spacing: size * look.scale * 0.6 * look.lineSpacing) {
                ForEach(start..<min(start + lines, lyrics.lines.count), id: \.self) { index in
                    line(store: store, lyrics.lines[index], now: index == current, synced: lyrics.synced,
                         nextLineTime: index + 1 < lyrics.lines.count ? lyrics.lines[index + 1].time : nil)
                        // The line leaving fades out quickly, so it never shows over the one taking its place
                        // (Yingxia `:397-399`).
                        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 12)),
                                                                         removal: .opacity.animation(.easeOut(duration: 0.12))))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: current)
        } else if let note = (player.lyricsStore?.isLoading == true) || player.isResolving
            ? L.string("lyrics.loadingShort") : empty {
            Text(note)
                .font(.system(size: size))
                .foregroundStyle(look.upcoming(dim))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(store: LyricsStore, _ line: LyricLine, now: Bool, synced: Bool,
                      nextLineTime: Double?) -> some View {
        let look = LyricsLook.shared
        let dim = look.upcoming(dim)
        return VStack(alignment: .leading, spacing: 3) {
            // Jack 2026-12-21: 4套播放器的歌词和逐字歌词都
            // 修改成简约播放器那种 — every line here renders
            // through the 简约 skin's own `AlohaLyricMainText`
            // (AlohaCodaPlayerSkin.swift), in this skin's inks:
            // a word-timed line rests in the karaoke typesetting
            // at dim, the line being sung sweeps glyph by glyph
            // at display cadence with sung words staying lit,
            // and a plain line is the same lit/dim Text. This
            // replaces the per-word colour runs (whole words
            // flipping at the 0.1s playhead, no intra-glyph
            // wipe). Syllable ends resolve exactly as the 简约
            // column's `syllables(for:nextLineTime:)`. Unsynced
            // lyrics pass no syllables and stay dim, as before.
            // No 2-line cap any more: the karaoke typesetting
            // has none (the 简约 column neither), and both
            // skins clip this stack at the foot, current line
            // first.
            AlohaLyricMainText(
                text: store.displayText(line.text.isEmpty ? "♪" : line.text),
                syllables: synced ? line.words.enumerated().map { offset, word in
                    let end = word.endTime
                        ?? (offset + 1 < line.words.count
                            ? line.words[offset + 1].time
                            : line.endTime ?? nextLineTime ?? word.time)
                    return AlohaLyricSyllable(
                        text: store.displayText(word.text),
                        startTime: word.time,
                        endTime: max(end, word.time))
                } : [],
                isActive: now,
                size: (now ? currentSize : size) * look.scale,
                weight: now ? .semibold : .regular,
                lit: lit, dim: dim,
                lyricTime: player.currentTime + store.timeOffset,
                playing: player.isPlaying,
                revision: 0)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if now, showLyricsTranslation, let translation = line.translation, !translation.isEmpty {
                Text(translation)
                    .font(look.font(size: size * 0.9 * look.scale, weight: .regular))
                    .foregroundStyle(dim)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(.rect)
        .onTapGesture {
            if synced { player.seek(to: line.time - store.timeOffset) }
        }
    }
}

struct GlassSkinView: View {
    let player: PlayerViewModel
    /// Opens 收藏到歌单 from the heart (Jack 2026-12-30).
    var onCollect: (() -> Void)? = nil
    /// Yingxia's `moreMenu`, passed in from the parent (1.0.34): the same full menu every skin gets.
    /// (1.0.45) The concrete `NowPlayingMoreMenu` again — Yingxia's plain SwiftUI `Menu`. The 1.0.44
    /// UIKit replacement is gone: the player is `@Observable` now, so the parent body that builds
    /// this menu does not re-run on playback ticks and the menu value is never re-created (see
    /// `NowPlayingMoreMenu` for the mechanism).
    let menu: NowPlayingMoreMenu
    @State private var showsQueue = false
    /// The cover as a bitmap, and the scene drawn from it for this screen (Yingxia `MusicGlassPhone.cover` /
    /// `drawn`, `App/MusicPlayerSkins.swift:878-884`). The scene is drawn once per cover and canvas size, off
    /// the main actor, and fades in when ready.
    @State private var sceneCover: CGImage?
    @State private var drawnScene: CGImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.duoCorner) private var duoCorner
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The ink for the clear glass, read from the scene under the slab (Yingxia `LiquidGlassLook`); the last ink
    /// opened in, so the next song starts in it rather than flipping once the scene is read.
    @State private var glassLook = LiquidGlassLook.unread(dark: false, lastInk: nil)
    @AppStorage(LiquidGlass.lastInkKey) private var lastInk = ""
    /// A tap's water ripples on the slab, and where the lyrics start in the dark panel (the dots fade out above them).
    @State private var ripples: [(point: CGPoint, start: Date)] = []
    /// The "…" menu's frame in card coordinates, so a tap on
    /// it does not also ripple the slab (Jack 2026-12-25:
    /// the menu still lagged — the tap that opens it landed
    /// on the slab's simultaneous gesture, and the ripple's
    /// 1.4s clock plus the card re-render ran under the
    /// menu's own opening morph).
    @State private var menuFrame: CGRect = .zero
    @State private var lyricsTop = CGFloat.infinity
    /// The system volume, read and set through a hidden volume
    /// view (Yingxia `MusicGlassPhone`, `App/MusicPlayerSkins.swift:900-901`
    /// at 903fe33).
    @State private var system = MusicVolumeSlider.SystemSlider()
    @State private var level = Double(AVAudioSession.sharedInstance().outputVolume)

    /// What the scene draw is keyed on (Yingxia `SceneKey`, `App/MusicPlayerSkins.swift:998`): a new cover or a
    /// new canvas size (rotate / fold) redraws the scene.
    private struct GlassSceneKey: Hashable {
        let cover: ObjectIdentifier?
        let canvas: CGSize
    }

    /// What the ink read is keyed on (Yingxia `ReadKey`, `App/MusicPlayerSkins.swift:1003-1008`:
    /// cover, canvas, scheme, tint).
    private struct GlassReadKey: Hashable {
        let cover: ObjectIdentifier?
        let canvas: CGSize
        let dark: Bool
        let tint: Double
    }

    /// The cover as a bitmap for the scene draw: downscaled to 1200 on its long side, the poster side
    /// (`MusicArtwork.side`, `App/MusicMiniPlayer.swift:36-38`), so the draw stays cheap. Same shape as
    /// `TurntableStageDirector.coverImage` (private to that file, so a local copy here).
    private static func coverImage(url: URL) async -> CGImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data), let cg = image.cgImage else { return nil }
        return downscaled(cg, to: 1200)
    }

    private static func downscaled(_ image: CGImage, to pixels: Int) -> CGImage? {
        let scale = CGFloat(pixels) / CGFloat(max(image.width, image.height))
        guard scale < 1 else { return image }
        let width = max(1, Int(CGFloat(image.width) * scale)), height = max(1, Int(CGFloat(image.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// Yingxia's `MusicGlassPhone.card(in:insets:)` (GPL-3.0),
    /// verbatim: width min(560, canvas - 24); bottom =
    /// canvas.height - max(bottom inset, 12) - 2; height =
    /// min(620, max(420, canvas.height - top inset - 230)).
    /// NO available-space cap: 1.0.25 added one because the
    /// canvas it used was the safe-area size (outer landscape
    /// 678x432: only 396 available, so the 420 floor cut the
    /// song pane off). Yingxia's canvas is the FULL window —
    /// the inner GeometryReader ignores the safe area — so
    /// the 420 floor always fits (outer landscape 678x466:
    /// height 420, y 10..430).
    private static func card(in canvas: CGSize, insets: EdgeInsets) -> CGRect {
        let width = min(560, canvas.width - 24)
        let bottom = canvas.height - max(insets.bottom, 12) - 2
        let height = min(620, max(420, canvas.height - insets.top - 230))
        return CGRect(x: ((canvas.width - width) / 2).rounded(), y: (bottom - height).rounded(), width: width, height: height)
    }

    var body: some View {
        // Yingxia's `MusicGlassPhone.body`, verbatim in
        // structure: an OUTER GeometryReader reads the safe
        // area, an INNER one reads the canvas and ignores the
        // safe area — the canvas is the full window, and the
        // card is laid out on it. 1.0.25 used a single reader
        // on the safe-area size plus a root-passed container
        // and a height cap; the card's horizontal extent came
        // out wrong in portrait (visible 0–204pt instead of
        // 54–614) while its height/y matched exactly. The
        // lens stays Aloha's `glassSurface` (Yingxia's Metal
        // `liquidGlass` is not ported); the ink sampler and
        // the look ARE ported (`LiquidGlass.swift`), and a tap
        // on the slab ripples it like water (the rings are
        // drawn; the bend itself lives in the shader).
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            GeometryReader { proxy in
                let canvas = proxy.size
                let card = Self.card(in: canvas, insets: insets)
                ZStack(alignment: .topLeading) {
                    scene(canvas: canvas)
                        .frame(width: canvas.width, height: canvas.height)
                    // The ripple clock drives only the rings
                    // overlay below, never the card itself
                    // (Jack 2026-12-25: tapping "…" was laggy).
                    // The tap that opens the menu also lands on
                    // the slab's simultaneous gesture, so a
                    // ripple always starts with the menu's own
                    // morph; with the TimelineView wrapped
                    // around the whole card, every animation
                    // frame for the ripple's 1.4s re-evaluated
                    // both panes and re-rendered the liquid
                    // glass surface (full-canvas scene copy,
                    // blur, grade, compositing group) under
                    // the opening menu. The card content does
                    // not depend on the ripple date, so it
                    // stays outside the clock.
                    VStack(spacing: 0) {
                        // Jack 2026-12-20: control panel and
                        // lyrics up a little — song pane
                        // 0.38 → 0.36 of the card. Landscape
                        // (wide, short card): the stacked
                        // panes left the lyrics box no height
                        // at all, so no lyric line showed;
                        // compact landscape compresses both
                        // panes (song 0.33, tighter control
                        // spacing) and shows current + next.
                        let compact = canvas.width > canvas.height && card.height < 560
                        songPane(roomy: card.height > 560, compact: compact)
                            .frame(height: card.height * (compact ? 0.33 : 0.36))
                        controlPane(compact: compact)
                    }
                    .frame(width: card.width, height: card.height)
                    // Yingxia's own surface, not the system glass
                    // (Jack 2026-12-25): `.liquidGlass(look, scene:
                    // canvas: frame: radius: tint:)` redraws the scene
                    // under the slab and fills the tint at
                    // `look.alpha(scale:)`, so the tint slider is the
                    // slab's density (Yingxia
                    // `App/MusicPlayerSkins.swift:926`,
                    // `App/LiquidGlass.swift:203-272`). The system
                    // `.glassSurface` kept its own frost at every
                    // slider value, which is why the tint read as
                    // having no effect.
                    .liquidGlass(glassLook, scene: scene(canvas: canvas), canvas: canvas, frame: card, radius: 34, tint: tintValue)
                    .overlay {
                        // Paused once nothing ripples. Only
                        // the rings re-render per frame.
                        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: ripples.isEmpty)) { timeline in
                            RippleRings(waves: liveRipples(at: timeline.date))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 34, style: .circular))
                        .allowsHitTesting(false)
                    }
                    .frame(width: card.width, height: card.height)
                    .coordinateSpace(name: "glassCard")
                    // Alongside the buttons' own taps, so they still work (Yingxia `MusicGlassPhone.body`).
                    .simultaneousGesture(SpatialTapGesture().onEnded { ripple(at: $0.location) })
                    .offset(x: card.minX, y: card.minY)
                    topBar
                        // 44pt hit frames: 2pt less padding keeps the
                        // 40pt circles where they were.
                        .padding(.horizontal, 14)
                        .padding(.top, insets.top + 4)
                }
                .frame(width: canvas.width, height: canvas.height)
                // (1.0.81) The scene draws from the cached song's
                // own cover file when it has one — Yingxia
                // `PosterLoader` (`App/GlassKit.swift:1471`).
                // `coverImage` reads with URLSession, which also
                // reads a file URL.
                .task(id: player.currentCoverURL) {
                    // A new song clears the old scene first, so the previous song's cover never lingers.
                    guard let url = player.currentCoverURL else { sceneCover = nil; return }
                    sceneCover = nil
                    guard let image = await Self.coverImage(url: url), !Task.isCancelled else { return }
                    sceneCover = image
                }
                .task(id: GlassSceneKey(cover: sceneCover.map(ObjectIdentifier.init), canvas: canvas)) {
                    guard let cover = sceneCover else { drawnScene = nil; return }
                    let scale = displayScale
                    let image = await Task.detached(priority: .userInitiated) { GlassPhoneScene.draw(cover, size: canvas, scale: scale) }.value
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.5)) { drawnScene = image }
                }
                .task(id: GlassReadKey(cover: drawnScene.map(ObjectIdentifier.init), canvas: canvas, dark: appDark, tint: tintValue)) {
                    readGlass(canvas: canvas, card: card)
                }
                .task(id: ripples.last?.start) {
                    // Stop the clock once the last ripple has faded (Yingxia `MusicGlassPhone.body`).
                    try? await Task.sleep(for: .seconds(LiquidGlass.rippleLife + 0.1))
                    let now = Date()
                    ripples.removeAll { now.timeIntervalSince($0.start) >= LiquidGlass.rippleLife }
                }
            }
            .ignoresSafeArea()
        }
        // The system's volume, read and set through a hidden
        // volume view, as the standard player's slider does
        // (Yingxia `App/MusicPlayerSkins.swift:950-952`).
        .background { MusicVolumeSlider.HiddenVolumeView(system: system).frame(width: 1, height: 1).opacity(0.01) }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume)) { level = Double($0) }
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        .sheet(isPresented: $showsQueue) {
            UpNextPanelView(player: player)
                .padding(.horizontal, 28)
                .padding(.top, 28)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(.dark)
        }
    }

    /// The scene behind the slab (Yingxia's `GlassPhoneScene`, drawn once per cover and screen size): one
    /// canvas-sized picture, or a dark gradient before the cover arrives (`App/MusicPlayerSkins.swift:1004-1016`).
    /// 1.0.72: the old live scene drew the clear cover as a square of side canvas.width with no clip, so in
    /// landscape the square, taller than the canvas, overflowed and the cover landed off its frame; the picture
    /// is exactly canvas-sized, so it cannot overflow, and the cover inside it is centred
    /// (`top.midX - drawnSize.width / 2`).
    @ViewBuilder private func scene(canvas: CGSize) -> some View {
        if let drawn = drawnScene {
            Image(decorative: drawn, scale: 1)
                .resizable()
                .frame(width: canvas.width, height: canvas.height)
        } else {
            LinearGradient(colors: [Color(white: 0.28), Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    /// The ink for the clear glass, read from the scene under the slab (Yingxia `MusicGlassPhone.read`,
    /// `App/MusicPlayerSkins.swift:1031-1038`): the app appearance picks the tokens — dark mode is always
    /// the dark tokens and light ink, light mode follows the cover — and only light mode remembers its
    /// ink. Aloha read `dark: false` unconditionally while the tint slider already followed the app
    /// appearance, so in dark mode the dark slider scaled the light tokens (Jack 2026-12-25). The
    /// surface is the whole card, as in Yingxia.
    private func readGlass(canvas: CGSize, card: CGRect) {
        let dark = appDark
        let current = LiquidGlassInk(rawValue: lastInk)
        let reading = drawnScene.flatMap { LiquidGlassSampler.read($0, canvas: canvas, surface: card) }
        let next = LiquidGlassLook.read(reading, dark: dark, current: dark ? nil : current, tint: tintValue)
        withAnimation(.smooth(duration: 0.45)) { glassLook = next }
        if !dark { lastInk = next.tokens.ink.rawValue }
    }

    private func ripple(at point: CGPoint) {
        // The skin only exists while the player is presented (Yingxia also guards `presentsPlayer`, which
        // Aloha has no flag for).
        guard !reduceMotion else { return }
        // Not on the "…" menu: its tap opens the menu, and a
        // ripple starting in the same frame is what made the
        // menu lag (Jack 2026-12-25). Everywhere else on the
        // slab still ripples, as Yingxia's does.
        guard !menuFrame.insetBy(dx: -6, dy: -6).contains(point) else { return }
        let now = Date()
        ripples = Array(ripples.filter { now.timeIntervalSince($0.start) < LiquidGlass.rippleLife }.suffix(3)) + [(point: point, start: now)]
    }

    private func liveRipples(at date: Date) -> [(point: CGPoint, age: Double)] {
        ripples.map { ($0.point, date.timeIntervalSince($0.start)) }.filter { $0.age >= 0 && $0.age < LiquidGlass.rippleLife }
    }

    /// Close on the left, AirPlay on the right, over the cover
    /// (Yingxia `MusicGlassPhone.topBar`).
    private var topBar: some View {
        HStack {
            Button { player.closeNowPlaying() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassSurface(.regular, in: Circle())
                    // Jack 2026-12-20: 44pt hit area, 40pt circle unchanged.
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.string("player.close"))
            Spacer()
            GlassRoutePicker(accent: player.themeAccent)
                .frame(width: 44, height: 44)
                .background { Color.clear.frame(width: 40, height: 40).glassSurface(.regular, in: Circle()) }
                .accessibilityLabel(L.string("nowplaying.airPlay"))
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        // Jack 2026-12-21: glass needs no Duo change on
        // the close side — the card is centred at most
        // 560pt wide (Yingxia `card(in:insets:)`), so in
        // landscape the close button already sits in the
        // margin column left of the card (Yingxia topBar
        // horizontal 16, `App/MusicPlayerSkins.swift:946`).
        // The top-leading corner inset pushed it right
        // onto the card, over the song pane's first row.
        // AirPlay keeps its top-trailing corner inset.
        .padding(.trailing, duoCorner.topTrailingInset)
    }

    /// The lens tint from settings (Yingxia `LiquidGlass` tint): per appearance —
    /// `scheme == .dark ? darkTint : lightTint` (Yingxia `App/MusicPlayerSkins.swift:915`) — from the
    /// two sliders, 0...1.5, 1 the material as designed. It scales the surface's tint fill alpha and
    /// the lens brightness (`LiquidGlassSurface`, `App/LiquidGlass.swift:203-272`): 0 clear cover,
    /// 1 as designed, 1.5 dense. `themeSettings` is tracked, so moving a slider re-renders the open
    /// player. (Jack 2026-12-23 and again 2026-12-25: the tint had no visible effect — first the
    /// forced-dark scheme hid the light slider, then the system `.glassSurface` kept its own frost
    /// whatever alpha it was handed; the surface is Yingxia's own now.)
    /// The app appearance (Yingxia reads `scheme` from the environment at the skin's root,
    /// `App/MusicPlayerSkins.swift:886,915` — the app's, not the player's forced-dark presentation).
    private var appDark: Bool {
        StudioAppearance.resolved(settings: player.themeSettings) == .dark
    }
    private var tintValue: Double {
        player.themeSettings.glassTint(dark: appDark)
    }

    /// The song pane (Yingxia `MusicGlassPhone.songPane`): the
    /// clear glass over the scene.
    private func songPane(roomy: Bool, compact: Bool = false) -> some View {
        let ink = glassLook.tokens.ink
        let next = player.upNextTracks.first
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L.string("nowplaying.playingNow"))
                    .textCase(.uppercase)
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.6)
                    .glassInk(ink, secondary: true)
                Spacer()
                // The passed-in menu (Yingxia's `moreMenu`):
                // built once by the parent, never re-created on
                // playback ticks (see `NowPlayingMoreMenu`).
                // (1.0.112) The tap area is the label's own
                // 34pt frame (see `NowPlayingMoreMenu.label`);
                // a content shape out here never widened it.
                menu.equatable()
                    .glassInk(ink)
                    .background {
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { menuFrame = proxy.frame(in: .named("glassCard")) }
                                .onChange(of: proxy.frame(in: .named("glassCard"))) { _, frame in
                                    menuFrame = frame
                                }
                        }
                    }
                    // Label hit frame is 44pt (Jack 2026-12-20);
                    // keep the row 34pt tall and the glyph put.
                    .frame(height: 34)
                    .offset(x: 5, y: -8)
            }
            Text(player.currentTrack?.title ?? "")
                .font(.system(size: compact ? 22 : 26, weight: .bold))
                .lineLimit(roomy ? 2 : 1)
                .minimumScaleFactor(0.7)
                .glassInk(ink)
            Text(player.currentTrack?.displayArtist ?? L.string("player.unknownArtist"))
                .font(.system(size: compact ? 14 : 16))
                .glassInk(ink, secondary: true)
                .lineLimit(1)
                .padding(.top, compact ? 2 : 4)
            VStack(alignment: .leading, spacing: compact ? 4 : 7) {
                if let errorKey = player.errorKey {
                    infoRow("exclamationmark.triangle", L.string(errorKey), ink: ink)
                } else if player.isResolving {
                    infoRow("antenna.radiowaves.left.and.right", L.string("nowplaying.resolving"), ink: ink)
                } else if let album = player.currentTrack?.album, !album.isEmpty, album != player.currentTrack?.title {
                    infoRow("opticaldisc", album, ink: ink)
                }
                if let quality = player.audioSourceLabel {
                    infoRow("waveform", quality, ink: ink)
                }
                if roomy, let credit = player.currentChannelCredit {
                    infoRow("info.circle", credit, ink: ink)
                }
            }
            .padding(.top, compact ? 4 : 12)
            Spacer(minLength: compact ? 2 : 8)
            Button { showsQueue = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 18)
                        .glassInk(ink, secondary: true)
                    Text(L.string("nowplaying.upNext"))
                        .font(.system(size: 14, weight: .semibold))
                        .glassInk(ink)
                    Text(next?.track.title ?? L.string("nowplaying.upNext.empty"))
                        .font(.system(size: 14))
                        .glassInk(ink, secondary: true)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .glassInk(ink, secondary: true)
                }
                .frame(height: compact ? 26 : 30)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.top, compact ? 10 : 22)
        .padding(.bottom, compact ? 4 : 12)
    }

    private func infoRow(_ symbol: String, _ text: String, ink: LiquidGlassInk) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 18)
                .glassInk(ink, secondary: true)
            Text(text)
                .font(.system(size: 14))
                .lineLimit(1)
                .glassInk(ink)
        }
    }

    /// The dark panel (Yingxia `MusicGlassPhone.controlPane`).
    private func controlPane(compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                // Jack 2026-12-20: the big red time becomes
                // Studio's time — white minutes, grey seconds
                // (`StudioTimeView`; this skin forces dark, so
                // the palette resolves white/grey). No theme
                // colour here, as Studio's clock has none.
                StudioTimeView(seconds: player.currentTime, size: compact ? 32 : 40)
                Spacer(minLength: 12)
                LyricsTranslationButton(player: player, ink: .white, frame: 38)
                LikeCurrentButton(player: player, size: 17, frame: 38,
                                  on: player.themeAccent, off: .white.opacity(0.8),
                                  onCollect: onCollect) {
                    Circle().fill(.white.opacity(0.1))
                }
            }
            SeekBar(player: player)
                .padding(.top, compact ? 2 : 4)
            transport
                .padding(.top, compact ? 4 : 8)
            // The system volume, as the side buttons set it
            // (Yingxia `MusicGlassPhone.volume`,
            // `App/MusicPlayerSkins.swift:1215-1222` at 903fe33).
            // (1.0.115) This was Aloha's custom `VolumeBar`
            // (40pt tall) until now; Yingxia's system `Slider`
            // is ~31pt, and the ~9pt goes back to the lyrics
            // box below. The shared `VolumeBar` itself is
            // unchanged — the standard skin still uses it.
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                Slider(value: Binding(get: { level }, set: { level = $0; system.set($0) }), in: 0...1)
                    .accessibilityLabel(L.string("player.volume"))
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.top, compact ? 6 : 10)
            // The rest of the panel: the lyrics, fading out at
            // the foot rather than cut (Yingxia
            // `App/MusicPlayerSkins.swift:1130-1140`).
            // Jack 2026-12-20: lyrics up a little and fully
            // visible — the current line sat at the card's
            // foot with its lower half cut, so its word sweep
            // (already wired in `MusicSkinLyrics`) never
            // showed. Dim is deeper (0.68 → 0.45) so sung
            // words read against unsung, and the foot fade
            // starts later (0.7 → 0.85).
            // Compact landscape: current + next only
            // (lines 2, before 0), no foot fade, so both
            // lines sit fully inside the short card.
            MusicSkinLyrics(player: player, lines: compact ? 2 : 4, before: compact ? 0 : 1,
                            size: compact ? 14 : 15, currentSize: compact ? 17 : 18,
                            lit: .white, dim: .white.opacity(0.45), empty: L.string("lyrics.none"))
                .shadow(color: .black.opacity(0.7), radius: 4)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.paneSpace)).minY } action: { lyricsTop = $0 }
                .padding(.top, compact ? 6 : 10)
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .black, location: compact ? 1 : 0.85), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
        .padding(.horizontal, 24)
        // Duo bottom corner: pane contents clear the
        // camera corner; the card itself fills.
        .padding(.leading, duoCorner.bottomLeadingInset)
        .padding(.trailing, duoCorner.bottomTrailingInset)
        .padding(.top, compact ? 8 : 14)
        .padding(.bottom, compact ? 8 : 10)
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named(Self.paneSpace))
        .background {
            // Near-black, easing in from the clear glass above, with the loading animation's dots across it in
            // the cover's colours, down to just above the lyrics (Yingxia `MusicGlassPhone.controlPane`).
            let shape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 34, bottomTrailingRadius: 34, topTrailingRadius: 0, style: .circular)
            ZStack {
                // A long ease, so over a light cover the clear glass never ends in a line.
                shape
                    .fill(Color.black.opacity(0.93))
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.5), location: 0.16), .init(color: .black, location: 0.32)], startPoint: .top, endPoint: .bottom)
                    }
                GlassDotField(playing: player.isPlaying, cover: sceneCover)
                    .opacity(0.45)
                    .mask {
                        GeometryReader { field in
                            // The field starts 60 points above the panel.
                            let height = max(1, field.size.height)
                            let gone = min(1, max(0.37, (lyricsTop + 60 - 6) / height))
                            let full = max(0.35, gone - 44 / height)
                            LinearGradient(stops: [.init(color: .clear, location: 0.12), .init(color: .black, location: 0.35),
                                                   .init(color: .black, location: full), .init(color: .clear, location: gone)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .clipShape(shape)
            }
            .padding(.top, -60)
            // Drawing only: it reaches 60 points up into the clear glass, over Up Next, and took its taps (#4969, #5055).
            .allowsHitTesting(false)
        }
    }

    private static var paneSpace: String { "glassPhonePane" }

    /// Shuffle / prev / 64pt play / next / repeat (Yingxia
    /// `MusicGlassPhone.transport`).
    private var transport: some View {
        HStack(spacing: 0) {
            roundButton("shuffle", size: 15, frame: 38, on: player.queue?.isShuffling == true, label: L.string("nowplaying.shuffle")) { player.toggleShuffle() }
                .disabled((player.queue?.tracks.count ?? 0) < 2)
            Spacer(minLength: 0)
            roundButton("backward.fill", size: 24, frame: 50, label: L.string("player.previous")) { player.previousTrack() }
            Spacer(minLength: 0)
            playButton
            Spacer(minLength: 0)
            roundButton("forward.fill", size: 24, frame: 50, label: L.string("player.next")) { player.nextTrack() }
                .disabled(player.queue?.hasNext != true)
            Spacer(minLength: 0)
            roundButton(repeatIcon, size: 15, frame: 38, on: (player.queue?.repeatMode ?? .off) != .off, label: repeatLabel) { player.cycleRepeatMode() }
        }
    }

    private func roundButton(_ symbol: String, size: CGFloat, frame: CGFloat, on: Bool = false, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: frame, height: frame)
                .background(Color.white.opacity(on ? 0.16 : 0), in: Circle())
                .contentShape(Circle())
                .playPauseSymbolTransition()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The 64pt white play button (Yingxia `MusicSkinPlayButton`
    /// diameter 64, white fill, black ink: glyph diameter x 0.36
    /// bold, nudged right by diameter x 0.03 while it shows play).
    private var playButton: some View {
        Button {
            if player.errorKey != nil {
                player.retryCurrentTrack()
            } else {
                player.togglePlayPause()
            }
        } label: {
            Group {
                if player.isResolving && !player.isPlaying && player.errorKey == nil {
                    // While a channel is found and nothing plays yet: the app's breathing dots take the ink;
                    // Classic keeps a spinner (Yingxia `MusicSkinPlayButton`, `App/MusicPlayerSkins.swift:436-485`).
                    if LoadingStyle.isClassic {
                        ProgressView()
                            .tint(.black)
                    } else {
                        BreathingDots(size: 64 * 0.36, color: .black)
                    }
                } else {
                    Image(systemName: player.errorKey != nil ? "arrow.clockwise" : (player.isPlaying ? "pause.fill" : "play.fill"))
                        .font(.system(size: 64 * 0.36, weight: .bold))
                        .foregroundStyle(.black)
                        .offset(x: !player.isPlaying && player.errorKey == nil ? 64 * 0.03 : 0)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 64, height: 64)
            .background(.white, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string(player.isPlaying ? "player.pause" : "player.play"))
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

}

/// Lyrics translation toggle in the playback controls
/// (Jack 2026-12-23, replacing the auxiliary-bar button):
/// like the immersive player's annotation button, it only
/// appears when the lyrics carry a translation and writes
/// the shared `settings.showLyricsTranslation`.
struct LyricsTranslationButton: View {
    let player: PlayerViewModel
    var ink: Color = .white
    var frame: CGFloat = 38
    /// Jack 2026-12-23: vinyl places it beside shuffle/repeat,
    /// which have no plate — no background there either; studio
    /// card corner likewise, position right, no circle (same day).
    var plate: Bool = true
    @AppStorage("settings.showLyricsTranslation") private var showLyricsTranslation = true
    private var hasTranslation: Bool {
        player.lyricsStore?.lyrics?.lines.contains { line in
            guard let translation = line.translation else { return false }
            return !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } == true
    }
    var body: some View {
        if hasTranslation {
            Button { showLyricsTranslation.toggle() } label: {
                Image(systemName: "translate")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ink.opacity(showLyricsTranslation ? 1 : 0.55))
                    .frame(width: frame, height: frame)
                    .background(ink.opacity(plate && showLyricsTranslation ? 0.16 : 0), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.string("coda.player.lyricsTranslation"))
            .accessibilityValue(L.string(showLyricsTranslation ? "coda.player.shown" : "coda.player.hidden"))
            .accessibilityHint(L.string("coda.player.lyricsTranslationHint"))
            .accessibilityIdentifier("playerLyricsTranslationButton")
            .accessibilityAddTraits(showLyricsTranslation ? [.isSelected] : [])
        }
    }
}

/// Like for the song playing, in Now Playing (Yingxia `MusicLikeCurrentButton`, `App/MusicLikeCurrentButton.swift:7-41`):
/// one tap, without opening the menu. Each player style places it where its own buttons are and draws it in
/// their ink, on their plate. Rose once liked, or the style's own red. Aloha's rose is the liked-heart colour
/// (0.95, 0.38, 0.42); each placement passes its own `on`.
struct LikeCurrentButton<Plate: View>: View {
    let player: PlayerViewModel
    var size: CGFloat = 15
    var frame: CGFloat = 30
    /// Tap area when larger than the plate (Jack 2026-12-20:
    /// studio header knobs answer over 44pt, plate stays 36pt).
    var hitFrame: CGFloat? = nil
    var on: Color = Color(red: 0.95, green: 0.38, blue: 0.42)
    var off: Color = .secondary
    /// Jack 2026-12-30: the four Yingxia skins' heart
    /// opens 收藏到歌单 (the same collect sheet the
    /// immersive star opens, platform sections and
    /// local 我喜欢 inside), instead of only toggling
    /// the local like. Nil keeps the toggle.
    var onCollect: (() -> Void)? = nil
    @ViewBuilder var plate: () -> Plate

    var body: some View {
        if player.currentTrack != nil {
            let liked = player.isCurrentTrackLiked
            Button {
                if let onCollect { onCollect() }
                else { player.toggleLikeCurrentTrack() }
            } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(liked ? on : off)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: frame, height: frame)
                    .background { plate() }
                    .frame(width: hitFrame ?? frame, height: hitFrame ?? frame)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(onCollect != nil
                ? L.string("coda.playlist.title")
                : L.string(liked ? "favorites.unlike" : "favorites.like"))
        }
    }
}

extension LikeCurrentButton where Plate == EmptyView {
    init(player: PlayerViewModel, size: CGFloat = 15, frame: CGFloat = 30,
         on: Color = Color(red: 0.95, green: 0.38, blue: 0.42), off: Color = .secondary,
         onCollect: (() -> Void)? = nil) {
        self.init(player: player, size: size, frame: frame, on: on, off: off,
                  onCollect: onCollect) { EmptyView() }
    }
}

/// The system's AirPlay button, white over the cover
/// (Yingxia's `GlassRoutePicker`, `MusicPlayerSkins.swift:1262-1272`:
/// white tint, theme-accent active).
private struct GlassRoutePicker: UIViewRepresentable {
    /// The colour theme's accent (Jack 2026-12-20: Yingxia's
    /// fixed red active tint follows the theme).
    let accent: Color
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(accent)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.activeTintColor = UIColor(accent)
    }
}

/// The system's AirPlay button, white (Yingxia's
/// `TurntableRoutePicker`, `MusicTurntableSkin.swift:618-627`:
/// white tint, white active).
private struct TurntableRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

// MARK: - Studio skin (Pro)

/// Yingxia's `MusicStudioPhone` (GPL-3.0 — structure copied
/// with attribution; this plugin is AGPL-3.0): the iPhone
/// studio, design 390x812 — NOT the Mac two-column
/// `MusicStudioNowPlaying` (1020x608) this skin copied in
/// 1.0.11, which renders 612pt wide on the Duo outer screen
/// and overflows both sides (Jack 2026-12-07 21:06: all four
/// skins still enlarged). Single column: header (close,
/// title, AirPlay, Up Next, menu), the 296pt turntable, the
/// 58pt time, the lyrics waveform (178pt, 2 lyric lines),
/// transport (prev 56 / play 68 / next 56 in a capsule),
/// Shuffle / Repeat cards. Scale = min(1.15, width/390,
/// height/812), no floor, no y offset. The volume ruler is
/// gone: the phone studio has no visible volume control
/// (volume rides the turntable dial + the hidden system
/// slider, as in Yingxia). The turntable's Figma layers are
/// not in this repo, so the body, record, grooves and arm
/// are drawn with shapes at Yingxia's exact design
/// coordinates; the dot wave stands in for HeroDotGrid (no
/// audio-level tap in the plugin).

/// The Studio skin's colours (Yingxia `Studio`,
/// `App/MusicStudioSkin.swift:159-215` at 1.8.52): soft, in
/// black, greys and one red, following the appearance — the
/// same soft greys, inverted in the dark (#6331). Dynamic
/// UIColors, so every surface below follows the scheme
/// without a forced `.light`.
enum StudioPalette {
    // No fixed red (Jack 2026-12-20): Yingxia's Studio red
    // accent follows the colour theme (`player.themeAccent`)
    // at every use below — tint/menu icons, like, error,
    // switches, queue, route picker.
    static let ink: Color = adaptive(light: 0.07, dark: 0.93)
    static let grey: Color = adaptive(light: 0.55, dark: 0.62)
    static let ground: Color = adaptive(light: (0.925, 0.925, 0.94), dark: (0.09, 0.09, 0.10))
    static let cardTop: Color = adaptive(light: 0.995, dark: 0.17)
    static let cardBottom: Color = adaptive(light: 0.965, dark: 0.13)
    static let knobTop: Color = adaptive(light: 1, dark: 0.34)
    static let knobBottom: Color = adaptive(light: 0.93, dark: 0.24)
    static let surface: Color = adaptive(light: 0.975, dark: 0.18)
    static let pill: Color = adaptive(light: 0.95, dark: 0.22)
    static let pillStroke: Color = adaptive(light: 0.82, dark: 0.32)
    static let pillLabel: Color = adaptive(light: 0.4, dark: 0.68)
    static let track: Color = adaptive(light: 0.84, dark: 0.30)
    static let dots: Color = adaptive(light: 0.8, dark: 0.32)
    static let faint: Color = adaptive(light: 0.5, dark: 0.62)
    static let highlight: Color = adaptive(light: 1, dark: 0.28)
    static let playGlyph: Color = adaptive(light: 1, dark: 0.09)
    static let glow: Color = adaptive(light: (1, 1, 1), dark: (0.22, 0.22, 0.26))
    static let tint: Color = adaptive(light: (0.86, 0.86, 0.92), dark: (0.10, 0.10, 0.14))

    private static func adaptive(light: Double, dark: Double) -> Color {
        adaptive(light: (light, light, light), dark: (dark, dark, dark))
    }

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb.0), green: CGFloat(rgb.1), blue: CGFloat(rgb.2), alpha: 1)
        })
    }
}

struct StudioSkinView: View {
    let player: PlayerViewModel
    /// Opens 收藏到歌单 from the heart (Jack 2026-12-30).
    var onCollect: (() -> Void)? = nil
    /// Yingxia's `moreMenu`, passed in from the parent (1.0.34): the same full menu every skin gets.
    /// (1.0.45) The concrete `NowPlayingMoreMenu` again — Yingxia's plain SwiftUI `Menu`. The 1.0.44
    /// UIKit replacement is gone: the player is `@Observable` now, so the parent body that builds
    /// this menu does not re-run on playback ticks and the menu value is never re-created (see
    /// `NowPlayingMoreMenu` for the mechanism).
    let menu: NowPlayingMoreMenu
    @State private var showingQueue = false
    @State private var lyricsTick = 0
    @Environment(\.duoCorner) private var duoCorner
    /// The system volume, after Yingxia's `MusicStudioPhone`
    /// verbatim: a `@State` level plus the shared hidden
    /// volume view's `SystemSlider` (1.0.27; the old
    /// `VolumeBridge` ObservableObject is gone — the studio
    /// skin mounts this on every switch to the style, and the
    /// switch crashed on 1.0.26, so the mechanism is now
    /// Yingxia's proven one, not a local reconstruction; see
    /// BUILD_LOG 1.0.27 for what is and is not proven about
    /// that crash).
    @State private var system = MusicVolumeSlider.SystemSlider()
    @State private var level = Double(AVAudioSession.sharedInstance().outputVolume)

    /// Yingxia's exact design numbers (`MusicStudioPhone`).
    private static let designWidth: CGFloat = 390
    private static let designHeight: CGFloat = 812
    private static let deck: CGFloat = 296

    /// Yingxia's wide two-column design (`MusicStudioNowPlaying`,
    /// `App/MusicStudioSkin.swift:20-54`): design 1020 wide,
    /// deck 440, right column 516, columns 64 apart, bottom
    /// row 150, rows 18 apart, scaled to the window. Jack
    /// 2026-12-20: landscape/wide takes this layout; portrait
    /// keeps the phone design above unchanged.
    private static let wideDesignWidth: CGFloat = 1020
    private static let wideDeck: CGFloat = 440
    private static let wideRight: CGFloat = wideDesignWidth - wideDeck - 64
    private static let wideLower: CGFloat = 150
    private static let wideGap: CGFloat = 18
    private static var wideDesignHeight: CGFloat { wideDeck + wideGap + wideLower }

    private let ink = StudioPalette.ink
    private let studioGrey = StudioPalette.grey
    /// The theme accent in Yingxia's red slot (Jack 2026-12-20).
    private var studioAccent: Color { player.themeAccent }

    /// The system volume, through the hidden MPVolumeView
    /// (Yingxia's `MusicStudioPhone.volume`).
    private var volumeBinding: Binding<Double> {
        Binding(get: { level }, set: { level = $0; system.set($0) })
    }

    var body: some View {
        // Yingxia's `MusicStudioPhone.body`, verbatim: one
        // GeometryReader, scale = min(1.15, width/390,
        // height/812), the 390x812 design framed and scaled,
        // then framed to the reader's size. No root-passed
        // container, no ZStack, no ignoresSafeArea on the
        // skin — 1.0.25 centred the design from the root's
        // container inside a ZStack with ignoresSafeArea, and
        // portrait sat off the right edge, almost invisible.
        // The backdrop and the hidden volume view are
        // `.background`s, as in Yingxia.
        GeometryReader { proxy in
            if proxy.size.width > proxy.size.height {
                wideContent(proxy.size)
            } else {
                portraitContent(proxy.size)
            }
        }
        .foregroundStyle(ink)
        .tint(studioAccent)
        .background { StudioBackdropView() }
        .background { MusicVolumeSlider.HiddenVolumeView(system: system).frame(width: 1, height: 1).opacity(0.01) }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume)) { level = Double($0) }
        .onReceive(player.lyricsStore?.objectWillChange.eraseToAnyPublisher() ?? Empty<Void, Never>().eraseToAnyPublisher()) { _ in lyricsTick += 1 }
        // No forced light (Yingxia 1.8.52,
        // `MusicStudioSkin.swift:866-868`): Studio follows
        // the appearance, and the root no longer forces dark
        // over it (see NowPlayingView).
    }

    /// Portrait: Yingxia's phone design, unchanged on
    /// phone-width windows. Duo inner portrait is far wider
    /// than the 390 design and the 1.15 scale cap left blank
    /// sides/bottom (Jack 2026-12-23 screenshot), so wide
    /// portrait lays out in real points filling the window,
    /// same Yingxia elements/order (MusicStudioPhone body,
    /// App/MusicStudioSkin.swift:805-819): header, deck,
    /// time, waveform card, transport, mode cards.
    private func portraitContent(_ size: CGSize) -> some View {
        // Layout breakpoint, not a device test: at
        // 560pt+ the wide portrait arrangement fits;
        // which device it is does not matter here.
        if size.width >= 560 {
            return AnyView(widePortraitContent(size))
        }
        // Duo outer portrait (466x678, Jack 2026-12-23):
        // deck left, Shuffle / Repeat cards stacked on its
        // right like inner portrait, waveform taller.
        // Slab phones / iPad keep Yingxia's design below.
        // Read officially (AlohaOfficialForm.duoOuter:
        // compact width + verticalBarEdge, Prepare
        // your app for iPhone Duo), never the
        // GeometryReader: the reader's size is
        // safe-area reduced (status column / home
        // indicator) and the old scaled design showed
        // instead — Jack's 531 screenshot: big top
        // knobs, cards below, circled translation
        // button, time off the card edge (2026-12-23).
        // Pre-27.1 keeps the old window-geometry
        // fallback; the proxy fallback (hosts that
        // report no key window, so no official signal
        // exists to read) is phone-idiom guarded so
        // an iPad split-view window can never take
        // the Duo outer form.
        let window = UIApplication.shared.appWindowScene?
            .keyWindow?.bounds.size ?? .zero
        let windowOuter: Bool
        if let officialOuter = AlohaOfficialForm.duoOuter {
            windowOuter = officialOuter
        } else {
            windowOuter = UIDevice.current.userInterfaceIdiom == .phone
                && (430...500).contains(min(window.width, window.height))
                && (600...730).contains(max(window.width, window.height))
        }
        let proxyOuter = UIDevice.current.userInterfaceIdiom == .phone
            && (400...520).contains(size.width)
            && size.height > size.width
            && (0.58...0.82).contains(size.width / size.height)
        if windowOuter || proxyOuter {
            return AnyView(outerPortraitContent(size))
        }
        let scale = min(1.15, size.width / Self.designWidth, size.height / Self.designHeight)
        // Header eats the full window width, avoiding only
        // the camera corner (Jack 2026-12-23): inside the
        // scaled 390 design column it sat centred and
        // narrow on Duo outer portrait, truncating the
        // song title/artist. The rest keeps Yingxia's
        // scaled design; a 52pt spacer holds its place.
        let topInset = max(0, (size.height - Self.designHeight * scale) / 2)
        // Waveform card lengthened to match the full-width
        // header (Jack 2026-12-23): inside the scaled 390
        // design column it sat narrow with blank sides on
        // Duo outer portrait. Negative padding widens it
        // past the design column to 16pt window margins;
        // the rest of the design is unchanged.
        let waveExtra = max(0, (size.width - 32) / scale - 358)
        return AnyView(ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: 52)
                StudioTurntableView(player: player, volume: volumeBinding, side: Self.deck)
                    .padding(.top, 6)
                // Time row widened with the waveform card
                // below (Jack 2026-12-23: the time did not
                // line up with the card — the card was
                // widened to 16pt window margins while the
                // time stayed in the scaled design column).
                // Same negative padding, so the time's left
                // edge and the next-song line's right edge
                // align with the card's edges.
                // Explicit width, not negative padding: the
                // padded row kept its design-column width
                // on device while the card widened (Jack
                // 2026-12-23 screenshot), so the time sat
                // ~80pt inside the card's left edge.
                timeRow()
                    .frame(width: 358 + waveExtra)
                    .padding(.top, 12)
                StudioWaveformView(player: player)
                    .frame(height: 178)
                    .padding(.horizontal, -waveExtra / 2)
                    .padding(.top, 8)
                transport
                    .padding(.top, 14)
                modes
                    .padding(.top, 14)
            }
            .padding(.horizontal, 16)
            .frame(width: Self.designWidth, height: Self.designHeight, alignment: .top)
            .scaleEffect(scale)
            .frame(width: size.width, height: size.height)
            header(hit: 44, spacing: 2, rowHeight: max(44, 52 * scale))
                .padding(.horizontal, 16)
                .padding(.top, topInset)
                .frame(width: size.width, alignment: .top)
        })
    }

    /// Duo outer portrait (Jack 2026-12-23): real points,
    /// deck shifted left with the two mode cards stacked
    /// on its right (not below), waveform card taller
    /// with lyrics a touch larger (14/17 vs Yingxia
    /// 13/16). Header keeps original knob size.
    private func outerPortraitContent(_ size: CGSize) -> some View {
        // Cards shorter and shifted left toward the deck
        // (Jack 2026-12-24 screenshot): 158 wide flush
        // with the right edge ran under the Duo time
        // column. 140 wide starting 12pt right of the
        // deck leaves the time column clear; the deck
        // keeps its size and left edge. Still too close
        // to the time column (Jack 2026-12-24 again):
        // 126 wide starting 8pt right of the deck, so
        // the cards' right edge moves ~18pt left.
        let cardsWidth: CGFloat = 126
        let deck = min(size.width - 32 - 12 - 158,
                       size.height * 0.36)
        return VStack(spacing: 0) {
            header(hit: 44, spacing: 2)
            // Deck left edge flush with the waveform card
            // below (Jack 2026-12-23 screenshot: the row
            // was centred in the column when the deck hit
            // its height cap, so the deck sat ~16pt
            // inside the card's left edge). Full-width
            // leading row. Their switches sit above the
            // text on the left (switchAboveText), clear
            // of the Duo time column overlaying the top
            // card's right.
            HStack(alignment: .center, spacing: 8) {
                StudioTurntableView(player: player, volume: volumeBinding, side: deck)
                modesStack(switchAboveText: true)
                    .frame(width: cardsWidth)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
            timeRow(size: 50)
                .padding(.top, 8)
            StudioWaveformView(player: player, lyricSize: 14, currentLyricSize: 17,
                               lyricHeight: 84, waveMinHeight: 64)
                .frame(maxHeight: .infinity)
                .padding(.top, 8)
            transport
                .padding(.top, 12)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: size.width, height: size.height)
    }

    /// Duo inner portrait: fill width and height. Deck
    /// grows with the window, waveform takes leftover
    /// height, mode cards span full width.
    private func widePortraitContent(_ size: CGSize) -> some View {
        // Mode cards beside the deck, not below (Jack
        // 2026-12-23): the deck takes the left, Shuffle /
        // Repeat stack in a
        // column on its right; waveform and transport fill
        // the space the bottom cards used to take.
        let cardsWidth = min(280, max(220, (size.width - 56) * 0.34))
        let deck = min(size.width - 56 - 20 - cardsWidth, size.height * 0.40, 620)
        return VStack(spacing: 0) {
            // Top row fills to 16pt margins, avoiding only
            // the camera corner (Jack 2026-12-23); the rest
            // of the column keeps its 28pt margins.
            header(hit: 52, spacing: 6)
                .padding(.horizontal, -12)
            HStack(alignment: .center, spacing: 20) {
                StudioTurntableView(player: player, volume: volumeBinding, side: deck)
                modesStack()
                    .frame(width: cardsWidth)
            }
            .padding(.top, 10)
            // Same 16pt margins as the waveform card
            // below (Jack 2026-12-23: time aligned with
            // the card, not the column's 28pt margins).
            timeRow(size: 72)
                .padding(.horizontal, -12)
                .padding(.top, 16)
            // Lengthened to match the header/deck row
            // (Jack 2026-12-23): 16pt margins like the top
            // row instead of the column's 28, and a taller
            // lyric/wave area inside the leftover height.
            StudioWaveformView(player: player, lyricSize: 16, currentLyricSize: 20,
                               lyricHeight: 104, waveMinHeight: 72)
                .frame(maxHeight: .infinity)
                .padding(.horizontal, -12)
                .padding(.top, 12)
            transport
                .padding(.top, 18)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .frame(width: size.width, height: size.height)
    }

    /// Landscape/wide: Yingxia's two-column design
    /// (`App/MusicStudioSkin.swift:28-54`) — turntable beside
    /// header/time/waveform, transport beside Shuffle/Repeat,
    /// laid out at 1020x608 and scaled to the window with
    /// Yingxia's formula (no 0.6 floor: phone landscape and
    /// split-screen heights are shorter than a Mac window, and
    /// the design must still fit). The phone skin has no
    /// visible volume ruler, so the bottom-left cell holds
    /// the transport alone, centred.
    private func wideContent(_ size: CGSize) -> some View {
        // Fill the screen at real point sizes (Jack
        // 2026-12-21: landscape rendered smaller than
        // portrait, lyrics included). The old 1020x608
        // design scaled below 1 on Duo-sized windows while
        // portrait scales up to 1.15, so every fixed size
        // shrank. Lay out in actual points instead: the
        // deck and right column take all the width, the
        // waveform takes all leftover height, and lyric /
        // time sizes are at least their portrait-effective
        // size (design size x portrait scale, floor 1).
        let portraitScale = min(1.15, size.height / Self.designWidth,
                                size.width / Self.designHeight)
        let fontScale = max(1, portraitScale)
        let compact = size.height < 520
        let lower: CGFloat = compact ? 96 : 104
        let upper = max(180, size.height - 32 - 14 - lower)
        // Deck as large as the upper row allows, while
        // leaving the right column at least ~340pt.
        let deck = min(upper, size.width * 0.46,
                       max(220, size.width - 68 - 340))
        let rightWidth = max(260, size.width - 40 - 28 - deck)
        let timeSize = compact ? 58 * fontScale
            : min(96, max(58 * fontScale, size.height * 0.11))
        // Duo inner landscape (Jack 2026-12-23 screenshot):
        // the status/time column overlays the top-right
        // and covered the header's ... knob, because the
        // wide header passed cornerPad: false and took no
        // trailing avoidance. Inner read officially
        // (AlohaOfficialForm.duoInner: phone idiom +
        // regular/regular size classes, Prepare your
        // app for iPhone Duo; this content is already
        // the landscape form), so only Duo inner
        // landscape shifts: the four right knobs
        // tighten (spacing 6 -> 2) and the row ends
        // 64pt clear of the right edge, left of the
        // time column. The reported corner inset wins
        // when it is larger.
        let innerDuoLandscape = AlohaOfficialForm.duoInner
        let headerTrailingPad = innerDuoLandscape
            ? max(64, duoCorner.topTrailingInset) : 0
        return VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 28) {
                StudioTurntableView(player: player, volume: volumeBinding, side: deck)
                    .frame(width: deck, height: upper, alignment: .top)
                VStack(spacing: 0) {
                    header(hit: size.width < 760 ? 44 : 52,
                           spacing: innerDuoLandscape ? 2
                               : (size.width < 760 ? 2 : 6),
                           cornerPad: false,
                           trailingPad: headerTrailingPad)
                    timeRow(size: timeSize)
                        .padding(.top, compact ? 4 : 12)
                    StudioWaveformView(player: player,
                                       lyricSize: 13 * fontScale,
                                       currentLyricSize: 16 * fontScale,
                                       lyricHeight: compact ? 56 : 70 * fontScale,
                                       waveMinHeight: compact ? 24 : 40)
                        .frame(maxHeight: .infinity)
                        .padding(.top, compact ? 8 : 14)
                }
                // Right-rotated Duo: the top-left corner
                // inset below is added on top of this row,
                // so the right column gives it back —
                // otherwise the row is wider than the
                // window and its right edge (header knobs,
                // waveform card) runs off screen (Jack
                // 2026-12-21). The lower row keeps the
                // full right width and fills.
                .frame(width: rightWidth - duoCorner.topLeadingInset,
                       height: upper)
            }
            // Duo top-left corner: the deck row starts
            // clear of the camera; the lower row fills.
            .padding(.leading, duoCorner.topLeadingInset)
            HStack(alignment: .center, spacing: 28) {
                transport
                    .frame(width: deck, height: lower)
                modes
                    .frame(width: rightWidth, height: lower)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(width: size.width, height: size.height)
    }

    // MARK: Header

    /// Close, the song, AirPlay, Up Next and the song's menu
    /// (Yingxia's `MusicStudioPhone.header`).
    private func header(hit: CGFloat, spacing: CGFloat, cornerPad: Bool = true,
                        rowHeight: CGFloat? = nil,
                        trailingPad: CGFloat = 0) -> some View {
        // Original knob size (Jack 2026-12-23: the enlarged
        // 44pt top row was too big, back to 36pt knobs /
        // 14pt glyphs); every button still answers over
        // its whole hit frame, contentShape covering the
        // full frame, not just the icon.
        HStack(spacing: spacing) {
            knobButton(systemName: "chevron.down", hit: hit) {
                player.closeNowPlaying()
            }
            .accessibilityLabel(L.string("player.close"))
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.title ?? "")
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                Text(studioSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(studioGrey)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LikeCurrentButton(player: player, size: 14, frame: 36, hitFrame: hit, on: studioAccent, off: ink, onCollect: onCollect) {
                StudioKnobView(diameter: 36)
            }
            StudioRoutePickerView(accent: studioAccent)
                .frame(width: hit, height: hit)
                .background { StudioKnobView(diameter: 36) }
                .contentShape(Rectangle())
            knobButton(systemName: "list.bullet", hit: hit) {
                showingQueue.toggle()
            }
            .accessibilityLabel(L.string("nowplaying.upNext"))
            .popover(isPresented: $showingQueue, arrowEdge: .top) {
                StudioQueueView(player: player)
            }
            // The passed-in menu in its 36pt knob, like the
            // other knobs on this row. The tap area is the
            // label's own frame (see `NowPlayingMoreMenu.label`).
            menu.equatable()
                .frame(width: hit, height: hit)
                .background { StudioKnobView(diameter: 36) }
                .contentShape(Rectangle())
        }
        .frame(height: rowHeight ?? max(hit, 44))
        // Duo top corner (portrait header is the top row;
        // the wide header sits in the right column and
        // passes cornerPad: false).
        .padding(.leading, cornerPad ? duoCorner.topLeadingInset : 0)
        .padding(.trailing, (cornerPad ? duoCorner.topTrailingInset : 0)
                 + trailingPad)
    }

    private var studioSubtitle: String {
        var parts: [String] = []
        if let artist = player.currentTrack?.displayArtist { parts.append(artist) }
        if let album = player.currentTrack?.album { parts.append(album) }
        return parts.joined(separator: " — ")
    }

    private func knobButton(systemName: String, hit: CGFloat = 44, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 36, height: 36)
                .background { StudioKnobView(diameter: 36) }
                .frame(width: hit, height: hit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Time

    /// The time large, and what comes next beside it
    /// (Yingxia's `MusicStudioPhone.time`).
    private func timeRow(size: CGFloat = 58) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            StudioTimeView(seconds: player.currentTime, size: size)
            Spacer(minLength: 0)
            endsInLine
        }
    }

    private var endsInLine: some View {
        Group {
            if let errorKey = player.errorKey {
                Text(L.string(errorKey)).foregroundStyle(studioAccent)
            } else if player.isResolving {
                Text(L.string("nowplaying.resolving"))
            } else if player.duration > 0 {
                Text(String(format: L.string(player.upNextTracks.isEmpty ? "studio.endsIn" : "studio.nextSong"),
                            formatTime(max(0, player.duration - player.currentTime))))
            }
        }
        .font(.system(size: 13, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(studioGrey)
        .multilineTextAlignment(.trailing)
        .lineLimit(2)
    }

    // MARK: Transport

    /// Previous / play (68pt ink) / next in a white capsule
    /// (Yingxia's `MusicStudioPhone.transport`).
    private var transport: some View {
        HStack(spacing: 14) {
            StudioRoundButtonView(symbol: "backward.fill", label: L.string("player.previous"), diameter: 56) {
                player.previousTrack()
            }
            Button {
                if player.errorKey != nil {
                    player.retryCurrentTrack()
                } else {
                    player.togglePlayPause()
                }
            } label: {
                Group {
                    if player.isResolving && !player.isPlaying && player.errorKey == nil {
                        // While a channel is found and nothing plays yet: the app's breathing dots take the ink;
                        // Classic keeps a spinner (Yingxia `MusicSkinPlayButton`, `App/MusicPlayerSkins.swift:436-485`).
                        if LoadingStyle.isClassic {
                            ProgressView()
                                .tint(StudioPalette.playGlyph)
                        } else {
                            BreathingDots(size: 68 * 0.36, color: StudioPalette.playGlyph)
                        }
                    } else {
                        // Yingxia `MusicSkinPlayButton` (diameter 68
                        // here): glyph diameter x 0.36 bold, nudged
                        // right by diameter x 0.03 while it shows play.
                        Image(systemName: player.errorKey != nil ? "arrow.clockwise" : (player.isPlaying ? "pause.fill" : "play.fill"))
                            .font(.system(size: 68 * 0.36, weight: .bold))
                            .foregroundStyle(StudioPalette.playGlyph)
                            .offset(x: !player.isPlaying && player.errorKey == nil ? 68 * 0.03 : 0)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 68, height: 68)
                .background(ink, in: Circle())
            }
            .buttonStyle(.plain)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 5)
            StudioRoundButtonView(symbol: "forward.fill", label: L.string("player.next"), diameter: 56) {
                player.nextTrack()
            }
            .disabled(player.queue?.hasNext != true)
        }
        .padding(8)
        .background {
            Capsule().fill(StudioPalette.surface)
                .shadow(color: .black.opacity(0.08), radius: 14, y: 8)
                .shadow(color: StudioPalette.highlight, radius: 6, x: -3, y: -3)
        }
    }

    // MARK: Mode cards

    /// Shuffle, with the next song, and Repeat, as two small
    /// cards with theme-accent switches (Yingxia's
    /// `MusicStudioPhone.modes`).
    private var modes: some View {
        HStack(spacing: 10) { modeCards() }
        // Duo bottom corner: mode cards clear the camera.
        .padding(.leading, duoCorner.bottomLeadingInset)
        .padding(.trailing, duoCorner.bottomTrailingInset)
    }

    /// The same cards stacked, for beside the deck in wide
    /// portrait (Jack 2026-12-23).
    private func modesStack(switchAboveText: Bool = false) -> some View {
        VStack(spacing: 10) { modeCards(switchAboveText: switchAboveText) }
    }

    @ViewBuilder
    private func modeCards(switchAboveText: Bool = false) -> some View {
            modeCard(symbol: "shuffle", title: L.string("nowplaying.shuffle"), on: player.queue?.isShuffling == true,
                     detail: player.upNextTracks.first?.track.title ?? L.string("nowplaying.upNext.empty"),
                     enabled: (player.queue?.tracks.count ?? 0) > 1,
                     switchAboveText: switchAboveText) { player.toggleShuffle() }
            modeCard(symbol: repeatSymbol, title: L.string("nowplaying.menu.repeat"), on: player.queue?.repeatMode != .off,
                     detail: repeatModeText,
                     enabled: true,
                     switchAboveText: switchAboveText) { player.cycleRepeatMode() }
    }

    private var repeatSymbol: String {
        player.queue?.repeatMode == .one ? "repeat.1" : "repeat"
    }

    private var repeatModeText: String {
        switch player.queue?.repeatMode ?? .off {
        case .off: return L.string("nowplaying.repeat.off")
        case .all: return L.string("nowplaying.repeat.all")
        case .one: return L.string("nowplaying.repeat.one")
        }
    }

    /// A small card: a pill naming the mode and its theme-accent
    /// switch, then what it means now (Yingxia's
    /// `MusicStudioPhone.mode`).
    private func modeCard(symbol: String, title: String, on: Bool, detail: String, enabled: Bool,
                          switchAboveText: Bool = false, toggle: @escaping () -> Void) -> some View {
        // Duo outer portrait (Jack 2026-12-23): the switch
        // sits above the text on the left, not at the
        // card's top-right where the Duo time column
        // overlays the top card and covered it.
        VStack(alignment: .leading, spacing: 8) {
            if switchAboveText {
                StudioSwitchView(on: on, accent: studioAccent, action: toggle)
                    .disabled(!enabled)
                    .accessibilityLabel(title)
                Label(title, systemImage: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.pillLabel)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background {
                        Capsule().fill(StudioPalette.pill)
                            .overlay { Capsule().strokeBorder(StudioPalette.pillStroke, lineWidth: 0.5) }
                    }
            } else {
                HStack(spacing: 4) {
                    Label(title, systemImage: symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.pillLabel)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background {
                            Capsule().fill(StudioPalette.pill)
                                .overlay { Capsule().strokeBorder(StudioPalette.pillStroke, lineWidth: 0.5) }
                        }
                    Spacer(minLength: 0)
                    StudioSwitchView(on: on, accent: studioAccent, action: toggle)
                        .disabled(!enabled)
                        .accessibilityLabel(title)
                }
            }
            Text(detail)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { StudioCardView(radius: 18) }
    }
}

/// The system's AirPlay button, in Studio's greys
/// (Yingxia's `StudioRoutePicker`).
private struct StudioRoutePickerView: UIViewRepresentable {
    /// The colour theme's accent (Jack 2026-12-20).
    let accent: Color
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = StudioRoutePickerUIView()
        view.tintColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.8, alpha: 1) : UIColor(white: 0.3, alpha: 1) }
        view.activeTintColor = UIColor(accent)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.activeTintColor = UIColor(accent)
    }
}

/// AVRoutePickerView whose internal button fills the whole
/// frame (Jack 2026-12-23: the whole knob must answer, not
/// just the AirPlay glyph in its centre).
private final class StudioRoutePickerUIView: AVRoutePickerView {
    override func layoutSubviews() {
        super.layoutSubviews()
        for subview in subviews { subview.frame = bounds }
    }
}

/// The light ground, lit from the top left (Yingxia's
/// `StudioBackdrop`).
private struct StudioBackdropView: View {
    var body: some View {
        ZStack {
            StudioPalette.ground
            RadialGradient(colors: [StudioPalette.glow.opacity(0.85), StudioPalette.glow.opacity(0)], center: .init(x: 0.3, y: 0.15), startRadius: 0, endRadius: 900)
            RadialGradient(colors: [StudioPalette.tint.opacity(0.7), .clear], center: .init(x: 0.85, y: 0.95), startRadius: 0, endRadius: 700)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The time large, minutes in black and the seconds in grey,
/// as a clock face shows the hour and minutes (Yingxia's
/// `StudioTime`, default size 100).
private struct StudioTimeView: View {
    let seconds: Double
    var size: CGFloat = 100

    var body: some View {
        let total = Int(max(0, seconds.isFinite ? seconds : 0).rounded(.down))
        (Text("\(total / 60)").foregroundColor(StudioPalette.ink)
            + Text(String(format: ":%02d", total % 60)).foregroundColor(StudioPalette.grey))
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            .tracking(-size * 0.045)
            .lineLimit(1)
            .contentTransition(.numericText())
            .accessibilityLabel(formatTime(seconds))
    }
}

/// A raised white card (Yingxia's `StudioCard`).
private struct StudioCardView: View {
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [StudioPalette.cardTop, StudioPalette.cardBottom], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.07), radius: 16, y: 8)
            .shadow(color: StudioPalette.highlight.opacity(0.9), radius: 4, x: -2, y: -2)
    }
}

/// A raised round knob (Yingxia's `StudioKnob`).
private struct StudioKnobView: View {
    let diameter: CGFloat

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [StudioPalette.knobTop, StudioPalette.knobBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.12), radius: 6, x: 2, y: 4)
            .shadow(color: StudioPalette.highlight, radius: 4, x: -2, y: -2)
    }
}

/// A round button on a knob (Yingxia's `StudioRoundButton`,
/// without the hover state: no pointer on an iPhone).
private struct StudioRoundButtonView: View {
    let symbol: String
    let label: String
    var diameter: CGFloat = 54
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: diameter / 3, weight: .semibold))
                .foregroundStyle(StudioPalette.ink)
                .opacity(enabled ? 0.8 : 0.3)
                .frame(width: diameter, height: diameter)
                .background { StudioKnobView(diameter: diameter) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A theme-accent switch, as on an alarm (Yingxia's
/// `StudioSwitch`, red slot themed Jack 2026-12-20).
private struct StudioSwitchView: View {
    let on: Bool
    let accent: Color
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Capsule()
                .fill(on ? accent : StudioPalette.track)
                .frame(width: 44, height: 26)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(.white).padding(3).shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                }
                .opacity(enabled ? 1 : 0.4)
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Value noise in four octaves, each at twice the frequency and half the amplitude.
/// (Yingxia's `HeroNoise`, GPL-3.0, verbatim — the studio wave's
/// noise, as in `StudioWaveform.wave`.)
enum HeroNoise {
    static func fbm(_ x: Float, _ y: Float, _ z: Float) -> Float {
        var sum: Float = 0, amplitude: Float = 0.5, frequency: Float = 1
        for octave in 0..<4 {
            let shift = Float(octave) * 19.19
            sum += amplitude * value(x * frequency + shift, y * frequency - shift, z * frequency + shift)
            amplitude *= 0.5
            frequency *= 2
        }
        return sum / 0.9375
    }

    private static func value(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let fx = x.rounded(.down), fy = y.rounded(.down), fz = z.rounded(.down)
        let ix = Int32(fx), iy = Int32(fy), iz = Int32(fz)
        var tx = x - fx, ty = y - fy, tz = z - fz
        tx = tx * tx * (3 - 2 * tx); ty = ty * ty * (3 - 2 * ty); tz = tz * tz * (3 - 2 * tz)
        let a = lattice(ix, iy, iz) + (lattice(ix &+ 1, iy, iz) - lattice(ix, iy, iz)) * tx
        let b = lattice(ix, iy &+ 1, iz) + (lattice(ix &+ 1, iy &+ 1, iz) - lattice(ix, iy &+ 1, iz)) * tx
        let c = lattice(ix, iy, iz &+ 1) + (lattice(ix &+ 1, iy, iz &+ 1) - lattice(ix, iy, iz &+ 1)) * tx
        let d = lattice(ix, iy &+ 1, iz &+ 1) + (lattice(ix &+ 1, iy &+ 1, iz &+ 1) - lattice(ix, iy &+ 1, iz &+ 1)) * tx
        let near = a + (b - a) * ty, far = c + (d - c) * ty
        return near + (far - near) * tz
    }

    /// A steady random number, 0 to 1, for a lattice point.
    @inline(__always) static func lattice(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
        var h = UInt32(bitPattern: x &* 374_761_393) &+ UInt32(bitPattern: y &* 668_265_263) &+ UInt32(bitPattern: z &* 1_440_662_683)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Float(h & 0xFFFFFF) * (1 / Float(0xFFFFFF))
    }
}

/// The song as a wave of dots, lyrics over it
/// (Yingxia's `StudioWaveform` for the phone: lyric lines
/// 2, lyrics height 70, current line 16, minimum wave 40,
/// inset 14, no times row). The dots are drawn on a Canvas
/// with Yingxia's wave math (`HeroNoise.fbm` for the noise,
/// same taper/ripple/reach) instead of the Metal `heroDots`
/// shader (iOS 17+ `Shader`, not usable at the iOS 16
/// deployment target); there is no audio-level tap, so the
/// wave moves at a middling height while playing and is a
/// flat line of dots while paused — which is also what
/// Yingxia's wave does for an HLS stream, whose tap reads
/// nothing. Dots left of the playhead are ink, the rest
/// light. Drag across it to seek.
private struct StudioWaveformView: View {
    let player: PlayerViewModel
    /// Lyric sizes: portrait keeps Yingxia's 13/16 in a
    /// 70pt block; landscape passes portrait-effective
    /// sizes so lyrics never shrink when rotating
    /// (Jack 2026-12-21).
    var lyricSize: CGFloat = 13
    var currentLyricSize: CGFloat = 16
    var lyricHeight: CGFloat = 70
    var waveMinHeight: CGFloat = 40
    @State private var dragging: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The line before and the one being sung, the
            // current one taking two lines; the album when
            // there is no lyric (Yingxia `StudioWaveform`,
            // `App/MusicStudioSkin.swift:309-311` at 903fe33:
            // lines 2, before 1, size 13, current 16).
            MusicSkinLyrics(player: player, lines: 2, before: 1, size: lyricSize, currentSize: currentLyricSize,
                            lit: StudioPalette.ink, dim: StudioPalette.grey,
                            empty: player.currentTrack?.album ?? L.string("lyrics.none"))
                // Reserve the card's top-right corner for the
                // A/文 toggle (Jack 2026-12-23) so lyric text
                // never runs under it; the button itself only
                // appears when the lyrics carry a translation.
                .padding(.trailing, hasTranslation ? 44 : 0)
                .frame(height: lyricHeight, alignment: .top)
                .clipped()
            GeometryReader { proxy in
                let size = proxy.size
                let progress = player.duration > 0 ? CGFloat(min(1, max(0, (dragging ?? player.currentTime) / player.duration))) : 0
                waveCanvas(size: size, progress: progress)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard player.duration > 0 else { return }
                        dragging = player.duration * Double(min(1, max(0, value.location.x / max(1, size.width))))
                    }
                    .onEnded { _ in
                        if let dragging { player.seek(to: dragging) }
                        dragging = nil
                    })
            }
            .frame(minHeight: waveMinHeight, maxHeight: .infinity)
            .padding(.top, 2)
        }
        .padding(14)
        .background { StudioCardView(radius: 26) }
        // Lyrics translation A/文 inside the card's
        // top-right corner (Jack 2026-12-23), replacing
        // the third mode card; same shared toggle, only
        // when the lyrics carry a translation.
        .overlay(alignment: .topTrailing) {
            LyricsTranslationButton(player: player, ink: StudioPalette.ink, frame: 36, plate: false)
                .padding(.top, 8)
                .padding(.trailing, 8)
        }
    }

    private var hasTranslation: Bool {
        player.lyricsStore?.lyrics?.lines.contains { line in
            guard let translation = line.translation else { return false }
            return !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } == true
    }

    /// Dots in a band about the middle row, shaped by a
    /// taper, a travelling ripple and a slow drift (Yingxia's
    /// `wave`, without HeroNoise).
    private func waveCanvas(size: CGSize, progress: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !player.isPlaying)) { context in
            let time = Float(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
            let loud: Float = player.isPlaying ? 0.55 : 0
            Canvas { ctx, canvasSize in
                let pitch: CGFloat = 8
                let cols = max(1, Int(canvasSize.width / pitch))
                let rows = max(1, Int(canvasSize.height / pitch))
                let middle = Float(rows - 1) / 2
                for col in 0..<cols {
                    let x = cols > 1 ? Float(col) / Float(cols - 1) : 0.5
                    let taper = powf(sinf(.pi * x), 0.6)
                    let noise = HeroNoise.fbm(x * 4, time * 0.6, 0.5)
                    let ripple = 0.5 + 0.5 * sinf(x * 18 - time * 4)
                    let reach = max(0.5, loud * taper * (0.2 + 0.6 * noise + 0.5 * ripple) * (middle + 0.5) * 1.45)
                    for row in 0..<rows {
                        let off = abs(Float(row) - middle)
                        let inside = min(1, max(0, reach - off + 0.5))
                        guard inside > 0 else { continue }
                        let cx = CGFloat(col) * pitch + pitch / 2
                        let cy = CGFloat(row) * pitch + pitch / 2
                        let dot = 2.8 * CGFloat(inside)
                        let played = CGFloat(col) / CGFloat(max(1, cols - 1)) < progress
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: cx - dot / 2, y: cy - dot / 2, width: dot, height: dot)),
                            with: .color((played ? StudioPalette.ink : StudioPalette.dots)
                                .opacity(0.6 + 0.4 * Double(inside))))
                    }
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }
}

/// Yingxia's queue popover presentation: a near-white ground
/// and stay-a-popover on the iPhone (instead of adapting to a
/// sheet). Both modifiers are iOS 16.4+, so they apply only
/// where the OS has them; below that the popover keeps its
/// default presentation.
private extension View {
    @ViewBuilder func studioQueuePresentation() -> some View {
        if #available(iOS 16.4, *) {
            self
                .presentationBackground(StudioPalette.surface)
                .presentationCompactAdaptation(.popover)
        } else {
            self
        }
    }
}

/// Up Next in the Studio player's light look: the whole
/// queue, the song playing in the theme accent and the ones played
/// greyed, scrolled to the song playing. Tap a song to play
/// it (Yingxia's `StudioQueue`, 360x460).
private struct StudioQueueView: View {
    let player: PlayerViewModel

    var body: some View {
        let tracks = player.queue?.tracks ?? []
        let current = player.queue?.currentIndex ?? 0
        let left = max(0, tracks.count - current - 1)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L.string("nowplaying.upNext")).font(.system(size: 15, weight: .semibold))
                if left > 0 {
                    Text("\(left)").font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(StudioPalette.grey)
                }
                Spacer()
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
            if tracks.isEmpty {
                Text(L.string("nowplaying.upNext.empty")).font(.system(size: 13)).foregroundStyle(StudioPalette.grey)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                                queueRow(track, index: index, current: current).id(index)
                            }
                        }
                        .padding(.horizontal, 8).padding(.bottom, 10)
                    }
                    .onAppear { proxy.scrollTo(current, anchor: .top) }
                }
            }
        }
        .frame(width: 360, height: 460)
        .foregroundStyle(StudioPalette.ink)
        .studioQueuePresentation()
    }

    private func queueRow(_ track: PlaylistTrack, index: Int, current: Int) -> some View {
        let now = index == current
        return Button { player.playTrack(at: index) } label: {
            HStack(spacing: 12) {
                Group {
                    if now {
                        Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                            .foregroundStyle(player.themeAccent)
                    } else {
                        Text("\(index + 1)").monospacedDigit().foregroundStyle(StudioPalette.grey)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 14, weight: now ? .semibold : .regular))
                        .foregroundStyle(now ? player.themeAccent : StudioPalette.ink)
                        .lineLimit(1)
                    Text(track.displayArtist ?? L.string("player.unknownArtist"))
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.grey)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let duration = track.durationSeconds {
                    Text(formatTime(duration)).font(.system(size: 12)).monospacedDigit().foregroundStyle(StudioPalette.grey)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 48)
            .opacity(index < current ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The turntable, as the Figma community "Vinyl player
/// component" draws it (Yingxia's `StudioTurntable`, GPL-3.0):
/// a white square body, the song's cover as the record turning
/// once every 12 s while playing, a white tonearm swinging
/// about its base from the outer groove to the inner one
/// through the song, and a volume knob at the lower left. Drag
/// across it to move through the song.
///
/// The Figma layers (VinylBase / VinylArm / VinylOverlay /
/// VinylSpindle / VinylNoise) are Yingxia's rendered PNGs,
/// bundled as loose Resources in 1.0.27 and drawn by
/// `layer()` at Yingxia's exact design coordinates; the arm's
/// swing uses Yingxia's exact triangle (pivot / centre /
/// needle) via `turn(reaching:)`.
private struct StudioTurntableView: View {
    let player: PlayerViewModel
    @Binding var volume: Double
    let side: CGFloat
    @State private var dragging: Double?

    /// The design's units: the body, the box every rendered
    /// layer fills (the body and its shadows), the record's
    /// centre and radius, the arm's pivot and needle where the
    /// design draws it, and the knob's centre.
    /// (Yingxia's `StudioTurntable`, verbatim — including the
    /// Figma layers, which are now bundled PNGs, not shapes:
    /// see `layer()`.)
    private static let body = CGRect(x: 282.829, y: 307.869, width: 563.263, height: 563.263)
    private static let canvas = CGRect(x: 278.376, y: 301.19, width: 574.394, height: 578.847)
    private static let centre = CGPoint(x: 564.461, y: 589.5)
    private static let radius: CGFloat = 147.483
    private static let pivot = CGPoint(x: 761.145, y: 393.65)
    private static let needle = CGPoint(x: 597.536, y: 658.028)
    private static let noise = CGRect(x: 411.281, y: 425.704, width: 306.832, height: 306.832)
    private static let knobPoint = CGPoint(x: 374.607, y: 793.102)
    /// The needle's way across the record (from its centre):
    /// the outer groove when the song starts, the inner one
    /// when it ends, and its rest off the record.
    private static let outer: CGFloat = 138, inner: CGFloat = 48, rest: CGFloat = 180
    /// Degrees a second the record turns.
    private static let spin = 30.0

    private var scale: CGFloat { side / Self.body.width }
    /// A point of the design in this view.
    private func place(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - Self.body.minX) * scale, y: (point.y - Self.body.minY) * scale)
    }

    /// Each layer's picture is cropped to what it draws (Design/vinyl/fit.py): its box, in shares of the canvas. Full-canvas
    /// layers held ~12 MB each while shown, mostly clear pixels (the spindle was 0.2% of its canvas).
    private static let layers: [String: CGRect] = [
        "VinylBase": CGRect(x: 0, y: 0, width: 1, height: 1),
        "VinylArm": CGRect(x: 0.49419, y: 0.10996, width: 0.40244, height: 0.58780),
        "VinylOverlay": CGRect(x: 0.23810, y: 0.24122, width: 0.52033, height: 0.51583),
        "VinylSpindle": CGRect(x: 0.47271, y: 0.47265, width: 0.05110, height: 0.05066),
    ]

    /// One of the rendered layers, in a frame the size of the design's canvas. The arm's is placed by its caller, after it turns.
    /// (Yingxia's `layer`, verbatim except the image lookup:
    /// Yingxia's `Image(name)` reads the app bundle, but this
    /// plugin is a framework, so the PNG is looked up in
    /// `AlohaPluginEntry`'s bundle — see `vinylImage`.)
    @ViewBuilder private func layer(_ name: String, placed: Bool = true) -> some View {
        let box = Self.layers[name] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let width = Self.canvas.width * scale, height = Self.canvas.height * scale
        let image = vinylImage(name).resizable().interpolation(.high)
            .frame(width: width * box.width, height: height * box.height)
            .offset(x: width * box.minX, y: height * box.minY)
            .frame(width: width, height: height, alignment: .topLeading)
        if placed {
            image.offset(x: (Self.canvas.minX - Self.body.minX) * scale, y: (Self.canvas.minY - Self.body.minY) * scale)
        } else {
            image
        }
    }

    /// A Figma layer picture from this framework's bundle (the
    /// layers are loose Resources in `AlohaPlugin.framework`,
    /// added in 1.0.27). Slim: VinylBase/VinylArm ship as HEIC
    /// (q95, ~360 KB smaller); VinylNoise stays PNG (noise HEIC
    /// was 5x larger). `UIImage(named:)` does not find loose
    /// HEIC files, so load by path, HEIC first. A missing asset
    /// falls back to the plain `Image(name)` (main bundle),
    /// which draws nothing instead of crashing.
    /// Decoded layer pictures, cached: the turntable body
    /// re-runs on every 0.5 s tick (arm angle), and decoding
    /// the 1060px HEIC/PNG layers from disk each time was
    /// the studio skin's heat/lag (Jack 2026-12-21).
    @MainActor private static var vinylCache: [String: UIImage] = [:]

    @MainActor private func vinylImage(_ name: String) -> Image {
        if let cached = Self.vinylCache[name] { return Image(uiImage: cached) }
        #if ALOHA_APP
        let bundle = Bundle.main
        #else
        let bundle = Bundle(for: AlohaPluginEntry.self)
        #endif
        for ext in ["heic", "png"] {
            if let path = bundle.path(forResource: name, ofType: ext),
               let uiImage = UIImage(contentsOfFile: path) {
                Self.vinylCache[name] = uiImage
                return Image(uiImage: uiImage)
            }
        }
        if let uiImage = UIImage(named: name, in: bundle, compatibleWith: nil) {
            Self.vinylCache[name] = uiImage
            return Image(uiImage: uiImage)
        }
        return Image(name)
    }

    private static func reach(for fraction: Double) -> CGFloat {
        outer - (outer - inner) * CGFloat(min(1, max(0, fraction)))
    }

    // The needle swings on a circle about the pivot. Against the line from the pivot to the record's centre, the angle that
    // puts it `reach` from that centre follows from the triangle pivot, centre, needle.
    private static var arm: CGFloat { hypot(needle.x - pivot.x, needle.y - pivot.y) }
    private static var span: CGFloat { hypot(centre.x - pivot.x, centre.y - pivot.y) }
    private static var toCentre: Double { atan2(Double(centre.y - pivot.y), Double(centre.x - pivot.x)) }
    private static var drawn: Double { atan2(Double(needle.y - pivot.y), Double(needle.x - pivot.x)) }

    /// The arm's turn from where the design draws it that puts the needle `reach` from the record's centre.
    private static func turn(reaching reach: CGFloat) -> Double {
        let cosine = (arm * arm + span * span - reach * reach) / (2 * arm * span)
        return (toCentre - acos(Double(min(1, max(-1, cosine))))) - drawn
    }

    /// Where in the song the needle would land with the arm
    /// turned toward `point` (in this view).
    private func songFraction(at point: CGPoint) -> Double {
        let design = CGPoint(x: point.x / scale + Self.body.minX, y: point.y / scale + Self.body.minY)
        let off = Self.toCentre - atan2(Double(design.y - Self.pivot.y), Double(design.x - Self.pivot.x))
        let reach = sqrt(max(0, Double(Self.arm * Self.arm + Self.span * Self.span) - 2 * Double(Self.arm * Self.span) * cos(off)))
        return min(1, max(0, (Double(Self.outer) - reach) / Double(Self.outer - Self.inner)))
    }

    var body: some View {
        let total = player.duration
        let fraction = dragging ?? (total > 0 ? player.currentTime / total : 0)
        let down = dragging != nil || player.isPlaying || (player.isResolving && player.currentTrack != nil)
        let turn = Self.turn(reaching: down ? Self.reach(for: fraction) : Self.rest)
        let diameter = Self.radius * 2 * scale
        ZStack(alignment: .topLeading) {
            layer("VinylBase")
            // Every clock in the player stops once it closes, or the closing slide never finishes (see MusicGlassNowPlaying).
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying)) { _ in
                let seconds = player.player.currentTime().seconds
                recordArtwork(diameter: diameter)
                    .rotationEffect(.degrees((seconds.isFinite ? seconds : 0) * Self.spin))
            }
            .frame(width: diameter, height: diameter)
            .offset(x: place(Self.centre).x - diameter / 2, y: place(Self.centre).y - diameter / 2)
            // The grain, over the cover.
            vinylImage("VinylNoise").resizable()
                .frame(width: Self.noise.width * scale, height: Self.noise.height * scale)
                .offset(x: (Self.noise.minX - Self.centre.x + Self.radius) * scale, y: (Self.noise.minY - Self.centre.y + Self.radius) * scale)
                .frame(width: diameter, height: diameter, alignment: .topLeading)
                .clipShape(Circle())
                .opacity(0.35)
                .blendMode(.plusDarker)
                .offset(x: place(Self.centre).x - diameter / 2, y: place(Self.centre).y - diameter / 2)
            layer("VinylOverlay").blendMode(.multiply)
            layer("VinylSpindle")
            layer("VinylArm", placed: false)
                .rotationEffect(.radians(turn), anchor: UnitPoint(x: (Self.pivot.x - Self.canvas.minX) / Self.canvas.width,
                                                                  y: (Self.pivot.y - Self.canvas.minY) / Self.canvas.height))
                .offset(x: (Self.canvas.minX - Self.body.minX) * scale, y: (Self.canvas.minY - Self.body.minY) * scale)
            volumeKnob()
            // Where the needle is, in the song, while dragging.
            if let dragging {
                Text(formatTime(dragging * total))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(StudioPalette.faint)
                    .position(x: side * 0.86, y: side * 0.9)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .compositingGroup()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { value in dragging = songFraction(at: value.location) }
            .onEnded { value in
                if total > 0 { player.seek(to: songFraction(at: value.location) * total) }
                dragging = nil
            })
        .animation(dragging == nil ? .spring(response: 0.8, dampingFraction: 0.86) : nil, value: turn)
        .accessibilityElement()
        .accessibilityLabel(L.string("studio.dragToSeek"))
        .accessibilityValue(formatTime(fraction * total))
    }

    /// The cover as the record; a dark disc when there is
    /// none.
    private func recordArtwork(diameter: CGFloat) -> some View {
        Group {
            // (1.0.81) A cached song's own cover file first —
            // Yingxia `PosterLoader`
            // (`App/GlassKit.swift:1471`).
            if let cover = player.currentTrack?.coverURL {
                SavedCoverImage(remote: cover, local: player.currentLocalCoverURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color(red: 0.1, green: 0.1, blue: 0.1)
                }
            } else {
                Color(red: 0.1, green: 0.1, blue: 0.1)
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
    }

    /// The knob is the volume: its ticks light up to it, a
    /// mark on the cap points at it, and turning it (drag
    /// around it) sets it. (Yingxia's `volumeKnob`, verbatim:
    /// the cap itself is the VinylBase layer, so there is no
    /// reconstructed cap circle here — 1.0.26 drew one because
    /// the layer was missing.)
    private func volumeKnob() -> some View {
        let middle = place(Self.knobPoint)
        let level = min(1, max(0, volume))
        let hit = 52 * scale
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for index in 0...6 {
                    let degrees = Double(index) * 15
                    let lit = index == 0 || degrees <= level * 90 + 0.5
                    // As the design colours them: the last red,
                    // the rest grey, and black for those the
                    // volume reaches.
                    let color = index == 6 ? Color(red: 0.92, green: 0.36, blue: 0.36) : lit ? Color.black : Color(red: 0.67, green: 0.67, blue: 0.66)
                    let tick = CGRect(x: -1.113 * scale, y: -46.72 * scale, width: 2.226 * scale, height: 6.679 * scale)
                    let turn = CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: degrees * .pi / 180)
                    context.fill(Path(tick).applying(turn), with: .color(color.opacity(index == 6 && !lit ? 0.55 : 1)))
                }
                // The mark on the cap.
                let markAngle = level * .pi / 2
                let mark = CGPoint(x: middle.x + 12 * scale * CGFloat(sin(markAngle)), y: middle.y - 12 * scale * CGFloat(cos(markAngle)))
                let dot = 3.4 * scale
                context.fill(Path(ellipseIn: CGRect(x: mark.x - dot / 2, y: mark.y - dot / 2, width: dot, height: dot)),
                             with: .color(Color(white: 0.45)))
            }
            .allowsHitTesting(false)
            Color.clear
                .frame(width: hit * 2, height: hit * 2)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let dx = value.location.x - hit, dy = value.location.y - hit
                    guard hypot(dx, dy) > 5 * scale else { return }
                    let degrees = atan2(Double(dx), Double(-dy)) * 180 / .pi
                    volume = degrees < 0 ? (degrees < -90 ? 1 : 0) : min(1, degrees / 90)
                })
                .offset(x: middle.x - hit, y: middle.y - hit)
                .accessibilityElement()
                .accessibilityLabel(L.string("player.volume"))
                .accessibilityValue("\(Int((level * 100).rounded()))%")
                .accessibilityAdjustableAction { direction in
                    volume = min(1, max(0, volume + (direction == .increment ? 0.1 : -0.1)))
                }
        }
        .frame(width: side, height: side, alignment: .topLeading)
    }
}

// MARK: - Turntable skin (free, 2D)

/// Yingxia's `MusicTurntableNowPlaying` (GPL-3.0), as close as
/// a 2D plugin gets: the chrome is Yingxia's verbatim — the
/// header (close + lyrics/records toggles + menu), the bottom
/// panel in portrait (title 21 bold, scrubber, transport
/// 26/72, route picker + repeat, gradient, NO glass) and the
/// single glass bar in landscape (68pt, radius 24, title
/// column 150, transport 17/44, scrubber, repeat, route
/// picker), the backdrop (near-black + tint radial + bottom
/// fade), the lyrics panel (left column wide, full-screen
/// scrim portrait), the records/lyrics/deck switch in the
/// header (mutually exclusive, remembered in
/// `music.turntable.panel`). The 3D stage itself is Yingxia's
/// `TurntableStage` + `GLBModel` ported verbatim (1.0.27,
/// `TurntableStage.swift`), with the `turntable.glb` model
/// bundled as a loose resource; if the model fails to load
/// one line of text says so instead of the stage (1.0.33 —
/// the view is mounted only once the stage exists; never a
/// substitute disc).
/// `wide` is the CONTAINER's aspect (`size.width >
/// size.height`) — 1.0.25 branched on the MIDDLE remainder's
/// aspect, which is wide-and-short in portrait, so portrait
/// showed the landscape layout; and the disc was sized to the
/// remainder after ~350pt of fixed chrome, so it came out
/// ~30pt in landscape.
/// What the stage follows: when any of it changes, the stage hears.
/// (Yingxia's `TurntableSync`, adapted: the player is the plugin's `PlayerViewModel`, the
/// queue ids are the director's `"offset:videoId"` ids, and the panel is the skin's
/// `music.turntable.panel` value read as browsing/lyrics.)
extension TurntableDeck {
    /// The deck's name in the Record Player menu.
    /// (Yingxia `MusicTurntableSkin.swift:639-648`.)
    var name: String {
        switch self {
        case .classic: L.string("turntable.deck.classic")
        case .walnut: L.string("turntable.deck.walnut")
        case .graphite: L.string("turntable.deck.graphite")
        }
    }
}

private struct TurntableSync: Equatable {
    let queue: [String]
    let index: Int?
    let playing: Bool
    let progress: Double
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat
    let browsing: Bool
    let lyrics: Bool
    /// The deck on the stage, once it has been built; another deck is another stage, to be told everything again.
    /// (Yingxia `TurntableSync.deck`, `MusicTurntableSkin.swift:662`.)
    let deck: TurntableDeck?

    @MainActor init(player: PlayerViewModel, size: CGSize, top: CGFloat, bottom: CGFloat, browsing: Bool, lyrics: Bool, deck: TurntableDeck?) {
        queue = player.queue?.tracks.enumerated().map { TurntableStageDirector.id($0.offset, $0.element) } ?? []
        index = player.queue?.currentIndex
        playing = player.isPlaying
        // Fine enough for the arm, coarse enough not to sync on every tick.
        let duration = player.duration
        let fraction = duration > 0 ? max(0, min(1, player.currentTime / duration)) : 0
        progress = (fraction * 400).rounded() / 400
        self.size = size
        self.top = top
        self.bottom = bottom
        self.browsing = browsing
        self.lyrics = lyrics
        self.deck = deck
    }
}

/// Tells the stage what it follows, from a view of its own
/// (Yingxia `TurntableStageSync`, `MusicTurntableSkin.swift:
/// 666-687` at 1.8.52). Read in the skin's body, the song's
/// position (ticking every half second here) made the whole
/// skin draw again on every tick: an open menu flickered,
/// and picking a deck or a style lagged (#6290, #6400). Here
/// a tick redraws only this empty view. `.onChange(of:
/// initial:)` is iOS 17 and the deployment target is iOS 16,
/// so the first sync runs in `onAppear` instead; `sync`
/// no-ops while the stage is nil, and the `deck` flip
/// re-syncs the moment a stage lands.
private struct TurntableStageSync: View {
    let player: PlayerViewModel
    @ObservedObject var director: TurntableStageDirector
    let size: CGSize
    let top: CGFloat
    let bottom: CGFloat
    let panel: String

    var body: some View {
        Color.clear
            .onChange(of: TurntableSync(player: player, size: size, top: top, bottom: bottom,
                                        browsing: panel == "records", lyrics: panel == "lyrics",
                                        deck: director.stage?.kind)) { _ in
                director.sync(player, size: size, top: top, bottom: bottom, panel: panel)
            }
            .onAppear {
                director.sync(player, size: size, top: top, bottom: bottom, panel: panel)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct TurntableSkinView: View {
    let player: PlayerViewModel
    /// Opens 收藏到歌单 from the heart (Jack 2026-12-30).
    var onCollect: (() -> Void)? = nil
    /// Yingxia's `moreMenu`, passed in from the parent (1.0.34): the same full menu every skin gets.
    /// (1.0.45) The concrete `NowPlayingMoreMenu` again — Yingxia's plain SwiftUI `Menu`. The 1.0.44
    /// UIKit replacement is gone: the player is `@Observable` now, so the parent body that builds
    /// this menu does not re-run on playback ticks and the menu value is never re-created (see
    /// `NowPlayingMoreMenu` for the mechanism).
    let menu: NowPlayingMoreMenu
    /// Yingxia's `TurntableDirector` panel state: records and
    /// lyrics are mutually exclusive, both off = deck only.
    /// Default records (Yingxia: `browsing = true`).
    @AppStorage("music.turntable.panel") private var panelState = "records"
    /// The viewer's deck pick, persisted under Yingxia's key with Yingxia's
    /// standard (walnut) until picked (`TurntableDeck.key` / `.standard`,
    /// `TurntableStage.swift:42-46`; Yingxia reads it with `@StoredSetting`,
    /// `MusicTurntableSkin.swift:250` — `@AppStorage` on the raw value is the
    /// plugin's equivalent).
    @AppStorage(TurntableDeck.key) private var deckRaw = TurntableDeck.standard.rawValue
    private var deck: TurntableDeck { TurntableDeck(rawValue: deckRaw) ?? .standard }
    private var deckBinding: Binding<TurntableDeck> {
        Binding(get: { deck }, set: { deckRaw = $0.rawValue })
    }
    /// The cover's average colour, for the backdrop tint
    /// (Yingxia: `PosterPalette.average`, animated 0.8s).
    @StateObject private var averageColor = CoverAverageColor()
    /// Yingxia's `TurntableDirector`, owned by the skin (Yingxia's `MusicTurntableNowPlaying`
    /// holds it in `@State`): the stage is built for the picked deck once the
    /// skin appears, rebuilt when the pick changes, and gone with the skin.
    /// The 3D view is mounted only once a stage exists.
    @StateObject private var director = TurntableStageDirector()
    /// The header/footer heights, measured from the chrome
    /// itself (Yingxia's `measure`): the lyrics panel's
    /// top/bottom padding.
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.duoCorner) private var duoCorner
    @State private var topInset: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    /// The pending post-rotation settle sync (see
    /// `scheduleSettleSync`).
    @State private var settleTask: Task<Void, Never>?

    /// The scene and its clocks run only while this skin is
    /// the one showing (Yingxia 1.8.52, `MusicTurntableSkin
    /// .swift:249-255`): switching skins cross-fades the old
    /// one out with the player still presented, so
    /// `nowPlayingPresented` alone left the SceneKit stage
    /// and 60 fps clocks running through the fade; a clock
    /// still running can keep a removal transition from
    /// ever finishing, leaving the hidden skin over the
    /// window eating clicks (#5847).
    private var live: Bool { player.nowPlayingPresented && player.presentedStyle == .turntable }

    /// Arms the one final sync + reframe for when a
    /// rotation's geometry stops moving (see the
    /// rotation-settle modifiers in `body`). Only while
    /// this skin is the one showing: a hidden skin's
    /// stale geometry must never overwrite the stage.
    private func scheduleSettleSync(size: CGSize, top: CGFloat, bottom: CGFloat, panel: String) {
        guard live else { return }
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.55))
            guard !Task.isCancelled, live else { return }
            director.sync(player, size: size, top: top, bottom: bottom, panel: panel)
            director.resume()
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Yingxia: `wide = size.width > size.height` on the
            // outer reader's size — the CONTAINER, never the
            // middle remainder (1.0.25's bug).
            let wide = size.width > size.height
            // Yingxia: the scene fills the screen on a phone, under the status bar, the
            // notch and the home bar: the stage, its caption and the room the controls
            // leave are all worked out on that whole screen, not the safe area.
            let insets = proxy.safeAreaInsets
            // Jack 2026-12-21: landscape ran off the right
            // edge — DuoCameraFill already gives this skin
            // the full width, so adding the horizontal
            // insets again overestimated the screen and
            // framed the deck (and caption) for a wider
            // screen than is visible. Wide: the visible
            // width IS the screen width.
            let screen = CGSize(width: wide ? size.width : size.width + insets.leading + insets.trailing,
                                height: size.height + insets.top + insets.bottom)
            // Duo inner portrait: the trailing safe area is
            // the side status column, leaving the header and
            // controls stranded left with a wide empty band
            // on the right (Jack 2026-12-21). Reclaim it for
            // the chrome: controls eat to the right edge,
            // the header moves right only part-way so it
            // stays clear of the status column.
            // Official inner read (regular/regular,
            // phone idiom); iPad portrait keeps its
            // own safe area, no reclaim.
            let duoPortrait = !wide && AlohaOfficialForm.duoInner
            let reclaim: CGFloat = duoPortrait ? insets.trailing : 0
            // Duo (Jack 2026-12-21): the stage ignored the
            // safe area and overflowed this reader, so it
            // framed the deck for a bigger viewport than
            // the visible one — portrait slid down into
            // the panel, landscape shrank to a corner.
            // On Duo the stage is exactly the reader, and
            // the sync/caption/measure all speak reader
            // points; ordinary phones keep Yingxia's
            // full-screen stage.
            // Judge Duo officially (AlohaOfficialForm:
            // size classes + verticalBarEdge, Prepare
            // your app for iPhone Duo), never the
            // reader: the reader loses the vertical safe
            // area and `duo` flipped off on rotation —
            // stage, sync and caption jumped between
            // reader points and full-screen points, the
            // deck shrank in landscape and slid down back
            // in portrait (Jack 2026-12-21). The official
            // reads are the same either way round.
            // Pre-27.1 keeps the old whole-screen
            // geometry fallback, behaviour unchanged.
            let duo = AlohaOfficialForm.duo
                ?? (UIDevice.current.userInterfaceIdiom == .phone
                    && ((430...500).contains(min(screen.width, screen.height))
                        && (600...730).contains(max(screen.width, screen.height))
                        || min(screen.width, screen.height) > 520
                        && max(screen.width, screen.height) > 680))
            let captionInsets = wide
                ? EdgeInsets(top: insets.top, leading: 0, bottom: insets.bottom, trailing: 0)
                : insets
            // Alignment topLeading + backdrop as background
            // (Yingxia MusicTurntableSkin.swift:269,293):
            // backdrop in the stack ignored the safe area,
            // grew the stack past the reader and centred
            // the stage in that bigger box — landscape
            // deck shrank/misplaced (Jack 2026-12-21).
            ZStack(alignment: .topLeading) {
                // Yingxia's 3D stage, full-screen under the
                // chrome (1.0.27): its aspect/height come from
                // its own bounds and the deck framing assumes
                // full-screen bounds, so it must NOT sit in
                // the middle VStack remainder. Mounted only once
                // built (1.0.33): while it loads nothing takes
                // its place; if the model can't be read, one
                // line of text says so — never a substitute
                // disc, never a crash.
                if let stage = director.stage {
                    TurntableStageView(director: director, stage: stage, active: live, pace: director.pace,
                                       browsing: director.browsing,
                                       recordsPerPoint: 1.0 / Double(max(40, size.height * (wide ? 0.11 : 0.08))),
                                       scroll: { director.scroll(by: $0) },
                                       endScroll: { director.endScroll(velocity: $0) },
                                       tap: { director.tap($0, player: player) })
                        .frame(width: duo ? size.width : nil,
                               height: duo ? size.height : nil)
                        .ignoresSafeArea(edges: duo ? [] : .all)
                } else if director.failed {
                    Text(L.string("turntable.load.failed"))
                        .foregroundStyle(.secondary)
                }
                if panelState == "records" {
                    caption(screen: duo ? size : screen, insets: duo ? EdgeInsets() : captionInsets, wide: wide)
                }
                if panelState == "lyrics" && !wide {
                    lyricsOverlay(top: topInset, bottom: bottomInset)
                }
                if panelState == "lyrics" && wide {
                    lyricsView
                        .frame(width: min(560, size.width * 0.4))
                        .padding(.leading, max(28, size.width * 0.05))
                        .padding(.top, topInset)
                        .padding(.bottom, bottomInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                VStack(spacing: 0) {
                    phoneHeader(wide: wide, duoPortrait: duoPortrait, reclaim: reclaim)
                        .measure($topInset, extra: 0, includesSafeArea: !duo)
                    Spacer(minLength: 0)
                    if wide {
                        phoneBar
                            // Footprint is size-40 INCLUDING
                            // the corner padding inside
                            // phoneBar (20pt clear of each
                            // screen edge — size-24 left it
                            // hugging the edges, Jack
                            // 2026-12-21). Subtracting the
                            // insets here as well double-
                            // counted them: glass came out
                            // 2x inset narrower than the
                            // content's minimum width and
                            // the bar overflowed off screen
                            // (Jack 2026-12-21).
                            .frame(width: max(0, size.width - 40))
                            .padding(.bottom, 6)
                            .measure($bottomInset, extra: 6, includesSafeArea: !duo)
                    } else {
                        phonePanel(duoPortrait: duoPortrait)
                            .measure($bottomInset, extra: 0, includesSafeArea: !duo)
                    }
                }
                // Explicit chrome width (Jack 2026-12-21):
                // landscape never wider than the visible
                // width, so header/bar cannot run off the
                // right; Duo portrait extends by the
                // reclaimed side column, offset so the left
                // edge stays put and only the right eats in.
                .frame(width: size.width + reclaim, height: size.height)
                .offset(x: reclaim / 2)
            }
            // Pin the stack to the reader's size (Jack
            // 2026-12-21, landscape still ran off the
            // right): the stage and backdrop ignore the
            // safe area and are wider than this reader
            // (DuoCameraFill pads the camera side), so
            // an unpinned ZStack grew to the stage and
            // centred itself in the reader, shifting
            // the chrome right by half the difference.
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            // Yingxia's `TurntableSync`: the stage hears only
            // when what it follows changes — never from the
            // representable's own update path (1.0.33), and
            // from a view of its own (Yingxia 1.8.52,
            // `MusicTurntableSkin.swift:286-289,666-687`): read
            // in this body, the song's position made the whole
            // skin draw again on every tick, its top buttons
            // and the Record Player menu with it.
            .background { backdrop }
            .background {
                // Chrome room must never lag a rotation:
                // wide heights are fixed (header 44+2, bar
                // 68+6) and portrait floors at the panel's
                // own height (title row 46 + seek 40 +
                // transport 72 + bottom row 36 + spacing
                // 42 + padding 30 = 266; header 44 + top
                // pad). Measured state still holding the
                // other orientation's chrome (bar 74 back
                // in portrait) framed the deck/shelf down
                // into the panel (Jack 2026-12-21); the
                // measured value takes over once it lands.
                // No resume() on `wide` here: it fired
                // before this sync, snapping the camera to
                // the OLD orientation's framing and leaving
                // a glide that a paused stage never
                // finished. The director resumes inside
                // sync, after the new inputs land.
                TurntableStageSync(player: player, director: director, size: duo ? size : screen,
                                   top: wide ? 46 : max(topInset, duoPortrait ? 62 : 50),
                                   bottom: wide ? 74 : max(bottomInset, 266), panel: panelState)
            }
            // Jack 2026-12-23: records toggle stopped
            // hiding/showing the shelf and cover swipes
            // orbited the deck — panel change must reach
            // the stage directly, not only via the sync
            // view's onChange in the background.
            .onChange(of: panelState) { _, panel in
                director.sync(player, size: duo ? size : screen,
                              top: wide ? 46 : max(topInset, duoPortrait ? 62 : 50),
                              bottom: wide ? 74 : max(bottomInset, 266), panel: panel)
                director.resume()
            }
            // Foreground return (Jack 2026-12-21: opening
            // another app and coming back displaced the
            // portrait deck down and shrank the landscape
            // one, most times): the sync above only fires
            // when its value CHANGES, and a size that went
            // away and came back while backgrounded nets
            // to no change, so the stage could keep inputs
            // framed for the other shape. Force a sync
            // with the geometry as it stands now, then
            // reframe; the director repeats the reframe
            // shortly after, once bounds/drawable settle.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                director.sync(player, size: duo ? size : screen,
                              top: wide ? 46 : max(topInset, duoPortrait ? 62 : 50),
                              bottom: wide ? 74 : max(bottomInset, 266), panel: panelState)
                director.resume()
            }
            // Rotation settle (Jack 2026-12-25, the old
            // fault back: cover/deck slid down after
            // turning, landscape shrank): a turn lands in
            // steps — reader size, safe area, measured
            // chrome, drawable — and every step syncs and
            // snaps. The last step to land could still be
            // a mixed one (new size with the other
            // orientation's measured chrome, or a drawable
            // still at the old aspect), and a paused stage
            // then went still on that framing: portrait
            // bottom fraction in landscape shrinks the
            // deck, landscape fraction back in portrait
            // drops it into the panel. One final sync +
            // reframe once size and chrome stop moving,
            // with the geometry as it finally stands.
            // Each new step cancels and re-arms it, so it
            // only ever fires on the settled shape; when
            // the framing was already right it snaps to
            // the same place and nothing visibly moves.
            .onChange(of: size) { _, newSize in
                scheduleSettleSync(size: duo ? newSize : screen,
                                   top: wide ? 46 : max(topInset, duoPortrait ? 62 : 50),
                                   bottom: wide ? 74 : max(bottomInset, 266), panel: panelState)
            }
            .onChange(of: topInset) { _, newTop in
                scheduleSettleSync(size: duo ? size : screen,
                                   top: wide ? 46 : max(newTop, duoPortrait ? 62 : 50),
                                   bottom: wide ? 74 : max(bottomInset, 266), panel: panelState)
            }
            .onChange(of: bottomInset) { _, newBottom in
                scheduleSettleSync(size: duo ? size : screen,
                                   top: wide ? 46 : max(topInset, duoPortrait ? 62 : 50),
                                   bottom: wide ? 74 : max(newBottom, 266), panel: panelState)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                scheduleSettleSync(size: duo ? size : screen,
                                   top: wide ? 46 : max(topInset, duoPortrait ? 62 : 50),
                                   bottom: wide ? 74 : max(bottomInset, 266), panel: panelState)
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .task(id: deck) { await director.load(deck) }
        .onAppear {
            averageColor.load(url: player.currentCoverURL)
        }
        .onChange(of: player.currentTrack?.videoId) { _ in
            averageColor.load(url: player.currentCoverURL)
        }
        // Back from the home screen (Jack 2026-12-21:
        // the stage came back tiny and misplaced): a
        // still stage does not redraw, so the snapshot
        // taken on the way out (another shape) stayed
        // stretched on screen and the framing kept the
        // stale drawn aspect. Drop the stale shape and
        // wake the stage so it reframes and redraws.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { director.resume() }
        }
        // Belt to scenePhase (Jack 2026-12-21: back from
        // the home screen the deck/shelf were still
        // displaced and shrunk): in a host/plugin window
        // the environment phase may not turn over, and a
        // still stage never redraws on its own. The
        // notification always fires; resume is a no-op
        // visually when the framing was already right.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            director.resume()
        }
    }

    // MARK: Backdrop

    /// Yingxia's backdrop: near-black, the cover tint radial
    /// (centre 0.62, 0.32, to 900) and a black fade at the
    /// foot, with the loading animation's dots across it in
    /// the cover's colour (Yingxia `MusicTurntableSkin.backdrop`,
    /// `App/Turntable/MusicTurntableSkin.swift:312-321`).
    private var backdrop: some View {
        ZStack {
            Color(white: 0.04)
            TurntableDots(tint: tint, playing: player.isPlaying && live)
            RadialGradient(
                colors: [tint.opacity(0.55), tint.opacity(0.16), .clear],
                center: UnitPoint(x: 0.62, y: 0.32),
                startRadius: 0, endRadius: 900
            )
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private var tint: Color { averageColor.color }

    // MARK: The shelf's caption

    /// Under the sleeve in front: its song, and where it is in the queue; a hint to tap it, or that it's playing.
    /// `screen`: the scene's whole size; `insets`: how far the safe area this is laid out in sits inside it.
    /// (Yingxia `MusicTurntableSkin.caption`, `App/Turntable/MusicTurntableSkin.swift:327-372`.)
    @ViewBuilder private func caption(screen: CGSize, insets: EdgeInsets, wide: Bool) -> some View {
        let index: Int = director.focused
        if let track = director.record(index), let stage = director.stage {
            captionTimeline(track: track, index: index, stage: stage, screen: screen, insets: insets, wide: wide)
        }
    }

    private func captionTimeline(
        track: PlaylistTrack,
        index: Int,
        stage: TurntableStage,
        screen: CGSize,
        insets: EdgeInsets,
        wide: Bool
    ) -> some View {
        // Read every frame from the scene, so it slides and fades with the shelf.
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !live || director.pace != .moving)) { _ in
            captionFrame(track: track, index: index, stage: stage, screen: screen, insets: insets, wide: wide)
        }
    }

    private func captionFrame(
        track: PlaylistTrack,
        index: Int,
        stage: TurntableStage,
        screen: CGSize,
        insets: EdgeInsets,
        wide: Bool
    ) -> some View {
        let place: (x: Double, y: Double, width: Double, alpha: Double) = stage.captionPoint()
        let placeWidth: CGFloat = CGFloat(place.width)
        let scaledWidth: CGFloat = placeWidth * screen.width
        let minimumWidth: CGFloat = max(120, scaledWidth)
        let width: CGFloat = min(screen.width * 0.4, minimumWidth)
        let playing: Bool = index == player.queue?.currentIndex
        let offsetX: CGFloat = CGFloat(place.x) * screen.width - insets.leading - width / 2
        let offsetY: CGFloat = CGFloat(place.y) * screen.height - insets.top + 6
        return captionCard(
            track: track,
            index: index,
            playing: playing,
            wide: wide,
            width: width,
            offsetX: offsetX,
            offsetY: offsetY,
            alpha: place.alpha
        )
    }

    private func captionCard(
        track: PlaylistTrack,
        index: Int,
        playing: Bool,
        wide: Bool,
        width: CGFloat,
        offsetX: CGFloat,
        offsetY: CGFloat,
        alpha: Double
    ) -> some View {
        captionText(track: track, index: index, playing: playing, wide: wide)
            .multilineTextAlignment(.center)
            .frame(width: width)
            .contentShape(.rect)
            .onTapGesture { director.play(index, player: player) }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L.string("turntable.caption.records"))
            .accessibilityValue("\(track.title), \(track.displayArtist ?? "")")
            .accessibilityHint(L.string(playing ? "nowplaying.playingNow" : "turntable.caption.tapToPlay"))
            .accessibilityAdjustableAction { direction in
                director.focus(index + (direction == .increment ? 1 : -1))
            }
            .accessibilityAction { director.play(index, player: player) }
            // Centred on its point, in a frame the size of the view: never wider than the view, whatever it holds.
            .offset(x: offsetX, y: offsetY)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(alpha)
            // Yingxia: `.allowsHitTesting(director.browsing)` — the director's flag is private here, so the
            // panel state stands in for it (records out = browsing).
            .allowsHitTesting(panelState == "records")
    }

    private func captionText(track: PlaylistTrack, index: Int, playing: Bool, wide: Bool) -> some View {
        let titleSize: CGFloat = wide ? 15 : 14
        return VStack(spacing: 3) {
            Text(track.title)
                .font(.system(size: titleSize, weight: .semibold))
                .lineLimit(1)
            Text(track.displayArtist ?? "")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
            captionStatus(index: index, playing: playing)
        }
    }

    private func captionStatus(index: Int, playing: Bool) -> some View {
        HStack(spacing: 5) {
            if playing {
                Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                    .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                Text(L.string("nowplaying.playingNow"))
            } else {
                Text(String(format: L.string("turntable.caption.position"), index + 1, director.count))
                Text("·")
                Text(L.string("turntable.caption.tapToPlay"))
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.white.opacity(0.5))
        .padding(.top, 2)
    }

    // MARK: Header

    /// Yingxia's `phoneHeader` (`MusicTurntableSkin.swift:514-535`): close,
    /// lyrics + records toggles, the deck menu, menu — 40pt glass circles
    /// (the toggle glyphs sit in 32pt frames). Padding horizontal
    /// wide ? 12 : 18, top wide ? 4 : 8.
    private func phoneHeader(wide: Bool, duoPortrait: Bool = false, reclaim: CGFloat = 0) -> some View {
        // Spacing 0 (was 12): every header button now sits in a
        // 44pt hit frame (Jack 2026-12-20), circles unchanged,
        // pitch kept.
        HStack(spacing: 0) {
            Button { player.closeNowPlaying() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .glassSurface(.regular, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.string("player.close"))
            // Duo right-rotated landscape (Jack 2026-12-21):
            // the camera-corner inset pushes the close
            // button right onto the sleeve stack. The
            // button belongs in the top-left corner
            // (Jack 2026-12-21, correcting the drop below
            // the corner): cancel the inset so it sits at
            // the left edge, top row, as in left rotation;
            // the right group keeps its corner padding,
            // layout unchanged.
            .offset(x: wide && duoCorner.topLeadingInset > 0 ? -duoCorner.topLeadingInset : 0)
            Spacer()
            headerToggleButton(symbol: panelState == "lyrics" ? "quote.bubble.fill" : "quote.bubble", label: L.string("lyrics.title"), isSelected: panelState == "lyrics") {
                withAnimation { panelState = panelState == "lyrics" ? "deck" : "lyrics" }
            }
            headerToggleButton(symbol: panelState == "records" ? "square.stack.3d.down.forward.fill" : "square.stack.3d.down.forward", label: L.string("turntable.panel.rack"), isSelected: panelState == "records") {
                withAnimation { panelState = panelState == "records" ? "deck" : "records" }
            }
            deckButton(size: 16)
                .frame(width: 44, height: 44)
                .background { Color.clear.frame(width: 40, height: 40).glassSurface(.regular, in: Circle()) }
            // The passed-in menu (Yingxia's `moreMenu`),
            // built once by the parent.
            menu.equatable()
                .background { Color.clear.frame(width: 40, height: 40).glassSurface(.regular, in: Circle()) }
        }
        // Duo portrait (Jack 2026-12-21): the whole top
        // row sits too far left and the close button
        // lands on the sleeve stack — shift the row
        // right and down a little, and let the right
        // group move right part-way into the reclaimed
        // column (trailing padding keeps it clear of
        // the status column itself).
        // Duo top corner on top of the row's own padding:
        // portrait top-right, landscape top-left; only
        // this row avoids, the stage/panel fill.
        .padding(.leading, (wide ? 10 : (duoPortrait ? 48 : 16)) + duoCorner.topLeadingInset)
        .padding(.trailing, (wide ? 10 : (duoPortrait ? 16 + reclaim * 0.2 : 16)) + duoCorner.topTrailingInset)
        .padding(.top, wide ? 2 : (duoPortrait ? 18 : 6))
    }

    /// Yingxia's shared small header button: the glyph at
    /// 16pt in a 32pt frame, the glass circle on the button
    /// itself.
    private func headerToggleButton(symbol: String, label: String, isSelected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 32, height: 32)
                .background { Color.clear.frame(width: 32, height: 32).glassSurface(.regular, in: Circle()) }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Which record player stands on the stage: a menu of the decks, beside
    /// Lyrics and Records. (Yingxia `deckButton`,
    /// `MusicTurntableSkin.swift:468-489`; `Menu` there is the view's own
    /// parameter, here the passed-in menu is a concrete type, so plain
    /// `Menu` is already SwiftUI's.)
    private func deckButton(size: CGFloat) -> some View {
        Menu {
            Picker(L.string("turntable.deck"), selection: deckBinding) {
                ForEach(TurntableDeck.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "record.circle")
                .font(.system(size: size, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel(L.string("turntable.deck"))
        .accessibilityValue(deck.name)
        .accessibilityIdentifier("music.turntable.deck")
    }

    // MARK: Stage (2D)

    /// The middle between header and bottom panel: the disc,
    /// the rack, or — wide with lyrics — the lyrics column
    /// beside the disc. Portrait lyrics is a full-screen
    /// overlay instead (see `lyricsOverlay`).
    @ViewBuilder
    /// The lyrics lines (Yingxia's `MusicNowPlayingLyrics`,
    /// 28pt — the same panel as the standard page, not the
    /// 22pt standalone lyrics page).
    private var lyricsView: some View {
        Group {
            if let store = player.lyricsStore, player.currentTrack != nil {
                LyricsPanelView(store: store, player: player, fontSize: 28)
            } else {
                // Yingxia's turntable lyrics are the standard
                // panel (`MusicNowPlayingLyrics`,
                // `MusicTurntableSkin.swift:427-437`), whose
                // no-lyrics state is an `EmptyResults`
                // (`MusicNowPlayingPanels.swift:67`).
                emptyState(symbol: "quote.bubble", title: L.string("lyrics.none"), message: L.string("lyrics.noneMessage"),
                           settings: player.themeSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Yingxia's tall lyrics panel: a full-screen overlay
    /// with a black 0.62 scrim, clearing the header and the
    /// bottom panel by their measured heights.
    private func lyricsOverlay(top: CGFloat, bottom: CGFloat) -> some View {
        lyricsView
            .padding(.horizontal, 24)
            .padding(.top, top)
            .padding(.bottom, bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { Color.black.opacity(0.62).ignoresSafeArea() }
            .transition(.opacity)
    }

    // MARK: Bottom — portrait panel / landscape bar

    /// Yingxia's `phonePanel`: upright, NO glass — a gradient
    /// only. Title 21 bold / byline 15, scrubber, transport
    /// 26/72, route picker + shuffle + repeat.
    private func phonePanel(duoPortrait: Bool = false) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.currentTrack?.title ?? "")
                        .font(.system(size: 21, weight: .bold))
                        .lineLimit(1)
                    Text(turntableByline)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                LikeCurrentButton(player: player, size: 20, frame: 40, off: .white.opacity(0.8), onCollect: onCollect) {
                    Circle().fill(.clear).glassSurface(.regular, in: Circle())
                }
            }
            SeekBar(player: player)
            transport(size: 26, play: 72)
            HStack {
                TurntableRoutePicker()
                    .frame(width: 36, height: 36)
                    .accessibilityLabel(L.string("nowplaying.airPlay"))
                Spacer()
                // Jack 2026-12-23: translation button only
                // while lyrics are open.
                if panelState == "lyrics" {
                    LyricsTranslationButton(player: player, ink: .white, frame: 36, plate: false)
                }
                shuffleButton
                repeatButton
            }
        }
        // Duo portrait: controls eat to the right edge
        // of the reclaimed width (Jack 2026-12-21);
        // ordinary portrait keeps Yingxia's 24.
        .padding(.leading, duoPortrait ? 32 : 24)
        .padding(.trailing, duoPortrait ? 14 : 24)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.45), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    /// Yingxia's `phoneBar`: one glass bar, 68pt, radius 24.
    /// Title column 150, transport 17/44, scrubber, shuffle,
    /// repeat, route picker.
    private var phoneBar: some View {
        // Jack 2026-12-21: 横屏控制栏被挤 — the bar took its
        // ideal width, the scrubber collapsed to a stub and its
        // times wrapped vertically. The bar now fills the
        // width, the title column yields first (90–150), and
        // the scrubber keeps a 160pt floor.
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.title ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(turntableByline)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            // Minimums sized so the whole bar fits Duo
            // outer landscape with a bottom-corner inset:
            // glass 678-40-68=570, content minimum ~559.
            // The old 90/160 minimums summed past the
            // glass and pushed the bar off screen (Jack
            // 2026-12-21); both still expand to fill.
            .frame(minWidth: 60, maxWidth: 150, alignment: .leading)
            .layoutPriority(-1)
            transport(size: 17, play: 44)
                .fixedSize()
            SeekBar(player: player)
                .frame(minWidth: 74, maxWidth: .infinity)
                .layoutPriority(1)
                .padding(.top, 14)
            LikeCurrentButton(player: player, size: 16, frame: 36, off: .white.opacity(0.55), onCollect: onCollect)
            if panelState == "lyrics" {
                LyricsTranslationButton(player: player, ink: .white, frame: 36, plate: false)
            }
            shuffleButton
            repeatButton
            TurntableRoutePicker()
                .frame(width: 32, height: 32)
                .accessibilityLabel(L.string("nowplaying.airPlay"))
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .frame(height: 68)
        .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        // Duo bottom corner: the bar ends clear of the
        // camera; everything above fills.
        .padding(.leading, duoCorner.bottomLeadingInset)
        .padding(.trailing, duoCorner.bottomTrailingInset)
    }

    /// Yingxia's `MusicSkinParts.byline`: "Artist — Album".
    private var turntableByline: String {
        [player.currentTrack?.displayArtist, player.currentTrack?.album]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
    }

    /// Yingxia's `transport`: spacing size * 0.9, prev/next
    /// in size * 1.6 frames, the play button at `play`.
    private func transport(size: CGFloat, play: CGFloat) -> some View {
        HStack(spacing: size * 0.9) {
            Button { player.previousTrack() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: size))
                    .frame(width: size * 1.6, height: size * 1.6)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Yingxia disables Previous when there is no queue
            // at all (`MusicTurntableSkin.swift:343-360`).
            .disabled(player.queue == nil)
            .accessibilityLabel(L.string("player.previous"))
            playButton(diameter: play)
            Button { player.nextTrack() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: size))
                    .frame(width: size * 1.6, height: size * 1.6)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(player.queue?.hasNext != true)
            .accessibilityLabel(L.string("player.next"))
        }
    }

    /// Yingxia's `MusicSkinPlayButton`: white fill, black ink.
    /// The glyph is diameter x 0.36 bold, nudged right by
    /// diameter x 0.03 while it shows play.
    private func playButton(diameter: CGFloat) -> some View {
        Button {
            if player.errorKey != nil {
                player.retryCurrentTrack()
            } else {
                player.togglePlayPause()
            }
        } label: {
            Group {
                if player.isResolving && !player.isPlaying && player.errorKey == nil {
                    // While a channel is found and nothing plays yet: the app's breathing dots take the ink;
                    // Classic keeps a spinner (Yingxia `MusicSkinPlayButton`, `App/MusicPlayerSkins.swift:436-485`).
                    if LoadingStyle.isClassic {
                        ProgressView()
                            .tint(.black)
                    } else {
                        BreathingDots(size: diameter * 0.36, color: .black)
                    }
                } else {
                    Image(systemName: player.errorKey != nil ? "arrow.clockwise" : (player.isPlaying ? "pause.fill" : "play.fill"))
                        .font(.system(size: diameter * 0.36, weight: .bold))
                        .foregroundStyle(.black)
                        .offset(x: !player.isPlaying && player.errorKey == nil ? diameter * 0.03 : 0)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: diameter, height: diameter)
            .background(.white, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string(player.isPlaying ? "player.pause" : "player.play"))
    }

    /// Yingxia's repeat button: 16pt semibold, white (0.55
    /// when off), 36pt frame.
    private var repeatButton: some View {
        Button { player.cycleRepeatMode() } label: {
            Image(systemName: player.queue?.repeatMode == .one ? "repeat.1" : "repeat")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle((player.queue?.repeatMode ?? .off) == .off ? .white.opacity(0.55) : .white)
                .frame(width: 36, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("nowplaying.menu.repeat"))
        .accessibilityValue(repeatLabel)
    }

    /// Yingxia's shuffle button (1.0.113, #5728 /
    /// `App/Turntable/MusicTurntableSkin.swift:565-574` at
    /// HEAD 903fe33): 16pt semibold, white (0.55 when off),
    /// 36pt frame, selected trait while shuffling. It sits
    /// before Repeat in both the portrait panel (`:591`) and
    /// the landscape bar (`:544`); it is a transport toggle,
    /// not an item in the shared "..." more menu.
    private var shuffleButton: some View {
        Button { player.toggleShuffle() } label: {
            Image(systemName: "shuffle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(player.queue?.isShuffling == true ? .white : .white.opacity(0.55))
                .frame(width: 36, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("nowplaying.shuffle"))
        .accessibilityAddTraits(player.queue?.isShuffling == true ? .isSelected : [])
    }

    private var repeatLabel: String {
        switch player.queue?.repeatMode ?? .off {
        case .off: return L.string("nowplaying.repeat.off")
        case .all: return L.string("nowplaying.repeat.all")
        case .one: return L.string("nowplaying.repeat.one")
        }
    }
}

/// Yingxia's `measure`: report a view's height (+ `extra`, +
/// its safe-area insets when asked) into a binding, so the
/// lyrics panel knows how much room the chrome leaves.
private extension View {
    func measure(_ height: Binding<CGFloat>, extra: CGFloat, includesSafeArea: Bool) -> some View {
        background {
            GeometryReader { proxy in
                let value = proxy.size.height + extra + (includesSafeArea ? proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom : 0)
                Color.clear
                    .onAppear { height.wrappedValue = value }
                    .onChange(of: value) { height.wrappedValue = $0 }
            }
        }
    }
}

