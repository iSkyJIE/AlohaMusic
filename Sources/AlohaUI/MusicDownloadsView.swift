import SwiftUI
import UIKit

// MARK: - Downloads (1.0.9)
//
// The downloaded tracks, from the downloads store (model layer).
// Header (Yingxia `MusicDownloadsView.header`,
// `App/MusicDownloadsView.swift:133-160`): a counts line ("%lld
// songs · size", `.subheadline` monospacedDigit secondary) with
// Play / Shuffle / Delete Cached Items under it (1.0.77 — the
// player now has a local-file queue: `playCurrent` plays a saved
// song from its file, Yingxia `loadCurrent`,
// `MusicPlaybackSession.swift:784-790`, so Play no longer streams
// the songs). The "Caching" section is here (1.0.76): Yingxia
// `MusicDownloadsView.list` (`MusicDownloadsView.swift:52-96`),
// `MusicPendingActions` (`:343-373`) and `MusicPendingRow`
// (`:377-439`) — one row per song on its way, with progress,
// pause, resume, retry and cancel, two at a time. A finished
// song leaves the queue for the list below. Above the songs,
// the downloaded albums and playlists shelf as 132pt tiles
// (1.0.78): Yingxia `MusicDownloadsView.list`
// (`MusicDownloadsView.swift:82-83`), each tile opening its
// saved songs on their own page
// (`MusicDownloadedCollectionView`, `:182-300`). Each row IS Yingxia's
// `MusicTrackRow` (`MusicView.swift:468-545`): the shared row with its
// 10-item menu, download slot and saved cover — the hand-built copy
// is gone in 1.0.92. No swipe to delete. Tapping a row plays
// the whole saved table from that row, through
// `player.playLocalTracks` — the queue, not a single file.

/// "1 song" / "%lld songs" — Yingxia `MusicCount.songs`
/// (`Sources/TVCore/Localization.swift:55-58`): English needs the
/// singular ("1 song", not "1 songs"); the other languages say
/// both alike, so the singular key carries the same text there.
/// Used by every counts line in this file (header, collection
/// tile, collection page).
private func downloadsSongsCount(_ count: Int) -> String {
    count == 1 ? L.string("home.tracksCount.singular")
        : String(format: L.string("home.tracksCount"), count)
}

/// Space used by downloads against the rest of the device, as one
/// bar — Yingxia `StorageCard`, on the episode page's
/// `DownloadStorageSection` (`App/DownloadsView.swift:226-239`,
/// 36053c0): the drive icon in `Brand.accent` beside "Storage",
/// "%@ free" on the right, the cache size big and bold with "used
/// by the cache", then — when the device capacity is known — a
/// segmented bar (cache cyan, other, free) with a legend. Not
/// tappable; Yingxia gives it no button and no cleanup entry.
/// Aloha's music page IS the downloads page, so the card sits at
/// the top of this view — Yingxia's own `DownloadsView.content`
/// puts its `DownloadStorageSection` above the queue (`:216`).
/// `DownloadMetrics.thumb` is 46 on iOS
/// (`App/DownloadsView.swift:548`), so the padding is 18 and the
/// bar 10.
private struct StorageCard: View {
    let usage: DownloadStorageUsage
    /// Yingxia `Brand.accent` — the theme accent here.
    let accent: Color
    /// Yingxia `Brand.cyan` — the theme's first decor colour.
    let cyan: Color

    var body: some View {
        let downloads = usage.downloads
        let capacity = usage.capacity ?? 0
        let free = usage.available ?? 0
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "internaldrive.fill").foregroundStyle(accent).accessibilityHidden(true)
                Text(L.string("downloads.storage")).font(.headline)
                Spacer(minLength: 8)
                if usage.available != nil {
                    Text(String(format: L.string("downloads.free"), Self.sizeFormatter.string(fromByteCount: free)))
                        .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Self.sizeFormatter.string(fromByteCount: downloads))
                    .font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
                Text(L.string("downloads.usedByCache")).font(.subheadline).foregroundStyle(.secondary)
            }
            if capacity > 0 {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let share = { (bytes: Int64) in width * CGFloat(usage.fraction(of: bytes)) }
                    HStack(spacing: 2) {
                        Rectangle().fill(cyan).frame(width: downloads > 0 ? max(4, share(downloads)) : 0)
                        Rectangle().fill(Color.primary.opacity(0.28)).frame(width: share(usage.other))
                        Rectangle().fill(Color.primary.opacity(0.08))
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                .accessibilityHidden(true)
                HStack(spacing: 18) {
                    legend(cyan, L.string("downloads.offlineCache"), downloads)
                    legend(Color.primary.opacity(0.28), L.string("downloads.other"), usage.other)
                    legend(Color.primary.opacity(0.12), L.string("downloads.freeLabel"), free)
                }
                .font(.caption)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentPanel(cornerRadius: 22)
        .accessibilityElement(children: .combine)
    }

    private func legend(_ color: Color, _ title: String, _ bytes: Int64) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.secondary)
            Text(Self.sizeFormatter.string(fromByteCount: bytes)).monospacedDigit()
        }.lineLimit(1)
    }

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
}


// MARK: - 沉浸已下载页 (Coda DownloadedMusicView, Jack 2026-12-19)
//
// Jack: 沉浸风格有下载页,点击左边的下载按钮才去已缓存的
// 歌曲页面;音乐库的下载按钮也是。So every download entry
// (music-library 下载 shortcut, library-group 已缓存 tile,
// More/标签栏 cache) lands here first in 沉浸; the header's
// left download circle pushes the existing 已缓存的歌曲 page
// (`MusicDownloadsView`, Yingxia's page, untouched). 默认
// style keeps going straight to `MusicDownloadsView`.
// Page per Coda `DownloadedMusicView`
// (Features/Pages/DownloadedMusicView.swift:5-115):
// MusicLibraryHeader (TrackListScrollView.swift:574-610:
// 搜索歌曲 capsule, hero = first song cover, title 已下载,
// subtitle account nickname ?? 我的音乐 + avatar, metadata
// "N 首歌曲", left DownloadTasksButton arrow.down.circle
// with pending badge (:618-620, :676-714), play capsule,
// … menu 排序方式 + 选择 (:642-659), Jack 2026-12-20
// adds 随机播放 first); empty 还没有下载歌曲
// arrow.down.circle minHeight 300 (:56-58), no-match
// 没有匹配的歌曲/试试其他歌名、歌手或专辑 minHeight 180
// (:59-62); rows MusicTrackPanel likedMusic, no like
// button (:63-71); selection header 已选择 N 首/全选/
// 移除下载 (:118-151), toolbar 完成 only while selecting
// (:92-103 — `usesPanel` is always true,
// TrackListScrollView.swift:21, so 选择 lives in the header
// … menu only, :645-646; Jack 2026-12-25 top 选择 pill),
// remove alert 移除所选的 N 首下载？/歌曲仍会保留在歌单中。
// (:110-114). Aloha wiring: songs are the downloads store's
// finished tracks (Coda: only explicitly retained downloads,
// :3-4 — Aloha's store holds finished files only), play/row
// tap plays the shown list from its files
// (playLocalTracks), left circle pushes 已缓存页 instead of
// Coda's download-tasks page (Jack's routing; pending count
// still badges it), account = first signed-in platform
// (Aloha has no single account; library header's rule).
// Gaps: no download-tasks page (queue lives on 已缓存页),
// wide split sidebar holds the phone hero header (Coda's
// wide MusicLibraryHeader form not ported), no
// loading/error header (store is synchronous local).

/// Download entry routing by style (Jack 2026-12-19):
/// 沉浸 first the Coda 已下载 page, 默认 straight to the
/// Yingxia 已缓存的歌曲 page, unchanged.
struct AlohaDownloadsEntryView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda

    var body: some View {
        if miniBarStyle == .coda {
            AlohaDownloadedView(viewModel: viewModel)
        } else {
            MusicDownloadsView(downloadsStore: viewModel.downloadsStore,
                               player: viewModel.player, viewModel: viewModel)
        }
    }
}

