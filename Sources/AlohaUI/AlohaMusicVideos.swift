import SwiftUI

// MARK: - Music Videos (映匣 MV 页, Jack 2026-12-19)
//
// 框体、文案、列表来源逐项对照映匣 1.8.58
// App/MusicVideoViews.swift 的 MusicVideosView
// (:112-204):喜欢的歌曲在前、最近播放去重在后、上限
// 100,点一首歌播放它的 MV,查找中行尾转圈且整表禁用,
// 找不到明说。入口是资料库分组的 MV 磁贴
// (App/MusicLibraryGroup.swift:68,116-117)。
// 默认风格严格按映匣;沉浸风格框体同尺寸,皮肤换 Coda
// 元素(artwork 背景、中性色,同播客页/最近播放沉浸);
// Coda 无 MV 页,不自创版式,只换背景与点缀色。
// 功能接线是 Aloha 的:MV 查找走既有
// PlayerViewModel.playMusicVideo(for:queue:at:),辨识按
// 映匣 MusicVideoFinder(Sources/TVCore/MusicVideos.swift:
// 15-118):QQ 目录里这首歌登记的 MV(自有 QQ 条目优先,
// 否则 QQ 搜索同录音),取最高 MP4;QQ 没登记就是没有,
// 弹窗明说(暂时无法完成/没有找到这首歌的 MV。/好,
// 映匣 RootView.swift:231-233 的 store.error 弹窗形)。
// YouTube 曲目播它自己的视频,无 HLS 同样弹窗。最新 MV
// 货架(MusicVideoShelf,:206-278)列 QQ 最新 MV 清单
// (Aloha 无 Listenify 扩展源),点播同映匣。

