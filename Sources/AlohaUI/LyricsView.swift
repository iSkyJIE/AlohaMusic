import SwiftUI
import Foundation

// MARK: - Lyrics (1.0.9, Yingxia `MusicLyricsChoice` /
// `MusicNowPlayingPanels` / `MusicOnlineTTML`, adapted)
//
// The Now Playing lyrics panel: timed lines that scroll with the
// song, the current line highlighted (and the current word, when
// the lyric carries word timings — plain LRC, enhanced LRC, or
// TTML word timings from `LyricParser.parseTTML`), tap a line to
// seek there. A track without lyrics shows the empty state in
// place — never an error. The mirror editor lets the user paste
// or correct the lyric for the current track; a mirrored lyric
// always wins over the online one and is stored locally (see
// `LyricsMirrorStore`).
//
// Panel (§3, Yingxia `MusicNowPlayingLyrics`,
// `MusicNowPlayingPanels.swift:10-56`): 28pt bold lines,
// leading-aligned, the current line bright white, the rest
// at 0.32; translation 17pt semibold under the line
// (15pt when the panel renders at 22pt, Yingxia's lyrics
// sheet size, `MusicPlayerViews.swift:341-342`); lines 24pt
// apart; the current line held at 30% of the panel height;
// the panel's edges fade instead of cutting the lines;
// footer "歌词来自 %@" inside the scroll, `.caption`
// secondary. The "歌词时间…" adjust bar sits over this
// panel when the "…" menu asks for it (see
// `LyricsTimingBar`); the editor opens from the Now
// Playing "…" menu, not from this panel.
// (The standalone lyrics page that used to sit here is
// deleted in 1.0.42 — it had no call sites; see the note
// above `LyricsTimeAdjustRow`.)
//
// Jack 2026-12-14: platform lyrics are plugin-only. The loader
// is injected with the aloha-qq / aloha-netease / aloha-kuwo
// plugin catalogs (keyword search) and a `lyrics@1` fetch; the
// host has no QQ / NetEase / Kuwo lyric or search endpoint.
// The other sources are the listener's own lyrics server, a
// local/server song's own (saved) lyric, a mirrored lyric, an
// imported TTML file, and AMLL TTML only when the user enabled
// it in settings (the loader's `TTMLLyricsSource` — mirror
// template first, then the official AMLL service; any failure
// falls back to the plugin lyric silently, and mirrored
// lyrics always win).
// Translation lines ride on `LyricLine.translation`: from a
// catalog/plugin translation lyric matched by time, from TTML
// inline `x-translation` spans or head translation tracks, or
// merged in from another plugin provider when the chosen
// lyric has none (`enrichingTranslation`).

/// Which Chinese script lyrics display in (Yingxia `NovelScript`, `Sources/TVCore/NovelReaderStyle.swift:9-40`):
/// Automatic (the lyric as written, or the app language's script — Simplified under a Chinese UI),
/// Traditional, or Simplified. Display-only — the stored lyric is untouched.
enum LyricsScript: String, CaseIterable, Identifiable {
    case automatic = ""
    case traditional
    case simplified

    var id: Self { self }

    /// The label for the menu picker (Yingxia `MusicLyricsScriptPicker.title`, `App/MusicPlayerViews.swift:429-435`).
    var label: String {
        switch self {
        case .automatic: return L.string("lyrics.script.automatic")
        case .traditional: return L.string("lyrics.script.traditional")
        case .simplified: return L.string("lyrics.script.simplified")
        }
    }

    /// The script lyrics show in for an app language: Traditional for zh-Hant, Simplified for zh-Hans, and as the
    /// catalog lists them for any other language (Yingxia `MusicLyrics.script(forAppLanguage:)`).
    /// Aloha ships only English and Simplified Chinese, so the app language here is one of those two.
    static func forAppLanguage(_ language: String) -> LyricsScript {
        switch language {
        case "zh-Hant": return .traditional
        case "zh-Hans": return .simplified
        default: return .automatic
        }
    }

    /// The effective script for a preference: Automatic follows the app language, anything else is itself
    /// (Yingxia `MusicLyrics.script(preference:appLanguage:)`).
    static func effective(_ preference: LyricsScript, appLanguage: String) -> LyricsScript {
        preference == .automatic ? forAppLanguage(appLanguage) : preference
    }

    private var transform: StringTransform? {
        switch self {
        case .automatic: return nil
        case .traditional: return StringTransform("Hans-Hant")
        case .simplified: return StringTransform("Hant-Hans")
        }
    }

    /// The text as this script shows it (Yingxia `NovelScript.convert`): Automatic leaves it alone; the other
    /// two convert it — but only when the text is Chinese (Yingxia `MusicLyrics.isChinese`: Han characters
    /// outweigh any kana/hangul ten to one), so a Japanese song keeps its kanji.
    func convert(_ text: String) -> String {
        guard let transform, Self.isChinese(text) else { return text }
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    /// Whether a text is Chinese (Yingxia `MusicLyrics.isChinese`, `Sources/TVCore/MusicLyrics.swift:255-267`).
    static func isChinese(_ text: String) -> Bool {
        var han = 0, other = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2A6DF: han += 1
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D, 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: other += 1
            default: break
            }
        }
        return han > 0 && other * 10 < han
    }
}

@MainActor
final class LyricsStore: ObservableObject {
    @Published private(set) var lyrics: Lyrics?
    @Published private(set) var isLoading = false
    /// Manual lyric-time offset in seconds (±0.5 s steps, see
    /// `LyricsTimingBar`): added to the playhead when
    /// picking the current line, subtracted when seeking to one.
    @Published var timeOffset: Double = 0
    /// Which Chinese script lyrics display in (Yingxia `NovelScript`, persisted under `musicLyricsScript`,
    /// namespaced here under `aloha.`). Automatic follows the app language — Simplified under a Chinese UI —
    /// so the effective script is resolved in `displayText`. Display-only — the stored lyric is untouched.
    @Published var script: LyricsScript = LyricsScript(rawValue: UserDefaults.standard.string(forKey: "aloha.musicLyricsScript") ?? "") ?? .automatic {
        // (1.0.102) Literal key here, not `Self.lyricsScriptKey`: a covariant
        // `Self` cannot be referenced from a stored property initializer
        // (Build #383). The `didSet` below still uses `Self.lyricsScriptKey`.
        didSet {
            UserDefaults.standard.set(script.rawValue, forKey: Self.lyricsScriptKey)
        }
    }
    private static let lyricsScriptKey = "aloha.musicLyricsScript"

    /// Settings for the online-TTML switch + mirror URL (1.0.9).
    /// Set by PlayerViewModel, which owns both stores.
    var settingsStore: PluginSettingsStore?

    /// Imported TTML lyrics (1.0.102). Set by the module, which
    /// owns the store — the same threading as `settingsStore`.
    var importedStore: LyricsImportedStore?

    /// The lyrics picked for the loaded track, if any (Yingxia
    /// `MusicPlaybackSession.lyricsChoice`,
    /// `App/MusicPlaybackSession.swift:341`). Persisted per track
    /// (see `lyricsChoicesKey`); the picker reads it for its
    /// checkmark.
    @Published private(set) var pickedCandidate: MusicLyricsCandidate?
    /// Whether the loaded track has an imported TTML lyric
    /// (Yingxia `usesImportedLyrics`,
    /// `App/MusicPlaybackSession.swift:344-346`).
    @Published private(set) var hasImportedLyrics = false

    /// The lyric saved with a cached song, if it has one — set by
    /// PlayerViewModel from the downloads store (1.0.81). (1.0.100)
    /// It stands instead of the catalog lookup: `load` asks only
    /// the mirror and the online TTML source over it, so a
    /// mirrored lyric or a fresh online TTML lyric still wins
    /// over the saved one; offline both return nil and the saved
    /// lyric stays.
    var savedLyrics: ((PlaylistTrack) -> Lyrics?)?

    private let mirror: LyricsMirrorStore
    private let session: URLSession
    private var loadedTrackKey: String?
    /// Per-track lyric-time offsets, persisted in UserDefaults
    /// (Yingxia `musicLyricsOffsets`, namespaced under `aloha.`).
    private static let lyricsOffsetsKey = "aloha.lyricsOffsets"
    /// Per-track lyric picks, persisted in UserDefaults as one
    /// JSON blob per track (Yingxia `MusicLyricsPreferences`,
    /// `choicesKey = "musicLyricsChoices"`, namespaced here
    /// under `aloha.`).
    private static let lyricsChoicesKey = "aloha.lyricsChoices"

    init(mirror: LyricsMirrorStore, imported: LyricsImportedStore? = nil, session: URLSession = .shared) {
        self.mirror = mirror
        self.importedStore = imported
        self.session = session
    }

