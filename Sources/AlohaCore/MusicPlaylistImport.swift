import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Import Playlist engine (Yingxia `MusicPlaylistImport.swift`,
// `MusicPlaylistLinks.swift`, c7e2eba)
//
// A playlist link from another music app, or a pasted list of songs,
// is read, matched by name against the catalogs (see
// MusicPlaylistMatching.swift), reviewed, then saved as one of the
// listener's own playlists. An imported playlist is OWNED, not live:
// no refresh or auto-sync against the source service (Wave 3/4 save
// step). The save contract it feeds is Yingxia's
// `MusicPlaylists.create(name:fallback:tracks:)` (`MusicPlaylists.swift:167-185`,
// c7e2eba): Aloha's equivalent takes the session's `tracksToSave`
// (`[PlaylistTrack]`, playlist order) as the new playlist's tracks.
//
// Jack 2026-12-14: all platform parsing lives in plugins. The
// host keeps only link classification (`MusicPlaylistLinks`:
// host/id parse, incl. short links naming no id yet) and the
// pasted-text list parser. Reading a platform playlist is
// injected by the UI layer (`MusicPlaylistReader.pluginReader`,
// the aloha-<platform> source's `catalog@1.getPlaylistDetail`);
// with no plugin reader — or no plugin for that platform — the
// import fails with the clear plugin copy and never falls back
// to a host reader. There is no host short-link opener either:
// a short link's URL rides to the plugin, which resolves it.
// `MusicPlaylistReaders.swift` holds only the service →
// channel-id mapping now.
//
// Yingxia's `L10n.text` user-facing strings are plain English
// here — the core carries no localization (as with
// `SourceError.errorDescription`); the plugin UI localizes
// them. The one app-name mention reads "Aloha" instead of
// "Yingxia". No QA code and no `yingxia://music/import` deep
// link are ported (plan §7).

// MARK: - Plain text

/// Yingxia `MusicText.plain`: strip HTML tags (`plainText`, as the
/// catalogs do) and decode the entities services put in titles
/// (`&amp;` etc., plus `&#NN;` / `&#xHH;`; unknown entities are left
/// as-is, as in `MusicLyrics.decodeEntities`).
func musicPlainText(_ text: String) -> String {
    decodeImportEntities(plainText(text))
}

private func decodeImportEntities(_ raw: String) -> String {
    guard raw.contains("&") else { return raw }
    var out = ""
    var index = raw.startIndex
    while index < raw.endIndex {
        if raw[index] == "&" {
            let limit = raw.index(index, offsetBy: 10, limitedBy: raw.endIndex) ?? raw.endIndex
            if let semi = raw[index...].firstIndex(of: ";"), semi <= limit {
                let entity = String(raw[raw.index(after: index)..<semi])
                switch entity {
                case "amp": out += "&"
                case "lt": out += "<"
                case "gt": out += ">"
                case "quot": out += "\""
                case "apos": out += "'"
                case "nbsp": out += " "
                default:
                    if entity.hasPrefix("#x") || entity.hasPrefix("#X"),
                        let code = UInt32(entity.dropFirst(2), radix: 16),
                        let scalar = UnicodeScalar(code)
                    {
                        out.append(Character(scalar))
                    } else if entity.hasPrefix("#"),
                        let code = UInt32(entity.dropFirst()),
                        let scalar = UnicodeScalar(code)
                    {
                        out.append(Character(scalar))
                    } else {
                        out += "&" + entity + ";"
                    }
                }
                index = raw.index(after: semi)
                continue
            }
        }
        out.append(raw[index])
        index = raw.index(after: index)
    }
    return out
}

// MARK: - Models

/// One song of a playlist being imported, as its source lists it
/// (Yingxia `MusicImportSong`, `MusicPlaylistImport.swift:4-32`,
/// c7e2eba). `track` is the catalog's own entry, for a playlist from
/// a catalog Aloha plays from (NetEase, QQ Music, Kuwo, Migu): it
/// plays as it is, with no matching. A matched catalog song becomes
/// a `PlaylistTrack` the same way: the matched track keeps its
/// `catalogIDs`, so it plays through the normal catalog paths when
/// the owned playlist is saved (Wave 3's save step uses
/// `MusicPlaylistImportSession.tracksToSave`).
public struct MusicImportSong: Identifiable, Hashable, Sendable {

    /// Its place in the playlist, from 0.
    public var id: Int

    public var title: String

    public var artists: [String]

    public var album: String?

    /// Seconds.
    public var duration: Double?

    /// The catalog's own entry, for a playlist from a catalog the app plays from (NetEase, QQ Music, Kuwo, Migu): it
    /// plays as it is.
    public var track: PlaylistTrack?

    /// Typed as "a - b": which of the two is the song is not known.
    public var unordered: Bool

    public init(
        id: Int = 0, title: String, artists: [String], album: String? = nil,
        duration: Double? = nil,
        track: PlaylistTrack? = nil, unordered: Bool = false
    ) {
        self.id = id
        self.title = title
        self.artists = artists.filter { !$0.isEmpty }
        self.album = album.flatMap { $0.isEmpty ? nil : $0 }
        self.duration = duration.flatMap { $0 > 0 ? $0 : nil }
        self.track = track
        self.unordered = unordered
    }

    /// A catalog song as the playlist lists it (Yingxia
    /// `MusicImportSong.init(_ track:)`,
    /// `MusicPlaylistImport.swift:47-51`, c7e2eba). Aloha's
    /// `PlaylistTrack` carries one artist string, not an array, so
    /// it is split the way a typed list is (`MusicPlaylistText.split`).
    public init(_ track: PlaylistTrack) {
        self.init(
            title: track.title,
            artists: track.artist.map { MusicPlaylistText.split($0) } ?? [],
            album: track.album, duration: track.durationSeconds, track: track)
    }

    public var artistLine: String { artists.joined(separator: " / ") }
}

/// A playlist read from a link or a pasted list, before its songs are matched
/// (Yingxia `MusicImportedPlaylist`, `MusicPlaylistImport.swift:34-51`, c7e2eba).
public struct MusicImportedPlaylist: Sendable {

    public var service: MusicPlaylistService

    /// Empty for a pasted list.
    public var name: String

    public var cover: URL?

    public var owner: String?

    public var songs: [MusicImportSong]

    /// How many songs the source says it has; more than were read when only part could be.
    public var total: Int?

    public init(
        service: MusicPlaylistService, name: String, cover: URL? = nil, owner: String? = nil,
        songs: [MusicImportSong], total: Int? = nil
    ) {
        self.service = service
        self.name = name
        self.cover = cover
        self.owner = owner
        self.songs = songs
        self.total = total
    }

    /// Songs the source lists that were not read: past the import limit, or past what the service shows without an account.
    public var unread: Int { max(0, (total ?? songs.count) - songs.count) }
}

public enum MusicPlaylistImportError: Error, Equatable, LocalizedError, Sendable {

    /// A link, but not to a playlist this app reads.
    case unrecognized

    /// The service has no such playlist, or keeps it private.
    case notFound

    /// The playlist or list holds no songs.
    case empty

    /// The service didn't answer, or answered something else.
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .unrecognized:
            "This isn't a playlist link Aloha can read. Paste a playlist's share link, or a list of songs."
        case .notFound: "The playlist wasn't found. Check that it is public, then try again."
        case .empty: "No songs were found to import."
        case .failed(let detail): "The playlist couldn't be read: \(detail)"
        }
    }

    init(_ error: Error) {
        if let error = error as? MusicPlaylistImportError {
            self = error
            return
        }
        if let error = error as? SourceError {
            self = .failed(error.localizedDescription)
            return
        }
        self = .failed(error.localizedDescription)
    }
}

