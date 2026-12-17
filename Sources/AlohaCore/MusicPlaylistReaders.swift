import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Playlist readers (Yingxia `MusicPlaylistReadersChina.swift`,
// `MusicPlaylistReadersGlobal.swift`, c7e2eba)
//
// Public playlists of the music apps, read the way their share pages
// read them, without an account. NetEase, QQ Music, Kuwo and Migu
// are catalogs Aloha plays from, so their songs keep their IDs
// (read through Wave 1's `MusicCatalogPlaylist` endpoints, which
// already port the same calls); Kugou's, Qishui's, Apple Music's,
// Spotify's and YouTube Music's songs are name-only and get matched
// by name (see MusicPlaylistMatching.swift).
//
// JSON: Aloha has no `JSONValue`; these readers work on
// `JSONSerialization` values (`[String: Any]` / `[Any]`) with the
// small accessors below, in the same shape as the catalog parsers.
// `youtube` here means YouTube Music, NOT YouTube video.

extension MusicPlaylistReader {

    // MARK: - JSON accessors

    /// Nested JSON lookup: `nested(json, "data", "sections")`, as
    /// Yingxia's `json[path: "data", "sections"]` reads.
    static func nested(_ value: Any?, _ keys: String...) -> Any? {
        var current = value
        for key in keys {
            guard let dict = current as? [String: Any] else { return nil }
            current = dict[key]
        }
        return current
    }

    static func asString(_ value: Any?) -> String? {
        switch value {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    static func asInt(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: return number.intValue
        case let text as String: return Int(text)
        default: return nil
        }
    }

    static func asDouble(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let text as String: return Double(text)
        default: return nil
        }
    }

    static func asDict(_ value: Any?) -> [String: Any]? { value as? [String: Any] }

    static func asDictArray(_ value: Any?) -> [[String: Any]] { value as? [[String: Any]] ?? [] }

    static func asStringArray(_ value: Any?) -> [String] { value as? [String] ?? [] }

    // MARK: NetEase Cloud Music

    /// Without an account NetEase lists ten songs in full and the rest by ID, which song details fill in 200 at a time
    /// (Yingxia `readNetease`, `MusicPlaylistReadersChina.swift:19-47`, c7e2eba). Wave 1's
    /// `NeteaseMusicCatalog.playlist(id:limit:)` (`MusicCatalogs.swift:256-292`) already does that work;
    /// this reader only maps its answers onto the import model. A non-200 NetEase code is a
    /// private or removed playlist, so it reads as not found, as Yingxia maps it.
    func readNetease(_ id: String) async throws -> MusicImportedPlaylist {
        let found: MusicCatalogPlaylist
        do {
            found = try await NeteaseMusicCatalog(session: session).playlist(id: id, limit: limit)
        } catch let error as SourceError {
            if case .invalidResponse(let detail) = error,
                detail.hasPrefix("NetEase code") || detail == "NetEase playlist: no detail"
            {
                throw MusicPlaylistImportError.notFound
            }
            throw error
        }
        return MusicImportedPlaylist(
            service: .netease, name: found.name,
            cover: found.coverURLString.flatMap(URL.init(string:)),
            owner: found.owner, songs: found.tracks.map(MusicImportSong.init), total: found.total)
    }

    // MARK: QQ Music

    /// (Yingxia `readQQ`, `MusicPlaylistReadersChina.swift:53-65`, c7e2eba.) Wave 1's
    /// `QQMusicCatalog.playlist(id:limit:)` (`MusicCollectionCatalogs.swift:65-95`) reads the playlist
    /// (`title` / `picurl` / `creator.nick` or `host_nick` / `songnum`); a missing title reads as not found.
    func readQQ(_ id: String) async throws -> MusicImportedPlaylist {
        let found: MusicCatalogPlaylist
        do {
            found = try await QQMusicCatalog(session: session).playlist(id: id, limit: limit)
        } catch let error as SourceError {
            if case .invalidResponse(let detail) = error, detail == "QQ playlist: no detail" {
                throw MusicPlaylistImportError.notFound
            }
            throw error
        }
        return MusicImportedPlaylist(
            service: .qq, name: found.name,
            cover: found.coverURLString.flatMap(URL.init(string:)),
            owner: found.owner, songs: found.tracks.map(MusicImportSong.init), total: found.total)
    }

    // MARK: Kuwo

    /// (Yingxia `readKuwo`, `MusicPlaylistReadersChina.swift:71-109`, c7e2eba:
    /// `nplserver.kuwo.cn/pl.svc?op=getlistinfo`, pages 0..<50, rn 300, dedupe by id, stop on repeat
    /// page / empty / total.) Wave 1's `KuwoMusicCatalog.playlist(id:limit:)`
    /// (`MusicMiguKuwo.swift:287-326`) already does that work; a missing playlist reads as not found.
    func readKuwo(_ id: String) async throws -> MusicImportedPlaylist {
        let found: MusicCatalogPlaylist
        do {
            found = try await KuwoMusicCatalog(session: session).playlist(id: id, limit: limit)
        } catch let error as SourceError {
            if case .invalidResponse(let detail) = error, detail == "Kuwo playlist: not found" {
                throw MusicPlaylistImportError.notFound
            }
            throw error
        }
        return MusicImportedPlaylist(
            service: .kuwo, name: found.name,
            cover: found.coverURLString.flatMap(URL.init(string:)),
            owner: found.owner, songs: found.tracks.map(MusicImportSong.init), total: found.total)
    }

    // MARK: Migu

    /// (Yingxia `readMigu`, `MusicPlaylistReadersChina.swift:152-183`, c7e2eba:
    /// `MIGUM3.0/resource/playlist/v2.0` + `MIGUM2.0/v1.0/user/queryMusicListSongs.do`,
    /// pages 1...60 × 100, phone agent.) Wave 1's `MiguMusicCatalog.playlist(id:limit:)`
    /// (`MusicMiguKuwo.swift:125-152`) already does that work; a missing playlist reads as not found.
    func readMigu(_ id: String) async throws -> MusicImportedPlaylist {
        let found: MusicCatalogPlaylist
        do {
            found = try await MiguMusicCatalog(session: session).playlist(id: id, limit: limit)
        } catch let error as SourceError {
            if case .invalidResponse(let detail) = error, detail == "Migu playlist: not found" {
                throw MusicPlaylistImportError.notFound
            }
            throw error
        }
        return MusicImportedPlaylist(
            service: .migu, name: found.name,
            cover: found.coverURLString.flatMap(URL.init(string:)),
            owner: found.owner, songs: found.tracks.map(MusicImportSong.init), total: found.total)
    }
}

extension MusicPlaylistReader {

    // MARK: Kugou

    /// Kugou's share pages ask its servers with requests signed by an MD5 of the sorted parameters between two keys
    /// its web and Android apps carry. A playlist is a "global collection" (`collection_3_<owner>_<n>_0`); links also
    /// name it encoded (`gcid_…`) or by an older numeric ID.
    /// (Yingxia `readKugou`, `MusicPlaylistReadersChina.swift:222-281`, c7e2eba.)
    func readKugou(_ id: String) async throws -> MusicImportedPlaylist {
        let collection: String
        if id.hasPrefix("collection_") {
            collection = id
        } else if id.hasPrefix("gcid_") {
            collection = try await kugouDecode(id)
        } else if id.hasPrefix("special_") {
            let special = String(id.dropFirst("special_".count))
            let info = try await json(
                Self.url(
                    "https://mobilecdnbj.kugou.com/api/v5/special/info", [("specialid", special)]))
            guard let gid = Self.asString(Self.nested(info, "data", "global_specialid")),
                gid.hasPrefix("collection_")
            else {
                throw MusicPlaylistImportError.notFound
            }
            collection = gid
        } else {
            throw MusicPlaylistImportError.notFound
        }

        let time = "1586163242519"
        let infoParams =
            "appid=1058&specialid=0&global_specialid=\(collection)&format=jsonp&srcappid=2919&clientver=20000&clienttime=\(time)&mid=\(time)&uuid=\(time)&dfid=-"
        let info = try await json(
            URL(
                string:
                    "https://mobiles.kugou.com/api/v5/special/info_v2?\(infoParams)&signature=\(Self.kugouSignature(infoParams, web: true))"
            )!,
            agent: Self.phoneAgent,
            headers: [
                "mid": time, "Referer": "https://m3ws.kugou.com/share/index.php", "dfid": "-",
                "clienttime": time,
            ])
        guard let data = Self.asDict(info["data"]), let name = Self.asString(data["specialname"])
        else {
            throw MusicPlaylistImportError.notFound
        }
        let total = Self.asInt(data["songcount"])
        var songs: [MusicImportSong] = []
        var seen = Set<String>()
        for page in 1...40 where songs.count < limit {
            try Task.checkCancellation()
            let params =
                "specialid=0&need_sort=1&module=CloudMusic&clientver=11409&pagesize=300&global_collection_id=\(collection)&userid=0&page=\(page)&type=1&area_code=1&appid=1005"
            let json = try await json(
                URL(
                    string:
                        "https://pubsongscdn.kugou.com/v2/get_other_list_file?\(params)&signature=\(Self.kugouSignature(params))"
                )!)
            let found = Self.kugouSongs(json).filter {
                seen.insert("\($0.title)|\($0.artistLine)|\($0.duration ?? 0)").inserted
            }
            songs += found
            if found.isEmpty
                || songs.count >= total ?? Self.asInt(Self.nested(json, "data", "count")) ?? 0
            {
                break
            }
        }
        return MusicImportedPlaylist(
            service: .kugou, name: name, cover: Self.kugouImage(Self.asString(data["imgurl"])),
            owner: Self.asString(data["nickname"]), songs: songs, total: total)
    }

    /// An encoded playlist ID (`gcid_…`) as the global collection it stands for
    /// (Yingxia `kugouDecode`, `MusicPlaylistReadersChina.swift:286-305`, c7e2eba).
    func kugouDecode(_ gcid: String) async throws -> String {
        let params = "dfid=-&appid=1005&mid=0&clientver=20109&clienttime=640612895&uuid=-"
        let body = #"{"ret_info":1,"data":[{"id":"\#(gcid)","id_type":2}]}"#
        let json = try await postJSON(
            URL(
                string:
                    "https://t.kugou.com/v1/songlist/batch_decode?\(params)&signature=\(Self.kugouSignature(params, body: body))"
            )!,
            body: Data(body.utf8), agent: Self.phoneAgent,
            headers: ["Referer": "https://m.kugou.com/"])
        let list = Self.asDictArray(Self.nested(json, "data", "list"))
        guard let id = list.first.flatMap({ Self.asString($0["global_collection_id"]) }),
            id.hasPrefix("collection_")
        else {
            throw MusicPlaylistImportError.notFound
        }
        return id
    }

    /// Kugou's request signature: an MD5 of the sorted parameters between two keys
    /// (Yingxia `kugouSignature`, `MusicPlaylistReadersChina.swift:308-316`, c7e2eba).
    /// Aloha's `MD5.hex` (`MD5.swift`) stands in for CryptoKit's `Insecure.MD5`.
    static func kugouSignature(_ params: String, web: Bool = false, body: String = "") -> String {
        let key = web ? "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt" : "OIlwieks28dk2k092lksi2UIkp"
        let signed =
            key + params.split(separator: "&").map(String.init).sorted().joined() + body + key
        return MD5.hex(signed)
    }

    /// Kugou names a song "Artist - Title"; the artists are listed apart too
    /// (Yingxia `kugouSongs`, `MusicPlaylistReadersChina.swift:321-345`, c7e2eba).
    static func kugouSongs(_ json: [String: Any]) -> [MusicImportSong] {
        Self.asDictArray(Self.nested(json, "data", "info")).compactMap { song in
            guard let name = Self.asString(song["name"]).map(musicPlainText), !name.isEmpty else {
                return nil
            }
            var artists = Self.asDictArray(song["singerinfo"]).compactMap {
                Self.asString($0["name"])
            }
            var title = name
            if let range = name.range(of: " - ") {
                title = String(name[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if artists.isEmpty {
                    artists = name[..<range.lowerBound].components(separatedBy: "、").map {
                        $0.trimmingCharacters(in: .whitespaces)
                    }
                }
            }
            return MusicImportSong(
                title: title, artists: artists,
                album: Self.asString(Self.nested(song, "albuminfo", "name")),
                duration: Self.asDouble(song["timelen"]).map { $0 / 1000 })
        }
    }

    /// "http://imge.kugou.com/soft/collection/{size}/…" at 400 pixels
    /// (Yingxia `kugouImage`, `MusicPlaylistReadersChina.swift:350-356`, c7e2eba).
    static func kugouImage(_ text: String?) -> URL? {
        guard let text, !text.isEmpty else { return nil }
        return URL(
            string: text.replacingOccurrences(of: "{size}", with: "400").replacingOccurrences(
                of: "http://", with: "https://", options: .anchored))
    }

    /// The playlist a Kugou share page names, as a global collection or an encoded ID
    /// (Yingxia `kugouID(inPage:)`, `MusicPlaylistReadersChina.swift:361-371`, c7e2eba).
    static func kugouID(inPage page: String) -> String? {
        for pattern in [#"collection_\d+_\d+_\d+_\d+"#, #"gcid_[A-Za-z0-9]+"#] {
            if let range = page.range(of: pattern, options: .regularExpression) {
                return String(page[range])
            }
        }
        return nil
    }
}

extension MusicPlaylistReader {

    // MARK: Qishui (汽水音乐)

    /// The app's own playlist API: 200 songs a request, then the cursor it gives back. Hosts tried in turn
    /// (Yingxia `readQishui`, `MusicPlaylistReadersChina.swift:382-436`, c7e2eba).
    static let qishuiHosts = [
        "https://beta-luna.douyin.com", "https://api.qishui.com", "https://api5-lf.qishui.com",
    ]

    func readQishui(_ id: String) async throws -> MusicImportedPlaylist {
        var songs: [MusicImportSong] = []
        var seen = Set<String>()
        var cursor = "0"
        var info: [String: Any]?
        var host = 0
        for _ in 0..<50 where songs.count < limit {
            try Task.checkCancellation()
            let body = try JSONSerialization.data(withJSONObject: [
                "playlist_id": id, "cursor": cursor, "count": 200,
            ])
            var page: [String: Any]?
            var failure: Error?
            for attempt in 0..<Self.qishuiHosts.count {
                let index = (host + attempt) % Self.qishuiHosts.count
                do {
                    let json = try await postJSON(
                        URL(string: Self.qishuiHosts[index] + "/luna/playlist/detail")!, body: body,
                        agent: "Luna/19.1.0 Android")
                    if Self.asString(Self.nested(json, "playlist", "title"))?.isEmpty == false {
                        page = json
                        host = index
                        break
                    }
                } catch { failure = error }
            }
            guard let page else {
                if info == nil {
                    throw failure.map(MusicPlaylistImportError.init)
                        ?? MusicPlaylistImportError.notFound
                }
                break
            }
            info = info ?? Self.asDict(page["playlist"])
            let found = Self.qishuiSongs(page).filter {
                seen.insert($0.track?.id ?? "\($0.title)|\($0.artistLine)|\($0.duration ?? 0)")
                    .inserted
            }
            songs += found
            let next = Self.asString(page["next_cursor"]) ?? ""
            if page["has_more"] as? Bool != true || next.isEmpty || next == cursor || found.isEmpty
            {
                break
            }
            cursor = next
        }
        guard let info else { throw MusicPlaylistImportError.notFound }
        return MusicImportedPlaylist(
            service: .qishui, name: Self.asString(info["title"]) ?? "",
            cover: Self.qishuiImage(info["url_cover"]),
            owner: Self.asString(Self.nested(info, "owner", "nickname")), songs: songs,
            total: Self.asInt(info["count_tracks"]))
    }

    /// (Yingxia `qishuiSongs`, `MusicPlaylistReadersChina.swift:439-455`, c7e2eba.)
    static func qishuiSongs(_ json: [String: Any]) -> [MusicImportSong] {
        Self.asDictArray(json["media_resources"]).compactMap { media in
            guard Self.asString(media["type"]) == "track" else { return nil }
            let song =
                Self.asDict(Self.nested(media, "entity", "track_wrapper", "track"))
                ?? Self.asDict(Self.nested(media, "entity", "track"))
            guard let song, let title = Self.asString(song["name"]), !title.isEmpty else {
                return nil
            }
            return MusicImportSong(
                title: title,
                artists: Self.asDictArray(song["artists"]).compactMap { Self.asString($0["name"]) },
                album: Self.asString(Self.nested(song, "album", "name")),
                duration: Self.asDouble(song["duration"]).map { $0 / 1000 })
        }
    }

    /// A picture as Qishui describes it: hosts, a URI and a template prefix
    /// (Yingxia `qishuiImage`, `MusicPlaylistReadersChina.swift:460-468`, c7e2eba).
    static func qishuiImage(_ image: Any?) -> URL? {
        guard let image = Self.asDict(image), let uri = Self.asString(image["uri"]),
            let host = Self.asStringArray(image["urls"]).first
        else { return nil }
        let template = Self.asString(image["template_prefix"]) ?? "tplv-b829550vbb"
        return URL(string: host + uri + "~" + template + "-resize:600:600.jpg")
    }
}

extension MusicPlaylistReader {

    // MARK: Apple Music

    /// The playlist's web page, whose server data lists the first 100 songs.
    /// (Yingxia `readAppleMusic`, `MusicPlaylistReadersGlobal.swift:17-39`, c7e2eba, web-page path only.)
    ///
    /// GAP (plan §7): Yingxia tries its own `yingxia-music` Worker first
    /// (`appleMusicFromWorker`, `:30-41`, `AppleMusicCatalog.endpoint` + `/playlist?id&storefront`),
    /// which lists all songs with a MusicKit key. Aloha has no such worker or key, so that path
    /// cannot be copied; only the web page is read, and playlists longer than 100 songs import
    /// their first 100. No substitute is invented.
    func readAppleMusic(_ id: String, storefront: String, page: URL) async throws
        -> MusicImportedPlaylist
    {
        var address = page
        if address.host?.lowercased() != "music.apple.com" || !address.path.contains(id) {
            address = URL(string: "https://music.apple.com/\(storefront)/playlist/\(id)")!
        }
        let response = try await get(address, agent: Self.safariAgent)
        // A playlist missing in the storefront sends the browser to the storefront's front page.
        if let final = response.url, !final.path.contains(id) {
            throw MusicPlaylistImportError.notFound
        }
        guard let playlist = Self.appleMusicPage(String(decoding: response.body, as: UTF8.self))
        else {
            throw MusicPlaylistImportError.notFound
        }
        return playlist
    }

    /// The playlist in an Apple Music web page's `serialized-server-data`: its header and its track list
    /// (Yingxia `appleMusicPage`, `MusicPlaylistReadersGlobal.swift:76-106`, c7e2eba).
    static func appleMusicPage(_ page: String) -> MusicImportedPlaylist? {
        guard let start = page.range(of: #"id="serialized-server-data">"#),
            let end = page.range(of: "</script>", range: start.upperBound..<page.endIndex),
            let json = try? JSONSerialization.jsonObject(
                with: Data(page[start.upperBound..<end.lowerBound].utf8)) as? [String: Any]
        else { return nil }
        let sections: [[String: Any]]
        if let first = Self.asDictArray(json["data"]).first,
            let found = Self.nested(first, "data", "sections") as? [[String: Any]]
        {
            sections = found
        } else {
            sections = Self.asDictArray(Self.nested(json, "data", "sections"))
        }
        guard
            let header = sections.first(where: {
                Self.asString($0["itemKind"]) == "containerDetailHeaderLockup"
            })
            .flatMap({ Self.asDictArray($0["items"]).first }),
            let name = Self.asString(header["title"])
        else { return nil }
        let songs: [MusicImportSong] = sections.filter {
            Self.asString($0["itemKind"]) == "trackLockup"
        }
        .flatMap { Self.asDictArray($0["items"]) }.compactMap { item in
            guard let title = Self.asString(item["title"]), !title.isEmpty else { return nil }
            let artist =
                Self.asString(item["artistName"])
                ?? Self.asDictArray(item["subtitleLinks"]).first.flatMap({
                    Self.asString($0["title"])
                }) ?? ""
            return MusicImportSong(
                title: title, artists: appleArtists(artist),
                album: Self.asDictArray(item["tertiaryLinks"]).first.flatMap({
                    Self.asString($0["title"])
                }),
                duration: Self.asDouble(item["duration"]).map { $0 / 1000 })
        }
        return MusicImportedPlaylist(
            service: .appleMusic, name: name,
            cover: appleArtwork(Self.asString(Self.nested(header, "artwork", "dictionary", "url"))),
            owner: Self.asDictArray(header["subtitleLinks"]).first.flatMap({
                Self.asString($0["title"])
            }),
            songs: songs, total: Self.asInt(header["trackCount"]))
    }

    /// Apple joins several artists in one name: "A & B", "A, B & C"
    /// (Yingxia `appleArtists`, `MusicPlaylistReadersGlobal.swift:111-117`, c7e2eba).
    static func appleArtists(_ name: String) -> [String] {
        name.replacingOccurrences(
            of: #"\s*(?:&|,|，|、)\s*"#, with: "\u{1F}", options: .regularExpression
        )
        .components(separatedBy: "\u{1F}").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty
        }
    }

    /// An Apple artwork template ("…/{w}x{h}{c}.{f}") at 600 pixels
    /// (Yingxia `appleArtwork`, `MusicPlaylistReadersGlobal.swift:122-126`, c7e2eba).
    /// Aloha's `AppleMusicCatalog` has no template helper (it only upsizes iTunes
    /// 100px artwork), so the template is filled in here: `{w}`/`{h}` at 600,
    /// `{c}` as "bb", `{f}` as "jpg".
    static func appleArtwork(_ template: String?) -> URL? {
        guard let template else { return nil }
        let url =
            template
            .replacingOccurrences(of: "{c}", with: "bb")
            .replacingOccurrences(of: "{w}", with: "600")
            .replacingOccurrences(of: "{h}", with: "600")
            .replacingOccurrences(of: "{f}", with: "jpg")
        return URL(string: url)
    }

    // MARK: Spotify

    /// The playlist's embed page, which lists its first 100 songs: the rest need Spotify's own API and a developer key
    /// (Yingxia `readSpotify`, `MusicPlaylistReadersGlobal.swift:134-152`, c7e2eba).
    func readSpotify(_ id: String) async throws -> MusicImportedPlaylist {
        let response = try await get(
            URL(string: "https://open.spotify.com/embed/playlist/\(id)")!, agent: Self.safariAgent)
        let page = String(decoding: response.body, as: UTF8.self)
        guard let playlist = Self.spotifyEmbed(page) else {
            // Spotify answers 451 inside the page where it isn't offered.
            if page.contains("\"status\":451") {
                throw MusicPlaylistImportError.failed(
                    "Spotify isn't available in this country or region.")
            }
            throw MusicPlaylistImportError.notFound
        }
        return playlist
    }

    static let spotifyEmbedLimit = 100

    /// (Yingxia `spotifyEmbed`, `MusicPlaylistReadersGlobal.swift:158-183`, c7e2eba.)
    static func spotifyEmbed(_ page: String) -> MusicImportedPlaylist? {
        guard let data = embeddedJSON(in: page, after: #"id="__NEXT_DATA__""#),
            let entity = Self.asDict(
                Self.nested(data, "props", "pageProps", "state", "data", "entity")),
            let name = Self.asString(entity["name"]) ?? Self.asString(entity["title"])
        else { return nil }
        let rawTracks = Self.asDictArray(entity["trackList"])
        let songs: [MusicImportSong] = rawTracks.compactMap { item in
            guard let title = Self.asString(item["title"]), !title.isEmpty else { return nil }
            let artists = (Self.asString(item["subtitle"]) ?? "").components(separatedBy: ", ").map
            { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return MusicImportSong(
                title: title, artists: artists,
                duration: Self.asDouble(item["duration"]).map { $0 / 1000 })
        }
        let cover = Self.asDictArray(Self.nested(entity, "coverArt", "sources")).first.flatMap({
            Self.asString($0["url"])
        })
        // The page never says how long the playlist is: a full page of songs may be only the start.
        // Judged by the raw list, not the songs kept: title-less tracks (unavailable, local files)
        // are dropped above, and a full page short of them read as a whole 97-song playlist,
        // notice and all (Yingxia `spotifyEmbed`, `MusicPlaylistReadersGlobal.swift:100`, HEAD 1e1ac37, #5799).
        return MusicImportedPlaylist(
            service: .spotify, name: name, cover: cover.flatMap(URL.init(string:)),
            owner: Self.asString(entity["subtitle"]), songs: songs,
            total: rawTracks.count >= spotifyEmbedLimit ? nil : songs.count)
    }
    // MARK: YouTube Music

    /// YouTube Music's web API, as its site asks it: no key or
    /// account for a public playlist, 100 songs a request
    /// (Yingxia `readYouTube`,
    /// `MusicPlaylistReadersGlobal.swift:106-128`). Jack
    /// 2026-12-17: the top import is Yingxia's and works
    /// Yingxia's way — read the list, match by name, review,
    /// save — so the host reader is back; a YouTube platform
    /// plugin, when installed, still reads first.
    func readYouTube(_ id: String) async throws -> MusicImportedPlaylist {
        let endpoint = URL(string: "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false")!
        let headers = ["Origin": "https://music.youtube.com", "Referer": "https://music.youtube.com/"]
        func ask(_ fields: [String: Any]) async throws -> [String: Any] {
            var body = fields
            body["context"] = ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20251201.01.00", "hl": "en"]]
            return try await postJSON(
                endpoint, body: try JSONSerialization.data(withJSONObject: body),
                agent: Self.safariAgent, headers: headers)
        }
        let first = try await ask(["browseId": id.hasPrefix("VL") ? id : "VL" + id])
        guard var playlist = Self.youTubePage(first) else {
            throw MusicPlaylistImportError.notFound
        }
        var token = Self.youTubeContinuation(first)
        var pages = 0
        while let next = token, playlist.songs.count < limit, pages < 60 {
            try Task.checkCancellation()
            let json = try await ask(["continuation": next])
            let more = Self.youTubeSongs(json)
            if more.isEmpty { break }
            playlist.songs += more
            token = Self.youTubeContinuation(json)
            pages += 1
        }
        return playlist
    }

    /// (Yingxia `youTubePage`, `MusicPlaylistReadersGlobal.swift:130-140`.)
    static func youTubePage(_ json: [String: Any]) -> MusicImportedPlaylist? {
        let header = asDict(firstValue("musicResponsiveHeaderRenderer", in: json))
            ?? asDict(firstValue("musicDetailHeaderRenderer", in: json))
        guard let header, let name = runs(header["title"]), !name.isEmpty else { return nil }
        let counts = [header["secondSubtitle"], header["subtitle"]]
            .compactMap { runs($0) }.joined(separator: " ")
        let total = counts.range(
            of: #"([\d,]+)\s*(?:tracks?|songs?|videos?)"#, options: .regularExpression
        ).flatMap { Int(counts[$0].filter(\.isNumber)) }
        let thumbnails = asDictArray(
            nested(firstValue("musicThumbnailRenderer", in: header), "thumbnail", "thumbnails"))
        return MusicImportedPlaylist(
            service: .youtube, name: name,
            cover: thumbnails.last.flatMap({ asString($0["url"]) }).flatMap(URL.init(string:)),
            owner: runs(header["straplineTextOne"]),
            songs: youTubeSongs(json), total: total)
    }

    /// (Yingxia `youTubeSongs`, `MusicPlaylistReadersGlobal.swift:142-168`.)
    static func youTubeSongs(_ json: [String: Any]) -> [MusicImportSong] {
        // A playlist's own songs are on its shelf; an owner's page adds a shelf of suggestions after it.
        let shelf = firstValue("musicPlaylistShelfRenderer", in: json) ?? json
        return allValues("musicResponsiveListItemRenderer", in: shelf).compactMap { value in
            guard let item = asDict(value) else { return nil }
            let columns = asDictArray(item["flexColumns"]).map {
                nested($0, "musicResponsiveListItemFlexColumnRenderer", "text")
            }
            guard let raw = columns.first.flatMap({ runs($0) }), !raw.isEmpty else { return nil }
            let byline = columns.count > 1 ? asDictArray(nested(columns[1], "runs")) : []
            // The artists link to artist pages; a video's uploader links to a channel.
            var artists = byline.filter {
                nested($0, "navigationEndpoint", "browseEndpoint") != nil
            }.compactMap { asString($0["text"]) }
            if artists.isEmpty {
                artists = byline.compactMap { asString($0["text"]) }
                    .filter { ![" & ", ", ", " • ", " · "].contains($0) }
            }
            let album = columns.count > 2 ? columns[2].flatMap({ runs($0) }) : nil
            let length = asDictArray(item["fixedColumns"]).first.flatMap {
                runs(nested($0, "musicResponsiveListItemFixedColumnRenderer", "text"))
            }
            let type = asString(nested(
                asDictArray(nested(columns.first ?? nil, "runs")).first,
                "navigationEndpoint", "watchEndpoint", "watchEndpointMusicSupportedConfigs",
                "watchEndpointMusicConfig", "musicVideoType"))
            var title = raw
            // Songs ("ATV") carry clean names; music videos and uploads carry the video's title.
            if type != "MUSIC_VIDEO_TYPE_ATV" {
                let cleaned = cleanVideoTitle(raw, channel: artists.first ?? "")
                title = cleaned.title
                if let artist = cleaned.artist { artists = MusicPlaylistText.split(artist) }
            }
            artists = artists.map { channelName($0) }.filter { !$0.isEmpty }
            return MusicImportSong(
                title: title, artists: artists,
                album: album.flatMap { $0.isEmpty ? nil : $0 },
                duration: seconds(length))
        }
    }

    /// Words in a video title's brackets that describe the video, not the song
    /// (Yingxia `videoWords`, `MusicPlaylistReadersGlobal.swift:171-172`).
    static let videoWords = [
        "official", "video", "audio", "lyric", "lyrics", "visualizer", "mv", "m/v", "hd", "4k",
        "hq", "color coded", "官方", "歌词", "歌詞", "动态", "動態", "高音质", "高音質", "完整版", "公式",
    ]

    /// "Artist - Song (Official Music Video)" as the song and its artist
    /// (Yingxia `cleanVideoTitle`, `MusicPlaylistReadersGlobal.swift:176-190`).
    static func cleanVideoTitle(_ title: String, channel: String) -> (title: String, artist: String?) {
        var text = title
        let bracket = try! NSRegularExpression(pattern: #"\s*[\(\[（【「]([^\)\]）】」]*)[\)\]）】」]"#)
        for match in bracket.matches(
            in: text, range: NSRange(text.startIndex..., in: text)).reversed()
        {
            guard let inner = Range(match.range(at: 1), in: text),
                let whole = Range(match.range, in: text)
            else { continue }
            let words = text[inner].lowercased()
            if videoWords.contains(where: { words.range(of: $0, options: .caseInsensitive) != nil }) {
                text.removeSubrange(whole)
            }
        }
        text = text.trimmingCharacters(in: .whitespaces)
        for separator in [" - ", " – ", " — ", " | "] {
            guard let range = text.range(of: separator) else { continue }
            let left = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !left.isEmpty, !right.isEmpty else { continue }
            // "Song | Artist" when the channel's name is on the right.
            if separator == " | "
                || MusicMatching.normalize(right) == MusicMatching.normalize(channelName(channel))
            {
                return (left, right)
            }
            return (right, left)
        }
        return (text, nil)
    }

    /// "Artist - Topic", "ArtistVEVO", "Artist Official": the artist
    /// (Yingxia `channelName`, `MusicPlaylistReadersGlobal.swift:193-199`).
    static func channelName(_ name: String) -> String {
        var text = name
        for suffix in [" - Topic", "VEVO", " Official", " official", "官方頻道", "官方频道", "官方"]
        where text.hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count))
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// (Yingxia `youTubeContinuation`, `MusicPlaylistReadersGlobal.swift:201-203`.)
    static func youTubeContinuation(_ json: [String: Any]) -> String? {
        asString(nested(firstValue("continuationCommand", in: json), "token"))
            ?? asString(nested(firstValue("nextContinuationData", in: json), "continuation"))
    }

    /// A text's runs joined (Yingxia `runs`,
    /// `MusicPlaylistReadersGlobal.swift:206-209`).
    static func runs(_ text: Any?) -> String? {
        guard let dict = asDict(text) else { return nil }
        guard let parts = dict["runs"] as? [Any] else { return asString(dict["simpleText"]) }
        return parts.compactMap { asString(asDict($0)?["text"]) }.joined()
    }

    /// The first value under `key`, depth first (Yingxia
    /// `first`, `MusicPlaylistReadersGlobal.swift:212-222`).
    static func firstValue(_ key: String, in json: Any) -> Any? {
        switch json {
        case let dict as [String: Any]:
            if let value = dict[key] { return value }
            for value in dict.values {
                if let found = firstValue(key, in: value) { return found }
            }
            return nil
        case let values as [Any]:
            for value in values {
                if let found = firstValue(key, in: value) { return found }
            }
            return nil
        default: return nil
        }
    }

    /// Every value under `key`, in document order (Yingxia
    /// `all`, `MusicPlaylistReadersGlobal.swift:225-239`).
    static func allValues(_ key: String, in json: Any) -> [Any] {
        var found: [Any] = []
        func walk(_ value: Any) {
            switch value {
            case let dict as [String: Any]:
                if let match = dict[key] { found.append(match); return }
                // Dictionaries have no order, but the lists inside them do.
                for key in dict.keys.sorted() { walk(dict[key]!) }
            case let values as [Any]: values.forEach(walk)
            default: break
            }
        }
        walk(json)
        return found
    }
}

// MARK: - Service channel id

extension MusicPlaylistService {
    /// The channel id whose platform plugin reads this
    /// service's playlists (`catalog@1.getPlaylistDetail`), or
    /// nil for pasted text (parsed by the host). YouTube's is
    /// its platform plugin; without one the host Yingxia
    /// reader reads it (Jack 2026-12-17).
    public var channelID: String? {
        switch self {
        case .netease: "netease"
        case .qq: "qq"
        case .kugou: "kugou"
        case .kuwo: "kuwo"
        case .migu: "migu"
        case .qishui: "qishui"
        case .appleMusic: "apple"
        case .spotify: "spotify"
        case .youtube: "youtube"
        case .text: nil
        }
    }
}
