// AutoMix smart engine, pure core (AlohaAutoMixEngine.swift,
// Coda AutoMixTransitionPlanner/Scorer/FadeEnvelope/
// TempoEnvelope). Synthetic audio only: click tracks at a
// known tempo, a quiet opening, and noise that must stay
// under the confidence gate.

import XCTest
@testable import AlohaCore

final class AlohaAutoMixEngineTests: XCTestCase {
    /// Clicks (short decaying bursts) on every beat.
    private func clickTrack(bpm: Double, seconds: Double,
                            quietOpening: Double = 0,
                            accentEvery4: Bool = true) -> [Float] {
        let rate = Double(AlohaAutoMixFeatureExtractor.sampleRate)
        var samples = [Float](repeating: 0, count: Int(seconds * rate))
        let beat = 60 / bpm
        var index = 0
        var time = quietOpening
        while time < seconds {
            let start = Int(time * rate)
            let amplitude: Float = accentEvery4 && index % 4 == 0 ? 0.9 : 0.55
            for offset in 0..<Int(0.03 * rate) where start + offset < samples.count {
                let decay = Float(exp(-Double(offset) / (0.008 * rate)))
                samples[start + offset] += amplitude * decay
                    * Float(sin(2 * .pi * 180 * Double(offset) / rate))
            }
            index += 1
            time += beat
        }
        return samples
    }

    func testTempoEstimationFindsClickTempo() throws {
        for bpm in [90.0, 120.0, 128.0] {
            let analysis = try XCTUnwrap(AlohaAutoMixFeatureExtractor.analyze(
                samples: clickTrack(bpm: bpm, seconds: 60)))
            XCTAssertEqual(analysis.bpm, bpm, accuracy: 3, "bpm \(bpm)")
            XCTAssertGreaterThan(analysis.confidence, 0.42, "bpm \(bpm) clears the gate")
            XCTAssertFalse(analysis.beats.isEmpty)
        }
    }

    func testNoiseStaysUnderConfidenceGate() throws {
        var seed: UInt64 = 0x1234_5678
        let rate = AlohaAutoMixFeatureExtractor.sampleRate
        let samples = (0..<(60 * rate)).map { _ -> Float in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float(Int64(bitPattern: seed >> 33) % 2000) / 4000
        }
        let analysis = try XCTUnwrap(AlohaAutoMixFeatureExtractor.analyze(samples: samples))
        XCTAssertLessThan(analysis.confidence, 0.42)
    }

    func testSilenceHasNoConfidence() throws {
        let rate = AlohaAutoMixFeatureExtractor.sampleRate
        let analysis = try XCTUnwrap(AlohaAutoMixFeatureExtractor.analyze(
            samples: [Float](repeating: 0, count: 30 * rate)))
        XCTAssertEqual(analysis.confidence, 0, accuracy: 0.001)
        XCTAssertNil(analysis.firstSoundTime)
    }

    func testTooShortReturnsNil() {
        XCTAssertNil(AlohaAutoMixFeatureExtractor.analyze(samples: [0.5, -0.5]))
    }

    func testFadeCurves() {
        // AutoMixFadeEnvelope.swift:7-32.
        let equalMid = AlohaAutoMixFade.gains(at: 0.5, curve: .equalPower)
        XCTAssertEqual(equalMid.outgoing, equalMid.incoming, accuracy: 1e-9)
        XCTAssertEqual(equalMid.outgoing * equalMid.outgoing
            + equalMid.incoming * equalMid.incoming, 1, accuracy: 1e-9)
        let smoothQuarter = AlohaAutoMixFade.gains(at: 0.25, curve: .smooth)
        XCTAssertEqual(smoothQuarter.incoming, 0.15625, accuracy: 1e-9)
        let linearQuarter = AlohaAutoMixFade.gains(at: 0.25, curve: .linear)
        XCTAssertEqual(linearQuarter.incoming, 0.25, accuracy: 1e-9)
        XCTAssertEqual(linearQuarter.outgoing, 0.75, accuracy: 1e-9)
        for curve in AlohaAutoMixCurve.allCases {
            XCTAssertEqual(AlohaAutoMixFade.gains(at: 0, curve: curve).incoming, 0, accuracy: 1e-9)
            XCTAssertEqual(AlohaAutoMixFade.gains(at: 1, curve: curve).outgoing, 0, accuracy: 1e-9)
        }
    }