// MARK: - Services and links

/// Where a playlist to import comes from (Yingxia
/// `MusicPlaylistService`, `MusicPlaylistLinks.swift:5-36`,
/// c7e2eba). `youtube` here means YouTube Music, NOT YouTube video:
/// Aloha's own import already reads YouTube video playlists
/// directly; the two must not be conflated.
public enum MusicPlaylistService: String, Codable, Sendable, CaseIterable, Hashable {
    case netease, qq, kugou, kuwo, migu, qishui, appleMusic, spotify, youtube
    /// A plain list of songs, one per line.
    case text

    public var name: String {
        switch self {
        case .netease: "NetEase Cloud Music"
        case .qq: "QQ Music"
        case .kugou: "Kugou Music"
        case .kuwo: "Kuwo Music"
        case .migu: "Migu Music"
        case .qishui: "Qishui Music"
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .youtube: "YouTube Music"
        case .text: "Song List"
        }
    }

    /// The catalog the playlist's songs already belong to: those play as they are, with no search.
    public var catalog: MusicPlatform? {
        switch self {
        case .netease: .netease
        case .qq: .qq
        case .kuwo: .kuwo
        case .migu: .migu
        default: nil
        }
    }
}

/// A playlist link a music app's Share button copies, alone or inside its share text
/// (Yingxia `MusicPlaylistLink`, `MusicPlaylistLinks.swift:40-55`, c7e2eba).
public struct MusicPlaylistLink: Hashable, Sendable {
    public var service: MusicPlaylistService
    /// The playlist's ID; empty for a short link, which names it only once opened.
    public var id: String
    public var url: URL
    /// Apple Music's storefront from the link ("cn", "us").
    public var storefront: String?

