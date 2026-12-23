import Combine
import Foundation
#if !ALOHA_APP
import GnoixPluginKit
#endif

// MARK: - Localization (dual product: plugin + app)
//
// Language follows the system / host setting, never hardcoded Chinese.
//
// Plugin: the host's `LanguageManager` owns the effective language
// and posts `.languageDidChange` whenever it changes; strings live
// in the plugin framework bundle and are read explicitly (the host
// swizzles `Bundle.main` only). Views observe the change through
// `LanguageRefresh` and re-render without a restart.
// App: no host — the first preferred system language decides, and
// strings live in the app bundle. Changing the system language
// relaunches the app, so the ticker never moves there.
//
// Fallback chain: matching .lproj string -> the other language ->
// the key itself, so the UI never shows an empty label.

/// The one language decision every localized surface shares.
enum AppLanguage {
    /// Yingxia `L10n.supportedLanguages`
    /// (Sources/TVCore/Localization.swift:7) and
    /// `AppLanguage.choices` (App/SettingsView.swift:4997):
    /// English, Simplified, Traditional, Japanese, Korean.
    static let supported = ["en", "zh-Hans", "zh-Hant", "ja", "ko"]

    /// The language the interface is shown in: the Settings
    /// override (`aloha.language`) when it names a supported
    /// language, else the system's first preferred language
    /// matched against the supported five (Yingxia
    /// `L10n.resolvedLanguage`, Localization.swift:9-14).
    /// In the plugin the host owns the system choice, so a
    /// non-English host resolves through the same preferred
    /// list and falls back to Simplified Chinese.
    static func resolvedLanguage() -> String {
        let override = UserDefaults.standard.string(forKey: "aloha.language") ?? ""
        if supported.contains(override) { return override }
        #if ALOHA_APP
        return Bundle.preferredLocalizations(from: supported,
                                             forPreferences: Locale.preferredLanguages).first ?? "en"
        #else
        if LanguageManager.isCurrentlyEnglish() { return "en" }
        let match = Bundle.preferredLocalizations(from: supported,
                                                  forPreferences: Locale.preferredLanguages).first
        return match == "en" ? "zh-Hans" : (match ?? "zh-Hans")
        #endif
    }

    static func isCurrentlyEnglish() -> Bool { resolvedLanguage() == "en" }
}

private enum AlohaBundle {
    static let bundle: Bundle = {
        #if ALOHA_APP
        return Bundle.main
        #else
        // The framework's own bundle.
        return Bundle(for: AlohaModule.self)
        #endif
    }()

    static func localizedBundle(for language: String) -> Bundle? {
        guard let path = bundle.path(forResource: language, ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }
}

public enum L {
    /// Localised string for `key`, following the effective language.
    public static func string(_ key: String) -> String {
        let language = AppLanguage.resolvedLanguage()
        if let bundle = AlohaBundle.localizedBundle(for: language) {
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            if value != key { return value }
        }
        // Fallback: same-script variant, Simplified
        // Chinese, then English, then the key itself.
        // English first leaked English into a Chinese
        // interface for keys only zh-Hans carried.
        let fallbacks = language.hasPrefix("zh")
            ? ["zh-Hans", "zh-Hant", "en"] : ["zh-Hans", "en"]
        for fallbackLanguage in fallbacks where fallbackLanguage != language {
            if let bundle = AlohaBundle.localizedBundle(for: fallbackLanguage) {
                let value = bundle.localizedString(forKey: key, value: nil, table: nil)
                if value != key { return value }
            }
        }
        return key
    }

    /// Localised text for a source error, following the app
    /// language (never the core's English `errorDescription`).
    /// The upstream detail is appended only when it is not
    /// core English: a membership notice a platform wrote
    /// in the interface's script stays, a parser's
    /// "QQ search: not JSON" does not leak into a Chinese
    /// row. English interface keeps the detail, where it
    /// is the useful part.
    public static func sourceErrorText(_ error: SourceError) -> String {
        let base = string(error.localizationKey)
        let detail: String?
        switch error {
        case .network(let text), .invalidResponse(let text),
             .unsupportedFormat(let text):
            detail = text
        default:
            detail = nil
        }
        guard let detail, !detail.isEmpty, !base.contains(detail)
        else { return base }
        let language = AppLanguage.resolvedLanguage()
        let detailIsEnglish = detail.unicodeScalars.allSatisfy {
            $0.value < 128
        }
        if language != "en", detailIsEnglish { return base }
        return base + "（" + detail + "）"
    }

