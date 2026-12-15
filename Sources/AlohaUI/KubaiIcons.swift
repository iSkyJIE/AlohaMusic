import SwiftUI

// MARK: - Kubai icon style (Yingxia exact port)
//
// Yingxia `IconStyle` (App/SourcesLibraryView.swift:1744-1825),
// `GlyphTile`/`KubaiGlyph` (:1827-1929), `KubaiSymbols`
// (App/SettingsView.swift:550-818), `SectionGlyph`
// (App/MoreView.swift:138-151), `iconActive`
// (App/GlassKit.swift:839-847). Artwork copied from Yingxia
// App/Assets.xcassets/Kubai into Resources/Kubai.xcassets
// (both targets; loaded from the owning bundle so the plugin
// framework renders too). Aloha storage key/tags kept
// ("aloha.iconStyle", "kubai"/"system").

enum IconStyle: String, CaseIterable, Identifiable {
    case kubai, system
    static let key = "aloha.iconStyle"
    var id: String { rawValue }

    static func symbol(for name: String) -> String? {
        guard let icon = icon(of: name) else { return nil }
        return plainSymbols[icon]
    }

    static func color(of name: String) -> Color? {
        guard name.hasPrefix("k-"), let last = name.split(separator: "-").last else { return nil }
        return colors[String(last)]
    }

    private static func icon(of name: String) -> String? {
        if name.hasPrefix("l-") { return String(name.dropFirst(2)) }
        guard name.hasPrefix("k-") else { return nil }
        var parts = name.dropFirst(2).split(separator: "-").map(String.init)
        if let last = parts.last, colors[last] != nil, parts.count > 1 { parts.removeLast() }
        return parts.joined(separator: "-")
    }

    // Yingxia Brand decor values (GlassKit.swift:627-632,
    // ColorThemes.swift:232-233).
    private static let colors: [String: Color] = [
        "amber": Color(red: 1, green: 0.76, blue: 0.30), "blue": .blue, "brown": .brown,
        "coral": Color(red: 1, green: 0.45, blue: 0.38), "cyan": Color(red: 0.30, green: 0.78, blue: 1),
        "gray": .gray, "green": .green, "indigo": Color(red: 0.42, green: 0.50, blue: 1), "mint": .mint,
        "orange": .orange, "pink": .pink, "purple": .purple, "red": .red,
        "rose": Color(red: 0.95, green: 0.38, blue: 0.42), "slate": Color(red: 0.4, green: 0.45, blue: 0.53),
        "teal": Color(red: 0.20, green: 0.84, blue: 0.80), "violet": Color(red: 0.55, green: 0.36, blue: 0.96),
        "yellow": .yellow,
    ]

    private static let plainSymbols: [String: String] = [
        "arrow-up-down": "arrow.up.arrow.down", "calendar-clock": "calendar.badge.clock",
        "circle-check": "checkmark.circle.fill", "circle-plus": "plus.circle.fill",
        "cloud": "cloud.fill", "cloud-upload": "icloud.and.arrow.up.fill", "compass": "safari.fill",
        "copy": "doc.on.doc", "download": "arrow.down.circle.fill", "file-archive": "doc.zipper",
        "file-search": "doc.text.magnifyingglass", "file-text": "doc.text.fill", "folder": "folder.fill",
        "globe": "globe", "grid": "square.grid.2x2.fill", "hard-drive": "externaldrive.fill",
        "heart": "heart.fill", "history": "clock.arrow.circlepath", "home": "house.fill",
        "link": "link", "minimize": "arrow.down.right.and.arrow.up.left", "moon": "circle.lefthalf.filled",
        "music": "music.note", "paintbrush": "paintbrush.fill", "palette": "paintpalette.fill",
        "panel-bottom": "dock.rectangle", "playlist": "music.note.list", "playlist-plus": "text.badge.plus",
        "puzzle": "puzzlepiece.extension.fill", "repeat": "repeat", "rotate-cw": "arrow.clockwise", "scroll": "scroll.fill",
        "search": "magnifyingglass", "server": "server.rack", "settings": "gearshape.fill",
        "share": "square.and.arrow.up", "sliders": "slider.horizontal.3", "trash": "trash.fill",
        "type": "textformat", "user-round": "person.crop.circle.fill",
    ]

    /// Motion strips shipped in Kubai.xcassets; pressed state
    /// only animates these (others would draw a missing image).
    static let motionArtwork: Set<String> = [
        "k-music-pink", "k-compass-violet", "k-search-blue", "k-history-amber", "k-heart-rose",
        "k-download-teal", "k-settings-gray", "k-cloud-blue", "k-palette-purple", "k-puzzle-purple",
        "k-folder-blue",
    ]

    static var bundle: Bundle {
        #if ALOHA_APP
        Bundle.main
        #else
        Bundle(for: AlohaPluginEntry.self)
        #endif
    }

    static func image(_ name: String) -> Image {
        if let ui = UIImage(named: name, in: bundle, compatibleWith: nil) {
            return Image(uiImage: ui)
        }
        return Image(name)
    }
}

