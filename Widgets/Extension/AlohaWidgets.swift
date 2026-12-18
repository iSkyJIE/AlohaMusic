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
        // (throttled); the half-hour policy is only a backstop
        // for a snapshot that went stale while the app was gone.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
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

    var body: some View {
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

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        ArtworkView(entry: entry, cornerRadius: 10)
                            .frame(width: 52, height: 52)
                        Spacer()
                        TransportButtons(entry: entry, compact: true)
                    }
                    TrackText(entry: entry, titleFont: .subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                }
            case .systemLarge:
                // The artwork height is capped by the tile height
                // minus the space the text and transport row need:
                // sizing it from the width alone (aspect 1.35) made
                // it taller than a large tile on a wide screen and
                // pushed the transport row out of the frame
                // (Jack 2026-12-18).
                GeometryReader { geo in
                    let reserved: CGFloat = 176
                    let artworkHeight = max(96, min(geo.size.width / 1.35,
                                                    geo.size.height - reserved))
                    let artworkWidth = min(geo.size.width, artworkHeight * 1.35)
                    VStack(alignment: .leading, spacing: 14) {
                        ArtworkView(entry: entry, cornerRadius: 16)
                            .frame(width: artworkWidth, height: artworkHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .frame(maxWidth: .infinity)
                        TrackText(entry: entry, titleFont: .title3.weight(.semibold), showsCollection: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 0)
                        HStack {
                            Spacer()
                            TransportButtons(entry: entry, compact: false)
                            Spacer()
                        }
                        .layoutPriority(1)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            default: // systemMedium
                HStack(spacing: 14) {
                    ArtworkView(entry: entry, cornerRadius: 12)
                        .frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 8) {
                        // One title line here: two lines plus
                        // artist/collection left no room for the
                        // transport row in a medium tile.
                        TrackText(entry: entry, showsCollection: true, titleLineLimit: 1)
                        Spacer(minLength: 0)
                        // Centred in the right-hand column, not
                        // pinned to its leading edge with the rest
                        // of the column empty (Jack 2026-12-18).
                        HStack {
                            Spacer()
                            TransportButtons(entry: entry, compact: false)
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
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
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(minWidth: 0, maxWidth: .infinity,
                               minHeight: 0, maxHeight: .infinity)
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
