import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Cloud drive sign-in (Yingxia TVCore, ported)
//
// QR-code sign-in for Quark, UC, Baidu, Aliyun, 115, Tianyi,
// 123pan and Guangya (`CloudDriveQRLogin.swift`), the web-page
// sign-in reader for Quark, UC, Baidu, Aliyun and China Mobile
// Cloud (`WebSignIn.swift`; its Bilibili case is dropped — not a
// drive), and Xunlei's texted-code sign-in (`XunleiSignIn.swift`).
// Same adaptations as `AlohaDriveClients.swift` (renames, plain
// English errors, no Diagnostics). The save-to-accounts glue is
// in `AlohaDriveCore.swift` (`AlohaDriveAccounts.apply`), where
// Yingxia's `WebSignIn.save` (WebSignIn.swift:135-164) and
// `CloudProvider.set` (App/CloudDriveView.swift:510-530) land.


// MARK: - QR sign-in (CloudDriveQRLogin.swift:9-522)

public struct AlohaDriveQRLogin: Sendable {
    public enum Drive: String, Sendable { case quark, uc, baidu, aliyun, pan115, tianyi, pan123, guangya }
    public struct Credentials: Sendable, Equatable {
        public let cookie: String
        public let serviceTicket: String?
        /// Aliyun Drive's and Guangya's refresh token.
        public var refreshToken: String? = nil
        /// Tianyi Cloud's access token, 123pan's Bearer token, Guangya's access token.
        public var accessToken: String? = nil
    }
    public enum Status: Sendable, Equatable { case waiting, expired, signedIn(Credentials) }

    public let drive: Drive
    /// The text to encode in the QR code; empty when the drive serves the code as an image.
    public let code: String
    /// Baidu serves its code as an image.
    public let image: URL?
    private let token: String
    private let state: [String: String]
    /// Baidu's sign-in spans several requests that share cookies.
    private let session: URLSession?

    private init(drive: Drive, code: String, image: URL? = nil, token: String, state: [String: String] = [:], session: URLSession? = nil) {
        self.drive = drive; self.code = code; self.image = image; self.token = token; self.state = state; self.session = session
    }

