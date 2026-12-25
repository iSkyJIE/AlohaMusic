import Charts
import SwiftUI
import UIKit

// MARK: - 听歌报告 (Coda 0.1.7 port, Jack 2026-12-12;
// rechecked element by element 2026-12-14)
//
// Ported from Wow-CaiCai/Coda 0.1.7:
// - model/period/buckets/listenerType/durationText:
//   Core/Models/ListeningReport.swift:1-259
// - page (header/period picker/stepper/hero/trend/hours/
//   top songs/top artists/providers/footer):
//   Features/Pages/ListeningReportView.swift:1-675
// - share sheet/card: Features/Pages/
//   ListeningReportShareCard.swift:1-276 (brand text Aloha)
// - event/log/recorder/accumulator:
//   Core/Storage/ListeningLog.swift:9-30,109-206,
//   Core/Player/LocalPlaybackHistory.swift:120-188,
//   Core/Player/PlaybackListeningAccumulator.swift:1-24
// Exact layout/copy/data (Jack 2026-12-13): spacing/radius/
// type tokens Theme.swift:36-94 (section 20, component 16,
// control 12, small 8, tight 4, group 24; panel 20,
// artist 12, standard 8; pageTitle largeTitle.bold,
// sectionTitle title2.semibold, trackTitle body.medium,
// secondary subheadline, caption footnote), hero
// ListeningReportView.swift:317-411 (padding 22, radius 28,
// minutes 64 heavy rounded, stats radius 16, share 44),
// gradient :413-444, empty state Cards.swift:195-217
// (icon 40 tertiary), pressable ButtonStyles.swift:62-72,
// 80-88,106-179,242-249, artwork palette
// ArtworkPalette.swift:6-121, cover placeholder
// ImageCache.swift:473-482, provider palette/shortName
// MusicProviderStyle.swift:5-10 + PlatformRegistry.swift:
// 78-99 (descriptor, gray fallback).
// Adaptations (Aloha has no Coda Track/provider/device sync):
// track = PlaylistTrack keyed by PlaybackHistoryStore.trackKey,
// provider = effectiveSource (descriptor palette/shortName
// when that platform plugin is installed, else Coda gray
// fallback + Aloha source name — stated gap), single device
// only (no multi-device picker/sync — stated gap), artist =
// PlaylistTrack.artist whole string (no artists array —
// stated gap). Only colour changes for Aloha's theme:
// Coda accent/accentDeep/accentGradient -> theme accent /
// backdropDark gradient, quaternary card/step fills ->
// theme panel at Coda's opacities, page canvas ThemeBackdrop,
// share brand Aloha. Sizes/frames/copy/data stay Coda's.
// Copy is Coda's Chinese verbatim in zh-Hans; the other
// four interface languages are Aloha translations keyed
// `report.*` in Localizable.strings (Coda ships no report
// translations — its en.lproj has none of these strings).
// Existing local play history seeds the log once (each deduped
// entry = one listen at playedAt, seconds = saved position);
// new plays record real heard seconds from then on.

struct AlohaListeningEvent: Codable, Hashable, Identifiable {
    let id: UUID
    let trackKey: String
    let startedAt: Date
    var seconds: TimeInterval
    let duration: TimeInterval
    private enum CodingKeys: String, CodingKey {
        case id, trackKey = "t", startedAt = "at", seconds = "s", duration = "d"
    }
    var countsAsPlay: Bool {
        let threshold = duration > 0 ? min(30, max(duration / 2, AlohaListeningLog.minimumSeconds)) : 30
        return seconds >= threshold
    }
}

@MainActor
final class AlohaListeningLog: ObservableObject {
    static let shared = AlohaListeningLog()
    nonisolated static let minimumSeconds: TimeInterval = 5
    @Published private(set) var events: [AlohaListeningEvent] = []
    @Published private(set) var tracks: [String: PlaylistTrack] = [:]
    @Published private(set) var isLoaded = false
    private var directory: URL?
    private var seeded = false
    private var writing: Task<Void, Never>?
    /// Plays recorded before the saved log is read (the player
    /// records long before this page is first opened): queued
    /// and applied after load, never written over the saved
    /// log (Coda ListeningLog.swift:143-206 pending queue).
    private enum Operation {
        case upsert(AlohaListeningEvent, PlaylistTrack)
        case clear
    }
    private var pending: [Operation] = []
    private var loading = false

    private struct Snapshot: Codable {
        var seeded = false
        var tracks: [PlaylistTrack] = []
        var events: [AlohaListeningEvent] = []
    }
    private var file: URL? { directory?.appendingPathComponent("listening-log.json") }

    func configure(directory: URL) {
        if self.directory == nil { self.directory = directory }
    }

