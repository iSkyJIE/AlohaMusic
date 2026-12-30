import SwiftUI

// MARK: - LX Music sources (Yingxia MusicSourcePages.swift:347-505)
//
// LX lives only on Sources › Music (Yingxia
// MusicOwnSettings.swift:337-376); Music Settings has no LX
// section, only the Music Sources row to the Sources page
// (MusicPlayerViews.swift:1168-1187). Scripts are third-party
// code: only scripts the user explicitly adds ever run, and
// Aloha ships with none, like Yingxia.

/// One LX source's page, whole page against Yingxia
/// `MusicLXSourceDetail` (App/MusicSourcePages.swift:
/// 445-505): header (`MusicSourceHeader` :507-525),
/// Catalogs with qualities, Use / Move to Top / Update /
/// Address, Remove. Address value keeps Jack's dev303
/// rule (@updateUrl, else import origin, else @homepage,
/// else no row) where Yingxia shows origin only
/// (:486-489); update shows whenever an update URL exists.
/// Lossy-first group (:491) after Use/Move/Update/Address,
/// before Remove, as in Yingxia.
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

            AlohaLossyFirst.SourceGroup(id: "lx:" + current.id, store: settingsStore)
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
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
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
                    addSheet(AlohaMusicSourceEmptyState(
                        artwork: "k-music-pink", tint: .pink,
                        title: L.string("lx.empty"),
                        message: L.string("lx.footer109"),
                        action: (L.string("lx.addSource"), { adding = true })))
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
                        .navigationTitle("")
                        .alohaHiddenNavigationBarBackground()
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
                    // Coda CustomSourcesSection.swift:122-129:
                    // below the sources, above the import rows;
                    // only while a source is enabled.
                    if store.sources.contains(where: \.enabled) {
                        Button { store.measureLatencies() } label: {
                            SettingsActionLabel(
                                symbol: "speedometer",
                                tint: settingsStore.settings.themeAccent,
                                title: store.isMeasuringLatency
                                    ? L.string("lx.latency.measuring")
                                    : L.string("lx.latency"),
                                busy: store.isMeasuringLatency,
                                titleColor: .primary)
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isMeasuringLatency)
                        .accessibilityIdentifier("music.lx.latency")
                    }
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
                    addSheet(Button { adding = true } label: {
                        SettingsFormLabel(symbol: "plus", tint: .pink,
                                          title: L.string("lx.addSource"),
                                          titleColor: .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // Whole row tappable incl. blank
                            // (Jack 2026-12-17): .plain button
                            // hit-tests only drawn glyph/text
                            // without a content shape.
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("music.lx.add"))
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
    }

    /// Yingxia `addSheet` (MusicSourcePages.swift:385-393):
    /// the sheet hangs on the one control that opens it — on
    /// a Group in a Form it is copied onto every section, and
    /// with two sheets bound to one switch none opens (the
    /// Add Source… no-response Jack reported 2026-12-17).
    private func addSheet(_ content: some View) -> some View {
        content.sheet(isPresented: $adding) {
            AlohaLXAddSheet(settingsStore: settingsStore, store: store)
        }
    }

    private func card(_ source: LXSource, order: Int) -> some View {
        HStack(spacing: 12) {
            // Chevron before the switch (Jack 2026-12-17):
            // Yingxia's card (App/MusicSourcePages.swift:
            // 403-429) has none; style is Yingxia's settings
            // row chevron (App/SettingsView.swift:1250,
            // footnote semibold tertiary), drawn by
            // AlohaPreservedSettingsLink. Tap opens detail,
            // the switch beside it only toggles.
            AlohaPreservedSettingsLink(id: "lx-\(source.id)") {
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
                        HStack(spacing: 6) {
                            Text(source.info.name).font(.body.weight(.semibold))
                                .foregroundStyle(.primary).lineLimit(1)
                            latency(source)
                        }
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
                        // Coda CustomSourcesSection.swift:296-303:
                        // why the check failed, red, under the row.
                        if case .failed(let message) = store.latencies[source.id] {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            Toggle(isOn: Binding(
                get: { source.enabled },
                set: { enabled in Task { await store.setEnabled(source, enabled: enabled) } }
            )) { EmptyView() }
            .labelsHidden()
            .accessibilityLabel(source.info.name)
        }
        .padding(.vertical, 4)
        .opacity(source.enabled ? 1 : 0.6)
        .contextMenu {
            if source.enabled {
                Button {
                    store.measureLatency(source)
                } label: {
                    Label(L.string("lx.latency"), menuIcon: "speedometer")
                }
            }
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

    /// "320 ms" beside the name, colored by how long a song
    /// would take to start (Coda
    /// CustomSourcesSection.swift:244-273).
    @ViewBuilder
    private func latency(_ source: LXSource) -> some View {
        switch store.latencies[source.id] {
        case .measuring:
            AlohaLoadingMark(size: 14)
                .accessibilityLabel(L.string("lx.latency.measuring"))
        case .measured(let milliseconds):
            Text(verbatim: "\(milliseconds) ms")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Self.latencyColor(milliseconds))
                .fixedSize()
                .accessibilityLabel(String(format: L.string("lx.latency.ms"), milliseconds))
        case .failed:
            Text(L.string("lx.latency.failed"))
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize()
        case nil:
            EmptyView()
        }
    }

    static func latencyColor(_ milliseconds: Int) -> Color {
        switch milliseconds {
        case ..<1000: return .green
        case ..<3000: return .orange
        default: return .red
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
                Group {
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
                            .tint(settingsStore.settings.themeAccent)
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
                                AlohaLoadingMark(size: 18)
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
                .settingsGlassRows(store: settingsStore)
            }
            // Theme canvas + glass rows like every
            // settings page (Jack 2026-12-26); the old
            // form kept the system grouped ground and a
            // pink paste button whatever the theme.
            .settingsGlassPage(store: settingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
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

/// A source's abilities as small tinted capsules on one
/// line (Yingxia `MusicSourceTags`,
/// MusicSourcePages.swift:181-195).
struct AlohaMusicSourceTags: View {
    let tags: [String]
    var tint: Color

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tags.prefix(4), id: \.self) { tag in
                Text(tag)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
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

/// A page with nothing on it yet: its artwork, what it is
/// for (Yingxia `MusicSourceEmptyState`,
/// MusicSourcePages.swift:197-224; hero 72pt,
/// `MusicSourceMetrics.hero` :173-179). The action button
/// shows only where the page has an add of its own (LX);
/// the Play Order fills as sources are added elsewhere.
struct AlohaMusicSourceEmptyState: View {
    let artwork: String
    let tint: Color
    let title: String
    let message: String
    var action: (title: String, run: () -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            GlyphTile(symbol: artwork, tint: tint, size: 72)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                Button(action: action.run) {
                    Label(action.title, systemImage: "plus")
                        .font(.body.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(tint)
                .padding(.top, 4)
                .accessibilityIdentifier("music.sources.emptyAdd")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18).padding(.horizontal, 8)
        // Whole empty-state card tappable incl. blank
        // (Jack 2026-12-17), same action as the capsule.
        .contentShape(Rectangle())
        .onTapGesture { action?.run() }
    }
}