    public static func start(_ drive: Drive) async throws -> AlohaDriveQRLogin {
        switch drive {
        case .baidu: return try await startBaidu()
        case .aliyun: return try await startAliyun()
        case .pan115: return try await start115()
        case .tianyi: return try await startTianyi()
        case .pan123: return try await start123()
        case .guangya: return try await startGuangya()
        case .quark, .uc: break
        }
        let members = try await members(drive, "getTokenForQrcodeLogin", [:])
        guard let token = members?["token"] as? String, !token.isEmpty else { throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.") }
        return AlohaDriveQRLogin(drive: drive, code: drive.page(token), token: token)
    }

    public func poll() async throws -> Status {
        switch drive {
        case .baidu: return try await pollBaidu()
        case .aliyun: return try await pollAliyun()
        case .pan115: return try await poll115()
        case .tianyi: return try await pollTianyi()
        case .pan123: return try await poll123()
        case .guangya: return try await pollGuangya()
        case .quark, .uc: break
        }
        let (status, members) = try await Self.call(drive, "getServiceTicketByQrcodeToken", ["token": token])
        switch status {
        case 2_000_000:
            guard let ticket = members?["service_ticket"] as? String else { return .expired }
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            return .signedIn(try await Self.complete(drive, ticket: ticket, session: session))
        case 50_004_001: return .waiting
        default: return .expired
        }
    }

    private static func members(_ drive: Drive, _ action: String, _ query: [String: String]) async throws -> [String: Any]? {
        let (status, members) = try await call(drive, action, query)
        guard status == 2_000_000 else { throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.") }
        return members
    }

    private static func call(_ drive: Drive, _ action: String, _ query: [String: String]) async throws -> (Int, [String: Any]?) {
        var components = URLComponents(string: drive.authHost + "/cas/ajax/" + action)!
        components.queryItems = (["client_id": drive.clientID, "v": "1.2", "request_id": UUID().uuidString.lowercased()].merging(query) { $1 })
            .sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, _) = try await URLSession.shared.data(for: request(components.url!, drive))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let status = (object?["status"] as? NSNumber)?.intValue ?? 0
        return (status, (object?["data"] as? [String: Any])?["members"] as? [String: Any])
    }

    /// The account page sets the drive cookies for the ticket; keep only those the plugins send.
    static func complete(_ drive: Drive, ticket: String, session: URLSession) async throws -> Credentials {
        // Keep cookies and the mobile ticket from the same approved scan. FTY's player
        // requires both; passing only the web cookie makes it ask to scan again.
        var components = URLComponents(string: drive.accountPage)!
        components.queryItems = [URLQueryItem(name: "st", value: ticket), URLQueryItem(name: "lw", value: "scan")]
        let (_, response) = try await session.data(for: request(components.url!, drive))
        try check(response)
        let serviceTicket = drive == .quark ? try await quarkMobileTicket(ticket, session: session) : nil
        var fields: [String: String] = [:]
        for cookie in session.configuration.httpCookieStorage?.cookies ?? [] {
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            if domain == drive.domain || domain.hasSuffix("." + drive.domain) { fields[cookie.name] = cookie.value }
        }
        guard fields["__pus"]?.isEmpty == false else { throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.") }
        return Credentials(cookie: fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), serviceTicket: serviceTicket)
    }

    /// Quark's mobile service ticket for an approved sign-in ticket, from a scanned code or the web page.
    /// The ticket is encoded by hand: a query builder leaves `+` and `/` raw, and Quark then reads `+` as a space.
    public static func quarkMobileTicket(_ ticket: String, session: URLSession = .shared, cookie: String? = nil) async throws -> String {
        let encoded = ticket.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))) ?? ticket
        var missingCode = -1
        var missingKeys = "-"
        for client in ["h5", "pc"] {
            guard let url = URL(string: "https://pan.quark.cn/account/mobileinfo?pr=ucpro&fr=\(client)&st=\(encoded)") else { continue }
            var info = request(url, .quark)
            if let cookie { info.setValue(cookie, forHTTPHeaderField: "Cookie") }
            let (data, response) = try await session.data(for: info)
            try check(response)
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if object?["success"] as? Bool == true, let serviceTicket = (object?["data"] as? [String: Any])?["serviceTicket"] as? String, !serviceTicket.isEmpty {
                return serviceTicket
            }
            missingCode = (object?["code"] as? NSNumber)?.intValue ?? (object?["status"] as? NSNumber)?.intValue ?? -1
            missingKeys = object?.keys.sorted().joined(separator: ",") ?? "-"
        }
        throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
    }

    // MARK: Baidu Netdisk

    private static func startBaidu() async throws -> AlohaDriveQRLogin {
        let configuration = URLSessionConfiguration.ephemeral
        // The status request is held open until something happens, for up to about 30 seconds.
        configuration.timeoutIntervalForRequest = 45
        let session = URLSession(configuration: configuration)
        let gid = UUID().uuidString.uppercased(), time = milliseconds()
        var components = URLComponents(string: "https://passport.baidu.com/v2/api/getqrcode")!
        components.queryItems = [("lp", "pc"), ("qrloginfrom", "pc"), ("gid", gid), ("callback", "tangram_guid_\(time)"), ("apiver", "v3"),
                                 ("tt", "\(time)"), ("tpl", "netdisk"), ("logPage", "traceId:pc_loginv5_\(time),logPage:loginv5"), ("_", "\(time)")]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        let object = try await jsonp(session, components.url!)
        guard let address = object["imgurl"] as? String, let sign = object["sign"] as? String, !sign.isEmpty,
              let image = URL(string: address.hasPrefix("http") ? address : "https://" + address) else {
            throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.")
        }
        return AlohaDriveQRLogin(drive: .baidu, code: "", image: image, token: sign, state: ["gid": gid], session: session)
    }

    private func pollBaidu() async throws -> Status {
        guard let session, let gid = state["gid"] else { return .expired }
        let time = Self.milliseconds()
        var components = URLComponents(string: "https://passport.baidu.com/channel/unicast")!
        components.queryItems = [("channel_id", token), ("gid", gid), ("tpl", "netdisk"), ("_sdkFrom", "1"), ("callback", "tangram_guid_\(time)"),
                                 ("apiver", "v3"), ("tt", "\(time)"), ("_", "\(time)")].map { URLQueryItem(name: $0.0, value: $0.1) }
        let object = try await Self.jsonp(session, components.url!)
        // errno 1: nothing happened while the request was held open.
        let errno = (object["errno"] as? NSNumber)?.intValue ?? -1
        if errno == 1 { return .waiting }
        guard errno == 0, let channel = (object["channel_v"] as? String)?.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: channel) as? [String: Any] else { return .expired }
        switch (value["status"] as? NSNumber)?.intValue {
        case 1: return .waiting  // scanned, not yet confirmed
        case 0:
            guard let temporary = value["v"] as? String, !temporary.isEmpty else { return .expired }
            return .signedIn(try await completeBaidu(temporary, session: session))
        default: return .expired
        }
    }

    private func completeBaidu(_ temporary: String, session: URLSession) async throws -> Credentials {
        let time = Self.milliseconds()
        var components = URLComponents(string: "https://passport.baidu.com/v3/login/main/qrbdusslogin")!
        components.queryItems = [("v", "\(time)"), ("bduss", temporary), ("u", "https://pan.baidu.com/disk/home"), ("loginVersion", "v4"),
                                 ("qrcode", "1"), ("tpl", "netdisk"), ("apiver", "v3"), ("tt", "\(time)"), ("traceid", ""),
                                 ("time", "\(time / 1000)"), ("alg", "v3"), ("callback", "bd__cbs__\(Int.random(in: 100_000...999_999))")]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        let (_, response) = try await session.data(for: Self.baiduRequest(components.url!))
        try Self.check(response)
        var fields: [String: String] = [:]
        for cookie in session.configuration.httpCookieStorage?.cookies ?? [] where cookie.domain.hasSuffix("baidu.com") {
            if ["BDUSS", "STOKEN", "PTOKEN"].contains(cookie.name), !cookie.value.isEmpty { fields[cookie.name] = cookie.value }
        }
        guard fields["BDUSS"] != nil else { throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.") }
        return Credentials(cookie: fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), serviceTicket: nil)
    }

    private static func jsonp(_ session: URLSession, _ url: URL) async throws -> [String: Any] {
        let (data, response) = try await session.data(for: baiduRequest(url))
        try check(response)
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let object = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any] else {
            throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.")
        }
        return object
    }

    private static func baiduRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.setValue(browser, forHTTPHeaderField: "User-Agent")
        request.setValue("https://pan.baidu.com/", forHTTPHeaderField: "Referer")
        return request
    }

    // MARK: Aliyun Drive

    private static let aliyunQuery: [(String, String)] = [("appName", "aliyun_drive"), ("fromSite", "52"), ("_bx-v", "2.2.3")]

    private static func startAliyun() async throws -> AlohaDriveQRLogin {
        var components = URLComponents(string: "https://passport.aliyundrive.com/newlogin/qrcode/generate.do")!
        components.queryItems = (aliyunQuery + [("appEntrance", "web"), ("isMobile", "false"), ("lang", "zh_CN"), ("returnUrl", ""), ("bizParams", "")])
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        let (data, response) = try await URLSession.shared.data(for: aliyunRequest(components.url!))
        try check(response)
        let content = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["content"] as? [String: Any])?["data"] as? [String: Any]
        guard let code = content?["codeContent"] as? String, let ck = content?["ck"] as? String, let time = content?["t"] else {
            throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.")
        }
        return AlohaDriveQRLogin(drive: .aliyun, code: code, token: ck, state: ["t": "\(time)"])
    }

    private func pollAliyun() async throws -> Status {
        var components = URLComponents(string: "https://passport.aliyundrive.com/newlogin/qrcode/query.do")!
        components.queryItems = Self.aliyunQuery.map { URLQueryItem(name: $0.0, value: $0.1) }
        var request = Self.aliyunRequest(components.url!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [("t", state["t"] ?? ""), ("ck", token), ("appName", "aliyun_drive"), ("appEntrance", "web"), ("isMobile", "false"),
                           ("lang", "zh_CN"), ("returnUrl", ""), ("fromSite", "52"), ("bizParams", ""), ("navlanguage", "zh-CN"), ("navPlatform", "MacIntel")]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.check(response)
        let content = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["content"] as? [String: Any])?["data"] as? [String: Any]
        switch content?["qrCodeStatus"] as? String {
        case "NEW", "SCANED": return .waiting
        case "CONFIRMED":
            guard let token = (content?["bizExt"] as? String).flatMap(Self.aliyunRefreshToken) else {
                throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
            }
            return .signedIn(Credentials(cookie: "", serviceTicket: nil, refreshToken: token))
        default: return .expired
        }
    }

    /// `bizExt` is base64 of JSON (its text may be GBK); only the ASCII refresh token is read.
    static func aliyunRefreshToken(_ bizExt: String) -> String? {
        guard let data = Data(base64Encoded: bizExt) else { return nil }
        let text = String(decoding: data.map { $0 < 0x80 ? $0 : 0x20 }, as: UTF8.self)
        // Yingxia used a regex literal; NSRegularExpression is
        // the same match and parses on the Linux core toolchain.
        guard let regex = try? NSRegularExpression(pattern: "\"refreshToken\"\\s*:\\s*\"([0-9A-Za-z]+)\""),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func aliyunRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(browser, forHTTPHeaderField: "User-Agent")
        request.setValue("https://passport.aliyundrive.com/", forHTTPHeaderField: "Referer")
        return request
    }

    // MARK: 115

    /// The client the sign-in is made as. 115 keeps one sign-in per kind of client, so this one signs out
    /// another TV app of the same account, but not 115 on the phone, the computer or the web.
    static let pan115App = "tv"

    private static func start115() async throws -> AlohaDriveQRLogin {
        let (data, response) = try await URLSession.shared.data(for: pan115Request(URL(string: "https://qrcodeapi.115.com/api/1.0/web/1.0/token/")!))
        try check(response)
        let session = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [String: Any]
        guard let uid = session?["uid"] as? String, let sign = session?["sign"] as? String, let time = session?["time"] as? NSNumber,
              let code = session?["qrcode"] as? String, !uid.isEmpty, !code.isEmpty else {
            throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.")
        }
        return AlohaDriveQRLogin(drive: .pan115, code: code, token: uid, state: ["time": time.stringValue, "sign": sign])
    }

    private func poll115() async throws -> Status {
        var components = URLComponents(string: "https://qrcodeapi.115.com/get/status/")!
        components.queryItems = [("uid", token), ("time", state["time"] ?? ""), ("sign", state["sign"] ?? ""), ("_", "\(Self.milliseconds())")]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        // The status request is held open until something happens, for up to about 30 seconds.
        let (data, response) = try await URLSession.shared.data(for: Self.pan115Request(components.url!, timeout: 45))
        try Self.check(response)
        switch Self.pan115Status(data) {
        case .some(2): return .signedIn(try await Self.complete115(token))
        case .some(let status) where status < 0: return .expired
        default: return .waiting
        }
    }

    /// The code's status: nothing yet (nil), 0 waiting, 1 scanned, 2 approved, -1 expired, -2 cancelled.
    /// An answer that isn't a success means the code is gone.
    static func pan115Status(_ data: Data) -> Int? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard (object["state"] as? NSNumber)?.intValue == 1 else { return -1 }
        return ((object["data"] as? [String: Any])?["status"] as? NSNumber)?.intValue
    }

    private static func complete115(_ uid: String) async throws -> Credentials {
        var request = pan115Request(URL(string: "https://passportapi.115.com/app/1.0/\(pan115App)/1.0/login/qrcode/")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("account=\(uid)&app=\(pan115App)".utf8)
        // Its cookies are the account's; they belong in the saved sign-in, not in the app's cookie store.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        try check(response)
        guard let cookie = pan115Cookie(data) else {
            throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
        }
        return Credentials(cookie: cookie, serviceTicket: nil)
    }

    /// "UID=…; CID=…; SEID=…; KID=…" from the sign-in's answer, `{"data": {"cookie": {"UID": …}}}`.
    static func pan115Cookie(_ data: Data) -> String? {
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let cookie = (object?["data"] as? [String: Any])?["cookie"] as? [String: Any] ?? [:]
        let fields = ["UID", "CID", "SEID", "KID"].compactMap { name in (cookie[name] as? String).flatMap { $0.isEmpty ? nil : (name, $0) } }
        guard Set(fields.map { $0.0 }).isSuperset(of: ["UID", "CID", "SEID"]) else { return nil }
        return fields.map { "\($0.0)=\($0.1)" }.joined(separator: "; ")
    }

    private static func pan115Request(_ url: URL, timeout: TimeInterval = 15) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(AlohaPan115Files.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://115.com/", forHTTPHeaderField: "Referer")
        return request
    }

    // MARK: Tianyi Cloud

    /// The TV app's code: its text is an address the Tianyi Cloud phone app opens when it scans it.
    private static func startTianyi() async throws -> AlohaDriveQRLogin {
        let (data, _) = try await URLSession.shared.data(for: AlohaTianyiFiles.appRequest("/family/manage/getQrCodeUUID.action", []))
        guard let uuid = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["uuid"] as? String, !uuid.isEmpty else {
            throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.")
        }
        return AlohaDriveQRLogin(drive: .tianyi, code: uuid, token: uuid, state: ["started": "\(Date().timeIntervalSince1970)"])
    }

    private func pollTianyi() async throws -> Status {
        let (data, _) = try await URLSession.shared.data(for: AlohaTianyiFiles.appRequest("/family/manage/qrcodeLoginResult.action", [("uuid", token)]))
        switch Self.tianyiStatus(data) {
        case .signedIn(let credentials):
            // The token is good only if it opens a session.
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            _ = try await AlohaTianyiFiles.session(for: credentials.accessToken ?? "", using: session)
            return .signedIn(credentials)
        case .expired: return .expired
        case .waiting:
            // The code lasts a few minutes; the server only says it hasn't been approved.
            let started = Double(state["started"] ?? "") ?? Date().timeIntervalSince1970
            return Date().timeIntervalSince1970 - started > 300 ? .expired : .waiting
        }
    }

    /// An approved code's `{"accessToken": "…", "expiresIn": …}`. Until then the answer is an error, HTTP 400 with
    /// `res_code` "QrCodeRollLoginFail"; a code the server no longer knows says so in another `res_code`.
    static func tianyiStatus(_ data: Data) -> Status {
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let token = answer["accessToken"] as? String, !token.isEmpty {
            return .signedIn(Credentials(cookie: "", serviceTicket: nil, accessToken: token))
        }
        let code = "\(answer["res_code"] ?? "")"
        if ["expire", "invalid", "notexist", "timeout"].contains(where: code.lowercased().contains) { return .expired }
        return .waiting
    }

    // MARK: 123pan

    private static let pan123Login = "https://login.123pan.com/api"

    private static func start123() async throws -> AlohaDriveQRLogin {
        let (data, response) = try await URLSession.shared.data(for: pan123Request(pan123Login + "/user/qr-code/generate"))
        try check(response)
        guard let (code, id) = pan123Code(data) else { throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.") }
        return AlohaDriveQRLogin(drive: .pan123, code: code, token: id)
    }

    /// The code's text: the page the 123pan app (or WeChat) opens, with the code's id; `{"code": 0, "data": {"url": …, "uniID": …}}`.
    static func pan123Code(_ data: Data) -> (code: String, id: String)? {
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let fields = answer?["data"] as? [String: Any]
        guard (answer?["code"] as? NSNumber)?.intValue == 0, let id = fields?["uniID"] as? String, !id.isEmpty,
              var page = URLComponents(string: (fields?["url"] as? String) ?? ""), page.scheme != nil else { return nil }
        page.queryItems = (page.queryItems ?? []).filter { !["env", "uniID", "source", "type"].contains($0.name) }
            + [("env", "production"), ("uniID", id), ("source", "123pan"), ("type", "login")].map { URLQueryItem(name: $0.0, value: $0.1) }
        return page.url.map { ($0.absoluteString, id) }
    }

    private func poll123() async throws -> Status {
        var components = URLComponents(string: Self.pan123Login + "/user/qr-code/result")!
        components.queryItems = [URLQueryItem(name: "uniID", value: token)]
        let (data, response) = try await URLSession.shared.data(for: Self.pan123Request(components.url!.absoluteString))
        try Self.check(response)
        switch Self.pan123Status(data) {
        case .some(.signedIn(let credentials)): return .signedIn(credentials)
        case .some(.expired): return .expired
        case .some(.waiting): return .waiting
        case nil:
            // Approved in WeChat: the token comes from a code WeChat hands over.
            return .signedIn(try await Self.complete123WeChat(token))
        }
    }

    /// `{"code": 0, "data": {"loginStatus": 0 waiting, 1 scanned, 2 refused, 3 approved, 4 expired, "scanPlatform": …,
    /// "token": …}}`. Nil for a code approved in WeChat (scan platform 4), whose token takes another step.
    static func pan123Status(_ data: Data) -> Status? {
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let fields = answer["data"] as? [String: Any] ?? [:]
        if let token = pan123Token(fields) { return .signedIn(Credentials(cookie: "", serviceTicket: nil, accessToken: token)) }
        let code = (answer["code"] as? NSNumber)?.intValue ?? -1
        guard let status = (fields["loginStatus"] as? NSNumber)?.intValue else { return code == 0 ? .waiting : .expired }
        switch status {
        case 2, 4: return .expired
        case 3: return (fields["scanPlatform"] as? NSNumber)?.intValue == 4 ? nil : .expired
        default: return .waiting
        }
    }

    /// `token` or `accessToken`, without a "Bearer " in front.
    static func pan123Token(_ fields: [String: Any]) -> String? {
        let token = ((fields["token"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fields["accessToken"] as? String)?
            .replacingOccurrences(of: "Bearer ", with: "").trimmingCharacters(in: .whitespaces)
        return token?.isEmpty == false ? token : nil
    }

    private static func complete123WeChat(_ id: String) async throws -> Credentials {
        var request = pan123Request(pan123Login + "/user/qr-code/wx_code")
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["uniID": id])
        let (data, _) = try await URLSession.shared.data(for: request)
        let fields = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["data"] as? [String: Any] ?? [:]
        guard let code = ["wxCode", "WxCode", "code"].lazy.compactMap({ fields[$0] as? String }).first(where: { !$0.isEmpty }) else {
            throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
        }
        var signIn = pan123Request(pan123Login + "/user/sign_in")
        signIn.httpMethod = "POST"
        signIn.httpBody = try JSONSerialization.data(withJSONObject: ["from": "web", "wechat_code": code, "type": 4] as [String: Any])
        let (answer, _) = try await URLSession.shared.data(for: signIn)
        guard let token = (((try? JSONSerialization.jsonObject(with: answer)) as? [String: Any])?["data"] as? [String: Any]).flatMap(pan123Token) else {
            throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
        }
        return Credentials(cookie: "", serviceTicket: nil, accessToken: token)
    }

    private static func pan123Request(_ address: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: 15)
        for (field, value) in [("Content-Type", "application/json;charset=UTF-8"), ("platform", "web"), ("app-version", "3"),
                               ("Origin", "https://login.123pan.com"), ("Referer", "https://login.123pan.com/"), ("User-Agent", browser)] {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }

    // MARK: Guangya

    /// A device code: its address goes in the QR code, which the Guangya app opens and approves. It lasts two minutes.
    private static func startGuangya() async throws -> AlohaDriveQRLogin {
        let request = AlohaGuangyaFiles.request(URL(string: AlohaGuangyaFiles.accountAPI + "/v1/auth/device/code")!,
                                           body: ["scope": "user", "client_id": AlohaGuangyaFiles.clientID])
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let device = answer?["device_code"] as? String, let code = answer?["verification_uri_complete"] as? String,
              !device.isEmpty, !code.isEmpty else {
            throw AlohaDriveError.message("Couldn't get a sign-in code. Try again.")
        }
        // The account service keeps answering "authorization_pending" for a code past its time.
        let lifetime = (answer?["expires_in"] as? NSNumber)?.doubleValue ?? 120
        return AlohaDriveQRLogin(drive: .guangya, code: code, token: device,
                                 state: ["expires": String(Date().timeIntervalSince1970 + lifetime)])
    }

    private func pollGuangya() async throws -> Status {
        if let expires = state["expires"].flatMap(Double.init), Date().timeIntervalSince1970 > expires { return .expired }
        let answer: [String: Any]
        do { answer = try await AlohaGuangyaFiles.token(["grant_type": "urn:ietf:params:oauth:grant-type:device_code", "device_code": token]) }
        catch let failure as AlohaGuangyaTokenError { return Self.guangyaWaits(failure.code) ? .waiting : .expired }
        guard let access = answer["access_token"] as? String, let refresh = answer["refresh_token"] as? String, !refresh.isEmpty else {
            throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
        }
        return .signedIn(Credentials(cookie: "", serviceTicket: nil, refreshToken: refresh, accessToken: access))
    }

    /// The device code is still waiting for approval; any other error ("expired_token", "access_denied") ends it.
    static func guangyaWaits(_ error: String) -> Bool { error == "authorization_pending" || error == "slow_down" }

    private static let browser = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
    private static func milliseconds() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private static func check(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AlohaDriveError.message(String(format: "The source %@ returned HTTP %lld.", http.url?.host ?? "", http.statusCode))
        }
    }

    private static func request(_ url: URL, _ drive: Drive) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        request.setValue(drive.referer, forHTTPHeaderField: "Referer")
        return request
    }
}

