import SwiftUI

// MARK: - 音乐库 (Coda LibraryView, Jack 2026-12-12)
//
// Port of Coda 0.1.6 (575e364) library page:
// `Features/Pages/LibraryView.swift:1-139` (page shell,
// account header + sections, refresh),
// `Features/Pages/LibraryAccountHeader.swift:1-306`
// (avatar stack, platform line, name/login, shortcut
// capsules/circles), `Features/Shared/
// AggregateLibrarySections.swift:1-656` (playlist controls,
// merged grid / by-platform shelves, reorder sheet, create,
// long-press rename/delete/unsubscribe, failures, saved
// albums shelf). Aloha frame/theme instead of Coda chrome;
// data is the installed platform plugins' library@1 /
// mutations@1 (same calls Coda makes,
// ScriptPlatform+Capabilities.swift:119,146-147,500-541).
// Gaps: no artwork backdrop / cover-flow, cloud is a song
// list (no upload), collections shortcut opens Aloha
// favorites, play-ranking shortcut omitted (no Aloha page),
// settings gear omitted (Aloha settings is its own tab).

extension AlohaScriptPlatform {
    /// `userPlaylists()` (ScriptPlatform+Capabilities:119).
    func userPlaylists() async throws -> [AlohaPluginPlaylist] {
        AlohaPluginModels.playlists(
            try await call("library@1", "getUserPlaylists"), provider: provider)
    }
    /// `likedAlbums()` (:146-147).
    func userAlbums() async throws -> [AlohaPluginAlbum] {
        guard has("library@1", "getUserAlbums") else { return [] }
        return AlohaPluginModels.albums(
            try await call("library@1", "getUserAlbums"), provider: provider)
    }
    /// `cloudTracks()` (:772): items[].song.
    func cloudSongs() async throws -> [AlohaPluginSong] {
        let value = try await call("coda.cloud@1", "getCloudTracks")
        return AlohaPluginModels.items(value["items"] ?? value).compactMap {
            AlohaPluginModels.song($0["song"] ?? $0, provider: provider)
        }
    }
}

/// LibraryPlaylistOrder (AggregateLibrarySections:16-36).
private enum AlohaLibraryOrder {
    static let key = "aloha.libraryPlaylistOrder"
    static func apply(_ stored: String, to entries: [AlohaLibraryEntry]) -> [AlohaLibraryEntry] {
        let ids = stored.split(separator: "\n").map(String.init)
        guard !ids.isEmpty else { return entries }
        let rank = Dictionary(ids.enumerated().map { ($1, $0) },
                              uniquingKeysWith: { first, _ in first })
        return entries.filter { rank[$0.id] == nil }
            + entries.filter { rank[$0.id] != nil }.sorted { rank[$0.id]! < rank[$1.id]! }
    }
}

/// LibraryPlaylistLayout (:39-61).
private enum AlohaLibraryLayout: String, CaseIterable, Identifiable {
    case merged, byPlatform
    var id: String { rawValue }
    var title: String {
        self == .merged ? L.string("coda.library.merged") : L.string("coda.library.byPlatform")
    }
    var symbol: String { self == .merged ? "square.grid.2x2" : "rectangle.grid.1x2" }
}

private struct AlohaLibraryEntry: Identifiable, Hashable {
    let playlist: AlohaPluginPlaylist
    let platform: AlohaScriptPlatform
    var id: String { platform.provider + ":" + playlist.id }
    /// Hashable by identity alone (navigationDestination item):
    /// the platform is a class, so equality/hash use `id`.
    static func == (lhs: AlohaLibraryEntry, rhs: AlohaLibraryEntry) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    var isLiked: Bool {
        playlist.title.contains("喜欢") || playlist.data[AlohaPluginModels.likedKey]?.bool == true
    }
    var isOwn: Bool { playlist.isOwned == true }
}

