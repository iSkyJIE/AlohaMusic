// Motion cover (Coda 0.1.7, Wow-CaiCai/Coda 1e8deb6):
// AppleMusicWebCatalog.swift + MotionCoverMatcher.swift +
// MotionCoverStore.swift + NowPlayingMotionCover.swift,
// adapted to Aloha's PlaylistTrack (title/artist/album/
// durationSeconds). Experimental, off by default
// (SettingsView playback card, above player style).
import AVFoundation
import SwiftUI
import UIKit


/// Reads the data Apple Music's public web pages embed for their own rendering
/// (`serialized-server-data`). No account or developer token is involved. The
/// shape is undocumented, so everything here is optional: a page that no longer
/// parses just means no motion artwork.
enum AppleMusicPage {
    struct AlbumHit: Equatable, Sendable {
        let id: String
        let title: String
        let artists: [String]
    }

    struct SongHit: Equatable, Sendable {
        let albumID: String
        let title: String
        let artists: [String]
    }

    struct CollectionHit: Equatable, Sendable {
        let id: String
        let title: String
    }

    struct AlbumTrack: Equatable, Sendable {
        let title: String
        let artist: String
        /// Seconds.
        let duration: TimeInterval
    }

    struct Album: Equatable, Sendable {
        let id: String
        let title: String
        let artists: [String]
        let tracks: [AlbumTrack]
        /// HLS master playlists: the 3:4 cut made for phones, and the square one.
        let tallVideo: URL?
        let squareVideo: URL?
    }

    private typealias Object = [String: Any]

    private static func sections(in html: String) -> [Object]? {
        guard let marker = html.range(of: "id=\"serialized-server-data\""),
              let open = html.range(of: ">", range: marker.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex),
              let root = try? JSONSerialization.jsonObject(with: Data(html[open.upperBound..<close.lowerBound].utf8)) else { return nil }
        let pages = root as? [Object] ?? (root as? Object)?["data"] as? [Object]
        return (pages?.first?["data"] as? Object)?["sections"] as? [Object]
    }

    private static func items(_ section: Object) -> [Object] { section["items"] as? [Object] ?? [] }

    private static func titles(_ links: Any?) -> [String] {
        (links as? [Object] ?? []).compactMap { $0["title"] as? String }.filter { !$0.isEmpty }
    }

    private static func descriptor(_ item: Object) -> (kind: String, id: String, url: String)? {
        guard let value = item["contentDescriptor"] as? Object, let kind = value["kind"] as? String,
              let id = (value["identifiers"] as? Object)?["storeAdamID"] as? String else { return nil }
        return (kind, id, value["url"] as? String ?? "")
    }

    /// Nil when the page carries no data at all, as opposed to no results.
    static func search(_ html: String) -> (albums: [AlbumHit], songs: [SongHit],
                                            playlists: [CollectionHit], artists: [CollectionHit])? {
        guard let sections = sections(in: html) else { return nil }
        var albums: [AlbumHit] = [], songs: [SongHit] = []
        var playlists: [CollectionHit] = [], artistHits: [CollectionHit] = []
        var seenAlbums = Set<String>(), seenSongs = Set<String>()
        var seenPlaylists = Set<String>(), seenArtists = Set<String>()
        for item in sections.flatMap(items) {
            guard let found = descriptor(item) else { continue }
            let title = item["title"] as? String ?? titles(item["titleLinks"]).first ?? ""
            // The mixed "top" section labels its rows ("专辑 · 周杰伦") instead of
            // linking the artist; the typed sections list the same hits again.
            let artists = titles(item["subtitleLinks"])
            // Playlist and artist rows carry no credited
            // artist links; their own title is the match.
            if found.kind == "playlist" || found.kind == "artist" {
                guard !title.isEmpty else { continue }
                if found.kind == "playlist", seenPlaylists.insert(found.id).inserted {
                    playlists.append(.init(id: found.id, title: title))
                }
                if found.kind == "artist", seenArtists.insert(found.id).inserted {
                    artistHits.append(.init(id: found.id, title: title))
                }
                continue
            }
            guard !title.isEmpty, !artists.isEmpty else { continue }
            switch found.kind {
            case "album":
                if seenAlbums.insert(found.id).inserted { albums.append(.init(id: found.id, title: title, artists: artists)) }
            case "song":
                // …/album/<slug>/<album id>?i=<song id>
                guard let parts = URLComponents(string: found.url), parts.path.contains("/album/"),
                      let album = parts.path.split(separator: "/").last.map(String.init), Int(album) != nil,
                      seenSongs.insert(found.id).inserted else { continue }
                songs.append(.init(albumID: album, title: title, artists: artists))
            default: continue
            }
        }
        return (albums, songs, playlists, artistHits)
    }

    static func album(_ html: String) -> Album? {
        guard let sections = sections(in: html),
              let header = sections.first(where: { ($0["id"] as? String)?.hasPrefix("album-detail-header") == true })
                .flatMap({ items($0).first }),
              let id = descriptor(header)?.id, let title = header["title"] as? String else { return nil }
        let artists = titles(header["subtitleLinks"])
        let tracks = sections.filter { ($0["id"] as? String)?.hasPrefix("track-list - ") == true }.flatMap(items)
            .compactMap { item -> AlbumTrack? in
                guard let title = item["title"] as? String else { return nil }
                return AlbumTrack(title: title, artist: item["artistName"] as? String ?? artists.first ?? "",
                                  duration: (item["duration"] as? Double ?? 0) / 1000)
            }
        return Album(id: id, title: title, artists: artists, tracks: tracks,
                     tallVideo: video(header["tallVideoArtwork"], "motionDetailTall"),
                     squareVideo: video(header["videoArtwork"], "motionDetailSquare"))
    }

    struct ArtistHit: Equatable, Sendable { let id: String; let name: String }
    struct Artist: Equatable, Sendable {
        let id: String; let name: String
        let squareVideo: URL?; let wideVideo: URL?
    }
    /// 91vrvd/Coda AppleMusicWebCatalog.swift searchArtists/artist:
    /// ArtistDetailHeader, motionArtistSquare1x1 / Fullscreen16x9 / Wide16x9.
    static func searchArtists(_ html: String) -> [ArtistHit]? {
        guard let sections = sections(in: html) else { return nil }
        var artists: [ArtistHit] = []; var seen = Set<String>()
        for item in sections.flatMap(items) {
            guard let found = descriptor(item), found.kind == "artist" else { continue }
            let name = item["title"] as? String ?? titles(item["titleLinks"]).first ?? ""
            guard !name.isEmpty, seen.insert(found.id).inserted else { continue }
            artists.append(.init(id: found.id, name: name))
        }
        return artists
    }
    static func artist(_ html: String) -> Artist? {
        guard let sections = sections(in: html),
              let header = sections.first(where: { ($0["id"] as? String)?.contains("ArtistDetailHeader") == true })
                .flatMap({ items($0).first }),
              let id = descriptor(header)?.id, let name = header["title"] as? String else { return nil }
        return Artist(id: id, name: name,
                      squareVideo: video(header["videoArtwork"], "motionArtistSquare1x1"),
                      wideVideo: video(header["wideVideoArtwork"], "motionArtistFullscreen16x9")
                          ?? video(header["wideVideoArtwork"], "motionArtistWide16x9"))
    }

