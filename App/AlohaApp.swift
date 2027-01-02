import SwiftUI
import UIKit

// MARK: - Aloha (standalone app)
//
// The real app entry: the app owns its window, navigation and
// lifecycle. Main navigation follows Yingxia (Jack 2026-12-11):
// a system TabView (Yingxia App/RootView.swift:393-398, iOS 18+
// Tab; :426-428 classic fallback) whose form the mini-bar set
// fixes (see `AlohaTabFormModifier`): 沉浸 the bottom bar /
// landscape chrome bar, 经典 the bottom bar and Duo's vertical
// sidebar. Rotation never switches the form. Yingxia's phone bar is four sections plus More
// appended last (App/MoreView.swift:18 barSlots = 4,
// RootView.swift:105) — five visible slots, the last the
// ellipsis More button while sections overflow (Jack
// 2026-12-11 19:35 HST); Duo's inner display (regular both
// ways) holds seven plus More (MoreView.swift:20,31-33).
// Music order: Home / My Playlists / Global
// Search in the bar; History / Favorites / Cache / Settings
// overflow into More (wide bar: only Settings).
// Re-tapping the current tab: 沉浸 pops its stack to root
// (Coda), 经典 is Yingxia's plain selection set. The plugin
// has no TabView — the host provides its tab bar — so this lives
// in the app target only. Every tab shares the one view model;
// the full-player presenter mounts at the app root.

@main
struct AlohaApp: App {
    @StateObject private var model = AppModel()

    init() {
        AlohaMotionCoverSwitch.migrateIfNeeded()
        Self.makeFilesDownloadsFolder()
    }

    /// File sharing (Coda `Info.plist` UIFileSharingEnabled +
    /// LSSupportsOpeningDocumentsInPlace, both already true in
    /// App/Info.plist; CodaPaths.swift:44-59 publicDownloads):
    /// the Files app only shows On My iPhone/iPad > Aloha once
    /// Documents holds something, so the downloads folder is
    /// created at launch, reusing a folder made under another
    /// interface language. App target only — the plugin form
    /// never touches the host's Documents.
    private static func makeFilesDownloadsFolder() {
        guard let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first
        else { return }
        for name in ["下载", "Downloads", "下載", "ダウンロード", "다운로드"] {
            if FileManager.default.fileExists(
                atPath: documents.appendingPathComponent(name).path) {
                return
            }
        }
        try? FileManager.default.createDirectory(
            at: documents.appendingPathComponent(
                L.string("files.downloadsFolder"), isDirectory: true),
            withIntermediateDirectories: true)
    }
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                AlohaMainNavigation(viewModel: model.viewModel, settingsStore: model.settingsStore, model: model)
                NowPlayingPresenter(player: model.viewModel.player, viewModel: model.viewModel)
            }
            // No scroll indicators anywhere (Jack
            // 2026-12-25: the grey bar at the right edge
            // while sliding an album page). Set once at
            // the window root: the modifier applies to
            // scrollable content throughout the view
            // hierarchy (ScrollView/List/TextEditor),
            // pushed pages and sheets included.
            .scrollIndicators(.hidden)
            // Pages keep their scroll place across a
            // background return (batchCQ, Coda
            // ScenePreservingScrollView mechanism;
            // AlohaCoverFlow.swift).
            .background { AlohaSceneScrollGuardProbe() }
            // Window ground = theme canvas, so rotation
            // never exposes system white (AlohaWindowGround).
            .modifier(AlohaWindowGround(settingsStore: model.settingsStore))
            // First-open disclaimer gate (Coda
            // FirstLaunchOnboarding; AlohaDisclaimer.swift).
            .alohaDisclaimerGate(accent: model.settingsStore.settings.themeAccent)
            // New-version prompt (Coda IOSMainWindow.swift:896-905).
            .alohaUpdatePrompt(accent: model.settingsStore.settings.themeAccent)
            // Platform plugins (Coda 0.1.6 PluginManager):
            // load the registry and start enabled plugins.
            .task { await AlohaPluginManager.shared.bootstrap() }
            // Widget tap (aloha://nowplaying): open the full
            // player when a track is loaded.
            // Widgets (Yingxia TVBoxApp.swift:176): leaving the
            // screen flushes the now-playing snapshot and reloads
            // at once, so a song started right before Home shows
            // on the tile instead of the launch snapshot; coming
            // back publishes whatever changed while away.
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    AlohaWidgetPublisher.shared.flush()
                } else if phase == .active {
                    AlohaWidgetPublisher.shared.publishNow()
                }
            }
            .onOpenURL { url in
                guard url.scheme == "aloha", url.host == "nowplaying",
                      model.viewModel.player.currentTrack != nil else { return }
                model.viewModel.player.nowPlayingPresented = true
            }
        }
    }
}

private typealias MainTab = AlohaMainTab

private struct AlohaMainNavigation: View {
    @ObservedObject var viewModel: AlohaViewModel
    // Yingxia ThemeTint (ColorThemes.swift:421-428) is its
    // own observing modifier; without observing the store
    // here, theme picks did not re-decide scheme/accent
    // until a page switch or foreground return.
    @ObservedObject var settingsStore: PluginSettingsStore
    let model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    /// When the scene last became active (batchPN):
    /// the tab bar can re-assert the showing tab
    /// through `selectionBinding` as the scene
    /// returns, and that system re-assertion is not
    /// the listener re-tapping the tab — treating
    /// it as one popped the stack to its root, so
    /// switching app and back lost the page
    /// (Jack 2027-01-01).
    @State private var lastActivatedAt = Date.distantPast
    /// Yingxia `openingSection` (App/Store.swift:224-226): the
    /// launch page, unless it is not offered now — then home
    /// （音乐）. Only `launchChoices` (App/RootView.swift:14-15)
    /// open the app; a stored search/history/settings from
    /// before falls back instead of opening a folded tab.
    @State private var selection: MainTab = {
        let stored = MainTab(rawValue: UserDefaults.standard.string(forKey: "aloha.launchTab") ?? "")
        return stored.flatMap { MainTab.launchChoices.contains($0) ? $0 : nil } ?? .home
    }()
    /// The launch page is opened once, on first layout, when
    /// the size classes say which sections the bar holds.
    @State private var openedLaunchPage = false
    @AppStorage("aloha.tabOrder") private var tabOrder = ""
    /// The icon picked for each section in Edit Tab Bar >
    /// Icons (Yingxia RootView.swift:120, #5525); empty
    /// when none.
    @AppStorage(TabIconChoices.key) private var storedTabIcons = ""
    @AppStorage("aloha.tabLabels") private var showsTabLabels = true
    @AppStorage("aloha.tabBarCollapses") private var collapsesTabBar = true
    @AppStorage("aloha.appearance") private var appearance = "system"
    @State private var paths: [MainTab: NavigationPath] = [:]
    /// Cover Flow shortcut taps (Coda LandscapeChromeBar,
    /// GlassTabBar.swift:376-408) land here: the row is
    /// presented full-screen, this navigation owns the tabs.
    @ObservedObject private var coverFlowChrome = AlohaCoverFlowChrome.shared
    @ObservedObject private var coverFlowCenter = AlohaCoverFlowCenter.shared
    /// Landscape: Coda's chrome bar replaces the
    /// sidebar/tab bar + mini capsule on every main page
    /// (Jack 2026-12-13; Coda IOSMainWindow.swift:
    /// 819-822,1028-1042) — only while the Coda mini-bar
    /// set is picked (`AlohaMiniBarStyle`); Aloha's
    /// original set keeps the system sidebar/tab bar
    /// and the strip in both orientations, so the two
    /// never conflict. The fact is the window's
    /// orientation (`AlohaLandscapeState`), not this
    /// view's geometry: under a full-screen Cover Flow
    /// this hierarchy leaves the window and its geometry
    /// froze at landscape, so turning back left the
    /// chrome bar up and the tab bar/sidebar hidden.
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    /// The Holidays tab comes and goes with the holiday
    /// and Holiday Page (Yingxia RootView.swift:362).
    @State private var festivals = AlohaFestivals.shared
    private var landscape: Bool { orientation.isLandscape }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var showsChromeBar: Bool { landscape && miniBarStyle == .coda }

    /// The chrome shortcut the shown section maps to
    /// (Coda `coverFlowShortcut`, IOSMainWindow.swift:
    /// 1197-1202: the tab stays marked on pages below
    /// it). Sections Coda's bar has no shortcut for
    /// （音乐/搜索/歌单/报告/设置/更多） mark none.
    /// The last capsule shortcut applied: a section
    /// folded into More leaves `selection == .more`, so
    /// the selection alone cannot say which shortcut
    /// page is showing (its mark and the next push's
    /// direction both need it). A bar tap clears it.
    @State private var chromeShortcut: AlohaCoverFlowShortcut?
    /// When a capsule shortcut was last applied: the
    /// row-publisher mark below must not overwrite it
    /// while pages settle (a stale publisher becoming
    /// top re-marked its shortcut and its row came back
    /// over the page just switched to — duplicated
    /// cached page, Jack video 2026-12-13 dev182).
    @State private var shortcutAppliedAt = Date.distantPast
    /// The section last pushed into More by a shortcut
    /// (or the launch page): `NavigationPath` cannot be
    /// inspected, so this plus the path count is how a
    /// folded page already showing is recognised.
    /// Cleared when More's stack empties or a bar tab
    /// is tapped, so a More-tile page never matches it.
    @State private var moreShortcutTarget: MainTab?
    /// Identity of More's navigation stack. Bumped
    /// only when a stale folded page is still its top
    /// on re-entry (`openSection`), so the stack is
    /// rebuilt carrying the target path and the stale
    /// top cannot resurface.
    @State private var moreStackID = 0
    /// 云盘 login gate sheet (Coda showLogin,
    /// IOSMainWindow.swift:906,1299-1301).
    @State private var showCloudLogin = false
    /// Gear settings sheet (Jack 2026-12-18): presented
    /// over the showing page, so closing it returns to
    /// exactly that page. Pushing settings into More
    /// replaced More's path — back landed on the More
    /// list (or, with a stale folded top rebuilt under
    /// it, a blank page), never the page the gear was
    /// tapped on.
    @State private var showGearSettings = false
    @State private var gearSettingsPath = NavigationPath()
    @StateObject private var cloudLoginSession = AlohaPlatformLoginSession()

