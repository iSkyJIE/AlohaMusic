import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Podcasts (映匣 1.8.58 源码对照)
//
// 播客页/节目页框体大小、布局、文案、动效逐项对照映匣
// 1.8.58 App/PodcastViews.swift 与 App/PodcastParts.swift
// (注释中 Views/Parts + 行号)。默认风格严格按映匣;
// 沉浸风格框体同映匣,皮肤换 Coda 元素(artwork 背景、
// 节目页 Coda collection header、中性色,同 Aloha 既有
// 沉浸详情页);Coda 无播客页,首页/单集行无 Coda 出处
// 不自创版式,只换背景与中性色。
// 功能接线是 Aloha 的:iTunes Search 搜索、粘贴 RSS /
// Apple Podcasts 链接、订阅/单集缓存/进度存
// Application Support 的 podcasts.json、单集作为自有
// 曲目经 PlayerViewModel.playLocalTracks 播放。正常
// 文字图标 primary/secondary,主题色只点缀选中/高亮
// (未听点、进度环),沉浸时改中性 .primary。

// MARK: - Models

struct PodcastShow: Identifiable, Codable, Hashable {
    /// The feed address; a show's identity everywhere.
    var id: String { feedURLString }
    var feedURLString: String
    var title: String
    var author: String
    var artworkURLString: String?
    var summary: String
    /// The Apple Podcasts collection id, when search named one.
    var itunesID: String?
    /// iTunes primary genre, on search rows (Yingxia
    /// PodcastViews.swift:359 author · genre).
    var genre: String? = nil
}

struct PodcastEpisode: Identifiable, Codable, Hashable {
    /// Guid when the feed gives one, else the audio address.
    var id: String
    /// The show's feed address.
    var showID: String
    var title: String
    var summary: String
    var audioURLString: String
    var publishedAt: Date?
    var durationSeconds: Double?
    var artworkURLString: String?

    /// The track this episode plays as (own-track direct link).
    func track(show: PodcastShow) -> PlaylistTrack {
        AlohaPodcastPlayback.track(
            episodeID: id, showID: show.id, title: title,
            showTitle: show.title, durationSeconds: durationSeconds,
            coverURLString: artworkURLString ?? show.artworkURLString,
            audioURLString: audioURLString)
    }
}

/// Where listening stopped, per episode (key: show|episode).
struct PodcastProgress: Codable, Hashable {
    var position: Double = 0
    var duration: Double?
    var finished = false
    var updatedAt = Date()

    /// Heard enough to count as finished: the last ten seconds
    /// or 95% of the episode, whichever comes first.
    func isFinished(duration known: Double?) -> Bool {
        if finished { return true }
        guard let total = known ?? duration, total > 0 else { return false }
        return position >= total - 10 || position / total >= 0.95
    }
    /// Part-heard: started, not finished — the up-next shelf's
    /// first pick per show.
    func isPartHeard(duration known: Double?) -> Bool {
        position > 5 && !isFinished(duration: known)
    }
    func fraction(duration known: Double?) -> Double {
        guard let total = known ?? duration, total > 0 else { return 0 }
        return min(max(position / total, 0), 1)
    }
}

// MARK: - Store

/// Subscriptions, the episode cache and listening progress.
/// One JSON file in Application Support (`podcasts.json`), the
/// same keeping as the plugin stores; unsubscribing removes
/// only the subscription — episodes and progress stay, so
/// subscribing again picks up where listening left off
/// (PR #8107: 取消订阅保留单集).
@MainActor @Observable
final class PodcastStore {
    static let shared = PodcastStore()

    private(set) var shows: [PodcastShow] = []
    private(set) var episodesByShow: [String: [PodcastEpisode]] = [:]
    private(set) var progressByEpisode: [String: PodcastProgress] = [:]
    /// Shows whose feed is being fetched right now.
    private(set) var refreshing: Set<String> = []
    /// The last feed failure per show, for the show page.
    private(set) var feedErrors: [String: String] = [:]

    /// For the grouping count beside the Podcasts entry.
    var subscribedCount: Int { shows.count }

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private weak var player: PlayerViewModel?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    /// The episode the watcher last saw playing, so its final
    /// position is kept when the queue moves on.
    @ObservationIgnored private var watchedKey: String?
    @ObservationIgnored private var watchedPosition: Double = 0
    @ObservationIgnored private var watchedDuration: Double?

    private struct File: Codable {
        var shows: [PodcastShow] = []
        var episodesByShow: [String: [PodcastEpisode]] = [:]
        var progressByEpisode: [String: PodcastProgress] = [:]
    }

