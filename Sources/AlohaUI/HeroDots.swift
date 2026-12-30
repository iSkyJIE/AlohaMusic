// MARK: - The dot system (Yingxia `HeroCover` / `DotPatterns`, GPL-3.0)
//
// The player's loading animation: nine patterns of breathing dots, worked out once per dot on the CPU
// (`HeroDotGrid.levels`, fBm) and drawn here on a Canvas — NOT through the Metal `heroDots` shader.
// The shader path (`ShaderLibrary.heroDots`, `.colorEffect`) needs a `.metal` file in the plugin target
// and the framework's `default.metallib` to resolve at runtime inside the host; that path is unverified
// in a plugin framework and cannot be tested on this machine. The Canvas draws the same dots from the
// same CPU levels — radius 0.55pt to dotSize*pitch, opacity 0.1 to 1 with the level, the same Gaussian
// halo and the same edge/foot vignette (`HeroCover.metal`, `heroDots`) — so what the listener sees is
// the design's dots, only the rasterizer differs. The studio waveform already draws its dots this way
// (`MusicPlayerSkins.swift`, `StudioWaveformView`).
//
// What lives here: the patterns and their tuning (`DotPattern`, `DotTuning`), the loading style
// (`LoadingStyle`), the grid and its levels (`HeroDotGrid`, incl. all nine patterns' formulas), and the
// three places the dots appear — the wait field (`BreathingField`), the small busy mark
// (`BreathingDots`), the glass panel's cover dots (`GlassDotField`) and the turntable room's dots
// (`TurntableDots`). The pattern/reveal titles and the Settings tuning UI land with 1.0.102, which
// builds the Loading Animation row; this file carries only the numbers that row will tune.

import SwiftUI

/// Whether this device can run the dot shaders. Yingxia gates the dots on Metal 3 only on macOS, where
/// an old Intel GPU's driver aborted the app (`#5551`, `#5553`); other platforms keep the dots.
/// This file is iOS-only, so the answer is always true — kept as a value (not inlined) because
/// `LoadingStyle.isClassic` and the dot views ask it, as in Yingxia (`HeroCover.swift:10-16`).
enum DotShaders {
    static let supported = true
}

/// The design's numbers for the dots (`HeroCoverLook`, `HeroCover.swift:22-50`): only the ones the
/// waiting dots use. The reveal's numbers (zoom, bend, dispersion, grace, fade-in, ease) belong to
/// `heroReveal`, which this plugin does not draw.
enum HeroCoverLook {
    /// Dot spacing in points, and a dot's largest radius as a share of it.
    static let pitch: Float = 20
    static let dotSize: Float = 0.15
    /// Points per noise cell.
    static let noiseScale: Float = 180
    /// The breathing clock's speed.
    static let breathing: Double = 1
    /// The halo round lit dots, 0 to 1.
    static let dotGlow: Float = 0.40
}

/// The player's loading animation (Settings › Playback › Loading Animation): nine patterns of breathing
/// dots fill the picture while a video gets ready. A pattern's level is worked out once per dot on the
/// CPU (`HeroDotGrid.levels`), never per pixel (`DotPatterns.swift:3-9`).
enum DotPattern: String, CaseIterable, Identifiable, Sendable {
    case ripple, breath, helix, grain, spiral, smoke, plasma, lightBand, snowflakes

    static let key = "player.loadingPattern"
    static let standard = DotPattern.breath
    static var current: DotPattern { DotPattern(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? standard }

    var id: String { rawValue }

    /// Yingxia DotPatterns.swift:18-30.
    var title: String {
        switch self {
        case .ripple: L.string("settings.loading.pattern.ripple")
        case .breath: L.string("settings.loading.pattern.breath")
        case .helix: L.string("settings.loading.pattern.helix")
        case .grain: L.string("settings.loading.pattern.grain")
        case .spiral: L.string("settings.loading.pattern.spiral")
        case .smoke: L.string("settings.loading.pattern.smoke")
        case .plasma: L.string("settings.loading.pattern.plasma")
        case .lightBand: L.string("settings.loading.pattern.lightBand")
        case .snowflakes: L.string("settings.loading.pattern.snowflakes")
        }
    }

    /// The reveal that suits it (Yingxia DotPatterns.swift:33-45).
    var reveal: DotReveal {
        switch self {
        case .ripple: .lens
        case .breath: .halftone
        case .helix: .unzip
        case .grain: .denoise
        case .spiral: .spiralWipe
        case .smoke: .dissolve
        case .plasma: .interference
        case .lightBand: .stream
        case .snowflakes: .cellBloom
        }
    }

    // Each pattern's own defaults from the design.
    var pitch: Float {
        switch self {
        case .helix: 18
        case .grain: 16
        case .snowflakes: 15
        default: 20
        }
    }
    var dotSize: Float {
        switch self {
        case .grain: 0.13
        case .snowflakes: 0.14
        default: 0.15
        }
    }
    var noiseScale: Float {
        switch self {
        case .smoke: 220
        case .plasma: 200
        default: 180
        }
    }
    var breathing: Double {
        switch self {
        case .ripple: 0.9
        case .helix, .lightBand: 1.1
        case .spiral, .smoke: 1.2
        default: 1
        }
    }
    var revealTime: TimeInterval {
        switch self {
        case .breath, .smoke, .ripple, .plasma: 1.6
        case .snowflakes, .grain: 1.8
        case .lightBand: 1.3
        case .spiral: 1.5
        case .helix: 1.4
        }
    }
}

/// How the player comes in through the dots (Yingxia
/// DotPatterns.swift:91-117, `DotReveal`): nine reveals,
/// each pattern's own unless one is chosen in Settings
/// (empty choice = Matching Pattern). Yingxia opens its
/// waiting layer onto the video with the `dotLeave`
/// shader (HeroCover.metal:180-285); Aloha draws the
/// same opening shapes as a Canvas mask (`DotLeaveMask`
/// below), the rasterizer adaptation this file already
/// makes for the dots themselves.
enum DotReveal: String, CaseIterable, Identifiable, Sendable {
    case lens, halftone, unzip, denoise, spiralWipe, dissolve, interference, stream, cellBloom