    private var landscapeShortcut: AlohaCoverFlowShortcut? {
        switch selection {
        case .recommend: .recommend
        case .explore: .explore
        case .library: chromeShortcut == .cloud || chromeShortcut == .recents || chromeShortcut == .downloaded || chromeShortcut == .collections ? chromeShortcut : .library
        case .history: .recents
        case .cache: .downloaded
        // 收藏 tab is the collections page itself (Jack
        // 2026-12-16 标签栏收藏同步), so its landscape
        // shortcut is .collections — without this the
        // root overlay gate expected nil and rotating
        // from portrait 收藏 never raised Cover Flow
        // (Jack 2026-12-17), while the plugin section
        // already maps .favorites to .collections.
        case .favorites: .collections
        case .more: chromeShortcut
        default: nil
        }
    }

    /// Yingxia `PhoneTabs.arranged` (App/MoreView.swift:84-88)
    /// + More appended (RootView.swift:105): first `slots`
    /// sections in the bar, the rest in More, ellipsis last.
    private var slots: Int {
        MainTab.barSlots(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
    }
    private var barTabs: [MainTab] { MainTab.barTabs(slots: slots) }
    private var moreTabs: [MainTab] { MainTab.moreTabs(slots: slots) }

    /// The one landscape back action, Coda's path rule
    /// (IOSMainWindow.swift:1015,1163-1180: empty path
    /// no back button, otherwise pop one level). Aloha's
    /// trailing shortcuts are sections of their own, not
    /// destinations in the library path, so their base
    /// page sits at the depth `openSection` left it
    /// (cloud/collections one into the library stack,
    /// two folded in More; recents/downloaded at their
    /// tab root, one folded) and back from there lands
    /// on the library root, as Coda's pop from
    /// `libraryPath = [destination]` does
    /// (IOSMainWindow.swift:1298-1304). Deeper than the
    /// base — a detail over any of these, or over
    /// recommend/explore/home — pops exactly one level
    /// of the showing stack, never switches section.
    private var landscapeBackAction: (() -> Void)? {
        let visible = barTabs.contains(selection) ? selection : .more
        let depth = paths[visible]?.count ?? 0
        let shortcut = landscapeShortcut
        let trailing = shortcut == .cloud || shortcut == .recents
            || shortcut == .downloaded || shortcut == .collections
        let inLibrary = trailing
        let base = trailing
            ? (selection == .more ? (inLibrary ? 2 : 1) : (inLibrary ? 1 : 0))
            : 0
        if depth > base {
            return {
                var path = paths[visible] ?? NavigationPath()
                if !path.isEmpty { path.removeLast() }
                paths[visible] = path
            }
        }
        if trailing {
            return { applyCoverFlowShortcut(.library) }
        }
        return nil
    }

    private func pathBinding(_ tab: MainTab) -> Binding<NavigationPath> {
        Binding(get: { paths[tab] ?? NavigationPath() },
                set: { paths[tab] = $0 })
    }

    /// Re-tapping the current tab pops its stack to root. A
    /// launch/overflow section not in the bar shows as More.
    /// In 沉浸 switching follows Coda (Wow-CaiCai/Coda
    /// 0.1.7): the
    /// bar selects through `tabSelection`, so every switch
    /// pushes left or right by bar order
    /// (IOSMainWindow.swift:1225-1232, order :1234-1236);
    /// a native-bar tap has already swapped the pages, and
    /// `NativeTabPush.push` runs a system push transition
    /// on the page container over the same time and curve
    /// (:1248-1289 slide tapped, :1381-1389 push;
    /// PageSlide 0.38s timingCurve 0.32/0.72/0/1,
    /// Theme.swift:192-196). Reduce Motion: no push
    /// (:1267,1278). The landscape chrome bar already
    /// switches this way (`applyCoverFlowShortcut`).
    /// 经典 takes no push at all: Yingxia's is a plain
    /// system TabView (App/RootView.swift:393-398), so
    /// the system switch is the whole animation.
    private var selectionBinding: Binding<MainTab> {
        Binding(
            get: { barTabs.contains(selection) ? selection : .more },
            set: { tab in
                // 经典: Yingxia's plain selection set
                // (App/RootView.swift:382-386: `set: { store.section = $0 }`)
                // — no reselect pop-to-root, no push; the
                // system TabView switch is the whole of it.
                // The immersive marks clear so a later switch
                // back to 沉浸 starts clean.
                guard miniBarStyle == .coda else {
                    chromeShortcut = nil
                    moreShortcutTarget = nil
                    selection = tab
                    return
                }
                let visible = barTabs.contains(selection) ? selection : .more
                // Re-tapping the slot already showing pops
                // that slot's stack to root and goes no
                // further (Coda `tabSelection` guard,
                // IOSMainWindow.swift:1225-1232, reselect
                // pops via `onReselect` :1160). The slot,
                // not the section: with a section folded
                // into More, tapping More is the reselect
                // — it pops More to its list instead of
                // clearing the folded mark under the page
                // still showing.
                if tab == visible {
                    // Only a real re-tap pops to root:
                    // a same-tab set while the scene is
                    // not active, or in the first moment
                    // after it returns, is the system
                    // re-asserting the showing tab
                    // (batchPN, see `lastActivatedAt`).
                    guard scenePhase == .active,
                          Date().timeIntervalSince(lastActivatedAt) > 1.5
                    else { return }
                    paths[visible] = NavigationPath()
                    if visible == .more {
                        selection = .more
                        chromeShortcut = nil
                        moreShortcutTarget = nil
                    }
                    return
                }
                chromeShortcut = nil
                moreShortcutTarget = nil
                // Direction by the sections' arranged
                // order (bar, then More's overflow), as
                // Coda reads its bar order
                // (IOSMainWindow.swift:1234-1236): a
                // folded section's place is where it sits
                // in More, not the More slot's, so leaving
                // it pushes the way the sections lie.
                let order = barTabs + moreTabs
                let forward = (order.firstIndex(of: tab) ?? 0)
                    > (order.firstIndex(of: selection) ?? 0)
                selection = tab
                // The push is 沉浸's alone (Coda
                // IOSMainWindow.swift:1225-1232); 经典
                // switches as Yingxia does — a plain
                // selection set, no page motion
                // (App/RootView.swift:382-387).
                guard miniBarStyle == .coda, !reduceMotion else { return }
                AlohaPageSlideDirection.set(forward)
                AlohaPageSlide.push(forward: forward)
            })
    }

    var body: some View {
        // Tab order/labels/collapse/launch page from Settings
        // › 外观 (Yingxia PhoneTabs, MoreView.swift:8-89;
        // labels RootView.swift:494; collapse GlassKit.swift:
        // 307-310).
        TabView(selection: selectionBinding) {
            ForEach(barTabs) { tab in
                tabContent(tab)
                    // Yingxia RootView.swift:396: the page
                    // keeps the theme's dynamic accent;
                    // the bar's own tint is fixed by the
                    // resolved scheme (TabBarTint below).
                    .tint(viewModel.settingsStore.settings.themeAccent)
                    .tabItem {
                        // The icon is the one picked in Edit
                        // Tab Bar > Icons, if any (Yingxia
                        // RootView.swift:645-653): the bar
                        // draws symbols, so a Kubai pick shows
                        // its symbol here. The sidebar form
                        // draws the same Label.
                        Label(showsTabLabels ? tab.title : "",
                              systemImage: tab.symbol(in: TabIconChoices(stored: storedTabIcons)))
                    }
                    .tag(tab)
            }
        }
        // 滚动时收起标签栏 (Yingxia RootView.swift:299,
        // GlassKit.swift:307-310): the setting governs
        // both mini-bar sets — it was hard-off in 沉浸
        // (Coda IOSMainWindow.swift:1098 `.never`, but
        // Coda has no such setting; a shown switch
        // must work), so only the landscape chrome
        // bar, which replaces the hidden system bar,
        // suspends it. Scrolling back up expands it
        // again (Yingxia RootView.swift:302-306);
        // classic's sidebar form has no bar to
        // minimize, so the watcher follows the
        // accessory's phone-form gate below.
        .onChange(of: festivals.tab) { _, tab in
            if tab == nil && selection == .festival { selection = .home }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { lastActivatedAt = Date() }
        }
        .modifier(AlohaTabBarTint(settingsStore: viewModel.settingsStore))
        .modifier(TabBarCollapseModifier(enabled: collapsesTabBar && !showsChromeBar))
        .background {
            if #available(iOS 26, *), collapsesTabBar, !showsChromeBar,
               miniBarStyle == .coda
                   || horizontalSizeClass == .compact
                   || UIDevice.current.userInterfaceIdiom == .phone {
                AlohaTabBarScrollUpWatcher()
            }
        }
        // The tab form is fixed by the mini-bar set,
        // never by the turn. Coda has no form switch at
        // all — one TabView, fixed tabs, turning only
        // hides the system bar through a probe plus
        // content margins (IOSMainWindow.swift:
        // 1092-1098,1110-1137) — so rotation rebuilds
        // nothing and no page resets or flashes. Aloha
        // cannot copy that verbatim: Duo's regular-width
        // morphologies take sidebar form under
        // sidebar-adaptable, and hiding the bar left
        // every page inset beside the gone sidebar
        // (leading safe area ~sidebar width; dev194-196
        // 推荐/探索 a sidebar-width right of the edge,
        // title included — Coda's phone landscape is
        // compact and never meets a sidebar). Keying the
        // form to the turn (the dev196 fix) removed the
        // inset but rebuilt the whole TabView on every
        // rotation: the white flash and the subpage/
        // settings reset Jack reported. Keyed to the
        // set instead: 沉浸 is tab-bar-only in every
        // morphology — portrait the bottom bar with its
        // accessory (inner portrait's horizontal bar),
        // landscape the chrome bar over the hidden bar
        // with no sidebar inset, dev196 alignment kept;
        // 经典 is sidebar-adaptable in every morphology,
        // Duo's vertical sidebar included. The form now
        // changes only when the set is picked in
        // Settings, never on rotation or fold.
        .modifier(AlohaTabFormModifier(immersive: miniBarStyle == .coda))
        .modifier(AlohaMiniAccessoryModifier(player: viewModel.player,
                                             immersive: miniBarStyle == .coda,
                                             enabled: miniBarStyle == .coda ? !landscape
                                                 : (horizontalSizeClass == .compact
                                                    || UIDevice.current.userInterfaceIdiom == .phone)))
        // Turned, the tab bar/sidebar gives way to the
        // chrome bar over every main page (Coda
        // IOSMainWindow.swift:1028-1042 overlay above the
        // tab interface, :1092-1098 NativeTabBarVisibility
        // hides the system bar). Pages keep the bar's
        // clearance in `alohaPlayerInset`; the bar itself
        // floats 12pt off the bottom edge
        // (LandscapeChromeBar.bottomInset).
        .background(AlohaNativeTabBarVisibility(
            hidesBar: showsChromeBar,
            // Both sets: 沉浸's bottom bar and 经典's
            // Duo rail each carry the accessory whose
            // ink/glass must follow the navigation
            // bar's automatic light/dark (Jack
            // 2026-12-26 16:21). Gating this to 沉浸
            // meant the rail form never ran the sync
            // at all.
            syncsAccessoryInk: true,
            themeChromeIsDark: themeChromeIsDark,
            themeRailIsDark: themeRailIsDark))
        .environment(\.alohaLandscapeChromeAtRoot, miniBarStyle == .coda)
        .environment(\.alohaClassicAccessoryAtRoot, miniBarStyle != .coda)
        // Cover Flow at the window root, above the tab
        // interface and below the chrome bar (Coda
        // IOSMainWindow.swift:1008-1042): derived from
        // landscape + the showing page's published row,
        // so shortcut switches stay in landscape.
        .overlay {
            AlohaCoverFlowRootOverlay(expected: landscapeShortcut, gated: true,
                                      usesRootBack: true,
                                      rootBack: landscapeBackAction,
                                      settings: viewModel.settingsStore.settings)
        }
        // Gear (Coda WideTopChromeTrailing): settings
        // over the showing page as its own stack, as
        // the plugin presents it — Done/swipe returns
        // to the page the gear was tapped on, with its
        // stack untouched underneath.
        // Coda conditions (GlassTabBar.swift:715-761):
        // gear hidden on the settings page itself
        // (showsSettingsButton: !isShowingSettings,
        // MainWindow.swift:189-191) — the settings tab,
        // settings folded into More, or the gear sheet.
        .overlay(alignment: .topTrailing) {
            AlohaWideTopChrome(expected: landscapeShortcut)
        }
        .sheet(isPresented: $showGearSettings,
               onDismiss: { gearSettingsPath = NavigationPath() }) {
            NavigationStack(path: $gearSettingsPath) {
                settingsPage(path: $gearSettingsPath)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L.string("settings.done")) { showGearSettings = false }
                        }
                    }
            }
            .tint(viewModel.settingsStore.settings.themeAccent)
        }
        .overlay {
            if showsChromeBar {
                // LandscapeChromeBar.sideInset verbatim
                // (GlassTabBar.swift:416-426): 52 with a
                // home indicator, else 16 — bottom inset
                // only; the invented `|| leading` widened
                // the bar's margins on Duo.
                // Coda IOSMainWindow.swift:1028-1042: the
                // ZStack ignores the safe area, the bar
                // frames to its bottom. ignoresSafeArea on
                // the bar itself expanded its maxHeight
                // frame past the screen bottom, clipping
                // the row half off on Duo inner landscape
                // (Jack 2026-12-14).
                ZStack {
                    // Never hit-testable: a full-screen
                    // Color.clear over the page eats every
                    // tap under the bar (Jack 2026-12-25).
                    Color.clear.allowsHitTesting(false)
                    AlohaLandscapeChromeBar(
                        player: viewModel.player, viewModel: viewModel,
                        accent: viewModel.settingsStore.settings.themeAccent,
                        current: landscapeShortcut,
                        onSelect: applyCoverFlowShortcut,
                        currentTab: selection,
                        onSelectTab: applyChromeTab)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .ignoresSafeArea()
            }
        }
        // Geometry refreshes the shared window-bounds
        // read (Duo fold, split-screen resize), so the
        // chrome bar comes down and the tab bar/sidebar
        // returns the moment the window turns portrait.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            orientation.refresh()
        }
        .onChange(of: slots, initial: true) { _, _ in openLaunchPage() }
        // The showing stack, for the destination owner gate
        // (AlohaViewModel.activeBrowseStackID): a folded
        // section rides More's stack, so More is the owner.
        .onChange(of: selection, initial: true) { _, _ in
            viewModel.activeBrowseStackID =
                (barTabs.contains(selection) ? selection : .more).rawValue
        }
        .onChange(of: slots) { _, _ in
            viewModel.activeBrowseStackID =
                (barTabs.contains(selection) ? selection : .more).rawValue
        }
        .onAppear {
            // Direct handler, not only the Published
            // pending below: a Cover Flow capsule tap
            // requests while this navigation is under
            // the full-screen row, and `onChange` there
            // never delivered on device (Jack
            // 2026-12-13, recents stuck). Re-register
            // when the bar's sections change so the
            // closure's bar read stays current.
            coverFlowChrome.registerHandler { applyCoverFlowShortcut($0) }
            orientation.refresh()
        }
        .onChange(of: slots) { _, _ in
            coverFlowChrome.registerHandler { applyCoverFlowShortcut($0) }
        }
        // Fold/unfold changes how many sections the bar
        // holds (4/7, SettingsView.swift barSlots);
        // Coda's three tabs are fixed
        // (IOSMainWindow.swift:1110-1137) so it never
        // migrates. The showing page must survive the
        // change of slots: a section the narrower bar
        // folds into More is pushed there (as the launch
        // page is, `openLaunchPage`) instead of dropping
        // to the More list, and a folded section the
        // wider bar takes back leaves More's stack so
        // its own tab shows. Only when More's stack is
        // exactly that folded page — a deeper stack is
        // the user's own navigation and stays put. A
        // subpage pushed inside the section's own tab
        // stack cannot move with it (`NavigationPath`
        // is opaque); the section page itself is what
        // is preserved.
        .onChange(of: slots) { _, _ in
            if selection != .more, !barTabs.contains(selection),
               (paths[.more]?.count ?? 0) == 0 {
                moreShortcutTarget = selection
                paths[.more] = NavigationPath([selection])
            } else if let target = moreShortcutTarget,
                      barTabs.contains(target),
                      paths[.more]?.count == 1 {
                moreShortcutTarget = nil
                paths[.more] = NavigationPath()
                if selection == .more { selection = target }
            }
        }
        // A Cover Flow page becoming the showing page
        // (More tile, push, tab) marks its shortcut, so
        // the root overlay's gate matches it; a switch
        // to a section without a row changes the mark
        // first and the stale row stays hidden.
        .onChange(of: coverFlowCenter.top?.owner) { _, _ in
            guard Date().timeIntervalSince(shortcutAppliedAt) > 1 else { return }
            if let current = coverFlowCenter.top?.current {
                chromeShortcut = current
            }
        }
        .onChange(of: coverFlowChrome.pendingToken) { _, _ in
            if let shortcut = coverFlowChrome.pending { applyCoverFlowShortcut(shortcut) }
        }
        // Back out of a folded shortcut page to the
        // More list: the recorded target is gone, so
        // the next capsule tap opens it afresh.
        .onChange(of: paths[.more]?.count) { _, count in
            if count == 0 { moreShortcutTarget = nil }
        }
        .sheet(isPresented: $showCloudLogin, onDismiss: { cloudLoginSession.end() }) {
            AlohaLoginSheet(settingsStore: viewModel.settingsStore,
                            initialSource: AlohaPluginManager.shared.enabledSources.first?.source.id ?? "",
                            addsAccount: false, session: cloudLoginSession)
        }
        .onChange(of: cloudLoginSession.isFinished) { if $0 { showCloudLogin = false } }
        .tint(viewModel.settingsStore.settings.themeAccent)
        // Yingxia ColorThemes.swift:425-428: custom scheme wins.
        .preferredColorScheme(resolvedScheme)
        // Coda `applyWindowStyle` (IOSMainWindow.swift:
        // 851-860,879-883): `.preferredColorScheme` alone
        // does not reliably hand the windows the app's
        // scheme, so containers a turn rebuilds resolved
        // the system ground (and the painted theme
        // ground's dynamic colour) by the system's
        // appearance — app dark over system light is the
        // white strip a rotation uncovers. The windows
        // carry the same resolved scheme as the pages.
        .onAppear { Self.applyWindowStyle(resolvedScheme, fade: false) }
        .onChange(of: resolvedScheme) { _, scheme in
            // Yingxia FloatingTabBar turn (App/
            // FloatingTabBar.swift:443-453): a new page's
            // look fades in over 0.25s instead of
            // snapping (#10710); default form only,
            // immersive keeps Coda's apply as it was.
            Self.applyWindowStyle(scheme, fade: miniBarStyle != .coda)
        }
    }

    /// The app's intended scheme: Custom's wins
    /// (Yingxia ColorThemes.swift:425-428), else the
    /// appearance pick, else the system's.
    private var resolvedScheme: ColorScheme? {
        viewModel.settingsStore.settings.customScheme
            ?? (appearance == "light" ? .light
                : appearance == "dark" ? .dark : nil)
    }

    /// Layer 2 of the ink sync (Jack 2026-12-26
    /// 16:21: 先适配好深浅，再上配色主题): where no
    /// tab/rail title exists to copy, the colour
    /// theme stands in — the canvas under the bottom
    /// bar, the sidebar region under the Duo rail,
    /// each in the resolved scheme. A mixed theme's
    /// sidebar is not what the bottom bar floats
    /// over, and a custom theme's sidebar element is
    /// picked apart from its canvas, so the two are
    /// judged apart. Same 0.18 luminance line as
    /// `customScheme` (ColorThemes.swift), so canvas,
    /// page ink and bar/mini glass agree; the accent
    /// stays selection-only, normal ink stays
    /// primary/secondary.
    private var themeChromeIsDark: Bool {
        let palette = viewModel.settingsStore.settings.themePalette
        let dark = (resolvedScheme ?? colorScheme) == .dark
        let colors = palette.regions.map {
            dark ? $0.canvasDark : $0.canvasLight
        } ?? [dark ? palette.backdropDark : palette.backdropLight]
        return Self.isDarkCanvas(colors)
    }

    private var themeRailIsDark: Bool {
        let palette = viewModel.settingsStore.settings.themePalette
        let dark = (resolvedScheme ?? colorScheme) == .dark
        let colors = palette.regions.map {
            dark ? $0.sidebarDark : $0.sidebarLight
        } ?? [dark ? palette.surfaceDark : palette.surfaceLight]
        return Self.isDarkCanvas(colors)
    }

    private static func isDarkCanvas(_ colors: [Color]) -> Bool {
        let luminance = colors
            .map { ThemeRGB($0).luminance }
            .reduce(0, +) / Double(max(colors.count, 1))
        return luminance <= 0.18
    }

    /// Coda `applyWindowStyle` (IOSMainWindow.swift:
    /// 851-860), scheme for appearance.
    private static func applyWindowStyle(_ scheme: ColorScheme?, fade: Bool) {
        let style: UIUserInterfaceStyle = switch scheme {
        case .light: .light
        case .dark: .dark
        default: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                guard window.overrideUserInterfaceStyle != style else { continue }
                // Yingxia FloatingTabBar.swift:446-453:
                // cross-dissolve 0.25s, interaction kept,
                // no fade under Reduce Motion or off-window.
                guard fade, window.windowScene != nil, !window.isHidden,
                      !UIAccessibility.isReduceMotionEnabled else {
                    window.overrideUserInterfaceStyle = style
                    continue
                }
                UIView.transition(with: window, duration: 0.25,
                                  options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]) {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
    }

    /// Yingxia `openInMore` (App/RootView.swift:470-483),
    /// called on the opening section at launch (:318-331): a
    /// launch page folded into More （收藏/缓存 on the phone bar,
    /// or any choice the tab editor moved there) is pushed on
    /// More's stack, so the app opens on that page itself, not
    /// on the More list. A launch page in the bar just selects.
    /// Coda `applyShortcut` (IOSMainWindow.swift:1293-1303):
    /// a leading tab pops to root when it is 音乐库 or already
    /// selected; a trailing library shortcut sets the
    /// library path to that destination — 云盘 pushes
    /// Destination.cloud on the library stack, it does
    /// not land on the library root. Aloha sections
    /// folded into More are pushed there, as the launch
    /// page is; 收藏 is Coda's collections destination
    /// inside the library (GlassTabBar.swift:380
    /// `.library(.collections)`, applyShortcut
    /// IOSMainWindow.swift:1293-1303: library tab,
    /// path = [.collections]) — not Aloha's favorites
    /// section （喜欢的歌曲）, which the star wrongly
    /// opened (Jack 2026-12-16).
    private func applyCoverFlowShortcut(_ shortcut: AlohaCoverFlowShortcut) {
        // Chrome-bar / Cover Flow taps only exist in
        // 沉浸; a pending request left over from a set
        // switch must not drive 经典 navigation.
        guard miniBarStyle == .coda else { return }
        // 云盘 asks for a login first and opens nothing
        // (Coda applyShortcut, IOSMainWindow.swift:
        // 1299-1301; PhoneCoverFlow.select :382-383) —
        // switching to a cloud page that only shows a
        // login button was the wrong landing.
        if shortcut == .cloud, !AlohaCoverFlowChrome.hasCloudPlatform {
            showCloudLogin = true
            return
        }
        let target: MainTab = switch shortcut {
        case .recommend: .recommend
        case .explore: .explore
        // All four trailing shortcuts are library
        // destinations (Coda GlassTabBar.swift:380,
        // IOSMainWindow.swift:1293-1305), never sections
        // folded into More.
        case .library, .cloud, .recents, .downloaded, .collections: .library
        }
        // Already on that shortcut: pop to root only,
        // no page push (Coda `slide` guard,
        // IOSMainWindow.swift:1272-1276, and
        // `applyShortcut`'s pop, :1305). The current
        // shortcut, not the section, is the test: a
        // section folded into More leaves
        // `selection == .more`, so comparing sections
        // re-pushed the page already showing, and
        // 云盘/音乐库 share the library section.
        // The already-there guard must not rest on the
        // mark alone: a More-folded target can match a
        // stale `chromeShortcut` while another page
        // (recents, entered from a More tile) is
        // actually showing — guarding on the mark alone
        // made that capsule dead (Jack 2026-12-13). But
        // requiring `target == selection` left every
        // folded section （已缓存 on the phone bar)
        // outside the guard, so each tap reset More's
        // path and re-switched/reloaded the page
        // already showing (Jack 2026-12-14). Proof is
        // the recorded More target with More's stack
        // exactly one deep — that page is up.
        // Coda's `slide` likewise cancels when the tab
        // does not change (IOSMainWindow.swift:
        // 1269-1276, guard `selectedTab != from`).
        let foldedShowing = selection == .more
            && !barTabs.contains(target)
            && moreShortcutTarget == target
            && paths[.more]?.count == (shortcut == .recommend || shortcut == .explore ? 1 : 2)
        if shortcut == landscapeShortcut, target == selection || foldedShowing {
            chromeShortcut = shortcut
            // Folded page already up: a true no-op —
            // resetting More's path is the reload.
            if foldedShowing { return }
            if shortcut == .cloud || shortcut == .recents
                || shortcut == .downloaded || shortcut == .collections {
                // Already on a trailing page: a true no-op, never
                // a pop back to the library root.
                return
            } else if shortcut == .library {
                paths[.library] = NavigationPath()
            } else if barTabs.contains(target) {
                paths[target] = NavigationPath()
            }
            return
        }
        // Left/right by capsule order (Coda
        // `openShortcut`, IOSMainWindow.swift:1215-1219:
        // forward when the target shortcut sits at or
        // after the current one in leading+trailing;
        // no current shortcut counts as the first).
        // Coda's native push reads the tab order
        // instead (:1278), which agrees with the
        // capsule order whenever its tab actually
        // changes; Aloha's shortcut sections fold into
        // More, where the tab order would send every
        // switch the same way, so the capsule order —
        // the order Jack sees — drives the push.
        let forward = shortcut.orderIndex >= (landscapeShortcut?.orderIndex ?? 0)
        // The row above pushes the same way (Coda
        // `slide`, IOSMainWindow.swift:1261-1263).
        AlohaPageSlideDirection.set(forward)
        chromeShortcut = shortcut
        shortcutAppliedAt = Date()
        // Snapshot before the switch covers the tab
        // view's cross-fade; the push runs once the
        // target page is in (`AlohaPageSlide`, Coda
        // `NativeTabPush`). The visible tab is the
        // section itself, or More when it folds there.
        let visible = barTabs.contains(target) ? target : .more
        // Coda `slide` hidesOld/hidesNew (IOSMainWindow.swift:
        // 1270-1283): a page under a Cover Flow row, before or
        // after, is never shown in landscape — its picture and
        // live rendering stay out of the push, which is the
        // snapshot transition's whole point. Rendering page +
        // picture + live row together made switching laggier
        // than before the root row (Jack 2026-12-13).
        let rowBefore = landscape && coverFlowCenter.top != nil
            && coverFlowCenter.top?.current == landscapeShortcut
        let rowAfter: Bool = switch shortcut {
        // 已下载/缓存 is a row page too (Coda
        // PhoneCoverFlow.swift:165-167 .downloaded ->
        // .songs; DownloadedMusicView.swift:76-77):
        // hidesNew like the other trailing rows, or
        // the portrait cache page shows under the
        // push and the leaving row covers it.
        case .library, .cloud, .recents, .downloaded, .collections: true
        case .recommend, .explore: false
        }
        let rowInvolved = rowBefore || rowAfter
        // Coda `slide` whole set (IOSMainWindow.swift:
        // 1252-1291): prepare the snapshot BEFORE the
        // change in every case (not tapped, not reduce
        // motion, :1260); hidesOld/hidesNew (:1270-1283)
        // keep a page under a row from ever showing,
        // while picture/container/row all push on the
        // one PageSlide timing. Skipping prepare when a
        // row was involved left the swapped-in portrait
        // page bare in the strip the row had not reached.
        let prepared = reduceMotion ? nil : AlohaPageSlide.prepare()
        // The push supplies the motion, so the switch
        // itself (selection, More path, pop-to-root)
        // must not also animate under it: a still
        // transaction, as Coda opens the page behind
        // Cover Flow's picture (PhoneCoverFlow.swift:
        // 413-415). `animation = nil` alone left the
        // navigation stack's own push running inside
        // the container, against the page push.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        // A switch expression cannot be a function
        // argument (Build #296 red); bind it first.
        let libraryRoute: AlohaLibraryRoute? = switch shortcut {
        case .cloud: .cloud
        case .recents: .recents
        case .downloaded: .downloaded
        case .collections: .collections
        case .recommend, .explore, .library: nil
        }
        withTransaction(transaction) {
            if shortcut == .library {
                paths[.library] = NavigationPath()
            }
            openSection(target, libraryRoute: libraryRoute)
        }
        if let prepared, let index = barTabs.firstIndex(of: visible) {
            prepared.run(forward: forward, tab: index,
                         hidesOld: rowBefore, hidesNew: rowAfter)
        } else {
            prepared?.cancel()
            // No picture could be prepared: Coda's
            // fallback push transition on the container
            // (IOSMainWindow.swift:1285,1390-1398).
            if !reduceMotion { AlohaPageSlide.push(forward: forward) }
        }
    }

    /// Leading chrome capsule (Jack 2026-12-21): the
    /// project tab bar — first three editable tabs plus
    /// …More. A bar tab switches exactly as a native
    /// bar tap does (`selectionBinding`: reselect pops
    /// to root, push by bar order); a section the
    /// trimmed bar folds into More opens there, as a
    /// shortcut tap does.
    private func applyChromeTab(_ tab: MainTab) {
        guard miniBarStyle == .coda else { return }
        if tab == .more || barTabs.contains(tab) {
            selectionBinding.wrappedValue = tab
            return
        }
        // Folded section already showing: no-op, never
        // a reload (same guard as the shortcut path).
        if selection == .more, moreShortcutTarget == tab,
           paths[.more]?.count == 1 { return }
        let arranged = MainTab.arranged(slots: slots)
        let order = arranged.bar + arranged.more
        let forward = (order.firstIndex(of: tab) ?? 0)
            >= (order.firstIndex(of: selection) ?? 0)
        AlohaPageSlideDirection.set(forward)
        chromeShortcut = switch tab {
        case .recommend: .recommend
        case .explore: .explore
        case .library: .library
        case .history: .recents
        case .cache: .downloaded
        case .favorites: .collections
        default: nil
        }
        shortcutAppliedAt = Date()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { openSection(tab) }
        if !reduceMotion { AlohaPageSlide.push(forward: forward) }
    }

    private func openSection(_ tab: MainTab, libraryRoute: AlohaLibraryRoute? = nil) {
        if barTabs.contains(tab) {
            // Leaving a folded shortcut page for a bar
            // section pops it out of More, as Coda's
            // back pops `libraryPath`
            // (IOSMainWindow.swift:1015,1293-1305: the
            // destination is gone, the next tap pushes
            // afresh). Left in More's stack, it stayed
            // the top while another tab showed, and
            // the next folded tap resurfaced it instead
            // of its own page （下载→返回→最近去了已缓存
            // 的歌曲页，反过来一样，Jack 2026-12-16,
            // still so in 288). Only the base page
            // itself (one deep): a detail the user
            // pushed over it is their navigation and
            // stays; 云盘/收藏 sit two deep and are
            // handled by the stack reset below.
            if selection == .more, moreShortcutTarget != nil,
               paths[.more]?.count == 1 {
                paths[.more] = NavigationPath()
                moreShortcutTarget = nil
            }
            // 云盘/收藏： library path = [.cloud] /
            // [.collections] (Coda applyShortcut,
            // IOSMainWindow.swift:1293-1303); other
            // sections pop to root when already selected.
            if let libraryRoute {
                paths[tab] = NavigationPath([libraryRoute])
            } else if selection == tab {
                paths[tab] = NavigationPath()
            }
            selection = tab
        } else {
            var path = NavigationPath()
            path.append(tab)
            if let libraryRoute { path.append(libraryRoute) }
            // A folded page is still More's top, left
            // there when the showing tab switched away
            // without the pop above (a native bar tap,
            // or 云盘/收藏 two deep). Coda's back pops
            // `libraryPath` (IOSMainWindow.swift:1015,
            // 1298-1304), so its destination is gone
            // and the next tap pushes afresh.
            // Replacing that stale top while More is
            // not the showing tab does not take: the
            // same page never re-appears (its Cover
            // Flow publisher deactivated when it
            // disappeared, and the root overlay's
            // opaque cover sat over a blank page —
            // Jack 2026-12-16: 收藏→返回→下载空页，
            // 右三键都一样）, and a different page is
            // not pushed either, so the stale page
            // itself resurfaces （下载→返回→最近去了
            // 已缓存的歌曲页，反过来一样）. Clearing
            // and re-pushing next turn (288) still
            // crossed: the clear, the tab switch back
            // to More and the re-push coalesced into
            // one stack update, which the appearing
            // stack read as the same top replacement.
            // Rebuild More's stack instead — a fresh
            // identity carrying the target path has
            // no stale top to resurface.
            let staleTop = selection != .more
                && (paths[.more]?.count ?? 0) > 0
            if staleTop { moreStackID += 1 }
            selection = .more
            moreShortcutTarget = tab
            paths[.more] = path
        }
    }

    private func openLaunchPage() {
        guard !openedLaunchPage else { return }
        openedLaunchPage = true
        guard selection != .more, !barTabs.contains(selection),
              moreTabs.contains(selection) else { return }
        moreShortcutTarget = selection
        paths[.more] = NavigationPath([selection])
    }

    /// A section's own page pushed in More (Yingxia
    /// `navigationDestination(for: AppSection.self)`,
    /// App/RootView.swift:444-447): the same pages the More
    /// tiles push (`AppMorePage.destination`).
    @ViewBuilder
    private func moreDestination(_ tab: MainTab, path: Binding<NavigationPath>) -> some View {
        Group {
        switch tab {
        case .home:
            // Embedded in More's stack, riding its path —
            // a stack of its own here would not open
            // (Yingxia RootView.swift:447-452,805-806).
            AlohaRootView(viewModel: viewModel, homePath: path, embedded: true,
                          browseStackID: MainTab.more.rawValue)
        // The hosting stack's path, so a playlist row
        // appends its value route (`AlohaHomeRoute`,
        // Coda DestinationsModifier, Navigation.swift:
        // 195-203) instead of the anonymous presentation
        // a pathless page falls back to — rotation /
        // background return then restore the open
        // playlist in More's stack too.
        case .playlists: MyPlaylistsView(viewModel: viewModel, path: path)
        case .search: AppSearchPage(viewModel: viewModel)
        case .history: HistoryAllView(viewModel: viewModel)
        case .favorites: AlohaCollectionsRootView(viewModel: viewModel)
        case .cache:
            AlohaDownloadsEntryView(viewModel: viewModel)
        case .recommend: AlohaRecommendView(viewModel: viewModel)
        case .explore: AlohaExploreView(viewModel: viewModel)
        case .report: AlohaListeningReportView(viewModel: viewModel)
        case .library: AlohaLibraryView(viewModel: viewModel)
        case .festival: FestivalPageView(viewModel: viewModel)
        case .settings: settingsPage(path: path)
        case .more: EmptyView()
        }
        }
        .onAppear {
            // A folded section entered by More tile marks
            // its capsule shortcut, as Coda's bar keeps
            // the tab marked on pages below it
            // (IOSMainWindow.swift:1033-1034) — without
            // this the lens sat on the previous shortcut
            // over the folded page, and the next capsule
            // tap pushed the wrong way.
            guard selection == .more else { return }
            // 云盘/收藏 folded: the library page under
            // the pushed page must not overwrite the
            // mark (path [library, cloud/collections]).
            if tab == .library,
               chromeShortcut == .cloud || chromeShortcut == .recents
                   || chromeShortcut == .downloaded || chromeShortcut == .collections,
               (paths[.more]?.count ?? 0) >= 2 { return }
            moreShortcutTarget = tab
            chromeShortcut = switch tab {
            case .recommend: .recommend
            case .explore: .explore
            case .library: .library
            case .history: .recents
            case .cache: .downloaded
            case .favorites: .collections
            default: nil
            }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: MainTab) -> some View {
        switch tab {
        case .home:
            AlohaRootView(viewModel: viewModel, homePath: pathBinding(.home),
                          browseStackID: MainTab.home.rawValue)
        case .playlists:
            tabStack(.playlists, path: pathBinding(.playlists)) {
                MyPlaylistsView(viewModel: viewModel, path: pathBinding(.playlists))
            }
        case .search:
            tabStack(.search, path: pathBinding(.search)) { AppSearchPage(viewModel: viewModel) }
        case .history:
            tabStack(.history, path: pathBinding(.history)) { HistoryAllView(viewModel: viewModel) }
        case .favorites:
            // In the bar or folded into More, 收藏 is the
            // same collections page (Jack 2026-12-16:
            // 标签栏收藏同步） — liked songs live on its
            // first card, not as the tab's own page.
            tabStack(.favorites, path: pathBinding(.favorites)) {
                AlohaCollectionsRootView(viewModel: viewModel)
            }
        case .cache:
            tabStack(.cache, path: pathBinding(.cache)) {
                AlohaDownloadsEntryView(viewModel: viewModel)
            }
        case .recommend:
            tabStack(.recommend, path: pathBinding(.recommend)) { AlohaRecommendView(viewModel: viewModel) }
        case .explore:
            tabStack(.explore, path: pathBinding(.explore)) { AlohaExploreView(viewModel: viewModel) }
        case .report:
            tabStack(.report, path: pathBinding(.report)) { AlohaListeningReportView(viewModel: viewModel) }
        case .library:
            tabStack(.library, path: pathBinding(.library)) { AlohaLibraryView(viewModel: viewModel) }
        case .festival:
            tabStack(.festival, path: pathBinding(.festival)) { FestivalPageView(viewModel: viewModel) }
        case .settings:
            tabStack(.settings, path: pathBinding(.settings), showsGear: false) { settingsPage(path: pathBinding(.settings)) }
        case .more:
            // `moreStackID` rebuilds this stack when a
            // stale folded top must not resurface
            // (`openSection`); ordinary switches keep
            // the same stack and its state.
            tabStack(.more, path: pathBinding(.more)) {
                AppMorePage(viewModel: viewModel, model: model, entries: moreTabs,
                            path: pathBinding(.more))
            }
            .id(moreStackID)
        }
    }

    private func settingsPage(path: Binding<NavigationPath>) -> some View {
        SettingsView(
            settingsStore: model.settingsStore,
            subscription: model.subscription,
            lxSources: model.lxSources,
            extSources: model.extSources,
            healthStore: model.healthStore,
            player: viewModel.player,
            ownModel: MusicOwnModel.shared,
            dataDirectory: model.environment.dataDirectory,
            viewModel: viewModel,
            preservesRoute: true, navPath: path)
        // Settings carries no `alohaPlayerInset` (Yingxia
        // settings has no mini bar); in landscape with the
        // Coda set picked it still keeps the chrome bar's
        // clearance.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Height alone: Coda's ordinary-page
            // clearance (IOSMainWindow.swift:1104,1355).
            if showsChromeBar { Color.clear.frame(height: 52) }
        }
    }

    /// One main-navigation stack: album/artist destinations,
    /// the add-to-playlist sheet and playlist prompts ride on
    /// every tab, as they do on the home root, so a menu action
    /// on any tab lands on that tab.
    private func tabStack<Content: View>(_ tab: MainTab, path: Binding<NavigationPath>, showsGear: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: path) {
            content()
                // Settings gear in the iOS auxiliary
                // navigation bar (Jack 2026-12-21):
                // system secondary action slot on each
                // tab root, hidden on the settings tab
                // and while the gear sheet shows.
                .alohaSettingsGearToolbar(
                    shows: showsGear && !showGearSettings
                        && !(selection == .more
                             && moreShortcutTarget == .settings
                             && (paths[.more]?.count ?? 0) > 0)) {
                    showGearSettings = true
                }
                // Any section can be moved into More, so any
                // can be pushed there (Yingxia RootView.swift:
                // 444-447) — the launch page folded into More
                // opens this way.
                .navigationDestination(for: MainTab.self) { moreDestination($0, path: path) }
                // Recommend/explore subpages as path values
                // (Coda DestinationsModifier, Navigation.swift:
                // 195-203), so rotation rebuilding this stack
                // restores them instead of the section home.
                .alohaBrowseDestinations(viewModel: viewModel, stackID: tab.rawValue)
                .navigationDestination(isPresented: Binding(
                    get: { viewModel.albumDestination != nil
                        && viewModel.albumOwnerStackID == tab.rawValue },
                    set: { if !$0, viewModel.albumOwnerStackID == tab.rawValue {
                        viewModel.albumDestination = nil
                    } }
                )) {
                    if let collection = viewModel.albumDestination {
                        MusicCollectionView(collection: collection, viewModel: viewModel)
                    }
                }
                .navigationDestination(isPresented: Binding(
                    get: { viewModel.artistDestination != nil
                        && viewModel.artistOwnerStackID == tab.rawValue },
                    set: { if !$0, viewModel.artistOwnerStackID == tab.rawValue {
                        viewModel.artistDestination = nil
                    } }
                )) {
                    if let name = viewModel.artistDestination {
                        MusicArtistView(name: name, viewModel: viewModel)
                    }
                }
        }
        .musicPlaylistPrompts(viewModel: viewModel)
        .sheet(item: $viewModel.addToPlaylistTrack) { track in
            // Same branch as the home root (AlohaHomeView):
            // 沉浸 收藏… opens Coda's AddToPlaylistSheet
            // (TrackList.swift:558-561, 1084-1112), 默认
            // Yingxia's. This tabStack sheet is the one
            // 探索/推荐/音乐库 menus actually present from,
            // so without the branch they opened the Yingxia
            // sheet in 沉浸 too (Jack 2026-12-22).
            if miniBarStyle == .coda {
                AlohaCodaAddToPlaylistSheet(
                    track: track, viewModel: viewModel,
                    accent: viewModel.settingsStore.settings.themeAccent)
            } else {
                AddToPlaylistSheet(track: track, viewModel: viewModel)
            }
        }
    }
}

