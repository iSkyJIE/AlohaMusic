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
    /// ResignAppOperation.prepare). Reading the hard-coded
    /// literal there asks for a container the signature does not
    /// grant: `containerURL` is nil and the suite defaults are
    /// per-process, so the widget never sees the app's snapshot
    /// (Jack 2026-12-18, widget 无效果). Resolve the granted id
    /// first; TrollStore / paid-cert installs keep the literal
    /// (no ALTAppGroups key), so they fall through to it.
    static let declaredAppGroup = "group.com.aloha.music"
    static var appGroup: String {
        if let granted = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let match = granted.first(where: { $0 == declaredAppGroup || $0.hasPrefix(declaredAppGroup + ".") }) {
            return match
        }
        return declaredAppGroup
    }
    /// The Yingxia-shaped now-playing widget.
    static let nowPlayingKind = "AlohaNowPlayingWidget"
    /// Aloha's own cover-forward widget (Coda has none to port).
    static let coverKind = "AlohaCoverWidget"
    static let allKinds = [nowPlayingKind, coverKind]
    static let artworkFileName = "widget-artwork.jpg"
    static let commandNotification = "com.aloha.music.widget.command"

    private static let stateKey = "aloha.widget.state"
    private static let commandKey = "aloha.widget.command"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    static func loadState() -> AlohaWidgetState {
        guard let data = defaults?.data(forKey: stateKey),
              let state = try? JSONDecoder().decode(AlohaWidgetState.self, from: data)
        else { return AlohaWidgetState() }
        return state
    }

    static func saveState(_ state: AlohaWidgetState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults?.set(data, forKey: stateKey)
    }

    /// Write a command for the app and wake it with a Darwin
    /// notification (the app may be suspended in the background
    /// while audio plays; Darwin notifications still land).
    static func postCommand(_ action: String) {
        let command = AlohaWidgetCommand(action: action, at: Date())
        if let data = try? JSONEncoder().encode(command) {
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
        guard let data = defaults?.data(forKey: commandKey) else { return nil }
        defaults?.removeObject(forKey: commandKey)
        guard let command = try? JSONDecoder().decode(AlohaWidgetCommand.self, from: data),
              Date().timeIntervalSince(command.at) <= maxAge
        else { return nil }
        return command
    }
}
