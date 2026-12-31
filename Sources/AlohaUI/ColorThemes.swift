import SwiftUI
import UIKit
import AVFoundation

// MARK: - Colour themes (Yingxia `App/ColorThemes.swift`, GPL-3.0, adapted)
//
// Settings › Color Theme. A theme sets the plugin's own colours
// (the accent/tint, the page canvas, the panels on it); artwork and
// the player skins' own looks stay as they are. Classic is the
// plugin's original look, navy canvases with a neutral
// highlight (near-black in light, mid grey in dark), and it follows the colour theme
// on every page like every other theme (Jack 2026-12-11: Classic
// applying iOS-native colours anywhere is wrong — overriding
// Yingxia, where Classic does not tint chrome,
// `tintsChrome: current != .classic`, App/ColorThemes.swift:434).
// Custom takes a colour the user picks for each part of the window.
//
// Adaptations (the palette numbers are Yingxia's, verbatim):
// - iOS only: no macOS / tvOS branches, no TV surfaces in use.
// - No `ColorThemes` singleton on UserDefaults: the theme choice
//   and Custom's colours live in `PluginSettings` (host
//   preferences, `aloha.*` keys, like every other setting), so
//   they survive plugin updates and the store persists them.
// - The theme applies to the plugin's chrome — home, settings,
//   mini player tint — not to the Now Playing skins, which keep
//   Yingxia's fixed looks (forced dark, glass, studio, 3D stage).

extension Color {
    /// A colour that follows the current light/dark appearance
    /// (Yingxia `GlassKit`, GPL-3.0).
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }
}

/// A colour theme the plugin ships with (Yingxia `ColorTheme`,
/// verbatim cases and raw values).
enum ColorTheme: String, CaseIterable, Identifiable, Sendable {
    case classic = "Classic", violet = "Violet", ocean = "Ocean", lagoon = "Lagoon", forest = "Forest", amber = "Amber"
    case sunset = "Sunset", rose = "Rose", crimson = "Crimson", orchid = "Orchid", graphite = "Graphite"
    // Mixed: as in an editor theme, each part of the window in a colour of its own (title bar, sidebar, canvas, status
    // strip) and four colours for icons.
    case sunshineBeach = "SunshineBeach", watermelon = "Watermelon", tropical = "Tropical", sunsetSky = "SunsetSky"
    case mintLemonade = "MintLemonade", peachSoda = "PeachSoda", neonNight = "NeonNight", aurora = "Aurora"
    // Holidays: mixed themes with decorations of their own (FestivalOrnaments), worn by themselves while the holiday
    // lasts in Yingxia (Festivals), and there to pick any time (App/ColorThemes.swift:24-26).
    // Aloha ports the palettes and the background ornaments (Jack 2026-12-24: the Christmas
    // theme in Yingxia has snowflakes over the background, ours had none), and since
    // 2026-12-30 the auto-wear system and the launch celebration fall too
    // (`AlohaFestivals`, end of this file).
    case christmas = "Christmas", newYear = "NewYear", springFestival = "SpringFestival"
    case custom = "Custom"

    static let standard = ColorTheme.classic
    /// The themes the picker offers.
    static var choices: [ColorTheme] { allCases }
    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: L.string("Classic")
        case .violet: L.string("Violet")
        case .ocean: L.string("Ocean")
        case .lagoon: L.string("Lagoon")
        case .forest: L.string("Forest")
        case .amber: L.string("Amber")
        case .sunset: L.string("Sunset")
        case .rose: L.string("Rose")
        case .crimson: L.string("Crimson")
        case .orchid: L.string("Orchid")
        case .graphite: L.string("Graphite")
        case .sunshineBeach: L.string("Sunshine Beach")
        case .watermelon: L.string("Watermelon")
        case .tropical: L.string("Tropical")
        case .sunsetSky: L.string("Sunset Sky")
        case .mintLemonade: L.string("Mint Lemonade")
        case .peachSoda: L.string("Peach Soda")
        case .neonNight: L.string("Neon Night")
        case .aurora: L.string("Aurora")
        case .christmas: L.string("Christmas")
        case .newYear: L.string("New Year")
        case .springFestival: L.string("Spring Festival")
        case .custom: L.string("Custom")
        }
    }

    /// The theme's colours, made once (Custom's whenever its colours change).
    /// Custom has no entry in `all` — its palette is the live custom one, so this falls back to the
    /// uncustomised colours (Violet's, via `ThemePalette.custom`) rather than crashing. The picker
    /// renders a tile for every theme including Custom, so this must never be nil (1.0.34: tapping
    /// Settings › Color Theme crashed here on the Custom tile's force unwrap).
    var palette: ThemePalette { self == .custom ? ThemePalette.custom([:]) : ThemePalette.all[self]! }

    /// The holiday whose decorations the theme draws over page backgrounds; nil for the everyday themes
    /// (Yingxia App/ColorThemes.swift:71-79, where the style is `FestivalFeed.Style`,
    /// Sources/TVCore/FestivalFeed.swift:66-67).
    var festival: FestivalStyle? {
        switch self {
        case .christmas: .christmas
        case .newYear: .newYear
        case .springFestival: .springFestival
        default: nil
        }
    }
}

/// A holiday theme's ornament style (Yingxia `FestivalFeed.Style`,
/// Sources/TVCore/FestivalFeed.swift:66-67; raw values verbatim, they seed the scatter).
enum FestivalStyle: String, CaseIterable, Sendable {
    case christmas, newYear, springFestival

    /// The theme wearing this style (Yingxia `ColorTheme.init(_:)`, App/ColorThemes.swift:81-88).
    var theme: ColorTheme {
        switch self {
        case .christmas: .christmas
        case .newYear: .newYear
        case .springFestival: .springFestival
        }
    }
}

/// One theme's colours, light and dark (Yingxia `ThemePalette`,
/// verbatim).
struct ThemePalette: Sendable {
    /// Selection, prominent actions and progress, and the label colour on it.
    var accentLight: Color, accentDark: Color
    var onAccentLight: Color, onAccentDark: Color
    /// The page canvas (Backdrop) and the panels on it (Surface, settings rows).
    var backdropLight: Color, backdropDark: Color
    var surfaceLight: Color, surfaceDark: Color
    /// Apple TV, always dark: tiles and the raised, focused version of them (TVStyle). Unused in the plugin.
    var tvSurface: Color, tvRaised: Color
    /// The same, following the appearance; settings rows, white on light pages; the canvas and the panels.
    let accent: Color, onAccent: Color, canvas: Color, panel: Color
    var rowFill: Color
    /// A mixed theme's colours for each part of the window; nil in one-colour themes.
    var regions: ThemeRegions? = nil

    init(accentLight: Color, accentDark: Color, onAccentLight: Color, onAccentDark: Color, backdropLight: Color, backdropDark: Color,
         surfaceLight: Color, surfaceDark: Color, tvSurface: Color, tvRaised: Color) {
        (self.accentLight, self.accentDark, self.onAccentLight, self.onAccentDark) = (accentLight, accentDark, onAccentLight, onAccentDark)
        (self.backdropLight, self.backdropDark, self.surfaceLight, self.surfaceDark) = (backdropLight, backdropDark, surfaceLight, surfaceDark)
        (self.tvSurface, self.tvRaised) = (tvSurface, tvRaised)
        accent = Color(light: accentLight, dark: accentDark)
        onAccent = Color(light: onAccentLight, dark: onAccentDark)
        rowFill = Color(light: .white, dark: surfaceDark)
        canvas = Color(light: backdropLight, dark: backdropDark)
        panel = Color(light: surfaceLight, dark: surfaceDark)
    }

    /// A theme around one hue: canvases tinted with it, as Classic's navy is (`tint` 1; 0 gives greys), and a highlight
    /// that is deep on light pages and light on dark ones, so labels on it are white and near-black.
    static func hued(_ hue: Double, tint: Double = 1, light: Color, dark: Color, onLight: Color = .white,
                     onDark: Color = Color(white: 0.06)) -> ThemePalette {
        let h = hue / 360
        return ThemePalette(accentLight: light, accentDark: dark, onAccentLight: onLight, onAccentDark: onDark,
                            backdropLight: Color(hue: h, saturation: 0.07 * tint, brightness: 0.98),
                            backdropDark: Color(hue: h, saturation: 0.8 * tint, brightness: 0.12),
                            surfaceLight: Color(hue: h, saturation: 0.13 * tint, brightness: 0.95),
                            surfaceDark: Color(hue: h, saturation: 0.62 * tint, brightness: 0.23),
                            tvSurface: Color(hue: h, saturation: 0.6 * tint, brightness: 0.25),
                            tvRaised: Color(hue: h, saturation: 0.55 * tint, brightness: 0.33))
    }

    /// A mixed theme, coloured the way an editor theme colours its title bar, side bar, status bar and editor apart: a
    /// canvas running through the `canvas` hues, panels in the middle one, a sidebar and a title bar in hues of their own,
    /// a status strip, and four `decor` colours for icons in place of the app icon's cyan, indigo, teal and amber.
    static func mixed(canvas: [Double], sidebar: [Double], title: Double, status: Color, onStatus: Color = .white,
                      decor: [Color], light: Color, dark: Color, onLight: Color = .white,
                      onDark: Color = Color(white: 0.06)) -> ThemePalette {
        func tone(_ hue: Double, _ saturation: Double, _ brightness: Double) -> Color {
            Color(hue: hue / 360, saturation: saturation, brightness: brightness)
        }
        let middle = canvas[canvas.count / 2]
        var palette = ThemePalette(accentLight: light, accentDark: dark, onAccentLight: onLight, onAccentDark: onDark,
                                   backdropLight: tone(canvas[0], 0.2, 0.97), backdropDark: tone(canvas[0], 0.62, 0.24),
                                   surfaceLight: tone(middle, 0.1, 0.995), surfaceDark: tone(middle, 0.5, 0.29),
                                   tvSurface: tone(middle, 0.55, 0.27), tvRaised: tone(middle, 0.5, 0.36))
        let deeper = decor.map { ThemeRGB($0).mixed(with: ThemeRGB(0, 0, 0), by: 0.18).color }
        palette.regions = ThemeRegions(canvasLight: canvas.map { tone($0, 0.2, 0.97) }, canvasDark: canvas.map { tone($0, 0.62, 0.24) },
                                       sidebarLight: sidebar.map { tone($0, 0.3, 0.93) }, sidebarDark: sidebar.map { tone($0, 0.7, 0.16) },
                                       titleBarLight: tone(title, 0.42, 0.9), titleBarDark: tone(title, 0.78, 0.21),
                                       status: status, onStatus: onStatus,
                                       // Icons a little deeper on light pages, so a lemon or sand one still reads on a pale sidebar.
                                       decorLight: deeper, decorDark: decor)
        return palette
    }

    /// Custom: each element in exactly the colour picked for it, the same in light and dark mode (the app takes the
    /// appearance that suits the page background, see `PluginSettings.customScheme`).
    static func custom(_ colors: [CustomThemeElement: ThemeRGB]) -> ThemePalette {
        func rgb(_ element: CustomThemeElement) -> ThemeRGB { colors[element] ?? element.fallback }
        func color(_ element: CustomThemeElement) -> Color { rgb(element).color }
        func label(on element: CustomThemeElement) -> Color { rgb(element).luminance > 0.18 ? Color(white: 0.06) : .white }
        let highlight = color(.highlight), panel = color(.panel), top = color(.canvasTop)
        var palette = ThemePalette(accentLight: highlight, accentDark: highlight, onAccentLight: label(on: .highlight),
                                   onAccentDark: label(on: .highlight), backdropLight: top, backdropDark: top,
                                   surfaceLight: panel, surfaceDark: panel, tvSurface: panel, tvRaised: panel)
        palette.rowFill = panel
        let canvas = [top, color(.canvasBottom)], sidebar = [color(.sidebar), color(.sidebar)]
        let icons = [color(.icon1), color(.icon2), color(.icon3), color(.icon4)]
        palette.regions = ThemeRegions(canvasLight: canvas, canvasDark: canvas, sidebarLight: sidebar, sidebarDark: sidebar,
                                       titleBarLight: color(.titleBar), titleBarDark: color(.titleBar),
                                       status: color(.statusBar), onStatus: label(on: .statusBar), decorLight: icons, decorDark: icons)
        return palette
    }

    /// This theme's colours as Custom's elements, as they look in light or dark mode: a starting point for Custom.
    func customElements(dark: Bool) -> [CustomThemeElement: ThemeRGB] {
        let accent = dark ? accentDark : accentLight
        let canvas = regions.map { dark ? $0.canvasDark : $0.canvasLight } ?? [dark ? backdropDark : backdropLight]
        // One-colour themes draw settings rows white on light pages.
        let panel = dark ? surfaceDark : (regions == nil ? Color.white : surfaceLight)
        let sidebar = regions.map { (dark ? $0.sidebarDark : $0.sidebarLight)[0] } ?? (dark ? surfaceDark : surfaceLight)
        let title = regions.map { dark ? $0.titleBarDark : $0.titleBarLight } ?? canvas[0]
        let icons = regions.map { dark ? $0.decorDark : $0.decorLight } ?? ThemeRegions.standardDecor
        let colors: [(CustomThemeElement, Color)] = [
            (.highlight, accent), (.canvasTop, canvas[0]), (.canvasBottom, canvas[canvas.count - 1]), (.panel, panel),
            (.sidebar, sidebar), (.titleBar, title), (.statusBar, regions?.status ?? accent),
            (.icon1, icons[0]), (.icon2, icons[1]), (.icon3, icons[2]), (.icon4, icons[3]),
        ]
        return Dictionary(uniqueKeysWithValues: colors.map { ($0.0, ThemeRGB($0.1)) })
    }

    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color { Color(red: red, green: green, blue: blue) }