/// Yingxia `MoreLayout` (App/MoreView.swift:177-181): tiles
/// or one list of rows, remembered (`more.layout`,
/// MoreView.swift:188-190; Aloha key `aloha.moreLayout`).
/// Yingxia `LiftButtonStyle` (App/GlassKit.swift:976-993):
/// press/hover opacity feedback on More tiles and rows.
/// Sets `\.iconActive` (GlassKit.swift:839-847) so Kubai
/// artwork plays while pressed.
private struct LiftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { LiftBody(configuration: configuration) }
    struct LiftBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        var body: some View {
            configuration.label
                .environment(\.iconActive, configuration.isPressed || hovering)
                .opacity(configuration.isPressed ? 0.72 : (hovering ? 0.88 : 1))
                .animation(.smooth(duration: 0.22), value: hovering)
                .animation(.smooth(duration: 0.15), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// Yingxia `MoreLayout` (App/MoreView.swift:311-331): tiles
/// in three sizes, or one list of rows (#2849, #11350);
/// `tiles` is the large one, as saved before there were
/// others, so a saved value keeps its form.
private enum MoreLayout: String, CaseIterable, Identifiable {
    case tiles, medium, small, list
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tiles: L.string("more.layout.tiles")
        case .medium: L.string("more.layout.medium")
        case .small: L.string("more.layout.small")
        case .list: L.string("more.layout.list")
        }
    }
    var symbol: String {
        switch self {
        case .tiles: "square.grid.2x2"
        case .medium: "rectangle.grid.1x2"
        case .small: "square.grid.3x3"
        case .list: "list.bullet"
        }
    }
    static let mediumColumns = [GridItem(.adaptive(minimum: 150), spacing: 10)]
    static let smallColumns = [GridItem(.adaptive(minimum: 76), spacing: 12, alignment: .top)]
}

