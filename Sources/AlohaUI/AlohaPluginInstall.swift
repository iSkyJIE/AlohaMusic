import SwiftUI
import UniformTypeIdentifiers

// MARK: - Install platform plugins (.codaplugin)
//
// Jack correction (2026-12-12): Coda's plugin is a PLATFORM
// plugin, not an LX音源 — 音源是音源，不是插件. This page
// installs/manages .codaplugin packages (zip of plugin.json
// + index.js, Coda 0.1.6-beta4 format; see
// AlohaPlatformPlugins.swift for the format/runtime notes).
// LX音源 stay only in the 来源与账号 music-source pages.
// A platform appears in accounts/login only after its plugin
// is installed here.

struct AlohaPluginInstallView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var store = AlohaPlatformPluginStore.shared

    @State private var importLink = ""
    @State private var isImporting = false
    @State private var isShowingFileImporter = false
    @State private var statusMessage: String?
    @State private var statusFailed = false
    @State private var pendingDeletion: AlohaPlatformPlugin?

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        Form {
            headerSection
            importSection
            listSection
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle(L.string("plugin.install.title"))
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

    private var headerSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.string("plugin.header.title"))
                        .font(.headline)
                        .foregroundStyle(accent)
                    Text(L.string("plugin.header.body"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text("\(store.plugins.count)")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private var importSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(L.string("plugin.import.title"))
                    .font(.headline)
                    .foregroundStyle(accent)
                Text(L.string("plugin.import.fileHint"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    isShowingFileImporter = true
                } label: {
                    Label(L.string("plugin.import.fileButton"), systemImage: "doc.badge.plus")
                }
                .disabled(isImporting)
                HStack(spacing: 8) {
                    TextField(L.string("plugin.import.linkPlaceholder"), text: $importLink)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    Button(L.string("plugin.import.button")) {
                        Task { await importFromLink() }
                    }
                    .disabled(isImporting || importLink.trimmingCharacters(in: .whitespaces).isEmpty)
                }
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
            .padding(.vertical, 4)
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private var listSection: some View {
        Section {
            if store.plugins.isEmpty {
                Text(L.string("plugin.list.empty"))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.plugins) { plugin in
                    pluginRow(plugin)
                }
            }
        } header: {
            Text(L.string("plugin.list.title"))
        } footer: {
            Text(L.string("plugin.footer"))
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
        var installed = 0
        var failures: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                _ = try await store.install(data: data)
                installed += 1
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        if failures.isEmpty {
            show(String(format: L.string("plugin.import.doneCount"), installed), failed: false)
        } else {
            show(String(format: L.string("plugin.import.partialCount"), installed, failures.count)
                 + failures.joined(separator: "；"), failed: true)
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
            let plugin = try await store.install(url: url)
            importLink = ""
            show(String(format: L.string("plugin.import.doneOne"), plugin.name), failed: false)
        } catch {
            show(error.localizedDescription, failed: true)
        }
    }
}
