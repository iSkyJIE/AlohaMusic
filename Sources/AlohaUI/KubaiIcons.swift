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
        "app-window": "macwindow", "arrow-up": "arrow.up.to.line",
        "arrow-up-down": "arrow.up.arrow.down", "audio-lines": "waveform", "calendar-clock": "calendar.badge.clock",
        "circle": "circle.fill", "circle-dot": "circle.circle",
        "circle-check": "checkmark.circle.fill", "circle-plus": "plus.circle.fill",
        "cloud": "cloud.fill", "cloud-upload": "icloud.and.arrow.up.fill", "compass": "safari.fill",
        "copy": "doc.on.doc", "download": "arrow.down.circle.fill", "file-archive": "doc.zipper", "file-code": "character.textbox",
        "file-search": "doc.text.magnifyingglass", "file-text": "doc.text.fill", "folder": "folder.fill",
        "globe": "globe", "grid": "square.grid.2x2.fill", "hard-drive": "externaldrive.fill",
        "heart": "heart.fill", "history": "clock.arrow.circlepath", "home": "house.fill", "images": "photo.on.rectangle",
        "info": "info.circle.fill",
        "link": "link", "list": "list.bullet", "minimize": "arrow.down.right.and.arrow.up.left", "moon": "circle.lefthalf.filled",
        "hash": "number", "network": "network", "package": "shippingbox.fill", "power": "power",
        "music": "music.note", "paintbrush": "paintbrush.fill", "palette": "paintpalette.fill",
        "panel-bottom": "dock.rectangle", "playlist": "music.note.list", "playlist-plus": "text.badge.plus",
        "puzzle": "puzzlepiece.extension.fill", "radio-tower": "dot.radiowaves.left.and.right",
        "repeat": "repeat", "rotate-cw": "arrow.clockwise", "scroll": "scroll.fill",
        "search": "magnifyingglass", "server": "server.rack", "settings": "gearshape.fill", "sort": "arrow.up.arrow.down",
        "share": "square.and.arrow.up", "sliders": "slider.horizontal.3", "trash": "trash.fill",
        "type": "textformat", "user-round": "person.crop.circle.fill", "wand": "wand.and.stars",
    ]

    /// Motion strips shipped in Kubai.xcassets: every Kubai
    /// artwork Aloha draws that Yingxia ships a `-motion`
    /// strip for (Jack 2026-12-17, whole project animated
    /// like Yingxia). These animate continuously while
    /// visible (Jack 2026-12-17 13:47 device correction:
    /// not only once on long-press); artwork Yingxia itself
    /// ships static-only stays static.
    static let motionArtwork: Set<String> = [
        "k-music-pink", "k-compass-violet", "k-search-blue", "k-history-amber", "k-heart-rose",
        "k-download-teal", "k-settings-gray", "k-cloud-blue", "k-palette-purple", "k-puzzle-purple",
        "k-folder-blue", "k-sort-indigo", "k-grid-indigo", "k-rotate-cw-green", "k-sliders-indigo",
        "k-trash-red", "k-radio-tower-coral",
        // Colour variants Yingxia ships motion for, found
        // by the 2026-12-17 whole-project audit (the first
        // pass only scanned literal k- names and missed
        // SF Symbol -> Kubai mappings): server kind row
        // k-server-teal (MusicOwnSettings.swift:296),
        // account k-user-round-indigo
        // (SourcesLibraryView.swift:2400; SettingsView
        // .swift:730), extensions k-package-purple
        // (MusicOwnSettings.swift:294), hard drive
        // k-hard-drive-gray (SettingsView.swift:648,685),
        // list k-list-blue (SettingsView.swift:698).
        "k-server-teal", "k-user-round-indigo", "k-package-purple",
        "k-hard-drive-gray", "k-list-blue",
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
/// (App/SettingsView.swift:550-833), plus the motion
/// colour variant where Yingxia ships one for the same
/// glyph elsewhere (Jack 2026-12-17: icons Yingxia can
/// move must move in Aloha): history amber (More),
/// download teal (cache tab), server teal (kind row),
/// user-round indigo (account row), hard-drive gray
/// (externaldrive). Yingxia's own SettingsIcon is static
/// (SettingsView.swift:838-869); Aloha rows draw through
/// KubaiGlyph, so these loop like every motion artwork.
enum KubaiSymbols {
    static func artwork(_ symbol: String, tint: Color) -> String? {
        tinted[symbol]?[tint] ?? settings[symbol]
    }

    private static let tinted: [String: [Color: String]] = [
        "arrow.down.right.and.arrow.up.left": [.yellow: "k-minimize-yellow"],
        "arrow.up.arrow.down": [.teal: "k-arrow-up-down-teal"],
        "circle.dotted": [.indigo: "k-circle-indigo"],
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
        "circle.circle": "k-circle-dot-indigo",
        "circle.dotted": "k-circle-gray",
        "clock.arrow.circlepath": "k-history-amber",
        "cloud.fill": "k-cloud-blue",
        "doc.badge.plus": "k-file-plus-orange",
        "doc.on.doc": "k-copy-blue",
        "doc.text": "k-file-text-blue",
        "doc.text.magnifyingglass": "k-file-search-gray",
        "doc.zipper": "k-file-archive-orange",
        "externaldrive.badge.timemachine": "k-hard-drive-gray",
        "internaldrive": "k-hard-drive-gray",
        "folder": "k-folder-blue",
        "folder.fill": "k-folder-blue",
        "folder.badge.plus": "k-folder-blue",
        "globe": "k-globe-mint",
        "icloud.fill": "k-cloud-blue",
        // Yingxia SettingsView.swift:669-670
        "info.circle": "k-info-blue",
        "info.circle.fill": "k-info-blue",
        "link": "k-link-blue",
        "list.bullet.rectangle.fill": "k-scroll-blue",
        "music.note": "k-music-pink",
        "paintpalette.fill": "k-palette-purple",
        "person.crop.circle": "k-user-round-indigo",
        "person.crop.circle.fill": "k-user-round-indigo",
        "plus.circle.fill": "k-circle-plus-green",
        "puzzlepiece.extension.fill": "k-puzzle-purple",
        "server.rack": "k-server-teal",
        "square.and.arrow.down": "k-download-teal",
        "square.and.arrow.up": "k-share-blue",
        "square.grid.2x2": "k-grid-indigo",
        "square.grid.2x2.fill": "k-grid-indigo",
        "swatchpalette.fill": "k-paintbrush-purple",
        "text.badge.plus": "k-playlist-plus-teal",
        "textformat": "k-type-indigo",
        "trash": "k-trash-red",
        "wand.and.stars": "k-wand-purple",
        // Yingxia SettingsView.swift:560,563-564,588,641,
        // 664,698,710,714,735,758,778-781 rows Aloha draws
        // that the subset had missed (they showed SF).
        "arrow.down.circle": "k-download-teal",
        "arrow.up.arrow.down": "k-arrow-up-down-indigo",
        "arrow.up.to.line": "k-arrow-up-blue",
        "character.textbox": "k-file-code-blue",
        "dock.rectangle": "k-panel-bottom-gray",
        "gearshape": "k-settings-gray",
        "list.bullet": "k-list-blue",
        "music.note.list": "k-music-pink",
        "network": "k-network-indigo",
        "paintbrush.fill": "k-paintbrush-purple",
        "photo.on.rectangle": "k-images-indigo",
        "power": "k-power-green",
        "rectangle.on.rectangle": "k-copy-indigo",
        "slider.horizontal.3": "k-sliders-indigo",
        "slider.vertical.3": "k-sliders-indigo",
        "square.bottomhalf.filled": "k-panel-bottom-gray",
        "square.tophalf.filled": "k-app-window-gray",
        "waveform": "k-audio-lines-pink",
        "doc.fill": "k-file-plus-orange",
        "plus": "k-circle-plus-green",
        "trash.fill": "k-trash-red",
        "number": "k-hash-gray",
        "person": "k-user-gray",
        "shippingbox": "k-package-purple",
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
                       active: active && tint != .secondary,
                       enabled: tint != .secondary)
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

/// Yingxia `KubaiGlyph` artwork/frame strip
/// (App/SourcesLibraryView.swift:2287-2336 in Yingxia
/// 1.8.55; local clone App/SourcesLibraryView.swift:1880-1929),
/// with Jack's 2026-12-17 13:47 device correction applied:
/// Yingxia plays the strip only while its button is pressed
/// (`iconActive`, App/GlassKit.swift:839-847, published by
/// the Lift/SettingsCard styles), so on device the icon
/// moved once on long-press. Jack requires the icons to
/// animate continuously, so every artwork with a `-motion`
/// strip loops while visible, with no press/long-press
/// needed. `active`/`enabled` are kept for the existing
/// call sites but no longer gate the motion; dimmed rows
/// keep their grey/opacity at the call site and still move.
///
/// Performance: no per-icon Task/timer. All glyphs derive
/// their frame from the shared `TimelineView` animation
/// clock date (31 frames at 30 fps, Yingxia's strip rate),
/// so every visible icon is in step on one display-link
/// schedule. The timeline pauses when the glyph leaves the
/// screen, when the scene is not active, and under Reduce
/// Motion (static artwork then). Artwork without a motion
/// strip never enters a timeline.
struct KubaiGlyph: View {
    let name: String
    let side: CGFloat
    let active: Bool
    var enabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    private static let frames = 31
    private var hasMotion: Bool {
        IconStyle.motionArtwork.contains(name)
    }
    var body: some View {
        Group {
            if hasMotion && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                        paused: !visible || scenePhase != .active)) { context in
                    strip(frame: Self.frame(at: context.date))
                }
            } else {
                IconStyle.image(name).resizable().interpolation(.high).scaledToFit()
                    .frame(width: side, height: side)
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
    private func strip(frame: Int) -> some View {
        IconStyle.image(name + "-motion").resizable().interpolation(.high)
            .frame(width: side * CGFloat(Self.frames), height: side)
            .offset(x: -side * CGFloat(frame))
            .frame(width: side, height: side, alignment: .leading)
            .clipped()
    }
    private static func frame(at date: Date) -> Int {
        let tick = Int(date.timeIntervalSinceReferenceDate * 30)
        return ((tick % frames) + frames) % frames
    }
}

/// Plain row button that also publishes the press as
/// `iconActive`, the way Yingxia's Lift/SettingsCard styles
/// do (GlassKit.swift:997, SettingsDashboard.swift:109), so
/// a row's Kubai artwork plays while the whole row is
/// pressed, not only on a touch landing on the artwork.
struct KubaiRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.iconActive, configuration.isPressed)
    }
}

