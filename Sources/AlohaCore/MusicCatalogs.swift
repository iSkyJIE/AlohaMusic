import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Search catalogs (Yingxia `MusicCatalogSource`)
//
// A catalog only FINDS songs: a song a catalog lists may still have
// no audio — turning the ID into a playable address is the 官方源
// plugin's job (tvbox six channels; Jack 2026-12-14 15:44 HST:
// 宿主目录按映匣，官方源只解析). The protocol lives in
// MusicCollections.swift; Kuwo / Migu catalogs (MusicMiguKuwo.swift)
// and extension catalogs implement the same single method.
// Yingxia counterpart: Sources/TVCore/MusicCatalog.swift:3-17
// (HEAD 016a5780), QQMusicCatalog :11, NeteaseMusicCatalog :68.
//
// Request shapes are the public anonymous endpoints Yingxia's
// catalogs use (QQ mobile search, NetEase cloudsearch + GD Studio
// fallback); the code here is written fresh against those endpoints.
// No login anywhere. QQ search is known to answer code 2001 to
// anonymous callers from datacenter IPs (verified from this VM;
// Yingxia's source says the same) — the error surfaces as a
// per-platform failure, never as a failed search.

/// One public playlist as a catalog lists it: the detail the
/// import reader needs (name, cover, owner, total) plus its songs
/// in the playlist's own order. The single result type all four
/// catalog `playlist(id:limit:)` methods return (Wave 1): the
/// import reader (Wave 4) reads a playlist through it and never
/// touches a catalog's private detail shape. `total` is the
/// playlist's own song count, which may exceed `tracks.count`
/// when `limit` cut the list short.
public struct MusicCatalogPlaylist: Sendable {
    public let platform: MusicPlatform
    public let id: String
    public let name: String
    public let coverURLString: String?
    public let owner: String?
    public let total: Int?
    public let tracks: [PlaylistTrack]

    public init(platform: MusicPlatform, id: String, name: String, coverURLString: String? = nil,
                owner: String? = nil, total: Int? = nil, tracks: [PlaylistTrack]) {
        self.platform = platform; self.id = id; self.name = name
        self.coverURLString = coverURLString; self.owner = owner
        self.total = total; self.tracks = tracks
    }
}

// MARK: - QQ Music

/// QQ Music's keyword search, as its mobile app asks it.
public struct QQMusicCatalog: MusicCatalogSource {
    public let platform = MusicPlatform.qq
    public let session: URLSession
    public static let pageSize = 20
    static let timeout: TimeInterval = 6
    static let endpoint = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!

    public init(session: URLSession = .shared) { self.session = session }

    public func search(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        let root = try await call(
            module: "music.search.SearchCgiService", method: "DoSearchForQQMusicMobile",
            param: ["query": query, "num_per_page": Self.pageSize, "page_num": page, "search_type": 0,
                    // Without a search ID, back-to-back searches draw code 2001.
                    "searchid": String(UInt64.random(in: 1_000_000_000...9_999_999_999))])
        return try Self.parse(root)
    }

    /// One anonymous call to QQ's music gateway; a code other than
    /// 0 is a failure. Shared by song search, collection search,
    /// collection tracks and browse shelves (see
    /// MusicCollectionCatalogs.swift) — same gateway, same module /
    /// method / param shape, only the module changes.
    public func call(module: String, method: String, param: [String: Any]) async throws -> [String: Any] {
        let root = try await call(key: "req", module: module, method: method, param: param, ct: 11)
        let code = root.jsonDict("req")?.jsonInt("code") ?? root.jsonInt("code")
        guard code == 0 else {
            throw SourceError.invalidResponse("QQ \(method) code \(code.map(String.init) ?? "-")")
        }
        return root
    }

