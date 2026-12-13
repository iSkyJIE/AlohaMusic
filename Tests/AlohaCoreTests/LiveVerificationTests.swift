import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import AlohaCore

// Live network verification — gated on environment variables so
// nothing runs (or is hardcoded) by default. YouTube is a
// platform plugin now (Jack 2026-12-12), so there is no built-in
// YouTube live check here; the remaining checks cover the
// pasted-Spotify-playlist reader and the catalog clients that
// only exist after the listener adds the official source.
final class LiveVerificationTests: XCTestCase {

    /// Live Spotify chain (embed page -> track list). Runs ONLY
    /// when a public
    /// Spotify playlist id is passed via
    /// ALOHA_SPOTIFY_LIVE_ID. The embed read and the search
    /// both work from datacenter IPs; the Web API pagination is
    /// only exercised when the list exceeds the embed cap.
    func testLiveSpotifyFetchAndMatch() async throws {
        guard let spotifyID = ProcessInfo.processInfo.environment["ALOHA_SPOTIFY_LIVE_ID"],
              !spotifyID.isEmpty else {
            throw XCTSkip("Set ALOHA_SPOTIFY_LIVE_ID (a public Spotify playlist id) to run the Spotify live check.")
        }
        let spotify = SpotifyClient()
        let playlist = try await spotify.fetchPlaylist(
            playlistId: spotifyID, sourceInput: "https://open.spotify.com/playlist/\(spotifyID)")
        XCTAssertEqual(playlist.effectiveSource, .spotify)
        XCTAssertFalse(playlist.tracks.isEmpty)
        let first = try XCTUnwrap(playlist.tracks.first)
        XCTAssertEqual(first.effectiveSource, .spotify)
        XCTAssertFalse(first.title.isEmpty)
        XCTAssertNotNil(first.durationSeconds)

    }
    // MARK: - Music search catalogs (1.0.5)
    //
    // Gated on ALOHA_LIVE_SEARCH=1 (set in CI's core-linux
    // env). NetEase search is expected to answer from anywhere;
    // QQ search answers code 2001 to anonymous callers from
    // datacenter IPs, so that outcome is recorded, not failed —
    // Jack's phone (residential IP) is the real QQ verification.

