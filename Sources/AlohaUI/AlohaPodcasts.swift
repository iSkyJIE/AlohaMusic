import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Podcasts (Yingxia 1.8.58, PR #8107)
//
// The podcast page and everything behind it, per the Yingxia
// 1.8.58 PR #8107 description Jack named as the source:
// - Page: my shows as a row of large rounded covers with names
//   (refresh / unsubscribe in the menu), an up-next shelf of
//   wide cards (one episode per show — half-heard first, then
//   the newest — on the cover's own colour: cover, small
//   uppercase show name, relative date, three-line title, a
//   white play capsule with the length or what is left, a thin
//   progress line), all-new episodes "N ›" with at most six
//   rows, and with no shows an invitation plus five topic
//   capsules (news, tech, business, history, comedy) that fill
//   the search.
// - Episode row: semibold two-line title, one secondary line
//   (show · date · length/left), an unplayed dot, and at the
//   right a round play mark with a progress ring / the playing
//   waveform / a finished check; tapping the playing episode
//   pauses it; no summary in the row.
// - The episode-notes menu item opens a sheet with the summary
//   minus the opening/closing most episodes share.
// - Show page: large cover over a soft gradient of the cover's
//   colour, title and author, a white main capsule (▶ Continue
//   with what is left / Play Latest Episode), a ＋ Subscribe
//   glass capsule that folds to a round glass check once
//   subscribed (tapping it asks before unsubscribing), a ⋯
//   glass round button, the navigation title only once the
//   header has scrolled away, and unsubscribing keeps the
//   episodes (and their progress).
// - Cover colour: averaged from a 20×20 downscale in the
//   background and cached.
//
// Wiring is Aloha's: search is the iTunes Search API
// (media=podcast), a pasted RSS or Apple Podcasts link adds a
// show, subscriptions / the episode cache / progress persist
// in one JSON file in Application Support, and an episode
// plays as an own track (`AlohaPodcastPlayback`) through
// `PlayerViewModel.playLocalTracks`, so the queue, mini bar,
// Lock Screen and player styles take it as any other track.
// Normal text and icons stay primary/secondary; the theme
// accent only marks selection/highlight (the unplayed dot,
// the progress ring), as everywhere in Aloha.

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

    /// One episode per subscribed show for the up-next shelf:
    /// the part-heard one first (the most recently heard when a
    /// show has several), else the newest unplayed. A show
    /// whose episodes are all finished contributes nothing.
    var upNext: [(show: PodcastShow, episode: PodcastEpisode)] {
        shows.compactMap { show in
            let episodes = episodes(of: show)
            let partHeard = episodes
                .filter { progress(of: $0)?.isPartHeard(duration: $0.durationSeconds) == true }
                .max { (progress(of: $0)?.updatedAt ?? .distantPast)
                    < (progress(of: $1)?.updatedAt ?? .distantPast) }
            if let partHeard { return (show, partHeard) }
            let newest = episodes.first {
                progress(of: $0)?.isFinished(duration: $0.durationSeconds) != true
            }
            return newest.map { (show, $0) }
        }
    }

    /// Every subscribed show's episodes, newest first — the
    /// all-new list (its count is the header's N).
    var allNew: [(show: PodcastShow, episode: PodcastEpisode)] {
        shows.flatMap { show in episodes(of: show).map { (show, $0) } }
            .sorted { ($0.episode.publishedAt ?? .distantPast)
                > ($1.episode.publishedAt ?? .distantPast) }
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
                let active = self?.watchedKey != nil
                    || self?.player?.currentTrack.flatMap { AlohaPodcastPlayback.ref(for: $0) } != nil
                let background = UIApplication.shared.applicationState == .background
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
                itunesID: result.collectionId.map(String.init))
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

// MARK: - Cover colour (20×20, background, cached)

/// The cover's own colour for the up-next cards and the show
/// header gradient: the artwork downscaled to 20×20 off the
/// main thread and averaged, cached by address (PR #8107).
@MainActor @Observable
final class PodcastCoverColors {
    static let shared = PodcastCoverColors()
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
            let rgb = await Self.averageColor(of: url)
            await MainActor.run {
                self.loading.remove(urlString)
                if let rgb {
                    self.colors[urlString] = Color(red: rgb.0, green: rgb.1, blue: rgb.2)
                }
            }
        }
    }

    private nonisolated static func averageColor(of url: URL) async -> (Double, Double, Double)? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data)?.cgImage else { return nil }
        let side = 20
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            // Skip transparent and near-white pixels: a white
            // margin must not wash the card out.
            guard pixels[index + 3] > 200 else { continue }
            let r = Double(pixels[index]), g = Double(pixels[index + 1]),
                b = Double(pixels[index + 2])
            if r > 245, g > 245, b > 245 { continue }
            red += r; green += g; blue += b; count += 1
        }
        guard count > 0 else { return nil }
        // Deepen a little so white text reads on it.
        let deepen = 0.82
        return (red / count / 255 * deepen,
                green / count / 255 * deepen,
                blue / count / 255 * deepen)
    }
}

