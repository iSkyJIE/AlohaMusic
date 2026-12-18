import SwiftUI

// MARK: - Play Order page (Yingxia `MusicSearchOrderView`)
//
// 来源与账号 › 音乐 › 播放顺序: every source that can be
// asked for another song's audio, each on its own and
// movable anywhere among the others (Yingxia 1.8.55
// `App/MusicSearchOrderView.swift:4-9`). In Aloha those
// are each LX Music source, each platform plugin that also
// answers foreign songs, and the 官方源 foreign plugin as
// one entry — its six channels are asked inside the plugin
// and are never split out here (Jack 2026-12-14). Servers,
// local music and extensions only play their own songs, so
// they aren't listed (Yingxia :9); a plugin that only plays
// its own songs (YouTube) is left out for the same reason.
// Each spider source marked music is a row of its own
// (Yingxia `MusicSearchOrderView.swift:4-9`); switched off
// it is no longer asked for other songs, its own still
// play (Yingxia `ownSongsOnly`, `MusicResolution.swift:424-425`).
//
// Nothing is saved until a row moves, so the recommended
// order — the order `PlayerViewModel.resolver(for:)`
// already builds (LX, then plugins) — is what the page
// shows and what playback uses until then (Yingxia :8).
// The saved order takes effect through
// `MusicPlayOrder.arrangedOrder` at the resolver seam;
// see that function's integration note.

/// "Use Even If Lossy" (Yingxia `MusicLossyFirst`,
/// App/MusicSearchOrderView.swift:96-148), per source: under
/// Lossless First, a complete lossy stream from a marked
/// source plays at its place in the play order, before
/// lossless ones from sources below it. Off for every source
/// by default. Ids are Aloha provider ids (`lx:<id>`,
/// `plugin:<source>`, `channel:<id>`).
@MainActor enum AlohaLossyFirst {
    static func binding(_ id: String, store: PluginSettingsStore) -> Binding<Bool> {
        Binding(get: { store.settings.isLossyFirst(id) },
                set: { store.setLossyFirst(id, on: $0) })
    }

    /// The item in a source's context menu (Play Order, the
    /// recommended channels list; Yingxia :112-119).
    struct MenuItem: View {
        let id: String
        let store: PluginSettingsStore
        var body: some View {
            Toggle(isOn: AlohaLossyFirst.binding(id, store: store)) {
                Label(L.string("sources.lossyFirst.title"), menuIcon: "pin")
            }
        }
    }

    /// The switch on a source's own page (Yingxia :121-139):
    /// its own group, footer explaining the rule. The caller
    /// applies the page's glass rows like its other sections.
    struct SourceGroup: View {
        let id: String
        let store: PluginSettingsStore
        var body: some View {
            Section {
                Toggle(isOn: AlohaLossyFirst.binding(id, store: store)) {
                    SettingsFormLabel(symbol: "pin.fill", tint: .purple,
                                      title: L.string("sources.lossyFirst.title"),
                                      titleColor: .primary)
                }
                .accessibilityIdentifier("music.source.lossyFirst")
            } footer: {
                Text(L.string("sources.lossyFirst.footer"))
            }
        }
    }

    /// The mark after a marked source's name (Yingxia
    /// :141-148).
    struct Pin: View {
        var body: some View {
            Image(systemName: "pin.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.purple)
                .accessibilityLabel(L.string("sources.lossyFirst.title"))
        }
    }
}

/// One row of the Play Order list.
struct AlohaPlayOrderEntry: Identifiable {
    var provider: String
    var name: String
    /// The kind tag (Yingxia `MusicAudioSources.kind`,
    /// MusicSearchOrderView.swift:72).
    var kindTag: String
    /// The catalogs it plays (Yingxia :63-73).
    var platforms: [MusicPlatform]
    /// A channel that stays silent until its key is entered
    /// (Yingxia :75-79).
    var needsKey = false
    var id: String { provider }
}

/// The Play Order model (Yingxia `MusicSearchOrderModel`,
/// MusicSearchOrderView.swift:10-92), over Aloha's stores.
@MainActor
final class AlohaPlayOrderModel: ObservableObject {
    @Published private(set) var entries: [AlohaPlayOrderEntry] = []
    @Published private(set) var custom = false

