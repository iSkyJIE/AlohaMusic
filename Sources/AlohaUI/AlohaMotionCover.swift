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
    static func search(_ html: String) -> (albums: [AlbumHit], songs: [SongHit])? {
        guard let sections = sections(in: html) else { return nil }
        var albums: [AlbumHit] = [], songs: [SongHit] = []
        var seenAlbums = Set<String>(), seenSongs = Set<String>()
        for item in sections.flatMap(items) {
            guard let found = descriptor(item) else { continue }
            let title = item["title"] as? String ?? titles(item["titleLinks"]).first ?? ""
            // The mixed "top" section labels its rows ("专辑 · 周杰伦") instead of
            // linking the artist; the typed sections list the same hits again.
            let artists = titles(item["subtitleLinks"])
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
        return (albums, songs)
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

    struct PlaylistHit: Equatable, Sendable {
        let title: String
        /// Path below the storefront, e.g. playlist/kpopwrld/pl.xxx.
        let path: String
    }

    /// Editorial playlists in search results (kind "playlist");
    /// the descriptor URL carries the canonical slug + pl. id.
    static func playlists(_ html: String) -> [PlaylistHit]? {
        guard let sections = sections(in: html) else { return nil }
        var hits: [PlaylistHit] = [], seen = Set<String>()
        for item in sections.flatMap(items) {
            // Not descriptor(_:): a playlist's identifiers may
            // carry no storeAdamID, only the canonical URL.
            guard let value = item["contentDescriptor"] as? Object,
                  value["kind"] as? String == "playlist",
                  let title = item["title"] as? String, !title.isEmpty,
                  let parts = URLComponents(string: value["url"] as? String ?? ""),
                  parts.path.contains("/playlist/") else { continue }
            let path = parts.path.split(separator: "/").dropFirst().joined(separator: "/")
            if seen.insert(path).inserted { hits.append(.init(title: title, path: path)) }
        }
        return hits
    }

    /// The motion artwork on a playlist page: the header item
    /// carries the same tallVideoArtwork / videoArtwork crops
    /// as an album header (album(_:) above). Title-matched
    /// items win; a header section's video item is accepted
    /// when its title is not the playlist's (logo lockups).
    static func playlistVideo(_ html: String, title: String)
        -> (matched: Bool, video: URL?) {
        guard let sections = sections(in: html) else { return (false, nil) }
        let wanted = AlohaMotionCoverMatcher.normalized(title)
        var headerVideo: URL?
        for section in sections {
            let isHeader = (section["id"] as? String)?.contains("header") == true
            for item in items(section) {
                let found = video(item["tallVideoArtwork"], "motionDetailTall")
                    ?? video(item["videoArtwork"], "motionDetailSquare")
                let itemTitle = item["title"] as? String ?? ""
                if AlohaMotionCoverMatcher.normalized(itemTitle) == wanted {
                    if let found { return (true, found) }
                    if isHeader { return (true, nil) }
                }
                if isHeader, headerVideo == nil { headerVideo = found }
            }
        }
        return (headerVideo != nil, headerVideo)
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
    /// Detail-header motion artwork (Jack 2026-12-24, Apple
    /// Music fullscreen header): an album reuses the track
    /// matcher with its first song; a playlist is searched by
    /// title on Apple Music's public pages and its header
    /// video pulled the same way. No match / no video is a
    /// remembered negative, exactly like a track's.
    func video(for query: AlohaCollectionMotionQuery) async -> URL? {
        switch query.kind {
        case .album:
            guard let artist = query.artist, !artist.isEmpty,
                  let trackTitle = query.trackTitle, !trackTitle.isEmpty
            else { return nil }
            return await video(for: PlaylistTrack(
                videoId: "", title: trackTitle, artist: artist,
                durationSeconds: query.trackDuration, album: query.title))
        case .playlist:
            let key = "playlist|\(AlohaMotionCoverMatcher.normalized(query.title))"
            guard key.count > 9 else { return nil }
            if let f = entries[key]?.file {
                let u = directory.appendingPathComponent(f)
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
            if let e = entries[key], e.file == nil,
               Date().timeIntervalSince(e.checkedAt) < (e.matched ? 7 * 86_400 : 86_400) {
                return nil
            }
            if let task = inflight[key] { return await task.value }
            let task = Task<URL?, Never> { [weak self] in
                await self?.loadPlaylist(query, key: key)
            }
            inflight[key] = task
            defer { inflight[key] = nil }
            return await task.value
        }
    }

    private func loadPlaylist(_ query: AlohaCollectionMotionQuery,
                              key: String) async -> URL? {
        do {
            let wanted = AlohaMotionCoverMatcher.normalized(query.title)
            let hits = AppleMusicPage.playlists(
                try await page("search",
                               query: [URLQueryItem(name: "term", value: query.title)]))?
                .filter { AlohaMotionCoverMatcher.normalized($0.title) == wanted } ?? []
            var matched = false
            for hit in hits.prefix(4) {
                try Task.checkCancellation()
                let found = AppleMusicPage.playlistVideo(
                    try await page(hit.path), title: query.title)
                matched = matched || found.matched
                guard let playlist = found.video else { continue }
                let slug = AlohaMotionCoverMatcher.normalized(query.title)
                let name = "playlist-\(slug.isEmpty ? "list" : slug).mp4"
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
/// :119-176).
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
    static func dismantleUIView(_ view: AlohaLoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

final class AlohaLoopingVideoView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var onReady: () -> Void = {}
    var playing = false {
        didSet { if playing != oldValue { playing ? player.play() : player.pause() } }
    }
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var readiness: NSKeyValueObservation?
    private var activation: NSObjectProtocol?
    init(url: URL) {
        super.init(frame: .zero)
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        let layer = layer as! AVPlayerLayer
        layer.videoGravity = .resizeAspectFill
        layer.player = player
        readiness = layer.observe(\.isReadyForDisplay,
                                  options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { self?.onReady() }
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
    func stop() {
        looper?.disableLooping(); player.pause(); player.removeAllItems()
        (layer as? AVPlayerLayer)?.player = nil
    }
}

/// What a detail header asks the motion store for: the
/// collection's own title, its artist/creator, and (album)
/// a representative song the matcher can verify on the
/// Apple Music album page.
struct AlohaCollectionMotionQuery: Equatable {
    enum Kind: Equatable { case album, playlist }
    let kind: Kind
    let title: String
    var artist: String? = nil
    var trackTitle: String? = nil
    var trackDuration: TimeInterval? = nil
}

/// Apple Music-style fullscreen collection header artwork
/// (Jack 2026-12-24 video: KPOPWRLD editorial playlist):
/// full-bleed cover across the top, the pulled motion video
/// looping over the still when the source has one, title /
/// actions below (the Coda hero text stays the caller's,
/// PlaylistDetailHero.swift:292-358). Scrolling up
/// parallax-shrinks and fades the artwork under the bars;
/// pulling down stretches it. Static cover is the poster
/// and the no-video form, so the header never waits blank.
struct AlohaFullscreenCollectionArtwork: View {
    let coverURL: URL?
    let query: AlohaCollectionMotionQuery?
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var videoURL: URL?
    @State private var videoReady = false
    @State private var restY: CGFloat?
    @State private var minY: CGFloat = 0

    private var height: CGFloat {
        // Portrait: about a square of the page width (Apple's
        // tall cut cropped), capped so title + actions still
        // peek on Duo outer; compact height (landscape phone)
        // keeps the header a band, not the whole screen.
        verticalSizeClass == .compact
            ? min(width * 0.42, 300)
            : min(max(width * 0.98, 300), 520)
    }

    /// 0 at rest, 1 once scrolled a header's worth up.
    private var shrink: CGFloat {
        guard let restY else { return 0 }
        return min(1, max(0, (restY - minY) / (height * 0.85)))
    }

    private var stretch: CGFloat {
        guard let restY else { return 0 }
        return max(0, minY - restY)
    }

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            if let coverURL {
                CachedCoverImage(url: coverURL) {
                    $0.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
            } else {
                Image(systemName: "music.note.list")
                    .font(.largeTitle).foregroundStyle(.secondary)
            }
            if let videoURL, !reduceMotion {
                AlohaMotionCoverView(url: videoURL,
                                     playing: scenePhase == .active && shrink < 1,
                                     onReady: { videoReady = true })
                    .opacity(videoReady ? 1 : 0)
                    .animation(.easeInOut(duration: 0.45), value: videoReady)
            }
            // Top shade for the back / … bars, bottom fade
            // into the page ground behind the title (the
            // motion cover's own dissolve, NowPlayingMotion
            // Cover mask stops 0.58-0.97, simplified to a
            // shade because the title sits below, not on it).
            LinearGradient(stops: [
                .init(color: .black.opacity(0.30), location: 0),
                .init(color: .clear, location: 0.28),
                .init(color: .clear, location: 0.72),
                .init(color: .black.opacity(0.38), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: width, height: height)
        .scaleEffect(1 + stretch / max(height, 1) - shrink * 0.06,
                     anchor: .top)
        .offset(y: shrink * height * 0.30)
        .opacity(1 - shrink * 0.25)
        .frame(width: width, height: height)
        .clipped()
        .accessibilityHidden(true)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: {
            if restY == nil { restY = $0 }
            minY = $0
        }
        .task(id: query) {
            videoURL = nil
            videoReady = false
            guard let query, !reduceMotion else { return }
            videoURL = await AlohaMotionCoverStore.shared.video(for: query)
        }
    }
}