/// Coda `DownloadedMusicView` (see above).
struct AlohaDownloadedView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var downloadsStore: DownloadsStore
    @ObservedObject private var manager = AlohaPluginManager.shared
    @State private var filter = ""
    @State private var sortOrder: AlohaCollectionSort = .addedNewestFirst
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var confirmRemoval = false
    @State private var pendingRemoval: Set<String> = []
    @State private var showCached = false
    @State private var preparedExport: PreparedExport?
    @State private var showExportFailed = false

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _downloadsStore = ObservedObject(wrappedValue: viewModel.downloadsStore)
    }

    private var player: PlayerViewModel { viewModel.player }
    private var pendingCount: Int { player.downloadQueue?.pending.count ?? 0 }

    /// First signed-in platform stands in for Coda's account
    /// (TrackListScrollView.swift:604-606 nickname/avatar,
    /// fallback 我的音乐).
    private var account: AlohaScriptPlatform? {
        manager.browsingPlatforms.first { $0.isSignedIn }
    }

    private func playlistTrack(for track: DownloadedTrack) -> PlaylistTrack {
        PlaylistTrack(videoId: track.id, title: track.title, artist: track.artist,
                      durationSeconds: track.duration,
                      coverURLString: track.coverURLString,
                      source: track.candidate?.platform.flatMap { playlistSource(for: $0) },
                      album: track.album)
    }

    /// Sort then filter (MusicLibrarySort.tracks matching,
    /// TrackListScrollView.swift:724-736).
    private var displayed: [DownloadedTrack] {
        let byID = Dictionary(downloadsStore.tracks.map { ($0.id, $0) },
                              uniquingKeysWith: { first, _ in first })
        let ordered = sortOrder.sorted(downloadsStore.tracks.map { playlistTrack(for: $0) })
            .compactMap { byID[$0.videoId] }
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ordered }
        return ordered.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.artist.localizedCaseInsensitiveContains(query)
                || ($0.album ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var displayedTracks: [PlaylistTrack] { displayed.map { playlistTrack(for: $0) } }

    private var isThisListQueue: Bool {
        player.isCurrentQueue(trackIDs: displayedTracks.map(\.videoId))
    }

    /// Coda `SongCollectionSplitPage` sidebar width
    /// (Detail/SongCollectionSplitPage.swift:48-54).
    private static func sidebarWidth(for totalWidth: CGFloat) -> CGFloat {
        guard totalWidth.isFinite, totalWidth > 0 else { return 340 }
        let proportional = (totalWidth * 0.32).rounded()
        let preferred = min(384, max(312, proportional))
        return min(preferred, max(280, (totalWidth * 0.45).rounded()))
    }

    var body: some View {
        // SongCollectionSplitPage (DownloadedMusicView.swift:
        // 32-74): phone form one scroll, header above the
        // tracks; wide form a fixed left header column beside
        // an independently scrolling list, the selection
        // header moving into the list column (:50-52).
        // Gap stated: the sidebar holds Aloha's phone hero
        // header, not Coda MusicLibraryHeader's wide sidebar
        // form (detailSidebarLayout centering,
        // SongCollectionSplitPage.swift:3-8,81-86).
        GeometryReader { geometry in
            if geometry.size.width >= 760 {
                let leftWidth = Self.sidebarWidth(for: geometry.size.width)
                let rightWidth = max(1, geometry.size.width - leftWidth)
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        header
                            .padding(.bottom, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .frame(width: leftWidth, height: geometry.size.height, alignment: .top)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if isSelecting {
                                selectionHeader
                                    .padding(.bottom, 12)
                            }
                            // MusicLibraryTrackLayout.columns
                            // (TrackListScrollView.swift:26-29):
                            // two columns once the list pane
                            // itself is 700pt or wider.
                            content(columns: rightWidth >= 700 ? 2 : 1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .frame(width: rightWidth, height: geometry.size.height, alignment: .top)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if isSelecting {
                            selectionHeader
                                .padding(.bottom, 12)
                        } else {
                            header
                                .padding(.bottom, 12)
                        }
                        content(columns: 1)
                    }
                    .frame(maxWidth: 1240)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alohaYingxiaDetailCover(
            coverURL: downloadsStore.tracks.first.flatMap {
                downloadsStore.localArtworkURL(for: $0)
                    ?? $0.coverURLString.flatMap(URL.init(string:))
            }, enabled: true)
        .alohaDetailSearchDrawer(filter: $filter, enabled: true)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // DownloadedMusicView.swift:92-103 gates this on
            // `!usesPanel || isSelecting`, and usesPanel is
            // always true (TrackListScrollView.swift:21) —
            // so no top 选择 button; 选择 is in the header …
            // menu (:645-646, below) and the toolbar only
            // carries 完成 while selecting. (Was mistranslated
            // as a wide-screen check, which put a 选择 pill at
            // the top on phone/Duo — Jack 2026-12-25.)
            if isSelecting {
                ToolbarItem(placement: .primaryAction) {
                    Button(L.string("coda.done")) {
                        selectedIDs = []
                        isSelecting = false
                    }
                    .accessibilityIdentifier("select-downloads")
                }
            }
        }
        .navigationDestination(isPresented: $showCached) {
            MusicDownloadsView(downloadsStore: downloadsStore,
                               player: player, viewModel: viewModel)
        }
        .alohaPlayerInset(player: player)
        .alohaPhoneCoverFlow(
            title: L.string("storage.downloaded"),
            items: displayedTracks.enumerated().map { index, track in
                AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                   coverURL: downloadsStore.tracks
                                       .first { $0.id == track.videoId }
                                       .flatMap { downloadsStore.localArtworkURL(for: $0) }
                                       ?? track.coverURLString.flatMap(URL.init(string:)),
                                   title: track.title, subtitle: track.displayArtist ?? "")
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: player, current: .downloaded,
            isSongList: true, allowsEmpty: true,
            onPlay: { player.playLocalTracks(displayedTracks, at: $0) })
        .alert(String(format: L.string("coda.downloaded.removeConfirm"), pendingRemoval.count),
               isPresented: $confirmRemoval) {
            Button(L.string("coda.menu.removeDownload"), role: .destructive) { removeSelection() }
            Button(L.string("coda.cancel"), role: .cancel) {}
        } message: { Text(L.string("coda.downloaded.removeMessage")) }
        .onChange(of: displayed.map(\.id)) { ids in
            selectedIDs.formIntersection(ids)
            if ids.isEmpty { isSelecting = false }
        }
        .task { downloadsStore.refresh() }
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
    }

    private var header: some View {
        AlohaCodaCollectionHeader(
            artwork: AnyView(heroArtwork),
            title: L.string("storage.downloaded"),
            subtitle: (account?.sessionProfile?.nickname).flatMap { $0.isEmpty ? nil : $0 }
                ?? L.string("plugin.cap.library"),
            metadata: String(format: L.string("coda.songCount"), downloadsStore.tracks.count),
            avatarURL: account?.sessionProfile?.avatarURL.flatMap(URL.init(string:)),
            filter: $filter,
            searchPlaceholderKey: "tracklist.searchSongs",
            canPlay: !displayed.isEmpty,
            showsPause: isThisListQueue && player.isPlaying,
            onPlay: {
                if isThisListQueue {
                    player.togglePlayPause()
                } else {
                    player.playLocalTracks(displayedTracks, at: 0)
                }
            },
            leadingIcon: "arrow.down.circle",
            leadingBadge: pendingCount,
            leadingBadgeColor: viewModel.settingsStore.settings.themeAccent,
            leadingAccessibilityLabel: L.string("downloads.title"),
            onLeading: { showCached = true },
            accent: .primary,
            yingxiaCover: true
        ) {
            // Jack 2026-12-20: 随机播放 first in the … menu
            // (Coda's menu is 排序方式 + 选择 only,
            // TrackListScrollView.swift:642-659); shuffles the
            // shown list through the local queue, whole list
            // shuffled, first track random too
            // (`playLocalTracksShuffled`, Yingxia header shape).
            Button { player.playLocalTracksShuffled(displayedTracks) } label: {
                Label(L.string("collection.shuffle"), menuIcon: "shuffle")
            }
            .disabled(displayed.isEmpty)
            AlohaCollectionSortMenu(sort: $sortOrder)
            Button {
                selectedIDs = []
                isSelecting = true
            } label: {
                Label(L.string("picker.select"), menuIcon: "checkmark.circle")
            }
            .disabled(downloadsStore.tracks.isEmpty)
            .accessibilityIdentifier("select-downloads")
        }
    }

    /// Hero = first downloaded song's cover
    /// (TrackListScrollView.swift:602); none yet, the grey
    /// music-note placeholder (CachedAsyncImage default).
    private var heroArtwork: some View {
        Group {
            if let first = downloadsStore.tracks.first,
               let url = downloadsStore.localArtworkURL(for: first)
                   ?? first.coverURLString.flatMap(URL.init(string:)) {
                CachedCoverImage(url: url) { image in image.resizable().scaledToFill() }
                    placeholder: { heroPlaceholder }
            } else {
                heroPlaceholder
            }
        }
    }

    private var heroPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            Image(systemName: "music.note").font(.title).foregroundStyle(.secondary)
        }
    }

    /// Selection header (DownloadedMusicView.swift:118-151):
    /// 已选择 N 首 caption secondary, spacer, 全选/取消全选,
    /// 移除下载 destructive; spacing control=12, inset 20.
    private var selectionHeader: some View {
        HStack(spacing: 12) {
            Text(String(format: L.string("coda.downloaded.selected"), selectedIDs.count))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            let ids = Set(displayed.map(\.id))
            let allSelected = !ids.isEmpty && ids.isSubset(of: selectedIDs)
            Button(allSelected ? L.string("coda.deselectAll") : L.string("coda.selectAll")) {
                selectedIDs = allSelected ? [] : ids
            }
            .accessibilityIdentifier("select-all-downloads")
            Button(L.string("coda.menu.removeDownload"), role: .destructive) {
                pendingRemoval = selectedIDs.intersection(ids)
                confirmRemoval = true
            }
            .disabled(selectedIDs.isEmpty)
            .accessibilityIdentifier("remove-selected-downloads")
        }
        .font(.body.weight(.medium))
        .buttonStyle(.borderless)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    @ViewBuilder
    private func content(columns: Int) -> some View {
        if downloadsStore.tracks.isEmpty {
            // DownloadedMusicView.swift:56-58.
            codaEmptyState(icon: "arrow.down.circle",
                           title: L.string("coda.downloaded.empty"),
                           subtitle: nil, minHeight: 300)
        } else if displayed.isEmpty {
            // DownloadedMusicView.swift:59-62.
            codaEmptyState(icon: "magnifyingglass",
                           title: L.string("coda.noMatchingSongs"),
                           subtitle: L.string("coda.noMatchingSongsHint"),
                           minHeight: 180)
        } else if columns == 2 {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16),
                                GridItem(.flexible(), spacing: 16)],
                      alignment: .leading, spacing: 0) {
                ForEach(Array(displayed.enumerated()), id: \.element.id) { index, track in
                    row(track, at: index, isLast: index + 1 == displayed.count)
                        .padding(.horizontal, 8)
                }
            }
        } else {
            ForEach(Array(displayed.enumerated()), id: \.element.id) { index, track in
                row(track, at: index, isLast: index + 1 == displayed.count)
                    .padding(.horizontal, 8)
            }
        }
    }

    /// Coda EmptyStateView (Cards.swift:195-217): icon 40
    /// tertiary, spacing component=16/small=8, headline title,
    /// subheadline secondary subtitle.
    private func codaEmptyState(icon: String, title: String,
                                subtitle: String?, minHeight: CGFloat) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            VStack(spacing: 8) {
                Text(title).font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
    }

    @ViewBuilder
    private func row(_ track: DownloadedTrack, at index: Int, isLast: Bool) -> some View {
        let playlistTrack = playlistTrack(for: track)
        HStack(spacing: 8) {
            if isSelecting {
                // Selection check (MusicTrackPanel selection,
                // DownloadedMusicView.swift:63-71).
                Image(systemName: selectedIDs.contains(track.id)
                      ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selectedIDs.contains(track.id)
                                     ? viewModel.settingsStore.settings.themeAccent
                                     : Color.secondary)
                    .accessibilityHidden(true)
            }
            MusicTrackRow(track: playlistTrack, viewModel: viewModel,
                          showsFavoriteMark: false,
                          downloadedMark: true,
                          localCoverURL: downloadsStore.localArtworkURL(for: track),
                          // Coda downloaded rows are
                          // MusicTrackPanel rows
                          // (DownloadedMusicView.swift:66-71)
                          // with the TrackList song menu
                          // (TrackList.swift:545-622), second
                          // row 移除下载; this page kept the
                          // Yingxia icon menu (Jack
                          // 2026-12-22: 音乐库页面统一菜单).
                          // 已缓存页 (MusicDownloadsView)
                          // stays Yingxia, as routed.
                          menuContent: AnyView(AlohaHostSongMenu(
                              track: playlistTrack,
                              viewModel: viewModel,
                              play: { player.playLocalTracks(displayedTracks, at: index) },
                              removeDownload: { removeDownload(track) },
                              export: { share(track) }
                          )),
                          songMenuSpec: AlohaHostSongMenu(
                              track: playlistTrack, viewModel: viewModel,
                              play: { player.playLocalTracks(displayedTracks, at: index) },
                              removeDownload: { removeDownload(track) },
                              export: { share(track) }).spec,
                          codaDetail: true,
                          codaDivider: !isLast) {
                if isSelecting {
                    if selectedIDs.contains(track.id) {
                        selectedIDs.remove(track.id)
                    } else {
                        selectedIDs.insert(track.id)
                    }
                } else {
                    player.playLocalTracks(displayedTracks, at: index)
                }
            }
        }
    }

    private func removeDownload(_ track: DownloadedTrack) {
        player.downloadQueue?.remove([track.id])
        try? downloadsStore.delete(track)
    }

    private func removeSelection() {
        let ids = pendingRemoval
        guard !ids.isEmpty else { return }
        for track in downloadsStore.tracks where ids.contains(track.id) {
            removeDownload(track)
        }
        selectedIDs.subtract(ids)
        pendingRemoval = []
        downloadsStore.refresh()
    }

    private func share(_ track: DownloadedTrack) {
        Task {
            do {
                preparedExport = try downloadsStore.prepareExport(
                    for: track, untitled: L.string("downloads.exportUntitled"))
            } catch {
                showExportFailed = true
            }
        }
    }
}