    /// The one entry every surface shows an error through
    /// (Coda PlaybackFailure.describe,
    /// PlaybackSourceResolver.swift:41-59): a SourceError
    /// follows the interface language, a cancellation and
    /// the common URL failures read in the interface
    /// language, and anything else keeps its own words —
    /// a plugin's message is already in the language the
    /// host handed it. No surface reads
    /// `error.localizedDescription` for a core error
    /// itself, which is how "No audio for this song from
    /// this source" reached a Chinese row.
    public static func errorText(_ error: Error) -> String {
        if let source = error as? SourceError {
            return sourceErrorText(source)
        }
        if error is CancellationError {
            return string("source.error.cancelled")
        }
        let value = error as NSError
        guard value.domain == NSURLErrorDomain else {
            return error.localizedDescription
        }
        switch value.code {
        case NSURLErrorTimedOut:
            return string("source.error.timeout")
        case NSURLErrorNotConnectedToInternet,
             NSURLErrorDataNotAllowed,
             NSURLErrorInternationalRoamingOff:
            return string("source.error.noNetwork")
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return string("source.error.dnsFailed")
        case NSURLErrorCannotConnectToHost:
            return string("source.error.cannotConnect")
        case NSURLErrorNetworkConnectionLost:
            return string("source.error.connectionLost")
        case NSURLErrorCancelled:
            return string("source.error.cancelled")
        case NSURLErrorSecureConnectionFailed,
             NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid:
            return string("source.error.badCertificate")
        case NSURLErrorBadServerResponse:
            return string("source.error.badResponse")
        default:
            return value.localizedDescription
        }
    }

    /// Localised display name for a music platform (QQ / NetEase /
    /// Kuwo / Migu). The key is picked from the enum, never built
    /// from a free string, so every possible key is a literal here
    /// and `check-project.py` can verify it.
    public static func platformName(_ platform: MusicPlatform) -> String {
        switch platform {
        case .qq: return string("music.platform.qq")
        case .netease: return string("music.platform.netease")
        case .kuwo: return string("music.platform.kuwo")
        case .migu: return string("music.platform.migu")
        case .ext: return string("music.platform.ext")
        case .server: return string("music.platform.server")
        case .local: return string("music.platform.local")
        }
    }
}

/// Source text (song titles, artists) shown in the app's Chinese
/// script (Yingxia `ContentText`,
/// `Sources/TVCore/Localization.swift:36-55`): catalogs mostly
/// write Simplified, so without this every row stayed Simplified
/// under a Traditional interface, and the reverse. Display only:
/// the raw text is what search, matching and history keep, so a
/// title still finds itself on its source. The conversion is
/// Yingxia `NovelScript.convert`
/// (`Sources/TVCore/NovelReaderStyle.swift:12-23`): the
/// Hans-Hant / Hant-Hans string transform.
///
/// Off unless Settings › Show Source Text in the App's Script
/// (`aloha.contentScript`) is on: then text stays as the source
/// wrote it, as before the setting existed.
enum AlohaContentText {
    /// Settings › Show Source Text in the App's Script; off by default.
    static let key = "aloha.contentScript"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    /// The setting means something only when the app is shown in Chinese.
    static var offered: Bool { ["zh-Hans", "zh-Hant"].contains(resolvedLanguage()) }

    static func resolvedLanguage() -> String { AppLanguage.resolvedLanguage() }

    /// `enabled` nil reads the setting.
    static func display(_ text: String, language: String? = nil, enabled: Bool? = nil) -> String {
        guard !text.isEmpty, enabled ?? isOn else { return text }
        switch language ?? resolvedLanguage() {
        case "zh-Hant": return text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
        case "zh-Hans": return text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
        default: return text
        }
    }
}

/// Observable language ticker: views subscribe to it and re-render
/// when the host language changes (plugin). In the app the system
/// language cannot change while running, so the tick stays 0.
public final class LanguageRefresh: ObservableObject {
    @Published public private(set) var tick = 0

    #if !ALOHA_APP
    private var cancellable: AnyCancellable?
    #endif

    public init() {
        #if !ALOHA_APP
        cancellable = NotificationCenter.default
            .publisher(for: .languageDidChange)
            .sink { [weak self] _ in self?.tick += 1 }
        #endif
    }
}
