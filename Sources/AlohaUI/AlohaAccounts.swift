import Combine
import CommonCrypto
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation
import SwiftUI

// MARK: - Platform accounts + NetEase QR login (Coda port, 1.0.141)
//
// What is ported from Coda (iSkyJIE/Coda 705ce5c), exactly:
// - The five platforms and their order/names:
//   `Sources/Coda/Core/Storage/MusicProvider.swift:6-15`
//   （网易云音乐 / QQ 音乐 / 酷狗音乐 / 汽水音乐 / 波点音乐）.
// - NetEase request encryption, whole file:
//   `Sources/Coda/Core/API/NeteaseCrypto.swift:1-77`
//   (weapi + eapi; CommonCrypto AES-128, CryptoKit MD5 — both
//   system frameworks, already imported by JSCSourceRuntime,
//   so no Package.swift / linker change is needed).
// - The eapi transport profile and cookie handling of
//   `Sources/Coda/Core/API/NeteaseClient.swift`: the desktop
//   eapi header (`:259-288`), Set-Cookie absorption
//   (`:205-214`), the form encoder (`:454-462`) and the
//   business-code decoding (`:435-452`). Only what QR login
//   needs is kept — Coda's full client (epoch/binding
//   bookkeeping, playback, upload) is not ported.
// - QR login calls: `Sources/Coda/Core/API/NeteaseAPI.swift:27-65`
//   (qrKey / qrLoginURL / qrCheck, codes 800/801/802/803),
//   plus `/nuser/account/get` for the nickname (`:98-111`)
//   and `/logout` (`:83-92`).
// - The QR login page's phases and layout:
//   `Sources/Coda/Features/Pages/LoginSheet.swift:1-227`
//   (loading/waiting 801/scanned 802/expired 800/success/
//   failed, 1.2 s polling tolerating transient errors, the
//   single-device screenshot hint) and the QR frame
//   `Sources/Coda/Features/Shared/LoginQRCodeFrame.swift:1-27`.
// - The account list shape (one card row per platform with its
//   login state): `MusicAccountsSection.swift` cards section
//   + `MusicAccountCard.swift`, rendered here in Aloha's
//   settings form (clean glass cards, colour-theme accent, no
//   system blue) instead of Coda's flowing artwork cards.
//
// Jack correction (2026-12-12): platforms are PLATFORM
// PLUGINS (.codaplugin), not built in and not LX音源. The
// accounts page lists ONLY installed+enabled platform
// plugins; with none installed the account card opens
// the Coda no-plugin login sheet instead
// plugin installation. Login runs the plugin's own auth@1
// QR flow (createQr/checkLogin) in the Aloha host runtime
// (AlohaPlatformPlugins.swift); credentials the plugin
// returns are kept in the Keychain per plugin. The native
// NetEase QR below remains as the fallback for a NetEase
// login saved before plugins existed.
// - One NetEase account (no Coda multi-account manager, no
//   aggregate enable/disable, no export/import of login data).
// - Credentials live in the Keychain through the existing
//   `MusicServerKeychain` pattern (one generic-password item,
//   device-only, never synced, no plaintext fallback) under
//   service `aloha-netease-account`; Coda keeps cookies in a
//   file / its own vault — Aloha never writes them to disk.

// MARK: Platforms (Coda MusicProvider.swift:6-15)

/// The five account platforms, in Coda's order. Names are
/// localized; zh-Hans is Coda's `MusicProvider.name` verbatim.
enum AlohaAccountPlatform: String, CaseIterable, Identifiable {
    case netease, qq, kugou, qishui, bodian
    var id: String { rawValue }

    var name: String {
        switch self {
        case .netease: return L.string("accounts.platform.netease")
        case .qq: return L.string("accounts.platform.qq")
        case .kugou: return L.string("accounts.platform.kugou")
        case .qishui: return L.string("accounts.platform.qishui")
        case .bodian: return L.string("accounts.platform.bodian")
        }
    }

    /// Row glyph (Aloha settings form; Coda uses flowing
    /// artwork cards, `MusicAccountCard.swift:19-41`).
    var symbol: String {
        switch self {
        case .netease: return "music.note"
        case .qq: return "bubble.left.and.bubble.right.fill"
        case .kugou: return "dog.fill"
        case .qishui: return "drop.fill"
        case .bodian: return "waveform"
        }
    }
}

