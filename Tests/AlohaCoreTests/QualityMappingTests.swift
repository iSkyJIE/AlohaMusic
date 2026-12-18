import Foundation
import XCTest
@testable import AlohaCore

// The four-tier quality mapping (`AudioQualityPreference` →
// channel tier / HLS preference / lossless-only gate) and the
// resolver's probe-based lossless gate: a lossy answer counts as
// that channel failing and the chain moves on (1.0.103, G21 —
// the claim-string `isLossless(stream:)` helper is gone; the
// probe reads the format from the file itself).

final class QualityMappingTests: XCTestCase {

    // MARK: - Four-tier mapping

    func testFourTierChannelQuality() {
        XCTAssertEqual(AudioQualityPreference.losslessFirst.channelQuality, .lossless)
        XCTAssertEqual(AudioQualityPreference.losslessOnly.channelQuality, .lossless)
        XCTAssertEqual(AudioQualityPreference.high.channelQuality, .high)
        XCTAssertEqual(AudioQualityPreference.standard.channelQuality, .standard)
    }

    func testFourTierRequiresLossless() {
        XCTAssertFalse(AudioQualityPreference.losslessFirst.requiresLossless)
        XCTAssertTrue(AudioQualityPreference.losslessOnly.requiresLossless)
        XCTAssertFalse(AudioQualityPreference.high.requiresLossless)
        XCTAssertFalse(AudioQualityPreference.standard.requiresLossless)
    }

    func testFourTierPreferHighHLS() {
        XCTAssertTrue(AudioQualityPreference.losslessFirst.preferHighHLS)
        XCTAssertTrue(AudioQualityPreference.losslessOnly.preferHighHLS)
        XCTAssertTrue(AudioQualityPreference.high.preferHighHLS)
        XCTAssertFalse(AudioQualityPreference.standard.preferHighHLS)
    }

    func testAutoIsLosslessFirstAlias() {
        // Source compatibility only: `.auto` is not a case.
        XCTAssertEqual(AudioQualityPreference.auto, .losslessFirst)
        XCTAssertEqual(AudioQualityPreference.allCases.count, 4)
        XCTAssertNil(AudioQualityPreference(rawValue: "auto"))
    }

    // MARK: - Lossless gate (probe-based, 1.0.103 G21)

    /// A canned prober that reads the format off the URL: `.flac`
    /// reads as FLAC, anything else as MP3 — both complete, so
    /// the gate, not the timing, decides.
    private static func probeByURL() -> MusicStreamProbe {
        { stream, _ in
            if stream.url.absoluteString.contains(".flac") {
                return MusicProbeResult(
                    format: MusicAudioFormat(codec: .flac, sampleRate: 44100, bitDepth: 16),
                    duration: 269, completeness: .complete, evidence: [.header])
            }
            return MusicProbeResult(
                format: MusicAudioFormat(codec: .mp3, bitrate: 320),
                duration: 269, completeness: .complete, evidence: [.header])
        }
    }

    // MARK: - Resolver `requiresLossless` wiring

    struct LossyFirstProvider: MusicStreamProvider {
        let id: String
        let platforms: Set<MusicPlatform>
        let result: Result<ResolvedSourceStream, SourceError>

        func resolve(_ songID: String, platform: MusicPlatform, quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream {
            try result.get()
        }
    }

    private static func order() -> [MusicRoutes.Route] {
        [
            MusicRoutes.Route(.qq, "vkeys"),
            MusicRoutes.Route(.netease, "gdstudio"),
        ]
    }

    func testLosslessOnlySkipsLossyChannel() async throws {
        // (1.0.103, G21) The probe, not the claim, decides: the
        // first channel's MP3 is lossy, so lossless-only skips
        // it for the FLAC channel — even though the MP3 stream
        // claims "320" and the FLAC stream claims "br 999".
        let resolver = SourceResolver(
            providers: [
                LossyFirstProvider(id: "vkeys", platforms: [.qq], result: .success(
                    ResolvedSourceStream(url: URL(string: "https://example.com/lossy.mp3")!, claimedQuality: "320", upstream: "vkeys"))),
                LossyFirstProvider(id: "gdstudio", platforms: [.netease], result: .success(
                    ResolvedSourceStream(url: URL(string: "https://example.com/loss.flac")!, claimedQuality: "br 999", upstream: "gdstudio"))),
            ],
            order: Self.order(),
            prober: Self.probeByURL()
        )
        let stream = try await resolver.select(
            trackIDs: [.qq: "001", .netease: "123"],
            quality: .lossless, key: "", requiresLossless: true
        ).stream
        XCTAssertEqual(stream.upstream, "gdstudio")
        XCTAssertEqual(stream.url.absoluteString, "https://example.com/loss.flac")
    }