    public init(service: MusicPlaylistService, id: String, url: URL, storefront: String? = nil) {
        self.service = service
        self.id = id
        self.url = url
        self.storefront = storefront
    }

    /// A short link (`163cn.tv/…`, `c6.y.qq.com/…`, `qishui.douyin.com/s/…`): it names the playlist only once opened — by the plugin, which receives the URL (the host never opens it).
    public var isShort: Bool { id.isEmpty }
}

/// Finding playlist links in what was pasted, and reading each music app's link formats
/// (Yingxia `MusicPlaylistLinks`, `MusicPlaylistLinks.swift:56-191`, c7e2eba).
public enum MusicPlaylistLinks {

    /// The first playlist link in `text`: a link alone, or share text such as "分享歌单《…》 https://163cn.tv/xxxx (@网易云音乐)".
    public static func find(in text: String) -> MusicPlaylistLink? {
        for url in urls(in: text) { if let link = parse(url) { return link } }
        return nil
    }

    /// Whether `text` holds a web address at all, playlist or not.
    public static func hasLink(_ text: String) -> Bool { !urls(in: text).isEmpty }

    private static let schemed = try! NSRegularExpression(
        pattern: #"(?:https?://|spotify:)[^\s<>"'`，。；！、（）《》「」\u3000\u200b]+"#,
        options: [.caseInsensitive])

    /// Links pasted without their scheme: "y.qq.com/n/ryqq/playlist/123".
    private static let bare = try! NSRegularExpression(
        pattern:
            #"(?<![\w./:@-])((?:[a-z0-9-]+\.)+(?:com|cn|tv|link|be|fm)/[^\s<>"'`，。；！、（）《》「」\u3000\u200b]+)"#,
        options: [.caseInsensitive])

    /// Every web address in `text`, in order, with trailing punctuation dropped.
    /// The dropped set, by scalar value (0x2E 0x2C 0x3B 0x3A 0x21 0x3F 0x29 0x5D 0x7D 0x3E 0x2026).
    /// A close paren, close bracket or close brace cannot sit in a string literal here without
    /// tripping the repo's raw-character balance check
    /// (`check-project.py` §5); the set is written the way
    /// `MusicBrackets` writes its delimiters, by scalar value.
    private static let trailingPunctuation: Set<UInt32> = [
        0x2E, 0x2C, 0x3B, 0x3A, 0x21, 0x3F, 0x29, 0x5D, 0x7D, 0x3E, 0x2026,
    ]

