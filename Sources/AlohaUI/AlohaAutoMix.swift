// MARK: - AutoMix (Coda)
//
// Wow-CaiCai/Coda 0.1.7 `AutoMixSettingsSection.swift:1-110` +
// `AutoMixPreferences.swift:6-265`: the whole settings section
// and every option, default and persistence key, on the project
// settings Playback page (Jack 2026-12-16). Copy through
// `L.string` in five languages; Coda's Chinese is the zh-Hans
// text verbatim. The smart engine itself lives in
// AlohaCore/AlohaAutoMixEngine.swift (planner/scorer/
// BeatNet temporal decoder/EQ envelope) +
// AlohaAutoMixPlanner.swift (decode/BeatNet model/cache/
// API, onset analysis as the model-unavailable fallback).
// `transitionSeconds` below remains the no-plan fallback
// duration (fixed mode, or smart before/without a plan),
// exactly the path Coda itself takes when analysis fails
// (`AutoMixFallbackBehavior`, AutoMixPreferences.swift:73-95).

import Combine
import Foundation
import SwiftUI

enum AlohaAutoMixMode: String, CaseIterable, Identifiable, Sendable {
    case smart, fixed
    var id: String { rawValue }
    var title: String { L.string(self == .smart ? "automix.mode.smart" : "automix.mode.fixed") }
    var detail: String { L.string(self == .smart ? "automix.mode.smart.detail" : "automix.mode.fixed.detail") }
}

enum AlohaAutoMixTransitionBars: Int, CaseIterable, Identifiable, Sendable {
    case four = 4, eight = 8, sixteen = 16
    var id: Int { rawValue }
    var title: String { L.string("automix.bars").replacingOccurrences(of: "%d", with: "\(rawValue)") }
}

enum AlohaAutoMixTailCutBars: Int, CaseIterable, Identifiable, Sendable {
    case none = 0, two = 2, four = 4, eight = 8
    var id: Int { rawValue }
    var title: String {
        rawValue == 0 ? L.string("automix.tailCut.none")
            : L.string("automix.tailCut").replacingOccurrences(of: "%d", with: "\(rawValue)")
    }
}

enum AlohaAutoMixFadeCurve: String, CaseIterable, Identifiable, Sendable {
    case equalPower, smooth, linear
    var id: String { rawValue }
    var title: String {
        switch self {
        case .equalPower: L.string("automix.curve.equalPower")
        case .smooth: L.string("automix.curve.smooth")
        case .linear: L.string("automix.curve.linear")
        }
    }
    var detail: String {
        switch self {
        case .equalPower: L.string("automix.curve.equalPower.detail")
        case .smooth: L.string("automix.curve.smooth.detail")
        case .linear: L.string("automix.curve.linear.detail")
        }
    }
}

enum AlohaAutoMixFallback: String, CaseIterable, Identifiable, Sendable {
    case crossfade, shortCrossfade, normal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .crossfade: L.string("automix.fallback.crossfade")
        case .shortCrossfade: L.string("automix.fallback.shortCrossfade")
        case .normal: L.string("automix.fallback.normal")
        }
    }
    var detail: String {
        switch self {
        case .crossfade: L.string("automix.fallback.crossfade.detail")
        case .shortCrossfade: L.string("automix.fallback.shortCrossfade.detail")
        case .normal: L.string("automix.fallback.normal.detail")
        }
    }
}

/// Coda `AutoMixPreferences` (AutoMixPreferences.swift:116-265)
/// plus the master switch (`SettingsManager.automixEnabled`,
/// SettingsManager.swift:232,447-448,548; default off), same
/// keys and defaults.
@MainActor
final class AlohaAutoMixPreferences: ObservableObject {
    static let shared = AlohaAutoMixPreferences()

    static let fixedDurationRange = 3.0...20.0
    static let preloadLeadTimeRange = 30.0...180.0
    static let maximumTempoAdjustmentPercentRange = 1.0...8.0
    static let minimumAnalysisConfidenceRange = 0.2...0.8

