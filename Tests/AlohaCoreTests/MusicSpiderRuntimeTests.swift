import Foundation
import XCTest
@testable import AlohaCore

// Spider music source runtime: classification, the native
// (type 1 / type 4) client over a fake transport, and the
// catalog/provider reading (Yingxia `MusicSpiders.swift`,
// `Catalog.swift` native path).
final class MusicSpiderRuntimeTests: XCTestCase {

    private let origin = URL(string: "https://example.com/tvbox.json")!

    private func site(type: Int, api: String) -> MusicSpiderSite {
        MusicSpiderSite(key: "s", name: "云音乐", type: type, api: api)
    }

    func testRuntimeClassification() {
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 1, api: "https://a.example/api")), .api)
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 4, api: "https://a.example/spider")), .api)
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 3, api: "https://a.example/x.js")), .javascript)
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 3, api: "https://a.example/x.py")), .python)
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 3, api: "csp_Music")), .jar)
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 0, api: "https://a.example/xml")), .unsupported)
        XCTAssertEqual(MusicSpiderRuntime.of(site(type: 1, api: "")), .unsupported)
        XCTAssertTrue(MusicSpiderRuntime.api.isRunnable)
        XCTAssertTrue(MusicSpiderRuntime.javascript.isRunnable)
        XCTAssertFalse(MusicSpiderRuntime.jar.isRunnable)
        XCTAssertFalse(MusicSpiderRuntime.python.isRunnable)
        // CatPawOpen is not a plain JS spider.
        var cat = site(type: 3, api: "https://a.example/x.js")
        cat.isCatPawOpen = true
        XCTAssertEqual(MusicSpiderRuntime.of(cat), .unsupported)
    }

    func testDocumentParseKeepsParsesAndSiteFields() {
        let data = Data("""
        {"spider": "https://example.com/spider.jar",
         "parses": [{"name": "json解析", "type": 1,
                     "url": "https://parse.example/?url=",
                     "ext": {"header": {"User-Agent": "UA"},
                             "flag": ["qq"]}}],
         "sites": [{"key": "m", "name": "云音乐", "type": 4,
                    "api": "https://api.example/spider",
                    "ext": {"token": "a+b"},
                    "header": {"Referer": "https://ref.example/"},
                    "playUrl": "json:https://parse.example/?url="}]}
        """.utf8)
        let document = MusicSpiderDocument.parse(data)
        XCTAssertEqual(document.spider, "https://example.com/spider.jar")
        XCTAssertEqual(document.parses.count, 1)
        XCTAssertEqual(document.parses[0].name, "json解析")
        XCTAssertEqual(document.parses[0].flags, ["qq"])
        XCTAssertEqual(document.parses[0].headers["User-Agent"], "UA")
        XCTAssertEqual(document.sites.count, 1)
        XCTAssertEqual(document.sites[0].header["Referer"], "https://ref.example/")
        XCTAssertEqual(document.sites[0].playUrl, "json:https://parse.example/?url=")
        XCTAssertTrue(document.sites[0].ext?.contains("a+b") == true)
    }

    /// A fake source: answers by the query it is asked.
    private func fakeTransport(
        _ answers: @escaping @Sendable (URL) -> String
    ) -> MusicSpiderTransport {
        { url, _ in Data(answers(url).utf8) }
    }

    private func markedSource(
        transport: @escaping MusicSpiderTransport,
        parses: [MusicSpiderParseService] = []
    ) -> MusicSpiderSource {
        let site = MusicSpiderSite(
            key: "m", name: "云音乐", type: 4,
            api: "https://api.example/spider")
        let marked = MusicSpiderRegistry.marked(
            sites: [site], origin: origin,
            marks: [site.markID(origin: origin): .music],
            parses: parses, transport: transport)
        XCTAssertEqual(marked.count, 1)
        return marked[0]
    }

    func testSearchReadsSongs() async throws {
        let source = markedSource(transport: fakeTransport { url in
            XCTAssertTrue(url.absoluteString.contains("wd="))
            return """
            {"list": [
              {"vod_id": "1", "vod_name": "晴天",
               "vod_pic": "https://img.example/1.jpg",
               "vod_remarks": "周杰伦 · 网易云"},
              {"vod_id": "2", "vod_name": "歌单",
               "vod_tag": "folder"}],
             "pagecount": 3}
            """
        })
        let registry = MusicSpiderRegistry()
        registry.set([source])
        let tracks = try await MusicSpiderCatalog(registry: registry)
            .search("晴天", page: 1)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].title, "晴天")
        XCTAssertEqual(tracks[0].artist, "周杰伦")
        XCTAssertEqual(tracks[0].source, .spider)
        XCTAssertEqual(tracks[0].catalogIDs?[.spider], tracks[0].videoId)
        XCTAssertEqual(
            MusicSpiderReference.decode(tracks[0].videoId)?[2], "1")
    }

    func testBrowseSectionsChartsAndPlaylists() async throws {
        let source = markedSource(transport: fakeTransport { url in
            let query = url.query ?? ""
            if query.contains("filter=true") {
                return """
                {"class": [{"type_id": "hot", "type_name": "热歌榜"},
                           {"type_id": "lists", "type_name": "歌单"}],
                 "list": [{"vod_id": "p1", "vod_name": "推荐歌"}]}
                """
            }
            if query.contains("t=hot") {
                return #"{"list": [{"vod_id": "s1", "vod_name": "热歌一"}]}"#
            }
            if query.contains("t=lists") {
                return #"{"list": [{"vod_id": "pl1", "vod_name": "精选歌单"}]}"#
            }
            if query.contains("ids=s1") {
                return """
                {"list": [{"vod_id": "s1", "vod_name": "热歌一",
                           "vod_play_from": "line",
                           "vod_play_url": "热歌一$https://cdn.example/s1.mp3"}]}
                """
            }
            if query.contains("ids=pl1") {
                return """
                {"list": [{"vod_id": "pl1", "vod_name": "精选歌单",
                           "vod_play_from": "line",
                           "vod_play_url": "歌一 - 甲$https://cdn.example/a.mp3#歌二 - 乙$https://cdn.example/b.mp3"}]}
                """
            }
            return "{}"
        })
        let registry = MusicSpiderRegistry()
        registry.set([source])
        let catalog = MusicSpiderCatalog(registry: registry)
        let sections = try await catalog.browseSections()
        // Charts shelf first (推荐 + 热歌榜), then the playlist shelf.
        XCTAssertEqual(sections.count, 2)
        XCTAssertTrue(sections[0].title.contains("Charts"))
        XCTAssertEqual(sections[0].collections.map(\.title),
                       ["Recommended", "热歌榜"])
        XCTAssertEqual(sections[1].collections.map(\.title), ["精选歌单"])

        // The chart opens to its songs; the playlist to its episodes.
        let chartTracks = try await catalog.tracks(
            of: sections[0].collections[1])
        XCTAssertEqual(chartTracks.map(\.title), ["热歌一"])
        let playlistTracks = try await catalog.tracks(
            of: sections[1].collections[0])
        XCTAssertEqual(playlistTracks.map(\.title), ["歌一", "歌二"])
        XCTAssertEqual(playlistTracks.map(\.artist), ["甲", "乙"])
    }

    func testPlaybackType4DirectAndParseService() async throws {
        let direct = markedSource(transport: fakeTransport { url in
            let query = url.query ?? ""
            if query.contains("play=") {
                return """
                {"url": "https://cdn.example/song.flac",
                 "header": {"Referer": "https://ref.example/"}}
                """
            }
            return """
            {"list": [{"vod_id": "1", "vod_name": "晴天",
                       "vod_play_from": "line",
                       "vod_play_url": "晴天$addr1"}]}
            """
        })
        let provider = MusicSpiderStreamProvider(spider: direct)
        let reference = MusicSpiderReference.encode(["vod", direct.id, "1"])
        XCTAssertTrue(provider.serves(reference, platform: .spider))
        XCTAssertFalse(provider.serves(
            MusicSpiderReference.encode(["vod", "other", "1"]),
            platform: .spider))
        let stream = try await provider.resolve(
            reference, platform: .spider, quality: .lossless, key: "")
        XCTAssertEqual(stream.url.absoluteString,
                       "https://cdn.example/song.flac")
        XCTAssertEqual(stream.headers["Referer"], "https://ref.example/")
        XCTAssertEqual(stream.upstream, "spider:云音乐")

        // A web page answer goes through the named parse service.
        let parsing = markedSource(
            transport: fakeTransport { url in
                if url.host == "parse.example" {
                    return #"{"url": "https://cdn.example/parsed.mp3"}"#
                }
                return """
                {"parse": 1, "playUrl": "parse:json解析",
                 "url": "https://page.example/watch/1"}
                """
            },
            parses: [MusicSpiderParseService(
                name: "json解析", type: 1,
                url: "https://parse.example/?url=")])
        let parsed = try await MusicSpiderStreamProvider(spider: parsing)
            .resolve(
                MusicSpiderReference.encode(
                    ["ep", parsing.id, "1", "line", "addr1"]),
                platform: .spider, quality: .high, key: "")
        XCTAssertEqual(parsed.url.absoluteString,
                       "https://cdn.example/parsed.mp3")
    }

    func testPlaybackType1DirectAddress() async throws {
        let site = MusicSpiderSite(
            key: "c", name: "CMS音乐", type: 1,
            api: "https://cms.example/api.php")
        let marked = MusicSpiderRegistry.marked(
            sites: [site], origin: origin,
            marks: [site.markID(origin: origin): .music],
            transport: fakeTransport { _ in
                """
                {"list": [{"vod_id": "9", "vod_name": "歌",
                           "vod_play_from": "line",
                           "vod_play_url": "歌$https://cdn.example/9.mp3"}]}
                """
            })
        let stream = try await MusicSpiderStreamProvider(spider: marked[0])
            .resolve(
                MusicSpiderReference.encode(["vod", marked[0].id, "9"]),
                platform: .spider, quality: .standard, key: "")
        XCTAssertEqual(stream.url.absoluteString,
                       "https://cdn.example/9.mp3")
    }

    func testUnsupportedRuntimeFailsPlainly() async {
        let site = site(type: 3, api: "csp_Music")
        let marked = MusicSpiderRegistry.marked(
            sites: [site], origin: origin,
            marks: [site.markID(origin: origin): .music])
        XCTAssertEqual(marked[0].runtime, .jar)
        do {
            _ = try await MusicSpiderCatalog(
                registry: {
                    let registry = MusicSpiderRegistry()
                    registry.set(marked)
                    return registry
                }()).search("歌", page: 1)
            XCTFail("a JAR source must not fake a search answer")
        } catch {
            XCTAssertTrue(
                error.localizedDescription.contains("jar"),
                error.localizedDescription)
        }
    }

    func testNoMarksNoSources() {
        XCTAssertTrue(MusicSpiderRegistry.marked(
            sites: [site(type: 4, api: "https://api.example/s")],
            origin: origin, marks: [:]).isEmpty)
        XCTAssertTrue(MusicSpiderRegistry.marked(
            sites: [site(type: 4, api: "https://api.example/s")],
            origin: nil,
            marks: ["x": .music]).isEmpty)
    }
}

