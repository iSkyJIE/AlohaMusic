// MARK: - Audio tap and sound processor (1.0.106)
//
// Yingxia `MusicAudioTap.swift` (`Sources/TVCore/
// MusicAudioTap.swift`, HEAD 1e1ac37), ported whole: the per-song
// processor over the C kernel, the loudness meter, and the one
// `MTAudioProcessingTap` an item gets when Sound changes
// anything. It lives in the plugin layer (AVFoundation /
// MediaToolbox), where Yingxia keeps it in TVCore. The level
// listener (`MusicAudioListener`, the Studio skin's wave in
// Yingxia) is ported with it; Aloha's fluid player backdrop
// reads it through `AlohaFluidSpectrum` below (Jack
// 2026-12-20).

import Accelerate
import AVFoundation
import Foundation
import MediaToolbox
import os
import AlohaSoundC

/// Reads a song's audio as it plays (the Studio player's level meter). Called on the audio thread.
public protocol MusicAudioListener: AnyObject, Sendable {
    func prepare(_ format: AudioStreamBasicDescription)
    func add(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, start: Double)
}

/// The sound processor of one song (the C kernel in AlohaSoundC/MusicSound.c): the settings it applies, its levelling gain,
/// its fades. The kernel itself never allocates or locks; this class's lock is taken only off the audio path (by the
/// main thread, and by the tap's prepare callback).
public final class MusicSoundProcessor: @unchecked Sendable {
    private let engine: OpaquePointer
    private struct State {
        var settings: MusicSoundSettings
        var level = 0.0
        var levelTau = 0.0
        /// The rate the parameters were designed for, and the one the audio comes at.
        var rate = 48_000.0
        /// Once it has processed, the kernel stays on for the rest of the song, neutral if everything is switched off:
        /// going back to the untouched sound would take away the look-ahead's delay mid-song.
        var latched = false
    }
    private let state: OSAllocatedUnfairLock<State>

    /// `startsNeutral`: for a song already playing, the processing glides in instead of starting at full.
    public init?(settings: MusicSoundSettings, level: Double = 0, startsNeutral: Bool = false) {
        guard let engine = yx_sound_create() else { return nil }
        self.engine = engine
        state = OSAllocatedUnfairLock(initialState: State(settings: settings, level: level))
        if startsNeutral { yx_sound_start_neutral(engine) }
        push()
    }

    deinit { yx_sound_destroy(engine) }

    public var settings: MusicSoundSettings { state.withLock { $0.settings } }

    public func update(_ settings: MusicSoundSettings) {
        state.withLock { $0.settings = settings }
        push()
    }

    /// The levelling gain for this song, gliding with time constant `tau` seconds (0: at once).
    public func setLevel(_ db: Double, tau: Double = 0) {
        state.withLock { $0.level = db; $0.levelTau = tau }
        push()
    }

    public var level: Double { state.withLock { $0.level } }

    private func push() {
        let current = state.withLock { state -> State in
            if state.settings.processes { state.latched = true }
            return state
        }
        var params = MusicEqualizerDesign.parameters(current.settings, rate: current.rate, level: current.level, levelTau: current.levelTau,
                                                     active: current.latched)
        yx_sound_set_params(engine, &params)
    }

    /// The tap's prepare: designs for the audio's own rate before the first sample.
    func prepare(rate: Double, channels: Int) {
        let changed = state.withLock { state -> Bool in
            guard rate > 0, state.rate != rate else { return false }
            state.rate = rate
            return true
        }
        if changed { push() }
        yx_sound_prepare(engine, rate, Int32(channels))
    }

    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, start: Double) {
        yx_sound_process(engine, list, Int32(frames), start)
    }

    /// The fade-out set last: its start (song time) and length.
    private let fade = OSAllocatedUnfairLock(initialState: (start: Double.nan, length: 0.0))

    /// This song fades to silence over `duration` seconds from its own time `start`; nil cancels it.
    public func fadeOut(from start: Double?, over duration: Double) {
        fade.withLock { $0 = (start ?? .nan, duration) }
        yx_sound_set_fade_out(engine, start ?? .nan, duration)
    }

    /// Fades to silence within `duration` seconds of song time `time`, carrying on from where a fade under way is: the
    /// same curve, stretched to end sooner, so the level never jumps back up.
    public func fadeAway(at time: Double, within duration: Double) {
        let current = fade.withLock { $0 }
        var progress = 0.0
        if current.start.isFinite, current.length > 0 { progress = min(1, max(0, (time - current.start) / current.length)) }
        guard progress < 1, duration > 0 else { return }
        let length = duration / (1 - progress)
        fadeOut(from: time - progress * length, over: length)
    }
    /// This song fades in over `duration` seconds from its first sound; 0 cancels it.
    public func fadeIn(over duration: Double) { yx_sound_set_fade_in(engine, duration) }

    private static func optional(_ value: Double) -> Double? { value.isFinite ? value : nil }
    /// The song's time just after the audio last processed (it runs ahead of what is heard).
    public var processedTime: Double? { Self.optional(yx_sound_last_time(engine)) }
    /// Since when the song has been silent (below -55 dBFS), nil while it sounds.
    public var quietSince: Double? { Self.optional(yx_sound_quiet_since(engine)) }
    public var firstSound: Double? { Self.optional(yx_sound_first_sound(engine)) }
    /// The limiter's deepest gain reduction since the last read, dB.
    public func takeReduction() -> Double { yx_sound_take_reduction(engine) }
    public var latency: Int { Int(yx_sound_latency(engine)) }
}

