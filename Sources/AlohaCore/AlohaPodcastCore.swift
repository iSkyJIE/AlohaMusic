import Foundation

// MARK: - Podcast playback (Yingxia 1.8.58 podcasts, PR #8107)
//
// A podcast episode is an ordinary `PlaylistTrack` whose
// `.server` catalog ID carries an `aloha-podcast/` ref (the
// episode's direct audio address and its show), the same shape
// `AlohaDrivePlayback` uses for drive files
// (`AlohaDriveCore.swift:537-562`): `isOwn` is true, so the
// player takes its own-track branch and never sends the episode
// through the catalog channels, and `MusicOwnPlayback.selection`
// asks here first — one line beside the drive line — for the
// stream. The address rides in the track because a feed's
// enclosure URL is public and stable; no credential is in it.

public enum AlohaPodcastPlayback {
    public struct Ref: Codable, Sendable {
        /// The episode's direct audio address (the RSS enclosure).
        public var url: String
        /// The show's feed address; the subscription's identity.
        public var showID: String
        /// The episode's identity inside the show (guid or address).
        public var episodeID: String
        /// The show's name, the player's channel label.
        public var showTitle: String
        public init(url: String, showID: String, episodeID: String, showTitle: String) {
            self.url = url
            self.showID = showID
            self.episodeID = episodeID
            self.showTitle = showTitle
        }
    }

    public static let refPrefix = "aloha-podcast/"

    /// The track an episode plays as. `videoId` is a stable hash
    /// of show + episode, so history, the queue and the resume
    /// point recognise the same episode across launches and
    /// across the pages that list it.
    public static func track(episodeID: String, showID: String, title: String,
                             showTitle: String, durationSeconds: Double?,
                             coverURLString: String?, audioURLString: String) -> PlaylistTrack {
        let ref = Ref(url: audioURLString, showID: showID,
                      episodeID: episodeID, showTitle: showTitle)
        let encoded = (try? JSONEncoder().encode(ref))?.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "") ?? ""
        return PlaylistTrack(
            videoId: "aloha-podcast:" + String(SHA256.hex(showID + "|" + episodeID).prefix(32)),
            title: title,
            artist: showTitle,
            durationSeconds: durationSeconds,
            coverURLString: coverURLString,
            catalogIDs: [.server: refPrefix + encoded],
            album: showTitle)
    }

    public static func ref(for track: PlaylistTrack) -> Ref? {
        guard let value = track.catalogIDs?[.server], value.hasPrefix(refPrefix) else { return nil }
        var text = String(value.dropFirst(refPrefix.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text) else { return nil }
        return try? JSONDecoder().decode(Ref.self, from: data)
    }

    public static func isPodcast(_ track: PlaylistTrack) -> Bool { ref(for: track) != nil }

    /// How an episode plays, in the shape
    /// `MusicOwnPlayback.selection` returns. Nil when the track
    /// is not a podcast episode.
    public static func selection(for track: PlaylistTrack) throws -> ResolvedSourceStream? {
        guard let ref = ref(for: track) else { return nil }
        guard let url = playableURL(ref.url) else { throw SourceError.noResource }
        return ResolvedSourceStream(url: url, upstream: ref.showTitle)
    }
}