    static let all: [ColorTheme: ThemePalette] = [
        // The original colours (before themes): a navy canvas. Light accent is Yingxia's
        // neutral near-black (white 0.12, App/ColorThemes.swift:172) — correct as is
        // (Jack 2026-12-11). Yingxia's dark accent is near-white (0.92) because Classic
        // there keeps the system's chrome and controls (tintsChrome, :434;
        // settingsSwitch/systemAccent, App/SettingsView.swift:1011-1017,217-224), so the
        // grey never tints a switch; here Classic follows the colour theme like every
        // other theme (Jack 2026-12-11), and near-white on a switch hid on/off in dark
        // mode. The dark highlight therefore stays Classic's neutral grey, just darkened
        // (Jack 2026-12-11: not navy blue, not system blue — darken the near-white a
        // bit): white 0.55 gives the white switch thumb ~3.4:1 contrast and stands
        // clearly off the dark navy canvas/surface, while still reading as the neutral
        // highlight. onAccentDark near-black keeps ~4.4:1 on it.
        .classic: ThemePalette(accentLight: Color(white: 0.12),
                               accentDark: Color(white: 0.55),
                               onAccentLight: .white, onAccentDark: Color(white: 0.06),
                               backdropLight: Color(red: 0.955, green: 0.965, blue: 0.985), backdropDark: Color(red: 0.020, green: 0.035, blue: 0.090),
                               surfaceLight: Color(red: 0.915, green: 0.935, blue: 0.965), surfaceDark: Color(red: 0.075, green: 0.105, blue: 0.19),
                               tvSurface: Color(red: 0.09, green: 0.125, blue: 0.22), tvRaised: Color(red: 0.13, green: 0.175, blue: 0.29)),
        // The purple of the app's icon (Pocket).
        .violet: hued(246, light: Color(red: 0.40, green: 0.33, blue: 0.95), dark: Color(red: 0.68, green: 0.62, blue: 1.0)),
        .ocean: hued(212, light: Color(red: 0.07, green: 0.45, blue: 0.86), dark: Color(red: 0.45, green: 0.72, blue: 1.0)),
        .lagoon: hued(180, light: Color(red: 0.0, green: 0.53, blue: 0.52), dark: Color(red: 0.35, green: 0.86, blue: 0.82)),
        .forest: hued(145, light: Color(red: 0.12, green: 0.52, blue: 0.30), dark: Color(red: 0.45, green: 0.84, blue: 0.58)),
        .amber: hued(40, light: Color(red: 0.66, green: 0.42, blue: 0.0), dark: Color(red: 1.0, green: 0.77, blue: 0.32)),
        .sunset: hued(20, light: Color(red: 0.82, green: 0.34, blue: 0.10), dark: Color(red: 1.0, green: 0.62, blue: 0.40)),
        .rose: hued(335, light: Color(red: 0.82, green: 0.22, blue: 0.50), dark: Color(red: 1.0, green: 0.56, blue: 0.75)),
        .crimson: hued(356, light: Color(red: 0.76, green: 0.15, blue: 0.20), dark: Color(red: 1.0, green: 0.46, blue: 0.46)),
        .orchid: hued(285, light: Color(red: 0.60, green: 0.26, blue: 0.80), dark: Color(red: 0.84, green: 0.63, blue: 1.0)),
        // Sea, surf and sand under a coral strip, with the sun as the highlight.
        .sunshineBeach: mixed(canvas: [200, 180, 32], sidebar: [205, 192], title: 40, status: Color(red: 1.0, green: 0.45, blue: 0.32),
                              decor: [rgb(0.20, 0.78, 0.86), rgb(0.22, 0.52, 0.96), rgb(1.0, 0.46, 0.36), rgb(1.0, 0.78, 0.22)],
                              light: rgb(0.88, 0.40, 0.16), dark: rgb(1.0, 0.72, 0.28)),
        // Pink flesh on the canvas, a green-rind sidebar and title bar, red highlight.
        .watermelon: mixed(canvas: [345, 355, 95], sidebar: [150, 135], title: 140, status: Color(red: 0.88, green: 0.22, blue: 0.34),
                           decor: [rgb(1.0, 0.42, 0.52), rgb(0.16, 0.66, 0.42), rgb(0.58, 0.86, 0.34), rgb(1.0, 0.66, 0.72)],
                           light: rgb(0.85, 0.22, 0.33), dark: rgb(1.0, 0.48, 0.54)),
        // Lagoon, palm and mango, a hibiscus title bar and strip.
        .tropical: mixed(canvas: [175, 130, 40], sidebar: [170, 158], title: 330, status: Color(red: 0.92, green: 0.24, blue: 0.52),
                         decor: [rgb(0.10, 0.80, 0.78), rgb(1.0, 0.36, 0.60), rgb(0.32, 0.80, 0.40), rgb(1.0, 0.70, 0.20)],
                         light: rgb(0.85, 0.13, 0.42), dark: rgb(1.0, 0.45, 0.66)),
        // Indigo dusk through violet into the orange glow, with gold.
        .sunsetSky: mixed(canvas: [248, 292, 18], sidebar: [255, 272], title: 235, status: Color(red: 1.0, green: 0.52, blue: 0.20),
                          decor: [rgb(0.96, 0.38, 0.70), rgb(0.62, 0.48, 1.0), rgb(1.0, 0.52, 0.28), rgb(1.0, 0.80, 0.30)],
                          light: rgb(0.76, 0.47, 0.0), dark: rgb(1.0, 0.76, 0.30)),
        // Mint, lime and lemon, a lemon title bar, a mint strip.
        .mintLemonade: mixed(canvas: [160, 95, 55], sidebar: [165, 150], title: 55, status: Color(red: 0.08, green: 0.66, blue: 0.52),
                             decor: [rgb(0.30, 0.84, 0.66), rgb(0.36, 0.68, 1.0), rgb(0.60, 0.84, 0.24), rgb(1.0, 0.84, 0.20)],
                             light: rgb(0.04, 0.56, 0.48), dark: rgb(0.44, 0.89, 0.78)),
        // Peach and pink fizz on soda blue.
        .peachSoda: mixed(canvas: [22, 350, 190], sidebar: [192, 202], title: 20, status: Color(red: 0.94, green: 0.40, blue: 0.54),
                          decor: [rgb(0.32, 0.80, 0.90), rgb(1.0, 0.50, 0.64), rgb(1.0, 0.64, 0.44), rgb(1.0, 0.84, 0.46)],
                          light: rgb(0.87, 0.33, 0.45), dark: rgb(1.0, 0.62, 0.68)),
        // Synth-wave neon: deep purples, hot pink highlight, a cyan strip.
        .neonNight: mixed(canvas: [262, 288, 318], sidebar: [252, 268], title: 244, status: Color(red: 0.10, green: 0.82, blue: 0.92),
                          onStatus: Color(white: 0.06),
                          decor: [rgb(0.22, 0.90, 1.0), rgb(0.70, 0.46, 1.0), rgb(1.0, 0.30, 0.70), rgb(1.0, 0.90, 0.30)],
                          light: rgb(0.85, 0.15, 0.55), dark: rgb(1.0, 0.45, 0.80)),
        // Polar night lit green and violet.
        .aurora: mixed(canvas: [218, 192, 150], sidebar: [222, 232], title: 210, status: Color(red: 0.30, green: 0.86, blue: 0.60),
                       onStatus: Color(white: 0.06),
                       decor: [rgb(0.36, 0.90, 0.62), rgb(0.66, 0.52, 1.0), rgb(0.22, 0.80, 0.86), rgb(1.0, 0.52, 0.76)],
                       light: rgb(0.10, 0.55, 0.45), dark: rgb(0.45, 0.95, 0.70)),
        // Pine and holly with gold: a green canvas warming to berry red, a red title bar, a gold strip.
        .christmas: mixed(canvas: [152, 140, 354], sidebar: [150, 140], title: 354, status: Color(red: 0.95, green: 0.74, blue: 0.28),
                          onStatus: Color(white: 0.06),
                          decor: [rgb(0.94, 0.26, 0.30), rgb(0.24, 0.74, 0.46), rgb(1.0, 0.80, 0.32), rgb(0.62, 0.86, 1.0)],
                          light: rgb(0.75, 0.12, 0.17), dark: rgb(1.0, 0.47, 0.47)),
        // Midnight into violet, lit with champagne gold.
        .newYear: mixed(canvas: [232, 255, 285], sidebar: [235, 250], title: 228, status: Color(red: 1.0, green: 0.80, blue: 0.36),
                        onStatus: Color(white: 0.06),
                        decor: [rgb(1.0, 0.80, 0.32), rgb(1.0, 0.46, 0.70), rgb(0.66, 0.54, 1.0), rgb(0.36, 0.84, 1.0)],
                        light: rgb(0.70, 0.46, 0.0), dark: rgb(1.0, 0.82, 0.40)),
        // Lantern red to amber, with gold.
        .springFestival: mixed(canvas: [356, 8, 30], sidebar: [355, 5], title: 0, status: Color(red: 1.0, green: 0.78, blue: 0.26),
                               onStatus: Color(white: 0.06),
                               decor: [rgb(0.96, 0.24, 0.24), rgb(1.0, 0.78, 0.26), rgb(1.0, 0.52, 0.24), rgb(1.0, 0.50, 0.60)],
                               light: rgb(0.78, 0.10, 0.12), dark: rgb(1.0, 0.78, 0.32)),
        // Neutral greys with no tint, and a near-black canvas.
        .graphite: ThemePalette(accentLight: Color(white: 0.12), accentDark: Color(white: 0.92), onAccentLight: .white, onAccentDark: Color(white: 0.06),
                                backdropLight: Color(white: 0.965), backdropDark: Color(white: 0.02),
                                surfaceLight: Color(white: 0.92), surfaceDark: Color(white: 0.11),
                                tvSurface: Color(white: 0.13), tvRaised: Color(white: 0.19)),
    ]
}

/// A mixed theme's colours for the parts of the window an editor theme colours apart (see `ThemePalette.mixed`), and
/// Custom's (Yingxia `ThemeRegions`, verbatim).
struct ThemeRegions: Sendable {
    /// The app icon's cyan, indigo, teal and amber: the icon colours of every other theme.
    static let standardDecor = [Color(red: 0.30, green: 0.78, blue: 1.0), Color(red: 0.42, green: 0.50, blue: 1.0),
                                Color(red: 0.20, green: 0.84, blue: 0.80), Color(red: 1.0, green: 0.76, blue: 0.30)]
    /// The canvas, light and dark, from the top leading corner to the bottom trailing one.
    let canvasLight: [Color], canvasDark: [Color]
    /// The Mac sidebar, top to bottom (unused in the plugin).
    let sidebarLight: [Color], sidebarDark: [Color]
    /// The band under the Mac window's toolbar (unused in the plugin).
    let titleBarLight: Color, titleBarDark: Color
    /// The strip at the foot of the Mac sidebar, and its label colour (unused in the plugin).
    let status: Color, onStatus: Color
    /// Icons and decoration: this theme's Brand.cyan, .indigo, .teal and .amber.
    let decorLight: [Color], decorDark: [Color]
    /// The title bar and icon colours, following the appearance.
    let titleBar: Color, decor: [Color]

    init(canvasLight: [Color], canvasDark: [Color], sidebarLight: [Color], sidebarDark: [Color], titleBarLight: Color,
         titleBarDark: Color, status: Color, onStatus: Color, decorLight: [Color], decorDark: [Color]) {
        (self.canvasLight, self.canvasDark, self.sidebarLight, self.sidebarDark) = (canvasLight, canvasDark, sidebarLight, sidebarDark)
        (self.titleBarLight, self.titleBarDark, self.status, self.onStatus) = (titleBarLight, titleBarDark, status, onStatus)
        (self.decorLight, self.decorDark) = (decorLight, decorDark)
        titleBar = Color(light: titleBarLight, dark: titleBarDark)
        decor = zip(decorLight, decorDark).map { Color(light: $0, dark: $1) }
    }
}

/// One part of the window whose colour Custom lets the user pick (Yingxia `CustomThemeElement`, verbatim).
enum CustomThemeElement: String, CaseIterable, Identifiable, Sendable {
    case highlight, canvasTop, canvasBottom, panel, sidebar, titleBar, statusBar, icon1, icon2, icon3, icon4

    var id: String { rawValue }
    /// The elements this device draws: the sidebar, its status strip and the title bar are the Mac's.
    static var editable: [CustomThemeElement] {
        allCases.filter { ![.sidebar, .titleBar, .statusBar].contains($0) }
    }

    var title: String {
        switch self {
        case .highlight: L.string("Highlight")
        case .canvasTop: L.string("Page Background, Top")
        case .canvasBottom: L.string("Page Background, Bottom")
        case .panel: L.string("Cards and Rows")
        case .sidebar: L.string("Sidebar")
        case .titleBar: L.string("Title Bar")
        case .statusBar: L.string("Status Bar")
        case .icon1: String(format: L.string("Icon Color %@"), "1")
        case .icon2: String(format: L.string("Icon Color %@"), "2")
        case .icon3: String(format: L.string("Icon Color %@"), "3")
        case .icon4: String(format: L.string("Icon Color %@"), "4")
        }
    }

    var detail: String {
        switch self {
        case .highlight: L.string("Selections, buttons and progress")
        case .canvasTop: L.string("Where the page background starts, at the top left")
        case .canvasBottom: L.string("Where it ends, at the bottom right. Pick the same color for a flat background.")
        case .panel: L.string("Cards, lists and settings rows")
        case .sidebar: L.string("Behind the sections on the left")
        case .titleBar: L.string("The band under the window's toolbar")
        case .statusBar: L.string("The version strip at the foot of the sidebar")
        case .icon1, .icon2, .icon3, .icon4: L.string("Section icons, settings icons and tiles")
        }
    }

    var symbol: String {
        switch self {
        case .highlight: "paintbrush.fill"
        case .canvasTop: "square.tophalf.filled"
        case .canvasBottom: "square.bottomhalf.filled"
        case .panel: "rectangle.on.rectangle"
        case .sidebar: "sidebar.left"
        case .titleBar: "macwindow"
        case .statusBar: "rectangle.bottomthird.inset.filled"
        case .icon1, .icon2, .icon3, .icon4: "paintpalette.fill"
        }
    }

    /// Until the user picks it: Violet's colour in dark mode.
    var fallback: ThemeRGB { Self.fallbacks[self] ?? ThemeRGB(0.5, 0.5, 0.5) }
    private static let fallbacks = ThemePalette.all[.violet]!.customElements(dark: true)
}

/// An sRGB colour as three numbers, for Custom's colours: saved as "r g b" (Yingxia `ThemeRGB`, verbatim).
struct ThemeRGB: Equatable, Sendable {
    var red: Double, green: Double, blue: Double
    init(_ red: Double, _ green: Double, _ blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }
    init?(saved: String?) {
        let parts = (saved ?? "").split(separator: " ").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        self.init(parts[0], parts[1], parts[2])
    }
    init(_ color: Color) {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(Double(r), Double(g), Double(b))
        (red, green, blue) = (min(max(red, 0), 1), min(max(green, 0), 1), min(max(blue, 0), 1))
    }
    var saved: String { "\(red) \(green) \(blue)" }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    /// Relative luminance (WCAG).
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
    /// Hue (0..<1), saturation and brightness.
    var hsb: (Double, Double, Double) {
        let high = max(red, green, blue), low = min(red, green, blue), range = high - low
        guard range > 0 else { return (0, 0, high) }
        var hue: Double
        if high == red { hue = (green - blue) / range } else if high == green { hue = 2 + (blue - red) / range } else { hue = 4 + (red - green) / range }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, range / high, high)
    }
    func mixed(with other: ThemeRGB, by fraction: Double) -> ThemeRGB {
        ThemeRGB(red + (other.red - red) * fraction, green + (other.green - green) * fraction, blue + (other.blue - blue) * fraction)
    }
}

// MARK: - The theme in use, read from PluginSettings

