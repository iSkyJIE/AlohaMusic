import Combine
import Foundation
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
// - Account list/actions/validity badge/removal dialog:
//   `MusicAccountsSection.swift:25-160, 289-342, 388-410`,
//   rendered in Aloha's glass settings form with the color
//   theme accent instead of Coda's flowing artwork cards.
// - Platforms exist only while a plugin provides them
//   (enabled sources); with none, the account card opens the
//   尚未安装平台插件 sheet. Login is the plugin's own
//   `auth@1` QR flow; there is no built-in platform login.
//
// Deviations (stated, never faked): one account per source —
// Coda's multi-account manager, aggregate enable/disable,
// reorder, and export/import of login data are not ported.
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

    /// Settings account-card subtitle: first signed-in enabled
    /// platform + nickname, or 未登录 / 未安装插件.
    var accountCardSubtitle: String {
        let sources = AlohaPluginManager.shared.enabledSources
        guard !sources.isEmpty else { return L.string("accounts.noPlugin") }
        for entry in sources {
            if let record = accounts[entry.source.id] {
                let name = entry.source.name.localized
                return record.nickname.isEmpty ? name : "\(name) · \(record.nickname)"
            }
        }
        return L.string("accounts.notLoggedIn")
    }

    /// A plugin platform arrived (installed/enabled/restarted):
    /// hand it the saved session, if any, and check validity.
    func restoreSession(onArrivalOf platform: AlohaScriptPlatform) {
        reload()
        guard let record = accounts[platform.provider] else { return }
        platform.restoreSession(credentials: record.credentials, userID: record.userID,
                                nickname: record.nickname, avatarURL: record.avatarURL)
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
            userID: profile.userID, avatarURL: profile.avatarURL)
        persist(source, record)
        accounts[source] = record
        UserDefaults.standard.set(Array(accounts.keys).sorted(), forKey: Self.indexKey)
        platform.restoreSession(credentials: record.credentials, userID: record.userID,
                                nickname: record.nickname, avatarURL: record.avatarURL)
        validity[source] = .valid
        AlohaDiagnostics.shared.record("已保存 \(source) 登录", level: "info", tag: "account")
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

// MARK: - No-plugin sheet

/// No platform plugin installed: Coda's empty login page
/// (`PlatformLoginPanel` empty state,
/// `MusicAccountsSection.swift:486-490`), with Jack's tweak —
/// aux-nav back button, no bottom 取消. The guidance names
/// Aloha's real path （设置 → 来源与账号 → 插件）.
struct AlohaNoPluginLoginSheet: View {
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
            .navigationTitle(L.string("accounts.noPlugin.title"))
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
    }
}

// MARK: - Accounts page

