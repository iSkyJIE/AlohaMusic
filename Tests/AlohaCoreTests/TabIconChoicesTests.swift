import Foundation
import XCTest
@testable import AlohaCore

// Edit Tab Bar > Icons (#5525): each section's picked icon,
// `sf:<symbol>` or `kubai:<artwork>`, saved as one JSON object.
// Yingxia `TabIconChoicesTests` (Tests/TVCoreTests, commit
// 44675b0e) in Aloha's XCTest form, section names mapped to
// `AlohaMainTab.rawValue`s and the palette/assets read from
// Aloha's tree (SettingsView.swift / KubaiIcons.swift /
// Resources/Kubai.xcassets).

final class TabIconChoicesTests: XCTestCase {

    private func suite(_ name: String = #function) -> UserDefaults {
        let id = "tab-icons-\(name)-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: id)!
        defaults.removePersistentDomain(forName: id)
        return defaults
    }

    func testTabGlyphReadsBothKindsAndNothingElse() {
        XCTAssertEqual(TabGlyph(raw: "sf:star.fill"), .system("star.fill"))
        XCTAssertEqual(TabGlyph(raw: "sf:play.rectangle.fill"), .system("play.rectangle.fill"))
        XCTAssertEqual(TabGlyph(raw: "sf:square.grid.2x2.fill"), .system("square.grid.2x2.fill"))
        XCTAssertEqual(TabGlyph(raw: "kubai:k-music-pink"), .kubai("k-music-pink"))
        XCTAssertEqual(TabGlyph(raw: "kubai:k-radio-tower-coral")?.raw, "kubai:k-radio-tower-coral")
        XCTAssertEqual(TabGlyph(raw: "sf:heart.fill")?.name, "heart.fill")
        for bad in ["", "star.fill", "sf:", "sf:.star", "sf:star.", "sf:star..fill", "sf:Star.Fill", "sf:star fill", "sf:star\nfill",
                    "sf:星", "SF:star.fill", "kubai:", "kubai:k-", "kubai:music-pink", "kubai:k-music--pink", "kubai:k-music-pink-",
                    "kubai:k-music-pink-motion", "kubai:k-Music-pink", "kubai:k-music_pink", "kubai:../k-music", "symbol:star.fill",
                    "sf:" + String(repeating: "a", count: 65), "kubai:k-" + String(repeating: "a", count: 63)] {
            XCTAssertNil(TabGlyph(raw: bad), "\(bad.debugDescription) should not read")
        }
        // The longest names still read.
        XCTAssertNotNil(TabGlyph(raw: "sf:" + String(repeating: "a", count: 64)))
        XCTAssertNotNil(TabGlyph(raw: "kubai:k-" + String(repeating: "a", count: 62)))
    }

