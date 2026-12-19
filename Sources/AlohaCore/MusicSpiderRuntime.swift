import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Spider music source runtime (Yingxia `MusicSpiders.swift`
// + `Catalog.swift` native path)
//
// A source the listener marked music is a real music source:
// its search joins Music search, its categories are charts on
// the Music page, and it plays its own songs and — through the
// companion lookup — songs the other channels can't
// (Yingxia `MusicSpiders.swift:163-336`,
// `MusicResolution.swift:418-422`).
//
// How a marked source runs is Yingxia's classification
// (`Models.swift:206,235-258`): a type 1 (CMS JSON) or type 4
// (HTTP spider) site is a plain HTTP JSON API and runs here,
// in `MusicSpiderNativeClient`, ported from `CatalogClient`
// (`Catalog.swift:370-1032`): home, category/search list,
// detail, and playback (direct address, `json:`/`parse:`
// services, the embedded-media fast path of
// `WebPlayback.swift:46-150`). A type 3 `.js` site runs in
// Aloha's JavaScriptCore spider client (`JSSpiderClient`,
// AlohaUI), following Yingxia's TVBox script environment
// (`ScriptAssets/tvbox/prelude.js` lifecycle and host API:
// `req`/`fetch`, `local`, timers, `init/home/category/
// search/detail/play`). Yingxia itself embeds QuickJS plus
// bundled libraries (cheerio/pako/crypto-js, ~1.4 MB);
// Aloha uses the system engine and bundles none of those,
// so scripts importing them fail plainly — stated gap.
// Python (`.py`, `EmbeddedPythonHost.swift`), JAR spiders
// (`EmbeddedJarHost.swift`) and CatPawOpen bundles
// (nodejs-mobile) still have no runtime here: classified,
// listed and marked exactly as Yingxia does, and asking
// one fails naming the runtime it needs instead of
// pretending. No source is bundled or marked by default:
// no added document or no mark, no spider source at all.

// MARK: Runtime classification

/// How a spider source runs (Yingxia `SourceRuntime`,
/// `Models.swift:185-189`, and `Site.runtime`, `:235-258`).
public enum MusicSpiderRuntime: String, Sendable, Hashable {
    /// Type 1 / type 4: a standard JSON API over HTTP.
    case api
    case javascript
    case python
    case jar
    case unsupported

    /// Whether Aloha can run this runtime today: the native
    /// API path and type 3 JavaScript (system JavaScriptCore).
    /// Python/JAR/CatPawOpen are the stated gap in the header.
    public var isRunnable: Bool { self == .api || self == .javascript }

    public static func of(_ site: MusicSpiderSite) -> MusicSpiderRuntime {
        let api = (site.api ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // `Site.native` (`Models.swift:206`).
        if (site.type == 1 || site.type == 4), !api.isEmpty { return .api }
        guard site.type == 3, !api.isEmpty else { return .unsupported }
        // CatPawOpen bundles need Yingxia's nodejs-mobile host,
        // not a plain JS spider: unsupported here, never faked
        // as JavaScript.
        if site.isCatPawOpen { return .unsupported }
        let path = api.lowercased()
        if path.hasSuffix(".js") || path.contains(".js?")
            || path.hasSuffix(".mjs") || path.contains(".mjs?")
            || path.hasSuffix(".yxjs") || path.contains(".yxjs?") {
            return .javascript
        }
        if path.hasSuffix(".yxpy") || path.contains(".yxpy?")
            || path.contains(".py")
            || (api.hasPrefix("py_")
                && site.ext?.lowercased().contains(".py") == true) {
            return .python
        }
        return .jar
    }
}

// MARK: Parse services

/// A subscription `parses` entry: a service that turns a web
/// player page into a media address (Yingxia `ParseService`,
/// `WebPlayback.swift:4-17`).
public struct MusicSpiderParseService: Hashable, Sendable {
    public var name: String
    /// TVBox parse type: 0 sniffs in a web view, 1 answers
    /// JSON, 2-4 aggregate the others.
    public var type: Int
    public var url: String
    public var headers: [String: String]
    /// Episode flags from `ext.flag`; empty applies to all.
    public var flags: [String]

    public init(name: String, type: Int, url: String,
                headers: [String: String] = [:], flags: [String] = []) {
        self.name = name
        self.type = type
        self.url = url
        self.headers = headers
        self.flags = flags
    }
}

/// The spider half of a subscription document: its `sites`,
/// its `parses`, and its `spider` JAR address (kept for the
/// JAR runtime gap; nothing runs it today).
public struct MusicSpiderDocument: Sendable {
    public var sites: [MusicSpiderSite]
    public var parses: [MusicSpiderParseService]
    public var spider: String?

    public init(sites: [MusicSpiderSite] = [],
                parses: [MusicSpiderParseService] = [],
                spider: String? = nil) {
        self.sites = sites
        self.parses = parses
        self.spider = spider
    }

    public static func parse(_ data: Data) -> MusicSpiderDocument {
        guard let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any] else {
            return MusicSpiderDocument()
        }
        // Yingxia `Subscription.parseServices`
        // (`WebPlayback.swift:19-34`).
        let parses = (root["parses"] as? [[String: Any]] ?? []).compactMap {
            item -> MusicSpiderParseService? in
            guard let url = item["url"] as? String,
                  let type = (item["type"] as? NSNumber)?.intValue
            else { return nil }
            let ext = item["ext"] as? [String: Any]
            let headers = (ext?["header"] as? [String: Any])?
                .compactMapValues { $0 as? String } ?? [:]
            return MusicSpiderParseService(
                name: item["name"] as? String ?? url,
                type: type, url: url, headers: headers,
                flags: strings(ext?["flag"]))
        }
        return MusicSpiderDocument(
            sites: MusicSpiderSite.parse(data),
            parses: parses,
            spider: root["spider"] as? String)
    }

    /// One subscription a directory （多仓） lists.
    public struct DirectoryEntry: Sendable, Equatable {
        public var name: String
        public var url: URL
        public init(name: String, url: URL) {
            self.name = name
            self.url = url
        }
    }

    /// The subscriptions a directory （多仓） lists: `urls`
    /// as [{name, url}], or `storeHouse` as
    /// [{sourceName, sourceUrl}] (Yingxia
    /// `Subscription.directory`, SubscriptionMerge.swift:
    /// 104-118). Nil when the document is not a directory
    /// (it carries its own `sites`/`lives`, or lists none).
    public static func directoryEntries(
        _ data: Data, origin: URL
    ) -> [DirectoryEntry]? {
        guard let root = try? JSONSerialization.jsonObject(with: data)
                as? [String: Any],
              root["sites"] == nil, root["lives"] == nil else {
            return nil
        }
        var seen: Set<String> = []
        var entries: [DirectoryEntry] = []
        let listed = (root["urls"] as? [[String: Any]] ?? [])
            + (root["storeHouse"] as? [[String: Any]] ?? [])
        for item in listed {
            guard let text = (item["url"] ?? item["sourceUrl"]) as? String,
                  let url = URL(string: text, relativeTo: origin)?.absoluteURL,
                  url.scheme == "https" || url.scheme == "http",
                  seen.insert(url.absoluteString).inserted else { continue }
            let name = ((item["name"] ?? item["sourceName"]) as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            entries.append(DirectoryEntry(name: name, url: url))
        }
        return entries.isEmpty ? nil : entries
    }

    private static func strings(_ value: Any?) -> [String] {
        if let text = value as? String { return text.isEmpty ? [] : [text] }
        return (value as? [Any])?.compactMap { $0 as? String }
            .filter { !$0.isEmpty } ?? []
    }
}

// MARK: Catalog values (Yingxia `Catalog.swift` models)

/// One category of a source (Yingxia `Category`,
/// `Catalog.swift:3-25`).
public struct MusicSpiderCategory: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
    /// The source's own recommendations category
    /// (`Catalog.swift:20-24`).
    public var isRecommendations: Bool { name == "推荐" }
}

/// One playable line of a video (Yingxia `Episode`,
/// `Catalog.swift:82-94`).
public struct MusicSpiderEpisode: Hashable, Sendable {
    public var name: String
    public var address: String
    public var flag: String
    public init(name: String, address: String, flag: String) {
        self.name = name; self.address = address; self.flag = flag
    }
}

/// A title a source lists, read as a song or a playlist
/// (Yingxia `Video`, `Catalog.swift:133-237`, the fields the
/// music reading uses).
public struct MusicSpiderVideo: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var poster: URL?
    public var remarks: String
    /// Actor credits (`vod_actor`), the artist of a song.
    public var actors: [String]
    public var episodes: [MusicSpiderEpisode]
    /// A folder of a drive source (`vod_tag: "folder"` or a
    /// CatPaw `cate` sub-list), `Catalog.swift:158-164,206-210`.
    public var isFolder: Bool

    public init(id: String, name: String, poster: URL? = nil,
                remarks: String = "", actors: [String] = [],
                episodes: [MusicSpiderEpisode] = [],
                isFolder: Bool = false) {
        self.id = id; self.name = name; self.poster = poster
        self.remarks = remarks; self.actors = actors
        self.episodes = episodes; self.isFolder = isFolder
    }
}

