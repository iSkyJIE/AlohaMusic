import Foundation

// MARK: - Settings backup core (Yingxia Backup.swift /
// BackupViews.swift, music mapping)
//
// Pure logic behind Settings → 备份与恢复， in AlohaCore so
// it is unit-tested on Linux: backup file encode/decode and
// round-trip, subscription-list text/parse (Yingxia
// SubscriptionList, Backup.swift:482-515), WebDAV request
// building and listing parse (Yingxia WebDAVBackup.swift).
// The UI layer (SettingsView.swift) owns presentation,
// Keychain and networking only.

/// One backup file: settings (channel keys stripped by the
/// caller), playlists, favorites, history, LX/ext source
/// metadata AND their scripts, imported lyrics. Never
/// passwords or Keychain secrets.
public struct AlohaBackupFile: Codable, Equatable {
    public var version = 1
    public var createdAt = Date()
    public var settings: Data?
    public var files: [String: Data] = [:]

    public init() {}

    /// Top-level data files carried in a backup.
    public static let fileNames = [
        "playlists.json", "favorites.json", "playback-history.json",
        "lx-sources.json", "extensions.json", "lyrics-imported.json",
    ]
    /// Script directories carried with their metadata, so a
    /// restored source actually runs on the new device:
    /// `LXSources/<id>.js`, `Extensions/<id>.ext`.
    public static let scriptDirectories: [(directory: String, suffix: String)] = [
        ("LXSources", ".js"), ("Extensions", ".ext"),
    ]

    /// Whether a backup entry name is safe to write back:
    /// an allowlisted top-level file, or one script file
    /// directly inside an allowlisted script directory.
    /// Anything else (path traversal, absolute paths, other
    /// files) is refused.
    public static func isRestorableName(_ name: String) -> Bool {
        if fileNames.contains(name) { return true }
        for (directory, suffix) in scriptDirectories {
            let prefix = directory + "/"
            guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { continue }
            let leaf = String(name.dropFirst(prefix.count))
            let stem = String(leaf.dropLast(suffix.count))
            return !stem.isEmpty && stem != "." && stem != ".."
                && !leaf.contains("/") && !leaf.contains("..")
        }
        return false
    }

    /// Collects the backup's files from the data directory.
    public static func collectFiles(dataDirectory: URL?) -> [String: Data] {
        guard let dataDirectory else { return [:] }
        var files: [String: Data] = [:]
        for name in fileNames {
            if let data = try? Data(contentsOf: dataDirectory.appendingPathComponent(name)) {
                files[name] = data
            }
        }
        for (directory, suffix) in scriptDirectories {
            let dir = dataDirectory.appendingPathComponent(directory, isDirectory: true)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            for name in names where name.hasSuffix(suffix) {
                if let data = try? Data(contentsOf: dir.appendingPathComponent(name)) {
                    files[directory + "/" + name] = data
                }
            }
        }
        return files
    }

    /// Writes restorable entries back; returns names written.
    @discardableResult
    public func writeFiles(dataDirectory: URL?) -> [String] {
        guard let dataDirectory else { return [] }
        var written: [String] = []
        for (name, data) in files where Self.isRestorableName(name) {
            let target = dataDirectory.appendingPathComponent(name)
            try? FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? data.write(to: target, options: .atomic)) != nil {
                written.append(name)
            }
        }
        return written.sorted()
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decoded(_ data: Data) throws -> AlohaBackupFile {
        try JSONDecoder().decode(AlohaBackupFile.self, from: data)
    }
}

// MARK: Subscription list (Yingxia Backup.swift:482-515)

/// Plain-text source addresses, `name,address` one per line.
/// Music mapping: LX source update addresses + extension
/// origin addresses.
public enum AlohaSubscriptionListCore {
    public struct Item: Equatable {
        public var name: String
        public var address: String
        public init(name: String, address: String) {
            self.name = name
            self.address = address
        }
    }

    public static func text(_ items: [Item]) -> String {
        items.map { item in
            let name = item.name.replacingOccurrences(of: ",", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? item.address : name + "," + item.address
        }.joined(separator: "\n") + (items.isEmpty ? "" : "\n")
    }

    public static func parse(_ text: String) -> [Item] {
        var seen = Set<String>(), items: [Item] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("//") else { continue }
            let item: Item
            if let start = line.range(of: "[A-Za-z][A-Za-z0-9+.-]*://",
                                      options: .regularExpression) {
                let address = line[start.lowerBound...]
                    .split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
                let name = line[..<start.lowerBound]
                    .trimmingCharacters(in: CharacterSet(charactersIn: ",，|:：=")
                        .union(.whitespaces))
                item = Item(name: name, address: address)
            } else if !line.contains(where: \.isWhitespace), line.contains(".") {
                item = Item(name: "", address: line)
            } else { continue }
            guard !item.address.isEmpty, seen.insert(item.address).inserted else { continue }
            items.append(item)
        }
        return items
    }
}

// MARK: WebDAV (Yingxia WebDAVBackup.swift)

public enum AlohaWebDAVCore {
    /// Backups live in the server's `Aloha` folder.
    public static func folderURL(serverURL: String) -> URL? {
        guard let base = URL(string: serverURL),
              base.scheme == "http" || base.scheme == "https",
              base.host != nil else { return nil }
        return base.appendingPathComponent("Aloha", isDirectory: true)
    }

    public static func authorization(username: String, password: String) -> String {
        "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }

    /// Backup file names from a PROPFIND depth-1 listing,
    /// newest first. Handles `<D:href>`, `<d:href>` and
    /// bare `<href>` spellings and percent-encoded names.
    public static func backupNames(listing: String) -> [String] {
        var names: [String] = []
        var rest = Substring(listing)
        while let open = rest.range(of: "href>", options: .caseInsensitive),
              let close = rest.range(of: "</", range: open.upperBound..<rest.endIndex) {
            let href = String(rest[open.upperBound..<close.lowerBound])
            rest = rest[close.upperBound...]
            let leaf = (href.removingPercentEncoding ?? href)
            let name = (leaf as NSString).lastPathComponent
            if name.hasPrefix("Aloha-"), name.hasSuffix(".json"),
               !names.contains(name) {
                names.append(name)
            }
        }
        return names.sorted(by: >)
    }

    /// Names to delete so the newest `keep` remain.
    public static func prunable(_ names: [String], keep: Int = 10) -> [String] {
        Array(names.sorted(by: >).dropFirst(keep))
    }

    /// Daily auto-backup due check (Yingxia: ≥22h since last).
    public static func autoBackupDue(autoBackup: Bool, configured: Bool,
                                     lastSuccess: Date?, now: Date = Date()) -> Bool {
        guard autoBackup, configured else { return false }
        guard let lastSuccess else { return true }
        return now.timeIntervalSince(lastSuccess) >= 22 * 3600
    }

    public static func backupName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return "Aloha-\(formatter.string(from: date)).json"
    }
}