    func testTabIconPicksRoundTripAndGoBackToDefault() {
        var icons = TabIconChoices()
        XCTAssertTrue(icons.isEmpty && icons.stored == "")
        icons.set(.system("tv.fill"), for: "recommend")
        icons.set(.kubai("k-music-pink"), for: "home")
        icons.set(.system("clock.fill"), for: "history")
        XCTAssertEqual(icons.glyph(for: "recommend"), .system("tv.fill"))
        XCTAssertNil(icons.glyph(for: "explore"))
        // Sorted keys: the same picks always save the same string.
        XCTAssertEqual(icons.stored, #"{"history":"sf:clock.fill","home":"kubai:k-music-pink","recommend":"sf:tv.fill"}"#)
        XCTAssertEqual(TabIconChoices(stored: icons.stored), icons)
        // A new pick replaces the old one; nil goes back to the section's own icon.
        icons.set(.kubai("k-home-green"), for: "recommend")
        XCTAssertEqual(icons.glyph(for: "recommend"), .kubai("k-home-green"))
        icons.set(nil, for: "recommend")
        icons.set(nil, for: "home")
        icons.set(nil, for: "history")
        XCTAssertTrue(icons.isEmpty && icons.stored == "")
        // A section name that isn't one changes nothing.
        icons.set(.system("star.fill"), for: "")
        icons.set(.system("star.fill"), for: " home")
        icons.set(.system("star.fill"), for: "home\n")
        icons.set(.system("star.fill"), for: "../home")
        XCTAssertTrue(icons.isEmpty)
    }

    func testTabIconPicksSaveToTheirOwnDefaultsAndResetLeavesTheTabOrder() {
        let first = suite(), second = suite("other")
        first.set("home,search|history", forKey: "aloha.tabOrder")
        var icons = TabIconChoices(defaults: first)
        XCTAssertTrue(icons.isEmpty)
        icons.set(.system("star.fill"), for: "explore")
        icons.save(to: first)
        XCTAssertEqual(first.string(forKey: TabIconChoices.key), #"{"explore":"sf:star.fill"}"#)
        XCTAssertEqual(TabIconChoices(defaults: first).glyph(for: "explore"), .system("star.fill"))
        XCTAssertTrue(TabIconChoices(defaults: second).isEmpty)
        XCTAssertNil(second.object(forKey: TabIconChoices.key))
        TabIconChoices.reset(defaults: first)
        XCTAssertNil(first.object(forKey: TabIconChoices.key))
        XCTAssertEqual(first.string(forKey: "aloha.tabOrder"), "home,search|history")
        // Saving no picks removes the key rather than leaving an empty value.
        first.set(#"{"home":"sf:music.note"}"#, forKey: TabIconChoices.key)
        TabIconChoices().save(to: first)
        XCTAssertNil(first.object(forKey: TabIconChoices.key))
    }

    func testDamagedTabIconValuesReadAsWhatTheyCan() {
        for damaged in ["not json", "[1,2,3]", "\"sf:star.fill\"", "{", "null", "{\"home\": 5}", "{\"home\": null}", "{\"home\": [\"sf:star.fill\"]}"] {
            XCTAssertTrue(TabIconChoices(stored: damaged).isEmpty, "\(damaged) should read as no picks")
        }
        // Good entries survive beside bad ones.
        let mixed = TabIconChoices(stored: #"{"home":"sf:music.note","explore":"star.fill","Bad\nName":"sf:star.fill","library":"kubai:k-grid-indigo-motion","recommend":"kubai:k-home-green"}"#)
        XCTAssertEqual(mixed.glyphs, ["home": .system("music.note"), "recommend": .kubai("k-home-green")])
        // A value far longer than any full set is not read at all.
        let huge = "{\"home\":\"sf:music.note\",\"x\":\"" + String(repeating: "a", count: TabIconChoices.maxStoredLength) + "\"}"
        XCTAssertTrue(TabIconChoices(stored: huge).isEmpty)
        // A wrong type in the defaults (a restored or hand-edited value) reads as no picks.
        let defaults = suite()
        defaults.set(42, forKey: TabIconChoices.key)
        XCTAssertTrue(TabIconChoices(defaults: defaults).isEmpty)
    }

    func testTabIconPicksStopAtTheirLimit() {
        let names = (0..<40).map { "Section \($0)" }
        var raw: [String: TabGlyph] = [:]
        for name in names { raw[name] = .system("star.fill") }
        let read = TabIconChoices(raw)
        XCTAssertEqual(read.glyphs.count, TabIconChoices.maxEntries)
        // The same value always keeps the same entries: the first in the sections' sorted order.
        XCTAssertEqual(Set(read.glyphs.keys), Set(names.sorted().prefix(TabIconChoices.maxEntries)))
        XCTAssertEqual(TabIconChoices(stored: TabIconChoices(raw).stored), read)
        var full = read
        let kept = names.sorted()[0], left = names.sorted()[TabIconChoices.maxEntries]
        full.set(.system("heart.fill"), for: left)
        XCTAssertNil(full.glyph(for: left))
        // A section already picked can still change.
        full.set(.system("heart.fill"), for: kept)
        XCTAssertEqual(full.glyph(for: kept), .system("heart.fill"))
        full.set(nil, for: kept)
        full.set(.system("heart.fill"), for: left)
        XCTAssertEqual(full.glyph(for: left), .system("heart.fill"))
    }

    // MARK: The app's side, read from its source (the views can't run in a unit test)

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// From `marker` to the first `end` after it: a table's closing bracket, or a property's closing brace.
    private func block(after marker: String, in text: String, end close: String = "\n    ]") throws -> Substring {
        let start = try XCTUnwrap(text.range(of: marker), "missing `\(marker)`")
        let end = try XCTUnwrap(text.range(of: close, range: start.upperBound..<text.endIndex))
        return text[start.upperBound..<end.lowerBound]
    }

    private func strings(in text: Substring, pattern: String = #""([^"]+)""#) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        let ns = String(text) as NSString
        return regex.matches(in: String(text), range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range(at: 1)) }
    }

    func testTabIconPaletteHasArtworkAndASymbolForEveryKubaiIcon() throws {
        let settings = try source("Sources/AlohaUI/SettingsView.swift")
        let kubai = strings(in: try block(after: "static let kubai: [String] = [", in: settings))
        let symbols = strings(in: try block(after: "static let symbols: [String] = [", in: settings))
        // Yingxia's 46 palette artworks (k-gift-red ships in
        // current Yingxia, static-only, for the Holidays tab)
        // + Aloha's own k-calendar-clock-purple.
        XCTAssertEqual(kubai.count, 47)
        XCTAssertTrue(kubai.contains("k-gift-red"))
        XCTAssertGreaterThanOrEqual(symbols.count, 30)
        XCTAssertEqual(Set(kubai).count, kubai.count, "the palette lists an icon twice")
        XCTAssertEqual(Set(symbols).count, symbols.count, "the palette lists an icon twice")
        // Icon Style's Kubai > SF Symbol table and its colours, as
        // `IconStyle.symbol(for:)` reads a `k-<icon>-<colour>` name.
        let icons = try source("Sources/AlohaUI/KubaiIcons.swift")
        let plain = Set(strings(in: try block(after: "private static let plainSymbols: [String: String] = [", in: icons),
                                pattern: #""([a-z0-9-]+)": ""#))
        let colours = Set(strings(in: try block(after: "private static let colors: [String: Color] = [", in: icons),
                                  pattern: #""([a-z]+)": "#))
        XCTAssertGreaterThan(plain.count, 40, "IconStyle's tables moved: update this test")
        XCTAssertGreaterThan(colours.count, 10, "IconStyle's tables moved: update this test")
        let catalog = root.appendingPathComponent("Resources/Kubai.xcassets")
        for name in kubai {
            XCTAssertTrue(TabGlyph.isKubaiName(name), "\(name) isn't a name a pick can save")
            XCTAssertTrue(FileManager.default.fileExists(
                atPath: catalog.appendingPathComponent("\(name).imageset").path),
                "\(name) is missing from the asset catalog")
            var parts = name.dropFirst(2).split(separator: "-").map(String.init)
            if let last = parts.last, colours.contains(last), parts.count > 1 { parts.removeLast() }
            XCTAssertTrue(plain.contains(parts.joined(separator: "-")),
                          "\(name) has no symbol in IconStyle for the tab bar to draw")
        }
        // Every motionArtwork entry ships its strip, and the ten
        // palette additions Yingxia 1.8.46 ships strips for are in it.
        let motion = Set(strings(in: try block(after: "static let motionArtwork: Set<String> = [", in: icons, end: "\n    ]")))
        for name in motion {
            XCTAssertTrue(FileManager.default.fileExists(
                atPath: catalog.appendingPathComponent("\(name)-motion.imageset").path),
                "\(name) is in motionArtwork but its strip is missing")
        }
        for name in ["k-tv-pink", "k-clapperboard-indigo", "k-music-slate", "k-book-open-orange",
                     "k-book-green", "k-rss-orange", "k-grid-violet", "k-pin-amber",
                     "k-megaphone-orange", "k-eye-off-violet"] {
            XCTAssertTrue(kubai.contains(name) && motion.contains(name),
                          "\(name) should be offered and move on tap")
        }
        for name in symbols {
            XCTAssertTrue(TabGlyph.isSymbolName(name), "\(name) isn't a name a pick can save")
        }
        // Every section's own artwork is offered, so a viewer can always pick it back.
        let own = strings(in: try block(after: "var kubai: String {", in: settings, end: "\n    }\n"),
                          pattern: #":\s*"(k-[^"]+)""#)
        XCTAssertGreaterThanOrEqual(own.count, 10)
        for name in own {
            XCTAssertTrue(kubai.contains(name), "the palette leaves out \(name), a section's own artwork")
        }
    }

    func testEverySectionNameCanTakeAnIcon() throws {
        let settings = try source("Sources/AlohaUI/SettingsView.swift")
        let cases = try XCTUnwrap(settings.range(of: "case home, playlists, search"))
        let names = strings(in: settings[cases.lowerBound...].prefix(120), pattern: #"([a-z]+)"#)
            .filter { $0 != "case" }
        XCTAssertTrue(names.contains("home") && names.contains("playlists") && names.count >= 12)
        for name in names {
            XCTAssertTrue(TabIconChoices.isSectionName(name), "\(name) can't take an icon")
        }
    }

    func testTabBarSidebarAndMoreDrawThePickedIcon() throws {
        let app = try source("App/AlohaApp.swift")
        let settings = try source("Sources/AlohaUI/SettingsView.swift")
        let home = try source("Sources/AlohaUI/AlohaHomeView.swift")
        let coverFlow = try source("Sources/AlohaUI/AlohaCoverFlow.swift")
        // The tab bar and the sidebar (one Label), the editor's miniature bar
        // and rows, the immersive landscape chrome bar's leading tabs.
        XCTAssertTrue(app.contains("systemImage: tab.symbol(in: TabIconChoices(stored: storedTabIcons)))"))
        XCTAssertTrue(settings.contains("Image(systemName: item.symbol(in: icons))"))
        XCTAssertTrue(settings.contains("tab.symbol(in: TabIconChoices(stored: storedIcons))"))
        XCTAssertTrue(coverFlow.contains("icon: tab.symbol(in: TabIconChoices(stored: storedTabIcons)),"))
        // More's Kubai tiles and rows, the plugin More page's glyph: no
        // section draws its own `kubai` straight any more.
        XCTAssertFalse(app.contains("GlyphTile(symbol: entry.kubai"))
        XCTAssertFalse(home.contains("GlyphTile(symbol: tab.kubai"))
        XCTAssertTrue(app.contains("entry.tileGlyph(in: TabIconChoices(stored: storedIcons))"))
        XCTAssertTrue(home.contains("tab.tileGlyph(in: TabIconChoices(stored: storedIcons))"))
        // Edit Tab Bar opens the icons; the picks are their own setting,
        // not part of the tab order.
        XCTAssertTrue(settings.contains("AlohaTabIconsSheet(sections: bar + more, settingsStore: settingsStore)"))
    }
}
