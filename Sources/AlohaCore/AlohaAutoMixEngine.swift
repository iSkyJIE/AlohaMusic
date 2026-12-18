// MARK: - AutoMix smart engine, pure core (Coda)
//
// Wow-CaiCai/Coda 0.1.7 (HEAD 1e8deb6) `Sources/Coda/Core/
// Player/AutoMix/`, rewritten to Aloha's structure, not copied
// file for file. What is ported, with its source:
//   - plan shape + planner math: AutoMixTransitionPlanner.swift
//     :11-20 (plan), :29-107 (makePlan/fallback), :109-242
//     (smartPlan), :244-302 (tempoRates), :304-356 (fixedPlan,
//     estimatedTailCutDuration)
//   - candidate scoring: AutoMixTransitionScorer.swift:15-271
//   - signal metrics: AutoMixTransitionSignalMetrics.swift
//     :11-146
//   - overlap penalty: AutoMixTransitionOverlapScorer.swift
//     :6-228
//   - fade curves: AutoMixFadeEnvelope.swift:6-33
//   - tempo envelope: AutoMixTempoEnvelope.swift:6-95
//   - analysis shape + 50 fps feature frames:
//     AutoMixAudioAnalyzer.swift:20-115; decode rate/hop/window
//     constants: BeatNetFeatureExtractor.swift:21-29
//     (22050 Hz, hop 441 = 50 fps, FFT 2048, 32 s window)
//   - BeatNet temporal decoder + full-track segment merge:
//     AutoMixAudioAnalyzer.swift:1026-1285, :448-614 (below);
//     the model + feature extraction live in AlohaUI
//     (`AlohaAutoMixPlanner.swift`), the compiled model in
//     Resources/BeatNet (CC BY 4.0, BeatNet.md beside it).
//   - equalizer bass-swap envelope:
//     AutoMixEqualizerEnvelope.swift:6-64 (below).
// The onset-envelope autocorrelation analysis further down
// is the fallback when the model cannot run (missing /
// load or prediction failure — the compiled model needs
// iOS 18 per its metadata, Aloha deploys to iOS 17); its
// confidence is a periodicity score, not the model's, and
// the same minimumAnalysisConfidence gate still decides
// smart vs fallback either way.
// Decoding (AVAssetReader) lives in AlohaUI
// (`AlohaAutoMixPlanner.swift`); everything here is pure and
// unit-tested on Linux.

import Foundation

// MARK: Configuration (AutoMixPreferences.swift:98-111)

public enum AlohaAutoMixModeKind: String, Sendable {
    case smart, fixed
}

public enum AlohaAutoMixFallbackKind: String, Sendable {
    case crossfade, shortCrossfade, normal
}

/// Coda `AutoMixFadeCurve` (AutoMixPreferences.swift:47-68).
public enum AlohaAutoMixCurve: String, CaseIterable, Sendable {
    case equalPower, smooth, linear
}

/// Coda `AutoMixConfiguration` (AutoMixPreferences.swift:
/// 98-111), the value snapshot the planner reads.
public struct AlohaAutoMixConfiguration: Equatable, Sendable {
    public var mode: AlohaAutoMixModeKind
    public var transitionBars: Int
    public var tailCutBars: Int
    public var fixedDuration: Double
    public var preloadLeadTime: Double
    public var fadeCurve: AlohaAutoMixCurve
    public var tempoMatchingEnabled: Bool
    public var maximumTempoAdjustmentPercent: Double
    public var skipsQuietOpening: Bool
    public var minimumAnalysisConfidence: Double
    public var analyzesStreamingTracks: Bool
    public var fallbackBehavior: AlohaAutoMixFallbackKind

    public init(mode: AlohaAutoMixModeKind = .smart,
                transitionBars: Int = 8,
                tailCutBars: Int = 4,
                fixedDuration: Double = 8,
                preloadLeadTime: Double = 90,
                fadeCurve: AlohaAutoMixCurve = .equalPower,
                tempoMatchingEnabled: Bool = true,
                maximumTempoAdjustmentPercent: Double = 5,
                skipsQuietOpening: Bool = true,
                minimumAnalysisConfidence: Double = 0.42,
                analyzesStreamingTracks: Bool = true,
                fallbackBehavior: AlohaAutoMixFallbackKind = .crossfade) {
        self.mode = mode
        self.transitionBars = transitionBars
        self.tailCutBars = tailCutBars
        self.fixedDuration = fixedDuration
        self.preloadLeadTime = preloadLeadTime
        self.fadeCurve = fadeCurve
        self.tempoMatchingEnabled = tempoMatchingEnabled
        self.maximumTempoAdjustmentPercent = maximumTempoAdjustmentPercent
        self.skipsQuietOpening = skipsQuietOpening
        self.minimumAnalysisConfidence = minimumAnalysisConfidence
        self.analyzesStreamingTracks = analyzesStreamingTracks
        self.fallbackBehavior = fallbackBehavior
    }
}

// MARK: Fade + tempo envelopes

public enum AlohaAutoMixFade {
    /// Coda `AutoMixFadeEnvelope.gains`
    /// (AutoMixFadeEnvelope.swift:7-32): equal-power and
    /// smooth both run through smoothstep first; linear does
    /// not. Aloha's tap kernel only does unsmoothed cos/sin
    /// (AlohaSoundC/MusicSound.c fade gains), so exact curves
    /// are applied by volume ramp in AlohaUI, not the tap.
    public static func gains(at rawProgress: Double,
                             curve: AlohaAutoMixCurve) -> (outgoing: Double, incoming: Double) {
        let progress = min(max(rawProgress, 0), 1)
        switch curve {
        case .equalPower:
            let smoothed = progress * progress * (3 - 2 * progress)
            return (cos(smoothed * .pi / 2), sin(smoothed * .pi / 2))
        case .smooth:
            let smoothed = progress * progress * (3 - 2 * progress)
            return (1 - smoothed, smoothed)
        case .linear:
            return (1 - progress, progress)
        }
    }
}

public enum AlohaAutoMixTempo {
    /// Coda `AutoMixTempoEnvelope.playbackRate`
    /// (AutoMixTempoEnvelope.swift:7-19).
    public static func playbackRate(at rawProgress: Double,
                                    startRate: Double, endRate: Double) -> Double {
        let progress = smoothstep(rawProgress)
        return max(startRate + (endRate - startRate) * progress, 0.01)
    }

    /// Coda `contentDuration` (AutoMixTempoEnvelope.swift:
    /// 21-44): song-time consumed by a wall-clock span whose
    /// rate glides startRate -> endRate.
    public static func contentDuration(wallClockDuration: Double,
                                       startRate: Double, endRate: Double,
                                       through rawProgress: Double = 1) -> Double {
        let duration = max(wallClockDuration, 0)
        let progress = clamped(rawProgress)
        let integral = pow(progress, 3) - pow(progress, 4) / 2
        return duration * (max(startRate, 0.01) * progress
            + (max(endRate, 0.01) - max(startRate, 0.01)) * integral)
    }

    /// Coda `progress(forContentDuration:...)`
    /// (AutoMixTempoEnvelope.swift:46-79), bisection inverse.
    public static func progress(forContentDuration contentDuration: Double,
                                wallClockDuration: Double,
                                startRate: Double, endRate: Double) -> Double {
        let elapsed = max(contentDuration, 0)
        let total = self.contentDuration(wallClockDuration: wallClockDuration,
                                         startRate: startRate, endRate: endRate)
        guard total > 0, elapsed < total else { return 1 }
        var lower = 0.0, upper = 1.0
        for _ in 0..<18 {
            let mid = (lower + upper) / 2
            if self.contentDuration(wallClockDuration: wallClockDuration,
                                    startRate: startRate, endRate: endRate,
                                    through: mid) < elapsed {
                lower = mid
            } else {
                upper = mid
            }
        }
        return (lower + upper) / 2
    }

