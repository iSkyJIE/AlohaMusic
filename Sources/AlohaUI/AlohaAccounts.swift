import Combine
import Foundation
import QuartzCore
import SwiftUI
import UIKit

// Platform accounts, ported from Coda 0.1.6 (575e364):
// - Login gating + switcher + empty state:
//   `Features/Pages/MusicAccountsSection.swift:462-529`
//   (`LoginSheet`/`PlatformLoginPanel`), with Jack's tweak:
//   no bottom 取消， an aux-nav back button instead.
// - QR page: `Features/Pages/PlatformLoginSheet.swift:1-45`;
//   frame `Features/Shared/LoginQRCodeFrame.swift:1-27`;
//   session holder `Features/Shared/PlatformLoginSession.swift:1-134`.
// - Account cards/actions/validity badge/removal dialog:
//   `MusicAccountsSection.swift:25-160, 388-410` +
//   `Features/Shared/AccountSwitcherCard.swift:42-137`
//   (SwitcherCard) + `Features/Pages/MusicAccountCard.swift:1-38`
//   (switch mark + muted background), embedded in 来源与账号's
//   账户 section (Jack 2026-12-12). The flowing artwork
//   background (`MusicAccountCard.swift:23-27` ->
//   `Features/Home/FlowingMixArtwork.swift`): animated
//   clouds ported (AlohaFlowingMixArtwork below). Card
//   tap toggles aggregate
//   use/don't-use exactly as Coda
//   (`MusicAccountsSection.swift:176-200` accountCard/
//   guestCard -> `AggregateMode.toggle/toggleGuest`,
//   `Core/Storage/AggregateMode.swift:143-174`): bright
//   flowing + check when used, muted + minus when not
//   (`AccountSwitcherCard.swift:50-52`,
//   `MusicAccountCard.swift:4-15`). Login only via the
//   登录账号 action row (`MusicAccountsSection.swift:
//   118-128`) and the guest card's context menu (:190);
//   removal only via the account card's context menu
//   (:179-183) + dialog (:388-410).
// - Platforms exist only while a plugin provides them
//   (enabled sources); with none, the account card opens the
//   尚未安装平台插件 sheet. Login is the plugin's own
//   `auth@1` QR flow; there is no built-in platform login.
//
// - Actions group （登录账号 / 导出登录数据到剪贴板 /
//   从剪贴板导入登录数据）: `MusicAccountsSection.swift:
//   104-144` (actionsSection), export/import
//   `Core/Storage/MusicAccountManager.swift:78-140`
//   (`LoginTransfer` coda-login v1, same wire format),
//   pasteboard `Core/PlatformCompatibility.swift:108-112`.
//   The settings account card always opens this page
//   (Jack 2026-12-12); it never pops the install-plugin
//   sheet. With no plugin the page shows just the actions
//   group, and 登录账号 opens the 尚未安装平台插件 sheet.
//
// Deviations (stated, never faked): one account per source —
// Coda's multi-account manager is not ported; card
// reorder (context-menu 上移/下移, MusicAccountsSection
// .swift:177,192,227-247) is ported over card-entry ids.
// Aggregate state is
// per-platform (`AlohaAggregateMode` below, mirroring
// `AggregateMode.swift:18-24,143-174`); browsing/search
// include only used platforms (`browsingProviders`
// :104-106; Coda search uses every platform :109, Aloha
// follows Jack: search too only used platforms).
// Credentials live in the Keychain (`aloha-account-<source>`),
// never on disk. The pre-plugin NetEase login
// (`aloha-netease-account`) is kept only as the legacy
// handover source for `secrets.legacy`.

/// One saved login for one plugin source.
struct AlohaPluginAccountRecord: Codable, Equatable {
    var credentials: [String: String]
    var nickname: String
    var userID: String
    var avatarURL: String?
    /// Membership the plugin reported (vipType); nil =
    /// never reported, badge stays hidden. Optional so
    /// records saved before it still decode.
    var vipType: Int? = nil
}

@MainActor
final class AlohaAccountStore: ObservableObject {
    static let shared = AlohaAccountStore()

    @Published private(set) var accounts: [String: AlohaPluginAccountRecord] = [:]
    @Published private(set) var validity: [String: AlohaAccountValidity] = [:]

    private static let indexKey = "aloha.accounts.sources"

    private init() { reload() }

    private func keychain(_ source: String) -> MusicServerKeychain {
        MusicServerKeychain(service: "aloha-account-\(source)")
    }

    func reload() {
        var loaded: [String: AlohaPluginAccountRecord] = [:]
        var sources = Set(UserDefaults.standard.stringArray(forKey: Self.indexKey) ?? [])
        // Legacy per-plugin blobs were keyed by plugin id, which
        // for the old inferred runtime equalled the source id.
        for entry in AlohaPluginManager.shared.enabledSources { sources.insert(entry.source.id) }
        for source in sources {
            if let record = loadRecord(source) { loaded[source] = record }
        }
        accounts = loaded
        UserDefaults.standard.set(Array(loaded.keys).sorted(), forKey: Self.indexKey)
    }

