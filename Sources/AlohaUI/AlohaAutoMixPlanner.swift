// MARK: - AutoMix smart engine, decode + planner API (Coda)
//
// The AlohaUI half of the smart engine; the pure planner /
// scorer / BeatNet temporal decoder / EQ envelope is
// `AlohaAutoMixEngine.swift` in AlohaCore. Coda
// counterparts (Wow-CaiCai/Coda 0.1.7, HEAD 1e8deb6,
// Sources/Coda/Core/Player/AutoMix/):
//   - decode: AutoMixAudioAnalyzer.swift:913-1024
//     (AVAssetReader, 22050 Hz mono Float32, timeRange
//     windows), full-track in 32 s windows :290-358,
//     in-memory LRU cache (24 tracks) :240,344-352
//   - BeatNet: feature extraction
//     BeatNetFeatureExtractor.swift whole (below), model
//     load/predict AutoMixAudioAnalyzer.swift:638-760,
//     compiled model Resources/BeatNet/BeatNetBDA.mlmodelc
//     (817,616 B, CC BY 4.0, BeatNet.md beside it; Coda
//     bundles the same folder, Package.swift:58-60)
//   - pair analysis: analyzePair :276-288
//   - when to prepare: AutoMixPlaybackCoordinator.swift
//     :100-188 (preloadLeadTime, smart at least 60 s,
//     utility-priority task, cancellation)
//   - envelope execution: AutoMixDeckTransitionController
//     .swift:303-388 (20 ms tick, gains -> deck volume,
//     rate glide, EQ applied :284,331,555-588, reset
//     :169,501)
// Stated gaps vs Coda:
//   - The compiled model needs iOS 18 (its metadata
//     availability; Coda's copy is the same file) while
//     Aloha deploys to iOS 17: where the model cannot
//     load or predict, analysis falls back to the onset
//     autocorrelation in AlohaCore instead of Coda's
//     analysis-failure fallback plan. A model that runs
//     but reads low confidence is not second-guessed —
//     the planner's confidence gate decides, as in Coda.
//   - No staged download of remote audio
//     (AutoMixAudioAnalyzer.swift:820-910): a progressive
//     stream is read directly by AVAssetReader when
//     analyzesStreamingTracks is on; HLS (.m3u8) cannot be
//     read that way and falls back, as does any decode
//     failure. This avoids a second full download of a song
//     that is about to stream anyway.
//   - The EQ bass-swap rides the tap kernel's ten-band
//     user EQ as offsets (AlohaAutoMixEqualizer.bandOffsets
//     in AlohaCore), not a per-deck AVAudioUnitEQ
//     (AudioPlaybackDeck.swift:275-298): Aloha's decks are
//     AVPlayers behind one tap each. Envelope values and
//     timing are Coda's; the response matches Coda's at
//     Aloha's band centres.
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

