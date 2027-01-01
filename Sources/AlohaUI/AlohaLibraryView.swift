import SwiftUI
import UIKit

// MARK: - 音乐库 (Coda LibraryView, Jack 2026-12-12)
//
// Line-by-line port of Coda 0.1.7 (Wow-CaiCai/Coda)
// library page, rechecked element by element 2026-12-14.
// Only the colour theme is Aloha's: theme accent replaces
// Coda `Theme.accent`, theme panel replaces `.quaternary`,
// theme canvas/backdrop replaces `.background`/canvas;
// normal text and icons stay primary/secondary, accent only
// where Coda uses it (login line, disclosure chevrons).
// Data wiring is Aloha's (installed platform plugins'
// library@1 / mutations@1, the same calls Coda makes,
// ScriptPlatform+Capabilities.swift:119,146-147,500-541).
//
// Coda sources by section:
// - Page shell: Features/Pages/LibraryView.swift:68-122
//   (VStack spacing section=20, header inset/top, sections
//   only when a signed-in enabled platform exists, extras:
//   collections only then, play-ranking, listening report),
//   DesignSystem/Theme.swift:55-68,72-94,96-127 (spacing,
//   typography, contentInset phone 20 / pad 24, card 178),
//   Features/GlassTabBar.swift:29-38 (PhonePageLayout),
//   Features/Shared/ProfileDetailLayout.swift:14-37.
// - Account header: Features/Pages/LibraryAccountHeader.swift
//   :37-306 (height 100, avatar stack incl. wide fan-out
//   >=600, platform line, name/login, three shortcut tiers,
//   cloud disabled + opacity 0.4 when no signed-in cloud
//   platform :180-187, capsule 44 / circle 48, glass
//   :241-253), Core/Storage/AggregateMode.swift:91-109
//   (providers = signed-in enabled, hasCloud from them),
//   Features/Pages/AboutView.swift:112-132 (app icon),
//   DesignSystem/PlatformMark.swift:154-164 (mark).
// - Playlists/albums: Features/Shared/
//   AggregateLibrarySections.swift:1-656 (order, layout,
//   controls, merged grid / by-platform shelves, failures,
//   saved-albums shelf, long-press menu, rename/delete/
//   unsubscribe/create, reorder sheet, platform page
//   :60-104), DesignSystem/Cards.swift:61-76,138-217
//   (PlaylistCoverCard, CardGrid, error/empty states),
//   Features/Home/HomeView.swift:282-368 (CoverCardBody),
//   Features/Home/HomeCoverShelf.swift:4-27 (shelf),
//   Features/Shared/HorizontalPagingScrollView.swift:32-125
//   (shelf inset inside the scroller),
//   DesignSystem/Components.swift:8-15,113-151,155-204
//   (DisclosureChevron, SectionHeader, cover badges),
//   DesignSystem/ButtonStyles.swift:5-20,62-179,191-197,
//   241-249 (interactiveCard / headerPress / pressable),
//   Features/Pages/CollectionsView.swift:44-299 (tabs,
//   platform filter chips, album/artist walls, failures,
//   AlbumWallCard), Core/Storage/AggregateCollections
//   .swift:1-183 (cross-platform merge, per-platform
//   failures), Features/SidebarView.swift:492-836
//   (play-ranking page: header, period picker, states),
//   Features/Shared/TrackListScrollView.swift:553-571
//   (card loading skeleton), Core/Storage/ImageCache.swift
//   :473-491 (cover placeholder).
//
// Gaps (Aloha lacks the Coda data/feature; not invented):
// no artwork backdrop (theme canvas instead), cloud is a
// song list (no upload / cloud page), collections merge
// by normalized title+artist / artist name (Coda's
// SearchIdentity matching is richer), play ranking uses
// the first signed-in platform that serves it (Aloha has
// no single active platform), platform order is installed
// order (no user order), liked/own come from plugin
// flags. Aloha's phone cover-flow overlay is kept as an
// Aloha extra.

extension AlohaScriptPlatform {
    /// `userPlaylists()` (ScriptPlatform+Capabilities:119).
    func userPlaylists() async throws -> [AlohaPluginPlaylist] {
        AlohaPluginModels.playlists(
            try await call("library@1", "getUserPlaylists"), provider: provider)
    }
    /// `likedAlbums()` (:146-147).
    func userAlbums() async throws -> [AlohaPluginAlbum] {
        guard has("library@1", "getUserAlbums") else { return [] }
        return AlohaPluginModels.albums(
            try await call("library@1", "getUserAlbums"), provider: provider)
    }
    /// `likedArtists()` (ScriptPlatform+Capabilities:146-147).
    func userArtists() async throws -> [AlohaPluginArtist] {
        guard has("library@1", "getFollowedArtists") else { return [] }
        return AlohaPluginModels.artists(
            try await call("library@1", "getFollowedArtists"), provider: provider)
    }
    /// The liked-songs list among the account's playlists
    /// (Coda `isLikedSongsList`, Models.swift:112; the
    /// plugin flag rides in data, PluginModels.swift:61).
    nonisolated static func isLikedPlaylist(_ playlist: AlohaPluginPlaylist) -> Bool {
        playlist.title.contains("喜欢")
            || playlist.data[AlohaPluginModels.likedKey]?.bool == true
    }
    /// `likedSongs(among:)` (PlatformCapabilities.swift:
    /// 44-49): the contents of the 「我喜欢」 playlist.
    func likedSongs(among playlists: [AlohaPluginPlaylist]) async throws -> [AlohaPluginSong] {
        guard let liked = playlists.first(where: Self.isLikedPlaylist) else { return [] }
        let songs = try await playlistSongs(liked)
        AlohaPluginSongRegistry.shared.remember(songs)
        return songs
    }
    /// `cloudTracks()` (:772): items[].song.
    func cloudSongs() async throws -> [AlohaPluginSong] {
        let value = try await call("coda.cloud@1", "getCloudTracks")
        return AlohaPluginModels.items(value["items"] ?? value).compactMap {
            AlohaPluginModels.song($0["song"] ?? $0, provider: provider)
        }
    }
}

/// LibraryPlaylistOrder (AggregateLibrarySections:13-32).
private enum AlohaLibraryOrder {
    static let key = "aloha.libraryPlaylistOrder"
    static func apply(_ stored: String, to entries: [AlohaLibraryEntry]) -> [AlohaLibraryEntry] {
        let ids = stored.split(separator: "\n").map(String.init)
        guard !ids.isEmpty else { return entries }
        let rank = Dictionary(ids.enumerated().map { ($1, $0) },
                              uniquingKeysWith: { first, _ in first })
        return entries.filter { rank[$0.id] == nil }
            + entries.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
    }
}

/// LibraryPlaylistLayout (AggregateLibrarySections:34-58).
private enum AlohaLibraryLayout: String, CaseIterable, Identifiable {
    case merged, byPlatform
    var id: String { rawValue }
    var title: String {
        self == .merged ? L.string("coda.library.merged") : L.string("coda.library.byPlatform")
    }
    var symbol: String { self == .merged ? "square.grid.2x2" : "rectangle.grid.1x2" }
}

struct AlohaLibraryEntry: Identifiable, Hashable {
    let playlist: AlohaPluginPlaylist
    let platform: AlohaScriptPlatform
    var id: String { platform.provider + ":" + playlist.id }
    /// Hashable by identity alone (navigationDestination item):
    /// the platform is a class, so equality/hash use `id`.
    static func == (lhs: AlohaLibraryEntry, rhs: AlohaLibraryEntry) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    var isLiked: Bool { AlohaScriptPlatform.isLikedPlaylist(playlist) }
    var isOwn: Bool { playlist.isOwned == true }
}

/// One saved album with every platform it is saved on
/// (Coda `CollectedItem`, AggregateCollections.swift:5-70):
/// the version that stands for the group leads (first with
/// a cover), the rest follow in platform order.
struct AlohaCollectedAlbum: Identifiable {
    var hits: [(album: AlohaPluginAlbum, platform: AlohaScriptPlatform)]
    var id: String { hits[0].platform.provider + ":" + hits[0].album.id }
    var shown: AlohaPluginAlbum { hits[0].album }
    var platforms: [AlohaScriptPlatform] { hits.map(\.platform) }
}

/// One followed artist with every platform (same merge).
private struct AlohaCollectedArtist: Identifiable {
    var hits: [(artist: AlohaPluginArtist, platform: AlohaScriptPlatform)]
    var id: String { hits[0].platform.provider + ":" + hits[0].artist.id }
    var shown: AlohaPluginArtist { hits[0].artist }
    var platforms: [AlohaScriptPlatform] { hits.map(\.platform) }
}

@MainActor
private final class AlohaLibraryModel: ObservableObject {
    @Published var playlists: [String: [AlohaPluginPlaylist]] = [:]
    /// Every signed-in platform's liked songs, merged and
    /// deduped across platforms (Jack 2026-12-22: the
    /// 收藏 cards merge platform favorites like the
    /// artists card already did).
    @Published var likedSongs: [(song: AlohaPluginSong, platform: AlohaScriptPlatform)] = []
    @Published var albums: [AlohaCollectedAlbum] = []
    @Published var artists: [AlohaCollectedArtist] = []
    @Published var errors: [String: String] = [:]
    /// AggregateCollections.failures (:92-94), in platform order.
    @Published var collectionErrors: [(platform: AlohaScriptPlatform, message: String)] = []
    @Published var loading: Set<String> = []
    @Published var loadingCollections: Set<String> = []
    @Published private(set) var hasLoadedCollections = false

    private var likedSongsBy: [String: [(AlohaPluginSong, AlohaScriptPlatform)]] = [:]
    private var likedLoaded: Set<String> = []
    private var albumsBy: [String: [(AlohaPluginAlbum, AlohaScriptPlatform)]] = [:]
    private var artistsBy: [String: [(AlohaPluginArtist, AlohaScriptPlatform)]] = [:]
    private var collectionErrorBy: [String: String] = [:]
    private var collectionsLoaded: Set<String> = []
    /// The account each platform's data was loaded for; a
    /// different account signing in on the same platform
    /// must not inherit the previous account's lists
    /// (Coda keys libraries by userID, AggregateMode:218,
    /// AggregateCollections:106,141).
    private var stamps: [String: String] = [:]
    private var order: [String] = []
    private var platformsByID: [String: AlohaScriptPlatform] = [:]

    /// Coda `mode.loadingProviders` (AggregateMode:24): a
    /// signed-in library platform that has not answered yet
    /// is loading, so the empty state never flashes 暂无歌单
    /// before the first load lands.
    func isLoading(_ platform: AlohaScriptPlatform) -> Bool {
        loading.contains(platform.provider)
            || (platform.isSignedIn && platform.has("library@1", "getUserPlaylists")
                && playlists[platform.provider] == nil && errors[platform.provider] == nil)
    }

    /// CollectionsView.isLoading (:73): empty and either
    /// never loaded or a platform is still answering.
    var isLoadingCollections: Bool {
        albums.isEmpty && artists.isEmpty
            && (!hasLoadedCollections || !loadingCollections.isEmpty)
    }

    /// Signed-in enabled platforms only (Coda
    /// `AggregateMode.providers`, AggregateMode:92-94),
    /// loaded side by side so a slow one never holds back
    /// the rest (:206-214, AggregateCollections:102-114).
    func load(platforms: [AlohaScriptPlatform], force: Bool = false) async {
        order = platforms.map(\.provider)
        platformsByID = Dictionary(platforms.map { ($0.provider, $0) },
                                   uniquingKeysWith: { first, _ in first })
        let active = Set(order)
        for provider in Array(stamps.keys) where !active.contains(provider) {
            clear(provider)
        }
        rebuild()
        await withTaskGroup(of: Void.self) { group in
            for platform in platforms {
                group.addTask { await self.loadOne(platform, force: force) }
            }
        }
        hasLoadedCollections = true
        rebuild()
    }

    /// One platform again after a mutation (Coda
    /// `reloadLibrary(of:)`, AggregateLibrarySections
    /// :358-366): only that platform, not the whole page.
    func reload(_ platform: AlohaScriptPlatform, platforms: [AlohaScriptPlatform]) async {
        order = platforms.map(\.provider)
        platformsByID[platform.provider] = platform
        await loadOne(platform, force: true)
        rebuild()
    }

    /// Collections failure retry (CollectionsView:269-278):
    /// that platform's collections only.
    func reloadCollections(_ platform: AlohaScriptPlatform, platforms: [AlohaScriptPlatform]) async {
        order = platforms.map(\.provider)
        platformsByID[platform.provider] = platform
        await loadCollections(platform, force: true)
        rebuild()
    }

    private func clear(_ provider: String) {
        playlists[provider] = nil
        likedSongsBy[provider] = nil
        likedLoaded.remove(provider)
        errors[provider] = nil
        albumsBy[provider] = nil
        artistsBy[provider] = nil
        collectionErrorBy[provider] = nil
        collectionsLoaded.remove(provider)
        stamps[provider] = nil
    }

    private func loadOne(_ platform: AlohaScriptPlatform, force: Bool) async {
        let userID = platform.activeUserID
        if stamps[platform.provider] != userID {
            clear(platform.provider)
            stamps[platform.provider] = userID
        }
        if platform.has("library@1", "getUserPlaylists"),
           force || playlists[platform.provider] == nil {
            loading.insert(platform.provider)
            do {
                playlists[platform.provider] = try await platform.userPlaylists()
                errors[platform.provider] = nil
            } catch { errors[platform.provider] = error.localizedDescription }
            loading.remove(platform.provider)
        }
        if let lists = playlists[platform.provider],
           force || !likedLoaded.contains(platform.provider) {
            do {
                likedSongsBy[platform.provider] =
                    try await platform.likedSongs(among: lists).map { ($0, platform) }
                likedLoaded.insert(platform.provider)
            } catch {
                // Keep whatever was there; the playlists
                // error line already says the platform
                // failed, and a retry comes with refresh.
                if likedSongsBy[platform.provider] == nil {
                    likedSongsBy[platform.provider] = []
                }
            }
            rebuild()
        }
        await loadCollections(platform, force: force)
    }