    static func smoothstep(_ value: Double) -> Double {
        let v = clamped(value)
        return v * v * (3 - 2 * v)
    }

    static func clamped(_ value: Double) -> Double { min(max(value, 0), 1) }
}


// MARK: Equalizer bass-swap envelope

/// One deck's three-band transition EQ gains, dB (Coda
/// `AutoMixEqualizerEnvelope` adjustments tuple,
/// AutoMixEqualizerEnvelope.swift:6-19).
public struct AlohaAutoMixEQGains: Equatable, Sendable {
    public var low: Double
    public var mid: Double
    public var high: Double
    public init(low: Double = 0, mid: Double = 0, high: Double = 0) {
        self.low = low; self.mid = mid; self.high = high
    }
}

public enum AlohaAutoMixEqualizer {
    /// Coda `AutoMixEqualizerEnvelope.adjustments`
    /// (AutoMixEqualizerEnvelope.swift:6-64), value for
    /// value: the bass swap runs over progress 0.24-0.76
    /// (outgoing low 0 -> -12 dB, incoming -12 -> 0), the
    /// outgoing mid/high ease out over the second half
    /// (-3.5 / -1.5 dB), the incoming mid/high ease in over
    /// the first 0.48 (-2.5 / -1 dB).
    public static func adjustments(at rawProgress: Double)
        -> (outgoing: AlohaAutoMixEQGains, incoming: AlohaAutoMixEQGains) {
        let progress = min(max(rawProgress, 0), 1)
        let bassSwap = AlohaAutoMixTempo.smoothstep((progress - 0.24) / 0.52)
        let outgoingExit = AlohaAutoMixTempo.smoothstep((progress - 0.5) / 0.5)
        let incomingEntry = AlohaAutoMixTempo.smoothstep(progress / 0.48)
        return (
            outgoing: AlohaAutoMixEQGains(
                low: -12 * bassSwap,
                mid: -3.5 * outgoingExit,
                high: -1.5 * outgoingExit),
            incoming: AlohaAutoMixEQGains(
                low: -12 * (1 - bassSwap),
                mid: -2.5 * (1 - incomingEntry),
                high: -1 * (1 - incomingEntry)))
    }

    /// Coda's three parametric bands (120 / 1500 / 7000 Hz,
    /// bandwidth 1.4 octaves, AudioPlaybackDeck.swift:
    /// 282-289) expressed on Aloha's ten octave bands
    /// (MusicSound.swift `MusicEqualizerDesign.frequencies`,
    /// 31.25 Hz - 16 kHz): each Aloha band's offset is
    /// Coda's three-band response in dB at that band's
    /// centre, so the response matches Coda's at every
    /// Aloha centre (between centres it is the octave
    /// bells' own interpolation). The host-forced
    /// difference, stated: Aloha has no per-deck
    /// AVAudioUnitEQ — its tap kernel carries the user's
    /// ten-band EQ — so the swap rides that EQ as offsets
    /// on the user's curve instead of a separate processor.
    public static func bandOffsets(_ gains: AlohaAutoMixEQGains,
                                   sampleRate: Double = 48_000) -> [Double] {
        MusicEqualizerDesign.frequencies.map { frequency in
            parametricResponseDB(center: 120, gain: gains.low,
                                 bandwidth: 1.4, sampleRate: sampleRate,
                                 at: frequency)
                + parametricResponseDB(center: 1_500, gain: gains.mid,
                                       bandwidth: 1.4, sampleRate: sampleRate,
                                       at: frequency)
                + parametricResponseDB(center: 7_000, gain: gains.high,
                                       bandwidth: 1.4, sampleRate: sampleRate,
                                       at: frequency)
        }
    }

    /// RBJ peaking-filter magnitude response, dB, for a
    /// band of `gain` dB at `center` with `bandwidth`
    /// octaves (the AVAudioUnitEQ parametric band's own
    /// definition).
    static func parametricResponseDB(center: Double, gain: Double,
                                     bandwidth: Double, sampleRate: Double,
                                     at frequency: Double) -> Double {
        guard gain != 0, center > 0, frequency > 0, sampleRate > 0 else { return 0 }
        let omega = 2 * Double.pi * center / sampleRate
        let amplitude = pow(10, gain / 40)
        let alpha = sin(omega) * sinh(log(2.0) / 2 * bandwidth * omega / sin(omega))
        let b0 = 1 + alpha * amplitude, b1 = -2 * cos(omega), b2 = 1 - alpha * amplitude
        let a0 = 1 + alpha / amplitude, a1 = -2 * cos(omega), a2 = 1 - alpha / amplitude
        let theta = 2 * Double.pi * frequency / sampleRate
        // |b0 + b1 z^-1 + b2 z^-2|^2 / |a0 + a1 z^-1 + a2 z^-2|^2
        // with z^-1 = cos(theta) - i sin(theta).
        func magnitudeSquared(_ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            let real = c0 + c1 * cos(theta) + c2 * cos(2 * theta)
            let imaginary = -(c1 * sin(theta) + c2 * sin(2 * theta))
            return real * real + imaginary * imaginary
        }
        let ratio = magnitudeSquared(b0, b1, b2) / magnitudeSquared(a0, a1, a2)
        return 10 * log10(max(ratio, .leastNonzeroMagnitude))
    }
}

// MARK: Track analysis (AutoMixAudioAnalyzer.swift:20-115)

public struct AlohaAutoMixSpectralProfile: Equatable, Sendable {
    public var low: Float
    public var mid: Float
    public var high: Float
    public init(low: Float = 0, mid: Float = 0, high: Float = 0) {
        self.low = low; self.mid = mid; self.high = high
    }
}

/// One song's analysis: beat grid + 50 fps feature frames.
/// Coda's model activations / feature statistics fields
/// (AutoMixAudioAnalyzer.swift:31-36) are omitted: nothing
/// in the planner/scorer reads them.
public struct AlohaAutoMixTrackAnalysis: Sendable {
    public var bpm: Double
    public var confidence: Double
    public var beats: [Double]
    public var downbeats: [Double]
    public var regionStart: Double
    public var normalizedEnergy: [Float]
    public var loudnessDecibels: [Float]
    public var lowFrequencyRatios: [Float]
    public var midFrequencyRatios: [Float]
    public var highFrequencyRatios: [Float]
    public var spectralNovelty: [Float]

    public init(bpm: Double, confidence: Double, beats: [Double],
                downbeats: [Double] = [], regionStart: Double = 0,
                normalizedEnergy: [Float] = [], loudnessDecibels: [Float] = [],
                lowFrequencyRatios: [Float] = [], midFrequencyRatios: [Float] = [],
                highFrequencyRatios: [Float] = [], spectralNovelty: [Float] = []) {
        self.bpm = bpm
        self.confidence = confidence
        self.beats = beats
        self.downbeats = downbeats
        self.regionStart = regionStart
        self.normalizedEnergy = normalizedEnergy
        self.loudnessDecibels = loudnessDecibels
        self.lowFrequencyRatios = lowFrequencyRatios
        self.midFrequencyRatios = midFrequencyRatios
        self.highFrequencyRatios = highFrequencyRatios
        self.spectralNovelty = spectralNovelty
    }

    /// Frame lookup at 50 fps (AutoMixAudioAnalyzer.swift:
    /// 98-115).
    func value(in values: [Float], at absoluteTime: Double, fallback: Float = 0) -> Float {
        let frame = Int(((absoluteTime - regionStart) * 50).rounded())
        return values.indices.contains(frame) ? values[frame] : fallback
    }