    /// The loader for one load, built from the current settings
    /// so toggling the TTML switch or mirror URL takes effect
    /// without a restart. The TTML source is nil-safe: with the
    /// switch off it never fetches (AMLL TTML is user-enabled
    /// only, Jack 2026-12-14). (1.0.102) The listener's own
    /// lyrics server is built the same way: only when it is
    /// switched on with a valid address does the loader ask it.
    /// Platform lyrics/search are injected from the aloha-qq /
    /// aloha-netease / aloha-kuwo plugins (`search@1` catalogs +
    /// `lyrics@1` fetch); no plugin, no platform lyric — the
    /// host has no endpoint of its own.
    private func loader() -> LyricsLoader {
        let settings = settingsStore?.settings
        let ttml = TTMLLyricsSource(
            enabled: settings?.onlineTTMLLyrics ?? false,
            mirrorTemplate: settings?.ttmlMirrorURL,
            session: session
        )
        let apiSettings = MusicLyricsAPISettings(
            enabled: settings?.lyricsAPIEnabled ?? false,
            address: settings?.lyricsAPIAddress ?? ""
        )
        let api = apiSettings.isActive ? MusicLyricsAPISource(settings: apiSettings, session: session) : nil
        let catalogs: [any MusicCatalogSource] = [MusicPlatform.qq, .netease, .kuwo]
            .filter { AlohaChannelPlugin.isAvailable($0) }
            .map { AlohaChannelCatalog(platform: $0) }
        return LyricsLoader(
            mirror: mirror, session: session, ttml: ttml, api: api,
            catalogs: catalogs,
            lyricFetch: { platform, songID in
                try await AlohaChannelPlugin.lyrics(platform, songID: songID)
            })
    }

    /// Fetch the lyric for a track without touching the loaded
    /// state (1.0.81): the download finisher saves it beside the
    /// song. Same loader as playback (mirror, then user-enabled
    /// TTML, then the user's lyrics server, then plugin lyrics
    /// by catalog ID, then plugin keyword search), but the panel
    /// keeps whatever it is showing.
    func fetchLyrics(for track: PlaylistTrack) async -> Lyrics? {
        if let loaded = await loader().load(track: track) {
            // A mirrored lyric is the listener's own text: never
            // enriched. Anything else without a translation may
            // borrow one from a plugin provider (below).
            guard !loaded.isMirrored else { return loaded }
            return await Self.enrichingTranslation(loaded, for: track)
        }
        guard let found = await Self.pluginLyrics(for: track) else { return nil }
        return await Self.enrichingTranslation(
            found.lyrics, for: track, excluding: [found.provider])
    }

    /// Real word timings beat estimated fill: if chosen lyric is plain,
    /// ask other providers and swap only a time-aligned real-word donor.
    @MainActor
    static func upgradingWordTimings(_ chosen: Lyrics, for track: PlaylistTrack) async -> Lyrics {
        guard chosen.synced, !chosen.hasRealWordTimings, !chosen.isMirrored else { return chosen }
        guard let found = await pluginLyrics(for: track),
              found.lyrics.hasRealWordTimings else { return chosen }
        let donor = found.lyrics
        // Jack 2026-12-24: 歌词时间全错乱。The race in
        // `pluginLyrics` can land a same-title different
        // recording first; zipping line times alone let it
        // replace a correctly timed lyric when the two songs'
        // line structures happened to line up. A donor now
        // must match the chosen lyric's TEXT line by line as
        // well as its times, tightly, or the chosen lyric
        // stays.
        func normalized(_ text: String) -> String {
            String(text.lowercased().unicodeScalars.filter {
                CharacterSet.alphanumerics.contains($0)
            })
        }
        let pairs = zip(chosen.lines, donor.lines).filter {
            !normalized($0.0.text).isEmpty && !normalized($0.1.text).isEmpty
        }
        guard pairs.count >= min(chosen.lines.count, donor.lines.count) / 2 else { return chosen }
        let textMatches = pairs.filter {
            let a = normalized($0.0.text), b = normalized($0.1.text)
            return a == b || a.contains(b) || b.contains(a)
        }.count
        guard textMatches * 10 >= pairs.count * 7 else { return chosen }
        let offsets = pairs.map { abs($0.0.time - $0.1.time) }.sorted()
        guard let median = offsets.dropFirst(offsets.count / 2).first, median < 0.35,
              let p90 = offsets.dropFirst(offsets.count * 9 / 10).first, p90 < 1.0
        else { return chosen }
        return chosen.hasTranslation ? donor.mergingTranslation(from: chosen) : donor
    }

    /// `chosen` with a translation merged in from the first
    /// other plugin provider that has one, or `chosen` itself
    /// when it already has a translation or no provider does.
    /// Only runs when the chosen lyric has no translation, and
    /// stops at the first translation-bearing provider — Coda
    /// ranks all providers with a translation quality bonus
    /// (`LyricsMatching.swift:69-71`); Aloha keeps the chosen
    /// lyric and borrows only its missing translations
    /// (`Lyrics.mergingTranslation`), so word timings and the
    /// source label do not change under the listener.
    @MainActor
    static func enrichingTranslation(
        _ chosen: Lyrics, for track: PlaylistTrack,
        excluding excluded: Set<String> = []
    ) async -> Lyrics {
        guard !chosen.hasTranslation, chosen.synced else { return chosen }
        // Providers are asked in parallel (LyricsFast): asking
        // serially made the translation wait on every slow
        // provider ahead of the one that has it — one plugin
        // call may take its full 20 s timeout. The first donor
        // whose line times line up wins; the rest are cancelled.
        let providers = lyricProviders(for: track).filter { !excluded.contains($0) }
        guard !providers.isEmpty else { return chosen }
        return await withTaskGroup(of: Lyrics?.self) { group in
            for provider in providers {
                group.addTask { await pluginCandidate(provider: provider, for: track)?.lyrics }
            }
            for await donor in group {
                guard let donor, donor.hasTranslation else { continue }
                let merged = chosen.mergingTranslation(from: donor)
                // A donor whose line times do not line up with
                // the chosen lyric lends nothing; keep looking
                // rather than swapping the sung lyric wholesale.
                if merged.hasTranslation {
                    group.cancelAll()
                    return merged
                }
            }
            return chosen
        }
    }

    /// One provider's lyric candidate with the metadata Coda
    /// scores it by (`LyricsCandidate`,
    /// `LyricsMatching.swift:5-16`): the hit's own title /
    /// artists / album / duration, and whether it was found by
    /// the track's own id in that catalog.
    private struct PluginLyricCandidate {
        let lyrics: Lyrics
        let provider: String
        let title: String
        let artists: String
        let album: String
        let duration: Double
        let matchedByID: Bool
    }

    /// Coda `LyricsMatching.qualityScore`
    /// (`LyricsMatching.swift:48-72`): a lyric whose line
    /// times run backwards, past the song, or whose word
    /// timings do not cover their line's text scores nil —
    /// rejected, never shown with scrambled times. Real word
    /// coverage and translations add the bonus.
    private static func lyricQualityScore(_ lyrics: Lyrics, duration: Double) -> Double? {
        let lines = lyrics.lines.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !lines.isEmpty else { return nil }
        func normalized(_ text: String) -> String {
            String(text.lowercased().unicodeScalars.filter {
                CharacterSet.alphanumerics.contains($0)
            })
        }
        var previous = -1.0
        for line in lines {
            guard line.time.isFinite, line.time >= 0, line.time >= previous,
                  duration <= 0 || line.time <= duration + 10 else { return nil }
            previous = line.time
        }
        var timed = 0
        if lyrics.hasRealWordTimings {
            for line in lines where line.words.count > 1 {
                var end = line.time
                var valid = true
                for word in line.words {
                    let wordEnd = word.endTime ?? word.time
                    guard word.time.isFinite, wordEnd > word.time,
                          word.time >= end - 0.05,
                          duration <= 0 || wordEnd <= duration + 10 else {
                        valid = false
                        break
                    }
                    end = wordEnd
                }
                if valid,
                   normalized(line.words.map(\.text).joined()) == normalized(line.text) {
                    timed += 1
                }
            }
        }
        let wordBonus = 24 * Double(timed) / Double(lines.count)
        let translated = lines.filter { $0.translation?.isEmpty == false }.count
        return wordBonus + 2 * Double(translated) / Double(lines.count)
    }

    /// Coda `LyricsMatching.score` (`LyricsMatching.swift:86-96`)
    /// with the `.lyrics` recording policy
    /// (`RecordingMatcher.swift:60-63,147-161`): found by the
    /// track's own id scores 100+ and wins; a searched hit
    /// must name the song, credit the artist, and sit within
    /// the duration cap `min(12, max(3, duration * 0.04))` or
    /// it is not this recording and its times are not this
    /// song's times.
    private static func lyricCandidateScore(
        _ candidate: PluginLyricCandidate, for track: PlaylistTrack
    ) -> Double? {
        let duration = track.durationSeconds ?? 0
        guard let quality = lyricQualityScore(candidate.lyrics, duration: duration)
        else { return nil }
        if candidate.matchedByID { return 100 + quality }
        func normalized(_ text: String) -> String {
            String(text.lowercased().unicodeScalars.filter {
                CharacterSet.alphanumerics.contains($0)
            })
        }
        let title = normalized(track.title)
        let hitTitle = normalized(candidate.title)
        guard !title.isEmpty, !hitTitle.isEmpty,
              hitTitle == title || hitTitle.contains(title) || title.contains(hitTitle)
        else { return nil }
        var score = 40.0 + (hitTitle == title ? 4 : 0)
        if candidate.duration > 0, duration > 0 {
            let difference = abs(candidate.duration - duration)
            guard difference <= min(12, max(3, duration * 0.04)) else { return nil }
            score += max(0, 18 - difference * 2)
        } else {
            score -= 6
        }
        let artist = normalized(track.artist ?? "")
        let hitArtist = normalized(candidate.artists)
        if !artist.isEmpty, !hitArtist.isEmpty,
           hitArtist.contains(artist) || artist.contains(hitArtist) {
            score += 20
        } else if !artist.isEmpty {
            return nil
        }
        let album = normalized(track.album ?? "")
        let hitAlbum = normalized(candidate.album)
        if !album.isEmpty, !hitAlbum.isEmpty {
            score += hitAlbum == album ? 20 : -10
        }
        return score + quality
    }

