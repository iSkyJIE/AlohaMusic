import Foundation

// MARK: - Plugin item models
//
// Adapted from Coda 0.1.6 (575e364)
// `Sources/Coda/Core/Plugins/PluginModels.swift:1-252`.
// Coda converts plugin JSON into its catalog models
// (`ProviderSong`, `ProviderPlaylist`, …) and registers them
// in `PlatformCatalogStore`; Aloha has no such catalog (its
// search/playback do not consume platform plugins yet —
// stated gap), so the same shapes land in plain structs that
// keep the plugin's own id and private `data` untouched,
// ready to hand back to the plugin (`json(_:)`), which is
// the part of the contract plugins rely on. Field mapping,
// the `_artists`/`_album`/… data keys and the lyrics
// conversion follow the source line for line; Coda's
// legacy-item fields (`qqSongId`, bodian/qishui handles,
// flat-key stripping of pre-plugin saves) are dropped
// because Aloha never saved Coda catalog items.

/// A song a plugin returned (`search@1`, `library@1`, …).
struct AlohaPluginSong: Identifiable, Hashable, Sendable {
    /// The plugin's own id for the song.
    var id: String
    var title: String
    var artists: String
    var album: String
    var coverURL: URL?
    var duration: TimeInterval
    var fee: Int
    /// The plugin's private data, handed back unchanged.
    var data: AlohaPluginData
    /// The platform (source id) that served it.
    var provider: String
}

/// A playlist a plugin returned.
struct AlohaPluginPlaylist: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var coverURL: URL?
    var trackCount: Int
    var ownerID: String?
    var isOwned: Bool?
    var isSubscribed: Bool?
    /// The list's introduction, read from `getPlaylistDetail`
    /// (coda.d.ts Playlist.description).
    var description: String? = nil
    var data: AlohaPluginData
    var provider: String
}

/// An album a plugin returned.
struct AlohaPluginAlbum: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var artistName: String
    var coverURL: URL?
    var trackCount: Int?
    var releaseType: String?
    var releaseDateMS: Int?
    /// Album introduction / first credited artist, read from
    /// `getAlbumDetail` (coda.d.ts Album.description,
    /// artists ArtistCredit id/coverUrl).
    var description: String? = nil
    var artistID: String? = nil
    var artistAvatarURL: URL? = nil
    var provider: String
}

/// An artist a plugin returned.
struct AlohaPluginArtist: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var coverURL: URL?
    var description: String? = nil
    /// Coda ArtistSummary alias / musicSize / albumSize
    /// (Models.swift:300-324), read when the plugin
    /// returns them; the hero subtitle is the alias and
    /// the metadata line the catalog counts
    /// (ArtistDetailView.swift:204-223).
    var alias: [String] = []
    var musicSize: Int = 0
    var albumSize: Int = 0
    var provider: String
}

/// Lyrics a plugin returned (`lyrics@1.getLyrics`), opened
/// and normalized as Coda does (QRC/KRC decrypted, word
/// timing as YRC, `PluginModels.swift:196-252`).
struct AlohaPluginLyrics: Equatable, Sendable {
    var lrc: String?
    var translation: String?
    var romanization: String?
    var yrc: String?
    var instrumental = false
    /// TTML-sourced (Apple): Coda's curated bonus
    /// (`LyricsMatching.swift:91-93`).
    var ttml = false
}

/// Converts between the JSON shapes plugins exchange
/// (PluginSDK/coda.d.ts) and the structs above.
/// (Coda `PluginModels`.)
enum AlohaPluginModels {
    static let artistsKey = "_artists"
    static let albumKey = "_album"
    static let likedKey = "_liked"
    static let dailyKey = "_daily"
    static let playCountKey = "_playCount"
    static let copywriterKey = "_copywriter"
    static let creatorNameKey = "_creatorName"
    static let creatorAvatarKey = "_creatorAvatar"
    static let kindKey = "_kind"
    /// Lists the account cannot save to its library (generated or AI lists).
    static let fixedKey = "_fixed"

    // MARK: Plugin → Aloha (PluginModels.swift:26-135)