private extension AlohaDriveQRLogin.Drive {
    // Quark and UC only.
    var authHost: String { self == .quark ? "https://uop.quark.cn" : "https://api.open.uc.cn" }
    var clientID: String { self == .quark ? "532" : "381" }
    var domain: String { self == .quark ? "quark.cn" : "uc.cn" }
    var referer: String { self == .quark ? "https://pan.quark.cn/" : "https://drive.uc.cn/" }
    var accountPage: String { self == .quark ? "https://pan.quark.cn/account/info" : "https://drive.uc.cn/account/info" }
    func page(_ token: String) -> String {
        self == .quark
            ? "https://su.quark.cn/4_eMHBJ?token=\(token)&client_id=532&ssb=weblogin&uc_param_str=&uc_biz_str=S%3Acustom%7COPT%3ASAREA%400%7COPT%3AIMMERSIVE%401%7COPT%3ABACK_BTN_STYLE%400"
            : "https://su.uc.cn/1_n0ZCv?token=\(token)&client_id=381&uc_param_str=&uc_biz_str=S%3Acustom%7CC%3Atitlebar_fix"
    }
}

// MARK: - Web sign-in reading (WebSignIn.swift:6-164, Bilibili dropped in AlohaDriveCore glue)

public enum AlohaDriveWebSignIn: String, Sendable, CaseIterable, Identifiable {
    case quark, uc, baidu, aliyun, yun139
    public var id: String { rawValue }

