import Combine
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import QuartzCore
import SwiftUI
import UIKit
import Vision

// MARK: - Coda 推荐 / 探索 pages on platform plugins
//
// Ported from Coda 0.1.7 (1e8deb6, Wow-CaiCai/Coda), rendered in Aloha's frame
// (ThemeBackdrop + color theme, Yingxia shelf/card rhythm from
// MusicBrowseView) instead of Coda's Theme:
// - 推荐 = `HomeView` → `AggregateHomeView`
//   (`Features/Home/HomeView.swift:265-270`,
//   `AggregateHomeView.swift:1-72`): every enabled platform's
//   recommendations on one page; no platform → 「无内容」
//   (:65-69). Featured row 「专属精选推荐」 (:74-113) with
//   daily / continuous-mix / radar / playlist cards
//   (`AggregateHomeModel.swift:290-390`, card 250×334
//   `FeaturedCard.swift:4-66`); sections grouped scenes →
//   songs → playlists → albums → artists
//   (`AggregateHomeView.swift:185-266`).
// - 探索 = search field over the 精选 shelves
//   (`Features/Pages/SearchView.swift:488-489`,
//   `Features/Explore/ExploreShelves.swift:1-179`): charts
//   shelf, then one shelf per playlist category merged across
//   platforms (`AggregateExplore.swift:1-206`), category grid
//   page and 排行榜 page (`ExploreView.swift:1-109`).
// - Data: the plugin capabilities Coda calls —
//   `coda.home@1.getHomeFeed/getHomeSongs`,
//   `recommendations@1.*`, `coda.charts@1.getToplists/
//   getToplistPreview`, `coda.browse@1.getNewAlbums/
//   getTopArtists/getRadarPlaylists`, `explore@1.getShelves/
//   getSectionItems`, `catalog@1.getPlaylistDetail/
//   getAlbumDetail/getArtistDetail/getSimilarSongs`
//   (`ScriptPlatform+Capabilities.swift:192-383,559-680`).
//   Home blocks/modules come from the `coda.home@1` values
//   (`ScriptPlatform.swift:157-186`, parsed in
//   AlohaScriptPlatform.makeDescriptor).
// - Playback: a tapped song joins Aloha's queue; the plugin
//   resolves it through `playback.audio@1.getAudioSource`
//   (`ScriptAudioSource.swift:35-55`) as a stream provider on
//   the `.ext` route (ExtProvider's shape), with qq/netease
//   catalog ids kept so the existing channels can also answer.
//
// Stated gaps (not invented): Qishui scenes module,
// encrypted-stream
// schemes (qmc etc. — plain URL only), artist section
// pages (shelf headers carry no chevron/action yet), featured
// hover play button, HorizontalPagingScrollView windowing,
// aggregate-grid/search-kind live reload (snapshot routes).

/// Scene-feed paging state (Coda QishuiFeedState,
/// QishuiFeedModels.swift:34-45).
struct AlohaSceneFeedState {
    var startedAt: Int64
    var requestCount: Int
    var cursor: String
    var hasMore: Bool
    static func fresh() -> AlohaSceneFeedState {
        AlohaSceneFeedState(
            startedAt: Int64(Date().timeIntervalSince1970),
            requestCount: 0, cursor: "", hasMore: true)
    }
}

/// Continuous-mix refill source (batchOC, Jack
/// 2026-12-31 16:47 HST). Coda keeps FM as an
/// upcoming stream and scenes as queue + cursor
/// (PlayerService.swift:1403-1467, :642-668,
/// :1508-1528); Aloha's queue form is kept, so
/// this only owns fetching the next batch --
/// the player owns when. FM: no cursor, no
/// parameters (getPersonalFm). Scene: cursor
/// state, excluding the queue tail, played
/// history capped at 20 (QishuiFeedModels
/// .swift:52-70). Session is not persisted
/// across relaunch (stated gap; Coda persists
/// isFM + source).
@MainActor
final class AlohaContinuousMixSource {
    enum Kind { case fm, scene }
    let kind: Kind
    let platform: AlohaScriptPlatform
    let title: String
    private(set) var sceneState: AlohaSceneFeedState
    private var played: [(id: String, duration: Double,
                          playedMillis: Int)] = []

    init(kind: Kind, platform: AlohaScriptPlatform, title: String,
         sceneState: AlohaSceneFeedState = .fresh()) {
        self.kind = kind
        self.platform = platform
        self.title = title
        self.sceneState = sceneState
    }

    var hasMore: Bool { kind == .fm || sceneState.hasMore }

    /// Record a finished / skipped scene song
    /// (Coda recordPlayed: position > 0, deduped
    /// by id, capped at 20, played_mills capped
    /// at the duration).
    func recordPlayed(track: PlaylistTrack, position: Double) {
        guard kind == .scene, position > 0,
              let id = Self.sceneID(of: track) else { return }
        let duration = track.durationSeconds ?? position
        let millis = Int(min(position, duration) * 1000)
        played.removeAll { $0.id == id }
        played.append((id, duration, millis))
        if played.count > 20 {
            played.removeFirst(played.count - 20)
        }
    }

    func nextBatch(queueTracks: [PlaylistTrack]) async throws
        -> [AlohaPluginSong] {
        switch kind {
        case .fm:
            return try await platform.personalFm()
        case .scene:
            // Excluding: queue tail 200 + current
            // (PlaybackQueuePlan.swift:247-251).
            let excluding = queueTracks.suffix(200)
                .compactMap { Self.sceneID(of: $0) }
            let playedJSON: [AlohaJSONValue] = played.map {
                .object([
                    "media_id": .string($0.id),
                    "type": .string("track"),
                    "duration": .number($0.duration),
                    "played_mills": .number(Double($0.playedMillis)),
                ])
            }
            let result = try await platform.sceneFeed(
                state: sceneState, title: title,
                excluding: excluding, played: playedJSON)
            sceneState = result.state
            return result.songs
        }
    }

    /// Qishui track id for a queued track: the
    /// registered song's data.qishui.trackID,
    /// else the plugin song id.
    static func sceneID(of track: PlaylistTrack) -> String? {
        let parts = track.videoId.split(separator: ":",
                                        maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "plugin" else { return nil }
        if let song = AlohaPluginSongRegistry.shared
            .song(provider: parts[1], id: parts[2]),
           let trackID = song.data["qishui"]?["trackID"]?.string {
            return trackID
        }
        return parts[2]
    }
}

// MARK: Models (ExploreModels.swift / HomeSection.swift)

struct AlohaHomeBlock: Hashable, Sendable {
    enum Layout: Hashable, Sendable { case songs, playlists }
    let slot: String
    let title: String
    let layout: Layout
    var requiresLogin = false
    var isOptional = false
}

enum AlohaHomeModule: Hashable, Sendable {
    case similar, scenes, albums, artists
    case discovery(String)
    var id: String {
        switch self {
        case .similar: "similar"
        case .scenes: "scenes"
        case .albums: "albums"
        case .artists: "artists"
        case .discovery(let slot): "discovery:\(slot)"
        }
    }
}

enum AlohaHomeContent: Equatable, Sendable {
    case playlists([AlohaPluginPlaylist])
    case songs([AlohaPluginSong])
    var isEmpty: Bool {
        switch self {
        case .playlists(let values): values.isEmpty
        case .songs(let values): values.isEmpty
        }
    }
}

enum AlohaExploreTier: Int, Comparable, Sendable {
    case recommended, popular, curated, styles
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct AlohaExploreShelf: Hashable, Sendable {
    let title: String
    let feed: String
    let tier: AlohaExploreTier
}

struct AlohaRadarPlaylist: Identifiable, Equatable, Sendable {
    let playlist: AlohaPluginPlaylist
    let subtitle: String?
    var id: String { playlist.provider + ":" + playlist.id }
}

// MARK: - Capability calls (ScriptPlatform+Capabilities.swift)

extension AlohaScriptPlatform {
    var homeBlocks: [AlohaHomeBlock] { descriptor.homeBlocks }
    var homeModules: [AlohaHomeModule] { descriptor.homeModules }
    func homeBlock(_ slot: String) -> AlohaHomeBlock? { homeBlocks.first { $0.slot == slot } }
    func homeTitle(for slot: String) -> String { homeBlock(slot)?.title ?? slot }
    func showsSongRows(_ slot: String) -> Bool { homeBlock(slot)?.layout == .songs }
    var dailyTitle: String { descriptor.homeDailyTitle ?? descriptor.dailySongsTitle ?? L.string("coda.dailySongs") }
    var isSignedIn: Bool { hasSession }
    /// No login at all (原始/youtube): used by default once
    /// the plugin is enabled, card tap can still switch off.
    var isNoAuth: Bool {
        !source.requires.contains("auth@1")
            && !has("auth@1", "createQr") && !has("auth@1", "webLogin")
            && !has("auth@1", "submitLoginForm") && !has("auth@1", "getProfile")
    }

    /// `homeFeed(refresh:)` (:561-575).
    func homeFeed(refresh: Bool) async throws -> [String: AlohaHomeContent] {
        let value = try await call("coda.home@1", "getHomeFeed", .bool(refresh))
        var content: [String: AlohaHomeContent] = [:]
        for block in homeBlocks {
            guard let entry = value[block.slot] else { continue }
            switch block.layout {
            case .songs: content[block.slot] = .songs(AlohaPluginModels.songs(entry, provider: provider))
            case .playlists:
                var seen = Set<String>()
                content[block.slot] = .playlists(AlohaPluginModels.playlists(entry, provider: provider)
                    .filter { seen.insert($0.id).inserted })
            }
        }
        return content
    }

    /// `homeSongs(areaID:)` (:577-586).
    func homeSongs(areaID: Int) async throws -> [AlohaPluginSong] {
        if has("coda.home@1", "getHomeSongs") {
            return AlohaPluginModels.songs(
                try await call("coda.home@1", "getHomeSongs", .number(Double(areaID))), provider: provider)
        }
        guard areaID == 0 else { throw AlohaPluginError.host("unsupported", L.string("plugin.error.unsupportedFeature")) }
        return try await recommendedSongs()
    }

    /// `recommendedSongs()` / `dailySongs()` (:281-293).
    func recommendedSongs() async throws -> [AlohaPluginSong] {
        if has("recommendations@1", "getRecommendedSongs") {
            return AlohaPluginModels.songs(try await call("recommendations@1", "getRecommendedSongs"), provider: provider)
        }
        return AlohaPluginModels.songs(try await call("recommendations@1", "getDailySongs"), provider: provider)
    }

    func dailySongs() async throws -> [AlohaPluginSong] {
        if has("recommendations@1", "getDailySongs") {
            return AlohaPluginModels.songs(try await call("recommendations@1", "getDailySongs"), provider: provider)
        }
        return try await recommendedSongs()
    }

    func personalFm() async throws -> [AlohaPluginSong] {
        AlohaPluginModels.songs(try await call("recommendations@1", "getPersonalFm"), provider: provider)
    }

    /// Qishui default scene feed (Coda
    /// ScriptPlatform+Capabilities.swift:602-638
    /// `continueQishuiFeed`, scene
    /// QishuiFeedModels.swift:10 defaultRecommendation
    /// mode "default"). batchOC: the returned state
    /// is kept and sent back on refill, only the
    /// fields the response carries are written
    /// back (Coda :631-637).
    func sceneFeed(state: AlohaSceneFeedState, title: String,
                   excluding: [String],
                   played: [AlohaJSONValue]) async throws
        -> (songs: [AlohaPluginSong], state: AlohaSceneFeedState) {
        let request: AlohaJSONValue = .object([
            "state": .object([
                "startedAt": .number(Double(state.startedAt)),
                "requestCount": .number(Double(state.requestCount)),
                "cursor": .string(state.cursor),
                "hasMore": .bool(state.hasMore),
            ]),
            "excluding": .array(excluding.map { .string($0) }),
            "played": .array(played),
            "kind": .string("scene"),
            "scene": .object([
                "title": .string(title),
                "mode": .string("default"),
                "sceneId": .null,
            ]),
        ])
        let value = try await call("coda.home@1", "getSceneFeed", request)
        var next = state
        if let returned = value["state"] {
            if let count = returned["requestCount"]?.int {
                next.requestCount = count
            }
            if let cursor = returned["cursor"]?.string {
                next.cursor = cursor
            }
            if let hasMore = returned["hasMore"]?.bool {
                next.hasMore = hasMore
            }
        }
        return (AlohaPluginModels.songs(value["songs"], provider: provider),
                next)
    }

    /// `recommendedPlaylists(limit:)` (:277-279).
    func recommendedPlaylists(limit: Int) async throws -> [AlohaPluginPlaylist] {
        AlohaPluginModels.playlists(
            try await call("recommendations@1", "getRecommendedCollections", .number(Double(limit))), provider: provider)
    }

    /// `toplists()` (:248-257): chart kind rides in the data.
    func toplists() async throws -> [AlohaPluginPlaylist] {
        AlohaPluginModels.playlists(try await call("coda.charts@1", "getToplists"), provider: provider).map {
            var chart = $0
            chart.data[AlohaPluginModels.kindKey] = "chart"
            return chart
        }
    }

    /// `toplistPreview(id:)` (ScriptPlatform+Capabilities.swift:241-255):
    /// every preview row (the shelf shows ten, the play queue
    /// takes them all), keeping previousRank/growthRatio.
    func toplistPreview(_ chart: AlohaPluginPlaylist) async throws -> [AlohaChartPreviewRow] {
        guard has("coda.charts@1", "getToplistPreview") else { return [] }
        let value = try await call("coda.charts@1", "getToplistPreview", AlohaPluginModels.json(chart))
        return AlohaPluginModels.items(value).compactMap { row in
            guard let song = AlohaPluginModels.song(row["song"] ?? row, provider: provider) else { return nil }
            return AlohaChartPreviewRow(song: song, previousRank: row["previousRank"]?.int,
                                        growthRatio: row["growthRatio"]?.double)
        }
    }

    /// `newAlbums` / `topArtists` / `radarPlaylists` (:686-724).
    func newAlbums(limit: Int, offset: Int = 0) async throws -> [AlohaPluginAlbum] {
        AlohaPluginModels.albums(
            try await call("coda.browse@1", "getNewAlbums", .number(Double(limit)), .number(Double(offset))),
            provider: provider)
    }

    func topArtists(limit: Int) async throws -> [AlohaPluginArtist] {
        AlohaPluginModels.artists(
            try await call("coda.browse@1", "getTopArtists", .number(Double(limit))), provider: provider)
    }

    func radarPlaylists() async throws -> [AlohaRadarPlaylist] {
        let value = try await call("coda.browse@1", "getRadarPlaylists")
        let items = AlohaPluginModels.items(value)
        return zip(items, AlohaPluginModels.playlists(.array(items), provider: provider)).map {
            AlohaRadarPlaylist(playlist: $1, subtitle: $0["subtitle"]?.string)
        }
    }

    /// Explore shelves (:643-680): declared values, refreshed
    /// by `getShelves` when the plugin offers it.
    var exploreShelves: [AlohaExploreShelf] {
        dynamicExploreShelves ?? Self.mapShelves(registration.value("explore@1", "shelves")?.array ?? [])
    }

    func refreshExploreShelves() async -> Bool? {
        guard has("explore@1", "getShelves") else { return false }
        guard let value = try? await call("explore@1", "getShelves") else { return nil }
        let fresh = Self.mapShelves(AlohaPluginModels.items(value))
        guard !fresh.isEmpty else { return false }
        guard fresh.map(\.feed) != exploreShelves.map(\.feed) else { return false }
        dynamicExploreShelves = fresh
        return true
    }

    private static func mapShelves(_ items: [AlohaJSONValue]) -> [AlohaExploreShelf] {
        items.compactMap { shelf in
            guard let id = shelf["id"]?.string, let title = shelf["title"]?.string else { return nil }
            let tier: AlohaExploreTier = switch shelf["tier"]?.string {
            case "recommended": .recommended
            case "popular": .popular
            case "curated": .curated
            default: .styles
            }
            return AlohaExploreShelf(title: title, feed: id, tier: tier)
        }
    }

    /// `explorePage(_:cursor:)` (:672-680), page size 50.
    func explorePage(feed: String, offset: Int) async throws -> (playlists: [AlohaPluginPlaylist], hasMore: Bool) {
        let size = 50
        let value = try await call("explore@1", "getSectionItems",
                                   .string(feed), .number(Double(offset)), .number(Double(size)))
        let playlists = AlohaPluginModels.playlists(value, provider: provider)
        return (playlists, value["hasMore"]?.bool ?? (playlists.count >= size))
    }

    /// Playlist detail songs (`loadPlaylist`, :196-227).
    func playlistSongs(_ playlist: AlohaPluginPlaylist) async throws -> [AlohaPluginSong] {
        try await playlistDetail(playlist).songs
    }

    /// `getPlaylistDetail` whole answer (coda.d.ts catalog@1):
    /// the playlist object carries description / creator /
    /// playCount / isOwned / isSubscribed the page shows.
    func playlistDetail(_ playlist: AlohaPluginPlaylist) async throws
        -> (playlist: AlohaPluginPlaylist?, songs: [AlohaPluginSong]) {
        let value = try await call("catalog@1", "getPlaylistDetail", AlohaPluginModels.json(playlist))
        var merged = value["playlist"].flatMap { AlohaPluginModels.playlist($0, provider: provider) } ?? playlist
        // Keep the entry's identity/data; detail fills gaps
        // (loadPlaylist, ScriptPlatform+Capabilities.swift:
        // 185-208): the top-level isLiked / isOwned /
        // isSubscribed decide the star and … menu even when
        // no playlist object comes back. Someone else's
        // 「我喜欢」 is flagged liked too, so a known owner
        // decides ownership; an entry owned under another
        // account loses both flags on an account switch.
        merged.data = playlist.data.merging(merged.data) { _, new in new }
        if merged.title.isEmpty { merged.title = playlist.title }
        if merged.coverURL == nil { merged.coverURL = playlist.coverURL }
        if merged.description == nil { merged.description = playlist.description }
        let liked = value["isLiked"]?.bool
            ?? (merged.data[AlohaPluginModels.likedKey]?.bool == true)
        if liked { merged.data[AlohaPluginModels.likedKey] = true }
        let owner = merged.ownerID.flatMap { $0.isEmpty ? nil : $0 }
        if value["isOwned"]?.bool == nil, merged.isOwned == true,
           let owner, owner != activeUserID {
            merged.isOwned = nil
            merged.isSubscribed = nil
        }
        merged.isOwned = value["isOwned"]?.bool ?? merged.isOwned
            ?? (hasSession && (owner.map { $0 == activeUserID } ?? liked))
        merged.isSubscribed = value["isSubscribed"]?.bool ?? merged.isSubscribed
        return (merged, AlohaPluginModels.songs(value["songs"] ?? value, provider: provider))
    }

    func albumSongs(_ album: AlohaPluginAlbum) async throws -> [AlohaPluginSong] {
        try await albumDetail(album).songs
    }

    /// `getAlbumDetail` whole answer: description, credited
    /// artist id/avatar, release date for the hero and menu.
    func albumDetail(_ album: AlohaPluginAlbum) async throws
        -> (album: AlohaPluginAlbum?, songs: [AlohaPluginSong]) {
        let value = try await call("catalog@1", "getAlbumDetail", AlohaPluginModels.json(album))
        var detail = value["album"].flatMap { AlohaPluginModels.album($0, provider: provider) }
        if var merged = detail {
            if merged.description == nil { merged.description = album.description }
            if merged.artistID == nil { merged.artistID = album.artistID }
            if merged.artistAvatarURL == nil { merged.artistAvatarURL = album.artistAvatarURL }
            if merged.releaseDateMS == nil { merged.releaseDateMS = album.releaseDateMS }
            detail = merged
        }
        return (detail, AlohaPluginModels.songs(value["songs"], provider: provider))
    }

    func artistSongs(_ artist: AlohaPluginArtist) async throws -> [AlohaPluginSong] {
        try await artistDetail(artist).songs
    }

    func artistDetail(_ artist: AlohaPluginArtist) async throws
        -> (artist: AlohaPluginArtist?, songs: [AlohaPluginSong]) {
        let value = try await call("catalog@1", "getArtistDetail", AlohaPluginModels.json(artist))
        return (value["artist"].flatMap { AlohaPluginModels.artist($0, provider: provider) },
                AlohaPluginModels.songs(value["songs"], provider: provider))
    }

    /// 该歌手的其他专辑 (AlbumDetailView.swift:104-122,
    /// catalog@1.getArtistAlbums).
    func artistAlbums(_ artist: AlohaPluginArtist, limit: Int = 12,
                      offset: Int = 0) async throws -> [AlohaPluginAlbum] {
        guard has("catalog@1", "getArtistAlbums") else { return [] }
        let value = try await call("catalog@1", "getArtistAlbums",
                                   AlohaPluginModels.json(artist),
                                   .number(Double(limit)), .number(Double(offset)))
        return AlohaPluginModels.albums(value, provider: provider)
    }

    /// 相似歌手 (ArtistDetailView.swift:189-195 gate,
    /// ScriptPlatform+Capabilities.swift:299-303,
    /// catalog@1.getSimilarArtists).
    func similarArtists(_ artist: AlohaPluginArtist) async throws -> [AlohaPluginArtist] {
        guard has("catalog@1", "getSimilarArtists") else { return [] }
        let value = try await call("catalog@1", "getSimilarArtists",
                                   AlohaPluginModels.json(artist))
        return AlohaPluginModels.artists(value, provider: provider)
    }

    /// `searchSongs` for the explore search field
    /// (PluginManager.swift:268-275 shape).
    /// `likedSongs()` (ScriptPlatform+Capabilities.swift:123-129):
    /// the plugin's own liked list, else the liked playlist
    /// among the account's playlists (isLiked, PluginModels
    /// .swift:61) opened in full.
    func likedSongs() async throws -> [AlohaPluginSong] {
        if has("library@1", "getLikedSongs") {
            return AlohaPluginModels.songs(
                try await call("library@1", "getLikedSongs"), provider: provider)
        }
        guard has("library@1", "getUserPlaylists") else { return [] }
        let playlists = AlohaPluginModels.playlists(
            try await call("library@1", "getUserPlaylists"), provider: provider)
        guard let liked = playlists.first(where: {
            $0.data[AlohaPluginModels.likedKey]?.bool == true
        }) else { return [] }
        return try await playlistSongs(liked)
    }

    /// `similarSongs(id:limit:)` (ScriptPlatform+Capabilities
    /// .swift:294-297): the seed song as the plugin sees it.
    func similarSongs(_ song: AlohaPluginSong, limit: Int) async throws -> [AlohaPluginSong] {
        AlohaPluginModels.songs(
            try await call("catalog@1", "getSimilarSongs",
                           AlohaPluginModels.json(song), .number(Double(limit))),
            provider: provider)
    }

    func searchSongs(keyword: String, offset: Int = 0, limit: Int = 30) async throws -> [AlohaPluginSong] {
        AlohaPluginModels.songs(
            try await call("search@1", "searchSongs", .string(keyword), .number(Double(limit)), .number(Double(offset))),
            provider: provider)
    }

    /// YouTube search for both styles （默认/沉浸， Jack
    /// 2026-12-24: videos that exist on YouTube could not
    /// be found): the plugin's plain searchSongs merges
    /// Music-catalog items first and WEB videos after,
    /// capped at the host's limit, so a full Music page
    /// pushed every plain video out. Ask the plugin's
    /// video leg (`video:` prefix) in parallel and
    /// interleave, deduped, so plain videos always land
    /// in the first page of either style's search.
    func searchYouTubeSongs(keyword: String, limit: Int) async throws -> [AlohaPluginSong] {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        guard !text.isEmpty, !lower.hasPrefix("video:"),
              !lower.contains("youtube.com"), !lower.contains("youtu.be")
        else { return try await searchSongs(keyword: keyword, limit: limit) }
        async let plain = searchSongs(keyword: text, limit: limit)
        async let videos = try? searchSongs(keyword: "video: " + text, limit: limit)
        let music = try await plain
        let web = await videos ?? []
        var seen = Set<String>()
        var merged: [AlohaPluginSong] = []
        for index in 0..<max(music.count, web.count) {
            for list in [music, web] where index < list.count {
                let song = list[index]
                if seen.insert(song.id).inserted { merged.append(song) }
            }
            if merged.count >= limit { break }
        }
        return Array(merged.prefix(limit))
    }

    /// `search(_:kind:limit:offset:)` other kinds
    /// (ScriptPlatform+Capabilities.swift:81-111).
    func searchArtists(keyword: String, offset: Int = 0, limit: Int = 10) async throws -> [AlohaPluginArtist] {
        AlohaPluginModels.artists(
            try await call("search@1", "searchArtists", .string(keyword), .number(Double(limit)), .number(Double(offset))),
            provider: provider)
    }

    func searchAlbums(keyword: String, offset: Int = 0, limit: Int = 10) async throws -> [AlohaPluginAlbum] {
        AlohaPluginModels.albums(
            try await call("search@1", "searchAlbums", .string(keyword), .number(Double(limit)), .number(Double(offset))),
            provider: provider)
    }

    func searchPlaylists(keyword: String, offset: Int = 0, limit: Int = 10) async throws -> [AlohaPluginPlaylist] {
        AlohaPluginModels.playlists(
            try await call("search@1", "searchPlaylists", .string(keyword), .number(Double(limit)), .number(Double(offset))),
            provider: provider)
    }

    /// `searchKeywords(for:limit:)` (:113-117): hot words for an
    /// empty keyword, suggestions otherwise.
    func searchSuggestions(keyword: String, limit: Int = 8) async throws -> [String] {
        guard has("search@1", "suggestions") else { return [] }
        let value = try await call("search@1", "suggestions", .string(keyword), .number(Double(limit)))
        return AlohaPluginModels.items(value).compactMap(\.string)
    }
}

// MARK: - Playback wiring

/// Songs the pages have shown, by provider + id, so the stream
/// provider can hand the plugin its own song JSON (with data)
/// when the queue reaches it. In-memory only.
final class AlohaPluginSongRegistry: @unchecked Sendable {
    static let shared = AlohaPluginSongRegistry()
    private let lock = NSLock()
    private var songs: [String: AlohaPluginSong] = [:]
    private var order: [String] = []

    func remember(_ songs: [AlohaPluginSong]) {
        lock.lock(); defer { lock.unlock() }
        for song in songs {
            let key = song.provider + "\u{1}" + song.id
            if self.songs[key] == nil { order.append(key) }
            self.songs[key] = song
        }
        // batchMZ (Jack 2026-12-30 03:49 HST: 运行一会
        // 闪退): this registry only ever grew -- every
        // song every shelf/search/detail showed stayed
        // for the process life. Cap it FIFO; the queue
        // only needs recently shown songs, and a miss
        // falls back to the channel resolver.
        while order.count > 3000 {
            self.songs.removeValue(forKey: order.removeFirst())
        }
    }

    func song(provider: String, id: String) -> AlohaPluginSong? {
        lock.lock(); defer { lock.unlock() }
        return songs[provider + "\u{1}" + id]
    }
}

extension AlohaPluginSong {
    /// The Aloha queue track: `.ext` source resolved by the
    /// plugin provider; qq/netease ids ride along so the
    /// existing channels can answer too.
    var playlistTrack: PlaylistTrack {
        // A YouTube song is a YouTube track, full stop: as
        // `.ext` it went through the channel resolver --
        // probe, companion title matching, the lot -- and
        // Jack read that as matching-platform playback, not
        // direct YouTube (2026-12-20). `.youtube` with the
        // bare videoId takes the direct branch first; title
        // matching stays as the fallback when direct fails
        // (Jack 2026-12-20: 匹配不能去除).
        if provider == "youtube" {
            return PlaylistTrack(
                videoId: id, title: title,
                artist: artists.isEmpty ? nil : artists,
                durationSeconds: duration > 0 ? duration : nil,
                coverURLString: coverURL?.absoluteString,
                source: .youtube,
                album: album.isEmpty ? nil : album)
        }
        var catalogIDs: [MusicPlatform: String] = [.ext: provider + "\u{1}" + id]
        if provider == "qq" || provider == "aloha-qq" { catalogIDs[.qq] = id }
        if provider == "netease" || provider == "aloha-netease" { catalogIDs[.netease] = id }
        if provider == "kuwo" || provider == "aloha-kuwo" { catalogIDs[.kuwo] = id }
        if provider == "migu" || provider == "aloha-migu" { catalogIDs[.migu] = id }
        return PlaylistTrack(
            videoId: "plugin:\(provider):\(id)", title: title,
            artist: artists.isEmpty ? nil : artists,
            durationSeconds: duration > 0 ? duration : nil,
            coverURLString: coverURL?.absoluteString,
            source: .ext, catalogIDs: catalogIDs,
            album: album.isEmpty ? nil : album)
    }
}

/// One enabled platform plugin as a stream provider
/// (Coda `ScriptAudioSource` platform mode,
/// ScriptAudioSource.swift:35-55; ExtStreamProvider's shape).
struct AlohaPluginStreamProvider: MusicStreamProvider {
    let platform: AlohaScriptPlatform
    var id: String { "plugin:\(platform.provider)" }
    var platforms: Set<MusicPlatform> { [.ext] }

    func resolve(_ songID: String, platform _: MusicPlatform,
                 quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream {
        let parts = songID.split(separator: "\u{1}", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == platform.provider else {
            throw SourceError.noResource
        }
        // The registry is in-memory only: a persisted .ext
        // track (liked / local playlist / restored queue)
        // after a relaunch has no registered song, and
        // throwing noResource here meant the plugin was
        // never asked -- a whole saved public playlist
        // unplayable (Jack 2026-12-20). The id in the
        // catalog ID is the plugin's own song id, so
        // synthesize the record the plugin needs (the
        // YouTube plugin reads data.videoId / id).
        let song = AlohaPluginSongRegistry.shared.song(provider: parts[0], id: parts[1])
            ?? AlohaPluginSong(
                id: parts[1], title: "", artists: "", album: "",
                coverURL: nil, duration: 0, fee: 0,
                data: parts[0] == "youtube"
                    ? ["videoId": .string(parts[1])] : [:],
                provider: parts[0])
        return try await stream(song, quality: quality)
    }

    /// Cross-platform fallback (Coda `ScriptAudioSource`
    /// platform mode, ScriptAudioSource.swift:35-55 +
    /// AudioSourceResolver.platformCandidates): a song from
    /// another source is matched on this platform with
    /// `search@1.searchSongs`, then played with
    /// `playback.audio@1.getAudioSource`. This is what makes
    /// an enabled Coda platform a global 音源, not only a
    /// 推荐/探索/音乐库 page (Jack 2026-12-13).
    func resolve(_ songID: String, platform route: MusicPlatform, track: PlaylistTrack?,
                 quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream {
        if route == .ext {
            return try await resolve(songID, platform: route, quality: quality, key: key)
        }
        guard let track, await platform.has("search@1", "searchSongs") else {
            throw SourceError.noResource
        }
        // Same-platform id handed over directly (qq plugin,
        // qq song): no search needed, build the song record.
        let bare = platform.provider.hasPrefix("aloha-")
            ? String(platform.provider.dropFirst(6)) : platform.provider
        if bare == route.rawValue {
            let song = AlohaPluginSong(id: songID, title: track.title,
                                       artists: track.artist ?? "", album: track.album ?? "",
                                       coverURL: nil, duration: track.durationSeconds ?? 0,
                                       fee: 0, data: [:], provider: platform.provider)
            if let stream = try? await stream(song, quality: quality) { return stream }
        }
        let songs = try await platform.searchSongs(
            keyword: Self.searchKeyword(track: track), limit: 10)
        guard let match = Self.bestMatch(songs, track: track) else {
            throw SourceError.noResource
        }
        AlohaPluginSongRegistry.shared.remember([match])
        return try await stream(match, quality: quality)
    }

    /// Coda `RecordingMatcher.normalized`
    /// (RecordingMatcher.swift:79-84): case, width,
    /// accents, Traditional/Simplified script and
    /// punctuation do not distinguish two titles or
    /// names. Aloha's old lowercase-alphanumerics form
    /// kept 愛琴海/周杰倫 and QQ's 爱琴海/周杰伦 apart,
    /// so every cross-platform collect match on a
    /// Traditional-metadata track read 未找到这首歌
    /// (Jack 2026-12-30).
    static func normalized(_ text: String) -> String {
        simplified(text).folding(
            options: [.caseInsensitive, .diacriticInsensitive,
                      .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Variant and Japanese forms the
    /// Traditional-Simplified transform leaves alone:
    /// catalogs write the same song 一翦梅 and 一剪梅
    /// (费玉清), and with 翦 unconverted the QQ search
    /// keyword named a title QQ does not list and the
    /// hit it did list failed the base-title gate, so
    /// the collect sheet read 未找到这首歌 on QQ
    /// (Jack 2026-12-31). The shinjitai half is Coda
    /// `RecordingArtistName.shinjitai`
    /// (RecordingTitle.swift:149-160) verbatim, which
    /// Coda applies to artist keys and search keywords
    /// (`key`/`chineseScript`, :125-147); Aloha had
    /// left that table unported (batchNO gap).
    private static let variantCharacters: [Character: Character] = [
        "翦": "剪", "峯": "峰", "巖": "岩", "檯": "台", "牀": "床",
        "衞": "卫", "麪": "面", "麺": "面", "麽": "么", "凈": "净",
        "纔": "才", "覇": "霸", "遙": "遥", "巔": "巅", "嶺": "岭",
        "譲": "让", "沢": "泽", "浜": "滨", "広": "广", "歩": "步", "竜": "龙", "桜": "樱",
        "恵": "惠", "斎": "斋", "斉": "齐", "辺": "边", "邉": "边", "渕": "渊", "栄": "荣",
        "亜": "亚", "円": "圆", "駅": "驿", "嶋": "岛", "嶌": "岛", "徳": "德", "瀬": "濑",
        "滝": "泷", "鉄": "铁", "塚": "冢", "剣": "剑", "薫": "薰", "黒": "黑", "涼": "凉",
        "霊": "灵", "聡": "聪", "伝": "传", "継": "继", "続": "续", "対": "对", "単": "单",
        "戦": "战", "鶴": "鹤", "亀": "龟", "髙": "高", "﨑": "崎", "実": "实", "穂": "穗",
        "県": "县", "険": "险", "検": "检", "験": "验", "楽": "乐", "気": "气", "帰": "归",
        "団": "团", "様": "样", "経": "经", "総": "总", "読": "读", "顕": "显", "芸": "艺",
    ]

    static func simplified(_ text: String) -> String {
        let converted = text.applyingTransform(
            StringTransform("Traditional-Simplified"),
            reverse: false) ?? text
        return String(converted.map { variantCharacters[$0] ?? $0 })
    }

    /// Search keyword for a foreign catalog: Coda
    /// `RecordingTitle.searchKeyword`
    /// (RecordingTitle.swift:105-114) -- title without
    /// brackets or dash suffix, because catalogs that
    /// match keywords literally find nothing for
    /// "错过缘分也错过了你 (错过了缘分错过你) 宸枫" --
    /// plus Simplified script for both halves: the
    /// collect sheet searched the Traditional original
    /// (愛琴海 周杰倫) on Simplified catalogs and every
    /// other platform read 匹配不到这首歌 even after
    /// the matcher learned Traditional/Simplified
    /// (Jack 2026-12-31). A YouTube "Artist - Topic"
    /// credit names the channel, not the artist
    /// (AlohaMotionCover.swift:387-390).
    /// The base title alone, Simplified: the keyword the
    /// search page proves a catalog answers (Jack
    /// 2026-12-31: QQ 搜索「一剪梅」第一首就是费玉清，
    /// while the collect sheet read 未找到这首歌).
    static func searchKeywordTitle(track: PlaylistTrack) -> String {
        var title = track.title.replacingOccurrences(
            of: #"[(（\[【〔][^)）\]】〕]*[)）\]】〕]"#, with: " ",
            options: .regularExpression)
        if let dash = title.range(
            of: #"\s+[-–—－]\s+"#, options: .regularExpression) {
            title = String(title[..<dash.lowerBound])
        }
        title = simplified(title)
            .trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? simplified(track.title) : title
    }

    static func searchKeyword(track: PlaylistTrack) -> String {
        let title = searchKeywordTitle(track: track)
        var artist = track.displayArtist ?? ""
        artist = artist.replacingOccurrences(
            of: #"\s+-\s+Topic$"#, with: "",
            options: [.regularExpression, .caseInsensitive])
        artist = simplified(artist)
            .trimmingCharacters(in: .whitespaces)
        return [title, artist]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Coda `RecordingTitle` (RecordingTitle.swift:11-62):
    /// base title with brackets, dash suffixes and
    /// featured artists removed, canonical version tags
    /// (Live, 伴奏, Remix …), and annotation segments
    /// (translations, sources). Only recognised version
    /// tags take part in identity; every other bracket
    /// is an annotation (:7-10).
    private struct TitleParts {
        let base: String
        let versions: Set<String>
        let annotations: [String]
        /// Every name this title answers to (:118-120).
        var names: Set<String> {
            Set([base] + annotations).subtracting([""])
        }
    }

    private static func titleParts(_ raw: String) -> TitleParts {
        var outside = ""
        var segments: [String] = []
        var depth = 0
        var current = ""
        for character in raw {
            if "([（【〔".contains(character) {
                if depth == 0 { current = "" }
                else { current.append(character) }
                depth += 1
            } else if ")]）】〕".contains(character), depth > 0 {
                depth -= 1
                if depth == 0 { segments.append(current) }
                else { current.append(character) }
            } else if depth > 0 {
                current.append(character)
            } else {
                outside.append(character)
            }
        }
        if depth > 0 { outside += current }
        if let dash = outside.range(
            of: #"\s+[-–—－]\s+"#, options: .regularExpression) {
            segments.append(String(outside[dash.upperBound...]))
            outside = String(outside[..<dash.lowerBound])
        }
        if let feat = outside.range(
            of: #"\s+(feat\.?|ft\.?|featuring)\s+"#,
            options: [.regularExpression, .caseInsensitive]) {
            segments.append(String(outside[feat.lowerBound...]))
            outside = String(outside[..<feat.lowerBound])
        }
        var versions = Set<String>()
        var annotations: [String] = []
        for segment in segments {
            let tags = versionTags(in: segment)
            if tags.isEmpty {
                let key = normalized(segment)
                if !key.isEmpty { annotations.append(key) }
            } else {
                versions.formUnion(tags)
            }
        }
        return TitleParts(base: normalized(outside),
                          versions: versions,
                          annotations: annotations)
    }

    /// Coda `RecordingTitle.tagPatterns` / `versionTags`
    /// (RecordingTitle.swift:70-100), verbatim.
    private static let tagPatterns: [(tag: String, pattern: String)] = [
        ("live", #"\blive\b|现场|現場|演唱会|演唱會|音乐会|ライブ"#),
        ("inst", #"伴奏|\binst\b|\binst\.|instrumental|karaoke|off\s*vocal|オフボーカル|纯音乐版|純音樂版|消音"#),
        ("remix", #"remix|\brmx\b|\bmix\b"#),
        ("dj", #"\bdj\b|dj版|慢摇|慢搖"#),
        ("acoustic", #"acoustic|不插电|不插電|unplugged"#),
        ("piano", #"钢琴|鋼琴|piano"#),
        ("guitar", #"吉他|guitar"#),
        ("orchestra", #"交响|交響|orchestra|symphon"#),
        ("female", #"女声|女聲|女生版|female"#),
        ("male", #"男声|男聲|男生版|(?<!fe)\bmale\b"#),
        ("chorus", #"合唱版|对唱版|對唱版|duet"#),
        ("demo", #"\bdemo\b|小样|小樣"#),
        ("cover", #"\bcover\b|翻唱|翻自"#),
        ("speed", #"加速|降速|减速|慢速|倍速|sped\s*up|slowed|nightcore|\d(\.\d+)?\s*x\b"#),
        ("extended", #"extended|加长|加長"#),
        ("edit", #"radio\s*edit|\bedit\b|剪辑版|剪輯版"#),
        ("short", #"tv\s*size|tv版|short\s*ver|片段"#),
        ("lang:yue", #"粤语|粵語"#),
        ("lang:zh", #"国语|國語|普通话|普通話"#),
        ("lang:ja", #"日语版|日語版|日文版|japanese\s*ver"#),
        ("lang:en", #"英文版|英语版|英語版|english\s*ver"#),
        ("lang:ko", #"韩语版|韓語版|韩文版|korean\s*ver"#),
    ]

    private static func versionTags(in segment: String) -> Set<String> {
        let text = segment.lowercased()
        return Set(tagPatterns.compactMap { item in
            text.range(of: item.pattern,
                       options: .regularExpression) == nil
                ? nil : item.tag
        })
    }

    /// Coda `RecordingMatcher.credits` (:87-90) and
    /// `RecordingArtistName.spellings`
    /// (RecordingTitle.swift:133-143; its shinjitai
    /// table rides in `simplified` above): each
    /// credited artist, and the
    /// spellings it answers to ("Taylor Swift
    /// (泰勒·斯威夫特)" is also each half alone).
    private static func creditSpellings(_ text: String) -> [Set<String>] {
        let cleaned = text.replacingOccurrences(
            of: #"\s+-\s+Topic$"#, with: "",
            options: [.regularExpression, .caseInsensitive])
        let parts = cleaned.components(
            separatedBy: CharacterSet(charactersIn: "/、,，;；&＆"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return (parts.isEmpty ? [cleaned] : parts).map { name in
            var outside = "", inside = ""
            var depth = 0
            for character in name {
                if "(（[【".contains(character) {
                    depth += 1; inside.append(" ")
                } else if ")）]】".contains(character) {
                    depth = max(0, depth - 1)
                } else if depth > 0 {
                    inside.append(character)
                } else {
                    outside.append(character)
                }
            }
            return Set([name, outside, inside].map(normalized))
                .subtracting([""])
        }.filter { !$0.isEmpty }
    }

    /// Same-recording pick. Identity follows Coda
    /// `RecordingMatcher.titleMatch` (:129-139): equal
    /// base titles (or an annotation naming the other)
    /// and exactly the same version tags; an untagged
    /// title may name a Live target only with a
    /// near-identical length (:164-167). Aloha's old
    /// whole-title comparison scored a bare catalog
    /// title against a YouTube title carrying its
    /// annotation -- "错过缘分也错过了你" inside
    /// "错过缘分也错过了你 (错过了缘分错过你)" -- as
    /// mere containment, so artist or duration
    /// disagreement dropped it under the threshold and
    /// every other platform read 匹配不到这首歌
    /// (Jack 2026-12-31). Artist overlap and duration
    /// closeness still break ties; a weak match never
    /// plays or collects.
    static func bestMatch(_ songs: [AlohaPluginSong], track: PlaylistTrack) -> AlohaPluginSong? {
        let target = titleParts(track.title)
        guard !target.base.isEmpty else { return nil }
        let targetCredits = creditSpellings(track.artist ?? "")
        var best: (song: AlohaPluginSong, score: Int)?
        for song in songs {
            let found = titleParts(song.title)
            guard !found.base.isEmpty else { continue }
            let untaggedLive = found.versions.isEmpty
                && target.versions == ["live"]
            guard found.versions == target.versions
                    || untaggedLive else { continue }
            let foundCredits = creditSpellings(song.artists)
            let artistMatches = targetCredits.contains { wanted in
                foundCredits.contains { credited in
                    !credited.isDisjoint(with: wanted)
                        || credited.contains { spelling in
                            wanted.contains {
                                spelling.contains($0)
                                    || $0.contains(spelling)
                            }
                        }
                }
            }
            var score = 0
            if found.base == target.base {
                score += 4
                if normalized(song.title) == normalized(track.title) {
                    score += 1
                }
            } else if !found.names.isDisjoint(with: target.names) {
                score += 3
            } else if found.base.contains(target.base)
                        || target.base.contains(found.base) {
                score += 2
            } else if artistMatches,
                      Self.oneCharacterApart(found.base, target.base) {
                // A variant character the table above does
                // not know (一翦梅/一剪梅 before it did):
                // same length, one character apart, same
                // credited artist. Without the artist this
                // never passes, and a length gap over 20 s
                // still drops it under the threshold below.
                score += 3
            } else { continue }
            if artistMatches { score += 2 }
            if let want = track.durationSeconds, song.duration > 0 {
                let gap = abs(want - song.duration)
                if untaggedLive, gap > 2 { continue }
                if gap <= 3 { score += 1 }
                else if gap > 20 { score -= 2 }
            } else if untaggedLive {
                continue
            }
            if best == nil || score > best!.score {
                best = (song, score)
            }
        }
        return best.flatMap { $0.score >= 4 ? $0.song : nil }
    }

    /// Cross-platform same-recording search for the
    /// collect sheet / comments: title+artist first
    /// (Coda AudioSourceQuery.keyword, AudioSource.swift
    /// :141-143), then the base title alone -- the exact
    /// keyword the search page answers with (Jack
    /// 2026-12-31). Throws when a search itself fails so
    /// the caller never marks the platform unmatched on
    /// an error or a cancelled task (Coda target only
    /// marks unmatched when the search returned,
    /// NowPlayingAddToPlaylistColumn.swift:381-402);
    /// nil only when both searches returned and neither
    /// held the same recording.
    static func searchMatch(on platform: AlohaScriptPlatform,
                            track: PlaylistTrack,
                            limit: Int) async throws -> AlohaPluginSong? {
        let keyword = searchKeyword(track: track)
        let titleOnly = searchKeywordTitle(track: track)
        // Host catalog first for qq/netease/kuwo/migu: the
        // same Yingxia catalog search the search page
        // answers with at once (Jack 2026-12-31: 搜索都能
        // 直接搜索出来), 6 s timeout (MusicCatalogs.swift
        // QQMusicCatalog.timeout), while the plugin JS
        // searchSongs call carries the runtime's 20 s
        // callTimeout per keyword (AlohaPluginRuntime
        // .callTimeout) -- two keywords, 40 s of 正在匹配
        // 这首歌, and a thrown/timed-out plugin search
        // left the header matching forever. The plugin
        // still owns the collect write; only the match
        // lookup moves. Plugin search stays as fallback
        // when the host catalog throws or finds nothing.
        let channel = platform.provider.hasPrefix("aloha-")
            ? String(platform.provider.dropFirst(6)) : platform.provider
        if let musicPlatform = MusicPlatform(rawValue: channel),
           let catalog = AlohaChannelPlugin.hostCatalog(musicPlatform) {
            for query in [keyword, titleOnly] where !query.isEmpty {
                if query == titleOnly && titleOnly == keyword { continue }
                guard let found = try? await catalog.search(query, page: 1)
                else { continue }
                let songs = found.prefix(limit).compactMap { hit in
                    hit.songID(for: musicPlatform).map { id in
                        AlohaPluginSong(
                            id: id, title: hit.title,
                            artists: hit.displayArtist ?? "",
                            album: hit.album ?? "",
                            coverURL: hit.coverURL,
                            duration: hit.durationSeconds ?? 0,
                            fee: 0, data: [:],
                            provider: platform.provider)
                    }
                }
                if let best = bestMatch(songs, track: track) {
                    return best
                }
            }
        }
        let hits = try await platform.searchSongs(
            keyword: keyword, limit: limit)
        if let best = bestMatch(hits, track: track) { return best }
        guard titleOnly != keyword, !titleOnly.isEmpty else { return nil }
        let retry = try await platform.searchSongs(
            keyword: titleOnly, limit: limit)
        return bestMatch(retry, track: track)
    }

    /// Equal length (at least three characters, so a
    /// two-character title differing in half its name
    /// never qualifies) with exactly one character
    /// different.
    private static func oneCharacterApart(_ a: String,
                                          _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard x.count == y.count, x.count >= 3 else { return false }
        return zip(x, y).filter { $0 != $1 }.count == 1
    }

    private func stream(_ song: AlohaPluginSong,
                        quality: MusicAudioQuality) async throws -> ResolvedSourceStream {
        // Coda AudioQuality raw values (SettingsManager.swift:4-9).
        // Coda AudioQuality raw values verbatim
        // (SettingsManager.swift:4-13): 母带 asks
        // "jymaster", Hi-Res "hires", 全景声 "sky" —
        // collapsing them to "lossless" played 无损
        // under a 母带 badge (Jack 2026-12-21).
        let level = quality == .high ? "exhigh" : quality.rawValue
        let value = try await platform.call(
            "playback.audio@1", "getAudioSource", AlohaPluginModels.json(song), .string(level))
        // HLS rendition extra first, same order as the saved
        // public-playlist path (`AlohaYouTubePlugin.media`):
        // the YouTube plugin's primary url is the progressive
        // m4a for Coda, and Aloha plays the `hlsAudioUrl`
        // extra for instant start (plugin resolveMediaFresh).
        // Taking only the progressive url here left every
        // 推荐/探索歌单+专辑 song on the slow direct file --
        // and under the resolver's detailed prober, whose
        // mp4 sniff is codec-unknown and needs the decoder
        // inspector inside 3 s (MusicProber.probeStream) --
        // while saved public playlists played (Jack
        // 2026-12-14). A playlist address probes as unknown
        // completeness and plays.
        let address = value["hlsAudioUrl"]?.string ?? value["url"]?.string
        guard let address,
              let url = URL(string: address) ?? AlohaPluginURL.url(address) else {
            throw AlohaPluginError.host(
                "no-url", "插件未返回播放地址（\(platform.provider)）")
        }
        var headers: [String: String] = [:]
        if let raw = value["headers"]?.object {
            for (name, header) in raw { if let text = header.string { headers[name] = text } }
        }
        return ResolvedSourceStream(
            url: url, headers: headers,
            claimedQuality: value["quality"]?.string ?? level,
            upstream: await platform.descriptor.name)
    }
}

/// Source-only plugin (原始 v2 aloha-original) as a stream
/// provider for foreign songs: the track's own platform/id
/// go to `playback.audio@1.getAudioSource` as
/// `{id, data:{platform, songId}}` (Coda ScriptAudioSource
/// foreign mode). HYW key: the resolver's `key` (settings
/// HYW field) is written to plugin storage `hywKey` before
/// the call, which is where the plugin reads it.
struct AlohaForeignStreamProvider: MusicStreamProvider {
    let sourceID: String
    let runtime: AlohaPluginRuntime
    /// 播放渠道 toggles switched off (same set the
    /// added-address channels use); written to plugin
    /// storage `disabledChannels` before the call, the
    /// plugin skips those channels in its order.
    var disabledChannels: Set<String> = []
    /// Per-channel keys from 推荐音源 (settings
    /// `channelKeys`); written to plugin storage
    /// `channelKeys` before the call so every keyed
    /// channel, not only HYW, receives its key.
    var channelKeys: [String: String] = [:]
    /// "Use Even If Lossy" channel ids inside this plugin
    /// (settings `channel:<id>` marks, plus `*` when the whole
    /// plugin is marked in Play Order); written to plugin
    /// storage `lossyFirst` before the call so the plugin
    /// stops at a marked channel's lossy stream and keeps
    /// looking past an unmarked one (Yingxia
    /// MusicResolution.swift:511, inside the plugin).
    var lossyFirstChannels: Set<String> = []
    var id: String { "plugin:\(sourceID)" }
    var platforms: Set<MusicPlatform> { [.qq, .netease, .kuwo, .migu] }

    func resolve(_ songID: String, platform: MusicPlatform,
                 quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream {
        try? runtime.storage.set("hywKey", .string(key))
        let disabledJSON = (try? JSONSerialization.data(
            withJSONObject: disabledChannels.sorted()))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        try? runtime.storage.set("disabledChannels", .string(disabledJSON))
        let keysJSON = (try? JSONSerialization.data(
            withJSONObject: channelKeys))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        try? runtime.storage.set("channelKeys", .string(keysJSON))
        let lossyJSON = (try? JSONSerialization.data(
            withJSONObject: lossyFirstChannels.sorted()))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        try? runtime.storage.set("lossyFirst", .string(lossyJSON))
        // Coda AudioQuality raw values verbatim
        // (SettingsManager.swift:4-13): 母带 asks
        // "jymaster", Hi-Res "hires", 全景声 "sky" —
        // collapsing them to "lossless" played 无损
        // under a 母带 badge (Jack 2026-12-21).
        let level = quality == .high ? "exhigh" : quality.rawValue
        let item = AlohaJSONValue.object([
            "id": .string(songID),
            "data": .object(["platform": .string(platform.rawValue),
                              "songId": .string(songID)]),
        ])
        let value = try await runtime.invoke(
            source: sourceID, capability: "playback.audio@1",
            member: "getAudioSource", [item, .string(level)],
            timeout: runtime.streamTimeout(source: sourceID))
        guard let address = value["url"]?.string,
              let url = URL(string: address) ?? AlohaPluginURL.url(address) else {
            throw AlohaPluginError.host(
                "no-url", "插件未返回播放地址（\(sourceID)）")
        }
        var headers: [String: String] = [:]
        if let raw = value["headers"]?.object {
            for (name, header) in raw { if let text = header.string { headers[name] = text } }
        }
        return ResolvedSourceStream(
            url: url, headers: headers,
            claimedQuality: value["quality"]?.string ?? level,
            upstream: value["upstream"]?.string,
            lossyFirstAccepted: value["lossyFirst"]?.bool ?? false)
    }
}

// MARK: - YouTube via plugin (Jack 2026-12-12)
//
// YouTube is not built in: it works only when the youtube
// platform plugin (.codaplugin, source id "youtube") is
// installed and enabled. Playback/download/MV/Spotify matching
// and pasted YouTube playlists all go through the plugin's
// search@1 / playback.audio@1 / catalog@1; without it they
// fail honestly instead of using a built-in InnerTube client.
//
// Public playlists and direct playback do NOT require sign-in
// or the 账号管理 guest card (Jack 2026-12-14: installed the
// YouTube plugin, old public playlist still would not play).
// The plugin gained auth@1 in 1.1.0, which flipped it from
// no-auth default-on to Coda guest-off, so gating this on
// browsingPlatforms silently broke every saved public
// playlist for signed-out users. Coda itself only gates
// aggregate browsing on guest state (AggregateMode.swift:
// 98-100 browsingProviders); search needs no account
// (:107-108 searchProviders = every platform). Recommend/
// explore still use browsingPlatforms elsewhere. An explicit
// card tap off (disabledProviders / guestOffProviders) is
// still respected.
@MainActor
enum AlohaYouTubePlugin {
    static var platform: AlohaScriptPlatform? {
        let aggregate = AlohaAggregateMode.shared
        guard aggregate.isEnabled("youtube"),
              !aggregate.guestOffProviders.contains("youtube")
        else { return nil }
        return AlohaPluginManager.shared.enabledPlatforms
            .first { $0.provider == "youtube" }
    }
    static var isAvailable: Bool { platform != nil }

    static func searchTracks(query: String, limit: Int = 20) async throws -> [PlaylistTrack] {
        guard let platform else { throw SourceError.noChannels }
        let songs = try await platform.searchYouTubeSongs(keyword: query, limit: limit)
        AlohaPluginSongRegistry.shared.remember(songs)
        return songs.map { song in
            PlaylistTrack(videoId: song.id, title: song.title,
                          artist: song.artists.isEmpty ? nil : song.artists,
                          durationSeconds: song.duration > 0 ? song.duration : nil,
                          coverURLString: song.coverURL?.absoluteString, source: .youtube,
                          album: song.album.isEmpty ? nil : song.album)
        }
    }

    static func media(videoId: String, preferHighQuality: Bool = true) async throws -> ResolvedMedia {
        guard let platform else { throw SourceError.noChannels }
        let song = AlohaPluginSong(id: videoId, title: "", artists: "", album: "",
                                   coverURL: nil, duration: 0, fee: 0,
                                   data: ["videoId": .string(videoId)], provider: "youtube")
        // 7 s, the plugin 1.1.6 ladder's own cap: direct
        // first, but a hung direct resolve must hand over to
        // title matching in seconds, not the 20 s call default.
        let value = try await platform.call(
            "playback.audio@1", "getAudioSource", AlohaPluginModels.json(song),
            .string(preferHighQuality ? "exhigh" : "standard"), timeout: 7)
        guard let address = value["url"]?.string, let url = URL(string: address) else {
            // Not noResource: that line ("这个渠道没有这首歌
            // 的音频") masked a plugin answer with no
            // address in it (Jack 2026-12-20).
            throw AlohaPluginError.host(
                "no-url", "YouTube 插件未返回播放地址")
        }
        // The video slot: HLS master, or a direct muxed
        // file (video+audio) under videoUrl/muxedUrl — the
        // MV leg plays either; the progressive AAC alone
        // is audio-only and never counts as a video.
        let hlsMaster = value["hlsUrl"]?.string.flatMap(URL.init(string:))
            ?? value["videoUrl"]?.string.flatMap(URL.init(string:))
            ?? value["muxedUrl"]?.string.flatMap(URL.init(string:))
        let progressive = value["progressiveUrl"]?.string.flatMap(URL.init(string:))
        // HLS-first, as the built-in was (InnerTubeClient
        // resolveMediaAttempt: master -> default audio
        // rendition, progressive fallback; 1.0.67 instant
        // play). The plugin's primary url stays progressive
        // for Coda, whose player cannot take an HLS
        // rendition; Aloha plays the rendition extra --
        // a progressive direct file is slow to first
        // byte in AVPlayer, which is why public-playlist
        // songs stopped being instant after the split
        // (Jack 2026-12-14). Progressive stays for download.
        let hlsAudio = value["hlsAudioUrl"]?.string.flatMap(URL.init(string:))
        let isHLS = value["format"]?.string == "hls" || address.contains(".m3u8")
        return ResolvedMedia(
            audio: hlsAudio.map { AudioSource.hls($0) }
                ?? (isHLS ? .hls(url) : .progressive(url, itag: 140)),
            progressiveAudioURL: progressive,
            hlsMasterURL: hlsMaster,
            trueDurationSeconds: value["durationMs"]?.double.map { $0 / 1000 },
            diagnostic: value["directClient"]?.string)
    }

    static func fetchPlaylist(playlistId: String, sourceInput: String) async throws -> SavedPlaylist {
        guard let platform else { throw SourceError.noChannels }
        let playlist = AlohaPluginPlaylist(
            id: playlistId, title: playlistId, coverURL: nil, trackCount: 0,
            ownerID: nil, isOwned: nil, isSubscribed: nil,
            data: ["playlistId": .string(playlistId)], provider: "youtube")
        let value = try await platform.call(
            "catalog@1", "getPlaylistDetail", AlohaPluginModels.json(playlist))
        let songs = AlohaPluginModels.songs(value["songs"] ?? value, provider: "youtube")
        AlohaPluginSongRegistry.shared.remember(songs)
        guard !songs.isEmpty else { throw PlaylistError.noTracks }
        return SavedPlaylist(
            playlistId: playlistId,
            title: value["title"]?.string ?? playlistId,
            sourceInput: sourceInput,
            declaredTotalCount: songs.count,
            isComplete: true,
            tracks: songs.map { song in
                PlaylistTrack(videoId: song.id, title: song.title,
                              artist: song.artists.isEmpty ? nil : song.artists,
                              durationSeconds: song.duration > 0 ? song.duration : nil,
                              coverURLString: song.coverURL?.absoluteString, source: .youtube,
                              album: song.album.isEmpty ? nil : song.album)
            })
    }
}

// MARK: - Channel plugins qq/netease/kuwo/migu/apple/spotify/kugou/qishui
// (Jack 2026-12-12; spotify/kugou/qishui + lyrics/import 2026-12-14;
// host catalog restored 2026-12-14 15:44 HST)
//
// 映匣是怎样的，我们本身的音乐就是怎样 (Jack 2026-12-14): the
// host catalog is Yingxia's again — QQ/NetEase/Kuwo/Migu/Apple
// search, shelves, playlists, albums, artists, lyrics in
// AlohaCore (MusicCatalogs/MusicMiguKuwo/MusicCollectionCatalogs/
// NeteaseCollections/AppleMusicCatalog/SpotifyClient), gated on
// the added tvbox official source (or the 官方源 plugin card on).
// The 官方源 plugin itself only resolves playback (tvbox six
// channels). A real platform plugin installed+enabled+used for
// a channel still wins over the host catalog for that channel;
// without either, the channel fails with the clear no-source
// copy. Playback resolution never happens in the host.
@MainActor
enum AlohaChannelPlugin {
    /// Channel ids (MusicPlatform raw values). A channel is
    /// served by whichever installed plugin provides it: an
    /// "aloha-<channel>" source or the Coda platform plugin
    /// itself (qq/netease/… — Jack 2026-12-14: 官方源只有映匣，
    /// 平台内容由各自平台插件提供；只认 aloha- 时装了 QQ/网易
    /// 插件首页货架/搜索/歌词全空、官方源也无歌可解析).
    static let ids = ["qq", "netease", "migu", "kuwo", "apple", "spotify", "kugou", "qishui"]
    static func providerID(_ id: String) -> String {
        platform(id)?.provider ?? "aloha-" + id
    }
    /// A real platform plugin for the channel, if one is
    /// installed+enabled+used. The 官方源 plugin is NOT one:
    /// it only resolves playback, it serves no catalog
    /// (Jack 2026-12-14 15:44 HST; the officialsingle
    /// x.aloha.channel@1 internal-catalog fallback is gone).
    static func platform(_ id: String) -> AlohaScriptPlatform? {
        let browsing = AlohaPluginManager.shared.browsingPlatforms
        return browsing.first(where: { $0.provider == "aloha-" + id })
            ?? browsing.first(where: { $0.provider == id })
    }
    /// Channels the host Yingxia catalog serves (search /
    /// shelves / collections / artists / lyrics / import).
    static let hostChannels = ["qq", "netease", "kuwo", "migu", "apple", "spotify", "kugou", "qishui"]
    /// Host catalog gate: 单加 tvbox 地址就有内容 — the added
    /// official source, or the 官方源 plugin card switched on
    /// (`CloudMusicSubscription.hasOfficialSource`).
    static var hostEnabled: Bool {
        CloudMusicSubscription.shared?.hasOfficialSource ?? false
    }
    static func hostAvailable(_ id: String) -> Bool {
        hostEnabled && hostChannels.contains(id)
    }
    /// Host catalog as a channel's fallback / union half:
    /// the official-source gate above, OR a platform plugin
    /// for that very channel is installed+enabled+used.
    /// The plugin being there means the listener already
    /// added that channel's source, so the host catalog
    /// answering for it breaks no 无源无内容 rule — while
    /// the gate alone blocked the fallback exactly when it
    /// was needed (Jack 2026-12-17 真机： classic global
    /// search 1/4 responded, Kuwo/Migu/NetEase 没有响应 —
    /// their plugins failed, no tvbox address added / 映匣
    /// card off, so `guard hostAvailable` rethrew the
    /// plugin error and the live host catalogs never ran).
    /// Nothing installed and no address: still not asked.
    static func hostFallbackAvailable(_ id: String) -> Bool {
        hostChannels.contains(id) && (hostEnabled || platform(id) != nil)
    }
    static func isAvailable(_ id: String) -> Bool {
        platform(id) != nil || hostAvailable(id)
    }
    static func isAvailable(_ platform: MusicPlatform) -> Bool { isAvailable(platform.rawValue) }
    static var anyAvailable: Bool { ids.contains { isAvailable($0) } }

    private static func track(_ song: AlohaPluginSong, id: String) -> PlaylistTrack {
        let platform = MusicPlatform(rawValue: id)
        var albumIDs: [MusicPlatform: String]?
        if let platform, let albumID = song.data["albumMid"]?.string ?? song.data["albumId"]?.string,
           !albumID.isEmpty {
            albumIDs = [platform: albumID]
        }
        return PlaylistTrack(
            videoId: song.id, title: song.title,
            artist: song.artists.isEmpty ? nil : song.artists,
            durationSeconds: song.duration > 0 ? song.duration : nil,
            coverURLString: song.coverURL?.absoluteString,
            source: PlaylistSource(rawValue: id),
            catalogIDs: platform.map { [$0: song.id] },
            album: song.album.isEmpty ? nil : song.album,
            albumIDs: albumIDs)
    }

    static func searchTracks(_ platform: MusicPlatform, query: String,
                             limit: Int = 30) async throws -> [PlaylistTrack] {
        if let plugin = self.platform(platform.rawValue) {
            do {
                let songs = try await plugin.searchSongs(keyword: query, limit: limit)
                if !songs.isEmpty {
                    AlohaPluginSongRegistry.shared.remember(songs)
                    return songs.map { track($0, id: platform.rawValue) }
                }
            } catch {
                if Task.isCancelled { throw error }
                // A platform plugin that does not answer (not
                // signed in, its endpoint down) must not take
                // the whole channel with it: the host Yingxia
                // catalog answers instead, behind the same
                // official-source gate (Jack 2026-12-17:
                // global search showed Kuwo/Migu/NetEase as
                // no-response while QQ answered; Yingxia's
                // catalogs themselves are unchanged upstream
                // since 016a5780 — MusicCatalog.swift /
                // MusicMiguKuwo.swift / MusicSearchModel.swift
                // identical at 725ba9a7 — and all three host
                // endpoints answer live).
                guard hostFallbackAvailable(platform.rawValue) else { throw error }
            }
        }
        return try await hostSearchTracks(platform, query: query, limit: limit)
    }

    /// Host Yingxia catalog search (Yingxia MusicCatalog.swift /
    /// MusicMiguKuwo.swift): pages of 20 until the limit.
    /// Internal for the 探索「综合」union (Jack 2026-12-17):
    /// there the host catalog answers beside the platform
    /// plugin, not only when the plugin is absent/fails as
    /// `searchTracks` above does for the classic page.
    static func hostSearchTracks(_ platform: MusicPlatform, query: String,
                                         limit: Int) async throws -> [PlaylistTrack] {
        guard hostFallbackAvailable(platform.rawValue),
              let catalog = hostCatalog(platform) else { throw SourceError.noChannels }
        var tracks = try await catalog.search(query, page: 1)
        var page = 2
        while tracks.count < limit, page <= 3 {
            let more = (try? await catalog.search(query, page: page)) ?? []
            if more.isEmpty { break }
            tracks += more
            page += 1
        }
        return Array(tracks.prefix(limit))
    }

    /// The host catalog for a channel, nil for channels the
    /// host does not search (apple/spotify/kugou/qishui are
    /// metadata/import only).
    nonisolated static func hostCatalog(_ platform: MusicPlatform) -> (any MusicCatalogSource)? {
        switch platform {
        case .qq: QQMusicCatalog()
        case .netease: NeteaseMusicCatalog()
        case .migu: MiguMusicCatalog()
        case .kuwo: KuwoMusicCatalog()
        case .ext, .server, .local: nil
        }
    }

    /// Host collection source (QQ/NetEase albums+playlists+
    /// shelves, Yingxia MusicCollectionCatalogs.swift /
    /// MusicNeteaseCollections.swift).
    nonisolated static func hostCollectionSource(_ platform: MusicPlatform) -> (any MusicCollectionSource & MusicBrowseSource)? {
        switch platform {
        case .qq: QQMusicCatalog()
        case .netease: NeteaseMusicCatalog()
        case .migu, .kuwo, .ext, .server, .local: nil
        }
    }

    /// Host-only collection search (QQ/NetEase albums +
    /// playlists), behind the same official-source gate as
    /// `searchCollections`' host branch below — the 探索
    /// 「综合」union asks it beside the platform plugin
    /// (Jack 2026-12-17), where `searchCollections` itself
    /// would ask the plugin a second time.
    static func hostSearchCollections(_ id: String, query: String,
                                      kind: MusicCollection.Kind) async throws -> [MusicCollection] {
        guard hostFallbackAvailable(id),
              let musicPlatform = MusicPlatform(rawValue: id),
              let source = hostCollectionSource(musicPlatform) else {
            throw SourceError.noChannels
        }
        return try await source.searchCollections(query, kind: kind, page: 1)
    }

    /// Host-only artist search (NetEase / Apple), the host
    /// branch of `searchArtists` below, for the same union.
    static func hostSearchArtists(_ id: String, query: String) async throws -> [MusicArtist] {
        guard hostFallbackAvailable(id) else { throw SourceError.noChannels }
        if id == "netease" {
            return try await NeteaseMusicCatalog().searchArtists(query, page: 1)
        }
        if id == "apple" {
            return try await hostApple.searchArtists(query)
        }
        return []
    }

    /// Host-only Apple metadata (songs / albums), the host
    /// branch of `appleSongs` / `appleAlbums` below.
    static func hostAppleSongs(query: String) async throws -> [AppleMusicMetadata] {
        guard hostFallbackAvailable("apple") else { throw SourceError.noChannels }
        return try await hostApple.searchSongs(query)
    }

    static func hostAppleAlbums(query: String) async throws -> [AppleMusicMetadata] {
        guard hostFallbackAvailable("apple") else { throw SourceError.noChannels }
        return try await hostApple.searchAlbums(query)
    }

    /// search@1.searchPlaylists as collections (qq/netease
    /// playlists; apple albums — its searchPlaylists returns
    /// albums). Kuwo/migu return none.
    static func searchCollections(_ id: String, query: String,
                                  kind: MusicCollection.Kind) async throws -> [MusicCollection] {
        guard let musicPlatform = MusicPlatform(rawValue: id) else {
            throw SourceError.noChannels
        }
        if let plugin = platform(id) {
            do {
                // Albums ask searchAlbums, playlists
                // searchPlaylists (Coda
                // ScriptPlatform+Capabilities.swift:93-106);
                // asking searchPlaylists for albums returned
                // playlists dressed as albums.
                let member = kind == .album ? "searchAlbums" : "searchPlaylists"
                let value = try await plugin.call("search@1", member,
                                                  .string(query), .number(30), .number(0))
                let found = AlohaPluginModels.playlists(value, provider: providerID(id)).map {
                    MusicCollection(kind: kind, platform: musicPlatform, collectionID: $0.id,
                                    title: $0.title,
                                    subtitle: $0.data[AlohaPluginModels.creatorNameKey]?.string,
                                    artworkURLString: $0.coverURL?.absoluteString,
                                    trackCount: $0.trackCount > 0 ? $0.trackCount : nil)
                }
                if !found.isEmpty { return found }
            } catch {
                if Task.isCancelled { throw error }
                // Same no-response fallback as searchTracks:
                // the host Yingxia catalog answers instead,
                // gate or this channel's own plugin alike.
                guard hostFallbackAvailable(id) else { throw error }
            }
        }
        // Host catalog: QQ/NetEase collection search;
        // Apple albums as collections (metadata only).
        guard hostFallbackAvailable(id) else { throw SourceError.noChannels }
        if id == "apple" {
            guard kind == .album else { return [] }
            return try await hostApple.searchAlbums(query).map {
                MusicCollection(kind: .album, platform: musicPlatform,
                                collectionID: $0.collectionID ?? "",
                                title: $0.title, subtitle: $0.artist,
                                artworkURLString: $0.artworkURLString,
                                trackCount: $0.trackCount)
            }
        }
        guard let source = hostCollectionSource(musicPlatform) else { return [] }
        return try await source.searchCollections(query, kind: kind, page: 1)
    }

    /// catalog@1.getPlaylistDetail tracks for a channel playlist
    /// (apple: an album's tracks).
    static func playlistTracks(_ id: String, playlistId: String) async throws
        -> (title: String?, tracks: [PlaylistTrack]) {
        guard let plugin = platform(id) else {
            // Host catalog: QQ/NetEase collection tracks,
            // Kuwo/Migu playlist reads, Apple album tracks.
            guard hostAvailable(id) else { throw SourceError.noChannels }
            switch id {
            case "qq", "netease":
                guard let platform = MusicPlatform(rawValue: id),
                      let source = hostCollectionSource(platform) else {
                    throw SourceError.noChannels
                }
                let collection = MusicCollection(
                    kind: .playlist, platform: platform,
                    collectionID: playlistId, title: playlistId)
                return (nil, try await source.tracks(of: collection))
            case "kuwo":
                let found = try await KuwoMusicCatalog()
                    .playlist(id: playlistId, limit: MusicCollections.trackLimit)
                return (found.name, found.tracks)
            case "migu":
                let found = try await MiguMusicCatalog()
                    .playlist(id: playlistId, limit: MusicCollections.trackLimit)
                return (found.name, found.tracks)
            case "apple":
                let tracks = try await appleAlbumTracks(collectionID: playlistId)
                return (nil, tracks.map {
                    PlaylistTrack(videoId: $0.trackID ?? "", title: $0.title,
                                  artist: $0.artist,
                                  durationSeconds: $0.durationSeconds,
                                  coverURLString: $0.artworkURLString,
                                  album: $0.album)
                })
            default:
                throw SourceError.noChannels
            }
        }
        // Host QQ charts carry Yingxia's `toplist:` prefix
        // (MusicCollectionCatalogs.swift chartPrefix); the
        // plugin reads a chart by numeric id + type chart
        // (Coda ScriptPlatform+Capabilities.swift:208,234).
        let isChart = id == "qq" && playlistId.hasPrefix("toplist:")
        let pluginID = isChart ? String(playlistId.dropFirst("toplist:".count)) : playlistId
        var data: AlohaPluginData = ["playlistId": .string(pluginID)]
        if isChart { data[AlohaPluginModels.kindKey] = .string("chart") }
        let playlist = AlohaPluginPlaylist(
            id: pluginID, title: playlistId, coverURL: nil, trackCount: 0,
            ownerID: nil, isOwned: nil, isSubscribed: nil,
            data: data, provider: providerID(id))
        let value = try await plugin.call("catalog@1", "getPlaylistDetail",
                                          AlohaPluginModels.json(playlist))
        let songs = AlohaPluginModels.songs(value["songs"] ?? value, provider: providerID(id))
        AlohaPluginSongRegistry.shared.remember(songs)
        return (value["title"]?.string, songs.map { track($0, id: id) })
    }

    /// catalog@1.getPlaylistDetail for a pasted playlist link
    /// (Jack 2026-12-14): every platform — qq/netease/kuwo/migu/
    /// apple/spotify/kugou/qishui — is read by its aloha- plugin
    /// source, never by a host reader. The host only classified
    /// the link (service + id, or a short link's URL, which the
    /// plugin resolves itself); both ride in the playlist's
    /// data. QQ/NetEase/Kuwo/Migu songs keep their catalog track
    /// (they play as they are); the other platforms' songs are
    /// name-only and get matched, as before. No plugin: the
    /// clear existing copy, no host fallback.
    static func importPlaylist(_ link: MusicPlaylistLink) async throws -> MusicImportedPlaylist {
        guard let id = link.service.channelID else {
            throw MusicPlaylistImportError.unrecognized
        }
        guard let plugin = platform(id) else {
            // YouTube reads Yingxia's way with no gate (Jack
            // 2026-12-17): the host reader needs no account and
            // no source; matching is what needs sources.
            if link.service == .youtube {
                return try await MusicPlaylistReader().readHost(link)
            }
            // Host Yingxia readers (MusicPlaylistReaders.swift)
            // behind the official-source gate.
            guard hostAvailable(id) else {
                throw MusicPlaylistImportError.failed(
                    "\(link.service.name) playlists are read by the \(link.service.name) plugin.")
            }
            return try await MusicPlaylistReader().readHost(link)
        }
        var data: AlohaPluginData = [
            "playlistId": .string(link.id),
            "url": .string(link.url.absoluteString),
        ]
        if let storefront = link.storefront { data["storefront"] = .string(storefront) }
        let playlist = AlohaPluginPlaylist(
            id: link.id.isEmpty ? link.url.absoluteString : link.id,
            title: link.id, coverURL: nil, trackCount: 0,
            ownerID: nil, isOwned: nil, isSubscribed: nil,
            data: data, provider: providerID(id))
        let value = try await plugin.call("catalog@1", "getPlaylistDetail",
                                          AlohaPluginModels.json(playlist))
        let songs = AlohaPluginModels.songs(value["songs"] ?? value, provider: providerID(id))
        AlohaPluginSongRegistry.shared.remember(songs)
        let imported: [MusicImportSong] = songs.map { song in
            if link.service.catalog != nil {
                return MusicImportSong(track(song, id: id))
            }
            return MusicImportSong(
                title: song.title,
                artists: song.artists.components(separatedBy: " / ").filter { !$0.isEmpty },
                album: song.album.isEmpty ? nil : song.album,
                duration: song.duration > 0 ? song.duration : nil)
        }
        let total = value["trackCount"]?.int ?? value["total"]?.int ?? value["count"]?.int
        return MusicImportedPlaylist(
            service: link.service,
            name: value["title"]?.string ?? value["name"]?.string ?? "",
            cover: (value["coverUrl"]?.string ?? value["cover"]?.string).flatMap(URL.init(string:)),
            owner: value["owner"]?.string ?? value["creatorName"]?.string
                ?? value["ownerName"]?.string,
            songs: imported,
            total: total ?? imported.count)
    }

    /// A saved Spotify list read through the aloha-spotify
    /// plugin's catalog@1.getPlaylistDetail (Jack 2026-12-14;
    /// import and refresh alike — no host Spotify reader).
    /// Tracks keep the Spotify id as `videoId` and play by
    /// YouTube matching, as the host reader's did. No plugin:
    /// `SourceError.noChannels` (the caller shows the existing
    /// no-source copy).
    static func fetchSpotifyPlaylist(playlistId: String, sourceInput: String) async throws
        -> SavedPlaylist
    {
        guard let plugin = platform("spotify") else {
            // Host Spotify reader (SpotifyClient.swift, embed
            // page, no login) behind the gate.
            guard hostAvailable("spotify") else { throw SourceError.noChannels }
            return try await SpotifyClient().fetchPlaylist(
                playlistId: playlistId, sourceInput: sourceInput)
        }
        let playlist = AlohaPluginPlaylist(
            id: playlistId, title: playlistId, coverURL: nil, trackCount: 0,
            ownerID: nil, isOwned: nil, isSubscribed: nil,
            data: ["playlistId": .string(playlistId)], provider: providerID("spotify"))
        let value = try await plugin.call("catalog@1", "getPlaylistDetail",
                                          AlohaPluginModels.json(playlist))
        let songs = AlohaPluginModels.songs(value["songs"] ?? value,
                                            provider: providerID("spotify"))
        AlohaPluginSongRegistry.shared.remember(songs)
        guard !songs.isEmpty else { throw PlaylistError.noTracks }
        let total = value["trackCount"]?.int ?? value["total"]?.int ?? value["count"]?.int
        return SavedPlaylist(
            playlistId: playlistId,
            title: value["title"]?.string ?? value["name"]?.string ?? playlistId,
            sourceInput: sourceInput,
            declaredTotalCount: total ?? songs.count,
            isComplete: total.map { $0 <= songs.count } ?? true,
            tracks: songs.map { song in
                PlaylistTrack(
                    videoId: song.id, title: song.title,
                    artist: song.artists.isEmpty ? nil : song.artists,
                    durationSeconds: song.duration > 0 ? song.duration : nil,
                    coverURLString: song.coverURL?.absoluteString,
                    source: .spotify,
                    album: song.album.isEmpty ? nil : song.album)
            },
            source: .spotify)
    }

    /// lyrics@1.getLyrics for one platform song id (Jack
    /// 2026-12-14): QQ / NetEase / Kuwo lyrics come only from
    /// their aloha- plugin source — the host has no lyric
    /// endpoint. A song the plugin itself listed is handed back
    /// with its own data; a bare id (a catalog id the track
    /// carries, a picker candidate) goes as a minimal song.
    /// Throws `SourceError.noResource` when no plugin serves
    /// the platform or it has no lyric for the song.
    static func lyrics(_ platform: MusicPlatform, songID: String) async throws -> Lyrics {
        // No real platform plugin: host Yingxia lyric
        // endpoints (OnlineLyrics) behind the gate.
        if self.platform(platform.rawValue) == nil,
           hostAvailable(platform.rawValue) {
            return try await OnlineLyrics.fetch(
                platform: platform, songID: songID, session: .shared)
        }
        let provider = providerID(platform.rawValue)
        let manager = AlohaPluginManager.shared
        guard manager.canFetchLyrics(provider: provider) else {
            throw SourceError.noResource
        }
        let song = AlohaPluginSongRegistry.shared.song(provider: provider, id: songID)
            ?? AlohaPluginSong(
                id: songID, title: "", artists: "", album: "", coverURL: nil,
                duration: 0, fee: 0,
                data: [AlohaPluginData.handleKey: .string(songID)], provider: provider)
        let fetched = try await manager.lyrics(provider: provider, song: song)
        guard let plugin = fetched else {
            throw SourceError.noResource
        }
        var lines: [LyricLine] = []
        var synced = true
        if let yrc = plugin.yrc, let parsed = LyricParser.parseYRC(yrc) {
            lines = parsed
        } else if let lrc = plugin.lrc {
            let parsed = LyricParser.parseLRCWithSync(lrc)
            lines = parsed.lines
            synced = parsed.synced
        }
        guard !lines.isEmpty else { throw SourceError.noResource }
        if let translation = plugin.translation, !translation.isEmpty {
            lines = LyricParser.addingTranslation(lines, translation: translation)
        }
        let name = AlohaPluginSourceDirectory.names[provider] ?? provider
        return Lyrics(lines: lines, sourceLabel: name, synced: synced)
    }

    // Apple metadata shapes for the search page / album page.
    static func appleSongs(query: String) async throws -> [AppleMusicMetadata] {
        guard let plugin = platform("apple") else {
            guard hostAvailable("apple") else { throw SourceError.noChannels }
            return try await hostApple.searchSongs(query)
        }
        // Plugin no-response/empty falls back to the host
        // Apple catalog, same rule as searchTracks (the
        // apple plugin being installed is the source added).
        let found: [AppleMusicMetadata]
        do {
            found = try await plugin.searchSongs(keyword: query, limit: 25).map {
            AppleMusicMetadata(kind: .song, trackID: $0.id,
                               collectionID: $0.data["collectionId"]?.string,
                               title: $0.title,
                               artist: $0.artists.isEmpty ? nil : $0.artists,
                               album: $0.album.isEmpty ? nil : $0.album,
                               artworkURLString: $0.coverURL?.absoluteString,
                               durationSeconds: $0.duration > 0 ? $0.duration : nil)
            }
        } catch {
            if Task.isCancelled { throw error }
            return try await hostAppleSongs(query: query)
        }
        return found.isEmpty ? try await hostAppleSongs(query: query) : found
    }

    static func appleAlbums(query: String) async throws -> [AppleMusicMetadata] {
        guard let plugin = platform("apple") else {
            guard hostAvailable("apple") else { throw SourceError.noChannels }
            return try await hostApple.searchAlbums(query)
        }
        let found: [AppleMusicMetadata]
        do {
            let value = try await plugin.call("search@1", "searchPlaylists",
                                              .string(query), .number(25), .number(0))
            found = AlohaPluginModels.playlists(value, provider: providerID("apple")).map {
                AppleMusicMetadata(kind: .album, collectionID: $0.id, title: $0.title,
                                   artist: $0.data[AlohaPluginModels.creatorNameKey]?.string,
                                   artworkURLString: $0.coverURL?.absoluteString,
                                   trackCount: $0.trackCount > 0 ? $0.trackCount : nil)
            }
        } catch {
            if Task.isCancelled { throw error }
            return try await hostAppleAlbums(query: query)
        }
        return found.isEmpty ? try await hostAppleAlbums(query: query) : found
    }

    /// Host Apple metadata catalog, storefronts following
    /// the interface language.
    static var hostApple: AppleMusicCatalog {
        AppleMusicCatalog(languageCode: AppLanguage.resolvedLanguage())
    }

    static func appleAlbumTracks(collectionID: String) async throws -> [AppleMusicMetadata] {
        if platform("apple") == nil {
            guard hostAvailable("apple") else { throw SourceError.noChannels }
            return try await hostApple.albumTracks(collectionID: collectionID)
        }
        let result = try await playlistTracks("apple", playlistId: collectionID)
        return result.tracks.map {
            AppleMusicMetadata(kind: .song, trackID: $0.videoId, collectionID: collectionID,
                               title: $0.title, artist: $0.artist, album: $0.album,
                               artworkURLString: $0.coverURLString,
                               durationSeconds: $0.durationSeconds)
        }
    }

    /// Artist search: real plugin first, else host catalog
    /// (NetEase searchArtists / Apple searchArtists).
    static func searchArtists(_ id: String, query: String) async -> [MusicArtist] {
        if let plugin = platform(id) {
            let found = (try? await plugin.searchArtists(keyword: query, limit: 10)) ?? []
            if !found.isEmpty {
                return found.map {
                    MusicArtist(artistID: $0.id, name: $0.name,
                                platform: MusicPlatform(rawValue: id),
                                artworkURLString: $0.coverURL?.absoluteString)
                }
            }
            // Plugin no-response/empty: host catalog below,
            // same fallback rule as searchTracks.
        }
        guard hostFallbackAvailable(id) else { return [] }
        if id == "netease" {
            return (try? await NeteaseMusicCatalog().searchArtists(query, page: 1)) ?? []
        }
        if id == "apple" {
            return (try? await hostApple.searchArtists(query)) ?? []
        }
        return []
    }

    /// An Apple artist's albums: real plugin first, else host.
    static func appleArtistAlbums(artistID: String, name: String) async -> [AppleMusicMetadata] {
        if let plugin = platform("apple") {
            let artist = AlohaPluginArtist(
                id: artistID, name: name, coverURL: nil, provider: "aloha-apple")
            let found = (try? await plugin.artistAlbums(artist, limit: 30)) ?? []
            if !found.isEmpty {
                return found.map { album in
                    AppleMusicMetadata(
                        kind: .album, collectionID: album.id,
                        artistID: artistID, title: album.title,
                        artist: album.artistName.isEmpty ? nil : album.artistName,
                        artworkURLString: album.coverURL?.absoluteString,
                        trackCount: album.trackCount)
                }
            }
        }
        guard hostFallbackAvailable("apple") else { return [] }
        return (try? await hostApple.artistAlbums(artistID: artistID)) ?? []
    }
}

/// Coda platform plugins in global use (Jack 2026-12-13:
/// 音源要全局使用）: switched-on platforms other than
/// YouTube (its own path) and the aloha- channel plugins
/// (they already answer their channel) join home/global
/// search, import matching, companion lookup and lyrics,
/// the way Coda's browsingProviders join every aggregate
/// surface. Card off = not asked.
@MainActor
enum AlohaGlobalPlugin {
    static var platforms: [AlohaScriptPlatform] {
        AlohaPluginManager.shared.browsingPlatforms.filter {
            // qq/netease/kuwo/migu answer through their channel
            // (AlohaChannelPlugin) — asking them again here
            // would duplicate every search/companion result.
            $0.provider != "youtube" && !$0.provider.hasPrefix("aloha-")
                && !["qq", "netease", "kuwo", "migu"].contains($0.provider)
                && $0.has("search@1", "searchSongs")
        }
    }

    static func searchTracks(query: String, limit: Int = 30) async -> [[PlaylistTrack]] {
        await withTaskGroup(of: [PlaylistTrack].self) { group in
            for platform in platforms {
                group.addTask { @MainActor in
                    let songs = (try? await platform.searchSongs(
                        keyword: query, limit: limit)) ?? []
                    AlohaPluginSongRegistry.shared.remember(songs)
                    return songs.map(\.playlistTrack)
                }
            }
            var lists: [[PlaylistTrack]] = []
            for await list in group where !list.isEmpty { lists.append(list) }
            return lists
        }
    }

    /// Coda explore search in global search (Jack
    /// 2026-12-17): the explore page asks every browsing
    /// platform for songs / artists / albums / playlists
    /// (Coda `SearchView.swift:18-21` capability gates,
    /// `AggregateSearch.swift:104-123` per-kind aggregate;
    /// Aloha explore `performSearch` above). Global search
    /// already had the songs; artists / albums / playlists
    /// from those same platforms now join it too, opening
    /// on their own platform like explore's cards. The
    /// aloha- channel sources are not platforms and stay
    /// out; qq/netease albums/playlists already arrive
    /// through their channel collections, so they are not
    /// asked twice. Card off = not asked, as explore.
    static var explorePlatforms: [AlohaScriptPlatform] {
        AlohaPluginManager.shared.browsingPlatforms.filter {
            !$0.provider.hasPrefix("aloha-")
        }
    }

    static func searchArtists(query: String) async -> [AlohaSearchArtistHit] {
        await withTaskGroup(of: [AlohaSearchArtistHit].self) { group in
            for platform in explorePlatforms
            where platform.has("search@1", "searchArtists") {
                group.addTask { @MainActor in
                    let artists = (try? await platform.searchArtists(
                        keyword: query, limit: 10)) ?? []
                    return artists.map {
                        AlohaSearchArtistHit(artist: $0, platform: platform)
                    }
                }
            }
            var hits: [AlohaSearchArtistHit] = []
            var seen = Set<String>()
            for await list in group {
                for hit in list where seen.insert(hit.id).inserted {
                    hits.append(hit)
                }
            }
            return hits
        }
    }

    static func searchAlbums(query: String) async -> [AlohaSearchAlbumHit] {
        await withTaskGroup(of: [AlohaSearchAlbumHit].self) { group in
            for platform in explorePlatforms
            where !["qq", "netease"].contains(platform.provider)
                && platform.has("search@1", "searchAlbums") {
                group.addTask { @MainActor in
                    let albums = (try? await platform.searchAlbums(
                        keyword: query, limit: 10)) ?? []
                    return albums.map {
                        AlohaSearchAlbumHit(album: $0, platform: platform)
                    }
                }
            }
            var hits: [AlohaSearchAlbumHit] = []
            var seen = Set<String>()
            for await list in group {
                for hit in list where seen.insert(hit.id).inserted {
                    hits.append(hit)
                }
            }
            return hits
        }
    }

    static func searchPlaylists(query: String) async -> [AlohaSearchPlaylistHit] {
        await withTaskGroup(of: [AlohaSearchPlaylistHit].self) { group in
            for platform in explorePlatforms
            where !["qq", "netease"].contains(platform.provider)
                && platform.has("search@1", "searchPlaylists") {
                group.addTask { @MainActor in
                    let playlists = (try? await platform.searchPlaylists(
                        keyword: query, limit: 10)) ?? []
                    return playlists.map {
                        AlohaSearchPlaylistHit(playlist: $0, platform: platform)
                    }
                }
            }
            var hits: [AlohaSearchPlaylistHit] = []
            var seen = Set<String>()
            for await list in group {
                for hit in list where seen.insert(hit.id).inserted {
                    hits.append(hit)
                }
            }
            return hits
        }
    }

    static var catalogs: [any MusicCatalogSource] {
        platforms.map { AlohaPluginCatalog(providerID: $0.provider) }
    }
}

/// One Coda platform plugin as a catalog (import matching /
/// resolver companion lookup): search only, tracks carry the
/// .ext plugin id so playback resolves through the plugin.
struct AlohaPluginCatalog: MusicCatalogSource {
    let providerID: String
    var platform: MusicPlatform { .ext }
    func search(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        guard page == 1 else { return [] }
        let songs = try await AlohaPluginManager.shared.searchSongs(
            provider: providerID, keyword: query, limit: 30)
        AlohaPluginSongRegistry.shared.remember(songs)
        return songs.map(\.playlistTrack)
    }
}

/// Channel plugin as a MusicCatalogSource for import matching
/// (search only; playback via LX unchanged).
struct AlohaChannelCatalog: MusicCatalogSource {
    let platform: MusicPlatform
    func search(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        guard page == 1 else { return [] }
        return try await AlohaChannelPlugin.searchTracks(platform, query: query, limit: 30)
    }
}

extension AlohaPluginManager {
    /// Enabled platforms that can play, as resolver providers +
    /// routes (appended after channels/LX/ext in PlayerViewModel).
    @MainActor
    func streamProvidersAndRoutes(
        disabledChannels: Set<String> = [],
        channelKeys: [String: String] = [:],
        lossyFirstProviders: Set<String> = []
    ) -> ([any MusicStreamProvider], [MusicRoutes.Route]) {
        var providers: [any MusicStreamProvider] = []
        var routes: [MusicRoutes.Route] = []
        let browsing = Set(browsingPlatforms.map(\.provider))
        for entry in enabledSources {
            guard let platform = platform(forSource: entry.source.id),
                  platform.has("playback.audio@1", "getAudioSource") else { continue }
            let provider = AlohaPluginStreamProvider(platform: platform)
            providers.append(provider)
            routes.append(MusicRoutes.Route(.ext, provider.id))
            // Global 音源 (Coda AudioSourceResolver: only the
            // switched-on platforms are asked): a browsing
            // platform also answers qq/netease/kuwo/migu songs
            // by matching, after channels/LX/ext in route order.
            if browsing.contains(platform.provider), platform.provider != "youtube",
               platform.has("search@1", "searchSongs") {
                for foreign in [MusicPlatform.qq, .netease, .kuwo, .migu] {
                    routes.append(MusicRoutes.Route(foreign, provider.id))
                }
            }
        }
        // Source-only/foreign plugins （原始 v2): routes on
        // the foreign platforms, gated by the account-card
        // toggle (no-auth default on).
        for entry in foreignStreamSources
        where AlohaAggregateMode.shared.isUsingGuest(entry.source.id, noAuth: true) {
            var lossyChannels = Set(lossyFirstProviders.compactMap {
                $0.hasPrefix("channel:") ? String($0.dropFirst("channel:".count)) : nil
            })
            if lossyFirstProviders.contains("plugin:" + entry.source.id) {
                lossyChannels.insert("*")
            }
            let provider = AlohaForeignStreamProvider(
                sourceID: entry.source.id, runtime: entry.runtime,
                disabledChannels: disabledChannels,
                channelKeys: channelKeys,
                lossyFirstChannels: lossyChannels)
            providers.append(provider)
            for platform in [MusicPlatform.qq, .netease, .kuwo, .migu] {
                routes.append(MusicRoutes.Route(platform, provider.id))
            }
        }
        return (providers, routes)
    }

    /// Enabled platforms, in installed order.
    @MainActor
    var enabledPlatforms: [AlohaScriptPlatform] {
        enabledSources.compactMap { platform(forSource: $0.source.id) }
    }

    /// Platforms switched on in 账号管理 (Coda
    /// `AggregateMode.browsingProviders`,
    /// AggregateMode.swift:98-101): 推荐/探索/搜索 only
    /// include these, in the user's platform order
    /// (`AggregateMode.order`, :21-24, normalized
    /// :53-60: saved order first, platforms added later
    /// go to the end). Installed order alone made the
    /// 音源优选 platform sections jump as answers landed.
    @MainActor
    var browsingPlatforms: [AlohaScriptPlatform] {
        let order = AlohaAggregateMode.shared.cardOrder
        return enabledPlatforms.filter {
            AlohaAggregateMode.shared.isBrowsing($0.provider, signedIn: $0.isSignedIn, noAuth: $0.isNoAuth)
        }.enumerated().sorted { a, b in
            let ia = order.firstIndex(of: a.element.provider) ?? Int.max
            let ib = order.firstIndex(of: b.element.provider) ?? Int.max
            return ia == ib ? a.offset < b.offset : ia < ib
        }.map(\.element)
    }
}

// MARK: - Shared page pieces (Aloha frame / theme)

/// Source-content text on every plugin surface below (section
/// titles, playlist/album/artist names, song rows, detail hero)
/// goes through `AlohaContentText.display` — Yingxia
/// `ContentText.display` (Sources/TVCore/Localization.swift:
/// 36-55; model display accessors MusicModels.swift:88-90) —
/// so it follows the interface script when Settings › Show
/// Source Text in the App's Script is on (off by default,
/// Localization.swift:37-39 there). Display only: raw titles
/// still drive search, matching and playback identity.
///
/// Section header: platform mark + title + chevron
/// (Coda `AggregateSectionHeader`, AggregateHomeView.swift:
/// 406-419; Aloha shelf title rhythm, MusicBrowseView).
struct AlohaPluginSectionHeader: View {
    let platform: AlohaScriptPlatform
    let title: String
    /// Coda section title (Components.swift:126,139
    /// `Theme.Typography.sectionTitle` = .title2 semibold,
    /// Theme.swift:75) for 推荐/探索; own music page keeps title3.
    var codaStyle = false
    /// Colour-theme accent for the chevron on 推荐/探索
    /// (Jack 2026-12-13: highlight follows the colour theme,
    /// not a fixed colour); own music page leaves it nil.
    var accent: Color?
    var action: (() -> Void)?
    /// Value push for the header chevron (Coda Destination,
    /// Navigation.swift:148-174); wins over `action`.
    var route: AlohaBrowseRoute?

    private var titleFont: Font {
        codaStyle ? .title2.weight(.semibold) : .title3.bold()
    }

    var body: some View {
        // AggregateSectionHeader's outer HStack is centre-aligned
        // (AggregateHomeView.swift:421-429: no alignment argument,
        // spacing small=8, mark 24, minHeight 36). Centre in both
        // styles: firstTextBaseline on the own music page lifted
        // the mark above the title (Jack 2026-12-17 screenshot,
        // 推荐歌单/近期热播). The title+chevron pair inside keeps
        // SectionHeader's own layout (Components.swift:121-130).
        HStack(alignment: .center, spacing: 8) {
            AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                              shortName: platform.descriptor.shortName,
                              name: platform.descriptor.name, size: 24)
            if let route {
                NavigationLink(value: route) {
                    HStack(spacing: codaStyle ? 4 : 5) {
                        Text(AlohaContentText.display(title)).font(titleFont).foregroundStyle(.primary).lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(codaStyle ? .system(size: 13, weight: .semibold)
                                            : .subheadline.weight(.bold))
                            .foregroundStyle(accent ?? Color.secondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
            } else if let action {
                Button(action: action) {
                    HStack(spacing: codaStyle ? 4 : 5) {
                        Text(AlohaContentText.display(title)).font(titleFont).foregroundStyle(.primary).lineLimit(1)
                        // DisclosureChevron (Components.swift:8-15):
                        // 13 semibold, accent (theme here).
                        Image(systemName: "chevron.right")
                            .font(codaStyle ? .system(size: 13, weight: .semibold)
                                            : .subheadline.weight(.bold))
                            .foregroundStyle(accent ?? Color.secondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
            } else {
                Text(AlohaContentText.display(title)).font(titleFont).foregroundStyle(.primary).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
        }
        // AggregateSectionHeader minHeight songHeaderHeight=36
        // (AggregateHomeView.swift:416, HomeView.swift:9).
        .frame(minHeight: codaStyle ? 36 : nil, alignment: .leading)
        .zIndex(1)
    }
}

/// One plugin playlist cover card (148pt shelf card,
/// CollectionCard's shape; Coda `CoverCardBody`,
/// HomeView.swift:282-368). With `badgePlatform` (explore
/// shelves/grid, ExploreShelves.swift:87-95,128-132) it is
/// Coda's PlaylistCoverCard (Cards.swift:61-76): 178pt cover
/// (Theme.Layout.cardSize, Theme.swift:124), radius 22
/// (Theme.Radius.cover, Theme.swift:47), platform mark
/// top-leading, play count top-trailing, two-line title
/// reserving its space, no subtitle.
struct AlohaPluginPlaylistCard: View {
    let playlist: AlohaPluginPlaylist
    var subtitle: String?
    var width: CGFloat? = 148
    var badgePlatform: AlohaScriptPlatform?
    /// Host-catalog badge (探索「综合」宿主结果， Jack
    /// 2026-12-17): no platform plugin object exists for a
    /// host qq/netease/apple result, so the same
    /// CoverPlatformMarks badge is drawn from the provider
    /// id + label alone (AlohaPlatformMark takes exactly
    /// those). Same ratios/capsule as badgePlatform below.
    var badgeProvider: String?
    var badgeLabel: String = ""
    private var hasBadge: Bool { badgePlatform != nil || badgeProvider != nil }
    /// Play-count badge is Coda explore/recommend styling only;
    /// Aloha's own music page shelves keep their own card
    /// (no badge), so this defaults off there.
    var showsPlayCount = false
    /// Coda CoverCardBody exactly (HomeView.swift:282-368):
    /// 178 cover radius 22, spacing small=8, body-medium
    /// two-line reserved title, caption subtitle, play-count
    /// badge, hairline stroke, no shadow, no platform mark
    /// (recommend shelves pass no badge, AggregateHomeView
    /// :338-362). Explore keeps badgePlatform.
    var codaCover = false
    var reservesTitleSpace = true
    /// Colour-theme accent for the cover placeholder while
    /// artwork loads / is missing (Jack 2026-12-14).
    var placeholderAccent: Color?
    /// Cover zoom transition (Jack 2026-12-25 video:
    /// 从当前封面进去，滑动返回是返回到封面 — the
    /// detail page expands out of this cover and an
    /// interactive swipe-back shrinks it back into
    /// the cover, Apple Music / Yingxia 点播 form).
    /// The caller passes the route's coverZoomID and
    /// the root-owned zoom namespace (the same one
    /// Now Playing zooms in, PlayerViewModel
    /// .zoomNamespace); nil keeps the plain push.
    var zoomID: String?
    var zoomNamespace: Namespace.ID?

    private var radius: CGFloat {
        // Jack 2026-12-27: 推荐/探索 shelf covers take the
        // music-page shelf size (148, MusicBrowseView.swift:150);
        // the Coda radius 22 at 178 scales with the cover
        // (148 -> 18.3, music shelf 148 x 0.12 = 17.76), capped
        // so 178/grid cards keep 22 exactly.
        hasBadge || codaCover ? min(22, (width ?? 178) * 22 / 178)
            : width.map { max(4, $0 * 0.12) } ?? 12
    }
    /// Plugin playCount, kept in data by AlohaPluginModels
    /// (PluginModels.swift:63; Coda PlaylistSummary.playCount
    /// via PlatformCatalogStore.swift:259,276).
    private var playCount: Int {
        playlist.data[AlohaPluginModels.playCountKey]?.int ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: codaCover || hasBadge ? 8 : 7) {
            Group {
                if let cover = playlist.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        (placeholderAccent ?? Color.secondary)
                            .opacity(placeholderAccent == nil ? 0.5 : 0.18)
                    }
                } else {
                    ZStack {
                        (placeholderAccent ?? Color.secondary)
                            .opacity(placeholderAccent == nil ? 0.5 : 0.18)
                        Image(systemName: "music.note").font(.title)
                            .foregroundStyle(placeholderAccent ?? Color.secondary)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(width: width, height: width)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            // Hairline stroke sits under the badges
            // (CoverCardBody, HomeView.swift:282-368).
            .overlay {
                if codaCover || hasBadge {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                // CoverCardBody:307-312 + PlayCountBadge
                // (Components.swift:155-205), padding small=8.
                if playCount > 0, hasBadge || showsPlayCount {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 8, weight: .bold))
                        Text(Self.playCountText(playCount))
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(8)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                // CoverCardBody:313-320 → CoverPlatformMarks
                // (PlatformMark.swift:185-237): ratios of cover
                // side, white glyph on black 0.14 capsule.
                if hasBadge {
                    GeometryReader { proxy in
                        let side = proxy.size.width
                        AlohaPlatformMark(provider: badgePlatform?.provider ?? badgeProvider ?? "",
                                          glyph: badgePlatform?.descriptor.glyph,
                                          shortName: badgePlatform?.descriptor.shortName ?? badgeLabel,
                                          name: badgePlatform?.descriptor.name ?? badgeLabel,
                                          size: side * 0.116)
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
            .shadow(color: .black.opacity(codaCover || hasBadge ? 0 : 0.12),
                    radius: 6, y: 3)
            .modifier(AlohaCoverZoomSource(id: zoomID,
                                           namespace: zoomNamespace))
            if hasBadge || codaCover {
                // CoverCardBody:333-338: body medium, 2 lines
                // reserving space so double rows align.
                Text(AlohaContentText.display(playlist.title)).font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: reservesTitleSpace)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                // CoverCardBody:339-346 caption subtitle.
                if codaCover, let subtitle, !subtitle.isEmpty {
                    Text(AlohaContentText.display(subtitle)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AlohaContentText.display(playlist.title)).font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary).lineLimit(1)
                    Text(AlohaContentText.display(subtitle ?? playlist.data[AlohaPluginModels.copywriterKey]?.string
                         ?? playlist.data[AlohaPluginModels.creatorNameKey]?.string ?? ""))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(width: width, alignment: .top)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .top)
        .contentShape(.rect)
    }

    /// Formatters.playCount (Models.swift:576-597) through
    /// Aloha's keys, language from the same decision
    /// L.string reads (AppLanguage.resolvedLanguage(),
    /// Localization.swift:72-88), not Locale.current:
    /// zh-Hans/Hant/ja/ko wan/yi units (thresholds and
    /// divisors 10_000 / 100_000_000); en keys carry
    /// Coda's K/M (wanFormat %.1fK from 10_000, divisor
    /// 1_000; yiFormat %.1fM from 1_000_000, divisor
    /// 1_000_000). Gap: no coda.playCount B-tier key, so
    /// en >= 1_000_000_000 stays in M where Coda
    /// (Models.swift:588-589) would show %.1fB.
    static func playCountText(_ count: Int) -> String {
        if AppLanguage.resolvedLanguage() == "en" {
            switch count {
            case 1_000_000...:
                return String(format: L.string("coda.playCount.yiFormat"),
                              Double(count) / 1_000_000)
            case 10_000...:
                return String(format: L.string("coda.playCount.wanFormat"),
                              Double(count) / 1_000)
            default:
                return String(count)
            }
        }
        switch count {
        case 100_000_000...:
            return String(format: L.string("coda.playCount.yiFormat"),
                          Double(count) / 100_000_000)
        case 10_000...:
            return String(format: L.string("coda.playCount.wanFormat"),
                          Double(count) / 10_000)
        default:
            return String(count)
        }
    }
}

/// One plugin song row: cover, title, artist · album, duration.
/// One chart preview row with movement data (Coda ToplistPreview,
/// PlatformCapabilities.swift:119).
struct AlohaChartPreviewRow {
    let song: AlohaPluginSong
    var previousRank: Int?
    var growthRatio: Double?
}

struct AlohaPluginSongRow: View {
    let song: AlohaPluginSong
    var rank: Int?
    /// Chart rows (TrackList.swift:95-97): rank+movement trailing.
    var chartRank: Int?
    var previousChartRank: Int?
    var chartGrowthRatio: Double?
    /// Colour-theme accent for chart highlights (top-3 rank,
    /// rising movement, NEW): always the theme, never Coda red
    /// (Jack 2026-12-13: one app, one colour theme).
    let accent: Color
    /// Dense home row (TrackList.swift:195-218): spacing
    /// micro=2, subtitle subheadline, "artist - album".
    /// Coda TrackList isCurrent (TrackList.swift:163-166):
    /// title takes the accent (:444) and the trailing slot
    /// shows PlayingIndicator in the accent (:469-471 chart,
    /// :493-495 compact) — theme accent here, not Coda red.
    /// This row had no current state at all, so the playing
    /// song never highlighted on 推荐/探索 (Jack 2026-12-14).
    var isCurrent = false
    var isPlaying = false
    var dense = false
    /// Detail panel row (TrackList.swift:184-274): no
    /// leading index, cover 48 r6, row height 64, padding
    /// h control=12 / v small=8, subtitle subheadline
    /// "artist - album", duration footnote tertiary.
    var detail = false
    /// 探索「综合」platform label (Jack 2026-12-17): the
    /// merged shelf names each song's platform at the end
    /// of the same subtitle line — no size change. Nil
    /// everywhere else (single-platform scope, 推荐, detail
    /// pages), so those rows are unchanged.
    var platformLabel: String?

    var body: some View {
        HStack(spacing: 12) {
            if chartRank == nil, let rank, !detail {
                Text("\(rank)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.secondary).frame(width: 24)
            }
            Group {
                if let cover = song.coverURL {
                    CachedCoverImage(url: cover) { image in image.resizable().scaledToFill() }
                        placeholder: { accent.opacity(0.18) }
                } else {
                    ZStack {
                        accent.opacity(0.18)
                        Image(systemName: "music.note").foregroundStyle(accent)
                    }
                }
            }
            .frame(width: detail ? 48 : 44, height: detail ? 48 : 44)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .alohaLiftCoverSource()
            VStack(alignment: .leading, spacing: detail ? 4 : 2) {
                Text(AlohaContentText.display(song.title)).font(.body.weight(.medium))
                    .foregroundStyle(isCurrent ? accent : Color.primary).lineLimit(1)
                Text(AlohaContentText.display([song.artists, song.album, platformLabel ?? ""].filter { !$0.isEmpty }
                        .joined(separator: (dense || detail) ? " - " : " · ")))
                    .font((dense || detail) ? .subheadline : .caption)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let chartRank {
                // TrackList.swift:467-482: rank over movement, 52pt
                // column; current song replaces it with the
                // PlayingIndicator (:469-471).
                if isCurrent {
                    playingMark.frame(width: 52, alignment: .center)
                } else {
                VStack(alignment: .center, spacing: 3) {
                    Text(String(chartRank))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(chartRank <= 3 ? accent : Color.secondary)
                    chartMovement(rank: chartRank)
                }
                .frame(width: 52, alignment: .center)
                }
            } else if isCurrent {
                // TrackList.swift:493-495 compact current mark
                // replaces the duration, accent.
                playingMark.frame(width: 36, alignment: .trailing)
            } else if dense || detail {
                Text(Self.duration(song.duration))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .frame(width: 36, alignment: .trailing)
            } else if song.duration > 0 {
                Text(Self.duration(song.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        // Dense row height 56, horizontal inset control=12
        // (Theme.swift:108-112, TrackList.swift:195-218).
        .padding(.horizontal, (dense || detail) ? 12 : 0)
        .padding(.vertical, detail ? 8 : 4)
        .frame(height: detail ? 64 : dense ? 56 : nil)
        .contentShape(.rect)
    }

    /// PlayingIndicator (TrackList.swift:655-663) in the
    /// theme accent; waveform glyph as Aloha's own rows use
    /// (MusicSearchView.swift:2494), animated while playing.
    private var playingMark: some View {
        Image(systemName: "waveform")
            .foregroundStyle(accent)
            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            .accessibilityLabel(L.string(isPlaying ? "coda.sourcePicker.playing" : "downloads.paused"))
    }

    /// TrackList.swift:505-545 chartMovement, verbatim logic.
    @ViewBuilder
    private func chartMovement(rank: Int) -> some View {
        if let ratio = chartGrowthRatio, ratio.isFinite {
            HStack(spacing: 2) {
                if ratio != 0 {
                    Image(systemName: ratio > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: 7))
                }
                Text("\(abs(ratio).formatted(.number.precision(.fractionLength(0...1))))%")
                    .font(.system(size: 10).monospacedDigit())
            }
            .foregroundStyle(ratio > 0 ? accent : ratio < 0 ? Color.green : Color.secondary)
        } else if let previousChartRank {
            if previousChartRank <= 0 {
                Text(L.string("charts.new")).font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accent)
            } else {
                let change = previousChartRank - rank
                HStack(spacing: 2) {
                    if change != 0 {
                        Image(systemName: change > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                            .font(.system(size: 7))
                    }
                    Text(change == 0 ? "—" : String(abs(change)))
                        .font(.system(size: 10).monospacedDigit())
                }
                .foregroundStyle(change > 0 ? accent : change < 0 ? Color.green : Color.secondary)
            }
        } else {
            Text("—").font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Coda `musicShareURL` (Track.swift:199-207) for a plugin
/// song, by provider: QQ mid, NetEase/Kuwo id, Kugou hash,
/// Qishui track id, Bodian's Kuwo-catalog music id. The
/// host-track builder only knew qq/netease/kuwo catalog
/// ids, so 分享 never appeared for kugou/qishui/bodian
/// chart songs (Jack 2026-12-22).
func alohaPluginShareURL(_ song: AlohaPluginSong) -> URL? {
    func encoded(_ id: String?) -> String? {
        guard let id else { return nil }
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_")))
    }
    switch song.provider {
    case "qq", "aloha-qq":
        guard let id = encoded(song.data["qqMid"]?.string ?? song.id) else { return nil }
        return URL(string: "https://y.qq.com/n/ryqq/songDetail/\(id)")
    case "netease", "aloha-netease":
        guard let id = encoded(song.id) else { return nil }
        return URL(string: "https://music.163.com/#/song?id=\(id)")
    case "kuwo", "aloha-kuwo", "bodian":
        guard let id = encoded(song.id) else { return nil }
        return URL(string: "https://www.kuwo.cn/play_detail/\(id)")
    case "kugou":
        guard let id = encoded(song.data["kugouHash"]?.string ?? song.id) else { return nil }
        return URL(string: "https://www.kugou.com/song/#hash=\(id)")
    case "qishui":
        guard let id = encoded(song.data["qishui"]?["trackID"]?.string ?? song.id) else { return nil }
        return URL(string: "https://music.douyin.com/qishui/share/track?track_id=\(id)")
    case "youtube":
        guard let id = encoded(song.id) else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(id)")
    default:
        return NowPlayingMoreMenu.shareURL(for: song.playlistTrack)
    }
}

/// Apple Music-style long-press preview (Jack 2026-12-24):
/// the white card above the menu — cover, song, artist,
/// album/EP name and a chevron — and tapping the card
/// opens the album. SwiftUI's `contextMenu(preview:)`
/// preview is not tappable (no commit callback), so the
/// song rows use UIKit's `UIContextMenuInteraction`
/// directly: `previewProvider` is the card,
/// `willPerformPreviewActionForMenuWith` opens the album (Apple's
/// Adding context menus sample; HIG Context menus:
/// "they can tap the preview to open it"). Coda has no
/// preview card (TrackList.swift:288 plain contextMenu),
/// so the card shape is Jack's Apple screenshot/video:
/// not one fixed size — Apple sizes the card to its text
/// (Jack 2026-12-25 video: short titles about 272 wide,
/// a long album name about 344 wide with the album line
/// wrapping to two lines and the card growing taller).
/// Padding 12, cover 64 r8, title headline semibold,
/// artist and album subheadline secondary, chevron.right
/// tertiary. The system context-menu preview does the
/// placement: anchored on the row's targeted preview, a
/// row in the lower part of the screen (around/below the
/// two-thirds mark) slides card and menu up together so
/// both fit, as in Jack's video; no hand-rolled offset.
/// The overlay forwards a plain tap to the row's primary
/// action (it covers the Button), shows the press
/// highlight itself, and snapshots the row for the
/// lift/dismiss targeted preview so the row, not a
/// transparent rectangle, lifts. Menu items are one
/// spec shared with the SwiftUI menu rendering below,
/// so the two menus cannot drift.
/// One menu row. `tile` rows render as the Apple Music
/// top tile pair (Jack 2026-12-25 screenshot: two medium
/// tiles over the plain rows); `subtitle` is the grey
/// second line (前往专辑 / album name); `image` is the
/// leading symbol Apple shows on every row.
struct AlohaSongMenuEntry {
    enum Kind { case action, divider, share }
    var kind: Kind
    var title: String = ""
    var subtitle: String? = nil
    var image: String? = nil
    var destructive: Bool = false
    var tile: Bool = false
    var handler: (() -> Void)? = nil
    var shareURL: URL? = nil

    static func action(title: String, subtitle: String? = nil,
                       image: String? = nil, destructive: Bool,
                       tile: Bool = false,
                       handler: @escaping () -> Void) -> AlohaSongMenuEntry {
        AlohaSongMenuEntry(kind: .action, title: title, subtitle: subtitle,
                           image: image, destructive: destructive,
                           tile: tile, handler: handler)
    }
    static var divider: AlohaSongMenuEntry {
        AlohaSongMenuEntry(kind: .divider)
    }
    static func share(_ url: URL, tile: Bool = false) -> AlohaSongMenuEntry {
        AlohaSongMenuEntry(kind: .share, tile: tile, shareURL: url)
    }
}

struct AlohaSongMenuSpec {
    var coverURL: URL?
    var title: String
    var artist: String
    var album: String
    var openAlbum: (() -> Void)?
    var entries: [AlohaSongMenuEntry]
    /// 配色主题 (Jack 2026-12-24): the card is the theme
    /// panel, not Apple white; placeholder/accent follow
    /// the theme, text stays primary/secondary.
    var panel: Color
    var accent: Color
    var scheme: ColorScheme?
    /// Album/playlist cards (Jack 2026-12-25): the
    /// long-press transition lifts only the cover — the
    /// cover morphs into the preview card's cover and
    /// the card's own cover disappears while the menu
    /// is up; dismissing morphs it back into place.
    /// Every collection card here puts a square cover
    /// at its top spanning the card width
    /// (AlohaPluginPlaylistCard, featuredCardBody), so
    /// the cover rect is the top width-square.
    var liftsCoverOnly = false
    /// Album/playlist preview card is a step larger
    /// than the song card (Jack 2026-12-25 screenshot:
    /// bigger cover, two-line title).
    var isCollectionCard = false
    /// Song rows (Jack 2026-12-25): the same cover
    /// transition as album/playlist cards — the row's
    /// cover lifts into the preview card's cover, the
    /// row's own cover disappears while the menu is
    /// up, and dismissing morphs it back, instead of
    /// the whole row popping into the card. The cover
    /// rect is measured from the row itself
    /// (alohaLiftCoverSource on the cover), because
    /// song rows differ (dense 44, detail 48, rank
    /// rows offset by the number, report rows); a row
    /// that reports no cover rect keeps the whole-row
    /// lift rather than masking a guessed rect.
    var liftsSongCover = false
}

/// The song row's cover rect, in the menu modifier's
/// coordinate space, reported by the cover itself.
struct AlohaLiftCoverRectKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?,
                       nextValue: () -> CGRect?) {
        if value == nil { value = nextValue() }
    }
}

extension View {
    /// Marks this view as the cover a song long press
    /// lifts into the preview card (Jack 2026-12-25).
    /// A clear, non-hit-testing background geometry
    /// reader: it changes no layout and takes no
    /// touches; the menu modifier reads the rect and
    /// snapshots/masks exactly that cover.
    func alohaLiftCoverSource() -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(
                    key: AlohaLiftCoverRectKey.self,
                    value: geo.frame(
                        in: .named(AlohaSongMenuModifier.coverSpace)))
            }
            .allowsHitTesting(false)
        }
    }
}

/// alohaLiftCoverSource only where the row really
/// carries the immersive song menu, so plain 默认
/// rows gain no geometry reader at all.
struct AlohaLiftCoverGate: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.alohaLiftCoverSource()
        } else {
            content
        }
    }
}

/// Renders a spec as SwiftUI context-menu items, for the
/// rows that still use `.contextMenu`.
struct AlohaSongMenuItemsView: View {
    let entries: [AlohaSongMenuEntry]

    @ViewBuilder
    private func menuLabel(_ entry: AlohaSongMenuEntry) -> some View {
        if let image = entry.image {
            Label(entry.title, systemImage: image)
        } else {
            Text(entry.title)
        }
    }

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            switch entry.kind {
            case .action:
                if entry.destructive {
                    Button(role: .destructive) { entry.handler?() } label: {
                        menuLabel(entry)
                    }
                } else {
                    Button { entry.handler?() } label: { menuLabel(entry) }
                }
            case .divider:
                Divider()
            case .share:
                if let url = entry.shareURL {
                    ShareLink(item: url) {
                        Label(L.string("coda.share"),
                              systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}

private struct AlohaSongPreviewCard: View {
    let spec: AlohaSongMenuSpec
    let size: CGSize

    /// Apple sizes this card to its text (Jack 2026-12-25
    /// video): short titles sit at the 272 floor, longer
    /// artist/album text widens the card up to 344, and an
    /// album line that wraps to two lines at that width
    /// makes the card taller instead of truncating.
    static func preferredSize(
        spec: AlohaSongMenuSpec,
        windowWidth: CGFloat,
        traitCollection: UITraitCollection
    ) -> CGSize {
        let collection = spec.isCollectionCard
        let titleFont = UIFontMetrics(
            forTextStyle: collection ? .title3 : .headline).scaledFont(
            for: .systemFont(ofSize: collection ? 20 : 17,
                             weight: .semibold),
            compatibleWith: traitCollection)
        let detailFont = UIFontMetrics(
            forTextStyle: collection ? .body : .subheadline).scaledFont(
            for: .systemFont(ofSize: collection ? 17 : 15),
            compatibleWith: traitCollection)
        func textWidth(_ text: String, _ font: UIFont) -> CGFloat {
            guard !text.isEmpty else { return 0 }
            return ceil((AlohaContentText.display(text) as NSString)
                .size(withAttributes: [.font: font]).width)
        }
        // Song: padding 12 x2 + cover 64 + spacing 12.
        // Collection: padding 16 x2 + cover 88 + spacing 14.
        // (+ chevron gap 8 + chevron 10 when tappable).
        let chrome: CGFloat = (collection ? 134 : 100)
            + (spec.openAlbum == nil ? 0 : 18)
        let maxWidth = min(collection ? 360 : 344,
                           max(232, windowWidth - 32))
        let minWidth = min(collection ? 320 : 272, maxWidth)
        let naturalText = max(
            textWidth(spec.title, titleFont),
            textWidth(spec.artist, detailFont),
            textWidth(spec.album, detailFont))
        let width = min(maxWidth, max(minWidth, chrome + naturalText))
        let availableText = max(80, width - chrome)
        var textHeight = ceil(titleFont.lineHeight)
        if collection {
            let titleHeight = (AlohaContentText.display(spec.title)
                as NSString).boundingRect(
                    with: CGSize(width: availableText,
                                 height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: titleFont],
                    context: nil).height
            textHeight = min(ceil(titleHeight),
                             ceil(titleFont.lineHeight * 2))
        }
        if !spec.artist.isEmpty {
            textHeight += 2 + ceil(detailFont.lineHeight)
        }
        if !spec.album.isEmpty {
            let albumHeight = (AlohaContentText.display(spec.album) as NSString)
                .boundingRect(
                    with: CGSize(width: availableText,
                                 height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: detailFont],
                    context: nil).height
            textHeight += 2 + min(
                ceil(albumHeight), ceil(detailFont.lineHeight * 2))
        }
        let height = collection
            ? min(168, max(120, textHeight + 32))
            : min(140, max(88, textHeight + 24))
        return CGSize(width: width, height: height)
    }

    var body: some View {
        HStack(spacing: spec.isCollectionCard ? 14 : 12) {
            Group {
                if let cover = spec.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        spec.accent.opacity(0.16)
                    }
                } else {
                    ZStack {
                        spec.accent.opacity(0.16)
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(width: spec.isCollectionCard ? 88 : 64,
                   height: spec.isCollectionCard ? 88 : 64)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(AlohaContentText.display(spec.title))
                    .font(spec.isCollectionCard
                          ? .title3.weight(.semibold)
                          : .headline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(spec.isCollectionCard ? 2 : 1)
                if !spec.artist.isEmpty {
                    Text(AlohaContentText.display(spec.artist))
                        .font(spec.isCollectionCard
                              ? .body : .subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !spec.album.isEmpty {
                    Text(AlohaContentText.display(spec.album))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(
                width: max(80, size.width
                    - ((spec.isCollectionCard ? 134 : 100)
                       + (spec.openAlbum == nil ? 0 : 18))),
                alignment: .leading)
            if spec.openAlbum != nil {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 10)
            }
        }
        .padding(spec.isCollectionCard ? 16 : 12)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .background(spec.panel)
    }
}

private final class AlohaSongMenuTouchView: UIView {
    var onTouchDown: ((CGPoint) -> Void)?
    var onTouchEnded: ((CGPoint) -> Void)?
    var onTouchCancelled: (() -> Void)?
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if let touch = touches.first { onTouchDown?(touch.location(in: self)) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        if let touch = touches.first { onTouchEnded?(touch.location(in: self)) }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        onTouchCancelled?()
    }
}

private struct AlohaSongMenuOverlay: UIViewRepresentable {
    let spec: AlohaSongMenuSpec
    /// Measured cover rect inside the row (song rows);
    /// nil for collection cards, whose cover is the
    /// top width-square.
    var coverRect: CGRect? = nil
    let primary: () -> Void
    var onTouchDown: (() -> Void)? = nil
    @Binding var pressing: Bool
    @Binding var lifted: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AlohaSongMenuTouchView {
        let view = AlohaSongMenuTouchView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let coordinator = context.coordinator
        coordinator.attach(to: view)
        view.onTouchDown = { [weak coordinator] in coordinator?.touchDown(at: $0) }
        view.onTouchEnded = { [weak coordinator] in coordinator?.touchEnded(at: $0) }
        view.onTouchCancelled = { [weak coordinator] in coordinator?.touchCancelled() }
        return view
    }

    func updateUIView(_ view: AlohaSongMenuTouchView, context: Context) {
        context.coordinator.spec = spec
        context.coordinator.measuredCoverRect = coverRect
        context.coordinator.primary = primary
        context.coordinator.onTouchDown = onTouchDown
        context.coordinator.onPressing = { pressing = $0 }
        context.coordinator.onLifted = { lifted = $0 }
    }

    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var spec: AlohaSongMenuSpec?
        var measuredCoverRect: CGRect?
        var primary: (() -> Void)?
        var onTouchDown: (() -> Void)?
        var onPressing: ((Bool) -> Void)?
        /// Cover lifted into the preview card: the card
        /// masks its own cover out while this is true.
        /// Set only when the menu displays (the cover
        /// has lifted into the card by then) and
        /// cleared the moment dismissal begins, so the
        /// returning cover lands on the original —
        /// masking from configuration time blanked the
        /// cover before any transition could be seen,
        /// and restoring in the animator completion
        /// left a blank hole after the menu had already
        /// retracted (Jack 2026-12-25 video).
        var onLifted: ((Bool) -> Void)?
        private var menuPresented = false
        /// Captured when the menu is configured, so a
        /// SwiftUI update mid-presentation cannot swap or
        /// clear the action the card tap must run. The
        /// box is captured strongly by the animator
        /// completions below, so the action survives
        /// even if this coordinator (and its row) is
        /// torn down while the menu dismisses.
        /// Card tapped; run the album action only once
        /// the dismissal animation has completed.
        /// willEndFor is "about to end", not ended:
        /// firing in its body (the old code) set
        /// browseDestination under the still-dismissing
        /// menu, the push was dropped/reverted, and
        /// commitFired then blocked the animator
        /// completion that would have landed it — card
        /// tap did nothing on every page (Jack
        /// 2026-12-26, screenshot chart song U 87, menu
        /// 查看专辑 with the same closure worked).
        /// Proven form (Apple UIContextMenuInteraction-
        /// Delegate; onmyway133/blog #809): mark pending
        /// in willPerformPreviewAction / preview tap,
        /// fire from animator.addCompletion.
        private final class CommitBox {
            let action: (() -> Void)?
            var pending = false
            var fired = false
            init(action: (() -> Void)?) { self.action = action }
            func fire() {
                guard pending, !fired, let action else { return }
                pending = false
                fired = true
                action()
            }
        }
        private var commitBox: CommitBox?
        private weak var menuInteraction: UIContextMenuInteraction?
        private var touchStarted: Date?
        private var touchStartLocation: CGPoint?
        private var snapshot: UIImage?
        /// The highlight targeted preview, returned
        /// again for dismissal: the proven form
        /// (WebKit's portion highlight) caches it, so
        /// the card morphs back to the exact preview
        /// it came from instead of a rebuilt one.
        private var activeTargetedPreview: UITargetedPreview?
        /// Cover rect inside the card (top width-square)
        /// for liftsCoverOnly specs; whole bounds else.
        private var sourceRect: CGRect = .zero
        private weak var touchView: AlohaSongMenuTouchView?

        /// The measured song-cover rect, only when it
        /// really lies inside this row; anything else
        /// (untagged row, stale geometry) keeps the
        /// whole-row lift instead of masking wrong.
        private var validSongCoverRect: CGRect? {
            guard let rect = measuredCoverRect, let view = touchView,
                  rect.width > 1, rect.height > 1,
                  rect.minX >= -1, rect.minY >= -1,
                  rect.maxX <= view.bounds.width + 1,
                  rect.maxY <= view.bounds.height + 1
            else { return nil }
            return rect.intersection(view.bounds)
        }

        /// Cover-only lift: collection cards always,
        /// song rows when the cover rect was measured.
        private var liftsCover: Bool {
            guard let spec else { return false }
            if spec.liftsCoverOnly { return true }
            return spec.liftsSongCover && validSongCoverRect != nil
        }

        func attach(to view: AlohaSongMenuTouchView) {
            touchView = view
            view.addInteraction(UIContextMenuInteraction(delegate: self))
            // No tap gesture recognizer on this overlay
            // (Jack 2026-12-25: the page felt covered by
            // a layer, song rows needed many taps). A
            // UITapGestureRecognizer here competes with
            // the scroll views' pan and the context
            // menu's long press for the same touch, and
            // its failure requirements swallow plain
            // taps. The touch itself is the tap: ended
            // without scrolling (a scroll cancels the
            // touch), without travelling, and short
            // enough not to be the menu's long press.
        }

        func touchDown(at location: CGPoint) {
            // Latch the showing stack at touch-down, so
            // a long-press menu action （查看专辑/歌手）
            // later in this same touch also presents
            // from the stack the card sits in.
            onTouchDown?()
            touchStarted = Date()
            touchStartLocation = location
            onPressing?(true)
        }

        func touchEnded(at location: CGPoint) {
            onPressing?(false)
            let started = touchStarted
            let startLocation = touchStartLocation
            touchStarted = nil
            touchStartLocation = nil
            // A long press that presented the menu is not
            // the row's tap, however it ends. No duration
            // cap (batchIR): this transparent overlay
            // covers the card/link under it, and a tap
            // held past the old 0.45s cap — or delayed by
            // the shelf scroll view — was swallowed, so
            // 探索/音乐 covers felt blocked by a layer
            // (Jack 2026-12-26). menuPresented already
            // separates the long-press menu from a tap.
            guard !menuPresented, started != nil else { return }
            if let startLocation,
               hypot(location.x - startLocation.x,
                     location.y - startLocation.y) > 12 {
                return
            }
            primary?()
        }

        func touchCancelled() {
            onPressing?(false)
            touchStarted = nil
            touchStartLocation = nil
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard let spec, !spec.entries.isEmpty else { return nil }
            commitBox = CommitBox(action: spec.openAlbum)
            menuInteraction = interaction
            activeTargetedPreview = nil
            captureSnapshot()
            // Do not mask the card's own cover yet:
            // configuration runs before the highlight
            // lift, so masking here blanks the cover
            // before the transition starts and there is
            // no cover left to see morph into the card
            // (Jack 2026-12-25 video). The mask goes on
            // in willDisplayMenuFor, once the cover has
            // lifted into the preview card.
            return UIContextMenuConfiguration(
                identifier: nil,
                previewProvider: { [weak self] in
                    guard let self, let spec = self.spec else { return nil }
                    let windowWidth = self.touchView?.window?.bounds.width ?? 402
                    let size = AlohaSongPreviewCard.preferredSize(
                        spec: spec,
                        windowWidth: windowWidth,
                        traitCollection: self.touchView?.traitCollection
                            ?? UITraitCollection.current)
                    let host = UIHostingController(
                        rootView: AlohaSongPreviewCard(spec: spec, size: size)
                            .environment(\.colorScheme,
                                         spec.scheme ?? (self.touchView?.traitCollection.userInterfaceStyle == .dark ? .dark : .light)))
                    // The measured size is the preview's own:
                    // the system lifts it from the row's
                    // targeted preview and, for a row around
                    // or below the screen's two-thirds mark,
                    // slides card and menu up together to fit
                    // (Jack's Apple Music video) instead of
                    // pinning the card to the row.
                    host.preferredContentSize = size
                    host.sizingOptions = [.intrinsicContentSize]
                    host.view.backgroundColor = UIColor(spec.panel)
                    // Belt and braces (Jack 2026-12-25: card
                    // tap did nothing): if the tap reaches
                    // the preview view itself, mark the
                    // commit pending and dismiss the menu;
                    // if the system intercepts it,
                    // willPerformPreviewAction below marks it
                    // instead. Either way the album action
                    // runs after the menu ends — firing it
                    // under the presented menu lost the
                    // navigation push. commitFired keeps it
                    // to exactly one navigation.
                    let tap = UITapGestureRecognizer(
                        target: self, action: #selector(self.previewTapped))
                    host.view.addGestureRecognizer(tap)
                    return host
                },
                actionProvider: { [weak self] _ in
                    self?.makeMenu()
                })
        }

        @objc private func previewTapped() {
            let box = commitBox
            box?.pending = true
            menuInteraction?.dismissMenu()
            // Fallback if willEndFor never arrives for a
            // programmatic dismiss: by then the menu is
            // gone, so the push is no longer under it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                box?.fire()
            }
        }

        // The protocol's real names (Apple
        // UIContextMenuInteractionDelegate; onmyway133/blog
        // #809 and Chromium's CRWContextMenuController use
        // the same): willPerformPreviewActionForMenuWith,
        // willDisplayMenuFor, willEndFor. This coordinator
        // originally implemented willCommitWithAnimator /
        // contextMenuInteractionWillPresent /
        // contextMenuInteractionDidEnd — none of which
        // exist in the protocol, so UIKit never called
        // them and the card tap never fired, however the
        // timing inside was rearranged (Jack 2026-12-25,
        // fourth report: card tap has never opened the
        // album). Optional protocol methods with a wrong
        // name compile silently; that was the whole bug.
        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
            animator: UIContextMenuInteractionCommitAnimating
        ) {
            // .dismiss, not .pop: pop expands the preview
            // view controller itself, which is not the
            // album page. Do not fire here: setting
            // browseDestination while the menu is still
            // presented loses the push as it dismisses.
            // Fire in the animator completion, with
            // willEndFor as the second path to the same
            // guarded fire.
            animator.preferredCommitStyle = .dismiss
            let box = commitBox
            box?.pending = true
            animator.addCompletion {
                box?.fire()
            }
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willDisplayMenuFor configuration: UIContextMenuConfiguration,
            animator: UIContextMenuInteractionAnimating?
        ) {
            menuPresented = true
            onPressing?(false)
            if liftsCover, snapshot != nil {
                onLifted?(true)
            }
            applySongMenuDropSettle(animator: animator)
        }

        /// Song menu drop settle (Jack 2026-12-25 video):
        /// Apple Music's long-press menu does not just
        /// pop in — card and menu overshoot upward as
        /// they appear, then fall back down and settle
        /// into place. The system entrance alone pops
        /// here (the targeted preview is only the row's
        /// cover), so add that fall explicitly: an
        /// additive spring on transform.translation.y
        /// from -18 to 0 on the preview card and on the
        /// menu surface beside it. Additive, so it
        /// composes with UIKit's own entrance animation
        /// instead of replacing its transform; the
        /// dimming background is full-screen and is
        /// left alone. Song rows only — album/playlist
        /// cards keep their entrance as-is.
        private func applySongMenuDropSettle(
            animator: UIContextMenuInteractionAnimating?
        ) {
            guard spec?.liftsSongCover == true,
                  spec?.isCollectionCard != true,
                  let previewView = animator?.previewViewController?.view
            else { return }
            var surfaces: [UIView] = [previewView]
            // The menu surface is a sibling of the
            // preview container at some level of the
            // context-menu window: card-sized, not the
            // full-screen dimming view. Collect those
            // siblings on the way up; if none match,
            // the card alone still drops.
            if let window = previewView.window,
               window !== touchView?.window {
                var ancestor = previewView
                while let parent = ancestor.superview,
                      !(parent is UIWindow) {
                    for sibling in parent.subviews
                    where sibling !== ancestor {
                        let frame = sibling.frame
                        if frame.width >= 180, frame.width <= 440,
                           frame.height >= 44,
                           frame.height < window.bounds.height * 0.9 {
                            surfaces.append(sibling)
                        }
                    }
                    ancestor = parent
                }
            }
            for surface in surfaces {
                surface.layer.removeAnimation(
                    forKey: "alohaSongMenuDropSettle")
                let drop = CASpringAnimation(
                    keyPath: "transform.translation.y")
                drop.fromValue = -18
                drop.toValue = 0
                drop.isAdditive = true
                drop.mass = 1
                drop.stiffness = 170
                drop.damping = 21
                drop.initialVelocity = 0
                drop.duration = drop.settlingDuration
                drop.fillMode = .backwards
                surface.layer.add(drop,
                                  forKey: "alohaSongMenuDropSettle")
            }
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willEndFor configuration: UIContextMenuConfiguration,
            animator: UIContextMenuInteractionAnimating?
        ) {
            // Restore the card's own cover the moment
            // dismissal begins: the returning cover is
            // the same pixels landing on the original,
            // so there is no flash — while waiting for
            // the animator completion (plus a 0.9s
            // fallback) left the masked blank hole on
            // screen after the menu had already
            // retracted (Jack 2026-12-25 video). The
            // cached targeted preview stays for
            // previewForDismissing, whichever order
            // UIKit asks in; the next configuration
            // clears it.
            onLifted?(false)
            // willEndFor only says the menu is about to
            // end. Fire from the dismissal animator's
            // completion, when the menu is actually
            // gone and the album push lands on an
            // unobstructed navigation stack; the delayed
            // fallback covers a nil/interrupted animator.
            // The box's guard keeps it to one navigation
            // whichever path lands first, and a plain
            // cancel (pending false) never fires.
            let box = commitBox
            animator?.addCompletion {
                box?.fire()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                box?.fire()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.menuPresented = false
            }
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            previewForHighlightingMenuWith configuration: UIContextMenuConfiguration
        ) -> UITargetedPreview? {
            let preview = targetedPreview()
            activeTargetedPreview = preview
            return preview
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            previewForDismissingMenuWith configuration: UIContextMenuConfiguration
        ) -> UITargetedPreview? {
            // The same instance the highlight used, so
            // the card morphs back into the cover it
            // came from. Rebuilding here (the old code)
            // also re-added the snapshot view to the
            // overlay after UIKit had taken it into its
            // own container, killing the return morph
            // and leaving the masked blank behind
            // (Jack 2026-12-25 video).
            activeTargetedPreview ?? targetedPreview()
        }

        private func captureSnapshot() {
            guard let view = touchView, let window = view.window,
                  view.bounds.width > 1, view.bounds.height > 1 else {
                snapshot = nil
                return
            }
            if spec?.liftsCoverOnly == true {
                sourceRect = CGRect(
                    x: 0, y: 0, width: view.bounds.width,
                    height: min(view.bounds.width, view.bounds.height))
            } else if spec?.liftsSongCover == true,
                      let coverRect = validSongCoverRect {
                sourceRect = coverRect
            } else {
                sourceRect = view.bounds
            }
            let rect = view.convert(sourceRect, to: window)
            let renderer = UIGraphicsImageRenderer(size: rect.size)
            snapshot = renderer.image { _ in
                window.drawHierarchy(
                    in: CGRect(origin: CGPoint(x: -rect.minX, y: -rect.minY),
                               size: window.bounds.size),
                    afterScreenUpdates: false)
            }
        }

        private func targetedPreview() -> UITargetedPreview? {
            guard let view = touchView, let snapshot else { return nil }
            // The proven portion-highlight form (WebKit,
            // Chromium's web_menu_runner_ios): the
            // preview view is a detached snapshot of
            // just the portion — here the cover, or the
            // whole row when no cover rect was measured
            // — never added to the hierarchy, and the
            // UIPreviewTarget anchors its centre at the
            // portion's centre inside the source view.
            // UIKit then lifts that snapshot and morphs
            // it into the preview card, and back on
            // dismissal. Installing the snapshot inside
            // the overlay at the source rect and also
            // anchoring by target centre (the old code)
            // double-anchored it: no visible cover
            // transition, the card just faded in while
            // the masked original sat blank (Jack
            // 2026-12-25 video).
            let imageView = UIImageView(image: snapshot)
            imageView.frame = CGRect(origin: .zero, size: sourceRect.size)
            imageView.contentMode = .scaleToFill
            imageView.isUserInteractionEnabled = false
            let parameters = UIPreviewParameters()
            parameters.backgroundColor = .clear
            // Card cover radius: 22 on the 178/featured
            // cards, width x 0.12 on the 148 card
            // (AlohaPluginPlaylistCard.radius); song-row
            // covers are radius 6 (dense/detail/host rows).
            let radius: CGFloat = spec?.liftsCoverOnly == true
                ? min(22, max(12, sourceRect.width * 0.1236))
                : liftsCover ? 6 : 12
            parameters.visiblePath = UIBezierPath(
                roundedRect: imageView.bounds, cornerRadius: radius)
            let target = UIPreviewTarget(
                container: view,
                center: CGPoint(x: sourceRect.midX, y: sourceRect.midY))
            return UITargetedPreview(view: imageView,
                                     parameters: parameters,
                                     target: target)
        }

        private func makeMenu() -> UIMenu? {
            guard let spec else { return nil }
            // Apple Music concise form (Jack 2026-12-25):
            // cache/share as the top medium tile pair, then
            // plain icon rows; a tile group is an inline
            // submenu with preferredElementSize .medium,
            // which is what lays the pair side by side.
            var groups: [(tiles: Bool, elements: [UIMenuElement])] = [(false, [])]
            for entry in spec.entries {
                switch entry.kind {
                case .divider:
                    groups.append((false, []))
                case .action:
                    let handler = entry.handler
                    let action = UIAction(
                        title: entry.title,
                        subtitle: entry.subtitle,
                        image: entry.image.flatMap {
                            UIImage(systemName: $0)
                        },
                        attributes: entry.destructive ? .destructive : []
                    ) { _ in handler?() }
                    append(action, tile: entry.tile, to: &groups)
                case .share:
                    guard let url = entry.shareURL else { continue }
                    let action = UIAction(
                        title: L.string("coda.share"),
                        image: UIImage(systemName: "square.and.arrow.up")
                    ) { [weak self] _ in self?.share(url) }
                    append(action, tile: entry.tile, to: &groups)
                }
            }
            let children = groups.filter { !$0.elements.isEmpty }.map { group in
                let menu = UIMenu(title: "", options: .displayInline,
                                  children: group.elements)
                if group.tiles { menu.preferredElementSize = .medium }
                return menu
            }
            return UIMenu(title: "", children: children)
        }

        private func append(
            _ element: UIMenuElement, tile: Bool,
            to groups: inout [(tiles: Bool, elements: [UIMenuElement])]
        ) {
            if groups[groups.count - 1].elements.isEmpty {
                groups[groups.count - 1].tiles = tile
            } else if groups[groups.count - 1].tiles != tile {
                groups.append((tile, []))
            }
            groups[groups.count - 1].elements.append(element)
        }

        private func share(_ url: URL) {
            guard let view = touchView, let window = view.window,
                  var top = window.rootViewController else { return }
            while let presented = top.presentedViewController {
                top = presented
            }
            let activity = UIActivityViewController(
                activityItems: [url], applicationActivities: nil)
            activity.popoverPresentationController?.sourceView = view
            activity.popoverPresentationController?.sourceRect = view.bounds
            top.present(activity, animated: true)
        }
    }
}

/// The tab stack a card/row actually sits in, tagged
/// by alohaBrowseDestinations at each stack root, and
/// the latch that tells the view model that stack is
/// the showing one. The owner gate (batchHD) read the
/// showing stack from selection/slots changes in the
/// app root; a folded 探索/推荐 page can keep showing
/// in More's stack after a fold changes slots (or the
/// launch page opens folded), so the latched owner
/// named a stack that was not showing, the root
/// destination never presented, and every later cover
/// tap appended to the same poisoned stack — all
/// covers on 探索/推荐 dead (Jack 2026-12-26).
/// The tapped card knows its own stack; it latches
/// that, not a selection-derived guess.
private struct AlohaBrowseStackIDKey: EnvironmentKey {
    static let defaultValue = "plugin"
}
private struct AlohaNoteBrowseStackKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}
extension EnvironmentValues {
    var alohaBrowseStackID: String {
        get { self[AlohaBrowseStackIDKey.self] }
        set { self[AlohaBrowseStackIDKey.self] = newValue }
    }
    var alohaNoteBrowseStack: ((String) -> Void)? {
        get { self[AlohaNoteBrowseStackKey.self] }
        set { self[AlohaNoteBrowseStackKey.self] = newValue }
    }
}

/// Song-row long press with the Apple preview card.
/// `spec` nil keeps the plain SwiftUI context menu
/// (`fallback`), as 默认 style's Yingxia menus do.
struct AlohaSongMenuModifier: ViewModifier {
    static let coverSpace = "alohaSongMenuCover"
    let spec: AlohaSongMenuSpec?
    let primary: () -> Void
    var fallback: AnyView? = nil
    @State private var pressing = false
    @State private var lifted = false
    @State private var coverRect: CGRect?
    @Environment(\.alohaBrowseStackID) private var browseStackID
    @Environment(\.alohaNoteBrowseStack) private var noteBrowseStack

    func body(content: Content) -> some View {
        if let spec {
            content
                .coordinateSpace(name: Self.coverSpace)
                .onPreferenceChange(AlohaLiftCoverRectKey.self) {
                    coverRect = $0
                }
                // While the cover is lifted into the
                // preview card, cut the row's/card's own
                // cover out of it — collection cards the
                // top width-square plus its shadow's
                // reach, song rows the measured cover
                // rect; title and subtitle stay. Masked
                // only while the menu is up (willDisplay
                // to willEnd), never before the lift or
                // after the retract (onLifted).
                .mask {
                    if lifted, spec.liftsCoverOnly || coverRect != nil {
                        GeometryReader { geo in
                            ZStack {
                                Rectangle()
                                if spec.liftsCoverOnly {
                                    RoundedRectangle(
                                        cornerRadius: min(22, max(12, geo.size.width * 0.1236)),
                                        style: .continuous)
                                        .frame(width: geo.size.width,
                                               height: geo.size.width + 6)
                                        .position(x: geo.size.width / 2,
                                                  y: (geo.size.width + 6) / 2)
                                        .blendMode(.destinationOut)
                                } else if let coverRect {
                                    RoundedRectangle(
                                        cornerRadius: 6, style: .continuous)
                                        .frame(width: coverRect.width + 1,
                                               height: coverRect.height + 1)
                                        .position(x: coverRect.midX,
                                                  y: coverRect.midY)
                                        .blendMode(.destinationOut)
                                }
                            }
                            .compositingGroup()
                        }
                    } else {
                        Rectangle()
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(pressing ? 0.08 : 0))
                        .allowsHitTesting(false)
                }
                .overlay {
                    AlohaSongMenuOverlay(spec: spec, coverRect: coverRect,
                                         primary: {
                                             noteBrowseStack?(browseStackID)
                                             primary()
                                         },
                                         onTouchDown: {
                                             noteBrowseStack?(browseStackID)
                                         },
                                         pressing: $pressing,
                                         lifted: $lifted)
                }
        } else if let fallback {
            content.contextMenu { fallback }
        } else {
            content
        }
    }
}

extension View {
    func alohaSongMenu(spec: AlohaSongMenuSpec?,
                       primary: @escaping () -> Void,
                       fallback: AnyView? = nil) -> some View {
        modifier(AlohaSongMenuModifier(spec: spec, primary: primary,
                                       fallback: fallback))
    }
}

/// Song long-press menu, whole-page port of Coda TrackRow
/// `contextMenuItems` (TrackList.swift:545-622, attached at
/// :288 on every MusicTrackPanel row — 推荐 songs
/// AggregateHomeView.swift:386-390, 探索 chart songs
/// HomeView.swift:564, 探索 search songs SearchView.swift:
/// 723,750-756). Order: 播放 / 下载 / 下一首播放 / Divider /
/// 收藏… / Divider / 查看专辑 / 查看歌手：… (≤3) / Divider /
/// 复制链接 / 分享. Superseded 2026-12-25 by Jack's Apple
/// Music concise form (see spec): 缓存…/分享 tiles,
/// 添加到歌单 / 查看专辑 / 查看歌手 icon rows, no 播放 /
/// 下一首播放 / 复制链接.
/// Aloha wording: 下载 is 缓存 (Jack), so Coda's 下载…
/// (MeteredDownloadCenter.chooseSource) reads 缓存… and
/// opens the download source picker
/// (AlohaDownloadSourcePicker, DownloadSourcePicker.swift
/// whole page).
/// Gaps stated: Coda's QQ-only 歌曲相关内容 (:553-555) has
/// no Aloha page; 从云盘/歌单中删除 (:565-580) only exist
/// on those pages, not 推荐/探索; 减少推荐 is macOS-only
/// (:582-600).

/// Opens a plugin song's album/EP when the song carries
/// no album id (artist-page hot songs, Jack 2026-12-25:
/// card tap did nothing). The old path went straight to
/// the host QQ/NetEase lookup, which silently returns
/// when no channel is available or nothing matches.
/// Ask the song's own platform first — exact album title
/// (a trailing " - Single"/" - EP" stripped for the
/// search, both spellings accepted), artist checked
/// when the result names one — then the host lookup.
@MainActor
func alohaOpenPluginAlbum(song: AlohaPluginSong,
                          current: AlohaCoverFlowShortcut,
                          viewModel: AlohaViewModel) async {
    let raw = song.album.trimmingCharacters(in: .whitespaces)
    guard !raw.isEmpty else { return }
    var titles = [raw]
    for suffix in [" - Single", " - EP", " - single", " - ep"]
    where raw.hasSuffix(suffix) {
        titles.append(String(raw.dropLast(suffix.count)))
    }
    if let platform = AlohaPluginManager.shared.browsingPlatforms
        .first(where: { $0.provider == song.provider }),
       platform.has("search@1", "searchAlbums") {
        for title in titles {
            let albums = (try? await platform.searchAlbums(
                keyword: title, limit: 10)) ?? []
            let exact = albums.filter {
                titles.contains($0.title.trimmingCharacters(in: .whitespaces))
            }
            let artist = song.artists
                .components(separatedBy: " / ").first ?? ""
            let match = exact.first {
                artist.isEmpty || $0.artistName.isEmpty
                    || $0.artistName.contains(artist)
                    || artist.contains($0.artistName)
            } ?? exact.first
            if let match {
                viewModel.browseDestination = .album(
                    match, provider: song.provider, current: current)
                return
            }
        }
    }
    await viewModel.openAlbum(for: song.playlistTrack)
}

struct AlohaPluginSongMenu: View {
    let song: AlohaPluginSong
    let songs: [AlohaPluginSong]
    let index: Int
    let title: String
    @ObservedObject var viewModel: AlohaViewModel
    var current: AlohaCoverFlowShortcut = .recommend

    private var album: AlohaPluginAlbum? {
        guard let value = song.data[AlohaPluginModels.albumKey],
              let id = value["id"]?.string, !id.isEmpty else { return nil }
        return AlohaPluginAlbum(
            id: id, title: value["name"]?.string ?? song.album,
            artistName: song.artists, coverURL: song.coverURL,
            trackCount: nil, releaseType: nil, releaseDateMS: nil,
            provider: song.provider)
    }

    private var artists: [AlohaPluginArtist] {
        (song.data[AlohaPluginModels.artistsKey]?.array ?? []).compactMap { credit in
            guard let id = credit["id"]?.string, !id.isEmpty,
                  let name = credit["name"]?.string, !name.isEmpty else { return nil }
            return AlohaPluginArtist(id: id, name: name, coverURL: nil,
                                     provider: song.provider)
        }.prefix(3).map { $0 }
    }

    /// Coda `musicShareURL` (Track.swift:199-207) via Aloha's
    /// own share-URL builder (NowPlayingView.swift:2499, NowPlayingMoreMenu).
    private var shareURL: URL? { alohaPluginShareURL(song) }

    var spec: AlohaSongMenuSpec {
        // Apple Music concise form (Jack 2026-12-25): no
        // 播放 / 下一首播放 / 复制链接 rows (tap plays);
        // 缓存… and 分享 are the top tile pair, then
        // 添加到歌单 / 前往专辑 / 查看歌手 plain rows.
        var entries: [AlohaSongMenuEntry] = [
            .action(title: L.string("collection.download") + "…",
                    image: "arrow.down.circle", destructive: false,
                    tile: true) {
                AlohaPluginSongRegistry.shared.remember([song])
                viewModel.downloadSourceTrack = song.playlistTrack
            },
        ]
        if let shareURL { entries.append(.share(shareURL, tile: true)) }
        entries += [
            .divider,
            .action(title: L.string("search.addToPlaylist"),
                    image: "text.badge.plus", destructive: false) {
                AlohaPluginSongRegistry.shared.remember([song])
                viewModel.addToPlaylistTrack = song.playlistTrack
            },
            .divider,
        ]
        // Buttons setting browseDestination, as before:
        // NavigationLink rows are dropped inside a
        // contextMenu (Jack 2026-12-22); Coda's rows call
        // openDestination (TrackList.swift:600-608).
        var openAlbum: (() -> Void)?
        if let album {
            openAlbum = {
                viewModel.browseDestination = .album(
                    album, provider: song.provider, current: current)
            }
        } else if !song.album.isEmpty {
            openAlbum = { Task { await alohaOpenPluginAlbum(
                song: song, current: current, viewModel: viewModel) } }
        }
        if let openAlbum {
            entries.append(.action(
                title: L.string("collection.viewAlbum"),
                subtitle: (album?.title ?? song.album).isEmpty
                    ? nil
                    : AlohaContentText.display(album?.title ?? song.album),
                image: "opticaldisc", destructive: false,
                handler: openAlbum))
        }
        if artists.isEmpty {
            for name in song.artists.components(separatedBy: " / ")
                .filter({ !$0.isEmpty }).prefix(3) {
                entries.append(.action(
                    title: String(format: L.string("coda.songMenu.viewArtist"),
                                  AlohaContentText.display(name)),
                    image: "music.mic", destructive: false) {
                    viewModel.artistDestination = name
                })
            }
        } else {
            for artist in artists {
                entries.append(.action(
                    title: String(format: L.string("coda.songMenu.viewArtist"),
                                  AlohaContentText.display(artist.name)),
                    image: "music.mic", destructive: false) {
                    viewModel.browseDestination = .artist(
                        artist, provider: song.provider)
                })
            }
        }
        let settings = viewModel.settingsStore.settings
        return AlohaSongMenuSpec(
            coverURL: song.coverURL, title: song.title,
            artist: song.artists, album: album?.title ?? song.album,
            openAlbum: openAlbum, entries: entries,
            panel: settings.themePanel, accent: settings.themeAccent,
            scheme: settings.customScheme, liftsSongCover: true)
    }

    var body: some View { AlohaSongMenuItemsView(entries: spec.entries) }
}

/// The same Coda song menu (TrackList.swift:545-622) over a
/// host `PlaylistTrack` — 专辑/歌单 detail, 收藏, 最近播放,
/// 歌手, 我的歌单, 音乐库已下载 and 听歌报告 rows in 沉浸
/// style, which kept the
/// Yingxia icon menu (like / enqueue / MV / download-last)
/// while the page around them was Coda (Jack 2026-12-22:
/// 探索页还有音乐页、专辑页歌单页一起对齐). Apple Music
/// concise form since 2026-12-25 (Jack), as the plugin
/// menu; destructive removes keep their position after
/// 添加到歌单. 默认 style keeps the Yingxia menus untouched.
/// Gaps stated: 查看歌手 opens Aloha's host artist page by
/// name (host tracks carry no artist id); 查看专辑 shows
/// when the track names an album, as Coda shows it when
/// `track.album.id != 0`.
struct AlohaHostSongMenu: View {
    let track: PlaylistTrack
    @ObservedObject var viewModel: AlohaViewModel
    let play: () -> Void
    var removeFromHistory: (() -> Void)? = nil
    var removeFromPlaylist: (() -> Void)? = nil
    /// 沉浸已下载 rows: Coda's second row is 移除下载
    /// (TrackDownloadActions complete state,
    /// DownloadedMusicView.swift:405-408), not 下载…;
    /// export is Aloha's existing finished-file action,
    /// kept as its own row so unifying the menu drops no
    /// function (Coda has no export row).
    var removeDownload: (() -> Void)? = nil
    var export: (() -> Void)? = nil

    private var shareURL: URL? { NowPlayingMoreMenu.shareURL(for: track) }

    var spec: AlohaSongMenuSpec {
        // Apple Music concise form, as the plugin menu
        // (Jack 2026-12-25): 缓存…/移除下载 + 分享 tiles,
        // no 播放 / 下一首播放 / 复制链接.
        var entries: [AlohaSongMenuEntry] = []
        if let removeDownload {
            entries.append(.action(title: L.string("coda.menu.removeDownload"),
                                   image: "trash", destructive: true,
                                   tile: true, handler: removeDownload))
        } else {
            entries.append(.action(title: L.string("collection.download") + "…",
                                   image: "arrow.down.circle",
                                   destructive: false, tile: true) {
                viewModel.downloadSourceTrack = track
            })
        }
        if let shareURL { entries.append(.share(shareURL, tile: true)) }
        entries += [
            .divider,
            .action(title: L.string("search.addToPlaylist"),
                    image: "text.badge.plus", destructive: false) {
                viewModel.addToPlaylistTrack = track
            },
        ]
        if let removeFromHistory {
            entries.append(.action(title: L.string("history.removeFromHistory"),
                                   image: "minus.circle",
                                   destructive: true, handler: removeFromHistory))
        }
        if let removeFromPlaylist {
            entries.append(.action(title: L.string("tracklist.removeFromPlaylist"),
                                   image: "minus.circle",
                                   destructive: true, handler: removeFromPlaylist))
        }
        entries.append(.divider)
        var openAlbum: (() -> Void)?
        if MusicAlbumLookup.canLook(track) || !(track.album ?? "").isEmpty {
            openAlbum = { Task { await viewModel.openAlbum(for: track) } }
            entries.append(.action(
                title: L.string("collection.viewAlbum"),
                subtitle: (track.album ?? "").isEmpty
                    ? nil : AlohaContentText.display(track.album ?? ""),
                image: "opticaldisc", destructive: false,
                handler: openAlbum!))
        }
        if let artist = track.displayArtist {
            entries.append(.action(
                title: String(format: L.string("coda.songMenu.viewArtist"),
                              AlohaContentText.display(artist)),
                image: "music.mic", destructive: false) {
                viewModel.artistDestination = artist
            })
        }
        if let export {
            entries.append(.divider)
            entries.append(.action(title: L.string("downloads.export"),
                                   image: "arrow.up.doc",
                                   destructive: false, handler: export))
        }
        let settings = viewModel.settingsStore.settings
        return AlohaSongMenuSpec(
            coverURL: track.coverURL, title: track.title,
            artist: track.displayArtist ?? "", album: track.album ?? "",
            openAlbum: openAlbum, entries: entries,
            panel: settings.themePanel, accent: settings.themeAccent,
            scheme: settings.customScheme, liftsSongCover: true)
    }

    var body: some View { AlohaSongMenuItemsView(entries: spec.entries) }
}

/// Album/playlist cover-card long-press menu, Apple Music
/// form (Jack 2026-12-25 screenshot): preview card (cover,
/// title, creator/artist, chevron — tapping it opens the
/// page), top tile pair 添加到资料库 / 分享, then 播放 /
/// 随机播放 plain icon rows. Same preview card, tile
/// rendering and commit timing as the song menu above
/// (AlohaSongMenuSpec / AlohaSongMenuOverlay), so the two
/// menus cannot drift. Actions are the existing ones:
/// 添加到资料库 is the detail page star's mutation
/// (mutations@1 subscribePlaylist/subscribeAlbum,
/// toggleSaved), 播放/随机播放 fetch the detail songs
/// (catalog@1 getPlaylistDetail/getAlbumDetail) and play
/// them as the detail page's play/shuffle buttons do.
/// A tile with no action behind it is omitted, never dead:
/// signed-out / unsupported platforms get no 添加到资料库,
/// providers with no known share URL get no 分享.
/// MainActor, as the song-menu spec builders are by
/// living in Views: every spec reads the @MainActor
/// viewModel / platform (settings, browseDestination,
/// isSignedIn, descriptor) and its handler closures
/// mutate them. Nonisolated, this was Build 583 red.
@MainActor
enum AlohaCollectionCardMenu {
    static func playlistSpec(
        _ playlist: AlohaPluginPlaylist, platform: AlohaScriptPlatform,
        viewModel: AlohaViewModel, current: AlohaCoverFlowShortcut,
        subtitle: String? = nil, open overrideOpen: (() -> Void)? = nil
    ) -> AlohaSongMenuSpec {
        let open = overrideOpen ?? {
            viewModel.browseDestination = .playlist(
                playlist, provider: platform.provider, current: current)
        }
        var entries: [AlohaSongMenuEntry] = []
        if canSave(playlist, platform: platform) {
            let subscribed = playlist.isSubscribed == true
            entries.append(.action(
                title: L.string(subscribed ? "coda.unfavoritePlaylist"
                                           : "coda.addToLibrary"),
                image: subscribed ? "checkmark.circle.fill" : "plus.circle.fill",
                destructive: false, tile: true) {
                save(playlist: playlist, album: nil, platform: platform,
                     target: !subscribed)
            })
        }
        if let url = shareURL(provider: playlist.provider, id: playlist.id,
                              album: false) {
            entries.append(.share(url, tile: true))
        }
        entries += playEntries(title: playlist.title, viewModel: viewModel) {
            try await platform.playlistSongs(playlist)
        }
        let settings = viewModel.settingsStore.settings
        return AlohaSongMenuSpec(
            coverURL: playlist.coverURL, title: playlist.title,
            artist: subtitle
                ?? playlist.data[AlohaPluginModels.creatorNameKey]?.string
                ?? platform.descriptor.name,
            album: "", openAlbum: open, entries: entries,
            panel: settings.themePanel, accent: settings.themeAccent,
            scheme: settings.customScheme, liftsCoverOnly: true,
            isCollectionCard: true)
    }

    static func albumSpec(
        _ album: AlohaPluginAlbum, platform: AlohaScriptPlatform,
        viewModel: AlohaViewModel, current: AlohaCoverFlowShortcut
    ) -> AlohaSongMenuSpec {
        let open = {
            viewModel.browseDestination = .album(
                album, provider: platform.provider, current: current)
        }
        var entries: [AlohaSongMenuEntry] = []
        if platform.isSignedIn,
           platform.descriptor.supports("collectionAlbums") {
            entries.append(.action(
                title: L.string("coda.addToLibrary"),
                image: "plus.circle.fill",
                destructive: false, tile: true) {
                save(playlist: nil, album: album, platform: platform,
                     target: true)
            })
        }
        if let url = shareURL(provider: album.provider, id: album.id,
                              album: true) {
            entries.append(.share(url, tile: true))
        }
        entries += playEntries(title: album.title, viewModel: viewModel) {
            try await platform.albumSongs(album)
        }
        let settings = viewModel.settingsStore.settings
        return AlohaSongMenuSpec(
            coverURL: album.coverURL, title: album.title,
            artist: album.artistName, album: "", openAlbum: open,
            entries: entries, panel: settings.themePanel,
            accent: settings.themeAccent, scheme: settings.customScheme,
            liftsCoverOnly: true, isCollectionCard: true)
    }

    /// Host QQ/NetEase collection card (音乐 page shelves /
    /// grid): 添加到资料库 is the card's existing like
    /// toggle, 播放/随机播放 read the collection the way
    /// its page does (channel plugin detail, else the host
    /// catalog source). Rendered through SwiftUI
    /// contextMenu(preview:) at the call site — the host
    /// card's tap is a value NavigationLink with no
    /// destination setter to forward an overlay tap to, so
    /// the preview card itself is not tappable there.
    static func hostSpec(
        _ collection: MusicCollection, viewModel: AlohaViewModel,
        liked: Bool, onToggleLike: @escaping (MusicCollection) -> Void
    ) -> AlohaSongMenuSpec {
        var entries: [AlohaSongMenuEntry] = [
            .action(title: L.string(liked ? "coda.unfavoritePlaylist"
                                           : "coda.addToLibrary"),
                    image: liked ? "checkmark.circle.fill" : "plus.circle.fill",
                    destructive: false, tile: true) {
                onToggleLike(collection)
            },
        ]
        if let url = shareURL(provider: collection.platform.rawValue,
                              id: collection.collectionID,
                              album: collection.kind == .album) {
            entries.append(.share(url, tile: true))
        }
        entries.append(.divider)
        entries.append(.action(title: L.string("player.play"),
                               image: "play.fill", destructive: false) {
            playHost(collection, shuffled: false, viewModel: viewModel)
        })
        entries.append(.action(title: L.string("collection.shuffle"),
                               image: "shuffle", destructive: false) {
            playHost(collection, shuffled: true, viewModel: viewModel)
        })
        let settings = viewModel.settingsStore.settings
        return AlohaSongMenuSpec(
            coverURL: collection.artworkURLString.flatMap(URL.init(string:)),
            title: collection.title,
            artist: collection.subtitle
                ?? L.platformName(collection.platform),
            album: "", openAlbum: nil, entries: entries,
            panel: settings.themePanel, accent: settings.themeAccent,
            scheme: settings.customScheme, isCollectionCard: true)
    }

    private static func playEntries(
        title: String, viewModel: AlohaViewModel,
        fetch: @escaping () async throws -> [AlohaPluginSong]
    ) -> [AlohaSongMenuEntry] {
        func play(shuffled: Bool) {
            Task { @MainActor in
                do {
                    let songs = try await fetch()
                    guard !songs.isEmpty else {
                        AlohaPluginToastCenter.shared.show(
                            L.string("coda.noSongs"))
                        return
                    }
                    alohaPlayPluginSongs(
                        shuffled ? songs.shuffled() : songs, at: 0,
                        title: title, viewModel: viewModel)
                } catch {
                    AlohaPluginToastCenter.shared.show(
                        error.localizedDescription)
                }
            }
        }
        return [
            .divider,
            .action(title: L.string("player.play"), image: "play.fill",
                    destructive: false) { play(shuffled: false) },
            .action(title: L.string("collection.shuffle"), image: "shuffle",
                    destructive: false) { play(shuffled: true) },
        ]
    }

    private static func playHost(
        _ collection: MusicCollection, shuffled: Bool,
        viewModel: AlohaViewModel
    ) {
        Task { @MainActor in
            var tracks: [PlaylistTrack] = []
            if let plugin = AlohaChannelPlugin.platform(
                collection.platform.rawValue) {
                if collection.kind == .playlist {
                    tracks = (try? await AlohaChannelPlugin.playlistTracks(
                        collection.platform.rawValue,
                        playlistId: collection.collectionID).tracks) ?? []
                } else {
                    let album = AlohaPluginAlbum(
                        id: collection.collectionID, title: collection.title,
                        artistName: collection.subtitle ?? "",
                        coverURL: collection.artworkURLString
                            .flatMap(URL.init(string:)),
                        trackCount: collection.trackCount, releaseType: nil,
                        releaseDateMS: nil,
                        provider: AlohaChannelPlugin.providerID(
                            collection.platform.rawValue))
                    let songs = (try? await plugin.albumSongs(album)) ?? []
                    AlohaPluginSongRegistry.shared.remember(songs)
                    tracks = songs.map(\.playlistTrack)
                }
            }
            if tracks.isEmpty,
               let source = AlohaChannelPlugin.hostCollectionSource(
                   collection.platform) {
                tracks = (try? await source.tracks(of: collection)) ?? []
            }
            guard !tracks.isEmpty else {
                AlohaPluginToastCenter.shared.show(L.string("coda.noSongs"))
                return
            }
            let playlist = SavedPlaylist(
                playlistId: "collection-\(collection.id)",
                title: collection.title, sourceInput: "",
                isComplete: true,
                tracks: shuffled ? tracks.shuffled() : tracks,
                source: tracks.first?.source)
            viewModel.player.play(playlist: playlist, at: 0,
                                  collection: collection)
        }
    }

    /// The detail page's canSubscribePlaylist gates
    /// (PlaylistDetailView.swift:421-424 shape): signed in,
    /// playlistSubscriptions, not own / chart / fixed /
    /// liked.
    private static func canSave(
        _ playlist: AlohaPluginPlaylist, platform: AlohaScriptPlatform
    ) -> Bool {
        guard platform.isSignedIn,
              platform.descriptor.supports("playlistSubscriptions"),
              playlist.isOwned != true,
              playlist.data[AlohaPluginModels.kindKey] == nil,
              playlist.data[AlohaPluginModels.fixedKey]?.bool != true,
              playlist.data[AlohaPluginModels.likedKey]?.bool != true
        else { return false }
        if let owner = playlist.ownerID, !owner.isEmpty,
           owner == platform.activeUserID { return false }
        return true
    }

    private static func save(
        playlist: AlohaPluginPlaylist?, album: AlohaPluginAlbum?,
        platform: AlohaScriptPlatform, target: Bool
    ) {
        Task { @MainActor in
            do {
                if let playlist {
                    _ = try await platform.call(
                        "mutations@1", "subscribePlaylist",
                        AlohaPluginModels.json(playlist), .bool(target))
                } else if let album {
                    _ = try await platform.call(
                        "mutations@1", "subscribeAlbum",
                        AlohaPluginModels.json(album), .bool(target))
                    AlohaPluginToastCenter.shared.show(
                        L.string(target ? "coda.savedAlbum"
                                        : "coda.unsavedAlbum"))
                }
            } catch {
                AlohaPluginToastCenter.shared.show(
                    error.localizedDescription)
            }
        }
    }

    /// Collection share URL by provider, the song share
    /// builder's shape (alohaPluginShareURL): only
    /// providers whose public collection URL is known;
    /// the rest get no 分享 tile rather than a dead link.
    private static func shareURL(
        provider: String, id: String, album: Bool
    ) -> URL? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(
                  withAllowedCharacters: .alphanumerics
                      .union(CharacterSet(charactersIn: "-_")))
        else { return nil }
        switch provider {
        case "qq", "aloha-qq":
            return URL(string: album
                ? "https://y.qq.com/n/ryqq/albumDetail/\(encoded)"
                : "https://y.qq.com/n/ryqq/playlist/\(encoded)")
        case "netease", "aloha-netease":
            return URL(string: album
                ? "https://music.163.com/#/album?id=\(encoded)"
                : "https://music.163.com/#/playlist?id=\(encoded)")
        case "kuwo", "aloha-kuwo":
            return URL(string: album
                ? "https://www.kuwo.cn/album_detail/\(encoded)"
                : "https://www.kuwo.cn/playlist_detail/\(encoded)")
        case "apple", "aloha-apple":
            return URL(string: album
                ? "https://music.apple.com/us/album/\(encoded)"
                : "https://music.apple.com/us/playlist/\(encoded)")
        case "youtube":
            return album ? nil
                : URL(string: "https://www.youtube.com/playlist?list=\(encoded)")
        default:
            return nil
        }
    }
}

extension AlohaExploreAlbumHit {
    /// Card menu for plugin album hits; host/Apple hits
    /// keep their plain tap (no plugin actions behind
    /// them), so no spec and no overlay.
    @MainActor
    func cardMenuSpec(viewModel: AlohaViewModel) -> AlohaSongMenuSpec? {
        guard case .plugin(let hit) = self else { return nil }
        return AlohaCollectionCardMenu.albumSpec(
            hit.album, platform: hit.platform, viewModel: viewModel,
            current: .explore)
    }
}

extension AlohaExplorePlaylistHit {
    @MainActor
    func cardMenuSpec(viewModel: AlohaViewModel) -> AlohaSongMenuSpec? {
        guard case .plugin(let hit) = self else { return nil }
        return AlohaCollectionCardMenu.playlistSpec(
            hit.playlist, platform: hit.platform, viewModel: viewModel,
            current: .explore)
    }
}

/// The preview card alone, for SwiftUI contextMenu(preview:)
/// call sites (host cards) that cannot take the overlay.
struct AlohaCollectionPreviewCard: View {
    let spec: AlohaSongMenuSpec
    var body: some View {
        AlohaSongPreviewCard(
            spec: spec,
            size: AlohaSongPreviewCard.preferredSize(
                spec: spec, windowWidth: 402,
                traitCollection: .current))
    }
}

/// Plays a song list from an index (MusicCollectionView
/// `playTracks` shape); remembers the songs for the resolver.
@MainActor
func alohaPlayPluginSongs(_ songs: [AlohaPluginSong], at index: Int,
                          title: String, viewModel: AlohaViewModel) {
    guard songs.indices.contains(index) else { return }
    AlohaPluginSongRegistry.shared.remember(songs)
    let tracks = songs.map(\.playlistTrack)
    let playlist = SavedPlaylist(
        playlistId: "plugin-\(songs[index].provider)-\(title)",
        title: title, sourceInput: "", isComplete: true,
        tracks: tracks, source: .ext)
    viewModel.player.play(playlist: playlist, at: index)
}

// MARK: - 推荐 page (AggregateHomeView)

@MainActor
final class AlohaRecommendModel: ObservableObject {
    /// Shared, as Coda's AggregateHomeModel is: rotation
    /// rebuilds the tab container (tab-form switch), and a
    /// page-owned @StateObject took the loaded shelves with
    /// it, so 推荐 refreshed back to its home (Jack
    /// 2026-12-14). `load` already no-ops on the same key.
    static let shared = AlohaRecommendModel()
    struct PlatformHome: Identifiable {
        var platform: AlohaScriptPlatform
        var id: String { platform.provider }
        var daily: [AlohaPluginSong] = []
        var dailyError: String?
        /// 「根据你喜爱的歌曲推荐」 (AggregateHomeView.swift:269-272).
        var similar: [AlohaPluginSong] = []
        var radars: [AlohaRadarPlaylist] = []
        var contents: [String: AlohaHomeContent] = [:]
        var failedSlots: Set<String> = []
        var albums: [AlohaPluginAlbum] = []
        var artists: [AlohaPluginArtist] = []
        var isLoading = true
        /// Parts of the featured row that have answered once,
        /// successfully or not (Coda `settledParts`,
        /// AggregateHomeModel.swift:19-21): until daily/radars
        /// settle, their featured places are placeholders, so
        /// a cover card never takes a place a radar card then
        /// pushes it out of (Jack 2026-12-22: 专属精选混封面,
        /// pull-to-refresh to fix).
        var dailySettled = false
        var radarsSettled = false
    }

    @Published private(set) var homes: [PlatformHome] = []
    private var loadedKey = ""
    /// Load generation, Coda's gate ticket in Aloha shape
    /// (PanelRefreshGate `accepts`, AggregateHomeModel.swift:
    /// 100-115): homes are structs in an array written back by
    /// index, so a load still in flight when the next load
    /// rebuilds `homes` (platforms/sign-in settling at launch,
    /// pull-to-refresh) wrote its platform's shelves into
    /// whatever home then sat at that index — an Apple card
    /// wearing a QQ playlist's title and cover (Jack
    /// 2026-12-22 screenshot). Only the current generation
    /// may write.
    private var loadGeneration = 0

    private func isCurrent(_ index: Int, _ platform: AlohaScriptPlatform,
                           _ generation: Int) -> Bool {
        generation == loadGeneration && homes.indices.contains(index)
            && homes[index].platform === platform
    }
    /// HomeSongSuggestionsModel state kept across page loads
    /// (HomeSongRecommendationLists.swift:56-72): previous seed
    /// batch per account, and the 300s loadIfNeeded cache.
    private var previousSeeds: [String: Set<String>] = [:]
    private var similarCache: [String: (key: String, at: Date, songs: [AlohaPluginSong])] = [:]

    func load(platforms: [AlohaScriptPlatform], force: Bool = false) async {
        let key = platforms.map { $0.provider + ":" + ($0.isSignedIn ? "1" : "0") }.joined(separator: "|")
        guard force || key != loadedKey else { return }
        loadedKey = key
        loadGeneration += 1
        let generation = loadGeneration
        // Keep a same-provider, same-sign-in home's loaded
        // content across the rebuild (Coda's per-provider
        // home object persists, AggregateHomeModel.swift:
        // 5-13): blanking every home on each key change made
        // the featured row reshuffle its covers as platforms
        // answered again, and only a manual refresh settled
        // it. Account-specific parts reset with sign-in.
        let previous = homes
        homes = platforms.map { platform in
            if var kept = previous.first(where: {
                $0.platform.provider == platform.provider
                    && $0.platform.isSignedIn == platform.isSignedIn
            }) {
                kept.platform = platform
                kept.isLoading = true
                return kept
            }
            return PlatformHome(platform: platform)
        }
        await withTaskGroup(of: Void.self) { group in
            for index in homes.indices {
                group.addTask { @MainActor in
                    await self.loadHome(index, force: force, generation: generation)
                }
            }
        }
    }

    /// AggregateProviderHome.load (AggregateHomeModel.swift:
    /// 73-85): daily, shelves, radars, catalog in parallel;
    /// one failing part never holds the rest.
    private func loadHome(_ index: Int, force: Bool, generation: Int) async {
        let platform = homes[index].platform
        async let daily: Void = loadDaily(index, generation: generation)
        async let shelves: Void = loadShelves(index, force: force, generation: generation)
        async let similar: Void = loadSimilar(index, force: force, generation: generation)
        async let radars: Void = loadRadars(index, generation: generation)
        async let catalog: Void = loadCatalog(index, generation: generation)
        _ = await (daily, shelves, similar, radars, catalog)
        guard isCurrent(index, platform, generation) else { return }
        homes[index].isLoading = false
    }

    private func loadDaily(_ index: Int, generation: Int) async {
        let platform = homes[index].platform
        guard platform.isSignedIn, platform.descriptor.supports("dailySongs") else {
            if isCurrent(index, platform, generation) { homes[index].dailySettled = true }
            return
        }
        do {
            let songs = try await platform.dailySongs()
            guard isCurrent(index, platform, generation) else { return }
            homes[index].daily = songs
            homes[index].dailySettled = true
            AlohaPluginSongRegistry.shared.remember(songs)
        } catch {
            guard isCurrent(index, platform, generation) else { return }
            homes[index].dailyError = error.localizedDescription
            homes[index].dailySettled = true
        }
    }

    /// `loadSuggestions` + HomeSongSuggestionsModel.load
    /// (AggregateHomeModel.swift:197-207,
    /// HomeSongRecommendationLists.swift:64-145): signed-in
    /// platforms with personalizedSuggestions only; seeds are
    /// 3 liked songs avoiding the previous batch, each asked
    /// for 12 similar songs, round-robin merged to 36 with
    /// the liked songs themselves excluded. This section was
    /// skipped outright, so Aloha's 推荐 lacked
    /// 「根据你喜爱的歌曲推荐」 that Coda shows first among
    /// the song sections (Jack 2026-12-14 screenshot).
    private func loadSimilar(_ index: Int, force: Bool, generation: Int) async {
        let platform = homes[index].platform
        guard platform.isSignedIn,
              platform.descriptor.supports("personalizedSuggestions") else { return }
        let userID = platform.activeUserID
        let accountKey = platform.provider + ":" + userID
        guard let liked = try? await platform.likedSongs(), !liked.isEmpty else { return }
        let likedIDs = liked.map(\.id)
        let cacheKey = accountKey + "|" + likedIDs.sorted().joined(separator: ",")
        if !force, let cached = similarCache[accountKey], cached.key == cacheKey,
           Date().timeIntervalSince(cached.at) < 300 {
            guard isCurrent(index, platform, generation) else { return }
            homes[index].similar = cached.songs
            return
        }
        // HomeSongSuggestionSelection.seeds (:8-13): unique,
        // unused first, limit 3.
        let previous = previousSeeds[accountKey] ?? []
        var seen = Set<String>()
        let candidates = liked.shuffled().filter { seen.insert($0.id).inserted }
        let seeds = Array((candidates.filter { !previous.contains($0.id) }
            + candidates.filter { previous.contains($0.id) }).prefix(3))
        let groups = await withTaskGroup(of: (Int, [AlohaPluginSong]?).self) { group in
            for (offset, seed) in seeds.enumerated() {
                group.addTask { @MainActor in
                    (offset, try? await platform.similarSongs(seed, limit: 12))
                }
            }
            var results: [Int: [AlohaPluginSong]] = [:]
            for await (offset, songs) in group {
                if let songs { results[offset] = songs }
            }
            return seeds.indices.compactMap { results[$0] }
        }
        guard isCurrent(index, platform, generation),
              platform.activeUserID == userID
        else { return }
        let failed = groups.isEmpty
        if !failed { previousSeeds[accountKey] = Set(seeds.map(\.id)) }
        // HomeSongSuggestionSelection.select (:15-27):
        // round-robin, excluding liked, limit 36.
        var excluded = Set(likedIDs)
        var songs: [AlohaPluginSong] = []
        for row in 0..<(groups.map(\.count).max() ?? 0) {
            for group in groups where group.indices.contains(row) {
                if excluded.insert(group[row].id).inserted { songs.append(group[row]) }
                if songs.count == 36 { break }
            }
            if songs.count == 36 { break }
        }
        homes[index].similar = songs
        AlohaPluginSongRegistry.shared.remember(songs)
        if !failed { similarCache[accountKey] = (cacheKey, Date(), songs) }
    }

    /// HomeDiscoveryModel.load fallback shape
    /// (HomeDiscoveryModel.swift:42-103): server feed first,
    /// then playlists/trending/regional fallbacks.
    private func loadShelves(_ index: Int, force: Bool, generation: Int) async {
        let platform = homes[index].platform
        let slots = platform.homeBlocks.map(\.slot)
        guard !slots.isEmpty else { return }
        let server = (try? await platform.homeFeed(refresh: force)) ?? [:]
        guard isCurrent(index, platform, generation) else { return }
        for slot in slots {
            if let fresh = server[slot] { homes[index].contents[slot] = fresh }
        }
        await withTaskGroup(of: (String, AlohaHomeContent?).self) { group in
            for slot in slots where server[slot] == nil {
                group.addTask { @MainActor in
                    (slot, await Self.fallback(platform, slot: slot))
                }
            }
            for await (slot, fresh) in group {
                guard isCurrent(index, platform, generation) else { continue }
                if let fresh { homes[index].contents[slot] = fresh }
                else { homes[index].failedSlots.insert(slot) }
            }
        }
        guard isCurrent(index, platform, generation) else { return }
        for content in homes[index].contents.values {
            if case .songs(let songs) = content { AlohaPluginSongRegistry.shared.remember(songs) }
        }
    }

    private static func fallback(_ platform: AlohaScriptPlatform, slot: String) async -> AlohaHomeContent? {
        switch slot {
        case "playlists":
            guard let playlists = try? await platform.recommendedPlaylists(limit: 30) else { return nil }
            return .playlists(playlists)
        case "trending":
            guard let songs = try? await platform.homeSongs(areaID: 0) else { return nil }
            return .songs(Array(songs.prefix(100)))
        case "regional":
            var batches: [[AlohaPluginSong]] = []
            for area in [7, 96, 8, 16] {
                if let songs = try? await platform.homeSongs(areaID: area) { batches.append(songs) }
            }
            guard !batches.isEmpty else { return nil }
            var seen = Set<String>()
            var merged: [AlohaPluginSong] = []
            for round in 0..<(batches.map(\.count).max() ?? 0) {
                for batch in batches where batch.indices.contains(round) {
                    if seen.insert(batch[round].id).inserted { merged.append(batch[round]) }
                }
            }
            return .songs(Array(merged.prefix(100)))
        default:
            if let block = platform.homeBlock(slot), block.isOptional {
                return block.layout == .songs ? .songs([]) : .playlists([])
            }
            return nil
        }
    }

    private func loadRadars(_ index: Int, generation: Int) async {
        let platform = homes[index].platform
        guard platform.isSignedIn, platform.descriptor.supports("radarPlaylists") else {
            if isCurrent(index, platform, generation) { homes[index].radarsSettled = true }
            return
        }
        let radars = try? await platform.radarPlaylists()
        guard isCurrent(index, platform, generation) else { return }
        if let radars { homes[index].radars = radars }
        homes[index].radarsSettled = true
    }

    private func loadCatalog(_ index: Int, generation: Int) async {
        let platform = homes[index].platform
        async let albums = platform.descriptor.supports("newAlbums")
            ? try? await platform.newAlbums(limit: 30) : nil
        async let artists = platform.descriptor.supports("topArtists")
            ? try? await platform.topArtists(limit: 60) : nil
        let (freshAlbums, freshArtists) = await (albums, artists)
        guard isCurrent(index, platform, generation) else { return }
        if let freshAlbums { homes[index].albums = freshAlbums }
        if let freshArtists { homes[index].artists = freshArtists }
    }
}


// MARK: - Value navigation (Coda Destination)
//
// Coda keeps every pushed page as a value in the tab's path:
// `Destination: Hashable` (Navigation.swift:148-174), paths
// held at the window root (IOSMainWindow.swift:844-846),
// `NavigationStack(path:)` per tab (:1334) and one
// `navigationDestination(for: Destination.self)` registration
// (Navigation.swift:203). Rotation only resizes; the path
// survives. Aloha's recommend/explore subpages were anonymous
// `NavigationLink { destination }` pushes (plus a `@State`
// songs page), which are not in any path: Duo rotation flips
// size class, the bar's section set changes (barSlots 4/7)
// and the tab form switches sidebar/tab-bar-only, the stack
// rebuilds, and every anonymous push fell back to the
// recommend/explore home (Jack 2026-12-14). These routes are
// the same pages as values; the platform travels as its
// provider id and is resolved back at the destination, as
// Coda's cases carry ids, not objects (:152-173).
/// Cover zoom transition (Jack 2026-12-25 video):
/// tapping a playlist/album cover pushes the detail
/// page expanding out of that cover, and swiping
/// back shrinks the page back into the cover —
/// iOS 18's zoom navigation transition, the form
/// Yingxia uses for Now Playing
/// (MusicNowPlayingScreen.swift:631,832 in yx-head:
/// matchedTransitionSource on the source,
/// navigationTransition(.zoom) on the destination).
/// The namespace is the root-owned one Now Playing
/// already zooms in (NowPlayingPresenter owns it,
/// PlayerViewModel.zoomNamespace carries the ID);
/// cover ids are per route, so they never collide
/// with "music.nowPlaying".
enum AlohaCoverZoomID {
    static func playlist(provider: String, id: String) -> String {
        "cover.playlist.\(provider).\(id)"
    }
    static func album(provider: String, id: String) -> String {
        "cover.album.\(provider).\(id)"
    }
    static func collection(provider: String, id: String) -> String {
        "cover.collection.\(provider).\(id)"
    }
}

extension AlohaBrowseRoute {
    /// The cover this route zooms from/to, when it
    /// has one (playlist/album detail). Other
    /// routes keep the plain push.
    var coverZoomID: String? {
        switch self {
        case .playlist(let playlist, let provider, _):
            AlohaCoverZoomID.playlist(provider: provider, id: playlist.id)
        case .album(let album, let provider, _):
            AlohaCoverZoomID.album(provider: provider, id: album.id)
        case .collection(let collection):
            AlohaCoverZoomID.collection(
                provider: collection.platform.rawValue,
                id: collection.collectionID)
        case .appleAlbum(let album):
            AlohaCoverZoomID.album(
                provider: "apple",
                id: album.collectionID ?? album.title)
        case .artist, .songs, .toplists, .providerToplists,
             .category, .hostArtist, .aggregateGrid, .searchKind:
            nil
        }
    }
}

/// One matched-transition source per cover id may
/// exist at a time; the same playlist/album card
/// can be mounted in several shelves and tabs at
/// once (kept-alive stacks), and duplicate sources
/// make the zoom's origin ambiguous. Latest claim wins:
/// the page the user is looking at appeared last,
/// so its card owns the source; releasing falls
/// back to the previous claimant.
@MainActor
final class AlohaCoverZoomRegistry: ObservableObject {
    static let shared = AlohaCoverZoomRegistry()
    @Published private(set) var owners: [String: UUID] = [:]
    private var claims: [String: [UUID]] = [:]
    func claim(_ id: String, token: UUID) {
        claims[id, default: []].removeAll { $0 == token }
        claims[id, default: []].append(token)
        owners[id] = token
    }
    func release(_ id: String, token: UUID) {
        claims[id]?.removeAll { $0 == token }
        if claims[id]?.isEmpty == true { claims[id] = nil }
        owners[id] = claims[id]?.last
    }
}

/// Marks a card cover as the place its detail page
/// zooms from/to. Only the elected owner mounts
/// the source; every other copy of the same cover
/// stays plain.
struct AlohaCoverZoomSource: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?
    @State private var token = UUID()
    @ObservedObject private var registry = AlohaCoverZoomRegistry.shared
    func body(content: Content) -> some View {
        Group {
            if #available(iOS 18, *), let id, let namespace,
               registry.owners[id] == token {
                content.matchedTransitionSource(id: id, in: namespace)
            } else {
                content
            }
        }
        .onAppear {
            if let id { registry.claim(id, token: token) }
        }
        .onDisappear {
            if let id { registry.release(id, token: token) }
        }
    }
}

/// The detail page side of the cover zoom: expands
/// out of the tapped cover on push and shrinks
/// back into it on swipe-back / back. Routes
/// without a cover id, and iOS 17, keep the plain
/// push exactly as before.
struct AlohaCoverZoomDestination: ViewModifier {
    let route: AlohaBrowseRoute
    let namespace: Namespace.ID?
    func body(content: Content) -> some View {
        if #available(iOS 18, *), let id = route.coverZoomID,
           let namespace {
            content.navigationTransition(.zoom(sourceID: id,
                                               in: namespace))
        } else {
            content
        }
    }
}

enum AlohaBrowseRoute: Hashable {
    case playlist(AlohaPluginPlaylist, provider: String, current: AlohaCoverFlowShortcut)
    case album(AlohaPluginAlbum, provider: String, current: AlohaCoverFlowShortcut)
    case artist(AlohaPluginArtist, provider: String)
    case songs(AlohaSongsPageRequest)
    case toplists
    case providerToplists(provider: String)
    case category(AlohaExploreCategory)
    case collection(MusicCollection)
    /// 探索「综合」host results (Jack 2026-12-17): an Apple
    /// album (or an Apple song's album, classic
    /// `openAppleAlbum`, MusicSearchView.swift) opens the
    /// classic Apple album page; a host NetEase/Apple
    /// artist opens the classic artist page
    /// (MusicArtistView, the page `artistDestination`
    /// presents) — as stack values, so back returns one
    /// level to the search page like every route here.
    case appleAlbum(AppleMusicMetadata)
    case hostArtist(MusicArtist)
    case aggregateGrid(AlohaAggregateGrid)
    case searchKind(kind: String, query: String, scope: String)
}

/// AggregatePage grid payload (AggregateHomeView.swift:457-527):
/// one platform section in full, as values so rotation keeps it.
enum AlohaAggregateGrid: Hashable {
    case playlists([AlohaPluginPlaylist], provider: String, title: String)
    case albums([AlohaPluginAlbum], provider: String, title: String)
    case artists([AlohaPluginArtist], provider: String, title: String)

    var provider: String {
        switch self {
        case .playlists(_, let provider, _), .albums(_, let provider, _),
             .artists(_, let provider, _): provider
        }
    }
    var title: String {
        switch self {
        case .playlists(_, _, let title), .albums(_, _, let title),
             .artists(_, _, let title): title
        }
    }
}

extension View {
    /// The one registration for `AlohaBrowseRoute`, mounted
    /// once per stack root (Coda `DestinationsModifier`,
    /// Navigation.swift:195-203): the app's tab stacks and
    /// the plugin/home stack. A platform that is no longer
    /// browsing (switched off since the push) shows Coda's
    /// empty page text instead of a dead destination.
    func alohaBrowseDestinations(viewModel: AlohaViewModel,
                                 stackID: String = "plugin") -> some View {
        environment(\.alohaBrowseStackID, stackID)
        .environment(\.alohaNoteBrowseStack, { [weak viewModel] id in
            viewModel?.activeBrowseStackID = id
        })
        .navigationDestination(for: AlohaBrowseRoute.self) { route in
            AlohaBrowseDestination(route: route, valuePushed: true,
                                   viewModel: viewModel)
        }
        // Menu-pushed routes (查看专辑/查看歌手 Buttons set
        // `browseDestination`), the albumDestination shape:
        // mounted on every stack root, the showing stack
        // pushes it. Level 0 of the browse stack; each
        // destination registers the next level itself, so
        // a route set from inside a pushed page (该歌手
        // 的其他专辑, Jack 2026-12-25) pushes on top
        // instead of replacing the single slot in place.
        // A route set from a value-pushed page （推荐歌单
        // 列表里点歌单） is presented by that page, not
        // here: presenting from the root popped the
        // list and back landed on 主页 (Jack
        // 2026-12-25).
        .navigationDestination(isPresented: Binding(
            get: {
                !viewModel.browseDestinationStack.isEmpty
                    && !viewModel.browsePresentedByHost
                    && viewModel.browseOwnerStackID == stackID
            },
            set: { if !$0, viewModel.browseOwnerStackID == stackID {
                viewModel.browseDestinationStack.removeAll()
            } }
        )) {
            if let route = viewModel.browseDestinationStack.first {
                AlohaBrowseDestination(route: route, depth: 0,
                                       viewModel: viewModel)
            }
        }
    }

    /// The next browse-stack level, registered on the
    /// pushed page itself: when a route is appended
    /// while this page shows, isPresented flips and the
    /// stack pushes it; backing out truncates the stack
    /// to this level.
    func nextBrowseLevel(depth: Int, viewModel: AlohaViewModel) -> some View {
        navigationDestination(isPresented: Binding(
            get: { viewModel.browseDestinationStack.count > depth + 1 },
            set: {
                if !$0, viewModel.browseDestinationStack.count > depth + 1 {
                    viewModel.browseDestinationStack.removeSubrange((depth + 1)...)
                }
            }
        )) {
            if viewModel.browseDestinationStack.count > depth + 1 {
                AlohaBrowseDestination(
                    route: viewModel.browseDestinationStack[depth + 1],
                    depth: depth + 1, viewModel: viewModel)
            }
        }
    }

    /// Plugin build only: the app registers the same
    /// destinations once per tab stack, and a second
    /// registration in its home stack would shadow it.
    @ViewBuilder
    func alohaBrowseDestinationsInPlugin(viewModel: AlohaViewModel,
                                         stackID: String = "plugin") -> some View {
        #if ALOHA_APP
        self
        #else
        alohaBrowseDestinations(viewModel: viewModel, stackID: stackID)
        #endif
    }
}

private struct AlohaBrowseDestination: View {
    let route: AlohaBrowseRoute
    /// Level in `browseDestinationStack`; this page
    /// registers level depth+1 (see
    /// alohaBrowseDestinations).
    var depth: Int = 0
    /// Pushed as a NavigationStack path value
    /// （推荐歌单列表 aggregateGrid, category,
    /// artist…), so this page is not itself in
    /// browseDestinationStack. It hosts the next
    /// browse push from the stack count it appeared
    /// with (baseline): a route appended after that
    /// pushes on top of this page and backing out
    /// returns here, instead of the root-anchored
    /// presentation popping this page and landing
    /// back on 主页 (Jack 2026-12-25).
    var valuePushed = false
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var manager = AlohaPluginManager.shared
    @State private var baseline: Int?
    @State private var countedAsHost = false

    private func platform(_ provider: String) -> AlohaScriptPlatform? {
        manager.browsingPlatforms.first { $0.provider == provider }
    }

    /// nextBrowseLevel(depth:) presents stack[depth+1]
    /// and truncates back to depth+1; a value-pushed
    /// host presents stack[baseline] and truncates
    /// back to baseline, i.e. depth baseline-1. Before
    /// the first appearance there is no baseline and
    /// nothing may present from here yet.
    private var hostDepth: Int {
        guard valuePushed else { return depth }
        guard let baseline else { return Int.max / 2 }
        return baseline - 1
    }

    @ViewBuilder
    var body: some View {
        #if ALOHA_APP
        destination
            .modifier(AlohaCoverZoomDestination(
                route: route,
                namespace: viewModel.player.zoomNamespace))
            .nextBrowseLevel(depth: hostDepth, viewModel: viewModel)
            .onAppear { hostAppeared() }
            .onDisappear { hostDisappeared() }
            .onChange(of: route) { _, _ in
                if valuePushed {
                    baseline = viewModel.browseDestinationStack.count
                }
            }
        #else
        destination.modifier(AlohaPluginGearModifier())
            .modifier(AlohaCoverZoomDestination(
                route: route,
                namespace: viewModel.player.zoomNamespace))
            .nextBrowseLevel(depth: hostDepth, viewModel: viewModel)
            .onAppear { hostAppeared() }
            .onDisappear { hostDisappeared() }
            .onChange(of: route) { _, _ in
                if valuePushed {
                    baseline = viewModel.browseDestinationStack.count
                }
            }
        #endif
    }

    private func hostAppeared() {
        guard valuePushed else { return }
        if baseline == nil {
            baseline = viewModel.browseDestinationStack.count
        }
        if !countedAsHost {
            countedAsHost = true
            viewModel.browseValueHostCount += 1
        }
    }

    private func hostDisappeared() {
        guard valuePushed, countedAsHost else { return }
        countedAsHost = false
        viewModel.browseValueHostCount =
            max(0, viewModel.browseValueHostCount - 1)
    }

    @ViewBuilder
    private var destination: some View {
        switch route {
        case .playlist(let playlist, let provider, let current):
            if let platform = platform(provider) {
                AlohaPluginPlaylistView(playlist: playlist, platform: platform,
                                        viewModel: viewModel, current: current)
            } else { empty }
        case .album(let album, let provider, let current):
            if let platform = platform(provider) {
                AlohaPluginAlbumView(album: album, platform: platform,
                                     viewModel: viewModel, current: current)
            } else { empty }
        case .artist(let artist, let provider):
            if let platform = platform(provider) {
                AlohaPluginArtistView(artist: artist, platform: platform, viewModel: viewModel)
            } else { empty }
        case .songs(let request):
            AlohaPluginSongsView(request: request, viewModel: viewModel)
        case .toplists:
            AlohaToplistsView(platforms: manager.browsingPlatforms, viewModel: viewModel)
        case .providerToplists(let provider):
            if let platform = platform(provider) {
                AlohaProviderToplistsView(platform: platform,
                                          platforms: manager.browsingPlatforms,
                                          viewModel: viewModel)
            } else { empty }
        case .category(let category):
            AlohaExploreCategoryView(category: category, viewModel: viewModel)
        case .collection(let collection):
            MusicCollectionView(collection: collection, viewModel: viewModel)
        case .appleAlbum(let album):
            AppleMusicAlbumView(metadata: album, viewModel: viewModel)
        case .hostArtist(let artist):
            MusicArtistView(name: artist.name, artist: artist, viewModel: viewModel)
        case .aggregateGrid(let grid):
            if let platform = platform(grid.provider) {
                AlohaAggregateGridView(grid: grid, platform: platform, viewModel: viewModel)
            } else { empty }
        case .searchKind(let kind, let query, let scope):
            AlohaSearchKindView(kind: kind, query: query, scope: scope, viewModel: viewModel)
        }
    }

    private var empty: some View {
        Text(L.string("coda.noContent"))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AlohaRecommendView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// Observed directly so a colour-theme change recolours
    /// this page at once (Jack 2026-12-13), like 音乐库.
    @ObservedObject private var settingsStore: PluginSettingsStore
    /// 推荐 follows the colour theme in both mini-bar sets
    /// (Jack 2026-12-14: 推荐/探索 adapt the colour theme;
    /// immersive .primary left the chevrons black against
    /// the theme canvas). Detail pages keep their own
    /// artwork rule (AlohaPluginSongListPage).
    private var accent: Color { settingsStore.settings.themeAccent }

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @ObservedObject private var model = AlohaRecommendModel.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// PhonePageLayout.contentInset (GlassTabBar.swift:30-38):
    /// phone idiom 20 even on Duo's regular-width outer
    /// landscape / inner screen, else 24. A size-class read
    /// gave 24 there and the shelves sat 4pt further right
    /// than Coda's (探索 already reads idiom,
    /// AlohaExploreLayout).
    private var inset: CGFloat {
        UIDevice.current.userInterfaceIdiom == .phone ? 20 : 24
    }

    private var platforms: [AlohaScriptPlatform] { manager.browsingPlatforms }

    var body: some View {
        ScrollView {
            // HomeLayout.sectionSpacing = discoverySection 32
            // (HomeView.swift:5, Theme.swift:65). Lazy, as
            // Coda's page is: AggregateHomeView.swift:23-28
            // puts its sections in a PageSectionStack, which
            // on iOS is a LazyVStack (PageSectionStack.swift:
            // 16) — the eager VStack built every platform's
            // shelves (and their cover loads) before the
            // first frame, however far down they sat (perf
            // audit A, 2026-12-14). Spacing unchanged.
            LazyVStack(alignment: .leading, spacing: 32) {
                // In-page large title (Jack 2026-12-25);
                // stack spacing 32 folded to Coda's
                // 12pt gap below the title.
                AlohaPageLargeTitle(title: L.string("coda.recommend"))
                    .padding(.horizontal, inset)
                    .padding(.top, 8)
                    .padding(.bottom, -20)
                if platforms.isEmpty {
                    // AggregateHomeView.emptyPage (:65-69).
                    Text(L.string("coda.noContent"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 360)
                } else {
                    featuredRow
                    ForEach(sections) { section in
                        sectionView(section)
                    }
                }
            }
            // Shelves are full-bleed with the inset inside the
            // horizontal stack (HorizontalPagingScrollView
            // :96); headers carry it themselves. No max width
            // cap in Coda.
            .padding(.bottom, inset - 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        #if !ALOHA_APP
        .alohaSettingsGearToolbar(
            shows: !AlohaPluginNavPathStore.shared.showSettings) {
            AlohaPluginNavPathStore.shared.settingsRoute = nil
            AlohaPluginNavPathStore.shared.settingsStartsAtMusic = false
            AlohaPluginNavPathStore.shared.showSettings = true
        }
        #endif
        // Empty bar title: no collapsing title bar
        // (Jack 2026-12-25); the large title is in
        // the content above (Coda pageTitle =
        // .largeTitle.bold(), Theme.swift:74,
        // tab-root title AggregateHomeView:54).
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await model.load(platforms: platforms, force: true) }
        .task(id: platforms.map { $0.provider + ":" + ($0.isSignedIn ? "1" : "0") }.joined(separator: "|")) {
            await model.load(platforms: platforms)
        }
    }

    // Featured row (AggregateHomeView.swift:74-113,
    // AggregateHomeModel.swift:290-390).
    private struct Feature: Identifiable {
        enum Action { case daily, mix, playlist(AlohaPluginPlaylist) }
        let id: String
        let platform: AlohaScriptPlatform
        let coverURL: URL?
        let headline: String
        let caption: String
        let detail: String
        let action: Action
        var tracks: [AlohaPluginSong] = []
        /// AggregateFeatureSlot.placeholder
        /// (AggregateHomeModel.swift:244-255): a place held
        /// while its part of the row is still answering.
        var isPlaceholder = false
    }

    private var features: [Feature] {
        let groups = model.homes.map { home -> [Feature] in
            let platform = home.platform
            var mixes: [Feature] = []
            // Neither card has artwork of its own: the daily
            // songs lend theirs, the continuous mix takes a
            // different one, so the two never look alike
            // (Coda seenCovers, AggregateHomeModel.swift:
            // 328-336). Aloha took first/second song covers
            // raw — repeated cover URLs made both cards wear
            // the same cover.
            var seenCovers = Set<String>()
            let dailyCovers = home.daily.compactMap(\.coverURL)
                .filter { seenCovers.insert($0.absoluteString).inserted }
            let dailyCover = dailyCovers.first
            if !home.daily.isEmpty {
                mixes.append(Feature(
                    id: "daily:\(home.id)", platform: platform, coverURL: dailyCover,
                    headline: platform.dailyTitle, caption: L.string("coda.featured.dailyCaption"),
                    detail: Self.artists(in: home.daily), action: .daily, tracks: home.daily))
            }
            if platform.isSignedIn, let mix = platform.descriptor.continuousMix {
                let headline = switch mix {
                case "guessYouLike": L.string("coda.featured.guessYouLike")
                case "scenes": L.string("coda.featured.scenes")
                default: L.string("coda.featured.personalFm")
                }
                mixes.append(Feature(
                    id: "fm:\(home.id)", platform: platform,
                    coverURL: dailyCovers.dropFirst().first ?? dailyCover,
                    headline: headline, caption: L.string("coda.featured.continuous"),
                    detail: L.string("coda.featured.continuousDetail"), action: .mix))
            }
            var covers = home.radars.prefix(3).map { radar in
                Feature(id: "radar:\(radar.id)", platform: platform, coverURL: radar.playlist.coverURL,
                        headline: radar.playlist.title, caption: L.string("coda.featured.radarCaption"),
                        detail: radar.subtitle ?? L.string("coda.featured.radarDetail"),
                        action: .playlist(radar.playlist))
            }
            let known = Set(home.radars.map(\.playlist.id))
            // featuredPlaylists (AggregateHomeModel.swift:51-58):
            // playlist blocks except radios, the daily playlist
            // itself filtered out (isDaily, PluginModels:62).
            var seenPlaylists = Set<String>()
            let featured = home.platform.homeBlocks
                .filter { $0.layout == .playlists && $0.slot != "radios" }
                .flatMap { slot -> [AlohaPluginPlaylist] in
                    if case .playlists(let items) = home.contents[slot.slot] { return items }
                    return []
                }
                .filter { $0.data[AlohaPluginModels.dailyKey]?.bool != true }
                .filter { seenPlaylists.insert($0.id).inserted }
            covers += featured.filter { !known.contains($0.id) }.prefix(max(0, 4 - covers.count)).map { playlist in
                Feature(id: "playlist:\(home.id):\(playlist.id)", platform: platform,
                        coverURL: playlist.coverURL, headline: playlist.title,
                        caption: L.string("coda.recommendedPlaylists"),
                        detail: playlist.data[AlohaPluginModels.copywriterKey]?.string
                            ?? playlist.data[AlohaPluginModels.creatorNameKey]?.string
                            ?? platform.descriptor.name,
                        action: .playlist(playlist))
            }
            // AggregateFeatureSlot places (Coda
            // AggregateHomeModel.swift:374-390): a daily
            // placeholder while daily is still answering;
            // radars come before playlists, so until they
            // answer no cover has a settled place — cover
            // places are placeholders, not playlist cards a
            // radar then pushes out (the reshuffle Jack saw
            // as mixed covers). Featured playlists still
            // loading likewise hold their places.
            let awaitsDaily = platform.isSignedIn
                && platform.descriptor.supports("dailySongs")
                && home.daily.isEmpty && !home.dailySettled
            let awaitsRadars = platform.isSignedIn
                && platform.descriptor.supports("radarPlaylists")
                && home.radars.isEmpty && !home.radarsSettled
            let featuredSlots = platform.homeBlocks
                .filter { $0.layout == .playlists && $0.slot != "radios" }
                .map(\.slot)
            let awaitsFeaturedPlaylists = home.isLoading && featuredSlots.contains {
                home.contents[$0] == nil && !home.failedSlots.contains($0)
            }
            func placeholder(_ id: String) -> Feature {
                Feature(id: id, platform: platform, coverURL: nil,
                        headline: "", caption: "", detail: "",
                        action: .mix, isPlaceholder: true)
            }
            var mixSlots = mixes
            if awaitsDaily { mixSlots.insert(placeholder("daily:\(home.id)"), at: 0) }
            var coverSlots = awaitsRadars ? [] : covers
            if awaitsRadars || awaitsFeaturedPlaylists {
                for index in coverSlots.count..<max(coverSlots.count, 4) {
                    coverSlots.append(placeholder("cover\(index):\(home.id)"))
                }
            }
            var result: [Feature] = []
            for index in 0..<max(mixSlots.count, coverSlots.count) {
                if mixSlots.indices.contains(index) { result.append(mixSlots[index]) }
                if coverSlots.indices.contains(index) { result.append(coverSlots[index]) }
            }
            return result
        }
        return (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in
            groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
        }
    }

    private static func artists(in tracks: [AlohaPluginSong], limit: Int = 6) -> String {
        var seen = Set<String>()
        let names = tracks.flatMap { $0.artists.components(separatedBy: " / ") }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        guard names.count > limit else { return names.joined(separator: "、") }
        return String(format: L.string("coda.featured.artistsMore"),
                      names.prefix(limit).joined(separator: "、"))
    }

    @ViewBuilder
    private var featuredRow: some View {
        let features = features
        if !features.isEmpty || model.homes.contains(where: \.isLoading) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L.string("coda.featured.title"))
                    .font(.title2.weight(.semibold).bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, inset)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        if features.isEmpty {
                            ForEach(0..<5, id: \.self) { _ in
                                // SkeletonView Radius.cover=22
                                // (Components:20-34), filled with
                                // the colour theme (Jack
                                // 2026-12-14), not system grey.
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .fill(accent.opacity(0.16))
                                    .frame(width: 250, height: 334)
                            }
                        }
                        ForEach(features) { feature in
                            if feature.isPlaceholder {
                                // SkeletonView Radius.cover=22
                                // (AggregateHomeView.swift:
                                // 103-108), theme-filled as
                                // above.
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .fill(accent.opacity(0.16))
                                    .frame(width: 250, height: 334)
                                    .accessibilityElement(children: .ignore)
                            } else {
                                featureCard(feature)
                            }
                        }
                    }
                    .padding(.horizontal, inset)
                }
                .scrollClipDisabled()
                .alohaDuoFullBleedHorizontal()
            }
        }
    }

    /// AggregateFeatureCard (AggregateHomeView.swift:126-161):
    /// one control for the whole card — Button(action: open)
    /// (:140) whose open() (:176-178) pushes the destination,
    /// else plays. Aloha had a Button under an overlay
    /// NavigationLink with a Color.clear label; the clear
    /// overlay never took the tap, so the big cards did
    /// nothing (Jack 2026-12-14). The card itself is the
    /// link's label, as the shelf cards below already are;
    /// mix keeps Coda's play-on-tap.
    @ViewBuilder
    private func featureCard(_ feature: Feature) -> some View {
        switch feature.action {
        case .daily:
            NavigationLink(value: AlohaBrowseRoute.songs(AlohaSongsPageRequest(
                title: feature.headline, platform: feature.platform, songs: feature.tracks))) {
                featuredCardBody(feature)
            }
            .buttonStyle(.plain)
            .contextMenu { playMenu(feature) }
        case .playlist(let playlist):
            NavigationLink(value: AlohaBrowseRoute.playlist(
                playlist, provider: feature.platform.provider, current: .recommend)) {
                featuredCardBody(feature)
                    .modifier(AlohaCoverZoomSource(
                        id: AlohaCoverZoomID.playlist(
                            provider: feature.platform.provider,
                            id: playlist.id),
                        namespace: viewModel.player.zoomNamespace))
            }
            .buttonStyle(.plain)
            // Apple cover-card menu (Jack 2026-12-25),
            // replacing the play-only context menu on
            // playlist cards; daily/mix keep Coda's.
            .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                playlist, platform: feature.platform, viewModel: viewModel,
                current: .recommend, subtitle: feature.caption)) {
                viewModel.browseDestination = .playlist(
                    playlist, provider: feature.platform.provider,
                    current: .recommend)
            }
        case .mix:
            Button {
                Task { await playMix(feature) }
            } label: {
                featuredCardBody(feature)
            }
            .buttonStyle(.plain)
            .contextMenu { playMenu(feature) }
        }
    }

    /// .contextMenu play item (AggregateHomeView.swift:157).
    private func playMenu(_ feature: Feature) -> some View {
        Button(L.string("player.play"), menuIcon: "play.fill") {
            Task { await playFeature(feature) }
        }
    }

    /// FeaturedCard (FeaturedCard.swift:4-66): 250×334, cover
    /// melting into the label area, mark top-trailing.
    private func featuredCardBody(_ feature: Feature) -> some View {
        ZStack(alignment: .bottomLeading) {
            // FeaturedCoverArtwork (FeaturedCard.swift:74-148):
            // theme panel fallback, mirrored blurred cover
            // below, sharp 250 square masked out at 0.78,
            // gradient clear 0.55 -> black 0.42.
            settingsStore.settings.themePanel
            if let cover = feature.coverURL {
                CachedCoverImage(url: cover) { image in
                    ZStack(alignment: .top) {
                        image.resizable().scaledToFill()
                            .frame(width: 125, height: 125).clipped()
                            .blur(radius: 10, opaque: true)
                            .scaleEffect(x: 2.3, y: -2.3)
                            .frame(width: 250, height: 250)
                            .offset(y: 250 * 0.66)
                        image.resizable().scaledToFill()
                            .frame(width: 250, height: 250).clipped()
                            .mask {
                                LinearGradient(stops: [.init(color: .black, location: 0),
                                                       .init(color: .black, location: 0.78),
                                                       .init(color: .clear, location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                    }
                } placeholder: { Color.clear }
                .frame(width: 250, height: 334, alignment: .top)
                .clipped()
            }
            LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                   .init(color: .black.opacity(0.42), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.caption).font(.system(size: 13)).opacity(0.9).lineLimit(1)
                Text(AlohaContentText.display(feature.headline)).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Text(AlohaContentText.display(feature.detail)).font(.system(size: 14)).opacity(0.95).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.bottom, 16)
            .foregroundStyle(.white)
        }
        .frame(width: 250, height: 334)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.14), radius: 10, y: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feature.platform.descriptor.name)，\(AlohaContentText.display(feature.headline))，\(AlohaContentText.display(feature.detail))")
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                AlohaPlatformMark(provider: feature.platform.provider,
                                  glyph: feature.platform.descriptor.glyph,
                                  shortName: feature.platform.descriptor.shortName,
                                  name: feature.platform.descriptor.name, size: 20)
                Text(feature.platform.descriptor.shortName)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 4)
            .padding(.top, 17).padding(.trailing, 16)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// AggregateFeatureCard.play (AggregateHomeView.swift:183-195).
    private func playFeature(_ feature: Feature) async {
        switch feature.action {
        case .mix:
            await playMix(feature)
        case .daily:
            if !feature.tracks.isEmpty {
                alohaPlayPluginSongs(feature.tracks, at: 0, title: feature.headline,
                                     viewModel: viewModel)
            }
        case .playlist(let playlist):
            if let result = try? await feature.platform.playlistDetail(playlist),
               !result.songs.isEmpty {
                alohaPlayPluginSongs(result.songs, at: 0, title: feature.headline,
                                     viewModel: viewModel)
            }
        }
    }

    /// AggregateFeatureCard.play (AggregateHomeView.swift:
    /// 189-195): .fm and .qqScene both startFM, which
    /// refills from personalFM() = getPersonalFm
    /// (PlayerService.swift:1403-1430, ScriptPlatform+
    /// Capabilities.swift:276-278) — QQ 猜你喜欢 is that
    /// same call, not a separate member. .qishuiScene
    /// plays the default scene feed (PlayerService.swift:
    /// 642-668). Aloha gated on continuousMix ==
    /// "personalFM" alone, so QQ's card only toasted
    /// unsupported and never played (Jack 2026-12-31).
    private func playMix(_ feature: Feature) async {
        let platform = feature.platform
        do {
            let songs: [AlohaPluginSong]
            let source: AlohaContinuousMixSource
            switch platform.descriptor.continuousMix {
            case "personalFM", "guessYouLike":
                guard platform.has("recommendations@1", "getPersonalFm") else {
                    AlohaPluginToastCenter.shared.show(L.string("coda.mixUnsupported"))
                    return
                }
                songs = try await platform.personalFm()
                source = AlohaContinuousMixSource(
                    kind: .fm, platform: platform,
                    title: feature.headline)
            case "scenes":
                guard platform.has("coda.home@1", "getSceneFeed") else {
                    AlohaPluginToastCenter.shared.show(L.string("coda.mixUnsupported"))
                    return
                }
                // First batch through the same source
                // the refill uses, so the cursor the
                // response returns is the one refill
                // sends back (batchOC).
                source = AlohaContinuousMixSource(
                    kind: .scene, platform: platform,
                    title: feature.headline)
                songs = try await source.nextBatch(queueTracks: [])
            default:
                AlohaPluginToastCenter.shared.show(L.string("coda.mixUnsupported"))
                return
            }
            guard !songs.isEmpty else { throw SourceError.noResource }
            alohaPlayPluginSongs(songs, at: 0, title: feature.headline, viewModel: viewModel)
            viewModel.player.beginContinuousMix(source)
        } catch {
            AlohaPluginToastCenter.shared.show(error.localizedDescription)
        }
    }

    // Sections (AggregateSection, AggregateHomeView.swift:
    // 185-266): songs → playlists → albums → artists.
    private struct Section: Identifiable {
        enum Content {
            case failure(title: String, message: String)
            case loading(title: String)
            case songs([AlohaPluginSong], title: String)
            case playlists([AlohaPluginPlaylist], slot: String)
            case albums([AlohaPluginAlbum])
            case artists([AlohaPluginArtist])
        }
        let id: String
        let home: AlohaRecommendModel.PlatformHome
        let content: Content
        var group: Int {
            switch content {
            case .failure, .loading, .songs: 1
            case .playlists: 2
            case .albums: 3
            case .artists: 4
            }
        }
    }

    private var sections: [Section] {
        // Featured cards' playlists leave the shelves below
        // (AggregateHomeView.swift:13,33, playlistShelves
        // AggregateHomeModel.swift:178-186).
        let featuredIDs = Set(features.compactMap { feature -> String? in
            if case .playlist(let playlist) = feature.action {
                return feature.platform.provider + ":" + playlist.id
            }
            return nil
        })
        let all = model.homes.flatMap { home -> [Section] in
            let platform = home.platform
            // songSlots (AggregateHomeModel.swift:157-175): a
            // song block half-repeating the daily songs or an
            // earlier song block is not shown again.
            var shown: [Set<String>] = [Set(home.daily.map(\.id))]
            var songSlots = Set<String>()
            for block in platform.homeBlocks
            where block.layout == .songs
                && platform.homeModules.contains(.discovery(block.slot)) {
                guard case .songs(let tracks) = home.contents[block.slot] else {
                    songSlots.insert(block.slot); continue
                }
                let ids = Set(tracks.map(\.id))
                let repeats = !ids.isEmpty && shown.contains {
                    $0.intersection(ids).count * 2 >= ids.count
                }
                guard !repeats else { continue }
                shown.append(ids)
                songSlots.insert(block.slot)
            }
            // playlistShelves (AggregateHomeModel.swift:178-186):
            // featured excluded, later shelves deduped against
            // earlier ones, in block order.
            var seenPlaylists = featuredIDs
            var shelves: [String: [AlohaPluginPlaylist]] = [:]
            for block in platform.homeBlocks where block.layout == .playlists {
                guard case .playlists(let items) = home.contents[block.slot] else { continue }
                let fresh = items.filter {
                    seenPlaylists.insert(platform.provider + ":" + $0.id).inserted
                }
                if !fresh.isEmpty { shelves[block.slot] = fresh }
            }
            var result: [Section] = []
            if home.daily.isEmpty, !home.isLoading, let error = home.dailyError {
                result.append(Section(id: "daily:\(home.id)", home: home,
                                      content: .failure(title: platform.dailyTitle, message: error)))
            }
            for module in platform.homeModules {
                switch module {
                case .scenes:
                    continue // stated gap
                case .similar:
                    // AggregateHomeView.swift:269-272.
                    if !home.similar.isEmpty {
                        result.append(Section(id: "similar:\(home.id)", home: home,
                                              content: .songs(home.similar,
                                                              title: L.string("coda.likedRecommendations"))))
                    }
                case .albums:
                    if !home.albums.isEmpty {
                        result.append(Section(id: "albums:\(home.id)", home: home, content: .albums(home.albums)))
                    }
                case .artists:
                    if !home.artists.isEmpty {
                        result.append(Section(id: "artists:\(home.id)", home: home, content: .artists(home.artists)))
                    }
                case .discovery(let slot) where platform.showsSongRows(slot):
                    if !songSlots.contains(slot) {
                        continue
                    } else if case .songs(let tracks) = home.contents[slot], !tracks.isEmpty {
                        result.append(Section(id: "\(module.id):\(home.id)", home: home,
                                              content: .songs(tracks, title: platform.homeTitle(for: slot))))
                    } else if home.isLoading, home.contents[slot] == nil {
                        result.append(Section(id: "\(module.id):\(home.id)", home: home,
                                              content: .loading(title: platform.homeTitle(for: slot))))
                    }
                case .discovery(let slot):
                    if let items = shelves[slot], !items.isEmpty {
                        result.append(Section(id: "\(module.id):\(home.id)", home: home,
                                              content: .playlists(items, slot: slot)))
                    }
                }
            }
            if !home.failedSlots.isEmpty, !home.isLoading, home.contents.isEmpty {
                result.append(Section(id: "failed:\(home.id)", home: home,
                                      content: .failure(title: L.string("coda.recommend"),
                                                        message: L.string("coda.recommendFailed"))))
            }
            return result
        }
        return (1...4).flatMap { group in all.filter { $0.group == group } }
    }

    @ViewBuilder
    private func sectionView(_ section: Section) -> some View {
        let platform = section.home.platform
        // AggregateSectionView (AggregateHomeView.swift:313-405):
        // cover shelves headerSpacing=16, song/failure/loading
        // songHeaderSpacing=4 (HomeView.swift:6-9).
        let isSongLike: Bool = switch section.content {
        case .failure, .loading, .songs: true
        case .playlists, .albums, .artists: false
        }
        VStack(alignment: .leading, spacing: isSongLike ? 4 : 16) {
            switch section.content {
            case .failure(let title, let message):
                header(platform, title)
                HStack(spacing: 12) {
                    Text(message).foregroundStyle(.secondary).lineLimit(2)
                    Button(L.string("coda.retry")) {
                        Task { await model.load(platforms: platforms, force: true) }
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .padding(.horizontal, inset)
            case .loading(let title):
                header(platform, title)
                songShelfSkeleton
            case .songs(let tracks, let title):
                header(platform, title, route: .songs(AlohaSongsPageRequest(
                    title: title, platform: platform, songs: tracks)))
                songShelf(tracks, title: title)
            case .playlists(let playlists, let slot):
                header(platform, platform.homeTitle(for: slot),
                       route: .aggregateGrid(.playlists(
                           playlists, provider: platform.provider,
                           title: platform.homeTitle(for: slot))))
                coverShelf(count: playlists.count) { index in
                    let playlist = playlists[index]
                    NavigationLink(value: AlohaBrowseRoute.playlist(
                        playlist, provider: platform.provider, current: .recommend)) {
                        AlohaPluginPlaylistCard(
                            playlist: playlist,
                            subtitle: slot == "radios"
                                ? playlist.data[AlohaPluginModels.copywriterKey]?.string
                                    ?? playlist.data[AlohaPluginModels.creatorNameKey]?.string
                                : nil,
                            width: 148, showsPlayCount: true, codaCover: true, placeholderAccent: accent, zoomID: AlohaCoverZoomID.playlist(provider: platform.provider, id: playlist.id), zoomNamespace: viewModel.player.zoomNamespace)
                    }
                    .buttonStyle(.plain)
                    .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                        playlist, platform: platform, viewModel: viewModel,
                        current: .recommend)) {
                        viewModel.browseDestination = .playlist(
                            playlist, provider: platform.provider, current: .recommend)
                    }
                }
            case .albums(let albums):
                header(platform, L.string("coda.newAlbums"),
                       route: .aggregateGrid(.albums(
                           albums, provider: platform.provider,
                           title: L.string("coda.newAlbums"))))
                coverShelf(count: albums.count) { index in
                    let album = albums[index]
                    NavigationLink(value: AlohaBrowseRoute.album(
                        album, provider: platform.provider, current: .recommend)) {
                        AlohaPluginPlaylistCard(
                            playlist: AlohaPluginPlaylist(
                                id: album.id, title: album.title, coverURL: album.coverURL,
                                trackCount: album.trackCount ?? 0, ownerID: nil,
                                isOwned: nil, isSubscribed: nil, data: [:], provider: album.provider),
                            subtitle: album.artistName, width: 148, codaCover: true, placeholderAccent: accent, zoomID: AlohaCoverZoomID.album(provider: platform.provider, id: album.id), zoomNamespace: viewModel.player.zoomNamespace)
                    }
                    .buttonStyle(.plain)
                    .alohaSongMenu(spec: AlohaCollectionCardMenu.albumSpec(
                        album, platform: platform, viewModel: viewModel,
                        current: .recommend)) {
                        viewModel.browseDestination = .album(
                            album, provider: platform.provider, current: .recommend)
                    }
                }
            case .artists(let artists):
                header(platform, L.string("coda.recommendedArtists"),
                       route: .aggregateGrid(.artists(
                           artists, provider: platform.provider,
                           title: L.string("coda.recommendedArtists"))))
                artistShelf(artists, platform: platform)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func header(_ platform: AlohaScriptPlatform, _ title: String,
                        route: AlohaBrowseRoute? = nil) -> some View {
        AlohaPluginSectionHeader(platform: platform, title: title,
                                 codaStyle: true, accent: accent, route: route)
            .padding(.horizontal, inset)
    }

    /// HomeCoverShelf (HomeCoverShelf.swift:4-27): two rows,
    /// column-major, LazyHStack spacing component=16, column
    /// VStack spacing group=24, inset inside the scroller.
    /// Cover 148 = music-page shelf size (Jack 2026-12-27,
    /// MusicBrowseView.swift:150), not Coda cardSize 178.
    private func coverShelf<Card: View>(count: Int,
                                        @ViewBuilder card: @escaping (Int) -> Card) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(0..<((count + 1) / 2), id: \.self) { column in
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(column * 2..<min(column * 2 + 2, count), id: \.self) { card($0) }
                    }
                }
            }
            .padding(.horizontal, inset)
        }
        .scrollClipDisabled()
        .alohaDuoFullBleedHorizontal()
    }

    /// ProfileDetailCoverShelf + ProfileDetailArtistCardBody
    /// (ProfileDetailLayout.swift:39-94): single row, spacing
    /// component=16; cover 80 compact / 100 regular, name
    /// headline one line, no subtitle. Jack 2026-12-25:
    /// 推荐歌手栏头像圆形 (circle, not radius artist=12).
    private func artistShelf(_ artists: [AlohaPluginArtist],
                             platform: AlohaScriptPlatform) -> some View {
        let side: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 80 : 100
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(artists) { artist in
                    NavigationLink(value: AlohaBrowseRoute.artist(
                        artist, provider: platform.provider)) {
                        VStack(spacing: 8) {
                            Group {
                                if let cover = artist.coverURL {
                                    CachedCoverImage(url: cover) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        settingsStore.settings.themePanel.opacity(0.5)
                                    }
                                } else {
                                    ZStack {
                                        settingsStore.settings.themePanel.opacity(0.5)
                                        Image(systemName: "music.note")
                                            .font(.system(size: 20, weight: .medium))
                                            .foregroundStyle(.quaternary)
                                    }
                                }
                            }
                            .frame(width: side, height: side)
                            .clipped()
                            .clipShape(Circle())
                            Text(AlohaContentText.display(artist.name)).font(.headline)
                                .foregroundStyle(.primary).lineLimit(1)
                        }
                        .frame(width: side)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, inset)
        }
        .scrollClipDisabled()
        .alohaDuoFullBleedHorizontal()
    }

    /// MusicTrackPanel horizontal (TrackListScrollView.swift:
    /// 161-285, AggregateHomeView.swift:387-395): 3 dense rows
    /// (56, artwork 44), column 357 capped by available-20 peek,
    /// column spacing group=24, inset trackListInset=inset-12,
    /// no panel, no separators.
    private func songShelf(_ tracks: [AlohaPluginSong], title: String) -> some View {
        GeometryReader { geometry in
            let trackInset = inset - 12
            let available = max(1, geometry.size.width - 2 * trackInset)
            let peek: CGFloat = UIDevice.current.userInterfaceIdiom == .phone && tracks.count > 3 ? 20 : 0
            let columnWidth = max(1, min(357, available - peek))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(0..<((tracks.count + 2) / 3), id: \.self) { column in
                        VStack(spacing: 1) {
                            ForEach(column * 3..<min(column * 3 + 3, tracks.count), id: \.self) { index in
                                Button {
                                    alohaPlayPluginSongs(tracks, at: index, title: title,
                                                         viewModel: viewModel)
                                } label: {
                                    AlohaPluginSongRow(song: tracks[index], accent: accent, isCurrent: viewModel.player.currentTrack?.videoId == tracks[index].playlistTrack.videoId, isPlaying: viewModel.player.isPlaying, dense: true)
                                        .frame(width: columnWidth, height: 56)
                                }
                                .buttonStyle(.plain)
                                .alohaSongMenu(spec: AlohaPluginSongMenu(song: tracks[index], songs: tracks, index: index, title: title, viewModel: viewModel, current: .recommend).spec) { alohaPlayPluginSongs(tracks, at: index, title: title, viewModel: viewModel) }
                            }
                        }
                    }
                }
                .padding(.horizontal, trackInset)
            }
            .scrollClipDisabled()
            .alohaDuoFullBleedHorizontal()
        }
        .frame(height: 3 * 56 + 2)
    }

    /// MusicLibraryLoadingView horizontal 3 rows
    /// (TrackListScrollView.swift:69-160): same column rule,
    /// dense row 56, artwork 44 radius 6, skeleton lines.
    private var songShelfSkeleton: some View {
        GeometryReader { geometry in
            let trackInset = inset - 12
            let available = max(1, geometry.size.width - 2 * trackInset)
            let columnWidth = max(1, min(357, available - (UIDevice.current.userInterfaceIdiom == .phone ? 20 : 0)))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(56), spacing: 1), count: 3),
                          spacing: 24) {
                    ForEach(0..<12, id: \.self) { _ in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(accent.opacity(0.16))
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.16))
                                    .frame(height: 20)
                                RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.16))
                                    .frame(maxWidth: 140).frame(height: 16)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            RoundedRectangle(cornerRadius: 3).fill(accent.opacity(0.16))
                                .frame(width: 30, height: 10)
                        }
                        .padding(.horizontal, 12)
                        .frame(width: columnWidth, height: 56)
                    }
                }
                .padding(.horizontal, trackInset)
            }
            .scrollClipDisabled()
            .alohaDuoFullBleedHorizontal()
        }
        .frame(height: 3 * 56 + 2)
        .allowsHitTesting(false)
    }
}

// MARK: - 探索 page (SearchView + ExploreShelves)

struct AlohaExploreCategory: Identifiable, Hashable {
    struct Source: Hashable {
        let platform: AlohaScriptPlatform
        let feed: String
        static func == (lhs: Source, rhs: Source) -> Bool {
            lhs.platform === rhs.platform && lhs.feed == rhs.feed
        }
        func hash(into hasher: inout Hasher) {
            hasher.combine(ObjectIdentifier(platform)); hasher.combine(feed)
        }
    }
    let title: String
    var sources: [Source]
    var id: String { title }

    /// ExploreCategory.all (AggregateExplore.swift:21-41).
    @MainActor
    static func all(of platforms: [AlohaScriptPlatform]) -> [AlohaExploreCategory] {
        let aliases = ["国语": "华语", "电音": "电子", "嘻哈": "说唱",
                       "动漫": "ACG", "老歌": "怀旧", "官方歌单": "官方"]
        let shelves = platforms.flatMap { platform in platform.exploreShelves.map { (platform, $0) } }
        var result: [AlohaExploreCategory] = []
        for tier in [AlohaExploreTier.recommended, .popular, .curated, .styles] {
            for (platform, shelf) in shelves where shelf.tier == tier {
                let title = aliases[shelf.title] ?? shelf.title
                let source = Source(platform: platform, feed: shelf.feed)
                if let index = result.firstIndex(where: { $0.title == title }) {
                    if !result[index].sources.contains(where: { $0.platform === platform }) {
                        result[index].sources.append(source)
                    }
                } else {
                    result.append(AlohaExploreCategory(title: title, sources: [source]))
                }
            }
        }
        return result
    }
}

@MainActor
final class AlohaExploreCategoryModel: ObservableObject {
    struct Item: Identifiable {
        let playlist: AlohaPluginPlaylist
        let platform: AlohaScriptPlatform
        var id: String { playlist.provider + ":" + playlist.id }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var isLoading = false
    /// Whether the category has answered once, successfully
    /// or not (AggregateExplore.swift:97-98).
    @Published private(set) var isSettled = false
    @Published private var states: [String: State] = [:]

    private struct State {
        var nextOffset: Int? = 0
        var error: String?
    }

    private var keys: [String] = []
    private var sourcesByKey: [String: AlohaExploreCategory.Source] = [:]
    /// Each round holds one page of every platform that still
    /// has one, so later pages never move the cards already
    /// shown (AggregateExplore.swift:110-113).
    private var rounds: [[String: [Item]]] = []
    private var generation = UUID()
    private var loadedKey = ""
    /// PanelRefreshGate (PanelRefresh.swift:7-32): a successful
    /// load answers for 900s; failure is never cached, force
    /// always reloads.
    private var successfulKey: String?
    private var successfulAt: Date?

    /// A shelf and the page behind its header share what is
    /// already loaded (AggregateExplore.swift:118-124).
    private static var models: [String: AlohaExploreCategoryModel] = [:]
    static func shared(_ title: String) -> AlohaExploreCategoryModel {
        if let model = models[title] { return model }
        let model = AlohaExploreCategoryModel()
        models[title] = model
        return model
    }

    private var eligible: [String] { keys.filter { states[$0]?.nextOffset != nil && states[$0]?.error == nil } }
    private var failed: [String] { keys.filter { states[$0]?.error != nil } }
    var hasMore: Bool { !eligible.isEmpty }
    /// A failed platform only interrupts once the others have
    /// nothing left (AggregateExplore.swift:126-130).
    var errorMessage: String? {
        !isLoading && eligible.isEmpty ? failed.first.flatMap { states[$0]?.error } : nil
    }
    private(set) var revision = 0

    private func key(_ source: AlohaExploreCategory.Source) -> String {
        source.platform.provider + "\u{1}" + source.feed + "\u{1}" + source.platform.activeUserID
    }

    func refresh(_ category: AlohaExploreCategory, force: Bool = false) async {
        let loadKey = category.sources.map(key).joined(separator: "|")
        if !force {
            guard !(isLoading && loadKey == loadedKey) else { return }
            if successfulKey == loadKey, let successfulAt,
               Date().timeIntervalSince(successfulAt) < 900 { return }
        }
        guard !(isLoading && loadKey == loadedKey) || force else { return }
        loadedKey = loadKey
        keys = category.sources.map(key)
        sourcesByKey = Dictionary(uniqueKeysWithValues: zip(keys, category.sources))
        generation = UUID()
        states = Dictionary(uniqueKeysWithValues: keys.map { ($0, State()) })
        // The first cards stay until their platform answers
        // again (AggregateExplore.swift:144-146).
        rounds = [(rounds.first ?? [:]).filter { keys.contains($0.key) }]
        mix()
        await run(keys, round: 0)
        if failed.isEmpty {
            successfulKey = loadKey
            successfulAt = Date()
        }
    }

    func loadMore(_ category: AlohaExploreCategory) async {
        guard !isLoading else { return }
        let targets = eligible.isEmpty ? failed : eligible
        guard !targets.isEmpty else { return }
        rounds.append([:])
        await run(targets, round: rounds.count - 1)
    }

    private func run(_ targets: [String], round: Int) async {
        let request = generation
        isLoading = true
        for target in targets { states[target]?.error = nil }
        await withTaskGroup(of: (String, [Item]?, Bool, String?).self) { group in
            for target in targets {
                guard let source = sourcesByKey[target] else { continue }
                let offset = states[target]?.nextOffset ?? 0
                group.addTask { @MainActor in
                    do {
                        let page = try await source.platform.explorePage(feed: source.feed, offset: offset)
                        return (target,
                                page.playlists.map { Item(playlist: $0, platform: source.platform) },
                                page.hasMore, nil)
                    } catch {
                        return (target, nil, false, error.localizedDescription)
                    }
                }
            }
            for await (target, pageItems, hasMore, failure) in group {
                guard generation == request else { continue }
                if let pageItems {
                    if rounds.indices.contains(round) { rounds[round][target] = pageItems }
                    // Cursor advances by the page size
                    // (ScriptPlatform+Capabilities.swift:672-680).
                    states[target]?.nextOffset = hasMore ? (states[target]?.nextOffset ?? 0) + 50 : nil
                    mix()
                } else if let failure {
                    states[target]?.error = failure
                }
            }
        }
        guard generation == request else { return }
        revision += 1
        isSettled = true
        isLoading = false
    }

    /// Platforms take turns, so each appears near the start
    /// (AggregateExplore.swift:191-201).
    private func mix() {
        var seen = Set<String>()
        items = rounds.flatMap { round -> [Item] in
            let groups = keys.map { round[$0] ?? [] }
            return (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in
                groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
            }
        }.filter { seen.insert($0.id).inserted }
    }
}

// MARK: - Explore shared pieces (Coda metrics, Aloha theme)

/// Coda page metrics are idiom-based, not size-class-based:
/// `Theme.Layout.contentInset` is phonePage=20 on phone,
/// page=24 otherwise (Theme.swift:97-104), and
/// `PhonePageLayout.isEnabled` is phone idiom (or a compact
/// window <760pt, GlassTabBar.swift:29-63) — so Duo's wide
/// inner screen keeps the 20pt inset and the 20pt song-shelf
/// peek (TrackListScrollView.swift:190,242;
/// HomeView.swift:433-435), where a size-class read gave
/// 24pt / no peek (and can be stale across a fold).
/// `trackListInset` = contentInset - row inset 12
/// (Theme.swift:112-115).
private enum AlohaExploreLayout {
    static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    static var contentInset: CGFloat { isPhone ? 20 : 24 }
    static var trackInset: CGFloat { contentInset - 12 }
}

/// One explore shelf exactly as Coda builds it
/// (HorizontalPagingScrollView.swift:83-99): a plain
/// horizontal scroll view, the content inset inside the
/// stack, no edge fade. Aloha's Yingxia `ScrollStrip`
/// (GlassKit.swift:106-132) masks 20/28pt fades over both
/// ends, which dissolved the first/last covers on explore
/// (Jack 2026-12-13 screenshot: covers cut at the edges) —
/// Coda has no such mask. No page-level sidebar clearance:
/// the invented safe-area give-back added the sidebar
/// width a second time on Duo outer landscape (the page
/// already sits inside that safe area), pushing the first
/// card a sidebar-width right (Jack dev196, 探索 still
/// misaligned). The sidebar form itself is removed at
/// the root while the chrome bar is up
/// (`AlohaTabFormModifier`), so Coda's shelf stands as-is:
/// content inset 20 inside the stack, nothing added.
/// Wrapping row layout for the empty-query hot words
/// (Jack 2026-12-18): chips flow left to right and wrap
/// to the next line at the proposed width.
private struct AlohaKeywordFlowLayout: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                widest = max(widest, x - spacing)
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        widest = max(widest, x > 0 ? x - spacing : 0)
        return CGSize(width: proposal.width ?? widest,
                      height: subviews.isEmpty ? 0 : y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct AlohaExploreStrip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content
        }
        .scrollClipDisabled()
    }
}

/// Explore page canvas: 沉浸 (Coda mini bar) follows Coda —
/// the system background (white in light mode; Coda paints
/// no canvas of its own, SearchView.swift:432-482 over the
/// window background) — while 经典 keeps Aloha's colour
/// theme canvas. Same split as the detail pages' artwork
/// rule (Jack 2026-12-13: purple theme canvas on explore
/// was wrong against Coda). The accent stays the colour
/// theme's in both modes (chips, chevrons).
private struct AlohaExploreBackdrop: View {
    let immersive: Bool
    let settings: PluginSettings

    var body: some View {
        // Jack 2026-12-13: purple screenshot is our colour theme;
        // keep theme background in both modes, never white.
        ThemeBackdrop(settings: settings)
    }
}

/// SectionHeader (Components.swift:113-145): title2 semibold,
/// chevron 13 semibold accent (theme), spacing tight=4,
/// firstTextBaseline, minHeight headerHeight=44
/// (HomeView.swift:7), zIndex above the horizontal shelf.
/// 排行榜 is its own header (HomeView.swift:429-438): bold,
/// spacing small=8, centre-aligned HStack.
private struct AlohaExploreHeader: View {
    let title: String
    var bold = false
    let accent: Color

    var body: some View {
        HStack(alignment: bold ? .center : .firstTextBaseline, spacing: bold ? 8 : 4) {
            Text(AlohaContentText.display(title))
                .font(.title2.weight(bold ? .bold : .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityAddTraits(.isHeader)
        .zIndex(1)
    }
}

/// HorizontalCardLoadingColumn (HorizontalPagingScrollView
/// .swift:148-165): skeleton cover + title/subtitle bars,
/// spacing small=8, column spacing group=24.
private struct AlohaExploreSkeletonColumn: View {
    var rows = 2
    var width: CGFloat = 148
    var accent: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<rows, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    AlohaExploreSkeletonShape(cornerRadius: min(22, width * 22 / 178), accent: accent)
                        .frame(width: width, height: width)
                    AlohaExploreSkeletonShape(accent: accent)
                        .frame(width: width * 0.8, height: 16)
                    AlohaExploreSkeletonShape(accent: accent)
                        .frame(width: width * 0.6, height: 12)
                }
            }
        }
        .frame(width: width)
        .accessibilityHidden(true)
    }
}

/// ErrorStateView (Cards.swift:169-193), accent = theme.
private struct AlohaExploreErrorState: View {
    let message: String
    let accent: Color
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(accent.opacity(0.6))
            VStack(spacing: 8) {
                Text(L.string("coda.loadFailed")).font(.headline)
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
        .frame(maxWidth: .infinity)
        .padding(40)
    }
}

/// EmptyStateView (Cards.swift:195-217).
private struct AlohaExploreEmptyState: View {
    let icon: String
    let title: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text(title).font(.headline)
        }
        .frame(maxWidth: .infinity)
    }
}

/// CardGrid (Cards.swift:138-165): compact two flexible
/// columns, otherwise fixed 178 columns; column spacing
/// component=16, row spacing group=24. This is Coda's one
/// size-class branch on the explore pages, so it reads the
/// live window trait (LiveScene.swift): Duo inner (regular)
/// gets fixed 178 columns even if SwiftUI's environment
/// class is still the outer screen's compact, which would
/// stretch two flexible columns across the inner width.
private struct AlohaExploreCardGrid<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var liveHorizontal: UserInterfaceSizeClass?
    @ViewBuilder let content: Content

    private var isCompact: Bool {
        (liveHorizontal ?? horizontalSizeClass) == .compact
    }

    private var columns: [GridItem] {
        isCompact
            ? [GridItem(.flexible(), spacing: 16, alignment: .top),
               GridItem(.flexible(), spacing: 16, alignment: .top)]
            : [GridItem(.adaptive(minimum: 178, maximum: 178), spacing: 16, alignment: .top)]
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
            content
        }
        .background {
            LiveTraitsReader { horizontal, _ in
                liveHorizontal = horizontal
            }
        }
    }
}


/// Press feedback (ButtonStyles.swift:68-206): card scale
/// 0.96 / dim 0.85, header 0.97 / 0.5 leading, row highlight
/// primary 0.08; a quick tap pulses 110ms, opening waits 90ms
/// so the dip is seen. Reduce Motion keeps only the dimming.
private struct AlohaExplorePressStyle: PrimitiveButtonStyle {
    var scale: CGFloat = 0.96
    var dimming: Double = 0.85
    var anchor: UnitPoint = .center
    var rowHighlight = false
    var delay = true

    func makeBody(configuration: Configuration) -> some View {
        AlohaExplorePressButton(configuration: configuration, scale: scale,
                                dimming: dimming, anchor: anchor,
                                rowHighlight: rowHighlight, delay: delay)
    }
}

private struct AlohaExplorePressButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let scale: CGFloat
    let dimming: Double
    let anchor: UnitPoint
    let rowHighlight: Bool
    let delay: Bool
    @State private var pulsing = false
    @State private var pulseTask: Task<Void, Never>?
    @State private var actionPending = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(role: configuration.role, action: tap) { configuration.label }
            .buttonStyle(AlohaExplorePressReader(scale: scale, dimming: dimming,
                                                 anchor: anchor, rowHighlight: rowHighlight,
                                                 pulsing: pulsing, reduceMotion: reduceMotion))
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
        let openDelay: Duration = delay ? .milliseconds(90) : .zero
        if openDelay > .zero {
            actionPending = true
        } else {
            trigger()
        }
        pulseTask = Task { @MainActor in
            if openDelay > .zero {
                try? await Task.sleep(for: openDelay)
                actionPending = false
                if !Task.isCancelled { trigger() }
            }
            let remaining = Duration.milliseconds(110) - openDelay
            if remaining > .zero {
                do { try await Task.sleep(for: remaining) } catch { return }
            }
            pulsing = false
        }
    }
}

private struct AlohaExplorePressReader: ButtonStyle {
    let scale: CGFloat
    let dimming: Double
    let anchor: UnitPoint
    let rowHighlight: Bool
    let pulsing: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || pulsing
        if rowHighlight {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.primary.opacity(pressed ? 0.08 : 0))
                )
                .animation(pressed ? .easeOut(duration: 0.08) : .easeOut(duration: 0.35),
                           value: pressed)
        } else {
            configuration.label
                .scaleEffect(pressed && !reduceMotion ? scale : 1, anchor: anchor)
                .opacity(pressed ? dimming : 1)
                .animation(pressed ? .easeOut(duration: 0.12)
                                   : (reduceMotion ? .easeOut(duration: 0.15)
                                                   : .spring(response: 0.35, dampingFraction: 0.7)),
                           value: pressed)
        }
    }
}

/// Page loading on 推荐/探索： Aloha's loading animation
/// (Jack 2026-12-14), not the system spinner — the
/// Settings pattern's breathing dots in the colour
/// theme's accent, Classic style keeping a spinner
/// tinted the same way (`AlohaLoadingMark`, HeroDots.swift;
/// Jack 2026-12-22: use the set pattern).
private struct AlohaBrowseLoading: View {
    let accent: Color
    var label: String?
    var minHeight: CGFloat = 120
    var small = false

    var body: some View {
        VStack(spacing: 12) {
            AlohaLoadingMark(size: small ? 28 : 44, color: accent)
            if let label {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label ?? L.string("lyrics.loadingShort"))
    }
}

/// SkeletonView + SkeletonShimmer (Components.swift:19-66):
/// shape and 1.5s sweep in the colour theme's accent
/// (Jack 2026-12-14), off under Reduce Motion.
private struct AlohaExploreSkeletonShape: View {
    var cornerRadius: CGFloat = 4
    var accent: Color = .secondary
    @ObservedObject private var thermal = AlohaThermalState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var sweeping = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(accent.opacity(0.16))
            .overlay {
                if !reduceMotion, scenePhase == .active, thermal.shimmerAllowed {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, accent.opacity(0.22), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.6)
                            .offset(x: sweeping ? geo.size.width : -geo.size.width * 0.6)
                            .animation(.linear(duration: 1.5).repeatForever(autoreverses: false),
                                       value: sweeping)
                    }
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onAppear {
                DispatchQueue.main.async { sweeping = true }
            }
            .onDisappear { sweeping = false }
    }
}

/// Dense song-row skeletons (MusicLibraryLoadingView
/// horizontal shelf, TrackListScrollView.swift:114-132 +
/// MusicLibraryLoadingRow :136-157): columns of `rows`
/// dense rows (56, artwork 44 radius 6, spacing 1), column
/// width songShelfColumnWidth=357 capped by available-peek
/// 20 on phone, column spacing group=24, inset
/// trackListInset; title bar full text width h20, subtitle
/// bar maxWidth 140 h16, spacing tight=4, trailing 30x10.
private struct AlohaExploreSongSkeletonRows: View {
    let rows: Int
    let horizontalPadding: CGFloat
    var accent: Color = .secondary

    var body: some View {
        GeometryReader { geometry in
            let available = max(1, geometry.size.width - 2 * horizontalPadding)
            let peek: CGFloat = AlohaExploreLayout.isPhone ? 20 : 0
            let columnWidth = max(1, min(357, available - peek))
            let visibleColumns = max(1, Int(ceil(available / (columnWidth + 24))))
            AlohaExploreStrip {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(0..<(visibleColumns + 1), id: \.self) { _ in
                        column.frame(width: columnWidth)
                    }
                }
                .padding(.horizontal, horizontalPadding)
            }
        }
        .frame(height: CGFloat(rows) * 56 + CGFloat(max(0, rows - 1)))
        .accessibilityHidden(true)
    }

    private var column: some View {
        VStack(spacing: 1) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 12) {
                    AlohaExploreSkeletonShape(cornerRadius: 6, accent: accent)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        AlohaExploreSkeletonShape(accent: accent)
                            .frame(maxWidth: .infinity).frame(height: 20)
                        AlohaExploreSkeletonShape(accent: accent)
                            .frame(maxWidth: 140).frame(height: 16)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    AlohaExploreSkeletonShape(cornerRadius: 3, accent: accent).frame(width: 30, height: 10)
                }
                .padding(.horizontal, 12)
                .frame(height: 56)
            }
        }
    }
}

/// StaggeredAppearanceModifier (Components.swift:81-109):
/// opacity + offsetY 16, snappy spring delayed by index,
/// once per item, off under Reduce Motion.
private struct AlohaExploreStaggered: ViewModifier {
    let index: Int
    let id: String
    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    nonisolated(unsafe) private static var animated: Set<String> = []

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible ? 0 : 16)
            .onAppear {
                if reduceMotion || Self.animated.contains(id) {
                    isVisible = true
                    return
                }
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)
                    .delay(min(Double(index) * 0.04, 0.32))) {
                    isVisible = true
                }
                if Self.animated.count > 600 { Self.animated.removeAll() }
                Self.animated.insert(id)
            }
    }
}

extension View {
    fileprivate func alohaExploreStaggered(index: Int, id: String) -> some View {
        modifier(AlohaExploreStaggered(index: index, id: id))
    }
}

/// Shared charts model (HomeViewModel.aggregateToplists,
/// HomeView.swift:20,161-232): one static model for the
/// explore shelf, 排行榜 and provider pages; parallel load
/// mixing incrementally as platforms answer, 1800s gate
/// (force bypasses, failure not cached), preview cache
/// 1800s shared the same way.
@MainActor
final class AlohaToplistsModel: ObservableObject {
    static let shared = AlohaToplistsModel()

    struct Entry: Identifiable {
        let platform: AlohaScriptPlatform
        let chart: AlohaPluginPlaylist
        var id: String { chart.provider + ":" + chart.id }
    }

    @Published private(set) var charts: [Entry] = []
    @Published private(set) var chartsByProvider: [String: [AlohaPluginPlaylist]] = [:]
    @Published private(set) var failedProviders: Set<String> = []
    @Published private(set) var isLoading = false
    @Published private(set) var previews: [String: [AlohaChartPreviewRow]] = [:]
    @Published private(set) var failedPreviews: Set<String> = []

    private var previewFetchedAt: [String: Date] = [:]
    private var previewRequests: Set<String> = []
    private var successfulKey: String?
    private var successfulAt: Date?
    private var inFlightKey: String?
    private var generation = UUID()

    func load(platforms: [AlohaScriptPlatform], force: Bool = false) async {
        let targets = platforms.filter { $0.descriptor.supports("toplists") }
        let key = targets.map { $0.provider + "\u{1}" + $0.activeUserID }.joined(separator: "|")
        if !force {
            if inFlightKey == key { return }
            if successfulKey == key, let successfulAt,
               Date().timeIntervalSince(successfulAt) < 1800 { return }
        }
        generation = UUID()
        let request = generation
        inFlightKey = key
        isLoading = true
        chartsByProvider = chartsByProvider.filter { entry in
            targets.contains { $0.provider == entry.key }
        }
        failedProviders = []
        mix(targets)
        await withTaskGroup(of: (String, [AlohaPluginPlaylist]?).self) { group in
            for platform in targets {
                group.addTask { @MainActor in
                    (platform.provider, try? await platform.toplists())
                }
            }
            for await (provider, list) in group {
                guard generation == request else { continue }
                if let list {
                    chartsByProvider[provider] = list
                    failedProviders.remove(provider)
                } else {
                    failedProviders.insert(provider)
                }
                mix(targets)
            }
        }
        guard generation == request else { return }
        isLoading = false
        inFlightKey = nil
        if failedProviders.isEmpty {
            successfulKey = key
            successfulAt = Date()
        }
    }

    /// Charts take turns by platform (mixToplists,
    /// HomeView.swift:205-213).
    private func mix(_ targets: [AlohaScriptPlatform]) {
        let groups = targets.map { platform in
            (chartsByProvider[platform.provider] ?? []).map {
                Entry(platform: platform, chart: $0)
            }
        }
        charts = (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in
            groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
        }
    }

    func loadPreview(_ platform: AlohaScriptPlatform, _ chart: AlohaPluginPlaylist,
                     force: Bool = false) async {
        let key = chart.provider + ":" + chart.id
        if !force {
            guard !previewRequests.contains(key), !failedPreviews.contains(key) else { return }
            if let fetchedAt = previewFetchedAt[key],
               Date().timeIntervalSince(fetchedAt) < 1800 { return }
        }
        previewRequests.insert(key)
        defer { previewRequests.remove(key) }
        do {
            let rows = try await platform.toplistPreview(chart)
            previews[key] = rows
            previewFetchedAt[key] = Date()
            failedPreviews.remove(key)
            AlohaPluginSongRegistry.shared.remember(rows.map(\.song))
        } catch {
            failedPreviews.insert(key)
        }
    }

    func retryPreview(_ platform: AlohaScriptPlatform, _ chart: AlohaPluginPlaylist) async {
        failedPreviews.remove(chart.provider + ":" + chart.id)
        await loadPreview(platform, chart, force: true)
    }
}

/// One search hit with the platform that served it, so cards
/// open on their own platform (SearchView.swift:714-863).
struct AlohaSearchSongHit: Identifiable {
    let song: AlohaPluginSong
    let platform: AlohaScriptPlatform
    /// Captured at construction (MainActor): the union
    /// hits' nonisolated `label` cannot read the platform's
    /// main actor-isolated `descriptor`.
    let platformShortName: String
    @MainActor init(song: AlohaPluginSong, platform: AlohaScriptPlatform) {
        self.song = song
        self.platform = platform
        self.platformShortName = platform.descriptor.shortName
    }
    var id: String { song.provider + ":" + song.id }
}

struct AlohaSearchArtistHit: Identifiable {
    let artist: AlohaPluginArtist
    let platform: AlohaScriptPlatform
    let platformShortName: String
    @MainActor init(artist: AlohaPluginArtist, platform: AlohaScriptPlatform) {
        self.artist = artist
        self.platform = platform
        self.platformShortName = platform.descriptor.shortName
    }
    var id: String { artist.provider + ":" + artist.id }
}

struct AlohaSearchAlbumHit: Identifiable {
    let album: AlohaPluginAlbum
    let platform: AlohaScriptPlatform
    let platformShortName: String
    @MainActor init(album: AlohaPluginAlbum, platform: AlohaScriptPlatform) {
        self.album = album
        self.platform = platform
        self.platformShortName = platform.descriptor.shortName
    }
    var id: String { album.provider + ":" + album.id }
}

struct AlohaSearchPlaylistHit: Identifiable {
    let playlist: AlohaPluginPlaylist
    let platform: AlohaScriptPlatform
    let platformShortName: String
    @MainActor init(playlist: AlohaPluginPlaylist, platform: AlohaScriptPlatform) {
        self.playlist = playlist
        self.platform = platform
        self.platformShortName = platform.descriptor.shortName
    }
    var id: String { playlist.provider + ":" + playlist.id }
}

/// 探索「综合」union hits (Jack 2026-12-17: 探索搜索有个
/// 综合类，可以是全量）. The Coda form is unchanged
/// (SearchView.swift:271-283 Scope.all, :524-548 picker,
/// AggregateSearch.swift:104-123 per-kind aggregate); only
/// the data widens: beside the installed browsing platform
/// plugins, 综合 also asks everything the classic search
/// asks (MusicSearchView.runSearch) — the host Yingxia
/// catalogs behind their existing gate, extensions,
/// the YouTube plugin and Apple metadata.
/// A single-platform scope never touches these: it stays
/// that plugin alone. Plugin hits keep priority: dedupe is
/// by canonical provider:id (an "aloha-qq" plugin song and
/// the host QQ song with the same id are one hit, the
/// plugin's), plugin results first, host results after in
/// classic order.
enum AlohaExploreUnion {
    /// "aloha-qq" and "qq" are the same channel
    /// (AlohaChannelPlugin.platform); likewise the other
    /// channel ids, apple and youtube.
    static func canonicalProvider(_ provider: String) -> String {
        let channels = ["qq", "netease", "kuwo", "migu", "apple",
                        "spotify", "kugou", "qishui", "youtube"]
        if provider.hasPrefix("aloha-") {
            let bare = String(provider.dropFirst("aloha-".count))
            if channels.contains(bare) { return bare }
        }
        return provider
    }
}

enum AlohaExploreSongHit: Identifiable {
    case plugin(AlohaSearchSongHit)
    /// A playable classic-search track: host channel
    /// (qq/netease/kuwo/migu), extension or
    /// YouTube plugin. The track itself rides along
    /// untouched, so its catalogIDs/source reach the
    /// resolver exactly as classic search queues them
    /// (MusicSearchView.playTracks).
    case track(PlaylistTrack, provider: String, songID: String, label: String)
    /// Apple metadata song: classic behaviour is metadata
    /// only, tap opens its album (MusicSearchView
    /// appleSongs section + openAppleAlbum) — it never
    /// joins the play queue.
    case appleSong(AppleMusicMetadata)

    var provider: String {
        switch self {
        case .plugin(let hit): AlohaExploreUnion.canonicalProvider(hit.song.provider)
        case .track(_, let provider, _, _): provider
        case .appleSong: "apple"
        }
    }
    var label: String {
        switch self {
        case .plugin(let hit): hit.platformShortName
        case .track(_, _, _, let label): label
        case .appleSong: "Apple Music"
        }
    }
    var id: String {
        switch self {
        case .plugin(let hit): provider + ":" + hit.song.id
        case .track(_, _, let songID, _): provider + ":" + songID
        case .appleSong(let song): "apple:" + (song.trackID ?? song.collectionID ?? song.title)
        }
    }
    var isPlugin: Bool { if case .plugin = self { true } else { false } }
    /// The row's display song (AlohaPluginSongRow shape).
    /// Display only for host tracks — playback queues
    /// `queueTrack`, never this song's playlistTrack,
    /// which would drop the host track's catalogIDs.
    var displaySong: AlohaPluginSong {
        switch self {
        case .plugin(let hit):
            hit.song
        case .track(let track, let provider, let songID, _):
            AlohaPluginSong(
                id: songID, title: track.title,
                artists: track.artist ?? "", album: track.album ?? "",
                coverURL: track.coverURL,
                duration: track.durationSeconds ?? 0, fee: 0,
                data: [:], provider: provider)
        case .appleSong(let song):
            AlohaPluginSong(
                id: song.trackID ?? song.collectionID ?? song.title,
                title: song.title, artists: song.artist ?? "",
                album: song.album ?? "", coverURL: song.artworkURL,
                duration: song.durationSeconds ?? 0, fee: 0,
                data: [:], provider: "apple")
        }
    }
    var queueTrack: PlaylistTrack? {
        switch self {
        case .plugin(let hit): hit.song.playlistTrack
        case .track(let track, _, _, _): track
        case .appleSong: nil
        }
    }
    /// An Apple song's album, synthesized as classic
    /// `openAppleAlbum` does; nil without a collection id.
    var appleAlbum: AppleMusicMetadata? {
        guard case .appleSong(let song) = self,
              let collectionID = song.collectionID else { return nil }
        return AppleMusicMetadata(
            kind: .album, collectionID: collectionID,
            title: song.album ?? song.title, artist: song.artist,
            artworkURLString: song.artworkURLString)
    }
}

enum AlohaExploreArtistHit: Identifiable {
    case plugin(AlohaSearchArtistHit)
    /// Host NetEase/Apple artist (AlohaChannelPlugin
    /// hostSearchArtists); opens MusicArtistView.
    case host(MusicArtist, provider: String, label: String)

    var provider: String {
        switch self {
        case .plugin(let hit): AlohaExploreUnion.canonicalProvider(hit.artist.provider)
        case .host(_, let provider, _): provider
        }
    }
    var label: String {
        switch self {
        case .plugin(let hit): hit.platformShortName
        case .host(_, _, let label): label
        }
    }
    var id: String {
        switch self {
        case .plugin(let hit): provider + ":" + hit.artist.id
        case .host(let artist, _, _): provider + ":" + artist.artistID
        }
    }
    var isPlugin: Bool { if case .plugin = self { true } else { false } }
    var displayArtist: AlohaPluginArtist {
        switch self {
        case .plugin(let hit): hit.artist
        case .host(let artist, let provider, _):
            AlohaPluginArtist(id: artist.artistID, name: artist.name,
                              coverURL: artist.artworkURL, provider: provider)
        }
    }
    var route: AlohaBrowseRoute {
        switch self {
        case .plugin(let hit):
            .artist(hit.artist, provider: hit.platform.provider)
        case .host(let artist, _, _):
            .hostArtist(artist)
        }
    }
}

enum AlohaExploreAlbumHit: Identifiable {
    case plugin(AlohaSearchAlbumHit)
    /// Host QQ/NetEase album collection; opens
    /// MusicCollectionView via .collection, as classic
    /// search's selectedCollection does.
    case collection(MusicCollection, label: String)
    /// Host Apple album; opens AppleMusicAlbumView, as
    /// classic search's Apple section does.
    case apple(AppleMusicMetadata)

    var provider: String {
        switch self {
        case .plugin(let hit): AlohaExploreUnion.canonicalProvider(hit.album.provider)
        case .collection(let collection, _): collection.platform.rawValue
        case .apple: "apple"
        }
    }
    var label: String {
        switch self {
        case .plugin(let hit): hit.platformShortName
        case .collection(_, let label): label
        case .apple: "Apple Music"
        }
    }
    var id: String {
        switch self {
        case .plugin(let hit): provider + ":" + hit.album.id
        case .collection(let collection, _): provider + ":" + collection.collectionID
        case .apple(let album): "apple:" + (album.collectionID ?? album.title)
        }
    }
    var isPlugin: Bool { if case .plugin = self { true } else { false } }
    var badgePlatform: AlohaScriptPlatform? {
        if case .plugin(let hit) = self { hit.platform } else { nil }
    }
    var cardPlaylist: AlohaPluginPlaylist {
        switch self {
        case .plugin(let hit):
            AlohaPluginPlaylist(
                id: hit.album.id, title: hit.album.title,
                coverURL: hit.album.coverURL,
                trackCount: hit.album.trackCount ?? 0,
                ownerID: nil, isOwned: nil, isSubscribed: nil,
                data: [:], provider: hit.album.provider)
        case .collection(let collection, _):
            AlohaPluginPlaylist(
                id: collection.collectionID, title: collection.title,
                coverURL: collection.artworkURL,
                trackCount: collection.trackCount ?? 0,
                ownerID: nil, isOwned: nil, isSubscribed: nil,
                data: [:], provider: collection.platform.rawValue)
        case .apple(let album):
            AlohaPluginPlaylist(
                id: album.collectionID ?? album.title, title: album.title,
                coverURL: album.artworkURL,
                trackCount: album.trackCount ?? 0,
                ownerID: nil, isOwned: nil, isSubscribed: nil,
                data: [:], provider: "apple")
        }
    }
    var artistName: String {
        switch self {
        case .plugin(let hit): hit.album.artistName
        case .collection(let collection, _): collection.subtitle ?? ""
        case .apple(let album): album.artist ?? ""
        }
    }
    var route: AlohaBrowseRoute {
        switch self {
        case .plugin(let hit):
            .album(hit.album, provider: hit.platform.provider, current: .explore)
        case .collection(let collection, _):
            .collection(collection)
        case .apple(let album):
            .appleAlbum(album)
        }
    }
}

enum AlohaExplorePlaylistHit: Identifiable {
    case plugin(AlohaSearchPlaylistHit)
    case collection(MusicCollection, label: String)

    var provider: String {
        switch self {
        case .plugin(let hit): AlohaExploreUnion.canonicalProvider(hit.playlist.provider)
        case .collection(let collection, _): collection.platform.rawValue
        }
    }
    var label: String {
        switch self {
        case .plugin(let hit): hit.platformShortName
        case .collection(_, let label): label
        }
    }
    var id: String {
        switch self {
        case .plugin(let hit): provider + ":" + hit.playlist.id
        case .collection(let collection, _): provider + ":" + collection.collectionID
        }
    }
    var isPlugin: Bool { if case .plugin = self { true } else { false } }
    var badgePlatform: AlohaScriptPlatform? {
        if case .plugin(let hit) = self { hit.platform } else { nil }
    }
    var cardPlaylist: AlohaPluginPlaylist {
        switch self {
        case .plugin(let hit): hit.playlist
        case .collection(let collection, _):
            AlohaPluginPlaylist(
                id: collection.collectionID, title: collection.title,
                coverURL: collection.artworkURL,
                trackCount: collection.trackCount ?? 0,
                ownerID: nil, isOwned: nil, isSubscribed: nil,
                data: collection.subtitle.map {
                    [AlohaPluginModels.creatorNameKey: .string($0)]
                } ?? [:],
                provider: collection.platform.rawValue)
        }
    }
    var route: AlohaBrowseRoute {
        switch self {
        case .plugin(let hit):
            .playlist(hit.playlist, provider: hit.platform.provider, current: .explore)
        case .collection(let collection, _):
            .collection(collection)
        }
    }
}

/// Plays the 综合 shelf from an index: the queue is every
/// playable hit on the shelf (plugin + host + extension +
/// YouTube), Apple metadata songs excluded, in
/// shelf order — classic playTracks' ephemeral playlist
/// over the shown list, plugin songs remembered for the
/// resolver as alohaPlayPluginSongs does.
@MainActor
func alohaPlayExploreSongs(_ hits: [AlohaExploreSongHit], at index: Int,
                           title: String, viewModel: AlohaViewModel) {
    guard hits.indices.contains(index), hits[index].queueTrack != nil else { return }
    AlohaPluginSongRegistry.shared.remember(
        hits.compactMap { if case .plugin(let hit) = $0 { hit.song } else { nil } })
    var tracks: [PlaylistTrack] = []
    var queueIndex = 0
    for (offset, hit) in hits.enumerated() {
        guard let track = hit.queueTrack else { continue }
        if offset == index { queueIndex = tracks.count }
        tracks.append(track)
    }
    let playlist = SavedPlaylist(
        playlistId: "explore-\(title)", title: title, sourceInput: "",
        isComplete: true, tracks: tracks, source: tracks.first?.source)
    viewModel.player.play(playlist: playlist, at: queueIndex)
}

/// The 综合 song row's long-press menu: AlohaPluginSongMenu's
/// items/order, over the union hit so host tracks queue,
/// cache and collect as themselves; 查看专辑/歌手 keep the
/// plugin song's credits, an Apple song offers its album.
struct AlohaExploreSongMenu: View {
    let hits: [AlohaExploreSongHit]
    let index: Int
    let title: String
    @ObservedObject var viewModel: AlohaViewModel
    var current: AlohaCoverFlowShortcut = .explore

    private var hit: AlohaExploreSongHit { hits[index] }
    private var pluginSong: AlohaPluginSong? {
        if case .plugin(let pluginHit) = hit { pluginHit.song } else { nil }
    }
    private var album: AlohaPluginAlbum? {
        guard let song = pluginSong,
              let value = song.data[AlohaPluginModels.albumKey],
              let id = value["id"]?.string, !id.isEmpty else { return nil }
        return AlohaPluginAlbum(
            id: id, title: value["name"]?.string ?? song.album,
            artistName: song.artists, coverURL: song.coverURL,
            trackCount: nil, releaseType: nil, releaseDateMS: nil,
            provider: song.provider)
    }
    private var artists: [AlohaPluginArtist] {
        guard let song = pluginSong else { return [] }
        return (song.data[AlohaPluginModels.artistsKey]?.array ?? []).compactMap { credit in
            guard let id = credit["id"]?.string, !id.isEmpty,
                  let name = credit["name"]?.string, !name.isEmpty else { return nil }
            return AlohaPluginArtist(id: id, name: name, coverURL: nil,
                                     provider: song.provider)
        }.prefix(3).map { $0 }
    }
    private var shareURL: URL? {
        if let song = pluginSong { return alohaPluginShareURL(song) }
        return hit.queueTrack.flatMap { NowPlayingMoreMenu.shareURL(for: $0) }
    }

    var spec: AlohaSongMenuSpec {
        var entries: [AlohaSongMenuEntry] = []
        if hit.queueTrack != nil {
            // Apple Music concise form (Jack 2026-12-25),
            // as the plugin/host menus.
            entries += [
                .action(title: L.string("collection.download"),
                        image: "arrow.down.circle", destructive: false,
                        tile: true) {
                    if let song = pluginSong {
                        AlohaPluginSongRegistry.shared.remember([song])
                    }
                    if let track = hit.queueTrack {
                        Task { await viewModel.player.download(track: track) }
                    }
                },
            ]
            if let shareURL { entries.append(.share(shareURL, tile: true)) }
            entries += [
                .divider,
                .action(title: L.string("search.addToPlaylist"),
                        image: "text.badge.plus", destructive: false) {
                    if let song = pluginSong {
                        AlohaPluginSongRegistry.shared.remember([song])
                    }
                    viewModel.addToPlaylistTrack = hit.queueTrack
                },
                .divider,
            ]
        }
        var openAlbum: (() -> Void)?
        if let album, let song = pluginSong {
            openAlbum = {
                viewModel.browseDestination = .album(
                    album, provider: song.provider, current: current)
            }
        } else if let appleAlbum = hit.appleAlbum {
            openAlbum = { viewModel.browseDestination = .appleAlbum(appleAlbum) }
        } else if let song = pluginSong, !song.album.isEmpty {
            openAlbum = { Task { await alohaOpenPluginAlbum(
                song: song, current: current, viewModel: viewModel) } }
        } else if let track = hit.queueTrack,
                  MusicAlbumLookup.canLook(track) || !(track.album ?? "").isEmpty {
            openAlbum = { Task { await viewModel.openAlbum(for: track) } }
        }
        if let openAlbum {
            entries.append(.action(
                title: L.string("collection.viewAlbum"),
                subtitle: (album?.title ?? hit.displaySong.album).isEmpty
                    ? nil
                    : AlohaContentText.display(
                        album?.title ?? hit.displaySong.album),
                image: "opticaldisc", destructive: false,
                handler: openAlbum))
        }
        if hit.queueTrack != nil {
            if artists.isEmpty, let song = pluginSong {
                for name in song.artists.components(separatedBy: " / ")
                    .filter({ !$0.isEmpty }).prefix(3) {
                    entries.append(.action(
                        title: String(format: L.string("coda.songMenu.viewArtist"),
                                      AlohaContentText.display(name)),
                        image: "music.mic", destructive: false) {
                        viewModel.artistDestination = name
                    })
                }
            } else {
                for artist in artists {
                    entries.append(.action(
                        title: String(format: L.string("coda.songMenu.viewArtist"),
                                      AlohaContentText.display(artist.name)),
                        image: "music.mic", destructive: false) {
                        viewModel.browseDestination = .artist(
                            artist, provider: pluginSong?.provider ?? artist.provider)
                    })
                }
            }
        }
        let display = hit.displaySong
        let settings = viewModel.settingsStore.settings
        return AlohaSongMenuSpec(
            coverURL: display.coverURL, title: display.title,
            artist: display.artists, album: album?.title ?? display.album,
            openAlbum: openAlbum, entries: entries,
            panel: settings.themePanel, accent: settings.themeAccent,
            scheme: settings.customScheme, liftsSongCover: true)
    }

    var body: some View { AlohaSongMenuItemsView(entries: spec.entries) }

}

/// The host half of 综合： everything classic search asks
/// besides the browsing platform plugins, in parallel,
/// each source failing alone. Sources and gates are
/// classic's (MusicSearchView.runSearch): the four host
/// channels + QQ/NetEase collections + NetEase/Apple
/// artists + Apple songs/albums only behind the added
/// tvbox official source / 映匣 card
/// (AlohaChannelPlugin.hostAvailable — no source added,
/// no host content, nothing built in), extensions as
/// enabled, YouTube only
/// through its plugin. The browsing plugins themselves
/// are performSearch's half; AlohaGlobalPlugin's global
/// songs are those same plugins, already asked there, so
/// they are not asked twice. YouTube is asked here only
/// when it is not already a browsing platform: classic
/// search reaches it through AlohaYouTubePlugin even with
/// its guest card off, explore's plugin half does not.
@MainActor
enum AlohaHostAggregateSearch {
    struct Failure {
        let provider: String
        let label: String
        let message: String
    }
    struct Result {
        var songs: [AlohaExploreSongHit] = []
        var artists: [AlohaExploreArtistHit] = []
        var albums: [AlohaExploreAlbumHit] = []
        var playlists: [AlohaExplorePlaylistHit] = []
        var failures: [Failure] = []
        var attempted = 0
        var failed = 0
    }
    private struct Partial {
        let order: Int
        var songs: [AlohaExploreSongHit] = []
        var artists: [AlohaExploreArtistHit] = []
        var albums: [AlohaExploreAlbumHit] = []
        var playlists: [AlohaExplorePlaylistHit] = []
        var failure: Failure?
    }

    /// kind nil = the mixed 综合 page (explore caps:
    /// songs 28 / artists 10 / albums 10 / playlists 10
    /// per source, as performSearch asks plugins);
    /// a kind = that kind's full page, host first page
    /// only (classic amounts: channels 30, collections
    /// and cards 50, YouTube 20, Apple 25).
    static func search(query: String, kind: String?,
                       extCatalogs: [any MusicCatalogSource],
                       browsingProviders: Set<String>) async -> Result {
        let mixed = kind == nil
        var jobs: [@MainActor () async -> Partial] = []
        var order = 0
        func nextOrder() -> Int { defer { order += 1 }; return order }

        if mixed || kind == "songs" {
            // Classic channel order QQ, NetEase, Migu, Kuwo
            // (runSearch's merge order).
            for platform in [MusicPlatform.qq, .netease, .migu, .kuwo]
            where AlohaChannelPlugin.hostFallbackAvailable(platform.rawValue) {
                let jobOrder = nextOrder()
                let limit = mixed ? 28 : 30
                jobs.append { @MainActor in
                    do {
                        let tracks = try await AlohaChannelPlugin.hostSearchTracks(
                            platform, query: query, limit: limit)
                        return Partial(order: jobOrder, songs: tracks.map {
                            .track($0, provider: platform.rawValue,
                                   songID: $0.catalogIDs?[platform] ?? $0.videoId,
                                   label: L.platformName(platform))
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: platform.rawValue,
                            label: L.platformName(platform),
                            message: error.localizedDescription))
                    }
                }
            }
            for catalog in extCatalogs {
                let jobOrder = nextOrder()
                let cap = mixed ? 28 : 100
                jobs.append { @MainActor in
                    do {
                        let tracks = try await catalog.search(query, page: 1)
                        return Partial(order: jobOrder, songs: tracks.prefix(cap).map {
                            .track($0, provider: "ext",
                                   songID: $0.catalogIDs?[.ext] ?? $0.videoId,
                                   label: L.platformName(.ext))
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: "ext", label: L.platformName(.ext),
                            message: error.localizedDescription))
                    }
                }
            }
            if AlohaYouTubePlugin.isAvailable, !browsingProviders.contains("youtube") {
                let jobOrder = nextOrder()
                jobs.append { @MainActor in
                    do {
                        let tracks = try await AlohaYouTubePlugin.searchTracks(
                            query: query, limit: 50)
                        return Partial(order: jobOrder, songs: tracks.map {
                            .track($0, provider: "youtube", songID: $0.videoId,
                                   label: "YouTube")
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: "youtube", label: "YouTube",
                            message: error.localizedDescription))
                    }
                }
            }
            if AlohaChannelPlugin.hostFallbackAvailable("apple") {
                let jobOrder = nextOrder()
                jobs.append { @MainActor in
                    do {
                        let songs = try await AlohaChannelPlugin.hostAppleSongs(query: query)
                        return Partial(order: jobOrder, songs: songs.map { .appleSong($0) })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: "apple", label: "Apple Music",
                            message: error.localizedDescription))
                    }
                }
            }
        }
        if mixed || kind == "artists" {
            for id in ["netease", "apple"]
            where AlohaChannelPlugin.hostFallbackAvailable(id) {
                let jobOrder = nextOrder()
                let label = id == "apple" ? "Apple Music" : L.platformName(.netease)
                jobs.append { @MainActor in
                    do {
                        let artists = try await AlohaChannelPlugin.hostSearchArtists(
                            id, query: query)
                        return Partial(order: jobOrder, artists: artists.prefix(10).map {
                            .host($0, provider: id, label: label)
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: id, label: label,
                            message: error.localizedDescription))
                    }
                }
            }
        }
        if mixed || kind == "albums" {
            for id in ["qq", "netease"]
            where AlohaChannelPlugin.hostFallbackAvailable(id) {
                let jobOrder = nextOrder()
                let cap = mixed ? 10 : 50
                let label = L.platformName(MusicPlatform(rawValue: id) ?? .qq)
                jobs.append { @MainActor in
                    do {
                        let collections = try await AlohaChannelPlugin.hostSearchCollections(
                            id, query: query, kind: .album)
                        return Partial(order: jobOrder, albums: collections.prefix(cap).map {
                            .collection($0, label: label)
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: id, label: label,
                            message: error.localizedDescription))
                    }
                }
            }
            if AlohaChannelPlugin.hostFallbackAvailable("apple") {
                let jobOrder = nextOrder()
                let cap = mixed ? 10 : 25
                jobs.append { @MainActor in
                    do {
                        let albums = try await AlohaChannelPlugin.hostAppleAlbums(query: query)
                        return Partial(order: jobOrder, albums: albums.prefix(cap).map {
                            .apple($0)
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: "apple", label: "Apple Music",
                            message: error.localizedDescription))
                    }
                }
            }
        }
        if mixed || kind == "playlists" {
            for id in ["qq", "netease"]
            where AlohaChannelPlugin.hostFallbackAvailable(id) {
                let jobOrder = nextOrder()
                let cap = mixed ? 10 : 50
                let label = L.platformName(MusicPlatform(rawValue: id) ?? .qq)
                jobs.append { @MainActor in
                    do {
                        let collections = try await AlohaChannelPlugin.hostSearchCollections(
                            id, query: query, kind: .playlist)
                        return Partial(order: jobOrder, playlists: collections.prefix(cap).map {
                            .collection($0, label: label)
                        })
                    } catch {
                        return Partial(order: jobOrder, failure: Failure(
                            provider: id, label: label,
                            message: error.localizedDescription))
                    }
                }
            }
        }

        var result = Result()
        result.attempted = jobs.count
        let partials = await withTaskGroup(of: Partial.self) { group in
            for job in jobs {
                group.addTask { @MainActor in await job() }
            }
            var collected: [Partial] = []
            for await partial in group { collected.append(partial) }
            return collected.sorted { $0.order < $1.order }
        }
        for partial in partials {
            result.songs += partial.songs
            result.artists += partial.artists
            result.albums += partial.albums
            result.playlists += partial.playlists
            if let failure = partial.failure {
                result.failures.append(failure)
                result.failed += 1
            }
        }
        return result
    }
}


/// Explore page shell (SearchView.swift:325-501): search
/// field, keyword chips, scope picker and mixed results over
/// the 精选 shelves; 沉浸 paints Coda's system background,
/// 经典 the colour-theme canvas (AlohaExploreBackdrop),
/// no plugin → 「无内容」.

/// 探索 search state, retained like Coda's SearchViewModel:
/// rotation rebuilds the tab container, and page @State
/// took the query and results with it, so 探索 refreshed
/// back to its home (Jack 2026-12-14). One retained
/// instance per surface, never shared across surfaces:
/// the 探索 page, the standalone 全局搜索 page and the
/// music-page embedded search each keep their own query,
/// scope, suggestions and results, so searching in one
/// never shows up in another (Jack 2026-12-17 19:11).
@MainActor
final class AlohaExploreSearchState: ObservableObject {
    static let explore = AlohaExploreSearchState()
    static let globalSearch = AlohaExploreSearchState()
    static let embedded = AlohaExploreSearchState()
    @Published var searchText = ""
    @Published var searchKeywords: [String] = []
    @Published var scopeProvider = ""
    @Published var songHits: [AlohaExploreSongHit] = []
    @Published var artistHits: [AlohaExploreArtistHit] = []
    @Published var albumHits: [AlohaExploreAlbumHit] = []
    @Published var playlistHits: [AlohaExplorePlaylistHit] = []
    @Published var failedNames: [String] = []
    @Published var searchError: String?
    @Published var searching = false
    @Published var hasSearched = false
    @Published var searchGeneration = 0
    @Published var searchNonce = 0
    @Published var immediateSearch = false
}

/// Global search page, split by mini-bar style (Jack
/// 2026-12-17): 沉浸 uses a standalone search page built
/// from the Coda 探索 search elements (SearchView.swift:
/// 328-482 — inline field, keyword chips, scope picker,
/// mixed results) without the explore shelves: an empty
/// query shows only the field and hot keywords, never
/// ExploreShelves (Jack 2026-12-17 17:26). The 探索 page
/// itself keeps its shelves. 经典 keeps the Yingxia global search
/// page (GlobalSearchView, DiscoveryView.swift:121, as
/// MusicSearchView globalSearch). Style switches apply
/// at once through the shared AppStorage key. Used by
/// the app search tab / More card and the plugin
/// auxiliary navigation / More card alike.
struct AlohaGlobalSearchPage: View {
    @ObservedObject var viewModel: AlohaViewModel
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    @State private var query = ""
    @State private var submitToken = 0

    var body: some View {
        if miniBarStyle == .coda {
            AlohaExploreView(viewModel: viewModel, searchOnly: true)
        } else {
            MusicSearchView(viewModel: viewModel, query: $query, submitToken: $submitToken, globalSearch: true)
                .navigationTitle("")
                .alohaHiddenNavigationBarBackground()
                .navigationBarTitleDisplayMode(.inline)
                .scrollDismissesKeyboard(.interactively)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L.string("search.prompt"))
                .onSubmit(of: .search) { submitToken += 1 }
        }
    }
}

struct AlohaExploreView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// Music-page search embedded under the home field
    /// (沉浸， Jack 2026-12-17): the home `.searchable`
    /// drawer stays the one field, so this page hides its
    /// own inline field and title and mirrors the home
    /// query both ways (keyword chips write back).
    var embeddedQuery: Binding<String>? = nil
    /// Standalone search page (沉浸 global search, Jack
    /// 2026-12-17 17:26): same Coda search elements, but an
    /// empty query shows no ExploreShelves （排行榜/货架） —
    /// only the field and hot keywords. Coda has no separate
    /// search-page title (SearchView.swift:357-359 titles the
    /// empty state 探索）, so the empty title uses the existing
    /// five-language 全局搜索 copy.
    var searchOnly = false
    /// Observed directly so a colour-theme change recolours
    /// this page at once (Jack 2026-12-13), like 音乐库.
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { settingsStore.settings.themeAccent }
    /// Theme.Layout.contentInset (Theme.swift:97-104):
    /// idiom-based, phone 20 even on Duo's wide inner screen.
    private var inset: CGFloat { AlohaExploreLayout.contentInset }
    /// Theme.Layout.trackListInset: inset - row inset 12.
    private var trackInset: CGFloat { inset - 12 }

    init(viewModel: AlohaViewModel, embeddedQuery: Binding<String>? = nil,
         searchOnly: Bool = false) {
        self.viewModel = viewModel
        self.embeddedQuery = embeddedQuery
        self.searchOnly = searchOnly
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
        _state = ObservedObject(wrappedValue: embeddedQuery != nil
                                ? AlohaExploreSearchState.embedded
                                : searchOnly
                                ? AlohaExploreSearchState.globalSearch
                                : AlohaExploreSearchState.explore)
    }
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @ObservedObject private var state: AlohaExploreSearchState
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFocused: Bool
    private var searchText: String {
        get { state.searchText } nonmutating set { state.searchText = newValue }
    }
    private var searchKeywords: [String] {
        get { state.searchKeywords } nonmutating set { state.searchKeywords = newValue }
    }
    /// Scope: "" = 综合， otherwise a provider id
    /// (SearchSession.Scope, SearchView.swift:265-283).
    private var scopeProvider: String {
        get { state.scopeProvider } nonmutating set { state.scopeProvider = newValue }
    }
    private var songHits: [AlohaExploreSongHit] {
        get { state.songHits } nonmutating set { state.songHits = newValue }
    }
    private var artistHits: [AlohaExploreArtistHit] {
        get { state.artistHits } nonmutating set { state.artistHits = newValue }
    }
    private var albumHits: [AlohaExploreAlbumHit] {
        get { state.albumHits } nonmutating set { state.albumHits = newValue }
    }
    private var playlistHits: [AlohaExplorePlaylistHit] {
        get { state.playlistHits } nonmutating set { state.playlistHits = newValue }
    }
    private var failedNames: [String] {
        get { state.failedNames } nonmutating set { state.failedNames = newValue }
    }
    private var searchError: String? {
        get { state.searchError } nonmutating set { state.searchError = newValue }
    }
    private var searching: Bool {
        get { state.searching } nonmutating set { state.searching = newValue }
    }
    private var hasSearched: Bool {
        get { state.hasSearched } nonmutating set { state.hasSearched = newValue }
    }
    private var searchGeneration: Int {
        get { state.searchGeneration } nonmutating set { state.searchGeneration = newValue }
    }
    private var searchNonce: Int {
        get { state.searchNonce } nonmutating set { state.searchNonce = newValue }
    }
    private var immediateSearch: Bool {
        get { state.immediateSearch } nonmutating set { state.immediateSearch = newValue }
    }

    private var platforms: [AlohaScriptPlatform] { manager.browsingPlatforms }
    @MainActor
    private var categories: [AlohaExploreCategory] { AlohaExploreCategory.all(of: platforms) }
    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var platformsKey: String { platforms.map(\.provider).joined(separator: "|") }
    private var hasSuggestions: Bool {
        platforms.contains { $0.has("search@1", "suggestions") }
    }
    private var resultsEmpty: Bool {
        songHits.isEmpty && artistHits.isEmpty && albumHits.isEmpty && playlistHits.isEmpty
    }

    /// The page's large title, dynamic as the old
    /// navigation title was (SearchView.swift:
    /// 357-359): 探索 / 全局搜索 empty, the query
    /// while searching. Embedded under the music
    /// page there is none — the home title stands.
    private var pageLargeTitle: String {
        trimmedQuery.isEmpty
            ? L.string(searchOnly ? "more.globalSearch" : "coda.explore")
            : String(format: L.string("coda.search.titleFormat"), searchText)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if embeddedQuery == nil {
                    // In-page large title (Jack
                    // 2026-12-25); stack spacing 20
                    // folded to the 12pt gap below.
                    AlohaPageLargeTitle(title: pageLargeTitle)
                        .padding(.horizontal, inset)
                        .padding(.bottom, -8)
                    searchField
                        .padding(.horizontal, inset)
                }
                if hasSuggestions {
                    keywordChips
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("searchKeywordChips")
                        .accessibilityLabel(searchText.isEmpty
                                            ? L.string("coda.search.hot")
                                            : L.string("coda.search.suggestions"))
                        .accessibilityHidden(searchKeywords.isEmpty)
                }
                if !trimmedQuery.isEmpty {
                    if !platforms.isEmpty { scopePicker }
                    searchResults
                } else if platforms.isEmpty || searchOnly {
                    EmptyView()
                } else {
                    // ExploreShelves (ExploreShelves.swift:5-22):
                    // LazyVStack spacing sectionSpacing=32.
                    LazyVStack(alignment: .leading, spacing: 32) {
                        if platforms.contains(where: { $0.descriptor.supports("toplists") }) {
                            AlohaExploreToplists(platforms: platforms, viewModel: viewModel,
                                                 accent: accent, inset: inset)
                        }
                        ForEach(categories) { category in
                            AlohaExploreCategoryShelf(category: category, viewModel: viewModel,
                                                      accent: accent, inset: inset)
                        }
                    }
                }
                Color.clear.frame(height: 8)
            }
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlohaExploreBackdrop(immersive: immersive, settings: settingsStore.settings) }
        .tint(accent)
        // Empty bar title: no collapsing title bar
        // (Jack 2026-12-25); the dynamic large
        // title is in the content above.
        .navigationTitle("")
                         .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        #if !ALOHA_APP
        .alohaSettingsGearToolbar(
            shows: !AlohaPluginNavPathStore.shared.showSettings) {
            AlohaPluginNavPathStore.shared.settingsRoute = nil
            AlohaPluginNavPathStore.shared.settingsStartsAtMusic = false
            AlohaPluginNavPathStore.shared.showSettings = true
        }
        #endif
        .alohaPlayerInset(player: viewModel.player)
        .task(id: platformsKey) {
            guard !searchOnly else { return }
            // ExploreCatalog.load (AggregateExplore.swift:64-77):
            // dynamic shelves arrive per platform; categories
            // recompute from browsingPlatforms, no page rebuild.
            // Deferred past the page push: cached shelves show
            // at once, the refresh must not compete with the
            // switch animation (Jack 2026-12-13: switching
            // laggier than before).
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            for platform in platforms {
                _ = await platform.refreshExploreShelves()
            }
        }
        .task(id: platformsKey + "\u{1}" + searchText) {
            await loadKeywords()
        }
        .task(id: searchTaskKey) {
            guard !trimmedQuery.isEmpty else { return }
            // Input-as-you-type debounce 400ms
            // (SearchView.swift:654-659); chip/submit/retry
            // search immediately.
            if immediateSearch {
                immediateSearch = false
            } else {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            }
            await performSearch()
        }
        .onChange(of: searchText) { _, _ in
            // Clear resets everything (SearchViewModel.reset).
            searchGeneration += 1
            clearResults()
            if trimmedQuery.isEmpty { scopeProvider = "" }
            searching = !trimmedQuery.isEmpty
        }
        .onChange(of: scopeProvider) { _, _ in
            searchGeneration += 1
            clearResults()
            searching = !trimmedQuery.isEmpty
        }
        .onChange(of: platformsKey) { _, _ in
            if !scopeProvider.isEmpty,
               !platforms.contains(where: { $0.provider == scopeProvider }),
               !(scopeProvider == "youtube" && AlohaYouTubePlugin.isAvailable) {
                scopeProvider = ""
            }
        }
        .onAppear {
            if let embeddedQuery, state.searchText != embeddedQuery.wrappedValue {
                state.searchText = embeddedQuery.wrappedValue
            }
        }
        .onChange(of: embeddedQuery?.wrappedValue) { _, newValue in
            if let newValue, newValue != state.searchText {
                state.searchText = newValue
            }
        }
        .onChange(of: state.searchText) { _, newValue in
            if let embeddedQuery, embeddedQuery.wrappedValue != newValue {
                embeddedQuery.wrappedValue = newValue
            }
        }
    }

    private var searchTaskKey: String {
        platformsKey + "\u{1}" + searchText + "\u{1}" + scopeProvider + "\u{1}" + String(searchNonce)
    }

    private func clearResults() {
        songHits = []
        artistHits = []
        albumHits = []
        playlistHits = []
        failedNames = []
        searchError = nil
        hasSearched = false
    }

    /// Inline search field (SearchView.swift:398-430):
    /// spacing small=8, leading component=16, trailing 16/4,
    /// minHeight 48, primary 0.06 radius 12, clear 44.
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L.string("coda.searchPrompt"), text: $state.searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit {
                    searchFocused = false
                    immediateSearch = true
                    searchNonce += 1
                }
                .accessibilityLabel(L.string("coda.searchPrompt"))
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(AlohaExplorePressStyle(scale: 0.9, dimming: 0.7, delay: false))
                .accessibilityLabel(L.string("coda.clearSearch"))
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, searchText.isEmpty ? 16 : 4)
        .frame(minHeight: 48)
        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("iPadSearchBar")
        .zIndex(1)
    }

    /// Keyword chips (SearchView.swift:486-510): the row
    /// always keeps one chip's height, bordered chips
    /// minWidth 52, spacing 12, content inset. Coda's chips
    /// are all tinted by the app accent (CodaApp.swift:23
    /// `.tint(Theme.accent)` over `.bordered`); here the
    /// tint is the colour theme's accent, put on every chip
    /// itself so no chip falls back to untinted grey.
    private var keywordChips: some View {
        Group {
            if trimmedQuery.isEmpty && (searchOnly || embeddedQuery != nil) {
                // No query yet on the global-search page
                // (Jack 2026-12-18): hot words wrap across
                // the full screen width instead of scrolling
                // off in one row. The explore page keeps the
                // single scrolling row (Jack 2026-12-18
                // 21:44: 探索页的不跟全局搜索).
                AlohaKeywordFlowLayout(spacing: 12) {
                    ForEach(searchKeywords, id: \.self) { keyword in
                        keywordChip(keyword)
                    }
                }
                .padding(.horizontal, inset)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ZStack(alignment: .leading) {
                    Button(L.string("coda.search.hot")) {}
                        .buttonStyle(.bordered).tint(accent).hidden()
                    AlohaExploreStrip {
                        HStack(spacing: 12) {
                            ForEach(searchKeywords, id: \.self) { keyword in
                                keywordChip(keyword)
                            }
                        }
                        .padding(.horizontal, inset)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(.easeOut(duration: 0.2), value: searchKeywords)
    }

    private func keywordChip(_ keyword: String) -> some View {
        Button { applyKeyword(keyword) } label: {
            Text(keyword).frame(minWidth: 52)
        }
        .buttonStyle(.bordered)
        .tint(accent)
    }

    /// End text input before replacing the query, then search
    /// at once (SearchView.swift:528-535: Coda also sets the
    /// session query explicitly, so the search runs even if
    /// the field's input session keeps its own text). Aloha's
    /// search is driven by searchText alone, so the keyword
    /// is applied on the next runloop turn, after the field
    /// has resigned: setting it synchronously let the ending
    /// input session write its old text back over the chip
    /// word, and the tap searched nothing (Jack 2026-12-19,
    /// 沉浸 global search).
    private func applyKeyword(_ keyword: String) {
        searchFocused = false
        DispatchQueue.main.async {
            immediateSearch = true
            searchText = keyword
            searchNonce += 1
        }
    }

    /// Debounce 250ms, limit 8, current word filtered out
    /// (SearchView.swift:361-373).
    private func loadKeywords() async {
        searchKeywords = []
        let keyword = trimmedQuery
        let sources = platforms.filter { $0.has("search@1", "suggestions") }
        guard !sources.isEmpty else { return }
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        // Coda reads one current provider's hot words
        // (SearchView.swift:361-373); Aloha aggregates, so
        // merge every browsing platform's words (deduped,
        // first-seen order) up to the same 8 — returning the
        // first platform's list alone left the row with a
        // single chip when that platform suggested one word.
        var merged: [String] = []
        for platform in sources {
            guard !Task.isCancelled, keyword == trimmedQuery else { return }
            if let items = try? await platform.searchSuggestions(keyword: keyword, limit: 8) {
                for word in items where word != keyword && !merged.contains(word) {
                    merged.append(word)
                }
                if merged.count >= 8 { break }
            }
        }
        guard !Task.isCancelled, keyword == trimmedQuery else { return }
        searchKeywords = Array(merged.prefix(8))
    }

    /// Scope row (SearchView.swift:537-548): 综合 +
    /// platform short names in Coda's segmented form. A
    /// segmented Picker never scrolls — it compresses and
    /// truncates its segments to the screen width, so with
    /// many platforms the later ones cannot be reached
    /// (Jack 2026-12-19). The same segmented track is
    /// therefore laid out at its natural width inside a
    /// horizontal scroller, like the keyword chips above
    /// it (SearchView.swift:500-515), and the selected
    /// segment is scrolled into view.
    private var scopePicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    scopeSegment(title: L.string("coda.search.all"), provider: "")
                    ForEach(platforms, id: \.provider) { platform in
                        scopeSegment(title: platform.descriptor.shortName,
                                     provider: platform.provider)
                    }
                    // Search needs no account (Coda
                    // searchProviders = every platform): the
                    // YouTube scope stays offered even when
                    // its guest card is off / signed out, so
                    // 沉浸 can search YouTube alone instead
                    // of only buried in 综合 (Jack
                    // 2026-12-24).
                    if AlohaYouTubePlugin.isAvailable,
                       !platforms.contains(where: { $0.provider == "youtube" }) {
                        scopeSegment(title: "YouTube", provider: "youtube")
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.08), in: Capsule())
                .padding(.horizontal, inset)
            }
            .scrollClipDisabled()
            .onAppear { proxy.scrollTo(scopeScrollID(scopeProvider), anchor: .center) }
            .onChange(of: scopeProvider) { _, newValue in
                withAnimation(.snappy) {
                    proxy.scrollTo(scopeScrollID(newValue), anchor: .center)
                }
            }
        }
        .accessibilityIdentifier("searchScopePicker")
    }

    private func scopeScrollID(_ provider: String) -> String {
        provider.isEmpty ? "scope-all" : "scope-\(provider)"
    }

    private func scopeSegment(title: String, provider: String) -> some View {
        let selected = scopeProvider == provider
        return Button {
            withAnimation(.snappy) { scopeProvider = provider }
        } label: {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 28)
                .background(selected
                            ? (colorScheme == .dark ? Color(white: 0.32) : Color.white)
                            : Color.clear,
                            in: Capsule())
                .shadow(color: selected ? Color.black.opacity(0.12) : .clear,
                        radius: 2, y: 1)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .id(scopeScrollID(provider))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 32) {
            if let searchError {
                // All platforms failed (SearchView.swift:633-635).
                AlohaExploreErrorState(message: searchError, accent: accent) {
                    immediateSearch = true
                    searchNonce += 1
                }
                .frame(minHeight: 300)
                .padding(.horizontal, inset)
            } else {
                if !failedNames.isEmpty {
                    // Partial failure keeps the results
                    // (SearchView.swift:662-672).
                    HStack(spacing: 12) {
                        Text(String(format: L.string("coda.search.failedPlatforms"),
                                    failedNames.joined(separator: "、")))
                            .foregroundStyle(.secondary)
                        Button(L.string("coda.retry")) {
                            immediateSearch = true
                            searchNonce += 1
                        }
                    }
                    .font(.subheadline)
                    .padding(.horizontal, inset)
                }
                if searching, resultsEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        searchHeader(L.string("coda.search.songs"), kind: "songs", minHeight: 36)
                        AlohaExploreSongSkeletonRows(rows: 5, horizontalPadding: trackInset, accent: accent)
                    }
                } else if resultsEmpty, hasSearched {
                    AlohaExploreEmptyState(icon: "magnifyingglass",
                                           title: L.string("coda.noResults"))
                        .frame(minHeight: 300)
                } else {
                    if !songHits.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            searchHeader(L.string("coda.search.songs"), kind: "songs", minHeight: 36)
                            songShelf
                        }
                    }
                    if !artistHits.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            searchHeader(L.string("coda.search.artists"), kind: "artists")
                            AlohaExploreStrip {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(artistHits) { hit in
                                        NavigationLink(value: hit.route) {
                                            AlohaExploreArtistCard(
                                                artist: hit.displayArtist,
                                                side: 128, accent: accent,
                                                subtitle: scopeProvider.isEmpty ? hit.label : nil)
                                        }
                                        .buttonStyle(AlohaExplorePressStyle())
                                    }
                                }
                                .padding(.horizontal, inset)
                            }
                        }
                    }
                    if !albumHits.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            searchHeader(L.string("coda.search.albums"), kind: "albums")
                            AlohaExploreStrip {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(albumHits) { hit in
                                        NavigationLink(value: hit.route) {
                                            AlohaPluginPlaylistCard(
                                                playlist: hit.cardPlaylist,
                                                subtitle: scopeProvider.isEmpty
                                                    ? [hit.artistName, hit.label]
                                                        .filter { !$0.isEmpty }
                                                        .joined(separator: " · ")
                                                    : hit.artistName,
                                                width: 148,
                                                badgePlatform: scopeProvider.isEmpty ? hit.badgePlatform : nil,
                                                badgeProvider: scopeProvider.isEmpty && hit.badgePlatform == nil
                                                    ? hit.provider : nil,
                                                badgeLabel: hit.label,
                                                codaCover: true,
                                                reservesTitleSpace: false, placeholderAccent: accent, zoomID: hit.route.coverZoomID, zoomNamespace: viewModel.player.zoomNamespace)
                                        }
                                        .buttonStyle(AlohaExplorePressStyle())
                                        .alohaSongMenu(spec: hit.cardMenuSpec(viewModel: viewModel)) {
                                            viewModel.browseDestination = hit.route
                                        }
                                    }
                                }
                                .padding(.horizontal, inset)
                            }
                        }
                    }
                    if !playlistHits.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            searchHeader(L.string("coda.search.playlists"), kind: "playlists")
                            AlohaExploreStrip {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(playlistHits) { hit in
                                        NavigationLink(value: hit.route) {
                                            AlohaPluginPlaylistCard(
                                                playlist: hit.cardPlaylist, width: 148,
                                                badgePlatform: scopeProvider.isEmpty ? hit.badgePlatform : nil,
                                                badgeProvider: scopeProvider.isEmpty && hit.badgePlatform == nil
                                                    ? hit.provider : nil,
                                                badgeLabel: hit.label,
                                                showsPlayCount: true, codaCover: scopeProvider.isEmpty ? false : true, placeholderAccent: accent, zoomID: hit.route.coverZoomID, zoomNamespace: viewModel.player.zoomNamespace)
                                        }
                                        .buttonStyle(AlohaExplorePressStyle())
                                        .alohaSongMenu(spec: hit.cardMenuSpec(viewModel: viewModel)) {
                                            viewModel.browseDestination = hit.route
                                        }
                                    }
                                }
                                .padding(.horizontal, inset)
                            }
                        }
                    }
                }
            }
        }
    }

    private func songRow(_ index: Int) -> some View {
        AlohaPluginSongRow(
            song: songHits[index].displaySong, accent: accent,
            isCurrent: songHits[index].queueTrack != nil
                && viewModel.player.currentTrack?.videoId == songHits[index].queueTrack?.videoId,
            isPlaying: viewModel.player.isPlaying, dense: true,
            platformLabel: scopeProvider.isEmpty ? songHits[index].label : nil)
    }

    /// Song results are a horizontal shelf, not a list
    /// (MusicTrackPanel scrollsHorizontally, SearchView
    /// .swift:750-756 + TrackListScrollView.swift:219-260):
    /// 5 dense rows per column (SearchLayout.songRows=5,
    /// SearchView.swift:860-863), row spacing 1, column
    /// width 357 capped by available-peek 20 on phone,
    /// column spacing group=24, inset trackListInset,
    /// no panel padding (showsHorizontalPanel false).
    private var songShelf: some View {
        GeometryReader { geometry in
            let rows = min(5, songHits.count)
            let available = max(1, geometry.size.width - 2 * trackInset)
            let peek: CGFloat = AlohaExploreLayout.isPhone && songHits.count > rows ? 20 : 0
            let columnWidth = max(1, min(357, available - peek))
            AlohaExploreStrip {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(0..<((songHits.count + rows - 1) / rows), id: \.self) { column in
                        VStack(spacing: 1) {
                            ForEach(column * rows..<min(column * rows + rows, songHits.count),
                                    id: \.self) { index in
                                // Apple metadata song: tap opens
                                // its album, classic behaviour;
                                // every playable hit plays the
                                // whole shelf queue.
                                Group {
                                    if let appleAlbum = songHits[index].appleAlbum {
                                        NavigationLink(value: AlohaBrowseRoute.appleAlbum(appleAlbum)) {
                                            songRow(index)
                                        }
                                    } else {
                                        Button {
                                            alohaPlayExploreSongs(songHits, at: index,
                                                                  title: trimmedQuery, viewModel: viewModel)
                                        } label: {
                                            songRow(index)
                                        }
                                    }
                                }
                                .buttonStyle(AlohaExplorePressStyle(rowHighlight: true))
                                .alohaSongMenu(spec: AlohaExploreSongMenu(hits: songHits, index: index, title: trimmedQuery, viewModel: viewModel, current: .explore).spec) { if let appleAlbum = songHits[index].appleAlbum { viewModel.browseDestination = .appleAlbum(appleAlbum) } else { alohaPlayExploreSongs(songHits, at: index, title: trimmedQuery, viewModel: viewModel) } }
                            }
                        }
                        .frame(width: columnWidth)
                    }
                }
                .padding(.horizontal, trackInset)
            }
        }
        .frame(height: CGFloat(min(5, songHits.count)) * 56
               + CGFloat(max(0, min(5, songHits.count) - 1)))
    }

    /// Section header: title2 semibold (SectionHeader,
    /// Components.swift:113-151), firstTextBaseline, isHeader.
    /// Only the songs header reserves songHeaderHeight=36
    /// (SearchView.swift:698-702); the Shelf headers
    /// (歌手/专辑/歌单, Cards.swift:97-109) take their
    /// natural title height.
    private func searchHeader(_ title: String, kind: String? = nil,
                              minHeight: CGFloat? = nil) -> some View {
        // SectionHeader with action (Components.swift:113-151):
        // chevron 13 semibold accent, spacing tight=4.
        Group {
            if let kind {
                NavigationLink(value: AlohaBrowseRoute.searchKind(
                    kind: kind, query: trimmedQuery, scope: scopeProvider)) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(title).font(.title2.weight(.semibold))
                            .foregroundStyle(.primary).lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(AlohaExplorePressStyle(scale: 0.97, dimming: 0.5, anchor: .leading))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.title2.weight(.semibold))
                        .foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .padding(.horizontal, inset)
        .accessibilityAddTraits(.isHeader)
        .zIndex(1)
    }

    private struct PlatformSearchResult {
        let platform: AlohaScriptPlatform
        var songs: [AlohaSearchSongHit] = []
        var artists: [AlohaSearchArtistHit] = []
        var albums: [AlohaSearchAlbumHit] = []
        var playlists: [AlohaSearchPlaylistHit] = []
        var attempted = false
        var failed = false
        var message: String?
    }

    /// 综合 search (SearchView.swift:132-145): songs 28 /
    /// artists 10 / albums 10 / playlists 10 per platform in
    /// parallel, kinds only where the plugin offers them,
    /// dedupe provider:id, scope filters to one platform.
    /// Generation guard: a stale answer never overwrites.
    /// 综合 (scope "") is the full union (Jack 2026-12-17):
    /// the browsing plugins above plus the host half
    /// (AlohaHostAggregateSearch — host Yingxia catalogs
    /// behind their gate, extensions, YouTube,
    /// Apple), started in parallel with the plugins, merged
    /// plugin-first with canonical provider:id dedupe, so
    /// no plugin installed still searches the host, and a
    /// platform scope stays that plugin alone. A failure is
    /// named only when its provider contributed nothing
    /// from either half; the error state needs every
    /// attempted source failed and no results.
    private func performSearch() async {
        let keyword = trimmedQuery
        let scope = scopeProvider
        guard !keyword.isEmpty else { return }
        searching = true
        var targets = scope.isEmpty ? platforms
            : platforms.filter { $0.provider == scope }
        if scope == "youtube", targets.isEmpty,
           let youtube = AlohaYouTubePlugin.platform {
            targets = [youtube]
        }
        let extCatalogs = scope.isEmpty ? viewModel.extSources.catalogs() : []
        let browsingProviders = Set(platforms.map {
            AlohaExploreUnion.canonicalProvider($0.provider)
        })
        let hostTask = Task { @MainActor in
            scope.isEmpty
                ? await AlohaHostAggregateSearch.search(
                    query: keyword, kind: nil, extCatalogs: extCatalogs,
                    browsingProviders: browsingProviders)
                : AlohaHostAggregateSearch.Result()
        }
        var byProvider: [String: PlatformSearchResult] = [:]
        await withTaskGroup(of: PlatformSearchResult.self) { group in
            for platform in targets {
                group.addTask { @MainActor in
                    await Self.searchPlatform(platform, keyword: keyword)
                }
            }
            for await result in group {
                byProvider[result.platform.provider] = result
            }
        }
        let host = await hostTask.value
        // Keyword + scope identify the current search. The
        // generation counter also bumps in onChange(of:
        // searchText), which a chip tap triggers together
        // with the immediate search: comparing it here could
        // discard that search's results and leave `searching`
        // set forever (skeleton never clears, Jack
        // 2026-12-19). A stale answer for a superseded query
        // or scope still fails the two checks below.
        guard keyword == trimmedQuery,
              scope == scopeProvider else { return }
        let ordered = targets.compactMap { byProvider[$0.provider] }
        var seenSongs = Set<String>()
        let allSongs = (ordered.flatMap { $0.songs.map(AlohaExploreSongHit.plugin) }
                    + host.songs)
            .filter { seenSongs.insert($0.id).inserted }
        // 综合 only: round-robin by provider so every
        // source (YouTube included) shows in the first
        // shelf columns instead of after each earlier
        // platform's whole page (Jack 2026-12-24:
        // YouTube videos could not be found). A single
        // platform scope keeps that platform's order.
        if scope.isEmpty {
            var queues: [[AlohaExploreSongHit]] = []
            var queueIndex: [String: Int] = [:]
            for hit in allSongs {
                if let index = queueIndex[hit.provider] {
                    queues[index].append(hit)
                } else {
                    queueIndex[hit.provider] = queues.count
                    queues.append([hit])
                }
            }
            var interleaved: [AlohaExploreSongHit] = []
            var round = 0
            while interleaved.count < allSongs.count {
                for queue in queues where round < queue.count {
                    interleaved.append(queue[round])
                }
                round += 1
            }
            songHits = interleaved
        } else {
            songHits = allSongs
        }
        var seenArtists = Set<String>()
        artistHits = (ordered.flatMap { $0.artists.map(AlohaExploreArtistHit.plugin) }
                      + host.artists)
            .filter { seenArtists.insert($0.id).inserted }
        var seenAlbums = Set<String>()
        albumHits = (ordered.flatMap { $0.albums.map(AlohaExploreAlbumHit.plugin) }
                     + host.albums)
            .filter { seenAlbums.insert($0.id).inserted }
        var seenPlaylists = Set<String>()
        playlistHits = (ordered.flatMap { $0.playlists.map(AlohaExplorePlaylistHit.plugin) }
                        + host.playlists)
            .filter { seenPlaylists.insert($0.id).inserted }
        // Providers that contributed a hit from either half:
        // their other half failing is not named (the union
        // filled it), every other failure keeps the existing
        // partial-failure banner (SearchView.swift:662-672).
        let contributed = Set(songHits.map(\.provider)
                              + artistHits.map(\.provider)
                              + albumHits.map(\.provider)
                              + playlistHits.map(\.provider))
        var failureNames: [String] = []
        var failureMessages: [String] = []
        for result in ordered where result.attempted && result.failed {
            let provider = AlohaExploreUnion.canonicalProvider(result.platform.provider)
            if let message = result.message { failureMessages.append(message) }
            if !contributed.contains(provider),
               !failureNames.contains(result.platform.descriptor.shortName) {
                failureNames.append(result.platform.descriptor.shortName)
            }
        }
        for failure in host.failures {
            failureMessages.append(failure.message)
            if !contributed.contains(failure.provider),
               !failureNames.contains(failure.label) {
                failureNames.append(failure.label)
            }
        }
        let attemptedCount = ordered.filter(\.attempted).count + host.attempted
        let failedCount = ordered.filter { $0.attempted && $0.failed }.count
            + host.failed
        if attemptedCount > 0, failedCount == attemptedCount, resultsEmpty {
            searchError = failureMessages.first ?? L.string("coda.networkFailed")
            failedNames = []
        } else {
            searchError = nil
            failedNames = failureNames
        }
        AlohaPluginSongRegistry.shared.remember(
            songHits.compactMap { if case .plugin(let hit) = $0 { hit.song } else { nil } })
        searching = false
        hasSearched = true
    }

    @MainActor
    private static func searchPlatform(_ platform: AlohaScriptPlatform,
                                       keyword: String) async -> PlatformSearchResult {
        var result = PlatformSearchResult(platform: platform)
        if platform.has("search@1", "searchSongs") {
            result.attempted = true
            do {
                result.songs = try await (platform.provider == "youtube"
                    ? platform.searchYouTubeSongs(keyword: keyword, limit: 50)
                    : platform.searchSongs(keyword: keyword, limit: 28))
                    .map { AlohaSearchSongHit(song: $0, platform: platform) }
            } catch {
                result.failed = true
                result.message = error.localizedDescription
            }
        }
        if platform.has("search@1", "searchArtists") {
            result.attempted = true
            do {
                result.artists = try await platform.searchArtists(keyword: keyword, limit: 10)
                    .map { AlohaSearchArtistHit(artist: $0, platform: platform) }
            } catch {
                result.failed = true
                result.message = error.localizedDescription
            }
        }
        if platform.has("search@1", "searchAlbums") {
            result.attempted = true
            do {
                result.albums = try await platform.searchAlbums(keyword: keyword, limit: 10)
                    .map { AlohaSearchAlbumHit(album: $0, platform: platform) }
            } catch {
                result.failed = true
                result.message = error.localizedDescription
            }
        }
        if platform.has("search@1", "searchPlaylists") {
            result.attempted = true
            do {
                result.playlists = try await platform.searchPlaylists(keyword: keyword, limit: 10)
                    .map { AlohaSearchPlaylistHit(playlist: $0, platform: platform) }
            } catch {
                result.failed = true
                result.message = error.localizedDescription
            }
        }
        return result
    }
}

/// Artist card (SearchView.swift:805-824): cover side
/// SearchLayout.artistSize=128 at every width, spacing
/// small=8, body-medium name. Avatar circular (batchMP,
/// Jack 2026-12-29 14:51 HST: 沉浸风格搜索歌曲出来的
/// 歌手列表不是圆形头像), same circle as the 推荐歌手
/// shelf (Jack 2026-12-25), not radius artist=12. This
/// one card serves the search page's artist shelf and
/// the artists kind list, so both go circular together.
private struct AlohaExploreArtistCard: View {
    let artist: AlohaPluginArtist
    let side: CGFloat
    var accent: Color = .secondary
    /// 探索「综合」platform label under the name (Jack
    /// 2026-12-17), caption secondary like the album
    /// card's subtitle (CoverCardBody:339-346). Nil in a
    /// single-platform scope, card unchanged there.
    var subtitle: String?

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if let cover = artist.coverURL {
                    CachedCoverImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        accent.opacity(0.18)
                    }
                } else {
                    ZStack {
                        accent.opacity(0.18)
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(accent)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipped()
            .clipShape(Circle())
            VStack(spacing: 2) {
                Text(AlohaContentText.display(artist.name)).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(width: side)
        .contentShape(.rect)
    }
}

/// Charts shelf on explore (ExploreShelves.swift:25-52 +
/// HomeToplistsSection, HomeView.swift:390-465): header
/// spacing headerSpacing=16, column width
/// songShelfColumnWidth=357 capped by available-peek 20,
/// strip spacing group=24, track inset = inset-12, dense
/// rows 56/artwork 44. Shared AlohaToplistsModel.
private struct AlohaExploreToplists: View {
    let platforms: [AlohaScriptPlatform]
    @ObservedObject var viewModel: AlohaViewModel
    let accent: Color
    let inset: CGFloat
    @ObservedObject private var model = AlohaToplistsModel.shared

    /// toplistHeight: header row 56 + gap 4 + 10 rows 56 + 9
    /// (HomeView.swift:405-408).
    private let toplistHeight: CGFloat = 56 + 4 + 56 * 10 + 9
    private var contentMinHeight: CGFloat { toplistHeight - 56 - 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink(value: AlohaBrowseRoute.toplists) {
                AlohaExploreHeader(title: L.string("coda.toplists"), bold: true, accent: accent)
            }
            .buttonStyle(AlohaExplorePressStyle(scale: 0.97, dimming: 0.5, anchor: .leading))
            .padding(.horizontal, inset)
            if model.isLoading, model.charts.isEmpty {
                // First load: skeleton rows, not a spinner
                // (HomeView.swift:423-426).
                AlohaExploreSongSkeletonRows(rows: 10, horizontalPadding: inset - 12, accent: accent)
            } else if model.charts.isEmpty {
                // ExploreShelves.swift:38-46.
                HStack(spacing: 12) {
                    Text(L.string("coda.noContentShort")).foregroundStyle(.secondary)
                    Button(L.string("coda.retry")) {
                        Task { await model.load(platforms: platforms, force: true) }
                    }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 64)
            } else {
                GeometryReader { geometry in
                    let trackInset = inset - 12
                    // Column width from the proposed width
                    // (TrackListScrollView.swift:228-232).
                    let available = geometry.size.width - 2 * trackInset
                    let peek: CGFloat = AlohaExploreLayout.isPhone && model.charts.count > 1 ? 20 : 0
                    let width = max(1, min(357, available - peek))
                    AlohaExploreStrip {
                        LazyHStack(alignment: .top, spacing: 24) {
                            ForEach(model.charts) { entry in
                                chartColumn(entry.platform, entry.chart)
                                    .frame(width: width)
                                    .task { await model.loadPreview(entry.platform, entry.chart) }
                            }
                        }
                        .padding(.horizontal, trackInset)
                    }
                }
                .frame(height: toplistHeight)
            }
        }
        .accessibilityIdentifier("exploreToplists")
        .task(id: platforms.map(\.provider).joined(separator: "|")) {
            await model.load(platforms: platforms)
        }
    }

    private func chartColumn(_ platform: AlohaScriptPlatform, _ chart: AlohaPluginPlaylist) -> some View {
        let key = chart.provider + ":" + chart.id
        let rows = model.previews[key]
        return VStack(alignment: .leading, spacing: 0) {
            // Chart header laid out exactly like a dense song
            // row (HomeView.swift:492-545).
            NavigationLink(value: AlohaBrowseRoute.playlist(
                chart, provider: platform.provider, current: .explore)) {
                HStack(spacing: 12) {
                    Group {
                        if let cover = chart.coverURL {
                            CachedCoverImage(url: cover) { image in image.resizable().scaledToFill() }
                                placeholder: { accent.opacity(0.18) }
                        } else {
                            ZStack {
                                accent.opacity(0.18)
                                Image(systemName: "music.note").foregroundStyle(accent)
                            }
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                              shortName: platform.descriptor.shortName,
                                              name: platform.descriptor.name, size: 16)
                            Text(AlohaContentText.display(chart.title)).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                        }
                        // Coda subtitle is provider · updateFrequency
                        // (HomeView.swift:486-488); plugin playlists
                        // carry no updateFrequency, provider only.
                        Text(platform.descriptor.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 52)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .frame(height: 56)
                .contentShape(.rect)
            }
            .buttonStyle(AlohaExplorePressStyle(rowHighlight: true))
            .padding(.bottom, 4)
            if let rows, !rows.isEmpty {
                VStack(spacing: 1) {
                    ForEach(Array(rows.prefix(10).enumerated()), id: \.offset) { index, row in
                        Button {
                            // Queue is every preview song, rows
                            // show ten (HomeView.swift:547-556).
                            alohaPlayPluginSongs(rows.map(\.song), at: index, title: chart.title, viewModel: viewModel)
                        } label: {
                            AlohaPluginSongRow(song: row.song, chartRank: index + 1,
                                               previousChartRank: row.previousRank,
                                               chartGrowthRatio: row.growthRatio,
                                               accent: accent, isCurrent: viewModel.player.currentTrack?.videoId == row.song.playlistTrack.videoId, isPlaying: viewModel.player.isPlaying, dense: true)
                        }
                        .buttonStyle(AlohaExplorePressStyle(rowHighlight: true))
                        .alohaSongMenu(spec: AlohaPluginSongMenu(song: row.song, songs: rows.map(\.song), index: index, title: chart.title, viewModel: viewModel, current: .explore).spec) { alohaPlayPluginSongs(rows.map(\.song), at: index, title: chart.title, viewModel: viewModel) }
                        .accessibilityLabel(String(format: L.string("coda.search.chartRankLabel"),
                                                   index + 1, AlohaContentText.display(row.song.title), AlohaContentText.display(row.song.artists)))
                    }
                }
            } else if model.failedPreviews.contains(key) {
                // HomeView.swift:562-568.
                VStack(spacing: 12) {
                    Text(L.string("coda.chartFailed")).foregroundStyle(.secondary)
                    Button(L.string("coda.retry")) {
                        Task { await model.retryPreview(platform, chart) }
                    }
                    .frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity, minHeight: contentMinHeight)
            } else if rows != nil {
                Text(L.string("coda.noChartSongs")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: contentMinHeight)
            } else {
                AlohaBrowseLoading(accent: accent,
                                   label: L.string("coda.search.loadingChart"),
                                   minHeight: contentMinHeight)
            }
        }
        .frame(maxWidth: .infinity, minHeight: toplistHeight, alignment: .topLeading)
    }
}

/// One category shelf (ExploreShelves.swift:54-106):
/// headerSpacing=16, header minHeight 44, two-row cover
/// shelf (LazyHStack spacing component=16, column VStack
/// spacing group=24), cardWidth 148 (music-page shelf size,
/// Jack 2026-12-27; Coda coverSize=178), inset
/// adaptive. Auto loadMore only hasMore && !isLoading &&
/// error == nil (HorizontalPagingScrollView.swift:84-129);
/// the error button retries by hand.
private struct AlohaExploreCategoryShelf: View {
    let category: AlohaExploreCategory
    @ObservedObject var viewModel: AlohaViewModel
    let accent: Color
    let inset: CGFloat
    @ObservedObject private var model: AlohaExploreCategoryModel

    init(category: AlohaExploreCategory, viewModel: AlohaViewModel, accent: Color, inset: CGFloat) {
        self.category = category
        self.viewModel = viewModel
        self.accent = accent
        self.inset = inset
        _model = ObservedObject(wrappedValue: AlohaExploreCategoryModel.shared(category.title))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink(value: AlohaBrowseRoute.category(category)) {
                AlohaExploreHeader(title: category.title, accent: accent)
            }
            .buttonStyle(AlohaExplorePressStyle(scale: 0.97, dimming: 0.5, anchor: .leading))
            .padding(.horizontal, inset)

            if model.items.isEmpty, let error = model.errorMessage {
                HStack(spacing: 12) {
                    Text(error).foregroundStyle(.secondary).lineLimit(2)
                    Button(L.string("coda.retry")) { Task { await model.refresh(category, force: true) } }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 64)
                .padding(.horizontal, inset)
            } else if model.items.isEmpty, !model.isLoading, model.isSettled {
                Text(L.string("coda.noPlaylists")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                AlohaExploreStrip {
                    LazyHStack(alignment: .top, spacing: 16) {
                        if model.items.isEmpty, model.isLoading {
                            // First column sits at the content
                            // inset like the first card; Coda's
                            // placeholder leading spacing
                            // (HorizontalPagingScrollView.swift:
                            // 101-107) is only for a column
                            // appended after content, which the
                            // stack spacing already gives.
                            AlohaExploreSkeletonColumn(rows: 2, width: 148, accent: accent)
                        }
                        ForEach(0..<((model.items.count + 1) / 2), id: \.self) { column in
                            VStack(alignment: .leading, spacing: 24) {
                                ForEach(column * 2..<min(column * 2 + 2, model.items.count),
                                        id: \.self) { index in
                                    let item = model.items[index]
                                    NavigationLink(value: AlohaBrowseRoute.playlist(
                                        item.playlist, provider: item.platform.provider, current: .explore)) {
                                        AlohaPluginPlaylistCard(playlist: item.playlist,
                                                                width: 148,
                                                                badgePlatform: item.platform, placeholderAccent: accent, zoomID: AlohaCoverZoomID.playlist(provider: item.platform.provider, id: item.playlist.id), zoomNamespace: viewModel.player.zoomNamespace)
                                    }
                                    .buttonStyle(AlohaExplorePressStyle())
                                    .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                                        item.playlist, platform: item.platform,
                                        viewModel: viewModel, current: .explore)) {
                                        viewModel.browseDestination = .playlist(
                                            item.playlist, provider: item.platform.provider,
                                            current: .explore)
                                    }
                                }
                            }
                            .onAppear {
                                if column >= (model.items.count + 1) / 2 - 1,
                                   model.hasMore, !model.isLoading,
                                   model.errorMessage == nil {
                                    Task { await model.loadMore(category) }
                                }
                            }
                        }
                        if model.isLoading, !model.items.isEmpty {
                            AlohaExploreSkeletonColumn(rows: 2, width: 148, accent: accent)
                        } else if model.errorMessage != nil, !model.items.isEmpty {
                            Button(L.string("coda.loadMoreFailed")) {
                                Task { await model.loadMore(category) }
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.horizontal, inset)
                }
            }
        }
        .accessibilityIdentifier("exploreShelf-\(category.title)")
        .task(id: category.sources.map { $0.platform.provider + ":" + $0.feed + ":" + $0.platform.activeUserID }.joined(separator: "|")) {
            await model.refresh(category)
        }
    }
}

/// Category grid page (ExploreShelves.swift:109-160):
/// LazyVStack spacing section=20, CardGrid adaptive inset
/// top 8, staggered cards, loading small + vertical 20,
/// error ErrorState, empty EmptyState music.note.list.
struct AlohaExploreCategoryView: View {
    let category: AlohaExploreCategory
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var inset: CGFloat { AlohaExploreLayout.contentInset }
    @ObservedObject private var model: AlohaExploreCategoryModel

    init(category: AlohaExploreCategory, viewModel: AlohaViewModel) {
        self.category = category
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
        _model = ObservedObject(wrappedValue: AlohaExploreCategoryModel.shared(category.title))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                AlohaExploreCardGrid {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        NavigationLink(value: AlohaBrowseRoute.playlist(
                            item.playlist, provider: item.platform.provider, current: .explore)) {
                            AlohaPluginPlaylistCard(playlist: item.playlist,
                                                    width: nil, badgePlatform: item.platform, placeholderAccent: accent, zoomID: AlohaCoverZoomID.playlist(provider: item.platform.provider, id: item.playlist.id), zoomNamespace: viewModel.player.zoomNamespace)
                        }
                        .buttonStyle(AlohaExplorePressStyle())
                        .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                            item.playlist, platform: item.platform,
                            viewModel: viewModel, current: .explore)) {
                            viewModel.browseDestination = .playlist(
                                item.playlist, provider: item.platform.provider,
                                current: .explore)
                        }
                        .alohaExploreStaggered(index: index % 10,
                                               id: "explore-category-\(item.id)")
                    }
                }
                .padding(.horizontal, inset)
                .padding(.top, 8)

                if model.isLoading {
                    AlohaBrowseLoading(accent: accent, minHeight: 28, small: true)
                        .padding(.vertical, 20)
                } else if let error = model.errorMessage {
                    AlohaExploreErrorState(message: error, accent: accent) {
                        Task { await model.loadMore(category) }
                    }
                } else if model.hasMore, !model.isLoading, model.errorMessage == nil {
                    Color.clear.frame(height: 1)
                        .onAppear { Task { await model.loadMore(category) } }
                } else if model.items.isEmpty, model.isSettled {
                    AlohaExploreEmptyState(icon: "music.note.list",
                                           title: L.string("coda.noPlaylists"))
                        .padding(.vertical, 20)
                }
                Color.clear.frame(height: 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlohaExploreBackdrop(immersive: immersive, settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .alohaPlayerInset(player: viewModel.player)
        .task(id: category.sources.map { $0.platform.provider + ":" + $0.feed + ":" + $0.platform.activeUserID }.joined(separator: "|")) {
            await model.refresh(category)
        }
    }
}

/// 排行榜 page (ExploreView.swift:3-55): LazyVStack spacing
/// sectionSpacing=32, top inset, per platform
/// headerSpacing=16, section header (mark 24, minHeight 36)
/// opening the platform page, two-row shelf card 148
/// (music-page shelf size, Jack 2026-12-27; Coda 178)
/// radius 22. Shared AlohaToplistsModel.
struct AlohaToplistsView: View {
    let platforms: [AlohaScriptPlatform]
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var inset: CGFloat { AlohaExploreLayout.contentInset }
    @ObservedObject private var model = AlohaToplistsModel.shared

    init(platforms: [AlohaScriptPlatform], viewModel: AlohaViewModel) {
        self.platforms = platforms
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(platforms.filter { $0.descriptor.supports("toplists") }, id: \.provider) { platform in
                    VStack(alignment: .leading, spacing: 16) {
                        NavigationLink(value: AlohaBrowseRoute.providerToplists(
                            provider: platform.provider)) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                                  shortName: platform.descriptor.shortName,
                                                  name: platform.descriptor.name, size: 24)
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(platform.descriptor.name)
                                        .font(.title2.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(accent)
                                        .accessibilityHidden(true)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(.rect)
                            .zIndex(1)
                        }
                        .buttonStyle(AlohaExplorePressStyle(scale: 0.97, dimming: 0.5, anchor: .leading))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, inset)
                        if let charts = model.chartsByProvider[platform.provider], !charts.isEmpty {
                            AlohaExploreStrip {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(0..<((charts.count + 1) / 2), id: \.self) { column in
                                        VStack(alignment: .leading, spacing: 24) {
                                            ForEach(column * 2..<min(column * 2 + 2, charts.count),
                                                    id: \.self) { index in
                                                NavigationLink(value: AlohaBrowseRoute.playlist(
                                                    charts[index], provider: platform.provider, current: .explore)) {
                                                    // ToplistCoverCard (ExploreView
                                                    // .swift:58-68): subtitle is
                                                    // updateFrequency (not carried
                                                    // by plugin playlists), no badge.
                                                    AlohaPluginPlaylistCard(playlist: charts[index],
                                                                            width: 148,
                                                                            codaCover: true, placeholderAccent: accent, zoomID: AlohaCoverZoomID.playlist(provider: platform.provider, id: charts[index].id), zoomNamespace: viewModel.player.zoomNamespace)
                                                }
                                                .buttonStyle(AlohaExplorePressStyle())
                                                .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                                                    charts[index], platform: platform,
                                                    viewModel: viewModel, current: .explore)) {
                                                    viewModel.browseDestination = .playlist(
                                                        charts[index], provider: platform.provider,
                                                        current: .explore)
                                                }
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, inset)
                            }
                        } else if model.failedProviders.contains(platform.provider) {
                            AlohaExploreErrorState(message: L.string("coda.networkFailed"),
                                                   accent: accent) {
                                Task { await model.load(platforms: platforms, force: true) }
                            }
                            .padding(.horizontal, inset)
                        } else if model.isLoading || model.chartsByProvider[platform.provider] == nil {
                            AlohaBrowseLoading(accent: accent, minHeight: 120)
                        } else {
                            Text(L.string("coda.noContentShort")).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 120)
                        }
                    }
                }
                Color.clear.frame(height: 8)
            }
            .padding(.top, inset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlohaExploreBackdrop(immersive: immersive, settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await model.load(platforms: platforms, force: true) }
        .task(id: platforms.map(\.provider).joined(separator: "|")) {
            await model.load(platforms: platforms)
        }
    }
}

/// All charts of one platform (ExploreView.swift:71-109):
/// VStack spacing component=16, header mark 32 + detailTitle
/// title2 bold spacing control=12, CardGrid, inset/top
/// adaptive. Shared model; retry reloads every platform.
private struct AlohaProviderToplistsView: View {
    let platform: AlohaScriptPlatform
    let platforms: [AlohaScriptPlatform]
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var inset: CGFloat { AlohaExploreLayout.contentInset }
    @ObservedObject private var model = AlohaToplistsModel.shared

    init(platform: AlohaScriptPlatform, platforms: [AlohaScriptPlatform],
         viewModel: AlohaViewModel) {
        self.platform = platform
        self.platforms = platforms
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var charts: [AlohaPluginPlaylist] {
        model.chartsByProvider[platform.provider] ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 32)
                    Text(platform.descriptor.name).font(.title2.bold()).lineLimit(1)
                }
                .accessibilityAddTraits(.isHeader)
                if !charts.isEmpty {
                    AlohaExploreCardGrid {
                        ForEach(charts) { chart in
                            NavigationLink(value: AlohaBrowseRoute.playlist(
                                chart, provider: platform.provider, current: .explore)) {
                                AlohaPluginPlaylistCard(playlist: chart, width: nil, codaCover: true, placeholderAccent: accent, zoomID: AlohaCoverZoomID.playlist(provider: platform.provider, id: chart.id), zoomNamespace: viewModel.player.zoomNamespace)
                            }
                            .buttonStyle(AlohaExplorePressStyle())
                            .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                                chart, platform: platform,
                                viewModel: viewModel, current: .explore)) {
                                viewModel.browseDestination = .playlist(
                                    chart, provider: platform.provider, current: .explore)
                            }
                        }
                    }
                } else if model.failedProviders.contains(platform.provider) {
                    AlohaExploreErrorState(message: L.string("coda.networkFailed"),
                                           accent: accent) {
                        Task { await model.load(platforms: platforms, force: true) }
                    }
                } else {
                    AlohaBrowseLoading(accent: accent, minHeight: 120)
                }
                Color.clear.frame(height: 8)
            }
            .padding(.horizontal, inset)
            .padding(.top, inset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlohaExploreBackdrop(immersive: immersive, settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .alohaPlayerInset(player: viewModel.player)
        .task(id: platforms.map(\.provider).joined(separator: "|")) {
            await model.load(platforms: platforms)
        }
    }
}


/// AggregatePageView grid (AggregateHomeView.swift:484-527):
/// mark 32 + detailTitle, CardGrid, spacing component=16,
/// inset horizontal/top. Snapshot payload (route value).
private struct AlohaAggregateGridView: View {
    let grid: AlohaAggregateGrid
    let platform: AlohaScriptPlatform
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var inset: CGFloat { AlohaExploreLayout.contentInset }

    init(grid: AlohaAggregateGrid, platform: AlohaScriptPlatform,
         viewModel: AlohaViewModel) {
        self.grid = grid
        self.platform = platform
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    AlohaPlatformMark(provider: platform.provider,
                                      glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 32)
                    Text(AlohaContentText.display(grid.title)).font(.title2.bold())
                        .foregroundStyle(.primary).lineLimit(1)
                }
                .accessibilityAddTraits(.isHeader)
                AlohaExploreCardGrid { cards }
                Color.clear.frame(height: 8)
            }
            .padding(.horizontal, inset)
            .padding(.top, inset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlohaExploreBackdrop(immersive: immersive, settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .alohaPlayerInset(player: viewModel.player)
    }

    @ViewBuilder
    private var cards: some View {
        switch grid {
        case .playlists(let playlists, _, _):
            ForEach(playlists) { playlist in
                NavigationLink(value: AlohaBrowseRoute.playlist(
                    playlist, provider: platform.provider, current: .recommend)) {
                    AlohaPluginPlaylistCard(
                        playlist: playlist,
                        subtitle: playlist.data[AlohaPluginModels.copywriterKey]?.string
                            ?? playlist.data[AlohaPluginModels.creatorNameKey]?.string,
                        width: nil, showsPlayCount: true, codaCover: true, placeholderAccent: accent, zoomID: AlohaCoverZoomID.playlist(provider: platform.provider, id: playlist.id), zoomNamespace: viewModel.player.zoomNamespace)
                }
                .buttonStyle(AlohaExplorePressStyle())
                .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                    playlist, platform: platform, viewModel: viewModel,
                    current: .recommend)) {
                    viewModel.browseDestination = .playlist(
                        playlist, provider: platform.provider, current: .recommend)
                }
            }
        case .albums(let albums, _, _):
            ForEach(albums) { album in
                NavigationLink(value: AlohaBrowseRoute.album(
                    album, provider: platform.provider, current: .recommend)) {
                    AlohaPluginPlaylistCard(
                        playlist: AlohaPluginPlaylist(
                            id: album.id, title: album.title, coverURL: album.coverURL,
                            trackCount: album.trackCount ?? 0, ownerID: nil,
                            isOwned: nil, isSubscribed: nil, data: [:],
                            provider: album.provider),
                        subtitle: album.artistName, width: nil, codaCover: true,
                        reservesTitleSpace: false, placeholderAccent: accent, zoomID: AlohaCoverZoomID.album(provider: platform.provider, id: album.id), zoomNamespace: viewModel.player.zoomNamespace)
                }
                .buttonStyle(AlohaExplorePressStyle())
                .alohaSongMenu(spec: AlohaCollectionCardMenu.albumSpec(
                    album, platform: platform, viewModel: viewModel,
                    current: .recommend)) {
                    viewModel.browseDestination = .album(
                        album, provider: platform.provider, current: .recommend)
                }
            }
        case .artists(let artists, _, _):
            ForEach(artists) { artist in
                NavigationLink(value: AlohaBrowseRoute.artist(
                    artist, provider: platform.provider)) {
                    // ProfileDetailArtistCardBody
                    // (ProfileDetailLayout.swift:73-94); avatar
                    // circle per Jack 2026-12-25 推荐歌手.
                    VStack(spacing: 8) {
                        Group {
                            if let cover = artist.coverURL {
                                CachedCoverImage(url: cover) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: { accent.opacity(0.18) }
                            } else {
                                ZStack {
                                    accent.opacity(0.18)
                                    Image(systemName: "music.note")
                                        .font(.system(size: 20, weight: .medium))
                                        .foregroundStyle(accent)
                                }
                            }
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipped()
                        .clipShape(Circle())
                        Text(AlohaContentText.display(artist.name)).font(.headline)
                            .foregroundStyle(.primary).lineLimit(1)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(AlohaExplorePressStyle())
            }
        }
    }
}

/// SearchKindView (SearchView.swift:585-614,740-795): one
/// kind in full; songs 100/page with 加载更多, cards 50
/// (SearchView.swift:147-161). Merged across browsing
/// platforms unless scoped; badge only when merged.
/// 综合 scope (Jack 2026-12-17) is the full union like
/// the mixed page: host first page beside the plugins'
/// first page, plugin paging after that, canonical
/// provider:id dedupe with the plugin copy winning — a
/// later plugin page replacing its host twin in place.
struct AlohaSearchKindView: View {
    let kind: String
    let query: String
    let scope: String
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var inset: CGFloat { AlohaExploreLayout.contentInset }
    @ObservedObject private var manager = AlohaPluginManager.shared
    @State private var songs: [AlohaExploreSongHit] = []
    @State private var artists: [AlohaExploreArtistHit] = []
    @State private var albums: [AlohaExploreAlbumHit] = []
    @State private var playlists: [AlohaExplorePlaylistHit] = []
    @State private var offset = 0
    @State private var hasMore = false
    @State private var loading = true
    @State private var error: String?
    @State private var loadGeneration = 0

    init(kind: String, query: String, scope: String, viewModel: AlohaViewModel) {
        self.kind = kind
        self.query = query
        self.scope = scope
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var title: String {
        switch kind {
        case "artists": L.string("coda.search.artists")
        case "albums": L.string("coda.search.albums")
        case "playlists": L.string("coda.search.playlists")
        default: L.string("coda.search.songs")
        }
    }
    private var isEmpty: Bool {
        songs.isEmpty && artists.isEmpty && albums.isEmpty && playlists.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if loading, isEmpty {
                    AlohaBrowseLoading(accent: accent, minHeight: 300)
                } else if let error, isEmpty {
                    AlohaExploreErrorState(message: error, accent: accent) {
                        Task { await load(reset: true) }
                    }
                    .frame(minHeight: 300)
                    .padding(.horizontal, inset)
                } else if isEmpty {
                    AlohaExploreEmptyState(icon: "magnifyingglass",
                                           title: L.string("coda.noResults"))
                        .frame(minHeight: 300)
                } else {
                    content
                }
                if kind == "songs", hasMore, !loading {
                    Button(L.string("coda.comments.loadMore")) {
                        Task { await load(reset: false) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                Color.clear.frame(height: 8)
            }
            .padding(.top, inset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AlohaExploreBackdrop(immersive: immersive, settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .task { await load(reset: true) }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case "artists":
            AlohaExploreCardGrid {
                ForEach(artists) { hit in
                    NavigationLink(value: hit.route) {
                        AlohaExploreArtistCard(
                            artist: hit.displayArtist, side: 128, accent: accent,
                            subtitle: scope.isEmpty ? hit.label : nil)
                    }
                    .buttonStyle(AlohaExplorePressStyle())
                }
            }
            .padding(.horizontal, inset)
        case "albums":
            AlohaExploreCardGrid {
                ForEach(albums) { hit in
                    NavigationLink(value: hit.route) {
                        AlohaPluginPlaylistCard(
                            playlist: hit.cardPlaylist,
                            subtitle: scope.isEmpty
                                ? [hit.artistName, hit.label]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " · ")
                                : hit.artistName,
                            width: nil,
                            badgePlatform: scope.isEmpty ? hit.badgePlatform : nil,
                            badgeProvider: scope.isEmpty && hit.badgePlatform == nil
                                ? hit.provider : nil,
                            badgeLabel: hit.label,
                            codaCover: true, reservesTitleSpace: false, placeholderAccent: accent, zoomID: hit.route.coverZoomID, zoomNamespace: viewModel.player.zoomNamespace)
                    }
                    .buttonStyle(AlohaExplorePressStyle())
                    .alohaSongMenu(spec: hit.cardMenuSpec(viewModel: viewModel)) {
                        viewModel.browseDestination = hit.route
                    }
                }
            }
            .padding(.horizontal, inset)
        case "playlists":
            AlohaExploreCardGrid {
                ForEach(playlists) { hit in
                    NavigationLink(value: hit.route) {
                        AlohaPluginPlaylistCard(
                            playlist: hit.cardPlaylist, width: nil,
                            badgePlatform: scope.isEmpty ? hit.badgePlatform : nil,
                            badgeProvider: scope.isEmpty && hit.badgePlatform == nil
                                ? hit.provider : nil,
                            badgeLabel: hit.label,
                            showsPlayCount: true,
                            codaCover: scope.isEmpty ? false : true, placeholderAccent: accent, zoomID: hit.route.coverZoomID, zoomNamespace: viewModel.player.zoomNamespace)
                    }
                    .buttonStyle(AlohaExplorePressStyle())
                    .alohaSongMenu(spec: hit.cardMenuSpec(viewModel: viewModel)) {
                        viewModel.browseDestination = hit.route
                    }
                }
            }
            .padding(.horizontal, inset)
        default:
            VStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, hit in
                    Group {
                        if let appleAlbum = hit.appleAlbum {
                            NavigationLink(value: AlohaBrowseRoute.appleAlbum(appleAlbum)) {
                                songRow(hit)
                            }
                        } else {
                            Button {
                                alohaPlayExploreSongs(songs, at: index,
                                                      title: query, viewModel: viewModel)
                            } label: {
                                songRow(hit)
                            }
                        }
                    }
                    .buttonStyle(AlohaExplorePressStyle(rowHighlight: true))
                    .alohaSongMenu(spec: AlohaExploreSongMenu(hits: songs, index: index, title: query, viewModel: viewModel, current: .explore).spec) { if let appleAlbum = songs[index].appleAlbum { viewModel.browseDestination = .appleAlbum(appleAlbum) } else { alohaPlayExploreSongs(songs, at: index, title: query, viewModel: viewModel) } }
                }
            }
            .padding(.horizontal, inset - 12)
        }
    }

    private func songRow(_ hit: AlohaExploreSongHit) -> some View {
        AlohaPluginSongRow(
            song: hit.displaySong, accent: accent,
            isCurrent: hit.queueTrack != nil
                && viewModel.player.currentTrack?.videoId == hit.queueTrack?.videoId,
            isPlaying: viewModel.player.isPlaying, detail: true,
            platformLabel: scope.isEmpty ? hit.label : nil)
    }

    private struct PlatformKindResult {
        let order: Int
        var songs: [AlohaExploreSongHit] = []
        var artists: [AlohaExploreArtistHit] = []
        var albums: [AlohaExploreAlbumHit] = []
        var playlists: [AlohaExplorePlaylistHit] = []
        var message: String?
    }

    /// Plugin-priority merge by canonical provider:id: a
    /// new plugin hit replaces its host twin in place, any
    /// other duplicate is dropped.
    private static func merged<Hit: Identifiable>(
        _ existing: [Hit], _ new: [Hit], isPlugin: (Hit) -> Bool
    ) -> [Hit] where Hit.ID == String {
        var result = existing
        var indexByID: [String: Int] = [:]
        for (index, hit) in result.enumerated() { indexByID[hit.id] = index }
        for hit in new {
            if let index = indexByID[hit.id] {
                if isPlugin(hit), !isPlugin(result[index]) {
                    result[index] = hit
                }
            } else {
                indexByID[hit.id] = result.count
                result.append(hit)
            }
        }
        return result
    }

    @MainActor
    private func load(reset: Bool) async {
        if reset {
            offset = 0
            loadGeneration += 1
        } else if loading {
            return
        }
        let generation = loadGeneration
        let pageOffset = offset
        loading = true
        defer { if generation == loadGeneration { loading = false } }
        let limit = kind == "songs" ? 100 : 50
        var targets = manager.browsingPlatforms.filter {
            scope.isEmpty || $0.provider == scope
        }
        if scope == "youtube", targets.isEmpty,
           let youtube = AlohaYouTubePlugin.platform {
            targets = [youtube]
        }
        let browsingProviders = Set(manager.browsingPlatforms.map {
            AlohaExploreUnion.canonicalProvider($0.provider)
        })
        // Host first page, 综合 reset only, in parallel with
        // the plugins below.
        let hostTask = Task { @MainActor in
            reset && scope.isEmpty
                ? await AlohaHostAggregateSearch.search(
                    query: query, kind: kind,
                    extCatalogs: viewModel.extSources.catalogs(),
                    browsingProviders: browsingProviders)
                : AlohaHostAggregateSearch.Result()
        }
        let kindName = kind
        let keyword = query
        let pluginResults = await withTaskGroup(of: PlatformKindResult.self) { group in
            for (order, platform) in targets.enumerated() {
                group.addTask { @MainActor in
                    var result = PlatformKindResult(order: order)
                    do {
                        switch kindName {
                        case "artists" where platform.has("search@1", "searchArtists"):
                            result.artists = try await platform.searchArtists(
                                keyword: keyword, offset: pageOffset, limit: limit)
                                .map { .plugin(AlohaSearchArtistHit(artist: $0, platform: platform)) }
                        case "albums" where platform.has("search@1", "searchAlbums"):
                            result.albums = try await platform.searchAlbums(
                                keyword: keyword, offset: pageOffset, limit: limit)
                                .map { .plugin(AlohaSearchAlbumHit(album: $0, platform: platform)) }
                        case "playlists" where platform.has("search@1", "searchPlaylists"):
                            result.playlists = try await platform.searchPlaylists(
                                keyword: keyword, offset: pageOffset, limit: limit)
                                .map { .plugin(AlohaSearchPlaylistHit(playlist: $0, platform: platform)) }
                        case "songs" where platform.has("search@1", "searchSongs"):
                            result.songs = try await (platform.provider == "youtube" && pageOffset == 0
                                ? platform.searchYouTubeSongs(keyword: keyword, limit: limit)
                                : platform.searchSongs(
                                    keyword: keyword, offset: pageOffset, limit: limit))
                                .map { .plugin(AlohaSearchSongHit(song: $0, platform: platform)) }
                        default:
                            break
                        }
                    } catch {
                        result.message = error.localizedDescription
                    }
                    return result
                }
            }
            var collected: [PlatformKindResult] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.order < $1.order }
        }
        let host = await hostTask.value
        guard generation == loadGeneration else { return }
        let fetched = max(pluginResults.reduce(0) { $0 + $1.songs.count },
                          pluginResults.reduce(0) { $0 + $1.artists.count },
                          pluginResults.reduce(0) { $0 + $1.albums.count },
                          pluginResults.reduce(0) { $0 + $1.playlists.count })
        if reset {
            songs = []; artists = []; albums = []; playlists = []
        }
        songs = Self.merged(
            songs,
            pluginResults.flatMap(\.songs) + host.songs,
            isPlugin: \.isPlugin)
        artists = Self.merged(
            artists,
            pluginResults.flatMap(\.artists) + host.artists,
            isPlugin: \.isPlugin)
        albums = Self.merged(
            albums,
            pluginResults.flatMap(\.albums) + host.albums,
            isPlugin: \.isPlugin)
        playlists = Self.merged(
            playlists,
            pluginResults.flatMap(\.playlists) + host.playlists,
            isPlugin: \.isPlugin)
        offset += limit
        hasMore = fetched >= limit
        error = isEmpty
            ? pluginResults.compactMap(\.message).first
                ?? host.failures.first?.message
            : nil
        AlohaPluginSongRegistry.shared.remember(
            songs.compactMap { if case .plugin(let hit) = $0 { hit.song } else { nil } })
    }
}

// MARK: - Detail pages (playlist / album / artist / song list)

struct AlohaSongsPageRequest: Identifiable, Hashable {
    let title: String
    let platform: AlohaScriptPlatform
    let songs: [AlohaPluginSong]
    /// The landscape shortcut this list belongs to (its
    /// Cover Flow row's mark); 云盘 lists mark .cloud.
    var current: AlohaCoverFlowShortcut = .recommend
    var id: String { platform.provider + ":" + title }

    static func == (lhs: AlohaSongsPageRequest, rhs: AlohaSongsPageRequest) -> Bool {
        lhs.platform === rhs.platform && lhs.title == rhs.title && lhs.songs == rhs.songs
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(platform))
        hasher.combine(title)
        hasher.combine(songs)
    }
}

/// A recommended song list (AggregateSongsPage,
/// AggregateHomeView.swift:529-643, Aloha-shaped).
struct AlohaPluginSongsView: View {
    let request: AlohaSongsPageRequest
    @ObservedObject var viewModel: AlohaViewModel
    /// 云盘 renders this page before its fetch lands
    /// (Jack 2026-12-15: tapping 云盘 froze once before
    /// the page showed — the page and its Cover Flow
    /// row only existed after the network answered, so
    /// the push landed on nothing and the row popped
    /// in late). Loading/error ride through so the
    /// page, skeleton and row are up at once.
    var isLoading = false
    var error: String? = nil
    var reload: (() async -> Void)? = nil

    var body: some View {
        AlohaPluginSongListPage(
            title: request.title, subtitle: request.platform.descriptor.name,
            coverURL: request.songs.first?.coverURL, songs: request.songs,
            isLoading: isLoading, error: error, viewModel: viewModel,
            searchPlaceholderKey: "coda.searchInList", current: request.current,
            reload: reload)
    }
}

struct AlohaPluginPlaylistView: View {
    let playlist: AlohaPluginPlaylist
    let platform: AlohaScriptPlatform
    @ObservedObject var viewModel: AlohaViewModel
    var current: AlohaCoverFlowShortcut = .recommend
    @State private var songs: [AlohaPluginSong] = []
    @State private var loading = true
    @State private var error: String?

    @State private var detail: AlohaPluginPlaylist?

    var body: some View {
        AlohaPluginSongListPage(
            title: detail?.title ?? playlist.title,
            subtitle: detail?.data[AlohaPluginModels.creatorNameKey]?.string ?? platform.descriptor.name,
            coverURL: detail?.coverURL ?? playlist.coverURL, songs: songs,
            isLoading: loading, error: error, viewModel: viewModel,
            searchPlaceholderKey: "coda.searchInPlaylist", current: current,
            platform: platform, playlist: detail ?? playlist,
            reload: { await load(force: true) })
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        guard force || songs.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await platform.playlistDetail(playlist)
            detail = result.playlist
            songs = result.songs
            error = nil
            AlohaPluginSongRegistry.shared.remember(songs)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AlohaPluginAlbumView: View {
    let album: AlohaPluginAlbum
    let platform: AlohaScriptPlatform
    @ObservedObject var viewModel: AlohaViewModel
    var current: AlohaCoverFlowShortcut = .recommend
    @State private var songs: [AlohaPluginSong] = []
    @State private var loading = true
    @State private var error: String?

    @State private var detail: AlohaPluginAlbum?
    @State private var otherAlbums: [AlohaPluginAlbum] = []

    var body: some View {
        AlohaPluginSongListPage(
            title: detail?.title ?? album.title,
            subtitle: (detail?.artistName.isEmpty == false ? detail!.artistName : album.artistName),
            coverURL: detail?.coverURL ?? album.coverURL, songs: songs,
            isLoading: loading, error: error, viewModel: viewModel,
            searchPlaceholderKey: "coda.searchInAlbum", current: current,
            platform: platform, album: detail ?? album,
            otherAlbums: otherAlbums,
            reload: { await load(force: true) })
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        guard force || songs.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await platform.albumDetail(album)
            detail = result.album
            songs = result.songs
            error = nil
            AlohaPluginSongRegistry.shared.remember(songs)
            // 该歌手的其他专辑 (AlbumDetailView.swift:104-122).
            if let artistID = (detail ?? album).artistID {
                let artist = AlohaPluginArtist(
                    id: artistID, name: (detail ?? album).artistName,
                    coverURL: (detail ?? album).artistAvatarURL, provider: platform.provider)
                otherAlbums = (try? await platform.artistAlbums(artist))?
                    .filter { $0.id != album.id } ?? []
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AlohaPluginArtistView: View {
    let artist: AlohaPluginArtist
    let platform: AlohaScriptPlatform
    @ObservedObject var viewModel: AlohaViewModel
    @State private var songs: [AlohaPluginSong] = []
    @State private var loading = true
    @State private var error: String?

    @State private var detail: AlohaPluginArtist?
    @State private var albums: [AlohaPluginAlbum] = []
    @State private var similar: [AlohaPluginArtist] = []

    var body: some View {
        AlohaPluginSongListPage(
            title: detail?.name ?? artist.name,
            // detailHeader subtitle (ArtistDetailView.swift:
            // 204-212): alias joined, else 歌手.
            subtitle: (detail ?? artist).alias.isEmpty
                ? L.string("coda.search.artists")
                : (detail ?? artist).alias.joined(separator: " / "),
            coverURL: detail?.coverURL ?? artist.coverURL, songs: songs,
            isLoading: loading, error: error, viewModel: viewModel,
            searchPlaceholderKey: "coda.searchInArtist", current: .recommend,
            platform: platform, artist: detail ?? artist,
            artistAlbums: albums, similarArtists: similar,
            reload: { await load(force: true) })
        .task { await load() }
    }

    private func load(force: Bool = false) async {
        guard force || songs.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await platform.artistDetail(artist)
            detail = result.artist
            songs = result.songs
            error = nil
            AlohaPluginSongRegistry.shared.remember(songs)
            albums = (try? await platform.artistAlbums(detail ?? artist, limit: 60)) ?? []
            // 相似歌手 shelf (ArtistDetailView.swift:111-124,
            // load :189-195): Coda gates on logged-in +
            // supports(.similarArtists) because its artist
            // page is the signed-in platform's own. Aloha's
            // page can resolve onto a guest browsing
            // platform (resolveCodaArtist), where the
            // sign-in gate hid the whole shelf Jack saw in
            // Coda (2026-12-24) even when the plugin answers
            // similar artists without a session. Ask
            // whenever the platform supports it; a plugin
            // that needs login returns empty and the shelf
            // stays out, as Coda's empty shelf does (:111).
            if platform.descriptor.supports("similarArtists") {
                similar = (try? await platform.similarArtists(detail ?? artist)) ?? []
            } else {
                similar = []
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Artist section page (ArtistSectionView,
/// ArtistDetailView.swift:313-418): 热门单曲 full track
/// panel, 专辑 / EP 与单曲 CardGrid with 加载更多 paging
/// (artistAlbums limit 60 offset, :388-396), 相似歌手
/// artist-card grid. Gaps: 热门单曲 has no paging (the
/// plugin contract has no artistTracks page; the hot
/// list is the whole list), 相似歌手 no paging (Coda
/// likewise loads it once, :385-387).
struct AlohaPluginArtistSectionPage: View {
    let title: String
    var songs: [AlohaPluginSong] = []
    var albums: [AlohaPluginAlbum] = []
    /// Unfiltered albums already fetched, for paging offset.
    var rawAlbums: [AlohaPluginAlbum] = []
    var epFilter: Bool? = nil
    var artist: AlohaPluginArtist? = nil
    var artists: [AlohaPluginArtist] = []
    let platform: AlohaScriptPlatform?
    @ObservedObject var viewModel: AlohaViewModel
    var current: AlohaCoverFlowShortcut = .recommend
    @State private var extraAlbums: [AlohaPluginAlbum] = []
    @State private var rawCount: Int? = nil
    @State private var hasMore: Bool? = nil
    @State private var loadingMore = false
    @State private var loadError: String?

    private var shownAlbums: [AlohaPluginAlbum] { albums + extraAlbums }
    private var accent: Color { viewModel.settingsStore.settings.themeAccent }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !songs.isEmpty {
                    LazyVStack(spacing: 1) {
                        ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                            Button {
                                alohaPlayPluginSongs(songs, at: index,
                                                     title: title, viewModel: viewModel)
                            } label: {
                                AlohaPluginSongRow(
                                    song: song, accent: accent,
                                    isCurrent: viewModel.player.currentTrack?.videoId
                                        == song.playlistTrack.videoId,
                                    isPlaying: viewModel.player.isPlaying,
                                    detail: true)
                                    .frame(height: 64)
                            }
                            .buttonStyle(.plain)
                            .alohaSongMenu(spec: AlohaPluginSongMenu(
                                song: song, songs: songs, index: index,
                                title: title, viewModel: viewModel,
                                current: current).spec) {
                                alohaPlayPluginSongs(songs, at: index,
                                                     title: title, viewModel: viewModel)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                } else if !shownAlbums.isEmpty, let platform {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 148 * 1.35),
                                                  spacing: 16)],
                              spacing: 24) {
                        ForEach(shownAlbums) { album in
                            NavigationLink(value: AlohaBrowseRoute.album(
                                album, provider: platform.provider, current: current)) {
                                AlohaPluginPlaylistCard(
                                    playlist: AlohaPluginPlaylist(
                                        id: album.id, title: album.title,
                                        coverURL: album.coverURL,
                                        trackCount: album.trackCount ?? 0,
                                        ownerID: nil, isOwned: nil,
                                        isSubscribed: nil, data: [:],
                                        provider: album.provider),
                                    subtitle: album.releaseDateMS.map {
                                        String(Calendar.current.component(
                                            .year,
                                            from: Date(timeIntervalSince1970:
                                                        Double($0) / 1000)))
                                    },
                                    width: nil, codaCover: true,
                                    reservesTitleSpace: false,
                                    placeholderAccent: accent, zoomID: AlohaCoverZoomID.album(provider: platform.provider, id: album.id), zoomNamespace: viewModel.player.zoomNamespace)
                            }
                            .buttonStyle(.plain)
                            .alohaSongMenu(spec: AlohaCollectionCardMenu.albumSpec(
                                album, platform: platform, viewModel: viewModel,
                                current: current)) {
                                viewModel.browseDestination = .album(
                                    album, provider: platform.provider, current: current)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    if loadingMore {
                        AlohaLoadingMark(size: 28).frame(maxWidth: .infinity)
                    } else if let loadError {
                        Button(L.string("coda.loadMoreFailed")) {
                            Task { await loadMore() }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityLabel(loadError)
                    } else if hasMore ?? (rawAlbums.count >= 60) {
                        Button(L.string("coda.comments.loadMore")) {
                            Task { await loadMore() }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                } else if !artists.isEmpty, let platform {
                    let side: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 80 : 100
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: side, maximum: side),
                                                  spacing: 16)],
                              spacing: 24) {
                        ForEach(artists) { similar in
                            NavigationLink(value: AlohaBrowseRoute.artist(
                                similar, provider: platform.provider)) {
                                VStack(spacing: 8) {
                                    Group {
                                        if let cover = similar.coverURL {
                                            CachedCoverImage(url: cover) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                accent.opacity(0.16)
                                            }
                                        } else {
                                            ZStack {
                                                accent.opacity(0.16)
                                                Image(systemName: "music.note")
                                                    .font(.system(size: 20, weight: .medium))
                                                    .foregroundStyle(.quaternary)
                                            }
                                        }
                                    }
                                    .frame(width: side, height: side)
                                    .clipped()
                                    .clipShape(Circle())
                                    Text(AlohaContentText.display(similar.name))
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .frame(width: side)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                } else {
                    Text(L.string("coda.noContentShort"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                }
            }
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
    }

    private static func isEPOrSingle(_ album: AlohaPluginAlbum) -> Bool {
        let type = album.releaseType?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if type.contains("ep") || type.contains("single") || type.contains("单曲") {
            return true
        }
        if type.contains("专辑") || type.contains("album") { return false }
        return album.trackCount == 1
    }

    private func loadMore() async {
        guard !loadingMore, let platform, let artist else { return }
        loadingMore = true
        loadError = nil
        defer { loadingMore = false }
        let offset = rawCount ?? rawAlbums.count
        do {
            let page = try await platform.artistAlbums(artist, limit: 60, offset: offset)
            rawCount = offset + page.count
            hasMore = page.count >= 60
            let existing = Set(shownAlbums.map(\.id))
            extraAlbums += page.filter { album in
                guard !existing.contains(album.id) else { return false }
                guard let epFilter else { return true }
                return Self.isEPOrSingle(album) == epFilter
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// Album / playlist / artist / chart detail, Coda phone
/// shape exact (Jack 2026-12-13: 专辑页也不是按 Coda 的):
/// PlaylistHeader search capsule + PlaylistDetailHero
/// (PlaylistDetailHero.swift:29-68,253-388), primary
/// actions (:437-517), SongCollectionSplitPage phone
/// scroll (SongCollectionSplitPage.swift:55-65), track
/// panel rows 64 / cover 48 (Theme.swift:108-115,
/// TrackListScrollView.swift:161-217). Only colour is
/// Aloha's canvas/theme; the play capsule is Coda's
/// black/white. Action row is Coda's full
/// PlaylistPrimaryActions (:437-517) with its dynamic
/// detection, not a fixed pair of buttons: the star is
/// checkmark for own/subscribed/followed, tappable only
/// where Coda allows saving (playlist: supports +
/// signed in + not own + canSubscribe — no _kind chart/
/// radio/generated, no _fixed, not 「我喜欢」, owner is
/// not the account, PlaylistDetailView.swift:336-338,
/// 421-424 + ScriptPlatform+Capabilities.swift:
/// 548-553; album: collectionAlbums + signed in +
/// loaded, saved state from isAlbumSubscribed else the
/// saved-album list, AlbumDetailView.swift:163-196,
/// 224-232; artist: collectionArtists + signed in +
/// follow state loaded, from isArtistFollowed else the
/// followed list, ArtistDetailView.swift:145-176,
/// 235-243; plain lists show no star,
/// AggregateHomeView.swift:619-641), play capsule, …
/// menu (PlaylistMoreLabel :520-540) whose items appear
/// per page kind and state — 查看歌手 (album with a
/// credited artist) / 简介 (non-empty) / 心动 (liked +
/// intelligenceList) / 重命名·删除 (own, not liked,
/// plugin supports) / 排序方式 (playlist + plain list)
/// / 下载 (dynamic: 缓存 / 正在缓存 / 继续下载 /
/// 移除缓存, playlist gated on the complete list,
/// PlaylistContent.swift:42-45,
/// DownloadedMusicView.swift:438-530; Aloha keeps its
/// 缓存 wording). 沉浸: Coda artwork backdrop +
/// primary elements; 经典: theme canvas + accent.
/// Gaps: no 切换平台 (album/artist PlatformPageMenu —
/// no cross-platform page matching in Aloha), no
/// download quality choice, no offline downloaded-
/// collection fallback.

/// Coda collection header shared by the host album/playlist
/// pages in 沉浸 (Jack 2026-12-16: 沉浸风格应该都用 Coda
/// 的元素专辑界面、歌单界面): PlaylistHeader phone form
/// (PlaylistDetailHero.swift:44-62 search capsule inset 20 /
/// top small=8; phoneHero :287-388 artwork
/// min(width*0.68, 300) r12 shadow black 0.18/r18/y10,
/// title detailTitle centred 2 lines at top page=24,
/// avatar 24 + subtitle subheadline at top small=8,
/// metadata subheadline medium secondary at top small=8,
/// actions at top component=16) + PlaylistPrimaryActions
/// (:436-517 star 56 glass circle, play capsule
/// minWidth 116 / height 56 black-white, … 56 glass
/// circle, spacing control=12, row maxWidth 328).
/// The plugin detail page keeps its own copy of the same
/// elements; this is the host pages' one.

/// Detail page content-column width: the window width
/// minus the window's own horizontal safe-area insets
/// (the Duo auxiliary rail on one side). Never derived
/// from the ScrollView's geometry size: on Duo that size
/// is the full window width (the scroll view extends
/// under the rail), so taking it as the column width
/// made the column a rail wider than the safe viewport
/// and SwiftUI centred the overflow — row artwork
/// clipped at the left edge, durations under the rail,
/// and the hero cover, offset from the shifted column,
/// stopping half a rail short of the right window edge
/// with an empty strip beside it (Jack 2026-12-25
/// screenshot, playlist page). Subtracting the
/// ScrollView geometry's safeAreaInsets from its size
/// was the opposite error on pages where the size
/// already excluded the rail. The window's bounds and
/// insets are unambiguous in both forms; geometry
/// change is only the trigger to re-read them
/// (rotation, fold, foreground return).
enum AlohaDetailPageWidth {
    static func safeWidth(fallback: CGFloat) -> CGFloat {
        // Foreground-active scenes only when there are
        // any: on the trip to the home screen the scene
        // leaves the active state and its window's safe
        // area can read as zero (snapshot layout), so a
        // width read then is the full window, rail
        // included. Stored in page state it stuck --
        // the ScrollView size does not change when the
        // insets come back, so no geometry change fired
        // to correct it -- and the column came back a
        // rail too wide, centred overflow, rows off
        // both edges, hero artwork enlarged to the
        // column (Jack 2026-12-25: 退桌面再进内容撑大、
        // 封面没了只剩底色、行全错位).
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let windows = (active.isEmpty ? scenes : active).flatMap { $0.windows }
        // The key window, never the widest window: during
        // a rotation/fold another window (or this one
        // mid-transition) can still report the old,
        // wider bounds, and picking the widest kept the
        // column at the pre-rotation width -- content
        // overflowing both edges until a page switch
        // forced a re-render (Jack 2026-12-25 22:24 HST:
        // 旋转屏幕后变这样，切换一次页面才回到正常).
        guard let window = windows.first(where: { $0.isKeyWindow })
            ?? windows.first(where: { !$0.isHidden })
            ?? windows.first
        else { return max(1, fallback) }
        let insets = window.safeAreaInsets
        return max(1, window.bounds.width - insets.left - insets.right)
    }

    /// Window safe width + leading inset, read from
    /// the window itself (batchIM, Jack 2026-12-26
    /// 19:24 HST 628 playlist screenshot: cover left
    /// two-thirds, ground band right, no mirror).
    /// The cover backdrop used to derive its width
    /// from its own GeometryReader size minus that
    /// reader's safeAreaInsets. The reader sits in
    /// the page background with ignoresSafeArea(top),
    /// so its size already excluded the Duo rail
    /// while its reported trailing inset still read
    /// the rail: the rail was subtracted twice and
    /// the container stopped a rail short of the
    /// safe edge (window ~466, safe ~393, cover
    /// ~307), leaving the ground band and putting
    /// the container's right edge nowhere near the
    /// rail, so the system mirror had no safe-area
    /// edge to extend from. Yingxia reads its page
    /// width once from the page GeometryReader
    /// (DiscoverDetailView.swift:282-284) and never
    /// re-derives it inside the background layer;
    /// here the window bounds/insets are the one
    /// unambiguous source, same as safeWidth above.
    static func windowMetrics(fallback: CGFloat)
        -> (safeWidth: CGFloat, leadingInset: CGFloat) {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let windows = (active.isEmpty ? scenes : active).flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow })
            ?? windows.first(where: { !$0.isHidden })
            ?? windows.first
        else { return (max(1, fallback), 0) }
        let insets = window.safeAreaInsets
        return (max(1, window.bounds.width - insets.left - insets.right),
                insets.left)
    }

    /// A stored page width, clamped synchronously to
    /// the window's current safe width at render time:
    /// even if the state holds a stale transient value,
    /// the column and hero never lay out wider than
    /// the safe viewport.
    static func clamped(_ width: CGFloat) -> CGFloat {
        min(max(width, 1), safeWidth(fallback: width))
    }
}

/// Apple Music album/playlist search drawer
/// (Jack 2026-12-26 19:28 HST, recording
/// dab96a2a): entering the page, its top is
/// already indented up a little -- the search
/// bar is hidden in that top segment; pulling
/// down moves the whole page down, the top
/// segment and the search bar appear together
/// following the finger above the cover, stay
/// when released, continued pulling does not
/// hide it, scrolling up hides it back, and
/// pulling never returns the page. That is the
/// system search drawer, not an overlay capsule
/// driven by our own progress: .searchable with
/// .navigationBarDrawer(displayMode: .automatic)
/// is hidden under the navigation bar on entry
/// and revealed by pulling the content down
/// (Apple SearchFieldPlacement; sarunw.com
/// "Always show search bar in SwiftUI": by
/// default hidden under the title, pull down to
/// reveal, scroll up collapses it back). The
/// system field is the recording's frosted
/// capsule with magnifier, search prompt and
/// mic. Earlier overlay-progress forms
/// (HP/HY/IM) are deleted: a capsule floating
/// over the cover is not the page top segment
/// moving with the page.
private struct AlohaDetailSearchDrawerField: ViewModifier {
    var filter: Binding<String>?
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled, let filter {
            content.searchable(
                text: filter,
                placement: .navigationBarDrawer(
                    displayMode: .automatic),
                prompt: Text(L.string("coda.search")))
        } else {
            content
        }
    }
}

extension View {
    /// Root mount (batchJT, Jack 2026-12-27:
    /// 搜索条都是不对的): the system drawer must
    /// attach to the page's root content under the
    /// navigation container, not to the header
    /// inside the scroll content -- attached in
    /// the header, UIKit never associated it with
    /// the scroll view, hidesSearchBarWhenScrolling
    /// never engaged, and the field showed on
    /// entry. On the root, .automatic hides it
    /// under the bar on entry, pull-down reveals
    /// it above the cover, scroll-up collapses.
    func alohaDetailSearchDrawer(
        filter: Binding<String>, enabled: Bool) -> some View {
        modifier(AlohaDetailSearchDrawerField(
            filter: filter, enabled: enabled))
    }

    /// Pull-to-refresh only where enabled. Artist /
    /// album / playlist detail pages pass false (Jack
    /// 2026-12-27: 下拉刷新没必要): the same pull-down
    /// already reveals the search drawer and stretches
    /// the cover, and Yingxia's DiscoverDetailView has
    /// no refreshable. Plain song lists keep it.
    @ViewBuilder
    func alohaDetailRefreshable(
        enabled: Bool,
        action: @escaping () async -> Void) -> some View {
        if enabled {
            refreshable { await action() }
        } else {
            self
        }
    }
}



// MARK: - Yingxia on-demand detail cover (Jack 2026-12-26 16:42 HST)
//
// Per-page source map (Jack 2026-12-26 17:27 HST: 是
// 发现页，进去的封面): Yingxia's Discover page opens
// a WORK detail (DiscoverView.swift:764,1083,1314
// RouteLink -> DiscoverDetailView), so this cover is
// the album / playlist detail's -- plugin album,
// plugin playlist, host collection (MusicCollection
// View) and Apple album, whichever shelf (探索/推荐/
// 音乐货架) pushed the same detail page. The artist
// page is NOT a Discover work detail: Yingxia opens
// a person page instead (DiscoverView.swift:882,898
// -> DiscoverPersonView, poster wall + 90x135 photo,
// DiscoverPersonView.swift:126-145), and Aloha's
// artist detail source is Coda's ArtistDetailView
// (artwork backdrop :68, PlaylistDetailHero) with
// the #603 safe-area-complete + mirrored dynamic
// cover. BatchHZ-IC applied this modifier to artist
// too -- one modifier over every page -- and the
// tall artist art aspect-fit into the 1.5x box read
// two-thirds wide with a ground band (624). BatchIE
// takes artist back off it; album/playlist keep it.
//
// Album / playlist detail cover follows Yingxia's
// on-demand detail (jo32/tvbox-silicon bdd83ff2, 1.8.48;
// Jack's installed build is newer -- values below are this
// clone's, stated gap): the cover is an independent
// background layer under the scroll view
// (App/DiscoverDetailView.swift:285-310), content starts
// with a transparent placeholder 0.95 x width (wide
// 0.25, :354), cover height width < 600 ? width * 1.5 :
// min(760, width * 0.7) (:284), whole page
// ignoresSafeArea top, navigation bar transparent over
// the art with an empty title (:315-323). The picture is
// pre-rendered into its own colour (DiscoverPainter,
// App/DiscoverArtwork.swift:21-207): bottom progressive
// blur (Gaussian radius width x 0.055, blur band height
// 0.62 -> 0.38) fading into the sampled colour
// (0.52 -> 0.015), page ground is that colour, no frosted
// glass, no mirror. Landscape art fits by width whole
// (pictureHeight = max(artWidth x h/w, heroHeight x 0.6));
// portrait art fills the box scaled 1.2
// (DiscoverArtwork.swift:308-340). Music square covers
// take the portrait branch (only landscape fits by
// width), so a square fills the 1.5 x width box at 1.2 --
// cropped top/bottom/sides exactly as a portrait poster
// is; that mapping is Yingxia's branch rule, not a new
// square form. Pull down stretches from the top anchor
// (fit-by-width) / centre at 1.2 (portrait), scroll up
// drifts at 0.78 and fades past 0.45 of the cover height
// (:317-322); the dynamic cover plays in this layer and
// fades/stops past 0.35 (:349-356, DiscoverDetailView
// .swift:1412-1413). Search stays Aloha's own pull-down
// reveal (Jack 2026-12-26 16:43 HST, superseding the
// delete-search instruction): the same overscroll pull
// drives both -- cover stretch reads the absolute
// scrollY, the capsule progress reads the touch delta
// (system search drawer) -- so one direct pull
// stretches the cover and reveals the search bar
// above it together, continued pulling keeps the
// bar shown while the cover keeps stretching, and
// scrolling up hides the bar while the cover
// drifts/fades. Deviations, stated: cover bytes come
// from Aloha's CoverImageCache (no TMDB w1280 rewrite,
// no MetadataProxy headers), the dynamic cover is
// Aloha's extracted motion artwork filling this box
// (aspect-fill) instead of a trailer, and scrollY needs
// iOS 18 onScrollGeometryChange as in Yingxia
// (DiscoverDetailView.swift:1416-1422); on iOS 17 the
// cover stands still.
//
// batchIB (Jack 2026-12-26 16:47 HST: 封面我们仍然是
// 在安全区，镜像到导航栏) supersedes only the HZ
// full-bleed width, the no-mirror line and the 1.2
// portrait crop above; everything else in this
// section stands. Coexistence, item by item:
// - Independent background layer: still under the
//   scroll view, still non-scrolling; the sampled
//   colour ground fills the whole window (under the
//   rail too -- page ground, not a cover backing, no
//   rectangle edge), while the cover container is
//   exactly the safe-area width (capped pageWidth on
//   wide forms), top flush, leading at the safe-area
//   leading edge (left flush on Duo outer portrait).
// - Mirror: that one container (painted still +
//   dynamic cover, nothing else -- no title, no
//   search capsule) carries backgroundExtensionEffect
//   when it fills the safe width, the Build #603 form
//   Jack approved: the system duplicates it into
//   mirrored, blurred copies under the vertical
//   native navigation bar, whose glass reads frosted
//   over them. No hand-drawn mirrored copy, no
//   backing layer. Wide/capped forms (inner screen,
//   1240 column cap) have no rail to mirror under:
//   extension off, container centred on the column,
//   ground colour fills the rest -- the #603 gate.
// - Complete, uncropped: the painted picture is
//   aspect-fit whole inside the cover box (safe
//   width x mapped hero height), top flush, centred
//   horizontally in the container. Square art fills
//   the safe width exactly (left and right edges at
//   the safe edges, height = width inside the 1.5x
//   box); landscape art fits by width whole; very
//   tall art fits by box height whole. No crop at
//   the top, none at either side, at rest.
// - Pre-rendered colour + bottom frosted transition:
//   the painter's baked progressive blur/fade into
//   the sampled colour stays, and the overlay
//   gradient now runs from the picture's foot (72%
//   of the picture, landscape foot-0.32 as HZ) to
//   solid sampled colour at the picture's bottom
//   edge and below it to the box bottom, so picture,
//   title zone and page ground melt with no hard
//   edge -- the #603 bottom transition in Yingxia's
//   painted form, no second mask over the still.
// - Placeholder + height mapping unchanged: content
//   placeholder 0.95 x width (wide 0.25), box height
//   width < 600 ? width * 1.5 : min(760, width * 0.7),
//   identity over the painted foot as HZ. The box
//   is taller than a square picture; the difference
//   is painted foot/ground, never cropped art.
// - Pull stretch: scale from the top anchor only
//   (landscape 1 + pull/pictureHeight, otherwise
//   1 + pull/heroHeight; the 1.2 base crop is gone),
//   top edge stays flush, the container clip keeps
//   the stretched sides at the safe edges and the
//   mirrored copies carry the stretch under the
//   rail. The dynamic cover stretches by the same
//   top-anchor factor so still and motion stay
//   registered. The system search drawer rides
//   the same pull above the cover top (batchIN).
// - Scroll-up parallax/fade unchanged values: drift
//   0.78, still fades past 0.45 of the box, dynamic
//   fades/stops past 0.35. The portrait pull offset
//   is now up-only (HZ's centre-anchor 1.2 covered a
//   downward offset; top-anchor complete art must
//   not leave a ground strip at the top).
// - Dynamic cover: same box, same layer, aspect-fit
//   whole (fitWhole, top pinned), no grey placeholder
//   square over the painted still, its foot fades
//   over its last 28% into the painted foot below.
// - Entry: box height/placeholder derive from width
//   alone, paint and video only fill the fixed box,
//   so nothing slides on entry (#603). Light/dark
//   still follows the paint verdict (IA) for the
//   navigation bar and the mini player. Classic
//   pages never enable this modifier. Jack
//   2026-12-26 17:31 HST: every immersive page
//   uses this cover form (batchIG supersedes the
//   batchIE/IF per-page narrowing).

struct AlohaYingxiaPaint: @unchecked Sendable {
    let image: CGImage
    let red: Double
    let green: Double
    let blue: Double
    // batchLK (Jack 2026-12-28 01:37 HST, Apple
    // material-mask form + foot multi-column
    // colour, found on GitHub/official docs --
    // not guessed): five colours sampled across
    // the picture's foot edge, left to right, so
    // the solid reconnect below starts from the
    // colours the cover actually ends in at each
    // column, not one averaged foot colour.
    let footColumns: [(Double, Double, Double)]
    /// batchQB (Jack 2027-01-01 23:02 HST:
    /// 人脸避让需加上，框架玻璃位置随封面
    /// 调节): union of detected faces' bottom
    /// edge, normalised 0...1 from the picture
    /// top (Apple Vision
    /// VNDetectFaceRectanglesRequest; its
    /// boundingBox is normalised with a
    /// bottom-left origin, flipped here -- the
    /// same form App/WidgetPublisher.swift
    /// faceFocus already uses). Nil: no face
    /// found, or detection not requested
    /// (only wide artist pages ask, below).
    var faceBottom: CGFloat? = nil
    var color: Color { Color(red: red, green: green, blue: blue) }
    /// batchPH: foot-edge average -- dynamic
    /// ground takes the colour the cover
    /// actually ends in (warm, same family
    /// as the video foot, Apple form), not
    /// the dominant saturated bin above,
    /// which read near-black on 王力宏.
    var footColor: Color {
        guard !footColumns.isEmpty else { return color }
        let n = Double(footColumns.count)
        return Color(
            red: footColumns.reduce(0) { $0 + $1.0 } / n,
            green: footColumns.reduce(0) { $0 + $1.1 } / n,
            blue: footColumns.reduce(0) { $0 + $1.2 } / n)
    }
    /// batchPP (Jack 2027-01-01 19:29 HST:
    /// 封面取色还是不对，是没有计算的乱取色吗):
    /// footColor was a plain sRGB average of
    /// the static still's bottom quarter --
    /// no gamma, no outlier trim (skin, text,
    /// highlights counted equal), no
    /// brightness/saturation control, and
    /// from the still, not the video. Xu's
    /// pale peach foot became a light ground
    /// under a dark video; Jay's orange foot
    /// stayed raw saturated. Apple form: one
    /// ground in the cover's own hue family,
    /// darkened so white title/list ride on
    /// it, one gradient into the foot.
    /// batchPS (Jack 2027-01-01 20:23 HST:
    /// 明明封面的颜色都是深色的多，为什么
    /// 背景取色不一样): PP still deviated --
    /// brightness floor 0.20 lifted dark
    /// covers ~2.5x into brown, saturation
    /// cap 0.58 washed hue to grey-brown,
    /// foot average kept bright columns.
    /// Computed now: darkest three foot
    /// columns, blend foot 60% + dominant
    /// 40% in linear RGB, saturation cap
    /// 0.75 (hue kept), brightness cap
    /// 0.24 with NO floor lift (dark stays
    /// dark; only near-black raised to
    /// 0.05), luminance cap 0.16 so white
    /// text rides. Static pages keep
    /// paint.color untouched (Jack: 静态的
    /// 没有问题); only dynamic wide artist
    /// ground/plate/solid/gradient/tint use
    /// this, all the same colour (batchPL).
    var dynamicGroundColor: Color {
        // batchQK (Jack 2027-01-02 02:30 HST:
        // three Apple artist grounds all differ,
        // ours converged to one colour).
        // Measured Apple grounds (65-85% screen
        // height median): Deng (31,48,56)
        // blue-grey, Jay (9,10,5) near-black,
        // Wang (102,52,19) warm brown. Their
        // cover foot-edge median columns measured
        // the same way: Deng (52,64,69), Jay
        // (15,11,6), Wang (105,52,19) -- Apple
        // ground IS the foot-edge colour, hue
        // and brightness following the cover,
        // no saturation/value clamp, no neutral
        // blend. Ours blended 40% dominant
        // saturated bin (dark pixels excluded,
        // saturation-weighted) then clamped
        // saturation 0.38, value 0.22 and mixed
        // 15% cool neutral, so every cover
        // landed on the same grey. Extract
        // correctly: per-channel median foot
        // column (bright centre outlier column
        // rejected by the median), darkened
        // 0.85, only a luminance cap so white
        // text rides on pale covers. Hue and
        // relative brightness stay the cover's.
        guard !footColumns.isEmpty else { return color }
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            let mid = sorted.count / 2
            return sorted.count % 2 == 1
                ? sorted[mid]
                : (sorted[mid - 1] + sorted[mid]) / 2
        }
        var rgb = (0..<3).map { i in
            median(footColumns.map {
                i == 0 ? $0.0 : i == 1 ? $0.1 : $0.2
            }) * 0.85
        }
        let lum = 0.2126 * rgb[0] + 0.7152 * rgb[1]
            + 0.0722 * rgb[2]
        if lum > 0.30 {
            let k = 0.30 / lum
            rgb = rgb.map { $0 * k }
        }
        return Color(red: rgb[0], green: rgb[1],
                     blue: rgb[2])
    }
    var footColumnColors: [Color] {
        footColumns.map { Color(red: $0.0, green: $0.1, blue: $0.2) }
    }
    var aspect: CGFloat { image.height > 0 ? CGFloat(image.width) / CGFloat(image.height) : 1 }
    var isDark: Bool { red * 0.2126 + green * 0.7152 + blue * 0.0722 < 0.58 }
}

actor AlohaYingxiaPainter {
    static let shared = AlohaYingxiaPainter()
    private lazy var context = CIContext(options: [.cacheIntermediates: false])
    private var cache: [String: AlohaYingxiaPaint] = [:]
    private var order: [String] = []
    private var pending: [String: Task<AlohaYingxiaPaint?, Never>] = [:]

    func paint(_ source: URL,
               detectFace: Bool = false) async -> AlohaYingxiaPaint? {
        // batchQB: face result is part of the
        // cached paint, so a face-detected entry
        // never serves a plain request's slot
        // or the reverse.
        let key = source.absoluteString
            + (detectFace ? "#face" : "")
        if let cached = cache[key] { return cached }
        if let task = pending[key] { return await task.value }
        let task = Task { await self.render(source, detectFace: detectFace) }
        pending[key] = task
        let result = await task.value
        pending[key] = nil
        if let result {
            cache[key] = result
            order.append(key)
            // batchMZ: each paint holds a 1600px
            // decoded bitmap (~10 MB); twelve retained
            // ~120 MB before any page held its own.
            // Six still covers back-and-forth detail
            // navigation.
            if order.count > 6 { cache.removeValue(forKey: order.removeFirst()) }
        }
        return result
    }

    /// batchKN (Jack 2026-12-27 10:46 HST: 静态封面
    /// 的清晰度能高清吗): catalog covers arrive at
    /// shelf size (QQ R300, NetEase param=300, Apple
    /// 600) and the hero stretched them. Ask each CDN
    /// for its large tier -- same host rules as the
    /// lock-screen artwork1024URL (Coda resizedImageURL
    /// tiers), sized for the full-width hero: Apple
    /// mzstatic 3000, QQ R1200, NetEase 1400,
    /// googleusercontent w1920, Kugou 1024. Unknown
    /// hosts keep their URL (signed queries untouched);
    /// a failed large fetch falls back to the original.
    static func highResURL(_ url: URL) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return url }
        if c.scheme == "http" { c.scheme = "https" }
        let host = c.host?.lowercased() ?? ""
        if host.hasSuffix("mzstatic.com") {
            c.path = c.path.replacingOccurrences(
                of: #"\d+x\d+(bb)?\.(jpg|png)"#, with: "3000x3000bb.$2",
                options: .regularExpression)
            return c.url ?? url
        }
        if host == "y.gtimg.cn" || host.hasSuffix(".qpic.cn") {
            c.path = c.path.replacingOccurrences(
                of: #"(T00[12])(?:R\d+x\d+)?(M000)"#,
                with: "$1R1200x1200$2", options: .regularExpression)
            return c.url ?? url
        }
        if host.hasSuffix("music.126.net") || host.hasSuffix("music.127.net") {
            var items = c.percentEncodedQuery?.components(separatedBy: "&").filter {
                $0.components(separatedBy: "=").first?.removingPercentEncoding != "param"
            } ?? []
            items.append("param=1400y1400")
            c.percentEncodedQuery = items.joined(separator: "&")
            return c.url ?? url
        }
        if host.hasSuffix("googleusercontent.com") {
            c.path = c.path.replacingOccurrences(
                of: #"=w\d+-h\d+.*$"#, with: "=w1920-h1920-l90-rj",
                options: .regularExpression)
            return c.url ?? url
        }
        if host == "kugou.com" || host.hasSuffix(".kugou.com") {
            var seg = c.path.components(separatedBy: "/")
            if seg.count > 3, ["stdmusic", "softhead", "custom"].contains(seg[1]),
               Int(seg[2]) != nil { seg[2] = "1024"; c.path = seg.joined(separator: "/") }
            c.path = c.path.replacingOccurrences(of: "{size}", with: "1024")
            return c.url ?? url
        }
        return url
    }

    private func render(_ url: URL,
                        detectFace: Bool = false) async -> AlohaYingxiaPaint? {
        let large = Self.highResURL(url)
        var fetched = await CoverImageCache.shared.data(for: large)
        if fetched == nil, large != url {
            fetched = await CoverImageCache.shared.data(for: url)
        }
        guard let data = fetched,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600,
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return nil }
        let sampled = palette(decoded)
        // batchKM (Jack 2026-12-27 10:17 HST: 视角上
        // 静态没有动态视频衔接好，是否同一套框架):
        // same framework, but the still's foot was
        // baked into the paint (progressive blur +
        // colour fade at picture fractions) while the
        // dynamic foot is a drawn gradient layer over
        // the video (batchKD) -- two foot algorithms,
        // and the baked one joined worse. The painter
        // now returns the picture untouched; the
        // still gets the dynamic layer's own footFade
        // gradient in artwork() below, one layer, one
        // join, static and dynamic alike.
        return AlohaYingxiaPaint(
            image: decoded,
            red: sampled.main.0, green: sampled.main.1,
            blue: sampled.main.2,
            footColumns: sampled.footColumns,
            faceBottom: detectFace
                ? Self.faceBottom(source) : nil)
    }

    /// batchQB: Apple Vision face rectangles
    /// on a 640px thumbnail of the same source
    /// (transform applied, displayed-image
    /// coordinates; the 1600px hero bitmap is
    /// never re-decoded for this). Runs in
    /// this actor, off the main thread, once
    /// per cached cover. Union of all faces
    /// (group covers keep everyone clear of
    /// the title), bottom edge flipped from
    /// Vision's bottom-left origin to a
    /// fraction from the picture top.
    private static func faceBottom(
        _ source: CGImageSource) -> CGFloat? {
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(
            source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 640,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary) else { return nil }
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: thumb)
        guard (try? handler.perform([request])) != nil,
              let faces = request.results,
              !faces.isEmpty else { return nil }
        var union = faces[0].boundingBox
        for face in faces.dropFirst() {
            union = union.union(face.boundingBox)
        }
        return min(max(1 - union.minY, 0), 1)
    }

    private func palette(_ image: CGImage)
        -> (main: (Double, Double, Double),
            footColumns: [(Double, Double, Double)]) {
        let width = 24, height = 36
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let bitmap = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            return ((0.08, 0.08, 0.08),
                    Array(repeating: (0.08, 0.08, 0.08),
                          count: 5))
        }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        struct Bin { var weight = 0.0; var r = 0.0; var g = 0.0; var b = 0.0 }
        var bins: [Int: Bin] = [:]
        for y in 0..<22 {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Double(pixels[i]) / 255
                let g = Double(pixels[i + 1]) / 255
                let b = Double(pixels[i + 2]) / 255
                let high = max(r, g, b), low = min(r, g, b)
                guard high > 0.055, low < 0.88 else { continue }
                let saturation = high > 0 ? (high - low) / high : 0
                let weight = (0.35 + saturation * 1.65) * (1 - Double(y) / 45)
                let key = Int(r * 5) * 36 + Int(g * 5) * 6 + Int(b * 5)
                var bin = bins[key, default: Bin()]
                bin.weight += weight
                bin.r += r * weight; bin.g += g * weight; bin.b += b * weight
                bins[key] = bin
            }
        }
        // batchLK: sample the foot edge in five
        // columns (bottom quarter, weighted toward
        // the last row); each column keeps its own
        // average so left/right foot colours both
        // reconnect, where batchLD's single foot
        // colour left a visible boundary whenever
        // the ground colour differed from the foot.
        var columns = [Bin](repeating: Bin(), count: 5)
        for y in 27..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let near = 0.4 + Double(y - 27) / 9
                let column = min(4, x * 5 / width)
                columns[column].weight += near
                columns[column].r += Double(pixels[i]) / 255 * near
                columns[column].g += Double(pixels[i + 1]) / 255 * near
                columns[column].b += Double(pixels[i + 2]) / 255 * near
            }
        }
        let footColumns = columns.map { bin in
            (bin.r / max(bin.weight, 0.001),
             bin.g / max(bin.weight, 0.001),
             bin.b / max(bin.weight, 0.001))
        }
        guard let dominant = bins.values.max(by: { $0.weight < $1.weight }),
              dominant.weight > 0
        else { return ((0.08, 0.08, 0.08), footColumns) }
        return ((dominant.r / dominant.weight,
                 dominant.g / dominant.weight,
                 dominant.b / dominant.weight), footColumns)
    }
}

/// The independent cover background layer
/// (DiscoverBackdrop, DiscoverArtwork.swift:230-370),
/// batchIB form: the sampled colour ground fills the
/// whole window, but the cover itself sits complete
/// inside the safe area (Jack 2026-12-26 16:47 HST)
/// and the system mirrors that one container under
/// the vertical native navigation bar
/// (backgroundExtensionEffect, Build #603 form) --
/// HZ's full-bleed art under the rail is superseded.
/// Corner-only Duo avoidance: only the rail/camera
/// inset is outside the container, everything else
/// fills; the inner screen's capped column centres
/// the container with ground colour around it.
/// Content placeholder height as a fraction of the
/// cover width, published by AlohaYingxiaDetailCover
/// (batchJZ, Jack 2026-12-27 07:08 HST: static
/// square cover, large empty band under its foot,
/// title far below). Yingxia's 0.95 placeholder
/// (DiscoverDetailView.swift:354) is sized for a
/// tall poster filling the 1.5 x width hero box;
/// a static square picture is only 1.0 x width
/// tall and its short foot fades from 30% above
/// its foot (Foot.short), so the visible cover
/// ends near 0.70 x width and the 0.95 placeholder
/// left ~0.25 x width of empty ground above the
/// title. The fraction therefore follows the
/// picture's own foot: square/landscape stills
/// use 0.70 / aspect (pictureHeight = width /
/// aspect, opaque to 70% of it), tall artist art
/// and a ready dynamic cover (which fills the
/// hero box) keep Yingxia's 0.95.
private struct AlohaYingxiaPlaceholderFractionKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0.95
}
extension EnvironmentValues {
    var alohaYingxiaPlaceholderFraction: CGFloat {
        get { self[AlohaYingxiaPlaceholderFractionKey.self] }
        set { self[AlohaYingxiaPlaceholderFractionKey.self] = newValue }
    }
}

/// Wide-form placeholder height in POINTS, published
/// by AlohaYingxiaDetailCover (batchOB, Jack
/// 2026-12-31 16:46 HST Apple Music position).
/// BatchNY published a fraction computed from a
/// width read imperatively in the modifier body
/// with nothing invalidating it: folded/rotated,
/// the fraction kept the old form's value while
/// consumers multiplied it by the new width --
/// title at 0.95 x 699 on the inner portrait,
/// off-screen in landscape. A height in points
/// cannot be re-multiplied by a second width:
/// backdrop and every consumer read this one
/// value, derived from the observed live window
/// width (AlohaLandscapeState, the batchNV
/// recommend-shelf route), so fold/rotation
/// republishes and both sides move together.
/// Nil on narrow forms (fraction path unchanged)
/// and where the backdrop is disabled (default
/// style, iPad split), so those keep the old
/// 0.25-wide / fraction placeholder exactly.
private struct AlohaWideCoverPlaceholderHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}
extension EnvironmentValues {
    var alohaWideCoverPlaceholderHeight: CGFloat? {
        get { self[AlohaWideCoverPlaceholderHeightKey.self] }
        set { self[AlohaWideCoverPlaceholderHeightKey.self] = newValue }
    }
}

struct AlohaYingxiaDetailCover: ViewModifier {
    let coverURL: URL?
    var motionQuery: AlohaDetailMotionQuery? = nil
    /// Page (safe-area) width for the cover height, as
    /// Yingxia passes its GeometryReader width; the
    /// cover container is this width, never wider than
    /// the measured safe width.
    var pageWidth: CGFloat? = nil
    var enabled = true
    /// Artist page only (batchOG, Jack
    /// 2026-12-31 20:12 HST: 歌手页内屏的
    /// 封面需要适当的上移五分之一; 20:09 HST
    /// 外屏不要修; batchOH 20:13 HST:
    /// 主要还是播放和标题蒙板这些没做对
    /// 位置): on the wide inner form the
    /// picture/video CONTENT lifts by one
    /// fifth of the band height inside its
    /// clipped hero frame, so the face
    /// clears the title/play row below --
    /// but the dissolve masks and the
    /// mirrored wash stay registered to
    /// the plate (0.72 -> 1.0 hero, wash
    /// peak at the foot), exactly where
    /// the title placeholder (batchOF,
    /// 0.95 hero + 24) puts the title:
    /// inside the dissolve at the cover
    /// foot. OG lifted masks and wash with
    /// the picture, which moved the whole
    /// dissolve up onto the lower face
    /// (0.52 -> 0.80 hero) and left plain
    /// ground between dissolve end and
    /// title. Album/playlist, narrow outer
    /// forms, default style and the iPad
    /// split never set this.
    var artistWideCoverLift = false
    @State private var paint: AlohaYingxiaPaint?
    @State private var scrollY: CGFloat = 0
    /// Search-drawer inset growth (batchJU, Jack
    /// 2026-12-27 04:39 HST; corrected batchJX
    /// 07:04 HST): revealing the system search
    /// drawer grows the scroll view's top content
    /// inset, pushing the scrolling title down by
    /// that amount -- a large empty band opened
    /// between the cover foot and the title. JU
    /// offset the backdrop down by the growth,
    /// which exposed a solid sampled-colour band
    /// above the cover top and pushed the whole
    /// page down (Jack #650: 下拉顶部露出来把整页
    /// 顶下去; the search bar itself is fine and
    /// its hiding is untouched). Instead the
    /// backdrop stays top-flush, extending under
    /// the revealed search bar with no solid band,
    /// and the scroll content counter-offsets by
    /// the growth: the inset push and the counter-
    /// offset cancel, the title tracks the finger
    /// only, and the cover-foot-to-title gap is
    /// constant. Baseline is the smallest inset
    /// seen (drawer hidden); growth above it is
    /// the drawer's.
    @State private var baselineInsetTop: CGFloat?
    @State private var searchInsetDelta: CGFloat = 0
    /// Dynamic cover first frame ready (batchIY):
    /// the painted still hides once it is, as
    /// Yingxia's does (DiscoverArtwork.swift:322),
    /// so the dynamic layer's scroll fade never
    /// turns translucent over an opaque still
    /// (Jack 2026-12-26 #636 上滑重叠封面).
    /// Reset whenever the cover or query changes.
    @State private var motionReady = false
    /// batchLA: dynamic source aspect, reported by
    /// the motion layer; hero box takes source ratio.
    @State private var motionAspect: CGFloat?
    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    /// Live window width/insets, observed (batchOB):
    /// the one width source for backdrop and the
    /// published placeholder height. Republishes
    /// on fold/rotation (refreshSoon), unlike the
    /// imperative safeWidth read batchNY used.
    @ObservedObject private var landscape =
        AlohaLandscapeState.shared
    @ObservedObject private var thermal =
        AlohaThermalState.shared
    /// This cover's slot in the verdict stack
    /// (`AlohaDetailSchemeVerdict`).
    @State private var verdictToken = UUID()

    /// Placeholder fraction for the content title
    /// (batchJZ, see AlohaYingxiaPlaceholderFractionKey):
    /// dynamic ready or tall art keeps 0.95, a
    /// square/landscape still ends at its faded
    /// foot. Before the paint lands, non-artist
    /// pages assume the square music cover so the
    /// title does not jump when the paint arrives;
    /// artist pages assume tall art.
    /// Source aspect driving the hero box (batchLA):
    /// dynamic once ready, else the still's own.
    private var coverAspect: CGFloat {
        // batchLC (Jack 2026-12-27 22:30 HST: 有些
        // 页面进去动态封面显示在中间两边空，要切
        // 页面才恢复正常): the motion aspect drives
        // the box as soon as it is known, not only
        // once ready. Gating it on motionReady left
        // the box at the still's square ratio while
        // the tall video aspect-fit inside it --
        // centred, empty bands both sides -- until
        // a page switch re-ran layout with both
        // values set. Known aspect = correct box
        // before the first frame, full width.
        let aspect = motionAspect ?? paint?.aspect ?? 1
        return min(max(aspect, 0.4), 2.5)
    }

    private var placeholderFraction: CGFloat {
        // batchLA (Jack 2026-12-27 17:40 HST:
        // 封面不能裁): hero box takes the source
        // ratio, so the title placeholder follows
        // the box foot: 0.95 of the box height as
        // a width fraction (square 0.95, tall 3:4
        // ~1.27, wide proportionally less).
        0.95 / coverAspect
    }

    /// Live safe width from the observed window
    /// state; caller pageWidth only until the
    /// first publish lands (onAppear refresh).
    private var liveSafeWidth: CGFloat {
        landscape.windowWidth > 0
            ? max(1, landscape.windowWidth
                  - landscape.windowSafeLeft
                  - landscape.windowSafeRight)
            : max(1, pageWidth ?? 393)
    }

    /// Wide band height (batchOB, Jack 2026-12-31
    /// 16:46 HST Apple Music screenshots, Duo
    /// inner): cover complete left/right, title
    /// at the cover foot -- portrait title top
    /// ~337 of 993, landscape ~384 of 699 (55%).
    /// Title top = 0.95 x band + 24 (identity
    /// titleTop), so band = min(380, 0.47 x
    /// width): inner portrait 699 -> 329, title
    /// 337; inner landscape 993 -> 380, title
    /// 385. Capped by width/coverAspect so the
    /// band aspect is never below the source
    /// aspect: aspect-fill reaches both edges
    /// and crops top/bottom only, left/right
    /// complete (16:9 and square sources both
    /// clear the cap at these widths). BatchNY's
    /// 300 Coda cap put the landscape title at
    /// 309, well above Apple Music's foot.
    private func heroHeight(width: CGFloat) -> CGFloat {
        width < 600
            ? width / coverAspect
            : min(380, width * 0.47, width / coverAspect)
    }

    /// Placeholder height in points for wide
    /// forms, nil narrow (see the environment
    /// key): 0.95 of the band, title inside the
    /// foot dissolve exactly as narrow forms.
    /// Unified framework drop (batchOJ, Jack
    /// 2026-12-31 21:04 HST: 都是统一一套的
    /// 框架，不可能只修改播放按钮和标题，
    /// 都需要统一元素向下移才对): ONE offset
    /// for the whole framework element group
    /// on the wide artist form -- plate
    /// ground, mirrored wash, both dissolve
    /// masks, solid reconnect (the backdrop
    /// plate offset below) and the title
    /// placeholder here, so subtitle,
    /// metadata, play row and content start
    /// ride down with it, every relative
    /// registration unchanged. Half the
    /// picture lift (0.1 hero: inner
    /// portrait 33pt, inner landscape
    /// 38pt); the picture content lifts by
    /// lift + drop inside the dropped plate,
    /// so its net position stays exactly
    /// batchOG's one-fifth lift and the face
    /// gains the full drop of clearance from
    /// the dissolve/title/play group.
    /// Landscape title lands 423/699 =
    /// 60.5% (Apple Music ~59%); portrait
    /// 370/993 = 37.3%. Album/playlist keep
    /// the undropped framework: no picture
    /// lift there and their title already
    /// sits at the cover foot -- dropping
    /// them would break that registration.
    /// batchQB (Jack 2027-01-01 23:02 HST:
    /// 人脸避让需加上，框架玻璃位置随封面
    /// 调节): the framework drop is no longer
    /// a fixed 0.1 hero. The detected face's
    /// bottom edge is mapped into plate
    /// coordinates -- static picture displayed
    /// height max(width/aspect, frame) top-
    /// pinned, lifted by the 0.2 hero sampling
    /// lift -- and if the title group (0.95
    /// hero + base drop + 24, minus the
    /// dynamic aspect lift) would sit closer
    /// than the clearance below the chin, the
    /// WHOLE framework group moves down by
    /// the shortfall, clamped 0.25 hero:
    /// frameworkDrop feeds the plate ground,
    /// wash, dissolve topExtension, frost/
    /// glass plate height and rise/peak
    /// (frostStops), solid reconnect, video
    /// frame height and the title placeholder
    /// alike, so glass position, framework
    /// and title/play all follow the cover's
    /// face as one group (batchOJ unified
    /// rule), static and dynamic alike (the
    /// dynamic page's face is the still's --
    /// no video-frame detection, disclosed).
    /// Face already clear: shift 0, the
    /// confirmed form untouched. No face
    /// detected: shift 0.
    private func faceFrameworkShift(
        width: CGFloat) -> CGFloat {
        guard artistWideCoverLift, width >= 600,
              let paint, let faceBottom = paint.faceBottom
        else { return 0 }
        let hero = heroHeight(width: width)
        let lift = hero * 0.2
        let frame = hero + hero * 0.1 + lift + 26
        let displayed = max(width / max(paint.aspect, 0.01),
                            frame)
        let facePlate = faceBottom * displayed - lift
        let dynamicAspect = motionAspect ?? 16.0 / 9.0
        let dynamicLift: CGFloat =
            motionQuery != nil
            ? hero * min(max((dynamicAspect - 1) * 0.22, 0), 0.18)
                * (landscape.isLandscape ? 0.62 : 1)
            : 0
        let titleTop = hero * 0.95 + hero * 0.1
            + 24 - dynamicLift
        let clearance = hero
            * (motionQuery != nil ? 0.12 : 0.22)
        return min(max(facePlate + clearance - titleTop, 0),
                   hero * 0.25)
    }

    private func frameworkDrop(width: CGFloat) -> CGFloat {
        artistWideCoverLift && width >= 600
            ? heroHeight(width: width) * 0.1
                + faceFrameworkShift(width: width)
            : 0
    }

    private var widePlaceholderHeight: CGFloat? {
        let width = liveSafeWidth
        guard width >= 600 else { return nil }
        // batchPI (Jack 2027-01-01 18:31 HST:
        // 不是整组上移，苹果音乐应该是按
        // 封面来动态调整的，不是固定死):
        // PH's fixed 50/40pt lift withdrawn.
        // The title/play group follows the
        // cover's own aspect: a wide video is
        // short at full width, so its foot
        // dissolve ends higher and the group
        // rides up with it; a square/tall
        // cover keeps the full hero foot.
        // Lift = hero x clamp((aspect-1) x
        // 0.22, 0, 0.18), landscape scaled
        // 0.62 (short screen: Apple landscape
        // title stays ~55%). Aspect is the
        // motion source's once known, 16:9
        // assumed for a dynamic page until
        // then, so the group does not jump
        // when the video lands. Subtitle/
        // metadata rows kept (disclosed).
        // Portrait title: 3:4/1:1 369,
        // 4:3 345, 16:9 313, 21:9 285.
        // Landscape: 423 / 406 / 383 / 381.
        let hero = heroHeight(width: width)
        let dynamicAspect = motionAspect ?? 16.0 / 9.0
        let dynamicLift: CGFloat =
            artistWideCoverLift && motionQuery != nil
            ? hero * min(max((dynamicAspect - 1) * 0.22, 0), 0.18)
                * (landscape.isLandscape ? 0.62 : 1)
            : 0
        return heroHeight(width: width) * 0.95
            + frameworkDrop(width: width)
            - dynamicLift
    }

    /// batchPU (Build #770: compiler unable to
    /// type-check expression in reasonable time
    /// at the solid reconnect): the dynamic/
    /// static ground colour choice, explicit
    /// Color return, shared by the whole-window
    /// ground, plate fill and solid reconnect
    /// instead of three inline ternary + ??
    /// expressions inside the backdrop's giant
    /// ViewBuilder. Same colours, same gates.
    private func groundColor(dynamic: Bool) -> Color {
        let chosen: Color? = dynamic
            ? paint?.dynamicGroundColor : paint?.color
        return chosen ?? Color(white: 0.06)
    }

    /// batchPU: solid reconnect layer split out
    /// of the backdrop ZStack (see groundColor)
    /// with explicit typed locals; geometry,
    /// colour, opacity identical to batchPR.
    @ViewBuilder
    private func solidReconnect(
        width: CGFloat, heroHeight: CGFloat,
        plateHeight: CGFloat,
        frameworkDrop: CGFloat, coverLift: CGFloat,
        solidProgress: CGFloat) -> some View {
        let dynamic: Bool = coverLift > 0 && motionQuery != nil // batchQJ ground from paint, no flash
        let color: Color = groundColor(dynamic: dynamic)
        let height: CGFloat = coverLift > 0
            ? heroHeight * 1.75 + (motionReady ? 800 : 0)
            : plateHeight
        let offsetY: CGFloat = frameworkDrop
            - max(0, scrollY) * 0.78
            - (dynamic ? 800 : 0)
        color
            .overlay(Color.black.opacity(0))
            .frame(width: width, height: height)
            .offset(y: offsetY)
            .opacity(solidProgress)
            .allowsHitTesting(false)
    }

    /// batchPU: plate fill split out likewise.
    @ViewBuilder
    private func plateFill(
        width: CGFloat, plateHeight: CGFloat,
        frameworkDrop: CGFloat,
        coverLift: CGFloat) -> some View {
        let dynamic: Bool = coverLift > 0 && motionQuery != nil // batchQJ
        let color: Color = groundColor(dynamic: dynamic)
        color
            .frame(width: width, height: plateHeight)
            .offset(y: frameworkDrop)
            .animation(.easeInOut(duration: 0.35),
                       value: motionReady)
    }

    func body(content: Content) -> some View {
        if enabled {
            // Yingxia's page structure
            // (DiscoverDetailView.swift:285-310):
            // one ZStack, cover background layer
            // under the scroll view, whole page
            // ignoresSafeArea top. batchIM moves the
            // container out of the .background layer
            // into this ZStack, the layer the #603
            // approved mirror lived in (artwork in
            // the scroll content): nested inside
            // .background the extension never fired
            // on device (628: solid ground under the
            // rail, no mirrored copy), and the
            // background reader's geometry double-
            // subtracted the rail (windowMetrics).
            // Sampled-colour ground layer restored
            // for every cover page (batchKC).
            ZStack(alignment: .topLeading) {
                // Sampled-colour ground, whole window,
                // static and dynamic alike (batchKC,
                // Jack 2026-12-27 08:02 HST #652:
                // 你把封面取色的去除了). JY removed
                // this layer and KA restored it only
                // once the dynamic cover was ready, so
                // a static page's foot fade melted
                // into the white page ground and the
                // hero box bottom cut a hard edge
                // across it. Yingxia's form
                // (DiscoverArtwork.swift:281: paint
                // colour as the backdrop ground, :8
                // the picture merges into its own
                // colour so background and scrolling
                // shelves join): the ground fills the
                // whole window under the rail, the
                // baked foot fade ends in this same
                // colour, and below the hero box the
                // ground continues -- no solid band,
                // no hard edge, title and list ride
                // on the cover's own colour.
                // batchPH: dynamic ground = foot
                // average (above), warm same
                // family; PG's black 0.45
                // darkening withdrawn (封面取色
                // 就是乱来的 -- near-black
                // ground under a warm video).
                groundColor(dynamic: artistWideCoverLift
                    && liveSafeWidth >= 600
                    && motionQuery != nil) // batchQJ
                    // batchPG (Jack 2027-01-01 18:21
                    // HST Apple vs ours dynamic
                    // screenshots): Apple's dynamic
                    // page ground is near-black
                    // under the video foot; ours
                    // stayed the sampled mid-brown
                    // over the whole list. Wide
                    // artist dynamic pages darken
                    // the sampled ground toward
                    // black (same hue, Apple form),
                    // riding motionReady's 0.35
                    // crossfade; static pages and
                    // every other form unchanged.
                    .overlay(Color.black.opacity(0))
                    .animation(.easeInOut(duration: 0.35),
                               value: motionReady)
                    .ignoresSafeArea()
                // Backdrop top-flush always (batchJX):
                // it extends under the revealed search
                // bar, never offset down leaving a
                // solid band above the cover. The
                // content counter-offsets the drawer
                // inset growth instead (see
                // searchInsetDelta above).
                backdrop
                content
                    .environment(\.alohaYingxiaPlaceholderFraction,
                                 placeholderFraction)
                    .environment(\.alohaWideCoverPlaceholderHeight,
                                 widePlaceholderHeight)
                    .offset(y: -searchInsetDelta)
            }
            .ignoresSafeArea(edges: .top)
                // batchPP: dynamic ground is
                // computed dark (above), so the
                // scheme verdict follows it --
                // a pale still (Xu) no longer
                // puts black text on the dark
                // dynamic ground. Static verdict
                // unchanged.
                .environment(\.colorScheme,
                             ((artistWideCoverLift
                               && liveSafeWidth >= 600
                               && motionQuery != nil)
                              || (paint?.isDark ?? true))
                             ? .dark : .light)
                .toolbarColorScheme(((artistWideCoverLift
                                      && liveSafeWidth >= 600
                                      && motionQuery != nil)
                                     || (paint?.isDark ?? true))
                                    ? .dark : .light,
                                    for: .navigationBar)
                .modifier(AlohaYingxiaScrollReporter(
                    scrollY: $scrollY,
                    onInsetTop: { inset in
                        if baselineInsetTop == nil
                            || inset < baselineInsetTop! {
                            baselineInsetTop = inset
                        }
                        searchInsetDelta = max(
                            0, inset - (baselineInsetTop ?? inset))
                    }))
                .task(id: (coverURL?.absoluteString ?? "")
                      + (artistWideCoverLift ? "#face" : "")) {
                    motionReady = false
                    motionAspect = nil
                    guard let coverURL else { paint = nil; return }
                    // batchQB: only wide artist
                    // pages pay Vision detection.
                    paint = await AlohaYingxiaPainter.shared
                        .paint(coverURL,
                               detectFace: artistWideCoverLift)
                }
                .onChange(of: motionQuery?.identity) { _, _ in
                    motionReady = false
                    motionAspect = nil
                }
                // Jack 2026-12-26 16:45: the mini player
                // follows this same verdict as the
                // navigation bar above — Yingxia's
                // `dark = paint?.isDark ?? true`
                // (DiscoverDetailView.swift:67), dark
                // until the paint lands. Published
                // while showing, cleared on leaving so
                // the page/theme verdict switches back.
                .onAppear {
                    landscape.refresh()
                    AlohaDetailSchemeVerdict.shared.set(
                        verdictToken,
                        isDark: paint?.isDark ?? true)
                }
                .onChange(of: paint?.isDark) { _, isDark in
                    AlohaDetailSchemeVerdict.shared.set(
                        verdictToken, isDark: isDark ?? true)
                }
                .onDisappear {
                    AlohaDetailSchemeVerdict.shared.clear(
                        verdictToken)
                }
                .onChange(of: enabled) { _, on in
                    if on {
                        AlohaDetailSchemeVerdict.shared.set(
                            verdictToken,
                            isDark: paint?.isDark ?? true)
                    } else {
                        AlohaDetailSchemeVerdict.shared.clear(
                            verdictToken)
                    }
                }
        } else {
            content
                .onAppear {
                    AlohaDetailSchemeVerdict.shared.clear(
                        verdictToken)
                }
        }
    }

    /// The cover container: safe-area width, top
    /// flush, one extended view. Only the top safe
    /// area is ignored (cover top at the window top,
    /// #603). Width and leading edge come from the
    /// window (batchIM, windowMetrics), never this
    /// layer's geometry insets. Duo outer portrait:
    /// left flush,
    /// right edge at the rail, system mirror under
    /// the rail; rail-left forms mirror to that side
    /// the same way. A capped container (inner screen
    /// 1240 column) centres on the column and does
    /// not extend -- no rail, ground colour around it.
    private var backdrop: some View {
        GeometryReader { geometry in
            // Width from the window, never this
            // reader's size minus its insets
            // (batchIM double-subtraction, see
            // windowMetrics). The geometry reader
            // remains only as the re-render trigger
            // on rotation/fold and for the layer's
            // global position below. A caller
            // pageWidth narrower than the safe
            // width (capped column) still caps the
            // container; 1240 caps it on the inner
            // screen, centred, extension off.
            let metrics = AlohaDetailPageWidth.windowMetrics(
                fallback: geometry.size.width)
            // batchOB: backdrop and placeholder
            // height share the observed live width;
            // windowMetrics is only the pre-publish
            // fallback. GeometryReader remains the
            // fold/rotation re-render trigger.
            let safeWidth = landscape.windowWidth > 0
                ? liveSafeWidth : metrics.safeWidth
            // Compact width (Duo outer, straight
            // iPhone -- official size class): the
            // container IS the safe width, never a
            // measured pageWidth a point short of
            // it, which switched the extension gate
            // below off and left the rail unmirrored
            // (#603's exact failure, GN: side below
            // layoutWidth disabled the mirror).
            // Regular forms keep the capped column.
            // batchNT (Jack 2026-12-31 04:20 HST:
            // Duo展开竖屏横屏歌手页封面左右没有
            // 全满屏): the cover container is the
            // safe width on every form, never the
            // 1240 content column -- Yingxia's
            // backdrop artWidth is the full page
            // width (DiscoverArtwork.swift:348
            // artWidth: max(width, proxy.size.width)),
            // the column cap is for content only.
            // Inner screen has no rail, so safe
            // width is the window's left-to-right
            // full width in both orientations.
            let width = safeWidth
            // batchLA: box = source ratio at safe
            // width (square box, tall 3:4, original
            // ratio), whole cover, no crop; wide
            // forms keep the capped band, aspect-fit
            // whole inside it.
            let heroHeight = heroHeight(width: width)
            // Framework extends down (batchKG,
            // Jack 2026-12-27 08:16 HST: 不是扩大
            // 框架，是封面整比扩大时框架没有跟随
            // 向下扩): the cover layers keep their
            // uniform top-anchor pull scale, so a
            // hero-height cover grows to
            // heroHeight + pull; the framework
            // itself is not scaled (KF's whole-
            // container scale is reverted), its
            // height extends down by the same pull
            // so ground, foot mask and mirrored
            // extension cover the enlarged cover
            // and no ground colour is exposed.
            let pull = max(0, -scrollY)
            let frameHeight = heroHeight + pull
            let pullScale = 1 + pull / max(heroHeight, 1)
            // Scroll blur only (batchKI/KJ, Jack
            // 2026-12-27 08:44 HST Apple Music
            // artist-page recording, 08:46 HST:
            // 透明不要，透明了显示一整块底色).
            // Scrolling up the cover gradually
            // blurs, pulling back down restores
            // it sharp; static and dynamic alike.
            // One progress drives both layers:
            // no blur through the first half of
            // that scroll (batchKL, Jack
            // 2026-12-27 10:10 HST: 向上滑动模糊
            // 太快了，应该到一半之后才开始模糊，
            // 不是一开始滑就模糊), then the
            // radius grows to 24 over the second
            // half, reaching full at 0.55 hero
            // heights, while opacity stays 1 --
            // fading the cover
            // out only exposed the whole sampled
            // ground as one solid block. The
            // still in artwork() below with the
            // same formula. SwiftUI blur(radius:)
            // is Apple's cover-art blur form
            // (WWDC26 Compose advanced graphics
            // effects with SwiftUI: blurred cover
            // art, .blur(radius: 30)); radius is
            // quantised to whole points so the
            // layer does not re-blur on every
            // sub-point scroll tick.
            // batchKP (Jack 2026-12-27 15:24 HST:
            // 模糊过渡没做好，先是一半后开始模糊
            // 慢慢加深到剩三分之一的地方就开始
            // 变实色接回): clear through the
            // first half of the hero scroll, blur
            // deepens gradually over the second
            // half, and once only a third of the
            // cover remains the sampled solid
            // gradually reconnects over it (the
            // overlay below), reaching full solid
            // as the cover leaves -- no jump, no
            // sudden block. Static/dynamic alike.
            let scrollProgress = min(1, max(0,
                scrollY / max(heroHeight, 1)))
            // batchPV (Jack 2027-01-01 21:57 HST
            // video: dynamic cover suddenly
            // flashes out on scroll-up): one
            // continuous eased progress drives
            // blur and solid together on the
            // dynamic wide artist page.
            // batchPR stacked three ramps --
            // video opacity 1-solid, solid
            // overlay opacity solid (cover
            // visibility (1-s)^2), blur from
            // 0.5 in whole-point steps -- so
            // the cover vanished in a rush
            // mid-scroll. Now: smootherstep
            // over 0.45...1.0, blur follows
            // the same curve in half-point
            // steps, video itself never
            // fades (the solid layer alone
            // covers it, extended 800pt
            // above the window, batchPR, so
            // the top never exposes).
            // Static keeps its ramps.
            let dynamicScroll = artistWideCoverLift
                && width >= 600 && motionReady
            let dynamicProgress = Self.smootherstep(
                min(1, max(0,
                    (scrollProgress - 0.45) / 0.55)))
            let blurProgress = dynamicScroll
                ? dynamicProgress
                : max(0, (scrollProgress - 0.5) * 2)
            // Thermal cap (batchOC): serious halves
            // the scroll blur, critical none.
            let coverBlur = dynamicScroll
                ? (blurProgress * thermal.coverBlurCap * 2)
                    .rounded() / 2
                : (blurProgress * thermal.coverBlurCap)
                    .rounded()
            // batchPR (Jack 2027-01-01 20:20 HST
            // video: dynamic cover top exposed
            // on scroll-up): dynamic wide artist
            // solid reconnect starts at 0.45
            // hero instead of 2/3, so the dark
            // blurred video top band reconnects
            // into the ground before it can sit
            // exposed above the brown plate.
            // Static keeps 2/3 (没有问题).
            let solidProgress = dynamicScroll
                ? dynamicProgress
                : min(1, max(0,
                    (scrollProgress - 2.0 / 3.0) * 3))
            // batchLO (Jack 2026-12-28 03:16 HST:
            // 蒙板为什么是和底板分开的，不是应该
            // 一体的吗): one plate. The backdrop is
            // a single frame; ground, cover,
            // material and foot colours all live
            // in that frame, and the mask is
            // gradient stops in plate coordinates --
            // no floating layer, no offset, nothing
            // at a different scroll speed from the
            // plate it joins.
            // batchLP (Jack 2026-12-28 03:24 HST:
            // 蒙板刚好渐变到封面脚就可以，不能挡
            // 封面太多): the band now ends exactly
            // at the cover foot and starts low --
            // the last 0.28 of the hero (Yingxia's
            // foot-fade start, DiscoverArtwork
            // .swift:339, before batchKE moved the
            // drawn fade to 0.86) -- instead of
            // batchLN's band below the play button
            // frosting the ground under the title.
            // Cover above the band stays clear;
            // material frosts the first half of
            // the band, foot columns fade in over
            // the second, the ground colour turns
            // solid exactly at the foot and
            // continues as the whole-window ground
            // of the same colour -- one colour,
            // one plate, no seam to expose, and
            // no frosted band over the title.
            // The foot rides the cover's own
            // transform (pull growth, 0.78 drift),
            // expressed by moving the stops inside
            // the plate, never by moving a layer.
            // batchLS alpha dissolve (Jack
            // 2026-12-28 04:36 HST, 91vrvd/Coda
            // reference form), batchLT one
            // plate: plate extends 0.4 hero
            // below the foot so the wash can
            // cross-dissolve with the cover
            // and fall to clear into the
            // whole-window ground. GitHub
            // alternatives (Glur/BlurUIKit
            // progressive blur) need a new
            // dependency; this form needs none.
            let plateHeight = frameHeight + heroHeight * 0.4
            // batchOG/OH: one fifth of the
            // band height (inner portrait band
            // 329 -> 66pt, inner landscape
            // band 380 -> 76pt), wide artist
            // pages only. Only the picture/
            // video content lifts, inside its
            // clipped hero frame (tops crop
            // above the window top, no exposed
            // band); masks and wash stay in
            // plate coordinates (see the flag
            // comment above).
            let coverLift = artistWideCoverLift
                && width >= 600 ? heroHeight * 0.2 : 0
            // batchOJ: the one unified drop for
            // the whole plate (see
            // frameworkDrop); picture content
            // below lifts by lift + drop so its
            // net position is unchanged.
            let frameworkDrop = frameworkDrop(width: width)
            // batchOR (Jack 2027-01-01 03:12 HST:
            // 对了，但是做高了可以低一点点到
            // 播放按钮位置): #754 one-plate form
            // right, transition a little high.
            // Whole group drops half the play
            // row (26pt): cover dissolve, frost
            // rise/peak/hold/fall and solid
            // start together, title/play fixed.
            let transitionDrop: CGFloat = coverLift > 0 ? 26 : 0
            // batchQA: footGradientColor deleted
            // with the drawn foot gradient below.
            // batchPG (above): Apple's video
            // fills to the play button (~45%
            // of portrait height, foot
            // gradient darkening into the
            // near-black ground, name at the
            // video foot); ours ended at
            // hero + drop + transition
            // (portrait 388) with title/
            // subtitle/metadata/play riding
            // bare sampled ground below.
            // Wide artist video frame now
            // runs to the play row's foot
            // (frostStops' fall end + 10:
            // portrait 540, landscape 594),
            // top-pinned aspect-fill kept
            // (batchPF: no top cut; the
            // taller box crops sides more,
            // disclosed), dissolve and dark
            // foot gradient below run to
            // that same foot -- one group.
            // Subtitle/metadata rows kept
            // (Apple has none; Jack did not
            // ask to delete), riding the
            // darkened foot with the title.
            // Static still, outer, album/
            // playlist, iPad, default keep
            // the hero frame.
            // batchPH: PG's taller box (to the
            // play foot, 541) re-zoomed the
            // wide video by height -- head
            // cut at the window top on
            // 王力宏. Back to PF's whole-scene
            // box (hero + drop + transition,
            // portrait 388, no lift, top
            // pinned): head complete, sides
            // uncropped beyond the wide cut.
            // batchPZ (Jack 2027-01-01 22:45 HST:
            // 玻璃后的背景全是死图案): the live
            // video itself now runs the whole
            // glass zone to the frost plate foot
            // (drop + 1.75 hero: portrait 607,
            // landscape 703), official Glass.clear
            // over moving video the whole way --
            // no static wash under it (removed
            // dynamic-side in artistFootFrostMask).
            // Top-pinned aspect-fill: head never
            // cut; taller box crops sides more
            // (disclosed, device verdict).
            // Other forms keep hero frame.
            // batchQC (Jack 2027-01-02 00:00 HST:
            // 顶部/画质太差): PZ tall box zoomed
            // video, quality fell. Back to hero
            // box original size/quality.
            let motionFrameHeight: CGFloat =
                heroHeight + frameworkDrop
                    + transitionDrop
            // batchOO (Jack 2027-01-01 01:17 HST
            // #751: 实体底色做太高了): the frost
            // form was right but the solid ground
            // rose too high -- below the cover
            // foot there was no picture left, so
            // the frost mask lay over bare solid
            // ground and read as solid brown from
            // the foot up through title/play.
            // Wide artist pages now carry a
            // blurred same-orientation
            // continuation of the picture's own
            // foot rows 0.75 hero below the
            // foot (below; the source rows run
            // out at the foot at this scale, so
            // the foot rows stretch under the
            // frost -- no mirror), and the
            // frost holds full through the play
            // row, falling only below it -- the
            // solid ground takes over under the
            // play row, not at the cover foot.
            ZStack(alignment: .top) {
                // The extended container must never be
                // empty on its first layout (batchJD,
                // Jack 2026-12-27 00:21 HST #639:
                // static cover mirror only appeared
                // while pulling down, rail solid grey
                // at rest; the dynamic page mirrored
                // because its video layer inserts and
                // re-renders). The painted still
                // arrives asynchronously, so a
                // static-only page first laid this
                // container out empty and the system
                // extension registered an empty view;
                // the still inserting later did not
                // refresh the mirrored copies until a
                // pull changed scrollY and re-rendered
                // the backdrop. Apple's form applies
                // backgroundExtensionEffect to a
                // single background view that is
                // present in the safe area
                // (backgroundExtensionEffect():
                // copies placed around the view on
                // any edge with available safe area),
                // so the sampled ground fills the box
                // from frame one and the identity
                // below re-registers the extension
                // once the paint lands.
                // Container fill: the sampled ground,
                // static and dynamic alike (batchKC
                // above; JY's clear static fill left
                // the white page showing at the foot).
                // batchOK: plate-internal drop --
                // ground/wash/solid offset down by
                // frameworkDrop inside a plate
                // whose top stays at the window
                // top, picture frame extended up
                // to the top (below). batchOJ
                // offset the WHOLE plate down:
                // picture compensation only
                // shifted sampling inside the
                // clipped hero frame, so the
                // strip above the dropped plate
                // showed only the whole-window
                // sampled ground -- the solid
                // brown band on device.
                // batchPL (Jack 2027-01-01 19:18
                // HST: 动态的全露了，静态的没有
                // 问题 -- hard line under the
                // play row, light above, dark
                // below, Xu/Jay dynamic
                // portrait): batchPH switched
                // the whole-window ground and
                // the scroll-up solid to
                // footColor on dynamic pages
                // but this plate fill stayed
                // paint.color. Its hard bottom
                // edge (drop + plateHeight:
                // portrait 33 + 461 = 494, the
                // line in both screenshots)
                // is where the two colours met.
                // Static pages never showed it:
                // ground and plate were both
                // paint.color. Dynamic wide
                // artist plate fill now takes
                // footColor too -- whole
                // window, plate, solid
                // reconnect and video foot
                // gradient one colour, frost
                // falls clear into it in one
                // gradient, no edge at any
                // scroll position. Static and
                // every other form unchanged.
                plateFill(width: width,
                          plateHeight: plateHeight,
                          frameworkDrop: frameworkDrop,
                          coverLift: coverLift)
                if let paint {
                    // Mirrored blurred wash, one plate
                    // (batchLT, Jack 2026-12-28
                    // 05:33 HST: 蒙板底板为什么分两
                    // 截; others' form 05:29 HST:
                    // cover dissolves down into the
                    // whole-page ground, title inside
                    // the dissolve, no hard edge).
                    // batchLS put this layer wholly
                    // below the foot with an opaque
                    // top edge: cover dissolved to
                    // solid ground, then the blurred
                    // block started at full strength
                    // -- two pieces hard-joined at
                    // the foot, across the title.
                    // Now the wash lives in the same
                    // plate frame as the cover and
                    // overlaps its dissolve zone:
                    // alpha rises smoothstep over
                    // exactly the cover's 0.72 -> 1
                    // fade (cross-dissolve, neither
                    // layer ever ends where the
                    // other begins), peaks muted at
                    // the foot, then falls smoothstep
                    // to clear at the plate foot
                    // (1.4 hero), so title and play
                    // row ride inside one continuous
                    // dissolve into the ground. The
                    // flipped still is stretched over
                    // the wash zone only, blurred
                    // hard and washed toward the
                    // sampled ground colour, so it
                    // reads as the ground's own
                    // colour variation, never as a
                    // second picture; static and
                    // dynamic alike (the dynamic
                    // layer cross-dissolves into the
                    // same wash over the same zone),
                    // same drift and pull scale as
                    // the cover, one transform.
                    // batchOL (Jack 2026-12-31
                    // 23:06 HST, scheme 1): wide
                    // artist pages stretch the
                    // reflection horizontally so
                    // its centre content extends
                    // to both edges. The wash was
                    // already full width with a
                    // vertical-only mask; the
                    // source's pale sides flipped
                    // into the pale ground and
                    // vanished, leaving only the
                    // middle ~60% visible. A 1.75
                    // horizontal stretch puts the
                    // centre ~57% across the
                    // whole width -- edge
                    // extension with no seam or
                    // repeated texture, same one
                    // blurred layer, mask/ground/
                    // title untouched. Album/
                    // playlist share this wash
                    // but stay gated out (Jack:
                    // only the inner artist page;
                    // outer screen coverLift is
                    // 0 and keeps 1.05).
                    // batchOM's exact foot mirror was
                    // withdrawn by batchON (below);
                    // every other form keeps the
                    // wash below unchanged.
                    if coverLift > 0 {
                        // batchON (Jack 2027-01-01
                        // 00:33 HST: 苹果音乐应该
                        // 是没有镜像倒影，只是用了
                        // 右侧导航栏那种蒙板在封面
                        // 脚): no mirrored reflection
                        // layer under the cover at
                        // all -- batchOM's exact foot
                        // mirror (and its second
                        // video decode) is withdrawn.
                        // The frost mask rides ABOVE
                        // the cover layers below,
                        // like the glass over the
                        // mirrored copy under the
                        // right rail; this slot stays
                        // clear so the cover dissolves
                        // into the sampled ground
                        // beneath the frost.
                        // batchOQ (Jack 2027-01-01
                        // 02:39 HST video: 实色底色
                        // 有点怪，蒙板也怪怪的，
                        // 完全就是各自各的，都不是
                        // 一个整体): batchOO's foot-row
                        // stretch continuation is
                        // withdrawn. Stretching the
                        // still's foot rows 7x kept
                        // their horizontal layout --
                        // dark jacket centre, pale
                        // sides -- so under the frost
                        // it read as a dark trapezoid
                        // block flanked by pale
                        // ground, and on scroll-up
                        // the block lagged over the
                        // songs as its own piece.
                        // One plate now: cover
                        // dissolves (0.72 -> foot)
                        // into the uniform sampled
                        // ground, the frost mask
                        // above it is full width and
                        // vertical-gradient only, and
                        // it falls clear at the play
                        // button centre into that
                        // same ground colour. No
                        // picture layer below the
                        // foot, so no horizontal
                        // light/dark blocks, static
                        // and dynamic alike; this
                        // slot stays clear.
                    } else {
                    Image(decorative: paint.image, scale: 1)
                        .resizable().scaledToFill()
                        .frame(width: width,
                               height: heroHeight * 0.68
                                   + pull * 0.28)
                        .clipped()
                        .scaleEffect(x: 1.05, y: -1.05)
                        .blur(radius: 28)
                        .saturation(0.7)
                        .overlay(paint.color.opacity(0.45))
                        // Bottom-aligned in the plate
                        // frame: wash top lands at
                        // 1.4 - 0.68 = 0.72 hero, the
                        // dissolve start, and the mask
                        // gradient shares the plate
                        // frame exactly.
                        .frame(width: width,
                               height: plateHeight,
                               alignment: .bottom)
                        .mask {
                            LinearGradient(
                                stops: Self.washStops(
                                    heroHeight: heroHeight,
                                    pull: pull),
                                startPoint: .top, endPoint: .bottom)
                        }
                        // batchLU: no pullScale here --
                        // plateHeight already extends by
                        // pull, scaling again double-counted
                        // it and left the wash behind while
                        // the title slid down (Jack
                        // 2026-12-28 06:17 HST: 下拉时整块
                        // 没有向下滑). batchMO (Jack
                        // 2026-12-29 13:27 HST: 把#667
                        // 动态封面那种上滑时标题也跟着
                        // 上滑的效果做过来): drift back
                        // to #667's 0.78 (batchLB
                        // AlohaPluginBrowse.swift:10254,
                        // 10280), whole plate alike --
                        // wash, still, motion, solid
                        // reconnect -- so the plate's
                        // internal dissolve stays
                        // registered while the title,
                        // riding the scroll content at
                        // 1.0, climbs over the slower
                        // cover on scroll-up, #667's
                        // form. batchLU's 1.0 drift
                        // pinned title to plate and
                        // killed that relative motion.
                        // batchOH: wash NOT lifted --
                        // its rise/peak/fall stay
                        // registered to the plate
                        // dissolve and the title.
                        // batchOK: + frameworkDrop,
                        // plate-internal drop.
                        .offset(y: frameworkDrop
                                - max(0, scrollY) * 0.78)
                        .allowsHitTesting(false)
                    }
                    artwork(paint, width: width,
                            heroHeight: heroHeight,
                            coverBlur: coverBlur,
                            fillWidth: width >= 600,
                            contentLift: coverLift,
                            topExtension: frameworkDrop,
                            dissolveDrop: transitionDrop)
                        // Still hides once the dynamic
                        // cover is ready (batchIY,
                        // Yingxia DiscoverArtwork
                        // .swift:322), fading with the
                        // dynamic layer's own 0.35
                        // ease; its scroll fade inside
                        // artwork() is untouched and
                        // still governs pages with no
                        // dynamic cover.
                        // batchMN (Jack 2026-12-29
                        // 05:07 HST: 回退到#679，静态
                        // 封面也要统一使用动态封面的
                        // 框架蒙板): same chain order
                        // as the motion layer below --
                        // inner mask, overscan, blur,
                        // outer mask (inside
                        // artwork()), then pullScale,
                        // then offset last, so the
                        // whole composite (foot, both
                        // masks, blur) moves as one
                        // block with the wash. Offset
                        // previously sat between the
                        // two masks inside artwork():
                        // picture and inner mask
                        // scrolled up while the outer
                        // dissolve stayed in the plate
                        // frame, and opaque blur
                        // smeared the foot into a
                        // hard edge across the title
                        // on scroll-up.
                        .scaleEffect(pullScale, anchor: .top)
                        // batchOH: plate offset only;
                        // the picture lift is inside
                        // artwork(), under its masks.
                        .offset(y: -max(0, scrollY) * 0.78)
                        .opacity(motionReady ? 0 : 1)
                        .animation(.easeInOut(duration: 0.35),
                                   value: motionReady)
                }
                // Mounted for the page's whole life
                // (batchMP, Jack 2026-12-29 14:51 HST:
                // 搜索页点击歌手封面进去歌手页下滑屏幕
                // 再滑回顶部动态封面会消失). The old
                // gate unmounted the layer past 1.3
                // hero heights (batchKJ): dismantling
                // stops the player and drops its items
                // (AlohaMotionCoverView.dismantleUIView),
                // remounting on the way back resets the
                // artwork's ready state to opacity 0,
                // while motionReady above stays true
                // and keeps the still hidden -- so the
                // returning cover was neither still nor
                // video, just ground. Keep the layer
                // mounted and only pause playback past
                // the same 1.3 threshold (the solid
                // reconnect already covers it there):
                // frame and ready state survive the
                // scroll away, playback resumes on
                // return, no decode runs off-screen.
                if let motionQuery {
                  // Blur edge seam (batchKK, Jack
                  // 2026-12-27 10:06 HST #654: 右边
                  // 会露缝，封面和实色的衔接分两层):
                  // blur(radius:) alone permits
                  // transparency in the output (Apple
                  // blur(radius:opaque:) docs), so
                  // the blurred cover thinned at its
                  // right edge and the sampled ground
                  // showed as a seam where the rail
                  // mirror begins -- removing the
                  // plain fade exposed it, the fade
                  // used to melt that edge; and the
                  // foot fade left sharp over the
                  // blurred video read as a second
                  // layer at the join. Video and foot
                  // fade now composite as one layer,
                  // overscan by the blur radius on
                  // each side (overflow cropped by
                  // the container/mirror form), and
                  // blur opaque together: no edge
                  // thins, no ground seam, foot joins
                  // in the same blur. The mirror
                  // copies this same composite.
                  ZStack(alignment: .top) {
                    // batchOH: fixed hero frame
                    // clips the lifted content.
                    ZStack(alignment: .top) {
                    AlohaDetailMotionArtwork(
                        query: motionQuery, coverURL: nil,
                        pageWidth: width,
                        // batchOI: taller by the
                        // lift, offset up below, so
                        // the video fills to the
                        // hero foot like the still
                        // (batchOH lifted a hero-
                        // tall video and left the
                        // dissolve zone empty).
                        // batchPF (Jack 2027-01-01
                        // 18:17 HST: 动态视频为什么
                        // 会缩了那么多进顶部被切
                        // 了): the video box was
                        // hero + lift + drop +
                        // transition tall and then
                        // offset up by the lift
                        // inside the hero + drop +
                        // transition clip frame --
                        // the still's sampling-
                        // window lift. The player
                        // layer is top-pinned
                        // aspect-fill (AlohaMotion
                        // Cover layoutSubviews y: 0),
                        // so the taller box scaled
                        // the wide video up by
                        // height and the lift then
                        // cut its top lift-points
                        // off at the window top
                        // (portrait 66pt, 14.5% of
                        // the box), the scene
                        // shrunk into the top band
                        // above the title. Video
                        // box now equals the clip
                        // frame and is not lifted:
                        // portrait 699x388 against
                        // the 16:9 wide cut's
                        // 699x393 -- whole scene,
                        // no top cut; landscape
                        // 908x444, foot dissolves
                        // as before. Still keeps
                        // its lift (static form
                        // 基本可以); title/play
                        // landings unchanged.
                        yingxiaBackgroundHeight:
                            motionFrameHeight,
                        // batchOK: frame below is
                        // hero + drop tall at the
                        // window top; content lifts
                        // by coverLift only.
                        fillBox: width >= 600,
                        wideVariant: width >= 600,
                        onReady: {
                            // batchMZ: level-triggered
                            // onReady; same-value @State
                            // assignment looped page
                            // updates forever (see
                            // AlohaMotionCover).
                            if !motionReady { motionReady = true }
                        },
                        onAspect: { aspect in
                            if motionAspect == nil
                                || abs((motionAspect ?? 0) - aspect) > 0.01 {
                                motionAspect = aspect
                            }
                        },
                        playbackEnabled: scrollY < heroHeight * 1.3,
                        // batchOH: content lifts
                        // inside the frame below;
                        // its internal 0.86 foot
                        // fade shifts down by the
                        // same fraction so it stays
                        // registered to the plate
                        // dissolve, not the face.
                        // batchOI: no shift -- the
                        // taller box's own 0.86
                        // fade lands at 0.83 hero
                        // in plate coordinates,
                        // inside the outer 0.72
                        // dissolve, same form as
                        // the still's inner mask.
                        footFadeShift: 0) {
                        Color.clear.frame(height: 0)
                    }
                    // batchOH: lift the video
                    // content only, clipped by
                    // this fixed hero frame; the
                    // outer 0.72 dissolve mask
                    // below stays plate-registered.
                    // batchPF: no lift offset
                    // (above); coverLift is 0
                    // on every other form, so
                    // only the wide artist
                    // video changes.
                    .offset(y: 0)
                    }
                    .frame(width: width,
                           height: motionFrameHeight)
                    .clipped()
                    // batchQA (Jack 2027-01-01 22:46 HST:
                    // 根本就没透出来真实的封面图):
                    // batchPG/PX's drawn foot gradient
                    // (ground colour at 0.20 -> 0.50
                    // over the video, under the glass)
                    // is deleted dynamic-side. It
                    // painted the real cover pattern
                    // out before the official clear
                    // glass ever saw it; the glass
                    // itself is the only dimming now.
                    // Foot fade drawn over the video
                    // in the sampled colour, below
                    // (batchKD, Jack 2026-12-27
                    // 08:10 HST dynamic-cover
                    // screenshot: art hard-cut at
                    // the hero box bottom, solid
                    // block below, no fade). The
                    // dynamic layer's own gradient
                    // mask (AlohaMotionCover.swift
                    // artwork mask, 0.72 -> clear)
                    // does not fade the video layer
                    // on device, so the foot ended
                    // opaque at the box bottom.
                    // Yingxia's form draws the fade
                    // over in the paint colour, not
                    // masked (DiscoverArtwork.swift
                    // :324-339: clear at 0.72, moved
                    // down to 0.86 in batchKE (Jack
                    // 2026-12-27 08:12 HST: 实色底色
                    // 向下移), to
                    // paint.color at the box foot);
                    // the ground layer continues
                    // that same colour below the
                    // box, so no hard edge and no
                    // solid block. The still needs
                    // no overlay: its foot fade is
                    // baked into the paint in this
                    // same colour (batchKC), one
                    // framework, one foot form.
                    // Same top-anchor pull scale as the
                    // still, so motion and painted cover
                    // stay registered while the search
                    // capsule reveals over them. Uniform
                    // scale (batchJR): JN's vertical-only
                    // stretch elongated people (Jack
                    // 2026-12-27 04:25 HST #647:
                    // 人物都比拉长了); the dynamic
                    // layer's original form, denominator
                    // heroHeight, anchor top
                    // (DiscoverArtwork.swift:318).
                    .allowsHitTesting(false)
                    // The foot fade over the video
                    // (batchKD above), registered
                    // with the dynamic layer: same
                    // frame, pull scale, drift and
                    // scroll fade, shown only once
                    // the video is ready so the
                    // still's baked foot is never
                    // double-faded. Stops are
                    // Yingxia's portrait foot
                    // (DiscoverArtwork.swift:339)
                    // moved down 0.72 -> 0.86
                    // (batchKE above).
                    // batchLK: no drawn solid footFade
                    // and no container dissolve; the
                    // material-mask transition layer
                    // below joins video and still alike.
                  }
                  // batchLU: blur before mask, mask
                  // last. Blur after the dissolve mask
                  // (opaque) resurrected the masked
                  // foot as a solid blurred rectangle
                  // once scroll blur started -- the
                  // hard edge across the title on
                  // scroll-up. Pull scale outside the
                  // mask: scaling inside left the mask
                  // at hero height and cut the grown
                  // cover at the old foot while the
                  // title slid down. Drift 0.78,
                  // #667's value (batchMO above),
                  // same as wash and still.
                  .scaleEffect(1 + coverBlur * 2
                               / max(width, 1))
                  .blur(radius: coverBlur, opaque: true)
                  // batchQA: dynamic wide video
                  // carries NO caller dissolve.
                  // batchPZ dissolved it from the
                  // glass peak (drop + hero + 26)
                  // to clear at the plate foot,
                  // on top of the artwork's own
                  // 0.86 -> 1 foot fade
                  // (AlohaMotionCover mask): the
                  // real pattern was alpha-faded
                  // twice through the whole
                  // title/play glass zone, so
                  // nothing real showed through.
                  // The internal foot fade alone
                  // joins video to ground in the
                  // last 14%; above it the live
                  // cover stays fully opaque
                  // under the clear glass. Other
                  // forms keep batchOK's dissolve.
                  .mask {
                      if coverLift > 0 {
                          Rectangle()
                      } else {
                          LinearGradient(
                              stops: Self.dissolveStops(
                                  from: (frameworkDrop
                                         + heroHeight * 0.72
                                         + transitionDrop)
                                      / max(motionFrameHeight, 1),
                                  smoother: false,
                                  to: 1),
                              startPoint: .top, endPoint: .bottom)
                      }
                  }
                  .scaleEffect(pullScale, anchor: .top)
                  .offset(y: -max(0, scrollY) * 0.78)
                  // batchPV: no video opacity
                  // fade -- batchPR's fade under
                  // the solid overlay squared
                  // the cover's disappearance.
                  // The solid layer alone
                  // reconnects over it on the
                  // same eased curve, extended
                  // above the window top, so
                  // dark top rows never expose.
                  .allowsHitTesting(false)
                }
                // batchLS/LT: material/foot-colour/
                // ground transition rectangles
                // deleted. The cover itself alpha-
                // dissolves (mask in artwork() and
                // on the motion layer above),
                // cross-dissolving with the wash
                // in the same plate, which falls
                // to clear into the ground: no
                // floating mask, no solid band,
                // no second piece.
                // batchON frost mask (see the
                // clear slot above): above still
                // and motion alike, below the
                // solid reconnect, so static and
                // dynamic covers frost identically
                // at the foot and title/play --
                // riding the scroll content above
                // this backdrop -- float on the
                // frost. Wide artist form only.
                if coverLift > 0, let paint {
                    artistFootFrostMask(
                        paint, width: width,
                        heroHeight: heroHeight,
                        frameworkDrop: frameworkDrop,
                        pullScale: pullScale,
                        transitionDrop: transitionDrop,
                        dynamicCover: motionQuery != nil) // batchQJ transition from entry, no flash
                        .animation(.easeInOut(duration: 0.35),
                                   value: motionReady)
                }
                // Solid reconnect (batchKP), inside
                // the same plate frame: sampled
                // colour gradually over the blurred
                // cover from the last third, static
                // and dynamic alike.
                // batchPD (Jack 2027-01-01 17:36
                // HST #763: 静态封面的横屏基本可
                // 以了，竖屏的会露这个黑横的是
                // 什么): this layer was plateHeight
                // tall (hero + 0.4 hero), so its
                // hard bottom edge sat ABOVE the
                // frost wash's fall end (play
                // button, batchPB). Scrolled up
                // portrait (scroll ~315, drift
                // 246): solid bottom at drop +
                // plateHeight - drift = 248,
                // wash still falling to 284 --
                // above the edge the 0.87-opacity
                // solid covered the dark wash,
                // below it the wash tail showed
                // bare over the pale ground: the
                // dark band across above 热门单曲.
                // Landscape's gap was only 14pt
                // (570 vs 584), portrait's 36pt,
                // hence portrait only. Wide
                // artist pages now run the solid
                // to the frost plate foot (1.75
                // hero, same frame as the frost
                // mask), past the wash's clear
                // point; its colour is the whole-
                // window ground's own, so the
                // edge lands where nothing is
                // left to expose -- no band at
                // any scroll position, blur to
                // play button one gradient kept.
                // Other forms keep plateHeight.
                // batchPG/PR form kept in
                // solidReconnect (batchPU split):
                // same dynamic ground colour as
                // the whole-window ground, dynamic
                // solid extends 800pt above the
                // window top, bottom edge fixed.
                solidReconnect(width: width,
                               heroHeight: heroHeight,
                               plateHeight: plateHeight,
                               frameworkDrop: frameworkDrop,
                               coverLift: coverLift,
                               solidProgress: solidProgress)
            }
            // batchOK: plate top stays at the
            // window top (height grows by the
            // drop); ground/wash/solid carry
            // the drop internally and the
            // picture frames extend to the
            // top, so no solid strip remains
            // and the background extension
            // mirrors picture, not ground,
            // under the rail at the top.
            .frame(width: width,
                   height: plateHeight + frameworkDrop
                       + (coverLift > 0
                          ? heroHeight * 0.35 : 0),
                   alignment: .top)
            .alohaBackgroundExtension(
                isEnabled: width >= safeWidth - 0.5)
            // Re-register the extension when the
            // painted still lands (batchJD above):
            // identity flips once, empty -> painted,
            // before any dynamic cover is ready, so
            // the mirror is live at rest, not only
            // after a pull re-renders the backdrop.
            .id(paint != nil)
            .frame(maxWidth: .infinity,
                   alignment: width >= safeWidth - 0.5
                       ? .topLeading : .top)
        }
        .ignoresSafeArea(edges: .top)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The painted still, complete inside the safe
    /// box (batchIB): aspect-fit whole, top flush,
    /// centred in the container -- square art fills
    /// the safe width edge to edge, landscape fits by
    /// width, very tall fits by box height; no crop
    /// at the top or either side at rest (HZ's 1.2
    /// portrait fill and the landscape 0.6-height
    /// floor both cropped and are gone). The frame
    /// takes the picture's own aspect, so scaledToFill
    /// here is whole-picture, never a crop. Pull
    /// stretches from the top anchor (top stays
    /// flush), scroll-up drifts 0.78 and fades past
    /// 0.45, both HZ values; the overlay melts the
    /// picture foot into the sampled colour and holds
    /// it solid to the box bottom (bottom frosted
    /// transition with the painter's baked blur).
    /// batchLK: smoothstep alpha stops for the
    /// transition masks above -- clear before
    /// `from`, full at `to`, zero slope at both
    /// ends so no fold line shows where the
    /// frost or the solid reconnect begins.
    /// batchLQ: plate-coordinate fraction for the
    /// transition stops above, moved out of the
    /// ViewBuilder body (Build #674: nested
    /// function declaration does not compile
    /// there). Same formula as batchLP.
    /// batchLS: alpha dissolve stops --
    /// opaque through `from`, smoothstep to
    /// clear at `to`, clear below.
    /// batchPC: quintic smootherstep, zero
    /// first/second derivative at both ends.
    private static func smootherstep(
        _ t: CGFloat) -> CGFloat {
        t * t * t * (t * (t * 6 - 15) + 10)
    }

    private static func dissolveStops(
        from: CGFloat,
        smoother: Bool = false,
        to: CGFloat) -> [Gradient.Stop] {
        var stops: [Gradient.Stop] = [
            .init(color: .black, location: 0)]
        if from > 0 {
            stops.append(.init(color: .black, location: from))
        }
        let steps = smoother ? 24 : 8
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps)
            stops.append(.init(
                color: .black.opacity(
                    1 - (smoother
                         ? smootherstep(t)
                         : 3 * t * t - 2 * t * t * t)),
                location: from + (to - from) * t))
        }
        if to < 1 {
            stops.append(.init(color: .black.opacity(0),
                               location: 1))
        }
        return stops
    }

    /// batchLT: wash alpha in plate coordinates
    /// (plate = 1.4 hero). Clear through the
    /// cover's clear zone, smoothstep rise over
    /// the cover's own 0.72 -> 1 dissolve to a
    /// muted peak at the foot, smoothstep fall
    /// to clear at the plate foot. Zero slope
    /// at rise start, peak and fall end, so no
    /// fold line at any join -- one plate.
    private static func washStops(
        heroHeight: CGFloat, pull: CGFloat) -> [Gradient.Stop] {
        // batchLU: stops in plate points, not fixed
        // fractions. Plate = hero + pull + 0.4 hero;
        // the cover dissolve start and foot scale
        // with pull (0.72 / 1.0 of hero + pull), so
        // fixed 0.72/1.4 fractions lagged the foot
        // on pull and the wash separated from the
        // title. At pull 0 these are LT's values.
        let plate = heroHeight + pull + heroHeight * 0.4
        let riseStart = (heroHeight + pull) * 0.72 / plate
        let peak = (heroHeight + pull) / plate
        let peakAlpha = 0.85
        var stops: [Gradient.Stop] = [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0),
                  location: riseStart)]
        for step in 1...8 {
            let t = CGFloat(step) / 8
            stops.append(.init(
                color: .black.opacity(
                    peakAlpha * (3 * t * t - 2 * t * t * t)),
                location: riseStart + (peak - riseStart) * t))
        }
        for step in 1...8 {
            let t = CGFloat(step) / 8
            stops.append(.init(
                color: .black.opacity(
                    peakAlpha * (1 - (3 * t * t - 2 * t * t * t))),
                location: peak + (1 - peak) * t))
        }
        return stops
    }

    /// batchON frost-mask alpha in window
    /// points over the plate frame (drop +
    /// 1.4 hero tall): clear through the
    /// cover's clear zone, smoothstep rise
    /// over the cover's own dissolve
    /// (drop + 0.72 hero -> foot at drop +
    /// hero) to full frost at the foot,
    /// then smoothstep fall to clear at
    /// the plate foot (drop + 1.4 hero),
    /// where the sampled ground below
    /// takes over -- title and play row
    /// ride inside the frost, no hard
    /// top or bottom edge, full width.
    private static func frostStops(
        heroHeight: CGFloat,
        frameworkDrop: CGFloat,
        peakAlpha: CGFloat = 1,
        transitionDrop: CGFloat = 0,
        longTransition: Bool = false) -> [Gradient.Stop] {
        // batchOO: plate extends to drop +
        // 1.75 hero (picture extension below
        // the foot); frost full at the foot,
        // held full to drop + 1.55 hero --
        // below the play row (portrait play
        // bottom ~526, hold to 543; landscape
        // ~579, hold to 627) -- then falls
        // clear at drop + 1.75 hero (609 /
        // 703), where the solid ground,
        // picture dissolved by then, takes
        // over.
        let plate = frameworkDrop + heroHeight * 1.75 // batchOU: OT area extension reverted
        // batchOR: whole transition +26pt.
        // batchPC (Jack 2027-01-01 16:03 HST:
        // 红框的部分为什么会有一横模糊):
        // cover dissolve and frost rise both
        // started at drop + 0.72 hero +
        // transitionDrop, one straight onset
        // line across the shoulders. Frost
        // now rises from 0.48 hero on a
        // quintic smootherstep (zero first
        // and second derivative at both
        // ends, 24 stops so no piecewise
        // kink), cover dissolve from 0.62
        // (below) -- staggered, no shared
        // start, no horizontal line; peak
        // at the foot and PB's fall to the
        // play button unchanged.
        // batchPW (Jack 2027-01-01 22:00 HST:
        // 玻璃的透度过度直径太短): dynamic
        // glass transition distance was too
        // short -- rise 0.48 -> foot and fall
        // foot -> play, ~320pt total. Dynamic
        // pages now rise from 0.20 hero and
        // fall to the plate foot, ~1.5x the
        // distance on the same smootherstep,
        // one long gradient, no hard line;
        // peak alpha unchanged so it does not
        // get more solid, only longer. Static
        // (longTransition false) unchanged.
        let riseStart = (frameworkDrop
                         + heroHeight
                         * (longTransition ? 0.20 : 0.48)
                         + transitionDrop) / plate
        let peak = (frameworkDrop + heroHeight
                    + transitionDrop) / plate
        // batchOP (Jack 2027-01-01 01:48
        // HST: 实色底太低，应该在播放按钮
        // 位置中间，蒙板太厚不够透): hold
        // ends at the play button centre --
        // title placeholder (drop + 0.95
        // hero + 24) + title-to-play 104 +
        // half the 52pt play row = drop +
        // 0.95 hero + 154 (portrait 500,
        // landscape 553) -- where the solid
        // ground takes over; frost and
        // continuation fall clear 0.22 hero
        // below it, no hard edge.
        // batchOT (Jack 2027-01-01 03:15
        // HST: 蒙板相对多一点，现在蒙板
        // 少，实色多): hold extended
        // 0.16 hero past the play centre,
        // solid ground starts that much
        // lower (portrait 526 -> 579,
        // landscape 579 -> 640), frost
        // share up, solid share down.
        // batchOU (Jack 2027-01-01 05:56
        // HST: 蒙板加多是半透效果加多，
        // 不是蒙板加大): hold back at the
        // play centre (0.95 hero + 154),
        // area not enlarged; the fall is
        // one long smoothstep to the plate
        // foot so cover -> frost -> solid
        // reads as one gradient, no seam.
        // batchPB (Jack 2027-01-01 16:01
        // HST #761: 模糊延伸太下了，到播
        // 放按钮的位置就可以，而实色和模
        // 糊的过度像是两截一样完全不是一
        // 体): the hold plateau kept the
        // wash at full strength through
        // the play row and only then fell
        // to the plate foot (portrait
        // 530 -> 608, landscape 584 ->
        // 703), so a full-strength blurred
        // block sat over the title group
        // and its fall edge crossed above
        // 热门单曲 -- blur piece and solid
        // piece, two截. No plateau now:
        // one smoothstep fall from the
        // peak at the cover foot straight
        // to clear at the play-button
        // position (the old hold point,
        // portrait 530 / landscape 584,
        // the play row's foot), the same
        // gradient the cover dissolve rose
        // on -- cover -> blur -> solid is
        // a single curve, nothing extends
        // below the play button.
        let fallEnd = longTransition ? 1
            : (frameworkDrop
                    + heroHeight * 0.95 + 165
                    + transitionDrop) / plate
        var stops: [Gradient.Stop] = [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0),
                  location: riseStart)]
        for step in 1...24 {
            let t = CGFloat(step) / 24
            stops.append(.init(
                color: .black.opacity(
                    peakAlpha * Self.smootherstep(t)),
                location: riseStart + (peak - riseStart) * t))
        }
        for step in 1...24 {
            let t = CGFloat(step) / 24
            stops.append(.init(
                color: .black.opacity(
                    peakAlpha
                        * (1 - Self.smootherstep(t))),
                location: peak
                    + (fallEnd - peak) * t))
        }
        if fallEnd < 1 {
            stops.append(.init(
                color: .black.opacity(0),
                location: 1))
        }
        return stops
    }

    /// Apple Music form foot mask (batchON,
    /// Jack 2027-01-01 00:33 HST: 苹果音乐
    /// 应该是没有镜像倒影，只是用了右侧
    /// 导航栏那种蒙板在封面脚), wide
    /// artist pages only (coverLift > 0:
    /// Duo inner portrait/landscape; outer
    /// screen, album/playlist, default
    /// style and the iPad split never
    /// reach here).
    ///
    /// No mirrored picture at all: batchOM's
    /// exact foot mirror and its second
    /// video decode are gone, heat cost
    /// with them. What sits at the foot is
    /// the right rail's own form -- a
    /// frosted glass mask over the artwork
    /// (the rail: backgroundExtensionEffect
    /// mirrored blurred copy under system
    /// glass, AlohaMotionCover.swift:1910
    /// alohaBackgroundExtension; the glass
    /// material itself is GlassKit's
    /// frostedSurface, ultraThinMaterial,
    /// GlassKit.swift glassSurface fallback
    /// -- real glassEffect on a full-width
    /// rectangle would light its rim, the
    /// batchME seam, so the material form
    /// is used, gradient-masked so neither
    /// edge exists). The cover (still or
    /// dynamic, same layer above both)
    /// dissolves under the rising frost;
    /// a light sampled-colour tint ties
    /// the frost to the ground it falls
    /// into at the plate foot, continuous
    /// with the whole-window ground below.
    /// Same pull scale (top anchor) and
    /// 0.78 drift as the cover layers, so
    /// pull-down and scroll-up move the
    /// mask with the plate; title/play
    /// placeholder untouched.
    @ViewBuilder
    private func artistFootFrostMask(
        _ paint: AlohaYingxiaPaint,
        width: CGFloat, heroHeight: CGFloat,
        frameworkDrop: CGFloat,
        pullScale: CGFloat,
        transitionDrop: CGFloat = 0,
        dynamicCover: Bool = false) -> some View {
        let plateFrameHeight = frameworkDrop
            + heroHeight * 1.75 // batchOU
        ZStack(alignment: .top) {
            // batchOU: semi-transparent wash
            // under the frost -- the still
            // picture blurred hard (64) so
            // horizontal layout (dark centre,
            // pale sides) washes out whole-
            // width; without picture under
            // it the frost over bare solid
            // ground was invisible and title/
            // play read as solid. Same long
            // gradient mask, peak 0.5.
            // batchOZ (Jack 2027-01-01 14:30
            // HST: 红框区域不能像名字上面
            // 那样的模糊效果吗): the wash
            // was double-masked -- its own
            // 0.5 peak under the whole-stack
            // 0.45 frost mask = 0.225
            // effective, blur 64 washed the
            // shoulder shape out, so the
            // title-to-play band read flat
            // grey while the dissolve above
            // the name kept its blurred
            // picture. Each layer carries
            // its own mask since.
            // batchPB (Jack 2027-01-01 16:01
            // HST #761, above): OZ overshot
            // the whole group -- wash peak
            // 0.85 at blur 32 kept the dark
            // jacket centre and pale sides
            // as horizontal layout, so the
            // band read as a dark ellipse
            // block pasted over the pale
            // solid, rounded content edges
            // both sides, two截. Whole group
            // tuned together: wash peak
            // 0.85 -> 0.5 (still over twice
            // OU's 0.225 effective, the blur
            // above the name stays visible
            // through the title group), blur
            // 32 -> 56 and saturation 0.8 so
            // the horizontal layout washes
            // out whole-width with no ellipse
            // boundary, frost material peak
            // 0.35 -> 0.3 with the sampled-
            // colour tint 0.04 -> 0.10 tying
            // the blur's colour to the solid
            // it falls into. With frostStops'
            // plateau removed the fall runs
            // peak -> play button in one
            // gradient; title/play/white
            // circle landings untouched.
            // batchPE (Jack 2027-01-01 17:38
            // HST: 动态的是一团黑模糊, Jay
            // Chou dynamic portrait): this
            // wash is the STATIC still even
            // when the dynamic cover plays
            // above it. Static landscape is
            // 基本可以 (Jack same message)
            // and stays byte-for-byte the
            // PB form; on dynamic pages the
            // still's dark centre (the
            // artist against a pale ground)
            // does not match the video's
            // brown scene or the sampled
            // brown ground, so at peak 0.5
            // / blur 56 it survived as a
            // dark ellipse blob across the
            // title, pale-brown both sides.
            // Dynamic pages only, whole
            // group together: wash peak
            // 0.5 -> 0.16, blur 56 -> 96,
            // saturation 0.8 -> 0.55 and a
            // 1.8 horizontal stretch so the
            // centre content extends to
            // both edges (batchOL's edge
            // extension) -- horizontal
            // layout washed out whole-
            // width, no blob, no ellipse
            // boundary; sampled-colour
            // tint 0.10 -> 0.22 ties what
            // remains to the ground, frost
            // material and frostStops'
            // one gradient to the play
            // button unchanged, title
            // readable on the uniform
            // ground. No second video
            // decode. The flip to dynamic
            // values rides motionReady's
            // 0.35 crossfade above.
            // batchPZ: dynamic pages carry NO
            // static wash -- it was the dead
            // pattern behind the glass. The
            // live video (extended to this
            // plate foot) is the pattern.
            // Static pages keep the wash.
            if !dynamicCover {
            Image(decorative: paint.image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: width,
                       height: plateFrameHeight)
                .clipped()
                .scaleEffect(x: dynamicCover ? 1.8 : 1,
                             y: 1)
                // batchPX: dynamic wash is the
                // pattern under the glass below
                // the video foot (the video
                // itself dissolves out at the
                // foot, so below it the glass
                // sat over flat plateFill
                // ground -- nothing to refract,
                // fake glass). Blur 96 at peak
                // 0.08 (batchPE/PR) erased the
                // pattern entirely. Blur 36 /
                // saturation 0.85 / peak 0.5
                // (below) keep the picture's
                // shapes readable through the
                // clear glass; the 1.8 stretch
                // and long gradient keep the
                // dark-centre blob (batchPE)
                // from reforming. Static
                // 56 / 0.8 / 0.42 unchanged.
                .blur(radius: dynamicCover ? 36 : 56)
                .saturation(dynamicCover ? 0.85 : 0.8)
                .mask {
                    LinearGradient(
                        stops: Self.frostStops(
                            heroHeight: heroHeight,
                            frameworkDrop: frameworkDrop,
                            // batchPF (Jack
                            // 2027-01-01 18:17
                            // HST: 模糊可以再透
                            // 一点点): whole
                            // group a little
                            // more transparent,
                            // form unchanged --
                            // wash peak static
                            // 0.5 -> 0.42, dynamic
                            // 0.16 -> 0.13, frost
                            // material 0.3 ->
                            // 0.25 below.
                            // batchPR: dynamic wash
                            // 0.13 -> 0.08, glass
                            // group more transparent
                            // (Apple透感), static
                            // 0.42 unchanged.
                            // batchPX: dynamic wash
                            // peak 0.08 -> 0.5, it
                            // is the pattern the
                            // clear glass refracts
                            // below the video foot
                            // (above); static 0.42
                            // unchanged.
                            peakAlpha: dynamicCover
                                ? 0.5 : 0.42,
                            transitionDrop: transitionDrop,
                            longTransition: dynamicCover),
                        startPoint: .top,
                        endPoint: .bottom)
                }
                .transition(.opacity)
            }
            // batchQA (Jack 2027-01-01 22:46 HST:
            // 根本就没透出来真实的封面图): the
            // dynamic glass carried frostStops'
            // gradient alpha mask even at peak
            // 1.0 (batchPX). An alpha-masked
            // glassEffect is composited as a
            // faint wash -- the backdrop pattern
            // does not refract through it, which
            // is why no real cover showed. Apple
            // clear glass runs unmasked at full
            // strength over media; its rims sit
            // outside the plate clip (footGlass
            // below), so no edge needs
            // feathering. Dynamic glass is
            // therefore unmasked; the static
            // ultraThinMaterial form Jack
            // confirmed 没有问题 keeps its mask.
            if dynamicCover {
                // batchQF (Jack 2027-01-02 00:15
                // HST: 你能做出那个效果就可以;
                // measured Apple recording: no
                // glass shape/rim/refraction in
                // the foot transition -- ground-
                // colour gradient mix 20% -> 45%
                // of screen height, title 33%,
                // play 42%, ground (30,40,51)
                // unchanged across warm/cold
                // scenes, top sharp, small
                // progressive blur): foot
                // glassEffect withdrawn. Official
                // material + LinearGradient mask
                // (progressive blur) under a
                // ground-colour gradient on one
                // smootherstep curve. Portrait
                // inner: start drop + 0.48 hero
                // + transition = 217 (22% of
                // 993), end motion foot + 0.18
                // hero = 447 (45%); alpha 0 at
                // start, ~0.27 / 0.67 / 0.95 at
                // the measured 28/34/40% points
                // (smootherstep^0.8 fit to the
                // inferred 0.35 / 0.65 / 0.9),
                // 1 at end.
                // Top zero both layers: face and
                // top stay sharp original video.
                // Framework/face drop shifts the
                // whole transition as one group.
                // batchQG (Jack 2027-01-02 00:52
                // HST: 正确了，但苹果音乐的过
                // 度和透视感仍然比我们的好;
                // measured both screenshots,
                // same artist/scene, median row
                // colour by screen height --
                // Apple 25% (117,110,101),
                // 30% (96,98,93), 38% (57,67,69),
                // 42% (46,59,65), 45% ground;
                // ours 25% (186,163,145),
                // 30% (179,157,142),
                // 38% (85,73,65), 42% (75,63,55),
                // solid only at 48%): QF's
                // quintic smootherstep^0.8 is
                // near zero for the first third,
                // so the video stayed bright and
                // fully patterned until the
                // title, then fell in one steep
                // step. Apple alpha is already
                // ~0.45 at 25% and ~0.6 at 30%.
                // Start earlier (0.48 -> 0.36
                // hero, portrait 217 -> 177pt =
                // 18% of screen) and use the
                // sqrt-of-cubic curve in
                // transitionStops, fitted to
                // those points. End unchanged.
                // batchQH (Jack 2027-01-02 00:53
                // HST: 苹果音乐那个模糊效果应该
                // 是和iPhone Duo导航栏那个模糊
                // 效果一样): the Duo rail blur is
                // backgroundExtensionEffect --
                // Apple: the view is duplicated
                // into mirrored copies on any
                // edge with available safe area,
                // blur applied on top
                // (developer.apple.com/
                // documentation/swiftui/view/
                // backgroundextensioneffect()).
                // That API only mirrors into
                // safe-area edges; the cover
                // foot sits inside scroll
                // content, no safe area there,
                // so it cannot be invoked for
                // the foot directly (the plate
                // already carries it for the
                // rail, alohaBackgroundExtension
                // above). Same form at the
                // foot: a mirrored, blurred copy
                // of the cover under the same
                // measured transition gradient
                // and deep-grey ground (batchQG
                // data kept), replacing the
                // ultraThinMaterial rectangle,
                // which brightened and flattened
                // the pattern instead of letting
                // it show through.
                dynamicFootTransition(
                    paint, width: width,
                    heroHeight: heroHeight,
                    plateFrameHeight: plateFrameHeight,
                    start: frameworkDrop
                        + heroHeight * 0.36
                        + transitionDrop,
                    end: frameworkDrop + heroHeight
                        + transitionDrop
                        + heroHeight * 0.18)
            } else {
                footGlass(paint, width: width,
                          plateFrameHeight: plateFrameHeight)
                    .mask {
                        LinearGradient(
                            stops: Self.frostStops(
                                heroHeight: heroHeight,
                                frameworkDrop: frameworkDrop,
                                peakAlpha: 0.25,
                                transitionDrop: transitionDrop,
                                longTransition: false),
                            startPoint: .top,
                            endPoint: .bottom)
                    }
            }
        }
        .frame(width: width,
               height: plateFrameHeight,
               alignment: .top)
        .clipped()
        .scaleEffect(pullScale, anchor: .top)
        .offset(y: -max(0, scrollY) * 0.78)
        .allowsHitTesting(false)
    }

    /// batchQF/QG/QH: dynamic foot
    /// transition -- ground colour on the
    /// measured alpha curve (batchQG),
    /// with the Duo rail's own blur form
    /// over it (batchQH, above): a
    /// mirrored copy of the cover,
    /// blurred, masked by the same
    /// transition gradient, clear at the
    /// transition end so the ground below
    /// is pure. No glassEffect, no shape,
    /// no rim, no material brightening.
    /// The mirror axis is the video foot
    /// (end - 0.18 hero); the copy hangs
    /// below it like the rail copy hangs
    /// beside the plate. Still image, no
    /// second video decode; blur 24 and
    /// the ground mix keep it pattern,
    /// not a recognisable reflection.
    @ViewBuilder
    private func dynamicFootTransition(
        _ paint: AlohaYingxiaPaint,
        width: CGFloat, heroHeight: CGFloat,
        plateFrameHeight: CGFloat,
        start: CGFloat, end: CGFloat) -> some View {
        let footY = end - heroHeight * 0.18
        ZStack(alignment: .top) {
            paint.dynamicGroundColor
                .mask {
                    LinearGradient(
                        stops: Self.transitionStops(
                            plate: plateFrameHeight,
                            start: start, end: end,
                            peakAlpha: 1,
                            fallsToClear: false),
                        startPoint: .top,
                        endPoint: .bottom)
                }
            // batchQI (Jack 2027-01-02 01:59
            // HST two screenshots: 全露出来
            // 了，还是横糊没出来; measured
            // both 2007x2853 -- a warm band
            // starts at the same row in both
            // (y 1352px = 47.4% of screen,
            // ~471pt portrait inner) with
            // the same median colour
            // (82,69,64) at 48% despite
            // different video scenes, fading
            // 71 -> 61 -> ground (46,46,48)
            // by 52%): a fixed frame edge,
            // not video content. batchQH
            // placed the mirror copy ABOVE
            // the foot -- scaleEffect anchor
            // .bottom flips content inside
            // its hero frame, offset
            // footY - heroHeight put that
            // frame's bottom exactly at
            // footY (hero + drop +
            // transition, portrait ~469pt
            // with the face shift, the
            // measured band row) -- and
            // blur(opaque: true) extended
            // its bottom edge rows (the
            // flipped original top rows,
            // bright) past the frame as a
            // solid warm spill under the
            // transition mask: the exposed
            // horizontal band, and no blur
            // transition below the foot at
            // all. The copy now hangs BELOW
            // the foot (offset footY, top
            // rows = original bottom rows,
            // mirror continuity at the
            // axis), blur is non-opaque so
            // its top edge feathers instead
            // of extending edge colour, and
            // its mask is mirrorStops:
            // clear above the foot, peak
            // just below it, clear at the
            // transition end -- pattern
            // through the foot gradient, no
            // frame edge to expose.
            // batchQL (Jack 2027-01-02 03:26
            // HST screenshot 2007x2853: 无言
            // 了; measured row medians --
            // ground (98,71,64) at 50-85%
            // of screen, but 62% (134,103,
            // 88) and 65% (141,99,86): the
            // QJ safeAreaPadding official
            // extension copy is NOT clipped
            // by the mask below -- the
            // system mirrored copy covers
            // the whole plate and beyond,
            // hair pattern over the song
            // list at 60-70% of screen.
            // backgroundExtensionEffect
            // mirrors into safe-area edges
            // of the whole view, it cannot
            // be confined to the foot
            // transition. Withdrawn.
            // Restore batchQI hand mirror
            // below the foot (blur 24
            // non-opaque, saturation 0.7,
            // mirrorStops peak 0.4 clear
            // at transition end). QJ entry
            // no-flash and QK foot-median
            // ground colour retained.
            // batchQM (Jack 2027-01-02 03:33
            // HST: 毛玻璃效果也不会做吗 /
            // 好，会就看你做): official
            // frosted material, not a hand
            // mirror.
            // batchQN (Jack 2027-01-02 04:26
            // HST: 你这是模糊渐变，并不是
            // 毛玻璃效果): QM masked the
            // material with peakAlpha 0.55
            // on the long transition curve
            // -- an alpha wash, the system
            // blur itself diluted, which
            // reads as a blur gradient, not
            // frosted glass. Frosted glass
            // is the official material at
            // FULL strength: a translucent
            // surface that blurs what is
            // behind it, pattern showing
            // through frosted. Apple
            // Material thin
            // (UIBlurEffect.Style
            // systemThinMaterial: adaptable
            // blur, thin material
            // appearance,
            // developer.apple.com/
            // documentation/uikit/
            // uiblureffect/style) as a
            // full-plate rectangle ABOVE
            // the live video layer, mask
            // alpha 1 across the whole
            // material region (frostedStops
            // plateau), feathering only at
            // its top and bottom edges so
            // it joins the sharp video
            // above and the foot-median
            // ground (batchQK) below with
            // no hard line. Ground
            // gradient underneath unchanged
            // (batchQG measured curve).
            // Top zero: face/top sharp.
            Rectangle()
                .fill(.thinMaterial)
                .frame(width: width,
                       height: plateFrameHeight)
                .mask {
                    LinearGradient(
                        stops: Self.frostedStops(
                            plate: plateFrameHeight,
                            start: start, end: end),
                        startPoint: .top,
                        endPoint: .bottom)
                }
        }
    }

    /// batchQI: mirror-copy alpha in
    /// plate points -- clear through
    /// the blur feather above the foot
    /// (footY - 24, the blur radius),
    /// smootherstep rise to peak just
    /// below the foot, smootherstep
    /// fall clear at the transition
    /// end. Zero slope at rise start,
    /// peak and fall end, so neither
    /// the mirror's top edge nor its
    /// clear point draws a line.
    private static func mirrorStops(
        plate: CGFloat, footY: CGFloat,
        end: CGFloat,
        peakAlpha: CGFloat) -> [Gradient.Stop] {
        let riseStart = min(max((footY - 24) / plate, 0), 1)
        let peak = min(max((footY + 12) / plate,
                           riseStart), 1)
        let endF = min(max(end / plate, peak), 1)
        var stops: [Gradient.Stop] = [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0),
                  location: riseStart)]
        for step in 1...12 {
            let t = CGFloat(step) / 12
            stops.append(.init(
                color: .black.opacity(
                    peakAlpha * Self.smootherstep(t)),
                location: riseStart
                    + (peak - riseStart) * t))
        }
        for step in 1...12 {
            let t = CGFloat(step) / 12
            stops.append(.init(
                color: .black.opacity(
                    peakAlpha
                        * (1 - Self.smootherstep(t))),
                location: peak + (endF - peak) * t))
        }
        stops.append(.init(
            color: .black.opacity(0), location: 1))
        return stops
    }

    /// batchQF: one smootherstep alpha
    /// curve in plate points, 24 stops
    /// (no piecewise kink). Ground form
    /// holds peak to the plate foot;
    /// material form peaks at 65% of the
    /// transition and falls clear at the
    /// end, so below the transition the
    /// ground is pure, no material lift.
    private static func transitionStops(
        plate: CGFloat, start: CGFloat,
        end: CGFloat, peakAlpha: CGFloat,
        fallsToClear: Bool) -> [Gradient.Stop] {
        let startF = min(max(start / plate, 0), 1)
        let endF = min(max(end / plate, startF), 1)
        var stops: [Gradient.Stop] = [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0),
                  location: startF)]
        for step in 1...24 {
            let t = CGFloat(step) / 24
            // batchQG: sqrt of cubic
            // smoothstep, fitted to the
            // measured Apple alpha points
            // (above): alpha ~0.41 at 25%
            // of screen, ~0.65 at 30%,
            // ~0.77 at 33%, ~0.92 at 38%,
            // ~0.98 at 42%, 1 at the end.
            // Cubic keeps zero slope at the
            // start (no onset line, batchPC
            // lesson); the sqrt lifts the
            // early third the quintic left
            // near zero.
            func curve(_ x: CGFloat) -> CGFloat {
                let c = min(max(x, 0), 1)
                return sqrt(3 * c * c - 2 * c * c * c)
            }
            let alpha: CGFloat = fallsToClear
                ? peakAlpha * curve(min(t / 0.65, 1))
                    * (1 - smootherstep(
                        max((t - 0.65) / 0.35, 0)))
                : peakAlpha * curve(t)
            stops.append(.init(
                color: .black.opacity(alpha),
                location: startF
                    + (endF - startF) * t))
        }
        stops.append(.init(
            color: .black.opacity(
                fallsToClear ? 0 : peakAlpha),
            location: 1))
        return stops
    }

    /// batchQN: frosted-glass mask --
    /// alpha 1 plateau across the
    /// material region (full-strength
    /// official material, pattern
    /// through frosted), smootherstep
    /// feather only at the edges:
    /// rise over the first 18% of the
    /// transition, hold full to 78%,
    /// fall clear at the end. No
    /// long alpha ramp diluting the
    /// blur (batchQM's wash).
    private static func frostedStops(
        plate: CGFloat, start: CGFloat,
        end: CGFloat) -> [Gradient.Stop] {
        let startF = min(max(start / plate, 0), 1)
        let endF = min(max(end / plate, startF), 1)
        var stops: [Gradient.Stop] = [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0),
                  location: startF)]
        for step in 1...24 {
            let t = CGFloat(step) / 24
            let alpha: CGFloat = t < 0.18
                ? smootherstep(t / 0.18)
                : t > 0.78
                    ? 1 - smootherstep((t - 0.78) / 0.22)
                    : 1
            stops.append(.init(
                color: .black.opacity(alpha),
                location: startF
                    + (endF - startF) * t))
        }
        stops.append(.init(
            color: .black.opacity(0), location: 1))
        return stops
    }

    /// Static foot material stack (Jack
    /// confirmed static 没有问题): ultraThin
    /// Material + sampled tint, masked by
    /// the caller. Dynamic glass form
    /// withdrawn batchQF (above).
    @ViewBuilder
    private func footGlass(
        _ paint: AlohaYingxiaPaint,
        width: CGFloat,
        plateFrameHeight: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Rectangle()
                .fill(paint.color.opacity(0.10))
        }
    }

    private static func smoothstepStops(
        from: CGFloat, to: CGFloat) -> [Gradient.Stop] {
        var stops: [Gradient.Stop] = [
            .init(color: .black.opacity(0), location: 0)]
        if from > 0 {
            stops.append(.init(color: .black.opacity(0),
                               location: from))
        }
        for step in 1...8 {
            let t = CGFloat(step) / 8
            stops.append(.init(
                color: .black.opacity(3 * t * t - 2 * t * t * t),
                location: from + (to - from) * t))
        }
        if to < 1 {
            stops.append(.init(color: .black, location: 1))
        }
        return stops
    }

    @ViewBuilder
    private func artwork(_ paint: AlohaYingxiaPaint,
                         width: CGFloat, heroHeight: CGFloat,
                         coverBlur: CGFloat,
                         fillWidth: Bool = false,
                         contentLift: CGFloat = 0,
                         topExtension: CGFloat = 0,
                         dissolveDrop: CGFloat = 0) -> some View {
        // batchKO (Jack 2026-12-27 14:44 HST two
        // screenshots: static JJ Lin foot faded
        // pale and cut off above the title, dynamic
        // cover fills the whole hero with no cut):
        // KM gave the still the dynamic footFade
        // stops but kept it on the picture's own
        // height (square = width, hero = 1.5 x
        // width), so the mask still ended mid-box
        // over sampled ground -- not the dynamic
        // layer's mask. The still now fills the
        // hero box exactly as the video does
        // (scaledToFill, clipped, Yingxia portrait
        // branch DiscoverArtwork.swift:308-325),
        // and the same footFade runs over the full
        // hero height: one box, one mask, static
        // and dynamic alike, no pale cut-off.
        // Pull geometry (batchJR, Jack 2026-12-27
        // 04:25 HST #647: 人物都比拉长了，实色还在).
        // JN's vertical-only stretch elongated
        // people; uniform scale from the top anchor
        // is the dynamic layer's original form and
        // Yingxia's (DiscoverArtwork.swift:318:
        // scaleEffect(1 + pull / pictureHeight,
        // anchor: .top) fit-by-width, portrait
        // 1.2 + pull / heroHeight centre), here
        // denominator heroHeight for both layers,
        // one framework: cover top = 0 always (no
        // exposed band JI left), picture never
        // deforms, sides crop under the container
        // edges exactly as Yingxia's clipped box.
        ZStack(alignment: .top) {
            // batchNT: wide forms (inner portrait/
            // landscape, iPad) cap heroHeight at
            // min(760, 0.7 x width), so aspect-fit
            // tall/square art sat narrower than the
            // box with ground bands left and right.
            // Yingxia fills the hero box width
            // (DiscoverArtwork.swift:458-466
            // scaledToFill frame artWidth x
            // pictureHeight, clipped to the hero):
            // fill left-to-right, crop top/bottom
            // only. Narrow forms keep fit-whole:
            // their box already takes the source
            // ratio, so fit is exact full width.
            Image(decorative: paint.image, scale: 1).resizable()
                .aspectRatio(contentMode: fillWidth ? .fill : .fit)
                // batchMN: top-aligned in the hero
                // box, as the motion layer's video
                // is (AlohaMotionCover top y: 0);
                // centred letterboxing put the
                // still's real foot inside the
                // masks' opaque zone.
                // batchOI (Jack 2026-12-31 21:02
                // HST hard cut at the chin, mask
                // gone): batchOH clipped the
                // picture to the hero frame
                // BEFORE lifting it, so the
                // lifted picture ended hard at
                // 0.8 hero and the 0.72 -> 1
                // dissolve had no picture left
                // to dissolve -- only the wash
                // shadow on bare ground. The
                // picture frame is now hero +
                // lift tall and the clip to the
                // hero frame happens AFTER the
                // lift: the sampling window
                // moves up one fifth, the
                // picture still fills to the
                // hero foot, and the dissolve
                // gradient overlaps the
                // picture's own lower part.
                .frame(width: width,
                       height: heroHeight + topExtension
                           + contentLift + dissolveDrop,
                       alignment: .top)
                .offset(y: -contentLift)
                .frame(width: width,
                       height: heroHeight + topExtension
                           + dissolveDrop,
                       alignment: .top)
                .clipped()
            // Foot fade: the dynamic layer's own
            // footFade gradient (batchKD/KM/KO
            // above), same stops 0.86 -> 1 in the
            // sampled colour over the full hero
            // height, so static and dynamic join
            // the ground in one layer with one
            // algorithm. The painter bakes no foot.
            // batchLK: no solid footFade over the
            // still either; same material-mask
            // transition layer as the dynamic one.
        }
            .frame(width: width,
                   height: heroHeight + topExtension
                       + dissolveDrop,
                   alignment: .top)
            // batchMN (Jack 2026-12-29 05:07
            // HST: 回退到#679，静态统一动态
            // 框架蒙板): the still takes the
            // dynamic layer's exact treatment.
            // Inner mask first, same stops as
            // AlohaMotionCover's artwork mask
            // (0.86 -> clear at the foot,
            // linear), before the scroll blur
            // and the outer 0.72 dissolve
            // below -- the still previously
            // had only the outer mask, so its
            // foot stayed fuller than the
            // dynamic cover's. No sampled-
            // colour background inside the
            // mask either (batchKK's
            // .background(paint.color) is
            // gone): the dynamic layer is
            // transparent under the video, and
            // the still now dissolves straight
            // into the wash and ground of the
            // same plate, not into a uniform
            // solid block.
            .mask {
                // batchOH: inner fade shifts
                // down by the content lift
                // fraction, registered to the
                // plate like the outer 0.72
                // dissolve; at lift 0.2 hero it
                // ends past the foot and the
                // outer dissolve alone governs,
                // same as the motion layer.
                // batchOK: stops in window points
                // over the top-extended frame --
                // inner fade keeps its plate
                // position (topExtension + 0.86
                // hero + lift shift).
                let frameH = max(heroHeight
                                 + topExtension
                                 + dissolveDrop, 1)
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black,
                          location: min(1, (topExtension
                              + heroHeight * 0.86
                              + contentLift
                              + dissolveDrop) / frameH)),
                    .init(color: .clear,
                          location: min(1, (topExtension
                              + heroHeight
                              + contentLift
                              + dissolveDrop) / frameH))],
                    startPoint: .top, endPoint: .bottom)
            }
            // batchMN: no offset here -- it is
            // last in the chain at the call
            // site, after pullScale, exactly
            // as the motion layer (see call
            // site).
            // Same scroll blur as the dynamic
            // layer (batchKI/KJ/KL above): the
            // caller passes its one coverBlur --
            // zero through the first half of the
            // scroll, to 24 over the second --
            // opacity held at 1 so the ground
            // never shows as a solid block;
            // static and dynamic alike.
            // Overscan + opaque (batchKK above):
            // the layer grows by the blur radius
            // on each side before blurring, so
            // the right edge never thins into a
            // ground seam at the rail mirror.
            .scaleEffect(1 + coverBlur * 2
                         / max(width, 1))
            .blur(radius: coverBlur, opaque: true)
            // batchLS/LT alpha dissolve, batchLU
            // mask last (after blur, as motion):
            // still opaque through 0.72, clear at
            // the foot, cross-dissolving with the
            // wash rising over the same zone.
            // Blur after this mask resurrected
            // the foot as a hard-edged solid on
            // scroll-up. Same mask as the motion
            // layer, static/dynamic one form, no
            // crop above the band. Drift above is
            // 1.0 with the content (batchLU), so
            // title and dissolve never separate.
            .mask {
                LinearGradient(
                    stops: Self.dissolveStops(
                        from: (topExtension
                               + heroHeight
                               * (contentLift > 0
                                  ? 0.62 : 0.72)
                               + dissolveDrop)
                            / max(heroHeight
                                  + topExtension
                                  + dissolveDrop, 1),
                        smoother: contentLift > 0,
                        to: 1),
                    startPoint: .top, endPoint: .bottom)
            }
    }
}

private struct AlohaYingxiaScrollReporter: ViewModifier {
    @Binding var scrollY: CGFloat
    var onInsetTop: (CGFloat) -> Void = { _ in }
    private struct Metrics: Equatable {
        var scrollY: CGFloat
        var insetTop: CGFloat
    }
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: Metrics.self) {
                Metrics(
                    scrollY: $0.contentOffset.y
                        + $0.contentInsets.top,
                    insetTop: $0.contentInsets.top)
            } action: { _, value in
                scrollY = value.scrollY
                onInsetTop(value.insetTop)
            }
        } else { content }
    }
}

/// Transparent content placeholder over the Yingxia
/// Discover cover layer for immersive list pages
/// without a collection header (Jack 2026-12-26
/// 17:31 HST: 沉浸风格所有页都按这个来做):
/// 0.95 x width, wide 0.25
/// (DiscoverDetailView.swift:354).
struct AlohaYingxiaCoverPlaceholder: View {
    @Environment(\.alohaYingxiaPlaceholderFraction)
    private var placeholderFraction
    @Environment(\.alohaWideCoverPlaceholderHeight)
    private var widePlaceholderHeight
    var body: some View {
        Group {
            if let widePlaceholderHeight {
                // batchOB: point height from the
                // backdrop's own live width, never
                // re-multiplied by this view's width.
                Color.clear.frame(height: widePlaceholderHeight)
                    .animation(.easeInOut(duration: 0.35),
                               value: widePlaceholderHeight)
            } else {
                GeometryReader { geometry in
                    let width = min(geometry.size.width, 1240)
                    Color.clear.frame(
                        height: width < 600
                            ? width * placeholderFraction
                            : width * 0.25)
                }
                .aspectRatio(1 / max(placeholderFraction, 0.01),
                             contentMode: .fit)
                .frame(maxHeight: 310)
                .animation(.easeInOut(duration: 0.35),
                           value: placeholderFraction)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Detail-header cover placeholder as its own
/// view (batchOF, Jack 2026-12-31 20:03 HST
/// Duo inner artist title over the eyes):
/// the placeholder height/fraction are
/// published by AlohaYingxiaDetailCover into
/// its CONTENT's environment, so only a child
/// view inside that content can read them.
/// AlohaPluginSongListPage read them in its
/// own @Environment -- the page applying the
/// modifier reads its ancestors' environment,
/// never the values the modifier injects
/// below it -- so the wide height was always
/// nil there and the header fell back to
/// width x 0.25 (inner landscape title top
/// 0.25 x 908 + 24 = 251 of 699, inner
/// portrait 0.25 x 699 + 24 = 199 of 993,
/// exactly Jack's screenshots), while the
/// backdrop itself used the wide band.
/// Reading both values here, inside the
/// content, is the whole fix; geometry is
/// batchOB's unchanged.
private struct AlohaDetailCoverPlaceholder: View {
    let width: CGFloat
    @Environment(\.alohaYingxiaPlaceholderFraction)
    private var placeholderFraction
    @Environment(\.alohaWideCoverPlaceholderHeight)
    private var widePlaceholderHeight
    var body: some View {
        Color.clear.frame(
            height: widePlaceholderHeight
                ?? (width < 600
                    ? width * placeholderFraction
                    : width * 0.25))
            // batchPR: no height animation --
            // title group must land in one
            // step with the backdrop when
            // the dynamic aspect lands, not
            // slide through intermediate
            // positions (title ghost).
            .accessibilityHidden(true)
    }
}

extension View {
    func alohaYingxiaDetailCover(coverURL: URL?,
                                 motionQuery: AlohaDetailMotionQuery? = nil,
                                 pageWidth: CGFloat? = nil,
                                 enabled: Bool = true,
                                 artistWideCoverLift: Bool = false) -> some View {
        modifier(AlohaYingxiaDetailCover(coverURL: coverURL,
                                         motionQuery: motionQuery,
                                         pageWidth: pageWidth,
                                         enabled: enabled,
                                         artistWideCoverLift: artistWideCoverLift))
    }
}

/// Video-form search capsule (Jack 2026-12-25
/// 23:52 HST): light frosted capsule, magnifier,
/// 搜索 placeholder, mic at the trailing edge
/// (clear button while text is present).
struct AlohaVideoSearchCapsule: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var disabled = false
    /// In-page placeholder (在专辑中搜索 / 在歌单中搜索),
    /// never the global search prompt.
    var placeholderKey = "coda.searchInList"
    /// Kept for call-site compatibility; the video
    /// capsule is plain light frosted material with
    /// no theme tint or hairline (Jack 2026-12-26:
    /// 外观和风格与录屏完全不一样).
    var accent: Color = .secondary
    /// Drawer form over the cover: real frosted
    /// glass (Liquid Glass on iOS 26,
    /// ultraThinMaterial below, GlassKit.swift),
    /// never the near-solid regularMaterial the
    /// in-flow row uses (Jack 2026-12-26 16:26
    /// HST: 不是毛玻璃是实心的). The recording's
    /// capsule is almost fully translucent, the
    /// cover showing through blurred.
    var frostedGlass = false
    /// Coda PlaylistSearchBar height is
    /// Theme.Layout.controlHeight = 44
    /// (PlaylistDetailHero.swift:218-252,
    /// Theme.swift:106); the drawer row keeps
    /// Aloha's 40.
    var height: CGFloat = 40
    /// Coda sidebar capsule (PlaylistDetailHero
    /// .swift:216-253): magnifier title3, no mic
    /// (iOS trailing is the text field's clear),
    /// compatGlass capsule. Aloha keeps its
    /// SwiftUI TextField (Coda UITextField) --
    /// stated difference, input behaviour same
    /// surface: no autocap/autocorrect, search
    /// return key.
    var codaSidebar = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(codaSidebar ? .title3 : .body)
                .foregroundStyle(.secondary)
            TextField(L.string(placeholderKey), text: $text)
                .focused(focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if text.isEmpty, !codaSidebar {
                Image(systemName: "mic.fill")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.string("coda.clearSearch"))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: height)
        .modifier(AlohaSearchCapsuleSurface(
            frostedGlass: frostedGlass || codaSidebar))
        .disabled(disabled)
    }
}

private struct AlohaSearchCapsuleSurface: ViewModifier {
    var frostedGlass: Bool
    func body(content: Content) -> some View {
        if frostedGlass {
            content.glassSurface(.regular.interactive(), in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}


// MARK: - Coda iPad split detail (batchNZ)
//
// Jack 2026-12-31 15:31 HST: iPad 按 Coda 的
// (15:15: 沉浸是 Coda, 默认风格才是映匣).
// Coda Wow-CaiCai/Coda 1e8deb6: artist, album
// and playlist detail all run through
// SongCollectionSplitPage (ArtistDetailView
// .swift:38, AlbumDetailView.swift:87,
// PlaylistDetailView.swift:201) -- wide windows
// get a fixed left info column (search at top,
// cover/title/metadata/actions centred
// vertically) beside an independently scrolling
// right list; phone windows keep the single
// scroll (SongCollectionSplitPage.swift:20-28).
// The gate is PhonePageLayout (GlassTabBar
// .swift:29-38): phone idiom OR a compact
// window (< WindowLayout.compactWidth = 760,
// resolveCompact hysteresis 16, :44-63,
// MainWindow.swift:266-339) takes the phone
// form -- so the Duo inner screen (phone idiom)
// never enters the iPad form, and a narrow
// iPad split-view window falls back to phone
// form exactly as Coda's does. Only a true pad
// idiom at >= 760pt splits. The sidebar header
// is SplitDetailSidebarHeader
// (PlaylistDetailHero.swift:82-215), reached
// through the detailSidebarLayout environment
// (SongCollectionSplitPage.swift:4-18,85-88);
// IPadDetailHeader (:388-430, left cover /
// right title) is only for wide pages WITHOUT
// the split page, which the three detail pages
// never are. Coda's artwork background is
// phone-only (DetailArtworkBackground.swift:
// 115-136); iPad ground is systemBackground
// (Theme.swift:15-22 LikedMusic.background).
// Dynamic cover: Coda has none on detail; the
// sidebar cover slot plays Aloha's dynamic
// cover over the still (AlohaDetailMotionArtwork
// sidebarSlot) so the feature is kept inside
// Coda's form, never as a page backdrop here.

struct AlohaDetailSidebarLayout: Equatable {
    let width: CGFloat
    let availableHeight: CGFloat
}

private struct AlohaDetailSidebarLayoutKey: EnvironmentKey {
    static let defaultValue: AlohaDetailSidebarLayout? = nil
}

extension EnvironmentValues {
    var alohaDetailSidebarLayout: AlohaDetailSidebarLayout? {
        get { self[AlohaDetailSidebarLayoutKey.self] }
        set { self[AlohaDetailSidebarLayoutKey.self] = newValue }
    }
}

/// Coda musicLibraryContentWidth
/// (SongCollectionSplitPage.swift:98): the right
/// column's width, injected so rows can decide
/// their column count (TrackListScrollView
/// .swift:26-29).
private struct AlohaSplitRightWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}
private struct AlohaSplitColumnsKey: EnvironmentKey {
    static let defaultValue: Int = 1
}
extension EnvironmentValues {
    var alohaSplitRightWidth: CGFloat {
        get { self[AlohaSplitRightWidthKey.self] }
        set { self[AlohaSplitRightWidthKey.self] = newValue }
    }
    var alohaSplitColumns: Int {
        get { self[AlohaSplitColumnsKey.self] }
        set { self[AlohaSplitColumnsKey.self] = newValue }
    }
}

/// WindowLayout compact state with hysteresis
/// (Coda GlassTabBar.swift:41-63, MainWindow
/// .swift:116,266-339): root @State there; a
/// shared observable here because Aloha pages
/// read the gate in computed vars with no root
/// plumbing -- same resolve rule, stated
/// deviation. Initial / foreground reads use
/// plain width < 760; size changes resolve
/// with the 16pt band.
@MainActor
final class AlohaCompactWindowLayout: ObservableObject {
    static let shared = AlohaCompactWindowLayout()
    @Published private(set) var compact: Bool?
    private init() {}
    func note(width: CGFloat) {
        guard width > 0 else { return }
        let next = AlohaCodaIPadLayout.resolveCompact(
            width: width, current: compact)
        if next != compact {
            // Never publish inside a view update:
            // usesSplit is read from body.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.compact != next else { return }
                self.compact = next
            }
        }
    }
}

enum AlohaCodaIPadLayout {
    /// WindowLayout.compactWidth (GlassTabBar.swift:44).
    static let compactWidth: CGFloat = 760

    /// PhonePageLayout.isEnabled inverted for iOS
    /// (GlassTabBar.swift:29-38), immersive only:
    /// 默认 style iPad stays Yingxia untouched.
    /// WindowLayout.resolveCompact
    /// (GlassTabBar.swift:44-63): compact stays
    /// compact below 776, wide stays wide at or
    /// above 744; no current state is the plain
    /// initial width < 760 read.
    static func resolveCompact(width: CGFloat,
                               current: Bool?) -> Bool {
        guard width > 0 else { return current ?? true }
        guard let current else { return width < compactWidth }
        return current ? width < compactWidth + 16
                       : width < compactWidth - 16
    }

    @MainActor
    static func usesSplit(immersive: Bool, width: CGFloat) -> Bool {
        guard immersive,
              UIDevice.current.userInterfaceIdiom == .pad
        else { return false }
        AlohaCompactWindowLayout.shared.note(width: width)
        let compact = AlohaCompactWindowLayout.shared.compact
            ?? (width < compactWidth)
        return !compact
    }

    /// TrackListScrollView columns
    /// (TrackListScrollView.swift:26-29): right
    /// column >= 700pt is two song columns.
    static func columns(rightWidth: CGFloat) -> Int {
        rightWidth >= 700 ? 2 : 1
    }

    /// SongCollectionSplitPage.sidebarWidth
    /// (SongCollectionSplitPage.swift:48-54).
    static func sidebarWidth(for totalWidth: CGFloat) -> CGFloat {
        guard totalWidth.isFinite, totalWidth > 0 else { return 340 }
        let proportional = (totalWidth * 0.32).rounded()
        let preferred = min(384, max(312, proportional))
        return min(preferred, max(280, (totalWidth * 0.45).rounded()))
    }

    /// SplitDetailSidebarHeader.coverSize
    /// (PlaylistDetailHero.swift:96-106):
    /// leadingInset = contentInset 24 on pad
    /// (Theme.swift:97-105), trailingInset =
    /// component 16 (Theme.swift:62).
    static func coverSize(layout: AlohaDetailSidebarLayout,
                          hasSearch: Bool) -> CGFloat {
        let innerWidth = max(220, layout.width - 24 - 16)
        let searchChrome: CGFloat = hasSearch
            ? 44 + 8 + 12 * 2
            : 12 * 2
        let allowance: CGFloat =
            layout.availableHeight < 480 ? 196 : 228
        let heightLimited = max(
            112, layout.availableHeight - searchChrome - allowance)
        let widthLimited = min(280, (innerWidth * 0.86).rounded())
        return max(112, min(widthLimited, heightLimited))
    }
}

/// SongCollectionSplitPage wide form
/// (SongCollectionSplitPage.swift:66-102):
/// fixed left column at sidebarWidth, right
/// list scrolls on its own. Bottom player
/// clearance stays the page's own
/// alohaPlayerInset (Coda reserves it through
/// IPadPlayerContentInset, :73-79).
struct AlohaCodaIPadSplitPage<Sidebar: View, Content: View>: View {
    @ViewBuilder var sidebar: () -> Sidebar
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            let leftWidth = AlohaCodaIPadLayout.sidebarWidth(
                for: geometry.size.width)
            let rightWidth = max(1, geometry.size.width - leftWidth)
            HStack(alignment: .top, spacing: 0) {
                sidebar()
                    .environment(
                        \.alohaDetailSidebarLayout,
                        AlohaDetailSidebarLayout(
                            width: leftWidth,
                            availableHeight: max(200, geometry.size.height)))
                    .frame(width: leftWidth,
                           height: geometry.size.height,
                           alignment: .top)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        content()
                    }
                    .environment(\.alohaSplitRightWidth, rightWidth)
                    .environment(
                        \.alohaSplitColumns,
                        AlohaCodaIPadLayout.columns(
                            rightWidth: rightWidth))
                    // Pad insets: contentInset 24 /
                    // trackListInset 12 (Theme.swift:
                    // 97-115) vs phone 20 / 8 the rows
                    // already carry; top small 8
                    // (ArtistDetailView.swift:44-46).
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .frame(width: rightWidth,
                       height: geometry.size.height,
                       alignment: .top)
            }
            .frame(width: geometry.size.width,
                   height: geometry.size.height,
                   alignment: .topLeading)
        }
        // DetailArtworkBackground is phone-only;
        // iPad ground is systemBackground
        // (DetailArtworkBackground.swift:115-136,
        // Theme.swift:15-22).
        .background(Color(uiColor: .systemBackground))
    }
}

/// Right-column song rows (Coda TrackList
/// .swift:953-973): one column below 700pt
/// right width, two flexible columns at/above
/// it, dividedColumnSpacing 32 (Theme.swift
/// :104), row spacing 1, centre divider 0.5pt
/// primary 0.05 when two columns. Rows keep
/// their own form; their separator condition
/// reads alohaSplitColumns (hasFollowingRow,
/// TrackList.swift:1053-1060).
struct AlohaSplitSongGrid<Row: View>: View {
    let count: Int
    var spacing: CGFloat = 1
    @ViewBuilder var row: (Int) -> Row
    @Environment(\.alohaSplitColumns) private var columns

    var body: some View {
        if columns >= 2 {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 32),
                          GridItem(.flexible(), spacing: 32)],
                spacing: spacing
            ) {
                ForEach(0..<count, id: \.self) { index in
                    row(index)
                }
            }
            .overlay {
                if count > 1 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.05))
                        .frame(width: 0.5)
                        .allowsHitTesting(false)
                }
            }
        } else {
            LazyVStack(spacing: spacing) {
                ForEach(0..<count, id: \.self) { index in
                    row(index)
                }
            }
        }
    }
}

struct AlohaCodaCollectionHeader<More: View>: View {
    var coverURL: URL? = nil
    /// Custom artwork (own playlist photo) instead of coverURL.
    var artwork: AnyView? = nil
    let title: String
    let subtitle: String
    let metadata: String
    var avatarURL: URL? = nil
    /// PlaylistDetailHero showsAvatar: artist hero passes
    /// false (ArtistDetailView.swift:204-212).
    var showsAvatar = true
    /// Star accessibility wording; artist passes
    /// 关注歌手/取消关注歌手 (ArtistDetailView.swift:243).
    var saveAccessibilityLabel: String? = nil
    var filter: Binding<String>? = nil
    var searchPlaceholderKey = "coda.searchInPlaylist"
    var searchDisabled = false
    /// nil hides the star (plain lists, Coda
    /// AggregateHomeView.swift:619-641).
    var isSaved: Bool? = nil
    var canSave = false
    var onToggleSaved: () -> Void = {}
    var canPlay = true
    /// True while this list itself is playing: the capsule
    /// reads Pause (Jack 2026-12-20); onPlay then pauses /
    /// resumes instead of restarting the list.
    var showsPause = false
    var onPlay: () -> Void = {}
    /// Coda leadingMenu slot left of Play
    /// (PlaylistDetailHero.swift:437-517 leadingMenu,
    /// TrackListScrollView.swift:618-620
    /// DownloadTasksButton): a 56 glass circle; nil hides it.
    var leadingIcon: String? = nil
    var leadingBadge = 0
    var leadingBadgeColor: Color = .primary
    var leadingAccessibilityLabel: String? = nil
    var leadingDisabled = false
    var onLeading: () -> Void = {}
    var showsActions = true
    /// Detail hero artwork: Apple Music fullscreen motion
    /// artwork when the page has a motionQuery (Jack
    /// 2026-12-25 — the video is Apple's, extracted the
    /// way Coda extracts it for the player); otherwise
    /// Coda's centred square artwork
    /// (PlaylistDetailHero.swift:292-388).
    /// Album/playlist actions (Jack 2026-12-24): shuffle
    /// left of Play, favourite (star) right of Play, and
    /// the … menu leaves the row for the native auxiliary
    /// navigation bar (visible toolbar item,
    /// vertical-bar preferred on Duo). Artist,
    /// liked, recents, downloads, podcast and plain lists
    /// keep Coda's star / play / … row.
    var shuffleFavoriteActions = false
    /// Apple Music motion artwork for this page (Jack
    /// 2026-12-25): extracted Coda's way from Apple's
    /// public pages (AlohaMotionCoverStore), shown
    /// fullscreen over the still cover. Nil keeps the
    /// Coda square hero (plain lists, downloads, podcast).
    var motionQuery: AlohaDetailMotionQuery? = nil
    var canShuffle = true
    var onShuffle: () -> Void = {}
    /// Theme tint for the auxiliary-bar … menu (label
    /// and item icons), stated explicitly so the
    /// scroll-edge appearance switch cannot flip it
    /// to the system label colour once the page
    /// scrolls (Jack 2026-12-25). Nil keeps the
    /// inherited root tint.
    var menuTint: Color? = nil
    let accent: Color
    /// Caller-measured page viewport width (ScrollView
    /// safe-area width). Motion-artwork
    /// pages must pass it: this header used to measure
    /// its own width into state and size the hero from
    /// that state, so the hero's fixed frame made the
    /// header's measured size equal its own state — a
    /// transient wider layout on a trip to the home
    /// screen (rail safe area gone in the snapshot)
    /// stuck, and each return grew the cover and the
    /// column under it again, song rows pushed off the
    /// left edge (Jack 2026-12-25). Nil keeps the
    /// self-measurement for square-artwork pages,
    /// whose artwork is capped at 300 and cannot feed
    /// back into the measured width.
    var pageWidth: CGFloat? = nil
    /// Yingxia on-demand cover (Jack 2026-12-26): the
    /// cover is the page's independent background layer
    /// (alohaYingxiaDetailCover, batchIB safe-area
    /// container mirrored to the navigation bar); this
    /// header is only
    /// the transparent placeholder (0.95 x width, wide
    /// 0.25 -- DiscoverDetailView.swift:354) plus
    /// title/subtitle/metadata/actions below it. The
    /// system search drawer stays Aloha's own
    /// (16:43 HST), revealed above the cover top.
    var yingxiaCover = false
    /// Loading skeleton header (Coda
    /// MusicLibraryHeaderSkeleton ->
    /// PlaylistHeader(isLoading:), TrackList
    /// ScrollView.swift:535-543): sidebar form
    /// swaps search/cover/title/subtitle/
    /// metadata/actions for skeleton shapes at
    /// the same geometry (PlaylistDetailHero
    /// .swift:111-113,130-131,147-148,163-164,
    /// 186-187,584-598). Colour stays Aloha's
    /// theme-pale premise, not Coda quaternary.
    var isLoading = false
    @ViewBuilder var more: () -> More
    @State private var measuredWidth: CGFloat = 393
    private var effectiveWidth: CGFloat {
        // Same 1240 column cap as the cover
        // container (batchIM): placeholder height
        // and identity column derive from the
        // container's width, so title/actions and
        // cover share one column on every form.
        min(AlohaDetailPageWidth.clamped(pageWidth ?? measuredWidth),
            1240)
    }
    @FocusState private var searchFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    /// Coda detailSidebarLayout
    /// (SongCollectionSplitPage.swift:85-88):
    /// inside the iPad split page's left column
    /// this header is SplitDetailSidebarHeader,
    /// never the phone hero / cover placeholder.
    @Environment(\.alohaDetailSidebarLayout)
    private var sidebarLayout

    var body: some View {
        Group {
        if let sidebarLayout {
            sidebarHeader(sidebarLayout)
        } else {
        VStack(spacing: 0) {
            // Search capsule in the scroll content
            // above the hero (PlaylistDetailHero
            // .swift:47-65: inset 20, top small=8).
            // Motion album/playlist: this row is the
            // Apple Music drawer — the page opens
            // scrolled past it, cover top shifted up
            // hiding it, and pulling down moves the
            // whole content down to reveal it above
            // the cover (Jack 2026-12-25 20:30 HST
            // video; AlohaDetailSearchDrawer on the
            // page's ScrollView carries the initial
            // offset). The hero artwork still pulls
            // up behind the row, so the revealed
            // capsule sits over the cover's top like
            // the video, never over a blank strip.
            // Pages without the fullscreen artwork
            // keep the same row always visible.
            // Artist page: no search bar at the top,
            // not even pull-down (Jack 2026-12-25
            // 15:43 HST).
            if let filter, !yingxiaCover, motionQuery?.kind != .artist,
               !(motionQuery != nil && artwork == nil) {
                AlohaVideoSearchCapsule(
                    text: filter, focused: $searchFocused,
                    disabled: searchDisabled,
                    placeholderKey: searchPlaceholderKey,
                    accent: accent)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 12)
            }
            hero
        }
        // System search drawer (Jack 2026-12-26
        // 19:28 HST recording): page top indented
        // up hiding the bar on entry, pull down
        // reveals top segment + bar together above
        // the cover, stays, scroll up hides back.
        // Artist: no search bar. Default style
        // keeps the in-flow capsule above.
        // Search drawer mounts on the page root
        // (alohaDetailSearchDrawer), never here in
        // the scroll content (batchJT).
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            if pageWidth == nil { measuredWidth = $0 }
        }
        }
        }
        .toolbar {
            if shuffleFavoriteActions {
                // Visible primary action, vertical-bar
                // preferred on Duo (iOS 27.1 axisBehavior):
                // .secondaryAction lives in the system
                // overflow menu by default, so a Menu there
                // became an overflow submenu row -- the
                // huge "more actions" pill needing a second
                // tap to expand (Jack 2026-12-25). The
                // label is Coda's icon-only form
                // (PlaylistDetailView.swift:384-397:
                // PlaylistMoreLabel, no title text, the
                // words are only the accessibility label),
                // so the menu opens straight on its items
                // with no title row.
                if #available(iOS 27.1, *) {
                    ToolbarItem(placement: .primaryAction) {
                        auxMoreMenu
                    }
                    .axisBehavior(.verticalPreferred)
                } else {
                    ToolbarItem(placement: .primaryAction) {
                        auxMoreMenu
                    }
                }
            }
        }
    }

    private var auxMoreMenu: some View {
        Menu {
            more()
        } label: {
            Image(systemName: "ellipsis")
        }
        .tint(menuTint ?? accent)
        .accessibilityLabel(L.string("coda.moreActions"))
    }

    private var hero: some View {
        let size = min(effectiveWidth * 0.68, 300)
        return Group {
            if yingxiaCover {
                VStack(spacing: 0) {
                    AlohaDetailCoverPlaceholder(
                        width: effectiveWidth)
                    identityBlock()
                }
            } else if let motionQuery, artwork == nil {
                AlohaDetailMotionArtwork(query: motionQuery, coverURL: coverURL, pageWidth: effectiveWidth) {
                identityBlock()
                }
            } else {
                VStack(spacing: 0) {
            Group {
                if let artwork {
                    artwork
                } else if let coverURL {
                    CachedCoverImage(url: coverURL) { image in image.resizable().scaledToFill() }
                        placeholder: { artworkPlaceholder }
                } else {
                    artworkPlaceholder
                }
            }
            .frame(width: size, height: size)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 18, y: 10)
            .accessibilityHidden(true)
            identityBlock()
                }
                .padding(.top, 20)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Phone hero identity (PlaylistDetailHero
    /// .swift:296-356) and, with the sidebar
    /// spacings, SplitDetailSidebarHeader's
    /// title/subtitle/metadata/actions
    /// (:146-206: title top component 16 / short
    /// control 12, subtitle top small 8, metadata
    /// top tight 4, actions top page 24 / short
    /// component 16, action row no horizontal
    /// padding in wide form :512-516).
    @ViewBuilder private func identityBlock(
        titleTop: CGFloat = 24,
        metadataTop: CGFloat = 8,
        actionsTop: CGFloat = 16,
        actionsHorizontalPadding: CGFloat = 20
    ) -> some View {
        Text(AlohaContentText.display(title))
            .font(.title2.bold())
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, titleTop)
            .padding(.horizontal, 20)

        if !subtitle.isEmpty {
            HStack(spacing: 8) {
                if showsAvatar {
                Group {
                    if let avatarURL {
                        CachedCoverImage(url: avatarURL) { image in image.resizable().scaledToFill() }
                            placeholder: { avatarPlaceholder }
                    } else {
                        avatarPlaceholder
                    }
                }
                .frame(width: 24, height: 24)
                .clipShape(Circle())
                .accessibilityHidden(true)
                }
                Text(AlohaContentText.display(subtitle))
                    .font(.subheadline)
                    .lineLimit(1)
            }
            .padding(.top, 8)
            .padding(.horizontal, 20)
        }

        if !metadata.isEmpty {
            Text(metadata)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, metadataTop)
                .padding(.horizontal, 20)
        }

        if showsActions {
            actionRow(horizontalPadding: actionsHorizontalPadding)
                .padding(.top, actionsTop)
        }

    }

    /// SplitDetailSidebarHeader
    /// (PlaylistDetailHero.swift:82-215): search
    /// pinned at top when the page filters
    /// (album/playlist PlaylistHeader; artist
    /// PlaylistDetailHero has none), then cover,
    /// title, subtitle, metadata and actions
    /// centred vertically between spacers.
    /// Leading inset contentInset 24, trailing
    /// component 16; cover square r16 shadow
    /// black 0.16/r18/y10 (:140-145). The
    /// dynamic cover plays in the cover slot
    /// (batchNZ, see AlohaCodaIPadLayout note).
    private func sidebarHeader(
        _ layout: AlohaDetailSidebarLayout
    ) -> some View {
        let short = layout.availableHeight < 480
        let cover = AlohaCodaIPadLayout.coverSize(
            layout: layout, hasSearch: filter != nil)
        return VStack(spacing: 0) {
            if isLoading, filter != nil {
                RoundedRectangle(cornerRadius: 22)
                    .fill(accent.opacity(0.14))
                    .frame(height: 44)
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            } else if let filter {
                AlohaVideoSearchCapsule(
                    text: filter, focused: $searchFocused,
                    disabled: searchDisabled,
                    placeholderKey: searchPlaceholderKey,
                    accent: accent, height: 44,
                    codaSidebar: true)
                    .padding(.top, 8)
            }
            Spacer(minLength: 12)
            VStack(spacing: 0) {
                Group {
                    if isLoading {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(accent.opacity(0.14))
                    } else if let motionQuery, artwork == nil {
                        AlohaDetailMotionArtwork(
                            query: motionQuery, coverURL: coverURL,
                            pageWidth: cover, sidebarSlot: true) {
                            EmptyView()
                        }
                    } else if let artwork {
                        artwork
                    } else if let coverURL {
                        CachedCoverImage(url: coverURL) {
                            $0.resizable().scaledToFill()
                        } placeholder: { artworkPlaceholder }
                    } else {
                        artworkPlaceholder
                    }
                }
                .frame(width: cover, height: cover)
                .clipped()
                .clipShape(RoundedRectangle(
                    cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.16),
                        radius: 18, y: 10)
                .accessibilityHidden(true)
                if isLoading {
                    sidebarSkeletonIdentity(
                        layout: layout, short: short)
                } else {
                    identityBlock(
                        titleTop: short ? 12 : 16,
                        metadataTop: 4,
                        actionsTop: short ? 16 : 24,
                        actionsHorizontalPadding: 0)
                }
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 12)
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .top)
        .foregroundStyle(.primary)
    }

    /// Skeleton title/subtitle/metadata/actions
    /// at Coda geometry (see isLoading).
    @ViewBuilder
    private func sidebarSkeletonIdentity(
        layout: AlohaDetailSidebarLayout, short: Bool
    ) -> some View {
        let innerWidth = max(220, layout.width - 24 - 16)
        RoundedRectangle(cornerRadius: 6)
            .fill(accent.opacity(0.14))
            .frame(width: min(innerWidth * 0.72, 200), height: 26)
            .padding(.top, short ? 12 : 16)
        RoundedRectangle(cornerRadius: 6)
            .fill(accent.opacity(0.10))
            .frame(width: 112, height: 20)
            .padding(.top, 8)
        RoundedRectangle(cornerRadius: 6)
            .fill(accent.opacity(0.10))
            .frame(width: 168, height: 18)
            .padding(.top, 4)
        HStack(spacing: 12) {
            if isSaved != nil {
                Circle().fill(accent.opacity(0.14))
                    .frame(width: 56, height: 56)
            }
            RoundedRectangle(cornerRadius: 28)
                .fill(accent.opacity(0.14))
                .frame(minWidth: 116, maxWidth: 328,
                       minHeight: 56, maxHeight: 56)
            Circle().fill(accent.opacity(0.14))
                .frame(width: 56, height: 56)
        }
        .padding(.top, short ? 16 : 24)
        .accessibilityHidden(true)
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            Image(systemName: "music.note.list").font(.title).foregroundStyle(.secondary)
        }
    }

    private var avatarPlaceholder: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable()
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private var starButton: some View {
        if let isSaved {
            Button { onToggleSaved() } label: {
                Group {
                    if isSaved {
                        Image(systemName: "checkmark")
                    } else {
                        IconStyle.image("CollectionStar")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                    }
                }
                .font(.title2.weight(.semibold))
                .foregroundStyle(isSaved ? accent : Color.primary)
                .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                .glassSurface(.regular.interactive(), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.4)
            .accessibilityLabel(saveAccessibilityLabel ?? L.string(isSaved ? "coda.unfavoritePlaylist" : "coda.favoritePlaylist"))
        }
    }

    @ViewBuilder private var leadingButton: some View {
        if let leadingIcon {
            Button { onLeading() } label: {
                Image(systemName: leadingIcon)
                    .font(.title2.weight(.semibold))
                    .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                    .glassSurface(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
                    .overlay(alignment: .topTrailing) {
                        // DownloadTasksButton badge
                        // (TrackListScrollView.swift:686-699):
                        // caption semibold monospacedDigit
                        // white, min 18, accent capsule,
                        // offset (2,-2), 99+ cap.
                        if leadingBadge > 0 {
                            Text(leadingBadge > 99 ? "99+" : "\(leadingBadge)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(leadingBadgeColor, in: Capsule())
                                .offset(x: 2, y: -2)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(leadingDisabled)
            .opacity(leadingDisabled ? 0.4 : 1)
            .accessibilityLabel(leadingAccessibilityLabel ?? "")
            .accessibilityIdentifier(leadingIcon == "shuffle" ? "shuffle-play" : "download-tasks")
        }
    }

    /// batchOS (Jack 2027-01-01 03:13 HST): Apple
    /// Music form on the artist page -- star circle
    /// left, play circle centre, more circle right.
    /// batchOX (Jack 2027-01-01 06:27 HST: 外屏也
    /// 同样改这个播放按钮): phone idiom both Duo
    /// displays (outer + inner) and straight iPhone;
    /// album / playlist and iPad (pad idiom /
    /// sidebarLayout) keep the capsule.
    private var circularPlayButton: Bool {
        motionQuery?.kind == .artist && yingxiaCover
            && sidebarLayout == nil
            && UIDevice.current.userInterfaceIdiom == .phone
    }

    @ViewBuilder private var playButton: some View {
        if circularPlayButton {
            Button { onPlay() } label: {
                // batchOY (Jack 2027-01-01 06:29 HST:
                // 应该是透明，没有半透明): solid
                // circle, triangle fully transparent
                // knockout showing background through
                // (destinationOut in compositingGroup,
                // Apple SwiftUI blendMode). Pause same.
                ZStack {
                    // batchPA (Jack 2027-01-01 14:32 HST:
                    // 播放按钮是白色，不是黑色):
                    // circle always solid white, dark
                    // and light; triangle knockout.
                    Circle()
                        .fill(Color.white)
                    Image(systemName: showsPause ? "pause.fill" : "play.fill")
                    // batchOV (Jack 2027-01-01 06:20 HST:
                    // 播放圆钮也不是苹果音乐那个一样):
                    // Apple frame measured play:side =
                    // 110:73 = 1.5, gap ~0.47 side.
                    // batchPM (Jack 2027-01-01 19:21 HST:
                    // 播放按钮还不是苹果音乐那个大小):
                    // Apple screenshots measured at 3x --
                    // play circle 216px = 72pt, sides
                    // 150px = 50pt, gap 69px = 23pt,
                    // triangle 79x88px = 26x29pt
                    // (icon 34). Play 72, sides 50, gap 23.
                    .font(.system(size: 34, weight: .semibold))
                    .offset(x: showsPause ? 0 : 2)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 72, height: 72)
                    // batchOW (Jack 2027-01-01 06:25 HST:
                    // 里面的箭头按钮是半透明的): Apple
                    // frame triangle (82,88,105) on the
                    // 254 white circle = black at ~0.67
                    // alpha / background showing through,
                    // not solid black. Sides already
                    // glass (translucent) per Apple frame.
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .frame(width: 72, height: 72)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .opacity(canPlay ? 1 : 0.4)
            .accessibilityLabel(L.string(showsPause ? "player.pause" : "player.play"))
            .animation(.easeInOut(duration: 0.2), value: showsPause)
        } else {
        Button { onPlay() } label: {
            Label(L.string(showsPause ? "player.pause" : "player.play"),
                  systemImage: showsPause ? "pause.fill" : "play.fill")
                .font(.headline)
                .frame(minWidth: 116, maxWidth: .infinity)
                .frame(height: 56)
                .foregroundStyle(colorScheme == .dark ? .black : .white)
                .background(colorScheme == .dark ? Color.white : Color.black, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canPlay)
        .opacity(canPlay ? 1 : 0.4)
        }
    }

    private var shuffleButton: some View {
        Button { onShuffle() } label: {
            Image(systemName: "shuffle")
                .font(.title2.weight(.semibold))
                .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                .glassSurface(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canShuffle)
        .opacity(canShuffle ? 1 : 0.4)
        .accessibilityLabel(L.string("collection.shuffle"))
        .accessibilityIdentifier("shuffle-play")
    }

    private func actionRow(
        horizontalPadding: CGFloat = 20
    ) -> some View {
        HStack(alignment: circularPlayButton ? .center : .bottom, spacing: circularPlayButton ? 23 : 12) {
            if shuffleFavoriteActions {
                shuffleButton
                playButton
                starButton
            } else {
                starButton
                leadingButton
                playButton
            Menu {
                more()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title2.weight(.semibold))
                    .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                    .glassSurface(.regular.interactive(), in: Circle())
                    .clipShape(Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(L.string("coda.moreActions"))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .frame(maxWidth: 328)
        .padding(.horizontal, horizontalPadding)
    }
}

private struct AlohaPluginSongListPage: View {
    let title: String
    let subtitle: String
    let coverURL: URL?
    let songs: [AlohaPluginSong]
    let isLoading: Bool
    let error: String?
    @ObservedObject var viewModel: AlohaViewModel
    let searchPlaceholderKey: String
    let current: AlohaCoverFlowShortcut
    var circularArtwork = false
    /// Detail identity for Coda's star / … menu / metadata
    /// (PlaylistDetailView / AlbumDetailView); nil on plain
    /// song lists, where the row is play + … only.
    var platform: AlohaScriptPlatform?
    var playlist: AlohaPluginPlaylist?
    var album: AlohaPluginAlbum?
    var artist: AlohaPluginArtist?
    var otherAlbums: [AlohaPluginAlbum] = []
    var artistAlbums: [AlohaPluginAlbum] = []
    var similarArtists: [AlohaPluginArtist] = []
    var reload: (() async -> Void)?
    /// Observed directly so a colour-theme change recolours
    /// this page at once (Jack 2026-12-13), like 音乐库.
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { immersive ? .primary : settingsStore.settings.themeAccent }
    /// Highlight positions keep the colour theme even in
    /// 沉浸 (Jack 2026-12-14: 应该高亮色的地方没有): Coda's
    /// accent is root tint (CodaApp.swift:23) plus explicit
    /// current-song/chart/retry accents (TrackList.swift:444,
    /// :469-495, Cards.swift:187); only the artwork canvas
    /// and primary elements stay primary in 沉浸.
    private var highlight: Color { settingsStore.settings.themeAccent }
    @State private var filter = ""
    /// 经典 picker (Yingxia MusicCollectionView.picker,
    /// MusicView.swift:1037): select songs together.
    @State private var picker = MusicSongPicker(.list)
    @State private var sortOrder: AlohaDetailSort = .addedNewestFirst
    @State private var showDescription = false
    /// 查看歌手 pushed from this page's … menu: a local
    /// destination on the detail page itself, so the
    /// artist page stacks on top of this album/playlist
    /// in whichever tab stack shows it and back returns
    /// here. The old row was a NavigationLink inside
    /// the auxiliary-bar toolbar Menu (Coda's row sits
    /// in its action-row Menu, AlbumDetailView.swift:
    /// 235-240; Aloha moved the menu to the toolbar,
    /// Jack 2026-12-24) and the link never pushed
    /// (Jack 2026-12-26). A name-only credit (no artist
    /// id) opens the host artist page by name, the
    /// song menu's fallback.
    @State private var menuArtistRoute: AlohaBrowseRoute?
    @State private var menuArtistName: String?
    @State private var subscribed: Bool?
    /// Which page/account `subscribed` belongs to, so a
    /// reload's saved-state pass cannot overwrite the state
    /// a star tap just set with the stale detail answer
    /// (Coda keeps `model.detail.subscribed` /
    /// `isSubscribed` as the page's own state,
    /// PlaylistDetailView.swift:436, AlbumDetailView.swift:291).
    @State private var subscribedIdentity: String?
    @State private var loadingSavedState = false
    /// 切换平台 preload (PlatformPages.prepare,
    /// PlatformPages.swift:72-80): the same album found on
    /// another browsing platform, by provider; providers
    /// that answered without it; the album identity the
    /// preload ran for; a provider being looked up again
    /// after a failed preload (PlatformPageMenu's
    /// 切换中… state, PlatformPageSwitching.swift:52).
    @State private var platformMatches: [String: AlohaPluginAlbum] = [:]
    @State private var platformMissing: Set<String> = []
    @State private var platformLookupIdentity: String?
    @State private var platformSwitching: String?
    /// Artist 切换平台 preload, same shape as the album's
    /// (PlatformPageMenu on the artist page,
    /// ArtistDetailView.swift:249-252).
    @State private var artistMatches: [String: AlohaPluginArtist] = [:]
    @State private var artistMissing: Set<String> = []
    @State private var artistLookupIdentity: String?
    @State private var artistSwitching: String?
    /// Coda ReplaceableDestination (PlatformPageSwitching
    /// .swift:16-27): a successful 切换平台 shows the same
    /// page on the other platform in place of this one,
    /// without a new history entry — back returns to the
    /// page before this artist/album, not to this platform.
    @State private var switchedRoute: AlohaBrowseRoute?
    @State private var saving = false
    @State private var renaming = false
    @State private var deleting = false
    @State private var confirmRemoveCache = false
    @ObservedObject private var downloadsStore: DownloadsStore
    @State private var caching = false
    @State private var actionError: String?
    @State private var showRename = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    init(title: String, subtitle: String, coverURL: URL?,
         songs: [AlohaPluginSong], isLoading: Bool, error: String?,
         viewModel: AlohaViewModel, searchPlaceholderKey: String,
         current: AlohaCoverFlowShortcut, circularArtwork: Bool = false,
         platform: AlohaScriptPlatform? = nil,
         playlist: AlohaPluginPlaylist? = nil,
         album: AlohaPluginAlbum? = nil,
         artist: AlohaPluginArtist? = nil,
         otherAlbums: [AlohaPluginAlbum] = [],
         artistAlbums: [AlohaPluginAlbum] = [],
         similarArtists: [AlohaPluginArtist] = [],
         reload: (() async -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.coverURL = coverURL
        self.songs = songs
        self.isLoading = isLoading
        self.error = error
        self.viewModel = viewModel
        self.searchPlaceholderKey = searchPlaceholderKey
        self.current = current
        self.circularArtwork = circularArtwork
        self.platform = platform
        self.playlist = playlist
        self.album = album
        self.artist = artist
        self.otherAlbums = otherAlbums
        self.artistAlbums = artistAlbums
        self.similarArtists = similarArtists
        self.reload = reload
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
        _downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
    }

    private var displayed: [AlohaPluginSong] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty ? songs : songs.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.artists.localizedCaseInsensitiveContains(query)
                || $0.album.localizedCaseInsensitiveContains(query)
        }
        return sortOrder.sorted(filtered)
    }

    /// AlbumDetailView.swift:139 metadata: "N 首歌曲 · 时长"
    /// (Formatters.longDuration, Models.swift:607-613).
    private var metadataText: String {
        // catalogText (ArtistDetailView.swift:216-223).
        if let artist {
            if artist.musicSize > 0, artist.albumSize > 0 {
                return String(format: L.string("coda.artist.catalogSongsAlbums"),
                              artist.musicSize, artist.albumSize)
            }
            if artist.musicSize > 0 {
                return String(format: L.string("coda.songCount"), artist.musicSize)
            }
            return String(format: L.string("coda.artist.hotSongCount"), songs.count)
        }
        let count = String(format: L.string("coda.songCount"), songs.count)
        if album != nil {
            let total = Int(songs.reduce(0) { $0 + $1.duration })
            guard total > 0 else { return count }
            let duration = total >= 3600
                ? String(format: L.string("coda.longDurationHours"),
                         total / 3600, (total % 3600) / 60)
                : String(format: L.string("coda.longDurationMinutes"), total / 60)
            var text = "\(count) · \(duration)"
            if let ms = album?.releaseDateMS, ms > 0 {
                let formatter = DateFormatter()
                formatter.dateStyle = .medium
                text += " · " + formatter.string(
                    from: Date(timeIntervalSince1970: Double(ms) / 1000))
            }
            return text
        }
        if let playCount = playlist?.data[AlohaPluginModels.playCountKey]?.int,
           playCount > 0 {
            // Formatters.playCount text (Models.swift:
            // 576-597), never the raw count through %d —
            // a chart past 2^31 plays overflowed to a
            // negative number (Jack 2026-12-16 screenshot).
            return count + " · " + String(
                format: L.string("coda.playCount"),
                AlohaPluginPlaylistCard.playCountText(playCount))
        }
        return count
    }

    /// 经典 album/playlist detail is Yingxia's page
    /// (Jack 2026-12-17); 沉浸 keeps Coda's. Artist and
    /// plain lists keep the Coda page in both styles.
    private var classicDetail: Bool { !immersive && (album != nil || playlist != nil) }

    /// batchNZ: Coda iPad split form, immersive
    /// pad idiom at wide width only
    /// (AlohaCodaIPadLayout). Live window width,
    /// never the stored pageWidth alone, so the
    /// first frame is already the split form.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: immersive,
            width: AlohaDetailPageWidth.safeWidth(fallback: pageWidth))
    }
    @Environment(\.alohaDetailSidebarLayout)
    private var sidebarLayout
    @Environment(\.alohaSplitColumns)
    private var splitColumns

    var body: some View {
        if let switchedRoute {
            AlohaBrowseDestination(route: switchedRoute, viewModel: viewModel)
                .id(switchedRoute)
        } else {
            pageBody
        }
    }

    private var pageBody: some View {
        Group {
            if classicDetail {
                classicPage
            } else if usesIPadSplit {
                // SongCollectionSplitPage wide form:
                // fixed left header column, right list
                // scrolls alone.
                AlohaCodaIPadSplitPage {
                    header
                } content: {
                    content
                }
            } else {
        // SongCollectionSplitPage phone: one scroll, VStack
        // spacing section=20, player clearance at the end.
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                    .padding(.bottom, artist != nil ? 8 : -8)
                content
            }
            // Content is exactly the scroll viewport wide,
            // pinned to the measured viewport (the
            // ScrollView's safe-area width below).
            // containerRelativeFrame measured the WINDOW,
            // and frame(maxWidth: .infinity) inside the
            // ScrollView did the same on Duo: the whole
            // page centred in the narrower viewport,
            // shifted left with an empty strip on the
            // right (Jack 2026-12-25 artist page). The
            // hero cover bleeds past this width to the
            // window edges by offset only, never by
            // layout width.
            .frame(width: AlohaDetailPageWidth.clamped(pageWidth),
                   alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Album/playlist search drawer: open scrolled
        // past the search row, pull down to reveal
        // (Jack 2026-12-25 20:30 HST video). Artist
        // and plain lists open at the top.
        .alohaDetailSearchDrawer(
            filter: $filter,
            // Split form searches from the sidebar
            // capsule (PlaylistHeader), no drawer.
            enabled: immersive && artist == nil && !usesIPadSplit)
        .scrollClipDisabled()
        // Column width from the window's bounds minus
        // its horizontal safe-area insets, never the
        // ScrollView geometry size (full window width
        // under the Duo rail — see AlohaDetailPageWidth).
        .onGeometryChange(for: CGFloat.self) {
            AlohaDetailPageWidth.safeWidth(fallback: $0.size.width)
        } action: { pageWidth = $0; refreshPageWidthSoon() }
        // Foreground return: re-read the width once the
        // scene is active again (insets restored), since
        // the ScrollView size alone may not change and
        // no geometry change would fire to correct a
        // transient snapshot width (Jack 2026-12-25).
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshPageWidthSoon()
            }
        }
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIDevice.orientationDidChangeNotification)) { _ in
            refreshPageWidthSoon()
        }
        .musicPickerBar(picker, tracks: songs.map(\.playlistTrack),
                        viewModel: viewModel, player: viewModel.player)
        .scrollDismissesKeyboard(.interactively)
        // No pull-to-refresh on artist/album/playlist
        // detail (Jack 2026-12-27); plain lists keep it.
        .alohaDetailRefreshable(
            enabled: !immersive && album == nil
                && playlist == nil
                && artist == nil) { await reload?() }
        .sheet(isPresented: $showDescription) { descriptionSheet }
        .alert(L.string("coda.renamePlaylist"), isPresented: $showRename) {
            TextField(L.string("coda.playlistName"), text: $renameText)
            Button(L.string("coda.save")) { renamePlaylist() }
            Button(L.string("coda.cancel"), role: .cancel) {}
        }
        // 沉浸 removal confirmation is Coda's
        // (DownloadedMusicView.swift:464-470, :516-521):
        // 要移除此专辑/歌单的所有下载吗？+ 其他歌单中的
        // 相同歌曲也会移除下载。+ 移除下载/取消. The
        // classic page keeps its cache wording untouched.
        .confirmationDialog(
            L.string(immersive ? downloadRemovalConfirmKey
                     : "downloads.removeFromCache"),
            isPresented: $confirmRemoveCache, titleVisibility: .visible) {
            Button(L.string(immersive ? "coda.menu.removeDownload"
                            : "downloads.removeFromCache"),
                   role: .destructive) { removeCache() }
            Button(L.string("coda.cancel"), role: .cancel) {}
        } message: {
            if immersive { Text(L.string("coda.menu.removeDownloadMessage")) }
        }
        .task(id: saveStateIdentity) { await loadSavedState() }
        // preparesPlatforms (PlatformPageSwitching.swift:
        // 72-78): find this album on the other platforms
        // once the page has stayed open a moment, so the
        // … menu already knows. 沉浸 only — the classic
        // menu has no 切换平台 item.
        .task(id: "\(immersive):\(platform?.provider ?? ""):\(album?.id ?? "")") {
            await preparePlatformMatches()
        }
        .task(id: "artist:\(immersive):\(platform?.provider ?? ""):\(artist?.id ?? "")") {
            await prepareArtistMatches()
        }
        .confirmationDialog(L.string("coda.deletePlaylistConfirm"),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L.string("coda.deletePlaylist"), role: .destructive) { deletePlaylist() }
            Button(L.string("coda.cancel"), role: .cancel) {}
        } message: { Text(L.string("coda.deletePlaylistMessage")) }
        .alert(L.string("coda.actionFailed"), isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button(L.string("coda.done")) { actionError = nil }
        } message: { Text(actionError ?? "") }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !immersive { ThemeBackdrop(settings: settingsStore.settings) }
        }
        // Jack 2026-12-26 17:31 HST: every immersive
        // page uses the Yingxia Discover cover form
        // (batchIG; batchIE/IF narrowing superseded).
        .alohaYingxiaDetailCover(
            coverURL: coverURL,
            motionQuery: immersive ? motionQuery : nil,
            pageWidth: AlohaDetailPageWidth.clamped(pageWidth),
            // iPad split: Coda ground is plain and
            // the dynamic cover lives in the
            // sidebar slot, no page backdrop.
            enabled: immersive && !usesIPadSplit,
            // batchOG: artist pages only lift
            // the inner wide cover (see
            // AlohaYingxiaDetailCover).
            artistWideCoverLift: artist != nil)
        .tint(highlight)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Album/playlist … menu in the native auxiliary
            // navigation bar (Jack 2026-12-24); artist and
            // plain lists keep it in the action row, and
            // the classic page keeps Yingxia's own buttons.
            if immersive {
                // Visible primary action, vertical-bar
                // preferred on Duo (iOS 27.1 axisBehavior):
                // .secondaryAction lives in the system
                // overflow menu by default, so a Menu there
                // became an overflow submenu row -- the
                // huge "more actions" pill needing a second
                // tap to expand (Jack 2026-12-25). Label is
                // Coda's icon-only form
                // (PlaylistDetailView.swift:384-397), words
                // only as the accessibility label, so the
                // menu opens straight on its items. Artist /
                // plain lists keep moreMenu in the action
                // row, classic keeps its own button.
                if #available(iOS 27.1, *) {
                    ToolbarItem(placement: .primaryAction) {
                        auxMoreMenu
                    }
                    .axisBehavior(.verticalPreferred)
                } else {
                    ToolbarItem(placement: .primaryAction) {
                        auxMoreMenu
                    }
                }
            }
        }
        .alohaPlayerInset(player: viewModel.player)
        .alohaPhoneCoverFlow(
            title: title,
            items: displayed.enumerated().map { index, song in
                AlohaCoverFlowItem(id: "\(index)-\(song.provider)-\(song.id)",
                                   coverURL: song.coverURL ?? coverURL,
                                   title: song.title, subtitle: song.artists)
            },
            isLoading: isLoading,
            settings: settingsStore.settings,
            player: viewModel.player, current: current,
            // AlbumDetailView.swift:58 / PlaylistDetailView
            // .swift:142 publish unconditionally (isDetail);
            // the aggregate song list publishes as a plain
            // page (AggregateHomeView.swift:600, source
            // .none). ArtistDetailView.swift has no
            // `phoneCoverFlow` at all and Page init returns
            // nil for it (PhoneCoverFlow.swift:157-176), so
            // the artist page publishes no row.
            isDetail: album != nil || playlist != nil,
            isSongList: true,
            allowsEmpty: album != nil || playlist != nil,
            hasRow: artist == nil,
            onPlay: { alohaPlayPluginSongs(displayed, at: $0, title: title, viewModel: viewModel) })
        .navigationDestination(isPresented: Binding(
            get: { menuArtistRoute != nil },
            set: { if !$0 { menuArtistRoute = nil } }
        )) {
            if let menuArtistRoute {
                AlohaBrowseDestination(route: menuArtistRoute,
                                       valuePushed: true,
                                       viewModel: viewModel)
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { menuArtistName != nil },
            set: { if !$0 { menuArtistName = nil } }
        )) {
            if let menuArtistName {
                MusicArtistView(name: menuArtistName, viewModel: viewModel)
            }
        }
    }

    /// The … menu's 查看歌手 identity: an album's
    /// credited artist (Coda AlbumDetailView.swift:
    /// 235-240); a playlist has no artist credit in
    /// Coda (PlaylistDetailView.swift:351-390) and its
    /// creator is a platform user, not an artist, so
    /// the row opens the first track's credited main
    /// artist (Jack 2026-12-26: 歌单页查看歌手有问题).
    /// No credit and no name: no row, never a dead one.
    private var menuArtist: (route: AlohaBrowseRoute?, name: String?)? {
        if let album, let platform {
            if let artistID = album.artistID, !artistID.isEmpty {
                return (.artist(
                    AlohaPluginArtist(id: artistID, name: album.artistName,
                                      coverURL: album.artistAvatarURL,
                                      provider: platform.provider),
                    provider: platform.provider), nil)
            }
            let name = album.artistName.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : (nil, name)
        }
        if playlist != nil, let platform, let first = songs.first {
            let credit = (first.data[AlohaPluginModels.artistsKey]?.array ?? [])
                .first { !($0["id"]?.string ?? "").isEmpty }
            if let credit, let id = credit["id"]?.string {
                return (.artist(
                    AlohaPluginArtist(
                        id: id,
                        name: credit["name"]?.string ?? first.artists,
                        coverURL: nil, provider: platform.provider),
                    provider: platform.provider), nil)
            }
            let name = first.artists.components(separatedBy: " / ")
                .first?.trimmingCharacters(in: .whitespaces) ?? ""
            return name.isEmpty ? nil : (nil, name)
        }
        return nil
    }

    @ViewBuilder
    private var viewArtistMenuItem: some View {
        if let menuArtist {
            Button {
                menuArtistRoute = menuArtist.route
                menuArtistName = menuArtist.name
            } label: {
                Label(L.string("coda.viewArtist"), menuIcon: "person.fill")
            }
        }
    }


    // MARK: 经典 Yingxia detail (MusicCollectionView,
    // MusicView.swift:1029-1145): ScrollView + LazyVStack
    // spacing rowSpacing=2, pageContainer padding 16 /
    // maxWidth 1240, header VStack spacing 18 (150 cover
    // r18, kind word caption semibold accent, title
    // title2 bold 2 lines, details subheadline secondary
    // 3 lines, gap 19.6, text spacing 8), button row
    // spacing 10 fixedSize: Play prominent / Shuffle /
    // Download iconOnly / Like heart iconOnly / Select
    // iconOnly; numbered MusicTrackRow rows; loading
    // bare spinner padding vertical 60. The … menu stays
    // as a trailing iconOnly glass button for platform
    // functions Yingxia's host page has no element for
    // (简介/重命名/删除/心动/排序) — stated gap.
    private var classicDetails: String {
        var parts: [String] = []
        if !subtitle.isEmpty { parts.append(AlohaContentText.display(subtitle)) }
        let count = playlist?.trackCount ?? album?.trackCount ?? (songs.isEmpty ? nil : songs.count)
        if let count { parts.append(String(format: L.string("home.tracksCount"), count)) }
        if let ms = album?.releaseDateMS, ms > 0 {
            parts.append(String(Calendar.current.component(
                .year, from: Date(timeIntervalSince1970: Double(ms) / 1000))))
        }
        if let platform { parts.append(platform.descriptor.name) }
        return parts.joined(separator: " · ")
    }

    private var classicPage: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 19.6) {
                        Group {
                            if let coverURL {
                                CachedCoverImage(url: coverURL) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: { artworkPlaceholder }
                            } else { artworkPlaceholder }
                        }
                        .frame(width: 150, height: 150)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L.string(album != nil ? "collection.album" : "collection.playlist"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(highlight)
                            Text(AlohaContentText.display(title))
                                .font(.title2.bold()).lineLimit(2)
                            Text(classicDetails)
                                .font(.subheadline).foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    HStack(spacing: 10) {
                        Button {
                            alohaPlayPluginSongs(songs, at: 0, title: title, viewModel: viewModel)
                        } label: {
                            ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                        }
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: highlight))
                        Button {
                            alohaPlayPluginSongs(songs.shuffled(), at: 0, title: title, viewModel: viewModel)
                        } label: {
                            ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                        }
                        .buttonStyle(GlassButtonStyle())
                        Button { downloadAction() } label: {
                            Label(L.string(downloadItem.labelKey), systemImage: downloadItem.icon)
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(downloadItem.disabled)
                        .accessibilityLabel(L.string(downloadItem.labelKey))
                        Button { toggleSaved() } label: {
                            Label(L.string(isSaved ? "favorites.unlike" : "favorites.like"),
                                  systemImage: isSaved ? "heart.fill" : "heart")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(!canSave || saving)
                        .accessibilityLabel(L.string(isSaved ? "favorites.unlike" : "favorites.like"))
                        if !picker.active {
                            MusicSelectButton(picker: picker)
                                .labelStyle(.iconOnly)
                                .buttonStyle(GlassButtonStyle())
                                .accessibilityLabel(L.string("picker.select"))
                        }
                        classicMoreMenu
                    }
                    .fixedSize()
                    .disabled(songs.isEmpty && !picker.active)
                }
                .padding(.bottom, 24)
                if isLoading, songs.isEmpty {
                    AlohaLoadingMark(size: 28).frame(maxWidth: .infinity).padding(.vertical, 60)
                } else if songs.isEmpty, let error {
                    AlohaExploreErrorState(message: error, accent: highlight) {
                        Task { await reload?() }
                    }
                    .frame(minHeight: 300)
                } else if songs.isEmpty {
                    AlohaExploreEmptyState(icon: "music.note.list",
                                           title: L.string("coda.noSongs"))
                        .frame(minHeight: 300)
                } else {
                    ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                        MusicTrackRow(track: song.playlistTrack, viewModel: viewModel,
                                      index: index, picker: picker,
                                      pickable: songs.map(\.playlistTrack),
                                      menuContent: AnyView(rowMenu(song, index: index))) {
                            alohaPlayPluginSongs(songs, at: index, title: title, viewModel: viewModel)
                        }
                    }
                }
                if !otherAlbums.isEmpty, let platform {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(L.string("coda.otherAlbums"))
                            .font(.title2.weight(.semibold)).padding(.top, 12)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 16) {
                                ForEach(otherAlbums) { other in
                                    NavigationLink(value: AlohaBrowseRoute.album(
                                        other, provider: platform.provider, current: current)) {
                                        AlohaPluginPlaylistCard(
                                            playlist: AlohaPluginPlaylist(
                                                id: other.id, title: other.title, coverURL: other.coverURL,
                                                trackCount: other.trackCount ?? 0, ownerID: nil,
                                                isOwned: nil, isSubscribed: nil, data: [:],
                                                provider: other.provider),
                                            width: 148, reservesTitleSpace: false,
                                            placeholderAccent: highlight, zoomID: AlohaCoverZoomID.album(provider: platform.provider, id: other.id), zoomNamespace: viewModel.player.zoomNamespace)
                                    }
                                    .buttonStyle(.plain)
                                    .alohaSongMenu(spec: AlohaCollectionCardMenu.albumSpec(
                                        other, platform: platform, viewModel: viewModel,
                                        current: current)) {
                                        viewModel.browseDestination = .album(
                                            other, provider: platform.provider, current: current)
                                    }
                                }
                            }
                        }
                        .scrollClipDisabled()
                        .alohaDuoFullBleedHorizontal()
                    }
                }
            }
            .padding(16)
            // Pinned to the measured scroll viewport
            // (capped at Yingxia's 1240), same as the
            // immersive page above: maxWidth alone took
            // the window width on Duo and shifted the
            // column left (Jack 2026-12-25).
            .frame(width: min(AlohaDetailPageWidth.clamped(pageWidth), 1240))
            .frame(maxWidth: .infinity,
                   alignment: pageWidth > 1240 ? .center : .leading)
        }
        // Column width from the window's bounds minus
        // its horizontal safe-area insets, never the
        // ScrollView geometry size (full window width
        // under the Duo rail — see AlohaDetailPageWidth).
        .onGeometryChange(for: CGFloat.self) {
            AlohaDetailPageWidth.safeWidth(fallback: $0.size.width)
        } action: { pageWidth = $0; refreshPageWidthSoon() }
        // Foreground return: re-read the width once the
        // scene is active again (insets restored), since
        // the ScrollView size alone may not change and
        // no geometry change would fire to correct a
        // transient snapshot width (Jack 2026-12-25).
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshPageWidthSoon()
            }
        }
        // No pull-to-refresh on album/playlist detail
        // (Jack 2026-12-27).
    }

    /// Platform … functions in classic dress: same menu
    /// items as Coda's, Yingxia iconOnly glass button.
    private var classicMoreMenu: some View {
        Menu {
            viewArtistMenuItem
            if let descriptionText,
               !descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { showDescription = true } label: {
                    Label(L.string(album != nil ? "coda.albumDescription"
                                   : "coda.playlistDescription"),
                          menuIcon: "text.alignleft")
                }
            }
            if isLikedPlaylist, let platform,
               platform.descriptor.supports("intelligenceList") {
                Button { startHeartbeat() } label: {
                    Label(L.string("coda.heartbeat"), menuIcon: "waveform.path.ecg")
                }
                .disabled(songs.isEmpty)
            }
            if isOwnPlaylist, !isLikedPlaylist, let platform,
               platform.descriptor.renamesPlaylists {
                Button(L.string("coda.renamePlaylist")) {
                    renameText = title
                    showRename = true
                }
                .disabled(renaming || deleting)
            }
            if isOwnPlaylist, !isLikedPlaylist, let platform,
               platform.descriptor.supports("playlistDeletion") {
                Button(L.string("coda.deletePlaylist"), role: .destructive) {
                    confirmDelete = true
                }
                .disabled(deleting)
            }
        } label: {
            Label(L.string("coda.moreActions"), systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .buttonStyle(GlassButtonStyle())
        .accessibilityLabel(L.string("coda.moreActions"))
    }

    /// PlaylistHeader phone (PlaylistDetailHero.swift:
    /// 44-62): search capsule inset 20 / top small=8, hero
    /// below. The hero artwork is Apple Music's motion
    /// artwork, extracted Coda's way (Jack 2026-12-25).
    @ViewBuilder private var header: some View {
        if let sidebarLayout {
            sidebarHeader(sidebarLayout)
        } else {
        // Search capsule in the scroll content above
        // the hero (PlaylistDetailHero.swift:47-65).
        // Album/playlist: the Apple Music drawer —
        // page opens scrolled past the row, cover
        // top shifted up hiding it, pulling down
        // moves the whole content down to reveal it
        // above the cover (Jack 2026-12-25 20:30 HST
        // video; AlohaDetailSearchDrawer on the
        // page's ScrollView). Plain lists keep the
        // row always visible; the artist page has
        // no search bar at the top, not even
        // pull-down (Jack 2026-12-25 15:43 HST).
        VStack(spacing: 0) {
            if !immersive, artist == nil, album == nil, playlist == nil {
                AlohaVideoSearchCapsule(
                    text: $filter, focused: $searchFocused,
                    disabled: isLoading,
                    placeholderKey: "coda.searchInList",
                    accent: settingsStore.settings.themeAccent)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 12)
            }
            hero
        }
        }
        // System search drawer, same recording form
        // as AlohaCodaCollectionHeader: hidden in
        // the page top segment on entry, pull down
        // reveals it above the cover, stays, scroll
        // up hides back. Artist/plain list: none.
        // Search drawer mounts on the page root
        // (alohaDetailSearchDrawer), never here in
        // the scroll content (batchJT).
    }

    /// This page's Apple Music motion artwork query:
    /// album through its first song (Coda matcher),
    /// playlist / artist by their own Apple page.
    /// Album/playlist wait for the songs (batchJL,
    /// Jack 2026-12-27: 推荐页推荐专辑/歌单没用动态
    /// 封面风格): the query used to fire on entry
    /// with the album title as its own track (and a
    /// playlist by title alone), the miss was
    /// negative-cached under the same collection
    /// key, and the real first-song query arriving
    /// with the detail load was served that cached
    /// miss for a day -- recommend shelves push
    /// these pages cold, so they never got the
    /// dynamic cover the singer/host pages have.
    /// The playlist query also carries its first
    /// song, so a plugin playlist with no exact
    /// Apple namesake falls back to that song's
    /// album motion cover (store side).
    private var motionQuery: AlohaDetailMotionQuery? {
        // Every kind carries the page's songs
        // (batchMY, Jack 2026-12-30 02:38 HST:
        // YouTube 插件歌手/专辑/歌单页动态封面
        // 不显示，设置开关写的就是三页统一):
        // a YouTube artist channel name or
        // playlist title rarely equals an
        // Apple namesake exactly, so the
        // store falls back to matching the
        // page's songs -- first song first,
        // then the next four, so one unmatched
        // title cannot leave the page still.
        // The artist query used to carry no
        // song at all, which is why YouTube
        // artist pages never got the cover
        // the other pages have.
        func track(_ song: AlohaPluginSong,
                   albumName: String?) -> PlaylistTrack {
            PlaylistTrack(
                videoId: "motion-cover",
                title: song.title,
                artist: song.artists.isEmpty
                    ? subtitle : song.artists,
                durationSeconds: song.duration > 0
                    ? song.duration : nil,
                coverURLString: nil, source: nil,
                album: albumName)
        }
        func fallbacks(albumName: String?) -> [PlaylistTrack] {
            songs.dropFirst().prefix(4).map {
                track($0, albumName: albumName
                    ?? ($0.album.isEmpty ? nil : $0.album))
            }
        }
        if album != nil {
            guard let first = songs.first else { return nil }
            return AlohaDetailMotionQuery(
                kind: .album, title: title,
                track: track(first, albumName: title),
                fallbackTracks: fallbacks(albumName: title))
        }
        if playlist != nil {
            guard let first = songs.first else { return nil }
            return AlohaDetailMotionQuery(
                kind: .playlist, title: title,
                track: track(first, albumName: first.album.isEmpty
                    ? nil : first.album),
                fallbackTracks: fallbacks(albumName: nil))
        }
        if artist != nil {
            guard let first = songs.first else {
                return AlohaDetailMotionQuery(kind: .artist, title: title)
            }
            return AlohaDetailMotionQuery(
                kind: .artist, title: title,
                track: track(first, albumName: first.album.isEmpty
                    ? nil : first.album),
                fallbackTracks: fallbacks(albumName: nil))
        }
        // Plain song shelves （新歌速递/为你推荐， Jack
        // 2026-12-27): same cover framework as
        // album/playlist -- playlist-kind query
        // carrying the first song, so the backdrop
        // gets the dynamic cover (first-song album
        // fallback in the store) instead of a
        // still-only page.
        guard let first = songs.first else { return nil }
        return AlohaDetailMotionQuery(
            kind: .playlist, title: title,
            track: track(first, albumName: first.album.isEmpty
                ? nil : first.album),
            fallbackTracks: fallbacks(albumName: nil))
    }

    /// PlaylistDetailHero phoneHero (:287-388): artwork
    /// min(width*0.68, 300) r12 shadow black 0.18/r18/y10,
    /// title detailTitle (title2 bold) centred 2 lines at
    /// top page=24, avatar 24 + subtitle subheadline at
    /// top small=8, metadata subheadline medium secondary
    /// at top small=8, actions at top component=16; hero
    /// top section=20, bottom 0 in the header.
    private var hero: some View {
        let size = min(AlohaDetailPageWidth.clamped(pageWidth) * 0.68, 300)
        let width = AlohaDetailPageWidth.clamped(pageWidth)
        return Group {
            if immersive {
                // Yingxia Discover work-detail cover:
                // independent background layer
                // (alohaYingxiaDetailCover on the page),
                // content placeholder 0.95 x width
                // (wide 0.25) then identity, every
                // immersive page (Jack 2026-12-26
                // 17:31 HST, batchIG).
                VStack(spacing: 0) {
                    AlohaDetailCoverPlaceholder(width: width)
                    identityBlock()
                }
            } else {
                // Default follows Yingxia: artist header
                // 96pt circle photo (App/MusicView.swift:
                // 981-1009), plain list 150pt cover r18
                // (collection header :1113-1145), title
                // beside the cover, no motion artwork.
                HStack(alignment: .center, spacing: 19.6) {
                    Group {
                        if let coverURL {
                            CachedCoverImage(url: coverURL) { image in image.resizable().scaledToFill() }
                                placeholder: { artworkPlaceholder }
                        } else { artworkPlaceholder }
                    }
                    .frame(width: artist != nil ? 96 : 150,
                           height: artist != nil ? 96 : 150)
                    .clipped()
                    .clipShape(artist != nil
                        ? AnyShape(Circle())
                        : AnyShape(RoundedRectangle(cornerRadius: 18)))
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AlohaContentText.display(title))
                            .font(.title2.bold()).lineLimit(2)
                        Text(AlohaContentText.display(subtitle))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(metadataText)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func identityBlock(
        titleTop: CGFloat = 24,
        metadataTop: CGFloat = 8,
        actionsTop: CGFloat = 16,
        actionsHorizontalPadding: CGFloat = 20
    ) -> some View {
            Text(AlohaContentText.display(title))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, titleTop)
                .padding(.horizontal, 20)

            HStack(spacing: 8) {
                if artist == nil {
                Group {
                    if let avatarURL {
                        CachedCoverImage(url: avatarURL) { image in image.resizable().scaledToFill() }
                            placeholder: { avatarPlaceholder }
                    } else {
                        avatarPlaceholder
                    }
                }
                .frame(width: 24, height: 24)
                .clipShape(Circle())
                .accessibilityHidden(true)
                }
                Text(AlohaContentText.display(subtitle))
                    .font(.subheadline)
                    .lineLimit(1)
            }
            .padding(.top, 8)
            .padding(.horizontal, 20)

            Text(metadataText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, metadataTop)
                .padding(.horizontal, 20)

        actionRow(horizontalPadding: actionsHorizontalPadding)
            .padding(.top, actionsTop)

    }

    /// SplitDetailSidebarHeader
    /// (PlaylistDetailHero.swift:82-215) for the
    /// plugin detail page: search pinned at top
    /// except on the artist page (PlaylistHeader
    /// vs PlaylistDetailHero), cover/title/
    /// subtitle/metadata/actions centred
    /// vertically, leading 24 / trailing 16,
    /// cover r16 shadow black 0.16/r18/y10.
    /// Dynamic cover in the cover slot (batchNZ).
    private func sidebarHeader(
        _ layout: AlohaDetailSidebarLayout
    ) -> some View {
        let short = layout.availableHeight < 480
        let cover = AlohaCodaIPadLayout.coverSize(
            layout: layout, hasSearch: artist == nil)
        return VStack(spacing: 0) {
            if artist == nil {
                AlohaVideoSearchCapsule(
                    text: $filter, focused: $searchFocused,
                    disabled: isLoading,
                    placeholderKey: searchPlaceholderKey,
                    accent: accent, height: 44)
                    .padding(.top, 8)
            }
            Spacer(minLength: 12)
            VStack(spacing: 0) {
                Group {
                    if let motionQuery {
                        AlohaDetailMotionArtwork(
                            query: motionQuery, coverURL: coverURL,
                            pageWidth: cover, sidebarSlot: true) {
                            EmptyView()
                        }
                    } else if let coverURL {
                        CachedCoverImage(url: coverURL) {
                            $0.resizable().scaledToFill()
                        } placeholder: { artworkPlaceholder }
                    } else {
                        artworkPlaceholder
                    }
                }
                .frame(width: cover, height: cover)
                .clipped()
                .clipShape(RoundedRectangle(
                    cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.16),
                        radius: 18, y: 10)
                .accessibilityHidden(true)
                identityBlock(
                    titleTop: short ? 12 : 16,
                    metadataTop: 4,
                    actionsTop: short ? 16 : 24,
                    actionsHorizontalPadding: 0)
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 12)
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .top)
        .foregroundStyle(.primary)
    }

    /// Page width for the hero artwork (PlaylistDetailHero
    /// measures its own width, :359-367).
    @State private var pageWidth: CGFloat = 393
    @State private var pageWidthRefreshToken = 0

    /// Rotation/fold: the geometry change fires while
    /// the window bounds/insets can still be the old
    /// orientation's, and once they settle no further
    /// geometry change comes -- the stored width (and
    /// the render-time clamp, which only re-reads the
    /// window when the body re-runs) stayed at the
    /// pre-rotation value, content overflowing both
    /// edges until switching pages forced a re-render
    /// (Jack 2026-12-25 22:24 HST). Same settle shape
    /// as AlohaLandscapeState.refreshSoon
    /// (AlohaCoverFlow.swift): re-read now, next turn,
    /// and after the rotation would have finished;
    /// each assignment re-runs the body so the clamp
    /// sees the settled window.
    private func refreshPageWidthSoon() {
        pageWidth = AlohaDetailPageWidth.safeWidth(fallback: pageWidth)
        pageWidthRefreshToken += 1
        let token = pageWidthRefreshToken
        for delay in [0.05, 0.45, 0.9] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard pageWidthRefreshToken == token else { return }
                pageWidth = AlohaDetailPageWidth.safeWidth(fallback: pageWidth)
            }
        }
    }

    private var artworkPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            Image(systemName: "music.note.list").font(.title).foregroundStyle(.secondary)
        }
    }

    private var avatarPlaceholder: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable()
            .foregroundStyle(.secondary)
    }

    /// Creator / artist avatar (PlaylistDetailHero.swift:
    /// 319-333): playlist creatorAvatar, album artist credit.
    private var avatarURL: URL? {
        if let text = playlist?.data[AlohaPluginModels.creatorAvatarKey]?.string {
            return URL(string: text)
        }
        return album?.artistAvatarURL
    }

    private var descriptionText: String? {
        playlist?.description ?? album?.description ?? artist?.description
    }

    private var isOwnPlaylist: Bool {
        if playlist?.isOwned == true { return true }
        guard let platform, platform.isSignedIn,
              let owner = playlist?.ownerID, !owner.isEmpty else { return false }
        return owner == platform.activeUserID
    }
    private var isLikedPlaylist: Bool { playlist?.data[AlohaPluginModels.likedKey]?.bool == true }

    /// Coda canSubscribe (PlaylistDetailView.swift:421-424,
    /// ScriptPlatform+Capabilities.swift:548-553): charts,
    /// radios and generated lists (_kind), fixed lists
    /// (_fixed / subscribable:false), 「我喜欢」 and the
    /// account's own lists cannot be saved — the star
    /// stays visible but disabled there.
    private var canSubscribePlaylist: Bool {
        guard let platform, let playlist, platform.isSignedIn, !isOwnPlaylist,
              platform.descriptor.supports("playlistSubscriptions") else { return false }
        if playlist.data[AlohaPluginModels.kindKey] != nil { return false }
        if playlist.data[AlohaPluginModels.fixedKey]?.bool == true { return false }
        if isLikedPlaylist { return false }
        if let owner = playlist.ownerID, !owner.isEmpty,
           owner == platform.activeUserID { return false }
        return true
    }

    /// Coda's canSave per kind, no more and no less:
    /// playlist canSubscribe (PlaylistDetailView.swift:
    /// 421-424, above), album collectionAlbums + signed
    /// in + not loading (AlbumDetailView.swift:225),
    /// artist collectionArtists + signed in + follow
    /// state loaded (ArtistDetailView.swift:237). Coda
    /// does not also gate on the subscribe mutation
    /// existing — a plugin that lists saved albums but
    /// cannot save answers the tap with its error toast.
    private var canPluginSave: Bool {
        guard let platform, platform.isSignedIn else { return false }
        if playlist != nil { return canSubscribePlaylist }
        if album != nil {
            return platform.descriptor.supports("collectionAlbums") && !isLoading
        }
        if artist != nil {
            return platform.descriptor.supports("collectionArtists")
                && !loadingSavedState
        }
        return false
    }

    /// isSaved per kind: playlist subscribed or own
    /// (PlaylistDetailView.swift:337 — own shows the
    /// checkmark), album/artist the loaded saved/followed
    /// state (AlbumDetailView.swift:225,
    /// ArtistDetailView.swift:236).
    private var isSaved: Bool {
        if playlist != nil {
            return (localSubscribed ?? playlist?.isSubscribed ?? false) || isOwnPlaylist
        }
        return localSubscribed ?? false
    }

    /// The star state this page itself set or loaded, only
    /// while it still belongs to this page and account.
    private var localSubscribed: Bool? {
        subscribedIdentity == savedStateIdentity ? subscribed : nil
    }

    private var savedStateIdentity: String {
        let kind = playlist != nil ? "playlist" : album != nil ? "album" : artist != nil ? "artist" : "list"
        let id = playlist?.id ?? album?.id ?? artist?.id ?? title
        return "\(platform?.provider ?? ""):\(kind):\(id):\(platform?.isSignedIn == true)"
    }

    private var canSave: Bool {
        canPluginSave && (artist != nil || !isLoading)
    }

    private var saveStateIdentity: String {
        let kind = playlist != nil ? "playlist" : album != nil ? "album" : artist != nil ? "artist" : "list"
        let id = playlist?.id ?? album?.id ?? artist?.id ?? title
        return "\(platform?.provider ?? ""):\(kind):\(id):\(platform?.isSignedIn == true):\(isLoading)"
    }

    /// Dynamic saved/followed detection. Playlist state
    /// rides the detail answer, so it just resets to it;
    /// album/artist ask the plugin (isAlbumSubscribed /
    /// isArtistFollowed where offered, else the saved /
    /// followed list), signed in only
    /// (AlbumDetailView.swift:182-196,
    /// ArtistDetailView.swift:163-176).
    private func loadSavedState() async {
        let identity = savedStateIdentity
        // A state the star tap (or an earlier pass for this
        // same page and account) already settled stands:
        // Coda's toggle writes the page's own state and
        // only refreshes the library behind it
        // (PlaylistDetailView.swift:436-437,
        // AlbumDetailView.swift:291-293), so a reload pass
        // must not flip the star back to the stale detail
        // answer. A different page or account starts over.
        if subscribedIdentity == identity, subscribed != nil { return }
        subscribed = nil
        subscribedIdentity = identity
        guard let platform, platform.isSignedIn else { return }
        if playlist != nil { return }
        loadingSavedState = true
        defer { loadingSavedState = false }
        if let album, platform.descriptor.supports("collectionAlbums") {
            if let saved = try? await platform.userAlbums() {
                subscribed = saved.contains { $0.id == album.id }
            }
            if platform.has("mutations@1", "isAlbumSubscribed"),
               let value = try? await platform.call(
                   "mutations@1", "isAlbumSubscribed", AlohaPluginModels.json(album)),
               let dynamic = value.bool {
                subscribed = dynamic
            }
        } else if let artist, platform.descriptor.supports("collectionArtists") {
            if platform.has("mutations@1", "isArtistFollowed"),
               let value = try? await platform.call(
                   "mutations@1", "isArtistFollowed", AlohaPluginModels.json(artist)),
               let dynamic = value.bool {
                subscribed = dynamic
            } else if let followed = try? await platform.userArtists() {
                subscribed = followed.contains { $0.id == artist.id }
            }
        }
        // Nothing answered: leave the state unset (star
        // unselected) rather than recording a guess, and
        // let a later pass ask again.
        if subscribed == nil { subscribedIdentity = nil }
    }

    /// PlaylistPrimaryActions (PlaylistDetailHero.swift:
    /// 436-517) sizes: 56 glass circles, play capsule
    /// minWidth 116 / height 56 black-white, spacing
    /// control=12, row maxWidth 328, inset 20. Album /
    /// playlist order is Jack's (2026-12-24): shuffle
    /// left, favourite right, … in the auxiliary bar.
    /// Artist / plain lists keep Coda's star / play / ….
    @ViewBuilder private var starButton: some View {
        if playlist != nil || album != nil || artist != nil {
            Button { toggleSaved() } label: {
                // CollectionStarIcon (Components.swift:
                // 485-499): checkmark when selected, else
                // the CollectionStar asset at 24; loaded
                // from the owning bundle (KubaiIcons.swift:
                // 79-86) so the plugin framework renders.
                Group {
                    if isSaved {
                        Image(systemName: "checkmark")
                    } else {
                        IconStyle.image("CollectionStar")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 24, height: 24)
                    }
                }
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(isSaved ? accent : Color.primary)
                    .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                    .glassSurface(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            // Disabled is disabled only — Coda dims
            // nothing here (PlaylistDetailHero.swift:
            // 477); the star stays full-strength on
            // own / chart / signed-out pages.
            .disabled(!canSave || saving)
            .accessibilityLabel(L.string(
                artist != nil
                    ? (isSaved ? "coda.unfollowArtist" : "coda.followArtist")
                    : album != nil
                    ? (isSaved ? "coda.unfavoriteAlbum" : "coda.favoriteAlbum")
                    : (isSaved ? "coda.unfavoritePlaylist" : "coda.favoritePlaylist")))
            .accessibilityIdentifier(
                artist != nil ? "artistFollow"
                    : album != nil ? "albumSubscribe" : "playlistSubscribe")
        }
    }

    /// batchOS: same Apple circular play form as
    /// AlohaCodaCollectionHeader, plugin artist page.
    /// batchOX (Jack 2027-01-01 06:27 HST): phone
    /// idiom both Duo displays; iPad / default keep
    /// the capsule.
    private var circularPlayButton: Bool {
        artist != nil && immersive && !usesIPadSplit
            && UIDevice.current.userInterfaceIdiom == .phone
    }

    @ViewBuilder private var playButton: some View {
        if circularPlayButton {
            Button {
                if isThisListQueue {
                    viewModel.player.togglePlayPause()
                } else {
                    alohaPlayPluginSongs(displayed, at: 0, title: title, viewModel: viewModel)
                }
            } label: {
                // batchOY: solid circle, transparent
                // knockout triangle (destinationOut).
                ZStack {
                    // batchPA (Jack 2027-01-01 14:32 HST:
                    // 播放按钮是白色，不是黑色):
                    // circle always solid white, dark
                    // and light; triangle knockout.
                    Circle()
                        .fill(Color.white)
                    Image(systemName: showsPause ? "pause.fill" : "play.fill")
                    // batchOV (Jack 2027-01-01 06:20 HST:
                    // 播放圆钮也不是苹果音乐那个一样):
                    // Apple frame measured play:side =
                    // 110:73 = 1.5, gap ~0.47 side.
                    // batchPM (Jack 2027-01-01 19:21 HST:
                    // 播放按钮还不是苹果音乐那个大小):
                    // Apple screenshots measured at 3x --
                    // play circle 216px = 72pt, sides
                    // 150px = 50pt, gap 69px = 23pt,
                    // triangle 79x88px = 26x29pt
                    // (icon 34). Play 72, sides 50, gap 23.
                    .font(.system(size: 34, weight: .semibold))
                    .offset(x: showsPause ? 0 : 2)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 72, height: 72)
                    // batchOW (Jack 2027-01-01 06:25 HST:
                    // 里面的箭头按钮是半透明的): Apple
                    // frame triangle (82,88,105) on the
                    // 254 white circle = black at ~0.67
                    // alpha / background showing through,
                    // not solid black. Sides already
                    // glass (translucent) per Apple frame.
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .frame(width: 72, height: 72)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(displayed.isEmpty)
            .opacity(displayed.isEmpty ? 0.4 : 1)
            .accessibilityLabel(L.string(showsPause ? "player.pause" : "player.play"))
            .animation(.easeInOut(duration: 0.2), value: showsPause)
        } else {
        Button {
            if isThisListQueue {
                viewModel.player.togglePlayPause()
            } else {
                alohaPlayPluginSongs(displayed, at: 0, title: title, viewModel: viewModel)
            }
        } label: {
            Label(L.string(showsPause ? "player.pause" : "player.play"),
                  systemImage: showsPause ? "pause.fill" : "play.fill")
                .font(.headline)
                .frame(minWidth: 116, maxWidth: .infinity)
                .frame(height: 56)
                .foregroundStyle(colorScheme == .dark ? .black : .white)
                .background(colorScheme == .dark ? Color.white : Color.black, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(displayed.isEmpty)
        .opacity(displayed.isEmpty ? 0.4 : 1)
        }
    }

    private var shuffleButton: some View {
        Button {
            alohaPlayPluginSongs(displayed.shuffled(), at: 0,
                                 title: title, viewModel: viewModel)
        } label: {
            Image(systemName: "shuffle")
                .font(.title2.weight(.semibold))
                .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                .glassSurface(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(displayed.isEmpty)
        .opacity(displayed.isEmpty ? 0.4 : 1)
        .accessibilityLabel(L.string("collection.shuffle"))
        .accessibilityIdentifier("shuffle-play")
    }

    private func actionRow(
        horizontalPadding: CGFloat = 20
    ) -> some View {
        HStack(alignment: circularPlayButton ? .center : .bottom, spacing: circularPlayButton ? 23 : 12) {
            if album != nil || playlist != nil {
                shuffleButton
                playButton
                starButton
            } else {
                starButton
                playButton
                moreMenu
            }
        }
        // Coda PlaylistPrimaryActions puts .buttonStyle(.plain)
        // on the whole row (PlaylistDetailHero.swift:512); without
        // it the … Menu keeps the default style and its pressed
        // highlight is a square over the glass circle.
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .frame(maxWidth: 328)
        .padding(.horizontal, horizontalPadding)
    }

    /// Coda's … menu: album (AlbumDetailView.swift:235-251)
    /// 查看歌手 / 专辑简介 / 切换平台 / 下载； playlist
    /// (PlaylistDetailView.swift:351-390) 歌单简介 / 心动 /
    /// 重命名歌单 / 删除歌单 / 排序方式 / 下载. Items with
    /// no data behind them are omitted, never dead.
    /// Queue is this album/playlist (沉浸 only; artist page
    /// keeps plain Play).
    private var isThisListQueue: Bool {
        (album != nil || playlist != nil)
            && viewModel.player.isCurrentQueue(
                trackIDs: displayed.map { $0.playlistTrack.videoId })
    }
    private var showsPause: Bool {
        isThisListQueue && viewModel.player.isPlaying
    }

    @ViewBuilder
    private var moreMenuItems: some View {
            viewArtistMenuItem
            if let descriptionText,
               !descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               artist == nil {
                Button { showDescription = true } label: {
                    Label(L.string(album != nil ? "coda.albumDescription"
                                   : "coda.playlistDescription"),
                          menuIcon: "text.alignleft")
                }
            }
            if album != nil {
                platformSwitchMenu
            }
            if artist != nil {
                artistSwitchMenu
            }
            if isLikedPlaylist, let platform,
               platform.descriptor.supports("intelligenceList") {
                Button { startHeartbeat() } label: {
                    Label(L.string("coda.heartbeat"), menuIcon: "waveform.path.ecg")
                }
                .disabled(displayed.isEmpty)
            }
            if isOwnPlaylist, !isLikedPlaylist, let platform,
               platform.descriptor.renamesPlaylists {
                Button(L.string("coda.renamePlaylist")) {
                    renameText = title
                    showRename = true
                }
                .disabled(renaming || deleting)
            }
            if isOwnPlaylist, !isLikedPlaylist, let platform,
               platform.descriptor.supports("playlistDeletion") {
                Button(L.string("coda.deletePlaylist"), role: .destructive) {
                    confirmDelete = true
                }
                .disabled(deleting)
            }
            if album == nil, artist == nil {
                Menu {
                    Picker(L.string("coda.sort"), selection: $sortOrder) {
                        ForEach(AlohaDetailSort.allCases, id: \.self) { order in
                            Text(L.string(order.labelKey)).tag(order)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Label(L.string("coda.sort"), menuIcon: "arrow.up.arrow.down")
                }
            }
            downloadMenuItems
    }

    private var auxMoreMenu: some View {
        Menu {
            moreMenuItems
        } label: {
            Image(systemName: "ellipsis")
        }
        .tint(highlight)
        .accessibilityLabel(L.string("coda.moreActions"))
    }

    private var moreMenu: some View {
        Menu {
            moreMenuItems
        } label: {
            if album != nil || playlist != nil {
                // Native auxiliary-bar form (Jack 2026-12-24).
                // Explicit theme tint: the inherited page
                // tint flipped to the system label colour
                // once the page scrolled (Jack 2026-12-25).
                Image(systemName: "ellipsis")
                    .foregroundStyle(highlight)
            } else {
                Image(systemName: "ellipsis")
                    .font(.title2.weight(.semibold))
                    .frame(width: circularPlayButton ? 50 : 56, height: circularPlayButton ? 50 : 56)
                    .glassSurface(.regular.interactive(), in: Circle())
                    .clipShape(Circle())
                    .contentShape(Circle())
            }
        }
        // Button-style menu, not the default morphing
        // one: the morph's source highlight lingered
        // ~0.4s after the menu retracted, the … button
        // stuck bright-white then snapping back to
        // glass (Jack 2026-12-25 video, playlist page).
        // Same form as the search filter menus /
        // turntable deck menu; items unchanged.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .tint(highlight)
        .accessibilityLabel(L.string("coda.moreActions"))
    }

    /// Star tap (PlaylistDetailView.swift:426-448,
    /// AlbumDetailView.swift:278-296,
    /// ArtistDetailView.swift:270-289): the mutation
    /// runs, the page's own state flips at once on
    /// success, album/artist toast 已收藏专辑/已取消收藏
    /// · 已关注歌手/已取消关注， playlist toasts nothing,
    /// and a failure toasts the error — never an alert.
    private func toggleSaved() {
        guard canSave, !saving, let platform else { return }
        saving = true
        // Playlist target is the subscribed flag alone,
        // not the own-playlist checkmark
        // (PlaylistDetailView.swift:429).
        let target = playlist != nil
            ? !(localSubscribed ?? playlist?.isSubscribed ?? false)
            : !isSaved
        let identity = savedStateIdentity
        Task {
            defer { saving = false }
            do {
                if let playlist {
                    _ = try await platform.call(
                        "mutations@1", "subscribePlaylist",
                        AlohaPluginModels.json(playlist), .bool(target))
                } else if let album {
                    _ = try await platform.call(
                        "mutations@1", "subscribeAlbum",
                        AlohaPluginModels.json(album), .bool(target))
                } else if let artist {
                    _ = try await platform.call(
                        "mutations@1", "followArtist",
                        AlohaPluginModels.json(artist), .bool(target))
                }
                subscribed = target
                subscribedIdentity = identity
                if album != nil {
                    AlohaPluginToastCenter.shared.show(
                        L.string(target ? "coda.savedAlbum" : "coda.unsavedAlbum"))
                } else if artist != nil {
                    AlohaPluginToastCenter.shared.show(
                        L.string(target ? "coda.followedArtist" : "coda.unfollowedArtist"))
                }
            } catch {
                AlohaPluginToastCenter.shared.show(error.localizedDescription)
            }
        }
    }

    // MARK: 切换平台 (PlatformPageMenu,
    // PlatformPageSwitching.swift:30-69; PlatformPages,
    // PlatformPages.swift:41-123)

    /// Platforms this album page may move to, its own
    /// included (PlatformPages.providers,
    /// PlatformPages.swift:62-66): browsing platforms
    /// that can search albums and open an album page,
    /// plus the current platform even when its card is
    /// switched off. No account is needed to find it
    /// there (PlatformPageSwitching.swift:29).
    private var switchPlatforms: [AlohaScriptPlatform] {
        guard album != nil, let platform else { return [] }
        var list = AlohaPluginManager.shared.browsingPlatforms.filter {
            $0.provider == platform.provider
                || ($0.has("search@1", "searchAlbums")
                    && $0.has("catalog@1", "getAlbumDetail"))
        }
        if !list.contains(where: { $0.provider == platform.provider }) {
            list.insert(platform, at: 0)
        }
        return list
    }

    /// The album's artist for matching: the detail's own
    /// credit, else the songs' main artist
    /// (PlatformPage.album, PlatformPages.swift:20-25).
    private var albumArtistName: String {
        if let name = album?.artistName, !name.isEmpty { return name }
        let names = songs.map(\.artists).filter { !$0.isEmpty }
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        let most = counts.values.max()
        return names.first { counts[$0] == most } ?? ""
    }

    /// PlatformPageMenu: only when another platform
    /// exists; the current one checkmarked, a platform
    /// that answered without this album disabled as
    /// 「X（暂无此专辑）」, a matched one opening that
    /// platform's album page. A platform whose lookup
    /// failed (or has not answered) keeps its plain
    /// name and tapping it looks again — the 切换中…
    /// state — instead of claiming the album is absent.
    @ViewBuilder
    private var platformSwitchMenu: some View {
        let platforms = switchPlatforms
        if let platform,
           platforms.contains(where: { $0.provider != platform.provider }) {
            Menu {
                ForEach(platforms, id: \.provider) { other in
                    if other.provider == platform.provider {
                        // Coda leaves the current platform
                        // tappable; open() no-ops on it
                        // (PlatformPageSwitching.swift:42-50,
                        // PlatformPages.swift:121-122).
                        Button {} label: {
                            Label(other.descriptor.name, menuIcon: "checkmark")
                        }
                    } else if platformMissing.contains(other.provider) {
                        Button {} label: {
                            Text(String(format: L.string("coda.menu.platformMissingAlbum"),
                                        other.descriptor.name))
                        }
                        .disabled(true)
                    } else {
                        // Coda's row is a Button calling open()
                        // (PlatformPageSwitching.swift:42-50,
                        // :63-68), never a NavigationLink: a
                        // link inside the … menu's submenu does
                        // not navigate, and a lookup-only tap
                        // left Jack on the same page with no
                        // sign anything happened (2026-12-24).
                        Button {
                            openAlbumPlatform(other)
                        } label: {
                            Text(other.descriptor.name)
                        }
                        .disabled(platformSwitching != nil)
                    }
                }
            } label: {
                Label(L.string(platformSwitching == nil
                               ? "coda.menu.switchPlatform"
                               : "coda.menu.switchPlatformSwitching"),
                      menuIcon: "arrow.triangle.2.circlepath")
            }
            .disabled(platformSwitching != nil)
            .accessibilityIdentifier("pagePlatformMenu")
        }
    }

    /// open() (PlatformPageSwitching.swift:63-68) over
    /// switchPage (PlatformPages.swift:119-134): a cached
    /// match replaces the page at once; otherwise the
    /// lookup runs with the 切换中… state and its result
    /// replaces the page, or toasts why there is none —
    /// 「X没有找到这张专辑」 when the platform answered
    /// without it, the error itself when it threw
    /// (lookupPlatform's retry toast).
    private func openAlbumPlatform(_ other: AlohaScriptPlatform) {
        guard platformSwitching == nil else { return }
        if let match = platformMatches[other.provider] {
            switchedRoute = .album(match, provider: other.provider,
                                   current: current)
            return
        }
        Task {
            await lookupPlatform(other, retry: true)
            if let match = platformMatches[other.provider] {
                switchedRoute = .album(match, provider: other.provider,
                                       current: current)
            } else if platformMissing.contains(other.provider) {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.menu.platformNotFoundAlbum"),
                    other.descriptor.name))
            }
        }
    }

    /// preparesPlatforms + PlatformPages.prepare
    /// (PlatformPageSwitching.swift:72-78,
    /// PlatformPages.swift:72-80): after a moment on
    /// the page, look the album up on every other
    /// platform at once so the menu opens with answers.
    private func preparePlatformMatches() async {
        guard immersive, let album, let platform else { return }
        let identity = "\(platform.provider):\(album.id)"
        guard platformLookupIdentity != identity else { return }
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        guard !Task.isCancelled else { return }
        platformLookupIdentity = identity
        platformMatches = [:]
        platformMissing = []
        let others = switchPlatforms.filter { $0.provider != platform.provider }
        await withTaskGroup(of: Void.self) { group in
            for other in others {
                group.addTask { @MainActor in
                    await self.lookupPlatform(other, identity: identity)
                }
            }
        }
    }

    /// One platform's lookup (PlatformPages.search,
    /// PlatformPages.swift:104-118): keywords
    /// 「专辑名 歌手名」 then 「专辑名」, 20 at a time;
    /// a match must be the same album (below), cover
    /// preferred. Answered-without-it is missing; a
    /// thrown search is neither — it stays unknown and
    /// can be retried from the menu, as Coda's
    /// switchPage toasts the error instead of marking
    /// the page missing (PlatformPages.swift:96-102,
    /// :121-140).
    private func lookupPlatform(_ other: AlohaScriptPlatform,
                                identity: String? = nil,
                                retry: Bool = false) async {
        guard let album, let platform else { return }
        let identity = identity ?? "\(platform.provider):\(album.id)"
        if retry { platformLookupIdentity = identity }
        if identity == "\(platform.provider):\(album.id)",
           platformMatches[other.provider] != nil
            || platformMissing.contains(other.provider) { return }
        let artist = albumArtistName
        guard !artist.isEmpty else {
            // No artist, no identity: another album or a
            // namesake is worse than none
            // (PlatformPages.swift:104, SearchIdentity
            // .swift:53-58).
            if platformLookupIdentity == identity {
                platformMissing.insert(other.provider)
            }
            return
        }
        if retry { platformSwitching = other.provider }
        defer { if platformSwitching == other.provider { platformSwitching = nil } }
        let keywords = ["\(album.title) \(artist)", album.title]
        for keyword in keywords {
            let found: [AlohaPluginAlbum]
            do {
                found = try await other.searchAlbums(keyword: keyword, limit: 20)
            } catch {
                if retry {
                    AlohaPluginToastCenter.shared.show(error.localizedDescription)
                }
                return
            }
            let same = found.filter { isSameAlbum($0, as: album, artist: artist) }
            if let match = same.first(where: { $0.coverURL != nil }) ?? same.first {
                if platformLookupIdentity == identity {
                    platformMatches[other.provider] = match
                    platformMissing.remove(other.provider)
                }
                return
            }
        }
        if platformLookupIdentity == identity {
            platformMissing.insert(other.provider)
        }
    }

    /// Same album (SearchIdentity.matches for albums,
    /// SearchIdentity.swift:67-73, :88-92): base title
    /// equal, version tags equal, main artist credited
    /// by both sides, track counts within Coda's size
    /// tolerance. Aloha's fold is MusicMatching's
    /// (baseTitle/normalize), so Coda's traditional/
    /// simplified spellings and named-edition sets are
    /// the stated gap — a namesake still cannot match
    /// on title alone.
    private func isSameAlbum(_ candidate: AlohaPluginAlbum,
                             as album: AlohaPluginAlbum,
                             artist: String) -> Bool {
        let base = MusicMatching.baseTitle(album.title)
        guard !base.isEmpty,
              MusicMatching.baseTitle(candidate.title) == base,
              MusicVersionTag.tags(in: candidate.title)
                == MusicVersionTag.tags(in: album.title)
        else { return false }
        func credits(_ text: String) -> Set<String> {
            var names = Set<String>()
            let whole = MusicMatching.normalize(text)
            if !whole.isEmpty { names.insert(whole) }
            for part in text.components(
                separatedBy: CharacterSet(charactersIn: "/、,，&")) {
                let name = MusicMatching.normalize(
                    part.trimmingCharacters(in: .whitespaces))
                if !name.isEmpty { names.insert(name) }
            }
            return names
        }
        let mine = credits(artist)
        let theirs = credits(candidate.artistName)
        guard !mine.isEmpty, !theirs.isEmpty,
              !mine.isDisjoint(with: theirs) else { return false }
        let myCount = max(album.trackCount ?? 0, songs.count)
        let theirCount = candidate.trackCount ?? 0
        guard myCount > 0, theirCount > 0 else { return true }
        let small = min(myCount, theirCount)
        let large = max(myCount, theirCount)
        return large - small <= 2
            ? (small > 1 || large == 1)
            : Double(small) >= Double(large) * 0.7
    }

    // MARK: 艺人切换平台 (PlatformPageMenu on the artist
    // page, ArtistDetailView.swift:249-252;
    // PlatformPageSwitching.swift:30-69)

    /// Platforms this artist page may move to: browsing
    /// platforms that can search artists and open an
    /// artist page, plus the current one.
    private var artistSwitchPlatforms: [AlohaScriptPlatform] {
        guard artist != nil, let platform else { return [] }
        var list = AlohaPluginManager.shared.browsingPlatforms.filter {
            $0.provider == platform.provider
                || ($0.has("search@1", "searchArtists")
                    && $0.has("catalog@1", "getArtistDetail"))
        }
        if !list.contains(where: { $0.provider == platform.provider }) {
            list.insert(platform, at: 0)
        }
        return list
    }

    @ViewBuilder
    private var artistSwitchMenu: some View {
        let platforms = artistSwitchPlatforms
        if let platform,
           platforms.contains(where: { $0.provider != platform.provider }) {
            Menu {
                ForEach(platforms, id: \.provider) { other in
                    if other.provider == platform.provider {
                        Button {} label: {
                            Label(other.descriptor.name, menuIcon: "checkmark")
                        }
                    } else if artistMissing.contains(other.provider) {
                        Button {} label: {
                            Text(String(format: L.string("coda.menu.platformMissingArtist"),
                                        other.descriptor.name))
                        }
                        .disabled(true)
                    } else {
                        // Button + open(), as the album menu
                        // above (PlatformPageSwitching.swift
                        // :42-50, :63-68): Jack's tap on Apple
                        // Music from the QQ artist page did
                        // nothing (2026-12-24).
                        Button {
                            openArtistPlatform(other)
                        } label: {
                            Text(other.descriptor.name)
                        }
                        .disabled(artistSwitching != nil)
                    }
                }
            } label: {
                Label(L.string(artistSwitching == nil
                               ? "coda.menu.switchPlatform"
                               : "coda.menu.switchPlatformSwitching"),
                      menuIcon: "arrow.triangle.2.circlepath")
            }
            .disabled(artistSwitching != nil)
            .accessibilityIdentifier("artistPlatformMenu")
        }
    }

    /// open() for the artist page, same shape as
    /// openAlbumPlatform: cached match replaces at once,
    /// otherwise lookup then replace, or toast
    /// 「X没有找到这位歌手」 (PlatformPages.swift:126-129).
    private func openArtistPlatform(_ other: AlohaScriptPlatform) {
        guard artistSwitching == nil else { return }
        if let match = artistMatches[other.provider] {
            switchedRoute = .artist(match, provider: other.provider)
            return
        }
        Task {
            await lookupArtistPlatform(other, retry: true)
            if let match = artistMatches[other.provider] {
                switchedRoute = .artist(match, provider: other.provider)
            } else if artistMissing.contains(other.provider) {
                AlohaPluginToastCenter.shared.show(String(
                    format: L.string("coda.menu.platformNotFoundArtist"),
                    other.descriptor.name))
            }
        }
    }

    private func prepareArtistMatches() async {
        guard immersive, let artist, let platform else { return }
        let identity = "\(platform.provider):\(artist.id)"
        guard artistLookupIdentity != identity else { return }
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        guard !Task.isCancelled else { return }
        artistLookupIdentity = identity
        artistMatches = [:]
        artistMissing = []
        let others = artistSwitchPlatforms.filter { $0.provider != platform.provider }
        await withTaskGroup(of: Void.self) { group in
            for other in others {
                group.addTask { @MainActor in
                    await self.lookupArtistPlatform(other, identity: identity)
                }
            }
        }
    }

    /// Same artist by normalized name (or alias); a
    /// namesake with a different spelling stays missing
    /// rather than opening the wrong artist.
    private func lookupArtistPlatform(_ other: AlohaScriptPlatform,
                                      identity: String? = nil,
                                      retry: Bool = false) async {
        guard let artist, let platform else { return }
        let identity = identity ?? "\(platform.provider):\(artist.id)"
        if retry { artistLookupIdentity = identity }
        if artistMatches[other.provider] != nil
            || artistMissing.contains(other.provider) { return }
        if retry { artistSwitching = other.provider }
        defer { if artistSwitching == other.provider { artistSwitching = nil } }
        let names = Set(([artist.name] + artist.alias).map {
            MusicMatching.normalize($0)
        }.filter { !$0.isEmpty })
        // Keywords tried in order (PlatformPage.artist,
        // PlatformPages.swift:25-28): the name, then the
        // name without a parenthetical suffix.
        let plain = artist.name.replacingOccurrences(
            of: #"\s*[(（\[【].*$"#, with: "",
            options: .regularExpression)
        let keywords = plain.isEmpty || plain == artist.name
            ? [artist.name] : [artist.name, plain]
        var match: AlohaPluginArtist?
        for keyword in keywords {
            let found: [AlohaPluginArtist]
            do {
                found = try await other.searchArtists(keyword: keyword, limit: 20)
            } catch {
                if retry {
                    AlohaPluginToastCenter.shared.show(error.localizedDescription)
                }
                return
            }
            match = found.first {
                names.contains(MusicMatching.normalize($0.name))
                    || $0.alias.contains { names.contains(MusicMatching.normalize($0)) }
            }
            if match != nil { break }
        }
        guard artistLookupIdentity == identity else { return }
        if let match {
            artistMatches[other.provider] = match
            artistMissing.remove(other.provider)
        } else {
            artistMissing.insert(other.provider)
        }
    }

    // MARK: 下载 (DownloadCollectionButton,
    // DownloadedMusicView.swift:438-570)

    /// This page's download state in Coda's terms
    /// (DownloadedMusicView.swift:456-481): complete,
    /// in progress, resumable, any saved. A playlist
    /// only downloads whole when the loaded list is the
    /// complete list (PlaylistContent.swift:42-45
    /// canDownloadAll, the `enabled` gate); other lists
    /// need songs only.
    private var downloadState: (complete: Bool, active: Bool, pausable: Bool,
                                resumable: Bool, hasSaved: Bool,
                                canDownloadAll: Bool) {
        let tracks = songs.map(\.playlistTrack)
        let savedIDs = Set(downloadsStore.tracks.map(\.id))
        let saved = tracks.filter { savedIDs.contains($0.videoId) }
        let pending = tracks.compactMap {
            viewModel.player.downloadQueue?.item(id: $0.videoId)
        }
        return (
            complete: !tracks.isEmpty && saved.count == tracks.count,
            active: caching || pending.contains {
                $0.status == .queued || $0.isActive
            },
            pausable: pending.contains {
                $0.status == .queued || $0.status == .downloading
            },
            resumable: pending.contains {
                $0.status == .paused || $0.status == .failed
            },
            hasSaved: !saved.isEmpty,
            canDownloadAll: playlist == nil
                || (!isLoading && playlist?.trackCount == songs.count))
    }

    /// 移除专辑下载 / 移除歌单下载 (removalAction,
    /// DownloadedMusicView.swift:467-469: album by
    /// owner, everything else the playlist wording).
    private var downloadRemovalKey: String {
        album != nil ? "coda.menu.removeAlbumDownload"
            : "coda.menu.removePlaylistDownload"
    }
    private var downloadRemovalConfirmKey: String {
        album != nil ? "coda.menu.removeAlbumDownloadConfirm"
            : "coda.menu.removePlaylistDownloadConfirm"
    }

    /// DownloadCollectionButton in menu presentation
    /// (DownloadedMusicView.swift:483-556): a fresh
    /// download is 下载全部 as a quality submenu
    /// (DownloadQualityMenu, TrackDownloadButton.swift:
    /// 137-158, over Aloha's four AudioQualityPreference
    /// tiers); in progress 停止下载 stop.circle,
    /// resumable 继续下载， complete 移除专辑/歌单下载
    /// checkmark.circle, all arrow.down.circle otherwise.
    /// Auxiliary items follow in Coda's order: 暂停下载
    /// while queued/downloading, 停止下载 while
    /// resumable, 移除…下载 (destructive) while some but
    /// not all are saved. Auxiliary items carry no icon
    /// in Coda, so none here either.
    @ViewBuilder
    private var downloadMenuItems: some View {
        let state = downloadState
        let offersQuality = !state.active && !state.resumable
            && !state.complete && state.canDownloadAll
            && !songs.isEmpty && !caching
        if offersQuality {
            Menu {
                ForEach(AlohaDownloadQuality.fixedChoices) { choice in
                    if let level = choice.fixedLevel {
                        Button(qualityTitle(level)) { cacheAll(quality: level) }
                    }
                }
            } label: {
                Label(L.string("coda.menu.downloadAll"),
                      menuIcon: "arrow.down.circle")
            }
        } else {
            Button { downloadPrimaryAction(state) } label: {
                Label(L.string(
                        state.active ? "coda.menu.stopDownload"
                            : state.resumable ? "coda.menu.resumeDownload"
                            : state.complete ? downloadRemovalKey
                            : "coda.menu.downloadAll"),
                      menuIcon: state.active ? "stop.circle"
                        : state.complete ? "checkmark.circle"
                        : "arrow.down.circle")
            }
            .disabled(caching
                      || (!state.active && !state.resumable
                          && (!state.canDownloadAll || songs.isEmpty)))
        }
        if state.pausable {
            Button(L.string("coda.menu.pauseDownload")) { pauseDownloads() }
        }
        if state.resumable {
            Button(L.string("coda.menu.stopDownload")) { stopDownloads() }
        }
        if state.hasSaved && !state.complete {
            Button(L.string(downloadRemovalKey), role: .destructive) {
                confirmRemoveCache = true
            }
        }
    }

    /// A tier's menu title; the tier 下载音质 picks is
    /// marked （默认） (Coda DownloadQualityMenu,
    /// TrackDownloadButton.swift:138-157). The choice
    /// applies to this download only — see
    /// cacheAll(quality:).
    private func qualityTitle(_ level: AlohaExpectedQualityLevel) -> String {
        // Coda DownloadQuality.displayName: name alone.
        level == viewModel.player.downloadQualityLevel
            ? String(format: L.string("coda.menu.qualityWithDefault"),
                     level.title)
            : level.title
    }

    /// The primary item's tap (activate,
    /// DownloadedMusicView.swift:558-577): stop while
    /// in progress, remove-confirm while complete,
    /// otherwise resume + enqueue the rest at the
    /// default tier.
    private func downloadPrimaryAction(
        _ state: (complete: Bool, active: Bool, pausable: Bool,
                  resumable: Bool, hasSaved: Bool, canDownloadAll: Bool)
    ) {
        if state.active {
            stopDownloads()
        } else if state.complete && !state.resumable {
            confirmRemoveCache = true
        } else {
            cacheAll()
        }
    }

    /// 停止下载 (cancelCollection, DownloadManager.swift:
    /// 473-475): this page's queued/active/paused/failed
    /// songs leave the queue; saved songs stay. Aloha's
    /// queue deletes a cancelled song's partial file
    /// (DownloadQueue.remove), where Coda keeps resume
    /// data — stated gap.
    private func stopDownloads() {
        let ids = songs.map(\.playlistTrack.videoId)
        viewModel.player.downloadQueue?.remove(ids)
    }

    /// 暂停下载 (pauseCollection, DownloadManager.swift:
    /// 381-383): only this page's queued/downloading
    /// songs pause, partials kept. Aloha's queue pauses
    /// all or none (DownloadQueue.pauseAll), so the
    /// other pages' songs that were on their way are
    /// put straight back in the queue (retry) in the
    /// same main-actor turn — nothing else can observe
    /// the moment in between, and songs already paused
    /// or failed before stay exactly as they were.
    private func pauseDownloads() {
        guard let queue = viewModel.player.downloadQueue else { return }
        let mine = Set(songs.map(\.playlistTrack.videoId))
        let othersOnTheirWay = queue.pending
            .filter { !mine.contains($0.id)
                && ($0.status == .queued || $0.isActive) }
            .map(\.id)
        queue.pauseAll()
        for id in othersOnTheirWay { queue.retry(id) }
    }

    /// The classic page's download button state, kept
    /// exactly as it was (the classic … menu and button
    /// do not move with the 沉浸 menu): complete →
    /// 移除缓存 (confirm), on its way → 正在缓存，
    /// paused/failed → 继续下载， else 缓存.
    private var downloadItem: (labelKey: String, icon: String, disabled: Bool, complete: Bool) {
        let tracks = songs.map(\.playlistTrack)
        let savedIDs = Set(downloadsStore.tracks.map(\.id))
        let complete = !tracks.isEmpty
            && tracks.allSatisfy { savedIDs.contains($0.videoId) }
        let pending = tracks.compactMap { viewModel.player.downloadQueue?.item(id: $0.videoId) }
        let active = caching || pending.contains {
            $0.status == .queued || $0.isActive
        }
        let resumable = pending.contains { $0.status == .paused || $0.status == .failed }
        let canDownloadAll = playlist == nil
            || (!isLoading && playlist?.trackCount == songs.count)
        if complete {
            return ("downloads.removeFromCache", "checkmark.circle",
                    !canDownloadAll, true)
        }
        if active {
            return ("downloads.caching", "arrow.down.circle.dotted", true, false)
        }
        if resumable {
            return ("coda.menu.resumeDownload", "arrow.down.circle",
                    tracks.isEmpty, false)
        }
        return ("collection.download", "arrow.down.circle",
                tracks.isEmpty || !canDownloadAll, false)
    }

    private func downloadAction() {
        if downloadItem.complete { confirmRemoveCache = true } else { cacheAll() }
    }

    /// Cache every song of the page (not just the
    /// filtered rows), skipping saved ones — the queue
    /// dedupes and retries paused/failed items. With a
    /// chosen tier (下载全部 quality submenu, Coda
    /// DownloadQualityMenu TrackDownloadButton.swift:
    /// 138-157) the tier really governs these songs'
    /// resolves through the player's download-quality
    /// override, held for exactly as long as this page's
    /// songs are still queued or resolving — a queued
    /// song resolves only when it starts, so restoring
    /// at enqueue time would hand every song past the
    /// first two the setting's tier. The override is put
    /// back afterwards unless it was changed meanwhile;
    /// the 下载音质 setting itself is never touched.
    /// Stated gaps: other downloads started in that
    /// window ask for the chosen tier too, and a song
    /// paused or failed in the window resumes later at
    /// the then-current tier.
    private func cacheAll(quality: AlohaExpectedQualityLevel? = nil) {
        guard !caching, !songs.isEmpty else { return }
        caching = true
        AlohaPluginSongRegistry.shared.remember(songs)
        let savedIDs = Set(downloadsStore.tracks.map(\.id))
        let tracks = songs.map(\.playlistTrack).filter { !savedIDs.contains($0.videoId) }
        Task {
            if let quality {
                await downloadAll(tracks, quality: quality)
            } else {
                for track in tracks { await viewModel.player.download(track: track) }
                caching = false
            }
        }
    }

    private func downloadAll(_ tracks: [PlaylistTrack],
                             quality: AlohaExpectedQualityLevel) async {
        let player = viewModel.player
        let previous = player.downloadQualityOverride
        player.downloadQualityOverride = quality
        for track in tracks { await player.download(track: track) }
        caching = false
        let ids = tracks.map(\.videoId)
        while let queue = player.downloadQueue,
              ids.contains(where: { id in
                  queue.item(id: id).map {
                      $0.status == .queued || $0.isActive
                  } ?? false
              }) {
            try? await Task.sleep(for: .seconds(1))
        }
        if player.downloadQualityOverride == quality {
            player.downloadQualityOverride = previous
        }
    }

    /// Remove this page's downloaded songs (Coda
    /// removal, DownloadedMusicView.swift:590-606:
    /// only the downloaded ones go — other lists' same
    /// songs too — while songs still on their way
    /// keep downloading).
    private func removeCache() {
        let savedIDs = Set(downloadsStore.tracks.map(\.id))
        let ids = songs.map(\.playlistTrack.videoId)
            .filter { savedIDs.contains($0) }
        viewModel.player.downloadQueue?.remove(ids)
        for id in ids {
            if let saved = downloadsStore.tracks.first(where: { $0.id == id }) {
                try? downloadsStore.delete(saved)
            }
        }
    }

    /// 心动 (PlaylistDetailView.swift:405-423).
    private func startHeartbeat() {
        guard let platform, let seed = displayed.randomElement() else { return }
        Task {
            do {
                let value = try await platform.call(
                    "recommendations@1", "getIntelligenceList",
                    AlohaPluginModels.json(seed),
                    playlist.map { AlohaPluginModels.json($0) } ?? .null)
                let songs = AlohaPluginModels.songs(value, provider: platform.provider)
                guard !songs.isEmpty else {
                    actionError = L.string("coda.actionFailed")
                    return
                }
                alohaPlayPluginSongs(songs, at: 0, title: title, viewModel: viewModel)
            } catch { actionError = error.localizedDescription }
        }
    }

    private func renamePlaylist() {
        guard let platform, let playlist, !renaming, !deleting else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != title else { return }
        renaming = true
        Task {
            defer { renaming = false }
            do {
                _ = try await platform.call(
                    "mutations@1", "renamePlaylist",
                    AlohaPluginModels.json(playlist), .string(name))
                await reload?()
            } catch { actionError = error.localizedDescription }
        }
    }

    private func deletePlaylist() {
        guard let platform, let playlist, !deleting else { return }
        deleting = true
        Task {
            defer { deleting = false }
            do {
                _ = try await platform.call(
                    "mutations@1", "deletePlaylist", AlohaPluginModels.json(playlist))
                dismiss()
            } catch { actionError = error.localizedDescription }
        }
    }

    /// Description sheet (AlbumDetailView.swift:257-272 /
    /// PlaylistDetailView.swift:392-401).
    private var descriptionSheet: some View {
        NavigationStack {
            ScrollView {
                Text(AlohaContentText.display(descriptionText ?? ""))
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("")
                                      .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("coda.done")) { showDescription = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var content: some View {
        // Search match count (PlaylistDetailView.swift:
        // 233-246): count + clear while filtering.
        if playlist != nil,
           !filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isLoading {
            HStack {
                Text(String(format: L.string("coda.matchedSongs"), displayed.count))
                Spacer()
                Button(L.string("coda.clearSearchAction")) { filter = "" }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
        }
        if isLoading {
            // MusicLibraryLoadingView skeleton rows
            // (TrackListScrollView.swift:69-160 shape).
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { _ in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(accent.opacity(0.16))
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(accent.opacity(0.16))
                                .frame(width: 160, height: 14)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(accent.opacity(0.10))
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
        } else if songs.isEmpty, let error {
            AlohaExploreErrorState(message: error, accent: highlight) {
                Task { await reload?() }
            }
            .frame(minHeight: 300)
            .padding(.horizontal, 20)
        } else if songs.isEmpty {
            AlohaExploreEmptyState(icon: "music.note.list",
                                   title: L.string("coda.noSongs"))
                .frame(minHeight: 300)
        } else if displayed.isEmpty {
            // AlbumDetailView.swift:98-102 empty filter state.
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(.tertiary)
                Text(L.string("coda.noMatchingSongs"))
                    .font(.headline)
                Text(L.string("coda.noMatchingSongsHint"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            // MusicTrackPanel vertical: rows inset
            // trackListInset=8 (contentInset 20 - row inset
            // control=12), row height 64, cover 48.
            if artist != nil {
                artistShelves
            } else {
            // Coda TrackListView rows are a LazyVStack
            // (TrackList.swift:972); a plain VStack built
            // every row up front, and a cloud drive's
            // thousands of songs froze the page once
            // before it showed (Jack 2026-12-15).
            AlohaSplitSongGrid(count: displayed.count) { index in
                let song = displayed[index]
                Group {
                    Button {
                        alohaPlayPluginSongs(displayed, at: index, title: title, viewModel: viewModel)
                    } label: {
                        AlohaPluginSongRow(song: song, rank: index + 1,
                                           accent: highlight, isCurrent: viewModel.player.currentTrack?.videoId == song.playlistTrack.videoId, isPlaying: viewModel.player.isPlaying, detail: true)
                    }
                    .buttonStyle(.plain)
                    .alohaSongMenu(spec: rowSpec(song, index: index)) { alohaPlayPluginSongs(displayed, at: index, title: title, viewModel: viewModel) }
                    .overlay(alignment: .bottom) {
                        if index + splitColumns < displayed.count {
                            Rectangle().fill(Color.primary.opacity(0.06))
                                .frame(height: 0.5)
                                .padding(.leading, 72)
                                .padding(.trailing, 12)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            }
        }
        // 该歌手的其他专辑 (AlbumDetailView.swift:104-122).
        if !otherAlbums.isEmpty, let platform {
            VStack(alignment: .leading, spacing: 20) {
                Text(L.string("coda.otherAlbums"))
                    .font(.title2.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(otherAlbums) { other in
                            NavigationLink(value: AlohaBrowseRoute.album(
                                other, provider: platform.provider, current: current)) {
                                AlohaPluginPlaylistCard(
                                    playlist: AlohaPluginPlaylist(
                                        id: other.id, title: other.title, coverURL: other.coverURL,
                                        trackCount: other.trackCount ?? 0, ownerID: nil,
                                        isOwned: nil, isSubscribed: nil, data: [:],
                                        provider: other.provider),
                                    subtitle: other.releaseDateMS.map {
                                        DateFormatter.localizedString(
                                            from: Date(timeIntervalSince1970: Double($0) / 1000),
                                            dateStyle: .medium, timeStyle: .none)
                                    },
                                    width: 148, codaCover: true,
                                    reservesTitleSpace: false, placeholderAccent: accent, zoomID: AlohaCoverZoomID.album(provider: platform.provider, id: other.id), zoomNamespace: viewModel.player.zoomNamespace)
                            }
                            .buttonStyle(.plain)
                            .alohaSongMenu(spec: AlohaCollectionCardMenu.albumSpec(
                                other, platform: platform, viewModel: viewModel,
                                current: current)) {
                                viewModel.browseDestination = .album(
                                    other, provider: platform.provider, current: current)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollClipDisabled()
                .alohaDuoFullBleedHorizontal()
            }
        }
    }


    /// Artist shelves (ArtistDetailView.swift:41-49,92-125):
    /// 热门单曲 header + hot songs horizontal panel (7 rows,
    /// row 64/artwork 48, inset trackListInset=8), then
    /// 专辑 / EP 与单曲 shelves of 148 cards (music-page shelf size, Jack 2026-12-27), subtitle
    /// publish year, then 相似歌手 when data exists.
    /// Headers are SectionHeader with its chevron action
    /// (Components.swift:113-151, title2 semibold, inset
    /// 20) opening the artist section pages
    /// (ArtistDetailView.swift:41-49,92-125,
    /// ArtistSectionView :313-418). 专辑 reuses the
    /// search key.
    /// SectionHeader chevron form (Components.swift:
    /// 113-151) for the artist shelves.
    private func artistSectionHeader<Destination: View>(
        _ title: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityAddTraits(.isHeader)
        .zIndex(1)
    }

    @ViewBuilder
    private var artistShelves: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !displayed.isEmpty {
              VStack(alignment: .leading, spacing: 16) {
                artistSectionHeader(L.string("coda.artist.hotSongs")) {
                    AlohaPluginArtistSectionPage(
                        title: L.string("coda.artist.hotSongs"),
                        songs: displayed, platform: platform,
                        viewModel: viewModel, current: current)
                }
                GeometryReader { geometry in
                    let rows = min(7, displayed.count)
                    let available = max(1, geometry.size.width - 16)
                    let peek: CGFloat = UIDevice.current.userInterfaceIdiom == .phone
                        && displayed.count > rows ? 20 : 0
                    let columnWidth = max(1, min(357, available - peek))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 24) {
                            ForEach(0..<((displayed.count + rows - 1) / rows),
                                    id: \.self) { column in
                                VStack(spacing: 1) {
                                    ForEach(column * rows..<min(column * rows + rows,
                                                                 displayed.count),
                                            id: \.self) { index in
                                        Button {
                                            alohaPlayPluginSongs(
                                                displayed, at: index, title: title,
                                                viewModel: viewModel)
                                        } label: {
                                            AlohaPluginSongRow(
                                                song: displayed[index],
                                                accent: highlight, isCurrent: viewModel.player.currentTrack?.videoId == displayed[index].playlistTrack.videoId, isPlaying: viewModel.player.isPlaying, detail: true)
                                                .frame(width: columnWidth, height: 64)
                                        }
                                        .buttonStyle(.plain)
                                        .alohaSongMenu(spec: rowSpec(displayed[index], index: index)) { alohaPlayPluginSongs(displayed, at: index, title: title, viewModel: viewModel) }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    // Horizontal-scrolling content does not stay
                    // in the safe area (Jack 2026-12-25): the
                    // hot-songs panel bleeds under the Duo rail
                    // like the album/similar shelves below.
                    .scrollClipDisabled()
                    .alohaDuoFullBleedHorizontal()
                }
                .frame(height: CGFloat(min(7, displayed.count)) * 64
                       + CGFloat(max(0, min(7, displayed.count) - 1)))
              }
            }
            artistAlbumShelf(title: L.string("coda.search.albums"),
                             albums: artistAlbums.filter { !Self.isEPOrSingle($0) },
                             epFilter: false)
            artistAlbumShelf(title: L.string("coda.artist.epsAndSingles"),
                             albums: artistAlbums.filter { Self.isEPOrSingle($0) },
                             epFilter: true)
            similarArtistShelf
        }
    }

    /// 相似歌手 (ArtistDetailView.swift:111-124): only when
    /// the platform returned artists; card is
    /// ProfileDetailArtistCardBody (ProfileDetailLayout
    /// .swift:74-94) — cover 80 phone / 100 regular,
    /// avatar circle per Jack 2026-12-25 相似歌手, name
    /// headline one line, spacing
    /// small=8, shelf spacing component=16, inset 20.
    @ViewBuilder
    private var similarArtistShelf: some View {
        if !similarArtists.isEmpty, let platform {
            let side: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 80 : 100
            VStack(alignment: .leading, spacing: 16) {
                artistSectionHeader(L.string("coda.artist.similarArtists")) {
                    AlohaPluginArtistSectionPage(
                        title: L.string("coda.artist.similarArtists"),
                        artists: similarArtists, platform: platform,
                        viewModel: viewModel, current: current)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(similarArtists) { similar in
                            NavigationLink(value: AlohaBrowseRoute.artist(
                                similar, provider: platform.provider)) {
                                VStack(spacing: 8) {
                                    Group {
                                        if let cover = similar.coverURL {
                                            CachedCoverImage(url: cover) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                settingsStore.settings.themePanel.opacity(0.5)
                                            }
                                        } else {
                                            ZStack {
                                                settingsStore.settings.themePanel.opacity(0.5)
                                                Image(systemName: "music.note")
                                                    .font(.system(size: 20, weight: .medium))
                                                    .foregroundStyle(.quaternary)
                                            }
                                        }
                                    }
                                    .frame(width: side, height: side)
                                    .clipped()
                                    .clipShape(Circle())
                                    Text(AlohaContentText.display(similar.name)).font(.headline)
                                        .foregroundStyle(.primary).lineLimit(1)
                                }
                                .frame(width: side)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollClipDisabled()
                .alohaDuoFullBleedHorizontal()
            }
        }
    }

    private static func isEPOrSingle(_ album: AlohaPluginAlbum) -> Bool {
        let type = album.releaseType?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if type.contains("ep") || type.contains("single") || type.contains("单曲") {
            return true
        }
        if type.contains("专辑") || type.contains("album") { return false }
        return album.trackCount == 1
    }

    @ViewBuilder
    private func artistAlbumShelf(title: String?,
                                  albums: [AlohaPluginAlbum],
                                  epFilter: Bool? = nil) -> some View {
        if !albums.isEmpty, let platform {
            VStack(alignment: .leading, spacing: 16) {
                if let title {
                    artistSectionHeader(title) {
                        AlohaPluginArtistSectionPage(
                            title: title, albums: albums,
                            rawAlbums: artistAlbums, epFilter: epFilter,
                            artist: artist, platform: platform,
                            viewModel: viewModel, current: current)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(albums) { album in
                            NavigationLink(value: AlohaBrowseRoute.album(
                                album, provider: platform.provider, current: current)) {
                                AlohaPluginPlaylistCard(
                                    playlist: AlohaPluginPlaylist(
                                        id: album.id, title: album.title,
                                        coverURL: album.coverURL,
                                        trackCount: album.trackCount ?? 0,
                                        ownerID: nil, isOwned: nil,
                                        isSubscribed: nil, data: [:],
                                        provider: album.provider),
                                    subtitle: album.releaseDateMS.map {
                                        String(Calendar.current.component(
                                            .year,
                                            from: Date(timeIntervalSince1970:
                                                        Double($0) / 1000)))
                                    },
                                    width: 148, codaCover: true,
                                    reservesTitleSpace: false, placeholderAccent: accent, zoomID: AlohaCoverZoomID.album(provider: platform.provider, id: album.id), zoomNamespace: viewModel.player.zoomNamespace)
                            }
                            .buttonStyle(AlohaExplorePressStyle())
                            .alohaSongMenu(spec: AlohaCollectionCardMenu.albumSpec(
                                album, platform: platform, viewModel: viewModel,
                                current: current)) {
                                viewModel.browseDestination = .album(
                                    album, provider: platform.provider, current: current)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollClipDisabled()
                .alohaDuoFullBleedHorizontal()
            }
        }
    }

    /// Track row menu: shared Coda menu (TrackList.swift:545-622).
    private func rowSpec(_ song: AlohaPluginSong, index: Int) -> AlohaSongMenuSpec {
        AlohaPluginSongMenu(song: song, songs: displayed, index: index,
                            title: title, viewModel: viewModel, current: current).spec
    }

    /// Classic （默认） rows keep the plain menuContent form —
    /// no preview card (Jack 2026-12-24); the classic page
    /// enumerates `songs`, so the menu indexes `songs` too.
    private func rowMenu(_ song: AlohaPluginSong, index: Int) -> some View {
        AlohaPluginSongMenu(song: song, songs: songs, index: index,
                            title: title, viewModel: viewModel, current: current)
    }
}

/// PlaylistTrackSort (PlaylistTrackSort.swift:3-26).
private enum AlohaDetailSort: String, CaseIterable {
    case addedNewestFirst, addedOldestFirst, songName, albumName, artistName

    var labelKey: String {
        switch self {
        case .addedNewestFirst: "coda.sort.addedNewest"
        case .addedOldestFirst: "coda.sort.addedOldest"
        case .songName: "coda.sort.songName"
        case .albumName: "coda.sort.albumName"
        case .artistName: "coda.sort.artistName"
        }
    }

    func sorted(_ songs: [AlohaPluginSong]) -> [AlohaPluginSong] {
        let name: (AlohaPluginSong) -> String
        switch self {
        case .addedNewestFirst: return songs
        case .addedOldestFirst: return Array(songs.reversed())
        case .songName: name = { $0.title }
        case .albumName: name = { $0.album }
        case .artistName: name = { $0.artists }
        }
        return songs.enumerated().sorted {
            let comparison = name($0.element).localizedStandardCompare(name($1.element))
            return comparison == .orderedSame ? $0.offset < $1.offset : comparison == .orderedAscending
        }.map(\.element)
    }
}

// MARK: - Plugin home shelves on the music home page
// Enabled+used plugins with coda.home@1 feed the home page
// directly (Jack 2026-12-12: enabled 原始/youtube must show
// content on 音乐, not only in 推荐). Official-source shelves
// render above these when present.
struct AlohaPluginHomeShelves: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @State private var feeds: [String: [String: AlohaHomeContent]] = [:]
    @State private var loading = false

    private var platforms: [AlohaScriptPlatform] {
        manager.browsingPlatforms.filter { !$0.homeBlocks.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(platforms, id: \.provider) { platform in
                ForEach(platform.homeBlocks, id: \.slot) { block in
                    shelf(platform: platform, block: block)
                }
            }
            if loading && feeds.isEmpty {
                AlohaBrowseLoading(
                    accent: viewModel.settingsStore.settings.themeAccent,
                    minHeight: 120)
            }
        }
        .task(id: platforms.map(\.provider).joined(separator: "|")) { await load() }
    }

    private func load() async {
        loading = true
        for platform in platforms {
            if let feed = try? await platform.homeFeed(refresh: false), !feed.isEmpty {
                feeds[platform.provider] = feed
            }
        }
        loading = false
    }

    @ViewBuilder
    private func shelf(platform: AlohaScriptPlatform, block: AlohaHomeBlock) -> some View {
        if let content = feeds[platform.provider]?[block.slot], !content.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AlohaPluginSectionHeader(platform: platform, title: block.title)
                switch content {
                case .playlists(let playlists):
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(playlists) { playlist in
                                NavigationLink(value: route(platform: platform, playlist: playlist)) {
                                    AlohaPluginPlaylistCard(playlist: playlist, subtitle: platform.descriptor.name,
                                                           placeholderAccent: viewModel.settingsStore.settings.themeAccent, zoomID: AlohaCoverZoomID.playlist(provider: platform.provider, id: playlist.id), zoomNamespace: viewModel.player.zoomNamespace)
                                }
                                .buttonStyle(.plain)
                                .alohaSongMenu(spec: AlohaCollectionCardMenu.playlistSpec(
                                    playlist, platform: platform, viewModel: viewModel,
                                    current: .recommend,
                                    open: {
                                        viewModel.browseDestination =
                                            route(platform: platform, playlist: playlist)
                                    })) {
                                    viewModel.browseDestination =
                                        route(platform: platform, playlist: playlist)
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .alohaDuoFullBleedHorizontal()
                case .songs(let songs):
                    VStack(spacing: 2) {
                        ForEach(Array(songs.prefix(10).enumerated()), id: \.element.id) { index, song in
                            Button {
                                alohaPlayPluginSongs(songs, at: index, title: block.title, viewModel: viewModel)
                            } label: { AlohaPluginSongRow(song: song, rank: index + 1, accent: viewModel.settingsStore.settings.themeAccent, isCurrent: viewModel.player.currentTrack?.videoId == song.playlistTrack.videoId, isPlaying: viewModel.player.isPlaying) }
                            .buttonStyle(.plain)
                            // 音乐 page plugin shelves had no
                            // long-press menu at all (Jack
                            // 2026-12-22); same Coda menu as
                            // 推荐/探索 rows.
                            .alohaSongMenu(spec: AlohaPluginSongMenu(
                                song: song, songs: songs, index: index,
                                title: block.title, viewModel: viewModel,
                                current: .recommend).spec) {
                                alohaPlayPluginSongs(songs, at: index,
                                                     title: block.title,
                                                     viewModel: viewModel)
                            }
                        }
                    }
                }
            }
        }
    }

    private func route(platform: AlohaScriptPlatform, playlist: AlohaPluginPlaylist) -> AlohaBrowseRoute {
        let channel = platform.provider.hasPrefix("aloha-")
            ? String(platform.provider.dropFirst(6)) : nil
        if let channel, let musicPlatform = MusicPlatform(rawValue: channel) {
            return .collection(MusicCollection(
                kind: channel == "apple" ? .album : .playlist,
                platform: musicPlatform, collectionID: playlist.id,
                title: playlist.title, subtitle: platform.descriptor.name,
                artworkURLString: playlist.coverURL?.absoluteString,
                trackCount: playlist.trackCount > 0 ? playlist.trackCount : nil))
        }
        return .playlist(playlist, provider: platform.provider, current: .recommend)
    }
}
