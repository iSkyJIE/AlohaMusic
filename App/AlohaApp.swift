import SwiftUI

// MARK: - Aloha (standalone app)
//
// The real app entry: the app owns its window, navigation and
// lifecycle. Main navigation follows Yingxia (Jack 2026-12-11):
// a system TabView (Yingxia App/RootView.swift:393-398, iOS 18+
// Tab; :426-428 classic fallback) whose items the system renders
// as the bottom bar on iPhone and the vertical sidebar on
// iPhone Duo. Yingxia's phone bar is up to four sections plus
// More (App/MoreView.swift:6-19, PhoneTabs.barSlots = 4, More
// appended in RootView.swift:108); Aloha has no video/novels, so
// the bar is Home (Yingxia .music, icon music.note,
// RootView.swift:29) / Discover (.discover, safari.fill, :26) /
// My Playlists / More (.more, ellipsis, :36). The 1.0.140
// Search/Liked/Settings tabs move into More, as in Yingxia.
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
        }
    }
}

private enum MainTab: Hashable {
    case home, discover, playlists, more
}

private struct AlohaMainNavigation: View {
    @ObservedObject var viewModel: AlohaViewModel
    let model: AppModel
    @State private var selection: MainTab = .home
    @State private var homePath = NavigationPath()
    @State private var discoverPath = NavigationPath()
    @State private var playlistsPath = NavigationPath()
    @State private var morePath = NavigationPath()

    /// Re-tapping the current tab pops its stack to root.
    private var selectionBinding: Binding<MainTab> {
        Binding(
            get: { selection },
            set: { tab in
                if tab == selection {
                    switch tab {
                    case .home: homePath = NavigationPath()
                    case .discover: discoverPath = NavigationPath()
                    case .playlists: playlistsPath = NavigationPath()
                    case .more: morePath = NavigationPath()
                    }
                }
                selection = tab
            })
    }

    var body: some View {
        TabView(selection: selectionBinding) {
            AlohaRootView(viewModel: viewModel, homePath: $homePath)
                .tabItem { Label(L.string("nav.home"), systemImage: "music.note") }
                .tag(MainTab.home)
            tabStack(path: $discoverPath) { MusicBrowseView(viewModel: viewModel).task { await viewModel.browseModel.load() } }
                .tabItem { Label(L.string("browse.title"), systemImage: "safari.fill") }
                .tag(MainTab.discover)
            tabStack(path: $playlistsPath) { MyPlaylistsView(viewModel: viewModel) }
                .tabItem { Label(L.string("home.myPlaylists"), systemImage: "music.note.list") }
                .tag(MainTab.playlists)
            tabStack(path: $morePath) { AppMorePage(viewModel: viewModel, model: model) }
                .tabItem { Label(L.string("nav.more"), systemImage: "ellipsis") }
                .tag(MainTab.more)
        }
        .tint(viewModel.settingsStore.settings.themeAccent)
        .preferredColorScheme(viewModel.settingsStore.settings.customScheme)
    }

    /// One main-navigation stack: album/artist destinations,
    /// the add-to-playlist sheet and playlist prompts ride on
    /// every tab, as they do on the home root, so a menu action
    /// on any tab lands on that tab.
    private func tabStack<Content: View>(path: Binding<NavigationPath>, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: path) {
            content()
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
private enum MoreLayout: String, CaseIterable, Identifiable {
    case tiles, list
    var id: String { rawValue }
    var title: String { self == .tiles ? L.string("more.layout.tiles") : L.string("more.layout.list") }
}

/// More (Yingxia App/MoreView.swift:183-248): the sections not
/// in the tab bar as two-column tiles on the themed canvas
/// (`screenBackdrop`, GlassKit.swift:712-714; Aloha
/// `ThemeBackdrop`, Classic included). Jack's five cards only:
/// Global Search / Playback History / Favorites / Cache /
/// Settings. Pairs per row, an odd last tile spans the row
/// (MoreView.swift:208-218); Settings is that wide tile and
/// shows the version, as Yingxia's wide Settings tile does
/// (MoreView.swift:363-366). The big-card settings page comes
/// later (Jack 2026-12-11 17:16 HST); for now the Settings card
/// opens the existing SettingsView unchanged.
private struct AppMorePage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject var downloadsStore: DownloadsStore
    let model: AppModel
    @State private var historyCount: Int?

    init(viewModel: AlohaViewModel, model: AppModel) {
        self.viewModel = viewModel
        self.downloadsStore = viewModel.downloadsStore
        self.model = model
    }
    @State private var showSettings = false
    @AppStorage("aloha.moreLayout") private var layout = MoreLayout.tiles

    private var settings: PluginSettings { viewModel.settingsStore.settings }

    /// The five More destinations, shared by both layouts so
    /// tiles and list never drift (same titles/icons/tints/
    /// counts/actions).
    private enum MoreEntry: CaseIterable {
        case search, history, favorites, cache, settings
    }

    private func title(_ entry: MoreEntry) -> String {
        switch entry {
        case .search: L.string("more.globalSearch")
        case .history: L.string("more.history")
        case .favorites: L.string("more.favorites")
        case .cache: L.string("more.cache")
        case .settings: L.string("nav.settings")
        }
    }

    private func icon(_ entry: MoreEntry) -> String {
        switch entry {
        case .search: "magnifyingglass"
        case .history: "clock.arrow.circlepath"
        case .favorites: "heart.fill"
        case .cache: "arrow.down.circle.fill"
        case .settings: "slider.horizontal.3"
        }
    }

    private func tint(_ entry: MoreEntry) -> Color {
        switch entry {
        case .search: Color(red: 0.36, green: 0.60, blue: 1.0)
        case .history: settings.themeAmber
        case .favorites: Color(red: 0.95, green: 0.38, blue: 0.42)
        case .cache: settings.themeTeal
        case .settings: Color(white: 0.56)
        }
    }

    private func count(_ entry: MoreEntry) -> Int? {
        switch entry {
        case .search, .settings: nil
        case .history: historyCount
        case .favorites: viewModel.favorites.tracks.count
            + viewModel.favorites.collections.count
            + viewModel.favorites.artists.count
        case .cache: downloadsStore.tracks.count
        }
    }

    @ViewBuilder
    private func destination(_ entry: MoreEntry) -> some View {
        switch entry {
        case .search: AppSearchPage(viewModel: viewModel)
        case .history: HistoryAllView(viewModel: viewModel)
        case .favorites: LikedSongsView(viewModel: viewModel)
        case .cache: MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                                         player: viewModel.player, viewModel: viewModel)
        case .settings: EmptyView()
        }
    }

