import Foundation
import XCTest
@testable import AlohaCore

// LX source header parsing, quality selection, musicInfo building,
// and the checksum — all pure logic, no JavaScriptCore.

final class LXSourceTests: XCTestCase {

    private static let script = """
        /**
         * @name       Test Source
         * @description A test LX source
         * @version    1.2.3
         * @author     Tester
         * @homepage   https://example.com/source.js
         */
        lx.on('request', (req) => { return 'https://example.com/audio.mp3'; });
        lx.send('inited', { sources: { tx: { type: 'music', actions: ['musicUrl'], qualitys: ['320k'] } } });
        """

    // MARK: Header parsing

    func testParseFullHeader() {
        let info = LXSourceInfo.parseHeader(script: Self.script)
        XCTAssertEqual(info.name, "Test Source")
        XCTAssertEqual(info.description, "A test LX source")
        XCTAssertEqual(info.version, "1.2.3")
        XCTAssertEqual(info.author, "Tester")
        XCTAssertEqual(info.homepage, "https://example.com/source.js")
    }

    func testParseHeaderWithBOMAndLeadingWhitespace() {
        let info = LXSourceInfo.parseHeader(script: "\u{FEFF}\n\n" + Self.script)
        XCTAssertEqual(info.name, "Test Source")
    }

    func testParseHeaderMissingNameDefaults() {
        let info = LXSourceInfo.parseHeader(script: "/**\n * @version 2.0\n */\nfoo();")
        XCTAssertEqual(info.name, LXSourceInfo.defaultName)
        XCTAssertEqual(info.version, "2.0")
        XCTAssertEqual(info.description, "")
    }

    func testParseHeaderNoBlockReturnsDefaults() {
        let info = LXSourceInfo.parseHeader(script: "lx.send('inited', {});")
        XCTAssertEqual(info.name, LXSourceInfo.defaultName)
        XCTAssertEqual(info.version, "")
    }

    func testParseHeaderTruncatesLongValues() {
        let longName = String(repeating: "a", count: 40)
        let info = LXSourceInfo.parseHeader(script: "/**\n * @name \(longName)\n */")
        XCTAssertEqual(info.name.count, 24)
    }

    func testParseHeaderIgnoresSecondBlock() {
        let info = LXSourceInfo.parseHeader(script: "/**\n * @name First\n */\n/**\n * @name Second\n */")
        XCTAssertEqual(info.name, "First")
    }

    // MARK: Quality selection

