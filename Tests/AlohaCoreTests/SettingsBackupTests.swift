import Foundation
import XCTest
@testable import AlohaCore

// Settings backup core (Jack 2026-12-11: 功能必须能用):
// backup encode/decode round-trip incl. source scripts,
// subscription-list text/parse, WebDAV request building and
// listing parse. No network, no UI.
final class SettingsBackupTests: XCTestCase {

    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("aloha-backup-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testBackupRoundTripRestoresFilesAndScripts() throws {
        let source = try tempDirectory()
        let target = try tempDirectory()
        try Data("[1]".utf8).write(to: source.appendingPathComponent("playlists.json"))
        try Data("[2]".utf8).write(to: source.appendingPathComponent("lx-sources.json"))
        let lxDir = source.appendingPathComponent("LXSources")
        try FileManager.default.createDirectory(at: lxDir, withIntermediateDirectories: true)
        try Data("// lx script".utf8).write(to: lxDir.appendingPathComponent("abc.js"))
        let extDir = source.appendingPathComponent("Extensions")
        try FileManager.default.createDirectory(at: extDir, withIntermediateDirectories: true)
        try Data("// ext script".utf8).write(to: extDir.appendingPathComponent("xyz.ext"))
        // Not carried: downloads and stray files.
        try Data("no".utf8).write(to: source.appendingPathComponent("downloads-pending.json"))
        try Data("no".utf8).write(to: lxDir.appendingPathComponent("notes.txt"))

        var backup = AlohaBackupFile()
        backup.settings = Data("{\"theme\":1}".utf8)
        backup.files = AlohaBackupFile.collectFiles(dataDirectory: source)
        XCTAssertEqual(Set(backup.files.keys), [
            "playlists.json", "lx-sources.json",
            "LXSources/abc.js", "Extensions/xyz.ext",
        ])

        let decoded = try AlohaBackupFile.decoded(backup.encoded())
        XCTAssertEqual(decoded.files, backup.files)
        XCTAssertEqual(decoded.settings, backup.settings)

        let written = decoded.writeFiles(dataDirectory: target)
        XCTAssertEqual(written, [
            "Extensions/xyz.ext", "LXSources/abc.js",
            "lx-sources.json", "playlists.json",
        ])
        XCTAssertEqual(
            try String(contentsOf: target.appendingPathComponent("LXSources/abc.js"),
                       encoding: .utf8),
            "// lx script")
        XCTAssertEqual(
            try String(contentsOf: target.appendingPathComponent("playlists.json"),
                       encoding: .utf8),
            "[1]")
    }

    func testRestoreRefusesTraversalAndUnknownFiles() throws {
        let target = try tempDirectory()
        var backup = AlohaBackupFile()
        backup.files = [
            "../escape.json": Data("x".utf8),
            "LXSources/../../escape.js": Data("x".utf8),
            "/tmp/absolute.js": Data("x".utf8),
            "secret.keychain": Data("x".utf8),
            "favorites.json": Data("ok".utf8),
        ]
        XCTAssertEqual(backup.writeFiles(dataDirectory: target), ["favorites.json"])
        XCTAssertFalse(AlohaBackupFile.isRestorableName("LXSources/.js"))
        XCTAssertTrue(AlohaBackupFile.isRestorableName("Extensions/a.ext"))
    }

    func testSubscriptionTextAndParseRoundTrip() {
        let items = [
            AlohaSubscriptionListCore.Item(name: "星海,源", address: "https://a.example/lx.js"),
            AlohaSubscriptionListCore.Item(name: "", address: "https://b.example/ext.js"),
        ]
        let text = AlohaSubscriptionListCore.text(items)
        XCTAssertEqual(text, "星海 源,https://a.example/lx.js\nhttps://b.example/ext.js\n")
        XCTAssertEqual(AlohaSubscriptionListCore.parse(text), [
            AlohaSubscriptionListCore.Item(name: "星海 源", address: "https://a.example/lx.js"),
            AlohaSubscriptionListCore.Item(name: "", address: "https://b.example/ext.js"),
        ])
    }

    func testSubscriptionParseSkipsCommentsBlanksAndDuplicates() {
        let parsed = AlohaSubscriptionListCore.parse("""
        # comment
        // comment

        名字：https://a.example/lx.js
        https://a.example/lx.js
        example.com/bare.js
        not an address line
        """)
        XCTAssertEqual(parsed, [
            AlohaSubscriptionListCore.Item(name: "名字", address: "https://a.example/lx.js"),
            AlohaSubscriptionListCore.Item(name: "", address: "example.com/bare.js"),
        ])
        XCTAssertEqual(AlohaSubscriptionListCore.text([]), "")
    }

    func testWebDAVFolderAndAuthorization() {
        XCTAssertTrue(
            AlohaWebDAVCore.folderURL(serverURL: "https://dav.jianguoyun.com/dav/")?
                .absoluteString.hasPrefix("https://dav.jianguoyun.com/dav/Aloha") == true)
        XCTAssertNil(AlohaWebDAVCore.folderURL(serverURL: "dav.jianguoyun.com"))
        XCTAssertNil(AlohaWebDAVCore.folderURL(serverURL: "ftp://example.com/dav"))
        XCTAssertEqual(AlohaWebDAVCore.authorization(username: "u", password: "p"),
                       "Basic " + Data("u:p".utf8).base64EncodedString())
    }

    func testWebDAVListingParseAndPrune() {
        let listing = """
        <D:multistatus><D:response><D:href>/dav/Aloha/</D:href></D:response>
        <D:response><D:href>/dav/Aloha/Aloha-20261210-010000.json</D:href></D:response>
        <d:response><d:href>/dav/Aloha/Aloha-20261211-010000.json</d:href></d:response>
        <D:response><D:href>/dav/Aloha/other.txt</D:href></D:response></D:multistatus>
        """
        let names = AlohaWebDAVCore.backupNames(listing: listing)
        XCTAssertEqual(names, ["Aloha-20261211-010000.json", "Aloha-20261210-010000.json"])
        let many = (1...12).map { String(format: "Aloha-202612%02d-000000.json", $0) }
        XCTAssertEqual(AlohaWebDAVCore.prunable(many),
                       ["Aloha-20261202-000000.json", "Aloha-20261201-000000.json"])
    }

    func testWebDAVAutoBackupDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(AlohaWebDAVCore.autoBackupDue(
            autoBackup: true, configured: true, lastSuccess: nil, now: now))
        XCTAssertFalse(AlohaWebDAVCore.autoBackupDue(
            autoBackup: true, configured: true,
            lastSuccess: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(AlohaWebDAVCore.autoBackupDue(
            autoBackup: true, configured: true,
            lastSuccess: now.addingTimeInterval(-23 * 3600), now: now))
        XCTAssertFalse(AlohaWebDAVCore.autoBackupDue(
            autoBackup: false, configured: true, lastSuccess: nil, now: now))
        XCTAssertFalse(AlohaWebDAVCore.autoBackupDue(
            autoBackup: true, configured: false, lastSuccess: nil, now: now))
    }
}