    static func song(_ value: AlohaJSONValue, provider: String) -> AlohaPluginSong? {
        guard let object = value.object, let id = object["id"]?.string, !id.isEmpty else { return nil }
        var data = object["data"]?.object ?? [:]
        data[AlohaPluginData.handleKey] = .string(id)
        let artists = credits(object["artists"] ?? object["artist"])
        if artists.contains(where: { $0.id != nil }) {
            data[artistsKey] = .array(artists.map { ["id": $0.id.map(AlohaJSONValue.string) ?? .null, "name": .string($0.name)] })
        }
        var albumName = ""
        switch object["album"] {
        case .string(let name): albumName = name
        case .object(let album):
            albumName = album["name"]?.string ?? album["title"]?.string ?? ""
            if let albumID = album["id"]?.string, !albumID.isEmpty { data[albumKey] = ["id": .string(albumID), "name": .string(albumName)] }
        default: break
        }
        let fee = object["fee"]?.int ?? (object["vip"]?.bool == true ? 1 : 0)
        if let kind = object["kind"]?.string, !kind.isEmpty { data[kindKey] = .string(kind) }
        return AlohaPluginSong(
            id: id, title: object["title"]?.string ?? object["name"]?.string ?? "",
            artists: artists.map(\.name).joined(separator: " / "), album: albumName,
            coverURL: url(object["coverUrl"]), duration: (object["durationMs"]?.double ?? 0) / 1000,
            fee: fee, data: data, provider: provider)
    }

    static func songs(_ value: AlohaJSONValue?, provider: String) -> [AlohaPluginSong] {
        items(value).compactMap { song($0, provider: provider) }
    }

    static func playlist(_ value: AlohaJSONValue, provider: String) -> AlohaPluginPlaylist? {
        guard let object = value.object, let id = object["id"]?.string, !id.isEmpty else { return nil }
        var data = object["data"]?.object ?? [:]
        data[AlohaPluginData.handleKey] = .string(id)
        let type = object["type"]?.string ?? "playlist"
        if type != "playlist" { data[kindKey] = .string(type) }
        if object["isLiked"]?.bool == true { data[likedKey] = true }
        if object["isDaily"]?.bool == true { data[dailyKey] = true }
        if let playCount = object["playCount"]?.int, playCount > 0 { data[playCountKey] = .number(Double(playCount)) }
        if let copywriter = object["copywriter"]?.string, !copywriter.isEmpty { data[copywriterKey] = .string(copywriter) }
        if let creatorName = object["creatorName"]?.string, !creatorName.isEmpty { data[creatorNameKey] = .string(creatorName) }
        if let avatar = url(object["creatorAvatarUrl"]) { data[creatorAvatarKey] = .string(avatar.absoluteString) }
        if object["subscribable"]?.bool == false { data[fixedKey] = true }
        return AlohaPluginPlaylist(
            id: id, title: object["title"]?.string ?? object["name"]?.string ?? "",
            coverURL: url(object["coverUrl"]), trackCount: object["trackCount"]?.int ?? 0,
            ownerID: object["ownerId"]?.string, isOwned: object["isOwned"]?.bool,
            isSubscribed: object["isSubscribed"]?.bool,
            description: object["description"]?.string.flatMap { $0.isEmpty ? nil : $0 },
            data: data, provider: provider)
    }

    static func playlists(_ value: AlohaJSONValue?, provider: String) -> [AlohaPluginPlaylist] {
        items(value).compactMap { playlist($0, provider: provider) }
    }

    static func album(_ value: AlohaJSONValue, provider: String) -> AlohaPluginAlbum? {
        guard let object = value.object, let id = object["id"]?.string, !id.isEmpty else { return nil }
        let artist: String = switch object["artist"] ?? object["artists"] {
        case .string(let name): name
        case let other?: credits(other).map(\.name).joined(separator: " / ")
        case nil: ""
        }
        let credit = credits(object["artist"] ?? object["artists"]).first
        let avatar: URL? = switch object["artist"] ?? object["artists"] {
        case .object: url((object["artist"] ?? object["artists"])?["coverUrl"])
        case .array(let list): url(list.first?["coverUrl"])
        default: nil
        }
        return AlohaPluginAlbum(id: id, title: object["title"]?.string ?? object["name"]?.string ?? "", artistName: artist,
                                coverURL: url(object["coverUrl"]), trackCount: object["trackCount"]?.int,
                                releaseType: object["releaseType"]?.string, releaseDateMS: object["releaseDate"]?.int,
                                description: object["description"]?.string.flatMap { $0.isEmpty ? nil : $0 },
                                artistID: credit?.id, artistAvatarURL: avatar,
                                provider: provider)
    }

    static func albums(_ value: AlohaJSONValue?, provider: String) -> [AlohaPluginAlbum] {
        items(value).compactMap { album($0, provider: provider) }
    }

    static func artist(_ value: AlohaJSONValue, provider: String) -> AlohaPluginArtist? {
        guard let object = value.object, let id = object["id"]?.string, !id.isEmpty else { return nil }
        let alias: [String] = switch object["alias"] ?? object["aliases"] {
        case .array(let list): list.compactMap { $0.string }.filter { !$0.isEmpty }
        case .string(let text): text.isEmpty ? [] : [text]
        default: []
        }
        return AlohaPluginArtist(id: id, name: object["name"]?.string ?? "", coverURL: url(object["coverUrl"]),
                                 description: (object["description"] ?? object["briefDesc"])?.string.flatMap { $0.isEmpty ? nil : $0 },
                                 alias: alias,
                                 musicSize: object["musicSize"]?.int ?? object["songCount"]?.int ?? object["trackCount"]?.int ?? 0,
                                 albumSize: object["albumSize"]?.int ?? object["albumCount"]?.int ?? 0,
                                 provider: provider)
    }