    private let settingsStore: PluginSettingsStore
    private let subscription: CloudMusicSubscription
    private let lxSources: LXSourceLibraryStore?

    init(
        settingsStore: PluginSettingsStore,
        subscription: CloudMusicSubscription,
        lxSources: LXSourceLibraryStore?
    ) {
        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
    }

    private var languageCode: String {
        AppLanguage.resolvedLanguage()
    }

    /// The sources there are now, in recommended order:
    /// LX sources in library order, then platform plugins
    /// that answer foreign songs, then foreign plugins —
    /// the listable half of the resolver's extra order.
    private func recommendedEntries() -> [AlohaPlayOrderEntry] {
        var result: [AlohaPlayOrderEntry] = []
        for source in lxSources?.sources ?? [] {
            result.append(AlohaPlayOrderEntry(
                provider: "lx:" + source.id,
                name: source.info.name,
                kindTag: L.string("sources.playOrder.kind.lx"),
                platforms: [MusicPlatform.qq, .netease, .kuwo, .migu]
                    .filter(source.platforms.contains)))
        }
        let manager = AlohaPluginManager.shared
        let browsing = Set(manager.browsingPlatforms.map(\.provider))
        for entry in manager.enabledSources {
            guard let platform = manager.platform(forSource: entry.source.id),
                  platform.has("playback.audio@1", "getAudioSource"),
                  browsing.contains(platform.provider),
                  platform.provider != "youtube",
                  platform.has("search@1", "searchSongs")
            else { continue }
            result.append(AlohaPlayOrderEntry(
                provider: "plugin:" + platform.provider,
                name: platform.descriptor.name,
                kindTag: L.string("sources.playOrder.kind.plugin"),
                platforms: [.qq, .netease, .kuwo, .migu]))
        }
        for entry in manager.foreignStreamSources {
            let official = entry.source.id == "aloha-original"
            let played = Set(subscription.displayListing.channels.flatMap(\.platforms))
            result.append(AlohaPlayOrderEntry(
                provider: "plugin:" + entry.source.id,
                name: official
                    ? L.string("sources.official")
                    : entry.source.name.localized,
                kindTag: official
                    ? L.string("sources.playOrder.kind.official")
                    : L.string("sources.playOrder.kind.plugin"),
                platforms: official
                    ? MusicPlatform.allCases.filter { played.contains($0) }
                    : [.qq, .netease, .kuwo, .migu],
                needsKey: official && needsOfficialKey))
        }
        for spider in MusicSpiderRegistry.shared.all {
            result.append(AlohaPlayOrderEntry(
                provider: spider.providerID,
                name: spider.name,
                kindTag: L.string("sources.playOrder.kind.spider"),
                platforms: [.spider]))
        }
        return result
    }

    /// Yingxia `needsKey` (:76-79): a listed channel wants
    /// a key the listener hasn't entered.
    private var needsOfficialKey: Bool {
        subscription.displayListing.channels.contains { channel in
            channel.keyLabel(languageCode: languageCode) != nil
                && (settingsStore.settings.channelKeys[channel.id] ?? "").isEmpty
                && !(channel.id == "hyw" && !settingsStore.settings.hywKey.isEmpty)
        }
    }

    /// Load the merged order (Yingxia :34-38): the saved
    /// order over the sources there are now.
    func load() {
        let recommended = recommendedEntries()
        let order = MusicPlayOrder.merged(
            MusicPlayOrder.saved(),
            recommended: recommended.map(\.provider))
        let byProvider = Dictionary(
            recommended.map { ($0.provider, $0) },
            uniquingKeysWith: { first, _ in first })
        entries = order.compactMap { byProvider[$0] }
        custom = MusicPlayOrder.isCustom()
            && order != recommended.map(\.provider)
    }

    /// A drag (Yingxia :42-53): save the whole order and
    /// keep the LX library in the same order of its sources.
    func move(_ offsets: IndexSet, _ destination: Int) {
        let moved = MusicPlayOrder.moved(
            entries.map(\.provider), from: offsets, to: destination)
        MusicPlayOrder.save(moved)
        if let lxSources {
            let ids = MusicPlayOrder.lxOrder(moved)
            Task { await lxSources.arrange(ids) }
        }
        load()
    }