    /// Playlist page header video fallback, read the same
    /// way as the album header (Coda AppleMusicWebCatalog
    /// .swift:87-112): the header item's tallVideoArtwork
    /// (motionDetailTall) first, videoArtwork
    /// (motionDetailSquare) second, or an editorialVideo
    /// object on the item (Manzana core/api/playlist.py:
    /// 29-36 shape: editorialVideo.motionDetailTall /
    /// motionDetailSquare, each with a video HLS URL).
    static func detailVideo(_ html: String, kind: String)
        -> (id: String, title: String, playlist: URL?)? {
        guard let sections = sections(in: html) else { return nil }
        let headerSections = sections.filter {
            ($0["id"] as? String)?.hasPrefix("\(kind)-detail-header") == true
        }
        let candidates = (headerSections.isEmpty ? sections : headerSections)
            .flatMap(items)
        for item in candidates {
            guard let found = descriptor(item), found.kind == kind,
                  let title = item["title"] as? String, !title.isEmpty
            else { continue }
            let editorial = item["editorialVideo"] as? Object
            let playlist = video(item["tallVideoArtwork"], "motionDetailTall")
                ?? editorialVideo(editorial, "motionDetailTall")
                ?? video(item["videoArtwork"], "motionDetailSquare")
                ?? editorialVideo(editorial, "motionDetailSquare")
            return (found.id, title, playlist)
        }
        return nil
    }

    /// Manzana playlist.py:31-35: editorialVideo[key].video
    /// is the HLS master playlist URL directly.
    static func editorialVideo(_ editorial: [String: Any]?, _ key: String) -> URL? {
        guard let address = (editorial?[key] as? Object)?["video"] as? String,
              let url = URL(string: address), url.scheme == "https" else { return nil }
        return url
    }

    private static func video(_ artwork: Any?, _ key: String) -> URL? {
        let crops = (artwork as? Object)?["dictionary"] as? Object
        guard let address = (crops?[key] as? Object)?["video"] as? String,
              let url = URL(string: address), url.scheme == "https" else { return nil }
        return url
    }
}

/// The two HLS playlists behind a motion cover. Each variant is one fragmented
/// MP4 addressed by byte ranges, so the whole file can be saved and played
/// locally: no re-download on every loop, and no seam from segment loading.
enum MotionCoverPlaylist {
    static let maximumWidth = 1100
    static let maximumBandwidth = 5_000_000

    /// The sharpest SDR HEVC rendition up to a phone's width; H.264 otherwise.
    static func variant(in master: String, at base: URL) -> URL? {
        struct Variant { let url: URL; let width: Int; let bandwidth: Int; let hevc: Bool }
        let lines = master.split(whereSeparator: \.isNewline).map(String.init)
        let variants = zip(lines, lines.dropFirst()).compactMap { line, address -> Variant? in
            guard line.hasPrefix("#EXT-X-STREAM-INF:"), !address.hasPrefix("#"),
                  attribute("VIDEO-RANGE", in: line) ?? "SDR" == "SDR",
                  let codecs = attribute("CODECS", in: line), codecs.hasPrefix("hvc1") || codecs.hasPrefix("avc1"),
                  let width = attribute("RESOLUTION", in: line)?.split(separator: "x").first.flatMap({ Int($0) }),
                  let bandwidth = (attribute("AVERAGE-BANDWIDTH", in: line) ?? attribute("BANDWIDTH", in: line)).flatMap(Int.init),
                  width <= maximumWidth, bandwidth <= maximumBandwidth,
                  let url = URL(string: address, relativeTo: base)?.absoluteURL else { return nil }
            return Variant(url: url, width: width, bandwidth: bandwidth, hevc: codecs.hasPrefix("hvc1"))
        }
        // 1078 and 1080 are the same picture; the bitrate decides between them.
        return variants.max { ($0.width / 50, $0.hevc ? 1 : 0, $0.bandwidth) < ($1.width / 50, $1.hevc ? 1 : 0, $1.bandwidth) }?.url
    }

