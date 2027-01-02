import UIKit
import SwiftUI

// MARK: - Collection page (album / playlist / chart, 1.0.9 spec §5)
//
// The tracks of one collection, fetched when the page opens from
// the collection's own catalog (QQ or NetEase). Header (Yingxia
// `MusicCollectionView.header`, MusicView.swift:868-889): 150pt
// cover, purple kind word ("Album" / "Playlist"), title
// .title2.bold (at most 2 lines), a details line (.subheadline,
// at most 3 lines: subtitle · track count · year · platform),
// then Play / Shuffle / Download / Like / Select (icon only)
// in a row spaced 10. The page is a ScrollView + LazyVStack,
// exactly as Yingxia's (`MusicView.swift:1027-1028`) — it was a
// List until 1.0.52, and the List row kept the header title and
// details on one truncated line on device. Tracks are numbered
// song rows; when Apple Music has data for the album, an About
// section (title + facts) follows.
// Play All plays them as an ephemeral playlist; Save stores them
// into the 收藏歌单 shelf (they never auto-sync — there is no
// upstream list to re-fetch); the heart likes the collection into
// Favorites. Albums are enriched with Apple Music metadata
// (best-effort, no failure shown): the release date for the
// About section and the sharper Apple cover for the header.

struct MusicCollectionView: View {
    let collection: MusicCollection
    @ObservedObject var viewModel: AlohaViewModel
    @State private var tracks: [PlaylistTrack] = []
    /// 查看歌手 pushed from this page's … menu as a
    /// local destination, so it stacks on this
    /// album/playlist in whichever tab shows it and
    /// back returns here; the global artistDestination
    /// is root-anchored and owner-latched to a guessed
    /// showing stack (Jack 2026-12-26).
    @State private var pushedArtistName: String?
    /// 沉浸 Coda header search (PlaylistDetailHero.swift:
    /// 44-62); classic keeps Yingxia's header, no field.
    @State private var filter = ""
    /// 沉浸 … menu sort (Coda PlaylistTrackSort.swift:3-9);
    /// default 添加时间（由新到旧） keeps the loaded order.
    /// Classic rows/playback never read it.
    @State private var sortOrder: AlohaCollectionSort = .addedNewestFirst
    /// Coda isSubscribing (AlbumDetailView.swift:224-228):
    /// the star disables while the toggle runs.
    @State private var isSavingCollection = false
    /// Coda removal confirm (DownloadedMusicView.swift:
    /// 524-529) for the complete-download menu state.
    @State private var confirmsRemoveDownloads = false
    @State private var isLoading = false
    @State private var loadFailed = false
    /// The load's error, for the ErrorState's message/details
    /// (G4) — Yingxia `MusicCollectionView.error`
    /// (`App/MusicView.swift:1033`): a failed load keeps the
    /// error, not just a flag.
    @State private var loadError: String?
    /// Whether the ErrorState's details are shown (G4) — the
    /// search page's `showsFailureDetails`, same look.
    @State private var showsLoadDetails = false
    @State private var apple: AppleMusicMetadata?
    /// Measured scroll viewport width; content column
    /// pinned to it (see collectionContent).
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
    /// Several songs at once (G1, 1.0.100) — Yingxia
    /// `MusicCollectionView.picker`
    /// (`App/MusicView.swift:1037`, HEAD #4486): a chart's
    /// songs added to a playlist together. `.list`: a plain
    /// list — nothing to remove — so the bar has no Remove
    /// (`MusicSongPicker.swift`).
    @State private var picker = MusicSongPicker(.list)
    /// The downloads store, observed so the Download button's
    /// Cached/Caching/Cache state follows it (1.0.78) — the
    /// wrapper pattern is the home page's
    /// (`AlohaHomeView.swift:775`); the player is a plain `let`
    /// because it is `@Observable`, so reads in `body` track
    /// without `@ObservedObject` (the 1.0.45 pattern in
    /// `MusicTrackRow`).
    @ObservedObject private var downloadsStore: DownloadsStore
    private let player: PlayerViewModel
    /// The prepared export copy the share sheet reads (B2 — the
    /// row menu's Export item, modeled on
    /// `MusicDownloadedCollectionView`).
    @State private var preparedExport: PreparedExport?
    @State private var isPreparingExport = false
    @State private var showExportFailed = false
    /// 沉浸 (Coda mini bar): Coda artwork backdrop +
    /// neutral elements; 经典: theme canvas + accent
    /// (Jack 2026-12-13). Layout stays Yingxia's here.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var elementAccent: Color {
        immersive ? .primary : viewModel.settingsStore.settings.themeAccent
    }

    init(collection: MusicCollection, viewModel: AlohaViewModel) {
        self.collection = collection
        self.viewModel = viewModel
        self._downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
        self.player = viewModel.player
    }

    /// The details line: subtitle · N songs · year · platform.
    private var detailsText: String {
        var parts: [String] = []
        if let subtitle = collection.subtitle, !subtitle.isEmpty {
            parts.append(subtitle)
        }
        if let count = collection.trackCount ?? (tracks.isEmpty ? nil : tracks.count) {
            parts.append(String(format: L.string("home.tracksCount"), count))
        }
        if let year = collection.year ?? apple?.year {
            parts.append(year)
        }
        parts.append(L.platformName(collection.platform))
        return parts.joined(separator: " · ")
    }

    /// Coda displayedTracks (AlbumDetailView.swift:36-44):
    /// the header search narrows title/artist/album.
    private var displayedTracks: [PlaylistTrack] {
        // 沉浸 sort first (Coda orderedTracks), then the
        // header search narrows; classic keeps loaded order.
        let ordered = immersive ? sortOrder.sorted(tracks) : tracks
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard immersive, !query.isEmpty else { return ordered }
        return ordered.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.displayArtist ?? "").localizedCaseInsensitiveContains(query)
                || ($0.album ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    /// Coda metadata (AlbumDetailView.swift:139 /
    /// PlaylistDetailView.swift:330-334): count · year ·
    /// platform; the subtitle line carries the artist /
    /// creator, so it leaves the metadata here.
    private var codaMetadata: String {
        var parts: [String] = []
        if let count = collection.trackCount ?? (tracks.isEmpty ? nil : tracks.count) {
            parts.append(String(format: L.string("coda.songCount"), count))
        }
        if let year = collection.year ?? apple?.year { parts.append(year) }
        parts.append(L.platformName(collection.platform))
        return parts.joined(separator: " · ")
    }

    /// 沉浸 header: Coda PlaylistHeader + primary actions.
    /// … menu per Coda: album 查看歌手/专辑简介/切换平台/
    /// 下载全部 (AlbumDetailView.swift:235-251), playlist
    /// 歌单简介/排序方式/下载全部 (PlaylistDetailView
    /// .swift:351-390). Host gaps, no fake items: the host
    /// collection carries no description and no platform-
    /// switch data, so 简介/切换平台 never show; 查看歌手
    /// jumps by name (album subtitle / playlist first
    /// track), as the row menu does. Shuffle /
    /// select are Yingxia's and stay classic-only.
    private var isThisListQueue: Bool {
        viewModel.player.isCurrentQueue(
            trackIDs: displayedTracks.map(\.videoId))
    }

    /// 查看歌手 identity: an album's credited artist
    /// (subtitle); a playlist's creator is not an
    /// artist, so its first track's main artist.
    /// Neither: no row, never a dead one.
    private var menuArtistName: String? {
        let raw = collection.kind == .album
            ? collection.subtitle
            : tracks.first?.artist?.components(separatedBy: " / ").first
        let name = raw?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? nil : name
    }

    private var codaHeader: some View {
        AlohaCodaCollectionHeader(
            coverURL: apple?.artworkURL ?? collection.artworkURL,
            title: collection.title,
            subtitle: collection.subtitle ?? L.string(collection.kind == .album ? "collection.album" : "collection.playlist"),
            metadata: codaMetadata,
            filter: $filter,
            searchPlaceholderKey: collection.kind == .album ? "coda.searchInAlbum" : "coda.searchInPlaylist",
            searchDisabled: isLoading,
            isSaved: viewModel.isLikedSync(collection: collection),
            // Coda album canSave: supported + logged in +
            // !isLoading (AlbumDetailView.swift:225); host
            //收藏 is local (no login), so loading is the
            // only gate, plus isSaving while toggling
            // (PlaylistDetailHero.swift:476). Playlist
            // canSubscribe has no loading gate
            // (PlaylistDetailView.swift:421-424).
            canSave: !isSavingCollection
                && (collection.kind == .playlist || !isLoading),
            onToggleSaved: { toggleSaved() },
            canPlay: !displayedTracks.isEmpty,
            showsPause: isThisListQueue && viewModel.player.isPlaying,
            onPlay: {
                if isThisListQueue {
                    viewModel.player.togglePlayPause()
                } else {
                    playTracks(from: 0, in: displayedTracks)
                }
            },
            // Coda star/checkmark is .primary, no accent
            // tint (PlaylistDetailHero.swift:514,
            // Components.swift:485-499); the header tints
            // the saved checkmark with `accent`.
            shuffleFavoriteActions: true,
            motionQuery: collection.kind == .album
                ? AlohaDetailMotionQuery(
                    kind: .album, title: collection.title,
                    track: PlaylistTrack(
                        videoId: "motion-cover",
                        title: tracks.first?.title ?? collection.title,
                        artist: tracks.first?.artist ?? collection.subtitle,
                        durationSeconds: tracks.first?.durationSeconds,
                        coverURLString: nil, source: nil,
                        album: collection.title))
                : AlohaDetailMotionQuery(kind: .playlist,
                                         title: collection.title),
            canShuffle: !displayedTracks.isEmpty,
            onShuffle: { playShuffled(displayedTracks) },
            menuTint: viewModel.settingsStore.settings.themeAccent,
            accent: .primary,
            pageWidth: min(pageWidth, 1240),
            yingxiaCover: true
        ) {
            if let artist = menuArtistName {
                Button { pushedArtistName = artist } label: {
                    Label(L.string("coda.viewArtist"), menuIcon: "person.fill")
                }
            }
            AlohaCollectionSortMenu(sort: $sortOrder)
            if collection.platform != .local {
                Button { downloadMenuAction() } label: {
                    Label(L.string(downloadMenuState.labelKey),
                          menuIcon: downloadMenuState.icon)
                }
                .disabled(tracks.isEmpty)
            }
        }
        .padding(.bottom, usesIPadSplit ? 0 : 12)
    }

    var body: some View {
        exportPresentation
            .navigationDestination(isPresented: Binding(
                get: { pushedArtistName != nil },
                set: { if !$0 { pushedArtistName = nil } }
            )) {
                if let pushedArtistName {
                    MusicArtistView(name: pushedArtistName, viewModel: viewModel)
                }
            }
    }

    /// The export presentation chain (1.0.91): the share sheet,
    /// the failure alert, and the "Preparing to export…" card.
    /// Split out of `body` — the 1.0.90 additions pushed the
    /// already-huge body past the type-checker's reasonable-time
    /// limit (Build #361).
    private var exportPresentation: some View {
        collectionContent
        .sheet(item: $preparedExport) { export in
            ShareSheet(url: export.url)
                .onDisappear {
                    export.cleanup()
                    preparedExport = nil
                }
        }
        .alert(L.string("download.exportFailed"), isPresented: $showExportFailed) {
            Button(L.string("home.renameCancel"), role: .cancel) {}
        }
        // Coda removal confirm (DownloadedMusicView.swift:
        // 524-529); host removal keeps songs another saved
        // collection holds, so Coda's shared-song warning
        // would be false here and is not shown.
        .confirmationDialog(collection.title,
                            isPresented: $confirmsRemoveDownloads,
                            titleVisibility: .visible) {
            Button(L.string(collection.kind == .album
                            ? "coda.removeAlbumDownload"
                            : "coda.removePlaylistDownload"),
                   role: .destructive) { removeDownloads() }
            Button(L.string("home.renameCancel"), role: .cancel) {}
        }
        // Yingxia's "Preparing to export…" card
        // (`DownloadsView.swift:116-128`): the downloads
        // page's overlay, same shape.
        .overlay {
            if isPreparingExport {
                ZStack {
                    Color.black.opacity(0.18).ignoresSafeArea()
                    HStack(spacing: 12) {
                        AlohaLoadingMark(size: 28)
                        Text(L.string("downloads.exportPreparing")).font(.callout)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(radius: 12)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// batchNZ: Coda iPad split form
    /// (SongCollectionSplitPage, AlbumDetailView
    /// .swift:87 / PlaylistDetailView.swift:201),
    /// immersive pad idiom wide only; 默认 iPad
    /// stays Yingxia, Duo inner phone form.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: immersive,
            width: AlohaDetailPageWidth.safeWidth(fallback: pageWidth))
    }

    @Environment(\.alohaSplitColumns)
    private var splitColumns

    @ViewBuilder private var collectionRows: some View {
            if immersive, isLoading, tracks.isEmpty {
                // Coda MusicLibraryLoadingView skeleton rows
                // (AlbumDetailView.swift:124-130).
                VStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { _ in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(elementAccent.opacity(0.16))
                                .frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(elementAccent.opacity(0.16))
                                    .frame(width: 160, height: 14)
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(elementAccent.opacity(0.10))
                                    .frame(width: 100, height: 12)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 64)
                    }
                }
                .padding(.horizontal, 8)
                .accessibilityHidden(true)
            } else if isLoading, tracks.isEmpty {
                // Yingxia `MusicCollectionView`
                // (`MusicView.swift:881`): a bare spinner (Aloha: the Settings loading mark),
                // full width, 60 above and below — no label.
                AlohaLoadingMark(size: 28)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            } else if loadFailed, tracks.isEmpty {
                // (G4) Yingxia's `ErrorState` with summarized
                // error/details (`App/MusicView.swift:1057-1064`):
                // a failed load is retried from here, not by
                // leaving the page. There is no shared `ErrorState`
                // in this plugin, so the state is built here on the
                // search page's look (1.0.98 G8): the problem-tone
                // disc, title, message, Retry, and the details on
                // demand.
                collectionErrorState()
            } else if immersive, !tracks.isEmpty, displayedTracks.isEmpty {
                // Coda empty filter state
                // (AlbumDetailView.swift:98-102).
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(.tertiary)
                    Text(L.string("coda.noMatchingSongs")).font(.headline)
                    Text(L.string("coda.noMatchingSongsHint"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
            } else if !displayedTracks.isEmpty {
                AlohaSplitSongGrid(
                    count: displayedTracks.count,
                    spacing: immersive ? 1 : 2) { index in
                    let track = displayedTracks[index]
                    Group {
                        // (G1) Yingxia `MusicTrackRow`
                        // (`App/MusicView.swift:1070`): the row
                        // takes the picker, so a tap picks while the
                        // edit mode is on and plays otherwise
                        // (`MusicTrackRow.action`,
                        // `MusicSearchView.swift`). The long-press
                        // menu stays shut while picking — on iOS
                        // Yingxia's picking branch of the row's
                        // context menu is empty
                        // (`App/MusicView.swift:636-645`, as the
                        // search page does).
                        MusicTrackRow(track: track, viewModel: viewModel, index: index, picker: picker, pickable: displayedTracks,
                                      // 沉浸 专辑/歌单 detail rows take
                                      // the Coda song menu; 默认 keeps
                                      // Yingxia's (Jack 2026-12-22).
                                      menuContent: immersive
                                          ? AnyView(AlohaHostSongMenu(
                                              track: track, viewModel: viewModel,
                                              play: { playTracks(from: index, in: displayedTracks) }))
                                          : AnyView(MusicDownloadTrackMenu(
                                              track: track,
                                              viewModel: viewModel,
                                              player: player,
                                              downloadsStore: downloadsStore,
                                              play: { playTracks(from: index, in: displayedTracks) },
                                              remove: { removeDownload(track) },
                                              share: { share(track) }
                                          )),
                                      songMenuSpec: immersive ? AlohaHostSongMenu(
                                          track: track, viewModel: viewModel,
                                          play: { playTracks(from: index, in: displayedTracks) }).spec : nil,
                                      codaDetail: immersive,
                                      codaDivider: index + splitColumns < displayedTracks.count) {
                            playTracks(from: index, in: displayedTracks)
                        }
                        .padding(.horizontal, immersive ? 8 : 0)
                    }
                }
                    // (1.0.52) Yingxia's row rhythm
                    // (`MusicView.swift:387,521`): the LazyVStack
                    // holds the rows 2pt apart and a numbered row
                    // carries 10pt above and below, so cover to
                    // cover is 10 + 2 + 10 = 22pt — exactly Yingxia's.
                    // The List version faked the 2pt with 1pt of row
                    // inset top and bottom (10 + 1 + 1 + 10 = 22pt);
                    // the stack's own spacing is the 2pt now.
            }

            // Yingxia `MusicAppleAlbumAbout`
            // (`MusicAppleViews.swift:66-96`): after the songs, an
            // "About" title (`.title3.bold`) and the facts as
            // `.footnote` secondary, with 28 above. The facts are
            // the release date, the label and the genres
            // (`:83-86`); Apple's notes, label and copyright have
            // no port — the iTunes lookup returns none of them
            // (`AppleMusicCatalog.metadata` reads title/artist/
            // cover/release date/genre only) — so the section is
            // the title and the facts this plugin has (release
            // date, genre), and it is hidden when there is
            // neither (`MusicAppleAlbumAbout.shows`,
            // `:69`: notes/label/released non-nil).
            if let apple, apple.releaseDate != nil || apple.genre != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L.string("collection.about"))
                        .font(.title3.bold())
                    if let released = apple.releaseDate {
                        Text(String(format: L.string("collection.released"), Self.appleDate(released)))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let genre = apple.genre {
                        Text(genre)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 28)
                .padding(.horizontal, immersive ? 20 : 0)
            }
    }

    /// The page content without the export presentation chain
    /// (1.0.91).
    private var collectionContent: some View {
        // (1.0.52) Yingxia `MusicCollectionView`
        // (`MusicView.swift:1027-1028`): ScrollView +
        // LazyVStack, spacing `MusicLayout.rowSpacing` = 2
        // (`MusicView.swift:404`). This page was a List until
        // 1.0.52 — and the List row is what kept the header
        // title and details on one truncated line (Jack
        // 2026-12-08 23:16 HST, QQ playlist "粤语男声，把爱你哼
        // 成歌": ours "粤语男声，把爱…", Yingxia's 2 lines).
        // The 1.0.48 caps (title 3, details 4) ARE in the
        // binary — fresh-clone verified against main — and
        // every collection route renders this one view, yet on
        // device the text never wrapped; no clamp exists in
        // this file or its ancestors. The List is the single
        // structural deviation from Yingxia here, and the
        // 1.0.47 liked page proved the same List-row
        // measurement divergence on this device (its List row
        // measured ~361pt against the ScrollView's 434pt). With
        // Yingxia's container the text column gets a wrapping
        // width, so the caps go back to Yingxia's 2 and 3.
        Group {
            if usesIPadSplit {
                AlohaCodaIPadSplitPage {
                    codaHeader
                } content: {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        collectionRows
                    }
                }
            } else {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                // Yingxia `MusicCollectionView.header`
                // (`MusicView.swift:868-889`): the art row and
                // the button row in one VStack, spacing 18, with
                // 24 below the header. The art row is centered,
                // the art-to-text gap is `MusicLayout.gap * 1.4`
                // (14 * 1.4 = 19.6), the text stack spacing is 8,
                // the details are `.subheadline` with at most 3
                // lines, and the button row spacing is 10. The
                // cover's corner radius is `MusicArtwork`'s
                // default (`MusicMiniPlayer.swift:36`):
                // max(4, 150 * 0.12) = 18.
                if immersive {
                    codaHeader
                } else {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 19.6) {
                        // (G5) Yingxia `MusicLargeArtwork`
                        // (`App/MusicAppleViews.swift:99-135`): the
                        // source's cover shows at once and Apple's
                        // replaces it once loaded, so the cover never
                        // goes blank in between. Aloha's Apple copy
                        // is the iTunes 600px variant
                        // (`AppleMusicCatalog.largerArtwork`).
                        if let cover = apple?.artworkURL ?? collection.artworkURL {
                            AsyncImage(url: cover) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Color.secondary.opacity(0.2)
                            }
                            .frame(width: 150, height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        } else {
                            Image(systemName: collection.kind == .album ? "opticaldisc" : "music.note.list")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                                .frame(width: 150, height: 150)
                                .background(Color.secondary.opacity(0.2))
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L.string(collection.kind == .album ? "collection.album" : "collection.playlist"))
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(elementAccent)
                            Text(collection.title)
                                .font(.title2.bold())
                                // Yingxia's 2 (`MusicView.swift:1106`),
                                // restored in 1.0.52: the 1.0.48 cap of
                                // 3 was for the List row's narrower
                                // column, and it never made the text
                                // wrap — the List was the constraint,
                                // not the cap. In Yingxia's ScrollView
                                // container this title shows in 2 lines.
                                .lineLimit(2)
                            Text(detailsText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                // Yingxia's 3 (`MusicView.swift:1107`),
                                // restored in 1.0.52, same reason.
                                .lineLimit(3)
                        }
                    }
                    HStack(spacing: 10) {
                        Button {
                            playAll()
                        } label: {
                            ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                        }
                        // Yingxia `.controlButton(prominent:)`:
                        // the prominent Play button is tinted with
                        // the theme accent (`Brand.accent`).
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: elementAccent))
                        Button {
                            playShuffled()
                        } label: {
                            ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                        }
                        .buttonStyle(GlassButtonStyle())
                        // (G3) Yingxia's header
                        // (`App/MusicView.swift:1137`): "A local
                        // album is on this device already" — no
                        // Download button for local collections.
                        if collection.platform != .local {
                            // Yingxia `MusicDownloadButton`
                            // (`App/MusicDownloadsView.swift:505-530`,
                            // 36053c0): an icon-only control button —
                            // "Cache" (`arrow.down.circle`) until every
                            // song is saved or on its way, "Caching"
                            // (dotted circle) while they run, "Cached"
                            // (`checkmark.circle`) once every song is
                            // saved. The record is what makes it
                            // Cached: "Songs saved one by one before
                            // still leave the button on until the album
                            // or playlist is kept too" — the per-track
                            // lookup is the store (`localFileURL(for:)`,
                            // 1.0.77) plus the queue, so the old "no
                            // per-track lookup" note is gone with this
                            // version. Disabled while queued (which
                            // includes done).
                            Button {
                                downloadAll()
                            } label: {
                                Label(downloadButton.label, systemImage: downloadButton.systemImage)
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(GlassButtonStyle())
                            .disabled(downloadButton.disabled)
                            .accessibilityLabel(downloadButton.label)
                        }
                        // Yingxia `MusicCollectionLikeButton`
                        // (`MusicView.swift:660`, iconOnly):
                        // heart / heart.fill in a control button,
                        // no colour of its own.
                        Button {
                            Task { await viewModel.toggleLike(collection: collection) }
                        } label: {
                            Label(L.string(viewModel.isLikedSync(collection: collection) ? "favorites.unlike" : "favorites.like"), systemImage: viewModel.isLikedSync(collection: collection) ? "heart.fill" : "heart")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(GlassButtonStyle())
                        .accessibilityLabel(L.string(viewModel.isLikedSync(collection: collection) ? "favorites.unlike" : "favorites.like"))
                        // (G1) Yingxia's header
                        // (`App/MusicView.swift:1139`): `if
                        // !picker.active { MusicSelectButton(picker:
                        // picker).labelStyle(.iconOnly).controlButton()
                        // }`. Hidden while picking: the bar's Done
                        // ends the mode instead. `GlassButtonStyle()`
                        // is Aloha's `.controlButton()`; the
                        // accessibility label is the iOS form of
                        // `.help` — the cached page's shape
                        // (`MusicDownloadsView.swift:347-351`).
                        if !picker.active {
                            MusicSelectButton(picker: picker)
                                .labelStyle(.iconOnly)
                                .buttonStyle(GlassButtonStyle())
                                .accessibilityLabel(L.string("picker.select"))
                        }
                    }
                    // Yingxia's header button row takes
                    // `.fixedSize()` (`MusicView.swift:1124`): in
                    // the ScrollView it measures at ideal width,
                    // as the liked page's header does since 1.0.48
                    // (Jack's 1.0.47 report). The 1.0.44 hazard was
                    // a List row; this page is a ScrollView now.
                    .fixedSize()
                    .disabled(tracks.isEmpty)
                }
                // (1.0.47) The 24pt below the header that Yingxia's
                // `MusicCollectionView.header` carries
                // (`MusicView.swift:868-889`). Header to first
                // numbered row is 24 + 2 (stack spacing) + 10 (the
                // row's own padding) = 36pt, exactly Yingxia's
                // 24 + 2 + 10 = 36pt — the List version measured
                // 37pt (its 1pt row insets stood in for the 2pt
                // stack spacing).
                .padding(.bottom, 24)
                }
                // NO "+ 保存到收藏歌单" row (1.0.44): Yingxia's
                // `MusicCollectionView` body (`MusicView.swift:871-895`)
                // has header, loading spinner, error state, tracks and
                // About — no save row. Saving a collection exists in
                // Yingxia only behind a DEBUG flag (`qaMusicSaveCollection`,
                // `MusicView.swift:921-924`). The collection can still be
                // liked (heart) and its tracks downloaded (Download) — the
                // row was invented UI with no Yingxia source, so it goes.
            // (1.0.52) No List any more: a ScrollView has no
            // separators or row backgrounds to clear, so the
            // `.listRowBackground` / `.listRowSeparator`
            // modifiers are gone with it — and no white boxes,
            // as in Yingxia's ScrollView page
            // (`MusicCollectionView`, MusicView.swift:854).

            collectionRows
        }
        // Yingxia `pageContainer` (`GlassKit.swift:735-740`): 16pt
        // on all sides, content capped at 1240pt wide — same as
        // the liked page since 1.0.47.
        .padding(immersive ? 0 : 16)
        // Pinned to the measured scroll viewport
        // (the ScrollView's safe-area width),
        // capped at Yingxia's 1240. containerRelativeFrame
        // measured the WINDOW, and maxWidth alone inside
        // the ScrollView did the same on Duo: the column
        // centred in the narrower viewport, shifted left
        // with an empty strip on the right (Jack
        // 2026-12-25 artist page). The hero cover bleeds
        // to the window edges by offset only, never by
        // layout width.
        .frame(width: min(AlohaDetailPageWidth.clamped(pageWidth), 1240))
        .frame(maxWidth: .infinity,
               alignment: pageWidth > 1240 ? .center : .leading)
        }
            }
        }
        // 沉浸 album/playlist search drawer: open
        // scrolled past the search row, cover top
        // shifted up hiding it, pull down to reveal
        // (Jack 2026-12-25 20:30 HST video).
        .alohaDetailSearchDrawer(filter: $filter, enabled: immersive && !usesIPadSplit)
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
        // The theme canvas (1.0.35, Yingxia `screenBackdrop`):
        // the ScrollView sits on it directly — no List, so no
        // opaque section cards and no separators to clear.
        // (1.0.52) The `.listStyle` / `.listSectionSpacing` /
        // `.scrollContentBackground` modifiers are gone with the
        // List; the stack's own spacing is the 2pt now.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !immersive { ThemeBackdrop(settings: viewModel.settingsStore.settings) }
        }
        // Jack 2026-12-26 17:31 HST: every immersive
        // page uses the Yingxia Discover cover form.
        .alohaYingxiaDetailCover(
            coverURL: apple?.artworkURL ?? collection.artworkURL,
            motionQuery: immersive ? (collection.kind == .album
                ? AlohaDetailMotionQuery(
                    kind: .album, title: collection.title,
                    track: PlaylistTrack(
                        videoId: "motion-cover",
                        title: tracks.first?.title ?? collection.title,
                        artist: tracks.first?.artist ?? collection.subtitle,
                        durationSeconds: tracks.first?.durationSeconds,
                        coverURLString: nil, source: nil,
                        album: collection.title))
                : AlohaDetailMotionQuery(kind: .playlist,
                                         title: collection.title)) : nil,
            pageWidth: min(pageWidth, 1240),
            enabled: immersive && !usesIPadSplit,
            // batchQP: host album/playlist
            // takes the artist foot framework.
            wideFootFrosted: true)
        .navigationTitle(immersive ? "" : collection.title)
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: viewModel.player)
        // 沉浸 landscape Cover Flow (Coda AlbumDetailView
        // .swift:58 / PlaylistDetailView.swift:142: album
        // and playlist details publish their songs
        // unconditionally; PhoneCoverFlow.swift:82-85,
        // 157-176 a detail row whatever tab pushed it).
        // This host collection page — the page a
        // favourited playlist/album opens into — never
        // published, so landscape inside it had no Cover
        // Flow (Jack 2026-12-14). Song covers fall back
        // to the collection cover (Coda PhoneFlowSongs
        // .cover, PhoneCoverFlow.swift:91-92); loading
        // shows the row's loading state, a failed load
        // does not (AlbumDetailView.swift:58
        // `isLoading && errorMessage == nil`).
        .alohaPhoneCoverFlow(
            title: collection.title,
            items: displayedTracks.enumerated().map { index, track in
                AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                   coverURL: track.coverURLString.flatMap(URL.init(string:))
                                       ?? apple?.artworkURL ?? collection.artworkURL,
                                   title: track.title, subtitle: track.displayArtist ?? "")
            },
            isLoading: isLoading && !loadFailed,
            settings: viewModel.settingsStore.settings,
            player: viewModel.player, current: nil,
            isDetail: true, isSongList: true, allowsEmpty: true,
            onPlay: { playTracks(from: $0, in: displayedTracks) })
        // (G1) The edit mode's bar while the picker is active —
        // Yingxia `.musicPickerBar(picker, tracks: tracks)`
        // (`App/MusicView.swift:1083`): pinned to the bottom of
        // the page. Applied after the player inset, so the strip
        // sits at the very bottom with the picker bar above it —
        // the search page's order (1.0.98).
        .musicPickerBar(picker, tracks: displayedTracks, viewModel: viewModel, player: player)
        .task {
            await loadTracks()
            await loadAppleEnrichment()
        }
    }

    // MARK: Load

    /// The collection's own catalog. Yingxia
    /// `MusicSearchModel.source(for:)`
    /// (`Sources/TVCore/MusicSearchModel.swift:67-79`): the
    /// listener's own servers and folders open like any
    /// catalog's (`ownSource`, `:74-79`) — a server album or
    /// playlist through `MusicServerCatalog`, a local one
    /// through `MusicLocalCatalog` — and the rest through the
    /// search catalogs. A chart is a QQ playlist whose tracks
    /// come from the chart endpoint (see
    /// QQMusicCatalog.tracks(of:)).
    private var source: (any MusicCollectionSource)? {
        // Own libraries always host-served; QQ/NetEase
        // collections come from a real channel plugin in
        // `loadTracks`, else the host Yingxia catalog behind
        // the added tvbox official source (Jack 2026-12-14
        // 15:44 HST).
        switch collection.platform {
        case .server: return MusicServerCatalog()
        case .local: return MusicLocalCatalog()
        case .qq, .netease:
            return AlohaChannelPlugin.hostAvailable(collection.platform.rawValue)
                ? AlohaChannelPlugin.hostCollectionSource(collection.platform) : nil
        case .kuwo, .migu, .ext: return nil
        }
    }

    private func loadTracks() async {
        // Real channel plugin present → it reads the
        // collection (catalog@1.getPlaylistDetail /
        // getAlbumDetail); absent → the host catalog source
        // below, behind the official-source gate.
        if let plugin = AlohaChannelPlugin.platform(collection.platform.rawValue) {
            guard !isLoading else { return }
            isLoading = true; loadError = nil
            defer { isLoading = false }
            do {
                if collection.kind == .playlist {
                    tracks = try await AlohaChannelPlugin.playlistTracks(
                        collection.platform.rawValue, playlistId: collection.collectionID).tracks
                } else {
                    let album = AlohaPluginAlbum(
                        id: collection.collectionID, title: collection.title,
                        artistName: collection.subtitle ?? "",
                        coverURL: collection.artworkURLString.flatMap(URL.init(string:)),
                        trackCount: collection.trackCount, releaseType: nil,
                        releaseDateMS: nil,
                        provider: AlohaChannelPlugin.providerID(collection.platform.rawValue))
                    let songs = try await plugin.albumSongs(album)
                    AlohaPluginSongRegistry.shared.remember(songs)
                    // Same track shape the channel plugin's
                    // playlist path returns (AlohaChannelPlugin
                    // .track): the channel's own source/id, so
                    // playback and labels stay the channel's.
                    tracks = songs.map { song in
                        var albumIDs: [MusicPlatform: String]?
                        if let albumID = song.data["albumMid"]?.string
                            ?? song.data["albumId"]?.string, !albumID.isEmpty {
                            albumIDs = [collection.platform: albumID]
                        }
                        return PlaylistTrack(
                            videoId: song.id, title: song.title,
                            artist: song.artists.isEmpty ? nil : song.artists,
                            durationSeconds: song.duration > 0 ? song.duration : nil,
                            coverURLString: song.coverURL?.absoluteString,
                            source: PlaylistSource(rawValue: collection.platform.rawValue),
                            catalogIDs: [collection.platform: song.id],
                            album: song.album.isEmpty ? nil : song.album,
                            albumIDs: albumIDs)
                    }
                }
                if tracks.isEmpty, let source {
                    tracks = (try? await source.tracks(of: collection)) ?? []
                }
                loadFailed = tracks.isEmpty
            } catch {
                if let source, let host = try? await source.tracks(of: collection),
                   !host.isEmpty {
                    tracks = host; loadFailed = false; loadError = nil
                } else {
                    loadFailed = true
                    loadError = error.localizedDescription
                }
            }
            return
        }
        // No catalog serves this platform's collections (Kuwo /
        // Migu / extensions have search only, no collection
        // endpoint): that is a failed load, not a silent empty
        // list — the error state above says so.
        guard let source else {
            loadFailed = true
            loadError = nil
            return
        }
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            tracks = try await source.tracks(of: collection)
            // (1.0.54, Task G) An empty answer is a failed load, not
            // an empty page: the body below has no branch for
            // empty+idle, so it used to render the header and
            // nothing else — the blank page Jack reported.
            loadFailed = tracks.isEmpty
        } catch {
            // (G4) Yingxia `MusicCollectionView.load`
            // (`App/MusicView.swift:1147-1155`): the error is kept
            // for the ErrorState, not just a flag.
            loadFailed = true
            loadError = error.localizedDescription
        }
    }

    /// The failed-load state (G4) — Yingxia `ErrorState`
    /// (`App/MusicView.swift:1057-1064`): title, summarized
    /// message, details on demand, Retry, busy while loading.
    /// Built on the search page's look (1.0.98 G8): the
    /// problem-tone disc, title, message, Retry, and the details
    /// on demand — there is no shared `ErrorState` in this
    /// plugin.
    private func collectionErrorState() -> some View {
        let shown = Self.summarizeFailure(loadError ?? "", fallback: L.string("search.failedMessage"))
        let amber = viewModel.settingsStore.settings.themeAmber
        return VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 76 * 0.4, weight: .semibold))
                .foregroundStyle(amber)
                .frame(width: 76, height: 76)
                .glassSurface(.regular.tint(amber.opacity(0.08)), in: Circle())
                .accessibilityHidden(true)
                .padding(.bottom, 6)
            VStack(spacing: 6) {
                Text(L.string("collection.loadFailed"))
                    .font(.system(size: 20, weight: .semibold))
                Text(shown.message)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            Button { Task { await loadTracks() } } label: {
                Label(L.string("collection.retry"), systemImage: "arrow.clockwise").padding(.horizontal, 12)
            }
            .buttonStyle(GlassButtonStyle())
            .padding(.top, 6)
            .disabled(isLoading)
            if !shown.details.isEmpty {
                VStack(spacing: 12) {
                    Button { withAnimation(.smooth(duration: 0.25)) { showsLoadDetails.toggle() } } label: {
                        HStack(spacing: 6) {
                            Text(L.string(showsLoadDetails ? "search.hideDetails" : "search.showDetails"))
                            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).rotationEffect(.degrees(showsLoadDetails ? 180 : 0))
                        }
                        .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassSurface(.regular.interactive(), in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    if showsLoadDetails {
                        ScrollView {
                            Text(shown.details).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                                .padding(16)
                        }
                        .frame(maxHeight: 180)
                        .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .frame(maxWidth: 560)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
    }

    /// Yingxia `ErrorPresentation.summarize`
    /// (`Sources/TVCore/ErrorPresentation.swift:18-32`): a
    /// concise specific reason goes on the card; multi-line or
    /// oversized text stays behind "Show details". A single line
    /// of 220 characters or fewer IS the message, with no
    /// details; otherwise the card shows the first line
    /// (truncated to 219 + "…") and the full text is the
    /// details. Same copy as the search page's
    /// `summarizeFailure` (1.0.98 G8).
    private static func summarizeFailure(_ raw: String, fallback: String) -> (message: String, details: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (fallback, "") }
        let lines = trimmed.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else { return (fallback, "") }
        if lines.count == 1, first.count <= 220 {
            return (first, "")
        }
        let summary = first.count > 220 ? String(first.prefix(219)) + "…" : first
        return (summary, trimmed)
    }

    /// Apple Music metadata for an album: the first album match
    /// for "title artist". Best effort — a miss simply leaves
    /// the header as it is. Yingxia loads it for every album
    /// (`App/MusicView.swift:1101-1102`), not only one missing
    /// a year: the About section's release date and the header's
    /// sharper Apple cover need it even when the collection
    /// already carries a year. The match must be the same album
    /// (Yingxia's `cover()` guard): a compilation or live album
    /// with a similar name must not stand in for the studio
    /// album, so the title has to match after normalizing (the
    /// search already ranks by title).
    private func loadAppleEnrichment() async {
        // Apple metadata through its channel plugin, else
        // the host Apple catalog behind the gate; neither,
        // header stays as is.
        guard AlohaChannelPlugin.isAvailable("apple"),
              collection.kind == .album else { return }
        let query = ([collection.title] + [collection.subtitle].compactMap { $0 }).joined(separator: " ")
        guard !query.isEmpty else { return }
        let matches = (try? await AlohaChannelPlugin.appleAlbums(query: query)) ?? []
        let wanted = SourcedSearch.normalize(collection.title)
        if let match = matches.first(where: { SourcedSearch.normalize($0.title) == wanted }) {
            apple = match
        }
    }

    /// Apple's `2003-07-31` as the viewer writes dates; a year
    /// alone stays a year — Yingxia
    /// `MusicAppleAlbumAbout.date`
    /// (`App/MusicAppleViews.swift:89-92`). Aloha's iTunes
    /// lookup already trims the release date to ten characters
    /// (`AppleMusicCatalog.metadata`).
    private static func appleDate(_ text: String) -> String {
        guard let date = try? Date(text, strategy: Date.ISO8601FormatStyle().year().month().day()) else { return text }
        return date.formatted(date: .long, time: .omitted)
    }

    // MARK: Play / save / download

    /// Star toggle (Coda toggleSubscribe,
    /// AlbumDetailView.swift:278-296 /
    /// PlaylistDetailView.swift:427-444): state flips in
    /// the published favorites as soon as the store
    /// answers; an unchanged state means the store failed
    /// (toggleLike swallows its error) and toasts
    /// 操作失败, Coda's error toast. Album success toasts
    /// 已收藏专辑/已取消收藏; playlist success is silent,
    /// as in Coda.
    private func toggleSaved() {
        guard !isSavingCollection else { return }
        let wasSaved = viewModel.isLikedSync(collection: collection)
        isSavingCollection = true
        Task {
            await viewModel.toggleLike(collection: collection)
            isSavingCollection = false
            let isSaved = viewModel.isLikedSync(collection: collection)
            if isSaved == wasSaved {
                AlohaPluginToastCenter.shared.show(L.string("coda.actionFailed"))
            } else if collection.kind == .album {
                AlohaPluginToastCenter.shared.show(
                    L.string(isSaved ? "coda.albumSaved"
                             : "coda.library.unsubscribed"))
            }
        }
    }

    /// … menu download state (Coda DownloadCollection
    /// Button title/icon, DownloadedMusicView.swift:
    /// 478-483, 506-508).
    private var downloadMenuState: AlohaCollectionDownloadState {
        AlohaCollectionDownloadState.state(
            tracks: tracks, isSaved: isSaved,
            queue: player.downloadQueue,
            removal: collection.kind == .album ? .removeAlbum : .removePlaylist)
    }

    private func downloadMenuAction() {
        switch downloadMenuState {
        case .downloadAll, .resume:
            downloadAll()
        case .stop:
            // Coda cancelCollection(owner): only this
            // collection's pending songs stop.
            player.downloadQueue?.remove(tracks.map(\.videoId))
        case .removeAlbum, .removePlaylist:
            confirmsRemoveDownloads = true
        }
    }

    /// Remove this collection's downloads (Coda removal,
    /// DownloadedMusicView.swift:506-529): with a saved
    /// record, songs another saved collection keeps stay;
    /// without one (songs saved one by one), this list's
    /// songs are deleted.
    private func removeDownloads() {
        let hadRecord = downloadsStore.collection(id: collection.id) != nil
        let doomed = downloadsStore.removeCollection(id: collection.id)
        let ids = hadRecord ? doomed : tracks.map(\.videoId)
        player.downloadQueue?.remove(ids)
        for trackID in ids {
            if let saved = downloadsStore.tracks.first(where: { $0.id == trackID }) {
                try? downloadsStore.delete(saved)
            }
        }
        downloadsStore.refresh()
    }

    private func playAll() {
        playTracks(from: 0)
    }

    /// Shuffle play (1.0.42): the whole list is shuffled, first
    /// track random — Yingxia `MusicQueue.shuffled(tracks)`
    /// (`MusicQueue.swift:22-26`). (The old version played track
    /// 0 first and only shuffled the rest.)
    private func playShuffled(_ list: [PlaylistTrack]? = nil) {
        let tracks = list ?? tracks
        guard !tracks.isEmpty else { return }
        let playlist = SavedPlaylist(
            playlistId: "collection-\(collection.id)",
            title: collection.title,
            sourceInput: "",
            isComplete: true,
            tracks: tracks,
            source: tracks.first?.source
        )
        viewModel.player.playShuffled(playlist: playlist, collection: collection)
    }

    private func playTracks(from index: Int, in list: [PlaylistTrack]? = nil) {
        let tracks = list ?? tracks
        guard !tracks.isEmpty, tracks.indices.contains(index) else { return }
        let playlist = SavedPlaylist(
            playlistId: "collection-\(collection.id)",
            title: collection.title,
            sourceInput: "",
            isComplete: true,
            tracks: tracks,
            source: tracks.first?.source
        )
        viewModel.player.play(playlist: playlist, at: index, collection: collection)
    }

    /// The Download button's label, icon and disabled state —
    /// Yingxia `MusicDownloadButton`
    /// (`App/MusicDownloadsView.swift:505-530`, 36053c0):
    /// `kept` is whether this album/playlist was downloaded
    /// from its page (a record exists); `queued` is every song
    /// saved or on its way with none failed; `done` is every
    /// song saved. Cached and Caching disable the button; Cache
    /// does not.
    private var downloadButton: (label: String, systemImage: String, disabled: Bool) {
        let kept = downloadsStore.collection(id: collection.id) != nil
        var allSaved = true
        var allAccounted = true
        var anyFailed = false
        for track in tracks {
            if isSaved(track) { continue }
            allSaved = false
            if let item = player.downloadQueue?.item(id: track.videoId) {
                if item.status == .failed { anyFailed = true }
            } else {
                allAccounted = false
            }
        }
        let queued = kept && !tracks.isEmpty && allAccounted && !anyFailed
        let done = queued && allSaved
        if done { return (L.string("downloads.cached"), "checkmark.circle", true) }
        if queued { return (L.string("downloads.caching"), "arrow.down.circle.dotted", true) }
        return (L.string("collection.download"), "arrow.down.circle", false)
    }

    /// Whether a track is saved (G8). The probe-gated
    /// `localFileURL(for:)` answers it for entries saved since
    /// 1.0.90; entries saved before 1.0.90 record no probe
    /// (`DownloadedTrack.probe` nil,
    /// `DownloadsStore.swift:67-69`), so that lookup misses
    /// them and the button used to offer a re-download instead
    /// of "Cached". Yingxia's `MusicDownloadButton`
    /// (`App/MusicDownloadsView.swift:505-530`) counts every
    /// download-library item, probe or not — so a record whose
    /// file is on disk counts as saved here too.
    private func isSaved(_ track: PlaylistTrack) -> Bool {
        if downloadsStore.localFileURL(for: track) != nil { return true }
        guard let saved = downloadsStore.tracks.first(where: { $0.id == track.videoId }) else { return false }
        return FileManager.default.fileExists(atPath: downloadsStore.fileURL(for: saved).path)
    }

    /// Enqueue every track not saved yet, in order, and remember
    /// the collection (1.0.78): `download(track:)` only queues
    /// now, so this loop returns at once and the queue fetches
    /// two at a time. A single failure only marks that song
    /// failed in the queue; the rest still download. Yingxia
    /// `MusicDownloadLibrary.download(_:from:)`
    /// (`Sources/TVCore/MusicDownloads.swift:106-122`): the
    /// collection is recorded first, then songs already saved
    /// are skipped — failed and paused ones are tried again by
    /// `enqueue` itself (`DownloadQueue.enqueue`).
    private func downloadAll() {
        downloadsStore.recordCollection(collection, trackIDs: tracks.map(\.videoId))
        Task {
            for track in tracks {
                // (G8) Already saved is skipped, including the
                // pre-1.0.90 entries `isSaved` counts — a record
                // whose file is on disk must not re-download.
                guard !isSaved(track) else { continue }
                await viewModel.player.download(track: track)
            }
        }
    }

    /// Remove one saved song from the cache, or cancel one on
    /// its way — the same path as the downloads page's row menu
    /// (`MusicDownloadsView`'s `removeDownload`): stop its
    /// transfer, then delete the file; the store prunes the
    /// collections and the covers.
    private func removeDownload(_ track: PlaylistTrack) {
        player.downloadQueue?.remove([track.videoId])
        if let saved = downloadsStore.tracks.first(where: { $0.id == track.videoId }) {
            try? downloadsStore.delete(saved)
        }
    }

    /// Export a downloaded file (Yingxia `exportAction`,
    /// `App/MusicDownloadsView.swift:288-300`): only a finished
    /// file exports; the share sheet gets a prepared copy, never
    /// the cache file itself.
    private func share(_ track: PlaylistTrack) {
        guard !isPreparingExport,
              let saved = downloadsStore.tracks.first(where: { $0.id == track.videoId }) else { return }
        isPreparingExport = true
        Task {
            do {
                let prepared = try downloadsStore.prepareExport(
                    for: saved, untitled: L.string("downloads.exportUntitled"))
                isPreparingExport = false
                preparedExport = prepared
            } catch {
                isPreparingExport = false
                showExportFailed = true
            }
        }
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
        playTracks(from: index)
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            if viewModel.player.currentTrack?.videoId == track.videoId {
                viewModel.player.openMusicVideo()
            }
        }
    }
}

// MARK: - 沉浸 collection … menu shared pieces

/// Coda `PlaylistTrackSort` (PlaylistTrackSort.swift:3-26)
/// for host `PlaylistTrack` lists: 添加时间（由新到旧） is
/// the loaded order, 由旧到新 its reverse, then 歌曲名/
/// 专辑名/歌手名 by localizedStandardCompare, stable on
/// ties. (The plugin detail page keeps its own private
/// copy for `AlohaPluginSong` in AlohaPluginBrowse.swift.)
enum AlohaCollectionSort: String, CaseIterable {
    case addedNewestFirst, addedOldestFirst, songName, albumName, artistName

    var labelKey: String {
        switch self {
        case .addedNewestFirst: "coda.sort.addedNewest"
        case .addedOldestFirst: "coda.sort.addedOldest"
        case .songName: "coda.sort.songName"
        case .albumName: "coda.sort.albumName"
        case .artistName: "coda.sort.artistName"
        }
    }

    func sorted(_ tracks: [PlaylistTrack]) -> [PlaylistTrack] {
        let name: (PlaylistTrack) -> String
        switch self {
        case .addedNewestFirst: return tracks
        case .addedOldestFirst: return Array(tracks.reversed())
        case .songName: name = { $0.title }
        case .albumName: name = { $0.album ?? "" }
        case .artistName: name = { $0.displayArtist ?? "" }
        }
        return tracks.enumerated().sorted {
            let comparison = name($0.element)
                .localizedStandardCompare(name($1.element))
            return comparison == .orderedSame
                ? $0.offset < $1.offset
                : comparison == .orderedAscending
        }.map(\.element)
    }
}

/// Coda 排序方式 submenu (PlaylistDetailView.swift:
/// 375-384): inline picker, arrow.up.arrow.down label.
struct AlohaCollectionSortMenu: View {
    @Binding var sort: AlohaCollectionSort

    var body: some View {
        Menu {
            Picker(L.string("coda.sort"), selection: $sort) {
                ForEach(AlohaCollectionSort.allCases, id: \.self) { order in
                    Text(L.string(order.labelKey)).tag(order)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(L.string("coda.sort"), menuIcon: "arrow.up.arrow.down")
        }
    }
}

extension AlohaCollectionSort {
    /// The sort submenu as a UIMenu for the
    /// auxiliary-bar \u2026 button: same cases and
    /// wording as AlohaCollectionSortMenu, current
    /// order checkmarked (Jack 2026-12-25 one tap).
    static func uiMenu(selection: Binding<AlohaCollectionSort>) -> UIMenu {
        UIMenu(title: L.string("coda.sort"),
               image: MenuIcon.uiImage("arrow.up.arrow.down"),
               children: allCases.map { order in
                   UIAction(title: L.string(order.labelKey),
                            state: selection.wrappedValue == order
                                ? .on : .off) { _ in
                       selection.wrappedValue = order
                   }
               })
    }
}

/// Coda `DownloadCollectionButton` menu state
/// (DownloadedMusicView.swift:466-483, 506-508): active
/// （停止下载/stop.circle) over resumable （继续下载/
/// arrow.down.circle) over complete （移除专辑·歌单下载/
/// checkmark.circle) over 下载全部 (arrow.down.circle).
/// Queued counts as in progress (DownloadModels.swift:30);
/// paused/failed can resume (:31).
enum AlohaCollectionDownloadState {
    case downloadAll, stop, resume, removeAlbum, removePlaylist

    var labelKey: String {
        switch self {
        case .downloadAll: "coda.downloadAll"
        case .stop: "coda.stopDownload"
        case .resume: "coda.menu.resumeDownload"
        case .removeAlbum: "coda.removeAlbumDownload"
        case .removePlaylist: "coda.removePlaylistDownload"
        }
    }

    var icon: String {
        switch self {
        case .stop: "stop.circle"
        case .removeAlbum, .removePlaylist: "checkmark.circle"
        case .downloadAll, .resume: "arrow.down.circle"
        }
    }

    @MainActor static func state(tracks: [PlaylistTrack],
                      isSaved: (PlaylistTrack) -> Bool,
                      queue: DownloadQueue?,
                      removal: AlohaCollectionDownloadState)
        -> AlohaCollectionDownloadState {
        let pending = tracks.compactMap { queue?.item(id: $0.videoId) }
        if pending.contains(where: { $0.status == .queued || $0.isActive }) {
            return .stop
        }
        if pending.contains(where: { $0.status == .paused || $0.status == .failed }) {
            return .resume
        }
        if !tracks.isEmpty, tracks.allSatisfy(isSaved) {
            return removal
        }
        return .downloadAll
    }
}