    /// Empty: the pattern's own (`DotPattern.reveal`).
    static let key = "player.loadingReveal"
    static func current(for pattern: DotPattern, choice: String) -> DotReveal { DotReveal(rawValue: choice) ?? pattern.reveal }
    static func current(for pattern: DotPattern) -> DotReveal {
        DotReveal(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? pattern.reveal
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lens: L.string("settings.loading.reveal.lens")
        case .halftone: L.string("settings.loading.reveal.halftone")
        case .unzip: L.string("settings.loading.reveal.unzip")
        case .denoise: L.string("settings.loading.reveal.denoise")
        case .spiralWipe: L.string("settings.loading.reveal.spiralWipe")
        case .dissolve: L.string("settings.loading.reveal.dissolve")
        case .interference: L.string("settings.loading.reveal.interference")
        case .stream: L.string("settings.loading.reveal.stream")
        case .cellBloom: L.string("settings.loading.reveal.cellBloom")
        }
    }
}

/// A pattern's numbers, the rows of the design's panel that the player can use: the pattern's own
/// defaults, with whatever was tuned in Settings › Playback › Loading Animation on top, saved per
/// pattern as JSON under `key` ({"breath": {"pitch": 22}}). Zoom, blur, edge bend and colour split
/// don't apply: AVKit draws the video itself (`DotPatterns.swift:141-147`).
struct DotTuning: Equatable {
    /// The breathing clock's speed, 1 = 100 %.
    var breathing: Double
    /// Seconds.
    var revealTime: Double
    /// Dot spacing in the design's pixels (see `frameScale`).
    var pitch: Double
    /// A dot's largest radius as a share of the spacing.
    var dotSize: Double
    /// Design pixels per noise cell.
    var noiseScale: Double
    /// The halo round lit dots, 0 to 1.
    var dotGlow: Double

    static let key = "player.loadingTuning"

    /// The design's numbers are for a 600-pixel-wide frame, about 30 dots across; a picture of another width scales
    /// them, so a phone's player shows the design's density rather than fewer, bigger dots. Kept between 0.6 and 2.
    nonisolated static func frameScale(_ width: CGFloat) -> Double { min(max(Double(width) / 600, 0.6), 2) }

    enum Knob: String, CaseIterable, Identifiable {
        case breathing, revealTime, pitch, dotSize, noiseScale, dotGlow
        var id: String { rawValue }

        /// Yingxia DotPatterns.swift:166-175.
        var title: String {
            switch self {
            case .breathing: L.string("settings.loading.knob.breathing")
            case .revealTime: L.string("settings.loading.knob.revealTime")
            case .pitch: L.string("settings.loading.knob.pitch")
            case .dotSize: L.string("settings.loading.knob.dotSize")
            case .noiseScale: L.string("settings.loading.knob.noiseScale")
            case .dotGlow: L.string("settings.loading.knob.dotGlow")
            }
        }

        /// Yingxia DotPatterns.swift:199-205.
        func format(_ value: Double) -> String {
            switch self {
            case .breathing, .dotSize, .dotGlow: value.formatted(.percent.precision(.fractionLength(0)))
            case .revealTime: (value * 1000).formatted(.number.precision(.fractionLength(0)).grouping(.never)) + " ms"
            case .pitch, .noiseScale: value.formatted(.number.precision(.fractionLength(0))) + " px"
            }
        }

        /// The design's ranges.
        var range: ClosedRange<Double> {
            switch self {
            case .breathing: 0...3
            case .revealTime: 0.4...3
            case .pitch: 12...36
            case .dotSize: 0.05...0.3
            case .noiseScale: 80...360
            case .dotGlow: 0...1
            }
        }

        var step: Double {
            switch self {
            case .breathing, .dotGlow: 0.05
            case .revealTime: 0.05
            case .pitch: 1
            case .dotSize: 0.01
            case .noiseScale: 5
            }
        }

        fileprivate var path: WritableKeyPath<DotTuning, Double> {
            switch self {
            case .breathing: \.breathing
            case .revealTime: \.revealTime
            case .pitch: \.pitch
            case .dotSize: \.dotSize
            case .noiseScale: \.noiseScale
            case .dotGlow: \.dotGlow
            }
        }
    }

    subscript(knob: Knob) -> Double {
        get { self[keyPath: knob.path] }
        set { self[keyPath: knob.path] = min(max(newValue, knob.range.lowerBound), knob.range.upperBound) }
    }

    /// The design's defaults for `pattern`.
    static func standard(_ pattern: DotPattern) -> DotTuning {
        DotTuning(breathing: pattern.breathing, revealTime: pattern.revealTime, pitch: Double(pattern.pitch),
                  dotSize: Double(pattern.dotSize), noiseScale: Double(pattern.noiseScale), dotGlow: Double(HeroCoverLook.dotGlow))
    }

    static func current(_ pattern: DotPattern) -> DotTuning {
        saved(pattern, in: UserDefaults.standard.string(forKey: key) ?? "")
    }

    static func saved(_ pattern: DotPattern, in json: String) -> DotTuning {
        var tuning = standard(pattern)
        for (name, value) in table(json)[pattern.rawValue] ?? [:] {
            if let knob = Knob(rawValue: name) { tuning[knob] = value }
        }
        return tuning
    }