    /// AggregateCollections.load (:116-161): albums and
    /// artists side by side, each only when the platform
    /// serves it; a failure keeps the other half and says
    /// so (auth-required verbatim, else the generic hint).
    private func loadCollections(_ platform: AlohaScriptPlatform, force: Bool) async {
        let servesAlbums = platform.has("library@1", "getUserAlbums")
        let servesArtists = platform.has("library@1", "getFollowedArtists")
        guard servesAlbums || servesArtists else { return }
        guard force || !collectionsLoaded.contains(platform.provider) else { return }
        loadingCollections.insert(platform.provider)
        var failure: Error?
        if servesAlbums {
            do {
                albumsBy[platform.provider] = try await platform.userAlbums().map { ($0, platform) }
            } catch { failure = error }
        }
        if servesArtists {
            do {
                artistsBy[platform.provider] = try await platform.userArtists().map { ($0, platform) }
            } catch { failure = failure ?? error }
        }
        collectionsLoaded.insert(platform.provider)
        loadingCollections.remove(platform.provider)
        if let failure {
            let pluginError = failure as? AlohaPluginError
            collectionErrorBy[platform.provider] = pluginError?.code == "auth-required"
                ? failure.localizedDescription
                : L.string("coda.library.collectionsFailed")
        } else {
            collectionErrorBy[platform.provider] = nil
        }
        rebuild()
    }

    /// Own playlists of every signed-in platform (the
    /// liked list excluded — it is 我喜欢的歌曲), in
    /// platform order (Coda AggregateMode.playlists(of:)
    /// :271-276 created tier).
    var ownPlaylists: [AlohaLibraryEntry] {
        order.flatMap { provider in
            (playlists[provider] ?? []).compactMap { playlist in
                guard playlist.isOwned == true,
                      !AlohaScriptPlatform.isLikedPlaylist(playlist),
                      let platform = platformsByID[provider] else { return nil }
                return AlohaLibraryEntry(playlist: playlist, platform: platform)
            }
        }
    }
    /// Subscribed (saved) playlists, liked list excluded
    /// (Coda saved tier, AggregateMode.swift:275).
    var subscribedPlaylists: [AlohaLibraryEntry] {
        order.flatMap { provider in
            (playlists[provider] ?? []).compactMap { playlist in
                guard playlist.isSubscribed == true,
                      !AlohaScriptPlatform.isLikedPlaylist(playlist),
                      let platform = platformsByID[provider] else { return nil }
                return AlohaLibraryEntry(playlist: playlist, platform: platform)
            }
        }
    }

    private func rebuild() {
        likedSongs = Self.mergeLikedSongs(order.compactMap { likedSongsBy[$0] })
        albums = Self.mergeAlbums(order.compactMap { albumsBy[$0] }, order: order)
        artists = Self.mergeArtists(order.compactMap { artistsBy[$0] }, order: order)
        collectionErrors = order.compactMap { provider in
            guard let message = collectionErrorBy[provider],
                  let platform = platformsByID[provider] else { return nil }
            return (platform: platform, message: message)
        }
    }

    /// Liked songs merged rank side-by-side like the
    /// collections merge; the same title+artists on
    /// another platform is the same song, first wins.
    static func mergeLikedSongs(
        _ sources: [[(AlohaPluginSong, AlohaScriptPlatform)]]
    ) -> [(song: AlohaPluginSong, platform: AlohaScriptPlatform)] {
        var merged: [(song: AlohaPluginSong, platform: AlohaScriptPlatform)] = []
        var seen: Set<String> = []
        for rank in 0..<(sources.map(\.count).max() ?? 0) {
            for source in sources where rank < source.count {
                let (song, platform) = source[rank]
                guard seen.insert(platform.provider + ":" + song.id).inserted else { continue }
                let key = normalize(song.title) + "|" + normalize(song.artists)
                guard !merged.contains(where: {
                    normalize($0.song.title) + "|" + normalize($0.song.artists) == key
                }) else { continue }
                merged.append((song, platform))
            }
        }
        return merged
    }

    /// CollectedItem.merge (:18-61): the platforms' lists
    /// are taken side by side by rank (each lists its
    /// latest save first), same title+artist groups merge,
    /// a platform's second namesake stays its own release,
    /// the shown version prefers a cover.
    static func mergeAlbums(
        _ sources: [[(AlohaPluginAlbum, AlohaScriptPlatform)]], order: [String]
    ) -> [AlohaCollectedAlbum] {
        var groups: [[(album: AlohaPluginAlbum, platform: AlohaScriptPlatform)]] = []
        var seen: Set<String> = []
        for rank in 0..<(sources.map(\.count).max() ?? 0) {
            for source in sources where rank < source.count {
                let (album, platform) = source[rank]
                guard seen.insert(platform.provider + ":" + album.id).inserted else { continue }
                let key = normalize(album.title) + "|" + normalize(album.artistName)
                if let index = groups.firstIndex(where: {
                    normalize($0[0].album.title) + "|" + normalize($0[0].album.artistName) == key
                        && !$0.contains { $0.platform.provider == platform.provider }
                }) {
                    groups[index].append((album, platform))
                } else {
                    groups.append([(album, platform)])
                }
            }
        }
        return groups.map { hits in
            AlohaCollectedAlbum(hits: leadFirst(hits, order: order) { $0.album.coverURL != nil })
        }
    }

    private static func mergeArtists(
        _ sources: [[(AlohaPluginArtist, AlohaScriptPlatform)]], order: [String]
    ) -> [AlohaCollectedArtist] {
        var groups: [[(artist: AlohaPluginArtist, platform: AlohaScriptPlatform)]] = []
        var seen: Set<String> = []
        for rank in 0..<(sources.map(\.count).max() ?? 0) {
            for source in sources where rank < source.count {
                let (artist, platform) = source[rank]
                guard seen.insert(platform.provider + ":" + artist.id).inserted else { continue }
                let key = normalize(artist.name)
                if let index = groups.firstIndex(where: {
                    normalize($0[0].artist.name) == key
                        && !$0.contains { $0.platform.provider == platform.provider }
                }) {
                    groups[index].append((artist, platform))
                } else {
                    groups.append([(artist, platform)])
                }
            }
        }
        return groups.map { hits in
            AlohaCollectedArtist(hits: leadFirst(hits, order: order) { $0.artist.coverURL != nil })
        }
    }

    private static func leadFirst<Hit>(
        _ hits: [Hit], order: [String], prefers: (Hit) -> Bool
    ) -> [Hit] where Hit == (album: AlohaPluginAlbum, platform: AlohaScriptPlatform) {
        lead(hits, order: order, prefers: prefers) { $0.platform.provider }
    }

    private static func leadFirst<Hit>(
        _ hits: [Hit], order: [String], prefers: (Hit) -> Bool
    ) -> [Hit] where Hit == (artist: AlohaPluginArtist, platform: AlohaScriptPlatform) {
        lead(hits, order: order, prefers: prefers) { $0.platform.provider }
    }

    private static func lead<Hit>(
        _ hits: [Hit], order: [String], prefers: (Hit) -> Bool, provider: (Hit) -> String
    ) -> [Hit] {
        let shown = hits.firstIndex(where: prefers) ?? 0
        var others = hits
        let lead = others.remove(at: shown)
        others.sort {
            (order.firstIndex(of: provider($0)) ?? 0) < (order.firstIndex(of: provider($1)) ?? 0)
        }
        return [lead] + others
    }

    static func normalize(_ text: String) -> String {
        text.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }
}


// MARK: - Platform favorites snapshot (Jack 2026-12-22)

/// One load of every signed-in platform's favorites for
/// the three liked pages, the same side-by-side shape
/// MusicLikedArtistsView loads followed artists with
/// (AggregateCollections.swift:103-114): liked songs
/// (the 「我喜欢」 list contents, PlatformCapabilities
/// .swift:44-49), saved albums merged across platforms
/// (AggregateCollections.swift:20-56), own and
/// subscribed playlists (AggregateMode.swift:271-276).
/// A platform that serves none of it, or is signed out,
/// contributes nothing — no invented data. Failures
/// keep the other platforms and say so (auth-required
/// verbatim, else the generic hint).
struct AlohaPlatformFavorites {
    var likedSongs: [(song: AlohaPluginSong, platform: AlohaScriptPlatform)] = []
    var albums: [AlohaCollectedAlbum] = []
    var ownPlaylists: [AlohaLibraryEntry] = []
    var subscribedPlaylists: [AlohaLibraryEntry] = []
    var failures: [(platform: AlohaScriptPlatform, message: String)] = []
}

@MainActor
enum AlohaPlatformFavoritesLoader {
    static var platforms: [AlohaScriptPlatform] {
        AlohaPluginManager.shared.browsingPlatforms.filter(\.isSignedIn)
    }
    static var taskID: String {
        platforms.map { "\($0.provider):\($0.activeUserID)" }.joined(separator: "|")
    }

    static func load() async -> AlohaPlatformFavorites {
        let platforms = platforms
        var result = AlohaPlatformFavorites()
        var likedBy: [String: [(AlohaPluginSong, AlohaScriptPlatform)]] = [:]
        var albumsBy: [String: [(AlohaPluginAlbum, AlohaScriptPlatform)]] = [:]
        await withTaskGroup(of: (String, AlohaPlatformFavorites, String?).self) { group in
            for platform in platforms {
                let hasPlaylists = platform.has("library@1", "getUserPlaylists")
                let hasAlbums = platform.has("library@1", "getUserAlbums")
                group.addTask {
                    var one = AlohaPlatformFavorites()
                    var failure: Error?
                    if hasPlaylists {
                        do {
                            let lists = try await platform.userPlaylists()
                            one.ownPlaylists = lists.compactMap { playlist in
                                guard playlist.isOwned == true,
                                      !AlohaScriptPlatform.isLikedPlaylist(playlist)
                                else { return nil }
                                return AlohaLibraryEntry(playlist: playlist, platform: platform)
                            }
                            one.subscribedPlaylists = lists.compactMap { playlist in
                                guard playlist.isSubscribed == true,
                                      !AlohaScriptPlatform.isLikedPlaylist(playlist)
                                else { return nil }
                                return AlohaLibraryEntry(playlist: playlist, platform: platform)
                            }
                            one.likedSongs = try await platform.likedSongs(among: lists)
                                .map { ($0, platform) }
                        } catch { failure = error }
                    }
                    if hasAlbums {
                        do {
                            let albums = try await platform.userAlbums()
                            one.albums = albums.map {
                                AlohaCollectedAlbum(hits: [(album: $0, platform: platform)])
                            }
                        } catch { failure = failure ?? error }
                    }
                    let message = failure.map { error in
                        (error as? AlohaPluginError)?.code == "auth-required"
                            ? error.localizedDescription
                            : L.string("coda.library.collectionsFailed")
                    }
                    return (platform.provider, one, message)
                }
            }
            for await (provider, one, message) in group {
                likedBy[provider] = one.likedSongs
                albumsBy[provider] = one.albums.map { ($0.shown, $0.hits[0].platform) }
                result.ownPlaylists += one.ownPlaylists
                result.subscribedPlaylists += one.subscribedPlaylists
                if let message,
                   let platform = platforms.first(where: { $0.provider == provider }) {
                    result.failures.append((platform, message))
                }
            }
        }
        let order = platforms.map(\.provider)
        result.likedSongs = AlohaLibraryModel.mergeLikedSongs(
            order.compactMap { likedBy[$0] })
        result.albums = AlohaLibraryModel.mergeAlbums(
            order.compactMap { albumsBy[$0] }, order: order)
        // Platform order, not answer order.
        result.ownPlaylists.sort {
            (order.firstIndex(of: $0.platform.provider) ?? 0)
                < (order.firstIndex(of: $1.platform.provider) ?? 0)
        }
        result.subscribedPlaylists.sort {
            (order.firstIndex(of: $0.platform.provider) ?? 0)
                < (order.firstIndex(of: $1.platform.provider) ?? 0)
        }
        result.failures.sort {
            (order.firstIndex(of: $0.platform.provider) ?? 0)
                < (order.firstIndex(of: $1.platform.provider) ?? 0)
        }
        return result
    }

    /// Dedup keys shared by the cards and the pages: the
    /// collections merge identity (normalized title +
    /// artist), a playlist by normalized title.
    static func songKey(title: String, artist: String?) -> String {
        AlohaLibraryModel.normalize(title) + "|"
            + AlohaLibraryModel.normalize(artist ?? "")
    }
    static func titleKey(_ title: String) -> String {
        AlohaLibraryModel.normalize(title)
    }
}

// MARK: - Press feedback (Coda ButtonStyles.swift:5-20,62-179,191-197,241-249)

/// TouchPressEffect (:164-179) + ScalePressFeedback
/// (:80-88): dip on press, springy release; Reduce Motion
/// keeps only the dimming.
private struct AlohaLibraryPressReader: ButtonStyle {
    let scale: CGFloat
    let dimming: Double
    let anchor: UnitPoint
    let pulsing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || pulsing
        return configuration.label
            .scaleEffect(pressed && !reduceMotion ? scale : 1, anchor: anchor)
            .opacity(pressed ? dimming : 1)
            .animation(pressed ? .easeOut(duration: 0.12)
                               : (reduceMotion ? .easeOut(duration: 0.15)
                                               : .spring(response: 0.35, dampingFraction: 0.7)),
                       value: pressed)
    }
}

/// PulsePressButton (:106-151): inside a scroll view a quick
/// tap never publishes `isPressed`, so the tap itself plays
/// a 110ms pulse; opening actions wait 90ms so the dip is
/// seen before the push (PulsePress, :62-72).
private struct AlohaLibraryPulseButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let scale: CGFloat
    let dimming: Double
    let anchor: UnitPoint
    let openDelay: Duration
    @State private var pulsing = false
    @State private var pulseTask: Task<Void, Never>?
    @State private var actionPending = false

    var body: some View {
        Button(role: configuration.role, action: tap) { configuration.label }
            .buttonStyle(AlohaLibraryPressReader(scale: scale, dimming: dimming,
                                                 anchor: anchor, pulsing: pulsing))
            .onDisappear {
                pulseTask?.cancel()
                pulseTask = nil
                pulsing = false
                actionPending = false
            }
    }

    private func tap() {
        guard !actionPending else { return }
        pulseTask?.cancel()
        pulsing = true
        let trigger = configuration.trigger
        if openDelay > .zero { actionPending = true } else { trigger() }
        let delay = openDelay
        pulseTask = Task { @MainActor in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                actionPending = false
                if !Task.isCancelled { trigger() }
            }
            let remaining = Duration.milliseconds(110) - delay
            if remaining > .zero {
                try? await Task.sleep(for: remaining)
                if !Task.isCancelled { pulsing = false }
            } else {
                pulsing = false
            }
        }
    }
}

