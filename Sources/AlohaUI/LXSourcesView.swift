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

/// One LX source's page, whole page against Yingxia
/// `MusicLXSourceDetail` (App/MusicSourcePages.swift:
/// 445-505): header (`MusicSourceHeader` :507-525),
/// Catalogs with qualities, Use / Move to Top / Update /
/// Address, Remove. Address value keeps Jack's dev303
/// rule (@updateUrl, else import origin, else @homepage,
/// else no row) where Yingxia shows origin only
/// (:486-489); update shows whenever an update URL exists.
/// Lossy-first group (:491) omitted — no Aloha mechanism,
/// same gap as recommended channels; nothing faked.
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

    static func byline(_ source: LXSource) -> String {
        [source.info.version.isEmpty ? nil
            : String(format: L.string("lx.version"), source.info.version),
         source.info.author.isEmpty ? nil : source.info.author]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    AlohaMonogramIcon(seed: current.info.name,
                                      label: AlohaSourceLabel(current.info.name),
                                      size: 72,
                                      indigo: settingsStore.settings.themeIndigo,
                                      amber: settingsStore.settings.themeAmber)
                    Text(current.info.name).font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                    let byline = Self.byline(current)
                    if !byline.isEmpty {
                        Text(byline).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !current.info.description.isEmpty {
                        Text(current.info.description).font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .settingsGlassRows(store: settingsStore, glow: true)

            Section {
                ForEach(lxPlatformsInYingxiaOrder(current), id: \.self) { platform in
                    let qualities = LXSourceKey.key(for: platform)
                        .flatMap { current.sources[$0.rawValue] } ?? []
                    SettingsFormLabel(symbol: "music.note.list", tint: .pink,
                                      title: L.platformName(platform),
                                      subtitle: qualities.isEmpty ? nil
                                          : qualities.joined(separator: " · "),
                                      titleColor: .primary)
                }
            } header: {
                Text(L.string("sources.recommended.catalogs"))
            }
            .settingsGlassRows(store: settingsStore, glow: true)

            Section {
                Toggle(isOn: Binding(
                    get: { current.enabled },
                    set: { enabled in Task { await store.setEnabled(current, enabled: enabled) } }
                )) {
                    SettingsFormLabel(symbol: "power", tint: .green,
                                      title: L.string("lx.useThisSource"),
                                      titleColor: .primary)
                }
                if store.sources.first?.id != current.id {
                    Button {
                        Task { await store.moveToTop(current) }
                    } label: {
                        SettingsFormLabel(symbol: "arrow.up.to.line", tint: .indigo,
                                          title: L.string("lx.moveToTop"),
                                          titleColor: .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                if !current.updateURL.isEmpty {
                    Button {
                        Task { await update() }
                    } label: {
                        SettingsFormLabel(symbol: "arrow.clockwise", tint: .blue,
                                          title: updating ? L.string("lx.updating")
                                              : L.string("lx.update"),
                                          titleColor: .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .disabled(updating)
                }
                if !address.isEmpty {
                    SettingsFormLabel(symbol: "link", tint: .gray,
                                      title: L.string("lx.address"),
                                      subtitle: address,
                                      titleColor: .primary)
                        .textSelection(.enabled)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let updateMessage { Text(updateMessage) }
                    if store.loadFailedIDs.contains(current.id) {
                        Text(L.string("lx.loadFailed"))
                    }
                    if let coolingUntil {
                        Text(String(format: L.string("lx.cooling"),
                                    coolingUntil.formatted(date: .omitted, time: .shortened)))
                    }
                }
            }
            .settingsGlassRows(store: settingsStore, glow: true)

            Section {
                Button(role: .destructive) {
                    confirmingRemove = true
                } label: {
                    SettingsFormLabel(symbol: "trash.fill", tint: .red,
                                      title: L.string("lx.removeThisSource"),
                                      titleColor: .red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("music.lx.remove")
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore)
        .navigationTitle(current.info.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(String(format: L.string("lx.removeConfirmQuestion"), current.info.name),
                            isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(L.string("lx.remove"), role: .destructive) {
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

    /// The address row's value: update URL (@updateUrl, else
    /// import origin), else the script's @homepage. Empty
    /// only when the script declares neither and was not
    /// imported from a URL — then there is no address.
    private var address: String {
        current.updateURL.isEmpty ? current.info.homepage : current.updateURL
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

/// Sources › Music › LX Music Sources, whole page against
/// Yingxia `MusicLXSourcesPageContent`
/// (App/MusicSourcePages.swift:347-443): empty state with
/// Add action, else Play Order link, "Asked in This Order"
/// cards (44pt monogram + order badge, name, version ·
/// author byline, catalog tags, switch, context menu,
/// swipe remove), then message + Add Source… opening the
/// add sheet (`MusicSourceAddSheet` :240-335, no auto
/// keyboard — Jack's standing rule overrides Yingxia's
/// focus :327). Update All stays as an Aloha row after
/// Add (Jack: 全部更新 must work; Yingxia's page has no
/// such row, auto-update runs in the store).
struct AlohaLXSourcesPageContent: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    @ObservedObject var store: LXSourceLibraryStore
    @State private var adding = false
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var statusFailed = false

    var body: some View {
        Group {
            if store.sources.isEmpty {
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-music-pink", tint: .pink,
                        title: L.string("lx.empty"),
                        message: L.string("lx.footer109"),
                        action: (L.string("lx.addSource"), { adding = true }))
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            } else {
                Section {
                    AlohaPreservedSettingsLink(id: "lx-play-order") {
                        Form {
                            AlohaPlayOrderSection(
                                settingsStore: settingsStore,
                                subscription: subscription,
                                lxSources: store)
                        }
                        .settingsGlassPage(store: settingsStore)
                        .environment(\.editMode, .constant(.active))
                        .navigationTitle(L.string("sources.playOrder.title"))
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        SettingsFormLabel(
                            symbol: "arrow.up.arrow.down", tint: .indigo,
                            title: L.string("sources.recommended.changeOrder"),
                            titleColor: .primary)
                    }
                    .accessibilityIdentifier("music.playOrder.open")
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    ForEach(Array(store.sources.enumerated()), id: \.element.id) { index, source in
                        card(source, order: index + 1)
                    }
                } header: {
                    Text(L.string("lx.askedOrder"))
                } footer: {
                    if store.sources.count > 1 {
                        Text(L.string("lx.footerOrder109"))
                    }
                }
                .settingsGlassRows(store: settingsStore, glow: true)

                Section {
                    if let statusMessage, !adding {
                        Label(statusMessage,
                              systemImage: statusFailed
                                  ? "exclamationmark.triangle.fill"
                                  : "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(statusFailed
                                ? settingsStore.settings.themeAmber : Color.green)
                    } else if let summary = store.lastCheckResult, summary.failed > 0 {
                        Label(String(format: L.string("lx.updateAll.someFailed"),
                                     summary.updated, summary.failed),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(settingsStore.settings.themeAmber)
                    }
                    Button { adding = true } label: {
                        SettingsFormLabel(symbol: "plus", tint: .pink,
                                          title: L.string("lx.addSource"),
                                          titleColor: .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("music.lx.add")
                    Button {
                        Task { await updateAll() }
                    } label: {
                        SettingsActionLabel(symbol: "arrow.clockwise",
                                            tint: settingsStore.settings.themeAccent,
                                            title: L.string("lx.updateAll"),
                                            busy: isBusy,
                                            titleColor: .primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityIdentifier("music.lx.updateAll")
                } footer: {
                    Text(L.string("lx.footer109"))
                }
                .settingsGlassRows(store: settingsStore, glow: true)
            }
        }
        .sheet(isPresented: $adding) {
            AlohaLXAddSheet(settingsStore: settingsStore, store: store)
        }
    }

    private func card(_ source: LXSource, order: Int) -> some View {
        Toggle(isOn: Binding(
            get: { source.enabled },
            set: { enabled in Task { await store.setEnabled(source, enabled: enabled) } }
        )) {
            AlohaPreservedSettingsLink(id: "lx-\(source.id)", showsChevron: false) {
                AlohaLXSourcePage(settingsStore: settingsStore, store: store,
                                  sourceID: source.id, fallback: source)
            } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        AlohaMonogramIcon(seed: source.info.name,
                                          label: AlohaSourceLabel(source.info.name),
                                          size: 44,
                                          indigo: settingsStore.settings.themeIndigo,
                                          amber: settingsStore.settings.themeAmber)
                        Text("\(order)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Color.pink, in: Circle())
                            .offset(x: 4, y: 4)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(source.info.name).font(.body.weight(.semibold))
                            .foregroundStyle(.primary).lineLimit(1)
                        let line = AlohaLXSourcePage.byline(source)
                        if !line.isEmpty {
                            Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if store.loadFailedIDs.contains(source.id) {
                            Text(L.string("lx.loadFailed"))
                                .font(.caption)
                                .foregroundStyle(settingsStore.settings.themeAmber)
                                .lineLimit(1)
                        }
                        AlohaMusicSourceTags(
                            tags: lxPlatformsInYingxiaOrder(source).map { L.platformName($0) },
                            tint: .pink)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 4)
        .opacity(source.enabled ? 1 : 0.6)
        .contextMenu {
            if store.sources.first?.id != source.id {
                Button {
                    Task { await store.moveToTop(source) }
                } label: {
                    Label(L.string("lx.moveToTop"), menuIcon: "arrow.up.to.line")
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
                Label(L.string("lx.remove"), menuIcon: "trash")
            }
        }
        .swipeActions {
            Button(role: .destructive) {
                Task { await store.remove(source) }
            } label: {
                Label(L.string("lx.remove"), systemImage: "trash")
            }
        }
        .accessibilityAction(named: L.string("lx.moveToTop")) {
            Task { await store.moveToTop(source) }
        }
        .accessibilityIdentifier("music.lx." + source.info.name)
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

    private func updateAll() async {
        isBusy = true
        statusMessage = L.string("lx.updateAll.checking")
        statusFailed = false
        defer { isBusy = false }
        let result = await store.updateAll()
        if result.failed > 0 {
            statusMessage = String(format: L.string("lx.updateAll.someFailed"),
                                   result.updated, result.failed)
            statusFailed = true
        } else if result.updated > 0 {
            statusMessage = String(format: L.string("lx.updateAll.done"),
                                   result.updated, result.upToDate)
            statusFailed = false
        } else {
            statusMessage = L.string("lx.updateAll.upToDate")
            statusFailed = false
        }
    }
}

/// Yingxia platform order QQ, NetEase, Migu, Kuwo
/// (`MusicPlatform.allCases`, MusicLXSources.swift:128);
/// Aloha's `platforms` is LX key order.
func lxPlatformsInYingxiaOrder(_ source: LXSource) -> [MusicPlatform] {
    let order: [MusicPlatform] = [.qq, .netease, .migu, .kuwo]
    return order.filter { source.platforms.contains($0) }
}

/// Yingxia `MusicSourceTags` (App/MusicSourcePages.swift:
/// 181-195): tinted catalog capsules, first four + "+N".
struct AlohaMusicSourceTags: View {
    let tags: [String]
    var tint: Color = .pink
    var body: some View {
        HStack(spacing: 4) {
            ForEach(tags.prefix(4), id: \.self) { tag in
                Text(tag).font(.caption2.weight(.semibold))
                    .foregroundStyle(tint).lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(tint.opacity(0.14), in: Capsule())
            }
            if tags.count > 4 {
                Text("+\(tags.count - 4)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Yingxia `MusicSourceAddSheet` (App/MusicSourcePages
/// .swift:240-335) for LX: address field with paste
/// button, Add, Choose File (multiple files, each imported
/// in turn), error line, Cancel, medium/large detents.
/// No auto keyboard (Jack's standing rule).
struct AlohaLXAddSheet: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var store: LXSourceLibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @StateObject private var filePicker = AlohaFilePicker()
    @State private var isBusy = false
    @State private var message: String?
    @State private var startCount = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "link").foregroundStyle(.secondary)
                        TextField(L.string("lx.addURLPlaceholder"), text: $address)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .onSubmit { Task { await add() } }
                            .accessibilityIdentifier("music.sources.address")
                        if address.isEmpty {
                            PasteButton(payloadType: String.self) { strings in
                                if let text = strings.first {
                                    address = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                            }
                            .labelStyle(.iconOnly).buttonBorderShape(.capsule)
                            .tint(.pink)
                        }
                    }
                } footer: {
                    Text(L.string("lx.addHint"))
                }
                Section {
                    Button {
                        Task { await add() }
                    } label: {
                        HStack {
                            Spacer()
                            if isBusy {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(L.string("lx.add")).fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(isBusy
                        || address.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("music.sources.addAddress")
                }
                Section {
                    Button {
                        // Copying picker, multiple selection
                        // (Yingxia MusicSourcePages.swift:
                        // 325-328; plain fileImporter leaves
                        // script files greyed in LiveContainer).
                        filePicker.present([.item], asCopy: true,
                                           allowsMultipleSelection: true) { result in
                            Task { await addFiles(result) }
                        }
                    } label: {
                        SettingsFormLabel(symbol: "doc.fill", tint: .orange,
                                          title: L.string("lx.chooseFile"),
                                          titleColor: .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityIdentifier("music.sources.addFile")
                }
                if let message {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(settingsStore.settings.themeAmber)
                    }
                }
            }
            .scrollContentBackground(.visible)
            .navigationTitle(L.string("lx.addPageTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("sources.cancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .alohaFilePickerHost(filePicker)
        .onAppear { startCount = store.sources.count }
        .onChange(of: store.sources.count) { _, count in
            if count > startCount { dismiss() }
        }
    }

    private func add() async {
        let url = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await store.importFromURL(url)
            dismiss()
        } catch let error as LXImportError {
            message = L.string(error.localizationKey)
        } catch {
            message = L.string("lx.import.loadFailed")
        }
    }

    private func addFiles(_ result: Result<[URL], Error>) async {
        guard let urls = try? result.get(), !urls.isEmpty, !isBusy else {
            message = L.string("lx.import.loadFailed")
            return
        }
        isBusy = true
        defer { isBusy = false }
        var failure: String?
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                _ = try await store.importFileData(data, fileName: url.lastPathComponent)
            } catch let error as LXImportError {
                failure = "\(url.lastPathComponent): \(L.string(error.localizationKey))"
            } catch {
                failure = "\(url.lastPathComponent): \(L.string("lx.import.loadFailed"))"
            }
        }
        if let failure { message = failure } else { dismiss() }
    }
}
