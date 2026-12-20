import Foundation

// MARK: - Widget shared state (app <-> widget extension)
//
// Yingxia's shape (project.yml:80-102 WidgetExtension template:
// Widgets/Extension + Widgets/Shared + Widgets/Resources, bundle
// $(APP_ID).widgets, App Group group.$(APP_ID); App/
// WidgetPublisher.swift publishes WidgetNowPlaying — title /
// artist / collection / artwork / isPlaying / canPlay, :269-284 —
// and reloads timelines throttled). Yingxia's Widgets/ view
// sources are not in the local clone, so the views are Aloha's
// own, drawn in the app's colour theme (the publisher writes the
// theme's accent/canvas/panel, light and dark, the way Yingxia's
// publisher writes WidgetTheme, WidgetPublisher.swift:245-258).
// Coda has no widget at all (no WidgetKit / ControlWidget /
// Live Activity in Wow-CaiCai/Coda — only MPNowPlaying), so the
// second kind is Aloha's own cover-forward form, not a port.
//
// This file compiles into the app and the widget extension only;
// the Gnoix plugin has no widget (the host owns the home screen).

/// What the app publishes for the widgets: Yingxia's
/// `WidgetNowPlaying` fields plus the colour theme.
struct AlohaWidgetState: Codable, Equatable {
    var title: String?
    var artist: String?
    var collection: String?
    /// Artwork file name inside the App Group container.
    var artworkFile: String?
    /// Face focal point of the artwork, normalised 0...1 from
    /// the top-left, detected by the app when the cover is
    /// published (Jack 2026-12-19: 封面优先显示人脸). The
    /// cover widget centres its crop on it; nil (no face, or a
    /// snapshot from before this field) crops centred.
    var artworkFocusX: Double?
    var artworkFocusY: Double?
    var isPlaying: Bool = false
    var canPlay: Bool = false
    /// Theme colours as sRGB [r, g, b], light and dark.
    var accentLight: [Double] = [0.12, 0.12, 0.12]
    var accentDark: [Double] = [0.55, 0.55, 0.55]
    var onAccentLight: [Double] = [1, 1, 1]
    var onAccentDark: [Double] = [0.06, 0.06, 0.06]
    var canvasLight: [Double] = [0.955, 0.965, 0.985]
    var canvasDark: [Double] = [0.020, 0.035, 0.090]
    var panelLight: [Double] = [0.915, 0.935, 0.965]
    var panelDark: [Double] = [0.075, 0.105, 0.19]
    var updatedAt: Date = .distantPast
}

/// A transport command from a widget button. The intent writes it
/// to the App Group and posts a Darwin notification; the app
/// (playing in the background, or foregrounded) executes it.
/// Yingxia's music commands are toggle / play / pause / next /
/// previous (App/WidgetLinks.swift:32-45); Aloha's buttons use
/// toggle / next / previous.
struct AlohaWidgetCommand: Codable {
    var action: String
    var at: Date
}

enum AlohaWidgetShared {
    /// The declared App Group. AltStore/SideStore cannot register
    /// this literal under the user's team, so on resign they
    /// provision `group.com.aloha.music.<TEAMID>` instead and
    /// record the granted id in `ALTAppGroups` in the Info.plist
    /// of the app AND of every appex (AltStore
    /// ResignAppOperation.prepare, FetchProvisioningProfiles
    /// updateAppGroups: adjusted = declared + "." + team).
    /// Other Apple-ID signers (ESign/Feather/全能签 class) rename
    /// the group the same way but do not all write ALTAppGroups,
    /// and some grant it to the app profile only. So resolution
    /// is by probing, not by trusting one key: build every
    /// candidate id both sides can derive identically — granted
    /// ALTAppGroups entries, the group derived from the resigned
    /// bundle id (`com.aloha.music.<TEAMID>` in the app,
    /// `com.aloha.music.widgets.<TEAMID>` in the appex, both
    /// reduce to `group.com.aloha.music.<TEAMID>`), and the
    /// literal — and take the first whose shared container
    /// actually exists. `containerURL` is non-nil only for a
    /// group the signature really grants, so app and widget
    /// land on the same container whenever one was granted to
    /// both (Jack 2026-12-18, ID 签名小组件恒未在播放).
    static let declaredAppGroup = "group.com.aloha.music"

