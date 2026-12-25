import SwiftUI

// MARK: - Liked artists (1.0.107)
//
// Yingxia `App/MusicLikedArtistsView.swift` (HEAD 1e1ac37, #5389):
// Like on an artist's page keeps them in Liked Artists on the home
// page, newest first, one tap from their songs. Yingxia syncs them
// over iCloud as liked songs do; this plugin has no iCloud sync
// (liked songs/collections are a local file), so they stay on the
// device — stated, not substituted.
//
// Adaptations, stated: Yingxia reads `Store.favorites`; here the
// liked set is `AlohaViewModel.favorites` and toggles go through
// the view model like song/collection likes. `Brand.rose` is the
// fixed favorites rose the home glyphs already use
// (`AlohaHomeView.favoritesRose`, Yingxia `App/GlassKit.swift:613`).
// `RouteLink` + `glassRow()` is a plain-button `NavigationLink`,
// as the other home/liked rows do it. The home link row itself is
// built in `AlohaHomeView` with the other link rows
// (`MusicLikedArtistsLink`, Yingxia `:31-51`: `music.mic` on a
// rose-gradient squircle, title, count, chevron). `MusicArtwork`
// (circular, `music.mic` placeholder) is an `AsyncImage` circle
// with the same placeholder symbol. `ContentText.display` has no
// counterpart in the plugin (script conversion of names is not
// ported), so the name shows as stored.

// Merge (Jack 2026-12-22, batch C): this page is now the one
// artists page — local liked artists (Yingxia, above) and every
// signed-in platform's followed artists (Coda CollectionsView
// artists wall, Features/Pages/CollectionsView.swift:195-205,
// 237-255; cross-platform merge AggregateCollections.swift:
// 20-56,64-69; side-by-side load :103-114) on the same page,
// deduped by MusicLikedArtist.key (Yingxia identity,
// MusicLikedLibrary.swift id/key). Local rows keep the Yingxia
// row (48pt circle, heart to unlike); a platform hit opens that
// platform's artist page (Coda openDestination(.artist),
// CollectionsView.swift:241) and the context menu offers each
// platform version (versionMenu, :257-264) plus unlike when the
// artist is also liked locally. Platform marks 14pt under the
// name follow PlatformMarkRow (CollectionsView.swift:244).
// Gaps, stated: no platform unfollow from this row (Coda's wall
// has none either; unfollow stays on the artist page), and a
// platform that does not serve getFollowedArtists or is signed
// out contributes nothing — no invented data.

/// The favorites rose (Yingxia `Brand.rose`,
/// `App/GlassKit.swift:613`), fixed across themes — the same value
/// `AlohaHomeView.favoritesRose` uses for the home glyphs.

/// Like or Unlike on an artist's page, beside Play and Shuffle
/// (Yingxia `MusicArtistLikeButton`,
/// `App/MusicLikedArtistsView.swift:8-28`).
struct MusicArtistLikeButton: View {
    @ObservedObject var viewModel: AlohaViewModel
    let name: String
    /// Their picture from the catalog, kept for Liked Artists.
    var artwork: URL?

    var body: some View {
        let on = viewModel.isLikedSync(artist: name)
        Button {
            Task { await viewModel.toggleLike(artist: MusicLikedArtist(name: name, artwork: artwork)) }
        } label: {
            Label(L.string(on ? "favorites.unlike" : "favorites.like"), systemImage: on ? "heart.fill" : "heart")
                .labelStyle(.iconOnly)
                .foregroundStyle(on ? AnyShapeStyle(viewModel.settingsStore.settings.themeAccent) : AnyShapeStyle(.primary))
                .contentTransition(.symbolEffect(.replace))
        }
        .help(L.string(on ? "favorites.unlike" : "favorites.like"))
        .accessibilityLabel(on ? String(format: L.string("favorites.removeArtist"), name)
                               : String(format: L.string("favorites.addArtist"), name))
        .accessibilityIdentifier("music.artist.like")
    }
}

/// One artist on the merged page: liked locally, followed on
/// one or more platforms, or both.
private struct MergedLikedArtist: Identifiable {
    var local: MusicLikedArtist?
    var hits: [(artist: AlohaPluginArtist, platform: AlohaScriptPlatform)] = []
    var id: String {
        if local != nil { return "local:" + MusicLikedArtist.key(name) }
        if let hit = hits.first { return hit.platform.provider + ":" + hit.artist.id }
        return MusicLikedArtist.key(name)
    }
    var name: String { hits.first?.artist.name ?? local?.name ?? "" }
    var artwork: URL? {
        hits.first(where: { $0.artist.coverURL != nil })?.artist.coverURL ?? local?.artwork
    }
}

