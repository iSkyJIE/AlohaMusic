import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Emby/Jellyfin and Plex clients (Yingxia TVCore, ported)
//
// Ported from Yingxia `Sources/TVCore/Emby.swift` (462 lines) and
// `Sources/TVCore/Plex.swift` (312 lines), renamed `AlohaEmby` /
// `AlohaPlex`, in the shape of `AlohaAList` / `AlohaWebDAV`
// (`AlohaDriveClients.swift`): `probe` / `check` / `list` /
// `link`, ephemeral session, 20s requests, `MusicHTTP.userAgent`.
// Adaptations, stated once:
// - `AListServer` / `CloudFile` / `CloudStreams.Source` are
//   `AlohaAListServer` / `AlohaDriveFile` / `AlohaDriveLink`
//   (`AlohaDriveCore.swift`); `TVError` / `CloudFilesError` map
//   onto `AlohaDriveError`; `L10n.text` becomes the plain English
//   string; `Diagnostics` lines are dropped, as in
//   `AlohaDriveClients.swift`.
// - The clients name themselves Aloha where Yingxia named itself
//   (Emby `Client`, Plex `X-Plex-Product`), and keep their device
//   ids under Aloha's own keys, so a server keeps one device for
//   Aloha, not Yingxia's. The version Yingxia read through
//   `ErrorReports.bundleValue` is the bundle's, "1.0" in the
//   Linux core where there is no bundle version.
// - Aloha is a music app, so the music libraries Yingxia left out
//   list here: an Emby `music` library lists its Audio items, a
//   Plex `artist` library lists artists, then albums, then
//   tracks. Each such place is marked below.
// - NOT ported, stated gaps: posters/artwork, watched/title
//   (`AlohaDriveFile` has no such fields), `search`, `page`,
//   watch state/report (`state`/`report`), and the `stream`
//   registration with its range probe and token-in-URL fallback
//   (Emby.swift:310-333, Plex.swift:219-245) — Aloha's player
//   takes the link's headers, as the WebDAV client already
//   relies on, so `link` is Yingxia's `source` as it stands.
//   Emby's `versions` page call (Emby.swift:168-176) is likewise
//   not an API here; a folder listing still expands versions.

