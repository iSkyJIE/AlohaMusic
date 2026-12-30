import Foundation

// MARK: - Plugin manifest, provider id, JSON values
//
// Ported from Coda 0.1.6 (575e364):
// - `AlohaJSONValue` / `AlohaPluginData`:
//   `Sources/Coda/Core/Models/JSONValue.swift:1-113`, verbatim
//   apart from names.
// - `AlohaPluginProvider`: `MusicProvider`
//   (`Sources/Coda/Core/Storage/MusicProvider.swift:6-55`) — a
//   platform id is an open `[a-z0-9._-]` string any plugin may
//   bring, not a fixed enum; the five legacy ids are the ones
//   saved data may name. `name` reads the installed plugin's
//   source name (Coda: the descriptor's), else the localized
//   legacy name, else the id.
// - `AlohaPluginManifest` / `AlohaSemanticVersion`:
//   `Sources/Coda/Core/Plugins/PluginManifest.swift:1-214`,
//   verbatim apart from names, localized errors (zh-Hans is
//   Coda's text, Coda -> Aloha) and the host version above.
//   The manifest's `coda: 1` field and the `coda.*@1`
//   capability ids keep their names: they are the package
//   format plugins are written against.


/// Any JSON value, kept as it is: a plugin's private data on a song or a
/// playlist, handed back to it unchanged.
enum AlohaJSONValue: Hashable, Sendable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([AlohaJSONValue])
    case object([String: AlohaJSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([AlohaJSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: AlohaJSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value):
            if value.rounded() == value, abs(value) < 1e15 { try container.encode(Int64(value)) } else { try container.encode(value) }
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// From a `JSONSerialization` value; nil for anything JSON cannot hold.
    init?(any value: Any?) {
        switch value {
        case nil, is NSNull: self = .null
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { self = .bool(number.boolValue) } else { self = .number(number.doubleValue) }
        case let string as String: self = .string(string)
        case let array as [Any]:
            var items: [AlohaJSONValue] = []
            for item in array { guard let mapped = AlohaJSONValue(any: item) else { return nil }; items.append(mapped) }
            self = .array(items)
        case let object as [String: Any]:
            var items: [String: AlohaJSONValue] = [:]
            for (key, item) in object { guard let mapped = AlohaJSONValue(any: item) else { return nil }; items[key] = mapped }
            self = .object(items)
        default: return nil
        }
    }

    /// As a `JSONSerialization` value.
    var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value): return value.rounded() == value && abs(value) < 1e15 ? Int(value) as Any : value
        case .string(let value): return value
        case .array(let value): return value.map(\.any)
        case .object(let value): return value.mapValues(\.any)
        }
    }

    var string: String? {
        switch self {
        case .string(let value): return value
        case .number(let value): return value.rounded() == value ? String(Int64(value)) : String(value)
        default: return nil
        }
    }

    var object: [String: AlohaJSONValue]? { if case .object(let value) = self { value } else { nil } }
}

/// A plugin's private data on an item.
typealias AlohaPluginData = [String: AlohaJSONValue]

extension AlohaJSONValue {
    var array: [AlohaJSONValue]? { if case .array(let value) = self { value } else { nil } }
    var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    var double: Double? {
        switch self {
        case .number(let value): value
        case .string(let value): Double(value)
        default: nil
        }
    }
    var int: Int? { double.flatMap { $0.isFinite ? Int($0) : nil } }
    var isNull: Bool { self == .null }

    subscript(key: String) -> AlohaJSONValue? { object?[key] }

    /// Encodes a Swift value through JSONSerialization.
    static func from(_ value: Any?) -> AlohaJSONValue { AlohaJSONValue(any: value) ?? .null }
}

extension AlohaJSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(arrayLiteral elements: AlohaJSONValue...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, AlohaJSONValue)...) { self = .object(Dictionary(elements, uniquingKeysWith: { $1 })) }
    init(nilLiteral: ()) { self = .null }
}