    public func energy(at time: Double) -> Float { value(in: normalizedEnergy, at: time) }
    public func loudness(at time: Double) -> Float {
        value(in: loudnessDecibels, at: time, fallback: -120)
    }
    public func novelty(at time: Double) -> Float { value(in: spectralNovelty, at: time) }
    public func spectralProfile(at time: Double) -> AlohaAutoMixSpectralProfile {
        AlohaAutoMixSpectralProfile(low: value(in: lowFrequencyRatios, at: time),
                                    mid: value(in: midFrequencyRatios, at: time),
                                    high: value(in: highFrequencyRatios, at: time))
    }

    /// First frame whose energy reaches 20% of the track's
    /// normalized scale — the quiet-opening end the scorer's
    /// penalty (AutoMixTransitionScorer.swift:214-228) pushes
    /// the incoming start past. Exposed for reporting/tests.
    public var firstSoundTime: Double? {
        guard let index = normalizedEnergy.firstIndex(where: { $0 >= 0.2 }) else { return nil }
        return regionStart + Double(index) / 50
    }
}

public struct AlohaAutoMixPairAnalysis: Sendable {
    public var outgoing: AlohaAutoMixTrackAnalysis
    public var incoming: AlohaAutoMixTrackAnalysis
    public init(outgoing: AlohaAutoMixTrackAnalysis, incoming: AlohaAutoMixTrackAnalysis) {
        self.outgoing = outgoing
        self.incoming = incoming
    }
}

// MARK: Onset feature extraction + beat tracking (fallback)
//
// The fallback when the BeatNet model cannot run. Frame
// constants follow BeatNetFeatureExtractor.swift:21-29
// (22050 Hz mono, hop 441 = 50 fps, FFT 2048). The mel
// features + BeatNet activations are replaced by band ratios
// + spectral flux, and the temporal decoder
// (AutoMixAudioAnalyzer.swift:1026+) by onset autocorrelation.

public enum AlohaAutoMixFeatureExtractor {
    public static let sampleRate = 22_050
    public static let hopSize = 441
    public static let fftSize = 2_048
    public static let framesPerSecond = 50.0
    /// Coda analyzes in 32 s windows
    /// (BeatNetFeatureExtractor.swift:24); the AlohaUI
    /// decoder feeds whole tracks in windows of this size.
    public static let windowDuration = 32.0

    /// Analyze mono Float samples at `sampleRate`. Returns
    /// nil when there is too little audio to judge (< 4 s).
    public static func analyze(samples: [Float]) -> AlohaAutoMixTrackAnalysis? {
        let duration = Double(samples.count) / Double(sampleRate)
        guard duration >= 4 else { return nil }
        let frameCount = max(Int(duration * framesPerSecond), 1)
        var energy = [Float](repeating: 0, count: frameCount)
        var loudness = [Float](repeating: -120, count: frameCount)
        var low = energy, mid = energy, high = energy, novelty = energy
        var previousMagnitudes: [Float]?
        var flux = [Float](repeating: 0, count: frameCount)

        for frame in 0..<frameCount {
            let center = frame * hopSize
            // RMS over the hop segment.
            var sumSquares = 0.0
            let segStart = min(center, samples.count)
            let segEnd = min(center + hopSize, samples.count)
            if segEnd > segStart {
                for i in segStart..<segEnd { sumSquares += Double(samples[i]) * Double(samples[i]) }
                let rms = sqrt(sumSquares / Double(segEnd - segStart))
                energy[frame] = Float(rms)
                loudness[frame] = rms > 0 ? Float(max(20 * log10(rms), -120)) : -120
            }
            // Hann-windowed FFT centered on the frame.
            var real = [Double](repeating: 0, count: fftSize)
            var imag = [Double](repeating: 0, count: fftSize)
            let start = center - fftSize / 2
            for i in 0..<fftSize {
                let index = start + i
                guard samples.indices.contains(index) else { continue }
                let window = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(fftSize - 1))
                real[i] = Double(samples[index]) * window
            }
            fft(&real, &imag)
            let bins = fftSize / 2
            var magnitudes = [Float](repeating: 0, count: bins)
            var lowSum = 0.0, midSum = 0.0, highSum = 0.0
            let binHz = Double(sampleRate) / Double(fftSize)
            for bin in 0..<bins {
                let magnitude = sqrt(real[bin] * real[bin] + imag[bin] * imag[bin])
                magnitudes[bin] = Float(magnitude)
                let hz = Double(bin) * binHz
                if hz < 250 { lowSum += magnitude }
                else if hz < 4_000 { midSum += magnitude }
                else { highSum += magnitude }
            }
            let total = lowSum + midSum + highSum
            if total > 0 {
                low[frame] = Float(lowSum / total)
                mid[frame] = Float(midSum / total)
                high[frame] = Float(highSum / total)
            }
            if let previous = previousMagnitudes {
                var positive = 0.0
                for bin in 0..<bins {
                    let delta = Double(magnitudes[bin] - previous[bin])
                    if delta > 0 { positive += delta }
                }
                flux[frame] = Float(positive)
            }
            previousMagnitudes = magnitudes
        }

        // Normalize energy by its 95th percentile so the
        // scorer's absolute thresholds (0.2 / 0.12,
        // AutoMixTransitionScorer.swift:214-238) mean the
        // same as on Coda's normalized energy.
        let scale = percentile(energy, 0.95)
        if scale > 0 {
            energy = energy.map { min($0 / scale, 1) }
        }
        let fluxScale = percentile(flux, 0.95)
        if fluxScale > 0 {
            novelty = flux.map { min($0 / fluxScale, 1) }
        }