    /// The single media file behind a rendition and its exact length; nil when
    /// the playlist is cut into several files or leaves part of the file out.
    static func mediaFile(in playlist: String, at base: URL) -> (url: URL, length: Int64)? {
        var name: String?, end: Int64 = 0
        func take(_ range: String) -> Bool {
            let parts = range.split(separator: "@").compactMap { Int64($0) }
            guard let length = parts.first, length > 0, parts.count == 1 || parts[1] == end else { return false }
            end += length
            return true
        }
        var pending: String?
        for line in playlist.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("#EXT-X-MAP:") {
                guard name == nil, let uri = attribute("URI", in: line), let range = attribute("BYTERANGE", in: line),
                      take(range) else { return nil }
                name = uri
            } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                pending = String(line.dropFirst("#EXT-X-BYTERANGE:".count))
            } else if !line.hasPrefix("#"), !line.trimmingCharacters(in: .whitespaces).isEmpty {
                guard line == name, let range = pending, take(range) else { return nil }
                pending = nil
            }
        }
        guard let name, let url = URL(string: name, relativeTo: base)?.absoluteURL else { return nil }
        return (url, end)
    }

    static func attribute(_ name: String, in line: String) -> String? {
        guard let match = line.range(of: "(?<=[:,])\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else { return nil }
        return line[match].dropFirst(name.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
}

/// Matcher (Coda MotionCoverMatcher): album first, then song;
/// release must match and the song must be on it.
enum AlohaMotionCoverMatcher {
    enum Outcome { case video(albumID: String, playlist: URL), noVideo, unmatched }
    static func normalized(_ s: String) -> String {
        s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
    private static func plainAlbum(_ t: String) -> String {
        t.replacingOccurrences(of: #"\s+-\s+(single|ep)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
    static func sameRelease(_ a: String, _ b: String) -> Bool {
        let x = normalized(plainAlbum(a)), y = normalized(plainAlbum(b))
        return !x.isEmpty && x == y
    }
    static func credits(_ artists: [String], _ artist: String) -> Bool {
        let target = normalized(artist)
        return artists.contains { let n = normalized($0); return !n.isEmpty && (n.contains(target) || target.contains(n)) }
    }
    static func accepts(_ album: AppleMusicPage.Album, track: PlaylistTrack) -> Bool {
        guard let name = track.album, sameRelease(album.title, name) else { return false }
        return album.tracks.contains { t in
            normalized(t.title) == normalized(track.title)
                && (track.durationSeconds == nil || t.duration == 0
                    || abs(t.duration - (track.durationSeconds ?? 0)) <= 3)
        }
    }
    static func find(_ track: PlaylistTrack,
                     searchPage: @Sendable (String) async throws -> String,
                     albumPage: @Sendable (String) async throws -> String) async throws -> Outcome {
        guard let albumName = track.album, !albumName.isEmpty,
              let artist = track.artist, !artist.isEmpty else { return .unmatched }
        var opened = Set<String>(); var matched = false
        func open(_ ids: [String]) async throws -> Outcome? {
            for id in ids where opened.count < 4 && opened.insert(id).inserted {
                try Task.checkCancellation()
                guard let album = AppleMusicPage.album(try await albumPage(id)),
                      accepts(album, track: track) else { continue }
                matched = true
                if let p = album.tallVideo ?? album.squareVideo { return .video(albumID: album.id, playlist: p) }
            }
            return nil
        }
        if let hits = AppleMusicPage.search(try await searchPage("\(albumName) \(artist)")) {
            let albums = hits.albums.filter { sameRelease($0.title, albumName) && credits($0.artists, artist) }
            if let f = try await open(albums.map(\.id)) { return f }
        }
        if matched { return .noVideo }
        if let hits = AppleMusicPage.search(try await searchPage("\(track.title) \(artist)")) {
            let songs = hits.songs.filter { normalized($0.title) == normalized(track.title) && credits($0.artists, artist) }
            if let f = try await open(songs.map(\.albumID)) { return f }
        }
        return matched ? .noVideo : .unmatched
    }
}

/// Store + fetcher (Coda MotionCoverStore): cache under
/// Documents/MotionCovers, negative results remembered,
/// constrained network (low-data) never downloads.
@MainActor
final class AlohaMotionCoverStore {
    static let shared = AlohaMotionCoverStore()
    private struct Entry: Codable { var file: String?; var matched: Bool; var checkedAt: Date }
    private let directory: URL
    private var entries: [String: Entry]
    private var inflight: [String: Task<URL?, Never>] = [:]
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 120
        c.allowsConstrainedNetworkAccess = false
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"]
        return URLSession(configuration: c)
    }()
    private var storefront = "cn"
    init() {
        directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MotionCovers", isDirectory: true)
        entries = (try? JSONDecoder().decode([String: Entry].self,
            from: Data(contentsOf: directory.appendingPathComponent("index.json")))) ?? [:]
    }
    private static func key(_ t: PlaylistTrack) -> String? {
        guard let a = t.album, let ar = t.artist else { return nil }
        let k = "\(AlohaMotionCoverMatcher.normalized(ar))|\(AlohaMotionCoverMatcher.normalized(a))"
        return k.count > 1 ? k : nil
    }
    func cached(for t: PlaylistTrack) -> URL? {
        guard let k = Self.key(t), let f = entries[k]?.file else { return nil }
        let u = directory.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    func video(for t: PlaylistTrack) async -> URL? {
        if let u = cached(for: t) { return u }
        guard let k = Self.key(t) else { return nil }
        if let e = entries[k], e.file == nil,
           Date().timeIntervalSince(e.checkedAt) < (e.matched ? 7 * 86_400 : 86_400) { return nil }
        if let task = inflight[k] { return await task.value }
        let task = Task<URL?, Never> { [weak self] in await self?.load(t, key: k) }
        inflight[k] = task
        defer { inflight[k] = nil }
        return await task.value
    }
    /// Detail-page motion artwork (Jack 2026-12-25):
    /// extracted from Apple Music exactly as Coda does
    /// for the player — search page serialized-server-data,
    /// descriptor kind/id, detail header tallVideoArtwork /
    /// videoArtwork, HLS variant + byte-range media file
    /// downloaded to the same cache. Albums go through
    /// the Coda matcher on a representative track;
    /// playlists and artists match their own Apple page
    /// by exact title.
    func cachedCollection(_ query: AlohaDetailMotionQuery) -> URL? {
        if query.kind == .album, let track = query.track { return cached(for: track) }
        let key = "collection|\(query.kind.rawValue)|" + AlohaMotionCoverMatcher.normalized(query.title)
        guard let f = entries[key]?.file else { return nil }
        let u = directory.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    func video(forCollection query: AlohaDetailMotionQuery) async -> URL? {
        if query.kind == .album, let track = query.track {
            return await video(for: track)
        }
        let key = "collection|\(query.kind.rawValue)|"
            + AlohaMotionCoverMatcher.normalized(query.title)
        if let f = entries[key]?.file {
            let u = directory.appendingPathComponent(f)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        if let e = entries[key], e.file == nil,
           Date().timeIntervalSince(e.checkedAt) < (e.matched ? 7 * 86_400 : 86_400) { return nil }
        if let task = inflight[key] { return await task.value }
        let task = Task<URL?, Never> { [weak self] in
            await self?.loadCollection(query, key: key)
        }
        inflight[key] = task
        defer { inflight[key] = nil }
        return await task.value
    }

    private func loadCollection(_ query: AlohaDetailMotionQuery,
                                key: String) async -> URL? {
        do {
            let kind = query.kind.rawValue
            if query.kind == .artist {
                // 91vrvd/Coda MotionCoverMatcher.findArtist:
                // searchArtists, exact name first, open <=2,
                // squareVideo ?? wideVideo.
                guard let hits = AppleMusicPage.searchArtists(
                    try await page("search", query: [URLQueryItem(name: "term", value: query.title)]))
                else { return nil }
                let wanted = AlohaMotionCoverMatcher.normalized(query.title)
                var matched = false; var opened = 0
                for hit in hits where AlohaMotionCoverMatcher.normalized(hit.name) == wanted && opened < 2 {
                    opened += 1
                    guard let artist = AppleMusicPage.artist(try await page("artist/\(hit.id)")),
                          AlohaMotionCoverMatcher.normalized(artist.name) == wanted else { continue }
                    matched = true
                    guard let playlist = artist.squareVideo ?? artist.wideVideo else { continue }
                    let name = "artist-\(artist.id).mp4"
                    let dest = directory.appendingPathComponent(name)
                    if !FileManager.default.fileExists(atPath: dest.path) {
                        try await download(playlist, to: dest)
                    }
                    entries[key] = Entry(file: name, matched: true, checkedAt: Date()); save()
                    return dest
                }
                entries[key] = Entry(file: nil, matched: matched, checkedAt: Date()); save()
                return nil
            }
            guard let hits = AppleMusicPage.search(
                try await page("search", query: [
                    URLQueryItem(name: "term", value: query.title)]))
            else { return nil }
            let wanted = AlohaMotionCoverMatcher.normalized(query.title)
            let ids = (query.kind == .playlist ? hits.playlists : hits.artists)
                .filter { AlohaMotionCoverMatcher.normalized($0.title) == wanted }
                .map(\.id)
            var matched = false
            for id in ids.prefix(4) {
                // Manzana core/api/aplm.py:249-258 +
                // playlist.py:29-36: catalog playlists/{id}
                // with extend=editorialVideo, then
                // attributes.editorialVideo.motionDetailTall
                // / motionDetailSquare .video. The public
                // page header (detailVideo) is the fallback
                // when the API route fails.
                var video: URL?
                var detailID = id
                if let api = await playlistEditorialVideo(id: id, title: query.title) {
                    matched = matched || api.matched
                    video = api.video
                }
                if video == nil,
                   let detail = AppleMusicPage.detailVideo(
                       try await page("\(kind)/\(id)"), kind: kind),
                   AlohaMotionCoverMatcher.normalized(detail.title) == wanted {
                    matched = true
                    video = detail.playlist
                    detailID = detail.id
                }
                guard let playlist = video else { continue }
                let name = "\(kind)-\(detailID).mp4"
                let dest = directory.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: dest.path) {
                    try await download(playlist, to: dest)
                }
                entries[key] = Entry(file: name, matched: true, checkedAt: Date())
                save()
                return dest
            }
            entries[key] = Entry(file: nil, matched: matched, checkedAt: Date())
            save()
            return nil
        } catch { return nil }
    }

    /// Manzana core/api/aplm.py __get_api (playlist):
    /// GET amp-api.music.apple.com/v1/catalog/{storefront}/
    /// playlists/{id}?extend=editorialVideo with the web
    /// access token; attributes.name must match exactly,
    /// editorialVideo tall first, square second
    /// (playlist.py:29-36). Nil = route failed, caller
    /// falls back to the public page header.
    private func playlistEditorialVideo(id: String, title: String)
        async -> (matched: Bool, video: URL?)? {
        for attempt in 0..<2 {
            guard let token = await appleWebToken(forceRefresh: attempt > 0)
            else { return nil }
            var addr = URLComponents(string:
                "https://amp-api.music.apple.com/v1/catalog/\(storefront)/playlists/\(id)")!
            addr.queryItems = [URLQueryItem(name: "extend", value: "editorialVideo")]
            var request = URLRequest(url: addr.url!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
            request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
            guard let (data, response) = try? await Self.session.data(for: request),
                  let http = response as? HTTPURLResponse else { return nil }
            if http.statusCode == 401 || http.statusCode == 403 {
                if attempt == 0 { continue }
                return nil
            }
            guard http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (root["data"] as? [[String: Any]])?.first,
                  let attributes = first["attributes"] as? [String: Any],
                  let name = attributes["name"] as? String else { return nil }
            guard AlohaMotionCoverMatcher.normalized(name)
                    == AlohaMotionCoverMatcher.normalized(title)
            else { return (false, nil) }
            let editorial = attributes["editorialVideo"] as? [String: Any]
            let video = AppleMusicPage.editorialVideo(editorial, "motionDetailTall")
                ?? AppleMusicPage.editorialVideo(editorial, "motionDetailSquare")
            return (true, video)
        }
        return nil
    }

    /// Manzana core/api/aplm.py __check_access_token: the
    /// web access token sits in the browse page's module
    /// script (first eyJh... JWT string). Cached in
    /// UserDefaults; refreshed on a 401/403 above.
    private func appleWebToken(forceRefresh: Bool) async -> String? {
        let defaults = UserDefaults.standard
        if !forceRefresh, let cached = defaults.string(forKey: "aloha.appleWebToken"),
           !cached.isEmpty { return cached }
        guard let html = try? await page("browse") else { return nil }
        let patterns = [
            #"<script[^>]*type="module"[^>]*src="([^"]+\.js[^"]*)""#,
            #"<script[^>]*src="([^"]+\.js[^"]*)"[^>]*type="module""#,
        ]
        var script: String?
        for pattern in patterns {
            if let match = html.range(of: pattern, options: .regularExpression) {
                let tag = String(html[match])
                if let src = tag.range(of: #"src="[^"]+""#, options: .regularExpression) {
                    script = String(tag[src].dropFirst(5).dropLast())
                    break
                }
            }
        }
        guard let script,
              let scriptURL = URL(string: script, relativeTo:
                    URL(string: "https://music.apple.com"))?.absoluteURL,
              let (data, response) = try? await Self.session.data(from: scriptURL),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let js = String(decoding: data, as: UTF8.self)
        guard let regex = try? NSRegularExpression(pattern: #"eyJh[^"]+"#)
        else { return nil }
        let range = NSRange(js.startIndex..., in: js)
        var token: String?
        for match in regex.matches(in: js, range: range) {
            guard let found = Range(match.range, in: js) else { continue }
            let candidate = String(js[found])
            if candidate.count > 100,
               candidate.filter({ $0 == "." }).count == 2 {
                token = candidate; break
            }
        }
        guard let token else { return nil }
        defaults.set(token, forKey: "aloha.appleWebToken")
        return token
    }

    private func load(_ t: PlaylistTrack, key: String) async -> URL? {
        do {
            let outcome = try await AlohaMotionCoverMatcher.find(t,
                searchPage: { [weak self] term in try await self?.page("search", query: [URLQueryItem(name: "term", value: term)]) ?? "" },
                albumPage: { [weak self] id in try await self?.page("album/\(id)") ?? "" })
            switch outcome {
            case .video(let albumID, let playlist):
                let name = "\(albumID).mp4"
                let dest = directory.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: dest.path) {
                    try await download(playlist, to: dest)
                }
                entries[key] = Entry(file: name, matched: true, checkedAt: Date()); save()
                return dest
            case .noVideo:
                entries[key] = Entry(file: nil, matched: true, checkedAt: Date()); save(); return nil
            case .unmatched:
                entries[key] = Entry(file: nil, matched: false, checkedAt: Date()); save(); return nil
            }
        } catch { return nil }
    }
    private func save() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: directory.appendingPathComponent("index.json"), options: .atomic)
    }
    private func page(_ path: String, query: [URLQueryItem] = []) async throws -> String {
        for _ in 0..<2 {
            var addr = URLComponents(string: "https://music.apple.com/\(storefront)/\(path)")!
            if !query.isEmpty { addr.queryItems = query }
            let (data, response) = try await Self.session.data(from: addr.url!)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 404 { return "" }
            guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            if let landed = http.url?.pathComponents.dropFirst().first, landed.count == 2,
               landed.allSatisfy({ $0.isASCII && $0.isLowercase }), landed != storefront {
                storefront = landed; continue
            }
            return String(decoding: data, as: UTF8.self)
        }
        throw URLError(.badServerResponse)
    }
    private func download(_ master: URL, to dest: URL) async throws {
        func text(_ u: URL) async throws -> String {
            let (d, r) = try await Self.session.data(from: u)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return String(decoding: d, as: UTF8.self)
        }
        guard let variant = MotionCoverPlaylist.variant(in: try await text(master), at: master),
              let media = MotionCoverPlaylist.mediaFile(in: try await text(variant), at: variant),
              media.length <= 30 * 1024 * 1024 else { throw URLError(.cannotParseResponse) }
        let (file, response) = try await Self.session.download(from: media.url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: file, to: dest)
    }
}

/// What a detail page asks Apple Music for: its own
/// album (through a representative track, Coda matcher),
/// playlist or artist page.
struct AlohaDetailMotionQuery: Equatable {
    enum Kind: String { case album, playlist, artist }
    let kind: Kind
    let title: String
    var track: PlaylistTrack? = nil
    var identity: String {
        "\(kind.rawValue)|\(title)|\(track?.title ?? "")|\(track?.artist ?? "")"
    }
}

/// Detail full-bleed hero, form after 91vrvd/Coda
/// PlaylistDetailHero.swift:311-451 (Jack 2026-12-25
/// reference) but sized by Aloha's own Duo dimensions,
/// not the reference's: that repo is not adapted to
/// iPhone Duo, so its heroHeight max(width*1.26, 480)
/// (587pt on the 466pt outer screen, actions pushed to
/// the screen bottom) is not copied. Ours is this
/// hero's original Duo sizing from before the reference
/// landed: portrait about a square of the width,
/// min(max(width*0.98, 300), 520), so title + actions
/// still peek on the Duo outer screen; compact height
/// (landscape) keeps the header a band,
/// min(width*0.42, 300), not the whole screen
/// (Jack 2026-12-25: 不能全抄他的尺寸，按我们原本的尺寸).
/// Square cover at top width x width
/// masked black/black@0.80/clear; below 0.74*width a
/// mirrored preblurred (256px, radius 16) extension fading
/// in; whole cover masked black/black@0.68/black0.62@0.85/
/// clear; dark scheme bottom shade black 0.24@0.48 ->
/// 0.45 over lower 42%; motion video full hero height,
/// fade 0.35 when ready, pauses off-screen / player open /
/// reduce motion. Title/subtitle/metadata/actions overlay
/// the bottom (content). Playlist motion comes from
/// Apple editorialVideo (Manzana playlist.py, Jack
/// 2026-12-25; the 91 reference passes no motionCoverURL
/// for playlists, this is the agreed exception);
/// album/artist/playlist fetch gated motion+detail toggles, low
/// power, reduce motion (Album/ArtistDetailView:38-42),
/// cached first then 600ms delay.
struct AlohaDetailMotionArtwork<Content: View>: View {
    let query: AlohaDetailMotionQuery
    let coverURL: URL?
    let pageWidth: CGFloat
    /// Live pull-down overscroll measured by the
    /// header (AlohaPullDownSearchReveal tracks the
    /// header's own top edge). Album/playlist pass
    /// it: the search capsule inserts above this
    /// hero when revealed, so the hero's own top
    /// edge jumps by the capsule height mid-pull
    /// and a hero-measured stretch would jump with
    /// it. Nil keeps the hero's own tracking below.
    var pullDownOverride: CGFloat? = nil
    @ViewBuilder var content: () -> Content
    @State private var videoURL: URL?
    @State private var ready = false
    @State private var onScreen = true
    // Pull-down stretch (Jack 2026-12-25 15:50 HST
    // artist video, 16:06 HST album/playlist):
    // restingTop is this hero's top edge in the
    // scroll view at rest, pullDown the live
    // overscroll past it. All three detail kinds
    // stretch; album/playlist read the header's
    // pullDownOverride instead (see above).
    @State private var restingTop: CGFloat?
    @State private var pullDown: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("aloha.motionCoverEnabled") private var motionEnabled = false
    @AppStorage("aloha.detailMotionCoversEnabled") private var detailEnabled = true

    private var fetchEnabled: Bool {
        motionEnabled && detailEnabled
            && !ProcessInfo.processInfo.isLowPowerModeEnabled && !reduceMotion
    }

    var body: some View {
        // Layout width is the page viewport the caller
        // measured, never this view's own size: the cover
        // bleeds past it to the window edges, and when the
        // bleed width was a ZStack child it sized the hero,
        // the geometry probe then read that wider size back
        // as the layout width, and each pass grew the cover
        // (and the whole page column under it) again —
        // KPOPWRLD hero near full screen, song rows stretched
        // past both edges (Jack 2026-12-25). The cover now
        // sits in the background, which cannot size the
        // layout; height follows the layout width too, so
        // the rail bleed does not inflate the hero.
        // Never wider than the window: a stale or
        // transient pageWidth (home-screen snapshot
        // layout, rail safe area momentarily gone)
        // must not size the hero past the screen, or
        // the column under it overflows both edges
        // and the song rows sit off the left edge
        // (Jack 2026-12-25, second return worse).
        // Any window in any scene, not keyWindow (same
        // reason as the background bleed below).
        // Depend on the scene phase so a foreground
        // return re-renders (and re-clamps below) even
        // when nothing else changed: the onChange at
        // the end of this body reads scenePhase (a
        // bare `_ = scenePhase` statement is not valid
        // in a ViewBuilder body — Build #595 red).
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let windows = (active.isEmpty ? scenes : active).flatMap { $0.windows }
        let window = windows.max { $0.bounds.width < $1.bounds.width }
        let windowWidth = window?.bounds.width ?? pageWidth
        let windowHeight = window?.bounds.height ?? windowWidth
        // Clamp to the SAFE width, not just the window:
        // a stale pageWidth from the home-screen
        // snapshot (rail insets momentarily zero) laid
        // the hero out a rail too wide on return, the
        // square artwork scaled to the column and only
        // its top wash showed (Jack 2026-12-25:
        // 退桌面再进封面没了只剩底色).
        let safeWidth = window.map {
            max($0.bounds.width - $0.safeAreaInsets.left
                - $0.safeAreaInsets.right, 1)
        } ?? max(pageWidth, 1)
        let layoutWidth = min(max(pageWidth, 1), safeWidth)
        // Hero height follows the WINDOW width, not the
        // safe-area column: the cover itself is
        // window-wide (bleeds under the Duo rail), so
        // sizing its height from the narrower column
        // shrank the top cover by the rail width
        // (Jack 2026-12-25 video: 顶部封面缩了). The
        // title/buttons/content column below keep the
        // layout width, clear of the rail.
        // Levyra reference (Jack 2026-12-25, album /
        // playlist / artist pages): portrait hero height
        // is capped by the viewport, not the artwork —
        // min(54% of viewport height, width)
        // (ImmersiveMediaHero.kt:176-179), so the hero
        // can never take the whole screen and push the
        // track list off it. Form only; Aloha's Duo
        // width/bleed and centred title/actions stay.
        // Artist page exception (Jack 2026-12-25
        // 15:43 HST): no search bar at the top, the
        // cover itself sits inside the safe area, and
        // only its mirrored extension reaches the
        // navigation rail, frosted by the rail's
        // glass. So the artist hero is sized from the
        // safe-area layout width, not the window:
        // album/playlist keep the window-wide cover
        // and pull-down search above.
        let heroWidth = query.kind == .artist ? layoutWidth : windowWidth
        let heroHeight = verticalSizeClass == .compact
            ? min(heroWidth * 0.42, 300)
            : min(heroWidth, windowHeight * 0.54)
        // Pull-down cover form, portrait only, and
        // the two kinds differ (Jack 2026-12-25):
        // artist (15:50 HST video) the cover
        // background grows above the hero (bottoms
        // pinned, top stays at the window top while
        // content slides down) and the artwork
        // scales up with it, capped at 260 so a
        // hard rubber-band cannot blow it up.
        // Album/playlist (16:08 HST correction:
        // 封面只是一点点的缩进到顶部，下拉出来搜索条)
        // the cover does NOT keep expanding: it
        // shrinks just a little toward its top as
        // the pull brings the search field out —
        // at most 4% over the first 56pt of pull
        // (the field reveals at 28pt), top pinned,
        // then holds; the background height never
        // grows. Layout height never changes either
        // way, so title, actions and list simply
        // ride the scroll. Compact (landscape band)
        // and Reduce Motion keep the resting cover.
        let rawPull = verticalSizeClass != .compact && !reduceMotion
            ? max(pullDownOverride ?? pullDown, 0) : 0
        let stretch = query.kind == .artist ? min(rawPull, 260) : 0
        let stretchScale: CGFloat = query.kind == .artist
            ? (heroHeight > 0 ? (heroHeight + stretch) / heroHeight : 1)
            : 1 - 0.04 * min(rawPull / 56, 1)
        VStack(spacing: 0) { content() }
            .frame(width: layoutWidth)
            .padding(.bottom, 8)
        .frame(height: heroHeight, alignment: .bottom)
        .frame(maxWidth: .infinity)
        .background {
            // Bleed computed synchronously from the hero's
            // own geometry, not fed back through state:
            // the Duo auxiliary rail eats one side's safe
            // area, so the page column is narrower than
            // the window and the cover must extend past
            // it to both window edges (right edge in
            // portrait, Jack 2026-12-25: 歌手页封面未铺满
            // 屏幕，右边明显是空区). The previous form
            // measured the global frame in
            // onGeometryChange and stored the bleed in
            // state; on device the cover still stopped
            // short of the right edge. GeometryReader
            // reads the actual frame and safe-area insets
            // in the same layout pass. Background cannot
            // size the layout, so no feedback loop; the
            // title/buttons stay in the layout width,
            // clear of the rail.
            GeometryReader { proxy in
                // Any window in any scene, not keyWindow:
                // keyWindow can be nil (overlay/player
                // window key, scene not yet active), and
                // the old fallback then made the trailing
                // bleed zero, so the cover stopped at the
                // safe-area column edge with an empty
                // strip under the Duo rail (Jack
                // 2026-12-25 screenshot, artist page).
                let window = UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .flatMap { $0.windows }
                    .max { $0.bounds.width < $1.bounds.width }
                let windowWidth = window?.bounds.width ?? proxy.size.width
                // Leading bleed from the window's safe-area
                // insets, NEVER from the hero's live global
                // frame: during the interactive swipe-back
                // (and push) the page slides, frame.minX
                // grows with the slide, and offset(-minX)
                // cancelled the slide for the cover alone —
                // the cover stayed pinned to the window
                // while title/buttons/list slid out from
                // under it, a ghost double image (Jack
                // 2026-12-25 video: 侧滑返回重影错位). The
                // resting hero position is static: left
                // inset plus centring of the layout column
                // inside the safe area. With a constant
                // offset the cover moves with the page.
                let leftInset = window?.safeAreaInsets.left ?? 0
                let rightInset = window?.safeAreaInsets.right ?? 0
                let safeWidth = max(windowWidth - leftInset - rightInset, 1)
                let leading = leftInset
                    + max(0, (safeWidth - layoutWidth) / 2)
                // Cover is exactly window-wide, pinned by
                // its leading edge to the window's leading
                // edge (offset -leading from the hero's
                // leading edge, bottomLeading alignment
                // below): it extends under the auxiliary
                // rail to the right window edge in
                // portrait, under the left rail in
                // landscape, with no empty strip and no
                // centre-alignment arithmetic to drift.
                // Exactly window-wide, never the hero
                // proxy's width: a stale wide column made
                // the proxy (and so the square artwork)
                // wider than the screen on foreground
                // return (Jack 2026-12-25).
                let width = windowWidth
                // Top bleed is NOT self-measured from the
                // hero's own frame. The previous form kept
                // the largest frame.minY ever seen in state
                // (topBleed): the pull-down search drawer
                // pushing content down, a foreground-return
                // snapshot shift, or a rotation each raised
                // that maximum once and it never came back,
                // so the cover kept growing taller and the
                // artwork/video rescaled bigger — Jack
                // 2026-12-25: 切后台重进会撑的更大了. Instead
                // the bleed is a constant for the form:
                // window top safe area + navigation bar +
                // search-drawer allowance. It always
                // reaches past the window top (the excess
                // is off-screen, invisible), so the search
                // field sits inside the cover, Apple
                // Music's form, and the cover height never
                // changes with scroll, drawer, or lifecycle.
                let top = (window?.safeAreaInsets.top ?? 0) + 116
                // Taller than the hero by the top bleed,
                // bottoms pinned: the extra extends above
                // the hero to the window top, behind the
                // bar and the pull-down search drawer.
                cover(width: width,
                      height: heroHeight + top + stretch,
                      topInset: top,
                      artworkWidth: query.kind == .artist
                          ? layoutWidth : width,
                      artworkLeading: query.kind == .artist
                          ? leading : 0,
                      stretch: stretch,
                      stretchScale: stretchScale)
                    .frame(width: width,
                           height: heroHeight + top + stretch,
                           alignment: .top)
                    .offset(x: -leading)
                    .clipped()
                    .overlay(alignment: .bottom) {
                        if colorScheme == .dark {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black.opacity(0.24), location: 0.48),
                                .init(color: .black.opacity(0.45), location: 1)],
                                startPoint: .top, endPoint: .bottom)
                            .frame(height: (heroHeight + top + stretch) * 0.42)
                        }
                    }
                    .mask(LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.68),
                        .init(color: .black.opacity(0.62), location: 0.85),
                        .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom))
                    .frame(width: proxy.size.width,
                           height: proxy.size.height, alignment: .bottomLeading)
            }
            // No ignoresSafeArea here: expanding the
            // GeometryReader itself distorts the frame
            // the bleed is computed from. The cover
            // extends under the rail by the explicit
            // window-width frame above; content/title/
            // buttons stay in the safe-area column.
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        // Live overscroll for the stretch, when the
        // header does not supply it: same scroll-view
        // top-edge tracking as
        // AlohaPullDownSearchReveal. The resting
        // edge is captured once; pulling past it is
        // the stretch, scrolling up is zero. A form
        // change (rotation/fold) drops the capture
        // so the next resting edge re-reads instead
        // of stretching from a stale origin.
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.bounds(of: .scrollView(axis: .vertical))?.minY ?? 0
        } action: { top in
            guard pullDownOverride == nil else { return }
            guard let restingTop else {
                self.restingTop = top
                return
            }
            let pulled = max(top - restingTop, 0)
            if abs(pulled - pullDown) > 0.5 { pullDown = pulled }
        }
        .onChange(of: verticalSizeClass) { _, _ in
            restingTop = nil
            pullDown = 0
        }
        // Reading scenePhase here makes a foreground
        // return re-run body, so the width clamp above
        // re-reads the window/safe area even when the
        // ScrollView size did not change.
        .onChange(of: scenePhase) { _, _ in }
        .task(id: query.identity + "|\(fetchEnabled)") {
            ready = false; videoURL = nil
            guard fetchEnabled else { return }
            if let cached = AlohaMotionCoverStore.shared.cachedCollection(query) {
                videoURL = cached; return
            }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            videoURL = await AlohaMotionCoverStore.shared.video(forCollection: query)
        }
    }

    private func cover(width: CGFloat, height: CGFloat,
                       topInset: CGFloat,
                       artworkWidth: CGFloat,
                       artworkLeading: CGFloat,
                       stretch: CGFloat = 0,
                       stretchScale: CGFloat = 1) -> some View {
        // Pull-down form: the artwork scales
        // uniformly about its top centre (width and
        // height by stretchScale, leading shifted
        // by half the change) while its top stays
        // pinned — keeping the artwork's topInset
        // unchanged holds its top at the window top
        // as the content slides down. Artist scale
        // is above 1 (stretch taller above the
        // hero, bottoms pinned); album/playlist
        // scale is at most 4% below 1 with stretch
        // zero, the slight shrink toward the top
        // as the search field comes out (Jack
        // 2026-12-25 16:08 HST). At rest scale is
        // 1 and every value below is the old one.
        let scaledArtworkWidth = artworkWidth * stretchScale
        let scaledArtworkLeading = artworkLeading
            - (scaledArtworkWidth - artworkWidth) / 2
        // The square artwork anchors at the HERO top, not
        // the cover top: the cover is taller than the hero
        // by the top bleed, bottoms pinned, so anchoring
        // the square at the cover top pushed its top
        // topInset points above the hero — off the window
        // top on the detail pages, whose hero already
        // starts at the screen top — and every album /
        // playlist / artist cover showed cropped
        // (Jack 2026-12-25: 封面全都裁了). The bleed strip
        // above the square is filled by the blurred
        // extension; the square itself sits whole inside
        // the hero, and the motion video gets the hero
        // box alone instead of the taller bleed box,
        // whose aspect-fill cropped its sides.
        // Levyra form: one artwork layer over a blurred
        // wash, scrim to the page base below
        // (ImmersiveMediaHero.kt:316-345). The mirrored
        // extension layer is gone — it was the 91
        // reference's, and its offset arithmetic is what
        // cropped/shifted the cover on Duo.
        return ZStack(alignment: .topLeading) {
            if let coverURL {
                // Back wash, window-wide. On the artist
                // page this is the mirrored cover: the
                // sharp artwork stops at the safe-area
                // edge and the mirrored, blurred copy
                // carries on under the Duo navigation
                // rail, whose system glass frosts it
                // (Jack 2026-12-25 15:43 HST). Album /
                // playlist keep the plain blurred wash
                // under their window-wide artwork.
                CachedCoverImage(url: coverURL) { $0.resizable().scaledToFill() }
                    placeholder: { Color.secondary.opacity(0.2) }
                    .frame(width: width, height: height)
                    .clipped()
                    .scaleEffect(x: query.kind == .artist ? -1 : 1, y: 1)
                    .blur(radius: 16)
                CachedCoverImage(url: coverURL) { $0.resizable().scaledToFill() }
                    placeholder: { Color.secondary.opacity(0.2) }
                    .frame(width: scaledArtworkWidth,
                           height: scaledArtworkWidth)
                    .clipped()
                    .mask(LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.80),
                        .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom))
                    .offset(x: scaledArtworkLeading, y: topInset)
            } else {
                Color.secondary.opacity(0.2)
            }
            if let videoURL {
                AlohaMotionCoverView(url: videoURL,
                                     playing: onScreen && !reduceMotion) { ready = true }
                    .id(videoURL)
                    .frame(width: scaledArtworkWidth,
                           height: max(height - topInset, 1))
                    .clipped()
                    .offset(x: scaledArtworkLeading, y: topInset)
                    .opacity(ready ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: ready)
            }
        }
        .frame(width: width, height: height, alignment: .top)
        .compositingGroup()
    }
}

