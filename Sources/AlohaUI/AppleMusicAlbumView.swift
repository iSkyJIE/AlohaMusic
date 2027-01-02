import UIKit
import SwiftUI

// MARK: - Apple Music album page (metadata only, 1.0.9 spec §5)
//
// The tracks of one Apple Music album, from the iTunes Lookup API.
// Header (Yingxia `MusicCollectionView.header`,
// MusicView.swift:868-889): 150pt cover, purple "Album" kind
// word, title .title2.bold (at most 2 lines), a details line
// (.subheadline, at most 3 lines: artist · year · genre · track
// count). Metadata only: the rows show title, track number and
// duration, but there is no play action — Apple Music audio needs
// MusicKit, which this plugin does not have (see
// AppleMusicCatalog). The rows are numbered with the row's
// position, as Yingxia numbers collection tracks
// (`MusicView.swift:893`: `number: index + 1`). A song's album
// opens here from the search page's Apple Music section.

struct AppleMusicAlbumView: View {
    let metadata: AppleMusicMetadata
    @ObservedObject var viewModel: AlohaViewModel
    @State private var tracks: [AppleMusicMetadata] = []
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var filter = ""
    /// 查看歌手 local destination (see
    /// MusicCollectionView.pushedArtistName).
    @State private var pushedArtistName: String?
    /// Measured scroll viewport width; content column
    /// pinned to it (see body).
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
    /// 沉浸: Coda album interface (Jack 2026-12-16);
    /// 经典 keeps Yingxia's album page. Metadata only:
    /// the action row shows for the … menu's 查看歌手
    /// (the one Coda album item that truly connects,
    /// AlbumDetailView.swift:236-240); star and play
    /// stay disabled — no Apple subscription backend
    /// (Coda canSave needs support + login, :225) and
    /// no audio to play. 专辑简介/切换平台/下载全部
    /// have no host data, so no fake items.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    private var displayedTracks: [AppleMusicMetadata] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard immersive, !query.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.displayArtist ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    /// The details line: artist · year · genre · track count.
    private var detailsText: String {
        var parts: [String] = []
        if let artist = metadata.artist, !artist.isEmpty {
            parts.append(artist)
        }
        if let year = metadata.year {
            parts.append(year)
        }
        if let genre = metadata.genre {
            parts.append(genre)
        }
        if let count = metadata.trackCount {
            parts.append(String(format: L.string("home.tracksCount"), count))
        }
        return parts.joined(separator: " · ")
    }

    /// batchNZ: Coda iPad split form
    /// (SongCollectionSplitPage, AlbumDetailView
    /// .swift:87), immersive pad idiom wide only.
    private var usesIPadSplit: Bool {
        AlohaCodaIPadLayout.usesSplit(
            immersive: immersive,
            width: AlohaDetailPageWidth.safeWidth(fallback: pageWidth))
    }

    @Environment(\.alohaSplitColumns)
    private var splitColumns

    private var codaHeader: some View {
                    AlohaCodaCollectionHeader(
                        coverURL: metadata.artworkURL,
                        title: metadata.title,
                        subtitle: metadata.artist ?? L.string("collection.album"),
                        metadata: [metadata.year, metadata.genre,
                                   metadata.trackCount.map { String(format: L.string("coda.songCount"), $0) }]
                            .compactMap { $0 }.joined(separator: " · "),
                        filter: $filter,
                        searchPlaceholderKey: "coda.searchInAlbum",
                        searchDisabled: isLoading,
                        isSaved: false, canSave: false,
                        canPlay: false,
                        // No play/shuffle/save backend here, so
                        // no action row; 查看歌手 rides the
                        // auxiliary-bar … menu (Jack 2026-12-24).
                        showsActions: false,
                        shuffleFavoriteActions: true,
                        motionQuery: AlohaDetailMotionQuery(
                            kind: .album, title: metadata.title,
                            track: PlaylistTrack(
                                videoId: "motion-cover",
                                title: metadata.title,
                                artist: metadata.artist,
                                durationSeconds: nil,
                                coverURLString: nil, source: nil,
                                album: metadata.title)),
                        menuTint: viewModel.settingsStore.settings.themeAccent,
                        accent: .primary,
                        pageWidth: min(pageWidth, 1240),
                        yingxiaCover: true
                    ) {
                        if let artist = metadata.artist, !artist.isEmpty {
                            Button { pushedArtistName = artist } label: {
                                Label(L.string("coda.viewArtist"),
                                      menuIcon: "person.fill")
                            }
                        }
                    }
                    .padding(.bottom, usesIPadSplit ? 0 : 12)
    }