        let onset = onsetEnvelope(flux: novelty, energy: energy)
        let tempo = estimateTempo(onset: onset)
        let beats = beatGrid(onset: onset, periodFrames: tempo.periodFrames,
                             duration: duration)
        let downbeats = downbeatGrid(beats: beats, novelty: novelty, energy: energy)
        return AlohaAutoMixTrackAnalysis(
            bpm: tempo.bpm, confidence: tempo.confidence,
            beats: beats, downbeats: downbeats,
            normalizedEnergy: energy, loudnessDecibels: loudness,
            lowFrequencyRatios: low, midFrequencyRatios: mid,
            highFrequencyRatios: high, spectralNovelty: novelty)
    }

    /// Onset strength per frame: spectral flux plus energy
    /// rise, lightly smoothed.
    static func onsetEnvelope(flux: [Float], energy: [Float]) -> [Double] {
        var onset = [Double](repeating: 0, count: flux.count)
        for i in flux.indices {
            let rise = i > 0 ? max(Double(energy[i] - energy[i - 1]), 0) : 0
            onset[i] = Double(flux[i]) + rise
        }
        // 3-frame smoothing so one-frame jitter still aligns.
        return onset.indices.map { i in
            let lo = max(i - 1, 0), hi = min(i + 1, onset.count - 1)
            return (onset[lo] + onset[i] * 2 + onset[hi]) / 4
        }
    }

    struct TempoEstimate { var bpm: Double; var periodFrames: Double; var confidence: Double }

    /// Autocorrelation tempo over 40-200 BPM (period 15-75
    /// frames at 50 fps) with a log-tempo prior around
    /// 120 BPM; confidence is the normalized autocorrelation
    /// peak plus how much
    /// onset mass the chosen grid explains.
    static func estimateTempo(onset: [Double]) -> TempoEstimate {
        let mean = onset.reduce(0, +) / Double(max(onset.count, 1))
        let centered = onset.map { $0 - mean }
        var scores: [(lag: Int, score: Double, raw: Double)] = []
        for lag in 15...75 {
            guard onset.count > lag * 2 else { break }
            var sum = 0.0
            for i in 0..<(onset.count - lag) { sum += centered[i] * centered[i + lag] }
            let normalized = sum / Double(onset.count - lag)
            let bpm = framesPerSecond * 60 / Double(lag)
            // Prior: one octave from 120 BPM costs ~35%.
            let prior = exp(-0.9 * pow(log2(bpm / 120), 2))
            scores.append((lag, normalized * prior, normalized))
        }
        guard let best = scores.max(by: { $0.score < $1.score }), best.score > 0 else {
            return TempoEstimate(bpm: 120, periodFrames: 25, confidence: 0)
        }
        // Parabolic refinement around the peak lag.
        var period = Double(best.lag)
        if let index = scores.firstIndex(where: { $0.lag == best.lag }),
           index > 0, index < scores.count - 1 {
            let a = scores[index - 1].score, b = scores[index].score, c = scores[index + 1].score
            let denominator = a - 2 * b + c
            if denominator != 0 {
                period += min(max(0.5 * (a - c) / denominator, -0.5), 0.5)
            }
        }
        // Normalized autocorrelation at the peak: near 1 for
        // a strict grid, near 0 for aperiodic audio. (A
        // peak/median ratio is useless here — the median lag
        // score sits at ~0 for both.)
        let variance = centered.reduce(0) { $0 + $1 * $1 } / Double(max(centered.count, 1))
        let rho = variance > 0 ? best.raw / variance : 0
        // Grid coverage: onset mass on the best-phase grid vs
        // everywhere.
        let phase = bestPhase(onset: onset, periodFrames: period)
        var onGrid = 0.0, total = 0.0
        for i in onset.indices {
            total += max(onset[i], 0)
            let position = (Double(i) - phase).truncatingRemainder(dividingBy: period)
            if min(abs(position), period - abs(position)) <= 1.5 { onGrid += max(onset[i], 0) }
        }
        let coverage = total > 0 ? onGrid / total : 0
        // Subtract the coverage a random grid gets for free
        // (±1.5 frames of every period).
        let randomCoverage = min(3 / period, 1)
        let adjustedCoverage = max((coverage - randomCoverage)
            / max(1 - randomCoverage, 0.01), 0)
        let confidence = min(max(
            0.6 * min(max((rho - 0.04) / 0.3, 0), 1)
                + 0.4 * min(adjustedCoverage * 1.8, 1), 0), 1)
        return TempoEstimate(bpm: framesPerSecond * 60 / period,
                             periodFrames: period, confidence: confidence)
    }

    /// Phase (frame offset) maximizing onset sum on the grid.
    static func bestPhase(onset: [Double], periodFrames: Double) -> Double {
        var bestPhase = 0.0, bestScore = -Double.infinity
        let steps = max(Int(periodFrames.rounded()), 1)
        for step in 0..<steps {
            let phase = Double(step)
            var score = 0.0
            var position = phase
            while position < Double(onset.count) {
                let index = Int(position.rounded())
                if onset.indices.contains(index) { score += onset[index] }
                position += periodFrames
            }
            if score > bestScore { bestScore = score; bestPhase = phase }
        }
        return bestPhase
    }

    static func beatGrid(onset: [Double], periodFrames: Double, duration: Double) -> [Double] {
        guard periodFrames > 0 else { return [] }
        let phase = bestPhase(onset: onset, periodFrames: periodFrames)
        var beats: [Double] = []
        var position = phase
        // Extend back to the start so early beats exist.
        while position - periodFrames >= 0 { position -= periodFrames }
        while position / framesPerSecond < duration {
            beats.append(position / framesPerSecond)
            position += periodFrames
        }
        return beats
    }

    /// Every fourth beat, offset chosen by accent (novelty +
    /// energy) — the fallback's downbeat stand-in for
    /// BeatNet's downbeat activations.
    static func downbeatGrid(beats: [Double], novelty: [Float], energy: [Float]) -> [Double] {
        guard beats.count >= 4 else { return beats.first.map { [$0] } ?? [] }
        var bestOffset = 0, bestScore = -Double.infinity
        for offset in 0..<4 {
            var score = 0.0
            for index in stride(from: offset, to: beats.count, by: 4) {
                let frame = Int((beats[index] * framesPerSecond).rounded())
                if novelty.indices.contains(frame) { score += Double(novelty[frame]) }
                if energy.indices.contains(frame) { score += Double(energy[frame]) * 0.5 }
            }
            if score > bestScore { bestScore = score; bestOffset = offset }
        }
        return stride(from: bestOffset, to: beats.count, by: 4).map { beats[$0] }
    }

    static func percentile(_ values: [Float], _ fraction: Double) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let index = min(max(Int(Double(sorted.count - 1) * fraction), 0), sorted.count - 1)
        return sorted[index]
    }

    /// Iterative radix-2 FFT (size is a power of two).
    static func fft(_ real: inout [Double], _ imag: inout [Double]) {
        let n = real.count
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j {
                real.swapAt(i, j)
                imag.swapAt(i, j)
            }
        }
        var length = 2
        while length <= n {
            let angle = -2 * Double.pi / Double(length)
            let wReal = cos(angle), wImag = sin(angle)
            for start in stride(from: 0, to: n, by: length) {
                var curReal = 1.0, curImag = 0.0
                for k in 0..<(length / 2) {
                    let even = start + k, odd = start + k + length / 2
                    let oddReal = real[odd] * curReal - imag[odd] * curImag
                    let oddImag = real[odd] * curImag + imag[odd] * curReal
                    real[odd] = real[even] - oddReal
                    imag[odd] = imag[even] - oddImag
                    real[even] += oddReal
                    imag[even] += oddImag
                    let nextReal = curReal * wReal - curImag * wImag
                    curImag = curReal * wImag + curImag * wReal
                    curReal = nextReal
                }
            }
            length <<= 1
        }
    }
}

// MARK: Plan + planner (AutoMixTransitionPlanner.swift)

public enum AlohaAutoMixPlanKind: String, Sendable {
    case smart, fixed, fallback
}

/// Coda `AutoMixTransitionPlan`
/// (AutoMixTransitionPlanner.swift:11-20).
public struct AlohaAutoMixPlan: Equatable, Sendable {
    public var kind: AlohaAutoMixPlanKind
    /// Song-time in the outgoing track where the overlap
    /// starts.
    public var outgoingStartTime: Double
    /// Wall-clock overlap length.
    public var duration: Double
    /// Song-time in the incoming track to start from
    /// (quiet-opening skip lands here).
    public var incomingStartTime: Double
    public var outgoingEndPlaybackRate: Double
    public var incomingStartPlaybackRate: Double
    public var fadeCurve: AlohaAutoMixCurve
    public var confidence: Double?

    public init(kind: AlohaAutoMixPlanKind, outgoingStartTime: Double,
                duration: Double, incomingStartTime: Double,
                outgoingEndPlaybackRate: Double = 1,
                incomingStartPlaybackRate: Double = 1,
                fadeCurve: AlohaAutoMixCurve, confidence: Double? = nil) {
        self.kind = kind
        self.outgoingStartTime = outgoingStartTime
        self.duration = duration
        self.incomingStartTime = incomingStartTime
        self.outgoingEndPlaybackRate = outgoingEndPlaybackRate
        self.incomingStartPlaybackRate = incomingStartPlaybackRate
        self.fadeCurve = fadeCurve
        self.confidence = confidence
    }

    /// Aliases in the integration vocabulary.
    public var overlapSeconds: Double { duration }
    public var nextStartOffset: Double { incomingStartTime }
    public var rate: Double { incomingStartPlaybackRate }
    public var curve: AlohaAutoMixCurve { fadeCurve }
}