// MARK: NetEase crypto (Coda NeteaseCrypto.swift:1-77, verbatim)

/// NetEase Cloud Music request encryption (weapi / eapi).
///
/// weapi: two rounds of AES-128-CBC over the JSON payload — first with a preset
/// key, then with a client-chosen secret key. The secret key is normally
/// RSA-encrypted per request; since the key is chosen by us, we ship a fixed
/// key with its RSA ciphertext precomputed, avoiding a BigInt implementation.
///
/// eapi: AES-128-ECB over "url + payload + md5 digest" with a fixed key, hex output.
enum AlohaNeteaseCrypto {
    private static let weapiPresetKey = "0CoJUm6Qyw8W8jud"
    private static let weapiIV = "0102030405060708"
    // Protocol key with precomputed RSA ciphertext: keep the upstream value when rebranding.
    private static let weapiSecretKey = "kumone2026abcDEF"
    private static let weapiEncSecKey =
        "38cef2efdbcc1cfd6a44d81620dae5d23091f50ef27e01a1b1bb7e998e0fde2d" +
        "7ab6002a9e79a3c195f661cbde80e21e6245997b11b54d28407115822f95d447" +
        "7cc06b5a77de46fab6568410abf1229abef81b4c8588f386149010d190bb0b04" +
        "f064be330bd877a4d4b99514febbdb4335b10744b13d9f7ee24d314d6e62cdc9"
    private static let eapiKey = "e82ckenh8dichen8"

    /// Encrypts a JSON payload for a `/weapi/...` endpoint.
    /// Returns the form body fields.
    static func weapi(payload: Data) -> [String: String] {
        let first = aes128(payload, key: weapiPresetKey, cbcIV: weapiIV).base64EncodedData()
        let second = aes128(first, key: weapiSecretKey, cbcIV: weapiIV).base64EncodedString()
        return ["params": second, "encSecKey": weapiEncSecKey]
    }

    /// Encrypts a JSON payload for an `/eapi/...` endpoint.
    /// - Parameter apiPath: the internal API path, e.g. "/api/song/enhance/player/url/v1"
    static func eapi(apiPath: String, payload: Data) -> [String: String] {
        let text = String(decoding: payload, as: UTF8.self)
        let message = "nobody\(apiPath)use\(text)md5forencrypt"
        let digest = Insecure.MD5.hash(data: Data(message.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let data = "\(apiPath)-36cd479b6b5-\(text)-36cd479b6b5-\(digest)"
        let encrypted = aes128(Data(data.utf8), key: eapiKey, cbcIV: nil)
        return ["params": encrypted.map { String(format: "%02X", $0) }.joined()]
    }

    /// AES-128 encryption with PKCS7 padding. CBC when `cbcIV` is given, ECB otherwise.
    private static func aes128(_ data: Data, key: String, cbcIV: String?) -> Data {
        let keyData = Data(key.utf8)
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var written = 0
        let options: CCOptions = cbcIV == nil
            ? CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode)
            : CCOptions(kCCOptionPKCS7Padding)
        let ivData = cbcIV.map { Data($0.utf8) }

        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { dataPtr in
                keyData.withUnsafeBytes { keyPtr in
                    if let ivData {
                        return ivData.withUnsafeBytes { ivPtr in
                            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                                    options, keyPtr.baseAddress, keyData.count, ivPtr.baseAddress,
                                    dataPtr.baseAddress, data.count,
                                    outPtr.baseAddress, outPtr.count, &written)
                        }
                    } else {
                        return CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                                       options, keyPtr.baseAddress, keyData.count, nil,
                                       dataPtr.baseAddress, data.count,
                                       outPtr.baseAddress, outPtr.count, &written)
                    }
                }
            }
        }
        precondition(status == kCCSuccess, "AES encryption failed: \(status)")
        return out.prefix(written)
    }
}

// MARK: NetEase eapi client (minimal, from Coda NeteaseClient.swift)

/// Coda `NeteaseAPIError` (`NeteaseClient.swift:5-20`),
/// localized through Aloha's strings.
enum AlohaNeteaseError: LocalizedError {
    case http(Int)
    case business(code: Int, message: String?)
    case needLogin
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .http(let status): return String(format: L.string("accounts.error.http"), status)
        case .business(let code, let message):
            return message ?? String(format: L.string("accounts.error.business"), code)
        case .needLogin: return L.string("accounts.error.needLogin")
        case .decoding: return L.string("accounts.error.decoding")
        }
    }
}