    func testLosslessOnlyAllLossyThrowsNotLossless() async {
        // (1.0.103, G21) Every channel only has lossy audio: the
        // selection throws `.notLossless` — the streams were
        // found, but none is lossless.
        let resolver = SourceResolver(
            providers: [
                LossyFirstProvider(id: "vkeys", platforms: [.qq], result: .success(
                    ResolvedSourceStream(url: URL(string: "https://example.com/a.mp3")!, claimedQuality: "320", upstream: "vkeys"))),
                LossyFirstProvider(id: "gdstudio", platforms: [.netease], result: .success(
                    ResolvedSourceStream(url: URL(string: "https://example.com/b.mp3")!, claimedQuality: "br 320", upstream: "gdstudio"))),
            ],
            order: Self.order(),
            prober: Self.probeByURL()
        )
        do {
            _ = try await resolver.select(
                trackIDs: [.qq: "001", .netease: "123"],
                quality: .lossless, key: "", requiresLossless: true
            )
            XCTFail("expected notLossless when every channel only has lossy audio")
        } catch {
            XCTAssertEqual(error as? SourceError, .notLossless)
        }
    }

    // MARK: - "Use Even If Lossy" (Yingxia MusicTests.swift:1495-1513)

    struct DelayedProvider: MusicStreamProvider {
        let id: String
        let platforms: Set<MusicPlatform>
        let stream: ResolvedSourceStream
        var delay: Duration = .zero
        func resolve(_ songID: String, platform: MusicPlatform, quality: MusicAudioQuality, key: String) async throws -> ResolvedSourceStream {
            if delay != .zero { try await Task.sleep(for: delay) }
            return stream
        }
    }

    private static func lossyFirstResolver(marked: Set<String>) -> SourceResolver {
        SourceResolver(
            providers: [
                DelayedProvider(id: "vkeys", platforms: [.qq], stream:
                    ResolvedSourceStream(url: URL(string: "https://example.com/a.mp3")!, upstream: "vkeys")),
                DelayedProvider(id: "gdstudio", platforms: [.netease], stream:
                    ResolvedSourceStream(url: URL(string: "https://example.com/b.flac")!, upstream: "gdstudio"),
                    delay: .milliseconds(300)),
            ],
            order: Self.order(),
            prober: Self.probeByURL(),
            lossyFirstProviders: marked)
    }

    func testMarkedLossyFirstBeatsLowerLossless() async throws {
        let resolved = try await Self.lossyFirstResolver(marked: ["vkeys"]).select(
            trackIDs: [.qq: "001", .netease: "123"], preference: .losslessPreferred, key: "")
        XCTAssertEqual(resolved.stream.upstream, "vkeys")
        XCTAssertTrue(resolved.degraded)
    }

    func testUnmarkedLossyLosesToLowerLossless() async throws {
        let resolved = try await Self.lossyFirstResolver(marked: []).select(
            trackIDs: [.qq: "001", .netease: "123"], preference: .losslessPreferred, key: "")
        XCTAssertEqual(resolved.stream.upstream, "gdstudio")
        XCTAssertFalse(resolved.degraded)
    }

    func testLosslessOnlyIgnoresLossyMark() async throws {
        let resolved = try await Self.lossyFirstResolver(marked: ["vkeys"]).select(
            trackIDs: [.qq: "001", .netease: "123"], preference: .losslessOnly, key: "")
        XCTAssertEqual(resolved.stream.upstream, "gdstudio")
    }

    func testLossyFirstSettingsRoundTrip() throws {
        var settings = PluginSettings()
        XCTAssertTrue(settings.lossyFirstProviders.isEmpty)
        settings.lossyFirstProviders = ["lx:a", "channel:vkeys"]
        let decoded = try JSONDecoder().decode(
            PluginSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded.lossyFirstProviders, ["lx:a", "channel:vkeys"])
        XCTAssertTrue(decoded.isLossyFirst("lx:a"))
    }

    func testLosslessFirstStillAcceptsLossyFallback() async throws {
        // Default (`requiresLossless` off): the first channel's
        // lossy answer plays, exactly as before.
        let resolver = SourceResolver(
            providers: [
                LossyFirstProvider(id: "vkeys", platforms: [.qq], result: .success(
                    ResolvedSourceStream(url: URL(string: "https://example.com/a.mp3")!, claimedQuality: "320", upstream: "vkeys"))),
            ],
            order: Self.order()
        )
        let stream = try await resolver.select(
            trackIDs: [.qq: "001"], quality: .lossless, key: ""
        ).stream
        XCTAssertEqual(stream.upstream, "vkeys")
    }
}