    /// Back to the recommended order (Yingxia :55-58).
    func reset() {
        MusicPlayOrder.reset()
        load()
    }

    /// The row's quiet line: kind, then catalogs
    /// (Yingxia :62-73).
    func tags(_ entry: AlohaPlayOrderEntry) -> [String] {
        [entry.kindTag] + entry.platforms.map { L.platformName($0) }
    }

    /// The row's switch — the same switch as the source's
    /// own page (Yingxia :81-91): an LX source's enabled
    /// flag, a foreign plugin's account-card use switch,
    /// and for a platform plugin the resolver's disabled
    /// set (`settings.disabledChannels`, which the resolver
    /// filters candidates by provider).
    func isOn(_ entry: AlohaPlayOrderEntry) -> Binding<Bool> {
        if entry.provider.hasPrefix("lx:"),
           let lxSources,
           let source = lxSources.sources.first(
               where: { "lx:" + $0.id == entry.provider }) {
            return Binding(
                get: { [weak lxSources] in
                    lxSources?.sources.first { $0.id == source.id }?.enabled ?? false
                },
                set: { [weak lxSources] on in
                    guard let lxSources,
                          let current = lxSources.sources.first(
                              where: { $0.id == source.id })
                    else { return }
                    Task { await lxSources.setEnabled(current, enabled: on) }
                })
        }
        if entry.provider.hasPrefix("plugin:") {
            let sourceID = String(entry.provider.dropFirst("plugin:".count))
            let foreign = AlohaPluginManager.shared.foreignStreamSources
                .contains { $0.source.id == sourceID }
            if foreign {
                return Binding(
                    get: {
                        AlohaAggregateMode.shared.isUsingGuest(sourceID, noAuth: true)
                    },
                    set: { on in
                        AlohaAggregateMode.shared.setUsingGuest([sourceID], on: on)
                    })
            }
        }
        return Binding(
            get: { [weak self] in
                self?.settingsStore.isChannelEnabled(entry.provider) ?? true
            },
            set: { [weak self] on in
                self?.settingsStore.setChannel(entry.provider, enabled: on)
            })
    }
}

/// 来源与账号 › 音乐 › 播放顺序 (Yingxia
/// `MusicPlayOrderSections`, MusicSearchOrderView.swift:
/// 303-313, inside `MusicSourcesPage`'s edit-mode list,
/// MusicOwnSettings.swift:339-347). The destination in
/// SettingsView supplies the Form, glass page and title.
struct AlohaPlayOrderSection: View {
    let settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore?
    @StateObject private var model: AlohaPlayOrderModel
    @State private var drops = 0
    @ObservedObject private var aggregate = AlohaAggregateMode.shared
    @ObservedObject private var pluginManager = AlohaPluginManager.shared

    init(
        settingsStore: PluginSettingsStore,
        subscription: CloudMusicSubscription,
        lxSources: LXSourceLibraryStore?
    ) {
        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
        _model = StateObject(wrappedValue: AlohaPlayOrderModel(
            settingsStore: settingsStore,
            subscription: subscription,
            lxSources: lxSources))
    }