    private func loadRecord(_ source: String) -> AlohaPluginAccountRecord? {
        let saved = keychain(source).passwords()
        if let raw = saved["record"],
           let record = try? JSONDecoder().decode(AlohaPluginAccountRecord.self, from: Data(raw.utf8)),
           !record.credentials.isEmpty {
            return record
        }
        // Old inferred-runtime format: `credentials` JSON + `nickname`.
        if let raw = saved["credentials"],
           let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any] {
            var credentials: [String: String] = [:]
            for (key, value) in json { credentials[key] = "\(value)" }
            guard !credentials.isEmpty else { return nil }
            let record = AlohaPluginAccountRecord(
                credentials: credentials, nickname: saved["nickname"] ?? "",
                userID: credentials.platformUserID, avatarURL: nil)
            persist(source, record)
            return record
        }
        return nil
    }

    private func persist(_ source: String, _ record: AlohaPluginAccountRecord?) {
        let kc = keychain(source)
        if let record, let data = try? JSONEncoder().encode(record) {
            try? kc.setPassword(String(decoding: data, as: UTF8.self), for: "record")
            try? kc.setPassword(nil, for: "credentials")
            try? kc.setPassword(nil, for: "nickname")
        } else {
            try? kc.removeAll()
        }
    }

    /// Real installed-plugin count from the registry
    /// (Jack 2026-12-12: the card must show how many are
    /// installed, not 未安装插件 forever). Installed means
    /// in `AlohaPluginManager.plugins`, whatever the
    /// source's enabled/registered state — the old subtitle
    /// read `enabledSources`, so an installed-but-not-yet-
    /// enabled/registered plugin still read 未安装插件.
    var installedPluginCount: Int {
        AlohaPluginManager.shared.plugins.filter { !$0.isDevelopment }.count
    }

    /// First signed-in platform among installed plugins, in
    /// registry order: drives the settings card's dynamic
    /// avatar (Coda `AccountSwitcherCard.swift:100-118`:
    /// avatar URL, else nickname initial) and subtitle.
    var accountCardIdentity: (source: AlohaPluginManifest.Source,
                              record: AlohaPluginAccountRecord)? {
        for plugin in AlohaPluginManager.shared.plugins where !plugin.isDevelopment {
            for source in plugin.manifest.sources {
                if let record = accounts[source.id] { return (source, record) }
            }
        }
        return nil
    }

    /// Settings account-card subtitle: real installed count,
    /// then the signed-in platform/nickname or 未登录;
    /// 未安装插件 only when the registry is truly empty.
    var accountCardSubtitle: String {
        let count = installedPluginCount
        guard count > 0 else { return L.string("accounts.noPlugin") }
        let installed = String(format: L.string("accounts.installedPlugins"), count)
        guard let identity = accountCardIdentity else {
            return "\(installed) · \(L.string("accounts.notLoggedIn"))"
        }
        let name = identity.source.name.localized
        let who = identity.record.nickname.isEmpty
            ? name : "\(name) · \(identity.record.nickname)"
        return "\(installed) · \(who)"
    }

    /// A plugin platform arrived (installed/enabled/restarted):
    /// hand it the saved session, if any, and check validity.
    func restoreSession(onArrivalOf platform: AlohaScriptPlatform) {
        reload()
        guard let record = accounts[platform.provider] else { return }
        platform.restoreSession(credentials: record.credentials, userID: record.userID,
                                nickname: record.nickname, avatarURL: record.avatarURL,
                                vipType: record.vipType)
        Task { await refreshValidity(source: platform.provider) }
    }

    func refreshValidity(source: String) async {
        guard let record = accounts[source],
              let platform = AlohaPluginManager.shared.platform(forSource: source),
              platform.has("auth@1", "validate") else {
            validity[source] = .unknown
            return
        }
        validity[source] = .checking
        validity[source] = (try? await platform.validity(of: record.credentials, userID: record.userID)) ?? .unknown
    }

    /// Refresh every signed-in platform's profile
    /// (auth@1.getProfile) and persist nickname/avatar/
    /// membership, so 音源优选's account header shows
    /// the real 会员/非会员 badge (Jack 2026-12-21:
    /// refreshSessionProfile existed but nothing called
    /// it, so the badge never had data). Platforms that
    /// report no membership keep vipType nil.
    func refreshProfiles() async {
        let sources = accounts.keys.sorted()
        await withTaskGroup(of: Void.self) { group in
            for source in sources {
                group.addTask { @MainActor in
                    guard let platform = AlohaPluginManager.shared
                            .platform(forSource: source),
                          platform.hasSession,
                          await platform.refreshSessionProfile(),
                          let profile = platform.signedInProfile,
                          var record = self.accounts[source] else { return }
                    if !profile.nickname.isEmpty { record.nickname = profile.nickname }
                    if let avatar = profile.avatarURL { record.avatarURL = avatar }
                    if profile.vipKnown { record.vipType = profile.vipType }
                    self.persist(source, record)
                    self.accounts[source] = record
                }
            }
        }
    }

    /// Saves a confirmed QR login: identify first (the plugin
    /// reports the profile), then persist and restore.
    func save(source: String, confirmed: AlohaPlatformQRLogin.Confirmed) async throws {
        guard let platform = AlohaPluginManager.shared.platform(forSource: source) else {
            throw AlohaPluginError.host("account", L.string("accounts.error.invalidLogin"))
        }
        let profile = try await AlohaQRLoginForeground.retrying {
            try await platform.identify(credentials: confirmed.credentials, nickname: confirmed.nickname)
        }
        let record = AlohaPluginAccountRecord(
            credentials: AlohaScriptPlatform.credentials(confirmed.credentials, userID: profile.userID),
            nickname: profile.nickname.isEmpty ? confirmed.nickname : profile.nickname,
            userID: profile.userID, avatarURL: profile.avatarURL,
            vipType: profile.vipKnown ? profile.vipType : nil)
        persist(source, record)
        accounts[source] = record
        UserDefaults.standard.set(Array(accounts.keys).sorted(), forKey: Self.indexKey)
        platform.restoreSession(credentials: record.credentials, userID: record.userID,
                                nickname: record.nickname, avatarURL: record.avatarURL,
                                vipType: record.vipType)
        validity[source] = .valid
        AlohaDiagnostics.shared.record("已保存 \(source) 登录", level: "info", tag: "account")
    }

    // MARK: Export / import login data
    // (Coda `MusicAccountManager.swift:78-140`)

    /// Coda `LoginTransfer` (:78-82), same wire format so a
    /// Coda export imports here and vice versa. `provider` is
    /// the source id string (Aloha sources are open strings).
    struct LoginTransfer: Codable {
        struct Account: Codable {
            let id: String
            let provider: String
            let userID: String
            var nickname: String
            var credentials: [String: String]
            var avatarURL: String? = nil
        }
        let format: String
        let version: Int
        let accounts: [Account]
    }

    /// Coda `TransferError` (:84-92); Aloha names itself.
    enum TransferError: LocalizedError {
        case empty, invalid
        var errorDescription: String? {
            switch self {
            case .empty: return L.string("accounts.transfer.empty")
            case .invalid: return L.string("accounts.transfer.invalid")
            }
        }
    }

    /// Coda `exportLoginData` (:94-103).
    func exportLoginData() throws -> String {
        reload()
        let exported = accounts.keys.sorted().compactMap { source -> LoginTransfer.Account? in
            guard let record = accounts[source] else { return nil }
            let userID = record.userID.isEmpty ? record.credentials.platformUserID : record.userID
            guard !userID.isEmpty, !record.credentials.isEmpty else { return nil }
            return LoginTransfer.Account(
                id: "\(source):\(userID)", provider: source, userID: userID,
                nickname: record.nickname, credentials: record.credentials,
                avatarURL: record.avatarURL)
        }
        guard !exported.isEmpty else { throw TransferError.empty }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(
            LoginTransfer(format: "coda-login", version: 1, accounts: exported))
        return String(decoding: data, as: UTF8.self)
    }

    /// Coda `decodeLoginTransfer` (:106-112): product/version
    /// validation before accessing or writing credentials.
    static func decodeLoginTransfer(_ text: String) throws -> LoginTransfer {
        guard text.utf8.count <= 5_000_000,
              let transfer = try? JSONDecoder().decode(LoginTransfer.self, from: Data(text.utf8)),
              transfer.format == "coda-login", transfer.version == 1,
              !transfer.accounts.isEmpty, transfer.accounts.count <= 100 else {
            throw TransferError.invalid
        }
        return transfer
    }

    /// Coda `importLoginData` (:114-140): validate the whole
    /// payload before writing anything. One account per
    /// source, so an identical saved login counts as already
    /// imported (Coda excludes the active account, :131-139).
    /// Returns how many accounts were newly saved.
    func importLoginData(_ text: String) throws -> Int {
        let transfer = try Self.decodeLoginTransfer(text)
        var seen = Set<String>()
        for item in transfer.accounts {
            // Coda :120-124 + ScriptPlatform acceptsImported
            // (ScriptPlatform.swift:362-365).
            guard !item.provider.isEmpty, !item.userID.isEmpty, item.userID != "0",
                  item.id == "\(item.provider):\(item.userID)",
                  seen.insert(item.id).inserted,
                  !item.credentials.isEmpty,
                  item.credentials.platformUserID == item.userID else {
                throw TransferError.invalid
            }
        }
        var count = 0
        for item in transfer.accounts {
            let record = AlohaPluginAccountRecord(
                credentials: item.credentials, nickname: item.nickname,
                userID: item.userID, avatarURL: item.avatarURL)
            if accounts[item.provider] == record { continue }
            persist(item.provider, record)
            accounts[item.provider] = record
            count += 1
            // Hand the imported session to its platform if it
            // is installed (Coda refreshes after import,
            // MusicAccountsSection.swift:130-133).
            if let platform = AlohaPluginManager.shared.platform(forSource: item.provider) {
                platform.restoreSession(credentials: record.credentials, userID: record.userID,
                                        nickname: record.nickname, avatarURL: record.avatarURL,
                                        vipType: record.vipType)
                Task { await refreshValidity(source: item.provider) }
            }
        }
        UserDefaults.standard.set(Array(accounts.keys).sorted(), forKey: Self.indexKey)
        return count
    }

    /// Removes the saved login (Coda 移除账号： local credentials
    /// go; the platform is told best-effort).
    func remove(source: String) async {
        if let record = accounts[source],
           let platform = AlohaPluginManager.shared.platform(forSource: source) {
            try? await platform.revokeSession(record.credentials)
            platform.clearSession()
        }
        persist(source, nil)
        accounts[source] = nil
        validity[source] = nil
        UserDefaults.standard.set(Array(accounts.keys).sorted(), forKey: Self.indexKey)
    }
}


/// Aggregate use/don't-use per platform, mirroring Coda
/// `AggregateMode` (`Core/Storage/AggregateMode.swift`):
/// `disabledProviders` (signed-in but switched off) and
/// `guestProviders` (switched on without an account),
/// persisted in UserDefaults (:18-24, :33-35; Aloha keys).
@MainActor
final class AlohaAggregateMode: ObservableObject {
    static let shared = AlohaAggregateMode()

    @Published private(set) var disabledProviders: Set<String>
    @Published private(set) var guestProviders: Set<String>
    /// No-auth sources the user explicitly switched off
    /// (Jack 2026-12-12): a plugin with no login (原始
    /// aloha-channels, youtube) is used by default once
    /// enabled — enabling it must give content without a
    /// second card tap. Only an explicit card tap off
    /// lands here; auth platforms keep Coda guest-off.
    @Published private(set) var guestOffProviders: Set<String>
    /// Card order (`AggregateMode.order`/`setOrder`,
    /// AggregateMode.swift): account-card entry ids in
    /// user order; unknown ids keep registry order after.
    @Published private(set) var cardOrder: [String]