public enum AlohaAutoMixEngine {
    /// Coda `AutoMixTransitionPlanner.makePlan`
    /// (AutoMixTransitionPlanner.swift:29-107): fixed mode,
    /// else smart when analysis clears the confidence gate,
    /// else the configured fallback (nil = ordinary cut).
    public static func makePlan(configuration: AlohaAutoMixConfiguration,
                                outgoingDuration: Double,
                                incomingDuration: Double,
                                analysis: AlohaAutoMixPairAnalysis?) -> AlohaAutoMixPlan? {
        let outgoingDuration = max(outgoingDuration, 0)
        let incomingDuration = max(incomingDuration, 0)
        guard outgoingDuration > 1, incomingDuration > 1 else { return nil }

        if configuration.mode == .fixed {
            return fixedPlan(kind: .fixed, duration: configuration.fixedDuration,
                             outgoingDuration: outgoingDuration,
                             incomingDuration: incomingDuration,
                             fadeCurve: configuration.fadeCurve)
        }
        if let analysis,
           let smart = smartPlan(configuration: configuration,
                                 outgoingDuration: outgoingDuration,
                                 incomingDuration: incomingDuration,
                                 analysis: analysis) {
            return smart
        }
        switch configuration.fallbackBehavior {
        case .crossfade:
            return fixedPlan(kind: .fallback, duration: configuration.fixedDuration,
                             outgoingDuration: outgoingDuration,
                             incomingDuration: incomingDuration,
                             fadeCurve: configuration.fadeCurve,
                             outgoingEndOffset: estimatedTailCutDuration(
                                bars: configuration.tailCutBars))
        case .shortCrossfade:
            return fixedPlan(kind: .fallback, duration: 3,
                             outgoingDuration: outgoingDuration,
                             incomingDuration: incomingDuration,
                             fadeCurve: configuration.fadeCurve,
                             outgoingEndOffset: estimatedTailCutDuration(
                                bars: configuration.tailCutBars))
        case .normal:
            return nil
        }
    }

    /// AutoMixTransitionPlanner.swift:109-242.
    static func smartPlan(configuration: AlohaAutoMixConfiguration,
                          outgoingDuration: Double, incomingDuration: Double,
                          analysis: AlohaAutoMixPairAnalysis) -> AlohaAutoMixPlan? {
        let confidence = min(analysis.outgoing.confidence, analysis.incoming.confidence)
        guard confidence >= configuration.minimumAnalysisConfidence,
              analysis.outgoing.bpm.isFinite, analysis.incoming.bpm.isFinite,
              analysis.outgoing.bpm > 0, analysis.incoming.bpm > 0,
              !analysis.outgoing.beats.isEmpty, !analysis.incoming.beats.isEmpty
        else { return nil }

        let rates = tempoRates(outgoingBPM: analysis.outgoing.bpm,
                               incomingBPM: analysis.incoming.bpm,
                               configuration: configuration)
        let outgoingSecondsPerBeat = 60 / analysis.outgoing.bpm
        let incomingSecondsPerBeat = 60 / rates.alignedIncomingBPM
        let secondsPerBar = outgoingSecondsPerBeat * 4
        let desiredOutgoingEnd = min(
            max(outgoingDuration - Double(configuration.tailCutBars) * secondsPerBar, 1),
            outgoingDuration)
        let requestedDuration = Double(configuration.transitionBars * 4)
            * (outgoingSecondsPerBeat + incomingSecondsPerBeat) / 2
        let averageOutgoingRate = (1 + rates.outgoingEnd) / 2
        let averageIncomingRate = (rates.incomingStart + 1) / 2
        let maximumDuration = min(
            max((desiredOutgoingEnd - 0.5) / max(averageOutgoingRate, 0.01), 0),
            max((incomingDuration - 0.5) / max(averageIncomingRate, 0.01), 0),
            32)
        let transitionDuration = min(max(requestedDuration, 3), maximumDuration)
        guard transitionDuration >= 1 else { return nil }

        guard let candidate = AlohaAutoMixScorer.bestCandidate(
            outgoing: analysis.outgoing, incoming: analysis.incoming,
            outgoingDuration: outgoingDuration, incomingDuration: incomingDuration,
            desiredOutgoingEnd: desiredOutgoingEnd,
            transitionDuration: transitionDuration,
            outgoingEndRate: rates.outgoingEnd,
            incomingStartRate: rates.incomingStart,
            skipsQuietOpening: configuration.skipsQuietOpening)
        else { return nil }

        return AlohaAutoMixPlan(
            kind: .smart,
            outgoingStartTime: candidate.outgoingStartTime,
            duration: transitionDuration,
            incomingStartTime: candidate.incomingStartTime,
            outgoingEndPlaybackRate: rates.outgoingEnd,
            incomingStartPlaybackRate: rates.incomingStart,
            fadeCurve: configuration.fadeCurve,
            confidence: confidence)
    }

    struct TempoRates {
        var alignedIncomingBPM: Double
        var outgoingEnd: Double
        var incomingStart: Double
    }

    /// AutoMixTransitionPlanner.swift:244-302: half/double
    /// time alignment; no adjustment at all when the needed
    /// change exceeds the user's maximum percent.
    static func tempoRates(outgoingBPM: Double, incomingBPM: Double,
                           configuration: AlohaAutoMixConfiguration) -> TempoRates {
        let aligned = [incomingBPM / 2, incomingBPM, incomingBPM * 2]
            .min { abs($0 - outgoingBPM) < abs($1 - outgoingBPM) } ?? incomingBPM
        guard configuration.tempoMatchingEnabled else {
            return TempoRates(alignedIncomingBPM: aligned, outgoingEnd: 1, incomingStart: 1)
        }
        let incomingStartRate = outgoingBPM / aligned
        guard abs(incomingStartRate - 1) * 100
                <= configuration.maximumTempoAdjustmentPercent else {
            return TempoRates(alignedIncomingBPM: aligned, outgoingEnd: 1, incomingStart: 1)
        }
        return TempoRates(
            alignedIncomingBPM: aligned,
            outgoingEnd: min(max(aligned / outgoingBPM, 0.92), 1.08),
            incomingStart: min(max(incomingStartRate, 0.92), 1.08))
    }

    /// AutoMixTransitionPlanner.swift:304-347.
    static func fixedPlan(kind: AlohaAutoMixPlanKind, duration requested: Double,
                          outgoingDuration: Double, incomingDuration: Double,
                          fadeCurve: AlohaAutoMixCurve,
                          outgoingEndOffset: Double = 0) -> AlohaAutoMixPlan? {
        let outgoingEndTime = min(
            max(outgoingDuration - max(outgoingEndOffset, 0), 1), outgoingDuration)
        let duration = min(max(requested, 1), outgoingEndTime,
                           max(incomingDuration - 1, 1))
        guard duration >= 1 else { return nil }
        return AlohaAutoMixPlan(
            kind: kind,
            outgoingStartTime: max(outgoingEndTime - duration, 0),
            duration: duration, incomingStartTime: 0,
            fadeCurve: fadeCurve, confidence: nil)
    }

    /// AutoMixTransitionPlanner.swift:349-355 (0.5 s/beat
    /// estimate when there is no analysis).
    static func estimatedTailCutDuration(bars: Int) -> Double {
        Double(max(bars, 0)) * 4 * 0.5
    }
}

// MARK: Signal metrics (AutoMixTransitionSignalMetrics.swift)

struct AlohaAutoMixBeatCandidate: Sendable {
    var time: Double
    var index: Int
}

enum AlohaAutoMixMetrics {
    /// :12-45.
    static func boundaryStrength(at time: Double,
                                 analysis: AlohaAutoMixTrackAnalysis) -> Double {
        let novelty = stride(from: -0.8, through: 0.8, by: 0.1)
            .map { Double(analysis.novelty(at: max(time + $0, 0))) }.max() ?? 0
        let before = Double(meanEnergy(from: max(time - 1.5, 0), duration: 1.5, analysis: analysis))
        let after = Double(meanEnergy(from: time, duration: 1.5, analysis: analysis))
        return min(novelty * 0.75 + abs(after - before) * 0.25, 1)
    }