/// A music platform, by its stable id. Any installed plugin can bring one;
/// the five ids below are the platforms saved data already names (their
/// songs, playlists and saved accounts keep these ids), not built-in ones.
/// (Coda `MusicProvider`, `MusicProvider.swift:6-55`.)
struct AlohaPluginProvider: RawRepresentable, Hashable, Codable, Identifiable, Sendable, CustomStringConvertible {
    let rawValue: String

    /// Nil for an id no platform could have: empty, or outside `[a-z0-9._-]`.
    init?(rawValue: String) {
        guard Self.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    private init(known rawValue: String) { self.rawValue = rawValue }

    static func isValid(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_" || $0 == "."
        }
    }

    static let netease = AlohaPluginProvider(known: "netease")
    static let qq = AlohaPluginProvider(known: "qq")
    static let kugou = AlohaPluginProvider(known: "kugou")
    static let qishui = AlohaPluginProvider(known: "qishui")
    static let bodian = AlohaPluginProvider(known: "bodian")

    /// Platforms stored data may name from before plugins.
    static let legacy: [AlohaPluginProvider] = [.netease, .qq, .kugou, .qishui, .bodian]

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let value = AlohaPluginProvider(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid platform id \(raw)"))
        }
        self = value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var id: String { rawValue }
    var description: String { rawValue }

    /// The installed plugin's name for this platform, else the
    /// legacy platform's localized name, else the id itself.
    /// A platform with no installed plugin is never shown in
    /// accounts/login; this is for labels that name one anyway
    /// (legacy handover, plugin detail).
    var name: String {
        if let installed = AlohaPluginSourceDirectory.name(rawValue) { return installed }
        switch self {
        case .netease: return L.string("accounts.platform.netease")
        case .qq: return L.string("accounts.platform.qq")
        case .kugou: return L.string("accounts.platform.kugou")
        case .qishui: return L.string("accounts.platform.qishui")
        case .bodian: return L.string("accounts.platform.bodian")
        default: return rawValue
        }
    }
}


/// A plugin's `plugin.json`: what it is and what it offers, readable without
/// running it. See Coda docs/architecture/plugin-system.md §3.
struct AlohaPluginManifest: Codable, Hashable, Sendable {
    /// The plugin format's major version this host reads.
    static let formatVersion = 1
    /// Standard capabilities this host implements, by id@version.
    static let hostCapabilities: Set<String> = [
        "search@1", "songs@1", "playback.audio@1", "reports@1", "lyrics@1", "auth@1", "library@1", "catalog@1",
        "recommendations@1", "explore@1", "mutations@1", "covers@1",
        "coda.home@1", "coda.charts@1", "coda.browse@1", "coda.comments@1", "coda.cloud@1", "coda.stats@1",
        "coda.settingsSync@1",
    ]
    static let permissions: Set<String> = ["net", "storage", "secrets", "ui.web", "files.pick"]

    struct Text: Codable, Hashable, Sendable {
        /// By language (`zh-Hans`, `en`…); a plain string reads as every language.
        var values: [String: String]