    /// Lyrics from platform plugins, Coda's automatic mode
    /// (`AlternativeLyricsAPI.automatic`,
    /// `AlternativeLyricsAPI.swift:173-204`): every provider
    /// runs independently in parallel with a 12 s deadline,
    /// arrival order does not affect ranking, and the best
    /// scored candidate so far is reported through `onUpdate`
    /// as providers land so the panel is not empty while the
    /// rest answer. Jack 2026-12-24: 歌词时间全错乱 — the
    /// LyricsFast race let the fastest provider win outright,
    /// which is the opposite of Coda and landed same-title
    /// different recordings with another song's times.
    @MainActor
    static func pluginLyrics(
        for track: PlaylistTrack,
        onUpdate: (@MainActor (Lyrics) -> Void)? = nil
    ) async -> (lyrics: Lyrics, provider: String)? {
        let providers = lyricProviders(for: track)
        guard !providers.isEmpty else { return nil }
        return await withTaskGroup(of: (Bool, PluginLyricCandidate?).self) { group in
            for provider in providers {
                group.addTask { (false, await pluginCandidate(provider: provider, for: track)) }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(12))
                return (true, nil)
            }
            var best: (candidate: PluginLyricCandidate, score: Double)?
            var remaining = providers.count
            for await (isDeadline, candidate) in group {
                if isDeadline { break }
                guard let candidate else {
                    remaining -= 1
                    if remaining <= 0 { break }
                    continue
                }
                remaining -= 1
                if let score = lyricCandidateScore(candidate, for: track),
                   best == nil || score > best!.score {
                    best = (candidate, score)
                    onUpdate?(candidate.lyrics)
                }
                if remaining <= 0 { break }
            }
            group.cancelAll()
            return best.map { ($0.candidate.lyrics, $0.candidate.provider) }
        }
    }

    /// Lyric providers in asking order: the track's own plugin
    /// first, then every other active `lyrics@1` provider.
    @MainActor
    private static func lyricProviders(for track: PlaylistTrack) -> [String] {
        let manager = AlohaPluginManager.shared
        var providers: [String] = []
        if let ext = track.catalogIDs?[.ext] {
            let owner = ext.split(separator: "\u{1}", maxSplits: 1).first.map(String.init)
            if let owner, manager.canFetchLyrics(provider: owner) { providers.append(owner) }
        }
        for provider in manager.lyricProviders where !providers.contains(provider) {
            providers.append(provider)
        }
        return providers
    }

    /// One provider's lyric for a track: its own song when the
    /// track came from it, else the best search match. A
    /// provider translation lyric (QQ `trans`, NetEase
    /// `tlyric`) is matched onto the lines here; a provider
    /// without one (YouTube captions) returns lines whose
    /// `translation` is nil throughout.
    @MainActor
    private static func pluginCandidate(
        provider: String, for track: PlaylistTrack
    ) async -> PluginLyricCandidate? {
        let manager = AlohaPluginManager.shared
        let keyword = [track.title, track.artist ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " ")
        var matchedByID = false
        var song = track.catalogIDs?[.ext].flatMap { ext -> AlohaPluginSong? in
            let parts = ext.split(separator: "\u{1}", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] == provider else { return nil }
            let own = AlohaPluginSongRegistry.shared.song(provider: parts[0], id: parts[1])
            matchedByID = own != nil
            return own
        }
        if song == nil {
            let found = (try? await manager.searchSongs(
                provider: provider, keyword: keyword, limit: 10)) ?? []
            song = AlohaPluginStreamProvider.bestMatch(found, track: track)
        }
        guard let song,
              let plugin = try? await manager.lyrics(provider: provider, song: song) else {
            return nil
        }
        var lines: [LyricLine] = []
        var synced = true
        if let yrc = plugin.yrc, let parsed = LyricParser.parseYRC(yrc) {
            lines = parsed
        } else if let lrc = plugin.lrc {
            let parsed = LyricParser.parseLRCWithSync(lrc)
            lines = parsed.lines
            synced = parsed.synced
        }
        guard !lines.isEmpty else { return nil }
        if let translation = plugin.translation, !translation.isEmpty {
            lines = LyricParser.addingTranslation(lines, translation: translation)
        }
        let name = AlohaPluginSourceDirectory.names[provider] ?? provider
        return PluginLyricCandidate(
            lyrics: Lyrics(lines: lines, sourceLabel: name, synced: synced),
            provider: provider, title: song.title, artists: song.artists,
            album: song.album, duration: song.duration, matchedByID: matchedByID)
    }

    /// Load the lyric for a track (no-op when it is already the
    /// loaded one). Mirrored lyrics win over online ones; a track
    /// with no lyric anywhere ends with `lyrics == nil`. The
    /// track's saved time offset is restored here, so an offset
    /// adjusted for this song returns when it plays again
    /// (Yingxia `MusicLyricsChoice.offset(for:)`).
    func load(for track: PlaylistTrack?) async {
        let key = track.map { LyricsMirrorStore.trackKey($0) }
        // Same track already loaded (or still loading): nothing
        // to do. Same track whose last load found nothing:
        // retry — a plugin that was not ready yet, or a network
        // blip on the first play, must not leave the song
        // lyric-less until another song plays (LyricsFast).
        if key == loadedTrackKey, lyrics != nil || isLoading { return }
        loadedTrackKey = key
        timeOffset = key.map { Self.savedTimeOffset(for: $0) } ?? 0
        pickedCandidate = nil
        hasImportedLyrics = false
        lyrics = nil
        isLoading = track != nil
        guard let track else { return }
        // A slow load for a song the listener has already left
        // must not overwrite the current song's lyric when it
        // finally lands (LyricsFast): every assignment below
        // checks the store is still on this track.
        func stillCurrent() -> Bool { loadedTrackKey == key }
        // (1.0.102) A picked or imported lyric comes first, even
        // before a saved song's own — Yingxia `loadLyrics`
        // (`App/MusicPlaybackSession.swift:1126-1130`): the chosen
        // lyrics are tried before the saved/catalog ones. A saved
        // choice that no longer loads falls through to the
        // automatic lyric (`chosenLyrics` returns nil).
        let loader = loader()
        if let mirrored = await loader.mirror.lyrics(for: track) {
            guard stillCurrent() else { return }
            lyrics = mirrored
            isLoading = false
            return
        }
        if let importedStore, let imported = await importedStore.lyrics(for: track) {
            guard stillCurrent() else { return }
            hasImportedLyrics = true
            lyrics = imported
            isLoading = false
            return
        }
        if let choice = choice(for: track) {
            pickedCandidate = choice
            if let picked = try? await loader.lyricFetch(choice.platform, choice.songID) {
                guard stillCurrent() else { return }
                lyrics = picked
                isLoading = false
                return
            }
            if stillCurrent() { pickedCandidate = nil }
        }
        // (1.0.81) A cached song's own lyric shows at once —
        // Yingxia `loadLyrics`
        // (`App/MusicPlaybackSession.swift:1126-1148`): the saved
        // lyric is the baseline in the race with online TTML,
        // which wins when it arrives. (1.0.100) The baseline now
        // stands instead of the catalog lookup: Yingxia's
        // non-online branch returns the saved lyric, else the own
        // lyric, else the catalog lookup (`:1142`) — so when a
        // saved/own lyric exists the loader's catalog-ID fetch
        // and keyword search do not run at all. Only a lyric the
        // listener picked (mirror, #3995) or a fresh online TTML
        // lyric may replace it, so those two are asked directly;
        // offline both return nil and the saved lyric stays on
        // screen.
        if let saved = savedLyrics?(track) {
            guard stillCurrent() else { return }
            lyrics = saved
            isLoading = false
            if let mirrored = await loader.mirror.lyrics(for: track) {
                if stillCurrent() { lyrics = mirrored }
            } else if let ttml = loader.ttml, let online = await ttml.lyrics(for: track) {
                if stillCurrent() { lyrics = online }
            }
            if stillCurrent(), let current = lyrics {
                let upgraded = await Self.upgradingWordTimings(current, for: track)
                if stillCurrent() { lyrics = upgraded }
            }
            return
        }
        // Show first, upgrade after (LyricsFast): the lyric the
        // loader found goes on screen at once; real-word-timing
        // upgrade and translation enrichment replace it in
        // place when they land. Before, the upgrade — asking
        // every plugin provider — ran before the first
        // assignment, so a fast lyric still waited on the
        // slowest provider. Mirror / imported / picked / saved
        // lyrics returned above and are never enriched. A track
        // change during any of this drops the result.
        if let loaded0 = await loader.load(track: track) {
            guard stillCurrent() else { return }
            lyrics = loaded0
            isLoading = false
            var current = loaded0
            let upgraded = await Self.upgradingWordTimings(current, for: track)
            guard stillCurrent() else { return }
            if upgraded != current {
                lyrics = upgraded
                current = upgraded
            }
            if !current.isMirrored {
                let enriched = await Self.enrichingTranslation(current, for: track)
                if enriched != current, stillCurrent() { lyrics = enriched }
            }
        } else if stillCurrent() {
            let found = await Self.pluginLyrics(for: track, onUpdate: { [weak self] interim in
                guard let self, self.loadedTrackKey == key else { return }
                self.lyrics = interim
                self.isLoading = false
            })
            if let found, stillCurrent() {
                lyrics = found.lyrics
                isLoading = false
                let enriched = await Self.enrichingTranslation(
                    found.lyrics, for: track, excluding: [found.provider])
                if enriched != found.lyrics, stillCurrent() { lyrics = enriched }
            }
        }
        if stillCurrent() { isLoading = false }
    }

    /// Whether `track` is the track this store loaded — a pick or
    /// import only applies to it (Yingxia's pick methods guard
    /// `track?.id == songID`, `App/MusicPlaybackSession.swift:393,447`).
    func isLoaded(_ track: PlaylistTrack) -> Bool {
        guard let key = loadedTrackKey else { return false }
        return key == LyricsMirrorStore.trackKey(track)
    }

    /// The lyric picked for a track, if any (Yingxia
    /// `MusicLyricsPreferences.choice(for:)`,
    /// `Sources/TVCore/MusicLyricsChoice.swift:153-156`).
    func choice(for track: PlaylistTrack) -> MusicLyricsCandidate? {
        guard let data = (UserDefaults.standard.dictionary(forKey: Self.lyricsChoicesKey) as? [String: Data])?[LyricsMirrorStore.trackKey(track)] else { return nil }
        return try? JSONDecoder().decode(MusicLyricsCandidate.self, from: data)
    }

    /// Keeps a pick for a track; nil goes back to the lyrics
    /// found by themselves — and forgets any import too
    /// (Yingxia `MusicLyricsPreferences.setChoice`,
    /// `Sources/TVCore/MusicLyricsChoice.swift:159-164`).
    func setChoice(_ candidate: MusicLyricsCandidate?, for track: PlaylistTrack) {
        var choices = UserDefaults.standard.dictionary(forKey: Self.lyricsChoicesKey) as? [String: Data] ?? [:]
        let key = LyricsMirrorStore.trackKey(track)
        if let candidate, let data = try? JSONEncoder().encode(candidate) {
            choices[key] = data
        } else {
            choices.removeValue(forKey: key)
        }
        UserDefaults.standard.set(choices, forKey: Self.lyricsChoicesKey)
    }

    /// Shows `candidate`'s lyrics for this song from now on
    /// (Yingxia `useLyrics`,
    /// `App/MusicPlaybackSession.swift:392-415`). False, and
    /// nothing changes, when that entry has no lyrics or its
    /// catalog doesn't answer.
    func useLyrics(_ candidate: MusicLyricsCandidate, for track: PlaylistTrack) async -> Bool {
        guard isLoaded(track), !Task.isCancelled else { return false }
        guard let found = try? await loader().lyricFetch(candidate.platform, candidate.songID) else { return false }
        guard isLoaded(track), !Task.isCancelled else { return false }
        setChoice(candidate, for: track)
        await importedStore?.save(nil, for: track)
        pickedCandidate = candidate
        hasImportedLyrics = false
        lyrics = found
        isLoading = false
        return true
    }

    /// Back to the lyrics found by themselves (Yingxia
    /// `useFoundLyrics`, `App/MusicPlaybackSession.swift:421-430`).
    func useFoundLyrics(for track: PlaylistTrack) async {
        guard isLoaded(track) else { return }
        setChoice(nil, for: track)
        await importedStore?.save(nil, for: track)
        pickedCandidate = nil
        hasImportedLyrics = false
        invalidate()
        await load(for: track)
    }

    /// Keeps an imported TTML lyric for the song (Yingxia
    /// `importLyrics`, `App/MusicPlaybackSession.swift:446-483`).
    /// False, and nothing changes, when the lyric can't be kept
    /// or the song changed. The lyric's `sourceLabel` becomes the
    /// file or service name it came from.
    func importLyrics(_ lyrics: Lyrics, name: String, for track: PlaylistTrack) async -> Bool {
        guard isLoaded(track), !Task.isCancelled else { return false }
        var found = lyrics
        found.sourceLabel = name
        guard let importedStore, await importedStore.save(found, for: track) else { return false }
        guard isLoaded(track), !Task.isCancelled else { return false }
        setChoice(nil, for: track)
        pickedCandidate = nil
        hasImportedLyrics = true
        self.lyrics = found
        isLoading = false
        return true
    }

    /// Forget the loaded track (after a mirror save / delete, so
    /// the next load re-reads).
    func invalidate() {
        loadedTrackKey = nil
    }

    /// The line playing at `time`, for the highlight.
    func lineIndex(at time: Double) -> Int? {
        lyrics?.lineIndex(at: time)
    }

    /// Whether the loaded lyric has line timings at all (the
    /// "歌词时间…" menu item only shows then). Unsynced lyrics
    /// (plain text, `synced == false`) have no timings to adjust.
    var hasSyncedLyrics: Bool {
        guard let lyrics, lyrics.synced, !lyrics.lines.isEmpty else { return false }
        return true
    }

    /// Whether the loaded lyric contains Chinese (the
    /// simplified / traditional menu item only shows then).
    var lyricsContainChinese: Bool {
        guard let lyrics else { return false }
        return lyrics.lines.contains { line in
            line.text.unicodeScalars.contains { scalar in
                (0x4E00...0x9FFF).contains(scalar.value)
            }
        }
    }

    /// Display text for a line: converted to the effective script — Automatic follows the app language
    /// (Yingxia `MusicLyrics.script(preference:appLanguage:)`; Aloha's app language is English or Simplified
    /// Chinese, `AppLanguage.isCurrentlyEnglish()`).
    /// Converted line text by effective script + source text.
    /// The lyric views re-render on every 0.5 s player tick and
    /// asked `displayText` for every realised line each time;
    /// under a Chinese UI the effective script is Simplified, so
    /// each ask ran a `Hant-Hans` `applyingTransform` over the
    /// line again. The conversion is pure in (script, text), so
    /// it is cached; the cap keeps a long session's songs from
    /// accumulating (a lyric is a few hundred lines).
    private var displayTextCache: [String: String] = [:]

    func displayText(_ text: String) -> String {
        let language = AppLanguage.isCurrentlyEnglish() ? "en" : "zh-Hans"
        let effective = LyricsScript.effective(script, appLanguage: language)
        guard effective != .automatic else { return text }
        let key = effective.rawValue + "\u{1}" + text
        if let cached = displayTextCache[key] { return cached }
        let converted = effective.convert(text)
        if displayTextCache.count >= 2048 { displayTextCache.removeAll(keepingCapacity: true) }
        displayTextCache[key] = converted
        return converted
    }

    /// The source label for the panel footer: the platform name
    /// for online lyrics, the localized mirror label for a
    /// user-pasted lyric.
    var sourceLabel: String {
        guard let lyrics else { return "" }
        if lyrics.isMirrored { return L.string("lyrics.mirrorSource") }
        return lyrics.sourceLabel
    }

    /// The raw mirrored LRC text for the editor, or the online
    /// lyric re-rendered as LRC text (so the user edits from what
    /// they see, not from an empty box).
    func editorText(for track: PlaylistTrack) async -> String {
        if let raw = await mirror.rawText(for: track) { return raw }
        guard let lyrics else { return "" }
        return lyrics.lines.map { line in
            "[\(formatLRCtime(line.time))] \(line.text)"
        }.joined(separator: "\n")
    }

    /// Save the editor text as this track's mirrored lyric (an
    /// empty text deletes the mirror) and reload.
    func saveMirror(_ text: String, for track: PlaylistTrack) async throws {
        try await mirror.save(text, for: track)
        invalidate()
        await load(for: track)
    }

    /// Delete the mirrored lyric (back to the online lyric).
    func removeMirror(for track: PlaylistTrack) async throws {
        try await mirror.remove(for: track)
        invalidate()
        await load(for: track)
    }

    /// Nudge the lyric-time offset by `delta` seconds, clamped
    /// to ±10 s (Yingxia `MusicLyricsChoice.offsetLimit`) and
    /// saved per track (Yingxia `musicLyricsOffsets`): the
    /// offset survives a restart and returns when the song
    /// plays again. A zero offset removes the saved entry.
    func adjustTimeOffset(by delta: Double) {
        timeOffset = min(10, max(-10, timeOffset + delta))
        saveTimeOffset()
    }

    /// Reset the lyric-time offset to zero.
    func resetTimeOffset() {
        timeOffset = 0
        saveTimeOffset()
    }

    /// Persist the offset for the loaded track, or clear it at
    /// zero (Yingxia `MusicLyricsChoice`, `offsetsKey =
    /// "musicLyricsOffsets"`, namespaced here under `aloha.`).
    private func saveTimeOffset() {
        guard let key = loadedTrackKey else { return }
        var offsets = UserDefaults.standard.dictionary(forKey: Self.lyricsOffsetsKey) as? [String: Double] ?? [:]
        let rounded = (timeOffset * 10).rounded() / 10
        if rounded == 0 {
            offsets.removeValue(forKey: key)
        } else {
            offsets[key] = rounded
        }
        UserDefaults.standard.set(offsets, forKey: Self.lyricsOffsetsKey)
    }

    /// The saved offset for a track key, or 0.
    private static func savedTimeOffset(for key: String) -> Double {
        (UserDefaults.standard.dictionary(forKey: Self.lyricsOffsetsKey) as? [String: Double])?[key] ?? 0
    }

    private func formatLRCtime(_ seconds: Double) -> String {
        let total = Int(seconds)
        let minutes = total / 60
        let secs = total % 60
        let hundredths = Int((seconds - Double(total)) * 100)
        return String(format: "%02d:%02d.%02d", minutes, secs, hundredths)
    }
}

