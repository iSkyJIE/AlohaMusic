// Motion cover (Coda 0.1.7, Wow-CaiCai/Coda 1e8deb6):
// AppleMusicWebCatalog.swift + MotionCoverMatcher.swift +
// MotionCoverStore.swift + NowPlayingMotionCover.swift,
// adapted to Aloha's PlaylistTrack (title/artist/album/
// durationSeconds). Experimental, off by default
// (SettingsView playback card, above player style).
import AVFoundation
import SwiftUI
import UIKit

/// One switch for every animated-artwork surface
/// (Jack 2026-12-26 23:19 HST: 一个开关全打开,
/// 现在分3个 — detail header, immersive player,
/// lock screen). The single key is the former
/// master `aloha.motionCoverEnabled`, default on;
/// the old lock/detail keys migrate once: any of
/// the three ever on (an unset key showed on in
/// Settings, so it counts as on) keeps the merged
/// switch on, only all three explicitly off turns
/// it off. Old keys are removed so turning the
/// single switch off later cannot be undone by a
/// stale lock/detail value.
enum AlohaMotionCoverSwitch {
    static let key = "aloha.motionCoverEnabled"
    private static let migratedKey =
        "aloha.motionCoverSingleSwitchMigrated"
    private static let legacyKeys = [
        "aloha.lockMotionCoverEnabled",
        "aloha.detailMotionCoversEnabled",
    ]

    static func migrateIfNeeded(
        _ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: migratedKey)
        else { return }
        let values = ([key] + legacyKeys).map {
            defaults.object(forKey: $0) as? Bool
        }
        // On unless every old switch was explicitly
        // turned off.
        let merged = !values.allSatisfy { $0 == false }
        defaults.set(merged, forKey: key)
        for legacy in legacyKeys {
            defaults.removeObject(forKey: legacy)
        }
        defaults.set(true, forKey: migratedKey)
    }

    /// Synchronous read for non-view callers;
    /// migrates first, default on (`object ?? true`,
    /// matching Settings @AppStorage = true).
    static var isEnabled: Bool {
        migrateIfNeeded()
        return UserDefaults.standard.object(
            forKey: key) as? Bool ?? true
    }
}


/// Foreground state for motion-cover playback
/// (Jack 2026-12-29 22:50 HST: Gnoix 插件版沉浸
/// 动态封面不会动、沉浸播放器的也不会动).
/// Both motion surfaces gated playback on
/// SwiftUI `scenePhase == .active`. That value
/// is the phase of the SwiftUI Scene containing
/// the view (Apple, ScenePhase): in the IPA the
/// view sits in the app's WindowGroup and reads
/// active in the foreground. In the Gnoix
/// plugin the view is hosted by the host app
/// (its SceneDelegate loads plugins before the
/// window appears, AlohaModule.swift), outside
/// a SwiftUI Scene of its own, so scenePhase
/// never reads active there and both videos
/// stayed paused on their first frame. Read
/// the application state instead -- the same
/// signal in both forms -- and follow the
/// UIKit activation notifications (Apple,
/// UIApplication.didBecomeActiveNotification /
/// willResignActiveNotification), so background
/// still pauses and foreground resumes.
@MainActor
final class AlohaForegroundState: ObservableObject {
    static let shared = AlohaForegroundState()
    @Published private(set) var isActive =
        UIApplication.shared.applicationState == .active
    private var observers: [NSObjectProtocol] = []
    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                if self?.isActive != true { self?.isActive = true }
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                if self?.isActive != false { self?.isActive = false }
            }
        })
    }
}