extension PluginSettings {
    /// The theme the viewer picked; an unknown stored raw
    /// value falls back to Classic, the original look.
    var chosenTheme: ColorTheme { ColorTheme(rawValue: colorTheme) ?? .classic }
    /// The theme in use: a holiday's while the app wears one,
    /// else the viewer's own (Yingxia `ColorThemes.current`,
    /// App/ColorThemes.swift:407).
    var theme: ColorTheme { AlohaFestivals.shared.wornTheme ?? chosenTheme }
    /// Custom's colours by element, as picked; the rest are
    /// Violet's (via `CustomThemeElement.fallback`).
    var customThemeElements: [CustomThemeElement: ThemeRGB] {
        Dictionary(uniqueKeysWithValues: customThemeColors.compactMap { key, value in
            CustomThemeElement(rawValue: key).flatMap { element in ThemeRGB(saved: value).map { (element, $0) } }
        })
    }
    /// The theme's palette: Custom's whenever its colours change.
    var themePalette: ThemePalette { theme == .custom ? ThemePalette.custom(customThemeElements) : theme.palette }
    /// The theme's highlight: the app's tint, from the palette
    /// for every theme including Classic (1.0.125, Jack
    /// 2026-12-11: Classic is not iOS-native on any page; it
    /// follows the colour theme like the other themes). This
    /// overrides Yingxia, where Classic keeps the system accent
    /// (`tintsChrome`, App/ColorThemes.swift:434). Classic's
    /// light accent is Yingxia's neutral near-black (correct,
    /// unchanged); its dark accent is the neutral grey darkened to
    /// white 0.55 (1.0.126, Jack: not navy — darken the near-white).
    var themeAccent: Color { themePalette.accent }
    /// The theme's page canvas.
    var themeCanvas: Color { themePalette.canvas }
    /// The theme's panel colour.
    var themePanel: Color { themePalette.panel }
    /// Failure and warning text (Yingxia `Brand.amber`): a mixed
    /// theme's fourth decor colour, otherwise the standard amber
    /// (golden 1.0/0.76/0.30), light and dark.
    var themeAmber: Color {
        let regions = themePalette.regions
        let light = regions?.decorLight[3] ?? ThemeRegions.standardDecor[3]
        let dark = regions?.decorDark[3] ?? ThemeRegions.standardDecor[3]
        return Color(light: light, dark: dark)
    }
    /// The downloads glyph tint (Yingxia `Brand.teal`): a
    /// mixed theme's third decor colour, otherwise the
    /// standard teal (0.20/0.84/0.80), light and dark —
    /// the same pattern as `themeAmber` (fourth decor).
    /// Used by the home downloads link row
    /// (`SectionGlyph(section: .downloads)`).
    var themeTeal: Color {
        let regions = themePalette.regions
        let light = regions?.decorLight[2] ?? ThemeRegions.standardDecor[2]
        let dark = regions?.decorDark[2] ?? ThemeRegions.standardDecor[2]
        return Color(light: light, dark: dark)
    }
    /// The empty-state disc tint (Yingxia `Brand.cyan`):
    /// a mixed theme's first decor colour, otherwise the
    /// standard cyan (0.30/0.78/1.0), light and dark — the
    /// same pattern as `themeAmber` / `themeTeal`.
    /// `StateTone.neutral`'s tint (`StateViews.swift:17`).
    var themeCyan: Color {
        let regions = themePalette.regions
        let light = regions?.decorLight[0] ?? ThemeRegions.standardDecor[0]
        let dark = regions?.decorDark[0] ?? ThemeRegions.standardDecor[0]
        return Color(light: light, dark: dark)
    }
    /// The second decor colour (Yingxia `Brand.indigo`): a
    /// mixed theme's second decor colour, otherwise the
    /// standard indigo (0.42/0.50/1.0), light and dark —
    /// the same pattern as `themeAmber` / `themeTeal`.
    /// Used by the Play Order rows' monogram tiles
    /// (Yingxia `MonogramIcon`, App/SitesView.swift:1436).
    var themeIndigo: Color {
        let regions = themePalette.regions
        let light = regions?.decorLight[1] ?? ThemeRegions.standardDecor[1]
        let dark = regions?.decorDark[1] ?? ThemeRegions.standardDecor[1]
        return Color(light: light, dark: dark)
    }
    /// Settings rows on the theme canvas (Yingxia
    /// `SettingsStyle.rowFill`): white on light pages, the
    /// theme's panel in dark mode.
    var themeRowFill: Color { themePalette.rowFill }
    /// Custom's colours are the same in light and dark mode, so
    /// the plugin takes the appearance whose text reads on its
    /// page background; every other theme follows the system.
    var customScheme: ColorScheme? {
        guard theme == .custom else { return nil }
        let top = customThemeColors[CustomThemeElement.canvasTop.rawValue].flatMap(ThemeRGB.init(saved:)) ?? CustomThemeElement.canvasTop.fallback
        let bottom = customThemeColors[CustomThemeElement.canvasBottom.rawValue].flatMap(ThemeRGB.init(saved:)) ?? CustomThemeElement.canvasBottom.fallback
        return (top.luminance + bottom.luminance) / 2 > 0.18 ? .light : .dark
    }
}

/// The root appearance (Yingxia `ColorThemes.swift:425-428`,
/// the same resolution the app root applies in
/// `AlohaApp`): Custom's scheme wins, else the appearance
/// pick, else the system's. Applied at the plugin root
/// (`AlohaRootView`) and the host settings entry
/// (`SettingsView` non-embedded) — `customScheme` was
/// computed but never applied there, so a dark Custom
/// canvas under a light system kept black navigation
/// titles and text on the dark ground (Jack 2026-12-19);
/// the appearance pick likewise reached no plugin root.
/// Observes the store so a theme picked in Settings
/// recolours the titles at once.
struct AlohaResolvedColorScheme: ViewModifier {
    @ObservedObject var settingsStore: PluginSettingsStore
    @AppStorage("aloha.appearance") private var appearance = "system"

    func body(content: Content) -> some View {
        content.preferredColorScheme(
            settingsStore.settings.customScheme
                ?? (appearance == "light" ? .light
                    : appearance == "dark" ? .dark : nil))
    }
}


/// iPhone Duo layout spec (Jack 2026-12-25): page
/// content and detail lists live in the safe-area
/// interface, clear of the auxiliary rail; a
/// full-screen cover extends under the rail, and
/// horizontal-scrolling content may fill the whole
/// screen. Applied to a horizontal shelf, this
/// expands its viewport to both window edges (under
/// the rail, whichever side rotation puts it on)
/// while scroll-content margins equal to the window
/// side insets keep the first card clear of the rail
/// at rest and let the last card scroll clear of it.
/// Synchronous system safe-area handling only: no
/// self-measured width is stored, so nothing feeds
/// back into the page column width (the cover/column
/// growth Jack reported 2026-12-25 came from that).
struct AlohaDuoFullBleedHorizontal: ViewModifier {
    /// Observed, not read once off the window: the old
    /// body read `window.safeAreaInsets` with nothing
    /// invalidating it, so a rotation that re-evaluated
    /// the shelf mid-animation (insets still the old
    /// orientation's) left the landscape rail inset as
    /// the portrait leading margin — every horizontal
    /// shelf shifted right and narrowed until some
    /// unrelated state change re-ran the body, which is
    /// the recommend page changing layout back and
    /// forth on rotation (Jack 2026-12-31 video).
    /// AlohaLandscapeState republishes the live window
    /// insets after orientation settles (refreshSoon),
    /// so the margins follow the current form.
    @ObservedObject private var landscape = AlohaLandscapeState.shared

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.container, edges: .horizontal)
            .contentMargins(.leading, landscape.windowSafeLeft, for: .scrollContent)
            .contentMargins(.trailing, landscape.windowSafeRight, for: .scrollContent)
            .onAppear { landscape.refresh() }
    }
}

extension View {
    func alohaDuoFullBleedHorizontal() -> some View {
        modifier(AlohaDuoFullBleedHorizontal())
    }

    func alohaResolvedColorScheme(settingsStore: PluginSettingsStore) -> some View {
        modifier(AlohaResolvedColorScheme(settingsStore: settingsStore))
    }

    /// No navigation-bar background strip (Jack
    /// 2026-12-24: every page's top bar, the artist
    /// page's translucent title strip in his
    /// screenshot, should go; back button and title
    /// stay). Coda's recipe verbatim in shape
    /// (`compatHiddenToolbarBackground`,
    /// DesignSystem/Theme.swift:229-242):
    /// `toolbarBackgroundVisibility` is iOS 18+, so
    /// iOS 17 falls back to `toolbarBackground`.
    /// Coda scopes it `.automatic` on its FM page
    /// (Features/Pages/FMView.swift:23); Aloha scopes
    /// `.navigationBar` so the tab bar keeps its
    /// ground. Applied on every page that sets a
    /// navigation title (Jack 2026-12-25, build 574:
    /// the strip was still on every page — the root
    /// appearance probe in `AlohaWindowGround` does
    /// not reach SwiftUI's bar on iOS 26+, and a
    /// toolbar-background preference only reaches
    /// the bar from the page currently showing, so
    /// root-applied it never reaches pushed pages).
    /// On iOS 26 the scroll-edge effect is hidden
    /// too: it paints its own material strip under
    /// the bar even with the toolbar background
    /// hidden. The bar's title text is gone too
    /// (Jack 2026-12-25, build 576: remove the top
    /// title entirely, not only its background) —
    /// every page sets an empty navigation title,
    /// so only the back button and toolbar items
    /// remain in the bar. That is only the
    /// collapsing bar title: a page's own large
    /// title stays in its content
    /// (`AlohaPageLargeTitle`, Jack 2026-12-25
    /// correction — DR had emptied the five
    /// large-title pages along with the bar).
    @ViewBuilder
    func alohaHiddenNavigationBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .scrollEdgeEffectHidden(true, for: .top)
        } else if #available(iOS 18.0, *) {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        } else {
            toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

/// A page's in-content large title (Jack 2026-12-25:
/// only the collapsing title bar goes, the page's
/// large title does not). Coda's own form is
/// `AppTabRootTitleHeader`
/// (Features/Shared/AppNavigationBarBackground.swift:
/// 75-101): first in the scrolling content,
/// `.largeTitle.bold()` (DesignSystem/Theme.swift:74),
/// one line, minimumScaleFactor 0.6, header trait,
/// 12pt gap below (:86), hit testing off. The one
/// difference is Jack's: Coda's bar then shows the
/// inline title once the large one scrolls away
/// (:77-78) — that collapsing bar title is what he
/// removed, so these pages keep an empty navigation
/// title and this header simply scrolls away with
/// the content. Callers pad it to their own inset
/// and fold their stack spacing into the 12pt gap.
struct AlohaPageLargeTitle: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.largeTitle.bold())
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
    }
}

extension PluginSettingsStore {
    /// Whether the user has picked any of Custom's colours yet.
    var isColorThemeCustomized: Bool { !settings.customThemeColors.isEmpty }

    func customThemeColor(_ element: CustomThemeElement) -> ThemeRGB {
        settings.customThemeColors[element.rawValue].flatMap(ThemeRGB.init(saved:)) ?? element.fallback
    }

    /// Sets one of Custom's colours, and makes Custom the theme
    /// in use.
    func setCustomThemeColor(_ element: CustomThemeElement, to color: ThemeRGB) {
        guard settings.customThemeColors[element.rawValue] != color.saved || settings.colorTheme != ColorTheme.custom.rawValue else { return }
        AlohaFestivals.shared.declineCurrent()
        settings.customThemeColors[element.rawValue] = color.saved
        settings.colorTheme = ColorTheme.custom.rawValue
    }

    /// Starts Custom again from `theme`'s colours as they look in
    /// light or dark mode, and makes it the theme in use.
    func startCustomTheme(from theme: ColorTheme, dark: Bool) {
        AlohaFestivals.shared.declineCurrent()
        let elements = theme.palette.customElements(dark: dark)
        settings.customThemeColors = Dictionary(uniqueKeysWithValues: elements.map { ($0.key.rawValue, $0.value.saved) })
        settings.colorTheme = ColorTheme.custom.rawValue
    }

    func chooseColorTheme(_ theme: ColorTheme) {
        AlohaFestivals.shared.declineCurrent()
        guard theme.rawValue != settings.colorTheme else { return }
        settings.colorTheme = theme.rawValue
    }
}

// MARK: - Settings › Color Theme picker (Yingxia `ColorThemeSettingsView`, iOS branch, adapted to the plugin's Form)

struct ColorThemeSettingsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            Group {
                HolidayThemesGroup()
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: ColorThemeTile.width), spacing: 12, alignment: .top)], spacing: 18) {
                        ForEach(ColorTheme.choices) { theme in
                            Button {
                                // Custom starts from the theme in use, as it looks now.
                                if theme == .custom && !settingsStore.isColorThemeCustomized {
                                    settingsStore.startCustomTheme(from: settingsStore.settings.theme == .custom ? .violet : settingsStore.settings.theme, dark: scheme == .dark)
                                } else {
                                    settingsStore.chooseColorTheme(theme)
                                }
                            } label: {
                                ColorThemeTile(theme: theme, palette: theme == .custom ? settingsStore.settings.themePalette : theme.palette, selected: settingsStore.settings.theme == theme)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("colorTheme.\(theme.rawValue)")
                        }
                    }
                    .padding(.vertical, 10)
                } footer: {
                    Text(L.string("Changes the app's colors: the highlight, page backgrounds, cards and icons, and on a Mac the sidebar and title bar. Classic is the app's original look."))
                }
                if settingsStore.settings.theme == .custom {
                    Section {
                        // A row like the others: its label at the leading edge, the menu at the trailing one
                        // (Yingxia `ColorThemeSettingsView`, App/ColorThemes.swift:534-548; `FormLabel` is
                        // `SettingsFormLabel` here, tinted with the theme accent for Yingxia's `Brand.accent`).
                        LabeledContent {
                            Menu(L.string("Choose a Theme")) {
                                ForEach(ColorTheme.choices.filter { $0 != .custom }) { theme in
                                    Button(theme.title) { settingsStore.startCustomTheme(from: theme, dark: scheme == .dark) }
                                }
                            }
                            .fixedSize()
                            .accessibilityIdentifier("colorTheme.startFrom")
                        } label: {
                            SettingsFormLabel(symbol: "wand.and.stars", tint: settingsStore.settings.themeAccent,
                                              title: L.string("Start From a Theme"))
                        }
                        ForEach(CustomThemeElement.editable) { element in
                            ColorPicker(selection: Binding(get: { settingsStore.customThemeColor(element).color },
                                                           set: { settingsStore.setCustomThemeColor(element, to: ThemeRGB($0)) }),
                                        supportsOpacity: false) {
                                // Yingxia App/ColorThemes.swift:549-558: FormLabel, symbol tinted
                                // with the element's own colour, detail as the subtitle.
                                SettingsFormLabel(symbol: element.symbol,
                                                  tint: settingsStore.customThemeColor(element).color,
                                                  title: element.title, subtitle: element.detail)
                            }
                            .accessibilityIdentifier("colorTheme.custom.\(element.rawValue)")
                        }
                    } header: {
                        Text(L.string("Custom"))
                    } footer: {
                        Text(L.string("Each color is used exactly as picked, in light and dark mode. Text turns light or dark to match the page background."))
                    }
                }
            }
            .settingsGlassRows(store: settingsStore)
        }
        // (1.0.118) Glass cards on the theme canvas, every theme
        // including Classic — switching theme here recolours the
        // page live through the settings environment.
        .settingsGlassPage(store: settingsStore)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A theme's canvas: one colour, or a mixed theme's running from the top leading corner to the bottom trailing one.