        init(_ text: String) { values = ["": text] }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) { values = ["": text] }
            else { values = try container.decode([String: String].self) }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            if values.count == 1, let text = values[""] { try container.encode(text) } else { try container.encode(values) }
        }

        /// The text in the user's language, or the first one given.
        var localized: String {
            // Interface language only, never the system
            // list (Jack: host passes interface language).
            let language = AppLanguage.resolvedLanguage()
            if let text = values[language] { return text }
            let base = String(language.prefix { $0 != "-" })
            let variants = values.keys
                .filter { $0 == base || $0.hasPrefix(base + "-") }
                .sorted()
            if let key = variants.first, let text = values[key] { return text }
            return values[""] ?? values["zh-Hans"] ?? values["zh-Hant"]
                ?? values["en"]
                ?? values.sorted { $0.key < $1.key }.first?.value ?? ""
        }
    }

    struct Mark: Codable, Hashable, Sendable {
        /// Image in the package (`assets/mark.png`). Not drawn yet.
        var image: String?
        /// SwiftUI `Path` description on a 24-point grid, filled; or one
        /// character, drawn in a ring.
        var glyph: String?
        /// Four related tones, `#RRGGBB`.
        var palette: [String]?
    }

    struct Source: Codable, Hashable, Sendable {
        var id: String
        var name: Text
        var shortName: Text?
        var mark: Mark?
        var requires: [String]
        var enableNotice: Text?
        /// The source document address this source reads at
        /// runtime, when it has one (官方源's tvbox document).
        /// Declared by the plugin so the host can show it on
        /// the source detail page like an LX source address,
        /// without hardcoding it (Jack 2026-12-17: 官方源
        /// 地址也要显示网址；2026-12-14: nothing built in).
        /// Optional and unknown to Coda, whose decoder ignores
        /// it, so the package stays Coda-compatible.
        var address: String?
    }

    /// One LX custom source a plugin declares for the host to
    /// install into the LX list when the plugin itself is
    /// installed or approved (Jack 2026-12-20: adding LX
    /// sources must not need a host update — the 默认音源
    /// plugin carries the list, the host only fetches each
    /// script at install time and puts it in the LX list,
    /// exactly like a manual import; parsing stays in the
    /// LX scripts, nothing is built into the host).
    /// Optional and unknown to Coda, whose decoder ignores
    /// it, so the package stays Coda-compatible.
    struct LXSourceDecl: Codable, Hashable, Sendable {
        /// Script address, fetched at install time and kept
        /// as the LX source's update origin.
        var url: String
        /// Whether a newly installed source starts enabled;
        /// an existing source keeps its switch either way.
        var enabled: Bool?
    }

    struct Legacy: Codable, Hashable, Sendable {
        /// The keychain items of the platform's saved session to hand over.
        var keychain: [String]?
    }

    var coda: Int
    var id: String
    var name: Text
    var version: String
    var author: String?
    var description: Text?
    var main: String
    var host: String?
    var locales: String?
    var assets: String?
    var permissions: [String]?
    /// Hosts the plugin may reach; `*` for any, `*.example.com` for subdomains.
    var hosts: [String]?
    var secrets: [String]?
    var sources: [Source]
    var legacy: [String: Legacy]?
    var lxSources: [LXSourceDecl]?
    var updateURL: String?
    var repository: String?
    var bugs: String?

    enum Problem: LocalizedError, Equatable {
        case format(Int)
        case invalidID(String)
        case invalidSourceID(String)
        case duplicateSource(String)
        case noSources
        case unknownCapability(String)
        case unknownPermission(String)
        case invalidMain
        case invalidVersion(String)
        case legacyNotASource(String)
        case unknownLegacyPlatform(String)
        case hostTooOld(String)

        var errorDescription: String? {
            switch self {
            case .format(let value): return String(format: L.string("plugin.error.formatVersion"), value)
            case .invalidID(let id): return String(format: L.string("plugin.error.invalidID"), id)
            case .invalidSourceID(let id): return String(format: L.string("plugin.error.invalidSourceID"), id)
            case .duplicateSource(let id): return String(format: L.string("plugin.error.duplicateSource"), id)
            case .noSources: return L.string("plugin.error.noSources")
            case .unknownCapability(let id): return String(format: L.string("plugin.error.unknownCapability"), id)
            case .unknownPermission(let name): return String(format: L.string("plugin.error.unknownPermission"), name)
            case .invalidMain: return L.string("plugin.error.invalidMain")
            case .invalidVersion(let value): return String(format: L.string("plugin.error.invalidVersion"), value)
            case .legacyNotASource(let id): return String(format: L.string("plugin.error.legacyNotSource"), id)
            case .unknownLegacyPlatform(let id): return String(format: L.string("plugin.error.unknownLegacy"), id)
            case .hostTooOld(let range): return String(format: L.string("plugin.error.hostTooOld"), range)
            }
        }
    }

    /// Checks everything that can be checked without running the plugin. A bare
    /// executable (`swift run`) has no version, so `host` is not checked there.
    func validate(hostVersion: String? = AlohaPluginManifest.hostVersion) throws {
        guard coda == Self.formatVersion else { throw Problem.format(coda) }
        guard Self.isValidID(id) else { throw Problem.invalidID(id) }
        guard AlohaSemanticVersion(version) != nil else { throw Problem.invalidVersion(version) }
        guard !main.isEmpty, !main.hasPrefix("/"), !main.contains(".."), main.hasSuffix(".js") else { throw Problem.invalidMain }
        guard !sources.isEmpty else { throw Problem.noSources }
        var seen = Set<String>()
        for source in sources {
            guard AlohaPluginProvider(rawValue: source.id) != nil else { throw Problem.invalidSourceID(source.id) }
            guard seen.insert(source.id).inserted else { throw Problem.duplicateSource(source.id) }
            for capability in source.requires where !Self.hostCapabilities.contains(capability) {
                throw Problem.unknownCapability(capability)
            }
        }
        for permission in permissions ?? [] where !Self.permissions.contains(permission) {
            throw Problem.unknownPermission(permission)
        }
        for (platform, _) in legacy ?? [:] {
            guard seen.contains(platform) else { throw Problem.legacyNotASource(platform) }
            guard let provider = AlohaPluginProvider(rawValue: platform), AlohaPluginProvider.legacy.contains(provider) else {
                throw Problem.unknownLegacyPlatform(platform)
            }
        }
        if let host, let hostVersion, !AlohaSemanticVersion.satisfies(hostVersion, range: host) { throw Problem.hostTooOld(host) }
    }

    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-"
        }
    }

    func allows(permission: String) -> Bool { (permissions ?? []).contains(permission) }

    /// Whether the plugin may reach `host` (`hosts` patterns; none declared allows none).
    func allows(host: String) -> Bool {
        let host = host.lowercased()
        return (hosts ?? []).contains { pattern in
            let pattern = pattern.lowercased()
            if pattern == "*" { return true }
            if pattern.hasPrefix("*.") {
                let base = String(pattern.dropFirst(2))
                return host == base || host.hasSuffix("." + base)
            }
            return host == pattern
        }
    }

    /// The Coda host API this build implements. A manifest's
    /// `host` range and `coda.version` name the Coda host, not
    /// Aloha's own version (1.0.141), so both read this.
    // 0.1.7 (Wow-CaiCai/Coda 1e8deb6): login window gained
    // sms/web (CHANGELOG 0.1.7) and `coda.ui.openPage`
    // (PluginHostPreload.swift:413-425, PluginRuntime.swift:
    // 88-105/702-789, PluginWebPage.swift) — Qishui 1.1.1
    // login checks for it and refuses without it. Ported
    // whole; hostCapabilities match PluginManifest.swift:9-15.
    static let hostVersion = "0.1.7"
    static var appVersion: String { hostVersion }
}