/// A motion cover on disk and the colour the page continues
/// in below it (Coda NowPlayingMotionCover.swift:6-37).
struct AlohaMotionCover: Equatable {
    let url: URL
    let base: Color

    /// The video's bottom edge, darkened until white text
    /// reads on it (Coda :11-23).
    static func load(_ url: URL) async -> AlohaMotionCover? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 240, height: 320)
        guard let frame = try? await generator.image(at: .zero).image else { return nil }
        let strip = CGRect(x: 0, y: frame.height * 9 / 10, width: frame.width,
                           height: max(1, frame.height / 10))
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let edge = frame.cropping(to: strip),
              let context = CGContext(data: &pixel, width: 1, height: 1,
                                      bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return AlohaMotionCover(url: url,
                                base: readable(pixel.prefix(3).map { Double($0) / 255 }))
    }

    /// Scales the colour down to a relative luminance of
    /// 0.16, where white text keeps 5:1 (Coda :27-36).
    static func readable(_ rgb: [Double]) -> Color {
        let linear = rgb.map { pow($0, 2.2) }
        let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        let scale = luminance > 0.16 ? pow(0.16 / luminance, 1 / 2.2) : 1
        return Color(red: rgb[0] * scale, green: rgb[1] * scale, blue: rgb[2] * scale)
    }
}