    public enum Result: Sendable, Equatable {
        case cookie(String)
        /// Aliyun Drive.
        case refreshToken(String)
    }

    public var page: URL {
        switch self {
        case .quark: URL(string: "https://pan.quark.cn/")!
        case .uc: URL(string: "https://drive.uc.cn/")!
        case .baidu: URL(string: "https://wappass.baidu.com/passport/?login&tpl=netdisk&u=https%3A%2F%2Fpan.baidu.com%2Fwap%2Fhome")!
        case .aliyun: URL(string: "https://www.alipan.com/sign/in")!
        case .yun139: URL(string: "https://yun.139.com/w/")!
        }
    }

    /// Quark, UC and Aliyun send phone browsers to their apps; their desktop pages sign in with a
    /// text-message code or a password.
    public var userAgent: String? {
        switch self {
        case .quark, .uc, .aliyun, .yun139: Self.desktop
        case .baidu: nil
        }
    }

    /// The sign-in box on a desktop page wider than a phone (Quark's and UC's are 1,260 points wide, with
    /// the box at the right): the web view zooms to it.
    public var signInBox: String? {
        switch self {
        case .quark: #"[class*="LoginComponent--modal--"]"#
        case .uc: ".login-component-modal"
        case .baidu, .aliyun, .yun139: nil
        }
    }