    /// One anonymous call under a caller-chosen key and client
    /// type, without judging the module's own code: the MV
    /// finder (Yingxia `MusicVideoFinder.call`,
    /// `Sources/TVCore/MusicVideos.swift:70-77`) asks song
    /// details and MV addresses as ct 24 under their own keys
    /// ("songinfo" / "mv") and reads a non-zero code as "no MV
    /// named", not as a failed call, while search stays ct 11
    /// under "req" as above.
    func call(key: String, module: String, method: String, param: [String: Any], ct: Int) async throws -> [String: Any] {
        let body: [String: Any] = [
            "comm": ["ct": ct, "cv": ct == 11 ? "1003006" : "0", "uin": "0"],
            key: ["module": module, "method": method, "param": param],
        ]
        var request = URLRequest(url: Self.endpoint, timeoutInterval: Self.timeout)
        request.httpMethod = "POST"
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.invalidResponse("QQ \(method) HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError.invalidResponse("QQ \(method): not JSON")
        }
        return root
    }

    /// Parse a search response body. Pure, covered by tests.
    /// Throws `.invalidResponse("QQ search code N")` for any non-zero
    /// code — including 2001, the anonymous-caller refusal.
    public static func parse(_ data: Data) throws -> [PlaylistTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError.invalidResponse("QQ search: not JSON")
        }
        return try parse(root)
    }

    static func parse(_ root: [String: Any]) throws -> [PlaylistTrack] {
        let req = root.jsonDict("req") ?? [:]
        let code = req.jsonInt("code") ?? root.jsonInt("code")
        guard code == 0 else {
            throw SourceError.invalidResponse("QQ search code \(code.map(String.init) ?? "-")")
        }
        let body = req.jsonDict("data")?.jsonDict("body") ?? [:]
        let songs = body.jsonArray("item_song")
            ?? body.jsonDict("song")?.jsonArray("list")
            ?? []
        return songs.compactMap(track)
    }

    /// One song as QQ lists it in search results. Accepts both the
    /// search listing's field names (`mid` / `title` / `album.mid`)
    /// and the playlist/album listing's (`songmid` / `songname` /
    /// `albummid`) — same song, different endpoints.
    static func track(_ song: [String: Any]) -> PlaylistTrack? {
        guard let mid = song.jsonString("mid") ?? song.jsonString("songmid"), !mid.isEmpty,
              let rawTitle = song.jsonString("title") ?? song.jsonString("songname") ?? song.jsonString("name"),
              !plainText(rawTitle).trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let title = plainText(rawTitle)
        let artists = (song["singer"] as? [[String: Any]] ?? []).compactMap { $0.jsonString("name") }
        let album = song.jsonDict("album")
        let albumMid = album?.jsonString("mid") ?? album?.jsonString("albummid")
            ?? song.jsonString("albummid") ?? ""
        let albumName = (album?.jsonString("name") ?? album?.jsonString("albumname")
            ?? song.jsonString("albumname")).map(plainText)
        let cover = albumMid.isEmpty ? nil : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albumMid).jpg"
        // The search listing itself carries the release date, genre
        // and language (Yingxia `QQMusicCatalog.track`,
        // `MusicCatalog.swift:51-53`): "2005-11-01" for
        // `time_public` — empty for some live recordings — and QQ's
        // numeric `genre` / `language` codes.
        let year = song.jsonString("time_public")
            .flatMap { Int($0.prefix(4)) }.flatMap { $0 > 1900 ? $0 : nil }
        return PlaylistTrack(
            videoId: mid,
            title: title,
            artist: artists.first,
            durationSeconds: song.jsonDouble("interval"),
            coverURLString: cover,
            source: .qq,
            catalogIDs: [.qq: mid],
            album: albumName,
            albumIDs: albumMid.isEmpty ? nil : [.qq: albumMid],
            year: year,
            genre: song.jsonInt("genre").flatMap(MusicGenre.init(qqCode:)),
            language: song.jsonInt("language").flatMap(MusicLanguage.init(qqCode:))
        )
    }
}

// MARK: - Music videos (Yingxia `MusicVideoFinder`)

/// A song's music video: an MP4 the video player opens
/// (Yingxia `MusicVideo`, `Sources/TVCore/MusicVideos.swift:5-10`).
public struct MusicVideo: Hashable, Sendable {
    public let url: URL
    /// "720p", for the player's title line; nil when the catalog didn't say.
    public let quality: String?
    /// Which platform named this MV: "qq" (Yingxia's finder) or
    /// "netease" (the fallback below). Defaults to "qq" so the
    /// existing call sites read as before.
    public let platform: String
    public init(url: URL, quality: String? = nil, platform: String = "qq") {
        self.url = url; self.quality = quality; self.platform = platform
    }
}