private struct AlohaLibraryPressStyle: PrimitiveButtonStyle {
    var scale: CGFloat
    var dimming: Double
    var anchor: UnitPoint = .center
    var openDelay: Duration = .zero

    func makeBody(configuration: Configuration) -> some View {
        AlohaLibraryPulseButton(configuration: configuration, scale: scale,
                                dimming: dimming, anchor: anchor, openDelay: openDelay)
    }

    /// PressableButtonStyle (:242-249): shortcuts.
    static var pressable: Self { Self(scale: 0.9, dimming: 0.7) }
    /// InteractiveCardStyle on iOS (:15-18): cover cards.
    static var interactiveCard: Self {
        Self(scale: 0.96, dimming: 0.85, openDelay: .milliseconds(90))
    }
    /// HeaderPressStyle (:192-197): section titles.
    static var headerPress: Self {
        Self(scale: 0.97, dimming: 0.5, anchor: .leading, openDelay: .milliseconds(90))
    }
}

/// Coda `Destination` library pushes (Navigation.swift:
/// 143,165,287-292): the landscape bar's 云盘/收藏
/// shortcuts push these on the library stack
/// (IOSMainWindow.swift:1293-1303 `applyShortcut`:
/// library tab, path = [.cloud] / [.collections]) —
/// neither lands on the library root, and 收藏 is the
/// collections page （收藏的专辑/歌手）, not 喜欢的歌曲.
/// Coda's trailing shortcuts are all destinations in
/// the one library path (GlassTabBar.swift:375-380
/// `LandscapeShortcut.library(Destination)`, trailing
/// cloud/recents/downloaded/collections;
/// IOSMainWindow.swift:1293-1305 `libraryPath =
/// [destination]`, back pops it :1015). Aloha folded
/// recents/downloaded into More as sections of their
/// own, so a stale More top resurfaced instead of the
/// tapped page and its row publisher never landed —
/// mutual crossing + blank page (Jack 2026-12-16,
/// still so in 295). All four are library routes now.
enum AlohaLibraryRoute: Hashable {
    case cloud, recents, downloaded, collections
}

private enum AlohaLibraryDestination: Hashable {
    case recents, downloads, collections, ranking, report
    case platform(String), playlist(String), album(String)
}

/// A pushed page's own playlist destination, so opening a
/// card there pushes over it instead of replacing it
/// (Coda openDestination pushes, Navigation.swift:148-173).
private struct AlohaLibraryPlaylistHost<Content: View>: View {
    let viewModel: AlohaViewModel
    @ViewBuilder let content: (@escaping (AlohaLibraryEntry) -> Void) -> Content
    @State private var openEntry: AlohaLibraryEntry?

    var body: some View {
        content { openEntry = $0 }
            .navigationDestination(item: $openEntry) { entry in
                AlohaPluginPlaylistView(playlist: entry.playlist, platform: entry.platform,
                                        viewModel: viewModel, current: .library)
            }
    }
}