    /// The page's localStorage entry that holds the sign-in, for the hosts that keep it.
    public var storage: (key: String, hosts: [String])? {
        switch self {
        case .aliyun: ("token", ["www.alipan.com", "www.aliyundrive.com"])
        // China Mobile Cloud's page keeps its sign-in as "authorization", read from its cookie or, failing that, here.
        case .yun139: ("authorization", ["yun.139.com"])
        default: nil
        }
    }

    /// Baidu issues the drive's STOKEN only when the drive asks for it: once BDUSS is set and STOKEN
    /// isn't, the web view opens this.
    public var followUp: URL? {
        self == .baidu ? URL(string: "https://passport.baidu.com/v3/login/api/auth/?return_type=5&tpl=netdisk&u=https%3A%2F%2Fpan.baidu.com%2Fdisk%2Fhome")! : nil
    }

    /// The sign-in the page holds, or nil while it's still signing in.
    public func result(cookies: [HTTPCookie], stored: String? = nil) -> Result? {
        switch self {
        case .quark, .uc:
            let fields = Self.fields(cookies, domain: self == .quark ? "quark.cn" : "uc.cn")
            guard fields["__pus"]?.isEmpty == false else { return nil }
            return .cookie(Self.join(fields))
        case .baidu:
            let fields = Self.fields(cookies, domain: "baidu.com", preferring: "pan.baidu.com")
            guard fields["BDUSS"]?.isEmpty == false, fields["STOKEN"]?.isEmpty == false else { return nil }
            return .cookie(Self.join(fields, only: ["BDUSS", "STOKEN", "PTOKEN"]))
        case .aliyun:
            guard let data = stored?.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let token = json["refresh_token"] as? String, !token.isEmpty else { return nil }
            return .refreshToken(token)
        case .yun139:
            // "Basic <base64 of pc:account:token>", which the page sets once the account has signed in.
            let value = Self.fields(cookies, domain: "139.com")["authorization"] ?? stored
            return value.flatMap { AlohaYun139Files.Authorization($0) }.map { .cookie($0.text) }
        }
    }