/// Thermal / low-power load shedding (batchOC, Jack
/// 2026-12-31 16:47 HST 未做的一起做; expanded Duo
/// hotter, 15:14 HST). Apple, "Responding to power
/// notifications" + ProcessInfo.thermalState:
/// nominal enable all; fair defer work not needed
/// immediately; serious reduce screen updates and
/// animations; critical reduce or stop all work
/// and power-intensive subsystems. One shared
/// observer in the AlohaForegroundState shape:
/// direct isLowPowerModeEnabled reads never
/// re-render a page already open, so a state
/// change mid-page paused nothing. Same-value
/// guard before publish (batchMZ lesson).
/// Playback itself and AutoMix are never shed.
@MainActor
final class AlohaThermalState: ObservableObject {
    static let shared = AlohaThermalState()
    @Published private(set) var thermal =
        ProcessInfo.processInfo.thermalState
    @Published private(set) var lowPower =
        ProcessInfo.processInfo.isLowPowerModeEnabled
    private var observers: [NSObjectProtocol] = []
    private init() {
        let center = NotificationCenter.default
        for name in [ProcessInfo.thermalStateDidChangeNotification,
                     .NSProcessInfoPowerStateDidChange,
                     UIApplication.didBecomeActiveNotification] {
            observers.append(center.addObserver(
                forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }
    private func refresh() {
        let nextThermal = ProcessInfo.processInfo.thermalState
        if nextThermal != thermal { thermal = nextThermal }
        let nextLow = ProcessInfo.processInfo.isLowPowerModeEnabled
        if nextLow != lowPower { lowPower = nextLow }
    }
    /// fair defers new work: no new dynamic-cover
    /// fetch; one already playing keeps playing.
    var motionFetchAllowed: Bool {
        thermal == .nominal && !lowPower
    }
    /// serious reduces animations: dynamic cover
    /// pauses on its still; critical same.
    var motionPlayAllowed: Bool {
        thermal != .serious && thermal != .critical && !lowPower
    }
    /// Fluid frame rate: 30 nominal, halved at
    /// fair, 10 at serious, stopped at critical.
    var fluidFPS: Int {
        switch thermal {
        case .nominal: return 30
        case .fair: return 15
        case .serious: return 10
        case .critical: return 0
        @unknown default: return 10
        }
    }
    /// Fluid drawable long side: the existing
    /// 640 / low-power 480 values, thermal takes
    /// the stricter of the two signals.
    var fluidLimit: CGFloat {
        (thermal == .nominal && !lowPower) ? 640 : 480
    }
    /// Spectrum sampling (tap + FFT) is pure
    /// computation: off from serious. The sound
    /// tap AutoMix needs is independent
    /// (MusicSoundController), never shed.
    var spectrumAllowed: Bool {
        thermal != .serious && thermal != .critical
    }
    var shimmerAllowed: Bool {
        thermal != .serious && thermal != .critical
    }
    /// Scroll cover-blur cap: 24 nominal/fair,
    /// halved at serious, none at critical (the
    /// solid reconnect still runs).
    var coverBlurCap: CGFloat {
        switch thermal {
        case .nominal, .fair: return 24
        case .serious: return 12
        case .critical: return 0
        @unknown default: return 12
        }
    }
}

/// Reads the data Apple Music's public web pages embed for their own rendering
/// (`serialized-server-data`). No account or developer token is involved. The
/// shape is undocumented, so everything here is optional: a page that no longer
/// parses just means no motion artwork.
enum AppleMusicPage {
    struct AlbumHit: Equatable, Sendable {
        let id: String
        let title: String
        let artists: [String]
    }

    struct SongHit: Equatable, Sendable {
        let albumID: String
        let title: String
        let artists: [String]
    }

    struct CollectionHit: Equatable, Sendable {
        let id: String
        let title: String
    }

    struct AlbumTrack: Equatable, Sendable {
        let title: String
        let artist: String
        /// Seconds.
        let duration: TimeInterval
    }

    struct Album: Equatable, Sendable {
        let id: String
        let title: String
        let artists: [String]
        let tracks: [AlbumTrack]
        /// HLS master playlists: the 3:4 cut made for phones, and the square one.
        let tallVideo: URL?
        let squareVideo: URL?
    }

    private typealias Object = [String: Any]

    private static func sections(in html: String) -> [Object]? {
        guard let marker = html.range(of: "id=\"serialized-server-data\""),
              let open = html.range(of: ">", range: marker.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex),
              let root = try? JSONSerialization.jsonObject(with: Data(html[open.upperBound..<close.lowerBound].utf8)) else { return nil }
        let pages = root as? [Object] ?? (root as? Object)?["data"] as? [Object]
        return (pages?.first?["data"] as? Object)?["sections"] as? [Object]
    }

    private static func items(_ section: Object) -> [Object] { section["items"] as? [Object] ?? [] }

    private static func titles(_ links: Any?) -> [String] {
        (links as? [Object] ?? []).compactMap { $0["title"] as? String }.filter { !$0.isEmpty }
    }

    private static func descriptor(_ item: Object) -> (kind: String, id: String, url: String)? {
        guard let value = item["contentDescriptor"] as? Object, let kind = value["kind"] as? String,
              let id = (value["identifiers"] as? Object)?["storeAdamID"] as? String else { return nil }
        return (kind, id, value["url"] as? String ?? "")
    }

    /// Nil when the page carries no data at all, as opposed to no results.
    static func search(_ html: String) -> (albums: [AlbumHit], songs: [SongHit],
                                            playlists: [CollectionHit], artists: [CollectionHit])? {
        guard let sections = sections(in: html) else { return nil }
        var albums: [AlbumHit] = [], songs: [SongHit] = []
        var playlists: [CollectionHit] = [], artistHits: [CollectionHit] = []
        var seenAlbums = Set<String>(), seenSongs = Set<String>()
        var seenPlaylists = Set<String>(), seenArtists = Set<String>()
        for item in sections.flatMap(items) {
            guard let found = descriptor(item) else { continue }
            let title = item["title"] as? String ?? titles(item["titleLinks"]).first ?? ""
            // The mixed "top" section labels its rows ("专辑 · 周杰伦") instead of
            // linking the artist; the typed sections list the same hits again.
            let artists = titles(item["subtitleLinks"])
            // Playlist and artist rows carry no credited
            // artist links; their own title is the match.
            if found.kind == "playlist" || found.kind == "artist" {
                guard !title.isEmpty else { continue }
                if found.kind == "playlist", seenPlaylists.insert(found.id).inserted {
                    playlists.append(.init(id: found.id, title: title))
                }
                if found.kind == "artist", seenArtists.insert(found.id).inserted {
                    artistHits.append(.init(id: found.id, title: title))
                }
                continue
            }
            guard !title.isEmpty, !artists.isEmpty else { continue }
            switch found.kind {
            case "album":
                if seenAlbums.insert(found.id).inserted { albums.append(.init(id: found.id, title: title, artists: artists)) }
            case "song":
                // …/album/<slug>/<album id>?i=<song id>
                guard let parts = URLComponents(string: found.url), parts.path.contains("/album/"),
                      let album = parts.path.split(separator: "/").last.map(String.init), Int(album) != nil,
                      seenSongs.insert(found.id).inserted else { continue }
                songs.append(.init(albumID: album, title: title, artists: artists))
            default: continue
            }
        }
        return (albums, songs, playlists, artistHits)
    }

    static func album(_ html: String) -> Album? {
        guard let sections = sections(in: html),
              let header = sections.first(where: { ($0["id"] as? String)?.hasPrefix("album-detail-header") == true })
                .flatMap({ items($0).first }),
              let id = descriptor(header)?.id, let title = header["title"] as? String else { return nil }
        let artists = titles(header["subtitleLinks"])
        let tracks = sections.filter { ($0["id"] as? String)?.hasPrefix("track-list - ") == true }.flatMap(items)
            .compactMap { item -> AlbumTrack? in
                guard let title = item["title"] as? String else { return nil }
                return AlbumTrack(title: title, artist: item["artistName"] as? String ?? artists.first ?? "",
                                  duration: (item["duration"] as? Double ?? 0) / 1000)
            }
        return Album(id: id, title: title, artists: artists, tracks: tracks,
                     tallVideo: video(header["tallVideoArtwork"], "motionDetailTall"),
                     squareVideo: video(header["videoArtwork"], "motionDetailSquare"))
    }

    struct ArtistHit: Equatable, Sendable { let id: String; let name: String }
    struct Artist: Equatable, Sendable {
        let id: String; let name: String
        let squareVideo: URL?; let wideVideo: URL?
        /// Song titles listed on the artist page,
        /// for namesake cross-check (batchPJ).
        var songTitles: [String] = []
    }
    /// 91vrvd/Coda AppleMusicWebCatalog.swift searchArtists/artist:
    /// ArtistDetailHeader, motionArtistSquare1x1 / Fullscreen16x9 / Wide16x9.
    static func searchArtists(_ html: String) -> [ArtistHit]? {
        guard let sections = sections(in: html) else { return nil }
        var artists: [ArtistHit] = []; var seen = Set<String>()
        for item in sections.flatMap(items) {
            guard let found = descriptor(item), found.kind == "artist" else { continue }
            let name = item["title"] as? String ?? titles(item["titleLinks"]).first ?? ""
            guard !name.isEmpty, seen.insert(found.id).inserted else { continue }
            artists.append(.init(id: found.id, name: name))
        }
        return artists
    }
    static func artist(_ html: String) -> Artist? {
        guard let sections = sections(in: html),
              let header = sections.first(where: { ($0["id"] as? String)?.contains("ArtistDetailHeader") == true })
                .flatMap({ items($0).first }),
              let id = descriptor(header)?.id, let name = header["title"] as? String else { return nil }
        let songTitles = sections.flatMap(items).compactMap { item -> String? in
            guard descriptor(item)?.kind == "song" else { return nil }
            return item["title"] as? String
        }
        return Artist(id: id, name: name,
                      squareVideo: video(header["videoArtwork"], "motionArtistSquare1x1"),
                      wideVideo: video(header["wideVideoArtwork"], "motionArtistFullscreen16x9")
                          ?? video(header["wideVideoArtwork"], "motionArtistWide16x9"),
                      songTitles: songTitles)
    }

    /// Playlist page header video fallback, read the same
    /// way as the album header (Coda AppleMusicWebCatalog
    /// .swift:87-112), but square first: the detail cover
    /// is a safe-area square and must not be cropped
    /// (Jack 2026-12-25 17:33 HST), so videoArtwork
    /// (motionDetailSquare) wins over tallVideoArtwork
    /// (motionDetailTall), likewise editorialVideo
    /// (Manzana core/api/playlist.py:29-36 shape).
    static func detailVideo(_ html: String, kind: String)
        -> (id: String, title: String, playlist: URL?)? {
        guard let sections = sections(in: html) else { return nil }
        let headerSections = sections.filter {
            ($0["id"] as? String)?.hasPrefix("\(kind)-detail-header") == true
        }
        let candidates = (headerSections.isEmpty ? sections : headerSections)
            .flatMap(items)
        for item in candidates {
            guard let found = descriptor(item), found.kind == kind,
                  let title = item["title"] as? String, !title.isEmpty
            else { continue }
            let editorial = item["editorialVideo"] as? Object
            let playlist = video(item["videoArtwork"], "motionDetailSquare")
                ?? editorialVideo(editorial, "motionDetailSquare")
                ?? video(item["tallVideoArtwork"], "motionDetailTall")
                ?? editorialVideo(editorial, "motionDetailTall")
            return (found.id, title, playlist)
        }
        return nil
    }

    /// Manzana playlist.py:31-35: editorialVideo[key].video
    /// is the HLS master playlist URL directly.
    static func editorialVideo(_ editorial: [String: Any]?, _ key: String) -> URL? {
        guard let address = (editorial?[key] as? Object)?["video"] as? String,
              let url = URL(string: address), url.scheme == "https" else { return nil }
        return url
    }

    private static func video(_ artwork: Any?, _ key: String) -> URL? {
        let crops = (artwork as? Object)?["dictionary"] as? Object
        guard let address = (crops?[key] as? Object)?["video"] as? String,
              let url = URL(string: address), url.scheme == "https" else { return nil }
        return url
    }
}

/// The two HLS playlists behind a motion cover. Each variant is one fragmented
/// MP4 addressed by byte ranges, so the whole file can be saved and played
/// locally: no re-download on every loop, and no seam from segment loading.
enum MotionCoverPlaylist {
    /// Decode sanity only: Apple's highest measured
    /// artist tier is 3840 wide (batchQE data,
    /// Jack 2027-01-02 00:11 HST). Quality is
    /// gated by file size below, not by width or
    /// bandwidth caps -- the old 1100px/5Mbps caps
    /// left the Duo inner display (2097px wide)
    /// with a 1024x576 file stretched over it.
    static let maximumWidth = 3840
    /// Jack 2027-01-02 00:11 HST: raise the
    /// motion cover to a 20MB file. The sharpest
    /// rendition whose actual media file fits
    /// wins (G.E.M. measured: all cuts 29.04s,
    /// 3840 tier 25.5MB over the limit, 2560
    /// tier about 15MB inside it).
    static let maximumFileBytes: Int64 = 20 * 1024 * 1024

    /// SDR renditions sharpest first; the caller
    /// takes the first whose media file fits
    /// maximumFileBytes, so a longer cut falls
    /// down a tier instead of failing outright.
    static func variants(in master: String, at base: URL) -> [URL] {
        struct Variant { let url: URL; let width: Int; let bandwidth: Int; let hevc: Bool }
        let lines = master.split(whereSeparator: \.isNewline).map(String.init)
        let variants = zip(lines, lines.dropFirst()).compactMap { line, address -> Variant? in
            guard line.hasPrefix("#EXT-X-STREAM-INF:"), !address.hasPrefix("#"),
                  attribute("VIDEO-RANGE", in: line) ?? "SDR" == "SDR",
                  let codecs = attribute("CODECS", in: line), codecs.hasPrefix("hvc1") || codecs.hasPrefix("avc1"),
                  let width = attribute("RESOLUTION", in: line)?.split(separator: "x").first.flatMap({ Int($0) }),
                  let bandwidth = (attribute("AVERAGE-BANDWIDTH", in: line) ?? attribute("BANDWIDTH", in: line)).flatMap(Int.init),
                  width <= maximumWidth,
                  let url = URL(string: address, relativeTo: base)?.absoluteURL else { return nil }
            return Variant(url: url, width: width, bandwidth: bandwidth, hevc: codecs.hasPrefix("hvc1"))
        }
        // 1078 and 1080 are the same picture; the bitrate decides between them.
        return variants.sorted { ($0.width / 50, $0.hevc ? 1 : 0, $0.bandwidth) > ($1.width / 50, $1.hevc ? 1 : 0, $1.bandwidth) }.map(\.url)
    }

    /// The single media file behind a rendition and its exact length; nil when
    /// the playlist is cut into several files or leaves part of the file out.
    static func mediaFile(in playlist: String, at base: URL) -> (url: URL, length: Int64)? {
        var name: String?, end: Int64 = 0
        func take(_ range: String) -> Bool {
            let parts = range.split(separator: "@").compactMap { Int64($0) }
            guard let length = parts.first, length > 0, parts.count == 1 || parts[1] == end else { return false }
            end += length
            return true
        }
        var pending: String?
        for line in playlist.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("#EXT-X-MAP:") {
                guard name == nil, let uri = attribute("URI", in: line), let range = attribute("BYTERANGE", in: line),
                      take(range) else { return nil }
                name = uri
            } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                pending = String(line.dropFirst("#EXT-X-BYTERANGE:".count))
            } else if !line.hasPrefix("#"), !line.trimmingCharacters(in: .whitespaces).isEmpty {
                guard line == name, let range = pending, take(range) else { return nil }
                pending = nil
            }
        }
        guard let name, let url = URL(string: name, relativeTo: base)?.absoluteURL else { return nil }
        return (url, end)
    }

    static func attribute(_ name: String, in line: String) -> String? {
        guard let match = line.range(of: "(?<=[:,])\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else { return nil }
        return line[match].dropFirst(name.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
}

/// Matcher (Coda MotionCoverMatcher): album first, then song;
/// release must match and the song must be on it.
enum AlohaMotionCoverMatcher {
    enum Outcome { case video(albumID: String, playlist: URL), noVideo, unmatched }
    /// The shared cross-catalog form (Coda
    /// `RecordingMatcher.normalized`,
    /// RecordingMatcher.swift:79-84, plus variant
    /// characters): this copy only lowercased, so a
    /// Traditional or variant title (一翦梅) never
    /// equalled Apple's 一剪梅 and the dynamic cover
    /// stayed unmatched (Jack 2026-12-31).
    static func normalized(_ s: String) -> String {
        AlohaPluginStreamProvider.normalized(s)
    }
    /// YouTube titles carry presentation suffixes
    /// Apple never has -- "(Official Music Video)",
    /// "[Official Audio]", "(Lyrics)", "【MV】"
    /// (Jack 2026-12-30 02:38 HST: YouTube 插件
    /// 歌手/专辑/歌单页动态封面不显示). Strip a
    /// trailing bracket group naming the
    /// presentation, never the recording itself
    /// (live / remix / acoustic stay: a different
    /// recording must not match the studio album).
    static func cleanedTitle(_ t: String) -> String {
        var out = t.trimmingCharacters(in: .whitespaces)
        let pattern = #"\s*[\(\[【][^\(\)\[\]【】]*(official|lyrics?|audio|video|mv|m/v|hd|4k|visualizer|歌词|官方)[^\(\)\[\]【】]*[\)\]】]\s*$"#
        while let r = out.range(of: pattern,
                                options: [.regularExpression, .caseInsensitive]) {
            out = String(out[..<r.lowerBound])
                .trimmingCharacters(in: .whitespaces)
        }
        return out.isEmpty ? t : out
    }
    /// YouTube auto-generated channels credit
    /// "Artist - Topic"; Apple credits the artist.
    static func cleanedArtist(_ a: String) -> String {
        a.replacingOccurrences(
            of: #"\s+-\s+Topic$"#, with: "",
            options: [.regularExpression, .caseInsensitive])
    }
    /// Name variants for the Apple artist
    /// search (batchPO, Jack 2027-01-01
    /// 19:25 HST: G.E.M.邓紫棋 never matched
    /// Apple's 邓紫棋, so no dynamic cover).
    /// Sources credit mixed Chinese/English
    /// names, English prefixes/suffixes and
    /// Traditional script; Apple credits one
    /// form. Try, in order: the credited name,
    /// its CJK part alone, its Latin part
    /// alone, and Simplified/Traditional
    /// script forms of each (Apple's
    /// Traditional-Simplified transform,
    /// forward and reverse). Exact-name and
    /// song-overlap guards in the caller keep
    /// a variant from pulling a namesake.
    static func artistNameVariants(_ a: String) -> [String] {
        let base = cleanedArtist(a)
            .trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty else { return [] }
        func isCJK(_ c: Character) -> Bool {
            c.unicodeScalars.contains {
                (0x3400...0x9FFF).contains($0.value)
                    || (0x3040...0x30FF).contains($0.value)
                    || (0xAC00...0xD7AF).contains($0.value)
            }
        }
        func runs(cjk: Bool) -> String {
            var out = ""; var inRun = false
            for c in base {
                if isCJK(c) == cjk, c.isLetter || c.isNumber || c == "." {
                    if !inRun, !out.isEmpty { out += " " }
                    out.append(c); inRun = true
                } else { inRun = false }
            }
            return out.trimmingCharacters(
                in: CharacterSet(charactersIn: " ."))
        }
        var seeds = [base]
        let cjk = runs(cjk: true)
        if !cjk.isEmpty { seeds.append(cjk) }
        let latin = runs(cjk: false)
        if !latin.isEmpty { seeds.append(latin) }
        // Bracketed alias dropped: 邓紫棋 (G.E.M.)
        let unbracketed = base.replacingOccurrences(
            of: #"\s*[\(\[【][^\)\]】]*[\)\]】]\s*"#,
            with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if !unbracketed.isEmpty { seeds.append(unbracketed) }
        var out: [String] = []; var seen = Set<String>()
        for seed in seeds {
            let forms = [seed,
                         AlohaPluginStreamProvider.simplified(seed),
                         seed.applyingTransform(
                            StringTransform("Traditional-Simplified"),
                            reverse: true) ?? seed]
            for form in forms {
                // Dedup by exact form, not
                // normalized: Simplified and
                // Traditional forms normalize
                // alike but search differently.
                let key = form.lowercased()
                if !normalized(form).isEmpty,
                   seen.insert(key).inserted {
                    out.append(form)
                }
            }
        }
        // batchPT: 6 truncated the Latin part
        // of some mixed names behind the
        // script forms; 9 keeps every part.
        return Array(out.prefix(9))
    }
    private static func plainAlbum(_ t: String) -> String {
        t.replacingOccurrences(of: #"\s+-\s+(single|ep)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
    static func sameRelease(_ a: String, _ b: String) -> Bool {
        let x = normalized(plainAlbum(a)), y = normalized(plainAlbum(b))
        return !x.isEmpty && x == y
    }
    static func credits(_ artists: [String], _ artist: String) -> Bool {
        let target = normalized(artist)
        return artists.contains { let n = normalized($0); return !n.isEmpty && (n.contains(target) || target.contains(n)) }
    }
    static func accepts(_ album: AppleMusicPage.Album, track: PlaylistTrack) -> Bool {
        // Album unknown (YouTube/我的歌单 tracks carry none):
        // the song search branch already verified title +
        // credits on the hit; here verify credits on the
        // album plus track-in-album + duration below.
        if let name = track.album, !name.isEmpty {
            guard sameRelease(album.title, name) else { return false }
        } else if let artist = track.artist, !credits(album.artists, artist) {
            return false
        }
        return album.tracks.contains { t in
            normalized(cleanedTitle(t.title))
                == normalized(cleanedTitle(track.title))
                && (track.durationSeconds == nil || t.duration == 0
                    || abs(t.duration - (track.durationSeconds ?? 0)) <= 5)
        }
    }
    static func find(_ track: PlaylistTrack,
                     preferTall: Bool = false,
                     searchPage: @Sendable (String) async throws -> String,
                     albumPage: @Sendable (String) async throws -> String) async throws -> Outcome {
        guard let rawArtist = track.artist, !rawArtist.isEmpty else { return .unmatched }
        let artist = cleanedArtist(rawArtist)
        let albumName = track.album ?? ""
        var opened = Set<String>(); var matched = false
        func open(_ ids: [String]) async throws -> Outcome? {
            for id in ids where opened.count < 4 && opened.insert(id).inserted {
                try Task.checkCancellation()
                guard let album = AppleMusicPage.album(try await albumPage(id)),
                      accepts(album, track: track) else { continue }
                matched = true
                // Square first: the detail cover is a
                // safe-area square, never cropped (Jack
                // 2026-12-25 17:33 HST); tall is fallback
                // and is shown whole (aspect-fit).
                // Lock screen reverses it: Apple,
                // "Providing animated artwork for media
                // items" — supply the variant matching
                // the supported key; the tall 3x4 cut
                // is the lock-screen form, square 1x1
                // alone may never engage there.
                let p = preferTall
                    ? (album.tallVideo ?? album.squareVideo)
                    : (album.squareVideo ?? album.tallVideo)
                if let p { return .video(albumID: album.id, playlist: p) }
            }
            return nil
        }
        if !albumName.isEmpty,
           let hits = AppleMusicPage.search(try await searchPage(
               AlohaPluginStreamProvider.simplified("\(albumName) \(artist)"))) {
            let albums = hits.albums.filter { sameRelease($0.title, albumName) && credits($0.artists, artist) }
            if let f = try await open(albums.map(\.id)) { return f }
        }
        if matched { return .noVideo }
        if let hits = AppleMusicPage.search(try await searchPage(
            AlohaPluginStreamProvider.simplified("\(cleanedTitle(track.title)) \(artist)"))) {
            let songs = hits.songs.filter { normalized(cleanedTitle($0.title)) == normalized(cleanedTitle(track.title)) && credits($0.artists, artist) }
            if let f = try await open(songs.map(\.albumID)) { return f }
        }
        return matched ? .noVideo : .unmatched
    }
}

/// Store + fetcher (Coda MotionCoverStore): cache under
/// Documents/MotionCovers, negative results remembered,
/// constrained network (low-data) never downloads.
@MainActor
final class AlohaMotionCoverStore {
    static let shared = AlohaMotionCoverStore()
    private struct Entry: Codable {
        var file: String?; var matched: Bool; var checkedAt: Date
        /// Source playlist URL (batchPJ): Apple
        /// swaps an artist's editorial video with
        /// a new release, so a cached file must
        /// revalidate against the current source
        /// instead of serving forever.
        var source: String? = nil
    }
    private let directory: URL
    private var entries: [String: Entry]
    private var inflight: [String: Task<URL?, Never>] = [:]
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15; c.timeoutIntervalForResource = 120
        c.allowsConstrainedNetworkAccess = false
        // Stall supplement: search/download is
        // background work, never ahead of audio.
        c.networkServiceType = .background
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"]
        return URLSession(configuration: c)
    }()
    private var storefront = "cn"
    init() {
        directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MotionCovers", isDirectory: true)
        entries = (try? JSONDecoder().decode([String: Entry].self,
            from: Data(contentsOf: directory.appendingPathComponent("index.json")))) ?? [:]
    }
    private static func key(_ t: PlaylistTrack) -> String? {
        guard let ar = t.artist, !ar.isEmpty else { return nil }
        // v2: pre-IO negative entries (album-keyed, incl.
        // album=nil dead chain) must not keep blocking.
        // v3 (batchJL): detail pages fired the album
        // query before songs loaded, track title =
        // album title, and the matched-noVideo miss
        // negative-cached for 7 days under this key.
        // v4 (batchQE, Jack 2027-01-02 00:11 HST):
        // renditions now go up to a 20MB file, so
        // the low-res files cached under v3 (the
        // old 1100px/5Mbps caps) must refetch.
        let tail = (t.album?.isEmpty == false) ? t.album! : t.title
        let k = "v4|\(AlohaMotionCoverMatcher.normalized(ar))|\(AlohaMotionCoverMatcher.normalized(tail))"
        return k.count > 4 ? k : nil
    }
    func cached(for t: PlaylistTrack) -> URL? {
        guard let k = Self.key(t), let f = entries[k]?.file else { return nil }
        let u = directory.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    func video(for t: PlaylistTrack) async -> URL? {
        if let u = cached(for: t) { return u }
        guard let k = Self.key(t) else { return nil }
        if let e = entries[k], e.file == nil,
           Date().timeIntervalSince(e.checkedAt) < (e.matched ? 7 * 86_400 : 86_400) { return nil }
        if let task = inflight[k] { return await task.value }
        let task = Task<URL?, Never> { [weak self] in await self?.load(t, key: k) }
        inflight[k] = task
        defer { inflight[k] = nil }
        return await task.value
    }
    /// Lock-screen cut: tall 3x4 first (Apple animated
    /// artwork keys), cached separately from the square
    /// detail cut so neither overwrites the other.
    private static func lockKey(_ t: PlaylistTrack) -> String? {
        key(t).map { "lock|" + $0 }
    }
    func cachedLock(for t: PlaylistTrack) -> URL? {
        guard let k = Self.lockKey(t), let f = entries[k]?.file else { return nil }
        let u = directory.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    func lockVideo(for t: PlaylistTrack) async -> URL? {
        if let u = cachedLock(for: t) { return u }
        guard let k = Self.lockKey(t) else { return nil }
        if let e = entries[k], e.file == nil,
           Date().timeIntervalSince(e.checkedAt) < (e.matched ? 7 * 86_400 : 86_400) { return nil }
        if let task = inflight[k] { return await task.value }
        let task = Task<URL?, Never> { [weak self] in
            await self?.load(t, key: k, preferTall: true)
        }
        inflight[k] = task
        defer { inflight[k] = nil }
        return await task.value
    }
    /// Detail-page motion artwork (Jack 2026-12-25):
    /// extracted from Apple Music exactly as Coda does
    /// for the player — search page serialized-server-data,
    /// descriptor kind/id, detail header tallVideoArtwork /
    /// videoArtwork, HLS variant + byte-range media file
    /// downloaded to the same cache. Albums go through
    /// the Coda matcher on a representative track;
    /// playlists and artists match their own Apple page
    /// by exact title.
    /// Playlist queries carrying a first song key
    /// apart (batchJL): title-only queries fired
    /// before the detail load negative-cached their
    /// miss under the plain collection key, and
    /// that poisoned entry must not serve the
    /// first-song query for a day.
    private static func collectionKey(
        _ query: AlohaDetailMotionQuery,
        wide: Bool = false) -> String {
        // collection3 (batchMY, Jack 2026-12-30
        // 02:38 HST): the matcher now cleans
        // YouTube presentation suffixes / Topic
        // credits and every kind carries fallback
        // songs, so misses negative-cached under
        // the old keys (a day, or seven when a
        // namesake matched without video) must
        // not keep blocking the fixed match.
        // Track-carrying queries key apart from
        // title-only ones for every kind, not
        // just playlists: an artist page fires
        // title-only before its songs load, and
        // that miss must not poison the
        // song-carrying query arriving after.
        // collection4 (batchNU): artist pages no
        // longer fall back to a song's album
        // motion cover, so album videos cached
        // under artist keys must not serve again.
        // collection6 (batchPO, Jack 2027-01-01
        // 19:25 HST: G.E.M.邓紫棋): artist name
        // variants now adapt to Apple's form,
        // so misses negative-cached under the
        // exact-name key must not keep blocking
        // the variant match. Artist keys bump
        // once, positives refetch.
        // collection5 (batchPJ, Jack 2027-01-01
        // 18:33 HST: 周杰伦动态封面不对): artist
        // positives cached forever served the
        // previous release's editorial video
        // after Apple swapped it. Artist keys
        // bump once to refetch, then revalidate
        // daily (below).
        // collection7 (batchPT, Jack 2027-01-01
        // 20:24 HST: 邓紫棋 still no dynamic):
        // cross-form matching below fixes the
        // US-storefront G.E.M. miss, and the
        // miss negative-cached under
        // collection6 on #769 must not block it.
        // collection8/collection5 (batchQE, Jack
        // 2027-01-02 00:11 HST): renditions now
        // go up to a 20MB file, so low-res files
        // cached under the old 1100px/5Mbps caps
        // must refetch once at the sharp tier.
        let base = query.kind == .artist
            ? (query.track != nil ? "collection8t|" : "collection8|")
            : (query.track != nil ? "collection5t|" : "collection5|")
        // batchOB (restoring batchNY): the artist
        // wide cut caches apart from the square
        // cut, so a square file cached on the
        // outer screen never serves the wide
        // inner form (and the reverse).
        let variant = wide && query.kind == .artist
            ? "wide|" : ""
        return base + variant + "\(query.kind.rawValue)|"
            + AlohaMotionCoverMatcher.normalized(query.title)
    }
    func cachedCollection(_ query: AlohaDetailMotionQuery,
                          wide: Bool = false) -> URL? {
        if query.kind == .album, let track = query.track {
            if let hit = cached(for: track) { return hit }
            for fallback in query.fallbackTracks {
                if let hit = cached(for: fallback) { return hit }
            }
            return nil
        }
        let key = Self.collectionKey(query, wide: wide)
        guard let f = entries[key]?.file else { return nil }
        let u = directory.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    func video(forCollection query: AlohaDetailMotionQuery,
               wide: Bool = false) async -> URL? {
        if query.kind == .album, let track = query.track {
            // First song first, then the page's
            // next songs (batchMY): one unmatched
            // YouTube title must not leave the
            // whole album page still when another
            // track on it matches Apple.
            if let hit = await video(for: track) { return hit }
            for fallback in query.fallbackTracks {
                if let hit = await video(for: fallback) { return hit }
            }
            return nil
        }
        let key = Self.collectionKey(query, wide: wide)
        if let e = entries[key], let f = e.file {
            let u = directory.appendingPathComponent(f)
            if FileManager.default.fileExists(atPath: u.path) {
                // Artist editorial video changes
                // with releases (batchPJ): serve
                // the cached file now, revalidate
                // in the background past a day so
                // the next visit shows Apple's
                // current cut, never last
                // release's forever.
                if query.kind == .artist,
                   Date().timeIntervalSince(e.checkedAt) > 86_400,
                   inflight[key] == nil {
                    let task = Task<URL?, Never> { [weak self] in
                        await self?.loadCollection(query, key: key,
                                                   wide: wide)
                    }
                    inflight[key] = task
                    Task { [weak self] in
                        _ = await task.value
                        self?.inflight[key] = nil
                    }
                }
                return u
            }
        }
        if let e = entries[key], e.file == nil,
           Date().timeIntervalSince(e.checkedAt) < (e.matched ? 7 * 86_400 : 86_400) { return nil }
        if let task = inflight[key] { return await task.value }
        let task = Task<URL?, Never> { [weak self] in
            await self?.loadCollection(query, key: key,
                                       wide: wide)
        }
        inflight[key] = task
        defer { inflight[key] = nil }
        return await task.value
    }

    /// Song-carrying fallback shared by artist
    /// and playlist pages (batchMY, Jack
    /// 2026-12-30 02:38 HST: 动态封面统一 --
    /// the settings switch promises album /
    /// artist / playlist pages all show it):
    /// a YouTube artist channel name or
    /// playlist title rarely equals an Apple
    /// namesake exactly (a Chinese name on a
    /// US storefront, a channel title), so
    /// when the page's own Apple page has no
    /// motion artwork, match the page's songs
    /// through the same Coda matcher albums
    /// use, first song first, and show that
    /// album's motion cover -- the unified
    /// framework, never a still forever.
    /// Returns the downloaded file, and
    /// whether any song matched an Apple
    /// album without video (negative-cache
    /// length only).
    private func songFallbackVideo(
        _ tracks: [PlaylistTrack]) async -> (file: URL?, matched: Bool) {
        var matched = false
        var seen = Set<String>()
        for track in tracks {
            guard let artist = track.artist, !artist.isEmpty,
                  seen.insert(AlohaMotionCoverMatcher.normalized(track.title)
                      + "|" + AlohaMotionCoverMatcher.normalized(artist)).inserted
            else { continue }
            let outcome = try? await AlohaMotionCoverMatcher.find(
                track,
                searchPage: { [weak self] term in
                    try await self?.page("search", query: [
                        URLQueryItem(name: "term", value: term)]) ?? "" },
                albumPage: { [weak self] id in
                    try await self?.page("album/\(id)") ?? "" })
            switch outcome ?? .unmatched {
            case .video(let albumID, let playlist):
                let name = "\(albumID)-q20.mp4"
                let dest = directory.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: dest.path) {
                    do { try await download(playlist, to: dest) }
                    catch { continue }
                }
                return (dest, true)
            case .noVideo:
                matched = true
            default:
                continue
            }
        }
        return (nil, matched)
    }

    private func loadCollection(_ query: AlohaDetailMotionQuery,
                                key: String,
                                wide: Bool = false) async -> URL? {
        do {
            let kind = query.kind.rawValue
            if query.kind == .artist {
                // 91vrvd/Coda MotionCoverMatcher.findArtist:
                // searchArtists, exact name first, open <=2,
                // squareVideo ?? wideVideo.
                // Name variants (batchPO): try the
                // credited name, then its CJK /
                // Latin part and script forms --
                // G.E.M.邓紫棋 adapts to Apple's
                // 邓紫棋. Exact name per variant
                // plus the song-overlap guard
                // below keep namesakes out; no
                // variant matches, still cover.
                let variants = AlohaMotionCoverMatcher
                    .artistNameVariants(query.title)
                let knownSongs = ([query.track].compactMap { $0 }
                    + query.fallbackTracks).map {
                    AlohaMotionCoverMatcher.normalized(
                        AlohaMotionCoverMatcher.cleanedTitle($0.title))
                }.filter { !$0.isEmpty }
                // Cross-form matching (batchPT,
                // Jack 2027-01-01 20:24 HST:
                // 邓紫棋 still no dynamic on
                // #769). The storefront follows
                // the listener: in the US Apple
                // credits her "G.E.M.", so
                // searching 邓紫棋 returns a hit
                // named G.E.M. -- batchPO only
                // accepted a hit equal to the
                // term just searched, so that
                // hit was rejected; the Latin
                // variant was then skipped on
                // song-less host pages, and on
                // plugin pages the song guard
                // compared Chinese titles
                // against Apple's English ones
                // (光年之外 vs Light Years
                // Away) and rejected her too.
                // Now a hit matching ANY credited
                // form is a candidate, and
                // Apple mapping one credited
                // form to another (search
                // 邓紫棋, hit G.E.M.) is itself
                // the identity evidence. A
                // Latin-only self-match
                // (search G.E.M., hit G.E.M.,
                // nothing else) stays weak:
                // it still needs a song overlap.
                let variantNames = Set(variants.map {
                    AlohaMotionCoverMatcher.normalized($0)
                })
                var candidateOrder: [String] = []
                var candidateTerms: [String: Set<String>] = [:]
                for term in variants {
                    guard let hits = AppleMusicPage.searchArtists(
                        try await page("search", query: [URLQueryItem(name: "term", value: term)]))
                    else { continue }
                    for hit in hits where variantNames.contains(
                        AlohaMotionCoverMatcher.normalized(hit.name)) {
                        if candidateTerms[hit.id] == nil {
                            candidateOrder.append(hit.id)
                        }
                        candidateTerms[hit.id, default: []].insert(
                            AlohaMotionCoverMatcher.normalized(term))
                    }
                }
                var matched = false; var opened = 0
                for id in candidateOrder where opened < 4 {
                    opened += 1
                    guard let artist = AppleMusicPage.artist(try await page("artist/\(id)")),
                          variantNames.contains(
                            AlohaMotionCoverMatcher.normalized(artist.name))
                    else { continue }
                    let header = AlohaMotionCoverMatcher
                        .normalized(artist.name)
                    let terms = candidateTerms[id] ?? []
                    let mappedAcrossForms = terms.contains {
                        $0 != header
                    }
                    let headerLatinOnly = !artist.name
                        .unicodeScalars.contains {
                            (0x3400...0x9FFF).contains($0.value)
                                || (0x3040...0x30FF).contains($0.value)
                                || (0xAC00...0xD7AF).contains($0.value)
                        }
                    var overlap = false
                    var songCheckPossible = false
                    if !knownSongs.isEmpty, !artist.songTitles.isEmpty {
                        songCheckPossible = true
                        let listed = Set(artist.songTitles.map {
                            AlohaMotionCoverMatcher.normalized(
                                AlohaMotionCoverMatcher.cleanedTitle($0))
                        })
                        overlap = knownSongs.contains(
                            where: listed.contains)
                    }
                    // Namesake guard (batchPJ),
                    // cross-form form: accept on
                    // a song overlap, on Apple
                    // mapping one credited form
                    // to another, or on an exact
                    // non-Latin header when no
                    // song check can run. A
                    // Latin-only self-match with
                    // no overlap stays rejected.
                    guard overlap || mappedAcrossForms
                        || (!songCheckPossible && !headerLatinOnly)
                    else { continue }
                    matched = true
                    // batchOB (restoring batchNY):
                    // wide forms take Apple's wide
                    // 16:9 cut first -- the square
                    // cut already crops the scene
                    // left/right at the source.
                    // Compact/sidebar keep square.
                    guard let playlist = wide
                        ? (artist.wideVideo ?? artist.squareVideo)
                        : (artist.squareVideo ?? artist.wideVideo)
                    else { continue }
                    let name = wide
                        ? "artist-\(artist.id)-wide-q20.mp4"
                        : "artist-\(artist.id)-q20.mp4"
                    let dest = directory.appendingPathComponent(name)
                    // Re-download when Apple's
                    // source changed (batchPJ),
                    // not only when the file is
                    // missing: the old file at
                    // this name is last release's
                    // cut.
                    if entries[key]?.source != playlist.absoluteString
                        || !FileManager.default.fileExists(atPath: dest.path) {
                        try await download(playlist, to: dest)
                    }
                    entries[key] = Entry(file: name, matched: true,
                                         checkedAt: Date(),
                                         source: playlist.absoluteString)
                    save()
                    return dest
                }
                // No exact Apple artist motion
                // artwork: stay on the artist's
                // own still cover. The batchMY
                // song fallback showed a song's
                // album image/video on the artist
                // page (Jack 2026-12-31 04:29
                // HST: some artists pull album
                // image and motion) -- an artist
                // page only ever shows the
                // artist's own artwork. Playlist
                // pages keep the song fallback.
                entries[key] = Entry(file: nil,
                                     matched: matched,
                                     checkedAt: Date()); save()
                return nil
            }
            guard let hits = AppleMusicPage.search(
                try await page("search", query: [
                    URLQueryItem(name: "term", value: query.title)]))
            else { return nil }
            let wanted = AlohaMotionCoverMatcher.normalized(query.title)
            let ids = (query.kind == .playlist ? hits.playlists : hits.artists)
                .filter { AlohaMotionCoverMatcher.normalized($0.title) == wanted }
                .map(\.id)
            var matched = false
            for id in ids.prefix(4) {
                // Manzana core/api/aplm.py:249-258 +
                // playlist.py:29-36: catalog playlists/{id}
                // with extend=editorialVideo, then
                // attributes.editorialVideo.motionDetailSquare
                // / motionDetailTall .video (square first:
                // safe-area square cover, never cropped).
                // The public page header (detailVideo) is
                // the fallback when the API route fails.
                var video: URL?
                var detailID = id
                if let api = await playlistEditorialVideo(id: id, title: query.title) {
                    matched = matched || api.matched
                    video = api.video
                }
                if video == nil,
                   let detail = AppleMusicPage.detailVideo(
                       try await page("\(kind)/\(id)"), kind: kind),
                   AlohaMotionCoverMatcher.normalized(detail.title) == wanted {
                    matched = true
                    video = detail.playlist
                    detailID = detail.id
                }
                guard let playlist = video else { continue }
                let name = "\(kind)-\(detailID)-q20.mp4"
                let dest = directory.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: dest.path) {
                    try await download(playlist, to: dest)
                }
                entries[key] = Entry(file: name, matched: true, checkedAt: Date())
                save()
                return dest
            }
            // No exact Apple namesake (batchJL, Jack
            // 2026-12-27: 推荐歌单没用动态封面风格):
            // a plugin playlist title rarely exists
            // on Apple Music, so fall back to the
            // first song's album motion cover through
            // the same Coda matcher albums use --
            // the detail page gets the dynamic cover
            // style instead of a still forever.
            if query.kind == .playlist, query.track != nil {
                let fallback = await songFallbackVideo(
                    [query.track].compactMap { $0 } + query.fallbackTracks)
                if let file = fallback.file {
                    entries[key] = Entry(file: file.lastPathComponent,
                                         matched: true, checkedAt: Date())
                    save()
                    return file
                }
                if fallback.matched { matched = true }
            }
            entries[key] = Entry(file: nil, matched: matched, checkedAt: Date())
            save()
            return nil
        } catch { return nil }
    }

    /// Manzana core/api/aplm.py __get_api (playlist):
    /// GET amp-api.music.apple.com/v1/catalog/{storefront}/
    /// playlists/{id}?extend=editorialVideo with the web
    /// access token; attributes.name must match exactly,
    /// editorialVideo square first, tall second (the
    /// detail cover is a safe-area square, never
    /// cropped; playlist.py:29-36 shape). Nil = route
    /// failed, caller falls back to the public page header.
    private func playlistEditorialVideo(id: String, title: String)
        async -> (matched: Bool, video: URL?)? {
        for attempt in 0..<2 {
            guard let token = await appleWebToken(forceRefresh: attempt > 0)
            else { return nil }
            var addr = URLComponents(string:
                "https://amp-api.music.apple.com/v1/catalog/\(storefront)/playlists/\(id)")!
            addr.queryItems = [URLQueryItem(name: "extend", value: "editorialVideo")]
            var request = URLRequest(url: addr.url!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
            request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
            guard let (data, response) = try? await Self.session.data(for: request),
                  let http = response as? HTTPURLResponse else { return nil }
            if http.statusCode == 401 || http.statusCode == 403 {
                if attempt == 0 { continue }
                return nil
            }
            guard http.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (root["data"] as? [[String: Any]])?.first,
                  let attributes = first["attributes"] as? [String: Any],
                  let name = attributes["name"] as? String else { return nil }
            guard AlohaMotionCoverMatcher.normalized(name)
                    == AlohaMotionCoverMatcher.normalized(title)
            else { return (false, nil) }
            let editorial = attributes["editorialVideo"] as? [String: Any]
            let video = AppleMusicPage.editorialVideo(editorial, "motionDetailSquare")
                ?? AppleMusicPage.editorialVideo(editorial, "motionDetailTall")
            return (true, video)
        }
        return nil
    }

    /// Manzana core/api/aplm.py __check_access_token: the
    /// web access token sits in the browse page's module
    /// script (first eyJh... JWT string). Cached in
    /// UserDefaults; refreshed on a 401/403 above.
    private func appleWebToken(forceRefresh: Bool) async -> String? {
        let defaults = UserDefaults.standard
        if !forceRefresh, let cached = defaults.string(forKey: "aloha.appleWebToken"),
           !cached.isEmpty { return cached }
        guard let html = try? await page("browse") else { return nil }
        let patterns = [
            #"<script[^>]*type="module"[^>]*src="([^"]+\.js[^"]*)""#,
            #"<script[^>]*src="([^"]+\.js[^"]*)"[^>]*type="module""#,
        ]
        var script: String?
        for pattern in patterns {
            if let match = html.range(of: pattern, options: .regularExpression) {
                let tag = String(html[match])
                if let src = tag.range(of: #"src="[^"]+""#, options: .regularExpression) {
                    script = String(tag[src].dropFirst(5).dropLast())
                    break
                }
            }
        }
        guard let script,
              let scriptURL = URL(string: script, relativeTo:
                    URL(string: "https://music.apple.com"))?.absoluteURL,
              let (data, response) = try? await Self.session.data(from: scriptURL),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let js = String(decoding: data, as: UTF8.self)
        guard let regex = try? NSRegularExpression(pattern: #"eyJh[^"]+"#)
        else { return nil }
        let range = NSRange(js.startIndex..., in: js)
        var token: String?
        for match in regex.matches(in: js, range: range) {
            guard let found = Range(match.range, in: js) else { continue }
            let candidate = String(js[found])
            if candidate.count > 100,
               candidate.filter({ $0 == "." }).count == 2 {
                token = candidate; break
            }
        }
        guard let token else { return nil }
        defaults.set(token, forKey: "aloha.appleWebToken")
        return token
    }

    private func load(_ t: PlaylistTrack, key: String,
                      preferTall: Bool = false) async -> URL? {
        do {
            let outcome = try await AlohaMotionCoverMatcher.find(t,
                preferTall: preferTall,
                searchPage: { [weak self] term in try await self?.page("search", query: [URLQueryItem(name: "term", value: term)]) ?? "" },
                albumPage: { [weak self] id in try await self?.page("album/\(id)") ?? "" })
            switch outcome {
            case .video(let albumID, let playlist):
                let name = preferTall ? "\(albumID)-tall-q20.mp4" : "\(albumID)-q20.mp4"
                let dest = directory.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: dest.path) {
                    try await download(playlist, to: dest)
                }
                entries[key] = Entry(file: name, matched: true, checkedAt: Date()); save()
                return dest
            case .noVideo:
                entries[key] = Entry(file: nil, matched: true, checkedAt: Date()); save(); return nil
            case .unmatched:
                // Coda MotionCoverStore:51-53,111: unmatched
                // is per-song, never poisons the album; do
                // not persist it (retry next session).
                return nil
            }
        } catch { return nil }
    }
    private func save() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: directory.appendingPathComponent("index.json"), options: .atomic)
    }
    private func page(_ path: String, query: [URLQueryItem] = []) async throws -> String {
        for _ in 0..<2 {
            var addr = URLComponents(string: "https://music.apple.com/\(storefront)/\(path)")!
            if !query.isEmpty { addr.queryItems = query }
            let (data, response) = try await Self.session.data(from: addr.url!)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 404 { return "" }
            guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            if let landed = http.url?.pathComponents.dropFirst().first, landed.count == 2,
               landed.allSatisfy({ $0.isASCII && $0.isLowercase }), landed != storefront {
                storefront = landed; continue
            }
            return String(decoding: data, as: UTF8.self)
        }
        throw URLError(.badServerResponse)
    }
    private func download(_ master: URL, to dest: URL) async throws {
        func text(_ u: URL) async throws -> String {
            let (d, r) = try await Self.session.data(from: u)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return String(decoding: d, as: UTF8.self)
        }
        var media: (url: URL, length: Int64)?
        for variant in MotionCoverPlaylist.variants(
            in: try await text(master), at: master) {
            guard let playlist = try? await text(variant),
                  let file = MotionCoverPlaylist.mediaFile(
                    in: playlist, at: variant),
                  file.length <= MotionCoverPlaylist.maximumFileBytes
            else { continue }
            media = file
            break
        }
        guard let media else { throw URLError(.cannotParseResponse) }
        let (file, response) = try await Self.session.download(from: media.url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: file, to: dest)
    }
}

/// What a detail page asks Apple Music for: its own
/// album (through a representative track, Coda matcher),
/// playlist or artist page.
struct AlohaDetailMotionQuery: Equatable {
    enum Kind: String { case album, playlist, artist }
    let kind: Kind
    let title: String
    var track: PlaylistTrack? = nil
    /// The page's next songs, tried in order
    /// when the first does not match Apple
    /// (batchMY): one unmatched YouTube
    /// title must not leave the page still.
    var fallbackTracks: [PlaylistTrack] = []
    var identity: String {
        "\(kind.rawValue)|\(title)|\(track?.title ?? "")|\(track?.artist ?? "")"
    }
}

/// Detail hero cover (Jack 2026-12-25 17:33 HST,
/// superseding the window-wide/full-bleed forms):
/// the sharp cover AND the dynamic (motion) cover
/// sit inside the safe area on every detail kind
/// (album / playlist / artist), as one whole square
/// that is never cropped — no bottom fade mask, no
/// hero height shorter than the square, video shown
/// whole (aspect-fit, square variant preferred at
/// extraction). Sliding/pulling never enlarges or
/// shrinks it: there is no pull scale at all, the
/// cover only rides the scroll. Mirroring the
/// cover to the iOS native navigation bar is the
/// system background extension, NOT a hand-drawn
/// blurred copy behind the square: Apple, Preparing
/// your app for iPhone Duo, "Optimize bars for
/// vertical presentation" — navigation/tool/tab
/// bars present together vertically on the side,
/// and a hero/background image extends under a
/// vertical bar with backgroundExtensionEffect()
/// (SwiftUI) / UIBackgroundExtensionView (UIKit);
/// Apple, backgroundExtensionEffect() — the view
/// is duplicated into mirrored copies placed
/// around it on any edge with available safe
/// area, with blur over the copies, applied with
/// discretion to a single background instance,
/// titles/buttons kept out of the extended view.
/// So the sharp square stays in the safe area and
/// only the system's mirrored, blurred copies
/// reach under the vertical native bar (the Duo
/// rail), where the bar's own glass reads frosted
/// over them (Jack 2026-12-25 15:43 HST: 封面
/// 都是在安全区，镜像封面到导航栏，导航栏有
/// 毛玻璃效果). The hand-drawn window-wide wash
/// was the visible second cover layer with a
/// rectangle edge (Jack 2026-12-25 17:52 HST:
/// 后面为什么还有一个封面底) and stays deleted;
/// deleting the mirror altogether (batchGG) was
/// also wrong — Jack 17:53 HST sent us to the Duo
/// documentation. iOS 26+ API; below that the
/// square simply ends at the safe area, no manual
/// wash substitute. Portrait square side is the
/// safe-area layout width, capped at 54% of window
/// height on wide/short forms and centred in the
/// safe area then; landscape (compact height) keeps
/// a band, min(layoutWidth*0.42, 300), square side
/// = band height, centred in the safe area.
/// Title/subtitle/metadata/actions overlay the
/// bottom (content). Playlist motion comes from
/// Apple editorialVideo (Manzana playlist.py, Jack
/// 2026-12-25); album/artist/playlist fetch gated
/// motion+detail toggles, low power, reduce motion
/// (Album/ArtistDetailView:38-42), cached first
/// then 600ms delay; video fades 0.35 when ready.
struct AlohaDetailMotionArtwork<Content: View>: View {
    let query: AlohaDetailMotionQuery
    let coverURL: URL?
    let pageWidth: CGFloat
    /// Yingxia background layer (Jack 2026-12-26,
    /// batchIB safe-area form): the dynamic cover sits
    /// whole (aspect-fit, top pinned) inside the
    /// safe-area cover box (pageWidth x this height)
    /// over the painted still; the caller mirrors the
    /// one container (still + dynamic) under the
    /// navigation bar, so this view carries no
    /// extension of its own and no grey placeholder
    /// over the still. Its foot fades over its last
    /// 28% into the painted foot. Nil keeps the
    /// detail hero form.
    var yingxiaBackgroundHeight: CGFloat? = nil
    /// batchNT (Jack 2026-12-31 04:20 HST):
    /// wide hero box (inner portrait/landscape)
    /// fills left-to-right like the still --
    /// aspect-fill crop top/bottom, never
    /// aspect-fit letterbox bands at the sides.
    var fillBox = false
    /// batchOB: wide form (Duo inner) -- artist
    /// motion cover takes Apple's wide 16:9
    /// cut, not the square cut cropped at the
    /// source. Sidebar slot passes false.
    var wideVariant = false
    /// Fired once the dynamic cover's first frame
    /// is ready (batchIY, Jack 2026-12-26 #636:
    /// 上滑时有个重叠的封面). Yingxia hides its
    /// still once the video is ready
    /// (DiscoverArtwork.swift:322); the Yingxia
    /// form here passes coverURL nil and the
    /// caller paints the still itself, so the
    /// caller needs this signal to hide its
    /// still the same way -- otherwise the
    /// dynamic layer's scroll fade (gone by
    /// 0.35 hero heights) turns translucent over
    /// the still, which stays opaque past 0.45,
    /// and the complete square still shows
    /// through the aspect-fill video as a second
    /// overlapping cover.
    var onReady: (() -> Void)? = nil
    /// batchLA (Jack 2026-12-27 21:37 HST: 要显示全):
    /// report the video's own aspect so the caller's
    /// hero box takes the source ratio (square box,
    /// tall 3:4, original ratio) and nothing crops.
    var onAspect: ((CGFloat) -> Void)? = nil
    /// Caller scroll gate (batchMP, Jack 2026-12-29
    /// 14:51 HST: 下滑再滑回顶部动态封面会消失): the
    /// Yingxia backdrop keeps this layer mounted for
    /// the page's whole life and pauses it past the
    /// cover instead of unmounting it -- dismantling
    /// stopped the player and remounting reset ready
    /// to opacity 0 while the caller's still stayed
    /// hidden, so the cover never came back. Pausing
    /// keeps the frame and ready state; returning to
    /// the top resumes playback. Default true keeps
    /// the hero-form caller unchanged.
    var playbackEnabled = true
    /// batchNZ (Jack 2026-12-31 15:31 HST: iPad
    /// 按 Coda): the dynamic cover inside Coda's
    /// iPad split sidebar cover slot
    /// (SplitDetailSidebarHeader,
    /// PlaylistDetailHero.swift:82-215) -- one
    /// square slot, no hero pull-up, no system
    /// extension mirror, no foot fade/gradient:
    /// Coda's sidebar cover is a plain rounded
    /// square (r16, shadow black 0.16/r18/y10)
    /// and Coda has no detail dynamic cover, so
    /// Aloha's dynamic cover plays inside that
    /// same slot over the still instead of as a
    /// page backdrop. Square variant (wide:
    /// false at the call site), aspect-fit whole.
    var sidebarSlot = false
    /// batchOH (Jack 2026-12-31 20:13 HST
    /// 蒙板没做对位置): the caller lifts
    /// the video content inside its hero
    /// frame on wide artist pages; the
    /// internal 0.86 foot fade shifts
    /// down by this fraction of the hero
    /// height so the dissolve stays
    /// registered to the plate/title,
    /// not lifted onto the face.
    var footFadeShift: CGFloat = 0
    @ViewBuilder var content: () -> Content
    @State private var videoURL: URL?
    /// The dynamic cover's own aspect (width/height),
    /// probed from the file before it is shown. The
    /// hero box takes this aspect at the safe-area
    /// width, so the whole video fills the box edge
    /// to edge with nothing cropped and no letterbox
    /// band (Jack 2026-12-25 17:43 HST: 动态封面全被
    /// 裁剪 — aspect-fill into the square box cut a
    /// tall video's top and bottom off).
    @State private var videoAspect: CGFloat = 1
    /// Hero aspect frozen before the first frame
    /// (Jack 2026-12-25 19:07 HST video: 进去的
    /// 时候动态封面滑一下). The aspect used to
    /// arrive asynchronously after entry — task
    /// reset to square, probe returned tall, and
    /// the hero animated square -> tall, sliding
    /// the cover and everything under it down.
    /// Now a cached cover's aspect is read
    /// synchronously from its file in init and
    /// the hero height is final on frame one; an
    /// uncached cover keeps the square hero for
    /// that entry (video aspect-fits whole inside
    /// it) and takes its own aspect from the next
    /// entry, when it is cached. Hero height
    /// never changes while the page is open.
    @State private var heroAspect: CGFloat = 1
    @State private var ready = false
    @State private var onScreen = true
    /// Hero metrics frozen at first layout (reset on
    /// size-class change only): pageWidth / window
    /// insets re-read during a pull, swipe-back or
    /// pull-exit transition can transiently differ,
    /// and feeding them straight into the square
    /// side rescaled the dynamic cover mid-slide
    /// (Jack 2026-12-25 17:39 HST video). Sliding
    /// must never change the cover's size.
    @State private var stableLayoutWidth: CGFloat = 0
    @State private var stableArtworkSide: CGFloat = 0
    /// Resting distance from the hero top to the
    /// window top, frozen at first layout: the
    /// scroll view starts the hero below the safe
    /// area / bar, and the sharp square anchored
    /// at the hero top left that whole strip above
    /// it as wash-only empty area (Jack
    /// 2026-12-25 17:40 HST: 顶部还空了一区域).
    /// The hero is pulled up by exactly this
    /// amount (negative top padding below), so
    /// the whole square's top sits at the window
    /// top, uncropped, still inside the safe
    /// area horizontally; the list below rides
    /// up with it, so no gap opens under the
    /// hero either. Frozen like the metrics
    /// above: scrolling must never re-measure it.
    @State private var stableTopInset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    /// Playback foreground gate: application
    /// state, not scenePhase (see
    /// AlohaForegroundState -- scenePhase never
    /// reads active inside the Gnoix host, so
    /// the plugin's dynamic cover never moved).
    @ObservedObject private var foreground =
        AlohaForegroundState.shared
    @ObservedObject private var thermal =
        AlohaThermalState.shared
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("aloha.motionCoverEnabled") private var motionEnabled = true

    init(query: AlohaDetailMotionQuery, coverURL: URL?,
         pageWidth: CGFloat,
         yingxiaBackgroundHeight: CGFloat? = nil,
         fillBox: Bool = false,
         wideVariant: Bool = false,
         onReady: (() -> Void)? = nil,
         onAspect: ((CGFloat) -> Void)? = nil,
         playbackEnabled: Bool = true,
         sidebarSlot: Bool = false,
         footFadeShift: CGFloat = 0,
         @ViewBuilder content: @escaping () -> Content) {
        self.query = query
        self.coverURL = coverURL
        self.pageWidth = pageWidth
        self.yingxiaBackgroundHeight = yingxiaBackgroundHeight
        self.fillBox = fillBox
        self.wideVariant = wideVariant
        self.onReady = onReady
        self.onAspect = onAspect
        self.playbackEnabled = playbackEnabled
        self.sidebarSlot = sidebarSlot
        self.footFadeShift = footFadeShift
        self.content = content
        // Seed a cached dynamic cover before the
        // first frame, aspect included, so entry
        // layout is already final (19:07 HST
        // video). Gates mirror fetchEnabled with
        // the synchronous readings available here;
        // the task below re-checks with the live
        // environment values.
        let enabled = AlohaMotionCoverSwitch.isEnabled
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && ProcessInfo.processInfo.thermalState == .nominal
            && !UIAccessibility.isReduceMotionEnabled
        if enabled,
           let cached = AlohaMotionCoverStore.shared
               .cachedCollection(query, wide: wideVariant) {
            _videoURL = State(initialValue: cached)
            let aspect = Self.syncAspect(cached) ?? 1
            _videoAspect = State(initialValue: aspect)
            _heroAspect = State(initialValue: aspect)
        }
    }

    private var fetchEnabled: Bool {
        motionEnabled && thermal.motionFetchAllowed && !reduceMotion
    }

    var body: some View {
        // Layout width is the page viewport the caller
        // measured, never this view's own size: the cover
        // bleeds past it to the window edges, and when the
        // bleed width was a ZStack child it sized the hero,
        // the geometry probe then read that wider size back
        // as the layout width, and each pass grew the cover
        // (and the whole page column under it) again —
        // KPOPWRLD hero near full screen, song rows stretched
        // past both edges (Jack 2026-12-25). The artwork is
        // sized from the layout width only and the mirrored
        // extension under the bar is a rendering effect
        // that cannot size the layout, so neither the
        // square nor its copies inflate the hero/column.
        // Never wider than the window: a stale or
        // transient pageWidth (home-screen snapshot
        // layout, rail safe area momentarily gone)
        // must not size the hero past the screen, or
        // the column under it overflows both edges
        // and the song rows sit off the left edge
        // (Jack 2026-12-25, second return worse).
        // Any window in any scene, not keyWindow.
        // Depend on the scene phase so a foreground
        // return re-renders (and re-clamps below) even
        // when nothing else changed: the onChange at
        // the end of this body reads scenePhase (a
        // bare `_ = scenePhase` statement is not valid
        // in a ViewBuilder body — Build #595 red).
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let active = scenes.filter { $0.activationState == .foregroundActive }
        let windows = (active.isEmpty ? scenes : active).flatMap { $0.windows }
        let window = windows.max { $0.bounds.width < $1.bounds.width }
        let windowHeight = window?.bounds.height ?? pageWidth
        // Clamp to the SAFE width, not just the window:
        // a stale pageWidth from the home-screen
        // snapshot (rail insets momentarily zero) laid
        // the hero out a rail too wide on return, the
        // square artwork scaled to the column and only
        // its top wash showed (Jack 2026-12-25:
        // 退桌面再进封面没了只剩底色).
        // batchIB: the Yingxia box is the safe-area
        // container too -- never the window width
        // (HZ's full-bleed dynamic cover is gone).
        let safeWidth = window.map {
            max($0.bounds.width - $0.safeAreaInsets.left
                - $0.safeAreaInsets.right, 1)
        } ?? max(pageWidth, 1)
        let measuredLayoutWidth = min(max(pageWidth, 1), safeWidth)
        // batchPY (Jack 2027-01-01 22:14 HST:
        // 动态封面横屏左右都是空的，又走回头路了):
        // the frozen stableLayoutWidth only resets
        // on a size-class change, but Duo inner
        // portrait and landscape are both
        // regular/regular -- rotating inner kept
        // the portrait 699 side centred in the
        // 908 landscape safe width, empty ground
        // both sides (screenshot video ~70% of
        // window width = 699/993). The backdrop
        // form (yingxiaBackgroundHeight) is sized
        // by the caller's live observed width and
        // its container carries Apple's official
        // backgroundExtensionEffect() (caller,
        // AlohaPluginBrowse backdrop): the hero
        // background view must fill the safe area
        // for the system to mirror it under the
        // vertical bar. Never freeze this form's
        // width; hero forms keep the freeze.
        let layoutWidth = yingxiaBackgroundHeight != nil
            ? measuredLayoutWidth
            : stableLayoutWidth > 0
            ? stableLayoutWidth : measuredLayoutWidth
        // Cover + dynamic cover inside the SAFE area,
        // whole and uncropped, on every kind (Jack
        // 2026-12-25 17:33 HST: 封面仍然裁剪、滑动时
        // 还是扩大、封面动态封面不是放在安全区).
        // The old form sized album/playlist artwork
        // window-wide (under the Duo rail) and capped
        // hero height at 54% of window height while
        // the artwork stayed a full square, so the
        // clipped hero + bottom fade masks cut the
        // square's bottom off; pull-down then scaled
        // it (artist stretch, album/playlist shrink).
        // Now: one square side for artwork, video and
        // hero height, never wider than the safe-area
        // layout width. Portrait side = layout width,
        // capped at 54% of window height only on
        // wide/short forms (centred in the safe area
        // then, still whole); landscape band side =
        // min(layoutWidth*0.42, 300). No pull scale
        // exists any more — sliding/pulling only
        // rides the scroll (the album/playlist search
        // drawer is the scroll position itself).
        // Portrait compact (Duo outer / straight
        // iPhone): the side IS the safe-area layout
        // width, no 54%-of-height cap. The cap made
        // the square narrower than the safe area on
        // Duo outer (window ~466x700: side ~378 vs
        // safe width ~393), centred with a bare strip
        // on the left (Jack 2026-12-25 18:42 HST:
        // 左边没占满) — and, worse, the extension
        // gate below (side >= layoutWidth) then read
        // false, so backgroundExtensionEffect was
        // disabled and the right native bar got no
        // mirrored cover at all （右边的原生导航栏
        // 没有镜像）. Filling the safe-area width
        // fixes both with one value: left edge flush,
        // trailing edge at the rail's safe-area edge,
        // system mirror under the rail. The 54% cap
        // stays only on regular-width portrait
        // (inner screen / iPad), where a full-width
        // square would swallow the page; landscape
        // band unchanged.
        let measuredArtworkSide = verticalSizeClass == .compact
            ? min(layoutWidth * 0.42, 300)
            : horizontalSizeClass == .compact
                ? layoutWidth
                : min(layoutWidth, windowHeight * 0.54)
        let artworkSide = sidebarSlot
            ? layoutWidth
            : yingxiaBackgroundHeight != nil
            ? layoutWidth
            : stableArtworkSide > 0
            ? stableArtworkSide : measuredArtworkSide
        // Hero height follows the dynamic cover's own
        // aspect at the safe-area width (square static
        // cover until a video is known): a tall (3:4)
        // video gets a taller hero and shows whole,
        // a wide (16:9) one a shorter hero — never
        // aspect-fill cropped into the square, never
        // letterboxed with empty bands (Jack
        // 2026-12-25 17:43 HST). Capped against the
        // window so an extreme aspect cannot push the
        // list off screen; past the cap the video
        // aspect-fits inside the box, still whole.
        // Aspect is probed before the video is shown
        // and never re-measured while sliding, so the
        // cover size is stable in scroll/pull.
        // Frozen heroAspect, never the live probe:
        // height is final on the first frame and
        // cannot slide on entry (19:07 HST video).
        let artworkHeight = sidebarSlot
            ? layoutWidth
            : yingxiaBackgroundHeight ?? min(
            artworkSide / min(max(heroAspect, 0.4), 2.5),
            windowHeight * (verticalSizeClass == .compact
                            ? 0.92 : 0.78))
        let heroHeight = artworkHeight
        // Apple's documented form (Preparing your
        // app for iPhone Duo; backgroundExtension
        // Effect()): ZStack, the single hero
        // background view inside the safe area with
        // the system extension mirroring it under
        // the vertical native bar, title/actions
        // over it but OUTSIDE the extended view.
        // No window-wide GeometryReader, no leading
        // offset, no clip: those made the cover a
        // hand-drawn backing whose rectangle edge
        // showed (Jack 2026-12-25 17:52 HST), and a
        // clip would cut the mirrored copies off.
        // The extension is enabled only when the
        // artwork fills the safe-area layout width
        // (portrait Duo: its trailing edge is the
        // rail's safe-area edge, so copies land
        // under the rail and nowhere else); a
        // centred narrower square (landscape band,
        // wide/short cap) keeps plain page
        // background beside it instead of mirrored
        // margins reading as a backing again.
        ZStack(alignment: .bottom) {
            artwork(side: artworkSide, height: artworkHeight)
                // Yingxia form: the caller's container
                // (still + dynamic) is the one extended
                // view; extending here too would mirror
                // the dynamic cover twice.
                .alohaBackgroundExtension(
                    isEnabled: !sidebarSlot
                        && yingxiaBackgroundHeight == nil
                        && artworkSide >= layoutWidth - 0.5)
                .frame(maxWidth: .infinity,
                       maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(spacing: 0) { content() }
                .frame(width: layoutWidth)
                .padding(.bottom, 8)
        }
        .frame(height: heroHeight)
        .frame(maxWidth: .infinity)
        // Pull the hero up to the window top by the
        // frozen resting inset (portrait only; the
        // landscape band keeps its place). Layout
        // height shrinks by the same amount, so
        // the content below follows and no empty
        // strip is left at the top or under the
        // hero. On album/playlist the search row
        // sits above the hero in the content and
        // this pull-up runs the artwork behind it,
        // so the revealed capsule sits over the
        // cover top (Jack 2026-12-25 20:30 HST
        // video), no hand-drawn cover backing.
        .padding(.top, sidebarSlot
                 || yingxiaBackgroundHeight != nil
                 || verticalSizeClass == .compact
                 ? 0 : -stableTopInset)
        // No heroHeight animation: the height is
        // frozen before entry, and animating it
        // was the entry slide itself (19:07 HST).
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
        } action: { minY in
            // Freeze the first plausible resting
            // value; a restored-scrolled page reads
            // negative and keeps waiting for the
            // top. Once frozen, the shift above
            // makes minY read 0 and this never
            // re-fires into a new value.
            if stableTopInset == 0, minY > 0, minY < 220 {
                stableTopInset = minY
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        // No pull tracking here at all: sliding /
        // pulling never scales the cover (Jack
        // 2026-12-25 17:33 HST). The search drawer
        // is the page's initial scroll offset.
        // Reading scenePhase here makes a foreground
        // return re-run body, so the width clamp above
        // re-reads the window/safe area even when the
        // ScrollView size did not change.
        .onChange(of: scenePhase) { _, _ in }
        // Freeze hero metrics at first layout; only a
        // size-class change (rotation / fold) re-measures.
        .onAppear {
            if stableLayoutWidth == 0 {
                stableLayoutWidth = measuredLayoutWidth
            }
            if stableArtworkSide == 0 {
                stableArtworkSide = measuredArtworkSide
            }
        }
        .onChange(of: verticalSizeClass) { _, _ in
            stableLayoutWidth = 0
            stableArtworkSide = 0
            stableTopInset = 0
        }
        .onChange(of: horizontalSizeClass) { _, _ in
            stableLayoutWidth = 0
            stableArtworkSide = 0
            stableTopInset = 0
        }
        .task(id: query.identity + "|\(fetchEnabled)|\(wideVariant)") {
            // Never reset a seeded cached cover:
            // clearing videoURL/aspect here shrank
            // the hero to square after the first
            // frame and the probe then expanded it
            // again — the entry slide (19:07 HST).
            guard fetchEnabled else { videoURL = nil; return }
            if let cached = AlohaMotionCoverStore.shared.cachedCollection(query, wide: wideVariant) {
                // batchLC: report the cached aspect
                // before ready so the caller's box is
                // full-width from the first frame.
                if let aspect = Self.syncAspect(cached) {
                    videoAspect = aspect
                    onAspect?(aspect)
                }
                if videoURL != cached { videoURL = cached }
                return
            }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            if let fetched = await AlohaMotionCoverStore.shared.video(forCollection: query, wide: wideVariant) {
                // batchLC: probe and report aspect
                // BEFORE showing, so the box takes
                // the source ratio first and the
                // first frame is already full width
                // (never centred with empty sides).
                let aspect = await Self.probeAspect(fetched)
                videoAspect = aspect
                onAspect?(aspect)
                videoURL = fetched
            }
        }
    }

    /// The video file's display aspect (width/height),
    /// honouring its preferred transform; 1 when the
    /// track cannot be read (square box, aspect-fit
    /// still shows it whole).
    private static func probeAspect(_ url: URL) async -> CGFloat {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let size = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform)
        else { return 1 }
        let rect = CGRect(origin: .zero, size: size).applying(transform)
        guard rect.width > 0, rect.height > 0 else { return 1 }
        return abs(rect.width) / abs(rect.height)
    }

    /// Synchronous aspect of a cached mp4, read
    /// from its tkhd box headers only (seeking,
    /// never loading the file), so init can seed
    /// the final hero height before frame one.
    /// Nil when the boxes cannot be read; the
    /// square hero then stands for that entry.
    private static func syncAspect(_ url: URL) -> CGFloat? {
        guard let handle = try? FileHandle(forReadingFrom: url)
        else { return nil }
        defer { try? handle.close() }
        func u32(_ data: Data, _ offset: Int) -> UInt32 {
            data.withUnsafeBytes {
                UInt32(bigEndian: $0.loadUnaligned(
                    fromByteOffset: offset, as: UInt32.self))
            }
        }
        // Walk boxes in [start, end); descend into
        // moov/trak, read tkhd width/height (16.16
        // fixed) and its matrix for rotation.
        func walk(_ start: UInt64, _ end: UInt64) -> CGFloat? {
            var offset = start
            while offset + 8 <= end {
                guard (try? handle.seek(toOffset: offset)) != nil,
                      let header = try? handle.read(upToCount: 16),
                      header.count >= 8 else { return nil }
                var size = UInt64(u32(header, 0))
                let type = String(bytes: header[4..<8],
                                  encoding: .ascii) ?? ""
                var headerSize: UInt64 = 8
                if size == 1 {
                    guard header.count >= 16 else { return nil }
                    size = UInt64(u32(header, 8)) << 32
                        | UInt64(u32(header, 12))
                    headerSize = 16
                } else if size == 0 {
                    size = end - offset
                }
                guard size >= headerSize,
                      offset + size <= end else { return nil }
                let body = offset + headerSize
                let bodyEnd = offset + size
                if type == "moov" || type == "trak" {
                    if let found = walk(body, bodyEnd) {
                        return found
                    }
                } else if type == "tkhd", bodyEnd - body >= 84 {
                    guard (try? handle.seek(toOffset: body)) != nil,
                          let data = try? handle.read(upToCount: 92),
                          data.count >= 84 else { return nil }
                    let version = data[0]
                    let matrix = version == 1 ? 52 : 40
                    let widthAt = matrix + 36
                    let w = CGFloat(u32(data, widthAt)) / 65_536
                    let h = CGFloat(u32(data, widthAt + 4)) / 65_536
                    guard w > 0, h > 0 else { return nil }
                    // Rotated track: matrix b/c carry
                    // the axes, a/d are ~0 — swap.
                    let a = Int32(bitPattern: u32(data, matrix))
                    let b = Int32(bitPattern: u32(data, matrix + 4))
                    let rotated = abs(b) > abs(a)
                    return rotated ? h / w : w / h
                }
                offset += size
            }
            return nil
        }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        guard fileSize > 8 else { return nil }
        return walk(0, fileSize)
    }

    /// The single hero background view the system
    /// mirrors under the vertical native bar
    /// (backgroundExtensionEffect, applied by the
    /// caller): one whole safe-area square, never
    /// cropped, never scaled by sliding/pulling
    /// (Jack 2026-12-25 17:33 HST), anchored at
    /// the hero top, which the frozen top-inset
    /// pull above puts at the window top — no
    /// empty strip over it (17:40 HST). The
    /// dynamic cover fills a box of its own
    /// aspect at the same safe-area width,
    /// aspect-fit, whole and uncropped (17:43
    /// HST: 动态封面全被裁剪). No hand-drawn
    /// wash / mirrored copy behind it (17:52
    /// HST: 后面为什么还有一个封面底); the only
    /// copies are the system's mirrored, blurred
    /// extension under the bar (15:43 HST, Duo
    /// documentation form). Title/buttons are
    /// not in here, per Apple.
    private func artwork(side: CGFloat,
                         height: CGFloat) -> some View {
        ZStack {
            if let coverURL {
                // Static cover stays its whole square
                // at the hero top; stretching it to a
                // taller hero height scaled/cropped it
                // until the video faded in (19:07 HST
                // entry slide). The dynamic cover
                // fills the full hero height over it.
                CachedCoverImage(url: coverURL) { $0.resizable().scaledToFill() }
                    placeholder: { Color.secondary.opacity(0.2) }
                    .frame(width: side, height: side)
                    .clipped()
                    .frame(width: side, height: height,
                           alignment: .top)
                    // Once the dynamic cover is showing,
                    // the static square behind it goes:
                    // a letterboxed (cached tall/wide)
                    // video over a full static square
                    // read as the cover shrinking with a
                    // second image at its edges while
                    // sliding (Jack 2026-12-25 video).
                    .opacity(videoURL != nil && ready ? 0 : 1)
                    .animation(.easeInOut(duration: 0.35),
                               value: ready)
            } else if yingxiaBackgroundHeight == nil {
                // Placeholder only inside the artwork
                // rect, never a window-wide base.
                Color.secondary.opacity(0.2)
                    .frame(width: side, height: side)
                    .frame(width: side, height: height,
                           alignment: .top)
            }
            // Yingxia form with no static cover: no
            // placeholder at all -- the painted still
            // behind this layer is the placeholder, and
            // a grey square over it read as a backing
            // layer around the whole dynamic cover.
            if let videoURL {
                AlohaMotionCoverView(url: videoURL,
                                     playing: onScreen && foreground.isActive && !reduceMotion && playbackEnabled && thermal.motionPlayAllowed,
                                     // Hero form whole;
                                     // Yingxia box fills the
                                     // safe width (batchID:
                                     // fit-whole tall video
                                     // sat narrower than the
                                     // safe area with ground
                                     // bands both sides and
                                     // no mirror under the
                                     // rail -- Yingxia's
                                     // portrait branch fills
                                     // its box,
                                     // DiscoverArtwork
                                     // .swift:308-325).
                                     fitWhole: !fillBox, // batchLA narrow fit-whole; batchNT wide fill
                                     onAspect: { aspect in
                                         if abs(aspect - videoAspect) > 0.01 {
                                             videoAspect = aspect
                                         }
                                         onAspect?(aspect)
                                     }) {
                                         // Level, not edge:
                                         // the caller resets
                                         // motionReady on
                                         // cover/query change
                                         // while ready stays
                                         // true, so onReady
                                         // must fire on every
                                         // first-frame callback
                                         // or the still layer
                                         // reappears under the
                                         // fading motion layer
                                         // while scrolling.
                                         // batchMZ (Jack
                                         // 2026-12-30 03:49
                                         // HST: 运行一会闪退):
                                         // onReady is level-
                                         // triggered -- every
                                         // representable update
                                         // re-fires it while
                                         // ready. Assigning
                                         // the same true to
                                         // @State invalidated
                                         // this page, whose
                                         // update re-fired
                                         // onReady, forever:
                                         // a main-queue churn
                                         // loop on every
                                         // detail page with a
                                         // dynamic cover,
                                         // resident since
                                         // batchMP. Guard the
                                         // assignment (the
                                         // player model got
                                         // this guard in the
                                         // 2026-12-27 heat
                                         // audit; the detail
                                         // side missed it).
                                         // A caller reset to
                                         // false still gets
                                         // the next level
                                         // fire.
                                         if !ready { ready = true }
                                         onReady?()
                                     }
                    .id(videoURL)
                    .frame(width: side, height: height)
                    .clipped()
                    .opacity(ready ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: ready)
            }
            // Readability gradient for the title /
            // actions over the cover bottom, confined
            // to the artwork rect (was window-wide,
            // part of the backing Jack saw). Inside
            // the extended view, so the mirrored
            // copies under the bar carry it too.
            if colorScheme == .dark, !sidebarSlot,
               yingxiaBackgroundHeight == nil {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.24), location: 0.48),
                        .init(color: .black.opacity(0.45), location: 1)],
                        startPoint: .top, endPoint: .bottom)
                        .frame(height: height * 0.42)
                }
                .frame(width: side, height: height)
            }
        }
        .frame(width: side, height: height)
        // Frosted transition into the page below
        // (Jack 2026-12-25 18:42 HST: 下面没有了
        // 毛玻璃过度): the artwork's bottom fades
        // out over its last ~14% into the page's
        // own blurred-cover backdrop
        // (AlohaDetailArtworkBackground: blurred
        // cover at 0.22 over the average colour),
        // so hero and page melt instead of meeting
        // at the square's hard bottom edge. This is
        // a fade of the artwork layer only — title
        // / actions overlay outside it, the cover
        // is not cropped (its full square still
        // lays out and shows through the fade),
        // and the mirrored copies under the rail
        // carry the same fade. Not the old bottom
        // fade masks batchGA deleted: those sat on
        // a hero shorter than the square and cut
        // the cover's bottom off entirely.
        .mask {
            if sidebarSlot {
                Rectangle()
            } else if yingxiaBackgroundHeight == nil {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.86),
                    .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom)
            } else {
                // Yingxia box: fade the dynamic cover's
                // own foot (last 14% of the video's,
                // batchKE moved the solid start down
                // 0.72 -> 0.86, Jack 2026-12-27
                // 08:12 HST)
                // whole height inside the box) into the
                // painted foot below it -- the bottom
                // frosted transition, measured on the
                // video, not the taller box, so a square
                // video in the 1.5x box still melts at
                // its bottom edge instead of ending hard.
                // batchID: the video fills the box
                // width and height, so its foot is
                // the box bottom.
                let videoHeight = height
                let foot = min(1, videoHeight / max(height, 1))
                // batchOH: shift registered to
                // the plate (see footFadeShift).
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black,
                          location: min(1, foot * 0.86
                                        + footFadeShift)),
                    .init(color: .clear,
                          location: min(1, foot
                                        + footFadeShift)),
                    .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

extension View {
    /// backgroundExtensionEffect() is iOS 26+;
    /// deployment stays iOS 17 (Jack 2026-12-19),
    /// so below 26 the hero square ends at the
    /// safe area with no hand-drawn wash
    /// substitute. Duo itself runs iOS 27.1+,
    /// where the mirror under the vertical
    /// native bar is the documented form.
    @ViewBuilder
    func alohaBackgroundExtension(isEnabled: Bool) -> some View {
        if #available(iOS 26, *) {
            backgroundExtensionEffect(isEnabled: isEnabled)
        } else {
            self
        }
    }
}

/// A motion cover on disk and the colour the page continues
/// in below it (Coda NowPlayingMotionCover.swift:6-37).
struct AlohaMotionCover: Equatable {
    let url: URL
    let base: Color

    /// The video's bottom edge, darkened until white text
    /// reads on it (Coda :11-23).
    static func load(_ url: URL) async -> AlohaMotionCover? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 240, height: 320)
        guard let frame = try? await generator.image(at: .zero).image else { return nil }
        let strip = CGRect(x: 0, y: frame.height * 9 / 10, width: frame.width,
                           height: max(1, frame.height / 10))
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let edge = frame.cropping(to: strip),
              let context = CGContext(data: &pixel, width: 1, height: 1,
                                      bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return AlohaMotionCover(url: url,
                                base: readable(pixel.prefix(3).map { Double($0) / 255 }))
    }

    /// Scales the colour down to a relative luminance of
    /// 0.16, where white text keeps 5:1 (Coda :27-36).
    static func readable(_ rgb: [Double]) -> Color {
        let linear = rgb.map { pow($0, 2.2) }
        let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        let scale = luminance > 0.16 ? pow(0.16 / luminance, 1 / 2.2) : 1
        return Color(red: rgb[0] * scale, green: rgb[1] * scale, blue: rgb[2] * scale)
    }
}

/// Model (Coda MotionCoverModel, NowPlayingMotionCover.swift:
/// 39-83): still cover until matched and first frame ready.
@MainActor
final class AlohaMotionCoverModel: ObservableObject {
    @Published private(set) var cover: AlohaMotionCover?
    @Published private var isReady = false
    private var albumKey: String?

