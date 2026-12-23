import Combine
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation
import SwiftUI
import UIKit

// MARK: - A platform served by a plugin
//
// Adapted from Coda 0.1.6 (575e364):
// - `AlohaScriptPlatform`: `ScriptPlatform.swift:1-479`.
//   Kept: registration/update, the capability→feature table
//   (:121-156) as feature names, descriptor values a plugin
//   declares (palette, glyph, daily titles, library titles,
//   quality-tier flags…), the whole session half
//   (:235-395: restore/adopt/refresh/revoke/identify/
//   validity/membership, session fingerprint) and QR login
//   (`ScriptQRLogin`, :397-479). Dropped, because Aloha has
//   no equivalent consumer yet (stated gaps): Coda's
//   `PlatformDescriptor`/`PlatformRegistry` registration,
//   home-feed blocks/modules, catalog store preparation and
//   the capability protocols of
//   `ScriptPlatform+Capabilities.swift:1-845` — Aloha's
//   search/playback/library do not consume platform plugins
//   yet; `call(_:_:)` is the wired path (auth today), and
//   `AlohaPluginModels` keeps the item shapes ready.
// - `AlohaPlatformQRLogin`: `PlatformQRLogin.swift:1-111`
//   verbatim apart from names/localization (`PlatformImage`
//   is `UIImage` on iOS).
// - `AlohaQRLoginForeground`: `QRLoginLifecycle.swift:16-95`
//   verbatim apart from names (the transient-error check
//   drops Coda's `ProviderRequestError` case).

/// What a plugin source declares about itself, for the
/// interface: name, mark, and which features it serves.
/// (The Aloha-shaped half of Coda's `PlatformDescriptor`.)
struct AlohaPlatformDescriptor: Equatable, Sendable {
    var provider: String
    var name: String
    var shortName: String
    /// Four related tones from the manifest mark, `#RRGGBB` values.
    var palette: [UInt32]
    var glyph: String?
    /// Feature names from the capability table, e.g. `searchSongs`, `login`.
    var features: Set<String>
    var dailySongsTitle: String?
    var playlistSectionTitle: String?
    var renamesPlaylists = false
    var namesOwnQualityTiers = false
    /// Home feed blocks/modules the plugin declares in its
    /// `coda.home@1` values (ScriptPlatform.swift:157-186).
    var homeBlocks: [AlohaHomeBlock] = []
    var homeModules: [AlohaHomeModule] = []
    var homeDailyTitle: String?
    /// `guessYouLike` / `personalFM` / `scenes`.
    var continuousMix: String?

    func supports(_ feature: String) -> Bool { features.contains(feature) }
}

/// A signed-in profile a plugin reported (`auth@1.getProfile`).
/// (Coda `PlatformProfile`.)
struct AlohaPlatformProfile: Equatable, Sendable {
    var userID: String
    var nickname: String
    var avatarURL: String?
    var vipType = 0
    /// Whether the plugin actually reported membership:
    /// vipType absent is unknown, not 非会员 (Jack
    /// 2026-12-21 未做全做）.
    var vipKnown = false
}

/// Whether a saved login still works on its platform.
/// (Coda `MusicAccountValidity`.)
enum AlohaAccountValidity: String, Sendable {
    case valid, invalid, checking, unknown
}

extension Dictionary where Key == String, Value == String {
    /// The account's user id inside its credentials.
    /// (Coda `platformUserID`, `PlatformSession.swift:99`.)
    var platformUserID: String { self["userid"] ?? "" }
}

/// A platform served by a plugin: one generic adapter for every plugin source
/// (Coda docs/architecture/plugin-system.md §4.2). Features the plugin did
/// not register stay out of the descriptor, so the interface hides them.
@MainActor
final class AlohaScriptPlatform: ObservableObject {
    let runtime: AlohaPluginRuntime
    let source: AlohaPluginManifest.Source
    let manifest: AlohaPluginManifest
    @Published private(set) var registration: AlohaPluginSourceRegistration
    @Published private(set) var descriptor: AlohaPlatformDescriptor
    /// Explore shelves the plugin listed on request
    /// (`explore@1.getShelves`, ScriptPlatform+Capabilities
    /// .swift:653-670); nil until refreshed.
    var dynamicExploreShelves: [AlohaExploreShelf]?

    /// Immutable source id; readable off the main actor
    /// (stream provider resolution runs nonisolated).
    nonisolated var provider: String { source.id }

    // Session
    private var credentials: [String: String] = [:]
    private var profile: AlohaPlatformProfile?
    /// Signed-in profile for 音源优选's account header
    /// (Coda PlaybackSourceAccountHeader :642-707):
    /// nickname/avatar/membership (vipType) when the
    /// plugin reported one; nil shows 未登录, no badge.
    var signedInProfile: AlohaPlatformProfile? { profile }
    /// Session changes the plugin has yet to see; every call waits for them.
    private var sessionUpdate: Task<Void, Never>?

