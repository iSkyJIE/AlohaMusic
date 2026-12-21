import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Aloha widgets
//
// Two kinds, both reading the App Group snapshot the app
// publishes (App/WidgetPublisher.swift, Yingxia's publisher
// shape):
//
// - AlohaNowPlayingWidget: the Yingxia-shaped now-playing
//   widget (title / artist / collection / artwork / isPlaying /
//   canPlay, Yingxia App/WidgetPublisher.swift:269-284), drawn
//   on the app's colour-theme canvas/panel with the theme accent
//   on the transport buttons. Yingxia's Widgets/ view sources
//   are not in the local clone, so the layout is Aloha's.
// - AlohaCoverWidget: Aloha's own cover-forward form. Coda has
//   no widget / control / Live Activity to port (checked
//   Wow-CaiCai/Coda: app + test targets only, MPNowPlaying
//   aside), so this kind is Aloha's, not a Coda port.
//
// Transport buttons are AppIntents (iOS 17 interactive widgets):
// the intent writes a command to the App Group and posts a
// Darwin notification the app executes (toggle / next /
// previous — Yingxia's music commands, App/WidgetLinks.swift:
// 32-45). Tapping elsewhere opens aloha://nowplaying.

struct AlohaTogglePlayIntent: AppIntent {
    static var title: LocalizedStringResource = "widget.toggle"
    func perform() async throws -> some IntentResult {
        AlohaWidgetShared.postCommand("toggle")
        return .result()
    }
}

struct AlohaNextTrackIntent: AppIntent {
    static var title: LocalizedStringResource = "widget.next"
    func perform() async throws -> some IntentResult {
        AlohaWidgetShared.postCommand("next")
        return .result()
    }
}

struct AlohaPreviousTrackIntent: AppIntent {
    static var title: LocalizedStringResource = "widget.previous"
    func perform() async throws -> some IntentResult {
        AlohaWidgetShared.postCommand("previous")
        return .result()
    }
}

struct AlohaWidgetEntry: TimelineEntry {
    var date: Date
    var state: AlohaWidgetState
    var artwork: UIImage?
    /// Distinguishes 签名未授予共享容器 / app 未发布 from a plain
    /// not-playing snapshot, so the tile can say which it is.
    var status: AlohaWidgetShared.SnapshotStatus = .ok
}

struct AlohaWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> AlohaWidgetEntry {
        entry(state: AlohaWidgetState())
    }

    func getSnapshot(in context: Context, completion: @escaping (AlohaWidgetEntry) -> Void) {
        let snapshot = AlohaWidgetShared.loadSnapshot()
        completion(entry(state: snapshot.state, status: snapshot.status))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AlohaWidgetEntry>) -> Void) {
        // The app reloads timelines on every playback change
        // (throttled, flushed on backgrounding); the ten-minute
        // policy is only a backstop for a reload the system
        // deferred past its budget, so a stale tile re-reads
        // the snapshot file within minutes, not half an hour.
        let next = Calendar.current.date(byAdding: .minute, value: 10, to: Date()) ?? Date()
        let snapshot = AlohaWidgetShared.loadSnapshot()
        completion(Timeline(entries: [entry(state: snapshot.state, status: snapshot.status)], policy: .after(next)))
    }

    private func entry(state: AlohaWidgetState,
                       status: AlohaWidgetShared.SnapshotStatus = .ok) -> AlohaWidgetEntry {
        var artwork: UIImage?
        if let file = state.artworkFile, let container = AlohaWidgetShared.containerURL {
            artwork = UIImage(contentsOfFile: container.appendingPathComponent(file).path)
        }
        return AlohaWidgetEntry(date: Date(), state: state, artwork: artwork, status: status)
    }
}

// MARK: Theme colours from the published snapshot