struct ThemeCanvas: View {
    let palette: ThemePalette
    let dark: Bool
    /// A holiday theme's ornaments over the canvas (Yingxia `Backdrop`, App/GlassKit.swift:743-750:
    /// the canvas with `FestivalOrnaments` overlaid when the theme has a festival). Nil — the
    /// picker swatches, which Yingxia draws plain (`ColorThemeSwatch`, App/ColorThemes.swift:644) —
    /// draws the canvas alone. In Yingxia a feed can turn a worn holiday's ornaments off
    /// (`Festivals.drawsOrnaments`, App/Festivals.swift:117-120): a holiday theme the viewer
    /// picked always draws; a worn holiday's as its feed says.
    var festival: FestivalStyle? = nil
    var body: some View {
        Group {
            if let regions = palette.regions {
                LinearGradient(colors: dark ? regions.canvasDark : regions.canvasLight, startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                dark ? palette.backdropDark : palette.backdropLight
            }
        }
        .overlay {
            if let festival, AlohaFestivals.shared.drawsOrnaments(festival.theme) {
                FestivalOrnaments(style: festival, dark: dark)
            }
        }
    }
}

/// A holiday theme's ornaments over a page background: a glow or two and scattered flakes, sparkles or diamonds,
/// faint enough to read over. Still; the same picture each time for a given size.
/// (Yingxia `FestivalOrnaments`, App/FestivalDecor.swift:8-78, verbatim; only the style type is
/// Aloha's `FestivalStyle` for `FestivalFeed.Style` and `ColorTheme(style)` is `style.theme`.)
struct FestivalOrnaments: View {
    let style: FestivalStyle
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            var random = SeededRandom(seed: style.rawValue.stableHash)
            let palette = style.theme.palette
            let decor = palette.regions?.decorDark ?? ThemeRegions.standardDecor
            // Glows: soft light pooled in two corners.
            for glow in glows(decor) {
                let center = CGPoint(x: glow.x * size.width, y: glow.y * size.height)
                let radius = max(size.width, size.height) * glow.radius
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .radialGradient(Gradient(colors: [glow.color.opacity(dark ? 0.26 : 0.14), .clear]),
                                                   center: center, startRadius: 0, endRadius: radius))
            }
            let ink = ink(decor)
            let symbols = ink.map { color -> GraphicsContext.ResolvedImage in
                var image = context.resolve(Image(systemName: style == .christmas ? "snowflake" : "sparkle"))
                image.shading = .color(color)
                return image
            }
            let count = min(80, max(14, Int(size.width * size.height / 16_000)))
            for _ in 0..<count {
                let point = CGPoint(x: random.unit() * size.width, y: random.unit() * size.height)
                let tone = Int(random.unit() * Double(ink.count)) % ink.count
                context.opacity = (dark ? 0.08 : 0.14) + random.unit() * (dark ? 0.2 : 0.22)
                switch random.unit() {
                case ..<0.3:
                    let side = 9 + random.unit() * 16
                    context.draw(symbols[tone], in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side))
                case ..<0.45 where style == .springFestival:
                    // A diamond, as a 福 card hangs.
                    let side = 5 + random.unit() * 7
                    var diamond = context
                    diamond.translateBy(x: point.x, y: point.y)
                    diamond.rotate(by: .degrees(45))
                    diamond.fill(Path(CGRect(x: -side / 2, y: -side / 2, width: side, height: side)), with: .color(ink[tone]))
                default:
                    let radius = 1.2 + random.unit() * 2.4
                    context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(ink[tone]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glows(_ decor: [Color]) -> [(x: Double, y: Double, radius: Double, color: Color)] {
        switch style {
        case .christmas: [(1, 0, 0.55, decor[0]), (0, 1, 0.5, decor[2])]
        case .newYear: [(0.5, 0, 0.6, decor[0]), (1, 1, 0.5, decor[2])]
        case .springFestival: [(1, 0, 0.55, decor[1]), (0, 1, 0.5, decor[2])]
        }
    }

    /// The ornaments' colours: snow is white on dark pages and a winter blue on light ones; the others take the
    /// theme's golds and reds.
    private func ink(_ decor: [Color]) -> [Color] {
        switch style {
        case .christmas: dark ? [.white, Color(red: 0.86, green: 0.94, blue: 1)] : [Color(red: 0.45, green: 0.62, blue: 0.80), decor[0]]
        case .newYear: [decor[0], decor[1], decor[3]]
        case .springFestival: [decor[1], decor[0]]
        }
    }
}

/// A repeatable sequence (SplitMix64), so the ornaments land in the same places every time a page draws.
/// (Yingxia App/FestivalDecor.swift:211-229, verbatim.)
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    /// A number in 0..<1.
    mutating func unit() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

private extension String {
    /// The same number on every launch, unlike `hashValue`.
    var stableHash: UInt64 { unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) } }
}

/// The theme canvas behind one page (Yingxia `Backdrop` /
/// `screenBackdrop`, GlassKit): every music page paints it
/// behind its own content, inside the navigation stack. A
/// canvas behind the NavigationStack itself is hidden by the
/// stack's opaque background — that is why the home page
/// showed no theme at all (Jack 2026-12-08 14:44 HST).
/// Every theme paints its canvas, Classic included
/// (1.0.125, Jack 2026-12-11 — overriding Yingxia's
/// `tintsChrome: current != .classic`,
/// App/ColorThemes.swift:434).
struct ThemeBackdrop: View {
    let settings: PluginSettings
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ThemeCanvas(palette: settings.themePalette, dark: scheme == .dark, festival: settings.theme.festival)
            .ignoresSafeArea()
    }
}

/// Rotation white flash (Jack video 2026-12-14, still
/// flashing after the window-only paint): Coda never
/// flashes because its page ground IS the system ground
/// — `Platform.windowBackgroundColor` is
/// `.systemBackground` (PlatformCompatibility.swift:
/// 113-115, Theme.swift:14-16), its root is a plain
/// `WindowGroup { IOSMainWindow() }`
/// (CodaIOSApp.swift:7-11) with the window style synced
/// to the appearance (IOSMainWindow.swift:851-860,
/// 879-883), its three tabs are fixed
/// (IOSMainWindow.swift:1110-1137) and turning only
/// hides the bar through a probe plus content margins
/// (IOSMainWindow.swift:1099-1107) — no tab-form
/// switch, no container rebuild, and whatever strip a
/// turn uncovers is already the page colour. Aloha's
/// canvas is a theme colour, not the system ground.
/// The tab form no longer switches on a turn (fixed by
/// the mini-bar set, AlohaApp.swift
/// AlohaTabFormModifier) and the app syncs the window
/// style as Coda does, but a fold still changes the
/// bar's tab count (SettingsView.swift barSlots 4/7)
/// and a set pick still rebuilds the tab view, and
/// their container views carry the system background
/// ABOVE the window, so painting only
/// `window.backgroundColor` (the first fix) changed a
/// layer nothing shows. Paint every opaque container
/// layer a turn can expose — the window (even clear:
/// an unpainted window is the system white itself),
/// this probe's ancestors, and every view-controller
/// view in the window (tab, navigation, hosting,
/// presented) — the theme ground (canvas first colour,
/// light/dark dynamic; the window style sync makes it
/// resolve as the pages do). Clear layers above the
/// window are left clear, as Coda clears its player
/// hosting (IOSMainWindow.swift:256,311) and its
/// presentation background (:944): they show the
/// painted layer under them. Containers mounted by
/// the turn itself are caught by re-painting on the
/// next runloop turn, after the turn would have
/// finished, on the probe's own resize and on trait
/// changes, the way Coda's bar probe applies on
/// `didMoveToWindow` and keeps looking for its tab
/// controller (IOSMainWindow.swift:1647-1657). The
/// plugin restores every painted layer's own colour
/// when its root leaves the window, so the host is
/// never left recoloured. Applied at the app root and
/// the plugin root.
struct AlohaWindowGround: ViewModifier {
    // Observed, so a theme picked in Settings repaints
    // the ground at once, not on next launch.
    @ObservedObject var settingsStore: PluginSettingsStore
    func body(content: Content) -> some View {
        content
            // Theme accent at the root itself (Jack
            // 2026-12-26: 配色主题乱七八糟): this modifier
            // is observed, so a theme picked in Settings
            // retints every control, sheet and presenter
            // at once. Tint only inside the navigation
            // (the old form) left root sheets, the player
            // presenter and the disclaimer/update prompts
            // on the system accent, and a stale accent
            // captured when the root first rendered.
            .tint(settingsStore.settings.themeAccent)
            .background { ThemeBackdrop(settings: settingsStore.settings) }
            .background(WindowGroundProbe(palette: settingsStore.settings.themePalette))
            .background(NavigationBarBackgroundProbe())
    }

    /// Every navigation bar in the window loses its
    /// background strip (Jack 2026-12-24), title and
    /// back button untouched. The mechanism is
    /// Coda's: style the existing bar through its
    /// appearances from a probe inside the stack,
    /// UIKit keeping layout, titles, buttons and
    /// the back gesture
    /// (`LegacyPhoneNavigationGlass` /
    /// `NavigationGlassController.applyAppearance`,
    /// Features/Shared/AppNavigationBarBackground.swift:285-340,
    /// applied per stack at Features/Navigation.swift:214,385).
    /// Coda paints a glass material there and only
    /// below iOS 26 (`PhoneNavigationGlass`,
    /// :269-282); Jack asked for no strip at all, so
    /// every appearance — standard, scroll-edge and
    /// both compact forms, as Coda sets all four
    /// (:332-335) — is transparent with a clear
    /// shadow, on every release. One probe at the
    /// root (this modifier already sits on the app
    /// root and the plugin root) walks the window's
    /// controllers, presented ones included, the
    /// way `WindowGroundProbe` paints containers;
    /// each bar's own appearances are saved and
    /// restored when the root leaves the window, so
    /// the Gnoix host is never left stripped.
    private struct NavigationBarBackgroundProbe: UIViewRepresentable {
        func makeUIView(context: Context) -> ProbeView {
            let view = ProbeView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            return view
        }
        func updateUIView(_ view: ProbeView, context: Context) {
            // Root updates arrive constantly (player
            // progress ticks); scheduling the 0/0.45s
            // reapply on every one kept the main runloop
            // walking the controller tree forever, which
            // the settings page felt as 卡卡的 (Jack
            // 2026-12-26). New stacks still arrive through
            // didMoveToWindow / layout / trait changes,
            // which schedule unconditionally.
            if view.apply() { view.scheduleReapply() }
        }
        static func dismantleUIView(_ view: ProbeView, coordinator: ()) { view.restore() }

        final class ProbeView: UIView {
            private final class Stripped {
                weak var bar: UINavigationBar?
                /// The transparent appearance we installed;
                /// while the bar still carries it, apply()
                /// leaves the bar alone — reassigning all
                /// four appearances on every root update
                /// (player progress ticks included) rebuilt
                /// the bar under the user's finger, so the
                /// auxiliary … menu sometimes needed a
                /// second tap (Jack 2026-12-25).
                var installed: UINavigationBarAppearance?
                let standard: UINavigationBarAppearance
                let scrollEdge: UINavigationBarAppearance?
                let compact: UINavigationBarAppearance?
                let compactScrollEdge: UINavigationBarAppearance?
                init(bar: UINavigationBar) {
                    self.bar = bar
                    standard = bar.standardAppearance
                    scrollEdge = bar.scrollEdgeAppearance
                    compact = bar.compactAppearance
                    compactScrollEdge = bar.compactScrollEdgeAppearance
                }
            }

            private var stripped: [Stripped] = []
            private var lastBarCount = -1
            private var lastSize: CGSize = .zero
            private var reapplyGeneration = 0

            override func didMoveToWindow() {
                super.didMoveToWindow()
                if window == nil { restore() } else { apply(); scheduleReapply() }
            }

            override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
                super.traitCollectionDidChange(previousTraitCollection)
                guard window != nil else { return }
                apply()
                scheduleReapply()
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                guard bounds.size != lastSize else { return }
                lastSize = bounds.size
                apply()
                scheduleReapply()
            }

            /// True when a bar was newly stripped.
            @discardableResult
            func apply() -> Bool {
                guard let window, let root = window.rootViewController else { return false }
                var changed = false
                var bars: [UINavigationBar] = []
                collect(root, into: &bars)
                for bar in bars {
                    if !stripped.contains(where: { $0.bar === bar }) {
                        stripped.append(Stripped(bar: bar))
                    }
                    guard let entry = stripped.first(where: { $0.bar === bar }),
                          entry.installed == nil
                            || bar.standardAppearance !== entry.installed
                    else { continue }
                    // Strip only the background: keep the
                    // bar's own button / back / done
                    // appearances and title attributes, so
                    // the theme tint SwiftUI put on the
                    // auxiliary … menu survives the
                    // scroll-edge → standard appearance
                    // switch instead of flipping to the
                    // system label colour once the page
                    // scrolls (Jack 2026-12-25: 在上面时
                    // 显示配色主题，滑下来又变白色).
                    let previous = bar.standardAppearance
                    let appearance = UINavigationBarAppearance()
                    appearance.configureWithTransparentBackground()
                    appearance.shadowColor = .clear
                    appearance.buttonAppearance = previous.buttonAppearance
                    appearance.doneButtonAppearance = previous.doneButtonAppearance
                    appearance.backButtonAppearance = previous.backButtonAppearance
                    appearance.titleTextAttributes = previous.titleTextAttributes
                    appearance.largeTitleTextAttributes = previous.largeTitleTextAttributes
                    bar.standardAppearance = appearance
                    bar.scrollEdgeAppearance = appearance
                    bar.compactAppearance = appearance
                    bar.compactScrollEdgeAppearance = appearance
                    entry.installed = appearance
                    changed = true
                }
                stripped.removeAll { $0.bar == nil }
                // A stack mounted since the last update
                // (a sheet landing) changes the bar count
                // even when this pass stripped nothing new:
                // keep the scheduled reapply for it.
                if bars.count != lastBarCount { changed = true }
                lastBarCount = bars.count
                return changed
            }