/// One answer of a source: categories, titles, page count
/// (Yingxia `CatalogPage`, `Catalog.swift:348-368`).
public struct MusicSpiderPage: Sendable {
    public var categories: [MusicSpiderCategory]
    public var videos: [MusicSpiderVideo]
    public var pageCount: Int
    public init(categories: [MusicSpiderCategory] = [],
                videos: [MusicSpiderVideo] = [], pageCount: Int = 1) {
        self.categories = categories
        self.videos = videos
        self.pageCount = pageCount
    }
}

// MARK: Client

/// What a marked source is asked, in the CatVod way (home,
/// category, detail, search, play) — Yingxia
/// `MusicSpiderCatalog`'s client surface
/// (`MusicSpiders.swift:163-165`).
public protocol MusicSpiderClient: Sendable {
    func home() async throws -> MusicSpiderPage
    /// A search (`query` non-empty) or one page of a category.
    func list(category: String?, query: String, page: Int) async throws -> MusicSpiderPage
    func detail(_ id: String) async throws -> MusicSpiderVideo
    /// The playable address of one episode, with its headers.
    func playback(_ episode: MusicSpiderEpisode, videoID: String) async throws -> ResolvedSourceStream
}

/// A marked source with no runnable engine in Aloha: every
/// ask fails naming the runtime it needs, so search/browse
/// drop it and playback moves to the next route instead of
/// hanging or faking an answer.
public struct MusicSpiderUnsupportedClient: MusicSpiderClient {
    public var runtime: MusicSpiderRuntime
    public var sourceName: String
    public init(runtime: MusicSpiderRuntime, sourceName: String) {
        self.runtime = runtime; self.sourceName = sourceName
    }
    private var failure: SourceError {
        .invalidResponse(
            "\(sourceName): this source needs the \(runtime.rawValue) spider runtime, which Aloha does not embed yet.")
    }
    public func home() async throws -> MusicSpiderPage { throw failure }
    public func list(category: String?, query: String, page: Int) async throws -> MusicSpiderPage { throw failure }
    public func detail(_ id: String) async throws -> MusicSpiderVideo { throw failure }
    public func playback(_ episode: MusicSpiderEpisode, videoID: String) async throws -> ResolvedSourceStream { throw failure }
}

/// One HTTP fetch: address + headers in, body out. Injectable
/// so the native client is testable without a network.
public typealias MusicSpiderTransport = @Sendable (URL, [String: String]) async throws -> Data

/// The native (type 1 / type 4) client, ported from Yingxia
/// `CatalogClient` (`Catalog.swift:370-1032`). Script and JAR
/// sites never reach it (`MusicSpiderRuntime.of`).
public struct MusicSpiderNativeClient: MusicSpiderClient {
    public var site: MusicSpiderSite
    public var origin: URL
    public var parses: [MusicSpiderParseService]
    public var transport: MusicSpiderTransport

    /// Yingxia `HTTPClient.userAgent` (`Network.swift:4`) and
    /// its 20 MB answer limit (`Network.swift:14-15`).
    public static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
    static let maximumBytes = 20_000_000

    public init(site: MusicSpiderSite, origin: URL,
                parses: [MusicSpiderParseService] = [],
                transport: MusicSpiderTransport? = nil) {
        self.site = site
        self.origin = origin
        self.parses = parses
        self.transport = transport ?? Self.urlSessionTransport
    }