    private enum Key {
        static let enabled = "settings.automixEnabled"
        static let mode = "autoMix.mode"
        static let transitionBars = "autoMix.transitionBars"
        static let tailCutBars = "autoMix.tailCutBars"
        static let fixedDuration = "autoMix.fixedDuration"
        static let preloadLeadTime = "autoMix.preloadLeadTime"
        static let fadeCurve = "autoMix.fadeCurve"
        static let tempoMatchingEnabled = "autoMix.tempoMatchingEnabled"
        static let maximumTempoAdjustmentPercent = "autoMix.maximumTempoAdjustmentPercent"
        static let skipsQuietOpening = "autoMix.skipsQuietOpening"
        static let minimumAnalysisConfidence = "autoMix.minimumAnalysisConfidence"
        static let analyzesStreamingTracks = "autoMix.analyzesStreamingTracks"
        static let fallbackBehavior = "autoMix.fallbackBehavior"
    }

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Key.enabled) } }
    @Published var mode: AlohaAutoMixMode { didSet { defaults.set(mode.rawValue, forKey: Key.mode) } }
    @Published var transitionBars: AlohaAutoMixTransitionBars {
        didSet { defaults.set(transitionBars.rawValue, forKey: Key.transitionBars) }
    }
    @Published var tailCutBars: AlohaAutoMixTailCutBars {
        didSet { defaults.set(tailCutBars.rawValue, forKey: Key.tailCutBars) }
    }
    @Published var fixedDuration: Double {
        didSet { clamp(\.fixedDuration, to: Self.fixedDurationRange, key: Key.fixedDuration) }
    }
    @Published var preloadLeadTime: Double {
        didSet { clamp(\.preloadLeadTime, to: Self.preloadLeadTimeRange, key: Key.preloadLeadTime) }
    }
    @Published var fadeCurve: AlohaAutoMixFadeCurve {
        didSet { defaults.set(fadeCurve.rawValue, forKey: Key.fadeCurve) }
    }
    @Published var tempoMatchingEnabled: Bool {
        didSet { defaults.set(tempoMatchingEnabled, forKey: Key.tempoMatchingEnabled) }
    }
    @Published var maximumTempoAdjustmentPercent: Double {
        didSet {
            clamp(\.maximumTempoAdjustmentPercent, to: Self.maximumTempoAdjustmentPercentRange,
                  key: Key.maximumTempoAdjustmentPercent)
        }
    }
    @Published var skipsQuietOpening: Bool {
        didSet { defaults.set(skipsQuietOpening, forKey: Key.skipsQuietOpening) }
    }
    @Published var minimumAnalysisConfidence: Double {
        didSet {
            clamp(\.minimumAnalysisConfidence, to: Self.minimumAnalysisConfidenceRange,
                  key: Key.minimumAnalysisConfidence)
        }
    }
    @Published var analyzesStreamingTracks: Bool {
        didSet { defaults.set(analyzesStreamingTracks, forKey: Key.analyzesStreamingTracks) }
    }
    @Published var fallbackBehavior: AlohaAutoMixFallback {
        didSet { defaults.set(fallbackBehavior.rawValue, forKey: Key.fallbackBehavior) }
    }

    /// Value snapshot for the planner (Coda
    /// `AutoMixConfiguration`, AutoMixPreferences.swift:
    /// 98-111).
    var configuration: AlohaAutoMixConfiguration {
        AlohaAutoMixConfiguration(
            mode: mode == .smart ? .smart : .fixed,
            transitionBars: transitionBars.rawValue,
            tailCutBars: tailCutBars.rawValue,
            fixedDuration: fixedDuration,
            preloadLeadTime: preloadLeadTime,
            fadeCurve: AlohaAutoMixCurve(rawValue: fadeCurve.rawValue) ?? .equalPower,
            tempoMatchingEnabled: tempoMatchingEnabled,
            maximumTempoAdjustmentPercent: maximumTempoAdjustmentPercent,
            skipsQuietOpening: skipsQuietOpening,
            minimumAnalysisConfidence: minimumAnalysisConfidence,
            analyzesStreamingTracks: analyzesStreamingTracks,
            fallbackBehavior: AlohaAutoMixFallbackKind(rawValue: fallbackBehavior.rawValue)
                ?? .crossfade)
    }

    /// The overlap the crossfade engine runs when no smart
    /// plan is ready: fixed mode's
    /// duration, or smart mode's analysis-failure fallback
    /// (AutoMixPreferences.swift:73-95); nil = ordinary cut.
    var transitionSeconds: Double? {
        guard enabled else { return nil }
        switch mode {
        case .fixed: return fixedDuration
        case .smart:
            switch fallbackBehavior {
            case .crossfade: return fixedDuration
            case .shortCrossfade: return 3
            case .normal: return nil
            }
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Key.enabled) as? Bool ?? false
        mode = AlohaAutoMixMode(rawValue: defaults.string(forKey: Key.mode) ?? "") ?? .smart
        transitionBars = AlohaAutoMixTransitionBars(rawValue: defaults.integer(forKey: Key.transitionBars)) ?? .eight
        tailCutBars = defaults.object(forKey: Key.tailCutBars) == nil
            ? .four
            : AlohaAutoMixTailCutBars(rawValue: defaults.integer(forKey: Key.tailCutBars)) ?? .four
        fixedDuration = Self.fixedDurationRange.clamped(
            defaults.object(forKey: Key.fixedDuration) as? Double ?? 8)
        preloadLeadTime = Self.preloadLeadTimeRange.clamped(
            defaults.object(forKey: Key.preloadLeadTime) as? Double ?? 90)
        fadeCurve = AlohaAutoMixFadeCurve(rawValue: defaults.string(forKey: Key.fadeCurve) ?? "") ?? .equalPower
        tempoMatchingEnabled = defaults.object(forKey: Key.tempoMatchingEnabled) as? Bool ?? true
        maximumTempoAdjustmentPercent = Self.maximumTempoAdjustmentPercentRange.clamped(
            defaults.object(forKey: Key.maximumTempoAdjustmentPercent) as? Double ?? 5)
        skipsQuietOpening = defaults.object(forKey: Key.skipsQuietOpening) as? Bool ?? true
        minimumAnalysisConfidence = Self.minimumAnalysisConfidenceRange.clamped(
            defaults.object(forKey: Key.minimumAnalysisConfidence) as? Double ?? 0.42)
        analyzesStreamingTracks = defaults.object(forKey: Key.analyzesStreamingTracks) as? Bool ?? true
        fallbackBehavior = AlohaAutoMixFallback(rawValue: defaults.string(forKey: Key.fallbackBehavior) ?? "")
            ?? .crossfade
    }

    func reset() {
        mode = .smart
        transitionBars = .eight
        tailCutBars = .four
        fixedDuration = 8
        preloadLeadTime = 90
        fadeCurve = .equalPower
        tempoMatchingEnabled = true
        maximumTempoAdjustmentPercent = 5
        skipsQuietOpening = true
        minimumAnalysisConfidence = 0.42
        analyzesStreamingTracks = true
        fallbackBehavior = .crossfade
    }

    private func clamp(_ keyPath: ReferenceWritableKeyPath<AlohaAutoMixPreferences, Double>,
                       to range: ClosedRange<Double>, key: String) {
        let value = self[keyPath: keyPath]
        let clamped = range.clamped(value)
        guard clamped == value else { self[keyPath: keyPath] = clamped; return }
        defaults.set(value, forKey: key)
    }
}