/// More (Yingxia App/MoreView.swift:183-248): the sections not
/// in the tab bar as two-column tiles on the themed canvas
/// (`screenBackdrop`, GlassKit.swift:712-714; Aloha
/// `ThemeBackdrop`, Classic included). Overflow only (Jack
/// 2026-12-11 19:35 HST): phone bar History / Favorites /
/// Cache / Settings; wide Duo bar Settings alone. Pairs per
/// row, an odd last tile spans the row
/// (MoreView.swift:208-218); Settings is that wide tile and
/// shows the version, as Yingxia's wide Settings tile does
/// (MoreView.swift:363-366). The big-card settings page comes
/// later (Jack 2026-12-11 17:16 HST); the Settings card
/// pushes the card settings page in this tab's stack — no
/// sheet/floating window (Jack 2026-12-11 19:11 HST).
private struct AppMorePage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject var downloadsStore: DownloadsStore
    let model: AppModel
    let entries: [MainTab]
    /// More's own stack path, handed to My Playlists so
    /// its rows push value routes in this stack
    /// (`AlohaHomeRoute`, Navigation.swift:195-203).
    let path: Binding<NavigationPath>
    @State private var historyCount: Int?

    init(viewModel: AlohaViewModel, model: AppModel, entries: [MainTab],
         path: Binding<NavigationPath>) {
        self.viewModel = viewModel
        self.entries = entries
        self.path = path
        self.downloadsStore = viewModel.downloadsStore
        self.model = model
    }
    @AppStorage("aloha.moreLayout") private var layout = MoreLayout.tiles
    @AppStorage(TabIconChoices.key) private var storedIcons = ""
    @State private var showsTabBarEditor = false

    private var settings: PluginSettings { viewModel.settingsStore.settings }

    /// Overflow destinations, shared by both layouts so tiles
    /// and list never drift (same titles/icons/tints/counts/
    /// actions).
    private func tint(_ entry: MainTab) -> Color {
        // One definition for every section, More's
        // Coda sections included （推荐/探索/报告/音乐库/
        // 设置）: the theme glyphTint (SettingsView.swift
        // `AlohaMainTab.glyphTint`, Yingxia MoreView.swift:
        // 100-121 made theme-derived). A local switch
        // here left those five grey and playlists on the
        // accent instead of its cyan.
        entry.glyphTint(settings)
    }

    private func count(_ entry: MainTab) -> Int? {
        switch entry {
        case .history: historyCount
        case .favorites: viewModel.favorites.tracks.count
            + viewModel.favorites.collections.count
            + viewModel.favorites.artists.count
        case .cache: downloadsStore.tracks.count
        case .playlists: viewModel.playlists.count
        default: nil
        }
    }

    @ViewBuilder
    private func destination(_ entry: MainTab) -> some View {
        switch entry {
        case .search: AppSearchPage(viewModel: viewModel)
        case .history: HistoryAllView(viewModel: viewModel)
        case .favorites: AlohaCollectionsRootView(viewModel: viewModel)
        case .cache: AlohaDownloadsEntryView(viewModel: viewModel)
        // Overflow sections keep their real pages (Jack
        // 2026-12-11 22:16 HST: My Playlists from More was a
        // blank page — this switch returned EmptyView for
        // home/playlists). Yingxia More pushes the
        // section's own page (App/MoreView.swift:183-248).
        case .home: AlohaRootView(viewModel: viewModel, homePath: path, embedded: true,
                                  browseStackID: MainTab.more.rawValue)
        case .playlists: MyPlaylistsView(viewModel: viewModel, path: path)
        case .recommend: AlohaRecommendView(viewModel: viewModel)
        case .explore: AlohaExploreView(viewModel: viewModel)
        case .report: AlohaListeningReportView(viewModel: viewModel)
        case .library: AlohaLibraryView(viewModel: viewModel)
        case .festival: FestivalPageView(viewModel: viewModel)
        case .more: EmptyView()
        case .settings: SettingsView(
            settingsStore: model.settingsStore,
            subscription: model.subscription,
            lxSources: model.lxSources,
            extSources: model.extSources,
            healthStore: model.healthStore,
            player: viewModel.player,
            ownModel: MusicOwnModel.shared,
            dataDirectory: model.environment.dataDirectory,
            viewModel: viewModel, navPath: path)
        }
    }

    /// Every entry pushes in the More tab's stack, Settings
    /// included (no floating sheet).
    @ViewBuilder
    private func entryLink<Label: View>(_ entry: MainTab, @ViewBuilder label: () -> Label) -> some View {
        // Value push (Coda Destination, Navigation.swift:
        // 148-174): an anonymous link is not in More's path
        // and rotation dropped the section back to More.
        NavigationLink(value: entry) { label() }
            .buttonStyle(LiftButtonStyle())
    }

    private func tile(_ entry: MainTab, wide: Bool = false) -> some View {
        // Picked icon (Yingxia MoreView.swift:444-447):
        // Kubai tiles draw the picked artwork (or symbol),
        // System Symbols tiles the picked symbol.
        MoreTile(title: entry.title,
                 icon: entry.symbol(in: TabIconChoices(stored: storedIcons)),
                 kubai: entry.tileGlyph(in: TabIconChoices(stored: storedIcons)),
                 tint: tint(entry),
                 count: count(entry),
                 badge: entry == .festival && AlohaFestivals.shared.isNew,
                 size: layout,
                 version: entry == .settings && wide
                     ? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
                         .map { String(format: L.string("more.version"), $0) }
                     : nil)
    }

    /// Yingxia `MoreRow` (App/MoreView.swift:248-289): icon
    /// (SectionGlyph 26 in a 30 frame, :265), name, count,
    /// chevron; 52pt row, 14pt radius, primary 6% fill.
    /// Settings shows no count/version in list form
    /// (:276-282: badge or count only).
    private func row(_ entry: MainTab) -> some View {
        HStack(spacing: 12) {
            MoreRowGlyph(entry: entry, tint: tint(entry))
            Text(entry.title).font(.body.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            if entry == .festival, AlohaFestivals.shared.isNew {
                // Yingxia NewBadge gift (App/MoreView.swift:
                // 469,495; App/Updates.swift:774-784).
                Image(systemName: "gift.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(settings.themePalette.onAccent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(settings.themeAccent, in: Capsule())
                    .accessibilityLabel(L.string("New"))
            } else if let count = count(entry) {
                Text(count, format: .number).font(.subheadline).monospacedDigit()
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).frame(height: 52)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.06)) }
        .contentShape(.rect(cornerRadius: 14))
    }

    /// Yingxia `entries` (App/MoreView.swift:408-431).
    @ViewBuilder private var entriesView: some View {
        switch layout {
        case .tiles:
            VStack(spacing: 12) {
                // Pairs; an odd last tile spans the row
                // instead of leaving a hole.
                ForEach(Array(stride(from: 0, to: entries.count, by: 2)), id: \.self) { start in
                    HStack(spacing: 12) {
                        let row = entries[start..<min(start + 2, entries.count)]
                        ForEach(row, id: \.self) { entry in
                            entryLink(entry) { tile(entry, wide: row.count == 1) }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .medium:
            LazyVGrid(columns: MoreLayout.mediumColumns, spacing: 10) {
                ForEach(entries, id: \.self) { entry in entryLink(entry) { tile(entry) } }
            }
        case .small:
            LazyVGrid(columns: MoreLayout.smallColumns, spacing: 18) {
                ForEach(entries, id: \.self) { entry in entryLink(entry) { tile(entry) } }
            }
            .padding(.top, 4)
        case .list:
            LazyVStack(spacing: 12) {
                ForEach(entries, id: \.self) { entry in entryLink(entry) { row(entry) } }
            }
            .padding(.horizontal, 2)
        }
    }

    var body: some View {
        ScrollView {
            // One size gives way to another as a whole:
            // nothing slides across the page (Yingxia
            // MoreView.swift:353-356 entries + transition).
            VStack(spacing: 0) {
                entriesView.id(layout).transition(.opacity)
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: settings) }
        .alohaPlayerInset(player: viewModel.player)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(L.string("more.layout"), selection: $layout.animation(.smooth(duration: 0.35))) {
                        ForEach(MoreLayout.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.inline)
                    // Yingxia More menu (Jack 2026-12-20
                    // screenshot, newer than local source
                    // MoreView.swift:232-245): divider, then
                    // Edit Tab Bar with the up/down glyph.
                    Divider()
                    Button { showsTabBarEditor = true } label: {
                        Label {
                            Text(L.string("settings.appearance.editTabBar"))
                        } icon: {
                            Image(systemName: "arrow.up.arrow.down")
                                .foregroundStyle(settings.themeAccent)
                        }
                    }
                } label: {
                    Label(L.string("more.layout"), systemImage: layout.symbol)
                }
                .accessibilityIdentifier("more.layout")
            }
        }
        .navigationDestination(isPresented: $showsTabBarEditor) {
            AlohaTabBarEditorPage(settingsStore: viewModel.settingsStore)
        }
        .task { historyCount = await viewModel.loadAllHistory().count }
        .onAppear { Task { historyCount = await viewModel.loadAllHistory().count } }
    }
}

/// Yingxia `MoreTile` (App/MoreView.swift:337-385):
/// Reminders-style tile — icon and count on top, name below,
/// washed in the section's colour (`glyphTint`,
/// MoreView.swift:100-121; search blue / history Brand.amber /
/// favorites Brand.rose / downloads Brand.teal / settings gray
/// 0.56). Aloha has no Kubai artwork, so the symbol form
/// Yingxia itself uses with Icon Style > System Symbols
/// (`SectionGlyph` size 38 in a 42 frame, MoreView.swift:352).
private struct MoreRowGlyph: View {
    let entry: MainTab
    let tint: Color
    @AppStorage(IconStyle.key) private var style = IconStyle.kubai
    @AppStorage(TabIconChoices.key) private var storedIcons = ""
    var body: some View {
        // Yingxia MoreRow :270-274: kubai GlyphTile 30 /
        // system SectionGlyph 26 in 30 frame; the glyph is
        // the one picked in Edit Tab Bar > Icons
        // (MoreView.swift:352-355, #5525).
        if style == .kubai {
            GlyphTile(symbol: entry.tileGlyph(in: TabIconChoices(stored: storedIcons)), tint: tint, size: 30)
        } else {
            SectionGlyph(icon: entry.symbol(in: TabIconChoices(stored: storedIcons)), tint: tint, size: 26)
                .frame(width: 30, height: 30)
        }
    }
}

private struct MoreTile: View {
    let title: String
    let icon: String
    let kubai: String
    let tint: Color
    @AppStorage(IconStyle.key) private var style = IconStyle.kubai
    let count: Int?
    var badge = false
    var size = MoreLayout.tiles
    var version: String? = nil

    @ViewBuilder private func glyph(_ glyphSize: CGFloat, alignment: Alignment = .center) -> some View {
        if style == .kubai {
            GlyphTile(symbol: kubai, tint: tint, size: glyphSize)
        } else {
            SectionGlyph(icon: icon, tint: tint, size: glyphSize - 4)
                .frame(width: glyphSize, height: glyphSize, alignment: alignment)
        }
    }

    private var detail: String? {
        count.flatMap { $0 > 0 ? $0.formatted() : nil } ?? version
    }

    private func wash(_ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.03)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    @ViewBuilder private var corner: some View {
        if badge {
            Circle().fill(.red).frame(width: 11, height: 11)
                .accessibilityLabel(L.string("New"))
        }
    }

    /// Yingxia `MoreSmallerTile` (App/MoreView.swift:
    /// 581-647): medium icon beside name/detail, small
    /// icon plate over the name.
    @ViewBuilder private var smaller: some View {
        if size == .small {
            VStack(spacing: 7) {
                glyph(34)
                    .frame(width: 62, height: 62)
                    .background { wash(18) }
                    .contentPanel(cornerRadius: 18)
                    .overlay(alignment: .topTrailing) { corner.offset(x: 3, y: -3) }
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(badge ? L.string("New") : detail ?? "")
        } else {
            HStack(spacing: 9) {
                glyph(30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        .lineLimit(detail == nil ? 2 : 1).minimumScaleFactor(0.85)
                    if let detail {
                        Text(detail).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                corner
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background { wash(18) }
            .contentPanel(cornerRadius: 18)
            .contentShape(.rect(cornerRadius: 18))
        }
    }

    var body: some View {
        if size != .tiles {
            smaller
        } else {
            large
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                // Yingxia MoreTile :348-352: kubai GlyphTile 42 /
                // system SectionGlyph 38 in 42 frame topLeading.
                Group {
                    if style == .kubai {
                        GlyphTile(symbol: kubai, tint: tint, size: 42)
                    } else {
                        SectionGlyph(icon: icon, tint: tint, size: 38)
                            .frame(width: 42, height: 42, alignment: .topLeading)
                    }
                }
                Spacer(minLength: 0)
                if badge {
                    Image(systemName: "gift.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(tint, in: Capsule())
                        .accessibilityLabel(L.string("New"))
                } else if let version {
                    Text(version).font(.subheadline.weight(.medium)).monospacedDigit()
                        .foregroundStyle(.secondary).lineLimit(1)
                } else if let count {
                    Text(count, format: .number)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit().lineLimit(1)
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
            Text(title)
                .font(.body.weight(.semibold)).foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 104, maxHeight: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.03)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .contentPanel(cornerRadius: 22)
        .contentShape(.rect(cornerRadius: 22))
    }
}

/// Global Search: the existing search page with its own field.
/// No focus on arrival (Jack 2026-12-13) — the keyboard only
/// comes up when the search field itself is tapped. The home
/// page keeps its inline search.
private struct AppSearchPage: View {
    @ObservedObject var viewModel: AlohaViewModel

    var body: some View {
        // 沉浸 Coda 探索 search, 经典 Yingxia global search
        // (Jack 2026-12-17, AlohaGlobalSearchPage). No focus
        // on arrival in either style — the keyboard only
        // comes up when the field itself is tapped.
        AlohaGlobalSearchPage(viewModel: viewModel)
    }
}


/// iOS 26 tab-bar minimize on scroll (Yingxia GlassKit.swift:
/// 307-310); a no-op before iOS 26.
/// The tab form, fixed by the mini-bar set (see the
/// call site): 沉浸 `.tabBarOnly` (iOS 18) in every
/// morphology — pages full-width with no sidebar safe
/// area, the chrome bar replacing the hidden bar in
/// landscape; 经典 `.sidebarAdaptable`, Duo's sidebar.
/// Rotation and fold never switch it, so the TabView
/// is never rebuilt by a turn (Coda has no form switch,
/// IOSMainWindow.swift:1092-1137). Below iOS 18 there
/// is no sidebar form to remove.
private struct AlohaTabFormModifier: ViewModifier {
    let immersive: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            if immersive {
                content.tabViewStyle(.tabBarOnly)
            } else {
                content.tabViewStyle(.sidebarAdaptable)
            }
        } else {
            content
        }
    }
}

private struct TabBarCollapseModifier: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.tabBarMinimizeBehavior(enabled ? .onScrollDown : .never)
        } else {
            content
        }
    }
}


/// Yingxia `TabBarScrollUpWatcher` (App/TabBarScrollUp.swift:
/// 5-24, RootView.swift:299-306): iOS 26 minimizing brings
/// the bar back only at the very top or by tapping the
/// small button, so a downward drag (scrolling back up)
/// expands it again — minimizing off for a moment on the
/// tab bar controller itself, then back on for the next
/// scroll down. Not while it is still minimizing: switched
/// within ~0.8s of the mini player going inline, UIKit
/// left the accessory expanded over the tabs (Yingxia
/// :11-14), so a scroll up that soon waits until the
/// accessory has been inline a second, and is dropped if
/// the page scrolls down again meanwhile. The drag is
/// watched on the window beside every scroll view's pan,
/// so no page reports its scrolling.
private struct AlohaTabBarScrollUpWatcher: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }
    func updateUIView(_ view: Anchor, context: Context) {}
    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) {
        coordinator.detach()
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Anchor: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(self)
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var anchor: UIView?
        private var pan: UIPanGestureRecognizer?
        private var fired = false
        private var link: CADisplayLink?
        private var step = Step.idle
        private var since: CFTimeInterval = 0
        private var behavior = 0
        private weak var tabs: UITabBarController?
        private weak var accessory: UIView?
        private var registration: (any UITraitChangeRegistration)?
        private var inlineSince: CFTimeInterval = 0

        private enum Step {
            case idle
            case waiting
            case expanding(tries: Int)
            case checking(tries: Int)
        }

        func attach(_ anchor: UIView) {
            guard anchor.window !== pan?.view else { return }
            detach()
            guard let window = anchor.window else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            pan.cancelsTouchesInView = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            pan.name = "aloha.tabBar.scrollUp"
            window.addGestureRecognizer(pan)
            self.pan = pan
            self.anchor = anchor
        }

        func detach() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            stop()
        }

        private func scrolledUp() {
            guard #available(iOS 26, *), case .idle = step,
                  let tabs = Self.tabBarController(in: anchor?.window?.rootViewController)
            else { return }
            follow(tabs)
            let behavior = tabs.tabBarMinimizeBehavior
            guard behavior != .never else { return }
            self.tabs = tabs
            self.behavior = behavior.rawValue
            since = CACurrentMediaTime()
            if settled { expand(tabs) } else { go(.waiting) }
        }

        private func scrolledDown() {
            guard case .waiting = step else { return }
            stop()
        }

        @available(iOS 26, *)
        private func expand(_ tabs: UITabBarController) {
            tabs.tabBarMinimizeBehavior = .never
            go(.expanding(tries: 0))
        }

        private func go(_ next: Step) {
            step = next
            since = CACurrentMediaTime()
            guard link == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func stop() {
            link?.invalidate()
            link = nil
            step = .idle
        }

        @objc private func tick() {
            guard #available(iOS 26, *), let tabs else { return stop() }
            advance(tabs)
        }

        @available(iOS 26, *)
        private func advance(_ tabs: UITabBarController) {
            let waited = CACurrentMediaTime() - since
            switch step {
            case .idle:
                stop()
            case .waiting:
                if settled || waited > 1.5 { expand(tabs) }
            case .expanding(let tries):
                guard waited > 0.4 else { return }
                if tabs.tabBarMinimizeBehavior == .never {
                    tabs.tabBarMinimizeBehavior =
                        .init(rawValue: behavior) ?? .automatic
                }
                go(.checking(tries: tries))
            case .checking(let tries):
                guard waited > 0.7 else { return }
                if Self.accessoryInBarRow(tabs), tries < 2 {
                    tabs.tabBarMinimizeBehavior = .never
                    go(.expanding(tries: tries + 1))
                } else {
                    stop()
                }
            }
        }

        private var settled: Bool {
            inlineSince == 0 || CACurrentMediaTime() - inlineSince >= 1
        }

        @available(iOS 26, *)
        private func follow(_ tabs: UITabBarController) {
            let content = tabs.bottomAccessory?.contentView
            guard content !== accessory else { return }
            if let registration, let accessory {
                accessory.unregisterForTraitChanges(registration)
            }
            registration = nil
            accessory = content
            guard let content else { return inlineSince = 0 }
            inlineSince = content.traitCollection.tabAccessoryEnvironment == .inline
                ? CACurrentMediaTime() : 0
            registration = content.registerForTraitChanges(
                [UITraitTabAccessoryEnvironment.self]
            ) { [weak self] (view: UIView, _: UITraitCollection) in
                let inline = view.traitCollection.tabAccessoryEnvironment == .inline
                MainActor.assumeIsolated {
                    self?.inlineSince = inline ? CACurrentMediaTime() : 0
                }
            }
        }

        @available(iOS 26, *)
        private static func accessoryInBarRow(_ tabs: UITabBarController) -> Bool {
            guard let content = tabs.bottomAccessory?.contentView,
                  content.window != nil,
                  content.traitCollection.tabAccessoryEnvironment == .regular
            else { return false }
            let accessory = content.convert(content.bounds, to: nil)
            let bar = tabs.tabBar.convert(tabs.tabBar.bounds, to: nil)
            return accessory.midY > bar.minY
        }

        private static func tabBarController(
            in controller: UIViewController?
        ) -> UITabBarController? {
            guard let controller else { return nil }
            if let tabs = controller as? UITabBarController { return tabs }
            for child in controller.children {
                if let tabs = tabBarController(in: child) { return tabs }
            }
            return nil
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldReceive touch: UITouch
        ) -> Bool {
            guard let anchor, let window = anchor.window else { return false }
            var top = window.rootViewController
            while let next = top?.presentedViewController, !next.isBeingDismissed {
                top = next
            }
            return top.map { anchor.isDescendant(of: $0.view) } ?? false
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began:
                fired = false
                if #available(iOS 26, *),
                   let tabs = Self.tabBarController(
                       in: anchor?.window?.rootViewController) {
                    follow(tabs)
                }
            case .changed:
                guard !fired, let view = pan.view else { return }
                let moved = pan.translation(in: view)
                guard abs(moved.y) > 30,
                      abs(moved.y) > abs(moved.x) * 1.5 else { return }
                if moved.y < 0 { return scrolledDown() }
                fired = true
                scrolledUp()
            default:
                break
            }
        }
    }
}