/// Yingxia `KubaiSymbols` subset for Aloha's rows
/// (App/SettingsView.swift:550-818).
enum KubaiSymbols {
    static func artwork(_ symbol: String, tint: Color) -> String? {
        tinted[symbol]?[tint] ?? settings[symbol]
    }

    private static let tinted: [String: [Color: String]] = [
        "arrow.down.right.and.arrow.up.left": [.yellow: "k-minimize-yellow"],
        "arrow.up.arrow.down": [.teal: "k-arrow-up-down-teal"],
        "circle.lefthalf.filled": [.cyan: "k-moon-cyan"],
        "dock.rectangle": [.mint: "k-panel-bottom-mint"],
        "house.fill": [.green: "k-home-green"],
    ]

    private static let settings: [String: String] = [
        "arrow.clockwise": "k-rotate-cw-green",
        "arrow.triangle.2.circlepath": "k-repeat-gray",
        "arrow.up.circle.fill": "k-cloud-upload-blue",
        "calendar.badge.clock": "k-calendar-clock-purple",
        "checkmark.circle.fill": "k-circle-check-green",
        "clock.arrow.circlepath": "k-history-orange",
        "cloud.fill": "k-cloud-blue",
        "doc.badge.plus": "k-file-plus-orange",
        "doc.on.doc": "k-copy-blue",
        "doc.text": "k-file-text-blue",
        "doc.text.magnifyingglass": "k-file-search-gray",
        "doc.zipper": "k-file-archive-orange",
        "externaldrive.badge.timemachine": "k-hard-drive-indigo",
        "folder": "k-folder-blue",
        "folder.fill": "k-folder-blue",
        "globe": "k-globe-mint",
        "icloud.fill": "k-cloud-blue",
        "link": "k-link-blue",
        "list.bullet.rectangle.fill": "k-scroll-blue",
        "music.note": "k-music-pink",
        "paintpalette.fill": "k-palette-purple",
        "person.crop.circle": "k-user-round-blue",
        "plus.circle.fill": "k-circle-plus-green",
        "puzzlepiece.extension.fill": "k-puzzle-purple",
        "server.rack": "k-server-blue",
        "square.and.arrow.down": "k-download-green",
        "square.and.arrow.up": "k-share-blue",
        "square.grid.2x2": "k-grid-indigo",
        "square.grid.2x2.fill": "k-grid-indigo",
        "swatchpalette.fill": "k-paintbrush-purple",
        "text.badge.plus": "k-playlist-plus-teal",
        "textformat": "k-type-indigo",
        "trash": "k-trash-red",
    ]
}

private struct IconActiveKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var iconActive: Bool {
        get { self[IconActiveKey.self] }
        set { self[IconActiveKey.self] = newValue }
    }
}

/// Yingxia `GlyphTile` (App/SourcesLibraryView.swift:1827-1874).
struct GlyphTile: View {
    @Environment(\.iconActive) private var active
    @AppStorage(IconStyle.key) private var style = IconStyle.kubai
    let symbol: String
    var tint: Color = .secondary
    var size: CGFloat
    var bold = false
    var body: some View {
        if style == .system, let plain = IconStyle.symbol(for: symbol) {
            symbolImage(plain, tint: tint == .primary ? IconStyle.color(of: symbol) ?? tint : tint)
        } else if symbol.hasPrefix("k-") {
            KubaiGlyph(name: symbol, side: size * (bold ? 1.12 : 1),
                       active: active && tint != .secondary && IconStyle.motionArtwork.contains(symbol))
                .grayscale(tint == .secondary ? 1 : 0).opacity(tint == .secondary ? 0.6 : 1)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            symbolImage(symbol, tint: tint)
        }
    }
    private func symbolImage(_ name: String, tint: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: size * (bold ? 0.62 : 0.52), weight: bold ? .regular : .medium))
            .symbolRenderingMode(bold ? .monochrome : .hierarchical)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Yingxia `KubaiGlyph` (App/SourcesLibraryView.swift:1880-1929),
/// iOS form (no macOS hover hold).
private struct KubaiGlyph: View {
    let name: String
    let side: CGFloat
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame: Int?
    @State private var holding = false
    @State private var playing = false
    private static let frames = 31
    var body: some View {
        Group {
            if let frame {
                IconStyle.image(name + "-motion").resizable().interpolation(.high)
                    .frame(width: side * CGFloat(Self.frames), height: side)
                    .offset(x: -side * CGFloat(frame))
                    .frame(width: side, height: side, alignment: .leading)
                    .clipped()
            } else {
                IconStyle.image(name).resizable().interpolation(.high).scaledToFit()
                    .frame(width: side, height: side)
            }
        }
        .onChange(of: active) { _, on in
            holding = on
            if on { play() }
        }
        .onAppear {
            if active { holding = true; play() }
        }
    }
    private func play() {
        guard !reduceMotion, !playing else { return }
        playing = true
        Task { @MainActor in
            repeat {
                for index in 0..<Self.frames {
                    frame = index
                    try? await Task.sleep(for: .milliseconds(33))
                }
            } while holding
            frame = nil
            playing = false
        }
    }
}