private extension ClosedRange where Bound == Double {
    func clamped(_ value: Double) -> Double { Swift.min(Swift.max(value, lowerBound), upperBound) }
}

/// Coda `AutoMixSettingsSection` (AutoMixSettingsSection.swift:
/// 6-110) row for row, in Aloha's glass settings card; normal
/// text primary, theme accent only on selection/highlight.
struct AlohaAutoMixSettingsSection: View {
    @ObservedObject private var preferences = AlohaAutoMixPreferences.shared

    var body: some View {
        Section {
            Toggle(isOn: $preferences.enabled) {
                caption("AutoMix", detail: L.string("automix.detail"))
            }
            .accessibilityIdentifier("autoMixEnabled")
            if preferences.enabled {
                Picker(L.string("automix.mode"), selection: $preferences.mode) {
                    ForEach(AlohaAutoMixMode.allCases) { Text($0.title).tag($0) }
                }
                if preferences.mode == .smart {
                    smartOptions
                } else {
                    slider(L.string("automix.fixedDuration"), value: $preferences.fixedDuration,
                           in: AlohaAutoMixPreferences.fixedDurationRange, step: 1) {
                        L.string("automix.seconds").replacingOccurrences(of: "%d", with: "\(Int($0))")
                    }
                }
                Picker(L.string("automix.curve"), selection: $preferences.fadeCurve) {
                    ForEach(AlohaAutoMixFadeCurve.allCases) { Text($0.title).tag($0) }
                }
                slider(L.string("automix.preload"), value: $preferences.preloadLeadTime,
                       in: AlohaAutoMixPreferences.preloadLeadTimeRange, step: 10) {
                    L.string("automix.preload.value").replacingOccurrences(of: "%d", with: "\(Int($0))")
                }
                Button(L.string("automix.reset")) { preferences.reset() }
            }
        } header: {
            Text("AutoMix")
        } footer: {
            if preferences.enabled {
                Text(footer)
            }
        }
    }

