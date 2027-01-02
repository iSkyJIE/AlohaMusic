import SwiftUI

// MARK: - Artist page (1.0.9 spec §5)
//
// An artist's songs, albums and Apple Music albums. The songs come
// from the four song catalogs searched for the artist's name and
// filtered to tracks whose artist names the artist (Yingxia's
// artist search is a song search filtered by artist, not a
// dedicated artist endpoint); the albums come from the QQ and
// NetEase album searches filtered the same way, plus NetEase's
// artist record as a photo fallback, plus Apple Music's
// albums for the artist when Apple knows them.
//
// Header (Yingxia `MusicArtistView.header`,
// MusicView.swift:824-845): the purple "Artist" kind word, the
// Apple summary, then Play / Shuffle in a row spaced 10. iOS
// shows no name in the header — the navigation title carries it.
// The Apple summary (Yingxia `MusicAppleArtistSummary`,
// MusicAppleViews.swift:42-64) is a 96pt circle picture, genres
// and notes; the iTunes lookup returns no genres or notes, so
// the summary here is the picture alone. The Albums and Apple
// Music Albums strips below the songs have no Yingxia source —
// Yingxia's artist page is the summary, the buttons and the song
// rows — they are kept as content, with shelf metrics
// (`MusicBrowseMetrics`, MusicMacBrowse.swift:71).

struct MusicArtistView: View {
    let name: String
    /// A known artist record (from search or a collection), when
    /// the page was opened with one — its photo shows
    /// immediately; otherwise the page looks the artist up itself.
    let artist: MusicArtist?
    @ObservedObject var viewModel: AlohaViewModel
    @State private var songs: [PlaylistTrack] = []
    @State private var albums: [MusicCollection] = []
    @State private var appleAlbums: [AppleMusicMetadata] = []
    @State private var record: MusicArtist?
    @State private var appleRecord: MusicArtist?
    @State private var isLoading = false
    @State private var loaded = false
    @State private var loadFailed = false
    /// 沉浸 resolved onto a platform plugin's artist page
    /// (Coda ArtistDetailView is single-platform by id,
    /// ArtistDetailView.swift:3-8, load :137-200): the
    /// name-only entries (player artist tap, liked
    /// artists, host search) resolve here first, and the
    /// whole page is then AlohaPluginArtistView — its
    /// 热门单曲 is the plugin's getArtistDetail songs in
    /// returned order (ScriptPlatform+Capabilities.swift:
    /// 352-367 hotSongs), not a name search merged across
    /// catalogs, whose relevance order is the old songs
    /// Jack saw (2026-12-24). No exact platform match:
    /// the host page below stays as the fallback.
    @State private var pluginArtist: AlohaPluginArtist?
    @State private var pluginPlatform: AlohaScriptPlatform?
    @State private var codaResolutionTried = false
    /// 相似歌手 on the host fallback page
    /// (ArtistDetailView.swift:111-124): fetched from a
    /// browsing platform that supports getSimilarArtists
    /// when no platform artist page resolved, so the
    /// shelf Jack saw in Coda is not missing here.
    @State private var similarArtists: [AlohaPluginArtist] = []
    @State private var similarPlatform: AlohaScriptPlatform?
    /// Measured scroll viewport width (ScrollView frame
    /// minus its safe-area insets). The content column is
    /// pinned to it: frame(maxWidth: .infinity) inside a
    /// ScrollView took the WINDOW width on Duo, so the
    /// column centred in the narrower viewport, shifted
    /// left with an empty strip on the right (Jack
    /// 2026-12-25 artist page). The hero cover bleeds
    /// past this width to the window edges by offset
    /// only, never by layout width.
    @State private var pageWidth: CGFloat = 393

    @State private var pageWidthRefreshToken = 0