// MARK: - Lyrics panel

/// Word-highlight clock for the skins whose playhead ticks
/// every 0.5 s (classic / turntable / glass / studio and the
/// lyrics sheet): short words fell between ticks and never
/// lit. The current word line re-renders every 0.1 s on an
/// extrapolated playhead — anchored on each real tick,
/// extrapolated at most one second, the same rule the 简约
/// skin's karaoke wipe uses (`AlohaCodaPlayerSkin.swift`
/// `currentLyricTime`). Only the current word line carries
/// the timeline, so the cost is one small row.
struct AlohaWordPlayhead<Content: View>: View {
    let player: PlayerViewModel
    let offset: Double
    @ViewBuilder let content: (Double) -> Content
    @State private var anchorTime: Double?
    @State private var anchorDate = Date()

    init(player: PlayerViewModel, offset: Double,
         @ViewBuilder content: @escaping (Double) -> Content) {
        self.player = player
        self.offset = offset
        self.content = content
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            content(playhead(at: context.date))
        }
        .onAppear { reanchor() }
        .onChange(of: player.currentTime) { _, _ in reanchor() }
        .onChange(of: player.isPlaying) { _, _ in reanchor() }
    }

    private func reanchor() {
        anchorTime = player.currentTime
        anchorDate = Date()
    }

    private func playhead(at date: Date) -> Double {
        let base = anchorTime ?? player.currentTime
        guard player.isPlaying else { return base + offset }
        return base + min(max(date.timeIntervalSince(anchorDate), 0), 1) + offset
    }
}

