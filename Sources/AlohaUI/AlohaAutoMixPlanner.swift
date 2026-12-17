// MARK: - AutoMix smart engine, decode + planner API (Coda)
//
// The AlohaUI half of the smart engine; the pure planner /
// scorer / beat tracker is `AlohaAutoMixEngine.swift` in
// AlohaCore. Coda counterparts (Wow-CaiCai/Coda 0.1.7,
// HEAD 1e8deb6, Sources/Coda/Core/Player/AutoMix/):
//   - decode: AutoMixAudioAnalyzer.swift:912-1024
//     (AVAssetReader, 22050 Hz mono Float32, timeRange
//     windows), full-track in 32 s windows :296-356,
//     in-memory LRU cache (24 tracks) :240,344-352
//   - pair analysis: analyzePair :284-294
//   - when to prepare: AutoMixPlaybackCoordinator.swift
//     :100-188 (preloadLeadTime, smart at least 60 s,
//     utility-priority task, cancellation)
//   - envelope execution: AutoMixDeckTransitionController
//     .swift:303-388 (20 ms tick, gains -> deck volume,
//     rate glide)
// Stated gaps vs Coda:
//   - No BeatNet model (see AlohaAutoMixEngine.swift header
//     for the size reason); onset autocorrelation instead.
//   - No staged download of remote audio
//     (AutoMixAudioAnalyzer.swift:820-910): a progressive
//     stream is read directly by AVAssetReader when
//     analyzesStreamingTracks is on; HLS (.m3u8) cannot be
//     read that way and falls back, as does any decode
//     failure. This avoids a second full download of a song
//     that is about to stream anyway.
//   - No equalizer bass-swap (AutoMixEqualizerEnvelope
//     .swift): the tap has no per-transition EQ.
//   - Tracks longer than 600 s are analyzed over their
//     first 600 s only (sample memory); the planner still
//     sees the real durations, so a very long outgoing
//     track simply fails the smart gate and falls back.
//
// Integration (PlayerViewModel, parent-owned): see
// `AlohaAutoMixPlanner` below. The tap kernel's fades are
// unsmoothed equal-power only (AlohaSoundC/MusicSound.c),
// so a plan's curve is executed by `AlohaAutoMixFadeRamp`
// on player volume instead of tap fadeIn/fadeOut.

import AVFoundation
import Foundation
import os

/// What the planner needs about one song. `url` is the
/// already-resolved playable address (local file, downloaded
/// file, or direct stream) — the same URL `makeIncoming`
/// puts in the incoming item; nil means unresolvable yet.
struct AlohaAutoMixTrackInput: Sendable {
    var id: String
    var url: URL?
    var headers: [String: String] = [:]
    var duration: Double

    var isLocal: Bool { url?.isFileURL ?? false }
    var isHLS: Bool {
        guard let url else { return false }
        return url.pathExtension.lowercased() == "m3u8"
            || url.absoluteString.lowercased().contains(".m3u8")
    }
}

enum AlohaAutoMixAnalysisError: Error {
    case audioTrackMissing
    case readerCouldNotStart
    case readerFailed
    case invalidAudioBuffer
}