    /// Nonisolated: the detached save in `persist()` reads it
    /// off the main actor (Build #395).
    private nonisolated static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("AlohaMusic/podcasts.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let file = try? JSONDecoder().decode(File.self, from: data) {
            shows = file.shows
            episodesByShow = file.episodesByShow
            progressByEpisode = file.progressByEpisode
        }
    }

    private func persist() {
        saveTask?.cancel()
        let file = File(shows: shows, episodesByShow: episodesByShow,
                        progressByEpisode: progressByEpisode)
        saveTask = Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(file) else { return }
            let url = Self.fileURL
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: Subscriptions

    func isSubscribed(_ show: PodcastShow) -> Bool {
        shows.contains { $0.id == show.id }
    }

    func show(id: String) -> PodcastShow? { shows.first { $0.id == id } }

    func subscribe(_ show: PodcastShow) {
        if let index = shows.firstIndex(where: { $0.id == show.id }) {
            shows[index] = show
        } else {
            shows.append(show)
        }
        persist()
        Task { await refresh(show) }
    }

    /// Unsubscribe, keeping the episodes and their progress.
    func unsubscribe(_ show: PodcastShow) {
        shows.removeAll { $0.id == show.id }
        persist()
    }

    // MARK: Episodes

    func episodes(of show: PodcastShow) -> [PodcastEpisode] {
        episodesByShow[show.id] ?? []
    }

    func progress(of episode: PodcastEpisode) -> PodcastProgress? {
        progressByEpisode[Self.key(episode)]
    }

    static func key(_ episode: PodcastEpisode) -> String {
        episode.showID + "|" + episode.id
    }

    /// 未听完的新集,最新在前(Views:185 fresh:
    /// recent 中 state != .played)。
    var freshEpisodes: [(show: PodcastShow, episode: PodcastEpisode)] {
        shows.flatMap { show in episodes(of: show).map { (show, $0) } }
            .filter {
                progress(of: $0.episode)?
                    .isFinished(duration: $0.episode.durationSeconds) != true
            }
            .sorted { ($0.episode.publishedAt ?? .distantPast)
                > ($1.episode.publishedAt ?? .distantPast) }
    }

    /// Up Next(Views:171-178):听了一半的按最近收听在前,
    /// 其后新集,一节目一张卡,最多 cards 张(页内截取)。
    var upNext: [(show: PodcastShow, episode: PodcastEpisode)] {
        let fresh = freshEpisodes
        let started = fresh.filter {
            progress(of: $0.episode)?
                .isPartHeard(duration: $0.episode.durationSeconds) == true
        }.sorted {
            (progress(of: $0.episode)?.updatedAt ?? .distantPast)
                > (progress(of: $1.episode)?.updatedAt ?? .distantPast)
        }
        var seen = Set<String>()
        return (started + fresh).filter { seen.insert($0.show.id).inserted }
    }

    /// The episode Continue resumes: the most recently heard
    /// part-heard one, else nil (Play Latest takes over).
    func continueEpisode(of show: PodcastShow) -> PodcastEpisode? {
        episodes(of: show)
            .filter { progress(of: $0)?.isPartHeard(duration: $0.durationSeconds) == true }
            .max { (progress(of: $0)?.updatedAt ?? .distantPast)
                < (progress(of: $1)?.updatedAt ?? .distantPast) }
    }

    func markPlayed(_ episode: PodcastEpisode, played: Bool) {
        let key = Self.key(episode)
        if played {
            var progress = progressByEpisode[key] ?? PodcastProgress()
            progress.finished = true
            progress.duration = progress.duration ?? episode.durationSeconds
            if let total = progress.duration { progress.position = total }
            progress.updatedAt = Date()
            progressByEpisode[key] = progress
        } else {
            progressByEpisode[key] = nil
        }
        persist()
    }

    /// 全部标记已听(Views:676-678 Mark All as Played)。
    func markAllPlayed(_ episodes: [PodcastEpisode]) {
        for episode in episodes {
            var progress = progressByEpisode[Self.key(episode)] ?? PodcastProgress()
            progress.finished = true
            progress.duration = progress.duration ?? episode.durationSeconds
            if let total = progress.duration { progress.position = total }
            progress.updatedAt = Date()
            progressByEpisode[Self.key(episode)] = progress
        }
        persist()
    }

    // MARK: Fetching

    /// Fetch (or refetch) a show's feed and keep its episodes.
    /// Returns the show as the feed names it, or nil on failure
    /// (the reason lands in `feedErrors`).
    @discardableResult
    func refresh(_ show: PodcastShow) async -> PodcastShow? {
        guard !refreshing.contains(show.id) else { return show }
        refreshing.insert(show.id)
        defer { refreshing.remove(show.id) }
        do {
            let fetched = try await PodcastFeed.fetch(show)
            feedErrors[show.id] = nil
            episodesByShow[show.id] = fetched.episodes
            if let index = shows.firstIndex(where: { $0.id == show.id }) {
                shows[index] = fetched.show
            }
            persist()
            return fetched.show
        } catch {
            feedErrors[show.id] = L.string("podcast.feedFailed")
            return nil
        }
    }

    func refreshAll() async {
        await withTaskGroup(of: Void.self) { group in
            for show in shows {
                group.addTask { @MainActor in await self.refresh(show) }
            }
        }
    }

    /// Resolve a pasted link — an RSS address, or an Apple
    /// Podcasts page (looked up for its feed) — to a show with
    /// its episodes fetched. Nil when neither reads.
    func resolve(link text: String) async -> PodcastShow? {
        guard let feedURL = await PodcastFeed.feedURL(forLink: text) else { return nil }
        let seed = PodcastShow(feedURLString: feedURL.absoluteString,
                               title: "", author: "", artworkURLString: nil,
                               summary: "", itunesID: nil)
        if let known = show(id: seed.id), !episodes(of: known).isEmpty {
            return known
        }
        return await refresh(seed)
    }

    // MARK: Playback

    /// Watch the player so an episode's position is kept while
    /// it plays, whichever page started it. Started once, from
    /// the podcasts page; the poll is cheap and only writes
    /// when the position actually moved.
    func attach(player: PlayerViewModel) {
        self.player = player
        guard watchTask == nil else { return }
        watchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // Heat (Jack 2026-12-19): once attached this
                // polled every 2 s forever, music included.
                // With no episode playing or watched there is
                // nothing to sample — check rarely; while an
                // episode plays, 2 s in front and 5 s behind
                // (the position is kept every 15 s below).
                // Screen-off with no episode (2026-12-20):
                // stop polling altogether until the app
                // foregrounds — an episode starting from the
                // queue in the background is picked up then,
                // and the resume point covers its position
                // meanwhile.
                let active = self?.watchedKey != nil
                    || self?.player?.currentTrack.flatMap { AlohaPodcastPlayback.ref(for: $0) } != nil
                let background = UIApplication.shared.applicationState == .background
                if background, !active {
                    for await _ in NotificationCenter.default.notifications(
                        named: UIApplication.willEnterForegroundNotification) {
                        break
                    }
                    continue
                }
                try? await Task.sleep(for: .seconds(active ? (background ? 5 : 2) : 10))
                self?.samplePlayer()
            }
        }
    }

    private func samplePlayer() {
        guard let player else { return }
        let ref = player.currentTrack.flatMap { AlohaPodcastPlayback.ref(for: $0) }
        let key = ref.map { $0.showID + "|" + $0.episodeID }
        if key != watchedKey {
            // The queue moved on: keep the outgoing episode's
            // final position (finished, when it played out).
            if let watchedKey, watchedPosition > 0 {
                record(key: watchedKey, position: watchedPosition,
                       duration: watchedDuration)
            }
            watchedKey = key
            watchedPosition = 0
            watchedDuration = nil
        }
        guard let key else { return }
        let position = player.currentTime
        let duration = player.duration > 0 ? player.duration : nil
        watchedPosition = position
        watchedDuration = duration ?? watchedDuration
        if position > 0 {
            record(key: key, position: position, duration: duration)
        }
    }

    private func record(key: String, position: Double, duration: Double?) {
        var progress = progressByEpisode[key] ?? PodcastProgress()
        // A fresh start near zero must not erase a kept place
        // before the resume seek lands.
        if position < 5, progress.position > 30, !progress.finished { return }
        let previous = progressByEpisode[key]
        progress.position = position
        if let duration { progress.duration = duration }
        progress.finished = progress.isFinished(duration: duration)
        progress.updatedAt = Date()
        // Keep the place every few seconds, not on every
        // sample; a finish always lands at once.
        if previous == nil || progress.finished != previous?.finished
            || abs(position - (previous?.position ?? 0)) >= 15 {
            progressByEpisode[key] = progress
            persist()
        }
    }

    /// Play an episode inside its list (the show's episodes, the
    /// up-next shelf, all-new), resuming where listening left
    /// off. Tapping the episode already loaded toggles pause.
    func play(_ episode: PodcastEpisode, show: PodcastShow,
              in list: [(show: PodcastShow, episode: PodcastEpisode)],
              player: PlayerViewModel) {
        attach(player: player)
        if let current = player.currentTrack,
           let ref = AlohaPodcastPlayback.ref(for: current),
           ref.showID == episode.showID, ref.episodeID == episode.id {
            player.togglePlayPause()
            return
        }
        let entries = list.isEmpty ? [(show, episode)] : list
        let tracks = entries.map { $0.episode.track(show: $0.show) }
        let index = entries.firstIndex {
            $0.episode.id == episode.id && $0.episode.showID == episode.showID
        } ?? 0
        player.playLocalTracks(tracks, at: index)
        // Resume: the own-track branch mounts the stream at
        // once, but the seek only lands once the item is ready,
        // so poll briefly for it (the player's own resume point
        // is the music history's, not the episode's).
        let resume = progress(of: episode)
        guard let resume, resume.isPartHeard(duration: episode.durationSeconds)
        else { return }
        let target = resume.position
        let videoID = tracks[index].videoId
        Task { @MainActor in
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(200))
                guard player.currentTrack?.videoId == videoID else { return }
                if player.duration > 0 || player.currentTime > 0 {
                    if player.currentTime < target - 2 {
                        player.seek(to: target)
                    }
                    return
                }
            }
        }
    }
}

// MARK: - Feed reading (RSS / Atom) and search (iTunes)

enum PodcastFeed {
    struct Fetched {
        var show: PodcastShow
        var episodes: [PodcastEpisode]
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("Aloha/1.0 (podcast)", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Fetch and parse a show's feed. The show comes back as
    /// the feed names it (search results are only a seed: the
    /// feed's own title, author and cover win).
    static func fetch(_ seed: PodcastShow) async throws -> Fetched {
        guard let url = URL(string: seed.feedURLString) else {
            throw URLError(.badURL)
        }
        let (data, response) = try await URLSession.shared.data(for: request(url))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let parser = PodcastFeedParser(showID: seed.id)
        guard parser.parse(data), !parser.episodes.isEmpty || parser.sawChannel else {
            throw URLError(.cannotParseResponse)
        }
        var show = seed
        if !parser.showTitle.isEmpty { show.title = parser.showTitle }
        if !parser.showAuthor.isEmpty { show.author = parser.showAuthor }
        if let artwork = parser.showArtwork { show.artworkURLString = artwork }
        if !parser.showSummary.isEmpty { show.summary = parser.showSummary }
        if show.title.isEmpty { show.title = url.host ?? seed.feedURLString }
        let episodes = parser.episodes
            .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        return Fetched(show: show, episodes: Array(episodes.prefix(500)))
    }

    /// The feed address a pasted link names: an Apple Podcasts
    /// page (`podcasts.apple.com/.../id123456`) is looked up,
    /// anything else is taken as the feed itself (a bare host
    /// gets https://). Nil when it reads as neither.
    static func feedURL(forLink text: String) async -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("podcast://") || value.hasPrefix("pcast://") {
            value = "https://" + String(value.dropFirst(value.hasPrefix("podcast://") ? 10 : 8))
        }
        if !value.contains("://") { value = "https://" + value }
        guard let url = URL(string: value), url.host != nil else { return nil }
        if let host = url.host, host.contains("apple.com") || host.contains("itunes.apple.com") {
            let digits = url.pathComponents.last { $0.hasPrefix("id") }
                .map { String($0.dropFirst(2)) }
            if let digits, !digits.isEmpty, digits.allSatisfy(\.isNumber),
               let show = await lookup(itunesID: digits) {
                return URL(string: show.feedURLString)
            }
            return nil
        }
        return url
    }