extension MusicSpiderRuntimeTests {
    /// A marked JS source uses the injected factory client;
    /// without one it answers unsupported, never faked.
    func testMarkedJSSourceUsesFactory() async throws {
        struct FakeJS: MusicSpiderClient {
            func home() async throws -> MusicSpiderPage {
                MusicSpiderPage(categories: [
                    MusicSpiderCategory(id: "1", name: "榜单")])
            }
            func list(category: String?, query: String,
                      page: Int) async throws -> MusicSpiderPage {
                MusicSpiderPage()
            }
            func detail(_ id: String) async throws -> MusicSpiderVideo {
                MusicSpiderVideo(id: id, name: "歌")
            }
            func playback(_ episode: MusicSpiderEpisode,
                          videoID: String) async throws -> ResolvedSourceStream {
                ResolvedSourceStream(
                    url: URL(string: "https://a.example/x.mp3")!,
                    headers: [:], upstream: "spider:test")
            }
        }
        let js = MusicSpiderSite(
            key: "j", name: "JS源", type: 3,
            api: "https://a.example/x.js")
        let marks = [js.markID(origin: origin): MusicSpiderKind.music]
        let withFactory = MusicSpiderRegistry.marked(
            sites: [js], origin: origin, marks: marks,
            jsFactory: { _, _, _ in FakeJS() })
        XCTAssertEqual(withFactory.count, 1)
        XCTAssertEqual(withFactory[0].runtime, .javascript)
        let home = try await withFactory[0].client.home()
        XCTAssertEqual(home.categories.first?.name, "榜单")
        let without = MusicSpiderRegistry.marked(
            sites: [js], origin: origin, marks: marks)
        do {
            _ = try await without[0].client.home()
            XCTFail("JS source without factory must not pretend")
        } catch {
            XCTAssertTrue(String(describing: error).contains("javascript"))
        }
    }
}