    /// Signed in, but a cookie the drive needs is still missing (Baidu before its drive's STOKEN).
    public func needsFollowUp(cookies: [HTTPCookie]) -> Bool {
        guard self == .baidu else { return false }
        let fields = Self.fields(cookies, domain: "baidu.com")
        return fields["BDUSS"]?.isEmpty == false && fields["STOKEN"]?.isEmpty != false
    }

    /// Quark's page signs in inside a frame from uop.quark.cn, which hands the approved ticket (`st`) to
    /// the page; the page then sends it to /account/info in the background. The web view watches for it.
    public var catchesTicket: Bool { self == .quark }

    /// Quark's approved sign-in ticket (`st`) in an address the page opens; it also yields the mobile
    /// ticket FTY's player needs, as after scanning a code.
    public func serviceTicket(in url: URL) -> String? {
        guard self == .quark, let host = url.host, host == "quark.cn" || host.hasSuffix(".quark.cn"),
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "st" })?.value,
              !value.isEmpty else { return nil }
        return value
    }

    /// Unexpired cookies of the domain by name. A subdomain's cookie wins over the domain's, and the
    /// `preferring` host's over every other: Baidu sets STOKEN for the passport and for the drive,
    /// and the drive's is the one its API takes.
    static func fields(_ cookies: [HTTPCookie], domain: String, preferring preferred: String? = nil) -> [String: String] {
        var fields: [String: String] = [:]
        let now = Date()
        let matching = cookies.compactMap { cookie -> (String, HTTPCookie)? in
            let host = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            guard host == domain || host.hasSuffix("." + domain), cookie.expiresDate.map({ $0 > now }) ?? true else { return nil }
            return (host, cookie)
        }
        func rank(_ host: String) -> Int { host == preferred ? 2 : host == domain ? 0 : 1 }
        for (_, cookie) in matching.sorted(by: { rank($0.0) < rank($1.0) }) where !cookie.value.isEmpty { fields[cookie.name] = cookie.value }
        return fields
    }

    static func join(_ fields: [String: String], only names: Set<String>? = nil) -> String {
        fields.filter { names?.contains($0.key) ?? true }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    static let desktop = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
}