/// The smallest eapi transport QR login needs: a cookie jar in
/// memory, the desktop eapi profile, Set-Cookie absorption.
/// (Coda `NeteaseClient` trimmed to `:71-214,259-288,360-383,
/// 435-462`; no persistence here — the account store owns the
/// Keychain copy.)
final class AlohaNeteaseClient: @unchecked Sendable {
    private static let eapiUserAgent = "NeteaseMusic 9.0.90/5038 (iPhone; iOS 16.2; zh_CN)"
    private let session: URLSession
    private let lock = NSLock()
    private var cookies: [String: String] = [:]
    private let deviceID: String

    init(cookies: [String: String] = [:]) {
        self.cookies = cookies
        // One identity per installation (Coda
        // `NeteaseClient.swift:44-62`): 52 hex chars, kept in
        // UserDefaults here instead of a support file.
        let key = "aloha.netease.deviceId"
        if let stored = UserDefaults.standard.string(forKey: key),
           stored.count == 52,
           stored.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) {
            deviceID = stored
        } else {
            let id = String((UUID().uuidString + UUID().uuidString)
                .replacingOccurrences(of: "-", with: "").prefix(52))
            UserDefaults.standard.set(id, forKey: key)
            deviceID = id
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config)
    }

    var isLoggedIn: Bool { cookie(named: "MUSIC_U") != nil }

    func cookie(named name: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return cookies[name]
    }

    /// The auth cookies worth persisting (Coda
    /// `authenticationCookies()`, `NeteaseClient.swift:123-126`).
    func authenticationCookies() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        return cookies.filter { ["MUSIC_U", "__csrf"].contains($0.key) }
    }

    private func cookieHeader(overrides: [String: String] = [:]) -> String {
        lock.lock()
        var all = cookies
        lock.unlock()
        for (k, v) in overrides { all[k] = v }
        return all.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    /// Absorb Set-Cookie into the jar (Coda
    /// `absorbSetCookies`, `NeteaseClient.swift:205-214`).
    private func absorbSetCookies(from response: HTTPURLResponse, url: URL) {
        guard let fields = response.allHeaderFields as? [String: String] else { return }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        lock.lock(); defer { lock.unlock() }
        for c in parsed where !c.value.isEmpty && c.value != "\"\"" {
            cookies[c.name] = c.value
        }
    }

    /// Desktop EAPI profile; explicit overrides apply to both encrypted header and Cookie.
    /// (Coda `eapi`, `NeteaseClient.swift:259-288`.)
    func eapi(_ path: String, _ payload: [String: Any] = [:],
              absorbResponseCookies: Bool = true) async throws -> Data {
        let now = Date().timeIntervalSince1970
        var header: [String: String] = [
            "os": "pc", "appver": "3.1.17.204416",
            "osver": "Microsoft-Windows-10-Professional-build-19045-64bit",
            "deviceId": deviceID, "versioncode": "140", "mobilename": "",
            "buildver": String(Int(now)), "resolution": "1920x1080", "channel": "netease",
            "requestId": String(format: "%lld_%04d", Int64(now * 1000), Int.random(in: 0...9999)),
            "__csrf": cookie(named: "__csrf") ?? "",
        ]
        if let musicU = cookie(named: "MUSIC_U") { header["MUSIC_U"] = musicU }
        if let nmtid = cookie(named: "NMTID") { header["NMTID"] = nmtid }
        var body = payload
        body["header"] = header
        body["e_r"] = false
        let json = try JSONSerialization.data(withJSONObject: body)
        let form = AlohaNeteaseCrypto.eapi(apiPath: "/api" + path, payload: json)
        var request = URLRequest(url: URL(string: "https://interface.music.163.com/eapi\(path)")!)
        request.httpMethod = "POST"
        request.setValue(Self.eapiUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // Profile fields must replace stale profile cookies imported from another client.
        request.setValue(cookieHeader(overrides: header), forHTTPHeaderField: "Cookie")
        request.httpBody = Self.encodeForm(form)
        return try await perform(request, absorbResponseCookies: absorbResponseCookies)
    }

    private func perform(_ request: URLRequest, absorbResponseCookies: Bool) async throws -> Data {
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AlohaNeteaseError.http(-1) }
        if absorbResponseCookies, let url = request.url {
            absorbSetCookies(from: http, url: url)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AlohaNeteaseError.http(http.statusCode)
        }
        return data
    }

    /// Performs a request and decodes the response, surfacing business-level errors.
    /// (Coda `decoded`, `NeteaseClient.swift:435-452`.)
    func decoded<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let code = obj["code"] as? Int, code != 200 {
            if code == 301 { throw AlohaNeteaseError.needLogin }
            let message = (obj["message"] as? String) ?? (obj["msg"] as? String)
            throw AlohaNeteaseError.business(code: code, message: message)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AlohaNeteaseError.decoding(String(describing: error))
        }
    }

    private static func encodeForm(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = fields.map { key, value in
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(key)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }
}

