import Foundation

// MARK: - Resolved media shapes
//
// YouTube itself is a platform plugin (Jack 2026-12-12/14): the
// host parses no player response, picks no format and reads no
// HLS master. This file only carries the resolved-media shapes
// the plugin bridge hands the player, plus the pure HLS tag
// attribute parser `HLSPlaylist` reuses. The URLs are signed
// and short-lived: resolved fresh at play time, held only in
// memory, never persisted.

/// Which audio the player actually plays for one video.
public enum AudioSource: Sendable {
    /// An HLS audio media playlist (the default audio rendition of the
    /// HLS master). AVPlayer plays it natively with the true duration.
    case hls(URL)
    /// A progressive audio file, with the format label the
    /// plugin reported for it. The player layer clamps its
    /// timeline to the known true duration (see
    /// PlaybackTimeline) instead of trusting the item.
    case progressive(URL, itag: Int)

    public var url: URL {
        switch self {
        case .hls(let url): return url
        case .progressive(let url, _): return url
        }
    }

    public var isHLS: Bool {
        if case .hls = self { return true }
        return false
    }

    /// Short label for the play log ("HLS" / "itag 140").
    public var label: String {
        switch self {
        case .hls: return "HLS"
        case .progressive(_, let itag): return "itag \(itag)"
        }
    }
}

/// Everything one plugin resolution returns for a video: audio
/// source, HLS master URL (the video player plays it directly),
/// progressive audio URL (the audio fallback / download), and
/// the true length the plugin reported.
public struct ResolvedMedia: Sendable {
    public let audio: AudioSource
    public let progressiveAudioURL: URL?
    public let hlsMasterURL: URL?
    public let trueDurationSeconds: Double?
    /// Which direct client answered (YouTube plugin
    /// `directClient`), for the dead-item diagnostic line.
    public let diagnostic: String?

    public init(audio: AudioSource, progressiveAudioURL: URL?, hlsMasterURL: URL?, trueDurationSeconds: Double?, diagnostic: String? = nil) {
        self.audio = audio
        self.progressiveAudioURL = progressiveAudioURL
        self.hlsMasterURL = hlsMasterURL
        self.trueDurationSeconds = trueDurationSeconds
        self.diagnostic = diagnostic
    }
}

enum AlohaHLSMaster {
    /// `KEY=VALUE` pairs of one HLS tag line, splitting on commas
    /// outside quoted strings (a URI may itself contain commas).
    static func parseHLSAttributes(_ text: String) -> [String: String] {
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == "," && !inQuotes {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { parts.append(current) }
        var result: [String: String] = [:]
        for part in parts {
            guard let eq = part.firstIndex(of: "=") else { continue }
            var value = String(part[part.index(after: eq)...])
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            result[String(part[..<eq])] = value
        }
        return result
    }
}