    static var candidateAppGroups: [String] {
        var candidates: [String] = []
        func add(_ id: String?) {
            guard let id, !id.isEmpty, !candidates.contains(id) else { return }
            candidates.append(id)
        }
        let granted = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for id in granted where id == declaredAppGroup || id.hasPrefix(declaredAppGroup + ".") { add(id) }
        // Resigned bundle id carries the team suffix AltStore and
        // friends append; the granted group is declared + team.
        if let bundleID = Bundle.main.bundleIdentifier {
            var base = bundleID
            if base.hasSuffix(".widgets") { base = String(base.dropLast(".widgets".count)) }
            // com.aloha.music.<TEAMID> -> group.com.aloha.music.<TEAMID>
            if base.hasPrefix("com.aloha.music.") {
                add("group." + base)
                add(declaredAppGroup + "." + String(base.dropFirst("com.aloha.music.".count)))
            }
            add("group." + base)
        }
        for id in granted { add(id) }
        add(declaredAppGroup)
        return candidates
    }

    /// The first candidate whose shared container exists; when
    /// none does (signer granted no App Group), the declared
    /// literal, so callers can still attempt the suite and the
    /// diagnostic below can say what is missing.
    static let appGroup: String = {
        for id in candidateAppGroups
        where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
            return id
        }
        return declaredAppGroup
    }()

    /// True when the signature really grants a shared container.
    /// False distinguishes "签名未授予 App Group" from a plain
    /// not-playing snapshot on the widget.
    static var hasSharedContainer: Bool { containerURL != nil }
    /// The Yingxia-shaped now-playing widget.
    static let nowPlayingKind = "AlohaNowPlayingWidget"
    /// Aloha's own cover-forward widget (Coda has none to port).
    static let coverKind = "AlohaCoverWidget"
    static let allKinds = [nowPlayingKind, coverKind]
    static let artworkFileName = "widget-artwork.jpg"
    static let commandNotification = "com.aloha.music.widget.command"

    private static let stateKey = "aloha.widget.state"
    private static let commandKey = "aloha.widget.command"
    private static let stateFileName = "widget-state.json"
    private static let commandFileName = "widget-command.json"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    /// Why the widget has nothing to show, so the tile can say
    /// 签名未授予共享容器 instead of a misleading 未在播放.
    enum SnapshotStatus {
        case ok
        /// No App Group container: the signer granted none.
        case noSharedContainer
        /// Container exists but the app has not published yet.
        case noSnapshot
    }

    static func loadState() -> AlohaWidgetState {
        loadSnapshot().state
    }

    static func loadSnapshot() -> (state: AlohaWidgetState, status: SnapshotStatus) {
        // The container file is authoritative: suite UserDefaults
        // are cached per process by cfprefsd, and the widget
        // process can keep reading the empty value it first saw
        // even after the app publishes — the tile then shows
        // 未在播放 forever despite a granted group. A file in
        // the shared container has no such cache.
        if let container = containerURL {
            if let data = try? Data(contentsOf: container.appendingPathComponent(stateFileName)),
               let state = try? JSONDecoder().decode(AlohaWidgetState.self, from: data) {
                return (state, .ok)
            }
            if let data = defaults?.data(forKey: stateKey),
               let state = try? JSONDecoder().decode(AlohaWidgetState.self, from: data) {
                return (state, .ok)
            }
            return (AlohaWidgetState(), .noSnapshot)
        }
        return (AlohaWidgetState(), .noSharedContainer)
    }

    static func saveState(_ state: AlohaWidgetState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        if let container = containerURL {
            try? data.write(to: container.appendingPathComponent(stateFileName), options: .atomic)
        }
        defaults?.set(data, forKey: stateKey)
    }

    /// Write a command for the app and wake it with a Darwin
    /// notification (the app may be suspended in the background
    /// while audio plays; Darwin notifications still land).
    static func postCommand(_ action: String) {
        let command = AlohaWidgetCommand(action: action, at: Date())
        if let data = try? JSONEncoder().encode(command) {
            if let container = containerURL {
                try? data.write(to: container.appendingPathComponent(commandFileName), options: .atomic)
            }
            defaults?.set(data, forKey: commandKey)
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(commandNotification as CFString),
            nil, nil, true)
    }

    /// Take the pending command, if any and still fresh. A stale
    /// one (the app was terminated when the button was tapped, so
    /// nothing was playing) is dropped instead of firing on the
    /// next launch.
    static func takeCommand(maxAge: TimeInterval = 30) -> AlohaWidgetCommand? {
        var data: Data?
        if let container = containerURL {
            let file = container.appendingPathComponent(commandFileName)
            data = try? Data(contentsOf: file)
            try? FileManager.default.removeItem(at: file)
        }
        if data == nil { data = defaults?.data(forKey: commandKey) }
        defaults?.removeObject(forKey: commandKey)
        guard let data,
              let command = try? JSONDecoder().decode(AlohaWidgetCommand.self, from: data),
              Date().timeIntervalSince(command.at) <= maxAge
        else { return nil }
        return command
    }
}