/// Model (Coda MotionCoverModel, NowPlayingMotionCover.swift:
/// 39-83): still cover until matched and first frame ready.
@MainActor
final class AlohaMotionCoverModel: ObservableObject {
    @Published private(set) var cover: AlohaMotionCover?
    @Published private var isReady = false
    private var albumKey: String?

    private static func key(_ track: PlaylistTrack) -> String {
        "\(track.artist ?? "")|\(track.album ?? track.title)"
    }

    func load(_ track: PlaylistTrack?) async {
        guard let track else { albumKey = nil; return show(nil) }
        let saved = AlohaMotionCoverStore.shared.cached(for: track)
        albumKey = Self.key(track)
        // The next song of the album keeps the video running.
        if let saved, saved == cover?.url { return objectWillChange.send() }
        show(nil)
        if saved == nil {
            // Skipping through songs should not search each.
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
        }
        guard let url = await AlohaMotionCoverStore.shared.video(for: track),
              !Task.isCancelled else { return }
        let loaded = await AlohaMotionCover.load(url)
        guard !Task.isCancelled else { return }
        show(loaded)
    }

    func isReady(for track: PlaylistTrack?) -> Bool {
        isReady && cover != nil && albumKey != nil
            && track.map(Self.key) == albumKey
    }

    func markReady(_ cover: AlohaMotionCover) {
        if self.cover == cover { isReady = true }
    }

