// Ported from Coda 0.1.6 (575e364)
// `Sources/Coda/Features/Pages/Plugins/PluginsView.swift:1-792`
// (flow :15-129, list :131-244, row/dot :246-294, approval
// :296-442, descriptions :444-484, detail :486-652, indexes
// :654-746, log :748-792), verbatim apart from:
// - Aloha glass frame + color-theme accent instead of Coda's
//   `pageFormStyle`/`Theme` (no Coda red);
// - every string through `L.string` (zh-Hans is Coda's text,
//   Coda→Aloha where it names the app);
// - `.alohaPlugin` accepted as an alias extension for the
//   same package (see `UTType.alohaPlugin`); the link prompt
//   names both extensions;
// - Coda's Settings row (:770-792 `PluginsSettingsLink`) is
//   not ported: Aloha's entry is the 来源与账号 aux button.
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A `.codaplugin` package (a zip archive). Looked up by extension:
    /// this is the same dynamic type the system gives the file, so the
    /// picker accepts it either way. (A type made with `conformingTo:`
    /// is a different dynamic type and greys the file out.)
    /// (Coda `UTType.codaPlugin`, `PluginsView.swift:4-13`; Aloha does
    /// not declare the type in Info.plist.)
    static var codaPlugin: UTType {
        UTType(filenameExtension: "codaplugin") ?? .zip
    }

    /// The `.alohaPlugin` alias: the same package format under
    /// Aloha's name. Same zip, same `plugin.json`, no second format.
    static var alohaPlugin: UTType {
        UTType(filenameExtension: "alohaPlugin") ?? .zip
    }
}

/// Installs from file, link or plugin index, and holds the confirmation sheet.
@MainActor
final class AlohaPluginInstallFlow: ObservableObject {
    private struct PendingFile {
        let fileName: String
        let url: URL
    }

    @Published var staged: AlohaStagedPlugin?
    @Published var isWorking = false
    @Published var error: String?
    @Published var showsLinkPrompt = false
    @Published var link = ""
    private var pendingFiles: [PendingFile] = []

    /// Every file stays pickable (`.item`): packages arrive with any extension
    /// or type the providing app gave them, and `AlohaPluginArchive` checks the content.
    static let packageContentTypes: [UTType] = [.item, .data, .codaPlugin, .alohaPlugin, .zip]

    func stage(_ operation: @escaping @MainActor () async throws -> AlohaStagedPlugin) {
        guard !isWorking else { return }
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            do { staged = try await operation() } catch {
                pendingFiles.removeAll()
                self.error = error.localizedDescription
                AlohaDiagnostics.shared.record("插件安装失败：\(error.localizedDescription)", level: "warn", tag: "plugin")
            }
        }
    }

    func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            importFiles(urls)
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError { self.error = error.localizedDescription }
        }
    }

    private func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !isWorking, staged == nil else {
            AlohaPluginToastCenter.shared.show(L.string("plugin.reading.wait"))
            return
        }
        // Only the addresses are kept here: reading each package
        // (up to the archive's 32 MB limit) in this map ran on
        // the main actor and froze the picker dismissal. Each
        // file is read off-main in `stageNextPendingFile`, in
        // the same order, with the same checks and the same
        // error surfacing when its turn comes.
        pendingFiles = urls.map { PendingFile(fileName: $0.lastPathComponent, url: $0) }
        stageNextPendingFile()
    }

    private func stageNextPendingFile() {
        guard !pendingFiles.isEmpty else { return }
        let next = pendingFiles.removeFirst()
        stage {
            let data = try await Task.detached(priority: .userInitiated) {
                let accessing = next.url.startAccessingSecurityScopedResource()
                defer { if accessing { next.url.stopAccessingSecurityScopedResource() } }
                let values = try next.url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
                guard values.isDirectory != true else { throw AlohaPluginArchive.Failure.notZip }
                guard (values.fileSize ?? 0) <= AlohaPluginArchive.sizeLimit else { throw AlohaPluginArchive.Failure.tooLarge }
                return try Data(contentsOf: next.url)
            }.value
            return try await AlohaPluginManager.shared.stage(data, origin: .file(next.fileName))
        }
    }

    private func advancePendingFiles() {
        guard !pendingFiles.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            stageNextPendingFile()
        }
    }

    func importLink() {
        let address = link
        stage { try await AlohaPluginManager.shared.stage(remote: address) }
    }

    func install(_ entry: AlohaPluginIndex.Entry, from index: AlohaPluginIndex?) {
        stage { try await AlohaPluginManager.shared.stage(remote: entry.url, expectedSHA256: entry.sha256, index: index?.name) }
    }

    func finish(_ staged: AlohaStagedPlugin, enabling: Bool, legacy: [String]) {
        self.staged = nil
        do {
            let installed = try AlohaPluginManager.shared.install(staged)
            if enabling { AlohaPluginManager.shared.approve(installed.id, legacy: legacy) }
            AlohaDiagnostics.shared.record("已安装插件 \(installed.manifest.name.localized) \(installed.manifest.version)", level: "info", tag: "plugin")
            AlohaPluginToastCenter.shared.show(String(format: L.string("plugin.import.doneOne"), installed.manifest.name.localized))
            advancePendingFiles()
        } catch {
            AlohaPluginManager.shared.discard(staged)
            pendingFiles.removeAll()
            self.error = error.localizedDescription
        }
    }

    func cancel(_ staged: AlohaStagedPlugin) {
        self.staged = nil
        AlohaPluginManager.shared.discard(staged)
        advancePendingFiles()
    }
}

