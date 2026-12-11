import SwiftUI

// MARK: - Aloha (standalone app)
//
// The real app entry: the app owns its window, navigation and
// lifecycle. The root is the same home the plugin hosted, and the
// full-player presenter mounts here at the app root — its covers
// get the app window as their container, the mount point the
// plugin needed the host root for.

@main
struct AlohaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ZStack {
                AlohaRootView(viewModel: model.viewModel)
                NowPlayingPresenter(player: model.viewModel.player, viewModel: model.viewModel)
            }
        }
    }
}
