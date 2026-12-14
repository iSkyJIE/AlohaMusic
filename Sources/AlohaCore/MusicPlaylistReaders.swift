import Foundation

// MARK: - Playlist readers: plugin-only (Jack 2026-12-14)
//
// The host playlist readers that used to live here (NetEase /
// QQ / Kuwo / Migu catalog reads, Kugou's signed API, Qishui's
// playlist API, the Apple Music web page, the Spotify embed
// page — Yingxia `MusicPlaylistReadersChina.swift` /
// `MusicPlaylistReadersGlobal.swift`, c7e2eba) are deleted:
// all platform parsing lives in plugins. A pasted playlist
// link is classified by the host (`MusicPlaylistLinks`, host/id
// parse only) and read by the platform's aloha- plugin source
// through `catalog@1.getPlaylistDetail`, injected into
// `MusicPlaylistReader` by the UI layer
// (`AlohaChannelPlugin.importPlaylist`). No plugin for the
// platform: the import fails with the clear plugin copy —
// there is no host reader to fall back to, and no host
// short-link opener (a short link's URL rides to the plugin,
// which resolves it itself).
//
// What stays here is the one mapping the dispatch needs: a
// link's service to its channel id (the aloha-<channel>
// plugin source that reads it).

extension MusicPlaylistService {
    /// The channel id whose aloha- plugin source reads this
    /// service's playlists (`catalog@1.getPlaylistDetail`), or
    /// nil for YouTube (its own platform plugin, routed by the
    /// UI) and pasted text (parsed by the host).
    public var channelID: String? {
        switch self {
        case .netease: "netease"
        case .qq: "qq"
        case .kugou: "kugou"
        case .kuwo: "kuwo"
        case .migu: "migu"
        case .qishui: "qishui"
        case .appleMusic: "apple"
        case .spotify: "spotify"
        case .youtube, .text: nil
        }
    }
}