    /// :47-67.
    static func outgoingContourPenalty(at time: Double,
                                       analysis: AlohaAutoMixTrackAnalysis) -> Double {
        let before = Double(meanEnergy(from: max(time - 2, 0), duration: 2, analysis: analysis))
        let after = Double(meanEnergy(from: time, duration: 2, analysis: analysis))
        return min(max(after - before, 0), 1)
    }

    /// :69-89.
    static func incomingContourPenalty(at time: Double,
                                       analysis: AlohaAutoMixTrackAnalysis) -> Double {
        let opening = Double(meanEnergy(from: time, duration: 1.5, analysis: analysis))
        let following = Double(meanEnergy(from: time + 2, duration: 1.5, analysis: analysis))
        return min(max(opening - following, 0), 1)
    }

    /// :91-100 (16-beat phrase).
    static func phrasePenalty(beatIndex: Int) -> Double {
        let remainder = beatIndex % 16
        return Double(min(remainder, 16 - remainder)) / 8
    }

    /// :102-122.
    static func meanEnergy(from startTime: Double, duration: Double,
                           analysis: AlohaAutoMixTrackAnalysis) -> Float {
        let sampleCount = max(Int((duration / 0.1).rounded()), 1)
        let values = (0...sampleCount).map {
            analysis.energy(at: startTime + Double($0) * duration / Double(sampleCount))
        }
        return values.reduce(0, +) / Float(max(values.count, 1))
    }

    /// :124-146 (beats + downbeats merged, 0.08 s dedupe).
    static func beatCandidates(in analysis: AlohaAutoMixTrackAnalysis) -> [AlohaAutoMixBeatCandidate] {
        let sorted = (analysis.beats + analysis.downbeats).filter(\.isFinite).sorted()
        let boundaries = sorted.reduce(into: [Double]()) { result, time in
            guard let previous = result.last, abs(time - previous) < 0.08 else {
                result.append(time)
                return
            }
        }
        return boundaries.enumerated().map {
            AlohaAutoMixBeatCandidate(time: $0.element, index: $0.offset)
        }
    }
}

// MARK: Overlap penalty (AutoMixTransitionOverlapScorer.swift)

enum AlohaAutoMixOverlap {
    /// :7-175, same weights.
    static func penalty(outgoingStart: Double, incomingStart: Double,
                        transitionDuration: Double,
                        outgoingEndRate: Double, incomingStartRate: Double,
                        outgoing: AlohaAutoMixTrackAnalysis,
                        incoming: AlohaAutoMixTrackAnalysis) -> Double {
        let sampleCount = 16
        var continuity = 0.0, lowCrowding = 0.0, midCrowding = 0.0
        var spectralMismatch = 0.0, loudnessMismatch = 0.0
        let outgoingReference = Double(AlohaAutoMixMetrics.meanEnergy(
            from: outgoingStart, duration: 1, analysis: outgoing))
        let incomingEndTime = incomingStart + AlohaAutoMixTempo.contentDuration(
            wallClockDuration: transitionDuration, startRate: incomingStartRate, endRate: 1)
        let incomingReference = Double(AlohaAutoMixMetrics.meanEnergy(
            from: max(incomingEndTime - 1, incomingStart), duration: 1, analysis: incoming))

        for sampleIndex in 0...sampleCount {
            let progress = Double(sampleIndex) / Double(sampleCount)
            let outgoingTime = outgoingStart + AlohaAutoMixTempo.contentDuration(
                wallClockDuration: transitionDuration, startRate: 1,
                endRate: outgoingEndRate, through: progress)
            let incomingTime = incomingStart + AlohaAutoMixTempo.contentDuration(
                wallClockDuration: transitionDuration, startRate: incomingStartRate,
                endRate: 1, through: progress)
            let gains = AlohaAutoMixFade.gains(at: progress, curve: .equalPower)
            let outgoingEnergy = Double(outgoing.energy(at: outgoingTime))
            let incomingEnergy = Double(incoming.energy(at: incomingTime))
            let combined = outgoingEnergy * gains.outgoing + incomingEnergy * gains.incoming
            let expected = outgoingReference + (incomingReference - outgoingReference) * progress
            continuity += min(abs(combined - expected), 1)

            let outgoingProfile = outgoing.spectralProfile(at: outgoingTime)
            let incomingProfile = incoming.spectralProfile(at: incomingTime)
            let overlapGain = min(gains.outgoing, gains.incoming)
            lowCrowding += min(Double(outgoingProfile.low) * gains.outgoing,
                               Double(incomingProfile.low) * gains.incoming)
            let outgoingMid = max(Double(outgoingProfile.mid) - 0.3, 0) * outgoingEnergy
            let incomingMid = max(Double(incomingProfile.mid) - 0.3, 0) * incomingEnergy
            midCrowding += min(outgoingMid * gains.outgoing, incomingMid * gains.incoming)
            spectralMismatch += spectralDifference(outgoingProfile, incomingProfile) * overlapGain
            loudnessMismatch += loudnessDifference(outgoing: outgoing, outgoingTime: outgoingTime,
                                                   incoming: incoming, incomingTime: incomingTime)
                * overlapGain
        }
        let divisor = Double(sampleCount + 1)
        return min(continuity / divisor * 0.36
            + lowCrowding / divisor * 0.22
            + midCrowding / divisor * 0.17
            + spectralMismatch / divisor * 0.1
            + loudnessMismatch / divisor * 0.15, 1)
    }

    /// :177-195.
    static func spectralDifference(_ a: AlohaAutoMixSpectralProfile,
                                   _ b: AlohaAutoMixSpectralProfile) -> Double {
        abs(Double(a.low) - Double(b.low))
            + abs(Double(a.mid) - Double(b.mid))
            + abs(Double(a.high) - Double(b.high))
    }

    /// :197-227.
    static func loudnessDifference(outgoing: AlohaAutoMixTrackAnalysis, outgoingTime: Double,
                                   incoming: AlohaAutoMixTrackAnalysis, incomingTime: Double) -> Double {
        let a = Double(outgoing.loudness(at: outgoingTime))
        let b = Double(incoming.loudness(at: incomingTime))
        guard a.isFinite, b.isFinite else { return 0 }
        return min(abs(a - b) / 18, 1)
    }
}

// MARK: Candidate scorer (AutoMixTransitionScorer.swift)

enum AlohaAutoMixScorer {
    struct Candidate {
        var outgoingStartTime: Double
        var incomingStartTime: Double
        var score: Double
    }