// MARK: QR login calls (Coda NeteaseAPI.swift:27-65,83-111)

enum AlohaNeteaseLogin {
    struct QRKeyResponse: Decodable {
        let code: Int
        let unikey: String
    }

    static func qrKey(using client: AlohaNeteaseClient) async throws -> String {
        let data = try await client.eapi("/login/qrcode/unikey", ["type": 3])
        return try client.decoded(QRKeyResponse.self, from: data).unikey
    }

    static func qrLoginURL(unikey: String) -> String {
        "https://music.163.com/login?codekey=\(unikey)"
    }

    struct QRCheckResponse: Decodable {
        let code: Int
        let message: String?
        let nickname: String?
        let avatarUrl: String?
    }

    /// Codes: 800 expired · 801 waiting · 802 scanned · 803 success.
    /// On 803 the auth cookies arrive via Set-Cookie and are absorbed by the client.
    static func qrCheck(unikey: String, using client: AlohaNeteaseClient) async throws -> QRCheckResponse {
        let data = try await client.eapi("/login/qrcode/client/login", ["key": unikey, "type": 3])
        return try JSONDecoder().decode(QRCheckResponse.self, from: data)
    }

    struct AccountResponse: Decodable {
        struct Profile: Decodable {
            let nickname: String?
            let avatarUrl: String?
        }
        let code: Int
        let profile: Profile?
    }

    /// The signed-in profile's nickname/avatar, when the
    /// session is live (Coda `userAccount`,
    /// `NeteaseAPI.swift:103-111`).
    static func userAccount(using client: AlohaNeteaseClient) async throws -> AccountResponse.Profile? {
        let data = try await client.eapi("/nuser/account/get")
        return try client.decoded(AccountResponse.self, from: data).profile
    }

    /// Best-effort server logout (Coda `logout`,
    /// `NeteaseAPI.swift:83-92`); local credentials are cleared
    /// by the store either way.
    static func logout(using client: AlohaNeteaseClient) async throws {
        let data = try await client.eapi("/logout", absorbResponseCookies: false)
        struct CodeOnly: Decodable { let code: Int }
        _ = try client.decoded(CodeOnly.self, from: data)
    }
}

// MARK: Account store (Keychain via MusicServerKeychain pattern)

/// The one NetEase account: auth cookies + nickname in the
/// Keychain (see the file header). Shared so the settings
/// account card and the accounts page read the same state.
@MainActor
final class AlohaAccountStore: ObservableObject {
    static let shared = AlohaAccountStore()

    @Published private(set) var neteaseNickname: String?
    @Published private(set) var isNeteaseLoggedIn = false

    private let keychain = MusicServerKeychain(service: "aloha-netease-account")

    private init() { reload() }

    func reload() {
        let saved = keychain.passwords()
        isNeteaseLoggedIn = !(saved["MUSIC_U"] ?? "").isEmpty
        neteaseNickname = isNeteaseLoggedIn ? saved["nickname"] : nil
    }

    /// Settings account-card subtitle: first logged-in
    /// installed platform + nickname, or 未登录 / 未安装插件.
    var accountCardSubtitle: String {
        let plugins = AlohaPlatformPluginStore.shared.enabledPlugins
        guard !plugins.isEmpty else { return L.string("accounts.noPlugin") }
        for plugin in plugins {
            if let nickname = AlohaPluginAccount.nickname(pluginID: plugin.id) {
                return nickname.isEmpty ? plugin.name : "\(plugin.name) · \(nickname)"
            }
        }
        if isNeteaseLoggedIn, plugins.contains(where: { $0.id == "netease" }) {
            let platform = AlohaAccountPlatform.netease.name
            if let neteaseNickname, !neteaseNickname.isEmpty {
                return "\(platform) · \(neteaseNickname)"
            }
            return platform
        }
        return L.string("accounts.notLoggedIn")
    }