    @ViewBuilder private var albumRows: some View {
            if isLoading, tracks.isEmpty {
                // Yingxia `MusicCollectionView`
                // (`MusicView.swift:881`): a bare spinner (Aloha: the Settings loading mark),
                // full width, 60 above and below — no label.
                AlohaLoadingMark(size: 28)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            } else if loadFailed, tracks.isEmpty {
                Label(L.string("collection.loadFailed"), systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                // Yingxia shows an `ErrorState` with retry
                // (`MusicView.swift:878-884`): a failed load
                // is retried from here, not by leaving the page.
                Button(L.string("collection.retry")) {
                    Task { await loadTracks() }
                }
            } else if immersive, !tracks.isEmpty, displayedTracks.isEmpty {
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
                        // Yingxia `MusicTrackRow` (`MusicView.swift:473`), numbered form: number
                        // `.subheadline` monospacedDigit secondary in an art×0.6 column, title
                        // `.headline`, subtitle `.subheadline` secondary (artist only on numbered rows),
                        // duration `.subheadline` monospaced with a hidden "00:00", row
                        // `.padding(.vertical, 10)`. (Apple metadata tracks carry no audio, so there is
                        // no activity mark or heart here.) The number is always the row's position
                        // (Yingxia `MusicView.swift:893`: `number: index + 1`), never the iTunes track
                        // number — that one repeats across discs.
                        HStack(spacing: immersive ? 12 : 14) {
                            if immersive {
                                Group {
                                    if let cover = metadata.artworkURL {
                                        AsyncImage(url: cover) { image in image.resizable().scaledToFill() }
                                            placeholder: { Color.secondary.opacity(0.2) }
                                    } else {
                                        Image(systemName: "music.note")
                                            .background(Color.secondary.opacity(0.2))
                                    }
                                }
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            } else {
                            Text("\(index + 1)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 48 * 0.6, alignment: .trailing)
                            }
                            VStack(alignment: .leading, spacing: immersive ? 4 : 3) {
                                Text(track.title)
                                    .font(immersive ? .body.weight(.medium) : .headline)
                                    .lineLimit(1)
                                if let artist = track.displayArtist {
                                    Text(artist)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            if let duration = track.durationSeconds {
                                ZStack(alignment: .trailing) {
                                    Text("00:00").hidden()
                                    Text(formatTrackDuration(duration))
                                }
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, immersive ? 12 : 0)
                        .padding(.vertical, immersive ? 8 : 10)
                        .frame(height: immersive ? 64 : nil)
                        .overlay(alignment: .bottom) {
                            if immersive, index + splitColumns < displayedTracks.count {
                                Rectangle().fill(Color.primary.opacity(0.06))
                                    .frame(height: 0.5)
                                    .padding(.leading, 72)
                                    .padding(.trailing, 12)
                                    .allowsHitTesting(false)
                            }
                        }
                        .padding(.horizontal, immersive ? 8 : 0)
                    }
                }
                    // (1.0.52) Yingxia's numbered-row rhythm
                    // (`MusicView.swift:387,521`): 2pt between rows,
                    // 10pt above and below, so number to number is
                    // 10 + 2 + 10 = 22pt — exactly Yingxia's. The
                    // List version faked the 2pt with 1pt of row
                    // inset top and bottom.
            }
    }

    var body: some View {
        // (1.0.52) Same List-row defect as `MusicCollectionView`:
        // this page was a List until 1.0.52, and the List row kept
        // the header title and details on one truncated line on
        // device. Yingxia's album page is its collection page, a
        // ScrollView + LazyVStack (`MusicView.swift:1027-1028`),
        // so this page converts to the same container and the caps
        // go back to Yingxia's 2 and 3 (`MusicView.swift:1106-1107`).
        Group {
            if usesIPadSplit {
                AlohaCodaIPadSplitPage {
                    codaHeader
                } content: {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        albumRows
                    }
                }
            } else {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                // Yingxia `MusicCollectionView.header`
                // (`MusicView.swift:868-876`): the art row is
                // centered, the art-to-text gap is
                // `MusicLayout.gap * 1.4` (14 * 1.4 = 19.6), the
                // text stack spacing is 8, the details are
                // `.subheadline` with at most 3 lines, and the
                // header carries 24 below it. The cover's corner
                // radius is `MusicArtwork`'s default
                // (`MusicMiniPlayer.swift:36`): max(4, 150 * 0.12)
                // = 18. (No buttons: metadata-only tracks have
                // no play action.)
                if immersive {
                    codaHeader
                } else {
                HStack(alignment: .center, spacing: 19.6) {
                    if let cover = metadata.artworkURL {
                        AsyncImage(url: cover) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.2)
                        }
                        .frame(width: 150, height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                        Image(systemName: "opticaldisc")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .frame(width: 150, height: 150)
                            .background(Color.secondary.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L.string("collection.album"))
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(viewModel.settingsStore.settings.themeAccent)
                        Text(metadata.title)
                            .font(.title2.bold())
                            // Yingxia's 2 (`MusicView.swift:1106`),
                            // restored in 1.0.52 — see the container
                            // note at the top of `body`.
                            .lineLimit(2)
                        if let artist = metadata.artist, !artist.isEmpty {
                            Button {
                                pushedArtistName = artist
                            } label: {
                                Text(detailsText)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    // Yingxia's 3 (`MusicView.swift:1107`),
                                    // restored in 1.0.52, same reason.
                                    .lineLimit(3)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(detailsText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                }
                .padding(.bottom, 24)
                }
            // (1.0.52) No List any more: a ScrollView has no
            // separators or row backgrounds to clear, so the
            // `.listRowBackground` / `.listRowSeparator`
            // modifiers are gone with it — and no white boxes,
            // as in Yingxia's ScrollView page
            // (`MusicCollectionView`, MusicView.swift:854).

            albumRows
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
        // 沉浸 album search drawer: open scrolled
        // past the search row, cover top shifted up
        // hiding it, pull down to reveal (Jack
        // 2026-12-25 20:30 HST video).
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
            coverURL: metadata.artworkURL,
            motionQuery: immersive ? AlohaDetailMotionQuery(
                kind: .album, title: metadata.title,
                track: PlaylistTrack(
                    videoId: "motion-cover",
                    title: metadata.title,
                    artist: metadata.artist,
                    durationSeconds: nil,
                    coverURLString: nil, source: nil,
                    album: metadata.title)) : nil,
            pageWidth: min(pageWidth, 1240),
            enabled: immersive && !usesIPadSplit,
            // batchQP: Apple album takes the
            // artist foot framework.
            wideFootFrosted: true)
        .navigationTitle(immersive ? "" : metadata.title)
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: viewModel.player)
        .navigationDestination(isPresented: Binding(
            get: { pushedArtistName != nil },
            set: { if !$0 { pushedArtistName = nil } }
        )) {
            if let pushedArtistName {
                MusicArtistView(name: pushedArtistName, viewModel: viewModel)
            }
        }
        .task {
            await loadTracks()
        }
    }

    private func loadTracks() async {
        // Apple only through its channel plugin
        // (Jack 2026-12-14); no plugin, the page stays empty.
        guard AlohaChannelPlugin.isAvailable("apple"),
              let collectionID = metadata.collectionID else { return }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            tracks = try await AlohaChannelPlugin.appleAlbumTracks(collectionID: collectionID)
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}