    /// :16-148.
    static func bestCandidate(outgoing: AlohaAutoMixTrackAnalysis,
                              incoming: AlohaAutoMixTrackAnalysis,
                              outgoingDuration: Double, incomingDuration: Double,
                              desiredOutgoingEnd: Double, transitionDuration: Double,
                              outgoingEndRate: Double, incomingStartRate: Double,
                              skipsQuietOpening: Bool) -> Candidate? {
        let outgoingContent = AlohaAutoMixTempo.contentDuration(
            wallClockDuration: transitionDuration, startRate: 1, endRate: outgoingEndRate)
        let incomingContent = AlohaAutoMixTempo.contentDuration(
            wallClockDuration: transitionDuration, startRate: incomingStartRate, endRate: 1)
        let latestOutgoingStart = desiredOutgoingEnd - outgoingContent
        let latestIncomingStart = min(incomingDuration * 0.25, 48,
                                      incomingDuration - incomingContent - 0.25)
        guard latestOutgoingStart > 0, latestIncomingStart >= 0 else { return nil }

        let outgoingBeats = AlohaAutoMixMetrics.beatCandidates(in: outgoing)
        let incomingBeats = AlohaAutoMixMetrics.beatCandidates(in: incoming)
        guard !outgoingBeats.isEmpty, !incomingBeats.isEmpty else { return nil }

        let targetOutgoingStart = latestOutgoingStart
        let earliestOutgoingStart = max(outgoingDuration * 0.52,
                                        targetOutgoingStart - max(transitionDuration * 2, 24),
                                        outgoing.regionStart)
        var outgoingCandidates = outgoingBeats.filter {
            $0.time >= earliestOutgoingStart && $0.time <= latestOutgoingStart + 0.08
        }
        if outgoingCandidates.isEmpty {
            outgoingCandidates = Array(outgoingBeats.filter {
                $0.time <= latestOutgoingStart + 0.08
            }.suffix(48))
        }
        var incomingCandidates = incomingBeats.filter {
            $0.time >= 0 && $0.time <= latestIncomingStart + 0.08
        }
        if incomingCandidates.isEmpty {
            incomingCandidates = [AlohaAutoMixBeatCandidate(time: 0, index: 0)]
        }
        guard !outgoingCandidates.isEmpty, !incomingCandidates.isEmpty else { return nil }

        var best: Candidate?
        for outgoingCandidate in outgoingCandidates {
            for incomingCandidate in incomingCandidates {
                let value = score(outgoingCandidate: outgoingCandidate,
                                  incomingCandidate: incomingCandidate,
                                  targetOutgoingStart: targetOutgoingStart,
                                  transitionDuration: transitionDuration,
                                  outgoingEndRate: outgoingEndRate,
                                  incomingStartRate: incomingStartRate,
                                  outgoing: outgoing, incoming: incoming,
                                  skipsQuietOpening: skipsQuietOpening)
                if let best, value >= best.score { continue }
                best = Candidate(outgoingStartTime: outgoingCandidate.time,
                                 incomingStartTime: incomingCandidate.time,
                                 score: value)
            }
        }
        return best
    }

    /// :150-270, same weights.
    static func score(outgoingCandidate: AlohaAutoMixBeatCandidate,
                      incomingCandidate: AlohaAutoMixBeatCandidate,
                      targetOutgoingStart: Double, transitionDuration: Double,
                      outgoingEndRate: Double, incomingStartRate: Double,
                      outgoing: AlohaAutoMixTrackAnalysis,
                      incoming: AlohaAutoMixTrackAnalysis,
                      skipsQuietOpening: Bool) -> Double {
        let timingPenalty = min(
            abs(outgoingCandidate.time - targetOutgoingStart)
                / max(transitionDuration * 1.75, 12), 1)
        let phrasePenalty = (AlohaAutoMixMetrics.phrasePenalty(beatIndex: outgoingCandidate.index)
            + AlohaAutoMixMetrics.phrasePenalty(beatIndex: incomingCandidate.index)) / 2
        let boundaryPenalty = 1 - (AlohaAutoMixMetrics.boundaryStrength(
            at: outgoingCandidate.time, analysis: outgoing)
            + AlohaAutoMixMetrics.boundaryStrength(
                at: incomingCandidate.time, analysis: incoming)) / 2
        let contourPenalty = (AlohaAutoMixMetrics.outgoingContourPenalty(
            at: outgoingCandidate.time, analysis: outgoing)
            + AlohaAutoMixMetrics.incomingContourPenalty(
                at: incomingCandidate.time, analysis: incoming)) / 2
        let quietIncomingPenalty: Double
        if skipsQuietOpening {
            quietIncomingPenalty = max(
                0.2 - Double(AlohaAutoMixMetrics.meanEnergy(
                    from: incomingCandidate.time, duration: 1.5, analysis: incoming)), 0) / 0.2
        } else {
            quietIncomingPenalty = 0
        }
        let quietOutgoingPenalty = max(
            0.12 - Double(AlohaAutoMixMetrics.meanEnergy(
                from: outgoingCandidate.time, duration: 1.5, analysis: outgoing)), 0) / 0.12
        let overlapPenalty = AlohaAutoMixOverlap.penalty(
            outgoingStart: outgoingCandidate.time, incomingStart: incomingCandidate.time,
            transitionDuration: transitionDuration,
            outgoingEndRate: outgoingEndRate, incomingStartRate: incomingStartRate,
            outgoing: outgoing, incoming: incoming)
        let tempoPenalty = min(abs(incomingStartRate - 1) / 0.08, 1)

        return timingPenalty * 0.25
            + phrasePenalty * 0.08
            + boundaryPenalty * 0.19
            + contourPenalty * 0.13
            + quietIncomingPenalty * 0.09
            + quietOutgoingPenalty * 0.05
            + overlapPenalty * 0.17
            + tempoPenalty * 0.04
    }
}

// MARK: BeatNet temporal decoder + segment merge
//
// Coda `BeatNetTemporalDecoder`
// (AutoMixAudioAnalyzer.swift:1026-1285) and
// `mergeFullTrackSegments` (:448-614), adapted from MeloX
// 8dc11423 (GPL-3.0-only) as Coda's are. The model
// activations / feature statistics Coda carries through
// (:31-36) are dropped — the planner/scorer never read
// them. Everything else, constants included, is Coda's.

public enum AlohaAutoMixBeatNetDecoder {
    /// One 32 s window's activations + feature frames ->
    /// that window's analysis (AutoMixAudioAnalyzer.swift:
    /// 1029-1120). `activations` is the model's
    /// 1 x 1600 x 2 output as (beat, downbeat) pairs.
    public static func decode(
        activations: [(beat: Float, downbeat: Float)],
        energy: [Float],
        loudnessDecibels: [Float],
        lowFrequencyRatios: [Float],
        midFrequencyRatios: [Float],
        highFrequencyRatios: [Float],
        spectralNovelty: [Float],
        regionStart: Double
    ) -> AlohaAutoMixTrackAnalysis {
        let framesPerSecond = 50.0
        let beatActivations = activations.map(\.beat)
        let downbeatActivations = activations.map(\.downbeat)
        let lagRange = 12...55
        let correlationScores = lagRange.map { lag in
            autocorrelation(values: beatActivations, lag: lag)
        }
        var bestLag = lagRange.lowerBound
        var bestScore: Float = -.infinity
        for (offset, score) in correlationScores.enumerated()
        where score > bestScore {
            bestScore = score
            bestLag = lagRange.lowerBound + offset
        }
        bestLag = correctedLag(bestLag, scores: correlationScores,
                               lagRange: lagRange)

        let phase = strongestPhase(values: beatActivations, period: bestLag)
        let beatFrames = refinedBeatFrames(values: beatActivations,
                                           phase: phase, period: bestLag)
        let downbeatPhase = strongestDownbeatPhase(
            values: downbeatActivations, beatFrames: beatFrames)
        let downbeatFrames = beatFrames.enumerated()
            .compactMap { index, frame in
                index % 4 == downbeatPhase ? frame : nil
            }
        let confidence = confidence(
            beatActivations: beatActivations,
            downbeatActivations: downbeatActivations,
            beatFrames: beatFrames,
            downbeatFrames: downbeatFrames,
            correlationScore: bestScore)
        return AlohaAutoMixTrackAnalysis(
            bpm: framesPerSecond * 60 / Double(bestLag),
            confidence: confidence,
            beats: beatFrames.map { regionStart + Double($0) / framesPerSecond },
            downbeats: downbeatFrames.map {
                regionStart + Double($0) / framesPerSecond
            },
            regionStart: regionStart,
            normalizedEnergy: energy,
            loudnessDecibels: loudnessDecibels,
            lowFrequencyRatios: lowFrequencyRatios,
            midFrequencyRatios: midFrequencyRatios,
            highFrequencyRatios: highFrequencyRatios,
            spectralNovelty: spectralNovelty)
    }

    /// AutoMixAudioAnalyzer.swift:1122-1142.
    static func autocorrelation(values: [Float], lag: Int) -> Float {
        guard values.count > lag else { return 0 }
        var numerator: Float = 0
        var leftEnergy: Float = 0
        var rightEnergy: Float = 0
        for index in lag..<values.count {
            let left = values[index]
            let right = values[index - lag]
            numerator += left * right
            leftEnergy += left * left
            rightEnergy += right * right
        }
        return numerator
            / max(sqrt(leftEnergy * rightEnergy), .leastNonzeroMagnitude)
    }