    private static let disabledKey = "aloha.aggregate.disabledProviders"
    private static let guestKey = "aloha.aggregate.guestProviders"
    private static let guestOffKey = "aloha.aggregate.guestOffProviders"
    private static let cardOrderKey = "aloha.aggregate.cardOrder"
    private let defaults = UserDefaults.standard

    private init() {
        disabledProviders = Set(defaults.stringArray(forKey: Self.disabledKey) ?? [])
        guestProviders = Set(defaults.stringArray(forKey: Self.guestKey) ?? [])
        guestOffProviders = Set(defaults.stringArray(forKey: Self.guestOffKey) ?? [])
        cardOrder = defaults.stringArray(forKey: Self.cardOrderKey) ?? []
    }

    /// `AggregateMode.setOrder`: persist the card order.
    func setCardOrder(_ order: [String]) {
        cardOrder = order
        defaults.set(order, forKey: Self.cardOrderKey)
    }

    /// `AggregateMode.isEnabled` (:143).
    func isEnabled(_ source: String) -> Bool { !disabledProviders.contains(source) }

    /// `AggregateMode.isUsing` (:148-150), one account per
    /// platform: signed-in card is on while enabled.
    func isUsing(_ source: String, signedIn: Bool, noAuth: Bool = false) -> Bool {
        signedIn ? isEnabled(source) : isUsingGuest(source, noAuth: noAuth)
    }

    /// `AggregateMode.isUsingGuest` (:167); no-auth sources
    /// default on unless explicitly switched off (above).
    func isUsingGuest(_ source: String, noAuth: Bool = false) -> Bool {
        isEnabled(source) && (guestProviders.contains(source)
            || (noAuth && !guestOffProviders.contains(source)))
    }

    /// `AggregateMode.browsingProviders` (:104-106): only
    /// used platforms feed 推荐/探索/搜索.
    func isBrowsing(_ source: String, signedIn: Bool, noAuth: Bool = false) -> Bool {
        signedIn ? isEnabled(source) : isUsingGuest(source, noAuth: noAuth)
    }

    /// Card tap (`MusicAccountsSection.swift:176-200`):
    /// account -> `toggle` (:153-164, enable/disable only;
    /// one account per platform, no base switching), guest
    /// -> `toggleGuest` (:170-176).
    func toggle(_ source: String, signedIn: Bool, noAuth: Bool = false) {
        if signedIn {
            setEnabled(!isUsing(source, signedIn: true), source: source)
        } else {
            setUsingGuest([source], on: !isUsingGuest(source, noAuth: noAuth))
        }
    }

    /// Toggle several guest sources together (the
    /// 默认音源 使用此音源 switch in 推荐音源， Jack
    /// 2026-12-19; formerly its account group card),
    /// guest semantics as in `toggle` above.
    func setUsingGuest(_ sources: [String], on: Bool) {
        if on {
            guestProviders.formUnion(sources)
            guestOffProviders.subtract(sources)
        } else {
            guestProviders.subtract(sources)
            guestOffProviders.formUnion(sources)
        }
        defaults.set(guestProviders.sorted(), forKey: Self.guestKey)
        defaults.set(guestOffProviders.sorted(), forKey: Self.guestOffKey)
        if on { for source in sources { setEnabled(true, source: source) } }
    }

    /// `AggregateMode.setEnabled` (:178-187).
    func setEnabled(_ enabled: Bool, source: String) {
        guard enabled != isEnabled(source) else { return }
        if enabled { disabledProviders.remove(source) } else { disabledProviders.insert(source) }
        defaults.set(disabledProviders.sorted(), forKey: Self.disabledKey)
    }
}

// MARK: - No-plugin sheet

/// No platform plugin installed: Coda's empty login page
/// (`PlatformLoginPanel` empty state,
/// `MusicAccountsSection.swift:486-490`), with Jack's tweak —
/// aux-nav back button, no bottom 取消. The guidance names
/// Aloha's real path （设置 → 来源与账号 → 插件）.
struct AlohaNoPluginLoginSheet: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 40))
                    .foregroundStyle(.tertiary)
                VStack(spacing: 6) {
                    Text(L.string("accounts.noPlugin.headline"))
                        .font(.headline)
                    Text(L.string("accounts.noPlugin.body"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            // Theme canvas (Jack 2026-12-26), not the
            // system sheet ground.
            .background { ThemeBackdrop(settings: settingsStore.settings) }
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label(L.string("accounts.noPlugin.back"), systemImage: "chevron.left")
                    }
                    .accessibilityIdentifier("accounts.noPlugin.back")
                }
            }
        }
        .tint(settingsStore.settings.themeAccent)
        .alohaResolvedColorScheme(settingsStore: settingsStore)
    }
}

// MARK: - Accounts page