    /// Persist a fresh QR login (cookies from the isolated
    /// login client + the nickname it reported / fetched).
    func saveNeteaseLogin(cookies: [String: String], nickname: String?) {
        for (key, value) in cookies {
            try? keychain.setPassword(value, for: key)
        }
        try? keychain.setPassword(nickname, for: "nickname")
        reload()
    }

    /// Refresh the nickname from the live session, when easy:
    /// a failed fetch keeps the stored name.
    func refreshNeteaseNickname() async {
        guard isNeteaseLoggedIn else { return }
        let client = AlohaNeteaseClient(cookies: keychain.passwords()
            .filter { ["MUSIC_U", "__csrf"].contains($0.key) })
        if let profile = try? await AlohaNeteaseLogin.userAccount(using: client),
           let nickname = profile.nickname, !nickname.isEmpty {
            try? keychain.setPassword(nickname, for: "nickname")
            reload()
        }
    }

    /// Server logout is best-effort; the local credentials go
    /// either way.
    func logoutNetease() async {
        let client = AlohaNeteaseClient(cookies: keychain.passwords()
            .filter { ["MUSIC_U", "__csrf"].contains($0.key) })
        _ = try? await AlohaNeteaseLogin.logout(using: client)
        try? keychain.removeAll()
        reload()
    }
}

/// No platform plugin installed: tapping the account card
/// opens this sheet, exactly Coda's empty login page
/// (Jack 2026-12-12 screenshot): title 登录音乐平台,
/// centred puzzlepiece outline, 尚未安装平台插件, guidance
/// text, 取消 at the bottom. No platform appears and no
/// install button — the guidance names the real path
/// (设置 → 来源与账号 → 插件 aux button).
struct AlohaNoPluginLoginSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "puzzlepiece")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.tertiary)
            Text(L.string("accounts.noPlugin.headline"))
                .font(.title3.weight(.bold))
                .padding(.top, 28)
            Text(L.string("accounts.noPlugin.body"))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .padding(.horizontal, 32)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(L.string("accounts.noPlugin.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    Label(L.string("accounts.noPlugin.back"),
                          systemImage: "chevron.left")
                }
                .accessibilityIdentifier("accounts.noPlugin.back")
            }
        }
        }
    }
}

// MARK: Accounts page (Coda MusicAccountsSection shape, Aloha form)