// MARK: - Kubai menu icons (Yingxia 1.8.52)
//
// Yingxia `App/MenuIcons.swift` (owner, 12-14), ported with
// its `m-` symbol assets (`App/Assets.xcassets/KubaiMenu`,
// custom symbols drawn from the `kubai-icons` line set, MIT)
// into `Resources/Kubai.xcassets`, which both targets carry.
// Trimmed to the symbols Aloha's menus actually use
// (Jack 2026-12-14, package size); the rest of Yingxia's
// set is not shipped. Two adaptations: the symbols load
// from the owning bundle
// (`IconStyle.bundle`, so the plugin framework renders too),
// and Jack's icon-style setting applies here as everywhere —
// the system style keeps SF Symbols in menus too.

/// Menu pictures in the Kubai line style (owner, 12-14): the app's ⋯, context and pull-down menus use Kubai line
/// icons instead of SF Symbols, the same family as the Kubai icons on the Sources page and in Settings.
///
/// Call sites keep naming the SF Symbol they always used (`Label(title, menuIcon: "trash")`), so this one table
/// decides the look: a name listed here draws the Kubai symbol `m-<kubai name>`, anything else stays the SF
/// Symbol. The `m-` assets (App/Assets.xcassets/KubaiMenu) are custom symbols drawn from the `kubai-icons` line
/// set (MIT, see ThirdPartyNotices.txt), so UIKit and AppKit size, tint and align them like system symbols in
/// menus; a plain picture would be drawn at its own size. Symbols without a fitting Kubai icon (Play Next,
/// Add to Up Next, unfavourite, unlock, ...) are left out on purpose and stay SF.
enum MenuIcon {
    static let kubai: [String: String] = [
        "antenna.radiowaves.left.and.right": "radio-tower",
        "arrow.clockwise": "rotate-cw",
        "arrow.down": "arrow-down",
        "arrow.down.circle": "circle-arrow-down",
        "arrow.down.circle.dotted": "download",
        "arrow.down.to.line": "arrow-down-to-line",
        "arrow.down.to.line.compact": "arrow-down-to-line",
        "arrow.up": "arrow-up",
        "arrow.up.to.line": "arrow-up-to-line",
        "arrow.up.arrow.down": "arrow-up-down",
        "arrowshape.turn.up.right": "forward",
        "character": "letters",
        "checkmark": "check",
        "checkmark.circle": "circle-check",
        "doc.on.doc": "copy",
        "film": "film",
        "heart": "heart",
        "info.circle": "info",
        "link": "link",
        "minus.circle": "circle-minus",
        "music.mic": "mic",
        "music.note": "music",
        "music.note.list": "playlist",
        "music.note.tv": "tv",
        "paintpalette": "palette",
        "pencil": "pencil",
        "person.badge.plus": "user-round-plus",
        "person.crop.circle.badge.plus": "user-round-plus",
        "photo": "image",
        "pin": "pin",
        "play": "play",
        "play.fill": "play",
        "play.rectangle": "rectangle-horizontal-play",
        "plus": "plus",
        "quote.bubble": "message-square-quote",
        "slider.vertical.3": "sliders-vertical",
        "square.and.arrow.up": "share",
        "square.grid.2x2": "layout-grid",
        "square.stack": "layers",
        "square.stack.3d.down.right": "layers",
        "star.slash": "star-off",
        "text.quote": "message-square-quote",
        "text.badge.plus": "list-plus",
        "text.magnifyingglass": "text-search",
        "timer": "timer",
        "timer.circle.fill": "timer",
        "trash": "trash",
        "tv": "tv",
        "waveform": "audio-waveform",
        "xmark": "x",
    ]