    init(runtime: AlohaPluginRuntime, source: AlohaPluginManifest.Source, registration: AlohaPluginSourceRegistration) {
        self.runtime = runtime
        self.source = source
        manifest = runtime.manifest
        self.registration = registration
        descriptor = Self.makeDescriptor(source: source, registration: registration)
    }

    /// The plugin registered again (`handle.changed()`).
    func update(_ registration: AlohaPluginSourceRegistration) {
        self.registration = registration
        descriptor = Self.makeDescriptor(source: source, registration: registration)
    }

    // MARK: - Calling the plugin (ScriptPlatform.swift:73-119)

    func has(_ capability: String, _ member: String) -> Bool {
        registration.has(capability, member)
    }

    func call(_ capability: String, _ member: String, _ arguments: AlohaJSONValue..., timeout: TimeInterval? = nil) async throws -> AlohaJSONValue {
        guard has(capability, member) else { throw AlohaPluginError.host("unsupported", L.string("plugin.error.unsupportedFeature")) }
        if let sessionUpdate { await sessionUpdate.value }
        do {
            return try await runtime.invoke(source: source.id, capability: capability, member: member, arguments, timeout: timeout)
        } catch let error as AlohaPluginError {
            throw Self.mapped(error)
        }
    }

    static func mapped(_ error: AlohaPluginError) -> Error { error }

    /// One call, whole tier table (Coda
    /// ScriptPlatform+Capabilities.swift:438-445
    /// `qualityOptions`): the plugin lists every tier
    /// this song has, master included, instead of the
    /// host probing tier by tier. No member: the
    /// registration's declared `qualities`.
    ///
    /// Each option keeps what Coda keeps
    /// (ScriptAudioSource.options, ScriptAudioSource
    /// .swift:107-115): the named quality, the plugin's
    /// own row title verbatim (e.g. 无损 · FLAC 16-bit /
    /// 母带 · 24-bit; discarding it and synthesising a
    /// spec title was why Aloha's rows read differently
    /// from Coda's, Jack 2026-12-21), the restriction
    /// when the account may not play the tier, and the
    /// actual tier when the file holds less than named.
    /// A restricted tier is a locked row, never dropped:
    /// dropping it hid the tier Coda shows with its
    /// refusal (PlaybackSourcePicker.swift:255-271).
    /// Collapsing actual into the named quality likewise
    /// relabelled the row onto the held tier and lost
    /// the 标称与实际不符 warning (Models.swift:750-785).
    func qualityOptionLevels(song: AlohaPluginSong)
        async -> [(quality: String, title: String?,
                   restriction: String?, actual: String?)] {
        func levels(_ items: [AlohaJSONValue])
            -> [(quality: String, title: String?,
                 restriction: String?, actual: String?)] {
            items.compactMap { item in
                guard let quality = item["quality"]?.string
                    ?? item.string else { return nil }
                return (quality, item["title"]?.string,
                        item["restriction"]?.string,
                        item["actual"]?.string)
            }
        }
        guard has("playback.audio@1", "qualityOptions") else {
            return levels(registration.value("playback.audio@1", "qualities")?.array ?? [])
        }
        guard let value = try? await call(
            "playback.audio@1", "qualityOptions", AlohaPluginModels.json(song))
        else { return [] }
        return levels(value.array ?? value["items"]?.array ?? value["options"]?.array ?? [])
    }
    // MARK: - Descriptor (ScriptPlatform.swift:121-233, Aloha-shaped)