/// Finds a song's music video. The first leg is Yingxia's way
/// (`MusicVideoFinder`, `Sources/TVCore/MusicVideos.swift:15-118`):
/// QQ Music names an MV for many songs and hands out its MP4
/// addresses without signing in, up to 720p — the song's own QQ
/// entry when it has one, else the same recording found by a
/// search. Jack 2026-12-19: a song QQ lists no MV for is not
/// the end — try the other platforms, and YouTube, before
/// saying there is none. So the order is QQ → NetEase (here)
/// → YouTube (the UI layer, `PlayerViewModel`, because Core
/// has no plugins) → nil, and only then does the caller say
/// so instead of playing some other video that a title search
/// happened to return. Kuwo / Migu have no anonymous MV
/// endpoint, so they are a stated gap, not a leg. Answers are
/// kept for an hour (the addresses last a day), "none" too,
/// so Now Playing can ask for every song it plays.
/// One MV as QQ lists it on the latest shelf (Yingxia
/// `MusicVideoListing`, Sources/TVCore/MusicVideos.swift:14-21;
/// Aloha has no Listenify extensions, so the shelf lists QQ's
/// own MV list instead of a source's `getMusicVideos`).
public struct MusicVideoListing: Identifiable, Hashable, Sendable {
    public let id: String  // QQ vid
    public let title: String
    public let artist: String
    public let artwork: URL?
    public init(id: String, title: String, artist: String, artwork: URL? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.artwork = artwork
    }
}