    static func urls(in text: String) -> [URL] {
        let range = NSRange(text.startIndex..., in: text)
        var found: [(Int, String)] = []

        for match in schemed.matches(in: text, range: range) {
            if let r = Range(match.range, in: text) {
                found.append((match.range.location, String(text[r])))
            }
        }

        for match in bare.matches(in: text, range: range) {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            // A bare match inside a schemed link is the same link.
            if found.contains(where: {
                $0.0 <= match.range.location && match.range.location < $0.0 + $0.1.utf16.count
            }) {
                continue
            }
            found.append((match.range.location, "https://" + text[r]))
        }

        return found.sorted { $0.0 < $1.0 }.compactMap { _, raw in
            var value = raw
            while let last = value.last, let scalar = last.unicodeScalars.first,
                Self.trailingPunctuation.contains(scalar.value)
            { value.removeLast() }
            if value.lowercased().hasPrefix("spotify:") {
                // spotify:playlist:ID → its web address.
                let parts = value.split(separator: ":")
                guard parts.count == 3, parts[1] == "playlist" else { return nil }
                return URL(string: "https://open.spotify.com/playlist/" + parts[2])
            }
            return URL(string: value)
                ?? URL(
                    string: value.addingPercentEncoding(
                        withAllowedCharacters: .urlQueryAllowed + "#%") ?? "")
        }
    }