/// An ITU-R BS.1770 loudness meter (AlohaSoundC/MusicSound.c), for volume levelling.
public final class MusicLoudnessMeter: @unchecked Sendable {
    private let meter: OpaquePointer
    public init?() {
        guard let meter = yx_loudness_create() else { return nil }
        self.meter = meter
    }
    deinit { yx_loudness_destroy(meter) }
    public func prepare(rate: Double, channels: Int) { yx_loudness_prepare(meter, rate, Int32(channels)) }
    public func add(_ list: UnsafePointer<AudioBufferList>, frames: Int) { yx_loudness_add(meter, list, Int32(frames)) }
    /// LUFS; nil before any block passes the gates.
    public var integrated: Double? { let value = yx_loudness_integrated(meter); return value.isFinite ? value : nil }
    public var peak: Double { yx_loudness_peak(meter) }
    public var seconds: Double { yx_loudness_seconds(meter) }
    public var measure: MusicLoudnessMeasure? {
        integrated.map { MusicLoudnessMeasure(lufs: $0, peak: peak, seconds: seconds) }
    }
}

/// The one processing tap a song's item gets, shared by everything that reads or changes its audio: the sound
/// processor, the loudness meter and the level meter. Without it nothing touches the audio; it is only put on an
/// item that needs it.
public final class MusicAudioTap: @unchecked Sendable {
    public let processor: MusicSoundProcessor
    public let meter: MusicLoudnessMeter?
    private struct Shared {
        var listener: MusicAudioListener?
        var format: AudioStreamBasicDescription?
        var measures: Bool
    }
    private let shared: OSAllocatedUnfairLock<Shared>
    /// Set by prepare on the audio thread before any audio comes: whether the audio is 32-bit float, which every
    /// part here reads.
    private var readable = false
    /// Whether AVFoundation ran the tap (prepare was called): it doesn't for HLS.
    public private(set) var prepared = false

    public init(processor: MusicSoundProcessor, measuresLoudness: Bool) {
        self.processor = processor
        meter = MusicLoudnessMeter()
        shared = OSAllocatedUnfairLock(initialState: Shared(measures: measuresLoudness))
    }

    /// The level meter; called on the main thread.
    public func setListener(_ listener: MusicAudioListener?) {
        let format = shared.withLock { shared -> AudioStreamBasicDescription? in
            shared.listener = listener
            return shared.format
        }
        if let listener, let format { listener.prepare(format) }
    }

    public var listener: MusicAudioListener? { shared.withLock { $0.listener } }

    public func setMeasuresLoudness(_ on: Bool) { shared.withLock { $0.measures = on } }

    fileprivate func prepare(_ format: AudioStreamBasicDescription) {
        readable = format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let rate = format.mSampleRate > 0 ? format.mSampleRate : 44_100
        let channels = Int(max(1, format.mChannelsPerFrame))
        let listener = shared.withLock { shared -> MusicAudioListener? in
            shared.format = format
            return shared.listener
        }
        listener?.prepare(format)
        meter?.prepare(rate: rate, channels: channels)
        processor.prepare(rate: rate, channels: channels)
        prepared = true
    }