    /// AutoMixAudioAnalyzer.swift:1144-1180: a >180 BPM
    /// reading folds to half time when the slower lag keeps
    /// 86% of the score; <75 BPM folds to double time at 90%.
    static func correctedLag(_ lag: Int, scores: [Float],
                             lagRange: ClosedRange<Int>) -> Int {
        let bpm = 50.0 * 60 / Double(lag)
        if bpm > 180 {
            let slowerLag = lag * 2
            if lagRange.contains(slowerLag),
               score(for: slowerLag, scores: scores, lagRange: lagRange)
                >= score(for: lag, scores: scores, lagRange: lagRange) * 0.86 {
                return slowerLag
            }
        } else if bpm < 75 {
            let fasterLag = lag / 2
            if lagRange.contains(fasterLag),
               score(for: fasterLag, scores: scores, lagRange: lagRange)
                >= score(for: lag, scores: scores, lagRange: lagRange) * 0.9 {
                return fasterLag
            }
        }
        return lag
    }

    private static func score(for lag: Int, scores: [Float],
                              lagRange: ClosedRange<Int>) -> Float {
        scores[lag - lagRange.lowerBound]
    }

    /// AutoMixAudioAnalyzer.swift:1190-1209.
    static func strongestPhase(values: [Float], period: Int) -> Int {
        var bestPhase = 0
        var bestScore: Float = -.infinity
        for phase in 0..<period {
            var score: Float = 0
            var frame = phase
            while frame < values.count {
                score += values[frame]
                frame += period
            }
            if score > bestScore {
                bestScore = score
                bestPhase = phase
            }
        }
        return bestPhase
    }

    /// AutoMixAudioAnalyzer.swift:1211-1235: each nominal
    /// beat snaps to the strongest activation within
    /// +/- 2 frames.
    static func refinedBeatFrames(values: [Float], phase: Int,
                                  period: Int) -> [Int] {
        var frames: [Int] = []
        var nominalFrame = phase
        while nominalFrame < values.count {
            let lowerBound = max(nominalFrame - 2, 0)
            let upperBound = min(nominalFrame + 2, values.count - 1)
            let range = lowerBound...upperBound
            if let frame = range.max(by: { values[$0] < values[$1] }),
               frames.last != frame {
                frames.append(frame)
            }
            nominalFrame += period
        }
        return frames
    }

    /// AutoMixAudioAnalyzer.swift:1237-1260.
    static func strongestDownbeatPhase(values: [Float],
                                       beatFrames: [Int]) -> Int {
        guard !beatFrames.isEmpty else { return 0 }
        return (0..<4).max { left, right in
            let leftScore = stride(from: left, to: beatFrames.count, by: 4)
                .reduce(Float.zero) { $0 + values[beatFrames[$1]] }
            let rightScore = stride(from: right, to: beatFrames.count, by: 4)
                .reduce(Float.zero) { $0 + values[beatFrames[$1]] }
            return leftScore < rightScore
        } ?? 0
    }

    /// AutoMixAudioAnalyzer.swift:1262-1284.
    static func confidence(beatActivations: [Float],
                           downbeatActivations: [Float],
                           beatFrames: [Int],
                           downbeatFrames: [Int],
                           correlationScore: Float) -> Double {
        let background = beatActivations.reduce(0, +)
            / Float(max(beatActivations.count, 1))
        let beatMean = beatFrames.reduce(Float.zero) {
            $0 + beatActivations[$1]
        } / Float(max(beatFrames.count, 1))
        let downbeatMean = downbeatFrames.reduce(Float.zero) {
            $0 + downbeatActivations[$1]
        } / Float(max(downbeatFrames.count, 1))
        let contrast = max(
            (beatMean - background) / max(1 - background, 0.01), 0)
        let value = contrast * 0.5
            + max(correlationScore, 0) * 0.35
            + downbeatMean * 0.15
        return Double(min(max(value, 0), 1))
    }

    /// The per-window analyses folded into one full-track
    /// analysis (AutoMixAudioAnalyzer.swift:448-614):
    /// feature frames copied at each window's offset, beats
    /// kept inside their window, BPM weighted by covered
    /// duration x (0.25 + 0.75 confidence), confidence by
    /// covered duration.
    public static func merge(segments: [AlohaAutoMixTrackAnalysis],
                             duration: Double) -> AlohaAutoMixTrackAnalysis {
        let framesPerSecond = 50.0
        let frameCount = max(Int(ceil(max(duration, 0.02) * framesPerSecond)), 1)
        var energy = Array(repeating: Float.zero, count: frameCount)
        var loudnessDecibels = Array(repeating: Float(-120), count: frameCount)
        var lowFrequencyRatios = energy
        var midFrequencyRatios = energy
        var highFrequencyRatios = energy
        var spectralNovelty = energy
        var beats: [Double] = []
        var downbeats: [Double] = []
        var bpmWeightedSum = 0.0
        var bpmWeight = 0.0
        var confidenceWeightedSum = 0.0
        var confidenceWeight = 0.0

        for segment in segments {
            let startFrame = Int((segment.regionStart * framesPerSecond).rounded())
            copy(segment.normalizedEnergy, into: &energy, at: startFrame)
            copy(segment.loudnessDecibels, into: &loudnessDecibels, at: startFrame)
            copy(segment.lowFrequencyRatios, into: &lowFrequencyRatios, at: startFrame)
            copy(segment.midFrequencyRatios, into: &midFrequencyRatios, at: startFrame)
            copy(segment.highFrequencyRatios, into: &highFrequencyRatios, at: startFrame)
            copy(segment.spectralNovelty, into: &spectralNovelty, at: startFrame)
            let segmentEnd = min(
                segment.regionStart + AlohaAutoMixFeatureExtractor.windowDuration,
                duration)
            beats.append(contentsOf: segment.beats.filter {
                $0 >= segment.regionStart && $0 < segmentEnd
            })
            downbeats.append(contentsOf: segment.downbeats.filter {
                $0 >= segment.regionStart && $0 < segmentEnd
            })

            let coveredDuration = max(segmentEnd - segment.regionStart, 0)
            let confidence = min(max(segment.confidence, 0), 1)
            let localBPMWeight = coveredDuration * (0.25 + confidence * 0.75)
            bpmWeightedSum += segment.bpm * localBPMWeight
            bpmWeight += localBPMWeight
            confidenceWeightedSum += confidence * coveredDuration
            confidenceWeight += coveredDuration
        }

        return AlohaAutoMixTrackAnalysis(
            bpm: bpmWeight > 0 ? bpmWeightedSum / bpmWeight
                : segments.first?.bpm ?? 120,
            confidence: confidenceWeight > 0
                ? confidenceWeightedSum / confidenceWeight
                : segments.first?.confidence ?? 0,
            beats: beats.sorted(),
            downbeats: downbeats.sorted(),
            regionStart: 0,
            normalizedEnergy: energy,
            loudnessDecibels: loudnessDecibels,
            lowFrequencyRatios: lowFrequencyRatios,
            midFrequencyRatios: midFrequencyRatios,
            highFrequencyRatios: highFrequencyRatios,
            spectralNovelty: spectralNovelty)
    }

    /// AutoMixAudioAnalyzer.swift:616-636.
    private static func copy(_ source: [Float],
                             into destination: inout [Float],
                             at startIndex: Int) {
        guard startIndex >= 0, startIndex < destination.count else { return }
        let count = min(source.count, destination.count - startIndex)
        guard count > 0 else { return }
        destination.replaceSubrange(
            startIndex..<(startIndex + count), with: source.prefix(count))
    }
}