    static func artists(_ value: AlohaJSONValue?, provider: String) -> [AlohaPluginArtist] {
        items(value).compactMap { artist($0, provider: provider) }
    }

    /// A list, or a page's `items`.
    static func items(_ value: AlohaJSONValue?) -> [AlohaJSONValue] {
        value?.array ?? value?["items"]?.array ?? []
    }

    static func url(_ value: AlohaJSONValue?) -> URL? {
        guard let text = value?.string, !text.isEmpty else { return nil }
        return URL(string: text) ?? AlohaPluginURL.url(text)
    }

    private static func credits(_ value: AlohaJSONValue?) -> [(id: String?, name: String)] {
        switch value {
        case .string(let text):
            return text.isEmpty ? [] : [(nil, text)]
        case .array(let list):
            return list.compactMap { item in
                if case .string(let name) = item { return (nil, name) }
                guard let name = item["name"]?.string else { return nil }
                let id = item["id"]?.string
                return (id?.isEmpty == false ? id : nil, name)
            }
        case .object:
            return value?["name"]?.string.map { [(value?["id"]?.string, $0)] } ?? []
        default:
            return []
        }
    }

    // MARK: Aloha → plugin (PluginModels.swift:137-194)

    /// A song as the plugin sees it: its own id and data.
    static func json(_ song: AlohaPluginSong) -> AlohaJSONValue {
        var object: [String: AlohaJSONValue] = [
            "id": .string(song.id), "title": .string(song.title), "album": .string(song.album),
            "durationMs": .number((song.duration * 1000).rounded()), "fee": .number(Double(song.fee)),
        ]
        object["artists"] = .array(song.artists.components(separatedBy: " / ").filter { !$0.isEmpty }.map { ["name": .string($0)] })
        if let cover = song.coverURL { object["coverUrl"] = .string(cover.absoluteString) }
        object["data"] = .object(song.data)
        return .object(object)
    }

    static func json(_ playlist: AlohaPluginPlaylist) -> AlohaJSONValue {
        var object: [String: AlohaJSONValue] = ["title": .string(playlist.title), "trackCount": .number(Double(playlist.trackCount))]
        if let cover = playlist.coverURL { object["coverUrl"] = .string(cover.absoluteString) }
        if let owner = playlist.ownerID { object["ownerId"] = .string(owner) }
        if let owned = playlist.isOwned { object["isOwned"] = .bool(owned) }
        if let subscribed = playlist.isSubscribed { object["isSubscribed"] = .bool(subscribed) }
        object["id"] = playlist.data[AlohaPluginData.handleKey] ?? .string(playlist.id)
        if playlist.data[likedKey]?.bool == true { object["isLiked"] = true }
        object["type"] = playlist.data[kindKey] ?? "playlist"
        object["data"] = .object(playlist.data)
        return .object(object)
    }

    static func json(_ album: AlohaPluginAlbum) -> AlohaJSONValue {
        var object: [String: AlohaJSONValue] = ["id": .string(album.id), "title": .string(album.title), "artist": .string(album.artistName)]
        if let cover = album.coverURL { object["coverUrl"] = .string(cover.absoluteString) }
        return .object(object)
    }

    static func json(_ artist: AlohaPluginArtist) -> AlohaJSONValue {
        var object: [String: AlohaJSONValue] = ["id": .string(artist.id), "name": .string(artist.name)]
        if let cover = artist.coverURL { object["coverUrl"] = .string(cover.absoluteString) }
        return .object(object)
    }

    // MARK: Lyrics (PluginModels.swift:196-252)