    func load(historyStore: PlaybackHistoryStore?) async {
        if isLoaded || loading { return }
        loading = true
        defer { loading = false }
        if let file, let data = try? Data(contentsOf: file),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            seeded = snap.seeded
            tracks = Dictionary(snap.tracks.map { (PlaybackHistoryStore.trackKey($0), $0) },
                                uniquingKeysWith: { _, new in new })
            events = snap.events.sorted { $0.startedAt < $1.startedAt }
        }
        var seededNow = false
        if !seeded, let historyStore {
            // One-time seed from local play history (deduped,
            // newest 50): playedAt + saved position.
            for entry in await historyStore.recent(limit: PlaybackHistoryStore.maxEntries) {
                guard let track = entry.track, entry.lastPositionSeconds >= Self.minimumSeconds else { continue }
                let key = PlaybackHistoryStore.trackKey(track)
                tracks[key] = track
                events.append(AlohaListeningEvent(
                    id: UUID(), trackKey: key, startedAt: entry.playedAt,
                    seconds: entry.lastPositionSeconds,
                    duration: track.durationSeconds ?? 0))
            }
            events.sort { $0.startedAt < $1.startedAt }
            seeded = true
            seededNow = true
        }
        for operation in pending {
            switch operation {
            case .upsert(let event, let track): apply(event, track: track)
            case .clear: events = []; tracks = [:]; seeded = true
            }
        }
        let changed = !pending.isEmpty
        pending = []
        isLoaded = true
        if changed || seededNow { save() }
    }

    private func apply(_ event: AlohaListeningEvent, track: PlaylistTrack) {
        tracks[event.trackKey] = track
        if let i = events.lastIndex(where: { $0.id == event.id }) {
            events[i].seconds = max(events[i].seconds, event.seconds)
        } else if events.last.map({ $0.startedAt <= event.startedAt }) ?? true {
            events.append(event)
        } else {
            events.append(event)
            events.sort { $0.startedAt < $1.startedAt }
        }
    }

    func record(_ event: AlohaListeningEvent, track: PlaylistTrack) {
        guard event.seconds >= Self.minimumSeconds else { return }
        guard isLoaded else { pending.append(.upsert(event, track)); return }
        apply(event, track: track)
        save()
    }

    func clear() {
        guard isLoaded else { pending = [.clear]; return }
        events = []; tracks = [:]; seeded = true
        save()
    }

    private func save() {
        guard let file else { return }
        let used = Set(events.map(\.trackKey))
        let snap = Snapshot(seeded: seeded,
                            tracks: tracks.filter { used.contains($0.key) }.map(\.value),
                            events: events)
        let previous = writing
        writing = Task.detached(priority: .utility) {
            await previous?.value
            guard let data = try? JSONEncoder().encode(snap) else { return }
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
}

/// Coda PlaybackListeningAccumulator (verbatim logic).
struct AlohaListeningAccumulator {
    private var position: TimeInterval?
    private var uptime: TimeInterval?
    private var advancing = false
    private(set) var seconds: TimeInterval = 0
    mutating func sample(position next: TimeInterval, advancing nextAdvancing: Bool, uptime now: TimeInterval) {
        defer {
            position = next.isFinite && next >= 0 ? next : nil
            uptime = now.isFinite ? now : nil
            advancing = nextAdvancing
        }
        guard advancing, let position, let uptime, next.isFinite, now.isFinite else { return }
        let mediaDelta = next - position, elapsed = now - uptime
        guard elapsed > 0, mediaDelta >= 0, mediaDelta <= elapsed * 1.25 + 0.5 else { return }
        seconds += min(mediaDelta, elapsed)
    }
    mutating func discontinuity() { position = nil; uptime = nil; advancing = false }
}

/// Coda LocalHistoryRecorder, listening-log half only
/// (Aloha history recording already exists in the player).
@MainActor
final class AlohaListeningRecorder {
    static let logInterval: TimeInterval = 30
    private var track: PlaylistTrack?
    private var listening = AlohaListeningAccumulator()
    private var event: AlohaListeningEvent?
    private var loggedSeconds: TimeInterval = 0

    func sample(track current: PlaylistTrack?, position: TimeInterval, advancing: Bool) {
        guard let current else { finish(); return }
        if track.map(PlaybackHistoryStore.trackKey) != PlaybackHistoryStore.trackKey(current) {
            finish()
            track = current
            listening = AlohaListeningAccumulator()
            event = nil
            loggedSeconds = 0
        }
        listening.sample(position: position, advancing: advancing,
                         uptime: ProcessInfo.processInfo.systemUptime)
        guard listening.seconds >= 0.25 else { return }
        if event == nil {
            event = AlohaListeningEvent(
                id: UUID(), trackKey: PlaybackHistoryStore.trackKey(current),
                startedAt: .now, seconds: 0, duration: current.durationSeconds ?? 0)
        }
        if listening.seconds - loggedSeconds >= Self.logInterval { logListening() }
    }
    func discontinuity() { listening.discontinuity() }
    func checkpoint() { logListening() }
    func finish() {
        logListening()
        track = nil
        event = nil
    }
    private func logListening() {
        guard let track, var event, listening.seconds > loggedSeconds else { return }
        event.seconds = listening.seconds
        self.event = event
        loggedSeconds = listening.seconds
        AlohaListeningLog.shared.record(event, track: track)
    }
}

// MARK: - Report model (Coda ListeningReport.swift)

enum AlohaReportPeriod: String, CaseIterable, Identifiable, Hashable {
    case week, month, year, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .week: return L.string("report.period.week")
        case .month: return L.string("report.period.month")
        case .year: return L.string("report.period.year")
        case .all: return L.string("report.period.all")
        }
    }
    func interval(offset: Int, now: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        let component: Calendar.Component
        switch self {
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        case .all: return nil
        }
        guard let shifted = calendar.date(byAdding: component, value: -offset, to: now) else { return nil }
        return calendar.dateInterval(of: component, for: shifted)
    }
    func label(offset: Int, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let interval = interval(offset: offset, now: now, calendar: calendar) else {
            return L.string("report.label.allTime")
        }
        switch (self, offset) {
        case (.week, 0): return L.string("report.label.thisWeek")
        case (.week, 1): return L.string("report.label.lastWeek")
        case (.month, 0): return L.string("report.label.thisMonth")
        case (.year, 0): return L.string("report.label.thisYear")
        default: break
        }
        let start = interval.start
        let year = calendar.component(.year, from: start)
        switch self {
        case .week:
            let end = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
            var format = Date.FormatStyle(calendar: calendar).month(.defaultDigits).day()
            format.locale = Locale(identifier: AppLanguage.resolvedLanguage())
            return "\(start.formatted(format)) – \(end.formatted(format))"
        case .month:
            return String(format: L.string("report.label.monthYear"),
                          year, calendar.component(.month, from: start))
        case .year: return String(format: L.string("report.label.year"), year)
        case .all: return L.string("report.label.allTime")
        }
    }
}

struct AlohaListeningReport {
    struct SongRank: Identifiable {
        let track: PlaylistTrack
        var plays: Int
        var seconds: TimeInterval
        var id: String { PlaybackHistoryStore.trackKey(track) }
    }
    struct ArtistRank: Identifiable {
        let name: String
        var plays: Int
        var seconds: TimeInterval
        var coverURL: String?
        var id: String { name }
    }
    struct Bucket: Identifiable {
        let start: Date
        let label: String
        var seconds: TimeInterval
        var id: Date { start }
    }
    struct ProviderShare: Identifiable {
        // Real platform id (qq/netease/kugou/...), not
        // PlaylistSource: plugin tracks all carry source
        // .ext, so bucketing by effectiveSource collapsed
        // every platform into one "扩展" share and the
        // section never showed (Jack 2026-12-13). Coda
        // buckets by track.provider (ListeningReport.swift).
        let provider: String
        var seconds: TimeInterval
        var id: String { provider }
        var name: String {
            switch provider {
            case "youtube": return "YouTube"
            case "spotify": return "Spotify"
            case "qq", "aloha-qq": return L.string("music.platform.qq")
            case "netease", "aloha-netease": return L.string("music.platform.netease")
            case "kuwo": return L.string("music.platform.kuwo")
            case "migu": return L.string("music.platform.migu")
            case "kugou": return L.string("report.provider.kugou")
            case "bodian": return L.string("report.provider.bodian")
            case "qishui": return L.string("report.provider.qishui")
            case "ext": return L.string("music.platform.ext")
            default: return provider
            }
        }
        /// Platform id for a track: plugin provider from
        /// catalogIDs[.ext] ("provider\u{1}id") or the
        /// "plugin:provider:id" videoId, else its source.
        static func providerID(for track: PlaylistTrack) -> String {
            if let ext = track.catalogIDs?[.ext],
               let provider = ext.split(separator: "\u{1}").first, !provider.isEmpty {
                return String(provider)
            }
            if track.videoId.hasPrefix("plugin:") {
                let parts = track.videoId.split(separator: ":", maxSplits: 2)
                if parts.count == 3, !parts[1].isEmpty { return String(parts[1]) }
            }
            return track.effectiveSource.rawValue
        }
    }
    enum BucketUnit { case day, month, year }