/// The 账号管理 cards (Coda `MusicAccountsSection` cards +
/// actions), embedded in 来源与账号's 账户 section and on the
/// settings account page. One card per enabled platform
/// source; with no plugin, only the 登录账号 action, which
/// opens the 尚未安装平台插件 sheet (Coda
/// `MusicAccountsSection.swift:118-128` +
/// `PlatformLoginPanel` empty state :486-490).
struct AlohaAccountCardsSection: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    /// Search filter from 来源与账号; empty shows every card.
    var query: String = ""
    /// 登录账号/导出/导入三行组 only on the account-card
    /// page; 来源与账号 shows cards only (Jack 2026-12-12).
    var showsActions: Bool = true
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @StateObject private var session = AlohaPlatformLoginSession()
    @State private var loginSource: String?
    @State private var pendingRemoval: String?
    @State private var showNoPlugin = false
    /// Coda `MusicAccountsPresentation.errorMessage`
    /// (MusicAccountsSection.swift:7-9), shown by the
    /// presenter alert (:381-383).
    @State private var errorMessage: String?
    /// Section width for the wide two-column card grid
    /// (Jack 2026-12-18: 横屏宽屏卡片太长, 分两列).
    @State private var sectionWidth: CGFloat = 0

    /// Card entries: one card per platform source. The
    /// 默认音源 plugin (aloha-channels) is parse-only and
    /// gets NO account card (Jack 2026-12-19: 账户卡片不再
    /// 出现它，它只是解析）; its channels live under
    /// 音乐类 推荐音源， where 使用此音源 still toggles it.
    private struct CardEntry: Identifiable {
        let plugin: AlohaInstalledPlugin
        let sources: [AlohaPluginManifest.Source]
        var id: String { sources[0].id }
    }

    private var cardEntries: [CardEntry] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        var entries: [CardEntry] = []
        for entry in manager.cardSources where entry.plugin.id != "aloha-channels" {
            entries.append(CardEntry(plugin: entry.plugin, sources: [entry.source]))
        }
        // User card order first (Coda aggregate.order);
        // entries never moved keep registry order after.
        let ranked = entries.enumerated().sorted { a, b in
            let ia = aggregate.cardOrder.firstIndex(of: a.element.id) ?? Int.max
            let ib = aggregate.cardOrder.firstIndex(of: b.element.id) ?? Int.max
            return ia == ib ? a.offset < b.offset : ia < ib
        }.map(\.element)
        return ranked.filter { entry in
            needle.isEmpty
                || entry.plugin.manifest.name.localized.localizedCaseInsensitiveContains(needle)
                || entry.sources.contains {
                    $0.name.localized.localizedCaseInsensitiveContains(needle)
                }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // One card per platform (Coda cardsSection :60-82,
            // AccountCardEntry.all AccountSwitcherCard.swift:163-172:
            // saved account card, else guest card). Wide
            // windows (>=700pt) lay the cards out in two
            // columns (Jack 2026-12-18); narrow stays one.
            LazyVGrid(columns: sectionWidth >= 700
                        ? [GridItem(.flexible(), spacing: 12, alignment: .top),
                           GridItem(.flexible(), spacing: 12, alignment: .top)]
                        : [GridItem(.flexible(), spacing: 12, alignment: .top)],
                      alignment: .leading, spacing: 12) {
                ForEach(cardEntries) { entry in
                    if let source = entry.sources.first {
                        card(source)
                    }
                }
            }
            // Actions group (Coda actionsSection :104-144):
            // 登录账号 / 导出登录数据到剪贴板 /
            // 从剪贴板导入登录数据 in one grouped block
            // (:49-51), accent instead of Coda red (Jack).
            // Account-card page only, not 来源与账号.
            if showsActions {
            VStack(spacing: 0) {
                actionRow(L.string("accounts.login"), systemImage: "person.badge.plus",
                          identifier: "accounts.login") {
                    // Start on the first platform not signed
                    // in yet (:107-110); no plugin -> the
                    // no-plugin sheet (PlatformLoginPanel
                    // empty state :486-490).
                    if manager.enabledSources.isEmpty {
                        showNoPlugin = true
                    } else {
                        loginSource = manager.enabledSources
                            .first { accounts.accounts[$0.source.id] == nil }?.source.id
                            ?? manager.enabledSources.first?.source.id
                    }
                }
                Divider().padding(.leading, 44)
                actionRow(L.string("accounts.export"), systemImage: "square.and.arrow.up",
                          identifier: "accounts.export") {
                    // Coda :116-124; pasteboard
                    // PlatformCompatibility.swift:110-112.
                    do {
                        UIPasteboard.general.string = try accounts.exportLoginData()
                        AlohaPluginToastCenter.shared.show(L.string("accounts.export.done"))
                    } catch { errorMessage = error.localizedDescription }
                }
                Divider().padding(.leading, 44)
                actionRow(L.string("accounts.import"), systemImage: "square.and.arrow.down",
                          identifier: "accounts.import") {
                    // Coda :126-140; pasteboard
                    // PlatformCompatibility.swift:108.
                    do {
                        let count = try accounts.importLoginData(UIPasteboard.general.string ?? "")
                        AlohaPluginToastCenter.shared.show(
                            count > 0 ? String(format: L.string("accounts.import.done"), count)
                                      : L.string("accounts.import.none"))
                    } catch { errorMessage = error.localizedDescription }
                }
            }
            .background { Color.clear.contentPanel(cornerRadius: 22) }
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { sectionWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { sectionWidth = $0 }
            }
        }
        .sheet(item: Binding(get: { loginSource.map(LoginRequest.init) },
                             set: { if $0 == nil { loginSource = nil } }),
               onDismiss: { session.end() }) { request in
            AlohaLoginSheet(settingsStore: settingsStore, initialSource: request.source,
                            addsAccount: true, session: session)
        }
        .sheet(isPresented: $showNoPlugin) { AlohaNoPluginLoginSheet(settingsStore: settingsStore) }
        // Coda presenter alert (:381-383).
        .alert(L.string("accounts.error.title"),
               isPresented: Binding(get: { errorMessage != nil },
                                    set: { if !$0 { errorMessage = nil } })) {
            Button(L.string("plugin.ok"), role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .onChange(of: session.isFinished) { if $0 { loginSource = nil } }
        // Removal dialog (Coda MusicAccountsPresenter :388-410).
        .confirmationDialog(L.string("accounts.remove.title"),
                            isPresented: Binding(get: { pendingRemoval != nil },
                                                 set: { if !$0 { pendingRemoval = nil } }),
                            titleVisibility: .visible) {
            if let source = pendingRemoval {
                Button(L.string("accounts.remove.button"), role: .destructive) {
                    Task { await accounts.remove(source: source) }
                    pendingRemoval = nil
                }
            }
            Button(L.string("plugin.cancel"), role: .cancel) { pendingRemoval = nil }
        } message: { Text(L.string("accounts.remove.message")) }
        .task {
            accounts.reload()
            for entry in manager.enabledSources {
                await accounts.refreshValidity(source: entry.source.id)
            }
        }
    }

    /// Coda `moveButtons` (MusicAccountsSection.swift:
    /// 227-237): 上移 unless first, 下移 unless last.
    @ViewBuilder
    private func moveButtons(_ entryID: String) -> some View {
        let ids = cardEntries.map(\.id)
        if query.isEmpty, let index = ids.firstIndex(of: entryID) {
            if index > 0 {
                Button(L.string("accounts.moveUp"), menuIcon: "arrow.up") {
                    move(entryID, by: -1)
                }
            }
            if index < ids.count - 1 {
                Button(L.string("accounts.moveDown"), menuIcon: "arrow.down") {
                    move(entryID, by: 1)
                }
            }
        }
    }

    /// Coda `move` (:239-247): swap with the neighbour,
    /// 0.2s easeInOut, persist via setOrder.
    private func move(_ entryID: String, by offset: Int) {
        var ids = cardEntries.map(\.id)
        guard let index = ids.firstIndex(of: entryID) else { return }
        let target = min(max(index + offset, 0), ids.count - 1)
        guard target != index else { return }
        ids.swapAt(index, target)
        withAnimation(.easeInOut(duration: 0.2)) { aggregate.setCardOrder(ids) }
    }

    private struct LoginRequest: Identifiable {
        let source: String
        var id: String { source }
    }

    /// One actions-group row (Coda `actionLabel`
    /// MusicAccountsSection.swift:280-284).
    private func actionRow(_ title: String, systemImage: String, identifier: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(settingsStore.settings.themeAccent)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func card(_ source: AlohaPluginManifest.Source) -> some View {
        let record = accounts.accounts[source.id]
        let noAuth = !source.requires.contains("auth@1")
        let isOn = aggregate.isUsing(source.id, signedIn: record != nil, noAuth: noAuth)
        Button {
            // Tap toggles use/don't-use, never login
            // (MusicAccountsSection.swift:176-200).
            aggregate.toggle(source.id, signedIn: record != nil, noAuth: noAuth)
        } label: {
            AlohaAccountSwitcherCard(source: source, record: record, isOn: isOn,
                                     validity: accounts.validity[source.id] ?? .unknown,
                                     accent: settingsStore.settings.themeAccent,
                                     amber: settingsStore.settings.themeAmber)
        }
        .buttonStyle(AlohaAccountCardButtonStyle())
        .contextMenu {
            // Coda context menus (:175-179 account, :189-193
            // guest): toggle, 登录 (guest) / moveButtons,
            // 移除账号 (account, destructive, last).
            if record == nil {
                Button(isOn ? L.string("accounts.disablePlatform") : L.string("accounts.enablePlatform"),
                       menuIcon: isOn ? "minus" : "checkmark") {
                    aggregate.toggle(source.id, signedIn: false, noAuth: noAuth)
                }
                Button(String(format: L.string("accounts.loginPlatform"), source.name.localized),
                       menuIcon: "person.badge.plus") { loginSource = source.id }
                moveButtons(source.id)
            } else {
                Button(isOn ? L.string("accounts.disableAccount") : L.string("accounts.enableAccount"),
                       menuIcon: isOn ? "minus" : "checkmark") {
                    aggregate.toggle(source.id, signedIn: true)
                }
                moveButtons(source.id)
                Button(L.string("accounts.remove.button"), menuIcon: "minus.circle",
                       role: .destructive) { pendingRemoval = source.id }
            }
        }
        .accessibilityIdentifier("accounts." + source.id)
        .accessibilityLabel(source.name.localized)
        .accessibilityValue(isOn ? L.string("accounts.enabled") : L.string("accounts.disabled"))
        .accessibilityHint(isOn ? L.string("accounts.hint.disable") : L.string("accounts.hint.enable"))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction(named: L.string("accounts.moveUp")) { move(source.id, by: -1) }
        .accessibilityAction(named: L.string("accounts.moveDown")) { move(source.id, by: 1) }
        .accessibilityAction(named: record == nil
            ? String(format: L.string("accounts.loginPlatform"), source.name.localized)
            : L.string("accounts.remove.button")) {
            if record == nil { loginSource = source.id } else { pendingRemoval = source.id }
        }
    }
}

/// Coda `SwitcherCard` (AccountSwitcherCard.swift:42-137):
/// avatar 40, platform mark 16 + title 14 bold, subtitle 12,
/// switch mark 22, radius 16, minHeight 60, white text;
/// background flowing when used, muted when not
/// (AccountSwitcherCard.swift:50-52).
struct AlohaAccountSwitcherCard: View {
    let source: AlohaPluginManifest.Source
    let record: AlohaPluginAccountRecord?
    /// Aggregate use state (AccountSwitcherCard.swift:45,50-52).
    let isOn: Bool
    let validity: AlohaAccountValidity
    let accent: Color
    let amber: Color

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    /// Palette tones; fallback grays are Coda's descriptor
    /// default (ScriptPlatform.swift:191).
    private var palette: [Color] {
        let values = (source.mark?.palette ?? [])
            .compactMap { UInt32($0.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) }
        let raw = values.count >= 4 ? Array(values.prefix(4))
                                    : [0x8E8E93, 0xAEAEB2, 0x636366, 0xC7C7CC]
        return raw.map {
            Color(red: Double($0 >> 16 & 0xFF) / 255,
                  green: Double($0 >> 8 & 0xFF) / 255,
                  blue: Double($0 & 0xFF) / 255)
        }
    }

    /// isOn: flowing artwork, animated clouds
    /// (MusicAccountCard.swift:23-27 variant 0,
    /// FlowingMixArtwork.swift:31-58); off: muted
    /// palette[1] -> palette[2], saturation 0.22, black
    /// 0.18 (MusicAccountCard.swift:31-34). Sized by
    /// GeometryReader as SwitcherCard does (:80-82).
    @ViewBuilder
    private var cardBackground: some View {
        if isOn {
            GeometryReader { geo in
                AlohaFlowingMixArtwork(palette: palette, sourceID: source.id, size: geo.size)
            }
        } else {
            LinearGradient(colors: [palette[1], palette[2]],
                           startPoint: .top, endPoint: .bottom)
                .saturation(0.22)
                .overlay(Color.black.opacity(0.18))
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            avatar
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    AlohaPlatformMark(provider: source.id, glyph: source.mark?.glyph,
                                      shortName: (source.shortName ?? source.name).localized,
                                      name: source.name.localized, size: 16)
                    Text(source.name.localized)
                        .font(.system(size: 14, weight: .bold)).lineLimit(1)
                }
                HStack(spacing: 5) {
                    if record != nil {
                        // White rim keeps the dot readable
                        // (AccountSwitcherCard.swift:74-78).
                        AlohaAccountValidityBadge(status: validity, accent: accent, amber: amber)
                            .padding(2)
                            .background(.white, in: Circle())
                    }
                    Text(subtitle).font(.system(size: 12)).opacity(0.95).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            // Switch mark (MusicAccountCard.swift:4-15):
            // check while used, minus while not.
            Image(systemName: isOn ? "checkmark" : "minus")
                .font(.system(size: 22 * 0.46, weight: .bold))
                .foregroundStyle(isOn ? accent : .white)
                .frame(width: 22, height: 22)
                .background(isOn ? Color.white : .black.opacity(0.2), in: Circle())
                .accessibilityHidden(true)
        }
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 60)
        .foregroundStyle(.white)
        .background { cardBackground }
        .clipShape(shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
        .contentShape(shape)
    }

    private var subtitle: String {
        guard let record else { return L.string("accounts.notLoggedIn") }
        return record.nickname.isEmpty ? L.string("accounts.loggedIn") : record.nickname
    }

    @ViewBuilder
    private var avatar: some View {
        if let record {
            CachedCoverImage(url: record.avatarURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }) {
                $0.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    Circle().fill(.white.opacity(0.25))
                    Text(String(record.nickname.prefix(1)))
                        .font(.system(size: 16, weight: .semibold))
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
        } else {
            // Guest dashed avatar (AccountSwitcherCard.swift:107-115).
            ZStack {
                Circle().fill(.white.opacity(0.15))
                Circle().strokeBorder(.white.opacity(0.6),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                Image(systemName: "person.fill").font(.system(size: 17)).opacity(0.85)
            }
            .frame(width: 40, height: 40)
        }
    }
}

/// Coda `SwitcherCardButtonStyle`
/// (AccountSwitcherCard.swift:120-137), minus hover (iOS).
struct AlohaAccountCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.8),
                       value: configuration.isPressed)
    }
}