struct MusicDownloadsView: View {
    @ObservedObject var downloadsStore: DownloadsStore
    /// The player the rows play through (local queue, theme
    /// accent) and the "Caching" section reads its queue from.
    let player: PlayerViewModel
    /// For the theme accent and the per-row liked check (1.0.40).
    @ObservedObject var viewModel: AlohaViewModel
    /// The prepared export copy the share sheet reads (Yingxia
    /// `CachedExportPresenter`, `DownloadsView.swift:27-52`); the
    /// sheet presents off this, never off the cache file itself.
    @State private var preparedExport: PreparedExport?
    /// While the copy is being prepared, Yingxia shows its
    /// "Preparing to export…" card (`DownloadsView.swift:61`).
    @State private var isPreparingExport = false
    /// Prepare failed — Yingxia reports it on `store.error`
    /// (`DownloadsView.swift:69`) instead of opening a blank sheet.
    @State private var showExportFailed = false
    /// Delete All asks first (Yingxia `MusicDownloadsView`,
    /// `App/MusicDownloadsView.swift:30-32`).
    @State private var confirmsDeleteAll = false
    /// The downloaded album/playlist whose songs are open
    /// (1.0.78): a Button + `.navigationDestination`, NOT a
    /// NavigationLink — a List draws its own disclosure chevron
    /// beside every NavigationLink row (the 1.0.47 pattern in
    /// `AlohaHomeView.swift:1784`).
    @State private var selectedDownloadedCollection: DownloadedCollection?
    /// Several saved songs at once (1.0.93) — Yingxia
    /// `MusicSongPicker(.downloads)`
    /// (`App/MusicDownloadsView.swift:13`, HEAD 1e1ac37): the
    /// header's Select button starts the edit mode, and the bar
    /// acts on the picked songs together.
    @State private var picker = MusicSongPicker(.downloads)
    /// Row menu by style (Jack 2026-12-22 菜单全部统一）:
    /// 沉浸 the Coda plain-text song menu, 默认 the Yingxia
    /// icon menu below, unchanged.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }

    init(downloadsStore: DownloadsStore, player: PlayerViewModel, viewModel: AlohaViewModel) {
        self.downloadsStore = downloadsStore
        self.player = player
        self.viewModel = viewModel
    }

    /// The counts line (Yingxia `MusicDownloadsView.header`,
    /// `MusicDownloadsView.swift:139-141`): "%lld songs · size".
    /// Same formatter as the home downloads row.
    private var downloadsSubtitle: String {
        var parts = [downloadsSongsCount(downloadsStore.tracks.count)]
        let totalSize = downloadsStore.tracks.reduce(Int64(0)) { $0 + $1.size }
        if totalSize > 0 { parts.append(Self.sizeFormatter.string(fromByteCount: totalSize)) }
        return parts.joined(separator: " · ")
    }