/// Decodes and analyzes songs off the main actor, caching
/// by track id + rounded duration (Coda caches by song id,
/// AutoMixAudioAnalyzer.swift:231-240; Aloha adds duration
/// because one id can resolve to different edits).
actor AlohaAutoMixAnalyzer {
    static let shared = AlohaAutoMixAnalyzer()

    private struct Key: Hashable {
        var id: String
        var durationSeconds: Int
    }

    private static let maximumCachedTracks = 24
    private static let maximumAnalyzedSeconds = 600.0

    private var cache: [Key: AlohaAutoMixTrackAnalysis] = [:]
    private var order: [Key] = []

    func clearCache() {
        cache.removeAll()
        order.removeAll()
    }

    /// nil = not analyzable here (no URL, HLS, streaming
    /// analysis off, too short); throws only on decode
    /// failure. Either way the planner falls back.
    func analysis(for input: AlohaAutoMixTrackInput,
                  analyzesStreamingTracks: Bool) async throws -> AlohaAutoMixTrackAnalysis? {
        guard let url = input.url, input.duration > 4, !input.isHLS else { return nil }
        guard input.isLocal || analyzesStreamingTracks else { return nil }
        let key = Key(id: input.id, durationSeconds: Int(input.duration.rounded()))
        if let cached = cache[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return cached
        }
        let samples = try await Self.decodeSamples(url: url, headers: input.headers,
                                                   duration: min(input.duration,
                                                                 Self.maximumAnalyzedSeconds))
        try Task.checkCancellation()
        // Feature extraction is CPU work; keep it off the
        // actor's executor turn-taking by running detached
        // at utility priority (coordinator's planning task
        // is .utility, AutoMixPlaybackCoordinator.swift:140).
        let analysis = await Task.detached(priority: .utility) {
            AlohaAutoMixFeatureExtractor.analyze(samples: samples)
        }.value
        guard let analysis else { return nil }
        cache[key] = analysis
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > Self.maximumCachedTracks {
            cache.removeValue(forKey: order.removeFirst())
        }
        return analysis
    }

    /// Whole-track decode in 32 s windows
    /// (AutoMixAudioAnalyzer.swift:296-340, 912-1024).
    private static func decodeSamples(url: URL, headers: [String: String],
                                      duration: Double) async throws -> [Float] {
        let asset = headers.isEmpty
            ? AVURLAsset(url: url)
            : AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw AlohaAutoMixAnalysisError.audioTrackMissing
        }
        var samples: [Float] = []
        samples.reserveCapacity(Int(duration) * AlohaAutoMixFeatureExtractor.sampleRate)
        var start = 0.0
        while start < duration {
            try Task.checkCancellation()
            let window = min(AlohaAutoMixFeatureExtractor.windowDuration, duration - start)
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(
                start: CMTime(seconds: start, preferredTimescale: 600),
                duration: CMTime(seconds: window, preferredTimescale: 600))
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: Double(AlohaAutoMixFeatureExtractor.sampleRate),
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else {
                throw AlohaAutoMixAnalysisError.invalidAudioBuffer
            }
            reader.add(output)
            guard reader.startReading() else {
                throw AlohaAutoMixAnalysisError.readerCouldNotStart
            }
            let maximum = AlohaAutoMixFeatureExtractor.sampleRate * Int(window.rounded(.up))
            var windowSamples = 0
            while reader.status == .reading, windowSamples < maximum {
                try Task.checkCancellation()
                guard let buffer = output.copyNextSampleBuffer() else { break }
                defer { CMSampleBufferInvalidate(buffer) }
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                var lengthAtOffset = 0
                var totalLength = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                let status = CMBlockBufferGetDataPointer(
                    block, atOffset: 0, lengthAtOffsetOut: &lengthAtOffset,
                    totalLengthOut: &totalLength, dataPointerOut: &dataPointer)
                guard status == kCMBlockBufferNoErr, let dataPointer else {
                    throw AlohaAutoMixAnalysisError.invalidAudioBuffer
                }
                let count = min(totalLength / MemoryLayout<Float>.stride,
                                maximum - windowSamples)
                let floats = UnsafeRawPointer(dataPointer)
                    .assumingMemoryBound(to: Float.self)
                samples.append(contentsOf: UnsafeBufferPointer(start: floats, count: count))
                windowSamples += count
            }
            if reader.status == .reading { reader.cancelReading() }
            if reader.status == .failed {
                throw AlohaAutoMixAnalysisError.readerFailed
            }
            guard windowSamples > 0 else { break }
            start += window
        }
        guard !samples.isEmpty else {
            throw AlohaAutoMixAnalysisError.invalidAudioBuffer
        }
        return samples
    }
}

/// The API PlayerViewModel integrates against.
///
/// `crossfadeIfDue` is a synchronous tick, so the intended
/// flow is: once the next track is known and remaining time
/// is within `preloadLeadTime` (smart: at least 60 s, Coda
/// AutoMixPlaybackCoordinator.swift:132-135), call
/// `prepare(current:next:configuration:)`; each tick, read
/// `readyPlan(currentID:nextID:configuration:)` — outer nil
/// = still analyzing (use the fallback `transitionSeconds`
/// only once the fade can no longer wait), inner nil = no
/// transition (fallback `.normal`). A ready plan replaces
/// `transitionSeconds`: overlap = `plan.duration`, fade
/// start = `plan.outgoingStartTime` in outgoing song-time,
/// incoming seeks to `plan.incomingStartTime` before
/// playing, rates glide per plan, curve runs through
/// `AlohaAutoMixFadeRamp` instead of the tap fades.
enum AlohaAutoMixPlanner {
    /// Analyze (smart mode only) and plan. Any failure —
    /// unreachable stream, HLS, low confidence — returns
    /// the configured fallback plan, exactly Coda's
    /// makePlan with nil analysis
    /// (AutoMixTransitionPlanner.swift:58-107).
    static func plan(current: AlohaAutoMixTrackInput,
                     next: AlohaAutoMixTrackInput,
                     configuration: AlohaAutoMixConfiguration) async -> AlohaAutoMixPlan? {
        var pair: AlohaAutoMixPairAnalysis?
        if configuration.mode == .smart {
            do {
                async let outgoing = AlohaAutoMixAnalyzer.shared.analysis(
                    for: current,
                    analyzesStreamingTracks: configuration.analyzesStreamingTracks)
                async let incoming = AlohaAutoMixAnalyzer.shared.analysis(
                    for: next,
                    analyzesStreamingTracks: configuration.analyzesStreamingTracks)
                if let outgoingAnalysis = try await outgoing,
                   let incomingAnalysis = try await incoming {
                    pair = AlohaAutoMixPairAnalysis(outgoing: outgoingAnalysis,
                                                    incoming: incomingAnalysis)
                }
            } catch {
                pair = nil
            }
        }
        return AlohaAutoMixEngine.makePlan(
            configuration: configuration,
            outgoingDuration: current.duration,
            incomingDuration: next.duration,
            analysis: pair)
    }

