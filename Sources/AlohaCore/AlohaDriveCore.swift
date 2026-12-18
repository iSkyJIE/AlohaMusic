import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Cloud drives (Yingxia 点播源页「网盘」段, ported)
//
// Yingxia's drive section is `driveSection`
// (App/SourcesLibraryView.swift:471-544), second in the page's
// section order — subscriptions, drives, local files, accounts,
// live, music, manga, novels, manage
// (App/SourcesLibraryView.swift:169-179). This file is the core
// behind it: the ten providers (App/CloudDriveView.swift:421-546),
// the accounts (Sources/TVCore/CloudDriveAccounts.swift:5-138),
// the file model and dispatch (Sources/TVCore/CloudFiles.swift:
// 59-321) and the AList server store (Sources/TVCore/AList.swift:
// 6-174), adapted to Aloha:
//
// - Names carry the `AlohaDrive`/`AlohaAList` prefix; nothing
//   here collides with the music-server types (`MusicServers` is
//   Subsonic only, not AList — checked, not reused).
// - Accounts and AList servers (passwords included) live in the
//   Keychain through the existing `MusicServerKeychain` blob
//   store, one item each, as Yingxia's `SecretVault` kept them
//   (CloudDriveAccounts.swift:103-122, AList.swift:72-85). No
//   plaintext fallback. Field names are Yingxia's, so a saved
//   JSON reads the same.
// - Aliyun Drive and Xunlei sign in but have no file browsing in
//   Yingxia either (`filesDrive` nil, SourcesLibraryView.swift:
//   1950-1962): their tiles only sign in/out. The other eight
//   browse and play audio originals; video is not played (Aloha
//   has no film player — the UI says so).
// - Server kinds (AList.swift:20-32): AList/OpenList, WebDAV,
//   SMB, Emby/Jellyfin and Plex are ported (WebDAV.swift in
//   AlohaDriveClients.swift; Emby.swift/Plex.swift in
//   AlohaDriveMediaServers.swift; SMB.swift in AlohaDriveSMB.swift,
//   SMB 2 self-written — Yingxia's Vendor/SMBClient is not in the
//   local clone and Aloha takes no third-party library). The Add
//   Server form auto-detects in Yingxia's order SMB -> AList ->
//   Emby -> Plex -> WebDAV (CloudFilesView.swift:762-800; fnOS
//   between Emby and Plex is NOT ported: a saved fnOS server says
//   so plainly instead of pretending to browse. Stated gap).

/// One file or folder in a drive (Yingxia `CloudFile`,
/// CloudFiles.swift:5-57; artwork/title/watched dropped — those
/// are media-server fields Aloha does not port).
public struct AlohaDriveFile: Identifiable, Hashable, Codable, Sendable {
    /// Quark, UC, Guangya: the drive's file id. 115: a folder's
    /// id, a file's pick code. Baidu, AList: the full path.
    /// Tianyi, 123pan, Yun139: the id (123pan's carries its etag
    /// bundle, Pan123Files.swift:65-74).
    public let id: String
    public let name: String
    public let isFolder: Bool
    public let size: Int64
    public let modified: Date?
    public init(id: String, name: String, isFolder: Bool, size: Int64 = 0, modified: Date? = nil) {
        self.id = id; self.name = name; self.isFolder = isFolder; self.size = size; self.modified = modified
    }

    public enum Kind: Sendable { case folder, video, audio, image, subtitle, other }
    public var kind: Kind { isFolder ? .folder : Self.kind(of: name) }
    public var isPlayable: Bool { kind == .video || kind == .audio }

    /// Yingxia `CloudFile.kind(of:)` (CloudFiles.swift:35-44).
    public static func kind(of name: String) -> Kind {
        switch (name as NSString).pathExtension.lowercased() {
        case "mp4", "m4v", "mov", "mkv", "ts", "m2ts", "mts", "avi", "flv", "f4v", "wmv", "webm", "rmvb", "rm",
             "mpg", "mpeg", "3gp", "vob", "m3u8", "iso": .video
        case "mp3", "m4a", "aac", "flac", "wav", "aif", "aiff", "ape", "ogg", "opus", "wma": .audio
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "bmp": .image
        case "srt", "ass", "ssa", "vtt", "sub": .subtitle
        default: .other
        }
    }

    /// Containers AVPlayer opens as they are (Yingxia
    /// `CloudFile.playsNatively`, CloudFiles.swift:50-53). Audio
    /// outside this set (ape/ogg/opus/wma) does not play here.
    public static func playsNatively(_ name: String) -> Bool {
        ["mp4", "m4v", "mov", "ts", "m2ts", "mts", "m3u8", "mp3", "m4a", "aac", "flac", "wav", "aif", "aiff"]
            .contains((name as NSString).pathExtension.lowercased())
    }