    /// `json` with `pattern`'s values set to `tuning` (only those off the defaults kept), or back to its defaults.
    static func storing(_ tuning: DotTuning?, for pattern: DotPattern, in json: String) -> String {
        var all = table(json)
        let standard = standard(pattern)
        var changed: [String: Double] = [:]
        if let tuning {
            for knob in Knob.allCases where abs(tuning[knob] - standard[knob]) > 0.0001 { changed[knob.rawValue] = tuning[knob] }
        }
        all[pattern.rawValue] = changed.isEmpty ? nil : changed
        guard !all.isEmpty, let data = try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func table(_ json: String) -> [String: [String: Double]] {
        guard !json.isEmpty, let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else { return [:] }
        return object as? [String: [String: Double]] ?? [:]
    }
}

/// The loading look across the app (Settings › Playback › Loading Animation › Style): the breathing dots, or Classic,
/// the spinners and plain fades from before them, for anyone who would rather not have the dots. Classic covers every
/// place the dots went: the player's wait and how it leaves, the watch page's player, the Mac's loading card and the
/// heroes' covers on Watch Now and Discover (`DotPatterns.swift:121-129`).
enum LoadingStyle: String, CaseIterable, Identifiable {
    case dots, classic
    static let key = "loadingStyle"
    var id: String { rawValue }
    /// Yingxia DotPatterns.swift:131-136.
    var title: String {
        switch self {
        case .dots: L.string("settings.loading.style.dots")
        case .classic: L.string("settings.loading.style.classic")
        }
    }
    /// Classic as chosen, or as forced where the dot shaders cannot run (`DotShaders`, #5551): every place
    /// the dots went already asks this, so the whole app falls back together. The stored choice is untouched.
    static var isClassic: Bool { !DotShaders.supported || UserDefaults.standard.string(forKey: key) == classic.rawValue }
}

/// Aloha's loading mark everywhere (Jack 2026-12-14
/// premises; 2026-12-22: the loading animation must use
/// the pattern chosen in Settings): the Settings choice
/// — the chosen pattern's breathing dots (`BreathingDots`
/// reads `DotPattern.current` + its tuning, as the wait
/// field does, Yingxia `PlaybackWaitView.swift:60,150`)
/// or Classic spinner (`LoadingStyle.isClassic`,
/// DotPatterns.swift:121-136) — dyed the colour theme's
/// accent unless the caller passes its own colour (a
/// dark player ground, a white button). Observes the
/// style and theme keys so a Settings change applies at
/// once, as `AlohaBrowseLoading` does. The theme is read
/// from the same `aloha.*` defaults the settings store
/// persists to (`PluginSettingsStore.colorThemeKey`;
/// preferences are `UserDefaults.standard` in both the
/// IPA and the plugin, `App/AppEnvironment.swift:14`),
/// so a caller with no settings in scope still gets the
/// theme accent instead of the system spinner grey.
struct AlohaLoadingMark: View {
    var size: CGFloat = 28
    var color: Color? = nil
    @AppStorage(LoadingStyle.key) private var loadingStyle = LoadingStyle.dots.rawValue
    @AppStorage(PluginSettingsStore.colorThemeKey) private var colorThemeRaw = ""

    private var resolvedColor: Color {
        if let color { return color }
        var settings = PluginSettings()
        if !colorThemeRaw.isEmpty { settings.colorTheme = colorThemeRaw }
        if let custom = UserDefaults.standard.object(forKey: PluginSettingsStore.customThemeColorsKey) as? [String: String] {
            settings.customThemeColors = custom
        }
        return settings.themeAccent
    }

    var body: some View {
        if LoadingStyle.isClassic {
            ProgressView().tint(resolvedColor)
                .frame(width: size, height: size)
        } else {
            BreathingDots(size: size, color: resolvedColor)
        }
    }
}

/// Dots over a box: one per `pitch`, centred in the box (`HeroCover.swift:73-121`).
struct HeroDotGrid {
    let box: CGSize
    let pitch: Float
    let noiseScale: Float
    let cols: Int
    let rows: Int
    let originX: Float
    let originY: Float

    init(box: CGSize, pitch: Float = HeroCoverLook.pitch, noiseScale: Float = HeroCoverLook.noiseScale) {
        self.box = box
        self.pitch = pitch
        self.noiseScale = noiseScale
        let width = Float(max(box.width, 1)), height = Float(max(box.height, 1))
        // Only as many dots as fit with half a pitch to spare at each edge, so none is cut off by the box.
        let margin = pitch * 0.5
        cols = max(1, Int((width - 2 * margin) / pitch) + 1)
        rows = max(1, Int((height - 2 * margin) / pitch) + 1)
        originX = (width - Float(cols - 1) * pitch) / 2
        originY = (height - Float(rows - 1) * pitch) / 2
    }

    /// Each dot's level, 0 to 1, at breathing time `time`: smoothstep(low, high, fBm).
    func values(time: Float, low: Float = 0.28, high: Float = 0.74) -> [Float] {
        let inverse = 1 / noiseScale, z = time * 0.32, span = high - low
        var levels = [Float](repeating: 0, count: cols * rows)
        levels.withUnsafeMutableBufferPointer { buffer in
            var index = 0
            for row in 0..<rows {
                let y = (originY + Float(row) * pitch) * inverse
                for col in 0..<cols {
                    let x = (originX + Float(col) * pitch) * inverse
                    let s = min(max((HeroNoise.fbm(x, y, z) - low) / span, 0), 1)
                    buffer[index] = s * s * (3 - 2 * s)
                    index += 1
                }
            }
        }
        return levels
    }