@MainActor
private final class AlohaLibraryModel: ObservableObject {
    @Published var playlists: [String: [AlohaPluginPlaylist]] = [:]
    @Published var albums: [(album: AlohaPluginAlbum, platform: AlohaScriptPlatform)] = []
    @Published var errors: [String: String] = [:]
    @Published var loading: Set<String> = []

    func load(platforms: [AlohaScriptPlatform], force: Bool = false) async {
        let targets = platforms.filter { $0.isSignedIn && $0.has("library@1", "getUserPlaylists") }
        for platform in targets where force || playlists[platform.provider] == nil {
            loading.insert(platform.provider)
            do {
                playlists[platform.provider] = try await platform.userPlaylists()
                errors[platform.provider] = nil
            } catch { errors[platform.provider] = error.localizedDescription }
            loading.remove(platform.provider)
        }
        var collected: [(AlohaPluginAlbum, AlohaScriptPlatform)] = []
        for platform in platforms where platform.isSignedIn {
            if let albums = try? await platform.userAlbums() {
                collected += albums.map { ($0, platform) }
            }
        }
        albums = collected
    }
}

struct AlohaLibraryView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// Observed directly (not only through the view model) so a
    /// colour-theme change recolours this page at once, like the
    /// settings pages that observe the store themselves.
    @ObservedObject private var settingsStore: PluginSettingsStore

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    private var accent: Color { settingsStore.settings.themeAccent }
    private var panel: Color { settingsStore.settings.themePanel }
    @ObservedObject private var manager = AlohaPluginManager.shared
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @StateObject private var model = AlohaLibraryModel()
    @AppStorage(AlohaLibraryOrder.key) private var storedOrder = ""
    @AppStorage("aloha.libraryPlaylistLayout") private var layout = AlohaLibraryLayout.merged
    @State private var reordering = false
    @State private var renaming: AlohaLibraryEntry?
    @State private var renameText = ""
    @State private var removing: AlohaLibraryEntry?
    @State private var creatingFor: AlohaScriptPlatform?
    @State private var newName = ""
    @State private var cloudPage: AlohaSongsPageRequest?
    @State private var coverFlowEntry: AlohaLibraryEntry?
    @State private var actionError: String?

    private var platforms: [AlohaScriptPlatform] { manager.browsingPlatforms }
    private var signedIn: [AlohaScriptPlatform] { platforms.filter(\.isSignedIn) }
    private var hasCloud: Bool {
        signedIn.contains { $0.descriptor.supports("cloud") }
    }

    /// defaultEntries (AggregateLibrarySections:269-282):
    /// liked first, then created, then saved.
    private var entries: [AlohaLibraryEntry] {
        let all = signedIn.flatMap { platform in
            (model.playlists[platform.provider] ?? []).map {
                AlohaLibraryEntry(playlist: $0, platform: platform)
            }
        }
        func rank(_ entry: AlohaLibraryEntry) -> Int {
            entry.isLiked ? 0 : (entry.isOwn ? 1 : 2)
        }
        let ranked = (0...2).flatMap { value in all.filter { rank($0) == value } }
        return AlohaLibraryOrder.apply(storedOrder, to: ranked)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                accountHeader
                if !signedIn.isEmpty { playlistSection }
                if !model.albums.isEmpty { albumSection }
                if signedIn.isEmpty {
                    Text(L.string("coda.noContent"))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle(L.string("coda.library"))
        .navigationBarTitleDisplayMode(.large)
        .alohaPlayerInset(player: viewModel.player)
        .refreshable { await model.load(platforms: platforms, force: true) }
        .task(id: platforms.map(\.provider).joined(separator: "|")) {
            await model.load(platforms: platforms)
        }
        .navigationDestination(item: $cloudPage) { request in
            AlohaPluginSongsView(request: request, viewModel: viewModel)
        }
        .navigationDestination(item: $coverFlowEntry) { entry in
            AlohaPluginPlaylistView(playlist: entry.playlist, platform: entry.platform,
                                   viewModel: viewModel)
        }
        .alohaPhoneCoverFlow(
            title: L.string("coda.library"),
            items: entries.map { entry in
                AlohaCoverFlowItem(
                    id: entry.id, coverURL: entry.playlist.coverURL,
                    title: entry.playlist.title,
                    subtitle: "\(entry.platform.descriptor.name) · \(entry.playlist.trackCount)")
            },
            isLoading: false,
            accent: accent,
            onPlay: { if entries.indices.contains($0) { play(entries[$0]) } },
            onOpen: { if entries.indices.contains($0) { coverFlowEntry = entries[$0] } })
        .alert(L.string("coda.library.actionFailed"), isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button(L.string("coda.ok"), role: .cancel) {}
        } message: { Text(actionError ?? "") }
    }

    // MARK: Account header (LibraryAccountHeader:44-306)

    private var accountHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            avatarStack
            VStack(alignment: .leading, spacing: 0) {
                platformLine.frame(height: 16)
                Spacer(minLength: 2)
                nameLine
                Spacer(minLength: 2)
                shortcuts
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 100)
    }

    private var avatarStack: some View {
        let shown = Array(signedIn.prefix(3))
        return ZStack(alignment: .leading) {
            if shown.isEmpty {
                placeholder.frame(width: 100, height: 100).clipShape(Circle())
            }
            ForEach(Array(shown.enumerated()), id: \.element.provider) { depth, platform in
                Group {
                    if let avatar = platform.sessionProfile?.avatarURL,
                       let url = URL(string: avatar) {
                        CachedCoverImage(url: url) { $0.resizable().scaledToFill() }
                            placeholder: { placeholder }
                    } else { placeholder }
                }
                .frame(width: 100, height: 100)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(panel, lineWidth: depth == 0 ? 0 : 2))
                .scaleEffect(1 - CGFloat(depth) * 0.12, anchor: .trailing)
                .offset(x: CGFloat(depth) * 14)
                .opacity(depth == 0 ? 1 : 0.75 - Double(depth) * 0.15)
                .zIndex(Double(shown.count - depth))
            }
        }
        .frame(width: 100 + CGFloat(max(shown.count - 1, 0)) * 14, height: 100, alignment: .leading)
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(panel.opacity(0.5))
            Image(systemName: "person.fill").font(.system(size: 40)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var platformLine: some View {
        if signedIn.count > 1 {
            HStack(spacing: 6) {
                ForEach(signedIn, id: \.provider) { platform in
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 16)
                }
            }
        } else if let platform = signedIn.first {
            HStack(spacing: 6) {
                AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                  shortName: platform.descriptor.shortName,
                                  name: platform.descriptor.name, size: 16)
                Text(platform.descriptor.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "music.note").font(.system(size: 13, weight: .medium))
                Text(verbatim: "Aloha").font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var nameLine: some View {
        if let first = signedIn.first {
            Text(first.sessionProfile?.nickname ?? first.descriptor.name)
                .font(.system(size: 22, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
        } else {
            NavigationLink {
                AlohaAccountsView(settingsStore: viewModel.settingsStore)
            } label: {
                Text(L.string("coda.library.login"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(accent)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .buttonStyle(.plain)
        }
    }

    // Glass per Coda LibraryAccountHeader:140-141,209,243-249:
    // push shortcuts static glass, only the in-place menu is
    // interactive; no tint wash (it flattened the glass) —
    // icons/text stay primary like Coda; accent is not sprayed.
    private var shortcuts: some View {
        GlassGroup(spacing: 8) {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                cloudCapsule
                capsuleLink(L.string("coda.library.recents"), "clock") {
                    HistoryAllView(viewModel: viewModel)
                }
                capsuleLink(L.string("coda.library.downloads"), "arrow.down") {
                    MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                                       player: viewModel.player, viewModel: viewModel)
                }
                capsuleLink(L.string("coda.library.collections"), "star") {
                    LikedSongsView(viewModel: viewModel)
                }
                capsuleLink(L.string("coda.listeningReport"), "chart.pie") {
                    AlohaListeningReportView(viewModel: viewModel)
                }
            }
            .fixedSize()
            HStack(spacing: 0) {
                cloudCircle
                Spacer(minLength: 8)
                circleLink("clock", L.string("coda.library.recents")) {
                    HistoryAllView(viewModel: viewModel)
                }
                Spacer(minLength: 8)
                circleLink("arrow.down", L.string("coda.library.downloads")) {
                    MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                                       player: viewModel.player, viewModel: viewModel)
                }
                Spacer(minLength: 8)
                Menu {
                    NavigationLink { LikedSongsView(viewModel: viewModel) } label: {
                        Label(L.string("coda.library.collections"), systemImage: "star")
                    }
                    NavigationLink { AlohaListeningReportView(viewModel: viewModel) } label: {
                        Label(L.string("coda.listeningReport"), systemImage: "chart.pie")
                    }
                } label: { shortcutCircle("ellipsis", interactive: true) }
                .accessibilityLabel(L.string("coda.library.moreActions"))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        }
    }

    private func capsule(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassSurface(.regular, in: Capsule())
        .contentShape(Capsule())
    }

    private func shortcutCircle(_ icon: String, interactive: Bool = false) -> some View {
        Image(systemName: icon)
            .font(.system(size: 20, weight: .semibold))
            .frame(width: 48, height: 48)
            .glassSurface(interactive ? .regular.interactive() : .regular, in: Circle())
            .contentShape(Circle())
    }

    private func capsuleLink<Destination: View>(
        _ title: String, _ icon: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink { destination() } label: { capsule(title, icon) }
    }

    private func circleLink<Destination: View>(
        _ icon: String, _ label: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink { destination() } label: { shortcutCircle(icon) }
            .accessibilityLabel(label)
    }

    private var cloudCapsule: some View {
        Button { openCloud() } label: { capsule(L.string("coda.library.cloud"), "icloud") }
            .disabled(!hasCloud).opacity(hasCloud ? 1 : 0.4)
    }

    private var cloudCircle: some View {
        Button { openCloud() } label: { shortcutCircle("icloud") }
            .disabled(!hasCloud).opacity(hasCloud ? 1 : 0.4)
            .accessibilityLabel(L.string("coda.library.cloud"))
    }

    private func openCloud() {
        guard let platform = signedIn.first(where: { $0.descriptor.supports("cloud") }) else { return }
        Task {
            do {
                let songs = try await platform.cloudSongs()
                AlohaPluginSongRegistry.shared.remember(songs)
                cloudPage = AlohaSongsPageRequest(
                    title: L.string("coda.library.cloud"), platform: platform, songs: songs)
            } catch { actionError = error.localizedDescription }
        }
    }

    // MARK: Playlists (AggregateLibrarySections:117-560)

    private var creatable: [AlohaScriptPlatform] {
        signedIn.filter { $0.descriptor.supports("playlistCreation") }
    }

    private var playlistSection: some View {
        let entries = entries
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Menu {
                    Picker(L.string("coda.library.display"), selection: $layout) {
                        ForEach(AlohaLibraryLayout.allCases) { option in
                            Label(option.title, systemImage: option.symbol).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Button { reordering = true } label: {
                        Label(L.string("coda.library.reorder"), systemImage: "arrow.up.arrow.down")
                    }
                    .disabled(entries.count < 2)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                        Text(L.string("coda.library.sort"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14).frame(height: 36)
                    .glassSurface(.regular.interactive(), in: Capsule())
                    .contentShape(Capsule())
                }
                Text(String(format: L.string("coda.library.playlistCount"), entries.count))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 0)
                if !creatable.isEmpty {
                    Menu {
                        Section(L.string("coda.library.create")) {
                            ForEach(creatable, id: \.provider) { platform in
                                Button(platform.descriptor.name) {
                                    newName = ""
                                    creatingFor = platform
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .glassSurface(.regular.interactive(), in: Circle())
                            .contentShape(Circle())
                    }
                    .accessibilityLabel(L.string("coda.library.create"))
                }
            }
            if layout == .byPlatform {
                ForEach(signedIn, id: \.provider) { platform in
                    platformShelf(platform, entries.filter { $0.platform === platform })
                }
            } else if entries.isEmpty {
                emptyPlaylists
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 16)],
                          alignment: .leading, spacing: 24) {
                    ForEach(entries) { entry in playlistCard(entry, width: nil) }
                }
                failures
            }
        }
        .alert(L.string("coda.library.rename"), isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L.string("coda.library.playlistName"), text: $renameText)
            Button(L.string("coda.save")) { if let entry = renaming { rename(entry) } }
            Button(L.string("coda.cancel"), role: .cancel) {}
        }
        .confirmationDialog(removing.map { removalTitle($0) } ?? "", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing) { entry in
            Button(entry.isOwn ? L.string("coda.library.delete")
                   : L.string("coda.library.unsubscribe"), role: .destructive) { remove(entry) }
            Button(L.string("coda.cancel"), role: .cancel) {}
        } message: { entry in
            Text(String(format: L.string(entry.isOwn ? "coda.library.deleteMessage"
                                         : "coda.library.unsubscribeMessage"),
                        entry.playlist.title, entry.platform.descriptor.name))
        }
        .alert(L.string("coda.library.create"), isPresented: Binding(
            get: { creatingFor != nil }, set: { if !$0 { creatingFor = nil } })) {
            TextField(L.string("coda.library.playlistName"), text: $newName)
            Button(L.string("coda.library.createAction")) {
                if let platform = creatingFor { create(on: platform) }
            }
            Button(L.string("coda.cancel"), role: .cancel) { newName = "" }
        } message: { Text(creatingFor?.descriptor.name ?? "") }
        .sheet(isPresented: $reordering) {
            reorderSheet(entries)
        }
    }

    @ViewBuilder
    private var emptyPlaylists: some View {
        Group {
            if !model.loading.isEmpty {
                ProgressView()
            } else if signedIn.contains(where: { model.errors[$0.provider] != nil }) {
                EmptyView()
            } else {
                Text(L.string("coda.noPlaylists"))
            }
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 120)
    }

    private var failures: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(signedIn.filter { model.errors[$0.provider] != nil }, id: \.provider) { platform in
                HStack(spacing: 8) {
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 16)
                    Text(model.errors[platform.provider] ?? "").lineLimit(2).foregroundStyle(.secondary)
                    Button(L.string("coda.retry")) {
                        Task { await model.load(platforms: platforms, force: true) }
                    }
                }
                .font(.subheadline)
            }
        }
    }

    private func platformShelf(_ platform: AlohaScriptPlatform,
                               _ entries: [AlohaLibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                platformPage(platform, entries)
            } label: {
                HStack(spacing: 8) {
                    AlohaPlatformMark(provider: platform.provider, glyph: platform.descriptor.glyph,
                                      shortName: platform.descriptor.shortName,
                                      name: platform.descriptor.name, size: 20)
                    Text(platform.descriptor.name).font(.title2.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                    Text("\(entries.count)").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if entries.isEmpty {
                Group {
                    if model.loading.contains(platform.provider) {
                        ProgressView()
                    } else if let error = model.errors[platform.provider] {
                        HStack(spacing: 8) {
                            Text(error).lineLimit(2)
                            Button(L.string("coda.retry")) {
                                Task { await model.load(platforms: platforms, force: true) }
                            }
                        }
                    } else {
                        Text(L.string("coda.noPlaylists"))
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(entries) { entry in playlistCard(entry, width: 178) }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
    }

    private func platformPage(_ platform: AlohaScriptPlatform,
                              _ entries: [AlohaLibraryEntry]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if entries.isEmpty {
                    Text(L.string("coda.noPlaylists")).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 16)],
                              alignment: .leading, spacing: 24) {
                        ForEach(entries) { entry in playlistCard(entry, width: nil) }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle(platform.descriptor.name)
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
    }

    private func playlistCard(_ entry: AlohaLibraryEntry, width: CGFloat?) -> some View {
        NavigationLink {
            AlohaPluginPlaylistView(playlist: entry.playlist, platform: entry.platform,
                                    viewModel: viewModel)
        } label: {
            AlohaPluginPlaylistCard(
                playlist: entry.playlist, width: width, badgePlatform: entry.platform,
                showsPlayCount: false)
                .overlay(alignment: .topTrailing) {
                    if entry.playlist.trackCount > 0 {
                        Text(String(format: L.string("coda.library.trackBadge"),
                                    entry.playlist.trackCount))
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: Capsule())
                            .padding(8)
                    }
                }
        }
        .buttonStyle(.plain)
        .contextMenu { playlistMenu(entry) }
    }

    @ViewBuilder
    private func playlistMenu(_ entry: AlohaLibraryEntry) -> some View {
        Button { play(entry) } label: {
            Label(L.string("coda.library.play"), systemImage: "play")
        }
        NavigationLink {
            AlohaPluginPlaylistView(playlist: entry.playlist, platform: entry.platform,
                                    viewModel: viewModel)
        } label: {
            Label(L.string("coda.library.open"), systemImage: "music.note.list")
        }
        if canRename(entry) || canDelete(entry) || canUnsubscribe(entry) { Divider() }
        if canRename(entry) {
            Button {
                renameText = entry.playlist.title
                renaming = entry
            } label: { Label(L.string("coda.library.renameAction"), systemImage: "pencil") }
        }
        if canDelete(entry) {
            Button(role: .destructive) { removing = entry } label: {
                Label(L.string("coda.library.delete"), systemImage: "trash")
            }
        } else if canUnsubscribe(entry) {
            Button(role: .destructive) { removing = entry } label: {
                Label(L.string("coda.library.unsubscribe"), systemImage: "star.slash")
            }
        }
    }

    private func canRename(_ entry: AlohaLibraryEntry) -> Bool {
        entry.isOwn && !entry.isLiked && entry.platform.descriptor.renamesPlaylists
    }
    private func canDelete(_ entry: AlohaLibraryEntry) -> Bool {
        entry.isOwn && !entry.isLiked && entry.platform.descriptor.supports("playlistDeletion")
    }
    private func canUnsubscribe(_ entry: AlohaLibraryEntry) -> Bool {
        !entry.isOwn && entry.platform.descriptor.supports("playlistSubscriptions")
    }
    private func removalTitle(_ entry: AlohaLibraryEntry) -> String {
        L.string(entry.isOwn ? "coda.library.deleteTitle" : "coda.library.unsubscribeTitle")
    }

    private func play(_ entry: AlohaLibraryEntry) {
        Task {
            do {
                let songs = try await entry.platform.playlistSongs(entry.playlist)
                alohaPlayPluginSongs(songs, at: 0, title: entry.playlist.title, viewModel: viewModel)
            } catch { actionError = error.localizedDescription }
        }
    }

    private func rename(_ entry: AlohaLibraryEntry) {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != entry.playlist.title else { return }
        Task {
            do {
                _ = try await entry.platform.call(
                    "mutations@1", "renamePlaylist",
                    AlohaPluginModels.json(entry.playlist), .string(name))
                await model.load(platforms: platforms, force: true)
            } catch { actionError = error.localizedDescription }
        }
    }

    private func remove(_ entry: AlohaLibraryEntry) {
        Task {
            do {
                if entry.isOwn {
                    _ = try await entry.platform.call(
                        "mutations@1", "deletePlaylist", AlohaPluginModels.json(entry.playlist))
                } else {
                    _ = try await entry.platform.call(
                        "mutations@1", "subscribePlaylist",
                        AlohaPluginModels.json(entry.playlist), .bool(false))
                }
                await model.load(platforms: platforms, force: true)
            } catch { actionError = error.localizedDescription }
        }
    }

    private func create(on platform: AlohaScriptPlatform) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        newName = ""
        guard !name.isEmpty else { return }
        Task {
            do {
                _ = try await platform.call(
                    "mutations@1", "createPlaylist", .string(name), .bool(false))
                await model.load(platforms: platforms, force: true)
            } catch { actionError = error.localizedDescription }
        }
    }

    // MARK: Reorder (AggregateLibrarySections:576-656)

    private func reorderSheet(_ entries: [AlohaLibraryEntry]) -> some View {
        AlohaLibraryReorderSheet(entries: entries, showsPlatform: signedIn.count > 1,
                                 accent: accent, settings: settingsStore.settings) { ordered in
            storedOrder = ordered.map { $0.map(\.id).joined(separator: "\n") } ?? ""
        }
    }

    // MARK: Albums (AggregateLibrarySections:539-560)

    private var albumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink { albumPage } label: {
                HStack(spacing: 5) {
                    Text(L.string("coda.library.savedAlbums")).font(.title2.weight(.semibold))
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                    Text("\(model.albums.count)").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(model.albums.prefix(24).enumerated()), id: \.offset) { _, item in
                        NavigationLink {
                            AlohaPluginAlbumView(album: item.album, platform: item.platform,
                                                 viewModel: viewModel)
                        } label: {
                            albumCard(item.album, platform: item.platform, width: 178)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private var albumPage: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 16)],
                      alignment: .leading, spacing: 24) {
                ForEach(Array(model.albums.enumerated()), id: \.offset) { _, item in
                    NavigationLink {
                        AlohaPluginAlbumView(album: item.album, platform: item.platform,
                                             viewModel: viewModel)
                    } label: {
                        albumCard(item.album, platform: item.platform, width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .navigationTitle(L.string("coda.library.savedAlbums"))
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
    }

    private func albumCard(_ album: AlohaPluginAlbum, platform: AlohaScriptPlatform,
                           width: CGFloat?) -> some View {
        let playlist = AlohaPluginPlaylist(
            id: album.id, title: album.title, coverURL: album.coverURL,
            trackCount: album.trackCount ?? 0, ownerID: nil, isOwned: nil,
            isSubscribed: nil, data: [:], provider: platform.provider)
        return AlohaPluginPlaylistCard(playlist: playlist, subtitle: album.artistName,
                                       width: width, badgePlatform: platform)
    }
}

private struct AlohaLibraryReorderSheet: View {
    let showsPlatform: Bool
    let accent: Color
    let settings: PluginSettings
    let onSave: ([AlohaLibraryEntry]?) -> Void
    @State private var entries: [AlohaLibraryEntry]
    @Environment(\.dismiss) private var dismiss

    init(entries: [AlohaLibraryEntry], showsPlatform: Bool, accent: Color,
         settings: PluginSettings,
         onSave: @escaping ([AlohaLibraryEntry]?) -> Void) {
        self.showsPlatform = showsPlatform
        self.accent = accent
        self.settings = settings
        self.onSave = onSave
        _entries = State(initialValue: entries)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(entries) { entry in
                        HStack(spacing: 12) {
                            Group {
                                if let cover = entry.playlist.coverURL {
                                    CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                                        placeholder: { Color.secondary.opacity(0.15) }
                                } else { Color.secondary.opacity(0.15) }
                            }
                            .frame(width: 44, height: 44).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.playlist.title).font(.body).lineLimit(1)
                                Text(showsPlatform
                                     ? "\(entry.platform.descriptor.name) · \(String(format: L.string("coda.songCount"), entry.playlist.trackCount))"
                                     : String(format: L.string("coda.songCount"), entry.playlist.trackCount))
                                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .onMove { entries.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text(L.string("coda.library.reorderFooter"))
                }
                Section {
                    Button(L.string("coda.library.resetOrder")) {
                        onSave(nil)
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { ThemeBackdrop(settings: settings) }
            .tint(accent)
            .environment(\.editMode, .constant(.active))
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(L.string("coda.library.reorderTitle"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("coda.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("coda.done")) {
                        onSave(entries)
                        dismiss()
                    }
                }
            }
        }
    }
}
