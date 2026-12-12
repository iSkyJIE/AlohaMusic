import SwiftUI

// MARK: - Aloha (standalone app)
//
// The real app entry: the app owns its window, navigation and
// lifecycle. Main navigation (1.0.140, Jack 2026-12-11): the
// navigation-bar buttons are the main navigation — a TabView
// whose 首页 / 发现 / 搜索 / 我的歌单 / 喜欢 / 设置 items the
// system renders as the bottom bar on iPhone and as the
// vertical sidebar on iPhone Duo. 首页 is the home button:
// selecting it goes home, re-tapping it pops the home stack
// to root (same for every tab). The plugin has no TabView —
// the host provides its tab bar — so this lives in the app
// target only. Every tab shares the one view model; the
// full-player presenter mounts at the app root, its covers
// getting the app window as their container.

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
    case home, discover, search, playlists, liked, settings
}

private struct AlohaMainNavigation: View {
    @ObservedObject var viewModel: AlohaViewModel
    let model: AppModel
    @State private var selection: MainTab = .home
    @State private var homePath = NavigationPath()
    @State private var discoverPath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var playlistsPath = NavigationPath()
    @State private var likedPath = NavigationPath()

    /// Re-tapping the current tab pops its stack to root —
    /// the home button behavior Jack asked for, on every tab.
    private var selectionBinding: Binding<MainTab> {
        Binding(
            get: { selection },
            set: { tab in
                if tab == selection {
                    switch tab {
                    case .home: homePath = NavigationPath()
                    case .discover: discoverPath = NavigationPath()
                    case .search: searchPath = NavigationPath()
                    case .playlists: playlistsPath = NavigationPath()
                    case .liked: likedPath = NavigationPath()
                    case .settings: break
                    }
                }
                selection = tab
            })
    }

    var body: some View {
        TabView(selection: selectionBinding) {
            AlohaRootView(viewModel: viewModel, homePath: $homePath)
                .tabItem { Label(L.string("nav.home"), systemImage: "house.fill") }
                .tag(MainTab.home)
            tabStack(path: $discoverPath) { MusicBrowseView(viewModel: viewModel).task { await viewModel.browseModel.load() } }
                .tabItem { Label(L.string("browse.title"), systemImage: "safari.fill") }
                .tag(MainTab.discover)
            tabStack(path: $searchPath) { AppSearchPage(viewModel: viewModel) }
                .tabItem { Label(L.string("nav.search"), systemImage: "magnifyingglass") }
                .tag(MainTab.search)
            tabStack(path: $playlistsPath) { MyPlaylistsView(viewModel: viewModel) }
                .tabItem { Label(L.string("home.myPlaylists"), systemImage: "music.note.list") }
                .tag(MainTab.playlists)
            tabStack(path: $likedPath) { LikedSongsView(viewModel: viewModel) }
                .tabItem { Label(L.string("nav.liked"), systemImage: "heart.fill") }
                .tag(MainTab.liked)
            SettingsView(
                settingsStore: model.settingsStore,
                subscription: model.subscription,
                lxSources: model.lxSources,
                extSources: model.extSources,
                healthStore: model.healthStore,
                player: viewModel.player,
                ownModel: MusicOwnModel.shared)
                .alohaPlayerInset(player: viewModel.player)
                .tabItem { Label(L.string("nav.settings"), systemImage: "slider.horizontal.3") }
                .tag(MainTab.settings)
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

/// The 搜索 tab: the existing search page with its own field,
/// focused on arrival. The home page keeps its inline search.
private struct AppSearchPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @State private var query = ""
    @State private var submitToken = 0
    @FocusState private var searchFocused: Bool

    var body: some View {
        MusicSearchView(viewModel: viewModel, query: $query, submitToken: $submitToken)
            .navigationTitle(L.string("nav.search"))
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