    /// The audio thread's part: never waits for the lock; a buffer that finds it taken skips the level meter.
    fileprivate func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, start: Double) {
        guard readable, frames > 0 else { return }
        let taken = shared.withLockIfAvailable { ($0.listener, $0.measures) }
        if let listener = taken?.0 { listener.add(list, frames: frames, start: start) }
        if taken?.1 ?? false, let meter { meter.add(UnsafePointer(list), frames: frames) }
        processor.process(list, frames: frames, start: start.isFinite ? start : .nan)
    }

    public func makeTap() -> MTAudioProcessingTap? {
        let client = Unmanaged.passRetained(self)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: client.toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in Unmanaged<MusicAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in
                Unmanaged<MusicAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee)
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                var range = CMTimeRange()
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, &range, framesOut) == noErr else { return }
                Unmanaged<MusicAudioTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                    .process(buffers, frames: Int(framesOut.pointee), start: range.start.seconds)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) == noErr,
              let tap else {
            client.release()
            return nil
        }
        return tap
    }

    /// An audio mix running this tap on `track`.
    public func audioMix(for track: AVAssetTrack) -> AVAudioMix? {
        guard let tap = makeTap() else { return nil }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        return mix
    }

    /// Puts the tap on `item`'s first audio track. False when it has none to tap: HLS, whose tracks AVFoundation
    /// doesn't list (nor run a tap on), or a stream that fails to load.
    /// The item this tap is already on: re-assigning audioMix
    /// rebuilds the audio chain and re-prepares the kernel
    /// (state cleared, 1.5 ms hole) — an audible pop. Two
    /// async installs (fluid attach + settings push) must not
    /// each assign.
    @MainActor private weak var installedItem: AVPlayerItem?
    @MainActor private weak var installingItem: AVPlayerItem?

    @MainActor public func install(on item: AVPlayerItem) async -> Bool {
        if installedItem === item { return true }
        // Two async installs racing the same incoming item
        // (fluid-spectrum attach beside playback + Sound's
        // own install, settings push, Studio listen) both
        // passed the installedItem check before either
        // awaited loadTracks, then both assigned audioMix —
        // rebuilding the audio chain twice on an item that
        // is still buffering. The second caller waits for
        // the first instead of assigning again.
        while installingItem === item {
            do { try await Task.sleep(for: .milliseconds(50)) }
            catch { return installedItem === item }
            if installedItem === item { return true }
        }
        installingItem = item
        defer { if installingItem === item { installingItem = nil } }
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first, let mix = audioMix(for: track) else { return false }
        if installedItem === item { return true }
        item.audioMix = mix
        installedItem = item
        return true
    }
}
// MARK: - Fluid backdrop spectrum (Coda AudioSpectrum.swift)
//
// Coda's minimal-player backdrop is driven by real audio:
// `AudioSpectrum` (Sources/Coda/Core/Player/
// AudioSpectrum.swift:12-133) receives decoded PCM from the
// deck's frame filter (`AudioPlaybackDeck.swift:116`
// `player.frameFiltering.add(entry: "coda.spectrum")`, sink
// wired in `PlayerService.swift:1992`), FFTs it in
// `SpectrumStore` (:191-618: 1024 Hann, 4 bar bands + 6
// background bands :377-398, adaptive dB windows, spectral-
// flux onset detectors :136-159, bass = band 0, melody =
// bands 1-2 :570-572, peak mailbox :162-189), and the fluid
// view reads 6 background levels + bass/melody onsets per
// frame (`NowPlayingFluidBackground.swift:773-782`).
// Sampling stops while nothing can see it
// (`PlayerService.swift:1223-1225`).
//
// Aloha's playback is AVPlayer, so the PCM comes from the
// existing `MusicAudioTap` listener channel instead — the
// same tap EQ/AutoMix ride, put on only while the fluid
// skin is visible (MusicSoundController.setFluidSpectrum-
// Wanted) and never deferring play. HLS items cannot be
// tapped (`MusicAudioTap.install`): their already-fetched
// cache parts are decoded and fed instead
// (`AlohaHLSFluidFeeder` below); with no parts on disk the
// snapshot stays not-live and the backdrop falls back to
// its time-only flow, as Coda's untappable state does.
// Calibration (Jack 2026-12-21, fluid less accurate than
// Coda; FluidAcc2 same day): live stays set once signal is
// seen (no freshness zeroing in quiet passages), opening the
// skin resets to calibrated state, and a seek/dropped buffer
// re-primes flux instead of splicing. The hop is Coda's
// exactly — 1024 Hann window,
// 512-sample hop, half-window overlap
// (AudioSpectrum.swift:191-193, process :470-522), so
// onset flux, detector statistics, envelope dt and the
// ~12 ms update cadence match. The earlier non-overlap
// 1024 blocks halved the cadence and doubled dt, which
// smeared kicks and skewed the flux thresholds. Analysis
// only while wanted and foregrounded, backdrop 30 fps.

/// Band levels + onsets for the fluid backdrop, fed by the
/// current song's tap listener. Audio thread writes, main
/// thread snapshots; published values sit behind a lock the
/// audio side only ever tries, never waits on.
public final class AlohaFluidSpectrum: MusicAudioListener, @unchecked Sendable {
    public static let shared = AlohaFluidSpectrum()

    public struct Snapshot {
        public var levels: [Double]
        public var bassOnset: Double
        public var melodyOnset: Double
        public var live: Bool
    }

    private struct Published {
        var levels = [Float](repeating: 0, count: 6)
        var bass: Float = 0
        var melody: Float = 0
        var stamp: Double = 0
        /// When the pending onset peaks were published; Coda's
        /// mailbox drops peaks older than 0.15 s
        /// (AudioSpectrum.swift:162-189) so a late frame never
        /// pulses for a beat already heard.
        var onsetStamp: Double = 0
    }
    private let published = OSAllocatedUnfairLock(initialState: Published())
    /// Wanted = fluid skin visible; sampling = app foregrounded.
    private let gates = OSAllocatedUnfairLock(initialState: (wanted: false, sampling: true))

    func setWanted(_ wanted: Bool) {
        gates.withLock { $0.wanted = wanted }
        // Fresh calibrated state on open, like Coda's fresh
        // store per item (AudioSpectrum.swift:25-35): opening
        // the skin mid-song otherwise inherits the previous
        // song's adaptive windows/detectors/ring, so the first
        // seconds pulse against the wrong calibration.
        // Foreground resume goes through setSampling, not
        // here, and keeps its state as Coda's does.
        reset()
    }
    func setSampling(_ sampling: Bool) { gates.withLock { $0.sampling = sampling } }
    private var enabled: Bool {
        gates.withLockIfAvailable { $0.wanted && $0.sampling } ?? false
    }