    private static func key(_ track: PlaylistTrack) -> String {
        "\(track.artist ?? "")|\(track.album ?? track.title)"
    }

    func load(_ track: PlaylistTrack?) async {
        guard let track else { albumKey = nil; return show(nil) }
        // Tall cut first, shared with the lock screen
        // (Jack 2026-12-27): the immersive box is 3:4
        // (Coda), so the square cut aspect-fills it
        // enlarged 1.33x and cropped; the tall cut
        // fills it uncropped. Square only returns as
        // the matcher's no-tall fallback.
        let saved = AlohaMotionCoverStore.shared.cachedLock(for: track)
        albumKey = Self.key(track)
        // The next song of the album keeps the video running.
        if let saved, saved == cover?.url { return objectWillChange.send() }
        show(nil)
        if saved == nil {
            // Skipping through songs should not search each.
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
        }
        guard let url = await AlohaMotionCoverStore.shared.lockVideo(for: track),
              !Task.isCancelled else { return }
        let loaded = await AlohaMotionCover.load(url)
        guard !Task.isCancelled else { return }
        show(loaded)
    }

    func isReady(for track: PlaylistTrack?) -> Bool {
        isReady && cover != nil && albumKey != nil
            && track.map(Self.key) == albumKey
    }

    func markReady(_ cover: AlohaMotionCover) {
        // Heat (Jack 2026-12-27): onReady is level-triggered
        // (JC), so this fires on every representable update;
        // re-publishing the same true rebuilt the whole
        // immersive skin body each time.
        if self.cover == cover, !isReady { isReady = true }
    }