    // MARK: iTunes Search API

    private struct SearchResponse: Decodable {
        struct Result: Decodable {
            var collectionId: Int?
            var collectionName: String?
            var artistName: String?
            var feedUrl: String?
            var artworkUrl600: String?
            var artworkUrl100: String?
            var primaryGenreName: String?
        }
        var results: [Result]
    }

    private static func shows(from data: Data) -> [PodcastShow] {
        guard let response = try? JSONDecoder().decode(SearchResponse.self, from: data)
        else { return [] }
        return response.results.compactMap { result in
            guard let feed = result.feedUrl, !feed.isEmpty,
                  let title = result.collectionName, !title.isEmpty else { return nil }
            return PodcastShow(
                feedURLString: feed, title: title,
                author: result.artistName ?? "",
                artworkURLString: result.artworkUrl600 ?? result.artworkUrl100,
                summary: "",
                itunesID: result.collectionId.map(String.init),
                genre: result.primaryGenreName)
        }
    }

    /// Podcast search in the storefront of the interface
    /// language's region (the system's region when it has one).
    static func search(_ term: String) async throws -> [PodcastShow] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "entity", value: "podcast"),
            URLQueryItem(name: "limit", value: "30"),
            URLQueryItem(name: "term", value: term),
        ]
        if let region = Locale.current.region?.identifier {
            components.queryItems?.append(URLQueryItem(name: "country", value: region))
        }
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, _) = try await URLSession.shared.data(for: request(url))
        return shows(from: data)
    }

    static func lookup(itunesID: String) async -> PodcastShow? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [
            URLQueryItem(name: "id", value: itunesID),
            URLQueryItem(name: "entity", value: "podcast"),
        ]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(for: request(url))
        else { return nil }
        return shows(from: data).first
    }
}

/// RSS 2.0 (with the iTunes namespace) and Atom, read with
/// `XMLParser`. Only what the pages draw is kept; summaries
/// are flattened to plain text with paragraph breaks.
private final class PodcastFeedParser: NSObject, XMLParserDelegate {
    let showID: String
    private(set) var sawChannel = false
    private(set) var showTitle = ""
    private(set) var showAuthor = ""
    private(set) var showArtwork: String?
    private(set) var showSummary = ""
    private(set) var episodes: [PodcastEpisode] = []

    private var path: [String] = []
    private var text = ""
    private var inItem = false
    private var item: [String: String] = [:]
    private var itemArtwork: String?
    private var itemAudio: String?

    init(showID: String) { self.showID = showID }

    func parse(_ data: Data) -> Bool {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        return parser.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes: [String: String] = [:]) {
        let name = elementName.lowercased()
        path.append(name)
        text = ""
        switch name {
        case "channel", "feed":
            sawChannel = true
        case "item", "entry":
            inItem = true
            item = [:]
            itemArtwork = nil
            itemAudio = nil
        case "enclosure":
            if inItem, let url = attributes["url"], !url.isEmpty {
                itemAudio = url
            }
        case "itunes:image":
            if let href = attributes["href"], !href.isEmpty {
                if inItem { itemArtwork = href } else { showArtwork = href }
            }
        case "link":
            // Atom: <link rel="enclosure" href="..."/> is the
            // audio; <link rel="alternate"> the episode page.
            if inItem, attributes["rel"] == "enclosure",
               let href = attributes["href"], !href.isEmpty {
                itemAudio = href
            }
        case "media:content", "media:thumbnail":
            if let url = attributes["url"], !url.isEmpty {
                let type = attributes["type"] ?? ""
                if inItem, type.hasPrefix("audio") || name == "media:content" && itemAudio == nil {
                    if type.hasPrefix("audio") { itemAudio = url }
                }
                if name == "media:thumbnail" {
                    if inItem { itemArtwork = itemArtwork ?? url }
                    else { showArtwork = showArtwork ?? url }
                }
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer {
            if path.last == name { path.removeLast() }
            text = ""
        }
        if name == "item" || name == "entry" {
            finishItem()
            inItem = false
            return
        }
        guard !value.isEmpty else { return }
        if inItem {
            // First writer wins for the summary fields, in the
            // order the feed gives them; content:encoded (the
            // long notes) replaces a short description.
            switch name {
            case "title": item["title"] = value
            case "guid", "id": item["guid"] = item["guid"] ?? value
            case "pubdate", "published", "updated", "dc:date":
                item["date"] = item["date"] ?? value
            case "itunes:duration": item["duration"] = value
            case "description", "summary", "itunes:summary", "subtitle":
                item["summary"] = item["summary"] ?? value
            case "content:encoded", "content":
                item["summary"] = value
            case "itunes:author", "author", "dc:creator":
                item["author"] = item["author"] ?? value
            default: break
            }
        } else if name == "url", path.contains("image") {
            if showArtwork == nil { showArtwork = value }
        } else if path.count <= 3 {
            switch name {
            case "title": if showTitle.isEmpty { showTitle = value }
            case "itunes:author", "author", "dc:creator", "managingeditor":
                if showAuthor.isEmpty { showAuthor = value }
            case "description", "summary", "itunes:summary", "subtitle":
                if showSummary.isEmpty { showSummary = Self.plainText(value) }
            default: break
            }
        }
    }

    private func finishItem() {
        guard let audio = itemAudio, !audio.isEmpty,
              let title = item["title"], !title.isEmpty else { return }
        episodes.append(PodcastEpisode(
            id: item["guid"] ?? audio,
            showID: showID,
            title: title,
            summary: Self.plainText(item["summary"] ?? ""),
            audioURLString: audio,
            publishedAt: item["date"].flatMap(Self.date),
            durationSeconds: item["duration"].flatMap(Self.duration),
            artworkURLString: itemArtwork))
    }

    /// HTML notes to plain text, paragraph breaks kept.
    static func plainText(_ html: String) -> String {
        var text = html
        for tag in ["</p>", "<br>", "<br/>", "<br />", "</li>", "</div>"] {
            text = text.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: "",
                                         options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">",
                        "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                        "&nbsp;": " "]
        for (entity, plain) in entities {
            text = text.replacingOccurrences(of: entity, with: plain)
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var kept: [String] = []
        for line in lines {
            if line.isEmpty, kept.last?.isEmpty != false { continue }
            kept.append(line)
        }
        while kept.last?.isEmpty == true { kept.removeLast() }
        return String(kept.joined(separator: "\n").prefix(6000))
    }

    /// RFC 822 (RSS) and ISO 8601 (Atom) dates.
    static func date(_ value: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz",
                       "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yy HH:mm:ss Z",
                       "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    /// `itunes:duration`: seconds, MM:SS or HH:MM:SS.
    static func duration(_ value: String) -> Double? {
        let parts = value.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else {
            return Double(value)
        }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }
}

// MARK: - Cover colour (Parts:24-107 PodcastTint)

/// 封面色:20×20 降采样后取最鲜艳且占比较大的色块,
/// 压暗到白字可读(Parts:46-107 measure/shaded);
/// 按地址缓存,后台算。无色时 fallback(Parts:30)。
@MainActor @Observable
final class PodcastCoverColors {
    static let shared = PodcastCoverColors()
    static let fallback = Color(red: 0.2, green: 0.21, blue: 0.24)
    private(set) var colors: [String: Color] = [:]
    @ObservationIgnored private var loading: Set<String> = []

    func color(for urlString: String?) -> Color? {
        guard let urlString else { return nil }
        if let color = colors[urlString] { return color }
        load(urlString)
        return nil
    }

    private func load(_ urlString: String) {
        guard !loading.contains(urlString), let url = URL(string: urlString)
        else { return }
        loading.insert(urlString)
        Task.detached(priority: .utility) {
            let rgb = await Self.measure(of: url)
            await MainActor.run {
                self.loading.remove(urlString)
                if let rgb {
                    self.colors[urlString] = Color(red: rgb.0, green: rgb.1, blue: rgb.2)
                }
            }
        }
    }

    /// Parts:46-75:分箱加权,白字黑边不计。
    private nonisolated static func measure(of url: URL) async -> (Double, Double, Double)? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data)?.cgImage else { return nil }
        let side = 20
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        struct Bin { var weight = 0.0, r = 0.0, g = 0.0, b = 0.0 }
        var bins: [Int: Bin] = [:]
        var all = Bin()
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[index]) / 255
            let g = Double(pixels[index + 1]) / 255
            let b = Double(pixels[index + 2]) / 255
            all.weight += 1; all.r += r; all.g += g; all.b += b
            let high = max(r, g, b), low = min(r, g, b)
            guard high > 0.07, low < 0.9 else { continue }
            let weight = 0.25 + (high - low) / high * 1.75
            let key = Int(r * 4.99) * 25 + Int(g * 4.99) * 5 + Int(b * 4.99)
            var bin = bins[key, default: Bin()]
            bin.weight += weight; bin.r += r * weight
            bin.g += g * weight; bin.b += b * weight
            bins[key] = bin
        }
        let top = bins.values.max { $0.weight < $1.weight }
        let pick = top.map { ($0.r / $0.weight, $0.g / $0.weight, $0.b / $0.weight) }
            ?? (all.r / all.weight, all.g / all.weight, all.b / all.weight)
        return shaded(pick)
    }

    /// Parts:78-107:饱和度封顶 0.78,明度夹 0.24-0.44。
    private nonisolated static func shaded(
        _ rgb: (Double, Double, Double)) -> (Double, Double, Double) {
        let (r, g, b) = rgb
        let high = max(r, g, b), low = min(r, g, b), delta = high - low
        var hue = 0.0
        if delta > 0 {
            if high == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if high == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue = (hue < 0 ? hue + 6 : hue) / 6
        }
        let saturation = min(high > 0 ? delta / high : 0, 0.78)
        let value = min(max(high, 0.24), 0.44)
        let h = hue * 6, i = Int(h) % 6, f = h - Double(Int(h))
        let p = value * (1 - saturation)
        let q = value * (1 - saturation * f)
        let t = value * (1 - saturation * (1 - f))
        switch i {
        case 0: return (value, t, p)
        case 1: return (q, value, p)
        case 2: return (p, value, t)
        case 3: return (p, q, value)
        case 4: return (t, p, value)
        default: return (value, p, q)
        }
    }
}

// MARK: - Formatting(Views:48-66, Parts:113-135)

enum PodcastFormat {
    /// "1h 5m"(Views:54-60 PodcastText.length)。
    static func length(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
        formatter.unitsStyle = .abbreviated
        formatter.calendar?.locale = Locale(identifier: AppLanguage.resolvedLanguage())
        return formatter.string(from: max(60, seconds)) ?? ""
    }