/// Settings account-card destination: one row per enabled
/// platform source with its login state (Coda
/// `MusicAccountsSection` cards + actions, Aloha form).
struct AlohaAccountsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var accounts = AlohaAccountStore.shared
    @ObservedObject private var manager = AlohaPluginManager.shared
    @StateObject private var session = AlohaPlatformLoginSession()
    @State private var loginSource: String?
    @State private var pendingRemoval: String?
    @State private var errorMessage: String?

    private var sources: [(plugin: AlohaInstalledPlugin, source: AlohaPluginManifest.Source)] {
        manager.enabledSources
    }

    var body: some View {
        Form {
            Group {
                Section {
                    ForEach(sources, id: \.source.id) { entry in
                        row(entry.source)
                    }
                } header: {
                    Text(L.string("accounts.title"))
                } footer: {
                    Text(L.string("accounts.footer"))
                }

                Section {
                    Button {
                        // The sheet switches platforms itself; start on
                        // the first one not signed in yet. (Coda :120-128.)
                        loginSource = sources.first { accounts.accounts[$0.source.id] == nil }?.source.id
                            ?? sources.first?.source.id
                    } label: {
                        Label(L.string("accounts.login"), systemImage: "person.badge.plus")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .disabled(sources.isEmpty)
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .tint(settingsStore.settings.themeAccent)
        .navigationTitle(L.string("accounts.title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { loginSource.map(LoginRequest.init) },
                             set: { if $0 == nil { loginSource = nil } }),
               onDismiss: { session.end() }) { request in
            AlohaLoginSheet(settingsStore: settingsStore, initialSource: request.source,
                            addsAccount: true, session: session)
        }
        .onChange(of: session.isFinished) { if $0 { loginSource = nil } }
        .alert(L.string("accounts.error.title"),
               isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(L.string("plugin.ok"), role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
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
            for entry in sources { await accounts.refreshValidity(source: entry.source.id) }
        }
    }

    private struct LoginRequest: Identifiable {
        let source: String
        var id: String { source }
    }

    @ViewBuilder
    private func row(_ source: AlohaPluginManifest.Source) -> some View {
        let record = accounts.accounts[source.id]
        let platform = manager.platform(forSource: source.id)
        HStack(spacing: 12) {
            AlohaPlatformMark(provider: source.id, glyph: source.mark?.glyph,
                              shortName: (source.shortName ?? source.name).localized,
                              name: source.name.localized, size: 22)
                .foregroundStyle(settingsStore.settings.themeAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name.localized)
                Text(record.map { $0.nickname.isEmpty ? L.string("accounts.loggedIn") : $0.nickname }
                     ?? L.string("accounts.notLoggedIn"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if record != nil {
                AlohaAccountValidityBadge(status: accounts.validity[source.id] ?? .unknown)
            }
            if record == nil {
                Button(L.string("accounts.login")) { loginSource = source.id }
                    .buttonStyle(.borderless)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if record == nil {
                Button(String(format: L.string("accounts.loginPlatform"), source.name.localized),
                       systemImage: "person.badge.plus") { loginSource = source.id }
            } else {
                Button(L.string("accounts.remove.button"), systemImage: "minus.circle", role: .destructive) {
                    pendingRemoval = source.id
                }
            }
        }
        .accessibilityIdentifier("accounts." + source.id)
        .accessibilityLabel(source.name.localized)
        .accessibilityValue(record == nil ? L.string("accounts.notLoggedIn") : L.string("accounts.loggedIn"))
        .onAppear { _ = platform }
    }
}

/// Whether the saved login still works: green valid, red
/// expired, gray while checking or unknown. (Coda
/// `AccountValidityBadge` + `StatusDot`,
/// `MusicAccountsSection.swift:289-342`.)
struct AlohaAccountValidityBadge: View {
    let status: AlohaAccountValidity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPulsing)) { context in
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
        case .valid: return .green
        case .invalid: return .red
        case .checking, .unknown: return .gray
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
        guard let attempt, runner == nil, !isFinished,
              !attempt.hasStarted || attempt.login.canResume else { return }
        run(addsAccount: addsAccount)
    }

    func requestNewCode(addsAccount: Bool) {
        guard attempt != nil, !isSaving else { return }
        attempt?.login.discardPendingCode()
        run(addsAccount: addsAccount)
    }

    private func run(addsAccount: Bool) {
        guard let current = attempt else { return }
        attempt?.hasStarted = true
        runner?.task.cancel()
        let id = UUID()
        let (source, login) = (current.source, current.login)
        runner = (id, Task { [weak self] in
            do {
                if let confirmed = try await login.run() {
                    await self?.save(confirmed, source: source, login: login)
                }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled {
                    AlohaDiagnostics.shared.record("\(source) 扫码登录失败：\(error.localizedDescription)",
                                                   level: "error", tag: "account")
                    login.status = error.localizedDescription
                }
            }
            if let self, self.runner?.id == id { self.runner = nil }
        })
    }

    private func endAttempt() {
        runner?.task.cancel()
        runner = nil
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
            .navigationTitle(addsAccount ? L.string("accounts.login.addTitle") : L.string("accounts.noPlugin.title"))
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
        }
        .tint(settingsStore.settings.themeAccent)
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

/// The selected platform's QR page. (Coda
/// `PlatformLoginSheet.swift:1-45`; the verification sheet is
/// not ported — Aloha plugins have no verification view.)
struct AlohaPlatformLoginPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let addsAccount: Bool
    @ObservedObject var session: AlohaPlatformLoginSession
    @ObservedObject var login: AlohaPlatformQRLogin

    var body: some View {
        VStack(spacing: 20) {
            if !login.channels.isEmpty {
                Picker(L.string("accounts.qr.channel"), selection: $login.channel) {
                    ForEach(login.channels) { Text($0.name).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .disabled(session.isSaving)
                .onChange(of: login.channel) { _ in session.requestNewCode(addsAccount: addsAccount) }
            }
            Text(login.prompt)
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            AlohaLoginQRCodeFrame(image: login.image)
            Text(login.status)
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let hint = login.singleDeviceHint {
                Text(hint)
                    .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            Button(L.string("accounts.qr.refreshCode")) {
                session.requestNewCode(addsAccount: addsAccount)
            }
            .buttonStyle(.plain).font(.caption)
            .foregroundStyle(settingsStore.settings.themeAccent)
            .disabled(session.isSaving)
        }
        .onAppear { session.start(addsAccount: addsAccount) }
        .alohaQRLoginLifecycle(isPending: login.watchesForeground) {
            session.start(addsAccount: addsAccount)
        }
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
                ProgressView()
            }
        }
    }
}