public actor MusicVideoFinder {
    public static let shared = MusicVideoFinder()
    private let session: URLSession
    private var answers: [String: (video: MusicVideo?, date: Date)] = [:]

    public init(session: URLSession = .shared) { self.session = session }

    /// The song's music video, or nil when neither QQ nor
    /// NetEase lists one (or none answered); the YouTube leg
    /// is the caller's (`PlayerViewModel`). Never for the
    /// listener's own server / local songs (Yingxia
    /// `track.source == nil`, :29; Aloha's equivalent is
    /// `isOwn`).
    public func video(for track: PlaylistTrack) async -> MusicVideo? {
        guard !track.isOwn else { return nil }
        let key = "\(track.effectiveSource.rawValue):\(track.videoId)"
        if let answer = answers[key], Date().timeIntervalSince(answer.date) < 3600 { return answer.video }
        let video = await find(track)
        guard !Task.isCancelled else { return nil }
        answers[key] = (video, Date())
        if answers.count > 200, let oldest = answers.min(by: { $0.value.date < $1.value.date })?.key { answers[oldest] = nil }
        return video
    }

    /// The newest MVs QQ lists (MvService.MvInfoProServer
    /// GetAllocMvInfo, order 0 = latest), for the Music page
    /// shelf (Yingxia `MusicVideoShelf`,
    /// App/MusicVideoViews.swift:206-278). Empty on failure:
    /// a shelf that can't load leaves no hole in the page.
    public func latest(limit: Int = 20) async -> [MusicVideoListing] {
        let catalog = QQMusicCatalog(session: session)
        guard let root = try? await catalog.call(
            key: "mv", module: "MvService.MvInfoProServer", method: "GetAllocMvInfo",
            param: ["area": 15, "version": 7, "order": 0, "start": 0, "size": limit], ct: 24),
              root.jsonDict("mv")?.jsonInt("code") == 0,
              let list = root.jsonDict("mv")?.jsonDict("data")?.jsonArray("list")
        else { return [] }
        return list.compactMap { item in
            guard let vid = Self.nonEmpty(item.jsonString("vid")),
                  let title = Self.nonEmpty(item.jsonString("title")) else { return nil }
            let artist = ((item["singers"] as? [[String: Any]]) ?? [])
                .compactMap { $0.jsonString("name") }.joined(separator: ", ")
            return MusicVideoListing(
                id: vid, title: title, artist: artist,
                artwork: item.jsonString("picurl").flatMap(URL.init(string:)))
        }
    }

    /// A listed MV's playable address by its QQ vid
    /// (GetMvUrls, as `find` ends).
    public func video(vid: String) async -> MusicVideo? {
        let catalog = QQMusicCatalog(session: session)
        guard let root = try? await catalog.call(
            key: "mv", module: "gosrf.Stream.MvUrlProxy", method: "GetMvUrls",
            param: ["vids": [vid], "request_type": 10003, "addrtype": 3, "format": 264], ct: 24)
        else { return nil }
        return Self.video(root, vid: vid)
    }

    /// QQ first (Yingxia's finder), then NetEase (Jack
    /// 2026-12-19). A QQ miss — no MV named, no address handed
    /// out, or the call failing — falls through to NetEase
    /// instead of ending the lookup; YouTube is the UI layer's
    /// leg after this returns nil.
    private func find(_ track: PlaylistTrack) async -> MusicVideo? {
        if let video = await findQQ(track) { return video }
        guard !Task.isCancelled else { return nil }
        return await findNetease(track)
    }

    /// Yingxia's leg (`MusicVideos.swift:15-118`): the MV QQ
    /// names for the song — its own QQ entry first, else the
    /// same recording in QQ search — and the best MP4 address
    /// QQ hands out for it.
    private func findQQ(_ track: PlaylistTrack) async -> MusicVideo? {
        let catalog = QQMusicCatalog(session: session)
        do {
            var vid: String?
            if let mid = track.songID(for: .qq) {
                vid = Self.songVideoID(try await catalog.call(
                    key: "songinfo", module: "music.pf_song_detail_svr", method: "get_song_detail_yqq",
                    param: ["song_mid": mid], ct: 24))
            }
            if vid == nil {
                let query = ([track.title] + MusicMatching.artistNames(track).prefix(1)).joined(separator: " ")
                vid = Self.searchVideoID(try await catalog.call(
                    key: "req", module: "music.search.SearchCgiService", method: "DoSearchForQQMusicMobile",
                    param: ["query": query, "num_per_page": 10, "page_num": 1, "search_type": 0,
                            "searchid": String(UInt64.random(in: 1_000_000_000...9_999_999_999))], ct: 11),
                    for: track)
            }
            guard let vid else { return nil }
            return Self.video(try await catalog.call(
                key: "mv", module: "gosrf.Stream.MvUrlProxy", method: "GetMvUrls",
                param: ["vids": [vid], "request_type": 10003, "addrtype": 3, "format": 264], ct: 24), vid: vid)
        } catch {
            return nil
        }
    }

    /// NetEase's leg (Jack 2026-12-19), on its anonymous
    /// endpoints, verified live without encryption or login:
    /// cloudsearch (`/api/cloudsearch/pc`, the endpoint
    /// `NeteaseMusicCatalog.search` already uses) lists each
    /// song's `mv` id (0 = none), and
    /// `/api/song/enhance/play/mv/url?id=<mvid>&r=1080` answers
    /// `data.url` (MP4) with `data.r`, the height it served.
    /// The catalog's `search` drops the `mv` field, so this
    /// reads the raw JSON itself and matches the same
    /// recording the way QQ's `searchVideoID` does — the
    /// track's own NetEase entry first when it has one, else
    /// `sameRecording`, else same title and an artist in
    /// common. 1080 first, 720 when 1080 doesn't answer.
    /// Kuwo / Migu have no anonymous MV endpoint: no leg.
    private func findNetease(_ track: PlaylistTrack) async -> MusicVideo? {
        let catalog = NeteaseMusicCatalog(session: session)
        let query = ([track.title] + MusicMatching.artistNames(track).prefix(1)).joined(separator: " ")
        var components = URLComponents(url: NeteaseMusicCatalog.searchEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "offset", value: "0"),
        ]
        guard let root = try? await catalog.neteaseJSON(components.url!),
              let mvid = Self.neteaseVideoID(root, for: track) else { return nil }
        for height in [1080, 720] {
            guard !Task.isCancelled else { return nil }
            var urlComponents = URLComponents(string: "https://music.163.com/api/song/enhance/play/mv/url")!
            urlComponents.queryItems = [
                URLQueryItem(name: "id", value: String(mvid)),
                URLQueryItem(name: "r", value: String(height)),
            ]
            guard let answer = try? await catalog.neteaseJSON(urlComponents.url!),
                  let video = Self.neteaseVideo(answer, requestedHeight: height) else { continue }
            return video
        }
        return nil
    }

    /// The MV id of the cloudsearch result that is the same
    /// recording as `track` and has an MV (`mv` != 0), or nil.
    /// Pure, like `searchVideoID`.
    static func neteaseVideoID(_ root: [String: Any], for track: PlaylistTrack) -> Int? {
        let songs = root.jsonDict("result")?.jsonArray("songs") ?? []
        let candidates: [(mvid: Int, found: PlaylistTrack)] = songs.compactMap { song in
            guard let mvid = song.jsonInt("mv"), mvid != 0,
                  var found = NeteaseMusicCatalog.track(song) else { return nil }
            // NetEase lists every singer; Aloha's track keeps
            // the first, so a duet's second singer would never
            // match — carry them all, as `searchVideoID` does.
            let singers = (song.jsonArray("ar") ?? song.jsonArray("artists") ?? [])
                .compactMap { $0.jsonString("name") }
            if singers.count > 1 {
                found = PlaylistTrack(
                    videoId: found.videoId, title: found.title,
                    artist: singers.joined(separator: ", "),
                    durationSeconds: found.durationSeconds,
                    coverURLString: found.coverURLString, source: found.source,
                    catalogIDs: found.catalogIDs, album: found.album,
                    albumIDs: found.albumIDs)
            }
            return (mvid, found)
        }
        // The track's own NetEase entry names its MV outright.
        if let id = track.songID(for: .netease),
           let own = candidates.first(where: { $0.found.videoId == id }) {
            return own.mvid
        }
        let title = MusicMatching.normalize(MusicMatching.baseTitle(track.title))
        let artists = Set(MusicMatching.artistNames(track).map(MusicMatching.normalize))
        for candidate in candidates {
            if MusicMatching.sameRecording(track, candidate.found) != nil { return candidate.mvid }
            let sameTitle = MusicMatching.normalize(MusicMatching.baseTitle(candidate.found.title)) == title
                && Set(candidate.found.tags) == Set(track.tags)
            if sameTitle, !artists.isDisjoint(with: MusicMatching.artistNames(candidate.found).map(MusicMatching.normalize)) {
                return candidate.mvid
            }
        }
        return nil
    }

    /// The MP4 in an `mv/url` answer: `data.url`, with
    /// `data.r` the height actually served. NetEase hands out
    /// `http://` addresses; the same CDN serves them over
    /// HTTPS, which AVPlayer requires. Pure.
    static func neteaseVideo(_ root: [String: Any], requestedHeight: Int) -> MusicVideo? {
        guard let data = root.jsonDict("data"),
              let address = nonEmpty(data.jsonString("url")) else { return nil }
        let secure = address.replacingOccurrences(of: "http://", with: "https://", options: .anchored)
        guard let url = URL(string: secure), url.scheme == "https" else { return nil }
        let height = data.jsonInt("r") ?? requestedHeight
        return MusicVideo(url: url, quality: height > 0 ? "\(height)p" : nil, platform: "netease")
    }

    /// The MV named in a song's details (MusicVideos.swift:80-84).
    static func songVideoID(_ root: [String: Any]) -> String? {
        guard root.jsonDict("songinfo")?.jsonInt("code") == 0 else { return nil }
        return nonEmpty(root.jsonDict("songinfo")?.jsonDict("data")?
            .jsonDict("track_info")?.jsonDict("mv")?.jsonString("vid"))
    }

    /// The MV of the first search result that is the same
    /// recording as `track` (or, without durations to compare,
    /// has the same title and an artist in common)
    /// (MusicVideos.swift:88-102).
    static func searchVideoID(_ root: [String: Any], for track: PlaylistTrack) -> String? {
        guard root.jsonDict("req")?.jsonInt("code") == 0 else { return nil }
        let body = root.jsonDict("req")?.jsonDict("data")?.jsonDict("body")
        let songs = body?.jsonArray("item_song") ?? body?.jsonDict("song")?.jsonArray("list") ?? []
        let title = MusicMatching.normalize(MusicMatching.baseTitle(track.title))
        let artists = Set(MusicMatching.artistNames(track).map(MusicMatching.normalize))
        for song in songs {
            guard let vid = nonEmpty(song.jsonDict("mv")?.jsonString("vid")),
                  var found = QQMusicCatalog.track(song) else { continue }
            // QQ's listing names every singer; Aloha's track
            // keeps the first, so a duet's second singer would
            // never match — carry them all into the comparison.
            let singers = (song["singer"] as? [[String: Any]] ?? []).compactMap { $0.jsonString("name") }
            if singers.count > 1 {
                found = PlaylistTrack(
                    videoId: found.videoId, title: found.title,
                    artist: singers.joined(separator: ", "),
                    durationSeconds: found.durationSeconds,
                    coverURLString: found.coverURLString, source: found.source,
                    catalogIDs: found.catalogIDs, album: found.album,
                    albumIDs: found.albumIDs, year: found.year,
                    genre: found.genre, language: found.language)
            }
            if MusicMatching.sameRecording(track, found) != nil { return vid }
            let sameTitle = MusicMatching.normalize(MusicMatching.baseTitle(found.title)) == title
                && Set(found.tags) == Set(track.tags)
            if sameTitle, !artists.isDisjoint(with: MusicMatching.artistNames(found).map(MusicMatching.normalize)) { return vid }
        }
        return nil
    }

    /// The best MP4 QQ hands out for the MV: the highest of its
    /// sizes that came with an address (MusicVideos.swift:105-118).
    static func video(_ root: [String: Any], vid: String) -> MusicVideo? {
        guard root.jsonDict("mv")?.jsonInt("code") == 0,
              let files = root.jsonDict("mv")?.jsonDict("data")?.jsonDict(vid)?.jsonArray("mp4") else { return nil }
        let playable = files.compactMap { file -> (size: Int, url: URL)? in
            let addresses = ((file["freeflow_url"] as? [Any]) ?? []) + ((file["url"] as? [Any]) ?? [])
            guard file.jsonInt("code") ?? 0 == 0,
                  let url = addresses.lazy.compactMap({ ($0 as? String).flatMap(URL.init(string:)) })
                      .first(where: { $0.scheme == "https" || $0.scheme == "http" })
            else { return nil }
            return (file.jsonInt("filetype") ?? 0, url)
        }
        guard let best = playable.max(by: { $0.size < $1.size }) else { return nil }
        return MusicVideo(url: best.url, quality: quality(best.size))
    }

    /// QQ's file types: 10 is 360p, 20 480p, 30 720p, 40 1080p
    /// (MusicVideos.swift:121-130).
    static func quality(_ type: Int) -> String? {
        switch type {
        case 10: "360p"
        case 20: "480p"
        case 30: "720p"
        case 40: "1080p"
        default: nil
        }
    }

    private static func nonEmpty(_ text: String?) -> String? { text.flatMap { $0.isEmpty ? nil : $0 } }
}