/// Scrolling lyric lines for Now Playing. The current line is
/// bright white and bold; the rest are dimmed, all at
/// the same size. Word-timed lines sweep like the 简约 skin:
/// sung words stay lit, the current word wipes across.
/// Tapping a line seeks there. Auto-scrolls so the current line
/// sits at 30% of the panel height. Footer: "歌词来自 %@".
struct LyricsPanelView: View {
    @ObservedObject var store: LyricsStore
    let player: PlayerViewModel
    /// Display size: 28pt in the Now Playing panel, 22pt on the
    /// standalone lyrics page.
    var fontSize: CGFloat = 28
    /// Translation rows under each line; the 简约 player's
    /// annotation button toggles this (Coda
    /// `settings.showLyricsTranslation`).
    var showsTranslation: Bool? = nil
    @AppStorage("settings.showLyricsTranslation") private var storedShowsTranslation = true
    private var translationShown: Bool { showsTranslation ?? storedShowsTranslation }
    /// Room over the first line, beside its own margin: the title floating over full-height lyrics
    /// (Yingxia `MusicNowPlayingPanels.swift:18-19`).
    var topRoom: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panelHeight: CGFloat = 0

    /// The translation size for this panel size (Yingxia
    /// `MusicNowPlayingPanels.swift:24-25`: 17pt under a 28pt
    /// line; `MusicPlayerViews.swift:341-342`: 15pt under a 22pt
    /// line), scaled by the listener's lyrics look (1.0.102).
    private var translationSize: CGFloat { (fontSize >= 28 ? 17 : 15) * LyricsLook.shared.scale }

    /// The line size, scaled by the listener's lyrics look
    /// (1.0.102, Yingxia `MusicLyricsLook.scale` — the look
    /// scales each view's own sizes).
    private var scaledFontSize: CGFloat { fontSize * LyricsLook.shared.scale }

    /// The line playing now, found once per render and handed to
    /// each row: a row finding it itself made every realised
    /// line run the linear `lineIndex(at:)` scan on every 0.5 s
    /// tick (the sheet's `currentIndex` below is the pattern).
    private var currentIndex: Int? {
        guard let lyrics = store.lyrics, lyrics.synced else { return nil }
        return store.lineIndex(at: player.currentTime + store.timeOffset)
    }