    /// Each dot's level, 0 to 1, in `pattern` at breathing time `t` (seconds): the design's formulas, once per dot
    /// (`DotPatterns.swift`, `HeroDotGrid.levels`).
    func levels(_ pattern: DotPattern, time t: Float) -> [Float] {
        let width = Float(box.width), height = Float(box.height), cx = width / 2, cy = height / 2
        let inverse = 1 / noiseScale, z = t * 0.32
        // The helix's units: the design's box was 306 high.
        let unit = max(height, 1) / 306
        // Snowflakes: one flake to a square, one grain of snow to a smaller one.
        let flakeCell = max(0.27 * height, 11 * pitch), grainCell = 0.4 * flakeCell
        var levels = [Float](repeating: 0, count: cols * rows)
        levels.withUnsafeMutableBufferPointer { buffer in
            var index = 0
            for row in 0..<rows {
                let py = originY + Float(row) * pitch
                for col in 0..<cols {
                    let px = originX + Float(col) * pitch
                    let n = HeroNoise.fbm(px * inverse, py * inverse, z)
                    let v: Float
                    switch pattern {
                    case .breath:
                        v = Self.smoothstep(0.28, 0.74, n)
                    case .ripple:
                        let r = hypotf(px - cx, py - cy) * inverse
                        let wave = 0.5 + 0.5 * sinf(r * 5.2 * .pi / 2 - 2.6 * t)
                        v = Self.smoothstep(0.15, 0.85, Self.mix(n, wave, 0.6) * (0.55 + 0.6 * n))
                    case .helix:
                        v = max(Self.helix(px: px, py: py, cy: cy, unit: unit, pitch: pitch, t: t, col: col), 0.12 * n)
                    case .grain:
                        // Each dot eases from one random level to the next, about 2.5 times a second, on its own offset.
                        let offset = HeroNoise.lattice(Int32(col), Int32(row), 7)
                        let clock = t * 2.5 + offset * 9
                        let step = clock.rounded(.down), f = clock - step
                        let from = HeroNoise.lattice(Int32(col), Int32(row), Int32(step) &+ 11)
                        let to = HeroNoise.lattice(Int32(col), Int32(row), Int32(step) &+ 12)
                        v = Self.mix(Self.smoothstep(0.28, 0.74, n), from + (to - from) * f * f * (3 - 2 * f), 0.42)
                    case .spiral:
                        let dx = px - cx, dy = py - cy
                        let arms = 0.5 + 0.5 * sinf(3 * atan2f(dy, dx) + 5.5 * hypotf(dx, dy) * inverse - 2.2 * t)
                        v = Self.smoothstep(0.12, 0.85, Self.mix(n, arms, 0.55) * (0.6 + 0.5 * n))
                    case .smoke:
                        // The noise read at a point pushed far by more noise, all drifting one way, so it streams.
                        let qx = px * inverse, qy = py * inverse, driftX = 0.22 * t, driftY = -0.1 * t, slow = t * 0.05
                        let wx = HeroNoise.fbm(qx * 1.1 + driftX, qy * 1.1 + driftY, slow)
                        let wy = HeroNoise.fbm(qx * 1.1 + driftX + 5.2, qy * 1.1 + driftY + 5.2, slow)
                        v = Self.smoothstep(0.34, 0.7, HeroNoise.fbm(qx + 4 * (wx - 0.5) + 1.6 * driftX, qy + 4 * (wy - 0.5) + 1.6 * driftY, slow))
                    case .plasma:
                        let x = px * inverse, y = py * inverse, r = hypotf(px - cx, py - cy) * inverse
                        let sum = sinf(2.6 * x + 0.9 * t) + sinf(3.1 * y - 1.1 * t) + sinf(2.2 * (x + y) + 0.7 * t) + sinf(4.4 * r - 1.5 * t)
                        v = Self.smoothstep(0.2, 0.8, Self.mix(0.5 + 0.125 * sum, n, 0.35))
                    case .lightBand:
                        // A band sweeping diagonally across every 3.3 s over half-strength noise.
                        let along = (px / max(width, 1) + py / max(height, 1)) / 2
                        let phase = t / 3.3
                        let centre = -0.25 + 1.5 * (phase - phase.rounded(.down))
                        let band = expf(-powf((along - centre) / 0.15, 2))
                        v = min(1, max(band, 0.5 * Self.smoothstep(0.28, 0.74, n)))
                    case .snowflakes:
                        v = max(Self.snowflake(px: px, py: py, t: t, cell: flakeCell, pitch: pitch),
                                Self.snowGrain(px: px, py: py, t: t, cell: grainCell, pitch: pitch), 0.12 * n)
                    }
                    buffer[index] = v
                    index += 1
                }
            }
        }
        return levels
    }

    @inline(__always) static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let s = min(max((x - a) / (b - a), 0), 1)
        return s * s * (3 - 2 * s)
    }
    @inline(__always) static func mix(_ a: Float, _ b: Float, _ k: Float) -> Float { a + (b - a) * k }

    /// Two strands lying across the box and turning, the nearer brighter, with base pairs on every second column. A
    /// strand is at least 0.6 of a dot apart thick, or most columns' dots miss it and it reads as scattered dots.
    private static func helix(px: Float, py: Float, cy: Float, unit: Float, pitch: Float, t: Float, col: Int) -> Float {
        let phase = px / (44 * unit) - 1.8 * t
        let reach = 72 * unit * sinf(phase), depth = cosf(phase)
        let width = max(10 * unit, 0.6 * pitch)
        let first = expf(-powf((py - (cy + reach)) / width, 2)) * (0.6 + 0.4 * depth)
        let second = expf(-powf((py - (cy - reach)) / width, 2)) * (0.6 - 0.4 * depth)
        var rung: Float = 0
        if col % 2 == 0, abs(py - cy) < abs(reach) - width * 0.5 { rung = 0.35 }
        return max(first, second, rung)
    }