/// Who is asking, as both servers want it named: the device
/// Yingxia's two `headers` each picked (Emby.swift:435-441,
/// Plex.swift:289-295) and the app version.
private enum AlohaMediaServerClient {
    static var device: String {
        #if os(tvOS)
        "Apple TV"
        #elseif os(iOS)
        "iPhone"
        #else
        "Mac"
        #endif
    }
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

// MARK: - Emby/Jellyfin (Emby.swift:1-462; gaps in the header)

/// Emby and Jellyfin media servers. Jellyfin began as a fork of
/// Emby and keeps its API, so one client serves both: sign in
/// with the account (`/Users/AuthenticateByName`), browse the
/// user's libraries and their items as folders, and play a file
/// as the server stores it (`/Videos/{id}/stream?static=true`,
/// `/Audio/...` for a song). Sign-ins last as long as the app
/// runs; an expired one signs in again, once. (Emby.swift:3-7)
public actor AlohaEmby {
    public static let shared = AlohaEmby()
    private let session: URLSession
    private var signIns: [String: SignIn] = [:]
    /// A sign-in under way, which the server's other requests wait for instead of each signing in.
    private var signingIn: [String: Task<SignIn, Error>] = [:]
    /// Accounts a server just turned away, by server, and until when requests don't ask it again: one
    /// install asked twenty times in 13 seconds (#1253), what shared servers lock accounts out for.
    private var refused: [String: (account: String, until: Date)] = [:]
    static let refusalPause: TimeInterval = 60
    /// Each server's libraries by id, with the kind of item a library of their type lists (`itemTypes`).
    private var libraries: [String: [String: String]] = [:]

    struct SignIn: Equatable { var token: String; var user: String }

    init(session: URLSession? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
    }

    /// The Emby or Jellyfin server at `url`, or nil when nothing there answers like one. The address
    /// may be the one the web app opens at (`http://nas:8096/web/index.html#!/home`), or have the
    /// path a reverse proxy serves the server under (`https://host/emby`). (Emby.swift:30-51)
    public static func probe(_ url: URL, session: URLSession = .shared) async -> AlohaAListServer? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = url.host(),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        var segments = parts.path.split(separator: "/").map(String.init)
        if let web = segments.firstIndex(where: { $0.lowercased() == "web" }) { segments.removeSubrange(web...) }
        parts.path = segments.map { "/" + $0 }.joined()
        parts.query = nil; parts.fragment = nil; parts.user = nil; parts.password = nil
        guard let base = parts.string, let endpoint = URL(string: base + "/System/Info/Public") else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.setValue(MusicHTTP.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: request),
              let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              info["Id"] is String, info["Version"] is String else { return nil }
        let name = (info["ServerName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        return AlohaAListServer(name: name.isEmpty ? host : name, address: base, kind: .emby)
    }

    /// Checks a server before it is saved: the account signs in, even one turned away a moment ago, and its
    /// libraries list. (Emby.swift:52-56)
    public func check(_ server: AlohaAListServer) async throws {
        signIns[server.id] = try await signIn(server)
        _ = try await list(server, id: server.root)
    }

    /// The root ("/") lists the user's libraries; any other folder is an item whose children list:
    /// a library's films or series, a series' seasons, a season's episodes. A film or series library
    /// lists every film or series in it, as the server's own apps do, however its folders nest them
    /// (#1063); other libraries (home videos, mixed content) list folder by folder. Aloha also lists
    /// a music library's songs whole (`itemTypes`), and takes an empty id as the root, as Plex does.
    /// (Emby.swift:58-65)
    public func list(_ server: AlohaAListServer, id: String) async throws -> [AlohaDriveFile] {
        if id == "/" || id.isEmpty { return try await views(server) }
        return try await items(server, id: id).files
    }

    /// A folder's items and how many it has in all. (Emby.swift:77-95, without `page`'s
    /// start/limit and the poster-only image fields — no posters here, see the header.)
    private func items(_ server: AlohaAListServer, id: String) async throws -> (files: [AlohaDriveFile], total: Int) {
        if libraries[server.id] == nil { _ = try? await views(server) }
        // Emby names an item's container only when asked; Jellyfin ignores the field and always does. A folder's
        // media sources too, so an episode kept in several versions lists each (#3930); not a whole library's, where
        // they would make a page of fifty titles many times larger.
        var query = ["ParentId": id, "Fields": "Path,Container,MediaSources", "SortBy": "SortName"]
        if let types = libraries[server.id]?[id] {
            query["Fields"] = "Path,Container"
            query["Recursive"] = "true"; query["IncludeItemTypes"] = types
        }
        let answer = try await call(server, query: query) { "/Users/\($0)/Items" } as? [String: Any]
        let files = (answer?["Items"] as? [[String: Any]] ?? []).flatMap { Self.files($0, server: server) }
        return (files, (answer?["TotalRecordCount"] as? NSNumber)?.intValue ?? files.count)
    }

    /// The user's libraries, remembering which list their films or series as a whole. (Emby.swift:97-106)
    private func views(_ server: AlohaAListServer) async throws -> [AlohaDriveFile] {
        let answer = try await call(server) { "/Users/\($0)/Views" }
        let items = (answer as? [String: Any])?["Items"] as? [[String: Any]] ?? []
        libraries[server.id] = items.reduce(into: [:]) { kinds, item in
            if let id = item["Id"] as? String, let types = Self.itemTypes[(item["CollectionType"] as? String ?? "").lowercased()] { kinds[id] = types }
        }
        return items.compactMap { Self.file($0, server: server) }
    }

    /// What a library of each type lists, by its `CollectionType`. (Emby.swift:108;
    /// `music` is Aloha's addition — a music library lists its Audio items whole, as a film
    /// library lists its films. Any other library lists folder by folder.)
    static let itemTypes = ["movies": "Movie", "tvshows": "Series", "musicvideos": "MusicVideo", "music": "Audio"]

    /// The versions of a film or episode the server keeps as one item (#3930): a 4K file and a 1080p one, say. Each is a
    /// file of its own, named with what tells it apart ("Heat (1995) · 4K.mkv"), that plays its own media source. An
    /// item with one version is that one file. (Emby.swift:119-137, artwork/title/watched dropped)
    static func files(_ item: [String: Any], server: AlohaAListServer) -> [AlohaDriveFile] {
        guard let file = file(item, server: server) else { return [] }
        let sources = (item["MediaSources"] as? [[String: Any]] ?? []).filter { $0["Id"] is String }
        guard !file.isFolder, sources.count > 1 else { return [file] }
        let name = file.name as NSString
        let base = name.pathExtension.isEmpty ? file.name : name.deletingPathExtension
        let labels = versionLabels(sources)
        return zip(sources, labels).map { source, label in
            let type = Self.type(path: source["Path"] as? String, container: source["Container"] as? String)
                ?? (name.pathExtension.isEmpty ? nil : name.pathExtension)
            return AlohaDriveFile(id: versionID(file.id, source: source["Id"] as? String ?? ""), name: base + " · " + label + (type.map { "." + $0 } ?? ""),
                             isFolder: false, size: Self.stored(source) ? (source["Size"] as? NSNumber)?.int64Value ?? 0 : 0)
        }
    }

    /// What tells each version apart: its picture's size (4K, 1080P), with HDR when it is; else the name the server
    /// gives it. Two that would read the same add the server's name, then their place in the list.
    /// (Emby.swift:139-156; the size name is `PlaybackInfo.sizeName`, PlaybackInfo.swift:170-178)
    static func versionLabels(_ sources: [[String: Any]]) -> [String] {
        let named = sources.map { ($0["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let labels = sources.enumerated().map { index, source -> String in
            let video = (source["MediaStreams"] as? [[String: Any]])?.first { $0["Type"] as? String == "Video" }
            let size = Self.sizeName(width: (video?["Width"] as? NSNumber)?.intValue ?? 0, height: (video?["Height"] as? NSNumber)?.intValue ?? 0)
            let range = (video?["VideoRange"] as? String)?.uppercased()
            let hdr = range.map { $0 != "SDR" && !$0.isEmpty } ?? false
            if let size { return hdr ? size + " HDR" : size }
            return named[index].isEmpty ? String(index + 1) : named[index]
        }
        return labels.enumerated().map { index, label in
            guard labels.filter({ $0 == label }).count > 1 else { return label }
            let name = named[index]
            return !name.isEmpty && name != label ? label + " " + name : label + " (\(index + 1))"
        }
    }

    /// PlaybackInfo.swift:170-178.
    static func sizeName(width: Int, height: Int) -> String? {
        guard width > 0, height > 0 else { return nil }
        let long = max(width, height), short = min(width, height)
        if long >= 3200 || short >= 2000 { return "4K" }
        if long >= 2300 || short >= 1300 { return "2K" }
        if long >= 1700 || short >= 1000 { return "1080P" }
        if long >= 1100 || short >= 700 { return "720P" }
        return "\(short)P"
    }

    /// A version's file id: the item's, then its media source's. (Emby.swift:158-166)
    static func versionID(_ item: String, source: String) -> String { item + versionMark + source }
    static let versionMark = "@"
    /// The item and, for one version of it, the media source a file id names.
    static func split(_ id: String) -> (item: String, source: String?) {
        guard let mark = id.range(of: versionMark) else { return (id, nil) }
        return (String(id[..<mark.lowerBound]), String(id[mark.upperBound...]))
    }

    /// An item as a file: folders by their name, and media by a name ending in the extension of
    /// the file the server keeps, which says how it plays. A video whose file the server doesn't show
    /// (a `.strm` naming an address, or a path kept from this user) still plays: the player reads its
    /// container from its first bytes. Episodes lead with their number so the season lists in order.
    /// A song (`Type`/`MediaType` Audio) is a file the same way, its name ending in its file's
    /// extension; one the server doesn't show falls back to the common one, as a video's does.
    /// (Emby.swift:178-221, artwork/title/watched dropped)
    static func file(_ item: [String: Any], server: AlohaAListServer) -> AlohaDriveFile? {
        guard let id = item["Id"] as? String, var name = (item["Name"] as? String)?.trimmingCharacters(in: .whitespaces),
              !name.isEmpty, item["CollectionType"] as? String != "livetv" else { return nil }
        let isFolder = item["IsFolder"] as? Bool ?? false
        let source = (item["MediaSources"] as? [[String: Any]])?.first
        if !isFolder {
            if item["Type"] as? String == "Episode", let number = item["IndexNumber"] as? Int { name = "\(number). \(name)" }
            if item["Type"] as? String == "Movie", let year = item["ProductionYear"] as? Int, !name.contains(String(year)) { name += " (\(year))" }
            if let type = Self.type(path: source?["Path"] as? String ?? item["Path"] as? String,
                                    container: source?["Container"] as? String ?? item["Container"] as? String)
                ?? (item["MediaType"] as? String == "Video" ? "mp4"
                    : (item["Type"] as? String == "Audio" || item["MediaType"] as? String == "Audio") ? "mp3" : nil) { name += "." + type }
        }
        return AlohaDriveFile(id: id, name: name, isFolder: isFolder, size: Self.stored(source) ? (source?["Size"] as? NSNumber)?.int64Value ?? 0 : 0)
    }

    /// The extension of the file the server keeps, else one for the container it names (Jellyfin
    /// names an MP4's as FFmpeg does, "mov,mp4,m4a,3gp,3g2,mj2"). A `.strm`'s media source has the
    /// address it names as its path, query and all, and "strm" as its container until played.
    /// (Emby.swift:296-307)
    static func type(path: String?, container: String?) -> String? {
        var file = path ?? ""
        if let address = URLComponents(string: file), address.host != nil { file = address.path }
        let type = (file as NSString).pathExtension.lowercased()
        if !type.isEmpty, type.count <= 5, type != "strm" { return type }
        let names = (container ?? "").lowercased().split(separator: ",").map(String.init).filter { $0 != "strm" }
        if names.contains("mp4") { return "mp4" }
        guard let first = names.first else { return nil }
        return ["matroska": "mkv", "mpegts": "ts", "mpeg": "mpg"][first] ?? first
    }

    /// The file as the server stores it, read by ranges with the sign-in's token: a song from
    /// `/Audio/{id}/stream`, anything else from `/Videos/{id}/stream`, both `static=true` with
    /// the media source named. (Emby.swift:334-354 `source`; the length probe for a source the
    /// server relays rather than stores — a `.strm`'s — is not ported, so such a link's length
    /// is 0. `Type` Audio joins Yingxia's `MediaType` Audio test for a song.)
    public func link(_ server: AlohaAListServer, id: String, name: String) async throws -> AlohaDriveLink {
        // One version of the item (#3930): its own media source, else the first.
        let (id, version) = Self.split(id)
        let item = try await call(server) { "/Users/\($0)/Items/\(id)" } as? [String: Any] ?? [:]
        let sources = item["MediaSources"] as? [[String: Any]] ?? []
        let media = version.flatMap { version in sources.first { $0["Id"] as? String == version } } ?? sources.first
        let audio = item["Type"] as? String == "Audio" || item["MediaType"] as? String == "Audio"
            || AlohaDriveFile.kind(of: name) == .audio
        guard var address = URLComponents(string: server.address + (audio ? "/Audio/" : "/Videos/") + id + "/stream") else { throw AlohaDriveError.invalidURL }
        address.queryItems = [URLQueryItem(name: "static", value: "true")]
        if let source = media?["Id"] as? String { address.queryItems?.append(URLQueryItem(name: "MediaSourceId", value: source)) }
        guard let url = address.url, let signIn = signIns[server.id] else { throw AlohaDriveError.invalidURL }
        let headers = Self.headers(server, token: signIn.token)
        let length = Self.stored(media) ? (media?["Size"] as? NSNumber)?.intValue ?? 0 : 0
        return AlohaDriveLink(url: url, headers: headers, length: length, name: name)
    }

    /// Whether a media source is a file the server keeps, rather than an address it relays (a `.strm`'s).
    /// (Emby.swift:362-363)
    static func stored(_ source: [String: Any]?) -> Bool { (source?["Protocol"] as? String ?? "File") == "File" }

    /// GETs an endpoint of the signed-in user (`path` is given the user's id), signing in first, and
    /// again, once, when the server no longer takes the token. (Emby.swift:365-388)
    private func call(_ server: AlohaAListServer, query: [String: String] = [:], retry: Bool = true,
                      _ path: (String) -> String) async throws -> Any {
        let signIn = try await signedIn(server)
        guard var parts = URLComponents(string: server.address + path(signIn.user)) else { throw AlohaDriveError.invalidURL }
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = parts.url else { throw AlohaDriveError.invalidURL }
        var request = URLRequest(url: url)
        Self.headers(server, token: signIn.token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, retry {
            signIns[server.id] = nil
            return try await call(server, query: query, retry: false, path)
        }
        guard (200..<300).contains(status), let answer = try? JSONSerialization.jsonObject(with: data) else {
            throw AlohaDriveError.http(status)
        }
        return answer
    }

    /// The server's sign-in: the one this run has, else one that requests made meanwhile share. An account the
    /// server just turned away isn't tried again until `refusalPause` passes or the account is changed.
    /// (Emby.swift:390-403)
    private func signedIn(_ server: AlohaAListServer) async throws -> SignIn {
        if let saved = signIns[server.id] { return saved }
        if let refusal = refused[server.id], refusal.account == Self.account(server), refusal.until > Date() {
            throw AlohaDriveError.message(String(format: "%@ didn't accept the user name and password.", server.name))
        }
        if let pending = signingIn[server.id] { return try await pending.value }
        let task = Task { try await self.signIn(server) }
        signingIn[server.id] = task
        defer { signingIn[server.id] = nil }
        let signIn = try await task.value
        signIns[server.id] = signIn
        return signIn
    }

    static func account(_ server: AlohaAListServer) -> String { [server.address, server.username, server.password].joined(separator: "\n") }

    /// Emby.swift:407-429.
    private func signIn(_ server: AlohaAListServer) async throws -> SignIn {
        guard !server.username.isEmpty else { throw AlohaDriveError.signInRequired(server.name) }
        guard let url = URL(string: server.address + "/Users/AuthenticateByName") else { throw AlohaDriveError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        Self.headers(server, token: nil).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["Username": server.username, "Pw": server.password])
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status), let token = answer?["AccessToken"] as? String, !token.isEmpty,
              let user = (answer?["User"] as? [String: Any])?["Id"] as? String else {
            if status == 401 || status == 403 || (200..<300).contains(status) {
                refused[server.id] = (Self.account(server), Date().addingTimeInterval(Self.refusalPause))
                throw AlohaDriveError.message(String(format: "%@ didn't accept the user name and password.", server.name))
            }
            throw AlohaDriveError.http(status)
        }
        refused[server.id] = nil
        return SignIn(token: token, user: user)
    }

    /// Who is asking, as both servers want it: Emby reads `X-Emby-Authorization`, Jellyfin
    /// `Authorization`. The device id is the app's on this device (`deviceID`), so a server keeps one device
    /// for it however often it signs in. The client is Aloha. (Emby.swift:431-451)
    static func headers(_ server: AlohaAListServer, token: String?) -> [String: String] {
        var fields = [#"Client="Aloha""#, #"Device="\#(AlohaMediaServerClient.device)""#, #"DeviceId="\#(deviceID)""#,
                      #"Version="\#(AlohaMediaServerClient.version)""#]
        if let token { fields.append(#"Token="\#(token)""#) }
        let authorization = "MediaBrowser " + fields.joined(separator: ", ")
        var headers = ["X-Emby-Authorization": authorization, "Authorization": authorization, "User-Agent": MusicHTTP.userAgent]
        if let token { headers["X-Emby-Token"] = token }
        return headers
    }

    /// One device id for the app on this device, kept across launches. It was each server's entry in Cloud Files,
    /// so removing a server and adding it back, and each try on the add form, was a new device to the server;
    /// one that allows an account a few devices or sessions then turned the account away (#1253).
    /// Aloha's own key and prefix. (Emby.swift:453-462)
    static let deviceID: String = {
        let key = "alohaEmbyDeviceID"
        if let saved = UserDefaults.standard.string(forKey: key), !saved.isEmpty { return saved }
        let id = "aloha-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()
}

// MARK: - Plex (Plex.swift:1-312; gaps in the header)

/// Plex media servers. Plex keeps its accounts at plex.tv, so the server itself has
/// no sign-in that exchanges a user name and password for a token, the way Emby and Jellyfin do: a
/// server is added with the access token (`X-Plex-Token`) its owner already has, kept in the
/// server's password field, beside the other servers' passwords. Its libraries
/// browse as folders — a series' seasons, a season's episodes, an artist's albums, an album's
/// tracks — and a file plays as the server stores it, from its media part's own address.
/// Photo libraries aren't listed, and nothing is transcoded: the
/// original file plays, or doesn't. (Plex.swift:3-10; music libraries list in Aloha)
public actor AlohaPlex {
    public static let shared = AlohaPlex()
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
    }

    /// The Plex server at `url`, or nil when nothing there answers like one. The address may be the
    /// one the web app opens at (`http://nas:32400/web/index.html#!/home`), or have the path a
    /// reverse proxy serves the server under. `/identity` is the one answer every Plex server gives
    /// without a token, and it names the server, not the account. (Plex.swift:22-44)
    public static func probe(_ url: URL, session: URLSession = .shared) async -> AlohaAListServer? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = url.host(),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        var segments = parts.path.split(separator: "/").map(String.init)
        if let web = segments.firstIndex(where: { $0.lowercased() == "web" }) { segments.removeSubrange(web...) }
        parts.path = segments.map { "/" + $0 }.joined()
        parts.query = nil; parts.fragment = nil; parts.user = nil; parts.password = nil
        guard let base = parts.string, let endpoint = URL(string: base + "/identity") else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(MusicHTTP.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: request),
              let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let container = answer["MediaContainer"] as? [String: Any],
              container["machineIdentifier"] is String else { return nil }
        return AlohaAListServer(name: host, address: base, kind: .plex)
    }

    /// Checks a server before it is saved: the token it was given lists its libraries. (Plex.swift:45-49)
    public func check(_ server: AlohaAListServer) async throws {
        guard !server.password.isEmpty else { throw AlohaDriveError.signInRequired(server.name) }
        _ = try await list(server, id: server.root)
    }

    /// The root ("/") lists the server's film, series and music libraries. A library lists its films,
    /// series or artists whole; any other folder is an item whose children list: a series' seasons, a
    /// season's episodes, an artist's albums, an album's tracks. (Plex.swift:51-58)
    public func list(_ server: AlohaAListServer, id: String) async throws -> [AlohaDriveFile] {
        if id == "/" || id.isEmpty { return try await sections(server) }
        if let key = Self.sectionKey(id) { return try await all(server, section: key).files }
        return try await children(server, id: id)
    }

    /// The server's libraries, as folders. Film and series libraries are folders as in Yingxia;
    /// a music library (section type `artist`) is one too in Aloha — it holds the songs.
    /// A photo library holds nothing here. (Plex.swift:70-80)
    private func sections(_ server: AlohaAListServer) async throws -> [AlohaDriveFile] {
        let container = try await call(server, "/library/sections")
        return (container["Directory"] as? [[String: Any]] ?? []).compactMap { section in
            let key = (section["key"] as? String) ?? (section["key"] as? NSNumber).map { String($0.intValue) }
            guard let key, !key.isEmpty, ["movie", "show", "artist"].contains((section["type"] as? String ?? "").lowercased()),
                  let title = (section["title"] as? String)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return nil }
            return AlohaDriveFile(id: "section:" + key, name: title, isFolder: true)
        }
    }

    /// The items a library holds, flat, as Plex's own apps list them: its films, its series, or
    /// its artists. (Plex.swift:82-87, without `page`'s start/limit)
    private func all(_ server: AlohaAListServer, section: String) async throws -> (files: [AlohaDriveFile], total: Int) {
        let container = try await call(server, "/library/sections/\(section)/all")
        let items = container["Metadata"] as? [[String: Any]] ?? []
        return (items.compactMap { Self.file($0, server: server) }, (container["totalSize"] as? NSNumber)?.intValue ?? items.count)
    }

    /// An item's children: a series' seasons, a season's episodes, an artist's albums, an
    /// album's tracks — the one endpoint answers all of them. (Plex.swift:89-94)
    private func children(_ server: AlohaAListServer, id: String) async throws -> [AlohaDriveFile] {
        let container = try await call(server, "/library/metadata/\(id)/children")
        let items = container["Metadata"] as? [[String: Any]] ?? []
        return items.compactMap { Self.file($0, server: server) }
    }

    /// An item as a file: series, seasons, collections, artists and albums by their name, as
    /// folders; films, episodes and tracks by a name ending in the extension of the file the
    /// server keeps, which says how it plays. Episodes and tracks lead with their number so
    /// the season or album lists in order, and films add their year.
    /// (Plex.swift:114-145, extended to artist/album/track; artwork/title/watched dropped)
    static func file(_ item: [String: Any], server: AlohaAListServer) -> AlohaDriveFile? {
        guard let id = item["ratingKey"] as? String, let type = (item["type"] as? String)?.lowercased(),
              var name = (item["title"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        let media = (item["Media"] as? [[String: Any]])?.first
        let part = (media?["Part"] as? [[String: Any]])?.first
        switch type {
        case "show", "season", "collection", "artist", "album":
            return AlohaDriveFile(id: id, name: name, isFolder: true)
        case "movie", "episode", "track":
            if type == "episode" || type == "track", let number = (item["index"] as? NSNumber)?.intValue { name = "\(number). \(name)" }
            if type == "movie", let year = (item["year"] as? NSNumber)?.intValue, !name.contains(String(year)) { name += " (\(year))" }
            // A listing that doesn't show the file still plays: the player reads the container from
            // its first bytes, as for Emby, so the name falls back to the common one.
            let ext = Self.type(path: part?["file"] as? String, container: media?["container"] as? String)
                ?? (type == "track" ? "mp3" : "mp4")
            return AlohaDriveFile(id: id, name: name + "." + ext, isFolder: false,
                             size: (part?["size"] as? NSNumber)?.int64Value ?? 0)
        default: return nil  // Photos and clips aren't files here.
        }
    }

    /// The extension of the file the server keeps, else one for the container it names (Plex names
    /// an MP4's as FFmpeg does, "mov,mp4,m4a,3gp,3g2,mj2"). (Plex.swift:192-202)
    static func type(path: String?, container: String?) -> String? {
        var file = path ?? ""
        if let address = URLComponents(string: file), address.host != nil { file = address.path }
        let type = (file as NSString).pathExtension.lowercased()
        if !type.isEmpty, type.count <= 5 { return type }
        let names = (container ?? "").lowercased().split(separator: ",").map(String.init)
        if names.contains("mp4") { return "mp4" }
        guard let first = names.first else { return nil }
        return ["matroska": "mkv", "mpegts": "ts", "mpeg": "mpg"][first] ?? first
    }

    /// A library folder's id is `section:` and its key; an item is named by its bare rating key, so
    /// the mark is what tells a library from an item. (Plex.swift:212-217)
    static func sectionKey(_ id: String) -> String? {
        guard id.hasPrefix("section:") else { return nil }
        let key = String(id.dropFirst("section:".count))
        return key.isEmpty ? nil : key
    }

    /// The file as the server stores it: its first version's first part, read by ranges with the
    /// token. A part's `key` is the file's own address on the server. (Plex.swift:232-244 `source`)
    public func link(_ server: AlohaAListServer, id: String, name: String) async throws -> AlohaDriveLink {
        let container = try await call(server, "/library/metadata/\(id)")
        let item = (container["Metadata"] as? [[String: Any]])?.first ?? [:]
        let media = (item["Media"] as? [[String: Any]])?.first
        let part = (media?["Part"] as? [[String: Any]])?.first
        guard let key = part?["key"] as? String, let url = URL(string: server.address + key) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", server.name))
        }
        return AlohaDriveLink(url: url, headers: Self.headers(server),
                           length: (part?["size"] as? NSNumber)?.intValue ?? 0, name: name)
    }

    /// GETs an endpoint and answers its media container. Plex answers in XML unless JSON is asked
    /// for, which every request here does. A token the server won't take is reported as such: there
    /// is no sign-in to try again with, the token itself has to be replaced.
    /// (Plex.swift:255-282, without `page`'s container start/size headers)
    private func call(_ server: AlohaAListServer, _ path: String, query: [String: String] = [:]) async throws -> [String: Any] {
        guard !server.password.isEmpty else { throw AlohaDriveError.signInRequired(server.name) }
        guard var parts = URLComponents(string: server.address + path) else { throw AlohaDriveError.invalidURL }
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = parts.url else { throw AlohaDriveError.invalidURL }
        var request = URLRequest(url: url)
        Self.headers(server).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw AlohaDriveError.message(String(format: "%@ didn't accept the access token.", server.name))
        }
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status), let container = answer?["MediaContainer"] as? [String: Any] else {
            throw AlohaDriveError.http(status)
        }
        return container
    }

    /// Who is asking, and with what token: Plex wants the client named, with an identifier that
    /// stays the same, so the server keeps one device for the app however often it asks.
    /// (Plex.swift:284-285)
    static func headers(_ server: AlohaAListServer) -> [String: String] { clientHeaders(token: server.password) }

    /// The headers that name the app to Plex, with a token when there is one: the server's, or for plex.tv the account's.
    /// The product is Aloha. (Plex.swift:287-302)
    static func clientHeaders(token: String?) -> [String: String] {
        var headers = ["X-Plex-Client-Identifier": clientID, "X-Plex-Product": "Aloha",
                       "X-Plex-Version": AlohaMediaServerClient.version, "X-Plex-Device-Name": AlohaMediaServerClient.device,
                       "X-Plex-Device": AlohaMediaServerClient.device, "Accept": "application/json", "User-Agent": MusicHTTP.userAgent]
        if let token { headers["X-Plex-Token"] = token }
        return headers
    }

    /// One client identifier for the app on this device, kept across launches, as Emby's device id
    /// is kept under its own key. Aloha's own key and prefix. (Plex.swift:304-311)
    static let clientID: String = {
        let key = "alohaPlexClientID"
        if let saved = UserDefaults.standard.string(forKey: key), !saved.isEmpty { return saved }
        let id = "aloha-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()
}