    private static let features: [(capability: String, member: String, features: [String])] = [
        ("search@1", "searchSongs", ["searchSongs"]), ("search@1", "searchAlbums", ["searchAlbums"]),
        ("search@1", "searchArtists", ["searchArtists"]), ("search@1", "searchPlaylists", ["searchPlaylists"]),
        ("search@1", "suggestions", ["searchSuggestions"]),
        ("songs@1", "getSongs", ["songDetails"]),
        ("playback.audio@1", "getAudioSource", ["playback"]), ("playback.audio@1", "qualityOptions", ["audioQualities"]),
        ("reports@1", "reportPlayback", ["playbackReporting"]), ("reports@1", "recentPlay", ["playbackReporting"]),
        ("lyrics@1", "getLyrics", ["lyrics"]),
        ("auth@1", "createQr", ["login"]), ("auth@1", "getProfile", ["profile"]),
        ("library@1", "getUserPlaylists", ["userPlaylists"]), ("library@1", "getLikedSongs", ["likedSongs"]),
        ("library@1", "getUserAlbums", ["collectionAlbums"]), ("library@1", "getFollowedArtists", ["collectionArtists"]),
        ("library@1", "getRecentSongs", ["recentPlays"]),
        ("catalog@1", "getPlaylistDetail", ["playlistDetail"]), ("catalog@1", "getAlbumDetail", ["albumDetail"]),
        ("catalog@1", "getArtistDetail", ["artistDetail"]), ("catalog@1", "getArtistAlbums", ["artistAlbums"]),
        ("catalog@1", "getSimilarArtists", ["similarArtists"]), ("catalog@1", "getSimilarSongs", ["personalizedSuggestions"]),
        ("recommendations@1", "getDailySongs", ["dailySongs"]), ("recommendations@1", "getRecommendedSongs", ["recommendedSongs"]),
        ("recommendations@1", "getPersonalFm", ["personalFM"]),
        ("recommendations@1", "getRecommendedCollections", ["recommendedPlaylists"]),
        ("recommendations@1", "dislikeSong", ["recommendationFeedback", "fmFeedback"]),
        ("recommendations@1", "getIntelligenceList", ["intelligenceList"]),
        ("mutations@1", "likeSong", ["favoriteChanges"]), ("mutations@1", "createPlaylist", ["playlistCreation"]),
        ("mutations@1", "deletePlaylist", ["playlistDeletion"]),
        ("mutations@1", "updatePlaylistTracks", ["playlistTrackAddition", "playlistChanges"]),
        ("mutations@1", "subscribePlaylist", ["playlistSubscriptions"]),
        ("coda.home@1", "getHomeSongs", ["regionalSongs"]),
        ("coda.charts@1", "getToplists", ["toplists", "toplistSongs"]),
        ("coda.comments@1", "getComments", ["comments"]), ("coda.comments@1", "postComment", ["commentChanges"]),
        ("coda.browse@1", "getNewAlbums", ["newAlbums"]), ("coda.browse@1", "getTopArtists", ["topArtists"]),
        ("coda.browse@1", "getHighQualityPlaylists", ["highQualityPlaylists"]),
        ("coda.browse@1", "getRadarPlaylists", ["radarPlaylists"]),
        ("coda.cloud@1", "getCloudTracks", ["cloud"]), ("coda.cloud@1", "uploadCloudFile", ["cloudChanges"]),
        ("coda.stats@1", "getPlayRanking", ["playRanking"]), ("coda.stats@1", "getListeningRank", ["playRanking"]),
        ("coda.stats@1", "getProfileStatistics", ["profileStatistics"]),
    ]

    static func makeDescriptor(source: AlohaPluginManifest.Source,
                               registration: AlohaPluginSourceRegistration) -> AlohaPlatformDescriptor {
        var features: Set<String> = []
        for entry in Self.features where registration.has(entry.capability, entry.member) {
            features.formUnion(entry.features)
        }
        // Login needs both a way in and a way to restore the session.
        if registration.has("auth@1", "webLogin") || registration.has("auth@1", "submitLoginForm") {
            features.insert("login")
        }
        let palette = (source.mark?.palette ?? []).compactMap { UInt32($0.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) }
        var descriptor = AlohaPlatformDescriptor(
            provider: source.id, name: source.name.localized, shortName: (source.shortName ?? source.name).localized,
            palette: palette.count >= 4 ? Array(palette.prefix(4)) : [0x8E8E93, 0xAEAEB2, 0x636366, 0xC7C7CC],
            glyph: source.mark?.glyph, features: features)
        let values = registration.capabilities["recommendations@1"]?.values ?? [:]
        if let title = values["dailyTitle"]?.string { descriptor.dailySongsTitle = title }
        let library = registration.capabilities["library@1"]?.values ?? [:]
        if let title = library["playlistSectionTitle"]?.string {
            descriptor.playlistSectionTitle = title
        }
        // Home blocks/modules (ScriptPlatform.swift:157-186).
        let home = registration.capabilities["coda.home@1"]
        let blocks: [AlohaHomeBlock] = (home?.values["blocks"]?.array ?? []).compactMap { block in
            guard let slot = block["slot"]?.string, let title = block["title"]?.string else { return nil }
            return AlohaHomeBlock(slot: slot, title: title,
                                  layout: block["layout"]?.string == "songs" ? .songs : .playlists,
                                  requiresLogin: block["requiresLogin"]?.bool ?? false,
                                  isOptional: block["optional"]?.bool ?? true)
        }
        descriptor.homeBlocks = blocks
        if let names = home?.values["modules"]?.array {
            descriptor.homeModules = names.compactMap(\.string).map { name in
                switch name {
                case "similar": .similar
                case "scenes": .scenes
                case "albums": .albums
                case "artists": .artists
                default: .discovery(name)
                }
            }
        } else {
            descriptor.homeModules = (features.contains("personalizedSuggestions") ? [.similar] : [])
                + blocks.map { .discovery($0.slot) }
                + (features.contains("newAlbums") ? [.albums] : [])
                + (features.contains("topArtists") ? [.artists] : [])
        }
        if let title = home?.values["dailyTitle"]?.string { descriptor.homeDailyTitle = title }
        if let mix = home?.values["continuousMix"]?.string,
           ["guessYouLike", "personalFM", "scenes"].contains(mix) {
            descriptor.continuousMix = mix
        }
        descriptor.renamesPlaylists = registration.has("mutations@1", "renamePlaylist")
        descriptor.namesOwnQualityTiers = registration.capabilities["playback.audio@1"]?.values["namesOwnTiers"]?.bool ?? false
        return descriptor
    }