    @ViewBuilder private var smartOptions: some View {
        Picker(L.string("automix.transitionBars"), selection: $preferences.transitionBars) {
            ForEach(AlohaAutoMixTransitionBars.allCases) { Text($0.title).tag($0) }
        }
        Picker(L.string("automix.tailCutBars"), selection: $preferences.tailCutBars) {
            ForEach(AlohaAutoMixTailCutBars.allCases) { Text($0.title).tag($0) }
        }
        Toggle(isOn: $preferences.tempoMatchingEnabled) {
            caption(L.string("automix.tempo"), detail: L.string("automix.tempo.detail"))
        }
        if preferences.tempoMatchingEnabled {
            slider(L.string("automix.tempo.max"), value: $preferences.maximumTempoAdjustmentPercent,
                   in: AlohaAutoMixPreferences.maximumTempoAdjustmentPercentRange, step: 0.5) {
                $0.formatted(.number.precision(.fractionLength(0...1))) + "%"
            }
        }
        Toggle(L.string("automix.skipQuiet"), isOn: $preferences.skipsQuietOpening)
        Toggle(isOn: $preferences.analyzesStreamingTracks) {
            caption(L.string("automix.analyzeStreaming"), detail: L.string("automix.analyzeStreaming.detail"))
        }
        slider(L.string("automix.confidence"), value: $preferences.minimumAnalysisConfidence,
               in: AlohaAutoMixPreferences.minimumAnalysisConfidenceRange, step: 0.02) {
            $0.formatted(.percent.precision(.fractionLength(0)))
        }
        Picker(L.string("automix.fallback"), selection: $preferences.fallbackBehavior) {
            ForEach(AlohaAutoMixFallback.allCases) { Text($0.title).tag($0) }
        }
    }

    private var footer: String {
        switch preferences.mode {
        case .smart: "\(preferences.mode.detail)\(preferences.fallbackBehavior.detail)"
        case .fixed: "\(preferences.mode.detail)\(preferences.fadeCurve.detail)"
        }
    }

    private func caption(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>,
                        step: Double, format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value.wrappedValue)).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
                .accessibilityValue(format(value.wrappedValue))
        }
    }
}

/// Coda `AutoMixSettingsLink` (SettingsView.swift:126-135):
/// one entry row on the Playback page — AutoMix title, the
/// 已开启/已关闭 status value and the chevron — opening the
/// AutoMix subpage (Jack 2026-12-17). Whole row tappable
/// through AlohaPreservedSettingsLink.
struct AlohaAutoMixEntrySection: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject private var preferences = AlohaAutoMixPreferences.shared

    var body: some View {
        Section {
            AlohaPreservedSettingsLink(id: "automix") {
                AlohaAutoMixPage(settingsStore: settingsStore)
            } label: {
                HStack(spacing: 8) {
                    SettingsFormLabel(
                        symbol: "point.topleft.down.to.point.bottomright.curvepath",
                        tint: .indigo, title: "AutoMix")
                    Spacer(minLength: 8)
                    Text(L.string(preferences.enabled ? "automix.on" : "automix.off"))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("settings.autoMix")
            .accessibilityValue(L.string(preferences.enabled ? "automix.on" : "automix.off"))
        } header: {
            Text("AutoMix")
        }
    }
}

/// Coda `AutoMixSettingsPage` (SettingsView.swift:259-264):
/// the AutoMix section alone on its own page, in Aloha's
/// glass settings card / colour theme like every settings
/// subpage; back returns to the Playback page.
struct AlohaAutoMixPage: View {
    @ObservedObject var settingsStore: PluginSettingsStore

    var body: some View {
        Form {
            Group {
                AlohaAutoMixSettingsSection()
            }
            .settingsGlassRows(store: settingsStore, glow: true)
        }
        .settingsGlassPage(store: settingsStore, glow: true)
        .navigationTitle("AutoMix")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}