    var body: some View {
        Group {
            if model.entries.isEmpty {
                // No Yingxia empty state exists for this page
                // (its channels are always there); the shape
                // is the spider page's empty state
                // (MusicSourcePages.swift:199-224).
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-sort-indigo",
                        tint: .indigo,
                        title: L.string("sources.playOrder.emptyTitle"),
                        message: L.string("sources.playOrder.emptyNote"))
                }
                .settingsGlassRows(store: settingsStore)
            } else {
                Section {
                    ForEach(model.entries) { entry in
                        let index = model.entries.firstIndex(of: entry) ?? 0
                        AlohaPlayOrderRow(
                            entry: entry,
                            tags: model.tags(entry),
                            isOn: model.isOn(entry),
                            pinned: settingsStore.settings.isLossyFirst(entry.provider),
                            indigo: settingsStore.settings.themeIndigo,
                            amber: settingsStore.settings.themeAmber)
                            .accessibilityIdentifier(
                                "music.searchOrder." + entry.provider)
                            .contextMenu {
                                AlohaLossyFirst.MenuItem(id: entry.provider, store: settingsStore)
                                AlohaPlayOrderMoves(
                                    model: model, index: index,
                                    count: model.entries.count)
                            }
                            .deleteDisabled(true)
                            // One-glance rows (~56pt), as in
                            // Apple's own reorderable lists
                            // (Yingxia :183-186).
                            .listRowInsets(EdgeInsets(
                                top: 7, leading: 20, bottom: 7, trailing: 20))
                    }
                    .onMove { offsets, destination in
                        withAnimation(.smooth(duration: 0.3)) {
                            model.move(offsets, destination)
                        }
                        drops += 1
                    }
                } header: {
                    Text(L.string("sources.playOrder.sectionTitle"))
                } footer: {
                    // Yingxia :308-309: dragFooter + ownSongsNote.
                    Text(L.string("sources.playOrder.footer")
                        + " " + L.string("sources.playOrder.ownSongsNote"))
                }
                .settingsGlassRows(store: settingsStore)
                .sensoryFeedback(.impact(weight: .light), trigger: drops)
                if model.custom {
                    // Yingxia :198-206.
                    Section {
                        Button(L.string("sources.playOrder.reset")) {
                            withAnimation(.smooth(duration: 0.3)) { model.reset() }
                        }
                        .accessibilityIdentifier("music.searchOrder.reset")
                    }
                    .settingsGlassRows(store: settingsStore)
                }
            }
        }
        .onAppear { model.load() }
        .onChange(of: lxSources?.sources.map(\.id)) { model.load() }
        .onChange(of: aggregate.guestOffProviders) { model.load() }
        .onChange(of: pluginManager.enabledSources.map(\.source.id)) { model.load() }
    }
}

extension AlohaPlayOrderEntry: Equatable {
    static func == (lhs: AlohaPlayOrderEntry, rhs: AlohaPlayOrderEntry) -> Bool {
        lhs.provider == rhs.provider
    }
}

/// One source in the Play Order list (Yingxia
/// `MusicOrderRow`, MusicSearchOrderView.swift:210-254):
/// 32pt tile, one-line name over one quiet line of tags,
/// the switch, then the system's grab handle (the list is
/// in edit mode). No tap target: Yingxia's `open` is
/// optional there and Aloha's rows have no single page to
/// open for every kind.
struct AlohaPlayOrderRow: View {
    let entry: AlohaPlayOrderEntry
    let tags: [String]
    let isOn: Binding<Bool>
    /// Marked "Use Even If Lossy": a small pin after the
    /// name (Yingxia MusicSearchOrderView.swift:174,245).
    var pinned = false
    /// Yingxia `Brand.indigo` / `Brand.amber` for the
    /// monogram tile's tints (App/SitesView.swift:1442-1446).
    let indigo: Color
    let amber: Color

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                // Yingxia MusicSearchOrderView.swift:241.
                AlohaMonogramIcon(seed: entry.name,
                                  label: AlohaSourceLabel(entry.name),
                                  size: 32, indigo: indigo, amber: amber)
                    .saturation(0.78)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(entry.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if pinned { AlohaLossyFirst.Pin() }
                    }
                    AlohaPlayOrderTags(tags: tags, needsKey: entry.needsKey)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(isOn.wrappedValue ? 1 : 0.5)
            Toggle(entry.name, isOn: isOn)
                .labelsHidden()
                .fixedSize()
        }
        .frame(minHeight: 44)
    }
}

/// The row's quiet line: small grey capsules on one line,
/// the rest folding into "+2" (Yingxia `MusicOrderTags`,
/// MusicSearchOrderView.swift:256-290).
struct AlohaPlayOrderTags: View {
    let tags: [String]
    var needsKey = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(tags, more: 0)
            if tags.count > 1 { line(Array(tags.prefix(1)), more: tags.count - 1) }
            if needsKey {
                capsule(L.string("sources.playOrder.needsKey"), symbol: "key.fill")
            } else {
                line(Array(tags.prefix(1)), more: 0)
            }
        }
    }

    private func line(_ shown: [String], more: Int) -> some View {
        HStack(spacing: 4) {
            if needsKey {
                capsule(L.string("sources.playOrder.needsKey"), symbol: "key.fill")
            }
            ForEach(shown, id: \.self) { capsule($0) }
            if more > 0 { capsule("+\(more)") }
        }
    }

    private func capsule(_ text: String, symbol: String? = nil) -> some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text).lineLimit(1)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Color.primary.opacity(0.07), in: Capsule())
    }
}