    // MARK: - Session (ScriptPlatform.swift:235-395)

    var hasSession: Bool { !credentials.isEmpty }
    var activeUserID: String { profile?.userID ?? credentials.platformUserID }
    var sessionCredentials: [String: String] { credentials }
    var sessionProfile: AlohaPlatformProfile? { profile }

    private func pushSession(_ member: String, _ arguments: AlohaJSONValue...) {
        let previous = sessionUpdate
        let runtime = runtime, id = source.id
        let has = has("auth@1", member)
        sessionUpdate = Task {
            await previous?.value
            guard has else { return }
            _ = try? await runtime.invoke(source: id, capability: "auth@1", member: member, arguments)
        }
    }

    func restoreSession(credentials: [String: String], userID: String, nickname: String, avatarURL: String?,
                        vipType: Int? = nil) {
        self.credentials = Self.credentials(credentials, userID: userID)
        profile = AlohaPlatformProfile(userID: userID, nickname: nickname, avatarURL: avatarURL,
                                       vipType: vipType ?? 0, vipKnown: vipType != nil)
        pushSession("restoreSession", .from(self.credentials))
    }

    /// Keeps the fingerprint, as a renewal on this device does: the account,
    /// and with it the loaded profile and library, stays the same.
    func adoptRenewedSession(_ renewed: [String: String]) {
        guard hasSession, !renewed.isEmpty, renewed != credentials else { return }
        credentials = renewed
        pushSession("restoreSession", .from(renewed))
    }

