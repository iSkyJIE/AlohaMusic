import SwiftUI

// MARK: - Liked Songs / Liked Albums & Playlists (1.0.40 split)
//
// Jack 2026-12-08 16:27 HST: the old single `FavoritesView` lumped
// liked songs and liked collections into one page with no
// categorization. Yingxia has two separate pages — `MusicLikedView`
// (`MusicView.swift:1021`, "Liked Songs") and
// `MusicLikedCollectionsView` (:731, "Liked Albums & Playlists") —
// reached by their own home links, so this file now holds the two
// pages separately. Both keep the 1.0.37/1.0.39 theme treatment
// (plain transparent List, clear rows, canvas) and the 1.0.40
// Build #255 correction (row modifiers on the row/ForEach,
// never on a Section).

// MARK: Liked Songs

/// Liked songs only — Yingxia's `MusicLikedView`
/// (`MusicView.swift:1021`): page header with the count and
/// Play / Shuffle / Add to Up Next, then the songs as
/// `MusicTrackRow`s (tap to play the shown list from the row).
/// Search is Yingxia's `musicLikedSearch` (`MusicView.swift:1114`):
/// a pinned Liquid Glass field on iOS 26+, the system
/// `.searchable` drawer below (the shared `PushedSearchField`).
/// Empty states are Yingxia's `EmptyResults` (symbol + title +
/// message); the row's own heart button is the unlike affordance
/// (the row menu also has Unlike), as in Yingxia.
struct LikedSongsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// Observed so the … menu download state follows the
    /// store (the collection page's wrapper pattern).
    @ObservedObject private var downloadsStore: DownloadsStore
    @State private var filter = ""
    /// 沉浸 … menu sort (Coda PlaylistTrackSort.swift:
    /// 3-9); classic keeps the saved order.
    @State private var sortOrder: AlohaCollectionSort = .addedNewestFirst
    @State private var confirmsRemoveDownloads = false

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        self._downloadsStore = ObservedObject(
            wrappedValue: viewModel.downloadsStore)
    }
    /// 沉浸: Coda liked-playlist interface (Jack
    /// 2026-12-16); 经典 keeps Yingxia's liked page.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    /// The track offered to "Add to playlist" from a row's menu.
    @State private var addToPlaylistTrack: PlaylistTrack?
    /// Merge (Jack 2026-12-22): every signed-in platform's
    /// liked songs join the local ones on this page, like
    /// the artists page — deduped by title+artists, local
    /// first. A platform-only song's heart adds it locally;
    /// unliking it on its platform stays there (no fake
    /// mutation).
    @State private var platformFavorites = AlohaPlatformFavorites()
    /// Coda LikedSongs split (LikedSongsView
    /// .swift:66): immersive pad wide only.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: immersive,
            width: AlohaDetailPageWidth.safeWidth(fallback: 0))
    }
    @Environment(\.alohaSplitColumns)
    private var splitColumns
    @State private var loadingPlatforms = false
    @State private var loadedOnce = false

    private var mergedTracks: [PlaylistTrack] {
        let localKeys = Set(viewModel.favorites.tracks.map {
            AlohaPlatformFavoritesLoader.songKey(title: $0.title, artist: $0.artist)
        })
        return viewModel.favorites.tracks + platformFavorites.likedSongs
            .filter {
                !localKeys.contains(AlohaPlatformFavoritesLoader.songKey(
                    title: $0.song.title, artist: $0.song.artists))
            }
            .map(\.song.playlistTrack)
    }
    private func isPlatformLiked(_ track: PlaylistTrack) -> Bool {
        let key = AlohaPlatformFavoritesLoader.songKey(
            title: track.title, artist: track.artist)
        return platformFavorites.likedSongs.contains {
            AlohaPlatformFavoritesLoader.songKey(
                title: $0.song.title, artist: $0.song.artists) == key
        }
    }

    /// Row heart (Yingxia `FavoriteHeartButton`), split out
    /// of the row body with explicit types: inline, the
    /// conditional symbol/style made the whole body
    /// expression time out type-checking (Build #626).
    private func likedHeartButton(_ track: PlaylistTrack) -> some View {
        let liked: Bool = viewModel.isLikedSync(track: track)
            || isPlatformLiked(track)
        let symbol: String = liked ? "heart.fill" : "heart"
        let accent: Color = viewModel.settingsStore.settings.themeAccent
        let heartStyle: AnyShapeStyle = liked
            ? AnyShapeStyle(accent) : AnyShapeStyle(.tertiary)
        let labelKey: String = viewModel.isLikedSync(track: track)
            ? "favorites.unlike" : "favorites.like"
        return Button {
            Task { await viewModel.toggleLike(track: track) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(heartStyle)
                .frame(width: 36, height: 44)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(L.string(labelKey))
    }

    /// Liked songs matching the search field. Yingxia
    /// `MusicTrack.matches` (`MusicModels.swift:86-92`): every
    /// word of the query must appear somewhere in the title,
    /// the album, or the artists — so "周杰伦 稻香" and a
    /// bare album name both find the track.
    private var filteredTracks: [PlaylistTrack] {
        // 沉浸 sort first (Coda orderedTracks), then the
        // search narrows the rows.
        let ordered = immersive
            ? sortOrder.sorted(mergedTracks)
            : mergedTracks
        let text = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return ordered }
        let words = SourcedSearch.normalize(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ordered }
        return ordered.filter { track in
            let haystack = [
                SourcedSearch.normalize(track.title),
                track.album.map { SourcedSearch.normalize($0) } ?? "",
                track.artist.map { SourcedSearch.normalize($0) } ?? "",
            ].joined(separator: " ")
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    private var immersiveHeader: some View {
                    AlohaCodaCollectionHeader(
                        coverURL: mergedTracks.first?.coverURL,
                        title: L.string("home.likedSongs"),
                        subtitle: "",
                        metadata: String(format: L.string("coda.songCount"), filteredTracks.count),
                        filter: $filter,
                        searchPlaceholderKey: "coda.searchInPlaylist",
                        // No star: Coda's liked page is a
                        // MusicLibraryHeader with
                        // showsSaveButton: false
                        // (TrackListScrollView.swift:614-617,
                        // LikedSongsView.swift:68).
                        canPlay: !filteredTracks.isEmpty,
                        showsPause: isThisListQueue && viewModel.player.isPlaying,
                        onPlay: {
                            if isThisListQueue {
                                viewModel.player.togglePlayPause()
                            } else {
                                playFiltered(from: 0)
                            }
                        },
                        accent: .primary,
                        yingxiaCover: true,
                        isLoading: mergedTracks.isEmpty
                            && (loadingPlatforms || !loadedOnce)
                    ) {
                        // Coda liked-playlist menu
                        // (PlaylistDetailView.swift:351-390):
                        // 排序方式/下载全部 here. 心动 needs
                        // a platform intelligenceList; the
                        // host liked list has none, so no
                        // fake item. Shuffle/enqueue are
                        // Yingxia's, classic-only.
                        Button { playShuffledFiltered() } label: {
                            Label(L.string("collection.shuffle"), menuIcon: "shuffle")
                        }
                        .disabled(filteredTracks.isEmpty)
                        AlohaCollectionSortMenu(sort: $sortOrder)
                        Button { downloadMenuAction() } label: {
                            Label(L.string(downloadMenuState.labelKey),
                                  menuIcon: downloadMenuState.icon)
                        }
                        .disabled(mergedTracks.isEmpty)
                    }
                    .padding(.bottom, 12)
    }

    @ViewBuilder
    private var immersiveContent: some View {
            if mergedTracks.isEmpty {
                if loadingPlatforms || !loadedOnce {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    emptyState(symbol: "heart", title: L.string("favorites.noSongs"), message: L.string("favorites.noSongsMessage"), settings: viewModel.settingsStore.settings)
                }
            } else if filteredTracks.isEmpty {
                    emptyState(symbol: "magnifyingglass", title: L.string("favorites.noMatchingSongs"), message: nil, settings: viewModel.settingsStore.settings)
            } else {
                    AlohaSplitSongGrid(
                        count: filteredTracks.count,
                        spacing: immersive ? 1 : 2) { index in
                        let track = filteredTracks[index]
                        Group {
                        // Yingxia `MusicLikedView` (`MusicView.swift:1042-1050`):
                        // the row (with no favorite mark of its own) and
                        // the heart beside it, in an HStack spacing 10.
                        HStack(spacing: 10) {
                            MusicTrackRow(track: track, viewModel: viewModel, showsFavoriteMark: false,
                                          codaDetail: immersive,
                                          codaDivider: index + splitColumns < filteredTracks.count)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    // Play the filtered list from this
                                    // row: the index is into the filtered
                                    // list, so play that list, not the
                                    // full favorites list.
                                    playFiltered(from: index)
                                }
                                .alohaSongMenu(
                                    spec: immersive ? AlohaHostSongMenu(
                                        track: track, viewModel: viewModel,
                                        play: { playFiltered(from: index) }).spec : nil,
                                    primary: { playFiltered(from: index) },
                                    fallback: AnyView(Group {
                                    // Yingxia's row menu (`MusicView.swift:522-544`):
                                    // Unlike, Play Next, Add to Up Next,
                                    // Add to Playlist, View Artist,
                                    // View Album, then Download after a
                                    // divider.
                                    if viewModel.isLikedSync(track: track) {
                                        Button(role: .destructive) {
                                            Task { await viewModel.toggleLike(track: track) }
                                        } label: {
                                            Label(L.string("favorites.unlike"), menuIcon: "heart.slash")
                                        }
                                    } else {
                                        Button {
                                            Task { await viewModel.toggleLike(track: track) }
                                        } label: {
                                            Label(L.string("favorites.like"), menuIcon: "heart")
                                        }
                                    }
                                    Button {
                                        viewModel.player.playNext(track: track)
                                    } label: {
                                        Label(L.string("search.playNext"), menuIcon: "text.line.first.and.arrowtriangle.forward")
                                    }
                                    Button {
                                        viewModel.player.enqueue(track: track)
                                    } label: {
                                        Label(L.string("search.enqueue"), menuIcon: "text.line.last.and.arrowtriangle.forward")
                                    }
                                    Button {
                                        addToPlaylistTrack = track
                                    } label: {
                                        Label(L.string("search.addToPlaylist"), menuIcon: "text.badge.plus")
                                    }
                                    if let artist = track.artist, !artist.isEmpty {
                                        Button {
                                            viewModel.artistDestination = artist
                                        } label: {
                                            Label(L.string("artist.viewArtist"), menuIcon: "music.mic")
                                        }
                                    }
                                    if MusicAlbumLookup.canLook(track) {
                                        Button {
                                            Task { await viewModel.openAlbum(for: track) }
                                        } label: {
                                            Label(L.string("collection.viewAlbum"), menuIcon: "square.stack")
                                        }
                                    }
                                    Divider()
                                    Button {
                                        Task { await viewModel.player.download(track: track) }
                                    } label: {
                                        Label(L.string("search.download"), menuIcon: "arrow.down.to.line")
                                    }
                                    }))
                            // Yingxia `FavoriteHeartButton`
                            // (`FavoriteControls.swift:4-25`): `.title3`,
                            // rose when liked, secondary when not.
                            if !immersive {
                                likedHeartButton(track)
                            }
                        }
                        .padding(.horizontal, immersive ? 8 : 0)
                    }
                    // (1.0.47) No `.onDelete` here any more:
                    // swipe-to-delete is a List feature, and
                    // Yingxia's liked page unlikes from the row's
                    // menu or on its page (`MusicView.swift:1042-1050`)
                    // — the menu's Unlike stays, as before. A
                    // ScrollView has no separators or row backgrounds
                    // to clear, so the `.listRowBackground` /
                    // `.listRowSeparator` modifiers are gone with the
                    // List.
                    }
                }
    }

    var body: some View {
        // (1.0.47) Yingxia's container, not a List:
        // `MusicLikedView` (`MusicView.swift:1021`) is a ScrollView
        // + LazyVStack with `.pageContainer()` (16pt gutter,
        // maxWidth 1240). A List row here is only ~361pt wide — the
        // List respects the Duo side bar's safe area, while Yingxia's
        // ScrollView lays out on the full 466pt window — so even
        // Yingxia's own button widths (374pt) would not fit, and
        // ours wrapped. The ScrollView gives 434pt of room; the
        // same change also removes the List's ~37pt of section
        // spacing that pushed the first row 62.7pt below the header
        // (Yingxia: 27.7pt — 20 header padding + 2 stack spacing +
        // 6 row padding). The pinned search field, title, sheet and
        // task attach to the ScrollView exactly as they did to the
        // List (`PushedSearchField` is a plain `safeAreaInset`
        // modifier, no List needed).
        Group {
        if usesIPadSplit {
            AlohaCodaIPadSplitPage {
                immersiveHeader
            } content: {
                immersiveContent
            }
        } else {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
            // Yingxia `MusicLayout.rowSpacing` = 2
            // (`MusicView.swift:387`).
            // Page header — Yingxia `MusicLikedView.header`: VStack
            // spacing 14, count `.subheadline` monospacedDigit
            // secondary, then the buttons in an HStack spacing 10,
            // all disabled while the shown list is empty.
                if immersive {
                    immersiveHeader
                } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text(String(format: L.string("home.likedSongsCount"), filteredTracks.count))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            playFiltered(from: 0)
                        } label: {
                            ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                        }
                        // Yingxia `.controlButton(prominent:)`: the
                        // prominent Play button is tinted with the theme
                        // accent (`Brand.accent`).
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: viewModel.settingsStore.settings.themeAccent))
                        .disabled(filteredTracks.isEmpty)
                        Button {
                            playShuffledFiltered()
                        } label: {
                            ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                        }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(filteredTracks.isEmpty)
                        Button {
                            viewModel.player.enqueue(tracks: filteredTracks)
                        } label: {
                            ControlButtonLabel(title: L.string("search.enqueue"), systemImage: "text.line.last.and.arrowtriangle.forward")
                        }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(filteredTracks.isEmpty)
                    }
                    // (1.0.48) `.fixedSize()` is Yingxia's own
                    // (`MusicLikedView.header`, `MusicView.swift:1306`):
                    // without it the narrow host column (the Duo
                    // side bar takes ~84pt of the 466pt window)
                    // compresses the row and the rightmost label
                    // truncates — Jack's 1.0.47 report. The 1.0.44
                    // hazard (labels measuring ~zero width under
                    // `.fixedSize()`) was a List row: this page is
                    // a ScrollView + LazyVStack like Yingxia's, so
                    // the HStack takes its ideal width and every
                    // label renders in full.
                    .fixedSize()
                }
                // Yingxia's header carries `.padding(.bottom, 20)`
                // before the first row.
                .padding(.bottom, 20)
                }

            immersiveContent
            }
            // Yingxia `pageContainer` (`GlassKit.swift:735-740`): 16pt
            // on all sides, content capped at 1240pt wide.
            .padding(immersive ? 0 : 16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        // The theme canvas (1.0.35, Yingxia `screenBackdrop`): the
        // ScrollView sits on it directly — no List, so no opaque
        // section cards and no separators to clear.
        }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !immersive { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        }
        .alohaYingxiaDetailCover(
            coverURL: mergedTracks.first?.coverURL,
            enabled: immersive && !usesIPadSplit)
        .modifier(LikedSearchGate(active: !immersive, query: $filter))
        .alohaDetailSearchDrawer(filter: $filter, enabled: immersive && !usesIPadSplit)
        .alohaPhoneCoverFlow(
            title: L.string("home.likedSongs"),
            items: filteredTracks.enumerated().map { index, track in
                AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                   coverURL: track.coverURLString.flatMap(URL.init(string:)),
                                   title: track.title, subtitle: track.displayArtist ?? "")
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: viewModel.player, current: .collections,
            // Always a pushed page (collections card /
            // home route), never a tab root: detail, so
            // back pops to 我的收藏 instead of jumping
            // to the library root (Jack 2026-12-16).
            isDetail: true, isSongList: true, allowsEmpty: true,
            onPlay: { playFiltered(from: $0) })
        .navigationTitle(immersive ? "" : L.string("home.likedSongs"))
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: viewModel.player)
        .sheet(item: $addToPlaylistTrack) { track in
            AddToPlaylistSheet(track: track, viewModel: viewModel)
        }
        // Coda removal confirm (DownloadedMusicView.swift:
        // 524-529) for the complete-download menu state.
        .confirmationDialog(L.string("home.likedSongs"),
                            isPresented: $confirmsRemoveDownloads,
                            titleVisibility: .visible) {
            Button(L.string("coda.removePlaylistDownload"),
                   role: .destructive) { removeDownloads() }
            Button(L.string("home.renameCancel"), role: .cancel) {}
        }
        .refreshable { await loadPlatforms() }
        .task(id: AlohaPlatformFavoritesLoader.taskID) {
            await viewModel.reloadFavorites()
            await loadPlatforms()
        }
    }

    private func loadPlatforms() async {
        loadingPlatforms = true
        platformFavorites = await AlohaPlatformFavoritesLoader.load()
        loadingPlatforms = false
        loadedOnce = true
    }

    /// Play the filtered liked songs from an index (an ephemeral
    /// playlist, never saved). 沉浸 queues the whole sorted
    /// list (Coda LikedSongsView.swift:54-56: search narrows
    /// rows, playback queues the sorted list), so sort
    /// reaches the queue; classic queues the filtered list.
    private var isThisListQueue: Bool {
        viewModel.player.isCurrentQueue(
            trackIDs: sortOrder.sorted(mergedTracks).map(\.videoId))
    }

    private func playFiltered(from index: Int) {
        guard filteredTracks.indices.contains(index) else { return }
        let queue = immersive
            ? sortOrder.sorted(mergedTracks)
            : filteredTracks
        let start = immersive
            ? (queue.firstIndex(where: { $0.id == filteredTracks[index].id }) ?? 0)
            : index
        let playlist = SavedPlaylist(
            playlistId: "favorites",
            title: L.string("home.likedSongs"),
            sourceInput: "",
            isComplete: true,
            tracks: queue,
            source: queue.first?.source
        )
        viewModel.player.play(playlist: playlist, at: start)
    }

    /// … menu download state over the whole liked list
    /// (Coda DownloadCollectionButton tracks: model.tracks,
    /// PlaylistDetailView.swift:385-386), not the filter.
    private var downloadMenuState: AlohaCollectionDownloadState {
        AlohaCollectionDownloadState.state(
            tracks: mergedTracks, isSaved: isSaved,
            queue: viewModel.player.downloadQueue,
            removal: .removePlaylist)
    }

    private func isSaved(_ track: PlaylistTrack) -> Bool {
        if downloadsStore.localFileURL(for: track) != nil { return true }
        guard let saved = downloadsStore.tracks
            .first(where: { $0.id == track.videoId }) else { return false }
        return FileManager.default
            .fileExists(atPath: downloadsStore.fileURL(for: saved).path)
    }

    private func downloadMenuAction() {
        switch downloadMenuState {
        case .downloadAll, .resume:
            let tracks = mergedTracks
            Task {
                for track in tracks where !isSaved(track) {
                    await viewModel.player.download(track: track)
                }
            }
        case .stop:
            viewModel.player.downloadQueue?
                .remove(mergedTracks.map(\.videoId))
        case .removeAlbum, .removePlaylist:
            confirmsRemoveDownloads = true
        }
    }

    private func removeDownloads() {
        let ids = mergedTracks.map(\.videoId)
        viewModel.player.downloadQueue?.remove(ids)
        for trackID in ids {
            if let saved = downloadsStore.tracks
                .first(where: { $0.id == trackID }) {
                try? downloadsStore.delete(saved)
            }
        }
        downloadsStore.refresh()
    }

    /// Shuffle play of the filtered liked songs (1.0.42): the
    /// whole list is shuffled, first track random — Yingxia
    /// `MusicQueue.shuffled(tracks)` (`MusicQueue.swift:22-26`).
    private func playShuffledFiltered() {
        let list = immersive
            ? sortOrder.sorted(mergedTracks)
            : filteredTracks
        guard !list.isEmpty else { return }
        let playlist = SavedPlaylist(
            playlistId: "favorites",
            title: L.string("home.likedSongs"),
            sourceInput: "",
            isComplete: true,
            tracks: list,
            source: list.first?.source
        )
        viewModel.player.playShuffled(playlist: playlist)
    }
}