    /// Six-armed flakes, each arm with a branch at half its length, turning slowly as they fall with a little sway. The
    /// angle is folded into a twelfth of a turn, so one arm and its branch make all six.
    private static func snowflake(px: Float, py: Float, t: Float, cell: Float, pitch: Float) -> Float {
        let y = py - 18 * t
        let ci = Int32((px / cell).rounded(.down)), cj = Int32((y / cell).rounded(.down))
        var best: Float = 0
        for dj: Int32 in -1...1 {
            for di: Int32 in -1...1 {
                let i = ci &+ di, j = cj &+ dj
                let h1 = HeroNoise.lattice(i, j, 21), h2 = HeroNoise.lattice(i, j, 22), h3 = HeroNoise.lattice(i, j, 23)
                let h4 = HeroNoise.lattice(i, j, 24), h5 = HeroNoise.lattice(i, j, 25)
                let fx = (Float(i) + 0.2 + 0.6 * h1) * cell + 6 * sinf(t * 0.7 + h3 * 6.283)
                let fy = (Float(j) + 0.2 + 0.6 * h2) * cell
                // At least four dots long, or a flake reads as a blob.
                let arm = max((0.37 + 0.13 * h4) * cell, 4 * pitch)
                let dx = px - fx, dy = y - fy
                let r = hypotf(dx, dy)
                if r > arm + pitch { continue }
                let turn = t * 0.25 * (h5 - 0.5) * 2 + h3 * 6.283
                var angle = atan2f(dy, dx) - turn
                let sixth = Float.pi / 3
                angle -= sixth * (angle / sixth).rounded(.down)
                if angle > sixth / 2 { angle = sixth - angle }
                let qx = r * cosf(angle), qy = r * sinf(angle)
                // The arm, from the centre along x.
                var d = qx < 0 ? r : (qx > arm ? hypotf(qx - arm, qy) : abs(qy))
                // Its branch, from half way out at 60°.
                let bx = qx - arm / 2, by = qy, along = bx * 0.5 + by * 0.866, branch = arm * 0.32
                let clamped = min(max(along, 0), branch)
                d = min(d, hypotf(bx - clamped * 0.5, by - clamped * 0.866))
                best = max(best, expf(-powf(d / (0.55 * pitch), 2)))
            }
        }
        return best
    }

    /// Single-dot snow behind the flakes, falling twice as fast, at 35 to 60% brightness.
    private static func snowGrain(px: Float, py: Float, t: Float, cell: Float, pitch: Float) -> Float {
        let y = py - 36 * t
        let ci = Int32((px / cell).rounded(.down)), cj = Int32((y / cell).rounded(.down))
        let gx = (Float(ci) + HeroNoise.lattice(ci, cj, 31)) * cell, gy = (Float(cj) + HeroNoise.lattice(ci, cj, 32)) * cell
        return hypotf(px - gx, y - gy) < pitch * 0.71 ? 0.35 + 0.25 * HeroNoise.lattice(ci, cj, 33) : 0
    }
}

// MARK: - Canvas rasterizer (the `heroDots` shader, `HeroCover.metal`, drawn here)
//
// A dot's radius runs 0.55pt to dotSize*pitch with its level, its opacity 0.1 to 1; a soft halo (a Gaussian
// of 0.3 pitch, strength level squared) is summed over the dot's own cell and its eight neighbours so halos
// cross cells cleanly. Dots dim within a few dots of the box's edges (8 to 72pt at the heroes' 20pt pitch),
// and with `foot` fade at the box's foot as a hero's cover fades into the page. The shader works per pixel;
// this draws the same two shapes per dot on a Canvas — a radial-gradient halo (the Gaussian, sampled at
// 0/1/2/3 sigma) and a disc — which is what the eye sees. Canvas antialiases the discs, so the shader's
// `pixel` term has no equivalent here.

/// A dot field from CPU-computed levels, in `ink`.
struct DotFieldView: View {
    let grid: HeroDotGrid
    let levels: [Float]
    /// A dot's largest radius as a share of the spacing.
    var dotSize: Float = HeroCoverLook.dotSize
    /// The halo round lit dots, 0 to 1.
    var glow: Float = HeroCoverLook.dotGlow
    /// The dots fade at the box's foot, as a hero fades into the page.
    var foot: Bool = true
    var ink: Color = Color(white: 0.949)

    var body: some View {
        Canvas { context, _ in
            let pitch = CGFloat(grid.pitch)
            for row in 0..<grid.rows {
                for col in 0..<grid.cols {
                    let v = levels[row * grid.cols + col]
                    guard v > 0 else { continue }
                    let cx = CGFloat(grid.originX + Float(col) * grid.pitch)
                    let cy = CGFloat(grid.originY + Float(row) * grid.pitch)
                    let vignette = Self.vignette(x: Float(cx), y: Float(cy), box: grid.box, pitch: grid.pitch, foot: foot)
                    guard vignette > 0 else { continue }
                    // The halo: a Gaussian of 0.3 pitch, strength level squared.
                    let haloAlpha = Double(glow * 0.5 * v * v * vignette)
                    if haloAlpha > 0.003 {
                        let radius = 0.9 * pitch
                        let stops: [Gradient.Stop] = [
                            .init(color: ink.opacity(haloAlpha), location: 0),
                            .init(color: ink.opacity(haloAlpha * 0.61), location: 0.33),
                            .init(color: ink.opacity(haloAlpha * 0.14), location: 0.67),
                            .init(color: .clear, location: 1),
                        ]
                        context.fill(Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)),
                                     with: .radialGradient(Gradient(stops: stops), center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: radius))
                    }
                    // The disc: radius 0.55pt to dotSize*pitch, opacity 0.1 to 1 with the level.
                    let radius = CGFloat(0.55 + (dotSize * grid.pitch - 0.55) * v)
                    let alpha = Double((0.1 + 0.9 * v) * vignette)
                    context.fill(Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(ink.opacity(alpha)))
                }
            }
        }
    }

    /// Dots dim within a few dots of the box's edges, and with `foot` fade at its foot
    /// (`HeroCover.metal`, `hero::vignette`).
    static func vignette(x: Float, y: Float, box: CGSize, pitch: Float, foot: Bool) -> Float {
        let edge = min(min(x, y), min(Float(box.width) - x, Float(box.height) - y))
        let fade: Float = foot ? 1 - HeroDotGrid.smoothstep(0.72, 1.0, y / Float(max(box.height, 1))) : 1
        return (0.45 + 0.55 * HeroDotGrid.smoothstep(0.4 * pitch, 3.6 * pitch, edge)) * fade
    }
}

