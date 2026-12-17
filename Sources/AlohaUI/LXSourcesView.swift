import SwiftUI
import UniformTypeIdentifiers

// MARK: - LX sources section (Yingxia `MusicLXSourcesSection`, adapted)
//
// Lives inside the settings page: one row per imported LX source
// script (toggle + name + version/platforms + delete), a
// long-press menu (move to top / update from origin / delete),
// and two ways to add a source — paste a URL, or pick a `.js`
// file. (1.0.47: the paste-script sheet is deleted — Yingxia
// `MusicLXSourcesSection` adds by address or file only,
// `MusicPlayerViews.swift:913-1005`.)
//
// Scripts are third-party code: the footer says so, and only
// scripts the user explicitly adds here ever run (see
// `JSCSourceRuntime`). Nothing here ships with a source — the
// plugin starts with zero, like Yingxia.

struct LXSourcesSection: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var store: LXSourceLibraryStore
    @State private var urlText = ""
    @State private var isShowingFileImporter = false
    @State private var isBusy = false
    @State private var statusMessage: String?
    /// Whether the status message is a failure (Yingxia shows
    /// it amber, `MusicPlayerViews.swift:966-968`).
    @State private var statusFailed = false

    var body: some View {
        Section {
            ForEach(store.sources) { source in
                sourceRow(source)
            }
            // Yingxia `MusicLXSourcesSection` (`MusicPlayerViews.swift:959-968`): the address
            // field, the file button and the status message live in the same section as the
            // list, not in a section of their own.
            HStack {
                TextField(L.string("lx.addURLPlaceholder"), text: $urlText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onSubmit {
                        Task { await addFromURL() }
                    }
                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Button(L.string("lx.add")) {
                        Task { await addFromURL() }
                    }
                    .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            // The importer hangs off this one row: a Form spreads
            // a Section's modifiers over every row in it, so a
            // presenter on the Section is presented by every row
            // at once and dismisses itself (the Add Server bug,
            // 1.0.111; Yingxia `MusicOwnSettings.swift:110-116`,
            // HEAD 903fe33).
            Button(L.string("lx.addFromFile109")) {
                isShowingFileImporter = true
            }
            .disabled(isBusy)
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.javaScript, .plainText, .data],
                allowsMultipleSelection: false
            ) { result in
                Task { await addFromFile(result) }
            }
            Button(L.string("lx.updateAll")) {
                Task { await updateAll() }
            }
            .disabled(isBusy)
            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    // Yingxia `Brand.amber`: the standard amber
                    // (1.0/0.76/0.30, `ThemeRegions.standardDecor[3]`)
                    // for a failed message.
                    .foregroundStyle(statusFailed ? settingsStore.settings.themeAmber : .secondary)
            } else if let summary = store.lastCheckResult, summary.failed > 0 {
                // The background startup check found failures: keep
                // them visible here until the user runs an update.
                Text(String(format: L.string("lx.updateAll.someFailed"), summary.updated, summary.failed))
                    .font(.caption)
                    .foregroundStyle(settingsStore.settings.themeAmber)
            }
        } header: {
            Text(L.string("lx.title109"))
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.string("lx.footer109"))
                if store.sources.count > 1 {
                    Text(L.string("lx.footerOrder109"))
                }
            }
        }
        .settingsGlassRows(store: settingsStore, glow: true)
    }

    // MARK: Rows

    private func sourceRow(_ source: LXSource) -> some View {
        // Yingxia `MusicLXSourcesSection` (`MusicPlayerViews.swift:933-945`): the trash sits
        // inside the switch's label, after the switch, so the switches line up with the
        // channels'; name unstyled, detail `.caption` secondary. No author line — Yingxia's
        // detail is version + platforms only.
        Toggle(isOn: Binding(
            get: { source.enabled },
            set: { enabled in Task { await store.setEnabled(source, enabled: enabled) } }
        )) {
            HStack {
                // Yingxia card (MusicSourcePages.swift:405-427):
                // the name area is a link to the source's own
                // page (address/update live there), the switch
                // stays on the row.
                AlohaPreservedSettingsLink(id: "lx-\(source.id)", showsChevron: false) {
                    AlohaLXSourcePage(settingsStore: settingsStore, store: store,
                                      sourceID: source.id, fallback: source)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.info.name)
                        Text(sourceDetail(source))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if store.loadFailedIDs.contains(source.id) {
                            Text(L.string("lx.loadFailed"))
                                .font(.caption)
                                .foregroundStyle(settingsStore.settings.themeAmber)
                        }
                    }
                    .contentShape(Rectangle())
                }
                Spacer(minLength: 8)
                Button(role: .destructive) {
                    Task { await store.remove(source) }
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L.string("lx.delete"))
            }
        }
        // Switch tint: the theme accent from the settings form
        // (Jack 2026-12-11; Yingxia's own is iOS green).
                // Yingxia `MusicLXSourcesSection`
        // (`MusicPlayerViews.swift:961-962`): VoiceOver actions
        // for remove and move-to-top.
        .accessibilityAction(named: L.string("lx.delete")) {
            Task { await store.remove(source) }
        }
        .accessibilityAction(named: L.string("lx.moveToTop")) {
            Task { await store.moveToTop(source) }
        }
        .contextMenu {
            // "Move to Top" only when this is not already the
            // first source (Yingxia `MusicPlayerViews.swift:949-951`).
            if store.sources.first?.id != source.id {
                Button {
                    Task { await store.moveToTop(source) }
                } label: {
                    Label(L.string("lx.moveToTop"), menuIcon: "pin")
                }
            }
            if !source.updateURL.isEmpty {
                Button {
                    Task { await update(source) }
                } label: {
                    Label(L.string("lx.update"), menuIcon: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                Task { await store.remove(source) }
            } label: {
                Label(L.string("lx.delete"), menuIcon: "trash")
            }
        }
    }

    /// "1.2.3 · QQ音乐, 咪咕音乐, 酷我音乐" (Yingxia
    /// `MusicLXSourcesModel.detail`, `MusicPlayerViews.swift:872-874`): version plus the
    /// platforms, each part dropped when empty. No "not loaded" — Yingxia has none.
    /// The last-update time is appended when the source was ever
    /// updated (Jack's requirement 1.0.63 — Yingxia's detail is
    /// version + platforms only).
    private func sourceDetail(_ source: LXSource) -> String {
        var parts: [String] = []
        if !source.info.version.isEmpty {
            parts.append(source.info.version)
        }
        let platforms = source.platforms.map { L.platformName($0) }.joined(separator: ", ")
        if !platforms.isEmpty {
            parts.append(platforms)
        }
        if let updatedAt = source.updatedAt {
            parts.append(String(format: L.string("lx.lastUpdated"),
                                 DateFormatter.localizedString(from: updatedAt, dateStyle: .short, timeStyle: .short)))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Add flows

    private func addFromURL() async {
        let url = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let added = try await store.importFromURL(url)
            statusMessage = String(format: L.string("lx.import.added"), added.info.name)
            statusFailed = false
            urlText = ""
        } catch let error as LXImportError {
            statusMessage = L.string(error.localizationKey)
            statusFailed = true
        } catch {
            statusMessage = L.string("lx.import.loadFailed")
            statusFailed = true
        }
    }

    private func addFromFile(_ result: Result<[URL], Error>) async {
        guard let url = try? result.get().first else {
            statusMessage = L.string("lx.import.loadFailed")
            statusFailed = true
            return
        }
        guard url.startAccessingSecurityScopedResource() else {
            statusMessage = L.string("lx.import.loadFailed")
            statusFailed = true
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        isBusy = true
        defer { isBusy = false }
        do {
            let data = try Data(contentsOf: url)
            let added = try await store.importFileData(data, fileName: url.lastPathComponent)
            statusMessage = String(format: L.string("lx.import.added"), added.info.name)
            statusFailed = false
        } catch let error as LXImportError {
            statusMessage = L.string(error.localizationKey)
            statusFailed = true
        } catch {
            statusMessage = L.string("lx.import.loadFailed")
            statusFailed = true
        }
    }

    private func update(_ source: LXSource) async {
        isBusy = true
        defer { isBusy = false }
        do {
            let changed = try await store.update(source)
            statusMessage = changed
                ? String(format: L.string("lx.update.done"), source.info.name)
                : String(format: L.string("lx.update.unchanged"), source.info.name)
            statusFailed = false
        } catch let error as LXImportError {
            statusMessage = L.string(error.localizationKey)
            statusFailed = true
        } catch {
            statusMessage = L.string("lx.import.loadFailed")
            statusFailed = true
        }
    }

    /// "Update All": check every source with an update address
    /// and report the counts in the status line (failures amber,
    /// like a single failed update).
    private func updateAll() async {
        isBusy = true
        statusMessage = L.string("lx.updateAll.checking")
        statusFailed = false
        defer { isBusy = false }
        let result = await store.updateAll()
        if result.failed > 0 {
            statusMessage = String(format: L.string("lx.updateAll.someFailed"), result.updated, result.failed)
            statusFailed = true
        } else if result.updated > 0 {
            statusMessage = String(format: L.string("lx.updateAll.done"), result.updated, result.upToDate)
            statusFailed = false
        } else {
            statusMessage = L.string("lx.updateAll.upToDate")
            statusFailed = false
        }
    }
}

/// Yingxia `LXSourcePage` (App/SettingsView.swift:420-509):
/// one source's own page — use toggle + detail/cooldown
/// footer, address + update, remove with confirmation +
/// note footer. Title is the source name. The address is
/// the source's update URL (its script's @updateUrl, else
/// the URL it was imported from), so a file-imported
/// source shows its 网址 too (Jack 2026-12-17: file imports
/// showed no address — Yingxia `LXSourcePage`,
/// SettingsView.swift:483-495, shows the section only
/// with an origin, and a file import has none); with no
/// update URL the script's @homepage stands in, and the
/// update button only shows when an update URL exists.
struct AlohaLXSourcePage: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var store: LXSourceLibraryStore
    let sourceID: String
    let fallback: LXSource
    @Environment(\.dismiss) private var dismiss
    @State private var updating = false
    @State private var updateMessage: String?
    @State private var confirmingRemove = false
    @State private var coolingUntil: Date?

    private var current: LXSource {
        store.sources.first { $0.id == sourceID } ?? fallback
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { current.enabled },
                    set: { enabled in Task { await store.setEnabled(current, enabled: enabled) } }
                )) {
                    SettingsFormLabel(symbol: "music.note",
                                      tint: current.enabled ? settingsStore.settings.themeAccent : .gray,
                                      title: L.string("lx.useThisSource"),
                                      titleColor: .primary)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if !detail.isEmpty { Text(detail) }
                    if let coolingUntil {
                        Text(String(format: L.string("lx.cooling"),
                                    coolingUntil.formatted(date: .omitted, time: .shortened)))
                    }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)

            if !address.isEmpty {
                Section {
                    LabeledContent {
                        Text(address)
                            .lineLimit(3)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                    } label: {
                        SettingsFormLabel(symbol: "link", tint: settingsStore.settings.themeAccent,
                                          title: L.string("lx.address"),
                                          titleColor: .primary)
                    }
                    if !current.updateURL.isEmpty {
                        Button {
                            Task { await update() }
                        } label: {
                            SettingsActionLabel(symbol: "arrow.clockwise", tint: settingsStore.settings.themeAccent,
                                                title: L.string("lx.updateSource"),
                                                busy: updating,
                                                titleColor: .primary)
                        }
                        .disabled(updating)
                    }
                } footer: {
                    if let updateMessage { Text(updateMessage) }
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }

            Section {
                Button(role: .destructive) {
                    confirmingRemove = true
                } label: {
                    SettingsFormLabel(symbol: "trash", tint: .red,
                                      title: L.string("lx.removeThisSource"),
                                      titleColor: .red)
                }
            } footer: {
                Text(L.string("lx.footer109"))
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(current.info.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(String(format: L.string("lx.removeConfirm"), current.info.name),
                            isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(L.string("lx.delete"), role: .destructive) {
                Task {
                    await store.remove(current)
                    dismiss()
                }
            }
        }
        .task {
            coolingUntil = store.health?.coolingUntil(prefix: "lx:\(sourceID)|")
        }
    }

    /// The 网址 row's value: update URL (@updateUrl, else
    /// import origin), else the script's @homepage. Empty
    /// only when the script declares neither and was not
    /// imported from a URL — then there is no address to
    /// show.
    private var address: String {
        current.updateURL.isEmpty ? current.info.homepage : current.updateURL
    }

    /// Yingxia detail (MusicPlayerViews.swift:1001-1003):
    /// version · platforms, empty parts dropped.
    private var detail: String {
        var parts: [String] = []
        if !current.info.version.isEmpty { parts.append(current.info.version) }
        let platforms = current.platforms.map { L.platformName($0) }.joined(separator: ", ")
        if !platforms.isEmpty { parts.append(platforms) }
        return parts.joined(separator: " · ")
    }

    private func update() async {
        updating = true
        defer { updating = false }
        do {
            let changed = try await store.update(current)
            updateMessage = String(format: L.string(changed ? "lx.update.done" : "lx.update.unchanged"),
                                   current.info.name)
        } catch {
            updateMessage = L.string("lx.update.failed")
        }
    }
}
