import SwiftUI
import UniformTypeIdentifiers

// MARK: - Install plugins (Coda custom sources, Aloha LX store)
//
// In this Coda version (iSkyJIE/Coda 705ce5c) the "plugin
// system" is custom-source scripts （自定义音源， LX scripts) —
// there is no .codaplugin loader. This page ports Coda's
// install/manage UI, `CustomSourcesPage`
// (`Sources/Coda/Features/Pages/CustomSourcesSection.swift:392-822`:
// header card with count, import card with 文本/链接/文件 modes,
// 从剪贴板导入 / 导出到剪贴板， source list with enable toggle
// and delete) onto Aloha's existing LX source library
// (`LXSourceLibraryStore`: importFromURL / importScript /
// importFileData / setEnabled / remove / scriptText), rendered
// in Aloha's clean-card settings form with the colour theme
// applied (no system blue) instead of Coda's glass cards.
//
// Adaptations, stated:
// - Title is 安装插件 (the aux toolbar button beside "+" in
//   来源与账号）; the scripts themselves are the same LX
//   custom-source scripts Coda imports.
// - Coda's per-source latency/reload/update-check rows and its
//   export bundle format are not ported: export copies the
//   script text itself (one plugin from its row; all plugins
//   from the import card, separated by name comments), which
//   is exactly what text/clipboard import accepts back for a
//   single script.
// - A pasted http(s) link in text/clipboard import is treated
//   as a link import (Aloha's AddSourceSheet does the same
//   sniffing); anything else is imported as script text.

