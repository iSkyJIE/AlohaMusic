import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

// MARK: - Cloud drive clients (Yingxia TVCore, ported)
//
// The eight browsable drives' list/link clients and the AList
// client and the WebDAV client, ported from Yingxia
// `Sources/TVCore/*Files.swift`, `WebDAV.swift` and
// `AList.swift` (line ranges per section below), renamed
// `Aloha*`. Adaptations, stated once:
// - `CloudFile`/`CloudFilesError`/`CloudStreams.Source` are
//   `AlohaDriveFile`/`AlohaDriveError`/`AlohaDriveLink`
//   (`AlohaDriveCore.swift`); `TVError` maps onto the same error.
// - `L10n.text` becomes the plain English string (the core has
//   no localization, as `MusicServers.swift`); the UI localizes
//   its own copy. Drive names stay English here.
// - `Diagnostics` lines are dropped (Aloha core has no such log
//   on this path).
// - Video transcoding (`stream(...)`: Quark/UC transcoded copy,
//   Baidu HLS copy, `CloudStreams` registration) and share-link
//   saving are NOT ported: Aloha has no film player, audio plays
//   the original file (`original`/`link`). Search is dropped
//   with them except where a client keeps it inline.
// - CryptoKit digests become Aloha's pure-Swift `MD5` and
//   `AlohaDriveSHA1` (Linux core build; see AlohaDriveCore).


// MARK: - Quark/UC (QuarkFiles.swift:6-64,85-93,114,209-237 + CookieJar 240-266; stream/transcoded/share dropped, see header)

actor AlohaQuarkFiles {
    enum Service { case quark, uc }
    static let quark = AlohaQuarkFiles(.quark)
    static let uc = AlohaQuarkFiles(.uc)
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"

    let service: Service
    private let session: URLSession
    private let account: @Sendable () -> String
    /// The saved cookie the jar was built from; signing in again starts a new jar.
    private var signedIn = ""
    private var jar = AlohaCookieJar()

    init(_ service: Service, session: URLSession? = nil, account: (@Sendable () -> String)? = nil) {
        self.service = service
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
        self.account = account ?? {
            let accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
            return service == .quark ? accounts.quarkCookie : accounts.ucCookie
        }
    }

    private var name: String { service == .quark ? "Quark" : "UC" }
    private var api: String { service == .quark ? "https://drive-pc.quark.cn/1/clouddrive" : "https://pc-api.uc.cn/1/clouddrive" }
    private var query: String { service == .quark ? "pr=ucpro&fr=pc&uc_param_str=" : "pr=UCBrowser&fr=pc&uc_param_str=" }
    private var referer: String { service == .quark ? "https://pan.quark.cn/" : "https://drive.uc.cn/" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = []
        for page in 1...50 {
            let answer = try await call("/file/sort?\(query)&pdir_fid=\(folder)&_page=\(page)&_size=100&_fetch_total=1&_fetch_sub_dirs=0&_sort=file_type:asc,file_name:asc")
            let items = ((answer["data"] as? [String: Any])?["list"] as? [[String: Any]]) ?? []
            files += items.compactMap(Self.file)
            let total = ((answer["metadata"] as? [String: Any])?["_total"] as? Int) ?? files.count
            if items.isEmpty || files.count >= total { break }
        }
        return files
    }

    /// Files and folders anywhere in the drive whose names hold `keywords`, newest first.
    func search(_ keywords: String, page: Int, size: Int) async throws -> (files: [AlohaDriveFile], total: Int) {
        let words = keywords.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?#"))) ?? keywords
        let answer = try await call("/file/search?\(query)&q=\(words)&_page=\(page)&_size=\(size)&_fetch_total=1&_sort=file_type:desc,updated_at:desc")
        let files = (((answer["data"] as? [String: Any])?["list"] as? [[String: Any]]) ?? []).compactMap(Self.file)
        return (files, ((answer["metadata"] as? [String: Any])?["_total"] as? NSNumber)?.intValue ?? files.count)
    }

    static func file(_ item: [String: Any]) -> AlohaDriveFile? {
        guard let id = item["fid"] as? String, let name = item["file_name"] as? String else { return nil }
        let updated = (item["updated_at"] as? NSNumber)?.doubleValue
        return AlohaDriveFile(id: id, name: name, isFolder: item["dir"] as? Bool ?? false, size: (item["size"] as? NSNumber)?.int64Value ?? 0,
                         modified: updated.map { Date(timeIntervalSince1970: $0 / 1000) })
    }


    func original(_ id: String, name: String) async throws -> AlohaDriveLink {
        let answer = try await call("/file/download?\(query)", body: ["fids": [id]])
        guard let item = (answer["data"] as? [[String: Any]])?.first, let address = item["download_url"] as? String,
              let url = URL(string: address), let size = (item["size"] as? NSNumber)?.intValue, size > 0 else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", name))
        }
        return AlohaDriveLink(url: url, headers: cdnHeaders, length: size, name: name)
    }


    private var cdnHeaders: [String: String] { ["Cookie": jar.header, "User-Agent": Self.userAgent, "Referer": referer] }

    private func call(_ path: String, body: [String: Any]? = nil, signed: Bool = true) async throws -> [String: Any] {
        if signed {
            let saved = account().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !saved.isEmpty else { throw AlohaDriveError.signInRequired(name) }
            if saved != signedIn { signedIn = saved; jar = AlohaCookieJar(saved) }
        }
        var request = URLRequest(url: URL(string: api + path)!)
        if signed { request.setValue(jar.header, forHTTPHeaderField: "Cookie") }
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        if signed, let http = response as? HTTPURLResponse { jar.update(http) }
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (answer["code"] as? Int) == 0, (200..<300).contains(status) { return answer }
        let message = answer["message"] as? String ?? ""
        if status == 401 || (answer["code"] as? Int) == 31001 || message.lowercased().contains("login") {
            throw AlohaDriveError.signInRequired(name)
        }
        if !message.isEmpty { throw AlohaDriveError.message(String(format: "%@ says: %@", name, message)) }
        throw AlohaDriveError.http(status)
    }
}

/// Cookies as one `Cookie` header, kept up to date with what responses set.
struct AlohaCookieJar: Sendable {
    private var names: [String] = []
    private var values: [String: String] = [:]
    init(_ header: String = "") {
        for part in header.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, !pair[0].isEmpty { set(pair[0], pair[1]) }
        }
    }
    var header: String { names.map { "\($0)=\(values[$0]!)" }.joined(separator: "; ") }
    subscript(name: String) -> String? { values[name] }
    mutating func set(_ name: String, _ value: String) {
        if values[name] == nil { names.append(name) }
        values[name] = value
    }
    /// The names of the cookies the response set, for diagnostics; one set to nothing ends in `-`.
    @discardableResult mutating func update(_ response: HTTPURLResponse) -> [String] {
        guard let url = response.url else { return [] }
        var fields: [String: String] = [:]
        for (key, value) in response.allHeaderFields { if let key = key as? String, let value = value as? String { fields[key] = value } }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        for cookie in cookies { set(cookie.name, cookie.value) }
        return cookies.map { $0.value.isEmpty || $0.value == "deleted" ? $0.name + "-" : $0.name }
    }
    /// The names of the cookies held, without their values.
    var cookieNames: [String] { names }
}

// MARK: - Baidu (BaiduFiles.swift:10-88,180-316,557-563; stream/HLS copy/share dropped)

