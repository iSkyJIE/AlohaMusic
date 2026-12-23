import Foundation

// MARK: - Music platforms (Yingxia `MusicPlatform`)
//
// The catalogs this plugin can search and the channels can resolve.
// `ext` (music extensions) is reserved for Phase 4; no catalog or
// channel claims it in Phase 1. Raw values are the identifiers used
// everywhere a platform is named: `PlaylistTrack.catalogIDs` keys,
// the subscription's `platforms` / `order` entries, and the channel
// providers' `platforms` sets — so they must stay stable.

// A music catalog the plugin searches. Each has its own song IDs;
// one recording can carry an ID in each (Phase 3 merge).
public enum MusicPlatform: String, Sendable, CaseIterable, Hashable {
    case qq
    case netease
    case migu
    case kuwo
    /// Songs from music extensions the listener imported (Phase 4).
    case ext
    /// Songs on the listener's own Subsonic-API servers (Wave 2;
    /// Yingxia `MusicPlatform.server`, `MusicOwnLibraries.swift:44,81`,
    /// 65b207d). Never a catalog: no search, no channel claims it.
    case server
    /// Audio files in folders on this device (Wave 3; Yingxia
    /// `MusicPlatform.local`, `MusicOwnLibraries.swift:44,81`,
    /// 65b207d). Never a catalog either.
    case local

    /// English display name (core has no localization; the plugin UI
    /// localizes through `music.platform.<rawValue>` keys instead).
    public var displayName: String {
        switch self {
        case .qq: return "QQ Music"
        case .netease: return "NetEase Cloud Music"
        case .migu: return "Migu Music"
        case .kuwo: return "Kuwo Music"
        case .ext: return "Music Extensions"
        case .server: return "Music Server"
        case .local: return "Local Music"
        }
    }
}

/// What a channel is asked for. The raw values are Coda's
/// `AudioQuality` names (SettingsManager.swift:4-13), passed
/// verbatim to a plugin's `playback.audio@1.getAudioSource`
/// (ScriptAudioSource.swift:41-42 `quality.rawValue`): asking
/// only "lossless" for a 母带 pick is why the tier table could
/// list 母带 while playback stayed 无损 (Jack 2026-12-21).
/// `high` keeps its old channel-contract spelling; plugin
/// calls map it to Coda's "exhigh".
public enum MusicAudioQuality: String, Codable, Sendable, Equatable {
    case standard
    case higher
    case high
    case lossless
    case hires
    case jyeffect
    case sky
    case jymaster

    /// The coarse tier a channel that only knows
    /// standard/high/lossless is asked for, so an old
    /// endpoint never receives a name it cannot read —
    /// and never gets credited with serving it.
    public var legacyTier: MusicAudioQuality {
        switch self {
        case .standard: return .standard
        case .higher, .high: return .high
        case .lossless, .hires, .jyeffect, .sky, .jymaster:
            return .lossless
        }
    }
}

/// The audio-quality setting in the settings page (Yingxia
/// `MusicSettingsView` §4, four tiers). `losslessFirst` asks
/// channels for lossless first (each channel falls back to its own
/// best lossy tier when it has no lossless — see `requiresLossless`
/// for the tier that refuses that fallback); `losslessOnly` asks
/// for lossless and refuses any lossy answer; `high` / `standard`
/// pin both channels and HLS to 320 / 128 kbps. The default is
/// `losslessFirst`. There is no lossless claim for YouTube HLS
/// audio: its renditions are only HE-AAC (~50 kbps) and LC-AAC
/// (~131 kbps), so the setting never promises lossless there.
public enum AudioQualityPreference: String, Codable, Sendable, CaseIterable {
    case losslessFirst
    case losslessOnly
    case high
    case standard

    /// Source compatibility: the old `auto` case was renamed to
    /// `losslessFirst` (same behaviour). This is a computed
    /// property, not a case, so `allCases` has the four real tiers
    /// and an old stored `"auto"` raw value no longer decodes —
    /// lenient settings decode maps it to the default, which is
    /// this same tier.
    public static var auto: AudioQualityPreference { .losslessFirst }

    /// The tier channels are asked for.
    public var channelQuality: MusicAudioQuality {
        switch self {
        case .losslessFirst, .losslessOnly: return .lossless
        case .high: return .high
        case .standard: return .standard
        }
    }

