import SwiftUI
import UIKit
import PhotosUI
import Combine

// MARK: - Home view (1.0.9, Yingxia UI spec §1/§2)
//
// ScrollView + LazyVStack under a NavigationStack, with the
// search box as `.searchable` (not an in-page text field). The
// sections come from `MusicHomeSections.sections(...)` in render
// order: continue-playing card, liked songs, liked collections,
// my playlists, downloads (only with downloads), browse shelves,
// recent plays, or the empty state when there is nothing at all.
// The YouTube / Spotify paste box is gone from the page: importing
// an external playlist is one row at the top that opens a sheet.
// All user-visible strings go through `L.string(_:)` (plugin
// bundle, zh-Hans + en); no hardcoded Chinese-only UI.


/// One channel (QQ / NetEase) as browse shelves + album lookup.
/// A real platform plugin serves it when installed; otherwise
/// the host Yingxia catalog does, behind the added tvbox
/// official source (Jack 2026-12-14 15:44 HST: 单加 tvbox 地址
/// 就有内容，宿主目录按映匣 — Yingxia MusicBrowse.swift shelves
/// from QQMusicCatalog/NeteaseMusicCatalog browseSections).
/// Plugin shelves keep the host shelves' ids/titles (charts /
/// playlists / albums) from `coda.charts@1.getToplists`,
/// `recommendations@1.getRecommendedCollections` and
/// `coda.browse@1.getNewAlbums`; a capability the plugin lacks
/// simply leaves that shelf out.
struct AlohaChannelBrowseSource: MusicBrowseSource, MusicCollectionSource {
    let platform: MusicPlatform
    var mayBeEmpty: Bool { true }

    private func plugin() async -> AlohaScriptPlatform? {
        await MainActor.run { AlohaChannelPlugin.platform(platform.rawValue) }
    }

    func browseSections() async throws -> [MusicBrowseSection] {
        guard let plugin = await plugin() else {
            // Host Yingxia shelves behind the gate.
            let enabled = await MainActor.run { AlohaChannelPlugin.hostAvailable(platform.rawValue) }
            guard enabled, let source = AlohaChannelPlugin.hostCollectionSource(platform)
            else { return [] }
            return try await source.browseSections()
        }
        var sections: [MusicBrowseSection] = []
        var attempted = false
        var answered = false
        if await plugin.has("coda.charts@1", "getToplists") {
            attempted = true
            if let charts = try? await plugin.toplists() {
                answered = true
                sections.append(MusicBrowseSection(
                    id: MusicBrowse.charts, title: L.string("browse.shelf.charts"),
                    collections: charts.prefix(30).map { playlistCollection($0) }))
            }
        }
        if await plugin.has("recommendations@1", "getRecommendedCollections") {
            attempted = true
            if let playlists = try? await plugin.recommendedPlaylists(limit: 30) {
                answered = true
                sections.append(MusicBrowseSection(
                    id: MusicBrowse.playlists, title: L.string("browse.shelf.playlists"),
                    collections: playlists.prefix(30).map { playlistCollection($0) }))
            }
        }
        if await plugin.has("coda.browse@1", "getNewAlbums") {
            attempted = true
            if let albums = try? await plugin.newAlbums(limit: 30) {
                answered = true
                sections.append(MusicBrowseSection(
                    id: MusicBrowse.albums, title: L.string("browse.shelf.albums"),
                    collections: albums.prefix(30).map { albumCollection($0) }))
            }
        }
        // Every shelf the plugin offers failed: that is the
        // incomplete-shelves state, as a failed host catalog was.
        if attempted, !answered { throw SourceError.noResource }
        return sections.filter { !$0.collections.isEmpty }
    }

    func searchCollections(_ query: String, kind: MusicCollection.Kind, page: Int) async throws -> [MusicCollection] {
        guard page == 1 else { return [] }
        guard let plugin = await plugin() else {
            let enabled = await MainActor.run { AlohaChannelPlugin.hostAvailable(platform.rawValue) }
            guard enabled, let source = AlohaChannelPlugin.hostCollectionSource(platform)
            else { return [] }
            return try await source.searchCollections(query, kind: kind, page: page)
        }
        switch kind {
        case .album:
            return try await plugin.searchAlbums(keyword: query, limit: 30)
                .map { albumCollection($0) }
        case .playlist:
            return try await AlohaChannelPlugin.searchCollections(
                platform.rawValue, query: query, kind: .playlist)
        }
    }

    func tracks(of collection: MusicCollection) async throws -> [PlaylistTrack] {
        guard let plugin = await plugin() else {
            let enabled = await MainActor.run { AlohaChannelPlugin.hostAvailable(platform.rawValue) }
            guard enabled, let source = AlohaChannelPlugin.hostCollectionSource(platform)
            else { throw SourceError.noChannels }
            return try await source.tracks(of: collection)
        }
        if collection.kind == .playlist {
            return try await AlohaChannelPlugin.playlistTracks(
                platform.rawValue, playlistId: collection.collectionID).tracks
        }
        let provider = await MainActor.run {
            AlohaChannelPlugin.providerID(platform.rawValue)
        }
        let album = AlohaPluginAlbum(
            id: collection.collectionID, title: collection.title,
            artistName: collection.subtitle ?? "",
            coverURL: collection.artworkURL,
            trackCount: collection.trackCount, releaseType: nil,
            releaseDateMS: nil,
            provider: provider)
        let songs = try await plugin.albumSongs(album)
        await MainActor.run { AlohaPluginSongRegistry.shared.remember(songs) }
        return songs.map { song in
            var albumIDs: [MusicPlatform: String]?
            if let albumID = song.data["albumMid"]?.string
                ?? song.data["albumId"]?.string, !albumID.isEmpty {
                albumIDs = [platform: albumID]
            }
            return PlaylistTrack(
                videoId: song.id, title: song.title,
                artist: song.artists.isEmpty ? nil : song.artists,
                durationSeconds: song.duration > 0 ? song.duration : nil,
                coverURLString: song.coverURL?.absoluteString,
                source: PlaylistSource(rawValue: platform.rawValue),
                catalogIDs: [platform: song.id],
                album: song.album.isEmpty ? nil : song.album,
                albumIDs: albumIDs)
        }
    }

    private func playlistCollection(_ playlist: AlohaPluginPlaylist) -> MusicCollection {
        MusicCollection(
            kind: .playlist, platform: platform, collectionID: playlist.id,
            title: playlist.title,
            subtitle: playlist.data[AlohaPluginModels.creatorNameKey]?.string,
            artworkURLString: playlist.coverURL?.absoluteString,
            trackCount: playlist.trackCount > 0 ? playlist.trackCount : nil)
    }

    private func albumCollection(_ album: AlohaPluginAlbum) -> MusicCollection {
        MusicCollection(
            kind: .album, platform: platform, collectionID: album.id,
            title: album.title,
            subtitle: album.artistName.isEmpty ? nil : album.artistName,
            artworkURLString: album.coverURL?.absoluteString,
            trackCount: album.trackCount)
    }
}

@MainActor
final class AlohaViewModel: ObservableObject {
    let context: any AlohaContext
    private let store: PlaylistStore
    /// Liked songs and collections (favorites.json, same directory
    /// as the playlists file). The same store is handed to the
    /// player, so Now Playing can like the current track.
    private let favoritesStore: FavoritesStore
    @Published var favorites = Favorites() {
        didSet { likedTrackKeys = nil }
    }
    /// Liked-song keys, rebuilt lazily after `favorites`
    /// changes: `isLikedSync` runs per visible row (heart
    /// and classic menu), and scanning the liked list
    /// building a key per entry made long playlists
    /// hitch while scrolling (Jack 2026-12-31).
    private var likedTrackKeys: Set<String>?
    /// A collection pushed from "Go to Album" (a track row's
    /// context menu) or an artist page: the root list owns the
    /// navigation destination, any pushed page can set it.
    @Published var albumDestination: MusicCollection? {
        didSet {
            // Latch on every set, not only from nil: a
            // value left over from another tab kept the
            // old owner, so the showing stack's gate
            // stayed shut and the tap did nothing.
            if albumDestination != nil {
                albumOwnerStackID = activeBrowseStackID
            }
        }
    }
    /// An artist name pushed from "View Artist": the artist page
    /// looks the artist up itself.
    @Published var artistDestination: String? {
        didSet {
            if artistDestination != nil {
                artistOwnerStackID = activeBrowseStackID
            }
        }
    }
    /// Which tab stack is showing (the app root keeps this
    /// current; the plugin has one stack). The global
    /// destinations below are registered on EVERY tab stack,
    /// so without an owner every stack presented the same
    /// detail: tapping another tab in a playlist showed that
    /// same playlist sliding over itself, tab after tab
    /// (Jack video 2026-12-25 23:54 HST). A destination
    /// latches the showing stack as its owner when it is set
    /// and only that stack presents it; switching tabs shows
    /// the other tab's own root, switching back finds the
    /// detail still open in its own stack.
    var activeBrowseStackID = "plugin"
    @Published var browseOwnerStackID = "plugin"
    @Published var albumOwnerStackID = "plugin"
    @Published var artistOwnerStackID = "plugin"
    /// A browse route pushed from a song menu's 查看专辑/
    /// 查看歌手 row: Coda's menu rows are Buttons calling
    /// `openDestination` (TrackList.swift:600-608), because
    /// a NavigationLink inside a contextMenu is not a menu
    /// item and SwiftUI drops it — the rows never appeared
    /// on 探索 charts (Jack 2026-12-22: 完全没修改过).
    /// Same shape as `albumDestination` above: the stack
    /// roots own the destination, any page can set it.
    /// Setting it PUSHES onto a stack (Jack 2026-12-25:
    /// 该歌手的其他专辑点击无反应): the old single slot
    /// meant a route set from inside an already-pushed
    /// album page replaced the slot in place — the
    /// destination view kept its loaded state, so the
    /// page visibly did nothing. Each stack level now
    /// registers the next (alohaBrowseDestinations), so
    /// album → other album → … pushes and backs one
    /// level at a time. Assigning nil clears the stack.
    @Published var browseDestinationStack: [AlohaBrowseRoute] = [] {
        didSet {
            if browseDestinationStack.isEmpty {
                browsePresentedByHost = false
            }
        }
    }
    /// Value-pushed browse pages currently showing
    /// （推荐歌单列表 aggregateGrid, category, artist…):
    /// they are in the NavigationStack path, not in
    /// browseDestinationStack. A route set from one of
    /// them （列表里点歌单） must push on top of that
    /// page; the root-anchored isPresented destination
    /// instead presents from the stack root and pops
    /// the list, so back landed on 主页 (Jack
    /// 2026-12-25: 进入推荐歌单列表再进去歌单，返回
    /// 被返回主页）. The showing host page registers
    /// the push itself (nextBrowseLevel from its
    /// baseline); browsePresentedByHost latches that
    /// choice at append time so the root destination
    /// stays out of the way even after the host page
    /// disappears under the pushed page.
    var browseValueHostCount = 0
    @Published var browsePresentedByHost = false
    var browseDestination: AlohaBrowseRoute? {
        get { browseDestinationStack.last }
        set {
            if let newValue {
                if browseDestinationStack.isEmpty
                    || browseOwnerStackID != activeBrowseStackID {
                    // Fresh push from the showing stack.
                    // A stack left over under another owner
                    // (detail open in a tab since left, or
                    // an owner latched to a stack that
                    // never presented) must not swallow
                    // this tap by appending to it: the
                    // showing stack's gate stayed shut and
                    // every cover after it was dead too
                    // (Jack 2026-12-26, 探索/推荐 all
                    // covers). Same-owner appends (other
                    // album from inside a detail) keep
                    // stacking below.
                    browseOwnerStackID = activeBrowseStackID
                    browsePresentedByHost = browseValueHostCount > 0
                    browseDestinationStack = [newValue]
                    return
                }
                guard browseDestinationStack.last != newValue else { return }
                browseDestinationStack.append(newValue)
            } else {
                browseDestinationStack.removeAll()
            }
        }
    }
    /// A track pushed from Now Playing's "more" menu
    /// ("Add to Playlist"): the root view presents the
    /// add-to-playlist sheet for it.
    @Published var addToPlaylistTrack: PlaylistTrack?
    /// A track whose download source is being picked (Coda
    /// `DownloadSourceRequest`, DownloadSourcePicker.swift:
    /// 3-7): the root presents the 选择下载音源 sheet for it,
    /// whichever page's song menu asked (沉浸 缓存…).
    @Published var downloadSourceTrack: PlaylistTrack?
    let settingsStore: PluginSettingsStore
    let subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore
    /// Imported music extensions (Phase 4), source health, and
    /// playback history: the same stores the player and the
    /// settings page use, so an extension toggled in settings
    /// reaches the resolver without a restart.
    let extSources: ExtLibraryStore
    let healthStore: SourceHealthStore
    let historyStore: PlaybackHistoryStore
    let lyricsStore: LyricsStore
    /// Downloaded tracks (1.0.9, model layer): the home page used
    /// to read `hasDownloads` for its entry row; since 1.0.83 the
    /// entry row always shows (audit item 11) and the home no
    /// longer gates on it. The downloads page reads the tracks.
    /// Created here so the home and downloads pages share one store.
    let downloadsStore: DownloadsStore
    /// Browse shelves (1.0.74): the module-shared `MusicBrowseModel`
    /// (Yingxia `Store.musicBrowse`, `App/Store.swift:17`) — the
    /// shelves live here, not in the view's `@State`, so a tab
    /// switch, a scroll-away or a search-and-clear no longer drops
    /// them and re-fetches. The home page and the full browse page
    /// share this one model.
    let browseModel = MusicBrowseModel(sources: [
        AlohaChannelBrowseSource(platform: .qq),
        AlohaChannelBrowseSource(platform: .netease),
    ])
    /// Recent searches (1.0.9): home chips + search page share it.
    let recentSearches = RecentSearches()
    let player: PlayerViewModel

    /// Colour-theme forwarding (1.0.35): the theme lives in the
    /// shared settings store, but the home, the pushed pages and
    /// the root view observe this view model, not the store — so
    /// a theme pick never redrew them (Jack 2026-12-08 14:44
    /// HST: picking a theme changed nothing on the home page).
    /// Forward the store's changes so every observer redraws.
    private var cancellables = Set<AnyCancellable>()

    @Published var urlText = ""
    @Published var isAdding = false
    @Published var errorKey: String?
    @Published var playlists: [SavedPlaylist] = []
    @Published var refreshingPlaylistId: String?
    /// Bumped whenever a playlist's picture file changes under
    /// the views (a collage made, a photo chosen or removed):
    /// `PlaylistArtwork` redraws on it, so a cover that lands
    /// after its row is already on screen still appears.
    @Published var artworkRevision = 0
    /// Collages already attempted this launch, by list + the
    /// covers they would be made from: a list whose covers
    /// cannot be fetched is not retried on every reload, but a
    /// refresh that changes its first songs tries again.
    private var collageAttempted: Set<String> = []
    private var collageBackfillRunning = false
    /// Recently played tracks (Phase 4), newest first, at most 20
    /// (the home list's cap). Reloaded whenever the player
    /// records a position.
    @Published var recentHistory: [PlaybackHistoryEntry] = []
    /// How many history entries there are in total (the store
    /// caps at 50): the home "See All" row shows only past 20
    /// (Yingxia `MusicHome`, App/MusicView.swift:417 —
    /// `library.history.count > 20`), so the home list's own
    /// 20-entry cap cannot answer it.
    @Published var historyTotalCount = 0
    /// Where listening stopped: the whole saved queue (1.0.41,
    /// Yingxia `MusicLibrary.resumePoint`). Loaded with the
    /// history, so the continue card shows the queue that was
    /// playing — not just the one track that stopped.
    @Published var resumePoint: PlaybackResumePoint?
    /// Whether a track is current (1.0.117): the only player
    /// fact the home reads through this view model — the
    /// Continue card hides while a track is current
    /// (`resumablePoint`). Publishing this Bool, and only when
    /// it flips, replaces forwarding every track change as a
    /// whole-model `objectWillChange`: switching songs while
    /// one is already current no longer recomputes the home.
    /// Yingxia reads the track per property
    /// (`App/MusicView.swift:433`); this is the narrowest form
    /// the ObservableObject architecture allows.
    @Published private(set) var hasCurrentTrack = false

    init(context: any AlohaContext, settingsStore: PluginSettingsStore, subscription: CloudMusicSubscription, lxSources: LXSourceLibraryStore, extSources: ExtLibraryStore, healthStore: SourceHealthStore, historyStore: PlaybackHistoryStore, lyricsStore: LyricsStore) {
        self.context = context
        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
        self.extSources = extSources
        self.healthStore = healthStore
        self.historyStore = historyStore
        self.lyricsStore = lyricsStore
        self.store = PlaylistStore(directory: context.dataDirectory)
        self.favoritesStore = FavoritesStore(directory: context.dataDirectory)
        // Downloads live in `context.downloadsDirectory`
        // (Documents in the app, the data directory in the
        // plugin); the old Application Support folder is the
        // legacy side the store migrates from, once. In the
        // plugin both are the same folder and the store's
        // migration is a no-op.
        self.downloadsStore = DownloadsStore(
            directory: context.downloadsDirectory,
            legacyDirectory: context.dataDirectory.appendingPathComponent("Downloads", isDirectory: true))
        // Typed intermediate: the nine-argument init plus a
        // trailing closure in one expression is the same shape
        // that made the compiler give up on `homeSections`
        // (Build #263, 1.0.42).
        let log: (String) -> Void = { message in
            context.logger.log(message, level: .info, tag: "AlohaPlugin")
        }
        self.player = PlayerViewModel(settingsStore: settingsStore, subscription: subscription, lxSources: lxSources, favoritesStore: favoritesStore, extSources: extSources, historyStore: historyStore, healthStore: healthStore, lyricsStore: lyricsStore, downloadsStore: downloadsStore, log: log)
        // The player's own like toggle (Now Playing's menu) reloads
        // this view model's published favorites list.
        player.onFavoritesChanged = { [weak self] in
            Task { await self?.reloadFavorites() }
        }
        player.onHistoryChanged = { [weak self] in
            Task { await self?.reloadHistory() }
        }
        // Now Playing's "more" menu (1.0.9): view artist / album
        // need the home navigation, so the player calls back
        // here. The cover is dismissed first; the destination is
        // set underneath and pushes once it lifts. Add to
        // Playlist needs no hook since 1.0.114: the menu holds
        // Yingxia's submenu itself (`MusicPlaylistMenu`), as the
        // cached page's menu does.
        player.onViewArtist = { [weak self] name in
            guard let self else { return }
            self.player.nowPlayingPresented = false
            self.artistDestination = name
        }
        player.onViewAlbum = { [weak self] track in
            guard let self else { return }
            self.player.nowPlayingPresented = false
            Task { await self.openAlbum(for: track) }
        }
        Task { await reload() }
        Task { await reloadFavorites() }
        Task { await reloadHistory() }
        // Forward the settings store's changes (1.0.35): the
        // theme (and every other setting) lives there, while
        // the views observe this view model — without this, a
        // theme pick redraws the picker page only, never the
        // home or the pushed pages.
        // (1.0.122) `$settings`, not `objectWillChange`: the
        // latter fires in the @Published willSet, before the
        // new theme is stored, so a redraw it triggers can
        // still read the previous palette and nothing
        // invalidates the page again until navigation — the
        // same lag the player fixed in 1.0.69.
        settingsStore.$settings.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        // Forward the player's current track (1.0.36): the
        // continue-playing card shows only while there is no
        // current track — `resumablePoint` guards on it, as
        // Yingxia's `resumable = store.music.track == nil ?
        // library.resumePoint : nil` — but the home observes
        // this view model, not the player, so without this a
        // track starting (or the mini bar closing) never
        // redraws the home and the card stays visible while
        // playing. Only the track is forwarded, not the whole
        // player: its progress ticks must not redraw the home.
        // (1.0.45) The old `player.$currentTrack` Combine
        // bridge is gone with `@Published`: the player now
        // calls `onCurrentTrackChanged` from `currentTrack`'s
        // `didSet` instead (see `PlayerViewModel`).
        player.onCurrentTrackChanged = { [weak self] in
            guard let self else { return }
            let has = self.player.currentTrack != nil
            if has != self.hasCurrentTrack { self.hasCurrentTrack = has }
        }
        // Forward recent-search changes (1.0.40): the home
        // chips and the search page read
        // `recentSearches.queries`, but both observe this
        // view model, not the store — the same gap as the
        // 1.0.35 theme and 1.0.36 continue-card fixes. Without
        // this, 清空 clears the data (the chips come back
        // empty after a restart) but never redraws the home,
        // so the chips stay on screen (Jack 2026-12-08
        // 16:01 HST: 清空键没有作用). Yingxia's Clear sets
        // view state (`historyData = Data()`, MusicView
        // `recentSearches`), so its view redraws; here the
        // forwarding is the equivalent.
        recentSearches.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        // Forward source availability (2026-12-12): home,
        // discover and search gate built-in content on the
        // added official source and on installed platform
        // plugins (YouTube), but observe this view model, not
        // those stores — adding/removing a source or plugin
        // must redraw them without a restart.
        subscription.$officialSourceURL.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        AlohaPluginManager.shared.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        AlohaAggregateMode.shared.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        // Refresh the added official source in the background
        // (no-op when none was added; nothing is built in).
        Task { await subscription.refresh() }
        // Warm the LX source sessions in the background, so imported
        // sources can resolve from the first track — then check
        // once for script updates, also in the background (the
        // check downloads; it never blocks this init or playback).
        Task {
            await lxSources.refresh()
            await lxSources.startupUpdateCheck()
        }
    }

    func reload() async {
        playlists = await store.loadAll()
        // Lists imported before collage covers existed (or
        // whose covers could not be fetched then) get theirs
        // now, in the background — one at a time, each row
        // redrawn as its cover lands.
        Task { await backfillCollages() }
    }

    /// Make one list's collage cover if it needs one (1.0.112,
    /// Jack: YouTube / Spotify imports wear their first four
    /// songs' covers composed into one). A chosen photo and a
    /// removed picture are never touched — that rule lives in
    /// `MusicPlaylistArtwork.ensureCollage`.
    func ensureCollage(for playlist: SavedPlaylist) async {
        if await MusicPlaylistArtwork.ensureCollage(for: playlist, directory: context.dataDirectory) {
            artworkRevision += 1
        }
    }

    private func backfillCollages() async {
        guard !collageBackfillRunning else { return }
        collageBackfillRunning = true
        defer { collageBackfillRunning = false }
        for playlist in playlists where PlaylistCollage.isCandidate(playlist) {
            let attempt = playlist.playlistId + "#" + PlaylistCollage.fingerprint(
                urls: PlaylistCollage.coverURLs(tracks: playlist.tracks))
            guard collageAttempted.insert(attempt).inserted else { continue }
            await ensureCollage(for: playlist)
        }
    }

    func reloadFavorites() async {
        favorites = await favoritesStore.load()
    }

    /// Reload the published recent list from the history store.
    /// The whole list is read (the store caps at 50) so the total
    /// count is known for the home "See All" row; the published
    /// home list itself stays capped at 20.
    ///
    /// (1.0.87) Only publishes when something actually changed:
    /// the 0.5 s playback tick saves a resume point every 5 s of
    /// progress, and every save used to rewrite all three
    /// `@Published` values here, so the home body recomputed
    /// every 5 s of playback even when nothing moved. The 5 s
    /// save cadence is unchanged — only the pointless
    /// republication is gone.
    ///
    /// (1.0.115) The 1.0.87 guard compared the whole resume
    /// point, whose `position` (and `savedAt`) change on every
    /// 5 s save, so it never actually held during playback and
    /// the home still recomputed every 5 s (Jack 2026-12-11:
    /// shelves refreshing/disappearing around playback). A
    /// point that differs only in position/savedAt while a
    /// track is current now publishes nothing — the card that
    /// reads the point is hidden then anyway
    /// (`resumablePoint` guards on `currentTrack == nil`), and
    /// the save on stop/close reloads with no current track
    /// and publishes the fresh position. A history reorder
    /// (first `.playing`) still publishes through the list
    /// comparison. Aloha adaptation, stated: Yingxia has no
    /// such guard — it observes per property
    /// (`App/MusicView.swift:433` reads `library.resumePoint`
    /// directly), so a position-only save never recomputes its
    /// home; this guard is the cost of Aloha's forwarded
    /// whole-model observation.
    func reloadHistory() async {
        let all = await historyStore.recent(limit: PlaybackHistoryStore.maxEntries)
        let newTotal = all.count
        let newRecent = Array(all.prefix(20))
        let newPoint = await historyStore.resumePoint()
        let listChanged = newTotal != historyTotalCount || newRecent != recentHistory
        let pointChanged = !Self.samePoint(newPoint, resumePoint)
        if !listChanged && !pointChanged {
            // Only the saved position moved. While a track is
            // current the point is not on screen; publishing it
            // would recompute the whole home for nothing.
            if player.currentTrack != nil { return }
            if newPoint == resumePoint { return }
        }
        historyTotalCount = newTotal
        recentHistory = newRecent
        resumePoint = newPoint
    }