actor AlohaBaiduFiles {
    static let shared = AlohaBaiduFiles()
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
    /// The User-Agent Baidu's download links are handed to (its own clients'; as AList/OpenList send).
    static let downloadAgent = "pan.baidu.com"
    static let api = "https://pan.baidu.com/api"
    /// The web app's id, which every web API call names.
    static let appID = "250528"
    /// Files per listing request; the web page asks for 100 at a time, the API serves up to 1,000.
    static let pageSize = 1000
    /// The qualities of the drive's HLS copy, best first; an account gets those its membership allows.
    static let qualities = ["M3U8_AUTO_1080", "M3U8_AUTO_720", "M3U8_AUTO_480"]
    /// The longest an account without a membership is asked to wait before the copy plays (`adTime`).
    static let longestWait = 30
    /// How long an account's membership is trusted before it's asked again.
    static let membershipLifetime: TimeInterval = 3600
    /// Upper bound on the redirects `send` follows itself, before URLSession's own -1007 would fire.
    static let redirectLimit = 8

    private let session: URLSession
    private let account: @Sendable () -> String
    private let wait: @Sendable (Int) async throws -> Void
    /// The saved cookie the jar was built from; signing in again starts a new jar.
    private var signedIn = ""
    private var jar = AlohaCookieJar()
    /// Whether the sign-in it was asked for is an SVIP, and when it was asked.
    private var membership: (cookie: String, svip: Bool, asked: Date)?
    /// The names of the cookies the last request carried and of those its answer set, for the diagnostic line of a
    /// request Baidu answered as not signed in (#5520). Names only.
    private var lastCookies: (sent: [String], set: [String]) = ([], [])

    init(session: URLSession? = nil, account: (@Sendable () -> String)? = nil,
         wait: (@Sendable (Int) async throws -> Void)? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            // send() follows redirects itself: it has to fold each hop's Set-Cookie into the jar
            // before the next request, and stop a /s/<code> <> /share/init loop before URLSession's
            // own limit turns it into NSURLErrorHTTPTooManyRedirects (-1007).
            return URLSession(configuration: configuration, delegate: AlohaBaiduNoRedirect(), delegateQueue: nil)
        }()
        self.account = account ?? { ((try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()).baiduCookie ?? "" }
        self.wait = wait ?? { try await Task.sleep(for: .seconds($0)) }
    }

    private var name: String { "Baidu Netdisk" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = []
        for page in 1...50 {
            let answer = try await json("/list", [("dir", folder), ("order", "name"), ("desc", "0"), ("showempty", "0"),
                                                  ("page", "\(page)"), ("num", "\(Self.pageSize)")])
            let items = answer["list"] as? [[String: Any]] ?? []
            files += items.compactMap(Self.file)
            if items.count < Self.pageSize { break }
        }
        return files
    }

    /// Files and folders anywhere in the drive whose names hold `keywords`. Baidu says only whether more follow.
    func search(_ keywords: String, page: Int, size: Int) async throws -> (files: [AlohaDriveFile], total: Int) {
        let answer = try await json("/search", [("key", keywords), ("dir", "/"), ("recursion", "1"), ("page", "\(page)"), ("num", "\(size)")])
        let files = (answer["list"] as? [[String: Any]] ?? []).compactMap(Self.file)
        let more = Self.number(answer["has_more"]) == 1
        return (files, (page - 1) * size + files.count + (more ? 1 : 0))
    }

    /// A listing row: `server_filename`, `path`, `isdir`, `size` and `server_mtime` (seconds).
    static func file(_ item: [String: Any]) -> AlohaDriveFile? {
        guard let path = item["path"] as? String, !path.isEmpty else { return nil }
        let name = (item["server_filename"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (path as NSString).lastPathComponent
        guard !name.isEmpty else { return nil }
        let modified = (number(item["server_mtime"]) ?? number(item["local_mtime"])).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let folder = number(item["isdir"]) == 1
        return AlohaDriveFile(id: path, name: name, isFolder: folder, size: folder ? 0 : number(item["size"]) ?? 0, modified: modified)
    }

    /// A video plays as the drive's HLS copy when it has one; otherwise, and for songs, the original file. An SVIP

    func original(_ path: String, name: String) async throws -> AlohaDriveLink {
        let target = String(decoding: try JSONSerialization.data(withJSONObject: [path], options: [.withoutEscapingSlashes]), as: UTF8.self)
        let answer = try await json("/filemetas", [("target", target), ("dlink", "1"), ("origin", "dlna")], web: "5")
        guard let item = (answer["info"] as? [[String: Any]])?.first, let address = item["dlink"] as? String,
              let url = URL(string: address), let size = Self.number(item["size"]), size > 0 else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", self.name))
        }
        return AlohaDriveLink(url: url, headers: ["Cookie": jar.header, "User-Agent": Self.downloadAgent], length: Int(size), name: name)
    }

    static func isPlaylist(_ data: Data) -> Bool {
        String(decoding: data.prefix(64), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U")
    }

    /// -6 is "not signed in"; 9019 "need verify" and 31045 "access token invalid" mean the login stopped working.
    static func signedOut(_ code: Int64) -> Bool { code == -6 || code == 9019 || code == 31045 }

    static func failure(_ code: Int64, message: String?, drive: String, status: Int) -> Error {
        switch code {
        // The file is gone, or isn't a video Baidu can make a copy of.
        case -9, 31066: AlohaDriveError.message(String(format: "%@ says: %@", drive, "This file no longer exists."))
        // A copy is still being made.
        case 31341, 31346: AlohaDriveError.message(String(format: "%@ hasn't prepared a version of this video that Apple devices can play.", drive))
        default:
            if let message, !message.isEmpty { AlohaDriveError.message(String(format: "%@ says: %@", drive, message)) }
            else if (200..<300).contains(status) { AlohaDriveError.message(String(format: "%@ hasn't prepared a version of this video that Apple devices can play.", drive)) }
            else { AlohaDriveError.http(status) }
        }
    }

    /// The API and its CDN want the account's cookies, a browser's User-Agent and the drive's page as referrer.
    private var headers: [String: String] { ["Cookie": jar.header, "User-Agent": Self.userAgent, "Referer": "https://pan.baidu.com/disk/home"] }

    /// `path` of the web API with `query` and the parameters every call of the web app carries.
    private func address(_ path: String, _ query: [(String, String)], web: String = "1") -> URL {
        let all = query + [("app_id", Self.appID), ("channel", "chunlei"), ("clienttype", "0"), ("web", web)]
        // Paths may hold `+`, `&` and `=`, which a query keeps only percent-encoded.
        let kept = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))
        let encoded = all.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: kept) ?? $0.1)" }.joined(separator: "&")
        return URL(string: Self.api + path + "?" + encoded)!
    }

    private func fetch(_ url: URL) async throws -> (Data, Int) {
        let (data, response) = try await send(url)
        return (data, response.statusCode)
    }

    /// A request with the account's cookies and a caller-chosen method, body and headers. Sharing links need
    /// a few calls the drive's own pages make (`/share/verify`, `/share/list`, `/share/transfer`) with their
    /// own referrer and form bodies; unlike `fetch`, this returns the response so a share page's final URL
    /// (after its redirect to `/share/init`) can be read for the `surl`.
    ///
    /// Redirects are followed here rather than by URLSession: a share page's 302 sets the permission
    /// cookies (BAIDUID/BDCLND) that the very next hop needs, so the jar must be updated *between*
    /// hops and the next request rebuilt with it. Left to URLSession, those Set-Cookie headers are
    /// never seen by the jar — the session has `httpShouldSetCookies = false` — and Baidu keeps
    /// bouncing `/s/<code>` <> `/share/init` until the session gives up with -1007 (#2811 follow-up).
    private func send(_ url: URL, method: String = "GET", body: String? = nil,
                      referer: String? = nil, extraHeaders: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        let saved = account().trimmingCharacters(in: .whitespacesAndNewlines)
        guard saved.contains("BDUSS") else { throw AlohaDriveError.signInRequired(name) }
        if saved != signedIn { signedIn = saved; jar = AlohaCookieJar(saved) }
        var fields = headers
        if let referer = referer { fields["Referer"] = referer }
        for (key, value) in extraHeaders { fields[key] = value }

        // Build every hop from the current jar, so a cookie set by the previous hop is carried.
        func build(_ target: URL, _ httpMethod: String, _ httpBody: String?, _ cookie: String) -> URLRequest {
            var value = URLRequest(url: target)
            value.httpMethod = httpMethod
            for (field, header) in fields { value.setValue(field == "Cookie" ? cookie : header, forHTTPHeaderField: field) }
            if let httpBody {
                value.httpBody = httpBody.data(using: .utf8)
                value.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            }
            return value
        }

        var request = build(url, method, body, jar.header)
        var visited = Set([url.absoluteString])
        for _ in 0..<Self.redirectLimit {
            let sent = jar.cookieNames
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse ?? HTTPURLResponse(url: url, statusCode: 0, httpVersion: nil, headerFields: nil)!
            lastCookies = (sent, jar.update(http))
            guard (300..<400).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let next = URL(string: location, relativeTo: http.url ?? request.url) else {
                return (data, http)
            }
            // A hop back to a URL already visited is a loop, not a redirect worth following.
            guard visited.insert(next.absoluteString).inserted else {
                return (data, http)
            }
            // 302/303 turn a POST into a GET (the drive's verify/transfer pages do this).
            let nextMethod = http.statusCode == 302 || http.statusCode == 303 ? "GET" : method
            request = build(next, nextMethod, nextMethod == "GET" ? nil : body, jar.header)
        }
        throw AlohaDriveError.http(302)
    }

    private func json(_ path: String, _ query: [(String, String)], web: String = "1") async throws -> [String: Any] {
        do { return try await answer(path, query, web: web) } catch AlohaDriveError.signInRequired(let drive) {
            guard startOver() else { throw AlohaDriveError.signInRequired(drive) }
            return try await answer(path, query, web: web)
        }
    }

    /// Starts again from the saved sign-in, as relaunching the app does, when the cookies Baidu set during this run
    /// are what it now turns down: after a few minutes in the background the drive answered "not signed in" (-6)
    /// until the app was restarted (#3200). False when there was nothing but the saved sign-in to drop.
    private func startOver() -> Bool {
        let saved = AlohaCookieJar(signedIn)
        guard !signedIn.isEmpty, saved.header != jar.header else { return false }
        jar = saved
        return true
    }

    private func answer(_ path: String, _ query: [(String, String)], web: String) async throws -> [String: Any] {
        let (data, status) = try await fetch(address(path, query, web: web))
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = Self.number(answer["errno"]) ?? -1
        if code == 0, (200..<300).contains(status) { return answer }
        let message = answer["errmsg"] as? String ?? answer["show_msg"] as? String
        if status == 401 || (status == 403 && code == -1) || Self.signedOut(code) { throw AlohaDriveError.signInRequired(name) }
        throw Self.failure(code, message: message, drive: name, status: status)
    }

    /// Baidu sends numbers as JSON numbers or as text.
    static func number(_ value: Any?) -> Int64? {
        if let value = value as? NSNumber { return value.int64Value }
        return (value as? String).flatMap { Int64($0) }
    }
}

final class AlohaBaiduNoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// MARK: - 115 (Pan115Files.swift:7-64,72-216; stream dropped)