import Accelerate
import AVFoundation
import CoreML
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
    /// Coda `AutoMixAnalysisError.modelMissing` /
    /// `.invalidModelOutput` (AutoMixAudioAnalyzer.swift:
    /// 194-223); either one sends analysis to the onset
    /// fallback.
    case modelMissing
    case invalidModelOutput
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
        // BeatNet first (Coda's analyzeFullTrack,
        // AutoMixAudioAnalyzer.swift:290-358); any model
        // failure — missing, iOS < 18, prediction error —
        // falls back to the onset analysis.
        let analysis = await Task.detached(priority: .utility) {
            (try? AlohaBeatNetRunner.shared.analyze(samples: samples))
                ?? AlohaAutoMixFeatureExtractor.analyze(samples: samples)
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

/// Runs the BeatNet model over a decoded track: 32 s
/// windows (AutoMixAudioAnalyzer.swift:290-358), feature
/// extraction + prediction per window (:403-443), temporal
/// decode + merge in AlohaCore. One shared runner, locked:
/// Coda's analyzer is an actor holding the model and
/// extractor (:245-275), so its predictions serialize the
/// same way; Aloha's decode stays parallel in the analyzer
/// actor above.
final class AlohaBeatNetRunner: @unchecked Sendable {
    static let shared = AlohaBeatNetRunner()

    private let lock = NSLock()
    private var model: MLModel?
    private var featureExtractor: AlohaBeatNetFeatureExtractor?

    /// Throws on any model failure; the caller falls back
    /// to the onset analysis. `samples` is 22050 Hz mono.
    func analyze(samples: [Float]) throws -> AlohaAutoMixTrackAnalysis {
        lock.lock()
        defer { lock.unlock() }
        let sampleRate = AlohaBeatNetFeatureExtractor.sampleRate
        let duration = Double(samples.count) / Double(sampleRate)
        guard duration >= 4 else {
            throw AlohaAutoMixAnalysisError.invalidAudioBuffer
        }
        let windowDuration = AlohaBeatNetFeatureExtractor.windowDuration
        let segmentCount = max(Int(ceil(max(duration, 0.1) / windowDuration)), 1)
        var segments: [AlohaAutoMixTrackAnalysis] = []
        segments.reserveCapacity(segmentCount)
        let extractor = try loadFeatureExtractor()
        for segmentIndex in 0..<segmentCount {
            let regionStart = Double(segmentIndex) * windowDuration
            let startSample = Int(regionStart * Double(sampleRate))
            let endSample = min(startSample + sampleRate * Int(windowDuration),
                                samples.count)
            let window = startSample < endSample
                ? Array(samples[startSample..<endSample]) : []
            let features = extractor.extract(from: window)
            let activations = try predict(features.values)
            segments.append(AlohaAutoMixBeatNetDecoder.decode(
                activations: activations,
                energy: features.normalizedEnergy,
                loudnessDecibels: features.loudnessDecibels,
                lowFrequencyRatios: features.lowFrequencyRatios,
                midFrequencyRatios: features.midFrequencyRatios,
                highFrequencyRatios: features.highFrequencyRatios,
                spectralNovelty: features.spectralNovelty,
                regionStart: regionStart))
        }
        return AlohaAutoMixBeatNetDecoder.merge(segments: segments,
                                                duration: duration)
    }

    /// AutoMixAudioAnalyzer.swift:263-275.
    private func loadFeatureExtractor() throws -> AlohaBeatNetFeatureExtractor {
        if let featureExtractor { return featureExtractor }
        let created = try AlohaBeatNetFeatureExtractor()
        featureExtractor = created
        return created
    }

    /// The compiled BeatNet model, in the BeatNet folder of
    /// whichever bundle carries Aloha's resources (the app
    /// bundle, or the plugin framework's — the same split
    /// as KubaiIcons.bundle). Coda looks in its SwiftPM
    /// resource bundle the same way
    /// (AutoMixAudioAnalyzer.swift:638-644).
    static var bundledModelURL: URL? {
        #if ALOHA_APP
        let bundle = Bundle.main
        #else
        let bundle = Bundle(for: AlohaPluginEntry.self)
        #endif
        return bundle.url(forResource: "BeatNetBDA", withExtension: "mlmodelc",
                          subdirectory: "BeatNet")
    }

    /// AutoMixAudioAnalyzer.swift:646-661: CPU only.
    private func loadModel() throws -> MLModel {
        if let model { return model }
        guard let modelURL = Self.bundledModelURL else {
            throw AlohaAutoMixAnalysisError.modelMissing
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let loadedModel = try MLModel(contentsOf: modelURL,
                                      configuration: configuration)
        model = loadedModel
        return loadedModel
    }

    /// AutoMixAudioAnalyzer.swift:663-702: 1 x 1600 x 272
    /// Float32 in, named "features".
    private func predict(_ features: [Float]) throws
        -> [(beat: Float, downbeat: Float)] {
        let expectedCount = AlohaBeatNetFeatureExtractor.frameCount
            * AlohaBeatNetFeatureExtractor.featureCount
        guard features.count == expectedCount else {
            throw AlohaAutoMixAnalysisError.invalidModelOutput
        }
        let input = try MLMultiArray(
            shape: [
                1,
                NSNumber(value: AlohaBeatNetFeatureExtractor.frameCount),
                NSNumber(value: AlohaBeatNetFeatureExtractor.featureCount),
            ],
            dataType: .float32)
        let inputPointer = input.dataPointer.bindMemory(
            to: Float.self, capacity: expectedCount)
        features.withUnsafeBufferPointer { featuresPointer in
            guard let baseAddress = featuresPointer.baseAddress else { return }
            inputPointer.update(from: baseAddress, count: expectedCount)
        }
        let provider = try MLDictionaryFeatureProvider(
            dictionary: ["features": input])
        return try activations(from: loadModel(), provider: provider)
    }

    /// AutoMixAudioAnalyzer.swift:704-760: 1 x 1600 x 2
    /// "activations" out, (beat, downbeat) per frame.
    private func activations(from model: MLModel,
                             provider: MLFeatureProvider) throws
        -> [(beat: Float, downbeat: Float)] {
        let prediction = try model.prediction(from: provider)
        guard let output = prediction.featureValue(for: "activations")?
                .multiArrayValue,
              output.shape.map(\.intValue)
                == [1, AlohaBeatNetFeatureExtractor.frameCount, 2] else {
            throw AlohaAutoMixAnalysisError.invalidModelOutput
        }
        let frameCount = AlohaBeatNetFeatureExtractor.frameCount
        var activations: [(Float, Float)] = []
        activations.reserveCapacity(frameCount)
        let frameStride = output.strides.count >= 2 ? output.strides[1].intValue : 2
        let channelStride = output.strides.count >= 3 ? output.strides[2].intValue : 1
        switch output.dataType {
        case .float32:
            let ptr = output.dataPointer.assumingMemoryBound(to: Float.self)
            for frame in 0..<frameCount {
                let base = frame * frameStride
                activations.append((ptr[base], ptr[base + channelStride]))
            }
        // Intel Macs have no Float16; they read such an
        // output through `default`.
        #if arch(arm64)
        case .float16:
            let ptr = output.dataPointer.assumingMemoryBound(to: Float16.self)
            for frame in 0..<frameCount {
                let base = frame * frameStride
                activations.append((Float(ptr[base]),
                                    Float(ptr[base + channelStride])))
            }
        #endif
        case .double:
            let ptr = output.dataPointer.assumingMemoryBound(to: Double.self)
            for frame in 0..<frameCount {
                let base = frame * frameStride
                activations.append((Float(ptr[base]),
                                    Float(ptr[base + channelStride])))
            }
        default:
            for frame in 0..<frameCount {
                let beat = output[[0, NSNumber(value: frame), 0]].floatValue
                let downbeat = output[[0, NSNumber(value: frame), 1]].floatValue
                activations.append((beat, downbeat))
            }
        }
        return activations
    }
}

// MARK: - BeatNet feature extraction (Coda)
//
// Wow-CaiCai/Coda 0.1.7 `BeatNetFeatureExtractor.swift`
// whole (adapted there from MeloX 8dc11423, GPL-3.0-only;
// see Resources/BeatNet/BeatNet.md for the model notice):
// 22050 Hz mono, 1411-sample Hann frame every 441 samples
// (50 fps), FFT 2048, 136 log-frequency bands (30 Hz -
// 17 kHz) as log10 magnitude + positive difference = the
// model's 272 features per frame, 1600 frames per 32 s
// window, plus the energy/loudness/band-ratio/novelty
// frames the scorer reads. Only the type names gain the
// Aloha prefix; the arithmetic is Coda's.


nonisolated struct AlohaBeatNetFeatures: Sendable {
    let values: [Float]
    let normalizedEnergy: [Float]
    let loudnessDecibels: [Float]
    let lowFrequencyRatios: [Float]
    let midFrequencyRatios: [Float]
    let highFrequencyRatios: [Float]
    let spectralNovelty: [Float]
}

nonisolated enum AlohaAlohaBeatNetFeatureExtractorError: Error {
    case unableToCreateFFT
}

nonisolated final class AlohaBeatNetFeatureExtractor {
    static let sampleRate = 22_050
    static let frameCount = 1_600
    static let featureCount = 272
    static let windowDuration: TimeInterval = 32

    private static let frameSize = 1_411
    private static let hopSize = 441
    private static let fftSize = 2_048
    private static let fftBinCount = fftSize / 2
    private static let bandCount = featureCount / 2

    private struct WeightedBin {
        let index: Int
        let weight: Float
    }

    /// One filter as a run of consecutive bins and their weights in
    /// `filterWeights`, so each band is a single dot product.
    private struct FilterSpan {
        let bin: Int
        let weight: Int
        let count: Int
    }

    private let fftSetup: FFTSetup
    private let window: [Float]
    private let filterSpans: [FilterSpan]
    private let filterWeights: [Float]
    /// Bands below 250 Hz, then up to 4 kHz; the rest are high. The centres
    /// rise with the band index, so each group is a run of bands.
    private let filterGroups: (low: Int, mid: Int)

    init() throws {
        let log2Size = vDSP_Length(log2(Float(Self.fftSize)))
        guard let fftSetup = vDSP_create_fftsetup(
            log2Size,
            FFTRadix(kFFTRadix2)
        ) else {
            throw AlohaAlohaBeatNetFeatureExtractorError.unableToCreateFFT
        }
        self.fftSetup = fftSetup
        window = vDSP.window(
            ofType: Float.self,
            usingSequence: .hanningDenormalized,
            count: Self.frameSize,
            isHalfWindow: false
        )
        let filterBank = Self.makeFilters()
        var spans: [FilterSpan] = []
        var weights: [Float] = []
        for filter in filterBank.filters {
            // Each filter covers consecutive bins (`makeFilters`).
            for (offset, bin) in filter.enumerated() where offset > 0 {
                precondition(bin.index == filter[offset - 1].index + 1)
            }
            spans.append(FilterSpan(bin: filter.first?.index ?? 0, weight: weights.count, count: filter.count))
            weights += filter.map(\.weight)
        }
        filterSpans = spans
        filterWeights = weights
        let centers = filterBank.centerFrequencies
        precondition(zip(centers, centers.dropFirst()).allSatisfy { $0 < $1 })
        let low = centers.filter { $0 < 250 }.count
        filterGroups = (low, centers.filter { $0 >= 250 && $0 < 4_000 }.count)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    func extract(from inputSamples: [Float]) -> AlohaBeatNetFeatures {
        let requiredSamples =
            Self.sampleRate * Int(Self.windowDuration)
        var samples = Array(inputSamples.prefix(requiredSamples))
        if samples.count < requiredSamples {
            samples.append(
                contentsOf: repeatElement(
                    0,
                    count: requiredSamples - samples.count
                )
            )
        }

        var featureValues = [Float](
            repeating: 0,
            count: Self.frameCount * Self.featureCount
        )
        var rawEnergy = [Float](
            repeating: 0,
            count: Self.frameCount
        )
        var lowFrequencyRatios = rawEnergy
        var midFrequencyRatios = rawEnergy
        var highFrequencyRatios = rawEnergy
        var rawSpectralFlux = rawEnergy
        var previousBands = [Float](
            repeating: 0,
            count: Self.bandCount
        )
        var fftInput = [Float](
            repeating: 0,
            count: Self.fftSize
        )
        var real = [Float](
            repeating: 0,
            count: Self.fftBinCount
        )
        var imaginary = [Float](
            repeating: 0,
            count: Self.fftBinCount
        )
        var magnitudes = [Float](
            repeating: 0,
            count: Self.fftBinCount
        )

        var bandMagnitudes = [Float](repeating: 0, count: Self.bandCount)
        var bandDeltas = [Float](repeating: 0, count: Self.bandCount)
        let bandCount = Self.bandCount
        let bandLength = vDSP_Length(bandCount)
        let lowBands = filterGroups.low
        let midBands = filterGroups.mid
        let highBands = bandCount - lowBands - midBands

        // Whole-frame vector operations: this runs 1,600 frames per 32-second
        // window, and per-sample Swift loops dominated the analysis.
        for frameIndex in 0..<Self.frameCount {
            let referenceSample = frameIndex * Self.hopSize
            let startSample =
                referenceSample - Self.frameSize / 2
            // The part of the frame that lies inside the samples; the rest
            // stays zero, as samples outside the window read as silence.
            let first = max(startSample, 0)
            let last = min(startSample + Self.frameSize, samples.count)
            var energy: Float = 0
            fftInput.withUnsafeMutableBufferPointer { input in
                vDSP_vclr(input.baseAddress!, 1, vDSP_Length(input.count))
                guard last > first else { return }
                let count = vDSP_Length(last - first)
                samples.withUnsafeBufferPointer { source in
                    window.withUnsafeBufferPointer { window in
                        vDSP_vmul(source.baseAddress! + first, 1,
                                  window.baseAddress! + (first - startSample), 1,
                                  input.baseAddress! + (first - startSample), 1, count)
                        vDSP_svesq(source.baseAddress! + first, 1, &energy, count)
                    }
                }
            }
            rawEnergy[frameIndex] =
                sqrt(energy / Float(Self.frameSize))

            transform(
                input: &fftInput,
                real: &real,
                imaginary: &imaginary,
                magnitudes: &magnitudes
            )

            let featureOffset =
                frameIndex * Self.featureCount
            var spectralFlux: Float = 0
            var lowMagnitude: Float = 0
            var midMagnitude: Float = 0
            var highMagnitude: Float = 0
            magnitudes.withUnsafeBufferPointer { magnitudes in
                filterWeights.withUnsafeBufferPointer { weights in
                    bandMagnitudes.withUnsafeMutableBufferPointer { bands in
                        filterSpans.withUnsafeBufferPointer { spans in
                            for band in 0..<bandCount {
                                let span = spans[band]
                                var value: Float = 0
                                if span.count > 0 {
                                    vDSP_dotpr(magnitudes.baseAddress! + span.bin, 1,
                                               weights.baseAddress! + span.weight, 1,
                                               &value, vDSP_Length(span.count))
                                }
                                bands[band] = value + 1
                            }
                        }
                    }
                }
            }
            featureValues.withUnsafeMutableBufferPointer { features in
                bandMagnitudes.withUnsafeMutableBufferPointer { bands in
                    bandDeltas.withUnsafeMutableBufferPointer { deltas in
                        previousBands.withUnsafeMutableBufferPointer { previous in
                            let logarithms = features.baseAddress! + featureOffset
                            let positive = logarithms + bandCount
                            var count = Int32(bandCount)
                            vvlog10f(logarithms, bands.baseAddress!, &count)
                            // max(log - previous, 0)
                            vDSP_vsub(previous.baseAddress!, 1, logarithms, 1,
                                      deltas.baseAddress!, 1, bandLength)
                            var zero: Float = 0
                            vDSP_vthres(deltas.baseAddress!, 1, &zero, positive, 1, bandLength)
                            vDSP_sve(positive, 1, &spectralFlux, bandLength)
                            previous.baseAddress!.update(from: logarithms, count: bandCount)
                            if lowBands > 0 {
                                vDSP_sve(logarithms, 1, &lowMagnitude, vDSP_Length(lowBands))
                            }
                            if midBands > 0 {
                                vDSP_sve(logarithms + lowBands, 1, &midMagnitude, vDSP_Length(midBands))
                            }
                            if highBands > 0 {
                                vDSP_sve(logarithms + lowBands + midBands, 1, &highMagnitude,
                                         vDSP_Length(highBands))
                            }
                        }
                    }
                }
            }

            let lowAverage =
                lowMagnitude
                    / Float(max(lowBands, 1))
            let midAverage =
                midMagnitude
                    / Float(max(midBands, 1))
            let highAverage =
                highMagnitude
                    / Float(max(highBands, 1))
            let spectralTotal = max(
                lowAverage + midAverage + highAverage,
                .leastNonzeroMagnitude
            )
            lowFrequencyRatios[frameIndex] =
                lowAverage / spectralTotal
            midFrequencyRatios[frameIndex] =
                midAverage / spectralTotal
            highFrequencyRatios[frameIndex] =
                highAverage / spectralTotal
            rawSpectralFlux[frameIndex] =
                frameIndex == 0
                ? 0
                : spectralFlux
        }

        let normalizedEnergy =
            Self.normalizeEnergy(rawEnergy)
        return AlohaBeatNetFeatures(
            values: featureValues,
            normalizedEnergy: normalizedEnergy,
            loudnessDecibels:
                rawEnergy.map(Self.decibels),
            lowFrequencyRatios:
                lowFrequencyRatios,
            midFrequencyRatios:
                midFrequencyRatios,
            highFrequencyRatios:
                highFrequencyRatios,
            spectralNovelty:
                Self.makeSpectralNovelty(
                    spectralFlux:
                        rawSpectralFlux,
                    normalizedEnergy:
                        normalizedEnergy
                )
        )
    }

    private func transform(
        input: inout [Float],
        real: inout [Float],
        imaginary: inout [Float],
        magnitudes: inout [Float]
    ) {
        let log2Size = vDSP_Length(log2(Float(Self.fftSize)))
        input.withUnsafeMutableBufferPointer { inputBuffer in
            real.withUnsafeMutableBufferPointer { realBuffer in
                imaginary.withUnsafeMutableBufferPointer {
                    imaginaryBuffer in
                    guard let inputBase = inputBuffer.baseAddress,
                          let realBase = realBuffer.baseAddress,
                          let imaginaryBase =
                              imaginaryBuffer.baseAddress else {
                        return
                    }
                    var split = DSPSplitComplex(
                        realp: realBase,
                        imagp: imaginaryBase
                    )
                    inputBase.withMemoryRebound(
                        to: DSPComplex.self,
                        capacity: Self.fftBinCount
                    ) { complexInput in
                        vDSP_ctoz(
                            complexInput,
                            2,
                            &split,
                            1,
                            vDSP_Length(Self.fftBinCount)
                        )
                    }
                    vDSP_fft_zrip(
                        fftSetup,
                        &split,
                        1,
                        log2Size,
                        FFTDirection(FFT_FORWARD)
                    )
                    vDSP_zvabs(
                        &split,
                        1,
                        &magnitudes,
                        1,
                        vDSP_Length(Self.fftBinCount)
                    )
                }
            }
        }

        var scale: Float = 0.5
        vDSP_vsmul(
            magnitudes,
            1,
            &scale,
            &magnitudes,
            1,
            vDSP_Length(magnitudes.count)
        )
        magnitudes[0] = abs(real[0]) * scale
    }

    private static func makeFilters() -> (
        filters: [[WeightedBin]],
        centerFrequencies: [Double]
    ) {
        let originalBinCount = 705
        let originalFFTSize = originalBinCount * 2
        let originalBinSpacing =
            Double(sampleRate) / Double(originalFFTSize)
        let left = Int(
            floor(log2(30.0 / 440.0) * 24)
        )
        let right = Int(
            ceil(log2(17_000.0 / 440.0) * 24)
        )
        let centerFrequencies = (left..<right)
            .map { exponent in
                440 * pow(
                    2,
                    Double(exponent) / 24
                )
            }
            .filter { $0 >= 30 && $0 <= 17_000 }
        var originalBins: [Int] = []
        for frequency in centerFrequencies {
            let bin = min(
                max(
                    Int(
                        (frequency / originalBinSpacing)
                            .rounded()
                    ),
                    1
                ),
                originalBinCount - 1
            )
            if originalBins.last != bin {
                originalBins.append(bin)
            }
        }

        let fftBinSpacing =
            Double(sampleRate) / Double(fftSize)
        var filters: [[WeightedBin]] = []
        var filterCenterFrequencies: [Double] = []
        for index in 0..<(originalBins.count - 2) {
            let originalStart = originalBins[index]
            let originalCenter = originalBins[index + 1]
            let originalStop = originalBins[index + 2]
            let start = Int(
                (
                    Double(originalStart)
                        * originalBinSpacing
                        / fftBinSpacing
                ).rounded()
            )
            let center = Int(
                (
                    Double(originalCenter)
                        * originalBinSpacing
                        / fftBinSpacing
                ).rounded()
            )
            let stop = Int(
                (
                    Double(originalStop)
                        * originalBinSpacing
                        / fftBinSpacing
                ).rounded()
            )
            var weights: [WeightedBin] = []
            for bin in start..<stop where bin < fftBinCount {
                let value: Float
                if bin < center {
                    value = Float(bin - start)
                        / Float(max(center - start, 1))
                } else {
                    value = Float(stop - bin)
                        / Float(max(stop - center, 1))
                }
                if value > 0 {
                    weights.append(
                        WeightedBin(
                            index: bin,
                            weight: value
                        )
                    )
                }
            }
            let weightSum = weights.reduce(0) {
                $0 + $1.weight
            }
            filters.append(
                weights.map {
                    WeightedBin(
                        index: $0.index,
                        weight: $0.weight
                            / max(weightSum, .leastNonzeroMagnitude)
                    )
                }
            )
            filterCenterFrequencies.append(
                Double(originalCenter)
                    * originalBinSpacing
            )
        }
        precondition(filters.count == bandCount)
        precondition(
            filterCenterFrequencies.count
                == bandCount
        )
        return (
            filters,
            filterCenterFrequencies
        )
    }

    private static func makeSpectralNovelty(
        spectralFlux: [Float],
        normalizedEnergy: [Float]
    ) -> [Float] {
        let normalizedFlux =
            normalizeEnergy(spectralFlux)
        let smoothedEnergy = movingAverage(
            normalizedEnergy,
            radius: 10
        )
        let comparisonOffset = 25
        let combined = normalizedFlux.indices.map {
            index in
            let previousIndex = max(
                index - comparisonOffset,
                0
            )
            let energyChange = abs(
                smoothedEnergy[index]
                    - smoothedEnergy[previousIndex]
            )
            return normalizedFlux[index] * 0.72
                + energyChange * 0.28
        }
        return normalizeEnergy(combined)
    }

    private static func movingAverage(
        _ values: [Float],
        radius: Int
    ) -> [Float] {
        guard !values.isEmpty else { return [] }
        var prefix = [Float](
            repeating: 0,
            count: values.count + 1
        )
        for index in values.indices {
            prefix[index + 1] =
                prefix[index] + values[index]
        }
        return values.indices.map { index in
            let lowerBound = max(index - radius, 0)
            let upperBound = min(
                index + radius + 1,
                values.count
            )
            return (
                prefix[upperBound]
                    - prefix[lowerBound]
            ) / Float(
                max(upperBound - lowerBound, 1)
            )
        }
    }

    private static func decibels(
        _ rootMeanSquare: Float
    ) -> Float {
        max(
            20
                * log10f(
                    max(
                        rootMeanSquare,
                        0.000_001
                    )
                ),
            -120
        )
    }

    private static func normalizeEnergy(
        _ values: [Float]
    ) -> [Float] {
        let sorted = values.sorted()
        guard let maximum = sorted.last, maximum > 0 else {
            return values
        }
        let highIndex = min(
            Int(Double(sorted.count - 1) * 0.9),
            sorted.count - 1
        )
        let reference = max(
            sorted[highIndex],
            maximum * 0.25,
            .leastNonzeroMagnitude
        )
        return values.map {
            min(max($0 / reference, 0), 1)
        }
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

/// Executes a plan's fade curve + tempo glide + EQ
/// bass-swap on the two players, 20 ms tick
/// (AutoMixDeckTransitionController.swift:303-388). Use
/// INSTEAD of the tap's fadeIn/fadeOut for a planned
/// transition: the kernel only knows unsmoothed
/// equal-power, while the plan's curve (equalPower
/// smoothstepped / smooth / linear,
/// AutoMixFadeEnvelope.swift:7-32) must be exact. The
/// incoming player must already be seeked to
/// `plan.incomingStartTime` and playing; call `start` at
/// the moment the overlap begins. On finish the incoming
/// player is left at `baseVolume` / rate 1 and the
/// outgoing at volume 0 for the tail to retire.
///
/// The EQ swap (AutoMixEqualizerEnvelope.swift:6-64) is
/// applied at progress 0 before the first tick and on
/// every tick, and reset on finish/cancel, exactly
/// Coda's apply/reset points
/// (AutoMixDeckTransitionController.swift:284,331,
/// 555-588,169,501) — through each song's tap processor
/// as offsets on the user's ten-band curve (see
/// AlohaAutoMixEqualizer.bandOffsets), since Aloha's
/// decks have no AVAudioUnitEQ of their own. A processor
/// is optional per side: without one that side simply
/// keeps its sound, as a deck whose EQ never attached
/// would.
@MainActor
final class AlohaAutoMixFadeRamp {
    private var task: Task<Void, Never>?

    /// One side's EQ swap state: the song's tap processor,
    /// the user's settings it started from, and the last
    /// settings the ramp itself applied (so a settings
    /// change mid-transition is adopted as the new base
    /// instead of being overwritten by the next tick, and
    /// restore never clobbers it).
    private struct EQSide {
        weak var processor: MusicSoundProcessor?
        var base: MusicSoundSettings
        var lastApplied: MusicSoundSettings?
    }
    private var outgoingEQ: EQSide?
    private var incomingEQ: EQSide?
    private weak var incomingPlayer: AVPlayer?

    var isRunning: Bool { task != nil }

    func start(plan: AlohaAutoMixPlan,
               outgoing: AVPlayer, incoming: AVPlayer,
               outgoingProcessor: MusicSoundProcessor? = nil,
               incomingProcessor: MusicSoundProcessor? = nil,
               baseVolume: Float = 1,
               onFinish: (@MainActor () -> Void)? = nil) {
        cancel()
        incomingPlayer = incoming
        let started = ContinuousClock.now
        let duration = max(plan.duration, 0.1)
        incoming.volume = 0
        incoming.rate = Float(plan.incomingStartPlaybackRate)
        outgoingEQ = outgoingProcessor.map {
            EQSide(processor: $0, base: $0.settings)
        }
        incomingEQ = incomingProcessor.map {
            EQSide(processor: $0, base: $0.settings)
        }
        applyEqualizer(progress: 0)
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let elapsed = started.duration(to: ContinuousClock.now)
                let seconds = Double(elapsed.components.seconds)
                    + Double(elapsed.components.attoseconds) / 1e18
                let progress = min(max(seconds / duration, 0), 1)
                let gains = AlohaAutoMixFade.gains(at: progress, curve: plan.fadeCurve)
                outgoing.volume = baseVolume * Float(gains.outgoing)
                incoming.volume = baseVolume * Float(gains.incoming)
                self?.applyEqualizer(progress: progress)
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
            // Spectral time-pitch is for the tempo match
            // only; left on, it phase-vocodes the whole
            // song (watery hiss). Back to default.
            incoming.currentItem?.audioTimePitchAlgorithm = .timeDomain
            outgoing.volume = 0
            self?.restoreEqualizers()
            self?.task = nil
            onFinish?()
        }
    }

    /// Stop and restore the incoming (kept) player to full
    /// volume / rate 1 — Coda's cancel gains [1,0] + rate
    /// (AutoMixDeckTransitionController.swift:148-176).
    /// Leaving them at transition values stranded the kept
    /// song quiet and off-tempo, and the next transition's
    /// first tick jumped it back (popping). The EQ swap
    /// is reset, as Coda's cancel resets its equalizers
    /// (AutoMixDeckTransitionController.swift:169): the
    /// incoming song keeps playing after a cancel and
    /// must not keep its -12 dB low band.
    func cancel() {
        let wasRunning = task != nil
        task?.cancel()
        task = nil
        if wasRunning, let incomingPlayer {
            incomingPlayer.volume = 1
            if incomingPlayer.rate != 0 { incomingPlayer.rate = 1 }
        }
        incomingPlayer?.currentItem?.audioTimePitchAlgorithm = .timeDomain
        restoreEqualizers()
    }

    private func applyEqualizer(progress: Double) {
        let adjustments = AlohaAutoMixEqualizer.adjustments(at: progress)
        apply(adjustments.outgoing, to: &outgoingEQ)
        apply(adjustments.incoming, to: &incomingEQ)
    }

    private func apply(_ gains: AlohaAutoMixEQGains, to side: inout EQSide?) {
        guard var current = side, let processor = current.processor else { return }
        if let lastApplied = current.lastApplied,
           processor.settings != lastApplied {
            // The user (or the sound controller) changed
            // settings mid-transition: that is the new base.
            current.base = processor.settings
        }
        var settings = current.base
        settings.equalizer = true
        // Offsets ride the user's curve only when their EQ
        // is on; an off EQ's stored curve must not suddenly
        // sound during the swap. Bands clamp to the curve's
        // +/-12 dB range, so a user band already at -12 dB
        // takes less than the full swap cut (Coda's
        // separate processor always takes it all).
        let baseBands = current.base.equalizer
            ? current.base.curve.bands
            : [Double](repeating: 0, count: MusicEqualizerDesign.bandCount)
        let offsets = AlohaAutoMixEqualizer.bandOffsets(gains)
        settings.curve = MusicEqualizerCurve(
            bands: zip(baseBands, offsets).map(+),
            preamp: current.base.equalizer ? current.base.curve.preamp : 0)
        processor.update(settings)
        current.lastApplied = settings
        side = current
    }

    private func restoreEqualizers() {
        for side in [outgoingEQ, incomingEQ] {
            guard let side, let processor = side.processor,
                  let lastApplied = side.lastApplied,
                  processor.settings == lastApplied else { continue }
            processor.update(side.base)
        }
        outgoingEQ = nil
        incomingEQ = nil
    }
}