    var body: some View {
        let look = LyricsLook.shared
        let current = currentIndex
        VStack(spacing: 0) {
            if store.isLoading {
                // Yingxia (`MusicNowPlayingPanels.swift:64-65`): a
                // bare spinner filling the panel (Aloha: the Settings loading mark) — no label.
                AlohaLoadingMark(size: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = store.lyrics {
                // Timed lyrics move as Music's do (Yingxia `MusicNowPlayingPanels.swift:31-40`, #7385);
                // Reduce Motion, iOS 17 and untimed lyrics keep the plain list below.
                if #available(iOS 18, *), lyrics.synced, !reduceMotion {
                    AlohaSpringLyrics(lyrics: lyrics, store: store, player: player, size: scaledFontSize,
                                      translationSize: translationSize,
                                      spacing: 24 * max(1, look.scale) * look.lineSpacing,
                                      showsTranslation: translationShown,
                                      blurStrength: look.appearance.blurStrength, topRoom: topRoom,
                                      currentIndex: current) { line, index, current, next in
                        AnyView(lyricLine(line, index: index, currentIndex: current, nextLineTime: next, spring: true))
                    }
                } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24 * max(1, look.scale) * look.lineSpacing) {
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                lyricLine(line, index: index, currentIndex: current,
                                          nextLineTime: index + 1 < lyrics.lines.count
                                              ? lyrics.lines[index + 1].time : nil)
                                    .id(index)
                                    .onTapGesture {
                                        // Unsynced lines have no
                                        // time to seek to.
                                        guard lyrics.synced else { return }
                                        player.seek(to: line.time - store.timeOffset)
                                    }
                            }
                            // Yingxia's footer, inside the scroll:
                            // `.caption` secondary, 8pt below the
                            // last line.
                            Text(String(format: L.string("lyrics.source"), store.sourceLabel))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)
                        }
                        .padding(.top, 28 + topRoom).padding(.bottom, 28)
                    }
                    // Room under the last line, so it can scroll up to the anchor (Yingxia :83-86, #6581).
                    .contentMargins(.bottom, panelHeight * 0.7, for: .scrollContent)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
                    // The lines fade in and out at the panel's
                    // edges instead of being cut (Yingxia
                    // `MusicNowPlayingPanels.swift:47-50`).
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                                 .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    // Follow the line, not the clock: keyed on
                    // `currentTime` this restarted the animated
                    // scroll to the same line every 0.5 s tick,
                    // fighting layout (and any hand scroll) for
                    // the whole song. The sheet below already
                    // keys on its `currentIndex`; unsynced lyrics
                    // have none, so they never scroll.
                    .onAppear {
                        // Land on the line already playing (the
                        // Coda column's `onAppear` follow); the
                        // clock-keyed version reached it on the
                        // first tick after appearing.
                        if let current { proxy.scrollTo(current, anchor: UnitPoint(x: 0.5, y: 0.3)) }
                    }
                    .onChange(of: current) { _, index in
                        guard let index else { return }
                        withAnimation(.easeOut(duration: 0.4)) {
                            proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.3))
                        }
                    }
                    .onChange(of: translationShown) { _, _ in
                        guard let current else { return }
                        DispatchQueue.main.async {
                            proxy.scrollTo(current, anchor: UnitPoint(x: 0.5, y: 0.3))
                        }
                    }
                }
                }
            } else {
                // Yingxia `EmptyResults` (`MusicNowPlayingPanels.swift:67`):
                // symbol + title + message, filling the panel.
                emptyState(symbol: "quote.bubble", title: L.string("lyrics.none"), message: L.string("lyrics.noneMessage"),
                           settings: player.themeSettings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// One line: plain text, or the 简约 karaoke wipe when the
    /// lyric carries word timings. A translation line, when the catalog
    /// supplied one, sits under the line in smaller semibold
    /// text (Yingxia `MusicLyricRow` / `MusicLyricText`,
    /// `MusicWordLyrics.swift:45-78,119-167`).
    @ViewBuilder
    private func lyricLine(_ line: LyricLine, index: Int, currentIndex: Int?,
                           nextLineTime: Double?, spring: Bool = false) -> some View {
        // Yingxia `MusicLyricText` (`MusicWordLyrics.swift:162-165`): a line is lit when it is the
        // current one OR the lyric is unsynced (`active || !synced`) — unsynced lyrics show every
        // line at full opacity, none dimmed. Only synced, non-current lines fade — to the 简约
        // column's resting white 0.25 (Jack 2026-12-21: 4套歌词都改成简约那种; was Yingxia 0.32).
        let synced = store.lyrics?.synced ?? true
        let isCurrent = synced && currentIndex == index
        let lit = isCurrent || !synced
        // (1.0.102) The look's colours: the listener's sung colour
        // or the style's own bright white, the listener's other-lines
        // colour or the style's own dimmed white; the word being sung
        // takes the highlight colour when one is set, else the sung
        // colour (Yingxia `MusicLyricsLook.sung` / `upcoming` /
        // `highlight`, `App/MusicLyricsLook.swift:138-146`).
        let look = LyricsLook.shared
        let size = scaledFontSize
        let sung = look.sung(.white)
        let dimmed = look.upcoming(.white.opacity(0.25))
        VStack(alignment: .leading, spacing: 4) {
            if line.words.isEmpty {
                Text(store.displayText(line.text.isEmpty ? "♪" : line.text))
                    .font(look.font(size: size, weight: .bold))
                    .foregroundStyle(lit ? sung : dimmed)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Jack 2026-12-21: 标准+黑胶逐字歌词不是简约
                // 那种 — the panel lit only the single current
                // word and earlier words went dim again (跳字).
                // Word-timed lines now render through the 简约
                // skin's own karaoke wipe (`AlohaLyricMainText`,
                // AlohaCodaPlayerSkin.swift): sung words stay
                // lit as one run and the current word sweeps
                // progressively inside its glyphs at display
                // cadence. Every word-timed line uses it, not
                // just the current one, so a line becoming
                // current does not swap typesetting or height;
                // resting lines sit at the wipe's own dim ink.
                // Syllable ends resolve exactly as the 简约
                // column's `syllables(for:nextLineTime:)`.
                // Unsynced lyrics pass no syllables and read
                // fully lit, as before.
                AlohaLyricMainText(
                    text: store.displayText(line.text.isEmpty ? "♪" : line.text),
                    syllables: synced ? line.words.enumerated().map { offset, word in
                        let end = word.endTime
                            ?? (offset + 1 < line.words.count
                                ? line.words[offset + 1].time
                                : line.endTime ?? nextLineTime ?? word.time)
                        return AlohaLyricSyllable(
                            text: store.displayText(word.text),
                            startTime: word.time,
                            endTime: max(end, word.time))
                    } : [],
                    isActive: lit,
                    size: size, weight: .bold,
                    lyricTime: player.currentTime + store.timeOffset,
                    playing: player.isPlaying,
                    revision: 0)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if translationShown, let translation = line.translation, !translation.isEmpty {
                Text(store.displayText(translation))
                    .font(look.font(size: translationSize, weight: .semibold))
                    .foregroundStyle(lit ? sung : dimmed)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // A word-timed line that is not being sung shrinks a
        // touch (Yingxia `MusicNowPlayingPanels.swift:39-40`).
        // In spring lyrics the row's own swell (Yingxia :307-308) does this; don't compound it.
        .scaleEffect(!spring && !reduceMotion && synced && !line.words.isEmpty && !isCurrent ? 0.97 : 1, anchor: .leading)
        // Coda lyric emphasis (AppleMusicLyricsColumn): the
        // current line settles in instead of snapping.
        .animation(spring || reduceMotion ? nil
                   : .interpolatingSpring(mass: 1, stiffness: 350, damping: 40,
                                          initialVelocity: 0),
                   value: isCurrent)
    }
}

/// Timed lyrics in Now Playing on iOS 18 and later, moving as
/// Music's do (Yingxia `MusicSpringLyrics`,
/// `App/MusicNowPlayingPanels.swift:109-263` at 685e3ada2, #7385;
/// after the open source AMLL player's behaviour, not its code).
/// When the next line starts, the lines don't scroll as one sheet:
/// each springs to its new place a moment after the line above it,
/// so they ripple up and settle with a small bounce. The line being
/// sung swells to full size; the others stand back, a little
/// smaller and softly blurred the further they are from it
/// (Lyrics Blur #8405). Scrolling by hand clears the blur, and the
/// next line brings the view back. Adaptation: Aloha has one
/// current line (no simultaneous-line set / duet alignment), and
/// its rows keep Aloha's 简约 karaoke wipe (Jack 2026-12-21) in
/// place of Yingxia's word-float drawing; rows are not Equatable
/// because the wipe samples `lyricTime` per render.
@available(iOS 18, *)
private struct AlohaSpringLyrics: View {
    private static let space = "aloha.springLyrics"
    /// Where the line being sung is held: a third of the way down, as before.
    private static let anchor: CGFloat = 0.3

    let lyrics: Lyrics
    let store: LyricsStore
    let player: PlayerViewModel
    let size: CGFloat
    let translationSize: CGFloat
    let spacing: CGFloat
    let showsTranslation: Bool
    let blurStrength: Double
    var topRoom: CGFloat = 0
    /// The line being sung, from the panel (found once per render there).
    let currentIndex: Int?
    /// One line's content, from the panel's own row builder.
    let row: (LyricLine, Int, Int?, Double?) -> AnyView

    @State private var position = ScrollPosition(idType: Int.self)
    @State private var panelHeight: CGFloat = 0
    @State private var current: Int?
    @State private var wave = AlohaLyricsWave()
    /// Scrolled by hand since the view last followed the song: no blur, so every line reads.
    @State private var browsing = false
    @State private var layout = AlohaLyricsLayout()

    var body: some View {
        ScrollView(showsIndicators: false) {
            // Lazy: only the rows on screen exist, so long lyrics cost no more than short ones.
            LazyVStack(alignment: .leading, spacing: spacing) {
                // Room over the first line, in the lines rather than padding (Yingxia :148-150).
                Color.clear.frame(height: max(0, 28 + topRoom - spacing))
                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                    let lit = current == index
                    let distance = current.map { min(5, abs(index - $0)) } ?? 0
                    AlohaSpringLyricRow(
                        index: index, lit: lit,
                        blur: CGFloat(MusicLyricsAppearance.springBlurRadius(
                            strength: blurStrength, distance: distance, size: Double(size),
                            browsing: browsing, current: lit)),
                        blurs: blurStrength > 0, motion: wave.motion(for: index),
                        content: row(line, index, current,
                                     index + 1 < lyrics.lines.count ? lyrics.lines[index + 1].time : nil))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { layout.rows[index] = $0 }
                        .onTapGesture { player.seek(to: line.time - store.timeOffset) }
                        .id(index)
                }
                Text(String(format: L.string("lyrics.source"), store.sourceLabel))
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 8)
                // Room under the last line, so it can reach the anchor (Yingxia :165-167).
                Color.clear.frame(height: panelHeight * 0.7)
            }
            .scrollTargetLayout()
            .coordinateSpace(.named(Self.space))
        }
        .scrollPosition($position, anchor: UnitPoint(x: 0.5, y: Self.anchor))
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, geometry in layout.scroll = geometry }
        .onScrollPhaseChange { _, phase in
            layout.phase = phase
            if phase == .interacting, !browsing { withAnimation(.smooth(duration: 0.3)) { browsing = true } }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                     .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        // Once the lines are laid out, as before: set as the view appeared, the position was dropped.
        .task {
            try? await Task.sleep(for: .milliseconds(60))
            if let current { await reach(current, animated: false) }
        }
        .onChange(of: currentIndex, initial: true) { _, index in current = index }
        .onChange(of: current) { _, index in follow(index) }
        // Kept frames of lines out of sight would be wrong at another size: they are measured again as they show.
        .onChange(of: [size, translationSize, spacing, showsTranslation ? 1 : 0]) { layout.rows = [:] }
        // Translation toggle changes every row's height; the scroll
        // offset does not move with it, so the sung line is pushed
        // off the anchor until later lines follow it back (Jack
        // 2026-12-23, standard player; the immersive column
        // re-follows on layout changes, AlohaCodaPlayerSkin
        // viewport onChange). Re-anchor once rows re-measure.
        .onChange(of: showsTranslation) { _, _ in
            guard !browsing, let current else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                await reach(current, animated: false)
            }
        }
    }

    /// The scroll offset that holds line `index` at the anchor, once the line is laid out (Yingxia :195-203).
    private func spot(for index: Int) -> (target: CGFloat, height: CGFloat)? {
        guard let row = layout.rows[index], let scroll = layout.scroll, scroll.containerSize.height > 0 else { return nil }
        let height = panelHeight > 0 ? panelHeight : scroll.containerSize.height + scroll.contentInsets.top + scroll.contentInsets.bottom
        let lowest = -scroll.contentInsets.top
        let highest = max(lowest, scroll.contentSize.height + scroll.contentInsets.bottom - height)
        return (min(highest, max(lowest, row.minY + Self.anchor * (row.height - height))), height)
    }

    /// Brings a line that may not be laid out yet to the anchor (Yingxia :205-213).
    private func reach(_ index: Int, animated: Bool) async {
        if spot(for: index) == nil {
            position.scrollTo(id: index, anchor: .top)
            try? await Task.sleep(for: .milliseconds(60))
        }
        guard let spot = spot(for: index) else { return }
        withAnimation(animated ? .smooth(duration: 0.45) : nil) { position.scrollTo(y: spot.target) }
    }

    /// Brings the line being sung to the anchor: a next line close by moves as a ripple; a seek, or a view
    /// scrolled away by hand, scrolls there in one smooth move instead (Yingxia :215-263).
    private func follow(_ index: Int?) {
        guard let index else { return }
        guard layout.phase != .interacting, layout.phase != .tracking else { return }
        let wasBrowsing = browsing
        if browsing { withAnimation(.smooth(duration: 0.5)) { browsing = false } }
        guard let spot = spot(for: index), let scroll = layout.scroll else {
            Task { await reach(index, animated: true) }
            return
        }
        let target = spot.target, height = spot.height
        let shift = target - scroll.contentOffset.y
        guard abs(shift) > 0.5 else { return }
        if wasBrowsing || abs(shift) > height * 0.75 {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) { position.scrollTo(y: target) }
            return
        }
        let margin = abs(shift) + height * 0.25
        let seen = layout.rows.filter { $0.value.maxY > target - margin && $0.value.minY < target + height + margin }.keys
        var next = wave
        next.generation += 1
        next.shift = shift
        next.anchor = index
        next.start = Date.timeIntervalSinceReferenceDate
        next.before = wave.generation > 0 ? .init(shift: wave.shift, anchor: wave.anchor, start: wave.start, low: wave.low, high: wave.high) : nil
        next.low = max(0, (seen.min() ?? index) - 4)
        next.high = (seen.max() ?? index) + 6
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            position.scrollTo(y: target)
            wave = next
        }
    }
}