    func testTempoEnvelopeRoundTrip() {
        // AutoMixTempoEnvelope.swift:7-79.
        XCTAssertEqual(AlohaAutoMixTempo.playbackRate(at: 0, startRate: 1.04, endRate: 1),
                       1.04, accuracy: 1e-9)
        XCTAssertEqual(AlohaAutoMixTempo.playbackRate(at: 1, startRate: 1.04, endRate: 1),
                       1, accuracy: 1e-9)
        let content = AlohaAutoMixTempo.contentDuration(
            wallClockDuration: 16, startRate: 1.04, endRate: 1, through: 0.5)
        XCTAssertEqual(AlohaAutoMixTempo.progress(
            forContentDuration: content, wallClockDuration: 16,
            startRate: 1.04, endRate: 1), 0.5, accuracy: 0.001)
    }

    private func analysis(bpm: Double, confidence: Double = 0.9,
                          duration: Double = 240,
                          quietOpening: Double = 0) -> AlohaAutoMixTrackAnalysis {
        AlohaAutoMixFeatureExtractor.analyze(
            samples: clickTrack(bpm: bpm, seconds: duration,
                                quietOpening: quietOpening))!
    }

    func testSmartPlanBarsTailCutAndTempoMatch() {
        // 120 -> 124 BPM is within the 5% cap: incoming
        // starts slowed to the outgoing tempo
        // (AutoMixTransitionPlanner.swift:244-302).
        let pair = AlohaAutoMixPairAnalysis(outgoing: analysis(bpm: 120),
                                            incoming: analysis(bpm: 124))
        var configuration = AlohaAutoMixConfiguration()
        configuration.transitionBars = 8
        configuration.tailCutBars = 4
        let plan = AlohaAutoMixEngine.makePlan(
            configuration: configuration, outgoingDuration: 240,
            incomingDuration: 240, analysis: pair)
        let unwrapped = try! XCTUnwrap(plan)
        XCTAssertEqual(unwrapped.kind, .smart)
        // 8 bars at ~120 BPM = 16 s overlap.
        XCTAssertEqual(unwrapped.duration, 16, accuracy: 1.5)
        // Ends ~4 bars (8 s) before the outgoing end.
        XCTAssertEqual(unwrapped.outgoingStartTime + unwrapped.duration,
                       232, accuracy: 4)
        XCTAssertEqual(unwrapped.incomingStartPlaybackRate, 120.0 / 124.0, accuracy: 0.01)
        XCTAssertEqual(unwrapped.outgoingEndPlaybackRate, 124.0 / 120.0, accuracy: 0.01)
        XCTAssertNotNil(unwrapped.confidence)
    }

    func testTempoMatchRefusedBeyondCap() {
        // 120 -> 140 needs ~14% > 5% cap: rates stay 1
        // (AutoMixTransitionPlanner.swift:272-282).
        let pair = AlohaAutoMixPairAnalysis(outgoing: analysis(bpm: 120),
                                            incoming: analysis(bpm: 140))
        let plan = AlohaAutoMixEngine.makePlan(
            configuration: AlohaAutoMixConfiguration(), outgoingDuration: 240,
            incomingDuration: 240, analysis: pair)
        XCTAssertEqual(plan?.incomingStartPlaybackRate, 1)
        XCTAssertEqual(plan?.outgoingEndPlaybackRate, 1)
    }

    func testHalfTimeAlignment() {
        // 70 BPM incoming aligns double-time to 140 against
        // 138 outgoing (AutoMixTransitionPlanner.swift:
        // 249-256).
        let pair = AlohaAutoMixPairAnalysis(outgoing: analysis(bpm: 138),
                                            incoming: analysis(bpm: 70))
        let plan = AlohaAutoMixEngine.makePlan(
            configuration: AlohaAutoMixConfiguration(), outgoingDuration: 240,
            incomingDuration: 240, analysis: pair)
        XCTAssertEqual(plan?.kind, .smart)
        XCTAssertEqual(plan?.incomingStartPlaybackRate ?? 0, 138.0 / 140.0, accuracy: 0.02)
    }

