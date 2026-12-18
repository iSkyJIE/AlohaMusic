import SwiftUI
import UIKit
import WidgetKit

// MARK: - Widget publisher (app side)
//
// Yingxia's shape (App/WidgetPublisher.swift): watch the player,
// write the now-playing snapshot (title / artist / collection /
// artwork / isPlaying / canPlay, :269-284) into the App Group,
// fetch the artwork into the group container, and reload the
// widget timelines throttled (music reloads debounce 0.2 s, at
// most one a second, :19-20). The colour theme rides along
// (accent/canvas/panel light+dark, :245-258) so the widgets
// follow the app's theme. Widget buttons write a command to the
// App Group and post a Darwin notification; this publisher
// executes it on the player (Yingxia App/WidgetLinks.swift:
// 32-45).
//
// App target only: the Gnoix plugin has no widget. When the App
// Group is not provisioned (unsigned sideload without the
// entitlement, LiveContainer), every write no-ops and the
// widgets simply show the not-playing state.

@MainActor
final class AlohaWidgetPublisher {
    static let shared = AlohaWidgetPublisher()

    private weak var player: PlayerViewModel?
    private weak var settingsStore: PluginSettingsStore?
    private var watchTask: Task<Void, Never>?
    private var lastPublished: AlohaWidgetState?
    private var artworkTrackID: String?
    private var artworkTask: Task<Void, Never>?
    private var lastReload = Date.distantPast
    private var reloadTask: Task<Void, Never>?
    private var commandObserver: UnsafeMutableRawPointer?

    func start(player: PlayerViewModel, settingsStore: PluginSettingsStore) {
        guard self.player == nil else { return }
        self.player = player
        self.settingsStore = settingsStore
        observeCommands()
        // A command left by a tap while the app was terminated is
        // stale (nothing was playing); takeCommand drops it.
        _ = AlohaWidgetShared.takeCommand()
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.publishIfChanged()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    // MARK: Publishing

    private func publishIfChanged() {
        guard let player, let settingsStore else { return }
        let track = player.currentTrack
        var state = AlohaWidgetState(
            title: track?.title,
            artist: track?.displayArtist,
            collection: player.playlist?.title,
            artworkFile: artworkTrackID == track?.videoId && track != nil
                ? AlohaWidgetShared.artworkFileName : nil,
            isPlaying: player.isPlaying,
            canPlay: track != nil)
        let palette = settingsStore.settings.themePalette
        state.accentLight = Self.rgb(palette.accentLight)
        state.accentDark = Self.rgb(palette.accentDark)
        state.onAccentLight = Self.rgb(palette.onAccentLight)
        state.onAccentDark = Self.rgb(palette.onAccentDark)
        state.canvasLight = Self.rgb(palette.backdropLight)
        state.canvasDark = Self.rgb(palette.backdropDark)
        state.panelLight = Self.rgb(palette.surfaceLight)
        state.panelDark = Self.rgb(palette.surfaceDark)

        if let track, artworkTrackID != track.videoId {
            fetchArtwork(for: track)
        }
        var comparable = state
        comparable.updatedAt = lastPublished?.updatedAt ?? .distantPast
        guard comparable != lastPublished else { return }
        state.updatedAt = Date()
        lastPublished = state
        AlohaWidgetShared.saveState(state)
        scheduleReload()
    }

    /// The cover into the App Group container, downscaled — the
    /// widget extension reads the file, never the network
    /// (Yingxia saveImages/thumbnail, WidgetPublisher.swift:
    /// 231-243). Local saved cover first, own-server artwork
    /// through its loader, else the remote cover URL.
    private func fetchArtwork(for track: PlaylistTrack) {
        artworkTask?.cancel()
        artworkTrackID = track.videoId
        guard let player, let container = AlohaWidgetShared.containerURL else { return }
        let coverURL = player.coverURL(for: track)
        artworkTask = Task { [weak self] in
            var data: Data?
            if let coverURL {
                if coverURL.isFileURL {
                    data = try? Data(contentsOf: coverURL)
                } else if MusicOwnArtwork.handles(coverURL) {
                    data = await MusicOwnArtwork.data(for: coverURL)
                } else {
                    data = try? await URLSession.shared.data(from: coverURL).0
                }
            }
            guard !Task.isCancelled, let self, self.artworkTrackID == track.videoId else { return }
            if let data, let image = UIImage(data: data),
               let jpeg = Self.downscaledJPEG(image, maxSide: 600) {
                try? jpeg.write(to: container.appendingPathComponent(AlohaWidgetShared.artworkFileName),
                                options: .atomic)
            } else {
                try? FileManager.default.removeItem(
                    at: container.appendingPathComponent(AlohaWidgetShared.artworkFileName))
                self.artworkTrackID = nil
            }
            self.lastPublished = nil // republish with the artwork file set
            self.publishIfChanged()
        }
    }

    private static func downscaledJPEG(_ image: UIImage, maxSide: CGFloat) -> Data? {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        guard scale < 1 else { return image.jpegData(compressionQuality: 0.82) }
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let scaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return scaled.jpegData(compressionQuality: 0.82)
    }

    /// sRGB components of a theme colour (Yingxia `theme()`,
    /// WidgetPublisher.swift:245-258).
    private static func rgb(_ color: Color) -> [Double] {
        let resolved = color.resolve(in: EnvironmentValues())
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = resolved.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count >= 3
        else { return [0.5, 0.5, 0.5] }
        return [Double(parts[0]), Double(parts[1]), Double(parts[2])]
    }

    /// Reload both kinds, at most once a second (Yingxia's music
    /// throttle, WidgetPublisher.swift:19-20,283-290).
    private func scheduleReload() {
        let wait = 1.0 - Date().timeIntervalSince(lastReload)
        guard wait > 0 else { reloadNow(); return }
        guard reloadTask == nil else { return }
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.reloadTask = nil
            self?.reloadNow()
        }
    }

    private func reloadNow() {
        lastReload = Date()
        for kind in AlohaWidgetShared.allKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    // MARK: Widget commands

    private func observeCommands() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        commandObserver = observer
        CFNotificationCenterAddObserver(
            center, observer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let publisher = Unmanaged<AlohaWidgetPublisher>.fromOpaque(observer).takeUnretainedValue()
                Task { @MainActor in publisher.executePendingCommand() }
            },
            AlohaWidgetShared.commandNotification as CFString, nil, .deliverImmediately)
    }

    private func executePendingCommand() {
        guard let player, let command = AlohaWidgetShared.takeCommand() else { return }
        switch command.action {
        case "toggle": player.togglePlayPause()
        case "next": player.nextTrack()
        case "previous": player.previousTrack()
        default: break
        }
        publishIfChanged()
    }
}