            /// Stacks mounted after this update (a
            /// fold's tab-count change, a sheet's own
            /// stack landing with the presentation)
            /// are stripped on the next runloop turn
            /// and again after the turn would have
            /// finished, as `WindowGroundProbe`
            /// repaints; a newer schedule supersedes
            /// the pending one.
            func scheduleReapply() {
                guard window != nil else { return }
                reapplyGeneration += 1
                let generation = reapplyGeneration
                for delay in [0.0, 0.45] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.reapplyGeneration == generation else { return }
                        self.apply()
                    }
                }
            }

            private func collect(_ controller: UIViewController,
                                 into bars: inout [UINavigationBar]) {
                if let navigation = controller as? UINavigationController {
                    bars.append(navigation.navigationBar)
                }
                for child in controller.children { collect(child, into: &bars) }
                if let presented = controller.presentedViewController {
                    collect(presented, into: &bars)
                }
            }

            func restore() {
                for entry in stripped {
                    guard let bar = entry.bar else { continue }
                    bar.standardAppearance = entry.standard
                    bar.scrollEdgeAppearance = entry.scrollEdge
                    bar.compactAppearance = entry.compact
                    bar.compactScrollEdgeAppearance = entry.compactScrollEdge
                    entry.installed = nil
                }
                stripped = []
            }
        }
    }

    private struct WindowGroundProbe: UIViewRepresentable {
        let palette: ThemePalette
        func makeUIView(context: Context) -> ProbeView {
            let view = ProbeView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            return view
        }
        func updateUIView(_ view: ProbeView, context: Context) { view.apply(palette) }
        static func dismantleUIView(_ view: ProbeView, coordinator: ()) { view.restore() }

        final class ProbeView: UIView {
            private final class Painted {
                weak var view: UIView?
                let previous: UIColor?
                init(view: UIView, previous: UIColor?) {
                    self.view = view
                    self.previous = previous
                }
            }

            private var ground: UIColor?
            private var lastLight: UIColor?
            private var lastDark: UIColor?
            private var painted: [Painted] = []
            private var lastSize: CGSize = .zero
            private var repaintGeneration = 0

            override func didMoveToWindow() {
                super.didMoveToWindow()
                if window == nil { restore() } else { paint(); scheduleRepaint() }
            }

            override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
                super.traitCollectionDidChange(previousTraitCollection)
                // A turn/fold re-traits the window (size
                // classes, interface style): containers
                // mounted by it are painted in the same
                // pass, before a further resize can
                // uncover them.
                guard window != nil else { return }
                paint()
                scheduleRepaint()
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                // A turn resizes the probe and rebuilds
                // the tab containers in the same pass;
                // paint whatever the rebuild mounted.
                guard bounds.size != lastSize else { return }
                lastSize = bounds.size
                paint()
                scheduleRepaint()
            }

            func apply(_ palette: ThemePalette) {
                let light = UIColor(palette.backdropLight)
                let dark = UIColor(palette.backdropDark)
                // updateUIView runs on every root update
                // (player progress ticks included). A fresh
                // dynamic UIColor each time defeated
                // paint()'s identity guard, so every update
                // reassigned backgroundColor on the window
                // and every container and scheduled two
                // more paints — constant layer invalidation
                // under whatever page was showing, the
                // settings page included (Jack 2026-12-26:
                // 项目设置页面卡卡的). Same backdrop
                // colours: nothing to repaint. New
                // containers still arrive through
                // didMoveToWindow / layout / trait changes.
                if ground != nil, lastLight?.isEqual(light) == true,
                   lastDark?.isEqual(dark) == true { return }
                lastLight = light
                lastDark = dark
                ground = UIColor { traits in
                    traits.userInterfaceStyle == .dark ? dark : light
                }
                paint()
                scheduleRepaint()
            }

            /// Containers mounted after this update (a
            /// fold's tab-count change lands with the
            /// turn, after the probe's own update) are
            /// painted on the next runloop turn and again
            /// after the turn would have finished, before
            /// they can be uncovered by a further resize.
            /// A newer schedule supersedes the pending
            /// one, so frequent updates never stack.
            private func scheduleRepaint() {
                guard window != nil else { return }
                repaintGeneration += 1
                let generation = repaintGeneration
                for delay in [0.0, 0.45] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.repaintGeneration == generation else { return }
                        self.paint()
                    }
                }
            }

            private func paint() {
                guard let window, let ground else { return }
                var targets: [UIView] = [window]
                var ancestor = superview
                while let view = ancestor {
                    targets.append(view)
                    ancestor = view.superview
                }
                if let root = window.rootViewController {
                    collect(root, into: &targets)
                }
                for view in targets where view !== self {
                    // Clear/nil layers show the painted
                    // layer under them; leave them clear.
                    // The window itself is always painted:
                    // clear there is the system white a
                    // turn uncovers, with nothing under it.
                    let current = view.backgroundColor
                    guard view === window
                        || (current != nil && current!.cgColor.alpha > 0),
                          current !== ground else { continue }
                    if !painted.contains(where: { $0.view === view }) {
                        painted.append(Painted(view: view, previous: current))
                    }
                    view.backgroundColor = ground
                }
                painted.removeAll { $0.view == nil }
            }

            private func collect(_ controller: UIViewController, into targets: inout [UIView]) {
                if let view = controller.viewIfLoaded { targets.append(view) }
                for child in controller.children { collect(child, into: &targets) }
                if let presented = controller.presentedViewController {
                    collect(presented, into: &targets)
                }
            }

            func restore() {
                for entry in painted {
                    if let view = entry.view, view.backgroundColor === ground {
                        view.backgroundColor = entry.previous
                    }
                }
                painted = []
            }
        }
    }
}

/// Settings rows in the theme's row fill (Yingxia
/// `settingsRows`, `SettingsView.swift:988-999`: rows in the
/// app's fill on iPhone and iPad), every theme including
/// Classic (1.0.125, Jack 2026-12-11). Apply it to the
/// Form's content Group, as Yingxia does
/// (`Form { Group { content }.settingsRows() }`).
struct ThemeSettingsRows: ViewModifier {
    let settings: PluginSettings
    func body(content: Content) -> some View {
        content.listRowBackground(settings.themeRowFill)
    }
}

/// A theme in miniature: its canvas, a panel on it and a highlight bar.
struct ColorThemeSwatch: View {
    let palette: ThemePalette
    let dark: Bool
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            if let regions = palette.regions {
                // A window in miniature: title bar, sidebar with its icon colours and status strip, canvas with a panel.
                ZStack(alignment: .topLeading) {
                    ThemeCanvas(palette: palette, dark: dark)
                    LinearGradient(colors: dark ? regions.sidebarDark : regions.sidebarLight, startPoint: .top, endPoint: .bottom)
                        .frame(width: w * 0.3)
                    VStack(spacing: h * 0.06) {
                        ForEach(regions.decorDark.indices, id: \.self) { index in
                            Circle().fill((dark ? regions.decorDark : regions.decorLight)[index]).frame(width: h * 0.1, height: h * 0.1)
                        }
                    }
                    .frame(width: w * 0.3)
                    .offset(y: h * 0.24)
                    (dark ? regions.titleBarDark : regions.titleBarLight).frame(height: h * 0.15)
                    regions.status.frame(width: w * 0.3, height: h * 0.1).offset(y: h * 0.9)
                    RoundedRectangle(cornerRadius: h * 0.06, style: .continuous)
                        .fill(dark ? palette.surfaceDark : palette.surfaceLight)
                        .frame(width: w * 0.58, height: h * 0.3)
                        .offset(x: w * 0.36, y: h * 0.27)
                    Capsule().fill(dark ? palette.accentDark : palette.accentLight)
                        .frame(width: w * 0.32, height: h * 0.12)
                        .offset(x: w * 0.36, y: h * 0.68)
                }
                .environment(\.colorScheme, dark ? .dark : .light)
            } else {
                ZStack(alignment: .topLeading) {
                    ThemeCanvas(palette: palette, dark: dark)
                    RoundedRectangle(cornerRadius: h * 0.08, style: .continuous)
                        .fill(dark ? palette.surfaceDark : palette.surfaceLight)
                        .frame(width: w * 0.8, height: h * 0.42)
                        .offset(x: w * 0.1, y: h * 0.14)
                    Capsule().fill(dark ? palette.accentDark : palette.accentLight)
                        .frame(width: w * 0.42, height: h * 0.16)
                        .offset(x: w * 0.1, y: h * 0.68)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
    }
}

/// One theme in the picker: dark and light swatches, its name, and a check under the one in use.
/// The palette is passed in because Custom's tile shows the live custom palette (the settings' one),
/// not the uncustomised fallback `ColorTheme.palette` returns for `.custom` (1.0.34).
private struct ColorThemeTile: View {
    static let width: CGFloat = 100
    let theme: ColorTheme
    let palette: ThemePalette
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ColorThemeSwatch(palette: palette, dark: true)
                ColorThemeSwatch(palette: palette, dark: false)
            }
            .frame(width: Self.width - 12, height: (Self.width - 12) * 0.62)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(4)
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    // (1.0.120) The ring takes the theme's own
                    // accent (Jack 2026-12-11), not Yingxia's
                    // system blue (`systemAccent`,
                    // `App/SettingsView.swift:217-224`) —
                    // Classic included (1.0.126: its dark accent
                    // is the neutral grey darkened, no longer near-white).
                    .strokeBorder(selected ? palette.accent : .clear, lineWidth: 2.5)
            }
            Text(theme.title).font(.caption).foregroundStyle(selected ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.body).foregroundStyle(selected ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.tertiary))
        }
        .frame(width: Self.width)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Holidays (Yingxia `Festivals`, App/Festivals.swift; `FestivalFeed`, Sources/TVCore/FestivalFeed.swift)
//
// The holidays Aloha itself publishes on GitHub
// (`festival.json` in its own repository,
// TheSkyAloha/Aloha-festival, main branch — Jack edits
// that one file on GitHub to publish, apart from the
// code's dev/main; Jack 2026-12-30:
// the page is ours, music only, not Yingxia's website feed
// with its films and branding). The form is Yingxia's
// (FestivalFeed.swift:86-160): while one lasts the app wears
// its colour theme and decorations (unless Holiday Themes is
// off), snow or confetti falls over the home page once a
// launch (App/Festivals.swift:4-7), and its own Holidays
// tab (in More unless Holiday Page puts it elsewhere)
// opens its page (FestivalViews.swift:
// 80-101, 165-291) — banner, greeting, background and
// colours from the published file, then its songs. Films,
// live channels, subscriptions and the Holidays tab /
// Holiday Page placement are not ported: Aloha is music
// only, the row on the music page is the page's place.
// State lives in UserDefaults under `aloha.` keys, like the
// theme choice; the feed is cached with its validator and
// re-asked at most every quarter hour (FeedCache,
// App/Festivals.swift:316-421), so a holiday starts and ends
// on time from the saved copy without the network.

/// The published holidays, the fields the wear reads
/// (Yingxia `FestivalFeed.Festival` / `AppTheme`,
/// FestivalFeed.swift:86-160, lenient per entry :326-335).
struct AlohaFestivalFeed: Codable, Equatable, Sendable {
    struct AppTheme: Codable, Equatable, Sendable {
        var platforms: [String]?
        var ornaments: Bool?
        var snowfall: Bool?
        /// Whether iOS wears it by default, or nil when the
        /// feed leaves that to the app (FestivalFeed.swift:154).
        var wornOnIOS: Bool? { platforms.map { $0.contains("ios") } }
    }
    /// A greeting in the interface language, or one text
    /// for all (Yingxia `LocalizedText`,
    /// Sources/TVCore/ReleaseFeed.swift:167-184: a plain
    /// string, or texts by language).
    struct Text: Codable, Equatable, Sendable {
        var values: [String: String]
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) { values = ["en": text] }
            else { values = try container.decode([String: String].self) }
        }
        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(values)
        }
        /// The text in the interface language, else English,
        /// else whatever was published.
        var text: String {
            values[AppLanguage.resolvedLanguage()] ?? values["en"] ?? values.values.first ?? ""
        }
    }
    /// The page's colours as `#RRGGBB` (Yingxia
    /// `FestivalFeed.Colors`, FestivalFeed.swift:214-243).
    struct Colors: Codable, Equatable, Sendable {
        var accent: String?
        var background: String?
        var text: String?
        var secondaryText: String?
        /// The greeting's text colour and its glow
        /// (FestivalFeed.swift:225-228).
        var title: String?
        var titleGlow: String?
    }
    /// A looping clip and its still (Yingxia
    /// `FestivalFeed.Media`, FestivalFeed.swift:187-212).
    struct Media: Codable, Equatable, Sendable {
        var video: String?
        var poster: String?
        var width: Int?
        var height: Int?
        var aspect: Double? {
            guard let width, let height, width > 0, height > 0 else { return nil }
            return Double(width) / Double(height)
        }
    }
    /// The page's own look (Yingxia `FestivalFeed.Scene`,
    /// FestivalFeed.swift:163-185): a clip or picture behind
    /// the whole page, ornaments over its top, its weather.
    struct Scene: Codable, Equatable, Sendable {
        var background: Media?
        var backgroundPortrait: Media?
        var overlay: Media?
        var overlayPortrait: Media?
        var weather: String?
        func background(upright: Bool) -> Media? { upright ? backgroundPortrait ?? background : background }
        func overlay(upright: Bool) -> Media? { upright ? overlayPortrait ?? overlay : overlay }
    }
    /// A clip at the top of the page (Yingxia
    /// `FestivalFeed.Hero`, FestivalFeed.swift:153-170).
    /// A hero is a clip only — Yingxia has no poster big
    /// picture here (its 2027 new year feed publishes no
    /// heroes at all). The holiday's big picture is the
    /// scene's overlay, transparent around the artwork,
    /// over the scene's background behind the whole page
    /// (FestivalFeed.swift:172-195; Jack 2026-12-30
    /// 19:45 HST: the greeting has a big picture above
    /// it, not a full-background big picture — batchNG
    /// had invented a hero poster and filled the hero
    /// with one tall photo, which is removed).
    struct Hero: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var video: String?
        var portraitVideo: String?
        var title: Text?
        var subtitle: Text?
        func video(upright: Bool) -> String? { upright ? portraitVideo ?? video : video }
    }
    /// The greeting as artwork (Yingxia
    /// `FestivalFeed.TitleImage`, FestivalFeed.swift:214-243
    /// in the Colors block's numbering; the struct itself
    /// follows Media).
    struct TitleImage: Codable, Equatable, Sendable {
        var url: Text
        var width: Int?
        var height: Int?
        var aspect: Double? {
            guard let width, let height, width > 0, height > 0 else { return nil }
            return Double(width) / Double(height)
        }
    }
    /// A playlist for the holiday: a real catalog playlist,
    /// not a published list of song names (Jack 2026-12-30
    /// 19:41 HST: the songs-only form was a fake playlist
    /// opening an invented page). Published either as the
    /// playlist itself — `platform` ("qq" / "netease") and
    /// its `collectionID` in that catalog — or as a `query`
    /// the page resolves to the catalogs' best-matching
    /// real playlist when it opens; either way tapping the
    /// card opens Aloha's own playlist page
    /// (`MusicCollectionView`), the same framework every
    /// other playlist opens in, with its real cover, songs
    /// and count fetched from the catalog. `title` /
    /// `subtitle` / `cover` are what the card shows until
    /// the real playlist lands (and for a published
    /// platform + id, whose page fetches the rest).
    /// `songs` is the old form, read only so an old file
    /// still opens a real playlist by its title.
    struct Playlist: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var title: Text
        var subtitle: Text?
        var cover: String?
        var platform: String?
        var collectionID: String?
        var query: String?
        var songs: [Song]?

        /// The published playlist itself, when the file
        /// names its catalog and id.
        var publishedCollection: MusicCollection? {
            guard let platform, let collectionID, !collectionID.isEmpty,
                  let catalog = MusicPlatform(rawValue: platform),
                  catalog == .qq || catalog == .netease else { return nil }
            return MusicCollection(kind: .playlist, platform: catalog,
                                   collectionID: collectionID, title: title.text,
                                   subtitle: subtitle?.text, artworkURLString: cover)
        }
        /// What to ask the catalogs for when the file does
        /// not name the playlist itself.
        var searchQuery: String { query ?? title.text }
    }
    /// A song for the holiday, matched by title and artist
    /// as an imported playlist's songs are (Yingxia
    /// `FestivalFeed.Song`, FestivalFeed.swift:292-309).
    struct Song: Codable, Equatable, Sendable, Identifiable {
        var title: String
        var artists: [String]
        var album: String?
        /// Shown until the song is found; the catalog's
        /// cover after that.
        var cover: String?
        var id: String { ([title] + artists).joined(separator: "|") }
        var importSong: MusicImportSong { MusicImportSong(title: title, artists: artists, album: album) }
    }
    struct Festival: Codable, Equatable, Sendable, Identifiable {
        var id: String
        var style: FestivalStyle
        /// The greeting ("Happy New Year") and a line under
        /// it (FestivalFeed.swift:95-97).
        var title: Text?
        var subtitle: Text?
        /// The page's own background picture, an https
        /// address Jack publishes with the file (the scene
        /// background's still, FestivalFeed.swift:103-105,
        /// 187-212); without it the style's ornaments over
        /// the theme canvas.
        var background: String?
        /// Big pictures or clips at the top of the page,
        /// one after another (FestivalFeed.swift:99-101).
        var heroes: [Hero]?
        /// The page's own look (FestivalFeed.swift:102-105).
        var scene: Scene?
        /// The greeting as artwork (FestivalFeed.swift:106-108).
        var titleImage: TitleImage?
        var colors: Colors?
        var appTheme: AppTheme?
        /// Songs for the holiday (FestivalFeed.swift:114-115).
        var music: [Song]?
        /// Playlists for the holiday (Jack 2026-12-30).
        var playlists: [Playlist]?
        /// The page has its own background, so the style's
        /// drawn scene stays away (App/FestivalScene.swift:
        /// 25-28).
        var hasOwnBackground: Bool { scene?.background != nil || background != nil }
        var start: String?
        var end: String?
        var greeting: String { title?.text ?? style.theme.title }
        /// Shown from `start` until `end`; a holiday without
        /// an end never shows (FestivalFeed.swift:309-312,
        /// FeedAudience.applies :354-367; Aloha is iOS and
        /// direct, so platform/channel/version aims for other
        /// builds are not read).
        func isOn(at now: Date) -> Bool {
            guard let end, let endDate = Self.date(end), now < endDate else { return false }
            if let start { guard let startDate = Self.date(start), now >= startDate else { return false } }
            return true
        }
        /// ISO 8601 times or dates (FestivalFeed.swift:349).
        static func date(_ text: String) -> Date? {
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withFullDate]
            return formatter.date(from: text)
        }
    }
    var festivals: [Festival]
    init(festivals: [Festival] = []) { self.festivals = festivals }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        festivals = try values.decode([Lenient<Festival>].self, forKey: .festivals).compactMap(\.value)
    }
    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }
    /// The holiday on now: the first in the feed's order.
    func current(at now: Date = Date()) -> Festival? { festivals.first { $0.isOn(at: now) } }
}