    /// Whether a channel answer counts only when it is actually
    /// lossless. Only `losslessOnly` sets this: the resolver then
    /// treats a lossy answer as that channel failing and moves on
    /// to the next route. `losslessFirst` accepts a channel's best
    /// lossy fallback (and the player labels it, per the spec
    /// footnote).
    public var requiresLossless: Bool {
        self == .losslessOnly
    }

    /// Whether the YouTube HLS master should give its best (LC-AAC)
    /// audio rendition instead of the lightest (HE-AAC) one.
    public var preferHighHLS: Bool {
        self != .standard
    }
}

/// The quality a selection is asked for (Yingxia
/// `MusicQualityPreference`, `MusicModels.swift:238-258`):
/// lossless first, lossless only, or a lossy tier. The settings
/// type `AudioQualityPreference` stays the persisted one; the
/// resolver maps it to this at the call site.
public enum MusicQualityPreference: String, Codable, Sendable, CaseIterable {
    /// Lossless when any channel has it within the budget,
    /// otherwise the best lossy stream, marked.
    case losslessPreferred
    case losslessOnly
    /// 320 kbps audio, lossy.
    case high
    /// 192 kbps audio (Coda PlaybackQualityLevel.higher,
    /// SettingsManager.swift:149-189): channels are asked
    /// for their high tier, ranking picks the stream
    /// nearest 192k.
    case higher
    /// 128 kbps audio, lossy and the lightest on data.
    case standard
    /// Hi-Res: lossless above CD depth/rate first
    /// (Coda .hires).
    case hires
    /// Master first, best tier below it otherwise
    /// (Coda .jymaster).
    case master
    /// Always the highest tier on offer (Coda
    /// alwaysHighestAudioQuality).
    case highest
    /// Spatial mix first (Coda preferSpatialAudio,
    /// PlaybackSourceResolver.swift:126-133), else the
    /// expected tier.
    case spatial
    /// The effect tier alone (Coda .jyeffect, 高清臻音）:
    /// asked only from its own 音源优选 row, never from the
    /// slider (SettingsManager.swift:4-13, :149-189).
    case effect

    /// The tier every channel is asked for (Yingxia
    /// `MusicQualityPreference.requested`).
    public var requested: MusicAudioQuality {
        switch self {
        case .losslessPreferred, .losslessOnly: return .lossless
        case .hires: return .hires
        // 母带 asks "jymaster" and 最高 asks it too (Coda
        // PlaybackQualityLevel.master.quality,
        // SettingsManager.swift:187; alwaysHighest maps to
        // .jymaster, :355); 优先全景声 asks "sky".
        case .master, .highest: return .jymaster
        case .spatial: return .sky
        case .effect: return .jyeffect
        case .high: return .high
        case .higher: return .higher
        case .standard: return .standard
        }
    }

    /// Whether the preference wants lossless audio (Yingxia
    /// `MusicQualityPreference.wantsLossless`).
    public var wantsLossless: Bool { requested.legacyTier == .lossless }

    /// From the persisted settings preference: `losslessFirst`
    /// asks lossless first (`losslessPreferred`), `losslessOnly`
    /// refuses lossy, `high` / `standard` pin the lossy tier.
    public static func from(_ settings: AudioQualityPreference) -> MusicQualityPreference {
        switch settings {
        case .losslessFirst: return .losslessPreferred
        case .losslessOnly: return .losslessOnly
        case .high: return .high
        case .standard: return .standard
        }
    }
}

/// How Now Playing looks. `standard` is the 1.0.4 look (blurred cover
/// + dark gradient); `glass` is a heavier Liquid Glass treatment of
/// the same layout. `studio` is Yingxia's studio skin (console
/// layout: large cover, transport, queue list); `turntable` is
/// Yingxia's vinyl skin (spinning record + tonearm). Both are
/// Phase 4.
public enum PlayerStyle: String, Codable, Sendable, CaseIterable {
    case standard
    case glass
    case studio
    case turntable
    case coda
}

// Old saves may name a platform that no longer exists (the
// spider platform, removed 2026-12-18): decode it as `.ext`
// instead of failing the whole playlist/favorites file.
extension MusicPlatform: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MusicPlatform(rawValue: raw) ?? .ext
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