/// Settings account-card destination: the same 账号管理
/// cards as 来源与账号's 账户 section.
struct AlohaAccountsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                AlohaAccountCardsSection(settingsStore: settingsStore)
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .background {
            ThemeCanvas(palette: settingsStore.settings.themePalette,
                        dark: colorScheme == .dark, festival: settingsStore.settings.theme.festival).ignoresSafeArea()
            SettingsGlowView(settings: settingsStore.settings)
        }
        .tint(settingsStore.settings.themeAccent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    @Environment(\.colorScheme) private var colorScheme
}

/// Whether the saved login still works: green valid, red
/// expired, gray while checking or unknown. (Coda
/// `AccountValidityBadge` + `StatusDot`,
/// `MusicAccountsSection.swift:289-342`.)
struct AlohaAccountValidityBadge: View {
    let status: AlohaAccountValidity
    /// Theme accent = valid, theme amber = expired (no fixed
    /// green/red; Jack 2026-12-13).
    let accent: Color
    let amber: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !isPulsing)) { context in
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .opacity(opacity(at: context.date))
        }
        .frame(width: 8, height: 8)
        .animation(.easeInOut(duration: 0.25), value: color)
        .animation(.easeInOut(duration: 0.25), value: status == .checking)
        .accessibilityElement()
        .accessibilityLabel(String(format: L.string("accounts.validity"), statusText))
    }

    private var color: Color {
        switch status {
        case .valid: return accent
        case .invalid: return amber
        case .checking, .unknown: return .secondary
        }
    }

    private var statusText: String {
        switch status {
        case .valid: return L.string("accounts.validity.valid")
        case .invalid: return L.string("accounts.validity.invalid")
        case .checking: return L.string("accounts.validity.checking")
        case .unknown: return L.string("accounts.validity.unknown")
        }
    }

    private var isPulsing: Bool { status == .checking && !reduceMotion }

    private func opacity(at date: Date) -> Double {
        guard status == .checking else { return 1 }
        guard isPulsing else { return 0.5 }
        let phase = (sin(date.timeIntervalSinceReferenceDate * .pi / 0.75) + 1) / 2
        return 0.25 + 0.55 * phase
    }
}

// MARK: - Login session (Coda PlatformLoginSession.swift:1-134)

/// The QR sign-in in progress, held by the presenting view —
/// never inside the sheet, which iOS rebuilds on app switch.
@MainActor
final class AlohaPlatformLoginSession: ObservableObject {
    private struct Attempt {
        let source: String
        weak var platform: AlohaScriptPlatform?
        let login: AlohaPlatformQRLogin
        var hasStarted = false
    }

    @Published private(set) var selection: String?
    enum Activity { case sendingCode, signingIn }
    @Published private(set) var activity: Activity?
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false

    private var attempt: Attempt?
    private var runner: (id: UUID, task: Task<Void, Never>)?

    deinit {
        runner?.task.cancel()
        if let login = attempt?.login { Task { @MainActor in login.cancel() } }
    }

    func select(_ source: String) {
        guard !isSaving else { return }
        endAttempt()
        selection = source
    }

    func login(for source: String) -> AlohaPlatformQRLogin {
        let platform = AlohaPluginManager.shared.platform(forSource: source)
        if let attempt, isSaving || (attempt.source == source && attempt.platform === platform) {
            return attempt.login
        }
        endAttempt()
        let login = platform?.makeQRLogin() ?? AlohaPlatformQRLogin()
        attempt = Attempt(source: source, platform: platform, login: login)
        return login
    }

    func end() {
        endAttempt()
        selection = nil
        isFinished = false
    }

    func platformsChanged() { objectWillChange.send() }

    func start(addsAccount: Bool) {
        // Coda `PlatformLoginSession.swift:84-88`: only QR auto-starts;
        // sms/web wait for the user (web opens its page on tap).
        guard let attempt, attempt.login.method == .qr, runner == nil, !isFinished,
              !attempt.hasStarted || attempt.login.canResume else { return }
        run(addsAccount: addsAccount)
    }

    /// Coda `PlatformLoginSession.swift:98-107`.
    func select(_ method: AlohaPlatformQRLogin.Method, addsAccount: Bool) {
        guard let login = attempt?.login, !isSaving, login.method != method else { return }
        stopRunner()
        login.cancelForm()
        login.message = nil
        login.method = method
        if method == .qr { run(addsAccount: addsAccount) }
    }

    func sendSmsCode() {
        guard let login = attempt?.login, activity == nil, !isSaving else { return }
        guard let phone = AlohaPlatformQRLogin.mainlandPhone(login.phone) else {
            login.message = L.string("accounts.login.phoneInvalid")
            return
        }
        login.phone = phone
        login.codeSent = false
        perform(.sendingCode) { login in
            let seconds = try await login.sendSmsCode(phone: phone)
            login.resendDate = Date().addingTimeInterval(TimeInterval(min(max(seconds, 1), 600)))
            login.codeSent = true
            return nil
        }
    }