/// Pushed page under 插件 (detail / 插件源）, held outside
/// the view for the same reason as `AlohaSettingsRouteStore`:
/// valueless `NavigationLink`s are not in the navigation
/// path, so a hierarchy rebuild on returning from the
/// background dropped Jack from 插件源 to the settings
/// root (2026-12-14). Coda's links carry values into its
/// path (PluginsView.swift:147-170 in Wow-CaiCai/Coda);
/// here the route itself survives the rebuild.
enum AlohaPluginRoute: Hashable {
    case indexes
    case detail(String)
}

@MainActor
final class AlohaPluginRouteStore: ObservableObject {
    static let shared = AlohaPluginRouteStore()
    @Published var route: AlohaPluginRoute?
}

/// Settings → 来源与账号 → 插件. Aloha ships no plugin: everything
/// here was added by the user. (Coda `PluginsView`, :131-244.)
struct AlohaPluginsView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var manager = AlohaPluginManager.shared
    @StateObject private var flow = AlohaPluginInstallFlow()
    @StateObject private var fileImporter = AlohaFilePicker()
    @ObservedObject private var routeStore = AlohaPluginRouteStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Group {
                if !manager.crashedPlugins.isEmpty {
                    Section {
                        Label(String(format: L.string("plugin.crashed.notice"), manager.crashedPlugins.compactMap { manager.plugin($0)?.manifest.name.localized }.joined(separator: L.string("plugin.confirm.separator"))),
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(settingsStore.settings.themeAmber)
                    }
                }

                Section(L.string("plugin.installed.title")) {
                    if manager.plugins.isEmpty {
                        Text(L.string("plugin.installed.empty"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(manager.plugins) { plugin in
                        Button {
                            routeStore.route = .detail(plugin.id)
                        } label: {
                            HStack {
                                AlohaPluginRow(plugin: plugin, settingsStore: settingsStore)
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .settingsFormRowButton()
                    }
                }

                Section(L.string("plugin.install.section")) {
                    Button {
                        fileImporter.present(AlohaPluginInstallFlow.packageContentTypes, asCopy: true,
                                             allowsMultipleSelection: true) { [flow] in flow.importFiles($0) }
                    } label: {
                        Label(L.string("plugin.install.fromFile"), systemImage: "doc.badge.plus")
                    }
                    Button {
                        flow.link = ""
                        flow.showsLinkPrompt = true
                    } label: {
                        Label(L.string("plugin.install.fromURL"), systemImage: "link.badge.plus")
                    }
                    Button {
                        routeStore.route = .indexes
                    } label: {
                        HStack {
                            Label(L.string("plugin.sources.title"), systemImage: "tray.full")
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .settingsFormRowButton()
                    if flow.isWorking { ProgressView(L.string("plugin.reading")) }
                }
                .disabled(flow.isWorking)

                if !manager.updates.isEmpty {
                    Section(L.string("plugin.updates.title")) {
                        ForEach(manager.updates.values.sorted { $0.id < $1.id }) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                    Text("\(manager.plugin(entry.id)?.manifest.version ?? "") → \(entry.version)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(L.string("plugin.update")) { flow.install(entry, from: nil) }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .tint(settingsStore.settings.themeAccent)
        .navigationDestination(item: Binding(
            get: { routeStore.route },
            set: { if $0 != nil || scenePhase == .active { routeStore.route = $0 } })) { route in
            switch route {
            case .indexes:
                AlohaPluginIndexesView(settingsStore: settingsStore, flow: flow)
            case .detail(let pluginID):
                AlohaPluginDetailView(settingsStore: settingsStore, pluginID: pluginID, flow: flow)
            }
        }
        .navigationTitle(L.string("plugin.page.title"))
        .navigationBarTitleDisplayMode(.inline)
        .alohaFilePickerHost(fileImporter)
        .modifier(AlohaPluginInstallPresenter(settingsStore: settingsStore, flow: flow))
        .task {
            await AlohaPluginManager.shared.bootstrap()
            await manager.refreshIndexes()
            await manager.checkUpdateURLs()
        }
    }
}

/// The link prompt, the confirmation sheet and errors of one install flow.
struct AlohaPluginInstallPresenter: ViewModifier {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var flow: AlohaPluginInstallFlow

    func body(content: Content) -> some View {
        content
            .alert(L.string("plugin.install.fromURLTitle"), isPresented: $flow.showsLinkPrompt) {
                TextField("https://…/plugin.codaplugin", text: $flow.link)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Button(L.string("plugin.cancel"), role: .cancel) {}
                Button(L.string("plugin.read")) { flow.importLink() }
            } message: {
                Text(L.string("plugin.install.linkHint"))
            }
            .alert(L.string("plugin.install.failedTitle"), isPresented: Binding(get: { flow.error != nil }, set: { if !$0 { flow.error = nil } })) {
                Button(L.string("plugin.ok"), role: .cancel) {}
            } message: {
                Text(flow.error ?? "")
            }
            .sheet(item: $flow.staged) { staged in
                AlohaPluginApprovalView(settingsStore: settingsStore, manifest: staged.manifest, digest: staged.digest, signature: staged.signature?.publicKey,
                                   pinnedKey: staged.replacing?.pinnedKey, replacing: staged.replacing,
                                   mode: .install(staged.origin)) { decision in
                    switch decision {
                    case .cancel: flow.cancel(staged)
                    case .install: flow.finish(staged, enabling: false, legacy: [])
                    case .enable(let legacy): flow.finish(staged, enabling: true, legacy: legacy)
                    }
                }
            }
    }
}

struct AlohaPluginRow: View {
    let plugin: AlohaInstalledPlugin
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var manager = AlohaPluginManager.shared

    var body: some View {
        HStack(spacing: 12) {
            AlohaPluginStatusDot(plugin: plugin, accent: settingsStore.settings.themeAccent, amber: settingsStore.settings.themeAmber)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(plugin.manifest.name.localized)
                    Text(plugin.manifest.version)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if plugin.isDevelopment {
                        Text(L.string("plugin.development")).font(.caption).foregroundStyle(settingsStore.settings.themeAmber)
                    }
                }
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private var summary: String {
        if !plugin.isApproved { return L.string("plugin.status.needsApproval") }
        if case .failed(let message) = manager.status(of: plugin.id) { return String(format: L.string("plugin.status.failedMessage"), message) }
        return plugin.manifest.sources.map { "\($0.name.localized) · \(manager.state(of: $0.id).title)" }.joined(separator: "，")
    }
}

struct AlohaPluginStatusDot: View {
    let plugin: AlohaInstalledPlugin
    /// Theme accent = running, theme amber = starting/failed
    /// (no fixed green/yellow/red; Jack 2026-12-13).
    let accent: Color
    let amber: Color
    @ObservedObject private var manager = AlohaPluginManager.shared

    var body: some View {
        let (color, label): (Color, String) = switch manager.status(of: plugin.id) {
        case .running: (accent, L.string("plugin.status.running"))
        case .starting: (amber.opacity(0.7), L.string("plugin.status.starting"))
        case .failed: (amber, L.string("plugin.status.failed"))
        case .stopped: (.secondary, L.string("plugin.status.stopped"))
        }
        Circle().fill(color).frame(width: 8, height: 8).accessibilityLabel(label)
    }
}

// MARK: - Confirmation

/// Shows what a plugin asks for before it may run: its platforms, network
/// hosts, permissions and signature. Confirming binds to this exact package.
struct AlohaPluginApprovalView: View {
    enum Mode { case install(AlohaInstalledPlugin.Origin), enable }
    enum Decision { case cancel, install, enable(legacy: [String]) }

    @ObservedObject var settingsStore: PluginSettingsStore
    let manifest: AlohaPluginManifest
    let digest: String
    let signature: String?
    let pinnedKey: String?
    let replacing: AlohaInstalledPlugin?
    let mode: Mode
    let decide: (Decision) -> Void
    @State private var legacy: Set<String> = []

    private var isUpdate: Bool { replacing != nil }
    private var keepsApproval: Bool { replacing?.approvedDigest != nil }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(manifest.name.localized).font(.title3.weight(.bold))
                            Text([manifest.version, manifest.author].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let description = manifest.description?.localized, !description.isEmpty {
                                Text(description).font(.caption)
                            }
                        }
                        if let replacing {
                            LabeledContent(L.string("plugin.update"), value: "\(replacing.manifest.version) → \(manifest.version)")
                        }
                        if case .install(let origin) = mode {
                            Text(origin.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Section(L.string("plugin.confirm.providesSection")) {
                        ForEach(manifest.sources, id: \.id) { source in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(source.name.localized)（\(source.id)）")
                                Text(AlohaPluginDescriptions.capabilities(source.requires))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let notice = source.enableNotice?.localized {
                                    Text(notice).font(.caption).foregroundStyle(settingsStore.settings.themeAmber)
                                }
                            }
                        }
                    }

                    Section {
                        ForEach(manifest.permissions ?? [], id: \.self) { permission in
                            Label(AlohaPluginDescriptions.permission(permission), systemImage: AlohaPluginDescriptions.permissionIcon(permission))
                        }
                        if manifest.allows(permission: "net") {
                            Text(AlohaPluginDescriptions.hosts(manifest.hosts ?? []))
                                .font(.caption)
                                .foregroundStyle((manifest.hosts ?? []).contains("*") ? settingsStore.settings.themeAmber : .secondary)
                        }
                    } header: {
                        Text(L.string("plugin.confirm.permissionsSection"))
                    }

                    if let legacyPlatforms = manifest.legacy, !legacyPlatforms.isEmpty {
                        Section {
                            ForEach(legacyPlatforms.keys.sorted(), id: \.self) { platform in
                                Toggle(isOn: Binding(get: { legacy.contains(platform) },
                                                     set: { if $0 { legacy.insert(platform) } else { legacy.remove(platform) } })) {
                                    Text(String(format: L.string("plugin.legacy.toggle"), AlohaPluginProvider(rawValue: platform)?.name ?? platform))
                                }
                            }
                        } header: {
                            Text(L.string("plugin.legacy.title"))
                        }
                    }

                    Section {
                        LabeledContent(L.string("plugin.signature"), value: signatureText)
                        Text("SHA-256 \(digest)")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }
            .settingsGlassPage(store: settingsStore, glow: true)
        .tint(settingsStore.settings.themeAccent)
            .navigationTitle(isUpdate ? L.string("plugin.update.title") : L.string("plugin.install.section"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("plugin.cancel")) { decide(.cancel) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(primaryTitle) { decide(.enable(legacy: legacy.sorted())) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // No install-only for the 官方源: installed
                // must mean parsing works, a fresh sandbox
                // install that stays disabled reads as "no
                // audio source" (Jack 2026-12-17).
                if case .install = mode, !keepsApproval, manifest.id != "aloha-channels" {
                    Button(L.string("plugin.confirm.installOnly")) { decide(.install) }
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        // A bar of its own: without it the button floats over the list.
                        .background(.bar)
                }
            }
            .onAppear { legacy = Set(replacing?.legacyGrants ?? []) }
        }
    }

    private var primaryTitle: String {
        switch mode {
        case .enable: L.string("plugin.enable")
        case .install: isUpdate ? L.string("plugin.confirm.updateEnable") : L.string("plugin.confirm.installEnable")
        }
    }

    private var signatureText: String {
        guard let signature else {
            return pinnedKey == nil ? L.string("plugin.signature.unsigned") : L.string("plugin.signature.missing")
        }
        let short = String(signature.prefix(12))
        if let pinnedKey { return pinnedKey == signature ? String(format: L.string("plugin.signature.sameAuthor"), short) : L.string("plugin.signature.keyChanged") }
        return String(format: L.string("plugin.signature.firstRecord"), short)
    }
}

enum AlohaPluginDescriptions {
    static func permission(_ name: String) -> String {
        switch name {
        case "net": L.string("plugin.perm.net")
        case "storage": L.string("plugin.perm.storageLocal")
        case "secrets": L.string("plugin.perm.secretsKeychain")
        case "ui.web": L.string("plugin.perm.webLogin")
        case "files.pick": L.string("plugin.perm.filesRead")
        default: name
        }
    }

    static func permissionIcon(_ name: String) -> String {
        switch name {
        case "net": "network"
        case "storage": "internaldrive"
        case "secrets": "key"
        case "ui.web": "globe"
        case "files.pick": "doc"
        default: "questionmark.circle"
        }
    }

    static func hosts(_ hosts: [String]) -> String {
        if hosts.contains("*") { return L.string("plugin.hosts.any") }
        if hosts.isEmpty { return L.string("plugin.hosts.none") }
        return L.string("plugin.hosts.list") + hosts.joined(separator: L.string("plugin.confirm.separator"))
    }

    static func capabilities(_ ids: [String]) -> String {
        let names: [String: String] = [
            "search@1": L.string("plugin.cap.search"), "songs@1": L.string("plugin.cap.songs"),
            "playback.audio@1": L.string("plugin.cap.playback"), "reports@1": L.string("plugin.cap.reports"),
            "lyrics@1": L.string("plugin.cap.lyrics"), "auth@1": L.string("plugin.cap.auth"), "library@1": L.string("plugin.cap.library"),
            "catalog@1": L.string("plugin.cap.catalog"), "recommendations@1": L.string("plugin.cap.recommendations"),
            "explore@1": L.string("plugin.cap.explore"), "mutations@1": L.string("plugin.cap.mutations"), "covers@1": L.string("plugin.cap.covers"),
            "coda.home@1": L.string("plugin.cap.home"), "coda.charts@1": L.string("plugin.cap.charts"), "coda.browse@1": L.string("plugin.cap.browse"),
            "coda.comments@1": L.string("plugin.cap.comments"), "coda.cloud@1": L.string("plugin.cap.cloud"), "coda.stats@1": L.string("plugin.cap.stats"),
            "coda.settingsSync@1": L.string("plugin.cap.settingsSync"),
        ]
        return ids.map { names[$0] ?? $0 }.joined(separator: L.string("plugin.confirm.separator"))
    }
}

// MARK: - Detail

struct AlohaPluginDetailView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let pluginID: String
    @ObservedObject var flow: AlohaPluginInstallFlow
    @ObservedObject private var manager = AlohaPluginManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var approving = false
    @State private var confirmsUninstall = false
    @State private var confirmsClear = false

    var body: some View {
        Group {
            if let plugin = manager.plugin(pluginID) {
                form(plugin)
            } else {
                Text(L.string("plugin.uninstalled")).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(manager.plugin(pluginID)?.manifest.name.localized ?? L.string("plugin.page.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func form(_ plugin: AlohaInstalledPlugin) -> some View {
        Form {
            Group {
                Section {
                    LabeledContent(L.string("plugin.version"), value: plugin.manifest.version)
                    if let author = plugin.manifest.author { LabeledContent(L.string("plugin.author"), value: author) }
                    if let description = plugin.manifest.description?.localized, !description.isEmpty {
                        Text(description).font(.caption)
                    }
                    HStack {
                        AlohaPluginStatusDot(plugin: plugin, accent: settingsStore.settings.themeAccent, amber: settingsStore.settings.themeAmber)
                        Text(statusText(plugin))
                        Spacer()
                        if plugin.isApproved {
                            Button(L.string("plugin.restart")) { manager.restart(plugin.id) }.buttonStyle(.borderless)
                        }
                    }
                    if !plugin.isApproved {
                        Button {
                            approving = true
                        } label: {
                            Label(plugin.approvedDigest == nil ? L.string("plugin.approve.enable") : L.string("plugin.approve.changed"), systemImage: "checkmark.shield")
                        }
                    }
                    if let update = manager.updates[plugin.id] {
                        Button {
                            flow.install(update, from: nil)
                        } label: {
                            Label(String(format: L.string("plugin.updateTo"), update.version), systemImage: "arrow.down.circle")
                        }
                    }
                }

                Section {
                    ForEach(plugin.manifest.sources, id: \.id) { source in
                        Picker(selection: Binding(get: { manager.state(of: source.id) },
                                                  set: { manager.setState($0, for: source.id) })) {
                            ForEach(AlohaPluginSourceState.allCases, id: \.self) { Text($0.title).tag($0) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(source.name.localized)
                                Text(AlohaPluginDescriptions.capabilities(source.requires))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!plugin.isApproved)
                    }
                } header: {
                    Text(L.string("plugin.detail.sources"))
                } footer: {
                    Text(L.string("plugin.detail.matchOnlyFooter"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(L.string("plugin.confirm.permissionsSection")) {
                    ForEach(plugin.manifest.permissions ?? [], id: \.self) { permission in
                        Label(AlohaPluginDescriptions.permission(permission), systemImage: AlohaPluginDescriptions.permissionIcon(permission))
                    }
                    if plugin.manifest.allows(permission: "net") {
                        Text(AlohaPluginDescriptions.hosts(plugin.manifest.hosts ?? []))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !plugin.legacyGrants.isEmpty {
                        Text(String(format: L.string("plugin.legacy.granted"), plugin.legacyGrants.map { AlohaPluginProvider(rawValue: $0)?.name ?? $0 }.joined(separator: L.string("plugin.confirm.separator"))))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(L.string("plugin.detail.origin")) {
                    Text(plugin.origin.title).font(.caption)
                    LabeledContent(L.string("plugin.signature"), value: signatureText(plugin))
                    Text("SHA-256 \(plugin.digest)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let repository = plugin.manifest.repository, let url = URL(string: repository) {
                        Button(L.string("plugin.detail.homepage")) { openURL(url) }
                    }
                    if let bugs = plugin.manifest.bugs, let url = URL(string: bugs) {
                        Button(L.string("plugin.detail.bugs")) { openURL(url) }
                    }
                }

                AlohaPluginLogSection(settingsStore: settingsStore, pluginID: plugin.id)

                Section {
                    Button(L.string("plugin.detail.clearData")) { confirmsClear = true }
                    if !plugin.isDevelopment {
                        Button(L.string("plugin.detail.uninstall"), role: .destructive) { confirmsUninstall = true }
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text(L.string("plugin.detail.clearFooter"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .tint(settingsStore.settings.themeAccent)
        .sheet(isPresented: $approving) {
            AlohaPluginApprovalView(settingsStore: settingsStore, manifest: plugin.manifest, digest: plugin.digest, signature: plugin.signedBy,
                               pinnedKey: plugin.pinnedKey, replacing: nil, mode: .enable) { decision in
                approving = false
                if case .enable(let legacy) = decision { manager.approve(plugin.id, legacy: legacy) }
            }
        }
        .confirmationDialog(String(format: L.string("plugin.detail.uninstallTitle"), plugin.manifest.name.localized), isPresented: $confirmsUninstall, titleVisibility: .visible) {
            Button(L.string("plugin.detail.uninstallButton"), role: .destructive) {
                manager.uninstall(plugin.id)
                AlohaDiagnostics.shared.record("已卸载插件 \(plugin.manifest.name.localized)", level: "info", tag: "plugin")
                dismiss()
            }
        } message: {
            Text(L.string("plugin.detail.uninstallMessage"))
        }
        .confirmationDialog(String(format: L.string("plugin.detail.clearTitle"), plugin.manifest.name.localized), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(L.string("plugin.detail.clearButton"), role: .destructive) { manager.clearData(plugin.id) }
        }
    }

    private func statusText(_ plugin: AlohaInstalledPlugin) -> String {
        guard plugin.isApproved else { return L.string("plugin.status.notEnabled") }
        return switch manager.status(of: plugin.id) {
        case .running: L.string("plugin.status.running")
        case .starting: L.string("plugin.status.startingEllipsis")
        case .stopped: L.string("plugin.status.stopped")
        case .failed(let message): String(format: L.string("plugin.status.failedMessage"), message)
        }
    }

    private func signatureText(_ plugin: AlohaInstalledPlugin) -> String {
        switch plugin.signatureState {
        case .unsigned: L.string("plugin.signature.unsigned")
        case .pinned: String(format: L.string("plugin.signature.signed"), String((plugin.signedBy ?? "").prefix(12)))
        case .mismatch: L.string("plugin.signature.mismatch")
        }
    }
}

// MARK: - Indexes

/// User-added plugin indexes: JSON lists of plugins at an https address.
struct AlohaPluginIndexesView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var flow: AlohaPluginInstallFlow
    @ObservedObject private var manager = AlohaPluginManager.shared
    @State private var showsAdd = false
    @State private var address = ""
    @State private var error: String?
    @State private var isAdding = false

    var body: some View {
        Form {
            Group {
                if manager.indexes.isEmpty {
                    Section {
                        Text(L.string("plugin.sources.empty")).foregroundStyle(.secondary)
                    }
                }
                ForEach(manager.indexes) { index in
                    Section {
                        ForEach(index.entries) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(entry.name) \(entry.version)")
                                    if let description = entry.description {
                                        Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                Button(buttonTitle(entry)) { flow.install(entry, from: index) }
                                    .buttonStyle(.borderless)
                                    .disabled(flow.isWorking || manager.plugin(entry.id)?.manifest.version == entry.version)
                            }
                        }
                    } header: {
                        HStack {
                            Text(index.name)
                            Spacer()
                            Button(L.string("plugin.sources.remove")) { manager.removeIndex(index.url) }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                    } footer: {
                        Text(index.url).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        address = ""
                        showsAdd = true
                    } label: {
                        Label(L.string("plugin.sources.addEllipsis"), systemImage: "plus")
                    }
                    if isAdding { ProgressView() }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .tint(settingsStore.settings.themeAccent)
        .navigationTitle(L.string("plugin.sources.title"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await manager.refreshIndexes() }
        // Coda refetches indexes when its plugins page appears
        // (PluginsView.swift:206); the indexes page itself only
        // had pull-to-refresh (:721), so entering it showed the
        // stored entries and updates never arrived. Refetch on
        // appear the same way, plus a visible refresh button.
        .task { await manager.refreshIndexes() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await manager.refreshIndexes() }
                } label: {
                    Label(L.string("home.refresh"), systemImage: "arrow.clockwise")
                }
            }
        }
        .alert(L.string("plugin.sources.add"), isPresented: $showsAdd) {
            TextField("https://…/index.json", text: $address)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
            Button(L.string("plugin.cancel"), role: .cancel) {}
            Button(L.string("plugin.sources.addButton")) {
                let value = address
                isAdding = true
                Task {
                    defer { isAdding = false }
                    do { try await manager.addIndex(value) } catch { self.error = error.localizedDescription }
                }
            }
        }
        .alert(L.string("plugin.sources.addFailedTitle"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(L.string("plugin.ok"), role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
        .modifier(AlohaPluginInstallPresenter(settingsStore: settingsStore, flow: flow))
    }

    private func buttonTitle(_ entry: AlohaPluginIndex.Entry) -> String {
        guard let installed = manager.plugin(entry.id) else { return L.string("plugin.import.button") }
        return installed.manifest.version == entry.version ? L.string("plugin.sources.installed") : L.string("plugin.update")
    }
}

private struct AlohaPluginLogSection: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let pluginID: String
    @ObservedObject private var logStore = AlohaPluginManager.LogStore.shared

    var body: some View {
        Section(L.string("plugin.log.title")) {
            let entries = logStore.entriesByPlugin[pluginID] ?? []
            if entries.isEmpty {
                Text(L.string("plugin.log.empty")).foregroundStyle(.secondary)
            }
            ForEach(entries.suffix(30).reversed()) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.date.formatted(date: .omitted, time: .standard)) \(entry.level)")
                        .font(.caption)
                        .foregroundStyle(entry.level == "error" ? settingsStore.settings.themeAmber : entry.level == "warn" ? settingsStore.settings.themeAmber.opacity(0.7) : .secondary)
                    Text(entry.message)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(6)
                }
            }
        }
    }
}


/// The 来源与账号 aux entry point (name kept from the earlier
/// page so Settings wiring is unchanged).
struct AlohaPluginInstallView: View {
    @ObservedObject var settingsStore: PluginSettingsStore

    var body: some View {
        AlohaPluginsView(settingsStore: settingsStore)
    }
}