// MARK: - Xunlei SMS sign-in (XunleiSignIn.swift:6-139)

public struct AlohaXunleiAccount: Codable, Equatable, Sendable {
    public var deviceId: String
    public var deviceSign: String
    public var peerId: String
    /// The Android app the tokens were issued to; the bundles ignore a sign-in made for another.
    public var authVersion = AlohaXunleiSignIn.authVersion
    public var authPackage = AlohaXunleiSignIn.packageName
    public var authClientId = AlohaXunleiSignIn.clientID
    public var mobile: String?
    public var accessToken: String?
    public var refreshToken: String?
    public var tokenType: String?
    public var userId: String?
    /// When the access token expires, in milliseconds since 1970, as the bundles keep it.
    public var expireTime: Double?
}

/// Xunlei's sign-in with a code texted to the phone, made as its Android app (the identity the wexfnw bundles use,
/// so the tokens work there).
public enum AlohaXunleiSignIn {
    static let clientID = "Xp6vsxz_7IYVw2BB"
    static let clientSecret = "Xp6vsy4tN9toTVdMSpomVdXpRmES"
    static let packageName = "com.xunlei.downloadprovider"
    static let clientVersion = "25.0.6.30"
    static let authVersion = "downloadprovider-25.0.6.30"
    static let appID = "40"
    static let sdkVersion = "513006"
    static let deviceSignKey = "34a062aaa22f906fca4fefe9fb3a3021"
    private static let loginAgent = "android-ok-http-client/xl-acc-sdk/version-5.1.3.\(sdkVersion)"
    private static let tokenAgent = "ANDROID-\(packageName)/\(clientVersion) netWorkType/WIFI appid/\(appID) deviceName/Android_Android "
        + "deviceModel/Android OSVersion/10 protocolVersion/301 platformVersion/10 sdkVersion/\(sdkVersion) Oauth2Client/0.9 (Linux 4_14_186-g844fd19c60e0) (JAVA 0)"

    /// A code on its way to the phone; `signIn` completes it.
    public struct Challenge: Sendable {
        public let account: AlohaXunleiAccount
        let creditKey: String
        let token: String
        let deviceSign: String?
    }

    /// A mainland China mobile number, without spaces or +86; nil for anything else.
    public static func normalized(_ mobile: String) -> String? {
        var digits = mobile.filter { !$0.isWhitespace && $0 != "-" }
        if digits.hasPrefix("+86") { digits.removeFirst(3) } else if digits.hasPrefix("86"), digits.count == 13 { digits.removeFirst(2) }
        return digits.count == 11 && digits.hasPrefix("1") && digits.allSatisfy(\.isASCII) && digits.allSatisfy(\.isNumber) ? digits : nil
    }