    /// One entry as a tile or a row; Settings presents its
    /// sheet (it owns its NavigationStack), the rest push.
    @ViewBuilder
    private func entryLink<Label: View>(_ entry: MoreEntry, @ViewBuilder label: () -> Label) -> some View {
        if entry == .settings {
            Button { showSettings = true } label: { label() }
                .buttonStyle(.plain)
        } else {
            NavigationLink { destination(entry) } label: { label() }
                .buttonStyle(.plain)
        }
    }

    private func tile(_ entry: MoreEntry) -> some View {
        MoreTile(title: title(entry), icon: icon(entry), tint: tint(entry),
                 count: count(entry),
                 version: entry == .settings
                     ? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
                     : nil)
    }

    /// Yingxia `MoreRow` (App/MoreView.swift:248-289): icon,
    /// name, count, chevron; 52pt row, 14pt radius,
    /// primary 6% fill. Settings shows its version where the
    /// count would sit, as the wide tile does.
    private func row(_ entry: MoreEntry) -> some View {
        HStack(spacing: 12) {
            SectionGlyph(icon: icon(entry), tint: tint(entry), size: 30)
                .frame(width: 30, height: 30)
            Text(title(entry)).font(.body.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            if entry == .settings,
               let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                Text(version).font(.subheadline).monospacedDigit()
                    .foregroundStyle(.secondary).lineLimit(1)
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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if layout == .list {
                    // One list of rows: name, count, chevron
                    // (MoreView.swift:199-207).
                    LazyVStack(spacing: 2) {
                        ForEach(MoreEntry.allCases, id: \.self) { entry in
                            entryLink(entry) { row(entry) }
                        }
                    }
                    .padding(.horizontal, 2)
                } else {
                    // Pairs; the odd last tile (Settings) spans
                    // the row (MoreView.swift:208-218).
                    HStack(spacing: 12) {
                        entryLink(.search) { tile(.search) }
                        entryLink(.history) { tile(.history) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        entryLink(.favorites) { tile(.favorites) }
                        entryLink(.cache) { tile(.cache) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    entryLink(.settings) { tile(.settings) }
                        .fixedSize(horizontal: false, vertical: true)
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
        .sheet(isPresented: $showSettings) {
            SettingsView(
                settingsStore: model.settingsStore,
                subscription: model.subscription,
                lxSources: model.lxSources,
                extSources: model.extSources,
                healthStore: model.healthStore,
                player: viewModel.player,
                ownModel: MusicOwnModel.shared,
                dataDirectory: model.environment.dataDirectory)
        }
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
private struct MoreTile: View {
    let title: String
    let icon: String
    let tint: Color
    let count: Int?
    var version: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                SectionGlyph(icon: icon, tint: tint, size: 38)
                    .frame(width: 42, height: 42, alignment: .topLeading)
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

/// Global Search: the existing search page with its own field,
/// focused on arrival. The home page keeps its inline search.
private struct AppSearchPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @State private var query = ""
    @State private var submitToken = 0
    @FocusState private var searchFocused: Bool

    var body: some View {
        MusicSearchView(viewModel: viewModel, query: $query, submitToken: $submitToken)
            .navigationTitle(L.string("more.globalSearch"))
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L.string("search.prompt"))
            .modifier(SearchFocusModifier(focused: $searchFocused))
            .onSubmit(of: .search) { submitToken += 1 }
            .onAppear { searchFocused = true }
    }
}

/// `searchFocused` is iOS 18+; deployment target is iOS 17,
/// so focus-on-arrival applies where available.
private struct SearchFocusModifier: ViewModifier {
    var focused: FocusState<Bool>.Binding
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.searchFocused(focused)
        } else {
            content
        }
    }
}
