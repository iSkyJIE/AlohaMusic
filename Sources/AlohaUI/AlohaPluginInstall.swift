import SwiftUI
import UniformTypeIdentifiers

// MARK: - Platform plugins page （插件）
//
// Jack screenshot (2026-12-12, Coda plugin page): title
// 插件； section 已安装 (empty card: 尚未安装插件）; section
// 安装插件 with rows 从文件安装… / 从网址安装… / 插件源
// (pushes the plugin-sources page). Coda's red accent is
// replaced by the Aloha color-theme accent (frame + theme
// are Jack-decided; text/icon colors follow the theme).
// Platform plugins (.codaplugin) only — LX音源 are not
// plugins and stay in the 来源与账号 music-source pages.
// A platform appears in accounts/login only after its
// plugin is installed here.

struct AlohaPluginInstallView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var store = AlohaPlatformPluginStore.shared

    @State private var importLink = ""
    @State private var isImporting = false
    @State private var isShowingFileImporter = false
    @State private var isShowingLinkAlert = false
    @State private var statusMessage: String?
    @State private var statusFailed = false
    @State private var pendingDeletion: AlohaPlatformPlugin?
    @State private var previewQueue: [AlohaPluginPreview] = []

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        Form {
            installedSection
            installSection
            if isImporting || statusMessage != nil {
                statusSection
            }
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("plugin.page.title"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isShowingFileImporter,
                      allowedContentTypes: [.data, .zip],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task { await importFiles(urls) }
            case .failure(let error):
                show(error.localizedDescription, failed: true)
            }
        }
        .sheet(item: Binding(get: { previewQueue.first },
                             set: { if $0 == nil, !previewQueue.isEmpty { previewQueue.removeFirst() } })) { preview in
            AlohaPluginInstallConfirmSheet(settingsStore: settingsStore, preview: preview) { enable in
                let plugin = try await store.install(data: preview.data, enable: enable)
                show(String(format: L.string("plugin.import.doneOne"), plugin.name), failed: false)
            }
        }
        .alert(L.string("plugin.install.fromURL"), isPresented: $isShowingLinkAlert) {
            TextField(L.string("plugin.import.linkPlaceholder"), text: $importLink)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
            Button(L.string("plugin.import.button")) {
                Task { await importFromLink() }
            }
            Button(L.string("plugin.cancel"), role: .cancel) { importLink = "" }
        }
        .alert(L.string("plugin.delete.title"),
               isPresented: Binding(get: { pendingDeletion != nil },
                                    set: { if !$0 { pendingDeletion = nil } })) {
            Button(L.string("plugin.delete"), role: .destructive) {
                if let plugin = pendingDeletion { store.remove(plugin) }
                pendingDeletion = nil
            }
            Button(L.string("plugin.cancel"), role: .cancel) { pendingDeletion = nil }
        } message: {
            if let plugin = pendingDeletion {
                Text(String(format: L.string("plugin.delete.message"), plugin.name))
            }
        }
    }

    // 已安装 — empty card reads 尚未安装插件 (screenshot).
    private var installedSection: some View {
        Section {
            if store.plugins.isEmpty {
                Text(L.string("plugin.installed.empty"))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.plugins) { plugin in
                    pluginRow(plugin)
                }
            }
        } header: {
            Text(L.string("plugin.installed.title"))
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    // 安装插件 — three rows per screenshot.
    private var installSection: some View {
        Section {
            Button {
                isShowingFileImporter = true
            } label: {
                Label {
                    Text(L.string("plugin.install.fromFile"))
                        .foregroundStyle(accent)
                } icon: {
                    Image(systemName: "doc.badge.plus")
                        .foregroundStyle(accent)
                }
            }
            .disabled(isImporting)
            .accessibilityIdentifier("plugin.install.file")

            Button {
                isShowingLinkAlert = true
            } label: {
                Label {
                    Text(L.string("plugin.install.fromURL"))
                        .foregroundStyle(accent)
                } icon: {
                    Image(systemName: "link.badge.plus")
                        .foregroundStyle(accent)
                }
            }
            .disabled(isImporting)
            .accessibilityIdentifier("plugin.install.url")

            NavigationLink {
                AlohaPluginSourcesView(settingsStore: settingsStore)
            } label: {
                Label {
                    Text(L.string("plugin.sources.title"))
                } icon: {
                    Image(systemName: "tray")
                        .foregroundStyle(accent)
                }
            }
            .accessibilityIdentifier("plugin.sources")
        } header: {
            Text(L.string("plugin.install.section"))
        } footer: {
            Text(L.string("plugin.footer"))
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private var statusSection: some View {
        Section {
            if isImporting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L.string("plugin.import.importing"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(statusFailed ? accent : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private func pluginRow(_ plugin: AlohaPlatformPlugin) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "puzzlepiece.extension.fill")
                .font(.title3)
                .foregroundStyle(accent)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(plugin.id) · v\(plugin.version)" +
                     (plugin.author.isEmpty ? "" : " · \(plugin.author)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !plugin.description.isEmpty {
                    Text(plugin.description)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { plugin.enabled },
                set: { store.setEnabled(plugin.id, $0) }))
                .labelsHidden()
                .tint(accent)
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                pendingDeletion = plugin
            } label: {
                Label(L.string("plugin.delete"), systemImage: "trash")
            }
        }
        .accessibilityIdentifier("plugin." + plugin.id)
    }

    private func show(_ message: String, failed: Bool) {
        statusMessage = message
        statusFailed = failed
    }

    private func importFiles(_ urls: [URL]) async {
        isImporting = true
        defer { isImporting = false }
        var failures: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                previewQueue.append(try store.preview(data: data, filename: url.lastPathComponent))
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        if !failures.isEmpty {
            show(failures.joined(separator: "；"), failed: true)
        }
    }

    private func importFromLink() async {
        let text = importLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.scheme == "https" || url.scheme == "http" else {
            show(L.string("plugin.error.badLink"), failed: true)
            return
        }
        isImporting = true
        defer { isImporting = false }
        do {
            let data = try await AlohaPluginDownload.data(from: url)
            previewQueue.append(try store.preview(
                data: data,
                filename: url.lastPathComponent.isEmpty ? "plugin.codaplugin" : url.lastPathComponent))
            importLink = ""
        } catch {
            show(error.localizedDescription, failed: true)
        }
    }
}

// MARK: - Plugin sources （插件源）
//
// A plugin source is a URL serving a JSON index of platform
// plugins. Supported index shapes (common ones):
//   [ {name, version, description, url}, ... ]
//   {"plugins": [...]}, {"items": [...]},
//   {"data": [...]}, {"sources": [...]}
// Entry download URL keys: url / downloadUrl / download_url
// / file; relative URLs resolve against the source URL.
// Tapping an entry installs it through the same platform
// plugin installer as file/URL install. Source URLs persist
// in UserDefaults; nothing is built in.

struct AlohaPluginSourceEntry: Identifiable, Equatable {
    let name: String
    let version: String
    let description: String
    let url: URL
    var id: String { url.absoluteString }
}

enum AlohaPluginSourceError: LocalizedError {
    case badIndex
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .badIndex: return L.string("plugin.sources.error.badIndex")
        case .http(let code):
            return String(format: L.string("plugin.sources.error.http"), code)
        }
    }
}