    /// Whether the saved-songs section gets its "Cached"/"Songs"
    /// header — Yingxia `MusicDownloadsView.list`
    /// (`App/MusicDownloadsView.swift:88-90`): only when saved
    /// songs exist AND there are songs on their way or shelves.
    private var showsSavedSectionHeader: Bool {
        !downloadsStore.tracks.isEmpty
            && (!(player.downloadQueue?.pending.isEmpty ?? true) || !downloadsStore.collections.isEmpty)
    }

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// The "Caching" title with Pause/Resume All, Retry All and
    /// Cancel All — Yingxia `MusicPendingActions`
    /// (`App/MusicDownloadsView.swift:343-373`): the buttons go
    /// under the title when a phone has no room beside it
    /// (`ViewThatFits`, `MusicDownloadsView.swift:65-75`). The
    /// title is Aloha's own section-title style (`.title2.bold()`,
    /// as the home page's `recentSectionHeader`) — Yingxia's
    /// `SectionHeader` has no separate size to port here.
    private func pendingHeader(queue: DownloadQueue) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 8) {
                Text(L.string("downloads.caching"))
                    .font(.title2.bold())
                Spacer(minLength: 8)
                pendingActions(queue: queue)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(L.string("downloads.caching"))
                    .font(.title2.bold())
                pendingActions(queue: queue)
            }
        }
        .padding(.bottom, 8)
    }

    /// Pause All (Resume All once paused), Retry All when more
    /// than one song failed, Cancel All — Yingxia
    /// `MusicPendingActions` (`App/MusicDownloadsView.swift:343-373`).
    private func pendingActions(queue: DownloadQueue) -> some View {
        let pending = queue.pending
        let paused = queue.isPaused
        return HStack(spacing: 8) {
            // Failed songs wait for Retry: with only those left
            // there is nothing to pause.
            if pending.contains(where: { $0.status != .failed }) {
                Button {
                    if paused { queue.resumeAll() } else { queue.pauseAll() }
                } label: {
                    Label(L.string(paused ? "downloads.resumeAll" : "downloads.pauseAll"),
                          systemImage: paused ? "play.fill" : "pause.fill")
                }
            }
            // Busy channels fail a run of songs at once; one press
            // tries them all again.
            if pending.filter({ $0.status == .failed }).count > 1 {
                Button { queue.retryFailed() } label: {
                    Label(L.string("downloads.retryAll"), systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) { queue.remove(pending.map(\.id)) } label: {
                Label(L.string("downloads.cancelAll"), systemImage: "xmark")
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .fixedSize()
    }

    /// Downloaded playlists, most recent first — Yingxia
    /// `library.collections.filter { $0.collection.kind == .playlist }`
    /// (`App/MusicDownloadsView.swift:82`).
    private var downloadedPlaylists: [DownloadedCollection] {
        downloadsStore.collections.filter { $0.collection.kind == .playlist }
    }

    /// Downloaded albums, most recent first — Yingxia `:83`.
    private var downloadedAlbums: [DownloadedCollection] {
        downloadsStore.collections.filter { $0.collection.kind == .album }
    }

    /// A row of downloaded albums or playlists — Yingxia `shelf`
    /// (`App/MusicDownloadsView.swift:106-128`, 36053c0): a
    /// section title over a horizontal row of 132pt tiles
    /// (`:105`), 16pt apart, the row reaching the page edge
    /// (`.scrollClipDisabled()`). The title is Aloha's own
    /// `.title2.bold()` (Yingxia's `SectionHeader` has no
    /// separate size to port here — the 1.0.76 note).
    private func shelf(title: String, collections: [DownloadedCollection]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(collections) { entry in
                        Button {
                            selectedDownloadedCollection = entry
                        } label: {
                            MusicDownloadedTile(entry: entry, downloadsStore: downloadsStore)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .padding(.top, 24)
    }

    var body: some View {
        // (1.0.90) Yingxia's music page is a ScrollView +
        // LazyVStack (`App/MusicDownloadsView.swift:52-54`),
        // not a List: no separators, no swipe-to-delete, rows
        // at `MusicLayout.rowSpacing` (2pt,
        // `MusicView.swift:343`) inside `.pageContainer()`
        // (16pt margins, 1240pt wide,
        // `GlassKit.swift:735-742`) — the same shape the
        // collection page took in 1.0.52.
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                // The storage card (1.0.82) — B5: KEPT, unchanged,
                // by Jack's order (2026-12-10 02:29 HST), even
                // though Yingxia's music page has none (the card
                // lives only on the episode page,
                // `DownloadStorageSection`,
                // `App/DownloadsView.swift:226-239`). Its number
                // is the whole Downloads directory (`.part` files,
                // index JSON, sidecars, Artwork), while the title
                // line below is the completed tracks' size sum.
                if !downloadsStore.tracks.isEmpty || !(player.downloadQueue?.pending.isEmpty ?? true) {
                    StorageCard(usage: downloadsStore.storageUsage, accent: player.themeAccent,
                                cyan: player.themeSettings.themeCyan)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text(downloadsSubtitle)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    // Play / Shuffle / Delete Cached Items (1.0.77)
                    // — Yingxia `MusicDownloadsView.header`
                    // (`App/MusicDownloadsView.swift:133-160`):
                    // the counts line, then an HStack(spacing: 10)
                    // of control buttons (`.fixedSize()`). Play is
                    // prominent, tinted with the theme accent, as
                    // on the collection header.
                    HStack(spacing: 10) {
                        Group {
                            Button { playAll() } label: {
                                ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                            }
                            .buttonStyle(GlassButtonStyle(prominent: true, tint: player.themeAccent))
                            Button { playShuffled() } label: {
                                ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                            }
                            .buttonStyle(GlassButtonStyle())
                        }
                        .disabled(downloadsStore.tracks.isEmpty)
                        // In plain sight rather than in the toolbar:
                        // it also clears songs still on their way
                        // (Yingxia `MusicDownloadsView.swift:153-156`).
                        if !downloadsStore.tracks.isEmpty || !(player.downloadQueue?.pending.isEmpty ?? true) {
                            Button { confirmsDeleteAll = true } label: {
                                Label(L.string("downloads.deleteAll"), systemImage: "trash")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(GlassButtonStyle())
                            .accessibilityLabel(L.string("downloads.deleteAll"))
                        }
                        // (1.0.93) "Select" beside Delete — Yingxia
                        // `MusicDownloadsView.header`
                        // (`App/MusicDownloadsView.swift:165`, HEAD
                        // 1e1ac37): `if !tracks.isEmpty,
                        // !picker.active { MusicSelectButton(picker:
                        // picker).labelStyle(.iconOnly).controlButton()
                        // .help(L10n.text("Select")) }`. Hidden while
                        // picking: the bar's Done ends the mode
                        // instead. `GlassButtonStyle()` is Aloha's
                        // `.controlButton()`; the accessibility label
                        // is the iOS form of `.help`.
                        if !downloadsStore.tracks.isEmpty, !picker.active {
                            MusicSelectButton(picker: picker)
                                .labelStyle(.iconOnly)
                                .buttonStyle(GlassButtonStyle())
                                .accessibilityLabel(L.string("picker.select"))
                        }
                    }
                    .fixedSize()
                }
                .padding(.bottom, 20)
                // The "Caching" section (1.0.76) — Yingxia
                // `MusicDownloadsView.list`
                // (`App/MusicDownloadsView.swift:52-96`): its own
                // stack above the saved songs, so a finished song
                // moving to the list below leaves this section
                // instead of lingering in it (in one lazy stack
                // its old row stayed on screen). Songs on their
                // way show here with progress, pause, resume,
                // retry and cancel; a failed song stays visible
                // with its reason and a retry — it is not hidden
                // in the Now Playing error bar.
                if let queue = player.downloadQueue, !queue.pending.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        pendingHeader(queue: queue)
                        ForEach(queue.pending) { item in
                            MusicPendingRow(item: item, queue: queue, player: player)
                        }
                    }
                }
                // The downloaded albums and playlists (1.0.78) —
                // Yingxia `MusicDownloadsView.list`
                // (`App/MusicDownloadsView.swift:82-83`): a
                // Playlists shelf and an Albums shelf above the
                // songs, each a 132pt tile row (`:105`, `:106-128`).
                // Each tile opens its saved songs.
                if !downloadsStore.collections.isEmpty {
                    if !downloadedPlaylists.isEmpty {
                        shelf(title: L.string("downloads.playlists"), collections: downloadedPlaylists)
                    }
                    if !downloadedAlbums.isEmpty {
                        shelf(title: L.string("downloads.albums"), collections: downloadedAlbums)
                    }
                }
                // The empty state shows only when there is nothing
                // saved AND nothing on its way — Yingxia's
                // `EmptyResults` guards on the whole library
                // (`MusicDownloadsView.swift:56-58`), pending included.
                if downloadsStore.tracks.isEmpty && (player.downloadQueue?.pending.isEmpty ?? true) {
                    // Yingxia's empty state
                    // (`MusicDownloadsView.swift:56-58`): an
                    // `EmptyResults` — the `arrow.down.circle`
                    // symbol, "No Cached Songs", and the message
                    // line — on the theme canvas. (1.0.90) No
                    // available-space line under it: that line
                    // belongs to the episode page's `EmptyDownloads`
                    // (`App/DownloadsView.swift:627-639`), not here.
                    emptyState(symbol: "arrow.down.circle", title: L.string("downloads.empty"),
                               message: L.string("downloads.emptyMessage"), settings: player.themeSettings)
                } else {
                    // The saved songs are headed "Songs" once
                    // collections exist, "Cached" when songs are
                    // only on their way — Yingxia
                    // `MusicDownloadsView.list`
                    // (`App/MusicDownloadsView.swift:88-90`): the
                    // header shows only when saved songs exist AND
                    // there are songs on their way or shelves; with
                    // saved songs alone there is no header — the
                    // songs follow the page header directly.
                    // (1.0.92: the old guard was `!saved.isEmpty`
                    // alone, so the title showed with saved songs
                    // alone — Jack's screenshot of Yingxia has no
                    // header there.)
                    if showsSavedSectionHeader {
                        Text(L.string(downloadsStore.collections.isEmpty ? "downloads.cached" : "downloads.songs"))
                            .font(.title2.bold())
                            .padding(.top, 24)
                            .padding(.bottom, 8)
                    }
                    ForEach(downloadsStore.tracks) { track in
                        // Yingxia `MusicDownloadsView.list`
                        // (`App/MusicDownloadsView.swift:88-91`): the
                        // saved table is the shared `MusicTrackRow`
                        // — the same row every other page uses —
                        // with its download slot on (every row here
                        // is a saved file) and its cover from the
                        // saved file first. (1.0.92: the hand-built
                        // copy of the row is gone — it had drifted
                        // from the shared row, and its activity
                        // mark missed the failure branch.)
                        // (1.0.93) The row takes the picker's edit
                        // mode — Yingxia `MusicDownloadsView.list`
                        // (`App/MusicDownloadsView.swift:96`, HEAD
                        // 1e1ac37): `MusicTrackRow(track: track,
                        // picker: picker, pickable: tracks, ...)`.
                        // A tap picks while the mode is on instead
                        // of playing (Yingxia `MusicTrackRow.row`,
                        // HEAD `App/MusicView.swift:591-593`), and
                        // the long-press menu stays shut while
                        // picking (on iOS Yingxia's picking branch
                        // of the row's context menu is empty).
                        let playlistTrack = playlistTrack(for: track)
                        MusicTrackRow(track: playlistTrack, viewModel: viewModel,
                                      downloadedMark: true,
                                      localCoverURL: downloadsStore.localArtworkURL(for: track),
                                      picker: picker, pickable: cachedTracks,
                                      // 沉浸： Coda plain-text menu
                                      // (TrackList.swift:545-622,
                                      // second row 移除下载
                                      // DownloadedMusicView.swift:
                                      // 405-408, export kept plain
                                      // after 分享）; 默认： Yingxia
                                      // icon menu, unchanged.
                                      menuContent: AnyView(Group {
                                          if immersive {
                                              AlohaHostSongMenu(
                                                  track: playlistTrack,
                                                  viewModel: viewModel,
                                                  play: { play(track) },
                                                  removeDownload: { removeDownload(track) },
                                                  export: { share(track) })
                                          } else {
                                              MusicDownloadTrackMenu(
                                                  track: playlistTrack,
                                                  viewModel: viewModel,
                                                  player: player,
                                                  downloadsStore: downloadsStore,
                                                  play: { play(track) },
                                                  remove: { removeDownload(track) },
                                                  share: { share(track) })
                                          }
                                      }),
                                      songMenuSpec: immersive ? AlohaHostSongMenu(
                                          track: playlistTrack, viewModel: viewModel,
                                          play: { play(track) },
                                          removeDownload: { removeDownload(track) },
                                          export: { share(track) }).spec : nil) {
                            play(track)
                        }
                    }
                }
            }
            // Yingxia `pageContainer` (`GlassKit.swift:735-742`):
            // 16pt on all sides, content capped at 1240pt wide.
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        // The theme canvas (1.0.35, Yingxia `screenBackdrop`):
        // the canvas shows through the ScrollView — the old List
        // drew opaque section cards over it, and this page showed
        // no theme on device (Jack 2026-12-08 15:17 HST). The
        // frame is Yingxia's `screenBackdrop` itself, which sizes
        // the canvas to the whole page.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ThemeBackdrop(settings: player.themeSettings) }
        .navigationTitle(L.string("downloads.title"))
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        // 沉浸 landscape Cover Flow: Coda's 已下载 is a
        // songs row page like 最近播放 — the destination
        // derives a row (PhoneCoverFlow.swift:165-167
        // .downloaded -> .songs) and the page publishes
        // it unconditionally (DownloadedMusicView.swift:
        // 76-77 phoneCoverFlow title/tracks/isLoading);
        // the trailing 下载 capsule lands on it
        // (GlassTabBar.swift:380,389,401;
        // IOSMainWindow.swift:1293-1305 applyShortcut
        // libraryPath = [destination]). This page never
        // published, so landscape had no cache row and
        // the leaving 最近播放 row stayed over it with
        // the 下载 capsule marked (Jack 2026-12-14:
        // 缓存歌曲页也废了）. Empty cache is still the
        // row page (empty state), as 最近播放/音乐库.
        // A cover tap plays the cached table from that
        // song, as the row tap does (`play(_:)`).
        .alohaPhoneCoverFlow(
            title: L.string("downloads.title"),
            items: cachedTracks.enumerated().map { index, track in
                AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                   coverURL: downloadsStore.localArtworkURL(for: track)
                                       ?? track.coverURLString.flatMap(URL.init(string:)),
                                   title: track.title, subtitle: track.displayArtist ?? "")
            },
            isLoading: false,
            settings: viewModel.settingsStore.settings,
            player: player, current: .downloaded,
            isSongList: true, allowsEmpty: true,
            onPlay: { player.playLocalTracks(cachedTracks, at: $0) })
        // A downloaded album/playlist opens its saved songs
        // (1.0.78) — Yingxia `MusicDownloadedTile`'s `RouteLink`
        // (`App/MusicDownloadsView.swift:303-341`): a Button +
        // `.navigationDestination`, NOT a NavigationLink (the
        // 1.0.47 pattern — a List draws its own disclosure
        // chevron beside every NavigationLink row).
        .navigationDestination(isPresented: Binding(
            get: { selectedDownloadedCollection != nil },
            set: { if !$0 { selectedDownloadedCollection = nil } }
        )) {
            if let entry = selectedDownloadedCollection {
                MusicDownloadedCollectionView(id: entry.id, downloadsStore: downloadsStore, player: player, viewModel: viewModel)
            }
        }
        // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
        .alohaPlayerInset(player: player, contentGap: 16)
        // (1.0.93) The edit mode's bar while the picker is active —
        // Yingxia `.musicPickerBar(picker, tracks: tracks)`
        // (`App/MusicDownloadsView.swift:36`, HEAD 1e1ac37): pinned
        // to the bottom of the page. The mini-player inset above
        // stays: the two bottom insets stack, bar at the very bottom.
        .musicPickerBar(picker, tracks: cachedTracks, viewModel: viewModel, player: player, downloadsStore: downloadsStore)
        // Yingxia `.task { library.forgetMissing() }`
        // (`App/MusicDownloadsView.swift:29`): entries whose file
        // is gone are dropped on appear — `refresh()` is that
        // load (`Sources/TVCore/MusicDownloads.swift:159`,
        // `:341-372`): it drops missing-file entries, rewrites
        // the index, sorts newest first, and prunes collections.
        .task {
            downloadsStore.refresh()
        }
        .sheet(item: $preparedExport) { export in
            ShareSheet(url: export.url)
                // Yingxia `CachedExportPresenter`
                // (`DownloadsView.swift:47-52`): the prepared folder
                // is removed once the sheet has gone, and the
                // prepared value is cleared (`CachedExportActivityView`
                // calls `finished()` on completion) so the next
                // export presents again.
                .onDisappear {
                    export.cleanup()
                    preparedExport = nil
                }
        }
        .alert(L.string("download.exportFailed"), isPresented: $showExportFailed) {
            Button(L.string("home.renameCancel"), role: .cancel) {}
        }
        // Delete All asks first — Yingxia `MusicDownloadsView`
        // (`App/MusicDownloadsView.swift:30-32`): "Delete all cached
        // songs?" with a destructive "Delete Cached Items".
        .confirmationDialog(L.string("downloads.deleteAllConfirm"), isPresented: $confirmsDeleteAll, titleVisibility: .visible) {
            Button(L.string("downloads.deleteAll"), role: .destructive) { deleteAll() }
        }
        // Yingxia's "Preparing to export…" card
        // (`DownloadsView.swift:116-128`): a dim over the page with
        // a small material card, spinner + title.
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

    /// The saved table as play tracks, in the store's order — the
    /// queue the row tap and the header Play / Shuffle share
    /// (Yingxia `MusicDownloadsView.list`,
    /// `App/MusicDownloadsView.swift:88-91`: `tracks` in order,
    /// `start: index`).
    private var cachedTracks: [PlaylistTrack] {
        downloadsStore.tracks.map { playlistTrack(for: $0) }
    }

    /// One saved song as a play track (1.0.75: cover + album ride
    /// along so the mini bar / Now Playing get the cover).
    /// (1.0.93) The source rides along too: the winning route's
    /// platform (`DownloadedTrack.candidate`, recorded at download
    /// time) is the song's catalog identity. Without it the track
    /// reads as YouTube (a nil source decodes as `.youtube`) and
    /// `MusicAlbumLookup.canLook` — which needs a catalog source —
    /// never holds, so the row menu lost Go to Album (Jack
    /// 2026-12-10 05:14 HST: the menu showed 8 items and no
    /// 查看专辑). Entries saved before 1.0.90 record no candidate,
    /// so their source stays nil; the menu shows the album item for
    /// those on the album name alone (see `MusicDownloadTrackMenu`).
    private func playlistTrack(for track: DownloadedTrack) -> PlaylistTrack {
        PlaylistTrack(videoId: track.id, title: track.title, artist: track.artist, durationSeconds: track.duration, coverURLString: track.coverURLString, source: track.candidate?.platform.flatMap { playlistSource(for: $0) }, album: track.album)
    }

    /// Play the whole cached table from the top — Yingxia header
    /// (`App/MusicDownloadsView.swift:142-144`).
    private func playAll() {
        player.playLocalTracks(cachedTracks, at: 0)
    }

    /// Shuffle the whole cached table — Yingxia header
    /// (`App/MusicDownloadsView.swift:146-148`).
    private func playShuffled() {
        player.playLocalTracksShuffled(cachedTracks)
    }

    /// Delete every cached song, saved or still on its way —
    /// Yingxia (`App/MusicDownloadsView.swift:30-32`):
    /// `library.remove(library.items.map(\.id))`. The queue's
    /// `remove` cancels the transfer of a song still on its way
    /// (1.0.76), as Yingxia's `remove` stops it
    /// (`MusicDownloads.swift:130-134`).
    private func deleteAll() {
        for track in downloadsStore.tracks {
            try? downloadsStore.delete(track)
        }
        if let queue = player.downloadQueue {
            queue.remove(queue.pending.map(\.id))
        }
        downloadsStore.refresh()
    }

    /// Play the downloaded table from the tapped row — Yingxia
    /// `MusicDownloadsView.list`
    /// (`App/MusicDownloadsView.swift:88-91`):
    /// `store.music.play(MusicQueue(tracks: tracks, start: index,
    /// source: Self.title))`. Each song plays from its file
    /// (`playCurrent`'s local branch); a file that went missing
    /// since the list was read falls back to the network, as
    /// Yingxia's `forgetMissing` describes
    /// (`MusicDownloads.swift:157-162`).
    private func play(_ track: DownloadedTrack) {
        let tracks = cachedTracks
        guard let index = tracks.firstIndex(where: { $0.videoId == track.id }) else { return }
        player.playLocalTracks(tracks, at: index)
    }

    /// Remove one saved song from the cache — Yingxia
    /// `MusicDownloadLibrary.remove(_:)`
    /// (`Sources/TVCore/MusicDownloads.swift:129-148`): stop its
    /// transfer first, then delete the file; the collections
    /// that kept it drop it, and a cover no saved song shows
    /// anymore goes too. The same path the row menu and the
    /// collection page's row menu take (`DownloadsStore.delete`,
    /// plus the queue stop that `removeCollection` already does).
    private func removeDownload(_ track: DownloadedTrack) {
        player.downloadQueue?.remove([track.id])
        try? downloadsStore.delete(track)
    }

    /// Export a downloaded file (the share button): prepare a copy
    /// under the song's name first, then open the share sheet on
    /// the copy — Yingxia `CachedExportPresenter`
    /// (`DownloadsView.swift:27-71`) + `exportAction`
    /// (`MusicDownloadsView.swift:166-180`). The old code handed
    /// the cache file itself to the sheet, and every cached file
    /// was `<id>.tmp`, so the sheet could not tell its type and
    /// opened blank (Jack 2026-12-09 09:32 HST). Only a finished
    /// file exports — this list holds finished files only, and
    /// `prepareExport` throws when the file is gone instead of
    /// opening a sheet on a dead URL; the failure is reported
    /// (Yingxia `store.error`) instead of a silent blank sheet.
    private func share(_ track: DownloadedTrack) {
        guard !isPreparingExport else { return }
        isPreparingExport = true
        Task {
            do {
                let prepared = try downloadsStore.prepareExport(
                    for: track, untitled: L.string("downloads.exportUntitled"))
                isPreparingExport = false
                preparedExport = prepared
            } catch {
                isPreparingExport = false
                showExportFailed = true
            }
        }
    }
}

/// The `PlaylistSource` a download route's platform maps to — the
/// same mapping as `LXMusicProvider.platformSource` (`.ext` has no
/// `PlaylistSource`). A saved song's winning route platform is its
/// catalog identity (`DownloadedTrack.candidate`).
fileprivate func playlistSource(for platform: MusicPlatform) -> PlaylistSource? {
    switch platform {
    case .qq: return .qq
    case .netease: return .netease
    case .kuwo: return .kuwo
    case .migu: return .migu
    case .ext, .server, .local: return nil
    }
}

/// A saved album or playlist as its cover, title and song count;
/// it opens the songs saved from it — Yingxia
/// `MusicDownloadedTile` (`App/MusicDownloadsView.swift:303-341`,
/// 36053c0): a 132pt cover (`:105`), title
/// `.subheadline.weight(.medium)`, "%lld songs" `.caption`
/// `.monospacedDigit` secondary, 7pt between the art and the
/// text, 2pt between the lines, the tile 132pt wide. The count
/// is the saved songs in the entry (`:307`). The corner radius
/// is `MusicArtwork`'s default (`MusicMiniPlayer.swift:36`):
/// max(4, 132 * 0.12) = 16.
private struct MusicDownloadedTile: View {
    let entry: DownloadedCollection
    let downloadsStore: DownloadsStore

    /// Songs saved from this collection.
    private var savedCount: Int {
        entry.trackIDs.filter { id in downloadsStore.tracks.contains { $0.id == id } }.count
    }

    var body: some View {
        let collection = entry.collection
        VStack(alignment: .leading, spacing: 7) {
            // (1.0.81) The collection's art from the saved cover
            // file when a song of it saved that address — Yingxia
            // `PosterLoader` (`App/GlassKit.swift:1471`).
            if let cover = collection.artworkURL {
                SavedCoverImage(remote: cover, local: downloadsStore.localArtworkURL(forCoverURL: cover)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 132, height: 132)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                // Yingxia `MusicDownloadedTile`
                // (`App/MusicDownloadsView.swift:322`).
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            } else {
                Image(systemName: collection.kind == .album ? "square.stack" : "music.note.list")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .frame(width: 132, height: 132)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(downloadsSongsCount(savedCount))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 132, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// An album or playlist downloaded from its page: its saved
/// songs in their order with Play and Shuffle, the songs still
/// on their way, and Remove Download for all of it — Yingxia
/// `MusicDownloadedCollectionView`
/// (`App/MusicDownloadsView.swift:182-300`, 36053c0).
private struct MusicDownloadedCollectionView: View {
    let id: String
    let downloadsStore: DownloadsStore
    let player: PlayerViewModel
    let viewModel: AlohaViewModel
    @Environment(\.dismiss) private var dismiss
    /// Remove Download asks first — Yingxia `:238-243`.
    @State private var confirmsRemove = false
    @State private var filter = ""
    /// 沉浸 … menu sort (Coda PlaylistTrackSort.swift:
    /// 3-9); classic keeps the record order.
    @State private var sortOrder: AlohaCollectionSort = .addedNewestFirst
    /// 沉浸: Coda downloaded-collection interface (Jack
    /// 2026-12-16); 经典 keeps Yingxia's page.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    /// The prepared export copy the share sheet reads (the
    /// downloads page's presenter shape).
    @State private var preparedExport: PreparedExport?
    @State private var isPreparingExport = false
    @State private var showExportFailed = false

    /// The record, if it is still there — Yingxia looks it up
    /// by id on every body (`:185`); a record removed while the
    /// page is open reads as no saved songs.
    private var entry: DownloadedCollection? {
        downloadsStore.collection(id: id)
    }

    /// The saved songs in the record's order — Yingxia `:194`:
    /// `items.filter { $0.status == .completed }.map(\.track)`.
    private var savedTracks: [PlaylistTrack] {
        guard let entry else { return [] }
        return entry.trackIDs.compactMap { trackID in
            downloadsStore.tracks.first { $0.id == trackID }
        }.map { playlistTrack(for: $0) }
    }

    /// 沉浸 queue order (Coda orderedTracks); classic is
    /// the record order.
    private var orderedTracks: [PlaylistTrack] {
        immersive ? sortOrder.sorted(savedTracks) : savedTracks
    }

    private var displayedTracks: [PlaylistTrack] {
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard immersive, !query.isEmpty else { return orderedTracks }
        return orderedTracks.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.displayArtist ?? "").localizedCaseInsensitiveContains(query)
                || ($0.album ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var isThisListQueue: Bool {
        player.isCurrentQueue(trackIDs: displayedTracks.map(\.videoId))
    }

    /// The songs still on their way — Yingxia `:195`:
    /// `items.filter(\.isPending)`.
    private var pendingItems: [PendingDownload] {
        guard let entry, let queue = player.downloadQueue else { return [] }
        return queue.pending.filter { entry.trackIDs.contains($0.id) }
    }

    var body: some View {
        if let collection = entry?.collection {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if immersive {
                        AlohaCodaCollectionHeader(
                            coverURL: collection.artworkURL,
                            title: collection.title,
                            subtitle: collection.subtitle ?? L.string(collection.kind == .album ? "collection.album" : "collection.playlist"),
                            metadata: downloadsSongsCount(savedTracks.count),
                            filter: $filter,
                            searchPlaceholderKey: collection.kind == .album ? "coda.searchInAlbum" : "coda.searchInPlaylist",
                            // No star: Coda's downloaded page
                            // is a MusicLibraryHeader with
                            // showsSaveButton: false
                            // (TrackListScrollView.swift:
                            // 614-617, DownloadedMusicView
                            // .swift:34).
                            canPlay: !displayedTracks.isEmpty,
                            showsPause: isThisListQueue && player.isPlaying,
                            onPlay: {
                                if isThisListQueue {
                                    player.togglePlayPause()
                                } else {
                                    player.playLocalTracks(displayedTracks, at: 0)
                                }
                            },
                            accent: .primary,
                            yingxiaCover: true
                        ) {
                            // Coda downloaded collection:
                            // 排序方式 + the complete-state
                            // 移除专辑/歌单下载 (Downloaded
                            // MusicView.swift:478-483,
                            // checkmark.circle). Shuffle is
                            // Yingxia's, classic-only.
                            AlohaCollectionSortMenu(sort: $sortOrder)
                            Button(role: .destructive) { confirmsRemove = true } label: {
                                Label(L.string(collection.kind == .album
                                               ? "coda.removeAlbumDownload"
                                               : "coda.removePlaylistDownload"),
                                      menuIcon: "checkmark.circle")
                            }
                        }
                        .padding(.bottom, 12)
                    } else {
                        header(collection, savedTracks)
                            .padding(.bottom, 24)
                    }
                    if !pendingItems.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(pendingItems) { item in
                                if let queue = player.downloadQueue {
                                    MusicPendingRow(item: item, queue: queue, player: player)
                                }
                            }
                        }
                        .padding(.bottom, 12)
                    }
                    if immersive, !savedTracks.isEmpty, displayedTracks.isEmpty {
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
                        ForEach(Array(displayedTracks.enumerated()), id: \.element.id) { index, track in
                            // Yingxia `MusicDownloadedCollectionView`
                            // (`App/MusicDownloadsView.swift:217-218`):
                            // the shared `MusicTrackRow`, with its
                            // download slot on (every row here is a
                            // saved file) and its cover from the
                            // saved file first.
                            MusicTrackRow(track: track, viewModel: viewModel,
                                          index: collection.kind == .album ? index : nil,
                                          downloadedMark: true,
                                          localCoverURL: downloadsStore.localArtworkURL(for: track),
                                          // 沉浸： Coda plain-text
                                          // menu as the 已缓存页；
                                          // 默认： Yingxia icon menu.
                                          menuContent: AnyView(Group {
                                              if immersive {
                                                  AlohaHostSongMenu(
                                                      track: track,
                                                      viewModel: viewModel,
                                                      play: { player.playLocalTracks(displayedTracks, at: index) },
                                                      removeDownload: { removeDownload(track) },
                                                      export: { share(track) })
                                              } else {
                                                  MusicDownloadTrackMenu(
                                                      track: track,
                                                      viewModel: viewModel,
                                                      player: player,
                                                      downloadsStore: downloadsStore,
                                                      play: { player.playLocalTracks(displayedTracks, at: index) },
                                                      remove: { removeDownload(track) },
                                                      share: { share(track) })
                                              }
                                          }),
                                          songMenuSpec: immersive ? AlohaHostSongMenu(
                                              track: track, viewModel: viewModel,
                                              play: { player.playLocalTracks(displayedTracks, at: index) },
                                              removeDownload: { removeDownload(track) },
                                              export: { share(track) }).spec : nil,
                                          codaDetail: immersive,
                                          codaDivider: index + 1 < displayedTracks.count) {
                                player.playLocalTracks(displayedTracks, at: index)
                            }
                            .padding(.horizontal, immersive ? 8 : 0)
                        }
                    }
                }
            }
            // Yingxia `pageContainer` (`GlassKit.swift:735-740`):
            // 16pt on all sides, content capped at 1240pt wide —
            // the collection page's shape (1.0.52).
            .padding(immersive ? 0 : 16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if !immersive { ThemeBackdrop(settings: player.themeSettings) }
            }
            .alohaYingxiaDetailCover(coverURL: collection.artworkURL, enabled: immersive)
            .alohaDetailSearchDrawer(filter: $filter, enabled: immersive)
            .navigationTitle(immersive ? "" : collection.title)
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            // Same Coda page with a collection
            // (DownloadedMusicView.swift:76-77 title =
            // collection name): its saved songs publish
            // as a detail row, tap plays from that song
            // as the row tap does.
            .alohaPhoneCoverFlow(
                title: collection.title,
                items: orderedTracks.enumerated().map { index, track in
                    AlohaCoverFlowItem(id: "\(index)-\(track.videoId)",
                                       coverURL: downloadsStore.localArtworkURL(for: track)
                                           ?? track.coverURLString.flatMap(URL.init(string:)),
                                       title: track.title, subtitle: track.displayArtist ?? "")
                },
                isLoading: false,
                settings: viewModel.settingsStore.settings,
                player: player, current: .downloaded,
                isDetail: true, isSongList: true,
                allowsEmpty: true,
                onPlay: { player.playLocalTracks(orderedTracks, at: $0) })
            // (1.0.54) Yingxia `musicPlayerInset`: this page carries its own strip inset.
            .alohaPlayerInset(player: player, contentGap: 16)
            .toolbar {
                Button { confirmsRemove = true } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel(L.string("downloads.removeFromCache"))
            }
            // Remove Download asks first — Yingxia `:242-243`:
            // the collection title with a destructive "Remove
            // from Cache" that removes the collection and pops
            // the page.
            .confirmationDialog(collection.title, isPresented: $confirmsRemove, titleVisibility: .visible) {
                Button(L.string(immersive
                                ? (collection.kind == .album
                                   ? "coda.removeAlbumDownload"
                                   : "coda.removePlaylistDownload")
                                : "downloads.removeFromCache"),
                       role: .destructive) { removeCollection() }
            }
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
        } else {
            // No record reads as no saved songs — Yingxia
            // `:248-250`: the empty state on the theme canvas.
            emptyState(symbol: "arrow.down.circle", title: L.string("downloads.empty"),
                       message: nil, settings: player.themeSettings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { ThemeBackdrop(settings: player.themeSettings) }
        }
    }

    /// The art row and the button row — Yingxia
    /// `MusicDownloadedCollectionView.header`
    /// (`App/MusicDownloadsView.swift:250-283`, 36053c0):
    /// 150pt art (`MusicLayout.header`, `MusicView.swift:343`),
    /// the kind word, title `.title2.bold` (at most 2 lines), a
    /// details line `.subheadline` (at most 2 lines: subtitle ·
    /// track count), then Play / Shuffle in a row spaced 10,
    /// `.fixedSize()`.
    private func header(_ collection: MusicCollection, _ tracks: [PlaylistTrack]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 19.6) {
                // (1.0.81) The collection's art from the saved
                // cover file when a song of it saved that address
                // — Yingxia `PosterLoader`
                // (`App/GlassKit.swift:1471`).
                if let cover = collection.artworkURL {
                    SavedCoverImage(remote: cover, local: downloadsStore.localArtworkURL(forCoverURL: cover)) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                    .frame(width: 150, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                } else {
                    Image(systemName: collection.kind == .album ? "square.stack" : "music.note.list")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .frame(width: 150, height: 150)
                        .background(Color.secondary.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.string(collection.kind == .album ? "collection.album" : "collection.playlist"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(player.themeAccent)
                    Text(collection.title)
                        .font(.title2.weight(.bold))
                        .lineLimit(2)
                    Text([collection.subtitle, downloadsSongsCount(tracks.count)].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            HStack(spacing: 10) {
                Group {
                    Button { player.playLocalTracks(tracks, at: 0) } label: {
                        ControlButtonLabel(title: L.string("collection.play"), systemImage: "play.fill")
                    }
                    .buttonStyle(GlassButtonStyle(prominent: true, tint: player.themeAccent))
                    Button { player.playLocalTracksShuffled(tracks) } label: {
                        ControlButtonLabel(title: L.string("collection.shuffle"), systemImage: "shuffle")
                    }
                    .buttonStyle(GlassButtonStyle())
                }
                .disabled(tracks.isEmpty)
            }
            .fixedSize()
        }
    }

    /// One saved song as a play track (the downloads page's
    /// helper, same shape: cover + album ride along so the mini
    /// bar / Now Playing get the cover). (1.0.93) The source rides
    /// along too, from the winning route's platform — see the
    /// downloads page's `playlistTrack(for:)` note.
    private func playlistTrack(for track: DownloadedTrack) -> PlaylistTrack {
        PlaylistTrack(videoId: track.id, title: track.title, artist: track.artist, durationSeconds: track.duration, coverURLString: track.coverURLString, source: track.candidate?.platform.flatMap { playlistSource(for: $0) }, album: track.album)
    }

    /// Remove one saved song from the cache — the same path as
    /// the downloads page's row menu (`MusicDownloadsView`'s
    /// `removeDownload`): stop its transfer, then delete the
    /// file; the store prunes the collections and the covers.
    /// The row here is a `PlaylistTrack`, so the saved record
    /// is looked up by id first, as `share` does.
    private func removeDownload(_ track: PlaylistTrack) {
        player.downloadQueue?.remove([track.videoId])
        if let saved = downloadsStore.tracks.first(where: { $0.id == track.videoId }) {
            try? downloadsStore.delete(saved)
        }
    }

    /// Remove this album/playlist with its songs, except those
    /// another saved one also keeps — Yingxia
    /// `MusicDownloadLibrary.remove(collection:)`
    /// (`Sources/TVCore/MusicDownloads.swift:150-156`).
    private func removeCollection() {
        guard let entry else { return }
        let doomed = downloadsStore.removeCollection(id: entry.id)
        if let queue = player.downloadQueue { queue.remove(doomed) }
        for trackID in doomed {
            if let track = downloadsStore.tracks.first(where: { $0.id == trackID }) {
                try? downloadsStore.delete(track)
            }
        }
        downloadsStore.refresh()
        dismiss()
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
}

/// The song-row menu for pages whose rows can be downloaded and
/// exported — Yingxia `MusicTrackRow`'s menu
/// (`App/MusicView.swift:527-545`, 36053c0), in Yingxia's order:
/// Like, Play Next, Add to Up Next, Add to Playlist, Go to Artist,
/// Go to Album, Play MV, Divider, the download item, Export.
/// One struct for all three call sites (the collection page, the
/// cached-songs table, the downloaded-collection page) so the menus
/// cannot drift apart again — the cached pages had hand-written
/// 5-item menus here until 1.0.92 (Jack 2026-12-10 04:26 HST:
/// "菜单都不一样"), while Yingxia's cached page renders the same
/// shared `MusicTrackRow` (`App/MusicDownloadsView.swift:89`,
/// `:217-218`). Icons are Yingxia's: Add to Playlist
/// `text.badge.plus` (`MusicPlaylistMenu`,
/// `App/MusicPlaylistViews.swift`), Go to Artist `music.mic`
/// (`MusicArtistMenu`, `App/MusicView.swift:560-584`), Go to Album
/// `square.stack` (`MusicAlbumMenu`, `:586-605`), Play MV
/// `music.note.tv` (`MusicVideoMenuItem`,
/// `App/MusicVideoViews.swift`), Cache `arrow.down.circle`
/// (`MusicDownloadMenuItems`, `App/MusicDownloadsView.swift:485-503`).
/// The download item is Yingxia's record rule (`:485-503`): all
/// tracks have records but not all completed -> Cancel Caching;
/// all completed -> Remove from Cache; else Cache. Export is
/// Yingxia's `exportAction` (`:288-300`): only a finished (saved)
/// file exports. The conditional history/playlist removals of
/// `MusicView.swift:527-545` are nil here, so the menu is exactly
/// these 10 items. The caller supplies play (for Play MV), remove
/// and share, because the three pages hold different track types
/// and play paths.
struct MusicDownloadTrackMenu: View {
    let track: PlaylistTrack
    let viewModel: AlohaViewModel
    let player: PlayerViewModel
    let downloadsStore: DownloadsStore
    /// Play this track, in its own list.
    let play: () -> Void
    /// Remove from cache, or cancel a download on its way.
    let remove: () -> Void
    /// Export the finished file.
    let share: () -> Void

    var body: some View {
        Button {
            Task { await viewModel.toggleLike(track: track) }
        } label: {
            Label(
                L.string(viewModel.isLikedSync(track: track) ? "favorites.unlike" : "favorites.like"),
                menuIcon: viewModel.isLikedSync(track: track) ? "heart.slash" : "heart")
        }
        Button {
            player.playNext(track: track)
        } label: {
            Label(L.string("search.playNext"), menuIcon: "text.line.first.and.arrowtriangle.forward")
        }
        Button {
            player.enqueue(track: track)
        } label: {
            Label(L.string("search.enqueue"), menuIcon: "text.line.last.and.arrowtriangle.forward")
        }
        // (1.0.93) Add to Playlist is a submenu, not a sheet button
        // — Yingxia `MusicPlaylistMenu`
        // (`App/MusicPlaylistViews.swift:37-52`, 36053c0): a `Menu`
        // of New Playlist plus the playlists, so the row shows the
        // `>` chevron Jack's Yingxia screenshot has. The old button
        // set `viewModel.addToPlaylistTrack` and opened the
        // `AddToPlaylistSheet`; the sheet stays for the other pages'
        // menus (`TrackRowMenu`), which still use it.
        MusicPlaylistMenu(tracks: [track], viewModel: viewModel)
        if let artist = track.displayArtist {
            Button {
                viewModel.artistDestination = artist
            } label: {
                Label(L.string("artist.viewArtist"), menuIcon: "music.mic")
            }
        }
        // (1.0.93) Go to Album shows whenever the song names its
        // album, not only when `canLook` holds. `canLook` needs a
        // catalog source, and a song saved before 1.0.90 records no
        // candidate, so its source is nil and `canLook` is false —
        // that is how the item went missing from this menu (Jack
        // 2026-12-10 05:14 HST). Yingxia's `MusicAlbumMenu`
        // (`App/MusicView.swift:586-599`, 36053c0) shows the item
        // whenever `canLook` holds, and Yingxia's `canLook`
        // (`Sources/TVCore/MusicCollections.swift:90`) is
        // `track.source == nil` — the TVBox-episode check, not a
        // catalog check. The tap still works for a sourceless song:
        // `MusicAlbumLookup.find` falls back to searching QQ/NetEase
        // albums by the album name + artist (see its 1.0.93 note).
        if MusicAlbumLookup.canLook(track) || !(track.album ?? "").isEmpty {
            Button {
                Task { await viewModel.openAlbum(for: track) }
            } label: {
                Label(L.string("collection.viewAlbum"), menuIcon: "square.stack")
            }
        }
        Button {
            playMusicVideo()
        } label: {
            Label(L.string("search.playMV"), menuIcon: "music.note.tv")
        }
        Divider()
        // The download item — Yingxia `MusicDownloadMenuItems`
        // (`App/MusicDownloadsView.swift:485-503`): the check is the
        // saved record plus the queue, not `localFileURL`: a legacy
        // entry with no recorded probe still shows Remove, and
        // tapping Cache on a saved song never re-enqueues it.
        let isSaved = downloadsStore.tracks.contains(where: { $0.id == track.videoId })
        let pendingItem = player.downloadQueue?.item(id: track.videoId)
        // (1.0.93) Own tracks: a server song caches its stream
        // like any other song — Cache / Remove below work on the
        // stream, at original quality (see `downloadSource`). A
        // local file is not a cache entry, so it has NO Cache item
        // at all. A local row can only be here as a legacy entry
        // (a local download fails since 1.0.93, before any record
        // is written); its Remove drops the row and the store's
        // copy, and NEVER the listener's file: `DownloadsStore.save`
        // copies bytes into its own directory, `fileName(for:)`
        // sanitizes the id to one file name under it, and `delete`
        // only removes under that directory — the file in the
        // listener's folder is never the target.
        let isLocalOwn = track.catalogIDs?[.local] != nil
            || downloadsStore.tracks.first(where: { $0.id == track.videoId })?.candidate?.platform == .local
        if isSaved && pendingItem == nil {
            Button(role: .destructive, action: remove) {
                Label(L.string("downloads.removeFromCache"), menuIcon: "trash")
            }
        } else if isSaved || pendingItem != nil {
            Button(role: .destructive, action: remove) {
                Label(L.string("downloads.cancelCaching"), menuIcon: "trash")
            }
        } else if !isLocalOwn {
            Button {
                Task { await player.download(track: track) }
            } label: {
                Label(L.string("search.download"), menuIcon: "arrow.down.circle")
            }
        }
        // Export — Yingxia `exportAction`
        // (`App/MusicDownloadsView.swift:288-300`): only a finished
        // (saved) file exports.
        if isSaved {
            Button(action: share) {
                Label(L.string("downloads.export"), menuIcon: "square.and.arrow.up")
            }
        }
    }

    /// Play a row's MV (same pattern as the search page): the
    /// player only plays the MV of the current track, so a
    /// non-playing row starts playing first and its MV opens once
    /// the track is current.
    private func playMusicVideo() {
        if player.currentTrack?.videoId == track.videoId {
            player.openMusicVideo()
            return
        }
        play()
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            if player.currentTrack?.videoId == track.videoId {
                player.openMusicVideo()
            }
        }
    }
}

/// "Add to Playlist" in a song's menu: New Playlist, which makes one holding the songs, then the
/// playlists — Yingxia `MusicPlaylistMenu` (`App/MusicPlaylistViews.swift:37-52`, 36053c0).
/// `viewModel` is passed in: Yingxia reads its `Store` from the environment; this plugin passes
/// its view model explicitly, as every menu here does.
/// - `excluding`: a playlist to leave out — Yingxia HEAD passes the playlist whose own page the
///   picker is on (`App/MusicSongPicker.swift`, `MusicPickerActions`); the cached page passes nil.
/// - `done`: called after a successful add — Yingxia HEAD passes `picker.end`, so the edit mode
///   closes once the picked songs land in a playlist.
/// - The "Move to…" form (`moving:` in Yingxia HEAD) is not ported: it only exists for the
///   playlist context, which this page never uses.
/// "Add to Playlist" in a song's menu (G5, G6, Yingxia
/// `MusicPlaylistMenu`, `App/MusicPlaylistViews.swift:37-52`, HEAD
/// 1e1ac37): New Playlist… first, which asks for a name at the
/// root (`MusicPlaylistPrompt`) and makes one holding the songs,
/// then the playlists. `excluding` is the list on screen, left out
/// of the choices; with `moving`, the menu is the "Move to
/// Playlist" form for songs picked in that list — they leave it
/// for the one chosen. `done` runs after a choice is made, as edit
/// mode ends — for New Playlist… it runs at once, when the prompt
/// is asked, not when it is answered.
struct MusicPlaylistMenu: View {
    let tracks: [PlaylistTrack]
    let viewModel: AlohaViewModel
    /// The playlist on screen, left out of the choices.
    var excluding: String? = nil
    /// The list the songs are being moved out of, or nil when they
    /// are only being added.
    var moving: String? = nil
    /// After a choice is made, as edit mode ends.
    var done: (() -> Void)? = nil
    /// Before the new-playlist prompt is asked (1.0.114): Now
    /// Playing's menu passes closing the player, because the
    /// prompt is asked at the root (`musicPlaylistPrompts`)
    /// and the full-screen player covers it. Adding to a
    /// playlist that exists needs no prompt and stays in the
    /// player, as Yingxia's menu does.
    var onCreate: (() -> Void)? = nil

    var body: some View {
        Menu {
            Button {
                onCreate?()
                viewModel.playlistPrompt = MusicPlaylistPrompt(.create(tracks, moveFrom: moving))
                done?()
            } label: {
                Label(L.string("search.newPlaylist"), menuIcon: "plus")
            }
            ForEach(viewModel.playlists.filter { $0.playlistId != excluding && $0.playlistId != moving }) { playlist in
                Button {
                    Task {
                        var ok = true
                        for track in tracks {
                            ok = await viewModel.addTrack(track, to: playlist) && ok
                        }
                        // A move is an add plus a removal: the songs
                        // land in the chosen list, then leave the one
                        // they came from (Yingxia `MusicPlaylists.move`,
                        // `MusicPlaylists.swift:118-124`). Each removal
                        // reads the source list as it stands after the
                        // last one, as the picker bar's remove does.
                        if ok, let moving {
                            for track in tracks {
                                if let source = viewModel.playlists.first(where: { $0.playlistId == moving }) {
                                    await viewModel.removeTrack(track, from: source)
                                }
                            }
                        }
                        if ok { done?() }
                    }
                } label: {
                    Label(playlist.displayTitle, menuIcon: "music.note.list")
                }
            }
        } label: {
            if moving != nil {
                Label(L.string("playlist.moveTo"), menuIcon: "arrowshape.turn.up.right")
            } else {
                Label(L.string("search.addToPlaylist"), menuIcon: "text.badge.plus")
            }
        }
    }
}

/// A song on its way: how far it got, or why it stopped, with
/// Retry and Cancel — Yingxia `MusicPendingRow`
/// (`App/MusicDownloadsView.swift:377-439`).
private struct MusicPendingRow: View {
    let item: PendingDownload
    let queue: DownloadQueue
    let player: PlayerViewModel

    var body: some View {
        HStack(spacing: 14) {
            // The same 48pt art as the saved rows (Yingxia
            // `MusicPendingRow`, `MusicDownloadsView.swift:396`:
            // `MusicArtwork(url: item.track.artwork, size:
            // MusicLayout.art)`).
            if let cover = item.track.coverURL {
                AsyncImage(url: cover) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: "music.note")
                    .frame(width: 48, height: 48)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.track.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(statusText)
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(2)
                    .foregroundStyle(item.status == .failed
                        ? player.themeAmber // theme failure amber
                        : Color.secondary)
            }
            Spacer(minLength: 8)
            if item.status == .failed {
                Button { queue.retry(item.id) } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.body.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L.string("player.retry"))
            } else {
                DownloadState(status: DownloadState.Status(item.status), fraction: item.fraction, accent: player.themeAccent, amber: player.themeAmber)
            }
            Button { queue.remove([item.id]) } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L.string("downloads.cancelCaching"))
        }
        .padding(.vertical, 6)
    }

    /// Yingxia `MusicPendingRow.status`
    /// (`App/MusicDownloadsView.swift:424`).
    private var statusText: String {
        switch item.status {
        case .queued: L.string("downloads.waiting")
        case .paused: L.string("downloads.paused")
        case .downloading:
            if let expected = item.expected, expected > 0 {
                String(format: L.string("downloads.progressOf"),
                       ByteCountFormatter.string(fromByteCount: item.received, countStyle: .file),
                       ByteCountFormatter.string(fromByteCount: expected, countStyle: .file))
            } else {
                L.string("downloads.caching")
            }
        case .finishing: L.string("downloads.finishing")
        case .failed: item.failure ?? L.string("downloads.failed")
        }
    }
}

/// A download's state beside a song name: progress, waiting,
/// failed, or cached — Yingxia `DownloadState`
/// (`App/DownloadsView.swift:1468-1496`), over
/// `DownloadItem.Status` (completed / failed / downloading /
/// finishing / queued / paused). The ring is 13pt on iOS:
/// `DownloadState.size` is `DownloadMetrics.thumb > 60 ? 24 : 13`
/// (`:1473`) and the iOS thumb is 46 (`:548`). The pending rows
/// map from `PendingDownload.Status`; the saved rows are
/// completed. (1.0.92) Module-internal, not private: the shared
/// `MusicTrackRow` draws the slot too.
struct DownloadState: View {
    enum Status: Equatable {
        case completed, downloading, finishing, queued, paused, failed

        init(_ pending: PendingDownload.Status) {
            switch pending {
            case .queued: self = .queued
            case .paused: self = .paused
            case .downloading: self = .downloading
            case .finishing: self = .finishing
            case .failed: self = .failed
            }
        }
    }

    static var size: CGFloat { 13 }

    let status: Status
    let fraction: Double
    let accent: Color
    let amber: Color

    var body: some View {
        Group {
            switch status {
            case .completed:
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(accent)
                    .accessibilityLabel(L.string("downloads.cached"))
            case .failed:
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(amber) // theme failure amber
                    .accessibilityLabel(L.string("downloads.failed"))
            case .downloading, .finishing:
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 2)
                    Circle().trim(from: 0, to: max(0.03, fraction))
                        .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 13, height: 13)
                .accessibilityLabel(L.string("downloads.caching"))
            case .queued, .paused:
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L.string("downloads.inQueue"))
            }
        }
        .font(.system(size: 13))
        .animation(.smooth, value: fraction)
    }
}

// MARK: - Share sheet

/// UIActivityViewController over one file URL.
/// (1.0.91) Module-internal, not private: the collection page's
/// export sheet (`MusicCollectionView`) uses it too.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}


// MARK: - 下载选源页 (Coda DownloadSourcePicker, whole page)
//
// Coda `DownloadSourcePicker` (Features/Shared/
// DownloadSourcePicker.swift:12-86): the sheet a single-song
// download opens — song header (:25-31), 自动 section
// （自动选择音源 + the 下载音质 tier, 按指定音质自动选择 tier
// submenu, footer 按音源列表顺序查找，与直接下载相同。,
// :32-42), one section per enabled custom source with one
// row per platform and tier (CustomSourceSections :88-175),
// title 选择下载音源 (:48), toolbar 取消 / 查询其余
// (magnifyingglass, disabled while searching or nothing
// unasked, help 查询还没有结果的音源，每个平台查到可用音质
// 即停， :52-62). Opening it asks nothing (:9-10); tapping
// an unasked row asks it, tapping a found row downloads
// from it (candidateRow :110-145), leaving cancels the
// asking (:67). Rows are SourceOptionLabel (:177-221) via
// AlohaSourceOptionLabel, detail in Coda's words
// (detail :146-167, formatted in `queryCustomRow`), red
// warning when the file holds less than the tier asked
// (warning :169-175), 最佳 badge on the best found row
// (search.bestPin, :41). The tier submenu is Coda
// `DownloadQualityMenu` (TrackDownloadButton.swift:137-158):
// fixed tiers, the 下载音质 tier marked （默认）, a choice
// applies to this download only.
// Aloha wiring: custom sources are the enabled LX sources
// (`player.customSourceSections`, the 音源优选 page's rows);
// a pick enqueues with its pin/tier on the queue item
// (`player.download(track:quality:pin:)`), so pause/relaunch
// resolve from the same source. Gaps stated: Coda's
// metered-network confirm (MeteredDownloadCenter, :75-82)
// has no Aloha counterpart — downloads already queue
// directly everywhere else; a source that failed to load
// shows no failure line (Aloha's LX rows carry no load
// failure, only declared tiers), and an empty section reads
// 尚未加载，查询时载入 (:98-102) as Coda's unloaded state.
struct AlohaDownloadSourcePicker: View {
    let track: PlaylistTrack
    @ObservedObject var viewModel: AlohaViewModel
    @Environment(\.dismiss) private var dismiss
    /// Row answers by row id (Coda DownloadCandidateResult):
    /// found carries the claim/detail/held title
    /// `queryCustomRow` formatted; failed its reason.
    @State private var answers: [String: Answer] = [:]
    @State private var querying: Set<String> = []
    @State private var isQueryingRest = false
    @State private var queryRestTask: Task<Void, Never>?

    private enum Answer {
        case found(claim: String?, detail: String, heldTitle: String)
        case failed(String)
    }

    private var player: PlayerViewModel { viewModel.player }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title).font(.headline).lineLimit(2)
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
                Section {
                    Button { download(quality: nil, pin: nil) } label: {
                        LabeledContent(L.string("coda.downloadPicker.autoSelect"),
                                       value: player.downloadQualityLevel.title)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    qualityMenu
                } header: {
                    Text(L.string("coda.downloadPicker.auto"))
                } footer: {
                    Text(L.string("coda.downloadPicker.autoFooter"))
                }
                ForEach(player.customSourceSections) { section in
                    customSection(section)
                }
                }
                .settingsGlassRows(store: viewModel.settingsStore)
            }
            // Theme canvas + glass rows (Jack
            // 2026-12-26), the 音源优选 page's
            // construction; Coda's pageFormStyle kept
            // the system grouped ground here.
            .settingsGlassPage(store: viewModel.settingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("coda.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { startQueryingRest() } label: {
                        Label(L.string("coda.sourcePicker.queryRest"),
                              systemImage: "magnifyingglass")
                    }
                    .disabled(isQueryingRest || !hasUnasked)
                    .help(L.string("coda.downloadPicker.queryRestHelp"))
                }
            }
        }
        .onDisappear { queryRestTask?.cancel() }
    }

    private var subtitle: String {
        [track.displayArtist ?? "", track.album ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// 按指定音质自动选择 (DownloadQualityMenu showsIcon:
    /// false, DownloadSourcePicker.swift:39;
    /// TrackDownloadButton.swift:144-158).
    private var qualityMenu: some View {
        Menu {
            ForEach(AlohaDownloadQuality.fixedChoices) { choice in
                if let level = choice.fixedLevel {
                    Button(level == player.downloadQualityLevel
                           ? String(format: L.string("coda.menu.qualityWithDefault"), choice.title)
                           : choice.title) {
                        download(quality: level, pin: nil)
                    }
                }
            }
        } label: {
            Text(L.string("coda.downloadPicker.byQuality"))
        }
    }

    // MARK: - 自定义音源 sections (DownloadSourcePicker.swift:88-175)

    private func customSection(_ section: PlayerViewModel.CustomSourceSection) -> some View {
        Section {
            if section.rows.isEmpty {
                Text(L.string("coda.sourcePicker.customNotLoaded"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(section.rows) { row in
                candidateRow(row)
            }
        } header: {
            HStack(spacing: 6) {
                Text(section.name)
                if section.rows.contains(where: { querying.contains($0.id) }) {
                    AlohaLoadingMark(size: 14, color: player.themeAccent)
                }
            }
            .textCase(nil)
        }
    }

    private func candidateRow(_ row: PlayerViewModel.CustomSourceRow) -> some View {
        let answer = answers[row.id]
        let found: Bool = if case .found? = answer { true } else { false }
        let isQuerying = querying.contains(row.id)
        let canAsk = !found && !isQuerying
        return Button {
            if found {
                download(quality: nil, pin: DownloadPin(
                    provider: row.provider, platform: row.platform.rawValue,
                    quality: row.quality.rawValue))
            } else if canAsk {
                Task { await ask(row) }
            }
        } label: {
            AlohaSourceOptionLabel(
                title: "\(platformName(row.platform)) · \(tokenTitle(row))",
                detail: detail(row, answer: answer, isQuerying: isQuerying),
                warning: warning(row, answer: answer),
                isLoading: isQuerying,
                isAvailable: found || canAsk,
                isBest: bestRowID == row.id,
                accent: player.themeAccent)
        }
        .buttonStyle(.plain)
        .disabled(!found && !canAsk)
    }

    private func detail(_ row: PlayerViewModel.CustomSourceRow,
                        answer: Answer?, isQuerying: Bool) -> String {
        if isQuerying { return L.string("coda.sourcePicker.querying") }
        switch answer {
        case nil:
            return L.string("coda.sourcePicker.notQueried")
        case .failed(let reason)?:
            return reason
        case .found(_, let detail, _)?:
            return detail
        }
    }

    /// Red line when the found file holds less than the tier
    /// asked (DownloadSourcePicker.swift:169-175; wording
    /// Models.swift:767-773 via coda.sourcePicker.belowTier).
    private func warning(_ row: PlayerViewModel.CustomSourceRow,
                         answer: Answer?) -> String? {
        guard case .found(let claim, let detail, let heldTitle)? = answer else { return nil }
        let held = claim.flatMap(AlohaExpectedQualityLevel.claimed) ?? row.level
        // queryCustomRow drops the tier title from the detail
        // exactly when the held tier is below the asked one
        // (detail :146-167), which also catches a claim that
        // names the asked tier over a smaller file.
        let dropped = detail != heldTitle && !detail.hasPrefix(heldTitle)
        guard rank(held) < rank(row.level) || dropped else { return nil }
        return String(format: L.string("coda.sourcePicker.belowTier"), heldTitle)
    }

    /// The best found row (search.bestPin): highest held
    /// tier, first such row in list order.
    private var bestRowID: String? {
        var best: (id: String, rank: Int)?
        for row in player.customSourceSections.flatMap(\.rows) {
            guard case .found(let claim, _, _)? = answers[row.id] else { continue }
            let held = claim.flatMap(AlohaExpectedQualityLevel.claimed) ?? row.level
            if best == nil || rank(held) > best!.rank {
                best = (row.id, rank(held))
            }
        }
        return best?.id
    }

    private func rank(_ level: AlohaExpectedQualityLevel) -> Int {
        AlohaExpectedQualityLevel.allCases.firstIndex(of: level) ?? 0
    }

    private func platformName(_ platform: MusicPlatform) -> String {
        switch platform {
        case .qq: return L.string("music.platform.qq")
        case .netease: return L.string("music.platform.netease")
        case .migu: return L.string("music.platform.migu")
        case .kuwo: return L.string("music.platform.kuwo")
        case .ext: return L.string("music.platform.ext")
        case .server: return L.string("music.platform.server")
        case .local: return L.string("music.platform.local")
        }
    }

    /// Coda tokenTitle (LXQualityToken.swift:38, :47-49):
    /// flac24bit reads Hi-Res（24bit）.
    private func tokenTitle(_ row: PlayerViewModel.CustomSourceRow) -> String {
        row.quality == .flac24bit
            ? row.level.title + "（24bit）" : row.level.title
    }

    // MARK: - Asking (DownloadSourceSearch.start/query)

    private var hasUnasked: Bool {
        player.customSourceSections.flatMap(\.rows)
            .contains { answers[$0.id] == nil }
    }

    /// 查询其余： ask every unasked row, one task per
    /// source+platform, tiers highest first, stopping a
    /// platform once a usable tier is found (toolbar help,
    /// DownloadSourcePicker.swift:58-61).
    private func startQueryingRest() {
        guard !isQueryingRest else { return }
        var groups: [String: [PlayerViewModel.CustomSourceRow]] = [:]
        var order: [String] = []
        for row in player.customSourceSections.flatMap(\.rows)
        where answers[row.id] == nil && !querying.contains(row.id) {
            let key = "\(row.provider)|\(row.platform.rawValue)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(row)
        }
        guard !order.isEmpty else { return }
        isQueryingRest = true
        queryRestTask = Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                for key in order {
                    let rows = (groups[key] ?? []).sorted {
                        rank($0.level) > rank($1.level)
                    }
                    group.addTask { @MainActor in
                        for row in rows {
                            if Task.isCancelled { break }
                            if await ask(row) { break }
                        }
                    }
                }
            }
            isQueryingRest = false
        }
    }

    /// Ask one row; true when it found a usable tier.
    @discardableResult
    @MainActor
    private func ask(_ row: PlayerViewModel.CustomSourceRow) async -> Bool {
        querying.insert(row.id)
        defer { querying.remove(row.id) }
        do {
            let answer = try await player.queryCustomRow(row, for: track)
            answers[row.id] = .found(claim: answer.claim,
                                     detail: answer.detail,
                                     heldTitle: answer.heldTitle)
            return true
        } catch let error as SourceError {
            answers[row.id] = .failed(L.sourceErrorText(error))
            return false
        } catch {
            answers[row.id] = .failed(error.localizedDescription)
            return false
        }
    }

    private func download(quality: AlohaExpectedQualityLevel?, pin: DownloadPin?) {
        let track = track
        dismiss()
        Task { await player.download(track: track, quality: quality, pin: pin) }
    }
}