private extension AlohaWidgetState {
    func color(_ light: [Double], _ dark: [Double], scheme: ColorScheme) -> Color {
        let rgb = scheme == .dark ? dark : light
        guard rgb.count >= 3 else { return .primary }
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }
    func accent(_ scheme: ColorScheme) -> Color { color(accentLight, accentDark, scheme: scheme) }
    func onAccent(_ scheme: ColorScheme) -> Color { color(onAccentLight, onAccentDark, scheme: scheme) }
    func canvas(_ scheme: ColorScheme) -> Color { color(canvasLight, canvasDark, scheme: scheme) }
    func panel(_ scheme: ColorScheme) -> Color { color(panelLight, panelDark, scheme: scheme) }
}

// MARK: Shared pieces

private struct ArtworkView: View {
    var entry: AlohaWidgetEntry
    var cornerRadius: CGFloat
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        // The box size is applied here, before clipping: a
        // scaledToFill image reports a size that overflows the
        // proposed box on its long axis (a 16:9 YouTube cover
        // in the square medium box), and a clipShape applied
        // to that overflowed size clips nothing, so the cover
        // spilled over the title and transport buttons (Jack
        // 2026-12-20). Frame first, then clip to the frame.
        Group {
            if let artwork = entry.artwork {
                Image(uiImage: artwork).resizable().scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(entry.state.panel(.light).opacity(0.6))
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct TransportButtons: View {
    var entry: AlohaWidgetEntry
    var compact: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: compact ? 10 : 14) {
            if !compact {
                Button(intent: AlohaPreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.body)
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .disabled(!entry.state.canPlay)
            }
            Button(intent: AlohaTogglePlayIntent()) {
                Image(systemName: entry.state.isPlaying ? "pause.fill" : "play.fill")
                    .font(compact ? .body : .title3)
                    .foregroundStyle(entry.state.onAccent(scheme))
                    .frame(width: compact ? 34 : 44, height: compact ? 34 : 44)
                    .background(Circle().fill(entry.state.accent(scheme)))
            }
            .buttonStyle(.plain)
            .disabled(!entry.state.canPlay)
            if !compact {
                Button(intent: AlohaNextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.body)
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .disabled(!entry.state.canPlay)
            }
        }
        // Never let long text squeeze the transport row out of
        // any of the six widget sizes.
        .fixedSize()
    }
}

/// Subtitle when there is no track: why, if it is not simply
/// not playing (no shared container = signer granted no App
/// Group; no snapshot = open Aloha once to publish).
private func diagnosticText(_ entry: AlohaWidgetEntry) -> String? {
    guard entry.state.title == nil else { return nil }
    switch entry.status {
    case .ok: return nil
    case .noSharedContainer: return String(localized: "widget.noContainer")
    case .noSnapshot: return String(localized: "widget.noSnapshot")
    }
}

private struct TrackText: View {
    var entry: AlohaWidgetEntry
    var titleFont: Font = .headline
    var showsCollection: Bool = false
    var titleLineLimit: Int = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.state.title ?? String(localized: "widget.notPlaying"))
                .font(titleFont)
                .foregroundStyle(.primary)
                .lineLimit(titleLineLimit)
            if let artist = entry.state.artist, !artist.isEmpty {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let diagnostic = diagnosticText(entry) {
                Text(diagnostic)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if showsCollection, let collection = entry.state.collection, !collection.isEmpty {
                Text(collection)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: Yingxia-shaped now-playing widget

struct AlohaNowPlayingWidgetView: View {
    var entry: AlohaWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    // System margins are disabled on the configuration (below)
    // so the large tile can use one inset on all four sides;
    // small/medium re-apply the system margins unchanged.
    @Environment(\.widgetContentMargins) private var contentMargins

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                // Text pinned to the bottom with the same spacing
                // below it as above the cover, and the cover grown
                // to fill everything left (Jack 2026-12-19:
                // 文字再下移，下面间距和封面上面间距一样，
                // 封面再大一些). The transport button keeps its
                // size and top-trailing place.
                GeometryReader { geo in
                    // Bottom inset equals the cover's top inset.
                    let inset = contentMargins.top
                    // Title line + 2pt + artist line, subheadline.
                    let textHeight: CGFloat = 44
                    let gap: CGFloat = 8
                    // Fill the height left after both insets, the
                    // gap and the text; never crowd the 34pt
                    // button (8pt minimum beside it).
                    let cover = max(60, min(
                        geo.size.height - inset * 2 - gap - textHeight,
                        geo.size.width - contentMargins.leading
                            - contentMargins.trailing - 34 - gap))
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top) {
                            ArtworkView(entry: entry, cornerRadius: 10,
                                        width: cover, height: cover)
                            Spacer(minLength: gap)
                            TransportButtons(entry: entry, compact: true)
                        }
                        Spacer(minLength: gap)
                        // One title line (as medium/large already
                        // are): two lines plus the larger cover
                        // would squeeze the artist off the tile.
                        TrackText(entry: entry, titleFont: .subheadline.weight(.semibold),
                                  titleLineLimit: 1)
                    }
                    .padding(EdgeInsets(top: inset,
                                        leading: contentMargins.leading,
                                        bottom: inset,
                                        trailing: contentMargins.trailing))
                    .frame(width: geo.size.width, height: geo.size.height,
                           alignment: .topLeading)
                }
            case .systemLarge:
                // One inset on all four sides and the same value
                // between artwork and the bottom row (Jack
                // 2026-12-18: 上下左右间距不一). Text sits at the
                // bottom leading corner with the transport buttons
                // to its right on the same row (Jack 2026-12-18:
                // 文案在左下，控制按钮在文案右侧，封面就可以大点),
                // so the artwork takes the full inner width and
                // all height left after that one bottom row. The
                // row is bottom-aligned and only as tall as the
                // text actually present, so the spacing below
                // the text equals the spacing above the cover
                // and the cover grows down into the slack (Jack
                // 2026-12-19: 文字下移使下面间距和上面间距一样，
                // 封面向下大一点).
                GeometryReader { geo in
                    let inset: CGFloat = 16
                    // Title line, plus artist/diagnostic and
                    // collection lines when present (2pt apart).
                    // One expression: assignments inside if
                    // statements are not allowed in a
                    // ViewBuilder closure.
                    let textHeight: CGFloat = 24
                        + (((entry.state.artist?.isEmpty == false)
                            || diagnosticText(entry) != nil)
                            ? 2 + 20 : 0)
                        + (entry.state.collection?.isEmpty == false
                            ? 2 + 16 : 0)
                    // Never shorter than the 44pt transport row.
                    let bottomHeight = max(44, textHeight)
                    let artworkHeight = max(80, geo.size.height
                        - inset * 2 - bottomHeight - inset)
                    VStack(alignment: .leading, spacing: inset) {
                        ArtworkView(entry: entry, cornerRadius: inset,
                                    width: geo.size.width - inset * 2,
                                    height: artworkHeight)
                        HStack(alignment: .bottom, spacing: inset) {
                            TrackText(entry: entry, titleFont: .title3.weight(.semibold),
                                      showsCollection: true, titleLineLimit: 1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            TransportButtons(entry: entry, compact: false)
                        }
                        .frame(height: bottomHeight)
                    }
                    .padding(inset)
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            default: // systemMedium
                // Cover grown so the spacing above/below it
                // equals the spacing on its left, which also
                // moves the text/button column right (Jack
                // 2026-12-19: 文字和控制按钮右移一点，封面再大点
                // 使上下间距与左侧间距一样).
                GeometryReader { geo in
                    let inset = contentMargins.leading
                    let spacing: CGFloat = 18
                    // Fill the height left after the equal top
                    // and bottom insets; keep at least 150pt
                    // for the text/button column.
                    let cover = max(116, min(
                        geo.size.height - inset * 2,
                        geo.size.width - inset
                            - contentMargins.trailing - spacing - 150))
                    HStack(spacing: spacing) {
                        ArtworkView(entry: entry, cornerRadius: 12,
                                    width: cover, height: cover)
                        VStack(alignment: .leading, spacing: 8) {
                            // One title line here: two lines plus
                            // artist/collection left no room for
                            // the transport row in a medium tile.
                            TrackText(entry: entry, showsCollection: true, titleLineLimit: 1)
                            Spacer(minLength: 0)
                            // Centred in the right-hand column,
                            // not pinned to its leading edge
                            // with the rest of the column empty
                            // (Jack 2026-12-18).
                            HStack {
                                Spacer()
                                TransportButtons(entry: entry, compact: false)
                                Spacer()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: cover,
                               alignment: .topLeading)
                    }
                    .padding(EdgeInsets(top: inset,
                                        leading: inset,
                                        bottom: inset,
                                        trailing: contentMargins.trailing))
                    .frame(width: geo.size.width, height: geo.size.height,
                           alignment: .topLeading)
                }
            }
        }
        .containerBackground(entry.state.canvas(scheme), for: .widget)
        .widgetURL(URL(string: "aloha://nowplaying"))
    }
}

struct AlohaNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AlohaWidgetShared.nowPlayingKind, provider: AlohaWidgetProvider()) { entry in
            AlohaNowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("widget.nowPlaying.name")
        .description("widget.nowPlaying.description")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        // Margins are applied in the view: system margins for
        // small/medium, one uniform inset for large.
        .contentMarginsDisabled()
    }
}