    func testQualityLosslessPrefersFlac() {
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .lossless, declared: [.q320k, .flac, .q128k]),
            .flac)
        // Coda token(for:declared:) never asks above the
        // wanted tier: lossless wants flac, flac24bit is
        // a rung above it, so the highest declared token
        // not above flac is q320k.
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .lossless, declared: [.flac24bit, .q320k]),
            .q320k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .lossless, declared: [.q128k]),
            .q128k)
    }

    // Coda token(for:declared:) (CustomAudioSource
    // .swift:445-471): the highest declared token not
    // above the wanted tier, the lowest when all are
    // above it.
    func testQualityHighFallsBackTo128k() {
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .high, declared: [.flac, .q128k]),
            .q128k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .high, declared: [.flac]),
            .flac)
    }

    func testQualityStandardOnly128k() {
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .standard, declared: [.flac, .q320k, .q128k]),
            .q128k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .standard, declared: [.flac, .q320k]),
            .q320k)
    }

    func testQualityNoDeclarationDefaults() {
        // A script that lists nothing is asked in LX's
        // basic terms: the wanted basic token, else
        // flac24bit; 192k becomes 320k.
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .lossless, declared: []),
            .flac)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .high, declared: []),
            .q320k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .standard, declared: []),
            .q128k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .higher, declared: []),
            .q320k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .hires, declared: []),
            .flac24bit)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(requested: .jymaster, declared: []),
            .flac24bit)
    }

    func testQualityHiresMasterSkyTokens() {
        // hires is its own rung above flac24bit; master
        // above hires (ladder, CustomAudioSource.swift:23).
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .hires,
                declared: [.flac24bit, .hires, .master]),
            .hires)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .jymaster,
                declared: [.flac24bit, .hires, .master]),
            .master)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .jymaster, declared: [.flac24bit, .hires]),
            .hires)
        // Spatial mixes first, newer/better known first
        // (spatialTokens, :24-26); effect only when wanted.
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .sky,
                declared: [.sky, .atmos, .atmosPlus, .master]),
            .atmosPlus)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .sky, declared: [.spatial, .hires]),
            .spatial)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .jyeffect, declared: [.jyeffect, .hires]),
            .jyeffect)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .hires, declared: [.jyeffect, .sky, .flac]),
            .flac)
    }

    func testQualityAliasesSpeakScriptsWord() {
        // 24bit stands in for flac24bit and jymaster for
        // master only where the token itself is not
        // listed; the script is asked in its own word
        // (LXQualityToken.effective/spoken).
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .hires, declared: [.q24bit, .flac]),
            .q24bit)
        XCTAssertEqual(
            LXQuality.effective([.q24bit, .flac24bit]),
            [.flac24bit])
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .jymaster, declared: [.jymaster, .hires]),
            .jymaster)
        XCTAssertEqual(
            LXQuality.effective([.jymaster, .master]),
            [.master])
        // 192k becomes 320k rather than 128k when the
        // script lists no 192k.
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .higher, declared: [.q128k, .q320k]),
            .q320k)
        XCTAssertEqual(
            LXSourceInfo.qualityFor(
                requested: .higher, declared: [.q128k, .q192k, .q320k]),
            .q192k)
    }

    // MARK: LX keys

    func testLXKeyPlatformMapping() {
        XCTAssertEqual(LXSourceKey.tx.platform, .qq)
        XCTAssertEqual(LXSourceKey.wy.platform, .netease)
        XCTAssertEqual(LXSourceKey.kw.platform, .kuwo)
        XCTAssertEqual(LXSourceKey.mg.platform, .migu)
        XCTAssertNil(LXSourceKey.kg.platform)
        XCTAssertEqual(LXSourceKey.key(for: .qq), .tx)
        XCTAssertEqual(LXSourceKey.key(for: .netease), .wy)
        XCTAssertNil(LXSourceKey.key(for: .ext))
    }

    // MARK: musicInfo

    private static func track() -> PlaylistTrack {
        PlaylistTrack(
            videoId: "004abc",
            title: "晴天",
            artist: "周杰伦",
            durationSeconds: 259,
            coverURLString: "https://example.com/cover.jpg",
            source: .qq,
            catalogIDs: [.qq: "004abc", .netease: "12345"]
        )
    }

    func testMusicInfoQQ() {
        let info = LXMusicInfo.build(track: Self.track(), platform: .qq)
        XCTAssertEqual(info["source"] as? String, "tx")
        XCTAssertEqual(info["songmid"] as? String, "004abc")
        XCTAssertEqual(info["strMediaMid"] as? String, "004abc")
        XCTAssertEqual(info["name"] as? String, "晴天")
        XCTAssertEqual(info["singer"] as? String, "周杰伦")
        XCTAssertEqual(info["img"] as? String, "https://example.com/cover.jpg")
        XCTAssertEqual(info["interval"] as? String, "04:19")
        XCTAssertEqual(info["types"] as? [String], [])
    }

    func testMusicInfoNetEase() {
        let info = LXMusicInfo.build(track: Self.track(), platform: .netease)
        XCTAssertEqual(info["source"] as? String, "wy")
        XCTAssertEqual(info["songmid"] as? String, "12345")
        XCTAssertNil(info["strMediaMid"])
    }

    func testMusicInfoKuwo() {
        let track = PlaylistTrack(
            videoId: "777", title: "Song", artist: "Singer",
            durationSeconds: 61, source: .kuwo, catalogIDs: [.kuwo: "777"])
        let info = LXMusicInfo.build(track: track, platform: .kuwo)
        XCTAssertEqual(info["source"] as? String, "kw")
        XCTAssertEqual(info["rid"] as? String, "777")
        XCTAssertEqual(info["interval"] as? String, "01:01")
    }

    func testMusicInfoMiguSplitsID() {
        let track = PlaylistTrack(
            videoId: "600856_123456", title: "Song",
            durationSeconds: 200, source: .migu,
            catalogIDs: [.migu: "600856_123456"])
        let info = LXMusicInfo.build(track: track, platform: .migu)
        XCTAssertEqual(info["source"] as? String, "mg")
        // Migu's songmid is the copyrightId; both parts are present.
        XCTAssertEqual(info["songmid"] as? String, "123456")
        XCTAssertEqual(info["copyrightId"] as? String, "123456")
        XCTAssertEqual(info["contentId"] as? String, "600856")
        XCTAssertEqual(info["interval"] as? String, "03:20")
    }

    func testMusicInfoNoDurationIsEmptyInterval() {
        let track = PlaylistTrack(videoId: "x", title: "Live", source: .qq, catalogIDs: [.qq: "x"])
        let info = LXMusicInfo.build(track: track, platform: .qq)
        XCTAssertEqual(info["interval"] as? String, "")
    }

    func testMusicInfoExtIsEmpty() {
        let info = LXMusicInfo.build(track: Self.track(), platform: .ext)
        XCTAssertTrue(info.isEmpty)
    }

    func testIntervalString() {
        XCTAssertEqual(LXMusicInfo.intervalString(nil), "")
        XCTAssertEqual(LXMusicInfo.intervalString(0), "")
        // (1.0.103, G22) Yingxia is always MM:SS (`%02d:%02d`),
        // never H:MM:SS past an hour.
        XCTAssertEqual(LXMusicInfo.intervalString(59), "00:59")
        XCTAssertEqual(LXMusicInfo.intervalString(3661), "61:01")
    }

    // MARK: LXSource model

    func testLXSourcePlatforms() {
        let source = LXSource(
            id: "1",
            info: LXSourceInfo(name: "S"),
            sources: ["tx": ["320k"], "kg": ["flac"], "wy": ["128k"]])
        // kg is dropped (no Kugou catalog); order follows LX key order.
        XCTAssertEqual(source.platforms, [.qq, .netease])
        XCTAssertEqual(source.declaredQualities(for: .tx), [.q320k])
        XCTAssertEqual(source.declaredQualities(for: .wy), [.q128k])
        XCTAssertEqual(source.declaredQualities(for: .mg), [])
    }

    // MARK: Checksum

    func testChecksumStableAndSensitive() {
        let a = lxChecksum(Data("hello".utf8))
        XCTAssertEqual(a, lxChecksum(Data("hello".utf8)))
        XCTAssertNotEqual(a, lxChecksum(Data("hello!".utf8)))
        XCTAssertEqual(a.count, 16)
    }

    // MARK: @updateUrl + version comparison (1.0.63)

    func testParseHeaderUpdateURL() {
        let info = LXSourceInfo.parseHeader(script: """
            /**
             * @name Test Source
             * @version 1.2.3
             * @updateUrl https://example.com/source.js
             */
            lx.send('inited', {});
            """)
        XCTAssertEqual(info.updateURL, "https://example.com/source.js")
        // Missing @updateUrl decodes as empty, not nil.
        let noURL = LXSourceInfo.parseHeader(script: Self.script)
        XCTAssertEqual(noURL.updateURL, "")
    }

    func testIsNewerVersion() {
        XCTAssertTrue(LXSourceInfo.isNewerVersion("1.10", than: "1.9"))
        XCTAssertTrue(LXSourceInfo.isNewerVersion("2.0", than: "1.9.9"))
        XCTAssertTrue(LXSourceInfo.isNewerVersion("1.2.1", than: "1.2"))
        XCTAssertTrue(LXSourceInfo.isNewerVersion("1.0", than: ""))
        XCTAssertTrue(LXSourceInfo.isNewerVersion("v1.2", than: "1.1"))
        XCTAssertFalse(LXSourceInfo.isNewerVersion("1.2", than: "1.2.0"))
        XCTAssertFalse(LXSourceInfo.isNewerVersion("1.2.0", than: "1.2"))
        XCTAssertFalse(LXSourceInfo.isNewerVersion("1.9", than: "1.10"))
        XCTAssertFalse(LXSourceInfo.isNewerVersion("", than: ""))
        XCTAssertFalse(LXSourceInfo.isNewerVersion("", than: "1.0"))
    }

    func testIsUpdate() {
        // Newer version counts even with identical bytes.
        XCTAssertTrue(LXSourceInfo.isUpdate(
            newVersion: "1.1", newChecksum: "aa",
            oldVersion: "1.0", oldChecksum: "aa"))
        // Same version with different bytes counts (unbumped fix).
        XCTAssertTrue(LXSourceInfo.isUpdate(
            newVersion: "1.0", newChecksum: "bb",
            oldVersion: "1.0", oldChecksum: "aa"))
        // Same version, same bytes: no-op.
        XCTAssertFalse(LXSourceInfo.isUpdate(
            newVersion: "1.0", newChecksum: "aa",
            oldVersion: "1.0", oldChecksum: "aa"))
        // Older version, same bytes: no-op.
        XCTAssertFalse(LXSourceInfo.isUpdate(
            newVersion: "0.9", newChecksum: "aa",
            oldVersion: "1.0", oldChecksum: "aa"))
    }

    func testLXSourceUpdateURLPrecedence() {
        let withHeader = LXSource(
            id: "1",
            info: LXSourceInfo(name: "S", updateURL: "https://example.com/new.js"),
            origin: "https://example.com/old.js")
        XCTAssertEqual(withHeader.updateURL, "https://example.com/new.js")
        let originOnly = LXSource(
            id: "2",
            info: LXSourceInfo(name: "S"),
            origin: "https://example.com/old.js")
        XCTAssertEqual(originOnly.updateURL, "https://example.com/old.js")
        let neither = LXSource(id: "3", info: LXSourceInfo(name: "S"))
        XCTAssertEqual(neither.updateURL, "")
    }

    func testLXSourceDecodesRecordsWrittenBefore1063() throws {
        // Records written before 1.0.63 have no updatedAt /
        // lastCheckedAt keys, and their info has no updateURL —
        // they must still decode, with the new fields nil/empty.
        let json = """
            {"id":"1","info":{"name":"S","description":"","version":"1.0","author":"","homepage":""},"sources":{},"origin":null,"enabled":true,"added":1796828400,"checksum":"abc"}
            """
        let decoded = try JSONDecoder().decode(LXSource.self, from: Data(json.utf8))
        XCTAssertNil(decoded.updatedAt)
        XCTAssertNil(decoded.lastCheckedAt)
        XCTAssertEqual(decoded.updateURL, "")
        // And a round-trip keeps the new fields.
        let stamped = LXSource(
            id: "1", info: LXSourceInfo(name: "S"),
            updatedAt: Date(timeIntervalSince1970: 1796828400),
            lastCheckedAt: Date(timeIntervalSince1970: 1796828500))
        let data = try JSONEncoder().encode(stamped)
        let back = try JSONDecoder().decode(LXSource.self, from: data)
        XCTAssertEqual(back.updatedAt, stamped.updatedAt)
        XCTAssertEqual(back.lastCheckedAt, stamped.lastCheckedAt)
    }
}