/// Move to Top, Up, Down and to Bottom, for a row's
/// context menu (Yingxia `MusicSearchOrderMoves`,
/// MusicSearchOrderView.swift:341-359).
struct AlohaPlayOrderMoves: View {
    let model: AlohaPlayOrderModel
    let index: Int
    let count: Int

    var body: some View {
        if index > 0 {
            Button { move(0) } label: {
                Label(L.string("sources.playOrder.moveToTop"),
                      menuIcon: "arrow.up.to.line")
            }
            Button { move(index - 1) } label: {
                Label(L.string("sources.playOrder.moveUp"), menuIcon: "arrow.up")
            }
        }
        if index < count - 1 {
            Button { move(index + 2) } label: {
                Label(L.string("sources.playOrder.moveDown"), menuIcon: "arrow.down")
            }
            Button { move(count) } label: {
                Label(L.string("sources.playOrder.moveToBottom"),
                      menuIcon: "arrow.down.to.line")
            }
        }
    }

    private func move(_ destination: Int) {
        withAnimation(.smooth(duration: 0.3)) { model.move([index], destination) }
    }
}

/// Yingxia `SourceLabel` (App/DiscoveryView.swift:2506-2527):
/// source names often pack a leading emoji and box-drawing
/// separators; split them into a symbol and readable parts.
struct AlohaSourceLabel {
    var symbol: String?
    var title: String
    /// The name's segments; the first is the source's own
    /// name, the rest are taglines.
    var parts: [String]
    var text: String { [symbol, title].compactMap { $0 }.joined(separator: " ") }
    init(_ name: String) {
        var text = Substring(name.trimmingCharacters(in: .whitespaces))
        if let first = text.first, first.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) {
            symbol = String(first)
            text = text.dropFirst()
        }
        let parts = text.split(whereSeparator: { character in
            "|｜丨¦·・".contains(character)
                || character.unicodeScalars.allSatisfy { (0x2500...0x257F).contains($0.value) } // box drawing
        })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        self.parts = parts.isEmpty ? [name] : parts
        title = self.parts.joined(separator: " · ")
    }
}

/// Yingxia `MonogramIcon` (App/SitesView.swift:1436-1471):
/// the emoji a name starts with (or its first character) on
/// a tile whose colour is derived from the name, so
/// neighbours differ. `Brand.indigo`/`Brand.amber` arrive
/// as the theme's decor colours; `Brand.rose` is fixed
/// (App/GlassKit.swift:632-646).
struct AlohaMonogramIcon: View {
    let seed: String
    let label: AlohaSourceLabel
    var size: CGFloat
    let indigo: Color
    let amber: Color
    private var tints: [Color] {
        [
            indigo, amber, Color(red: 0.95, green: 0.38, blue: 0.42),
            Color(red: 0.30, green: 0.66, blue: 0.60), Color(red: 0.42, green: 0.56, blue: 0.92),
            Color(red: 0.62, green: 0.48, blue: 0.88), Color(red: 0.52, green: 0.72, blue: 0.38),
        ]
    }
    /// The tile's colour for `seed`.
    private var tint: Color {
        // A stable hash: `hashValue` changes every launch.
        tints[seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % tints.count]
    }
    var body: some View {
        let tint = tint
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        Group {
            if let symbol = label.symbol {
                Text(symbol).font(.system(size: size * 0.5))
            } else {
                Text(String(label.parts[0].prefix(1)).uppercased()).font(.system(size: size * 0.44, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size, alignment: .center)
        .background(LinearGradient(colors: [tint, tint.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
        // A soft gloss on the top half, as on an app icon.
        .overlay { shape.fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .center)) }
        .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