    func testQuietOpeningSkipped() {
        let pair = AlohaAutoMixPairAnalysis(
            outgoing: analysis(bpm: 120),
            incoming: analysis(bpm: 120, quietOpening: 12))
        var configuration = AlohaAutoMixConfiguration()
        configuration.skipsQuietOpening = true
        let skipped = AlohaAutoMixEngine.makePlan(
            configuration: configuration, outgoingDuration: 240,
            incomingDuration: 240, analysis: pair)
        XCTAssertGreaterThanOrEqual(skipped?.incomingStartTime ?? 0, 10)

        // The toggle's own effect is the quiet penalty in
        // the scorer (AutoMixTransitionScorer.swift:
        // 214-228): the same quiet candidate scores worse
        // with skipping on. (The full plan may land on the
        // same beat either way — boundary/contour terms
        // also avoid silence, as in Coda.)
        let outgoing = pair.outgoing, incoming = pair.incoming
        let candidate = AlohaAutoMixBeatCandidate(time: 0, index: 0)
        let outgoingCandidate = AlohaAutoMixBeatCandidate(time: 216, index: 432)
        func score(skips: Bool) -> Double {
            AlohaAutoMixScorer.score(
                outgoingCandidate: outgoingCandidate,
                incomingCandidate: candidate,
                targetOutgoingStart: 216, transitionDuration: 16,
                outgoingEndRate: 1, incomingStartRate: 1,
                outgoing: outgoing, incoming: incoming,
                skipsQuietOpening: skips)
        }
        XCTAssertGreaterThan(score(skips: true), score(skips: false) + 0.05)
    }

    func testLowConfidenceFallsBack() {
        var outgoing = analysis(bpm: 120)
        outgoing.confidence = 0.2
        let pair = AlohaAutoMixPairAnalysis(outgoing: outgoing,
                                            incoming: analysis(bpm: 120))
        var configuration = AlohaAutoMixConfiguration()
        configuration.fallbackBehavior = .crossfade
        configuration.fixedDuration = 8
        configuration.tailCutBars = 4
        let plan = AlohaAutoMixEngine.makePlan(
            configuration: configuration, outgoingDuration: 240,
            incomingDuration: 240, analysis: pair)
        XCTAssertEqual(plan?.kind, .fallback)
        XCTAssertEqual(plan?.duration, 8)
        // Estimated tail cut: 4 bars * 4 beats * 0.5 s = 8 s
        // (AutoMixTransitionPlanner.swift:349-355).
        XCTAssertEqual(plan?.outgoingStartTime, 240 - 8 - 8)

        configuration.fallbackBehavior = .shortCrossfade
        XCTAssertEqual(AlohaAutoMixEngine.makePlan(
            configuration: configuration, outgoingDuration: 240,
            incomingDuration: 240, analysis: pair)?.duration, 3)

        configuration.fallbackBehavior = .normal
        XCTAssertNil(AlohaAutoMixEngine.makePlan(
            configuration: configuration, outgoingDuration: 240,
            incomingDuration: 240, analysis: pair))
    }

    func testFixedModeIgnoresAnalysis() {
        var configuration = AlohaAutoMixConfiguration()
        configuration.mode = .fixed
        configuration.fixedDuration = 10
        let plan = AlohaAutoMixEngine.makePlan(
            configuration: configuration, outgoingDuration: 240,
            incomingDuration: 240, analysis: nil)
        XCTAssertEqual(plan?.kind, .fixed)
        XCTAssertEqual(plan?.duration, 10)
        XCTAssertEqual(plan?.outgoingStartTime, 230)
        XCTAssertEqual(plan?.incomingStartTime, 0)
    }

    func testShortTracksReturnNil() {
        XCTAssertNil(AlohaAutoMixEngine.makePlan(
            configuration: AlohaAutoMixConfiguration(), outgoingDuration: 1,
            incomingDuration: 240, analysis: nil))
    }
}

// MARK: - BeatNet decoder / merge / EQ envelope
//
// Synthetic activations only (the model itself runs in
// AlohaUI on Apple platforms): a 120 BPM activation grid
// must decode to 120 BPM with the downbeat phase on the
// accented beats, and the EQ envelope must match Coda's
// AutoMixEqualizerEnvelope values at its breakpoints.