    /// Rotation/fold settle re-read (Jack 2026-12-25
    /// 22:24 HST: 旋转后变样、切页才正常): geometry
    /// fires while window bounds/insets may still be
    /// the old orientation's and nothing re-reads them
    /// once settled, so the stored width stuck. Same
    /// shape as AlohaLandscapeState.refreshSoon.
    private func refreshPageWidthSoon() {
        pageWidth = AlohaDetailPageWidth.safeWidth(fallback: pageWidth)
        pageWidthRefreshToken += 1
        let token = pageWidthRefreshToken
        for delay in [0.05, 0.45, 0.9] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard pageWidthRefreshToken == token else { return }
                pageWidth = AlohaDetailPageWidth.safeWidth(fallback: pageWidth)
            }
        }
    }
    @Environment(\.scenePhase) private var scenePhase

    init(name: String, artist: MusicArtist? = nil, viewModel: AlohaViewModel) {
        self.name = name
        self.artist = artist
        self.viewModel = viewModel
        _record = State(initialValue: artist)
    }

    /// The header picture (Yingxia `MusicAppleArtistSummary`,
    /// `MusicAppleViews.swift:42-64`): Apple's picture when Apple
    /// knows the artist, else the NetEase record's. Yingxia
    /// shows no picture at all when Apple lacks the artist; the
    /// NetEase fallback is kept so the header is not bare.
    private var photoURL: URL? {
        appleRecord?.artworkURL ?? record?.artworkURL
    }


    // MARK: 沉浸 Coda artist page (ArtistDetailView.swift)
    //
    // Jack 2026-12-18: 沉浸风格艺人歌手页没有按 Coda — the
    // page the player opens by tapping the artist name
    // (player.onViewArtist → artistDestination → this view)
    // was Yingxia's in both styles. 沉浸 is now Coda's
    // ArtistDetailView whole page: artwork backdrop
    // (:68 DetailArtworkBackground), PlaylistDetailHero
    // header with subtitle 歌手 (alias where the catalog
    // carries one — host records carry none, stated gap),
    // catalog metadata (:216-223), PlaylistPrimaryActions
    // star=关注 / play / … (:228-256; … is 下载全部, no
    // 切换平台 — the host page is already cross-catalog,
    // stated gap), 热门单曲 section header with chevron
    // to the section page (:41-49, ArtistSectionView
    // :313-418) over the horizontal 7-row panel
    // (:126-131 MusicTrackPanel scrollsHorizontally),
    // 专辑 shelf of 148 cards (music-page shelf size, Jack 2026-12-27) with publish-year subtitle
    // (:92-105, :258-268), loading skeleton (:52-65) and
    // error + retry (:66-76). Host gaps, no fake items:
    // no EP 与单曲 split (host album search carries no
    // release type); 相似歌手 comes from a browsing
    // platform's getSimilarArtists (below) — a resolved
    // platform artist takes AlohaPluginArtistView whole
    // (EP 与单曲 / 相似歌手 / 切换平台 included) —
    // Apple albums keep their own shelf below
    // 专辑 (host content Coda has no section for), follow
    // is the local liked-artist store (no platform
    // account behind the host page). 经典 below is
    // Yingxia's page untouched.

    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var accent: Color { viewModel.settingsStore.settings.themeAccent }

    /// catalogText (ArtistDetailView.swift:216-223).
    private var catalogText: String {
        let music = record?.songCount ?? appleRecord?.songCount ?? 0
        let albumsCount = record?.albumCount ?? appleRecord?.albumCount ?? 0
        if music > 0, albumsCount > 0 {
            return String(format: L.string("coda.artist.catalogSongsAlbums"), music, albumsCount)
        }
        if music > 0 { return String(format: L.string("coda.songCount"), music) }
        return String(format: L.string("coda.artist.hotSongCount"), songs.count)
    }

    /// batchNZ: Coda iPad split form
    /// (SongCollectionSplitPage, ArtistDetailView
    /// .swift:38), immersive pad idiom wide only;
    /// Duo inner phone idiom keeps phone form.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: true,
            width: AlohaDetailPageWidth.safeWidth(fallback: pageWidth))
    }

    /// Artist motion query carrying the
    /// page's songs (batchPT, Jack
    /// 2027-01-01 20:24 HST: 邓紫棋 still
    /// no dynamic): the host page asked
    /// title-only, so the matcher's song
    /// evidence was always empty here
    /// while the plugin page carried its
    /// songs. Identity changes when the
    /// songs load, refetching once.
    private var artistMotionQuery: AlohaDetailMotionQuery {
        AlohaDetailMotionQuery(
            kind: .artist, title: name,
            track: songs.first,
            fallbackTracks: Array(
                songs.dropFirst().prefix(4)))
    }

    private var codaHeader: some View {
                AlohaCodaCollectionHeader(
                    coverURL: photoURL,
                    title: name,
                    subtitle: L.string("coda.search.artists"),
                    metadata: catalogText,
                    showsAvatar: false,
                    saveAccessibilityLabel: L.string(
                        viewModel.isLikedSync(artist: name)
                            ? "coda.unfollowArtist" : "coda.followArtist"),
                    isSaved: viewModel.isLikedSync(artist: name),
                    canSave: true,
                    onToggleSaved: { toggleFollow() },
                    canPlay: !songs.isEmpty,
                    showsPause: isThisListQueue && viewModel.player.isPlaying,
                    onPlay: {
                        if isThisListQueue {
                            viewModel.player.togglePlayPause()
                        } else {
                            playSongs(from: 0)
                        }
                    },
                    motionQuery: artistMotionQuery,
                    accent: .primary,
                    pageWidth: pageWidth,
                    yingxiaCover: true
                    // Jack 2026-12-26 17:31 HST: artist
                    // page too, every immersive page.
                ) {
                    Button {
                        for track in songs {
                            Task { await viewModel.player.download(track: track) }
                        }
                    } label: {
                        Label(L.string("coda.menu.downloadAll"),
                              menuIcon: "arrow.down.circle")
                    }
                    .disabled(songs.isEmpty)
                }
                .padding(.bottom, usesIPadSplit ? 0 : 8)
    }

    private var codaPage: some View {
        Group {
            if usesIPadSplit {
                AlohaCodaIPadSplitPage {
                    codaHeader
                } content: {
                    codaContent
                }
            } else {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                codaHeader
                codaContent
            }
            .frame(width: AlohaDetailPageWidth.clamped(pageWidth),
                   alignment: .leading)
            // Leading-aligned wrapper: the column is
            // exactly the safe-area viewport wide and
            // starts at its leading edge (Jack
            // 2026-12-25: content shifted right with an
            // empty strip on the left).
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollClipDisabled()
        // Column width from the window's bounds minus
        // its horizontal safe-area insets, never the
        // ScrollView geometry size (full window width
        // under the Duo rail — see AlohaDetailPageWidth).
        .onGeometryChange(for: CGFloat.self) {
            AlohaDetailPageWidth.safeWidth(fallback: $0.size.width)
        } action: { pageWidth = $0; refreshPageWidthSoon() }
        // Foreground return: re-read the width once the
        // scene is active again (insets restored), since
        // the ScrollView size alone may not change and
        // no geometry change would fire to correct a
        // transient snapshot width (Jack 2026-12-25).
        .onReceive(NotificationCenter.default.publisher(
            for: UIDevice.orientationDidChangeNotification)) { _ in
            refreshPageWidthSoon()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshPageWidthSoon()
            }
        }
        // No pull-to-refresh on the artist detail page
        // (Jack 2026-12-27): pull-down stretches the
        // cover; Yingxia's detail page has none either.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Yingxia Discover cover form, every
        // immersive page (Jack 2026-12-26 17:31 HST).
        // iPad split: plain Coda ground, dynamic
        // cover in the sidebar slot (batchNZ).
        .alohaYingxiaDetailCover(
            coverURL: photoURL,
            motionQuery: artistMotionQuery,
            pageWidth: AlohaDetailPageWidth.clamped(pageWidth),
            enabled: !usesIPadSplit,
            // batchOG: inner wide cover lifts
            // one fifth of the band (immersive
            // only; default style untouched).
            artistWideCoverLift: immersive)
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        .task { await load() }
    }

    private func toggleFollow() {
        let target = !viewModel.isLikedSync(artist: name)
        Task {
            await viewModel.toggleLike(
                artist: MusicLikedArtist(name: name, artwork: photoURL))
            AlohaPluginToastCenter.shared.show(
                L.string(target ? "coda.followedArtist" : "coda.unfollowedArtist"))
        }
    }

    @ViewBuilder
    private var codaContent: some View {
        if isLoading, songs.isEmpty, albums.isEmpty, appleAlbums.isEmpty {
            // Loading skeleton (ArtistDetailView.swift:52-65):
            // section title bar + skeleton rows, theme-tinted.
            VStack(alignment: .leading, spacing: 16) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(accent.opacity(0.16))
                    .frame(width: 100, height: 22)
                    .padding(.horizontal, 20)
                VStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { _ in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(accent.opacity(0.16))
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(accent.opacity(0.16))
                                    .frame(width: 160, height: 14)
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(accent.opacity(0.10))
                                    .frame(width: 100, height: 12)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 64)
                    }
                }
                .padding(.horizontal, 8)
            }
            .accessibilityHidden(true)
        } else if loadFailed, songs.isEmpty, albums.isEmpty, appleAlbums.isEmpty {
            // ErrorStateView + retry (ArtistDetailView.swift:66-76).
            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 40))
                    .foregroundStyle(accent.opacity(0.6))
                Text(L.string("collection.loadFailed")).font(.headline)
                Button(L.string("collection.retry")) {
                    loadFailed = false
                    loaded = false
                    Task { await load() }
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
            }
            .frame(maxWidth: .infinity, minHeight: 300)
            .padding(.horizontal, 20)
        } else {
            if !songs.isEmpty { hotSongsSection }
            if !albums.isEmpty { albumsSection }
            if !appleAlbums.isEmpty { appleAlbumsSection }
            similarArtistsSection
            if loaded, songs.isEmpty, albums.isEmpty, appleAlbums.isEmpty {
                Text(L.string("coda.noContentShort"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 180)
            }
        }
    }

    /// SectionHeader with chevron action
    /// (Components.swift:113-151): title2 semibold +
    /// DisclosureChevron, inset 20, above the shelf.
    private func sectionHeader<Destination: View>(
        _ title: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityAddTraits(.isHeader)
        .zIndex(1)
    }

    private var hotSongsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(L.string("coda.artist.hotSongs")) {
                AlohaHostArtistSongsPage(
                    name: name, songs: songs, viewModel: viewModel,
                    play: { playSongs(from: $0) },
                    rowSpec: { track, index in
                        AlohaHostSongMenu(track: track, viewModel: viewModel,
                                          play: { playSongs(from: index) }).spec
                    })
            }
            GeometryReader { geometry in
                let rows = min(7, songs.count)
                let available = max(1, geometry.size.width - 16)
                let peek: CGFloat = UIDevice.current.userInterfaceIdiom == .phone
                    && songs.count > rows ? 20 : 0
                let columnWidth = max(1, min(357, available - peek))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 24) {
                        ForEach(0..<((songs.count + rows - 1) / rows),
                                id: \.self) { column in
                            VStack(spacing: 1) {
                                ForEach(column * rows..<min(column * rows + rows,
                                                             songs.count),
                                        id: \.self) { index in
                                    codaSongRow(index: index)
                                        .frame(width: columnWidth, height: 64)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                // Horizontal-scrolling content does not stay
                // in the safe area (Jack 2026-12-25): the
                // hot-songs panel bleeds under the Duo rail
                // like the album/similar shelves below.
                .scrollClipDisabled()
                .alohaDuoFullBleedHorizontal()
            }
            .frame(height: CGFloat(min(7, songs.count)) * 64
                   + CGFloat(max(0, min(7, songs.count) - 1)))
        }
    }

    private func codaSongRow(index: Int) -> some View {
        Button { playSongs(from: index) } label: {
            MusicTrackRow(track: songs[index], viewModel: viewModel,
                          codaDetail: true)
        }
        .buttonStyle(.plain)
        .alohaSongMenu(spec: AlohaHostSongMenu(track: songs[index], viewModel: viewModel, play: { playSongs(from: index) }).spec) { playSongs(from: index) }
    }

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(L.string("coda.search.albums")) {
                AlohaHostArtistAlbumsPage(
                    title: L.string("coda.search.albums"),
                    albums: albums, viewModel: viewModel)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(albums) { album in
                        NavigationLink {
                            MusicCollectionView(collection: album, viewModel: viewModel)
                        } label: {
                            AlohaArtistAlbumCard(
                                title: album.title, subtitle: album.year,
                                coverURL: album.artworkURL, width: 148)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollClipDisabled()
            .alohaDuoFullBleedHorizontal()
        }
    }

    private var appleAlbumsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(L.string("artist.appleAlbums")) {
                AlohaHostArtistAppleAlbumsPage(
                    title: L.string("artist.appleAlbums"),
                    albums: appleAlbums, viewModel: viewModel)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(appleAlbums) { album in
                        NavigationLink {
                            AppleMusicAlbumView(metadata: album, viewModel: viewModel)
                        } label: {
                            AlohaArtistAlbumCard(
                                title: album.title,
                                subtitle: album.releaseDate.map { String($0.prefix(4)) },
                                coverURL: album.artworkURL, width: 148)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollClipDisabled()
            .alohaDuoFullBleedHorizontal()
        }
    }

    /// 相似歌手 (ArtistDetailView.swift:111-124): header
    /// with chevron to the section page, then the artist
    /// card shelf — cover 80 phone / 100 regular, avatar
    /// circle per Jack 2026-12-25 相似歌手, name headline
    /// one line, spacing 8, shelf
    /// spacing 16, inset 20 (ProfileDetailLayout.swift:
    /// 74-94, as AlohaPluginBrowse's shelf). Only when a
    /// platform returned artists; empty takes no height.
    @ViewBuilder
    private var similarArtistsSection: some View {
        if !similarArtists.isEmpty, let similarPlatform {
            let side: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 80 : 100
            VStack(alignment: .leading, spacing: 16) {
                sectionHeader(L.string("coda.artist.similarArtists")) {
                    AlohaPluginArtistSectionPage(
                        title: L.string("coda.artist.similarArtists"),
                        artists: similarArtists, platform: similarPlatform,
                        viewModel: viewModel)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(similarArtists) { similar in
                            NavigationLink {
                                AlohaPluginArtistView(
                                    artist: similar, platform: similarPlatform,
                                    viewModel: viewModel)
                            } label: {
                                VStack(spacing: 8) {
                                    Group {
                                        if let cover = similar.coverURL {
                                            CachedCoverImage(url: cover) { image in
                                                image.resizable().scaledToFill()
                                            } placeholder: {
                                                accent.opacity(0.16)
                                            }
                                        } else {
                                            ZStack {
                                                accent.opacity(0.16)
                                                Image(systemName: "music.note")
                                                    .font(.system(size: 20, weight: .medium))
                                                    .foregroundStyle(.quaternary)
                                            }
                                        }
                                    }
                                    .frame(width: side, height: side)
                                    .clipped()
                                    .clipShape(Circle())
                                    Text(AlohaContentText.display(similar.name))
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .frame(width: side)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollClipDisabled()
                .alohaDuoFullBleedHorizontal()
            }
        }
    }

    var body: some View {
        if immersive {
            if let pluginArtist, let pluginPlatform {
                AlohaPluginArtistView(artist: pluginArtist,
                                      platform: pluginPlatform,
                                      viewModel: viewModel)
            } else {
                codaPage
            }
        } else {
            classicBody
        }
    }

    private var classicBody: some View {
        List {
            Section {
                // Yingxia `MusicArtistView.header`
                // (`MusicView.swift:824-845`): kind caption, the
                // summary, then Play / Shuffle in a row spaced
                // 10, with 20 below the header.
                // (1.0.48) Checked against Yingxia
                // (`MusicView.swift:981-1009`): on iOS the header
                // has no title/details text of its own — the name
                // is the navigation title, and the summary is
                // `MusicAppleArtistSummary` (96pt circle photo +
                // genres + notes + Apple credit). The photo is
                // here; genres/notes/credit are NOT — the iTunes
                // lookup returns no genres or notes, so there is
                // nothing to show (gap, not invented). The Select
                // button of Yingxia's row is absent: this page has
                // no picker (gap). The Like button arrived in
                // 1.0.107 with liked-artist storage (Yingxia
                // #5389). NO
                // `.fixedSize()` on the button row: Yingxia has
                // it (`:1007`), but this page is a List and
                // `.fixedSize()` in a List row breaks Glass
                // button measurement (1.0.44). Since 1.0.130 the
                // label text itself is fixed-width
                // (`ControlButtonLabel`), so Play / Shuffle never
                // truncate in a narrow morphology either.
                VStack(alignment: .leading, spacing: 14) {
                    Text(L.string("artist.kind"))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(viewModel.settingsStore.settings.themeAccent)
                    if let cover = photoURL {
                        AsyncImage(url: cover) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.2)
                        }
                        .frame(width: 96, height: 96)
                        .clipShape(Circle())
                    }
                    HStack(spacing: 10) {
                        // Yingxia disables Play / Shuffle only while
                        // the list is empty; Like stays live
                        // (`App/MusicView.swift:1008-1019`).
                        Group {
                            Button {
                                playSongs(from: 0)
                            } label: {
                                ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                            }
                            .buttonStyle(GlassButtonStyle(prominent: true, tint: viewModel.settingsStore.settings.themeAccent))
                            Button {
                                playShuffledSongs()
                            } label: {
                                ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                            }
                            .buttonStyle(GlassButtonStyle())
                        }
                        .disabled(songs.isEmpty)
                        // Liked Artists keeps them (1.0.107, Yingxia
                        // #5389: `MusicArtistLikeButton` with
                        // `.controlButton()`, `App/MusicView.swift:1018`;
                        // the picture kept is the header's — Apple's
                        // when Apple knows the artist, else the
                        // NetEase record's, as `photoURL` resolves).
                        MusicArtistLikeButton(viewModel: viewModel, name: name, artwork: photoURL)
                            .buttonStyle(GlassButtonStyle())
                    }
                }
                .padding(.bottom, 20)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            // (1.0.40) Rows sit on the theme canvas: the
            // background/separator modifiers live ON each
            // row, never on the Section or the List — the
            // 1.0.39 round put them on the Section and CI
            // plugin-ios rejected them (Build #255). Yingxia's
            // artist page has no white boxes — it is a
            // ScrollView + LazyVStack on the canvas
            // (`MusicArtistView`, MusicView.swift:768), rows
            // with no separators.

            // Yingxia `MusicArtistView` (`MusicView.swift:785-793`):
            // while the search runs and nothing is in yet, a bare
            // spinner (Aloha: the Settings loading mark), full width, 60 above and below; when it
            // fails, an error state with retry; when it ends
            // empty, "No Matching Songs" under the `music.mic`
            // symbol. The retry re-runs the whole load.
            if isLoading, songs.isEmpty, albums.isEmpty, appleAlbums.isEmpty {
                Section {
                    AlohaLoadingMark(size: 28)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else if loadFailed, songs.isEmpty, albums.isEmpty, appleAlbums.isEmpty {
                Section {
                    Label(L.string("collection.loadFailed"), systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    Button(L.string("collection.retry")) {
                        loadFailed = false
                        loaded = false
                        Task { await load() }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            if !songs.isEmpty {
                Section {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, track in
                        MusicTrackRow(track: track, viewModel: viewModel)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                playSongs(from: index)
                            }
                            .contextMenu {
                                // Yingxia `MusicTrackRow`'s menu
                                // (`MusicView.swift:526-545`): Like,
                                // Play Next, Add to Up Next, Add to
                                // Playlist, Go to Album, Play MV,
                                // then Download. (No Go to Artist
                                // here: this page already is the
                                // artist.)
                                Button {
                                    Task { await viewModel.toggleLike(track: track) }
                                } label: {
                                    Label(
                                        L.string(viewModel.isLikedSync(track: track) ? "favorites.unlike" : "favorites.like"),
                                        menuIcon: viewModel.isLikedSync(track: track) ? "heart.slash" : "heart")
                                }
                                Button {
                                    viewModel.player.playNext(track: track)
                                } label: {
                                    Label(L.string("search.playNext"), menuIcon: "text.line.first.and.arrowtriangle.forward")
                                }
                                Button {
                                    viewModel.player.enqueue(track: track)
                                } label: {
                                    Label(L.string("search.enqueue"), menuIcon: "text.append")
                                }
                                Button {
                                    viewModel.addToPlaylistTrack = track
                                } label: {
                                    Label(L.string("search.addToPlaylist"), menuIcon: "plus")
                                }
                                if MusicAlbumLookup.canLook(track) {
                                    Button {
                                        Task { await viewModel.openAlbum(for: track) }
                                    } label: {
                                        Label(L.string("collection.viewAlbum"), menuIcon: "opticaldisc")
                                    }
                                }
                                Button {
                                    playMusicVideo(for: track, at: index)
                                } label: {
                                    Label(L.string("search.playMV"), menuIcon: "play.rectangle")
                                }
                                Divider()
                                Button {
                                    Task { await viewModel.player.download(track: track) }
                                } label: {
                                    Label(L.string("search.download"), menuIcon: "arrow.down.to.line")
                                }
                            }
                    }
                    // (1.0.47) No "Top Songs" section header here:
                    // Yingxia's `MusicArtistView` (`MusicView.swift:914-933`)
                    // goes from `header(tracks).padding(.bottom, 20)`
                    // straight to the track rows — the header was an
                    // invented label that added its own height and
                    // spacing between the header and the first row.
                    // Yingxia's row rhythm (`MusicView.swift:387,521`):
                    // 2pt between rows, 6pt above and below an
                    // unnumbered row, so cover to cover is
                    // 6 + 2 + 6 = 14pt. A List stacks its rows at 0,
                    // so each row takes 1pt of inset top and bottom
                    // (6 + 1 + 1 + 6 = 14pt). Leading/trailing 16 is
                    // `Layout.gutter`.
                    .listRowInsets(EdgeInsets(top: 1, leading: 16, bottom: 1, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            if !albums.isEmpty {
                Section {
                    ScrollStrip {
                        // Yingxia shelf metrics
                        // (`MusicBrowseMetrics`, iOS:
                        // `MusicMacBrowse.swift:71`): 148pt covers,
                        // 14pt between tiles.
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(Array(albums.enumerated()), id: \.element.id) { _, album in
                                NavigationLink {
                                    MusicCollectionView(collection: album, viewModel: viewModel)
                                } label: {
                                    CollectionCard(collection: album, width: 148)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    Text(L.string("artist.albums"))
                }
            }

            if !appleAlbums.isEmpty {
                Section {
                    ScrollStrip {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(Array(appleAlbums.enumerated()), id: \.element.id) { _, album in
                                NavigationLink {
                                    AppleMusicAlbumView(metadata: album, viewModel: viewModel)
                                } label: {
                                    AppleAlbumCard(metadata: album, width: 148)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    Text(L.string("artist.appleAlbums"))
                }
            }

            if loaded, !loadFailed, songs.isEmpty, albums.isEmpty, appleAlbums.isEmpty {
                Section {
                    // Yingxia `MusicArtistView` (`MusicView.swift:947`):
                    // an `EmptyResults` — the `music.mic` symbol,
                    // "No Matching Songs", no message — on the
                    // theme canvas.
                    emptyState(symbol: "music.mic", title: L.string("artist.empty"), message: nil,
                               settings: viewModel.settingsStore.settings)
                }
            }
        }
        // Same no-card treatment as the collection page
        // (1.0.12): Yingxia's artist page lays its header,
        // actions and tracks straight on the page background.
        .listStyle(.plain)
        // (1.0.47) Yingxia's sections sit 2pt apart
        // (`MusicLayout.rowSpacing`, `MusicView.swift:387`): the
        // List default put ~37pt between the header section and
        // the first track. With the header's 20pt bottom padding,
        // the 2pt section spacing and the first row's 1pt top
        // inset, header to first row is 20 + 2 + 1 + 6 = 29pt
        // (Yingxia: 20 + 2 + 6 = 28pt).
        .listSectionSpacing(2)
        .scrollContentBackground(.hidden)
        // The theme canvas (1.0.35, Yingxia `screenBackdrop`).
        // The frame is Yingxia's `screenBackdrop` itself, which
        // sizes the canvas to the whole page (1.0.37). (1.0.39)
        // The 1.0.37 round put `.listRowBackground(Color.clear)`
        // on the List itself; that never reaches the rows — the
        // modifier belongs on the row — so on device the header
        // and the tracks still rendered as white boxes with
        // hairline separators (Jack 2026-12-08 15:39 HST).
        // (1.0.40) The 1.0.39 fix put the modifiers on the
        // Section instead; CI plugin-ios rejected that (Build
        // #255), so they now sit on each row / ForEach.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .navigationTitle(name)
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: viewModel.player, contentGap: 16)
        .task {
            await load()
        }
    }

    // MARK: Load

    private func load() async {
        guard !isLoading else { return }
        // 沉浸 first resolves onto a platform plugin's
        // artist page (above); only no exact match falls
        // through to the host search below. 默认 never
        // resolves — its page is Yingxia's. Resolution
        // runs once per load even when the classic page
        // already loaded its search songs (style switch
        // on this page), and the classic page reloads
        // its own songs after a plugin-page visit.
        if immersive, pluginArtist == nil, !codaResolutionTried {
            codaResolutionTried = true
            isLoading = true
            if await resolveCodaArtist() {
                isLoading = false
                loaded = true
                return
            }
            isLoading = false
        }
        if immersive, pluginArtist == nil, similarArtists.isEmpty {
            await loadSimilarArtists()
        }
        if !immersive, pluginArtist != nil, songs.isEmpty,
           albums.isEmpty, appleAlbums.isEmpty {
            loaded = false
        }
        guard !loaded else { return }
        // Artist discovery through the channel/global plugins
        // in use, or the host Yingxia catalog behind the added
        // tvbox official source (Jack 2026-12-14 15:44 HST);
        // with neither the page stays empty.
        let channels = [MusicPlatform.qq, .netease, .migu, .kuwo]
            .filter { AlohaChannelPlugin.isAvailable($0) }
        guard !channels.isEmpty || !AlohaGlobalPlugin.platforms.isEmpty
                || AlohaChannelPlugin.isAvailable("apple") else {
            loaded = true; return
        }
        isLoading = true
        loadFailed = false
        defer { isLoading = false; loaded = true }
        let query = name
        // Songs: the channel plugins in parallel (plus the
        // global platform plugins), filtered to tracks whose
        // artist names this artist. When every channel throws,
        // the search failed (Yingxia `search.failed`,
        // `MusicView.swift:788`) — an empty result from a
        // channel that answered is not a failure.
        let perCatalog = await withTaskGroup(of: [PlaylistTrack]?.self) { group in
            for platform in channels {
                group.addTask { @MainActor in
                    try? await AlohaChannelPlugin.searchTracks(platform, query: query, limit: 30)
                }
            }
            var collected: [[PlaylistTrack]?] = []
            for await result in group { collected.append(result) }
            return collected
        }
        let globalLists = await AlohaGlobalPlugin.searchTracks(query: query)
        loadFailed = !channels.isEmpty && perCatalog.allSatisfy { $0 == nil }
            && globalLists.isEmpty
        let wanted = SourcedSearch.normalize(query)
        songs = SourcedSearch.merge(perCatalog.compactMap { $0 } + globalLists).filter { track in
            guard let artist = track.artist else { return false }
            let normalized = SourcedSearch.normalize(artist)
            return normalized.contains(wanted) || wanted.contains(normalized)
        }
        // Albums: QQ + NetEase album search (real plugin
        // `search@1.searchAlbums`, else host catalog), same
        // filter on the subtitle (the album's artist).
        let perSource = await withTaskGroup(of: [MusicCollection].self) { group in
            for id in ["qq", "netease"] where AlohaChannelPlugin.isAvailable(id) {
                group.addTask { @MainActor in
                    (try? await AlohaChannelPlugin.searchCollections(
                        id, query: query, kind: .album)) ?? []
                }
            }
            var collected: [[MusicCollection]] = []
            for await collections in group { collected.append(collections) }
            return collected
        }
        albums = MusicCollections.rank(perSource.flatMap { $0 }, query: query).filter { collection in
            guard let owner = collection.subtitle else { return false }
            let normalized = SourcedSearch.normalize(owner)
            return normalized.contains(wanted) || wanted.contains(normalized)
        }
        // The NetEase artist record (photo fallback when Apple
        // lacks the artist) and Apple's albums for the artist,
        // both through their channel plugins (`search@1.
        // searchArtists` / `catalog@1.getArtistAlbums`).
        if record == nil {
            let found = await AlohaChannelPlugin.searchArtists("netease", query: query)
            record = found.first { SourcedSearch.normalize($0.name) == wanted }
        }
        if let appleArtist = await appleArtist() {
            appleRecord = appleArtist
            appleAlbums = await AlohaChannelPlugin.appleArtistAlbums(
                artistID: appleArtist.artistID, name: appleArtist.name)
        }
        // A liked artist keeps the picture found here for Liked
        // Artists (1.0.107, Yingxia `App/MusicView.swift:993-994`).
        if let photoURL {
            await viewModel.setArtistArtwork(photoURL, forArtist: name)
        }
    }

    /// 相似歌手 for the host fallback page: browsing
    /// platforms that support getSimilarArtists
    /// (ArtistDetailView.swift:189-195 capability), exact
    /// name/alias match as resolveCodaArtist, signed-in
    /// platforms first (Coda's logged-in gate), earliest
    /// non-empty answer wins. No sign-in requirement: a
    /// plugin that needs login returns empty.
    private func loadSimilarArtists() async {
        let platforms = AlohaPluginManager.shared.browsingPlatforms.filter {
            !$0.provider.hasPrefix("aloha-")
                && $0.has("search@1", "searchArtists")
                && $0.descriptor.supports("similarArtists")
        }.sorted { $0.isSignedIn && !$1.isSignedIn }
        let wanted = MusicMatching.normalize(name)
        guard !platforms.isEmpty, !wanted.isEmpty else { return }
        let query = name
        let answers = await withTaskGroup(
            of: (Int, [AlohaPluginArtist]).self
        ) { group in
            for (index, platform) in platforms.enumerated() {
                group.addTask { @MainActor in
                    let found = (try? await platform.searchArtists(
                        keyword: query, limit: 20)) ?? []
                    guard let match = found.first(where: {
                        MusicMatching.normalize($0.name) == wanted
                            || $0.alias.contains {
                                MusicMatching.normalize($0) == wanted
                            }
                    }) else { return (index, []) }
                    let similar = (try? await platform.similarArtists(match)) ?? []
                    return (index, similar)
                }
            }
            var collected: [(Int, [AlohaPluginArtist])] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.0 < $1.0 }
        }
        guard let hit = answers.first(where: { !$0.1.isEmpty }) else { return }
        similarArtists = hit.1
        similarPlatform = platforms[hit.0]
    }

    /// Resolve the name onto one browsing platform's
    /// artist (Coda's page is by platform artist id,
    /// ArtistDetailView.swift:3-8; the platform is the
    /// one the artist belongs to, :126). Platforms are
    /// asked in the user's browsing order
    /// (AggregateMode.browsingProviders), in parallel,
    /// and the earliest platform with an exact name or
    /// alias match wins — the same exact-match rule as
    /// 切换平台 lookup (lookupArtistPlatform); a
    /// namesake with a different spelling never opens.
    /// A page opened with a host record asks that
    /// record's platform first. aloha- channel sources
    /// stay out, as on 探索 (explorePlatforms): they are
    /// channel sources, not Coda platform plugins.
    private func resolveCodaArtist() async -> Bool {
        if pluginArtist != nil { return true }
        var platforms = AlohaPluginManager.shared.browsingPlatforms.filter {
            !$0.provider.hasPrefix("aloha-")
                && $0.has("search@1", "searchArtists")
                && $0.has("catalog@1", "getArtistDetail")
        }
        if let preferred = artist?.platform?.rawValue,
           let index = platforms.firstIndex(where: { $0.provider == preferred }) {
            platforms.insert(platforms.remove(at: index), at: 0)
        }
        guard !platforms.isEmpty else { return false }
        let wanted = MusicMatching.normalize(name)
        guard !wanted.isEmpty else { return false }
        let query = name
        let matches = await withTaskGroup(
            of: (Int, AlohaPluginArtist?).self
        ) { group in
            for (index, platform) in platforms.enumerated() {
                group.addTask { @MainActor in
                    let found = (try? await platform.searchArtists(
                        keyword: query, limit: 20)) ?? []
                    let match = found.first {
                        MusicMatching.normalize($0.name) == wanted
                            || $0.alias.contains {
                                MusicMatching.normalize($0) == wanted
                            }
                    }
                    return (index, match)
                }
            }
            var collected: [(Int, AlohaPluginArtist?)] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.0 < $1.0 }
        }
        guard let hit = matches.first(where: { $0.1 != nil }),
              let match = hit.1 else { return false }
        pluginArtist = match
        pluginPlatform = platforms[hit.0]
        return true
    }

    /// Apple's artist record for this name: from the record the
    /// page opened with, else the first Apple artist match. The
    /// record carries the header picture (Yingxia's summary
    /// picture is Apple's).
    private func appleArtist() async -> MusicArtist? {
        if let artist, artist.platform == nil { return artist }
        // Apple through its channel plugin
        // (`search@1.searchArtists`), else the host Apple
        // catalog behind the gate; neither, no record.
        let matches = await AlohaChannelPlugin.searchArtists("apple", query: name)
        // Exact name only (batchNU, Jack
        // 2026-12-31): the first-hit fallback
        // could put another artist's picture
        // on this artist's page.
        return matches.first { SourcedSearch.normalize($0.name) == SourcedSearch.normalize(name) }
    }

    // MARK: Play

    private var isThisListQueue: Bool {
        viewModel.player.isCurrentQueue(trackIDs: songs.map(\.videoId))
    }

    private func playSongs(from index: Int) {
        guard !songs.isEmpty else { return }
        let playlist = SavedPlaylist(
            playlistId: "artist-\(name)",
            title: name,
            sourceInput: "",
            isComplete: true,
            tracks: songs,
            source: songs.first?.source
        )
        viewModel.player.play(playlist: playlist, at: index)
    }

    /// Shuffle play (1.0.42): the whole list is shuffled, first
    /// track random — Yingxia `MusicQueue.shuffled(tracks)`
    /// (`MusicQueue.swift:22-26`).
    private func playShuffledSongs() {
        guard !songs.isEmpty else { return }
        let playlist = SavedPlaylist(
            playlistId: "artist-\(name)",
            title: name,
            sourceInput: "",
            isComplete: true,
            tracks: songs,
            source: songs.first?.source
        )
        viewModel.player.playShuffled(playlist: playlist)
    }

    /// Play a row's MV (same pattern as the search page):
    /// the player only plays the MV of the current track, so a
    /// non-playing row starts playing first and its MV opens
    /// once the track is current.
    private func playMusicVideo(for track: PlaylistTrack, at index: Int) {
        if viewModel.player.currentTrack?.videoId == track.videoId {
            viewModel.player.openMusicVideo()
            return
        }
        playSongs(from: index)
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            if viewModel.player.currentTrack?.videoId == track.videoId {
                viewModel.player.openMusicVideo()
            }
        }
    }
}

// MARK: - Apple album card (metadata only)

/// A card for an Apple Music album: same shape as CollectionCard,
/// from Apple metadata instead of a catalog collection.
struct AppleAlbumCard: View {
    let metadata: AppleMusicMetadata
    let width: CGFloat

    var body: some View {
        // Yingxia `MusicCollectionTile` (`MusicMacBrowse.swift:98-140`, iOS):
        // cover, then title `.subheadline.weight(.medium)` and
        // subtitle `.caption` secondary, in a VStack spaced 7
        // with the captions spaced 2. The cover's corner radius
        // is `MusicArtwork`'s default (`MusicMiniPlayer.swift:36`):
        // max(4, width * 0.12). (Yingxia's tile subtitle is the
        // album's subtitle or the platform name; this card's
        // subtitle is the artist, as an Apple album's artist is
        // the useful second line.)
        VStack(alignment: .leading, spacing: 7) {
            if let cover = metadata.artworkURL {
                AsyncImage(url: cover) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: width, height: width)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: width * 0.12, style: .continuous))
                // The cover lifts off the canvas, as Yingxia's
                // shelf tile does (`MusicCollectionTile`,
                // App/MusicMacBrowse.swift: `.shadow(color:
                // .black.opacity(0.12), radius: 6, y: 3)`).
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            } else {
                Image(systemName: "opticaldisc")
                    .font(.title)
                    .foregroundStyle(.secondary)
                    .frame(width: width, height: width)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: width * 0.12, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(metadata.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if let artist = metadata.artist {
                    Text(artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(width: width, alignment: .top)
    }
}


// MARK: - Coda artist section pages (ArtistSectionView,
// ArtistDetailView.swift:313-418) and album card
// (CoverCardBody, HomeView.swift:299-368: 148 cover
// (music-page shelf size, Jack 2026-12-27) r22 hairline, title body-medium 2 lines, subtitle
// footnote secondary).

struct AlohaArtistAlbumCard: View {
    let title: String
    let subtitle: String?
    let coverURL: URL?
    var width: CGFloat? = 148

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let coverURL {
                    CachedCoverImage(url: coverURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                } else {
                    ZStack {
                        Color.secondary.opacity(0.2)
                        Image(systemName: "opticaldisc")
                            .font(.title)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(width: width, height: width)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: min(22, (width ?? 178) * 22 / 178), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: min(22, (width ?? 178) * 22 / 178), style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            VStack(alignment: .leading, spacing: 2) {
                Text(AlohaContentText.display(title))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(width: width, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

/// 热门单曲 section page: the full vertical track panel
/// (ArtistSectionView songs, :322-325).
struct AlohaHostArtistSongsPage: View {
    let name: String
    let songs: [PlaylistTrack]
    @ObservedObject var viewModel: AlohaViewModel
    let play: (Int) -> Void
    let rowSpec: (PlaylistTrack, Int) -> AlohaSongMenuSpec

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(Array(songs.enumerated()), id: \.offset) { index, track in
                    Button { play(index) } label: {
                        MusicTrackRow(track: track, viewModel: viewModel,
                                      codaDetail: true)
                            .frame(height: 64)
                    }
                    .buttonStyle(.plain)
                    .alohaSongMenu(spec: rowSpec(track, index)) { play(index) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
    }
}

/// 专辑 section page: CardGrid of album cards
/// (ArtistSectionView albums, :326-344).
struct AlohaHostArtistAlbumsPage: View {
    let title: String
    let albums: [MusicCollection]
    @ObservedObject var viewModel: AlohaViewModel

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 148 * 1.35),
                                          spacing: 16)],
                      spacing: 24) {
                ForEach(albums) { album in
                    NavigationLink {
                        MusicCollectionView(collection: album, viewModel: viewModel)
                    } label: {
                        AlohaArtistAlbumCard(
                            title: album.title, subtitle: album.year,
                            coverURL: album.artworkURL, width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
    }
}

struct AlohaHostArtistAppleAlbumsPage: View {
    let title: String
    let albums: [AppleMusicMetadata]
    @ObservedObject var viewModel: AlohaViewModel

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 148 * 1.35),
                                          spacing: 16)],
                      spacing: 24) {
                ForEach(albums) { album in
                    NavigationLink {
                        AppleMusicAlbumView(metadata: album, viewModel: viewModel)
                    } label: {
                        AlohaArtistAlbumCard(
                            title: album.title,
                            subtitle: album.releaseDate.map { String($0.prefix(4)) },
                            coverURL: album.artworkURL, width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
    }
}