struct AlohaLibraryView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// Observed directly (not only through the view model) so a
    /// colour-theme change recolours this page at once, like the
    /// settings pages that observe the store themselves.
    @ObservedObject private var settingsStore: PluginSettingsStore

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var accent: Color { settingsStore.settings.themeAccent }
    private var panel: Color { settingsStore.settings.themePanel }
    private var canvas: Color { settingsStore.settings.themeCanvas }
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    /// Login/logout republishes the account store; without
    /// observing it the header (and the cloud shortcut's
    /// dimmed state) kept the state from when the page was
    /// first built, because a platform's session itself is
    /// not published.
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @StateObject private var model = AlohaLibraryModel()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AlohaLibraryOrder.key) private var storedOrder = ""
    @AppStorage("aloha.libraryPlaylistLayout") private var layout = AlohaLibraryLayout.merged
    @State private var headerWidth: CGFloat = 0
    /// Shortcut row measurement (LibraryAccountHeader
    /// :49-53,140-188): static rulers, never ViewThatFits.
    @State private var shortcutsWidth: CGFloat = 0
    @State private var fullRowWidth: CGFloat = .infinity
    @State private var mainRowWidth: CGFloat = .infinity
    /// Coda openDestination (LibraryView:86-122,
    /// Navigation.swift:148-173): shortcuts and headers are
    /// Buttons setting a destination held by this page, so
    /// rotation/background rebuilding the header row (tier
    /// switch) never pops the pushed subpage.
    @State private var destination: AlohaLibraryDestination?
    @State private var reordering = false
    @State private var renaming: AlohaLibraryEntry?
    @State private var renameText = ""
    @State private var removing: AlohaLibraryEntry?
    @State private var creatingFor: AlohaScriptPlatform?
    @State private var newName = ""
    @State private var cloudPage: AlohaSongsPageRequest?
    @State private var coverFlowEntry: AlohaLibraryEntry?
    @State private var actionError: String?
    /// Coda LibraryView showLogin (:90) + IOSMainWindow
    /// loginSheet (:906): 登录 Aloha pops the login sheet,
    /// it does not push account management.
    @State private var showLogin = false
    @StateObject private var loginSession = AlohaPlatformLoginSession()
    /// LibraryView:14,24-58: the phone settings gear and
    /// its sheet (title 设置, 完成 to close).
    @State private var showSettings = false

    /// PhonePageLayout.contentInset (GlassTabBar:30) over
    /// Theme.Layout.contentInset (Theme:97-103): phone 20,
    /// pad 24.
    /// PhonePageLayout.isEnabled (GlassTabBar:29-39):
    /// phone idiom or a compact window; contentInset is
    /// then phonePage=20, else Layout.contentInset
    /// (Theme:97-103). LibraryView.isPhone (:12-13) is
    /// this same value (gear :24-35, ranking :113-117).
    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            || horizontalSizeClass == .compact
    }
    private var contentInset: CGFloat { isPhone ? 20 : 24 }

    private var platforms: [AlohaScriptPlatform] { manager.browsingPlatforms }
    /// AggregateMode.providers (AggregateMode:92-94):
    /// signed-in and enabled platforms.
    private var signedIn: [AlohaScriptPlatform] { platforms.filter(\.isSignedIn) }
    /// AggregateMode.hasCloud (:109): any signed-in enabled
    /// platform with a music cloud drive.
    private var hasCloud: Bool {
        signedIn.contains { $0.descriptor.supports("cloud") }
    }

    /// LibraryView:113-117: the play-ranking extra shows
    /// on phone when the account platform serves it. Aloha
    /// has no single active platform, so the first
    /// signed-in platform serving it stands in.
    private var rankingPlatform: AlohaScriptPlatform? {
        guard isPhone else { return nil }
        return signedIn.first {
            $0.descriptor.supports("playRanking")
                && ($0.has("coda.stats@1", "getPlayRanking")
                    || $0.has("coda.stats@1", "getListeningRank"))
        }
    }

    /// defaultEntries (AggregateLibrarySections:262-273):
    /// liked first, then created, then saved.
    private var entries: [AlohaLibraryEntry] {
        let all = signedIn.flatMap { platform in
            (model.playlists[platform.provider] ?? []).map {
                AlohaLibraryEntry(playlist: $0, platform: platform)
            }
        }
        func rank(_ entry: AlohaLibraryEntry) -> Int {
            entry.isLiked ? 0 : (entry.isOwn ? 1 : 2)
        }
        let ranked = (0...2).flatMap { value in all.filter { rank($0) == value } }
        return AlohaLibraryOrder.apply(storedOrder, to: ranked)
    }

    var body: some View {
        // LibraryView.libraryPage (:68-84): VStack spacing
        // section=20; header inset + top component=16;
        // sections only when providers is non-empty — logged
        // out, the header stands alone (no empty text).
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // In-page large title (Jack 2026-12-25),
                // taking the header's old top 16; stack
                // spacing 20 folded to the 12pt gap.
                AlohaPageLargeTitle(title: L.string("coda.library"))
                    .padding(.horizontal, contentInset)
                    .padding(.top, 16)
                    .padding(.bottom, -8)
                accountHeader
                    .padding(.horizontal, contentInset)
                if !signedIn.isEmpty {
                    playlistSection
                    if !model.albums.isEmpty { albumSection }
                }
            }
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .toolbar {
            if isPhone {
                ToolbarItem(placement: .primaryAction) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(L.string("settings.title"))
                }
            }
        }
        .refreshable { await model.load(platforms: signedIn, force: true) }
        .task(id: signedIn.map {
            "\($0.provider):\($0.activeUserID):\($0.has("library@1", "getUserPlaylists") ? 1 : 0)"
        }.joined(separator: "|")) {
            await model.load(platforms: signedIn)
        }
        .navigationDestination(item: $cloudPage) { request in
            AlohaPluginSongsView(request: request, viewModel: viewModel)
        }
        .navigationDestination(for: AlohaLibraryRoute.self) { route in
            switch route {
            case .cloud:
                AlohaCloudSongsView(viewModel: viewModel)
            case .recents:
                HistoryAllView(viewModel: viewModel)
            case .downloaded:
                AlohaDownloadsEntryView(viewModel: viewModel)
            case .collections:
                collectionsPage
            }
        }
        .navigationDestination(item: $destination) { destination in
            libraryDestination(destination)
        }
        // Landscape Cover Flow over the library playlists
        // (Jack 2026-12-13: the dark page is the correct
        // landscape page, empty state included).
        .alohaPhoneCoverFlow(
            title: L.string("coda.library"),
            items: entries.map { entry in
                AlohaCoverFlowItem(id: entry.id, coverURL: entry.playlist.coverURL,
                                   title: entry.playlist.title,
                                   subtitle: entry.platform.descriptor.name)
            },
            isLoading: false,
            settings: settingsStore.settings,
            player: viewModel.player, current: .library,
            allowsEmpty: true,
            onPlay: { index in
                if entries.indices.contains(index) { coverFlowEntry = entries[index] }
            },
            onOpen: { index in
                if entries.indices.contains(index) { coverFlowEntry = entries[index] }
            })
        .navigationDestination(item: $coverFlowEntry) { entry in
            AlohaPluginPlaylistView(playlist: entry.playlist, platform: entry.platform,
                                    viewModel: viewModel, current: .library)
        }
        .alert(L.string("coda.library.actionFailed"), isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button(L.string("coda.ok"), role: .cancel) {}
        } message: { Text(actionError ?? "") }
        .sheet(isPresented: $showLogin, onDismiss: { loginSession.end() }) {
            AlohaLoginSheet(settingsStore: settingsStore,
                            initialSource: manager.enabledSources.first?.source.id ?? "",
                            addsAccount: false, session: loginSession)
        }
        .onChange(of: loginSession.isFinished) { if $0 { showLogin = false } }
        .sheet(isPresented: $showSettings) { settingsSheet }
    }

    @ViewBuilder
    private func libraryDestination(_ destination: AlohaLibraryDestination) -> some View {
        switch destination {
        case .recents:
            HistoryAllView(viewModel: viewModel)
        case .downloads:
            AlohaDownloadsEntryView(viewModel: viewModel)
        case .collections:
            collectionsPage
        case .ranking:
            if let rankingPlatform { playRankingPage(rankingPlatform) }
        case .report:
            AlohaListeningReportView(viewModel: viewModel)
        case .platform(let provider):
            if let platform = signedIn.first(where: { $0.provider == provider }) {
                platformPage(platform, entries.filter { $0.platform === platform })
            }
        case .playlist(let id):
            if let entry = entries.first(where: { $0.id == id }) {
                AlohaPluginPlaylistView(playlist: entry.playlist, platform: entry.platform,
                                        viewModel: viewModel, current: .library)
            }
        case .album(let id):
            if let item = model.albums.first(where: { $0.id == id }) {
                AlohaPluginAlbumView(album: item.shown, platform: item.hits[0].platform,
                                     viewModel: viewModel, current: .collections)
            }
        }
    }

    /// LibraryView:36-58 settings sheet. In the app the
    /// settings page is a pushed page with no stack of its
    /// own, so the sheet gives it one plus 完成; in the
    /// plugin it already carries both.
    @ViewBuilder
    private var settingsSheet: some View {
        #if ALOHA_APP
        NavigationStack {
            SettingsView(settingsStore: viewModel.settingsStore,
                         subscription: viewModel.subscription,
                         lxSources: viewModel.lxSources,
                         extSources: viewModel.extSources,
                         healthStore: viewModel.healthStore,
                         player: viewModel.player,
                         ownModel: MusicOwnModel.shared,
                         dataDirectory: viewModel.context.dataDirectory,
                         viewModel: viewModel)
                .navigationTitle("")
                .alohaHiddenNavigationBarBackground()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L.string("coda.done")) { showSettings = false }
                    }
                }
        }
        #else
        SettingsView(settingsStore: viewModel.settingsStore,
                     subscription: viewModel.subscription,
                     lxSources: viewModel.lxSources,
                     extSources: viewModel.extSources,
                     healthStore: viewModel.healthStore,
                     player: viewModel.player,
                     ownModel: MusicOwnModel.shared,
                     dataDirectory: viewModel.context.dataDirectory,
                     viewModel: viewModel)
        #endif
    }

    // MARK: Account header (LibraryAccountHeader:37-306)

    private var accountHeader: some View {
        // HStack spacing component=16, height 100 (:53,60-72);
        // the header's width decides the avatar fan-out.
        HStack(alignment: .center, spacing: 16) {
            avatarStack
            VStack(alignment: .leading, spacing: 0) {
                platformLine
                Spacer(minLength: 2)
                nameLine
                Spacer(minLength: 2)
                shortcuts
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 100)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { headerWidth = $0 }
    }

    /// LibraryAvatarStack (:258-306): wide (>=600) every
    /// avatar side by side at step 40, full size and opacity;
    /// narrow at most two peek out (step 14, scaled down,
    /// faded). The ring is the canvas colour; the placeholder
    /// fill is panel (Coda .quaternary).
    private var avatarStack: some View {
        let side: CGFloat = 100
        let fansOut = headerWidth >= 600
        let step: CGFloat = fansOut ? side * 0.4 : 14
        let behind = min(max(signedIn.count - 1, 0), fansOut ? signedIn.count : 2)
        return ZStack(alignment: .leading) {
            if signedIn.isEmpty {
                avatarPlaceholder.frame(width: side, height: side).clipShape(Circle())
            }
            ForEach(Array(signedIn.prefix(behind + 1).enumerated()), id: \.element.provider) { depth, platform in
                Group {
                    if let avatar = platform.sessionProfile?.avatarURL,
                       let url = URL(string: avatar) {
                        CachedCoverImage(url: url) { $0.resizable().scaledToFill() }
                            placeholder: { avatarPlaceholder }
                    } else { avatarPlaceholder }
                }
                .frame(width: side, height: side)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(canvas, lineWidth: depth == 0 ? 0 : 2))
                .scaleEffect(fansOut ? 1 : 1 - CGFloat(depth) * 0.12, anchor: .trailing)
                .offset(x: CGFloat(depth) * step)
                .opacity(fansOut || depth == 0 ? 1 : 0.75 - Double(depth) * 0.15)
                .zIndex(Double(signedIn.count - depth))
            }
        }
        .frame(width: side + CGFloat(behind) * step, height: side, alignment: .leading)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: fansOut)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(signedIn.isEmpty
            ? L.string("accounts.notLoggedIn")
            : signedIn.map { $0.sessionProfile?.nickname ?? $0.descriptor.name }
                .joined(separator: "、"))
    }

    private var avatarPlaceholder: some View {
        ZStack {
            Rectangle().fill(panel)
            Image(systemName: "person.fill").font(.system(size: 40)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var platformLine: some View {
        // (:75-106) height 16, secondary; logged out the app
        // icon (16, radius 4) and the app's name.
        Group {
            if signedIn.count > 1 {
                HStack(spacing: 6) {
                    ForEach(signedIn, id: \.provider) { platform in
                        AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                          shortName: platform.descriptor.shortName,
                                          name: platform.descriptor.name, size: 16)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(signedIn.map(\.descriptor.name).joined(separator: "、"))
            } else if let platform = signedIn.first {
                HStack(spacing: 6) {
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 16)
                    Text(platform.descriptor.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            } else {
                HStack(spacing: 6) {
                    Image(currentIconArt)
                        .resizable().scaledToFit()
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .accessibilityHidden(true)
                    Text(verbatim: "Aloha").font(.system(size: 13, weight: .medium)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(height: 16)
        .foregroundStyle(.secondary)
    }

    /// Artwork of the icon in use (SettingsView account card).
    private var currentIconArt: String {
        #if ALOHA_APP
        AlohaAppIcon.currentArt
        #else
        "AlohaIconArt-B"
        #endif
    }

    @ViewBuilder
    private var nameLine: some View {
        // (:108-126) nickname 22 bold, else 登录 Aloha 20 bold
        // in the accent.
        if let first = signedIn.first {
            Text(first.sessionProfile?.nickname ?? first.descriptor.name)
                .font(.system(size: 22, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                .truncationMode(.tail)
        } else {
            // Coda nameLine Button(action: onLogin)
            // (LibraryAccountHeader:117-124): pops the
            // login sheet, no push.
            Button { showLogin = true } label: {
                Text(L.string("coda.library.login"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(accent)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .buttonStyle(.plain)
        }
    }

    /// Shortcuts (LibraryAccountHeader:132-250): the widest
    /// row that fits — every shortcut labeled, then the
    /// three main ones labeled with the extras behind
    /// "more", then circles. NOT a ViewThatFits (:135-140):
    /// it rebuilds candidates on every measurement and a
    /// Menu among them invalidates layout each rebuild,
    /// holding the main thread; static labels are measured
    /// instead and only the row on screen is built.
    /// Extras (LibraryView:106-122): 我的收藏 only with a
    /// signed-in platform, 播放排行 only phone + served,
    /// then 听歌报告. Push shortcuts are static glass with
    /// the pressable dip; only the in-place more menu is
    /// interactive glass. No glass container: Coda does
    /// not group these.
    private var extras: [(title: String, icon: String, destination: AlohaLibraryDestination)] {
        var extras: [(String, String, AlohaLibraryDestination)] = []
        if !signedIn.isEmpty {
            extras.append((L.string("coda.library.collections"), "star", .collections))
        }
        if rankingPlatform != nil {
            extras.append((L.string("coda.library.playRanking"), "chart.bar", .ranking))
        }
        extras.append((L.string("coda.listeningReport"), "chart.pie", .report))
        return extras
    }

    private var shortcuts: some View {
        Group {
            if fullRowWidth <= shortcutsWidth {
                labeledRow(includingExtras: true)
            } else if mainRowWidth <= shortcutsWidth {
                labeledRow(includingExtras: false)
            } else {
                circleRow
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        // `minWidth: 0` keeps a wide row from stretching
        // the width it is chosen by (:152-156).
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shortcutsWidth = $0 }
        .background { shortcutRulers }
    }

    private var shortcutRulers: some View {
        ZStack {
            labeledRowRuler(includingExtras: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fullRowWidth = $0 }
            labeledRowRuler(includingExtras: false)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { mainRowWidth = $0 }
        }
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `labeledRow`'s size without its buttons, menu and
    /// glass (:170-185); spacing 8 (:186).
    private func labeledRowRuler(includingExtras: Bool) -> some View {
        HStack(spacing: 8) {
            capsuleLabel(L.string("coda.library.cloud"), "icloud")
            capsuleLabel(L.string("coda.library.recents"), "clock")
            capsuleLabel(L.string("coda.library.downloads"), "arrow.down")
            if includingExtras {
                ForEach(extras, id: \.icon) { capsuleLabel($0.title, $0.icon) }
            } else if !extras.isEmpty {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .fixedSize()
    }

    private func labeledRow(includingExtras: Bool) -> some View {
        HStack(spacing: 8) {
            cloudButton { capsule(L.string("coda.library.cloud"), "icloud") }
            Button { destination = .recents } label: {
                capsule(L.string("coda.library.recents"), "clock")
            }
            .buttonStyle(AlohaLibraryPressStyle.pressable)
            Button { destination = .downloads } label: {
                capsule(L.string("coda.library.downloads"), "arrow.down")
            }
            .buttonStyle(AlohaLibraryPressStyle.pressable)
            if includingExtras {
                ForEach(extras, id: \.icon) { extra in
                    Button { destination = extra.destination } label: {
                        capsule(extra.title, extra.icon)
                    }
                    .buttonStyle(AlohaLibraryPressStyle.pressable)
                }
            } else if !extras.isEmpty {
                moreMenu(side: 44)
            }
        }
        .fixedSize()
    }

    private var circleRow: some View {
        // Equal gaps between the circles, so the row fills
        // the column's width (:208-226).
        HStack(spacing: 0) {
            cloudButton { shortcutCircle("icloud") }
            Spacer(minLength: 8)
            Button { destination = .recents } label: { shortcutCircle("clock") }
                .buttonStyle(AlohaLibraryPressStyle.pressable)
                .accessibilityLabel(L.string("coda.library.recents"))
            Spacer(minLength: 8)
            Button { destination = .downloads } label: { shortcutCircle("arrow.down") }
                .buttonStyle(AlohaLibraryPressStyle.pressable)
                .accessibilityLabel(L.string("coda.library.downloads"))
            if !extras.isEmpty {
                Spacer(minLength: 8)
                moreMenu(side: 48)
            }
        }
    }

    /// cloudButton (:228-235): disabled and dimmed to 0.4
    /// unless a signed-in enabled platform has a cloud
    /// (unlogged cloud icon stays dim).
    private func cloudButton(@ViewBuilder label: () -> some View) -> some View {
        Button { openCloud() } label: { label() }
            .buttonStyle(AlohaLibraryPressStyle.pressable)
            .disabled(!hasCloud)
            .opacity(hasCloud ? 1 : 0.4)
            .accessibilityLabel(L.string("coda.library.cloud"))
            .accessibilityIdentifier("profileCloud")
    }

    private func moreMenu(side: CGFloat) -> some View {
        Menu {
            ForEach(extras, id: \.icon) { extra in
                Button { destination = extra.destination } label: {
                    Label(extra.title, menuIcon: extra.icon)
                }
            }
        } label: { shortcutCircle("ellipsis", interactive: true, side: side) }
        .accessibilityLabel(L.string("coda.library.moreActions"))
    }

    /// LibraryShortcutCapsuleLabel (:281-296): icon 16
    /// semibold, title 14 semibold, spacing 6, horizontal
    /// padding 16, height 44; capsule adds static glass
    /// (libraryGlass :298-310).
    private func capsuleLabel(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private func capsule(_ title: String, _ icon: String) -> some View {
        capsuleLabel(title, icon)
            .glassSurface(.regular, in: Capsule())
            .contentShape(Capsule())
    }

    /// LibraryShortcutCircle (:254-266): icon side*20/48
    /// semibold in a glass circle of the given side.
    private func shortcutCircle(_ icon: String, interactive: Bool = false,
                                side: CGFloat = 48) -> some View {
        Image(systemName: icon)
            .font(.system(size: side * 20 / 48, weight: .semibold))
            .frame(width: side, height: side)
            .glassSurface(interactive ? .regular.interactive() : .regular, in: Circle())
            .contentShape(Circle())
    }

    private func openCloud() {
        guard let platform = signedIn.first(where: { $0.descriptor.supports("cloud") }) else { return }
        Task {
            do {
                let songs = try await platform.cloudSongs()
                AlohaPluginSongRegistry.shared.remember(songs)
                cloudPage = AlohaSongsPageRequest(
                    title: L.string("coda.library.cloud"), platform: platform, songs: songs,
                    current: .cloud)
            } catch { actionError = error.localizedDescription }
        }
    }

    // MARK: Playlists (AggregateLibrarySections:115-200,377-488)

    private var creatable: [AlohaScriptPlatform] {
        signedIn.filter { $0.descriptor.supports("playlistCreation") }
    }

    private var playlistSection: some View {
        let entries = entries
        // VStack spacing sectionSpacing=control=12 (:120,143);
        // failures sit under the merged grid — and under its
        // empty state too (:183-184).
        return VStack(alignment: .leading, spacing: 12) {
            controls(count: entries.count)
                .padding(.horizontal, contentInset)
            Group {
                if layout == .byPlatform {
                    platformShelves(entries)
                } else if entries.isEmpty {
                    emptyPlaylists
                } else {
                    cardGrid {
                        ForEach(entries) { entry in playlistCard(entry, width: gridCardWidth) }
                    }
                    .padding(.horizontal, contentInset)
                }
            }
            if layout == .merged { failures }
        }
        .accessibilityElement(children: .contain)
        .alert(L.string("coda.library.rename"), isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L.string("coda.library.playlistName"), text: $renameText)
            Button(L.string("coda.save")) { if let entry = renaming { rename(entry) } }
            Button(L.string("coda.cancel"), role: .cancel) {}
        }
        .confirmationDialog(removing.map { removalTitle($0) } ?? "", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { entry in
            Button(entry.isOwn ? L.string("coda.library.delete")
                   : L.string("coda.library.unsubscribe"), role: .destructive) { remove(entry) }
            Button(L.string("coda.cancel"), role: .cancel) {}
        } message: { entry in
            Text(String(format: L.string(entry.isOwn ? "coda.library.deleteMessage"
                                         : "coda.library.unsubscribeMessage"),
                        AlohaContentText.display(entry.playlist.title), entry.platform.descriptor.name))
        }
        .alert(L.string("coda.library.create"), isPresented: Binding(
            get: { creatingFor != nil }, set: { if !$0 { creatingFor = nil } })) {
            TextField(L.string("coda.library.playlistName"), text: $newName)
            Button(L.string("coda.library.createAction")) {
                if let platform = creatingFor { create(on: platform) }
            }
            Button(L.string("coda.cancel"), role: .cancel) { newName = "" }
        } message: { Text(creatingFor?.descriptor.name ?? "") }
        .sheet(isPresented: $reordering) {
            reorderSheet(entries)
        }
    }

    /// controls (:384-419): sort menu, count, create menu;
    /// spacing small=8, above the horizontal scroller.
    private func controls(count: Int) -> some View {
        HStack(spacing: 8) {
            sortMenu(count: count)
            Text(String(format: L.string("coda.library.playlistCount"), count))
                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            if !creatable.isEmpty {
                Menu {
                    Section(L.string("coda.library.create")) {
                        ForEach(creatable, id: \.provider) { platform in
                            Button(platform.descriptor.name) {
                                newName = ""
                                creatingFor = platform
                            }
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .glassSurface(.regular.interactive(), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L.string("coda.library.create"))
                .accessibilityLabel(L.string("coda.library.create"))
            }
        }
        .zIndex(1)
    }

    /// sortMenu (:422-451): display picker + reorder; the
    /// capsule is static glass (only create/more are
    /// interactive).
    private func sortMenu(count: Int) -> some View {
        Menu {
            Picker(L.string("coda.library.display"), selection: $layout) {
                ForEach(AlohaLibraryLayout.allCases) { option in
                    Label(option.title, menuIcon: option.symbol).tag(option)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button { reordering = true } label: {
                Label(L.string("coda.library.reorder"), menuIcon: "arrow.up.arrow.down")
            }
            .disabled(count < 2)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                Text(L.string("coda.library.sort"))
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 14).frame(height: 36)
            .glassSurface(.regular, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L.string("coda.library.sortHelp"))
        .accessibilityLabel(L.string("coda.library.sortHelp"))
        .accessibilityValue(Text(layout.title))
    }

    /// emptyState (:455-469).
    @ViewBuilder
    private var emptyPlaylists: some View {
        Group {
            if signedIn.contains(where: { model.isLoading($0) }) {
                AlohaLoadingMark(size: 28)
            } else if signedIn.contains(where: { model.errors[$0.provider] != nil }) {
                EmptyView()
            } else {
                Text(L.string("coda.noPlaylists"))
            }
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 120)
    }

    /// failures (:471-488): a platform that failed says so
    /// under the grid, keeping the others' lists.
    @ViewBuilder
    private var failures: some View {
        let failed = signedIn.filter { model.errors[$0.provider] != nil }
        if !failed.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(failed, id: \.provider) { platform in
                    HStack(spacing: 8) {
                        AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                          shortName: platform.descriptor.shortName,
                                          name: platform.descriptor.name, size: 16)
                        Text(model.errors[platform.provider] ?? "").lineLimit(2).foregroundStyle(.secondary)
                        Button(L.string("coda.retry")) {
                            Task { await model.load(platforms: signedIn, force: true) }
                        }
                    }
                }
            }
            .font(.subheadline)
            .padding(.horizontal, contentInset)
        }
    }

    // MARK: By platform (AggregateLibrarySections:202-273,528-565)

    /// platformShelves (:205-211): one shelf per signed-in
    /// platform, section=20 between shelves.
    private func platformShelves(_ entries: [AlohaLibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(signedIn, id: \.provider) { platform in
                platformShelf(platform, entries.filter { $0.platform === platform })
            }
        }
    }

    private func platformShelf(_ platform: AlohaScriptPlatform,
                               _ entries: [AlohaLibraryEntry]) -> some View {
        // VStack spacing control=12 (:215); the shelf's own
        // failure is said in the shelf, empty or not
        // (:220-252).
        VStack(alignment: .leading, spacing: 12) {
            platformHeader(platform, count: entries.count)
            .padding(.horizontal, contentInset)
            if entries.isEmpty {
                Group {
                    if model.isLoading(platform) {
                        AlohaLoadingMark(size: 28)
                    } else if let error = model.errors[platform.provider] {
                        HStack(spacing: 8) {
                            Text(error).lineLimit(2)
                            Button(L.string("coda.retry")) {
                                Task { await model.load(platforms: signedIn, force: true) }
                            }
                        }
                    } else {
                        Text(L.string("coda.noPlaylists"))
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                coverShelf {
                    ForEach(entries) { entry in playlistCard(entry, width: 178) }
                }
                if let error = model.errors[platform.provider] {
                    HStack(spacing: 8) {
                        Text(error).lineLimit(2).foregroundStyle(.secondary)
                        Button(L.string("coda.retry")) {
                            Task { await model.load(platforms: signedIn, force: true) }
                        }
                    }
                    .font(.subheadline)
                    .padding(.horizontal, contentInset)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// PlatformSectionHeader (:529-565): mark 20, name in
    /// sectionTitle semibold, accent chevron, count outside
    /// the button.
    private func platformHeader(
        _ platform: AlohaScriptPlatform, count: Int
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            // PlatformSectionHeader Button(action:)
            // (AggregateLibrarySections:529-565) ->
            // openDestination(.platformPlaylists) (:213-215).
            Button { destination = .platform(platform.provider) } label: {
                HStack(alignment: .center, spacing: 8) {
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 20)
                    HStack(spacing: 4) {
                        Text(platform.descriptor.name)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.primary)
                        disclosureChevron
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(AlohaLibraryPressStyle.headerPress)
            .accessibilityLabel(platform.descriptor.name)
            .accessibilityValue(String(format: L.string("coda.library.playlistCount"), count))
            Text("\(count)").font(.subheadline).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .zIndex(1)
    }

    /// DisclosureChevron (Components:8-15): 13 semibold in
    /// the accent.
    private var disclosureChevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(accent)
            .accessibilityHidden(true)
    }

    /// PlatformPlaylistsView (AggregateLibrarySections
    /// :60-104): skeleton while loading, error state with
    /// retry, empty state, else the card grid; top 16.
    private func platformPage(_ platform: AlohaScriptPlatform,
                              _ entries: [AlohaLibraryEntry]) -> some View {
        AlohaLibraryPlaylistHost(viewModel: viewModel) { open in
        ScrollView {
            VStack(spacing: 20) {
                if entries.isEmpty && model.isLoading(platform) {
                    cardLoadingSkeleton
                } else if entries.isEmpty, let error = model.errors[platform.provider] {
                    errorState(error) {
                        Task { await model.load(platforms: signedIn, force: true) }
                    }
                } else if entries.isEmpty {
                    emptyState(icon: "music.note.list", title: L.string("coda.noPlaylists"))
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    cardGrid {
                        ForEach(entries) { entry in
                            playlistCard(entry, width: gridCardWidth, open: open)
                        }
                    }
                    .padding(.horizontal, contentInset)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        }
    }

    // MARK: Cards (Cards:61-76,138-165; HomeView CoverCardBody:282-368)

    /// CardGrid columns (Cards:151-165): compact two flexible
    /// columns, else adaptive at exactly the 178 card size;
    /// column spacing component=16, row spacing group=24.
    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var gridCardWidth: CGFloat? { isCompact ? nil : 178 }

    private func cardGrid<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        LazyVGrid(columns: isCompact
                    ? [GridItem(.flexible(), spacing: 16, alignment: .top),
                       GridItem(.flexible(), spacing: 16, alignment: .top)]
                    : [GridItem(.adaptive(minimum: 178, maximum: 178), spacing: 16, alignment: .top)],
                  alignment: .leading, spacing: 24) {
            content()
        }
    }

    /// HomeCoverShelf (HomeCoverShelf:4-27) over
    /// HorizontalPagingScrollView (:80-106): the resting
    /// inset lives inside the scroller, cards 178 at
    /// spacing component=16, clip disabled.
    private func coverShelf<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 16) {
                content()
            }
            .padding(.horizontal, contentInset)
        }
        .scrollClipDisabled()
    }

    /// Button + openDestination(.playlist)
    /// (AggregateLibrarySections:148-156,231-239).
    private func playlistCard(_ entry: AlohaLibraryEntry, width: CGFloat?,
                              open: ((AlohaLibraryEntry) -> Void)? = nil) -> some View {
        Button {
            if let open { open(entry) } else { destination = .playlist(entry.id) }
        } label: {
            // PlaylistCoverCard (Cards:61-76): platform mark
            // and song count share the cover's top-leading
            // capsule; play count sits top-trailing.
            AlohaLibraryCoverCard(
                coverURL: entry.playlist.coverURL, title: entry.playlist.title,
                subtitle: nil,
                playCount: entry.playlist.data[AlohaPluginModels.playCountKey]?.int ?? 0,
                width: width, cornerRadius: 22, reservesTitleSpace: true,
                badgePlatforms: [entry.platform],
                badgeLabel: String(format: L.string("coda.library.trackBadge"),
                                   entry.playlist.trackCount),
                panel: panel)
        }
        .buttonStyle(AlohaLibraryPressStyle.interactiveCard)
        .contextMenu { playlistMenu(entry, open: open) }
    }

    /// playlistMenu (AggregateLibrarySections:305-329).
    @ViewBuilder
    private func playlistMenu(_ entry: AlohaLibraryEntry,
                              open: ((AlohaLibraryEntry) -> Void)? = nil) -> some View {
        Button { play(entry) } label: {
            Label(L.string("coda.library.play"), menuIcon: "play")
        }
        Button {
            if let open { open(entry) } else { destination = .playlist(entry.id) }
        } label: {
            Label(L.string("coda.library.open"), menuIcon: "music.note.list")
        }
        if canRename(entry) || canDelete(entry) || canUnsubscribe(entry) { Divider() }
        if canRename(entry) {
            Button {
                renameText = entry.playlist.title
                renaming = entry
            } label: { Label(L.string("coda.library.renameAction"), menuIcon: "pencil") }
        }
        if canDelete(entry) {
            Button(role: .destructive) { removing = entry } label: {
                Label(L.string("coda.library.delete"), menuIcon: "trash")
            }
        } else if canUnsubscribe(entry) {
            Button(role: .destructive) { removing = entry } label: {
                Label(L.string("coda.library.unsubscribe"), menuIcon: "star.slash")
            }
        }
    }

    private func canRename(_ entry: AlohaLibraryEntry) -> Bool {
        entry.isOwn && !entry.isLiked && entry.platform.descriptor.renamesPlaylists
    }
    private func canDelete(_ entry: AlohaLibraryEntry) -> Bool {
        entry.isOwn && !entry.isLiked && entry.platform.descriptor.supports("playlistDeletion")
    }
    private func canUnsubscribe(_ entry: AlohaLibraryEntry) -> Bool {
        !entry.isOwn && entry.platform.descriptor.supports("playlistSubscriptions")
    }
    private func removalTitle(_ entry: AlohaLibraryEntry) -> String {
        L.string(entry.isOwn ? "coda.library.deleteTitle" : "coda.library.unsubscribeTitle")
    }

    private func play(_ entry: AlohaLibraryEntry) {
        Task {
            do {
                let songs = try await entry.platform.playlistSongs(entry.playlist)
                alohaPlayPluginSongs(songs, at: 0, title: entry.playlist.title, viewModel: viewModel)
            } catch { actionError = error.localizedDescription }
        }
    }

    private func rename(_ entry: AlohaLibraryEntry) {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != entry.playlist.title else { return }
        Task {
            do {
                _ = try await entry.platform.call(
                    "mutations@1", "renamePlaylist",
                    AlohaPluginModels.json(entry.playlist), .string(name))
                AlohaPluginToastCenter.shared.show(L.string("coda.library.renamed"))
                await model.reload(entry.platform, platforms: signedIn)
            } catch { AlohaPluginToastCenter.shared.show(error.localizedDescription) }
        }
    }

    private func remove(_ entry: AlohaLibraryEntry) {
        Task {
            do {
                if entry.isOwn {
                    _ = try await entry.platform.call(
                        "mutations@1", "deletePlaylist", AlohaPluginModels.json(entry.playlist))
                } else {
                    _ = try await entry.platform.call(
                        "mutations@1", "subscribePlaylist",
                        AlohaPluginModels.json(entry.playlist), .bool(false))
                }
                AlohaPluginToastCenter.shared.show(
                    L.string(entry.isOwn ? "coda.library.deleted" : "coda.library.unsubscribed"))
                await model.reload(entry.platform, platforms: signedIn)
            } catch { AlohaPluginToastCenter.shared.show(error.localizedDescription) }
        }
    }

    private func create(on platform: AlohaScriptPlatform) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        newName = ""
        guard !name.isEmpty else { return }
        Task {
            do {
                _ = try await platform.call(
                    "mutations@1", "createPlaylist", .string(name), .bool(false))
                AlohaPluginToastCenter.shared.show(L.string("coda.library.created"))
                await model.reload(platform, platforms: signedIn)
            } catch { AlohaPluginToastCenter.shared.show(error.localizedDescription) }
        }
    }

    // MARK: Reorder (AggregateLibrarySections:580-656)

    private func reorderSheet(_ entries: [AlohaLibraryEntry]) -> some View {
        AlohaLibraryReorderSheet(entries: entries, showsPlatform: signedIn.count > 1,
                                 accent: accent, panel: panel,
                                 settings: settingsStore.settings) { ordered in
            storedOrder = ordered.map { $0.map(\.id).joined(separator: "\n") } ?? ""
        }
    }

    // MARK: Albums (AggregateLibrarySections:490-505)

    private var albumSection: some View {
        // VStack spacing control=12; SectionHeader
        // (Components:113-151) opens the collections wall;
        // shelf of the latest 24 merged albums at 178.
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // SectionHeader action -> openDestination
                // (.collections) (AggregateLibrarySections
                // :501-505).
                Button { destination = .collections } label: {
                    HStack(spacing: 4) {
                        Text(L.string("coda.library.savedAlbums"))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.primary)
                        disclosureChevron
                    }
                }
                .buttonStyle(AlohaLibraryPressStyle.headerPress)
                Text("\(model.albums.count)").font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, contentInset)
            .zIndex(1)
            coverShelf {
                ForEach(Array(model.albums.prefix(24))) { item in
                    // Button -> openDestination(.album)
                    // (AggregateLibrarySections:506-512).
                    Button { destination = .album(item.id) } label: {
                        albumCard(item, width: 178, cornerRadius: 22)
                    }
                    .buttonStyle(AlohaLibraryPressStyle.interactiveCard)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// 我的收藏 (CollectionsView:44-299): albums/artists
    /// tabs, platform filter, merged walls, failures.
    private var collectionsPage: some View {
        AlohaCollectionsPage(viewModel: viewModel, model: model, platforms: signedIn,
                             accent: accent, panel: panel,
                             settings: settingsStore.settings,
                             contentInset: contentInset, isPhone: isPhone)
    }

    /// 播放排行 (SidebarView AccountDetailsView:492-836,
    /// rankingOnly): header, period picker, record rows.
    private func playRankingPage(_ platform: AlohaScriptPlatform) -> some View {
        AlohaPlayRankingPage(viewModel: viewModel, platform: platform,
                             accent: accent, panel: panel,
                             settings: settingsStore.settings,
                             contentInset: contentInset)
    }

    /// AlbumWallCard (CollectionsView:285-299): cover card
    /// with the artist under the title and every platform
    /// it is saved on marked on the cover's corner; the
    /// shown version's cover falls back to the lead's.
    private func albumCard(_ item: AlohaCollectedAlbum,
                           width: CGFloat?, cornerRadius: CGFloat) -> some View {
        AlohaLibraryCoverCard(
            coverURL: item.shown.coverURL ?? item.hits.compactMap(\.album.coverURL).first,
            title: item.shown.title, subtitle: item.shown.artistName,
            playCount: 0, width: width, cornerRadius: cornerRadius,
            reservesTitleSpace: false, badgePlatforms: item.platforms, badgeLabel: nil,
            panel: panel)
    }

    // MARK: States (Cards:169-217; TrackListScrollView:553-571)

    /// ErrorStateView (Cards:169-193): the retry button is
    /// bordered-prominent in the accent.
    private func errorState(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            VStack(spacing: 8) {
                Text(L.string("plugin.status.failed")).font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button(L.string("coda.retry"), action: retry)
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    /// EmptyStateView (Cards:195-217).
    private func emptyState(icon: String, title: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text(title).font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// MusicLibraryCardLoadingView (TrackListScrollView
    /// :553-571): six skeleton cards in the card grid;
    /// SkeletonView (Components:18-67) is panel at 0.5
    /// (Coda .quaternary) with the shimmer sweep.
    private var cardLoadingSkeleton: some View {
        cardGrid {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    skeleton(cornerRadius: 22).aspectRatio(1, contentMode: .fit)
                    skeleton(cornerRadius: 4).frame(height: 14)
                    skeleton(cornerRadius: 4).frame(maxWidth: 100).frame(height: 11)
                }
            }
        }
        .padding(.horizontal, contentInset)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.string("coda.library.loadingCollections"))
    }

    private func skeleton(cornerRadius: CGFloat) -> some View {
        AlohaLibrarySkeleton(cornerRadius: cornerRadius, panel: panel)
    }
}

// MARK: - Cover card (HomeView CoverCardBody:282-368, Cards:61-76)

/// CoverCardBody without its own button wrapper: artwork
/// (radius cover=22, hairline primary 0.08), play-count
/// badge top-trailing, platform badge top-leading, title
/// body medium over two lines, subtitle footnote.
private struct AlohaLibraryCoverCard: View {
    let coverURL: URL?
    let title: String
    var subtitle: String?
    var playCount = 0
    /// nil fills the grid column (CardGrid compact).
    var width: CGFloat?
    var cornerRadius: CGFloat = 22
    var reservesTitleSpace = false
    var badgePlatforms: [AlohaScriptPlatform] = []
    /// Shown after the platform mark, in the same capsule.
    var badgeLabel: String?
    let panel: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            artwork
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                )
                .overlay(alignment: .topTrailing) {
                    if playCount > 0 {
                        coverBadge {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8, weight: .bold))
                        } text: {
                            Text(AlohaPluginPlaylistCard.playCountText(playCount))
                        }
                        .padding(8)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let badgePlatform = badgePlatforms.first, let badgeLabel {
                        // CoverInfoBadge (Components:170-181).
                        coverBadge {
                            AlohaPlatformMark(provider: badgePlatform.provider,
                                              glyph: badgePlatform.descriptor.glyph,
                                              shortName: badgePlatform.descriptor.shortName,
                                              name: badgePlatform.descriptor.name, size: 11)
                        } text: {
                            Text(badgeLabel)
                        }
                        .padding(8)
                    } else if !badgePlatforms.isEmpty {
                        platformMarkDisc(badgePlatforms)
                    }
                }
            Text(AlohaContentText.display(title))
                .font(.body.weight(.medium))
                .lineLimit(2, reservesSpace: reservesTitleSpace)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
                .frame(maxWidth: width ?? .infinity, alignment: .leading)
            if let subtitle, !subtitle.isEmpty {
                Text(AlohaContentText.display(subtitle))
                    .font(.footnote)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: width ?? .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var artwork: some View {
        // DefaultCachedImagePlaceholder (ImageCache:473-482):
        // panel (Coda .quaternary) at 0.5, music note 20
        // medium in panel.
        Group {
            if let coverURL {
                CachedCoverImage(url: coverURL) { $0.resizable().scaledToFill() }
                    placeholder: { placeholder }
            } else { placeholder }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(width: width, height: width)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .clipped()
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(panel.opacity(0.5))
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(panel)
        }
    }

    /// CoverBadge (Components:183-204): icon then text
    /// caption2 semibold, white on black 0.45 capsule.
    private func coverBadge<Icon: View, Label: View>(
        @ViewBuilder icon: () -> Icon, @ViewBuilder text: () -> Label
    ) -> some View {
        HStack(spacing: 4) {
            icon()
            text()
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.black.opacity(0.45), in: Capsule())
    }

    /// CoverPlatformMarks (PlatformMark:185-237): ratios of
    /// the cover side, white glyphs spaced side*0.035 on a
    /// black 0.14 capsule.
    private func platformMarkDisc(_ platforms: [AlohaScriptPlatform]) -> some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            HStack(spacing: side * 0.035) {
                ForEach(platforms, id: \.provider) { platform in
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: side * 0.116)
                }
            }
            .foregroundStyle(.white)
            .padding(side * (0.1413 - 0.116) / 2)
            .background(Capsule().fill(.black.opacity(0.14)))
            .fixedSize()
            .offset(x: side * (0.1063 - 0.1413 / 2),
                    y: side * (0.1063 - 0.1413 / 2))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Reorder sheet (AggregateLibrarySections:580-656)

private struct AlohaLibraryReorderSheet: View {
    let showsPlatform: Bool
    let accent: Color
    let panel: Color
    let settings: PluginSettings
    let onSave: ([AlohaLibraryEntry]?) -> Void
    @State private var entries: [AlohaLibraryEntry]
    @Environment(\.dismiss) private var dismiss

    init(entries: [AlohaLibraryEntry], showsPlatform: Bool, accent: Color,
         panel: Color, settings: PluginSettings,
         onSave: @escaping ([AlohaLibraryEntry]?) -> Void) {
        self.showsPlatform = showsPlatform
        self.accent = accent
        self.panel = panel
        self.settings = settings
        self.onSave = onSave
        _entries = State(initialValue: entries)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(entries) { entry in row(entry) }
                        .onMove { entries.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text(L.string("coda.library.reorderFooter"))
                }
                Section {
                    Button(L.string("coda.library.resetOrder")) {
                        onSave(nil)
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { ThemeBackdrop(settings: settings) }
            .tint(accent)
            .environment(\.editMode, .constant(.active))
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("coda.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("coda.done")) {
                        onSave(entries)
                        dismiss()
                    }
                }
            }
        }
    }

    /// row (:632-655): spacing control=12, cover 44 radius
    /// standard=8, title cardTitle=headline, subtitle
    /// subheadline secondary.
    private func row(_ entry: AlohaLibraryEntry) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cover = entry.playlist.coverURL {
                    CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                        placeholder: { coverPlaceholder }
                } else { coverPlaceholder }
            }
            .frame(width: 44, height: 44).clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(AlohaContentText.display(entry.playlist.title)).font(.headline).lineLimit(1)
                Text(showsPlatform
                     ? "\(entry.platform.descriptor.name) · \(String(format: L.string("coda.songCount"), entry.playlist.trackCount))"
                     : String(format: L.string("coda.songCount"), entry.playlist.trackCount))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// DefaultCachedImagePlaceholder (ImageCache:473-482).
    private var coverPlaceholder: some View {
        ZStack {
            Rectangle().fill(panel.opacity(0.5))
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(panel)
        }
    }
}

// MARK: - Skeleton (Coda Components.swift:18-67)

/// SkeletonView: panel at 0.5 (Coda .quaternary) with one
/// repeating shimmer sweep; Reduce Motion keeps it still.
private struct AlohaLibrarySkeleton: View {
    let cornerRadius: CGFloat
    let panel: Color
    @ObservedObject private var thermal = AlohaThermalState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var sweeping = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(panel.opacity(0.5))
            .overlay {
                if !reduceMotion, scenePhase == .active, thermal.shimmerAllowed {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .primary.opacity(0.08), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.6)
                            .offset(x: sweeping ? geo.size.width : -geo.size.width * 0.6)
                            .animation(.linear(duration: 1.5).repeatForever(autoreverses: false),
                                       value: sweeping)
                    }
                    .onAppear { DispatchQueue.main.async { sweeping = true } }
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onDisappear { sweeping = false }
    }
}

// MARK: - 我的收藏 (Coda CollectionsView.swift:44-299)

/// The saved albums and followed artists of every signed-in
/// platform, merged across platforms. Only the colour
/// theme is Aloha's.
/// CollectionsPage.shared (CollectionsView:4-18): tab,
/// platform filter and the focused album live outside the
/// The collections page as its own destination (Jack
/// 2026-12-16: More's 收藏 tile opens this page — the
/// two liked cards over the Coda collections wall —
/// not 我喜欢的歌曲）. Same model/platforms/settings
/// wiring as `AlohaLibraryView`, which pushes the same
/// page on its own stack (`collectionsPage`).
struct AlohaCollectionsRootView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @StateObject private var model = AlohaLibraryModel()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            || horizontalSizeClass == .compact
    }
    private var signedIn: [AlohaScriptPlatform] {
        manager.browsingPlatforms.filter(\.isSignedIn)
    }

    var body: some View {
        AlohaCollectionsPage(viewModel: viewModel, model: model, platforms: signedIn,
                             accent: settingsStore.settings.themeAccent,
                             panel: settingsStore.settings.themePanel,
                             settings: settingsStore.settings,
                             contentInset: isPhone ? 20 : 24, isPhone: isPhone)
        .task(id: signedIn.map {
            "\($0.provider):\($0.activeUserID):\($0.has("library@1", "getUserPlaylists") ? 1 : 0)"
        }.joined(separator: "|")) {
            await model.load(platforms: signedIn)
        }
    }
}

/// view, so turning the phone / leaving and returning
/// keeps the place.
@MainActor
final class AlohaCollectionsPageState: ObservableObject {
    static let shared = AlohaCollectionsPageState()
    enum Tab: String, CaseIterable, Identifiable {
        case albums, artists
        var id: String { rawValue }
    }
    @Published var tab: Tab = .albums
    /// The platform filter (provider id); nil is 全部.
    @Published var platform: String?
    /// Not observed: it changes with every cover that passes.
    var focusedAlbum: String?
}

private struct AlohaCollectionsPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject var model: AlohaLibraryModel
    let platforms: [AlohaScriptPlatform]
    let accent: Color
    let panel: Color
    let settings: PluginSettings
    let contentInset: CGFloat
    let isPhone: Bool

    @ObservedObject private var page = AlohaCollectionsPageState.shared
    /// Button + openDestination (CollectionsView:199-245):
    /// "itemID|provider" of the version to open, held by
    /// the page so rotation never pops the subpage.
    private enum OpenTarget: Hashable {
        case album(String), artist(String), localArtist(String), likedSongs, likedCollections, myPlaylists, likedArtists
    }
    @State private var openTarget: OpenTarget?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var tab: AlohaCollectionsPageState.Tab { page.tab }
    private var filter: String? { page.platform }

    private var albums: [AlohaCollectedAlbum] {
        guard let filter else { return model.albums }
        return model.albums.filter { $0.platforms.contains { $0.provider == filter } }
    }
    private var artists: [AlohaCollectedArtist] {
        guard let filter else { return model.artists }
        return model.artists.filter { $0.platforms.contains { $0.provider == filter } }
    }
    /// Merge (Jack 2026-12-22, batch C): the artists tab is
    /// the same merged page as MusicLikedArtistsView — local
    /// liked artists (Yingxia MusicLikedArtistsView.swift:
    /// 53-85) deduped into the platform followed artists
    /// (Coda CollectionsView.swift:195-205,237-255;
    /// AggregateCollections.swift:20-56). A local artist a
    /// platform also follows is that platform card (heart
    /// marks it); local-only artists follow as their own
    /// cards. A platform filter hides local-only cards —
    /// they belong to no platform (Coda filtered(),
    /// CollectionsView.swift:27-31).
    private var localOnlyArtists: [MusicLikedArtist] {
        guard filter == nil else { return [] }
        let platformKeys = Set(model.artists.map { MusicLikedArtist.key($0.shown.name) })
        return viewModel.favorites.artists.filter { !platformKeys.contains($0.id) }
    }
    private var mergedArtistCount: Int { artists.count + localOnlyArtists.count }
    /// Unfiltered merged count for the liked-artists card.
    private var mergedLikedArtistCount: Int {
        let platformKeys = Set(model.artists.map { MusicLikedArtist.key($0.shown.name) })
        return model.artists.count
            + viewModel.favorites.artists.filter { !platformKeys.contains($0.id) }.count
    }
    /// The other three cards merge the same way (Jack
    /// 2026-12-22): local favorites plus every signed-in
    /// platform's, deduped by the collections identity —
    /// a song/album the platform also holds is one, a
    /// playlist with a local namesake is one.
    private var mergedLikedSongCount: Int {
        let localKeys = Set(viewModel.favorites.tracks.map {
            AlohaPlatformFavoritesLoader.songKey(title: $0.title, artist: $0.artist)
        })
        return viewModel.favorites.tracks.count + model.likedSongs.filter {
            !localKeys.contains(AlohaPlatformFavoritesLoader.songKey(
                title: $0.song.title, artist: $0.song.artists))
        }.count
    }
    private var mergedCollectionCount: Int {
        let localAlbumKeys = Set(viewModel.favorites.collections
            .filter { $0.kind == .album }.map {
                AlohaPlatformFavoritesLoader.songKey(title: $0.title, artist: $0.subtitle)
            })
        let localPlaylistKeys = Set(viewModel.favorites.collections
            .filter { $0.kind == .playlist }.map {
                AlohaPlatformFavoritesLoader.titleKey($0.title)
            })
        return viewModel.favorites.collections.count
            + model.albums.filter {
                !localAlbumKeys.contains(AlohaPlatformFavoritesLoader.songKey(
                    title: $0.shown.title, artist: $0.shown.artistName))
            }.count
            + model.subscribedPlaylists.filter {
                !localPlaylistKeys.contains(
                    AlohaPlatformFavoritesLoader.titleKey($0.playlist.title))
            }.count
    }
    private var mergedMyPlaylistCount: Int {
        let localKeys = Set(viewModel.playlists.flatMap {
            [AlohaPlatformFavoritesLoader.titleKey($0.title),
             AlohaPlatformFavoritesLoader.titleKey($0.displayTitle)]
        })
        return viewModel.playlists.count + model.ownPlaylists.filter {
            !localKeys.contains(
                AlohaPlatformFavoritesLoader.titleKey($0.playlist.title))
        }.count
    }
    private func isLocallyLiked(_ item: AlohaCollectedArtist) -> Bool {
        viewModel.favorites.artists.contains { $0.id == MusicLikedArtist.key(item.shown.name) }
    }
    private func albumVersion(_ item: AlohaCollectedAlbum)
        -> (album: AlohaPluginAlbum, platform: AlohaScriptPlatform) {
        item.hits.first { $0.platform.provider == filter } ?? item.hits[0]
    }
    private func artistVersion(_ item: AlohaCollectedArtist)
        -> (artist: AlohaPluginArtist, platform: AlohaScriptPlatform) {
        item.hits.first { $0.platform.provider == filter } ?? item.hits[0]
    }

    var body: some View {
        // wall (CollectionsView:117-140): ScrollViewReader
        // so the focused album is revealed again after a
        // rotation back.
        ScrollViewReader { scroll in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                likedCards
                controls
                content
                failures
            }
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: horizontalSizeClass) { _ in reveal(scroll) }
        .onAppear { if !isPhone { reveal(scroll) } }
        }
        .background { ThemeBackdrop(settings: settings) }
        .tint(accent)
        // Landscape albums row (PhoneCoverFlow.swift:
        // 164 .collections -> .albums, :370 title 我的收藏,
        // :708 flowItems; CollectionsView.swift:30-39
        // filtered albums, cover/title/artist · count).
        // Without a publisher the root overlay held its
        // opaque cover over this page forever — the
        // blank landscape 收藏 page (Jack 2026-12-16).
        // Artists tab has no row (PhoneCoverFlow.swift:
        // 182-184 isAvailable), so hasRow follows the tab.
        .alohaPhoneCoverFlow(
            title: L.string("coda.library.collections"),
            items: coverFlowItems,
            isLoading: model.isLoadingCollections,
            settings: settings,
            player: viewModel.player, current: .collections,
            allowsEmpty: true,
            hasRow: tab == .albums,
            emptyMessageKey: "coda.library.noSavedAlbums",
            onPlay: { openCoverFlow(at: $0) },
            onOpen: { openCoverFlow(at: $0) })
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await model.load(platforms: platforms, force: true) }
        .onAppear { dropMissingPlatform() }
        .onChange(of: platforms.map(\.provider)) { _ in dropMissingPlatform() }
        .navigationDestination(item: $openTarget) { target in
            switch target {
            case .album(let key):
                if let (item, hit) = albumHit(key) {
                    AlohaPluginAlbumView(album: hit.album, platform: hit.platform,
                                         viewModel: viewModel, current: .collections)
                        .onAppear { page.focusedAlbum = item.id }
                }
            case .artist(let key):
                if let hit = artistHit(key) {
                    AlohaPluginArtistView(artist: hit.artist, platform: hit.platform,
                                          viewModel: viewModel)
                }
            case .likedSongs:
                LikedSongsView(viewModel: viewModel)
            case .likedCollections:
                LikedCollectionsView(viewModel: viewModel)
            case .myPlaylists:
                MyPlaylistsView(viewModel: viewModel)
            case .likedArtists:
                MusicLikedArtistsView(viewModel: viewModel)
            case .localArtist(let name):
                MusicArtistView(name: name, viewModel: viewModel)
            }
        }
    }

    /// dropMissingPlatform (CollectionsView:103-105).
    private func dropMissingPlatform() {
        if let filter, !platforms.contains(where: { $0.provider == filter }) {
            page.platform = nil
        }
    }

    /// reveal (CollectionsView:136-140).
    private func reveal(_ scroll: ScrollViewProxy) {
        guard page.tab == .albums, let id = page.focusedAlbum else { return }
        DispatchQueue.main.async { scroll.scrollTo(id, anchor: .center) }
    }

    /// The four liked cards lead the immersive row
    /// (Jack 2026-12-16: 沉浸 Cover Flow 我的收藏里也能
    /// 显示这两个卡片， plus 我的歌单卡进收藏）: the
    /// ordinary page's cards as the row's first covers,
    /// then the collected albums. Covers are each
    /// list's first entry; an empty list keeps the
    /// placeholder, title and count still read.
    private var coverFlowItems: [AlohaCoverFlowItem] {
        [
            AlohaCoverFlowItem(
                id: "aloha-liked-songs",
                coverURL: viewModel.favorites.tracks.first?.coverURL
                    ?? model.likedSongs.first?.song.coverURL,
                title: L.string("home.likedSongs"),
                subtitle: String(format: L.string("home.likedSongsCount"),
                                 mergedLikedSongCount)),
            AlohaCoverFlowItem(
                id: "aloha-liked-collections",
                coverURL: viewModel.favorites.collections.first?.artworkURL
                    ?? model.albums.first?.shown.coverURL
                    ?? model.subscribedPlaylists.first?.playlist.coverURL,
                title: L.string("home.likedCollections"),
                subtitle: String(format: L.string("home.likedCollectionsCount"),
                                 mergedCollectionCount)),
            AlohaCoverFlowItem(
                id: "aloha-my-playlists",
                coverURL: viewModel.playlists.first?.tracks.first?.coverURL
                    ?? model.ownPlaylists.first?.playlist.coverURL,
                title: L.string("home.myPlaylists"),
                subtitle: String(format: L.string("home.playlistsCount"),
                                 mergedMyPlaylistCount)),
            AlohaCoverFlowItem(
                id: "aloha-liked-artists",
                coverURL: viewModel.favorites.artists.first?.artwork,
                title: L.string("home.likedArtists"),
                subtitle: String(format: L.string("home.likedArtistsCount"),
                                 mergedLikedArtistCount)),
        ] + albums.map { item in
            let version = albumVersion(item)
            let count = (version.album.trackCount ?? 0) > 0
                ? String(format: L.string("coda.songCount"),
                         version.album.trackCount ?? 0) : nil
            return AlohaCoverFlowItem(
                id: item.id,
                coverURL: version.album.coverURL
                    ?? item.hits.compactMap(\.album.coverURL).first,
                title: version.album.title,
                subtitle: [version.album.artistName, count]
                    .compactMap { $0 }.filter { !$0.isEmpty }
                    .joined(separator: " · "))
        }
    }

    /// A card cover opens its page; an album cover
    /// opens the album (the four cards lead the row).
    private func openCoverFlow(at index: Int) {
        switch index {
        case 0: openTarget = .likedSongs
        case 1: openTarget = .likedCollections
        case 2: openTarget = .myPlaylists
        case 3: openTarget = .likedArtists
        default: openAlbum(at: index - 4)
        }
    }

    /// Centred-cover tap opens the album
    /// (PhoneCoverFlow.swift:763-765 target .album).
    private func openAlbum(at index: Int) {
        guard albums.indices.contains(index) else { return }
        let item = albums[index]
        page.focusedAlbum = item.id
        openTarget = .album(item.id + "|" + albumVersion(item).platform.provider)
    }

    private func albumHit(_ key: String)
        -> (AlohaCollectedAlbum, (album: AlohaPluginAlbum, platform: AlohaScriptPlatform))? {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let item = model.albums.first(where: { $0.id == parts[0] }),
              let hit = item.hits.first(where: { $0.platform.provider == parts[1] })
        else { return nil }
        return (item, hit)
    }

    private func artistHit(_ key: String)
        -> (artist: AlohaPluginArtist, platform: AlohaScriptPlatform)? {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let item = model.artists.first(where: { $0.id == parts[0] })
        else { return nil }
        return item.hits.first { $0.platform.provider == parts[1] }
    }

    /// Jack 2026-12-16: the 收藏 page also carries
    /// 我喜欢的歌曲， 专辑和歌单 and 我的歌单 cards;
    /// Jack 2026-12-22: 喜欢的艺人 card too (it was
    /// missing here — only on the music page). Glyph
    /// and count are Yingxia's liked-artists link
    /// (MusicLikedArtistsView.swift:31-51: music.mic,
    /// title, artist count); the page it opens is the
    /// same MusicLikedArtistsView.
    /// above the Coda collections wall.
    /// Titles, counts and glyphs are the music page's own
    /// (AlohaHomeView likedSongs/likedCollections rows);
    /// always shown, empty counts included, so both pages
    /// stay reachable from here.
    private var likedCards: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top),
                            GridItem(.flexible(), spacing: 16, alignment: .top)],
                  alignment: .leading, spacing: 16) {
            likedCard(icon: "heart.fill",
                      title: L.string("home.likedSongs"),
                      subtitle: String(format: L.string("home.likedSongsCount"),
                                       mergedLikedSongCount)) {
                openTarget = .likedSongs
            }
            likedCard(icon: "square.stack.fill",
                      title: L.string("home.likedCollections"),
                      subtitle: String(format: L.string("home.likedCollectionsCount"),
                                       mergedCollectionCount)) {
                openTarget = .likedCollections
            }
            likedCard(icon: "music.note.list",
                      title: L.string("home.myPlaylists"),
                      subtitle: String(format: L.string("home.playlistsCount"),
                                       mergedMyPlaylistCount)) {
                openTarget = .myPlaylists
            }
            likedCard(icon: "music.mic",
                      title: L.string("home.likedArtists"),
                      subtitle: String(format: L.string("home.likedArtistsCount"),
                                       mergedLikedArtistCount)) {
                openTarget = .likedArtists
            }
        }
        .padding(.horizontal, contentInset)
        .task { await viewModel.reloadFavorites() }
    }

    private func likedCard(icon: String, title: String, subtitle: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 48 * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(accent.gradient,
                                in: RoundedRectangle(cornerRadius: 48 * 0.3, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .glassSurface(.regular.interactive(),
                          in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(AlohaLibraryPressStyle.interactiveCard)
    }

    /// controls (:132-146): segmented tabs capped at 220,
    /// the count, then the platform filter when there is
    /// more than one signed-in platform.
    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Picker(L.string("coda.library.collectionType"), selection: $page.tab) {
                    Text(L.string("coda.library.albumsTab")).tag(AlohaCollectionsPageState.Tab.albums)
                    Text(L.string("coda.library.artistsTab")).tag(AlohaCollectionsPageState.Tab.artists)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 220)
                Spacer(minLength: 0)
                Text(tab == .albums
                     ? String(format: L.string("coda.library.albumCount"), albums.count)
                     : String(format: L.string("coda.library.artistCount"), mergedArtistCount))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            if platforms.count > 1 { platformFilter }
        }
        .padding(.horizontal, contentInset)
    }

    /// platformFilter + platformChip (:148-176): mark 16,
    /// short name, selected accent semibold on accent 0.14,
    /// else primary on primary 0.06, height 32.
    private var platformFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                platformChip(nil)
                ForEach(platforms, id: \.provider) { platformChip($0) }
            }
        }
        .scrollClipDisabled()
    }

    private func platformChip(_ platform: AlohaScriptPlatform?) -> some View {
        let isSelected = filter == platform?.provider
        return Button { page.platform = platform?.provider } label: {
            HStack(spacing: 6) {
                if let platform {
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 16)
                        .accessibilityHidden(true)
                }
                Text(platform?.descriptor.shortName ?? L.string("coda.library.allPlatforms"))
            }
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? accent : Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(isSelected ? accent.opacity(0.14) : Color.primary.opacity(0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(AlohaLibraryPressStyle(scale: 0.94, dimming: 0.7))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoadingCollections
            && !(tab == .artists && !localOnlyArtists.isEmpty) {
            cardLoadingSkeleton
        } else {
            switch tab {
            case .albums:
                if albums.isEmpty {
                    if model.collectionErrors.isEmpty {
                        emptyState(icon: "square.stack", title: L.string("coda.library.noSavedAlbums"))
                            .frame(maxWidth: .infinity, minHeight: 300)
                    }
                } else { albumWall }
            case .artists:
                if artists.isEmpty && localOnlyArtists.isEmpty {
                    if model.collectionErrors.isEmpty {
                        emptyState(icon: "music.microphone", title: L.string("coda.library.noFollowedArtists"))
                            .frame(maxWidth: .infinity, minHeight: 300)
                    }
                } else { artistWall }
            }
        }
    }

    /// albumWall (:199-221): phone adaptive from 100 at
    /// spacing 12, radius 16; else 178 columns spacing 16,
    /// radius 22; row spacing 16 either way.
    private var albumWall: some View {
        LazyVGrid(columns: isPhone
                    ? [GridItem(.adaptive(minimum: 100), spacing: 12, alignment: .top)]
                    : [GridItem(.adaptive(minimum: 178, maximum: 178), spacing: 16, alignment: .top)],
                  alignment: .leading, spacing: 16) {
            ForEach(albums) { item in
                let version = albumVersion(item)
                Button {
                    page.focusedAlbum = item.id
                    openTarget = .album(item.id + "|" + version.platform.provider)
                } label: {
                    AlohaLibraryCoverCard(
                        coverURL: version.album.coverURL
                            ?? item.hits.compactMap(\.album.coverURL).first,
                        title: version.album.title, subtitle: version.album.artistName,
                        playCount: 0, width: isPhone ? nil : 178,
                        cornerRadius: isPhone ? 16 : 22, reservesTitleSpace: false,
                        badgePlatforms: item.platforms, badgeLabel: nil, panel: panel)
                }
                .buttonStyle(AlohaLibraryPressStyle.interactiveCard)
                .contextMenu {
                    if item.hits.count > 1 {
                        ForEach(item.hits, id: \.platform.provider) { hit in
                            Button {
                                page.focusedAlbum = item.id
                                openTarget = .album(item.id + "|" + hit.platform.provider)
                            } label: {
                                Text(String(format: L.string("coda.library.viewOn"),
                                            hit.platform.descriptor.name))
                            }
                        }
                    }
                }
                .accessibilityIdentifier("collectionAlbum-\(version.album.id)")
                .id(item.id)
            }
        }
        .padding(.horizontal, contentInset)
    }

    /// artistWall (:223-245): CardGrid min 140 (compact two
    /// flexible columns), artist card 80/100 radius 12,
    /// name headline, platform marks 14 under it.
    private var artistWall: some View {
        let compact = horizontalSizeClass == .compact
        return LazyVGrid(columns: compact
                    ? [GridItem(.flexible(), spacing: 16, alignment: .top),
                       GridItem(.flexible(), spacing: 16, alignment: .top)]
                    : [GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 16, alignment: .top)],
                  alignment: .leading, spacing: 24) {
            ForEach(artists) { item in
                let version = artistVersion(item)
                Button {
                    openTarget = .artist(item.id + "|" + version.platform.provider)
                } label: {
                    VStack(spacing: 4) {
                        artistCard(version.artist)
                        HStack(spacing: 4) {
                            platformMarkRow(item.platforms)
                            if isLocallyLiked(item) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(accent)
                                    .accessibilityLabel(L.string("home.likedArtists"))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(AlohaLibraryPressStyle.interactiveCard)
                .contextMenu {
                    if item.hits.count > 1 {
                        ForEach(item.hits, id: \.platform.provider) { hit in
                            Button {
                                openTarget = .artist(item.id + "|" + hit.platform.provider)
                            } label: {
                                Text(String(format: L.string("coda.library.viewOn"),
                                            hit.platform.descriptor.name))
                            }
                        }
                    }
                }
                .accessibilityIdentifier("collectionArtist-\(version.artist.id)")
            }
            ForEach(localOnlyArtists) { local in
                Button {
                    openTarget = .localArtist(local.name)
                } label: {
                    VStack(spacing: 4) {
                        artistCard(AlohaPluginArtist(
                            id: local.id, name: local.name,
                            coverURL: local.artwork, provider: "local"))
                        Image(systemName: "heart.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                            .accessibilityLabel(L.string("home.likedArtists"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(AlohaLibraryPressStyle.interactiveCard)
                .contextMenu {
                    Button(role: .destructive) {
                        Task { await viewModel.toggleLike(artist: local) }
                    } label: {
                        Label(L.string("favorites.unlike"), menuIcon: "heart.slash")
                    }
                }
                .accessibilityIdentifier("collectionArtist-local-\(local.id)")
            }
        }
        .padding(.horizontal, contentInset)
    }

    /// ProfileDetailArtistCardBody (ProfileDetailLayout
    /// :74-94): cover 80 compact / 100, radius 12, spacing
    /// 8, name headline one line.
    private func artistCard(_ artist: AlohaPluginArtist) -> some View {
        let side: CGFloat = isPhone ? 80 : 100
        return VStack(spacing: 8) {
            Group {
                if let cover = artist.coverURL {
                    CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                        placeholder: { coverPlaceholder }
                } else { coverPlaceholder }
            }
            .frame(width: side, height: side)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(AlohaContentText.display(artist.name)).font(.headline).foregroundStyle(.primary).lineLimit(1)
        }
        .frame(width: side)
        .contentShape(Rectangle())
    }

    /// PlatformMarkRow (PlatformMark:164-177): marks 14,
    /// spacing size*0.25, secondary.
    private func platformMarkRow(_ platforms: [AlohaScriptPlatform]) -> some View {
        HStack(spacing: 14 * 0.25) {
            ForEach(platforms, id: \.provider) { platform in
                AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                  shortName: platform.descriptor.shortName,
                                  name: platform.descriptor.name, size: 14)
            }
        }
        .foregroundStyle(.secondary)
        .fixedSize()
    }

    /// failures (:258-278): mark 20 secondary, message,
    /// retry that platform's collections.
    @ViewBuilder
    private var failures: some View {
        ForEach(model.collectionErrors, id: \.platform.provider) { failure in
            HStack(spacing: 8) {
                AlohaPlatformMark(provider: failure.platform.provider,
                                  glyph: failure.platform.descriptor.glyph,
                                  shortName: failure.platform.descriptor.shortName,
                                  name: failure.platform.descriptor.name, size: 20)
                    .foregroundStyle(.secondary)
                Text(failure.message).lineLimit(2).foregroundStyle(.secondary)
                Button(L.string("coda.retry")) {
                    Task { await model.reloadCollections(failure.platform, platforms: platforms) }
                }
            }
            .font(.subheadline)
            .padding(.horizontal, contentInset)
        }
    }

    private var cardLoadingSkeleton: some View {
        LazyVGrid(columns: horizontalSizeClass == .compact
                    ? [GridItem(.flexible(), spacing: 16, alignment: .top),
                       GridItem(.flexible(), spacing: 16, alignment: .top)]
                    : [GridItem(.adaptive(minimum: 178, maximum: 178), spacing: 16, alignment: .top)],
                  alignment: .leading, spacing: 24) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    AlohaLibrarySkeleton(cornerRadius: 22, panel: panel)
                        .aspectRatio(1, contentMode: .fit)
                    AlohaLibrarySkeleton(cornerRadius: 4, panel: panel).frame(height: 14)
                    AlohaLibrarySkeleton(cornerRadius: 4, panel: panel)
                        .frame(maxWidth: 100).frame(height: 11)
                }
            }
        }
        .padding(.horizontal, contentInset)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.string("coda.library.loadingCollections"))
    }

    private func emptyState(icon: String, title: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var coverPlaceholder: some View {
        ZStack {
            Rectangle().fill(panel.opacity(0.5))
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(panel)
        }
    }
}

// MARK: - 播放排行 (Coda SidebarView.swift:492-836, rankingOnly)

/// The account's most-played songs on one platform:
/// 听歌排行 header with the period picker, then the rows
/// with play counts trailing. Only the colour theme is
/// Aloha's.
private struct AlohaPlayRankingPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    let platform: AlohaScriptPlatform
    let accent: Color
    let panel: Color
    let settings: PluginSettings
    let contentInset: CGFloat

    @State private var week = true
    @State private var rankPeriod = 2
    @State private var records: [(song: AlohaPluginSong, playCount: Int)] = []
    @State private var isLoading = false
    @State private var error: String?

    /// A platform's own ranking periods
    /// (ScriptPlatform+Capabilities:750-758); empty means
    /// the 最近一周 / 全部时间 picker.
    private var periods: [(title: String, value: Int)] {
        (platform.registration.capabilities["coda.stats@1"]?.values["periods"]?.array ?? [])
            .compactMap { period in
                guard let title = period["title"]?.string,
                      let value = period["value"]?.int else { return nil }
                return (title, value)
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                rankingHeader.padding(.horizontal, contentInset)
                rankingSongs
            }
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { ThemeBackdrop(settings: settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await load(force: true) }
        .task(id: "\(platform.provider)|\(platform.activeUserID)|\(week)|\(rankPeriod)") {
            await load(force: false)
        }
        .onAppear {
            if let first = periods.first, !periods.contains(where: { $0.value == rankPeriod }) {
                rankPeriod = first.value
            }
        }
    }

    /// rankingHeader (:663-681): section title, picker
    /// beside it or under it when narrow.
    private var rankingHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                Text(L.string("coda.library.rankingTitle"))
                    .font(.title2.weight(.semibold)).foregroundStyle(.primary)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                periodPicker
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(L.string("coda.library.rankingTitle"))
                    .font(.title2.weight(.semibold)).foregroundStyle(.primary)
                periodPicker
            }
        }
    }

    /// rankingPeriodPicker (:688-706): segmented, width 180.
    @ViewBuilder
    private var periodPicker: some View {
        if !periods.isEmpty {
            Picker(L.string("coda.library.rankingPeriod"), selection: $rankPeriod) {
                ForEach(periods, id: \.value) { period in
                    Text(period.title).tag(period.value)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
        } else {
            Picker(L.string("coda.library.rankingPeriod"), selection: $week) {
                Text(L.string("coda.library.rankingWeek")).tag(true)
                Text(L.string("coda.library.rankingAll")).tag(false)
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
        }
    }

    /// rankingSongsContent (:712-735): loading / error /
    /// empty at minHeight 220, else the rows.
    @ViewBuilder
    private var rankingSongs: some View {
        if isLoading {
            HStack(spacing: 8) { AlohaLoadingMark(size: 20); Text(L.string("coda.library.rankingLoading")) }
                .frame(maxWidth: .infinity, minHeight: 220)
        } else if let error {
            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 40)).foregroundStyle(.tertiary)
                VStack(spacing: 8) {
                    Text(L.string("plugin.status.failed")).font(.headline)
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button(L.string("coda.retry")) { Task { await load(force: true) } }
                    .buttonStyle(.borderedProminent).tint(accent).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(40)
        } else if records.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 40)).foregroundStyle(.tertiary)
                Text(L.string("coda.library.rankingEmpty")).font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        } else {
            // MusicTrackPanel vertical rows (TrackList
            // :184-274): cover 48 radius 6, height 64,
            // padding h12 v8, list inset contentInset-12,
            // trailing "N 次" instead of the duration.
            LazyVStack(spacing: 0) {
                ForEach(Array(records.enumerated()), id: \.offset) { index, record in
                    Button {
                        alohaPlayPluginSongs(records.map(\.song), at: index,
                                             title: L.string("coda.library.rankingTitle"),
                                             viewModel: viewModel)
                    } label: {
                        HStack(spacing: 12) {
                            Group {
                                if let cover = record.song.coverURL {
                                    CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                                        placeholder: { coverPlaceholder }
                                } else { coverPlaceholder }
                            }
                            .frame(width: 48, height: 48).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .alohaLiftCoverSource()
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AlohaContentText.display(record.song.title)).font(.body.weight(.medium)).lineLimit(1)
                                Text(AlohaContentText.display([record.song.artists, record.song.album]
                                        .filter { !$0.isEmpty }.joined(separator: " - ")))
                                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text(String(format: L.string("coda.library.playTimes"),
                                        record.playCount))
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(height: 64)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // Coda ranking rows are MusicTrackPanel
                    // rows (SidebarView.swift:729), so they
                    // carry the TrackList song menu
                    // (TrackList.swift:288,545-622); Aloha's
                    // hand-built rows had none (Jack
                    // 2026-12-22: 音乐库页面统一菜单).
                    .alohaSongMenu(spec: AlohaPluginSongMenu(
                        song: record.song, songs: records.map(\.song),
                        index: index,
                        title: L.string("coda.library.rankingTitle"),
                        viewModel: viewModel, current: .library).spec) {
                        alohaPlayPluginSongs(records.map(\.song), at: index,
                                             title: L.string("coda.library.rankingTitle"),
                                             viewModel: viewModel)
                    }
                }
            }
            .padding(.horizontal, max(0, contentInset - 12))
            .accessibilityIdentifier("accountRankingScroll")
        }
    }

    private var coverPlaceholder: some View {
        ZStack {
            Rectangle().fill(panel.opacity(0.5))
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(panel)
        }
    }

    /// loadRecords (:789-836): own periods go through
    /// getListeningRank, else getPlayRanking(null, week);
    /// failure keeps the generic retry message.
    private func load(force: Bool) async {
        let requestedWeek = week
        let period = rankPeriod
        error = nil
        isLoading = records.isEmpty
        do {
            let value: AlohaJSONValue
            if !periods.isEmpty, platform.has("coda.stats@1", "getListeningRank") {
                value = try await platform.call(
                    "coda.stats@1", "getListeningRank", .number(Double(period)))
            } else {
                value = try await platform.call(
                    "coda.stats@1", "getPlayRanking", .null, .bool(requestedWeek))
            }
            guard week == requestedWeek, rankPeriod == period else { return }
            records = AlohaPluginModels.items(value).compactMap { item in
                guard let song = AlohaPluginModels.song(item["song"] ?? item,
                                                        provider: platform.provider)
                else { return nil }
                return (song, item["playCount"]?.int ?? 0)
            }
            AlohaPluginSongRegistry.shared.remember(records.map(\.song))
            isLoading = false
        } catch {
            guard week == requestedWeek, rankPeriod == period else { return }
            self.error = L.string("coda.library.rankingFailed")
            isLoading = false
        }
    }
}

/// Coda `CloudView` (Navigation.swift:291-292), reached
/// by the landscape bar's 云盘 shortcut
/// (IOSMainWindow.swift:1293-1303): the signed-in cloud
/// platform's cloud songs. No such platform: Coda pops
/// login instead of navigating (:1299-1301
/// `showLogin = true`); here the page pops the same
/// login sheet on arrival and stays behind it.
struct AlohaCloudSongsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @State private var songs: [AlohaPluginSong] = []
    @State private var loading = true
    @State private var error: String?
    @State private var showLogin = false
    @StateObject private var loginSession = AlohaPlatformLoginSession()

    private var cloudPlatform: AlohaScriptPlatform? {
        manager.browsingPlatforms.first { $0.isSignedIn && $0.descriptor.supports("cloud") }
    }

    var body: some View {
        Group {
            // The page exists from the first frame: the
            // cloud platform is known synchronously, so
            // render the song page (skeleton + Cover Flow
            // row) while the fetch runs instead of after
            // it — waiting for the network left the push
            // landing on a spinner with no row, then the
            // whole page popped in at once (Jack
            // 2026-12-15: 点击云盘卡一次才显示页面).
            if let platform = cloudPlatform {
                AlohaPluginSongsView(
                    request: AlohaSongsPageRequest(
                        title: L.string("coda.library.cloud"),
                        platform: platform, songs: songs, current: .cloud),
                    viewModel: viewModel,
                    isLoading: loading, error: error,
                    reload: { await load() })
            } else if loading {
                AlohaLoadingMark(size: 44)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
                    .navigationTitle("")
                    .alohaHiddenNavigationBarBackground()
                    .alohaPlayerInset(player: viewModel.player)
            } else {
                // No signed-in cloud platform (or the fetch
                // failed): login, as Coda pops it
                // (IOSMainWindow.swift:1299-1301).
                VStack(spacing: 12) {
                    Image(systemName: "icloud")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(.secondary)
                    if let error {
                        Text(error).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    Button(L.string("coda.library.login")) { showLogin = true }
                        .buttonStyle(.borderedProminent)
                        .tint(viewModel.settingsStore.settings.themeAccent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
                .navigationTitle("")
                .alohaHiddenNavigationBarBackground()
                .alohaPlayerInset(player: viewModel.player)
            }
        }
        // Showing page marks 云盘 (Coda coverFlowShortcut:
        // the library destination in the path is the
        // mark, IOSMainWindow.swift:1186-1191).
        .onAppear { AlohaCoverFlowChrome.shared.setCurrent(.cloud) }
        .task(id: cloudPlatform?.provider ?? "") { await load() }
        .sheet(isPresented: $showLogin, onDismiss: { loginSession.end() }) {
            AlohaLoginSheet(settingsStore: viewModel.settingsStore,
                            initialSource: manager.enabledSources.first?.source.id ?? "",
                            addsAccount: false, session: loginSession)
        }
        .onChange(of: loginSession.isFinished) { if $0 { showLogin = false } }
    }

    private func load() async {
        guard let found = cloudPlatform else {
            loading = false
            // Coda pops login for 云盘 with no auth
            // (IOSMainWindow.swift:1299-1301).
            showLogin = true
            return
        }
        loading = true
        defer { loading = false }
        do {
            let fetched = try await found.cloudSongs()
            AlohaPluginSongRegistry.shared.remember(fetched)
            songs = fetched
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