/// Settings account card destination: one row per platform
/// with its login state (Coda `MusicAccountsSection` cards,
/// `MusicAccountsSection.swift:56-103`, in Aloha's clean-card
/// settings form with the colour theme applied).
struct AlohaAccountsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @ObservedObject private var plugins = AlohaPlatformPluginStore.shared

    var body: some View {
        Form {
            Section {
                ForEach(plugins.enabledPlugins) { plugin in
                    NavigationLink {
                        AlohaPluginAccountView(settingsStore: settingsStore, plugin: plugin)
                    } label: {
                        HStack(spacing: 8) {
                            SettingsFormLabel(
                                symbol: "puzzlepiece.extension.fill",
                                tint: settingsStore.settings.themeAccent,
                                title: plugin.name,
                                titleColor: settingsStore.settings.themeAccent)
                                .lineLimit(1).layoutPriority(1)
                            Spacer(minLength: 0)
                            Text(statusText(plugin))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .settingsFormRowButton()
                    .accessibilityIdentifier("accounts." + plugin.id)
                }
            } header: {
                Text(L.string("accounts.title"))
            } footer: {
                Text(L.string("accounts.footer"))
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("accounts.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            plugins.reload()
            accounts.reload()
        }
    }

    private func statusText(_ plugin: AlohaPlatformPlugin) -> String {
        if let nickname = AlohaPluginAccount.nickname(pluginID: plugin.id) {
            return nickname.isEmpty ? L.string("accounts.loggedIn") : nickname
        }
        if plugin.id == "netease", accounts.isNeteaseLoggedIn {
            return accounts.neteaseNickname ?? L.string("accounts.loggedIn")
        }
        return L.string("accounts.notLoggedIn")
    }
}

/// Per-plugin account credentials in the Keychain: the
/// credentials dictionary the plugin's auth@1.checkLogin
/// returned, plus the nickname.
enum AlohaPluginAccount {
    private static func keychain(_ pluginID: String) -> MusicServerKeychain {
        MusicServerKeychain(service: "aloha-account-\(pluginID)")
    }

    static func nickname(pluginID: String) -> String? {
        let saved = keychain(pluginID).passwords()
        guard saved["credentials"] != nil else { return nil }
        return saved["nickname"] ?? ""
    }

    static func credentials(pluginID: String) -> [String: Any]? {
        guard let raw = keychain(pluginID).password(for: "credentials"),
              let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]
        else { return nil }
        return json
    }

    static func save(pluginID: String, credentials: [String: Any], nickname: String?) {
        let kc = keychain(pluginID)
        if let data = try? JSONSerialization.data(withJSONObject: credentials) {
            try? kc.setPassword(String(decoding: data, as: UTF8.self), for: "credentials")
        }
        try? kc.setPassword(nickname, for: "nickname")
    }

    static func clear(pluginID: String) {
        try? keychain(pluginID).removeAll()
    }
}

/// One installed platform: signed-in state + logout, or the
/// plugin's own auth@1 QR login.
private struct AlohaPluginAccountView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let plugin: AlohaPlatformPlugin
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isLoggingOut = false
    @State private var refreshTick = 0

    private var nickname: String? { AlohaPluginAccount.nickname(pluginID: plugin.id) }
    private var legacyNetease: Bool {
        plugin.id == "netease" && nickname == nil && accounts.isNeteaseLoggedIn
    }

    var body: some View {
        Group {
            if nickname != nil || legacyNetease {
                signedIn
            } else {
                AlohaPluginQRLoginView(settingsStore: settingsStore, plugin: plugin) {
                    refreshTick += 1
                }
            }
        }
        .id(refreshTick)
    }

    private var signedIn: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AlohaAccountAvatar(accent: settingsStore.settings.themeAccent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(displayName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(plugin.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                }
                .padding(.vertical, 8)
            }
            Section {
                Button(role: .destructive) {
                    isLoggingOut = true
                    Task { await logout() }
                } label: {
                    HStack {
                        Text(L.string("accounts.logout"))
                        Spacer()
                        if isLoggingOut { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isLoggingOut)
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(plugin.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var displayName: String {
        if let nickname, !nickname.isEmpty { return nickname }
        if legacyNetease, let name = accounts.neteaseNickname, !name.isEmpty { return name }
        return plugin.name
    }

    private func logout() async {
        let runtime = AlohaPlatformPluginStore.shared.runtime(for: plugin)
        if let credentials = AlohaPluginAccount.credentials(pluginID: plugin.id) {
            _ = try? await runtime.call(capability: "auth@1", method: "revoke",
                                        arguments: [credentials])
        }
        _ = try? await runtime.call(capability: "auth@1", method: "logout")
        AlohaPluginAccount.clear(pluginID: plugin.id)
        if legacyNetease { await accounts.logoutNetease() }
        isLoggingOut = false
        dismiss()
    }
}

/// QR login driven by the platform plugin's auth@1
/// (createQr -> {key,url,prompt}; checkLogin(key) ->
/// {status,credentials,nickname}). Same phases/layout as the
/// Coda LoginSheet port below.
private struct AlohaPluginQRLoginView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let plugin: AlohaPlatformPlugin
    var onLoggedIn: () -> Void
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable {
        case loading, waiting, scanned, expired, success, failed(String)
    }

    @State private var phase: Phase = .loading
    @State private var qrImage: UIImage?
    @State private var prompt: String?
    @State private var pollTask: Task<Void, Never>?

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 16) {
                    Text(prompt ?? String(format: L.string("accounts.qr.titleGeneric"), plugin.name))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    AlohaLoginQRCodeFrame(image: qrImage, obscuresImage: phase == .expired) {
                        if phase == .expired {
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.clockwise.circle.fill")
                                    .font(.system(size: 34))
                                    .foregroundStyle(accent)
                                Text(L.string("accounts.qr.expired"))
                                    .font(.caption.weight(.medium))
                                Button(L.string("accounts.qr.refresh")) { startLogin() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(accent)
                                    .controlSize(.small)
                            }
                            .padding(12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    Group {
                        switch phase {
                        case .loading: Text(L.string("accounts.qr.loading"))
                        case .waiting: Text(L.string("accounts.qr.waitingGeneric"))
                        case .scanned: Text(L.string("accounts.qr.confirmWaiting"))
                        case .expired: Text(L.string("accounts.qr.expiredHint"))
                        case .success: Text(L.string("accounts.qr.success"))
                        case .failed(let message): Text(message).foregroundStyle(accent)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(plugin.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if pollTask == nil { startLogin() } }
        .onDisappear { pollTask?.cancel() }
    }

    private func startLogin() {
        pollTask?.cancel()
        phase = .loading
        qrImage = nil
        let runtime = AlohaPlatformPluginStore.shared.runtime(for: plugin)
        pollTask = Task {
            do {
                guard let created = try await runtime.call(
                    capability: "auth@1", method: "createQr") as? [String: Any],
                      let key = created["key"] as? String,
                      let url = created["url"] as? String else {
                    throw AlohaPlatformPluginError.plugin(L.string("accounts.qr.failed"))
                }
                prompt = created["prompt"] as? String
                qrImage = AlohaNeteaseQRLoginView.generateQR(from: url)
                phase = .waiting
                var consecutiveErrors = 0
                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                    let check: [String: Any]
                    do {
                        guard let result = try await runtime.call(
                            capability: "auth@1", method: "checkLogin",
                            arguments: [key]) as? [String: Any] else { continue }
                        check = result
                        consecutiveErrors = 0
                    } catch {
                        consecutiveErrors += 1
                        if consecutiveErrors >= 15 { throw error }
                        continue
                    }
                    switch check["status"] as? String {
                    case "expired":
                        phase = .expired
                        return
                    case "scanned":
                        phase = .scanned
                    case "confirmed":
                        phase = .success
                        let credentials = check["credentials"] as? [String: Any] ?? [:]
                        AlohaPluginAccount.save(
                            pluginID: plugin.id, credentials: credentials,
                            nickname: check["nickname"] as? String)
                        _ = try? await runtime.call(
                            capability: "auth@1", method: "restoreSession",
                            arguments: [credentials])
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        onLoggedIn()
                        dismiss()
                        return
                    case "error":
                        throw AlohaPlatformPluginError.plugin(
                            check["message"] as? String ?? L.string("accounts.qr.failed"))
                    default:
                        if phase != .waiting { phase = .waiting }
                    }
                }
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
            }
        }
    }
}

/// The signed-in NetEase account: nickname + logout.
private struct AlohaNeteaseAccountView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isLoggingOut = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AlohaAccountAvatar(accent: settingsStore.settings.themeAccent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(accounts.neteaseNickname ?? AlohaAccountPlatform.netease.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(AlohaAccountPlatform.netease.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                }
                .padding(.vertical, 8)
            }
            Section {
                Button(role: .destructive) {
                    isLoggingOut = true
                    Task {
                        await accounts.logoutNetease()
                        isLoggingOut = false
                        dismiss()
                    }
                } label: {
                    HStack {
                        Text(L.string("accounts.logout"))
                        Spacer()
                        if isLoggingOut { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isLoggingOut)
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(AlohaAccountPlatform.netease.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: QR login page (Coda LoginSheet.swift:1-227)

/// The original NetEase login QR frame, shared by every account provider.
/// (Coda `LoginQRCodeFrame.swift:1-27`; `PlatformImage` is
/// `UIImage` on iOS.)
private struct AlohaLoginQRCodeFrame<Overlay: View>: View {
    let image: UIImage?
    var obscuresImage = false
    @ViewBuilder var overlay: () -> Overlay

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white)
                .frame(width: 208, height: 208)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 180, height: 180)
                    .blur(radius: obscuresImage ? 3 : 0)
            } else {
                ProgressView()
            }
            overlay()
        }
    }
}

/// NetEase QR login as a pushed settings page (Coda's sheet
/// content, `LoginSheet.swift:4-227`): the isolated client
/// holds the new account's cookies until 803, then they are
/// saved to the Keychain and the page pops back.
struct AlohaNeteaseQRLoginView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable {
        case loading
        case waiting          // 801
        case scanned(String)  // 802, nickname
        case expired          // 800
        case success
        case failed(String)
    }

    @State private var phase: Phase = .loading
    @State private var qrImage: UIImage?
    @State private var unikey: String?
    @State private var pollTask: Task<Void, Never>?
    /// Holds the new account's cookies while logging in, so no
    /// existing session is ever touched (Coda `isolatedClient`,
    /// `LoginSheet.swift:27-28`).
    @State private var isolatedClient = AlohaNeteaseClient()

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        Form {
            Section {
                qrSection
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(AlohaAccountPlatform.netease.name)
        .navigationBarTitleDisplayMode(.inline)
        // SwiftUI may run onDisappear/onAppear around an app switch: keep the
        // code the user may have just screenshotted instead of issuing a new one.
        .onAppear { resumeIfStopped() }
        .onDisappear { pollTask?.cancel() }
    }

    // MARK: - QR (Coda LoginSheet.swift:46-116)

    private var qrSection: some View {
        VStack(spacing: 16) {
            Text(L.string("accounts.qr.title"))
                .font(.caption)
                .foregroundStyle(.secondary)

            AlohaLoginQRCodeFrame(image: qrImage, obscuresImage: overlayVisible) {
                if overlayVisible {
                    VStack(spacing: 8) {
                        switch phase {
                        case .expired:
                            Image(systemName: "arrow.clockwise.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(accent)
                            Text(L.string("accounts.qr.expired"))
                                .font(.caption.weight(.medium))
                            Button(L.string("accounts.qr.refresh")) {
                                startLogin()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(accent)
                            .controlSize(.small)
                        case .scanned(let nickname):
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(.green)
                            Text(L.string("accounts.qr.scanned"))
                                .font(.body.weight(.semibold))
                            Text(String(format: L.string("accounts.qr.confirm"), nickname))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        default:
                            EmptyView()
                        }
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            Group {
                switch phase {
                case .loading:
                    Text(L.string("accounts.qr.loading"))
                case .waiting:
                    Text(L.string("accounts.qr.waiting"))
                case .scanned:
                    Text(L.string("accounts.qr.confirmWaiting"))
                case .expired:
                    Text(L.string("accounts.qr.expiredHint"))
                case .success:
                    Text(L.string("accounts.qr.success"))
                case .failed(let message):
                    Text(message).foregroundStyle(accent)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(L.string("accounts.qr.hint"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
    }

    private var overlayVisible: Bool {
        switch phase {
        case .expired, .scanned: return true
        default: return false
        }
    }

    /// Starts (or resumes) the QR login. Polling tolerates transient network
    /// errors (the app being backgrounded while the user scans) instead of
    /// giving up on the first failure.
    /// (Coda `startLogin`, `LoginSheet.swift:126-194`, trimmed
    /// to the one-account flow.)
    private func startLogin(reusingKey: Bool = false) {
        pollTask?.cancel()
        let existingKey = reusingKey ? unikey : nil
        if existingKey == nil {
            phase = .loading
            qrImage = nil
        } else {
            phase = .waiting
        }
        pollTask = Task {
            do {
                let key: String
                if let existingKey {
                    key = existingKey
                } else {
                    key = try await AlohaNeteaseLogin.qrKey(using: isolatedClient)
                    unikey = key
                    qrImage = Self.generateQR(from: AlohaNeteaseLogin.qrLoginURL(unikey: key))
                    phase = .waiting
                }

                var consecutiveErrors = 0
                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 1_200_000_000)
                    let check: AlohaNeteaseLogin.QRCheckResponse
                    do {
                        check = try await AlohaNeteaseLogin.qrCheck(unikey: key, using: isolatedClient)
                        consecutiveErrors = 0
                    } catch {
                        consecutiveErrors += 1
                        if consecutiveErrors >= 15 { throw error }
                        continue
                    }
                    switch check.code {
                    case 800:
                        phase = .expired
                        unikey = nil
                        return
                    case 801:
                        if case .waiting = phase {} else { phase = .waiting }
                    case 802:
                        phase = .scanned(check.nickname ?? "")
                    case 803:
                        // The code is used up now: never fall back to polling it.
                        unikey = nil
                        phase = .success
                        var nickname = check.nickname
                        if nickname == nil || nickname?.isEmpty == true {
                            nickname = (try? await AlohaNeteaseLogin
                                .userAccount(using: isolatedClient))??.nickname
                        }
                        accounts.saveNeteaseLogin(
                            cookies: isolatedClient.authenticationCookies(),
                            nickname: nickname)
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        dismiss()
                        return
                    default:
                        break
                    }
                }
            } catch {
                if !Task.isCancelled {
                    phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    /// Restarts polling on the current code when the loop is not running.
    private func resumeIfStopped() {
        if case .failed = phase { startLogin(reusingKey: true); return }
        if pollTask == nil || pollTask?.isCancelled == true { startLogin(reusingKey: true) }
    }

    static func generateQR(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