    private func show(_ cover: AlohaMotionCover?) {
        guard self.cover != cover else { return }
        isReady = false
        self.cover = cover
    }
}

/// Motion artwork across the top of the page, dissolving
/// into its own colour behind the title and controls
/// (Coda NowPlayingMotionCover :85-117): full-bleed 3:4,
/// gradient mask 0.58/0.70/0.85/0.97, top shade 110.
struct AlohaNowPlayingMotionCover: View {
    let cover: AlohaMotionCover
    let playing: Bool
    let onReady: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            // Apple's phone cut is 3:4; square cropped to it.
            let height = min(width * 4 / 3, geometry.size.height)
            ZStack(alignment: .top) {
                cover.base
                AlohaMotionCoverView(url: cover.url, playing: playing,
                                     onReady: onReady)
                    .frame(width: width, height: height)
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.58),
                                    .init(color: .black.opacity(0.82), location: 0.70),
                                    .init(color: .black.opacity(0.28), location: 0.85),
                                    .init(color: .clear, location: 0.97)],
                            startPoint: .top, endPoint: .bottom)
                    }
                LinearGradient(colors: [.black.opacity(0.28), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 110)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Silent looping video (Coda LoopingVideo/LoopingVideoView
/// :119-176), sized to the box SwiftUI proposes — the
/// screen/hero width — never the video's natural pixel
/// size. Without sizeThatFits the representable reported
/// the AVPlayerLayer view's intrinsic (natural) size, so
/// the raw 1080pt-wide video went into the layout as-is
/// and stretched the page instead of scaling to the
/// screen width (Jack 2026-12-25: 原尺寸视频放进去，
/// 没按屏幕比例调整视频和屏幕宽度).
struct AlohaMotionCoverView: UIViewRepresentable {
    let url: URL
    let playing: Bool
    let onReady: () -> Void
    func makeUIView(context: Context) -> AlohaLoopingVideoView {
        AlohaLoopingVideoView(url: url)
    }
    func updateUIView(_ view: AlohaLoopingVideoView, context: Context) {
        view.onReady = onReady
        view.playing = playing
    }
    /// Exactly the proposed box (screen/hero width x hero
    /// height); an unspecified dimension is zero, never
    /// the video's natural size.
    func sizeThatFits(_ proposal: ProposedViewSize,
                      uiView: AlohaLoopingVideoView,
                      context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0,
               height: proposal.height ?? 0)
    }
    static func dismantleUIView(_ view: AlohaLoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

final class AlohaLoopingVideoView: UIView {
    var onReady: () -> Void = {}
    var playing = false {
        didSet { if playing != oldValue { playing ? player.play() : player.pause() } }
    }
    private let player = AVQueuePlayer()
    private let playerLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?
    private var readiness: NSKeyValueObservation?
    private var presentation: NSKeyValueObservation?
    private var activation: NSObjectProtocol?
    /// No intrinsic size: the video never sizes layout.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric,
               height: UIView.noIntrinsicMetric)
    }
    init(url: URL) {
        super.init(frame: .zero)
        clipsToBounds = true
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: player, templateItem: item)
        // Sublayer, not the root layer, so layoutSubviews
        // can frame it by the video's own aspect ratio
        // against this view's (screen-width) bounds.
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.player = player
        layer.addSublayer(playerLayer)
        readiness = playerLayer.observe(\.isReadyForDisplay,
                                  options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { self?.onReady() }
        }
        presentation = item.observe(\.presentationSize,
                                    options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.setNeedsLayout() }
        }
        activation = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.playing { self.player.play() }
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    deinit { if let activation { NotificationCenter.default.removeObserver(activation) } }
    /// Scale the video by its own aspect ratio to cover
    /// this view's bounds — whose width is the screen /
    /// hero width SwiftUI proposed: scaled width =
    /// max(bounds width, bounds height x video ratio),
    /// height follows the ratio, centred horizontally
    /// and pinned to the top so the cover's composition
    /// (and the search drawer over it) keeps the video's
    /// top, excess cropped at the bottom by
    /// clipsToBounds. Rotation / resize re-runs this, so
    /// the video always matches the current screen width
    /// instead of sitting at natural size.
    override func layoutSubviews() {
        super.layoutSubviews()
        let box = bounds.size
        guard box.width > 0, box.height > 0 else {
            playerLayer.frame = bounds; return
        }
        let video = player.currentItem?.presentationSize ?? .zero
        guard video.width > 0, video.height > 0 else {
            playerLayer.frame = bounds; return
        }
        let scale = max(box.width / video.width,
                        box.height / video.height)
        let scaled = CGSize(width: video.width * scale,
                            height: video.height * scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = CGRect(
            x: (box.width - scaled.width) / 2, y: 0,
            width: scaled.width, height: scaled.height)
        CATransaction.commit()
    }
    func stop() {
        looper?.disableLooping(); player.pause(); player.removeAllItems()
        playerLayer.player = nil
    }
}