/// The artists liked from their pages, newest first, merged
/// with every signed-in platform's followed artists (see the
/// merge note at the top). Each opens their songs; Unlike from
/// the row's heart or menu when liked locally. (Yingxia
/// `MusicLikedArtistsView`, `App/MusicLikedArtistsView.swift:53-85`,
/// iOS branch: ScrollView + LazyVStack, spacing
/// `MusicLayout.rowSpacing` = 2, `pageContainer` padding, theme
/// canvas, player inset — as `LikedSongsView` lays out.)
struct MusicLikedArtistsView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var manager = AlohaPluginManager.shared
    @State private var platformArtists: [String: [AlohaPluginArtist]] = [:]
    @State private var failures: [(platform: AlohaScriptPlatform, message: String)] = []
    @State private var loadingPlatforms = false
    @State private var loadedOnce = false

    static var title: String { L.string("home.likedArtists") }

    private var platforms: [AlohaScriptPlatform] {
        manager.browsingPlatforms.filter {
            $0.isSignedIn && $0.has("library@1", "getFollowedArtists")
        }
    }

    /// Local newest-first first (Yingxia), then platform-only
    /// artists in platform order; a namesake on several
    /// platforms is one row with every hit (Coda merge,
    /// AggregateCollections.swift:20-56 — rank side-by-side
    /// across platforms, a platform's second namesake stays
    /// its own row).
    private var merged: [MergedLikedArtist] {
        var rows: [MergedLikedArtist] = viewModel.favorites.artists.map {
            MergedLikedArtist(local: $0)
        }
        var indexByKey: [String: Int] = [:]
        for (index, row) in rows.enumerated() { indexByKey[row.id] = index }
        let sources = platforms.map { platform in
            (platformArtists[platform.provider] ?? []).map { ($0, platform) }
        }
        var seen: Set<String> = []
        for rank in 0..<(sources.map(\.count).max() ?? 0) {
            for source in sources where rank < source.count {
                let (artist, platform) = source[rank]
                guard seen.insert(platform.provider + ":" + artist.id).inserted else { continue }
                let key = MusicLikedArtist.key(artist.name)
                if let index = indexByKey[key],
                   !rows[index].hits.contains(where: { $0.platform.provider == platform.provider }) {
                    rows[index].hits.append((artist, platform))
                } else {
                    // A platform's second namesake (or a new
                    // artist) is its own row; only the first
                    // row for a key takes later platforms.
                    if indexByKey[key] == nil { indexByKey[key] = rows.count }
                    rows.append(MergedLikedArtist(local: nil, hits: [(artist, platform)]))
                }
            }
        }
        return rows
    }

    var body: some View {
        let artists = merged
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if artists.isEmpty {
                    if loadingPlatforms || !loadedOnce {
                        // Never flash the empty state before the
                        // platforms answer (Coda isLoading,
                        // CollectionsView.swift:72-74).
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 300)
                    } else if failures.isEmpty {
                        emptyState(symbol: "music.mic", title: L.string("favorites.noArtists"),
                                   message: L.string("favorites.noArtistsMessage"),
                                   settings: viewModel.settingsStore.settings)
                    }
                }
                ForEach(artists) { MusicLikedArtistRow(entry: $0, viewModel: viewModel) }
                failureRows
            }
            // Yingxia `pageContainer` (`GlassKit.swift:735-740`):
            // 16pt on all sides, content capped at 1240pt wide.
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .navigationTitle(Self.title)
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // Yingxia `musicPlayerInset`: this page carries its own
        // strip inset, as the other liked pages do.
        .alohaPlayerInset(player: viewModel.player, contentGap: 16)
        .refreshable { await load(force: true) }
        .task(id: platforms.map { "\($0.provider):\($0.activeUserID)" }.joined(separator: "|")) {
            await load()
        }
    }

    /// failures (Coda CollectionsView.swift:266-278): mark,
    /// message, retry that platform only. Auth-required says
    /// so verbatim, else the generic hint (AggregateCollections
    /// .swift:160-164).
    @ViewBuilder
    private var failureRows: some View {
        ForEach(failures, id: \.platform.provider) { failure in
            HStack(spacing: 8) {
                AlohaPlatformMark(provider: failure.platform.provider,
                                  glyph: failure.platform.descriptor.glyph,
                                  shortName: failure.platform.descriptor.shortName,
                                  name: failure.platform.descriptor.name, size: 20)
                    .foregroundStyle(.secondary)
                Text(failure.message).lineLimit(2).foregroundStyle(.secondary)
                Button(L.string("coda.retry")) {
                    Task { await load(only: failure.platform) }
                }
            }
            .font(.subheadline)
            .padding(.vertical, 8)
        }
    }

    /// Platforms side by side so a slow one never holds back
    /// the rest (AggregateCollections.swift:103-114).
    private func load(force: Bool = false, only: AlohaScriptPlatform? = nil) async {
        await viewModel.reloadFavorites()
        let targets = only.map { [$0] } ?? platforms
        guard force || only != nil || !loadedOnce else { return }
        loadingPlatforms = true
        defer { loadingPlatforms = false; loadedOnce = true }
        await withTaskGroup(of: (String, [AlohaPluginArtist]?, String?).self) { group in
            for platform in targets {
                group.addTask {
                    do {
                        return (platform.provider, try await platform.userArtists(), nil)
                    } catch {
                        let pluginError = error as? AlohaPluginError
                        return (platform.provider, nil,
                                pluginError?.code == "auth-required"
                                    ? error.localizedDescription
                                    : L.string("coda.library.collectionsFailed"))
                    }
                }
            }
            for await (provider, artists, message) in group {
                if let artists { platformArtists[provider] = artists }
                failures.removeAll { $0.platform.provider == provider }
                if let message, let platform = targets.first(where: { $0.provider == provider }) {
                    failures.append((platform, message))
                }
            }
        }
        // Failures in platform order, not answer order.
        let order = platforms.map(\.provider)
        failures.sort {
            (order.firstIndex(of: $0.platform.provider) ?? 0)
                < (order.firstIndex(of: $1.platform.provider) ?? 0)
        }
    }
}