    /// 还剩多少 / 已听完(Parts:128-135 listening)。
    static func listening(_ episode: PodcastEpisode,
                          progress: PodcastProgress?) -> String? {
        if progress?.isFinished(duration: episode.durationSeconds) == true {
            return L.string("podcast.played")
        }
        if let progress,
           progress.isPartHeard(duration: episode.durationSeconds),
           let total = episode.durationSeconds ?? progress.duration {
            return String(format: L.string("podcast.remaining"),
                          length(max(total - progress.position, 0)))
        }
        return episode.durationSeconds.map(length)
    }

    /// "Today/Yesterday/3 days ago",一周后 "Nov 9"
    /// (Parts:115-125 when)。
    static func when(_ date: Date) -> String {
        let locale = Locale(identifier: AppLanguage.resolvedLanguage())
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: Date())).day ?? 0
        if days < 7 {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            formatter.formattingContext = .beginningOfSentence
            return formatter.localizedString(
                from: DateComponents(day: -max(0, days)))
        }
        let sameYear = calendar.isDate(date, equalTo: Date(), toGranularity: .year)
        return sameYear
            ? date.formatted(.dateTime.month(.abbreviated).day().locale(locale))
            : date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
    }

    /// "1 episode / %lld episodes"(Views:771-775)。
    static func episodes(_ count: Int) -> String {
        count == 1 ? L.string("podcast.oneEpisode")
            : String(format: L.string("podcast.episodesCount"), count)
    }

    /// 单集简介去掉各集共有的开头/结尾段。
    static func notes(_ episode: PodcastEpisode,
                      among episodes: [PodcastEpisode]) -> String {
        var paragraphs = episode.summary
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard episodes.count >= 3, paragraphs.count > 1 else {
            return paragraphs.joined(separator: "\n\n")
        }
        let summaries = episodes.map {
            $0.summary.split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        while paragraphs.count > 1, let first = paragraphs.first,
              summaries.filter({ $0.first == first }).count * 2 > episodes.count {
            paragraphs.removeFirst()
        }
        while paragraphs.count > 1, let last = paragraphs.last,
              summaries.filter({ $0.last == last }).count * 2 > episodes.count {
            paragraphs.removeLast()
        }
        return paragraphs.joined(separator: "\n\n")
    }
}

// MARK: - Podcasts page
//
// 框体/布局/文案/动效逐项对照映匣 1.8.58 源码
// (App/PodcastViews.swift + App/PodcastParts.swift,下称
// Views/Parts + 行)。默认风格 (miniBarStyle != .coda)
// 严格按映匣;沉浸风格框体同映匣,皮肤换 Coda 元素
// (artwork 背景 + 节目页 AlohaCodaCollectionHeader +
// 中性色,同 Aloha 既有沉浸详情页)。Coda 无播客页,
// 播客首页/单集行无 Coda 出处,不自创版式,只换背景
// 与中性色(缺口,见交付报告)。
// 映匣共享件在两文件外、数值取 Aloha 既有对照注释:
// Layout.gutter = 16、MusicLayout.gap = 14、
// MusicLayout.art = 48、MusicLayout.rowSpacing = 2、
// pageContainer = padding 16 + maxWidth 1240、
// MusicArtwork 圆角 max(4, side * 0.12)。
// glassRowInsets / EmptyResults / PodcastDirectory.link
// 的定义不在两文件内(缺口):行内边距按 pageContainer
// 的 16,空状态按 Aloha 既有 EmptyResults 形态,链接
// 判定按 Aloha 既有 resolve 能力。

/// 映匣 PodcastMetrics iOS 值(Parts:15-17)。
private enum PodcastMetrics {
    static let tile: CGFloat = 132
    static let rowArt: CGFloat = 52
    static let mark: CGFloat = 34
    static let cardHeight: CGFloat = 224
    static let cardCover: CGFloat = 76
    static let showCover: CGFloat = 220
    static let button: CGFloat = 50
    static let cardWidth: CGFloat = 400
    static let railSpacing: CGFloat = 14
    /// Layout.gutter(iOS)。
    static let gutter: CGFloat = 16
    /// MusicLayout.gap。
    static let gap: CGFloat = 14
    /// MusicLayout.art。
    static let art: CGFloat = 48
    /// MusicLayout.rowSpacing。
    static let rowSpacing: CGFloat = 2
}