extension FestivalStyle: Codable {}

/// The holiday on now and whether the app wears it
/// (Yingxia `Festivals`, App/Festivals.swift:8-48, 108-121,
/// 262-301; `ColorThemes.wear/choose/allowHoliday`,
/// App/ColorThemes.swift:481-512).
/// Not `@MainActor` as Yingxia's is: `PluginSettings.theme`
/// reads the worn theme from nonisolated contexts all over
/// Aloha. Writes happen on the main actor (the switches,
/// `check`); reads are the worn theme and switches.
@Observable final class AlohaFestivals: @unchecked Sendable {
    static let shared = AlohaFestivals()
    private static let address = URL(string: "https://raw.githubusercontent.com/TheSkyAloha/Aloha-festival/main/festival.json")!

    /// The holiday on now; nil with Holidays switched off.
    private(set) var current: AlohaFestivalFeed.Festival?
    /// Settings › Color Theme › Holidays: off, there is no
    /// holiday anywhere in the app.
    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults.set(enabled, forKey: Keys.enabled)
            refresh()
        }
    }
    /// Settings › Color Theme › Holiday Themes: whether the
    /// app wears a holiday's look while it lasts. The
    /// viewer's own choice once they make one; until then
    /// the holiday's `appTheme.platforms`, or on (iOS).
    var dressesUp: Bool {
        get { savedDressesUp ?? current?.appTheme?.wornOnIOS ?? true }
        set {
            savedDressesUp = newValue
            defaults.set(newValue, forKey: Keys.dressesUp)
            // Switched back on, it means this holiday too,
            // even after a theme was picked over it.
            if newValue { defaults.removeObject(forKey: Keys.declined) }
            refresh()
        }
    }
    private var savedDressesUp: Bool?
    /// Settings › Color Theme › Holiday Page: where the
    /// holiday's page goes while it lasts (Yingxia
    /// `placement`, App/Festivals.swift:41-50). Aloha has
    /// no Watch Now, so that place is not offered — the
    /// page is its own tab, in More by default, or nowhere
    /// (Jack 2026-12-30: not a row on the music page).
    var placement: FestivalPlacement {
        get { chosenPlacement ?? .more }
        set {
            chosenPlacement = newValue
            defaults.set(newValue.rawValue, forKey: Keys.placement)
        }
    }
    private var chosenPlacement: FestivalPlacement?
    /// The last holiday whose page was opened
    /// (App/Festivals.swift:20-21,132-136).
    private var opened: String?
    /// The holiday whose theme the viewer took off by
    /// picking one of their own; stays off until the next.
    private var declined: String?
    /// The holidays that have already celebrated since launch.
    private var celebrated: Set<String> = []
    /// Songs found in the catalogs, by the published song's
    /// id; the ones not found; the one being looked for
    /// (App/Festivals.swift:54-61).
    private(set) var foundSongs: [String: PlaylistTrack] = [:]
    private(set) var missingSongs: Set<String> = []
    private(set) var findingSong: String?
    /// Holiday playlists resolved to real catalog
    /// playlists, by the published entry's id; the ones
    /// being looked for; the ones no catalog answered
    /// (Jack 2026-12-30: real playlists, own framework).
    private(set) var resolvedPlaylists: [String: MusicCollection] = [:]
    private(set) var resolvingPlaylists: Set<String> = []
    private(set) var missingPlaylists: Set<String> = []
    private var playing: Task<Void, Never>?
    private let matcher = MusicPlaylistMatcher()
    private var feed: AlohaFestivalFeed
    private var checking = false
    private var lastChecked: Date?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        feed = defaults.data(forKey: Keys.feed)
            .flatMap { try? JSONDecoder().decode(AlohaFestivalFeed.self, from: $0) } ?? AlohaFestivalFeed()
        savedDressesUp = defaults.object(forKey: Keys.dressesUp) as? Bool
        declined = defaults.string(forKey: Keys.declined)
        chosenPlacement = defaults.string(forKey: Keys.placement)
            .flatMap(FestivalPlacement.init(rawValue:))
        opened = defaults.string(forKey: Keys.opened)
        enabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        lastChecked = defaults.object(forKey: Keys.lastChecked) as? Date
        refresh()
    }

    /// The holiday theme worn over the viewer's own now.
    var wornTheme: ColorTheme? {
        guard dressesUp, let current, declined != current.id else { return nil }
        return current.style.theme
    }
    /// Whether `theme`'s ornaments go over page backgrounds:
    /// always for a holiday theme the viewer picked, as the
    /// feed says while the app wears the holiday's
    /// (App/Festivals.swift:117-120).
    func drawsOrnaments(_ theme: ColorTheme) -> Bool {
        guard wornTheme == theme, let current else { return true }
        return current.appTheme?.ornaments != false
    }
    /// Picking a theme while a holiday's is on means wanting
    /// that one: the holiday's comes off until the next
    /// (App/ColorThemes.swift:501-507).
    func declineCurrent() {
        guard wornTheme != nil, let current else { return }
        declined = current.id
        defaults.set(current.id, forKey: Keys.declined)
    }
    /// Whether the home page should celebrate the holiday
    /// now: once a launch (App/Festivals.swift:275-281).
    func celebrates(_ festival: AlohaFestivalFeed.Festival) -> Bool {
        guard dressesUp, festival.appTheme?.snowfall != false, !celebrated.contains(festival.id) else { return false }
        celebrated.insert(festival.id)
        return true
    }
    /// Where the Holidays tab is now: nowhere outside a
    /// holiday, or when Holiday Page puts it nowhere
    /// (Yingxia `tab`, App/Festivals.swift:122-125).
    var tab: FestivalPlacement? {
        current == nil || placement == .off ? nil : placement
    }
    /// Whether the holiday's page hasn't been opened yet,
    /// for the badge on More (App/Festivals.swift:126-127).
    var isNew: Bool { current != nil && current?.id != opened }
    func markOpened(_ festival: AlohaFestivalFeed.Festival) {
        guard opened != festival.id else { return }
        opened = festival.id
        defaults.set(festival.id, forKey: Keys.opened)
    }
    /// Resolves one published holiday playlist to the real
    /// catalog playlist it names or best matches, so its
    /// card shows the real cover and count and tapping it
    /// opens Aloha's own playlist page. The catalogs are
    /// asked the way search asks them (MusicSearchView:
    /// qq + netease playlist search, `MusicCollections
    /// .rank`); a published platform + id needs no asking.
    @MainActor func resolvePlaylist(_ playlist: AlohaFestivalFeed.Playlist) {
        if let published = playlist.publishedCollection {
            if resolvedPlaylists[playlist.id] != published {
                resolvedPlaylists[playlist.id] = published
            }
            return
        }
        guard resolvedPlaylists[playlist.id] == nil,
              !resolvingPlaylists.contains(playlist.id),
              !missingPlaylists.contains(playlist.id) else { return }
        resolvingPlaylists.insert(playlist.id)
        let query = playlist.searchQuery
        Task { @MainActor in
            var found: [MusicCollection] = []
            await withTaskGroup(of: [MusicCollection].self) { group in
                for id in ["qq", "netease"] {
                    group.addTask { @MainActor in
                        (try? await AlohaChannelPlugin.searchCollections(
                            id, query: query, kind: .playlist)) ?? []
                    }
                }
                for await items in group { found += items }
            }
            resolvingPlaylists.remove(playlist.id)
            if let best = MusicCollections.rank(found, query: query).first {
                resolvedPlaylists[playlist.id] = best
            } else {
                missingPlaylists.insert(playlist.id)
            }
        }
    }
    /// Plays the holiday's songs from `start`: each is
    /// looked for in the catalogs as it comes up, the first
    /// found starts, the rest join the queue
    /// (App/Festivals.swift:224-255; Aloha's queue append is
    /// `enqueue(tracks:)`).
    @MainActor func playSongs(_ list: [AlohaFestivalFeed.Song], from start: Int,
                              festival: AlohaFestivalFeed.Festival, on player: PlayerViewModel) {
        playSongs(list, from: start, queueId: "festival." + festival.id,
                  queueTitle: festival.greeting, on: player)
    }
    /// The same, for a holiday playlist's own queue.
    @MainActor func playSongs(_ list: [AlohaFestivalFeed.Song], from start: Int,
                              queueId: String, queueTitle: String, on player: PlayerViewModel) {
        playing?.cancel()
        playing = Task { @MainActor in
            var first: PlaylistTrack?
            for song in list[start...] {
                let found = await track(for: song)
                if Task.isCancelled { return }
                guard let track = found else { continue }
                if let first {
                    guard player.queue?.tracks.contains(first) == true else { return }
                    player.enqueue(tracks: [track])
                } else {
                    player.play(playlist: SavedPlaylist(
                        playlistId: queueId, title: queueTitle,
                        sourceInput: "", isComplete: true, tracks: [track],
                        source: track.source), at: 0)
                    first = track
                }
            }
        }
    }
    @MainActor private func track(for song: AlohaFestivalFeed.Song) async -> PlaylistTrack? {
        if let track = foundSongs[song.id] { return track }
        guard !missingSongs.contains(song.id) else { return nil }
        findingSong = song.id
        let match = await matcher.match(song.importSong)
        if findingSong == song.id { findingSong = nil }
        guard let track = match.track, match.state == .matched || match.state == .unsure else {
            missingSongs.insert(song.id)
            return nil
        }
        foundSongs[song.id] = track
        return track
    }
    /// Asks whether the feed changed at most every quarter
    /// hour. Between checks the saved copy decides
    /// (App/Festivals.swift:262-268, FeedCache :316-421).
    @MainActor func check() async {
        if let lastChecked, Date().timeIntervalSince(lastChecked) < 15 * 60 { refresh(); return }
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            var request = URLRequest(url: Self.address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            if defaults.data(forKey: Keys.feed) != nil {
                if let etag = defaults.string(forKey: Keys.etag) { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
                if let modified = defaults.string(forKey: Keys.lastModified) { request.setValue(modified, forHTTPHeaderField: "If-Modified-Since") }
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            let http = response as? HTTPURLResponse
            if http?.statusCode != 304 {
                if let http, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
                let fetched = try JSONDecoder().decode(AlohaFestivalFeed.self, from: data)
                if fetched != feed { feed = fetched }
                defaults.set(data, forKey: Keys.feed)
                defaults.set(http?.value(forHTTPHeaderField: "ETag"), forKey: Keys.etag)
                defaults.set(http?.value(forHTTPHeaderField: "Last-Modified"), forKey: Keys.lastModified)
            }
            lastChecked = Date()
            defaults.set(lastChecked, forKey: Keys.lastChecked)
        } catch {
            // The saved copy decides until the next check.
        }
        refresh()
    }
    private func refresh() {
        let next = enabled ? feed.current() : nil
        if next != current { current = next }
    }
    private enum Keys {
        static let enabled = "aloha.festivals.enabled"
        static let dressesUp = "aloha.festivals.dressUp"
        static let declined = "aloha.colorTheme.declinedFestival"
        static let feed = "aloha.festivals.feed"
        static let etag = "aloha.festivals.etag"
        static let lastModified = "aloha.festivals.lastModified"
        static let lastChecked = "aloha.festivals.lastChecked"
        static let placement = "aloha.festivals.placement"
        static let opened = "aloha.festivals.opened"
    }
}

/// Settings › Color Theme › Holiday Page: a tab of its
/// own, first or last; in More; or nowhere (Yingxia
/// `FestivalPlacement`, App/Festivals.swift:389-422,
/// without On Watch Now — Aloha has no Watch Now and the
/// page is not a row on the music page, Jack 2026-12-30).
enum FestivalPlacement: String, CaseIterable, Identifiable {
    case first, last, more, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .first: L.string("First Tab")
        case .last: L.string("Last Tab")
        case .more: L.string("In More")
        case .off: L.string("Off")
        }
    }
}