    /// The Kubai symbol for an SF Symbol name, or the SF Symbol itself when Kubai has no fitting icon
    /// (or the icon style is the system one).
    static func image(_ symbol: String) -> Image {
        guard UserDefaults.standard.string(forKey: IconStyle.key) != IconStyle.system.rawValue,
              let name = kubai[symbol] else { return Image(systemName: symbol) }
        // Through the UIImage: SwiftUI drops a custom symbol named by `Image(_:)` from menus it hands to UIKit as a
        // bar button's menu (a toolbar `Menu`, such as the RSS page's More), so those items showed no icon at all,
        // while SF Symbols and the same symbol as a UIImage show (iOS 17 and 27).
        if let image = UIImage(named: "m-" + name, in: IconStyle.bundle, compatibleWith: nil) {
            return Image(uiImage: image.withRenderingMode(.alwaysTemplate))
        }
        return Image(systemName: symbol)
    }

    /// The same for UIKit menus (UIAction / UIMenu images, e.g. the player's menus).
    static func uiImage(_ symbol: String) -> UIImage? {
        if UserDefaults.standard.string(forKey: IconStyle.key) != IconStyle.system.rawValue,
           let name = kubai[symbol],
           let image = UIImage(named: "m-" + name, in: IconStyle.bundle, compatibleWith: nil) { return image }
        return UIImage(systemName: symbol)
    }
}

extension Label where Title == Text, Icon == Image {
    /// A menu item's label: `menuIcon` is the SF Symbol name; ``MenuIcon`` draws its Kubai counterpart.
    init(_ titleKey: LocalizedStringKey, menuIcon symbol: String) {
        self.init { Text(titleKey) } icon: { MenuIcon.image(symbol) }
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, menuIcon symbol: String) {
        self.init { Text(title) } icon: { MenuIcon.image(symbol) }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init<S: StringProtocol>(_ title: S, menuIcon symbol: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, menuIcon: symbol) }
    }
}

extension Menu where Label == SwiftUI.Label<Text, Image> {
    init<S: StringProtocol>(_ title: S, menuIcon symbol: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label(title, menuIcon: symbol) }
    }
}

extension Toggle where Label == SwiftUI.Label<Text, Image> {
    init<S: StringProtocol>(_ title: S, menuIcon symbol: String, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { SwiftUI.Label(title, menuIcon: symbol) }
    }
}

extension Picker where Label == SwiftUI.Label<Text, Image> {
    init<S: StringProtocol>(_ title: S, menuIcon symbol: String, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.init(selection: selection, content: content) { SwiftUI.Label(title, menuIcon: symbol) }
    }
}