    let period: AlohaReportPeriod
    let totalSeconds: TimeInterval
    let plays: Int
    let songCount: Int
    let artistCount: Int
    let activeDays: Int
    let longestStreak: Int
    let songs: [SongRank]
    let artists: [ArtistRank]
    let buckets: [Bucket]
    let bucketUnit: BucketUnit
    let hours: [TimeInterval]
    let providers: [ProviderShare]
    let peakDay: (date: Date, seconds: TimeInterval)?

    var isEmpty: Bool { totalSeconds <= 0 }
    var minutes: Int { Int((totalSeconds / 60).rounded()) }
    var busiestHour: Int? {
        guard let max = hours.max(), max > 0 else { return nil }
        return hours.firstIndex(of: max)
    }

    init(events allEvents: [AlohaListeningEvent], tracks: [String: PlaylistTrack],
         period: AlohaReportPeriod, offset: Int, now: Date = .now,
         calendar: Calendar = .current) {
        self.period = period
        let interval = period.interval(offset: offset, now: now, calendar: calendar)
        let events = allEvents.filter { event in
            tracks[event.trackKey] != nil && (interval.map { $0.contains(event.startedAt) } ?? true)
        }
        totalSeconds = events.reduce(0) { $0 + $1.seconds }
        plays = events.filter(\.countsAsPlay).count

        var songs: [String: SongRank] = [:]
        var artists: [String: ArtistRank] = [:]
        var providers: [String: TimeInterval] = [:]
        var hours = [TimeInterval](repeating: 0, count: 24)
        var days: [Date: TimeInterval] = [:]
        for event in events {
            guard let track = tracks[event.trackKey] else { continue }
            let play = event.countsAsPlay ? 1 : 0
            songs[event.trackKey, default: SongRank(track: track, plays: 0, seconds: 0)].plays += play
            songs[event.trackKey]?.seconds += event.seconds
            if let name = track.artist, !name.isEmpty {
                artists[name, default: ArtistRank(name: name, plays: 0, seconds: 0)].plays += play
                artists[name]?.seconds += event.seconds
            }
            providers[ProviderShare.providerID(for: track), default: 0] += event.seconds
            hours[calendar.component(.hour, from: event.startedAt)] += event.seconds
            days[calendar.startOfDay(for: event.startedAt), default: 0] += event.seconds
        }
        let rankedSongs = songs.values.sorted { ($0.plays, $0.seconds) > ($1.plays, $1.seconds) }
        self.songs = rankedSongs
        songCount = songs.count
        var artistCovers: [String: String] = [:]
        for song in rankedSongs {
            guard let cover = song.track.coverURLString, let name = song.track.artist,
                  !name.isEmpty, artistCovers[name] == nil else { continue }
            artistCovers[name] = cover
        }
        self.artists = artists.values.map { artist in
            var artist = artist
            artist.coverURL = artistCovers[artist.name]
            return artist
        }.sorted { ($0.plays, $0.seconds) > ($1.plays, $1.seconds) }
        artistCount = artists.count
        self.providers = providers.map { ProviderShare(provider: $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
        self.hours = hours

        let activeDates = days.filter { $0.value >= 60 }.keys.sorted()
        activeDays = activeDates.count
        var longest = 0, run = 0
        var previous: Date?
        for day in activeDates {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day { run += 1 } else { run = 1 }
            longest = max(longest, run)
            previous = day
        }
        longestStreak = longest
        peakDay = days.max { $0.value < $1.value }.map { ($0.key, $0.value) }

        let span: DateInterval? = interval ?? events.map(\.startedAt).min().map { first in
            DateInterval(start: first, end: max(now, first))
        }
        let unit: BucketUnit
        switch period {
        case .week, .month: unit = .day
        case .year: unit = .month
        case .all:
            let years = span.map { calendar.dateComponents([.year], from: $0.start, to: $0.end).year ?? 0 } ?? 0
            unit = years >= 2 ? .year : .month
        }
        bucketUnit = unit
        buckets = Self.buckets(events: events, span: span, unit: unit, calendar: calendar)
    }

    private static func buckets(events: [AlohaListeningEvent], span: DateInterval?,
                                unit: BucketUnit, calendar: Calendar) -> [Bucket] {
        guard let span else { return [] }
        let component: Calendar.Component
        switch unit {
        case .day: component = .day
        case .month: component = .month
        case .year: component = .year
        }
        var result: [Bucket] = []
        var index: [Date: Int] = [:]
        guard var cursor = calendar.dateInterval(of: component, for: span.start)?.start else { return [] }
        while cursor < span.end, result.count < 400 {
            index[cursor] = result.count
            let label: String
            switch unit {
            case .day: label = "\(calendar.component(.day, from: cursor))"
            case .month: label = String(format: L.string("report.bucket.month"),
                                         calendar.component(.month, from: cursor))
            case .year: label = "\(calendar.component(.year, from: cursor))"
            }
            result.append(Bucket(start: cursor, label: label, seconds: 0))
            guard let next = calendar.date(byAdding: component, value: 1, to: cursor) else { break }
            cursor = next
        }
        for event in events {
            guard let start = calendar.dateInterval(of: component, for: event.startedAt)?.start,
                  let i = index[start] else { continue }
            result[i].seconds += event.seconds
        }
        return result
    }

    var listenerType: (title: String, detail: String)? {
        guard let hour = busiestHour else { return nil }
        let title: String
        switch hour {
        case 0..<5: title = L.string("report.listener.lateNight")
        case 5..<9: title = L.string("report.listener.earlyMorning")
        case 9..<12: title = L.string("report.listener.morningFocus")
        case 12..<14: title = L.string("report.listener.middayRelax")
        case 14..<18: title = L.string("report.listener.afternoon")
        case 18..<22: title = L.string("report.listener.evening")
        default: title = L.string("report.listener.nightOwl")
        }
        return (title, String(format: L.string("report.listener.detail"), hour))
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes >= 60 {
            let hours = minutes / 60, rest = minutes % 60
            return rest == 0
                ? String(format: L.string("report.duration.hours"), hours)
                : String(format: L.string("report.duration.hoursMinutes"), hours, rest)
        }
        return String(format: L.string("report.duration.minutes"), minutes)
    }
}

// MARK: - Page (Coda ListeningReportView.swift)

struct AlohaListeningReportView: View {
    @ObservedObject var viewModel: AlohaViewModel
    /// Observed directly so a colour-theme change recolours
    /// this page at once (same as the library page).
    @ObservedObject private var settingsStore: PluginSettingsStore

    init(viewModel: AlohaViewModel) {
        self.viewModel = viewModel
        _settingsStore = ObservedObject(wrappedValue: viewModel.settingsStore)
    }
    @StateObject private var language = LanguageRefresh()
    @ObservedObject private var log = AlohaListeningLog.shared
    @State private var period: AlohaReportPeriod = .month
    @State private var offset = 0
    @State private var sharing = false
    @State private var confirmsClear = false
    @State private var palette: AlohaReportArtworkColors?
    @ObservedObject private var pluginManager = AlohaPluginManager.shared

    private var accent: Color { settingsStore.settings.themeAccent }
    private var panel: Color { settingsStore.settings.themePanel }
    /// Coda ReportGradient.fallback (ListeningReportView.swift:
    /// 415-416): accentDeep + deep secondary; theme colours.
    private var fallbackPalette: AlohaReportArtworkColors {
        AlohaReportArtworkColors(primary: accent,
                                 secondary: settingsStore.settings.themePalette.backdropDark)
    }
    private var heroPalette: AlohaReportArtworkColors { palette ?? fallbackPalette }
    /// Coda Theme.accentGradient (Theme.swift:36-39), theme colours.
    private var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, settingsStore.settings.themePalette.backdropDark],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Coda PhonePageLayout (GlassTabBar.swift:29-40): phone
    /// idiom or a compact window (width < 760) gets
    /// the phone layout; Aloha reads compact from the size
    /// class. Inset phone 20, pad 24 (Theme.swift:63-64,97-99;
    /// compactWidth 760 at GlassTabBar.swift:41-42).
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var phoneLayout: Bool {
        UIDevice.current.userInterfaceIdiom == .phone || sizeClass == .compact
    }
    private var contentInset: CGFloat { phoneLayout ? 20 : 24 }
    private var report: AlohaListeningReport {
        AlohaListeningReport(events: log.events, tracks: log.tracks, period: period, offset: offset)
    }
    private var oldestOffset: Int {
        guard period != .all, let first = log.events.first?.startedAt,
              let current = period.interval(offset: 0)?.start else { return 0 }
        let component: Calendar.Component = period == .week ? .weekOfYear : period == .month ? .month : .year
        let start = Calendar.current.dateInterval(of: component, for: first)?.start ?? first
        let value = Calendar.current.dateComponents([component], from: start, to: current).value(for: component) ?? 0
        return max(0, value)
    }
    private var periodLabel: String { period.label(offset: offset) }

    var body: some View {
        let report = report
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(report)
                if !log.isLoaded {
                    AlohaLoadingMark(size: 28).frame(maxWidth: .infinity, minHeight: 320)
                } else if report.isEmpty {
                    // Coda EmptyStateView (Cards.swift:195-217):
                    // icon 40 tertiary, title headline, subtitle
                    // subheadline secondary.
                    VStack(spacing: 16) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 40)).foregroundStyle(.tertiary)
                        VStack(spacing: 8) {
                            Text(L.string("report.empty.title")).font(.headline)
                            Text(L.string("report.empty.detail"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(minHeight: 320)
                } else {
                    AlohaReportHero(report: report, label: periodLabel,
                                    palette: heroPalette) { sharing = true }
                    trendCard(report)
                    hoursCard(report)
                    topSongs(report)
                    topArtists(report)
                    // ListeningReportView:54: platform
                    // distribution only with more than one
                    // platform (a single 100% share is not
                    // shown).
                    if report.providers.count > 1 { providersCard(report) }
                    Text(L.string("report.footer"))
                        .font(.caption).foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, contentInset)
            .padding(.top, 16)
            // Coda PlayerClearanceSpacer (Navigation.swift:682-705)
            // breathing margin; Aloha player strip via alohaPlayerInset.
            .padding(.bottom, 8)
        }
        .background { ThemeBackdrop(settings: settingsStore.settings) }
        .tint(accent)
        .alohaPlayerInset(player: viewModel.player)
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .task { await log.load(historyStore: viewModel.historyStore) }
        .task(id: report.songs.first?.track.coverURLString) {
            await loadPalette(report.songs.first?.track.coverURLString)
        }
        .onChange(of: period) { _ in offset = 0 }
        .sheet(isPresented: $sharing) {
            AlohaReportShareSheet(report: report, label: periodLabel, accent: accent, palette: heroPalette, settings: settingsStore.settings)
        }
        .confirmationDialog(L.string("report.clear.title"), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(L.string("sources.clear"), role: .destructive) { log.clear() }
        } message: {
            Text(L.string("report.clear.message"))
        }
    }

    private func header(_ report: AlohaListeningReport) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.string("coda.listeningReport")).font(.largeTitle.bold())
                    Text(L.string("report.subtitle")).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { sharing = true } label: { iconLabel("square.and.arrow.up") }
                    .buttonStyle(AlohaReportPressableStyle())
                    .disabled(report.isEmpty).opacity(report.isEmpty ? 0.4 : 1)
                    .accessibilityLabel(L.string("report.share"))
                Menu {
                    Button(role: .destructive) { confirmsClear = true } label: {
                        Label(L.string("report.clearRecord"), menuIcon: "trash")
                    }
                    .disabled(log.events.isEmpty)
                } label: { iconLabel("ellipsis") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.string("coda.moreActions"))
            }
            .foregroundStyle(.primary)
            Picker(L.string("report.periodPicker"), selection: $period) {
                ForEach(AlohaReportPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
            if period != .all {
                HStack(spacing: 8) {
                    stepButton("chevron.backward", label: L.string("report.previous"), enabled: offset < oldestOffset) { offset += 1 }
                    Text(periodLabel).font(.headline).monospacedDigit().frame(minWidth: 120)
                        .contentTransition(.numericText())
                    stepButton("chevron.forward", label: L.string("report.next"), enabled: offset > 0) { offset -= 1 }
                    Spacer(minLength: 0)
                    if offset > 0 {
                        Button(L.string("report.backToNow")) { offset = 0 }
                            .font(.subheadline.weight(.medium)).foregroundStyle(accent)
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .zIndex(1) // Coda aboveHorizontalScroller (ScenePreservingScrollView.swift:163-165)
    }

    // Coda ReportIconLabel (ListeningReportView.swift:282-297):
    // 40 glass circle; icon primary (Coda header .primary).
    private func iconLabel(_ icon: String) -> some View {
        Image(systemName: icon).font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: 40, height: 40)
            .glassSurface(.regular.interactive(), in: Circle())
            .contentShape(Circle())
    }
    // Coda stepButton (:166-183): 32 quaternary-0.6 circle
    // (theme panel), standard animation, pressable.
    private func stepButton(_ icon: String, label: String, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.25)) { action() } } label: {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(panel.opacity(0.6)))
                .contentShape(Circle())
        }
        .buttonStyle(AlohaReportPressableStyle())
        .disabled(!enabled).opacity(enabled ? 1 : 0.35).accessibilityLabel(label)
    }

    // Coda loadPalette (:270-278) + ArtworkPalette.extract.
    private func loadPalette(_ cover: String?) async {
        guard let cover, let url = URL(string: cover),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else {
            palette = nil
            return
        }
        let colors = AlohaReportArtworkPalette.extract(from: image, cacheKey: url.absoluteString)
        withAnimation(.easeInOut(duration: 0.25)) { palette = colors }
    }

    private func card<Content: View>(padding: CGFloat = 16,
                                     @ViewBuilder content: () -> Content) -> some View {
        content().padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(panel.opacity(0.45)))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func cover(_ string: String?, size: CGFloat, radius: CGFloat) -> some View {
        CachedCoverImage(url: string.flatMap(URL.init(string:))) {
            $0.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Rectangle().fill(panel.opacity(0.5))
                Image(systemName: "music.note")
                    .font(.system(size: 20, weight: .medium))
                    // Theme panel replaces Coda .quaternary
                    // (ImageCache:473-482), as in the library.
                    .foregroundStyle(panel)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func topSongs(_ report: AlohaListeningReport) -> some View {
        let songs = Array(report.songs.prefix(10))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(L.string("report.topSongs")).font(.title2.weight(.semibold))
                Spacer()
                Button {
                    viewModel.player.playLocalTracks(songs.map(\.track), at: 0)
                } label: {
                    Label(L.string("player.play"), systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Capsule().fill(accent.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(AlohaReportPressableStyle())
                .foregroundStyle(accent)
            }
            .zIndex(1)
            card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button {
                            viewModel.player.playLocalTracks(songs.map(\.track), at: index)
                        } label: { songRow(rank: index + 1, song: song, featured: index == 0) }
                            .buttonStyle(.plain)
                            // Jack 2026-12-22: 音乐库页面统一
                            // 菜单 — the same Coda song menu
                            // as every other song row
                            // (TrackList.swift:545-622).
                            // Coda's own report rows carry
                            // no menu; this is his unify
                            // instruction, stated.
                            .alohaSongMenu(spec: AlohaHostSongMenu(
                                track: song.track, viewModel: viewModel,
                                play: {
                                    viewModel.player.playLocalTracks(
                                        songs.map(\.track), at: index)
                                }).spec) {
                                viewModel.player.playLocalTracks(
                                    songs.map(\.track), at: index)
                            }
                        if index < songs.count - 1 {
                            Divider().padding(.leading, index == 0 ? 116 : 96)
                        }
                    }
                }
            }
        }
    }

    private func songRow(rank: Int, song: AlohaListeningReport.SongRank, featured: Bool) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.system(size: featured ? 22 : 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                .frame(width: 28)
            cover(song.track.coverURLString, size: featured ? 64 : 44, radius: featured ? 12 : 8)
                .alohaLiftCoverSource()
            VStack(alignment: .leading, spacing: 3) {
                if featured {
                    Text(L.string("report.favoriteSong")).font(.caption2.weight(.bold)).foregroundStyle(accent)
                }
                Text(AlohaContentText.display(song.track.title)).font(featured ? .headline : .body.weight(.medium)).lineLimit(1)
                Text(AlohaContentText.display(song.track.artist ?? "")).font(.footnote)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(format: L.string("report.plays"), song.plays)).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(AlohaListeningReport.durationText(song.seconds))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, featured ? 14 : 10)
        .contentShape(Rectangle())
    }

    private func topArtists(_ report: AlohaListeningReport) -> some View {
        let artists = Array(report.artists.prefix(phoneLayout ? 6 : 8))
        return VStack(alignment: .leading, spacing: 12) {
            Text(L.string("report.topArtists")).font(.title2.weight(.semibold))
            card {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 16, alignment: .top)],
                          spacing: 16) {
                    ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                        VStack(spacing: 8) {
                            cover(artist.coverURL, size: 72, radius: 12)
                                .overlay(alignment: .bottomTrailing) {
                                    Text("\(index + 1)")
                                        .font(.caption2.weight(.bold)).monospacedDigit()
                                        .foregroundStyle(.white)
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(index < 3 ? accent : Color.gray))
                                        .overlay(Circle().stroke(panel, lineWidth: 2))
                                }
                            Text(AlohaContentText.display(artist.name)).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(String(format: L.string("report.artistPlays"), artist.plays,
                                        AlohaListeningReport.durationText(artist.seconds)))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func trendCard(_ report: AlohaListeningReport) -> some View {
        let unit: Calendar.Component = report.bucketUnit == .day ? .day
            : report.bucketUnit == .month ? .month : .year
        let peak = report.buckets.max { $0.seconds < $1.seconds }
        return VStack(alignment: .leading, spacing: 12) {
            Text(L.string("report.trend")).font(.title2.weight(.semibold))
            card {
                VStack(alignment: .leading, spacing: 12) {
                    if let peakDay = report.peakDay {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(L.string("report.peakDay")).font(.subheadline).foregroundStyle(.secondary)
                            Text(peakDay.date.formatted(peakDayFormat))
                                .font(.subheadline.weight(.semibold))
                            Text(AlohaListeningReport.durationText(peakDay.seconds))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                        }
                    }
                    Chart(report.buckets) { bucket in
                        BarMark(x: .value(L.string("report.chart.time"), bucket.start, unit: unit),
                                y: .value(L.string("report.minutesUnit"), bucket.seconds / 60))
                            .foregroundStyle(bucket.id == peak?.id
                                             ? AnyShapeStyle(accentGradient)
                                             : AnyShapeStyle(accent.opacity(0.4)))
                            .cornerRadius(4)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine().foregroundStyle(.quaternary)
                            AxisValueLabel {
                                if let minutes = value.as(Double.self) { Text("\(Int(minutes))") }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: axisValues(report)) { _ in
                            AxisValueLabel(format: axisFormat(report))
                        }
                    }
                    .frame(height: 180)
                    Text(L.string("report.unit.minutes")).font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }
    private var peakDayFormat: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.month().day()
        style.locale = Locale(identifier: AppLanguage.resolvedLanguage())
        return style
    }
    private func axisValues(_ report: AlohaListeningReport) -> AxisMarkValues {
        switch (report.period, report.bucketUnit) {
        case (.week, _): return .stride(by: .day)
        case (_, .day): return .stride(by: .day, count: 7)
        case (_, .month): return .stride(by: .month, count: report.buckets.count > 12 ? 3 : 2)
        case (_, .year): return .stride(by: .year)
        }
    }
    private func axisFormat(_ report: AlohaListeningReport) -> Date.FormatStyle {
        var style: Date.FormatStyle
        switch report.bucketUnit {
        case .day: style = report.period == .week ? .dateTime.weekday(.abbreviated) : .dateTime.day()
        case .month: style = .dateTime.month(.abbreviated)
        case .year: style = .dateTime.year()
        }
        style.locale = Locale(identifier: AppLanguage.resolvedLanguage())
        return style
    }

    private func hoursCard(_ report: AlohaListeningReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.string("report.hours")).font(.title2.weight(.semibold))
            card {
                VStack(alignment: .leading, spacing: 12) {
                    if let type = report.listenerType {
                        HStack(spacing: 12) {
                            Image(systemName: hourIcon(report.busiestHour))
                                .font(.title2).foregroundStyle(accent)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(accent.opacity(0.12)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(type.title).font(.headline)
                                Text(type.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    hourBars(report).frame(height: 110)
                }
            }
        }
    }
    private func hourIcon(_ hour: Int?) -> String {
        switch hour ?? 12 {
        case 5..<9: return "sunrise.fill"
        case 9..<18: return "sun.max.fill"
        case 18..<22: return "sunset.fill"
        default: return "moon.stars.fill"
        }
    }
    private func hourBars(_ report: AlohaListeningReport) -> some View {
        let peak = max(report.hours.max() ?? 0, 1)
        return VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(report.hours.indices, id: \.self) { hour in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(hour == report.busiestHour
                              ? AnyShapeStyle(accentGradient)
                              : AnyShapeStyle(accent.opacity(report.hours[hour] > 0 ? 0.4 : 0.12)))
                        .frame(height: max(4, CGFloat(report.hours[hour] / peak) * 84))
                        .frame(maxWidth: .infinity)
                }
            }.frame(maxHeight: .infinity, alignment: .bottom)
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    Text(String(format: L.string("report.hourLabel"), hour)).frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(String(format: L.string("report.hourLabel"), 24))
            }.font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(report.busiestHour.map {
                String(format: L.string("report.listener.detail"), $0)
            } ?? "")
    }

    private func providersCard(_ report: AlohaListeningReport) -> some View {
        let total = max(report.providers.reduce(0) { $0 + $1.seconds }, 1)
        // Coda provider.palette[0] / shortName come from the
        // platform descriptor in the registry, served or not
        // (PlatformRegistry.swift:78-99, MusicProviderStyle
        // .swift:5-10); Aloha reads the installed plugin's
        // manifest source (any enabled/browsing state), gray
        // 0x8E8E93 + Aloha source name when no plugin serves
        // that source (stated gap: Coda's fallback shortName
        // is the raw provider id).
        func source(_ share: AlohaListeningReport.ProviderShare) -> AlohaPluginManifest.Source? {
            pluginManager.plugins.lazy.flatMap(\.manifest.sources)
                .first { $0.id == share.provider || $0.id == "aloha-" + share.provider }
        }
        func color(_ share: AlohaListeningReport.ProviderShare) -> Color {
            let palette = source(share)?.mark?.palette
            let hex = (palette?.count ?? 0) >= 4 ? palette?.first : nil
            let value = hex.flatMap {
                UInt32($0.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16)
            } ?? 0x8E8E93
            return Color(red: Double(value >> 16 & 0xFF) / 255,
                         green: Double(value >> 8 & 0xFF) / 255,
                         blue: Double(value & 0xFF) / 255)
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text(L.string("report.providers")).font(.title2.weight(.semibold))
            card {
                VStack(alignment: .leading, spacing: 16) {
                    GeometryReader { proxy in
                        HStack(spacing: 3) {
                            ForEach(report.providers) { share in
                                Rectangle().fill(color(share))
                                    .frame(width: max(4, (proxy.size.width
                                        - CGFloat(report.providers.count - 1) * 3)
                                        * share.seconds / total))
                            }
                        }
                    }.frame(height: 14).clipShape(Capsule())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)],
                              alignment: .leading, spacing: 8) {
                        ForEach(report.providers) { share in
                            HStack(spacing: 8) {
                                Circle().fill(color(share)).frame(width: 10, height: 10)
                                Text(source(share).map { ($0.shortName ?? $0.name).localized } ?? share.name)
                                    .font(.subheadline.weight(.medium))
                                Text("\(Int((share.seconds / total * 100).rounded()))%")
                                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Hero + gradient (Coda ListeningReportView.swift:317-444)
//
// Exact Coda metrics, no fixed height (content-sized):
// VStack spacing 16, padding 22, radius 28 continuous,
// shadow palette.primary 0.35 radius 24 y 12; label
// subheadline semibold white 0.75 / headline white 0.9,
// spacing 4; listener capsule caption semibold, horizontal
// padding 10, height 26, white 0.18; minutes 64 heavy
// rounded monospaced, min scale 0.6, spacing 6, unit
// title3 semibold white 0.85; daily subheadline white 0.8;
// stats spacing 0, vertical padding 12, radius 16,
// white 0.12, value title3 bold min scale 0.7, title
// caption white 0.75, inner spacing 2; streak footnote
// semibold white 0.9; share subheadline semibold,
// height 44, white capsule, palette.secondary text.
// Gradient: primary->secondary topLeading->bottomTrailing,
// cover side max(w,h)*0.75, opacity 0.35, radial mask
// 0.1-0.5 side, centre offset (-0.2, +0.2) side from the
// top-trailing corner, black 0.05->0.35 top->bottom.
// Width: page maxWidth 820, horizontal inset 20/24.

struct AlohaReportHero: View {
    let report: AlohaListeningReport
    let label: String
    let palette: AlohaReportArtworkColors
    let share: () -> Void

    private var dailyMinutes: Int? {
        guard report.activeDays > 0 else { return nil }
        return Int((report.totalSeconds / 60 / Double(report.activeDays)).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Text(L.string("report.hero.total")).font(.headline).foregroundStyle(.white.opacity(0.9))
                }
                Spacer()
                if let type = report.listenerType {
                    Label(type.title, systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(.white.opacity(0.18)))
                        .foregroundStyle(.white)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(report.minutes)")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .monospacedDigit().contentTransition(.numericText())
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text(L.string("report.minutesUnit")).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }.foregroundStyle(.white)
            if let dailyMinutes {
                Text(String(format: L.string("report.hero.daily"),
                                AlohaListeningReport.durationText(report.totalSeconds),
                                dailyMinutes))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            HStack(spacing: 0) {
                stat("\(report.plays)", L.string("report.stat.plays"))
                stat("\(report.songCount)", L.string("report.stat.songs"))
                stat("\(report.artistCount)", L.string("report.stat.artists"))
                stat("\(report.activeDays)", L.string("report.stat.days"))
            }
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.12)))
            if report.longestStreak > 1 {
                Label(String(format: L.string("report.streak"), report.longestStreak),
                      systemImage: "flame.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
            }
            Button(action: share) {
                Label(L.string("report.shareCard"), systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Capsule().fill(.white)).foregroundStyle(palette.secondary)
                    .contentShape(Capsule())
            }
            .buttonStyle(AlohaReportPressableStyle())
        }
        .padding(22)
        .background { AlohaReportGradient(palette: palette, cover: report.songs.first?.track.coverURLString) }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: palette.primary.opacity(0.35), radius: 24, y: 12)
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.75))
        }.foregroundStyle(.white).frame(maxWidth: .infinity)
    }
}