/// Settings › Color Theme › Holidays / Holiday Themes /
/// Holiday Page (Yingxia `HolidayThemesGroup`,
/// App/FestivalViews.swift:529-570, iOS branch).
struct HolidayThemesGroup: View {
    @State private var festivals = AlohaFestivals.shared
    var body: some View {
        Section {
            Toggle(isOn: $festivals.enabled) {
                SettingsFormLabel(symbol: "gift.fill", tint: Color(red: 0.95, green: 0.38, blue: 0.42),
                                  title: L.string("Holidays"))
            }
            .accessibilityIdentifier("colorTheme.holidaysOn")
            if festivals.enabled {
                Toggle(isOn: $festivals.dressesUp) {
                    SettingsFormLabel(symbol: "paintpalette.fill", tint: .purple,
                                      title: L.string("Holiday Themes"))
                }
                .accessibilityIdentifier("colorTheme.holidays")
                Picker(selection: $festivals.placement) {
                    ForEach(FestivalPlacement.allCases) { Text($0.title).tag($0) }
                } label: {
                    SettingsFormLabel(symbol: "dock.rectangle", tint: .gray,
                                      title: L.string("Holiday Page"))
                }
                .accessibilityIdentifier("colorTheme.holidayPage")
            }
        } footer: {
            Text(L.string("For holidays such as Christmas, New Year and the Spring Festival, the app wears the holiday's colors and decorations while it lasts, then goes back to your theme. Picking a theme below takes the holiday's off until the next one.")
                 + " " + L.string("Holiday Page puts the holiday's music in a Holidays tab.")
                 + " " + L.string("Turn Holidays off to hide all of it."))
        }
    }
}

extension View {
    /// Snow, confetti or sparks falling over the view for a
    /// few seconds when the holiday is first seen this launch
    /// (Yingxia `festivalCelebration`, App/FestivalDecor.swift:
    /// 80-84, over Watch Now App/HomeView.swift:115 — Aloha's
    /// home page).
    func festivalCelebration() -> some View { modifier(FestivalCelebration()) }
}

private struct FestivalCelebration: ViewModifier {
    @State private var festivals = AlohaFestivals.shared
    @State private var startedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .overlay {
                if let startedAt, let style = festivals.current?.style, festivals.wornTheme != nil {
                    TimelineView(.animation) { timeline in
                        FestivalFall(style: style, time: timeline.date.timeIntervalSince(startedAt), outlined: scheme == .light)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: .seconds(FestivalFall.duration))
                        self.startedAt = nil
                    }
                }
            }
            .task {
                await festivals.check()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                Task { await festivals.check() }
            }
            .task(id: festivals.current?.id) {
                guard !reduceMotion, let festival = festivals.current, festivals.celebrates(festival) else { return }
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { startedAt = .now }
            }
    }
}

/// One frame of the fall (Yingxia `FestivalFall`,
/// App/FestivalDecor.swift:118-209, verbatim; iOS piece
/// count 70, only the style type is Aloha's).
private struct FestivalFall: View {
    static let duration: TimeInterval = 8
    let style: FestivalStyle
    let time: TimeInterval
    let outlined: Bool

    var body: some View {
        Canvas { context, size in
            let fade = min(1, max(0, (Self.duration - time) / 1.2))
            guard fade > 0 else { return }
            let colors = Self.colors(style)
            let symbols = colors.map { color -> GraphicsContext.ResolvedImage in
                var image = context.resolve(Image(systemName: style == .christmas ? "snowflake" : "sparkle"))
                image.shading = .color(color)
                return image
            }
            if outlined && style == .christmas { context.addFilter(.shadow(color: .black.opacity(0.28), radius: 1.2)) }
            for piece in Self.pieces[style] ?? [] {
                let t = time - piece.delay
                guard t > 0 else { continue }
                let y = -30 + t * piece.speed * (size.height + 60) / 5
                guard y < size.height + 30 else { continue }
                let x = piece.x * size.width + sin(t * piece.sway + piece.phase) * piece.drift
                let color = piece.tone % colors.count
                context.opacity = piece.alpha * fade
                switch piece.kind {
                case .dot:
                    context.fill(Path(ellipseIn: CGRect(x: x - piece.size / 2, y: y - piece.size / 2, width: piece.size, height: piece.size)),
                                 with: .color(colors[color]))
                case .symbol:
                    var turned = context
                    turned.translateBy(x: x, y: y)
                    turned.rotate(by: .radians(t * piece.spin))
                    let side = piece.size * 2.4
                    turned.draw(symbols[color], in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
                case .ribbon:
                    var turned = context
                    turned.translateBy(x: x, y: y)
                    turned.rotate(by: .radians(t * piece.spin))
                    turned.scaleBy(x: max(0.15, abs(cos(t * piece.spin * 1.7 + piece.phase))), y: 1)
                    turned.fill(Path(CGRect(x: -piece.size * 0.5, y: -piece.size, width: piece.size, height: piece.size * 2)),
                                with: .color(colors[color]))
                }
            }
        }
    }

    private static func colors(_ style: FestivalStyle) -> [Color] {
        let decor = style.theme.palette.regions?.decorDark ?? ThemeRegions.standardDecor
        switch style {
        case .christmas: return [.white, Color(red: 0.88, green: 0.95, blue: 1)]
        case .newYear: return decor
        case .springFestival: return [decor[0], decor[1], decor[1], decor[2]]
        }
    }

    private struct Piece {
        enum Kind { case dot, symbol, ribbon }
        var kind: Kind
        var x: Double, delay: Double, speed: Double, size: Double
        var sway: Double, phase: Double, drift: Double, spin: Double
        var alpha: Double, tone: Int
    }

    private static let pieces: [FestivalStyle: [Piece]] = Dictionary(uniqueKeysWithValues: FestivalStyle.allCases.map { style in
        var random = SeededRandom(seed: style.rawValue.stableHash &+ 7)
        let pieces = (0..<70).map { _ -> Piece in
            let roll = random.unit()
            let kind: Piece.Kind = style == .christmas ? (roll < 0.22 ? .symbol : .dot) : (roll < 0.2 ? .symbol : .ribbon)
            return Piece(kind: kind, x: random.unit(), delay: random.unit() * 3.2,
                         speed: 5 / (3 + random.unit() * 2.5),
                         size: kind == .dot ? 3 + random.unit() * 5 : 4 + random.unit() * 4,
                         sway: 0.8 + random.unit() * 1.6, phase: random.unit() * .pi * 2, drift: 8 + random.unit() * 22,
                         spin: (random.unit() - 0.5) * 4, alpha: 0.55 + random.unit() * 0.45, tone: Int(random.unit() * 8))
        }
        return (style, pieces)
    })
}

// MARK: - Holiday page (Yingxia App/FestivalViews.swift, music only)

extension Color {
    /// A published `#RRGGBB` / `#RRGGBBAA` colour, nil for
    /// anything else (Yingxia `FestivalFeed.Colors.rgba`,
    /// FestivalFeed.swift:233-242).
    init?(festival hex: String?) {
        guard let hex else { return nil }
        let digits = hex.trimmingCharacters(in: .whitespaces)
        guard digits.hasPrefix("#"), digits.count == 7 || digits.count == 9,
              digits.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt64(digits.dropFirst(), radix: 16) else { return nil }
        let full = digits.count == 7 ? value << 8 | 0xFF : value
        self.init(red: Double(full >> 24 & 0xFF) / 255, green: Double(full >> 16 & 0xFF) / 255,
                  blue: Double(full >> 8 & 0xFF) / 255, opacity: Double(full & 0xFF) / 255)
    }
}

/// The holiday's card on its page: its background
/// picture (or the style's ornaments over the theme canvas)
/// with the greeting over it (Yingxia `FestivalBanner`,
/// FestivalViews.swift:8-76, iOS metrics; Aloha has no
/// scene artwork, so the published background still stands
/// in for the scene poster. The gift glyph is both icon
/// sets: Kubai k-gift-red artwork (Yingxia
/// App/Assets.xcassets/Kubai, static-only there) and
/// gift.fill in the system style).
struct FestivalBanner: View {
    let festival: AlohaFestivalFeed.Festival
    var large = false
    @Environment(\.colorScheme) private var scheme

    private var metrics: (icon: CGFloat, title: CGFloat, subtitle: CGFloat, height: CGFloat, padding: CGFloat) {
        large ? (64, 30, 15, 150, 20) : (50, 23, 13, 110, 16)
    }

    var body: some View {
        let m = metrics
        HStack(spacing: m.padding * 0.75) {
            GlyphTile(symbol: "k-gift-red", tint: .primary, size: m.icon, bold: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(festival.greeting)
                    .font(.system(size: m.title, weight: .bold))
                    .lineLimit(2)
                if let subtitle = festival.subtitle?.text, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: m.subtitle, weight: .medium))
                        .foregroundStyle(Color(festival: festival.colors?.secondaryText) ?? .white.opacity(0.88))
                        .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color(festival: festival.colors?.text) ?? .white)
        .padding(m.padding)
        .frame(maxWidth: .infinity, minHeight: m.height, alignment: .leading)
        .background {
            if let background = festival.background, let url = URL(string: background) {
                CachedCoverImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ThemeCanvas(palette: festival.style.theme.palette, dark: true, festival: festival.style)
                }
                .overlay { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing) }
            } else {
                ThemeCanvas(palette: festival.style.theme.palette, dark: scheme == .dark, festival: festival.style)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
        .accessibilityElement(children: .combine)
    }
}

/// The holiday's page, laid out as Yingxia's is, in its
/// layers (Yingxia `FestivalPage`, App/FestivalViews
/// .swift:171-291): behind the whole page the scene's
/// background picture under its veil
/// (`FestivalBackground`, App/FestivalScene.swift:
/// 96-153); over the top of the hero the scene's
/// overlay — the holiday's big picture, transparent
/// around the artwork, as wide as the page at its own
/// shape, scrolling away with the hero
/// (`FestivalOverlay`, App/FestivalScene.swift:139-153,
/// hung over the pager at App/FestivalViews.swift:
/// 220-229); the greeting and its line at the hero's
/// foot (`FestivalHeroPager`, App/FestivalHero.swift:
/// 194-270); then rows of its songs and its playlists
/// (music only: no films, live channels or
/// subscriptions, and Holiday Playlists in their place,
/// Jack 2026-12-30). A hero clip, when one is
/// published, plays in the hero backdrop over the
/// background (`FestivalHeroBackdrop`, App/FestivalHero
/// .swift:134-173); with no clip and no background of
/// its own the hero is the style's theme canvas with
/// its ornaments (scenery, App/FestivalViews.swift:214).
/// Everything on it — the big picture, the background,
/// the colours, the songs and the playlists — is
/// whatever Jack publishes in `festival.json` on
/// GitHub, re-asked every quarter hour, so it is
/// dynamic, not fixed in the package. Yingxia's songs
/// are the same: the published few, matched by name in
/// the music sources as they come up
/// (FestivalFeed.swift:82-151, App/Festivals.swift:
/// 224-255). Yingxia's drawn scene
/// (FestivalAtmosphere.swift and its Metal sky) and
/// drifting weather are not ported — Aloha has no such
/// shader; the published background and overlay are
/// the page's picture, as in Yingxia's own feed.
struct FestivalPageView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @State private var festivals = AlohaFestivals.shared
    @State private var selection = 0
    @State private var scrollY: CGFloat = 0
    @State private var onScreen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var foreground = AlohaForegroundState.shared

    /// Discover's hero height on iOS (Yingxia
    /// App/DiscoverTVLayout.swift:32-43).
    private static func heroHeight(_ width: CGFloat) -> CGFloat {
        width < 600 ? width * 1.5 : min(720, width * 0.65)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let heroHeight = Self.heroHeight(width)
            if let festival = festivals.current {
                let heroes = festival.heroes ?? []
                let hero = heroes.indices.contains(selection) ? heroes[selection] : nil
                ZStack(alignment: .top) {
                    FestivalHeroBackdrop(festival: festival, hero: hero, scrollY: scrollY,
                                         size: CGSize(width: width, height: heroHeight),
                                         playing: onScreen && foreground.isActive && !reduceMotion)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 30) {
                            FestivalHeroPager(festival: festival, heroes: heroes,
                                              selection: $selection, playing: onScreen && foreground.isActive)
                                .frame(width: width, height: heroHeight)
                                .overlay(alignment: .top) {
                                    if let overlay = festival.scene?.overlay(upright: proxy.size.height > width) {
                                        FestivalOverlay(media: overlay, width: width, maxHeight: heroHeight,
                                                        playing: onScreen && foreground.isActive && !reduceMotion)
                                    }
                                }
                            FestivalRows(festival: festival, viewModel: viewModel)
                        }
                        .padding(.bottom, 28)
                        .background {
                            GeometryReader { inner in
                                Color.clear.preference(key: FestivalScrollKey.self,
                                                       value: -inner.frame(in: .named("festivalScroll")).minY)
                            }
                        }
                    }
                    .coordinateSpace(name: "festivalScroll")
                    .onPreferenceChange(FestivalScrollKey.self) { value in
                        // Past the hero nothing follows the
                        // scroll, so the offset stops there
                        // (FestivalViews.swift:218-222).
                        let y = min(value, heroHeight)
                        if scrollY != y { scrollY = y }
                    }
                    .scrollIndicators(.hidden)
                }
                .background { FestivalBackground(festival: festival, scrollY: scrollY, heroHeight: heroHeight,
                                                 playing: onScreen && foreground.isActive && !reduceMotion) }
                .foregroundStyle(Color(festival: festival.colors?.text) ?? .white)
                .tint(Color(festival: festival.colors?.accent))
                .environment(\.colorScheme, .dark)
            }
        }
        .ignoresSafeArea(edges: .top)
        .alohaPlayerInset(player: viewModel.player)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onAppear {
            onScreen = true
            if let festival = festivals.current { festivals.markOpened(festival) }
        }
        .onDisappear { onScreen = false }
        .task { await festivals.check() }
    }
}