/// The tab accessory, by mini-bar set:
/// - 沉浸: Coda MiniPlayerAccessoryModifier +
///   IOSMiniPlayerAccessory (IOSMainWindow.swift:1815-1870):
///   iOS 26 system bottom accessory owns size/glass;
///   placement inline -> compact metrics, else bottom
///   metrics (GlassTabBar.swift:266-340). Landscape:
///   disabled, chrome bar carries mini player. No track:
///   still up, 未在播放 / Aloha (Coda GlassTabBar.swift:
///   307,314; Jack 2026-12-27 沉浸就是按 Coda).
/// - 经典: Yingxia `MusicAccessoryModifier`
///   (App/MusicMiniPlayer.swift:147-163), applied at the
///   root with `enabled: showsStrip && phoneTabs`
///   (App/RootView.swift:314; phoneTabs = compact or phone
///   idiom, App/MoreView.swift:27-30). iOS 26.1 only —
///   before that the slot cannot be hidden, so pages show
///   the floating strip in their inset instead
///   (App/MusicPlayerViews.swift:23-30). Content follows
///   the resolved colour scheme and primary foreground
///   (:154-158).
/// Yingxia `TabBarTint` (App/RootView.swift:999-1005),
/// verbatim in shape: the tab bar's accent, fixed for
/// the app's appearance; the pages keep the accent
/// that follows theirs. The glass bar resolved a
/// light-and-dark accent by what was under it, so over
/// a light cover the selected tab took the light
/// appearance's accent on a dark bar — the colour
/// theme not following (Jack 2026-12-26, Build #624).
/// Observed, so a theme picked in Settings retints
/// the bar at once; the scheme read here is the
/// resolved one (custom theme first, then the
/// appearance pick, then the system —
/// App/ColorThemes.swift:425-428), handed down by
/// the root's preferredColorScheme.
private struct AlohaTabBarTint: ViewModifier {
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let palette = settingsStore.settings.themePalette
        content.tint(scheme == .dark ? palette.accentDark : palette.accentLight)
    }
}

