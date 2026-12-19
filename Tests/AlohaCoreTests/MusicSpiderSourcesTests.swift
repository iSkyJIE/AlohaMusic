import Foundation
import XCTest
@testable import AlohaCore

// Spider music sources: parsing a subscription document's
// `sites`, the persisted music/video marks, and the
// marked/suggested split (Yingxia MusicSpiderRows,
// MusicSourcePages.swift:55-79).
final class MusicSpiderSourcesTests: XCTestCase {

    private let origin = URL(string: "https://example.com/tvbox.json")!

    func testParseSites() {
        let data = Data("""
        {"yingxiaMusic": {}, "sites": [
          {"key": "music1", "name": "云音乐", "type": 3, "api": "csp_Music"},
          {"key": "movie", "name": "电影天堂", "type": 1},
          {"key": "music1", "name": "重复", "type": 3},
          {"name": "没有 key"},
          {"key": "noname"}
        ]}
        """.utf8)
        let sites = MusicSpiderSite.parse(data)
        XCTAssertEqual(sites.map(\.key), ["music1", "movie", "noname"])
        XCTAssertEqual(sites[0].name, "云音乐")
        XCTAssertEqual(sites[0].type, 3)
        XCTAssertEqual(sites[0].api, "csp_Music")
        XCTAssertEqual(sites[2].name, "noname")
    }

    func testParseWithoutSitesIsEmpty() {
        XCTAssertEqual(MusicSpiderSite.parse(Data("{}".utf8)), [])
        XCTAssertEqual(MusicSpiderSite.parse(Data("not json".utf8)), [])
        XCTAssertEqual(
            MusicSpiderSite.parse(Data(#"{"sites": "no"}"#.utf8)), [])
    }

    func testDirectoryEntries() {
        // A directory （多仓）: `urls` [{name, url}] and
        // `storeHouse` [{sourceName, sourceUrl}], relative
        // addresses resolved, repeats dropped (Yingxia
        // `Subscription.directory`,
        // SubscriptionMerge.swift:104-118).
        let data = Data("""
        {"urls": [
          {"name": "肥猫", "url": "https://example.com/feimao.json"},
          {"name": "重复", "url": "https://example.com/feimao.json"},
          {"name": "相对", "url": "xiaoma.json"}
         ],
         "storeHouse": [
          {"sourceName": "拾光", "sourceUrl": "https://example.com/shiguang.json"}
         ]}
        """.utf8)
        let entries = MusicSpiderDocument.directoryEntries(data, origin: origin)
        XCTAssertEqual(entries?.map(\.name), ["肥猫", "相对", "拾光"])
        XCTAssertEqual(entries?[1].url.absoluteString,
                       "https://example.com/xiaoma.json")
        // A document with its own sites is no directory.
        XCTAssertNil(MusicSpiderDocument.directoryEntries(
            Data(#"{"sites": [], "urls": [{"url": "https://e.com/a.json"}]}"#.utf8),
            origin: origin))
        XCTAssertNil(MusicSpiderDocument.directoryEntries(
            Data("{}".utf8), origin: origin))
    }

    func testLooksLikeMusic() {
        // Yingxia `AudioSources.looksLikeMusic`
        // (`MusicSpiders.swift:332-336`): a music word and
        // no video word.
        XCTAssertTrue(MusicSpiderSite.looksLikeMusic(name: "云音乐"))
        XCTAssertTrue(MusicSpiderSite.looksLikeMusic(name: "My Music Box"))
        XCTAssertTrue(MusicSpiderSite.looksLikeMusic(name: "听歌吧"))
        XCTAssertFalse(MusicSpiderSite.looksLikeMusic(name: "MP3 下载"))
        XCTAssertFalse(MusicSpiderSite.looksLikeMusic(name: "网络电台"))
        XCTAssertFalse(MusicSpiderSite.looksLikeMusic(name: "电影天堂"))
        XCTAssertFalse(MusicSpiderSite.looksLikeMusic(name: "音乐MV"))
        XCTAssertFalse(MusicSpiderSite.looksLikeMusic(name: "4K影视"))
    }

    func testMarksPersist() throws {
        let defaults = try XCTUnwrap(
            UserDefaults(suiteName: "spider-marks-" + UUID().uuidString))
        let site = MusicSpiderSite(key: "music1", name: "云音乐")
        let id = site.markID(origin: origin)
        XCTAssertEqual(MusicSpiderMarks.kind(id, defaults: defaults), .automatic)
        MusicSpiderMarks.set(.music, for: id, defaults: defaults)
        XCTAssertEqual(MusicSpiderMarks.kind(id, defaults: defaults), .music)
        XCTAssertEqual(MusicSpiderMarks.all(defaults), [id: .music])
        MusicSpiderMarks.set(.video, for: id, defaults: defaults)
        XCTAssertEqual(MusicSpiderMarks.kind(id, defaults: defaults), .video)
        MusicSpiderMarks.set(.automatic, for: id, defaults: defaults)
        XCTAssertEqual(MusicSpiderMarks.kind(id, defaults: defaults), .automatic)
        XCTAssertTrue(MusicSpiderMarks.all(defaults).isEmpty)
        XCTAssertEqual(
            site.providerID(origin: origin),
            "spider:https://example.com/tvbox.json#music1")
    }

    func testRowsSplitMarkedSuggestedAndVideo() {
        let sites = [
            MusicSpiderSite(key: "a", name: "电影"),
            MusicSpiderSite(key: "b", name: "云音乐"),
            MusicSpiderSite(key: "c", name: "听歌吧"),
            MusicSpiderSite(key: "d", name: "Music FM"),
            MusicSpiderSite(key: "e", name: "剧集"),
        ]
        let marks: [String: MusicSpiderKind] = [
            sites[0].markID(origin: origin): .music,
            sites[2].markID(origin: origin): .video,
        ]
        let rows = MusicSpiderRows(sites: sites, origin: origin, marks: marks)
        XCTAssertEqual(rows.marked.map(\.site.key), ["a"])
        XCTAssertEqual(rows.suggested.map(\.site.key), ["b", "d"])
        let none = MusicSpiderRows(sites: sites, origin: nil, marks: marks)
        XCTAssertEqual(rows.available.map(\.site.key), ["e"])
        XCTAssertTrue(none.marked.isEmpty && none.suggested.isEmpty && none.available.isEmpty)
    }
}
