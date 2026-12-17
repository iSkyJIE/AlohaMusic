import Foundation

// MARK: - Spider music sources (Yingxia `MusicSpiderRows`)
//
// Sources from the listener's subscription that are marked
// as music sources, plus the ones whose names say music
// (Yingxia 1.8.55 `App/MusicSourcePages.swift:55-79`).
//
// What Aloha can really hold today, and what it cannot:
//
// - The one subscription document Aloha retains is the
//   official-source document the listener added by address
//   (cached whole as `tvbox-music.json`,
//   CloudMusicSubscription `addOfficialSource`). A tvbox
//   document may carry a `sites` list beside `yingxiaMusic`;
//   those sites are parsed here and listed. Nothing is
//   bundled and nothing is added by default: no added
//   address, no sites (Jack 2026-12-14).
// - Marking a site music / video / automatic is persisted
//   (`MusicSpiderMarks`), and names that look like music
//   are suggested, exactly the Yingxia row split.
// - Aloha has no TVBox spider runtime: a marked source's
//   search, charts and playback cannot run yet. The page
//   says so in its note instead of pretending; the mark,
//   the list and the provider id (`spider:<mark id>`, ready
//   for `MusicPlayOrder`) are real. Stated gap, not filled.

/// One site of a tvbox subscription document (`sites[]`).
/// Only the fields the Spider Sources page needs are kept;
/// `api` is the spider entry the document declares (a jar
/// class, a JS address, …) and is shown nowhere — it is
/// kept so a future runtime has the document's own value.
public struct MusicSpiderSite: Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    /// The document's site type (0 = XML, 1 = JSON,
    /// 3 = spider), when it declares one.
    public var type: Int?
    public var api: String?

    public init(key: String, name: String, type: Int? = nil, api: String? = nil) {
        self.key = key
        self.name = name
        self.type = type
        self.api = api
    }

    public var id: String { key }

    /// The mark id: this site within the document it came
    /// from (Yingxia `SourceMediaKinds.id(site, origin:)`,
    /// MusicSourcePages.swift:60; its exact spelling is not
    /// in the extracted source, so Aloha's is its own).
    public func markID(origin: URL) -> String {
        origin.absoluteString + "#" + key
    }

    /// The Play Order provider id this source will answer
    /// under once a spider runtime exists (Yingxia
    /// `.spiderSource(row.id)`, MusicSourcePages.swift:126).
    public func providerID(origin: URL) -> String {
        "spider:" + markID(origin: origin)
    }

    /// Parse the `sites` list of a subscription document.
    /// A document without one (the official source's own
    /// document may be channels-only) parses to no sites —
    /// never an error, and never a bundled substitute.
    /// Entries without a key are dropped, a missing name
    /// falls back to the key, and a repeated key keeps its
    /// first entry, in document order.
    public static func parse(_ data: Data) -> [MusicSpiderSite] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sites = root["sites"] as? [[String: Any]] else {
            return []
        }
        var seen: Set<String> = []
        var result: [MusicSpiderSite] = []
        for item in sites {
            guard let key = (item["key"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            let name = (item["name"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(MusicSpiderSite(
                key: key,
                name: (name?.isEmpty == false) ? name! : key,
                type: (item["type"] as? NSNumber)?.intValue,
                api: item["api"] as? String))
        }
        return result
    }

    /// Whether a name says music, for the Suggested list
    /// (Yingxia `AudioSources.looksLikeMusic(name:)`,
    /// MusicSourcePages.swift:74; that function is not in
    /// the extracted source, so this keyword test is
    /// Aloha's own and kept conservative — a plain
    /// substring match over the lowercased name).
    public static func looksLikeMusic(name: String) -> Bool {
        let lowered = name.lowercased()
        let words = [
            "music", "音乐", "音樂", "歌曲", "听歌", "聽歌",
            "音频", "音頻", "电台", "電台", "mp3", "audio",
        ]
        return words.contains { lowered.contains($0) }
    }
}

/// How a spider source is used (Yingxia `SourceMediaKind`,
/// MusicSourcePages.swift:14-27): left to its name, marked
/// music, or marked video.
public enum MusicSpiderKind: String, CaseIterable, Sendable {
    case automatic, music, video
}

/// The persisted marks, by mark id (Yingxia
/// `SourceMediaKinds.all()` / `kind` / `setMediaKind`,
/// MusicSourcePages.swift:31,67,119,133-145,154,160).
/// Automatic is the absence of an entry, so a source the
/// listener never touched is suggested by name alone.
public enum MusicSpiderMarks {
    public static let key = "aloha.musicSpiderKinds"

    public static func all(_ defaults: UserDefaults = .standard) -> [String: MusicSpiderKind] {
        let raw = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        return raw.compactMapValues { MusicSpiderKind(rawValue: $0) }
            .filter { $0.value != .automatic }
    }

    public static func kind(
        _ markID: String, defaults: UserDefaults = .standard
    ) -> MusicSpiderKind {
        all(defaults)[markID] ?? .automatic
    }

    public static func set(
        _ kind: MusicSpiderKind, for markID: String,
        defaults: UserDefaults = .standard
    ) {
        var marks = all(defaults)
        if kind == .automatic {
            marks.removeValue(forKey: markID)
        } else {
            marks[markID] = kind
        }
        defaults.set(
            marks.mapValues(\.rawValue), forKey: key)
    }
}

/// The marked and suggested rows for the Spider Sources
/// page (Yingxia `MusicSpiderRows`,
/// MusicSourcePages.swift:55-79): marked music in document
/// order, marked video left out entirely, and the rest
/// suggested when the name says music.
public struct MusicSpiderRows: Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public var site: MusicSpiderSite
        public var origin: URL
        public var id: String { site.markID(origin: origin) }
        public init(site: MusicSpiderSite, origin: URL) {
            self.site = site
            self.origin = origin
        }
    }

    public var marked: [Row]
    public var suggested: [Row]

    public init(
        sites: [MusicSpiderSite], origin: URL?,
        marks: [String: MusicSpiderKind]
    ) {
        guard let origin else {
            marked = []
            suggested = []
            return
        }
        var marked: [Row] = []
        var suggested: [Row] = []
        for site in sites {
            let row = Row(site: site, origin: origin)
            switch marks[row.id] {
            case .music:
                marked.append(row)
            case .video:
                break
            default:
                if MusicSpiderSite.looksLikeMusic(name: site.name) {
                    suggested.append(row)
                }
            }
        }
        self.marked = marked
        self.suggested = suggested
    }
}