// MARK: Aloha cover-forward widget (Coda has none to port)

struct AlohaCoverWidgetView: View {
    var entry: AlohaWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // The artwork is a background, never a layout child: as a
        // ZStack child a wide cover sized the stack wider than the
        // widget, pushing the title/artist/transport row out of
        // the visible area once a cover arrived (Jack 2026-12-18).
        // Full-bleed via contentMarginsDisabled() below.
        VStack {
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.state.title ?? String(localized: "widget.notPlaying"))
                        .font(family == .systemSmall ? .subheadline.weight(.semibold) : .headline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if let artist = entry.state.artist, !artist.isEmpty {
                        Text(artist)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                    } else if let diagnostic = diagnosticText(entry) {
                        Text(diagnostic)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(2)
                    }
                    if family == .systemLarge, let collection = entry.state.collection, !collection.isEmpty {
                        Text(collection)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                TransportButtons(entry: entry, compact: family == .systemSmall)
                    .environment(\.colorScheme, .dark)
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                if let artwork = entry.artwork {
                    // Fill the tile centred on the face focal
                    // point the app detected when publishing
                    // the cover, so a wide tile does not crop
                    // the face off (Jack 2026-12-19: cover
                    // shows the face first); no face = centred
                    // as before. The offset is clamped so the
                    // artwork always covers the whole tile.
                    GeometryReader { geo in
                        let scale = max(geo.size.width / artwork.size.width,
                                        geo.size.height / artwork.size.height)
                        let width = artwork.size.width * scale
                        let height = artwork.size.height * scale
                        let focusX = entry.state.artworkFocusX ?? 0.5
                        let focusY = entry.state.artworkFocusY ?? 0.5
                        Image(uiImage: artwork)
                            .resizable()
                            .frame(width: width, height: height)
                            .offset(
                                x: min(0, max(geo.size.width - width,
                                              geo.size.width / 2 - focusX * width)),
                                y: min(0, max(geo.size.height - height,
                                              geo.size.height / 2 - focusY * height)))
                    }
                } else {
                    entry.state.panel(scheme)
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
                LinearGradient(
                    colors: [.clear, .black.opacity(0.72)],
                    startPoint: .center, endPoint: .bottom)
            }
            .clipped()
        }
        .containerBackground(entry.state.canvas(scheme), for: .widget)
        .widgetURL(URL(string: "aloha://nowplaying"))
    }
}

struct AlohaCoverWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AlohaWidgetShared.coverKind, provider: AlohaWidgetProvider()) { entry in
            AlohaCoverWidgetView(entry: entry)
        }
        .configurationDisplayName("widget.cover.name")
        .description("widget.cover.description")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        // Cover fills the whole tile edge to edge, no system
        // content margin band around it.
        .contentMarginsDisabled()
    }
}

@main
struct AlohaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AlohaNowPlayingWidget()
        AlohaCoverWidget()
    }
}