struct AlohaPodcastsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }

    private let store = PodcastStore.shared
    @State private var query = ""
    @State private var results: [PodcastShow] = []
    @State private var searched = ""
    @State private var searching = false
    @State private var searchError: String?
    @State private var openedShow: PodcastShow?
    @State private var showAllNew = false
    @State private var opening = false

    /// Up Next 卡数,一节目一张(Views:104-107)。
    private static let cards = 10
    /// 卡下新集行数(Views:106-107)。
    private static let listed = 6

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    /// 默认主题色点缀;沉浸中性 .primary(同
    /// MusicCollectionView elementAccent)。
    private var accent: Color {
        immersive ? .primary : settingsStore.settings.themeAccent
    }
    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// 输入框里是网址:feed 或 Apple Podcasts 链接
    /// (Views:109-111 typedLink;判定定义不在两文件内,
    /// 按 Aloha resolve 能力:带 scheme 或无空格的域名路径)。
    private var typedLink: URL? {
        let value = trimmedQuery
        guard !value.isEmpty, !value.contains(" ") else { return nil }
        if value.contains("://") { return URL(string: value) }
        if value.contains("."), value.contains("/") {
            return URL(string: "https://" + value)
        }
        return nil
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PodcastMetrics.rowSpacing) {
                if immersive { AlohaYingxiaCoverPlaceholder() }
                // In-page large title (Jack 2026-12-25);
                // rowSpacing 2 + 10 = the 12pt gap.
                AlohaPageLargeTitle(title: L.string("podcast.title"))
                    .padding(.bottom, 10)
                if trimmedQuery.isEmpty {
                    home
                } else {
                    search
                }
            }
            .padding(PodcastMetrics.gutter)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !immersive { ThemeBackdrop(settings: settingsStore.settings) }
        }
        // 沉浸:Coda artwork 背景,取首个节目封面(同
        // HistoryAllView AlohaHomeView.swift:3549-3550)。
        .alohaYingxiaDetailCover(
            coverURL: store.shows.first?.artworkURLString.flatMap(URL.init(string:)),
            enabled: immersive)
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // Yingxia PodcastsView.swift:141 catalogSearchable
        // (App/GlassKit.swift:11-25: drawer always shown,
        // prompt「搜索播客，或粘贴订阅源链接」) — the plain
        // .searchable here hid the bar until scroll (Jack
        // 2026-12-19: 播客页少搜索条). Pushed from the
        // home drawer, so the shared PushedSearchField
        // form (iOS 26 pinned glass, below it the always
        // drawer), both styles alike.
        .modifier(PushedSearchField(query: $query, prompt: L.string("podcast.searchPrompt")))
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await store.refreshAll() }
        .task {
            store.attach(player: viewModel.player)
            // Views:156-159 进页刷新订阅;映匣 refreshAll
            // 非强制(有过期判定),Aloha store 无过期时间,
            // 只补空的,避免每次进页全量拉 feed 发热(缺口)。
            if store.shows.contains(where: { store.episodes(of: $0).isEmpty }) {
                await store.refreshAll()
            }
        }
        .task(id: trimmedQuery) { await runSearch() }
        .navigationDestination(item: $openedShow) { show in
            PodcastShowView(show: show, viewModel: viewModel)
        }
        .navigationDestination(isPresented: $showAllNew) {
            PodcastAllNewView(viewModel: viewModel)
        }
    }

    /// Views:372-396 runSearch:600ms 防抖,链接不搜。
    private func runSearch() async {
        let term = trimmedQuery
        guard !term.isEmpty, typedLink == nil else {
            results = []; searched = ""; searching = false; searchError = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        searching = true; searchError = nil
        do {
            let found = try await PodcastFeed.search(term)
            guard !Task.isCancelled else { return }
            results = found; searched = term
        } catch {
            guard !Task.isCancelled else { return }
            results = []; searched = term
            searchError = L.string("podcast.searchFailed")
        }
        searching = false
    }

    /// Views:399-413 open:链接解析成节目再打开。
    private func openLink() {
        guard !opening else { return }
        opening = true; searchError = nil
        Task {
            defer { opening = false }
            if let show = await store.resolve(link: trimmedQuery) {
                openedShow = show
            } else {
                searchError = L.string("podcast.addFailed")
            }
        }
    }

    // MARK: Home(Views:183-236)

    @ViewBuilder private var home: some View {
        if store.shows.isEmpty {
            invitation
        } else {
            let fresh = store.freshEpisodes
            let upNext = Array(store.upNext.prefix(Self.cards))
            let carded = Set(upNext.map { PodcastStore.key($0.episode) })
            let rest = fresh.filter { !carded.contains(PodcastStore.key($0.episode)) }
            HStack {
                sectionTitle(L.string("podcast.myShows"))
                Spacer()
                if !store.refreshing.isEmpty { AlohaLoadingMark(size: 18) }
            }
            PodcastRail {
                ForEach(store.shows) { show in
                    Button { openedShow = show } label: {
                        PodcastShowTile(
                            show: show,
                            failed: store.feedErrors[show.id] != nil
                                && store.episodes(of: show).isEmpty,
                            amber: settingsStore.settings.themeAmber)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            Task { await store.refresh(show) }
                        } label: {
                            Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
                        }
                        Divider()
                        Button(role: .destructive) {
                            store.unsubscribe(show)
                        } label: {
                            Label(L.string("podcast.unsubscribe"), menuIcon: "minus.circle")
                        }
                    }
                }
            }
            .padding(.bottom, 20)
            if !upNext.isEmpty {
                sectionTitle(L.string("podcast.upNext"))
                PodcastRail(spacing: 12) {
                    ForEach(upNext.indices, id: \.self) { index in
                        PodcastUpNextCard(entry: upNext[index], queue: upNext,
                                          viewModel: viewModel)
                            .containerRelativeFrame(.horizontal) { length, _ in
                                min(length - PodcastMetrics.gutter * 2 - 28,
                                    PodcastMetrics.cardWidth)
                            }
                    }
                }
                .padding(.bottom, 20)
            }
            if !rest.isEmpty {
                Button { showAllNew = true } label: {
                    HStack(spacing: 8) {
                        sectionTitle(L.string("podcast.allNew"))
                        Text("\(fresh.count)")
                            .font(.title3).monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(Array(rest.prefix(Self.listed)).indices, id: \.self) { index in
                    PodcastEpisodeRow(
                        entry: rest[index], viewModel: viewModel,
                        list: Array(rest.prefix(50)), showsCover: true,
                        accent: accent, immersive: immersive)
                }
            }
        }
    }

    /// Views:233-235 sectionTitle。
    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.title3.weight(.bold))
            .foregroundStyle(.primary)
            .accessibilityAddTraits(.isHeader)
    }

    /// 无订阅邀请(Views:239-268)。
    private var invitation: some View {
        VStack(spacing: 14) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(accent)
                .frame(width: 84, height: 84)
                .glassSurface(.regular, in: Circle())
                .padding(.bottom, 4)
            Text(L.string("podcast.emptyTitle")).font(.title3.weight(.bold))
            Text(L.string("podcast.emptyNote"))
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 320)
            let topics = ["podcast.topic.news", "podcast.topic.tech",
                          "podcast.topic.business", "podcast.topic.history",
                          "podcast.topic.comedy"]
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ForEach(topics, id: \.self, content: topic) }
                VStack(spacing: 8) {
                    HStack(spacing: 8) { ForEach(topics.prefix(3), id: \.self, content: topic) }
                    HStack(spacing: 8) { ForEach(topics.suffix(2), id: \.self, content: topic) }
                }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }

    private func topic(_ key: String) -> some View {
        Button { query = L.string(key) } label: {
            Text(L.string(key))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary).lineLimit(1)
                .padding(.horizontal, 16).frame(height: 36)
                .glassSurface(.regular, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Search(Views:318-370)

    @ViewBuilder private var search: some View {
        if let link = typedLink {
            Button { openLink() } label: {
                HStack(spacing: PodcastMetrics.gap) {
                    SectionGlyph(icon: "link", tint: .blue, size: PodcastMetrics.art)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L.string("podcast.openFeed"))
                            .font(.headline).foregroundStyle(.primary)
                        Text(link.host ?? link.absoluteString)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if opening { AlohaLoadingMark(size: 18) }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(opening)
            if let searchError {
                Text(searchError).font(.subheadline)
                    .foregroundStyle(.secondary).padding(.top, 8)
            }
        } else {
            if searching && results.isEmpty {
                AlohaLoadingMark(size: 28).frame(maxWidth: .infinity).padding(.vertical, 40)
            } else if let searchError {
                PodcastEmptyResults(symbol: "exclamationmark.triangle",
                                    title: L.string("podcast.couldntSearch"),
                                    message: searchError)
            } else if results.isEmpty, searched == trimmedQuery, !searching {
                PodcastEmptyResults(symbol: "magnifyingglass",
                                    title: L.string("podcast.noResultsTitle"),
                                    message: L.string("podcast.noResultsHint"))
            }
            ForEach(results) { show in
                Button { openedShow = show } label: {
                    PodcastShowLabel(show: show,
                                     subscribed: store.isSubscribed(show),
                                     accent: accent,
                                     amber: settingsStore.settings.themeAmber)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 映匣 EmptyResults 的 Aloha 形态(定义不在两文件内):
/// 玻璃圆盘 + 标题 + 说明,同搜索页 emptyState。
private struct PodcastEmptyResults: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 84, height: 84)
                .glassSurface(.regular, in: Circle())
                .padding(.bottom, 4)
            Text(title).font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }
}

/// 节目行:封面、名、作者(Views:407-430 PodcastShowLabel)。
private struct PodcastShowLabel: View {
    let show: PodcastShow
    var subscribed = false
    var failed = false
    let accent: Color
    let amber: Color

    var body: some View {
        HStack(spacing: PodcastMetrics.gap) {
            PodcastCover(urlString: show.artworkURLString, side: PodcastMetrics.art)
            VStack(alignment: .leading, spacing: 3) {
                Text(show.title).font(.headline).lineLimit(1)
                    .foregroundStyle(.primary)
                if failed {
                    Text(L.string("podcast.couldntRefresh"))
                        .font(.subheadline).foregroundStyle(amber).lineLimit(1)
                } else if !show.author.isEmpty || show.genre != nil {
                    // 作者 · 分类 (Yingxia PodcastViews.swift:359)
                    Text([show.author.isEmpty ? nil : show.author, show.genre]
                        .compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if subscribed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(accent)
                    .accessibilityLabel(L.string("podcast.subscribed"))
            }
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// 横向 rail,贴页面边缘、吸附对齐(Parts:144-157)。
private struct PodcastRail<Content: View>: View {
    var spacing: CGFloat = PodcastMetrics.railSpacing
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: spacing) { content }
                .padding(.vertical, 8)
                .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, PodcastMetrics.gutter, for: .scrollContent)
        .padding(.horizontal, -PodcastMetrics.gutter)
    }
}

/// rail 上的节目:大封面 + 名字(Parts:160-174)。
private struct PodcastShowTile: View {
    let show: PodcastShow
    var failed = false
    let amber: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PodcastCover(urlString: show.artworkURLString, side: PodcastMetrics.tile)
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
            Text(show.title).font(.subheadline.weight(.medium))
                .foregroundStyle(.primary).lineLimit(1)
            if failed {
                Text(L.string("podcast.couldntRefresh"))
                    .font(.caption).foregroundStyle(amber).lineLimit(1)
            }
        }
        .frame(width: PodcastMetrics.tile, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// 封面:圆角 max(4, side * 0.12)(MusicArtwork 规则),
/// 占位主题淡色 + 播客符号(Parts 各处 symbol)。
struct PodcastCover: View {
    let urlString: String?
    var side: CGFloat
    var cornerRadius: CGFloat? = nil

    var body: some View {
        CachedCoverImage(url: urlString.flatMap(URL.init(string:))) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color.secondary.opacity(0.15)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: side * 0.32))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(
            cornerRadius: cornerRadius ?? max(4, side * 0.12),
            style: .continuous))
    }
}

// MARK: - Up Next 卡(Parts:180-225)与播放胶囊(Parts:229-290)

private struct PodcastUpNextCard: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    let queue: [(show: PodcastShow, episode: PodcastEpisode)]
    @ObservedObject var viewModel: AlohaViewModel
    private let store = PodcastStore.shared
    private let colors = PodcastCoverColors.shared
    @State private var showingNotes = false

    private var show: PodcastShow { entry.show }
    private var episode: PodcastEpisode { entry.episode }
    private var progress: PodcastProgress? { store.progress(of: episode) }
    private var isCurrent: Bool {
        guard let track = viewModel.player.currentTrack,
              let ref = AlohaPodcastPlayback.ref(for: track) else { return false }
        return ref.showID == episode.showID && ref.episodeID == episode.id
    }

    var body: some View {
        // tint 取节目封面(Views:207),无则单集封面。
        let tint = colors.color(for: show.artworkURLString ?? episode.artworkURLString)
        Button {
            store.play(episode, show: show, in: queue, player: viewModel.player)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    PodcastCover(urlString: episode.artworkURLString ?? show.artworkURLString,
                                 side: PodcastMetrics.cardCover)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(show.title.uppercased())
                            .font(.caption.weight(.semibold)).tracking(0.4)
                            .lineLimit(2).opacity(0.75)
                        if let date = episode.publishedAt {
                            Text(PodcastFormat.when(date))
                                .font(.caption).opacity(0.6).lineLimit(1)
                        }
                    }
                }
                Text(episode.title).font(.headline).lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 12)
                Spacer(minLength: 10)
                PodcastPlayPill(episode: episode, progress: progress,
                                current: isCurrent, player: viewModel.player,
                                inverted: false)
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(height: PodcastMetrics.cardHeight)
            .background {
                let color = tint ?? PodcastCoverColors.fallback
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(
                        colors: [color.blend(with: .white, by: 0.06),
                                 color.blend(with: .black, by: 0.3)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                    }
            }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .animation(.easeInOut(duration: 0.35), value: tint == nil)
        }
        .buttonStyle(.plain)
        .contextMenu {
            PodcastEpisodeMenu(entry: entry, viewModel: viewModel) {
                showingNotes = true
            }
        }
        .sheet(isPresented: $showingNotes) { PodcastNotesView(entry: entry) }
        .accessibilityElement(children: .combine)
    }
}

/// 播放胶囊(Parts:229-290):白底黑字(卡/深色节目页),
/// inverted 时黑底白字(浅色节目页);带标题时时间半透明,
/// 无标题且听了一半时显 26×4 进度小条。
private struct PodcastPlayPill: View {
    let episode: PodcastEpisode
    let progress: PodcastProgress?
    let current: Bool
    let player: PlayerViewModel
    var inverted: Bool
    var title: String? = nil
    var height: CGFloat = 34
    var stretches = false

    var body: some View {
        let playing = current && player.isPlaying
        let ink: Color = inverted ? .white : .black
        let partHeard = progress?.isPartHeard(duration: episode.durationSeconds) == true
        HStack(spacing: 7) {
            Group {
                if current && player.isResolving {
                    AlohaLoadingMark(size: 18, color: ink)
                } else {
                    Image(systemName: playing ? "waveform" : "play.fill")
                        .symbolEffect(.variableColor.iterative, isActive: playing)
                }
            }
            .frame(width: 18)
            if let title { Text(title) }
            if title == nil, partHeard, let progress {
                let fraction = progress.fraction(duration: episode.durationSeconds)
                Capsule().fill(ink.opacity(0.18)).frame(width: 26, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(ink).frame(width: max(4, 26 * fraction))
                    }
            }
            if let time = PodcastFormat.listening(episode, progress: progress) {
                Text(time).monospacedDigit().opacity(title == nil ? 1 : 0.6)
            }
        }
        .font(height > 40 ? .body.weight(.semibold) : .subheadline.weight(.semibold))
        .lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(ink)
        .padding(.horizontal, height > 40 ? 20 : 14)
        .frame(maxWidth: stretches ? .infinity : nil)
        .frame(height: height)
        .background(Capsule().fill(inverted ? Color.black : Color.white))
        .contentShape(Capsule())
    }
}

// MARK: - 单集行(Parts:296-407)

struct PodcastEpisodeRow: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    @ObservedObject var viewModel: AlohaViewModel
    let list: [(show: PodcastShow, episode: PodcastEpisode)]
    var showsCover = false
    let accent: Color
    var immersive = false

    private let store = PodcastStore.shared
    @State private var showingNotes = false

    private var show: PodcastShow { entry.show }
    private var episode: PodcastEpisode { entry.episode }
    private var progress: PodcastProgress? { store.progress(of: episode) }
    private var finished: Bool {
        progress?.isFinished(duration: episode.durationSeconds) == true
    }
    private var partHeard: Bool {
        progress?.isPartHeard(duration: episode.durationSeconds) == true
    }
    private var unplayed: Bool { !finished && !partHeard }
    private var isCurrent: Bool {
        guard let track = viewModel.player.currentTrack,
              let ref = AlohaPodcastPlayback.ref(for: track) else { return false }
        return ref.showID == episode.showID && ref.episodeID == episode.id
    }

    private var meta: String {
        var parts: [String] = []
        if showsCover { parts.append(show.title) }
        if let date = episode.publishedAt { parts.append(PodcastFormat.when(date)) }
        if let listening = PodcastFormat.listening(episode, progress: progress) {
            parts.append(listening)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Button {
            store.play(episode, show: show, in: list, player: viewModel.player)
        } label: {
            HStack(alignment: .center, spacing: PodcastMetrics.gap) {
                if showsCover {
                    PodcastCover(urlString: episode.artworkURLString ?? show.artworkURLString,
                                 side: PodcastMetrics.rowArt)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(episode.title).font(.body.weight(.semibold))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .foregroundStyle(finished ? .secondary : .primary)
                    HStack(spacing: 6) {
                        if unplayed {
                            Circle().fill(accent).frame(width: 7, height: 7)
                                .accessibilityLabel(L.string("podcast.unplayed"))
                        }
                        Text(meta).font(.subheadline).monospacedDigit()
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                PodcastPlayMark(episode: episode, progress: progress,
                                current: isCurrent, player: viewModel.player,
                                accent: accent)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(immersive ? Color.primary.opacity(0.06) : Color(.separator))
                .frame(height: 0.5)
                .padding(.leading, showsCover
                         ? PodcastMetrics.rowArt + PodcastMetrics.gap : 0)
        }
        .contextMenu {
            PodcastEpisodeMenu(entry: entry, viewModel: viewModel) {
                showingNotes = true
            }
        }
        .sheet(isPresented: $showingNotes) { PodcastNotesView(entry: entry) }
        .accessibilityElement(children: .combine)
    }
}

/// 行尾圆标(Parts:350-379):播放/波形/对勾 + 进度环。
private struct PodcastPlayMark: View {
    let episode: PodcastEpisode
    let progress: PodcastProgress?
    let current: Bool
    let player: PlayerViewModel
    let accent: Color

    var body: some View {
        let playing = current && player.isPlaying
        let finished = progress?.isFinished(duration: episode.durationSeconds) == true
        let partHeard = progress?.isPartHeard(duration: episode.durationSeconds) == true
        let size = PodcastMetrics.mark
        ZStack {
            Circle().fill(Color.primary.opacity(0.08))
            if partHeard, let progress {
                Circle()
                    .trim(from: 0, to: max(0.03, progress.fraction(duration: episode.durationSeconds)))
                    .stroke(accent, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(size * 0.035)
            }
            if current && player.isResolving {
                AlohaLoadingMark(size: 18)
            } else {
                Image(systemName: playing ? "waveform" : finished ? "checkmark" : "play.fill")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(current ? accent : .primary)
                    .symbolEffect(.variableColor.iterative, isActive: playing)
                    .offset(x: !playing && !finished ? size * 0.03 : 0)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 单集菜单(Parts:382-407):播放/下一首播放/标记/简介。
private struct PodcastEpisodeMenu: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    @ObservedObject var viewModel: AlohaViewModel
    let showNotes: () -> Void
    private let store = PodcastStore.shared

    var body: some View {
        let finished = store.progress(of: entry.episode)?
            .isFinished(duration: entry.episode.durationSeconds) == true
        Button {
            store.play(entry.episode, show: entry.show, in: [entry],
                       player: viewModel.player)
        } label: {
            Label(L.string("player.play"), menuIcon: "play.fill")
        }
        Button {
            viewModel.player.playNext(track: entry.episode.track(show: entry.show))
        } label: {
            Label(L.string("search.playNext"),
                  menuIcon: "text.line.first.and.arrowtriangle.forward")
        }
        if finished {
            Button { store.markPlayed(entry.episode, played: false) } label: {
                Label(L.string("podcast.markUnplayed"), menuIcon: "circle")
            }
        } else {
            Button { store.markPlayed(entry.episode, played: true) } label: {
                Label(L.string("podcast.markPlayed"), menuIcon: "checkmark.circle")
            }
        }
        if !entry.episode.summary.isEmpty {
            Divider()
            Button { showNotes() } label: {
                Label(L.string("podcast.episodeNotes"), menuIcon: "doc.text")
            }
        }
    }
}

/// 单集简介 sheet(Parts:442-476)。
private struct PodcastNotesView: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    @Environment(\.dismiss) private var dismiss
    private let store = PodcastStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        PodcastCover(
                            urlString: entry.episode.artworkURLString
                                ?? entry.show.artworkURLString,
                            side: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.show.title)
                                .font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text([entry.episode.publishedAt.map(PodcastFormat.when),
                                  entry.episode.durationSeconds.map(PodcastFormat.length)]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Text(entry.episode.title).font(.title3.weight(.bold))
                    let notes = PodcastFormat.notes(
                        entry.episode, among: store.episodes(of: entry.show))
                    if !notes.isEmpty {
                        Text(notes).font(.body).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 全部新集(Views:779-805)

private struct PodcastAllNewView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private let store = PodcastStore.shared

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    var body: some View {
        let fresh = store.freshEpisodes
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PodcastMetrics.rowSpacing) {
                if immersive { AlohaYingxiaCoverPlaceholder() }
                // In-page large title (Jack 2026-12-25);
                // rowSpacing 2 + 10 = the 12pt gap.
                AlohaPageLargeTitle(title: L.string("podcast.newEpisodes"))
                    .padding(.bottom, 10)
                if fresh.isEmpty {
                    PodcastEmptyResults(symbol: "checkmark.circle",
                                        title: L.string("podcast.allCaughtUp"),
                                        message: L.string("podcast.allCaughtUpNote"))
                }
                ForEach(fresh.indices, id: \.self) { index in
                    PodcastEpisodeRow(
                        entry: fresh[index], viewModel: viewModel, list: fresh,
                        showsCover: true,
                        accent: immersive ? .primary
                            : settingsStore.settings.themeAccent,
                        immersive: immersive)
                }
            }
            .padding(PodcastMetrics.gutter)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .background {
            if !immersive { ThemeBackdrop(settings: settingsStore.settings) }
        }
        .alohaYingxiaDetailCover(
            coverURL: fresh.first?.show.artworkURLString.flatMap(URL.init(string:)),
            enabled: immersive)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await store.refreshAll() }
    }
}

// MARK: - 节目页(Views:436-686;沉浸换 Coda header)

struct PodcastShowView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }

    private let store = PodcastStore.shared
    private let colors = PodcastCoverColors.shared
    @State private var seed: PodcastShow
    @State private var loading = false
    @State private var expanded = false
    @State private var titleInView = true
    @State private var confirmsUnsubscribe = false
    @State private var filter = ""

    init(show: PodcastShow, viewModel: AlohaViewModel) {
        _seed = State(initialValue: show)
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var show: PodcastShow { store.show(id: seed.id) ?? seed }
    private var episodes: [PodcastEpisode] { store.episodes(of: show) }
    private var subscribed: Bool { store.isSubscribed(show) }
    private var accent: Color {
        immersive ? .primary : settingsStore.settings.themeAccent
    }
    /// Views:457-465 wide:regular 尺寸类走横排 header。
    private var wide: Bool { horizontalSizeClass == .regular }
    private var list: [(show: PodcastShow, episode: PodcastEpisode)] {
        episodes.map { (show, $0) }
    }
    /// 沉浸 header 搜索过滤(Coda displayedTracks 形态)。
    private var displayed: [(show: PodcastShow, episode: PodcastEpisode)] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard immersive, !query.isEmpty else { return list }
        return list.filter { $0.episode.title.localizedCaseInsensitiveContains(query) }
    }
    /// 胶囊播的那集:听了一半的,否则最新未听,否则最新
    /// (Views:570-574)。
    private var nextEpisode: PodcastEpisode? {
        episodes.first {
            store.progress(of: $0)?.isPartHeard(duration: $0.durationSeconds) == true
        } ?? episodes.first {
            store.progress(of: $0)?.isFinished(duration: $0.durationSeconds) != true
                && store.progress(of: $0)?.isPartHeard(duration: $0.durationSeconds) != true
        } ?? episodes.first
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PodcastMetrics.rowSpacing) {
                if immersive {
                    immersiveHeader.padding(.bottom, 12)
                } else {
                    header.padding(.bottom, 24)
                }
                if episodes.isEmpty {
                    if loading || store.refreshing.contains(show.id) {
                        AlohaLoadingMark(size: 28).frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    } else if let error = store.feedErrors[show.id] {
                        PodcastEmptyResults(
                            symbol: "exclamationmark.triangle",
                            title: L.string("podcast.couldntLoad"), message: error)
                    } else {
                        PodcastEmptyResults(
                            symbol: "dot.radiowaves.left.and.right",
                            title: L.string("podcast.noEpisodes"),
                            message: L.string("podcast.noEpisodesNote"))
                    }
                }
                if !episodes.isEmpty, !immersive {
                    // Views:524-528 单集数标题。
                    Text(PodcastFormat.episodes(episodes.count))
                        .font(.title3.weight(.bold)).monospacedDigit()
                        .accessibilityAddTraits(.isHeader)
                }
                if immersive, !episodes.isEmpty, displayed.isEmpty {
                    // Coda 空过滤态(AlbumDetailView.swift:98-102,
                    // 同 MusicCollectionView 沉浸)。
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40, weight: .regular))
                            .foregroundStyle(.tertiary)
                        Text(L.string("podcast.noMatchingEpisodes")).font(.headline)
                        Text(L.string("podcast.noMatchingEpisodesHint"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 180)
                }
                ForEach(displayed.indices, id: \.self) { index in
                    PodcastEpisodeRow(entry: displayed[index], viewModel: viewModel,
                                      list: displayed, accent: accent,
                                      immersive: immersive)
                        .padding(.horizontal, immersive ? 8 : 0)
                }
            }
            .padding(immersive ? 0 : PodcastMetrics.gutter)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                if !immersive { backdrop }
            }
        }
        .coordinateSpace(name: "podcastShow")
        .background {
            if !immersive { ThemeBackdrop(settings: settingsStore.settings) }
        }
        // 沉浸:Coda artwork 背景(同既有沉浸详情页)。
        .alohaYingxiaDetailCover(
            coverURL: show.artworkURLString.flatMap(URL.init(string:)),
            enabled: immersive)
        .alohaDetailSearchDrawer(filter: $filter, enabled: immersive)
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await load(force: true) }
        .task { await load(force: false) }
        // Views:537-541:标题为节目名,只有取消订阅一项。
        .confirmationDialog(show.title, isPresented: $confirmsUnsubscribe,
                            titleVisibility: .visible) {
            Button(L.string("podcast.unsubscribe"), role: .destructive) {
                unsubscribe()
            }
        }
    }

    private func load(force: Bool) async {
        store.attach(player: viewModel.player)
        if !force, subscribed, !episodes.isEmpty { return }
        loading = true
        defer { loading = false }
        if let fetched = await store.refresh(show) { seed = fetched }
    }

    /// 取消订阅保留单集与进度(Views:557-564 弹簧)。
    private func unsubscribe() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
            store.unsubscribe(show)
        }
    }

    private func playNext() {
        guard let nextEpisode else { return }
        store.play(nextEpisode, show: show, in: [(show, nextEpisode)],
                   player: viewModel.player)
    }

    // MARK: 默认 header(Views:578-686)

    /// 封面色从页顶渐隐(Views:580-596)。
    private var backdrop: some View {
        let color = colors.color(for: show.artworkURLString) ?? .clear
        let strength = scheme == .dark ? 1.0 : 0.45
        return LinearGradient(
            stops: [.init(color: color.opacity(0.95 * strength), location: 0),
                    .init(color: color.opacity(0.6 * strength), location: 0.42),
                    .init(color: color.opacity(0), location: 1)],
            startPoint: .top, endPoint: .bottom)
            .frame(height: 800)
            .offset(y: -320)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(.easeInOut(duration: 0.5),
                       value: colors.color(for: show.artworkURLString) == nil)
    }

    @ViewBuilder private var header: some View {
        let art = PodcastCover(urlString: show.artworkURLString,
                               side: PodcastMetrics.showCover)
            .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
        VStack(alignment: wide ? .leading : .center, spacing: 18) {
            if wide {
                HStack(alignment: .bottom, spacing: 26) {
                    art
                    VStack(alignment: .leading, spacing: 16) {
                        titleBlock(alignment: .leading)
                        actions
                    }
                    Spacer(minLength: 0)
                }
            } else {
                art.padding(.top, 6)
                titleBlock(alignment: .center)
                actions
            }
            summaryBlock
        }
        .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
    }

    private func titleBlock(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(show.title)
                .font(wide ? .largeTitle.weight(.bold) : .title2.weight(.bold))
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .lineLimit(3)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: PodcastTitleOffsetKey.self,
                            value: geometry.frame(in: .named("podcastShow")).maxY)
                    }
                }
                .onPreferenceChange(PodcastTitleOffsetKey.self) { maxY in
                    // Views:618 onScrolledIntoView(0.01):
                    // 大标题滚出才显导航标题。
                    titleInView = maxY > 0
                }
            if !show.author.isEmpty {
                Text(show.author)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary).lineLimit(2)
                    .multilineTextAlignment(alignment == .center ? .center : .leading)
            }
        }
    }

    /// 简介 3 行 + 更多/收起(Views:613-620)。
    @ViewBuilder private var summaryBlock: some View {
        let summary = show.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !summary.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(expanded ? nil : 3)
                Button(L.string(expanded ? "podcast.showLess" : "podcast.showMore")) {
                    withAnimation(.smooth(duration: 0.25)) { expanded.toggle() }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(settingsStore.settings.themeAccent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 白胶囊 + 订阅玻璃件 + ⋯(Views:641-686)。
    @ViewBuilder private var actions: some View {
        let size = PodcastMetrics.button
        HStack(spacing: 10) {
            if let nextEpisode {
                let progress = store.progress(of: nextEpisode)
                let resumes = progress?.isPartHeard(
                    duration: nextEpisode.durationSeconds) == true
                let finished = progress?.isFinished(
                    duration: nextEpisode.durationSeconds) == true
                Button { playNext() } label: {
                    PodcastPlayPill(
                        episode: nextEpisode,
                        progress: finished ? nil : progress,
                        current: isCurrent(nextEpisode),
                        player: viewModel.player,
                        inverted: scheme == .light,
                        title: L.string(resumes ? "podcast.continuePlaying"
                                                : "podcast.playLatest"),
                        height: size, stretches: !wide)
                }
                .buttonStyle(.plain)
            }
            if subscribed {
                Button { confirmsUnsubscribe = true } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.34, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: size, height: size)
                        .glassSurface(.regular, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                .accessibilityLabel(L.string("podcast.subscribed"))
                .accessibilityHint(L.string("podcast.unsubscribe"))
            } else {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                        store.subscribe(show)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: size * 0.32, weight: .bold))
                        Text(L.string("podcast.subscribe"))
                    }
                    .font(.body.weight(.semibold)).foregroundStyle(.primary)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 18).frame(height: size)
                    .glassSurface(.regular, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            Menu {
                Button {
                    Task { await load(force: true) }
                } label: {
                    Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
                }
                if subscribed {
                    Button { store.markAllPlayed(episodes) } label: {
                        Label(L.string("podcast.markAllPlayed"),
                              menuIcon: "text.badge.checkmark")
                    }
                    .disabled(episodes.isEmpty)
                    Divider()
                    Button(role: .destructive) { unsubscribe() } label: {
                        Label(L.string("podcast.unsubscribe"),
                              menuIcon: "minus.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: size * 0.34, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: size, height: size)
                    .glassSurface(.regular, in: Circle())
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(L.string("podcast.more"))
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.72),
                   value: subscribed)
        .frame(maxWidth: wide ? nil : 520)
    }

    private func isCurrent(_ episode: PodcastEpisode) -> Bool {
        guard let track = viewModel.player.currentTrack,
              let ref = AlohaPodcastPlayback.ref(for: track) else { return false }
        return ref.showID == episode.showID && ref.episodeID == episode.id
    }

    /// Pause detection: an episode of this show is current.
    private var isThisShowCurrent: Bool {
        guard let track = viewModel.player.currentTrack,
              let ref = AlohaPodcastPlayback.ref(for: track) else { return false }
        return ref.showID == show.id
    }

    // MARK: 沉浸 header(Coda collection header,同既有沉浸详情页)

    private var immersiveHeader: some View {
        VStack(spacing: 0) {
            AlohaCodaCollectionHeader(
                coverURL: show.artworkURLString.flatMap(URL.init(string:)),
                title: show.title,
                subtitle: show.author.isEmpty
                    ? L.string("podcast.title") : show.author,
                metadata: PodcastFormat.episodes(episodes.count),
                filter: $filter,
                searchPlaceholderKey: "podcast.searchInShow",
                searchDisabled: episodes.isEmpty,
                isSaved: subscribed,
                canSave: true,
                onToggleSaved: {
                    if subscribed { confirmsUnsubscribe = true }
                    else { store.subscribe(show) }
                },
                canPlay: nextEpisode != nil,
                showsPause: isThisShowCurrent && viewModel.player.isPlaying,
                onPlay: {
                    if isThisShowCurrent {
                        viewModel.player.togglePlayPause()
                    } else {
                        playNext()
                    }
                },
                accent: .primary,
                yingxiaCover: true
            ) {
                Button {
                    Task { await load(force: true) }
                } label: {
                    Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
                }
                if subscribed {
                    Button { store.markAllPlayed(episodes) } label: {
                        Label(L.string("podcast.markAllPlayed"),
                              menuIcon: "text.badge.checkmark")
                    }
                    .disabled(episodes.isEmpty)
                    Divider()
                    Button(role: .destructive) { unsubscribe() } label: {
                        Label(L.string("podcast.unsubscribe"),
                              menuIcon: "minus.circle")
                    }
                }
            }
            // Coda 无播客简介位(缺口):简介保留映匣形态
            // (Views:613-620),沉浸内边距同 Coda header 20。
            summaryBlock
                .padding(.horizontal, 20)
                .padding(.top, 16)
        }
    }
}

private struct PodcastTitleOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = min(value, nextValue())
    }
}