    public static let urlSessionTransport: MusicSpiderTransport = { url, headers in
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await URLSession.shared.fetchData(for: request)
        if let http = response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            throw SourceError.invalidResponse("spider source: HTTP \(http.statusCode)")
        }
        guard data.count <= maximumBytes else {
            throw SourceError.invalidResponse("spider source: answer over 20 MB")
        }
        return data
    }

    // MARK: Requests

    /// The request address for `params` (Yingxia
    /// `CatalogClient.requestURL`, `Catalog.swift:398-418`):
    /// the site's `ext` rides as `extend`, and a `+` in an
    /// added value is escaped so servers don't read a space.
    func requestURL(_ params: [String: String]) throws -> URL {
        guard let api = site.api,
              let endpoint = URL(string: api, relativeTo: origin)?.absoluteURL,
              let scheme = endpoint.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              endpoint.host != nil,
              var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: true)
        else { throw SourceError.invalidResponse("\(site.name): invalid source address") }
        var values = params
        if let ext = site.ext, !ext.isEmpty { values["extend"] = ext }
        parts.queryItems = (parts.queryItems ?? [])
            .filter { values[$0.name] == nil }
            + values.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQueryItems = parts.percentEncodedQueryItems?.map { item in
            values[item.name] == nil ? item
                : URLQueryItem(name: item.name,
                               value: item.value?.replacingOccurrences(of: "+", with: "%2B"))
        }
        guard let url = parts.url else {
            throw SourceError.invalidResponse("\(site.name): invalid source address")
        }
        return url
    }

    /// One JSON answer (Yingxia `performCall`'s HTTP tail,
    /// `Catalog.swift:591-603`): a web page instead of data
    /// says so, and the answer is size/complexity bounded
    /// (`CatalogResponseParser`, 20 MB / depth 64).
    func request(_ params: [String: String]) async throws -> [String: Any] {
        let data = try await transport(requestURL(params), site.header)
        guard data.count <= Self.maximumBytes else {
            throw SourceError.invalidResponse("\(site.name): answer over 20 MB")
        }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        let start = String(decoding: data.prefix(512), as: UTF8.self).lowercased()
        if start.contains("<html") || start.contains("<!doctype") || start.contains("<head") {
            throw SourceError.invalidResponse(
                "\(site.name): the source returned a web page instead of data. It may be offline or blocking apps.")
        }
        throw SourceError.invalidResponse("\(site.name): unreadable answer")
    }

    public func home() async throws -> MusicSpiderPage {
        // Yingxia `homeJSON` (`Catalog.swift:612-632`): a
        // type 4 source is asked with `filter=true`; a CMS
        // API's plain home list has no posters, so they come
        // from one `ac=detail` call for those ids.
        var json = try await request(site.type == 4 ? ["filter": "true"] : [:])
        if site.type == 1, let list = json["list"] as? [[String: Any]] {
            let ids = list.compactMap { entry -> String? in
                let pic = (entry["vod_pic"] as? String ?? "")
                    .trimmingCharacters(in: .whitespaces)
                return pic.isEmpty ? Self.string(entry["vod_id"]) : nil
            }
            if !ids.isEmpty,
               let details = try? await request(
                   ["ac": "detail", "ids": ids.joined(separator: ",")]),
               let detailList = details["list"] as? [[String: Any]] {
                var posters: [String: Any] = [:]
                for entry in detailList {
                    if let id = Self.string(entry["vod_id"]),
                       let pic = entry["vod_pic"],
                       !(Self.string(pic) ?? "").isEmpty {
                        posters[id] = pic
                    }
                }
                json["list"] = list.map { entry -> [String: Any] in
                    var entry = entry
                    if (Self.string(entry["vod_pic"]) ?? "")
                        .trimmingCharacters(in: .whitespaces).isEmpty,
                       let id = Self.string(entry["vod_id"]),
                       let pic = posters[id] {
                        entry["vod_pic"] = pic
                    }
                    return entry
                }
            }
        }
        return page(json)
    }

    /// Yingxia `CatalogClient.list` (`Catalog.swift:651-662`).
    public func list(category: String?, query: String, page: Int) async throws -> MusicSpiderPage {
        var params = ["pg": String(page)]
        if !query.isEmpty {
            params["wd"] = query
            params["quick"] = "false"
        } else {
            params["ac"] = "detail"
            params["t"] = category
        }
        var json = try await request(params)
        if !query.isEmpty {
            json["class"] = nil
            json["filters"] = nil
        }
        return self.page(json)
    }

    /// Yingxia `CatalogClient.detail` (`Catalog.swift:676-690`).
    public func detail(_ id: String) async throws -> MusicSpiderVideo {
        var json = try await request(["ac": "detail", "ids": id])
        if let list = json["list"] as? [[String: Any]] {
            json["list"] = list.map { item -> [String: Any] in
                var item = item
                if item["vod_id"] == nil { item["vod_id"] = id }
                return item
            }
        }
        guard let video = page(json).videos.first else {
            throw SourceError.invalidResponse("\(site.name): the API did not return video details.")
        }
        return video
    }

    // MARK: Playback

    /// Yingxia `preparePlayback` + `resolveChoice` for the
    /// native types (`Catalog.swift:732-830,858-905`): a
    /// type 4 source answers `play`/`flag`; a type 1 address
    /// plays as listed under the site's `playUrl` prefix.
    /// `json:`/`parse:` and web pages go through the parse
    /// services and the embedded-media fast path
    /// (`WebPlayback.swift:46-150`); the web-view sniffer
    /// Yingxia falls back to has no Aloha counterpart yet —
    /// that answer fails plainly instead.
    public func playback(_ episode: MusicSpiderEpisode, videoID: String) async throws -> ResolvedSourceStream {
        var headers = site.header
        var address = episode.address
        var prefix = ""
        var needsDetection = false
        if site.type == 4 {
            let result = try await request(
                ["play": episode.address, "flag": episode.flag])
            return try await resolvePlayResult(
                result, episode: episode, headers: headers)
        } else {
            prefix = site.playUrl ?? ""
            if prefix.hasPrefix("json:") || prefix.hasPrefix("parse:") {
                return try await resolveWeb(prefix: prefix, page: episode.address,
                                            flag: episode.flag, headers: headers)
            }
            address = prefix + episode.address
            needsDetection = !prefix.isEmpty
        }
        if !needsDetection || Self.isDirectMedia(address) {
            return try direct(address, headers: headers)
        }
        // A web player page: the fast path first (embedded
        // address, then JSON parse services), as Yingxia.
        if let found = await webResolve(page: address, headers: headers, flag: episode.flag) {
            return ResolvedSourceStream(url: found.url, headers: found.headers,
                                        upstream: "spider:" + site.name)
        }
        throw SourceError.invalidResponse(
            "\(site.name): this source requires web video detection or additional parsing. Only resolved media URLs are supported.")
    }


    /// A `play` answer read the type 4 way, shared with the
    /// JavaScript spider client whose `play(flag, id, [])`
    /// answers the same shape (Yingxia prelude `answer()`).
    public func resolvePlayResult(
        _ result: [String: Any], episode: MusicSpiderEpisode,
        headers baseHeaders: [String: String]
    ) async throws -> ResolvedSourceStream {
        var headers = baseHeaders
        if let message = Self.providerError(result) {
            throw SourceError.invalidResponse(message)
        }
        if let fields = result["header"] as? [String: Any] {
            headers.merge(fields.compactMapValues { $0 as? String }) { _, new in new }
        } else if let text = result["header"] as? String,
                  let data = text.data(using: .utf8),
                  let fields = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            headers.merge(fields) { _, new in new }
        }
        if let ua = (result["UA"] as? String) ?? (result["ua"] as? String),
           !ua.isEmpty {
            headers["User-Agent"] = ua
        }
        let prefix = result["playUrl"] as? String ?? ""
        if prefix.hasPrefix("json:") || prefix.hasPrefix("parse:") {
            guard let first = Self.playbackChoices(result["url"], prefix: "").first
            else { throw SourceError.invalidResponse("\(site.name): the API did not return a single playback URL.") }
            return try await resolveWeb(prefix: prefix, page: first,
                                        flag: episode.flag, headers: headers)
        }
        guard let first = Self.playbackChoices(result["url"], prefix: prefix).first
        else { throw SourceError.invalidResponse("\(site.name): the API did not return a single playback URL.") }
        let needsDetection = (Self.int(result["parse"]) ?? 0) != 0
            || (Self.int(result["jx"]) ?? 0) != 0 || !prefix.isEmpty
        if !needsDetection || Self.isDirectMedia(first) {
            return try direct(first, headers: headers)
        }
        if let found = await webResolve(page: first, headers: headers, flag: episode.flag) {
            return ResolvedSourceStream(url: found.url, headers: found.headers,
                                        upstream: "spider:" + site.name)
        }
        throw SourceError.invalidResponse(
            "\(site.name): this source requires web video detection or additional parsing. Only resolved media URLs are supported.")
    }

    private func direct(_ address: String, headers: [String: String]) throws -> ResolvedSourceStream {
        if address.lowercased().hasPrefix("magnet:") {
            throw SourceError.invalidResponse("\(site.name): the source returned a magnet link. Torrent playback is not supported.")
        }
        guard let url = URL(string: address),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil
        else { throw SourceError.invalidResponse("\(site.name): invalid playback address") }
        return ResolvedSourceStream(url: url, headers: headers,
                                    upstream: "spider:" + site.name)
    }

    /// `json:` asks that one JSON service and stops;
    /// `parse:` runs the named parser (type 1 JSON, type 4
    /// races every JSON parser; type 0 needs the web-view
    /// sniffer Aloha lacks) — `Catalog.swift:870-896`.
    private func resolveWeb(prefix: String, page: String, flag: String,
                            headers: [String: String]) async throws -> ResolvedSourceStream {
        if prefix.hasPrefix("json:") {
            let service = String(prefix.dropFirst("json:".count))
            if let found = await askJSON(service: service, page: page, headers: headers) {
                return ResolvedSourceStream(url: found.url, headers: found.headers,
                                            upstream: "spider:" + site.name)
            }
            throw SourceError.invalidResponse("\(site.name): the parse service returned no media address.")
        }
        let name = String(prefix.dropFirst("parse:".count))
        guard let item = parses.first(where: { $0.name == name }) else {
            throw SourceError.invalidResponse("\(site.name): no parse service named \(name).")
        }
        switch item.type {
        case 1:
            let serviceHeaders = item.headers.isEmpty ? headers : item.headers
            if let found = await askJSON(service: item.url, page: page, headers: serviceHeaders) {
                return ResolvedSourceStream(url: found.url, headers: found.headers,
                                            upstream: "spider:" + site.name)
            }
        case 4:
            if let found = await askParseServices(page: page, flag: flag) {
                return ResolvedSourceStream(url: found.url, headers: found.headers,
                                            upstream: "spider:" + site.name)
            }
        default:
            break
        }
        throw SourceError.invalidResponse(
            "\(site.name): this source requires web video detection or additional parsing. Only resolved media URLs are supported.")
    }

    /// Yingxia `WebPlayback.resolve` (`WebPlayback.swift:46-56`)
    /// minus the sniffer tail.
    private func webResolve(page: String, headers: [String: String], flag: String) async -> (url: URL, headers: [String: String])? {
        if let pageURL = URL(string: page),
           let data = try? await transport(pageURL, headers),
           let address = Self.embeddedMedia(
               in: String(decoding: data, as: UTF8.self), base: pageURL) {
            return (address, headers)
        }
        return await askParseServices(page: page, flag: flag)
    }

    /// Yingxia `WebPlayback.askJSON` (`WebPlayback.swift:106-119`).
    private func askJSON(service: String, page: String,
                         headers requestHeaders: [String: String]) async -> (url: URL, headers: [String: String])? {
        guard let request = URL(string: service + page),
              let data = try? await transport(request, requestHeaders),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let payload = (object["data"] as? [String: Any]) ?? object
        guard let address = payload["url"] as? String,
              address.lowercased().hasPrefix("http"),
              let url = URL(string: address), url.absoluteString != page,
              Self.isDirectMedia(address) || address.contains(".m3u8")
                || address.contains(".mp4")
        else { return nil }
        var headers = (payload["header"] as? [String: String])
            ?? (payload["headers"] as? [String: String]) ?? [:]
        if let agent = (payload["user-agent"] ?? payload["User-Agent"]
            ?? payload["ua"]) as? String, !agent.isEmpty {
            headers["User-Agent"] = agent
        }
        return (url, headers)
    }

    /// Yingxia `WebPlayback.jsonParsers` + `askParseServices`
    /// (`WebPlayback.swift:126-150`): flag-scoped parsers win,
    /// loopback services are skipped, first answer wins.
    private func askParseServices(page: String, flag: String) async -> (url: URL, headers: [String: String])? {
        let services = parses.filter {
            $0.type == 1 && $0.url.lowercased().hasPrefix("http")
                && !$0.url.contains("127.0.0.1") && !$0.url.contains("localhost")
        }
        let flagged = services.filter { $0.flags.contains(flag) }
        let eligible = flagged.isEmpty ? services : flagged
        guard !eligible.isEmpty else { return nil }
        return await withTaskGroup(of: (url: URL, headers: [String: String])?.self) { group in
            for service in eligible.prefix(24) {
                group.addTask {
                    await self.askJSON(service: service.url, page: page,
                                       headers: service.headers)
                }
            }
            for await answer in group {
                if let answer { group.cancelAll(); return answer }
            }
            return nil
        }
    }

    // MARK: Answer reading

    /// Yingxia `CatalogPage(json:origin:)` (`Catalog.swift:356-367`).
    public func page(_ json: [String: Any]) -> MusicSpiderPage {
        let categories = (json["class"] as? [[String: Any]] ?? []).compactMap {
            entry -> MusicSpiderCategory? in
            guard let id = Self.string(entry["type_id"]) else { return nil }
            return MusicSpiderCategory(
                id: id,
                name: (entry["type_name"] as? String).map(Self.htmlName) ?? id)
        }
        let videos = (json["list"] as? [[String: Any]] ?? [])
            .compactMap { video($0) }
        return MusicSpiderPage(
            categories: categories, videos: videos,
            pageCount: max(1, Self.int(json["pagecount"]) ?? 1))
    }

    /// Yingxia `Video(json:origin:)` (`Catalog.swift:196-237`),
    /// the fields the music reading uses. Episode groups of
    /// direct media come first, as there.
    func video(_ json: [String: Any]) -> MusicSpiderVideo? {
        guard let id = Self.string(json["vod_id"]), !id.isEmpty else { return nil }
        let name = (json["vod_name"] as? String).map(Self.htmlName)
            .flatMap { $0.isEmpty ? nil : $0 } ?? id
        let poster = (json["vod_pic"] as? String)
            .flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL }
            .flatMap { ($0.scheme == "http" || $0.scheme == "https") ? $0 : nil }
        var labels = ["type_name", "vod_class", "vod_tag"]
            .compactMap { (json[$0] as? String).map(Self.htmlName) }
            .filter { !$0.isEmpty }
        if json["cate"] is [String: Any], !labels.contains("folder") {
            labels.append("folder")
        }
        let flags = (json["vod_play_from"] as? String ?? "")
            .components(separatedBy: "$$$")
        var groups: [[MusicSpiderEpisode]] = []
        for (groupIndex, group) in (json["vod_play_url"] as? String ?? "")
            .components(separatedBy: "$$$").enumerated() {
            let flag = groupIndex < flags.count ? flags[groupIndex] : ""
            var episodes: [MusicSpiderEpisode] = []
            for item in group.components(separatedBy: "#") where !item.isEmpty {
                let parts = item.split(separator: "$", maxSplits: 1).map(String.init)
                episodes.append(MusicSpiderEpisode(
                    name: parts.count == 2 ? Self.htmlName(parts[0]) : "Play",
                    address: parts.last ?? item, flag: flag))
            }
            groups.append(episodes)
        }
        let playable = groups.map {
            $0.first.map { Self.isDirectMedia($0.address) } ?? false
        }
        let episodes = groups.indices
            .sorted { playable[$0] != playable[$1] ? playable[$0] : $0 < $1 }
            .flatMap { groups[$0] }
        return MusicSpiderVideo(
            id: id, name: name, poster: poster,
            remarks: Self.htmlPlain(json["vod_remarks"] as? String ?? ""),
            actors: Self.credits(json["vod_actor"] as? String ?? ""),
            episodes: episodes,
            isFolder: labels.joined(separator: ",")
                .split(separator: ",").contains("folder"))
    }

    /// Credit names in a field (Yingxia `VideoCredit.parse`
    /// plain path, `Catalog.swift:106-131`).
    static func credits(_ field: String) -> [String] {
        var names: [String] = [], seen = Set<String>()
        for part in htmlPlain(field)
            .split(whereSeparator: { ",，/、|｜;；\n".contains($0) }) {
            let words = part.split(separator: " ")
            let pieces = words.count > 1
                && !part.contains(where: { $0.isASCII && $0.isLetter })
                ? words.map(String.init) : [String(part)]
            for piece in pieces {
                let name = htmlName(piece)
                if !name.isEmpty, seen.insert(name).inserted {
                    names.append(name)
                }
            }
        }
        return names
    }

    /// Playback addresses in a `play` answer (Yingxia
    /// `PlaybackChoice.parse`, `PlaybackResolution.swift:6-35`):
    /// a plain address, FongMi's `{values, position}`, or
    /// name/address pairs. First is the one that plays.
    static func playbackChoices(_ value: Any?, prefix: String) -> [String] {
        if let text = value as? String,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [prefix + text]
        }
        if let object = value as? [String: Any],
           let values = object["values"] as? [[String: Any]] {
            let position = int(object["position"]) ?? 0
            let order = values.indices.contains(position)
                ? [position] + values.indices.filter { $0 != position }
                : Array(values.indices)
            return order.compactMap { index in
                guard let address = values[index]["v"] as? String,
                      !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return nil }
                return prefix + address
            }
        }
        guard let values = value as? [Any] else { return [] }
        var choices: [String] = []
        for index in stride(from: 0, to: values.count - values.count % 2, by: 2) {
            guard values[index] is String,
                  let address = values[index + 1] as? String,
                  !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { continue }
            choices.append(prefix + address)
        }
        return choices
    }

    /// Yingxia `CatalogClient.providerError`
    /// (`Catalog.swift:1011-1019`).
    static func providerError(_ result: [String: Any]) -> String? {
        let urlEmpty = (result["url"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
            && (result["url"] as? [Any])?.isEmpty != false
        guard urlEmpty else { return nil }
        for key in ["errMsg", "msg", "message"] {
            if let message = (result[key] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !message.isEmpty { return message }
        }
        return nil
    }

    /// Yingxia `CatalogClient.isDirectMedia`
    /// (`Catalog.swift:1007-1010`).
    static func isDirectMedia(_ address: String) -> Bool {
        guard let url = URL(string: address) else { return false }
        return ["mp4", "m4v", "m3u8", "mp3", "m4a", "aac"]
            .contains(url.pathExtension.lowercased())
    }

    /// Yingxia `WebPlayback.embeddedMedia`
    /// (`WebPlayback.swift:77-103`): MacCMS `player_aaaa`
    /// data, an inline media address, or a data-src/url.
    static func embeddedMedia(in html: String, base: URL) -> URL? {
        let whole = NSRange(html.startIndex..., in: html)
        let playerData = try! NSRegularExpression(
            pattern: #"player_[A-Za-z0-9_]+\s*=\s*(\{.*?\})\s*[;<]"#,
            options: [.dotMatchesLineSeparators])
        if let match = playerData.firstMatch(in: html, range: whole),
           let range = Range(match.range(at: 1), in: html),
           let object = try? JSONSerialization.jsonObject(
               with: Data(html[range].utf8)) as? [String: Any],
           var address = object["url"] as? String {
            switch int(object["encrypt"]) ?? 0 {
            case 1: address = address.removingPercentEncoding ?? address
            case 2:
                address = Data(base64Encoded: address)
                    .map { String(decoding: $0, as: UTF8.self) }?
                    .removingPercentEncoding ?? address
            default: break
            }
            if let url = URL(string: address, relativeTo: base)?.absoluteURL,
               isDirectMedia(url.absoluteString) { return url }
        }
        let mediaAddress = try! NSRegularExpression(
            pattern: #"https?:(?:\\?/){2}[^"'\s<>()]+?\.(?:m3u8|mp4)(?:\?[^"'\s<>()]*)?"#,
            options: [.caseInsensitive])
        if let match = mediaAddress.firstMatch(in: html, range: whole),
           let range = Range(match.range, in: html) {
            return URL(string: html[range]
                .replacingOccurrences(of: "\\/", with: "/"))
        }
        let attributeAddress = try! NSRegularExpression(
            pattern: #"data-(?:src|url)\s*=\s*["']([^"']+?\.(?:m3u8|mp4)(?:\?[^"']*)?)["']"#,
            options: [.caseInsensitive])
        if let match = attributeAddress.firstMatch(in: html, range: whole),
           let range = Range(match.range(at: 1), in: html) {
            let address = html[range]
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "&amp;", with: "&")
            if let url = URL(string: address, relativeTo: base)?.absoluteURL,
               isDirectMedia(url.absoluteString) { return url }
        }
        return nil
    }

    // MARK: Small readers

    static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber {
            let double = number.doubleValue
            return double.rounded() == double
                ? String(format: "%.0f", double) : String(double)
        }
        return nil
    }

    static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    /// Yingxia `HTMLText.name` / `.plain`
    /// (`Catalog.swift:252-347`), the entity/tag cleanup the
    /// music fields need.
    static func htmlName(_ text: String) -> String {
        decodeEntities(text)
            .replacingOccurrences(of: "[\\s\u{00A0}\u{3000}]+", with: " ",
                                  options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func htmlPlain(_ html: String) -> String {
        decodeEntities(html)
            .replacingOccurrences(of: "<br\\s*/?>|</p>", with: "\n",
                                  options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: "",
                                  options: .regularExpression)
            .replacingOccurrences(of: "[ \\t\u{00A0}\u{3000}]+", with: " ",
                                  options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        var text = text
        for _ in 0..<3 {
            let decoded = decodeEntitiesOnce(text)
            if decoded == text { break }
            text = decoded
        }
        return text
    }

    private static func decodeEntitiesOnce(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"",
            "apos": "'", "nbsp": " ", "ldquo": "\u{201C}",
            "rdquo": "\u{201D}", "lsquo": "\u{2018}",
            "rsquo": "\u{2019}", "hellip": "\u{2026}",
            "mdash": "\u{2014}", "ndash": "\u{2013}",
            "middot": "\u{00B7}",
        ]
        let entity = try! NSRegularExpression(
            pattern: "&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});?")
        let source = text as NSString
        var output = "", cursor = 0
        for match in entity.matches(
            in: text, range: NSRange(location: 0, length: source.length)) {
            let body = source.substring(with: match.range(at: 1))
            let scalar: UInt32? = body.hasPrefix("#x") || body.hasPrefix("#X")
                ? UInt32(body.dropFirst(2), radix: 16)
                : body.hasPrefix("#") ? UInt32(body.dropFirst()) : nil
            guard let replacement = scalar.flatMap(Unicode.Scalar.init)
                    .map({ String(Character($0)) }) ?? named[body.lowercased()]
            else { continue }
            output += source.substring(
                with: NSRange(location: cursor,
                              length: match.range.location - cursor))
                + replacement
            cursor = match.range.location + match.range.length
        }
        return output + source.substring(from: cursor)
    }
}

// MARK: Marked sources registry

/// One source marked music, with its client (Yingxia
/// `MusicSpider`, `MusicSpiders.swift:78-85`).
public struct MusicSpiderSource: Identifiable, Sendable {
    /// The mark id (`MusicSpiderSite.markID`).
    public var id: String
    public var name: String
    public var runtime: MusicSpiderRuntime
    public var client: any MusicSpiderClient
    public init(id: String, name: String,
                runtime: MusicSpiderRuntime,
                client: any MusicSpiderClient) {
        self.id = id; self.name = name
        self.runtime = runtime; self.client = client
    }
    /// The Play Order provider id (Yingxia `.spiderSource`).
    public var providerID: String { "spider:" + id }
}

/// Builds the JavaScript spider client for a marked type 3
/// `.js` site. The client itself lives in AlohaUI (system
/// JavaScriptCore is not in this target); without a factory
/// a JS source answers as unsupported instead of pretending.
public typealias MusicSpiderJSClientFactory = @Sendable (
    MusicSpiderSite, URL, [MusicSpiderParseService]
) -> (any MusicSpiderClient)?

/// The sources marked music in the retained document, set
/// when the document or a mark changes (Yingxia
/// `MusicSpiders.shared`, `MusicSpiders.swift:87-110`; set
/// from `Store.refreshMusicSpiders`, `App/Store.swift:751-754`).
public final class MusicSpiderRegistry: @unchecked Sendable {
    public static let shared = MusicSpiderRegistry()
    private let lock = NSLock()
    private var items: [MusicSpiderSource] = []
    public init() {}

    public var all: [MusicSpiderSource] {
        lock.lock(); defer { lock.unlock() }; return items
    }

    public func set(_ list: [MusicSpiderSource]) {
        lock.lock(); items = list; lock.unlock()
    }

    public func item(_ id: String) -> MusicSpiderSource? {
        all.first { $0.id == id }
    }

    /// The name of the source a spider song ID belongs to
    /// (`MusicSpiders.swift:96-99`).
    public func name(ofSong songID: String) -> String? {
        MusicSpiderReference.decode(songID).flatMap { item($0[1])?.name }
    }

    /// The document's sources marked music, in document order
    /// (Yingxia `MusicSpiders.marked`, `:101-110`).
    public static func marked(
        sites: [MusicSpiderSite], origin: URL?,
        marks: [String: MusicSpiderKind],
        parses: [MusicSpiderParseService] = [],
        transport: MusicSpiderTransport? = nil,
        jsFactory: MusicSpiderJSClientFactory? = nil
    ) -> [MusicSpiderSource] {
        guard let origin else { return [] }
        return sites.compactMap { site in
            let id = site.markID(origin: origin)
            guard marks[id] == .music else { return nil }
            let runtime = MusicSpiderRuntime.of(site)
            let client: any MusicSpiderClient
            switch runtime {
            case .api:
                client = MusicSpiderNativeClient(
                    site: site, origin: origin, parses: parses,
                    transport: transport)
            case .javascript:
                client = jsFactory?(site, origin, parses)
                    ?? MusicSpiderUnsupportedClient(
                        runtime: runtime, sourceName: site.name)
            case .python, .jar, .unsupported:
                client = MusicSpiderUnsupportedClient(
                    runtime: runtime, sourceName: site.name)
            }
            return MusicSpiderSource(id: id, name: site.name,
                                     runtime: runtime, client: client)
        }
    }

    /// Refresh the shared registry from the retained document
    /// and the persisted marks.
    public func refresh(sites: [MusicSpiderSite], origin: URL?,
                        parses: [MusicSpiderParseService] = [],
                        jsFactory: MusicSpiderJSClientFactory? = nil) {
        set(Self.marked(sites: sites, origin: origin,
                        marks: MusicSpiderMarks.all(), parses: parses,
                        jsFactory: jsFactory))
    }
}

// MARK: Song references and items

/// How a spider song/list/chart is carried in a catalog ID:
/// a JSON array, kind first, then the source (Yingxia
/// `MusicSpiderReference`, `MusicSpiders.swift:112-122`).
public enum MusicSpiderReference {
    public static func encode(_ parts: [String]) -> String {
        (try? JSONEncoder().encode(parts))
            .map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
    public static func decode(_ text: String) -> [String]? {
        guard let parts = try? JSONDecoder().decode(
                [String].self, from: Data(text.utf8)),
              parts.count >= 3 else { return nil }
        return parts
    }
}

/// Reading a source's videos as songs (Yingxia
/// `MusicSpiderItems`, `MusicSpiders.swift:124-151`): the
/// artist sits in the remarks or the actors, and a playlist's
/// episodes are named "title - artist".
enum MusicSpiderItems {
    private static let artistSeparators = CharacterSet(charactersIn: "/、,，&；;")

    static func artists(_ text: String) -> [String] {
        let line = text.components(separatedBy: " · ").first ?? text
        return line.components(separatedBy: artistSeparators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func track(_ video: MusicSpiderVideo,
                      spider: MusicSpiderSource) -> PlaylistTrack {
        let reference = MusicSpiderReference.encode(["vod", spider.id, video.id])
        let artists = video.actors.isEmpty
            ? artists(video.remarks) : video.actors
        return PlaylistTrack(
            videoId: reference,
            title: video.name.trimmingCharacters(in: .whitespacesAndNewlines),
            artist: artists.isEmpty ? nil : artists.joined(separator: " / "),
            coverURLString: video.poster?.absoluteString,
            source: .spider,
            catalogIDs: [.spider: reference])
    }

    static func track(_ episode: MusicSpiderEpisode,
                      of video: MusicSpiderVideo,
                      spider: MusicSpiderSource) -> PlaylistTrack {
        let name = episode.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = name.components(separatedBy: " - ")
        let reference = MusicSpiderReference.encode(
            ["ep", spider.id, video.id, episode.flag, episode.address])
        let artists = parts.count == 2 ? artists(parts[1]) : []
        return PlaylistTrack(
            videoId: reference,
            title: parts.count == 2 ? parts[0] : name,
            artist: artists.isEmpty ? nil : artists.joined(separator: " / "),
            coverURLString: video.poster?.absoluteString,
            source: .spider,
            catalogIDs: [.spider: reference])
    }

    /// The episodes of a video's first line.
    static func firstLine(_ video: MusicSpiderVideo) -> [MusicSpiderEpisode] {
        guard let flag = video.episodes.first?.flag else { return [] }
        return video.episodes.filter { $0.flag == flag }
    }
}

// MARK: Catalog (search, charts, shelves)

/// The sources marked music as one catalog (Yingxia
/// `MusicSpiderCatalog`, `MusicSpiders.swift:153-284`).
public struct MusicSpiderCatalog: MusicCatalogSource,
    MusicCollectionSource, MusicBrowseSource {
    public let platform = MusicPlatform.spider
    public var registry: MusicSpiderRegistry
    static let seconds: Double = 20
    /// Pages of a chart read when it opens.
    static let pages = 5
    /// Categories looked at for the Music page.
    static let categoryLimit = 12

    public init(registry: MusicSpiderRegistry = .shared) {
        self.registry = registry
    }

    /// With none marked there is nothing to show, and that
    /// is no failure.
    public var mayBeEmpty: Bool { true }

    public func search(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        try await each { spider in
            try await Self.songs(spider, query: query, page: page)
        }
    }

    /// One source's songs for `query` (`MusicSpiders.swift:178-182`).
    public static func songs(_ spider: MusicSpiderSource,
                             query: String, page: Int = 1) async throws -> [PlaylistTrack] {
        let found = try await MusicTimeout.withTimeout(seconds) {
            try await spider.client.list(category: nil, query: query, page: page)
        }
        return found.videos.filter { !$0.isFolder }
            .map { MusicSpiderItems.track($0, spider: spider) }
    }

    /// Sources list songs, not albums or playlists, when searched.
    public func searchCollections(_ query: String,
                                  kind: MusicCollection.Kind,
                                  page: Int) async throws -> [MusicCollection] { [] }

    public func tracks(of collection: MusicCollection) async throws -> [PlaylistTrack] {
        guard let parts = MusicSpiderReference.decode(collection.collectionID),
              let spider = registry.item(parts[1])
        else { throw SourceError.noResource }
        switch parts[0] {
        case "cat":
            var tracks: [PlaylistTrack] = [], seen = Set<String>()
            for page in 1...Self.pages {
                let answer = try await MusicTimeout.withTimeout(Self.seconds) {
                    try await spider.client.list(
                        category: parts[2], query: "", page: page)
                }
                let found = answer.videos
                    .map { MusicSpiderItems.track($0, spider: spider) }
                    .filter { seen.insert($0.id).inserted }
                tracks += found
                guard !found.isEmpty, page < answer.pageCount,
                      tracks.count < MusicCollections.trackLimit
                else { break }
            }
            return tracks
        case "home":
            let home = try await MusicTimeout.withTimeout(Self.seconds) {
                try await spider.client.home()
            }
            return home.videos.filter { !$0.isFolder }
                .prefix(MusicCollections.trackLimit)
                .map { MusicSpiderItems.track($0, spider: spider) }
        case "vod":
            let video = try await MusicTimeout.withTimeout(Self.seconds) {
                try await spider.client.detail(parts[2])
            }
            return MusicSpiderItems.firstLine(video)
                .prefix(MusicCollections.trackLimit)
                .map { MusicSpiderItems.track($0, of: video, spider: spider) }
        default:
            throw SourceError.noResource
        }
    }

    public func browseSections() async throws -> [MusicBrowseSection] {
        let spiders = registry.all
        guard !spiders.isEmpty else { return [] }
        let answers = await withTaskGroup(
            of: (Int, [MusicBrowseSection]).self
        ) { group in
            for (index, spider) in spiders.enumerated() {
                group.addTask {
                    (index, (try? await self.sections(spider)) ?? [])
                }
            }
            var answers: [Int: [MusicBrowseSection]] = [:]
            for await (index, sections) in group {
                answers[index] = sections
            }
            return answers
        }
        let sections = spiders.indices.flatMap { answers[$0] ?? [] }
        if sections.isEmpty { throw SourceError.noResource }
        return sections
    }

    /// The source's picks and charts as shelves
    /// (`MusicSpiders.swift:231-265`). `named` puts the
    /// source's name before each shelf title. Titles are the
    /// source's own words; only "Charts"/"Recommended" are
    /// app copy, passed in by the UI layer's localization
    /// through `chartsTitle`/`recommendedTitle` defaults in
    /// English here (core has no localization).
    public func sections(_ spider: MusicSpiderSource,
                         named: Bool = true,
                         chartsTitle: String = "Charts",
                         recommendedTitle: String = "Recommended") async throws -> [MusicBrowseSection] {
        let home = try await MusicTimeout.withTimeout(Self.seconds) {
            try await spider.client.home()
        }
        let prefix = named ? spider.name + " · " : ""
        var lists: [(id: String, name: String,
                     reference: [String], videos: [MusicSpiderVideo]?)] = []
        let picks = home.videos.filter { !$0.isFolder }
        if !picks.isEmpty {
            let name = home.categories.first(where: \.isRecommendations)?.name
                ?? recommendedTitle
            lists.append(("#home", name, ["home", spider.id, ""], picks))
        }
        for category in home.categories
            .filter({ !$0.isRecommendations })
            .prefix(Self.categoryLimit) {
            lists.append((category.id, category.name,
                          ["cat", spider.id, category.id], nil))
        }
        var charts: [MusicCollection] = []
        var shelves: [MusicBrowseSection] = []
        // One list after another: a source does one thing at
        // a time anyway.
        for list in lists {
            var videos = list.videos ?? []
            if list.videos == nil {
                guard let page = try? await MusicTimeout.withTimeout(
                    Self.seconds,
                    { try await spider.client.list(
                        category: list.id, query: "", page: 1) })
                else { continue }
                videos = page.videos
            }
            guard let first = videos.first else { continue }
            // A list of playlists has videos with many
            // episodes; a chart lists songs, one each.
            let details = try? await MusicTimeout.withTimeout(Self.seconds) {
                try await spider.client.detail(first.id)
            }
            if let details, MusicSpiderItems.firstLine(details).count > 1 {
                let items = videos.prefix(MusicBrowse.shelfSize).map { video in
                    MusicCollection(
                        kind: .playlist, platform: .spider,
                        collectionID: MusicSpiderReference.encode(
                            ["vod", spider.id, video.id]),
                        title: video.name, subtitle: video.remarks,
                        artworkURLString: video.poster?.absoluteString)
                }
                shelves.append(MusicBrowseSection(
                    id: "spider:\(spider.id):\(list.id)",
                    title: prefix + list.name, collections: items))
            } else {
                charts.append(MusicCollection(
                    kind: .playlist, platform: .spider,
                    collectionID: MusicSpiderReference.encode(list.reference),
                    title: list.name, subtitle: spider.name,
                    artworkURLString: first.poster?.absoluteString))
            }
        }
        let chartShelf = charts.isEmpty ? [] : [MusicBrowseSection(
            id: "spider:\(spider.id):charts",
            title: prefix + chartsTitle, collections: charts)]
        return chartShelf + shelves
    }

    /// `body` for every marked source side by side, results
    /// in document order; throws only when every one failed
    /// (`MusicSpiders.swift:267-284`).
    private func each<T: Sendable>(
        _ body: @escaping @Sendable (MusicSpiderSource) async throws -> [T]
    ) async throws -> [T] {
        let spiders = registry.all
        guard !spiders.isEmpty else { return [] }
        var answers: [Int: [T]] = [:], failure: Error?
        await withTaskGroup(of: (Int, Result<[T], Error>).self) { group in
            for (index, spider) in spiders.enumerated() {
                group.addTask {
                    do { return (index, .success(try await body(spider))) }
                    catch { return (index, .failure(error)) }
                }
            }
            for await (index, result) in group {
                switch result {
                case .success(let list): answers[index] = list
                case .failure(let error): failure = failure ?? error
                }
            }
        }
        if answers.isEmpty, let failure { throw failure }
        return spiders.indices.flatMap { answers[$0] ?? [] }
    }
}

// MARK: Stream provider

/// One source marked music as a channel (Yingxia
/// `MusicSpiderProvider`, `MusicSpiders.swift:286-330`): its
/// own songs play from the address its `play` gives, and
/// foreign songs reach it through the companion lookup.
public struct MusicSpiderStreamProvider: MusicStreamProvider {
    public let spider: MusicSpiderSource
    public var id: String { spider.providerID }
    public let platforms: Set<MusicPlatform> = [.spider]
    /// Within the resolver's per-route budget: details, then
    /// the address (`MusicSpiders.swift:295-296`).
    static let seconds: Double = 7.5

    public init(spider: MusicSpiderSource) { self.spider = spider }

    /// A spider song belongs to one source: this provider
    /// plays only its songs (`MusicSpiders.swift:305-308`).
    public func serves(_ songID: String, platform: MusicPlatform) -> Bool {
        MusicSpiderReference.decode(songID)?[1] == spider.id
    }

    public func resolve(_ songID: String, platform: MusicPlatform,
                        quality: MusicAudioQuality,
                        key: String) async throws -> ResolvedSourceStream {
        guard serves(songID, platform: platform),
              let parts = MusicSpiderReference.decode(songID)
        else { throw SourceError.noResource }
        return try await MusicTimeout.withTimeout(Self.seconds) {
            let episode: MusicSpiderEpisode
            switch parts[0] {
            case "vod":
                let video = try await spider.client.detail(parts[2])
                guard let first = MusicSpiderItems.firstLine(video).first
                else { throw SourceError.noResource }
                episode = first
            case "ep" where parts.count >= 5:
                episode = MusicSpiderEpisode(
                    name: "", address: parts[4], flag: parts[3])
            default:
                throw SourceError.noResource
            }
            return try await spider.client.playback(episode, videoID: parts[2])
        }
    }
}

extension MusicSpiderRegistry {
    /// One provider + one route per marked source, in
    /// document order — the shape the resolver assembly
    /// takes (Yingxia `MusicResolution.swift:418-419`: each
    /// source marked music is a channel of its own in the
    /// play order).
    public func providersAndRoutes()
        -> ([any MusicStreamProvider], [MusicRoutes.Route]) {
        let providers: [any MusicStreamProvider] = all.map {
            MusicSpiderStreamProvider(spider: $0)
        }
        let routes = all.map { MusicRoutes.Route(.spider, $0.providerID) }
        return (providers, routes)
    }
}