    /// `lyrics@1.getLyrics` → `AlohaPluginLyrics`. Encrypted
    /// QRC / KRC are opened by `AlohaContentDecryption`; QRC,
    /// KRC and lrcx word timing become YRC, as in Coda
    /// (`PluginModels.swift:196-252`) — Jack 2026-12-20: the
    /// decrypted text used to land in `lrc`, where the LRC
    /// parser found no `[mm:ss]` stamps and every word timing
    /// was lost, so no player skin could sweep word by word.
    /// TTML (Apple) converts through `LyricParser.parseTTML`
    /// into the same YRC shape.
    static func lyrics(_ value: AlohaJSONValue) throws -> AlohaPluginLyrics {
        if value["instrumental"]?.bool == true { return AlohaPluginLyrics(instrumental: true) }
        var lrc = value["lrc"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        var yrc = value["yrc"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        var translation = value["translation"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        let romanization = value["romanization"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        var ttml = false
        if let main = value["main"], let text = main["text"]?.string, !text.isEmpty {
            let format = (main["format"]?.string ?? "lrc").lowercased()
            let encrypted = main["encrypted"]?.bool == true
            switch format {
            case "qrc":
                let plain = encrypted ? try AlohaContentDecryption.lyrics(.qrc, text) : text
                let normalized = AlohaQRCLyricNormalizer.normalize(plain)
                if !normalized.isEmpty,
                   let parsed = LyricParser.parseYRC(normalized),
                   parsed.contains(where: { !$0.words.isEmpty }) {
                    yrc = normalized
                    lrc = lrc ?? lrcLines(from: parsed)
                } else if lrc == nil {
                    // No word layout to normalize: keep the text
                    // only when it also reads as LRC.
                    let parsed = LyricParser.parseLRCWithSync(plain)
                    if !parsed.lines.isEmpty { lrc = plain }
                }
            case "krc":
                let plain = encrypted ? try AlohaContentDecryption.lyrics(.krc, text) : text
                let parsed = AlohaKRCLyrics.parse(plain)
                if !parsed.lrc.isEmpty {
                    lrc = parsed.lrc
                    yrc = parsed.yrc ?? yrc
                    translation = translation ?? parsed.translation
                }
            case "lrcx":
                let parsed = AlohaLRCXLyrics.parse(text)
                if !parsed.lrc.isEmpty {
                    lrc = parsed.lrc
                    yrc = parsed.yrc ?? yrc
                    translation = translation ?? parsed.translation
                }
            case "ttml":
                ttml = true
                let parsed = LyricParser.parseTTML(text)
                if parsed.contains(where: { !$0.words.isEmpty }) {
                    yrc = yrcText(from: parsed)
                    lrc = lrc ?? lrcLines(from: parsed)
                    translation = translation ?? translationLines(from: parsed)
                } else if !parsed.isEmpty {
                    lrc = lrc ?? lrcLines(from: parsed)
                    translation = translation ?? translationLines(from: parsed)
                }
            case "yrc":
                yrc = text
                if lrc == nil, let parsed = LyricParser.parseYRC(text) {
                    lrc = lrcLines(from: parsed)
                }
            default:
                lrc = text
            }
        }
        return AlohaPluginLyrics(lrc: lrc, translation: translation,
                                 romanization: romanization, yrc: yrc,
                                 instrumental: (lrc?.isEmpty ?? true) && (yrc?.isEmpty ?? true),
                                 ttml: ttml)
    }

    /// Parsed lines as plain LRC (Coda `lrcLines(fromYRC:)`,
    /// `PluginModels.swift:254-259`).
    private static func lrcLines(from lines: [LyricLine]) -> String {
        lines.map { line in
            let milliseconds = Int((line.time * 1000).rounded())
            return String(format: "[%02d:%02d.%03d]%@",
                          milliseconds / 60000, milliseconds / 1000 % 60,
                          milliseconds % 1000, line.text)
        }.joined(separator: "\n")
    }

    /// Parsed lines' translations as an LRC track, nil when no
    /// line carries one.
    private static func translationLines(from lines: [LyricLine]) -> String? {
        let rows = lines.compactMap { line -> String? in
            guard let translation = line.translation, !translation.isEmpty else { return nil }
            let milliseconds = Int((line.time * 1000).rounded())
            return String(format: "[%02d:%02d.%03d]%@",
                          milliseconds / 60000, milliseconds / 1000 % 60,
                          milliseconds % 1000, translation)
        }
        return rows.isEmpty ? nil : rows.joined(separator: "\n")
    }

    /// Word-timed parsed lines as YRC text, so TTML word
    /// timings ride the same `yrc` field every consumer
    /// already parses with `LyricParser.parseYRC`.
    private static func yrcText(from lines: [LyricLine]) -> String {
        lines.compactMap { line -> String? in
            guard !line.words.isEmpty else { return nil }
            // `parseYRC` is strict (every word inside the line
            // span), so the span covers the words themselves.
            let lineStart = min(line.time, line.words.first?.time ?? line.time)
            let start = Int((lineStart * 1000).rounded())
            let end = max(line.endTime ?? 0, line.words.last?.endTime ?? 0,
                          line.words.last.map { $0.time + 0.5 } ?? line.time)
            let duration = max(1, Int(((end - lineStart) * 1000).rounded()))
            let words = line.words.enumerated().map { index, word -> String in
                let begin = Int((word.time * 1000).rounded())
                let wordEnd = word.endTime
                    ?? (index + 1 < line.words.count ? line.words[index + 1].time : end)
                let length = max(1, Int(((wordEnd - word.time) * 1000).rounded()))
                return "(\(begin),\(length),0)\(word.text)"
            }.joined()
            return "[\(start),\(duration)]\(words)"
        }.joined(separator: "\n")
    }
}