/// Coda ReportGradient (:413-444): artwork-tinted background
/// shared by the hero and the share card.
struct AlohaReportGradient: View {
    let palette: AlohaReportArtworkColors
    var cover: String?
    /// Preloaded artwork for ImageRenderer.
    var coverImage: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.primary, palette.secondary],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height) * 0.75
                Group {
                    if let coverImage {
                        Image(uiImage: coverImage).resizable().aspectRatio(contentMode: .fill)
                    } else if let cover, let url = URL(string: cover) {
                        CachedCoverImage(url: url) { $0.resizable().scaledToFill() }
                            placeholder: { Color.clear }
                    }
                }
                .frame(width: side, height: side).clipped().opacity(0.35)
                .mask(RadialGradient(colors: [.black, .clear], center: .center,
                                     startRadius: side * 0.1, endRadius: side * 0.5))
                .position(x: proxy.size.width - side * 0.2, y: side * 0.2)
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.35)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

// MARK: - Share card (Coda ListeningReportShareCard.swift)

struct AlohaReportShareSheet: View {
    let report: AlohaListeningReport
    let label: String
    let accent: Color
    let palette: AlohaReportArtworkColors
    let settings: PluginSettings
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Group {
                    if let rendered {
                        Image(uiImage: rendered).resizable().aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
                    } else {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(settings.themePanel.opacity(0.5))
                            .aspectRatio(360.0 / 640.0, contentMode: .fit)
                            .overlay(AlohaLoadingMark(size: 28))
                    }
                }.frame(maxWidth: 340, maxHeight: .infinity)
                if let rendered {
                    let picture = Image(uiImage: rendered)
                    ShareLink(item: picture,
                              preview: SharePreview(String(format: L.string("report.sharePreview"), label),
                                               image: picture)) {
                        Label(L.string("report.shareImage"), systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity).frame(height: 50)
                            .background(Capsule().fill(accent)).foregroundStyle(.white)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(AlohaReportPressableStyle())
                    .frame(maxWidth: 340)
                }
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { ThemeBackdrop(settings: settings) }
            .tint(accent)
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .alohaHiddenNavigationBarBackground()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.string("coda.done")) { dismiss() }
                }
            }
        }
        .task { rendered = await render() }
    }

    private func render() async -> UIImage? {
        var urls = report.songs.prefix(5).compactMap { $0.track.coverURLString }
        urls += report.artists.prefix(3).compactMap { $0.coverURL }
        var images: [String: UIImage] = [:]
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for url in Set(urls) {
                group.addTask {
                    guard let u = URL(string: url),
                          let (data, _) = try? await URLSession.shared.data(from: u)
                    else { return (url, nil) }
                    return (url, UIImage(data: data))
                }
            }
            for await (url, image) in group { images[url] = image }
        }
        let card = AlohaReportShareCard(report: report, label: label,
                                        palette: palette, images: images)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage
    }
}