private struct AlohaMiniAccessoryModifier: ViewModifier {
    let player: PlayerViewModel
    let immersive: Bool
    let enabled: Bool
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    func body(content: Content) -> some View {
        // Coda portrait mini bar is the system
        // tabViewBottomAccessory (IOSMainWindow.swift:
        // 1815-1870), its length system-set (inline
        // beside the bar), never a full-width capsule.
        // batchID excluded rail portrait and pages drew
        // a full-width inset capsule instead — Jack
        // 2026-12-27: longer than Coda's. Immersive
        // (Coda form) uses the slot on rail portrait
        // too; classic (Yingxia form) keeps the batchID
        // exclusion, its strip stays in the page inset.
        let classicEnabled = enabled && !orientation.isRailPortrait
        if immersive {
            if #available(iOS 26.1, *) {
                content.tabViewBottomAccessory(isEnabled: enabled) { accessory }
            } else if #available(iOS 26.0, *) {
                content.tabViewBottomAccessory { if enabled { accessory } }
            } else { content }
        } else if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: classicEnabled && player.currentTrack != nil) {
                AlohaClassicAccessoryContent(player: player)
                    .environment(\.colorScheme, colorScheme)
                    .foregroundStyle(.primary)
            }
        } else { content }
    }
    @available(iOS 26.0, *)
    @ViewBuilder private var accessory: some View {
        AlohaMiniAccessoryContent(player: player)
    }
}

