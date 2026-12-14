import SwiftUI

// MARK: - Aloha (standalone app)
//
// The real app entry: the app owns its window, navigation and
// lifecycle. Main navigation follows Yingxia (Jack 2026-12-11):
// a system TabView (Yingxia App/RootView.swift:393-398, iOS 18+
// Tab; :426-428 classic fallback) whose items the system renders
// as the bottom bar on iPhone and the vertical sidebar on
// iPhone Duo. Yingxia's phone bar is four sections plus More
// appended last (App/MoreView.swift:18 barSlots = 4,
// RootView.swift:105) — five visible slots, the last the
// ellipsis More button while sections overflow (Jack
// 2026-12-11 19:35 HST); Duo's inner display (regular both
// ways) holds seven plus More (MoreView.swift:20,31-33).
// Music order: Home / My Playlists / Global
// Search in the bar; History / Favorites / Cache / Settings
// overflow into More (wide bar: only Settings).
// Re-tapping the current tab pops its stack to root. The plugin
// has no TabView — the host provides its tab bar — so this lives
// in the app target only. Every tab shares the one view model;
// the full-player presenter mounts at the app root.

@main
struct AlohaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ZStack {
                AlohaMainNavigation(viewModel: model.viewModel, model: model)
                NowPlayingPresenter(player: model.viewModel.player, viewModel: model.viewModel)
            }
            // Window ground = theme canvas, so rotation
            // never exposes system white (AlohaWindowGround).
            .modifier(AlohaWindowGround(settingsStore: model.settingsStore))
            // First-open disclaimer gate (Coda
            // FirstLaunchOnboarding; AlohaDisclaimer.swift).
            .alohaDisclaimerGate(accent: model.settingsStore.settings.themeAccent)
            // Platform plugins (Coda 0.1.6 PluginManager):
            // load the registry and start enabled plugins.
            .task { await AlohaPluginManager.shared.bootstrap() }
        }
    }
}

private typealias MainTab = AlohaMainTab

private struct AlohaMainNavigation: View {
    @ObservedObject var viewModel: AlohaViewModel
    let model: AppModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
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

