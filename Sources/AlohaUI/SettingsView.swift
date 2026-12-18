import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Security
import AVFoundation
import PhotosUI
import Network

// MARK: - Glass card settings (1.0.118, Yingxia SettingsDashboard)
//
// Jack 2026-12-11: the music settings page takes Yingxia's
// app-settings frame style — glass cards on the colour theme's
// canvas, under EVERY theme including Classic (Classic's own
// palette paints the canvas; no plain unthemed page). Yingxia
// keeps the grouped Form and makes each section read as one
// frosted card: rows get a glass background and the list rounds
// the section's first/last rows (`SettingsCardSection` /
// `settingsRows(glass:)`, `App/SettingsView.swift`), cards sit
// 20pt apart (`.listSectionSpacing(20)`) over the theme canvas
// plus a slow glow (`SettingsGlow`, `App/SettingsDashboard.swift`).
// Adaptations: the glow's blooms take the theme's decor/accent
// colours instead of Yingxia's fixed app-icon colours, so the
// colouring follows the picked theme (Jack: "配色也要应用配色
// 主题"); Classic's canvas is its palette backdrop (pale in
// light, navy in dark). The settings store travels in the
// environment from the settings page and each page observes
// it, so pushed pages and sheets recolour live when the theme
// changes (1.0.122); pages opened outside Settings
// (Now Playing's Sound/Lyrics sheets, forced dark) get no theme
// and keep their plain form.
//
// (1.0.120) Jack, on device: the sections read as flat pale
// cards, "没有玻璃框体", and the switches were still iOS
// green. The veil formula was Yingxia's verbatim
// (`SettingsGlassRow`, `App/SettingsDashboard.swift:56-72`);
// what defines Yingxia's dashboard cards as glass frames is
// the plate around them (`SettingsGlassPlate`, :74-90): a
// white fill under real glass (`glassSurface(.regular)`) with
// a 1pt `Color.primary` stroke (0.1 light / 0.16 dark).
// Toggles and picker values take the theme accent (see
// `SettingsGlassPageModifier`): Yingxia deliberately keeps
// switches iOS green (`settingsSwitch`,
// `App/SettingsView.swift:1011-1017`) and the form on the
// system blue (`systemAccent`, :217-224; `settingsForm`,
// :966-968) — Jack overrode both on 2026-12-11.
//
// (1.0.122) The 1.0.120 attempt at that plate edge — each
// row background reported its frame and the page stroked the
// perimeter of each run of rows in an overlay, over a soft
// shadow — drew outlines offset from the cards, over
// footnotes and headers, with empty boxes between sections
// (Jack's screenshot, 2026-12-11 03:11 HST: "乱七八糟了").
// Jack: "修改回去之前那种吧框体吧，然后设置页的其他页也
// 应用上" — back to the previous frame, applied to the
// settings sub-pages too. So the overlay, the frame
// reporting and the shadow are gone and the card is the
// 1.0.119 construction again: grouped Form, glass row
// backgrounds, theme canvas (+ glow on the main page),
// cards 20pt apart. Every settings surface takes the same
// construction through `settingsGlassRows()` +
// `settingsGlassPage()`: the main page (LX / extensions /
// servers / local sections included), Color Theme, Sound,
// Lyrics Appearance, the TTML mirror editor, the My Lyrics
// Server editor and the music server editor. The 1.0.120
// theme tinting stays.

/// (1.0.122) The environment carries the settings STORE, not
/// a `PluginSettings` snapshot: the snapshot was taken by the
/// main settings page, and while a sub-page (the theme
/// picker) covers it, that page does not recompute — so the
/// pushed page kept painting the old palette and the theme
/// only took effect after switching pages (Jack 2026-12-11
/// 03:14 HST: "配色主题需要即时生效，现在要切页才生效").
/// Pages observe the store themselves
/// (`SettingsGlassPageContent`), so a pick — or a custom
/// colour edit — recolours the page it was made on at once.
// (1.0.128) The store is threaded EXPLICITLY to every
// settings page, never through the environment: the
// environment value was set on the settings form inside its
// NavigationStack (1.0.122), and it did not reach pushed
// pages or sheets on device — Sound, Lyrics Appearance,
// Color Theme and the editors stayed plain, and picking a
// theme did not recolour the page it was picked on (Jack
// 2026-12-11 03:56 HST: "设置页还有好多子页没修改框体和
// 配色主题，而且设置页的配色也没有即时生效"). Every page
// now receives the one shared store as a parameter and
// observes it in `SettingsGlassPageContent`.

/// Light behind the settings page (Yingxia `SettingsGlow`,
/// `App/SettingsDashboard.swift`): three slow radial blooms over
/// the theme canvas, drifting on a 16-second autoreversing ease.
/// Bloom colours are the theme's decor/accent (see above);
/// opacities, radii and drift positions are Yingxia's.
struct SettingsGlowView: View {
    let settings: PluginSettings
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let strength = scheme == .dark ? 1.0 : 0.6
            let decor = settings.themePalette.regions?.decor ?? ThemeRegions.standardDecor
            ZStack {
                bloom(decor[1], radius: w * 0.95, opacity: 0.5 * strength)
                    .position(x: drift ? w * 0.12 : w * 0.3, y: drift ? h * 0.02 : h * 0.08)
                bloom(decor[0], radius: w * 0.8, opacity: 0.34 * strength)
                    .position(x: drift ? w * 0.95 : w * 0.8, y: drift ? h * 0.26 : h * 0.18)
                bloom(settings.themePalette.accent, radius: w * 0.85, opacity: 0.2 * strength)
                    .position(x: drift ? w * 0.25 : w * 0.4, y: drift ? h * 0.72 : h * 0.62)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // Jack 2026-12-11 23:23 HST: page slowly expands/shrinks —
        // glow stays static (no 16s drift animation).
    }

    private func bloom(_ color: Color, radius: CGFloat, opacity: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(opacity * 0.35), color.opacity(0)],
                                 center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
    }
}


/// Yingxia `UnclippedListCell` (SettingsDashboard.swift:137-172).
private struct AlohaUnclippedListCell: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ anchor: Anchor, context: Context) {}
    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) { anchor.release() }
    final class Anchor: UIView {
        private weak var cell: UICollectionViewCell?
        private var clipped: NSKeyValueObservation?
        private var wasClipping = true
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; accessibilityElementsHidden = true }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = window == nil ? nil : superview
            while let current = view, !(current is UICollectionViewCell) { view = current.superview }
            let found = view as? UICollectionViewCell
            guard found !== cell else { return }
            release(); guard let found else { return }
            cell = found; wasClipping = found.clipsToBounds; found.clipsToBounds = false
            clipped = found.layer.observe(\.masksToBounds, options: [.new]) { layer, _ in
                if layer.masksToBounds { layer.masksToBounds = false }
            }
        }
        func release() { clipped?.invalidate(); clipped = nil; cell?.clipsToBounds = wasClipping; cell = nil }
    }
}

/// Yingxia `SettingsCardButtonStyle` (SettingsDashboard.swift:102-114).
struct AlohaSettingsCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.iconActive, configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 1), value: configuration.isPressed)
    }
}

/// A row of a frosted card, edge to edge (Yingxia
/// `SettingsGlassRow`, `App/SettingsDashboard.swift:56-72`):
/// over the glow a white veil that keeps the glow's colour;
/// elsewhere a near-white frost. Material rather than glass,
/// which would light every row's edge.
struct SettingsGlassRowView: View {
    var onGlow: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if onGlow {
            Rectangle().fill(.white.opacity(colorScheme == .dark ? 0.1 : 0.45))
        } else {
            Rectangle().fill(.white.opacity(colorScheme == .dark ? 0.05 : 0.75)).frostedSurface(in: Rectangle())
        }
    }
}

extension View {
    /// Yingxia `settingsCardRow()` (SettingsDashboard.swift:125-131):
    /// card rows sit directly on the glow canvas — transparent
    /// row background, zero insets, no separator, NO outer
    /// wrapping card (Jack 2026-12-11: iCloud/外观被套一起了).
    func settingsCardRow() -> some View {
        // Yingxia SettingsDashboard.swift:125-131 incl.
        // UnclippedListCell (:137-172): cards draw past cell.
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .background { AlohaUnclippedListCell() }
    }

    /// Row button: plain, so the page accent tint (switches /
    /// selected values only) does not paint normal row text
    /// accent — Jack 2026-12-14 plugin settings screenshot:
    /// account / library titles and values all pink.
    func settingsFormRowButton() -> some View { buttonStyle(KubaiRowButtonStyle()) }
}

/// Yingxia `SettingsIcon` (App/SettingsView.swift:838-869) +
/// `FormMetrics`: kubai artwork 30*1.12=33.6 in a
/// 30 frame, no plate, grey-tint rows desaturate coloured
/// art; system symbol 14 semibold on tertiarySystemFill
/// 30x30 radius 7.8. The artwork draws through
/// `KubaiGlyph` so row icons play their Yingxia motion on
/// press whole-project (Jack 2026-12-17); size, grey rule
/// and layout unchanged.
struct SettingsIconTile: View {
    let symbol: String
    var tint: Color = .gray
    @Environment(\.iconActive) private var active
    @AppStorage(IconStyle.key) private var style = IconStyle.kubai
    var body: some View {
        if style == .kubai, let artwork = KubaiSymbols.artwork(symbol, tint: tint) {
            KubaiGlyph(name: artwork, side: 30 * 1.12,
                       active: active,
                       enabled: !(tint == .gray && !artwork.hasSuffix("-gray")))
                .frame(width: 30 * 1.12, height: 30 * 1.12)
                .grayscale(tint == .gray && !artwork.hasSuffix("-gray") ? 1 : 0)
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint == .black ? Color.primary : tint)
                .frame(width: 30, height: 30)
                .background(Color(uiColor: .tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 30 * 0.26, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

/// Yingxia `FormLabel` (SettingsView.swift:857-876): icon
/// tile, title in primary (black), optional caption subtitle.
struct SettingsFormLabel: View {
    let symbol: String
    var tint: Color = .gray
    let title: String
    var subtitle: String? = nil
    /// Normal text stays primary; theme accent is only for
    /// selected/highlight (Jack, whole-app theme rule).
    var titleColor: Color = .primary
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(titleColor)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: { SettingsIconTile(symbol: symbol, tint: tint) }
    }
}

/// Yingxia `BackupActionLabel` (BackupViews.swift:150-162):
/// FormLabel, spacer, value or spinner; whole row tappable.
/// Title colour follows the Aloha colour theme so
/// the title is black, not the icon's colour.
struct SettingsActionLabel: View {
    let symbol: String
    var tint: Color = .gray
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var busy = false
    var titleColor: Color = .primary
    var body: some View {
        HStack(spacing: 8) {
            SettingsFormLabel(symbol: symbol, tint: tint, title: title, subtitle: subtitle,
                              titleColor: titleColor)
                .lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            if busy { ProgressView().controlSize(.small) }
            else if let value { Text(value).lineLimit(1).foregroundStyle(.secondary) }
        }
        .contentShape(Rectangle())
    }
}

extension View {
    /// Section rows as one frosted card (Yingxia
    /// `settingsRows(glass: true)`): apply to the Form's content
    /// Group. No store (outside Settings): rows stay plain.
    /// (1.0.133) Glow defaults ON for every settings page:
    /// sub-pages took the off-glow frost formula (white
    /// 0.05/0.75 + ultraThinMaterial, no blooms) while the
    /// settings home took the on-glow veil (white 0.1/0.45
    /// over the blooms), so their cards were a different kind
    /// (Jack 2026-12-11 04:44 HST: "设置页，其他子页的框体
    /// 不是设置页首页那种"). Yingxia's `settingsForm` puts
    /// glow on its main page only; Jack's ruling governs —
    /// every settings page renders the home page's card.
    @ViewBuilder func settingsGlassRows(store: PluginSettingsStore?, glow: Bool = true) -> some View {
        modifier(SettingsGlassRowsModifier(store: store, glow: glow))
    }

    /// The glass settings page chrome (Yingxia `settingsForm`):
    /// theme canvas for every theme including Classic, glow
    /// on every settings page (1.0.133, see above), cards
    /// 20pt apart, 14pt above the first card. No store: the
    /// plain form, unchanged.
    @ViewBuilder func settingsGlassPage(store: PluginSettingsStore?, glow: Bool = true) -> some View {
        modifier(SettingsGlassPageModifier(store: store, glow: glow))
    }
}

private struct SettingsGlassRowsModifier: ViewModifier {
    var store: PluginSettingsStore?
    var glow: Bool = false
    func body(content: Content) -> some View {
        if store != nil {
            content.listRowBackground(SettingsGlassRowView(onGlow: glow))
        } else {
            content
        }
    }
}

private struct SettingsGlassPageModifier: ViewModifier {
    var store: PluginSettingsStore?
    var glow: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if let store {
            SettingsGlassPageContent(store: store, glow: glow) { content }
        } else {
            content
        }
    }
}

/// The glass page chrome, observing the settings store so a
/// theme pick (or custom colour edit) recolours this page
/// immediately, without waiting for the covered settings page
/// to recompute and re-seed the environment (1.0.122).
private struct SettingsGlassPageContent<Content: View>: View {
    @ObservedObject var store: PluginSettingsStore
    var glow: Bool
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = store.settings
        content
            .formStyle(.grouped)
            .frame(maxWidth: .infinity)
            .scrollContentBackground(.hidden)
            .listSectionSpacing(20)
            // (1.0.120) Switches, picker values, sliders,
            // links and checkmarks take the theme's accent
            // (Jack 2026-12-11), overriding Yingxia's iOS-green
            // switches and system-blue form tint — Classic
            // included (1.0.126: its dark accent is the neutral
            // grey darkened, no longer near-white).
            .tint(theme.themePalette.accent)
            .background {
                ThemeCanvas(palette: theme.themePalette, dark: scheme == .dark)
                    .ignoresSafeArea()
                if glow { SettingsGlowView(settings: theme) }
            }
    }
}

// MARK: - Settings page (1.0.9 rewrite, Yingxia §4)
//
// Outer shell: NavigationStack, title "设置", .inline, "完成"
// button top-right (dismiss). Sections in order:
//   1. 音质 Picker (无损优先 / 仅无损 / 高 320 kbps / 标准
//      128 kbps) + the full Yingxia footnote (1.0.47: the
//      lyrics + resume toggles that used to sit here are gone —
//      Yingxia `MusicSettingsView` has no such toggles,
//      `MusicPlayerViews.swift:595-600`).
//   2. 播放器样式 Picker (标准 / 玻璃 / 录音室 / 黑胶); glass
//      adds a light tint slider and a dark tint slider (0–150%,
//      step 5%; 1.0.102, Yingxia `MusicPlayerSkins.swift:321-360`:
//      the single 0–100% slider is split per theme); footnote +
//      Pro note (free tries left, one line per Pro style).
//   3. 自动同步 interval (kept — Yingxia has no such setting,
//      but the plugin's saved YouTube/Spotify playlists
//      re-fetch on it: `AlohaHomeView.autoSyncIfNeeded` reads
//      `settingsStore.autoSyncInterval`, so the row must stay
//      editable. Restored 1.0.47 after the audit deleted it on
//      the mistaken claim that nothing read it.)
//   4. 播放渠道: one Toggle per channel (name + subtitle);
//      keyed channels get a TextField for the key as a
//      separate row after the toggles (Yingxia); footer is
//      the subscription file's notes (multiple paragraphs).
//      (1.0.47: the "刷新订阅" button is gone — Yingxia has
//      no refresh button in settings, and the home view
//      already refreshes the subscription on launch.)
//   4b. 锁屏/车载歌词行 (Yingxia order: after channels).
//   4c. 歌词外观 (1.0.102, Yingxia `MusicPlayerViews.swift:698-714`):
//      "Lyrics Appearance" 行 + 取值 (Default/Custom)，进歌词
//      外观页（字体/字号/行距/三色/重置/显示下一行/悬浮歌词）。
//   5. TTML 歌词: "在线 TTML 歌词" switch + "AMLL TTML DB
//      地址" button (value "AMLL 官方服务" / "自定义镜像",
//      opens the mirror editor) + "AMLL TTML DB" link; two
//      footnote paragraphs. Mirror editor: TextField "镜像地址"
//      (must be an HTTPS address containing %s, %p optional) +
//      "保存" + "使用官方服务".
//   5b. 我的歌词服务器 (1.0.102, Yingxia
//      `MusicOnlineLyricsSettings.swift:124-168,170-229`):
//      "Use My Lyrics Server" 开关 + "Server Address" 行，进编
//      辑器（HTTPS 地址，{title}/{artist}/{album}/{duration}
//      占位或查询项，返回 LRC/TTML/JSON）。
//   6. 音乐源 row to 来源与账号, last (Yingxia
//      MusicPlayerViews.swift:1168-1187; no LX /
//      extensions / servers / local sections here —
//      they live on the Sources page).
//
// The source-health section is gone (1.0.9): the `healthStore`
// init parameter is kept only so AlohaModule's call site
// still compiles — the store itself is untouched and the
// resolver keeps recording health in the background. Changes
// apply immediately (the store persists on every change and the
// player reads the live settings); no restart is needed.

enum SettingsRoute: Hashable {
    case iCloud, appearance, music, playback, lyrics, sources, backup, diagnostics, storage, accounts, plugins, about
}

/// Settings navigation carries VALUES in the stack path,
/// Coda's way (`Destination.settings(SettingsPage)`,
/// Navigation.swift:148-174, registered once on the stack
/// at :195-203). The previous construction set a shared
/// singleton route/subroute and pushed with
/// `navigationDestination(item:)` inside the settings
/// page: the pushed value landed in the plugin stack's
/// path with no `for:` registration to resolve it after a
/// hierarchy rebuild, and a route left over from an
/// earlier visit re-pushed its page when Settings was
/// re-entered — cards and options landing on the wrong
/// page in the Gnoix plugin's More -> Settings (Jack
/// 2026-12-16). Value links resolve from the one
/// registration in `settingsContent`, and the path the
/// stack already holds is the only state.
@MainActor
final class AlohaSettingsSubrouteStore {
    static let shared = AlohaSettingsSubrouteStore()
    /// Second-level destination builders, keyed by link
    /// id. The link registers its builder when it appears;
    /// the single `for:` registration in `settingsContent`
    /// resolves the pushed id through here. The registry
    /// outlives a hierarchy rebuild in-process, so a
    /// subpage already in the path still resolves even
    /// before its (covered) link row re-appears.
    private var builders: [String: () -> AnyView] = [:]

    func register(id: String, builder: @escaping () -> AnyView) {
        builders[id] = builder
    }

    func destination(id: String) -> AnyView? {
        builders[id]?()
    }
}

struct AlohaSettingsSubrouteID: Identifiable, Hashable { let id: String }

/// A settings row that pushes `destination` as a path
/// value (see `AlohaSettingsSubrouteStore`). Form rows
/// get the chevron a `NavigationLink` drew; card/toolbar
/// rows already carry their own, so they opt out.
struct AlohaPreservedSettingsLink<Destination: View, Label: View>: View {
    let id: String
    var showsChevron = true
    @ViewBuilder var destination: () -> Destination
    @ViewBuilder var label: () -> Label
    /// Row-wide press for the label's Kubai artwork:
    /// Form/List NavigationLinks do not drive a custom
    /// ButtonStyle's isPressed, so publish iconActive
    /// from a non-consuming press observer too (Jack
    /// 2026-12-17). Not a SwiftUI gesture: the simultaneous
    /// DragGesture(minimumDistance: 0) first shipped in
    /// dev325 ate taps on the enclosing link (More cards
    /// needed several taps, Jack 2026-12-17 19:01 HST).
    @State private var pressing = false

    var body: some View {
        NavigationLink(value: AlohaSettingsSubrouteID(id: id)) {
            if showsChevron {
                HStack(spacing: 8) {
                    label()
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            } else {
                label()
            }
        }
        // KubaiRowButtonStyle, not .plain: plain here
        // overrode the caller's row style and published
        // no iconActive, so kind-row artwork never played
        // on tap/press (Jack 2026-12-17, dev322).
        .buttonStyle(KubaiRowButtonStyle())
        .environment(\.iconActive, pressing)
        .background { KubaiPressObserver(pressing: $pressing) }
        .navigationLinkIndicatorVisibility(.hidden)
        .onAppear {
            AlohaSettingsSubrouteStore.shared.register(id: id) { AnyView(destination()) }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    /// Imported LX sources (Phase 2). Nil when the module was
    /// created without them — the section is then hidden.
    let lxSources: LXSourceLibraryStore?
    /// Imported music extensions (Phase 4). Nil when the module
    /// was created without them — the section is then hidden.
    let extSources: ExtLibraryStore?
    /// Source health (Phase 4): kept for the module call site
    /// only — no health section is shown any more (1.0.9).
    let healthStore: SourceHealthStore?
    /// The live player, when the settings page is opened from a
    /// tab that has one (1.0.42): the style picker routes
    /// through `player.setPlayerStyle(_:)` so the style applies
    /// at once while Now Playing is open, instead of waiting
    /// for the next open. Nil from the module's settings entry
    /// before the tab was ever opened — the picker then writes
    /// the setting directly, as before.
    let player: PlayerViewModel?
    /// The listener's own music (1.0.93): servers and local
    /// folders, the same optional-store threading as `lxSources`
    /// / `extSources` above — nil when the module was created
    /// without it, and the sections are then hidden. The model
    /// itself is the shared `MusicOwnModel.shared`, created once
    /// in the module (`AlohaModule.sharedStores`).
    let ownModel: MusicOwnModel?
    /// Playlists/favorites/history live here; iCloud sync,
    /// backup and the storage card read it. Nil only from a
    /// call site with no context yet — those cards then show
    /// unavailable instead of guessing a directory.
    let dataDirectory: URL?
    /// For storage detail 已下载 -> 已缓存的歌曲 page.
    let viewModel: AlohaViewModel?
    let startsAtMusicSettings: Bool
    /// Plugin main-navigation tab: already inside a stack,
    /// so no own NavigationStack / Done (sheet keeps both).
    let embedded: Bool
    /// Kept for call sites; settings pushes are path
    /// values now, so the stack's own path preserves them.
    let preservesRoute: Bool
    /// Home empty state deep links (Jack 2026-12-12): open
    /// straight at 来源与账号 / 插件.
    let startsAtRoute: SettingsRoute?
    /// Hosting stack's path, when the caller has one:
    /// the four tiles that share a Form row two-by-two
    /// (iCloud/外观, 播放/外观) push by appending their
    /// route value here. Two `NavigationLink(value:)`
    /// in one List/Form row both fire on a tap anywhere
    /// in the row — the stack went two pages deep and
    /// Back landed on the sibling card's page instead
    /// of Settings (Jack 2026-12-16, plugin). Buttons
    /// with the card style scope the tap to the tile.
    /// Nil in a sheet: the plugin sheet pushes on its
    /// own stack path below; other sheet hosts fall
    /// back to the item push.
    let navPath: Binding<NavigationPath>?
    @State private var ownPath = NavigationPath()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    /// Platform accounts (Coda 0.1.6 MusicAccountsSection):
    /// platforms exist only while a plugin provides them.
    @ObservedObject private var accountStore = AlohaAccountStore.shared
    /// Observed so the account card's installed-plugin count
    /// and avatar refresh the moment a plugin is installed,
    /// enabled or removed (Jack 2026-12-12).
    @ObservedObject private var pluginManager = AlohaPluginManager.shared
    /// Deep-link entry only (`startsAtRoute`): the one
    /// item push left, seeded at init and local to this
    /// page — never the shared store that re-pushed a
    /// stale page on re-entry. Cards push path values.
    @State private var route: SettingsRoute?
    @State private var isShowingTTMLMirrorEditor = false
    @State private var isShowingLyricsServerEditor = false

    init(settingsStore: PluginSettingsStore, subscription: CloudMusicSubscription, lxSources: LXSourceLibraryStore? = nil, extSources: ExtLibraryStore? = nil, healthStore: SourceHealthStore? = nil, player: PlayerViewModel? = nil, ownModel: MusicOwnModel? = nil, dataDirectory: URL? = nil, viewModel: AlohaViewModel? = nil, startsAtMusicSettings: Bool = false, startsAtRoute: SettingsRoute? = nil, embedded: Bool = false, preservesRoute: Bool = true, navPath: Binding<NavigationPath>? = nil) {
        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
        self.extSources = extSources
        self.healthStore = healthStore
        self.player = player
        self.ownModel = ownModel
        self.dataDirectory = dataDirectory
        self.viewModel = viewModel
        self.startsAtMusicSettings = startsAtMusicSettings
        self.embedded = embedded
        self.preservesRoute = preservesRoute
        self.startsAtRoute = startsAtRoute
        self.navPath = navPath
        _route = State(initialValue: startsAtRoute)
    }

    private var languageCode: String {
        AppLanguage.resolvedLanguage()
    }

    var body: some View {
        #if ALOHA_APP
        // App (Jack 2026-12-11 19:11 HST: "你用的浮窗"): pushed
        // in the tab's NavigationStack, full canvas, no sheet,
        // no Done — Yingxia settings is a pushed page.
        settingsContent
        #else
        if embedded {
            settingsContent
        } else {
        // Plugin sheet/host: keep its own stack
        // (subpages push inside) and Done.
        NavigationStack(path: $ownPath) {
            settingsContent
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L.string("settings.done")) { dismiss() }
                    }
                }
        }
        .tint(settingsStore.settings.themePalette.accent)
        }
        #endif
    }

    private func pushRoute(_ route: SettingsRoute) {
        if let navPath {
            navPath.wrappedValue.append(route)
            return
        }
        #if ALOHA_APP
        self.route = route
        #else
        if embedded { self.route = route } else { ownPath.append(route) }
        #endif
    }

    private var settingsContent: some View {
            Group { if startsAtMusicSettings { musicSettingsPage } else { settingsForm } }
            .navigationDestination(for: SettingsRoute.self) { route in
                routeDestination(route)
            }
            .navigationDestination(for: AlohaSettingsSubrouteID.self) { subroute in
                AlohaSettingsSubrouteStore.shared.destination(id: subroute.id)
            }
            .navigationDestination(item: $route) { route in
                routeDestination(route)
            }
            .navigationTitle(L.string("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isShowingTTMLMirrorEditor) {
                TTMLMirrorEditorView(settingsStore: settingsStore)
            }
            .sheet(isPresented: $isShowingLyricsServerEditor) {
                LyricsServerEditorView(settingsStore: settingsStore)
            }
            .alohaPluginInterfaceHost()
            .task { await AlohaPluginManager.shared.bootstrap() }
    }

    @ViewBuilder
    private func routeDestination(_ route: SettingsRoute) -> some View {
        switch route {
        case .iCloud: AlohaICloudSyncView(settingsStore: settingsStore, dataDirectory: dataDirectory)
        case .appearance: appearancePage
        case .music: musicSettingsPage
        case .playback: playbackPage
        case .lyrics: lyricsPage
        case .sources: sourcesPage
        case .backup: AlohaBackupView(settingsStore: settingsStore, subscription: subscription,
                                      dataDirectory: dataDirectory,
                                      lxSources: lxSources, extSources: extSources)
        case .diagnostics: AlohaDiagnosticsView(settingsStore: settingsStore)
        case .storage: AlohaStorageDetailView(settingsStore: settingsStore, dataDirectory: dataDirectory, viewModel: viewModel)
        case .accounts: AlohaAccountsView(settingsStore: settingsStore)
        case .plugins: AlohaPluginsView(settingsStore: settingsStore)
        case .about: AlohaAboutView(settingsStore: settingsStore)
        }
    }

    /// The settings form. (1.0.120) Switches, picker values
    /// and the rest take the theme accent (Jack 2026-12-11),
    /// overriding Yingxia's iOS-green switches
    /// (`settingsSwitch`, `App/SettingsView.swift:1011-1017`)
    /// and system-blue form tint (`systemAccent`, :217-224).
    /// (1.0.118) Glass card sections on the theme
    /// canvas + glow under every theme including Classic
    /// (Yingxia `settingsForm(glow:)` / `settingsRows(glass:)`;
    /// Jack 2026-12-11, superseding the 2026-12-08 Classic-plain
    /// rule). The picker page inherits this tint through the
    /// navigation stack.
    private var settingsForm: some View {
        Form {
            // Yingxia hero (SettingsView.swift:1742-1820): account
            // is a glass row; storage / status tiles / 通用 tiles
            // are settingsCardRow — direct on canvas, un-nested.
            accountSection
                .settingsGlassRows(store: settingsStore, glow: true)
            storageSection
            syncAppearanceTiles
            generalSection
            Group {
                librarySection
                advancedSection
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
    }

    // MARK: Card page (Yingxia SettingsDashboard hero, fff7c38)
    //
    // Yingxia `heroSection` (`App/SettingsView.swift:1742-1820`):
    // account card, storage card, iCloud + Trakt status tiles
    // side by side (`StatusTile`, SettingsDashboard.swift:311-331,
    // minHeight 132, padding 16, radius 24), then grouped rows
    // under 通用 / 资料库 / 高级. Jack 2026-12-11: account and
    // storage slots kept for later; 外观 tile sits beside iCloud
    // (Trakt is film, dropped); 来源与账号 / 备份与恢复 /
    // 诊断日志 are real pages. Every pre-card setting lands in
    // 播放 / 外观 / 歌词 / 来源与账号 — none dropped.

    private var accountSection: some View {
        Section {
            // Yingxia AccountHeaderRow (AccountView.swift:849-880):
            // avatar 58, spacing 14/3, title3 semibold, padding v8.
            // (1.0.141) Tappable into the platform accounts page
            // (Coda MusicAccountsSection); the subtitle is the
            // logged-in platform/nickname, or 未登录.
            // Always the account page (platform cards +
            // 登录/导出/导入 actions group, Coda
            // MusicAccountsSection.swift:104-144); never
            // the install-plugin popup (Jack 2026-12-12).
            NavigationLink(value: SettingsRoute.accounts) {
                HStack(spacing: 14) {
                    AlohaAccountAvatar(accent: settingsStore.settings.themeAccent,
                                       record: accountStore.accountCardIdentity?.record)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Aloha").font(.title3.weight(.semibold)).foregroundStyle(.primary)
                        Text(accountStore.accountCardSubtitle)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .settingsFormRowButton()
            .navigationLinkIndicatorVisibility(.hidden)
            .accessibilityIdentifier("settings.account")
            .onAppear { accountStore.reload() }
        }
    }

    private var storageSection: some View {
        Section {
            NavigationLink(value: SettingsRoute.storage) {
                AlohaStorageCard(dataDirectory: dataDirectory,
                                 accent: settingsStore.settings.themeAccent,
                                 cyan: settingsStore.settings.themeCyan)
            }
            .buttonStyle(AlohaSettingsCardButtonStyle())
            .navigationLinkIndicatorVisibility(.hidden)
            .settingsCardRow()
        }
    }

    private var syncAppearanceTiles: some View {
        // Yingxia S:1768-1791 + StatusTile D:311-333: two
        // half-width tiles directly on canvas, no outer card,
        // no chevron. 外观 takes Trakt's slot (Jack).
        Section {
            HStack(spacing: 12) {
                Button { pushRoute(.iCloud) } label: {
                    AlohaStatusTile(artwork: "k-cloud-blue",
                                    title: L.string("settings.iCloud.title"),
                                    status: AlohaCloudSync.statusText,
                                    dotColor: AlohaCloudSync.statusText == L.string("settings.iCloud.on")
                                        ? settingsStore.settings.themeAccent : nil)
                }
                Button { pushRoute(.appearance) } label: {
                    AlohaStatusTile(artwork: "k-palette-purple",
                                    title: L.string("settings.appearance.card"),
                                    status: settingsStore.settings.theme.title,
                                    dotColor: settingsStore.settings.themeAccent)
                }
            }
            .buttonStyle(AlohaSettingsCardButtonStyle())
            .navigationLinkIndicatorVisibility(.hidden)
            .settingsCardRow()
        }
    }

    /// Yingxia General shortcut tiles (SettingsView.swift:
    /// 1789-1800): Playback (k-sliders-indigo) and Appearance
    /// (k-palette-purple) are Aloha's; Watch Now / Assistant
    /// are Yingxia film/AI pages Aloha does not have.
    private var generalSection: some View {
        Section {
            HStack(spacing: 10) {
                Button { pushRoute(.playback) } label: {
                    AlohaShortcutTile(artwork: "k-sliders-indigo",
                                      title: L.string("settings.playback.title"))
                }
                .accessibilityIdentifier("settings.playback")
                Button { pushRoute(.appearance) } label: {
                    AlohaShortcutTile(artwork: "k-palette-purple",
                                      title: L.string("settings.appearance.card"))
                }
                .accessibilityIdentifier("settings.appearance")
            }
            .buttonStyle(AlohaSettingsCardButtonStyle())
            .navigationLinkIndicatorVisibility(.hidden)
            .settingsCardRow()
        } header: {
            Text(L.string("settings.general"))
        }
    }

    private var librarySection: some View {
        Section {
            NavigationLink(value: SettingsRoute.sources) {
                settingsRow(symbol: "square.grid.2x2.fill", tint: .indigo,
                            title: L.string("settings.sourcesAccounts.title"),
                            value: sourcesCountText)
            }
            .settingsFormRowButton()
            .navigationLinkIndicatorVisibility(.hidden)
            NavigationLink(value: SettingsRoute.backup) {
                settingsRow(symbol: "externaldrive.badge.timemachine", tint: .indigo,
                            title: L.string("settings.backup.title"))
            }
            .settingsFormRowButton()
            .navigationLinkIndicatorVisibility(.hidden)
        } header: {
            Text(L.string("settings.library"))
        }
    }

    private var advancedSection: some View {
        Section {
            NavigationLink(value: SettingsRoute.diagnostics) {
                settingsRow(symbol: "doc.text.magnifyingglass", tint: .gray,
                            title: L.string("settings.diagnostics.title"),
                            value: "\(AlohaDiagnostics.shared.entries.count)")
            }
            .settingsFormRowButton()
            .navigationLinkIndicatorVisibility(.hidden)
            // Coda SettingsView.swift:64-67: 运行日志 then
            // 关于 (info.circle) in the same section
            // (Jack 2026-12-15). Icon follows both icon
            // styles: Kubai k-info-blue / system info.circle
            // (Yingxia SettingsView.swift:669,1339 tint .blue;
            // Jack 2026-12-16).
            NavigationLink(value: SettingsRoute.about) {
                settingsRow(symbol: "info.circle", tint: .blue,
                            title: L.string("about.title"),
                            value: AlohaAboutInfo.version)
            }
            .settingsFormRowButton()
            .navigationLinkIndicatorVisibility(.hidden)
        } header: {
            Text(L.string("settings.advanced"))
        }
    }

    /// Yingxia link row: FormLabel (grey tile, themed title),
    /// value, chevron (SettingsLinkRow, SettingsView.swift:
    /// 129-143; value form FormLink :893-918).
    private func settingsRow(symbol: String, tint: Color, title: String, value: String? = nil) -> some View {
        HStack(spacing: 8) {
            SettingsFormLabel(symbol: symbol, tint: tint, title: title,
                              titleColor: .primary)
                .lineLimit(1).layoutPriority(1)
            Spacer(minLength: 0)
            if let value {
                Text(value).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private func sourcesCount(_ title: String, _ count: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.title3.weight(.bold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    /// Right-side count on the 来源与账号 row: the same
    /// total the page hero shows (musicCount + accountCount
    /// in AlohaSourcesAccountsView). 推荐音源 counts its
    /// channels (Yingxia musicSection count,
    /// SourcesLibraryView.swift:911); account cards count
    /// once per card, aloha-channels grouped to one
    /// (AlohaAccounts cardEntries).
    private var sourcesCountText: String {
        let music = subscription.displayListing.channels.count
            + (lxSources?.sources.count ?? 0)
            + (extSources?.extensions.count ?? 0)
            + (ownModel?.servers.count ?? 0)
            + (ownModel?.folders.count ?? 0)
        let sources = pluginManager.cardSources
        let grouped = sources.filter { $0.plugin.id == "aloha-channels" }.count
        let accounts = sources.count - grouped + (grouped > 0 ? 1 : 0)
        return "\(music + accounts)"
    }

    // MARK: Subpages (existing sections, regrouped)

    /// Original music settings page (pre-redo single Form,
    /// sections 1-9 in the header comment above): restored
    /// whole (Jack 2026-12-11 22:39 HST), separate from the
    /// Aloha project settings home.
    private var musicSettingsPage: some View {
        // Restored exactly as 1.0.140 (Jack 2026-12-12):
        // section order, rows and title as that build's
        // settingsForm (commit bb05e77).
        Form {
            Group {
                #if !ALOHA_APP
                // Plugin only (Jack 2026-12-12): Gnoix has no
                // main navigation, so the account item lives
                // here in music settings; the IPA reaches it
                // from its project-settings hero instead and
                // must not duplicate it here.
                pluginAccountSection
                #endif
                audioQualitySection
                music140SoundSection
                playerStyleSection
                colorThemeSection
                autoSyncSection
                if !subscription.listing.channels.isEmpty
                    || AlohaPluginManager.shared.plugin("aloha-channels") != nil {
                    channelsSection
                }
                music140LyricsAppearanceSection
                lyricsInNowPlayingSection
                music140TtmlSection
                music140LyricsServerSection
                // Yingxia MusicSettingsView ends at the
                // Music Sources row (MusicPlayerViews.swift:
                // 1168-1187): LX / extensions / servers /
                // local live only on the Sources page
                // (MusicOwnSettings.swift:337-376), no
                // sections of their own here (Jack
                // 2026-12-17, LX Music Source still shown).
                musicSourcesSection
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .task { await subscription.loadPluginChannels() }
        .navigationTitle(L.string("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Yingxia Music Settings' last row (MusicPlayerViews
    /// .swift:1168-1187, note :1223-1230): no LX section in
    /// Music Settings — LX sources live on the Sources page
    /// (MusicOwnSettings.swift:337-376), and this row goes
    /// there. Aloha pushes its 来源与账号 page as a path
    /// value through the one settingsContent registration,
    /// so IPA, plugin tab and plugin sheet all resolve it
    /// and Back returns here. Nothing below it: LX /
    /// extensions / servers / local sections were
    /// removed 2026-12-17 (Jack: LX Music Source still
    /// shown here); they live on the Sources page.
    private var musicSourcesSection: some View {
        Section {
            AlohaPreservedSettingsLink(id: "music-settings-sources") {
                sourcesPage
            } label: {
                HStack {
                    Text(L.string("music.sources.title"))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(L.string("music.sources.value"))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("music.settings.sources")
        } footer: {
            Text(L.string("music.sources.note"))
        }
    }

    #if !ALOHA_APP
    /// 账号管理 entry for the Gnoix plugin's music settings
    /// (Jack 2026-12-12): same account row as the project
    /// settings hero (`accountSection`), pushing the same
    /// 账号管理 page (platform cards + 登录/导出/导入).
    /// Compiled out of the IPA entirely.
    private var pluginAccountSection: some View {
        Section {
            AlohaPreservedSettingsLink(id: "music-accounts") {
                AlohaAccountsView(settingsStore: settingsStore)
            } label: {
                HStack(spacing: 14) {
                    AlohaAccountAvatar(accent: settingsStore.settings.themeAccent,
                                       record: accountStore.accountCardIdentity?.record)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L.string("accounts.title"))
                            .font(.title3.weight(.semibold)).foregroundStyle(.primary)
                        Text(accountStore.accountCardSubtitle)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("music.settings.accounts")
            .onAppear { accountStore.reload() }
        }
    }
    #endif

    private var music140SoundSection: some View {
            Section {
                AlohaPreservedSettingsLink(id: "music-sound-140") {
                    MusicSoundForm(accent: settingsStore.settings.themeAccent,
                                   amber: settingsStore.settings.themeAmber,
                                   settingsStore: settingsStore)
                        .navigationTitle(L.string("sound.title"))
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    HStack {
                        SettingsFormLabel(symbol: "slider.vertical.3", tint: .purple, title: L.string("sound.title"))
                        Spacer()
                        Text(MusicSoundController.shared.summary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("music.settings.sound")
            }
        }

    private var music140LyricsAppearanceSection: some View {
            Section {
                AlohaPreservedSettingsLink(id: "music-lyrics-appearance-140") {
                    LyricsAppearanceView(settingsStore: settingsStore)
                } label: {
                    HStack {
                        Text(L.string("lyrics.appearance"))
                        Spacer()
                        Text(lookValue).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("music.lyricsLook.open")
            } header: {
                Text(L.string("lyrics.title"))
            } footer: {
                Text(L.string("lyrics.appearance.note"))
            }
        }

    private var music140TtmlSection: some View {
            Section {
                Toggle(L.string("settings.ttml.enabled"), isOn: $settingsStore.settings.onlineTTMLLyrics)
                                Button {
                    isShowingTTMLMirrorEditor = true
                } label: {
                    HStack {
                        Text(L.string("settings.ttml.address"))
                        Spacer()
                        Text(ttmlSource)
                            .foregroundStyle(.secondary)
                    }
                }
                // Yingxia `MusicOnlineLyricsSection`
                // (`MusicOnlineLyricsSettings.swift:38-39`).
                .accessibilityIdentifier("music.lyrics.address")
                .accessibilityValue(ttmlSource)
                Link(L.string("settings.ttml.link"), destination: URL(string: "https://github.com/amll-dev/amll-ttml-db")!)
            } header: {
                Text(L.string("settings.ttml.title"))
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.string("settings.ttml.footnote1"))
                    Text(L.string("settings.ttml.footnote2"))
                }
            }
        }

    private var music140LyricsServerSection: some View {
            Section {
                Toggle(L.string("lyrics.server.use"), isOn: $settingsStore.settings.lyricsAPIEnabled)
                                    .disabled(settingsStore.settings.lyricsAPIAddress.isEmpty)
                    .accessibilityIdentifier("music.lyricsServer.enabled")
                Button {
                    isShowingLyricsServerEditor = true
                } label: {
                    HStack {
                        Text(L.string("lyrics.server.address"))
                        Spacer()
                        Text(serverAddressValue)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .accessibilityIdentifier("music.lyricsServer.address")
            } header: {
                Text(L.string("lyrics.server"))
            } footer: {
                Text(L.string("lyrics.server.note"))
            }
        }

    /// Yingxia Playback page (SettingsView.swift:2629-2630),
    /// Jack 2026-12-14: of Yingxia's playback rows only
    /// Controls Style + Loading Animation (the group at
    /// :2870-2885, footer verbatim), then 歌词外观 / 锁屏显示
    /// 歌词 / TTML 歌词 moved in from the lyrics page. Audio
    /// quality / sound / auto-sync stay in music settings
    /// (1.0.140 page); player style duplicated here too
    /// (Jack 2026-12-18), same storage key.
    private var playbackPage: some View {
        Form {
            Group {
                controlsStyleSection
                // Jack 2026-12-18: player style duplicated from
                // music settings into the project settings
                // General -> Playback card; same section, same
                // storage key, both stay in sync.
                playerStyleSection
                AlohaAutoMixEntrySection(settingsStore: settingsStore)
                lyricsAppearanceSection
                lyricsInNowPlayingSection
                ttmlSection
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.playback.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @AppStorage(PlayerControlsStyle.key) private var controlsStyle = PlayerControlsStyle.glass.rawValue

    /// Yingxia SettingsView.swift:2870-2885.
    private var controlsStyleSection: some View {
        Section {
            Picker(selection: $controlsStyle) {
                ForEach(PlayerControlsStyle.allCases) { Text($0.title).tag($0.rawValue) }
            } label: {
                SettingsFormLabel(symbol: "circle.circle", tint: .indigo,
                                  title: L.string("settings.controlsStyle.title"))
            }
            .accessibilityIdentifier("settings.controlsStyle")
            AlohaPreservedSettingsLink(id: "loading-animation") {
                AlohaLoadingAnimationView(settingsStore: settingsStore)
            } label: {
                SettingsFormLabel(symbol: "circle.dotted", tint: .indigo,
                                  title: L.string("settings.loadingAnimation.title"))
            }
            .accessibilityIdentifier("settings.loadingAnimation")
        } footer: {
            Text(L.string("settings.controlsStyle.note"))
        }
    }

    private var appearancePage: some View {
        // Yingxia AppearanceSettingsView (SettingsView.swift:
        // 3034-3127) group for group, music mapping: 应用图标
        // (app only; plugin host owns its icon — gap), 配色
        // 主题, 外观， 图标样式， 语言 + 来源文字跟随界面简繁
        // (Chinese only), 启动页面/编辑标签栏/标签栏标签/
        // 滚动时收起标签栏 (app tab bar; plugin host owns its
        // bar — gap), then Aloha's own 歌词外观 row. Dropped
        // film-only, no dead rows: 评分来源, 媒体徽章.
        AlohaAppearancePage(settingsStore: settingsStore)
    }

    private var lyricsPage: some View {
        Form {
            Group {
                // 歌词外观 / 锁屏显示歌词 / TTML 歌词 moved to
                // the Playback page (Jack 2026-12-14).
                lyricsServerSection
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("lyrics.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 来源与账号: Yingxia SourcesLibraryView music mapping
    /// (see AlohaSourcesAccountsView below). App-first: pushed
    /// page, aux "+" primaryAction.
    private var sourcesPage: some View {
        AlohaSourcesAccountsView(
            settingsStore: settingsStore, subscription: subscription,
            lxSources: lxSources, extSources: extSources, ownModel: ownModel,
            viewModel: viewModel,
            channelsPage: AnyView(
                AlohaOfficialSourcePage(settingsStore: settingsStore,
                                        subscription: subscription,
                                        lxSources: lxSources)))
    }

    // MARK: - 1. Audio quality

    /// Yingxia `MusicSettingsView`
    /// (`MusicPlayerViews.swift:595-600`): the quality section
    /// is the Picker plus the footnote only — no toggles.
    /// (1.0.47: the "显示歌词" and "断点续播" toggles are
    /// deleted. Yingxia has neither: lyrics are always loaded
    /// and resume is automatic (`MusicRecovery`); both
    /// settings default to on, so deleting the rows restores
    /// Yingxia behaviour.)
    private var audioQualitySection: some View {
        Section {
            Picker(L.string("settings.audioQuality"), selection: $settingsStore.settings.audioQuality) {
                ForEach(AudioQualityPreference.allCases, id: \.self) { quality in
                    Text(audioQualityLabel(quality)).tag(quality)
                }
            }
        } footer: {
            Text(L.string("settings.audioQualityNote109"))
        }
    }

    /// "Sound" (1.0.106, Yingxia `MusicSettingsView` sound row,
    /// `App/MusicPlayerViews.swift:663-670,765-775`): after Audio
    /// Quality, before Player Style — the row shows the summary
    /// ("Off", "Rock · Crossfade", …) and pushes the sound page.
    private var soundSection: some View {
        Section {
            AlohaPreservedSettingsLink(id: "sound") {
                MusicSoundForm(accent: settingsStore.settings.themeAccent,
                               amber: settingsStore.settings.themeAmber,
                               settingsStore: settingsStore)
                    .navigationTitle(L.string("sound.title"))
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                HStack(spacing: 8) {
                    SettingsFormLabel(symbol: "slider.vertical.3", tint: .purple,
                                      title: L.string("sound.title"),
                                      titleColor: .primary)
                        .lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 0)
                    Text(MusicSoundController.shared.summary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("music.settings.sound")
        }
    }

    /// "Lyrics Appearance" (1.0.102, Yingxia
    /// `MusicPlayerViews.swift:698-714`): the row opens the
    /// lyrics-appearance page; the value is Default while the
    /// look is standard, Custom once anything changed (Yingxia
    /// `lookValue`, `MusicPlayerViews.swift:761-763`).
    private var lyricsAppearanceSection: some View {
        Section {
            AlohaPreservedSettingsLink(id: "lyrics-appearance") {
                LyricsAppearanceView(settingsStore: settingsStore)
            } label: {
                HStack(spacing: 8) {
                    SettingsFormLabel(symbol: "textformat", tint: .orange,
                                      title: L.string("lyrics.appearance"),
                                      titleColor: .primary)
                        .lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 0)
                    Text(lookValue).foregroundStyle(.secondary).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("music.lyricsLook.open")
        } header: {
            Text(L.string("lyrics.title"))
        } footer: {
            Text(L.string("lyrics.appearance.note"))
        }
    }

    private var lookValue: String {
        LyricsLook.shared.appearance.isStandard
            ? L.string("lyrics.appearance.default") : L.string("lyrics.appearance.custom")
    }

    /// "Lyrics in Now Playing" (Yingxia #5249): its own section
    /// with the footer, as in Yingxia's `MusicSettingsView` — the
    /// car's Now Playing screen has no lyrics of its own, so the
    /// sung line takes the title's place on the Lock Screen /
    /// CarPlay when this is on. Off unless switched on.
    private var lyricsInNowPlayingSection: some View {
        Section {
            Toggle(L.string("settings.lyricsInNowPlaying"), isOn: $settingsStore.settings.lyricsInNowPlaying)
                        } footer: {
            Text(L.string("settings.lyricsInNowPlayingNote"))
        }
    }

    /// Picker labels, as literal keys so `check-project.py` can
    /// verify every one is defined in both languages.
    private func audioQualityLabel(_ quality: AudioQualityPreference) -> String {
        switch quality {
        case .losslessFirst: return L.string("settings.audioQuality.losslessFirst")
        case .losslessOnly: return L.string("settings.audioQuality.losslessOnly")
        case .high: return L.string("settings.audioQuality.high")
        case .standard: return L.string("settings.audioQuality.standard")
        }
    }

    // MARK: - 2. Player style

    private var playerStyleSection: some View {
        Section {
            // The style applies at once while Now Playing is open:
            // `setPlayerStyle` writes the setting AND the live
            // `presentedStyle` (1.0.42 — writing the setting
            // alone only took effect on the next open).
            Picker(L.string("settings.playerStyle"), selection: Binding(
                get: { settingsStore.settings.playerStyle },
                set: { if let player { player.setPlayerStyle($0) } else { settingsStore.settings.playerStyle = $0 } }
            )) {
                ForEach(PlayerStyle.allCases, id: \.self) { style in
                    Text(playerStyleLabel(style)).tag(style)
                }
            }
            .accessibilityIdentifier("music.playerSkin")
            if settingsStore.settings.playerStyle == .glass {
                // (1.0.102) Two sliders, one per theme (Yingxia
                // `MusicPlayerStyleSection.tint`,
                // `App/MusicPlayerSkins.swift:321-360`): range
                // 0–1.5, step 0.05, 1 is the material as designed.
                tintRow(L.string("settings.glassTint.lightMode"), value: $settingsStore.settings.glassTintLight)
                tintRow(L.string("settings.glassTint.darkMode"), value: $settingsStore.settings.glassTintDark)
            }
        } footer: {
            if settingsStore.settings.playerStyle == .glass {
                Text(L.string("settings.glassTint.note"))
            } else {
                Text(L.string("settings.styleFootnote"))
            }
        }
    }

    /// One glass-tint slider (Yingxia
    /// `MusicPlayerStyleSection.tint`,
    /// `App/MusicPlayerSkins.swift:355-362`): the slider plus the
    /// percentage, 44pt wide, monospaced digits.
    private func tintRow(_ title: String, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: value, in: LiquidGlass.tintRange, step: 0.05).frame(maxWidth: 200)
                Text("\(Int((value.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
            }
        }
    }

    private func playerStyleLabel(_ style: PlayerStyle) -> String {
        switch style {
        case .standard: return L.string("settings.playerStyle.standard")
        case .glass: return L.string("settings.playerStyle.glass")
        case .studio: return L.string("settings.playerStyle.studio")
        case .turntable: return L.string("settings.playerStyle.turntable")
    case .coda: return L.string("settings.playerStyle.coda")
        }
    }

    // MARK: - 2b. Colour theme (1.0.31, Yingxia ColorThemes)

    private var colorThemeSection: some View {
        Section {
            AlohaPreservedSettingsLink(id: "color-theme-music") {
                ColorThemeSettingsView(settingsStore: settingsStore)
            } label: {
                HStack(spacing: 10) {
                    ColorThemeSwatch(palette: settingsStore.settings.themePalette, dark: colorScheme == .dark)
                        .frame(width: 44, height: 28)
                    Text(settingsStore.settings.theme.title)
                    Spacer()
                }
            }
        } header: {
            Text(L.string("Color Theme"))
        }
    }

    // MARK: - 3. Auto-sync (kept, restored 1.0.47)
    //
    // Yingxia has no such setting. Kept because the plugin's
    // saved YouTube/Spotify playlists re-fetch on it
    // (`AlohaHomeView.autoSyncIfNeeded` reads
    // `settingsStore.autoSyncInterval`): without this row the
    // interval would be stuck at its last saved value with no
    // way to change it. The 1.0.47 audit deleted it on the
    // claim that nothing read it — that was wrong.

    private var autoSyncSection: some View {
        Section {
            Picker(L.string("settings.autoSync"), selection: $settingsStore.settings.autoSyncMinutes) {
                Text(L.string("settings.autoSync.15")).tag(Optional(15))
                Text(L.string("settings.autoSync.30")).tag(Optional(30))
                Text(L.string("settings.autoSync.60")).tag(Optional(60))
                Text(L.string("settings.autoSync.manual")).tag(Optional<Int>.none)
            }
        } header: {
            Text(L.string("settings.sync"))
        }
    }

    // MARK: - 4. Channels

    private var channelsSection: some View {
        Section {
            // Added-address channels, else the 官方源
            // plugin's (loaded from the same tvbox
            // document the plugin reads; Jack 2026-12-12:
            // plugin-only detail was empty). Toggles are
            // the same disabledChannels set either way;
            // the plugin skips switched-off channels via
            // its `disabledChannels` storage.
            ForEach(subscription.displayListing.channels, id: \.self) { channel in
                channelRow(channel)
            }
            if subscription.displayListing.channels.isEmpty,
               subscription.pluginChannelsLoading {
                ProgressView()
            }
            // Yingxia `MusicSettingsView` (`MusicPlayerViews.swift:620-626`): the key fields are
            // separate rows after all the toggles, not one field under each toggle.
            // 原始 plugin HYW key: same field, shown when the
            // plugin is installed even without the official
            // source's hyw channel (feeds plugin storage
            // `hywKey` at resolve time).
            if !subscription.displayListing.channels.contains(where: { $0.id == "hyw" }),
               AlohaPluginManager.shared.plugin("aloha-channels") != nil {
                TextField("HYW 密钥", text: Binding(
                    get: { settingsStore.settings.hywKey },
                    set: {
                        settingsStore.settings.hywKey = $0
                        settingsStore.settings.channelKeys["hyw"] = $0
                    }))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            ForEach(subscription.displayListing.channels.filter { $0.keyLabel(languageCode: languageCode) != nil }, id: \.self) { channel in
                TextField(
                    channel.keyLabel(languageCode: languageCode) ?? channel.displayName(languageCode: languageCode),
                    text: Binding(
                        get: { settingsStore.settings.channelKeys[channel.id] ?? "" },
                        set: {
                            settingsStore.settings.channelKeys[channel.id] = $0
                            if channel.id == "hyw" { settingsStore.settings.hywKey = $0 }
                        }
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
        } header: {
            Text(L.string("settings.sources"))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(subscription.displayListing.notes(languageCode: languageCode), id: \.self) { note in
                    Text(note)
                }
            }
        }
    }

    /// One channel row: toggle + name + detail (Yingxia
    /// `MusicSettingsView`, `MusicPlayerViews.swift:608-613`:
    /// name unstyled, detail `.caption` secondary). Keyed
    /// channels get their field as a separate row after the
    /// toggles (see `channelsSection`), not here.
    /// HYW stays off until a key is entered — the toggle alone
    /// does not enable it (see `PluginSettings.hywKey`).
    @ViewBuilder
    private func channelRow(_ channel: CloudChannel) -> some View {
        Toggle(isOn: Binding(
            get: { settingsStore.isChannelEnabled(channel.id) },
            set: { settingsStore.setChannel(channel.id, enabled: $0) }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.displayName(languageCode: languageCode))
                let detail = channel.detail(languageCode: languageCode)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        // Switch tint: the theme accent from the settings form
        // (Jack 2026-12-11; Yingxia's own is iOS green).
            }

    // MARK: - 5. TTML lyrics

    /// "Official AMLL Service" / "Custom Mirror" (Yingxia
    /// `MusicOnlineLyricsSection.source`,
    /// `MusicOnlineLyricsSettings.swift:14-17`).
    private var ttmlSource: String {
        settingsStore.settings.ttmlMirrorURL == nil
            ? L.string("settings.ttml.official")
            : L.string("settings.ttml.custom")
    }

    private var ttmlSection: some View {
        Section {
            Toggle(L.string("settings.ttml.enabled"), isOn: $settingsStore.settings.onlineTTMLLyrics)
                            Button {
                isShowingTTMLMirrorEditor = true
            } label: {
                HStack(spacing: 8) {
                    Text(L.string("settings.ttml.address")).foregroundStyle(settingsStore.settings.themeAccent)
                    Spacer(minLength: 0)
                    Text(ttmlSource)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .settingsFormRowButton()
            // Yingxia `MusicOnlineLyricsSection`
            // (`MusicOnlineLyricsSettings.swift:38-39`).
            .accessibilityIdentifier("music.lyrics.address")
            .accessibilityValue(ttmlSource)
            // Yingxia SettingsWebRow (SettingsView.swift:921-942):
            // primary title, arrow.up.right where chevrons sit.
            Link(destination: URL(string: "https://github.com/amll-dev/amll-ttml-db")!) {
                HStack(spacing: 8) {
                    Text(L.string("settings.ttml.link")).foregroundStyle(settingsStore.settings.themeAccent)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
        } header: {
            Text(L.string("settings.ttml.title"))
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.string("settings.ttml.footnote1"))
                Text(L.string("settings.ttml.footnote2"))
            }
        }
    }

    // MARK: - 5b. My Lyrics Server

    /// The listener's own lyrics server (1.0.102, Yingxia
    /// `MusicLyricsServerSection`,
    /// `App/MusicOnlineLyricsSettings.swift:124-168`): the toggle
    /// is disabled until an address is set; the address row shows
    /// the server's host, or "Not Set".
    private var lyricsServerSection: some View {
        Section {
            Toggle(L.string("lyrics.server.use"), isOn: $settingsStore.settings.lyricsAPIEnabled)
                                .disabled(settingsStore.settings.lyricsAPIAddress.isEmpty)
                .accessibilityIdentifier("music.lyricsServer.enabled")
            Button {
                isShowingLyricsServerEditor = true
            } label: {
                HStack(spacing: 8) {
                    Text(L.string("lyrics.server.address")).foregroundStyle(settingsStore.settings.themeAccent)
                    Spacer(minLength: 0)
                    Text(serverAddressValue)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .settingsFormRowButton()
            .accessibilityIdentifier("music.lyricsServer.address")
        } header: {
            Text(L.string("lyrics.server"))
        } footer: {
            Text(L.string("lyrics.server.note"))
        }
    }

    private var serverAddressValue: String {
        URLComponents(string: settingsStore.settings.lyricsAPIAddress)?.host ?? L.string("lyrics.server.notSet")
    }
}

// MARK: - TTML mirror editor

/// The AMLL TTML DB mirror address (Yingxia
/// `MusicLyricsMirrorEditor`, `MusicOnlineLyricsSettings.swift:56-121`): an empty address means the
/// official service, so an empty draft is valid; otherwise it must be an HTTPS address containing
/// `%s` (`%p` optional). The hint shows live while the draft is invalid; "Save" is a row button,
/// disabled until the draft is valid; "Use Official Service" clears the draft and saves.
struct TTMLMirrorEditorView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""

    /// Yingxia `MusicOnlineTTMLSettings.isValidMirrorTemplate`
    /// (`Sources/TVCore/MusicOnlineTTML.swift:25-35`): empty is
    /// valid; otherwise at most 2048 bytes, containing `%s`, and
    /// parsing as an HTTPS URL with a host and no user, password
    /// or fragment once `%s`/`%p` are substituted.
    private var isValid: Bool {
        let template = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if template.isEmpty { return true }
        guard template.utf8.count <= 2_048, template.contains("%s") else { return false }
        let sample = template.replacingOccurrences(of: "%s", with: "123")
            .replacingOccurrences(of: "%p", with: "ncm-lyrics")
        guard sample.removingPercentEncoding != nil,
              let url = URLComponents(string: sample), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.fragment == nil, url.url != nil else { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        // Yingxia `MusicOnlineLyricsSettings.swift:91`:
                        // the field's prompt IS its label, "Mirror
                        // Address" — the key is Yingxia's zh-Hans
                        // verbatim ("镜像地址"). (1.0.47: the audit left
                        // this prompt empty; an unlabeled field is not
                        // what Yingxia shows.)
                        TextField(L.string("settings.ttml.mirrorAddress"), text: $urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .accessibilityIdentifier("music.lyrics.mirror")
                        if !isValid {
                            Text(L.string("settings.ttml.invalid"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text(L.string("settings.ttml.mirrorHint"))
                    }
                    Section {
                        Button(L.string("lyrics.save")) {
                            save()
                        }
                        .disabled(!isValid)
                        .accessibilityIdentifier("music.lyrics.save")
                        Button(L.string("settings.ttml.useOfficial")) {
                            urlText = ""
                            save()
                        }
                        .accessibilityIdentifier("music.lyrics.official")
                    }
                }
                .settingsGlassRows(store: settingsStore)
            }
            // Same settings styling as the settings page:
            // glass cards on the theme canvas, every theme, and
            // the theme accent on controls — see `settingsForm`
            // above.
            .settingsGlassPage(store: settingsStore)
            .navigationTitle(L.string("settings.ttml.address"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                        .foregroundStyle(settingsStore.settings.themePalette.accent)
                }
            }
            .onAppear {
                urlText = settingsStore.settings.ttmlMirrorURL ?? ""
            }
        }
    }

    private func save() {
        guard isValid else { return }
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        settingsStore.settings.ttmlMirrorURL = trimmed.isEmpty ? nil : trimmed
        dismiss()
    }
}

// MARK: - My Lyrics Server editor

/// The listener's own lyrics server address (1.0.102, Yingxia
/// `MusicLyricsServerEditor`,
/// `App/MusicOnlineLyricsSettings.swift:170-229`): an HTTPS
/// address, such as https://example.com/lyrics; the song is sent
/// as the title, artist, album and duration query items, or where
/// {title}, {artist}, {album} and {duration} appear in the
/// address. Empty is valid and clears the server. Saving a
/// non-empty address switches the server on at once; clearing it
/// switches it off.
struct LyricsServerEditorView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { trimmed.isEmpty || MusicLyricsAPISettings.isValidAddress(trimmed) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    TextField(L.string("lyrics.server.address"), text: $draft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("music.lyricsServer.field")
                    if !valid {
                        Text(L.string("lyrics.server.invalid"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(L.string("lyrics.server.addressNote"))
                }
                Section {
                    Button(L.string("lyrics.save")) { save() }
                        .disabled(!valid)
                        .accessibilityIdentifier("music.lyricsServer.save")
                }
                }
                .settingsGlassRows(store: settingsStore)
            }
            .settingsGlassPage(store: settingsStore)
            .navigationTitle(L.string("lyrics.server"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                        .foregroundStyle(settingsStore.settings.themePalette.accent)
                }
            }
            .onAppear {
                draft = settingsStore.settings.lyricsAPIAddress
            }
        }
    }

    private func save() {
        guard valid else { return }
        settingsStore.settings.lyricsAPIAddress = trimmed
        // A server set for the first time is used at once; one removed stops being asked.
        settingsStore.settings.lyricsAPIEnabled = !trimmed.isEmpty
        dismiss()
    }
}

// MARK: - Settings card services (iCloud / backup / diagnostics)
//
// Jack 2026-12-11 card settings page. Yingxia references
// (fff7c38): iCloud page `ICloudSyncSettingsView`
// (SettingsDashboard.swift:351-370), sync scope note
// (SettingsView.swift:1037-1038 — accounts/passwords/downloads
// never sync), KVS stand-in without entitlement
// (Sources/TVCore/CloudSync.swift:3-12), backup page
// (BackupViews.swift:25-76, contents note :15-17), diagnostics
// (SettingsView.swift:3720+, latest 1,000 events).

/// Half-width status tile (Yingxia `StatusTile`,
/// SettingsDashboard.swift:311-331).
/// Settings account-card avatar, dynamic per Coda
/// `AccountSwitcherCard.swift:100-118`: a signed-in
/// platform shows its avatar URL (nickname initial while
/// loading/absent) in a circle with a white ring; with no
/// platform signed in it shows Aloha's current app icon
/// (Jack 2026-12-12; alternate-icon aware in the app, the
/// primary icon in the plugin, whose bundle carries
/// `AlohaIconArt-B`). Hero size stays Yingxia's 58
/// (AccountView.swift:889-910).
struct AlohaAccountAvatar: View {
    let accent: Color
    let record: AlohaPluginAccountRecord?

    var body: some View {
        if let record {
            CachedCoverImage(url: record.avatarURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }) {
                $0.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    Circle().fill(accent.opacity(0.25))
                    Text(String(record.nickname.prefix(1)))
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(accent)
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
            .accessibilityHidden(true)
        } else {
            Image(currentIconArt)
                .resizable().interpolation(.high).scaledToFill()
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 58 * 0.225, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private var currentIconArt: String {
        #if ALOHA_APP
        AlohaAppIcon.currentArt
        #else
        "AlohaIconArt-B"
        #endif
    }
}

struct AlohaStatusTile: View {
    let artwork: String
    let title: String
    let status: String
    var dotColor: Color? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GlyphTile(symbol: artwork, tint: .primary, size: 46)
            Spacer(minLength: 14)
            Text(title).font(.headline).foregroundStyle(.primary).lineLimit(1)
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor ?? Color.secondary.opacity(0.55))
                    .frame(width: 8, height: 8)
                Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        .contentPanel(cornerRadius: 24)
        .accessibilityElement(children: .combine)
    }
}

/// Yingxia `ShortcutTile` (SettingsDashboard.swift:335-349):
/// glyph 42, footnote medium label, padding h6/v16, radius 20,
/// no chevron/status.
struct AlohaShortcutTile: View {
    let artwork: String
    let title: String
    var body: some View {
        VStack(spacing: 10) {
            GlyphTile(symbol: artwork, tint: .primary, size: 42)
            Text(title).font(.footnote.weight(.medium)).lineLimit(1)
                .minimumScaleFactor(0.75).foregroundStyle(.primary)
        }
        .padding(.horizontal, 6).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .contentPanel(cornerRadius: 20)
        .accessibilityElement(children: .combine)
    }
}

/// Storage slot kept for later (Jack): real total of the data
/// directory, downloads split out; full Yingxia storage page
/// comes later. Shape follows Yingxia `StorageUsageCard`
/// (SettingsDashboard.swift:231-309) / Aloha's praised
/// downloads `StorageCard` (MusicDownloadsView.swift:56-115).
struct AlohaStorageCard: View {
    let dataDirectory: URL?
    let accent: Color
    let cyan: Color
    @StateObject private var model: AlohaStorageModel
    init(dataDirectory: URL?, accent: Color, cyan: Color) {
        self.dataDirectory = dataDirectory; self.accent = accent; self.cyan = cyan
        _model = StateObject(wrappedValue: AlohaStorageModel(dataDirectory: dataDirectory))
    }
    private var total: Int64? { model.snapshot?.appBytes }
    private var cache: Int64 { model.snapshot?.cacheBytes ?? 0 }
    private var downloads: Int64 { model.snapshot?.downloads ?? 0 }
    private var other: Int64 { model.snapshot?.otherBytes ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L.string("downloads.storage"))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(total.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "—")
                    .font(.title3.weight(.semibold)).monospacedDigit()
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            GeometryReader { proxy in
                let sum = max(1, total ?? 0)
                HStack(spacing: 2) {
                    Rectangle().fill(cyan).frame(width: cache > 0 ? max(4, proxy.size.width * Double(cache) / Double(sum)) : 0)
                    Rectangle().fill(accent).frame(width: downloads > 0 ? max(4, proxy.size.width * Double(downloads) / Double(sum)) : 0)
                    Rectangle().fill(Color.primary.opacity(0.08))
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            // Legend always one horizontal row (Jack
            // 2026-12-16): Yingxia FlowLayout legend
            // (SettingsDashboard.swift:260-268) never
            // stacks vertically; shrink to fit narrow
            // widths instead of falling to a VStack.
            HStack(spacing: 10) { legends }
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .contentPanel(cornerRadius: 24)
        .task { await model.reload() }
    }

    @ViewBuilder private var legends: some View {
        legend(cyan, L.string("downloads.offlineCache"), cache)
        legend(accent, L.string("storage.downloaded"), downloads)
        legend(Color.primary.opacity(0.28), L.string("downloads.other"), other)
    }

    private func legend(_ color: Color, _ title: String, _ bytes: Int64) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.secondary)
            Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)).monospacedDigit()
        }
        .lineLimit(1)
    }

    nonisolated static func size(of directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let walker = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: Array(keys), options: [],
            errorHandler: { _, _ in true }) else { return 0 }
        var sum: Int64 = 0
        while let url = walker.nextObject() as? URL {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            sum += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return sum
    }
}


// MARK: Storage detail (Coda 存储空间， Jack 2026-12-12)
//
// Ported from Coda-0.1.5 `StorageSpaceSections`
// (Sources/Comusic/Features/Pages/StorageSpaceView.swift:15-122),
// `StorageCapacityBar` (DesignSystem/StorageCapacityBar.swift:5-56)
// and the usage model (ComusicMusicKit/Storage/StorageUsage.swift:
// 3-190; Core/Storage/StorageSpaceModel.swift:54-174): device
// capacity + segmented bar + legend, app total, downloaded row,
// download-quality picker, then the item rows in Coda's iOS order
// (`StorageItem.visible`, StorageUsage.swift:36-38) with Coda's
// titles/details/icons (StorageSpaceView.swift:227-305), delete
// confirmation (:179-190) and footer (:112-121). Aloha mapping,
// each item measured on real files: 图片缓存 = CoverImageCache
// disk folder; 临时文件 = temporary directory (10-minute in-use
// window kept, StorageSpaceModel.swift:58-60,86); 歌单与曲库快照
// = channel catalog + source-health snapshots (refetchable);
// 网络缓存 = URLCache; 诊断记录 = diagnostics.jsonl + runtime
// log; 下载索引 = downloads index/collections/pending + Artwork;
// 应用本体 = the Aloha bundle (app bundle / plugin framework);
// 设置与其他 = the rest of the data directory (playlists,
// favorites, history, LX/ext scripts, lyrics). 歌曲缓存 row + toggle/limit (StorageSpaceView.swift:80-104)
// and 账号资料 row (StorageUsage.swift:9) ported 2026-12-16;
// song cache measures/enforces dataDirectory/AudioCache,
// account measures plugin cookies.json files (credentials
// themselves stay in the Keychain). Frame/theme stay Jack's:
// glass rows + glow, bar/legend take the theme accent where Coda
// uses red (StorageCapacityBar.swift:24,42).

@MainActor
final class AlohaStorageModel: ObservableObject {
    struct Snapshot {
        var deviceTotal: Int64 = 0
        var deviceAvailable: Int64 = 0
        var downloads: Int64 = 0
        var items: [Item: Int64] = [:]
        var appBytes: Int64 { downloads + items.values.reduce(0, +) }
        /// Card's three small items, summing to appBytes:
        /// 缓存 = clearable caches, 已下载 = downloads,
        /// 其他 = index + application + settings/other.
        var cacheBytes: Int64 { [.musicCache, .imageCache, .temporary, .library, .networkCache, .diagnostics].reduce(0) { $0 + (items[$1] ?? 0) } }
        var otherBytes: Int64 { max(0, appBytes - downloads - cacheBytes) }
        var deviceUsed: Int64 { max(0, deviceTotal - max(0, min(deviceTotal, deviceAvailable))) }
    }

    enum Item: String, CaseIterable, Identifiable {
        case musicCache, imageCache, temporary, library, networkCache, diagnostics, offlineIndex, account, application, other
        var id: String { rawValue }
        var isDeletable: Bool {
            switch self {
            case .musicCache, .imageCache, .temporary, .library, .networkCache, .diagnostics: true
            case .offlineIndex, .account, .application, .other: false
            }
        }
        var titleKey: String { "storage.item.\(rawValue)" }
        var detailKey: String { "storage.item.\(rawValue).detail" }
        var icon: String {
            switch self {
            case .musicCache: "music.note"
            case .imageCache: "photo.on.rectangle"
            case .temporary: "clock.arrow.circlepath"
            case .library: "music.note.list"
            case .networkCache: "network"
            case .diagnostics: "stethoscope"
            case .offlineIndex: "list.bullet.rectangle"
            case .account: "person.crop.circle"
            case .application: "app"
            case .other: "gearshape"
            }
        }
    }

    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var isLoading = false
    @Published private(set) var clearing: Item?
    @Published private(set) var message: String?
    let dataDirectory: URL?

    init(dataDirectory: URL?) { self.dataDirectory = dataDirectory }

    private var downloadsDirectory: URL? {
        dataDirectory?.appendingPathComponent("Downloads", isDirectory: true)
    }
    /// Coda 歌曲缓存 (`StorageSpaceModel.musicCacheDirectories`,
    /// StorageSpaceModel.swift:25-28): Aloha's song-cache folder.
    var musicCacheDirectory: URL? {
        dataDirectory?.appendingPathComponent("AudioCache", isDirectory: true)
    }
    /// Coda 账号资料 (StorageSpaceModel.swift:49): plugin cookie
    /// jars under ApplicationSupport/Aloha (AlohaPluginStores.swift:191).
    private var accountFiles: [URL] {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let base else { return [] }
        let root = base.appendingPathComponent("Aloha", isDirectory: true)
        let children = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return children.map { $0.appendingPathComponent("cookies.json") }
    }
    private var libraryFiles: [URL] {
        guard let dataDirectory else { return [] }
        return ["tvbox-music.json", "source-health.json"].map {
            dataDirectory.appendingPathComponent($0)
        }
    }
    private var diagnosticsFiles: [URL] {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return [base.appendingPathComponent("AlohaMusic/diagnostics.jsonl"),
                base.appendingPathComponent("AlohaMusic/Logs/runtime-0.jsonl")]
    }
    private var offlineIndexURLs: [URL] {
        guard let downloadsDirectory else { return [] }
        return ["downloads.json", "downloads-collections.json", "downloads-pending.json", "Artwork"]
            .map { downloadsDirectory.appendingPathComponent($0) }
    }
    private var bundleURL: URL {
        #if ALOHA_APP
        Bundle.main.bundleURL
        #else
        Bundle(for: AlohaModule.self).bundleURL
        #endif
    }

    func reload(clearMessage: Bool = true) async {
        guard !isLoading else { return }
        if clearMessage { message = nil }
        isLoading = true
        defer { isLoading = false }
        let dataDirectory = dataDirectory
        let downloadsDirectory = downloadsDirectory
        let libraryFiles = libraryFiles
        let diagnosticsFiles = diagnosticsFiles
        let offlineIndexURLs = offlineIndexURLs
        let musicCacheDirectory = musicCacheDirectory
        let accountFiles = accountFiles
        let bundleURL = bundleURL
        let imageDirectory = CoverImageCache.shared.directory
        let networkBytes = Int64(URLCache.shared.currentDiskUsage)
        snapshot = await Task.detached(priority: .utility) {
            var snap = Snapshot()
            let volume = try? (dataDirectory ?? bundleURL).resourceValues(
                forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
            snap.deviceTotal = Int64(volume?.volumeTotalCapacity ?? 0)
            snap.deviceAvailable = Int64(volume?.volumeAvailableCapacity ?? 0)
            let downloadsTotal = downloadsDirectory.map { AlohaStorageCard.size(of: $0) } ?? 0
            let offlineIndex = offlineIndexURLs.reduce(Int64(0)) { $0 + Self.size(of: $1) }
            snap.downloads = max(0, downloadsTotal - offlineIndex)
            snap.items[.offlineIndex] = offlineIndex
            snap.items[.musicCache] = musicCacheDirectory.map { AlohaStorageCard.size(of: $0) } ?? 0
            snap.items[.account] = accountFiles.reduce(Int64(0)) { $0 + Self.size(of: $1) }
            snap.items[.imageCache] = AlohaStorageCard.size(of: imageDirectory)
            snap.items[.temporary] = AlohaStorageCard.size(of: FileManager.default.temporaryDirectory)
            snap.items[.library] = libraryFiles.reduce(Int64(0)) { $0 + Self.size(of: $1) }
            snap.items[.networkCache] = networkBytes
            snap.items[.diagnostics] = diagnosticsFiles.reduce(Int64(0)) { $0 + Self.size(of: $1) }
            snap.items[.application] = AlohaStorageCard.size(of: bundleURL)
            let dataTotal = dataDirectory.map { AlohaStorageCard.size(of: $0) } ?? 0
            snap.items[.other] = max(0, dataTotal - downloadsTotal - (snap.items[.library] ?? 0) - (snap.items[.musicCache] ?? 0))
            return snap
        }.value
    }

    func clear(_ item: Item) async {
        guard item.isDeletable, clearing == nil, !isLoading else { return }
        clearing = item
        message = nil
        defer { clearing = nil }
        var failed = false
        switch item {
        case .musicCache:
            if let dir = musicCacheDirectory {
                failed = await Task.detached(priority: .userInitiated) { Self.remove([dir]) }.value
            }
        case .imageCache:
            await CoverImageCache.shared.clear()
        case .temporary:
            let cutoff = Date().addingTimeInterval(-10 * 60)
            failed = await Task.detached(priority: .userInitiated) {
                Self.remove([FileManager.default.temporaryDirectory], keepingModifiedAfter: cutoff)
            }.value
        case .library:
            let files = libraryFiles
            failed = await Task.detached(priority: .userInitiated) { Self.remove(files) }.value
        case .networkCache:
            URLCache.shared.removeAllCachedResponses()
        case .diagnostics:
            AlohaDiagnostics.shared.clear()
            let files = diagnosticsFiles
            failed = await Task.detached(priority: .userInitiated) { Self.remove(files) }.value
        case .offlineIndex, .account, .application, .other:
            return
        }
        message = failed ? L.string("storage.clearPartial")
            : String(format: L.string("storage.cleared"), L.string(item.titleKey))
        await reload(clearMessage: false)
    }

    /// Coda `AudioCache.enforce` via host task
    /// (StorageSpaceView.swift:196-202): trim oldest song-cache
    /// files until under the limit.
    func enforceMusicCacheLimit(megabytes: Int) async {
        guard let dir = musicCacheDirectory else { return }
        await Task.detached(priority: .utility) {
            // Folder-aware: HLS entries are folders of segments,
            // counted and trimmed as units with their metadata,
            // so the trim settles the same number the page shows.
            SongCacheDirectoryTrim.trim(
                directory: dir, limitBytes: Int64(megabytes) * 1_000_000)
        }.value
    }

    nonisolated static func size(of url: URL) -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        if isDirectory.boolValue { return AlohaStorageCard.size(of: url) }
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
        return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
    }

    /// Coda `StorageSpaceModel.remove` (:96-125): folders are
    /// emptied, files removed, recently written files kept when a
    /// cutoff is given.
    nonisolated static func remove(_ urls: [URL], keepingModifiedAfter cutoff: Date? = nil) -> Bool {
        let manager = FileManager.default
        var failed = false
        func delete(_ target: URL) {
            do { try manager.removeItem(at: target) } catch {
                if (error as NSError).code != NSFileNoSuchFileError { failed = true }
            }
        }
        func empty(_ directory: URL) {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
            for child in (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? [] {
                let info = try? child.resourceValues(forKeys: Set(keys))
                guard let cutoff else { delete(child); continue }
                if info?.isDirectory == true, info?.isSymbolicLink != true {
                    empty(child)
                    if (try? manager.contentsOfDirectory(atPath: child.path))?.isEmpty == true {
                        try? manager.removeItem(at: child)
                    }
                } else if (info?.contentModificationDate ?? .distantFuture) < cutoff {
                    delete(child)
                }
            }
        }
        for url in urls {
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue { empty(url) } else { delete(url) }
        }
        return failed
    }
}

struct AlohaStorageDetailView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @StateObject private var model: AlohaStorageModel
    let viewModel: AlohaViewModel?
    @State private var pendingDeletion: AlohaStorageModel.Item?
    @State private var automaticLimitMB: Int?
    @AppStorage("aloha.enableAudioCache") private var enableAudioCache = true
    @AppStorage("aloha.audioCacheAutomatic") private var audioCacheAutomatic = true
    @AppStorage("aloha.audioCacheSizeMB") private var audioCacheSizeMB = 500
    @Environment(\.scenePhase) private var scenePhase

    init(settingsStore: PluginSettingsStore, dataDirectory: URL?, viewModel: AlohaViewModel? = nil) {
        self.settingsStore = settingsStore
        self.viewModel = viewModel
        _model = StateObject(wrappedValue: AlohaStorageModel(dataDirectory: dataDirectory))
    }

    var body: some View {
        Form {
            Group {
            Section {
                capacityHeader
                LabeledContent {
                    Text(model.snapshot.map { format($0.appBytes) } ?? "—")
                        .font(.body.weight(.semibold)).monospacedDigit()
                } label: {
                    SettingsFormLabel(symbol: "internaldrive", tint: .gray, title: L.string("storage.appUsage"))
                }
                NavigationLink(value: AlohaSettingsSubrouteID(id: "cached-songs")) {
                    HStack {
                        SettingsFormLabel(symbol: "arrow.down.circle", tint: settingsStore.settings.themeAccent, title: L.string("storage.downloaded"))
                        Spacer()
                        Text(model.snapshot.map { format($0.downloads) } ?? "—")
                            .foregroundStyle(.secondary).monospacedDigit()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(viewModel == nil)
                .navigationLinkIndicatorVisibility(.hidden)
                Picker(selection: $settingsStore.settings.audioQuality) {
                    ForEach(AudioQualityPreference.allCases, id: \.self) { quality in
                        Text(audioQualityLabel(quality)).tag(quality)
                    }
                } label: {
                    SettingsFormLabel(symbol: "waveform", tint: .pink, title: L.string("storage.downloadQuality"))
                }
                ForEach(AlohaStorageModel.Item.allCases) { item in
                    itemRow(item)
                }
                // Coda 歌曲缓存开关 + 上限 (StorageSpaceView.swift:80-104).
                Toggle(isOn: $enableAudioCache) {
                    SettingsFormLabel(symbol: "slider.horizontal.3", tint: .indigo, title: L.string("storage.songCache"))
                }
                if enableAudioCache {
                    Picker(selection: cacheLimitSelection) {
                        if let automaticLimitMB {
                            Text(String(format: L.string("storage.cacheLimit.autoValue"),
                                        format(Int64(automaticLimitMB) * 1_000_000))).tag(0)
                        } else {
                            Text(L.string("storage.cacheLimit.auto")).tag(0)
                        }
                        ForEach(manualCacheLimitsMB, id: \.self) { megabytes in
                            Text(format(Int64(megabytes) * 1_000_000)).tag(megabytes)
                        }
                    } label: {
                        SettingsFormLabel(symbol: "arrow.up.to.line", tint: .blue, title: L.string("storage.cacheLimit"))
                    }
                }
                if let message = model.message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(L.string("downloads.storage"))
            } footer: {
                Text(L.string("storage.footer"))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("downloads.storage"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            AlohaSettingsSubrouteStore.shared.register(id: "cached-songs") { [viewModel] in
                AnyView(Group {
                    if let viewModel {
                        MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                                           player: viewModel.player, viewModel: viewModel)
                    }
                })
            }
        }
        .confirmationDialog(pendingDeletion.map {
                                String(format: L.string("storage.deleteTitle"), L.string($0.titleKey))
                            } ?? "",
                            isPresented: Binding(get: { pendingDeletion != nil },
                                                 set: { if !$0 { pendingDeletion = nil } }),
                            titleVisibility: .visible, presenting: pendingDeletion) { item in
            Button(L.string("storage.delete"), role: .destructive) {
                Task { await model.clear(item) }
            }
            Button(L.string("storage.cancel"), role: .cancel) {}
        } message: { item in
            Text(L.string(item.detailKey))
        }
        .task(id: scenePhase) {
            if scenePhase == .active, model.clearing == nil {
                await model.reload()
            }
        }
        // Coda host task (StorageSpaceView.swift:196-202).
        .task(id: [enableAudioCache ? (audioCacheAutomatic ? -1 : audioCacheSizeMB) : 0]) {
            guard enableAudioCache else { return }
            let limit = await effectiveAudioCacheSizeMB()
            automaticLimitMB = audioCacheAutomatic ? limit : nil
            await model.enforceMusicCacheLimit(megabytes: limit)
            await model.reload()
        }
    }

    private var cacheLimitSelection: Binding<Int> {
        Binding(get: { audioCacheAutomatic ? 0 : audioCacheSizeMB },
                set: { value in
                    if value == 0 { audioCacheAutomatic = true }
                    else { audioCacheAutomatic = false; audioCacheSizeMB = value }
                })
    }
    private var manualCacheLimitsMB: [Int] {
        var sizes = [500, 1_000, 2_000, 5_000, 10_000]
        if !audioCacheAutomatic, !sizes.contains(audioCacheSizeMB) {
            sizes.append(audioCacheSizeMB); sizes.sort()
        }
        return sizes
    }
    /// Coda `AutomaticCacheLimit` (AutomaticCacheLimit.swift:6-26,35-47).
    private func effectiveAudioCacheSizeMB() async -> Int {
        guard audioCacheAutomatic else { return audioCacheSizeMB }
        let used = model.snapshot?.items[.musicCache] ?? 0
        let free = await Task.detached(priority: .utility) { () -> Int64 in
            let volume = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let values = try? volume.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            return values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0)
        }.value
        let recoverable = max(0, free) + max(0, used)
        let allowance = max(0, recoverable - 1_000_000_000) / 1_000_000
        let wanted = min(Int64(30_000), max(Int64(2_000), recoverable / 10 / 1_000_000))
        return Int(min(wanted, allowance))
    }

    @ViewBuilder
    private var capacityHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let snapshot = model.snapshot, snapshot.deviceTotal > 0 {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(deviceName).font(.headline)
                        Spacer()
                        capacityText(snapshot)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(deviceName).font(.headline)
                        capacityText(snapshot)
                    }
                }
                capacityBar(snapshot)
            } else if model.isLoading {
                HStack { ProgressView(); Text(L.string("storage.calculating")).foregroundStyle(.secondary) }
            } else {
                Text(L.string("storage.capacityUnavailable")).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    /// Coda `StorageCapacityBar` (:5-56): 18pt segmented bar,
    /// legend Aloha / 其他已用 / 可用； the app segment takes the
    /// theme accent instead of Coda's red.
    private func capacityBar(_ snapshot: AlohaStorageModel.Snapshot) -> some View {
        let total = Double(max(1, snapshot.deviceTotal))
        let app = Double(max(0, min(snapshot.deviceUsed, snapshot.appBytes))) / total
        let other = Double(max(0, snapshot.deviceUsed - min(snapshot.deviceUsed, snapshot.appBytes))) / total
        let free = Double(snapshot.deviceTotal - snapshot.deviceUsed) / total
        let accent = settingsStore.settings.themeAccent
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    accent.frame(width: geometry.size.width * app)
                    Color.gray.opacity(0.45).frame(width: geometry.size.width * other)
                    Color.primary.opacity(0.04).frame(width: geometry.size.width * free)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
            }
            .frame(height: 18)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legend(accent) }
                VStack(alignment: .leading, spacing: 8) { legend(accent) }
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private func legend(_ accent: Color) -> some View {
        legendItem("Aloha", color: accent)
        legendItem(L.string("storage.legend.otherUsed"), color: .gray.opacity(0.55))
        legendItem(L.string("storage.legend.available"), color: .primary.opacity(0.12))
    }

    private func legendItem(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundStyle(.secondary)
        }
    }

    private var deviceName: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }

    private func capacityText(_ snapshot: AlohaStorageModel.Snapshot) -> some View {
        Text(String(format: L.string("storage.capacity"),
                    format(snapshot.deviceUsed), format(snapshot.deviceTotal)))
            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
    }

    private func itemRow(_ item: AlohaStorageModel.Item) -> some View {
        let bytes = model.snapshot?.items[item]
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(L.string(item.titleKey))
                        Spacer()
                        Text(bytes.map(format) ?? "—").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Text(L.string(item.detailKey))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                SettingsIconTile(symbol: item.icon, tint: settingsStore.settings.themeAccent)
            }
            if item.isDeletable {
                if model.clearing == item {
                    ProgressView().controlSize(.small)
                } else {
                    Button(L.string("storage.delete"), role: .destructive) { pendingDeletion = item }
                        .buttonStyle(.borderless)
                        .disabled(model.isLoading || model.clearing != nil || (bytes ?? 0) == 0)
                }
            }
        }
    }

    private func audioQualityLabel(_ quality: AudioQualityPreference) -> String {
        switch quality {
        case .losslessFirst: return L.string("settings.audioQuality.losslessFirst")
        case .losslessOnly: return L.string("settings.audioQuality.losslessOnly")
        case .high: return L.string("settings.audioQuality.high")
        case .standard: return L.string("settings.audioQuality.standard")
        }
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: iCloud sync (Coda page, iCloud Drive transport)
//
// Jack 2026-12-12: "iCloud 同步页做成Coda的" — page ported
// from Coda 0.1.6 `SyncSettingsSection.swift:1-149` (sync
// toggle + caption, 同步账号/同步插件 choices, waiting-plugin
// approval, 立即上传/立即同步, folder row, 重新连接, error),
// inside Aloha's frame/colour theme (Jack's standing rule).
// This supersedes the Yingxia-shaped Drive-only page; the
// transport stays Jack's 2026-12-11 Drive direction: files
// live in the ubiquity container's Documents/AlohaSync, or
// a Files-picked iCloud Drive folder when there is no
// container (unsigned IPA / plugin host), coordinated with
// NSFileCoordinator, discovered with NSMetadataQuery.
// Synced: settings/playlists/favorites/history always;
// account logins (coda-login v1 export) and installed
// plugin packages when their Coda choices are on. Gaps vs
// Coda SyncService: no playback handoff/checkpoint, no
// per-record merge (stamp last-write-wins), account logout
// does not propagate, plugin enable-state does not sync
// (synced plugins wait for approval here, Coda :62-78).

@MainActor
final class AlohaCloudSync: ObservableObject {
    static let enabledKey = "aloha.iCloudSync.enabled"
    static let folderBookmarkKey = "aloha.iCloudSync.folderBookmark"
    static let folderNameKey = "aloha.iCloudSync.folderName"
    static let containerID = "iCloud.com.aloha.music"
    static let syncedFiles = ["playlists.json", "favorites.json", "playback-history.json"]
    // Coda SyncService keys/defaults (:67-69,88-90).
    static let includesAccountsKey = "aloha.iCloudSync.includesAccounts"
    static let includesPluginsKey = "aloha.iCloudSync.includesPlugins"
    static let lastSyncedKey = "aloha.iCloudSync.lastSyncedAt"
    static let waitingPluginsKey = "aloha.iCloudSync.waitingPlugins"
    static let syncedPluginIDsKey = "aloha.iCloudSync.syncedPluginIDs"

    enum ManualActivity { case upload, sync }

    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }
    @Published private(set) var message: String?
    /// Name of the user-picked iCloud Drive folder (fallback
    /// when the ubiquity container is unavailable), if any.
    @Published private(set) var pickedFolderName: String? =
        UserDefaults.standard.string(forKey: AlohaCloudSync.folderNameKey)
    /// Coda `includesAccounts/includesPlugins` (SyncService.swift:24-25).
    @Published private(set) var includesAccounts: Bool
    @Published private(set) var includesPlugins: Bool
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var manualActivity: ManualActivity?
    @Published private(set) var errorMessage: String?
    /// Synced plugins installed here but not yet approved
    /// (Coda `pluginsAwaitingApproval`, SyncSettingsSection.swift:62-78).
    @Published private(set) var waitingPlugins: [AlohaInstalledPlugin] = []

    private let settingsStore: PluginSettingsStore
    private let dataDirectory: URL?
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?

    init(settingsStore: PluginSettingsStore, dataDirectory: URL?) {
        self.settingsStore = settingsStore
        self.dataDirectory = dataDirectory
        self.enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        self.includesAccounts = UserDefaults.standard.object(forKey: Self.includesAccountsKey) as? Bool ?? true
        self.includesPlugins = UserDefaults.standard.object(forKey: Self.includesPluginsKey) as? Bool ?? true
        self.lastSyncedAt = UserDefaults.standard.object(forKey: Self.lastSyncedKey) as? Date
        refreshWaitingPlugins()
    }

    /// Coda `connected/directoryName` (SyncService.swift:19,27).
    var connected: Bool { Self.driveDirectory != nil }
    var directoryName: String? {
        pickedFolderName ?? (Self.containerDirectory != nil ? "AlohaSync" : nil)
    }

    private func refreshWaitingPlugins() {
        let waiting = Set(UserDefaults.standard.stringArray(forKey: Self.waitingPluginsKey) ?? [])
        waitingPlugins = AlohaPluginManager.shared.plugins.filter { waiting.contains($0.id) && !$0.isApproved }
    }

    /// Coda `approveSyncedPlugins` (SyncSettingsSection.swift:73).
    func approveWaitingPlugins() {
        for plugin in waitingPlugins { AlohaPluginManager.shared.approve(plugin.id, legacy: []) }
        UserDefaults.standard.removeObject(forKey: Self.waitingPluginsKey)
        refreshWaitingPlugins()
    }

    /// Coda `enable()` (SyncService.swift:173): false means the
    /// page must ask for a folder first (:17-18).
    func enable() -> Bool {
        guard connected else { return false }
        enabled = true
        errorMessage = nil
        startWatching()
        Task { await syncNow() }
        return true
    }

    func disable() { enabled = false }

    /// Coda `setIncludesAccounts` (:330-336); turning it off
    /// removes this device's uploaded logins from iCloud
    /// (SyncSettingsSection.swift:29 detail).
    func setIncludesAccounts(_ included: Bool) {
        guard included != includesAccounts else { return }
        includesAccounts = included
        UserDefaults.standard.set(included, forKey: Self.includesAccountsKey)
        if !included {
            _ = withDrive { drive in
                try? FileManager.default.removeItem(at: drive.appendingPathComponent("accounts.json"))
            }
        } else if enabled { push() }
    }

    /// Coda `setIncludesPlugins` (:338-344).
    func setIncludesPlugins(_ included: Bool) {
        guard included != includesPlugins else { return }
        includesPlugins = included
        UserDefaults.standard.set(included, forKey: Self.includesPluginsKey)
        if included, enabled { push() }
    }

    /// Coda `uploadNow/syncNow` (:349-380).
    @discardableResult
    func uploadNow() async -> Bool {
        guard manualActivity == nil else { return false }
        manualActivity = .upload
        defer { manualActivity = nil }
        return push()
    }

    @discardableResult
    func syncNow() async -> Bool {
        guard manualActivity == nil else { return false }
        manualActivity = .sync
        defer { manualActivity = nil }
        await pull(force: true)
        return push()
    }

    deinit {
        query?.stop()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// The ubiquity container's Drive folder, or nil without
    /// entitlement/iCloud (unsigned IPA / plugin host).
    nonisolated static var containerDirectory: URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: containerID)?
            .appendingPathComponent("Documents/AlohaSync", isDirectory: true)
    }

    /// The folder the user picked in the Files app (an iCloud
    /// Drive folder), resolved from its security-scoped
    /// bookmark — the fallback when there is no container.
    /// Bookmark mechanism: `LocalFolders.bookmarkData/resolve`
    /// (precedent `MusicLocalViews.swift:85` folder picker).
    nonisolated static var pickedDirectory: URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: folderBookmarkKey)
        else { return nil }
        var stale = false
        guard let url = try? LocalFolders.resolve(bookmark, stale: &stale)
        else { return nil }
        if stale, let fresh = try? LocalFolders.bookmarkData(url) {
            UserDefaults.standard.set(fresh, forKey: folderBookmarkKey)
        }
        return url
    }

    /// The sync folder: container when available, else the
    /// picked folder. Callers doing IO must go through
    /// `withDrive` so picked-folder access is started/stopped.
    nonisolated static var driveDirectory: URL? {
        containerDirectory ?? pickedDirectory
    }

    /// Runs `body` with the sync folder, starting
    /// security-scoped access around IO for a picked folder.
    private func withDrive<T>(_ body: (URL) -> T) -> T? {
        if let container = Self.containerDirectory { return body(container) }
        guard let picked = Self.pickedDirectory else { return nil }
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        return body(picked)
    }

    /// Remembers a folder picked in the Files app.
    func setPickedFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? LocalFolders.bookmarkData(url) else {
            message = L.string("settings.iCloud.unavailableNote")
            return
        }
        UserDefaults.standard.set(bookmark, forKey: Self.folderBookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent, forKey: Self.folderNameKey)
        pickedFolderName = url.lastPathComponent
        AlohaDiagnostics.shared.record("iCloud sync folder picked: \(url.lastPathComponent)",
                                       level: "info", tag: "Sync")
    }

    func removePickedFolder() {
        UserDefaults.standard.removeObject(forKey: Self.folderBookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.folderNameKey)
        pickedFolderName = nil
    }

    static var isAvailable: Bool { driveDirectory != nil }

    static var statusText: String {
        guard isAvailable else { return L.string("settings.iCloud.unavailable") }
        let on = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
        return L.string(on ? "settings.iCloud.on" : "settings.iCloud.off")
    }

    private func coordinatedWrite(_ data: Data, to url: URL) -> Bool {
        var ok = false
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing,
                                       error: &coordError) { target in
            try? FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            ok = (try? data.write(to: target, options: .atomic)) != nil
        }
        return ok && coordError == nil
    }

    private func coordinatedRead(_ url: URL) -> Data? {
        var data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [],
                                       error: nil) { target in
            data = try? Data(contentsOf: target)
        }
        return data
    }

    /// Push local state to iCloud Drive (toggle-on / 立即上传）.
    @discardableResult
    func push() -> Bool {
        guard enabled else { return false }
        guard Self.driveDirectory != nil, let dataDirectory else {
            message = L.string("settings.iCloud.pickFolderPrompt")
            errorMessage = message
            return false
        }
        var settings = settingsStore.settings
        settings.channelKeys = [:]
        settings.hywKey = ""
        var ok = true
        _ = withDrive { drive in
            if let data = try? JSONEncoder().encode(settings) {
                ok = coordinatedWrite(data, to: drive.appendingPathComponent("settings.json")) && ok
            }
            for name in Self.syncedFiles {
                if let data = try? Data(contentsOf: dataDirectory.appendingPathComponent(name)) {
                    ok = coordinatedWrite(data, to: drive.appendingPathComponent(name)) && ok
                }
            }
            if includesAccounts {
                // Coda 同步账号： logins ride as the coda-login v1
                // export (AlohaAccounts.swift:249-267).
                if let text = try? AlohaAccountStore.shared.exportLoginData() {
                    ok = coordinatedWrite(Data(text.utf8),
                                          to: drive.appendingPathComponent("accounts.json")) && ok
                } else {
                    try? FileManager.default.removeItem(at: drive.appendingPathComponent("accounts.json"))
                }
            }
            if includesPlugins {
                ok = pushPlugins(to: drive) && ok
            }
            let stamp = Data(String(Date().timeIntervalSince1970).utf8)
            ok = coordinatedWrite(stamp, to: drive.appendingPathComponent("stamp.txt")) && ok
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "aloha.sync.stamp")
        if ok {
            lastSyncedAt = Date()
            UserDefaults.standard.set(lastSyncedAt, forKey: Self.lastSyncedKey)
            errorMessage = nil
        } else {
            errorMessage = L.string("settings.iCloud.unavailableNote")
        }
        message = L.string(ok ? "settings.iCloud.synced" : "settings.iCloud.unavailableNote")
        AlohaDiagnostics.shared.record("iCloud Drive sync push ok=\(ok)",
                                       level: ok ? "info" : "warn", tag: "Sync")
        return ok
    }

    /// Coda 同步插件： installed packages copied under
    /// `Plugins/<id>/`, listed in `plugins.json` so other
    /// devices can install/uninstall to match.
    private func pushPlugins(to drive: URL) -> Bool {
        let manager = AlohaPluginManager.shared
        let installed = manager.plugins.filter { !$0.isDevelopment }
        let root = drive.appendingPathComponent("Plugins", isDirectory: true)
        var ok = true
        let list = installed.map { ["id": $0.id, "name": $0.manifest.name.localized,
                                    "version": $0.manifest.version, "digest": $0.digest] }
        if let data = try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys]) {
            ok = coordinatedWrite(data, to: drive.appendingPathComponent("plugins.json")) && ok
        }
        let fileManager = FileManager.default
        let keep = Set(installed.map(\.id))
        if let existing = try? fileManager.contentsOfDirectory(atPath: root.path) {
            for name in existing where !keep.contains(name) {
                try? fileManager.removeItem(at: root.appendingPathComponent(name))
            }
        }
        for plugin in installed {
            let source = AlohaPluginDirectories.package(plugin.id)
            let target = root.appendingPathComponent(plugin.id, isDirectory: true)
            try? fileManager.removeItem(at: target)
            do {
                try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
                try fileManager.copyItem(at: source, to: target)
            } catch { ok = false }
        }
        UserDefaults.standard.set(Array(keep).sorted(), forKey: Self.syncedPluginIDsKey)
        return ok
    }

    /// Watch the Drive folder; pull when a newer stamp lands.
    func startWatching() {
        guard enabled, Self.isAvailable else { return }
        guard Self.containerDirectory != nil else { pullIfNewer(); return }
        guard query == nil else { return }
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K ENDSWITH %@", NSMetadataItemFSNameKey, "stamp.txt")
        observer = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.pullIfNewer() }
        }
        self.query = query
        query.start()
        pullIfNewer()
    }

    func pullIfNewer() {
        Task { await pull(force: false) }
    }

    private func pull(force: Bool) async {
        guard enabled, Self.driveDirectory != nil, let dataDirectory else { return }
        // Resolve the folder once; security scope held for the
        // whole pull (picked-folder fallback).
        let picked = Self.containerDirectory == nil ? Self.pickedDirectory : nil
        let scoped = picked?.startAccessingSecurityScopedResource() ?? false
        defer { if scoped { picked?.stopAccessingSecurityScopedResource() } }
        guard let drive = Self.driveDirectory else { return }
        await pull(from: drive, dataDirectory: dataDirectory, force: force)
    }

    private func pull(from drive: URL, dataDirectory: URL, force: Bool) async {
        // Materialize placeholders before reading.
        for name in Self.syncedFiles + ["settings.json", "stamp.txt", "accounts.json", "plugins.json"] {
            try? FileManager.default.startDownloadingUbiquitousItem(
                at: drive.appendingPathComponent(name))
        }
        guard let stampData = coordinatedRead(drive.appendingPathComponent("stamp.txt")),
              let remoteStamp = Double(String(decoding: stampData, as: UTF8.self)),
              force || remoteStamp > UserDefaults.standard.double(forKey: "aloha.sync.stamp")
        else { return }
        if let data = coordinatedRead(drive.appendingPathComponent("settings.json")),
           var remote = try? JSONDecoder().decode(PluginSettings.self, from: data) {
            remote.channelKeys = settingsStore.settings.channelKeys
            remote.hywKey = settingsStore.settings.hywKey
            settingsStore.settings = remote
        }
        for name in Self.syncedFiles {
            if let data = coordinatedRead(drive.appendingPathComponent(name)) {
                try? data.write(to: dataDirectory.appendingPathComponent(name), options: .atomic)
            }
        }
        if includesAccounts,
           let data = coordinatedRead(drive.appendingPathComponent("accounts.json")),
           let text = String(data: data, encoding: .utf8) {
            _ = try? AlohaAccountStore.shared.importLoginData(text)
        }
        if includesPlugins {
            await pullPlugins(from: drive)
        }
        UserDefaults.standard.set(remoteStamp, forKey: "aloha.sync.stamp")
        lastSyncedAt = Date()
        UserDefaults.standard.set(lastSyncedAt, forKey: Self.lastSyncedKey)
        message = L.string("settings.iCloud.pulled")
        AlohaDiagnostics.shared.record("iCloud Drive sync pulled remote state",
                                       level: "info", tag: "Sync")
    }

    /// Install/uninstall to match `plugins.json`; new or
    /// changed packages install unapproved and wait on the
    /// page (Coda SyncSettingsSection.swift:62-78).
    private func pullPlugins(from drive: URL) async {
        guard let data = coordinatedRead(drive.appendingPathComponent("plugins.json")),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: String]]
        else { return }
        let manager = AlohaPluginManager.shared
        let remoteIDs = Set(list.compactMap { $0["id"] })
        let previouslySynced = Set(UserDefaults.standard.stringArray(forKey: Self.syncedPluginIDsKey) ?? [])
        for id in previouslySynced.subtracting(remoteIDs) where manager.plugins.contains(where: { $0.id == id }) {
            manager.uninstall(id)
        }
        var waiting = Set(UserDefaults.standard.stringArray(forKey: Self.waitingPluginsKey) ?? [])
        for entry in list {
            guard let id = entry["id"], let digest = entry["digest"] else { continue }
            if let local = manager.plugins.first(where: { $0.id == id }), local.digest == digest { continue }
            let remote = drive.appendingPathComponent("Plugins/\(id)", isDirectory: true)
            let staging = AlohaPluginDirectories.staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: AlohaPluginDirectories.staging,
                                                        withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: remote, to: staging)
                let staged = try await manager.stage(directory: staging, origin: .file("iCloud"))
                let installed = try manager.install(staged)
                if !installed.isApproved { waiting.insert(id) }
            } catch {
                try? FileManager.default.removeItem(at: staging)
                AlohaDiagnostics.shared.record("iCloud plugin sync failed \(id): \(error)",
                                               level: "warn", tag: "Sync")
            }
        }
        UserDefaults.standard.set(Array(waiting).sorted(), forKey: Self.waitingPluginsKey)
        UserDefaults.standard.set(Array(remoteIDs).sorted(), forKey: Self.syncedPluginIDsKey)
        refreshWaitingPlugins()
    }
}

struct AlohaICloudSyncView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let dataDirectory: URL?
    @StateObject private var sync: AlohaCloudSync
    @State private var pickingFolder = false
    @State private var connectionError: String?
    @State private var confirmsPlugins = false

    init(settingsStore: PluginSettingsStore, dataDirectory: URL?) {
        self.settingsStore = settingsStore
        self.dataDirectory = dataDirectory
        _sync = StateObject(wrappedValue: AlohaCloudSync(settingsStore: settingsStore,
                                                         dataDirectory: dataDirectory))
    }

    private var errorMessage: String? { connectionError ?? sync.errorMessage }
    private var accent: Color { settingsStore.settings.themeAccent }

    // Coda SyncSettingsSection.swift:13-59, in Aloha's glass
    // frame/colour theme. Coda's page is a settings section
    // (SettingsView.swift:293-297); here it is the pushed
    // iCloud page, same rows in the same order.
    var body: some View {
        Form {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(
                            get: { sync.enabled },
                            set: { enabled in
                                connectionError = nil
                                if enabled {
                                    if !sync.enable() { pickingFolder = true }
                                } else { sync.disable() }
                            }
                        )) {
                            SettingsFormLabel(symbol: "icloud.fill", tint: .blue,
                                              title: L.string("coda.sync.title"),
                                              titleColor: accent)
                        }
                        Text(L.string("coda.sync.caption"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    // Shown before sync is on too, so the choice
                    // comes before the first round (Coda :28).
                    choice("coda.sync.accounts", detail: "coda.sync.accountsDetail",
                           isOn: sync.includesAccounts) { sync.setIncludesAccounts($0) }
                    choice("coda.sync.plugins", detail: "coda.sync.pluginsDetail",
                           isOn: sync.includesPlugins) { sync.setIncludesPlugins($0) }
                    if sync.connected {
                        waitingPlugins
                        manualButton("coda.sync.uploadNow", symbol: "icloud.and.arrow.up",
                                     activity: .upload, done: "coda.sync.uploaded") {
                            await sync.uploadNow()
                        }
                        manualButton("settings.iCloud.syncNow",
                                     symbol: "arrow.triangle.2.circlepath.icloud",
                                     activity: .sync, done: "coda.sync.done") {
                            await sync.syncNow()
                        }
                        folderRow
                    } else if sync.enabled || errorMessage != nil {
                        Button { pickingFolder = true } label: {
                            SettingsActionLabel(symbol: "icloud.slash", tint: .blue,
                                                title: L.string("coda.sync.reconnect"),
                                                titleColor: accent)
                        }
                        .settingsFormRowButton()
                    }
                    if let error = errorMessage {
                        Text(error).font(.caption).foregroundStyle(settingsStore.settings.themeAmber)
                    }
                } footer: {
                    if let message = sync.message { Text(message) }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.iCloud.title"))
        .navigationBarTitleDisplayMode(.inline)
        // Coda pickDirectory (:122-148): multiple selection on
        // iOS (re-signed installs can leave a single-selection
        // picker unresponsive), never asCopy — sync needs the
        // folder itself. Exactly one folder.
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let directories):
                guard let directory = directories.first else { return }
                guard directories.count == 1 else {
                    connectionError = L.string("coda.sync.oneFolder")
                    return
                }
                connectionError = nil
                sync.setPickedFolder(directory)
                if !sync.enabled { _ = sync.enable() }
                else { Task { await sync.syncNow() } }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    connectionError = error.localizedDescription
                }
            }
        }
        .task { sync.startWatching() }
    }

    // Coda choice (:61-68).
    private func choice(_ title: String, detail: String, isOn: Bool,
                        set: @escaping (Bool) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { isOn }, set: set)) {
                Text(L.string(title)).foregroundStyle(accent)
            }
            Text(L.string(detail))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // Coda waitingPlugins (:70-85).
    @ViewBuilder private var waitingPlugins: some View {
        let waiting = sync.waitingPlugins
        if !waiting.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    confirmsPlugins = true
                } label: {
                    Text(String(format: L.string("coda.sync.enableSyncedPlugins"), waiting.count))
                        .foregroundStyle(accent)
                }
                .settingsFormRowButton()
                Text(waiting.map(\.manifest.name.localized).joined(separator: "、"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .confirmationDialog(L.string("coda.sync.enableSyncedTitle"),
                                isPresented: $confirmsPlugins, titleVisibility: .visible) {
                Button(L.string("coda.sync.enable")) { sync.approveWaitingPlugins() }
            } message: {
                Text(L.string("coda.sync.enableSyncedDetail"))
            }
        }
    }

    // Coda manualButton (:87-106); Aloha has no ToastCenter,
    // the result lands in the section footer message instead.
    private func manualButton(_ title: String, symbol: String,
                              activity: AlohaCloudSync.ManualActivity, done: String,
                              action: @escaping () async -> Bool) -> some View {
        Button {
            Task { _ = await action() }
        } label: {
            HStack {
                SettingsFormLabel(symbol: symbol, tint: .blue,
                                  title: L.string(title), titleColor: accent)
                Spacer()
                if sync.manualActivity == activity { ProgressView().controlSize(.small) }
            }
            .contentShape(Rectangle())
        }
        .settingsFormRowButton()
        .disabled(sync.manualActivity != nil || !sync.enabled)
    }

    // Coda folderRow (:108-120), plus Aloha's remove-folder
    // for the picked-folder fallback.
    private var folderRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let name = sync.directoryName {
                    Text(String(format: L.string("coda.sync.folderName"), name))
                        .foregroundStyle(accent)
                }
                if let date = sync.lastSyncedAt {
                    Text(String(format: L.string("coda.sync.lastSynced"),
                                date.formatted(date: .abbreviated, time: .shortened)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(L.string("coda.sync.change")) { pickingFolder = true }
                .buttonStyle(.borderless)
                .foregroundStyle(accent)
            if sync.pickedFolderName != nil {
                Button(role: .destructive) { sync.removePickedFolder() } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L.string("settings.iCloud.removeFolder"))
            }
        }
    }
}

// MARK: Backup & restore

/// One backup file (Yingxia BackupViews.swift:15-17): the
/// pure core type (AlohaCore/SettingsBackup.swift, unit
/// tested) — settings (keys stripped), playlists, favorites,
/// history, LX/ext metadata AND scripts, imported lyrics.
/// Never passwords or Keychain secrets.
typealias AlohaBackup = AlohaBackupFile

extension AlohaBackupFile {
    @MainActor
    static func make(settingsStore: PluginSettingsStore, dataDirectory: URL?) -> AlohaBackup {
        var backup = AlohaBackup()
        var settings = settingsStore.settings
        settings.channelKeys = [:]
        settings.hywKey = ""
        backup.settings = try? JSONEncoder().encode(settings)
        backup.files = AlohaBackup.collectFiles(dataDirectory: dataDirectory)
        return backup
    }

    @MainActor
    func restore(settingsStore: PluginSettingsStore, dataDirectory: URL?) {
        if let settings,
           var restored = try? JSONDecoder().decode(PluginSettings.self, from: settings) {
            restored.channelKeys = settingsStore.settings.channelKeys
            restored.hywKey = settingsStore.settings.hywKey
            settingsStore.settings = restored
        }
        writeFiles(dataDirectory: dataDirectory)
    }
}

private struct AlohaBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .data] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct AlohaBackupView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let dataDirectory: URL?
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    @State private var exportDocument: AlohaBackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pendingRestore: AlohaBackup?
    @State private var message: String?
    @StateObject private var webdav = AlohaWebDAVBackup()

    var body: some View {
        // Yingxia BackupSettingsView (BackupViews.swift:38-115):
        // 备份文件 / 订阅列表 / WebDAV groups in that order.
        // Music mapping: 订阅列表 = LX source update addresses
        // + extension origin addresses (plain text, one per
        // line, name,address — SubscriptionList Backup.swift:
        // 482-515).
        Form {
            Group {
                Section {
                    Button {
                        let backup = AlohaBackup.make(settingsStore: settingsStore,
                                                      dataDirectory: dataDirectory)
                        exportDocument = AlohaBackupDocument(
                            data: (try? backup.encoded()) ?? Data())
                        exporting = true
                    } label: {
                        SettingsActionLabel(symbol: "square.and.arrow.up", tint: .blue,
                                            title: L.string("settings.backup.export"),
                                            titleColor: .primary)
                    }
                    .settingsFormRowButton()
                    Button {
                        importing = true
                    } label: {
                        SettingsActionLabel(symbol: "square.and.arrow.down", tint: .green,
                                            title: L.string("settings.backup.import"),
                                            titleColor: .primary)
                    }
                    .settingsFormRowButton()
                } header: {
                    Text(L.string("settings.backup.file"))
                } footer: {
                    Text(message ?? L.string("settings.backup.note"))
                }
                // Yingxia 订阅列表 (BackupViews.swift:55-61):
                // export/import rows, indigo/teal tiles.
                Section {
                    AlohaPreservedSettingsLink(id: "subscription-export") {
                        AlohaSubscriptionExportView(settingsStore: settingsStore, subscription: subscription,
                                                    lxSources: lxSources, extSources: extSources)
                    } label: {
                        SettingsFormLabel(symbol: "list.bullet.rectangle.fill", tint: .indigo,
                                          title: L.string("settings.backup.subscriptions.export"),
                                          titleColor: .primary)
                    }
                    AlohaPreservedSettingsLink(id: "subscription-import") {
                        AlohaSubscriptionImportView(settingsStore: settingsStore, subscription: subscription,
                                                    lxSources: lxSources, extSources: extSources)
                    } label: {
                        SettingsFormLabel(symbol: "text.badge.plus", tint: .teal,
                                          title: L.string("settings.backup.subscriptions.import"),
                                          titleColor: .primary)
                    }
                } header: {
                    Text(L.string("settings.backup.subscriptions"))
                } footer: {
                    Text(L.string("settings.backup.subscriptions.note"))
                }
                Section {
                    if webdav.isConfigured {
                        AlohaPreservedSettingsLink(id: "webdav-server") {
                            AlohaWebDAVServerView(webdav: webdav, settingsStore: settingsStore)
                        } label: {
                            SettingsFormLabel(symbol: "server.rack", tint: .blue,
                                              title: L.string("settings.backup.webdav.server"),
                                              subtitle: webdav.serverSummary,
                                              titleColor: .primary)
                        }
                        Button {
                            Task {
                                await webdav.backupNow(
                                    backup: AlohaBackup.make(settingsStore: settingsStore,
                                                             dataDirectory: dataDirectory))
                            }
                        } label: {
                            SettingsActionLabel(symbol: "arrow.up.circle.fill", tint: .blue,
                                                title: L.string("settings.backup.webdav.now"),
                                                value: webdav.lastSuccess.map {
                                                    RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: Date())
                                                },
                                                busy: webdav.busy,
                                                titleColor: .primary)
                        }
                        .settingsFormRowButton()
                        .disabled(webdav.busy)
                        AlohaPreservedSettingsLink(id: "webdav-restore") {
                            AlohaWebDAVRestoreView(webdav: webdav, settingsStore: settingsStore) { backup in
                                restore(backup)
                            }
                        } label: {
                            SettingsFormLabel(symbol: "clock.arrow.circlepath", tint: .orange,
                                              title: L.string("settings.backup.webdav.restore"),
                                              titleColor: .primary)
                        }
                        Toggle(isOn: $webdav.autoBackup) {
                            SettingsFormLabel(symbol: "calendar.badge.clock", tint: .purple,
                                              title: L.string("settings.backup.webdav.auto"),
                                              subtitle: L.string("settings.backup.webdav.daily"),
                                              titleColor: .primary)
                        }
                    } else {
                        AlohaPreservedSettingsLink(id: "webdav-setup") {
                            AlohaWebDAVServerView(webdav: webdav, settingsStore: settingsStore)
                        } label: {
                            SettingsFormLabel(symbol: "server.rack", tint: .blue,
                                              title: L.string("settings.backup.webdav.setup"),
                                              subtitle: L.string("settings.backup.webdav.setupNote"),
                                              titleColor: .primary)
                        }
                    }
                } header: {
                    Text("WebDAV")
                } footer: {
                    Text(webdav.message ?? L.string("settings.backup.webdav.note"))
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.backup.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Daily WebDAV auto-backup when due (Yingxia
            // BackupCenter: opening Settings runs it).
            await webdav.autoBackupIfDue(
                backup: AlohaBackup.make(settingsStore: settingsStore,
                                         dataDirectory: dataDirectory))
        }
        .fileExporter(isPresented: $exporting, document: exportDocument,
                      contentType: .json,
                      defaultFilename: "Aloha-Backup-\(Self.dateStamp).json") { result in
            switch result {
            case .success:
                message = L.string("settings.backup.exported")
                AlohaDiagnostics.shared.record("Backup exported", level: "info", tag: "Backup")
            case .failure(let error):
                message = error.localizedDescription
            }
            exportDocument = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url),
                   let backup = try? AlohaBackup.decoded(data) {
                    pendingRestore = backup
                } else {
                    message = L.string("settings.backup.invalid")
                }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .confirmationDialog(L.string("settings.backup.confirmTitle"),
                            isPresented: Binding(get: { pendingRestore != nil },
                                                 set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button(L.string("settings.backup.restore"), role: .destructive) {
                if let pendingRestore { restore(pendingRestore) }
                pendingRestore = nil
                message = L.string("settings.backup.restored")
                AlohaDiagnostics.shared.record("Backup restored", level: "info", tag: "Backup")
            }
            Button(L.string("settings.backup.cancel"), role: .cancel) { pendingRestore = nil }
        } message: {
            Text(L.string("settings.backup.confirmNote"))
        }
    }

    /// Restore, then reload the source stores so restored
    /// LX/ext sources work without relaunching.
    private func restore(_ backup: AlohaBackup) {
        backup.restore(settingsStore: settingsStore, dataDirectory: dataDirectory)
        message = L.string("settings.backup.restored")
        Task {
            await lxSources?.refresh()
            await extSources?.refresh()
        }
    }

    private static var dateStamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return formatter.string(from: Date())
    }
}

/// WebDAV backup (Yingxia BackupCenter.swift / WebDAVBackup.swift):
/// backups in the server's Aloha folder, newest 10 kept, daily
/// auto-backup when due. Password in Keychain, never in backup.
@MainActor
final class AlohaWebDAVBackup: ObservableObject {
    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: "aloha.webdav.url") }
    }
    @Published var username: String {
        didSet { UserDefaults.standard.set(username, forKey: "aloha.webdav.user") }
    }
    @Published var autoBackup: Bool {
        didSet { UserDefaults.standard.set(autoBackup, forKey: "aloha.webdav.auto") }
    }
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    @Published private(set) var lastSuccess: Date?

    init() {
        serverURL = UserDefaults.standard.string(forKey: "aloha.webdav.url") ?? ""
        username = UserDefaults.standard.string(forKey: "aloha.webdav.user") ?? ""
        autoBackup = UserDefaults.standard.bool(forKey: "aloha.webdav.auto")
        let stamp = UserDefaults.standard.double(forKey: "aloha.webdav.lastSuccess")
        lastSuccess = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
    }

    var isConfigured: Bool { !serverURL.isEmpty && !username.isEmpty }
    var serverSummary: String {
        "\(username) · \(URL(string: serverURL)?.host ?? serverURL)"
    }

    private var folderURL: URL? { AlohaWebDAVCore.folderURL(serverURL: serverURL) }

    private func request(_ method: String, _ url: URL, body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(AlohaWebDAVCore.authorization(
            username: username, password: AlohaKeychain.password ?? ""),
            forHTTPHeaderField: "Authorization")
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// PROPFIND check before saving (Yingxia BV:234-245).
    func verify() async -> Bool {
        guard let folder = folderURL else { return false }
        busy = true
        defer { busy = false }
        do {
            var (_, status) = try await send(request("PROPFIND", folder))
            if status == 404 {
                (_, status) = try await send(request("MKCOL", folder))
            }
            message = (200..<300).contains(status) || status == 207
                ? nil : L.string("settings.backup.webdav.failed")
            return message == nil
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    func backupNow(backup: AlohaBackup) async {
        guard let folder = folderURL, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            _ = try await send(request("MKCOL", folder))
            let name = AlohaWebDAVCore.backupName()
            let data = try backup.encoded()
            let (_, status) = try await send(
                request("PUT", folder.appendingPathComponent(name), body: data))
            guard (200..<300).contains(status) else {
                throw NSError(domain: "WebDAV", code: status)
            }
            lastSuccess = Date()
            UserDefaults.standard.set(lastSuccess!.timeIntervalSince1970,
                                      forKey: "aloha.webdav.lastSuccess")
            message = L.string("settings.backup.exported")
            await prune()
            AlohaDiagnostics.shared.record("WebDAV backup ok", level: "info", tag: "Backup")
        } catch {
            message = L.string("settings.backup.webdav.failed")
            AlohaDiagnostics.shared.record("WebDAV backup failed: \(error.localizedDescription)",
                                           level: "warn", tag: "Backup")
        }
    }

    /// Daily auto-backup when due (Yingxia BC:98-110: ≥22h).
    func autoBackupIfDue(backup: AlohaBackup) async {
        guard AlohaWebDAVCore.autoBackupDue(autoBackup: autoBackup,
                                            configured: isConfigured,
                                            lastSuccess: lastSuccess) else { return }
        await backupNow(backup: backup)
    }

    func listBackups() async -> [String] {
        guard let folder = folderURL else { return [] }
        var request = request("PROPFIND", folder)
        request.setValue("1", forHTTPHeaderField: "Depth")
        guard let (data, status) = try? await send(request), status == 207,
              let text = String(data: data, encoding: .utf8) else { return [] }
        return AlohaWebDAVCore.backupNames(listing: text)
    }

    func download(_ name: String) async -> AlohaBackup? {
        guard let folder = folderURL,
              let (data, status) = try? await send(
                request("GET", folder.appendingPathComponent(name))),
              (200..<300).contains(status) else { return nil }
        return try? AlohaBackup.decoded(data)
    }

    private func prune() async {
        guard let folder = folderURL else { return }
        for name in AlohaWebDAVCore.prunable(await listBackups()) {
            _ = try? await send(request("DELETE", folder.appendingPathComponent(name)))
        }
    }

    func removeServer() {
        serverURL = ""
        username = ""
        autoBackup = false
        AlohaKeychain.password = nil
    }

    private static var stamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}

/// WebDAV password in Keychain only (Yingxia BC:7-42).
enum AlohaKeychain {
    private static let service = "com.aloha.music.webdav"
    static var password: String? {
        get {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecReturnData as String: true,
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
            ]
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            add[kSecAttrAccessible as String] =
                kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

struct AlohaWebDAVServerView: View {
    @ObservedObject var webdav: AlohaWebDAVBackup
    @ObservedObject var settingsStore: PluginSettingsStore
    @State private var password = ""
    @State private var confirmRemove = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Yingxia WebDAV server page (BV:186-255).
        Form {
            Group {
            Section {
                TextField("https://dav.jianguoyun.com/dav/", text: $webdav.serverURL)
                    .keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField(L.string("settings.backup.webdav.username"), text: $webdav.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField(L.string("settings.backup.webdav.password"), text: $password)
                Button {
                    webdav.serverURL = "https://dav.jianguoyun.com/dav/"
                } label: {
                    SettingsActionLabel(symbol: "cloud.fill", tint: .blue,
                                        title: L.string("settings.backup.webdav.jianguoyun"),
                                        titleColor: .primary)
                }
                .settingsFormRowButton()
            } footer: {
                Text(L.string("settings.backup.webdav.jianguoyunNote"))
            }
            Section {
                Button {
                    AlohaKeychain.password = password.isEmpty ? AlohaKeychain.password : password
                    Task { if await webdav.verify() { dismiss() } }
                } label: {
                    SettingsActionLabel(symbol: "checkmark.circle.fill", tint: .green,
                                        title: L.string("settings.backup.webdav.save"),
                                        busy: webdav.busy,
                                        titleColor: .primary)
                }
                .settingsFormRowButton()
                .disabled(webdav.serverURL.isEmpty || webdav.busy)
            }
            if webdav.isConfigured {
                Section {
                    Button(role: .destructive) {
                        if confirmRemove {
                            webdav.removeServer()
                            dismiss()
                        } else {
                            confirmRemove = true
                        }
                    } label: {
                        SettingsActionLabel(symbol: "trash", tint: .red,
                                            title: confirmRemove
                                                ? L.string("settings.backup.webdav.removeConfirm")
                                                : L.string("settings.backup.webdav.remove"),
                                            titleColor: .red)
                    }
                    .settingsFormRowButton()
                } footer: {
                    Text(L.string("settings.backup.webdav.removeNote"))
                }
            }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.backup.webdav.server"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AlohaWebDAVRestoreView: View {
    @ObservedObject var webdav: AlohaWebDAVBackup
    @ObservedObject var settingsStore: PluginSettingsStore
    let restore: (AlohaBackup) -> Void
    @State private var names: [String] = []
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Yingxia restore list (BV:276-324): newest first.
        List {
            if loaded && names.isEmpty {
                Text(L.string("settings.backup.webdav.empty"))
                    .foregroundStyle(.secondary)
            }
            ForEach(names, id: \.self) { name in
                Button {
                    Task {
                        if let backup = await webdav.download(name) {
                            restore(backup)
                            dismiss()
                        }
                    }
                } label: {
                    SettingsActionLabel(symbol: "doc.zipper", tint: .orange, title: name,
                                        titleColor: .primary)
                }
                .settingsFormRowButton()
            }
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.backup.webdav.restore"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            names = await webdav.listBackups()
            loaded = true
        }
    }
}


// MARK: Subscription list (Yingxia BackupViews.swift:480-560)

/// Music mapping of Yingxia's subscription list: the added
/// official source address + LX sources' update addresses +
/// extensions' origin addresses, plain
/// text `name,address` one per line (SubscriptionList
/// Backup.swift:482-515). File-imported sources with no
/// address are not listed (Yingxia export footer).
enum AlohaSubscriptionList {
    struct Item { var name: String; var address: String }

    @MainActor static func items(lx: LXSourceLibraryStore?, ext: ExtLibraryStore?,
                                 official: URL? = nil) -> [Item] {
        var seen = Set<String>(), out: [Item] = []
        if let official, seen.insert(official.absoluteString).inserted {
            out.append(Item(name: official.host() ?? official.absoluteString,
                            address: official.absoluteString))
        }
        for source in lx?.sources ?? [] where !source.updateURL.isEmpty {
            if seen.insert(source.updateURL).inserted {
                out.append(Item(name: source.info.name, address: source.updateURL))
            }
        }
        for ext in ext?.extensions ?? [] {
            guard let origin = ext.origin, !origin.isEmpty,
                  seen.insert(origin).inserted else { continue }
            out.append(Item(name: ext.name, address: origin))
        }
        return out
    }

    static func text(_ items: [Item]) -> String {
        AlohaSubscriptionListCore.text(items.map {
            AlohaSubscriptionListCore.Item(name: $0.name, address: $0.address)
        })
    }

    static func parse(_ text: String) -> [Item] {
        AlohaSubscriptionListCore.parse(text).map {
            Item(name: $0.name, address: $0.address)
        }
    }
}

/// Yingxia SubscriptionListExportView (BackupViews.swift:
/// 484-520): monospaced text, copy, share with preview.
struct AlohaSubscriptionExportView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    @State private var copied = false

    var body: some View {
        let items = AlohaSubscriptionList.items(lx: lxSources, ext: extSources,
                                                official: subscription.officialSourceURL)
        let text = AlohaSubscriptionList.text(items)
        Form {
            Group {
                Section {
                    Text(items.isEmpty ? "—" : text)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } footer: {
                    Text(items.isEmpty
                         ? L.string("settings.backup.subscriptions.empty")
                         : String(format: L.string("settings.backup.subscriptions.count"), items.count))
                }
                if !items.isEmpty {
                    Section {
                        Button {
                            UIPasteboard.general.string = text
                            copied = true
                        } label: {
                            SettingsActionLabel(symbol: "doc.on.doc", tint: .blue,
                                                title: L.string("settings.backup.subscriptions.copy"),
                                                value: copied ? L.string("settings.backup.subscriptions.copied") : nil,
                                                titleColor: .primary)
                        }
                        .settingsFormRowButton()
                        ShareLink(item: text,
                                  preview: SharePreview(L.string("settings.backup.subscriptions.export"))) {
                            SettingsActionLabel(symbol: "square.and.arrow.up", tint: .green,
                                                title: L.string("settings.backup.subscriptions.share"),
                                                titleColor: .primary)
                        }
                    }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.backup.subscriptions.export"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Yingxia SubscriptionListImportView (BackupViews.swift:
/// 523-560): paste or choose a text file, add one by one,
/// skipping addresses already here. Each address tries the
/// official source first, then LX import, then extension
/// import (all validate and
/// roll back on failure); duplicates by address are skipped
/// before importing (core add() does not dedupe).
struct AlohaSubscriptionImportView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    @State private var text = ""
    @State private var choosesFile = false
    @State private var progress: Int?
    @State private var result: String?

    var body: some View {
        let items = AlohaSubscriptionList.parse(text)
        Form {
            Group {
                Section {
                    TextEditor(text: $text)
                        .font(.system(.footnote, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(minHeight: 160)
                    Button { choosesFile = true } label: {
                        SettingsActionLabel(symbol: "doc.text", tint: .blue,
                                            title: L.string("settings.backup.subscriptions.chooseFile"),
                                            titleColor: .primary)
                    }
                    .settingsFormRowButton()
                } footer: {
                    Text(L.string("settings.backup.subscriptions.pasteNote"))
                }
                Section {
                    Button { add(items) } label: {
                        HStack(spacing: 8) {
                            SettingsFormLabel(
                                symbol: "plus.circle.fill", tint: .green,
                                title: items.isEmpty
                                    ? L.string("settings.backup.subscriptions.add")
                                    : String(format: L.string("settings.backup.subscriptions.addCount"), items.count),
                                titleColor: .primary)
                            Spacer(minLength: 0)
                            if let progress {
                                Text("\(progress + 1) / \(items.count)").foregroundStyle(.secondary)
                                ProgressView().controlSize(.small)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .settingsFormRowButton()
                    .disabled(items.isEmpty || progress != nil)
                } footer: {
                    if let result { Text(result) }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.backup.subscriptions.import"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.plainText, .text]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), data.count < 1 << 20,
               let read = String(data: data, encoding: .utf8) { text = read }
        }
    }

    private func add(_ items: [AlohaSubscriptionList.Item]) {
        result = nil
        progress = 0
        Task { @MainActor in
            let existing = Set(AlohaSubscriptionList.items(
                lx: lxSources, ext: extSources,
                official: subscription.officialSourceURL).map(\.address))
            var added = 0, skipped = 0
            var failed: [String] = []
            for (index, item) in items.enumerated() {
                progress = index
                if existing.contains(item.address) { skipped += 1; continue }
                if await addOne(item.address) {
                    added += 1
                } else {
                    failed.append(item.name.isEmpty ? item.address : item.name)
                }
            }
            progress = nil
            var text = String(format: L.string("settings.backup.subscriptions.result"), added, skipped)
            if !failed.isEmpty {
                text += "\n" + String(format: L.string("settings.backup.subscriptions.failed"), failed.joined(separator: ", "))
            }
            result = text
        }
    }

    /// Official source first (a subscription document with
    /// `yingxiaMusic`), then LX, then extension; each validates
    /// and rolls back on failure.
    private func addOne(_ address: String) async -> Bool {
        if let url = URL(string: address),
           (try? await subscription.addOfficialSource(url)) != nil { return true }
        if let lxSources,
           (try? await lxSources.importFromURL(address)) != nil { return true }
        if let extSources,
           (try? await extSources.importFromURL(address)) != nil { return true }
        return false
    }
}

// MARK: Diagnostics

/// In-app diagnostic log (Yingxia DiagnosticsView,
/// SettingsView.swift:3720+): ring buffer of the latest 1,000
/// events, persisted as JSON lines so a crash's run survives.
/// Fed by both logger adapters; secrets redacted on record.
final class AlohaDiagnostics: @unchecked Sendable {
    struct Entry: Codable, Identifiable {
        var id = UUID()
        var date = Date()
        var level: String
        var tag: String
        var message: String
    }

    static let shared = AlohaDiagnostics()
    private let lock = NSLock()
    private var storage: [Entry] = []
    private let capacity = 1000

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("AlohaMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("diagnostics.jsonl")
    }

    private init() {
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            let decoder = JSONDecoder()
            storage = text.split(separator: "\n").suffix(capacity).compactMap {
                try? decoder.decode(Entry.self, from: Data($0.utf8))
            }
        }
    }

    var entries: [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ message: String, level: String, tag: String) {
        let entry = Entry(level: level, tag: tag, message: Self.redact(message))
        lock.lock()
        storage.append(entry)
        if storage.count > capacity { storage.removeFirst(storage.count - capacity) }
        let snapshot = storage
        lock.unlock()
        let encoder = JSONEncoder()
        let lines = snapshot.compactMap { try? encoder.encode($0) }
            .map { String(decoding: $0, as: UTF8.self) }
            .joined(separator: "\n")
        try? lines.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    func clear() {
        lock.lock()
        storage = []
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL)
    }

    var exportText: String {
        let formatter = ISO8601DateFormatter()
        return entries.map {
            "\(formatter.string(from: $0.date)) [\($0.level)] [\($0.tag)] \($0.message)"
        }.joined(separator: "\n")
    }

    /// Strip credential-shaped values before anything is kept.
    static func redact(_ message: String) -> String {
        var result = message
        let patterns = [
            "(?i)(key|token|password|secret|authorization)[\"' ]*[:=][\"' ]*[^\\s\"',}]+",
            "https?://[^\\s\"']+\\?[^\\s\"']+",
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(
                of: pattern, with: "[redacted]", options: .regularExpression)
        }
        return result
    }
}

struct AlohaDiagnosticsView: View {
    // Yingxia `DiagnosticsView` (App/SettingsView.swift:3720-3933,
    // HEAD bdd83ff2) re-ported exactly: heading + action row in
    // one ViewThatFits, ONE settings card holding filters /
    // divider / log list / divider / status bar, caption note,
    // dropped + error lines below the card. Aloha's real merged
    // log sources (MusicDiagnostics + AlohaDiagnostics) feed it;
    // colours take the colour theme (accent / amber / rose from
    // the settings) where Yingxia takes Brand (Jack's theme
    // rule), and the card is Jack's settings glass row over the
    // theme canvas + glow, as every settings sub-page.
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var entries: [AlohaDiagnostics.Entry] = []
    @State private var level = "all"
    @State private var search = ""
    @State private var live = true
    @State private var dropped = 0
    @State private var error: String?
    @State private var exportURL: URL?
    @State private var exporting = false
    @State private var selected: AlohaDiagnostics.Entry?

    private var accent: Color { settingsStore.settings.themeAccent }
    private var amber: Color { settingsStore.settings.themeAmber }
    private var rose: Color { settingsStore.settings.themeAmber }

    /// Both real log sources merged, newest last: the core
    /// MusicDiagnostics producers (playback, database, sound…)
    /// and the settings/host AlohaDiagnostics. Levels
    /// normalized to Yingxia debug/info/warning/error.
    private static func mergedEntries() -> [AlohaDiagnostics.Entry] {
        let core = MusicDiagnostics.shared.snapshot().map {
            AlohaDiagnostics.Entry(id: $0.id, date: $0.date,
                                   level: $0.level.rawValue, tag: $0.category,
                                   message: $0.message)
        }
        let settings = AlohaDiagnostics.shared.entries.map { entry -> AlohaDiagnostics.Entry in
            var entry = entry
            if entry.level == "warn" { entry.level = "warning" }
            return entry
        }
        return (core + settings).sorted { $0.date < $1.date }.suffix(1000).map { $0 }
    }

    private var filtered: [AlohaDiagnostics.Entry] {
        entries.reversed().filter {
            (level == "all" || $0.level == level) &&
            (search.isEmpty || "\($0.tag) \($0.message)".localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // One ViewThatFits, never one inside another: the
            // nested pair made iOS 27 lay the page out forever,
            // so opening it froze the app (Yingxia :3742-3748).
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) { heading; Spacer(minLength: 24); actionRow }
                VStack(alignment: .leading, spacing: 16) { heading; actionRow }
                VStack(alignment: .leading, spacing: 16) { heading; VStack(alignment: .leading, spacing: 8) { actionButtons } }
            }
            VStack(spacing: 0) {
                filters.padding(16)
                Divider()
                logList
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: live ? "circle.fill" : "pause.circle.fill")
                        .font(.system(size: live ? 6 : 11))
                        .foregroundStyle(live ? accent : .secondary)
                    Text(live ? L.string("settings.diagnostics.live")
                              : L.string("settings.diagnostics.paused"))
                    Spacer()
                    Text("\(filtered.count) / \(entries.count)").monospacedDigit()
                }
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, AlohaDiagnosticGrid.inset).padding(.vertical, 12)
            }
            // Yingxia `.settingsCard(radius: SettingsStyle.radius)`
            // (:3762-3763): Jack's settings card over the glow.
            .background { SettingsGlassRowView(onGlow: true) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            Text(L.string("settings.diagnostics.note"))
                .font(.caption).foregroundStyle(.secondary)
            if dropped > 0 {
                Label(String(format: L.string("settings.diagnostics.dropped"), dropped),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(amber)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(rose)
                    .textSelection(.enabled)
            }
        }
        // Yingxia :3772-3774: gutter padding, maxWidth frame,
        // screenBackdrop — Aloha's theme canvas + glow.
        .padding(16)
        .frame(maxWidth: 1240).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            ThemeCanvas(palette: settingsStore.settings.themePalette,
                        dark: colorScheme == .dark).ignoresSafeArea()
            SettingsGlowView(settings: settingsStore.settings)
        }
        .navigationTitle(L.string("settings.diagnostics.title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { entry in
            AlohaDiagnosticDetail(entry: entry, tint: levelTint(entry.level))
        }
        .task {
            refresh()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
                if live { refresh() }
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.string("settings.diagnostics.activity")).font(.title2.weight(.bold))
            Text(L.string("settings.diagnostics.subtitle"))
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) { actionButtons }
    }

    // Yingxia actionButtons (:3797-3818) with Aloha's
    // GlassButtonStyle for `controlButton()`.
    @ViewBuilder private var actionButtons: some View {
        Button { live.toggle() } label: {
            ControlButtonLabel(title: live ? L.string("settings.diagnostics.pause")
                                           : L.string("settings.diagnostics.resume"),
                               systemImage: live ? "pause.fill" : "play.fill")
        }
        .buttonStyle(GlassButtonStyle(tint: accent))
        Button { refresh() } label: {
            Image(systemName: "arrow.clockwise").frame(width: 16, height: 16)
        }
        .buttonStyle(GlassButtonStyle(tint: accent))
        .accessibilityLabel(L.string("settings.diagnostics.refresh"))
        .help(L.string("settings.diagnostics.refresh"))
        Menu {
            Button { exportLogs() } label: {
                Label(L.string("settings.diagnostics.export"), menuIcon: "square.and.arrow.up")
            }.disabled(exporting)
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label(L.string("settings.diagnostics.share"), menuIcon: "square.and.arrow.up")
                }
            }
        } label: {
            ControlButtonLabel(title: exporting ? L.string("settings.diagnostics.exporting")
                                                : L.string("settings.diagnostics.logFiles"),
                               systemImage: "doc.text")
        }
        .buttonStyle(GlassButtonStyle(tint: accent))
    }

    private var filters: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L.string("settings.diagnostics.search"), text: $search)
                    .textFieldStyle(.plain).autocorrectionDisabled()
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.string("settings.diagnostics.clearSearch"))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    levelButton("all", title: L.string("settings.diagnostics.allLogs"),
                                count: entries.count, color: accent)
                    ForEach(["debug", "info", "warning", "error"], id: \.self) { item in
                        levelButton(item, title: levelTitle(item),
                                    count: entries.filter { $0.level == item }.count,
                                    color: levelTint(item))
                    }
                }
                .padding(.horizontal, 6)
            }
            .padding(.horizontal, -6)
        }
    }

    // Yingxia levelButton iOS branch (:3847-3861).
    private func levelButton(_ value: String, title: String, count: Int, color: Color) -> some View {
        Button { level = value } label: {
            HStack(spacing: 7) {
                if value != "all" { Circle().fill(color).frame(width: 5, height: 5) }
                Text(title).fontWeight(.semibold)
                Text("\(count)").monospacedDigit().foregroundStyle(.secondary)
                    .frame(minWidth: 26, alignment: .trailing)
            }
            .font(.caption).padding(.horizontal, 12).padding(.vertical, 8)
            .background(level == value ? color.opacity(0.14) : .clear, in: Capsule())
            .overlay { Capsule().strokeBorder(level == value ? color.opacity(0.35) : .clear, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(level == value ? .isSelected : [])
    }

    // Yingxia LogLevel tint/title (:3949-3967).
    private func levelTint(_ level: String) -> Color {
        switch level {
        case "info": accent
        case "warning": amber
        case "error": rose
        default: .secondary
        }
    }

    private func levelTitle(_ level: String) -> String {
        switch level {
        case "info": L.string("settings.diagnostics.infoLogs")
        case "warning": L.string("settings.diagnostics.warningLogs")
        case "error": L.string("settings.diagnostics.errorLogs")
        default: L.string("settings.diagnostics.debugLogs")
        }
    }

    private var logList: some View {
        let visible = filtered
        return GeometryReader { geometry in
            let compact = geometry.size.width < AlohaDiagnosticGrid.compactWidth
            VStack(spacing: 0) {
                if !compact {
                    HStack(alignment: .firstTextBaseline, spacing: AlohaDiagnosticGrid.gap) {
                        Text(L.string("settings.diagnostics.logTime"))
                            .frame(width: AlohaDiagnosticGrid.time, alignment: .leading)
                        Text(L.string("settings.diagnostics.logLevel"))
                            .frame(width: AlohaDiagnosticGrid.level, alignment: .leading)
                        Text(L.string("settings.diagnostics.logModule"))
                            .frame(width: AlohaDiagnosticGrid.module, alignment: .leading)
                        Text(L.string("settings.diagnostics.logMessage"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(width: AlohaDiagnosticGrid.accessory, height: 1)
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, AlohaDiagnosticGrid.inset).frame(height: 36)
                    .background(Color.primary.opacity(0.025))
                    Divider()
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { entry in
                            Button { self.selected = entry } label: {
                                AlohaDiagnosticRow(entry: entry, compact: compact,
                                                   tint: levelTint(entry.level))
                                    .foregroundStyle(.primary)
                            }
                            .glassRow()
                            Divider().padding(.horizontal, AlohaDiagnosticGrid.inset)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .overlay {
                    if visible.isEmpty {
                        emptyState(symbol: "waveform.path",
                                   title: L.string("settings.diagnostics.empty"),
                                   message: search.isEmpty && level == "all"
                                       ? L.string("settings.diagnostics.emptyNote")
                                       : L.string("settings.diagnostics.emptyFilter"),
                                   settings: settingsStore.settings)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Yingxia export() (:3898-3910): writes the retained logs
    /// to a file the ShareLink then shares (Log Files menu).
    private func exportLogs() {
        exporting = true
        Task {
            defer { exporting = false }
            let formatter = ISO8601DateFormatter()
            let text = Self.mergedEntries().map {
                "\(formatter.string(from: $0.date)) [\($0.level)] [\($0.tag)] \($0.message)"
            }.joined(separator: "\n")
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Aloha-Logs.txt")
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                exportURL = url
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func refresh() {
        let fresh = Self.mergedEntries()
        if entries.last?.id != fresh.last?.id { entries = fresh }
        dropped = MusicDiagnostics.shared.dropped
        error = MusicDiagnostics.shared.fileError
    }
}

// One grid for the header and every row (Yingxia
// DiagnosticGrid, SettingsView.swift:3970-3978).
private enum AlohaDiagnosticGrid {
    static let inset: CGFloat = 16
    static let gap: CGFloat = 12
    static let time: CGFloat = 76
    static let level: CGFloat = 76
    static let module: CGFloat = 112
    static let accessory: CGFloat = 12
    static let compactWidth: CGFloat = 620
}

// Yingxia DiagnosticRow iOS branch (SettingsView.swift:3980-4047).
private struct AlohaDiagnosticRow: View {
    let entry: AlohaDiagnostics.Entry
    let compact: Bool
    let tint: Color
    @State private var hovering = false
    var body: some View {
        Group {
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: AlohaDiagnosticGrid.gap) {
                        timestamp.frame(width: AlohaDiagnosticGrid.time, alignment: .leading)
                        badge.frame(width: AlohaDiagnosticGrid.level, alignment: .leading)
                        module
                        Spacer(minLength: 0)
                    }
                    message.lineLimit(2, reservesSpace: true)
                }
                .padding(.vertical, 12)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: AlohaDiagnosticGrid.gap) {
                    timestamp.frame(width: AlohaDiagnosticGrid.time, alignment: .leading)
                    badge.frame(width: AlohaDiagnosticGrid.level, alignment: .leading)
                    module.frame(width: AlohaDiagnosticGrid.module, alignment: .leading)
                    message.lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                        .frame(width: AlohaDiagnosticGrid.accessory)
                }
                .frame(height: 44)
            }
        }
        .padding(.horizontal, AlohaDiagnosticGrid.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovering ? Color.primary.opacity(0.04) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
    private var timestamp: some View {
        Text(entry.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            .lineLimit(1)
    }
    private var badge: some View {
        Text(entry.level.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint).frame(width: 60, height: 20)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
    }
    private var module: some View {
        Text(entry.tag).font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary).lineLimit(1)
    }
    private var message: some View {
        let preview = entry.message.split(whereSeparator: \.isWhitespace).filter {
            !$0.hasPrefix("session=") && !$0.hasPrefix("request=") && !$0.hasPrefix("command=")
        }.joined(separator: " ")
        return Text(preview)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.primary.opacity(0.88))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Yingxia DiagnosticDetail iOS branch (SettingsView.swift:4049-4072).
private struct AlohaDiagnosticDetail: View {
    let entry: AlohaDiagnostics.Entry
    let tint: Color
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(entry.level.uppercased())
                    .font(.caption.weight(.semibold)).foregroundStyle(tint)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassSurface(.regular.tint(tint.opacity(0.15)), in: Capsule())
                Text(entry.tag).font(.headline)
                Spacer()
                Button(L.string("settings.done")) { dismiss() }
                    .buttonStyle(GlassButtonStyle(tint: tint))
            }
            Text(entry.date.formatted(date: .abbreviated, time: .standard))
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(entry.message)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            .contentPanel(cornerRadius: 14)
        }
        .padding(24)
        .presentationDetents([.medium, .large])
    }
}

// MARK: Appearance (Yingxia AppearanceSettingsView, S:3034-3127)

/// The app's main tabs, shared by the appearance page
/// （启动页面/编辑标签栏） and the app's TabView. Raw values
/// persist in `aloha.launchTab` / `aloha.tabOrder`.
enum AlohaMainTab: String, CaseIterable, Identifiable {
    // Yingxia `PhoneTabs` (App/MoreView.swift:8-89, HEAD
    // 2b7beb9): the phone bar holds `barSlots` = 4 sections
    // (:18), then More is appended last (RootView.swift:105)
    // — five visible slots, the last the ellipsis More button
    // whenever sections overflow (Jack 2026-12-11 19:35 HST).
    // Duo's inner display (regular both ways) is
    // `wideBarSlots` = 7 (:20, slots :31-33). `arranged`
    // (:84-88): sections keep their order, the bar takes the
    // first `slots`, More takes the rest. Music order mapping
    // Yingxia's standard (MoreView.swift:35: home/discover/
    // live/search in bar; music/history/favorites/downloads/
    // settings in More): home/my-playlists/search in
    // the bar; history/favorites/cache/settings overflow into
    // More. On the wide bar seven fit, so only settings
    // overflows.
    case home, playlists, search, history, favorites, cache, settings, recommend, explore, report, library, more
    var id: String { rawValue }
    /// Yingxia `AppSection.launchChoices` (App/RootView.swift:
    /// 14-15): "Pages the app can open on: places one browses
    /// from, not Search, Settings or a folded tab" — home,
    /// discover, live, music, manga, novels, sites, files,
    /// favorites, downloads. Aloha's sections map: music →
    /// home （音乐）, favorites → favorites, downloads → cache;
    /// playlists is Aloha's own browse place. Search, history,
    /// settings and More are not launch pages (Jack 2026-12-12
    /// 01:22 HST: options must correspond to our tab bar).
    /// Listed in the user's own tab order (`storedOrder`), so
    /// the picker follows 编辑标签栏.
    static var launchChoices: [AlohaMainTab] {
        let choices: [AlohaMainTab] = [.home, .playlists, .favorites, .cache, .recommend, .explore, .report, .library]
        return storedOrder.filter { choices.contains($0) }
    }
    var title: String {
        switch self {
        case .home: L.string("nav.home")
        case .playlists: L.string("home.myPlaylists")
        case .search: L.string("more.globalSearch")
        case .history: L.string("more.history")
        case .favorites: L.string("more.favorites")
        case .cache: L.string("more.cache")
        case .recommend: L.string("coda.recommend")
        case .explore: L.string("coda.explore")
        case .report: L.string("coda.listeningReport")
        case .library: L.string("coda.library")
        case .settings: L.string("nav.settings")
        case .more: L.string("nav.more")
        }
    }
    var symbol: String {
        // Yingxia AppSection.icon (RootView.swift:24-41).
        switch self {
        case .home: "music.note"
        case .playlists: "music.note.list"
        case .search: "magnifyingglass"
        case .history: "clock.arrow.circlepath"
        case .favorites: "heart.fill"
        case .cache: "arrow.down.circle.fill"
        case .recommend: "house.fill"
        case .explore: "safari.fill"
        case .report: "chart.pie"
        case .library: "music.note.square.stack"
        case .settings: "slider.horizontal.3"
        case .more: "ellipsis"
        }
    }
    /// Yingxia AppSection.kubai (MoreView.swift:116-134);
    /// playlists has no Yingxia section: k-playlist-indigo
    /// (plainSymbols playlist + settings list.and.film map).
    /// Coda sections have no Yingxia artwork either; reuse
    /// shipped Kubai art (recommend home, explore compass,
    /// report calendar-clock, library grid) so More tiles/
    /// rows render full-size Kubai like the other cards
    /// instead of a small bare SF symbol in both styles
    /// (Jack 2026-12-13). Classic/system keeps `symbol`
    /// on the SectionGlyph plate at the same sizes.
    var kubai: String {
        switch self {
        case .home: "k-music-pink"
        case .playlists: "k-playlist-indigo"
        case .search: "k-search-blue"
        case .history: "k-history-amber"
        case .favorites: "k-heart-rose"
        case .cache: "k-download-teal"
        case .recommend: "k-home-green"
        case .explore: "k-compass-violet"
        case .report: "k-calendar-clock-purple"
        case .library: "k-grid-indigo"
        case .settings, .more: "k-settings-gray"
        }
    }
    /// Yingxia `AppSection.glyphTint` (MoreView.swift:92-113):
    /// each section's own tile colour — home is Yingxia's
    /// music section (pink), discover violet, search blue,
    /// history amber, favorites rose, cache/downloads teal,
    /// settings/more grey. Playlists has no Yingxia section;
    /// indigo matches its k-playlist-indigo artwork.
    /// Theme-derived (Jack 2026-12-13: one app, one colour
    /// theme): sections take the theme's accent and its decor
    /// colours (cyan / teal / amber), not fixed Yingxia hues.
    func glyphTint(_ settings: PluginSettings) -> Color {
        switch self {
        case .home, .search, .favorites, .library: settings.themeAccent
        case .playlists, .explore: settings.themeCyan
        case .history, .recommend: settings.themeAmber
        case .cache, .report: settings.themeTeal
        case .settings, .more: Color(white: 0.56)
        }
    }
    /// Sections in the user's order (More itself is not a
    /// section; an old stored "more" is dropped, missing
    /// sections append in standard order — Yingxia
    /// `init(stored:)`, MoreView.swift:58-75).
    static var storedOrder: [AlohaMainTab] {
        var stored: [AlohaMainTab] = []
        for tab in (UserDefaults.standard.string(forKey: "aloha.tabOrder") ?? "")
            .split(separator: ",").compactMap({ AlohaMainTab(rawValue: String($0)) })
        where tab != .more && !stored.contains(tab) { stored.append(tab) }
        return stored + allCases.filter { $0 != .more && !stored.contains($0) }
    }
    /// Bar places for these size classes (Yingxia
    /// `PhoneTabs.slots`, MoreView.swift:31-33).
    static func barSlots(horizontal: UserInterfaceSizeClass?,
                         vertical: UserInterfaceSizeClass?) -> Int {
        horizontal == .regular && vertical == .regular ? 7 : 4
    }
    /// Yingxia `PhoneTabs.arranged` (MoreView.swift:84-89)
    /// + trimmed storage (:53-82): "bar|more", trailing
    /// "more" in bar half marks a trimmed bar.
    static func arranged(slots: Int) -> (bar: [AlohaMainTab], more: [AlohaMainTab]) {
        let raw = UserDefaults.standard.string(forKey: "aloha.tabOrder") ?? ""
        let halves = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard halves.count == 2 else {
            let order = storedOrder
            return (Array(order.prefix(slots)), Array(order.dropFirst(slots)))
        }
        let barRaw = halves[0].split(separator: ",").map(String.init)
        let trimmed = barRaw.last == "more"
        var bar: [AlohaMainTab] = []
        for tab in barRaw.compactMap(AlohaMainTab.init(rawValue:))
        where tab != .more && !bar.contains(tab) && bar.count < 7 { bar.append(tab) }
        var more: [AlohaMainTab] = []
        let rest = halves[1].split(separator: ",").compactMap { AlohaMainTab(rawValue: String($0)) }
        for tab in bar + rest + allCases where tab != .more && !bar.contains(tab) && !more.contains(tab) {
            more.append(tab)
        }
        let all = bar + more
        let places = bar.count < 4 || trimmed ? min(bar.count, slots) : slots
        return (Array(all.prefix(places)), Array(all.dropFirst(places)))
    }
    static func barTabs(slots: Int) -> [AlohaMainTab] {
        arranged(slots: slots).bar + [.more]
    }
    static func moreTabs(slots: Int) -> [AlohaMainTab] {
        arranged(slots: slots).more
    }
}

struct AlohaAppearancePage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @AppStorage("aloha.appearance") private var appearance = "system"
    @AppStorage("aloha.language") private var language = ""
    @AppStorage("aloha.iconStyle") private var iconStyle = "kubai"
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    @AppStorage("aloha.contentScript") private var showsContentInAppScript = false
    @AppStorage("aloha.launchTab") private var launchTab = "home"
    @AppStorage("aloha.tabLabels") private var showsTabLabels = true
    @AppStorage("aloha.tabBarCollapses") private var collapsesTabBar = true

    /// The language choice the app was opened with, which its
    /// text is in (Yingxia `AppLanguage.launched`,
    /// SettingsView.swift:5006-5007). Captured on first access,
    /// before any pick made on this page can move it.
    private static let launchedLanguage =
        UserDefaults.standard.string(forKey: "aloha.language") ?? ""

    private var accent: Color { settingsStore.settings.themeAccent }

    // Groups and rows follow Yingxia `AppearanceSettingsView`
    // (App/SettingsView.swift:3034-3127) in order. Not carried
    // over, stated: Rating Sources (film scores — music has
    // none) and Media Badges (4K badges — music has none);
    // no dead rows for either. The lyrics appearance row is
    // Aloha's own (Jack kept it), after the Yingxia groups.
    var body: some View {
        Form {
            Group {
                Section {
                    #if ALOHA_APP
                    AlohaPreservedSettingsLink(id: "app-icon") {
                        AlohaAppIconPage(settingsStore: settingsStore)
                    } label: {
                        HStack(spacing: 8) {
                            SettingsFormLabel(symbol: "paintpalette.fill", tint: .pink,
                                              title: L.string("settings.appearance.appIcon"),
                                              titleColor: accent)
                                .lineLimit(1).layoutPriority(1)
                            Spacer(minLength: 0)
                            Text(AlohaAppIcon.currentTitle)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    #endif
                    AlohaPreservedSettingsLink(id: "color-theme") {
                        ColorThemeSettingsView(settingsStore: settingsStore)
                    } label: {
                        HStack(spacing: 8) {
                            SettingsFormLabel(symbol: "swatchpalette.fill", tint: .purple,
                                              title: L.string("Color Theme"),
                                              titleColor: accent)
                                .lineLimit(1).layoutPriority(1)
                            Spacer(minLength: 0)
                            // Value is the theme title only
                            // (Yingxia FormLink value, :3050);
                            // no swatch in the row.
                            Text(settingsStore.settings.theme.title)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Picker(selection: $appearance) {
                        Text(L.string("settings.appearance.system")).tag("system")
                        Text(L.string("settings.appearance.light")).tag("light")
                        Text(L.string("settings.appearance.dark")).tag("dark")
                    } label: {
                        SettingsFormLabel(symbol: "circle.lefthalf.filled", tint: .cyan,
                                          title: L.string("settings.appearance.mode"),
                                          titleColor: accent)
                    }
                    // Yingxia `IconStylePicker`
                    // (SettingsView.swift:882-893): Kubai
                    // artwork or plain system symbols. The
                    // rendering side reads `aloha.iconStyle`.
                    Picker(selection: $iconStyle) {
                        Text("Kubai").tag("kubai")
                        Text(L.string("settings.appearance.iconStyleSystem")).tag("system")
                    } label: {
                        SettingsFormLabel(symbol: "square.grid.2x2.fill", tint: .indigo,
                                          title: L.string("settings.appearance.iconStyle"),
                                          titleColor: accent)
                    }
                    // The two mini-bar sets (Jack 2026-12-13):
                    // Aloha's original strip, or Coda's bar
                    // (portrait mini capsule, landscape chrome
                    // bar in place of the tab bar/sidebar).
                    // Persisted under `aloha.miniBarStyle`,
                    // applied at once in both orientations.
                    Picker(selection: $miniBarStyle) {
                        Text(L.string("settings.appearance.miniBarAloha")).tag(AlohaMiniBarStyle.aloha)
                        Text(L.string("settings.appearance.miniBarCoda")).tag(AlohaMiniBarStyle.coda)
                    } label: {
                        SettingsFormLabel(symbol: "dock.rectangle", tint: .teal,
                                          title: L.string("settings.appearance.miniBarStyle"),
                                          titleColor: accent)
                    }
                    .accessibilityIdentifier("settings.miniBarStyle")
                }
                // Footer only once the pick differs from the
                // launched language (Yingxia :3068).
                Section {
                    Picker(selection: $language) {
                        Text(L.string("settings.appearance.systemLanguage")).tag("")
                        Text("English").tag("en")
                        Text("简体中文").tag("zh-Hans")
                        Text("繁體中文").tag("zh-Hant")
                        Text("日本語").tag("ja")
                        Text("한국어").tag("ko")
                    } label: {
                        SettingsFormLabel(symbol: "globe", tint: .blue,
                                          title: L.string("settings.appearance.language"),
                                          titleColor: accent)
                    }
                    .onChange(of: language) { _, code in
                        // Yingxia AppLanguage.choose (S:5009-5011):
                        // AppleLanguages, effective next launch.
                        if code.isEmpty {
                            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
                        } else {
                            UserDefaults.standard.set([code], forKey: "AppleLanguages")
                        }
                    }
                    // Yingxia `ContentText.offered` (:3079): the
                    // setting means something only in Chinese.
                    // Conversion itself is
                    // `AlohaContentText.display(_:)`
                    // (Localization.swift), reading
                    // `aloha.contentScript`.
                    if AlohaContentText.offered {
                        Toggle(isOn: $showsContentInAppScript) {
                            SettingsFormLabel(
                                symbol: "character.textbox", tint: .blue,
                                title: L.string("settings.appearance.contentScript"),
                                subtitle: L.string("settings.appearance.contentScriptNote"),
                                titleColor: accent)
                        }
                    }
                } footer: {
                    if language != Self.launchedLanguage {
                        Text(L.string("settings.appearance.languageNote"))
                    }
                }
                #if ALOHA_APP
                Section {
                    // A stored page no longer offered (search,
                    // history, settings from before) reads as
                    // 音乐， Yingxia `openingSection` fallback
                    // (App/Store.swift:224-226).
                    Picker(selection: Binding(
                        get: { AlohaMainTab.launchChoices.contains(
                                   AlohaMainTab(rawValue: launchTab) ?? .more)
                               ? launchTab : AlohaMainTab.home.rawValue },
                        set: { launchTab = $0 })) {
                        // Yingxia `launchChoices` minus hidden
                        // sections (SettingsView.swift:3101-3102);
                        // Aloha has no hidden sections. Only the
                        // browse places of our tab bar, in the
                        // user's tab order — not search, history,
                        // settings or More (RootView.swift:14-15).
                        ForEach(AlohaMainTab.launchChoices) {
                            Text($0.title).tag($0.rawValue)
                        }
                    } label: {
                        SettingsFormLabel(symbol: "house.fill", tint: .green,
                                          title: L.string("settings.appearance.launchPage"),
                                          titleColor: accent)
                    }
                }
                Section {
                    AlohaPreservedSettingsLink(id: "tab-bar-editor") {
                        AlohaTabBarEditorPage(settingsStore: settingsStore)
                    } label: {
                        SettingsFormLabel(symbol: "arrow.up.arrow.down", tint: .teal,
                                          title: L.string("settings.appearance.editTabBar"),
                                          subtitle: L.string("settings.appearance.editTabBarNote"),
                                          titleColor: accent)
                    }
                    Toggle(isOn: $showsTabLabels) {
                        SettingsFormLabel(symbol: "dock.rectangle", tint: .mint,
                                          title: L.string("settings.appearance.tabLabels"),
                                          titleColor: accent)
                    }
                    if #available(iOS 26, *) {
                        Toggle(isOn: $collapsesTabBar) {
                            SettingsFormLabel(symbol: "arrow.down.right.and.arrow.up.left",
                                              tint: .yellow,
                                              title: L.string("settings.appearance.collapseTabBar"),
                                              titleColor: accent)
                        }
                    }
                }
                #endif
                // Aloha extra, after the Yingxia groups: the
                // lyrics appearance page (Jack kept it; it
                // also sits in Settings proper).
                Section {
                    AlohaPreservedSettingsLink(id: "lyrics-appearance-appearance") {
                        LyricsAppearanceView(settingsStore: settingsStore)
                    } label: {
                        HStack(spacing: 8) {
                            SettingsFormLabel(symbol: "textformat",
                                              tint: settingsStore.settings.themeAmber,
                                              title: L.string("lyrics.appearance"),
                                              titleColor: accent)
                                .lineLimit(1).layoutPriority(1)
                            Spacer(minLength: 0)
                            Text(LyricsLook.shared.appearance.isStandard
                                 ? L.string("lyrics.appearance.default")
                                 : L.string("lyrics.appearance.custom"))
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.appearance.title"))
        .navigationBarTitleDisplayMode(.inline)
        // No page-level `preferredColorScheme`: Yingxia
        // applies the appearance once at the root
        // (ColorThemes.swift:425-428), and Aloha's app root
        // already does (AlohaApp). The duplicate on this
        // pushed page also overrode the theme's custom
        // scheme and made the enclosing presentation
        // re-evaluate on every pick — the page visibly
        // expanding/shrinking. Root application stays.
    }
}

#if ALOHA_APP
/// Alternate app icons (Yingxia AppIcons.swift:319+): the
/// grunge palm Aloha is the app's own; A/B/C/D/E/F/G/H
/// ship as alternate icon sets (B = the previous
/// primary, restored at Jack's request).
enum AlohaAppIcon {
    static let choices: [(name: String?, art: String, titleKey: String)] = [
        (nil, "IconArt-B", "settings.appearance.iconB"),
        ("AppIcon-A", "IconArt-A", "settings.appearance.iconA"),
        ("AppIcon-B", "IconArt-I", "settings.appearance.iconI"),
        ("AppIcon-C", "IconArt-C", "settings.appearance.iconC"),
        ("AppIcon-D", "IconArt-D", "settings.appearance.iconD"),
        ("AppIcon-E", "IconArt-E", "settings.appearance.iconE"),
        ("AppIcon-F", "IconArt-F", "settings.appearance.iconF"),
        ("AppIcon-G", "IconArt-G", "settings.appearance.iconG"),
        ("AppIcon-H", "IconArt-H", "settings.appearance.iconH"),
    ]
    static var currentTitle: String {
        let current = UIApplication.shared.alternateIconName
        let choice = choices.first { $0.name == current } ?? choices[0]
        return L.string(choice.titleKey)
    }
    /// Artwork of the icon currently in use (account-card
    /// avatar when no platform is signed in).
    static var currentArt: String {
        let current = UIApplication.shared.alternateIconName
        return (choices.first { $0.name == current } ?? choices[0]).art
    }
}

/// Yingxia `AppIconSettingsView` iOS branch
/// (AppIcons.swift:355-386) + `AppIconTile` (:469-528):
/// adaptive grid, 64pt icon, selected ring, title and check
/// below, note (or failure) as the group footer. The ring
/// and check take the theme accent, not Yingxia's
/// `systemAccent` (Jack's theme rule).
struct AlohaAppIconPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @State private var current = UIApplication.shared.alternateIconName
    @State private var failure: String?

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        Form {
            Group {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 78),
                                                 spacing: 12, alignment: .top)],
                              spacing: 18) {
                        ForEach(AlohaAppIcon.choices, id: \.art) { choice in
                            Button {
                                Task {
                                    do {
                                        try await UIApplication.shared
                                            .setAlternateIconName(choice.name)
                                        current = choice.name
                                        failure = nil
                                    } catch {
                                        failure = error.localizedDescription
                                    }
                                }
                            } label: {
                                tile(choice)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(
                                current == choice.name ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 10)
                } footer: {
                    Text(failure ?? L.string("settings.appearance.appIconNote"))
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.appearance.appIcon"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ choice: (name: String?, art: String, titleKey: String)) -> some View {
        let selected = current == choice.name
        let shape = RoundedRectangle(cornerRadius: 64 * 0.225, style: .continuous)
        return VStack(spacing: 6) {
            Image(choice.art)
                .resizable().interpolation(.high).scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5) }
                .padding(4)
                .overlay {
                    RoundedRectangle(cornerRadius: 64 * 0.225 + 4, style: .continuous)
                        .strokeBorder(selected ? accent : .clear, lineWidth: 2.5)
                }
            Text(L.string(choice.titleKey))
                .font(.caption)
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.body)
                .foregroundStyle(selected ? AnyShapeStyle(accent)
                                          : AnyShapeStyle(.tertiary))
        }
        .frame(width: 78)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Edit Tab Bar — exact Yingxia port (Jack 2026-12-11
/// 23:25 HST: no self-drawn substitute). Yingxia
/// `TabBarEditor` (App/MoreView.swift:440-560) +
/// `TabBarCollectionView` (:563-783) + `TabBarPreview`
/// (:153-174) + `TabBarReorder.reconcile`
/// (Sources/TVCore/TabBarReorder.swift:4-32) +
/// `PhoneTabs` storage/trimmed (:8-89), mapped to
/// AlohaMainTab / `aloha.tabOrder` ("bar|more", trimmed
/// bar marked by trailing "more" in the bar half).
struct AlohaTabBarEditorPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @State private var bar: [AlohaMainTab] = []
    @State private var more: [AlohaMainTab] = []
    @State private var done = false

    private var slots: Int {
        AlohaMainTab.barSlots(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
    }
    /// Yingxia `PhoneTabs.inUse` (MoreView.swift:26-29).
    private var sidebar: Bool {
        if #unavailable(iOS 18) { return false }
        return horizontalSizeClass != .compact
            && UIDevice.current.userInterfaceIdiom != .phone
    }
    private var standard: [AlohaMainTab] {
        AlohaMainTab.allCases.filter { $0 != .more }
    }
    private var footerText: String {
        L.string(sidebar ? "settings.appearance.editTabBarFooterSidebar"
                 : slots > 4 ? "settings.appearance.editTabBarFooterWide"
                 : "settings.appearance.editTabBarFooter")
    }

    var body: some View {
        Group {
            if sidebar {
                // Yingxia sidebar list (MoreView.swift:482-502).
                List {
                    Section {
                        ForEach(bar + more) { tab in
                            HStack(spacing: 12) {
                                SectionGlyph(icon: tab.symbol,
                                             tint: tab.glyphTint(settingsStore.settings), size: 30)
                                Text(tab.title).font(.body.weight(.medium)).lineLimit(1)
                            }
                            .padding(.vertical, 3)
                            .listRowBackground(SettingsGlassRowView(onGlow: true)
                                .clipShape(.rect(cornerRadius: 16, style: .continuous)))
                        }
                        .onMove(perform: moveSidebar)
                    } header: {
                        heading(L.string("settings.appearance.tabBar"), symbol: "dock.rectangle")
                    } footer: {
                        Text(footerText)
                    }
                }
                .listRowSpacing(8)
                .environment(\.editMode, .constant(.active))
                .scrollContentBackground(.hidden)
            } else {
                AlohaTabBarCollectionView(bar: $bar, more: $more, slots: slots,
                                          footerText: footerText,
                                          accent: settingsStore.settings.themeAccent,
                                          palette: settingsStore.settings.themePalette,
                                          settings: settingsStore.settings)
                    .ignoresSafeArea()
            }
        }
        .background {
            ThemeCanvas(palette: settingsStore.settings.themePalette,
                        dark: colorScheme == .dark).ignoresSafeArea()
            SettingsGlowView(settings: settingsStore.settings)
        }
        .navigationTitle(L.string("settings.appearance.editTabBar"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            guard bar.isEmpty, more.isEmpty else { return }
            let arranged = AlohaMainTab.arranged(slots: slots)
            bar = arranged.bar; more = arranged.more
        }
        // Done saves once the page is gone (Yingxia :520-523).
        .onDisappear {
            if done {
                var trimmedBar = bar
                if bar.count < slots { trimmedBar.append(.more) }
                UserDefaults.standard.set(
                    trimmedBar.map(\.rawValue).joined(separator: ",")
                        + "|" + more.map(\.rawValue).joined(separator: ","),
                    forKey: "aloha.tabOrder")
            }
        }
        .toolbar(sidebar ? .automatic : .hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L.string("settings.appearance.cancel")) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L.string("settings.done")) { done = true; dismiss() }
                    .fontWeight(.semibold)
            }
            ToolbarItem(placement: .bottomBar) {
                Button(L.string("settings.appearance.reset")) {
                    withAnimation(.smooth) {
                        bar = Array(standard.prefix(slots))
                        more = Array(standard.dropFirst(slots))
                    }
                }
                .disabled(bar + more == standard && bar.count == min(slots, standard.count))
            }
        }
    }

    private func heading(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .textCase(nil)
    }

    private func moveSidebar(from source: IndexSet, to destination: Int) {
        var order = bar + more
        order.move(fromOffsets: source, toOffset: destination)
        withAnimation(.smooth) {
            bar = Array(order.prefix(7)); more = Array(order.dropFirst(7))
        }
    }
}

/// Yingxia `TabBarPreview` (MoreView.swift:153-174).
private struct AlohaTabBarPreview: View {
    let bar: [AlohaMainTab]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(bar + [.more]) { item in
                VStack(spacing: 3) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 17, weight: .medium)).frame(height: 22)
                    Text(item.title)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(item == bar.first ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(maxWidth: .infinity)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 8)
        .glassSurface(.regular, in: Capsule())
        .animation(.smooth(duration: 0.3), value: bar)
        .accessibilityElement(children: .combine)
    }
}

@MainActor @Observable private final class AlohaTabBarPreviewModel {
    var bar: [AlohaMainTab]
    init(bar: [AlohaMainTab]) { self.bar = bar }
}

private struct AlohaLiveTabBarPreview: View {
    let model: AlohaTabBarPreviewModel
    var body: some View { AlohaTabBarPreview(bar: model.bar) }
}

/// Yingxia `TabBarCollectionView` (MoreView.swift:563-783):
/// real two-section UICollectionView list, diffable data
/// source, reorder across the boundary, preview section.
private struct AlohaTabBarCollectionView: UIViewControllerRepresentable {
    @Binding var bar: [AlohaMainTab]
    @Binding var more: [AlohaMainTab]
    let slots: Int
    let footerText: String
    let accent: Color
    let palette: ThemePalette
    let settings: PluginSettings

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> ContainerController {
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: Self.makeLayout())
        collectionView.backgroundColor = .clear
        collectionView.allowsSelection = false
        collectionView.delegate = context.coordinator
        context.coordinator.configure(collectionView)
        context.coordinator.apply(bar: bar, more: more, animated: false)
        return ContainerController(collectionView: collectionView)
    }

    func updateUIViewController(_ controller: ContainerController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.previewModel.bar = bar
        context.coordinator.apply(bar: bar, more: more, animated: true)
    }

    private static func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { sectionIndex, environment in
            var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            config.backgroundColor = .clear
            config.showsSeparators = false
            switch Section(rawValue: sectionIndex) {
            case .preview:
                config.headerMode = .none; config.footerMode = .none
            case .bar:
                config.headerMode = .supplementary; config.footerMode = .none
            case .more:
                config.headerMode = .supplementary; config.footerMode = .supplementary
            case nil:
                break
            }
            let section = NSCollectionLayoutSection.list(using: config, layoutEnvironment: environment)
            if sectionIndex != Section.preview.rawValue {
                section.interGroupSpacing = 8
            }
            return section
        }
    }

    enum Section: Int, Hashable, Sendable { case preview = 0, bar = 1, more = 2 }
    enum Item: Hashable, Sendable {
        case preview
        case tab(AlohaMainTab)
        var tab: AlohaMainTab? { if case .tab(let v) = self { v } else { nil } }
    }

    final class ContainerController: UIViewController {
        let collectionView: UICollectionView
        init(collectionView: UICollectionView) {
            self.collectionView = collectionView
            super.init(nibName: nil, bundle: nil)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
        override func loadView() {
            view = collectionView
            setContentScrollView(collectionView)
        }
    }

    @MainActor final class Coordinator: NSObject, UICollectionViewDelegate {
        var parent: AlohaTabBarCollectionView
        let previewModel: AlohaTabBarPreviewModel
        private var dataSource: UICollectionViewDiffableDataSource<Section, Item>?

        init(parent: AlohaTabBarCollectionView) {
            self.parent = parent
            previewModel = AlohaTabBarPreviewModel(bar: parent.bar)
        }

        func configure(_ collectionView: UICollectionView) {
            let previewReg = UICollectionView.CellRegistration<UICollectionViewListCell, Void> { [previewModel] cell, _, _ in
                cell.contentConfiguration = UIHostingConfiguration {
                    AlohaLiveTabBarPreview(model: previewModel)
                }
                .margins(.horizontal, 0).margins(.vertical, 4)
                cell.automaticallyUpdatesBackgroundConfiguration = false
                cell.backgroundConfiguration = .clear()
            }
            let accent = parent.accent
            let palette = parent.palette
            let settings = parent.settings
            let tabReg = UICollectionView.CellRegistration<UICollectionViewListCell, AlohaMainTab> { cell, _, tab in
                cell.contentConfiguration = UIHostingConfiguration {
                    HStack(spacing: 12) {
                        SectionGlyph(icon: tab.symbol, tint: tab.glyphTint(settings), size: 30)
                        Text(tab.title).font(.body.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                }
                .margins(.horizontal, 16).margins(.vertical, 8)
                cell.accessories = [.reorder(displayed: .always, options: .init(showsVerticalSeparator: false))]
                cell.automaticallyUpdatesBackgroundConfiguration = false
                var bg = UIBackgroundConfiguration.clear()
                bg.backgroundColor = UIColor { traits in
                    UIColor(traits.userInterfaceStyle == .dark ? palette.surfaceDark : palette.surfaceLight)
                }
                bg.cornerRadius = 16
                cell.backgroundConfiguration = bg
            }
            let headerReg = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { cell, _, indexPath in
                let isMore = indexPath.section == Section.more.rawValue
                let title = L.string(isMore ? "settings.appearance.inMore"
                                            : "settings.appearance.tabBar")
                let symbol = isMore ? "ellipsis" : "dock.rectangle"
                cell.contentConfiguration = UIHostingConfiguration {
                    Label(title, systemImage: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .margins(.horizontal, 16)
                .margins(.top, isMore ? 10 : 0)
                .margins(.bottom, 6)
                cell.automaticallyUpdatesBackgroundConfiguration = false
                cell.backgroundConfiguration = .clear()
            }
            let footerReg = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionFooter
            ) { [weak self] cell, _, _ in
                let text = self?.parent.footerText ?? ""
                cell.contentConfiguration = UIHostingConfiguration {
                    Text(text).font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .margins(.horizontal, 16).margins(.top, 8)
                cell.automaticallyUpdatesBackgroundConfiguration = false
                cell.backgroundConfiguration = .clear()
            }
            let dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { collectionView, indexPath, item in
                switch item {
                case .preview:
                    collectionView.dequeueConfiguredReusableCell(using: previewReg, for: indexPath, item: ())
                case .tab(let tab):
                    collectionView.dequeueConfiguredReusableCell(using: tabReg, for: indexPath, item: tab)
                }
            }
            dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
                if kind == UICollectionView.elementKindSectionHeader {
                    return collectionView.dequeueConfiguredReusableSupplementary(using: headerReg, for: indexPath)
                }
                return collectionView.dequeueConfiguredReusableSupplementary(using: footerReg, for: indexPath)
            }
            dataSource.reorderingHandlers.canReorderItem = { item in
                if case .tab = item { return true }
                return false
            }
            dataSource.reorderingHandlers.didReorder = { [weak self] transaction in
                self?.handleReorder(transaction)
            }
            self.dataSource = dataSource
        }

        func apply(bar: [AlohaMainTab], more: [AlohaMainTab], animated: Bool) {
            guard let dataSource else { return }
            let current = dataSource.snapshot()
            if current.sectionIdentifiers == [.preview, .bar, .more],
               current.itemIdentifiers(inSection: .bar).compactMap(\.tab) == bar,
               current.itemIdentifiers(inSection: .more).compactMap(\.tab) == more {
                return
            }
            var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
            snapshot.appendSections([.preview, .bar, .more])
            snapshot.appendItems([.preview], toSection: .preview)
            snapshot.appendItems(bar.map(Item.tab), toSection: .bar)
            snapshot.appendItems(more.map(Item.tab), toSection: .more)
            dataSource.apply(snapshot, animatingDifferences: animated)
        }

        private func handleReorder(_ transaction: NSDiffableDataSourceTransaction<Section, Item>) {
            let final = transaction.finalSnapshot
            let proposedBar = final.itemIdentifiers(inSection: .bar).compactMap(\.tab)
            let proposedMore = final.itemIdentifiers(inSection: .more).compactMap(\.tab)
            // Yingxia TabBarReorder.reconcile (TVCore:13-32).
            guard !proposedBar.isEmpty, parent.slots > 0 else { return }
            var bar = proposedBar
            var more = proposedMore
            var overflow: [AlohaMainTab] = []
            while bar.count > parent.slots {
                let dropIndex = bar.lastIndex(where: parent.bar.contains) ?? (bar.count - 1)
                overflow.insert(bar.remove(at: dropIndex), at: 0)
            }
            if !overflow.isEmpty { more.insert(contentsOf: overflow, at: 0) }
            previewModel.bar = bar
            parent.bar = bar
            parent.more = more
            if proposedBar != bar || proposedMore != more {
                Task { @MainActor [weak self] in
                    self?.apply(bar: bar, more: more, animated: true)
                }
            }
        }

        func collectionView(
            _ collectionView: UICollectionView,
            targetIndexPathForMoveOfItemFromOriginalIndexPath originalIndexPath: IndexPath,
            atCurrentIndexPath currentIndexPath: IndexPath,
            toProposedIndexPath proposedIndexPath: IndexPath
        ) -> IndexPath {
            if proposedIndexPath.section == Section.preview.rawValue {
                return IndexPath(item: 0, section: Section.bar.rawValue)
            }
            if originalIndexPath.section == Section.bar.rawValue,
               parent.bar.count <= 1,
               proposedIndexPath.section != Section.bar.rawValue {
                return IndexPath(item: 0, section: Section.bar.rawValue)
            }
            return proposedIndexPath
        }
    }
}
#endif


// MARK: - 来源与账号 (Yingxia SourcesLibraryView, music mapping)
//
// App-first (Jack 2026-12-11 19:25 HST: IPA is the primary
// product): pushed in the app tab's NavigationStack, aux "+"
// is a primaryAction toolbar item (Yingxia
// SourcesLibraryView.swift:186-190). Plugin: same page inside
// the host-presented settings stack; toolbar item still shows.
//
// Yingxia structure, element by element:
// - Hero counts card: LibraryHero plainBody (:1098-1132),
//   stat (:1148-1171) — counts only, radius 28 (heroRadius
//   :1036), padding 10, LibrarySurface (:1455-1471) =
//   contentPanel + white 0.08 stroke. Music stats: 来源 /
//   账户 / 音乐 (Yingxia: Sources/Subscriptions/Live/Drives;
//   live/drives dropped, stated).
// - Search field: SourceFilterField (SearchSourcesEditor.swift
//   :339-363): magnifier, plain field, clear button, callout,
//   padding h10/v7, Capsule primary 0.06. Placeholder Yingxia
//   "Find a source" / 查找订阅中的站点.
// - Chips: filterChips (:306-330) shown when filters > 2
//   (:156); LibraryChip (:1370-1392): symbol+name, subheadline
//   semibold, h14, height 36, glass capsule, selected primary
//   tint 0.1; chipSpacing 6 (:1035). Kinds LibraryFilter
//   (:903-945): all square.grid.2x2, accounts
//   person.crop.circle, music music.note. Dropped kinds:
//   subscriptions/drives/live/manga/novels (film/novel/live).
// - Sections: LibrarySection (:1395-1452): title3 bold +
//   subheadline medium count, headerSpacing, footer footnote
//   secondary h4. Music section (:626-632): title Music,
//   count = LX count in Yingxia; Aloha count = all music
//   rows (LX+ext+servers+folders, stated mapping).
//   Accounts section (:583-596) count = signed-in; Aloha =
//   enabled channels (stated mapping), footer adapted.
// - Rows: LibraryRow (:2009-2043): spacing 14, GlyphTile
//   rowIcon 34 (:1037), title subheadline semibold, value
//   caption secondary, chevron footnote semibold tertiary,
//   padding h16/v12, surface radius cardRadius 22, dimmed
//   0.7. Grid rowColumns adaptive min 300 spacing 12
//   (:1045-1047). Kubai glyphs unavailable: SF Symbol form
//   (music.note red tint for LX as Yingxia extra tint;
//   colors follow Aloha colour theme per Jack).
// - Context menu: extraMenu (:680-699) turn on/off, copy,
//   remove — LX/ext rows.
// - Add: "+" opens AddSourceSheet (origin/main
//   SourcesLibraryView.swift:2319-2558): paste box
//   (padding 14, radius 16, primary 0.05 + 0.08 stroke),
//   found links, Add button, other ways as full-width rows
//   in one card (:2494-2534, 60fd2500). Aloha kinds: LX
//   link, ext link, file (.js/.ext), media server, local
//   folder. LAN/live-plugin/encrypt-script ways dropped
//   (no such Aloha feature; stated gap).
// - Clipboard: a copied source link is added when this page
//   shows (ClipboardSubscriptions :2888-2987, modifier at
//   :214), tried/already-added links left alone, Telegram
//   links never auto-added.

/// The kinds the library's chips choose between (Yingxia
/// `LibraryFilter`, SourcesLibraryView.swift:947-987, in
/// its order). Aloha has the sections for all / drives /
/// accounts / music; Yingxia's subscriptions / live /
/// manga / novels have no Aloha section, so no chip is
/// faked for them.
private enum AlohaSourceFilter: String, CaseIterable, Identifiable {
    case all, drives, accounts, music
    var id: String { rawValue }
    var titleKey: String {
        switch self {
        case .all: "sources.filter.all"
        case .drives: "sources.filter.drives"
        case .accounts: "sources.filter.accounts"
        case .music: "sources.filter.music"
        }
    }
    /// Yingxia `LibraryFilter.symbol` (:962-973).
    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .drives: "externaldrive"
        case .accounts: "person.crop.circle"
        case .music: "music.note"
        }
    }
    /// The chip's Kubai line glyph (Yingxia
    /// `LibraryFilter.line`, :975-986); the `l-` artwork is
    /// copied from Yingxia's Kubai assets.
    var line: String {
        switch self {
        case .all: "l-grid"
        case .drives: "l-cloud"
        case .accounts: "l-user-round"
        case .music: "l-music"
        }
    }
}

struct AlohaSourcesAccountsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    @ObservedObject private var pluginManager = AlohaPluginManager.shared
    @ObservedObject private var aggregateMode = AlohaAggregateMode.shared
    /// Aux-bar pushes (导入歌单 / 安装插件) are plain
    /// value links directly in the ToolbarItem, like the
    /// music page's aux bar — a custom link view inside
    /// the toolbar item stays in the title bar on Duo
    /// instead of joining the aux bar (Jack 2026-12-14
    /// screenshot: the plain-Button “+” moved, the two
    /// links did not). Builders register on appear; the
    /// one `for:` registration lives in `settingsContent`.
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    let ownModel: MusicOwnModel?
    /// Music page's 导入歌单 entry, also in this page's aux
    /// bar (Jack 2026-12-14). Nil only without a music model.
    let viewModel: AlohaViewModel?
    /// Channels section builder lives in SettingsView (toggles
    /// + key fields); passed in so rows push the real page.
    let channelsPage: AnyView
    @State private var query = ""
    @State private var filter: AlohaSourceFilter = .all
    @State private var adding = false

    /// The kinds this library has, in the chips' order
    /// (Yingxia `filters`, SourcesLibraryView.swift:
    /// 306-314): Yingxia appends a kind only while its
    /// section has something in it; Aloha's drives /
    /// accounts / music sections are always on the page
    /// (drive tiles, account cards, music kinds), so all
    /// four kinds always have a chip.
    private var filters: [AlohaSourceFilter] { AlohaSourceFilter.allCases }
    /// Yingxia `shows(_:)` (:67).
    private func shows(_ kind: AlohaSourceFilter) -> Bool {
        filter == .all || filter == kind
    }

    private var languageCode: String { AppLanguage.resolvedLanguage() }
    private var accent: Color { settingsStore.settings.themeAccent }

    private func matches(_ name: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return needle.isEmpty || name.localizedCaseInsensitiveContains(needle)
    }
    /// Spider sources marked music, for the kind row's
    /// value and the section count (Yingxia musicValue
    /// .spiders and the musicSection count,
    /// SourcesLibraryView.swift:911,935-937).
    private var markedSpiderCount: Int {
        MusicSpiderRows(
            sites: subscription.spiderSites,
            origin: subscription.spiderOrigin,
            marks: MusicSpiderMarks.all()).marked.count
    }
    /// 推荐音源 row search match + value, precomputed
    /// outside the grid ViewBuilder: inline in the row
    /// they made the whole musicSection expression a
    /// type-checker timeout candidate (Build #313).
    private var recommendedRowMatches: Bool {
        if matches(L.string("sources.recommended.title")) { return true }
        if matches(L.string("sources.official")) { return true }
        return subscription.displayListing.channels.contains {
            matches($0.displayName(languageCode: languageCode))
        }
    }
    private var recommendedRowValue: String? {
        let channels = subscription.displayListing.channels
        if channels.isEmpty { return nil }
        let onCount = channels.filter { settingsStore.isChannelEnabled($0.id) }.count
        return String(format: L.string("sources.kind.on"), onCount)
    }
    private var musicCount: Int {
        // 推荐音源 counts its channels (Yingxia
        // SourcesLibraryView.swift:911).
        subscription.displayListing.channels.count
            + (lxSources?.sources.count ?? 0) + (extSources?.extensions.count ?? 0)
            + markedSpiderCount
            + (ownModel?.servers.count ?? 0) + (ownModel?.folders.count ?? 0)
    }
    /// 账户 count: installed platform plugin accounts
    /// (账号管理 cards, Jack 2026-12-12).
    private var accountCount: Int {
        // One card per source, 原始 (aloha-channels) group = 1.
        let sources = AlohaPluginManager.shared.cardSources
        let grouped = sources.filter { $0.plugin.id == "aloha-channels" }.count
        return sources.count - grouped + (grouped > 0 ? 1 : 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                hero
                searchField
                // Yingxia `sections` (SourcesLibraryView
                // .swift:168-179): chips while there are
                // more than two kinds, then subscriptions →
                // drives → local files (under drives) →
                // accounts → live → music → manga → novels
                // → manage (under subscriptions). Aloha has
                // drives / local files / accounts / music of
                // those and no subscriptions section, so
                // Manage — Yingxia's subscriptions-kind
                // section — shows only under All.
                if filters.count > 2 { chips }
                if shows(.drives) { AlohaDriveSection(settingsStore: settingsStore, ownModel: ownModel, viewModel: viewModel) }
                if shows(.drives) { localFilesSection }
                if shows(.accounts) { accountsSection }
                if shows(.music) { musicSection }
                if filter == .all { manageSection }
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
            .animation(.smooth(duration: 0.3), value: filter)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            ThemeCanvas(palette: settingsStore.settings.themePalette,
                        dark: colorScheme == .dark).ignoresSafeArea()
            SettingsGlowView(settings: settingsStore.settings)
        }
        .tint(accent)
        .navigationTitle(L.string("settings.sourcesAccounts.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 导入歌单, same aux entry as the music page
            // (square.and.arrow.down, Yingxia MusicView.swift:
            // 202-215; Jack 2026-12-14 also here).
            if viewModel != nil {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AlohaSettingsSubrouteID(id: "import-playlist")) {
                        Label(L.string("music.import.title"), systemImage: "square.and.arrow.down")
                            .labelStyle(.iconOnly)
                            .glassCircleButton()
                    }
                    .accessibilityLabel(L.string("music.import.title"))
                    .accessibilityIdentifier("sources.importPlaylist")
                }
            }
            // Aux navigation bar (辅导航栏, same icon-only
            // glass circle form as the music page aux bar,
            // AlohaHomeView.swift:1935-1998; Jack
            // 2026-12-14: not in the title bar): 安装插件 —
            // platform plugins (.codaplugin), NOT LX音源
            // (Jack 2026-12-12; see AlohaPluginInstall.swift).
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: AlohaSettingsSubrouteID(id: "plugin-install")) {
                    Label(L.string("plugin.install.title"), systemImage: "puzzlepiece.extension")
                        .labelStyle(.iconOnly)
                        .glassCircleButton()
                }
                .accessibilityLabel(L.string("plugin.install.title"))
                .accessibilityIdentifier("sources.plugins")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: {
                    Label(L.string("sources.add"), systemImage: "plus")
                        .labelStyle(.iconOnly)
                        .glassCircleButton()
                }
                .accessibilityLabel(L.string("sources.add"))
                .accessibilityIdentifier("sources.add")
            }
        }
        .task { await subscription.loadPluginChannels() }
        .onAppear {
            AlohaSettingsSubrouteStore.shared.register(id: "import-playlist") { [viewModel] in
                AnyView(Group {
                    if let viewModel {
                        MusicPlaylistImportView(viewModel: viewModel)
                    }
                })
            }
            AlohaSettingsSubrouteStore.shared.register(id: "plugin-install") { [settingsStore] in
                AnyView(AlohaPluginInstallView(settingsStore: settingsStore))
            }
        }
        .sheet(isPresented: $adding) {
            AlohaAddSourceSheet(settingsStore: settingsStore, subscription: subscription,
                                lxSources: lxSources, extSources: extSources, ownModel: ownModel)
        }
        // Yingxia SourcesLibraryView.swift:214
        // `.modifier(ClipboardSubscriptions())`.
        .modifier(AlohaClipboardSources(subscription: subscription,
                                        lxSources: lxSources, extSources: extSources))
    }

    @Environment(\.colorScheme) private var colorScheme

    // LibraryHero plainBody (SourcesLibraryView.swift:1098-1132)
    private var hero: some View {
        HStack(spacing: 0) {
            stat(musicCount + accountCount,
                 L.string("sources.stat.sources"), symbol: "square.grid.2x2", tint: accent)
            Divider().frame(height: 40)
            stat(accountCount, L.string("sources.filter.accounts"),
                 symbol: "person.crop.circle", tint: settingsStore.settings.themeAmber)
            Divider().frame(height: 40)
            stat(musicCount, L.string("sources.filter.music"),
                 symbol: "music.note", tint: accent)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { librarySurface(radius: 28) }
    }

    private func stat(_ value: Int, _ label: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            // Two icon styles (Jack 2026-12-14): Kubai
            // artwork / system symbol via GlyphTile, same
            // mapping as the rows below.
            GlyphTile(symbol: KubaiSymbols.artwork(symbol, tint: tint) ?? symbol,
                      tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(value)").font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit().contentTransition(.numericText())
                    .foregroundStyle(accent)
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    // SourceFilterField (SearchSourcesEditor.swift:339-363)
    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L.string("sources.find"), text: $query)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.string("sources.clear"))
            }
        }
        .font(.callout)
        .foregroundStyle(accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .accessibilityIdentifier("sources.find")
    }

    // filterChips + LibraryChip (SourcesLibraryView.swift:316-341,1414-1432):
    // the chip's icon is Yingxia's Kubai line glyph
    // (`LineIcon`, :1723-1739), tinted by the chip.
    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(filters) { kind in
                    Button {
                        withAnimation(.smooth(duration: 0.3)) { filter = kind }
                    } label: {
                        HStack(spacing: 6) {
                            LineIcon(name: kind.line, size: 16)
                            Text(L.string(kind.titleKey))
                        }
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1).fixedSize()
                            .foregroundStyle(filter == kind ? accent : .secondary)
                            .padding(.horizontal, 14).frame(height: 36)
                            .glassSurface(filter == kind
                                ? .regular.tint(.primary.opacity(0.1)).interactive()
                                : .regular.interactive(), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityAddTraits(filter == kind ? [.isSelected] : [])
                    .accessibilityIdentifier("sources.filter." + kind.rawValue)
                }
            }
            .padding(.vertical, 8)
        }
        .padding(.vertical, -8)
    }

    // LibrarySection (SourcesLibraryView.swift:1395-1452)
    private func section<Content: View>(title: String, count: Int, footer: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(accent)
                if count > 0 {
                    Text("\(count)").font(.subheadline.weight(.medium))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isHeader)
            content()
            if let footer {
                Text(footer).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var rowColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)]
    }

    // LibraryRow (SourcesLibraryView.swift:2053-2085):
    // GlyphTile rowIcon 34, dimmed rows grey the artwork.
    private func row(artwork: String, tint: Color, title: String,
                     value: String? = nil, dimmed: Bool = false) -> some View {
        HStack(spacing: 14) {
            GlyphTile(symbol: artwork, tint: dimmed ? .secondary : tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).lineLimit(1)
                if let value, !value.isEmpty {
                    Text(value).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { librarySurface(radius: 22) }
        .opacity(dimmed ? 0.7 : 1)
        .accessibilityElement(children: .combine)
    }

    // LibrarySurface (SourcesLibraryView.swift:1455-1471)
    private func librarySurface(radius: CGFloat) -> some View {
        Color.clear.contentPanel(cornerRadius: radius)
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            }
    }

    private var accountsSection: some View {
        // Yingxia `accountSection` footer
        // (SourcesLibraryView.swift:618-621), verbatim.
        section(title: L.string("sources.filter.accounts"), count: accountCount,
                footer: L.string("sources.accounts.footer")) {
            VStack(alignment: .leading, spacing: 12) {
                // 账号管理 cards (Coda MusicAccountsSection /
                // SwitcherCard): one per installed+enabled
                // platform plugin. 登录/导出/导入三行组只在
                // 账户卡片页, 来源与账号不显示 (Jack).
                AlohaAccountCardsSection(settingsStore: settingsStore, query: query,
                                         showsActions: false)
            }
        }
    }

    // Yingxia musicSection (SourcesLibraryView.swift:909-925,
    // 1.8.55): one row per kind of music source, opening
    // that kind's own page — the kinds are the single entry
    // point, their contents are not spelled out again here
    // (listing every LX source made the section grow one row
    // per source). Kinds/order/titles/icons/values per
    // MusicSourceKind (MusicOwnSettings.swift:262-335) and
    // musicValue (SourcesLibraryView.swift:926-941), mapped
    // to Aloha: Play Order leads, channels = 推荐音源
    // (always shown like Yingxia's kinds; Jack
    // 2026-12-17: 音乐类里的官方源删除，安装映匣插件后
    // 推荐音源对应上映匣的渠道）, then LX / extensions /
    // Spider Sources / servers / local.
    // Play Order's row draws its Kubai artwork
    // (k-sort-indigo, MusicOwnSettings.swift:291) like
    // Yingxia's kind rows; the system icon style draws
    // the kind's symbol (arrow.up.arrow.down, :326).
    private var musicSection: some View {
        section(title: L.string("sources.filter.music"), count: musicCount) {
            LazyVGrid(columns: rowColumns, alignment: .leading, spacing: 12) {
                if matches(L.string("sources.playOrder.title")) {
                    AlohaPreservedSettingsLink(id: "music-play-order", showsChevron: false) {
                        Form {
                            AlohaPlayOrderSection(
                                settingsStore: settingsStore,
                                subscription: subscription,
                                lxSources: lxSources)
                        }
                        .settingsGlassPage(store: settingsStore)
                        // A reorderable list: in edit mode its
                        // rows show the grab handle (Yingxia
                        // MusicOwnSettings.swift:343-346).
                        .environment(\.editMode, .constant(.active))
                        .navigationTitle(L.string("sources.playOrder.title"))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        // musicValue .order is nil
                        // (SourcesLibraryView.swift:930).
                        row(artwork: "k-sort-indigo", tint: .indigo,
                            title: L.string("sources.playOrder.title"))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.order")
                }
                if recommendedRowMatches {
                    AlohaPreservedSettingsLink(id: "official-channels", showsChevron: false) { channelsPage } label: {
                        // Yingxia channels kind: symbol
                        // antenna.radiowaves.left.and.right,
                        // tint orange (MusicOwnSettings.swift:
                        // 283,294,326), artwork
                        // k-radio-tower-coral with its motion
                        // strip, shipped 2026-12-17. Value:
                        // "%lld on" over the channels not
                        // switched off
                        // (SourcesLibraryView.swift:928-931),
                        // nil while there are none.
                        row(artwork: "k-radio-tower-coral", tint: .orange,
                            title: L.string("sources.recommended.title"),
                            value: recommendedRowValue)
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.channels")
                }
                if let lxSources,
                   matches(L.string("lx.title109"))
                    || lxSources.sources.contains(where: { matches($0.info.name) }) {
                    AlohaPreservedSettingsLink(id: "music-lx", showsChevron: false) {
                        Form {
                            AlohaLXSourcesPageContent(settingsStore: settingsStore,
                                                      subscription: subscription,
                                                      store: lxSources)
                        }
                            .settingsGlassPage(store: settingsStore)
                            .navigationTitle(L.string("lx.title109"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(artwork: "k-music-pink", tint: .pink,
                            title: L.string("lx.title109"),
                            value: lxSources.sources.isEmpty ? nil
                                : String(format: L.string("sources.kind.on"),
                                         lxSources.sources.filter(\.enabled).count))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.lx")
                }
                if let extSources,
                   matches(L.string("ext.title"))
                    || extSources.extensions.contains(where: { matches($0.name) }) {
                    AlohaPreservedSettingsLink(id: "music-extensions", showsChevron: false) {
                        Form { ExtSourcesSection(settingsStore: settingsStore, store: extSources) }
                            .settingsGlassPage(store: settingsStore)
                            .navigationTitle(L.string("ext.title"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(artwork: "k-package-purple",
                            tint: .purple,
                            title: L.string("ext.title"),
                            value: extSources.extensions.isEmpty ? nil
                                : String(format: L.string("sources.kind.on"),
                                         extSources.extensions.filter(\.enabled).count))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.extensions")
                }
                if matches(L.string("sources.spiders.title"))
                    || subscription.spiderSites.contains(where: { matches($0.name) }) {
                    AlohaPreservedSettingsLink(id: "music-spiders", showsChevron: false) {
                        Form {
                            AlohaSpiderSourcesSection(
                                settingsStore: settingsStore,
                                subscription: subscription)
                        }
                        .settingsGlassPage(store: settingsStore)
                        .navigationTitle(L.string("sources.spiders.title"))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        // musicValue .spiders: "%lld on" over
                        // the marked count, nil at zero
                        // (SourcesLibraryView.swift:935-937).
                        row(artwork: "k-playlist-indigo", tint: .indigo,
                            title: L.string("sources.spiders.title"),
                            value: markedSpiderCount == 0 ? nil
                                : String(format: L.string("sources.kind.on"),
                                         markedSpiderCount))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.spiders")
                }
                if let ownModel,
                   matches(L.string("own.serversTitle"))
                    || ownModel.servers.contains(where: { matches($0.displayName) }) {
                    AlohaPreservedSettingsLink(id: "music-servers", showsChevron: false) {
                        Form { MusicServersSection(own: ownModel, settingsStore: settingsStore) }
                            .settingsGlassPage(store: settingsStore)
                            .navigationTitle(L.string("own.serversTitle"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(artwork: "k-server-teal", tint: .teal,
                            title: L.string("own.serversTitle"),
                            value: ownModel.servers.isEmpty ? nil
                                : String(format: L.string("sources.kind.servers"),
                                         ownModel.servers.count))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.servers")
                }
                if let ownModel,
                   matches(L.string("music.platform.local"))
                    || ownModel.folders.contains(where: { matches($0.name) }) {
                    AlohaPreservedSettingsLink(id: "music-local", showsChevron: false) {
                        Form { MusicLocalFoldersSection(own: ownModel, settingsStore: settingsStore) }
                            .settingsGlassPage(store: settingsStore)
                            .navigationTitle(L.string("music.platform.local"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(artwork: "k-folder-blue",
                            tint: .blue,
                            title: L.string("music.platform.local"),
                            value: ownModel.localSongs > 0
                                ? String(format: L.string("home.tracksCount"),
                                         ownModel.localSongs)
                                : nil)
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.music.local")
                }
            }
        }
    }

    /// Local Files (Yingxia `localSection`,
    /// SourcesLibraryView.swift:548-586): before Accounts in
    /// Yingxia's section order (:169-179). No count, as
    /// Yingxia's section has none. Search matches the
    /// section and tile titles and folder names, the same
    /// `matches()` the other sections use.
    @ViewBuilder private var localFilesSection: some View {
        if matches(L.string("sources.local.title"))
            || matches(L.string("sources.local.onThisDevice"))
            || matches(L.string("sources.local.addFolder"))
            || matches(L.string("sources.local.playFile"))
            || matches(L.string("sources.local.fromPhotos"))
            || (ownModel?.folders.contains(where: { matches($0.name) }) ?? false) {
            section(title: L.string("sources.local.title"), count: 0) {
                AlohaLocalFilesTiles(settingsStore: settingsStore,
                                     ownModel: ownModel,
                                     viewModel: viewModel,
                                     query: query)
            }
        }
    }

    /// Manage (Yingxia `manageSection`,
    /// SourcesLibraryView.swift:734-841): last, after Music
    /// in Yingxia's section order (:169-179). No count, as
    /// Yingxia's section has none.
    /// Whether any Manage row both exists and matches the
    /// search (the rows' own conditions, in
    /// `AlohaManageRows`), so the section never heads an
    /// empty grid.
    private var manageVisible: Bool {
        // Yingxia's row conditions (manageSection,
        // SourcesLibraryView.swift:736-841) mapped to
        // Aloha's source kinds, broadened where Aloha's
        // kinds split one Yingxia condition: a row shows
        // when Aloha has anything it acts on. Arrange
        // (:766-771, subscriptions > 1) counts every
        // subscription-like source; DoH (:780-786,
        // providers non-empty) always shows, Aloha's
        // provider list being built in (see
        // `AlohaEncryptedDNS`).
        let channels = subscription.displayListing.channels.count
        let lx = lxSources?.sources.count ?? 0
        let ext = extSources?.extensions.count ?? 0
        let plugins = pluginManager.enabledSources.count
            + pluginManager.foreignStreamSources.count
        let hideShow = channels + subscription.spiderSites.count + lx + ext + plugins
        let removable = lx + ext + markedSpiderCount
        let arrange = lx + markedSpiderCount + plugins
        let title = matches(L.string("sources.manage.title"))
        return (hideShow > 0 && (title || matches(L.string("sources.manage.hideShow"))))
            || ((markedSpiderCount + lx + ext + channels) > 0
                && (title || matches(L.string("sources.manage.check"))))
            || (channels + lx + markedSpiderCount + plugins > 1
                && (title || matches(L.string("sources.manage.customOrder"))))
            || (arrange > 1
                && (title || matches(L.string("sources.manage.arrange"))))
            || (!subscription.spiderSites.isEmpty
                && (title || matches(L.string("sources.manage.variables"))))
            || title || matches(L.string("sources.manage.doh"))
            || title || matches(L.string("sources.manage.autoUpdate"))
            || (removable > 1 && (title || matches(L.string("sources.manage.removeBatch"))))
            || (hideShow > 1 && (title || matches(L.string("sources.manage.turnBatch"))))
    }

    @ViewBuilder private var manageSection: some View {
        if manageVisible {
            section(title: L.string("sources.manage.title"), count: 0) {
                AlohaManageRows(settingsStore: settingsStore,
                                subscription: subscription,
                                lxSources: lxSources,
                                extSources: extSources,
                                query: query)
            }
        }
    }
}

// MARK: - Local Files + Manage (Yingxia SourcesLibraryView)

/// One tile of Local Files (Yingxia `ConnectTile`,
/// SourcesLibraryView.swift:1999-2051, iPhone form): icon,
/// name over a status line, padding 16×0.8 / 16×0.7
/// (`LibraryMetrics.padding` 16, :1083), surface radius 22
/// (`cardRadius`, :1083). Aloha's surface is the library
/// rows' `contentPanel` + white stroke, as `row` above.
private struct AlohaConnectTile: View {
    let artwork: String
    let tint: Color
    let title: String
    var status: String = ""

    var body: some View {
        HStack(spacing: 10) {
            GlyphTile(symbol: artwork, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !status.isEmpty {
                    Text(status).font(.caption)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12.8).padding(.vertical, 11.2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Color.clear.contentPanel(cornerRadius: 22)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A Manage row (Yingxia `LibraryRow`,
/// SourcesLibraryView.swift:2053-2085): the same shape as
/// the music kind rows above, with the choice chevrons
/// (`choice`, :2060) for the auto-update menu row.
private struct AlohaManageRowLabel: View {
    let artwork: String
    let tint: Color
    let title: String
    var value: String? = nil
    var choice = false

    var body: some View {
        HStack(spacing: 14) {
            GlyphTile(symbol: artwork, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).lineLimit(1)
                if let value, !value.isEmpty {
                    Text(value).font(.caption)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: choice ? "chevron.up.chevron.down" : "chevron.right")
                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Color.clear.contentPanel(cornerRadius: 22)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Local Files tiles (Yingxia `localSection`,
/// SourcesLibraryView.swift:548-586): the added folders,
/// Add Folder, Play a File, From Photos, in a tile grid
/// (`tileColumns`: adaptive minimum 160, spacing 12,
/// `LibraryMetrics` :1083-1091), footer under the grid.
/// Music mapping: a folder tile opens the same local page
/// the music kind row opens (`MusicLocalView`, all
/// folders); Add Folder imports through
/// `MusicOwnModel.addFolder` (bookmark persisted by
/// `MusicLocalLibrary.add`, then scanned); Play a File and
/// From Photos play through `PlayerViewModel.playLocalFile`.
/// Yingxia's own-folder tile (bookmark nil, "On This
/// Device" over "On My iPhone/iPad", :553-556,
/// `place(of:)` :596-605) tiles first, before the added
/// folders and Add Folder, with no Remove in its long
/// press (:557-561). Aloha mapping: the IPA's Documents
/// folder, made Files-visible by `UIFileSharingEnabled`
/// + `LSSupportsOpeningDocumentsInPlace` in
/// App/Info.plist; its page scans Documents for audio
/// and plays files where they are
/// (`AlohaOwnFolderPage`). The plugin form has no
/// Documents of its own, so the tile still shows and
/// its page says so instead of scanning the host's
/// Documents. The scan is the page's own:
/// `MusicLocalLibrary` has no documents row to reuse
/// (its header states the plugin gap) and that file is
/// outside this change, so own-folder songs do not
/// merge into the local index (`MusicLocalView`).
private struct AlohaLocalFilesTiles: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let ownModel: MusicOwnModel?
    let viewModel: AlohaViewModel?
    let query: String

    @State private var picks = false
    @State private var picksFolder = true
    @State private var removingFolder: MusicLocalFolder?
    @State private var localError: String?
    @State private var photosItem: PhotosPickerItem?
    @State private var copyingPhotos = false

    private func matches(_ name: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return needle.isEmpty || name.localizedCaseInsensitiveContains(needle)
    }

    private var folders: [MusicLocalFolder] {
        (ownModel?.folders ?? []).filter {
            matches($0.name) || matches(L.string("sources.local.title"))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)],
                      alignment: .leading, spacing: 12) {
                if matches(L.string("sources.local.onThisDevice"))
                    || matches(L.string("sources.local.title")) {
                    AlohaPreservedSettingsLink(id: "sources-local-own",
                                               showsChevron: false) {
                        AlohaOwnFolderPage(settingsStore: settingsStore,
                                           viewModel: viewModel)
                    } label: {
                        AlohaConnectTile(
                            artwork: "k-smartphone-blue", tint: .blue,
                            title: L.string("sources.local.onThisDevice"),
                            status: Self.device)
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.local.own")
                }
                ForEach(folders) { folder in
                    AlohaPreservedSettingsLink(id: "sources-local-" + folder.id,
                                               showsChevron: false) {
                        localPage
                    } label: {
                        AlohaConnectTile(artwork: "k-folder-blue", tint: .blue,
                                         title: folder.name,
                                         status: place(of: folder))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .contextMenu {
                        Button(L.string("sources.local.removeFolder"),
                               systemImage: "trash", role: .destructive) {
                            removingFolder = folder
                        }
                    }
                    .accessibilityIdentifier("sources.local." + folder.name)
                }
                if matches(L.string("sources.local.addFolder"))
                    || matches(L.string("sources.local.title")) {
                    Button { picksFolder = true; picks = true } label: {
                        AlohaConnectTile(artwork: "k-plus-square-gray", tint: .primary,
                                         title: L.string("sources.local.addFolder"))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.addFolder")
                }
                if matches(L.string("sources.local.playFile"))
                    || matches(L.string("sources.local.title")) {
                    Button { picksFolder = false; picks = true } label: {
                        AlohaConnectTile(artwork: "k-play-cyan", tint: .cyan,
                                         title: L.string("sources.local.playFile"))
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("sources.playFile")
                }
                if matches(L.string("sources.local.fromPhotos"))
                    || matches(L.string("sources.local.title")) {
                    PhotosPicker(selection: $photosItem, matching: .videos,
                                 preferredItemEncoding: .current) {
                        AlohaConnectTile(
                            artwork: "k-image-blue", tint: .blue,
                            title: L.string("sources.local.fromPhotos"),
                            status: copyingPhotos ? L.string("sources.local.copying") : "")
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .disabled(copyingPhotos)
                    .accessibilityIdentifier("sources.playPhotos")
                }
            }
            // Yingxia footer: the error when there is one,
            // else `localFooter` verbatim (:548, :584-586),
            // its %@ the app's folder as Files names it
            // (`appFolder`, :611-615), the path the
            // own-folder tile above opens in the IPA;
            // the wording is Yingxia's, not rewritten.
            Text(localError ?? String(format: L.string("sources.local.footer"), Self.appFolder))
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        // Yingxia's picker and removal dialog
        // (SourcesLibraryView.swift:245-269): one importer
        // for folder or file, removal keeps the files.
        .fileImporter(isPresented: $picks,
                      allowedContentTypes: picksFolder ? [.folder] : Self.audioTypes) { result in
            switch result {
            case .success(let url) where picksFolder:
                do {
                    try ownModel?.addFolder(url)
                    localError = nil
                } catch {
                    localError = error.localizedDescription
                }
            case .success(let url):
                playPickedFile(url)
            case .failure(let failure):
                localError = failure.localizedDescription
            }
        }
        .confirmationDialog(
            String(format: L.string("sources.local.removeConfirm"),
                   removingFolder?.name ?? ""),
            isPresented: Binding(get: { removingFolder != nil },
                                 set: { if !$0 { removingFolder = nil } }),
            titleVisibility: .visible, presenting: removingFolder) { folder in
            Button(L.string("sources.local.removeFolder"), role: .destructive) {
                ownModel?.removeFolder(folder.id)
                localError = nil
            }
            Button(L.string("sources.cancel"), role: .cancel) {}
        } message: { _ in
            Text(L.string("sources.local.removeMessage"))
        }
        .onChange(of: photosItem) { _, picked in
            guard let picked else { return }
            photosItem = nil
            copyingPhotos = true
            Task {
                defer { copyingPhotos = false }
                do {
                    guard let video = try await picked.loadTransferable(
                        type: AlohaPickedPhotosVideo.self) else {
                        throw CocoaError(.fileReadNoSuchFile)
                    }
                    localError = nil
                    playFile(at: video.url)
                } catch {
                    localError = String(
                        format: L.string("sources.local.photosFailed"),
                        error.localizedDescription)
                }
            }
        }
    }

    /// The local page a folder tile opens: the same page
    /// for every folder (Aloha's local library is one
    /// index), or the folders form without a view model.
    @ViewBuilder private var localPage: some View {
        if let viewModel {
            MusicLocalView(viewModel: viewModel)
        } else if let ownModel {
            Form { MusicLocalFoldersSection(own: ownModel, settingsStore: settingsStore) }
                .settingsGlassPage(store: settingsStore)
                .navigationTitle(L.string("music.platform.local"))
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// The app's folder as Files names it: On My iPhone
    /// › Aloha (Yingxia `appFolder` / `device`,
    /// SourcesLibraryView.swift:611-619).
    private static var appFolder: String {
        let app = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Aloha"
        return device + " › " + app
    }
    private static var device: String {
        UIDevice.current.userInterfaceIdiom == .pad
            ? L.string("sources.local.onMyIPad") : L.string("sources.local.onMyIPhone")
    }

    /// Under a folder's name (Yingxia `place(of:)`,
    /// SourcesLibraryView.swift:596-605): iCloud Drive
    /// keeps its name; a music folder also says how many
    /// songs its last scan found.
    private func place(of folder: MusicLocalFolder) -> String {
        let songs = String(format: L.string("home.tracksCount"), folder.songs)
        return folder.path.contains("/Mobile Documents/")
            ? L.string("sources.local.icloud") + " · " + songs : songs
    }

    /// The audio types Play a File offers: the formats the
    /// local index scans (`MusicLocalLibrary.audioExtensions`).
    private static var audioTypes: [UTType] {
        var types: [UTType] = [.audio]
        for ext in MusicLocalLibrary.audioExtensions.sorted() {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    /// Play a File (Yingxia `store.playLocalFile(url)`,
    /// SourcesLibraryView.swift:265): the picker's
    /// security-scoped access is kept while it plays, the
    /// file is read where it is, nothing is copied.
    private func playPickedFile(_ url: URL) {
        AlohaPickedFileAccess.keep(url)
        playFile(at: url)
    }

    private func playFile(at url: URL) {
        guard let player = viewModel?.player else {
            localError = L.string("sources.local.noPlayer")
            return
        }
        Task {
            let duration = try? await AVURLAsset(url: url).load(.duration)
            let seconds = duration?.seconds
            let name = (url.lastPathComponent as NSString).deletingPathExtension
            let parts = name.components(separatedBy: " - ")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let track = PlaylistTrack(
                videoId: "picked-file:" + UUID().uuidString,
                title: parts.count == 2 ? parts[1] : name,
                artist: parts.count == 2 ? parts[0] : nil,
                durationSeconds: (seconds?.isFinite == true && (seconds ?? 0) > 0)
                    ? seconds : nil)
            localError = nil
            player.playLocalFile(url: url, track: track)
        }
    }
}


/// The own-folder page behind the "On This Device" tile
/// (Yingxia's bookmark-nil folder, SourcesLibraryView.swift:
/// 553-561): in the IPA it lists the audio in the app's
/// Documents folder — the folder Files shows as On My
/// iPhone/iPad › Aloha — and a tap plays the file where
/// it is (`PlayerViewModel.playLocalFile`, as Play a File
/// does). In the plugin form there is no own Documents,
/// so the page is the empty state saying so; the host's
/// Documents is never scanned.
private struct AlohaOwnFolderPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let viewModel: AlohaViewModel?

    @State private var files: [URL]?
    @State private var failure: String?

    /// The IPA (and a LiveContainer guest of it) owns its
    /// Documents: its bundle id, or the file-sharing keys
    /// App/Info.plist now carries. The Gnoix plugin runs
    /// in the host's bundle, which is neither.
    private static var hasOwnDocuments: Bool {
        Bundle.main.bundleIdentifier == "com.aloha.music"
            || Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool == true
    }

    private static var documents: URL? {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask).first
    }

    private static var appFolder: String {
        let app = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Aloha"
        let device = UIDevice.current.userInterfaceIdiom == .pad
            ? L.string("sources.local.onMyIPad") : L.string("sources.local.onMyIPhone")
        return device + " › " + app
    }

    var body: some View {
        Form {
            if !Self.hasOwnDocuments {
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-smartphone-blue", tint: .blue,
                        title: L.string("sources.local.onThisDevice"),
                        message: L.string("sources.local.ownPluginNote"))
                }
                .settingsGlassRows(store: settingsStore)
            } else if let files, files.isEmpty {
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-smartphone-blue", tint: .blue,
                        title: L.string("sources.local.ownEmptyTitle"),
                        message: String(format: L.string("sources.local.ownEmptyNote"),
                                        Self.appFolder))
                }
                .settingsGlassRows(store: settingsStore)
            } else {
                Section {
                    ForEach(files ?? [], id: \.path) { url in
                        Button { play(url) } label: {
                            HStack(spacing: 10) {
                                GlyphTile(symbol: "k-play-cyan", tint: .cyan, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((url.lastPathComponent as NSString)
                                            .deletingPathExtension)
                                        .foregroundStyle(.primary).lineLimit(1)
                                    Text(relativePath(url))
                                        .font(.caption)
                                        .foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("sources.local.own." + url.lastPathComponent)
                    }
                    if files == nil {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(L.string("own.indexing").replacingOccurrences(
                                of: "%lld", with: "0"))
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(String(format: L.string("home.tracksCount"),
                                files?.count ?? 0))
                } footer: {
                    Text(failure ?? String(
                        format: L.string("sources.local.footer"),
                        Self.appFolder))
                }
                .settingsGlassRows(store: settingsStore)
                Section {
                    Button(L.string("own.rescan")) { Task { await scan() } }
                        .accessibilityIdentifier("sources.local.own.rescan")
                }
                .settingsGlassRows(store: settingsStore)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(L.string("sources.local.onThisDevice"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if Self.hasOwnDocuments { await scan() } }
    }

    private func relativePath(_ url: URL) -> String {
        guard let root = Self.documents else { return url.lastPathComponent }
        let path = url.path
        return path.hasPrefix(root.path + "/")
            ? String(path.dropFirst(root.path.count + 1))
            : url.lastPathComponent
    }

    /// Every audio file under Documents, Finder order —
    /// the formats the local index scans
    /// (`MusicLocalLibrary.audioExtensions`).
    private func scan() async {
        guard let root = Self.documents else { files = []; return }
        let found = await Task.detached(priority: .utility) { () -> [URL] in
            var result: [URL] = []
            let walker = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = walker?.nextObject() as? URL {
                guard MusicLocalLibrary.audioExtensions
                        .contains(url.pathExtension.lowercased()),
                      (try? url.resourceValues(forKeys: [.isRegularFileKey]))?
                        .isRegularFile == true
                else { continue }
                result.append(url)
            }
            return result.sorted {
                $0.lastPathComponent.localizedStandardCompare(
                    $1.lastPathComponent) == .orderedAscending
            }
        }.value
        files = found
    }

    private func play(_ url: URL) {
        guard let player = viewModel?.player else {
            failure = L.string("sources.local.noPlayer")
            return
        }
        Task {
            let duration = try? await AVURLAsset(url: url).load(.duration)
            let seconds = duration?.seconds
            let name = (url.lastPathComponent as NSString).deletingPathExtension
            let parts = name.components(separatedBy: " - ")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let track = PlaylistTrack(
                videoId: "own-folder:" + url.path,
                title: parts.count == 2 ? parts[1] : name,
                artist: parts.count == 2 ? parts[0] : nil,
                durationSeconds: (seconds?.isFinite == true && (seconds ?? 0) > 0)
                    ? seconds : nil)
            failure = nil
            player.playLocalFile(url: url, track: track)
        }
    }
}

/// The picked file's security-scoped access, kept for the
/// player and released when the next file is picked.
@MainActor private enum AlohaPickedFileAccess {
    private static var kept: (url: URL, scoped: Bool)?

    static func keep(_ url: URL) {
        if let kept, kept.scoped {
            kept.url.stopAccessingSecurityScopedResource()
        }
        kept = (url, url.startAccessingSecurityScopedResource())
    }
}

/// A video picked in Photos (Yingxia `PickedVideo`,
/// PhotosVideo.swift:9-28): Photos hands over a copy that
/// is gone once the pick is read, so it is kept in a
/// temporary folder and its audio plays from there. Only
/// the latest pick is kept.
private struct AlohaPickedPhotosVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            AlohaPickedPhotosVideo(url: try keep(received.file))
        }
    }

    static func keep(_ file: URL) throws -> URL {
        let folder = URL.temporaryDirectory
            .appending(path: "PhotosVideos", directoryHint: .isDirectory)
        let manager = FileManager.default
        try? manager.removeItem(at: folder)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: file.lastPathComponent)
        do { try manager.moveItem(at: file, to: copy) }
        catch { try manager.copyItem(at: file, to: copy) }
        return copy
    }
}


/// Manage rows (Yingxia `manageSection`,
/// SourcesLibraryView.swift:736-841), in Yingxia's row
/// order, each row only when Aloha has the thing it acts
/// on, as Yingxia's rows are conditional: Hide or Show
/// Sources (:742-750), Check Sources (:751-755), Custom
/// Search Order (:756-764), Arrange Subscriptions
/// (:766-771), Source Variables (:772-779), DNS over
/// HTTPS (:780-786), Auto Update (:787-809), Remove
/// several at once (:810-822), Turn several on or off
/// (:824-838). Aloha mappings, stated where each lands:
/// its sources are recommended channels, spider sources,
/// LX sources, extensions and plugin sources, so a
/// condition counts those kinds; Arrange orders the
/// play-order sources (the priority Aloha actually
/// resolves by); DoH's providers are built in, not a
/// subscription's list. Row grid: `rowColumns` adaptive
/// minimum 300, spacing 12 (`LibraryMetrics` :1083-1092).
private struct AlohaManageRows: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    @ObservedObject private var pluginManager = AlohaPluginManager.shared
    @ObservedObject private var doh = AlohaEncryptedDNS.shared
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    let query: String

    @AppStorage(AlohaSourceAutoUpdate.intervalKey)
    private var autoUpdateInterval = AlohaSourceAutoUpdate.current().rawValue
    @AppStorage(AlohaCheckSourcesPage.summaryKey) private var checkSummary = ""
    @State private var marksRevision = 0
    @State private var orderRevision = 0

    private func matches(_ name: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return needle.isEmpty || name.localizedCaseInsensitiveContains(needle)
            || matchesTitle
    }
    private var matchesTitle: Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return !needle.isEmpty
            && L.string("sources.manage.title").localizedCaseInsensitiveContains(needle)
    }

    private var channels: [CloudChannel] { subscription.displayListing.channels }
    private var spiderRows: MusicSpiderRows {
        _ = marksRevision
        return MusicSpiderRows(sites: subscription.spiderSites,
                               origin: subscription.spiderOrigin,
                               marks: MusicSpiderMarks.all())
    }
    private var pluginCount: Int {
        pluginManager.enabledSources.count
            + pluginManager.foreignStreamSources.count
    }
    private var hiddenCount: Int {
        let marks = MusicSpiderMarks.all()
        let hiddenSpiders: Int
        if let origin = subscription.spiderOrigin {
            hiddenSpiders = subscription.spiderSites.filter {
                marks[$0.markID(origin: origin)] == .video
            }.count
        } else {
            hiddenSpiders = 0
        }
        return channels.filter { !settingsStore.isChannelEnabled($0.id) }.count
            + hiddenSpiders
            + (lxSources?.sources.filter { !$0.enabled }.count ?? 0)
            + (extSources?.extensions.filter { !$0.enabled }.count ?? 0)
    }
    private var hideShowCount: Int {
        channels.count + subscription.spiderSites.count
            + (lxSources?.sources.count ?? 0)
            + (extSources?.extensions.count ?? 0)
            + pluginCount
    }
    private var removableCount: Int {
        (lxSources?.sources.count ?? 0)
            + (extSources?.extensions.count ?? 0)
            + spiderRows.marked.count
    }
    /// Subscription-like sources for Arrange (Yingxia
    /// subscriptions > 1, :766): LX sources, marked
    /// spider sources and plugin sources are the entries
    /// its page orders.
    private var arrangeCount: Int {
        (lxSources?.sources.count ?? 0) + spiderRows.marked.count + pluginCount
    }
    private var checkableCount: Int {
        spiderRows.marked.count + channels.count
            + (lxSources?.sources.count ?? 0)
            + (extSources?.extensions.count ?? 0)
    }
    private var customOrderOn: Bool {
        _ = orderRevision
        return AlohaCustomSearchOrder.isOn
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)],
                  alignment: .leading, spacing: 12) {
            if hideShowCount > 0, matches(L.string("sources.manage.hideShow")) {
                AlohaPreservedSettingsLink(id: "sources-hide-show", showsChevron: false) {
                    AlohaHideShowSourcesPage(settingsStore: settingsStore,
                                             subscription: subscription,
                                             lxSources: lxSources,
                                             extSources: extSources)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-eye-off-teal", tint: .teal,
                        title: L.string("sources.manage.hideShow"),
                        value: hiddenCount > 0
                            ? String(format: L.string("sources.manage.hiddenCount"), hiddenCount)
                            : L.string("sources.manage.allShown"))
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.hiddenSources")
            }
            if checkableCount > 0, matches(L.string("sources.manage.check")) {
                AlohaPreservedSettingsLink(id: "sources-check", showsChevron: false) {
                    AlohaCheckSourcesPage(settingsStore: settingsStore,
                                          subscription: subscription,
                                          lxSources: lxSources,
                                          extSources: extSources)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-circle-check-green", tint: .green,
                        title: L.string("sources.manage.check"),
                        value: checkSummary.isEmpty
                            ? L.string("sources.manage.checkHint") : checkSummary)
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.check")
            }
            if channels.count + (lxSources?.sources.count ?? 0)
                + spiderRows.marked.count + pluginCount > 1,
               matches(L.string("sources.manage.customOrder")) {
                AlohaPreservedSettingsLink(id: "sources-manage-order", showsChevron: false) {
                    AlohaCustomSearchOrderPage(settingsStore: settingsStore,
                                               subscription: subscription,
                                               lxSources: lxSources)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-sort-indigo", tint: .indigo,
                        title: L.string("sources.manage.customOrder"),
                        value: L.string(customOrderOn
                            ? "sources.manage.onPlain" : "sources.manage.off"))
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.order")
            }
            if arrangeCount > 1, matches(L.string("sources.manage.arrange")) {
                AlohaPreservedSettingsLink(id: "sources-arrange", showsChevron: false) {
                    AlohaArrangeSubscriptionsPage(settingsStore: settingsStore,
                                                  subscription: subscription,
                                                  lxSources: lxSources)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-list-blue", tint: .blue,
                        title: L.string("sources.manage.arrange"),
                        value: L.string("sources.manage.arrangeValue"))
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.arrangeSubscriptions")
            }
            if !subscription.spiderSites.isEmpty,
               matches(L.string("sources.manage.variables")) {
                AlohaPreservedSettingsLink(id: "sources-variables", showsChevron: false) {
                    AlohaSourceVariablesPage(settingsStore: settingsStore,
                                             subscription: subscription)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-key-round-orange", tint: .orange,
                        title: L.string("sources.manage.variables"),
                        value: L.string("sources.manage.variablesValue"))
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.variables")
            }
            if matches(L.string("sources.manage.doh")) {
                AlohaPreservedSettingsLink(id: "sources-doh", showsChevron: false) {
                    AlohaEncryptedDNSPage(settingsStore: settingsStore)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-globe-mint", tint: .mint,
                        title: L.string("sources.manage.doh"),
                        value: doh.summary)
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.doh")
            }
            if matches(L.string("sources.manage.autoUpdate")) {
                // Yingxia's menu-picker row (:787-809) over
                // `SubscriptionAutoUpdate`'s whole tier list
                // (TVCore/SubscriptionAutoUpdate.swift:6-27).
                let mode = AlohaSourceAutoUpdate(rawValue: autoUpdateInterval) ?? .off
                Menu {
                    Picker(L.string("sources.manage.autoUpdate"),
                           selection: $autoUpdateInterval) {
                        ForEach(AlohaSourceAutoUpdate.allCases) {
                            Text($0.title).tag($0.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-rotate-cw-green", tint: .green,
                        title: L.string("sources.manage.autoUpdate"),
                        value: mode.title,
                        choice: true)
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("settings.autoUpdateSubscriptions")
                .accessibilityValue(mode.title)
                .onChange(of: autoUpdateInterval) { _, _ in
                    AlohaSourceAutoUpdate.noteChoiceChanged()
                }
            }
            if removableCount > 1, matches(L.string("sources.manage.removeBatch")) {
                AlohaPreservedSettingsLink(id: "sources-remove-batch", showsChevron: false) {
                    AlohaBatchSourcesPage(settingsStore: settingsStore,
                                          subscription: subscription,
                                          lxSources: lxSources,
                                          extSources: extSources,
                                          mode: .remove)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-trash-red", tint: .red,
                        title: L.string("sources.manage.removeBatch"),
                        value: L.string("sources.manage.removeBatchValue"))
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.removeSubscriptions")
            }
            if hideShowCount > 1, matches(L.string("sources.manage.turnBatch")) {
                AlohaPreservedSettingsLink(id: "sources-turn-batch", showsChevron: false) {
                    AlohaBatchSourcesPage(settingsStore: settingsStore,
                                          subscription: subscription,
                                          lxSources: lxSources,
                                          extSources: extSources,
                                          mode: .turn)
                } label: {
                    AlohaManageRowLabel(
                        artwork: "k-toggle-green", tint: .green,
                        title: L.string("sources.manage.turnBatch"),
                        value: L.string("sources.manage.turnBatchValue"))
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.turnSubscriptions")
            }
        }
        .onAppear { marksRevision += 1; orderRevision += 1 }
    }
}

/// Auto Update Subscriptions (Yingxia
/// `SubscriptionAutoUpdate`,
/// TVCore/SubscriptionAutoUpdate.swift:6-64, row
/// SourcesLibraryView.swift:787-809): the same tiers and
/// raw values — Off 0, On Launch -1, Every Day 1, Every
/// 3 Days 3, Every 7 Days 7 — and the same due rule
/// (calendar days since the last run, :41-52). Aloha
/// mapping: the launch checks it gates are the two it
/// already runs — LX sources
/// (`LXSourceLibraryStore.startupUpdateCheck`) and plugin
/// indexes (`AlohaPluginManager.bootstrap`) — which ask
/// `isOn` once each at startup, outside this file. So
/// `isOn` is the due answer for this launch: the first
/// read decides by the tier and the last run's date,
/// stamps the run when due, and the launch's later reads
/// get the same answer. The old on/off switch migrates
/// as Yingxia's did (:29-38): On is On Launch, and the
/// pre-switch default (on) stays On Launch.
enum AlohaSourceAutoUpdate: Int, CaseIterable, Identifiable {
    case off = 0
    case onLaunch = -1
    case daily = 1
    case everyThreeDays = 3
    case everySevenDays = 7

    var id: Int { rawValue }

    /// The old switch's key, kept for migration and for
    /// readers of the pre-tier value.
    static let key = "aloha.sources.autoUpdate"
    static let intervalKey = "aloha.sources.autoUpdateInterval"
    private static let lastRunKey = "aloha.sources.autoUpdateLastRun"

    var title: String {
        switch self {
        case .off: L.string("sources.manage.off")
        case .onLaunch: L.string("sources.manage.on")
        case .daily: L.string("sources.manage.everyDay")
        case .everyThreeDays: L.string("sources.manage.every3Days")
        case .everySevenDays: L.string("sources.manage.every7Days")
        }
    }

    static func current(_ defaults: UserDefaults = .standard) -> AlohaSourceAutoUpdate {
        if let raw = defaults.object(forKey: intervalKey) as? Int {
            return AlohaSourceAutoUpdate(rawValue: raw) ?? .off
        }
        if let old = defaults.object(forKey: key) as? Bool {
            return old ? .onLaunch : .off
        }
        return .onLaunch
    }

    /// Whether a check last run at `lastRun` is due now
    /// (Yingxia `isDue`, :41-52): On Launch always, Off
    /// never, by days on calendar days; never run is due.
    func isDue(lastRun: Date?, now: Date = Date(),
               calendar: Calendar = .current) -> Bool {
        switch self {
        case .off: return false
        case .onLaunch: return true
        case .daily, .everyThreeDays, .everySevenDays:
            guard let lastRun else { return true }
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: lastRun),
                to: calendar.startOfDay(for: now)).day ?? 0
            return days >= rawValue
        }
    }

    /// This launch's due answer, decided on first read.
    /// Nonisolated (the launch checks ask from their own
    /// contexts), guarded by its lock.
    private static let launchLock = NSLock()
    nonisolated(unsafe) private static var launchAnswer: Bool?

    static var isOn: Bool {
        launchLock.lock()
        defer { launchLock.unlock() }
        if let launchAnswer { return launchAnswer }
        let defaults = UserDefaults.standard
        let mode = current(defaults)
        let lastRun = defaults.object(forKey: lastRunKey) as? Date
        let due = mode.isDue(lastRun: lastRun)
        if due { defaults.set(Date(), forKey: lastRunKey) }
        launchAnswer = due
        return due
    }

    /// The tier changed in Manage: the next launch
    /// re-decides, and the old switch follows for any
    /// pre-tier reader.
    static func noteChoiceChanged() {
        launchLock.lock()
        launchAnswer = nil
        launchLock.unlock()
        UserDefaults.standard.set(current() != .off, forKey: key)
    }
}

/// Custom Search Order's on/off (Yingxia
/// `SourceOrderEditor`'s toggle, SitesView.swift:
/// 1654-1666, row value SourcesLibraryView.swift:761):
/// Aloha's order is the play order (`MusicPlayOrder`),
/// which the resolver reads as saved-or-recommended, so
/// Off stashes the saved order and clears it — playback
/// really returns to the recommended order — and On
/// restores the stash. Nothing stashed and nothing
/// saved is Off, the recommended order.
enum AlohaCustomSearchOrder {
    private static let stashKey = "aloha.sources.customOrderStash"

    static var isOn: Bool { MusicPlayOrder.isCustom() }

    static func setOn(_ on: Bool) {
        let defaults = UserDefaults.standard
        if on {
            if let stash = defaults.stringArray(forKey: stashKey),
               !stash.isEmpty {
                MusicPlayOrder.save(stash)
            }
        } else if MusicPlayOrder.isCustom() {
            defaults.set(MusicPlayOrder.saved(), forKey: stashKey)
            MusicPlayOrder.reset()
        }
    }
}

/// Custom Search Order (Yingxia `SourceOrderEditor`,
/// SitesView.swift:1584-1760, iPhone form): the toggle
/// with its off-note (:1655-1665), then the drag list
/// while on. Aloha's list is the play-order section —
/// the sources asked first for another song's audio are
/// the search priority Aloha has (`MusicPlayOrder`,
/// resolved through `arrangedOrder` at the resolver
/// seam) — under the same toggle.
private struct AlohaCustomSearchOrderPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    @State private var on = AlohaCustomSearchOrder.isOn

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { on },
                    set: { value in
                        withAnimation(.smooth) {
                            AlohaCustomSearchOrder.setOn(value)
                            on = AlohaCustomSearchOrder.isOn
                        }
                    })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L.string("sources.manage.customOrder"))
                        if !on {
                            Text(L.string("sources.manage.customOrderOffNote"))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("sources.order.toggle")
            }
            .settingsGlassRows(store: settingsStore)
            if on {
                AlohaPlayOrderSection(settingsStore: settingsStore,
                                      subscription: subscription,
                                      lxSources: lxSources)
                    .id("custom-order-on")
            }
        }
        .settingsGlassPage(store: settingsStore)
        .environment(\.editMode, .constant(.active))
        .navigationTitle(L.string("sources.manage.customOrder"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { on = AlohaCustomSearchOrder.isOn }
    }
}

/// Arrange Subscriptions (Yingxia
/// `ArrangeSubscriptionsView`, SettingsView.swift:
/// 3494-3525): the subscriptions in their order, dragged
/// into another, the higher one's source winning a
/// duplicate, footer verbatim. Aloha has one retained
/// subscription document, so its "subscriptions" here
/// are the subscription-like sources that can answer
/// for a song — each LX source, each marked spider
/// source, each plugin source — in the play order the
/// resolver actually asks them in (`MusicPlayOrder`,
/// saved on every drag and followed by the LX library,
/// `AlohaPlayOrderModel.move`). Earlier really wins:
/// `arrangedOrder` sorts the resolver's routes by this
/// order, so a duplicate song's audio comes from the
/// higher source that answers.
private struct AlohaArrangeSubscriptionsPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    @StateObject private var model: AlohaPlayOrderModel

    init(settingsStore: PluginSettingsStore,
         subscription: CloudMusicSubscription,
         lxSources: LXSourceLibraryStore?) {
        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
        _model = StateObject(wrappedValue: AlohaPlayOrderModel(
            settingsStore: settingsStore,
            subscription: subscription,
            lxSources: lxSources))
    }

    var body: some View {
        Form {
            if model.entries.isEmpty {
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-list-blue", tint: .blue,
                        title: L.string("sources.playOrder.emptyTitle"),
                        message: L.string("sources.playOrder.emptyNote"))
                }
                .settingsGlassRows(store: settingsStore)
            } else {
                Section {
                    ForEach(model.entries) { entry in
                        HStack(spacing: 10) {
                            SettingsFormLabel(
                                symbol: "list.bullet.rectangle.fill",
                                tint: model.isOn(entry).wrappedValue ? .blue : .gray,
                                title: entry.name,
                                titleColor: .primary)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            Text(entry.kindTag).lineLimit(1)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier(
                            "settings.arrangeSubscriptions." + entry.provider)
                    }
                    .onMove { offsets, destination in
                        withAnimation(.smooth(duration: 0.3)) {
                            model.move(offsets, destination)
                        }
                    }
                } footer: {
                    Text(L.string("sources.manage.arrangeFooter"))
                }
                .settingsGlassRows(store: settingsStore)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .environment(\.editMode, .constant(.active))
        .navigationTitle(L.string("sources.manage.arrange"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.arrangeSubscriptions")
        .onAppear { model.load() }
    }
}

/// DNS over HTTPS (Yingxia `EncryptedDNS` +
/// `EncryptedDNSView`, TVCore/EncryptedDNS.swift:18-110,
/// SourcesLibraryView.swift:888-946). Yingxia's servers
/// come from the subscription's `doh` list and the row
/// hides without one (:780-786); Aloha's subscription
/// carries no such list, so the servers are the public
/// ones below — Cloudflare, Google and Quad9 at their
/// published DoH addresses — and the row always shows.
/// The mechanism is Yingxia's: a chosen server is asked
/// a dns-json question first, and only once it answers
/// is it put in force process-wide through
/// `NWParameters.PrivacyContext`
/// (`requireEncryptedNameResolution`, EncryptedDNS.swift:
/// 97-109), so the app's own URLSession requests —
/// source APIs, scripts, subscription and plugin-index
/// updates — resolve through it with TLS still checked
/// against the real name. Playback and web pages keep
/// the system's DNS, a VPN's still wins, and an
/// unreachable server leaves system DNS in use, as
/// Yingxia's footer says. Limits, stated: the choice
/// is applied when this model first loads (the Manage
/// row), not at launch — launch code is outside this
/// file — and in the plugin form the privacy context is
/// the host process's, so it covers the host's requests
/// too while Aloha is loaded.
@MainActor
final class AlohaEncryptedDNS: ObservableObject {
    static let shared = AlohaEncryptedDNS()
    private static let choiceKey = "aloha.dohProvider"

    struct Provider: Equatable, Identifiable {
        let name: String
        /// The DoH endpoint put in force (RFC 8484).
        let url: String
        /// Its dns-json question address, for the probe.
        let jsonURL: String
        let ips: [String]
        var id: String { url }
        var host: String { URL(string: url)?.host() ?? url }
    }

    static let providers: [Provider] = [
        Provider(name: "Cloudflare",
                 url: "https://cloudflare-dns.com/dns-query",
                 jsonURL: "https://cloudflare-dns.com/dns-query?name=www.apple.com&type=A",
                 ips: ["1.1.1.1", "1.0.0.1"]),
        Provider(name: "Google",
                 url: "https://dns.google/dns-query",
                 jsonURL: "https://dns.google/resolve?name=www.apple.com&type=A",
                 ips: ["8.8.8.8", "8.8.4.4"]),
        Provider(name: "Quad9",
                 url: "https://dns.quad9.net/dns-query",
                 jsonURL: "https://dns.quad9.net/dns-query?name=www.apple.com&type=A",
                 ips: ["9.9.9.9", "149.112.112.112"]),
    ]

    enum State: Equatable {
        case off
        case checking(Provider)
        case on(Provider)
        case unreachable(Provider)
    }

    @Published private(set) var state: State = .off
    @Published private(set) var choice: String?
    private var applied: Provider?
    private var task: Task<Void, Never>?

    /// The Manage row's value (Yingxia `summary`,
    /// SourcesLibraryView.swift:892-899).
    var summary: String {
        switch state {
        case .off: L.string("sources.manage.off")
        case .checking: L.string("sources.manage.dohChecking")
        case .on(let provider): provider.name
        case .unreachable: L.string("sources.manage.dohUnreachable")
        }
    }

    private init() {
        choice = UserDefaults.standard.string(forKey: Self.choiceKey)
        reconcile()
    }

    func choose(_ address: String?) {
        choice = address
        if let address {
            UserDefaults.standard.set(address, forKey: Self.choiceKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.choiceKey)
        }
        reconcile()
    }

    func retry() { applied = nil; reconcile() }

    private func reconcile() {
        task?.cancel(); task = nil
        guard let wanted = Self.providers.first(where: { $0.url == choice }) else {
            if applied != nil { Self.applyToProcess(nil); applied = nil }
            state = .off
            return
        }
        if applied == wanted { state = .on(wanted); return }
        state = .checking(wanted)
        task = Task {
            let answered = await Self.answers(wanted)
            guard !Task.isCancelled else { return }
            if answered {
                Self.applyToProcess(wanted)
                applied = wanted
                state = .on(wanted)
            } else {
                if applied != nil { Self.applyToProcess(nil); applied = nil }
                state = .unreachable(wanted)
            }
            task = nil
        }
    }

    /// Puts `provider` in force for the whole process, or
    /// gives resolution back to the system (Yingxia
    /// `applyToProcess`, EncryptedDNS.swift:97-109).
    private static func applyToProcess(_ provider: Provider?) {
        let context = NWParameters.PrivacyContext.default
        if let provider, let url = URL(string: provider.url) {
            let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 443)) ?? .https
            let addresses = provider.ips.map {
                NWEndpoint.hostPort(host: NWEndpoint.Host($0), port: port)
            }
            context.requireEncryptedNameResolution(
                true, fallbackResolver: .https(url, serverAddresses: addresses))
        } else {
            context.requireEncryptedNameResolution(false, fallbackResolver: nil)
        }
        context.flushCache()
    }

    /// The one dns-json question asked before relying on
    /// a server (Yingxia asks the RFC 8484 wire form,
    /// EncryptedDNS.swift:112-161; the JSON form is what
    /// these three publish for probing): true once it
    /// answers as a DNS server — HTTP 200 with a `Status`
    /// of 0 (answered) or 3 (name doesn't exist, still an
    /// answer).
    private nonisolated static func answers(_ provider: Provider) async -> Bool {
        guard let url = URL(string: provider.jsonURL) else { return false }
        var request = URLRequest(url: url,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 6)
        request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              let status = object["Status"] as? Int
        else { return false }
        return status == 0 || status == 3
    }
}

/// The DoH page (Yingxia `EncryptedDNSView`,
/// SourcesLibraryView.swift:888-946): Off/system DNS,
/// then the servers single-choice with a tick, checking
/// spinner and unreachable mark, footer verbatim with
/// the subscription wording mapped to Aloha's built-in
/// list, and Try Again while unreachable.
private struct AlohaEncryptedDNSPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var dns = AlohaEncryptedDNS.shared

    var body: some View {
        Form {
            Section {
                row(title: L.string("sources.manage.off"),
                    detail: L.string("sources.manage.dohSystem"),
                    chosen: dns.choice == nil) { dns.choose(nil) }
                ForEach(AlohaEncryptedDNS.providers) { provider in
                    row(title: provider.name, detail: provider.host,
                        chosen: dns.choice == provider.url,
                        busy: dns.state == .checking(provider),
                        failed: dns.state == .unreachable(provider)) {
                        dns.choose(provider.url)
                    }
                }
            } footer: {
                Text(L.string("sources.manage.dohFooter"))
            }
            .settingsGlassRows(store: settingsStore)
            if case .unreachable(let provider) = dns.state {
                Section {
                    Button {
                        dns.retry()
                    } label: {
                        SettingsFormLabel(symbol: "arrow.clockwise",
                                          tint: settingsStore.settings.themeAccent,
                                          title: L.string("sources.manage.dohTryAgain"),
                                          titleColor: .primary)
                    }
                    .accessibilityIdentifier("sources.doh.retry")
                } footer: {
                    Text(String(format: L.string("sources.manage.dohFailedFooter"),
                                provider.name))
                }
                .settingsGlassRows(store: settingsStore)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(L.string("sources.manage.doh"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(title: String, detail: String, chosen: Bool,
                     busy: Bool = false, failed: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LabeledContent {
                if busy { ProgressView().controlSize(.small) }
                else if chosen {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                        .foregroundStyle(settingsStore.settings.themeAccent)
                }
            } label: {
                SettingsFormLabel(
                    symbol: failed ? "exclamationmark.triangle.fill" : "globe",
                    tint: failed ? .orange : chosen ? .mint : .gray,
                    title: title, subtitle: detail, titleColor: .primary)
            }
        }
        .tint(.primary)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("sources.doh." + title)
    }
}


/// Hide or Show Sources (Yingxia `HiddenSourcesEditor`,
/// SitesView.swift:1775-1967, iPhone form): ticked sources
/// are shown, group headers carry Show All / Hide All,
/// Hide All Sources asks first, Done in the toolbar.
/// Aloha's groups are its source kinds: recommended
/// channels (the `disabledChannels` switch), spider
/// sources (marked music is shown, marked video hidden,
/// a suggested source ticks on to mark it music), LX
/// sources and extensions (their enabled switches).
private struct AlohaHideShowSourcesPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?

    @Environment(\.dismiss) private var dismiss
    @State private var confirmsHideAll = false
    @State private var marksRevision = 0

    private var languageCode: String { AppLanguage.resolvedLanguage() }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var channels: [CloudChannel] { subscription.displayListing.channels }
    private var marks: [String: MusicSpiderKind] {
        _ = marksRevision
        return MusicSpiderMarks.all()
    }

    private func spiderShown(_ site: MusicSpiderSite) -> Bool {
        guard let origin = subscription.spiderOrigin else { return false }
        return marks[site.markID(origin: origin)] == .music
    }

    private var shownCount: Int {
        channels.filter { settingsStore.isChannelEnabled($0.id) }.count
            + subscription.spiderSites.filter(spiderShown).count
            + (lxSources?.sources.filter(\.enabled).count ?? 0)
            + (extSources?.extensions.filter(\.enabled).count ?? 0)
    }
    private var hiddenCount: Int {
        channels.filter { !settingsStore.isChannelEnabled($0.id) }.count
            + subscription.spiderSites.filter {
                guard let origin = subscription.spiderOrigin else { return false }
                return marks[$0.markID(origin: origin)] == .video
            }.count
            + (lxSources?.sources.filter { !$0.enabled }.count ?? 0)
            + (extSources?.extensions.filter { !$0.enabled }.count ?? 0)
    }

    var body: some View {
        Form {
            Section {
                Text(L.string("sources.hide.intro"))
                    .font(.subheadline).foregroundStyle(.secondary)
            } footer: {
                Text(L.string("sources.hide.footer"))
            }
            .settingsGlassRows(store: settingsStore)

            if !channels.isEmpty {
                Section {
                    ForEach(channels, id: \.id) { channel in
                        tickRow(title: channel.displayName(languageCode: languageCode),
                                shown: settingsStore.isChannelEnabled(channel.id),
                                identifier: "sources.hidden.row." + channel.id) {
                            settingsStore.setChannel(
                                channel.id,
                                enabled: !settingsStore.isChannelEnabled(channel.id))
                        }
                    }
                } header: {
                    groupHeader(L.string("sources.recommended.title"),
                                showAll: { channels.forEach {
                                    settingsStore.setChannel($0.id, enabled: true) } },
                                hideAll: { channels.forEach {
                                    settingsStore.setChannel($0.id, enabled: false) } })
                }
                .settingsGlassRows(store: settingsStore)
            }

            if !subscription.spiderSites.isEmpty {
                Section {
                    ForEach(subscription.spiderSites) { site in
                        tickRow(title: site.name, shown: spiderShown(site),
                                identifier: "sources.hidden.row." + site.key) {
                            setSpider(site, shown: !spiderShown(site))
                        }
                    }
                } header: {
                    groupHeader(L.string("sources.spiders.title"),
                                showAll: { subscription.spiderSites.forEach {
                                    setSpider($0, shown: true) } },
                                hideAll: { subscription.spiderSites.forEach {
                                    setSpider($0, shown: false) } })
                }
                .settingsGlassRows(store: settingsStore)
            }

            if let lxSources, !lxSources.sources.isEmpty {
                Section {
                    ForEach(lxSources.sources) { source in
                        tickRow(title: source.info.name, shown: source.enabled,
                                identifier: "sources.hidden.row." + source.id) {
                            Task { await lxSources.setEnabled(source, enabled: !source.enabled) }
                        }
                    }
                } header: {
                    groupHeader(L.string("lx.title109"),
                                showAll: { setAllLX(true) },
                                hideAll: { setAllLX(false) })
                }
                .settingsGlassRows(store: settingsStore)
            }

            if let extSources, !extSources.extensions.isEmpty {
                Section {
                    ForEach(extSources.extensions) { ext in
                        tickRow(title: ext.name, shown: ext.enabled,
                                identifier: "sources.hidden.row." + ext.id) {
                            Task { await extSources.setEnabled(ext, enabled: !ext.enabled) }
                        }
                    }
                } header: {
                    groupHeader(L.string("ext.title"),
                                showAll: { setAllExt(true) },
                                hideAll: { setAllExt(false) })
                }
                .settingsGlassRows(store: settingsStore)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(L.string("sources.manage.hideShow"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            String(format: L.string("sources.hide.hideAllConfirm"), shownCount),
            isPresented: $confirmsHideAll, titleVisibility: .visible) {
            Button(L.string("sources.hide.hideAll"), role: .destructive) { setAll(false) }
            Button(L.string("sources.cancel"), role: .cancel) {}
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L.string("settings.done")) { dismiss() }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("sources.hidden.done")
            }
            ToolbarItem(placement: .bottomBar) {
                Button(L.string("sources.hide.showAll")) { setAll(true) }
                    .disabled(hiddenCount == 0)
            }
            ToolbarItem(placement: .bottomBar) {
                Button(L.string("sources.hide.hideAll")) { confirmsHideAll = true }
                    .disabled(shownCount == 0)
                    .accessibilityIdentifier("sources.hidden.hideAll")
            }
        }
    }

    /// One source (Yingxia `HiddenSourceRow`,
    /// SitesView.swift:1969-1995): a tick while shown, the
    /// name, "Hidden" at the trailing edge when not.
    private func tickRow(title: String, shown: Bool, identifier: String,
                         toggle: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth) { toggle() } } label: {
            HStack(spacing: 12) {
                Image(systemName: shown ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(shown ? AnyShapeStyle(accent)
                                     : AnyShapeStyle(.secondary))
                Text(title).font(.body.weight(.medium)).lineLimit(1)
                    .foregroundStyle(shown ? Color.primary : Color.secondary)
                Spacer(minLength: 8)
                if !shown {
                    Text(L.string("sources.hide.hidden"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(shown ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    private func groupHeader(_ title: String,
                             showAll: @escaping () -> Void,
                             hideAll: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(title).lineLimit(1)
            Spacer(minLength: 8)
            Button(L.string("sources.hide.showAllShort")) { showAll() }
            Button(L.string("sources.hide.hideAllShort")) { hideAll() }
        }
        .buttonStyle(.borderless)
        .textCase(nil)
    }

    private func setSpider(_ site: MusicSpiderSite, shown: Bool) {
        guard let origin = subscription.spiderOrigin else { return }
        MusicSpiderMarks.set(shown ? .music : .video,
                             for: site.markID(origin: origin))
        subscription.refreshSpiderRegistry()
        marksRevision += 1
    }

    private func setAllLX(_ enabled: Bool) {
        guard let lxSources else { return }
        Task {
            for source in lxSources.sources where source.enabled != enabled {
                await lxSources.setEnabled(source, enabled: enabled)
            }
        }
    }

    private func setAllExt(_ enabled: Bool) {
        guard let extSources else { return }
        Task {
            for ext in extSources.extensions where ext.enabled != enabled {
                await extSources.setEnabled(ext, enabled: enabled)
            }
        }
    }

    private func setAll(_ shown: Bool) {
        channels.forEach { settingsStore.setChannel($0.id, enabled: shown) }
        subscription.spiderSites.forEach { setSpider($0, shown: shown) }
        setAllLX(shown)
        setAllExt(shown)
    }
}


/// Check Sources (Yingxia `SourceCheckView`,
/// SourceCheckView.swift:70-260, iPhone form): progress,
/// run/stop, respond-within picker (10/20/30,
/// `SourceCheckDeadline` :7-20), not-responding list with
/// Check These Again / Hide These / per-source Hide,
/// response times. Aloha probes the marked spider
/// sources' home pages (`MusicSpiderClient.home()`, the
/// registry the player searches through) and, for LX
/// sources and extensions, the address they came from
/// (origin, else update/home page), three at a time
/// (`SourceCheck.width`, TVCore/SourceCheck.swift:24).
/// Recommended channels parse inside the plugin and have
/// no home page for the host to ask, so they are not
/// probed; the footer says so. Hiding maps per kind:
/// a spider's mark, an LX source's or extension's
/// enabled switch.
private struct AlohaCheckSourcesPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?

    static let summaryKey = "aloha.sources.lastCheckSummary"

    private enum Outcome: Equatable {
        case working(Double)
        case failed(String)
        case timedOut
    }
    private enum EntryKind {
        case spider(MusicSpiderSource)
        case lx(LXSource)
        case ext(MusicExtension)
    }
    private struct Entry: Identifiable {
        let kind: EntryKind
        var id: String {
            switch kind {
            case .spider(let source): "spider:" + source.id
            case .lx(let source): "lx:" + source.id
            case .ext(let ext): "ext:" + ext.id
            }
        }
        var name: String {
            switch kind {
            case .spider(let source): source.name
            case .lx(let source): source.info.name
            case .ext(let ext): ext.name
            }
        }
        /// The address asked, for the kinds asked by
        /// address rather than through their client.
        var probeURL: URL? {
            switch kind {
            case .spider: nil
            case .lx(let source):
                [source.origin, source.info.updateURL, source.info.homepage]
                    .compactMap { $0 }
                    .first { !$0.isEmpty }
                    .flatMap { URL(string: $0) }
            case .ext(let ext):
                ext.origin.flatMap { $0.isEmpty ? nil : URL(string: $0) }
            }
        }
    }

    @State private var outcomes: [String: Outcome] = [:]
    @State private var asking: Set<String> = []
    @State private var running = false
    @State private var rechecking = false
    @State private var finishedAt: Date?
    @State private var total = 0
    @State private var done = 0
    @State private var confirmsHiding = false
    @State private var marksRevision = 0
    @State private var checkTask: Task<Void, Never>?
    @AppStorage("aloha.sourceCheck.deadline") private var deadline = 20

    /// The marked sources as the page opened: hiding one
    /// here keeps it listed (sunk below the shown ones),
    /// as Yingxia's check list does.
    @State private var entries: [Entry] = []
    private var failing: [Entry] {
        entries.filter {
            switch outcomes[$0.id] {
            case .failed, .timedOut: true
            default: false
            }
        }
    }
    private var responding: [(entry: Entry, seconds: Double)] {
        entries.compactMap {
            if case .working(let seconds) = outcomes[$0.id] {
                return ($0, seconds)
            }
            return nil
        }
    }
    private func isHidden(_ entry: Entry) -> Bool {
        _ = marksRevision
        switch entry.kind {
        case .spider(let source):
            return MusicSpiderMarks.kind(source.id) == .video
        case .lx(let source):
            return !(lxSources?.sources.first { $0.id == source.id }?.enabled
                     ?? source.enabled)
        case .ext(let ext):
            return !(extSources?.extensions.first { $0.id == ext.id }?.enabled
                     ?? ext.enabled)
        }
    }

    var body: some View {
        let failing = failing
        let shown = failing.filter { !isHidden($0) }
        let ordered = shown + failing.filter { isHidden($0) }
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if running { ProgressView().controlSize(.small) }
                        Text(status).font(.body.weight(.semibold))
                    }
                    Text(counts).font(.caption).foregroundStyle(.secondary)
                    if running, total > 0 {
                        ProgressView(value: Double(done), total: Double(total))
                            .tint(settingsStore.settings.themeAccent)
                    }
                }
                Button {
                    if running { stop() } else { start(entries) }
                } label: {
                    Label(runTitle,
                          systemImage: running ? "stop.circle" : "arrow.clockwise")
                }
                .accessibilityIdentifier("sourceCheck.run")
                Picker(selection: $deadline) {
                    ForEach([10, 20, 30], id: \.self) {
                        Text(String(format: L.string("sources.check.seconds"),
                                    "\($0)")).tag($0)
                    }
                } label: {
                    Label(L.string("sources.check.respondWithin"),
                          systemImage: "timer")
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("sourceCheck.deadline")
            } footer: {
                Text(String(format: L.string("sources.check.note"), 3))
            }
            .settingsGlassRows(store: settingsStore)

            if !failing.isEmpty {
                Section {
                    Button {
                        start(failing, again: true)
                    } label: {
                        HStack {
                            Label(rechecking && running
                                  ? L.string("sources.check.checkingPlain")
                                  : L.string("sources.check.checkTheseAgain"),
                                  systemImage: "arrow.clockwise")
                            Spacer(minLength: 8)
                            if rechecking && running {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(running)
                    .accessibilityIdentifier("sourceCheck.recheck")
                    Button(role: .destructive) {
                        confirmsHiding = true
                    } label: {
                        Label(String(format: L.string("sources.check.hideThese"),
                                     shown.count),
                              systemImage: "eye.slash")
                    }
                    .disabled(running || shown.isEmpty)
                    .accessibilityIdentifier("sourceCheck.hideAll")
                    ForEach(ordered) { entry in row(entry) }
                } header: {
                    Text(L.string("sources.check.notResponding"))
                }
                .settingsGlassRows(store: settingsStore)
            }

            if !responding.isEmpty {
                Section {
                    ForEach(responding, id: \.entry.id) { item in
                        HStack(spacing: 12) {
                            Text(item.entry.name).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(String(format: L.string("sources.check.seconds"),
                                        String(format: "%.1f", item.seconds)))
                                .font(.caption).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text(L.string("sources.check.responseTimes"))
                }
                .settingsGlassRows(store: settingsStore)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(L.string("sources.manage.check"))
        .navigationBarTitleDisplayMode(.inline)
        .animation(.smooth, value: failing.map(\.id))
        .confirmationDialog(
            String(format: L.string("sources.check.hideTheseConfirm"), shown.count),
            isPresented: $confirmsHiding, titleVisibility: .visible) {
            Button(L.string("sources.check.hideThesePlain")) { hide(shown) }
            Button(L.string("sources.cancel"), role: .cancel) {}
        } message: {
            Text(L.string("sources.check.hideTheseMessage"))
        }
        .task {
            if entries.isEmpty {
                subscription.refreshSpiderRegistry()
                entries = MusicSpiderRegistry.shared.all.map {
                    Entry(kind: .spider($0))
                } + (lxSources?.sources ?? []).map { Entry(kind: .lx($0)) }
                    + (extSources?.extensions ?? []).map { Entry(kind: .ext($0)) }
            }
            // Opening the page the first time starts a check
            // (Yingxia SourceCheckView.swift:97-100).
            if finishedAt == nil, !running, !entries.isEmpty {
                start(entries)
            }
        }
        .onDisappear { stop() }
    }

    private func row(_ entry: Entry) -> some View {
        let hidden = isHidden(entry)
        let isAsking = asking.contains(entry.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).lineLimit(1)
                    .foregroundStyle(hidden ? .secondary : .primary)
                Text(isAsking ? L.string("sources.check.checkingPlain")
                     : reason(entry))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            ZStack {
                Button(L.string(hidden ? "sources.check.unhide"
                                : "sources.check.hide")) {
                    setHidden(entry, !hidden)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .opacity(isAsking ? 0 : 1)
                .disabled(isAsking)
                .accessibilityIdentifier("sourceCheck.hide." + entry.id)
                if isAsking { ProgressView().controlSize(.small) }
            }
        }
    }

    private var status: String {
        if running {
            return String(format: L.string(rechecking
                ? "sources.check.checkingAgain" : "sources.check.checking"),
                          done, total)
        }
        guard let finishedAt else { return L.string("sources.check.notChecked") }
        return String(format: L.string("sources.check.lastChecked"),
                      finishedAt.formatted(date: .omitted, time: .shortened))
    }

    private var counts: String {
        String(format: L.string("sources.check.respondingCount"),
               responding.count)
            + " · "
            + String(format: L.string("sources.check.notRespondingCount"),
                     failing.count)
    }

    private var runTitle: String {
        L.string(running ? "sources.check.stop"
                 : finishedAt == nil ? "sources.check.checkNow"
                 : "sources.check.checkAgain")
    }

    private func reason(_ entry: Entry) -> String {
        switch outcomes[entry.id] {
        case .timedOut:
            String(format: L.string("sources.check.noAnswer"), deadline)
        case .failed(let message):
            message
        default:
            ""
        }
    }

    private func setHidden(_ entry: Entry, _ hidden: Bool) {
        switch entry.kind {
        case .spider(let source):
            MusicSpiderMarks.set(hidden ? .video : .music, for: source.id)
            subscription.refreshSpiderRegistry()
        case .lx(let source):
            if let lxSources,
               let current = lxSources.sources.first(where: { $0.id == source.id }) {
                Task { await lxSources.setEnabled(current, enabled: !hidden) }
            }
        case .ext(let ext):
            if let extSources,
               let current = extSources.extensions.first(where: { $0.id == ext.id }) {
                Task { await extSources.setEnabled(current, enabled: !hidden) }
            }
        }
        marksRevision += 1
    }

    private func hide(_ list: [Entry]) {
        list.forEach { setHidden($0, true) }
    }

    private func stop() {
        checkTask?.cancel()
        checkTask = nil
        running = false
        rechecking = false
        asking = []
    }

    /// Asks each source for its home page, three at a time
    /// (Yingxia `SourceCheck.run` width), each against the
    /// respond-within deadline.
    private func start(_ list: [Entry], again: Bool = false) {
        stop()
        guard !list.isEmpty else { return }
        running = true
        rechecking = again
        total = list.count
        done = 0
        if !again { outcomes = [:] }
        let deadline = deadline
        checkTask = Task {
            var index = 0
            await withTaskGroup(of: (String, Outcome).self) { group in
                func addNext() {
                    guard index < list.count else { return }
                    let entry = list[index]
                    index += 1
                    asking.insert(entry.id)
                    group.addTask {
                        (entry.id, await Self.probe(entry,
                                                    deadline: deadline))
                    }
                }
                for _ in 0..<min(3, list.count) { addNext() }
                for await (id, outcome) in group {
                    if Task.isCancelled { break }
                    outcomes[id] = outcome
                    asking.remove(id)
                    done += 1
                    addNext()
                }
            }
            guard !Task.isCancelled else { return }
            running = false
            rechecking = false
            asking = []
            finishedAt = Date()
            let failingCount = failing.count
            UserDefaults.standard.set(
                failingCount == 0
                    ? L.string("sources.check.allResponding")
                    : String(format: L.string("sources.check.notRespondingCount"),
                             failingCount),
                forKey: Self.summaryKey)
        }
    }

    private nonisolated static func probe(
        _ entry: Entry, deadline: Int
    ) async -> Outcome {
        let started = Date()
        return await withCheckedContinuation { continuation in
            let once = AlohaResumeOnce(continuation)
            Task {
                do {
                    switch entry.kind {
                    case .spider(let source):
                        _ = try await source.client.home()
                    case .lx, .ext:
                        guard let url = entry.probeURL else {
                            once.resume(.failed(
                                L.string("sources.check.noAddress")))
                            return
                        }
                        var request = URLRequest(
                            url: url,
                            cachePolicy: .reloadIgnoringLocalCacheData,
                            timeoutInterval: TimeInterval(deadline))
                        request.httpMethod = "HEAD"
                        let session = URLSession(
                            configuration: .ephemeral)
                        defer { session.finishTasksAndInvalidate() }
                        let (_, response) = try await session.data(for: request)
                        // Any HTTP answer means the address
                        // responds, even a refusal.
                        guard response is HTTPURLResponse else {
                            throw URLError(.badServerResponse)
                        }
                    }
                    once.resume(.working(Date().timeIntervalSince(started)))
                } catch {
                    once.resume(.failed(error.localizedDescription))
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(deadline))
                once.resume(.timedOut)
            }
        }
    }
}

/// Resumes a continuation once, from whichever of two
/// racing tasks answers first; the loser (a source that
/// answers after its deadline) is dropped.
private final class AlohaResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}

/// Source Variables (Yingxia `SourceVariablesView`,
/// SourceVariablesView.swift:7-64): the viewer's own
/// values a source reads, grouped, with an editor page
/// (`SourceVariableEditor`, :184-260). Aloha mapping: a
/// JS spider source reads `local.get(group, key)`, stored
/// by `JSSpiderClient` under
/// `aloha.jsspider.<site key>.<group>.<key>`
/// (JSSpiderClient.swift:311-328, prelude :502-506) — those
/// entries are listed per site and edited in place, and a
/// new one can be added for any JS site, a site's cookie
/// say. Below them, Yingxia's drive sign-ins through
/// `ENV` (SourceVariablesView.swift:55-64,
/// DriveAccess.swift:148-157 for the keys): every
/// signed-in drive's keys, masked, with the
/// Allow / Don't Allow / Ask First answer
/// (DriveAnswerRow, :91-125) persisted per key, and a
/// custom value of the same name replacing the sign-in
/// in the detail line, as Yingxia's does. Limit, stated:
/// Aloha's JS prelude has no `ENV` yet
/// (JSSpiderClient.swift), so no source reads these
/// today — the rows and answers are real and persisted
/// for the runtime that adds `ENV`, not a claim that a
/// source already received them.
private struct AlohaSourceVariablesPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    @State private var revision = 0
    @State private var driveAccounts = AlohaDriveAccounts()

    /// One drive sign-in key a source reads through
    /// `ENV` (Yingxia `DriveKey`, DriveAccess.swift:
    /// 34-46, keys :148-157), over Aloha's saved accounts.
    private struct DriveEntry: Identifiable {
        let key: String
        let provider: AlohaDriveProvider
        let value: String
        var id: String { key }
        var answerKey: String { "aloha.driveAccess." + key }
    }

    private var driveEntries: [DriveEntry] {
        let accounts = driveAccounts
        let all: [DriveEntry] = [
            DriveEntry(key: "quark_cookie", provider: .quark,
                       value: accounts.quarkCookie),
            DriveEntry(key: "quark_service_ticket", provider: .quark,
                       value: accounts.quarkServiceTicket ?? ""),
            DriveEntry(key: "uc_cookie", provider: .uc,
                       value: accounts.ucCookie),
            DriveEntry(key: "uc_token", provider: .uc,
                       value: accounts.ucToken),
            DriveEntry(key: "ali_token", provider: .aliyun,
                       value: accounts.token),
            DriveEntry(key: "baidu_cookie", provider: .baidu,
                       value: accounts.baiduCookie ?? ""),
            DriveEntry(key: "pan115_cookie", provider: .pan115,
                       value: accounts.pan115Cookie ?? ""),
            DriveEntry(key: "tianyi_token", provider: .tianyi,
                       value: accounts.tianyiToken ?? ""),
            DriveEntry(key: "pan123_token", provider: .pan123,
                       value: accounts.pan123Token ?? ""),
            DriveEntry(key: "yun139_authorization", provider: .yun139,
                       value: accounts.yun139Authorization ?? ""),
        ]
        return all.filter {
            !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func driveAnswer(_ entry: DriveEntry) -> Binding<String> {
        Binding(
            get: {
                _ = revision
                return UserDefaults.standard.string(forKey: entry.answerKey)
                    ?? "asks"
            },
            set: { value in
                UserDefaults.standard.set(value, forKey: entry.answerKey)
                revision += 1
            })
    }

    private struct Variable: Identifiable, Hashable {
        let siteKey: String
        let siteName: String
        let group: String
        let key: String
        var id: String { siteKey + "\u{1}" + group + "\u{1}" + key }
        var defaultsKey: String {
            "aloha.jsspider.\(siteKey).\(group).\(key)"
        }
        var value: String {
            UserDefaults.standard.string(forKey: defaultsKey) ?? ""
        }
    }

    private var jsSites: [MusicSpiderSite] {
        subscription.spiderSites.filter {
            MusicSpiderRuntime.of($0) == .javascript
        }
    }

    private var variables: [Variable] {
        _ = revision
        let names = Dictionary(uniqueKeysWithValues:
            subscription.spiderSites.map { ($0.key, $0.name) })
        return UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("aloha.jsspider.") }
            .compactMap { defaultsKey -> Variable? in
                let rest = String(defaultsKey.dropFirst("aloha.jsspider.".count))
                // Site keys may contain dots; the group and
                // key are the last two components the client
                // wrote, matched against the known sites.
                for site in subscription.spiderSites
                where rest.hasPrefix(site.key + ".") {
                    let tail = String(rest.dropFirst(site.key.count + 1))
                    guard let dot = tail.firstIndex(of: ".") else { return nil }
                    return Variable(
                        siteKey: site.key,
                        siteName: names[site.key] ?? site.key,
                        group: String(tail[..<dot]),
                        key: String(tail[tail.index(after: dot)...]))
                }
                return nil
            }
            .sorted { ($0.siteName, $0.group, $0.key)
                < ($1.siteName, $1.group, $1.key) }
    }

    var body: some View {
        Form {
            if variables.isEmpty {
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-key-round-orange", tint: .orange,
                        title: L.string("sources.variables.empty"),
                        message: L.string("sources.variables.emptyNote"))
                }
                .settingsGlassRows(store: settingsStore)
            } else {
                ForEach(jsSites) { site in
                    let siteVariables = variables.filter { $0.siteKey == site.key }
                    if !siteVariables.isEmpty {
                        Section {
                            ForEach(siteVariables) { variable in
                                AlohaPreservedSettingsLink(
                                    id: "sources-variable-" + variable.id) {
                                    AlohaSourceVariableEditor(
                                        settingsStore: settingsStore,
                                        sites: jsSites,
                                        original: (variable.siteKey, variable.group,
                                                   variable.key, variable.value)) {
                                        revision += 1
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        GlyphTile(symbol: "k-key-round-orange",
                                                  tint: .orange, size: 34)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(variable.key)
                                                .foregroundStyle(.primary).lineLimit(1)
                                            Text(variable.group + " · "
                                                 + Self.masked(variable.value))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .accessibilityIdentifier(
                                    "sourceVariables.custom." + variable.key)
                            }
                        } header: {
                            Text(site.name)
                        }
                        .settingsGlassRows(store: settingsStore)
                    }
                }
            }
            if !driveEntries.isEmpty {
                Section {
                    ForEach(driveEntries) { entry in
                        driveRow(entry)
                    }
                } header: {
                    Text(L.string("sources.variables.driveHeader")
                         + " · " + String(
                            format: L.string("sources.variables.sentCount"),
                            driveEntries.filter { entry in
                                driveAnswer(entry).wrappedValue == "allowed"
                                    && !variables.contains { $0.key == entry.key }
                            }.count))
                } footer: {
                    Text(L.string("sources.variables.driveFooter"))
                }
                .settingsGlassRows(store: settingsStore)
            }
            if !jsSites.isEmpty {
            Section {
                AlohaPreservedSettingsLink(id: "sources-variable-add") {
                    AlohaSourceVariableEditor(
                        settingsStore: settingsStore, sites: jsSites,
                        original: nil) {
                        revision += 1
                    }
                } label: {
                    HStack(spacing: 10) {
                        GlyphTile(symbol: "k-circle-plus-green",
                                  tint: settingsStore.settings.themeAccent,
                                  size: 34)
                        Text(L.string("sources.variables.add"))
                            .foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("sourceVariables.add")
            } header: {
                Text(L.string("sources.variables.allSubscriptions"))
            } footer: {
                Text(L.string("sources.variables.footer"))
            }
            .settingsGlassRows(store: settingsStore)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(L.string("sources.manage.variables"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            revision += 1
            driveAccounts = (try? AlohaDriveAccounts.load())
                ?? AlohaDriveAccounts()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: AlohaDriveAccounts.changed).receive(on: RunLoop.main)) { _ in
            driveAccounts = (try? AlohaDriveAccounts.load())
                ?? AlohaDriveAccounts()
        }
    }

    /// One drive sign-in (Yingxia `DriveAnswerRow`,
    /// SourceVariablesView.swift:91-125): the key, "Quark
    /// sign-in · __pus=abcd…" or why it isn't sent, and
    /// the Allow / Don't Allow / Ask First picker.
    private func driveRow(_ entry: DriveEntry) -> some View {
        let answer = driveAnswer(entry).wrappedValue
        let replaced = variables.contains { $0.key == entry.key }
        let sent = answer == "allowed" && !replaced
        let detail: String = {
            let from = String(format: L.string("sources.variables.driveSignIn"),
                              driveName(entry.provider))
            if sent { return from + " · " + Self.masked(entry.value) }
            if replaced {
                return from + " · " + L.string("sources.variables.driveReplaced")
            }
            return from + " · " + L.string("sources.variables.driveNotSent")
        }()
        return HStack(spacing: 10) {
            GlyphTile(symbol: "k-hard-drive-orange",
                      tint: sent ? .green : .gray, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.key).foregroundStyle(.primary).lineLimit(1)
                Text(detail).font(.caption)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Picker(L.string("sources.variables.driveAccess"),
                   selection: driveAnswer(entry)) {
                Text(L.string("sources.variables.allow")).tag("allowed")
                Text(L.string("sources.variables.deny")).tag("denied")
                Text(L.string("sources.variables.askFirst")).tag("asks")
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("sourceVariables.drive." + entry.key)
        }
    }

    /// A value with only its head showing (Yingxia
    /// `SourceVariables.masked`).
    private static func masked(_ value: String) -> String {
        value.count <= 4 ? "••••" : String(value.prefix(4)) + "…"
    }
}

/// Adds or edits one variable (Yingxia
/// `SourceVariableEditor`, SourceVariablesView.swift:
/// 184-260): name and value groups, Save, Delete when
/// editing. Aloha adds the site and group the JS client's
/// `local.get(group, key)` reads.
private struct AlohaSourceVariableEditor: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let sites: [MusicSpiderSite]
    /// (site key, group, key, value) being edited; nil
    /// while adding.
    let original: (String, String, String, String)?
    let changed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var siteKey = ""
    @State private var group = "localStorage"
    @State private var key = ""
    @State private var value = ""

    var body: some View {
        Form {
            Section {
                Picker(L.string("sources.variables.site"), selection: $siteKey) {
                    ForEach(sites) { site in
                        Text(site.name).tag(site.key)
                    }
                }
                .disabled(original != nil)
                field(L.string("sources.variables.group"), text: $group,
                      identifier: "sourceVariables.group")
                    .disabled(original != nil)
                field(L.string("sources.variables.name"), text: $key,
                      identifier: "sourceVariables.key")
                    .disabled(original != nil)
            } header: {
                Text(L.string("sources.variables.name"))
            } footer: {
                Text(L.string("sources.variables.nameFooter"))
            }
            .settingsGlassRows(store: settingsStore)

            Section {
                field(L.string("sources.variables.value"), text: $value,
                      identifier: "sourceVariables.value", long: true)
            } header: {
                Text(L.string("sources.variables.value"))
            }
            .settingsGlassRows(store: settingsStore)

            Section {
                Button(L.string("own.save"), action: save)
                    .disabled(!canSave)
                    .accessibilityIdentifier("sourceVariables.save")
                if original != nil {
                    Button(L.string("sources.variables.delete"),
                           role: .destructive, action: delete)
                        .accessibilityIdentifier("sourceVariables.delete")
                }
            }
            .settingsGlassRows(store: settingsStore)
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(original?.2 ?? L.string("sources.variables.add"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let original {
                siteKey = original.0
                group = original.1
                key = original.2
                value = original.3
            } else if siteKey.isEmpty {
                siteKey = sites.first?.key ?? ""
            }
        }
    }

    @ViewBuilder private func field(_ title: String, text: Binding<String>,
                                    identifier: String,
                                    long: Bool = false) -> some View {
        Group {
            if long {
                TextField(title, text: text, axis: .vertical).lineLimit(3...8)
            } else {
                TextField(title, text: text)
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .accessibilityIdentifier(identifier)
    }

    private var canSave: Bool {
        !siteKey.isEmpty
            && !group.trimmingCharacters(in: .whitespaces).isEmpty
            && !key.trimmingCharacters(in: .whitespaces).isEmpty
            && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var defaultsKey: String {
        "aloha.jsspider.\(siteKey).\(group.trimmingCharacters(in: .whitespaces)).\(key.trimmingCharacters(in: .whitespaces))"
    }

    private func save() {
        UserDefaults.standard.set(value, forKey: defaultsKey)
        changed()
        dismiss()
    }

    private func delete() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        changed()
        dismiss()
    }
}


/// Batch remove / batch turn on or off (Yingxia
/// `RemoveSubscriptionsView` SettingsView.swift:3595-3650
/// and `TurnSubscriptionsView` :3527-3593): select all /
/// select turned-off (and turned-on, for turning), tick
/// rows, one action button with the count, removal asks
/// first. Aloha's entries are its source kinds: LX
/// sources, extensions and marked spider sources can be
/// removed (a spider's mark goes back to automatic);
/// turning also covers recommended channels and spider
/// marks (music on, video off).
private struct AlohaBatchSourcesPage: View {
    enum Mode { case remove, turn }

    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    let mode: Mode

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String> = []
    @State private var confirmsRemoval = false
    @State private var marksRevision = 0

    private var languageCode: String { AppLanguage.resolvedLanguage() }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var channels: [CloudChannel] {
        mode == .turn ? subscription.displayListing.channels : []
    }
    private var markedSpiders: [MusicSpiderRows.Row] {
        _ = marksRevision
        return MusicSpiderRows(sites: subscription.spiderSites,
                               origin: subscription.spiderOrigin,
                               marks: MusicSpiderMarks.all()).marked
    }
    private var spiderEntries: [MusicSpiderRows.Row] {
        // Turning covers every spider site (on = marked
        // music); removing only the marked ones.
        guard mode == .turn, let origin = subscription.spiderOrigin else {
            return markedSpiders
        }
        return subscription.spiderSites.map {
            MusicSpiderRows.Row(site: $0, origin: origin)
        }
    }

    private func channelID(_ channel: CloudChannel) -> String {
        "channel:" + channel.id
    }
    private func spiderID(_ row: MusicSpiderRows.Row) -> String {
        "spider:" + row.id
    }
    private func lxID(_ source: LXSource) -> String { "lx:" + source.id }
    private func extID(_ ext: MusicExtension) -> String { "ext:" + ext.id }

    private var allIDs: [String] {
        channels.map(channelID) + spiderEntries.map(spiderID)
            + (lxSources?.sources.map(lxID) ?? [])
            + (extSources?.extensions.map(extID) ?? [])
    }
    private func isOn(_ id: String) -> Bool {
        if id.hasPrefix("channel:") {
            return settingsStore.isChannelEnabled(String(id.dropFirst(8)))
        }
        if id.hasPrefix("spider:") {
            return MusicSpiderMarks.kind(String(id.dropFirst(7))) == .music
        }
        if id.hasPrefix("lx:") {
            return lxSources?.sources.first { $0.id == String(id.dropFirst(3)) }?
                .enabled ?? false
        }
        if id.hasPrefix("ext:") {
            return extSources?.extensions.first { $0.id == String(id.dropFirst(4)) }?
                .enabled ?? false
        }
        return false
    }
    private var count: Int { allIDs.filter(selection.contains).count }

    var body: some View {
        let all = !allIDs.isEmpty && count == allIDs.count
        let off = allIDs.filter { !isOn($0) }
        let on = allIDs.filter { isOn($0) }
        Form {
            Section {
                Button {
                    selection = all ? [] : Set(allIDs)
                } label: {
                    Label(L.string(all ? "sources.batch.deselectAll"
                                   : "sources.batch.selectAll"),
                          systemImage: all ? "circle" : "checkmark.circle")
                }
                if !off.isEmpty {
                    Button { selection = Set(off) } label: {
                        Label(L.string("sources.batch.selectOff"),
                              systemImage: "pause.circle")
                    }
                }
                if mode == .turn, !on.isEmpty {
                    Button { selection = Set(on) } label: {
                        Label(L.string("sources.batch.selectOn"),
                              systemImage: "play.circle")
                    }
                }
            }
            .settingsGlassRows(store: settingsStore)

            if !channels.isEmpty {
                Section {
                    ForEach(channels, id: \.id) { channel in
                        row(id: channelID(channel),
                            title: channel.displayName(languageCode: languageCode),
                            value: L.string(settingsStore.isChannelEnabled(channel.id)
                                ? "sources.manage.on" : "sources.manage.off"))
                    }
                } header: { Text(L.string("sources.recommended.title")) }
                .settingsGlassRows(store: settingsStore)
            }
            if !spiderEntries.isEmpty {
                Section {
                    ForEach(spiderEntries) { entry in
                        row(id: spiderID(entry), title: entry.site.name,
                            value: L.string(isOn(spiderID(entry))
                                ? "sources.batch.marked" : "sources.hide.hidden"))
                    }
                } header: { Text(L.string("sources.spiders.title")) }
                .settingsGlassRows(store: settingsStore)
            }
            if let lxSources, !lxSources.sources.isEmpty {
                Section {
                    ForEach(lxSources.sources) { source in
                        row(id: lxID(source), title: source.info.name,
                            value: L.string(source.enabled
                                ? "sources.manage.on" : "sources.manage.off"))
                    }
                } header: { Text(L.string("lx.title109")) }
                .settingsGlassRows(store: settingsStore)
            }
            if let extSources, !extSources.extensions.isEmpty {
                Section {
                    ForEach(extSources.extensions) { ext in
                        row(id: extID(ext), title: ext.name,
                            value: L.string(ext.enabled
                                ? "sources.manage.on" : "sources.manage.off"))
                    }
                } header: { Text(L.string("ext.title")) }
                .settingsGlassRows(store: settingsStore)
            }

            Section {
                if mode == .remove {
                    Button(role: .destructive) {
                        confirmsRemoval = true
                    } label: {
                        Label(String(format: L.string("sources.batch.removeCount"),
                                     count),
                              systemImage: "trash")
                    }
                    .disabled(count == 0)
                } else {
                    Button { turn(false) } label: {
                        Label(String(format: L.string("sources.batch.turnOffCount"),
                                     count),
                              systemImage: "pause.circle")
                    }
                    .disabled(count == 0)
                    Button { turn(true) } label: {
                        Label(String(format: L.string("sources.batch.turnOnCount"),
                                     count),
                              systemImage: "play.circle")
                    }
                    .disabled(count == 0)
                }
            }
            .settingsGlassRows(store: settingsStore)
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(L.string(mode == .remove
            ? "sources.manage.removeBatch" : "sources.manage.turnBatch"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(String(format: L.string("sources.batch.removeConfirm"), count),
               isPresented: $confirmsRemoval) {
            Button(L.string("plugin.sources.remove"), role: .destructive) {
                remove()
            }
            Button(L.string("sources.cancel"), role: .cancel) {}
        }
    }

    private func row(id: String, title: String, value: String) -> some View {
        let selected = selection.contains(id)
        return Button {
            if selected { selection.remove(id) } else { selection.insert(id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected
                        ? AnyShapeStyle(mode == .remove ? Color.red : accent)
                        : AnyShapeStyle(.secondary))
                Text(title).lineLimit(1).foregroundStyle(.primary)
                Spacer(minLength: 6)
                Text(value).lineLimit(1).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("settings.subscription." + id)
    }

    private func turn(_ enabled: Bool) {
        let chosen = selection
        for channel in channels where chosen.contains(channelID(channel)) {
            settingsStore.setChannel(channel.id, enabled: enabled)
        }
        for entry in spiderEntries where chosen.contains(spiderID(entry)) {
            MusicSpiderMarks.set(enabled ? .music : .video, for: entry.id)
        }
        subscription.refreshSpiderRegistry()
        marksRevision += 1
        Task {
            if let lxSources {
                for source in lxSources.sources
                where chosen.contains(lxID(source)) {
                    await lxSources.setEnabled(source, enabled: enabled)
                }
            }
            if let extSources {
                for ext in extSources.extensions
                where chosen.contains(extID(ext)) {
                    await extSources.setEnabled(ext, enabled: enabled)
                }
            }
        }
    }

    private func remove() {
        let chosen = selection
        for entry in markedSpiders where chosen.contains(spiderID(entry)) {
            MusicSpiderMarks.set(.automatic, for: entry.id)
        }
        subscription.refreshSpiderRegistry()
        Task {
            if let lxSources {
                for source in lxSources.sources
                where chosen.contains(lxID(source)) {
                    await lxSources.remove(source)
                }
            }
            if let extSources {
                for ext in extSources.extensions
                where chosen.contains(extID(ext)) {
                    await extSources.remove(ext)
                }
            }
            dismiss()
        }
    }
}



/// Add a Source (Yingxia AddSourceSheet,
/// SourcesLibraryView.swift:2319-2558), music kinds only:
/// paste a link (official source tried first, then LX, then
/// extension), add from
/// file, media server, local folder.
struct AlohaAddSourceSheet: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    let ownModel: MusicOwnModel?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var text = ""
    @State private var choosesFile = false
    @State private var choosesFolder = false
    @State private var server: MusicServerDraft?
    @State private var failure: String?
    @State private var adding = false
    // Yingxia AddSourceSheet :2329 (60fd2500).
    @State private var detent = PresentationDetent.medium

    private var links: [String] {
        text.split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
    }
    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    pasteBox
                    if links.isEmpty {
                        Text(L.string("sources.add.hint"))
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(String(format: L.string("sources.add.found"), links.count))
                                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(links, id: \.self) { link in
                                HStack(spacing: 12) {
                                    Image(systemName: "link").font(.body).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(URL(string: link)?.host() ?? link)
                                            .font(.subheadline.weight(.semibold)).lineLimit(1)
                                        Text(link).font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                }
                            }
                        }
                    }
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(action: add) {
                        HStack(spacing: 8) {
                            if adding { ProgressView().controlSize(.small) }
                            Text(adding ? L.string("sources.add.importing") : L.string("sources.add.confirm"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .disabled(adding || links.isEmpty)
                    .accessibilityIdentifier("sources.add.confirm")
                    otherWays.padding(.top, 6)
                }
                .padding(.horizontal, 20).padding(.vertical, 20)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
                .animation(.smooth(duration: 0.25), value: links)
            }
            .scrollDismissesKeyboard(.interactively)
            .background {
                ThemeCanvas(palette: settingsStore.settings.themePalette,
                            dark: colorScheme == .dark).ignoresSafeArea()
            }
            .navigationTitle(L.string("sources.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("sources.cancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .onAppear {
            // No keyboard on open (Jack 2026-12-14); tap the
            // paste box to type. Yingxia autofocuses when
            // empty (AddSourceSheet onAppear, SourcesLibraryView
            // :2206-2214) — overridden here.
            #if DEBUG
            // `-qaAddSheetFull 1`: the sheet at full height
            // (Yingxia :2390-2393).
            if UserDefaults.standard.bool(forKey: "qaAddSheetFull") { detent = .large }
            #endif
        }
        .fileImporter(isPresented: $choosesFile,
                      allowedContentTypes: [.javaScript, .plainText, .data]) { result in
            Task { await addFile(result) }
        }
        .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do { try ownModel?.addFolder(url); dismiss() }
                catch { failure = error.localizedDescription }
            case .failure(let error): failure = error.localizedDescription
            }
        }
        .sheet(item: $server) { MusicServerEditor(draft: $0, settingsStore: settingsStore) }
    }

    @Environment(\.colorScheme) private var colorScheme

    private var pasteBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(L.string("sources.add.paste"), text: $text,
                      prompt: Text(L.string("sources.add.pastePrompt")), axis: .vertical)
                .lineLimit(4...10)
                .textFieldStyle(.plain)
                .font(.body)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focused)
                .onSubmit(add)
                .accessibilityIdentifier("sources.add.address")
            HStack {
                Spacer(minLength: 0)
                if text.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { text = pasted }
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                } else {
                    Button { text = ""; failure = nil } label: {
                        Label(L.string("sources.clear"), systemImage: "xmark.circle")
                    }
                    .buttonStyle(.plain).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        }
    }

    /// The other ways to add, as rows of one card under the
    /// Add button (Yingxia SourcesLibraryView.swift:
    /// 2494-2534, 60fd2500: the row of small grey links read
    /// poorly and cut its titles short). Yingxia's LAN /
    /// Live Plugins / Encrypt a Script rows have no Aloha
    /// counterpart and are dropped (stated gap); Aloha's
    /// local-folder way keeps its place as a row. Folder
    /// tint blue as Yingxia's folder glyph
    /// (CollectionCard :1854-1878, k-folder-blue/.blue).
    private var otherWays: some View {
        VStack(alignment: .leading, spacing: 10) {
            AlohaAddSheetCard {
                Button { choosesFile = true } label: {
                    AlohaAddSheetRow(symbol: "doc.badge.plus", tint: .orange,
                                     title: L.string("lx.addFromFile109"), opensPage: false)
                }
                .disabled(adding)
                .accessibilityIdentifier("sources.add.file")
                AlohaAddSheetDivider()
                Button { server = MusicServerDraft() } label: {
                    AlohaAddSheetRow(symbol: "server.rack", tint: .blue,
                                     title: L.string("own.addServer"), opensPage: false)
                }
                .accessibilityIdentifier("sources.add.server")
                AlohaAddSheetDivider()
                Button { choosesFolder = true } label: {
                    AlohaAddSheetRow(symbol: "folder.badge.plus", tint: .blue,
                                     title: L.string("own.addFolder"), opensPage: false)
                }
                .disabled(ownModel == nil)
                .accessibilityIdentifier("sources.add.folder")
            }
        }
        .buttonStyle(AlohaAddSheetRowStyle())
    }

    private func add() {
        guard !adding, !links.isEmpty else { return }
        let pending = links
        adding = true; failure = nil
        Task {
            var failed: [String] = []
            var reason: String?
            for link in pending {
                if await addLink(link) == false {
                    failed.append(link)
                    reason = failure
                }
            }
            adding = false
            if failed.isEmpty {
                dismiss()
            } else {
                text = failed.joined(separator: "\n")
                failure = reason ?? L.string("sources.add.failed")
            }
        }
    }

    /// Official source first (a subscription document with
    /// `yingxiaMusic` — nothing is built in until the listener
    /// adds it, Jack 2026-12-12), then LX, then extension
    /// (Yingxia works out the kind when adding,
    /// AddSourceSheet :2101-2105).
    private func addLink(_ link: String) async -> Bool {
        if let url = URL(string: link) {
            do { try await subscription.addOfficialSource(url); return true }
            catch { failure = error.localizedDescription }
        }
        if let lxSources {
            do { _ = try await lxSources.importFromURL(link); return true }
            catch { failure = error.localizedDescription }
        }
        if let extSources {
            do { _ = try await extSources.importFromURL(link); return true }
            catch { failure = error.localizedDescription }
        }
        return false
    }

    private func addFile(_ result: Result<URL, Error>) async {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                if let lxSources {
                    do { _ = try await lxSources.importFileData(data, fileName: url.lastPathComponent); dismiss(); return }
                    catch { failure = error.localizedDescription }
                }
                if let extSources {
                    _ = try await extSources.importFileData(data, fileName: url.lastPathComponent)
                    dismiss(); return
                }
                failure = L.string("sources.add.failed")
            } catch {
                failure = error.localizedDescription
            }
        case .failure(let error):
            failure = error.localizedDescription
        }
    }
}

/// A card of rows in Add a Source, drawn as the paste box
/// above it is (Yingxia `AddSheetCard`,
/// SourcesLibraryView.swift:2605-2613).
private struct AlohaAddSheetCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// One way to add: its icon on a small tile (as Settings
/// rows have), its title in full, and a chevron when it
/// opens a page of its own (Yingxia `AddSheetRow`
/// :2617-2640; iPhone/iPad 50pt, the Mac 40pt form does
/// not apply). The tile is Aloha's `SettingsIconTile`
/// (Kubai artwork per icon style, else SF Symbol), the
/// counterpart of Yingxia's `SettingsIcon`; title stays
/// primary, theme colour accents nothing here.
private struct AlohaAddSheetRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let opensPage: Bool
    var body: some View {
        HStack(spacing: 12) {
            SettingsIconTile(symbol: symbol, tint: tint)
            Text(title).font(.body).foregroundStyle(.primary)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if opensPage {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The line between two rows, starting under the titles as
/// in a grouped list (Yingxia `AddSheetDivider`
/// :2645-2652; icon 30 on iPhone/iPad).
private struct AlohaAddSheetDivider: View {
    var body: some View { Divider().padding(.leading, 14 + 30 + 12) }
}

/// A row lights up while pressed, as a list row does; a
/// disabled row fades (Yingxia `AddSheetRowStyle`
/// :2655-2663).
private struct AlohaAddSheetRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.08 : 0))
            .opacity(enabled ? 1 : 0.45)
    }
}

/// A source link copied in another app is added when the
/// Sources page shows it (Yingxia
/// `ClipboardSubscriptions`, SourcesLibraryView.swift:
/// 2888-2987, #6070): as the page appears, or as the app
/// comes back while the page is on screen, never on other
/// screens. Only a link that loads as something Add a
/// Source accepts is added (official source, LX, then
/// extension — the sheet's order); one already added, or
/// tried before, is left alone, and one copied item is
/// looked at once. Asking whether the clipboard holds a
/// link shows no paste prompt; the link is read only when
/// there is one. A copied Telegram link is a chat being
/// shared and is never added (#6652; hosts per
/// TelegramSource.swift:23 — Aloha has no Telegram source
/// or endpoint-proxy form, so the host check is the whole
/// exclusion, stated adaptation).
private struct AlohaClipboardSources: ViewModifier {
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    let extSources: ExtLibraryStore?
    @Environment(\.scenePhase) private var scenePhase
    /// The page is on screen, not under a pushed page or in another tab.
    @State private var showing = false

    /// The clipboard's change count last looked at.
    @MainActor private static var seenChange: Int?
    /// Links already tried, kept across launches so the same copied link is never added twice.
    private static let triedKey = "sources.clipboardLinksTried"

    func body(content: Content) -> some View {
        content
            .onAppear { showing = true; Task { await check() } }
            .onDisappear { showing = false }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, showing { Task { await check() } }
            }
    }

    @MainActor private func check() async {
        guard let link = await Self.copiedLink(), let url = URL(string: link),
              !["t.me", "telegram.me", "telegram.dog", "www.t.me"]
                .contains(url.host()?.lowercased() ?? "") else { return }
        let tried = UserDefaults.standard.stringArray(forKey: Self.triedKey) ?? []
        guard !tried.contains(link),
              subscription.officialSourceURL?.absoluteString != link,
              !(lxSources?.sources.contains(where: { $0.origin == link }) ?? false),
              !(extSources?.extensions.contains(where: { $0.origin == link }) ?? false)
        else { return }
        UserDefaults.standard.set(Array((tried + [link]).suffix(50)), forKey: Self.triedKey)
        // A link that loads as nothing Add a Source accepts
        // (a web page, say) is passed over without a word.
        if (try? await subscription.addOfficialSource(url)) != nil { return }
        if let lxSources, (try? await lxSources.importFromURL(link)) != nil { return }
        if let extSources { _ = try? await extSources.importFromURL(link) }
    }

    /// The http(s) link the clipboard holds, once per copied item; nil when it holds none.
    @MainActor private static func copiedLink() async -> String? {
        #if DEBUG
        // QA: `-qaClipboardLink <text>` stands in for the clipboard once per launch, since a simulator's clipboard
        // follows the Mac's.
        if let text = UserDefaults.standard.string(forKey: "qaClipboardLink") {
            guard seenChange == nil else { return nil }
            seenChange = 0
            return firstLink(text)
        }
        #endif
        // Read away from the main thread: reading the clipboard waits on the system, and on the viewer's answer to the
        // paste prompt, which MetricKit reported as main-thread hangs here (b2865baab665).
        let seen = seenChange
        guard let board = await Task.detached(priority: .userInitiated, operation: { readBoard(after: seen) }).value,
              board.change != seenChange else { return nil }
        seenChange = board.change
        if board.hasURLs { return board.url.flatMap(firstLink) }
        guard board.hasStrings, await hasWebLink() else { return nil }
        return await Task.detached(priority: .userInitiated, operation: { UIPasteboard.general.string }).value.flatMap(firstLink)
    }

    /// The clipboard's change count and, when it holds a link, that link (read, so the paste prompt may show); nil when it
    /// hasn't changed since `seen`.
    nonisolated private static func readBoard(after seen: Int?) -> (change: Int, hasURLs: Bool, url: String?, hasStrings: Bool)? {
        let board = UIPasteboard.general
        let change = board.changeCount
        guard change != seen else { return nil }
        if board.hasURLs { return (change, true, board.url?.absoluteString, false) }
        return (change, false, nil, board.hasStrings)
    }

    /// Whether the clipboard's text looks like a web link, asked without reading it (so without a prompt).
    nonisolated private static func hasWebLink() async -> Bool {
        await withCheckedContinuation { continuation in
            UIPasteboard.general.detectPatterns(for: [\UIPasteboard.DetectedValues.probableWebURL]) { @Sendable result in
                let found = (try? result.get())?.contains(\UIPasteboard.DetectedValues.probableWebURL) ?? false
                continuation.resume(returning: found)
            }
        }
    }

    nonisolated private static func firstLink(_ text: String) -> String? {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
            .first { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
    }
}

/// 推荐音源 detail, whole page against Yingxia
/// `MusicChannelsSection` (App/MusicChannelsPage.swift:9-58)
/// on the `MusicSourcesPage` shell
/// (App/MusicOwnSettings.swift:337-376; kind title/icon/
/// tint/subtitle/symbol :262-335): empty state, else the
/// Play Order link (`MusicPlayOrderLink`,
/// App/MusicSearchOrderView.swift:315-325) then the
/// channels in "Order of Use" (`MusicOrderSection`
/// channelsOnly, :156-207), each row opening the channel's
/// page (`MusicChannelDetail`, MusicChannelsPage.swift:
/// 97-152). Aloha's plugin architecture adds what Yingxia
/// does not have — 使用此音源 / 地址 / 更新 / 移除 for the
/// installed 映匣 plugin or added address — after the
/// Yingxia content, never before it. The use toggle is the
/// account-card switch (`aloha-original` aggregate guest
/// state); removing clears only the subscription/channels
/// (`removeOfficialSource`), user data stays.
/// Yingxia's per-channel "Use Even If Lossy"
/// pin/context/group (MusicSearchOrderView.swift:174,
/// 177-180; MusicChannelsPage.swift:122): the mark is
/// stored as `channel:<id>` and handed to the 映匣 plugin
/// at resolve time, which stops at a marked channel's
/// lossy stream and keeps looking past an unmarked one.
struct AlohaOfficialSourcePage: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    @ObservedObject private var pluginManager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @Environment(\.dismiss) private var dismiss
    @State private var updating = false
    @State private var updateMessage: String?
    @State private var confirmingRemove = false

    private var languageCode: String { AppLanguage.resolvedLanguage() }
    private var channels: [CloudChannel] { subscription.displayListing.channels }

    /// Card use state: no-auth source, on by default,
    /// explicit off persisted (see `AlohaAggregateMode`).
    private var isOn: Bool {
        aggregate.isUsingGuest("aloha-original", noAuth: true)
    }

    /// The address the listener added; with none added, the
    /// installed 映匣 plugin's own declared source document
    /// address (manifest `sources[].address`), so the 地址
    /// row shows the URL like an LX source page. The address
    /// is the plugin's own, never hardcoded here (Jack
    /// 2026-12-14: nothing built in); older plugin builds
    /// without the declaration fall back to the plugin name.
    private var address: String {
        if let added = subscription.officialSourceURL {
            return added.absoluteString
        }
        let manifest = pluginManager.plugin("aloha-channels")?.manifest
        if let declared = manifest?.sources
            .first(where: { $0.id == "aloha-original" })?.address,
           !declared.isEmpty {
            return declared
        }
        return manifest?.name.localized ?? L.string("sources.official")
    }

    /// Platforms the channels play, empty parts dropped
    /// (footer under 使用此音源, as before).
    private var detail: String {
        let played = Set(channels.flatMap(\.platforms))
        return MusicPlatform.allCases
            .filter { played.contains($0) }
            .map { L.platformName($0) }
            .joined(separator: ", ")
    }

    /// Nothing to manage yet: no added address and no
    /// installed 映匣 plugin.
    private var hasSource: Bool {
        subscription.officialSourceURL != nil
            || pluginManager.officialSourcePluginInstalled
    }

    /// HYW key field while the plugin is installed but its
    /// listing carries no `hyw` channel (feeds plugin
    /// storage `hywKey` at resolve time); with the channel
    /// listed, the key lives on its channel page instead.
    private var showsHYWFallback: Bool {
        pluginManager.plugin("aloha-channels") != nil
            && !channels.contains { $0.id == "hyw" }
    }

    var body: some View {
        Form {
            if channels.isEmpty {
                // Yingxia MusicChannelsPage.swift:23-32.
                Section {
                    if subscription.pluginChannelsLoading {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, 18)
                    } else {
                        AlohaMusicSourceEmptyState(
                            artwork: "k-radio-tower-coral", tint: .orange,
                            title: L.string("sources.recommended.empty"),
                            message: L.string("sources.recommended.empty.note"))
                    }
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            } else {
                // Yingxia MusicChannelsPage.swift:37-41.
                Section {
                    AlohaPreservedSettingsLink(id: "recommended-play-order") {
                        Form {
                            AlohaPlayOrderSection(
                                settingsStore: settingsStore,
                                subscription: subscription,
                                lxSources: lxSources)
                        }
                        .settingsGlassPage(store: settingsStore)
                        .environment(\.editMode, .constant(.active))
                        .navigationTitle(L.string("sources.playOrder.title"))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        SettingsFormLabel(
                            symbol: "arrow.up.arrow.down", tint: .indigo,
                            title: L.string("sources.recommended.changeOrder"),
                            titleColor: .primary)
                    }
                    .accessibilityIdentifier("music.playOrder.open")
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    ForEach(channels, id: \.self) { channel in
                        channelRow(channel)
                            .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
                            .accessibilityIdentifier("music.searchOrder." + channel.id)
                    }
                } header: {
                    Text(L.string("sources.playOrder.sectionTitle"))
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }

            if showsHYWFallback {
                Section {
                    TextField(L.string("sources.recommended.hywKey"), text: Binding(
                        get: { settingsStore.settings.hywKey },
                        set: {
                            settingsStore.settings.hywKey = $0
                            settingsStore.settings.channelKeys["hyw"] = $0
                        }))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("music.channel.key")
                } header: {
                    Text(L.string("sources.recommended.key"))
                } footer: {
                    if settingsStore.settings.hywKey.isEmpty {
                        Text(L.string("sources.recommended.keyFooter"))
                    }
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }

            if hasSource {
                Section {
                    Toggle(isOn: Binding(
                        get: { isOn },
                        set: { aggregate.setUsingGuest(["aloha-original"], on: $0) }
                    )) {
                        SettingsFormLabel(symbol: "music.note",
                                          tint: isOn ? settingsStore.settings.themeAccent : .gray,
                                          title: L.string("lx.useThisSource"),
                                          titleColor: .primary)
                    }
                    .accessibilityIdentifier("sources.official.use")
                } footer: {
                    if !detail.isEmpty { Text(detail) }
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    LabeledContent {
                        Text(address)
                            .lineLimit(3)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                    } label: {
                        SettingsFormLabel(symbol: "link", tint: settingsStore.settings.themeAccent,
                                          title: L.string("lx.address"),
                                          titleColor: .primary)
                    }
                    Button {
                        Task { await update() }
                    } label: {
                        SettingsActionLabel(symbol: "arrow.clockwise", tint: settingsStore.settings.themeAccent,
                                            title: L.string("lx.updateSource"),
                                            busy: updating,
                                            titleColor: .primary)
                    }
                    .disabled(updating)
                    .accessibilityIdentifier("sources.official.update")
                } footer: {
                    if let updateMessage { Text(updateMessage) }
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    Button(role: .destructive) {
                        confirmingRemove = true
                    } label: {
                        SettingsFormLabel(symbol: "trash", tint: .red,
                                          title: L.string("lx.removeThisSource"),
                                          titleColor: .red)
                    }
                    .accessibilityIdentifier("sources.official.remove")
                } footer: {
                    Text(L.string("sources.official.footer"))
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }
        }
        .settingsGlassPage(store: settingsStore)
        .task { await subscription.loadPluginChannels() }
        .navigationTitle(L.string("sources.recommended.title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            String(format: L.string("lx.removeConfirm"),
                   L.string("sources.official")),
            isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(L.string("lx.delete"), role: .destructive) {
                subscription.removeOfficialSource()
                dismiss()
            }
        }
    }

    /// One channel row, Yingxia `MusicOrderRow`
    /// (App/MusicSearchOrderView.swift:210-254) channelsOnly:
    /// 32pt monogram, name over catalog tags (kind tag
    /// omitted, :173), needs-key capsule first, switch at
    /// the trailing edge, no grab handle, no reorder. A tap
    /// on the label opens the channel page (:224-230,38-41);
    /// the switch is the same disabledChannels set the
    /// plugin reads, so off really stops the channel.
    private func channelRow(_ channel: CloudChannel) -> some View {
        let name = channel.displayName(languageCode: languageCode)
        let tags = MusicPlatform.allCases
            .filter { channel.platforms.contains($0) }
            .map { L.platformName($0) }
        let key = channel.id == "hyw"
            ? settingsStore.settings.hywKey
            : (settingsStore.settings.channelKeys[channel.id] ?? "")
        let needsKey = channel.keyLabel(languageCode: languageCode) != nil && key.isEmpty
        let isOn = settingsStore.isChannelEnabled(channel.id)
        return HStack(spacing: 12) {
            // Chevron before the switch (Jack 2026-12-17):
            // Yingxia's row (App/MusicSearchOrderView.swift:
            // 211-254) has none; style is Yingxia's settings
            // row chevron (App/SettingsView.swift:1250,
            // footnote semibold tertiary), drawn by
            // AlohaPreservedSettingsLink. Tap opens detail,
            // the switch beside it only toggles.
            AlohaPreservedSettingsLink(id: "official-channel-" + channel.id) {
                AlohaRecommendedChannelPage(settingsStore: settingsStore,
                                            subscription: subscription,
                                            channelID: channel.id)
            } label: {
                HStack(spacing: 12) {
                    AlohaMonogramIcon(seed: name, label: AlohaSourceLabel(name),
                                      size: 32,
                                      indigo: settingsStore.settings.themeIndigo,
                                      amber: settingsStore.settings.themeAmber)
                        .saturation(0.78)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(name).font(.body.weight(.semibold))
                                .foregroundStyle(.primary).lineLimit(1)
                            if settingsStore.settings.isLossyFirst("channel:" + channel.id) {
                                AlohaLossyFirst.Pin()
                            }
                        }
                        AlohaPlayOrderTags(tags: tags, needsKey: needsKey)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .opacity(isOn ? 1 : 0.5)
                .contentShape(Rectangle())
            }
            .accessibilityHint(L.string("sources.recommended.opensPage"))
            Toggle(name, isOn: Binding(
                get: { settingsStore.isChannelEnabled(channel.id) },
                set: { settingsStore.setChannel(channel.id, enabled: $0) }))
                .labelsHidden()
                .fixedSize()
        }
        .frame(minHeight: 44)
        .contextMenu {
            AlohaLossyFirst.MenuItem(id: "channel:" + channel.id, store: settingsStore)
        }
    }

    /// 更新音源, like LX: re-fetch the source document
    /// (added address, else the plugin's channels) and
    /// report updated / already latest / failed.
    private func update() async {
        updating = true
        defer { updating = false }
        let before = channels
        if let official = subscription.officialSourceURL {
            do {
                try await subscription.addOfficialSource(official)
            } catch {
                updateMessage = L.string("lx.update.failed")
                return
            }
        } else {
            await subscription.loadPluginChannels()
            guard !channels.isEmpty else {
                updateMessage = L.string("lx.update.failed")
                return
            }
        }
        let changed = channels != before
        updateMessage = String(format: L.string(changed ? "lx.update.done" : "lx.update.unchanged"),
                               L.string("sources.official"))
    }
}

/// One channel's page, Yingxia `MusicChannelDetail`
/// (App/MusicChannelsPage.swift:97-152): header
/// (`MusicSourceHeader`, App/MusicSourcePages.swift:
/// 507-525), Catalogs, Use This Channel, Key, About
/// (credit, budget, subscription notes naming it).
/// Lossy-first group after Use This Channel, before Key
/// (MusicChannelsPage.swift:122).
struct AlohaRecommendedChannelPage: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let channelID: String

    private var languageCode: String { AppLanguage.resolvedLanguage() }
    private var channel: CloudChannel? {
        subscription.displayListing.channels.first { $0.id == channelID }
    }

    var body: some View {
        Form {
            if let channel {
                let name = channel.displayName(languageCode: languageCode)
                Section {
                    VStack(spacing: 8) {
                        AlohaMonogramIcon(seed: name, label: AlohaSourceLabel(name),
                                          size: 72,
                                          indigo: settingsStore.settings.themeIndigo,
                                          amber: settingsStore.settings.themeAmber)
                        Text(name).font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.center)
                        Text(L.string("sources.recommended.title"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        let summary = channel.detail(languageCode: languageCode)
                        if !summary.isEmpty {
                            Text(summary).font(.footnote).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    ForEach(MusicPlatform.allCases.filter { channel.platforms.contains($0) },
                            id: \.self) { platform in
                        SettingsFormLabel(symbol: "music.note.list", tint: .orange,
                                          title: L.platformName(platform),
                                          titleColor: .primary)
                    }
                } header: {
                    Text(L.string("sources.recommended.catalogs"))
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    Toggle(isOn: Binding(
                        get: { settingsStore.isChannelEnabled(channel.id) },
                        set: { settingsStore.setChannel(channel.id, enabled: $0) })) {
                        SettingsFormLabel(symbol: "power", tint: .green,
                                          title: L.string("sources.recommended.useChannel"),
                                          titleColor: .primary)
                    }
                    .accessibilityIdentifier("music.channel.enabled")
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                AlohaLossyFirst.SourceGroup(id: "channel:" + channel.id, store: settingsStore)
                    .settingsGlassRows(store: settingsStore, glow: true)

                if let label = channel.keyLabel(languageCode: languageCode) {
                    Section {
                        TextField(label, text: Binding(
                            get: {
                                channel.id == "hyw"
                                    ? settingsStore.settings.hywKey
                                    : (settingsStore.settings.channelKeys[channel.id] ?? "")
                            },
                            set: {
                                settingsStore.settings.channelKeys[channel.id] = $0
                                if channel.id == "hyw" {
                                    settingsStore.settings.hywKey = $0
                                }
                            }))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .accessibilityIdentifier("music.channel.key")
                    } header: {
                        Text(L.string("sources.recommended.key"))
                    } footer: {
                        let key = channel.id == "hyw"
                            ? settingsStore.settings.hywKey
                            : (settingsStore.settings.channelKeys[channel.id] ?? "")
                        if key.isEmpty {
                            Text(L.string("sources.recommended.keyFooter"))
                        }
                    }
                    .settingsGlassRows(store: settingsStore, glow: true)
                }

                let about = aboutLines(channel, name: name)
                if !about.isEmpty {
                    Section {
                        ForEach(about, id: \.self) { line in
                            Text(line).font(.footnote).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    } header: {
                        Text(L.string("sources.recommended.about"))
                    }
                    .settingsGlassRows(store: settingsStore, glow: true)
                }
            }
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(channel?.displayName(languageCode: languageCode)
                         ?? L.string("sources.recommended.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Credit, the request limit and the subscription's
    /// notes about it (MusicChannelsPage.swift:145-151).
    private func aboutLines(_ channel: CloudChannel, name: String) -> [String] {
        var lines: [String] = []
        if let credit = channel.credit(languageCode: languageCode), !credit.isEmpty {
            lines.append(credit)
        }
        if let budget = channel.budget {
            lines.append(String(format: L.string("sources.recommended.budget"), budget))
        }
        lines += subscription.displayListing.notes(languageCode: languageCode)
            .filter { $0.localizedCaseInsensitiveContains(name) }
        return lines
    }
}

/// Yingxia `LoadingAnimationSettingsView`
/// (App/DotPatterns.swift:530-670), iOS form: Style picker,
/// the nine patterns as live previews (tile 100x66, shrink
/// 0.4, grid adaptive spacing 12/14), tuning sliders per
/// pattern with Reset. Reveal picker omitted: Aloha's wait
/// field has no video reveal to choose (HeroDots header) —
/// stated gap, no dead row. Pattern choice/tuning/style are
/// live: `NowPlayingWait` reads `DotPattern.current`,
/// `DotTuning.current` and `LoadingStyle.isClassic`.
struct AlohaLoadingAnimationView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @AppStorage(DotPattern.key) private var pattern = DotPattern.standard.rawValue
    @AppStorage(DotTuning.key) private var tunings = ""
    @AppStorage(LoadingStyle.key) private var style = LoadingStyle.dots.rawValue

    private static let tile = CGSize(width: 100, height: 66)
    private static let shrink: CGFloat = 0.4
    private var chosen: DotPattern { DotPattern(rawValue: pattern) ?? .standard }

    var body: some View {
        Form {
            Group {
                Section {
                    Picker(selection: $style) {
                        ForEach(LoadingStyle.allCases) { Text($0.title).tag($0.rawValue) }
                    } label: {
                        SettingsFormLabel(symbol: "circle.dotted", tint: .indigo,
                                          title: L.string("settings.loading.style"))
                    }
                    .accessibilityIdentifier("settings.loadingStyle")
                } footer: {
                    Text(L.string("settings.loading.styleNote"))
                }
                if style != LoadingStyle.classic.rawValue {
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.tile.width), spacing: 12)], spacing: 14) {
                            ForEach(DotPattern.allCases) { item in
                                Button { pattern = item.rawValue } label: { tile(item) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(item.title)
                                    .accessibilityAddTraits(item == chosen ? .isSelected : [])
                                    .accessibilityIdentifier("settings.loadingPattern.\(item.rawValue)")
                            }
                        }
                        .padding(.vertical, 8)
                    } header: {
                        Text(L.string("settings.loading.pattern"))
                    } footer: {
                        Text(L.string("settings.loading.patternNote"))
                    }
                    Section {
                        ForEach(DotTuning.Knob.allCases) { knob in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(knob.title)
                                    Spacer()
                                    Text(knob.format(value(knob).wrappedValue))
                                        .foregroundStyle(.secondary).monospacedDigit()
                                }
                                Slider(value: value(knob), in: knob.range, step: knob.step)
                                    .accessibilityIdentifier("settings.loadingTuning.\(knob.rawValue)")
                            }
                        }
                        if DotTuning.saved(chosen, in: tunings) != DotTuning.standard(chosen) {
                            Button(L.string("settings.loading.reset")) {
                                tunings = DotTuning.storing(nil, for: chosen, in: tunings)
                            }
                            .accessibilityIdentifier("settings.loadingTuning.reset")
                        }
                    } header: {
                        Text(chosen.title)
                    } footer: {
                        Text(L.string("settings.loading.tuningNote"))
                    }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("settings.loadingAnimation.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func value(_ knob: DotTuning.Knob) -> Binding<Double> {
        Binding(get: { DotTuning.saved(chosen, in: tunings)[knob] }, set: { value in
            var tuning = DotTuning.saved(chosen, in: tunings)
            tuning[knob] = value
            tunings = DotTuning.storing(tuning, for: chosen, in: tunings)
        })
    }

    private func tile(_ item: DotPattern) -> some View {
        let selected = item == chosen
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                shape.fill(Color(red: 0.055, green: 0.055, blue: 0.06))
                BreathingField(pattern: item, tuning: DotTuning.saved(item, in: tunings),
                               shrink: Self.shrink, rate: 30).padding(5)
            }
            .frame(height: Self.tile.height)
            .overlay {
                shape.strokeBorder(selected ? Color.white.opacity(0.9) : Color.white.opacity(0.08),
                                   lineWidth: selected ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white).padding(6)
                }
            }
            Text(item.title).font(.caption.weight(.semibold)).lineLimit(1)
        }
        .frame(minWidth: Self.tile.width)
        .contentShape(Rectangle())
    }
}


// MARK: - About + update prompt (Coda port, Jack 2026-12-15)
//
// Coda `AboutView.swift:1-260` (Wow-CaiCai/Coda 0.1.7):
// AboutSections header/version/build/developer, update rows
// (:63-89), link rows, licenses page (:166-260) and the
// disclaimer row; `AppAboutInfo.swift:1-58` for the facts,
// `IOSUpdater.swift:1-290` + `ReleaseChecker.swift:1-55` for
// the new-version sheet, mounted at the root with a launch
// auto-check (`IOSMainWindow.swift:810,896-905`), the toggle
// defaulting on (`SettingsManager.swift:419-424,546`).
// Aloha adaptations: repository iSkyJIE/AlohaMusic (the
// manifest updateURL already points at its releases/latest),
// theme accent instead of Coda Theme.accent (colour-theme
// premise), glass settings rows, five-language strings, and
// 映匣 + Coda added at the head of 本仓库中集成或改编的代码
// 与资源 (Jack 2026-12-15). Coda's Telegram community row is
// dropped — that group is Coda's, not Aloha's (gap stated).

enum AlohaAboutInfo {
    static let repository = "iSkyJIE/AlohaMusic"
    static var version: String {
        #if ALOHA_APP
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        #else
        // Keep in sync with AlohaModule's manifest version.
        "1.0.142"
        #endif
    }
    static var build: String {
        #if ALOHA_APP
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        #else
        Bundle(for: AlohaModule.self).infoDictionary?["CFBundleVersion"] as? String ?? "—"
        #endif
    }
    static var repositoryURL: URL? { URL(string: "https://github.com/\(repository)") }
    static var issuesURL: URL? { repositoryURL?.appendingPathComponent("issues") }
    static var releasesURL: URL? { repositoryURL?.appendingPathComponent("releases") }
    static var websiteURL: URL? { URL(string: "https://iskyJIE.github.io/AlohaMusic/".lowercased()) }
    static func displayAddress(_ url: URL) -> String {
        var text = (url.host ?? "") + url.path
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }
}

/// Coda `ReleaseChecker` (ReleaseChecker.swift:5-55), Aloha repo.
enum AlohaReleaseChecker {
    struct Release {
        let version: String
        let url: URL
        let ipaURL: URL?
    }
    static var currentVersion: String { AlohaAboutInfo.version }
    static func latest() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(AlohaAboutInfo.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { throw AlohaUpdateError.noRelease }
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let html = obj["html_url"] as? String, let url = URL(string: html)
        else { throw URLError(.cannotParseResponse) }
        let assets = obj["assets"] as? [[String: Any]] ?? []
        let ipa = assets.first { ($0["name"] as? String)?.lowercased().hasSuffix(".ipa") == true }
        let ipaURL = (ipa?["browser_download_url"] as? String).flatMap(URL.init)
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
                       url: url, ipaURL: ipaURL)
    }
    static func isNewer(_ remote: String, than local: String) -> Bool {
        let a = remote.split(separator: ".").map { Int($0) ?? 0 }
        let b = local.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

enum AlohaUpdateError: LocalizedError {
    case noRelease, installLink, trollStore
    var errorDescription: String? {
        switch self {
        case .noRelease: return L.string("about.update.noRelease")
        case .installLink: return L.string("about.update.installLinkFailed")
        case .trollStore: return L.string("about.update.trollStoreFailed")
        }
    }
}

/// Coda `IOSUpdater` (IOSUpdater.swift:14-175): launch/manual
/// check, new-version sheet, TrollStore hand-off, IPA download
/// with progress ring, share to a signing tool.
@MainActor
final class AlohaUpdater: NSObject, ObservableObject {
    static let shared = AlohaUpdater()
    enum Phase {
        case idle, checking, upToDate
        case available(AlohaReleaseChecker.Release)
        case downloading(Double)
        case readyToInstall(URL)
        case handedOff
        case failed(String)
    }
    @Published var phase: Phase = .idle
    @Published var showSheet = false
    private var downloadTask: URLSessionDownloadTask?
    private var progressContinuation: CheckedContinuation<URL, Error>?
    nonisolated(unsafe) private var pendingDownloadFilename = "Aloha.ipa"
    private var didAutoCheck = false

    /// Launch auto-check (Coda IOSMainWindow.swift:896-898),
    /// once per launch even if the plugin root reappears.
    func autoCheckIfEnabled() {
        guard !didAutoCheck else { return }
        didAutoCheck = true
        let enabled = UserDefaults.standard.object(forKey: "aloha.autoCheckUpdates") as? Bool ?? true
        if enabled { check(interactive: false) }
    }

    func check(interactive: Bool) {
        phase = .checking
        if interactive { showSheet = true }
        Task {
            do {
                let latest = try await AlohaReleaseChecker.latest()
                if AlohaReleaseChecker.isNewer(latest.version, than: AlohaReleaseChecker.currentVersion) {
                    phase = .available(latest)
                    showSheet = true
                } else {
                    phase = .upToDate
                    if !interactive { showSheet = false }
                }
            } catch {
                phase = .failed(error.localizedDescription)
                if !interactive { showSheet = false }
            }
        }
    }

    func installViaTrollStore(_ release: AlohaReleaseChecker.Release) {
        guard let ipaURL = release.ipaURL else { openReleasePage(release); return }
        let encoded = ipaURL.absoluteString
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ipaURL.absoluteString
        guard let url = URL(string: "apple-magnifier://install?url=\(encoded)") else {
            phase = .failed(AlohaUpdateError.installLink.localizedDescription)
            return
        }
        UIApplication.shared.open(url) { [weak self] success in
            Task { @MainActor in
                self?.phase = success ? .handedOff
                    : .failed(AlohaUpdateError.trollStore.localizedDescription)
            }
        }
    }

    func download(_ release: AlohaReleaseChecker.Release) {
        guard let ipaURL = release.ipaURL else { openReleasePage(release); return }
        pendingDownloadFilename = "Aloha-\(release.version).ipa"
        phase = .downloading(0)
        Task {
            do {
                let localURL = try await downloadIPA(from: ipaURL)
                phase = .readyToInstall(localURL)
                share(localURL)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func openReleasePage(_ release: AlohaReleaseChecker.Release) {
        UIApplication.shared.open(release.url)
    }

    private func downloadIPA(from url: URL) async throws -> URL {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        return try await withCheckedThrowingContinuation { continuation in
            progressContinuation = continuation
            let task = session.downloadTask(with: url)
            downloadTask = task
            task.resume()
        }
    }

    func share(_ url: URL) {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return }
        var presenter = root
        while let next = presenter.presentedViewController { presenter = next }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                    y: presenter.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        presenter.present(activity, animated: true)
    }
}

extension AlohaUpdater: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            if case .downloading = self.phase { self.phase = .downloading(fraction) }
        }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        let dir = (try? FileManager.default.url(for: .documentDirectory,
                                                in: .userDomainMask,
                                                appropriateFor: nil,
                                                create: true))
            ?? FileManager.default.temporaryDirectory
        let dest = dir.appendingPathComponent(pendingDownloadFilename)
        try? FileManager.default.removeItem(at: dest)
        let moved = (try? { try FileManager.default.moveItem(at: location, to: dest); return true }()) ?? false
        let result = moved ? dest : location
        Task { @MainActor in
            self.progressContinuation?.resume(returning: result)
            self.progressContinuation = nil
        }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                didCompleteWithError error: Error?) {
        guard let error else { return }
        Task { @MainActor in
            self.progressContinuation?.resume(throwing: error)
            self.progressContinuation = nil
        }
    }
}

/// Root mount (Coda IOSMainWindow.swift:896-905): launch
/// auto-check + the update sheet.
struct AlohaUpdatePromptModifier: ViewModifier {
    let accent: Color
    @ObservedObject private var updater = AlohaUpdater.shared
    func body(content: Content) -> some View {
        content
            .task { AlohaUpdater.shared.autoCheckIfEnabled() }
            .sheet(isPresented: $updater.showSheet) {
                AlohaUpdaterSheet(accent: accent)
            }
    }
}

extension View {
    func alohaUpdatePrompt(accent: Color) -> some View {
        modifier(AlohaUpdatePromptModifier(accent: accent))
    }
}

/// Coda `IOSUpdaterSheet` (IOSUpdater.swift:181-290).
struct AlohaUpdaterSheet: View {
    let accent: Color
    @StateObject private var updater = AlohaUpdater.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 22) {
            switch updater.phase {
            case .checking:
                ProgressView()
                Text(L.string("about.update.checking")).foregroundStyle(.secondary)
            case .upToDate:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(.green)
                Text(L.string("about.update.upToDate")).font(.headline)
                doneButton
            case .available(let release):
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(accent)
                VStack(spacing: 4) {
                    Text(String(format: L.string("about.update.available"), release.version))
                        .font(.headline)
                    Text(String(format: L.string("about.update.current"),
                                AlohaReleaseChecker.currentVersion))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(L.string("about.update.installHint"))
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                primaryButton(L.string("about.update.autoInstall")) {
                    updater.installViaTrollStore(release)
                }
                Button(L.string("about.update.downloadIPA")) { updater.download(release) }
                    .buttonStyle(.plain)
                    .font(.body.weight(.medium))
                    .foregroundStyle(accent)
                laterButton
            case .downloading(let progress):
                AlohaProgressRing(progress: progress, accent: accent)
                Text(String(format: L.string("about.update.downloading"), Int(progress * 100)))
                    .font(.headline).monospacedDigit()
            case .readyToInstall(let url):
                Image(systemName: "square.and.arrow.down.fill")
                    .font(.system(size: 40)).foregroundStyle(accent)
                Text(L.string("about.update.downloaded")).font(.headline)
                Text(L.string("about.update.downloadedHint"))
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                primaryButton(L.string("about.update.importSigning")) { updater.share(url) }
                doneButton
            case .handedOff:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(.green)
                Text(L.string("about.update.handedOff")).font(.headline)
                Text(L.string("about.update.handedOffHint"))
                    .font(.caption).foregroundStyle(.secondary)
                doneButton
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40)).foregroundStyle(.orange)
                Text(message).font(.subheadline)
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                doneButton
            case .idle:
                EmptyView()
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .presentationDetents([.height(360)])
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(accent, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var laterButton: some View {
        Button(L.string("about.update.later")) {
            AlohaUpdater.shared.showSheet = false
            dismiss()
        }
        .buttonStyle(.plain).font(.subheadline).foregroundStyle(.secondary)
    }

    private var doneButton: some View {
        Button(L.string("about.update.done")) { dismiss() }.buttonStyle(.plain)
    }
}

/// Coda `ProgressRing` (IOSUpdater.swift:263-290).
struct AlohaProgressRing: View {
    let progress: Double
    let accent: Color
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: 8)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.2), value: progress)
            Text("\(Int(progress * 100))")
                .font(.title3.bold()).monospacedDigit()
        }
        .frame(width: 96, height: 96)
    }
}

/// Coda `AboutSections` (AboutView.swift:5-61) on Aloha's
/// glass settings page; the disclaimer sheet is hosted here
/// (Coda SettingsView.swift:311-317).
struct AlohaAboutView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @State private var showsDisclaimer = false
    @AppStorage("aloha.autoCheckUpdates") private var autoCheckUpdates = true

    var body: some View {
        Form {
            Section {
                header
                Group {
                    LabeledContent { Text(AlohaAboutInfo.version) }
                        label: { SettingsFormLabel(symbol: "number", tint: .gray, title: L.string("about.version")) }
                    LabeledContent { Text(AlohaAboutInfo.build) }
                        label: { SettingsFormLabel(symbol: "hammer", tint: .gray, title: L.string("about.build")) }
                    LabeledContent { Text("iSkyJIE") }
                        label: { SettingsFormLabel(symbol: "person", tint: .gray, title: L.string("about.developer")) }
                }
                .textSelection(.enabled)

                Toggle(isOn: $autoCheckUpdates) {
                    SettingsFormLabel(symbol: "clock.arrow.circlepath", tint: .orange, title: L.string("about.autoCheck"))
                }
                Button { AlohaUpdater.shared.check(interactive: true) } label: {
                    SettingsFormLabel(symbol: "arrow.triangle.2.circlepath", tint: settingsStore.settings.themeAccent, title: L.string("about.checkUpdate"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let url = AlohaAboutInfo.websiteURL {
                    linkRow(title: L.string("about.website"), systemImage: "globe",
                            detail: AlohaAboutInfo.displayAddress(url), url: url)
                }
                if let url = AlohaAboutInfo.repositoryURL {
                    linkRow(title: L.string("about.repository"),
                            systemImage: "chevron.left.forwardslash.chevron.right",
                            detail: AlohaAboutInfo.repository, url: url)
                }
                if let url = AlohaAboutInfo.issuesURL {
                    linkRow(title: L.string("about.issues"),
                            systemImage: "exclamationmark.bubble", detail: nil, url: url)
                }
                if let url = AlohaAboutInfo.releasesURL {
                    linkRow(title: L.string("about.releases"),
                            systemImage: "shippingbox", detail: nil, url: url)
                }

                AlohaPreservedSettingsLink(id: "about.licenses") {
                    AlohaLicensesView(settingsStore: settingsStore)
                } label: {
                    SettingsFormLabel(symbol: "doc.text", tint: .blue, title: L.string("about.licenses"))
                }

                Button { showsDisclaimer = true } label: {
                    SettingsFormLabel(symbol: "exclamationmark.shield", tint: .gray, title: L.string("about.disclaimer"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                Text(L.string("about.title"))
            } footer: {
                Text(L.string("about.footer"))
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("about.title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsDisclaimer) {
            AlohaDisclaimerView(accent: settingsStore.settings.themeAccent)
        }
    }

    /// Coda `AboutHeader` (AboutView.swift:91-110).
    private var header: some View {
        VStack(spacing: 10) {
            appIcon
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            Text("Aloha").font(.title2.bold())
            Text(L.string("about.subtitle"))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// Coda `AppIconImage` (AboutView.swift:112-141).
    @ViewBuilder private var appIcon: some View {
        if let icon = Self.primaryIcon {
            Image(uiImage: icon).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            Image(systemName: "music.note")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(settingsStore.settings.themeAccent)
        }
    }

    private static let primaryIcon: UIImage? = {
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            guard let icons = Bundle.main.object(forInfoDictionaryKey: key) as? [String: Any],
                  let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
                  let name = (primary["CFBundleIconFiles"] as? [String])?.last,
                  let image = UIImage(named: name) else { continue }
            return image
        }
        return nil
    }()

    /// Coda `AboutLinkRow` (AboutView.swift:143-165).
    private func linkRow(title: String, systemImage: String, detail: String?, url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                SettingsFormLabel(symbol: systemImage, tint: settingsStore.settings.themeAccent, title: title)
                Spacer(minLength: 8)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Image(systemName: "arrow.up.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(url.absoluteString))
    }
}

/// Coda `BundledLegalDocument` (AppAboutInfo.swift:60-73):
/// legal texts bundled with the product, opened in-app.
/// Aloha keeps the two rows Jack kept (2026-12-16); the
/// third-party notices row was removed at his direction.
private enum AlohaLegalDocument: String, CaseIterable, Identifiable {
    case license = "LICENSE"
    case copying = "COPYING"

    var id: String { rawValue }

    var bundleURL: URL? {
        #if ALOHA_APP
        let bundle = Bundle.main
        #else
        let bundle = Bundle(for: AlohaModule.self)
        #endif
        guard let url = bundle.url(forResource: rawValue, withExtension: nil) else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var text: String? { bundleURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } }
}

/// Coda `OpenSourceLicensesView` (AboutView.swift:167-260):
/// groups follow Coda `ThirdPartyNotices/README.md` tables,
/// with 映匣 + Coda at the head of the integrated group
/// (Jack 2026-12-15). The LICENSE/COPYING rows open the
/// bundled texts in-app like Coda (Jack 2026-12-16), not links.
struct AlohaLicensesView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @State private var document: AlohaLegalDocument?
    @Environment(\.openURL) private var openURL

    private struct Entry { let name: String; let url: String; let license: String? }
    private struct LicenseGroup { let titleKey: String; let entries: [Entry] }

    private static let groups: [LicenseGroup] = [
        LicenseGroup(titleKey: "about.licenses.derived", entries: [
            Entry(name: "missuo/kumone", url: "https://github.com/missuo/kumone", license: "LGPL-3.0"),
        ]),
        LicenseGroup(titleKey: "about.licenses.integrated", entries: [
            Entry(name: "jo32/tvbox-silicon", url: "https://github.com/jo32/tvbox-silicon", license: "GPL-3.0"),
            Entry(name: "Wow-CaiCai/Coda", url: "https://github.com/Wow-CaiCai/Coda", license: "AGPL-3.0-or-later"),
            Entry(name: "dimitris-c/AudioStreaming", url: "https://github.com/dimitris-c/AudioStreaming", license: "MIT"),
            Entry(name: "youshen2/MeloX", url: "https://github.com/youshen2/MeloX", license: "GPL-3.0-only"),
            Entry(name: "mjhydri/BeatNet", url: "https://github.com/mjhydri/BeatNet", license: "CC BY 4.0"),
            Entry(name: "XIaodou0416/Beans-Music", url: "https://github.com/XIaodou0416/Beans-Music", license: "MIT"),
            Entry(name: "WXRIW/Lyricify-Lyrics-Helper", url: "https://github.com/WXRIW/Lyricify-Lyrics-Helper", license: "Apache-2.0"),
            Entry(name: "sodahub-org/libresoda", url: "https://github.com/sodahub-org/libresoda", license: "AGPL-3.0-or-later"),
            Entry(name: "guohuiyuan/music-lib", url: "https://github.com/guohuiyuan/music-lib", license: nil),
            Entry(name: "Mintcolour/bodian-music-api", url: "https://github.com/Mintcolour/bodian-music-api", license: "AGPL-3.0"),
            Entry(name: "sodahub-org/sodam", url: "https://github.com/sodahub-org/sodam", license: nil),
            Entry(name: "lucide-icons/lucide", url: "https://github.com/lucide-icons/lucide", license: "ISC"),
        ]),
        LicenseGroup(titleKey: "about.licenses.dependencies", entries: [
            Entry(name: "amll-dev/amll-ttml-db", url: "https://github.com/amll-dev/amll-ttml-db", license: "CC0-1.0"),
            Entry(name: "sparkle-project/Sparkle", url: "https://github.com/sparkle-project/Sparkle", license: "MIT"),
        ]),
        LicenseGroup(titleKey: "about.licenses.referenceOnly", entries: [
            Entry(name: "MakcRe/KuGouMusicApi", url: "https://github.com/MakcRe/KuGouMusicApi", license: nil),
            Entry(name: "moli-lihuashi/Mineradio-Vision", url: "https://github.com/moli-lihuashi/Mineradio-Vision", license: nil),
            Entry(name: "1970905901/kgka_Music_hl", url: "https://github.com/1970905901/kgka_Music_hl", license: nil),
            Entry(name: "jsososo/QQMusicApi", url: "https://github.com/jsososo/QQMusicApi", license: "GPL-3.0"),
            Entry(name: "Yyyangshenghao/simple-music", url: "https://github.com/Yyyangshenghao/simple-music", license: "GPL-3.0"),
            Entry(name: "GitHub-ZC/wp_MusicApi", url: "https://github.com/GitHub-ZC/wp_MusicApi", license: nil),
            Entry(name: "MeoProject/lx-music-api-server", url: "https://github.com/MeoProject/lx-music-api-server", license: nil),
            Entry(name: "lyswhut/lx-music-mobile", url: "https://github.com/lyswhut/lx-music-mobile", license: "Apache-2.0"),
            Entry(name: "jiajia2222/Moumusic", url: "https://github.com/jiajia2222/Moumusic", license: "LGPL-3.0"),
            Entry(name: "chongya369/qqmusic-api-py", url: "https://github.com/chongya369/qqmusic-api-py", license: nil),
            Entry(name: "XxHuberrr/Mineradio-paused", url: "https://github.com/XxHuberrr/Mineradio-paused", license: "GPL-3.0"),
            Entry(name: "zihe114514/qishui-reverse-report", url: "https://github.com/zihe114514/qishui-reverse-report", license: nil),
            Entry(name: "Px-asen/Twilight-Echo-plugins", url: "https://github.com/Px-asen/Twilight-Echo-plugins", license: nil),
            Entry(name: "jayfunc/BetterLyrics", url: "https://github.com/jayfunc/BetterLyrics", license: nil),
            Entry(name: "FFmpeg/FFmpeg", url: "https://github.com/FFmpeg/FFmpeg", license: "LGPL-2.1+"),
        ]),
    ]

    var body: some View {
        Form {
            Group {
                Section {
                    documentRow(.license, title: "Aloha", license: "GNU AGPL v3.0")
                    documentRow(.copying, title: "GNU GPL v3.0", license: L.string("about.licenses.gplNote"))
                } header: {
                    Text(L.string("about.licenses.licenses"))
                }
                ForEach(Array(Self.groups.enumerated()), id: \.offset) { _, group in
                    Section(L.string(group.titleKey)) {
                        ForEach(Array(group.entries.enumerated()), id: \.offset) { _, entry in
                            projectRow(entry)
                        }
                    }
                }
                Section {
                    Text(L.string("about.licenses.footer"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("about.licenses"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $document) { AlohaLegalDocumentSheet(document: $0) }
    }

    /// Coda `documentRow` (AboutView.swift:226-247): bundled
    /// text opens in-app; the repository copy is only Coda's
    /// fallback when the bundle has no text.
    private func documentRow(_ doc: AlohaLegalDocument, title: String, license: String) -> some View {
        Button {
            if doc.bundleURL != nil {
                document = doc
            } else if let url = URL(string: "https://github.com/iSkyJIE/AlohaMusic/blob/main/\(doc.rawValue)") {
                openURL(url)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                    Text(license).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Coda `ProjectRow` (AboutView.swift:225-260).
    private func projectRow(_ entry: Entry) -> some View {
        Link(destination: URL(string: entry.url)!) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: entry.name)
                    if let license = entry.license {
                        Text(verbatim: license).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Coda `LegalDocumentSheet` (AboutView.swift:285-311).
private struct AlohaLegalDocumentSheet: View {
    let document: AlohaLegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: document.text ?? "")
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(Text(verbatim: document.rawValue))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("coda.done")) { dismiss() }
                }
            }
        }
    }
}