actor AlohaPan115Files {
    static let shared = AlohaPan115Files()
    /// 115's own browser. A download link opens only with the User-Agent that asked for it.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 115Browser/27.0.5.7"
    /// Files per listing request; 115 serves at most 1,150.
    static let pageSize = 1000

    private let session: URLSession
    private let account: @Sendable () -> String
    /// The saved cookie the jar was built from; signing in again starts a new jar.
    private var signedIn = ""
    private var jar = AlohaCookieJar()

    init(session: URLSession? = nil, account: (@Sendable () -> String)? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
        self.account = account ?? { ((try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()).pan115Cookie ?? "" }
    }

    private var name: String { "115 Cloud" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = [], offset = 0
        for _ in 0..<50 {
            let answer = try await call(URL(string: "https://webapi.115.com/files?aid=1&cid=\(folder)&o=user_ptime&asc=1&offset=\(offset)&show_dir=1&limit=\(Self.pageSize)&snap=0&natsort=0&record_open_time=1&format=json&fc_mix=0")!)
            let items = answer["data"] as? [[String: Any]] ?? []
            files += items.compactMap(Self.file)
            offset += items.count
            if items.isEmpty || offset >= Self.number(answer["count"]).map(Int.init) ?? offset { break }
        }
        return files
    }

    /// Files and folders anywhere in the drive whose names hold `keywords`.
    func search(_ keywords: String, page: Int, size: Int) async throws -> (files: [AlohaDriveFile], total: Int) {
        let words = keywords.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?#"))) ?? keywords
        let answer = try await call(URL(string: "https://webapi.115.com/files/search?aid=1&cid=0&search_value=\(words)&offset=\((page - 1) * size)&limit=\(size)&format=json")!)
        let files = (answer["data"] as? [[String: Any]] ?? []).compactMap(Self.file)
        return (files, Self.number(answer["count"]).map(Int.init) ?? files.count)
    }

    /// A listing row. Files carry `fid` and the pick code `pc`; folders only their own `cid` (and a pick code of their own).
    static func file(_ item: [String: Any]) -> AlohaDriveFile? {
        guard let name = item["n"] as? String, !name.isEmpty else { return nil }
        // `te` is when it last changed; a file's `t` is the same as "2024-05-01 20:15" in China's time.
        let modified = (number(item["te"]) ?? number(item["t"])).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        if text(item["fid"]) != nil {
            guard let pickCode = text(item["pc"]) else { return nil }
            return AlohaDriveFile(id: pickCode, name: name, isFolder: false, size: number(item["s"]) ?? 0, modified: modified)
        }
        guard let folder = text(item["cid"]) else { return nil }
        return AlohaDriveFile(id: folder, name: name, isFolder: true, modified: modified)
    }


    func link(_ pickCode: String, name: String) async throws -> AlohaDriveLink {
        let key = AlohaM115.key()
        let request = try JSONSerialization.data(withJSONObject: ["pickcode": pickCode])
        let answer = try await call(URL(string: "https://proapi.115.com/app/chrome/downurl?t=\(Int(Date().timeIntervalSince1970))")!,
                                    form: ["data": try AlohaM115.encode(request, key: key)])
        guard let encoded = answer["data"] as? String, let decoded = try? AlohaM115.decode(encoded, key: key), let found = Self.download(decoded) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", self.name))
        }
        return AlohaDriveLink(url: found.url, headers: cdnHeaders, length: found.size, name: name)
    }

    /// The link in a decoded answer, `{"<file id>": {"file_size": "…", "url": {"url": "…"}}}`. A file 115 won't
    /// hand over has `"url": false`.
    static func download(_ data: Data) -> (url: URL, size: Int)? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = object.values.first as? [String: Any],
              let address = (info["url"] as? [String: Any])?["url"] as? String,
              let url = URL(string: address) ?? address.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:)),
              let size = number(info["file_size"]), size > 0 else { return nil }
        return (url, Int(size))
    }

    /// The CDN wants the account's cookies, with those the link's answer set, and the User-Agent that asked.
    private var cdnHeaders: [String: String] { ["Cookie": jar.header, "User-Agent": Self.userAgent] }

    private func call(_ url: URL, form: [String: String]? = nil) async throws -> [String: Any] {
        let saved = account().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.isEmpty else { throw AlohaDriveError.signInRequired(name) }
        if saved != signedIn { signedIn = saved; jar = AlohaCookieJar(saved) }
        var request = URLRequest(url: url)
        request.setValue(jar.header, forHTTPHeaderField: "Cookie")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let form {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            request.httpBody = Data(form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
                .joined(separator: "&").utf8)
        }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse { jar.update(http) }
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if answer["state"] as? Bool == true, (200..<300).contains(status) { return answer }
        let message = (answer["error"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? answer["msg"] as? String ?? ""
        let code = Self.number(answer["errno"]) ?? Self.number(answer["errNo"]) ?? -1
        // 99 "请重新登录" and 990001 "登录超时，请重新登录。": the sign-in is missing or has expired.
        if status == 401 || code == 99 || code == 990001 || message.contains("登录") { throw AlohaDriveError.signInRequired(name) }
        if !message.isEmpty { throw AlohaDriveError.message(String(format: "%@ says: %@", name, message)) }
        throw AlohaDriveError.http(status)
    }

    /// 115 sends numbers and ids as JSON numbers or as text.
    static func number(_ value: Any?) -> Int64? {
        if let value = value as? NSNumber { return value.int64Value }
        return (value as? String).flatMap { Int64($0) }
    }
    static func text(_ value: Any?) -> String? {
        let text = (value as? String) ?? (value as? NSNumber)?.stringValue
        return text?.isEmpty == false ? text : nil
    }
}

/// The m115 wrapping around the request and answer of 115's download API (as in deadblue/elevengo, MIT): two
/// XOR layers around a reversal, then RSA with 115's public key in PKCS #1 v1.5 blocks. The answer comes back
/// signed with the private key, so the same public key opens it.
#if canImport(Security)
enum AlohaM115 {
    struct Malformed: Error {}

    static func key() -> [UInt8] { (0..<16).map { _ in UInt8.random(in: .min ... .max) } }

    static func encode(_ input: Data, key: [UInt8], publicKey: SecKey = AlohaM115.publicKey) throws -> String {
        var data = [UInt8](input)
        xor(&data, derive(key, 4))
        data.reverse()
        xor(&data, clientKey)
        let buffer = key + data
        var output = Data()
        // A 1,024-bit key takes 117 bytes per block with PKCS #1 v1.5 padding.
        for start in stride(from: 0, to: buffer.count, by: 117) {
            output += try rsa(publicKey, .rsaEncryptionPKCS1, Data(buffer[start..<min(start + 117, buffer.count)]))
        }
        return output.base64EncodedString()
    }

    static func decode(_ input: String, key: [UInt8], publicKey: SecKey = AlohaM115.publicKey) throws -> Data {
        guard let raw = Data(base64Encoded: input) else { throw Malformed() }
        let bytes = [UInt8](raw)
        var plain: [UInt8] = []
        for start in stride(from: 0, to: bytes.count, by: 128) {
            let slice = bytes[start..<min(start + 128, bytes.count)]
            let block = [UInt8](try rsa(publicKey, .rsaEncryptionRaw, Data(repeating: 0, count: 128 - slice.count) + slice))
            // 00 01 FF … FF 00, then the data.
            let body = block.drop { $0 == 0 }
            if let end = body.dropFirst().firstIndex(of: 0) { plain += body[(end + 1)...] }
        }
        guard plain.count >= 16 else { throw Malformed() }
        var data = Array(plain[16...])
        xor(&data, derive(Array(plain[..<16]), 12))
        data.reverse()
        xor(&data, derive(key, 4))
        return Data(data)
    }

    /// 115's public key, PKCS #1 DER of its 1,024-bit modulus and exponent 65537.
    nonisolated(unsafe) static let publicKey: SecKey = publicKey(der: Data(base64Encoded:
        "MIGJAoGBAIaGmAwPWiTEudQwIM0sInA/8/RQdWUpBYsc+I8JuGAhNkdxmKbiaDFJZZvRIsM1kv21rUeUStHqTTbGsXKq1jOMO7asYidQLQEJk6yWfRrvAPDI4DjeLk07wuw2ivLp8QpvHtpPcmLxNkIMB8MxuHG/E5908wEOPE/lffOvtxaDAgMBAAE=")!)!

    static func publicKey(der: Data) -> SecKey? {
        SecKeyCreateWithData(der as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil)
    }

    /// The raw public-key operation on one block (m^e mod n), which opens a block 115 signed.
    static func rsa(_ key: SecKey, _ algorithm: SecKeyAlgorithm, _ data: Data) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let result = SecKeyCreateEncryptedData(key, algorithm, data as CFData, &error) as Data? else {
            throw error?.takeRetainedValue() ?? Malformed()
        }
        return result
    }

    static func derive(_ seed: [UInt8], _ size: Int) -> [UInt8] {
        (0..<size).map { (seed[$0] &+ table[size * $0]) ^ table[size * (size - $0 - 1)] }
    }

    /// XOR with `key` repeated, restarting it after the first `count % 4` bytes.
    static func xor(_ data: inout [UInt8], _ key: [UInt8]) {
        let head = data.count % 4
        for index in data.indices { data[index] ^= key[(index < head ? index : index - head) % key.count] }
    }

    private static let table: [UInt8] = [
        0xf0, 0xe5, 0x69, 0xae, 0xbf, 0xdc, 0xbf, 0x8a, 0x1a, 0x45, 0xe8, 0xbe, 0x7d, 0xa6, 0x73, 0xb8,
        0xde, 0x8f, 0xe7, 0xc4, 0x45, 0xda, 0x86, 0xc4, 0x9b, 0x64, 0x8b, 0x14, 0x6a, 0xb4, 0xf1, 0xaa,
        0x38, 0x01, 0x35, 0x9e, 0x26, 0x69, 0x2c, 0x86, 0x00, 0x6b, 0x4f, 0xa5, 0x36, 0x34, 0x62, 0xa6,
        0x2a, 0x96, 0x68, 0x18, 0xf2, 0x4a, 0xfd, 0xbd, 0x6b, 0x97, 0x8f, 0x4d, 0x8f, 0x89, 0x13, 0xb7,
        0x6c, 0x8e, 0x93, 0xed, 0x0e, 0x0d, 0x48, 0x3e, 0xd7, 0x2f, 0x88, 0xd8, 0xfe, 0xfe, 0x7e, 0x86,
        0x50, 0x95, 0x4f, 0xd1, 0xeb, 0x83, 0x26, 0x34, 0xdb, 0x66, 0x7b, 0x9c, 0x7e, 0x9d, 0x7a, 0x81,
        0x32, 0xea, 0xb6, 0x33, 0xde, 0x3a, 0xa9, 0x59, 0x34, 0x66, 0x3b, 0xaa, 0xba, 0x81, 0x60, 0x48,
        0xb9, 0xd5, 0x81, 0x9c, 0xf8, 0x6c, 0x84, 0x77, 0xff, 0x54, 0x78, 0x26, 0x5f, 0xbe, 0xe8, 0x1e,
        0x36, 0x9f, 0x34, 0x80, 0x5c, 0x45, 0x2c, 0x9b, 0x76, 0xd5, 0x1b, 0x8f, 0xcc, 0xc3, 0xb8, 0xf5,
    ]
    private static let clientKey: [UInt8] = [0x78, 0x06, 0xad, 0x4c, 0x33, 0x86, 0x5d, 0x18, 0x4c, 0x01, 0x3f, 0x46]
}