    private func show(_ cover: AlohaMotionCover?) {
        guard self.cover != cover else { return }
        isReady = false
        self.cover = cover
    }
}

/// Motion artwork across the top of the page, dissolving
/// into its own colour behind the title and controls
/// (Coda NowPlayingMotionCover :85-117): full-bleed 3:4,
/// gradient mask 0.58/0.70/0.85/0.97, top shade 110.
struct AlohaNowPlayingMotionCover: View {
    let cover: AlohaMotionCover
    let playing: Bool
    let onReady: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            // Apple's phone cut is 3:4; square cropped to it.
            let height = min(width * 4 / 3, geometry.size.height)
            ZStack(alignment: .top) {
                cover.base
                AlohaMotionCoverView(url: cover.url, playing: playing,
                                     onReady: onReady)
                    .frame(width: width, height: height)
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .black, location: 0.58),
                                    .init(color: .black.opacity(0.82), location: 0.70),
                                    .init(color: .black.opacity(0.28), location: 0.85),
                                    .init(color: .clear, location: 0.97)],
                            startPoint: .top, endPoint: .bottom)
                    }
                LinearGradient(colors: [.black.opacity(0.28), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 110)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Silent looping video (Coda LoopingVideo/LoopingVideoView
/// :119-176), sized to the box SwiftUI proposes — the
/// screen/hero width — never the video's natural pixel
/// size. Without sizeThatFits the representable reported
/// the AVPlayerLayer view's intrinsic (natural) size, so
/// the raw 1080pt-wide video went into the layout as-is
/// and stretched the page instead of scaling to the
/// screen width (Jack 2026-12-25: 原尺寸视频放进去，
/// 没按屏幕比例调整视频和屏幕宽度).
struct AlohaMotionCoverView: UIViewRepresentable {
    let url: URL
    let playing: Bool
    /// Detail hero only: show the whole video inside
    /// its safe-area square (aspect-fit, never
    /// cropped, Jack 2026-12-25 17:33 HST). The
    /// player keeps aspect-fill fullscreen.
    var fitWhole = false
    /// Detail hero: the video's display aspect, so
    /// the hero box can take the video's own shape
    /// (whole, uncropped). Player leaves it nil.
    var onAspect: ((CGFloat) -> Void)? = nil
    let onReady: () -> Void
    func makeUIView(context: Context) -> AlohaLoopingVideoView {
        let view = AlohaLoopingVideoView(url: url)
        // Set before the view can become ready: a
        // cached video may report ready during init,
        // and a callback assigned only in updateUIView
        // would miss it.
        view.onReady = onReady
        // batchLC: onAspect in makeUIView too, like
        // onReady -- assigned only in updateUIView,
        // the presentationSize KVO's first report
        // fired into a nil callback and some pages
        // never got the aspect, leaving the tall
        // video centred with empty sides.
        view.onAspect = onAspect.map { callback in
            { aspect in
                DispatchQueue.main.async { callback(aspect) }
            }
        }
        view.fitWhole = fitWhole
        view.reportAspect()
        return view
    }
    func updateUIView(_ view: AlohaLoopingVideoView, context: Context) {
        view.onReady = onReady
        // Level re-fire: if the layer is already ready
        // (caller reset its motionReady meanwhile),
        // report again instead of waiting for an edge
        // that already passed.
        view.fireReadyIfReady()
        view.onAspect = onAspect.map { callback in
            { aspect in
                DispatchQueue.main.async { callback(aspect) }
            }
        }
        view.reportAspect()
        view.playing = playing
        if view.fitWhole != fitWhole {
            view.fitWhole = fitWhole
            view.setNeedsLayout()
        }
    }
    // (fitWhole gravity is applied in the view's
    // didSet below, so even before presentationSize
    // arrives the layer fits whole instead of
    // filling/cropping then jumping smaller.)
    /// Exactly the proposed box (screen/hero width x hero
    /// height); an unspecified dimension is zero, never
    /// the video's natural size.
    func sizeThatFits(_ proposal: ProposedViewSize,
                      uiView: AlohaLoopingVideoView,
                      context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0,
               height: proposal.height ?? 0)
    }
    static func dismantleUIView(_ view: AlohaLoopingVideoView, coordinator: ()) {
        view.stop()
    }
}

final class AlohaLoopingVideoView: UIView {
    var onReady: () -> Void = {}
    /// Re-report readiness if the layer already shows
    /// a frame (level trigger for callers that reset
    /// their ready state after the edge passed).
    func fireReadyIfReady() {
        guard playerLayer.isReadyForDisplay else { return }
        DispatchQueue.main.async { [weak self] in self?.onReady() }
    }
    var onAspect: ((CGFloat) -> Void)? = nil
    /// Report the current item's display aspect once
    /// known (presentationSize already accounts for
    /// the preferred transform).
    private var lastReportedAspect: CGFloat = 0
    func reportAspect() {
        let size = player.currentItem?.presentationSize ?? .zero
        guard size.width > 0, size.height > 0 else { return }
        let aspect = size.width / size.height
        // batchMZ: updateUIView calls this on every
        // SwiftUI update; reporting the same aspect
        // each time queued a main-queue callback per
        // update for no change. Report on change only.
        guard abs(aspect - lastReportedAspect) > 0.001 else { return }
        lastReportedAspect = aspect
        onAspect?(aspect)
    }
    /// Aspect-fit whole video (detail square) instead
    /// of aspect-fill crop (player fullscreen).
    var fitWhole = false {
        didSet {
            playerLayer.videoGravity = fitWhole
                ? .resizeAspect : .resizeAspectFill
        }
    }
    var playing = false {
        didSet {
            // Low Power Mode holds the still frame: the
            // fetch gates already refuse new motion covers
            // there, but a cached one kept decoding and
            // looping on every detail page (heat, Jack
            // 2026-12-27).
            let allowed = !ProcessInfo.processInfo.isLowPowerModeEnabled
                && ProcessInfo.processInfo.thermalState != .serious
                && ProcessInfo.processInfo.thermalState != .critical
            let run = playing && allowed
            let was = oldValue && allowed
            if run != was { run ? player.play() : player.pause() }
        }
    }
    private let player = AVQueuePlayer()
    private let playerLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?
    private var readiness: NSKeyValueObservation?
    private var presentation: NSKeyValueObservation?
    private var activation: NSObjectProtocol?
    /// No intrinsic size: the video never sizes layout.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric,
               height: UIView.noIntrinsicMetric)
    }
    init(url: URL) {
        super.init(frame: .zero)
        clipsToBounds = true
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: player, templateItem: item)
        // Sublayer, not the root layer, so layoutSubviews
        // can frame it by the video's own aspect ratio
        // against this view's (screen-width) bounds.
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.player = player
        layer.addSublayer(playerLayer)
        readiness = playerLayer.observe(\.isReadyForDisplay,
                                  options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                // Aspect before ready (batchLC): the
                // caller sizes the box from it, so it
                // must land no later than ready.
                self?.reportAspect()
                self?.onReady()
            }
        }
        presentation = item.observe(\.presentationSize,
                                    options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.setNeedsLayout()
                self?.reportAspect()
            }
        }
        activation = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.playing,
               !ProcessInfo.processInfo.isLowPowerModeEnabled,
               ProcessInfo.processInfo.thermalState != .serious,
               ProcessInfo.processInfo.thermalState != .critical {
                self.player.play()
            }
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    deinit { if let activation { NotificationCenter.default.removeObserver(activation) } }
    /// Scale the video by its own aspect ratio against
    /// this view's bounds (the box SwiftUI proposed,
    /// never natural size). Player (fitWhole false):
    /// aspect-fill cover, centred horizontally, top
    /// pinned, excess cropped by clipsToBounds.
    /// Detail hero (fitWhole true): aspect-fit, the
    /// whole video inside its safe-area square,
    /// centred both ways, nothing cropped (Jack
    /// 2026-12-25 17:33 HST). Rotation / resize
    /// re-runs this.
    override func layoutSubviews() {
        super.layoutSubviews()
        let box = bounds.size
        guard box.width > 0, box.height > 0 else {
            playerLayer.frame = bounds; return
        }
        let video = player.currentItem?.presentationSize ?? .zero
        guard video.width > 0, video.height > 0 else {
            playerLayer.frame = bounds; return
        }
        let scale = fitWhole
            ? min(box.width / video.width,
                  box.height / video.height)
            : max(box.width / video.width,
                  box.height / video.height)
        let scaled = CGSize(width: video.width * scale,
                            height: video.height * scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = CGRect(
            x: (box.width - scaled.width) / 2,
            y: 0,
            width: scaled.width, height: scaled.height)
        CATransaction.commit()
    }
    func stop() {
        looper?.disableLooping(); player.pause(); player.removeAllItems()
        playerLayer.player = nil
    }
}