struct AlohaPluginSourcesView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var store = AlohaPlatformPluginStore.shared

    @State private var sources: [String] = AlohaPluginSourcesView.loadSources()
    @State private var newSource = ""
    @State private var isShowingAddAlert = false
    @State private var entriesBySource: [String: [AlohaPluginSourceEntry]] = [:]
    @State private var loadingSource: String?
    @State private var installingURL: URL?
    @State private var pendingPreview: AlohaPluginPreview?
    @State private var statusMessage: String?
    @State private var statusFailed = false

    private static let defaultsKey = "aloha.pluginSources.urls"
    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        Form {
            Section {
                if sources.isEmpty {
                    Text(L.string("plugin.sources.empty"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sources, id: \.self) { source in
                        sourceRows(source)
                    }
                }
            } header: {
                Text(L.string("plugin.sources.title"))
            }
            .settingsGlassRows(store: settingsStore, glow: true)

            Section {
                Button {
                    isShowingAddAlert = true
                } label: {
                    Text(L.string("plugin.sources.add"))
                        .foregroundStyle(accent)
                }
                .accessibilityIdentifier("plugin.sources.add")
            }
            .settingsGlassRows(store: settingsStore, glow: true)

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusFailed ? accent : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("plugin.sources.title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $pendingPreview) { preview in
            AlohaPluginInstallConfirmSheet(settingsStore: settingsStore, preview: preview) { enable in
                let plugin = try await store.install(data: preview.data, enable: enable)
                show(String(format: L.string("plugin.import.doneOne"), plugin.name), failed: false)
            }
        }
        .alert(L.string("plugin.sources.add"), isPresented: $isShowingAddAlert) {
            TextField(L.string("plugin.sources.urlPlaceholder"), text: $newSource)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
            Button(L.string("plugin.sources.addButton")) { addSource() }
            Button(L.string("plugin.cancel"), role: .cancel) { newSource = "" }
        }
    }

    @ViewBuilder
    private func sourceRows(_ source: String) -> some View {
        Button {
            Task { await loadIndex(source) }
        } label: {
            HStack(spacing: 12) {
                Text(source)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if loadingSource == source {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                removeSource(source)
            } label: {
                Label(L.string("plugin.delete"), systemImage: "trash")
            }
        }

        if let entries = entriesBySource[source] {
            if entries.isEmpty {
                Text(L.string("plugin.sources.noPlugins"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
                    entryRow(entry)
                }
            }
        }
    }

    private func entryRow(_ entry: AlohaPluginSourceEntry) -> some View {
        HStack(spacing: 12) {
            Text(entry.name)
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 8)
            if installingURL == entry.url {
                ProgressView().controlSize(.small)
            } else if store.plugins.contains(where: { $0.name == entry.name }) {
                Text(L.string("plugin.sources.installed"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button(L.string("plugin.import.button")) {
                    Task { await install(entry) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
                .disabled(installingURL != nil)
            }
        }
        .accessibilityIdentifier("plugin.sources.entry." + entry.name)
    }

    // MARK: Sources persistence

    private static func loadSources() -> [String] {
        UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
    }

    private func saveSources() {
        UserDefaults.standard.set(sources, forKey: Self.defaultsKey)
    }

    private func addSource() {
        let text = newSource.trimmingCharacters(in: .whitespacesAndNewlines)
        newSource = ""
        guard let url = URL(string: text),
              url.scheme == "https" || url.scheme == "http",
              url.host != nil else {
            show(L.string("plugin.error.badLink"), failed: true)
            return
        }
        let normalized = url.absoluteString
        guard !sources.contains(normalized) else {
            show(L.string("plugin.sources.duplicate"), failed: true)
            return
        }
        sources.append(normalized)
        saveSources()
        Task { await loadIndex(normalized) }
    }

    private func removeSource(_ source: String) {
        sources.removeAll { $0 == source }
        entriesBySource[source] = nil
        saveSources()
    }

    // MARK: Index fetch + install

    private func loadIndex(_ source: String) async {
        guard let url = URL(string: source) else { return }
        loadingSource = source
        defer { if loadingSource == source { loadingSource = nil } }
        do {
            var request = URLRequest(url: url)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                throw AlohaPluginSourceError.http(http.statusCode)
            }
            entriesBySource[source] = try Self.parseIndex(data, base: url)
            statusMessage = nil
        } catch {
            entriesBySource[source] = nil
            show(error.localizedDescription, failed: true)
        }
    }

    private func install(_ entry: AlohaPluginSourceEntry) async {
        installingURL = entry.url
        defer { installingURL = nil }
        do {
            let data = try await AlohaPluginDownload.data(from: entry.url)
            pendingPreview = try store.preview(
                data: data,
                filename: entry.url.lastPathComponent.isEmpty
                    ? entry.name + ".codaplugin" : entry.url.lastPathComponent)
        } catch {
            show(error.localizedDescription, failed: true)
        }
    }

    private func show(_ message: String, failed: Bool) {
        statusMessage = message
        statusFailed = failed
    }

    static func parseIndex(_ data: Data, base: URL) throws -> [AlohaPluginSourceEntry] {
        let object = try JSONSerialization.jsonObject(with: data)
        let list: [Any]
        if let array = object as? [Any] {
            list = array
        } else if let dict = object as? [String: Any] {
            var found: [Any]?
            for key in ["plugins", "items", "data", "sources"] {
                if let array = dict[key] as? [Any] { found = array; break }
            }
            guard let found else { throw AlohaPluginSourceError.badIndex }
            list = found
        } else {
            throw AlohaPluginSourceError.badIndex
        }
        var entries: [AlohaPluginSourceEntry] = []
        for item in list {
            guard let dict = item as? [String: Any] else { continue }
            let rawURL = ["url", "downloadUrl", "download_url", "file"]
                .compactMap { dict[$0] as? String }
                .first { !$0.isEmpty }
            guard let rawURL,
                  let url = URL(string: rawURL, relativeTo: base)?.absoluteURL,
                  url.scheme == "https" || url.scheme == "http" else { continue }
            let name = (dict["name"] as? String)
                ?? (dict["title"] as? String)
                ?? (dict["id"] as? String)
                ?? url.deletingPathExtension().lastPathComponent
            entries.append(AlohaPluginSourceEntry(
                name: name,
                version: dict["version"] as? String ?? "",
                description: dict["description"] as? String ?? "",
                url: url))
        }
        return entries
    }
}

// MARK: - Install-confirm sheet
//
// Jack screenshot: 取消 (left) / 安装插件 (title) /
// 安装并启用 (right, accent); card with plugin name,
// version · author, description, divider, 文件：<name>;
// section 提供： source name (id) + capabilities;
// section 权限： one row per permission; bottom
// 仅安装，暂不启用. 取消 aborts, nothing is installed.

enum AlohaPluginDownload {
    static func data(from url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            throw AlohaPluginSourceError.http(http.statusCode)
        }
        return data
    }
}

struct AlohaPluginInstallConfirmSheet: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let preview: AlohaPluginPreview
    /// Throws on install failure; sheet stays up with error.
    let onInstall: (Bool) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isInstalling = false
    @State private var errorMessage: String?

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        NavigationStack {
            Form {
                cardSection
                if !preview.sources.isEmpty { providesSection }
                if !preview.permissions.isEmpty { permissionsSection }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .settingsGlassRows(store: settingsStore, glow: true)
                }
                Section {
                    Button {
                        Task { await install(enable: false) }
                    } label: {
                        Text(L.string("plugin.confirm.installOnly"))
                            .frame(maxWidth: .infinity)
                            .foregroundStyle(accent)
                    }
                    .disabled(isInstalling)
                    .accessibilityIdentifier("plugin.confirm.installOnly")
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }
            .settingsGlassPage(store: settingsStore, glow: true)
            .navigationTitle(L.string("plugin.install.section"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("plugin.cancel")) { dismiss() }
                        .disabled(isInstalling)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isInstalling {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(L.string("plugin.confirm.installEnable")) {
                            Task { await install(enable: true) }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(accent)
                        .accessibilityIdentifier("plugin.confirm.installEnable")
                    }
                }
            }
        }
    }

    private var cardSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(preview.name)
                    .font(.title2.weight(.bold))
                let meta = [preview.version.isEmpty ? "" : "v\(preview.version)",
                            preview.author]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !preview.description.isEmpty {
                    Text(preview.description)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Text(String(format: L.string("plugin.confirm.file"), preview.filename))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private var providesSection: some View {
        Section {
            ForEach(preview.sources) { source in
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name.isEmpty ? source.id : "\(source.name) (\(source.id))")
                        .font(.headline)
                    let labels = source.requires.map(Self.capabilityLabel)
                    if !labels.isEmpty {
                        Text(labels.joined(separator: L.string("plugin.confirm.separator")))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(L.string("plugin.confirm.provides"))
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private var permissionsSection: some View {
        Section {
            ForEach(preview.permissions, id: \.self) { permission in
                permissionRow(permission)
            }
        } header: {
            Text(L.string("plugin.confirm.permissions"))
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    @ViewBuilder
    private func permissionRow(_ permission: String) -> some View {
        // Only 访问网络 (globe) is shown in Jack's screenshot;
        // unshown permissions are plain plugin.json text,
        // no invented icons or descriptions.
        if permission == "net" {
            Label {
                Text(L.string("plugin.perm.net"))
            } icon: {
                Image(systemName: "globe")
                    .foregroundStyle(accent)
            }
        } else {
            Text(permission)
        }
    }

    private func install(enable: Bool) async {
        isInstalling = true
        defer { isInstalling = false }
        do {
            try await onInstall(enable)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // requires[] -> capability labels (Jack screenshot list).
    static func capabilityLabel(_ require: String) -> String {
        let base = require.split(separator: "@").first.map(String.init) ?? require
        let key: String
        switch base {
        case "search": key = "plugin.cap.search"
        case "songs": key = "plugin.cap.songs"
        case "playback.audio": key = "plugin.cap.playback"
        case "reports": key = "plugin.cap.reports"
        case "lyrics": key = "plugin.cap.lyrics"
        case "auth": key = "plugin.cap.auth"
        case "library": key = "plugin.cap.library"
        case "catalog": key = "plugin.cap.catalog"
        case "recommendations": key = "plugin.cap.recommendations"
        case "explore": key = "plugin.cap.explore"
        case "mutations": key = "plugin.cap.mutations"
        case "coda.home": key = "plugin.cap.home"
        case "coda.charts": key = "plugin.cap.charts"
        case "coda.browse": key = "plugin.cap.browse"
        case "coda.comments": key = "plugin.cap.comments"
        default: return base
        }
        return L.string(key)
    }

}