    /// Asks Xunlei to text a code to `mobile`, from a new device.
    public static func sendCode(to mobile: String, session: URLSession = .shared) async throws -> Challenge {
        guard let mobile = normalized(mobile) else { throw AlohaDriveError.message("Enter a mainland China mobile number.") }
        var account = newDevice()
        account.mobile = mobile
        var body = login(account, sequence: "1000003")
        body["mobile"] = mobile; body["register"] = "0"
        let answer = try await post("https://xluser-ssl.xunlei.com/xluser.core.login/v3/sendsms", body, agent: loginAgent, session: session)
        try check(answer)
        return Challenge(account: account, creditKey: answer["creditkey"] as? String ?? "", token: answer["token"] as? String ?? "",
                         deviceSign: answer["deviceid"] as? String ?? answer["deviceId"] as? String)
    }

    /// Signs in with the texted code: the session it opens becomes the tokens the bundles use.
    public static func signIn(_ challenge: Challenge, code: String, session: URLSession = .shared) async throws -> AlohaXunleiAccount {
        var account = challenge.account
        var body = login(account, sequence: "1000004")
        body["mobile"] = account.mobile ?? ""; body["creditkey"] = challenge.creditKey; body["token"] = challenge.token
        body["smsCode"] = code.trimmingCharacters(in: .whitespacesAndNewlines); body["register"] = "0"
        if let sign = challenge.deviceSign, !sign.isEmpty { body["devicesign"] = sign }
        let answer = try await post("https://xluser-ssl.xunlei.com/xluser.core.login/v3/smslogin", body, agent: loginAgent, session: session)
        try check(answer)
        guard let signin = answer["sessionID"] as? String ?? answer["session_id"] as? String, !signin.isEmpty else {
            throw AlohaDriveError.message("Sign-in was approved, but the drive didn't return a login. Try again.")
        }
        let tokens = try await post("https://xluser-ssl.xunlei.com/v1/auth/signin/token",
                                    ["client_id": clientID, "client_secret": clientSecret, "provider": "access_end_point_token", "signin_token": signin],
                                    agent: tokenAgent, device: account.deviceId, session: session)
        guard let access = tokens["access_token"] as? String, !access.isEmpty, let refresh = tokens["refresh_token"] as? String, !refresh.isEmpty else {
            throw AlohaDriveError.message(tokens["error_description"] as? String ?? tokens["error"] as? String
                                      ?? "Sign-in was approved, but the drive didn't return a login. Try again.")
        }
        account.accessToken = access; account.refreshToken = refresh
        account.tokenType = tokens["token_type"] as? String
        account.userId = tokens["user_id"] as? String ?? tokens["sub"] as? String
        let lifetime = (tokens["expires_in"] as? NSNumber)?.doubleValue ?? 7200
        account.expireTime = (Date().timeIntervalSince1970 + lifetime) * 1000
        return account
    }

    static func newDevice() -> AlohaXunleiAccount {
        let id = randomID()
        return AlohaXunleiAccount(deviceId: id, deviceSign: deviceSign(id), peerId: randomID())
    }

    /// The device's signature, as the Android app makes it from its ID.
    static func deviceSign(_ id: String) -> String {
        "div101.\(id)" + MD5.hex(AlohaDriveSHA1.hex(Data((id + packageName + appID + deviceSignKey).utf8)))
    }

    private static func randomID() -> String { (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased().prefix(32).description }

    private static func login(_ account: AlohaXunleiAccount, sequence: String) -> [String: String] {
        ["protocolVersion": "301", "sequenceNo": sequence, "platformVersion": "10", "isCompressed": "0", "appid": appID,
         "clientVersion": clientVersion, "peerID": account.peerId, "appName": "ANDROID-\(packageName)", "sdkVersion": sdkVersion,
         "devicesign": account.deviceSign, "netWorkType": "WIFI", "providerName": "NONE", "deviceModel": "Android",
         "deviceName": "Android_Android", "OSVersion": "10", "hl": "zh-CN", "creditkey": ""]
    }

    /// Xunlei's own words when it refuses (a wrong code, too many texts), else the step that failed.
    private static func check(_ answer: [String: Any]) throws {
        let code = (answer["errorCode"] as? NSNumber)?.intValue ?? Int(answer["errorCode"] as? String ?? "") ?? 0
        guard code != 0 else { return }
        let message = answer["errorDesc"] as? String ?? answer["errorMessage"] as? String ?? answer["error"] as? String
        throw AlohaDriveError.message(message.flatMap { $0.isEmpty ? nil : $0 } ?? String(format: "Xunlei refused the sign-in (%@).", String(code)))
    }

    private static func post(_ address: String, _ body: [String: String], agent: String, device: String? = nil,
                             session: URLSession) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json;charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        if let device {
            request.setValue(device, forHTTPHeaderField: "X-Device-Id")
            request.setValue(clientID, forHTTPHeaderField: "X-Client-Id")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw AlohaDriveError.message(String(format: "The source %@ returned HTTP %lld.", request.url?.host ?? "", status))
        }
        return object
    }
}