    @MainActor
    static func plan(current: AlohaAutoMixTrackInput,
                     next: AlohaAutoMixTrackInput,
                     preferences: AlohaAutoMixPreferences) async -> AlohaAutoMixPlan? {
        await plan(current: current, next: next,
                   configuration: preferences.configuration)
    }

    // MARK: Prepared-plan store for the synchronous tick

    private struct Prepared {
        var currentID: String
        var nextID: String
        var configuration: AlohaAutoMixConfiguration
        var plan: AlohaAutoMixPlan??
    }

    private static let prepared = OSAllocatedUnfairLock<Prepared?>(initialState: nil)
    private static let preparationTask = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    /// Fire-and-forget preparation; repeated calls for the
    /// same pair + configuration are no-ops, a different
    /// pair replaces (and cancels) the old one — the
    /// coordinator's single planning task
    /// (AutoMixPlaybackCoordinator.swift:76,129-140).
    static func prepare(current: AlohaAutoMixTrackInput,
                        next: AlohaAutoMixTrackInput,
                        configuration: AlohaAutoMixConfiguration) {
        let already = prepared.withLock { state -> Bool in
            if let state, state.currentID == current.id, state.nextID == next.id,
               state.configuration == configuration {
                return true
            }
            state = Prepared(currentID: current.id, nextID: next.id,
                             configuration: configuration, plan: nil)
            return false
        }
        guard !already else { return }
        let task = Task(priority: .utility) {
            let result = await plan(current: current, next: next,
                                    configuration: configuration)
            guard !Task.isCancelled else { return }
            prepared.withLock { state in
                guard state?.currentID == current.id,
                      state?.nextID == next.id,
                      state?.configuration == configuration else { return }
                state?.plan = .some(result)
            }
        }
        preparationTask.withLock { old in
            old?.cancel()
            old = task
        }
    }

    /// Outer nil: not prepared / still analyzing. Inner
    /// nil: prepared, and the answer is no transition.
    static func readyPlan(currentID: String, nextID: String,
                          configuration: AlohaAutoMixConfiguration) -> AlohaAutoMixPlan?? {
        prepared.withLock { state in
            guard let state, state.currentID == currentID,
                  state.nextID == nextID,
                  state.configuration == configuration else { return nil }
            return state.plan
        }
    }

    static func cancelPreparation() {
        preparationTask.withLock { task in
            task?.cancel()
            task = nil
        }
        prepared.withLock { $0 = nil }
    }
}

/// Executes a plan's fade curve + tempo glide on the two
/// players, 20 ms tick (AutoMixDeckTransitionController
/// .swift:303-388). Use INSTEAD of the tap's
/// fadeIn/fadeOut for a planned transition: the kernel
/// only knows unsmoothed equal-power, while the plan's
/// curve (equalPower smoothstepped / smooth / linear,
/// AutoMixFadeEnvelope.swift:7-32) must be exact. The
/// incoming player must already be seeked to
/// `plan.incomingStartTime` and playing; call `start` at
/// the moment the overlap begins. On finish the incoming
/// player is left at `baseVolume` / rate 1 and the
/// outgoing at volume 0 for the tail to retire.
@MainActor
final class AlohaAutoMixFadeRamp {
    private var task: Task<Void, Never>?

    var isRunning: Bool { task != nil }

    func start(plan: AlohaAutoMixPlan,
               outgoing: AVPlayer, incoming: AVPlayer,
               baseVolume: Float = 1,
               onFinish: (@MainActor () -> Void)? = nil) {
        cancel()
        let started = ContinuousClock.now
        let duration = max(plan.duration, 0.1)
        incoming.volume = 0
        incoming.rate = Float(plan.incomingStartPlaybackRate)
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let elapsed = started.duration(to: ContinuousClock.now)
                let seconds = Double(elapsed.components.seconds)
                    + Double(elapsed.components.attoseconds) / 1e18
                let progress = min(max(seconds / duration, 0), 1)
                let gains = AlohaAutoMixFade.gains(at: progress, curve: plan.fadeCurve)
                outgoing.volume = baseVolume * Float(gains.outgoing)
                incoming.volume = baseVolume * Float(gains.incoming)
                if outgoing.rate != 0 {
                    outgoing.rate = Float(AlohaAutoMixTempo.playbackRate(
                        at: progress, startRate: 1,
                        endRate: plan.outgoingEndPlaybackRate))
                }
                if incoming.rate != 0 {
                    incoming.rate = Float(AlohaAutoMixTempo.playbackRate(
                        at: progress, startRate: plan.incomingStartPlaybackRate,
                        endRate: 1))
                }
                if progress >= 1 { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard !Task.isCancelled else { return }
            incoming.volume = baseVolume
            if incoming.rate != 0 { incoming.rate = 1 }
            outgoing.volume = 0
            self?.task = nil
            onFinish?()
        }
    }

    /// Stop without touching volumes/rates (the caller is
    /// tearing the transition down itself).
    func cancel() {
        task?.cancel()
        task = nil
    }
}
