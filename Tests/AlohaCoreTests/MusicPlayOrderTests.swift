import Foundation
import XCTest
@testable import AlohaCore

// Play Order (Yingxia MusicSearchOrder, 1.8.55): the
// listener's order of providers over the recommended
// routes, over Aloha's string provider ids. Scenarios
// follow Yingxia's MusicSearchOrderTests, rewritten for
// `lx:<id>` / `plugin:<id>` / `spider:<id>` providers.
final class MusicPlayOrderTests: XCTestCase {

    private func defaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "play-order-" + UUID().uuidString))
    }

    /// Recommended Aloha routes: two LX sources, an
    /// extension (own songs only), the official source.
    private var recommended: MusicRoutes {
        MusicRoutes(order: [
            .init(.qq, "lx:a"), .init(.netease, "lx:a"),
            .init(.qq, "lx:b"),
            .init(.ext, "ext:e"),
            .init(.qq, "plugin:aloha-original"),
            .init(.netease, "plugin:aloha-original"),
        ], primaries: 0)
    }

    func testNothingSavedKeepsTheRecommendedOrder() throws {
        let defaults = try defaults()
        XCTAssertTrue(MusicPlayOrder.saved(defaults).isEmpty)
        XCTAssertFalse(MusicPlayOrder.isCustom(defaults))
        let arranged = recommended.arranged(MusicPlayOrder.saved(defaults))
        XCTAssertEqual(arranged.order, recommended.order)
        XCTAssertEqual(
            MusicPlayOrder.arrangedOrder(recommended.order, defaults: defaults),
            recommended.order)
    }

    func testProvidersAreListedWhereTheyFirstCome() {
        XCTAssertEqual(
            MusicPlayOrder.providers(in: recommended),
            ["lx:a", "lx:b", "ext:e", "plugin:aloha-original"])
    }

    func testUserOrderSortsRoutesByProviderKeepingCatalogOrder() {
        let routes = recommended.arranged(
            ["plugin:aloha-original", "lx:b", "lx:a", "ext:e"])
        XCTAssertEqual(
            routes.order.map(\.provider),
            ["plugin:aloha-original", "plugin:aloha-original",
             "lx:b", "lx:a", "lx:a", "ext:e"])
        XCTAssertEqual(
            routes.order.filter { $0.provider == "plugin:aloha-original" }
                .map(\.platform),
            [.qq, .netease])
    }

    func testPrimariesFollowTheLeadingProviders() {
        let routes = MusicRoutes(order: [
            .init(.qq, "lx:a"), .init(.netease, "lx:a"),
            .init(.qq, "lx:b"), .init(.qq, "plugin:aloha-original"),
        ], primaries: 3)
        // Two providers led side by side (lx:a, lx:b); after
        // the move the first two providers lead.
        let arranged = routes.arranged(
            ["plugin:aloha-original", "lx:b", "lx:a"])
        XCTAssertEqual(arranged.order.map(\.provider),
                       ["plugin:aloha-original", "lx:b", "lx:a", "lx:a"])
        XCTAssertEqual(arranged.primaries, 2)
    }

    func testUnplacedProvidersKeepTheirRecommendedPlace() {
        // Saved before lx:b and the plugin were added; the
        // saved order also names a provider that is gone.
        let merged = MusicPlayOrder.merged(
            ["lx:a", "gone", "ext:e"],
            recommended: ["lx:a", "lx:b", "ext:e", "plugin:aloha-original"])
        XCTAssertEqual(
            merged, ["lx:a", "lx:b", "ext:e", "plugin:aloha-original"])
        // Before everything when it leads the recommended order.
        XCTAssertEqual(
            MusicPlayOrder.merged(["lx:b"], recommended: ["lx:a", "lx:b"]),
            ["lx:a", "lx:b"])
    }

    func testBlockEntriesOpenInPlace() {
        let merged = MusicPlayOrder.merged(
            ["spider", "lx", "plugin:aloha-original"],
            recommended: ["lx:a", "lx:b", "plugin:aloha-original", "spider:s"])
        XCTAssertEqual(
            merged, ["spider:s", "lx:a", "lx:b", "plugin:aloha-original"])
    }

    func testSaveAndReset() throws {
        let defaults = try defaults()
        MusicPlayOrder.save(["plugin:aloha-original", "lx:a"], defaults: defaults)
        XCTAssertTrue(MusicPlayOrder.isCustom(defaults))
        XCTAssertEqual(
            MusicPlayOrder.saved(defaults), ["plugin:aloha-original", "lx:a"])
        XCTAssertEqual(
            MusicPlayOrder.fingerprintComponent(defaults),
            "plugin:aloha-original,lx:a")
        XCTAssertEqual(
            recommended.arranged(MusicPlayOrder.saved(defaults)).order.first?.provider,
            "plugin:aloha-original")
        MusicPlayOrder.reset(defaults)
        XCTAssertFalse(MusicPlayOrder.isCustom(defaults))
        XCTAssertEqual(
            recommended.arranged(MusicPlayOrder.saved(defaults)).order,
            recommended.order)
    }

    func testMovingRows() {
        let order = ["lx:a", "lx:b", "plugin:aloha-original", "spider:s"]
        XCTAssertEqual(
            MusicPlayOrder.moved(order, from: [3], to: 0),
            ["spider:s", "lx:a", "lx:b", "plugin:aloha-original"])
        XCTAssertEqual(
            MusicPlayOrder.moved(order, from: [1], to: 3),
            ["lx:a", "plugin:aloha-original", "lx:b", "spider:s"])
        XCTAssertEqual(MusicPlayOrder.moved(order, from: [9], to: 0), order)
        XCTAssertEqual(MusicPlayOrder.lxOrder(order), ["a", "b"])
    }

    func testReorderingASubsetKeepsTheOthersInPlace() {
        let all = ["lx:a", "plugin:aloha-original", "lx:b", "spider:s"]
        XCTAssertEqual(
            MusicPlayOrder.reordered(all, subset: ["lx:b", "lx:a"]),
            ["lx:b", "plugin:aloha-original", "lx:a", "spider:s"])
        XCTAssertEqual(
            MusicPlayOrder.reordered(all, subset: ["gone", "lx:b", "lx:a"]),
            ["lx:b", "plugin:aloha-original", "lx:a", "spider:s"])
    }

    func testFollowLXTradesPlacesInTheSavedOrder() throws {
        let defaults = try defaults()
        MusicPlayOrder.followLX(["b", "a"], defaults: defaults)
        XCTAssertTrue(MusicPlayOrder.saved(defaults).isEmpty)
        MusicPlayOrder.save(
            ["lx:a", "plugin:aloha-original", "lx:b"], defaults: defaults)
        MusicPlayOrder.followLX(["b", "a"], defaults: defaults)
        XCTAssertEqual(
            MusicPlayOrder.saved(defaults),
            ["lx:b", "plugin:aloha-original", "lx:a"])
    }

    func testListableProviders() {
        XCTAssertTrue(MusicPlayOrder.isListable("lx:a"))
        XCTAssertTrue(MusicPlayOrder.isListable("plugin:aloha-original"))
        XCTAssertTrue(MusicPlayOrder.isListable("spider:s"))
        XCTAssertFalse(MusicPlayOrder.isListable("ext:e"))
        XCTAssertFalse(MusicPlayOrder.isListable("lx"))
    }

    func testLXLibraryArrange() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("lx-arrange-" + UUID().uuidString)
        let library = LXSourceLibrary(directory: folder)
        for name in ["a", "b", "c"] {
            _ = try await library.add(script: "/**\n * @name \(name)\n */\n")
        }
        let ids = await library.loadAll().map(\.id)
        let arranged = try await library.arrange([ids[2], ids[0], "missing"])
        XCTAssertEqual(arranged.map(\.id), [ids[2], ids[0], ids[1]])
        let reopened = await LXSourceLibrary(directory: folder).loadAll()
        XCTAssertEqual(reopened.map(\.id), [ids[2], ids[0], ids[1]])
    }
}