/// Liked and recently played songs, each playing its music
/// video when tapped (Yingxia `MusicVideosView`,
/// App/MusicVideoViews.swift:112-204).
struct AlohaMusicVideosView: View {
    @ObservedObject var viewModel: AlohaViewModel
    @ObservedObject private var settingsStore: PluginSettingsStore
    /// 沉浸 (Coda) or 默认 (Yingxia), the same style switch
    /// as the rest of the music page.
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }

    /// Recently played tracks, loaded once on appear; liked
    /// songs read live from the view model.
    @State private var historyTracks: [PlaylistTrack] = []
    @State private var isLoaded = false
    /// The song whose MV is being looked up
    /// (MusicVideoViews.swift:114 `lookingID`).
    @State private var lookingID: String?
    @State private var showsNotFound = false

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }

    /// 默认: the theme accent where Yingxia puts its brand
    /// accent (MusicVideoViews.swift:173); 沉浸: neutral
    /// `.primary`, as the podcast page's accent does.
    private var accent: Color {
        immersive ? .primary : settingsStore.settings.themeAccent
    }

    /// Liked songs first, then recently played ones not
    /// already listed, capped at 100
    /// (MusicVideoViews.swift:118-129). Yingxia drops a
    /// source's episodes (`track.source == nil`); Aloha's
    /// equivalent is `isOwn` — server/local/drive/podcast
    /// tracks carry a `.server`/`.local` ref and have no
    /// MV lookup.
    private var tracks: [PlaylistTrack] {
        var seen: Set<String> = []
        var tracks: [PlaylistTrack] = []
        for track in viewModel.favorites.tracks + historyTracks {
            guard !track.isOwn, seen.insert(track.videoId).inserted else { continue }
            tracks.append(track)
            if tracks.count >= 100 { break }
        }
        return tracks
    }

    var body: some View {
        ScrollView {
            // rowSpacing 2 (MusicLayout, App/MusicView.swift:422)
            LazyVStack(alignment: .leading, spacing: 2) {
                if immersive { AlohaYingxiaCoverPlaceholder() }
                // MusicVideoViews.swift:140-150: the hint line
                // over the list, 14 under it. The page title
                // itself is the navigation title below
                // (`screenTitle`, :186), as on Aloha's other
                // library pages.
                Text(L.string("mv.tapHint"))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.bottom, 14)
                if tracks.isEmpty {
                    if isLoaded {
                        // EmptyResults (MusicVideoViews.swift:
                        // 151-155), minHeight 320; Aloha's form
                        // is the podcast page's glass disc.
                        emptyResults
                            .frame(minHeight: 320)
                    }
                } else {
                    ForEach(Array(tracks.enumerated()), id: \.element.videoId) { index, track in
                        Button { play(track, at: index) } label: {
                            row(track)
                        }
                        .glassRow()
                        .disabled(lookingID != nil)
                        .accessibilityIdentifier("music.videos.row")
                        .accessibilityLabel(Text([track.title, track.displayArtist ?? ""]
                            .filter { !$0.isEmpty }.joined(separator: ", ")))
                    }
                }
            }
            // pageContainer (MusicVideoViews.swift:183-184):
            // 16pt gutter, content at most 1240pt.
            .padding(16)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !immersive { ThemeBackdrop(settings: settingsStore.settings) }
        }
        // 沉浸: Coda artwork backdrop from the first listed
        // song (同 HistoryAllView / AlohaPodcastsView).
        .alohaYingxiaDetailCover(
            coverURL: tracks.first?.coverURL, enabled: immersive)
        .tint(accent)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alohaPlayerInset(player: viewModel.player)
        // 暂时无法完成 / 没有找到这首歌的 MV。/ 好 — Yingxia's
        // error alert shape (`App/RootView.swift:231-233`:
        // title "Unable to Complete", the message, OK).
        .alert(L.string("mv.unableToComplete"), isPresented: $showsNotFound) {
            Button(L.string("plugin.ok"), role: .cancel) {}
        } message: {
            Text(L.string("mv.notFound"))
        }
        .task {
            historyTracks = await viewModel.loadAllHistory().compactMap(\.track)
            isLoaded = true
        }
    }

    /// One song row (MusicVideoViews.swift:157-181):
    /// artwork 48 (MusicLayout.art), gap 14, headline title
    /// over subheadline artist, then the play glyph — or
    /// the lookup spinner while this song is being looked
    /// up. Yingxia's artwork placeholder symbol is
    /// "music.note.tv" (:161).
    private func row(_ track: PlaylistTrack) -> some View {
        HStack(spacing: 14) {
            CachedCoverImage(url: track.coverURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "music.note.tv")
                        .font(.system(size: 48 * 0.32))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(
                cornerRadius: max(4, 48 * 0.12), style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title).font(.headline).lineLimit(1)
                    .foregroundStyle(.primary)
                if let artist = track.displayArtist {
                    Text(artist).font(.subheadline)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if lookingID == track.videoId {
                AlohaLoadingMark(size: 28)
            } else {
                Image(systemName: "play.rectangle.fill")
                    .font(.title3).foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    /// EmptyResults' Aloha form (同 PodcastEmptyResults):
    /// glass disc + title + message.
    private var emptyResults: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note.tv")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 84, height: 84)
                .glassSurface(.regular, in: Circle())
                .padding(.bottom, 4)
            Text(L.string("mv.emptyTitle")).font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
            Text(L.string("mv.emptyMessage"))
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }

    /// Tap a song: look its MV up, then play it; a song
    /// with no MV says so instead of failing silently
    /// (MusicVideoViews.swift:190-204).
    private func play(_ track: PlaylistTrack, at index: Int) {
        guard lookingID == nil else { return }
        lookingID = track.videoId
        let queue = tracks
        Task { @MainActor in
            let played = await viewModel.player.playMusicVideo(
                for: track, queue: queue, at: index)
            lookingID = nil
            if !played { showsNotFound = true }
        }
    }
}

/// The Play MV not-found alert for every entry that is not
/// the MV page (row menus in search / artist / collection /
/// downloads / own library / home, Now Playing): those call
/// `PlayerViewModel.openMusicVideo()`, which sets
/// `mvNotFoundPresented` when the lookup finds no MV, and
/// this host — mounted once at the root, Yingxia's
/// `store.error` alert position (`App/RootView.swift:
/// 231-233`) — shows 暂时无法完成 / 没有找到这首歌的 MV。/ 好
/// instead of the tap failing silently (Jack 2026-12-19).
struct MusicVideoNotFoundAlert: ViewModifier {
    @Bindable var player: PlayerViewModel

    func body(content: Content) -> some View {
        content.alert(L.string("mv.unableToComplete"),
                      isPresented: $player.mvNotFoundPresented) {
            Button(L.string("plugin.ok"), role: .cancel) {}
        } message: {
            Text(L.string("mv.notFound"))
        }
    }
}

/// The newest music videos QQ lists, as a shelf on the Music
/// page beside the catalogs' charts and playlists (Yingxia
/// `MusicVideoShelf`, App/MusicVideoViews.swift:206-278): a
/// shelf that can't load shows nothing at all, leaving no
/// hole in the page. 默认 draws Yingxia's card; 沉浸 keeps
/// the same frame with neutral colours (Coda has no MV
/// shelf, so no layout is invented).
struct LatestMusicVideoShelf: View {
    @ObservedObject var viewModel: AlohaViewModel
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    private var immersive: Bool { miniBarStyle == .coda }
    @State private var listings: [MusicVideoListing] = []
    @State private var lookingID: String?
    @State private var showsNotFound = false

    var body: some View {
        Group {
            if !listings.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L.string("mv.latest"))
                        .font(immersive ? .title2.weight(.semibold) : .title3.weight(.bold))
                        .foregroundStyle(.primary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(listings) { listing in card(listing) }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(.bottom, 28)
            }
        }
        .task {
            if listings.isEmpty { listings = await MusicVideoFinder.shared.latest() }
        }
        .alert(L.string("mv.unableToComplete"), isPresented: $showsNotFound) {
            Button(L.string("plugin.ok"), role: .cancel) {}
        } message: {
            Text(L.string("mv.notFound"))
        }
        .accessibilityIdentifier("music.videos.shelf")
    }

    private func card(_ listing: MusicVideoListing) -> some View {
        let width: CGFloat = 200
        return Button { play(listing) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary)
                    AsyncImage(url: listing.artwork) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "music.note.tv").foregroundStyle(.secondary)
                    }
                    if lookingID == listing.id { AlohaLoadingMark(size: 28) }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(listing.title).font(.headline).lineLimit(1).foregroundStyle(.primary)
                Text(listing.artist).font(.subheadline).lineLimit(1).foregroundStyle(.secondary)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(lookingID != nil)
        .accessibilityIdentifier("music.videos.shelf.row")
        .accessibilityLabel(Text([listing.title, listing.artist].joined(separator: ", ")))
    }

    private func play(_ listing: MusicVideoListing) {
        guard lookingID == nil else { return }
        lookingID = listing.id
        Task { @MainActor in
            let opened = await viewModel.player.playMusicVideo(listing)
            lookingID = nil
            if !opened { showsNotFound = true }
        }
    }
}