    func signInWithSms(addsAccount: Bool) {
        guard let login = attempt?.login, activity == nil, !isSaving else { return }
        guard let phone = AlohaPlatformQRLogin.mainlandPhone(login.phone),
              let code = AlohaPlatformQRLogin.smsCode(login.smsCode) else {
            login.message = L.string("accounts.login.phoneCodeMissing")
            return
        }
        perform(.signingIn, addsAccount: addsAccount) { try await $0.signIn(phone: phone, smsCode: code) }
    }

    func signInOnWeb(addsAccount: Bool) {
        guard activity == nil, !isSaving else { return }
        perform(.signingIn, addsAccount: addsAccount) { try await $0.signInOnWeb() }
    }

    private func perform(_ activity: Activity, addsAccount: Bool = false,
                         _ step: @escaping @MainActor (AlohaPlatformQRLogin) async throws -> AlohaPlatformQRLogin.Confirmed?) {
        attempt?.login.message = nil
        self.activity = activity
        launch(addsAccount: addsAccount, step)
    }

    func requestNewCode(addsAccount: Bool) {
        guard attempt != nil, !isSaving else { return }
        attempt?.login.discardPendingCode()
        run(addsAccount: addsAccount)
    }

    private func run(addsAccount: Bool) {
        attempt?.hasStarted = true
        launch(addsAccount: addsAccount) { try await $0.run() }
    }

    /// Coda `PlatformLoginSession.swift:138-160`.
    private func launch(addsAccount: Bool,
                        _ step: @escaping @MainActor (AlohaPlatformQRLogin) async throws -> AlohaPlatformQRLogin.Confirmed?) {
        guard let current = attempt else { return }
        runner?.task.cancel()
        let id = UUID()
        let (source, login) = (current.source, current.login)
        runner = (id, Task { [weak self] in
            do {
                if let confirmed = try await step(login) {
                    await self?.save(confirmed, source: source, login: login)
                }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled {
                    AlohaDiagnostics.shared.record("\(source) 登录失败（\(login.method.rawValue)）：\(error.localizedDescription)",
                                                   level: "error", tag: "account")
                    Self.report(error.localizedDescription, on: login)
                }
            }
            if let self, self.runner?.id == id { self.runner = nil; self.activity = nil }
        })
    }

    private static func report(_ text: String, on login: AlohaPlatformQRLogin) {
        if login.method == .qr { login.status = text } else { login.message = text }
    }

    private func stopRunner() {
        runner?.task.cancel()
        runner = nil
        activity = nil
    }

    private func endAttempt() {
        stopRunner()
        attempt?.login.cancel()
        attempt = nil
    }

    private func save(_ confirmed: AlohaPlatformQRLogin.Confirmed, source: String,
                      login: AlohaPlatformQRLogin) async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await AlohaAccountStore.shared.save(source: source, confirmed: confirmed)
            isFinished = true
        } catch is CancellationError {
        } catch {
            AlohaDiagnostics.shared.record("\(source) 登录凭证保存失败：\(error.localizedDescription)",
                                           level: "error", tag: "account")
            login.status = error.localizedDescription
            login.message = error.localizedDescription
        }
    }
}

// MARK: - Login sheet (Coda LoginSheet + PlatformLoginPanel)