private struct MusicLikedArtistRow: View {
    let entry: MergedLikedArtist
    @ObservedObject var viewModel: AlohaViewModel

    var body: some View {
        HStack(spacing: 4) {
            link
            if let local = entry.local {
                Button {
                    Task { await viewModel.toggleLike(artist: local) }
                } label: {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 17, weight: .medium)).foregroundStyle(viewModel.settingsStore.settings.themeAccent)
                        .frame(width: 36, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(L.string("favorites.unlike"))
                .accessibilityLabel(String(format: L.string("favorites.removeArtist"), local.name))
            }
        }
    }

    @ViewBuilder
    private var link: some View {
        // A platform hit opens that platform's artist page
        // (Coda CollectionsView.swift:241); local-only opens
        // the host artist page as before.
        if let hit = entry.hits.first {
            NavigationLink {
                AlohaPluginArtistView(artist: hit.artist, platform: hit.platform,
                                      viewModel: viewModel)
            } label: { rowLabel }
            .buttonStyle(.plain)
            .contextMenu { menu }
        } else {
            NavigationLink {
                MusicArtistView(name: entry.name, viewModel: viewModel)
            } label: { rowLabel }
            .buttonStyle(.plain)
            .contextMenu { menu }
        }
    }

    /// versionMenu (Coda CollectionsView.swift:257-264) plus
    /// unlike when also liked locally.
    @ViewBuilder
    private var menu: some View {
        if entry.hits.count > 1 {
            ForEach(entry.hits, id: \.platform.provider) { hit in
                NavigationLink {
                    AlohaPluginArtistView(artist: hit.artist, platform: hit.platform,
                                          viewModel: viewModel)
                } label: {
                    Text(String(format: L.string("coda.library.viewOn"),
                                hit.platform.descriptor.name))
                }
            }
        }
        if let local = entry.local {
            Button(role: .destructive) {
                Task { await viewModel.toggleLike(artist: local) }
            } label: {
                Label(L.string("favorites.unlike"), menuIcon: "heart.slash")
            }
        }
    }

    private var rowLabel: some View {
        HStack(spacing: 14) {
            // Yingxia `MusicArtwork(url:size:symbol:cornerRadius:)`
            // at `MusicLayout.art` (48) with a circular crop
            // (`cornerRadius: art / 2`) and the `music.mic`
            // placeholder.
            if let artwork = entry.artwork {
                AsyncImage(url: artwork) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 48, height: 48)
                .clipShape(Circle())
            } else {
                Image(systemName: "music.mic")
                    .frame(width: 48, height: 48)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.headline).lineLimit(1).foregroundStyle(.primary)
                if !entry.hits.isEmpty {
                    // PlatformMarkRow, marks 14
                    // (Coda CollectionsView.swift:244).
                    HStack(spacing: 14 * 0.25) {
                        ForEach(entry.hits, id: \.platform.provider) { hit in
                            AlohaPlatformMark(provider: hit.platform.provider,
                                              glyph: hit.platform.descriptor.glyph,
                                              shortName: hit.platform.descriptor.shortName,
                                              name: hit.platform.descriptor.name, size: 14)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
