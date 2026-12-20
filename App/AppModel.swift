import Foundation
import SwiftUI

// MARK: - App model
//
// Owns every store and the home view model for the app's whole
// lifetime — the standalone counterpart of the plugin module's
// shared-stores logic. The settings page (home toolbar sheet) and
// the home page see the same instances, so a toggle flipped in
// settings reaches the player without a restart. There is no
// unload: the app process is the lifecycle.

@MainActor
final class AppModel: ObservableObject {
    let environment: AppEnvironment
    let settingsStore: PluginSettingsStore
    let subscription: CloudMusicSubscription
    let lxSources: LXSourceLibraryStore
    let extSources: ExtLibraryStore
    let healthStore: SourceHealthStore
    let historyStore: PlaybackHistoryStore
    let lyricsStore: LyricsStore
    let viewModel: AlohaViewModel

    init(environment: AppEnvironment = .live()) {
        self.environment = environment
        let directory = environment.dataDirectory

        let settingsStore = PluginSettingsStore(preferences: environment.preferences)
        let subscription = CloudMusicSubscription(context: environment)
        let lxSources = LXSourceLibraryStore(dataDirectory: directory)
        let extSources = ExtLibraryStore(dataDirectory: directory)
        let healthStore = SourceHealthStore(directory: directory)
        // The LX store records load failures in health, and
        // extensions ask LX sources through the bridge (same
        // wiring as the plugin).
        lxSources.health = healthStore
        AlohaPluginManager.shared.linkLXSources(lxSources)
        extSources.lxBridge = ExtLXBridge(lxSources: lxSources)
        let historyStore = PlaybackHistoryStore(directory: directory)
        let lyricsStore = LyricsStore(
            mirror: LyricsMirrorStore(directory: directory),
            imported: LyricsImportedStore(directory: directory)
        )

        self.settingsStore = settingsStore
        self.subscription = subscription
        self.lxSources = lxSources
        self.extSources = extSources
        self.healthStore = healthStore
        self.historyStore = historyStore
        self.lyricsStore = lyricsStore

        let viewModel = AlohaViewModel(
            context: environment,
            settingsStore: settingsStore,
            subscription: subscription,
            lxSources: lxSources,
            extSources: extSources,
            healthStore: healthStore,
            historyStore: historyStore,
            lyricsStore: lyricsStore
        )
        self.viewModel = viewModel

        // Floating lyrics (Picture in Picture lyric card), started
        // once with the shared player; the settings toggles decide
        // whether anything shows.
        MusicPictureLyrics.shared.start(viewModel.player)
        // Home-screen widgets (App/WidgetPublisher.swift): publish
        // now playing to the App Group, execute widget buttons.
        AlohaWidgetPublisher.shared.start(player: viewModel.player, settingsStore: settingsStore)
        // Wire the listener's own music to Liked Songs: liking a
        // server song stars it on the server.
        MusicOwnModel.install(viewModel)
    }
}
