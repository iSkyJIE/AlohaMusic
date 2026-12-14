import Foundation
import XCTest
@testable import AlohaCore

// HLS tag attribute parsing (pure, no network): the one piece
// of the old host HLS master parsing `HLSPlaylist` still
// reuses. Master/format selection is the plugin's now
// (Jack 2026-12-14).

final class HLSAudioTests: XCTestCase {

    func testParseHLSAttributesKeepsCommasInsideQuotes() {
        let attrs = AlohaHLSMaster.parseHLSAttributes(
            "URI=\"https://example.invalid/a,b/c.m3u8\",TYPE=AUDIO,DEFAULT=YES")
        XCTAssertEqual(attrs["URI"], "https://example.invalid/a,b/c.m3u8")
        XCTAssertEqual(attrs["TYPE"], "AUDIO")
        XCTAssertEqual(attrs["DEFAULT"], "YES")
    }
}