extension AlohaAutoMixEngineTests {
    /// Beat activations spiking every `periodFrames`, downbeat
    /// activations on every fourth beat starting at
    /// `downbeatOffset` beats.
    private func activations(periodFrames: Int, downbeatOffset: Int = 0,
                             frames: Int = 1_600)
        -> [(beat: Float, downbeat: Float)] {
        (0..<frames).map { frame in
            let beatIndex = frame / periodFrames
            let onBeat = frame % periodFrames == 0
            return (beat: onBeat ? 0.95 : 0.02,
                    downbeat: onBeat && beatIndex % 4 == downbeatOffset
                        ? 0.9 : 0.01)
        }
    }

    private func decode(_ activations: [(beat: Float, downbeat: Float)],
                        regionStart: Double = 0) -> AlohaAutoMixTrackAnalysis {
        let frames = [Float](repeating: 0.5, count: activations.count)
        return AlohaAutoMixBeatNetDecoder.decode(
            activations: activations, energy: frames,
            loudnessDecibels: frames, lowFrequencyRatios: frames,
            midFrequencyRatios: frames, highFrequencyRatios: frames,
            spectralNovelty: frames, regionStart: regionStart)
    }

    func testBeatNetDecoderFinds120BPMGrid() {
        // 25 frames at 50 fps = 0.5 s = 120 BPM
        // (AutoMixAudioAnalyzer.swift:1044-1090).
        let analysis = decode(activations(periodFrames: 25))
        XCTAssertEqual(analysis.bpm, 120, accuracy: 0.001)
        XCTAssertGreaterThan(analysis.confidence, 0.42,
                             "a clean grid clears the smart gate")
        XCTAssertEqual(analysis.beats.first ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(analysis.beats.count, 64)
        // Downbeats every fourth beat from beat 0: 0, 2, 4... s.
        XCTAssertEqual(analysis.downbeats.first ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(analysis.downbeats.count, 16)
        if analysis.downbeats.count > 1 {
            XCTAssertEqual(analysis.downbeats[1], 2, accuracy: 0.001)
        }
    }

    func testBeatNetDecoderDownbeatPhaseAndRegionStart() {
        let analysis = decode(activations(periodFrames: 25, downbeatOffset: 2),
                              regionStart: 32)
        XCTAssertEqual(analysis.bpm, 120, accuracy: 0.001)
        XCTAssertEqual(analysis.regionStart, 32)
        // Beat 2 of the window is 1 s in; +32 s region start.
        XCTAssertEqual(analysis.downbeats.first ?? -1, 33, accuracy: 0.001)
        XCTAssertEqual(analysis.beats.first ?? -1, 32, accuracy: 0.001)
    }

    func testBeatNetDecoderFoldsDoubleTime() {
        // Activations every 13 frames read as ~231 BPM; the
        // corrected lag folds to 26 frames (~115 BPM) when
        // the slower lag keeps 86% of the score
        // (AutoMixAudioAnalyzer.swift:1144-1163). A grid
        // whose alternate beats are weaker is the musical
        // case: 115 BPM with eighth-note subdivisions.
        var acts = activations(periodFrames: 26)
        for frame in acts.indices where frame % 26 == 13 {
            acts[frame].beat = 0.55
        }
        let analysis = decode(acts)
        XCTAssertEqual(analysis.bpm, 3000.0 / 26, accuracy: 1)
    }

    func testBeatNetDecoderSilenceStaysUnderGate() {
        let analysis = decode([(beat: Float, downbeat: Float)](
            repeating: (beat: 0, downbeat: 0), count: 1_600))
        XCTAssertLessThan(analysis.confidence, 0.42)
    }

    func testBeatNetMergeWeightsSegments() {
        // Two 32 s windows of a 64 s track
        // (AutoMixAudioAnalyzer.swift:448-614).
        let first = decode(activations(periodFrames: 25))
        var second = decode(activations(periodFrames: 25), regionStart: 32)
        second.bpm = 124
        let merged = AlohaAutoMixBeatNetDecoder.merge(
            segments: [first, second], duration: 64)
        XCTAssertEqual(merged.regionStart, 0)
        XCTAssertEqual(merged.normalizedEnergy.count, 3_200)
        // Beats from both windows, none duplicated at the seam.
        XCTAssertEqual(merged.beats.count, 128)
        XCTAssertEqual(merged.beats, merged.beats.sorted())
        // Equal coverage + confidence: BPM is the plain mean.
        XCTAssertEqual(merged.bpm, 122, accuracy: 0.001)
        XCTAssertEqual(merged.confidence, first.confidence, accuracy: 0.001)
    }

    func testEqualizerEnvelopeBreakpoints() {
        // AutoMixEqualizerEnvelope.swift:6-64.
        let start = AlohaAutoMixEqualizer.adjustments(at: 0)
        XCTAssertEqual(start.outgoing, AlohaAutoMixEQGains())
        XCTAssertEqual(start.incoming.low, -12, accuracy: 1e-9)
        XCTAssertEqual(start.incoming.mid, -2.5, accuracy: 1e-9)
        XCTAssertEqual(start.incoming.high, -1, accuracy: 1e-9)

        // Bass swap midpoint (0.24 + 0.52/2 = 0.5): both
        // lows at -6 dB, outgoing exit not yet started,
        // incoming entry done (0.5 > 0.48).
        let middle = AlohaAutoMixEqualizer.adjustments(at: 0.5)
        XCTAssertEqual(middle.outgoing.low, -6, accuracy: 1e-9)
        XCTAssertEqual(middle.incoming.low, -6, accuracy: 1e-9)
        XCTAssertEqual(middle.outgoing.mid, 0, accuracy: 1e-9)
        XCTAssertEqual(middle.incoming.mid, 0, accuracy: 1e-9)

        let end = AlohaAutoMixEqualizer.adjustments(at: 1)
        XCTAssertEqual(end.outgoing.low, -12, accuracy: 1e-9)
        XCTAssertEqual(end.outgoing.mid, -3.5, accuracy: 1e-9)
        XCTAssertEqual(end.outgoing.high, -1.5, accuracy: 1e-9)
        XCTAssertEqual(end.incoming, AlohaAutoMixEQGains())

        // Clamped outside 0...1.
        XCTAssertEqual(AlohaAutoMixEqualizer.adjustments(at: -1).incoming.low,
                       -12, accuracy: 1e-9)
        XCTAssertEqual(AlohaAutoMixEqualizer.adjustments(at: 2).outgoing.low,
                       -12, accuracy: 1e-9)
        // The swap is monotonic: outgoing low only falls,
        // incoming low only rises.
        var previous = AlohaAutoMixEqualizer.adjustments(at: 0)
        for step in 1...20 {
            let current = AlohaAutoMixEqualizer.adjustments(
                at: Double(step) / 20)
            XCTAssertLessThanOrEqual(current.outgoing.low,
                                     previous.outgoing.low + 1e-9)
            XCTAssertGreaterThanOrEqual(current.incoming.low,
                                        previous.incoming.low - 1e-9)
            previous = current
        }
    }

    func testEqualizerBandOffsetsMatchCodaResponse() {
        // Coda's 120 Hz / 1.4-octave parametric at -12 dB
        // (AudioPlaybackDeck.swift:282-289) sampled at
        // Aloha's octave centres: ~-11.9 dB at 125 Hz,
        // ~-4.3 dB at 62.5 Hz, ~-1.1 dB at 31.25 Hz, and
        // next to nothing at 8 kHz.
        let offsets = AlohaAutoMixEqualizer.bandOffsets(
            AlohaAutoMixEQGains(low: -12))
        XCTAssertEqual(offsets.count, MusicEqualizerDesign.bandCount)
        XCTAssertEqual(offsets[2], -11.9, accuracy: 0.2)   // 125 Hz
        XCTAssertEqual(offsets[1], -4.3, accuracy: 0.2)    // 62.5 Hz
        XCTAssertEqual(offsets[0], -1.1, accuracy: 0.2)    // 31.25 Hz
        XCTAssertEqual(offsets[8], 0, accuracy: 0.05)      // 8 kHz
        // Flat gains offset nothing.
        XCTAssertTrue(AlohaAutoMixEqualizer.bandOffsets(AlohaAutoMixEQGains())
            .allSatisfy { $0 == 0 })
        // The mid band peaks near its 1500 Hz centre: the
        // 2 kHz octave takes more than the 500 Hz octave.
        let mid = AlohaAutoMixEqualizer.bandOffsets(
            AlohaAutoMixEQGains(mid: -3.5))
        XCTAssertLessThan(mid[6], mid[4])  // 2 kHz < 500 Hz
        XCTAssertEqual(mid[6], -2.6, accuracy: 0.2)
    }
}