private struct FestivalScrollKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The hero's backdrop: a published clip when there is
/// one, else the style's scene until a clip plays —
/// and nothing at all when the page has a background
/// of its own, so the background shows behind the
/// overlay's big picture (Yingxia
/// `FestivalHeroBackdrop`, App/FestivalHero.swift:
/// 134-173; scenery off with an own background,
/// App/FestivalViews.swift:212-215). Fades into the
/// page at its foot and drifts up as the page
/// scrolls.
private struct FestivalHeroBackdrop: View {
    let festival: AlohaFestivalFeed.Festival
    let hero: AlohaFestivalFeed.Hero?
    let scrollY: CGFloat
    let size: CGSize
    let playing: Bool

    var body: some View {
        let y = max(0, scrollY)
        ZStack {
            if let video = hero?.video(upright: size.height > size.width) {
                FestivalMediaView(video: video, poster: nil,
                                  playing: playing && y < size.height * 0.35)
            } else if !festival.hasOwnBackground {
                ThemeCanvas(palette: festival.style.theme.palette, dark: true, festival: festival.style)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55),
                                   .init(color: .black.opacity(0.85), location: 0.7),
                                   .init(color: .black.opacity(0.35), location: 0.87),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        // Duo right rail: the hero backdrop is the one
        // background view inside the safe area and the
        // system mirrors it, blurred, under the vertical
        // native bar — Apple's documented form
        // (backgroundExtensionEffect(), Preparing your
        // app for iPhone Duo), the same as the detail
        // cover plate (AlohaPluginBrowse.swift:10578).
        // The scene background itself fills the whole
        // window behind the rail and the overlay's big
        // picture stays inside the safe area, so the two
        // never meet in a seam or duplicate the subject
        // under the rail (Jack 2026-12-30 19:41 HST).
        .alohaBackgroundExtension(isEnabled: true)
        .offset(y: -y * 0.6)
        .opacity(max(0, 1 - y / max(size.height, 1)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What the hero shows over its picture: the greeting
/// (its artwork, or its text in the published colour and
/// glow), its line and the page dots; a swipe moves
/// between big pictures (Yingxia `FestivalHeroPager` /
/// `FestivalTitle`, App/FestivalHero.swift:186-290,
/// App/FestivalScene.swift:129-155, iOS metrics; the
/// metal lettering is not ported, the published colour
/// or white stands in).
private struct FestivalHeroPager: View {
    let festival: AlohaFestivalFeed.Festival
    let heroes: [AlohaFestivalFeed.Hero]
    @Binding var selection: Int
    let playing: Bool

    private var hero: AlohaFestivalFeed.Hero? { heroes.indices.contains(selection) ? heroes[selection] : nil }

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                title
                if let subtitle = (hero?.subtitle ?? festival.subtitle)?.text, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color(festival: festival.colors?.secondaryText) ?? .white.opacity(0.9))
                        .multilineTextAlignment(.center).lineLimit(2)
                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                }
            }
            .id(selection)
            .transition(.opacity)
            if heroes.count > 1 { dots }
        }
        .padding(.horizontal, 30).padding(.bottom, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) * 1.5,
                  abs(value.translation.width) > 50, heroes.count > 1 else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                selection = (selection + (value.translation.width < 0 ? 1 : -1) + heroes.count) % heroes.count
            }
        })
        .accessibilityIdentifier("festival.hero")
    }

    @ViewBuilder private var title: some View {
        if hero?.title == nil, let art = festival.titleImage, let url = URL(string: art.url.text) {
            let aspect = CGFloat(art.aspect ?? 3)
            let height: CGFloat = 40 * 2.2
            CachedCoverImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: { Color.clear }
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: height * aspect, maxHeight: height)
            .accessibilityElement()
            .accessibilityLabel(festival.greeting)
            .accessibilityAddTraits(.isHeader)
        } else {
            let color = Color(festival: festival.colors?.title) ?? .white
            let glow = Color(festival: festival.colors?.titleGlow) ?? color
            Text(hero?.title?.text ?? festival.greeting)
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.55), radius: 0.5, y: 1.2)
                .shadow(color: glow.opacity(0.5), radius: 40 * 0.35)
        }
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(heroes.indices, id: \.self) { index in
                Capsule().fill(.white.opacity(index == selection ? 1 : 0.35))
                    .frame(width: index == selection ? 18 : 7, height: 7)
                    .frame(height: 24).contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeInOut(duration: 0.35)) { selection = index } }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: selection)
        .accessibilityHidden(true)
    }
}

/// Behind the page, filling the screen: the published
/// background picture or clip under a veil of its colour
/// that deepens as the rows scroll up; or its colour; or
/// the style's theme canvas with its ornaments (Yingxia
/// `FestivalBackground` / `FestivalVeil`,
/// App/FestivalScene.swift:81-124).
private struct FestivalBackground: View {
    let festival: AlohaFestivalFeed.Festival
    let scrollY: CGFloat
    let heroHeight: CGFloat
    let playing: Bool

    var body: some View {
        let color = Color(festival: festival.colors?.background)
        GeometryReader { proxy in
            ZStack {
                if let media = festival.scene?.background(upright: proxy.size.height > proxy.size.width) {
                    color ?? .black
                    FestivalMediaView(video: media.video, poster: media.poster, playing: playing)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    veil(color ?? .black)
                } else if let background = festival.background {
                    color ?? .black
                    FestivalMediaView(video: nil, poster: background, playing: false)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                    veil(color ?? .black)
                } else if let color {
                    color
                } else {
                    ThemeCanvas(palette: festival.style.theme.palette, dark: true, festival: festival.style)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func veil(_ color: Color) -> some View {
        let share = heroHeight > 0 ? min(1, max(0, scrollY) / heroHeight) : 0
        return LinearGradient(colors: [color.opacity(0.05 + 0.45 * share), color.opacity(0.4 + 0.3 * share)],
                              startPoint: .top, endPoint: .bottom)
    }
}

/// The holiday's ornaments over the top of its page, as
/// wide as the page at the clip's own shape (Yingxia
/// `FestivalOverlay`, App/FestivalScene.swift:114-124).
private struct FestivalOverlay: View {
    let media: AlohaFestivalFeed.Media
    let width: CGFloat
    let maxHeight: CGFloat
    let playing: Bool

    var body: some View {
        let height = min(maxHeight, width / CGFloat(media.aspect ?? 4))
        FestivalMediaView(video: media.video, poster: media.poster, playing: playing, fit: true)
            .frame(width: width, height: height)
            .clipped()
            .allowsHitTesting(false)
    }
}

/// A published picture, or a clip looping muted over its
/// poster while `playing` (Yingxia `FestivalLoop` /
/// `FestivalImage`, App/FestivalScene.swift:41-79; the
/// clip streams, Aloha does not cache it to Caches as
/// Yingxia's FestivalAssetCache does).
private struct FestivalMediaView: View {
    let video: String?
    let poster: String?
    let playing: Bool
    /// The overlay's big picture keeps its whole shape
    /// inside its frame (Yingxia `FestivalImage` fit,
    /// App/FestivalScene.swift:41-79); a background
    /// fills the screen.
    var fit = false

    var body: some View {
        ZStack {
            if let poster, let url = URL(string: poster) {
                CachedCoverImage(url: url) { image in
                    if fit { image.resizable().scaledToFit() }
                    else { image.resizable().scaledToFill() }
                } placeholder: { Color.clear }
            }
            if let video, let url = URL(string: video) {
                FestivalVideoView(url: url, playing: playing)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One clip looping muted (Yingxia `FestivalClipPlayer` /
/// `FestivalVideoLayer`, App/FestivalHero.swift:64-135,
/// 330-355; no sound button — Aloha's page is music, the
/// clip stays muted under it).
private struct FestivalVideoView: UIViewRepresentable {
    let url: URL
    let playing: Bool

    final class Host: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        var loaded: URL?
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isOpaque = false
            backgroundColor = .clear
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            video.videoGravity = .resizeAspectFill
            video.player = player
        }
        required init?(coder: NSCoder) { nil }
        func load(_ url: URL, playing: Bool) {
            if loaded != url {
                loaded = url
                looper?.disableLooping()
                player.removeAllItems()
                looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            }
            if playing { player.play() } else { player.pause() }
        }
        func stop() {
            player.pause()
            looper?.disableLooping()
            looper = nil
            player.removeAllItems()
            loaded = nil
        }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.load(url, playing: playing)
        return host
    }
    func updateUIView(_ host: Host, context: Context) { host.load(url, playing: playing) }
    static func dismantleUIView(_ host: Host, coordinator: ()) { host.stop() }
}

/// The page under the hero: its songs and its playlists,
/// as rows of covers (Yingxia `FestivalRows`,
/// App/FestivalViews.swift:294-362, music only).
private struct FestivalRows: View {
    let festival: AlohaFestivalFeed.Festival
    @ObservedObject var viewModel: AlohaViewModel
    @State private var festivals = AlohaFestivals.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            if let songs = festival.music, !songs.isEmpty {
                FestivalMusicSection(title: L.string("Holiday Music"), songs: songs) { index in
                    festivals.playSongs(songs, from: index, festival: festival, on: viewModel.player)
                }
            }
            if let playlists = festival.playlists, !playlists.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    FestivalHeader(title: L.string("Holiday Playlists"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 13) {
                            ForEach(playlists) { playlist in
                                // A real catalog playlist in
                                // Aloha's own playlist framework
                                // page, as every other playlist
                                // opens (Jack 2026-12-30); until
                                // it resolves the card is inert,
                                // never an invented page.
                                if let collection = festivals.resolvedPlaylists[playlist.id] {
                                    NavigationLink {
                                        MusicCollectionView(collection: collection, viewModel: viewModel)
                                    } label: {
                                        FestivalPlaylistCard(playlist: playlist, collection: collection)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("festival.playlist." + playlist.id)
                                } else {
                                    FestivalPlaylistCard(playlist: playlist, collection: nil)
                                        .accessibilityIdentifier("festival.playlist." + playlist.id)
                                }
                            }
                        }
                        .padding(.horizontal, 17)
                    }
                    .task {
                        for playlist in playlists { festivals.resolvePlaylist(playlist) }
                    }
                }
            }
        }
    }
}

/// A row's heading, as Discover's (Yingxia
/// `FestivalHeader`, App/FestivalViews.swift:364-377;
/// iOS gutter 17, heading 16/32, spacing 13,
/// App/DiscoverTVLayout.swift:32-43).
private struct FestivalHeader: View {
    let title: String
    var trailing: AnyView?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            trailing
        }
        .frame(height: 32, alignment: .top)
        .padding(.horizontal, 17)
    }
}

/// Songs as a row of covers: Play All, or one and the
/// ones after it (Yingxia `FestivalMusicSection`,
/// App/FestivalViews.swift:379-430).
private struct FestivalMusicSection: View {
    let title: String
    let songs: [AlohaFestivalFeed.Song]
    let play: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FestivalHeader(title: title, trailing: AnyView(playAll))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 13) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        FestivalSongCard(song: song) { play(index) }
                    }
                }
                .padding(.horizontal, 17)
            }
        }
    }

    private var playAll: some View {
        Button { play(0) } label: {
            Label(L.string("coda.playAll"), systemImage: "play.fill")
                .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
        .accessibilityIdentifier("festival.music.playAll")
    }
}

/// A real playlist's cover with its title and line under
/// it, as the song cards are; until the catalog playlist
/// resolves, the published cover and title stand in, a
/// spinner over it, and no catalog answering says so
/// (Jack 2026-12-30: a real playlist, not a fake one).
private struct FestivalPlaylistCard: View {
    let playlist: AlohaFestivalFeed.Playlist
    let collection: MusicCollection?
    @State private var festivals = AlohaFestivals.shared
    private let side: CGFloat = 148

    var body: some View {
        let missing = festivals.missingPlaylists.contains(playlist.id)
        VStack(alignment: .leading, spacing: 0) {
            CachedCoverImage(url: (collection?.artworkURLString ?? playlist.cover).flatMap(URL.init(string:))) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ThemeCanvas(palette: (festivals.current?.style.theme ?? .classic).palette, dark: true,
                            festival: festivals.current?.style)
                    .overlay { GlyphTile(symbol: "k-gift-red", tint: .primary, size: 44, bold: true) }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
            .overlay {
                if collection == nil && !missing {
                    ProgressView().padding(10).glassSurface(.regular, in: Circle())
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(collection?.title ?? playlist.title.text).font(.subheadline).lineLimit(1)
                Text(line(missing: missing))
                    .font(.caption).foregroundStyle(.white.opacity(0.56)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        }
        .frame(width: side)
        .opacity(missing ? 0.55 : 1)
    }

    /// The real playlist's line: its creator, its song
    /// count, its platform — as the collection page's
    /// details line reads (MusicCollectionView).
    private func line(missing: Bool) -> String {
        if missing { return L.string("Not found in music sources") }
        guard let collection else {
            return playlist.subtitle?.text ?? L.string("Holiday Playlists")
        }
        var parts: [String] = []
        if let subtitle = collection.subtitle, !subtitle.isEmpty { parts.append(subtitle) }
        if let count = collection.trackCount {
            parts.append(String(format: L.string("home.tracksCount"), count))
        }
        parts.append(L.platformName(collection.platform))
        return parts.joined(separator: " · ")
    }
}

/// A song's cover with its title and artists under it;
/// while it's being looked for, a spinner on it (Yingxia
/// `FestivalSongCard`, FestivalViews.swift:398-430; Aloha's
/// shelf card width and caption sizes).
private struct FestivalSongCard: View {
    let song: AlohaFestivalFeed.Song
    let play: () -> Void
    @State private var festivals = AlohaFestivals.shared
    private let side: CGFloat = 148

    var body: some View {
        let missing = festivals.missingSongs.contains(song.id)
        Button(action: play) {
            VStack(alignment: .leading, spacing: 0) {
                CachedCoverImage(url: coverURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ThemeCanvas(palette: (festivals.current?.style.theme ?? .classic).palette, dark: true,
                                festival: festivals.current?.style)
                        .overlay { GlyphTile(symbol: "k-gift-red", tint: .primary, size: 44, bold: true) }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.5) }
                .overlay {
                    if festivals.findingSong == song.id {
                        ProgressView().padding(10).glassSurface(.regular, in: Circle())
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.system(size: 13)).lineLimit(1)
                    Text(missing ? L.string("Not found in music sources") : song.artists.joined(separator: " / "))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.56)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
            .frame(width: side)
        }
        .buttonStyle(.plain)
        .disabled(missing)
        .opacity(missing ? 0.55 : 1)
        .accessibilityIdentifier("festival.song." + song.title)
    }

    private var coverURL: URL? {
        if let found = festivals.foundSongs[song.id]?.coverURLString { return URL(string: found) }
        return song.cover.flatMap(URL.init(string:))
    }
}