/// `major.minor.patch`, compared numerically.
struct AlohaSemanticVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    let parts: [Int]

    init?(_ text: String) {
        let core = text.trimmingCharacters(in: .whitespaces).split(separator: "-", maxSplits: 1).first.map(String.init) ?? ""
        let numbers = core.split(separator: ".").map { Int($0) }
        guard (1...3).contains(numbers.count), numbers.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        parts = numbers.map { $0! } + Array(repeating: 0, count: 3 - numbers.count)
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (lhs: AlohaSemanticVersion, rhs: AlohaSemanticVersion) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }

    /// `>=0.2.0`, `<1.0.0`, `>=0.2 <1`, `0.2.0` (exact), `*`; space-separated terms all hold.
    static func satisfies(_ version: String, range: String) -> Bool {
        guard let value = AlohaSemanticVersion(version) else { return true }
        for term in range.split(separator: " ") where term != "*" {
            let text = String(term)
            if let op = [">=", "<=", ">", "<", "="].first(where: { text.hasPrefix($0) }) {
                guard let bound = AlohaSemanticVersion(String(text.dropFirst(op.count))) else { return false }
                let holds: Bool = switch op {
                case ">=": value >= bound
                case "<=": value <= bound
                case ">": value > bound
                case "<": value < bound
                default: value == bound
                }
                if !holds { return false }
            } else {
                guard let bound = AlohaSemanticVersion(text), bound == value else { return false }
            }
        }
        return true
    }
}

extension AlohaPluginData {
    /// Where a plugin item keeps the plugin's own id for it.
    /// (Coda `PluginData.handleKey`,
    /// `PlatformReferences.swift:183-186`.)
    static let handleKey = "_id"
}