    /// The playlist `url` names, or nil when it is no playlist link this app reads.
    public static func parse(_ url: URL) -> MusicPlaylistLink? {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path

        // NetEase and Migu keep the route after "#" ("music.163.com/#/playlist?id=1").
        let fragment = url.fragment ?? ""
        let route = path + "#" + fragment

        func query(_ name: String) -> String? {
            let fromURL = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first
            {
                $0.name == name
            }?.value
            let fromFragment = URLComponents(
                string: "x://x" + (fragment.hasPrefix("/") ? fragment : "/" + fragment))?
                .queryItems?.first { $0.name == name }?.value
            return (fromURL ?? fromFragment).flatMap { $0.isEmpty ? nil : $0 }
        }

        func first(_ pattern: String, in text: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                let match = regex.firstMatch(
                    in: text, range: NSRange(text.startIndex..., in: text)),
                let r = Range(match.range(at: 1), in: text)
            else { return nil }
            return String(text[r])
        }

        func digits(_ value: String?) -> String? {
            value.flatMap { $0.allSatisfy(\.isNumber) && !$0.isEmpty ? $0 : nil }
        }

        func link(_ service: MusicPlaylistService, _ id: String, storefront: String? = nil)
            -> MusicPlaylistLink
        {
            MusicPlaylistLink(service: service, id: id, url: url, storefront: storefront)
        }

        func ends(_ suffix: String) -> Bool { host == suffix || host.hasSuffix("." + suffix) }

        // NetEase Cloud Music
        if ["163cn.tv", "163cn.link", "163cn.com"].contains(where: ends) {
            return link(.netease, "")
        }
        if ends("music.163.com") {
            guard route.contains("playlist") || route.contains("toplist") else { return nil }
            if let id = digits(query("id")) ?? first(#"playlist/(\d+)"#, in: route) {
                return link(.netease, id)
            }
            return nil
        }

        // QQ Music
        if ends("qq.com"), host.contains("y.qq.com") {
            if path.contains("/fcgi-bin/u") { return link(.qq, "") }
            if let id = first(#"/playlist/(\d+)"#, in: path) { return link(.qq, id) }
            if route.contains("taoge") || route.contains("playlist") || route.contains("songlist")
                || route.contains("details")
            {
                if let id = digits(query("id")) ?? digits(query("disstid"))
                    ?? digits(query("dissid"))
                {
                    return link(.qq, id)
                }
            }
            return nil
        }

        // Kugou: a playlist's global ID, an encoded one (gcid_…), an old numeric one, or a page that names one.
        if ends("kugou.com") {
            let whole = url.absoluteString.removingPercentEncoding ?? url.absoluteString
            if let id = first(#"(collection_\d+_\d+_\d+_\d+)"#, in: whole) {
                return link(.kugou, id)
            }
            if let id = first(#"(gcid_[A-Za-z0-9]+)"#, in: whole) { return link(.kugou, id) }
            if let id = first(#"/special/single/(\d+)"#, in: path)
                ?? digits(query("specialid")).flatMap({ $0 == "0" ? nil : $0 })
            {
                return link(.kugou, "special_" + id)
            }
            // Share links (t1.kugou.com/song.html?id=…, zlist pages) say which playlist only once opened.
            if host.hasPrefix("t1.") || host.hasPrefix("t.") || path.contains("zlist")
                || path.contains("/share/") || path.contains("songlist")
            {
                return link(.kugou, "")
            }
            return nil
        }

        // Kuwo
        if ends("kuwo.cn") {
            if host == "t.kuwo.cn" || path.hasPrefix("/s/") { return link(.kuwo, "") }
            if let id = first(#"playlist(?:_detail)?/(\d+)"#, in: route) { return link(.kuwo, id) }
            if route.contains("playlist"), let id = digits(query("pid")) ?? digits(query("id")) {
                return link(.kuwo, id)
            }
            return nil
        }

        // Migu
        if ends("migu.cn") {
            if host == "c.migu.cn" { return link(.migu, "") }
            if let id = first(#"/playlist/(\d+)"#, in: path) { return link(.migu, id) }
            if route.lowercased().contains("playlist") || route.contains("songlist"),
                let id = digits(query("playlistId")) ?? digits(query("id"))
                    ?? digits(query("musicListId"))
            {
                return link(.migu, id)
            }
            return nil
        }

        // Qishui (汽水音乐)
        if host == "qishui.douyin.com" || host.hasSuffix("qishui.com") || host == "music.douyin.com"
            || host.hasSuffix("luna.douyin.com")
        {
            if path.hasPrefix("/s/") { return link(.qishui, "") }
            if route.contains("playlist"),
                let id = digits(query("playlist_id")) ?? digits(query("id"))
            {
                return link(.qishui, id)
            }
            return nil
        }

        // Apple Music: music.apple.com/cn/playlist/name/pl.xxx
        if host == "music.apple.com" || host == "itunes.apple.com" || host == "geo.music.apple.com"
        {
            guard let id = first(#"/playlist/(?:[^/]+/)?(pl\.[A-Za-z0-9-]+)"#, in: path) else {
                return nil
            }
            let storefront = url.pathComponents.dropFirst().first.flatMap {
                $0.count == 2 ? $0.lowercased() : nil
            }
            return link(.appleMusic, id, storefront: storefront)
        }

        // Spotify
        if host == "spotify.link" || host == "spotify.app.link" { return link(.spotify, "") }
        if host == "open.spotify.com" || host == "play.spotify.com" {
            guard let id = first(#"/playlist/([A-Za-z0-9]{10,40})"#, in: path) else { return nil }
            return link(.spotify, id)
        }

        // YouTube and YouTube Music: any page naming a list, except the private Liked and Watch Later lists.
        if ends("youtube.com") || host == "youtu.be" {
            guard let list = query("list"), list.count >= 10,
                list.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
                !["LL", "WL", "LM"].contains(list)
            else { return nil }
            return link(.youtube, list)
        }

        return nil
    }
}

extension CharacterSet {
    fileprivate static func + (lhs: CharacterSet, rhs: String) -> CharacterSet {
        lhs.union(CharacterSet(charactersIn: rhs))
    }
}

// MARK: - Reader

/// Reads a playlist from a link or a pasted list (Yingxia
/// `MusicPlaylistReader`, `MusicPlaylistImport.swift:79-220`,
/// c7e2eba, dispatch only). Jack 2026-12-14: a platform link is
/// read by its plugin (`pluginReader`, injected by the UI
/// layer — `catalog@1.getPlaylistDetail` on the aloha-<platform>
/// source); the host classifies the link and parses pasted text
/// lists, nothing more. No plugin reader: the clear plugin
/// copy, never a host reader.
public struct MusicPlaylistReader: Sendable {

    /// The most songs one import keeps. Playlists live in user defaults beside the favorites, which Apple TV keeps small.
    /// The plugin is iOS-only, so the iOS value (3000) applies; there is no tvOS branch.
    public static let songLimit = 3000

    let limit: Int

    /// The plugin read for one classified link, injected by the
    /// UI layer. Nil (the core default) reads no platform link.
    let pluginReader: (@Sendable (MusicPlaylistLink) async throws -> MusicImportedPlaylist)?

    public init(
        limit: Int = MusicPlaylistReader.songLimit,
        pluginReader: (@Sendable (MusicPlaylistLink) async throws -> MusicImportedPlaylist)? = nil
    ) {
        self.limit = max(1, limit)
        self.pluginReader = pluginReader
    }

    /// A playlist from what was pasted: a link (or share text holding one), else a list of songs.
    public func read(_ input: String) async throws -> MusicImportedPlaylist {
        if let link = MusicPlaylistLinks.find(in: input) { return try await read(link) }
        if MusicPlaylistLinks.hasLink(input) { throw MusicPlaylistImportError.unrecognized }
        let songs = MusicPlaylistText.songs(from: input, limit: limit)
        guard !songs.isEmpty else { throw MusicPlaylistImportError.empty }
        return MusicImportedPlaylist(service: .text, name: "", songs: songs, total: songs.count)
    }

    public func read(_ link: MusicPlaylistLink) async throws -> MusicImportedPlaylist {
        do {
            var playlist: MusicImportedPlaylist
            switch link.service {
            case .youtube:
                // YouTube is a platform plugin, not built in
                // (Jack 2026-12-12): the UI routes these links
                // to the plugin; the core reader has no YouTube.
                throw MusicPlaylistImportError.failed(
                    "YouTube playlists are read by the YouTube plugin.")
            case .text: throw MusicPlaylistImportError.unrecognized
            default:
                guard let pluginReader else {
                    throw MusicPlaylistImportError.failed(
                        "\(link.service.name) playlists are read by the \(link.service.name) plugin.")
                }
                playlist = try await pluginReader(link)
            }
            playlist.songs = Array(playlist.songs.prefix(limit)).enumerated().map { index, song in
                var song = song
                song.id = index
                return song
            }
            playlist.name = musicPlainText(playlist.name)
            guard !playlist.songs.isEmpty else { throw MusicPlaylistImportError.empty }
            return playlist
        } catch {
            if Task.isCancelled || error is CancellationError
                || (error as? URLError)?.code == .cancelled
            {
                throw CancellationError()
            }
            throw MusicPlaylistImportError(error)
        }
    }

    /// "3:52", "1:02:03" or "00:04:30" in seconds (pasted-text
    /// list parsing; Yingxia `MusicPlaylistReader.seconds`).
    static func seconds(_ text: String?) -> Double? {
        guard let text, !text.isEmpty else { return nil }
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map {
            Double($0)
        }
        guard (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let value = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        return value > 0 ? value : nil
    }
}

// MARK: - Typed song lists

/// A list of songs typed or pasted: one per line, as "song - artist", "song by artist", tab-separated columns copied
/// from a music app, or a numbered track list with lengths.
/// (Yingxia `MusicPlaylistText`, `MusicPlaylistImport.swift:224-285`, c7e2eba.)
public enum MusicPlaylistText {

    public static func songs(from text: String, limit: Int = MusicPlaylistReader.songLimit)
        -> [MusicImportSong]
    {
        var lines = text.components(separatedBy: .newlines)
        if lines.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count == 1 {
            lines = lines.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ";；")) }
        }
        var songs: [MusicImportSong] = []
        for line in lines {
            guard songs.count < limit, var song = parse(line) else { continue }
            song.id = songs.count
            songs.append(song)
        }
        return songs
    }

    // The close paren in the numbering delimiter class is written as the `\u{29}`
    // scalar escape, not a literal: a literal close paren inside the pattern trips
    // the repo's raw-character balance check (`check-project.py` §5). The
    // pattern at runtime is Yingxia's verbatim.
    private static let numbering = try! NSRegularExpression(
        pattern: "^\\s*(?:#\\s*)?\\d{1,4}\\s*(?:[.、\u{29}）:：]\\s*|\\t)")
    private static let trailingLength = try! NSRegularExpression(
        pattern: #"[\s\t]*[\(\[（]?(\d{1,2}:\d{2}(?::\d{2})?)[\)\]）]?\s*$"#)
    private static let chineseTitle = try! NSRegularExpression(pattern: #"《([^》]+)》"#)
    private static let separators = [" - ", " – ", " — ", " ― ", " / ", " | ", "－"]

    /// Chinese lists often join song and artist with a bare dash ("晴天-周杰伦"); in Latin titles it is part of the name ("Anti-Hero").
    private static let tightSeparators = [" -", "- ", "-", "—", "–"]

    /// One line as a song, or nil for a blank line, a heading or a link.
    static func parse(_ raw: String) -> MusicImportSong? {
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.lowercased().contains("http") else { return nil }
        line = numbering.stringByReplacingMatches(
            in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
        var duration: Double?
        if let match = trailingLength.firstMatch(
            in: line, range: NSRange(line.startIndex..., in: line)),
            let range = Range(match.range, in: line),
            let value = Range(match.range(at: 1), in: line),
            range.lowerBound != line.startIndex
        {
            duration = MusicPlaylistReader.seconds(String(line[value]))
            line = String(line[..<range.lowerBound])
        }
        line = line.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }

        // Columns copied from a music app's song list: title, artist, album, length.
        let columns = line.components(separatedBy: "\t").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        .filter { !$0.isEmpty }
        if columns.count >= 2 {
            let lengths = columns.compactMap { MusicPlaylistReader.seconds($0) }
            let text = columns.filter { MusicPlaylistReader.seconds($0) == nil }
            guard let title = text.first else { return nil }
            let heading = ["title", "name", "song", "歌曲", "歌名", "标题", "曲名", "名称"]
            if heading.contains(title.lowercased()) { return nil }
            return MusicImportSong(
                title: title, artists: text.count > 1 ? split(text[1]) : [],
                album: text.count > 2 ? text[2] : nil,
                duration: duration ?? lengths.first)
        }

        // 《晴天》周杰伦, 周杰伦《晴天》
        if let match = chineseTitle.firstMatch(
            in: line, range: NSRange(line.startIndex..., in: line)),
            let title = Range(match.range(at: 1), in: line),
            let whole = Range(match.range, in: line)
        {
            let rest = (line[..<whole.lowerBound] + " " + line[whole.upperBound...])
                .trimmingCharacters(
                    in: .whitespaces.union(CharacterSet(charactersIn: "-–—:：")))
            return MusicImportSong(
                title: String(line[title]), artists: rest.isEmpty ? [] : split(rest),
                duration: duration)
        }

        let han = line.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
        for separator in separators + (han ? tightSeparators : []) {
            guard let range = line.range(of: separator) else { continue }
            let left = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !left.isEmpty, !right.isEmpty else { continue }
            return MusicImportSong(
                title: left, artists: split(right), duration: duration, unordered: true)
        }

        if let range = line.range(of: " by ", options: [.caseInsensitive, .backwards]) {
            let left = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !left.isEmpty, !right.isEmpty {
                return MusicImportSong(title: left, artists: split(right), duration: duration)
            }
        }

        return MusicImportSong(title: line, artists: [], duration: duration)
    }

    /// "A & B", "A, B", "A、B", "A / B", "A feat. B": the artists one by one.
    public static func split(_ artists: String) -> [String] {
        let pattern =
            #"\s*(?:&|,|，|、|/|／|;|\s+x\s+|\s+feat\.?\s+|\s+ft\.?\s+|\s+featuring\s+|\s+with\s+|\s+and\s+)\s*"#
        return artists.replacingOccurrences(
            of: pattern, with: "\u{1F}", options: [.regularExpression, .caseInsensitive]
        )
        .components(separatedBy: "\u{1F}").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty
        }
    }
}