    /// Two resume points are the same point when everything but
    /// the saved position and its stamp matches.
    private static func samePoint(_ a: PlaybackResumePoint?, _ b: PlaybackResumePoint?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?):
            return a.tracks == b.tracks
                && a.currentIndex == b.currentIndex
                && a.isShuffling == b.isShuffling
                && a.order == b.order
                && a.source == b.source
                && a.collection == b.collection
        default: return false
        }
    }

    /// The full recent list (for the "view all" page), newest first.
    func loadAllHistory() async -> [PlaybackHistoryEntry] {
        await historyStore.recent(limit: PlaybackHistoryStore.maxEntries)
    }

    /// The resumable point for the continue-playing card:
    /// Yingxia `resumable = store.music.track == nil ?
    /// library.resumePoint : nil` (`App/MusicView.swift:433`,
    /// HEAD 1e1ac37) — the whole saved queue, only while nothing
    /// is playing. Whether the point is a real resume point lives
    /// on the point itself (`PlaybackResumePoint.isResumable`,
    /// `PlaybackHistory.swift:118`): it is just
    /// `currentTrack != nil` — the saved queue has a current
    /// track — with no position gate, exactly as Yingxia decides
    /// it. (1.0.98 G17: the old comment claimed a "past 10 s, not
    /// within the last 10 s" rule — there is none. The position
    /// rules live in `PlaybackHistoryStore.resumePosition(for:)`,
    /// a per-track resume position, not the card's visibility.)
    /// The card still hides while playing and returns when the
    /// mini bar closes (1.0.36 behaviour, kept).
    var resumablePoint: PlaybackResumePoint? {
        guard player.currentTrack == nil else { return nil }
        guard let point = resumePoint, point.isResumable else { return nil }
        return point
    }

    /// Play one recently played track (an ephemeral one-track
    /// playlist, never saved). Resume picks up where the track
    /// last stopped, when the setting is on. A collection entry
    /// has no track — its row is a link to the collection page,
    /// not a play action (Yingxia `MusicCollectionRow`,
    /// `MusicView.swift:820`), so this is a no-op for it.
    func playHistoryEntry(_ entry: PlaybackHistoryEntry) {
        guard let track = entry.track else { return }
        let playlist = SavedPlaylist(
            playlistId: "history",
            title: L.string("history.title"),
            sourceInput: "",
            isComplete: true,
            tracks: [track],
            source: track.source
        )
        player.play(playlist: playlist, at: 0)
    }

    /// Delete one history entry. The history store has no
    /// per-entry delete, so this rebuilds the list from the
    /// remaining entries (clear, then re-record in order — the
    /// positions survive, the played-at stamps are refreshed).
    /// Entries are matched by `id` (collection id, else track
    /// key), and re-recorded by kind: a collection entry goes
    /// back as a collection, a track entry as a track.
    func deleteHistoryEntry(_ entry: PlaybackHistoryEntry) async {
        let id = entry.id
        let remaining = await historyStore.recent(limit: PlaybackHistoryStore.maxEntries)
            .filter { $0.id != id }
        do {
            try await historyStore.clear()
            for item in remaining.reversed() {
                if let collection = item.collection {
                    try await historyStore.record(collection: collection)
                } else if let savedPlaylistID = item.savedPlaylistID {
                    // (1.0.54, Task H) Re-record only while the list
                    // still exists — a deleted list's entry is
                    // pruned here instead of lingering.
                    if playlists.contains(where: { $0.playlistId == savedPlaylistID }) {
                        try await historyStore.record(savedPlaylistID: savedPlaylistID)
                    }
                } else if let track = item.track {
                    try await historyStore.record(track: track, position: item.lastPositionSeconds)
                }
            }
        } catch {
            context.logger.log("Delete history entry failed: \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
        }
        await reloadHistory()
    }

    /// Clear all recent plays.
    func clearHistory() async {
        try? await historyStore.clear()
        await reloadHistory()
    }

    /// Like or unlike a track, then refresh the published list so
    /// the Favorites page and the heart states update.
    func toggleLike(track: PlaylistTrack) async {
        if let updated = try? await favoritesStore.toggle(track: track) {
            favorites = updated.0
            await player.refreshLikedState()
        }
    }

    /// Whether a track is liked (for the row heart / menu label).
    func isLiked(track: PlaylistTrack) async -> Bool {
        await favoritesStore.isLiked(track: track)
    }

    /// Like or unlike a collection, then refresh the published list.
    func toggleLike(collection: MusicCollection) async {
        if let updated = try? await favoritesStore.toggle(collection: collection) {
            favorites = updated.0
        }
    }

    /// Whether a collection is liked.
    func isLiked(collection: MusicCollection) async -> Bool {
        await favoritesStore.isLiked(collection: collection)
    }

    /// Synchronous liked check against the published list (for row
    /// menus — the async store read would need a Task per row).
    func isLikedSync(track: PlaylistTrack) -> Bool {
        if likedTrackKeys == nil {
            likedTrackKeys = Set(favorites.tracks.map {
                FavoritesStore.trackKey($0)
            })
        }
        return likedTrackKeys?.contains(
            FavoritesStore.trackKey(track)) == true
    }

    /// Synchronous liked check for a collection.
    func isLikedSync(collection: MusicCollection) -> Bool {
        favorites.collections.contains { $0.id == collection.id }
    }

    /// Like or unlike an artist, then refresh the published list
    /// (1.0.107, Yingxia #5389: `Favorites.toggle(artist:)`,
    /// `Sources/TVCore/Favorites.swift:482-487`).
    func toggleLike(artist: MusicLikedArtist) async {
        if let updated = try? await favoritesStore.toggle(artist: artist) {
            favorites = updated.0
        }
    }

    /// Synchronous liked check for an artist, however the name is
    /// spelled (Yingxia `Favorites.contains(artist:)`,
    /// `Sources/TVCore/Favorites.swift:476-479`).
    func isLikedSync(artist name: String) -> Bool {
        let id = MusicLikedArtist.key(name)
        return favorites.artists.contains { $0.id == id }
    }

    /// A liked artist's picture, once their page has found one
    /// (Yingxia `Favorites.setArtwork(_:forArtist:)`,
    /// `Sources/TVCore/Favorites.swift:490-496`).
    func setArtistArtwork(_ artwork: URL, forArtist name: String) async {
        if let updated = try? await favoritesStore.setArtwork(artwork, forArtist: name) {
            favorites = updated
        }
    }

    /// "Go to Album" for a sourced track: the album from an ID the
    /// track carries, else the first catalog whose album search
    /// lists it. Sets the navigation destination; a no-op when
    /// there is nothing to look for.
    func openAlbum(for track: PlaylistTrack) async {
        // Album lookup through the QQ/NetEase channel plugin
        // in use, else the host catalog behind the added
        // tvbox official source (Jack 2026-12-14 15:44 HST).
        let sources: [any MusicCollectionSource] = [MusicPlatform.qq, .netease]
            .filter { AlohaChannelPlugin.isAvailable($0) }
            .map { AlohaChannelBrowseSource(platform: $0) }
        guard !sources.isEmpty else { return }
        if let album = await MusicAlbumLookup.find(track, in: sources) {
            albumDestination = album
        }
    }

    /// Play the liked songs as an ephemeral playlist (never saved).
    func playFavorites(from index: Int) {
        guard !favorites.tracks.isEmpty else { return }
        let playlist = SavedPlaylist(
            playlistId: "favorites",
            title: L.string("home.likedSongs"),
            sourceInput: "",
            isComplete: true,
            tracks: favorites.tracks,
            source: favorites.tracks.first?.source
        )
        player.play(playlist: playlist, at: index)
    }

    /// Create a playlist from songs (G5, G12, Yingxia
    /// `MusicPlaylists.create`, `Sources/TVCore/MusicPlaylists.swift:92-100`,
    /// HEAD 1e1ac37): the songs are deduplicated by their identity, a
    /// blank name takes the fallback, and a taken fallback is numbered
    /// ("Untitled Playlist 2", "Untitled Playlist 3", …). A local list
    /// with no upstream, so it never syncs — its id carries the `local-`
    /// prefix, which the sync guards below recognise. Returns the list
    /// created, or nil when saving it failed. The name is asked for by
    /// the root prompt (`MusicPlaylistPrompt`), so this method never
    /// invents one: it only falls back when the prompt leaves it blank.
    /// Replaces the old one-song `createPlaylist(name:)` and the
    /// `saveSourcedPlaylist(title:tracks:)` that made a list at once
    /// without asking; both callers now go through the prompt.
    @discardableResult
    func createPlaylist(name: String, fallback: String, tracks: [PlaylistTrack]) async -> SavedPlaylist? {
        var title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = unusedName(fallback) }
        let unique = dedupTracks(tracks)
        let playlist = SavedPlaylist(
            playlistId: "local-\(UUID().uuidString)",
            title: title,
            sourceInput: "",
            isComplete: true,
            tracks: unique,
            source: unique.first?.source
        )
        do {
            playlists = try await store.add(playlist)
            return playlist
        } catch {
            context.logger.log("Create playlist failed: \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
            return nil
        }
    }

    /// The first free name for a list (Yingxia `MusicPlaylists.unused`,
    /// `Sources/TVCore/MusicPlaylists.swift:76-90`, HEAD 1e1ac37): the
    /// fallback itself when it is free, else the fallback numbered from 2.
    /// Shared with the import save, which names its list the same way
    /// Yingxia's save does (through `create`).
    func unusedName(_ fallback: String) -> String {
        var name = fallback
        var number = 2
        while playlists.contains(where: { $0.displayTitle == name }) {
            name = "\(fallback) \(number)"
            number += 1
        }
        return name
    }

    /// Songs with no duplicates (Yingxia `MusicPlaylists.create`,
    /// `MusicPlaylists.swift:92-100`): the same song added twice
    /// appears once, in the order it first appeared. Shared with
    /// the import save, which deduplicates the same way Yingxia's
    /// save does (through `create`).
    func dedupTracks(_ tracks: [PlaylistTrack]) -> [PlaylistTrack] {
        var seen: Set<String> = []
        return tracks.filter { track in
            let key = "\(track.videoId)#\(track.effectiveSource.rawValue)"
            return seen.insert(key).inserted
        }
    }

    /// Remove one track from a saved playlist (Yingxia
    /// `MusicTrackRow` menu "Remove from Playlist",
    /// App/MusicView.swift:553-556). The playing queue is left
    /// alone, as Yingxia's remove only touches the list.
    func removeTrack(_ track: PlaylistTrack, from playlist: SavedPlaylist) async {
        let updated = SavedPlaylist(
            playlistId: playlist.playlistId,
            title: playlist.title,
            customTitle: playlist.customTitle,
            sourceInput: playlist.sourceInput,
            declaredTotalCount: playlist.declaredTotalCount,
            isComplete: playlist.isComplete,
            tracks: playlist.tracks.filter { !($0.videoId == track.videoId && $0.effectiveSource == track.effectiveSource) },
            savedDate: playlist.savedDate,
            lastSyncAt: playlist.lastSyncAt,
            source: playlist.source
        )
        do {
            playlists = try await store.update(updated)
        } catch {
            context.logger.log("Remove track from playlist failed: \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
        }
    }

    /// Append one track to a saved playlist (the search row's
    /// "Add to playlist"). A track already in the list is a
    /// no-op success. Returns false when the save failed.
    @discardableResult
    func addTrack(_ track: PlaylistTrack, to playlist: SavedPlaylist) async -> Bool {
        guard !playlist.tracks.contains(where: {
            $0.videoId == track.videoId && $0.effectiveSource == track.effectiveSource
        }) else { return true }
        let updated = SavedPlaylist(
            playlistId: playlist.playlistId,
            title: playlist.title,
            customTitle: playlist.customTitle,
            sourceInput: playlist.sourceInput,
            declaredTotalCount: playlist.declaredTotalCount,
            isComplete: playlist.isComplete,
            tracks: playlist.tracks + [track],
            savedDate: playlist.savedDate,
            lastSyncAt: playlist.lastSyncAt,
            source: playlist.source
        )
        do {
            playlists = try await store.update(updated)
            return true
        } catch {
            context.logger.log("Add track to playlist failed: \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
            return false
        }
    }

    func pasteFromClipboard() {
        if let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            urlText = text
        }
    }

    /// Parse the pasted link, fetch the whole playlist and save it.
    /// YouTube lists are read through the YouTube plugin; Spotify
    /// lists through the aloha-spotify plugin's
    /// catalog@1.getPlaylistDetail (Jack 2026-12-14 — no host
    /// Spotify reader; their tracks play by YouTube matching).
    func addPlaylist() async {
        let input = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            errorKey = "playlist.error.invalidInput"
            return
        }
        guard let parsed = PlaylistURLParser.parse(input: input) else {
            errorKey = "playlist.error.invalidInput"
            return
        }
        guard context.network.isConnected else {
            errorKey = "playlist.error.network"
            return
        }
        isAdding = true
        errorKey = nil
        defer { isAdding = false }
        do {
            // PlaylistURLParser only ever yields .youtube or .spotify
            // (it parses YouTube / Spotify links only), so this branch
            // is exhaustive by construction.
            let playlist: SavedPlaylist
            if parsed.source == .spotify {
                guard AlohaChannelPlugin.isAvailable("spotify") else {
                    errorKey = "source.error.noChannels"
                    return
                }
                playlist = try await AlohaChannelPlugin.fetchSpotifyPlaylist(playlistId: parsed.id, sourceInput: input)
            } else {
                playlist = try await AlohaYouTubePlugin.fetchPlaylist(playlistId: parsed.id, sourceInput: input)
            }
            playlists = try await store.add(playlist)
            // The collage cover (1.0.112), made in the background
            // so the import is done when the list is saved; the
            // row redraws when the cover lands. Re-importing a
            // list with a chosen photo keeps the photo.
            Task { await ensureCollage(for: playlist) }
            urlText = ""
            context.logger.log(
                "Added playlist \(playlist.playlistId): \(playlist.tracks.count) tracks",
                level: .info, tag: "AlohaPlugin")
        } catch let error as PlaylistError {
            errorKey = error.localizationKey
            context.logger.log("Add playlist failed: \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
        } catch {
            errorKey = "playlist.error.network"
            context.logger.log("Add playlist failed: \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
        }
    }

    /// Re-fetch a saved playlist (its track list may have changed).
    /// Manual refresh always forces it and shows errors.
    func refresh(_ playlist: SavedPlaylist) async {
        await syncPlaylist(playlist, manual: true)
    }

    /// Background auto-sync: re-fetch a playlist when its last sync
    /// is older than the interval from settings (nil = manual only).
    /// Sourced playlists (QQ / NetEase / Kuwo / Migu) never sync:
    /// there is no upstream list to re-fetch. Silent on failure.
    func autoSyncIfNeeded(_ playlist: SavedPlaylist) async {
        // Local playlists (created with "New Playlist") have no
        // upstream list to re-fetch.
        guard !playlist.playlistId.hasPrefix("local-") else { return }
        guard playlist.effectiveSource == .youtube || playlist.effectiveSource == .spotify else { return }
        guard let interval = settingsStore.autoSyncInterval else { return }
        guard playlist.shouldAutoSync(interval: interval) else { return }
        await syncPlaylist(playlist, manual: false)
    }

    /// Auto-sync every saved playlist that is due (home appears).
    /// Sequential — one re-fetch at a time, no hammering upstream.
    func autoSyncAllIfNeeded() async {
        for playlist in playlists {
            await autoSyncIfNeeded(playlist)
        }
    }

    /// Re-fetch a playlist and merge it into the saved list
    /// (upstream order; new tracks appear, removed tracks drop).
    /// The playing queue follows the fresh list without interrupting
    /// the current track (see `PlayerViewModel.syncQueue`).
    /// Manual refresh shows errors as before; an automatic sync
    /// fails silently — it keeps the old list and only logs.
    private func syncPlaylist(_ playlist: SavedPlaylist, manual: Bool) async {
        // Local playlists (created with "New Playlist") have no
        // upstream list to re-fetch.
        guard !playlist.playlistId.hasPrefix("local-") else { return }
        // Sourced playlists have no upstream list to re-fetch.
        guard playlist.effectiveSource == .youtube || playlist.effectiveSource == .spotify else { return }
        guard context.network.isConnected else {
            if manual { errorKey = "playlist.error.network" }
            return
        }
        refreshingPlaylistId = playlist.playlistId
        defer { refreshingPlaylistId = nil }
        do {
            // The guard above already returns unless the source is
            // .youtube or .spotify, so this branch is exhaustive by
            // construction.
            let fresh: SavedPlaylist
            if playlist.effectiveSource == .spotify {
                guard AlohaChannelPlugin.isAvailable("spotify") else {
                    if manual { errorKey = "source.error.noChannels" }
                    return
                }
                fresh = try await AlohaChannelPlugin.fetchSpotifyPlaylist(playlistId: playlist.playlistId, sourceInput: playlist.sourceInput)
            } else {
                fresh = try await AlohaYouTubePlugin.fetchPlaylist(playlistId: playlist.playlistId, sourceInput: playlist.sourceInput)
            }
            let merged = playlist.merged(with: fresh)
            playlists = try await store.update(merged)
            player.syncQueue(playlistId: playlist.playlistId, tracks: merged.tracks)
            // First songs changed upstream: the collage is
            // re-made from the new ones (a chosen photo is not).
            Task { await ensureCollage(for: merged) }
        } catch let error as PlaylistError {
            if manual {
                errorKey = error.localizationKey
            } else {
                context.logger.log("Auto-sync failed for \(playlist.playlistId): \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
            }
        } catch {
            if manual {
                errorKey = "playlist.error.network"
            } else {
                context.logger.log("Auto-sync failed for \(playlist.playlistId): \(error.localizedDescription)", level: .warn, tag: "AlohaPlugin")
            }
        }
    }

    /// Delete one playlist (the shelf card's context menu).
    func delete(_ playlist: SavedPlaylist) {
        // Yingxia `MusicPlaylists.delete` (`MusicPlaylists.swift:142-145`, HEAD 1e1ac37): deleting
        // a playlist also removes its own photo (G1). `removeAll`, not `remove`: the
        // removed-picture memory goes too, so importing the list again gets its collage.
        MusicPlaylistArtwork.removeAll(id: playlist.playlistId, directory: context.dataDirectory)
        Task {
            playlists = try await store.remove(playlistId: playlist.playlistId)
        }
    }

    /// Rename a saved playlist (the shelf / list context menu).
    /// A blank name is ignored; the rename survives refreshes
    /// because it is stored as `customTitle`, not by rewriting
    /// the upstream title.
    func rename(_ playlist: SavedPlaylist, to newTitle: String) {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != playlist.displayTitle else { return }
        Task {
            playlists = (try? await store.rename(playlistId: playlist.playlistId, newTitle: title)) ?? playlists
        }
    }

    /// The prompt state (G5, Yingxia `MusicPlaylistPromptHost`,
    /// `MusicPlaylistViews.swift:90-142`): the name prompt is kept
    /// in the view model so it can be asked from any page — the
    /// "Add to Playlist" menu, the sheet, the My Playlists button
    /// — and shown once, at the root of the window.
    @Published var playlistPrompt: MusicPlaylistPrompt?
}

// MARK: - Module root view
//
// Owns the view model (and therefore the PlayerViewModel) for the
// whole module. The mini player is NOT pinned here any more
// (1.0.12): the host renders its floating mini bar above the tab
// bar for the registered Now Playing provider (see
// AlohaModule's GnoixNowPlayingProviding conformance), so
// there is a single mini player on every tab — the 1.0.2 bug (bar
// inside the NavigationStack, vanishing on push) and the 1.0.9
// bug (bar vanishing on tab switch) are both gone by
// construction, because the bar no longer lives in any tab's
// view hierarchy. The full-screen covers live on the host
// presenter for the same reason.
/// Pair of size classes for the unfold watcher in
/// `AlohaRootView` (1.0.16).
private struct DuoSizeClasses: Equatable {
    var horizontal: UserInterfaceSizeClass?
    var vertical: UserInterfaceSizeClass?
}

struct AlohaRootView: View {
    /// The module-shared view model (1.0.10): this view only
    /// observes it, it never creates one — the host rebuilds
    /// this root view when tabs change, and a view model owned
    /// here died with the old root view, taking the mini player
    /// and the playback with it.
    @ObservedObject var viewModel: AlohaViewModel
    var homePath: Binding<NavigationPath>? = nil
    /// Pushed inside another stack (音乐 folded into 更多）:
    /// no stack of its own (see AlohaHomeView.embedded).
    var embedded = false
    /// The tab stack this root rides (owner gate above).
    var browseStackID = "plugin"
    @StateObject private var language = LanguageRefresh()
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    @ObservedObject private var coverFlowCenter = AlohaCoverFlowCenter.shared
    @ObservedObject private var coverFlowChrome = AlohaCoverFlowChrome.shared
    @ObservedObject private var navPathStore = AlohaPluginNavPathStore.shared
    @State private var showCloudLogin = false
    @StateObject private var cloudLoginSession = AlohaPlatformLoginSession()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #if DEBUG
    /// `-qaMusicOwnPage` (Yingxia `App/MusicOwnQA.swift`, `App/MusicView.swift:49,148-155`,
    /// HEAD 1e1ac37): opens a server's or the local library's page.
    @State private var qaOwnPage = false
    #endif

    private var duoSizeClasses: DuoSizeClasses {
        DuoSizeClasses(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
    }

    private func handleDuoSizeClasses(_ now: DuoSizeClasses) {
        let horizontalRegular: Bool = now.horizontal == .regular
        let verticalRegular: Bool = now.vertical == .regular
        guard horizontalRegular, verticalRegular else { return }
        DuoOrientationRefresh.refresh()
    }

    private var rootContent: some View {
        // The language identity lives on the home view only
        // (1.0.10): on the root view it destroyed the whole root
        // (and, before the shared view model, the player) on
        // every language change. Now only the home content
        // re-renders.
        // (1.0.87) Verified by grep: nothing in this repo posts
        // `.languageDidChange` — the host's `LanguageManager`
        // owns it (`Localization.swift:12-13`), so how often it
        // fires is unverifiable here and the mechanism is left
        // untouched; its frequency stays a host-side open
        // question, not a fix in this version.
        Group {
            #if ALOHA_APP
            AlohaHomeView(viewModel: viewModel, externalPath: homePath, embedded: embedded,
                          browseStackID: browseStackID)
            #else
            AlohaHomeView(viewModel: viewModel, browseStackID: browseStackID)
            #endif
        }
            .festivalCelebration()
            .id(language.tick)
            #if !ALOHA_APP
            // Plugin root, exactly Coda's window root
            // (IOSMainWindow.swift:1008-1042): Cover Flow
            // overlay, then the ONE LandscapeChromeBar
            // above it. Pages keep only its clearance
            // (chromeAtRoot below; IOSMainWindow.swift:
            // 1104,1355) — a page-drawn bar under this
            // one was the doubled bar (Jack 2026-12-14).
            .environment(\.alohaLandscapeChromeAtRoot, miniBarStyle == .coda)
            // Gated on the showing shortcut, as the app
            // root is: a stale publisher from the page
            // just left （音乐库 row over 探索/云盘登录）
            // never covers the showing section (Coda
            // derives the row from tab+path,
            // IOSMainWindow.swift:1008-1026).
            .overlay { AlohaCoverFlowRootOverlay(expected: coverFlowChrome.current, gated: true, settings: viewModel.settingsStore.settings) }
            // Coda conditions (GlassTabBar.swift:715-761):
            // gear hidden while settings shows
            // (showsSettingsButton: !isShowingSettings,
            // MainWindow.swift:189-191).
            .overlay(alignment: .topTrailing) {
                AlohaWideTopChrome(expected: coverFlowChrome.current)
            }
            .overlay {
                if orientation.isLandscape, miniBarStyle == .coda {
                    // Coda IOSMainWindow.swift:1028-1042
                    // ZStack form (see app root): ignores
                    // on the stack, never on the bar.
                    ZStack {
                        Color.clear.allowsHitTesting(false)
                        AlohaLandscapeChromeBar(
                        player: viewModel.player, viewModel: viewModel,
                        accent: viewModel.settingsStore.settings.themeAccent,
                        // Coda bar current
                        // (IOSMainWindow.swift:1034):
                        // the shortcut matching what is
                        // shown, ordinary pages included —
                        // not only a Cover Flow row's mark.
                        current: coverFlowChrome.current ?? coverFlowCenter.top?.current,
                        onSelect: { AlohaCoverFlowChrome.shared.request($0) },
                        currentTab: coverFlowChrome.currentTab,
                        onSelectTab: { AlohaCoverFlowChrome.shared.requestTab($0) })
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    // Bottom edge only (Jack 2026-12-25):
                    // ignoring every edge pushed the bar
                    // under the Gnoix host navigation rail
                    // on the leading side after rotation;
                    // the horizontal safe area is the
                    // host rail's own inset, whichever
                    // side it is on. The bottom ignore
                    // keeps the IPA/Coda position, 12pt
                    // above the screen edge.
                    .ignoresSafeArea(edges: .bottom)
                }
            }
            // 云盘 login gate (IOSMainWindow.swift:
            // 1299-1301): the sheet, no page switch.
            .onChange(of: coverFlowChrome.loginToken) { _, _ in showCloudLogin = true }
            .sheet(isPresented: $showCloudLogin, onDismiss: { cloudLoginSession.end() }) {
                AlohaLoginSheet(settingsStore: viewModel.settingsStore,
                                initialSource: AlohaPluginManager.shared.enabledSources.first?.source.id ?? "",
                                addsAccount: false, session: cloudLoginSession)
            }
            .onChange(of: cloudLoginSession.isFinished) { if $0 { showCloudLogin = false } }
            #endif
            // The colour theme (1.0.31, Yingxia ColorThemes):
            // the accent tints the home's controls and the mini
            // player (Classic included, 1.0.125 — Jack
            // 2026-12-11, overriding Yingxia's Classic system
            // accent). The canvas is NOT painted here any more
            // (1.0.35): a background behind the NavigationStack
            // is hidden by the stack's opaque background, so the
            // home showed no theme at all — each page paints its
            // own canvas inside the stack (`ThemeBackdrop`, as
            // Yingxia's `screenBackdrop`). The Now Playing skins
            // keep their own fixed looks and are not tinted.
            // Custom's colours are the same in light and dark, so
            // its appearance is forced: without this a dark
            // Custom canvas on a light-system phone kept black
            // navigation titles on the dark ground — the comment
            // claiming this since 1.0.42 had no modifier behind
            // it on the plugin root (Jack 2026-12-19, MV page).
            // The app root already resolves the same scheme
            // (`AlohaApp`), so only the plugin root applies it
            // here; an inner duplicate on a pushed page is what
            // made Settings visibly re-evaluate (SettingsView
            // appearance page note).
            // Plugin root geometry refresh, as the IPA
            // root has (App/AlohaApp.swift onGeometryChange):
            // rotation/fold inside the Gnoix host must
            // re-read landscape/wide state, or the chrome
            // bar keeps the previous form's cell widths
            // (Jack 2026-12-25 plugin landscape scramble).
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                orientation.refresh()
            }
            .tint(viewModel.settingsStore.settings.themeAccent)
            #if !ALOHA_APP
            .alohaResolvedColorScheme(settingsStore: viewModel.settingsStore)
            #endif
    }

    var body: some View {
        rootContent
            // (1.0.99) The playlist name prompt (G5, Yingxia
            // `MusicPlaylistPromptHost`, `MusicPlaylistViews.swift:90-142`):
            // asked once here, at the root of the window, whenever a
            // page sets `viewModel.playlistPrompt` — the menu, the
            // sheet, the My Playlists button.
            .musicPlaylistPrompts(viewModel: viewModel)
            // Play MV with no MV found says so here, at the
            // root (Yingxia `store.error`, App/RootView.swift:
            // 231-233), whichever page's row menu asked.
            .modifier(MusicVideoNotFoundAlert(player: viewModel.player))
            #if DEBUG
            // (1.0.100) The own-libraries QA page (Area 5 G11,
            // Yingxia `App/MusicOwnQA.swift`, `App/MusicView.swift:148-155`,
            // HEAD 1e1ac37): `-qaMusicOwnPage` opens a server's or
            // the local library's page; `setUp()` adds the QA
            // server/folder at launch. DEBUG only.
            .navigationDestination(isPresented: $qaOwnPage) {
                MusicOwnQA.destination(viewModel: viewModel)
            }
            .task {
                await MusicOwnQA.setUp()
                if MusicOwnQA.page != nil { qaOwnPage = true }
            }
            #endif
            .sheet(item: $viewModel.downloadSourceTrack) { track in
                AlohaDownloadSourcePicker(track: track, viewModel: viewModel)
            }
            .sheet(item: $viewModel.addToPlaylistTrack) { track in
                // 沉浸 long-press 收藏… opens Coda's
                // AddToPlaylistSheet (TrackList.swift:558-561,
                // 1084-1112), not the Yingxia sheet below;
                // 默认 keeps Yingxia's (Jack 2026-12-22).
                if miniBarStyle == .coda {
                    AlohaCodaAddToPlaylistSheet(
                        track: track, viewModel: viewModel,
                        accent: viewModel.settingsStore.settings.themeAccent)
                } else {
                    AddToPlaylistSheet(track: track, viewModel: viewModel)
                }
            }
            // In-tab strip is back (1.0.20): 1.0.19 removed it
            // and relied on the host's floating bar — but on
            // Jack's device the host bar never appeared at all
            // (2026-12-08 00:13 HST), so there was no mini
            // player and no way into Now Playing. The strip
            // observes the player itself and appears the moment
            // a track starts, exactly as in 1.0.15–1.0.18. The
            // host bar is deliberately off (the module's track
            // subject stays false), so there is no second bar.
            // The strip tap opens the player through the
            // host-root presenter (`NowPlayingPresenter`), so
            // the covers still get the host window — the 1.0.19
            // container fix is kept, only the entry point
            // changed.
            // (1.0.54) The root `.safeAreaInset` is gone: it never reached the pages'
            // safe area on device (1.0.53's last rows still slid under the bar), so
            // each page now carries its own strip inset (`alohaPlayerInset`, below).
            .onChange(of: duoSizeClasses) { now in
                // Yingxia RootView #3094 (1.0.16): unfolding Duo
                // moves the app to the inner display; UIKit can
                // keep the outer screen's orientation there until
                // a relaunch, so the inner screen stays locked
                // in landscape. Ask it to re-evaluate when the
                // size classes become regular/regular. 1.0.19:
                // Yingxia's real refresh — invalidate the whole
                // controller chain from the scene's key window
                // root (see LiveScene.swift) — not
                // `attemptRotationToDeviceOrientation()`, which
                // never fixed the lock. This lives here, on the
                // home screen where the unfold happens — 1.0.15
                // put the nudge inside the player, so it never
                // fired at unfold time.
                handleDuoSizeClasses(now)
            }
            .onAppear {
                Task { await viewModel.autoSyncAllIfNeeded() }
            }
    }
}


// MARK: - Home stack routes
//
// Every push from the home page and its More surfaces is a
// value in the stack path, never an anonymous
// `NavigationLink { destination }`: Coda registers all
// destinations by value on the stack (Navigation.swift:
// 195-203, cases carry ids not objects :148-174) and holds
// the paths at the window root (IOSMainWindow.swift:
// 844-846), so rotation, a Duo fold and a background return
// restore the pushed page instead of dropping back to the
// home/More root (Jack 2026-12-14). Anonymous pushes are
// not in any path and were lost on every stack rebuild.
enum AlohaHomeRoute: Hashable {
    case more
    case importPlaylist
    case musicSettings
    case settings(SettingsRoute)
    case likedSongs
    case likedCollections
    case likedArtists
    case cache
    case myPlaylists
    case podcasts
    /// The MV page, from its library tile (Yingxia
    /// `MusicLibraryItem.Kind.videos` →
    /// `MusicVideosView`, App/MusicLibraryGroup.swift:68).
    case musicVideos
    case ownServers
    /// One server's page, from its own library tile
    /// (Yingxia 1.8.58 `MusicLibraryItem.Kind.server`,
    /// App/MusicLibraryGroup.swift:15,55,62).
    case ownServer(String)
    case ownLocal
    case historyAll
    case playlist(SavedPlaylist)
    case collection(MusicCollection)
    case browseGrid(MusicBrowseSection)
}

extension View {
    /// The one registration for `AlohaHomeRoute`, mounted
    /// once per stack root (Coda `DestinationsModifier`,
    /// Navigation.swift:195-203). Pages that can also be
    /// pushed from another stack (My Playlists, History
    /// All) mount it on themselves too, so their own value
    /// links resolve in any stack; the registration nearest
    /// the link wins.
    func alohaHomeDestinations(viewModel: AlohaViewModel,
                               path: Binding<NavigationPath>? = nil) -> some View {
        navigationDestination(for: AlohaHomeRoute.self) { route in
            AlohaHomeRouteDestination(route: route, viewModel: viewModel, path: path)
        }
    }
}

private struct AlohaHomeRouteDestination: View {
    let route: AlohaHomeRoute
    @ObservedObject var viewModel: AlohaViewModel
    var path: Binding<NavigationPath>? = nil

    @ViewBuilder
    var body: some View {
        #if ALOHA_APP
        destination
        #else
        destination.modifier(AlohaPluginGearModifier(shows: !isSettingsRoute))
        #endif
    }

    private var isSettingsRoute: Bool {
        switch route {
        case .musicSettings, .settings: return true
        default: return false
        }
    }

    @ViewBuilder
    private var destination: some View {
        switch route {
        case .more:
            #if ALOHA_APP
            EmptyView()
            #else
            AlohaPluginNavigationPage(viewModel: viewModel)
            #endif
        case .importPlaylist:
            MusicPlaylistImportView(viewModel: viewModel)
        case .musicSettings:
            settingsPage(route: nil)
        case .settings(let route):
            settingsPage(route: route)
        case .likedSongs:
            LikedSongsView(viewModel: viewModel)
        case .likedCollections:
            LikedCollectionsView(viewModel: viewModel)
        case .likedArtists:
            MusicLikedArtistsView(viewModel: viewModel)
        case .cache:
            AlohaDownloadsEntryView(viewModel: viewModel)
        case .myPlaylists:
            MyPlaylistsView(viewModel: viewModel, path: path)
        case .podcasts:
            AlohaPodcastsView(viewModel: viewModel)
        case .musicVideos:
            AlohaMusicVideosView(viewModel: viewModel)
        case .ownServers:
            // One server opens its page directly (the old
            // MusicOwnLinks row destination); several open
            // the list, each row keeping that destination.
            if MusicOwnModel.shared.servers.count == 1,
               let server = MusicOwnModel.shared.servers.first {
                MusicServerView(serverID: server.id, viewModel: viewModel)
            } else {
                AlohaOwnServersView(viewModel: viewModel)
            }
        case .ownServer(let serverID):
            MusicServerView(serverID: serverID, viewModel: viewModel)
        case .ownLocal:
            MusicLocalView(viewModel: viewModel)
        case .historyAll:
            HistoryAllView(viewModel: viewModel)
        case .playlist(let playlist):
            TrackListView(playlist: playlist, viewModel: viewModel)
        case .collection(let collection):
            MusicCollectionView(collection: collection, viewModel: viewModel)
        case .browseGrid(let section):
            MusicCollectionsPage(section: section, viewModel: viewModel)
        }
    }

    private func settingsPage(route: SettingsRoute?) -> some View {
        SettingsView(
            settingsStore: viewModel.settingsStore,
            subscription: viewModel.subscription,
            lxSources: viewModel.lxSources,
            extSources: viewModel.extSources,
            healthStore: viewModel.healthStore,
            player: viewModel.player,
            ownModel: MusicOwnModel.shared,
            dataDirectory: viewModel.context.dataDirectory,
            viewModel: viewModel,
            startsAtMusicSettings: route == nil && AlohaPluginNavPathStore.shared.settingsStartsAtMusic,
            startsAtRoute: route
        )
    }
}

/// The servers list behind the library group's 服务器
/// tile when more than one server is set up: one row per
/// server, each opening its page — the rows `MusicOwnLinks`
/// used to put on the home page (MusicOwnViews.swift).
private struct AlohaOwnServersView: View {
    let viewModel: AlohaViewModel

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(MusicOwnModel.shared.servers) { server in
                    NavigationLink {
                        MusicServerView(serverID: server.id, viewModel: viewModel)
                    } label: {
                        MusicOwnLinkLabel(symbol: "k-server-teal", tint: MusicOwnTint.server,
                                          title: server.displayName, detail: server.summary)
                    }
                    .buttonStyle(KubaiRowButtonStyle())
                    .accessibilityIdentifier("music.server.\(server.id)")
                    .padding(.bottom, 20)
                }
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .alohaPlayerInset(player: viewModel.player)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if !ALOHA_APP
// MARK: - Plugin auxiliary navigation (Jack 2026-12-14)
//
// The plugin cannot modify the Gnoix host, so a TabView
// main navigation bar inside the plugin never shows
// (dev193). Navigation therefore lives in the music
// page's auxiliary navigation bar (辅导航栏): its 更多
// toolbar button pushes this page, and every section —
// 项目设置 included — pushes from here inside the music
// page's own NavigationStack. No host surface is touched.
// The standalone app keeps its TabView unchanged.
private struct AlohaPluginNavigationPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var downloadsStore: DownloadsStore
    @AppStorage("aloha.moreLayout") private var layout = "tiles"
    @AppStorage("aloha.tabOrder") private var tabOrderRaw = ""
    @AppStorage(IconStyle.key) private var iconStyle = IconStyle.kubai
    @AppStorage(TabIconChoices.key) private var storedIcons = ""
    @State private var festivals = AlohaFestivals.shared
    @State private var historyCount: Int?
    @State private var showsTabBarEditor = false

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
    }

    /// Every section except 音乐 itself (the page this is
    /// pushed from) and More (this page), in the user's
    /// tab order. The plugin has no tab bar to fold
    /// sections into, so all of them list here; the app
    /// More page shows only its overflow (AppMorePage).
    private var sections: [AlohaMainTab] {
        // The Holidays tab in the plugin's More list, where
        // Holiday Page puts it (Yingxia `placing`,
        // App/Festivals.swift:143-158): the plugin has no
        // tab bar of its own, so First Tab and In More both
        // lead this list and Last Tab ends it.
        var sections = AlohaMainTab.storedOrder.filter { $0 != .home && $0 != .more }
        switch festivals.tab {
        case .first, .more: sections.insert(.festival, at: 0)
        case .last: sections.append(.festival)
        case .off, nil: break
        }
        return sections
    }

    /// Same counts as the app More page (App/AlohaApp.swift
    /// AppMorePage.count): history / favorites / cache /
    /// playlists; the Coda sections and settings carry
    /// none. No settings version here: in the plugin
    /// `Bundle.main` is the Gnoix host, not Aloha.
    private func count(_ tab: AlohaMainTab) -> Int? {
        switch tab {
        case .history: historyCount
        case .favorites: viewModel.favorites.tracks.count
            + viewModel.favorites.collections.count
            + viewModel.favorites.artists.count
        case .cache: downloadsStore.tracks.count
        case .playlists: viewModel.playlists.count
        default: nil
        }
    }

    var body: some View {
        ScrollView {
            // Tiles or list, the app More page's two forms
            // (AppMorePage body; Yingxia MoreView.swift:
            // 199-218): pairs per row, an odd last tile
            // spans the row; list rows 52pt, 14pt radius,
            // primary 6% fill (MoreRow :248-289).
            // Yingxia MoreLayout three tile sizes + list
            // (App/MoreView.swift:311-331,408-431), same
            // forms as the app More page.
            Group {
                switch layout {
                case "list":
                    LazyVStack(spacing: 12) {
                        ForEach(sections) { tab in
                            NavigationLink(value: tab) { row(tab) }
                                .buttonStyle(KubaiRowButtonStyle())
                        }
                    }
                    .padding(.horizontal, 2)
                case "medium":
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(sections) { tab in
                            NavigationLink(value: tab) { smallerTile(tab, small: false) }
                                .buttonStyle(KubaiRowButtonStyle())
                        }
                    }
                case "small":
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12, alignment: .top)], spacing: 18) {
                        ForEach(sections) { tab in
                            NavigationLink(value: tab) { smallerTile(tab, small: true) }
                                .buttonStyle(KubaiRowButtonStyle())
                        }
                    }
                    .padding(.top, 4)
                default:
                    VStack(spacing: 12) {
                        ForEach(Array(stride(from: 0, to: sections.count, by: 2)), id: \.self) { start in
                            let pair = sections[start..<min(start + 2, sections.count)]
                            HStack(spacing: 12) {
                                ForEach(pair) { tab in
                                    NavigationLink(value: tab) { tile(tab) }
                                        .buttonStyle(KubaiRowButtonStyle())
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .id(layout).transition(.opacity)
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .alohaPlayerInset(player: viewModel.player)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(L.string("more.layout"), selection: $layout.animation(.smooth(duration: 0.35))) {
                        Label(L.string("more.layout.tiles"), systemImage: "square.grid.2x2").tag("tiles")
                        Label(L.string("more.layout.medium"), systemImage: "rectangle.grid.1x2").tag("medium")
                        Label(L.string("more.layout.small"), systemImage: "square.grid.3x3").tag("small")
                        Label(L.string("more.layout.list"), systemImage: "list.bullet").tag("list")
                    }
                    .pickerStyle(.inline)
                    // Yingxia More menu (Jack 2026-12-20
                    // screenshot): divider, then Edit Tab
                    // Bar; plugin opens the plain reorder
                    // form of the same editor.
                    Divider()
                    Button { showsTabBarEditor = true } label: {
                        Label {
                            Text(L.string("settings.appearance.editTabBar"))
                        } icon: {
                            Image(systemName: "arrow.up.arrow.down")
                                .foregroundStyle(viewModel.settingsStore.settings.themeAccent)
                        }
                    }
                } label: {
                    Label(L.string("more.layout"),
                          systemImage: layout == "medium" ? "rectangle.grid.1x2"
                              : layout == "small" ? "square.grid.3x3"
                              : layout == "list" ? "list.bullet" : "square.grid.2x2")
                }
                .accessibilityIdentifier("more.layout")
            }
        }
        .navigationDestination(isPresented: $showsTabBarEditor) {
            AlohaTabBarEditorPage(settingsStore: viewModel.settingsStore)
        }
        .task { historyCount = await viewModel.loadAllHistory().count }
        .onAppear {
            Task { historyCount = await viewModel.loadAllHistory().count }
            // Back on the More list: no shortcut page is
            // showing (Coda coverFlowShortcut on a page
            // with no trailing destination marks its tab,
            // IOSMainWindow.swift:1186-1191 — More has
            // none).
            AlohaCoverFlowChrome.shared.setCurrent(nil)
            AlohaCoverFlowChrome.shared.setCurrentTab(.more)
        }
        // Section destinations register at the stack root
        // (stackContent), not here: a registration inside
        // this pushed page does not resolve a path set
        // wholesale from the chrome bar, and a stale one
        // left cards landing on the previous section
        // (Jack 2026-12-16, plugin aux bar + More cards).
    }

    /// Yingxia `MoreRow` (App/MoreView.swift:248-289) as
    /// the app More page draws it: glyph 30, name, count,
    /// chevron. Title stays primary, count secondary —
    /// theme colour only on the glyph tile.
    private func row(_ tab: AlohaMainTab) -> some View {
        HStack(spacing: 12) {
            glyph(tab, size: 30, symbolSize: 26)
            Text(tab.title).font(.body.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            if tab == .festival, AlohaFestivals.shared.isNew {
                Image(systemName: "gift.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(viewModel.settingsStore.settings.themePalette.onAccent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(viewModel.settingsStore.settings.themeAccent, in: Capsule())
                    .accessibilityLabel(L.string("New"))
            } else if let count = count(tab) {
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

    /// Yingxia `MoreTile` (App/MoreView.swift:337-385) as
    /// the app More page draws it: glyph 42 and count on
    /// top, name below, washed in the section's theme
    /// colour; count and name stay primary.
    private func tile(_ tab: AlohaMainTab) -> some View {
        let tint = tab.glyphTint(viewModel.settingsStore.settings)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                glyph(tab, size: 42, symbolSize: 38, alignment: .topLeading)
                Spacer(minLength: 0)
                if tab == .festival, AlohaFestivals.shared.isNew {
                    Image(systemName: "gift.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(tint, in: Capsule())
                        .accessibilityLabel(L.string("New"))
                } else if let count = count(tab) {
                    Text(count, format: .number)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit().lineLimit(1)
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
            Text(tab.title)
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

    /// Yingxia `MoreSmallerTile` (App/MoreView.swift:
    /// 581-647), plugin form of the app More page's.
    @ViewBuilder
    private func smallerTile(_ tab: AlohaMainTab, small: Bool) -> some View {
        let tint = tab.glyphTint(viewModel.settingsStore.settings)
        let detail = count(tab).flatMap { $0 > 0 ? $0.formatted() : nil }
        if small {
            VStack(spacing: 7) {
                glyph(tab, size: 34, symbolSize: 30)
                    .frame(width: 62, height: 62)
                    .background {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.03)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .contentPanel(cornerRadius: 18)
                    .overlay(alignment: .topTrailing) {
                        if tab == .festival, AlohaFestivals.shared.isNew {
                            Circle().fill(.red).frame(width: 11, height: 11).offset(x: 3, y: -3)
                        }
                    }
                Text(tab.title).font(.caption.weight(.medium)).foregroundStyle(.primary)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
        } else {
            HStack(spacing: 9) {
                glyph(tab, size: 30, symbolSize: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        .lineLimit(detail == nil ? 2 : 1).minimumScaleFactor(0.85)
                    if let detail {
                        Text(detail).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if tab == .festival, AlohaFestivals.shared.isNew {
                    Circle().fill(.red).frame(width: 11, height: 11)
                }
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.03)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .contentPanel(cornerRadius: 18)
            .contentShape(.rect(cornerRadius: 18))
        }
    }

    /// Kubai artwork or system symbol, per Icon Style
    /// (app MoreRowGlyph/MoreTile: kubai GlyphTile at the
    /// full size, system SectionGlyph inside it).
    @ViewBuilder
    private func glyph(_ tab: AlohaMainTab, size: CGFloat, symbolSize: CGFloat,
                       alignment: Alignment = .center) -> some View {
        let tint = tab.glyphTint(viewModel.settingsStore.settings)
        // The glyph picked in Edit Tab Bar > Icons
        // (Yingxia MoreView.swift:352-355,444-447, #5525),
        // as the app More page draws it.
        if iconStyle == .kubai {
            GlyphTile(symbol: tab.tileGlyph(in: TabIconChoices(stored: storedIcons)), tint: tint, size: size)
        } else {
            SectionGlyph(icon: tab.symbol(in: TabIconChoices(stored: storedIcons)), tint: tint, size: symbolSize)
                .frame(width: size, height: size, alignment: alignment)
        }
    }

}

/// One section page in the plugin stack, registered at
/// the stack root (see stackContent). Same pages the app
/// More stack pushes (App/AlohaApp.swift moreDestination).
private struct AlohaPluginSectionDestination: View {
    let tab: AlohaMainTab
    @ObservedObject var viewModel: AlohaViewModel

    private var shortcut: AlohaCoverFlowShortcut? {
        switch tab {
        case .recommend: .recommend
        case .explore: .explore
        case .library: .library
        case .history: .recents
        case .cache: .downloaded
        case .favorites: .collections
        default: nil
        }
    }

    var body: some View {
        Group {
        switch tab {
        case .home, .more: EmptyView()
        case .playlists: MyPlaylistsView(viewModel: viewModel, path: Binding(
                get: { AlohaPluginNavPathStore.shared.path },
                set: { AlohaPluginNavPathStore.shared.path = $0 }))
        case .search: AlohaPluginSearchPage(viewModel: viewModel)
        case .history: HistoryAllView(viewModel: viewModel)
        case .favorites: AlohaCollectionsRootView(viewModel: viewModel)
        case .cache:
            AlohaDownloadsEntryView(viewModel: viewModel)
        case .recommend: AlohaRecommendView(viewModel: viewModel)
        case .explore: AlohaExploreView(viewModel: viewModel)
        case .report: AlohaListeningReportView(viewModel: viewModel)
        case .library: AlohaLibraryView(viewModel: viewModel)
        case .festival: FestivalPageView(viewModel: viewModel)
        case .settings: SettingsView(
            settingsStore: viewModel.settingsStore,
            subscription: viewModel.subscription,
            lxSources: viewModel.lxSources,
            extSources: viewModel.extSources,
            healthStore: viewModel.healthStore,
            player: viewModel.player,
            ownModel: MusicOwnModel.shared,
            dataDirectory: viewModel.context.dataDirectory,
            viewModel: viewModel,
            startsAtMusicSettings: false, embedded: true,
            navPath: Binding(get: { AlohaPluginNavPathStore.shared.path },
                             set: { AlohaPluginNavPathStore.shared.path = $0 }))
        }
        }
        .modifier(AlohaPluginGearModifier(shows: tab != .settings))
        .onAppear {
            AlohaCoverFlowChrome.shared.setCurrent(shortcut)
            AlohaCoverFlowChrome.shared.setCurrentTab(tab)
        }
    }
}

/// Global Search page (same as the app's AppSearchPage).
private struct AlohaPluginSearchPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    var body: some View {
        // 沉浸 Coda 探索 search, 经典 Yingxia global search
        // (Jack 2026-12-17, AlohaGlobalSearchPage).
        AlohaGlobalSearchPage(viewModel: viewModel)
    }
}
#endif

// MARK: - Home view


/// Shared plugin navigation path (see AlohaHomeView).
@MainActor
final class AlohaPluginNavPathStore: ObservableObject {
    static let shared = AlohaPluginNavPathStore()
    @Published var path = NavigationPath()
    /// Home search and the plugin settings sheet live here
    /// too, not in page @State: the host rebuilds the root
    /// view on rotation / background return, and page-owned
    /// state reset the search and closed the sheet back to
    /// the home root. Coda likewise holds its navigation
    /// state at the window root, not in pages
    /// (IOSMainWindow.swift:837-846).
    @Published var searchQuery = ""
    @Published var searchSubmitToken = 0
    @Published var showSettings = false
    @Published var settingsRoute: SettingsRoute?
    /// Which settings the sheet opens on when no route
    /// is set: the music-settings buttons open music
    /// settings, the wide-bar gear opens project
    /// settings (Jack 2026-12-18 — the gear landed on
    /// music settings because route == nil meant music).
    @Published var settingsStartsAtMusic = true
    /// Rebuilt when the chrome bar replaces a non-empty
    /// path wholesale: replacing the showing top does
    /// not take and the stale page resurfaces (same
    /// mechanism as the app More stack, Jack
    /// 2026-12-16 cross-page). A fresh stack identity
    /// carrying the target path has no stale top.
    @Published var stackID = 0
    /// Launch page applied once per session (Jack
    /// 2026-12-20): the host rebuilds the plugin root on
    /// rotation/background return, and re-applying would
    /// push the launch section over wherever the listener
    /// already is — the plugin-page back-many-times
    /// disease. Session-scoped, never persisted.
    private var didApplyLaunchTab = false

    /// Plugin first appearance: push the 启动页面 section
    /// onto the music root (音乐 itself is the root, no
    /// push). Value push in the shared path, no route
    /// store, no animation — it is where the plugin
    /// opens, not a navigation the listener made.
    func applyLaunchTabIfNeeded() {
        guard !didApplyLaunchTab else { return }
        didApplyLaunchTab = true
        guard path.isEmpty,
              let tab = AlohaMainTab(rawValue:
                  UserDefaults.standard.string(forKey: "aloha.launchTab") ?? ""),
              tab != .home,
              AlohaMainTab.launchChoices.contains(tab) else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { path.append(tab) }
    }
}

struct AlohaHomeView: View {
    /// Owned by AlohaRootView; this view only reads it.
    @ObservedObject var viewModel: AlohaViewModel
    /// The downloads store is observed directly so the downloads
    /// entry row appears as soon as the first download lands.
    @ObservedObject private var downloadsStore: DownloadsStore
    @ObservedObject private var pluginManager = AlohaPluginManager.shared
    @ObservedObject private var aggregateMode = AlohaAggregateMode.shared
    /// App main navigation (1.0.140, Jack): the standalone
    /// app's home tab passes its stack path so re-tapping
    /// 首页 pops to root. The plugin passes nil and the stack
    /// keeps its own internal path — plugin behavior unchanged.
    var externalPath: Binding<NavigationPath>? = nil
    /// 音乐 folded into 更多 is pushed in More's stack, so
    /// the page must not wrap itself in a NavigationStack:
    /// Yingxia's MusicView has none — the tab/More stack
    /// wraps it (App/RootView.swift:447-452,573), and a
    /// stack inside a pushed page drew a warning and the
    /// tab's stack pushed blank pages that bounced back
    /// (RootView.swift:805-806) — 音乐 in 更多 would not
    /// open. Embedded, the content rides More's stack and
    /// `externalPath` is More's path.
    var embedded = false
    /// The tab stack this page rides (owner gate on
    /// AlohaViewModel); the plugin's one stack is "plugin".
    var browseStackID = "plugin"
    /// Plugin stack path lives in a shared store, not page
    /// @State: the host rebuilds the root view on rotation,
    /// and a page-owned path took every pushed subpage
    /// (推荐/探索 included) back to the music home (Jack
    /// 2026-12-14). Coda holds paths at the window root
    /// (IOSMainWindow.swift:844-846).
    @ObservedObject private var navPathStore = AlohaPluginNavPathStore.shared
    /// 沉浸 music-page search shows the Coda 探索 search
    /// interface, 经典 the Yingxia inline search (Jack
    /// 2026-12-17); switching style applies at once.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    /// 「我的资料库」group fold (Yingxia 1.8.58
    /// `MusicLibraryGroup`, App/MusicLibraryGroup.swift:
    /// 141-159): open until the listener has a playlist
    /// (`startsOpen`, App/MusicView.swift:552), then their
    /// own fold/open choice is remembered per device.
    /// Yingxia stores a tri-state string (`unset` until
    /// they choose, :7-10,147); Aloha's dev396 stored a
    /// Bool under the same key, so the choice flag rides
    /// beside it — an old stored `true` still reads as
    /// expanded, an old `false` as not-yet-chosen.
    @AppStorage("music.library.expanded") private var libraryExpandedStored = false
    @AppStorage("music.library.expandedChosen") private var libraryFoldChosen = false
    /// The tap's answer at once, so the fold animates in
    /// the tap's own transaction; the stored value
    /// follows (MusicLibraryGroup.swift:148-149,208-212).
    @State private var libraryOpened: Bool?
    /// True only while a fold/unfold animation runs.
    /// Tile/chip insertion transitions are gated on
    /// it: LazyVGrid recycles cells, so an always-on
    /// insertion transition replayed its staggered
    /// spring every time the tiles scrolled back
    /// into view — the 一卡一卡 Jack reported passing
    /// this section (2026-12-20). Scroll
    /// materialization now inserts with no transition.
    @State private var libraryFoldAnimating = false
    @AppStorage(IconStyle.key) private var iconStyle = IconStyle.kubai
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var pathBinding: Binding<NavigationPath> {
        externalPath ?? Binding(get: { navPathStore.path },
                                set: { navPathStore.path = $0 })
    }
    private var searchQuery: String {
        get { navPathStore.searchQuery }
        nonmutating set { navPathStore.searchQuery = newValue }
    }
    private var searchQueryBinding: Binding<String> {
        Binding(get: { navPathStore.searchQuery },
                set: { navPathStore.searchQuery = $0 })
    }
    /// Bumped when Return is pressed in the search field: the
    /// embedded search view runs its submit search (remember,
    /// immediate run, direct-hit autoplay — Yingxia
    /// `.onSearchSubmit`, `MusicView.swift:98-101`). The field
    /// lives on this page, so the submit travels down as a token
    /// instead of a push.
    private var searchSubmitToken: Int {
        get { navPathStore.searchSubmitToken }
        nonmutating set { navPathStore.searchSubmitToken = newValue }
    }
    private var searchSubmitTokenBinding: Binding<Int> {
        Binding(get: { navPathStore.searchSubmitToken },
                set: { navPathStore.searchSubmitToken = $0 })
    }
    /// The tap-to-play jump, and the blank page after it (Jack
    /// 2026-12-09 04:14 HST: tapping a song in the home bottom
    /// Recently Played pushed the content up ~115pt into blank
    /// and only a swipe brought it back; 04:18 HST added that
    /// it happens on both screens; 05:12 HST added the decisive
    /// fact — the upstream official release jumps exactly the
    /// same way and never goes blank, while Aloha goes blank
    /// directly and only occasionally does not, 05:14 HST).
    /// So the jump is not the bug — Yingxia jumps too — only
    /// the blank is. Code-confirmed mechanism: the tap sets
    /// `currentTrack`, which makes `resumablePoint` nil (it
    /// guards on `currentTrack == nil`) and drops the Continue
    /// card — the first section in the scrolling LazyVStack,
    /// ~95pt card + 20pt padding — out of the flow while the
    /// ScrollView keeps its numeric offset. Yingxia removes
    /// the card exactly the same way (`MusicView.swift:355,372`
    /// at the official release 36053c0) and has NO scroll
    /// compensation anywhere on the music path — no
    /// scrollPosition, no scrollTargetBehavior, no
    /// defaultScrollAnchor, no contentMargins
    /// (`MusicView.swift:93-95` is bare ScrollView +
    /// LazyVStack(spacing: 2)).
    /// (1.0.61/1.0.62) Two rounds chased the jump with a
    /// `.scrollPosition` anchor instead. 1.0.61's anchor never
    /// fired (the state was never assigned a non-nil value);
    /// 1.0.62 armed it from per-section frames, but the arming
    /// raced the layout — `onChange` and the preference
    /// delivery have no documented order, so the anchor
    /// sometimes pinned the already-jumped offset, and that is
    /// the blank (the runs that won the race are the
    /// "occasionally not blank" ones). (1.0.64) The anchor is
    /// gone entirely. The fix is the tap itself, Yingxia's way:
    /// `PlayerViewModel.play()` stages the track synchronously
    /// in the tap's transaction, so the card leaving and the
    /// mini bar appearing are one view update — Yingxia's
    /// `play(_ queue:)` sets `self.queue` synchronously in the
    /// tap (`MusicPlaybackSession.swift:900-932`, `:918/:924`)
    /// and the track is a computed property of the queue
    /// (`:57`); only the stream lookup runs later.
    /// (1.0.87) Re-checked against a fresh 36053c0 pull for the
    /// scroll-lock report (Jack 2026-12-09 20:50 HST): the whole
    /// `MusicView.swift` has no `scrollPosition`,
    /// `scrollTargetBehavior`, `defaultScrollAnchor` or
    /// `contentMargins` anywhere, and `MusicHome` is plain
    /// conditional sections — Yingxia has no scroll-offset
    /// stabilization to port when the Continue card leaves or
    /// sections merge. So no offset hack is added here: the
    /// height-change lock stays an open gap, stated plainly.
    /// What this version does remove is the churn around it —
    /// the failed-catalog re-fetch on every appearance, the
    /// cover re-downloads, and the pointless history
    /// republication every 5 s of playback.
    private var showSettings: Bool {
        get { navPathStore.showSettings }
        nonmutating set { navPathStore.showSettings = newValue }
    }
    private var showSettingsBinding: Binding<Bool> {
        Binding(get: { navPathStore.showSettings },
                set: { navPathStore.showSettings = $0 })
    }
    private var settingsRoute: SettingsRoute? {
        get { navPathStore.settingsRoute }
        nonmutating set { navPathStore.settingsRoute = newValue }
    }

    /// The settings page: pushed in the app, sheet in the
    /// plugin (host presentation). Pass the own model
    /// (1.0.96): without it servers/local never render.
    private var settingsPage: some View { settingsPage(route: nil) }

    private func settingsPage(route: SettingsRoute?) -> some View {
        SettingsView(
            settingsStore: viewModel.settingsStore,
            subscription: viewModel.subscription,
            lxSources: viewModel.lxSources,
            extSources: viewModel.extSources,
            healthStore: viewModel.healthStore,
            player: viewModel.player,
            ownModel: MusicOwnModel.shared,
            dataDirectory: viewModel.context.dataDirectory,
            viewModel: viewModel,
            startsAtMusicSettings: route == nil && AlohaPluginNavPathStore.shared.settingsStartsAtMusic,
            startsAtRoute: route
        )
    }

    init(viewModel: AlohaViewModel, externalPath: Binding<NavigationPath>? = nil, embedded: Bool = false, browseStackID: String = "plugin") {
        self.viewModel = viewModel
        self.externalPath = externalPath
        self.embedded = embedded
        self.browseStackID = browseStackID
        _downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
    }

    /// The sections to render, in model order. The browse
    /// section exists only with the official source added
    /// (nothing built in, 2026-12-12); then the shelves view
    /// owns its own loading / failure UI.
    /// The browse shelves exist only with a QQ/NetEase channel
    /// plugin in use (Jack 2026-12-14); an added official-source
    /// address alone shows no shelves.
    private var hasChannelBrowse: Bool {
        AlohaChannelPlugin.isAvailable("qq") || AlohaChannelPlugin.isAvailable("netease")
    }

    /// Coda platform plugins with home blocks also show on
    /// the music page (Jack 2026-12-17, reversing the
    /// 2026-12-14 music-page-is-Yingxia-only rule): their
    /// shelves render under the host shelves, and the
    /// browse section exists for them even with no
    /// QQ/NetEase channel.
    private var hasPluginHomeShelves: Bool {
        pluginManager.browsingPlatforms.contains { !$0.homeBlocks.isEmpty }
    }

    /// Any source actually in use: the 官方源 plugin with its
    /// card on (an added address alone is not a source any
    /// more, Jack 2026-12-14), a platform plugin switched
    /// on in 账号管理 (browsingPlatforms), or the listener's
    /// own server/local library. Card off / no plugin =
    /// no active source: the page shows Coda's centred
    /// 「无内容」 (AggregateHomeView.swift:66-70 emptyPage)
    /// and hides residual local sections （继续播放/最近播放/
    /// 已缓存/收藏/歌单） without deleting their data
    /// (Jack 2026-12-12 23:05 HST).
    private var hasActiveSource: Bool {
        let own = MusicOwnModel.shared
        return viewModel.subscription.hasOfficialSource
            || !pluginManager.browsingPlatforms.isEmpty
            || !own.servers.isEmpty
            || own.showsLocal
    }

    /// Coda `emptyPage` (AggregateHomeView.swift:66-70):
    /// secondary 「无内容」 centred, minHeight 360.
    private var noContentPage: some View {
        Text(L.string("coda.noContent"))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 360)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
            .alohaPlayerInset(player: viewModel.player)
    }

    private var homeSections: [HomeSection] {
        // Typed intermediates: one big call with seven member
        // accesses made the compiler give up type-checking this
        // property (Build #263, 1.0.42).
        let hasResume: Bool = viewModel.resumablePoint != nil
        let likedSongCount: Int = viewModel.favorites.tracks.count
        let likedCollectionCount: Int = viewModel.favorites.collections.count
        let likedArtistCount: Int = viewModel.favorites.artists.count
        let playlistCount: Int = viewModel.playlists.count
        let historyCount: Int = viewModel.recentHistory.count
        // (1.0.93) The listener's own servers and folders: the
        // home shows their rows only once set up in Settings
        // (Yingxia `MusicView.swift:451`, 65b207d).
        let own = MusicOwnModel.shared
        // Typed like the counts above: inline boolean
        // expressions in this call are what made the
        // compiler give up in Build #313. They live here,
        // in the property that uses them — Build #314
        // failed because they sat in hasActiveSource.
        let browseLoaded: Bool = hasChannelBrowse || hasPluginHomeShelves
        let browseHasShelves: Bool = (hasChannelBrowse && !viewModel.browseModel.sections.isEmpty)
            || hasPluginHomeShelves
        let browseLoading: Bool = hasChannelBrowse && viewModel.browseModel.loading
        let hasDownloads: Bool = !viewModel.downloadsStore.tracks.isEmpty
        return MusicHomeSections.sections(
            hasResume: hasResume,
            likedSongCount: likedSongCount,
            likedCollectionCount: likedCollectionCount,
            likedArtistCount: likedArtistCount,
            playlistCount: playlistCount,
            historyCount: historyCount,
            browseLoaded: browseLoaded,
            hasOwnServers: !own.servers.isEmpty,
            showsLocal: own.showsLocal,
            // (1.0.98 G5) The empty decision's real browse and
            // downloads state — Yingxia `MusicView.swift:437`:
            // the downloads *library* and the browse shelves'
            // settled state, not the always-rendered sections.
            // Without a channel plugin (or a plugin home)
            // there is no `.browse` section at all.
            hasDownloads: hasDownloads,
            browseHasShelves: browseHasShelves,
            browseLoading: browseLoading
        )
    }

    var body: some View {
        if embedded {
            stackContent
        } else {
            NavigationStack(path: pathBinding) { stackContent }
                .id(navPathStore.stackID)
        }
    }

    private var stackContent: some View {
            // Yingxia has no search page: the Music page IS the
            // search page (`MusicView.swift:83` —
            // `.catalogSearchable` on the page itself; typing
            // live-searches, `MusicView.swift:90-97`). The field,
            // the title and the toolbar sit on this stack, above
            // the branch, so they never unmount: typing swaps the
            // home shelves for the search results inline, with
            // the field and the keyboard staying where they are.
            // Clearing the field swaps the shelves back in.
            Group {
                if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !hasActiveSource, miniBarStyle == .coda {
                    // Immersive only: default falls through
                    // to the Yingxia empty state below
                    // (App/MusicView.swift:520-525).
                    noContentPage
                } else if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ScrollView {
                // Yingxia `MusicHome` (App/MusicView.swift:409):
                // the stack itself is tight
                // (`MusicLayout.rowSpacing` = 2, MusicView.swift:400-404)
                // and each section carries its own bottom padding
                // (20, the shelves 28) — not one even 20pt gap
                // between all sections.
                LazyVStack(alignment: .leading, spacing: 2) {
                    // (1.0.110) No import row at the top any more:
                    // Jack (2026-12-10 23:14 HST) — the own-import
                    // lives inside the import page now, and the
                    // toolbar carries the Import button (Yingxia
                    // `App/MusicView.swift:202-215`, HEAD 903fe33).
                    // Recent searches, only while the search field
                    // is empty AND in use — above the shelves, per
                    // spec §1. Yingxia `recentSearches`
                    // (`App/MusicView.swift:63-72`, HEAD 1e1ac37):
                    // shown while the field is empty and in use, so
                    // the chips hide again once the field is left.
                    // `WhileSearching` reads `isSearching` in a view
                    // inside the page, as Yingxia does (`:10-25`).
                    if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !viewModel.recentSearches.queries.isEmpty {
                        WhileSearching { recentSearchChips }
                    }
                    // (1.0.135) The whole home is ONE child of
                    // this LazyVStack, Yingxia's construction:
                    // `MusicHome` is a single view inside the
                    // page stack (`App/MusicView.swift:76-77`
                    // LazyVStack, `content` returns `MusicHome`
                    // at `:295-297`, sections are conditional
                    // views inside it `:427-524`, HEAD
                    // 65973f8). The block spans the full
                    // content height, so it never unloads or
                    // re-materializes while the page shows —
                    // which is why Yingxia's lazy shelf strips
                    // never blank and never hitch. Aloha used
                    // to give each section its own lazy child:
                    // the ~700pt shelf block unloaded and
                    // rebuilt on tap-shrink (strips blank,
                    // 2026-12-11), and the eager-strip cure
                    // (1.0.121) built ~180 cards at once on
                    // scroll (the hitch Jack reported after
                    // it). Jack approved this restructure
                    // 2026-12-11 05:21 HST. Recent-search chips
                    // stay a sibling above, as in Yingxia
                    // (`recentSearches` beside `content`).
                    homeContent
                }
                // Yingxia `pageContainer` (App/GlassKit.swift:735):
                // `Layout.gutter` (16 on iOS) on all sides, content
                // at most `Layout.maxWidth` (1240).
                .padding(16)
                .frame(maxWidth: 1240)
                .frame(maxWidth: .infinity)
                    }
                    // The theme canvas (1.0.35, Yingxia
                    // `screenBackdrop`): painted on the ScrollView
                    // itself, inside the navigation stack, so it shows.
                    .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
                    // (1.0.54) Yingxia `musicPlayerInset`: the home
                    // ScrollView branch carries its own strip inset
                    // (gap 0 — its `.padding(16)` is the gap).
                    .alohaPlayerInset(player: viewModel.player)
                } else {
                    // Searching: the search view, embedded — its
                    // own List carries the theme canvas. 沉浸
                    // swaps in the Coda 探索 search interface
                    // under the same home field (Jack
                    // 2026-12-17); 经典 keeps Yingxia's.
                    if miniBarStyle == .coda {
                        AlohaExploreView(viewModel: viewModel, embeddedQuery: searchQueryBinding)
                    } else {
                        MusicSearchView(viewModel: viewModel, query: searchQueryBinding, submitToken: searchSubmitTokenBinding)
                    }
                }
            }
            // Recommend/explore subpages as path values (Coda
            // DestinationsModifier, Navigation.swift:195-203):
            // the plugin reaches them through this stack, and
            // rotation must restore the subpage, not the home.
            // App home tab is not a tabStack, so it needs the
            // browse registration itself — value links and
            // menu-pushed browseDestination alike; the plugin
            // form avoids a second registration in its stack.
            #if ALOHA_APP
            .alohaBrowseDestinations(viewModel: viewModel, stackID: browseStackID)
            #else
            .alohaBrowseDestinationsInPlugin(viewModel: viewModel, stackID: browseStackID)
            #endif
            .alohaHomeDestinations(viewModel: viewModel, path: pathBinding)
            #if !ALOHA_APP
            // Section destinations at the stack root, as
            // the app registers MainTab on every tab stack
            // (App/AlohaApp.swift tabStack) and Coda
            // registers all destinations on the stack
            // (Navigation.swift:195-203).
            .navigationDestination(for: AlohaMainTab.self) {
                AlohaPluginSectionDestination(tab: $0, viewModel: viewModel)
            }
            
            // Landscape chrome shortcuts act in the plugin
            // too, Coda's whole switch: `selectLandscape
            // Shortcut`/`openShortcut` direction by capsule
            // order (IOSMainWindow.swift:1198-1210), then
            // `applyShortcut` (:1293-1305) — 云盘 asks for
            // a login first and opens nothing, 音乐库 pops
            // to its root, a trailing shortcut lands on
            // that destination, never the library root
            // alone. The page pushes left/right with the
            // capsule order (`slide`, :1252-1291;
            // PageSlide 0.38s 0.32/0.72/0/1).
            .onAppear {
                AlohaPluginNavPathStore.shared.applyLaunchTabIfNeeded()
                if AlohaPluginNavPathStore.shared.path.isEmpty {
                    AlohaCoverFlowChrome.shared.setCurrentTab(.home)
                }
                // Leading chrome capsule (Jack 2026-12-21):
                // first three editable tabs + …More, in the
                // plugin's one stack — 音乐 is the root,
                // …More is the navigation page, a section
                // pushes under it (the shortcut path form).
                AlohaCoverFlowChrome.shared.registerTabHandler { tab in
                    let chrome = AlohaCoverFlowChrome.shared
                    let store = AlohaPluginNavPathStore.shared
                    if tab == chrome.currentTab {
                        // Reselect: …More pops to its list,
                        // 音乐 pops to root, a section is a
                        // no-op (never a reload).
                        if tab == .more, store.path.count > 1 {
                            var path = NavigationPath()
                            path.append(AlohaHomeRoute.more)
                            store.stackID += 1
                            store.path = path
                        } else if tab == .home, !store.path.isEmpty {
                            store.stackID += 1
                            store.path = NavigationPath()
                        }
                        return
                    }
                    let arranged = AlohaMainTab.arranged(slots: 7)
                    let order = arranged.bar + arranged.more
                    let forward = (order.firstIndex(of: tab) ?? 0)
                        >= (chrome.currentTab.flatMap { order.firstIndex(of: $0) } ?? 0)
                    AlohaPageSlideDirection.set(forward)
                    chrome.setCurrentTab(tab)
                    let mark: AlohaCoverFlowShortcut? = switch tab {
                    case .recommend: .recommend
                    case .explore: .explore
                    case .library: .library
                    case .history: .recents
                    case .cache: .downloaded
                    case .favorites: .collections
                    default: nil
                    }
                    chrome.setCurrent(mark)
                    var path = NavigationPath()
                    if tab != .home {
                        path.append(AlohaHomeRoute.more)
                        if tab != .more { path.append(tab) }
                    }
                    var still = Transaction()
                    still.disablesAnimations = true
                    if !store.path.isEmpty { store.stackID += 1 }
                    withTransaction(still) { store.path = path }
                }
                AlohaCoverFlowChrome.shared.registerHandler { shortcut in
                    let chrome = AlohaCoverFlowChrome.shared
                    if shortcut == .cloud, !AlohaCoverFlowChrome.hasCloudPlatform {
                        chrome.requestLogin()
                        return
                    }
                    // Coda: all four trailing shortcuts are
                    // library destinations (GlassTabBar.swift:
                    // 380, IOSMainWindow.swift:1293-1305).
                    let tab: AlohaMainTab = switch shortcut {
                    case .recommend: .recommend
                    case .explore: .explore
                    case .library, .cloud, .recents, .downloaded, .collections: .library
                    }
                    // Already there: 音乐库 pops its stack
                    // to root (applyShortcut :1295), every
                    // other shortcut is a no-op — re-setting
                    // the same path reloaded the page.
                    if shortcut == chrome.current {
                        if shortcut == .library {
                            var path = NavigationPath()
                            path.append(AlohaHomeRoute.more)
                            path.append(tab)
                            if !AlohaPluginNavPathStore.shared.path.isEmpty {
                                AlohaPluginNavPathStore.shared.stackID += 1
                            }
                            AlohaPluginNavPathStore.shared.path = path
                        }
                        return
                    }
                    let forward = shortcut.orderIndex >= (chrome.current?.orderIndex ?? 0)
                    AlohaPageSlideDirection.set(forward)
                    chrome.setCurrent(shortcut)
                    chrome.setCurrentTab(tab)
                    var path = NavigationPath()
                    path.append(AlohaHomeRoute.more)
                    path.append(tab)
                    switch shortcut {
                    case .cloud: path.append(AlohaLibraryRoute.cloud)
                    case .recents: path.append(AlohaLibraryRoute.recents)
                    case .downloaded: path.append(AlohaLibraryRoute.downloaded)
                    case .collections: path.append(AlohaLibraryRoute.collections)
                    case .recommend, .explore, .library: break
                    }
                    // Still transaction (PhoneCoverFlow.swift:
                    // 413-415 navigate behind the picture):
                    // the root row overlay is the one push;
                    // the stack's own push must not run under
                    // it. No CATransition here — in the plugin
                    // the page container found is the host's
                    // (gap: ordinary->ordinary in the plugin
                    // has no snapshot push of its own).
                    var still = Transaction()
                    still.disablesAnimations = true
                    if !AlohaPluginNavPathStore.shared.path.isEmpty {
                        AlohaPluginNavPathStore.shared.stackID += 1
                    }
                    withTransaction(still) {
                        AlohaPluginNavPathStore.shared.path = path
                    }
                }
            }
            #endif
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            // The search field floats as a glass capsule under
            // the navigation bar while the page scrolls (Yingxia
            // `catalogSearchable`, App/GlassKit.swift: `placement:
            // .navigationBarDrawer(displayMode: .always)`); the
            // default placement scrolls away with the page. It
            // sits above the branch, so typing swaps the content
            // below it without moving the field or the keyboard.
            .searchable(text: searchQueryBinding, placement: .navigationBarDrawer(displayMode: .always), prompt: L.string("search.prompt"))
            // (1.0.87) The browse shelves load here, on the whole
            // page — Yingxia `App/MusicView.swift:266`:
            // `.task(id: search.query.isEmpty) { if
            // search.query.isEmpty { await
            // store.musicBrowse.load() } }` — so scrolling never
            // restarts the load and only search-and-clear does
            // (the `load()` itself is a no-op while fresh, and a
            // failed catalog sits out its five-minute backoff).
            // The old `.task` hung on the shelf view itself, so
            // every scroll-away, tab switch and search-and-clear
            // rebuilt it and re-asked the failed catalogs.
            .task(id: "\(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)-\(hasChannelBrowse)") {
                if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   hasChannelBrowse {
                    await viewModel.browseModel.load()
                }
            }
            .onSubmit(of: .search) {
                searchSubmitToken += 1
            }
            .toolbar {
                // Settings gear in the iOS auxiliary
                // navigation bar (Jack 2026-12-21): system
                // secondary action slot, immersive wide
                // landscape only — not the bottom chrome.
                if miniBarStyle == .coda, orientation.isLandscape,
                   orientation.isWideScreen {
                    ToolbarItem(placement: .secondaryAction) {
                        #if ALOHA_APP
                        NavigationLink(value: AlohaHomeRoute.musicSettings) {
                            Label(L.string("settings.title"),
                                  systemImage: "gearshape")
                                .labelStyle(.iconOnly)
                                .glassCircleButton()
                        }
                        .accessibilityLabel(L.string("settings.title"))
                        #else
                        if !showSettings {
                            Button {
                                settingsRoute = nil
                                AlohaPluginNavPathStore.shared.settingsStartsAtMusic = false
                                showSettings = true
                            } label: {
                                Label(L.string("settings.title"),
                                      systemImage: "gearshape")
                                    .labelStyle(.iconOnly)
                                    .glassCircleButton()
                            }
                            .accessibilityLabel(L.string("settings.title"))
                        }
                        #endif
                    }
                }
                #if !ALOHA_APP
                // 辅导航栏导航 (Jack 2026-12-14): the plugin
                // cannot show a main navigation bar inside
                // the Gnoix host, so section navigation —
                // 项目设置 included — starts from this
                // auxiliary-bar button on the music page.
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AlohaHomeRoute.more) {
                        Label(L.string("nav.more"), systemImage: "square.grid.2x2")
                            .labelStyle(.iconOnly)
                            .glassCircleButton()
                    }
                    .accessibilityLabel(L.string("nav.more"))
                }
                #endif
                // Default has no style menu button
                // (Yingxia App/MusicView.swift:202-215:
                // import + settings only; player style
                // is a Music Settings row).
                if miniBarStyle == .coda {
                    ToolbarItem(placement: .primaryAction) {
                        styleMenu
                    }
                }
                // (1.0.110) Import Playlist in the bar, always
                // (Jack 2026-12-10 23:14 HST: the side bar was
                // missing it). Yingxia HEAD 903fe33
                // `App/MusicView.swift:202-215`: on iOS the Music
                // toolbar is a primaryAction group of Import
                // (`square.and.arrow.down`, opens the import
                // page) then Settings. Aloha keeps its style menu
                // first — Jack did not ask to drop it — so Import
                // sits between style and settings, immediately
                // before Settings as in Yingxia. The old
                // searching-only button that opened the
                // own-import sheet is gone with the home-top
                // import row: the own-import block lives inside
                // the import page.
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: AlohaHomeRoute.importPlaylist) {
                        Label(L.string("music.import.title"), systemImage: "square.and.arrow.down")
                            .labelStyle(.iconOnly)
                            .glassCircleButton()
                    }
                    .accessibilityLabel(L.string("music.import.title"))
                    .accessibilityIdentifier("music.import")
                }
                ToolbarItem(placement: .primaryAction) {
                    #if ALOHA_APP
                    // App: pushed page, no floating sheet
                    // (Jack 2026-12-11 19:11 HST).
                    NavigationLink(value: AlohaHomeRoute.musicSettings) {
                        Label(L.string("home.musicSettings"), systemImage: "slider.horizontal.3")
                            .labelStyle(.iconOnly)
                            .glassCircleButton()
                    }
                    .accessibilityLabel(L.string("home.musicSettings"))
                    #else
                    Button {
                        settingsRoute = nil
                        AlohaPluginNavPathStore.shared.settingsStartsAtMusic = true
                        showSettings = true
                    } label: {
                        Label(L.string("home.musicSettings"), systemImage: "slider.horizontal.3")
                            .labelStyle(.iconOnly)
                            .glassCircleButton()
                    }
                    .accessibilityLabel(L.string("home.musicSettings"))
                    #endif
                }
            }
            #if !ALOHA_APP
            .sheet(isPresented: showSettingsBinding) {
                settingsPage(route: settingsRoute)
            }
            #endif
            // (1.0.53) No `.navigationDestination(isPresented:)`
            // for the history-all and my-playlists rows any more:
            // they are plain NavigationLinks now (see
            // `historySeeAllRow` and `playlistsShelf`). Yingxia
            // pushes these through its path-based `RouteLink`
            // (`App/RootView.swift:781`, `App/MusicView.swift:489`),
            // and this stack's own liked/downloads rows — plain
            // NavigationLinks — always worked; the `isPresented:`
            // destinations on the same stack are the odd ones out,
            // and mixing the two mechanisms is the known failure
            // mode (a push can land underneath the current page).
            // The album/artist destinations stay `isPresented:`:
            // they are set programmatically from pushed pages, and
            // Jack has not reported them landing wrong.
            // The album/artist destinations live on the root
            // stack: any pushed page (track list, collection
            // page) can set them through the shared view model
            // and the stack pushes the page.
            .navigationDestination(isPresented: Binding(
                get: { viewModel.albumDestination != nil
                    && viewModel.albumOwnerStackID == browseStackID },
                set: { if !$0, viewModel.albumOwnerStackID == browseStackID {
                    viewModel.albumDestination = nil
                } }
            )) {
                if let collection = viewModel.albumDestination {
                    MusicCollectionView(collection: collection, viewModel: viewModel)
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { viewModel.artistDestination != nil
                    && viewModel.artistOwnerStackID == browseStackID },
                set: { if !$0, viewModel.artistOwnerStackID == browseStackID {
                    viewModel.artistDestination = nil
                } }
            )) {
                if let name = viewModel.artistDestination {
                    MusicArtistView(name: name, viewModel: viewModel)
                }
            }
    }

    /// The bottom padding after one home section (Yingxia
    /// `MusicHome`, App/MusicView.swift:373-383): 20 after the
    /// continue card, the liked links, my playlists and
    /// downloads; 28 after the browse shelves; none after
    /// recent plays or the empty state — and none after the own
    /// section either (1.0.98 G15): each own row already carries
    /// its own 20pt bottom padding (Yingxia `MusicOwnLinks`,
    /// App/MusicOwnViews.swift:148-176), and `MusicHome` adds
    /// nothing after it, so the gap after the last own row is
    /// 20pt total, not 20 + 20.
    private func sectionBottomPadding(_ section: HomeSection) -> CGFloat {
        switch section {
        case .browse: return 28
        case .history, .empty: return 0
        case .own: return 0
        default: return 20
        }
    }

    // MARK: Toolbar

    /// Player style picker (standard / glass / studio / turntable).
    /// Only the style choice lives here — the Pro trial counting
    /// happens in the player when Now Playing opens, never here.
    private var styleMenu: some View {
        Menu {
            ForEach(PlayerStyle.offeredNow, id: \.self) { style in
                Button {
                    viewModel.player.setPlayerStyle(style)
                } label: {
                    Label(
                        styleLabel(style),
                        menuIcon: viewModel.settingsStore.settings.playerStyle == style ? "checkmark" : "paintpalette"
                    )
                }
            }
        } label: {
            Label(L.string("settings.playerStyle"), menuIcon: "paintpalette")
                .labelStyle(.iconOnly)
                .glassCircleButton()
        }
    }

    private func styleLabel(_ style: PlayerStyle) -> String {
        switch style {
        case .standard: return L.string("settings.playerStyle.standard")
        case .glass: return L.string("settings.playerStyle.glass")
        case .studio: return L.string("settings.playerStyle.studio")
        case .turntable: return L.string("settings.playerStyle.turntable")
    case .coda: return L.string("settings.playerStyle.coda")
        }
    }

    // MARK: Top rows

    /// Recent searches (Yingxia `RecentSearches`,
    /// App/GlassKit.swift:1199-1227): a bold title row with a
    /// Clear button above the chips; the chips are the newest
    /// eight (`history.prefix(8)`), in a `ChipRow` — room for
    /// the glass chips' edges inside the strip (6pt) given back
    /// outside, so the first chip still lines up with the page.
    private var recentSearchChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(L.string("search.recentTitle")).font(.headline)
                Spacer()
                Button(L.string("home.clear")) {
                    viewModel.recentSearches.clear()
                }
                .buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            ScrollStrip {
                GlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(viewModel.recentSearches.queries.prefix(8), id: \.self) { query in
                            Button {
                                // Yingxia's recent-search tap
                                // (`MusicView.swift:46-56`): the
                                // query goes in the field, it is
                                // remembered, and it searches at
                                // once — here the field fills, the
                                // search view mounts, and its
                                // debounced run follows (350 ms).
                                searchQuery = query
                                viewModel.recentSearches.add(query)
                            } label: {
                                Text(query)
                            }
                            .buttonStyle(GlassChipStyle(selected: false))
                            .contextMenu {
                                // Yingxia `RecentSearches.chip`
                                // (`App/GlassKit.swift:1228-1237`, HEAD
                                // 1e1ac37): a long press offers to
                                // forget just that one — Delete,
                                // destructive, trash icon.
                                Button(role: .destructive) {
                                    viewModel.recentSearches.remove(query)
                                } label: {
                                    Label(L.string("home.delete"), menuIcon: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
            .padding(.horizontal, -6)
        }
        .padding(.bottom, 8)
    }

    // MARK: Sections

    /// The home as one block (1.0.135, Yingxia `MusicHome`,
    /// `App/MusicView.swift:427-524`, HEAD 65973f8): every
    /// section a conditional view inside a single VStack.
    /// Order since the 「我的资料库」group (Yingxia 1.8.58
    /// #8106, Jack agreed to sync it, superseding the old
    /// liked/downloads/playlists-shelf/own rows): resume →
    /// library group → browse (the Popular shelves under
    /// the group) → history (→ empty). The group absorbs
    /// the liked, downloads, my-playlists and own rows, so
    /// those `HomeSection` cases no longer render here;
    /// gating for browse/history/empty stays the model's
    /// (`homeSections`). History rows are a conditional
    /// ForEach inside the block, as Yingxia's
    /// (`:495-516`: header, rows, See All).
    private var homeContent: some View {
        let sections = homeSections
        return VStack(alignment: .leading, spacing: 2) {
            if sections.contains(.resume) {
                sectionView(.resume)
                    .padding(.bottom, sectionBottomPadding(.resume))
            }
            // No padding here: the group carries its own
            // bottom spacing, as Yingxia's does
            // (App/MusicView.swift:552 adds none;
            // MusicLibraryGroup.swift:185).
            libraryGroup
            if sections.contains(.browse) {
                sectionView(.browse)
                    .padding(.bottom, sectionBottomPadding(.browse))
            }
            LatestMusicVideoShelf(viewModel: viewModel)
            if sections.contains(.history), !viewModel.recentHistory.isEmpty {
                recentSectionHeader
                ForEach(viewModel.recentHistory, id: \.id) { entry in
                    historyEntryRow(entry)
                }
                if viewModel.historyTotalCount > 20 {
                    historySeeAllRow
                }
            }
            if sections.contains(.empty) {
                sectionView(.empty)
                    .padding(.bottom, sectionBottomPadding(.empty))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func sectionView(_ section: HomeSection) -> some View {
        switch section {
        case .resume:
            if let point = viewModel.resumablePoint {
                continueCard(point)
            }
        case .browse:
            VStack(alignment: .leading, spacing: 28) {
            if hasChannelBrowse {
            MusicBrowseShelves(
                sections: viewModel.browseModel.sections,
                loading: viewModel.browseModel.loading,
                incomplete: viewModel.browseModel.incomplete,
                likedCollectionIDs: Set(viewModel.favorites.collections.map(\.id)),
                viewModel: viewModel,
                onRetry: { Task { await viewModel.browseModel.load(bypassBackoff: true) } },
                onToggleLike: { collection in Task { await viewModel.toggleLike(collection: collection) } })
            .equatable()
            }
            // Coda platform plugins also show on the music
            // page (Jack 2026-12-17): enabled+used plugins'
            // home shelves under the host shelves. The
            // 映匣 plugin is playback-only and has no home
            // blocks, so it never appears here.
            AlohaPluginHomeShelves(viewModel: viewModel)
            }
        case .empty:
            emptyState
        default:
            // Liked songs/collections/artists, downloads,
            // my playlists and the own servers/local rows
            // render inside `libraryGroup` now (Yingxia
            // 1.8.58 #8106); history renders in
            // `homeContent`. These cases exist only so the
            // switch stays exhaustive over `HomeSection`.
            EmptyView()
        }
    }

    // MARK: 我的资料库 group (Yingxia 1.8.58 MusicLibraryGroup.swift, Jack 2026-12-19: 框体大小按映匣源码，分默认/沉浸)

    /// One entry of the 「我的资料库」group (Yingxia
    /// `MusicLibraryItem`, App/MusicLibraryGroup.swift:
    /// 14-93): the page's own name on its tile, a short
    /// name on its folded chip, a count where there is
    /// something to count, and a second tile line only
    /// where the count alone says too little (:68-78).
    private struct LibraryItem: Identifiable {
        let id: String
        let title: String
        let shortTitle: String
        var detail: String? = nil
        let count: Int?
        /// Kubai artwork, and the SF Symbol the system icon
        /// style draws instead — Yingxia's per-kind symbols
        /// (MusicLibraryGroup.swift:17-28) through its
        /// `KubaiSymbols` table (App/SettingsView.swift:
        /// 556-557 square.stack.fill/music.mic, 649 podcast,
        /// 667 folder, 687/750 heart/MV, 772 server) and
        /// the tinted variants (:829-831 heart/list/cache):
        /// k-heart-rose, k-library-orange, k-users-teal,
        /// k-playlist-indigo, k-radio-tower-red, k-play-cyan,
        /// k-download-green, k-server-blue, k-folder-blue
        /// (Jack 2026-12-19: 专辑和歌单图标用错 — the old
        /// k-images-indigo/k-audio-lines-pink substitutes,
        /// and coral/teal podcast/cache/server, are gone).
        let kubai: String
        let symbol: String
        /// Theme-derived, per Aloha's colour rule (normal
        /// text/icons primary/secondary, theme colour only
        /// accents), where Yingxia fixes a colour per kind
        /// (MusicLibraryGroup.swift:31-42: red heart,
        /// orange stack, teal mic, cyan list, red podcast,
        /// pink MV, green cache, blue server/local): the
        /// same derivation `AlohaMainTab.glyphTint` uses;
        /// servers/local keep `MusicOwnTint`, as their old
        /// home rows did. 沉浸 draws the glyph untinted
        /// (see `libraryGlyph`), so no Aloha purple shows.
        let tint: Color
        let route: AlohaHomeRoute
        /// Servers and the local folder exist only once
        /// set up, so their chip always shows; every other
        /// chip shows only once it holds something — an
        /// empty Playlists/Podcasts chip, and MV's
        /// count-less one, would be noise
        /// (MusicLibraryGroup.swift:80-92).
        var alwaysInSummary = false
        var inSummary: Bool {
            alwaysInSummary || (count ?? 0) > 0
        }
    }

    /// Expanded for real (MusicLibraryGroup.swift:
    /// 152-159): the tap's answer first, then the
    /// remembered choice, and until the listener chooses
    /// it starts open while they have no playlist, so
    /// the way to make the first one is not folded away
    /// (App/MusicView.swift:552 `startsOpen: playlists
    /// == 0`). An old dev396 stored `true` counts as a
    /// choice already made (see the storage note above).
    private var libraryExpanded: Bool {
        if let libraryOpened { return libraryOpened }
        if libraryFoldChosen || libraryExpandedStored {
            return libraryExpandedStored
        }
        return viewModel.playlists.isEmpty
    }

    /// 沉浸 (Coda) or 默认 (Yingxia) for this group, the
    /// same style switch as the rest of the page.
    private var libraryImmersive: Bool { miniBarStyle == .coda }

    /// The items, in the order the old rows had
    /// (MusicLibraryGroup.swift:95-134 `current`):
    /// liked songs / albums & playlists / artists only
    /// once they hold something; playlists, podcasts
    /// and MV always; then each server, then local.
    /// The cached tile shows only once a download exists
    /// or is running, as Yingxia's does (:120-124); the
    /// cached-songs page stays reachable from the music
    /// library page, so hiding it loses no entry.
    private var libraryItems: [LibraryItem] {
        let own = MusicOwnModel.shared
        var items: [LibraryItem] = []
        if !viewModel.favorites.tracks.isEmpty {
            items.append(LibraryItem(
                id: "music.liked", title: L.string("home.likedSongs"),
                shortTitle: L.string("home.library.short.likedSongs"),
                count: viewModel.favorites.tracks.count,
                kubai: "k-heart-rose", symbol: "heart.fill",
                tint: .red, route: .likedSongs))
        }
        if !viewModel.favorites.collections.isEmpty {
            items.append(LibraryItem(
                id: "music.likedCollections", title: L.string("home.likedCollections"),
                shortTitle: L.string("home.library.short.likedCollections"),
                count: viewModel.favorites.collections.count,
                kubai: "k-library-orange", symbol: "square.stack.fill",
                tint: .orange, route: .likedCollections))
        }
        if !viewModel.favorites.artists.isEmpty {
            items.append(LibraryItem(
                id: "music.likedArtists", title: L.string("home.likedArtists"),
                shortTitle: L.string("home.library.short.likedArtists"),
                count: viewModel.favorites.artists.count,
                kubai: "k-users-teal", symbol: "music.mic",
                tint: .teal, route: .likedArtists))
        }
        // Always, even with none yet: the way to make the
        // first playlist (MusicLibraryGroup.swift:110-112).
        items.append(LibraryItem(
            id: "music.playlists", title: L.string("home.myPlaylists"),
            shortTitle: L.string("home.library.short.myPlaylists"),
            count: viewModel.playlists.count,
            kubai: "k-playlist-indigo", symbol: "music.note.list",
            tint: .cyan, route: .myPlaylists))
        // Always too, with its one detail line while no
        // show is subscribed (:113-115; Aloha's string is
        // 「订阅第一个节目」, Yingxia's "Find shows and
        // subscribe" — same slot, Aloha wording kept).
        let shows = PodcastStore.shared.subscribedCount
        items.append(LibraryItem(
            id: "music.podcasts", title: L.string("home.library.podcasts"),
            shortTitle: L.string("home.library.short.podcasts"),
            detail: shows == 0 ? L.string("home.library.podcastsEmpty") : nil,
            count: shows,
            kubai: "k-radio-tower-red", symbol: "dot.radiowaves.left.and.right",
            tint: .red, route: .podcasts))
        // Always as well: the MVs of the songs the
        // listener knows. Nothing to count, so a tile
        // only, no chip (:116-117); it opens the MV page
        // (App/MusicVideoViews.swift:112-204).
        items.append(LibraryItem(
            id: "music.videos", title: L.string("home.library.mv"),
            shortTitle: L.string("home.library.short.mv"),
            count: nil,
            kubai: "k-play-cyan", symbol: "play.rectangle.fill",
            tint: .pink, route: .musicVideos))
        // Cached, only once something is downloaded or
        // caching (:120-124): count of finished songs,
        // detail the running count, else the total size.
        if !downloadsStore.tracks.isEmpty || libraryCachedDetail != nil {
        items.append(LibraryItem(
            id: "music.cached", title: L.string("home.downloads"),
            shortTitle: L.string("home.library.short.downloads"),
            detail: libraryCachedDetail,
            count: downloadsStore.tracks.count,
            kubai: "k-download-green", symbol: "arrow.down.circle.fill",
            tint: .green, route: .cache))
        }
        // The listener's own servers, one tile each, and
        // the local folder, once set up (:125-133).
        for server in own.servers {
            items.append(LibraryItem(
                id: "music.server.\(server.id)", title: server.displayName,
                shortTitle: server.displayName,
                detail: server.summary, count: nil,
                kubai: "k-server-blue", symbol: "server.rack",
                tint: MusicOwnTint.server, route: .ownServer(server.id),
                alwaysInSummary: true))
        }
        if own.showsLocal {
            items.append(LibraryItem(
                id: "music.local", title: L.string("music.platform.local"),
                shortTitle: L.string("home.library.short.local"),
                detail: own.scan.map { String(format: L.string("own.indexing"), $0.found) },
                count: own.scan == nil ? own.localSongs : nil,
                kubai: "k-folder-blue", symbol: "folder.fill",
                tint: MusicOwnTint.local, route: .ownLocal,
                alwaysInSummary: true))
        }
        return items
    }

    /// The cached tile's second line
    /// (MusicLibraryGroup.swift:122-123): "%lld caching"
    /// while downloads run, else the total size, else
    /// nothing. The running count reads the player's
    /// queue — the store holds finished files only.
    private var libraryCachedDetail: String? {
        let running = viewModel.player.downloadQueue?.pending.filter { $0.status != .failed }.count ?? 0
        if running > 0 {
            return String(format: L.string("downloads.cachingCount"), running)
        }
        let totalSize = downloadsStore.tracks.reduce(Int64(0)) { $0 + $1.size }
        return totalSize > 0 ? Self.sizeFormatter.string(fromByteCount: totalSize) : nil
    }

    /// The 「我的资料库」group (MusicLibraryGroup.swift:
    /// 141-186): one heading; folded, one line of chips
    /// under it; opened, the chips give way to a grid
    /// of tiles. Chips and tiles share one spot, so
    /// folding is a cross-fade while the height springs
    /// between them, and the tiles come in one after
    /// another — the grid stays in the hierarchy (empty
    /// while folded) so each tile gets its own
    /// insertion transition rather than the grid's.
    /// Geometry is Yingxia's in both styles (Jack
    /// 2026-12-19); 沉浸 swaps the visual elements for
    /// Coda's (see header/chip/tile below) — Coda has
    /// no foldable library group of its own, so the
    /// structure stays Yingxia's (gap, nothing invented).
    private var libraryGroup: some View {
        let items = libraryItems
        let summary = items.filter(\.inSummary)
        let expanded = libraryExpanded
        return VStack(alignment: .leading, spacing: 0) {
            libraryHeader(expanded)
            ZStack(alignment: .topLeading) {
                if !expanded && !summary.isEmpty {
                    ScrollStrip {
                        HStack(spacing: 8) {
                            ForEach(summary) { item in
                                libraryLink(item, chip: true) { libraryChip(item) }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    // headerSpacing 8 (MusicMacBrowse.swift:75)
                    .padding(.top, 8)
                    .transition(libraryChipTransition)
                }
                // tileWidth 150 / tileSpacing 10
                // (MusicLibraryGroup.swift:231,173-179)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)],
                          alignment: .leading, spacing: 10) {
                    ForEach(expanded ? Array(items.enumerated()) : [], id: \.element.id) { index, item in
                        libraryLink(item) { libraryTile(item) }
                            .transition(libraryTileTransition(index))
                    }
                }
                .padding(.top, expanded ? 8 + 2 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // sectionSpacing 28 (MusicMacBrowse.swift:75);
        // 沉浸 takes Coda's section rhythm 20
        // (Theme.Spacing.section, Theme.swift:65).
        .padding(.bottom, libraryImmersive ? 20 : 28)
    }

    /// The heading (MusicLibraryGroup.swift:188-206):
    /// the shelves' own type, the chevron at the
    /// trailing edge turned down since it folds rather
    /// than opens a page. 沉浸: Coda's section title
    /// (.title2 semibold, Theme.Typography.sectionTitle
    /// Theme.swift:75) at the AggregateSectionHeader
    /// height 36, chevron 13 semibold in the theme
    /// accent where Coda puts its red (Aloha premise:
    /// Coda's red positions take the theme colour) —
    /// the fold direction itself has no Coda source
    /// and stays Yingxia's chevron.down turning -180.
    private func libraryHeader(_ expanded: Bool) -> some View {
        Button {
            let next = !expanded
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2)
                                       : .spring(response: 0.44, dampingFraction: 0.86)) {
                libraryOpened = next
            }
            libraryExpandedStored = next
            libraryFoldChosen = true
            libraryFoldAnimating = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                libraryFoldAnimating = false
            }
        } label: {
            HStack(spacing: 5) {
                Text(L.string("home.library.title"))
                    .font(libraryImmersive ? .title2.weight(.semibold) : .title3.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(libraryImmersive ? .system(size: 13, weight: .semibold)
                                           : .subheadline.weight(.bold))
                    .foregroundStyle(libraryImmersive
                                     ? viewModel.settingsStore.settings.themeAccent
                                     : Color.secondary)
                    .rotationEffect(.degrees(expanded ? -180 : 0))
            }
            .frame(minHeight: libraryImmersive ? 36 : nil)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(L.string(expanded ? "home.library.expanded" : "home.library.collapsed"))
        .accessibilityIdentifier("music.library.toggle")
    }

    /// Chip cross-fade (MusicLibraryGroup.swift:214-217).
    private var libraryChipTransition: AnyTransition {
        guard libraryFoldAnimating else { return .identity }
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22).delay(reduceMotion ? 0 : 0.1)),
                    removal: .opacity.animation(.easeOut(duration: 0.12)))
    }

    /// Tile entrance, one after another
    /// (MusicLibraryGroup.swift:219-225); Reduce Motion
    /// is a plain fade.
    private func libraryTileTransition(_ index: Int) -> AnyTransition {
        guard libraryFoldAnimating else { return .identity }
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .offset(y: -10))
                .animation(.spring(response: 0.42, dampingFraction: 0.8).delay(0.035 * Double(index))),
            removal: .opacity.animation(.easeOut(duration: 0.14)))
    }

    /// A tile/chip's link to its route page.
    /// KubaiRowButtonStyle so a press plays the Kubai
    /// artwork once, where Yingxia's LiftButtonStyle
    /// (MusicLibraryGroup.swift:254,290) lifts the card
    /// — Aloha has no Lift style; the Kubai press is
    /// the part Jack's icon rule needs kept.
    @ViewBuilder
    private func libraryLink<Content: View>(_ item: LibraryItem, chip: Bool = false,
                                            @ViewBuilder content: () -> Content) -> some View {
        NavigationLink(value: item.route) { content() }
        .buttonStyle(KubaiRowButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.count.map { "\($0)" } ?? (item.detail ?? ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(chip ? item.id + ".chip" : item.id)
    }

    /// Kubai artwork or the system symbol, per Icon
    /// Style, at Yingxia's icon sizes (tileIcon 30 /
    /// chipIcon 20, MusicLibraryGroup.swift:234),
    /// drawn the way Yingxia's `SettingsIcon` draws
    /// them (App/SettingsView.swift:838-869, Jack
    /// 2026-12-19: 框体左上小图标偏小): the Kubai
    /// artwork at side * 1.12 overflowing its side
    /// frame, the system symbol at FormMetrics.symbol
    /// 14 scaled by side / icon 30 on a tertiary fill
    /// squircle of corner side * 0.26. 沉浸 keeps the
    /// same geometry; only the system tile's tint
    /// goes primary so no Aloha purple shows.
    @ViewBuilder
    private func libraryGlyph(_ item: LibraryItem, size: CGFloat) -> some View {
        if iconStyle == .kubai {
            // GlyphTile bold is the 1.12 artwork overflow.
            // The tile/chip button style publishes the
            // press; no per-glyph window observer here.
            GlyphTile(symbol: item.kubai,
                      tint: libraryImmersive ? Color.primary : item.tint,
                      size: size, bold: true, observesPress: false)
        } else {
            Image(systemName: item.symbol)
                .font(.system(size: 14 * size / 30, weight: .semibold))
                .foregroundStyle(libraryImmersive ? Color.primary : item.tint)
                .frame(width: size, height: size)
                .background(Color(uiColor: .tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    /// A folded group's chip (MusicLibraryGroup.swift:
    /// 239-263): the place's icon, short name and count
    /// on a quiet capsule; it opens the place. 沉浸:
    /// Coda's unselected capsule fill (primary 0.06,
    /// CollectionsView.swift:173) with its hairline
    /// (primary 0.08, 0.5pt, Cards.swift:24-25), name
    /// in primary and the count in the theme accent
    /// where Coda puts its red.
    private func libraryChip(_ item: LibraryItem) -> some View {
        HStack(spacing: 6) {
            libraryGlyph(item, size: 20)
            Text(item.shortTitle)
                .foregroundStyle(libraryImmersive ? Color.primary : Color.secondary)
            if let count = item.count {
                Text(count, format: .number)
                    .fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(libraryImmersive
                                     ? viewModel.settingsStore.settings.themeAccent
                                     : Color.primary)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
        .background {
            if libraryImmersive {
                Capsule().fill(Color.primary.opacity(0.06))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            } else {
                Capsule().fill(Color(uiColor: .tertiarySystemFill)) // Yingxia .fill.tertiary (:249)
            }
        }
        .contentShape(Capsule())
    }

    /// An opened group's tile (MusicLibraryGroup.swift:
    /// 266-296): the icon with the count across from
    /// it, the place's name under them, fixed height
    /// 88 (tileHeight :231), padding 12, corner 16
    /// (:234) on .fill.quaternary. 沉浸 keeps the box
    /// and takes Coda's panel corner 20
    /// (Theme.Radius.panel, Theme.swift:50), the
    /// primary-0.06 surface (ButtonStyles.swift:286)
    /// with the 0.08 hairline (Cards.swift:24-25), and
    /// Coda's card title (.headline,
    /// Theme.Typography.cardTitle, Theme.swift:77).
    private func libraryTile(_ item: LibraryItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                libraryGlyph(item, size: 30)
                Spacer(minLength: 6)
                if let count = item.count, count > 0 {
                    Text(count, format: .number)
                        .font(.title3.weight(.bold)).monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 6)
            Text(item.title)
                .font(libraryImmersive ? .headline : .subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1).minimumScaleFactor(0.8)
            if let detail = item.detail {
                Text(detail)
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 88, maxHeight: 88, alignment: .topLeading)
        .background {
            if libraryImmersive {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .quaternarySystemFill)) // Yingxia .fill.quaternary (:289)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: libraryImmersive ? 20 : 16, style: .continuous))
    }

    /// Byte count in file style (Yingxia
    /// `DownloadFormat.size`, MusicLibraryGroup.swift:
    /// 123): same formatter as the downloads page, for
    /// the cached tile's detail line.
    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// The continue-playing card (spec §1): 67pt cover, three
    /// lines (theme-accent "Continue playing" / title .headline /
    /// "artist · source · stopped at mm:ss" .subheadline grey),
    /// theme-accent play.circle.fill on the right. Tap resumes
    /// the WHOLE saved queue (1.0.41, Yingxia
    /// `MusicContinueCard` + `MusicPlaybackSession.resume`):
    /// the stopped track at its saved position, then the rest
    /// of the queue. The middle subtitle segment is the queue's
    /// name (Yingxia `point.queue.source`) when the queue came
    /// from a named list, else the track's platform as before.
    @ViewBuilder
    private func continueCard(_ point: PlaybackResumePoint) -> some View {
        if let track = point.currentTrack {
            Button {
                viewModel.player.resumeFromPoint(point)
            } label: {
                HStack(spacing: 14) {
                    if let cover = track.coverURL {
                        CachedCoverImage(url: cover) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.2)
                        }
                        // Yingxia `MusicArtwork` (App/MusicMiniPlayer.swift:6-40):
                        // a cover's corner radius is `max(4, size * 0.12)` —
                        // 8.06 here, not 10.
                        .frame(width: 48 * 1.4, height: 48 * 1.4)
                        .clipShape(RoundedRectangle(cornerRadius: 48 * 1.4 * 0.12, style: .continuous))
                    } else {
                        Image(systemName: "music.note")
                            .frame(width: 48 * 1.4, height: 48 * 1.4)
                            .background(Color.secondary.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 48 * 1.4 * 0.12, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        // Yingxia `MusicContinueCard`: the caption and
                        // the play mark both take the theme accent
                        // (`Brand.accent`) — never a fixed purple, so
                        // the button follows the theme (Jack 2026-12-08:
                        // the play button was purple under every theme).
                        Text(L.string("home.resume"))
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(viewModel.settingsStore.settings.themeAccent)
                        Text(AlohaContentText.display(track.title))
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(AlohaContentText.display(track.displayArtist ?? L.string("player.unknownArtist"))) · \(AlohaContentText.display(point.source ?? sourceName(for: track))) · \(String(format: L.string("home.stoppedAt"), formatTrackDuration(point.position)))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 48 * 0.6))
                        .foregroundStyle(viewModel.settingsStore.settings.themeAccent)
                }
                .padding(14)
                .contentPanel(cornerRadius: 20)
            }
            .buttonStyle(.plain)
        }
    }

    /// "最近播放" title row with a Clear button. (1.0.66)
    /// Yingxia's home history: title row, each history row
    /// and the See All row, the title's `.padding(.bottom,
    /// 8)` travelling with it. (1.0.135) They now sit inside
    /// the one home block (`homeContent`), as Yingxia's sit
    /// inside `MusicHome` (`App/MusicView.swift:495-516`,
    /// HEAD 65973f8) — the 1.0.66 direct-children split is
    /// superseded by the whole-home single child, which
    /// cannot unload while the page shows. No scroll anchor
    /// (1.0.61/1.0.62 died in a timing race), no inset
    /// change, no tail filler.
    private var recentSectionHeader: some View {
        HStack {
            Text(L.string("history.title"))
                .font(.title2.bold())
            Spacer()
            Button(L.string("home.clear")) {
                Task { await viewModel.clearHistory() }
            }
            .buttonStyle(GlassButtonStyle())
        }
        .padding(.bottom, 8)
    }

    /// One history entry as a row: a collection row when the
    /// entry has a collection, a track row when it has a
    /// track. Rendered inside `homeContent` (1.0.135) — see
    /// `recentSectionHeader`.
    @ViewBuilder
    private func historyEntryRow(_ entry: PlaybackHistoryEntry) -> some View {
        // Yingxia `MusicHome` (`MusicView.swift:480-487`):
        // a history row is a collection row when the entry
        // has a collection, a track row when it has a
        // track. (1.0.53) Entries are keyed by `\.id`
        // (collection id, else track key): keying by the
        // track would collide on nil for collection entries.
        if let collection = entry.collection {
            NavigationLink(value: AlohaHomeRoute.collection(collection)) {
                HistoryCollectionRow(collection: collection)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    Task { await viewModel.toggleLike(collection: collection) }
                } label: {
                    Label(
                        L.string(viewModel.isLikedSync(collection: collection) ? "favorites.unlike" : "favorites.like"),
                        menuIcon: viewModel.isLikedSync(collection: collection) ? "heart.slash" : "heart")
                }
                Button(role: .destructive) {
                    Task { await viewModel.deleteHistoryEntry(entry) }
                } label: {
                    Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
                }
            }
        } else if let savedPlaylistID = entry.savedPlaylistID,
                  let playlist = viewModel.playlists.first(where: { $0.playlistId == savedPlaylistID }) {
            // (1.0.54, Task H) A saved list played from its
            // page: the row opens the saved list's own page
            // (`TrackListView`), never the catalog
            // collection page. A deleted list resolves to
            // nothing and renders no row.
            NavigationLink(value: AlohaHomeRoute.playlist(playlist)) {
                HistorySavedPlaylistRow(playlist: playlist, directory: viewModel.context.dataDirectory, revision: viewModel.artworkRevision)
            }
            .buttonStyle(.plain)
            .contextMenu {
                // No Like item: saved lists have no like
                // storage anywhere in the app (FavoritesStore
                // likes tracks + catalog collections only;
                // the My Playlists rows have no Like either)
                // — see 1.0.54 docs, Task H gap.
                Button {
                    viewModel.player.play(playlist: playlist, at: 0, savedPlaylist: playlist)
                } label: {
                    Label(L.string("collection.play"), menuIcon: "play.fill")
                }
                .disabled(playlist.tracks.isEmpty)
                Button(role: .destructive) {
                    Task { await viewModel.deleteHistoryEntry(entry) }
                } label: {
                    Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
                }
            }
        } else if let track = entry.track {
            // Yingxia `MusicTrackRow` (`App/MusicView.swift:580-584, 587-650`, HEAD 1e1ac37): the
            // home history rows are the shared row — cover, title, subtitle, version-tag `Pill`s,
            // activity mark, download slot, duration — with the tappable 17pt `MusicRowHeart`
            // beside it (`:582`, outline when unliked), NOT inside the row's button: a heart tap
            // likes without playing. The shared row bundles row + heart, so history passes
            // `showsFavoriteMark: false` (Yingxia's own option, `:560-562`) and puts the same
            // `MusicRowHeart` beside the button, exactly as Yingxia structures it. The button
            // form stays (1.0.56: the gesture form was the one deviation from Yingxia on this tap
            // path; Jack 2026-12-09 02:23 HST still saw a blank page on a song tap) — the row IS
            // a Button whose action plays the track (`store.music.play(track)`, `:501`).
            HStack(spacing: 4) {
                Button {
                    viewModel.playHistoryEntry(entry)
                } label: {
                    MusicTrackRow(track: track, viewModel: viewModel,
                                  showsFavoriteMark: false,
                                  downloadedMark: downloadsStore.tracks.contains { $0.id == track.videoId },
                                  liftCoverSource: miniBarStyle == .coda)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .alohaTrackRowMenu(TrackRowMenu(
                    viewModel: viewModel,
                    track: track,
                    play: { viewModel.playHistoryEntry(entry) },
                    removeFromHistory: {
                        Task { await viewModel.deleteHistoryEntry(entry) }
                    }
                )) { viewModel.playHistoryEntry(entry) }
                MusicRowHeart(track: track, viewModel: viewModel)
            }
        }
    }

    /// Yingxia `MusicHome` (App/MusicView.swift:417): the
    /// "See All" row shows when the history holds MORE than
    /// 20 — the total count, not the home list's own
    /// 20-entry cap (at exactly 20 there is nothing more
    /// to see).
    private var historySeeAllRow: some View {
        // (1.0.53, Bug 1) A plain NavigationLink, exactly
        // like Yingxia's See All, which is a `RouteLink`
        // (`App/MusicView.swift:489-500`) — `RouteLink` is
        // a `NavigationLink(value:)` on the stack's path
        // (`App/RootView.swift:781-801`). The old Button +
        // `.navigationDestination(isPresented:)` on this
        // same stack landed on the Now Playing page on
        // device: this stack mixes value-less
        // NavigationLinks (liked, downloads) with
        // `isPresented:` destinations, and mixing the two
        // is the known failure mode — a push can land
        // underneath the current page, and the visible
        // page is whatever was already on top. The
        // sibling NavigationLink rows always landed right.
        NavigationLink(value: AlohaHomeRoute.historyAll) {
            HStack(spacing: 14) {
                Text(L.string("home.viewAll"))
                    .font(.headline)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The home empty state: Yingxia `EmptyPage` (App/MusicView.swift:430-434
    /// + App/StateViews.swift:48-105, 144-168) — a `StateMessage` at
    /// page scale on the canvas, at least 420pt tall: the 96pt glass
    /// disc, the 24pt bold title, the 15pt message, the prominent
    /// Music Settings button with its icon. The copy keeps Aloha's
    /// name (Jack's override), not Yingxia's.
    /// No catalog content: no official source and no channel
    /// / YouTube plugin in use (LX/ext alone do not count). Then
    /// state prompts adding a source or plugin instead of
    /// searching (Jack 2026-12-12; Coda no-plugin copy shape,
    /// MusicAccountsSection).
    private var hasContentSource: Bool {
        viewModel.subscription.hasOfficialSource
            || AlohaChannelPlugin.anyAvailable
            || AlohaYouTubePlugin.isAvailable
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            StateArtDisc(
                symbol: hasContentSource ? "music.note" : "puzzlepiece.extension",
                size: 96,
                settings: viewModel.settingsStore.settings
            )
            .padding(.bottom, 20 * 0.35)
            VStack(spacing: 20 * 0.4) {
                Text(L.string(hasContentSource ? "home.emptyTitle" : "home.noSourceTitle"))
                    .font(.system(size: 24, weight: .bold))
                Text(L.string(hasContentSource ? "home.emptyBody" : "home.noSourceBody"))
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            if hasContentSource {
                Group {
                #if ALOHA_APP
                NavigationLink(value: AlohaHomeRoute.musicSettings) {
                    Label(L.string("home.musicSettings"), systemImage: "slider.horizontal.3")
                        .padding(.horizontal, 8)
                }
                #else
                Button {
                    settingsRoute = nil
                    AlohaPluginNavPathStore.shared.settingsStartsAtMusic = true
                    showSettings = true
                } label: {
                    Label(L.string("home.musicSettings"), systemImage: "slider.horizontal.3")
                        .padding(.horizontal, 8)
                }
                #endif
                }
                .buttonStyle(GlassButtonStyle(prominent: true, tint: viewModel.settingsStore.settings.themeAccent))
                .padding(.top, 20 * 0.35)
            } else {
                HStack(spacing: 12) {
                    emptyStateButton(route: .sources,
                                     title: L.string("settings.sourcesAccounts.title"),
                                     symbol: "antenna.radiowaves.left.and.right", prominent: true)
                    emptyStateButton(route: .plugins,
                                     title: L.string("home.installPlugin"),
                                     symbol: "puzzlepiece.extension", prominent: false)
                }
                .padding(.top, 20 * 0.35)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 420)
        .padding(16)
    }

    @ViewBuilder
    private func emptyStateButton(route: SettingsRoute, title: String,
                                  symbol: String, prominent: Bool) -> some View {
        Group {
        #if ALOHA_APP
        NavigationLink(value: AlohaHomeRoute.settings(route)) {
            Label(title, systemImage: symbol).padding(.horizontal, 8)
        }
        #else
        Button {
            settingsRoute = route
            showSettings = true
        } label: {
            Label(title, systemImage: symbol).padding(.horizontal, 8)
        }
        #endif
        }
        .buttonStyle(GlassButtonStyle(prominent: prominent,
                                      tint: viewModel.settingsStore.settings.themeAccent))
    }

    /// The shelf card's source name: YouTube / Spotify by brand
    /// name, sourced lists by their platform's localised name.
    private func sourceName(for track: PlaylistTrack) -> String {
        switch track.effectiveSource {
        case .youtube: return "YouTube"
        case .spotify: return "Spotify"
        case .qq: return L.platformName(.qq)
        case .netease: return L.platformName(.netease)
        case .kuwo: return L.platformName(.kuwo)
        case .migu: return L.platformName(.migu)
        case .ext: return L.platformName(.ext)
        }
    }
}

/// Shows `content` only while the search field is in use — Yingxia `WhileSearching`
/// (`App/MusicView.swift:10-25`, HEAD 1e1ac37): the state is read here, in a view inside the
/// page, because a view that applies `.searchable` itself never sees `isSearching` turn on.
/// The home's `.searchable` sits on the page's `Group`; this wrapper sits inside the page, so
/// it sees the field's focus. (1.0.98 G1: the chips used to show whenever the query was empty,
/// even with the field untouched.)
private struct WhileSearching<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.isSearching) private var isSearching

    var body: some View {
        if isSearching { content }
    }
}

// MARK: - My playlists (grid page)

/// The "我的歌单" page: a cover-card grid, not a list
/// (Jack 2026-12-16, screenshot of the music-library
/// playlist grid). Layout is Coda's `CardGrid`
/// (`DesignSystem/Cards.swift:138-165`): compact two
/// flexible columns, otherwise adaptive at exactly the
/// 178pt card size, column spacing 16, row spacing 24;
/// cards are Coda `PlaylistCoverCard` (`Cards.swift:61-76`)
/// over `CoverCardBody` (`Features/Home/HomeView.swift:299-368`):
/// square cover radius 22 with the song-count capsule
/// top-leading, title body medium over two reserved lines
/// under it. The New Playlist / import row and the empty
/// state stay Yingxia's (`MusicPlaylistViews.swift:94-120`,
/// `StateViews.swift:48-105`); tap and long-press behaviour
/// are unchanged from the list page.
struct MyPlaylistsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// The hosting stack's path, when the caller owns one
    /// (home / plugin More): a card tap appends the playlist
    /// as a value route (Coda Navigation.swift:195-203),
    /// so rotation / background return restore it. Callers
    /// without a path (app More stack) keep the
    /// `selectedPlaylist` presentation below.
    var path: Binding<NavigationPath>? = nil
    @State private var selectedPlaylist: SavedPlaylist?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    /// Merge (Jack 2026-12-22): signed-in platforms' own
    /// playlists join the local ones, deduped by title; a
    /// platform card opens that platform's playlist page.
    /// The liked list is not here — it is 我喜欢的歌曲.
    @State private var platformFavorites = AlohaPlatformFavorites()
    @State private var loadingPlatforms = false
    @State private var loadedOnce = false
    @State private var selectedPlatformPlaylist: AlohaLibraryEntry?

    private var platformPlaylists: [AlohaLibraryEntry] {
        let localKeys = Set(viewModel.playlists.flatMap {
            [AlohaPlatformFavoritesLoader.titleKey($0.title),
             AlohaPlatformFavoritesLoader.titleKey($0.displayTitle)]
        })
        return platformFavorites.ownPlaylists.filter {
            !localKeys.contains(
                AlohaPlatformFavoritesLoader.titleKey($0.playlist.title))
        }
    }

    /// Coda `CardGrid` compact rule (`Cards.swift:146-159`).
    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var gridCardWidth: CGFloat? { isCompact ? nil : 178 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Yingxia `MusicPlaylistsView`
                // (`App/MusicPlaylistViews.swift:161-175`): the
                // New Playlist button and the import link side
                // by side, spacing 12.
                HStack(spacing: 12) {
                    Button {
                        // The name is asked for at the root
                        // (`MusicPlaylistPrompt`), as before.
                        viewModel.playlistPrompt = MusicPlaylistPrompt(.create([], moveFrom: nil))
                    } label: {
                        ControlButtonLabel(title: L.string("search.newPlaylist"), systemImage: "plus")
                    }
                    .buttonStyle(GlassButtonStyle())
                    MusicImportPlaylistLink(viewModel: viewModel)
                }
                .fixedSize()
                .padding(.horizontal, 20)

                if viewModel.playlists.isEmpty && platformPlaylists.isEmpty {
                    if loadingPlatforms || !loadedOnce {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 300)
                    } else {
                    // Yingxia `EmptyResults`
                    // (App/StateViews.swift:48-105, 172-198):
                    // the 76pt glass disc, the 20pt semibold
                    // title, the 15pt message, 40pt of
                    // vertical room.
                    VStack(spacing: 16) {
                        StateArtDisc(
                            symbol: "music.note.list",
                            size: 76,
                            settings: viewModel.settingsStore.settings
                        )
                        .padding(.bottom, 16 * 0.35)
                        VStack(spacing: 16 * 0.4) {
                            Text(L.string("myplaylists.noPlaylists"))
                                .font(.system(size: 20, weight: .semibold))
                            Text(L.string("myplaylists.noPlaylistsMessage"))
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .padding(.horizontal, 16)
                    }
                } else {
                    // Coda `CardGrid` (`Cards.swift:151-165`)
                    // inside the library section page's
                    // content inset (`CollectionsView.swift:345-359`:
                    // grid padded by `Theme.Layout.contentInset`,
                    // 20 on phone).
                    LazyVGrid(columns: isCompact
                                ? [GridItem(.flexible(), spacing: 16, alignment: .top),
                                   GridItem(.flexible(), spacing: 16, alignment: .top)]
                                : [GridItem(.adaptive(minimum: 178, maximum: 178), spacing: 16, alignment: .top)],
                              alignment: .leading, spacing: 24) {
                        ForEach(viewModel.playlists) { playlist in
                            Button {
                                if let path {
                                    path.wrappedValue.append(AlohaHomeRoute.playlist(playlist))
                                } else {
                                    selectedPlaylist = playlist
                                }
                            } label: {
                                MyPlaylistGridCard(
                                    playlist: playlist,
                                    directory: viewModel.context.dataDirectory,
                                    revision: viewModel.artworkRevision,
                                    refreshing: viewModel.refreshingPlaylistId == playlist.playlistId,
                                    width: gridCardWidth)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if immersive {
                                    // Coda playlistMenu
                                    // (AggregateLibrarySections
                                    // .swift:305-329): 播放 /
                                    // 打开歌单 / Divider /
                                    // 重命名 / 删除歌单, icons
                                    // play / music.note.list /
                                    // pencil / trash. 刷新 is
                                    // Aloha's imported-playlist
                                    // action, kept between
                                    // rename and delete (Jack
                                    // 2026-12-22: 音乐库统一).
                                    Button {
                                        viewModel.player.play(playlist: playlist, at: 0, savedPlaylist: playlist)
                                    } label: {
                                        Label(L.string("coda.library.play"), menuIcon: "play")
                                    }
                                    .disabled(playlist.tracks.isEmpty)
                                    Button {
                                        if let path {
                                            path.wrappedValue.append(AlohaHomeRoute.playlist(playlist))
                                        } else {
                                            selectedPlaylist = playlist
                                        }
                                    } label: {
                                        Label(L.string("coda.library.open"), menuIcon: "music.note.list")
                                    }
                                    Divider()
                                    Button {
                                        viewModel.playlistPrompt = MusicPlaylistPrompt(.rename(playlist.playlistId))
                                    } label: {
                                        Label(L.string("coda.library.renameAction"), menuIcon: "pencil")
                                    }
                                    Button {
                                        Task { await viewModel.refresh(playlist) }
                                    } label: {
                                        Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
                                    }
                                    Button(role: .destructive) {
                                        viewModel.delete(playlist)
                                    } label: {
                                        Label(L.string("tracklist.deletePlaylist"), menuIcon: "trash")
                                    }
                                } else {
                                Button {
                                    viewModel.player.play(playlist: playlist, at: 0, savedPlaylist: playlist)
                                } label: {
                                    Label(L.string("collection.play"), menuIcon: "play.fill")
                                }
                                .disabled(playlist.tracks.isEmpty)
                                Button {
                                    viewModel.playlistPrompt = MusicPlaylistPrompt(.rename(playlist.playlistId))
                                } label: {
                                    Label(L.string("home.rename"), menuIcon: "pencil")
                                }
                                Button {
                                    Task { await viewModel.refresh(playlist) }
                                } label: {
                                    Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    viewModel.delete(playlist)
                                } label: {
                                    Label(L.string("tracklist.deletePlaylist"), menuIcon: "trash")
                                }
                                }
                            }
                        }
                        ForEach(platformPlaylists) { entry in
                            Button {
                                selectedPlatformPlaylist = entry
                            } label: {
                                PlatformPlaylistGridCard(entry: entry,
                                                         width: gridCardWidth)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                failureRows
            }
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .alohaPhoneCoverFlow(
            title: L.string("home.myPlaylists"),
            items: viewModel.playlists.map { playlist in
                AlohaCoverFlowItem(
                    id: playlist.playlistId,
                    coverURL: playlist.tracks.first?.coverURL,
                    title: playlist.displayTitle,
                    subtitle: String(format: L.string("home.tracksCount"),
                                     playlist.tracks.count))
            } + platformPlaylists.map { entry in
                AlohaCoverFlowItem(
                    id: "platform-playlist:" + entry.id,
                    coverURL: entry.playlist.coverURL,
                    title: entry.playlist.title,
                    subtitle: String(format: L.string("home.tracksCount"),
                                     entry.playlist.trackCount))
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: viewModel.player, current: .collections,
            isDetail: true, allowsEmpty: true,
            onPlay: { index in
                if viewModel.playlists.indices.contains(index) {
                    let playlist = viewModel.playlists[index]
                    viewModel.player.play(playlist: playlist, at: 0,
                                          savedPlaylist: playlist)
                } else if platformPlaylists.indices.contains(
                            index - viewModel.playlists.count) {
                    selectedPlatformPlaylist =
                        platformPlaylists[index - viewModel.playlists.count]
                }
            },
            onOpen: { index in
                if viewModel.playlists.indices.contains(index) {
                    let playlist = viewModel.playlists[index]
                    if let path {
                        path.wrappedValue.append(AlohaHomeRoute.playlist(playlist))
                    } else {
                        selectedPlaylist = playlist
                    }
                } else if platformPlaylists.indices.contains(
                            index - viewModel.playlists.count) {
                    selectedPlatformPlaylist =
                        platformPlaylists[index - viewModel.playlists.count]
                }
            })
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player, contentGap: 16)
        .navigationDestination(isPresented: Binding(
            get: { selectedPlaylist != nil },
            set: { if !$0 { selectedPlaylist = nil } }
        )) {
            if let playlist = selectedPlaylist {
                TrackListView(playlist: playlist, viewModel: viewModel)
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
            await loadPlatforms()
        }
        .alohaHomeDestinations(viewModel: viewModel, path: path)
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

    private func loadPlatforms() async {
        loadingPlatforms = true
        platformFavorites = await AlohaPlatformFavoritesLoader.load()
        loadingPlatforms = false
        loadedOnce = true
    }
}

/// A signed-in platform's own playlist card, the local
/// grid card's shape (`MyPlaylistGridCard` metrics).
private struct PlatformPlaylistGridCard: View {
    let entry: AlohaLibraryEntry
    var width: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        if let cover = entry.playlist.coverURL {
                            CachedCoverImage(url: cover) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Color.secondary.opacity(0.2)
                            }
                            .frame(width: proxy.size.width, height: proxy.size.width)
                            .clipped()
                        } else {
                            Image(systemName: "music.note.list")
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
                    HStack(spacing: 4) {
                        Image(systemName: "play.circle")
                        Text(String(format: L.string("coda.library.trackBadge"),
                                    entry.playlist.trackCount))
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
            Text(AlohaContentText.display(entry.playlist.title))
                .font(.body.weight(.medium))
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(entry.platform.descriptor.name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// One saved-playlist card in the grid: Coda
/// `PlaylistCoverCard` / `CoverCardBody` metrics
/// (`Cards.swift:61-76`, `HomeView.swift:322-368`) — cover
/// radius 22, hairline primary 0.08, count capsule
/// top-leading padded 8 (`CoverInfoBadge`,
/// `Components.swift:170-181`: icon + caption2 semibold,
/// white on black 0.45 capsule, here the screenshot's
/// play-circle), title body medium, two lines reserved.
/// The cover itself stays Yingxia's rule: the photo the
/// list was given, else the first song's cover
/// (`PlaylistArtwork`, `MusicPlaylistViews.swift:11-33`).
private struct MyPlaylistGridCard: View {
    let playlist: SavedPlaylist
    let directory: URL
    var revision = 0
    var refreshing = false
    /// nil fills the grid column (Coda compact `CardGrid`).
    var width: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        PlaylistArtwork(playlistId: playlist.playlistId, directory: directory,
                                        size: proxy.size.width, revision: revision) {
                            if let cover = playlist.tracks.first?.coverURL {
                                CachedCoverImage(url: cover) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Color.secondary.opacity(0.2)
                                }
                                .frame(width: proxy.size.width, height: proxy.size.width)
                                .clipped()
                            } else {
                                Image(systemName: "music.note.list")
                                    .font(.title)
                                    .foregroundStyle(.secondary)
                                    .frame(width: proxy.size.width, height: proxy.size.width)
                                    .background(Color.secondary.opacity(0.2))
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                )
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 4) {
                        Image(systemName: "play.circle")
                        Text(String(format: L.string("coda.library.trackBadge"),
                                    playlist.tracks.count))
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
                .overlay(alignment: .topTrailing) {
                    if refreshing {
                        AlohaLoadingMark(size: 28)
                            .padding(8)
                    }
                }
            Text(AlohaContentText.display(playlist.displayTitle))
                .font(.body.weight(.medium))
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
                .frame(maxWidth: width ?? .infinity, alignment: .leading)
        }
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - All recent plays

/// The full recent list (up to the store's 50), with per-entry
/// delete. Reached from the home "View all" row.
/// A history collection row, shared by the home history list and
/// the Recently Played page (Yingxia `MusicCollectionRow`,
/// `App/MusicView.swift:820-847`): a `RouteLink` to the collection
/// page, HStack gap 14, 48pt art (album `square.stack`, playlist
/// `music.note.list` when no cover), VStack spacing 3, title
/// `.headline` 1 line primary, details `.subheadline` secondary 1
/// line, chevron `.subheadline` semibold tertiary, row
/// `.padding(.vertical, 6)`. Details are Yingxia
/// `MusicCollectionRow.details()` (`MusicView.swift:863`):
/// subtitle · count · year · platform, joined \" · \".
private struct HistoryCollectionRow: View {
    let collection: MusicCollection

    var body: some View {
        HStack(spacing: 14) {
            if let url = collection.artworkURL {
                CachedCoverImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: collection.kind == .album ? "square.stack" : "music.note.list")
                    .frame(width: 48, height: 48)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(AlohaContentText.display(collection.title))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(Self.detailsText(collection))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        // Yingxia `MusicCollectionRow` (`MusicView.swift:838-868`): the link label carries
        // `.contentShape(Rectangle())`, so the whole row — including the Spacer gap — is the
        // link's hit area. Without it only the text and the chevron respond (Jack 2026-12-09
        // 02:23 HST: the blank middle of a collection row did not open it).
        .contentShape(Rectangle())
    }

    static func detailsText(_ collection: MusicCollection) -> String {
        var parts: [String] = []
        if let subtitle = collection.subtitle, !subtitle.isEmpty {
            parts.append(AlohaContentText.display(subtitle))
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
}

/// A saved-list row in Recently Played (1.0.54, Task H): the same
/// visible shape as Yingxia's `MusicCollectionRow` — 48pt art, title
/// `.headline`, details `.subheadline` secondary, chevron — because
/// that is what a playlist row looks like in Yingxia's history
/// (`MusicView.swift:480-487`). The list itself has no Yingxia
/// counterpart (Yingxia's history only knows catalog collections);
/// the row resolves the live saved list, so renames and syncs show
/// fresh. Tapping opens the saved list's own page (`TrackListView`),
/// never the catalog collection page.
private struct HistorySavedPlaylistRow: View {
    let playlist: SavedPlaylist
    let directory: URL
    var revision = 0

    var body: some View {
        HStack(spacing: 14) {
            // (1.0.99) Yingxia `PlaylistArtwork` (G1): the photo the list was given,
            // else the first song's cover, as before.
            PlaylistArtwork(playlistId: playlist.playlistId, directory: directory, size: 48, revision: revision) {
                if let cover = playlist.tracks.first?.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Image(systemName: "music.note.list")
                        .frame(width: 48, height: 48)
                        .background(Color.secondary.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(AlohaContentText.display(playlist.displayTitle))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(Self.detailsText(playlist))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        // Same as `HistoryCollectionRow` above (Yingxia `MusicCollectionRow`,
        // `MusicView.swift:838-868`): the label carries `.contentShape(Rectangle())`, so the
        // whole row — including the Spacer gap — is the link's hit area.
        .contentShape(Rectangle())
    }

    static func detailsText(_ playlist: SavedPlaylist) -> String {
        let source: String
        switch playlist.effectiveSource {
        case .youtube: source = "YouTube"
        case .spotify: source = "Spotify"
        case .qq: source = L.platformName(.qq)
        case .netease: source = L.platformName(.netease)
        case .kuwo: source = L.platformName(.kuwo)
        case .migu: source = L.platformName(.migu)
        case .ext: source = L.platformName(.ext)
        }
        return [String(format: L.string("home.tracksCount"), playlist.tracks.count), source]
            .joined(separator: " · ")
    }
}

struct HistoryAllView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// The downloads store is observed directly so a downloaded
    /// track's mark appears as soon as the download lands.
    @ObservedObject private var downloadsStore: DownloadsStore
    @State private var entries: [PlaybackHistoryEntry] = []

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
    }

    /// 沉浸: Coda 最近播放 (Jack 2026-12-19); 经典 keeps
    /// Yingxia's page below unchanged.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    @State private var filter = ""
    @State private var sortOrder: AlohaCollectionSort = .addedNewestFirst
    @State private var confirmsClear = false
    @State private var isLoaded = false
    /// Coda Recents split (LibraryPages.swift:65,
    /// SongCollectionSplitPage): immersive pad
    /// wide only; 默认 Yingxia untouched.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: immersive,
            width: AlohaDetailPageWidth.safeWidth(fallback: 0))
    }
    @Environment(\.alohaSplitColumns)
    private var splitColumns

    var body: some View {
        Group {
            if immersive {
                immersiveBody
            } else {
                classicBody
            }
        }
        // 经典: theme canvas (Yingxia `screenBackdrop`);
        // 沉浸: Coda artwork backdrop from the first recent
        // song (LibraryPages.swift:109
        // `musicLibraryArtworkBackground(records.first?.song.album.picUrl)`).
        .background {
            if !immersive { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        }
        .alohaYingxiaDetailCover(
            coverURL: entries.compactMap(\.track).first?.coverURL,
            enabled: immersive && !usesIPadSplit)
        .alohaDetailSearchDrawer(
            filter: $filter,
            enabled: immersive && !usesIPadSplit)
        // Yingxia `MusicRecentlyPlayedView` (App/MusicView.swift:1214):
        // the page is titled "Recently Played", the same as the home
        // section — not "全部最近播放".
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPhoneCoverFlow(
            title: L.string("history.title"),
            items: entries.compactMap(\.track).enumerated().map { index, track in
                AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                   coverURL: track.coverURLString.flatMap(URL.init(string:)),
                                   title: track.title, subtitle: track.displayArtist ?? "")
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: viewModel.player, current: .recents,
            isSongList: true,
            // Empty/loading history is still the
            // landscape row page (empty state), like
            // 音乐库: without this the portrait page
            // showed until entries loaded, then the
            // row replaced it — the flash (Jack
            // 2026-12-14).
            allowsEmpty: true,
            onPlay: { index in
                let trackEntries = entries.filter { $0.track != nil }
                if trackEntries.indices.contains(index) {
                    viewModel.playHistoryEntry(trackEntries[index])
                }
            })
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        // (1.0.57) ScrollView page, so contentGap 0 — the `.padding(16)` above is the
        // gap (1.0.54 rule: List pages pass 16, ScrollView pages 0). Header to first
        // row is now 8 + 2 + 6 = 16pt, exactly Yingxia's (the List's 1pt row insets
        // had made it 17pt).
        .alohaPlayerInset(player: viewModel.player)
        .alohaHomeDestinations(viewModel: viewModel)
        .task {
            entries = await viewModel.loadAllHistory()
            isLoaded = true
        }
        // Coda clear confirm (LibraryPages.swift:116-120).
        .alert(L.string("coda.recents.clearTitle"), isPresented: $confirmsClear) {
            Button(L.string("home.clear"), role: .destructive) {
                Task {
                    await viewModel.clearHistory()
                    entries = await viewModel.loadAllHistory()
                }
            }
            Button(L.string("home.renameCancel"), role: .cancel) {}
        } message: {
            Text(L.string("coda.recents.clearMessage"))
        }
    }

    /// 经典: Yingxia `MusicRecentlyPlayedView` page,
    /// unchanged.
    private var classicBody: some View {
        // (1.0.57) Yingxia `MusicRecentlyPlayedView`
        // (`App/MusicView.swift:1214-1244`, HEAD 3744f16): the page
        // is a ScrollView + LazyVStack on the canvas, not a List —
        // the List's scroll handling on safe-area change is the one
        // container-level difference from Yingxia on this page
        // (Jack 2026-12-09 03:01 HST: tapping a song here pushed
        // the content off-screen; a swipe brought it back). Same
        // rows, same header, same strip inset.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                // Yingxia `MusicRecentlyPlayedView`
                // (`App/MusicView.swift:1218-1223`): the page repeats
                // the home header — "Recently Played" with a Clear
                // button — above the same rows.
                HStack {
                    Text(L.string("history.title"))
                        .font(.title2.bold())
                    Spacer()
                    Button(L.string("home.clear")) {
                        Task {
                            await viewModel.clearHistory()
                            entries = await viewModel.loadAllHistory()
                        }
                    }
                    .buttonStyle(GlassButtonStyle())
                }
                .padding(.bottom, 8)
            if entries.isEmpty {
                // Yingxia `EmptyResults` (App/StateViews.swift:171-198):
                // themed disc + title + message; history had only
                // the header when empty (sibling audit 2026-12-11).
                emptyState(symbol: "clock.arrow.circlepath",
                           title: L.string("history.empty"),
                           message: L.string("history.emptyMessage"),
                           settings: viewModel.settingsStore.settings)
            }
            ForEach(entries, id: \.id) { entry in
                // Yingxia `MusicRecentlyPlayedView`
                // (`MusicView.swift:1488+`): a row is a collection
                // row when the entry has a collection, a track row
                // when it has a track — the same branch as the home
                // history list (`MusicView.swift:480-487`). (1.0.53)
                // Entries are keyed by `\.id`, not `\.track`:
                // collection entries have no track.
                if let collection = entry.collection {
                    NavigationLink(value: AlohaHomeRoute.collection(collection)) {
                        HistoryCollectionRow(collection: collection)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            Task { await viewModel.toggleLike(collection: collection) }
                        } label: {
                            Label(
                                L.string(viewModel.isLikedSync(collection: collection) ? "favorites.unlike" : "favorites.like"),
                                menuIcon: viewModel.isLikedSync(collection: collection) ? "heart.slash" : "heart")
                        }
                        Button(role: .destructive) {
                            Task {
                                await viewModel.deleteHistoryEntry(entry)
                                entries = await viewModel.loadAllHistory()
                            }
                        } label: {
                            Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
                        }
                    }
                } else if let savedPlaylistID = entry.savedPlaylistID,
                          let playlist = viewModel.playlists.first(where: { $0.playlistId == savedPlaylistID }) {
                    // (1.0.54, Task H) Same as the home list: opens
                    // the saved list's own page.
                    NavigationLink(value: AlohaHomeRoute.playlist(playlist)) {
                        HistorySavedPlaylistRow(playlist: playlist, directory: viewModel.context.dataDirectory, revision: viewModel.artworkRevision)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            viewModel.player.play(playlist: playlist, at: 0, savedPlaylist: playlist)
                        } label: {
                            Label(L.string("collection.play"), menuIcon: "play.fill")
                        }
                        .disabled(playlist.tracks.isEmpty)
                        Button(role: .destructive) {
                            Task {
                                await viewModel.deleteHistoryEntry(entry)
                                entries = await viewModel.loadAllHistory()
                            }
                        } label: {
                            Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
                        }
                    }
                } else if let track = entry.track {
                // (1.0.98 G13, same as the home history rows above)
                // Yingxia `MusicTrackRow` (`App/MusicView.swift:580-584,
                // 587-650`, HEAD 1e1ac37): the See All rows are the
                // shared row — cover, title, subtitle, version-tag
                // `Pill`s, activity mark, download slot, duration —
                // with the tappable 17pt `MusicRowHeart` beside it
                // (`:582`, outline when unliked), NOT inside the
                // row's button: a heart tap likes without playing.
                // The button form stays (1.0.56) — the row IS a
                // Button whose action plays the track.
                HStack(spacing: 4) {
                    Button {
                        viewModel.playHistoryEntry(entry)
                    } label: {
                        MusicTrackRow(track: track, viewModel: viewModel,
                                      showsFavoriteMark: false,
                                      downloadedMark: downloadsStore.tracks.contains { $0.id == track.videoId },
                                      liftCoverSource: miniBarStyle == .coda)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .alohaTrackRowMenu(TrackRowMenu(
                        viewModel: viewModel,
                        track: track,
                        play: { viewModel.playHistoryEntry(entry) },
                        removeFromHistory: {
                            Task {
                                await viewModel.deleteHistoryEntry(entry)
                                entries = await viewModel.loadAllHistory()
                            }
                        }
                    )) { viewModel.playHistoryEntry(entry) }
                    MusicRowHeart(track: track, viewModel: viewModel)
                }
                }
            }
            // (1.0.47) Yingxia's row rhythm
            // (`MusicView.swift:387,521`): 2pt between rows, 6pt
            // above and below an unnumbered row, so cover to cover
            // is 6 + 2 + 6 = 14pt — the LazyVStack spacing (2, Yingxia
            // `MusicLayout.rowSpacing`, `MusicView.swift:422`) plus
            // each row's own `.padding(.vertical, 6)`.
            }
            // Yingxia `pageContainer` (`App/GlassKit.swift:735-740`):
            // 16pt gutter on all sides, content at most 1240pt.
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: 沉浸 (Coda RecentsView, LibraryPages.swift:5-125)

    /// Coda `displayedRecords` (LibraryPages.swift:49-53):
    /// sort, then the header search narrows title / artist /
    /// album (MusicLibrarySort.tracks, TrackListScrollView
    /// .swift:743-758). Aloha entries also carry collections
    /// and saved lists (Yingxia history kinds Coda's local
    /// history has no counterpart for); they filter/sort by
    /// their title/subtitle and keep their rows below.
    private var displayedEntries: [PlaybackHistoryEntry] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty ? entries : entries.filter { entry in
            entryTitle(entry).localizedCaseInsensitiveContains(query)
                || entrySubtitle(entry).localizedCaseInsensitiveContains(query)
                || (entry.track?.album ?? "").localizedCaseInsensitiveContains(query)
        }
        switch sortOrder {
        case .addedNewestFirst:
            return filtered
        case .addedOldestFirst:
            return Array(filtered.reversed())
        case .songName, .albumName, .artistName:
            let key: (PlaybackHistoryEntry) -> String = { entry in
                switch sortOrder {
                case .songName: return entryTitle(entry)
                case .albumName: return entry.track?.album ?? ""
                default: return entrySubtitle(entry)
                }
            }
            return filtered.enumerated().sorted {
                let order = key($0.element).localizedStandardCompare(key($1.element))
                return order == .orderedSame ? $0.offset < $1.offset : order == .orderedAscending
            }.map(\.element)
        }
    }

    private var displayedTracks: [PlaylistTrack] {
        displayedEntries.compactMap(\.track)
    }

    private func entryTitle(_ entry: PlaybackHistoryEntry) -> String {
        if let track = entry.track { return track.title }
        if let collection = entry.collection { return collection.title }
        if let id = entry.savedPlaylistID,
           let playlist = viewModel.playlists.first(where: { $0.playlistId == id }) {
            return playlist.displayTitle
        }
        return ""
    }

    private func entrySubtitle(_ entry: PlaybackHistoryEntry) -> String {
        if let track = entry.track { return track.displayArtist ?? "" }
        return entry.collection?.subtitle ?? ""
    }

    /// Coda header play / row tap queues the displayed list
    /// (LibraryPages.swift:74-76, MusicTrackPanel context
    /// .recents :98-104); classic keeps one-track play.
    private var displayedPlaylist: SavedPlaylist {
        let tracks = displayedTracks
        return SavedPlaylist(
            playlistId: "history",
            title: L.string("history.title"),
            sourceInput: "",
            isComplete: true,
            tracks: tracks,
            source: tracks.first?.source
        )
    }

    /// AlbumPlay pause detection (Jack 2026-12-20): the
    /// capsule shows Pause only while this exact list is
    /// the queue and playing.
    private var isThisListQueue: Bool {
        viewModel.player.isCurrentQueue(
            trackIDs: displayedTracks.map(\.videoId))
    }

    private func playDisplayed(from index: Int) {
        guard displayedTracks.indices.contains(index) else { return }
        viewModel.player.play(playlist: displayedPlaylist, at: index)
    }

    /// Shuffle round button left of Play (Jack 2026-12-20,
    /// recents only): whole list shuffled, first random.
    private func playShuffledDisplayed() {
        guard !displayedTracks.isEmpty else { return }
        viewModel.player.playShuffled(playlist: displayedPlaylist)
    }

    @ViewBuilder
    private var immersiveBody: some View {
        if usesIPadSplit {
            AlohaCodaIPadSplitPage {
                immersiveHeader
            } content: {
                immersiveContent
            }
        } else {
        // SongCollectionSplitPage phone form
        // (SongCollectionSplitPage.swift:55-65): one scroll,
        // header above the tracks.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                immersiveHeader
                    .padding(.bottom, 12)
                immersiveContent
            }
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        }
    }

    /// Coda MusicLibraryHeader for recents
    /// (LibraryPages.swift:70-76, TrackListScrollView
    /// .swift:574-610): search capsule （搜索歌曲）, hero
    /// artwork = first song's cover with the clock.fill
    /// overlay (:425-437), title 最近播放， subtitle 我的音乐
    /// (no single account nickname on the host page, Coda's
    /// fallback), metadata "N 首歌曲 · 本地", play capsule,
    /// … menu = 排序方式 + 清空播放记录 (:642-659). No star
    /// (showsSaveButton: false, :614-617), no history-source
    /// switcher: Aloha has no platform recent-plays feed,
    /// only this device's history (gap, no fake menu).
    private var immersiveHeader: some View {
        AlohaCodaCollectionHeader(
            artwork: AnyView(immersiveArtwork),
            title: L.string("history.title"),
            subtitle: L.string("plugin.cap.library"),
            metadata: String(format: L.string("coda.songCount"),
                             entries.compactMap(\.track).count)
                + " · " + L.string("coda.recents.local"),
            filter: $filter,
            searchPlaceholderKey: "tracklist.searchSongs",
            searchDisabled: !isLoaded,
            canPlay: !displayedTracks.isEmpty,
            showsPause: isThisListQueue && viewModel.player.isPlaying,
            onPlay: {
                if isThisListQueue {
                    viewModel.player.togglePlayPause()
                } else {
                    playDisplayed(from: 0)
                }
            },
            leadingIcon: "shuffle",
            leadingAccessibilityLabel: L.string("collection.shuffle"),
            leadingDisabled: displayedTracks.isEmpty,
            onLeading: { playShuffledDisplayed() },
            accent: .primary,
            yingxiaCover: true,
            isLoading: !isLoaded && entries.isEmpty
        ) {
            AlohaCollectionSortMenu(sort: $sortOrder)
            if !entries.isEmpty {
                Button(role: .destructive) {
                    confirmsClear = true
                } label: {
                    Label(L.string("coda.recents.clear"), menuIcon: "trash")
                }
            }
        }
    }

    /// First cover + clock overlay (TrackListScrollView
    /// .swift:425-437: black 0.18, clock.fill 44pt,
    /// white 0.6).
    private var immersiveArtwork: some View {
        ZStack {
            if let url = entries.compactMap(\.track).first?.coverURL {
                CachedCoverImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
            } else {
                Color.secondary.opacity(0.2)
            }
            Color.black.opacity(0.18)
            Image(systemName: "clock.fill")
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    @ViewBuilder
    private var immersiveContent: some View {
        if !isLoaded && entries.isEmpty {
            // Coda MusicLibraryLoadingView skeleton rows
            // (LibraryPages.swift:79-80, TrackListScrollView
            // .swift:64-147), theme-tinted per Aloha premise.
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { _ in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(viewModel.settingsStore.settings.themeAccent.opacity(0.16))
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(viewModel.settingsStore.settings.themeAccent.opacity(0.16))
                                .frame(width: 160, height: 14)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(viewModel.settingsStore.settings.themeAccent.opacity(0.10))
                                .frame(width: 100, height: 12)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 64)
                }
            }
            .padding(.horizontal, 8)
            .accessibilityHidden(true)
        } else if entries.isEmpty {
            // Coda EmptyStateView (LibraryPages.swift:89-91,
            // Cards.swift:195-217).
            immersiveEmptyState(icon: "clock",
                                title: L.string("coda.recents.empty"),
                                subtitle: nil, minHeight: 300)
        } else if displayedEntries.isEmpty {
            immersiveEmptyState(icon: "magnifyingglass",
                                title: L.string("coda.noMatchingSongs"),
                                subtitle: L.string("coda.noMatchingSongsHint"),
                                minHeight: 180)
        } else {
            // MusicTrackPanel rows (LibraryPages.swift:98-104,
            // TrackListScrollView.swift:161-217): likedMusic
            // row 64 / cover 48, no like button; panel inset
            // trackListInset = contentInset 20 - row inset 12
            // = 8 (Theme.swift:97-115).
            AlohaSplitSongGrid(count: displayedEntries.count) { index in
                immersiveRow(
                    displayedEntries[index],
                    isLast: index + splitColumns
                        >= displayedEntries.count)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func immersiveEmptyState(icon: String, title: String,
                                     subtitle: String?, minHeight: CGFloat) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            VStack(spacing: 8) {
                Text(title).font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
    }

    @ViewBuilder
    private func immersiveRow(_ entry: PlaybackHistoryEntry, isLast: Bool) -> some View {
        if let collection = entry.collection {
            NavigationLink(value: AlohaHomeRoute.collection(collection)) {
                HistoryCollectionRow(collection: collection)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    Task { await viewModel.toggleLike(collection: collection) }
                } label: {
                    Label(
                        L.string(viewModel.isLikedSync(collection: collection) ? "favorites.unlike" : "favorites.like"),
                        menuIcon: viewModel.isLikedSync(collection: collection) ? "heart.slash" : "heart")
                }
                Button(role: .destructive) {
                    Task {
                        await viewModel.deleteHistoryEntry(entry)
                        entries = await viewModel.loadAllHistory()
                    }
                } label: {
                    Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
                }
            }
        } else if let savedPlaylistID = entry.savedPlaylistID,
                  let playlist = viewModel.playlists.first(where: { $0.playlistId == savedPlaylistID }) {
            NavigationLink(value: AlohaHomeRoute.playlist(playlist)) {
                HistorySavedPlaylistRow(playlist: playlist, directory: viewModel.context.dataDirectory, revision: viewModel.artworkRevision)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    viewModel.player.play(playlist: playlist, at: 0, savedPlaylist: playlist)
                } label: {
                    Label(L.string("collection.play"), menuIcon: "play.fill")
                }
                .disabled(playlist.tracks.isEmpty)
                Button(role: .destructive) {
                    Task {
                        await viewModel.deleteHistoryEntry(entry)
                        entries = await viewModel.loadAllHistory()
                    }
                } label: {
                    Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
                }
            }
        } else if let track = entry.track {
            Button {
                if let start = displayedTracks.firstIndex(where: { $0.id == track.id }) {
                    playDisplayed(from: start)
                }
            } label: {
                MusicTrackRow(track: track, viewModel: viewModel,
                              showsFavoriteMark: false,
                              downloadedMark: downloadsStore.tracks.contains { $0.id == track.videoId },
                              codaDetail: true,
                              codaDivider: !isLast,
                              // Coda local recents mark
                              // each song's platform
                              // (LibraryPages.swift:55-61,105).
                              codaPlatformMark: true)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .alohaTrackRowMenu(TrackRowMenu(
                viewModel: viewModel,
                track: track,
                play: {
                    if let start = displayedTracks.firstIndex(where: { $0.id == track.id }) {
                        playDisplayed(from: start)
                    }
                },
                removeFromHistory: {
                    Task {
                        await viewModel.deleteHistoryEntry(entry)
                        entries = await viewModel.loadAllHistory()
                    }
                }
            )) {
                if let start = displayedTracks.firstIndex(where: { $0.id == track.id }) {
                    playDisplayed(from: start)
                }
            }
        }
    }
}

// MARK: - Duration formatting (shared by the home rows)

/// Yingxia `MusicTime.text` (App/MusicPlayerViews.swift:57-62):
/// "m:ss", the minutes running past 59 — no hour part —
/// and "--:--" when the value is not finite.
func formatTrackDuration(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "--:--" }
    let total = Int(max(0, seconds).rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}

/// Yingxia `MusicActivityMark` (App/MusicPlayerViews.swift:45-58):
/// busy → spinner, playing → waveform in the theme accent,
/// failed → amber exclamation mark, else the paused speaker;
/// in a fixed 24×24 square, so the row never shifts as the
/// mark changes. The waveform animates (`variableColor`).
private struct RowActivityMark: View {
    let player: PlayerViewModel
    let accent: Color

    var body: some View {
        Group {
            if player.isResolving {
                AlohaLoadingMark(size: 20, color: accent)
            } else if player.isPlaying {
                Image(systemName: "waveform")
                    .foregroundStyle(accent)
                    .symbolEffect(.variableColor.iterative)
            } else if player.errorKey != nil {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(player.themeAmber)
            } else {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 24, height: 24)
    }
}

/// Yingxia `MusicTrackRow`'s download slot
/// (App/MusicView.swift:498-503, App/DownloadsView.swift:1468-1482):
/// the slot is always reserved (`DownloadState.size * 1.2` —
/// 13 * 1.2 on iOS, where `DownloadMetrics.thumb` is 46, so
/// `DownloadState.size` is 13, not 24), and a finished download
/// shows the accent `arrow.down.circle.fill`. This plugin's store
/// holds finished files only, so there is no in-progress state.
private struct RowDownloadMark: View {
    let downloaded: Bool
    let accent: Color

    var body: some View {
        Group {
            if downloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
                    .accessibilityLabel(L.string("downloads.cached"))
            }
        }
        .frame(width: 13 * 1.2)
    }
}

private extension View {
    func alohaTrackRowMenu(_ menu: TrackRowMenu,
                           primary: @escaping () -> Void) -> some View {
        // The fallback is built only when there is no spec
        // (Jack 2026-12-31: an added YouTube public
        // playlist scrolled 一卡一卡): building it
        // unconditionally constructed the whole Yingxia
        // menu tree -- two isLikedSync scans of the liked
        // list included -- for every row of a long list,
        // then threw it away in 沉浸, where the spec
        // menu is the one that shows.
        let spec = menu.songMenuSpec
        return alohaSongMenu(spec: spec, primary: primary,
                             fallback: spec == nil
                                 ? menu.fallbackMenu : nil)
    }
}

/// Yingxia `MusicTrackRow`'s context menu
/// (App/MusicView.swift:536-556), in its order: like, play next,
/// add to up next, add to playlist, go to artist, go to album,
/// play MV, download, then the destructive remove — from recent
/// plays, or from the playlist. Export is left out on purpose:
/// Yingxia only passes it on the downloads page. Play MV follows
/// the search page's rule (the player only plays the MV of the
/// current track, so a non-playing row starts playing first and
/// its MV opens once the track is current).
private struct TrackRowMenu: View {
    let viewModel: AlohaViewModel
    let track: PlaylistTrack
    /// Play this track, in its own list.
    let play: () -> Void
    var removeFromHistory: (() -> Void)?
    var removeFromPlaylist: (() -> Void)?
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda

    /// Apple preview-card spec in 沉浸, nil in 默认
    /// (Yingxia menu as fallback, Jack 2026-12-24).
    var songMenuSpec: AlohaSongMenuSpec? {
        miniBarStyle == .coda
            ? AlohaHostSongMenu(track: track, viewModel: viewModel,
                                play: play,
                                removeFromHistory: removeFromHistory,
                                removeFromPlaylist: removeFromPlaylist).spec
            : nil
    }
    var fallbackMenu: AnyView { AnyView(yingxiaMenu) }

    var body: some View {
        // 沉浸: the Coda song menu, removes in Coda's
        // position; 默认: Yingxia's menu below, untouched
        // (Jack 2026-12-22).
        if miniBarStyle == .coda {
            AlohaHostSongMenu(track: track, viewModel: viewModel,
                              play: play,
                              removeFromHistory: removeFromHistory,
                              removeFromPlaylist: removeFromPlaylist)
        } else {
            yingxiaMenu
        }
    }

    @ViewBuilder
    private var yingxiaMenu: some View {
        Button {
            Task { await viewModel.toggleLike(track: track) }
        } label: {
            Label(
                L.string(viewModel.isLikedSync(track: track) ? "favorites.unlike" : "favorites.like"),
                menuIcon: viewModel.isLikedSync(track: track) ? "heart.slash" : "heart")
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
            viewModel.addToPlaylistTrack = track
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
        Button {
            playMusicVideo()
        } label: {
            Label(L.string("search.playMV"), menuIcon: "music.note.tv")
        }
        Divider()
        Button {
            Task { await viewModel.player.download(track: track) }
        } label: {
            Label(L.string("search.download"), menuIcon: "arrow.down.to.line")
        }
        if let removeFromHistory {
            Divider()
            Button(role: .destructive, action: removeFromHistory) {
                Label(L.string("history.removeFromHistory"), menuIcon: "minus.circle")
            }
        }
        if let removeFromPlaylist {
            Divider()
            Button(role: .destructive, action: removeFromPlaylist) {
                Label(L.string("tracklist.removeFromPlaylist"), menuIcon: "minus.circle")
            }
        }
    }

    private func playMusicVideo() {
        let player = viewModel.player
        if player.currentTrack?.videoId == track.videoId {
            player.openMusicVideo()
            return
        }
        play()
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            if player.currentTrack?.videoId == track.videoId {
                player.openMusicVideo()
            }
        }
    }
}

/// Yingxia `StateArt` (App/StateViews.swift:33-45): a symbol on a
/// Liquid Glass disc. `size` is the page scale (96) or the
/// section scale (76) — `StateMessage.art`
/// (StateViews.swift:68-80). Jack's override (2026-12-11):
/// ink and disc tint are the colour theme's accent (tint at
/// 0.08), not Yingxia `StateTone.neutral`'s fixed blue ink /
/// `Brand.cyan` tint (App/StateViews.swift:15-27) — same rule
/// as the shared `emptyState` in FavoritesView.swift.
private struct StateArtDisc: View {
    let symbol: String
    let size: CGFloat
    let settings: PluginSettings

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(settings.themeAccent)
            .frame(width: size, height: size)
            .glassSurface(.regular.tint(settings.themeAccent.opacity(0.08)), in: Circle())
            .accessibilityHidden(true)
    }
}

// MARK: - Track list

struct TrackListView: View {
    let playlist: SavedPlaylist
    @ObservedObject var viewModel: AlohaViewModel
    /// The player is read directly, like in the home view: the
    /// playing indicator (waveform / resolving spinner) must update
    /// when the player changes, not only when the list re-renders.
    /// (1.0.45) Plain `let`: the player is `@Observable` now, so
    /// reads in `body` track without `@ObservedObject`.
    private let player: PlayerViewModel
    /// The downloads store is observed directly so a downloaded
    /// track's mark appears as soon as the download lands.
    @ObservedObject private var downloadsStore: DownloadsStore
    /// Several songs at once (G3, Yingxia `MusicPlaylistView.picker`,
    /// `MusicPlaylistViews.swift:224-231`, HEAD 1e1ac37): the shared
    /// `MusicSongPicker` in the `.playlist` context, so picked songs
    /// can be added, moved, queued, liked or removed together.
    @State private var picker: MusicSongPicker
    /// Delete confirmation (G4, Yingxia `MusicPlaylistView`, `:296-304`).
    @State private var deleting = false
    /// The playlist's own photo (G1, Yingxia #3552): asked for here,
    /// redrawn by bumping `artworkRevision`.
    @State private var choosingPhoto = false
    @State private var artworkRevision = 0
    @State private var pickedPhoto: PhotosPickerItem?
    /// Narrows a long playlist by title, artist or album
    /// (1.0.116, Yingxia `MusicPlaylistView.filter`,
    /// `App/MusicPlaylistViews.swift:235-237`, HEAD c54e6c7,
    /// #5795), as Liked Songs does.
    @State private var filter = ""
    /// 沉浸 … menu sort (Coda PlaylistTrackSort.swift:
    /// 3-9); classic keeps the saved order.
    @State private var sortOrder: AlohaCollectionSort = .addedNewestFirst
    @State private var confirmsRemoveDownloads = false
    @Environment(\.dismiss) private var dismiss
    /// 沉浸: Coda playlist interface (Jack 2026-12-16);
    /// 经典 keeps Yingxia's playlist page.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    /// Coda own-playlist split (PlaylistDetail
    /// View.swift:201): immersive pad wide only;
    /// 默认 List/Yingxia untouched.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: immersive,
            width: AlohaDetailPageWidth.safeWidth(fallback: 0))
    }
    @Environment(\.alohaSplitColumns)
    private var splitColumns

    init(playlist: SavedPlaylist, viewModel: AlohaViewModel) {
        self.playlist = playlist
        self.viewModel = viewModel
        self.player = viewModel.player
        _downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
        _picker = State(initialValue: MusicSongPicker(.playlist(playlist.playlistId)))
    }

    /// The list as saved right now: after a background sync the
    /// view model's copy is the fresh one, while the `playlist`
    /// this view was created with is the old snapshot.
    private var currentPlaylist: SavedPlaylist {
        viewModel.playlists.first(where: { $0.playlistId == playlist.playlistId }) ?? playlist
    }

    /// 沉浸 queue order: Coda orderedTracks =
    /// sortOrder.sorted(tracks) (PlaylistContent.swift:
    /// 9-14), unfiltered; classic is the saved order.
    private var orderedTracks: [PlaylistTrack] {
        immersive ? sortOrder.sorted(currentPlaylist.tracks)
            : currentPlaylist.tracks
    }

    /// The songs the filter leaves showing (1.0.116, Yingxia
    /// `shown`, `App/MusicPlaylistViews.swift:255-256`): every
    /// word of the query must appear in the title, the album or
    /// the artist (Yingxia `MusicTrack.matches`,
    /// `Sources/TVCore/MusicModels.swift:94-100`), spelled with
    /// the same normalising the liked page uses.
    private var shownTracks: [PlaylistTrack] {
        let tracks = orderedTracks
        let text = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return tracks }
        let words = SourcedSearch.normalize(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return tracks }
        return tracks.filter { track in
            let haystack = [
                SourcedSearch.normalize(track.title),
                track.album.map { SourcedSearch.normalize($0) } ?? "",
                track.artist.map { SourcedSearch.normalize($0) } ?? "",
            ].joined(separator: " ")
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    var body: some View {
        // Split into one section per computed view (Build #263:
        // one giant List expression is the shape that made the
        // compiler give up type-checking `homeSections`).
        // Shown songs computed once per body pass: the
        // sections, Cover Flow items and picker bar each
        // re-derived them before, and on a long added
        // YouTube playlist that repeated work landed in
        // scroll frames (Jack 2026-12-31 一卡一卡).
        let shown = shownTracks
        Group {
        if usesIPadSplit {
            AlohaCodaIPadSplitPage {
                codaHeader
            } content: {
                splitContent(shown)
            }
        } else {
        List {
            if immersive {
                codaHeaderSection
            } else {
                artworkSection
                playlistHeaderSection
            }
            noteSections
            emptyStateSection(shown)
            tracksSection(shown)
        }
        // The theme canvas (1.0.39, Yingxia `screenBackdrop`):
        // this page never had one — a bare List, so it drew the
        // system grouped background with the tracks in a white
        // inset card and showed no theme at all, while the
        // other pages showed the canvas (Jack 2026-12-08 15:39
        // HST). The frame is Yingxia's `screenBackdrop`
        // itself, which sizes the canvas to the whole page.
        // The rows are cleared on each row / ForEach, not on
        // the List or the Section: a List-level
        // `.listRowBackground` never reaches the rows, and a
        // Section-level one was rejected by CI plugin-ios
        // (Build #255, fixed 1.0.40). Yingxia's equivalent
        // track-list page is its collection page, a ScrollView
        // + LazyVStack on the canvas (`MusicCollectionView`,
        // MusicView.swift:854), rows with no separators.
        }
        }
        .listStyle(.plain)
        // (1.0.47) Yingxia's sections sit 2pt apart
        // (`MusicLayout.rowSpacing`, `MusicView.swift:387`): the
        // List default put ~37pt between the header section and
        // the first track. With the header's 20pt bottom padding,
        // the 2pt section spacing and the first row's 1pt top
        // inset, header to first row is 20 + 2 + 1 + 6 = 29pt
        // (Yingxia: 20 + 2 + 6 = 28pt).
        .listSectionSpacing(2)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !immersive { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        }
        .alohaYingxiaDetailCover(
            coverURL: currentPlaylist.tracks.first?.coverURL,
            enabled: immersive && !usesIPadSplit)
        .alohaDetailSearchDrawer(
            filter: $filter,
            enabled: immersive && !usesIPadSplit)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: viewModel.player, contentGap: 16)
        // 沉浸 landscape Cover Flow (Coda PlaylistDetail
        // View.swift:142: a playlist detail publishes
        // its songs unconditionally; PhoneCoverFlow
        // .swift:157-176 a detail row whatever tab
        // pushed it) — an own/favourited playlist's page
        // never published, so landscape inside it had
        // no Cover Flow (Jack 2026-12-14). The row is
        // the shown (filtered) songs; a tap plays the
        // whole playlist from that song, as the row
        // tap does (tracksSection).
        .alohaPhoneCoverFlow(
            title: currentPlaylist.displayTitle,
            items: shown.enumerated().map { index, track in
                AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                   coverURL: track.coverURLString.flatMap(URL.init(string:)),
                                   title: track.title, subtitle: track.displayArtist ?? "")
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: viewModel.player, current: nil,
            isDetail: true, isSongList: true, allowsEmpty: true,
            onPlay: { shownIndex in
                guard shown.indices.contains(shownIndex) else { return }
                playShown(shown[shownIndex])
            })
        // (1.0.116) The filter field (Yingxia
        // `.musicOwnSearch(text:prompt:)`,
        // `App/MusicPlaylistViews.swift:288-291`): the same
        // pinned glass field the library pages use.
        .modifier(TrackListSearchGate(active: !immersive, text: $filter))
        // (1.0.99) The picker bar (G3, Yingxia `.musicPickerBar`, `MusicSongPicker.swift:234-268`):
        // pinned to the bottom while the list is in edit mode, above the mini player strip.
        .musicPickerBar(picker, tracks: shown, viewModel: viewModel, player: player)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await viewModel.refresh(currentPlaylist) }
                } label: {
                    Label(L.string("home.refresh"), systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .glassCircleButton()
                }
            }
        }
        .onAppear {
            Task { await viewModel.autoSyncIfNeeded(playlist) }
        }
        // Delete, from the header's More menu (G4, Yingxia
        // `MusicPlaylistView`, `MusicPlaylistViews.swift:296-304`,
        // HEAD 1e1ac37): asked again, then deleted and dismissed.
        .confirmationDialog(
            String(format: L.string("tracklist.deleteConfirm"), currentPlaylist.displayTitle),
            isPresented: $deleting,
            titleVisibility: .visible
        ) {
            Button(L.string("tracklist.deletePlaylist"), role: .destructive) {
                viewModel.delete(currentPlaylist)
                dismiss()
            }
            Button(L.string("home.renameCancel"), role: .cancel) {}
        }
        // Coda removal confirm (DownloadedMusicView.swift:
        // 524-529) for the complete-download menu state.
        .confirmationDialog(currentPlaylist.displayTitle,
                            isPresented: $confirmsRemoveDownloads,
                            titleVisibility: .visible) {
            Button(L.string("coda.removePlaylistDownload"),
                   role: .destructive) { removeDownloads() }
            Button(L.string("home.renameCancel"), role: .cancel) {}
        }
        // The playlist's own photo (G1, Yingxia `MusicPlaylistView`,
        // `MusicPlaylistViews.swift:312-328`): the photo picker asks
        // for an image; `prepare` makes it a ≤512px JPEG, then it is
        // saved as the list's photo and the page redraws.
        .photosPicker(isPresented: $choosingPhoto, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let jpeg = MusicPlaylistArtwork.prepare(data) {
                    try? MusicPlaylistArtwork.save(jpeg, id: currentPlaylist.playlistId, directory: viewModel.context.dataDirectory)
                    artworkRevision += 1
                    viewModel.artworkRevision += 1
                }
                pickedPhoto = nil
            }
        }
    }

    /// The playlist's own photo (G1, Yingxia `MusicPlaylistView`,
    /// `MusicPlaylistViews.swift:239-241`, HEAD 1e1ac37): a photo
    /// the listener gave the list leads the page; without one the
    /// page stays as it was.
    @ViewBuilder private var artworkSection: some View {
        if MusicPlaylistArtwork.exists(id: currentPlaylist.playlistId, directory: viewModel.context.dataDirectory) {
            Section {
                PlaylistArtwork(playlistId: currentPlaylist.playlistId, directory: viewModel.context.dataDirectory, size: 72, revision: artworkRevision + viewModel.artworkRevision) {
                    if let cover = currentPlaylist.tracks.first?.coverURL {
                        CachedCoverImage(url: cover) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.2)
                        }
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        Image(systemName: "music.note.list")
                            .frame(width: 72, height: 72)
                            .background(Color.secondary.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
    }

    /// Whether the list has its own photo (G1): the More menu's
    /// photo item reads "Change Image…" when it does, "Choose
    /// Image…" when it does not, and offers Remove only then.
    private var hasCustomPhoto: Bool {
        MusicPlaylistArtwork.exists(id: currentPlaylist.playlistId, directory: viewModel.context.dataDirectory)
    }

    /// Yingxia `MusicPlaylistView.header`
    /// (App/MusicPlaylistViews.swift:263-296): the count line,
    /// then Play / Shuffle / More in a fixed-size row, the whole
    /// row disabled while the list is empty; the header sits 20pt
    /// above the tracks.
    private var playlistHeaderSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Text(String(format: L.string("tracklist.header"), currentPlaylist.tracks.count))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    // Jack 2026-12-15: under the 72pt cover
                    // (Yingxia `MusicPlaylistViews.swift:278`)
                    // the count is centered on the cover;
                    // without a cover it stays at Yingxia's
                    // leading header position (:363-372).
                    .fixedSize(horizontal: hasCustomPhoto, vertical: false)
                    .frame(width: hasCustomPhoto ? 72 : nil,
                           alignment: hasCustomPhoto ? .center : .leading)
                HStack(spacing: 10) {
                    // (1.0.99, G4) Yingxia `MusicPlaylistView.header`
                    // (`MusicPlaylistViews.swift:280-283`, HEAD 1e1ac37):
                    // only Play and Shuffle are disabled while the
                    // list is empty — the More menu (Rename, photo,
                    // Delete) stays usable on an empty list. The old
                    // `.disabled` sat on the whole HStack, so an empty
                    // list could not be renamed or deleted from its
                    // own page.
                    Group {
                        Button {
                            player.play(playlist: currentPlaylist, at: 0, savedPlaylist: currentPlaylist)
                        } label: {
                            ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                        }
                        // (1.0.52) Yingxia `.controlButton(prominent:)`
                        // fills with `Brand.accent` (`GlassKit.swift:2181-2182`):
                        // the untinted default here is the system accent, so
                        // under a colour theme this Play button filled blue
                        // while the same button on the collection page filled
                        // the theme colour (`MusicCollectionView.swift:133`).
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: viewModel.settingsStore.settings.themeAccent))
                        Button {
                            player.playShuffled(playlist: currentPlaylist, savedPlaylist: currentPlaylist)
                        } label: {
                            ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                        }
                        .buttonStyle(GlassButtonStyle())
                    }
                    .disabled(currentPlaylist.tracks.isEmpty)
                    // (1.0.116) Caches the whole playlist, as an
                    // album's page does (Yingxia
                    // `MusicDownloadButton(tracks:)`,
                    // `App/MusicPlaylistViews.swift:374-375`,
                    // HEAD c54e6c7, #5800): icon-only "Cache"
                    // (`arrow.down.circle`) until every song is
                    // saved or on its way, "Caching" (dotted
                    // circle) while they run, "Cached"
                    // (`checkmark.circle`) once every song is
                    // saved; disabled while empty or queued
                    // (Yingxia `MusicDownloadButton`,
                    // `App/MusicDownloadsView.swift:513-538`).
                    // No collection is recorded — Yingxia passes
                    // none from this page, so `kept` is true.
                    Button {
                        downloadAll()
                    } label: {
                        Label(downloadButton.label, systemImage: downloadButton.systemImage)
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(downloadButton.disabled)
                    .accessibilityLabel(downloadButton.label)
                    Menu {
                        Button {
                            player.enqueue(tracks: currentPlaylist.tracks)
                        } label: {
                            Label(L.string("search.enqueue"), menuIcon: "text.line.last.and.arrowtriangle.forward")
                        }
                        .disabled(currentPlaylist.tracks.isEmpty)
                        Button {
                            // (1.0.99, G5) The new name is asked for
                            // at the root (`MusicPlaylistPrompt`),
                            // not by an alert on this page.
                            viewModel.playlistPrompt = MusicPlaylistPrompt(.rename(currentPlaylist.playlistId))
                        } label: {
                            Label(L.string("home.rename"), menuIcon: "pencil")
                        }
                        // (1.0.99) The playlist's own photo (G1, Yingxia #3552,
                        // `MusicPlaylistViews.swift:289-299`): asked for as the reader
                        // asks for its background.
                        Divider()
                        Button { choosingPhoto = true } label: {
                            Label(L.string(hasCustomPhoto ? "playlist.changeImage" : "playlist.chooseImage"), menuIcon: "photo")
                        }
                        if hasCustomPhoto {
                            Button(role: .destructive) {
                                MusicPlaylistArtwork.remove(id: currentPlaylist.playlistId, directory: viewModel.context.dataDirectory)
                                artworkRevision += 1
                                viewModel.artworkRevision += 1
                            } label: {
                                Label(L.string("playlist.removeImage"), menuIcon: "trash")
                            }
                        }
                        Divider()
                        Button(role: .destructive) { deleting = true } label: {
                            Label(L.string("tracklist.deletePlaylist"), menuIcon: "trash")
                        }
                    } label: {
                        Label(L.string("player.more"), systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(GlassButtonStyle())
                    // (1.0.99) Select (G3, Yingxia `MusicPlaylistView.header`,
                    // `MusicPlaylistViews.swift:296-304`): only while the list has
                    // songs and the picker is not already open.
                    if !currentPlaylist.tracks.isEmpty, !picker.active {
                        MusicSelectButton(picker: picker)
                            .labelStyle(.iconOnly)
                            .buttonStyle(GlassButtonStyle())
                    }
                }
                // NO `.fixedSize()` here (1.0.44): Yingxia's header
                // (`MusicPlaylistView.header`,
                // `App/MusicPlaylistViews.swift:373-425`, HEAD
                // 5b02de4) has it, but Yingxia's page is a
                // ScrollView — its row proposes the full page
                // width. This page is a List, and under
                // `.fixedSize()` the Liquid Glass buttons measured
                // their labels at ~zero width (see the liked
                // page's header in FavoritesView.swift for the
                // full story: text wrapped one character per line
                // and vanished, leaving tall icon-only ovals).
                // Without it the HStack takes its ideal width from
                // the row's finite proposal — and under the Duo
                // side rail that proposal compressed Shuffle to
                // "随…" (Jack 2026-12-11). Since 1.0.130 the
                // label text itself is fixed-width
                // (`ControlButtonLabel`), so Play / Shuffle never
                // truncate and the row extends into the trailing
                // inset, as Yingxia's fixed-size row does.
            }
            .padding(.bottom, 20)
            // (1.0.47) The header row's own insets are 0 vertical
            // (they must not add to the 20) and 16 horizontal, so it
            // lines up with the 16-inset track rows below it.
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    /// The header Download button's label, icon and disabled
    /// state — Yingxia `MusicDownloadButton`
    /// (`App/MusicDownloadsView.swift:513-538`, HEAD c54e6c7)
    /// with no collection: `queued` is every song saved or on
    /// its way with none failed; `done` is every song saved.
    /// Cached and Caching disable the button, as does an empty
    /// list; Cache does not. The per-track lookup is the
    /// collection page's (`MusicCollectionView`): the store
    /// plus the queue, counting a pre-1.0.90 record whose file
    /// is on disk as saved.
    private var downloadButton: (label: String, systemImage: String, disabled: Bool) {
        let tracks = currentPlaylist.tracks
        var allSaved = true
        var allAccounted = true
        var anyFailed = false
        for track in tracks {
            if isSaved(track) { continue }
            allSaved = false
            if let item = player.downloadQueue?.item(id: track.videoId) {
                if item.status == .failed { anyFailed = true }
            } else {
                allAccounted = false
            }
        }
        let queued = !tracks.isEmpty && allAccounted && !anyFailed
        let done = queued && allSaved
        if done { return (L.string("downloads.cached"), "checkmark.circle", true) }
        if queued { return (L.string("downloads.caching"), "arrow.down.circle.dotted", true) }
        return (L.string("collection.download"), "arrow.down.circle", tracks.isEmpty)
    }

    private func isSaved(_ track: PlaylistTrack) -> Bool {
        if downloadsStore.localFileURL(for: track) != nil { return true }
        guard let saved = downloadsStore.tracks.first(where: { $0.id == track.videoId }) else { return false }
        return FileManager.default.fileExists(atPath: downloadsStore.fileURL(for: saved).path)
    }

    /// Enqueue every track not saved yet, in order (Yingxia
    /// `MusicDownloadLibrary.download(_:from:)` with no
    /// collection): already-saved songs are skipped, failed and
    /// paused ones are tried again by `download(track:)` itself.
    private func downloadAll() {
        let tracks = currentPlaylist.tracks
        Task {
            for track in tracks {
                guard !isSaved(track) else { continue }
                await player.download(track: track)
            }
        }
    }

    /// The plugin's own list notes (incomplete / Spotify /
    /// sourced), kept after the header.
    @ViewBuilder private var noteSections: some View {
        if !currentPlaylist.isComplete {
            Section {
                Label(L.string("tracklist.incompleteNote"), systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        if currentPlaylist.effectiveSource == .spotify {
            Section {
                Label(L.string("tracklist.spotifyNote"), systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        // Sourced playlists (QQ / NetEase / Kuwo / Migu / ext)
        // come from search results, not from a pasted link, so
        // they show a note. A `switch` with a `break`-only case
        // is not allowed inside a ViewBuilder — it makes the
        // compiler fail with "failed to produce diagnostic for
        // expression" — so this is a plain `if`.
        if [.qq, .netease, .kuwo, .migu, .ext].contains(currentPlaylist.effectiveSource) {
            Section {
                Label(L.string("tracklist.sourceNote"), systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
    }

    /// Yingxia `MusicPlaylistView` empty state
    /// (App/MusicPlaylistViews.swift:200-203): "No Songs Yet" at
    /// `EmptyResults` section scale.
    @ViewBuilder private func emptyStateSection(
        _ shown: [PlaylistTrack]) -> some View {
        // (1.0.116) Filtered to nothing is its own empty state
        // (Yingxia `App/MusicPlaylistViews.swift:270-274`):
        // "No Matching Songs" with a magnifying glass, no
        // message.
        if currentPlaylist.tracks.isEmpty || shown.isEmpty {
            let noSongs = currentPlaylist.tracks.isEmpty
            Section {
                VStack(spacing: 16) {
                    StateArtDisc(
                        symbol: noSongs ? "music.note.list" : "magnifyingglass",
                        size: 76,
                        settings: viewModel.settingsStore.settings
                    )
                    .padding(.bottom, 16 * 0.35)
                    VStack(spacing: 16 * 0.4) {
                        Text(L.string(noSongs ? "tracklist.noSongs" : "favorites.noMatchingSongs"))
                            .font(.system(size: 20, weight: .semibold))
                        if noSongs {
                            Text(L.string("tracklist.noSongsMessage"))
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .padding(.horizontal, 16)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
    }

    private func tracksSection(
        _ shown: [PlaylistTrack]) -> some View {
        // Downloaded ids and the last row id, once for the
        // whole section: per row they were a linear scan
        // of the downloads list and a `shownTracks`
        // re-derivation, multiplied by every row of a
        // long playlist (Jack 2026-12-31).
        let downloadedIDs = Set(downloadsStore.tracks.map(\.id))
        let lastID = shown.last?.id
        return Section {
            // (1.0.116) The rows are the filtered songs, but the
            // whole playlist stays the queue (Yingxia
            // `App/MusicPlaylistViews.swift:275-282`): playing a
            // song found by searching goes on to its neighbours
            // in the playlist, so the play index is looked up in
            // the full list.
            ForEach(shown) { track in
                // (1.0.99) The shared row (G3, Yingxia `MusicPlaylistView`,
                // `MusicPlaylistViews.swift:287-289`, HEAD 1e1ac37): the row itself is the
                // Button — a tap picks while the edit mode is on, and plays otherwise —
                // with the download slot, activity mark and tappable heart, as on every
                // other list. The hand-rolled row copy is deleted.
                MusicTrackRow(track: track, viewModel: viewModel,
                              downloadedMark: downloadedIDs.contains(track.videoId),
                              picker: picker, pickable: shown,
                              codaDetail: immersive,
                              codaDivider: track.id != lastID) {
                    playShown(track)
                }
                    .contentShape(Rectangle())
                    .alohaTrackRowMenu(TrackRowMenu(
                        viewModel: viewModel,
                        track: track,
                        play: { playShown(track) },
                        removeFromPlaylist: {
                            Task { await viewModel.removeTrack(track, from: currentPlaylist) }
                        }
                    )) {
                        // The row Button picks while picking;
                        // the overlay forwards the same tap.
                        if picker.active { picker.toggle(track) } else { playShown(track) }
                    }
            }
            // (1.0.47) Yingxia's row rhythm
            // (`MusicView.swift:387,521`): 2pt between rows, 6pt
            // above and below an unnumbered row, so cover to cover
            // is 6 + 2 + 6 = 14pt. A List stacks its rows at 0, so
            // each row takes 1pt of inset top and bottom
            // (6 + 1 + 1 + 6 = 14pt). Leading/trailing 16 is
            // `Layout.gutter`.
            .listRowInsets(EdgeInsets(top: immersive ? 0 : 1, leading: immersive ? 8 : 16,
                                      bottom: immersive ? 0 : 1, trailing: immersive ? 8 : 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    /// Play a shown song. 沉浸 queues the sorted list
    /// (Coda playable = orderedTracks, PlaylistDetailView
    /// .swift:402), so sort reaches the queue; classic
    /// queues the whole playlist from the song, as before.
    private var isThisListQueue: Bool {
        player.isCurrentQueue(trackIDs: orderedTracks.map(\.videoId))
    }

    private func playShuffledShown() {
        guard !orderedTracks.isEmpty else { return }
        let queue = SavedPlaylist(
            playlistId: currentPlaylist.playlistId,
            title: currentPlaylist.title,
            customTitle: currentPlaylist.customTitle,
            sourceInput: currentPlaylist.sourceInput,
            isComplete: currentPlaylist.isComplete,
            tracks: orderedTracks,
            source: currentPlaylist.source)
        player.playShuffled(playlist: queue,
                            savedPlaylist: currentPlaylist)
    }

    private func playShown(_ track: PlaylistTrack) {
        if immersive {
            let queue = SavedPlaylist(
                playlistId: currentPlaylist.playlistId,
                title: currentPlaylist.title,
                customTitle: currentPlaylist.customTitle,
                sourceInput: currentPlaylist.sourceInput,
                isComplete: currentPlaylist.isComplete,
                tracks: orderedTracks,
                source: currentPlaylist.source)
            let index = orderedTracks.firstIndex(where: { $0.id == track.id }) ?? 0
            player.play(playlist: queue, at: index,
                        savedPlaylist: currentPlaylist)
        } else {
            let index = currentPlaylist.tracks
                .firstIndex(where: { $0.id == track.id }) ?? 0
            player.play(playlist: currentPlaylist, at: index,
                        savedPlaylist: currentPlaylist)
        }
    }

    /// … menu download state (Coda DownloadCollection
    /// Button, DownloadedMusicView.swift:478-483).
    private var downloadMenuState: AlohaCollectionDownloadState {
        AlohaCollectionDownloadState.state(
            tracks: currentPlaylist.tracks, isSaved: isSaved,
            queue: player.downloadQueue, removal: .removePlaylist)
    }

    private func downloadMenuAction() {
        switch downloadMenuState {
        case .downloadAll, .resume:
            downloadAll()
        case .stop:
            player.downloadQueue?
                .remove(currentPlaylist.tracks.map(\.videoId))
        case .removeAlbum, .removePlaylist:
            confirmsRemoveDownloads = true
        }
    }

    private func removeDownloads() {
        let ids = currentPlaylist.tracks.map(\.videoId)
        player.downloadQueue?.remove(ids)
        for trackID in ids {
            if let saved = downloadsStore.tracks
                .first(where: { $0.id == trackID }) {
                try? downloadsStore.delete(saved)
            }
        }
        downloadsStore.refresh()
    }

    /// 沉浸 header (Coda PlaylistDetailView.swift:321-346
    /// PlaylistHeader + PlaylistPrimaryActions). Own
    /// playlist star: isSaved true, canSave false —
    /// Coda isSaved = subscribed || isOwnPlaylist and
    /// canSubscribe excludes own (:337-338, 421-424), so
    /// the checkmark shows and does not tap. … menu per
    /// Coda own playlist (:362-386): 重命名歌单 (no icon)
    /// / 删除歌单 destructive / 排序方式 / 下载全部.
    /// Shuffle/enqueue/select/photo are Yingxia's and
    /// stay classic-only.
    private var codaHeaderSection: some View {
        Section {
            codaHeader
            .padding(.bottom, 12)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private var codaHeader: some View {
            AlohaCodaCollectionHeader(
                coverURL: currentPlaylist.tracks.first?.coverURL,
                artwork: hasCustomPhoto ? AnyView(
                    PlaylistArtwork(playlistId: currentPlaylist.playlistId,
                                    directory: viewModel.context.dataDirectory,
                                    size: 300,
                                    revision: artworkRevision + viewModel.artworkRevision) {
                        Color.secondary.opacity(0.2)
                    }) : nil,
                title: currentPlaylist.displayTitle,
                subtitle: "",
                metadata: String(format: L.string("coda.songCount"), currentPlaylist.tracks.count),
                filter: $filter,
                searchPlaceholderKey: "coda.searchInPlaylist",
                isSaved: true, canSave: false,
                canPlay: !shownTracks.isEmpty,
                showsPause: isThisListQueue && player.isPlaying,
                onPlay: {
                    if isThisListQueue {
                        player.togglePlayPause()
                    } else if let first = orderedTracks.first {
                        playShown(first)
                    }
                },
                shuffleFavoriteActions: true,
                canShuffle: !orderedTracks.isEmpty,
                onShuffle: { playShuffledShown() },
                // Coda checkmark is .primary, no accent
                // tint (PlaylistDetailHero.swift:514).
                menuTint: viewModel.settingsStore.settings.themeAccent,
                accent: .primary,
                yingxiaCover: true
            ) {
                Button(L.string("coda.renamePlaylist")) {
                    viewModel.playlistPrompt =
                        MusicPlaylistPrompt(.rename(currentPlaylist.playlistId))
                }
                Button(L.string("coda.deletePlaylist"),
                       role: .destructive) { deleting = true }
                AlohaCollectionSortMenu(sort: $sortOrder)
                Button { downloadMenuAction() } label: {
                    Label(L.string(downloadMenuState.labelKey),
                          menuIcon: downloadMenuState.icon)
                }
                .disabled(currentPlaylist.tracks.isEmpty)
            }
    }

    /// Split right column: notes, empty state and
    /// the two-column-adaptive rows (same row
    /// form/menu as the List section).
    @ViewBuilder
    private func splitContent(
        _ shown: [PlaylistTrack]) -> some View {
        if !currentPlaylist.isComplete {
            Label(L.string("tracklist.incompleteNote"),
                  systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
        if currentPlaylist.effectiveSource == .spotify {
            Label(L.string("tracklist.spotifyNote"),
                  systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
        if [.qq, .netease, .kuwo, .migu, .ext]
            .contains(currentPlaylist.effectiveSource) {
            Label(L.string("tracklist.sourceNote"),
                  systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
        if shown.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: currentPlaylist.tracks.isEmpty
                      ? "music.note.list" : "magnifyingglass")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(.tertiary)
                Text(L.string(currentPlaylist.tracks.isEmpty
                     ? "tracklist.noSongs"
                     : "favorites.noMatchingSongs"))
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            let downloadedIDs = Set(downloadsStore.tracks.map(\.id))
            AlohaSplitSongGrid(count: shown.count) { index in
                trackRow(
                    shown[index], shown: shown,
                    downloadedIDs: downloadedIDs,
                    divider: index + splitColumns < shown.count)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func trackRow(
        _ track: PlaylistTrack, shown: [PlaylistTrack],
        downloadedIDs: Set<String>, divider: Bool
    ) -> some View {
        MusicTrackRow(track: track, viewModel: viewModel,
                      downloadedMark: downloadedIDs.contains(track.videoId),
                      picker: picker, pickable: shown,
                      codaDetail: immersive,
                      codaDivider: divider) {
            playShown(track)
        }
            .contentShape(Rectangle())
            .alohaTrackRowMenu(TrackRowMenu(
                viewModel: viewModel,
                track: track,
                play: { playShown(track) },
                removeFromPlaylist: {
                    Task { await viewModel.removeTrack(track, from: currentPlaylist) }
                }
            )) {
                if picker.active { picker.toggle(track) } else { playShown(track) }
            }
    }
}

/// Classic pinned search only; 沉浸 search sits in the
/// Coda header capsule.
private struct TrackListSearchGate: ViewModifier {
    let active: Bool
    @Binding var text: String
    func body(content: Content) -> some View {
        if active {
            content.musicOwnSearch(text: $text, prompt: L.string("tracklist.searchSongs"))
        } else {
            content
        }
    }
}

// MARK: - Bottom strip (1.0.14)
//
// The strip pinned in-tab by each page's `.alohaPlayerInset`
// (back in 1.0.20 — 1.0.19 removed it to rely on the host's
// floating bar, but on Jack's device that bar never appeared,
// so there was no mini player at all; the host bar is now
// deliberately off, see AlohaModule). It observes the
// player itself, so it appears the moment a track starts.
// Compact width shows the 56pt floating capsule (or, in the
// app on iOS 26.1+, the system accessory strip); regular width
// (the unfolded inner screen) shows Yingxia's
// `MusicNowPlaying` panel instead (MusicPlayerViews.swift).
// Tapping it opens Now Playing through the host-root
// presenter, so the covers still get the host window.
/// Yingxia `musicPlayerInset` (`App/MusicPlayerViews.swift:7-40`, GPL-3.0):
/// the mini bar lives IN the bottom safe-area inset of each page, so the
/// page's scrollable content ends above the bar instead of sliding under
/// it — the bar is never an overlay. Compact: the 56pt floating bar
/// (`MusicPlayerViews.swift:27-29`: `MusicMiniPlayer().frame(height: 56)`,
/// outer glass, gutter sides, 8pt bottom padding) — or nothing,
/// when the system accessory holds the strip (iOS 26.1+,
/// `MusicMiniPlayer.swift:165-171`); regular: the panel + 10pt
/// bottom padding (`:32`), kept by `NowPlayingPanel`. The 16pt
/// `pageContainer` bottom gutter is only the gap between the last row
/// and the bar's top — it never was the bar clearance, and a static
/// 16pt against a 56pt bar is why 1.0.53's last rows still slid under
/// the bar on device (Jack 2026-12-09 00:34 HST). The gap lives in
/// `contentGap`, inside the conditional inset, so it exists only
/// while the bar is up (Jack 2026-12-09 00:43 HST: the spacing
/// appears only when the mini bar appears).
/// Applied per page, inside the NavigationStack — Yingxia calls it on
/// every music page (`MusicView.swift:176,792,907,967,1079,1253,1520`,
/// `MusicDownloadsView.swift:23,240`, ...). It must NOT be attached once
/// outside the stack: the module-root inset (1.0.20-1.0.53) never reached
/// the pages' safe area on device, so the root inset is gone and every
/// page carries its own. SettingsView is the exception: Yingxia's
/// settings page has no `musicPlayerInset` and no bottom margin
/// (`SettingsView.swift:300`, only `.contentMargins(.top, 14)` at
/// `:1583`), and ours is a host sheet the bar never shows on, so it
/// carries neither an inset nor a margin.
extension View {
    /// - `contentGap`: the gap between the last row and the bar's top, inside
    /// the conditional inset so it exists only while the bar is up. List pages
    /// pass 16 (Yingxia's `pageContainer` bottom gutter — they have no page
    /// padding); ScrollView pages pass 0 (their `.padding(16)` already
    /// provides it).
    func alohaPlayerInset(player: PlayerViewModel, contentGap: CGFloat = 0) -> some View {
        modifier(AlohaPlayerInsetModifier(player: player, contentGap: contentGap))
    }
}

/// `alohaPlayerInset`'s body, by the mini-bar pick
/// (`AlohaMiniBarStyle`, Jack 2026-12-13 two sets so
/// Coda's bar never conflicts with Aloha's own):
/// - `.aloha`: the original strip in both orientations,
///   only while a track plays; the system tab
///   bar/sidebar stays up (the app root mounts no chrome
///   bar and hides nothing).
/// - `.coda`: portrait Coda's mini-player capsule above
///   the tab bar (GlassTabBar.swift:226-340 legacyOverlay;
///   Theme.Layout.FloatingChrome horizontalMargin 12,
///   barSpacing 8, miniPlayerHeight 52), always up —
///   no track shows 未在播放 / Aloha (Coda
///   GlassTabBar.swift:307,314; Jack 2026-12-27
///   沉浸就是按 Coda, superseding the 2026-12-13
///   portrait hide rule), landscape
///   (window orientation, `AlohaLandscapeState`) the
///   chrome bar instead of the capsule/panel, always up
///   like Coda's window bar (IOSMainWindow.swift:
///   1028-1042) — in the app the root mounts it over
///   every main page and this inset only keeps the
///   clearance (`alohaLandscapeChromeAtRoot`); in the
///   plugin there is no root, so the page carries the
///   bar itself (shortcut taps inert — no tab bar to
///   switch; the mini player in it works).
// The app root mounts 经典's mini player in the system tab
// accessory (Yingxia `musicAccessory`, App/RootView.swift:314;
// `MusicAccessoryModifier`, App/MusicMiniPlayer.swift:147-163),
// so a compact page's inset draws nothing there — the strip
// is drawn in the accessory slot, not here (Yingxia
// `MusicPlayerInset`, App/MusicPlayerViews.swift:23-30).
// The plugin sets nothing: its pages carry the floating
// strip themselves. 沉浸 never sets it (its accessory is
// Coda's, gated by `alohaLandscapeChromeAtRoot` above).
private struct AlohaClassicAccessoryAtRootKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var alohaClassicAccessoryAtRoot: Bool {
        get { self[AlohaClassicAccessoryAtRootKey.self] }
        set { self[AlohaClassicAccessoryAtRootKey.self] = newValue }
    }
}

private struct AlohaPlayerInsetModifier: ViewModifier {
    let player: PlayerViewModel
    let contentGap: CGFloat
    // Compile-time, not the environment marks the app
    // root sets: those did not reach tab pages on device,
    // so a page drew its own chrome bar under the root's
    // (Jack screenshot 2026-12-14, two bars offset). The
    // app root always mounts the landscape chrome bar /
    // classic accessory (App/AlohaApp.swift); the plugin
    // never does. One bar, as Coda draws one
    // (IOSMainWindow.swift:1028-1042).
    #if ALOHA_APP
    private var chromeAtRoot: Bool { true }
    private var classicAccessoryAtRoot: Bool { true }
    #else
    private var chromeAtRoot: Bool { false }
    private var classicAccessoryAtRoot: Bool { false }
    #endif
    /// Plugin: while a Cover Flow row is up its screen
    /// draws the chrome bar (the overlay above the page);
    /// the page under it keeps clearance only, never a
    /// second bar showing through the row's backdrop.
    @ObservedObject private var coverFlowCenter = AlohaCoverFlowCenter.shared
    private var coverFlowRowUp: Bool {
        guard let top = coverFlowCenter.top else { return false }
        return top.isDetail || top.allowsEmpty || !top.items.isEmpty
    }
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Live class for the accessory decision, as in
    /// `PlayerStrip`: SwiftUI's class can be stale across a
    /// Duo fold, and a stale compact would suppress the
    /// regular panel (or a stale regular double the strip).
    @State private var liveHorizontal: UserInterfaceSizeClass?
    private var compact: Bool {
        if let liveHorizontal { return liveHorizontal == .compact }
        return sizeClass == .compact
    }
    /// Yingxia `MusicAccessory.used(compact:)`
    /// (App/MusicMiniPlayer.swift:165-171): the accessory
    /// holds the mini player on iOS 26.1 on a phone
    /// (compact); before that there is no way to hide the
    /// slot, so pages show the floating strip themselves.
    private var classicAccessoryUsed: Bool {
        // batchID: rail portrait carries the strip in
        // the page inset; the accessory slot clips it
        // under the vertical bar.
        guard miniBarStyle != .coda, classicAccessoryAtRoot, compact,
              !orientation.isRailPortrait else { return false }
        if #available(iOS 26.1, *) { return true }
        return false
    }
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    /// Window orientation, not this page's geometry:
    /// under a full-screen Cover Flow the page leaves
    /// the window and its geometry froze at landscape,
    /// so the inset kept the chrome clearance/bar in
    /// portrait instead of restoring the portrait
    /// capsule (`AlohaLandscapeState`).
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    private var landscape: Bool { orientation.isLandscape }
    /// Side margin of the drawn portrait capsule.
    /// IPA (pre-26 fallback only; iOS 26+ uses the
    /// system slot): Coda legacyOverlay margin 12,
    /// Duo outer portrait content column 20. Plugin:
    /// the IPA system accessory capsule's side inset
    /// within the host tab bar's content column,
    /// the host tab bar treated as the plugin's own
    /// (Jack 2026-12-30 02:27 HST;
    /// AlohaLandscapeState.drawnAccessorySideInset).
    #if ALOHA_APP
    private var codaCapsuleMargin: CGFloat {
        orientation.isRailPortrait ? 20 : 12
    }
    #else
    private var codaCapsuleMargin: CGFloat {
        orientation.drawnAccessorySideInset
    }
    #endif

    func body(content: Content) -> some View {
        content
            .background {
                if miniBarStyle != .coda, classicAccessoryAtRoot {
                    LiveTraitsReader { horizontal, _ in
                        liveHorizontal = horizontal
                    }
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                orientation.refresh()
            }
            .onAppear { orientation.refresh() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if miniBarStyle == .coda, landscape {
                    if chromeAtRoot || coverFlowRowUp {
                        #if !ALOHA_APP
                        // Plugin Duo inner landscape: the
                        // bar rides 64pt higher to clear
                        // the host main navigation bar, so
                        // page clearance grows with it.
                        Color.clear.frame(height: orientation.isWideScreen ? 52 + 64 : 52)
                        #else
                        // Coda's ordinary-page clearance is
                        // the bar's height alone
                        // (IOSMainWindow.swift:1104
                        // contentMargins, :1355 safe-area
                        // inset), not height + bottomInset —
                        // that 64 is Cover Flow's row inset
                        // (PhoneCoverFlow.swift:211).
                        Color.clear.frame(height: 52)
                        #endif
                    } else {
                        // No root bar (a sheet outside the
                        // root): clearance only, never a
                        // second bar (Coda IOSMainWindow
                        // .swift:1028-1042,1104).
                        Color.clear.frame(height: 52)
                    }
                } else if miniBarStyle == .coda, chromeAtRoot,
                          #available(iOS 26.0, *) {
                    // App root: iOS 26 tabViewBottomAccessory
                    // (Coda IOSMainWindow.swift:1815-1870)
                    // owns portrait mini bar size/place,
                    // rail portrait included — the slot's
                    // system length is Coda's length; the
                    // page-inset capsule below ran full
                    // width (Jack 2026-12-27).
                    EmptyView()
                } else if miniBarStyle == .coda {
                    // Portrait Coda capsule, always up:
                    // idle shows 未在播放 / Aloha (Coda
                    // GlassTabBar.swift:307,314; Jack
                    // 2026-12-27 沉浸就是按 Coda).
                    VStack(spacing: 0) {
                        Color.clear.frame(height: contentGap)
                        // Group so the padding below chains
                        // onto the #if/#else branches as one
                        // view; bare, .padding after #endif
                        // is an orphan statement (cannot
                        // infer contextual base 'padding').
                        Group {
                        // IPA form (Jack 2026-12-29
                        // 22:50 HST: 迷你播放条也不是
                        // ipa版的迷你播放条): the IPA
                        // portrait bar at rest is the
                        // system accessory's expanded
                        // form (App/AlohaApp.swift
                        // AlohaMiniAccessoryContent,
                        // placement expanded ->
                        // .bottomAccessory): cover 40,
                        // title + artist, prev/play/
                        // next, padding 12/6, 52pt
                        // tall (Coda GlassTabBar.swift
                        // :227-237,266-292; docked
                        // legacyOverlay height 52,
                        // margin 12, spacing 8,
                        // IOSMainWindow.swift
                        // MiniPlayerAccessoryModifier
                        // .docked, Theme.swift
                        // FloatingChrome). The plugin
                        // has no system tab accessory,
                        // so it draws that same
                        // expanded form itself
                        // (legacyOverlay: expanded
                        // metrics + own glass), in
                        // both forms alike. batchMS
                        // drew the inline minimized
                        // form instead (48pt, cover
                        // 30, no artist, no transport)
                        // -- that is the bar beside a
                        // collapsed tab bar, not the
                        // IPA bar at rest, and Jack
                        // rejected it. The one gap
                        // that remained -- length and
                        // height not following the IPA
                        // slot (Jack 2026-12-30
                        // 00:12 HST) -- is closed by
                        // drawing the slot geometry:
                        // 48pt tall, slot side insets
                        // (drawnAccessory +
                        // codaCapsuleMargin), expanded
                        // metrics unchanged. The IPA
                        // pre-26 fallback keeps Coda's
                        // docked 52pt/12 form. Plugin
                        // length: centred in the host
                        // tab bar's content column at
                        // the IPA slot's side inset in
                        // that column -- the host tab
                        // bar treated as the plugin's
                        // own (Jack 2026-12-30 02:27
                        // HST). batchMW's window length
                        // + centre offset pushed the
                        // leading end off screen.
                        #if ALOHA_APP
                        AlohaCoverFlowMiniPlayer(player: player)
                            .frame(height: 52)
                            .padding(.horizontal, codaCapsuleMargin)
                        #else
                        AlohaCoverFlowMiniPlayer(
                            player: player,
                            presentation: .drawnAccessory)
                            .frame(height: 48)
                            .padding(.horizontal, codaCapsuleMargin)
                        #endif
                            // Duo outer portrait (rail form):
                            // the page-inset capsule aligns
                            // with the content column (Coda
                            // PhonePageLayout contentInset
                            // 20, GlassTabBar.swift:30-38),
                            // not the legacy overlay's 12
                            // (Theme.swift:157) — at 12 it
                            // ran past the content edge on
                            // the left and up against the
                            // vertical rail on the right
                            // (Jack 2026-12-27). Other forms
                            // keep 12.
                        }
                        .padding(.bottom, 8)
                    }
                } else if classicAccessoryUsed {
                    // 经典 compact on iOS 26.1+: the system
                    // accessory draws the strip (inline beside
                    // the minimized bar); the inset is empty,
                    // content gap included (Yingxia
                    // App/MusicPlayerViews.swift:23-30).
                    EmptyView()
                } else if player.currentTrack != nil {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: contentGap)
                        PlayerStrip(player: player)
                    }
                }
            }
    }
}

/// Marks the mini player as the place Now Playing zooms from, where it is shown full screen
/// (Yingxia `NowPlayingZoomSource`, `App/MusicNowPlayingScreen.swift:828-834`).
struct NowPlayingZoomSourceModifier: ViewModifier {
    let zoom: Namespace.ID?
    func body(content: Content) -> some View {
        if #available(iOS 18, *), let zoom {
            content.matchedTransitionSource(id: "music.nowPlaying", in: zoom)
        } else {
            content
        }
    }
}

/// The zoom out of the mini player into Now Playing, on an iPhone on iOS 26 and later
/// (Yingxia `musicNowPlaying`, `App/MusicNowPlayingScreen.swift:627-640`). Unmatched, it falls back to the
/// default animation — safe.
private struct NowPlayingZoomDestinationModifier: ViewModifier {
    let zoom: Namespace.ID?
    func body(content: Content) -> some View {
        if #available(iOS 18, *), let zoom { // Coda IOSMainWindow.swift:925-938: zoom iOS 18+, any idiom
            content.navigationTransition(.zoom(sourceID: "music.nowPlaying", in: zoom))
        } else {
            content
        }
    }
}

struct PlayerStrip: View {
    let player: PlayerViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The live horizontal size class from the view's own window
    /// scene (1.0.60, Jack 2026-12-09 03:40 HST): the strip
    /// branches exactly like Yingxia — compact shows the 56pt
    /// capsule bar, regular shows the `NowPlayingPanel`
    /// (`MusicPlayerViews.swift:12,23,31-32` at the official
    /// release 36053c0: `@Environment(\.horizontalSizeClass)`,
    /// `if sizeClass == .compact` → `MusicMiniPlayer`, else
    /// `MusicNowPlaying`). The class comes from
    /// `LiveTraitsReader`, which reads the live window scene's
    /// `traitCollection` — Yingxia's `WatchPage.isLargeDisplay`
    /// pattern (`App/SitesView.swift:5385-5388` at 36053c0:
    /// "inside `onDisappear` after unfolding iPhone Duo,
    /// SwiftUI's `@Environment` on the removed view can still
    /// hold the outer display's compact size class (#1967,
    /// #1528, #2103)"). 1.0.17's GeometryReader width
    /// measurement (≥600pt → panel) was a workaround for that
    /// stale class, but it measured a frame after the strip
    /// appeared: with a stale compact class the strip first
    /// showed the 56pt bar, then flipped to the ~175pt panel
    /// once the width arrived — a late height change written
    /// into the page's bottom safe area, the candidate trigger
    /// for the home content push-off (unproven; needs Jack's
    /// device test). The trait report fires on
    /// `traitCollectionDidChange`, so the switch follows the
    /// live class instead of a post-layout width read. The
    /// `@Environment` class is only the fallback before the
    /// first report (nil = not reported yet, per
    /// `LiveScene.swift`).
    ///
    /// Behavior change vs 1.0.17, stated plainly (Jack
    /// approved the switch knowing this): outer landscape
    /// (left/right, 678pt) now shows the 56pt bar, not the
    /// panel — its horizontal size class is compact
    /// (LCDuoGeometry + audit, memory 2026-12-07: outer
    /// portrait compact H/regular V, outer landscape
    /// compact/compact, inner regular/regular; BUILD_LOG
    /// 1.0.45 already recorded that Yingxia's size-class
    /// rule shows the capsule there). The 1.0.17 ≥600pt rule
    /// showed the panel on outer landscape deliberately, as a
    /// stale-class workaround; with live traits that deviation
    /// from Yingxia is gone. The other five morphologies are
    /// unchanged: outer portrait (466pt, compact) bar, inner
    /// portrait (626/669pt, regular) panel, inner landscape
    /// left/right (951pt, regular) panel.
    @State private var liveHorizontal: UserInterfaceSizeClass?

    private var showsPanel: Bool {
        if let liveHorizontal { return liveHorizontal == .regular }
        return sizeClass == .regular
    }

    var body: some View {
        Group {
            if player.currentTrack != nil {
                if showsPanel {
                    NowPlayingPanel(player: player)
                        .modifier(NowPlayingZoomSourceModifier(zoom: player.zoomNamespace))
                } else {
                    // Same expanded form both
                    // forms (Jack 2026-12-29):
                    // the IPA classic bar at rest
                    // is the accessory expanded
                    // form (App/AlohaApp.swift
                    // AlohaClassicAccessoryContent,
                    // placement expanded ->
                    // inline false): cover 34,
                    // title + artist, play/next/
                    // stop. The drawn floating
                    // capsule (56pt, Yingxia
                    // App/MusicPlayerViews.swift
                    // :27-29) is that form with
                    // its own glass; batchMS's
                    // drawn inline form (48pt,
                    // cover 28, no artist, no
                    // stop) was the minimized-bar
                    // form, not the IPA bar.
                    // Plugin: drawn at the IPA system
                    // accessory slot's size/length
                    // in the host tab bar's column
                    // (48pt; Jack 2026-12-30). IPA
                    // inset form
                    // (rail portrait / pre-26.1) keeps
                    // Yingxia's floating 56pt/16.
                    Group {
                        #if ALOHA_APP
                        PlayerBar(player: player)
                        #else
                        PlayerBar(player: player,
                                  accessorySized: true)
                        #endif
                    }
                    .modifier(NowPlayingZoomSourceModifier(zoom: player.zoomNamespace))
                }
            }
        }
        .background {
            LiveTraitsReader { horizontal, _ in
                liveHorizontal = horizontal
            }
        }
    }
}

/// The host-root full-player presenter (1.0.19): the host
/// mounts `makeFullPlayerPresenter()` in its own root ZStack
/// (Gnoix ContentView, "独立隔离全屏音乐播放器承载器"),
/// so the covers presented here get the host window as
/// their container — the same place Yingxia presents Now
/// Playing from its app root. 1.0.14 put the covers on a
/// presenter like this but registered the provider in
/// `makeRootView`, after the host body had already evaluated
/// the presenter branch, so the presenter was never mounted
/// when the bar was first tappable. 1.0.19 registers at
/// plugin load (see AlohaModule / AlohaPluginEntry),
/// before the host's first body evaluation, so this presenter
/// is mounted from launch. The strip itself carries no covers
/// any more — one presenter, one place.
struct NowPlayingPresenter: View {
    /// (1.0.45) `@Bindable`: this presenter writes the
    /// presentation flags through `$player` bindings
    /// (`fullScreenCover`), which needs a bindable
    /// player now that it is `@Observable`.
    @Bindable var player: PlayerViewModel
    /// Zoom namespace owned here (always mounted at root):
    /// the classic strip used to own it, so in 沉浸 mini
    /// mode it never appeared, the namespace stayed nil,
    /// and pull-down lost the shrink-to-mini zoom
    /// (Jack 2026-12-13). Yingxia `nowPlayingZoom`
    /// (App/RootView.swift:82) likewise lives at root.
    @Namespace private var zoom
    /// The home view model (1.0.114): Now Playing's menu holds
    /// the Add to Playlist submenu, which reads the playlists
    /// and asks the new-playlist prompt through it, as every
    /// other menu here does.
    let viewModel: AlohaViewModel

    var body: some View {
        Color.clear
            .onAppear { player.zoomNamespace = zoom }
            .fullScreenCover(isPresented: $player.nowPlayingPresented) {
                NowPlayingOpening(player: player, viewModel: viewModel)
                    .playerControlsStyle()
                    .modifier(NowPlayingZoomDestinationModifier(zoom: player.zoomNamespace))
                    // Cover ground is the theme canvas, not
                    // the default black the zoom collapse
                    // exposed (Jack 2026-12-13).
                    .presentationBackground {
                        // Coda IOSMainWindow.swift:943-950:
                        // clear; the player's own backdrop is
                        // the ground. Theme ground only for
                        // the other skins (black-collapse fix).
                        if player.presentedStyle == .coda {
                            Color.clear
                        } else {
                            ThemeBackdrop(settings: viewModel.settingsStore.settings)
                        }
                    }
            }
            .fullScreenCover(isPresented: $player.videoPresented) {
                VideoPlayerView(player: player)
            }
    }
}

/// The big-screen bottom panel (1.0.14, ported from Yingxia's
/// `MusicNowPlaying` in App/MusicPlayerViews.swift, GPL-3.0):
/// 52pt cover, title + artist · queue position, the current
/// lyric line, the drag-seek progress row, and the format line;
/// the controls sit in the header row. Yingxia's numbers: inner
/// padding 14, `contentPanel(cornerRadius: 20)`, max width 1240
/// (`Layout.maxWidth`), outer gutter 16 (`Layout.gutter`) and
/// 10pt bottom. (1.0.48) The lyric line and the lyrics button
/// open the standalone lyrics sheet — Yingxia's `showsLyrics`
/// (`MusicPlayerViews.swift:135,157,258`) — NOT Now Playing
/// (that was this panel's bug, Jack's 1.0.47 report). Only the
/// cover/title tap opens Now Playing (Yingxia iOS,
/// `MusicPlayerViews.swift:92-101`). (1.0.47) The header's
/// last-but-one button is the video button when the track has
/// video, else the channels button opening the `ChannelsSheet`
/// — Yingxia's `MusicNowPlaying.controls`
/// (`MusicPlayerViews.swift:234-238`) shows exactly one of the
/// two, never neither.
struct NowPlayingPanel: View {
    let player: PlayerViewModel
    @State private var scrubbing: Double?
    @State private var scrubOrigin: (position: Double, x: CGFloat)?
    /// The channels sheet (1.0.47, Yingxia `showsChannels`):
    /// opened from the header's channels button when the track
    /// has no video.
    @State private var showsChannels = false
    /// The lyrics sheet (1.0.48, Yingxia `showsLyrics`,
    /// `MusicPlayerViews.swift:135`): opened from the header's
    /// lyrics button and from the lyric line — never Now Playing.
    @State private var showsLyrics = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Button { player.openNowPlaying() } label: {
                    HStack(spacing: 14) {
                        cover
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AlohaContentText.display(player.currentTrack?.title ?? ""))
                                .font(.headline)
                                .lineLimit(1)
                            Text(AlohaContentText.display(artistLine))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                panelControls
            }
            lyricLine
            progressRow
            statusLine
        }
        .padding(14)
        .contentPanel(cornerRadius: 20)
        // On iPad this panel floats over the music list.
        // Without a gesture of its own, a tap in the blank
        // space between the cover and the controls fell
        // through to the song row underneath and played it
        // instead of opening Now Playing (Yingxia 1.8.52,
        // `MusicPlayerViews.swift:128-137`, #6396). Claim the
        // panel itself; the margins beside a panel capped at
        // maxWidth still reach the list.
        .contentShape(.rect(cornerRadius: 20))
        .onTapGesture { player.openNowPlaying() }
        .frame(maxWidth: 1240)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .sheet(isPresented: $showsChannels) { ChannelsSheet(player: player) }
        .sheet(isPresented: $showsLyrics) { LyricsSheetView(player: player) }
    }

    private var cover: some View {
        Group {
            // (1.0.81) A cached song's own cover file first —
            // Yingxia `PosterLoader`
            // (`App/GlassKit.swift:1471`).
            if let coverURL = player.currentTrack?.coverURL {
                SavedCoverImage(remote: coverURL, local: player.currentLocalCoverURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "music.note")
                    .frame(width: 52, height: 52)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var artistLine: String {
        let artist = player.currentTrack?.displayArtist ?? L.string("player.unknownArtist")
        if let queue = player.queuePositionText {
            return artist + " · " + queue
        }
        return artist
    }

    private var panelControls: some View {
        HStack(spacing: 8) {
            if (player.queue?.tracks.count ?? 0) > 1 {
                Button { player.previousTrack() } label: {
                    Image(systemName: "backward.fill").frame(width: 22)
                }
                .buttonStyle(GlassButtonStyle())
                .accessibilityLabel(L.string("player.previous"))
            }
            if player.errorKey != nil {
                Button { player.retryCurrentTrack() } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 22)
                }
                .buttonStyle(GlassButtonStyle(prominent: true, tint: player.themeAccent))
                .accessibilityLabel(L.string("player.retry"))
            } else {
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 22)
                }
                .buttonStyle(GlassButtonStyle(prominent: true, tint: player.themeAccent))
                .disabled(player.isResolving)
                .accessibilityLabel(L.string(player.isPlaying ? "player.pause" : "player.play"))
            }
            if (player.queue?.tracks.count ?? 0) > 1 {
                Button { player.nextTrack() } label: {
                    Image(systemName: "forward.fill").frame(width: 22)
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(!player.canAdvanceToNext)
                .accessibilityLabel(L.string("player.next"))
            }
            // (1.0.48) Yingxia `MusicNowPlaying.controls`
            // (`MusicPlayerViews.swift:258`): the lyrics button
            // opens the lyrics sheet (`showsLyrics = true`), not
            // Now Playing — that was this button's bug (Jack's
            // 1.0.47 report: it entered the player instead of
            // popping the lyrics window).
            Button { showsLyrics = true } label: {
                Image(systemName: "quote.bubble").frame(width: 22)
            }
            .buttonStyle(GlassButtonStyle())
            .accessibilityLabel(L.string("lyrics.title"))
            if player.showsVideoAction {
                Button { player.openVideoPlayer() } label: {
                    Image(systemName: "play.rectangle").frame(width: 22)
                }
                .buttonStyle(GlassButtonStyle())
                .accessibilityLabel(L.string("nowplaying.playMV"))
            } else {
                // Yingxia `MusicNowPlaying.controls`
                // (`MusicPlayerViews.swift:234-238`): a track with
                // no video stream gets the channels button instead
                // (the `ChannelsSheet`, Yingxia
                // `MusicChannelsView`, `MusicPlayerViews.swift:468`).
                Button { showsChannels = true } label: {
                    Image(systemName: "antenna.radiowaves.left.and.right").frame(width: 22)
                }
                .buttonStyle(GlassButtonStyle())
                .accessibilityLabel(L.string("nowplaying.menu.channels"))
            }
            Button { player.stop() } label: {
                Image(systemName: "xmark").frame(width: 22)
            }
            .buttonStyle(GlassButtonStyle())
            .accessibilityLabel(L.string("player.stop"))
        }
        .labelStyle(.iconOnly)
    }

    /// The line being sung, shown as it changes (Yingxia's
    /// `lyricLine`): only when the loaded lyric has timings.
    /// (1.0.102) With Show Next Line on, the line coming under
    /// it shows too (Yingxia `MusicPlayerViews.swift:155-176`,
    /// `#4848`): the current line at 15pt medium in the look's
    /// sung colour (or `.subheadline` medium at the standard
    /// look), the next at 13pt regular in the look's other-lines
    /// colour (or secondary), `2 * lineSpacing` apart.
    @ViewBuilder private var lyricLine: some View {
        if let store = player.lyricsStore,
           let lyrics = store.lyrics,
           lyrics.lines.contains(where: { $0.time > 0 }) {
            let look = LyricsLook.shared
            let shown = lyrics.preview(current: store.lineIndex(at: player.currentTime + store.timeOffset),
                                       showsNext: look.showsNextLine)
            if shown.current != nil || shown.next != nil {
                // (1.0.48) Yingxia `MusicNowPlaying.lyricLine`
                // (`MusicPlayerViews.swift:157`): the lyric line
                // opens the lyrics sheet too, not Now Playing.
                Button { showsLyrics = true } label: {
                    VStack(alignment: .leading, spacing: 2 * look.lineSpacing) {
                        if let index = shown.current {
                            Text(store.displayText(lyrics.lines[index].text))
                                .font(look.face == .standard && look.scale == 1
                                      ? .subheadline.weight(.medium)
                                      : look.font(size: 15 * look.scale, weight: .medium))
                                .foregroundStyle(look.sung(.primary))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                                .transition(.opacity)
                        }
                        if let next = shown.next {
                            Text(store.displayText(lyrics.lines[next].text))
                                .font(look.font(size: 13 * look.scale, weight: .regular))
                                .foregroundStyle(look.upcomingOverride.map { Color($0) } ?? .secondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id("next-\(next)")
                                .transition(.opacity)
                        }
                    }
                }
                .buttonStyle(.plain)
                .animation(.easeInOut(duration: 0.25), value: shown.current)
            }
        }
    }

    /// Elapsed time, the 8pt capsule drag-seek bar (drag from the
    /// origin, tap to jump — Yingxia's `progress`, the same
    /// gesture as our `SeekBar`), total time.
    private var progressRow: some View {
        let total = max(player.duration, 1)
        let position = scrubbing ?? min(player.currentTime, total)
        return HStack(spacing: 10) {
            Text(formatTime(position))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            GeometryReader { proxy in
                let width = proxy.size.width
                let fraction = total > 0 ? min(1, max(0, position / total)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(player.themeAccent)
                        .frame(width: max(0, width * CGFloat(fraction)))
                }
                .frame(height: 8)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard player.duration > 0, width > 0 else { return }
                        let start = scrubOrigin ?? (position, value.startLocation.x)
                        scrubOrigin = start
                        scrubbing = min(max(0, start.position + Double((value.location.x - start.x) / width) * total), total)
                    }
                    .onEnded { value in
                        defer { scrubbing = nil; scrubOrigin = nil }
                        guard player.duration > 0, width > 0 else { return }
                        let tapped = hypot(value.translation.width, value.translation.height) < 6
                        let target = tapped ? total * Double(min(max(0, value.startLocation.x / width), 1)) : (scrubbing ?? position)
                        player.seek(to: target)
                    })
            }
            .frame(height: 22)
            .opacity(player.currentTrack != nil && player.duration > 0 ? 1 : 0.5)
            .allowsHitTesting(player.currentTrack != nil && player.duration > 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L.string("player.scrubber"))
            .accessibilityValue(formatTime(position) + " / " + formatTime(total))
            .accessibilityAdjustableAction { direction in
                player.seek(to: min(max(0, player.currentTime + (direction == .increment ? 10 : -10)), total))
            }
            Text(player.duration > 0 ? formatTime(player.duration) : "--:--")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    /// Yingxia `MusicNowPlaying`'s bottom line
    /// (`MusicPlayerViews.swift:147-151, 155-182`): status and
    /// source share one line when they fit (`ViewThatFits`: an
    /// `HStack(spacing: 12)` with a spacer between them, else a
    /// `VStack` spacing 4). The status is always rendered — a
    /// failure in amber, resolving, the format actually read,
    /// else "Quality to be confirmed"
    /// (`nowplaying.qualityToBeConfirmed`; Yingxia's zh-Hans is
    /// "音质待确认"). The source is the playing channel's credit
    /// line (`.caption2` tertiary), shown only when that channel
    /// asks to be named and the track did not fail.
    private var statusLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { statusText; Spacer(minLength: 0); sourceText }
            VStack(alignment: .leading, spacing: 4) { statusText; sourceText }
        }
    }

    @ViewBuilder private var statusText: some View {
        if let errorKey = player.errorKey {
            Text(L.string(errorKey))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(2)
                .foregroundStyle(player.themeAmber)
        } else if player.isResolving {
            Text(L.string("nowplaying.resolving"))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(2)
                .foregroundStyle(.secondary)
        } else {
            // Yingxia `MusicPlayerViews.status` (`App/MusicPlayerViews.swift:185-205`): the format label, then
            // "· Lossy quality" (amber) and "· Length unconfirmed".
            HStack(spacing: 6) {
                Text(player.audioSourceLabel ?? L.string("nowplaying.qualityToBeConfirmed"))
                if player.currentDegraded {
                    Text("· " + L.string("nowplaying.lossyQuality"))
                        .foregroundStyle(player.themeAmber)
                }
                if player.isLengthUnconfirmed {
                    Text("· " + L.string("nowplaying.lengthUnconfirmed"))
                }
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .lineLimit(2)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var sourceText: some View {
        if let credit = player.currentChannelCredit {
            Text(credit)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }
}

// MARK: - Mini player (spec §2)
//
// A 56pt capsule in real Liquid Glass on iOS 26
// (`.glassSurface(.regular.interactive(), in: Capsule())`, as
// in Yingxia's `MusicMiniPlayer`; ultraThinMaterial below iOS
// 26), rendered by the host above its tab bar (1.0.19 —
// `makeMiniPlayerView()`; the host reserves the 62pt bottom
// inset) — NOT iOS 26's tabViewBottomAccessory. Cover 34pt, title/artist,
// three 36pt buttons (play-pause / next / close). Tap the body
// opens Now Playing; a sideways swipe changes the song (left:
// next, right: previous), with the content following the finger
// and fading; past the ends of the queue it only gives a quarter.
// A long-press menu offers Stop only. No progress bar, no volume,
// no lyrics entry.

/// Yingxia's play/pause morph (MusicMiniPlayer): the symbol
/// cross-fades instead of swapping. The iOS 17 gate is gone:
/// the deployment target is iOS 17 since 1.0.41 (Jack
/// 2026-12-08 17:01 HST), so `.symbolEffect` is always there.
extension View {
    func playPauseSymbolTransition() -> some View {
        contentTransition(.symbolEffect(.replace))
    }
}

struct PlayerBar: View {
    let player: PlayerViewModel
    /// Yingxia `MusicMiniPlayer.inline`
    /// (App/MusicMiniPlayer.swift:45-47): the narrower form
    /// beside a minimized tab bar, in the system accessory
    /// slot. The slot owns the capsule's size and glass, so
    /// the inline form carries no frame/glass/outer padding
    /// of its own; the floating form is the 56pt capsule
    /// below.
    var inline = false
    /// In the system accessory slot (either placement): the
    /// slot is the capsule, so no 56pt frame, glass, or
    /// outer padding of its own — those belong only to the
    /// floating inset form (Yingxia
    /// App/MusicPlayerViews.swift:27-29 vs
    /// App/MusicMiniPlayer.swift:173-182).
    var inAccessory = false
    /// Jack 2026-12-21: Duo inner portrait inline
    /// accessory shows prev/next too (inline metrics
    /// kept, no Stop); phone inline stays play-only
    /// (Yingxia App/MusicMiniPlayer.swift:79-83).
    var showsInlineTransport = false
    /// Copied navigation-title ink in the system
    /// accessory (Jack 2026-12-26 16:21); nil — the
    /// floating form — follows the scheme as before.
    var ink: Color? = nil
    /// Plugin drawn form at the IPA system accessory
    /// slot's geometry: 48pt capsule at the slot's
    /// side inset in the host tab bar's column,
    /// expanded metrics (cover 34, title +
    /// artist, play/next/stop) unchanged. False --
    /// IPA floating form and the landscape Cover
    /// Flow capsule both forms share -- keeps
    /// Yingxia's 56pt/16 (Jack 2026-12-30).
    var accessorySized = false
    /// Detail cover verdict (Jack 2026-12-26 16:45):
    /// the floating strip takes the Yingxia on-demand
    /// scheme while a detail shows, as the accessory
    /// form does through the ink sync; nil off
    /// detail, scheme as before.
    @ObservedObject private var detailVerdict =
        AlohaDetailSchemeVerdict.shared
    @Environment(\.colorScheme) private var scheme
    private var resolvedInk: Color? {
        detailVerdict.isDark.map { $0 ? .white : .black }
            ?? ink
    }
    private var floating: Bool { !inAccessory && !inline }
    private var coverSize: CGFloat { inline ? 28 : 34 }
    /// Yingxia `MusicArtwork` (App/MusicMiniPlayer.swift:33):
    /// `max(4, size * 0.12)`, continuous — 4.08 at 34pt,
    /// 4 at the inline 28pt.
    private var coverRadius: CGFloat { max(4, coverSize * 0.12) }
    /// Yingxia `canAdvance` (App/MusicPlaybackSession.swift:561:
    /// `queue?.nextIndex(repeat: activeRepeat) != nil`;
    /// `nextIndex`, Sources/TVCore/MusicQueue.swift:178-181:
    /// next, or first again under Repeat All with >1 track).
    /// Aloha's `hasNext` is that same predicate over play
    /// order (PlaybackQueue.swift:103-105).
    private var canAdvance: Bool { player.canAdvanceToNext }
    /// Yingxia swipe-previous gate (App/MusicMiniPlayer.swift:102,109):
    /// `queue.hasPrevious` is plain `index > 0`
    /// (Sources/TVCore/MusicQueue.swift:30) — no Repeat-All
    /// wrap. Aloha's play-order position is that index.
    private var swipePreviousIndex: Int? {
        guard let queue = player.queue else { return nil }
        let position = queue.queuePosition.index - 1
        guard position > 0 else { return nil }
        return queue.order[position - 1]
    }
    /// How far the cover and title follow a sideways swipe, which
    /// changes the song.
    @State private var swipe: CGFloat = 0

    var body: some View {
        // Yingxia App/MusicMiniPlayer.swift:53-54: spacing
        // 10 inline, 12 floating, both rows.
        HStack(spacing: inline ? 10 : 12) {
            // Track info.
            HStack(spacing: inline ? 10 : 12) {
                // (1.0.81) A cached song's own cover file first —
                // Yingxia `PosterLoader`
                // (`App/GlassKit.swift:1471`).
                if let cover = player.currentTrack?.coverURL {
                    SavedCoverImage(remote: cover, local: player.currentLocalCoverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                    .frame(width: coverSize, height: coverSize)
                    .clipShape(RoundedRectangle(cornerRadius: coverRadius, style: .continuous))
                    // The next song's cover fades in over this
                    // one, as in Music, rather than cutting to it.
                    .id(cover)
                    .transition(.opacity)
                } else {
                    Image(systemName: "music.note")
                        .frame(width: coverSize, height: coverSize)
                        .background(Color.secondary.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: coverRadius, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(AlohaContentText.display(player.currentTrack?.title ?? ""))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(resolvedInk ?? .primary)
                        .lineLimit(1)
                    if let errorKey = player.errorKey {
                        // Yingxia `MusicMiniPlayer` (`App/MusicMiniPlayer.swift:58-59`): plain
                        // amber text, no tap — the retry is the middle button, not this line.
                        // `Brand.amber` is itself the theme's fourth
                        // decor colour (App/GlassKit.swift:630), and
                        // `themeAmber` is that same read — not the
                        // accent, so Jack's theme-accent exception
                        // does not move this problem tone.
                        Text(L.string(errorKey))
                            .font(.caption)
                            .foregroundStyle(player.themeAmber)
                            .lineLimit(1)
                    } else if !inline {
                        // Inline drops the artist line
                        // (App/MusicMiniPlayer.swift:60-62).
                        Text(AlohaContentText.display(player.currentTrack?.displayArtist ?? L.string("player.unknownArtist")))
                            .font(.caption)
                            .foregroundStyle(resolvedInk.map { $0.opacity(0.6) } ?? .secondary)
                            .lineLimit(1)
                    }
                }
            }
            // Swipe: the cover and title follow the finger and
            // fade; past the ends of the queue it only gives a
            // little (resistance), as in Yingxia.
            .offset(x: swipe)
            .opacity(1 - min(Double(abs(swipe)) / 120, 0.7))
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .animation(.easeInOut(duration: 0.35), value: player.currentCoverURL)

            Group {
                if inline, showsInlineTransport {
                    Button {
                        player.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.string("player.previous"))
                }
                // Yingxia `MusicMiniPlayer` (`App/MusicMiniPlayer.swift:76-81`): failure
                // first (retry), then resolving-and-not-playing (spinner), then play/pause.
                if player.errorKey != nil {
                    Button {
                        player.retryCurrentTrack()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.string("player.retry"))
                } else if player.isResolving, !player.isPlaying {
                    ProgressView()
                        .tint(resolvedInk ?? .primary)
                        .frame(width: 36, height: 36)
                } else {
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .playPauseSymbolTransition()
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.string(player.isPlaying ? "player.pause" : "player.play"))
                }
                // Next and Stop exist only in the floating
                // form (App/MusicMiniPlayer.swift:79-83);
                // inline keeps play/pause (or retry/spinner).
                if !inline || showsInlineTransport {
                    Button {
                        player.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canAdvance)
                    if !inline {
                    // Closes the strip without opening Now Playing
                    // first; playback stops (the resume point stays).
                    Button {
                        player.stop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    }
                }
            }
            .font(.title3)
            .foregroundStyle(resolvedInk ?? .primary)
        }
        // Yingxia App/MusicMiniPlayer.swift:87-91: 14pt in,
        // trailing 4 inline / 8 floating, full height of
        // whatever capsule holds it. The floating capsule is
        // the inset's own: 56pt frame, outer glass, gutter
        // (16, App/GlassKit.swift:646) sides, 8 bottom
        // (App/MusicPlayerViews.swift:27-29). In the
        // accessory the system capsule holds it (48pt beside
        // the minimized bar, :87-89) and none of that applies.
        .padding(.leading, 14)
        .padding(.trailing, inline ? 4 : 8)
        .frame(maxHeight: .infinity)
        .modifier(PlayerBarCapsule(floating: floating,
                                   height: accessorySized ? 48 : 56))
        // A tap anywhere on the strip opens Now Playing
        // (Yingxia `MusicMiniPlayer`, `App/MusicMiniPlayer.swift:92-94`:
        // `.contentShape(.rect)` + `onTapGesture` on the whole
        // strip — the buttons on it still take their own taps).
        .contentShape(.rect)
        .onTapGesture { player.openNowPlaying() }
        // A swipe across the strip changes the song: left for the
        // next, right for the one before.
        .simultaneousGesture(DragGesture(minimumDistance: 16)
            .onChanged { drag in
                let width = drag.translation.width
                guard abs(width) > abs(drag.translation.height) else { return }
                // Past the last song (or before the first) it only
                // gives a little (App/MusicMiniPlayer.swift:101-103):
                // left gates on `canAdvance`, right on plain
                // `index > 0` — no Repeat-All wrap for previous.
                let canMove = width < 0 ? canAdvance : swipePreviousIndex != nil
                swipe = canMove ? width : width / 4
            }
            .onEnded { drag in
                let width = drag.translation.width
                if abs(width) > 60, abs(width) > abs(drag.translation.height) * 2 {
                    if width < 0, canAdvance {
                        player.nextTrack()
                    } else if width > 0, let previous = swipePreviousIndex {
                        // Yingxia jumps straight to index-1
                        // (App/MusicMiniPlayer.swift:109): no
                        // wrap, and no restart-if-played-a-while
                        // (`previousTrack` does both).
                        player.playTrack(at: previous)
                    }
                }
                withAnimation(.spring(duration: 0.3)) { swipe = 0 }
            })
        .contextMenu {
            Button(role: .destructive) { player.stop() } label: {
                Label(L.string("player.stop"), menuIcon: "xmark")
            }
        }
        // The bar's buttons stay separate accessibility elements (Yingxia `MusicMiniPlayer`,
        // `App/MusicMiniPlayer.swift:116`): the bar itself is one element containing its children, so VoiceOver
        // reads the song and the buttons, not the bar as a single opaque control.
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(L.string("player.openNowPlaying"))) {
            player.openNowPlaying()
        }
        .accessibilityAction(named: Text(L.string("player.next"))) {
            player.nextTrack()
        }
        .accessibilityAction(named: Text(L.string("player.previous"))) {
            player.previousTrack()
        }
        .accessibilityAction(named: Text(L.string("player.stop"))) {
            player.stop()
        }
        // Outermost, as the inset caller applies it in
        // Yingxia: the gutter/bottom space is outside the
        // strip's tap/swipe/menu area.
        .modifier(PlayerBarOuterPadding(
            floating: floating,
            horizontal: 16,
            accessorySized: accessorySized))
        .environment(\.colorScheme,
                     detailVerdict.isDark.map {
                         $0 ? ColorScheme.dark : .light
                     } ?? scheme)
    }
}

/// The floating form's capsule (Yingxia
/// `MusicPlayerInset`, App/MusicPlayerViews.swift:27-28:
/// `.frame(height: 56).glassSurface(.regular.interactive(),
/// in: Capsule())`). Inline, the system accessory slot is
/// the capsule and this is identity.
private struct PlayerBarCapsule: ViewModifier {
    let floating: Bool
    var height: CGFloat = 56
    func body(content: Content) -> some View {
        if !floating {
            content
        } else {
            content
                .frame(height: height)
                .glassSurface(.regular.interactive(), in: Capsule())
        }
    }
}

/// The floating form's outer padding (Yingxia
/// App/MusicPlayerViews.swift:29: gutter sides — 16 on iOS,
/// App/GlassKit.swift:646 — and 8 bottom). Inline, the
/// accessory slot places the strip.
private struct PlayerBarOuterPadding: ViewModifier {
    let floating: Bool
    var horizontal: CGFloat = 16
    /// Plugin drawn form: centred in the host tab
    /// bar's content column at the IPA accessory
    /// slot's side inset in that column, the host
    /// tab bar treated as the plugin's own (Jack
    /// 2026-12-30 02:27 HST). Never window-sized:
    /// batchMW's window length + offset pushed the
    /// leading end off the screen edge.
    var accessorySized = false
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    func body(content: Content) -> some View {
        if !floating {
            content
        } else if accessorySized {
            content
                .padding(.horizontal,
                         orientation.drawnAccessorySideInset)
                .padding(.bottom, 8)
        } else {
            content
                .padding(.horizontal, horizontal)
                .padding(.bottom, 8)
        }
    }
}
