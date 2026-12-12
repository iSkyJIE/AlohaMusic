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
    static func isCurrentlyEnglish() -> Bool {
        #if ALOHA_APP
        // Settings › 外观 › 语言 override (Yingxia AppLanguage,
        // SettingsView.swift:4993-5016): "" follows the system.
        let override = UserDefaults.standard.string(forKey: "aloha.language") ?? ""
        if override == "en" { return true }
        if override.hasPrefix("zh") { return false }
        guard let first = Locale.preferredLanguages.first else { return true }
        return !first.hasPrefix("zh")
        #else
        return LanguageManager.isCurrentlyEnglish()
        #endif
    }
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
        let english = AppLanguage.isCurrentlyEnglish()
        let language = english ? "en" : "zh-Hans"
        if let bundle = AlohaBundle.localizedBundle(for: language) {
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            if value != key { return value }
        }
        // Fallback: the other language, then the key itself.
        let fallbackLanguage = english ? "zh-Hans" : "en"
        if let bundle = AlohaBundle.localizedBundle(for: fallbackLanguage) {
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            if value != key { return value }
        }
        return key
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