/// A pattern's dots across any box: the player's picture while a video gets ready, and the previews in Settings.
/// `shrink` draws it as a miniature: laid out at the box's size divided by it and scaled down to fit, so a small
/// preview shows as much of the pattern as a player's picture does (`DotPatterns.swift`, `BreathingField`).
struct BreathingField: View {
    var pattern: DotPattern = .standard
    /// The pattern's numbers; by default as tuned in Settings.
    var tuning: DotTuning? = nil
    var shrink: CGFloat = 1
    /// Frames a second at most; the previews in Settings run nine at once.
    var rate: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    /// The breathing clock: where it stood at `clock`, so a change of speed carries on from there instead of jumping.
    @State private var clock = Date()
    @State private var clockTime: Double = 0

    var body: some View {
        // Where the shaders cannot run the field is simply absent (the Settings previews go blank there too).
        if DotShaders.supported { field }
    }

    @ViewBuilder private var field: some View {
        let tuning = self.tuning ?? .current(pattern)
        GeometryReader { proxy in
            let box = CGSize(width: proxy.size.width / shrink, height: proxy.size.height / shrink)
            let scale = DotTuning.frameScale(box.width)
            let grid = HeroDotGrid(box: box, pitch: Float(tuning.pitch * scale), noiseScale: Float(tuning.noiseScale * scale))
            // Capped at 30 fps like every other dot field
            // (heat, Jack 2026-12-26): uncapped, the wait
            // field re-ran its shader grid at display
            // rate — 120 Hz on ProMotion — for a slow
            // breathing pattern.
            TimelineView(.animation(minimumInterval: 1 / (rate ?? 30), paused: reduceMotion || scenePhase != .active)) { context in
                // A still pattern with Reduce Motion: a moment in, where every pattern has something to show.
                let time = reduceMotion ? 2.4 : Float(clockTime + context.date.timeIntervalSince(clock) * tuning.breathing)
                DotFieldView(grid: grid, levels: grid.levels(pattern, time: time),
                             dotSize: Float(tuning.dotSize), glow: Float(tuning.dotGlow), foot: false)
                    .frame(width: box.width, height: box.height)
                    .scaleEffect(shrink, anchor: .topLeading)
            }
        }
        .onChange(of: tuning.breathing) { old, _ in
            let now = Date()
            clockTime += now.timeIntervalSince(clock) * old
            clock = now
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The player's loading mark in place of a spinner: a small round field of dots in the pattern chosen in
/// Settings › Playback › Loading Animation, with that pattern's tuning, a little faster than the wait field
/// so it always reads as busy (Jack 2026-12-22: the loading animation must use the set pattern; Yingxia's
/// small mark is generic fBm, `HeroCover.swift:144`, only its wait field takes the pattern,
/// `PlaybackWaitView.swift:60,150` — Aloha's mark follows Jack's rule instead). 30 frames a second and a
/// few dozen dots: next to nothing. (The `dotTile` shader's numbers — radius 0.12 to 0.36 of the pitch,
/// opacity 0.2 to 1, fading to the round rim, halo 0.25 — drawn on a Canvas here; the tuning scales pitch,
/// noise, dot size and glow by its ratio to the pattern's defaults, so an untuned pattern draws as before.)
struct BreathingDots: View {
    var size: CGFloat = 18
    /// The dots' colour; by default white in Dark Mode and near-black in light.
    var color: Color? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(DotPattern.key) private var patternRaw = DotPattern.standard.rawValue
    @AppStorage(DotTuning.key) private var tunings = ""
    @State private var clock = Date()

    var body: some View {
        if !DotShaders.supported {
            ProgressView().controlSize(.small).frame(width: size, height: size).accessibilityHidden(true)
        } else {
            dots
        }
    }

    @ViewBuilder private var dots: some View {
        let pattern = DotPattern(rawValue: patternRaw) ?? .standard
        let tuning = DotTuning.saved(pattern, in: tunings)
        // About six dots across, and one noise cell to a little more than the mark, so it shows a patch or two at once.
        let pitch = min(max(Float(size) / 5.5 * Float(tuning.pitch / Double(pattern.pitch)), Float(size) / 8), Float(size) / 3.5)
        let noiseScale = Float(size) * 0.55 * Float(tuning.noiseScale / Double(pattern.noiseScale))
        let grid = HeroDotGrid(box: CGSize(width: size, height: size), pitch: pitch, noiseScale: noiseScale)
        let ink = color ?? (colorScheme == .dark ? .white : Color(white: 0.1))
        let dotScale = Float(tuning.dotSize / Double(pattern.dotSize))
        let haloScale = Float(tuning.dotGlow / Double(HeroCoverLook.dotGlow))
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || scenePhase != .active)) { context in
            // A still pattern with Reduce Motion: a moment in, where every pattern has something to show
            // (as `BreathingField`).
            let time = reduceMotion ? 2.4 : Float(context.date.timeIntervalSince(clock) * 2.2 * tuning.breathing)
            let levels = grid.levels(pattern, time: time)
            Canvas { ctx, _ in
                let pitch = CGFloat(grid.pitch)
                let mid = CGPoint(x: size / 2, y: size / 2)
                let rim = 0.5 * min(size, size)
                for row in 0..<grid.rows {
                    for col in 0..<grid.cols {
                        let v = levels[row * grid.cols + col]
                        guard v > 0 else { continue }
                        let cx = CGFloat(grid.originX + Float(col) * grid.pitch)
                        let cy = CGFloat(grid.originY + Float(row) * grid.pitch)
                        let within = 1 - HeroDotGrid.smoothstep(Float(0.5 * rim), Float(rim), Float(hypot(cx - mid.x, cy - mid.y)))
                        guard within > 0 else { continue }
                        let haloAlpha = Double(0.25 * haloScale * v * v * within)
                        if haloAlpha > 0.003 {
                            let radius = 0.9 * pitch
                            let stops: [Gradient.Stop] = [
                                .init(color: ink.opacity(haloAlpha), location: 0),
                                .init(color: ink.opacity(haloAlpha * 0.61), location: 0.33),
                                .init(color: ink.opacity(haloAlpha * 0.14), location: 0.67),
                                .init(color: .clear, location: 1),
                            ]
                            ctx.fill(Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)),
                                     with: .radialGradient(Gradient(stops: stops), center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: radius))
                        }
                        let radius = CGFloat(min(0.48, (0.12 + 0.24 * v) * dotScale) * grid.pitch)
                        let alpha = Double((0.2 + 0.8 * v) * within)
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(ink.opacity(alpha)))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The loading animation's dots behind the glass skin's dark panel: they drift while the song plays and hold still
/// while it's paused. Each dot shows the cover under it, blurred, livelier and lifted so a dark cover still shows;
/// white before a cover arrives. (`MusicPlayerSkins.swift:829-858`, `GlassDotField`.)
struct GlassDotField: View {
    let playing: Bool
    let cover: CGImage?
    /// The dots' spacing and the noise's scale, in points: larger on a TV, seen from across the room.
    var pitch: Float = 11
    var noiseScale: Float = 110
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = Date()

    var body: some View {
        GeometryReader { proxy in
            let grid = HeroDotGrid(box: proxy.size, pitch: pitch, noiseScale: noiseScale)
            // Only the dots move: the blurred cover is drawn once, outside the clock (inside it, it was blurred again each frame).
            // Where the shaders cannot run (#5551) the cover shows through a plain dim mask instead of the dots.
            paint(proxy.size).mask {
                if DotShaders.supported {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || reduceMotion || scenePhase != .active)) { context in
                        let time = reduceMotion ? 0 : Float(context.date.timeIntervalSince(clock) * HeroCoverLook.breathing)
                        DotFieldView(grid: grid, levels: grid.values(time: time), dotSize: 0.3, glow: 0.3, foot: false, ink: .white)
                    }
                } else {
                    Rectangle().fill(.white.opacity(0.35))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func paint(_ size: CGSize) -> some View {
        if let cover {
            Image(decorative: cover, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .blur(radius: 18, opaque: true)
                .saturation(1.5)
                .overlay(Color.white.opacity(0.3))
                .clipped()
                .drawingGroup()
        } else {
            Color.white
        }
    }
}

/// The loading animation's dots behind the turntable scene, very faint, in the cover's colour: they drift slowly
/// while the song plays and hold still while it's paused or the player is closed.
/// (`MusicTurntableSkin.swift:681-700`, `TurntableDots`.)
struct TurntableDots: View {
    let tint: Color
    let playing: Bool
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = Date()

    var body: some View {
        GeometryReader { proxy in
            let grid = HeroDotGrid(box: proxy.size, pitch: 16, noiseScale: 220)
            if DotShaders.supported {
                TimelineView(.animation(minimumInterval: 1 / 20, paused: !playing || reduceMotion || scenePhase != .active)) { context in
                    // Half the heroes' breathing pace: a backdrop, not a show.
                    let time = reduceMotion ? 0 : Float(context.date.timeIntervalSince(clock) * HeroCoverLook.breathing * 0.5)
                    Rectangle().fill(tint).brightness(0.3)
                        .mask {
                            DotFieldView(grid: grid, levels: grid.values(time: time), dotSize: 0.16, glow: 0.2, foot: true, ink: .white)
                        }
                }
            } else {
                // No dots where the shaders cannot run (#5551): the faint tint alone.
                Rectangle().fill(tint).brightness(0.3)
            }
        }
        .opacity(0.16)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The wait layer leaving as the player comes in through
/// the dots: a mask that is opaque where the reveal has
/// not opened yet. The opening shapes are Yingxia's
/// `dotLeave` (HeroCover.metal:180-285) worked out per
/// sample cell on the CPU — the same formulas, sampled
/// at half the dot pitch instead of per pixel, as this
/// file draws the dots on a Canvas instead of the
/// shader. The shader's thin white front line and the
/// Halftone/Denoise/Cell Bloom ring glow are not drawn
/// (stated gap). `progress` is plain time 0...1; the
/// eased curve is Yingxia's (HeroCover.swift:57-69,
/// cubic-bezier(0.16, 1, 0.3, 1), applied in
/// DotPatterns.swift:452).
struct DotLeaveMask: View {
    let progress: Double
    let reveal: DotReveal
    let tuning: DotTuning

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let r = Float(Self.ease(progress))
            guard r > 0 else { return }
            let frame = Float(DotTuning.frameScale(size.width))
            let pitch = Float(tuning.pitch) * frame
            let scale = Float(tuning.noiseScale) * frame
            let seconds = Float(progress * tuning.revealTime)
            context.blendMode = .destinationOut
            if reveal == .halftone {
                // A hole grows in every dot's cell until
                // they meet (HeroCover.metal:198-204).
                var y: Float = 0
                while y < Float(size.height) {
                    var x: Float = 0
                    while x < Float(size.width) {
                        let cellX = (x / pitch).rounded(.down), cellY = (y / pitch).rounded(.down)
                        let radius = min(max(1.25 * r - 0.15 * Self.hash(cellX, cellY), 0), 1) * 0.75 * pitch
                        if radius > 0 {
                            let c = CGPoint(x: CGFloat((cellX + 0.5) * pitch), y: CGFloat((cellY + 0.5) * pitch))
                            context.fill(Path(ellipseIn: CGRect(x: c.x - CGFloat(radius), y: c.y - CGFloat(radius),
                                                                width: CGFloat(radius) * 2, height: CGFloat(radius) * 2)),
                                         with: .color(.white))
                        }
                        x += pitch
                    }
                    y += pitch
                }
                return
            }
            let step = max(4, pitch / 2)
            var y: Float = 0
            while y < Float(size.height) {
                var x: Float = 0
                while x < Float(size.width) {
                    let open = Self.open(reveal, x: x + step / 2, y: y + step / 2, size: size,
                                         r: r, seconds: seconds, pitch: pitch, scale: scale)
                    if open > 0.003 {
                        context.fill(Path(CGRect(x: CGFloat(x), y: CGFloat(y),
                                                 width: CGFloat(step) + 0.5, height: CGFloat(step) + 0.5)),
                                     with: .color(.white.opacity(Double(min(open, 1)))))
                    }
                    x += step
                }
                y += step
            }
        }
    }

    /// How open the reveal is at a point, 0...1
    /// (HeroCover.metal:189-270, one case per reveal).
    private static func open(_ reveal: DotReveal, x: Float, y: Float, size: CGSize,
                             r: Float, seconds: Float, pitch: Float, scale: Float) -> Float {
        let w = Float(size.width), h = Float(size.height)
        let midX = w / 2, midY = h / 2
        let halfDiagonal = hypotf(midX, midY)
        let awayX = x - midX, awayY = y - midY
        let distanceOut = hypotf(awayX, awayY)
        func smooth(_ a: Float, _ b: Float, _ v: Float) -> Float { HeroDotGrid.smoothstep(a, b, v) }
        switch reveal {
        case .lens:
            // A circle grows from the centre to cover the box.
            return smooth(-1.5, 1.5, (1.3 * r - 0.1) * halfDiagonal - distanceOut)
        case .halftone:
            return 0 // drawn as circles above
        case .unzip:
            // Opens from the middle outward, edges waving
            // with the helix until they settle straight.
            let unit = h / 306
            let limit = r * (midY + 30 * unit) + 22 * unit * sinf(x / (44 * unit) - 1.8 * seconds) * (1 - r)
            return smooth(-1.5, 1.5, limit - abs(y - midY))
        case .denoise:
            // The layer thins out under grain that
            // refreshes 24 times a second.
            let grain = hash((x / 1.5).rounded(.down) + (seconds * 24).rounded(.down) * 17,
                             (y / 1.5).rounded(.down) + (seconds * 24).rounded(.down) * 31) - 0.5
            return min(max(r + grain * 0.9 * (1 - r) * (1 - r), 0), 1)
        case .spiralWipe:
            // One arm sweeps out from the centre.
            var turn = atan2f(awayY, awayX) / 6.2831853 + 1
            turn -= turn.rounded(.down)
            let key = 0.72 * distanceOut / halfDiagonal + 0.28 * turn
            return smooth(-1.5, 1.5, (1.12 * r - 0.06 - key) * halfDiagonal)
        case .dissolve:
            // A smooth two-octave noise map opening where
            // it is below the threshold.
            let qx = x / (h * 0.22), qy = y / (h * 0.22)
            let n = 0.65 * noise(qx, qy) + 0.35 * noise(qx * 2 + 7.3, qy * 2 + 7.3)
            return smooth(-0.03, 0.03, 1.3 * r - 0.15 - n)
        case .interference:
            // The four-sine sum as a threshold map, still moving.
            let qx = x / scale, qy = y / scale, rr = distanceOut / scale
            let sum = sinf(2.6 * qx + 0.9 * seconds) + sinf(3.1 * qy - 1.1 * seconds)
                + sinf(2.2 * (qx + qy) + 0.7 * seconds) + sinf(4.4 * rr - 1.5 * seconds)
            return smooth(-0.02, 0.02, 1.25 * r - 0.1 - (0.5 + 0.125 * sum))
        case .stream:
            // Rows arrive from the top; the band just
            // above the front breaks up in blocks.
            let line = (1.22 * r - 0.06) * h
            let band = 0.16 * h
            let front = line - y
            if front <= 0 { return 0 }
            if front >= band { return 1 }
            let depth = front / band
            let block = 16 + (2 - 16) * depth
            return hash((x / block).rounded(.down) + block, (y / block).rounded(.down) + block) >= 1 - depth ? 1 : 0
        case .cellBloom:
            // Voronoi cells about a fifth of the height,
            // each opening as a circle from its seed at
            // its own moment.
            let cellSize = h / 5
            let gx = (x / cellSize).rounded(.down), gy = (y / cellSize).rounded(.down)
            var best: Float = 1e9, seedCellX = gx, seedCellY = gy
            for dy in -1...1 {
                for dx in -1...1 {
                    let cx = gx + Float(dx), cy = gy + Float(dy)
                    let seedX = (cx + hash(cx, cy)) * cellSize
                    let seedY = (cy + hash(cx + 3.7, cy + 3.7)) * cellSize
                    let d = hypotf(x - seedX, y - seedY)
                    if d < best { best = d; seedCellX = cx; seedCellY = cy }
                }
            }
            let start = 0.55 * hash(seedCellX + 9.1, seedCellY + 9.1)
            let radius = min(max((r - start) / (1 - start), 0), 1) * cellSize * 1.3
            return smooth(-1.5, 1.5, radius - best)
        }
    }

    /// The shader's hash (HeroCover.metal:168), on the
    /// CPU lattice hash this file already uses.
    private static func hash(_ x: Float, _ y: Float) -> Float {
        HeroNoise.lattice(Int32(x.rounded()), Int32(y.rounded()), 41)
    }

    /// The shader's value noise (HeroCover.metal:169-173).
    private static func noise(_ x: Float, _ y: Float) -> Float {
        let ix = x.rounded(.down), iy = y.rounded(.down)
        var fx = x - ix, fy = y - iy
        fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
        let a = hash(ix, iy), b = hash(ix + 1, iy), c = hash(ix, iy + 1), d = hash(ix + 1, iy + 1)
        return (a + (b - a) * fx) + ((c + (d - c) * fx) - (a + (b - a) * fx)) * fy
    }

    /// cubic-bezier(0.16, 1, 0.3, 1): fast in, a long
    /// settle (HeroCover.swift:57-69).
    static func ease(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        func curve(_ s: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - s
            return 3 * a * s * u * u + 3 * b * s * s * u + s * s * s
        }
        var low = 0.0, high = 1.0
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if curve(mid, 0.16, 0.3) < x { low = mid } else { high = mid }
        }
        return curve((low + high) / 2, 1, 1)
    }
}
