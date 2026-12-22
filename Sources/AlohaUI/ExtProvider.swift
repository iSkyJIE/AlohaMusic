import Foundation

// MARK: - Extension catalog + provider (Yingxia `MusicExtensions`
// Catalog / Provider, adapted)
//
// One catalog and one stream provider per imported extension.
// They answer the core contracts (`MusicCatalogSource` /
// `MusicStreamProvider`) by asking the extension's script through
// `ExtRuntime` - the script does the platform-specific work, the
// provider only translates between the plugin's types and the
// `ext` contract (see ExtHostAPI.swift).
//
// Catalog id / provider id: `"ext:<extension id>"`, so the
// resolver's route order can address each extension separately
// and the list order (with move-to-top) is the ask order. The
// upstream label shown in the player is `"ext:<name>"`.
//
// Extension tracks carry source `.ext` and their extension song
// ID in `catalogIDs[.ext]`; `videoId` is the extension song ID.

struct ExtCatalog: MusicCatalogSource {
    let ext: MusicExtension
    let runtime: ExtRuntime

    var platform: MusicPlatform { .ext }

    init(ext: MusicExtension, runtime: ExtRuntime) {
        self.ext = ext
        self.runtime = runtime
    }

    func search(_ query: String, page: Int) async throws -> [PlaylistTrack] {
        // Extensions search one page only; `page` is accepted for
        // the protocol and ignored.
        try await runtime.search(ext: ext, keyword: query)
    }
}

struct ExtStreamProvider: MusicStreamProvider {
    let ext: MusicExtension
    let runtime: ExtRuntime

    var id: String { "ext:\(ext.id)" }
    var platforms: Set<MusicPlatform> { [.ext] }

    init(ext: MusicExtension, runtime: ExtRuntime) {
        self.ext = ext
        self.runtime = runtime
    }

    func resolve(
        _ songID: String, platform: MusicPlatform,
        quality: MusicAudioQuality, key: String
    ) async throws -> ResolvedSourceStream {
        let urlString = try await runtime.getUrl(ext: ext, id: songID, quality: quality)
        guard let url = playableURL(urlString) else {
            throw SourceError.noResource
        }
        return ResolvedSourceStream(
            url: url,
            claimedQuality: quality.legacyTier.rawValue,
            upstream: "ext:\(ext.name)")
    }
}