    /// Latest 6 background levels and the onset peaks since
    /// the last snapshot (Coda `backgroundLevel`/`takeOnsets`,
    /// AudioSpectrum.swift:62-73). Not live until a tap sample
    /// with signal has arrived since the last reset (HLS, no
    /// tap); paused is the view's own `running` gate, as Coda.
    public func snapshot() -> Snapshot {
        let now = Self.uptime()
        return published.withLock { state in
            // Coda's liveFlag (AudioSpectrum.swift:617) stays
            // set once signal has been seen, until reset; a
            // freshness window here zeroed the bands in every
            // quiet passage longer than it, snapping the
            // backdrop to rest mid-song and dropping onsets.
            let live = state.stamp > 0
            let fresh = live && now - state.onsetStamp <= 0.15
            let snap = Snapshot(levels: live ? state.levels.map(Double.init)
                                             : [Double](repeating: 0, count: 6),
                                bassOnset: fresh ? Double(state.bass) : 0,
                                melodyOnset: fresh ? Double(state.melody) : 0,
                                live: live)
            state.bass = 0
            state.melody = 0
            return snap
        }
    }

    func reset() {
        published.withLock { $0 = Published() }
        stateLock.withLock { _ in resetState() }
    }

    private static func uptime() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
    }

    // MARK: Analysis state (audio thread; reset under lock)

    private let stateLock = OSAllocatedUnfairLock(initialState: 0)
    private static let fftSize = 1024
    private static let binCount = fftSize / 2
    /// Coda band edges + dB windows (AudioSpectrum.swift:386-398):
    /// 4 onset bands, then the 6 background bands.
    private static let bandEdges: [(low: Float, high: Float, floorDB: Float, ceilingDB: Float)] = [
        (60, 250, -44, -20), (250, 800, -46, -26),
        (800, 2_500, -62, -36), (2_500, 8_000, -72, -50),
        (40, 120, -44, -18), (120, 300, -44, -20),
        (300, 800, -46, -26), (800, 2_000, -60, -34),
        (2_000, 5_000, -68, -44), (5_000, 12_000, -76, -54),
    ]
    private var sampleRate = 44_100.0
    private var channelCount = 2
    private var interleaved = true
    private var ring = [Float](repeating: 0, count: fftSize)
    private var ringFill = 0
    private var blockSkip = 3
    private var blockCounter = 0
    private var window = [Float](repeating: 0, count: fftSize)
    private var mono = [Float](repeating: 0, count: fftSize)
    private var realp = [Float](repeating: 0, count: binCount)
    private var imagp = [Float](repeating: 0, count: binCount)
    private var magnitudes = [Float](repeating: 0, count: binCount)
    private var previous = [Float](repeating: 0, count: binCount)
    private var compressed = [Float](repeating: 0, count: binCount)
    private var levels = [Float](repeating: 0, count: 10)
    private var binLo = [Int](repeating: 1, count: 10)
    private var binHi = [Int](repeating: 1, count: 10)
    private var windowHiDB = [Float](repeating: 0, count: 10)
    private var windowLoDB = [Float](repeating: 0, count: 10)
    private var detectors = [OnsetDetector](repeating: OnsetDetector(), count: 4)
    private var pendingBass: Float = 0
    private var pendingMelody: Float = 0
    /// Song time the next tap buffer should start at; a jump
    /// (seek, dropped buffer) splices non-contiguous audio
    /// into the ring and fluxes against the pre-jump spectrum,
    /// firing false onsets. NaN until the first timed buffer.
    private var expectedStart = Double.nan
    private let fftSetup = vDSP_create_fftsetup(vDSP_Length(10), FFTRadix(kFFTRadix2))

    /// Spectral-flux onset detector (Coda
    /// `SpectrumOnsetDetector`, AudioSpectrum.swift:138-159).
    private struct OnsetDetector {
        var average: Float = 0
        var deviation: Float = 0
        var cooldown: Float = 0
        var primed = false
        mutating func advance(flux: Float, audible: Bool, delta: Float) -> Float {
            cooldown = max(0, cooldown - delta)
            guard primed else { primed = true; average = flux; return 0 }
            let threshold = max(0.012, average + deviation * 1.5)
            let onset = audible && cooldown == 0 && flux > threshold
                ? min(1, (flux - threshold) / max(0.05, threshold * 2)) : 0
            let coefficient = 1 - expf(-delta / 0.45)
            deviation += (abs(flux - average) - deviation) * coefficient
            average += (flux - average) * coefficient
            if onset > 0 { cooldown = 0.08 }
            return onset
        }
    }

    private init() {
        vDSP_hann_window(&window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
        resetState()
    }

    private func resetState() {
        ringFill = 0
        blockCounter = 0
        previous = [Float](repeating: 0, count: Self.binCount)
        levels = [Float](repeating: 0, count: 10)
        detectors = [OnsetDetector](repeating: OnsetDetector(), count: 4)
        pendingBass = 0
        pendingMelody = 0
        expectedStart = .nan
        let binWidth = Float(sampleRate) / Float(Self.fftSize)
        for i in 0..<10 {
            let band = Self.bandEdges[i]
            binLo[i] = max(1, Int(band.low / binWidth))
            binHi[i] = min(Self.binCount - 1, Int(band.high / binWidth))
            windowHiDB[i] = band.ceilingDB
            windowLoDB[i] = band.floorDB
        }
    }

    public func prepare(_ format: AudioStreamBasicDescription) {
        // Coda `adoptIfNeeded` (AudioSpectrum.swift:347-371):
        // re-seeding on every prepare would freeze the
        // adaptive windows and onset detectors at their
        // calibrated defaults whenever the listener re-attaches
        // (foreground resume, skin re-entry). Only a real
        // format change resets; a new track resets explicitly
        // in MusicSoundController.playing, like Coda's fresh
        // store per item (:25-35).
        stateLock.withLock { _ in
            let rate = format.mSampleRate > 0 ? format.mSampleRate : 44_100
            let channels = max(1, Int(format.mChannelsPerFrame))
            let inter = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
            guard rate != sampleRate || channels != channelCount
                    || inter != interleaved else { return }
            sampleRate = rate
            channelCount = channels
            interleaved = inter
            // Heat (Jack 2026-12-27 播音乐发热更厉害): a
            // 512-sample hop at 44.1 kHz ran the full FFT +
            // band/onset fold 86x a second, while the only
            // consumer (the fluid background) draws at
            // 30 fps. Analyzing every third hop (~29/s at
            // 44.1/48 kHz, scaled by rate) feeds the same
            // 30 fps draw; `analyze(hops:)` already scales
            // its attack/release/onset dt by the hop count,
            // so levels and pulses keep their timing.
            blockSkip = max(3, Int((sampleRate / 16_000).rounded()))
            resetState()
        }
    }

    public func add(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, start: Double) {
        guard enabled, frames > 0 else { return }
        let abl = UnsafeMutableAudioBufferListPointer(list)
        guard let first = abl.first, let raw = first.mData else { return }
        let src = raw.bindMemory(to: Float.self,
                                 capacity: Int(first.mDataByteSize) / MemoryLayout<Float>.size)
        let floatCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        let right = abl.count > 1 ? abl[1] : nil
        let rightSamples = right?.mData?.assumingMemoryBound(to: Float.self)
        let rightCount = right.map { Int($0.mDataByteSize) / MemoryLayout<Float>.size } ?? 0
        // Try-only lock, no allocation: a contended buffer is
        // dropped, the next one lands ~20 ms later.
        stateLock.withLockIfAvailable { _ in
            if start.isFinite {
                if expectedStart.isFinite,
                   abs(start - expectedStart) > 0.05 {
                    // Seek or dropped audio: drop the spliced
                    // ring and re-prime flux, keep the adapted
                    // windows/levels (same song, same loudness).
                    ringFill = 0
                    blockCounter = 0
                    previous = [Float](repeating: 0, count: Self.binCount)
                    detectors = [OnsetDetector](repeating: OnsetDetector(), count: 4)
                    pendingBass = 0
                    pendingMelody = 0
                }
                expectedStart = start + Double(frames) / sampleRate
            }
            let available = interleaved && channelCount > 1
                ? min(frames, floatCount / channelCount) : min(frames, floatCount)
            guard available > 0 else { return }
            for frame in 0..<available {
                var value: Float
                if interleaved && channelCount > 1 {
                    value = (src[frame * channelCount] + src[frame * channelCount + 1]) * 0.5
                } else if let rightSamples, frame < rightCount {
                    value = (src[frame] + rightSamples[frame]) * 0.5
                } else {
                    value = src[frame]
                }
                ring[ringFill] = value.isFinite ? value : 0
                ringFill += 1
                if ringFill == Self.fftSize {
                    // 512 hop, half-window overlap (Coda
                    // AudioSpectrum.swift:505-522): analyze,
                    // then keep the second half as the next
                    // window's first half.
                    blockCounter += 1
                    if blockCounter >= blockSkip {
                        let hops = blockCounter
                        blockCounter = 0
                        analyze(hops: hops)
                    }
                    ring.withUnsafeMutableBufferPointer { buffer in
                        memmove(buffer.baseAddress!,
                                buffer.baseAddress!.advanced(by: Self.fftSize / 2),
                                (Self.fftSize / 2) * MemoryLayout<Float>.size)
                    }
                    ringFill = Self.fftSize / 2
                }
            }
        }
    }

    /// One FFT over `ring`, folded into levels/onsets (Coda
    /// `SpectrumStore.analyze`, AudioSpectrum.swift:520-618).
    private func analyze(hops: Int) {
        guard let fftSetup else { return }
        let n = Self.fftSize
        vDSP_vmul(ring, 1, window, 1, &mono, 1, vDSP_Length(n))
        realp.withUnsafeMutableBufferPointer { realBuffer in
            imagp.withUnsafeMutableBufferPointer { imagBuffer in
                var split = DSPSplitComplex(realp: realBuffer.baseAddress!,
                                            imagp: imagBuffer.baseAddress!)
                mono.withUnsafeBufferPointer { monoBuffer in
                    monoBuffer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { ptr in
                        vDSP_ctoz(ptr, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, vDSP_Length(10), FFTDirection(FFT_FORWARD))
                magnitudes.withUnsafeMutableBufferPointer { magBuffer in
                    var splitOut = DSPSplitComplex(realp: realBuffer.baseAddress!,
                                                   imagp: imagBuffer.baseAddress!)
                    vDSP_zvabs(&splitOut, 1, magBuffer.baseAddress!, 1, vDSP_Length(Self.binCount))
                }
            }
        }
        var scale: Float = 1.0 / Float(2 * n)
        vDSP_vsmul(magnitudes, 1, &scale, &magnitudes, 1, vDSP_Length(Self.binCount))
        var gain: Float = 1000
        vDSP_vsmul(magnitudes, 1, &gain, &compressed, 1, vDSP_Length(Self.binCount))
        var binCount = Int32(Self.binCount)
        vvlog1pf(&compressed, compressed, &binCount)

        let dt = Float((n / 2) * hops) / Float(sampleRate)
        let attack = 1 - expf(-dt / 0.03)
        let release = 1 - expf(-dt / 0.16)
        let relax = 1.0 * dt
        let riseCoefficient = 1 - expf(-dt / 0.15)
        let fallCoefficient = 1 - expf(-dt / 0.5)
        pendingBass *= expf(-dt / 0.15)
        pendingMelody *= expf(-dt / 0.15)
        var sawSignal = false
        for i in 0..<10 {
            let lo = binLo[i], hi = binHi[i]
            guard hi >= lo else { continue }
            var sum: Float = 0
            for bin in lo...hi { sum += magnitudes[bin] }
            let mean = sum / Float(hi - lo + 1)
            if mean > 1e-7 { sawSignal = true }
            let db = 20 * log10f(max(mean, 1e-9))
            if i < 4 {
                var flux: Float = 0
                for bin in lo...hi { flux += max(0, compressed[bin] - previous[bin]) }
                flux /= Float(hi - lo + 1)
                let onset = detectors[i].advance(flux: flux, audible: db > -70, delta: dt)
                if i == 0 { pendingBass = max(pendingBass, onset) }
                if i == 1 || i == 2 { pendingMelody = max(pendingMelody, onset) }
            }
            var hiDB = windowHiDB[i], loDB = windowLoDB[i]
            if db > -95 {
                if db > hiDB { hiDB += (db - hiDB) * riseCoefficient } else { hiDB -= relax }
                if db < loDB { loDB += (db - loDB) * fallCoefficient } else { loDB += relax }
                if hiDB - loDB > 42 { loDB = hiDB - 42 }
                if hiDB - loDB < 6 {
                    let mid = (hiDB + loDB) * 0.5
                    hiDB = mid + 3
                    loDB = mid - 3
                }
            }
            windowHiDB[i] = hiDB
            windowLoDB[i] = loDB
            var target: Float = 0
            if hiDB > -70 {
                target = min(max((db - loDB) / (hiDB - loDB), 0), 1)
            }
            let coefficient = target > levels[i] ? attack : release
            levels[i] += (target - levels[i]) * coefficient
        }
        for bin in 0..<Self.binCount { previous[bin] = compressed[bin] }
        let bass = pendingBass, melody = pendingMelody
        let publishedNow = published.withLockIfAvailable { state -> Bool in
            // No allocation on the audio thread.
            if state.levels.count != 6 {
                state.levels = [Float](repeating: 0, count: 6)
            }
            for i in 0..<6 { state.levels[i] = levels[4 + i] }
            if bass > 0 || melody > 0 {
                let now = Self.uptime()
                if now - state.onsetStamp > 0.15 {
                    state.bass = 0
                    state.melody = 0
                }
                state.onsetStamp = now
            }
            state.bass = max(state.bass, bass)
            state.melody = max(state.melody, melody)
            if sawSignal { state.stamp = Self.uptime() }
            return true
        } ?? false
        if publishedNow { pendingBass = 0; pendingMelody = 0 }
    }
}

// MARK: - HLS fluid feed (no tap: decode the cache's parts)
//
// HLS items cannot be tapped (`MusicAudioTap.install`:
// AVFoundation lists no audio track for them), and Coda has
// no HLS audio path at all — its spectrum comes from its own
// decoder's frame filter (AudioPlaybackDeck.swift:116) and
// an untappable source rests at zero levels with the
// decorative flow (AudioSpectrum.swift:44-59 TapState,
// NowPlayingFluidBackground.swift:773-782). Aloha's HLS
// playback already fetches every segment once through the
// song-cache tee (`SongCachePlayback`: loopback proxy parts
// written to the cache folder, or a complete cached folder
// played locally), so those same part files — never a second
// download — are decoded here with AVAssetReader (the
// existing decode path, MusicLevellingMedia.swift:34-55 /
// AlohaAutoMixPlanner.swift:176-190) and fed into the same
// `AlohaFluidSpectrum` analysis (Coda bands/onsets above),
// paced by the item's own clock so levels/onsets land on
// the beat being heard. Segment timeline is the localized
// playlist's EXTINF order (`HLSPlaylist.localize`,
// AlohaCore/HLSPlaylist.swift:130-205).
//
// Stated gaps: with the song cache off an HLS stream plays
// direct and no parts land on disk, so the backdrop stays
// decorative, as Coda's untappable state does; AES-128 /
// FairPlay parts and MPEG-TS parts AVAssetReader cannot
// open are skipped segment by segment (packed ADTS AAC —
// YouTube's HLS audio, HLSPlaylist.swift:207-225 — and
// fMP4 with its init section decode); a part the proxy has
// not fetched yet waits, and one that never lands is
// skipped once playback is past it. Decoding runs only
// while the fluid skin is wanted and foregrounded
// (MusicSoundController owns start/stop), one segment of
// mono PCM in memory at a time.

/// Where an HLS item's already-fetched parts can be read:
/// the localized playlist text and the folder holding its
/// `parts/…`, resolved per segment because the cache folder
/// moves from partial to final when the copy commits.
struct AlohaHLSAnalysisSource: @unchecked Sendable {
    var playlistText: @Sendable () -> String?
    var folder: @Sendable () -> URL?

    /// A complete cached HLS folder played locally
    /// (`index.m3u8` + `parts/…`).
    static func localPlaylist(_ url: URL) -> AlohaHLSAnalysisSource {
        let folder = url.deletingLastPathComponent()
        return AlohaHLSAnalysisSource(
            playlistText: { try? String(contentsOf: url, encoding: .utf8) },
            folder: { folder })
    }
}

extension AlohaFluidSpectrum {
    /// Feed decoded mono PCM (the HLS feeder) through the
    /// same analysis the tap listener uses. `start` is the
    /// song time of the first sample, so a seek re-primes
    /// flux exactly as a tap discontinuity does.
    func feedPCM(_ samples: [Float], sampleRate: Double, start: Double) {
        guard !samples.isEmpty, sampleRate > 0 else { return }
        let format = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        prepare(format)
        samples.withUnsafeBufferPointer { buffer in
            var list = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: UInt32(samples.count * MemoryLayout<Float>.size),
                    mData: UnsafeMutableRawPointer(mutating: buffer.baseAddress)))
            add(&list, frames: samples.count, start: start)
        }
    }
}

