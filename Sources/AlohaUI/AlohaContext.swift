import Foundation

// MARK: - Host context abstraction (dual product: plugin + app)
//
// One codebase, two products: the Gnoix plugin (.gnoixplugin) and
// the standalone Aloha app (.ipa). The music code needs four
// services — a data directory, preferences, a logger and network
// reachability. In the plugin they come from the host's injected
// context (adapted in AlohaModule.swift, the plugin-only file);
// in the app they are native (App/AppEnvironment.swift). This
// protocol is the seam: shared code sees only these shapes, so it
// compiles unchanged into both targets and plugin behavior is
// identical to before the split.

/// Key-value preferences (`aloha.*` keys): the host's per-module
/// preferences in the plugin, `UserDefaults.standard` in the app.
protocol AlohaPreferences: AnyObject {
    func string(forKey key: String) -> String?
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: AlohaPreferences {}

enum AlohaLogLevel {
    case info
    case warn
    case error
}

protocol AlohaLogging {
    func log(_ message: String, level: AlohaLogLevel, tag: String)
}

/// Connectivity asked about before fetching (channel subscription
/// refresh, playlist auto-sync).
/// Main-actor isolated: the host's monitor is, and every caller
/// (home view model, subscription refresh) already runs there.
@MainActor
protocol AlohaNetworkMonitoring: AnyObject {
    var isConnected: Bool { get }
    var isWiFi: Bool { get }
}

/// The four services, as shared code consumes them.
protocol AlohaContext {
    /// Playlists, favorites, downloads, history, lyrics, LX
    /// sources, extensions, health — every store takes this one
    /// directory (host per-module directory in the plugin,
    /// `Application Support/AlohaMusic/` in the app).
    var dataDirectory: URL { get }
    /// Where downloaded songs live. The standalone app puts
    /// them in Documents' localized downloads folder, which
    /// the Files app shows (Coda `CodaPaths.publicDownloads`,
    /// Core/Storage/CodaPaths.swift:44-59); the plugin keeps
    /// them in its data directory and never touches the
    /// host's Documents (the default below).
    var downloadsDirectory: URL { get }
    var preferences: any AlohaPreferences { get }
    var logger: any AlohaLogging { get }
    /// Main-actor: the monitor itself is (see above), and
    /// building the plugin's adapter around the host monitor
    /// must happen there too.
    @MainActor var network: any AlohaNetworkMonitoring { get }
}

extension AlohaContext {
    /// Plugin form: downloads stay in the module data
    /// directory, exactly as before the Documents move.
    var downloadsDirectory: URL {
        dataDirectory.appendingPathComponent("Downloads", isDirectory: true)
    }
}
