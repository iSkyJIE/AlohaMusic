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
