import Foundation
import Network
import os

// MARK: - App environment (native services for the standalone app)
//
// Shared code consumes `AlohaContext` (Sources/AlohaUI/
// AlohaContext.swift): in the plugin the host's injected context is
// adapted to it; here the app owns the same four services natively:
//
// - data directory: `Application Support/AlohaMusic/` in the app's
//   own sandbox (playlists, favorites, downloads, history, lyrics,
//   LX sources, extensions, health).
// - preferences: `UserDefaults.standard`, same `aloha.*` keys.
// - logger: `os.Logger`.
// - network: an `NWPathMonitor` wrapper.

/// `NWPathMonitor`-backed connectivity. Starts monitoring on
/// creation; reads are lock-guarded snapshots of the last path.
final class NetworkMonitor: AlohaNetworkMonitoring, @unchecked Sendable {
    private nonisolated(unsafe) let monitor = NWPathMonitor()
    private let lock = NSLock()
    // Lock-guarded snapshots, written from the monitor's queue:
    // nonisolated(unsafe) because the @MainActor protocol would
    // otherwise isolate them (and the initializer) to the main
    // actor, but `live()` builds this off it.
    private nonisolated(unsafe) var connected = true
    private nonisolated(unsafe) var wifi = false

    nonisolated init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            lock.lock()
            connected = path.status == .satisfied
            wifi = path.usesInterfaceType(.wifi)
            lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "com.aloha.music.network"))
    }

    @MainActor var isConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        return connected
    }

    @MainActor var isWiFi: Bool {
        lock.lock(); defer { lock.unlock() }
        return wifi
    }
}

/// Thin `os.Logger` facade keeping the shared call shape
/// (`log(_:level:tag:)`).
struct AlohaLogger: AlohaLogging {
    private let logger = Logger(subsystem: "com.aloha.music", category: "Aloha")

    func log(_ message: String, level: AlohaLogLevel, tag: String) {
        AlohaDiagnostics.shared.record(message, level: "\(level)", tag: tag)
        switch level {
        case .info: logger.info("[\(tag, privacy: .public)] \(message, privacy: .public)")
        case .warn: logger.warning("[\(tag, privacy: .public)] \(message, privacy: .public)")
        case .error: logger.error("[\(tag, privacy: .public)] \(message, privacy: .public)")
        }
    }
}

/// The four app-owned services, handed to the view model and the
/// stores at launch.
struct AppEnvironment: AlohaContext {
    let dataDirectory: URL
    let preferences: any AlohaPreferences
    let logger: any AlohaLogging
    // Set once at launch, read on the main actor through the
    // @MainActor `AlohaContext.network` requirement.
    nonisolated(unsafe) let network: any AlohaNetworkMonitoring

    init(dataDirectory: URL, preferences: any AlohaPreferences,
         logger: any AlohaLogging, network: any AlohaNetworkMonitoring) {
        self.dataDirectory = dataDirectory
        self.preferences = preferences
        self.logger = logger
        self.network = network
    }

    static func live() -> AppEnvironment {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = support.appendingPathComponent("AlohaMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return AppEnvironment(
            dataDirectory: directory,
            preferences: UserDefaults.standard,
            logger: AlohaLogger(),
            network: NetworkMonitor()
        )
    }
}
