import Foundation

// MARK: - CloudMusic subscription channels (Yingxia `CloudMusic`)
//
// The music channels: the services that turn a catalog song ID into
// a temporary audio address. None of them is part of the app. The
// public subscription (`CloudSources`) lists them under
// `yingxiaMusic`, with what each is called, the catalogs it plays,
// the order to ask them in, and the script that asks them.
//
// This plugin does NOT run that script: the resolvers in
// ChannelProviders.swift are native Swift reimplementations of the
// channels' public HTTP behaviour (same endpoints, same request
// shapes, same response parsing — the endpoints are facts, the code
// is fresh). What this file does is the subscription half: parse the
// listing and hold the channel list + order + notes. Nothing is
// bundled: without a subscription the listener added, the listing
// is empty (Jack 2026-12-12, Yingxia model).

/// One channel, as the subscription describes it.
public struct CloudChannel: Hashable, Sendable {
    public let id: String
    public let platforms: Set<MusicPlatform>
    /// Requests the channel allows every five minutes, when it sets
    /// a limit (GD 50, Xinghai 30).
    public let budget: Int?
    public let names: [String: String]
    public let details: [String: String]
    public let credits: [String: String]
    public let keyLabels: [String: String]

    public init(
        id: String,
        platforms: Set<MusicPlatform>,
        budget: Int? = nil,
        names: [String: String] = [:],
        details: [String: String] = [:],
        credits: [String: String] = [:],
        keyLabels: [String: String] = [:]
    ) {
        self.id = id
        self.platforms = platforms
        self.budget = budget
        self.names = names
        self.details = details
        self.credits = credits
        self.keyLabels = keyLabels
    }

    /// Pick a localized text: the requested language, else English,
    /// else the channel id. `languageCode` is "zh-Hans" / "en" (the
    /// plugin passes its effective language).
    public static func pick(_ texts: [String: String], languageCode: String) -> String? {
        texts[languageCode] ?? texts["en"]
    }

    public func displayName(languageCode: String) -> String {
        Self.pick(names, languageCode: languageCode) ?? id
    }

    /// The catalogs it plays, in words.
    public func detail(languageCode: String) -> String {
        Self.pick(details, languageCode: languageCode) ?? ""
    }

    /// What the player shows while the channel's audio plays, for a
    /// service that asks to be named.
    public func credit(languageCode: String) -> String? {
        Self.pick(credits, languageCode: languageCode)
    }

    /// The name of the key the listener must enter before the
    /// channel is used; nil when it needs none.
    public func keyLabel(languageCode: String) -> String? {
        Self.pick(keyLabels, languageCode: languageCode)
    }
}

/// The order channels are asked in: each catalog's first choice,
/// then the fallbacks.
public struct MusicRoutes: Sendable {
    public struct Route: Hashable, Sendable {
        public var platform: MusicPlatform
        public var provider: String
        public init(_ platform: MusicPlatform, _ provider: String) {
            self.platform = platform
            self.provider = provider
        }
    }

    public var order: [Route]
    /// How many of `order`, from the start, are first choices
    /// (Yingxia runs those side by side; Phase 1 ran everything
    /// serially and ignored this, Phase 3 uses it).
    public var primaries: Int

    /// Whether `candidate` is one of the first choices
    /// (Yingxia `MusicRoutes.isPrimary`,
    /// `MusicCloudChannels.swift:123-128`).
    public func isPrimary(_ candidate: Route) -> Bool {
        order.prefix(primaries).contains(candidate)
    }

    public init(order: [Route], primaries: Int) {
        self.order = order
        self.primaries = primaries
    }
}

/// What `yingxiaMusic` says.
public struct CloudMusicListing: Sendable {
    public let api: String
    public let channels: [CloudChannel]
    public let routes: MusicRoutes
    public let noteTexts: [[String: String]]

    public init(api: String, channels: [CloudChannel], routes: MusicRoutes, noteTexts: [[String: String]]) {
        self.api = api
        self.channels = channels
        self.routes = routes
        self.noteTexts = noteTexts
    }

    public func channel(_ id: String) -> CloudChannel? {
        channels.first { $0.id == id }
    }

    /// What the listener should know about the channels, under their
    /// switches.
    public func notes(languageCode: String) -> [String] {
        noteTexts.compactMap { CloudChannel.pick($0, languageCode: languageCode) }
    }

    /// Parse the `yingxiaMusic` object of a subscription document.
    /// Pure, covered by tests.
    public static func parse(_ data: Data) throws -> CloudMusicListing {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let music = root["yingxiaMusic"] as? [String: Any] else {
            throw SourceError.invalidResponse("subscription: no yingxiaMusic")
        }
        return try parseListing(music)
    }

    static func parseListing(_ json: [String: Any]) throws -> CloudMusicListing {
        guard let api = json["api"] as? String, !api.isEmpty else {
            throw SourceError.invalidResponse("subscription: no api")
        }
        let channels: [CloudChannel] = ((json["channels"] as? [[String: Any]]) ?? []).compactMap { item -> CloudChannel? in
            guard let id = item["id"] as? String, !id.isEmpty else { return nil }
            let platforms = Set(((item["platforms"] as? [String]) ?? []).compactMap { MusicPlatform(rawValue: $0) })
                .subtracting([.ext])
            guard !platforms.isEmpty else { return nil }
            let budgetValue = (item["budget"] as? NSNumber)?.intValue
            return CloudChannel(
                id: id,
                platforms: platforms,
                budget: budgetValue.flatMap { $0 > 0 ? $0 : nil },
                names: texts(item["names"]),
                details: texts(item["details"]),
                credits: texts(item["credit"]),
                keyLabels: texts(item["key"]))
        }
        guard !channels.isEmpty else {
            throw SourceError.invalidResponse("subscription: no channels")
        }
        let order: [MusicRoutes.Route] = ((json["order"] as? [[String]]) ?? []).compactMap { pair in
            guard pair.count == 2,
                  let platform = MusicPlatform(rawValue: pair[0]),
                  channels.contains(where: { $0.id == pair[1] && $0.platforms.contains(platform) }) else { return nil }
            return MusicRoutes.Route(platform, pair[1])
        }
        let primaries = (json["primaries"] as? NSNumber)?.intValue ?? 0
        return CloudMusicListing(
            api: api,
            channels: channels,
            routes: MusicRoutes(order: order, primaries: max(0, min(order.count, primaries))),
            noteTexts: ((json["notes"] as? [[String: Any]]) ?? []).map { texts($0) })
    }

    static func texts(_ value: Any?) -> [String: String] {
        (value as? [String: Any])?.compactMapValues { $0 as? String } ?? [:]
    }
}

extension CloudMusicListing {
    /// No channels: nothing is built in. Channels arrive only
    /// from a subscription the listener added (Yingxia
    /// `CloudSources`: "No subscription address is bundled or
    /// fetched automatically", `CloudSources.swift:3-5`;
    /// `CloudMusic.current` is nil until then,
    /// `MusicCloudChannels.swift:102-103`).
    public static let empty = CloudMusicListing(
        api: "", channels: [],
        routes: MusicRoutes(order: [], primaries: 0), noteTexts: [])
}