// MARK: - NetEase Cloud Music

/// NetEase Cloud Music, searched with NetEase's own search, or
/// through GD Studio's API when that doesn't answer, with durations
/// and covers from NetEase's own song details in one more request.
public struct NeteaseMusicCatalog: MusicCatalogSource {
    public let platform = MusicPlatform.netease
    public let session: URLSession
    public static let pageSize = 20
    static let timeout: TimeInterval = 6
    static let searchEndpoint = URL(string: "https://music.163.com/api/cloudsearch/pc")!
    static let detailEndpoint = URL(string: "https://music.163.com/api/song/detail/")!
    static let gdEndpoint = URL(string: "https://music-api.gdstudio.xyz/api.php")!

    public init(session: URLSession = .shared) { self.session = session }

    public func search(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        // NetEase's own search first: one request that brings
        // durations and covers, outside GD Studio's budget.
        do {
            var components = URLComponents(url: Self.searchEndpoint, resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "s", value: query),
                URLQueryItem(name: "type", value: "1"),
                URLQueryItem(name: "limit", value: String(Self.pageSize)),
                URLQueryItem(name: "offset", value: String((page - 1) * Self.pageSize)),
            ]
            var request = URLRequest(url: components.url!, timeoutInterval: Self.timeout)
            request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            let (data, response) = try await session.fetchData(for: request)
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let result = root.jsonDict("result") {
                return (result.jsonArray("songs") ?? []).compactMap(Self.track)
            }
        } catch {
            if Task.isCancelled { throw SourceError.cancelled }
            // Fall through to GD Studio.
        }
        return try await searchThroughGD(query, page: page)
    }

    /// GD Studio's copy of the search, then NetEase song details for
    /// durations and covers. GD requests count against its 50/5min
    /// budget (see SourceResolver budgets).
    public func searchThroughGD(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        var components = URLComponents(url: Self.gdEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "types", value: "search"),
            URLQueryItem(name: "source", value: "netease"),
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: String(Self.pageSize)),
            URLQueryItem(name: "pages", value: String(page)),
        ]
        let request = URLRequest(url: components.url!, timeoutInterval: Self.timeout)
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.invalidResponse("GD search HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }
        var tracks = try Self.parseGD(data)
        guard !tracks.isEmpty else { return [] }
        // Without durations a NetEase song can't be told from a
        // preview, nor merged with QQ's by length.
        if let details = try? await details(tracks.compactMap { $0.catalogIDs?[.netease] }) {
            tracks = tracks.map { track in
                guard let id = track.catalogIDs?[.netease],
                      let detail = details[id] else { return track }
                return PlaylistTrack(
                    videoId: track.videoId, title: track.title, artist: track.artist,
                    durationSeconds: track.durationSeconds ?? detail.duration,
                    coverURLString: track.coverURLString ?? detail.cover,
                    source: track.source, catalogIDs: track.catalogIDs)
            }
        }
        return tracks
    }

    /// A playlist's details (name, cover, `trackCount`) and its
    /// first `limit` songs in order (Yingxia
    /// `NeteaseMusicCatalog.playlist`,
    /// `MusicNeteaseCollections.swift:45-79`, 65b207d; detail
    /// fields as its reader uses them,
    /// `MusicPlaylistReadersChina.swift:39-45`, c7e2eba: name,
    /// `coverImgUrl` at `?param=600y600`, `creator.nickname`,
    /// `trackCount`). Without an account NetEase lists ten songs
    /// in full and the rest by ID, which song details fill in 200
    /// at a time; the details come back in any order, so the
    /// playlist's order is restored from `trackIds`.
    public func playlist(id: String, limit: Int) async throws -> MusicCatalogPlaylist {
        var components = URLComponents(string: "https://music.163.com/api/v6/playlist/detail")!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "n", value: "1000"),
        ]
        let json = try await neteaseJSON(components.url!)
        guard let playlist = json.jsonDict("playlist") else {
            throw SourceError.invalidResponse("NetEase playlist: no detail")
        }
        var tracks = (playlist.jsonArray("tracks") ?? []).compactMap(Self.track)
        let listed = Set(tracks.compactMap { $0.catalogIDs?[.netease] })
        let missing = (playlist.jsonArray("trackIds") ?? [])
            .compactMap { $0.jsonString("id") }.filter { !listed.contains($0) }
        let wanted = Array(missing.prefix(max(0, limit - tracks.count)))
        for start in stride(from: 0, to: wanted.count, by: 200) {
            try Task.checkCancellation()
            let ids = wanted[start..<min(wanted.count, start + 200)]
            var detailComponents = URLComponents(url: Self.detailEndpoint, resolvingAgainstBaseURL: false)!
            detailComponents.queryItems = [URLQueryItem(name: "ids", value: "[" + ids.joined(separator: ",") + "]")]
            let detail = try await neteaseJSON(detailComponents.url!)
            let byID = Dictionary(
                (detail.jsonArray("songs") ?? []).compactMap(Self.track)
                    .compactMap { track in track.catalogIDs?[.netease].map { ($0, track) } },
                uniquingKeysWith: { first, _ in first })
            tracks += ids.compactMap { byID[$0] }
        }
        let cover = playlist.jsonString("coverImgUrl").map {
            $0.components(separatedBy: "?")[0] + "?param=600y600"
        }
        return MusicCatalogPlaylist(
            platform: .netease, id: id, name: playlist.jsonString("name") ?? "",
            coverURLString: cover,
            owner: playlist.jsonDict("creator")?.jsonString("nickname"),
            total: playlist.jsonInt("trackCount"),
            tracks: Array(tracks.prefix(limit)))
    }

    /// Parse a NetEase cloudsearch response body. Pure, tested.
    public static func parseCloudSearch(_ data: Data) throws -> [PlaylistTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root.jsonDict("result") else {
            throw SourceError.invalidResponse("NetEase search: not JSON")
        }
        return (result.jsonArray("songs") ?? []).compactMap(track)
    }

    /// Parse a GD Studio search response body (a bare JSON array).
    /// Pure, tested.
    public static func parseGD(_ data: Data) throws -> [PlaylistTrack] {
        guard let songs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                throw SourceError.invalidResponse("GD search: \(root.jsonString("error") ?? root.jsonString("msg") ?? "not a list")")
            }
            throw SourceError.invalidResponse("GD search: not JSON")
        }
        return songs.compactMap { song in
            guard let id = song.jsonString("id"), !id.isEmpty,
                  let title = song.jsonString("name"), !title.isEmpty else { return nil }
            let artists: [String]
            if let list = song["artist"] as? [String] { artists = list }
            else if let list = song["artist"] as? [[String: Any]] { artists = list.compactMap { $0.jsonString("name") } }
            else if let single = song.jsonString("artist") { artists = [single] }
            else { artists = [] }
            return PlaylistTrack(
                videoId: id, title: title, artist: artists.first,
                durationSeconds: nil, coverURLString: nil,
                source: .netease, catalogIDs: [.netease: id])
        }
    }

    /// Song details for a batch of NetEase ids (<= 200 per call).
    func details(_ ids: [String]) async throws -> [String: (duration: Double?, cover: String?)] {
        var components = URLComponents(url: Self.detailEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "ids", value: "[" + ids.joined(separator: ",") + "]")]
        var request = URLRequest(url: components.url!, timeoutInterval: Self.timeout)
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.fetchData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SourceError.invalidResponse("NetEase details: bad response")
        }
        return Self.parseDetails(root)
    }

    /// Parse a song/detail response object. Pure, tested.
    static func parseDetails(_ root: [String: Any]) -> [String: (duration: Double?, cover: String?)] {
        var out: [String: (duration: Double?, cover: String?)] = [:]
        for song in root.jsonArray("songs") ?? [] {
            guard let id = song.jsonString("id") else { continue }
            let milliseconds = song.jsonDouble("duration") ?? song.jsonDouble("dt")
            let album = song.jsonDict("album") ?? song.jsonDict("al")
            let picture = album?.jsonString("picUrl")
            out[id] = (
                duration: milliseconds.map { $0 / 1000 },
                cover: picture.map { $0 + "?param=300y300" }
            )
        }
        return out
    }

    /// One song as NetEase lists it in cloudsearch results.
    static func track(_ song: [String: Any]) -> PlaylistTrack? {
        guard let id = song.jsonString("id"), !id.isEmpty,
              let title = song.jsonString("name"), !title.isEmpty else { return nil }
        let artists = (song.jsonArray("ar") ?? song.jsonArray("artists") ?? [])
            .compactMap { $0.jsonString("name") }
        let album = song.jsonDict("al") ?? song.jsonDict("album")
        let milliseconds = song.jsonDouble("dt") ?? song.jsonDouble("duration")
        let cover = album?.jsonString("picUrl").map {
            $0.replacingOccurrences(of: "http://", with: "https://", options: .anchored) + "?param=300y300"
        }
        let albumID = album?.jsonString("id")
        return PlaylistTrack(
            videoId: id, title: title, artist: artists.first,
            durationSeconds: milliseconds.map { $0 / 1000 },
            coverURLString: cover,
            source: .netease, catalogIDs: [.netease: id],
            album: album?.jsonString("name"),
            albumIDs: albumID.map { [.netease: $0] })
    }
}