    func testLiveKuwoSearch() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        let tracks = try await KuwoMusicCatalog().search("周杰伦 晴天", page: 1)
        XCTAssertFalse(tracks.isEmpty, "Kuwo search returned no tracks")
        let first = try XCTUnwrap(tracks.first)
        XCTAssertFalse(first.title.isEmpty)
        XCTAssertEqual(first.source, .kuwo)
        XCTAssertEqual(first.catalogIDs?[.kuwo], first.videoId)
        print("Kuwo live search: \(tracks.count) tracks, first: \(first.title)")
    }

    func testLiveMiguSearch() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        let tracks = try await MiguMusicCatalog().search("周杰伦 晴天", page: 1)
        XCTAssertFalse(tracks.isEmpty, "Migu search returned no tracks")
        let first = try XCTUnwrap(tracks.first)
        XCTAssertFalse(first.title.isEmpty)
        XCTAssertEqual(first.source, .migu)
        XCTAssertEqual(first.catalogIDs?[.migu], first.videoId)
        XCTAssertNotNil(MiguMusicCatalog.ids(first.videoId), "Migu song ID must split into content/copyright IDs")
        print("Migu live search: \(tracks.count) tracks, first: \(first.title)")
    }

    // MARK: - Collections + Apple Music metadata (1.0.7)

    func testLiveNeteaseCollections() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        let catalog = NeteaseMusicCatalog()
        let albums = try await catalog.searchCollections("周杰伦", kind: .album, page: 1)
        XCTAssertFalse(albums.isEmpty, "NetEase album search returned no albums")
        let firstAlbum = try XCTUnwrap(albums.first)
        XCTAssertFalse(firstAlbum.title.isEmpty)
        let albumTracks = try await catalog.tracks(of: firstAlbum)
        XCTAssertFalse(albumTracks.isEmpty, "NetEase album has no tracks")
        print("NetEase live albums: \(albums.count), first album \(firstAlbum.title) has \(albumTracks.count) tracks")
        let playlists = try await catalog.searchCollections("周杰伦", kind: .playlist, page: 1)
        XCTAssertFalse(playlists.isEmpty, "NetEase playlist search returned no playlists")
        let firstPlaylist = try XCTUnwrap(playlists.first)
        let playlistTracks = try await catalog.tracks(of: firstPlaylist)
        XCTAssertFalse(playlistTracks.isEmpty, "NetEase playlist has no tracks")
        print("NetEase live playlists: \(playlists.count), first playlist \(firstPlaylist.title) has \(playlistTracks.count) tracks")
    }

    func testLiveNeteaseArtists() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        let artists = try await NeteaseMusicCatalog().searchArtists("周杰伦", page: 1)
        XCTAssertFalse(artists.isEmpty, "NetEase artist search returned no artists")
        XCTAssertEqual(artists.first?.name, "周杰伦")
        print("NetEase live artists: \(artists.count), first: \(artists.first?.name ?? "")")
    }

    func testLiveQQCollections() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        do {
            let albums = try await QQMusicCatalog().searchCollections("周杰伦", kind: .album, page: 1)
            XCTAssertFalse(albums.isEmpty, "QQ album search returned no albums")
            print("QQ live albums: \(albums.count), first: \(albums.first?.title ?? "")")
        } catch let error as SourceError {
            // Code 2001: the anonymous-caller refusal from datacenter
            // IPs. Recorded honestly, not failed — the phone verifies.
            if case .invalidResponse(let detail) = error, detail.contains("2001") {
                print("QQ live collections: code 2001 (anonymous refusal from this IP) — needs a residential IP to verify.")
                return
            }
            throw error
        }
    }

    func testLiveAppleMusicSearch() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        let catalog = AppleMusicCatalog()
        // Chinese music answers from the Taiwan storefront.
        let songs = try await catalog.searchSongs("周杰伦 晴天")
        XCTAssertFalse(songs.isEmpty, "Apple Music search returned no songs")
        let first = try XCTUnwrap(songs.first)
        XCTAssertFalse(first.title.isEmpty)
        XCTAssertNotNil(first.artist)
        print("Apple Music live search: \(songs.count) songs, first: \(first.title) — \(first.artist ?? "")")
        // An artist lookup resolves albums, proving the lookup path.
        if let artistID = first.artistID {
            let albums = try await catalog.artistAlbums(artistID: artistID)
            XCTAssertFalse(albums.isEmpty, "Apple Music artist has no albums")
            print("Apple Music live artist albums: \(albums.count), first: \(albums.first?.title ?? "")")
        }
    }

    func testLiveNeteaseSearch() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        let tracks = try await NeteaseMusicCatalog().search("周杰伦 晴天", page: 1)
        XCTAssertFalse(tracks.isEmpty, "NetEase search returned no tracks")
        let first = try XCTUnwrap(tracks.first)
        XCTAssertFalse(first.title.isEmpty)
        XCTAssertEqual(first.source, .netease)
        XCTAssertEqual(first.catalogIDs?[.netease], first.videoId)
        print("NetEase live search: \(tracks.count) tracks, first: \(first.title)")
    }

    func testLiveQQSearch() async throws {
        guard ProcessInfo.processInfo.environment["ALOHA_LIVE_SEARCH"] == "1" else {
            throw XCTSkip("Set ALOHA_LIVE_SEARCH=1 to run the live catalog search check.")
        }
        do {
            let tracks = try await QQMusicCatalog().search("周杰伦 晴天", page: 1)
            XCTAssertFalse(tracks.isEmpty, "QQ search returned no tracks")
            let first = try XCTUnwrap(tracks.first)
            XCTAssertFalse(first.title.isEmpty)
            XCTAssertEqual(first.source, .qq)
            print("QQ live search: \(tracks.count) tracks, first: \(first.title)")
        } catch let error as SourceError {
            // Code 2001: the anonymous-caller refusal from datacenter
            // IPs. Recorded honestly, not failed — the phone verifies.
            if case .invalidResponse(let detail) = error, detail.contains("2001") {
                print("QQ live search: code 2001 (anonymous refusal from this IP) — needs a residential IP to verify.")
                return
            }
            throw error
        }
    }
}