#else
/// Linux core build: no Security framework, so 115's RSA wrapping
/// cannot run; listing still works, links throw. iOS has the real
/// implementation above (Pan115Files.swift:139-216).
enum AlohaM115 {
    struct Malformed: Error {}
    static func key() -> [UInt8] { (0..<16).map { _ in UInt8.random(in: .min ... .max) } }
    static func encode(_ input: Data, key: [UInt8]) throws -> String { throw Malformed() }
    static func decode(_ input: String, key: [UInt8]) throws -> Data { throw Malformed() }
}
#endif

// MARK: - Tianyi (TianyiFiles.swift:8-89,97-255; stream dropped)

actor AlohaTianyiFiles {
    static let shared = AlohaTianyiFiles()
    static let api = "https://api.cloud.189.cn"
    /// The TV app's key and the secret its requests are signed with before a session exists.
    static let appKey = "600100885"
    static let appSecret = "fe5734c74c2f96a38157f420b32dc995"
    static let userAgent = "EcloudTV/6.5.5 (PJX110; unknown; home02) Android/35"
    /// Every request names the client it comes from.
    static let client: [(String, String)] = [
        ("clientType", "FAMILY_TV"), ("version", "6.5.5"), ("channelId", "home02"), ("clientSn", "unknown"), ("model", "PJX110"),
        ("osFamily", "Android"), ("osVersion", "35"), ("networkAccessMode", "WIFI"), ("telecomsOperator", "46011"),
    ]
    static let root = "-11"
    static let pageSize = 130

    struct Session: Equatable { let key: String; let secret: String }

    private let session: URLSession
    private let account: @Sendable () -> String
    /// The token the session was made from; signing in again makes a new one.
    private var signedIn = ""
    private var current: Session?

    init(session: URLSession? = nil, account: (@Sendable () -> String)? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
        self.account = account ?? { ((try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()).tianyiToken ?? "" }
    }

    private var name: String { "Tianyi Cloud" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = []
        for page in 1...50 {
            let answer = try await call("/listFiles.action", [
                ("folderId", folder), ("fileType", "0"), ("mediaAttr", "0"), ("iconOption", "5"), ("pageNum", "\(page)"),
                ("pageSize", "\(Self.pageSize)"), ("recursive", "0"), ("orderBy", "filename"), ("descending", "false"),
            ])
            let listed = Self.files(answer)
            files += listed
            if listed.count < Self.pageSize { break }
        }
        return files
    }

    /// Files and folders anywhere in the personal space whose names hold `keywords`. Not every account's answer has
    /// been seen: one that can't be read finds nothing rather than failing the whole search.
    func search(_ keywords: String, page: Int, size: Int) async throws -> (files: [AlohaDriveFile], total: Int) {
        do {
            let answer = try await call("/searchFiles.action", [
                ("folderId", Self.root), ("filename", keywords), ("recursive", "1"), ("fileType", "0"), ("mediaType", "0"),
                ("iconOption", "5"), ("pageNum", "\(page)"), ("pageSize", "\(size)"),
            ])
            let files = Self.files(answer)
            let list = answer["fileListAO"] as? [String: Any] ?? answer
            return (files, Int(Self.number(list["count"]) ?? Int64(files.count)))
        } catch let error as AlohaDriveError {
            throw error
        } catch {
            return ([], 0)
        }
    }

    /// A listing's folders and files: `{"fileListAO": {"count": n, "folderList": […], "fileList": […]}}`. A search
    /// may answer with the two lists at the top.
    static func files(_ answer: [String: Any]) -> [AlohaDriveFile] {
        let list = answer["fileListAO"] as? [String: Any] ?? answer
        let folders = (list["folderList"] as? [[String: Any]] ?? []).compactMap { file($0, isFolder: true) }
        return folders + (list["fileList"] as? [[String: Any]] ?? []).compactMap { file($0, isFolder: false) }
    }

    static func file(_ item: [String: Any], isFolder: Bool) -> AlohaDriveFile? {
        guard let id = text(item["id"]), let name = item["name"] as? String, !name.isEmpty else { return nil }
        let modified = (item["lastOpTime"] as? String).flatMap(date)
        return AlohaDriveFile(id: id, name: name, isFolder: isFolder, size: isFolder ? 0 : number(item["size"]) ?? 0, modified: modified)
    }


    func link(_ id: String, name: String) async throws -> AlohaDriveLink {
        let answer = try await call("/getFileDownloadUrl.action", [("fileId", id), ("dt", "3"), ("flag", "1")])
        guard let address = Self.downloadAddress(answer) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", self.name))
        }
        let headers = ["User-Agent": Self.userAgent]
        let (url, length) = try await AlohaDriveRedirect.resolve(address, headers: headers, session: session)
        return AlohaDriveLink(url: url, headers: headers, length: length, name: name)
    }

    /// `fileDownloadUrl`, written as XML would (`&amp;`) and on plain HTTP; the same address over HTTPS works.
    static func downloadAddress(_ answer: [String: Any]) -> URL? {
        guard var text = answer["fileDownloadUrl"] as? String, !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        if text.hasPrefix("http://") { text = "https://" + text.dropFirst(7) }
        return URL(string: text)
    }

    // MARK: Requests

    private func call(_ path: String, _ query: [(String, String)], retried: Bool = false) async throws -> [String: Any] {
        let session = try await signedInSession()
        let url = Self.address(path, query)
        var request = URLRequest(url: url)
        for (field, value) in Self.sessionHeaders(session, method: "GET", path: path, date: Date()) { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let body = String(decoding: data.prefix(400), as: UTF8.self)
        // An expired session: make a new one from the saved token, once.
        if body.contains("InvalidSessionKey") || body.contains("userSessionBO is null") {
            current = nil
            if !retried { return try await call(path, query, retried: true) }
            throw AlohaDriveError.signInRequired(name)
        }
        if let failure = Self.failure(answer) {
            throw AlohaDriveError.message(String(format: "%@ says: %@", name, failure))
        }
        guard (200..<300).contains(status) else { throw AlohaDriveError.http(status) }
        return answer
    }

    /// The session the saved token opens, made once and kept until it expires.
    private func signedInSession() async throws -> Session {
        let token = account().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AlohaDriveError.signInRequired(name) }
        if token != signedIn { signedIn = token; current = nil }
        if let current { return current }
        let made: Session
        do { made = try await Self.session(for: token, using: session) } catch {
            throw AlohaDriveError.signInRequired(name)
        }
        current = made
        return made
    }

    /// The session key and secret for an access token (`loginFamilyMerge.action`).
    static func session(for token: String, using session: URLSession) async throws -> Session {
        let path = "/family/manage/loginFamilyMerge.action"
        let (data, _) = try await session.data(for: appRequest(path, [("e189AccessToken", token)]))
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let key = answer["sessionKey"] as? String, let secret = answer["sessionSecret"] as? String, !key.isEmpty, !secret.isEmpty else {
            throw AlohaDriveError.message(failure(answer) ?? "no session")
        }
        return Session(key: key, secret: secret)
    }

    /// A request signed with the app's key, before there is a session: the sign-in code and the session itself.
    static func appRequest(_ path: String, _ query: [(String, String)], time: Date = Date()) -> URLRequest {
        var request = URLRequest(url: address(path, query), timeoutInterval: 20)
        let timestamp = String(Int64(time.timeIntervalSince1970 * 1000))
        request.setValue(timestamp, forHTTPHeaderField: "Timestamp")
        request.setValue(UUID().uuidString.lowercased(), forHTTPHeaderField: "X-Request-ID")
        request.setValue(appKey, forHTTPHeaderField: "AppKey")
        request.setValue(signature(appSecret, "AppKey=\(appKey)&Operate=GET&RequestURI=\(path)&Timestamp=\(timestamp)"), forHTTPHeaderField: "AppSignature")
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    static func sessionHeaders(_ session: Session, method: String, path: String, date: Date) -> [String: String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let gmt = formatter.string(from: date)
        return ["Date": gmt, "SessionKey": session.key, "X-Request-ID": UUID().uuidString.lowercased(),
                "Signature": signature(session.secret, "SessionKey=\(session.key)&Operate=\(method)&RequestURI=\(path)&Date=\(gmt)")]
    }

    /// HMAC-SHA1 in upper-case hex.
    static func signature(_ secret: String, _ text: String) -> String {
        AlohaDriveSHA1.hmac(key: Data(secret.utf8), message: Data(text.utf8))
            .map { String(format: "%02X", $0) }.joined()
    }

    static func address(_ path: String, _ query: [(String, String)]) -> URL {
        var components = URLComponents(string: api + path)!
        components.queryItems = (client + query).map { URLQueryItem(name: $0.0, value: $0.1) }
        // `+` would read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    /// What a failed answer says; nil for a success. Answers carry `res_code` (0 or a name), `errorCode` or `code`.
    static func failure(_ answer: [String: Any]) -> String? {
        if let code = answer["res_code"] {
            if (code as? NSNumber)?.intValue == 0 || (code as? String) == "0" || (code as? String)?.isEmpty == true { return nil }
            return (answer["res_message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(code)"
        }
        if let code = answer["errorCode"] as? String, !code.isEmpty { return answer["errorMsg"] as? String ?? code }
        if let code = answer["code"] as? String, !code.isEmpty, code != "SUCCESS" { return answer["msg"] as? String ?? answer["message"] as? String ?? code }
        return nil
    }

    /// "2024-05-01 20:15:00", China time.
    static func date(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)
    }
    static func number(_ value: Any?) -> Int64? {
        if let value = value as? NSNumber { return value.int64Value }
        return (value as? String).flatMap { Int64($0) }
    }
    static func text(_ value: Any?) -> String? {
        let text = (value as? String) ?? (value as? NSNumber)?.stringValue
        return text?.isEmpty == false ? text : nil
    }
}

/// A drive's download link followed to where the bytes are: the address after its redirects and the file's length,
/// from a one-byte range request. A link may instead answer with JSON naming the address (`redirect_url`).
enum AlohaDriveRedirect {
    static func resolve(_ url: URL, headers: [String: String], session: URLSession, hops: Int = 0) async throws -> (URL, Int) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AlohaDriveError.invalidURL }
        if (http.value(forHTTPHeaderField: "Content-Type") ?? "").contains("json"), hops < 2,
           let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let next = ((answer["data"] as? [String: Any])?["redirect_url"] as? String).flatMap(URL.init(string:)) {
            return try await resolve(next, headers: headers, session: session, hops: hops + 1)
        }
        guard (200..<300).contains(http.statusCode) else { throw AlohaDriveError.http(http.statusCode) }
        let final = http.url ?? url
        if let range = http.value(forHTTPHeaderField: "Content-Range"), let total = range.split(separator: "/").last.flatMap({ Int($0) }) {
            return (final, total)
        }
        let length = Int(http.expectedContentLength)
        guard length > 1 else { throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", final.host ?? "")) }
        return (final, length)
    }
}

// MARK: - 123pan (Pan123Files.swift:6-75,82-158; stream dropped)

actor AlohaPan123Files {
    static let shared = AlohaPan123Files()
    static let api = "https://yun.123pan.com/b/api"
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
    static let pageSize = 100

    private let session: URLSession
    private let account: @Sendable () -> String

    init(session: URLSession? = nil, account: (@Sendable () -> String)? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
        self.account = account ?? { ((try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()).pan123Token ?? "" }
    }

    private var name: String { "123pan" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        try await listing(folder: folder, search: "").files
    }

    /// Files and folders anywhere in the drive whose names hold `keywords`.
    func search(_ keywords: String, page: Int, size: Int) async throws -> (files: [AlohaDriveFile], total: Int) {
        try await listing(folder: "0", search: keywords, page: page, pages: 1, limit: size)
    }

    private func listing(folder: String, search: String, page first: Int = 1, pages: Int = 50, limit: Int = AlohaPan123Files.pageSize) async throws -> (files: [AlohaDriveFile], total: Int) {
        var files: [AlohaDriveFile] = [], total = 0
        for page in first..<(first + pages) {
            let answer = try await call("/file/list/new", query: [
                ("driveId", "0"), ("limit", "\(limit)"), ("next", "0"), ("orderBy", "file_id"), ("orderDirection", "desc"),
                ("parentFileId", folder), ("trashed", "false"), ("SearchData", search), ("Page", "\(page)"),
                ("OnlyLookAbnormalFile", "0"), ("event", "homeListFile"), ("operateType", "4"), ("inDirectSpace", "false"),
            ])
            let data = answer["data"] as? [String: Any] ?? [:]
            let items = data["InfoList"] as? [[String: Any]] ?? []
            files += items.compactMap(Self.file)
            total = Int(Self.number(data["Total"]) ?? Int64(files.count))
            if items.isEmpty || (data["Next"] as? String) == "-1" || files.count >= total { break }
        }
        return (files, total)
    }

    /// A listing row: `{"FileId": 1, "FileName": "…", "Type": 0 or 1 (folder), "Size": …, "Etag": "…", "S3KeyFlag": "…",
    /// "UpdateAt": "2024-05-01T20:15:00+08:00"}`.
    static func file(_ item: [String: Any]) -> AlohaDriveFile? {
        guard let id = number(item["FileId"]), let name = item["FileName"] as? String, !name.isEmpty else { return nil }
        let modified = (item["UpdateAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        if number(item["Type"]) == 1 { return AlohaDriveFile(id: "\(id)", name: name, isFolder: true, modified: modified) }
        let size = number(item["Size"]) ?? 0
        let key = FileKey(id: id, etag: item["Etag"] as? String ?? "", flag: item["S3KeyFlag"] as? String ?? "", size: size)
        return AlohaDriveFile(id: key.text, name: name, isFolder: false, size: size, modified: modified)
    }

    /// What a file's download link is asked with, kept in its id as "id~etag~flag~size".
    struct FileKey: Equatable {
        let id: Int64, etag: String, flag: String, size: Int64
        var text: String { "\(id)~\(etag)~\(flag)~\(size)" }
        init(id: Int64, etag: String, flag: String, size: Int64) { self.id = id; self.etag = etag; self.flag = flag; self.size = size }
        init?(_ text: String) {
            let parts = text.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, let id = Int64(parts[0]), let size = Int64(parts[3]) else { return nil }
            self.init(id: id, etag: parts[1], flag: parts[2], size: size)
        }
    }


    func link(_ id: String, name: String) async throws -> AlohaDriveLink {
        guard let key = FileKey(id) else { throw AlohaDriveError.invalidURL }
        let answer = try await call("/file/download_info", body: [
            "driveId": 0, "etag": key.etag, "fileId": key.id, "fileName": name, "s3keyFlag": key.flag, "size": key.size, "type": 0,
        ])
        guard let (address, referer) = Self.download(answer) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", self.name))
        }
        let headers = ["Referer": referer, "User-Agent": Self.userAgent]
        let (url, length) = try await AlohaDriveRedirect.resolve(address, headers: headers, session: session)
        return AlohaDriveLink(url: url, headers: headers, length: length, name: name)
    }

    /// `data.DownloadUrl`. Its `params` query holds the real address in base64; the CDN wants a Referer of the link's own site.
    static func download(_ answer: [String: Any]) -> (URL, String)? {
        guard let text = (answer["data"] as? [String: Any])?["DownloadUrl"] as? String, let link = URL(string: text),
              let scheme = link.scheme, let host = link.host() else { return nil }
        let referer = "\(scheme)://\(host)/"
        if let params = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "params" })?.value,
           let decoded = Data(base64Encoded: params).map({ String(decoding: $0, as: UTF8.self) }), let inner = URL(string: decoded), inner.scheme != nil {
            return (inner, referer)
        }
        return (link, referer)
    }

    // MARK: Requests

    private func call(_ path: String, query: [(String, String)] = [], body: [String: Any]? = nil) async throws -> [String: Any] {
        let token = account().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AlohaDriveError.signInRequired(name) }
        var components = URLComponents(string: Self.api + path)!
        let sign = Self.sign(path: components.path, time: Date(), random: Int.random(in: 0..<10_000_000))
        components.queryItems = (query + [sign]).map { URLQueryItem(name: $0.0, value: $0.1) }
        var request = URLRequest(url: components.url!)
        for (field, value) in Self.headers(token: token) { request.setValue(value, forHTTPHeaderField: field) }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = Self.number(answer["code"]) ?? -1
        if code == 0, (200..<300).contains(status) { return answer }
        let message = answer["message"] as? String ?? ""
        // 401: the token is missing or has expired (it lasts about 90 days).
        if status == 401 || code == 401 { throw AlohaDriveError.signInRequired(name) }
        if !message.isEmpty { throw AlohaDriveError.message(String(format: "%@ says: %@", name, message)) }
        throw AlohaDriveError.http(status)
    }

    static func headers(token: String) -> [String: String] {
        ["Authorization": "Bearer " + token, "Origin": "https://yun.123pan.com", "Referer": "https://yun.123pan.com/",
         "User-Agent": userAgent, "platform": "web", "app-version": "3"]
    }

    /// The sign every web request carries: a query item named after the CRC-32 of the time in China (yyyyMMddHHmm, its
    /// digits swapped for letters), whose value is the time, a random number and the CRC-32 of both with the path.
    static func sign(path: String, time: Date, random: Int) -> (String, String) {
        let letters = Array("adefghlmyijnopkqrstubcvwsz")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyyMMddHHmm"
        let mapped = String(formatter.string(from: time).compactMap { $0.wholeNumberValue.map { letters[$0] } })
        let timeSign = String(AlohaDriveCRC32.crc32(Data(mapped.utf8)))
        let timestamp = Int64(time.timeIntervalSince1970)
        let data = "\(timestamp)|\(random)|\(path)|web|3|\(timeSign)"
        return (timeSign, "\(timestamp)-\(random)-\(AlohaDriveCRC32.crc32(Data(data.utf8)))")
    }

    static func number(_ value: Any?) -> Int64? {
        if let value = value as? NSNumber { return value.int64Value }
        return (value as? String).flatMap { Int64($0) }
    }
}

// MARK: - Guangya (GuangyaFiles.swift:6-68,76-185; stream dropped)

actor AlohaGuangyaFiles {
    static let shared = AlohaGuangyaFiles()
    static let api = "https://api.guangyapan.com"
    static let accountAPI = "https://account.guangyapan.com"
    /// The web page's client, which also signs in TVs and other devices with a code its app approves.
    static let clientID = "aMe-8VSlkrbQXpUR"
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36"
    /// The web page. Its download links serve only requests that come from it, as its API does.
    static let referer = "https://www.guangyapan.com/"
    /// Files per listing request.
    static let pageSize = 100

    private let session: URLSession
    private let load: @Sendable () -> AlohaGuangyaAccount?
    /// Saves refreshed tokens in place of the sign-in whose refresh token is given.
    private let store: @Sendable (_ replacing: String, _ account: AlohaGuangyaAccount) -> Void

    init(session: URLSession? = nil, load: (@Sendable () -> AlohaGuangyaAccount?)? = nil,
         store: (@Sendable (_ replacing: String, _ account: AlohaGuangyaAccount) -> Void)? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
        self.load = load ?? { ((try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()).guangya }
        self.store = store ?? { replacing, account in
            var accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
            // A sign-out or a new sign-in since the refresh began wins.
            guard accounts.guangya?.refreshToken == replacing else { return }
            accounts.guangya = account
            try? accounts.save()
        }
    }

    private var name: String { "Guangya Cloud" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = []
        for page in 0..<100 {
            let answer = try await call("/nd.bizuserres.s/v1/file/get_file_list", [
                "parentId": Self.parent(folder), "page": page, "pageSize": Self.pageSize, "orderBy": 3, "sortType": 1,
            ])
            let data = answer["data"] as? [String: Any]
            let items = data?["list"] as? [[String: Any]] ?? []
            files += items.compactMap(Self.file)
            let total = AlohaPan115Files.number(data?["total"]).map(Int.init) ?? 0
            if items.count < Self.pageSize || (total > 0 && files.count >= total) { break }
        }
        return files
    }

    /// The top folder is "0" in Cloud Files and has no id here.
    static func parent(_ folder: String) -> String { folder == "0" ? "" : folder }

    /// A listing row: `fileId`, `fileName`, `fileSize`, `resType` (2 is a folder) and `utime` in seconds.
    static func file(_ item: [String: Any]) -> AlohaDriveFile? {
        guard let id = AlohaPan115Files.text(item["fileId"]), let name = item["fileName"] as? String, !name.isEmpty else { return nil }
        let modified = (AlohaPan115Files.number(item["utime"]) ?? AlohaPan115Files.number(item["ctime"])).flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
        let folder = AlohaPan115Files.number(item["resType"]) == 2
        return AlohaDriveFile(id: id, name: name, isFolder: folder, size: folder ? 0 : AlohaPan115Files.number(item["fileSize"]) ?? 0, modified: modified)
    }


    func link(_ id: String, name: String) async throws -> AlohaDriveLink {
        let answer = try await call("/nd.bizuserres.s/v1/get_res_download_url", ["fileId": id])
        let data = answer["data"] as? [String: Any]
        guard let address = [data?["signedURL"], data?["downloadUrl"]].compactMap({ $0 as? String }).first(where: { !$0.isEmpty }),
              let url = URL(string: address) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", self.name))
        }
        let headers = ["User-Agent": Self.userAgent, "Referer": Self.referer]
        return AlohaDriveLink(url: url, headers: headers, length: try await length(url, headers: headers), name: name)
    }

    /// The file's length, from the link's answer to its first byte: the listing that had it isn't at hand here.
    private func length(_ url: URL, headers: [String: String]) async throws -> Int {
        var request = URLRequest(url: url, timeoutInterval: 20)
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AlohaDriveError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        if let total = Self.total(http.value(forHTTPHeaderField: "Content-Range")) { return total }
        // A link that ignores the range sends the whole file; its length is the file's.
        guard http.statusCode == 200, http.expectedContentLength > 0 else { throw AlohaDriveError.http(http.statusCode) }
        return Int(http.expectedContentLength)
    }

    /// The total in `Content-Range: bytes 0-0/12345`.
    static func total(_ range: String?) -> Int? {
        (range?.split(separator: "/").last).flatMap { Int($0) }
    }

    /// One API request, with the saved access token; one the drive turns down is refreshed once and the request sent again.
    private func call(_ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard var account = load(), !account.refreshToken.isEmpty else { throw AlohaDriveError.signInRequired(name) }
        if account.accessToken.isEmpty { account = try await refresh(account) }
        var (answer, status) = try await send(path, body, account)
        if Self.rejected(answer, status: status) {
            account = try await refresh(account)
            (answer, status) = try await send(path, body, account)
        }
        if (200..<300).contains(status), Self.succeeded(answer) { return answer }
        let message = answer["msg"] as? String ?? ""
        if Self.rejected(answer, status: status) { throw AlohaDriveError.signInRequired(name) }
        if !message.isEmpty { throw AlohaDriveError.message(String(format: "%@ says: %@", name, message)) }
        throw AlohaDriveError.http(status)
    }

    private func send(_ path: String, _ body: [String: Any], _ account: AlohaGuangyaAccount) async throws -> ([String: Any], Int) {
        var request = Self.request(URL(string: Self.api + path)!, body: body)
        request.setValue("Bearer " + account.accessToken, forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:], (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// The drive answers `{"code": 0, "msg": "success", "data": …}`; a failure has another code and its reason.
    static func succeeded(_ answer: [String: Any]) -> Bool {
        let code = AlohaPan115Files.number(answer["code"]) ?? 0
        let message = (answer["msg"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        return code == 0 && (message.isEmpty || message.lowercased() == "success")
    }

    /// A missing or expired token: HTTP 401 or 403, or code 117 "无效token".
    static func rejected(_ answer: [String: Any], status: Int) -> Bool {
        status == 401 || status == 403 || AlohaPan115Files.number(answer["code"]) == 117
    }

    /// New tokens for the saved refresh token, saved for the next request.
    private func refresh(_ account: AlohaGuangyaAccount) async throws -> AlohaGuangyaAccount {
        let answer: [String: Any]
        do { answer = try await Self.token(session: session, ["grant_type": "refresh_token", "refresh_token": account.refreshToken]) }
        catch let failure as AlohaGuangyaTokenError {
            throw AlohaDriveError.signInRequired(name)
        }
        guard let access = answer["access_token"] as? String, !access.isEmpty else { throw AlohaDriveError.signInRequired(name) }
        let refreshed = AlohaGuangyaAccount(accessToken: access, refreshToken: (answer["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? account.refreshToken)
        store(account.refreshToken, refreshed)
        return refreshed
    }

    /// The account service's token endpoint (OAuth 2): the answer, or its `error` ("authorization_pending" while a
    /// sign-in code waits).
    static func token(session: URLSession = .shared, _ fields: [String: String]) async throws -> [String: Any] {
        let request = request(URL(string: accountAPI + "/v1/auth/token")!, body: fields.merging(["client_id": clientID]) { $1 })
        let (data, _) = try await session.data(for: request)
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let access = answer["access_token"] as? String, !access.isEmpty { return answer }
        throw AlohaGuangyaTokenError(code: answer["error"] as? String ?? "")
    }

    static func request(_ url: URL, body: [String: Any]) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }
}

struct AlohaGuangyaTokenError: Error { let code: String }

/// A Guangya sign-in: the account service's tokens. The access token lasts a while; the refresh token gets new ones.
public struct AlohaGuangyaAccount: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public init(accessToken: String, refreshToken: String) { self.accessToken = accessToken; self.refreshToken = refreshToken }
}

// MARK: - Yun139 (Yun139Files.swift:8-63,70-86 + Yun139Requests.swift:4-125; stream dropped)

actor AlohaYun139Files {
    static let shared = AlohaYun139Files()
    static let root = "/"
    static let routeURL = "https://user-njs.yun.139.com/user/route/qryRoutePolicy"
    static let refreshURL = "https://aas.caiyun.feixin.10086.cn:443/tellin/authTokenRefresh.do"
    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    let session: URLSession
    let account: @Sendable () -> String
    let save: @Sendable (String) -> Void
    /// The personal-cloud host the route service named for the account.
    var host: (account: String, url: String)?

    init(session: URLSession? = nil, account: (@Sendable () -> String)? = nil, save: (@Sendable (String) -> Void)? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
        self.account = account ?? { ((try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()).yun139Authorization ?? "" }
        self.save = save ?? { text in
            var accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
            accounts.yun139Authorization = text
            try? accounts.save()
        }
    }

    var name: String { "China Mobile Cloud" }

    func list(_ folder: String) async throws -> [AlohaDriveFile] {
        var files: [AlohaDriveFile] = [], cursor = ""
        for _ in 0..<50 {
            let answer = try await call("/file/list", body: [
                "imageThumbnailStyleList": ["Small", "Large"], "orderBy": "updated_at", "orderDirection": "DESC",
                "pageInfo": ["pageCursor": cursor, "pageSize": 100], "parentFileId": folder,
            ])
            let data = answer["data"] as? [String: Any] ?? [:]
            files += (data["items"] as? [[String: Any]] ?? []).compactMap(Self.file)
            cursor = data["nextPageCursor"] as? String ?? ""
            if cursor.isEmpty { break }
        }
        return files
    }

    /// A listing row: `{"fileId": "…", "name": "…", "type": "folder" or "file", "size": …, "updatedAt": "2024-05-01T20:15:00.123+08:00"}`.
    static func file(_ item: [String: Any]) -> AlohaDriveFile? {
        guard let id = item["fileId"] as? String, !id.isEmpty, let name = item["name"] as? String, !name.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let modified = (item["updatedAt"] as? String).flatMap { formatter.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
        if item["type"] as? String == "folder" { return AlohaDriveFile(id: id, name: name, isFolder: true, modified: modified) }
        let size = (item["size"] as? NSNumber)?.int64Value ?? 0
        return AlohaDriveFile(id: id, name: name, isFolder: false, size: size, modified: modified)
    }


    func link(_ id: String, name: String) async throws -> AlohaDriveLink {
        let answer = try await call("/file/getDownloadUrl", body: ["fileId": id])
        guard let address = Self.download(answer) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", self.name))
        }
        let headers = ["User-Agent": Self.userAgent]
        let (url, length) = try await AlohaDriveRedirect.resolve(address, headers: headers, session: session)
        return AlohaDriveLink(url: url, headers: headers, length: length, name: name)
    }

    /// `data.cdnUrl` when `data.cdnSwitch` is on, else `data.url`.
    static func download(_ answer: [String: Any]) -> URL? {
        let data = answer["data"] as? [String: Any] ?? [:]
        if (data["cdnSwitch"] as? Bool) == true, let text = data["cdnUrl"] as? String, let url = URL(string: text), url.scheme != nil { return url }
        return (data["url"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == nil ? nil : $0 }
    }
}

extension AlohaYun139Files {
    /// The sign-in: base64 of "pc:<account>:<token>", the token's fourth "|" part being when it expires (ms). The web page's
    /// cookie holds it as "Basic …", maybe percent-encoded.
    struct Authorization: Equatable {
        let text: String, account: String, token: String, expires: Date
        init?(_ raw: String) {
            var value = (raw.removingPercentEncoding ?? raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if value.lowercased().hasPrefix("basic ") { value = String(value.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
            guard let data = Data(base64Encoded: value) else { return nil }
            let parts = String(decoding: data, as: UTF8.self).split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, !parts[1].isEmpty else { return nil }
            let fields = parts[2].split(separator: "|", omittingEmptySubsequences: false)
            guard fields.count >= 4, let milliseconds = Double(fields[3]) else { return nil }
            text = value; account = parts[1]; token = parts[2]; expires = Date(timeIntervalSince1970: milliseconds / 1000)
        }
        /// The same sign-in with the token a refresh gave.
        func renewed(_ token: String) -> Authorization? { Authorization(Data("pc:\(account):\(token)".utf8).base64EncodedString()) }
    }

    /// The saved sign-in, refreshed first when it has under 15 days left, as the web page does.
    func authorization() async throws -> Authorization {
        guard let current = Authorization(account()) else { throw AlohaDriveError.signInRequired(name) }
        let left = current.expires.timeIntervalSinceNow
        if left <= 0 { throw AlohaDriveError.signInRequired(name) }
        guard left < 15 * 86400 else { return current }
        var request = URLRequest(url: URL(string: Self.refreshURL)!)
        request.httpMethod = "POST"
        request.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("<root><token>\(current.token)</token><account>\(current.account)</account><clienttype>656</clienttype></root>".utf8)
        if let (data, _) = try? await session.data(for: request), let token = Self.refreshed(data), let renewed = current.renewed(token) {
            save(renewed.text)
            return renewed
        }
        return current
    }

    /// The new token in a refresh's answer, `<root><return>0</return><token>…</token>…</root>`.
    static func refreshed(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        func tag(_ name: String) -> String? {
            guard let start = text.range(of: "<\(name)>"), let end = text.range(of: "</\(name)>", range: start.upperBound..<text.endIndex) else { return nil }
            return String(text[start.upperBound..<end.lowerBound])
        }
        guard tag("return") == "0", let token = tag("token"), token.split(separator: "|").count >= 4 else { return nil }
        return token
    }

    /// The account's personal-cloud host: `data.routePolicyList[modName == "personal"].httpsUrl`.
    static func personalHost(_ answer: [String: Any]) -> String? {
        let policies = (answer["data"] as? [String: Any])?["routePolicyList"] as? [[String: Any]] ?? []
        guard let url = policies.first(where: { $0["modName"] as? String == "personal" })?["httpsUrl"] as? String, url.hasPrefix("https://") else { return nil }
        return url.hasSuffix("/") ? String(url.dropLast()) : url
    }

    func call(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        let auth = try await authorization()
        if host?.account != auth.account {
            let route: [String: Any] = ["userInfo": ["userType": 1, "accountType": 1, "accountName": auth.account], "modAddrType": 1]
            guard let url = Self.personalHost(try await post(Self.routeURL, body: route, auth: auth, route: true)) else {
                throw AlohaDriveError.message(String(format: "%@ didn't answer. Try again later.", name))
            }
            host = (auth.account, url)
        }
        return try await post(host!.url + path, body: body, auth: auth, route: false)
    }

    private func post(_ address: String, body: [String: Any], auth: Authorization, route: Bool) async throws -> [String: Any] {
        let payload = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let time = formatter.string(from: Date())
        let random = String((0..<16).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".randomElement()! })
        var request = URLRequest(url: URL(string: address)!)
        request.httpMethod = "POST"
        request.httpBody = payload
        for (field, value) in Self.headers(auth.text, sign: "\(time),\(random),\(Self.sign(String(decoding: payload, as: UTF8.self), time: time, random: random))", route: route) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (answer["success"] as? Bool) == true, (200..<300).contains(status) { return answer }
        let code = answer["code"].map { "\($0)" } ?? ""
        let message = answer["message"] as? String ?? ""
        if status == 401 || status == 403 { throw AlohaDriveError.signInRequired(name) }
        if !message.isEmpty { throw AlohaDriveError.message(String(format: "%@ says: %@", name, message)) }
        throw AlohaDriveError.http(status)
    }

    static func headers(_ authorization: String, sign: String, route: Bool) -> [String: String] {
        var headers = [
            "Accept": "application/json, text/plain, */*", "Content-Type": "application/json;charset=UTF-8",
            "Authorization": "Basic " + authorization, "Mcloud-Channel": "1000101", "Mcloud-Client": "10701", "Mcloud-Sign": sign,
            "Mcloud-Version": "7.14.0", "x-DeviceInfo": "||9|7.14.0|chrome|120.0.0.0|||windows 10||zh-CN|||",
            "x-huawei-channelSrc": "10000034", "x-inner-ntwk": "2", "x-m4c-caller": "PC", "x-m4c-src": "10002", "x-SvcType": "1",
            "User-Agent": userAgent,
        ]
        if route {
            headers.merge(["CMS-DEVICE": "default", "Origin": "https://yun.139.com", "Referer": "https://yun.139.com/w/", "Inner-Hcy-Router-Https": "1"]) { $1 }
        } else {
            headers.merge(["Caller": "web", "Cms-Device": "default", "Mcloud-Route": "001", "X-Yun-Api-Version": "v1",
                           "X-Yun-App-Channel": "10000034", "X-Yun-Channel-Source": "10000034",
                           "X-Yun-Client-Info": "||9|7.14.0|chrome|120.0.0.0|||windows 10||zh-CN|||dW5kZWZpbmVk||",
                           "X-Yun-Module-Type": "100", "X-Yun-Svc-Type": "1"]) { $1 }
        }
        return headers
    }

    /// The web app's sign of a request: the body percent-encoded as JavaScript's encodeURIComponent does, its characters
    /// sorted, in base64, MD5'd; with the MD5 of "time:random"; MD5'd again, in capitals.
    static func sign(_ body: String, time: String, random: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~!'()*")
        let encoded = body.addingPercentEncoding(withAllowedCharacters: unreserved) ?? body
        let sorted = Data(encoded.utf8.sorted()).base64EncodedString()
        func md5(_ text: String) -> String { MD5.hex(text) }
        return md5(md5(sorted) + md5(time + ":" + random)).uppercased()
    }
}

// MARK: - AList (AList.swift:176-229,257-343; stream/search dropped)

public actor AlohaAList {
    public static let shared = AlohaAList()
    private let session: URLSession
    private var tokens: [String: String] = [:]
    /// Folder passwords entered while browsing, by server and folder; subfolders use them too.
    private var passwords: [String: [String: String]] = [:]

    init(session: URLSession? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            return URLSession(configuration: configuration)
        }()
    }

    /// The AList server at `url`, or nil when nothing there answers like one. The API may be served
    /// under a path (`https://host/alist`); what follows it is the folder to start in.
    public static func probe(_ url: URL, session: URLSession = .shared) async -> AlohaAListServer? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), url.host() != nil else { return nil }
        let segments = parts.path.split(separator: "/").map(String.init)
        parts.query = nil; parts.fragment = nil
        for depth in 0...min(segments.count, 2) {
            parts.path = segments.prefix(depth).map { "/" + $0 }.joined()
            guard let base = parts.string, let endpoint = URL(string: base + "/api/public/settings") else { continue }
            var request = URLRequest(url: endpoint, timeoutInterval: 8)
            request.setValue(MusicHTTP.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, _) = try? await session.data(for: request),
                  let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  answer["code"] as? Int == 200, let settings = answer["data"] as? [String: Any] else { continue }
            let title = (settings["site_title"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            return AlohaAListServer(name: title.isEmpty || ["AList", "OpenList"].contains(title) ? url.host() ?? title : title,
                               address: base, root: AlohaAListServer.folder(segments.dropFirst(depth).joined(separator: "/")))
        }
        return nil
    }

    /// Checks a server before it is saved: its root lists with the account given.
    public func check(_ server: AlohaAListServer) async throws {
        tokens[server.id] = server.username.isEmpty ? nil : try await login(server)
        _ = try await list(server, path: server.root, password: nil)
    }

    func list(_ server: AlohaAListServer, path: String, password: String?) async throws -> [AlohaDriveFile] {
        if let password { passwords[server.id, default: [:]][path] = password }
        let data = try await call(server, "/api/fs/list", ["path": path, "password": folderPassword(server, path), "page": 1, "per_page": 0, "refresh": false])
        let items = data["content"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            let modified = (item["modified"] as? String).flatMap(Self.date)
            return AlohaDriveFile(id: (path == "/" ? "" : path) + "/" + name, name: name, isFolder: item["is_dir"] as? Bool ?? false,
                             size: (item["size"] as? NSNumber)?.int64Value ?? 0, modified: modified)
        }
    }


    func link(_ server: AlohaAListServer, path: String, name: String) async throws -> AlohaDriveLink {
        let folder = (path as NSString).deletingLastPathComponent
        let data = try await call(server, "/api/fs/get", ["path": path, "password": folderPassword(server, folder)])
        let size = (data["size"] as? NSNumber)?.intValue ?? 0
        var address = (data["raw_url"] as? String).flatMap(URL.init(string:))
        if address?.scheme?.hasPrefix("http") != true {
            var download = URLComponents(string: server.address)!
            download.path += "/d" + path
            if let sign = data["sign"] as? String, !sign.isEmpty { download.queryItems = [URLQueryItem(name: "sign", value: sign)] }
            address = download.url
        }
        guard let url = address.map({ Self.reachable($0, server: server) }) else {
            throw AlohaDriveError.message(String(format: "%@ didn't return a link for this file. Try again.", server.name))
        }
        // Baidu's servers only answer its own client; FongMi's AList spider sends the same.
        let headers = url.host()?.contains("baidupcs.com") == true ? ["User-Agent": "pan.baidu.com"] : [:]
        return AlohaDriveLink(url: url, headers: headers, length: size, name: name)
    }

    /// A server that doesn't know its public address names itself `localhost` in links; those go
    /// to the address the server was added with.
    static func reachable(_ link: URL, server: AlohaAListServer) -> URL {
        guard ["localhost", "127.0.0.1", "0.0.0.0", "::1"].contains(link.host() ?? ""),
              let base = URLComponents(string: server.address), let host = base.host,
              !["localhost", "127.0.0.1"].contains(host),
              var parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return link }
        parts.scheme = base.scheme; parts.host = host; parts.port = base.port
        return parts.url ?? link
    }

    private func folderPassword(_ server: AlohaAListServer, _ path: String) -> String {
        let saved = passwords[server.id] ?? [:]
        var folder = path
        while true {
            if let password = saved[folder] { return password }
            if folder == "/" || folder.isEmpty { return server.folderPassword }
            folder = (folder as NSString).deletingLastPathComponent
        }
    }

    private func call(_ server: AlohaAListServer, _ endpoint: String, _ body: [String: Any], retry: Bool = true) async throws -> [String: Any] {
        guard let url = URL(string: server.address + endpoint) else { throw AlohaDriveError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(MusicHTTP.userAgent, forHTTPHeaderField: "User-Agent")
        if let token = tokens[server.id] { request.setValue(token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AlohaDriveError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let code = answer["code"] as? Int ?? 0, message = answer["message"] as? String ?? ""
        if code == 200 { return answer["data"] as? [String: Any] ?? [:] }
        // A guest that may not browse, or a token that has expired: sign in, once.
        if code == 401 {
            guard retry, !server.username.isEmpty else { throw AlohaDriveError.signInRequired(server.name) }
            tokens[server.id] = try await login(server)
            return try await call(server, endpoint, body, retry: false)
        }
        if code == 403, message.lowercased().contains("password") { throw AlohaDriveError.passwordRequired }
        throw AlohaDriveError.message(message.isEmpty ? String(format: "The server returned HTTP %lld.", code) : String(format: "%@ says: %@", server.name, message))
    }

    private func login(_ server: AlohaAListServer) async throws -> String {
        var request = URLRequest(url: URL(string: server.address + "/api/auth/login")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["username": server.username, "password": server.password])
        let (data, _) = try await session.data(for: request)
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard answer?["code"] as? Int == 200, let token = (answer?["data"] as? [String: Any])?["token"] as? String, !token.isEmpty else {
            throw AlohaDriveError.message(String(format: "%@ didn't accept the user name and password.", server.name))
        }
        return token
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}


// MARK: - WebDAV (WebDAV.swift:1-211; ranged-stream registration dropped)

/// WebDAV shares in Cloud Files: the file server a NAS turns
/// on, rclone, or AList's own `/dav`. Folders list with
/// PROPFIND; audio files play direct from their address with
/// the account as Basic authentication in the link's headers
/// (Yingxia registers a ranged-read proxy instead,
/// WebDAV.swift:69-78; Aloha's player takes headers, so the
/// original address plays as it is).
public actor AlohaWebDAV {
    public static let shared = AlohaWebDAV()
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20
            // Session-level delegate, as Baidu's client does:
            // the async `data(for:delegate:)` is not in the
            // Linux core's Foundation.
            return URLSession(configuration: configuration, delegate: KeepAccount.shared, delegateQueue: nil)
        }()
    }

    /// The WebDAV share at `url`, or nil when nothing there
    /// answers PROPFIND. The share is the address's server; its
    /// path is the folder to start in (WebDAV.swift:20-52).
    /// Throws when the share wants an account and none, or a
    /// wrong one, was given.
    public func probe(_ url: URL, username: String = "", password: String = "") async throws -> AlohaAListServer? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = url.host(),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        let root = AlohaAListServer.folder(parts.percentEncodedPath)
        parts.percentEncodedPath = ""; parts.query = nil; parts.fragment = nil; parts.user = nil; parts.password = nil
        guard let address = parts.string else { return nil }
        var server = AlohaAListServer(name: host, address: address, root: root,
                                      username: username, password: password, kind: .webdav)
        let status: Int
        do {
            let answer = try await propfind(server, path: root, folder: true, depth: 0)
            status = answer.status
            // A share that moved to another address (`http://` to
            // `https://`) is kept at its new one.
            if status == 207, let moved = Self.moved(server, to: answer.url) { server.address = moved }
        } catch {
            // A certificate the device doesn't trust (a NAS's
            // self-signed one) has its own message.
            if let code = (error as? URLError)?.code, Self.certificateFailures.contains(code) {
                throw AlohaDriveError.message("\(host) uses a certificate this device doesn't trust, for example a self-signed one. Use the server's http:// address, or give the server a trusted certificate.")
            }
            return nil
        }
        if status == 401 { throw refusal(server) }
        return status == 207 ? server : nil
    }

    private static let certificateFailures: Set<URLError.Code> = [
        .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
    ]

    /// Checks a share before it is saved: its root lists with
    /// the account given (WebDAV.swift:58-61).
    public func check(_ server: AlohaAListServer) async throws {
        _ = try await list(server, path: server.root)
    }

    func list(_ server: AlohaAListServer, path: String) async throws -> [AlohaDriveFile] {
        let folder = AlohaAListServer.folder(path)
        return try await entries(server, path: folder, folder: true, depth: 1).compactMap { entry in
            let path = AlohaAListServer.folder(entry.path)
            // The folder answers for itself too.
            guard path != folder, let name = path.split(separator: "/").last.map(String.init) else { return nil }
            return AlohaDriveFile(id: path, name: name, isFolder: entry.isFolder, size: entry.size, modified: entry.modified)
        }
    }

    /// The file's own address with its Basic-auth header
    /// (WebDAV.swift:80-84 `source`).
    func link(_ server: AlohaAListServer, path: String, name: String) async throws -> AlohaDriveLink {
        let size = try await entries(server, path: path, folder: false, depth: 0).first?.size ?? 0
        return AlohaDriveLink(url: try Self.url(server, path: path, folder: false),
                              headers: Self.headers(server), length: Int(size), name: name)
    }

    private func entries(_ server: AlohaAListServer, path: String, folder: Bool, depth: Int) async throws -> [Entry] {
        let (status, data, _) = try await propfind(server, path: path, folder: folder, depth: depth)
        if status == 207 { return Self.entries(data) }
        if status == 401 { throw refusal(server) }
        throw AlohaDriveError.http(status)
    }

    private func refusal(_ server: AlohaAListServer) -> Error {
        server.username.isEmpty ? AlohaDriveError.signInRequired(server.name)
            : AlohaDriveError.message("\(server.name) didn't accept the user name and password.")
    }

    private func propfind(_ server: AlohaAListServer, path: String, folder: Bool, depth: Int) async throws -> (status: Int, data: Data, url: URL?) {
        var request = URLRequest(url: try Self.url(server, path: path, folder: folder))
        request.httpMethod = "PROPFIND"
        request.setValue(String(depth), forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(MusicHTTP.userAgent, forHTTPHeaderField: "User-Agent")
        Self.headers(server).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = Data(#"<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>"#.utf8)
        let (data, response) = try await session.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data, response.url)
    }

    /// The server's address after a redirect to another scheme
    /// or port of the same host (WebDAV.swift:108-118).
    static func moved(_ server: AlohaAListServer, to url: URL?) -> String? {
        guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let before = URLComponents(string: server.address), before.host?.lowercased() == parts.host?.lowercased(),
              AlohaAListServer.folder(parts.percentEncodedPath) == server.root,
              before.scheme?.lowercased() != parts.scheme?.lowercased() || before.port != parts.port else { return nil }
        parts.percentEncodedPath = ""; parts.query = nil; parts.fragment = nil; parts.user = nil; parts.password = nil
        return parts.string
    }

    /// Keeps the request whole on a redirect within the same
    /// host: URLSession drops the `Authorization` header on
    /// every redirect (WebDAV.swift:120-137).
    final class KeepAccount: NSObject, URLSessionTaskDelegate, Sendable {
        static let shared = KeepAccount()
        // Completion-handler form, as Baidu's client uses: the
        // async form is not in the Linux core's Foundation.
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            guard let original = task.originalRequest, let target = request.url,
                  original.url?.host()?.lowercased() == target.host()?.lowercased(),
                  // Never sent in the clear after it went encrypted.
                  !(original.url?.scheme?.lowercased() == "https" && target.scheme?.lowercased() != "https") else {
                completionHandler(request); return
            }
            var kept = original
            kept.url = target
            completionHandler(kept)
        }
    }

    /// The share's address for `path`, each name
    /// percent-encoded; a folder's ends in a slash
    /// (WebDAV.swift:139-146).
    static func url(_ server: AlohaAListServer, path: String, folder: Bool) throws -> URL {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let names = path.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: unreserved) ?? String($0) }
        let encoded = names.map { "/" + $0 }.joined() + (folder ? "/" : "")
        guard let url = URL(string: server.address + (encoded.isEmpty ? "/" : encoded)) else { throw AlohaDriveError.invalidURL }
        return url
    }

    static func headers(_ server: AlohaAListServer) -> [String: String] {
        guard !server.username.isEmpty else { return [:] }
        return ["Authorization": "Basic " + Data("\(server.username):\(server.password)".utf8).base64EncodedString()]
    }

    struct Entry: Equatable {
        /// The `href`'s path, as the server sent it (usually percent-encoded).
        var path = ""
        var isFolder = false
        var size: Int64 = 0
        var modified: Date?
    }

    /// The entries of a PROPFIND answer (a `multistatus`),
    /// whatever prefixes its namespaces use (WebDAV.swift:163-211).
    static func entries(_ data: Data) -> [Entry] {
        let reader = MultistatusReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        parser.parse()
        return reader.entries
    }
}

private final class MultistatusReader: NSObject, XMLParserDelegate {
    var entries: [AlohaWebDAV.Entry] = []
    private var entry: AlohaWebDAV.Entry?
    private var text = ""
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "response" { entry = AlohaWebDAV.Entry() }
        if name == "collection" { entry?.isFolder = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "href" where entry?.path.isEmpty == true:
            // An absolute address or a path; only the path names the file.
            var path = value
            if let scheme = path.range(of: "://") {
                path = path[scheme.upperBound...].firstIndex(of: "/").map { String(path[$0...]) } ?? "/"
            }
            entry?.path = path
        case "getcontentlength": if let size = Int64(value) { entry?.size = size }
        case "getlastmodified": entry?.modified = dateFormatter.date(from: value)
        case "response":
            if let entry, !entry.path.isEmpty { entries.append(entry) }
            entry = nil
        default: break
        }
    }
}