/// One QR login for every installed platform: switcher on
/// top, selected platform's code below. Jack's tweak: aux-nav
/// back button, no bottom 取消.
struct AlohaLoginSheet: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let initialSource: String
    var addsAccount: Bool
    @ObservedObject var session: AlohaPlatformLoginSession
    @ObservedObject private var manager = AlohaPluginManager.shared
    @Environment(\.dismiss) private var dismiss

    private var source: String { session.selection ?? initialSource }
    private var sources: [(plugin: AlohaInstalledPlugin, source: AlohaPluginManifest.Source)] {
        manager.enabledSources
    }

    var body: some View {
        NavigationStack {
            Group {
                if sources.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "puzzlepiece.extension")
                            .font(.system(size: 40))
                            .foregroundStyle(.tertiary)
                        VStack(spacing: 6) {
                            Text(L.string("accounts.noPlugin.headline")).font(.headline)
                            Text(L.string("accounts.noPlugin.body"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    VStack(spacing: 20) {
                        switcher
                        let login = session.login(for: source)
                        AlohaPlatformLoginPage(settingsStore: settingsStore, addsAccount: addsAccount,
                                               session: session, login: login)
                            .id(ObjectIdentifier(login))
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 16)
                }
            }
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label(L.string("accounts.noPlugin.back"), systemImage: "chevron.left")
                    }
                    .disabled(session.isSaving)
                    .accessibilityIdentifier("accounts.login.back")
                }
            }
            .interactiveDismissDisabled(session.isSaving)
            .background { ThemeBackdrop(settings: settingsStore.settings) }
        }
        .tint(settingsStore.settings.themeAccent)
        .alohaResolvedColorScheme(settingsStore: settingsStore)
    }

    private var switcher: some View {
        HStack(spacing: 4) {
            ForEach(sources, id: \.source.id) { entry in
                let item = entry.source
                let selected = item.id == source
                Button {
                    guard item.id != source else { return }
                    session.select(item.id)
                } label: {
                    VStack(spacing: 4) {
                        AlohaPlatformMark(provider: item.id, glyph: item.mark?.glyph,
                                          shortName: (item.shortName ?? item.name).localized,
                                          name: item.name.localized, size: 22)
                        Text((item.shortName ?? item.name).localized)
                            .font(.caption2.weight(selected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? settingsStore.settings.themeAccent : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? settingsStore.settings.themeAccent.opacity(0.12) : .clear))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name.localized)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal)
        .disabled(session.isSaving)
    }
}

/// The selected platform's sign-in page, dispatched by the methods the
/// plugin offers. (Coda `PlatformLoginSheet.swift:8-203`, Wow-CaiCai/Coda
/// 0.1.7; Theme values: section 20 / component 16 / small 8,
/// caption footnote, contentInset phone 20, controlHeight 44 —
/// `DesignSystem/Theme.swift:58-65,78-81,97-106`. Accent is Aloha's
/// color theme instead of Coda red, per Jack's theme rule. The web
/// session itself is presented by `AlohaPluginInterfaceHost` when the
/// plugin calls `coda.ui.openWebSession` inside `webLogin`.)
struct AlohaPlatformLoginPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let addsAccount: Bool
    @ObservedObject var session: AlohaPlatformLoginSession
    @ObservedObject var login: AlohaPlatformQRLogin

    var body: some View {
        VStack(spacing: 20) {
            if login.methods.count > 1 {
                Picker(L.string("accounts.login.method"), selection: Binding(
                    get: { login.method },
                    set: { session.select($0, addsAccount: addsAccount) })) {
                    ForEach(login.methods) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal)
                .disabled(session.isSaving)
            }
            switch login.method {
            case .qr: code
            case .sms:
                AlohaPhoneLoginForm(settingsStore: settingsStore, addsAccount: addsAccount,
                                    session: session, login: login)
            case .web: web
            }
        }
        .onAppear { session.start(addsAccount: addsAccount) }
        .sheet(isPresented: Binding(get: { login.verification != nil }, set: { if !$0 { login.cancelVerification() } })) {
            login.verification
        }
        .alohaQRLoginLifecycle(isPending: login.method == .qr && login.watchesForeground) {
            session.start(addsAccount: addsAccount)
        }
    }

    @ViewBuilder
    private var code: some View {
        if !login.channels.isEmpty {
            Picker(L.string("accounts.qr.channel"), selection: $login.channel) {
                ForEach(login.channels) { Text($0.name).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal)
            .disabled(session.isSaving)
            .onChange(of: login.channel) { _ in session.requestNewCode(addsAccount: addsAccount) }
        }
        Text(login.prompt)
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        AlohaLoginQRCodeFrame(image: login.image)
        Text(login.status)
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        if let hint = login.singleDeviceHint {
            Text(hint)
                .font(.footnote).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        Button(L.string("accounts.qr.refreshCode")) {
            session.requestNewCode(addsAccount: addsAccount)
        }
        .buttonStyle(.plain).font(.footnote)
        .foregroundStyle(settingsStore.settings.themeAccent)
        .disabled(session.isSaving)
    }

    private var web: some View {
        VStack(spacing: 16) {
            Image(systemName: "globe")
                .font(.system(size: 34)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L.string("accounts.login.webHint"))
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            AlohaLoginMessage(text: login.message, accent: settingsStore.settings.themeAccent)
            AlohaLoginSubmitButton(title: L.string("accounts.login.openWeb"),
                                   accent: settingsStore.settings.themeAccent,
                                   onAccent: settingsStore.settings.themePalette.onAccent,
                                   isBusy: session.activity != nil || session.isSaving,
                                   isEnabled: true) {
                session.signInOnWeb(addsAccount: addsAccount)
            }
        }
        .padding(.horizontal, 20)
    }
}

private struct AlohaPhoneLoginForm: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let addsAccount: Bool
    @ObservedObject var session: AlohaPlatformLoginSession
    @ObservedObject var login: AlohaPlatformQRLogin
    @FocusState private var focus: Field?

    private enum Field { case phone, code }

    private var isBusy: Bool { session.activity != nil || session.isSaving }
    private var hasPhone: Bool { AlohaPlatformQRLogin.mainlandPhone(login.phone) != nil }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Text(verbatim: "+86").font(.body.weight(.medium)).foregroundStyle(.secondary)
                TextField(L.string("accounts.login.phone"), text: $login.phone)
                    .textFieldStyle(.plain).font(.body)
                    .focused($focus, equals: .phone)
                    .keyboardType(.phonePad).textContentType(.telephoneNumber)
            }
            .alohaLoginFieldChrome(panel: settingsStore.settings.themePanel)
            HStack(spacing: 8) {
                TextField(L.string("accounts.login.smsCode"), text: $login.smsCode)
                    .textFieldStyle(.plain).font(.body)
                    .focused($focus, equals: .code)
                    .onSubmit { submit() }
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                // The countdown only ticks while a resend
                // wait is actually running; idle on this
                // page it re-rendered every second for
                // nothing (heat, Jack 2026-12-27).
                if let resendDate = login.resendDate, resendDate > Date() {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        sendButton(wait: login.resendDate.map { Int($0.timeIntervalSince(context.date).rounded(.up)) } ?? 0)
                    }
                } else {
                    sendButton(wait: 0)
                }
            }
            .alohaLoginFieldChrome(panel: settingsStore.settings.themePanel)
            if login.codeSent, login.message == nil {
                Text(L.string("accounts.login.codeSent"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            AlohaLoginMessage(text: login.message, accent: settingsStore.settings.themeAccent)
            AlohaLoginSubmitButton(title: L.string("accounts.login.signIn"),
                                   accent: settingsStore.settings.themeAccent,
                                   onAccent: settingsStore.settings.themePalette.onAccent,
                                   isBusy: session.activity == .signingIn || session.isSaving,
                                   isEnabled: !isBusy && hasPhone
                                       && AlohaPlatformQRLogin.smsCode(login.smsCode) != nil,
                                   action: submit)
            Text(L.string("accounts.login.smsHint"))
                .font(.footnote).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
    }

    private func submit() {
        focus = nil
        session.signInWithSms(addsAccount: addsAccount)
    }

    private func sendButton(wait: Int) -> some View {
        let enabled = !isBusy && hasPhone && wait <= 0
        return Button {
            focus = .code
            session.sendSmsCode()
        } label: {
            Group {
                if session.activity == .sendingCode {
                    AlohaLoadingMark(size: 18)
                } else if wait > 0 {
                    Text(String(format: L.string("accounts.login.resendIn"), wait)).monospacedDigit()
                } else {
                    Text(L.string("accounts.login.getCode"))
                }
            }
            .font(.body.weight(.medium))
            .foregroundStyle(enabled ? AnyShapeStyle(settingsStore.settings.themeAccent)
                                     : AnyShapeStyle(.secondary))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

private struct AlohaLoginMessage: View {
    let text: String?
    let accent: Color
    var body: some View {
        if let text {
            Text(text)
                .font(.footnote).foregroundStyle(accent).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AlohaLoginSubmitButton: View {
    let title: String
    let accent: Color
    /// Label colour on the accent (theme palette);
    /// white on a pale dark-mode accent was unreadable.
    var onAccent: Color = .white
    let isBusy: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isBusy { AlohaLoadingMark(size: 18) } else { Text(title) }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(onAccent)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Capsule().fill(isEnabled && !isBusy
                ? AnyShapeStyle(accent) : AnyShapeStyle(Color.secondary.opacity(0.25))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isBusy)
    }
}

private extension View {
    func alohaLoginFieldChrome(panel: Color) -> some View {
        frame(minHeight: 44)
            .padding(.horizontal, 16)
            // Theme panel, not system quaternary fill
            // (Jack 2026-12-26).
            .background(panel.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1))
    }
}

/// The login QR frame, shared by every platform. (Coda
/// `LoginQRCodeFrame.swift:1-27`.)
struct AlohaLoginQRCodeFrame: View {
    let image: UIImage?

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
            } else {
                AlohaLoadingMark(size: 28)
            }
        }
    }
}

/// Coda `FlowingMixArtwork` (Features/Home/
/// FlowingMixArtwork.swift:31-58) + `MixClouds`/
/// `MixCloudsView` (:60-518), iOS branch only: blurred
/// color clouds pre-rendered once per palette into tiny
/// bitmaps (scale 0.25, :135-150), Core Animation drifts
/// them additive/autoreversing at 15-30fps (:503-518) —
/// no timer, no per-frame blur. Pauses: reduce motion
/// (:42, :57), qishui rests (:44-45), low power
/// (:427), app backgrounded (MainWindowVisibility iOS
/// clause, Core/MainWindowVisibility.swift:43-64),
/// scrolling ancestors hold + rasterize (:336-398,
/// :470-487), off-window stops (:268-273). Held clouds
/// resume where they stopped (:431-468). Adaptations:
/// palette/source-id instead of MusicProvider; no
/// TabVisibility/RenderActivity/showNowPlaying in Aloha
/// (stated gaps); design size 250x334 is FeaturedCard's
/// (FeaturedCard.swift:5-6), canvas scales to the card.
struct AlohaFlowingMixArtwork: View {
    let palette: [Color]
    let sourceID: String
    var size: CGSize
    var cornerRadius: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var flows: Bool { sourceID != "qishui" }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            LinearGradient(colors: [palette[1], palette[3]], startPoint: .top, endPoint: .bottom)
                .clipShape(shape)
            AlohaMixClouds(palette: palette, sourceID: sourceID, variant: 0,
                           reduceMotion: reduceMotion || !flows, cornerRadius: cornerRadius)
            LinearGradient(stops: [.init(color: palette[0].opacity(0), location: 0.5),
                                   .init(color: palette[2].opacity(0.55), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

private struct AlohaMixClouds: UIViewRepresentable {
    let palette: [Color]
    let sourceID: String
    let variant: Int
    let reduceMotion: Bool
    let cornerRadius: CGFloat

    func makeUIView(context: Context) -> AlohaMixCloudsView { AlohaMixCloudsView() }
    func updateUIView(_ view: AlohaMixCloudsView, context: Context) {
        view.update(palette: palette, sourceID: sourceID, variant: variant,
                    reduceMotion: reduceMotion, cornerRadius: cornerRadius)
    }
}

/// One blurred ellipse and its drift (FlowingMixArtwork
/// .swift:89-150, values verbatim).
private struct AlohaMixCloud {
    let color: Int
    let opacity: Double
    let size: CGSize
    let blur: CGFloat
    let offset: CGPoint
    let degrees: CGFloat
    let drift: CGSize
    let swing: CGFloat
    let seconds: (x: Double, y: Double, swing: Double)

    static let design = CGSize(width: 250, height: 334)

    static let all: [AlohaMixCloud] = {
        let width = design.width, height = design.height
        return [
            AlohaMixCloud(color: 0, opacity: 1, size: CGSize(width: width * 1.1, height: height * 0.26), blur: 26,
                          offset: CGPoint(x: -width * 0.22, y: -height * 0.24), degrees: 28,
                          drift: CGSize(width: 52, height: 34), swing: 16, seconds: (7.5, 6.1, 9.7)),
            AlohaMixCloud(color: 3, opacity: 0.9, size: CGSize(width: width * 0.8, height: height * 0.3), blur: 24,
                          offset: CGPoint(x: -width * 0.25, y: -height * 0.02), degrees: -18,
                          drift: CGSize(width: 64, height: 40), swing: 20, seconds: (8.3, 6.7, 10.9)),
            AlohaMixCloud(color: 2, opacity: 1, size: CGSize(width: width * 0.5, height: height * 0.11), blur: 16,
                          offset: CGPoint(x: width * 0.16, y: -height * 0.06), degrees: -14,
                          drift: CGSize(width: 58, height: 46), swing: 28, seconds: (6.7, 7.9, 8.9)),
            AlohaMixCloud(color: 0, opacity: 0.85, size: CGSize(width: width * 0.95, height: height * 0.12), blur: 24,
                          offset: CGPoint(x: width * 0.02, y: height * 0.17), degrees: -24,
                          drift: CGSize(width: 60, height: 38), swing: 18, seconds: (9.1, 7.1, 10.1)),
        ]
    }()

    var bounds: CGRect {
        CGRect(x: 0, y: 0, width: size.width + blur * 6, height: size.height + blur * 6)
    }

    @MainActor private static var images: [String: [CGImage?]] = [:]

    @MainActor
    static func images(key: String, palette: [Color]) -> [CGImage?] {
        if let images = images[key] { return images }
        let rendered = all.map { cloud in
            let renderer = ImageRenderer(
                content: Ellipse().fill(palette[cloud.color].opacity(cloud.opacity))
                    .frame(width: cloud.size.width, height: cloud.size.height)
                    .blur(radius: cloud.blur)
                    .frame(width: cloud.bounds.width, height: cloud.bounds.height))
            renderer.scale = 0.25
            return renderer.cgImage
        }
        images[key] = rendered
        return rendered
    }
}

private final class AlohaMixCloudsView: UIView {
    private let canvas = CALayer()
    private var clouds: [CALayer] = []
    private var sourceID: String?
    private var variant = 0
    private var reduceMotion = false
    private var cornerRadius: CGFloat = 0
    private var flowing = false
    private var flowCommitted = false
    private var held = false
    private var heldSince: CFTimeInterval = 0
    private var heldTotal: CFTimeInterval = 0
    private var scrolling = false
    private var appVisible = true
    private var scrollObservations: [NSKeyValueObservation] = []
    private var scrollSettle: DispatchWorkItem?
    private var observers: Set<AnyCancellable> = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        canvas.masksToBounds = true
        for cloud in AlohaMixCloud.all {
            let layer = CALayer()
            layer.bounds = cloud.bounds
            layer.contentsGravity = .resize
            layer.magnificationFilter = .linear
            canvas.addSublayer(layer)
            clouds.append(layer)
        }
        layer.addSublayer(canvas)
        // Nothing moves while the card cannot be seen
        // (FlowingMixArtwork.swift:191-199, iOS visibility
        // per MainWindowVisibility.swift:43-64).
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .map { _ in false }
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification).map { _ in true },
                   NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).map { [weak self] _ in self?.appVisible ?? true },
                   NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).map { [weak self] _ in self?.appVisible ?? true })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                MainActor.assumeIsolated {
                    self?.appVisible = visible
                    self?.updateFlow()
                }
            }
            .store(in: &observers)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(palette: [Color], sourceID: String, variant: Int, reduceMotion: Bool, cornerRadius: CGFloat) {
        if cornerRadius != self.cornerRadius {
            self.cornerRadius = cornerRadius
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            layer.masksToBounds = cornerRadius > 0
            updateRasterization()
        }
        let artworkChanged = sourceID != self.sourceID || variant != self.variant
        guard artworkChanged || reduceMotion != self.reduceMotion else { return }
        self.reduceMotion = reduceMotion
        if artworkChanged {
            self.sourceID = sourceID
            self.variant = variant
            let images = AlohaMixCloud.images(key: sourceID, palette: palette)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (layer, image) in zip(clouds, images) { layer.contents = image }
            CATransaction.commit()
            stopFlow()
            placeClouds()
        }
        updateFlow()
    }

    override func layoutSubviews() { super.layoutSubviews(); placeClouds() }
    override func didMoveToWindow() { super.didMoveToWindow(); windowChanged() }

    private func windowChanged() {
        observeScrolling()
        stopFlow()
        updateFlow()
    }

    private func placeClouds() {
        let flip: CGFloat = variant == 0 ? 1 : -1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let design = CGRect(origin: .zero, size: AlohaMixCloud.design)
        let scale = max(bounds.width / design.width, bounds.height / design.height)
        canvas.bounds = design
        canvas.position = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CATransform3DMakeScale(scale, scale, 1)
        if !held {
            for (cloud, layer) in zip(AlohaMixCloud.all, clouds) {
                layer.position = CGPoint(x: design.midX + cloud.offset.x * flip,
                                         y: design.midY + cloud.offset.y)
                layer.transform = CATransform3DMakeRotation(cloud.degrees * flip * .pi / 180, 0, 0, 1)
            }
        }
        CATransaction.commit()
    }

    // Scrolling ancestors hold the clouds still
    // (FlowingMixArtwork.swift:336-398 iOS branch).
    private func observeScrolling() {
        scrollObservations = []
        scrollSettle?.cancel()
        scrolling = false
        guard window != nil else { return }
        var ancestor = superview
        while let view = ancestor {
            if let scroll = view as? UIScrollView {
                scrollObservations.append(scroll.observe(\.contentOffset) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.scrollMoved() }
                })
            }
            ancestor = view.superview
        }
    }

    private func scrollMoved() {
        scrollSettle?.cancel()
        let settle = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scrolling = false
            self.updateFlow()
        }
        scrollSettle = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: settle)
        guard !scrolling else { return }
        scrolling = true
        updateFlow()
    }

    // Flow (FlowingMixArtwork.swift:402-518).
    private func updateFlow() {
        guard sourceID != nil, window != nil, !reduceMotion,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              ProcessInfo.processInfo.thermalState != .serious,
              ProcessInfo.processInfo.thermalState != .critical else {
            stopFlow()
            return
        }
        let still = scrolling || !appVisible
        if !flowing && (!held || !still) { startFlow() }
        if still { hold() }
        updateRasterization()
    }

    private func stopFlow() {
        guard flowing || held else { return }
        for layer in clouds { layer.removeAllAnimations() }
        flowing = false
        held = false
        placeClouds()
        updateRasterization()
    }

    private func startFlow() {
        if held {
            heldTotal += CACurrentMediaTime() - heldSince
            held = false
            placeClouds()
        }
        flowing = true
        flowCommitted = false
        // Phases follow the clock; each platform its own
        // (seed per source id, cf. :444-446).
        let seed = Double(abs(sourceID?.hashValue ?? 0) % 97) * 3.7
        let now = CACurrentMediaTime() - heldTotal + seed
        for (index, (cloud, layer)) in zip(AlohaMixCloud.all, clouds).enumerated() {
            let shift = Double(index) * 2.3
            add("position.x", amount: cloud.drift.width, seconds: cloud.seconds.x, phase: now + shift, to: layer)
            add("position.y", amount: cloud.drift.height, seconds: cloud.seconds.y, phase: now + shift * 1.7, to: layer)
            add("transform.rotation.z", amount: cloud.swing * .pi / 180, seconds: cloud.seconds.swing,
                phase: now + shift * 0.6, to: layer)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.flowing, !self.flowCommitted else { return }
            self.flowCommitted = true
            self.updateFlow()
        }
    }

    private func hold() {
        guard flowing, flowCommitted else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in clouds {
            if let shown = layer.presentation() {
                layer.position = shown.position
                layer.transform = shown.transform
            }
            layer.removeAllAnimations()
        }
        CATransaction.commit()
        flowing = false
        held = true
        heldSince = CACurrentMediaTime()
    }

    private func updateRasterization() {
        let rasterize = cornerRadius > 0 && !flowing
        let scale = max(1, traitCollection.displayScale)
        if layer.shouldRasterize != rasterize {
            layer.rasterizationScale = scale
            layer.shouldRasterize = rasterize
        }
    }

    private func add(_ keyPath: String, amount: CGFloat, seconds: Double, phase: Double, to layer: CALayer) {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.isAdditive = true
        animation.fromValue = -amount
        animation.toValue = amount
        animation.duration = seconds
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.timeOffset = phase.truncatingRemainder(dividingBy: seconds * 2)
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
        layer.add(animation, forKey: keyPath)
    }
}
