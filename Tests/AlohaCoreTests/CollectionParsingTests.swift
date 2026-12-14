import Foundation
import XCTest
@testable import AlohaCore

// Collection ranking + album lookup (pure functions, no
// network). The host QQ/NetEase collection parsers are deleted
// (Jack 2026-12-14: parsing lives in plugins); ranking and the
// lookup over plugin-supplied collections stay host logic.

final class CollectionParsingTests: XCTestCase {

    // MARK: Rank + album lookup

    func testCollectionRank() {
        let exact = MusicCollection(kind: .album, platform: .netease, collectionID: "1", title: "晴天")
        let contains = MusicCollection(kind: .album, platform: .netease, collectionID: "2", title: "晴天精选")
        let artist = MusicCollection(kind: .album, platform: .netease, collectionID: "3", title: "其他", subtitle: "周杰伦")
        let ranked = MusicCollections.rank([contains, artist, exact], query: "晴天")
        XCTAssertEqual(ranked.map(\.collectionID), ["1", "2", "3"])
        let artistFirst = MusicCollections.rank([exact, artist], query: "周杰伦")
        XCTAssertEqual(artistFirst.map(\.collectionID), ["3", "1"])
    }

    func testCollectionRankTitleAndOwnerBeatsExactTitle() {
        // (1.0.99, G13) Yingxia `MusicCollections.rank` (`MusicCollections.swift:62-84`): a title
        // AND owner match (110) beats an exact title alone (100).
        let exact = MusicCollection(kind: .album, platform: .netease, collectionID: "1", title: "晴天")
        let both = MusicCollection(kind: .album, platform: .netease, collectionID: "2", title: "晴天", subtitle: "周杰伦")
        let ranked = MusicCollections.rank([exact, both], query: "晴天 周杰伦")
        XCTAssertEqual(ranked.map(\.collectionID), ["2", "1"])
    }

    func testCollectionRankPinyinWholeArtist() {
        // (1.0.99, G13) An artist who is the whole query, typed in pinyin (70): "zhoujielun" is 周杰伦.
        let other = MusicCollection(kind: .album, platform: .netease, collectionID: "1", title: "其他")
        let artist = MusicCollection(kind: .album, platform: .netease, collectionID: "2", title: "其他", subtitle: "周杰伦")
        let ranked = MusicCollections.rank([other, artist], query: "zhoujielun")
        XCTAssertEqual(ranked.map(\.collectionID), ["2", "1"])
    }

    func testAlbumLookupKnown() {
        let track = PlaylistTrack(
            videoId: "001", title: "Song", artist: "周杰伦",
            source: .qq, catalogIDs: [.qq: "001"],
            album: "叶惠美", albumIDs: [.qq: "ALB1"])
        let known = MusicAlbumLookup.known(track)
        XCTAssertEqual(known?.collectionID, "ALB1")
        XCTAssertEqual(known?.title, "叶惠美")
        XCTAssertEqual(known?.platform, .qq)
        // A YouTube track has nothing to look up.
        let yt = PlaylistTrack(videoId: "abc", title: "Song", album: "叶惠美", albumIDs: [.qq: "ALB1"])
        XCTAssertFalse(MusicAlbumLookup.canLook(yt))
        XCTAssertNil(MusicAlbumLookup.known(yt))
    }

    func testAlbumLookupKnownOwnLibrary() {
        // (1.0.99, G14) Yingxia `MusicAlbumLookup.known` (`MusicCollections.swift:93-100`): a song
        // of the listener's own folder opens its album there, never a catalog's. An own song
        // carries no `source` at all — it is identified by its local catalog ID — so the branch
        // must fire without one.
        let track = PlaylistTrack(
            videoId: "folder/song.mp3", title: "Song", artist: "Artist",
            catalogIDs: [.local: "folder/song.mp3"],
            album: "My Album", albumIDs: [.local: "ALB-LOCAL"])
        let known = MusicAlbumLookup.known(track)
        XCTAssertEqual(known?.collectionID, "ALB-LOCAL")
        XCTAssertEqual(known?.title, "My Album")
        XCTAssertEqual(known?.platform, .local)
    }

    func testAlbumLookupBestMatchesArtist() {
        let track = PlaylistTrack(
            videoId: "001", title: "Song", artist: "周杰伦",
            source: .migu, catalogIDs: [.migu: "a_b"], album: "叶惠美")
        let wrongArtist = MusicCollection(kind: .album, platform: .qq, collectionID: "ALB9", title: "叶惠美", subtitle: "别人")
        let rightArtist = MusicCollection(kind: .album, platform: .qq, collectionID: "ALB1", title: "叶惠美", subtitle: "周杰伦")
        XCTAssertEqual(MusicAlbumLookup.best([wrongArtist, rightArtist], for: track)?.collectionID, "ALB1")
        XCTAssertNil(MusicAlbumLookup.best([wrongArtist], for: track))
    }
}