/// 安装插件： import LX custom-source scripts by link, file or
/// clipboard, and manage the installed ones.
struct AlohaPluginInstallView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var store: LXSourceLibraryStore

    private enum ImportMode: String, CaseIterable, Identifiable {
        case text, link, file
        var id: String { rawValue }
        var titleKey: String {
            switch self {
            case .text: return "plugin.mode.text"
            case .link: return "plugin.mode.link"
            case .file: return "plugin.mode.file"
            }
        }
    }

    @State private var importMode = ImportMode.text
    @State private var importText = ""
    @State private var importLink = ""
    @State private var isImporting = false
    @State private var isShowingFileImporter = false
    @State private var statusMessage: String?
    @State private var statusFailed = false
    @State private var pendingDeletion: LXSource?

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
        .alert(L.string("plugin.delete.title"),
               isPresented: Binding(get: { pendingDeletion != nil },
                                    set: { if !$0 { pendingDeletion = nil } })) {
            Button(L.string("plugin.delete"), role: .destructive) {
                if let source = pendingDeletion {
                    Task { await store.remove(source) }
                }
                pendingDeletion = nil
            }
            Button(L.string("plugin.cancel"), role: .cancel) { pendingDeletion = nil }
        } message: {
            if let source = pendingDeletion {
                Text(String(format: L.string("plugin.delete.message"), source.info.name))
            }
        }
    }

    // Coda headerCard (CustomSourcesSection.swift:429-462).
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
                Text("\(store.sources.count)")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    // Coda importCard (CustomSourcesSection.swift:464-549).
    private var importSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L.string("plugin.import.title"))
                        .font(.headline)
                        .foregroundStyle(accent)
                    Spacer()
                    Picker(L.string("plugin.import.mode"), selection: $importMode) {
                        ForEach(ImportMode.allCases) { mode in
                            Text(L.string(mode.titleKey)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    .labelsHidden()
                }
                switch importMode {
                case .text:
                    TextEditor(text: $importText)
                        .font(.footnote.monospaced())
                        .frame(height: 96)
                        .padding(8)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if importText.isEmpty {
                                Text(L.string("plugin.import.textPlaceholder"))
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }
                        }
                case .link:
                    TextField("https://", text: $importLink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                case .file:
                    Text(L.string("plugin.import.fileHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button { runImport() } label: {
                    HStack(spacing: 8) {
                        if isImporting { ProgressView().controlSize(.small) }
                        Text(L.string(isImporting ? "plugin.import.importing" : "plugin.import.button"))
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .disabled(isImporting || !canImport)
                HStack(spacing: 16) {
                    Button { importFromClipboard() } label: {
                        Label(L.string("plugin.import.clipboard"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(isImporting)
                    Button { exportAllToClipboard() } label: {
                        Label(L.string("plugin.export.clipboard"), systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.sources.isEmpty || isImporting)
                    Spacer()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(accent)
                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusFailed
                            ? settingsStore.settings.themeAmber : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            // The importer hangs off this section's content, not
            // the Form (a presenter on a Section is presented by
            // every row at once — the Add Server bug, 1.0.111).
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.item, .data, .javaScript, .plainText],
                allowsMultipleSelection: true
            ) { result in
                importFiles(result)
            }
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    private var canImport: Bool {
        switch importMode {
        case .text: return !importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .link: return !importLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .file: return true
        }
    }

    // Coda listCard (CustomSourcesSection.swift:569-595).
    private var listSection: some View {
        Section {
            if store.sources.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(L.string("plugin.list.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            ForEach(store.sources) { source in
                sourceRow(source)
            }
        } header: {
            HStack {
                Text(L.string("plugin.list.title"))
                Spacer()
                Text(String(format: L.string("plugin.list.enabledCount"),
                            store.sources.filter(\.enabled).count))
                    .textCase(nil)
            }
        } footer: {
            Text(L.string("plugin.footer"))
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    // Coda sourceCard (CustomSourcesSection.swift:596-671),
    // trimmed to name/detail, enable toggle, export, delete.
    private func sourceRow(_ source: LXSource) -> some View {
        Toggle(isOn: Binding(
            get: { source.enabled },
            set: { enabled in Task { await store.setEnabled(source, enabled: enabled) } }
        )) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.info.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                    let detail = sourceDetail(source)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if store.loadFailedIDs.contains(source.id) {
                        Text(L.string("lx.loadFailed"))
                            .font(.caption)
                            .foregroundStyle(settingsStore.settings.themeAmber)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    exportToClipboard(source)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(accent)
                .accessibilityLabel(L.string("plugin.export.one"))
                Button(role: .destructive) {
                    pendingDeletion = source
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L.string("plugin.delete"))
            }
        }
        .accessibilityIdentifier("plugin." + source.id)
    }

    private func sourceDetail(_ source: LXSource) -> String {
        var parts: [String] = []
        if !source.info.version.isEmpty { parts.append(source.info.version) }
        if !source.info.author.isEmpty { parts.append(source.info.author) }
        let platforms = source.platforms.map { L.platformName($0) }.joined(separator: ", ")
        if !platforms.isEmpty { parts.append(platforms) }
        return parts.joined(separator: " · ")
    }

    // MARK: Import / export (Coda CustomSourcesPresentation,
    // CustomSourcesSection.swift:18-151, on the LX store)

    private func runImport() {
        switch importMode {
        case .text:
            let text = importText
            importText = ""
            importPasted(text)
        case .link:
            let link = importLink.trimmingCharacters(in: .whitespacesAndNewlines)
            importLink = ""
            run { try await store.importFromURL(link) }
        case .file:
            isShowingFileImporter = true
        }
    }

    /// Pasted text: an http(s) link imports by link, anything
    /// else is the script itself.
    private func importPasted(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https", url.host != nil,
           !trimmed.contains(where: \.isWhitespace) {
            run { try await store.importFromURL(trimmed) }
        } else {
            run { try await store.importScript(trimmed) }
        }
    }

    private func importFromClipboard() {
        guard !isImporting else { return }
        guard let text = UIPasteboard.general.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showStatus(L.string("plugin.import.clipboardEmpty"), failed: true)
            return
        }
        importPasted(text)
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                showStatus(error.localizedDescription, failed: true)
            }
        case .success(let urls):
            guard !urls.isEmpty, !isImporting else { return }
            // Read under the security scope before going async
            // (Coda `importFiles`, :29-60).
            let files: [(data: Data?, name: String)] = urls.map { url in
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                return (try? Data(contentsOf: url), url.lastPathComponent)
            }
            isImporting = true
            Task {
                defer { isImporting = false }
                var imported = 0
                var failures: [String] = []
                for file in files {
                    do {
                        guard let data = file.data else { throw CocoaError(.fileReadUnknown) }
                        _ = try await store.importFileData(data, fileName: file.name)
                        imported += 1
                    } catch let error as LXImportError {
                        failures.append("\(file.name)：\(L.string(error.localizationKey))")
                    } catch {
                        failures.append("\(file.name)：\(L.string("lx.import.loadFailed"))")
                    }
                }
                if failures.isEmpty {
                    showStatus(String(format: L.string("plugin.import.doneCount"), imported),
                               failed: false)
                } else {
                    showStatus(String(format: L.string("plugin.import.partialCount"),
                                      imported, failures.count)
                               + "\n" + failures.joined(separator: "\n"),
                               failed: true)
                }
            }
        }
    }

    private func exportToClipboard(_ source: LXSource) {
        Task {
            if let script = await store.scriptText(source) {
                UIPasteboard.general.string = script
                showStatus(String(format: L.string("plugin.export.done"), source.info.name),
                           failed: false)
            } else {
                showStatus(L.string("plugin.export.failed"), failed: true)
            }
        }
    }

    private func exportAllToClipboard() {
        Task {
            var parts: [String] = []
            for source in store.sources {
                if let script = await store.scriptText(source) {
                    parts.append("// \(source.info.name)\n" + script)
                }
            }
            guard !parts.isEmpty else {
                showStatus(L.string("plugin.export.failed"), failed: true)
                return
            }
            UIPasteboard.general.string = parts.joined(separator: "\n\n")
            showStatus(String(format: L.string("plugin.export.doneCount"), parts.count),
                       failed: false)
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> LXSource) {
        guard !isImporting else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let added = try await operation()
                showStatus(String(format: L.string("lx.import.added"), added.info.name),
                           failed: false)
            } catch let error as LXImportError {
                showStatus(L.string(error.localizationKey), failed: true)
            } catch {
                showStatus(L.string("lx.import.loadFailed"), failed: true)
            }
        }
    }

    private func showStatus(_ message: String, failed: Bool) {
        statusMessage = message
        statusFailed = failed
    }
}
