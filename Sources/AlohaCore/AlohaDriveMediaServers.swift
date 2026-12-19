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
// - fnOS (FnOS.swift) and the Plex link code (PlexLink.swift)
//   are at the end of this file, with their own stated gaps.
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

// MARK: - fnOS 飞牛影视 (FnOS.swift:1-255; gaps in the header)

/// 飞牛影视, the media app of a 飞牛 fnOS NAS: sign in with the
/// fnOS account, browse its libraries as folders (a library's
/// films, series and folders; a series' seasons; a season's
/// episodes), and play a file as the NAS stores it. The API is
/// the one fnOS's own web app (`/v`) uses: every request carries
/// `Authx`, a signature of its path and body (`authx`), and, once
/// signed in, the token as `Authorization`; answers are
/// `{code, msg, data}` with code 0 for success. Sign-ins last as
/// long as the app runs. (FnOS.swift:4-14)
///
/// Adaptations, as the file header's: `AlohaAListServer` /
/// `AlohaDriveFile` / `AlohaDriveLink`, `AlohaDriveError`, plain
/// English core copy, `MusicHTTP.userAgent`, MD5 over the core's
/// pure-Swift `MD5.digest` (no CryptoKit on Linux). NOT ported:
/// posters (`AlohaDriveFile` has no artwork field), `search`
/// (FnOS.swift:112-118; no drive search integration here, as
/// Emby/Plex have none either), and the stream registration's
/// per-range re-signing (`freshHeaders`, FnOS.swift:176-177) —
/// `link`'s headers are signed when the link is made, so a very
/// long pause may outlive the signature and need a replay.
public actor AlohaFnOS {
    public static let shared = AlohaFnOS()
    private let session: URLSession
    private var tokens: [String: String] = [:]

    /// The key and secret fnOS's web app signs with, which the
    /// open-source clients sign with too. (FnOS.swift:17-19)
    static let apiKey = "NDzZTVxnRKP8Z0jXg1VAMonaG8akvh"
    static let apiSecret = "16CCEB3D-AB42-077D-36A1-F355324E4237"
    /// What a library lists, as fnOS's web app asks for it:
    /// films, series, folders and other videos. (FnOS.swift:20-21)
    static let itemTypes = ["Movie", "TV", "Directory", "Video"]
    static let pageSize = 100

    init(session: URLSession? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
    }

    /// `nonce=…&timestamp=…&sign=…`, where sign is the MD5 of the
    /// key, the request's path, the nonce, the time in
    /// milliseconds, the MD5 of what is signed (the JSON body, a
    /// GET's query as `name=value`, else nothing) and the secret,
    /// joined by "_". (FnOS.swift:32-40)
    static func authx(path: String, signed: Data?, nonce: String = String(Int.random(in: 100_000..<1_000_000)),
                      timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> String {
        let source = [apiKey, path, nonce, String(timestamp), MD5.hex(signed ?? Data()), apiSecret].joined(separator: "_")
        return "nonce=\(nonce)&timestamp=\(timestamp)&sign=\(MD5.hex(Data(source.utf8)))"
    }

    /// The headers of a request to `path`. `mode=relay` is what
    /// FN Connect's relay wants, and the NAS itself ignores.
    /// (FnOS.swift:44-49)
    static func headers(path: String, signed: Data?, token: String?) -> [String: String] {
        var headers = ["Authx": authx(path: path, signed: signed), "Cookie": "mode=relay",
                       "User-Agent": MusicHTTP.userAgent, "Accept": "application/json"]
        if let token { headers["Authorization"] = token }
        return headers
    }

    /// The fnOS NAS at `url`, or nil when nothing there answers
    /// like 飞牛影视. The address may be the one fnOS opens at
    /// (`http://nas:5666`) or 飞牛影视's own page
    /// (`http://nas:5666/v/…`); the API is always at the host's
    /// root. (FnOS.swift:51-65)
    public static func probe(_ url: URL, session: URLSession = .shared) async -> AlohaAListServer? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = url.host(),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        parts.path = ""; parts.query = nil; parts.fragment = nil; parts.user = nil; parts.password = nil
        let path = "/v/api/v1/sys/config"
        guard let base = parts.string, let endpoint = URL(string: base + path) else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: 8)
        headers(path: path, signed: nil, token: nil).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        guard let (data, _) = try? await session.data(for: request),
              let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              answer["code"] is NSNumber, answer["data"] != nil || answer["msg"] != nil else { return nil }
        return AlohaAListServer(name: host, address: base, kind: .fnos)
    }

    /// Checks a server before it is saved: the account signs in
    /// and its libraries list. (FnOS.swift:67-71)
    public func check(_ server: AlohaAListServer) async throws {
        tokens[server.id] = try await signIn(server)
        _ = try await list(server, id: server.root)
    }

    /// The root ("/") lists the libraries. Any other folder is
    /// named `<type>:<guid>`: a library (`mdb`) lists its films,
    /// series and folders, a folder (`Directory`) what is in it,
    /// a series (`TV`) its seasons, or straight away its episodes
    /// when it has one season, and a season its episodes.
    /// (FnOS.swift:73-95, artwork dropped)
    public func list(_ server: AlohaAListServer, id: String) async throws -> [AlohaDriveFile] {
        if id == "/" || id.isEmpty {
            let libraries = try await call(server, "/v/api/v1/mediadb/list") as? [[String: Any]] ?? []
            return libraries.compactMap { library in
                guard let guid = library["guid"] as? String,
                      let title = (library["title"] as? String)?.trimmingCharacters(in: .whitespaces),
                      !title.isEmpty else { return nil }
                return AlohaDriveFile(id: "mdb:" + guid, name: title, isFolder: true)
            }
        }
        guard let (type, guid) = Self.parse(id) else { return [] }
        switch type {
        case "mdb": return try await items(server, ["ancestor_guid": guid])
        case "Directory": return try await items(server, ["parent_guid": guid])
        case "TV":
            let seasons = try await call(server, "/v/api/v1/season/list/" + guid) as? [[String: Any]] ?? []
            if seasons.count == 1, let only = seasons[0]["guid"] as? String {
                return try await episodes(server, season: only)
            }
            return seasons.compactMap { Self.file($0, server: server) }
        case "Season": return try await episodes(server, season: guid)
        default: return []
        }
    }

    /// A library's or folder's items, page by page, as fnOS's
    /// web app lists them. (FnOS.swift:97-110)
    private func items(_ server: AlohaAListServer, _ scope: [String: Any]) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = [], page = 1
        while page <= 50 {
            var body: [String: Any] = ["exclude_grouped_video": 1, "sort_type": "DESC", "sort_column": "create_time",
                                       "page_size": Self.pageSize, "page": page, "tags": ["type": Self.itemTypes]]
            body.merge(scope) { $1 }
            let answer = try await call(server, "/v/api/v1/item/list", body: body) as? [String: Any] ?? [:]
            let list = answer["list"] as? [[String: Any]] ?? []
            files += list.compactMap { Self.file($0, server: server) }
            let total = (answer["total"] as? NSNumber)?.intValue ?? 0
            if list.count < Self.pageSize || page * Self.pageSize >= total { break }
            page += 1
        }
        return files
    }

    private func episodes(_ server: AlohaAListServer, season: String) async throws -> [AlohaDriveFile] {
        let list = try await call(server, "/v/api/v1/episode/list/" + season) as? [[String: Any]] ?? []
        return list.compactMap { Self.file($0, server: server) }
    }

    /// An item as a file. Series, seasons and folders open as
    /// folders. Films, videos and episodes are files whose name
    /// ends in the extension of the file the NAS keeps, when it
    /// says, else `.mp4`. Episodes lead with their number, and
    /// films add their year. (FnOS.swift:120-143, artwork dropped)
    static func file(_ item: [String: Any], server: AlohaAListServer) -> AlohaDriveFile? {
        guard let guid = item["guid"] as? String, let type = item["type"] as? String else { return nil }
        var name = (item["title"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        switch type {
        case "TV", "Season", "Directory":
            if name.isEmpty, let season = (item["season_number"] as? NSNumber)?.intValue { name = "S\(season)" }
            guard !name.isEmpty else { return nil }
            return AlohaDriveFile(id: type + ":" + guid, name: name, isFolder: true)
        case "Movie", "Video", "Episode":
            let stored = (item["file_name"] as? String ?? "")
            if name.isEmpty { name = (stored as NSString).deletingPathExtension }
            guard !name.isEmpty else { return nil }
            if type == "Episode", let number = (item["episode_number"] as? NSNumber)?.intValue, number > 0 {
                name = "\(number). \(name)"
            }
            if type == "Movie", let date = item["release_date"] as? String, date.count >= 4,
               !name.contains(date.prefix(4)) {
                name += " (\(date.prefix(4)))"
            }
            let ext = (stored as NSString).pathExtension.lowercased()
            return AlohaDriveFile(id: type + ":" + guid,
                                  name: name + "." + (ext.isEmpty || ext.count > 5 ? "mp4" : ext),
                                  isFolder: false)
        default: return nil  // Live channels aren't files.
        }
    }

    /// `<type>:<guid>` split. (FnOS.swift:145-150)
    static func parse(_ id: String) -> (type: String, guid: String)? {
        guard let colon = id.firstIndex(of: ":") else { return nil }
        let guid = String(id[id.index(after: colon)...])
        return guid.isEmpty ? nil : (String(id[..<colon]), guid)
    }

    /// The file as the NAS stores it (`media/range`, which
    /// answers ranges only). The item's first file is the one
    /// played, as fnOS's web app starts it. (FnOS.swift:164-178
    /// `source`; per-range re-signing not ported, see the header)
    public func link(_ server: AlohaAListServer, id: String, name: String) async throws -> AlohaDriveLink {
        guard let guid = Self.parse(id)?.guid ?? (id.contains(":") ? nil : id) else {
            throw AlohaDriveError.invalidURL
        }
        let streams = try await call(server, "/v/api/v1/stream/list/" + guid) as? [String: Any] ?? [:]
        let files = streams["files"] as? [[String: Any]] ?? []
        guard let file = files.first(where: { ($0["can_play"] as? NSNumber)?.intValue != 0 }) ?? files.first,
              let media = file["guid"] as? String else {
            throw AlohaDriveError.message(
                String(format: "%@ didn't return a link for this file. Try again.", server.name))
        }
        let path = "/v/api/v1/media/range/" + media
        guard let url = URL(string: server.address + path), let token = tokens[server.id] else {
            throw AlohaDriveError.invalidURL
        }
        let stored = file["file_name"] as? String ?? ""
        return AlohaDriveLink(url: url, headers: Self.headers(path: path, signed: nil, token: token),
                              length: (file["size"] as? NSNumber)?.intValue ?? 0,
                              name: stored.isEmpty ? name : stored)
    }

    /// Calls the API with the account's token, signing in first,
    /// and again, once, when the NAS no longer takes it. A GET's
    /// `query` is signed as `name=value` pairs in name order; a
    /// POST's JSON body as it is sent. (FnOS.swift:180-211)
    private func call(_ server: AlohaAListServer, _ path: String, query: [String: String] = [:],
                      body: [String: Any]? = nil, retry: Bool = true) async throws -> Any {
        let token: String
        if let saved = tokens[server.id] { token = saved } else {
            token = try await signIn(server)
            tokens[server.id] = token
        }
        guard var parts = URLComponents(string: server.address + path) else { throw AlohaDriveError.invalidURL }
        let pairs = query.sorted { $0.key < $1.key }
        if !pairs.isEmpty { parts.queryItems = pairs.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = parts.url else { throw AlohaDriveError.invalidURL }
        var request = URLRequest(url: url)
        var signed = pairs.isEmpty ? nil : Data(pairs.map { "\($0.key)=\($0.value)" }.joined(separator: "&").utf8)
        if let body {
            let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
            request.httpMethod = "POST"; request.httpBody = data; signed = data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        Self.headers(path: path, signed: signed, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let code = (answer?["code"] as? NSNumber)?.intValue, message = answer?["msg"] as? String ?? ""
        if code == 0 { return answer?["data"] ?? NSNull() }
        // The token expired, or the NAS restarted: sign in again,
        // once. A signature it refused (two requests in the same
        // millisecond with the same nonce), or a search it was too
        // busy for (-2): once more, signed afresh.
        let transient = message == "invalid sign" || code == -2
        if retry, transient || status == 401 || code == 401 || code == 403 {
            if !transient { tokens[server.id] = nil }
            return try await call(server, path, query: query, body: body, retry: false)
        }
        guard let code else { throw AlohaDriveError.http(status) }
        throw AlohaDriveError.message(message.isEmpty
            ? String(format: "The server returned HTTP %lld.", code)
            : String(format: "%@ says: %@", server.name, message))
    }

    /// Signs in as fnOS's web app does, with the fnOS account's
    /// user name and password. (FnOS.swift:213-234)
    private func signIn(_ server: AlohaAListServer) async throws -> String {
        guard !server.username.isEmpty else { throw AlohaDriveError.signInRequired(server.name) }
        let path = "/v/api/v1/login"
        guard let url = URL(string: server.address + path) else { throw AlohaDriveError.invalidURL }
        let body = try JSONSerialization.data(
            withJSONObject: ["app_name": "trimemedia-web", "username": server.username,
                             "password": server.password],
            options: [.sortedKeys, .withoutEscapingSlashes])
        var request = URLRequest(url: url)
        request.httpMethod = "POST"; request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        Self.headers(path: path, signed: body, token: nil).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (answer?["code"] as? NSNumber)?.intValue == 0,
              let token = (answer?["data"] as? [String: Any])?["token"] as? String, !token.isEmpty else {
            if answer == nil { throw AlohaDriveError.http(status) }
            throw AlohaDriveError.message(
                String(format: "%@ didn't accept the user name and password.", server.name))
        }
        return token
    }
}

// MARK: - Plex link code (PlexLink.swift:1-267)

/// Signing in to Plex with a link code, as Plex's own TV apps
/// do: plex.tv hands out a four-character code
/// (`POST /api/v2/pins`), the viewer enters it at plex.tv/link
/// on a phone or computer, and the app asks every two seconds
/// (`GET /api/v2/pins/{id}`) until the code carries the
/// account's token. The account's servers then come from
/// `GET /api/v2/resources`, each with its own access token and
/// the addresses it answers at; the one picked is saved like a
/// server added with a pasted token: its address, and its token
/// in the password field (the Keychain). (PlexLink.swift:3-8;
/// plain English core copy, as this file's other errors)
public struct AlohaPlexLink: Sendable {
    /// A code waiting to be entered at plex.tv/link.
    public struct PIN: Equatable, Sendable {
        public let id: Int
        public let code: String
        public let expiresAt: Date
        public init(id: Int, code: String, expiresAt: Date) {
            self.id = id; self.code = code; self.expiresAt = expiresAt
        }
    }

    /// A server the account can browse: its own or one shared
    /// with it. (PlexLink.swift:18-32)
    public struct Server: Identifiable, Equatable, Sendable {
        /// The server's machine identifier.
        public let id: String
        public let name: String
        public let owned: Bool
        /// The token this account uses on this server: a shared
        /// server's differs from the account's own.
        public let accessToken: String
        public let httpsRequired: Bool
        public let connections: [Connection]
        public init(id: String, name: String, owned: Bool, accessToken: String,
                    httpsRequired: Bool = false, connections: [Connection]) {
            self.id = id; self.name = name; self.owned = owned; self.accessToken = accessToken
            self.httpsRequired = httpsRequired; self.connections = connections
        }
        /// Its addresses, best first (`AlohaPlexLink.ranked`).
        public var ranked: [Connection] { AlohaPlexLink.ranked(connections, httpsRequired: httpsRequired) }
    }

    /// One address a server answers at. (PlexLink.swift:34-48)
    public struct Connection: Equatable, Sendable {
        public let uri: String
        /// On the server's own network, as plex.tv saw it.
        public let local: Bool
        /// Through Plex's relay, which is slow and capped: the
        /// last resort.
        public let relay: Bool
        public let ipv6: Bool
        public init(uri: String, local: Bool, relay: Bool = false, ipv6: Bool = false) {
            self.uri = uri.hasSuffix("/") ? String(uri.dropLast()) : uri
            self.local = local; self.relay = relay; self.ipv6 = ipv6
        }
        public var secure: Bool { uri.lowercased().hasPrefix("https:") }
        public enum Kind: Sendable { case local, remote, relay }
        public var kind: Kind { relay ? .relay : local ? .local : .remote }
    }

    public enum Failure: LocalizedError, Equatable, Sendable {
        /// The code expired, or nobody entered it in time.
        case expired
        /// The account has no servers to browse.
        case noServers
        /// None of the server's addresses answered.
        case unreachable(String)
        public var errorDescription: String? {
            switch self {
            case .expired: "The code expired. Get a new code to try again."
            case .noServers: "This Plex account has no servers to browse."
            case .unreachable(let name):
                String(format: "%@ didn't answer at any of its addresses. Make sure it's on and signed in to Plex.", name)
            }
        }
    }

    public static let linkPage = URL(string: "https://plex.tv/link")!
    /// How often the code is asked about, and for how long at most.
    public static let pollInterval: Duration = .seconds(2)
    public static let pollTimeout: TimeInterval = 600

    /// plex.tv, or in Debug builds a local stand-in:
    /// `-qaPlexTV http://127.0.0.1:8795`. (PlexLink.swift:67-75)
    public static var base: URL {
        #if DEBUG
        if let value = UserDefaults.standard.string(forKey: "qaPlexTV"), let url = URL(string: value) { return url }
        #endif
        return URL(string: "https://plex.tv")!
    }

    let session: URLSession
    let base: URL

    public init(session: URLSession? = nil, base: URL = AlohaPlexLink.base) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 15
            return URLSession(configuration: configuration)
        }()
        self.base = base
    }

    /// A new four-character code (`strong=false`; a strong one
    /// is too long to type). (PlexLink.swift:88-96)
    public func requestPIN(now: Date = Date()) async throws -> PIN {
        let answer = try await call("POST", "/api/v2/pins", query: ["strong": "false"]) as? [String: Any]
        guard let id = (answer?["id"] as? NSNumber)?.intValue,
              let code = answer?["code"] as? String, !code.isEmpty else {
            throw AlohaDriveError.message("plex.tv didn't return a code. Try again.")
        }
        let lifetime = (answer?["expiresIn"] as? NSNumber)?.doubleValue ?? 900
        return PIN(id: id, code: code, expiresAt: now.addingTimeInterval(lifetime))
    }

    /// The account's token once the code has been entered, else
    /// nil. A code plex.tv no longer knows has expired.
    /// (PlexLink.swift:98-106)
    public func token(for pin: PIN) async throws -> String? {
        do {
            let answer = try await call("GET", "/api/v2/pins/\(pin.id)", query: ["code": pin.code]) as? [String: Any]
            return (answer?["authToken"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        } catch AlohaDriveError.http(let status) where status == 404 || status == 410 {
            throw Failure.expired
        }
    }

    /// Asks about the code every `interval` until it carries a
    /// token, it expires, `timeout` passes, or the task is
    /// cancelled. A request that fails now and then (the network
    /// dropping a moment) is asked again; several in a row end
    /// the wait with the last error. (PlexLink.swift:108-130)
    public func waitForToken(_ pin: PIN, interval: Duration = AlohaPlexLink.pollInterval,
                             timeout: TimeInterval = AlohaPlexLink.pollTimeout,
                             now: @Sendable () -> Date = { Date() },
                             sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) })
        async throws -> String {
        var poll = AlohaPlexPINPoll(pin: pin, started: now(), timeout: timeout)
        while true {
            try Task.checkCancellation()
            var answer: AlohaPlexPINPoll.Answer
            do { answer = try await token(for: pin).map(AlohaPlexPINPoll.Answer.token) ?? .pending }
            catch Failure.expired { answer = .gone }
            catch {
                if Task.isCancelled { throw CancellationError() }
                answer = .failed(error.localizedDescription)
            }
            switch poll.next(answer, now: now()) {
            case .linked(let token): return token
            case .expired: throw Failure.expired
            case .failed(let message): throw AlohaDriveError.message(message)
            case .wait: try await sleep(interval)
            }
        }
    }

    /// The servers the account can browse, those it owns first.
    /// Players and other devices aren't listed.
    /// (PlexLink.swift:132-137)
    public func servers(token: String) async throws -> [Server] {
        let answer = try await call("GET", "/api/v2/resources",
                                    query: ["includeHttps": "1", "includeRelay": "1"], token: token)
        let servers = (answer as? [[String: Any]] ?? []).compactMap(Self.server)
        return servers.enumerated()
            .sorted { ($0.element.owned ? 0 : 1, $0.offset) < ($1.element.owned ? 0 : 1, $1.offset) }
            .map(\.element)
    }

    static func server(_ device: [String: Any]) -> Server? {
        let provides = (device["provides"] as? String ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard provides.contains("server"), let id = device["clientIdentifier"] as? String, !id.isEmpty,
              let token = device["accessToken"] as? String, !token.isEmpty else { return nil }
        let name = (device["name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let connections = (device["connections"] as? [[String: Any]] ?? []).compactMap { connection -> Connection? in
            guard let uri = connection["uri"] as? String, let url = URL(string: uri), url.host() != nil else {
                return nil
            }
            return Connection(uri: uri, local: connection["local"] as? Bool ?? false,
                              relay: connection["relay"] as? Bool ?? false,
                              ipv6: connection["IPv6"] as? Bool ?? false)
        }
        guard !connections.isEmpty else { return nil }
        return Server(id: id, name: name.isEmpty ? "Plex" : name, owned: device["owned"] as? Bool ?? false,
                      accessToken: token, httpsRequired: device["httpsRequired"] as? Bool ?? false,
                      connections: connections)
    }

    /// A server's addresses, best first: on its own network
    /// before over the internet before through the relay; within
    /// each, the secure plex.direct address before the plain
    /// one, and IPv4 before IPv6. A server that wants secure
    /// connections doesn't get the plain ones at all.
    /// (PlexLink.swift:156-166)
    public static func ranked(_ connections: [Connection], httpsRequired: Bool) -> [Connection] {
        func rank(_ connection: Connection) -> Int {
            (connection.relay ? 200 : connection.local ? 0 : 100) + (connection.secure ? 0 : 10)
                + (connection.ipv6 ? 1 : 0)
        }
        return connections.enumerated()
            .filter { !httpsRequired || $0.element.secure }
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// The best of the server's addresses that answers now. All
    /// are tried at once, each for a few seconds, as a
    /// plex.direct name some routers won't resolve, or a remote
    /// address behind a closed port, may not answer.
    /// (PlexLink.swift:168-184)
    public func connection(for server: Server, wait: TimeInterval = 5) async throws -> Connection {
        let ranked = server.ranked
        let answering = await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, connection) in ranked.enumerated() {
                group.addTask { (index, await self.answers(connection, wait: wait)) }
            }
            var found: Set<Int> = []
            for await (index, ok) in group where ok { found.insert(index) }
            return found
        }
        guard let best = answering.min() else { throw Failure.unreachable(server.name) }
        return ranked[best]
    }

    /// Whether a Plex server answers at the address: `/identity`
    /// needs no token. (PlexLink.swift:186-194)
    func answers(_ connection: Connection, wait: TimeInterval) async -> Bool {
        guard let url = URL(string: connection.uri + "/identity") else { return false }
        var request = URLRequest(url: url, timeoutInterval: wait)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (answer["MediaContainer"] as? [String: Any])?["machineIdentifier"] != nil
    }

    /// The server as Cloud Files keeps it: at the address
    /// picked, with this account's token for it. `id` keeps the
    /// entry being edited. (PlexLink.swift:196-201)
    public static func saved(_ server: Server, at connection: Connection, id: String? = nil) -> AlohaAListServer {
        AlohaAListServer(id: id ?? UUID().uuidString, name: server.name, address: connection.uri,
                         password: server.accessToken, kind: .plex)
    }

    private func call(_ method: String, _ path: String, query: [String: String],
                      token: String? = nil) async throws -> Any {
        guard var parts = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false) else {
            throw AlohaDriveError.invalidURL
        }
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url else { throw AlohaDriveError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        AlohaPlex.clientHeaders(token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), let answer = try? JSONSerialization.jsonObject(with: data) else {
            throw AlohaDriveError.http(status)
        }
        return answer
    }
}

/// The wait for a link code, step by step: each answer about the
/// code, and what comes of it. (PlexLink.swift:218-267)
public struct AlohaPlexPINPoll: Equatable, Sendable {
    public enum Answer: Equatable, Sendable {
        /// Not entered yet.
        case pending
        case token(String)
        /// plex.tv no longer knows the code.
        case gone
        /// The request failed.
        case failed(String)
    }

    public enum Step: Equatable, Sendable {
        case wait
        case linked(String)
        case expired
        case failed(String)
    }

    /// Failed requests in a row that end the wait.
    static let failureLimit = 5
    let expiresAt: Date
    let deadline: Date
    private(set) var failures = 0

    public init(pin: AlohaPlexLink.PIN, started: Date, timeout: TimeInterval) {
        expiresAt = pin.expiresAt
        deadline = started.addingTimeInterval(timeout)
    }

    public mutating func next(_ answer: Answer, now: Date) -> Step {
        switch answer {
        case .token(let token) where !token.isEmpty: return .linked(token)
        case .gone: return .expired
        case .failed(let message):
            failures += 1
            if failures >= Self.failureLimit { return .failed(message) }
        default: failures = 0
        }
        return now >= expiresAt || now >= deadline ? .expired : .wait
    }
}