    /// Folders first, then names in Finder order (CloudFiles.swift:55-57).
    public static func arranged(_ files: [AlohaDriveFile]) -> [AlohaDriveFile] {
        files.sorted { $0.isFolder != $1.isFolder ? $0.isFolder : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// The ten drives (Yingxia `CloudProvider`,
/// App/CloudDriveView.swift:421-546), in tile order.
public enum AlohaDriveProvider: String, Identifiable, CaseIterable, Sendable {
    case quark, uc, pan115, tianyi, pan123, guangya, yun139, baidu, aliyun, xunlei
    public var id: String { rawValue }

    /// English name for core errors; the UI localizes its own
    /// copy (CloudDriveView.swift:424-437).
    public var englishName: String {
        switch self {
        case .quark: "Quark"
        case .uc: "UC"
        case .pan115: "115 Cloud"
        case .tianyi: "Tianyi Cloud"
        case .pan123: "123pan"
        case .guangya: "Guangya Cloud"
        case .yun139: "China Mobile Cloud"
        case .baidu: "Baidu Netdisk"
        case .aliyun: "Aliyun Drive"
        case .xunlei: "Xunlei"
        }
    }

    /// Quark, UC and China Mobile Cloud sign in on their web
    /// page; Xunlei with a texted code; every other sign-in is a
    /// code to scan (CloudDriveView.swift:478-485). On iPhone the
    /// web drives also offer the scan code for another phone
    /// (CloudDriveView.swift:579-592), except Yun139, which has
    /// no code (`qrDrive` nil).
    public var signsInOnWeb: Bool { self == .quark || self == .uc || self == .yun139 }
    public var qrDrive: AlohaDriveQRLogin.Drive? { AlohaDriveQRLogin.Drive(rawValue: rawValue) }
    public var webSignIn: AlohaDriveWebSignIn? { AlohaDriveWebSignIn(rawValue: rawValue) }

    /// The drive whose files a signed-in tile opens; nil for
    /// Aliyun Drive and Xunlei, which only lend their sign-ins
    /// (SourcesLibraryView.swift:1950-1962).
    public var filesTarget: AlohaDriveTarget? {
        switch self {
        case .quark: .quark
        case .uc: .uc
        case .pan115: .pan115
        case .tianyi: .tianyi
        case .pan123: .pan123
        case .guangya: .guangya
        case .yun139: .yun139
        case .baidu: .baidu
        case .aliyun, .xunlei: nil
        }
    }

    /// CloudDriveView.swift:494-509.
    public func isSignedIn(_ accounts: AlohaDriveAccounts) -> Bool {
        let value: String
        switch self {
        case .quark: value = accounts.quarkCookie
        case .uc: value = accounts.ucCookie
        case .baidu: value = accounts.baiduCookie ?? ""
        case .pan115: value = accounts.pan115Cookie ?? ""
        case .tianyi: value = accounts.tianyiToken ?? ""
        case .pan123: value = accounts.pan123Token ?? ""
        case .yun139: value = accounts.yun139Authorization ?? ""
        case .guangya: value = accounts.guangya?.refreshToken ?? ""
        case .aliyun: value = accounts.token
        case .xunlei: value = accounts.xunlei?.refreshToken ?? ""
        }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// CloudDriveView.swift:510-530. Guangya's and Xunlei's
    /// sign-ins are structured accounts; this only clears them.
    public func set(_ cookie: String, in accounts: inout AlohaDriveAccounts) {
        switch self {
        case .quark:
            if accounts.quarkCookie != cookie { accounts.quarkServiceTicket = nil }
            accounts.quarkCookie = cookie
        case .uc: accounts.ucCookie = cookie
        case .baidu: accounts.baiduCookie = cookie.isEmpty ? nil : cookie
        case .pan115: accounts.pan115Cookie = cookie.isEmpty ? nil : cookie
        case .tianyi: accounts.tianyiToken = cookie.isEmpty ? nil : cookie
        case .pan123: accounts.pan123Token = cookie.isEmpty ? nil : cookie
        case .yun139: accounts.yun139Authorization = cookie.isEmpty ? nil : cookie
        case .aliyun: accounts.token = cookie
        case .guangya: if cookie.isEmpty { accounts.guangya = nil }
        case .xunlei: if cookie.isEmpty { accounts.xunlei = nil }
        }
    }

    public func clear(_ accounts: inout AlohaDriveAccounts) {
        set("", in: &accounts)
        if self == .uc { accounts.ucToken = "" }
    }
}

/// The saved sign-ins (Yingxia `CloudDriveAccounts`,
/// CloudDriveAccounts.swift:5-30; `wexPreferences` dropped — it
/// is the plugin hosts' copy, Aloha has no such host here).
public struct AlohaDriveAccounts: Codable, Sendable {
    public var quarkCookie = ""
    public var quarkServiceTicket: String?
    public var ucCookie = ""
    public var ucToken = ""
    /// Aliyun Drive refresh token; plugins read it as `token`.
    public var token = ""
    public var baiduCookie: String?
    public var pan115Cookie: String?
    public var tianyiToken: String?
    public var pan123Token: String?
    public var yun139Authorization: String?
    public var guangya: AlohaGuangyaAccount?
    public var xunlei: AlohaXunleiAccount?
    public init() {}

    /// Posted when the saved accounts or servers change (Yingxia
    /// `CloudFiles.drivesChanged`, CloudFiles.swift:149).
    public static let changed = Notification.Name("AlohaDriveAccountsChanged")

    private static let keychain = MusicServerKeychain(service: "cloud-drive-accounts")
    private static let blobKey = "accounts"

    public static func load() throws -> Self {
        guard let text = keychain.password(for: blobKey), let data = Data(base64Encoded: text) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    public func save() throws {
        let data = try JSONEncoder().encode(self)
        try Self.keychain.setPassword(data.base64EncodedString(), for: Self.blobKey)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// Keeps a QR sign-in as the account (the credentials half of
    /// Yingxia's `CloudQRLoginView` save, App/CloudQRLoginView.swift)
    /// and a web sign-in as `WebSignIn.save` did
    /// (WebSignIn.swift:135-164, Bilibili dropped).
    public mutating func apply(_ credentials: AlohaDriveQRLogin.Credentials, drive: AlohaDriveQRLogin.Drive) {
        switch drive {
        case .quark:
            quarkCookie = credentials.cookie
            quarkServiceTicket = credentials.serviceTicket
        case .uc: ucCookie = credentials.cookie
        case .baidu: baiduCookie = credentials.cookie
        case .pan115: pan115Cookie = credentials.cookie
        case .tianyi: tianyiToken = credentials.accessToken ?? credentials.cookie
        case .pan123: pan123Token = credentials.accessToken ?? credentials.cookie
        case .guangya:
            guangya = AlohaGuangyaAccount(accessToken: credentials.accessToken ?? "",
                                          refreshToken: credentials.refreshToken ?? credentials.cookie)
        case .aliyun: token = credentials.refreshToken ?? credentials.cookie
        }
    }

    public mutating func apply(_ result: AlohaDriveWebSignIn.Result, service: AlohaDriveWebSignIn,
                               ticket: String? = nil) async {
        switch result {
        case .cookie(let cookie):
            switch service {
            case .quark:
                quarkCookie = cookie
                quarkServiceTicket = nil
                if let ticket {
                    quarkServiceTicket = try? await AlohaDriveQRLogin.quarkMobileTicket(ticket, cookie: cookie)
                }
            case .uc: ucCookie = cookie
            case .baidu: baiduCookie = cookie
            case .yun139: yun139Authorization = cookie
            case .aliyun: break
            }
        case .refreshToken(let refresh):
            token = refresh
        }
    }
}

/// An AList (or OpenList) server (Yingxia `AListServer`,
/// AList.swift:6-67; `kind` kept for the saved shape, only
/// `.alist` is produced here).
public struct AlohaAListServer: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var address: String
    public var root: String
    public var username: String
    public var password: String
    public var folderPassword: String
    public var kind: Kind?
    public enum Kind: String, Codable, Sendable { case alist, webdav, emby, fnos, plex, smb }
    /// AList.swift:21-32. Nil kind is a server saved before
    /// WebDAV could be added, which is AList.
    public var isWebDAV: Bool { kind == .webdav }
    public var isSMB: Bool { kind == .smb }
    public var isEmby: Bool { kind == .emby }
    public var isFnOS: Bool { kind == .fnos }
    public var isPlex: Bool { kind == .plex }
    public var isMediaLibrary: Bool { isEmby || isFnOS || isPlex }

    public init(id: String = UUID().uuidString, name: String, address: String, root: String = "/",
                username: String = "", password: String = "", folderPassword: String = "", kind: Kind? = nil) {
        self.id = id; self.name = name; self.address = address; self.root = root
        self.username = username; self.password = password; self.folderPassword = folderPassword; self.kind = kind
    }

    /// The servers a TVBox AList configuration lists
    /// (AList.swift:43-60), so a pasted configuration's servers
    /// can be added the same way.
    public static func list(from data: Data) -> [AlohaAListServer]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let wrapper = (json as? [String: Any]).flatMap { $0["sites"] == nil && $0["lives"] == nil ? $0 : nil }
        let entries = json as? [[String: Any]] ?? wrapper?["drives"] as? [[String: Any]]
        let servers = (entries ?? []).compactMap { entry -> AlohaAListServer? in
            guard let text = entry["server"] as? String, let url = try? AlohaDriveWebAddress.resolve(text),
                  var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            let path = (entry["path"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? parts.path
            parts.path = ""; parts.query = nil; parts.fragment = nil
            guard let address = parts.string else { return nil }
            let login = entry["login"] as? [String: Any]
            return AlohaAListServer(name: (entry["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? url.host() ?? text,
                                    address: address, root: Self.folder(path),
                                    username: login?["username"] as? String ?? "",
                                    password: login?["password"] as? String ?? "",
                                    folderPassword: entry["password"] as? String ?? "")
        }
        return servers.isEmpty ? nil : servers
    }

    /// "/" or "/a/b", without a trailing slash (AList.swift:63-66).
    static func folder(_ path: String) -> String {
        let parts = path.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        return "/" + parts.joined(separator: "/")
    }
}

/// The saved AList servers, passwords included, in the Keychain
/// (Yingxia `AListServers`, AList.swift:72-174; iCloud sync of
/// the passwordless shape is not ported).
public enum AlohaAListServers {
    private static let keychain = MusicServerKeychain(service: "cloud-files-servers")
    private static let blobKey = "servers"
    public static let changed = Notification.Name("AlohaAListServersChanged")

    public static func load() -> [AlohaAListServer] {
        guard let text = keychain.password(for: blobKey), let data = Data(base64Encoded: text) else { return [] }
        return (try? JSONDecoder().decode([AlohaAListServer].self, from: data)) ?? []
    }

    public static func save(_ servers: [AlohaAListServer]) throws {
        if servers.isEmpty {
            try keychain.setPassword(nil, for: blobKey)
        } else {
            try keychain.setPassword(try JSONEncoder().encode(servers).base64EncodedString(), for: blobKey)
        }
        NotificationCenter.default.post(name: AlohaDriveAccounts.changed, object: nil)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Adds servers, or updates the saved one at the same address
    /// and folder (AList.swift:105-119).
    @discardableResult
    public static func add(_ servers: [AlohaAListServer]) throws -> [AlohaAListServer] {
        var saved = load(), result: [AlohaAListServer] = []
        for var server in servers {
            if let index = saved.firstIndex(where: { $0.address == server.address && $0.root == server.root }) {
                server.id = saved[index].id
                saved[index] = server
            } else { saved.append(server) }
            result.append(server)
        }
        try save(saved)
        return result
    }

    public static func update(_ server: AlohaAListServer) throws {
        var saved = load()
        guard let index = saved.firstIndex(where: { $0.id == server.id }) else { return }
        saved[index] = server
        try save(saved)
    }

    public static func remove(_ id: String) throws {
        try save(load().filter { $0.id != id })
    }
}

/// Where browsing happens: a signed-in drive or a saved AList
/// server (Yingxia `CloudFilesDrive`, CloudFiles.swift:60-132;
/// local folders are Aloha's existing local library, not here).
public enum AlohaDriveTarget: Hashable, Identifiable, Sendable {
    case quark, uc, pan115, baidu, tianyi, pan123, guangya, yun139, alist(AlohaAListServer)
    public var id: String { key }
    public var key: String {
        switch self {
        case .quark: "quark"
        case .uc: "uc"
        case .pan115: "pan115"
        case .baidu: "baidu"
        case .tianyi: "tianyi"
        case .pan123: "pan123"
        case .guangya: "guangya"
        case .yun139: "yun139"
        case .alist(let server): "alist." + server.id
        }
    }
    public var englishName: String {
        switch self {
        case .alist(let server): server.name
        default: AlohaDriveProvider(rawValue: key)?.englishName ?? key
        }
    }
    public var provider: AlohaDriveProvider? { AlohaDriveProvider(rawValue: key) }
    public var isAList: Bool { if case .alist = self { true } else { false } }
    /// The saved server behind a server target (AList or WebDAV;
    /// the case keeps its name so saved track refs still read).
    public var server: AlohaAListServer? { if case .alist(let server) = self { server } else { nil } }

    /// Whether `file` plays here: audio AVPlayer opens as stored.
    /// Yingxia also transcodes video (CloudFiles.swift:96-110);
    /// Aloha has no film player, so video never plays here.
    public func plays(_ file: AlohaDriveFile) -> Bool {
        file.kind == .audio && AlohaDriveFile.playsNatively(file.name)
    }

    /// The folder browsing starts in (CloudFiles.swift:113-131).
    public var root: String {
        if case .alist(let server) = self { return server.root }
        switch self {
        case .baidu: return "/"
        case .tianyi: return AlohaTianyiFiles.root
        case .yun139: return AlohaYun139Files.root
        default: return "0"
        }
    }
}

/// Yingxia `CloudFilesError` (CloudFiles.swift:134-145) plus the
/// `TVError` cases the clients throw, in one error. English
/// text, as the core's other errors; the UI shows it as-is.
public enum AlohaDriveError: LocalizedError, Equatable, Sendable {
    case signInRequired(String)
    case passwordRequired
    case unsupportedFormat(String)
    case message(String)
    case http(Int)
    case invalidURL
    public var errorDescription: String? {
        switch self {
        case .signInRequired(let drive): "Sign in to \(drive) to browse its files."
        case .passwordRequired: "This folder is protected by a password."
        case .unsupportedFormat(let type): "Apple devices can't play \(type.uppercased()) files."
        case .message(let text): text
        case .http(let status): "The server returned HTTP \(status)."
        case .invalidURL: "That address is not valid."
        }
    }
}

/// A file's own link and the headers it wants (Yingxia
/// `CloudStreams.Source`).
public struct AlohaDriveLink: Sendable {
    public let url: URL
    public let headers: [String: String]
    public let length: Int
    public let name: String
    public init(url: URL, headers: [String: String], length: Int, name: String) {
        self.url = url; self.headers = headers; self.length = length; self.name = name
    }
}

/// Browsing drives and AList servers, and getting a file's link
/// (Yingxia `CloudFiles.list`/`source`, CloudFiles.swift:186-205,
/// 262-290; the `tvbox-files:` channel/stream machinery is the
/// film player's and is not ported).
public enum AlohaDriveFiles {
    public static func list(_ target: AlohaDriveTarget, folder: String, password: String? = nil) async throws -> [AlohaDriveFile] {
        let files: [AlohaDriveFile]
        switch target {
        case .quark: files = try await AlohaQuarkFiles.quark.list(folder)
        case .uc: files = try await AlohaQuarkFiles.uc.list(folder)
        case .pan115: files = try await AlohaPan115Files.shared.list(folder)
        case .baidu: files = try await AlohaBaiduFiles.shared.list(folder)
        case .tianyi: files = try await AlohaTianyiFiles.shared.list(folder)
        case .pan123: files = try await AlohaPan123Files.shared.list(folder)
        case .guangya: files = try await AlohaGuangyaFiles.shared.list(folder)
        case .yun139: files = try await AlohaYun139Files.shared.list(folder)
        case .alist(let server):
            // CloudFiles.swift:186-205 dispatch, by kind.
            if server.isWebDAV {
                files = try await AlohaWebDAV.shared.list(server, path: folder)
            } else if server.isSMB {
                files = try await AlohaSMB.shared.list(server, path: folder)
            } else if server.isEmby {
                files = try await AlohaEmby.shared.list(server, id: folder)
            } else if server.isPlex {
                files = try await AlohaPlex.shared.list(server, id: folder)
            } else if let kind = server.kind, kind != .alist {
                throw AlohaDriveError.message("\(server.name): \(kind.rawValue) servers are not supported in Aloha yet.")
            } else {
                files = try await AlohaAList.shared.list(server, path: folder, password: password)
            }
        }
        return AlohaDriveFile.arranged(files)
    }

    /// The file's own link (original bytes, with its headers).
    public static func link(_ target: AlohaDriveTarget, file: AlohaDriveFile) async throws -> AlohaDriveLink {
        switch target {
        case .quark: return try await AlohaQuarkFiles.quark.original(file.id, name: file.name)
        case .uc: return try await AlohaQuarkFiles.uc.original(file.id, name: file.name)
        case .pan115: return try await AlohaPan115Files.shared.link(file.id, name: file.name)
        case .baidu: return try await AlohaBaiduFiles.shared.original(file.id, name: file.name)
        case .tianyi: return try await AlohaTianyiFiles.shared.link(file.id, name: file.name)
        case .pan123: return try await AlohaPan123Files.shared.link(file.id, name: file.name)
        case .guangya: return try await AlohaGuangyaFiles.shared.link(file.id, name: file.name)
        case .yun139: return try await AlohaYun139Files.shared.link(file.id, name: file.name)
        case .alist(let server):
            if server.isWebDAV { return try await AlohaWebDAV.shared.link(server, path: file.id, name: file.name) }
            if server.isSMB { return try await AlohaSMB.shared.link(server, path: file.id, name: file.name) }
            if server.isEmby { return try await AlohaEmby.shared.link(server, id: file.id, name: file.name) }
            if server.isPlex { return try await AlohaPlex.shared.link(server, id: file.id, name: file.name) }
            if let kind = server.kind, kind != .alist {
                throw AlohaDriveError.message("\(server.name): \(kind.rawValue) servers are not supported in Aloha yet.")
            }
            return try await AlohaAList.shared.link(server, path: file.id, name: file.name)
        }
    }
}

// MARK: - Playback

/// A drive audio file as a track the player plays from where it
/// lives, like a server/local song (`PlaylistTrack.isOwn` keys
/// off `catalogIDs[.server]`, MusicOwnLibraries.swift:73-78).
/// The ref is `aloha-drive/<base64url JSON>` naming the target
/// and file; `selection(for:)` resolves it to the file's link
/// with its headers.
///
/// Wiring (parent, two small edits in existing files):
/// 1. `MusicOwnPlayback.selection` (MusicOwnLibraries.swift:168)
///    must ask here first:
///    `if let stream = try await AlohaDrivePlayback.selection(for: track) { return stream }`
/// 2. The own-track mount (PlayerViewModel.swift, `isOwn` branch)
///    must pass headers, as the sourced branch already does:
///    `AVURLAsset(url: stream.url, options: stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])`
///    Without (2), Quark/UC/Baidu/115 links (cookie/referer) are
///    refused by their CDNs. Without (1), the tap fails as an
///    unknown music server. Neither edit is in this file's scope.
public enum AlohaDrivePlayback {
    public struct Ref: Codable, Sendable {
        public var targetKey: String
        public var fileID: String
        public var name: String
        public init(targetKey: String, fileID: String, name: String) {
            self.targetKey = targetKey; self.fileID = fileID; self.name = name
        }
    }

    public static let refPrefix = "aloha-drive/"

    public static func track(_ file: AlohaDriveFile, in target: AlohaDriveTarget) -> PlaylistTrack {
        let ref = Ref(targetKey: target.key, fileID: file.id, name: file.name)
        let encoded = (try? JSONEncoder().encode(ref))?.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "") ?? ""
        let title = (file.name as NSString).deletingPathExtension
        return PlaylistTrack(
            videoId: "aloha-drive:\(target.key):\(file.id)",
            title: title.isEmpty ? file.name : title,
            artist: target.englishName,
            catalogIDs: [.server: refPrefix + encoded],
            album: target.englishName)
    }

    public static func ref(for track: PlaylistTrack) -> Ref? {
        guard let value = track.catalogIDs?[.server], value.hasPrefix(refPrefix) else { return nil }
        var text = String(value.dropFirst(refPrefix.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text) else { return nil }
        return try? JSONDecoder().decode(Ref.self, from: data)
    }

    /// The target a ref names; an AList server is read back from
    /// the saved servers by id (its password never rides in a
    /// track, as server covers never carry theirs).
    public static func target(for ref: Ref) -> AlohaDriveTarget? {
        if ref.targetKey.hasPrefix("alist.") {
            let id = String(ref.targetKey.dropFirst("alist.".count))
            return AlohaAListServers.load().first { $0.id == id }.map(AlohaDriveTarget.alist)
        }
        return AlohaDriveProvider(rawValue: ref.targetKey)?.filesTarget
    }

    /// How a drive track plays, in the shape
    /// `MusicOwnPlayback.selection` returns. Nil when the track
    /// is not a drive track.
    public static func selection(for track: PlaylistTrack) async throws -> ResolvedSourceStream? {
        guard let ref = ref(for: track) else { return nil }
        guard let target = target(for: ref) else { throw SourceError.authRequired }
        let file = AlohaDriveFile(id: ref.fileID, name: ref.name, isFolder: false)
        let link = try await AlohaDriveFiles.link(target, file: file)
        return ResolvedSourceStream(url: link.url, headers: link.headers, upstream: target.englishName)
    }
}

// MARK: - Pins (Yingxia `CloudPins`, Sources/TVCore/CloudPins.swift:6-28)

/// Cloud files and folders kept at the top of their folder's
/// list (CloudFilesView.swift:285-336,350-363). Scoped by
/// target + folder + file id, so an item of another drive or
/// folder with the same id stays on its own. Playback still
/// steps through the folder's own order: only the shown list
/// is arranged (CloudFilesView.swift:149,345-348).
public enum AlohaDrivePins {
    public static let changed = Notification.Name("AlohaDrivePinsChanged")
    private static let storageKey = "cloudPins.v1"

    public static func key(target: AlohaDriveTarget, folder: String, file: AlohaDriveFile) -> String {
        target.key + "|" + folder + "|" + file.id
    }
    public static func keys(defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: storageKey) ?? [])
    }
    public static func contains(target: AlohaDriveTarget, folder: String, file: AlohaDriveFile,
                                defaults: UserDefaults = .standard) -> Bool {
        keys(defaults: defaults).contains(key(target: target, folder: folder, file: file))
    }
    /// Pins or unpins; returns whether it is pinned now.
    @discardableResult
    public static func toggle(target: AlohaDriveTarget, folder: String, file: AlohaDriveFile,
                              defaults: UserDefaults = .standard) -> Bool {
        var stored = keys(defaults: defaults)
        let itemKey = key(target: target, folder: folder, file: file)
        let pinned: Bool
        if stored.contains(itemKey) { stored.remove(itemKey); pinned = false }
        else { stored.insert(itemKey); pinned = true }
        defaults.set(Array(stored), forKey: storageKey)
        NotificationCenter.default.post(name: changed, object: nil)
        return pinned
    }
    /// The pinned items first, the rest in the drive's own order.
    public static func arrange(_ files: [AlohaDriveFile], target: AlohaDriveTarget, folder: String,
                               pinned: Set<String>? = nil) -> [AlohaDriveFile] {
        let pinnedKeys = pinned ?? keys()
        guard !pinnedKeys.isEmpty else { return files }
        return files.filter { pinnedKeys.contains(key(target: target, folder: folder, file: $0)) }
            + files.filter { !pinnedKeys.contains(key(target: target, folder: folder, file: $0)) }
    }
}

// MARK: - Drive access for sources (Yingxia `DriveAccess`, Sources/TVCore/DriveAccess.swift)
//
// A source reads a drive sign-in by its `ENV` key
// (DriveAccess.swift `keys`); the viewer allows each drive for
// each subscription once, and the answer is kept to revoke
// (App/DriveAccessViews.swift:43-76). Aloha's JS spider has no
// `ENV` yet (JSSpiderClient.swift header: "no drive ENV
// sign-ins"), so nothing is supplied today; this store is the
// gate that supply must go through when it lands: `values`
// hands out only the drives the viewer allowed that
// subscription, never the accounts whole. Wiring the spider's
// `ENV` to `values`/`undecided`/`record` is outside the drive
// files' scope and is stated, not faked.

/// One subscription's answers: the drives its sources may read,
/// and the ones the viewer refused (Yingxia `DriveGrant`).
public struct AlohaDriveGrant: Codable, Hashable, Identifiable, Sendable {
    /// The subscription's address (or the source's own id).
    public var config: String
    /// Its name when the viewer answered, for the access list.
    public var name: String
    public var allowed: Set<String>
    public var denied: Set<String>
    public var id: String { config }
    public init(config: String, name: String, allowed: Set<String> = [], denied: Set<String> = []) {
        self.config = config; self.name = name; self.allowed = allowed; self.denied = denied
    }
    public var allowedProviders: [AlohaDriveProvider] {
        AlohaDriveProvider.allCases.filter { allowed.contains($0.rawValue) }
    }
    public var deniedProviders: [AlohaDriveProvider] {
        AlohaDriveProvider.allCases.filter { denied.contains($0.rawValue) }
    }
}

public enum AlohaDriveAccess {
    /// Posted when an answer is kept or revoked.
    public static let changed = Notification.Name("DriveAccessChanged")
    private static let storageKey = "driveAccessGrants"

    /// The `ENV` keys a source reads a sign-in by, drpy-node's
    /// names where it has one (DriveAccess.swift `keys`).
    /// Guangya and Xunlei lend no sign-in in Yingxia either.
    public static let envKeys: [(key: String, provider: AlohaDriveProvider)] = [
        ("quark_cookie", .quark), ("quark_service_ticket", .quark),
        ("uc_cookie", .uc), ("uc_token", .uc),
        ("ali_token", .aliyun), ("baidu_cookie", .baidu),
        ("pan115_cookie", .pan115), ("tianyi_token", .tianyi),
        ("pan123_token", .pan123), ("yun139_authorization", .yun139),
    ]
    public static func provider(forEnvKey key: String) -> AlohaDriveProvider? {
        envKeys.first { $0.key == key }?.provider
    }

    private static func value(_ key: String, in accounts: AlohaDriveAccounts) -> String {
        switch key {
        case "quark_cookie": accounts.quarkCookie
        case "quark_service_ticket": accounts.quarkServiceTicket ?? ""
        case "uc_cookie": accounts.ucCookie
        case "uc_token": accounts.ucToken
        case "ali_token": accounts.token
        case "baidu_cookie": accounts.baiduCookie ?? ""
        case "pan115_cookie": accounts.pan115Cookie ?? ""
        case "tianyi_token": accounts.tianyiToken ?? ""
        case "pan123_token": accounts.pan123Token ?? ""
        case "yun139_authorization": accounts.yun139Authorization ?? ""
        default: ""
        }
    }

    /// Every subscription the viewer answered for, by name.
    public static func grants(defaults: UserDefaults = .standard) -> [AlohaDriveGrant] {
        let data = defaults.data(forKey: storageKey)
        let grants = data.flatMap { try? JSONDecoder().decode([AlohaDriveGrant].self, from: $0) } ?? []
        return grants.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    public static func grant(config: String, defaults: UserDefaults = .standard) -> AlohaDriveGrant? {
        grants(defaults: defaults).first { $0.config == config }
    }
    private static func store(_ grants: [AlohaDriveGrant], defaults: UserDefaults) {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        defaults.set(try? encoder.encode(grants.sorted { $0.config < $1.config }), forKey: storageKey)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Keeps the viewer's answer for one subscription and drives.
    public static func record(config: String, name: String, providers: [AlohaDriveProvider],
                              allowed: Bool, defaults: UserDefaults = .standard) {
        var all = grants(defaults: defaults)
        var grant = all.first { $0.config == config } ?? AlohaDriveGrant(config: config, name: name)
        for provider in providers {
            if allowed { grant.allowed.insert(provider.rawValue); grant.denied.remove(provider.rawValue) }
            else { grant.denied.insert(provider.rawValue); grant.allowed.remove(provider.rawValue) }
        }
        grant.name = name
        all.removeAll { $0.config == config }
        all.append(grant)
        store(all, defaults: defaults)
    }

    /// Forgets a subscription's answers: its sources ask again
    /// the next time they read a sign-in (DriveAccessViews.swift:43-76).
    public static func revoke(config: String, defaults: UserDefaults = .standard) {
        var all = grants(defaults: defaults)
        guard all.contains(where: { $0.config == config }) else { return }
        all.removeAll { $0.config == config }
        store(all, defaults: defaults)
    }

    /// The sign-ins a subscription may read, by `ENV` key: all a
    /// source gets. Denied and unanswered drives give nothing.
    public static func values(config: String, accounts: AlohaDriveAccounts,
                              defaults: UserDefaults = .standard) -> [String: String] {
        guard let allowed = grant(config: config, defaults: defaults)?.allowed, !allowed.isEmpty else { return [:] }
        var values: [String: String] = [:]
        for entry in envKeys where allowed.contains(entry.provider.rawValue) {
            let value = value(entry.key, in: accounts).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { values[entry.key] = value }
        }
        return values
    }

    /// Drives a source read by key that have no answer yet and a
    /// sign-in to allow: the ones to ask the viewer about
    /// (DriveAccessViews.swift:6-39).
    public static func undecided(config: String, requestedKeys: [String], accounts: AlohaDriveAccounts,
                                 defaults: UserDefaults = .standard) -> [AlohaDriveProvider] {
        let grant = grant(config: config, defaults: defaults)
        var providers: [AlohaDriveProvider] = []
        for key in requestedKeys {
            guard let provider = provider(forEnvKey: key),
                  grant?.allowed.contains(provider.rawValue) != true,
                  grant?.denied.contains(provider.rawValue) != true,
                  !value(key, in: accounts).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !providers.contains(provider) else { continue }
            providers.append(provider)
        }
        return providers
    }
}

// MARK: - Address reading (Yingxia `WebAddress`, Models.swift:118-183)

public enum AlohaDriveWebAddress {
    public static func resolve(typed text: String) throws -> URL {
        try resolve(schemed(typed: text))
    }
    public static func schemed(typed text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":").replacingOccurrences(of: "／", with: "/")
        if value.range(of: "^[^\\s/?#:]+\\.[^\\s/?#:]+(:[0-9]+)?([/?#]\\S*)?$", options: .regularExpression) != nil {
            value = "http://" + value
        }
        return value
    }
    /// A server address as typed in Add Server (Models.swift:140-155).
    public static func server(typed text: String) throws -> URL {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FF1A}", with: ":").replacingOccurrences(of: "\u{FF0F}", with: "/")
        if value.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) == nil,
           value.range(of: "^[^\\s/?#:@]+(:[0-9]+)?([/?#]\\S*)?$", options: .regularExpression) != nil {
            let tls = value.range(of: "^[^/?#]*:443([/?#]|$)", options: .regularExpression) != nil
            value = (tls ? "https://" : "http://") + value
        }
        let url = try resolve(value)
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let port = parts.port else { return url }
        let scheme = parts.scheme?.lowercased()
        if port == 443 { parts.scheme = "https"; parts.port = nil } else if port == 80, scheme == "http" { parts.port = nil }
        return parts.url ?? url
    }

    public static func resolve(_ text: String, relativeTo base: URL? = nil) throws -> URL {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if base == nil { value = value.replacingOccurrences(of: "^(?i)(https?):/+", with: "$1://", options: .regularExpression) }
        var allowed = CharacterSet.urlFragmentAllowed
        allowed.insert(charactersIn: "#")
        guard !value.isEmpty, let escaped = value.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw AlohaDriveError.invalidURL
        }
        var encoded = escaped.replacingOccurrences(of: "%25([0-9A-Fa-f]{2})", with: "%$1", options: .regularExpression)
        if let authority = encoded.range(of: "^(?:[A-Za-z][A-Za-z0-9+.-]*:)?//[^/?#]*", options: .regularExpression) {
            let host = encoded[authority].replacingOccurrences(of: "%5B", with: "[", options: .caseInsensitive)
                .replacingOccurrences(of: "%5D", with: "]", options: .caseInsensitive)
            encoded.replaceSubrange(authority, with: host)
        }
        guard var components = URLComponents(string: encoded) else { throw AlohaDriveError.invalidURL }
        if let host = components.host { components.host = host }
        guard let url = components.url(relativeTo: base)?.absoluteURL,
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty else { throw AlohaDriveError.invalidURL }
        return url
    }
}

// MARK: - Digests the clients need (pure Swift, Linux core)

/// CRC-32 (Yingxia `SubtitleArchive.crc32`,
/// SubtitleArchive.swift:215-219), for 123pan's request sign.
enum AlohaDriveCRC32 {
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
}

/// SHA-1 and HMAC-SHA1 (FIPS 180-1 / RFC 2104), for Tianyi's
/// request signature and Xunlei's device sign, which Yingxia
/// made with CryptoKit. Same shape as `MD5`/`SHA256` here.
enum AlohaDriveSHA1 {
    static func hex(_ data: Data) -> String {
        digest(data).map { String(format: "%02x", $0) }.joined()
    }

    static func hmac(key: Data, message: Data) -> [UInt8] {
        var keyBytes = [UInt8](key)
        if keyBytes.count > 64 { keyBytes = digest(Data(keyBytes)) }
        keyBytes += [UInt8](repeating: 0, count: 64 - keyBytes.count)
        let inner = digest(Data(keyBytes.map { $0 ^ 0x36 } + [UInt8](message)))
        return digest(Data(keyBytes.map { $0 ^ 0x5c } + inner))
    }

    static func digest(_ data: Data) -> [UInt8] {
        var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            message.append(UInt8((bitLength >> UInt64(shift)) & 0xff))
        }
        func rol(_ value: UInt32, _ bits: UInt32) -> UInt32 { (value << bits) | (value >> (32 - bits)) }
        for chunkStart in stride(from: 0, to: message.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 80)
            for i in 0..<16 {
                let j = chunkStart + i * 4
                w[i] = UInt32(message[j]) << 24 | UInt32(message[j + 1]) << 16
                    | UInt32(message[j + 2]) << 8 | UInt32(message[j + 3])
            }
            for i in 16..<80 { w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1) }
            var (a, b, c, d, e) = (h[0], h[1], h[2], h[3], h[4])
            for i in 0..<80 {
                let (f, k): (UInt32, UInt32) = switch i {
                case 0..<20: ((b & c) | (~b & d), 0x5A827999)
                case 20..<40: (b ^ c ^ d, 0x6ED9EBA1)
                case 40..<60: ((b & c) | (b & d) | (c & d), 0x8F1BBCDC)
                default: (b ^ c ^ d, 0xCA62C1D6)
                }
                let temp = rol(a, 5) &+ f &+ e &+ k &+ w[i]
                e = d; d = c; c = rol(b, 30); b = a; a = temp
            }
            h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d; h[4] &+= e
        }
        return h.flatMap { [UInt8(($0 >> 24) & 0xff), UInt8(($0 >> 16) & 0xff), UInt8(($0 >> 8) & 0xff), UInt8($0 & 0xff)] }
    }
}