    private var landscapeShortcut: AlohaCoverFlowShortcut? {
        switch selection {
        case .recommend: .recommend
        case .explore: .explore
        case .library: .library
        case .history: .recents
        case .cache: .downloaded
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

    private func pathBinding(_ tab: MainTab) -> Binding<NavigationPath> {
        Binding(get: { paths[tab] ?? NavigationPath() },
                set: { paths[tab] = $0 })
    }

    /// Re-tapping the current tab pops its stack to root. A
    /// launch/overflow section not in the bar shows as More.
    /// Switching follows Coda (Wow-CaiCai/Coda 0.1.7): the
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
    private var selectionBinding: Binding<MainTab> {
        Binding(
            get: { barTabs.contains(selection) ? selection : .more },
            set: { tab in
                let visible = barTabs.contains(selection) ? selection : .more
                if tab == selection { paths[tab] = NavigationPath() }
                chromeShortcut = nil
                moreShortcutTarget = nil
                selection = tab
                guard tab != visible, !reduceMotion else { return }
                let forward = (barTabs.firstIndex(of: tab) ?? 0)
                    > (barTabs.firstIndex(of: visible) ?? 0)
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
                    .tabItem {
                        Label(showsTabLabels ? tab.title : "",
                              systemImage: tab.symbol)
                    }
                    .tag(tab)
            }
        }
        .modifier(TabBarCollapseModifier(enabled: miniBarStyle == .coda ? false : collapsesTabBar))
        // Duo outer landscape is regular-width, so the
        // system puts this TabView in sidebar form and
        // insets every page beside the sidebar (leading
        // safe area ~sidebar width): hiding the bar and
        // forcing frames (dev194-196) never removed that
        // safe area, so 推荐/探索 stayed a sidebar-width
        // right of the edge, title included. While the
        // chrome bar replaces the sidebar, take the
        // sidebar form itself away — tab-bar-only form
        // has no sidebar and no leading inset, and the
        // system recomputes the safe area (Coda's phone
        // landscape is compact and never meets a sidebar,
        // IOSMainWindow.swift:1092-1098). Portrait/classic
        // keep sidebar-adaptable, Duo's vertical sidebar.
        .modifier(AlohaTabFormModifier(chromeBarUp: showsChromeBar))
        .modifier(AlohaMiniAccessoryModifier(player: viewModel.player, enabled: miniBarStyle == .coda && !landscape))
        // Turned, the tab bar/sidebar gives way to the
        // chrome bar over every main page (Coda
        // IOSMainWindow.swift:1028-1042 overlay above the
        // tab interface, :1092-1098 NativeTabBarVisibility
        // hides the system bar). Pages keep the bar's
        // clearance in `alohaPlayerInset`; the bar itself
        // floats 12pt off the bottom edge
        // (LandscapeChromeBar.bottomInset).
        .background(AlohaNativeTabBarVisibility(hidesBar: showsChromeBar))
        .environment(\.alohaLandscapeChromeAtRoot, miniBarStyle == .coda)
        // Cover Flow at the window root, above the tab
        // interface and below the chrome bar (Coda
        // IOSMainWindow.swift:1008-1042): derived from
        // landscape + the showing page's published row,
        // so shortcut switches stay in landscape.
        .overlay {
            AlohaCoverFlowRootOverlay(expected: landscapeShortcut, gated: true,
                                      settings: viewModel.settingsStore.settings)
        }
        .overlay(alignment: .bottom) {
            if showsChromeBar {
                GeometryReader { proxy in
                    // LandscapeChromeBar.sideInset
                    // (GlassTabBar.swift:416-426): 52 with
                    // a home indicator, else 16.
                    let sideInset: CGFloat =
                        (proxy.safeAreaInsets.bottom > 0
                         || proxy.safeAreaInsets.leading > 0) ? 52 : 16
                    AlohaLandscapeChromeBar(
                        player: viewModel.player,
                        accent: viewModel.settingsStore.settings.themeAccent,
                        current: landscapeShortcut,
                        onSelect: applyCoverFlowShortcut)
                        .padding(.horizontal, sideInset)
                        .padding(.bottom, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .bottom)
                }
                .ignoresSafeArea()
            }
        }
        // Geometry only refreshes the shared window
        // read (a Duo fold); portrait/landscape itself
        // comes from the scene orientation, so the
        // chrome bar comes down and the tab bar/sidebar
        // returns the moment the window turns back.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            orientation.refresh()
        }
        .onChange(of: slots, initial: true) { _, _ in openLaunchPage() }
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
        .tint(viewModel.settingsStore.settings.themeAccent)
        // Yingxia ColorThemes.swift:425-428: custom scheme wins.
        .preferredColorScheme(viewModel.settingsStore.settings.customScheme
                              ?? (appearance == "light" ? .light
                                  : appearance == "dark" ? .dark : nil))
    }

    /// Yingxia `openInMore` (App/RootView.swift:470-483),
    /// called on the opening section at launch (:318-331): a
    /// launch page folded into More （收藏/缓存 on the phone bar,
    /// or any choice the tab editor moved there) is pushed on
    /// More's stack, so the app opens on that page itself, not
    /// on the More list. A launch page in the bar just selects.
    /// Coda `applyShortcut` (IOSMainWindow.swift:1302-1315):
    /// a leading tab pops to root when it is 音乐库 or already
    /// selected; trailing shortcuts open their library page.
    /// Aloha sections folded into More are pushed there, as
    /// the launch page is. 云盘 lands on 音乐库 (its cloud
    /// list is a library-local push); 收藏 is Aloha's
    /// favorites section.
    private func applyCoverFlowShortcut(_ shortcut: AlohaCoverFlowShortcut) {
        let target: MainTab = switch shortcut {
        case .recommend: .recommend
        case .explore: .explore
        case .library, .cloud: .library
        case .recents: .history
        case .downloaded: .cache
        case .collections: .favorites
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
            && paths[.more]?.count == 1
        if shortcut == landscapeShortcut, target == selection || foldedShowing {
            chromeShortcut = shortcut
            // Folded page already up: a true no-op —
            // resetting More's path is the reload.
            if foldedShowing { return }
            if shortcut == .library || shortcut == .cloud {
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
            && (coverFlowCenter.top?.current == landscapeShortcut
                || (landscapeShortcut == .cloud
                    && coverFlowCenter.top?.current == .library))
        let rowAfter: Bool = switch shortcut {
        case .library, .cloud, .recents, .collections: true
        case .recommend, .explore, .downloaded: false
        }
        let rowInvolved = rowBefore || rowAfter
        // One layer moves (Coda `slide`,
        // IOSMainWindow.swift:1261-1303 + PhoneCoverFlow
        // slide :395-420): a row before or after means
        // the single Cover Flow screen is that layer —
        // no snapshot, no container push, no hide
        // animation under it. Only ordinary-to-ordinary
        // takes Coda's snapshot+container push.
        let prepared = (reduceMotion || rowInvolved) ? nil
            : AlohaPageSlide.prepare()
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
        withTransaction(transaction) {
            if shortcut == .library || shortcut == .cloud {
                paths[.library] = NavigationPath()
            }
            openSection(target)
        }
        if rowInvolved {
            // Still page under the moving row; only the
            // tab view's cross-fade is dropped.
            if !reduceMotion { AlohaPageSlide.dropTabFade() }
        } else if let prepared, let index = barTabs.firstIndex(of: visible) {
            prepared.run(forward: forward, tab: index)
        } else {
            prepared?.cancel()
            // No picture could be prepared: Coda's
            // fallback push transition on the container
            // (IOSMainWindow.swift:1285,1390-1398).
            if !reduceMotion { AlohaPageSlide.push(forward: forward) }
        }
    }

    private func openSection(_ tab: MainTab) {
        if barTabs.contains(tab) {
            if selection == tab { paths[tab] = NavigationPath() }
            selection = tab
        } else {
            selection = .more
            moreShortcutTarget = tab
            paths[.more] = NavigationPath([tab])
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
    private func moreDestination(_ tab: MainTab) -> some View {
        switch tab {
        case .home:
            AlohaRootView(viewModel: viewModel, homePath: .constant(NavigationPath()))
        case .playlists: MyPlaylistsView(viewModel: viewModel)
        case .search: AppSearchPage(viewModel: viewModel)
        case .history: HistoryAllView(viewModel: viewModel)
        case .favorites: LikedSongsView(viewModel: viewModel)
        case .cache:
            MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                               player: viewModel.player, viewModel: viewModel)
        case .recommend: AlohaRecommendView(viewModel: viewModel)
        case .explore: AlohaExploreView(viewModel: viewModel)
        case .report: AlohaListeningReportView(viewModel: viewModel)
        case .library: AlohaLibraryView(viewModel: viewModel)
        case .settings: settingsPage
        case .more: EmptyView()
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: MainTab) -> some View {
        switch tab {
        case .home:
            AlohaRootView(viewModel: viewModel, homePath: pathBinding(.home))
        case .playlists:
            tabStack(path: pathBinding(.playlists)) { MyPlaylistsView(viewModel: viewModel) }
        case .search:
            tabStack(path: pathBinding(.search)) { AppSearchPage(viewModel: viewModel) }
        case .history:
            tabStack(path: pathBinding(.history)) { HistoryAllView(viewModel: viewModel) }
        case .favorites:
            tabStack(path: pathBinding(.favorites)) { LikedSongsView(viewModel: viewModel) }
        case .cache:
            tabStack(path: pathBinding(.cache)) {
                MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                                   player: viewModel.player, viewModel: viewModel)
            }
        case .recommend:
            tabStack(path: pathBinding(.recommend)) { AlohaRecommendView(viewModel: viewModel) }
        case .explore:
            tabStack(path: pathBinding(.explore)) { AlohaExploreView(viewModel: viewModel) }
        case .report:
            tabStack(path: pathBinding(.report)) { AlohaListeningReportView(viewModel: viewModel) }
        case .library:
            tabStack(path: pathBinding(.library)) { AlohaLibraryView(viewModel: viewModel) }
        case .settings:
            tabStack(path: pathBinding(.settings)) { settingsPage }
        case .more:
            tabStack(path: pathBinding(.more)) {
                AppMorePage(viewModel: viewModel, model: model, entries: moreTabs)
            }
        }
    }

    private var settingsPage: some View {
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
            preservesRoute: true)
        // Settings carries no `alohaPlayerInset` (Yingxia
        // settings has no mini bar); in landscape with the
        // Coda set picked it still keeps the chrome bar's
        // clearance.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showsChromeBar { Color.clear.frame(height: 52 + 12) }
        }
    }

    /// One main-navigation stack: album/artist destinations,
    /// the add-to-playlist sheet and playlist prompts ride on
    /// every tab, as they do on the home root, so a menu action
    /// on any tab lands on that tab.
    private func tabStack<Content: View>(path: Binding<NavigationPath>, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: path) {
            content()
                // Any section can be moved into More, so any
                // can be pushed there (Yingxia RootView.swift:
                // 444-447) — the launch page folded into More
                // opens this way.
                .navigationDestination(for: MainTab.self) { moreDestination($0) }
                // Recommend/explore subpages as path values
                // (Coda DestinationsModifier, Navigation.swift:
                // 195-203), so rotation rebuilding this stack
                // restores them instead of the section home.
                .alohaBrowseDestinations(viewModel: viewModel)
                .navigationDestination(isPresented: Binding(
                    get: { viewModel.albumDestination != nil },
                    set: { if !$0 { viewModel.albumDestination = nil } }
                )) {
                    if let collection = viewModel.albumDestination {
                        MusicCollectionView(collection: collection, viewModel: viewModel)
                    }
                }
                .navigationDestination(isPresented: Binding(
                    get: { viewModel.artistDestination != nil },
                    set: { if !$0 { viewModel.artistDestination = nil } }
                )) {
                    if let name = viewModel.artistDestination {
                        MusicArtistView(name: name, viewModel: viewModel)
                    }
                }
        }
        .musicPlaylistPrompts(viewModel: viewModel)
        .sheet(item: $viewModel.addToPlaylistTrack) { track in
            AddToPlaylistSheet(track: track, viewModel: viewModel)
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

private enum MoreLayout: String, CaseIterable, Identifiable {
    case tiles, list
    var id: String { rawValue }
    var title: String { self == .tiles ? L.string("more.layout.tiles") : L.string("more.layout.list") }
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
    @State private var historyCount: Int?

    init(viewModel: AlohaViewModel, model: AppModel, entries: [MainTab]) {
        self.viewModel = viewModel
        self.entries = entries
        self.downloadsStore = viewModel.downloadsStore
        self.model = model
    }
    @AppStorage("aloha.moreLayout") private var layout = MoreLayout.tiles

    private var settings: PluginSettings { viewModel.settingsStore.settings }

    /// Overflow destinations, shared by both layouts so tiles
    /// and list never drift (same titles/icons/tints/counts/
    /// actions).
    private func tint(_ entry: MainTab) -> Color {
        // Yingxia glyphTint (MoreView.swift:100-121).
        switch entry {
        case .search: settings.themeAccent
        case .history: settings.themeAmber
        case .favorites: settings.themeAccent
        case .cache: settings.themeTeal
        case .playlists: settings.themeAccent
        default: Color(white: 0.56)
        }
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
        case .favorites: LikedSongsView(viewModel: viewModel)
        case .cache: MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                                         player: viewModel.player, viewModel: viewModel)
        // Overflow sections keep their real pages (Jack
        // 2026-12-11 22:16 HST: My Playlists from More was a
        // blank page — this switch returned EmptyView for
        // home/playlists). Yingxia More pushes the
        // section's own page (App/MoreView.swift:183-248).
        case .home: AlohaRootView(viewModel: viewModel, homePath: .constant(NavigationPath()))
        case .playlists: MyPlaylistsView(viewModel: viewModel)
        case .recommend: AlohaRecommendView(viewModel: viewModel)
        case .explore: AlohaExploreView(viewModel: viewModel)
        case .report: AlohaListeningReportView(viewModel: viewModel)
        case .library: AlohaLibraryView(viewModel: viewModel)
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
            viewModel: viewModel)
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
        MoreTile(title: entry.title, icon: entry.symbol, kubai: entry.kubai, tint: tint(entry),
                 count: count(entry),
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
            if let count = count(entry) {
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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if layout == .list {
                    // One list of rows: name, count, chevron
                    // (MoreView.swift:199-207).
                    LazyVStack(spacing: 2) {
                        ForEach(entries, id: \.self) { entry in
                            entryLink(entry) { row(entry) }
                        }
                    }
                    .padding(.horizontal, 2)
                } else {
                    // Pairs; an odd last tile spans the row
                    // instead of leaving a hole
                    // (MoreView.swift:208-218).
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
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: settings) }
        .alohaPlayerInset(player: viewModel.player)
        .navigationTitle(L.string("nav.more"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(L.string("more.layout"), selection: $layout) {
                        ForEach(MoreLayout.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(L.string("more.layout"),
                          systemImage: layout == .tiles ? "list.bullet" : "square.grid.2x2")
                }
                .accessibilityIdentifier("more.layout")
            }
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
    var body: some View {
        // Yingxia MoreRow :270-274: kubai GlyphTile 30 /
        // system SectionGlyph 26 in 30 frame.
        if style == .kubai {
            GlyphTile(symbol: entry.kubai, tint: tint, size: 30)
        } else {
            SectionGlyph(icon: entry.symbol, tint: tint, size: 26)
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
    var version: String? = nil

    var body: some View {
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
                if let version {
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
    @State private var query = ""
    @State private var submitToken = 0

    var body: some View {
        MusicSearchView(viewModel: viewModel, query: $query, submitToken: $submitToken, globalSearch: true)
            .navigationTitle(L.string("more.globalSearch"))
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L.string("search.prompt"))
            .onSubmit(of: .search) { submitToken += 1 }
    }
}


/// iOS 26 tab-bar minimize on scroll (Yingxia GlassKit.swift:
/// 307-310); a no-op before iOS 26.
/// Sidebar form off while the landscape chrome bar is
/// up (see the call site): `.tabBarOnly` (iOS 18) lays
/// pages out full-width with no sidebar safe area;
/// otherwise `.sidebarAdaptable` keeps Duo's sidebar.
/// Below iOS 18 there is no sidebar form to remove.
private struct AlohaTabFormModifier: ViewModifier {
    let chromeBarUp: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            if chromeBarUp {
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

/// Coda MiniPlayerAccessoryModifier + IOSMiniPlayerAccessory
/// (IOSMainWindow.swift:1815-1870): iOS 26 system bottom
/// accessory owns size/glass; placement inline -> compact
/// metrics, else bottom metrics (GlassTabBar.swift:266-340).
/// Landscape: disabled, chrome bar carries mini player.
/// No track: empty (Jack portrait hide rule).
private struct AlohaMiniAccessoryModifier: ViewModifier {
    let player: PlayerViewModel
    let enabled: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: enabled && player.currentTrack != nil) { accessory }
        } else if #available(iOS 26.0, *) {
            content.tabViewBottomAccessory { if enabled, player.currentTrack != nil { accessory } }
        } else { content }
    }
    @available(iOS 26.0, *)
    @ViewBuilder private var accessory: some View {
        AlohaMiniAccessoryContent(player: player)
    }
}
@available(iOS 26.0, *)
private struct AlohaMiniAccessoryContent: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let player: PlayerViewModel
    var body: some View {
        AlohaCoverFlowMiniPlayer(player: player,
            presentation: (placement.map { $0 == .inline } ?? true) ? .inlineAccessory : .bottomAccessory)
    }
}