/// Decodes an HLS item's cached parts just ahead of the
/// playhead and feeds them to `AlohaFluidSpectrum` at
/// playback pace. Owned by MusicSoundController; start/stop
/// follow the fluid skin's wanted/suspended gates.
final class AlohaHLSFluidFeeder: @unchecked Sendable {
    private weak var item: AVPlayerItem?
    private let source: AlohaHLSAnalysisSource
    private var task: Task<Void, Never>?

    init(item: AVPlayerItem, source: AlohaHLSAnalysisSource) {
        self.item = item
        self.source = source
    }

    func start() {
        guard task == nil else { return }
        task = Task(priority: .utility) { await self.run() }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private struct Segment {
        let name: String
        let start: Double
        let duration: Double
        let initName: String?
        var end: Double { start + duration }
    }

    private func run() async {
        guard let segments = await loadSegments() else { return }
        var fedUntil: Double?
        var lastNow: Double?
        var decoded: (index: Int, samples: [Float], rate: Double)?
        var undecodable: Set<Int> = []
        while !Task.isCancelled {
            guard let item else { return }
            let now = item.currentTime().seconds
            if now.isFinite {
                if fedUntil == nil { fedUntil = now }
                if let fed = fedUntil, now < fed - 0.3 || now - fed > 3 {
                    // Seek (or a long stall): re-prime like a
                    // tap discontinuity, feed from the new
                    // playhead.
                    AlohaFluidSpectrum.shared.reset()
                    fedUntil = now
                    decoded = nil
                }
                var budget = 1.0 // catch-up cap per tick
                feedLoop: while let fed = fedUntil, fed < now - 0.02, budget > 0 {
                    guard let index = segments.firstIndex(where: {
                        fed >= $0.start && fed < $0.end
                    }) else {
                        if let first = segments.first, fed < first.start {
                            fedUntil = first.start
                        }
                        break feedLoop
                    }
                    let segment = segments[index]
                    if undecodable.contains(index) {
                        fedUntil = segment.end
                        continue
                    }
                    if decoded?.index != index {
                        switch await decode(segment) {
                        case .samples(let samples, let rate):
                            decoded = (index, samples, rate)
                        case .missing:
                            // The proxy has not landed this
                            // part yet; wait for it, unless
                            // playback is already past it
                            // (candidate refused), then skip.
                            if now > segment.end + 1.5 {
                                fedUntil = segment.end
                                continue
                            }
                            break feedLoop
                        case .undecodable:
                            undecodable.insert(index)
                            fedUntil = segment.end
                            continue
                        }
                    }
                    guard let current = decoded else { break feedLoop }
                    let sliceEnd = min(now, segment.end, fed + budget)
                    let from = Int((fed - segment.start) * current.rate)
                    let to = Int((sliceEnd - segment.start) * current.rate)
                    let lo = max(0, min(from, current.samples.count))
                    let hi = max(lo, min(to, current.samples.count))
                    if hi > lo {
                        AlohaFluidSpectrum.shared.feedPCM(
                            Array(current.samples[lo..<hi]),
                            sampleRate: current.rate, start: fed)
                    }
                    budget -= sliceEnd - fed
                    fedUntil = sliceEnd
                    if sliceEnd >= segment.end { decoded = nil }
                }
            }
            // Paused, the playhead does not move and there
            // is nothing to feed: the 40 ms loop woke 25x a
            // second for as long as the fluid skin stayed
            // open on a paused song (Jack 2026-12-27
            // 点暂停了音乐仍发热). A still playhead sleeps
            // half a second; resume is picked up within
            // that, and the catch-up budget covers it.
            let still = lastNow != nil && lastNow == item.currentTime().seconds
            lastNow = item.currentTime().seconds
            try? await Task.sleep(for: .milliseconds(still ? 500 : 80))
        }
    }

    /// The localized playlist's segment timeline. Polls
    /// briefly: the proxy claims its cache candidate when
    /// the media playlist is first fetched, which can be
    /// after the item mounts.
    private func loadSegments() async -> [Segment]? {
        for _ in 0..<120 {
            if Task.isCancelled || item == nil { return nil }
            if let text = source.playlistText() {
                return Self.parse(text)
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return nil
    }

    private static func parse(_ text: String) -> [Segment]? {
        var segments: [Segment] = []
        var start = 0.0
        var pendingDuration: Double?
        var initName: String?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-KEY:") {
                // Encrypted parts cannot be decoded here.
                if !line.contains("METHOD=NONE") { return nil }
            } else if line.hasPrefix("#EXT-X-MAP:") {
                initName = uriAttribute(in: line)
            } else if line.hasPrefix("#EXTINF:") {
                pendingDuration = Double(String(
                    line.dropFirst("#EXTINF:".count)
                        .split(separator: ",").first ?? ""))
            } else if line.hasPrefix("#") {
                continue
            } else {
                let duration = pendingDuration ?? 0
                segments.append(Segment(name: line, start: start,
                                        duration: duration, initName: initName))
                start += duration
                pendingDuration = nil
            }
        }
        guard !segments.isEmpty, start > 0 else { return nil }
        return segments
    }

    private static func uriAttribute(in line: String) -> String? {
        guard let open = line.range(of: "URI=\""),
              let close = line.range(of: "\"", range: open.upperBound..<line.endIndex)
        else { return nil }
        return String(line[open.upperBound..<close.lowerBound])
    }

    private enum DecodeResult {
        case samples([Float], Double)
        case missing
        case undecodable
    }

    /// One part file decoded to mono Float32 at its native
    /// rate (MusicLevellingMedia.swift:34-55 settings, one
    /// channel: the spectrum mixes to mono anyway).
    private func decode(_ segment: Segment) async -> DecodeResult {
        guard let folder = source.folder() else { return .missing }
        let partURL = folder.appendingPathComponent(segment.name)
        guard FileManager.default.fileExists(atPath: partURL.path) else {
            return .missing
        }
        var assetURL = partURL
        var tempURL: URL?
        if let initName = segment.initName {
            // An fMP4 segment decodes only with its init
            // section in front of it.
            let initURL = folder.appendingPathComponent(initName)
            guard FileManager.default.fileExists(atPath: initURL.path) else {
                return .missing
            }
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("aloha-hls-fluid-\(UUID().uuidString).mp4")
            guard let initData = try? Data(contentsOf: initURL),
                  let partData = try? Data(contentsOf: partURL),
                  (try? (initData + partData).write(to: temp)) != nil
            else { return .undecodable }
            assetURL = temp
            tempURL = temp
        }
        defer {
            if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        }
        let asset = AVURLAsset(url: assetURL)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return .undecodable
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else { return .undecodable }
        reader.add(output)
        guard reader.startReading() else { return .undecodable }
        var samples: [Float] = []
        var rate = 0.0
        // One segment of PCM at a time; a pathological
        // single-segment song is capped, the rest of that
        // segment feeds silence rather than holding the
        // whole song in memory.
        let cap = 48_000 * 130
        while reader.status == .reading, samples.count < cap,
              let buffer = output.copyNextSampleBuffer() {
            if rate == 0,
               let description = CMSampleBufferGetFormatDescription(buffer),
               let format = CMAudioFormatDescriptionGetStreamBasicDescription(
                   description)?.pointee {
                rate = format.mSampleRate
            }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(
                    block, atOffset: 0, lengthAtOffsetOut: nil,
                    totalLengthOut: &length, dataPointerOut: &pointer)
                    == kCMBlockBufferNoErr, let pointer else { continue }
            let count = min(length / MemoryLayout<Float>.stride, cap - samples.count)
            samples.append(contentsOf: UnsafeBufferPointer(
                start: UnsafeRawPointer(pointer).assumingMemoryBound(to: Float.self),
                count: count))
            if Task.isCancelled {
                reader.cancelReading()
                return .missing
            }
        }
        guard rate > 0, !samples.isEmpty else { return .undecodable }
        return .samples(samples, rate)
    }
}