/// Classic pinned search only; 沉浸 search is in the
/// Coda header capsule.
private struct LikedSearchGate: ViewModifier {
    let active: Bool
    @Binding var query: String
    func body(content: Content) -> some View {
        if active {
            content.modifier(PushedSearchField(query: $query, prompt: L.string("favorites.searchPlaceholder")))
        } else {
            content
        }
    }
}

// MARK: Liked Albums & Playlists

/// Liked albums and playlists only — Yingxia's
/// `MusicLikedCollectionsView` (`MusicView.swift:731`): the liked
/// collections, newest first, as a cover grid (tap opens
/// the collection page; unlike from the row's menu or on its page).
/// No search field and no Play/Shuffle: Yingxia's collections page
/// has neither.
struct LikedCollectionsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    /// Coda `CardGrid` compact rule (`Cards.swift:146-159`),
    /// same grid as My Playlists (Jack 2026-12-16: 专辑和歌单
    /// 改网格).
    private var isCompact: Bool { horizontalSizeClass == .compact }
    /// The collection whose page is open (1.0.47): a Button +
    /// `.navigationDestination`, NOT a NavigationLink. A List draws
    /// its own disclosure chevron beside every NavigationLink row,
    /// which stacked on top of the hand-drawn chevron Yingxia's
    /// `MusicCollectionRow` draws (`MusicView.swift:817`) and showed
    /// as a double `>>` on device (Jack 2026-12-08). With no
    /// NavigationLink in the row the system draws nothing, and only
    /// Yingxia's single hand-drawn chevron remains. Same pattern as
    /// `appleAlbumDestination` in `MusicSearchView`.
    @State private var selectedCollection: MusicCollection?
    /// Merge (Jack 2026-12-22): signed-in platforms' saved
    /// albums and subscribed playlists join the local
    /// liked collections, deduped by title+artist / title;
    /// a platform card opens that platform's page (Coda
    /// CollectionsView openDestination, :199-245).
    @State private var platformFavorites = AlohaPlatformFavorites()
    @State private var loadingPlatforms = false
    @State private var loadedOnce = false
    @State private var selectedPlatformAlbum: AlohaCollectedAlbum?
    @State private var selectedPlatformPlaylist: AlohaLibraryEntry?

    private var platformAlbums: [AlohaCollectedAlbum] {
        let localKeys = Set(viewModel.favorites.collections
            .filter { $0.kind == .album }.map {
                AlohaPlatformFavoritesLoader.songKey(title: $0.title, artist: $0.subtitle)
            })
        return platformFavorites.albums.filter {
            !localKeys.contains(AlohaPlatformFavoritesLoader.songKey(
                title: $0.shown.title, artist: $0.shown.artistName))
        }
    }
    private var platformPlaylists: [AlohaLibraryEntry] {
        let localKeys = Set(viewModel.favorites.collections
            .filter { $0.kind == .playlist }.map {
                AlohaPlatformFavoritesLoader.titleKey($0.title)
            })
        return platformFavorites.subscribedPlaylists.filter {
            !localKeys.contains(
                AlohaPlatformFavoritesLoader.titleKey($0.playlist.title))
        }
    }
    private var isEmptyMerged: Bool {
        viewModel.favorites.collections.isEmpty
            && platformAlbums.isEmpty && platformPlaylists.isEmpty
    }

    /// Yingxia `MusicCollectionRow.details()` (`MusicView.swift:863`):
    /// subtitle · "%lld songs" · year · platform, joined " · ".
    private func detailsText(_ collection: MusicCollection) -> String {
        var parts: [String] = []
        if let subtitle = collection.subtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        if let count = collection.trackCount {
            parts.append(String(format: L.string("home.tracksCount"), count))
        }
        if let year = collection.year {
            parts.append(year)
        }
        parts.append(L.platformName(collection.platform))
        return parts.joined(separator: " · ")
    }

    /// A platform saved album / subscribed playlist card,
    /// the local grid card's shape.
    private func platformCard(coverURL: URL?, title: String, details: String,
                              trackCount: Int?, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        GeometryReader { proxy in
                            if let coverURL {
                                CachedCoverImage(url: coverURL) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Color.secondary.opacity(0.2)
                                }
                                .frame(width: proxy.size.width, height: proxy.size.width)
                                .clipped()
                            } else {
                                Image(systemName: symbol)
                                    .font(.title)
                                    .foregroundStyle(.secondary)
                                    .frame(width: proxy.size.width, height: proxy.size.width)
                                    .background(Color.secondary.opacity(0.2))
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .overlay(alignment: .topLeading) {
                        if let trackCount {
                            HStack(spacing: 4) {
                                Image(systemName: "play.circle")
                                Text(String(format: L.string("coda.library.trackBadge"), trackCount))
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: Capsule())
                            .padding(8)
                        }
                    }
                Text(AlohaContentText.display(title))
                    .font(.body.weight(.medium))
                    .lineLimit(2, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var failureRows: some View {
        ForEach(platformFavorites.failures, id: \.platform.provider) { failure in
            HStack(spacing: 8) {
                AlohaPlatformMark(provider: failure.platform.provider,
                                  glyph: failure.platform.descriptor.glyph,
                                  shortName: failure.platform.descriptor.shortName,
                                  name: failure.platform.descriptor.name, size: 20)
                    .foregroundStyle(.secondary)
                Text(failure.message).lineLimit(2).foregroundStyle(.secondary)
                Button(L.string("coda.retry")) {
                    Task { await loadPlatforms() }
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }

    var body: some View {
        ScrollView {
            if isEmptyMerged {
                if loadingPlatforms || !loadedOnce {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    emptyState(symbol: "heart", title: L.string("favorites.noCollections"), message: L.string("favorites.noCollectionsMessage"), settings: viewModel.settingsStore.settings)
                        .padding(.top, 40)
                }
            } else {
                // Grid, same Coda `CardGrid` as My Playlists
                // (`Cards.swift:151-165`, content inset 20):
                // two flexible columns compact, adaptive 178
                // otherwise; square cover radius 22, count
                // capsule top-leading, title below.
                LazyVGrid(columns: isCompact
                            ? [GridItem(.flexible(), spacing: 16, alignment: .top),
                               GridItem(.flexible(), spacing: 16, alignment: .top)]
                            : [GridItem(.adaptive(minimum: 178, maximum: 178), spacing: 16, alignment: .top)],
                          alignment: .leading, spacing: 24) {
                    ForEach(viewModel.favorites.collections) { collection in
                        Button {
                            selectedCollection = collection
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Color.clear
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay {
                                        GeometryReader { proxy in
                                            if let cover = collection.artworkURL {
                                                CachedCoverImage(url: cover) { image in
                                                    image.resizable().scaledToFill()
                                                } placeholder: {
                                                    Color.secondary.opacity(0.2)
                                                }
                                                .frame(width: proxy.size.width, height: proxy.size.width)
                                                .clipped()
                                            } else {
                                                Image(systemName: collection.kind == .album ? "square.stack" : "music.note.list")
                                                    .font(.title)
                                                    .foregroundStyle(.secondary)
                                                    .frame(width: proxy.size.width, height: proxy.size.width)
                                                    .background(Color.secondary.opacity(0.2))
                                            }
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                                    )
                                    .overlay(alignment: .topLeading) {
                                        if let count = collection.trackCount {
                                            HStack(spacing: 4) {
                                                Image(systemName: "play.circle")
                                                Text(String(format: L.string("coda.library.trackBadge"), count))
                                                    .font(.caption2.weight(.semibold))
                                                    .monospacedDigit()
                                                    .lineLimit(1)
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.black.opacity(0.45), in: Capsule())
                                            .padding(8)
                                        }
                                    }
                                Text(AlohaContentText.display(collection.title))
                                    .font(.body.weight(.medium))
                                    .lineLimit(2, reservesSpace: true)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(detailsText(collection))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if immersive {
                                // Coda playlistMenu shape
                                // (AggregateLibrarySections
                                // .swift:305-329): open /
                                // Divider / unsubscribe
                                // (star.slash). No 播放 row:
                                // a host collection's tracks
                                // load on its page, unlike a
                                // library playlist entry
                                // (Jack 2026-12-22: 音乐库统一).
                                Button {
                                    selectedCollection = collection
                                } label: {
                                    Label(L.string(collection.kind == .album
                                                   ? "collection.viewAlbum"
                                                   : "coda.library.open"),
                                          menuIcon: collection.kind == .album
                                          ? "square.stack" : "music.note.list")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    Task { await viewModel.toggleLike(collection: collection) }
                                } label: {
                                    Label(L.string("favorites.unlike"), menuIcon: "star.slash")
                                }
                            } else {
                            Button(role: .destructive) {
                                Task { await viewModel.toggleLike(collection: collection) }
                            } label: {
                                Label(L.string("favorites.unlike"), menuIcon: "heart.slash")
                            }
                            }
                        }
                    }
                    ForEach(platformAlbums) { item in
                        platformCard(
                            coverURL: item.shown.coverURL
                                ?? item.hits.compactMap(\.album.coverURL).first,
                            title: item.shown.title,
                            details: [item.shown.artistName,
                                      item.shown.trackCount.map {
                                          String(format: L.string("home.tracksCount"), $0)
                                      },
                                      item.hits[0].platform.descriptor.name]
                                .compactMap { $0 }.filter { !$0.isEmpty }
                                .joined(separator: " · "),
                            trackCount: item.shown.trackCount,
                            symbol: "square.stack") {
                            selectedPlatformAlbum = item
                        }
                    }
                    ForEach(platformPlaylists) { entry in
                        platformCard(
                            coverURL: entry.playlist.coverURL,
                            title: entry.playlist.title,
                            details: [entry.playlist.trackCount > 0
                                        ? String(format: L.string("home.tracksCount"),
                                                 entry.playlist.trackCount) : nil,
                                      entry.platform.descriptor.name]
                                .compactMap { $0 }.joined(separator: " · "),
                            trackCount: entry.playlist.trackCount > 0
                                ? entry.playlist.trackCount : nil,
                            symbol: "music.note.list") {
                            selectedPlatformPlaylist = entry
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            failureRows
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .alohaPhoneCoverFlow(
            title: L.string("home.likedCollections"),
            items: viewModel.favorites.collections.map { collection in
                AlohaCoverFlowItem(id: collection.id, coverURL: collection.artworkURL,
                                   title: collection.title,
                                   subtitle: detailsText(collection))
            } + platformAlbums.map { item in
                AlohaCoverFlowItem(id: "platform-album:" + item.id,
                                   coverURL: item.shown.coverURL,
                                   title: item.shown.title,
                                   subtitle: item.shown.artistName)
            } + platformPlaylists.map { entry in
                AlohaCoverFlowItem(id: "platform-playlist:" + entry.id,
                                   coverURL: entry.playlist.coverURL,
                                   title: entry.playlist.title,
                                   subtitle: entry.platform.descriptor.name)
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: viewModel.player, current: .collections,
            isDetail: true, allowsEmpty: true,
            onPlay: { openCoverFlow(at: $0) },
            onOpen: { openCoverFlow(at: $0) })
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: viewModel.player, contentGap: 16)
        .navigationDestination(isPresented: Binding(
            get: { selectedCollection != nil },
            set: { if !$0 { selectedCollection = nil } }
        )) {
            if let collection = selectedCollection {
                MusicCollectionView(collection: collection, viewModel: viewModel)
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { selectedPlatformAlbum != nil },
            set: { if !$0 { selectedPlatformAlbum = nil } }
        )) {
            if let item = selectedPlatformAlbum {
                AlohaPluginAlbumView(album: item.hits[0].album,
                                     platform: item.hits[0].platform,
                                     viewModel: viewModel, current: .collections)
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { selectedPlatformPlaylist != nil },
            set: { if !$0 { selectedPlatformPlaylist = nil } }
        )) {
            if let entry = selectedPlatformPlaylist {
                AlohaPluginPlaylistView(playlist: entry.playlist,
                                        platform: entry.platform,
                                        viewModel: viewModel, current: .collections)
            }
        }
        .refreshable { await loadPlatforms() }
        .task(id: AlohaPlatformFavoritesLoader.taskID) {
            await viewModel.reloadFavorites()
            await loadPlatforms()
        }
    }

    private func openCoverFlow(at index: Int) {
        let local = viewModel.favorites.collections
        if local.indices.contains(index) {
            selectedCollection = local[index]
        } else if platformAlbums.indices.contains(index - local.count) {
            selectedPlatformAlbum = platformAlbums[index - local.count]
        } else {
            let rest = index - local.count - platformAlbums.count
            if platformPlaylists.indices.contains(rest) {
                selectedPlatformPlaylist = platformPlaylists[rest]
            }
        }
    }

    private func loadPlatforms() async {
        loadingPlatforms = true
        platformFavorites = await AlohaPlatformFavoritesLoader.load()
        loadingPlatforms = false
        loadedOnce = true
    }
}

// MARK: - Shared empty state

/// Yingxia's `EmptyResults` (symbol + title + message), centred —
/// the shape `AlohaHomeView.emptyState` already uses. Shared by
/// both liked pages.
/// Yingxia's `EmptyResults` (`StateViews.swift:171`, section
/// scale): a 76pt glass disc with the symbol (`StateArt`,
/// `StateViews.swift:33`), title 20 semibold, message 15
/// secondary, spacing 16, padding vertical 40, horizontal the
/// 16pt gutter. A failure uses the problem tone with a
/// Retry/Reset action button, as Yingxia's `ErrorState` and
/// filtered-out `EmptyResults` do. Jack's override
/// (2026-12-11, screenshots of the cached-songs and
/// my-playlists empty pages): the centre disc follows the
/// colour theme on every page — neutral ink and disc tint
/// are the theme accent (tint at 0.08), not Yingxia
/// `StateTone`'s fixed blue ink / `Brand.cyan` tint
/// (`StateViews.swift:13-27`). The problem tone stays
/// amber-based: ink and tint are the theme's amber
/// (`Brand.amber`, golden 1.0/0.76/0.30 in Classic, not
/// orange) in both appearances. `settings` supplies them;
/// nil falls back to the default (Classic) settings, and
/// every call site passes its real settings.
func emptyState(symbol: String, title: String, message: String?, problem: Bool = false,
                actionTitle: String? = nil, actionSymbol: String = "arrow.counterclockwise",
                actionPerform: (() -> Void)? = nil, settings: PluginSettings? = nil,
                /// Multi-line or lengthy technical text kept behind "Show details", as Yingxia's `ErrorState`
                /// does (`StateViews.swift:120-140`) — the card shows the summarized message, the raw text stays
                /// one tap away. Empty means no disclosure.
                details: String? = nil,
                /// The action button is disabled while the page is busy retrying, as Yingxia's `ErrorState` does
                /// (`StateViews.swift:210-243` — `retry` with `busy`).
                actionDisabled: Bool = false) -> some View {
    // Jack 2026-12-11: neutral ink/tint are the theme accent;
    // problem ink/tint are the theme amber. Nil settings
    // means the default theme, never a fixed colour.
    let settings = settings ?? PluginSettings()
    let amber = settings.themeAmber
    let accent = settings.themeAccent
    return VStack(spacing: 16) {
        Image(systemName: symbol)
            .font(.system(size: 76 * 0.4, weight: .semibold))
            .foregroundStyle(problem ? amber : accent)
            .frame(width: 76, height: 76)
            .glassSurface(.regular.tint((problem ? amber : accent).opacity(0.08)), in: Circle())
            .accessibilityHidden(true)
            .padding(.bottom, 6)
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 20, weight: .semibold))
            if let message {
                Text(message)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        if let actionTitle, let actionPerform {
            Button(action: actionPerform) {
                Label(actionTitle, systemImage: actionSymbol).padding(.horizontal, 8)
            }
            .buttonStyle(GlassButtonStyle())
            .padding(.top, 6)
            .disabled(actionDisabled)
        }
        if let details, !details.isEmpty {
            EmptyStateDetails(details: details)
        }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 40)
    .padding(.horizontal, 16)
    .listRowBackground(Color.clear)
    .listRowSeparator(.hidden)
}

/// The technical text behind "Show details" on an error card — Yingxia `StateMessage`'s details
/// (`StateViews.swift:120-140`): monospaced caption text in a glass box, up to 180pt tall, as the search page's
/// failure state does (`MusicSearchView.swift:1624-1640`).
private struct EmptyStateDetails: View {
    let details: String
    @State private var shown = false

    var body: some View {
        VStack(spacing: 12) {
            Button { withAnimation(.smooth(duration: 0.25)) { shown.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(L.string(shown ? "search.hideDetails" : "search.showDetails"))
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).rotationEffect(.degrees(shown ? 180 : 0))
                }
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassSurface(.regular.interactive(), in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            if shown {
                ScrollView {
                    Text(details).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                }
                .frame(maxHeight: 180)
                .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .frame(maxWidth: 560)
            }
        }
    }
}