/// Yingxia `MusicAccessoryContent`
/// (App/MusicMiniPlayer.swift:173-182): the mini player,
/// inline beside the minimized bar. The zoom source rides
/// here as Yingxia's does inside the strip (:93); the
/// floating form gets it from `PlayerStrip`.
@available(iOS 26.1, *)
private struct AlohaClassicAccessoryContent: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    /// Same copied title ink as 沉浸 (Jack
    /// 2026-12-26 16:21): the rail/bottom bar's
    /// automatic light/dark decides, not the page
    /// scheme alone.
    @ObservedObject private var ink = AlohaTabBarInk.shared
    let player: PlayerViewModel
    var body: some View {
        PlayerBar(player: player, inline: placement == .inline, inAccessory: true,
                  showsInlineTransport: orientation.isWidePortrait,
                  ink: ink.color)
            .modifier(NowPlayingZoomSourceModifier(zoom: player.zoomNamespace))
    }
}
@available(iOS 26.0, *)
private struct AlohaMiniAccessoryContent: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    /// Coda `IOSMiniPlayerAccessory` (IOSMainWindow.swift:
    /// 1872-1889): content ink follows the tab bar titles
    /// (`AlohaTabBarInk`, synced by the visibility probe);
    /// placement nil counts as inline
    /// (NowPlayingPresentation.swift:45-51).
    @ObservedObject private var ink = AlohaTabBarInk.shared
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    let player: PlayerViewModel
    var body: some View {
        AlohaCoverFlowMiniPlayer(player: player,
            presentation: (placement.map { $0 == .inline } ?? true) ? .inlineAccessory : .bottomAccessory,
            ink: ink.color,
            showsInlineTransport: orientation.isWidePortrait)
    }
}