    /// Identifies a saved session across snapshot checks.
    /// NetEase hashes `MUSIC_U` to stay compatible with pre-plugin snapshots.
    nonisolated static func sessionFingerprint(for provider: String, credentials: [String: String]) -> String? {
        guard !credentials.isEmpty else { return nil }
        if provider == "netease",
           let token = credentials["MUSIC_U"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !token.isEmpty {
            return CryptoKit.SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let canonical = credentials.keys.sorted().map { "\($0)=\(credentials[$0] ?? "")" }.joined(separator: "&")
        return CryptoKit.SHA256.hash(data: Data(canonical.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// An account's credentials with its user ID: accounts saved
    /// before plugins (NetEase's cookies) never carried `userid`.
    nonisolated static func credentials(_ credentials: [String: String], userID: String) -> [String: String] {
        var credentials = credentials
        if credentials.platformUserID.isEmpty, !userID.isEmpty, !credentials.isEmpty {
            credentials["userid"] = userID
        }
        return credentials
    }

    func clearSession() {
        credentials = [:]
        profile = nil
        pushSession("logout")
    }

    func makeQRLogin() -> AlohaPlatformQRLogin? {
        // Coda `ScriptPlatform.swift:301-303`: any offered method
        // (qr/sms/web) makes a login; web-only plugins (YouTube)
        // must not fall back to the bare QR page.
        AlohaScriptQRLogin.methods(of: self).isEmpty ? nil : AlohaScriptQRLogin(platform: self)
    }

    func prepareSession() async {
        _ = await renewSessionIfNeeded()
    }

    @discardableResult
    private func renewSessionIfNeeded() async -> (renewed: Bool, nextCheckSeconds: Double?) {
        guard hasSession, has("auth@1", "refreshSession") else { return (false, nil) }
        let snapshot = credentials
        guard let value = try? await call("auth@1", "refreshSession", .from(snapshot)) else { return (false, 300) }
        guard credentials == snapshot else { return (false, nil) }
        let nextDelay = value["nextCheckSeconds"]?.double
        let renewed = Self.credentials(value["credentials"])
        guard !renewed.isEmpty, renewed != snapshot else { return (false, nextDelay) }
        credentials = renewed
        pushSession("restoreSession", .from(renewed))
        return (true, nextDelay)
    }

    func refreshSessionProfile() async -> Bool {
        guard hasSession, let value = try? await call("auth@1", "getProfile", .from(credentials)),
              let next = Self.profile(value) else { return false }
        let changed = next != profile
        profile = next
        return changed
    }

    func revokeSession(_ credentials: [String: String]) async throws {
        if has("auth@1", "revoke") { _ = try await call("auth@1", "revoke", .from(credentials)) }
    }

    func identify(credentials: [String: String], nickname: String) async throws -> AlohaPlatformProfile {
        // The plugin checks the credentials here; a rejection stands.
        if has("auth@1", "getProfile") {
            let value = try await call("auth@1", "getProfile", .from(credentials))
            if let profile = Self.profile(value) {
                return AlohaPlatformProfile(userID: profile.userID, nickname: profile.nickname.isEmpty ? nickname : profile.nickname,
                                            avatarURL: profile.avatarURL, vipType: profile.vipType,
                                            vipKnown: profile.vipKnown)
            }
        }
        let id = credentials.platformUserID
        guard !id.isEmpty else { throw AlohaPluginError.host("auth-required", L.string("accounts.error.invalidLogin")) }
        return AlohaPlatformProfile(userID: id, nickname: credentials["nickname"] ?? nickname, avatarURL: credentials["avatar"])
    }

    func validity(of credentials: [String: String], userID: String) async throws -> AlohaAccountValidity {
        guard has("auth@1", "validate") else { return .unknown }
        let value = try await call("auth@1", "validate", .from(Self.credentials(credentials, userID: userID)))
        return switch value.string ?? value["status"]?.string {
        case "valid": .valid
        case "invalid": .invalid
        default: .unknown
        }
    }

    nonisolated static func profile(_ value: AlohaJSONValue) -> AlohaPlatformProfile? {
        guard let id = value["userId"]?.string ?? value["userID"]?.string
                ?? value["id"]?.string, !id.isEmpty else { return nil }
        // Membership spellings plugins actually return:
        // Coda vipType (Models.swift:12-25), plus boolean
        // isVip/vip and a membership label. Absent stays
        // unknown — never invent 非会员.
        var vipType = value["vipType"]?.int
        if vipType == nil, let flag = value["isVip"]?.bool ?? value["vip"]?.bool {
            vipType = flag ? 1 : 0
        }
        if vipType == nil, let label = value["membership"]?.string?.lowercased() {
            if label.contains("vip") || label.contains("member")
                || label.contains("会员") { vipType = 1 }
            else if label.contains("free") || label.contains("非") { vipType = 0 }
        }
        return AlohaPlatformProfile(
            userID: id,
            nickname: value["nickname"]?.string ?? value["name"]?.string ?? "",
            avatarURL: value["avatarUrl"]?.string ?? value["avatarURL"]?.string
                ?? value["avatar"]?.string,
            vipType: vipType ?? 0, vipKnown: vipType != nil)
    }

    nonisolated static func credentials(_ value: AlohaJSONValue?) -> [String: String] {
        (value?.object ?? [:]).compactMapValues(\.string)
    }
}

/// `auth@1` QR sign-in: `createQr(channel?)` gives a code, `checkLogin(key)` its state.
/// (Coda `ScriptQRLogin`, `ScriptPlatform.swift:397-479`.)
@MainActor
final class AlohaScriptQRLogin: AlohaPlatformQRLogin {
    private struct ChannelSpec {
        let channel: Channel
        let prompt: String?
        let singleDeviceHint: String?
    }

    private weak var platform: AlohaScriptPlatform?
    private let channelSpecs: [ChannelSpec]
    private var key: String?
    private var promptText = ""
    let pluginID: String
    private let offered: [Method]
    private var relay: AnyCancellable?

    /// Sending a text and signing in may stop at a check of the platform's own,
    /// which the user takes their time over. (Coda `ScriptPlatform.swift:414-416`.)
    private static let formTimeout: TimeInterval = 10 * 60

    /// Coda `ScriptQRLogin.methods(of:)` (`ScriptPlatform.swift:418-429`).
    static func methods(of platform: AlohaScriptPlatform) -> [Method] {
        Method.allCases.filter {
            switch $0 {
            case .qr: return platform.has("auth@1", "createQr")
            case .sms: return platform.has("auth@1", "sendSmsCode") && platform.has("auth@1", "smsLogin")
            case .web: return platform.has("auth@1", "webLogin")
            }
        }
    }

    init(platform: AlohaScriptPlatform) {
        self.platform = platform
        pluginID = platform.runtime.manifest.id
        let raw = platform.registration.value("auth@1", "qrChannels")?.array ?? []
        channelSpecs = raw.compactMap { item in
            guard let id = item["id"]?.string, let name = item["name"]?.string else { return nil }
            return ChannelSpec(channel: Channel(id: id, name: name), prompt: item["prompt"]?.string,
                               singleDeviceHint: item["singleDeviceHint"]?.string)
        }
        offered = Self.methods(of: platform)
        super.init()
        channel = channelSpecs.first?.channel
        method = offered.first ?? .qr
        // A page the plugin shows goes over this sign-in; redraw the sheet with it.
        AlohaPluginInterface.shared.register(self)
        relay = AlohaPluginInterface.shared.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    private var page: AlohaPluginWebPage? {
        AlohaPluginInterface.shared.page.flatMap { $0.plugin.id == pluginID ? $0 : nil }
    }
    private var webSession: AlohaPluginWebSession? {
        AlohaPluginInterface.shared.webSession.flatMap { $0.isOverSignIn && $0.pluginID == pluginID ? $0 : nil }
    }
    override var verification: AnyView? {
        if let webSession { return AnyView(AlohaPluginWebSessionView(session: webSession).id(webSession.id).interactiveDismissDisabled()) }
        return page.map { AnyView(AlohaPluginWebPageView(page: $0).id($0.id).interactiveDismissDisabled()) }
    }
    override func cancelVerification() {
        webSession?.cancel()
        page?.dismiss()
    }

    private var selectedSpec: ChannelSpec? { channelSpecs.first { $0.channel.id == channel?.id } ?? channelSpecs.first }

    override var channels: [Channel] { channelSpecs.map(\.channel) }
    override var prompt: String {
        if !promptText.isEmpty { return promptText }
        if let spec = selectedSpec?.prompt { return spec }
        return ""
    }
    override var singleDeviceHint: String? { selectedSpec?.singleDeviceHint }
    override var hasPendingCode: Bool { key != nil }
    override func discardPendingCode() { key = nil; promptText = "" }
    override func cancel() {
        if let key { abandon(key) }
        cancelForm()
    }
    override func cancelForm() {
        cancelVerification()
        guard let platform, platform.has("auth@1", "cancelLogin") else { return }
        Task { _ = try? await platform.call("auth@1", "cancelLogin") }
    }
    private func abandon(_ key: String) {
        guard let platform, platform.has("auth@1", "cancelQr") else { return }
        Task { _ = try? await platform.call("auth@1", "cancelQr", .string(key)) }
    }

    override var methods: [Method] { offered }

    // Coda `ScriptPlatform.swift:486-506` (sms/web forms).
    override func sendSmsCode(phone: String) async throws -> Int {
        let result = try await form("sendSmsCode", .object(["phone": .string(phone), "countryCode": .string("86")]))
        return Int(result["resendSeconds"]?.double ?? 60)
    }
    override func signIn(phone: String, smsCode: String) async throws -> Confirmed {
        try confirmed(await form("smsLogin", .object(["phone": .string(phone), "countryCode": .string("86"), "code": .string(smsCode)])))
    }
    override func signInOnWeb() async throws -> Confirmed { try confirmed(await form("webLogin")) }

    private func form(_ member: String, _ arguments: AlohaJSONValue...) async throws -> AlohaJSONValue {
        guard let platform else { throw AlohaPluginError.host("script", L.string("accounts.qr.failedShort")) }
        return try await platform.call("auth@1", member, arguments.first ?? .object([:]), timeout: Self.formTimeout)
    }
    private func confirmed(_ value: AlohaJSONValue) throws -> Confirmed {
        let credentials = AlohaScriptPlatform.credentials(value["credentials"])
        guard !credentials.isEmpty else {
            throw AlohaPluginError.host("script", L.string("accounts.login.noCredentials"))
        }
        return Confirmed(credentials: credentials,
                         nickname: value["nickname"]?.string ?? credentials["nickname"] ?? platform?.descriptor.name ?? "")
    }

    override func run() async throws -> Confirmed? {
        guard let platform else { return nil }
        let appName = selectedSpec?.channel.name ?? platform.descriptor.name
        let key: String
        if let pending = self.key {
            key = pending
        } else {
            beginNewCode()
            let qr: AlohaJSONValue
            if let channelID = channel?.id {
                qr = try await platform.call("auth@1", "createQr", .string(channelID))
            } else {
                qr = try await platform.call("auth@1", "createQr")
            }
            try Task.checkCancellation()
            guard let code = qr["key"]?.string else { throw AlohaPluginError.host("script", "createQr returned no key") }
            if let image = qr["imageBase64"]?.string, let data = Data(base64Encoded: image) {
                self.image = UIImage(data: data)
            } else if let url = qr["url"]?.string {
                self.image = Self.qrImage(url)
            }
            promptText = qr["prompt"]?.string ?? selectedSpec?.prompt
                ?? String(format: L.string("accounts.qr.promptGeneric"), appName)
            status = L.string("accounts.qr.waitingScan")
            key = code
            self.key = code
        }
        return try await poll(confirmingIn: appName) { [weak platform] in
            guard let platform else { return .expired }
            let state = try await platform.call("auth@1", "checkLogin", .string(key))
            switch state["status"]?.string {
            case "scanned": return .scanned
            case "expired": return .expired
            case "error": return .error(state["message"]?.string ?? L.string("accounts.qr.failedShort"))
            case "confirmed":
                let credentials = AlohaScriptPlatform.credentials(state["credentials"])
                return .success(Confirmed(credentials: credentials,
                                          nickname: state["nickname"]?.string ?? credentials["nickname"] ?? appName))
            default: return .waiting
            }
        }
    }
}

// MARK: - QR login base (Coda PlatformQRLogin.swift:1-111)

/// One QR sign-in attempt on a platform. The login sheet shows the code,
/// the status and the channel picker; the platform subclass fetches the code
/// and waits for confirmation. Kept across app switches, so returning from
/// the official app resumes the same code instead of asking for a new one.
@MainActor
class AlohaPlatformQRLogin: ObservableObject {
    /// A way to sign in. (Coda `PlatformQRLogin.swift:14-24`.)
    enum Method: String, CaseIterable, Identifiable {
        case qr, sms, web
        var id: String { rawValue }
        var title: String {
            switch self {
            case .qr: return L.string("accounts.login.method.qr")
            case .sms: return L.string("accounts.login.method.sms")
            case .web: return L.string("accounts.login.method.web")
            }
        }
    }

    struct Channel: Identifiable, Hashable {
        let id: String
        let name: String
    }

    struct Confirmed {
        let credentials: [String: String]
        let nickname: String
    }

    @Published var image: UIImage?
    @Published var status = L.string("accounts.qr.loading")
    @Published var channel: Channel?
    @Published var method = Method.qr
    /// What went wrong, or what to do next, on the phone form and the web page.
    @Published var message: String?
    @Published var codeSent = false
    @Published var phone = ""
    @Published var smsCode = ""
    @Published var resendDate: Date?

    /// The ways this platform offers, in the order shown.
    var methods: [Method] { [.qr] }

    /// Choices of code (QQ: QQ, WeChat, QQ Music App); empty when there is one.
    var channels: [Channel] { [] }
    /// The line above the code: which app scans it.
    var prompt: String { "" }
    /// Same-device advice for channels whose app may not read a code from the photo library.
    var singleDeviceHint: String? { nil }
    /// A code is waiting for confirmation and can be picked up after an app switch.
    var hasPendingCode: Bool { false }
    /// Whether the sheet keeps the app-switch watcher on even without a pending code.
    var watchesForeground: Bool { hasPendingCode }
    /// Whether returning to the app should rerun `run()` for the pending code.
    var canResume: Bool { hasPendingCode }
    /// A check the platform puts over the code (Qishui's security verification).
    var verification: AnyView? { nil }
    func cancelVerification() {}

    /// Shows a new code (or resumes the pending one) and waits until the
    /// login is confirmed. Nil when the code expired or the platform refused
    /// it; `status` then says so.
    func run() async throws -> Confirmed? { nil }
    /// Forgets the pending code, so the next run shows a new one.
    func discardPendingCode() {}
    /// The sheet went away.
    func cancel() {}
    func sendSmsCode(phone: String) async throws -> Int {
        throw AlohaPluginError.host("unsupported", L.string("plugin.error.unsupportedFeature"))
    }
    func signIn(phone: String, smsCode: String) async throws -> Confirmed {
        throw AlohaPluginError.host("unsupported", L.string("plugin.error.unsupportedFeature"))
    }
    /// Opens the platform's page and waits until the user signed in there.
    func signInOnWeb() async throws -> Confirmed {
        throw AlohaPluginError.host("unsupported", L.string("plugin.error.unsupportedFeature"))
    }
    func cancelForm() {}

    // Coda `PlatformQRLogin.swift:92-106`.
    static func mainlandPhone(_ text: String) -> String? {
        var digits = text.filter { $0.isASCII && $0.isNumber }
        for prefix in ["0086", "86"] where digits.count == 11 + prefix.count && digits.hasPrefix(prefix) {
            digits.removeFirst(prefix.count)
        }
        return digits.count == 11 && digits.first == "1" ? digits : nil
    }
    static func smsCode(_ text: String) -> String? {
        let digits = text.filter { $0.isASCII && $0.isNumber }
        return (4...8).contains(digits.count) ? digits : nil
    }

    // MARK: Shared helpers

    enum PollResult {
        case waiting, scanned, expired
        case error(String)
        case success(Confirmed)
    }

    /// Consecutive transient failures tolerated while the app is backgrounded.
    static let maxTransientFailures = 15

    /// Clears the code before a new one is fetched.
    func beginNewCode() {
        image = nil
        status = L.string("accounts.qr.loading")
    }

    /// Polls a code every 3 s, riding out network errors from being backgrounded.
    /// `app` names where the user confirms after scanning.
    func poll(confirmingIn app: String, _ once: @escaping @MainActor () async throws -> PollResult) async throws -> Confirmed? {
        var failures = 0
        while !Task.isCancelled {
            try await AlohaQRLoginForeground.pause(seconds: 3)
            let result: PollResult
            do {
                result = try await AlohaQRLoginForeground.request { try await once() }
                failures = 0
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures += 1
                if failures >= Self.maxTransientFailures { throw error }
                continue
            }
            try Task.checkCancellation()
            switch result {
            case .waiting: status = L.string("accounts.qr.waitingScan")
            case .scanned: status = String(format: L.string("accounts.qr.scannedConfirm"), app)
            case .expired: discardPendingCode(); status = L.string("accounts.qr.expiredRefresh"); return nil
            case .error(let message): discardPendingCode(); status = message; return nil
            case .success(let confirmed): discardPendingCode(); return confirmed
            }
        }
        throw CancellationError()
    }

    static func qrImage(_ value: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        guard let output = filter.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func singleDeviceHint(app: String) -> String {
        String(format: L.string("accounts.qr.singleDeviceHint"), app)
    }
}

/// App-switch handling shared by the QR login sheets (single-device flow:
/// screenshot the code, scan it from the photo library in the official app,
/// come back). (Coda `QRLoginForeground`,
/// `QRLoginLifecycle.swift:16-95`.)
@MainActor
enum AlohaQRLoginForeground {
    /// Returns once the app is in the foreground again. Inactive counts as
    /// away: it is the first step of every app switch.
    static func wait() async throws {
        while UIApplication.shared.applicationState != .active {
            try await Task.sleep(for: .milliseconds(300))
        }
        try Task.checkCancellation()
    }

    /// Sleeps between polls, but returns as soon as the app is back from
    /// another app, so the status is checked right away instead of after the
    /// rest of the interval.
    static func pause(seconds: Double) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        var wasAway = false
        while Date() < deadline {
            try await Task.sleep(for: .milliseconds(250))
            let active = UIApplication.shared.applicationState == .active
            if !active { wasAway = true } else if wasAway { break }
        }
        try await wait()
    }

    /// Runs one status request. If the app leaves and comes back while it is
    /// still in flight, the suspension cut it off: it would otherwise hang
    /// until the request timeout and the sheet would not react after the user
    /// confirmed in the official app. The request is dropped and a transient
    /// error thrown, so the loop asks again at once with the same code.
    static func request<T>(_ operation: @escaping @MainActor () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { @MainActor in try await operation() }
            group.addTask { @MainActor in
                var wasAway = UIApplication.shared.applicationState != .active
                while true {
                    try await Task.sleep(for: .milliseconds(250))
                    let active = UIApplication.shared.applicationState == .active
                    if !active { wasAway = true } else if wasAway { break }
                }
                throw URLError(.networkConnectionLost)
            }
            defer { group.cancelAll() }
            while let result = try await group.next() {
                if let result { return result }
            }
            throw CancellationError()
        }
    }

    /// Runs the step that saves a confirmed login in the foreground, retrying
    /// when a suspension cut its requests off: the code is already used up, so
    /// failing here would lose the login.
    static func retrying<T>(_ operation: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            try await wait()
            do { return try await operation() }
            catch let error where isTransient(error) && attempt < 8 {
                attempt += 1
                try await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Connection-level failures (worth retrying) versus answers from the
    /// service such as expiry or cancellation (final).
    static func isTransient(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if error is URLError { return true }
        let domain = (error as NSError).domain
        return domain == NSPOSIXErrorDomain || domain == NSURLErrorDomain
    }
}

extension View {
    /// Asks for background time while the user is away scanning, so a request
    /// already in flight can finish, and calls `onActive` when the app is back.
    /// (Coda `qrLoginLifecycle`, `QRLoginLifecycle.swift:97-123`.)
    func alohaQRLoginLifecycle(isPending: Bool, onActive: @escaping () -> Void) -> some View {
        modifier(AlohaQRLoginLifecycle(isPending: isPending, onActive: onActive))
    }
}

private struct AlohaQRLoginLifecycle: ViewModifier {
    let isPending: Bool
    let onActive: () -> Void
    @State private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                guard isPending, backgroundTask == .invalid else { return }
                backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Music account QR login") {
                    endBackgroundTask()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                endBackgroundTask()
                onActive()
            }
            .onDisappear { endBackgroundTask() }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