/// One line of AlohaSpringLyrics: its size, blur and ripple
/// (Yingxia `MusicSpringLyricRow`, `MusicNowPlayingPanels.swift:265-325`).
@available(iOS 18, *)
private struct AlohaSpringLyricRow: View {
    let index: Int
    let lit: Bool
    let blur: CGFloat
    /// Constant while lines light up and browsing changes, so those changes keep each row's view identity.
    let blurs: Bool
    let motion: AlohaLyricsWave.Motion?
    let content: AnyView
    @State private var appeared = false

    private struct Trigger: Equatable {
        var generation: Int
        var appeared: Bool
    }

    var body: some View {
        Group {
            if blurs {
                content.blur(radius: blur)
            } else {
                content
            }
        }
        .animation(.smooth(duration: 0.5), value: blur)
        // The line coming in swells into place with a little overshoot; the one leaving settles back.
        .scaleEffect(lit ? 1 : 0.97, anchor: .leading)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: lit)
        .keyframeAnimator(initialValue: motion?.offset(at: Date.timeIntervalSinceReferenceDate) ?? 0,
                          trigger: Trigger(generation: motion?.generation ?? -1, appeared: appeared)) { content, offset in
            content.offset(y: offset)
        } keyframes: { _ in
            AlohaLyricsWave.track(motion)
        }
        .onAppear { appeared = true }
        .contentShape(.rect)
    }
}

/// Frames kept between line changes without drawing anything again
/// (Yingxia `MusicLyricsLayout`, `MusicNowPlayingPanels.swift:340-346`).
@available(iOS 18, *)
private final class AlohaLyricsLayout {
    var rows: [Int: CGRect] = [:]
    var scroll: ScrollGeometry?
    var phase: ScrollPhase = .idle
}

/// One move to the next line (Yingxia `MusicLyricsWave`,
/// `MusicNowPlayingPanels.swift:348-425`, verbatim numbers).
private struct AlohaLyricsWave: Equatable {
    var generation = 0
    var shift: CGFloat = 0
    var anchor = 0
    var start: Double = 0
    var low = 0
    var high = -1
    var before: Earlier?

    struct Earlier: Equatable {
        var shift: CGFloat
        var anchor: Int
        var start: Double
        var low: Int
        var high: Int
    }

    static let spring = Spring(response: 0.5, dampingRatio: 0.8)
    static let stagger = 0.05
    static let decay = 1.05
    static let longestWait = 0.4

    struct Motion: Equatable {
        var generation: Int
        var from: CGFloat
        var wait: Double
        var start: Double

        func offset(at time: Double) -> CGFloat {
            let elapsed = time - start
            guard elapsed > wait else { return from }
            return AlohaLyricsWave.spring.value(fromValue: from, toValue: 0, initialVelocity: 0, time: elapsed - wait)
        }
    }

    func motion(for index: Int) -> Motion? {
        guard index >= low && index <= high else { return nil }
        var left: CGFloat = 0
        if let before, index >= before.low && index <= before.high {
            let earlier = Motion(generation: 0, from: before.shift,
                                 wait: Self.wait(index, anchor: before.anchor, shift: before.shift), start: before.start)
            left = earlier.offset(at: start)
        }
        return Motion(generation: generation, from: shift + left, wait: Self.wait(index, anchor: anchor, shift: shift), start: start)
    }

    static func wait(_ index: Int, anchor: Int, shift: CGFloat) -> Double {
        let steps = shift >= 0 ? index - anchor : anchor - index
        guard steps > 0 else { return 0 }
        let wait = stagger * (1 - pow(1 / decay, Double(steps))) / (1 - 1 / decay)
        return min(longestWait, wait)
    }

    static func track(_ motion: Motion?) -> some Keyframes<CGFloat> {
        let now = Date.timeIntervalSinceReferenceDate
        let start = motion?.offset(at: now) ?? 0
        let wait = motion.map { max(0, $0.wait - (now - $0.start)) } ?? 0
        return KeyframeTrack(\CGFloat.self) {
            MoveKeyframe(start)
            LinearKeyframe(start, duration: max(wait, 0.001))
            SpringKeyframe(0, spring: motion == nil ? Spring(duration: 0.001) : spring)
        }
    }
}

/// The standalone lyrics sheet (1.0.48, restored — Yingxia
/// `MusicLyricsView`, `MusicPlayerViews.swift:355-398`): the
/// large panel's lyrics button opens this sheet, not Now Playing
/// (Yingxia `MusicNowPlaying.controls`, `:258`, sets
/// `showsLyrics = true`, presented by `:135`; the lyric line
/// does the same, `:157`). Sheet chrome is Yingxia's
/// `MusicSheet` on iOS (`:814-828`): a NavigationStack with the
/// track title and a Done button. Lines are 22pt with a 15pt
/// translation (`:363-366`); the current line is bold primary,
/// the rest secondary (0.6 when synced — Yingxia
/// `MusicLyricSheetRow`, `MusicWordLyrics.swift:92-129`).
/// The "Choose Lyrics…" picker lives in `LyricsPickerView`
/// (1.0.102, Yingxia `MusicLyricsPicker`); the hand-edit editor
/// stays reachable from the Now Playing "…" menu.
struct LyricsSheetView: View {
    let player: PlayerViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let store = player.lyricsStore {
                    LyricsSheetContent(store: store, player: player)
                } else {
                    LyricsEmptyView(settings: player.themeSettings)
                }
            }
            .navigationTitle(player.currentTrack?.title ?? L.string("lyrics.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("settings.done")) { dismiss() }
                }
            }
        }
    }
}

/// Yingxia `EmptyResults` (`MusicPlayerViews.swift:379`):
/// symbol + title + message, filling the sheet.
private struct LyricsEmptyView: View {
    let settings: PluginSettings