struct AlohaReportShareCard: View {
    static let size = CGSize(width: 360, height: 640)
    let report: AlohaListeningReport
    let label: String
    let palette: AlohaReportArtworkColors
    let images: [String: UIImage]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("ALOHA").font(.system(size: 13, weight: .black, design: .rounded)).tracking(3)
                Spacer()
                Text(label).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L.string("report.myReport")).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(report.minutes)")
                        .font(.system(size: 60, weight: .heavy, design: .rounded))
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(L.string("report.minutesUnit")).font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                HStack(spacing: 14) {
                    stat(report.plays, L.string("report.stat.plays"))
                    stat(report.songCount, L.string("report.stat.songsShort"))
                    stat(report.artistCount, L.string("report.stat.artists"))
                    stat(report.activeDays, L.string("report.stat.days"))
                }
            }
            if let top = report.songs.first {
                HStack(spacing: 14) {
                    cover(top.track.coverURLString, size: 84, radius: 14)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.string("report.favoriteSong")).font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                        Text(AlohaContentText.display(top.track.title)).font(.system(size: 19, weight: .bold)).lineLimit(2)
                        Text(AlohaContentText.display(top.track.artist ?? "")).font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        Text(String(format: L.string("report.listenedTimes"), top.plays)).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L.string("report.topSongsCard")).font(.system(size: 11, weight: .bold)).tracking(1)
                    .foregroundStyle(.white.opacity(0.6))
                ForEach(Array(report.songs.dropFirst().prefix(4).enumerated()),
                        id: \.element.id) { index, song in
                    HStack(spacing: 10) {
                        Text("\(index + 2)").font(.system(size: 14, weight: .bold, design: .rounded))
                            .frame(width: 18).foregroundStyle(.white.opacity(0.7))
                        cover(song.track.coverURLString, size: 34, radius: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(AlohaContentText.display(song.track.title)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(AlohaContentText.display(song.track.artist ?? "")).font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(String(format: L.string("report.plays"), song.plays)).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            if !report.artists.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.string("report.favoriteArtists")).font(.system(size: 11, weight: .bold)).tracking(1)
                        .foregroundStyle(.white.opacity(0.6))
                    HStack(spacing: 12) {
                        ForEach(report.artists.prefix(3)) { artist in
                            HStack(spacing: 6) {
                                cover(artist.coverURL, size: 26, radius: 13)
                                Text(AlohaContentText.display(artist.name)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                if let type = report.listenerType {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.title).font(.system(size: 15, weight: .bold))
                        Text(type.detail).font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer()
                Text(L.string("report.generatedBy")).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .foregroundStyle(.white).padding(26)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        // Square corners: chat apps fill transparent corners
        // with black (Coda ListeningReportShareCard.swift:231-235).
        .background {
            AlohaReportGradient(
                palette: palette,
                coverImage: report.songs.first?.track.coverURLString.flatMap { images[$0] })
        }
        .clipped()
    }
    private func stat(_ value: Int, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("\(value)").font(.system(size: 15, weight: .bold, design: .rounded))
            Text(title).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
        }
    }
    private func cover(_ string: String?, size: CGFloat, radius: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.15))
            if let string, let image = images[string] {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }.frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Artwork palette (Coda ArtworkPalette.swift:6-121)

struct AlohaReportArtworkColors: Equatable {
    var primary: Color
    var secondary: Color
    static let fallback = AlohaReportArtworkColors(
        primary: Color(red: 0.16, green: 0.16, blue: 0.20),
        secondary: Color(red: 0.09, green: 0.09, blue: 0.12))
}

enum AlohaReportArtworkPalette {
    private final class Box: NSObject {
        let colors: AlohaReportArtworkColors
        init(_ colors: AlohaReportArtworkColors) { self.colors = colors }
    }
    private nonisolated(unsafe) static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 256
        return cache
    }()

    @MainActor
    static func extract(from image: UIImage, cacheKey: String) -> AlohaReportArtworkColors {
        if let cached = cache.object(forKey: cacheKey as NSString) { return cached.colors }
        let colors = compute(from: image)
        cache.setObject(Box(colors), forKey: cacheKey as NSString)
        return colors
    }

    private static func compute(from image: UIImage) -> AlohaReportArtworkColors {
        guard let cgImage = image.cgImage else { return .fallback }
        let size = 10, bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * size
        var rawData = [UInt8](repeating: 0, count: size * size * bytesPerPixel)
        guard let context = CGContext(
            data: &rawData, width: size, height: size, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return .fallback }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        var samples: [(h: CGFloat, s: CGFloat, b: CGFloat, weight: CGFloat)] = []
        for y in 0..<size {
            for x in 0..<size {
                let offset = (y * size + x) * bytesPerPixel
                let r = CGFloat(rawData[offset]) / 255.0
                let g = CGFloat(rawData[offset + 1]) / 255.0
                let bVal = CGFloat(rawData[offset + 2]) / 255.0
                let a = CGFloat(rawData[offset + 3]) / 255.0
                guard a > 0.1 else { continue }
                let maxC = max(r, max(g, bVal)), minC = min(r, min(g, bVal))
                let delta = maxC - minC
                var h: CGFloat = 0
                let s: CGFloat = maxC == 0 ? 0 : delta / maxC
                let b: CGFloat = maxC
                if delta > 0.00001 {
                    if r == maxC { h = (g - bVal) / delta }
                    else if g == maxC { h = 2 + (bVal - r) / delta }
                    else { h = 4 + (r - g) / delta }
                    h /= 6.0
                    if h < 0 { h += 1.0 }
                }
                let weight = s * (1 - abs(b - 0.55))
                samples.append((h, s, b, max(weight, 0.01)))
            }
        }
        guard !samples.isEmpty else { return .fallback }
        var sinSum: CGFloat = 0, cosSum: CGFloat = 0, weightSum: CGFloat = 0
        var satSum: CGFloat = 0, brightSum: CGFloat = 0
        for sample in samples {
            let angle = sample.h * 2 * .pi
            sinSum += sin(angle) * sample.weight
            cosSum += cos(angle) * sample.weight
            satSum += sample.s * sample.weight
            brightSum += sample.b * sample.weight
            weightSum += sample.weight
        }
        var hue = atan2(sinSum, cosSum) / (2 * .pi)
        if hue < 0 { hue += 1 }
        let saturation = min(satSum / weightSum * 1.15, 0.72)
        let brightness = brightSum / weightSum
        let primary = Color(hue: hue, saturation: saturation,
                            brightness: min(max(brightness, 0.32), 0.5))
        let secondary = Color(hue: (hue + 0.06).truncatingRemainder(dividingBy: 1),
                              saturation: min(saturation * 1.1, 0.8),
                              brightness: min(max(brightness * 0.5, 0.12), 0.26))
        return AlohaReportArtworkColors(primary: primary, secondary: secondary)
    }
}

// MARK: - Pressable (Coda ButtonStyles.swift:62-72,80-88,106-179,242-249)

private struct AlohaReportPressableStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AlohaReportPulseButton(configuration: configuration)
    }
}

private struct AlohaReportPulseButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    @State private var pulsing = false
    @State private var pulseTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(role: configuration.role, action: tap) { configuration.label }
            .buttonStyle(AlohaReportPulseReader(pulsing: pulsing, reduceMotion: reduceMotion))
            .onDisappear { pulseTask?.cancel(); pulseTask = nil; pulsing = false }
    }
    private func tap() {
        pulseTask?.cancel()
        pulsing = true
        configuration.trigger()
        pulseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            if !Task.isCancelled { pulsing = false }
        }
    }
}

private struct AlohaReportPulseReader: ButtonStyle {
    let pulsing: Bool
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || pulsing
        return configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.9 : 1)
            .opacity(pressed ? 0.7 : 1)
            .animation(pressed ? .easeOut(duration: 0.12)
                               : (reduceMotion ? .easeOut(duration: 0.15)
                                               : .spring(response: 0.35, dampingFraction: 0.7)),
                       value: pressed)
    }
}