// MARK: - Formatting

enum PodcastFormat {
    /// "1 h 5 min" / "42 min" / "3 min", in the interface language.
    static func duration(_ seconds: Double) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 1)
        if minutes >= 60 {
            return String(format: L.string("podcast.hoursMinutes"),
                          minutes / 60, minutes % 60)
        }
        return String(format: L.string("podcast.minutes"), minutes)
    }

    /// What is left of a part-heard episode: "23 min left".
    static func remaining(_ episode: PodcastEpisode,
                          progress: PodcastProgress?) -> String? {
        guard let progress,
              progress.isPartHeard(duration: episode.durationSeconds),
              let total = episode.durationSeconds ?? progress.duration
        else { return nil }
        return String(format: L.string("podcast.remaining"),
                      duration(max(total - progress.position, 60)))
    }

    /// The length or what is left, as the row/card names it.
    static func length(_ episode: PodcastEpisode,
                       progress: PodcastProgress?) -> String? {
        if let remaining = remaining(episode, progress: progress) { return remaining }
        return episode.durationSeconds.map(duration)
    }

    static func relativeDate(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: AppLanguage.resolvedLanguage())
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func date(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.resolvedLanguage())
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    /// The episode notes minus the opening/closing paragraphs
    /// most of the show's episodes share (PR #8107).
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
        // Drop a shared head/tail paragraph while it is shared
        // by more than half the episodes and something remains.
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