    var body: some View {
        emptyState(symbol: "quote.bubble", title: L.string("lyrics.none"), message: L.string("lyrics.noneMessageSheet"),
                   settings: settings)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The sheet's scrolling lines (Yingxia `MusicLyricLines`,
/// `MusicPlayerViews.swift:440-501`): 22pt lines, 15pt
/// translations, spacing `size * 0.8`, auto-scroll keeping the
/// current line centred, footer "歌词来自 %@" `.caption`
/// tertiary 12pt below the last line, 24pt horizontal / 40pt
/// vertical padding. A Divider and the timing adjuster follow
/// when the lyric is synced (`MusicLyricsView`, `:383-385`).
private struct LyricsSheetContent: View {
    @ObservedObject var store: LyricsStore
    let player: PlayerViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The sheet's line size (22pt), scaled by the listener's
    /// lyrics look (1.0.102, Yingxia `MusicLyricsLook.scale`).
    private var size: CGFloat { 22 * LyricsLook.shared.scale }
    private var translationSize: CGFloat { 15 * LyricsLook.shared.scale }

    /// The line playing now (Yingxia's `currentLyric`).
    private var currentIndex: Int? {
        guard let lyrics = store.lyrics, lyrics.synced else { return nil }
        return store.lineIndex(at: player.currentTime + store.timeOffset)
    }

    var body: some View {
        // Found once per render, handed to each row: a row
        // reading `currentIndex` itself re-ran the linear
        // `lineIndex(at:)` scan per realised line per tick.
        let current = currentIndex
        VStack(spacing: 0) {
            Group {
                if store.isLoading {
                    // Yingxia (`MusicPlayerViews.swift:373-374`):
                    // a bare spinner filling the sheet (Aloha: the Settings loading mark) — no label.
                    AlohaLoadingMark(size: 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let lyrics = store.lyrics {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: size * 0.8 * LyricsLook.shared.lineSpacing) {
                                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                    sheetLine(line, index: index, synced: lyrics.synced, currentIndex: current)
                                        .id(index)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            guard lyrics.synced else { return }
                                            player.seek(to: line.time - store.timeOffset)
                                        }
                                }
                                Text(String(format: L.string("lyrics.source"), store.sourceLabel))
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 12)
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 40)
                        }
                        .task {
                            // Yingxia (`MusicPlayerViews.swift:484-485`):
                            // settle on the current line once laid out.
                            try? await Task.sleep(for: .milliseconds(60))
                            if let index = currentIndex { proxy.scrollTo(index, anchor: .center) }
                        }
                        .onChange(of: currentIndex) { _, index in
                            guard let index else { return }
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                                proxy.scrollTo(index, anchor: .center)
                            }
                        }
                    }
                } else {
                    LyricsEmptyView(settings: player.themeSettings)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if store.lyrics?.synced == true {
                Divider()
                LyricsTimeAdjustRow(store: store)
                    .padding(.vertical, 10)
            }
        }
    }

    /// One line (Yingxia `MusicLyricSheetRow`,
    /// `MusicWordLyrics.swift:92-129`): the current line bold
    /// primary, the rest semibold secondary (0.6 when synced);
    /// a translation under it in 15pt regular secondary; a
    /// word-timed current line highlights its current word.
    /// (1.0.102) The look's face, scale and colours apply here
    /// too: the sung colour for the current line, the
    /// other-lines colour for the rest, the highlight colour for
    /// the word being sung.
    @ViewBuilder
    private func sheetLine(_ line: LyricLine, index: Int, synced: Bool, currentIndex: Int?) -> some View {
        let isCurrent = currentIndex == index
        let look = LyricsLook.shared
        let sung = look.sung(.primary)
        let dimmed = look.upcoming(.secondary.opacity(synced ? 0.6 : 1))
        VStack(alignment: .leading, spacing: 4) {
            AlohaLyricMainText(
                text: store.displayText(line.text.isEmpty ? "♪" : line.text),
                syllables: synced ? line.words.enumerated().map { offset, word in
                    let end = word.endTime ?? (offset + 1 < line.words.count ? line.words[offset + 1].time : line.endTime ?? word.time)
                    return AlohaLyricSyllable(text: store.displayText(word.text), startTime: word.time, endTime: max(end, word.time))
                } : [],
                isActive: isCurrent || !synced,
                size: size, weight: isCurrent ? .bold : .semibold,
                lit: sung, dim: dimmed,
                lyricTime: player.currentTime + store.timeOffset,
                playing: player.isPlaying, revision: 0)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let translation = line.translation, !translation.isEmpty {
                Text(store.displayText(translation))
                    .font(look.font(size: translationSize, weight: .regular))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// NOTE (1.0.42): the standalone lyrics page (`MusicLyricsView`) that used to live here was deleted —
// it had zero call sites (the lyrics live in the Now Playing panel, `LyricsPanelView`), and its
// "选择歌词…" button opened the editor under the candidate picker's label while no picker exists
// (Yingxia `MusicLyricsPicker` is still unported — see the 1.0.42 gap note). The editor stays
// reachable from the Now Playing "…" menu.
// (1.0.48) Restored as `LyricsSheetView` above: the large panel's lyrics button opens this sheet
// (Yingxia `MusicLyricsView`), not Now Playing.
// (1.0.102) The picker is ported now (`LyricsPickerView`, Yingxia `MusicLyricsPicker`) and the
// "Choose Lyrics…" entry in the "…" menu opens it; the editor keeps its own menu entry.

// MARK: - Lyric time adjust

/// The "歌词时间…" adjuster (Yingxia `MusicLyricsTiming`,
/// `MusicPlayerViews.swift:699-718`): ±0.5 s steps and a reset.
/// The offset shifts which line is current (and where a tap seeks).
/// The step buttons are glass capsules (`controlButton`); the
/// offset reads `.callout` medium monospaced secondary, 110pt
/// wide; Reset only shows while an offset is set.
struct LyricsTimeAdjustRow: View {
    @ObservedObject var store: LyricsStore

    var body: some View {
        HStack(spacing: 12) {
            Button {
                store.adjustTimeOffset(by: -0.5)
            } label: {
                Label(L.string("lyrics.later"), systemImage: "minus")
            }
            .buttonStyle(GlassButtonStyle())
            Text(offsetLabel)
                .font(.callout.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 110)
            Button {
                store.adjustTimeOffset(by: 0.5)
            } label: {
                Label(L.string("lyrics.earlier"), systemImage: "plus")
            }
            .buttonStyle(GlassButtonStyle())
            if store.timeOffset != 0 {
                Button(L.string("lyrics.timeReset")) {
                    store.resetTimeOffset()
                }
                .buttonStyle(GlassButtonStyle())
            }
        }
        .labelStyle(.titleAndIcon)
        .frame(maxWidth: .infinity)
    }

    private var offsetLabel: String {
        // Yingxia `MusicLyricsTiming`
        // (`MusicPlayerViews.swift:708`): "Lyrics in sync" at
        // zero — the key exists (`lyrics.inSync`, matching
        // Yingxia's zh "歌词未调整").
        if store.timeOffset == 0 { return L.string("lyrics.inSync") }
        return String(format: "%+.1f s", store.timeOffset)
    }
}

/// The lyrics' timing on Now Playing (Yingxia `MusicLyricsTimingBar`, `App/MusicLyricsPicker.swift:461-516`),
/// opened from the "…" menu and gone again by itself, so it never sits over the lines: the lines earlier or
/// later by half a second, kept for the song, and Reset once they moved. It goes after four seconds without
/// a press, or as soon as the lyrics are scrolled or tapped.
struct LyricsTimingBar: View {
    @ObservedObject var store: LyricsStore
    @Binding var isPresented: Bool
    /// Counts presses, so each one starts the four seconds again.
    @State private var presses = 0

    var body: some View {
        HStack(spacing: 2) {
            step("minus", label: "lyrics.later", by: -0.5)
            VStack(spacing: 1) {
                Text(L.string("lyrics.timing.title")).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.6))
                Text(offset).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText(value: store.timeOffset))
            }
            .lineLimit(1)
            .frame(minWidth: 86)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(store.timeOffset == 0 ? L.string("lyrics.inSync") : offset)
            step("plus", label: "lyrics.earlier", by: 0.5)
            if store.timeOffset != 0 {
                Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 22).padding(.horizontal, 2)
                button("arrow.counterclockwise", label: "lyrics.timeReset") { store.resetTimeOffset() }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .frame(height: 52)
        .glassSurface(.regular, in: Capsule())
        .animation(.smooth(duration: 0.25), value: store.timeOffset)
        .task(id: presses) {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth) { isPresented = false }
        }
    }

    private var offset: String {
        store.timeOffset == 0 ? "0.0 s" : String(format: "%+.1f s", store.timeOffset)
    }

    private func step(_ symbol: String, label: String, by seconds: Double) -> some View {
        button(symbol, label: label) { store.adjustTimeOffset(by: seconds) }
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            presses += 1
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                .frame(width: 42, height: 42).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string(label))
    }
}

// MARK: - Mirror editor

/// Paste or correct the lyric for one track. Saving stores it as
/// the track's mirrored lyric (it wins over the online lyric);
/// "Restore online" deletes the mirror.
struct LyricsEditorView: View {
    @ObservedObject var store: LyricsStore
    let track: PlaylistTrack
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isLoading = true
    @State private var messageKey: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isLoading {
                    HStack(spacing: 8) { AlohaLoadingMark(size: 20); Text(L.string("lyrics.loading")) }
                        .padding()
                } else {
                    TextEditor(text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        // The editor shows the theme canvas
                        // behind it (Jack 2026-12-24), not
                        // its own system background.
                        .scrollContentBackground(.hidden)
                        .padding(4)
                }
                if let messageKey {
                    Text(L.string(messageKey))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }
            }
            // Whole page in the colour theme (Jack
            // 2026-12-24): theme canvas + glow behind
            // the editor, theme accent tint.
            .settingsGlassPage(store: store.settingsStore)
            .navigationTitle(L.string("lyrics.editorTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("lyrics.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("lyrics.save")) {
                        Task {
                            do {
                                try await store.saveMirror(text, for: track)
                                messageKey = "lyrics.saved"
                                dismiss()
                            } catch {
                                messageKey = "lyrics.saveFailed"
                            }
                        }
                    }
                    .disabled(isLoading)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(L.string("lyrics.restoreOnline")) {
                        Task {
                            do {
                                try await store.removeMirror(for: track)
                                messageKey = "lyrics.restored"
                                dismiss()
                            } catch {
                                messageKey = "lyrics.saveFailed"
                            }
                        }
                    }
                    .disabled(isLoading)
                }
            }
            .task {
                text = await store.editorText(for: track)
                isLoading = false
            }
        }
    }
}