struct AlohaPodcastsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let store = PodcastStore.shared
    @State private var query = ""
    @State private var results: [PodcastShow] = []
    @State private var searching = false
    @State private var searchFailed = false
    @State private var openedShow: PodcastShow?
    @State private var showAllNew = false
    @State private var addingByLink = false
    @State private var unsubscribeTarget: PodcastShow?

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var accent: Color { settingsStore.settings.themeAccent }
    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone || horizontalSizeClass == .compact
    }
    private var contentInset: CGFloat { isPhone ? 20 : 24 }
    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if trimmedQuery.isEmpty {
                    homeSections
                } else {
                    searchSection
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle(L.string("podcast.title"))
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, prompt: L.string("podcast.searchPrompt"))
        .alohaPlayerInset(player: viewModel.player)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { addingByLink = true } label: {
                    MenuIcon.image("plus")
                }
                .accessibilityLabel(L.string("podcast.addByLink"))
            }
        }
        .refreshable { await store.refreshAll() }
        .task {
            store.attach(player: viewModel.player)
            // First visit with subscriptions kept from before:
            // bring the shelves up to date.
            if store.shows.contains(where: { store.episodes(of: $0).isEmpty }) {
                await store.refreshAll()
            }
        }
        .task(id: trimmedQuery) {
            guard !trimmedQuery.isEmpty else {
                results = []
                searching = false
                searchFailed = false
                return
            }
            searching = true
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            do {
                results = try await PodcastFeed.search(trimmedQuery)
                searchFailed = false
            } catch {
                if !Task.isCancelled { searchFailed = true }
            }
            searching = false
        }
        .navigationDestination(item: $openedShow) { show in
            PodcastShowView(show: show, viewModel: viewModel)
        }
        .navigationDestination(isPresented: $showAllNew) {
            PodcastAllNewView(viewModel: viewModel)
        }
        .sheet(isPresented: $addingByLink) {
            PodcastAddByLinkView(viewModel: viewModel) { show in
                addingByLink = false
                openedShow = show
            }
        }
        .confirmationDialog(
            L.string("podcast.unsubscribeConfirm"),
            isPresented: Binding(
                get: { unsubscribeTarget != nil },
                set: { if !$0 { unsubscribeTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button(L.string("podcast.unsubscribe"), role: .destructive) {
                if let unsubscribeTarget { store.unsubscribe(unsubscribeTarget) }
                unsubscribeTarget = nil
            }
            Button(L.string("home.renameCancel"), role: .cancel) {
                unsubscribeTarget = nil
            }
        } message: {
            Text(L.string("podcast.unsubscribeNote"))
        }
    }

    // MARK: Home sections

    @ViewBuilder private var homeSections: some View {
        if store.shows.isEmpty {
            emptyState
        } else {
            myShowsSection
            if !store.upNext.isEmpty { upNextSection }
            if !store.allNew.isEmpty { allNewSection }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.string("podcast.emptyTitle"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(L.string("podcast.emptyNote"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            // The five topic capsules fill the search.
            FlowLayout(spacing: 8) {
                ForEach(["podcast.topic.news", "podcast.topic.tech",
                         "podcast.topic.business", "podcast.topic.history",
                         "podcast.topic.comedy"], id: \.self) { key in
                    Button {
                        query = L.string(key)
                    } label: {
                        Text(L.string(key))
                    }
                    .buttonStyle(GlassChipStyle(selected: false, tint: accent))
                }
            }
        }
        .padding(.horizontal, contentInset)
        .padding(.top, 12)
    }

    private var myShowsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(L.string("podcast.myShows"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(store.shows) { show in
                        Button { openedShow = show } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PodcastCover(urlString: show.artworkURLString,
                                             side: 104, cornerRadius: 18)
                                Text(show.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 104, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                Task { await store.refresh(show) }
                            } label: {
                                Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
                            }
                            Button(role: .destructive) {
                                unsubscribeTarget = show
                            } label: {
                                Label(L.string("podcast.unsubscribe"), menuIcon: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, contentInset)
            }
        }
    }

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(L.string("podcast.upNext"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    let entries = store.upNext
                    ForEach(entries.indices, id: \.self) { index in
                        PodcastUpNextCard(entry: entries[index], viewModel: viewModel)
                    }
                }
                .padding(.horizontal, contentInset)
            }
        }
    }

    private var allNewSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { showAllNew = true } label: {
                HStack(spacing: 6) {
                    Text(L.string("podcast.allNew"))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(store.allNew.count)")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, contentInset)
            .padding(.bottom, 4)
            let all = store.allNew
            ForEach(Array(all.prefix(6)).indices, id: \.self) { index in
                PodcastEpisodeRow(entry: all[index], viewModel: viewModel,
                                  list: all, showsShowName: true)
                    .padding(.horizontal, contentInset)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, contentInset)
    }

    // MARK: Search

    @ViewBuilder private var searchSection: some View {
        if searching && results.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text(L.string("podcast.searching"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, contentInset)
            .padding(.top, 12)
        } else if searchFailed {
            Text(L.string("podcast.searchFailed"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, contentInset)
                .padding(.top, 12)
        } else if results.isEmpty {
            Text(L.string("podcast.noResults"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, contentInset)
                .padding(.top, 12)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(results) { show in
                    Button { openedShow = show } label: {
                        HStack(spacing: 12) {
                            PodcastCover(urlString: show.artworkURLString,
                                         side: 56, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(show.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if !show.author.isEmpty {
                                    Text(show.author)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            if store.isSubscribed(show) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(accent)
                            }
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, contentInset)
        }
    }
}

/// A simple wrapping row for the topic capsules.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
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

/// A show/episode cover through the shared cover cache, with a
/// theme-panel placeholder and the podcast glyph.
struct PodcastCover: View {
    let urlString: String?
    var side: CGFloat
    var cornerRadius: CGFloat

    var body: some View {
        CachedCoverImage(url: urlString.flatMap(URL.init(string:))) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color.secondary.opacity(0.15)
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: side * 0.32))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Up-next card

/// One wide up-next card on the cover's own colour: cover,
/// small uppercase show name, relative date, three-line
/// title, a white play capsule with the length or what is
/// left, and the thin progress line (PR #8107).
private struct PodcastUpNextCard: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    @ObservedObject var viewModel: AlohaViewModel
    private let store = PodcastStore.shared
    private let colors = PodcastCoverColors.shared

    private var show: PodcastShow { entry.show }
    private var episode: PodcastEpisode { entry.episode }
    private var progress: PodcastProgress? { store.progress(of: episode) }
    private var isCurrent: Bool {
        guard let track = viewModel.player.currentTrack,
              let ref = AlohaPodcastPlayback.ref(for: track) else { return false }
        return ref.showID == episode.showID && ref.episodeID == episode.id
    }

    var body: some View {
        let coverColor = colors.color(for: episode.artworkURLString ?? show.artworkURLString)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                PodcastCover(urlString: episode.artworkURLString ?? show.artworkURLString,
                             side: 64, cornerRadius: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.title.uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                    if let date = PodcastFormat.relativeDate(episode.publishedAt) {
                        Text(date)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Text(episode.title)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Button {
                store.play(episode, show: show, in: store.upNext,
                           player: viewModel.player)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCurrent && viewModel.player.isPlaying
                          ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.bold))
                    if let length = PodcastFormat.length(episode, progress: progress) {
                        Text(length)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(.white))
            }
            .buttonStyle(.plain)
            if let progress, progress.fraction(duration: episode.durationSeconds) > 0 {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.3))
                        Capsule().fill(.white)
                            .frame(width: geometry.size.width
                                   * progress.fraction(duration: episode.durationSeconds))
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(16)
        .frame(width: 300, height: 210, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(coverColor ?? Color.secondary.opacity(0.55)))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Episode row

/// The episode row (PR #8107): semibold two-line title, one
/// secondary line (show · date · length/left), the unplayed
/// dot, and the round play mark at the right. Tapping the row
/// plays; tapping the playing episode pauses. The summary
/// lives in the menu's notes sheet, never in the row.
struct PodcastEpisodeRow: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    /// The list playback queues from (the show's episodes, the
    /// up-next shelf, all-new).
    let list: [(show: PodcastShow, episode: PodcastEpisode)]
    var showsShowName = false

    private let store = PodcastStore.shared
    @State private var showingNotes = false

    init(entry: (show: PodcastShow, episode: PodcastEpisode),
         viewModel: AlohaViewModel,
         list: [(show: PodcastShow, episode: PodcastEpisode)],
         showsShowName: Bool = false) {
        self.entry = entry
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
        self.list = list
        self.showsShowName = showsShowName
    }

    private var show: PodcastShow { entry.show }
    private var episode: PodcastEpisode { entry.episode }
    private var progress: PodcastProgress? { store.progress(of: episode) }
    private var finished: Bool {
        progress?.isFinished(duration: episode.durationSeconds) == true
    }
    private var unplayed: Bool { progress == nil }
    private var isCurrent: Bool {
        guard let track = viewModel.player.currentTrack,
              let ref = AlohaPodcastPlayback.ref(for: track) else { return false }
        return ref.showID == episode.showID && ref.episodeID == episode.id
    }
    private var accent: Color { settingsStore.settings.themeAccent }

    private var secondaryLine: String {
        var parts: [String] = []
        if showsShowName { parts.append(show.title) }
        if let date = PodcastFormat.date(episode.publishedAt) { parts.append(date) }
        if let length = PodcastFormat.length(episode, progress: progress) {
            parts.append(length)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Button {
            store.play(episode, show: show, in: list, player: viewModel.player)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)
                    .opacity(unplayed ? 1 : 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(finished ? .secondary : .primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !secondaryLine.isEmpty {
                        Text(secondaryLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                playMark
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { showingNotes = true } label: {
                Label(L.string("podcast.episodeNotes"), menuIcon: "text.quote")
            }
            if finished {
                Button { store.markPlayed(episode, played: false) } label: {
                    Label(L.string("podcast.markUnplayed"), menuIcon: "circle")
                }
            } else {
                Button { store.markPlayed(episode, played: true) } label: {
                    Label(L.string("podcast.markPlayed"), menuIcon: "checkmark.circle")
                }
            }
        }
        .sheet(isPresented: $showingNotes) {
            PodcastNotesView(entry: entry)
        }
    }

    /// The round play mark: a progress ring around the play
    /// triangle, the waveform while playing, a check when
    /// finished.
    private var playMark: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.3), lineWidth: 2)
            if let progress, !finished {
                Circle()
                    .trim(from: 0, to: progress.fraction(duration: episode.durationSeconds))
                    .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if finished {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            } else if isCurrent && viewModel.player.isPlaying {
                Image(systemName: "waveform")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .symbolEffect(.variableColor.iterative, isActive: true)
            } else {
                Image(systemName: isCurrent ? "pause.fill" : "play.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                    .offset(x: isCurrent ? 0 : 1)
            }
        }
        .frame(width: 36, height: 36)
    }
}

/// The episode-notes sheet: the summary minus the shared
/// opening/closing (PR #8107).
private struct PodcastNotesView: View {
    let entry: (show: PodcastShow, episode: PodcastEpisode)
    @Environment(\.dismiss) private var dismiss
    private let store = PodcastStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(entry.episode.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                    let notes = PodcastFormat.notes(
                        entry.episode, among: store.episodes(of: entry.show))
                    Text(notes.isEmpty ? L.string("podcast.noNotes") : notes)
                        .font(.body)
                        .foregroundStyle(notes.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
            }
            .navigationTitle(L.string("podcast.episodeNotes"))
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

// MARK: - All-new page

private struct PodcastAllNewView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let store = PodcastStore.shared

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let all = store.allNew
                ForEach(all.indices, id: \.self) { index in
                    PodcastEpisodeRow(entry: all[index], viewModel: viewModel,
                                      list: all, showsShowName: true)
                }
            }
            .padding(.horizontal, horizontalSizeClass == .compact ? 20 : 24)
            .padding(.bottom, 24)
        }
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(settingsStore.settings.themeAccent)
        .navigationTitle(L.string("podcast.allNew"))
        .navigationBarTitleDisplayMode(.large)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await store.refreshAll() }
    }
}

// MARK: - Add by link

private struct PodcastAddByLinkView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @Environment(\.dismiss) private var dismiss
    /// The resolved show, handed back so the page opens it.
    let onResolved: (PodcastShow) -> Void

    private let store = PodcastStore.shared
    @State private var link = ""
    @State private var resolving = false
    @State private var failed = false

    init(viewModel: AlohaViewModel, onResolved: @escaping (PodcastShow) -> Void) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
        self.onResolved = onResolved
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(L.string("podcast.addByLinkNote"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField(L.string("podcast.addByLinkPrompt"), text: $link)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit { resolve() }
                if failed {
                    Text(L.string("podcast.addFailed"))
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
                Button { resolve() } label: {
                    HStack(spacing: 8) {
                        if resolving { ProgressView() }
                        Text(L.string("podcast.add"))
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .glassSurface(.regular.tint(settingsStore.settings.themeAccent).interactive(),
                                  in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(resolving || link.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
            }
            .padding(20)
            .background { ThemeBackdrop(settings: settingsStore.settings) }
            .navigationTitle(L.string("podcast.addByLink"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("home.renameCancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func resolve() {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !resolving else { return }
        resolving = true
        failed = false
        Task {
            let show = await store.resolve(link: text)
            resolving = false
            if let show {
                onResolved(show)
            } else {
                failed = true
            }
        }
    }
}

// MARK: - Show page

/// The show page (PR #8107): large cover over a soft gradient
/// of the cover's colour, title and author, the white main
/// capsule (▶ Continue with what is left / Play Latest
/// Episode), the ＋ Subscribe glass capsule folding to a round
/// glass check once subscribed (tapping it asks first), the ⋯
/// glass round button, and the navigation title only once the
/// header has scrolled away.
struct PodcastShowView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let store = PodcastStore.shared
    private let colors = PodcastCoverColors.shared
    /// The show as opened (a search result or a subscription);
    /// the store's copy wins once subscribed/refreshed.
    @State private var seed: PodcastShow
    @State private var headerScrolledAway = false
    @State private var confirmUnsubscribe = false
    @State private var loaded = false

    init(show: PodcastShow, viewModel: AlohaViewModel) {
        _seed = State(initialValue: show)
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var show: PodcastShow { store.show(id: seed.id) ?? seed }
    private var episodes: [PodcastEpisode] { store.episodes(of: show) }
    private var subscribed: Bool { store.isSubscribed(show) }
    private var accent: Color { settingsStore.settings.themeAccent }
    private var inset: CGFloat { horizontalSizeClass == .compact ? 20 : 24 }
    private var coverColor: Color? { colors.color(for: show.artworkURLString) }
    private var list: [(show: PodcastShow, episode: PodcastEpisode)] {
        episodes.map { (show, $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                episodeList
            }
            .padding(.bottom, 24)
        }
        .coordinateSpace(name: "podcastShow")
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(show.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .opacity(headerScrolledAway ? 1 : 0)
            }
        }
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await store.refresh(show) }
        .task {
            store.attach(player: viewModel.player)
            if episodes.isEmpty || !subscribed {
                if let fetched = await store.refresh(show) { seed = fetched }
            }
            loaded = true
        }
        .confirmationDialog(L.string("podcast.unsubscribeConfirm"),
                            isPresented: $confirmUnsubscribe,
                            titleVisibility: .visible) {
            Button(L.string("podcast.unsubscribe"), role: .destructive) {
                store.unsubscribe(show)
            }
            Button(L.string("home.renameCancel"), role: .cancel) {}
        } message: {
            Text(L.string("podcast.unsubscribeNote"))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            PodcastCover(urlString: show.artworkURLString, side: 180, cornerRadius: 20)
                .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
            VStack(alignment: .leading, spacing: 4) {
                Text(show.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                if !show.author.isEmpty {
                    Text(show.author)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                mainPlayButton
                subscribeButton
                moreButton
                Spacer(minLength: 0)
            }
            if !show.summary.isEmpty {
                Text(show.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
        }
        .padding(.horizontal, inset)
        .padding(.top, 12)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // The cover colour as a soft gradient into the page.
            LinearGradient(
                colors: [(coverColor ?? accent).opacity(0.45),
                         (coverColor ?? accent).opacity(0.0)],
                startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .top)
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: PodcastHeaderOffsetKey.self,
                    value: geometry.frame(in: .named("podcastShow")).maxY)
            }
        }
        .onPreferenceChange(PodcastHeaderOffsetKey.self) { maxY in
            headerScrolledAway = maxY < 60
        }
    }

    /// The white main capsule: Continue (with what is left)
    /// when an episode is part-heard, else Play Latest Episode.
    @ViewBuilder private var mainPlayButton: some View {
        if let episode = store.continueEpisode(of: show) ?? episodes.first {
            let continuing = store.continueEpisode(of: show) != nil
            Button {
                store.play(episode, show: show, in: list, player: viewModel.player)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                        .font(.subheadline.weight(.bold))
                    Text(continuing
                         ? continueTitle(episode)
                         : L.string("podcast.playLatest"))
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(Capsule().fill(.white))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    private func continueTitle(_ episode: PodcastEpisode) -> String {
        if let remaining = PodcastFormat.remaining(
            episode, progress: store.progress(of: episode)) {
            return String(format: L.string("podcast.continueRemaining"), remaining)
        }
        return L.string("podcast.continue")
    }

    /// ＋ Subscribe as a glass capsule; once subscribed it
    /// folds to a round glass check, and tapping it asks
    /// before unsubscribing.
    @ViewBuilder private var subscribeButton: some View {
        if subscribed {
            Button { confirmUnsubscribe = true } label: {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glassSurface(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.string("podcast.subscribed"))
        } else {
            Button { store.subscribe(show) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                    Text(L.string("podcast.subscribe"))
                        .font(.body.weight(.semibold))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .glassSurface(.regular.interactive(), in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var moreButton: some View {
        Menu {
            Button {
                Task { await store.refresh(show) }
            } label: {
                Label(L.string("home.refresh"), menuIcon: "arrow.clockwise")
            }
            Button {
                UIPasteboard.general.string = show.feedURLString
            } label: {
                Label(L.string("podcast.copyFeedLink"), menuIcon: "link")
            }
            if subscribed {
                Button(role: .destructive) {
                    confirmUnsubscribe = true
                } label: {
                    Label(L.string("podcast.unsubscribe"), menuIcon: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassSurface(.regular.interactive(), in: Circle())
        }
        .accessibilityLabel(L.string("podcast.more"))
    }

    @ViewBuilder private var episodeList: some View {
        if episodes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if store.refreshing.contains(show.id) || !loaded {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L.string("podcast.loadingEpisodes"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else if let error = store.feedErrors[show.id] {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button(L.string("podcast.retry")) {
                        Task { await store.refresh(show) }
                    }
                    .buttonStyle(GlassChipStyle(selected: false, tint: accent))
                } else {
                    Text(L.string("podcast.noEpisodes"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, inset)
            .padding(.top, 8)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(episodes) { episode in
                    PodcastEpisodeRow(entry: (show, episode),
                                      viewModel: viewModel, list: list)
                }
            }
            .padding(.horizontal, inset)
        }
    }
}

private struct PodcastHeaderOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = min(value, nextValue())
    }
}
