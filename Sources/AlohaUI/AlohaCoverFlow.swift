import AVKit
import QuartzCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// Cover Flow ported from Coda 0.1.7 (Wow-CaiCai/Coda,
// Jack 2026-12-14 designated source), full
// landscape chrome (Jack 2026-12-13: in 推荐/探索 everything
// is Coda's, mini bar included — the purple translucent
// overlay over Aloha's sidebar/search/list was wrong):
// geometry CoverFlowView.swift:8-83, row/drag/spring
// :94-261, stage :340-383, cover/reflection :387-476,
// caption CoverFlowFlip.swift:540-564, reflection stops/
// floor/placeholder CoverFlowFlip.swift:529-538, play
// button CoverFlowPlayback.swift:77-118, overlay/title/
// empty PhoneCoverFlow.swift:272-360,512-543, landscape
// chrome bar + shortcuts GlassTabBar.swift:376-408,
// 412-548, mini player GlassTabBar.swift:226-340, back
// button IOSMainWindow.swift:1174-1193, chrome above the
// row IOSMainWindow.swift:1028-1042.
// Coda mounts the row + chrome at the window root, above
// the tab interface; Aloha does the same (root overlay in
// the app, plugin root in the host) — pages only publish
// their row (`AlohaCoverFlowCenter`). The earlier
// per-page full-screen cover broke landscape switching
// (dev177) and is gone.
// Colour is Aloha's (Jack 2026-12-13: Cover Flow 背景不是
// 黑色，依然应用配色主题): the floor/background is the
// colour theme's canvas (ThemeBackdrop in the current
// scheme, same as every other page — not forced dark),
// the selected shortcut icon takes the theme accent
// (Coda Theme.accent is its red); title/caption ink is
// primary/secondary, play button keeps Coda's
// white/black-disc ink.
// Gaps: no Core Animation flip picture between rows
// (CoverFlowFlip) — the live row pushes instead; no playlist/album
// target playback loading state; shortcut taps navigate
// only in the standalone app (the plugin has no tab bar
// to switch — taps are inert there, the row stays up);
// 云盘/收藏 land on their library destinations (Coda
// `.library(.cloud)` / `.library(.collections)`,
// GlassTabBar.swift:380). Ordinary
// landscape pages carry the same chrome bar (Jack
// 2026-12-13: 横屏切去其他页也用 Cover Flow 那种迷你条):
// the app mounts it at the window root over every main
// page and hides the system tab bar/sidebar, as Coda
// does (IOSMainWindow.swift:819-822,1028-1042,1092-1098);
// the plugin has no root to mount on, so its pages swap
// the mini strip for the bar in `alohaPlayerInset`
// (shortcut taps inert there — no tab bar to switch).
// Orientation is one window-level state
// (`AlohaLandscapeState`), not per-view geometry: a
// full-screen cover removes the presenting hierarchy
// from the window, so the pages under Cover Flow never
// see the turn back to portrait and their geometry
// state stayed landscape — the row/chrome bar stuck
// (Jack 2026-12-13). Coda reads the same fact off the
// window (`isPhoneLandscape`, IOSMainWindow.swift:
// 819-822: vertical size class compact on a phone);
// Aloha's Duo inner display is regular both ways, so
// the scene's interface orientation is the read here,
// refreshed by notification, which fires covered or
// not. Landscape shortcut switches push left/right by
// shortcut order (Coda `openShortcut`/`slide`,
// IOSMainWindow.swift:1214-1219,1261-1303, PageSlide
// Theme.swift:191-196).

/// The two mini-bar sets (Jack 2026-12-13: 迷你条做两套
/// 切换, so Coda's bar never conflicts with Aloha's own):
/// `.aloha` is the original strip (`PlayerStrip` — 56pt
/// capsule compact, `NowPlayingPanel` regular, only while
/// a track plays, system tab bar/sidebar stays up in both
/// orientations); `.coda` is Coda's set (portrait the
/// `IOSMiniPlayerBar` capsule above the tab bar, landscape
/// the `LandscapeChromeBar` in place of the tab bar/sidebar,
/// always up like Coda's window bar). Chosen in
/// 设置 › 外观 › 迷你条风格, persisted under
/// `aloha.miniBarStyle`; default `.coda`, the behaviour
/// Jack asked for first (横屏迷你条), with the original
/// one pick away. Cover Flow follows the same pick for
/// its bottom bar. Read with `@AppStorage` wherever a bar
/// is mounted, so a pick applies at once, no restart.
enum AlohaMiniBarStyle: String, CaseIterable, Identifiable {
    case aloha, coda
    static let key = "aloha.miniBarStyle"
    var id: String { rawValue }
}

/// Coda `LandscapeShortcut` (GlassTabBar.swift:376-408):
/// leading 推荐/探索/音乐库, trailing 云盘/最近/下载/收藏.
enum AlohaCoverFlowShortcut: Hashable {
    case recommend, explore, library, cloud, recents, downloaded, collections

    static let leading: [AlohaCoverFlowShortcut] = [.recommend, .explore, .library]
    static let trailing: [AlohaCoverFlowShortcut] = [.cloud, .recents, .downloaded, .collections]

    /// Bar order, for the left/right page push (Coda
    /// `openShortcut`, IOSMainWindow.swift:1216-1218:
    /// `leading + trailing`, forward when the target's
    /// index is at or after the current shortcut's).
    var orderIndex: Int {
        (Self.leading + Self.trailing).firstIndex(of: self) ?? 0
    }

    var icon: String {
        switch self {
        case .recommend: "house"
        case .explore: "safari"
        case .library: NavigationSymbol.library
        case .cloud: "icloud"
        case .recents: "clock"
        case .downloaded: "arrow.down"
        case .collections: "star"
        }
    }

    var title: String {
        switch self {
        case .recommend: L.string("coda.recommend")
        case .explore: L.string("coda.explore")
        case .library: L.string("coda.library")
        case .cloud: L.string("coda.library.cloud")
        case .recents: L.string("coda.library.recents")
        case .downloaded: L.string("coda.library.downloads")
        case .collections: L.string("coda.library.collections")
        }
    }
}

/// Shortcut taps travel to the app's main navigation, which
/// owns the tabs/paths (Coda `CoverFlowControls`,
/// PhoneCoverFlow.swift:8-25 — the window's bar acts
/// through the row). The plugin registers no handler.
@MainActor
final class AlohaCoverFlowChrome: ObservableObject {
    static let shared = AlohaCoverFlowChrome()
    @Published private(set) var pending: AlohaCoverFlowShortcut?
    @Published private(set) var pendingToken = 0
    /// The shortcut page now showing, plugin side. Coda
    /// derives it from tab+path every frame
    /// (`coverFlowShortcut`, IOSMainWindow.swift:
    /// 1186-1191, bar current :1034 `?? .tab(selectedTab)`);
    /// the plugin has one stack whose `NavigationPath`
    /// cannot be inspected, so the showing section
    /// records itself here (destination `onAppear`, the
    /// shortcut handler) and the root bar/row read it.
    /// Reading only the Cover Flow publisher left
    /// ordinary pages （探索） with no mark at all and a
    /// stale row's mark （音乐库） after switching away —
    /// the lens slid back to 音乐库 over the 探索 page
    /// (Jack 2026-12-14).
    @Published private(set) var current: AlohaCoverFlowShortcut?
    /// The section now showing, for the chrome bar's
    /// leading tab capsule (Jack 2026-12-21: left side is
    /// the project tab bar — first four editable tabs
    /// plus …More (Jack 2026-12-21: 音乐库 sits fourth
    /// in his portrait order and must stay visible
    /// in landscape, not fold into More)). Plugin side records it like
    /// `current`; the app passes its selection directly.
    @Published private(set) var currentTab: AlohaMainTab? = .home
    /// 云盘 with no signed-in cloud platform asks for a
    /// login and opens nothing (Coda `applyShortcut`,
    /// IOSMainWindow.swift:1299-1301; `choose` hands the
    /// mark back after 0.8s, GlassTabBar.swift:537-545).
    /// The root presenting the sheet observes this.
    @Published private(set) var loginToken = 0
    private(set) var hasHandler = false
    /// Direct delivery to the app navigation. The
    /// Published/onChange path alone left taps dead on
    /// device (Jack 2026-12-13, recents Cover Flow:
    /// capsule marked, page never switched) — the
    /// navigation sits under the full-screen cover when
    /// the request is made, so its `onChange` is not a
    /// reliable delivery. The handler is called
    /// synchronously; `pending` stays as the fallback
    /// for a request made before registration.
    private var handler: (@MainActor (AlohaCoverFlowShortcut) -> Void)?
    private var tabHandler: (@MainActor (AlohaMainTab) -> Void)?

    func registerHandler(_ handler: (@MainActor (AlohaCoverFlowShortcut) -> Void)? = nil) {
        hasHandler = true
        if let handler { self.handler = handler }
    }

    func request(_ shortcut: AlohaCoverFlowShortcut) {
        if let handler {
            handler(shortcut)
        } else {
            pending = shortcut
            pendingToken += 1
        }
    }

    func setCurrent(_ shortcut: AlohaCoverFlowShortcut?) {
        if current != shortcut { current = shortcut }
    }

    func setCurrentTab(_ tab: AlohaMainTab?) {
        if currentTab != tab { currentTab = tab }
    }

    func registerTabHandler(_ handler: @escaping @MainActor (AlohaMainTab) -> Void) {
        tabHandler = handler
    }

    func requestTab(_ tab: AlohaMainTab) {
        tabHandler?(tab)
    }

    func requestLogin() { loginToken += 1 }

    /// AggregateMode.hasCloud (Coda AggregateMode:109):
    /// a signed-in enabled platform with a music cloud
    /// drive. The 云盘 shortcut's login gate reads this
    /// (IOSMainWindow.swift:1299-1301).
    static var hasCloudPlatform: Bool {
        AlohaPluginManager.shared.browsingPlatforms.contains {
            $0.isSignedIn && $0.descriptor.supports("cloud")
        }
    }
}

/// Coda `PageSlideDirection` + `CoverFlowPush`
/// (PhoneCoverFlow.swift:33-70): which way pages are
/// being pushed, read on every frame by the row's
/// transition — a row on its way out keeps the
/// transition it had, so the side cannot be baked in.
/// Set before the switch (shortcut order, detail push
/// forward, back backward); rests at forward.
enum AlohaPageSlideDirection {
    nonisolated(unsafe) static var forward = true
    nonisolated(unsafe) static var leavingForward = true
    nonisolated(unsafe) private static var generation = 0
    static func set(_ forward: Bool) {
        self.forward = forward
        leavingForward = forward
        // Rests at forward once the push is over (Coda
        // `slide` settle, IOSMainWindow.swift:1292-1298);
        // `leavingForward` is never reset. A stale reset
        // from an earlier tap must not flip the side
        // mid-turn on rapid switches.
        generation += 1
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.68) {
            guard token == generation else { return }
            AlohaPageSlideDirection.forward = true
        }
    }
}

/// The one landscape fact every mini-bar surface reads:
/// the app root's chrome bar, each page's
/// `alohaPlayerInset`, the Cover Flow modifier/screen
/// and the plugin's mini host. Read from the live
/// window's bounds aspect (split-screen windows are
/// portrait halves on a landscape device, Jack
/// 2026-12-18), never from a
/// page's own geometry — under a full-screen cover the
/// presenting hierarchy leaves the window and stops
/// receiving geometry, so a per-page `width > height`
/// state froze at landscape when the phone turned back
/// and the row/chrome bar never came down (Jack
/// 2026-12-13). Notifications fire covered or not;
/// visible surfaces also `refresh()` on their geometry
/// changes, which covers a Duo fold (geometry moves,
/// device orientation may not). Coda's equivalent read
/// is `isPhoneLandscape` (IOSMainWindow.swift:819-822);
/// the Duo inner display is regular in both
/// orientations, so size class alone cannot say it here.
/// Apple's own form reads only (Prepare your app for
/// iPhone Duo; Jack 2026-12-26: official detection,
/// three devices — iPhone, iPhone Duo, iPad — never
/// geometry thresholds guessing the device):
/// size classes instead of orientation/device checks
/// (outer display compact width like other iPhones,
/// inner display regular in both dimensions, iPad
/// regular) and the verticalBarEdge trait (SwiftUI
/// toolbarVerticalEdge, iOS 27.1+), .unspecified
/// where the system never places a vertical bar.
/// A Duo outer display reads compact width plus a
/// vertical bar; the inner display reads
/// regular/regular (portrait included, where bars
/// stay horizontal); a slab iPhone reads neither;
/// iPad is excluded by the phone-idiom guard.
/// Pre-27.1 systems have no vertical-bar trait and
/// keep the old geometry fallback at each call site,
/// behaviour unchanged.
enum AlohaOfficialForm {
    /// Duo outer display, either orientation.
    /// nil pre-27.1 (no official signal; caller
    /// falls back to its old geometry test).
    static var duoOuter: Bool? {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        guard #available(iOS 27.1, *) else { return nil }
        guard let scene = UIApplication.shared.appWindowScene else { return false }
        let window = scene.keyWindow ?? scene.windows.first
        return scene.traitCollection.horizontalSizeClass == .compact
            && (window.map {
                $0.traitCollection.verticalBarEdge != .unspecified
            } ?? false)
    }

    /// Duo inner display, either orientation.
    /// Size classes exist on every supported OS,
    /// so this read is official on all of them.
    static var duoInner: Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        guard let scene = UIApplication.shared.appWindowScene else { return false }
        return scene.traitCollection.horizontalSizeClass == .regular
            && scene.traitCollection.verticalSizeClass == .regular
    }

    /// Either Duo display. nil pre-27.1 when the
    /// inner read is false and the outer display
    /// cannot be told officially yet.
    static var duo: Bool? {
        if duoInner { return true }
        return duoOuter
    }
}

@MainActor
final class AlohaLandscapeState: ObservableObject {
    static let shared = AlohaLandscapeState()
    @Published private(set) var isLandscape = false
    /// Coda iPad wide form (MainWindow.swift:491-499
    /// wideBottomBar, GlassTabBar.swift:449-450): the
    /// Duo inner display unfolded is a large screen
    /// like iPad (Jack 2026-12-18), regular in both
    /// size classes; the outer display landscape is
    /// regular-width but compact-height (phone form,
    /// IOSMainWindow.swift:820-823 isPhoneLandscape).
    /// Read off the live scene traits, never SwiftUI
    /// @Environment (stale across a fold).
    @Published private(set) var isWideScreen = false
    /// iPhone Duo OUTER display in landscape (Jack
    /// 2026-12-21): only there the chrome bar narrows
    /// its icon spacing. Read officially
    /// (AlohaOfficialForm.duoOuter: compact width +
    /// verticalBarEdge) with compact height for
    /// landscape; pre-27.1 keeps the old outer-panel
    /// geometry fallback. Inner display and ordinary
    /// phones never narrow.
    @Published private(set) var isDuoOuterLandscape = false
    /// Wide portrait (Duo inner / iPad portrait):
    /// regular/regular size classes, not landscape
    /// (official read, Prepare your app for iPhone
    /// Duo). The minimized tab bar's inline accessory
    /// has room for prev/next there, unlike a phone.
    @Published private(set) var isWidePortrait = false
    /// Duo outer portrait vertical-rail form: portrait
    /// window where the system places its bars on a
    /// vertical edge (the native vertical navigation
    /// bar), read from Apple's verticalBarEdge trait
    /// (iOS 27.1+, Prepare your app for iPhone Duo).
    /// The system
    /// tab accessory anchors under that rail when the
    /// bar minimises and the mini player is clipped
    /// off the right edge (Jack 2026-12-26 17:24 HST
    /// artist screenshot), so this form carries the
    /// mini bar in the page inset instead of the
    /// accessory slot. Straight iPhone / inner screen
    /// report no vertical bar and keep the slot.
    @Published private(set) var isRailPortrait = false
    /// Live window width + horizontal safe insets, for
    /// the plugin's drawn mini bar. Jack 2026-12-30
    /// 02:27 HST: treat the Gnoix host's tab bar as
    /// the plugin's own tab bar. The IPA bar is the
    /// system tabViewBottomAccessory capsule of ITS
    /// tab bar (Apple docs: expanded above the bottom
    /// tab bar, or at the bottom of the tab's content
    /// view where there is no bottom tab bar -- the
    /// Duo outer portrait vertical-rail form), so
    /// the drawn bar is laid out the same way
    /// against the HOST tab bar: inside the column
    /// that tab bar leaves (the safe-area column the
    /// page inset already sits in, left of the host
    /// rail in rail portrait), centred in that
    /// column, never sized from the whole window.
    /// batchMW sized it windowWidth - 41 and shifted
    /// it by half the safe-inset difference: inside
    /// the narrower safe column that pushed the
    /// capsule's leading end off the screen edge,
    /// cover and all (Jack's 2026-12-30 02:23 HST
    /// plugin screenshot), longer than the IPA bar
    /// in his paired screenshot. Side inset within
    /// the column: 20.5 in the bottom-tab-bar form
    /// (the system capsule's own ~20.33pt inset,
    /// measured in the iOS 27 simulator, tab bar
    /// same width); 51.5 in the vertical-rail form,
    /// where Jack's IPA screenshot (466pt window,
    /// rail column ~393pt) shows the system capsule
    /// ~290pt long centred in that column, ~50pt
    /// from the screen edge and ~53pt from the rail.
    @Published private(set) var windowWidth: CGFloat = 0
    @Published private(set) var windowSafeLeft: CGFloat = 0
    @Published private(set) var windowSafeRight: CGFloat = 0
    /// Side inset of the plugin's drawn mini bar
    /// within the host tab bar's content column.
    /// Rail form read officially (isRailPortrait,
    /// verticalBarEdge) or off the host rail's own
    /// safe-area inset where the trait does not
    /// reach the plugin; portrait only, landscape
    /// keeps the bottom-bar inset.
    var drawnAccessorySideInset: CGFloat {
        let railForm = !isLandscape
            && (isRailPortrait
                || windowSafeLeft > 20
                || windowSafeRight > 20)
        return railForm ? 51.5 : 20.5
    }
    private var observers: [NSObjectProtocol] = []
    private var refreshToken = 0

    private init() {
        #if os(iOS)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        let center = NotificationCenter.default
        for name in [UIDevice.orientationDidChangeNotification,
                     UIApplication.didBecomeActiveNotification,
                     UIScene.didActivateNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AlohaLandscapeState.shared.refreshSoon() }
            })
        }
        #endif
        // Never refresh() synchronously here: refresh()
        // reads window.safeAreaInsets, UIKit computing
        // safe area re-enters the SwiftUI graph for
        // status-bar visibility, the root body reads
        // AlohaLandscapeState.shared again while this
        // static-let initializer is still inside its
        // swift_once, and the same-thread recursive
        // once traps at launch (#634). Defer the first
        // read to the next main-runloop turn, after
        // the once has completed.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Re-read the scene now. A visible surface calls
    /// this on geometry change (rotation/fold), so the
    /// state follows even if a notification is missed.
    func refresh() {
        #if os(iOS)
        guard let scene = UIApplication.shared.appWindowScene else { return }
        // Jack 2026-12-18 split-screen: the window's own
        // bounds decide, never interfaceOrientation — in
        // multitasking split view the device/interface is
        // landscape while this window is a portrait half,
        // and the bottom bar must take the portrait form.
        // Window wider than tall = landscape form, taller
        // than wide = portrait form; geometry-change
        // refresh() calls make split/fold switches live.
        let window = scene.keyWindow ?? scene.windows.first
        let bounds = window?.bounds ?? scene.coordinateSpace.bounds
        let landscape = bounds.width > bounds.height && bounds.width > 0
        if landscape != isLandscape { isLandscape = landscape }
        if bounds.width != windowWidth { windowWidth = bounds.width }
        let safeLeft = window?.safeAreaInsets.left ?? 0
        let safeRight = window?.safeAreaInsets.right ?? 0
        if safeLeft != windowSafeLeft { windowSafeLeft = safeLeft }
        if safeRight != windowSafeRight { windowSafeRight = safeRight }
        let traits = scene.traitCollection
        // Official size-class read only (Prepare your
        // app for iPhone Duo): regular/regular is the
        // wide form (Duo inner / iPad); no width
        // threshold guessing the device. A narrow
        // split-view window reads compact and stays
        // in the phone form, as Apple intends.
        let wide = landscape
            && traits.horizontalSizeClass == .regular
            && traits.verticalSizeClass == .regular
        if wide != isWideScreen { isWideScreen = wide }
        let duoOuter: Bool
        if let officialOuter = AlohaOfficialForm.duoOuter {
            // Compact height = outer landscape;
            // outer portrait is compact/regular.
            duoOuter = officialOuter
                && traits.verticalSizeClass == .compact
        } else {
            // Pre-27.1: no vertical-bar trait; old
            // outer-panel geometry fallback unchanged.
            duoOuter = landscape && !wide
                && UIDevice.current.userInterfaceIdiom == .phone
                && (640...710).contains(bounds.width)
                && (430...500).contains(bounds.height)
        }
        if duoOuter != isDuoOuterLandscape {
            isDuoOuterLandscape = duoOuter
        }
        let widePortrait = !landscape
            && traits.horizontalSizeClass == .regular
            && traits.verticalSizeClass == .regular
        if widePortrait != isWidePortrait {
            isWidePortrait = widePortrait
        }
        // Apple's own vertical-bar read (Prepare your
        // app for iPhone Duo; SwiftUI toolbarVerticalEdge
        // / UIKit verticalBarEdge, iOS 27.1+): the trait
        // reports the system's preferred vertical-bar
        // edge, .unspecified where the system never
        // places a vertical bar. Combined with the
        // portrait posture above it replaces the old
        // safe-area-inset threshold guess. Pre-27.1
        // systems have no Duo vertical bar and keep the
        // inset fallback, behaviour unchanged.
        // Phone idiom only: iPad never takes the
        // Duo rail form (its sidebar is a different
        // system form), on either read.
        let railPortrait: Bool
        if #available(iOS 27.1, *) {
            railPortrait = !landscape
                && UIDevice.current.userInterfaceIdiom == .phone
                && (window.map {
                    $0.traitCollection.verticalBarEdge != .unspecified
                } ?? false)
        } else {
            railPortrait = !landscape
                && UIDevice.current.userInterfaceIdiom == .phone
                && (window.map {
                    $0.safeAreaInsets.left > 20
                        || $0.safeAreaInsets.right > 20
                } ?? false)
        }
        if railPortrait != isRailPortrait {
            isRailPortrait = railPortrait
        }
        #endif
    }

    /// The scene's orientation can lag the device
    /// notification by a turn of the run loop (and the
    /// rotation animation by more): re-read now, next
    /// turn, and after the turn would have finished.
    private func refreshSoon() {
        refresh()
        refreshToken += 1
        let token = refreshToken
        for delay in [0.05, 0.45] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.refreshToken == token else { return }
                self.refresh()
            }
        }
    }
}

/// Coda wide Cover Flow toggle (GlassTabBar.swift:
/// 716-758 WideTopChromeTrailing, MainWindow.swift:
/// 464-481 wideFloatingOverlays): on iPad/wide the
/// Cover Flow switch lives in the top chrome, and
/// turning it off shows the ordinary page. Phone
/// landscape has no such toggle in Coda (Cover Flow
/// is the landscape form itself, IOSMainWindow.swift:
/// 1008-1042); Jack 2026-12-21 asked for the same
/// top-trailing switch on the Duo OUTER landscape
/// too, so this gates the wide form and the Duo
/// outer form (isDuoOuterLandscape) — ordinary slab
/// phones keep Coda's always-Cover-Flow landscape.
final class AlohaWideCoverFlowState: ObservableObject {
    static let shared = AlohaWideCoverFlowState()
    @Published var enabled = true
    private init() {}
}

#if os(iOS)
/// Coda's left/right page push for a tab chosen from
/// code (the landscape nav capsule), adapted from
/// `NativeTabPush` (IOSMainWindow.swift:1382-1538) with
/// `AppAnimation.PageSlide` timing (Theme.swift:
/// 191-196: 0.38s, timingCurve 0.32/0.72/0/1): the
/// shown page's picture covers the tab view's own
/// cross-fade and moves out while the container brings
/// the next page in from the side the capsule order
/// points to; the fade itself is dropped. `prepare()`
/// before the selection/path change, `run` after it.
@MainActor
enum AlohaPageSlide {
    static let duration: Double = 0.38
    private static var timing: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
    }

    @MainActor
    final class Prepared {
        private let controller: UITabBarController
        private let container: UIView
        private let picture: UIView?
        /// The visible tab and its navigation top page
        /// when the picture was taken. Aloha's shortcut
        /// sections mostly fold into More (the default
        /// bar holds home/playlists/search/history), so
        /// a shortcut switch usually keeps the visible
        /// tab and swaps the page on More's navigation
        /// stack instead of switching tabs as Coda's
        /// does (IOSMainWindow.swift:1302-1315).
        private let initialIndex: Int
        private let initialTop: ObjectIdentifier?

        init(controller: UITabBarController, container: UIView, picture: UIView?) {
            self.controller = controller
            self.container = container
            self.picture = picture
            initialIndex = controller.selectedIndex
            initialTop = AlohaPageSlide.navigationTop(in: controller.selectedViewController)
                .map(ObjectIdentifier.init)
        }

        func cancel() { picture?.removeFromSuperview() }

        /// Wait until the tab view has actually put the
        /// target page in (some frames after the
        /// selection change), then push. Coda
        /// `Prepared.run` (IOSMainWindow.swift:
        /// 1421-1432). When the visible tab stays (a
        /// More-folded destination swap) Coda's check
        /// passes at once, before SwiftUI has applied
        /// the path change: the push then starts over
        /// the old page and the navigation stack's own
        /// push fights it, so the switch never read as
        /// Coda's left/right (Jack, dev172). Wait for
        /// the stack's top page to change as well —
        /// the same "target page is in" fact Coda's
        /// check reads off the tab swap.
        func run(forward: Bool, tab index: Int, hidesOld: Bool = false, hidesNew: Bool = false) {
            var waited = 0
            func check() {
                let tabShown = controller.selectedIndex == index
                    && controller.selectedViewController?.viewIfLoaded?.isDescendant(of: container) == true
                let pageSwapped = index != initialIndex
                    || AlohaPageSlide.navigationTop(in: controller.selectedViewController)
                        .map(ObjectIdentifier.init) != initialTop
                if (tabShown && pageSwapped) || waited > 60 { return start(forward: forward, hidesOld: hidesOld, hidesNew: hidesNew) }
                waited += 1
                DispatchQueue.main.async(execute: check)
            }
            check()
        }

        private func start(forward: Bool, hidesOld: Bool, hidesNew: Bool) {
            // Coda Prepared.start (IOSMainWindow.swift:1421-1466):
            // a page under a Cover Flow row is never shown —
            // hidesOld hides the picture, hidesNew holds the
            // container at opacity 0 until the row covers it.
            if hidesOld { picture?.isHidden = true }
            let width = container.bounds.width
            let side: CGFloat = forward ? 1 : -1
            CATransaction.begin()
            if hidesNew {
                let hide = CABasicAnimation(keyPath: "opacity")
                hide.fromValue = 0
                hide.toValue = 0
                hide.duration = AlohaPageSlide.duration + 0.3
                container.layer.add(hide, forKey: "aloha.tabHide")
            }
            CATransaction.setCompletionBlock { [picture] in picture?.removeFromSuperview() }
            // A turn mid-push can strand the picture:
            // its outgoing animation holds forwards
            // and the completion above may never run,
            // leaving the old-orientation picture over
            // the page — rotation blank (Jack
            // 2026-12-16). The push is 0.38s; past it
            // the picture has no business on screen.
            if let picture {
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + AlohaPageSlide.duration + 0.35) {
                    picture.removeFromSuperview()
                }
            }
            let incoming = CABasicAnimation(keyPath: "transform.translation.x")
            incoming.fromValue = side * width
            incoming.toValue = 0
            incoming.isAdditive = true
            incoming.duration = AlohaPageSlide.duration
            incoming.timingFunction = AlohaPageSlide.timing
            container.layer.add(incoming, forKey: "aloha.tabPush")
            AlohaPageSlide.dropFades(in: container, depth: 4)
            if let picture {
                let outgoing = CABasicAnimation(keyPath: "transform.translation.x")
                outgoing.fromValue = 0
                outgoing.toValue = -side * width
                outgoing.duration = AlohaPageSlide.duration
                outgoing.timingFunction = AlohaPageSlide.timing
                outgoing.fillMode = .forwards
                outgoing.isRemovedOnCompletion = false
                picture.layer.add(outgoing, forKey: "aloha.tabPush")
            }
            CATransaction.commit()
            // The tab view starts its fade in this pass
            // or the next; drop it in both
            // (IOSMainWindow.swift:1470-1475).
            let container = container
            DispatchQueue.main.async {
                AlohaPageSlide.dropFades(in: container, depth: 4)
            }
        }
    }

    /// Coda `NativeTabPush.push` (IOSMainWindow.swift:
    /// 1390-1398): no picture could be prepared, so a
    /// system push transition on the page container
    /// slides the next page in over the same time and
    /// curve (Coda `slide`'s fallback, :1285).
    static func push(forward: Bool) {
        guard let container = pages()?.container else { return }
        let transition = CATransition()
        transition.type = .push
        transition.subtype = forward ? .fromRight : .fromLeft
        transition.duration = duration
        transition.timingFunction = timing
        container.layer.add(transition, forKey: "aloha.tabPush")
    }

    /// The top page of the navigation stack inside a
    /// tab, if it has one.
    fileprivate static func navigationTop(in controller: UIViewController?) -> UIViewController? {
        guard let controller else { return nil }
        if let navigation = controller as? UINavigationController {
            return navigation.topViewController
        }
        for child in controller.children {
            if let top = navigationTop(in: child) { return top }
        }
        return nil
    }

    static func prepare() -> Prepared? {
        guard let (controller, container) = pages(),
              let host = container.superview else { return nil }
        let picture = container.snapshotView(afterScreenUpdates: false)
        if let picture {
            picture.frame = container.frame
            picture.isUserInteractionEnabled = false
            host.insertSubview(picture, aboveSubview: container)
        }
        return Prepared(controller: controller, container: container, picture: picture)
    }

    /// Row-involved switch: the single Cover Flow screen
    /// is the only moving layer, so no snapshot, no
    /// container push, no hide animation (its expiry
    /// flashed the page back — white flash, dev182).
    /// Only the tab view's own cross-fade is dropped, in
    /// this pass and the next (IOSMainWindow.swift:
    /// 1470-1475), so no ghost titles show in the strip
    /// the row is covering/revealing.
    static func dropTabFade() {
        guard let container = pages()?.container else { return }
        dropFades(in: container, depth: 4)
        DispatchQueue.main.async {
            dropFades(in: container, depth: 4)
            DispatchQueue.main.async { dropFades(in: container, depth: 4) }
        }
    }

    /// Cross-fades only: opacity animations and
    /// transitions, not the page's own motion
    /// (IOSMainWindow.swift:1488-1500).
    fileprivate static func dropFades(in view: UIView, depth: Int) {
        let layer = view.layer
        for key in layer.animationKeys() ?? [] where !key.hasPrefix("aloha.") {
            guard let animation = layer.animation(forKey: key) else { continue }
            if animation is CATransition
                || (animation as? CAPropertyAnimation)?.keyPath == "opacity" {
                layer.removeAnimation(forKey: key)
            }
        }
        guard depth > 0 else { return }
        for subview in view.subviews { dropFades(in: subview, depth: depth - 1) }
    }

    /// The tab bar controller's child holding the pages
    /// (`UITransitionView`), beside the tab bar's own,
    /// found by layout (IOSMainWindow.swift:
    /// 1501-1521, windows searched across every scene
    /// as Coda does). Coda is phone-only, so its page
    /// container always fills the controller; Aloha's
    /// Duo inner display (regular both ways) puts the
    /// tab view in sidebar form, where the pages sit
    /// beside the sidebar and no subview is full-size
    /// — the full-size rule alone found nothing there
    /// and the landscape switch happened unanimated
    /// (Jack, dev172). In that form the page container
    /// is the largest visible subview that does not
    /// hold the tab bar; on a phone the full-size rule
    /// still picks exactly Coda's container.
    private static func pages() -> (controller: UITabBarController, container: UIView)? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter(\.isKeyWindow)
        for window in windows {
            guard let controller = tabBarController(in: window.rootViewController) else { continue }
            let container = controller.view.subviews.first { view in
                !view.isHidden && view.bounds.size == controller.view.bounds.size
                    && !controller.tabBar.isDescendant(of: view)
            } ?? controller.view.subviews
                .filter { view in
                    !view.isHidden && view.bounds.width > 0 && view.bounds.height > 0
                        && !controller.tabBar.isDescendant(of: view)
                }
                .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
            return container.map { (controller, $0) }
        }
        return nil
    }

    private static func tabBarController(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = tabBarController(in: child) { return tabs }
        }
        return nil
    }
}
#endif

/// The app mounts the landscape chrome bar at its window
/// root (every main page, settings included); pages then
/// keep their own mini strip down in landscape so the bar
/// is never doubled. The plugin sets nothing: its pages
/// carry the bar themselves (`alohaPlayerInset`).
private struct AlohaLandscapeChromeAtRootKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var alohaLandscapeChromeAtRoot: Bool {
        get { self[AlohaLandscapeChromeAtRootKey.self] }
        set { self[AlohaLandscapeChromeAtRootKey.self] = newValue }
    }
}

#if os(iOS)
/// Coda `TabBarInk` (IOSMainWindow.swift:1680-1688): the
/// colour of the tab bar's own unselected titles right
/// now — black, or white while the bar sits over
/// something dark. The 沉浸 tab accessory's mini player
/// uses the same; nil until the titles are found.
@MainActor
final class AlohaTabBarInk: ObservableObject {
    static let shared = AlohaTabBarInk()
    @Published fileprivate(set) var isLight: Bool?
    var color: Color? { isLight.map { $0 ? .white : .black } }
}

/// Jack 2026-12-26 16:45 HST: 导航栏的深浅和迷你
/// 播放条也跟随映匣点播系统的深浅. Yingxia's
/// on-demand detail decides light/dark from the
/// cover's sampled colour alone —
/// `dark = paint?.isDark ?? true`
/// (App/DiscoverDetailView.swift:67), `isDark` the
/// 0.2126/0.7152/0.0722 luminance under 0.58
/// (App/DiscoverArtwork.swift:18) — then foreground
/// white/black, the environment scheme and
/// `toolbarColorScheme(..., for: .navigationBar)`
/// all take that one verdict
/// (DiscoverDetailView.swift:313-323). Its hero
/// pages do the same while the hero shows, and fall
/// back to the app scheme without one
/// (App/DiscoverView.swift:453,
/// App/WatchNowPhone.swift:87); every other page
/// takes the app's resolved scheme — custom theme
/// first, then the appearance pick, then the system
/// (App/ColorThemes.swift:425-428) — with the tab
/// accent fixed by that scheme, never resolved by
/// the glass over the page (App/RootView.swift:
/// 999-1005 `TabBarTint`). Yingxia's on-demand side
/// has no mini player; its music mini strip takes
/// the app resolved scheme and primary ink, no sync
/// of its own (App/MusicMiniPlayer.swift:45-91,
/// 145-167). Mapping, stated: while an Aloha detail
/// cover shows, its paint verdict is the one source
/// for navigation bar (toolbarColorScheme, HZ) and
/// mini player (this store, read by the ink sync
/// and the drawn-glass mini forms); leaving the
/// detail clears it and the page/theme verdict
/// below decides again — switch-back by clearing,
/// never by a stale override. The automatic
/// switching itself stays (Jack 2026-12-26 15:20);
/// only its decision source on detail pages is now
/// Yingxia's. Colour theme stays selection-accent
/// only there: the cover colour outranks the theme
/// canvas on a detail page, the canvas decides
/// everywhere else.
@MainActor
final class AlohaDetailSchemeVerdict: ObservableObject {
    static let shared = AlohaDetailSchemeVerdict()
    static let changed = Notification.Name(
        "aloha.detailSchemeVerdict.changed")
    /// Topmost showing detail's verdict; nil off
    /// detail pages.
    @Published private(set) var isDark: Bool?
    /// Stacked details (album -> artist -> album):
    /// each cover modifier owns a token, the last
    /// showing one wins, popping restores the one
    /// under it instead of clearing to the theme.
    private var entries: [(token: UUID, isDark: Bool)] = []

    func set(_ token: UUID, isDark: Bool) {
        if let index = entries.firstIndex(
            where: { $0.token == token }) {
            entries[index].isDark = isDark
        } else {
            entries.append((token, isDark))
        }
        publish()
    }

    func clear(_ token: UUID) {
        entries.removeAll { $0.token == token }
        publish()
    }

    private func publish() {
        let top = entries.last?.isDark
        guard top != isDark else { return }
        isDark = top
        NotificationCenter.default.post(
            name: Self.changed, object: nil)
    }
}

/// Coda `TabAccessoryGlassSync` (IOSMainWindow.swift:
/// 1690-1812), line for line: over dark content iOS
/// gives the container holding both the tab bar and
/// the accessory a dark style. The bar keeps its own
/// titles out of that until its glass really is dark;
/// the accessory has no such exception, so its content
/// turned white beside black titles. This copies the
/// bar's title color to `AlohaTabBarInk` for the mini
/// player's content, and gives the accessory's glass
/// the matching style. iOS 26 only — before it there
/// is no accessory.
///
/// Jack 2026-12-22: 按 Coda 就没有错. The Aloha-only
/// probes added 2026-12-21/22 (unselected-icon tint,
/// median of candidates, sidebar-first root) are
/// removed: an icon's `tintColor` property is not its
/// rendered color under the glass container's style
/// exception, so the median read black beside white
/// icons in dark mode and white beside black icons on
/// a light page. Coda reads one thing only — a plain
/// (unselected) tab title's `textColor` — and so does
/// this, in Coda's order, with Coda's guard, cache,
/// trait registration, timer and glass override.
///
/// Jack 2026-12-26 16:21 (Build #621: 完全没修复):
/// 先适配好深浅，再上配色主题. Two layers, in order.
/// Layer 1 is Coda's mechanism alone and decides
/// wherever the system shows its hand: copy the
/// unselected titles' colour (bottom bar, or the
/// sidebar rail's own labels in the form Coda never
/// meets — Coda's bar is always the bottom bar,
/// IOSMainWindow.swift:1097,1111-1132) and override
/// only the accessory's own glass. The override
/// never lands on a container holding the tab bar:
/// batchHU did that in the rail hierarchy, which
/// froze the navigation bar itself at the theme
/// canvas, killed its automatic light/dark switch
/// over dark/light pages, and made the titles agree
/// with our own style — nothing could switch back.
/// Layer 2, the colour theme, only stands in where
/// no title exists to copy (tab labels switched
/// off, an icon-only rail): the canvas under the
/// bottom bar, the sidebar region under the rail.
/// It never outranks a title the system drew.
@available(iOS 26.0, *)
@MainActor
private final class AlohaTabAccessoryGlassSync {
    private weak var tabs: UITabBarController?
    private var locate: (() -> UITabBarController?)?
    private weak var label: UILabel?
    /// The view trait-registered for style flips when
    /// there is no title label to register (forms
    /// above); Coda registers the label itself.
    private weak var registered: UIView?
    private var registration: (any UITraitChangeRegistration)?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Layer 2 only: whether the colour theme's
    /// canvas under the bottom bar (mixed/custom
    /// canvas, else the page backdrop, in the
    /// resolved scheme) is dark, and likewise the
    /// sidebar region under the rail. Fed from
    /// SwiftUI (`AlohaApp`), where the theme and
    /// scheme live; consulted only where no title
    /// exists to copy, never over one.
    var themeChromeIsDark = false
    var themeRailIsDark = false
    /// Every view this sync has written an override
    /// style to. An override left on a container the
    /// hierarchy no longer uses — or on the shared
    /// container after the form changes — is what
    /// could not switch back (Jack 2026-12-26
    /// 15:20): it kept the previous page's style and,
    /// where it held the tab bar, poisoned the title
    /// reading into agreeing with itself. Tracked
    /// here and cleared the moment it is not the
    /// current glass.
    private var overridden: [WeakView] = []
    /// Title labels found by the last tree walk (heat,
    /// Jack 2026-12-26 整体发热): the 0.4 s tick used to
    /// re-walk the whole tab bar — and, in the rail form,
    /// the whole tab-controller view hunting the sidebar —
    /// on every pass, forever, in the foreground. The
    /// labels and the sidebar are cached and re-read in
    /// place; a rebuild (labels out of the window, sidebar
    /// off screen) falls back to the walk, so layer 1
    /// still copies the titles the system actually drew.
    private var cachedLabels: [WeakView] = []
    private weak var cachedSidebar: UIView?

    private final class WeakView {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }

    /// Theme/scheme picked in Settings: re-decide at
    /// once, not at the next 0.4s tick. A title-led
    /// pass ignores both values, so a theme pick can
    /// never disturb layer 1.
    func updateThemeChromeIsDark(_ dark: Bool, railDark: Bool) {
        guard themeChromeIsDark != dark
            || themeRailIsDark != railDark else { return }
        themeChromeIsDark = dark
        themeRailIsDark = railDark
        if locate != nil { refresh() }
    }

    func start(locating locate: @escaping () -> UITabBarController?) {
        // The probe's updateUIView calls this on every
        // SwiftUI update of the root background — during
        // playback that is the progress tick's cadence,
        // and each call re-ran a full refresh (locate
        // walk, title walk, sidebar walk) on top of the
        // 0.4 s timer (heat, Jack 2026-12-26). Starting
        // is once; theme picks re-decide through
        // updateThemeChromeIsDark, foregrounding through
        // the observer below, and the timer catches the
        // rest exactly as Coda's does.
        let alreadyStarted = self.locate != nil
        self.locate = locate
        if alreadyStarted { return }
        if observers.isEmpty {
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.stop() }
                },
                center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.resume() }
                },
                // A detail cover's paint verdict landed
                // or cleared (Jack 2026-12-26 16:45):
                // re-decide now, not at the next tick,
                // so entering/leaving a detail switches
                // the mini player with the navigation
                // bar and switches back on leaving.
                center.addObserver(forName: AlohaDetailSchemeVerdict.changed, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                },
            ]
        }
        resume()
    }

    deinit {
        timer?.invalidate()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Trait changes report a switch at once. The bar also
    /// rebuilds its titles, which ends that registration
    /// silently, so a slow check finds the new ones.
    private func resume() {
        guard locate != nil else { return }
        // Started while backgrounded (a root rebuild
        // behind the lock screen): no timer until the
        // foreground observer fires — refresh() also
        // refuses to walk the tree back there.
        guard UIApplication.shared.applicationState != .background
        else { return }
        refresh()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.refresh() }
        }
        timer.tolerance = 0.1
        // Common modes: the bar switches while the page is
        // being scrolled.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Page push/switch updates the probe; re-decide at
    /// once and once more next runloop, when the
    /// accessory has landed in the window after the
    /// transition (628: only foreground return, which
    /// rebuilds the hierarchy, made it normal).
    func refreshNow() {
        refresh()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Sync switched off (经典 picked, probe left the
    /// window): hand every glass back to the system.
    /// Backgrounding only `stop()`s — the style stands
    /// and `resume()` re-decides on return.
    func teardown() {
        // A later start() must run in full again.
        locate = nil
        stop()
        for box in overridden {
            box.view?.overrideUserInterfaceStyle = .unspecified
        }
        overridden = []
    }

    /// Clear overrides on views that are no longer
    /// the accessory's glass (form changed, container
    /// rebuilt): a stale override is what could not
    /// switch back.
    private func clearStaleOverrides(except target: UIView?) {
        overridden = overridden.filter { box in
            guard let view = box.view else { return false }
            guard view !== target else { return true }
            view.overrideUserInterfaceStyle = .unspecified
            return false
        }
    }

    private func refresh() {
        // Nobody can see the bar or the mini player in
        // the background; the last colour stands and
        // resume() re-decides on return (heat).
        guard UIApplication.shared.applicationState != .background
        else { return }
        // Re-locate every pass: a style pick or fold
        // rebuilds the TabView, and a cached controller
        // from before it would keep deciding for a bar
        // no longer on screen (the probe itself
        // survives the rebuild in the background).
        let found = locate?()
        if found !== tabs {
            tabs = found
            label = nil
            cachedLabels = []
            cachedSidebar = nil
            if let registered, let registration {
                registered.unregisterForTraitChanges(registration)
            }
            registered = nil
            registration = nil
            clearStaleOverrides(except: nil)
        }
        // Off screen (turned, or under a full-screen
        // player) the last colour stands — Coda's
        // guard, with the sidebar form as the one
        // addition: the bar hidden/not showing but a
        // sidebar showing is not "off screen", it is
        // the form.
        guard let tabs, tabs.view.window != nil else { return }
        let barShowing = !tabs.isTabBarHidden
            && tabs.tabBar.window != nil
            && Self.isOnScreen(tabs.tabBar)
        // Switch-back first: an override on a container
        // this form no longer uses is cleared before
        // any title is read.
        clearStaleOverrides(except: accessoryGlass)
        // Yingxia on-demand verdict first (Jack
        // 2026-12-26 16:45): while a detail cover
        // shows, its sampled colour decides the mini
        // player's ink and accessory glass exactly as
        // it decides the navigation bar
        // (DiscoverDetailView.swift:67,313-323) — the
        // copied titles and the theme canvas stand
        // down, so a light cover over a dark theme
        // (or the reverse) cannot split bar and mini
        // player. Cleared on leaving, the layers
        // below decide again: that is the switch-back.
        if let detailDark = AlohaDetailSchemeVerdict.shared.isDark {
            apply(isLight: detailDark)
            return
        }
        if barShowing {
            if label.map({ !Self.isPlainTitle($0) }) ?? true {
                label = Self.plainTitle(in: tabs.tabBar)
            }
            // Layer 1: every plain title, majority
            // side. The selected title is excluded by
            // saturation (Coda), but a near-grey theme
            // accent (Classic/Graphite) passes that
            // test, and copying the one selected label
            // when it happened to be first was an
            // inaccuracy Coda never meets — it has no
            // colour themes. Unselected titles are the
            // majority in every bar Aloha builds. The
            // titles are the system's own verdict over
            // the page actually showing — dark hero,
            // light theme page, pushed detail — so
            // this switches both ways and back.
            let grays = titleGrays(in: tabs.tabBar)
            if !grays.isEmpty {
                if let label { register(on: label) }
                let light = grays.filter { $0 > 0.5 }.count
                apply(isLight: light * 2 > grays.count)
                return
            }
            // Labels off: no title Coda could copy.
            // Layer 2 stands in — the theme canvas the
            // bar floats over (light pink theme, light
            // glass, black ink; a dark or custom-dark
            // canvas, the reverse), exact in both
            // directions where the window scheme alone
            // missed custom/mixed canvases.
            register(on: tabs.tabBar)
            apply(isLight: themeChromeIsDark)
            return
        }
        if let sidebar = sidebarView(in: tabs.view) {
            // Rail form (经典 on Duo): layer 1 reads
            // the rail's own unselected labels the
            // same way; an icon-only rail has none,
            // so layer 2's sidebar region stands in.
            let grays = titleGrays(in: sidebar)
            register(on: sidebar)
            if !grays.isEmpty {
                let light = grays.filter { $0 > 0.5 }.count
                apply(isLight: light * 2 > grays.count)
            } else {
                apply(isLight: themeRailIsDark)
            }
        }
        // Neither form showing: last colour stands.
    }

    /// Coda's publish + glass override, verbatim in
    /// effect (IOSMainWindow.swift:1757-1772).
    private func apply(isLight: Bool) {
        let ink = AlohaTabBarInk.shared
        if ink.isLight != isLight {
            withAnimation(.easeInOut(duration: 0.25)) { ink.isLight = isLight }
        }
        let style: UIUserInterfaceStyle = isLight ? .dark : .light
        // Never a container holding the tab bar: that
        // is the navigation bar's own automatic
        // light/dark switch, not ours to freeze.
        if let glass = accessoryGlass,
           let tabs, !tabs.tabBar.isDescendant(of: glass) {
            if !overridden.contains(where: { $0.view === glass }) {
                overridden.append(WeakView(glass))
            }
            if glass.overrideUserInterfaceStyle != style {
                UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    glass.overrideUserInterfaceStyle = style
                }
            }
        }
    }

    private func register(on view: UIView) {
        guard registered !== view else { return }
        if let registered, let registration {
            registered.unregisterForTraitChanges(registration)
        }
        registration = view.registerForTraitChanges(
            [UITraitUserInterfaceStyle.self]
        ) { [weak self] (_: UIView, _) in self?.refresh() }
        registered = view
    }

    /// The accessory's outermost own view, which its glass
    /// sits in: the last one on the way up that does not
    /// hold the tab bar as well (Coda verbatim,
    /// IOSMainWindow.swift:1774-1783). In the rail
    /// hierarchy the walk may stop at the content view
    /// itself; the override then reaches the content
    /// and the copied ink still matches the titles,
    /// while the system glass keeps its own automatic
    /// switch — stated gap, never "fixed" by styling
    /// the shared container (batchHU, reverted).
    private var accessoryGlass: UIView? {
        guard let tabs, let content = tabs.bottomAccessory?.contentView, content.window != nil else { return nil }
        var view = content
        while let parent = view.superview, parent !== tabs.view, !tabs.tabBar.isDescendant(of: parent) {
            view = parent
        }
        // Reached the window without meeting the tab bar:
        // not a hierarchy we know.
        return view is UIWindow ? nil : view
    }

    private static func plainTitle(in view: UIView) -> UILabel? {
        for child in view.subviews where !child.isHidden {
            if let label = child as? UILabel, isPlainTitle(label) { return label }
            if let label = plainTitle(in: child) { return label }
        }
        return nil
    }

    /// Grays of every plain (unselected) title in
    /// the bar; see the majority note in `refresh`.
    /// Cached labels are re-read in place (heat); the
    /// walk runs only when the cache no longer sits
    /// in this bar — a rebuild, a form change. Every
    /// text label is cached, selected included: its
    /// accent reads nil today and a plain gray after
    /// the next tab switch, which is exactly the
    /// switch-back layer 1 must see.
    private func titleGrays(in root: UIView) -> [CGFloat] {
        let cached = cachedLabels.compactMap { $0.view as? UILabel }
            .filter { $0.window != nil && !$0.isHidden
                && $0.text?.isEmpty == false }
        if !cached.isEmpty,
           cached.allSatisfy({ $0.isDescendant(of: root) }) {
            return cached.compactMap { Self.gray(of: $0) }
        }
        let labels = Self.allTitleLabels(in: root)
        cachedLabels = labels.map { WeakView($0) }
        return labels.compactMap { Self.gray(of: $0) }
    }

    private static func allTitleLabels(in view: UIView) -> [UILabel] {
        var labels: [UILabel] = []
        for child in view.subviews where !child.isHidden {
            if let label = child as? UILabel,
               label.window != nil,
               label.text?.isEmpty == false {
                labels.append(label)
            }
            labels += allTitleLabels(in: child)
        }
        return labels
    }

    /// The rail's sidebar, cached (heat): the hunt
    /// walks the whole tab-controller view, page
    /// included. A cached sidebar still on screen in
    /// this controller is the same view the walk
    /// would return; anything else re-walks.
    private func sidebarView(in root: UIView) -> UIView? {
        if let cachedSidebar, cachedSidebar.isDescendant(of: root),
           Self.isOnScreen(cachedSidebar) {
            return cachedSidebar
        }
        let found = Self.visibleSidebar(in: root)
        cachedSidebar = found
        return found
    }

    private static func isPlainTitle(_ label: UILabel) -> Bool {
        label.window != nil && !label.isHidden && label.text?.isEmpty == false && gray(of: label) != nil
    }

    /// How light the title is drawn, or nil for the
    /// selected one in the accent color.
    private static func gray(of label: UILabel) -> CGFloat? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard let color = label.textColor?.resolvedColor(with: label.traitCollection),
              color.getRed(&red, green: &green, blue: &blue, alpha: &alpha),
              alpha > 0.9,
              max(red, green, blue) - min(red, green, blue) < 0.12 else { return nil }
        return (red + green + blue) / 3
    }

    /// Duo sidebar form only (not in Coda): the
    /// outermost sidebar-named view actually showing.
    private static func visibleSidebar(in view: UIView) -> UIView? {
        var found: [UIView] = []
        func walk(_ view: UIView) {
            for child in view.subviews where !child.isHidden && child.alpha > 0.01 {
                if String(describing: type(of: child))
                    .localizedCaseInsensitiveContains("sidebar"),
                   isOnScreen(child) {
                    found.append(child)
                }
                walk(child)
            }
        }
        walk(view)
        return found.max(by: {
            $0.bounds.width * $0.bounds.height
                < $1.bounds.width * $1.bounds.height
        })
    }

    /// Really showing: in a window, no hidden/faded
    /// ancestor, frame intersecting the window. The
    /// replaced tab bar fails the last test even
    /// though it never leaves the hierarchy.
    private static func isOnScreen(_ view: UIView) -> Bool {
        guard let window = view.window, view.bounds.width > 0,
              view.bounds.height > 0 else { return false }
        var ancestor: UIView? = view
        while let current = ancestor {
            if current.isHidden || current.alpha <= 0.01 { return false }
            ancestor = current.superview
        }
        return view.convert(view.bounds, to: window)
            .intersects(window.bounds)
    }
}

/// Coda `NativeTabBarVisibility` (IOSMainWindow.swift:
/// 1639-1678): hide/show the system tab bar through its
/// `UITabBarController`, so a turned phone's sidebar/tab
/// bar gives way to `AlohaLandscapeChromeBar`. In 沉浸
/// it also runs the accessory glass sync above in
/// both mini-bar sets: 沉浸's bottom bar and 经典's
/// Duo rail each carry the accessory, and gating the
/// sync to 沉浸 left the rail form — the very form
/// the stand-in was written for — never running it
/// (Jack 2026-12-26 16:21, Build #621 完全没修复).
struct AlohaNativeTabBarVisibility: UIViewRepresentable {
    let hidesBar: Bool
    var syncsAccessoryInk = false
    /// Colour theme canvas/sidebar darkness, for
    /// the ink sync's layer-2 stand-in only
    /// (`AlohaApp` computes both from palette +
    /// scheme).
    var themeChromeIsDark = false
    var themeRailIsDark = false

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.hidesBar = hidesBar
        probe.syncsAccessoryInk = syncsAccessoryInk
        probe.themeChromeIsDark = themeChromeIsDark
        probe.themeRailIsDark = themeRailIsDark
        probe.apply()
    }

    final class Probe: UIView {
        var hidesBar = false {
            didSet { if hidesBar != oldValue { attempts = 0 } }
        }
        private var attempts = 0
        /// The bar is hidden by us and owed a restore.
        private var didHideBar = false
        /// While the chrome bar replaces the sidebar, the
        /// tab controller can re-inset the page beside the
        /// hidden sidebar on any later layout pass (tab
        /// switch, safe-area change) long after apply()'s
        /// one-shot reclaim — dev193 推荐/探索 still sat
        /// ~a sidebar-width right of the edge. A display
        /// link re-asserts the reclaim, but the full
        /// reclaim walks the whole controller tree and
        /// converts coordinates: run at display rate for
        /// as long as landscape lasts, that walk alone
        /// competed with every animation and drag on the
        /// main thread (Jack: 一直不流畅). Coda's probe
        /// has no loop at all (IOSMainWindow.swift:
        /// 1642-1678: apply on move/update only); the
        /// loop here is Duo-sidebar insurance, so it now
        /// ticks at 30Hz and each tick is a cheap check
        /// against the cached controller/containers —
        /// the tree walk runs only when something
        /// actually drifted (mode, selection, top page,
        /// bounds, a container frame, insets).
        var syncsAccessoryInk = false
        var themeChromeIsDark = false
        var themeRailIsDark = false
        private var inkSync: AnyObject?
        private var link: CADisplayLink?
        private weak var cachedTabs: UITabBarController?
        private weak var cachedSelected: UIViewController?
        private weak var cachedTop: UIViewController?
        private var cachedBounds: CGRect = .zero
        private var cachedContainers: [(box: WeakView, frame: CGRect)] = []

        private final class WeakView {
            weak var view: UIView?
            init(_ view: UIView) { self.view = view }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { stopLink(); clearCache(); stopInkSync() }
            apply()
        }

        /// Start/stop the accessory ink sync with the
        /// 沉浸 pick (Coda's probe starts it in `apply`,
        /// IOSMainWindow.swift:1655-1661).
        private func updateInkSync() {
            guard syncsAccessoryInk, window != nil else {
                stopInkSync()
                return
            }
            if #available(iOS 26.0, *) {
                let sync = (inkSync as? AlohaTabAccessoryGlassSync)
                    ?? AlohaTabAccessoryGlassSync()
                inkSync = sync
                sync.updateThemeChromeIsDark(themeChromeIsDark, railDark: themeRailIsDark)
                // batchIS: refreshNow() call removed — most
                // suspicious launch-path addition since 628
                // (probe update -> refresh -> override during
                // first layout); start()/resume() still refresh.
                sync.start { [weak self] in
                    guard let self, let root = self.window?.rootViewController
                    else { return nil }
                    return Self.tabBarController(in: root, containing: self)
                }
            }
        }

        private func stopInkSync() {
            if #available(iOS 26.0, *),
               let sync = inkSync as? AlohaTabAccessoryGlassSync {
                sync.teardown()
            }
            inkSync = nil
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Layout passes can land mid-animation; only
            // pay the tree walk when the cheap check says
            // the reclaim stopped holding.
            if hidesBar, !reclaimIsHolding() { reclaimContainer() }
        }

        override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
            super.traitCollectionDidChange(previousTraitCollection)
            // A turn/fold re-traits the window: re-assert
            // the bar's visibility for the orientation
            // now showing, so portrait always gets its
            // tab bar/sidebar back even if an earlier
            // apply raced the controller's layout.
            apply()
        }

        func apply() {
            guard window != nil else { return }
            updateInkSync()
            guard let root = window?.rootViewController,
                  let tabs = Self.tabBarController(in: root, containing: self) else {
                // At launch this probe can arrive before
                // the tab bar controller does (Coda
                // IOSMainWindow.swift:1655-1660 keeps
                // looking); retry a few turns, then stop.
                attempts += 1
                if attempts <= 10 {
                    DispatchQueue.main.async { [weak self] in self?.apply() }
                }
                return
            }
            if #available(iOS 18.0, *) {
                // Hiding the bar alone does not reclaim the
                // sidebar's space: in sidebar form the
                // controller keeps laying the page out beside
                // where the sidebar was and keeps its leading
                // safe-area inset on the page (dev193). Force
                // tab-bar form while the chrome bar is up —
                // the system then lays the page out full-width
                // itself and recomputes the safe area — and
                // hand the choice back (.automatic) with the
                // bar, so portrait/classic keep Duo's sidebar.
                // Only on the hide/restore transition, never
                // on every apply: Coda's probe touches nothing
                // but setTabBarHidden (IOSMainWindow.swift:
                // 1642-1678), and re-asserting .automatic /
                // sidebar.isHidden on each SwiftUI update kept
                // Duo's sidebar in its enlarged labelled form
                // (the form a long press summons) instead of
                // letting it settle back to icons.
                if hidesBar {
                    if tabs.mode != .tabBar { tabs.mode = .tabBar }
                    if !tabs.sidebar.isHidden { tabs.sidebar.isHidden = true }
                    didHideBar = true
                } else if didHideBar || tabs.isTabBarHidden {
                    // Coda's probe unconditionally mirrors
                    // hidesBar (IOSMainWindow.swift:
                    // 1665-1668). Gating restore on this
                    // probe instance's didHideBar lost the
                    // main navigation when SwiftUI remade
                    // the probe across a fold/turn: portrait
                    // apply saw didHideBar false and left
                    // the bar hidden (Jack 2026-12-14,
                    // inner portrait 回不去主导航栏).
                    // A hidden bar while hidesBar is false
                    // is ours to restore; when it is not
                    // hidden, mode/sidebar stay untouched
                    // (long-press enlarged sidebar settles).
                    didHideBar = false
                    if tabs.mode != .automatic { tabs.mode = .automatic }
                    if tabs.sidebar.isHidden { tabs.sidebar.isHidden = false }
                }
                if tabs.isTabBarHidden != hidesBar {
                    tabs.setTabBarHidden(hidesBar, animated: false)
                }
            } else {
                tabs.tabBar.isHidden = hidesBar
            }
            reclaimContainer()
            if hidesBar {
                startLink()
                // The turn's layout can land after this apply
                // and re-inset the page beside the hidden
                // sidebar (Duo outer landscape, Jack
                // 2026-12-13: whole page shifted right).
                DispatchQueue.main.async { [weak self] in self?.reclaimContainer() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    self?.reclaimContainer()
                }
            } else {
                stopLink()
                clearCache()
                tabs.view.setNeedsLayout()
            }
        }

        private func startLink() {
            guard link == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            // A safety net, not an animation driver: 10Hz
            // bounds a drift correction to a tenth of a
            // second (layoutSubviews reclaims at once on
            // any layout pass; this only catches drift
            // with no layout) without waking the main
            // thread 30x a second for all of landscape,
            // playing or paused (heat, Jack 2026-12-27).
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: 10, maximum: 10, preferred: 10)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func clearCache() {
            cachedTabs = nil
            cachedSelected = nil
            cachedTop = nil
            cachedBounds = .zero
            cachedContainers = []
        }

        /// The reclaim as last asserted still holds:
        /// same controller/selection/top page, tab-bar
        /// form kept, no container re-inset. Anything
        /// else (a push, a tab switch, a fold) fails
        /// here and the full reclaim re-asserts + recaches.
        private func reclaimIsHolding() -> Bool {
            guard let tabs = cachedTabs, tabs.view.window === window,
                  tabs.view.bounds == cachedBounds,
                  tabs.selectedViewController === cachedSelected,
                  AlohaPageSlide.navigationTop(in: tabs.selectedViewController) === cachedTop,
                  tabs.additionalSafeAreaInsets == .zero
            else { return false }
            if #available(iOS 18.0, *) {
                guard tabs.mode == .tabBar, tabs.sidebar.isHidden,
                      tabs.isTabBarHidden else { return false }
            }
            for (box, frame) in cachedContainers {
                guard let container = box.view, container.superview != nil
                else { return false }
                // Drift is a frame that moved from where
                // the reclaim left it into sidebar-inset
                // shape; a container legitimately smaller
                // elsewhere (left alone by the reclaim)
                // keeps holding at its cached frame.
                if container.frame != frame, container.frame != cachedBounds,
                   container.frame.minX > 0
                    || container.frame.width < cachedBounds.width {
                    return false
                }
            }
            return true
        }

        private func stopLink() {
            link?.invalidate()
            link = nil
        }

        @objc private func tick() {
            guard hidesBar, window != nil else { stopLink(); return }
            if !reclaimIsHolding() { reclaimContainer() }
        }

        /// Duo's outer landscape is regular-width, so the
        /// tab view takes sidebar form (Coda's phone
        /// landscape is compact, bottom-bar form, and never
        /// meets this): hiding the bar left the page
        /// container inset beside the gone sidebar, the
        /// whole page shifted right and clipped, and the
        /// explore shelves added the same leading safe area
        /// again. While the chrome bar replaces the
        /// sidebar, the page container is the full tab view.
        private func reclaimContainer() {
            guard hidesBar, window != nil,
                  let root = window?.rootViewController,
                  let tabs = Self.tabBarController(in: root, containing: self)
            else { return }
            if #available(iOS 18.0, *) {
                // A later layout pass can flip the controller
                // back to sidebar form (size-class change on
                // fold/turn); keep it in tab-bar form, sidebar
                // hidden, for as long as the chrome bar is up.
                if tabs.mode != .tabBar { tabs.mode = .tabBar }
                if !tabs.sidebar.isHidden { tabs.sidebar.isHidden = true }
                if !tabs.isTabBarHidden {
                    tabs.setTabBarHidden(true, animated: false)
                }
            }
            // Zero the additional insets on the controller
            // and every child: the sidebar's leading inset
            // rides on the selected page's controller, not
            // only on the tab controller itself, so zeroing
            // tabs alone (the dev193 code) left it in place.
            Self.zeroAdditionalInsets(in: tabs)
            // Every page container, not just the largest
            // subview: the transition view can already be
            // full-size while the selected page's view sits
            // inset inside it, so the old largest-only rule
            // matched a view that needed no reclaim and
            // returned. Direct subviews that do not hold the
            // tab bar, plus each child controller's view,
            // all take the full bounds.
            let bounds = tabs.view.bounds
            guard bounds.width > 0, bounds.height > 0 else { return }
            var containers = tabs.view.subviews.filter {
                !$0.isHidden && $0.bounds.width > 0 && $0.bounds.height > 0
                    && !tabs.tabBar.isDescendant(of: $0)
            }
            for child in tabs.children where child.view.superview != nil {
                if !containers.contains(child.view) {
                    containers.append(child.view)
                }
            }
            for container in containers where container.frame != bounds {
                // Only reclaim a container inset from the
                // leading edge (the sidebar's doing); a
                // container legitimately smaller elsewhere
                // (a centred sheet) is left alone.
                guard container.frame.minX > 0
                        || container.frame.width < bounds.width else { continue }
                container.frame = bounds
                container.setNeedsLayout()
            }
            cachedTabs = tabs
            cachedSelected = tabs.selectedViewController
            cachedTop = AlohaPageSlide.navigationTop(in: tabs.selectedViewController)
            cachedBounds = bounds
            cachedContainers = containers.map { (WeakView($0), $0.frame) }
        }

        private static func zeroAdditionalInsets(in controller: UIViewController) {
            if controller.additionalSafeAreaInsets != .zero {
                controller.additionalSafeAreaInsets = .zero
            }
            for child in controller.children {
                zeroAdditionalInsets(in: child)
            }
        }

        /// The deepest tab controller whose view contains the
        /// probe — in the plugin the host's tab controller is
        /// found first from the root, but the sidebar to
        /// reclaim is Aloha's own nested one.
        private static func tabBarController(in controller: UIViewController,
                                             containing probe: UIView) -> UITabBarController? {
            var candidates: [UITabBarController] = []
            func walk(_ controller: UIViewController) {
                if let tabs = controller as? UITabBarController {
                    candidates.append(tabs)
                }
                for child in controller.children { walk(child) }
            }
            walk(controller)
            // The probe rides in the TabView's background,
            // which can sit beside (not inside) its tab
            // controller's view, and in the plugin the host's
            // tab controller also contains the probe. The
            // probe's own TabView is the smallest tab
            // controller whose view contains the probe's
            // centre (the host's spans the whole window);
            // fall back to the first found, as before.
            guard let window = probe.window else { return candidates.first }
            let centre = probe.convert(
                CGPoint(x: probe.bounds.midX, y: probe.bounds.midY), to: window)
            let containing = candidates.filter {
                $0.view.convert($0.view.bounds, to: window).contains(centre)
            }
            return containing.min {
                $0.view.bounds.width * $0.view.bounds.height
                    < $1.view.bounds.width * $1.view.bounds.height
            } ?? candidates.first
        }
    }
}
#endif

struct AlohaCoverFlowGeometry: Equatable {
    static let reflectionRatio: CGFloat = 0.42
    private static let sideAngle: Double = 66
    private static let sideScale: CGFloat = 0.9
    private static let firstGap: CGFloat = 0.62
    private static let step: CGFloat = 0.25
    private static let perspective: CGFloat = 0.24

    let side: CGFloat
    let center: CGPoint
    let reach: Int

    init(size: CGSize) {
        side = min(400, max(60, min(size.height * 0.66, size.width * 0.46)))
        center = CGPoint(x: size.width / 2, y: max(side / 2 + 8, size.height * 0.46))
        let slots = (size.width / 2 / side - Self.firstGap) / Self.step
        reach = max(2, Int(slots.rounded(.up)) + 2)
    }

    func x(_ distance: CGFloat) -> CGFloat {
        let near = min(1, max(-1, distance))
        return (near * Self.firstGap + (distance - near) * Self.step) * side
    }

    var dragStep: CGFloat { side * 0.42 }

    func dimming(_ distance: CGFloat) -> Double {
        let distance = abs(distance)
        return Double(min(0.6, min(1, distance) * 0.16 + max(0, distance - 1) * 0.05))
    }

    func pose(_ distance: CGFloat, flip: CGFloat = 0) -> CATransform3D {
        let near = min(1, max(-1, distance))
        let centered = 1 - abs(near)
        let lift = 1 + 0.12 * abs(sin(flip * .pi / 2)) * centered
        let scale = (1 - abs(near) * (1 - Self.sideScale)) * lift
        let angle = Double(flip * centered) * 90 - Double(near) * Self.sideAngle
        var turn = CATransform3DIdentity
        turn.m34 = -Self.perspective / side
        turn = CATransform3DRotate(turn, angle * .pi / 180, 0, 1, 0)
        return CATransform3DScale(turn, scale, scale, 1)
    }

    func transform(_ distance: CGFloat) -> CATransform3D {
        let toOrigin = CATransform3DMakeTranslation(-side / 2, -side / 2, 0)
        let back = CATransform3DMakeTranslation(side / 2, side / 2, 0)
        return CATransform3DConcat(CATransform3DConcat(toOrigin, pose(distance)), back)
    }

    func visible(around position: CGFloat, count: Int) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let middle = min(count - 1, max(0, Int(position.rounded())))
        return max(0, middle - reach)..<min(count, middle + reach + 1)
    }
}

struct AlohaCoverFlowItem: Identifiable, Equatable {
    let id: String
    let coverURL: URL?
    let title: String
    let subtitle: String
}

extension View {
    /// Landscape auto Cover Flow over a song-list page
    /// (PhoneCoverFlow.swift:82-85,174-183; the turn is
    /// read off the window, `AlohaLandscapeState`),
    /// presented full-screen with Coda's landscape chrome:
    /// back glass circle, centred title, shortcut capsules
    /// + mini player bar. `onOpen` (a page push, e.g. a
    /// library playlist) dismisses the row first, then
    /// opens; without it the centred tap plays, as Coda's
    /// track tap does (PhoneCoverFlow.swift:634-641).
    /// `hasRow: false` publishes nothing: Coda's artist
    /// page has no row (ArtistDetailView.swift has no
    /// `phoneCoverFlow`; Page init default nil,
    /// PhoneCoverFlow.swift:157-176), while album/playlist
    /// details publish unconditionally
    /// (AlbumDetailView.swift:58, PlaylistDetailView.swift:142).
    func alohaPhoneCoverFlow(title: String, items: [AlohaCoverFlowItem],
                             isLoading: Bool, settings: PluginSettings,
                             player: PlayerViewModel,
                             current: AlohaCoverFlowShortcut?,
                             isDetail: Bool = false,
                             isSongList: Bool = false,
                             allowsEmpty: Bool = false,
                             hasRow: Bool = true,
                             emptyMessageKey: String? = nil,
                             onPlay: @escaping (Int) -> Void,
                             onOpen: ((Int) -> Void)? = nil) -> some View {
        modifier(AlohaCoverFlowModifier(title: title, items: items,
                                        isLoading: isLoading, settings: settings,
                                        player: player, current: current,
                                        isDetail: isDetail,
                                        isSongList: isSongList,
                                        allowsEmpty: allowsEmpty,
                                        hasRow: hasRow,
                                        emptyMessageKey: emptyMessageKey,
                                        onPlay: onPlay, onOpen: onOpen))
    }
}

/// Coda `PhoneFlowCenter` (PhoneCoverFlow.swift:102-130)
/// + root overlay (IOSMainWindow.swift:1008-1026): pages
/// only publish their row; the window root draws Cover
/// Flow over the tab interface, derived from landscape +
/// the page now showing. No per-page full-screen cover:
/// that presentation state is what broke landscape
/// switching (Jack 2026-12-13, dev177: recents/library
/// first tap raised the row, second tap fell back to the
/// portrait page — the leaving page's `suppressed` flag
/// and dropped presentations under the old cover).
@MainActor
final class AlohaCoverFlowCenter: ObservableObject {
    static let shared = AlohaCoverFlowCenter()

    struct Entry {
        let owner: UUID
        var title: String
        var items: [AlohaCoverFlowItem]
        var isLoading: Bool
        var settings: PluginSettings
        var player: PlayerViewModel
        var current: AlohaCoverFlowShortcut?
        /// A pushed album/playlist detail: Coda derives
        /// its row from the selected tab's path alone
        /// (PhoneCoverFlow.swift:157-176 — .album /
        /// .playlist always a songs row, whatever tab
        /// pushed it), so the section gate below must
        /// not hide it when the pushing section has no
        /// shortcut (music home) or a different mark
        /// (library albums marked .collections).
        var isDetail: Bool = false
        /// Coda `CoverFlowOverlay.Page` (PhoneCoverFlow
        /// .swift:156-176): .songs pages (album/playlist
        /// detail, daily/liked, recents, downloaded,
        /// cloud) vs .playlists/.albums grids. This —
        /// not isDetail — picks the top-trailing toggle
        /// icon (GlassTabBar.swift:726-728, MainWindow
        /// .swift:184-187): song lists list.bullet,
        /// grids square.grid.2x2. isDetail conflated
        /// the two (Jack 2026-12-21: explore detail
        /// icon wrong, function right): recents/
        /// downloaded song lists showed the grid icon,
        /// playlist/collection grids the list icon.
        var isSongList: Bool = false
        var allowsEmpty: Bool
        /// Page-specific empty text (PhoneCoverFlow.swift:
        /// 536-547: albums 暂无收藏的专辑); nil keeps the
        /// playlists/songs default in `screen`.
        var emptyMessageKey: String? = nil
        var onPlay: (Int) -> Void
        var onOpen: ((Int) -> Void)?
        /// Coda `PhoneCoverFlow.onBack` is optional
        /// (PhoneCoverFlow.swift:191,317-319): nil at a
        /// tab root, where no back button is drawn
        /// (IOSMainWindow.swift:1015,1163-1170).
        var onBack: (() -> Void)?
    }

    /// Visible publishers, topmost last (a pushed detail
    /// over its list, the selected tab's page).
    @Published private(set) var stack: [Entry] = []
    var top: Entry? { stack.last }
    /// Where each row stopped, by publisher
    /// (PhoneCoverFlow.swift:107 `focus`, :686-697
    /// `initial`/`lastFocus`). Not @Published: recording
    /// focus must not redraw the row that reported it.
    private(set) var focus: [UUID: String] = [:]

    func recordFocus(_ id: String, for owner: UUID) {
        focus[owner] = id
    }

    func activate(_ entry: Entry) {
        stack.removeAll { $0.owner == entry.owner }
        stack.append(entry)
    }

    /// Refresh a visible page's row (items loading in,
    /// filter changed) without moving it in the stack.
    func update(_ entry: Entry) {
        guard let index = stack.firstIndex(where: { $0.owner == entry.owner }) else { return }
        stack[index] = entry
    }

    func deactivate(_ owner: UUID) {
        stack.removeAll { $0.owner == owner }
    }
}

/// The root-layer row (IOSMainWindow.swift:1008-1026
/// overlay above the tab interface; the chrome bar
/// overlay sits above this in the app, :1028-1042).
/// Shown exactly while landscape and the showing page
/// has a row — switching shortcuts just changes which
/// page publishes, so the row stays up across switches
/// and portrait always reveals the page under it.
/// `expected` is the app root's current shortcut: a
/// stale publisher from another tab (TabView keeps
/// pages alive) never covers the showing section.
/// The plugin passes nil (no gate — its root is the
/// only navigation). 沉浸 only (Jack 2026-12-14:
/// 沉浸 all Coda, 经典 all Yingxia): in 经典 the
/// landscape page stays Yingxia's own — system
/// TabView/sidebar (App/RootView.swift:393-398) with
/// the `PlayerStrip` inset — and no Coda row covers
/// it, in the app or the plugin.
struct AlohaCoverFlowRootOverlay: View {
    var expected: AlohaCoverFlowShortcut? = nil
    var gated = false
    /// Coda draws ONE back button at the window root,
    /// above Cover Flow, so it stays put while rows push
    /// in and out (IOSMainWindow.swift:1028-1042,
    /// landscapeBackButton :1163-1180: shown while the
    /// selected tab's path is non-empty, pops one level).
    /// The app passes that action here; each row drawing
    /// its own back (leaving row and incoming row both,
    /// each acting on its own page) is what put the
    /// landscape back button out of order on every page
    /// (Jack 2026-12-16). The plugin has no root stack
    /// to pop, so it keeps the per-page back.
    var usesRootBack = false
    var rootBack: (() -> Void)? = nil
    /// Theme for the opaque cover drawn while a row
    /// page is expected but its publisher has not
    /// landed yet (below).
    var settings: PluginSettings? = nil
    @ObservedObject private var center = AlohaCoverFlowCenter.shared
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    @ObservedObject private var wideCoverFlow = AlohaWideCoverFlowState.shared
    @ObservedObject private var collectionsPage = AlohaCollectionsPageState.shared
    @Environment(\.alohaLandscapeChromeAtRoot) private var chromeAtRoot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda

    // Root layer, whole set per Coda (Wow-CaiCai/Coda
    // 0.1.7): ONE PhoneCoverFlow overlay above the tab
    // interface and below the chrome bar
    // (IOSMainWindow.swift:1008-1042), its page derived
    // from tab+path; a shortcut switch is ONE 0.38s push
    // (Theme.swift:192-196 PageSlide; IOSMainWindow
    // .swift:1198-1210 openShortcut direction by capsule
    // order, :1252-1291 slide, :1293-1305 applyShortcut;
    // PhoneCoverFlow.swift:382-420 select/slide: leaving
    // picture and incoming row move together, same
    // duration/curve; :422-460 enter, :616-645 exit).
    // Aloha has no CoverFlowFlip picture (gap, stated):
    // the leaving live row is that picture's stand-in and
    // pushes out in the same single motion as the
    // incoming row — never 0.19 out + swap + 0.19 in,
    // never a direct cut in, never two motions.
    /// The row the single screen currently shows.
    @State private var displayed: AlohaCoverFlowCenter.Entry?
    /// The leaving row, only while the one push runs
    /// (Coda flip.holdOut picture, PhoneCoverFlow.swift:
    /// 395-420).
    @State private var leaving: AlohaCoverFlowCenter.Entry?
    /// Signed offsets as fractions of the width.
    @State private var offset: CGFloat = 0
    @State private var leavingOffset: CGFloat = 0
    /// Cancels a superseded turn (rapid capsule taps:
    /// the latest row wins, no queued animations).
    @State private var turn = 0
    /// Owner a turn is already heading to, so paired
    /// expected/owner changes do not restart it.
    @State private var turningTo: UUID?
    /// Last sync target (entry owner + expected +
    /// landscape + style). A shortcut switch fires
    /// paired onChanges (expected, then entry owner);
    /// the second sync must be a no-op — bumping
    /// `turn` there cancelled the leave/settle task
    /// the first sync started, so the leaving row
    /// （音乐库） stayed at offset 0 covering the page
    /// switched to and every later tap re-cancelled
    /// its cleanup (Jack video 2026-12-14: 去了音乐库
    /// 回不来）. Coda derives its row synchronously
    /// from tab+path (IOSMainWindow.swift:1008-1026),
    /// so its switch has no paired second change.
    @State private var lastSyncKey: String?
    /// Where the leaving row is heading, so a resumed
    /// leave/settle finishes the same push.
    @State private var leavingTarget: CGFloat = 0
    /// The opaque cover below is Coda's hidesNew
    /// (IOSMainWindow.swift:1270-1283): it holds the
    /// incoming page only while the one 0.38s push
    /// runs. It must never sit forever over a page
    /// whose publisher did not land — that was the
    /// blank trailing page after back + re-tap
    /// (Jack 2026-12-16). Past the push, the page
    /// under it shows; a late publisher still
    /// pushes its row in over it.
    @State private var coverExpired = false
    @State private var coverToken = 0

    /// The display-mode switch gates Cover Flow on
    /// the wide (inner/iPad) form and, per Jack
    /// 2026-12-21, on the Duo outer landscape; an
    /// ordinary phone landscape is never gated.
    private var coverFlowAllowed: Bool {
        wideCoverFlow.enabled
            || !(orientation.isWideScreen
                 || orientation.isDuoOuterLandscape)
    }

    private var entry: AlohaCoverFlowCenter.Entry? {
        // A detail row is unconditional: empty/loading
        // stays in Cover Flow (PhoneCoverFlow.swift:
        // 260-262,324-332; AlbumDetailView.swift:58 /
        // PlaylistDetailView.swift:142 publish always),
        // so a loading album/playlist never shows its
        // portrait page in landscape first.
        guard miniBarStyle == .coda, orientation.isLandscape,
              coverFlowAllowed,
              let top = center.top else { return nil }
        if top.isDetail {
            return top.allowsEmpty || !top.items.isEmpty ? top : nil
        }
        if gated {
            // Each shortcut's row marks itself — 云盘's
            // cloud-songs row marks .cloud, not .library
            // (Coda coverFlowShortcut, IOSMainWindow.swift:
            // 1185-1191: the library destination in the
            // path is the mark). Coda derives its row
            // from tab+path (IOSMainWindow.swift:
            // 1008-1026), so no stale publisher can sit
            // over the showing page; Aloha's publishers
            // stack by appearance, and a leaving page
            // re-activating late (library root on the
            // back pop) left its entry on top of the
            // trailing page just opened — gate failed,
            // opaque cover, blank page (Jack
            // 2026-12-16). Take the newest entry marked
            // for the expected shortcut, wherever a
            // stale one sits above it.
            guard let expected else { return nil }
            return center.stack.last {
                !$0.isDetail && $0.current == expected
                    && ($0.allowsEmpty || !$0.items.isEmpty)
            }
        }
        return top.allowsEmpty || !top.items.isEmpty ? top : nil
    }

    private var expectsRow: Bool {
        switch expected {
        case .library, .cloud, .recents, .downloaded: true
        // Collections only on the albums tab
        // (PhoneCoverFlow.swift:182-184 isAvailable);
        // artists shows the ordinary page, no cover.
        case .collections: collectionsPage.tab == .albums
        default: false
        }
    }

    /// Live content for the displayed owner (items
    /// loading in refresh in place, no motion); the
    /// frozen entry while another row is on its way.
    private var shown: AlohaCoverFlowCenter.Entry? {
        guard let displayed else { return nil }
        if let entry, entry.owner == displayed.owner { return entry }
        return displayed
    }

    /// PageSlide verbatim (Theme.swift:192-196):
    /// 0.38s, timingCurve 0.32/0.72/0/1 — bar, pages
    /// and row all move on this one timing.
    private var slide: Animation {
        .timingCurve(0.32, 0.72, 0, 1, duration: 0.38)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if miniBarStyle == .coda, displayed == nil, leaving == nil,
                   !coverExpired,
                   orientation.isLandscape, coverFlowAllowed,
                   entry != nil || (gated && expectsRow),
                   let settings {
                    // Row expected, publisher not landed:
                    // opaque theme canvas covers the page
                    // under us (Coda hidesNew,
                    // IOSMainWindow.swift:1270-1283).
                    ThemeBackdrop(settings: settings)
                        .ignoresSafeArea()
                }
                // Stationary theme canvas under the push:
                // Coda hides the page container outright
                // while Cover Flow is up (hidesNew opacity
                // 0, IOSMainWindow.swift:1425-1442), so the
                // ordinary page under the row is never
                // shown in landscape. Aloha's row backdrop
                // travels with the row, so the strip it
                // vacates exposed the white list page
                // beneath mid-push — the white flash on
                // every shortcut switch (Jack video
                // 2026-12-16). This un-offset canvas is
                // that hidden container: same theme, so
                // the push reads as one surface.
                if miniBarStyle == .coda, orientation.isLandscape,
                   displayed != nil || leaving != nil,
                   let canvas = shown?.settings ?? leaving?.settings ?? settings {
                    ThemeBackdrop(settings: canvas)
                        .ignoresSafeArea()
                }
                // Leaving row under incoming row, both
                // opaque, one push (PhoneCoverFlow.swift:
                // 395-420). Each carries its own backdrop
                // so no strip shows the page beneath.
                if let leaving {
                    ThemeBackdrop(settings: leaving.settings)
                        .ignoresSafeArea()
                        .offset(x: leavingOffset * proxy.size.width)
                    screen(leaving)
                        .offset(x: leavingOffset * proxy.size.width)
                }
                if let shown {
                    ThemeBackdrop(settings: shown.settings)
                        .ignoresSafeArea()
                        .offset(x: offset * proxy.size.width)
                    screen(shown)
                        .offset(x: offset * proxy.size.width)
                }
                // A detail's own back wins over the root
                // path back: details pushed by item
                // destinations (collections cards/albums)
                // are not in the tab's NavigationPath, so
                // the root back read the collections base
                // page and jumped to the library root
                // instead of popping the detail back to
                // 我的收藏 (Jack 2026-12-16). Dismiss pops
                // exactly that one level, value-routed
                // details included.
                if usesRootBack, displayed != nil,
                   let back = (shown?.isDetail == true ? shown?.onBack : nil)
                       ?? rootBack {
                    rootBackButton(back)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        // batchIR: only a landscape row actually up may
        // take touches. A stale `displayed` in portrait
        // drew nothing here yet this full-screen
        // GeometryReader still hit-tested, so 探索/音乐
        // covers under it were dead (Jack 2026-12-26).
        .allowsHitTesting(miniBarStyle == .coda
            && orientation.isLandscape
            && displayed != nil && offset == 0 && leaving == nil)
        .onAppear { sync(); armCoverTimeout() }
        .onChange(of: entry?.owner) { _, _ in sync(); armCoverTimeout() }
        .onChange(of: expected) { _, _ in sync(); armCoverTimeout() }
        // A turn re-arms the cover's expiry too: armed
        // only on `expected`, a cover raised by
        // rotating into landscape (row expected,
        // publisher not yet landed) had no expiry
        // running and could sit over the page as a
        // blank screen (Jack 2026-12-16: 旋转空白）.
        .onChange(of: orientation.isLandscape) { _, _ in sync(); armCoverTimeout() }
        .onChange(of: miniBarStyle) { _, _ in sync(); armCoverTimeout() }
        .onChange(of: wideCoverFlow.enabled) { _, _ in sync(); armCoverTimeout() }
        .onChange(of: orientation.isWideScreen) { _, _ in sync(); armCoverTimeout() }
        .onChange(of: orientation.isDuoOuterLandscape) { _, _ in sync(); armCoverTimeout() }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            orientation.refresh()
            // Fold / 180° turn: geometry moved while
            // landscape stayed, so no onChange above
            // fired. A row that should be up but is
            // not (its sync was superseded mid-turn)
            // is driven up again instead of leaving
            // the page under the cover blank.
            if entry != nil, displayed == nil {
                lastSyncKey = nil
                sync()
            }
        }
    }

    /// Arm the opaque cover's expiry for this
    /// expected shortcut (see `coverExpired`): the
    /// push is 0.38s, the row hold 0.35s, so a
    /// publisher still missing after 0.8s is not
    /// landing under this cover.
    private func armCoverTimeout() {
        coverExpired = false
        coverToken += 1
        let token = coverToken
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard token == coverToken, entry == nil,
                  displayed == nil, leaving == nil else { return }
            coverExpired = true
        }
    }

    /// Drive the single screen to `entry` with Coda's
    /// one push. A new call supersedes a running turn:
    /// the row then showing becomes the leaving row.
    private func sync() {
        let key = "\(entry?.owner.uuidString ?? "none")|\(String(describing: expected))|\(orientation.isLandscape)|\(orientation.isWideScreen)|\(orientation.isDuoOuterLandscape)|\(wideCoverFlow.enabled)|\(miniBarStyle.rawValue)"
        guard key != lastSyncKey else { return }
        lastSyncKey = key
        turn += 1
        let token = turn
        // 经典 (Yingxia) / portrait: cut, no Coda push.
        guard miniBarStyle == .coda, orientation.isLandscape,
              coverFlowAllowed else {
            turningTo = nil
            displayed = nil
            leaving = nil
            offset = 0
            leavingOffset = 0
            leavingTarget = 0
            return
        }
        if let entry {
            // No early return for a turn already
            // heading here: `displayed` is set to the
            // entry in the same sync that starts the
            // push, so `turningTo` matching while
            // `displayed` does not means that push
            // was superseded (a turn/rotation cut it)
            // and nothing is driving the row up —
            // returning left the cover over a blank
            // page. Fall through and push it now;
            // the already-displayed case below still
            // resumes its settle instead of restarting.
            if displayed?.owner == entry.owner {
                turningTo = entry.owner
                // Model offset is already 0 while the push
                // animates; a leaving row still up needs
                // its settle/cleanup resumed, or it stays
                // over the page and hit testing stays off.
                if offset != 0 || leaving != nil {
                    settle(token, leavingSide: leaving == nil ? nil
                           : (leavingTarget != 0 ? leavingTarget
                              : (AlohaPageSlideDirection.forward ? -1 : 1)))
                }
                return
            }
            turningTo = entry.owner
            // Forward: incoming from the right, leaving
            // to the left; back, reverse (CoverFlowPush,
            // PhoneCoverFlow.swift:47-70).
            let side: CGFloat = AlohaPageSlideDirection.forward ? 1 : -1
            if reduceMotion {
                displayed = entry
                leaving = nil
                offset = 0
                leavingOffset = 0
                leavingTarget = 0
                return
            }
            // Ordinary -> row (enter, :422-460) and
            // row -> row (slide, :395-420) are the same
            // single push; ordinary -> row simply has
            // no leaving row, the snapshot picture under
            // us (AlohaApp hidesNew) is the leaving page.
            leaving = displayed
            leavingOffset = 0
            leavingTarget = leaving == nil ? 0 : -side
            displayed = entry
            offset = side
            settle(token, leavingSide: -side)
            return
        }
        turningTo = nil
        if gated, expectsRow, displayed != nil, !reduceMotion {
            // Host difference, stated: Coda derives its
            // row synchronously from tab+path
            // (IOSMainWindow.swift:1008-1026) so row->row
            // never passes through no-row; Aloha's row is
            // published by the showing page, which lands
            // a beat after the shortcut. Hold the leaving
            // row that beat so the switch stays ONE push
            // instead of out-then-back-in; if no row
            // lands, leave as exit (:616-645).
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard token == turn, entry == nil else { return }
                leave(token)
            }
            return
        }
        leave(token)
    }

    /// Run the one push to rest, then drop the leaving
    /// row (Coda handOver, PhoneCoverFlow.swift:462-476:
    /// live row under the picture first, picture goes).
    private func settle(_ token: Int, leavingSide: CGFloat? = nil) {
        Task { @MainActor in
            await Task.yield()
            guard token == turn else { return }
            withAnimation(slide) {
                offset = 0
                if let leavingSide { leavingOffset = leavingSide }
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard token == turn else { return }
            leaving = nil
            leavingOffset = 0
            leavingTarget = 0
        }
    }

    /// Row -> ordinary (exit, PhoneCoverFlow.swift:
    /// 616-645): the whole row pushes off over the page
    /// coming in under it, same 0.38s push.
    private func leave(_ token: Int) {
        // Already leaving (displayed handed over): resume
        // the same push under the new token instead of
        // returning — returning left the row covering
        // the page switched to, forever.
        if displayed == nil, leaving != nil {
            let side: CGFloat = leavingTarget != 0 ? leavingTarget
                : (AlohaPageSlideDirection.leavingForward ? -1 : 1)
            leavingTarget = side
            Task { @MainActor in
                await Task.yield()
                guard token == turn else { return }
                withAnimation(slide) { leavingOffset = side }
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard token == turn, entry == nil else { return }
                leaving = nil
                leavingOffset = 0
                leavingTarget = 0
            }
            return
        }
        guard let current = displayed else {
            offset = 0
            return
        }
        guard !reduceMotion else {
            displayed = nil
            leaving = nil
            offset = 0
            leavingOffset = 0
            leavingTarget = 0
            return
        }
        leaving = current
        leavingOffset = offset
        displayed = nil
        offset = 0
        let side: CGFloat = AlohaPageSlideDirection.leavingForward ? -1 : 1
        leavingTarget = side
        Task { @MainActor in
            await Task.yield()
            guard token == turn else { return }
            withAnimation(slide) { leavingOffset = side }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard token == turn, entry == nil else { return }
            leaving = nil
            leavingOffset = 0
            leavingTarget = 0
        }
    }

    /// The root back button (IOSMainWindow.swift:
    /// 1163-1180): 44 glass circle, chevron 18
    /// semibold, top 6; leading 16 aligns with the
    /// bottom chrome bar's margin (Jack 2026-12-15,
    /// as the row's own button did). A detail pushed
    /// outside the path (album/artist destinations)
    /// falls back to its page's dismiss, the same
    /// one-level pop.
    private func rootBackButton(_ back: @escaping () -> Void) -> some View {
        Button {
            AlohaPageSlideDirection.set(false)
            back()
        } label: {
            Image(systemName: "chevron.backward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassSurface(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("coda.back"))
        .padding(.leading, 16)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func screen(_ entry: AlohaCoverFlowCenter.Entry) -> some View {
        AlohaCoverFlowScreen(
            title: entry.title, items: entry.items, rowID: entry.owner,
            isLoading: entry.isLoading, settings: entry.settings,
            player: entry.player, current: entry.current,
            allowsEmpty: entry.allowsEmpty,
            // PhoneCoverFlow.swift:536-543 emptyMessage:
            // playlists 暂无歌单, song rows 暂无歌曲.
            emptyMessageKey: entry.emptyMessageKey
                ?? (entry.current == .library && !entry.isDetail
                    ? "coda.noPlaylists" : "coda.noSongs"),
            initialFocusID: center.focus[entry.owner],
            onFocus: { center.recordFocus($0, for: entry.owner) },
            // One bar only (Coda IOSMainWindow.swift:
            // 1028-1042: the chrome bar is the overlay
            // above Cover Flow, drawn once at the root).
            // The app root draws it, so the row never
            // does; the plugin has no root bar, so the
            // row draws its own. Compile-time, not the
            // environment mark: that mark did not reach
            // this overlay on device and both bars drew,
            // offset by their different side insets
            // (Jack screenshot 2026-12-14).
            onPlay: entry.onPlay,
            onOpen: { index in
                // Into a detail row: pushed forward
                // (Coda `go(to:forward: true)`,
                // PhoneCoverFlow.swift:555-556).
                AlohaPageSlideDirection.set(true)
                if let onOpen = entry.onOpen { onOpen(index) }
                else { entry.onPlay(index) }
            },
            // Root mode: the one root back button above
            // is the only back drawn (IOSMainWindow
            // .swift:1163-1180); rows draw none.
            onBack: usesRootBack ? nil : entry.onBack.map { back in
                {
                    AlohaPageSlideDirection.set(false)
                    back()
                }
            },
            onShortcut: { shortcut in
                // No tab bar to switch in the plugin:
                // the row stays (handler absent).
                AlohaCoverFlowChrome.shared.request(shortcut)
            })
    }
}

/// A song-list page publishing its row to the root
/// overlay while it is the showing page
/// (PhoneCoverFlow.swift:82-85,174-183 publisher).
private struct AlohaCoverFlowModifier: ViewModifier {
    let title: String
    let items: [AlohaCoverFlowItem]
    var rowID: UUID? = nil
    let isLoading: Bool
    let settings: PluginSettings
    let player: PlayerViewModel
    let current: AlohaCoverFlowShortcut?
    var isDetail: Bool = false
    var isSongList: Bool = false
    let allowsEmpty: Bool
    var hasRow: Bool = true
    var emptyMessageKey: String? = nil
    let onPlay: (Int) -> Void
    let onOpen: ((Int) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var owner = UUID()
    @ObservedObject private var orientation = AlohaLandscapeState.shared

    private var entry: AlohaCoverFlowCenter.Entry {
        AlohaCoverFlowCenter.Entry(
            owner: owner, title: title, items: items,
            isLoading: isLoading, settings: settings,
            player: player, current: current,
            isDetail: isDetail, isSongList: isSongList,
            allowsEmpty: allowsEmpty,
            emptyMessageKey: emptyMessageKey,
            onPlay: onPlay, onOpen: onOpen,
            onBack: backAction)
    }

    /// Back follows Coda's path, not this page's own
    /// stack position (IOSMainWindow.swift:1015:
    /// empty path -> no back; otherwise pop one).
    /// The trailing shortcuts are destinations inside
    /// the library tab (GlassTabBar.swift:375-380),
    /// opened as `libraryPath = [destination]`
    /// (IOSMainWindow.swift:1298-1304), so their back
    /// lands on the library root. Aloha keeps those
    /// sections as tabs / More destinations instead,
    /// where `dismiss()` landed on More (or nowhere
    /// at a tab root) — requesting the library
    /// shortcut is the same landing here. A pushed
    /// detail, and an ordinary pushed song list,
    /// pop one page, as Coda's `popLast()` does.
    private var backAction: (() -> Void)? {
        if isDetail { return { dismiss() } }
        switch current {
        case .library:
            return nil
        case .cloud, .recents, .downloaded, .collections:
            return { AlohaCoverFlowChrome.shared.request(.library) }
        case .recommend, .explore, nil:
            return { dismiss() }
        }
    }

    func body(content: Content) -> some View {
        content
            // Geometry still refreshes the shared window
            // read (a Duo fold moves geometry without a
            // device orientation change).
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                orientation.refresh()
            }
            .onAppear {
                orientation.refresh()
                if hasRow { AlohaCoverFlowCenter.shared.activate(entry) }
            }
            .onDisappear { AlohaCoverFlowCenter.shared.deactivate(owner) }
            .onChange(of: hasRow) { _, hasRow in
                if hasRow { AlohaCoverFlowCenter.shared.activate(entry) }
                else { AlohaCoverFlowCenter.shared.deactivate(owner) }
            }
            .onChange(of: items) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: isLoading) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: title) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: isDetail) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: isSongList) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: current) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
    }
}

/// The full-screen row + chrome (PhoneCoverFlow.swift:
/// 272-360 flowContent/titleBar; IOSMainWindow.swift:
/// 1028-1042 chrome above it).
private struct AlohaCoverFlowScreen: View {
    let title: String
    let items: [AlohaCoverFlowItem]
    var rowID: UUID? = nil
    let isLoading: Bool
    let settings: PluginSettings
    let player: PlayerViewModel
    let current: AlohaCoverFlowShortcut?
    let allowsEmpty: Bool
    var emptyMessageKey = "coda.noSongs"
    var initialFocusID: String? = nil
    var onFocus: (String) -> Void = { _ in }
    let onPlay: (Int) -> Void
    let onOpen: (Int) -> Void
    let onBack: (() -> Void)?
    let onShortcut: (AlohaCoverFlowShortcut) -> Void
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    @Environment(\.colorScheme) private var scheme
    /// The bottom bar follows the mini-bar pick
    /// (`AlohaMiniBarStyle`): Coda chrome, or Aloha's
    /// original capsule (only while a track plays, as
    /// everywhere else).
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda

    /// LandscapeChromeBar.height + bottomInset
    /// (GlassTabBar.swift:413-414, PhoneCoverFlow.swift:232);
    /// 经典's floating capsule is 56 + 8 bottom padding
    /// (`PlayerBar`; Yingxia App/MusicPlayerViews.swift:27-29),
    /// and only while a track plays.
    private var bottomInset: CGFloat {
        miniBarStyle == .coda ? 52 + 12
            : (player.currentTrack != nil ? 56 + 8 : 0)
    }

    /// The floor colour the reflection/dimming fade into:
    /// the colour theme's canvas in the current scheme
    /// (Jack 2026-12-13: Cover Flow background is our
    /// colour theme, not black / not forced dark), so a
    /// light theme shows its light canvas like every
    /// other page.
    private var floor: Color {
        if scheme == .dark {
            return settings.themePalette.regions?.canvasDark.last
                ?? settings.themePalette.backdropDark
        }
        return settings.themePalette.regions?.canvasLight.last
            ?? settings.themePalette.backdropLight
    }

    /// GlassTabBar.swift:416-426, the one shared read.
    @MainActor private static var windowSideInset: CGFloat {
        AlohaLandscapeChromeBar.sideInset
    }

    var body: some View {
        GeometryReader { proxy in
            // LandscapeChromeBar.sideInset (GlassTabBar.swift:
            // 416-426): read off the key window, 52 with a
            // home indicator, else 16. This screen ignores
            // the safe area, so the proxy's own insets are
            // not that read.
            let sideInset: CGFloat = Self.windowSideInset
            ZStack {
                // No backdrop here: the root overlay owns
                // the one theme-canvas backdrop (Jack
                // 2026-12-13: Cover Flow background is our
                // colour theme). A second one inside the
                // moving screen seamed against it.
                if items.isEmpty {
                    emptyState
                } else {
                    AlohaCoverFlowView(items: items, rowID: rowID, bottomInset: bottomInset, floor: floor,
                                       initialFocusID: initialFocusID, onFocus: onFocus,
                                       playingIDs: player.currentTrack.map {
                                           [$0.videoId] + ($0.catalogIDs?.values.map { $0 } ?? [])
                                       } ?? [],
                                       onPlay: onPlay, onOpen: onOpen)
                }
                titleBar(sideInset: sideInset)
                if let onBack {
                    backButton(sideInset: sideInset, action: onBack)
                }
                // Coda IOSMainWindow.swift:1028-1042: the
                // ONE LandscapeChromeBar is mounted at the
                // window root, above Cover Flow; the row
                // itself draws no bar. (Drawing one here
                // too, over the page inset's bar, was the
                // doubled overlapping bar, Jack 2026-12-14.)
                if miniBarStyle == .aloha, player.currentTrack != nil {
                    // 经典 only: Aloha's original capsule, as on
                    // ordinary pages; no shortcut capsules — the
                    // back button above is the way out, as before
                    // the chrome bar existed. 沉浸 with the bar at
                    // the app root (`drawsChromeBar == false`)
                    // draws nothing here — the root's
                    // LandscapeChromeBar is the one bar (Coda
                    // IOSMainWindow.swift:1028-1042); the ungated
                    // else put the classic capsule over it.
                    PlayerBar(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        // This screen rotates with the window even
        // though the page under it does not report the
        // turn: refresh the shared orientation from its
        // geometry, and leave the moment the window is
        // portrait again.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            orientation.refresh()
        }
        .onAppear {
            // A search field underneath must not keep the
            // keyboard up (PhoneCoverFlow.swift:296-299).
            #if os(iOS)
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            #endif
        }
    }

    /// PhoneCoverFlow.swift:346-360: 17 semibold, centred,
    /// level with the 44pt top controls, topInset 6,
    /// titleHorizontalInset = sideInset + 56.
    private func titleBar(sideInset: CGFloat) -> some View {
        Text(title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: 44)
            .padding(.horizontal, sideInset + 56)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)
    }

    /// IOSMainWindow.swift:1174-1193: 44 glass circle,
    /// chevron 18 semibold, top 6. Leading aligns with
    /// the bottom chrome bar's 16pt margin (the centre
    /// player was lengthened from the side margins,
    /// Jack 2026-12-15; Coda's sideInset 52 on both
    /// left the back button floating inboard of the
    /// bar on every landscape page, Jack 2026-12-15).
    private func backButton(sideInset: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassSurface(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("coda.back"))
        .padding(.leading, 16)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// PhoneCoverFlow.swift:512-543 emptyState.
    @ViewBuilder
    private var emptyState: some View {
        if isLoading {
            AlohaLoadingMark(size: 44, color: .primary)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(.secondary)
                Text(L.string(emptyMessageKey))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, bottomInset)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Coda `LandscapeChromeBar` (Wow-CaiCai/Coda 0.1.7
/// GlassTabBar.swift:412-548): two layers — Layer 1 glass
/// capsules + touch surfaces either side of the mini
/// player (:472-497, each capsule its own glass, no
/// shared container :474-475), Layer 2 unclipped Metal
/// icons + lifted refractive lens in FRONT of the glass
/// (:499-519), so the button animation is the lens
/// magnifying the icon, never a pill sliding behind a
/// row of buttons. Engine/touch/overlay/renderer are
/// LiquidGlassTabBarMotion.swift, ported in
/// AlohaLiquidGlassTabBar.swift. Cell formula is
/// Coda's iPhone form :429,435-442 (share 0.58,
/// innerInset 4, clamp 46...68 — see cellWidth);
/// the 0.46 adaptive share is Mac/iPad wide only
/// (MainWindow.swift:491-499) and compressed the
/// side buttons on Duo outer landscape (Jack
/// 2026-12-15: lengthen the player only, never
/// compress the side buttons). Spacing 10 (:427),
/// height 52 (:412), bottom 12 (:413,532-534).
struct AlohaLandscapeChromeBar: View {
    let player: PlayerViewModel
    var viewModel: AlohaViewModel? = nil
    let accent: Color
    let current: AlohaCoverFlowShortcut?
    let onSelect: (AlohaCoverFlowShortcut) -> Void
    /// Leading capsule is the project tab bar (Jack
    /// 2026-12-21): the first four tabs in the editable
    /// tab order, then …More as the fifth icon
    /// (Jack 2026-12-21: his 音乐库 is fourth in
    /// portrait and vanished when only three showed). The
    /// trailing 云盘/最近/下载/收藏 capsule is untouched.
    var currentTab: AlohaMainTab? = nil
    var onSelectTab: (AlohaMainTab) -> Void = { _ in }
    /// Extra lift above the bottom edge. The Gnoix
    /// plugin passes the host main navigation bar's
    /// clearance on the Duo inner landscape so this
    /// bar never overlaps it (Jack 2026-12-21).
    var bottomClearance: CGFloat = 0
    /// Gnoix plugin only: keep clear of the host's
    /// trailing navigation rail and paint a solid
    /// backing so page content never shows through
    /// the glass (Jack 2026-12-21 screenshot).
    var trailingClearance: CGFloat = 0
    var solidBacking = false
    @Environment(\.colorScheme) private var barScheme
    /// Detail cover verdict (Jack 2026-12-26 16:45):
    /// the landscape chrome bar — navigation capsules
    /// and centre mini player together — follows the
    /// Yingxia on-demand scheme while a detail shows,
    /// as the portrait bar/mini do; cleared, the app
    /// scheme decides again.
    @ObservedObject private var detailVerdict =
        AlohaDetailSchemeVerdict.shared

    /// `LandscapeChromeBar.sideInset`
    /// (GlassTabBar.swift:416-426): 52 with a home
    /// indicator, else 16, read off the key window.
    @MainActor static var sideInset: CGFloat {
        #if os(iOS)
        let window = UIApplication.shared.appWindowScene?.windows
            .first { $0.isKeyWindow }
        return (window?.safeAreaInsets.bottom ?? 0) > 0 ? 52 : 16
        #else
        return 52
        #endif
    }

    /// GlassTabBar.swift:461-470.
    @State private var chosen: AlohaCoverFlowShortcut?
    @State private var chosenTab: AlohaMainTab?
    @AppStorage("aloha.tabOrder") private var tabOrderRaw = ""
    /// Picked section icons (Edit Tab Bar > Icons, #5525):
    /// this bar draws symbols, so a Kubai pick shows the
    /// symbol it stands for, as the tab bar does (Yingxia
    /// RootView.swift:645-653).
    @AppStorage(TabIconChoices.key) private var storedTabIcons = ""
    @StateObject private var leadingEngine = LiquidGlassTabBarEngine()
    @StateObject private var trailingEngine = LiquidGlassTabBarEngine()
    @State private var leadingGlassScheme: ColorScheme?
    @State private var trailingGlassScheme: ColorScheme?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var orientation = AlohaLandscapeState.shared

    /// Trailing mark only: 推荐/探索/音乐库 marks belonged
    /// to the old leading capsule, now the tab capsule.
    private var shown: AlohaCoverFlowShortcut? {
        if let chosen { return chosen }
        return current.flatMap {
            AlohaCoverFlowShortcut.trailing.contains($0) ? $0 : nil
        }
    }
    /// The sections the user put in the tab bar, up to
    /// four, in the editable order (Jack 2026-12-21:
    /// set two, show two + …More — a trimmed bar keeps
    /// its count, `arranged` places rule), re-read
    /// when `aloha.tabOrder` changes.
    private var leadingTabs: [AlohaMainTab] {
        _ = tabOrderRaw
        return AlohaMainTab.arranged(slots: 4).bar
    }
    private var leadingItems: [AlohaChromeItem] {
        (leadingTabs + [.more]).map { tab in
            AlohaChromeItem(
                id: tab.rawValue,
                icon: tab.symbol(in: TabIconChoices(stored: storedTabIcons)),
                title: tab.title)
        }
    }
    private var trailingItems: [AlohaChromeItem] {
        AlohaCoverFlowShortcut.trailing.map {
            AlohaChromeItem(id: "\($0)", icon: $0.icon, title: $0.title)
        }
    }
    /// Tab-bar overflow rule: a showing section outside
    /// the bar sections marks …More.
    private var leadingSelection: Int? {
        guard let tab = chosenTab ?? currentTab else { return nil }
        return leadingTabs.firstIndex(of: tab) ?? leadingTabs.count
    }
    private var trailingSelection: Int? {
        shown.flatMap { AlohaCoverFlowShortcut.trailing.firstIndex(of: $0) }
    }
    /// Coda wideBottomBar (MainWindow.swift:491-499):
    /// usesAdaptivePlayer, horizontalInset 20,
    /// maxWidth 1360 (GlassTabBar.swift:48). Phone
    /// landscape keeps the iPhone form untouched.
    private var usesAdaptivePlayer: Bool { orientation.isWideScreen }

    var body: some View {
        GeometryReader { proxy in
            let effectiveWidth = usesAdaptivePlayer
                ? min(proxy.size.width, 1360) : proxy.size.width
            let cell = Self.cellWidth(forBarWidth: effectiveWidth,
                                      adaptivePlayer: usesAdaptivePlayer,
                                      duoOuter: orientation.isDuoOuterLandscape,
                                      itemCount: leadingItems.count + trailingItems.count)
            // Duo outer landscape only (Jack 2026-12-21):
            // capsule gaps tighten 10 -> 6 with the
            // narrower cells; inner/ordinary keep
            // Coda's 10 (inner restored 2026-12-21:
            // the centre player was long and both side
            // capsules squeezed, worse than outer).
            let gap: CGFloat = orientation.isDuoOuterLandscape ? 6 : 10
            ZStack {
                if solidBacking {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(barScheme == .dark ? Color.black.opacity(0.92) : Color.white.opacity(0.94))
                }
                // Layer 1 (:476-497).
                HStack(spacing: gap) {
                    AlohaChromeCapsule(items: leadingItems,
                                       selectionIndex: leadingSelection,
                                       cellWidth: cell,
                                       engine: leadingEngine,
                                       glassScheme: $leadingGlassScheme,
                                       onSelectIndex: chooseTab)
                    Group {
                        if usesAdaptivePlayer {
                            AlohaAdaptiveCapsulePlayer(player: player, viewModel: viewModel, accent: accent)
                        } else {
                            AlohaCoverFlowMiniPlayer(player: player,
                                                     presentation: .legacyOverlay)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    AlohaChromeCapsule(items: trailingItems,
                                       selectionIndex: trailingSelection,
                                       cellWidth: cell,
                                       engine: trailingEngine,
                                       glassScheme: $trailingGlassScheme,
                                       onSelectIndex: chooseTrailing)
                }
                // Layer 2 (:499-519).
                HStack(spacing: gap) {
                    AlohaChromeMetalOverlay(items: leadingItems,
                                            cellWidth: cell, engine: leadingEngine,
                                            glassScheme: leadingGlassScheme,
                                            accent: accent)
                    Spacer(minLength: 0)
                    AlohaChromeMetalOverlay(items: trailingItems,
                                            cellWidth: cell, engine: trailingEngine,
                                            glassScheme: trailingGlassScheme,
                                            accent: accent)
                }
                .allowsHitTesting(false)
                .zIndex(1)
            }
            .frame(width: effectiveWidth, height: 52)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 52)
        // Coda pads inside the bar (GlassTabBar.swift:
        // 531-534); caller-side padding stacked on the
        // overlay's safe area and shortened the centre
        // mini player (Jack 2026-12-14). The centre is
        // lengthened from the side margins only: 16,
        // Coda's own no-home-indicator margin (:422),
        // instead of sideInset 52 — the side capsules
        // keep Coda's cell width untouched (Jack
        // 2026-12-15). sideInset itself stays for the
        // Cover Flow title/back button (:416-426).
        .padding(.horizontal, usesAdaptivePlayer ? 20 : 16)
        .padding(.trailing, trailingClearance)
        .padding(.bottom, 12 + bottomClearance)
        .environment(\.colorScheme,
                     detailVerdict.isDark.map {
                         $0 ? ColorScheme.dark : .light
                     } ?? barScheme)
        .onChange(of: current) { _ in chosen = nil }
        .onChange(of: currentTab) { _ in chosenTab = nil }
    }

    /// GlassTabBar.swift:429,435-442 verbatim, iPhone
    /// form (adaptivePlayer defaults false :450; the
    /// iPhone mount IOSMainWindow.swift:1034-1036
    /// never enables it): share 0.58, clamp 46...68.
    /// The centre's extra room comes from the 16pt
    /// side margins above, not from these cells.
    /// The leading capsule now holds five tab cells
    /// (Jack 2026-12-21) against the trailing four;
    /// the divisor stays 7 so neither capsule's cells
    /// shrink — the centre player absorbs the extra
    /// cells' width (title truncates on Duo outer).
    private static func cellWidth(forBarWidth width: CGFloat,
                                  adaptivePlayer: Bool = false,
                                  duoOuter: Bool = false,
                                  itemCount: Int = 9) -> CGFloat {
        let available = width - 10 * 2
        let insets: CGFloat = 4 * 4
        // GlassTabBar.swift:435-442 verbatim: adaptive
        // wide share 0.46 / maxCell 56, phone 0.58 / 68.
        // Duo outer landscape (Jack 2026-12-21): the
        // nine tab/trailing icons tighten — cell cap
        // 44 instead of the formula's ~50 at 678pt, so
        // both capsules give ~48pt back to the centre
        // mini player. Icon size follows cellWidth
        // (AlohaChromeGroup.iconSize), targets stay
        // the full cell. Inner/ordinary unchanged.
        let share: CGFloat = adaptivePlayer ? 0.46 : 0.58
        // Wide inner (Jack 2026-12-21): five leading
        // tab cells ate the centre below the iPad
        // player's panel/full thresholds, losing
        // lyrics/queue/shuffle/repeat. Narrow side
        // cells only as far as needed to give the
        // centre its target; wider screens keep
        // Coda's 56 cap. Target shortened 540 -> 520
        // and divided by the actual icon count (Jack
        // 2026-12-21: inner centre player a little
        // shorter, side buttons less squeezed than
        // outer — with fewer leading tabs the old
        // fixed /9 over-squeezed both capsules while
        // the centre ran ~600pt). 520 still clears
        // the player's 460 full-transport and 440
        // panel thresholds, so no iPad function is
        // lost. 20 = the two 10pt capsule gaps.
        let wideCap: CGFloat = adaptivePlayer
            ? min(56, max(40, ((width - 520 - 20) / CGFloat(max(itemCount, 1))).rounded(.down)))
            : 68
        let maxCell: CGFloat = duoOuter ? 44 : wideCap
        let minCell: CGFloat = (duoOuter || adaptivePlayer) ? 40 : 46
        let cell = (available * share - insets) / 7
        return min(max(cell.rounded(), minCell), maxCell)
    }

    /// GlassTabBar.swift:537-545.
    private func chooseTrailing(_ index: Int) {
        let item = AlohaCoverFlowShortcut.trailing[index]
        chosen = item
        DispatchQueue.main.async { onSelect(item) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if chosen == item { chosen = nil }
        }
    }

    private func chooseTab(_ index: Int) {
        let tab = (leadingTabs + [.more])[index]
        chosenTab = tab
        DispatchQueue.main.async { onSelectTab(tab) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if chosenTab == tab { chosenTab = nil }
        }
    }
}


/// Settings gear in the iOS auxiliary navigation bar
/// (Jack 2026-12-21 correction): the system toolbar's
/// secondary action slot, not the immersive bottom
/// chrome bar and not a floating overlay. Same Coda
/// conditions as the old wide top chrome gear
/// (GlassTabBar.swift:715-761): immersive style, wide
/// landscape only; callers pass `shows: false` on the
/// settings page itself.
struct AlohaSettingsGearToolbarModifier: ViewModifier {
    var shows = true
    let action: () -> Void
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda

    func body(content: Content) -> some View {
        content.toolbar {
            if shows, miniBarStyle == .coda,
               orientation.isLandscape, orientation.isWideScreen {
                ToolbarItem(placement: .secondaryAction) {
                    Button(action: action) {
                        Label(L.string("settings.title"),
                              systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                            .glassCircleButton()
                    }
                    .accessibilityLabel(L.string("settings.title"))
                }
            }
        }
    }
}

#if !ALOHA_APP
/// Plugin pushed pages get the same iOS auxiliary-bar
/// gear (Jack 2026-12-21 未做全做）: applied at the
/// three destination registrations (home routes,
/// section pages, browse routes) so detail pages carry
/// it too, not only roots. Settings pages pass
/// shows: false. Nested value destinations inside a
/// page still register their own toolbar — those keep
/// whatever the page itself sets.
struct AlohaPluginGearModifier: ViewModifier {
    var shows = true
    @ObservedObject private var store = AlohaPluginNavPathStore.shared
    func body(content: Content) -> some View {
        content.alohaSettingsGearToolbar(
            shows: shows && !store.showSettings) {
            store.settingsRoute = nil
            store.settingsStartsAtMusic = false
            store.showSettings = true
        }
    }
}
#endif

extension View {
    func alohaSettingsGearToolbar(shows: Bool = true,
                                  action: @escaping () -> Void) -> some View {
        modifier(AlohaSettingsGearToolbarModifier(shows: shows,
                                                  action: action))
    }
}

/// Coda `WideTopChromeTrailing` (GlassTabBar.swift:
/// 715-761), mounted by wideFloatingOverlays
/// (MainWindow.swift:464-481) at the top trailing
/// corner on wide screens; Jack 2026-12-21: the
/// same switch also on the Duo outer landscape
/// Cover Flow, top trailing, same button — an
/// ordinary phone landscape still shows none. Coda's conditions
/// decide which buttons exist (Jack 2026-12-18
/// 20:49 HST); on top of that Jack asked for swipe
/// hide/show the same evening (20:50 HST): finger
/// swipes up hides the pair, swipes down brings it
/// back — Coda itself never hides it on scroll.
/// The Cover Flow toggle
/// shows only where a Cover Flow row is available
/// (`canToggleCoverFlow`, MainWindow.swift:164-168:
/// `CoverFlowOverlay.Page.isAvailable`, PhoneCoverFlow
/// .swift:182-186 — library playlists, collections
/// albums, song-list pages); the gear shows except
/// on the settings page (`showsSettingsButton:
/// !isShowingSettings`, MainWindow.swift:189-191,
/// 417/469). Appear/disappear is opacity + scale 0.9
/// on AppAnimation.snappy (Theme.swift:188: spring
/// response 0.25, dampingFraction 0.8), reduce-motion
/// aware (GlassTabBar.swift:737/752/758-760). The
/// root passes its showing shortcut (`expected`, the
/// same gate the root Cover Flow overlay uses) and
/// its settings entry (app sheet / plugin sheet).
struct AlohaWideTopChrome: View {
    var expected: AlohaCoverFlowShortcut? = nil
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    @ObservedObject private var wideCoverFlow = AlohaWideCoverFlowState.shared
    @ObservedObject private var center = AlohaCoverFlowCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AlohaMiniBarStyle.key) private var miniBarStyle = AlohaMiniBarStyle.coda
    /// Swipe-direction hide (Jack 2026-12-18 20:50
    /// HST), layered over the Coda conditions below:
    /// which buttons exist is Coda's call, whether the
    /// pair is currently up is the finger's.
    @State private var scrollHidden = false

    /// Coda `canToggleCoverFlow` (MainWindow.swift:
    /// 164-168) in Aloha's publisher terms: a detail
    /// row on top, or a row published for the showing
    /// shortcut — the same availability the root
    /// overlay's `entry` derives, minus the enabled
    /// gate (the toggle must stay up while Cover Flow
    /// is off, or it could never be turned back on).
    private var canToggleCoverFlow: Bool {
        if let top = center.top, top.isDetail {
            return top.allowsEmpty || !top.items.isEmpty
        }
        guard let expected else { return false }
        return center.stack.contains {
            !$0.isDetail && $0.current == expected
                && ($0.allowsEmpty || !$0.items.isEmpty)
        }
    }

    /// Coda `standardStyleIcon` (GlassTabBar.swift:
    /// 726-728) on `isSongListCoverFlowPage`
    /// (MainWindow.swift:184-187: the showing page is
    /// a .songs page, PhoneCoverFlow.swift:156-176):
    /// song-list pages switch back to a list,
    /// playlist/album grids to a grid. The showing
    /// entry is the newest detail row when one is up
    /// (a stale grid publisher above it must not pick
    /// the icon), else the expected shortcut's row.
    private var standardStyleIcon: String {
        let showing = center.stack.last { $0.isDetail }
            ?? expected.flatMap { mark in
                center.stack.last { !$0.isDetail && $0.current == mark }
            }
            ?? center.top
        return showing?.isSongList == true
            ? "list.bullet" : "square.grid.2x2"
    }

    private var snappy: Animation? {
        reduceMotion ? nil
            : .spring(response: 0.25, dampingFraction: 0.8)
    }

    var body: some View {
        if miniBarStyle == .coda, orientation.isLandscape,
           orientation.isWideScreen
               || orientation.isDuoOuterLandscape {
            HStack(spacing: 8) {
                if canToggleCoverFlow {
                    Button {
                        wideCoverFlow.enabled.toggle()
                    } label: {
                        Image(systemName: wideCoverFlow.enabled
                              ? standardStyleIcon : "rectangle.stack")
                            // GlassSurface.swift:409-413
                            // defaultIconSize 18 (iOS).
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .glassSurface(.regular.interactive(), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(wideCoverFlow.enabled
                        ? "切换到一般样式" : "切换到封面流")
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.top, 12)
            .padding(.trailing, 20)
            .background {
                AlohaWideChromeSwipeObserver(hidden: $scrollHidden)
            }
            .opacity(scrollHidden ? 0 : 1)
            .offset(y: scrollHidden ? -16 : 0)
            .allowsHitTesting(!scrollHidden)
            .animation(snappy, value: canToggleCoverFlow)
            .animation(snappy, value: wideCoverFlow.enabled)
            .animation(snappy, value: scrollHidden)
            .onChange(of: orientation.isWideScreen) { _, _ in
                scrollHidden = false
            }
            .onChange(of: orientation.isDuoOuterLandscape) { _, _ in
                scrollHidden = false
            }
            .onChange(of: orientation.isLandscape) { _, _ in
                scrollHidden = false
            }
            // batchIR: no full-screen frame — the root
            // overlay's topTrailing alignment already
            // places this pair; a max-size frame made
            // the whole page its hit area in landscape.
        }
    }
}

/// Swipe-direction observer for the wide top chrome
/// (Jack 2026-12-18 20:50 HST): a window pan
/// recognizer that only watches — cancelsTouchesInView
/// false, no touch delay, simultaneous recognition —
/// so scrolling and taps behave exactly as if it were
/// not here (same shape as `KubaiPressObserver`). A
/// vertical-dominant drag past 24pt hides on finger-up
/// and shows on finger-down, re-anchoring after each
/// trigger so reversing mid-drag works; a
/// horizontal-dominant drag (Cover Flow row) locks the
/// gesture out. Drags starting on the buttons
/// themselves never hide them.
private struct AlohaWideChromeSwipeObserver: UIViewRepresentable {
    @Binding var hidden: Bool

    final class ObserverView: UIView, UIGestureRecognizerDelegate {
        var onHiddenChange: ((Bool) -> Void)?
        private var anchor: CGPoint?
        private var horizontalLocked = false
        private var startedOnButtons = false
        private weak var observedWindow: UIWindow?
        private lazy var observer: UIPanGestureRecognizer = {
            let gesture = UIPanGestureRecognizer(
                target: self, action: #selector(panned(_:)))
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesBegan = false
            gesture.delaysTouchesEnded = false
            gesture.delegate = self
            return gesture
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            if let window {
                window.addGestureRecognizer(observer)
                observedWindow = window
            }
        }

        func detach() {
            observedWindow?.removeGestureRecognizer(observer)
            observedWindow = nil
            anchor = nil
            horizontalLocked = false
            startedOnButtons = false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func panned(_ gesture: UIPanGestureRecognizer) {
            guard let window = observedWindow else { return }
            let location = gesture.location(in: window)
            switch gesture.state {
            case .began:
                anchor = location
                horizontalLocked = false
                startedOnButtons = bounds.insetBy(dx: -6, dy: -6)
                    .contains(gesture.location(in: self))
            case .changed:
                guard let anchor, !horizontalLocked else { break }
                let dx = location.x - anchor.x
                let dy = location.y - anchor.y
                if abs(dx) > 24, abs(dx) > abs(dy) {
                    horizontalLocked = true
                } else if dy < -24, abs(dy) > abs(dx) {
                    if !startedOnButtons { onHiddenChange?(true) }
                    self.anchor = location
                } else if dy > 24, abs(dy) > abs(dx) {
                    onHiddenChange?(false)
                    self.anchor = location
                }
            case .ended, .cancelled, .failed:
                anchor = nil
                horizontalLocked = false
                startedOnButtons = false
            default:
                break
            }
        }
    }

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        view.onHiddenChange = { hidden = $0 }
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.onHiddenChange = { hidden = $0 }
    }

    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        view.detach()
    }
}

/// Coda `AdaptiveCapsulePlayerBar` (PlayerBar.swift:
/// 23-95): wide centre player — Apple Music split at
/// centre width >= 380, full transport (shuffle/
/// repeat) >= 460, panel buttons >= 440 (lowered
/// 2026-12-21 so Duo inner keeps every iPad function), slim
/// progress scrubber along the capsule bottom
/// (:143-214). Panel buttons toggle the right-side
/// lyrics/queue panel in place (PlayerBar.swift:
/// 289-326, Navigation.swift:97-122, Panels.swift:
/// 5-30 width 320 glass); AirPlay is the system
/// route picker (CurrentPlaybackDeviceButton).
/// No FM mode, so no trash button. Glass/zoom/
/// swipe-up as the phone
/// mini player (AlohaMiniGlass + zoom source).
private struct AlohaAdaptiveCapsulePlayer: View {
    let player: PlayerViewModel
    var viewModel: AlohaViewModel? = nil
    let accent: Color
    @State private var panel: Panel?
    @State private var menuSheet: MoreMenuSheet?
    @State private var queueRows: [WideQueueItem] = []
    @State private var lyricsUserScrolling = false
    /// Same key the immersive skin's annotation button
    /// toggles (Coda `settings.showLyricsTranslation`,
    /// AlohaCodaPlayerSkin.swift): the bottom-bar lyrics
    /// panel follows it too (Jack 2026-12-21).
    @AppStorage("settings.showLyricsTranslation") private var showLyricsTranslation = true
    private enum Panel { case lyrics, queue }
    /// Coda InlineQueueItem (IOSPlaybackQueueView.swift:
    /// 138-141): distinct identity per occurrence so
    /// native drag moves the same row throughout.
    private struct WideQueueItem: Identifiable {
        let id = UUID()
        var index: Int
        var track: PlaylistTrack
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let split = width >= 380
            HStack(spacing: split ? 4 : 8) {
                if split {
                    leftTransport(full: width >= 460)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.trailing, 8)
                    centerDisplay(more: true)
                        .frame(maxWidth: .infinity)
                    rightUtility(panels: width >= 440)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    centerDisplay(more: width >= 310)
                        .frame(maxWidth: .infinity)
                    compactTrailing
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, split ? 14 : 12)
            .frame(width: width, height: 52)
        }
        .frame(height: 52)
        .overlay(alignment: .bottomTrailing) {
            if let panel {
                panelView(panel)
                    .offset(y: -64)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: panel)
        .sheet(item: $menuSheet) { sheet in
            switch sheet {
            case .songInfo:
                SongInfoSheet(player: player)
            case .lyricsEditor:
                if let track = player.currentTrack, let store = player.lyricsStore {
                    LyricsEditorView(store: store, track: track)
                }
            case .lyricsPicker:
                if let track = player.currentTrack, let store = player.lyricsStore {
                    LyricsPickerView(store: store, track: track, accent: player.themeAccent, amber: player.themeAmber)
                }
            case .lyricsAppearance:
                NavigationStack {
                    LyricsAppearanceView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L.string("settings.done")) { menuSheet = nil }
                            }
                        }
                }
            case .channels:
                ChannelsSheet(player: player)
            case .sourcePicker:
                AlohaSourcePickerSheet(player: player)
            case .collect:
                if let track = player.currentTrack, let viewModel {
                    AlohaCodaAddToPlaylistSheet(
                        track: track, viewModel: viewModel,
                        accent: accent)
                }
            case .sound:
                NavigationStack {
                    MusicSoundForm(accent: player.themeAccent, amber: player.themeAmber)
                        .navigationTitle(L.string("sound.title"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L.string("settings.done")) { menuSheet = nil }
                            }
                        }
                }
            }
        }
        // Glass as background only, never on the
        // content: the … Menu lives inside this
        // capsule, and a Menu presented from inside
        // interactive glass morphs the whole capsule
        // into the menu — the mini player vanished
        // while the menu was up (Jack 2026-12-18).
        // Background glass keeps the capsule drawn
        // under the menu; content stays put.
        .background {
            Capsule().fill(Color.clear)
                .modifier(AlohaMiniGlassSurface(shadow: .black.opacity(0.18)))
                .accessibilityHidden(true)
        }
        .modifier(NowPlayingZoomSourceModifier(zoom: player.zoomNamespace))
        // Panel open: swipes inside the lyrics/queue
        // panel scroll the panel only; the capsule
        // swipe-up must not open Now Playing through
        // the overlay (Jack 2026-12-18).
        .simultaneousGesture(
            DragGesture(minimumDistance: 8).onEnded { value in
                guard panel == nil,
                      value.translation.height < -24
                        || value.predictedEndTranslation.height < -60,
                      player.currentTrack != nil else { return }
                player.openNowPlaying()
            })
    }

    private func pill(_ icon: String, label: String, size: CGFloat = 13.5,
                      active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? accent : .primary.opacity(0.85))
                .frame(width: 30, height: 30)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accent.opacity(0.16))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(player.currentTrack == nil)
        .opacity(player.currentTrack == nil ? 0.4 : 1)
        .accessibilityLabel(label)
    }

    private func transport(_ icon: String, label: String,
                           size: CGFloat, width: CGFloat,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: width, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(player.currentTrack == nil)
        .opacity(player.currentTrack == nil ? 0.4 : 1)
        .accessibilityLabel(label)
    }

    private func leftTransport(full: Bool) -> some View {
        HStack(spacing: 2) {
            if full {
                pill("shuffle", label: L.string("nowplaying.shuffle"),
                     active: player.queue?.isShuffling == true) {
                    player.toggleShuffle()
                }
            }
            transport("backward.fill", label: L.string("player.previous"),
                      size: 17, width: 32) { player.previousTrack() }
            if player.isResolving, !player.isPlaying {
                ProgressView().tint(.primary).frame(width: 34, height: 36)
            } else {
                transport(player.isPlaying ? "pause.fill" : "play.fill",
                          label: L.string(player.isPlaying ? "player.pause" : "player.play"),
                          size: 21, width: 34) { player.togglePlayPause() }
            }
            transport("forward.fill", label: L.string("player.next"),
                      size: 17, width: 32) { player.nextTrack() }
            if full {
                pill(player.queue?.repeatMode == .one ? "repeat.1" : "repeat",
                     label: L.string("coda.player.repeatMode"),
                     active: (player.queue?.repeatMode ?? .off) != .off) {
                    player.cycleRepeatMode()
                }
            }
        }
        .frame(height: 52)
    }

    private var compactTrailing: some View {
        HStack(spacing: 0) {
            transport("backward.fill", label: L.string("player.previous"),
                      size: 17, width: 32) { player.previousTrack() }
            transport(player.isPlaying ? "pause.fill" : "play.fill",
                      label: L.string(player.isPlaying ? "player.pause" : "player.play"),
                      size: 19, width: 32) { player.togglePlayPause() }
            transport("forward.fill", label: L.string("player.next"),
                      size: 17, width: 32) { player.nextTrack() }
        }
    }

    private func centerDisplay(more: Bool) -> some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 9) {
                Button {
                    guard player.currentTrack != nil else { return }
                    player.openNowPlaying()
                } label: {
                    Group {
                        if let cover = player.currentTrack?.coverURLString.flatMap(URL.init(string:)) {
                            CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                                placeholder: { Color.primary.opacity(0.14) }
                        } else {
                            ZStack {
                                Color.primary.opacity(0.14)
                                Image(systemName: "music.note")
                                    .foregroundStyle(Color.primary.opacity(0.25))
                            }
                        }
                    }
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L.string("coda.openNowPlayingHint"))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(player.currentTrack?.title ?? L.string("coda.notPlaying"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if player.currentTrack != nil {
                            Button { player.toggleLikeCurrentTrack() } label: {
                                Image(systemName: player.isCurrentTrackLiked ? "star.fill" : "star")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(player.isCurrentTrackLiked
                                        ? Color(red: 0.96, green: 0.75, blue: 0.14)
                                        : Color.secondary.opacity(0.6))
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    // Coda subtitleText (PlayerBar.swift:
                    // 218-226): artist — album.
                    Text(wideSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard player.currentTrack != nil else { return }
                    player.openNowPlaying()
                }
                // Coda moreMenuButton (PlayerBar.swift:
                // 254-272): ellipsis 16.5 in 32x36, dimmed
                // placeholder with no track.
                if more {
                    if let viewModel, player.currentTrack != nil {
                        NowPlayingMoreMenu(player: player, viewModel: viewModel,
                                           labelStyle: .codaBar, menuSheet: $menuSheet) {
                            panel = .lyrics
                        }
                        .equatable()
                        .frame(width: 32, height: 36)
                    } else {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 36)
                            .opacity(0.4)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.bottom, 5)
            // Slim scrubber (PlayerBar.swift:207-214):
            // tap/drag seeks, fill follows the theme.
            GeometryReader { geo in
                let fraction = player.duration > 0
                    ? min(max(player.currentTime / player.duration, 0), 1) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.14))
                    Capsule().fill(accent)
                        .frame(width: geo.size.width * fraction)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                    guard player.duration > 0, geo.size.width > 0 else { return }
                    let f = min(max(value.location.x / geo.size.width, 0), 1)
                    player.seek(to: player.duration * f)
                })
            }
            .frame(height: 3)
            .padding(.bottom, 2)
            .opacity(player.currentTrack == nil ? 0.3 : 1)
        }
        .frame(height: 52)
    }

    private var wideSubtitle: String {
        guard let track = player.currentTrack else { return "Aloha" }
        let artist: String = track.displayArtist ?? ""
        let album: String = (track.album ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty, !album.isEmpty {
            return "\(artist) — \(album)"
        }
        return artist.isEmpty ? (album.isEmpty ? "Aloha" : album) : artist
    }

    private func rightUtility(panels: Bool) -> some View {
        HStack(spacing: 4) {
            if panels {
                pill("quote.bubble", label: L.string("lyrics.title"),
                     size: 16.5, active: panel == .lyrics) {
                    panel = panel == .lyrics ? nil : .lyrics
                }
                pill("list.bullet", label: L.string("coda.player.queueSplit"),
                     size: 16.5, active: panel == .queue) {
                    panel = panel == .queue ? nil : .queue
                }
            }
            AlohaWideRoutePicker(accent: accent)
                .frame(width: 32, height: 36)
        }
        .frame(height: 52)
    }

    @ViewBuilder
    private func panelView(_ panel: Panel) -> some View {
        // Coda Panels.swift: LyricsPanel width 320
        // (:19), QueuePanel width 340 (:196), header
        // title + count/contributor + close (:33-57,
        // :215-239), Divider 0.3.
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(L.string(panel == .lyrics ? "lyrics.title" : "coda.player.queueSplit"))
                            .font(.system(size: 15, weight: .semibold))
                        if panel == .queue {
                            Text(String(format: L.string("coda.queue.count"),
                                        player.upNextTracks.count + (player.currentTrack == nil ? 0 : 1)))
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if panel == .lyrics,
                       let source = player.lyricsStore?.lyrics?.sourceLabel,
                       !source.isEmpty {
                        Text(String(format: L.string("wide.lyrics.contributor"), source))
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                Button { self.panel = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().opacity(0.3)
            if panel == .lyrics { lyricsPanel } else { queuePanel }
        }
        .frame(width: panel == .lyrics ? 320 : 340, height: 440)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
    }

    private var lyricsPanel: some View {
        Group {
            if let lyrics = player.lyricsStore?.lyrics, !lyrics.lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            Color.clear.frame(height: 120)
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                lyricRow(index: index, line: line,
                                         synced: lyrics.synced,
                                         nextLineTime: index + 1 < lyrics.lines.count
                                             ? lyrics.lines[index + 1].time : nil)
                                    .id(index)
                            }
                            Color.clear.frame(height: 160)
                        }
                        .padding(.horizontal, 20)
                    }
                    // Coda lyricLine (Panels.swift:139-158):
                    // active 16 bold primary, inactive 14
                    // medium secondary at 0.72, translation
                    // 13/12 under the line, tap seeks.
                    // Auto-scroll pauses while the user
                    // scrolls (Panels.swift:84-107).
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { _ in lyricsUserScrolling = true }
                            .onEnded { _ in
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                    lyricsUserScrolling = false
                                    if let index = activeLyricIndex {
                                        withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) {
                                            proxy.scrollTo(index, anchor: .center)
                                        }
                                    }
                                }
                            })
                    .onChange(of: activeLyricIndex) { index in
                        guard let index, !lyricsUserScrolling else { return }
                        withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) {
                            proxy.scrollTo(index, anchor: .center)
                        }
                    }
                    .onAppear {
                        guard let index = activeLyricIndex else { return }
                        DispatchQueue.main.async {
                            proxy.scrollTo(index, anchor: .center)
                        }
                    }
                }
            } else if player.currentTrack != nil,
                      player.lyricsStore?.isLoading != true,
                      player.lyricsStore?.lyrics != nil {
                // Coda instrumental empty state
                // (Panels.swift:108-109).
                VStack(spacing: 8) {
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(L.string("wide.lyrics.instrumental"))
                        .font(.system(size: 15, weight: .semibold))
                    Text(L.string("wide.lyrics.enjoy"))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if player.currentTrack != nil {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(L.string("lyrics.loading"))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(L.string("lyrics.none"))
                        .font(.system(size: 15, weight: .semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func lyricRow(index: Int, line: LyricLine,
                          synced: Bool, nextLineTime: Double?) -> some View {
        let isActive: Bool = index == activeLyricIndex
        let translation: String = line.translation ?? ""
        // Jack 2026-12-21: 沉浸底栏播放条的歌词接入我们的
        // 歌词系统 + 逐字. The panel already read
        // `player.lyricsStore`, but rendered raw `line.text`
        // as plain Text — no script conversion, no word
        // timings, no lyrics look, translation always on.
        // Rows now go through the same renderer as the
        // lyrics sheet (`LyricsSheetContent.sheetLine`,
        // LyricsView.swift): `store.displayText` script
        // conversion, `AlohaLyricMainText` karaoke wipe
        // (sung words stay lit, the current word sweeps
        // inside its glyphs; syllable ends resolved as the
        // sheet/immersive column), LyricsLook face/scale/
        // colours, and the shared translation toggle.
        // Panel geometry stays Coda's (active 16 bold,
        // inactive 14 medium, translation 13/12 — scaled
        // by the look, as every other lyric view scales
        // its own sizes); unsynced lines read fully lit,
        // as in the sheet.
        let store = player.lyricsStore
        let look = LyricsLook.shared
        return Button {
            player.seek(to: line.time - (store?.timeOffset ?? 0))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                AlohaLyricMainText(
                    text: store?.displayText(line.text.isEmpty ? "♪" : line.text)
                        ?? (line.text.isEmpty ? "♪" : line.text),
                    syllables: synced ? line.words.enumerated().map { offset, word in
                        let end = word.endTime
                            ?? (offset + 1 < line.words.count
                                ? line.words[offset + 1].time
                                : line.endTime ?? nextLineTime ?? word.time)
                        return AlohaLyricSyllable(
                            text: store?.displayText(word.text) ?? word.text,
                            startTime: word.time,
                            endTime: max(end, word.time))
                    } : [],
                    isActive: isActive || !synced,
                    size: (isActive ? 16 : 14) * look.scale,
                    weight: isActive ? .bold : .medium,
                    lit: .primary, dim: .secondary,
                    lyricTime: player.currentTime + (store?.timeOffset ?? 0),
                    playing: player.isPlaying, revision: 0)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if showLyricsTranslation, !translation.isEmpty {
                    Text(store?.displayText(translation) ?? translation)
                        .font(look.font(size: (isActive ? 13 : 12) * look.scale,
                                        weight: .regular))
                        .foregroundStyle(isActive ? Color.secondary : Color.secondary.opacity(0.7))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(isActive || !synced ? 1 : 0.72)
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isActive)
    }

    private var activeLyricIndex: Int? {
        guard let lyrics = player.lyricsStore?.lyrics, lyrics.synced else { return nil }
        return lyrics.lineIndex(at: player.currentTime + (player.lyricsStore?.timeOffset ?? 0))
    }

    // Coda QueuePanel (Panels.swift:160-252) with the
    // iOS queue's drag/delete (IOSPlaybackQueueView
    // .swift:24-40 onMove, :110-116 remove, editMode
    // active): 正在播放 current row (not removable,
    // Panels.swift:281-292), 即将播放 upcoming rows
    // drag to reorder for real, swipe/context removes
    // that occurrence only.
    private var queuePanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let current = player.currentTrack {
                sectionLabel(L.string("nowplaying.playingNow"))
                queueRow(track: current, isCurrent: true, upcomingIndex: nil)
                    .padding(.horizontal, 12)
                if !queueRows.isEmpty {
                    sectionLabel(L.string("nowplaying.upNext"))
                        .padding(.top, 10)
                }
                List {
                    ForEach(Array(queueRows.enumerated()), id: \.element.id) { offset, item in
                        queueRow(track: item.track, isCurrent: false,
                                 upcomingIndex: offset)
                            .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 28))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    removeQueueRow(at: offset)
                                } label: {
                                    Label(L.string("lx.delete"), systemImage: "trash")
                                }
                            }
                    }
                    .onMove { offsets, destination in
                        if player.moveUpNext(fromOffsets: offsets, toOffset: destination) {
                            queueRows.move(fromOffsets: offsets, toOffset: destination)
                            reconcileQueueRows()
                        } else {
                            reconcileQueueRows()
                        }
                    }
                    if queueRows.isEmpty {
                        Text(L.string("wide.queue.noUpNext"))
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(.active))
                // The system reorder handle is drawn at the
                // List's own trailing edge, ignoring
                // listRowInsets; inset the whole List so
                // the handle (and duration) sit >=16pt
                // inside the panel frame.
                .padding(.trailing, 16)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(L.string("wide.queue.empty"))
                        .font(.system(size: 15, weight: .semibold))
                    Text(L.string("wide.queue.emptyHint"))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, 6)
        .onAppear { reconcileQueueRows() }
        .onChange(of: player.upNextTracks.map { $0.index }) { _ in
            reconcileQueueRows()
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
    }

    /// Coda reconcile (IOSPlaybackQueueView.swift:
    /// 73-87): keep row identity per occurrence.
    private func reconcileQueueRows() {
        var available = Dictionary(grouping: queueRows, by: { $0.track.videoId })
        queueRows = player.upNextTracks.map { entry in
            if var matches = available[entry.track.videoId], !matches.isEmpty {
                var item = matches.removeFirst()
                available[entry.track.videoId] = matches
                item.index = entry.index
                item.track = entry.track
                return item
            }
            return WideQueueItem(index: entry.index, track: entry.track)
        }
    }

    private func removeQueueRow(at offset: Int) {
        guard queueRows.indices.contains(offset) else { return }
        player.removeUpNext(trackIndex: queueRows[offset].index)
        reconcileQueueRows()
    }

    private func queueRow(track: PlaylistTrack, isCurrent: Bool,
                          upcomingIndex: Int?) -> some View {
        let artistText: String = track.displayArtist ?? L.string("player.unknownArtist")
        let titleColor: Color = isCurrent ? accent : .primary
        let durationText: String = track.durationSeconds.map { seconds in
            let total = Int(seconds)
            return String(format: "%d:%02d", total / 60, total % 60)
        } ?? ""
        return HStack(spacing: 8) {
            Button {
                guard !isCurrent, let upcomingIndex,
                      queueRows.indices.contains(upcomingIndex) else { return }
                player.playTrack(at: queueRows[upcomingIndex].index)
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if let cover = track.coverURLString.flatMap(URL.init(string:)) {
                            CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                                placeholder: { Color.primary.opacity(0.14) }
                        } else {
                            Color.primary.opacity(0.14)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(titleColor)
                            .lineLimit(1)
                        Text(artistText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ZStack {
                if isCurrent {
                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                } else if !durationText.isEmpty {
                    Text(durationText)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 36)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            if let upcomingIndex {
                Button(role: .destructive) {
                    removeQueueRow(at: upcomingIndex)
                } label: {
                    Label(L.string("wide.queue.removeFromUpNext"),
                          systemImage: "minus.circle")
                }
            }
        }
        .accessibilityAction(named: Text(L.string("wide.queue.moveUp"))) {
            if let upcomingIndex, upcomingIndex > 0 {
                moveQueueRow(at: upcomingIndex, to: upcomingIndex - 1)
            }
        }
        .accessibilityAction(named: Text(L.string("wide.queue.moveDown"))) {
            if let upcomingIndex, upcomingIndex + 1 < queueRows.count {
                moveQueueRow(at: upcomingIndex, to: upcomingIndex + 2)
            }
        }
    }

    private func moveQueueRow(at index: Int, to destination: Int) {
        let offsets = IndexSet(integer: index)
        if player.moveUpNext(fromOffsets: offsets, toOffset: destination) {
            withAnimation(.easeInOut(duration: 0.2)) {
                queueRows.move(fromOffsets: offsets, toOffset: destination)
            }
            reconcileQueueRows()
        }
    }
}

/// System AirPlay route picker (Coda
/// CurrentPlaybackDeviceButton, PlayerBar.swift:
/// 310-317): shows the current output device state,
/// tap opens the system route list.
private struct AlohaWideRoutePicker: UIViewRepresentable {
    let accent: Color
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .label
        view.activeTintColor = UIColor(accent)
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.activeTintColor = UIColor(accent)
    }
}

/// Coda `LandscapeShortcutGroup` metrics
/// (GlassTabBar.swift:551-558): icon 19...23 by cell.
private enum AlohaChromeGroup {
    static let innerInset: CGFloat = 4
    static func iconSize(for cellWidth: CGFloat) -> CGFloat {
        min(max((cellWidth * 0.37).rounded(), 19), 23)
    }
}

/// One chrome-bar capsule cell: a leading tab
/// (AlohaMainTab) or a trailing shortcut, drawn the
/// same either way.
struct AlohaChromeItem: Hashable {
    let id: String
    let icon: String
    let title: String
}

/// Coda `LandscapeShortcutCapsule`
/// (GlassTabBar.swift:563-612): touch surface inside its
/// own glass capsule; commit rule :593-600 (a plain tap
/// always commits, a drag only onto another item).
private struct AlohaChromeCapsule: View {
    let items: [AlohaChromeItem]
    let selectionIndex: Int?
    let cellWidth: CGFloat
    let engine: LiquidGlassTabBarEngine
    @Binding var glassScheme: ColorScheme?
    let onSelectIndex: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selectedIndex: Int? { selectionIndex }

    var body: some View {
        let barWidth = cellWidth * CGFloat(items.count)
            + AlohaChromeGroup.innerInset * 2
        LiquidGlassTabBarTouchSurface(
            engine: engine,
            itemTitles: items.map(\.title),
            selectedIndex: selectedIndex,
            innerInset: AlohaChromeGroup.innerInset,
            cellWidth: cellWidth
        ) { index, didDrag in
            guard items.indices.contains(index) else { return }
            if !didDrag || index != selectionIndex {
                onSelectIndex(index)
            }
        }
        .frame(width: barWidth, height: 52)
        .background { AlohaGlassSchemeReader(scheme: $glassScheme) }
        .glassSurface(.regular, in: Capsule())
        .accessibilityRepresentation {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Button(item.title) { onSelectIndex(index) }
                        .accessibilityAddTraits(index == selectionIndex ? .isSelected : [])
                }
            }
        }
        .onAppear {
            engine.configure(itemCount: items.count,
                             selectedIndex: selectedIndex,
                             reduceMotion: reduceMotion)
        }
        .onChange(of: selectedIndex) { next in
            engine.syncSelection(next)
        }
        .onChange(of: items) { _ in
            engine.configure(itemCount: items.count,
                             selectedIndex: selectedIndex,
                             reduceMotion: reduceMotion)
        }
        .onChange(of: reduceMotion) { next in
            engine.reduceMotion = next
            engine.wake()
        }
    }
}

/// Coda `GlassSchemeReader` (GlassTabBar.swift:619-633).
private struct AlohaGlassSchemeReader: View {
    @Binding var scheme: ColorScheme?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Color.clear
            .onAppear { scheme = colorScheme }
            .onChange(of: colorScheme) { scheme = $0 }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Coda `LandscapeShortcutMetalOverlay`
/// (GlassTabBar.swift:637-673): resting pill, crisp icons
/// and lifted lens in front of the glass, bleeding past
/// the capsule unclipped.
private struct AlohaChromeMetalOverlay: View {
    let items: [AlohaChromeItem]
    let cellWidth: CGFloat
    let engine: LiquidGlassTabBarEngine
    let glassScheme: ColorScheme?
    let accent: Color

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let barWidth = cellWidth * CGFloat(items.count)
            + AlohaChromeGroup.innerInset * 2
        let barSize = CGSize(width: barWidth, height: 52)
        let icon = AlohaChromeGroup.iconSize(for: cellWidth)
        Color.clear
            .frame(width: barWidth, height: 52)
            .overlay(alignment: .topLeading) {
                LiquidGlassTabBarOverlay(
                    engine: engine,
                    icons: items.map(\.icon),
                    barSize: barSize,
                    innerInset: AlohaChromeGroup.innerInset,
                    cellWidth: cellWidth,
                    iconSize: icon,
                    libraryIconSize: icon + 3,
                    isDark: (glassScheme ?? colorScheme) == .dark,
                    accent: accent
                )
                .frame(
                    width: barWidth + LiquidGlassTabBarOverlay.bleedX * 2,
                    height: 52 + LiquidGlassTabBarOverlay.bleedTop
                        + LiquidGlassTabBarOverlay.bleedBottom
                )
                .offset(x: -LiquidGlassTabBarOverlay.bleedX,
                        y: -LiquidGlassTabBarOverlay.bleedTop)
                .allowsHitTesting(false)
            }
            .allowsHitTesting(false)
    }
}

/// Coda `IOSMiniPlayerBar` legacyOverlay
/// (GlassTabBar.swift:226-340): cover 40 r6 shadow black
/// 0.15/r4/y1, title subheadline semibold, artist caption
/// secondary, prev/play/next 36pt targets with 20pt
/// symbols, spacing 10, padding h12 v6, glass capsule;
/// tap the summary opens Now Playing, swipe up expands
/// (:342-374, threshold -24 / predicted -60).
/// Also the portrait Coda-style mini bar on ordinary
/// pages (`alohaPlayerInset`): Coda's legacyOverlay
/// capsule above the tab bar (GlassTabBar.swift:226-340,
/// IOSMainWindow.swift:1845-1856 docked legacy overlay).
/// The drawn-glass form is Coda's `FloatingGlassSurface`
/// (GlassSurface.swift:317-390) for this capsule only —
/// interactive glass + shadow black 0.22 dark / 0.09
/// light, r12 y4 on iOS 26; below it the material clipped
/// to the capsule with no shadow (the bar is the zoom
/// source, :368-375) — plus `blocksTouchPassThrough`
/// (GlassSurface.swift:475-491, GlassTabBar.swift:256)
/// so taps in the gaps never reach the page under it.
/// The shared Yingxia `glassSurface` is untouched, so
/// 经典 keeps its own surface exactly.
private struct AlohaMiniGlass: ViewModifier {
    let draws: Bool
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder func body(content: Content) -> some View {
        if draws {
            content
                .background {
                    Capsule().fill(Color.clear)
                        .contentShape(Capsule())
                        .onTapGesture {}
                        #if os(iOS)
                        .background(AlohaMiniTouchBarrier())
                        #endif
                        .accessibilityHidden(true)
                }
                .modifier(AlohaMiniGlassSurface(shadow: .black.opacity(
                    scheme == .dark ? 0.22 : 0.09)))
        } else { content }
    }
}

private struct AlohaMiniGlassSurface: ViewModifier {
    let shadow: Color
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.glassSurface(.regular.interactive(), in: Capsule())
                .shadow(color: shadow, radius: 12, y: 4)
        } else {
            content.glassSurface(.regular.interactive(), in: Capsule())
                .clipShape(Capsule())
        }
        #else
        content.glassSurface(.regular.interactive(), in: Capsule())
            .clipShape(Capsule())
        #endif
    }
}

#if os(iOS)
/// Coda `UIKitTouchBarrier` (GlassSurface.swift:494-510):
/// before iOS 18 UIKit hit testing can still reach the
/// page under SwiftUI chrome; a real view behind the
/// capsule ends it here.
private struct AlohaMiniTouchBarrier: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        view.isAccessibilityElement = false
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {}
}
#endif

struct AlohaCoverFlowMiniPlayer: View {
    /// Coda IOSMiniPlayerBar.Presentation (GlassTabBar.swift:227-237):
    /// legacyOverlay draws own glass; bottom/inline accessory are
    /// system-owned surfaces (no glass), inline is compact.
    // drawnAccessory: the plugin has no system tab
    // accessory, so it draws the IPA slot's own
    // geometry itself -- expanded metrics (cover 40,
    // title + artist, prev/play/next) in the system
    // capsule's 48pt height (Apple
    // tabViewBottomAccessory: expanded above the tab
    // bar, or at the bottom of the tab's content
    // view in the vertical-rail form; length from
    // the host tab bar's column, treated as the
    // plugin's own -- drawnAccessorySideInset).
    // Vertical padding 4 is what fits cover 40 in
    // that 48; legacyOverlay keeps Coda's 52pt
    // docked form (GlassTabBar.swift:227-237,
    // Theme.swift FloatingChrome miniPlayerHeight).
    // Jack 2026-12-30 00:12 HST: plugin mini bar
    // size/length must follow the IPA bar.
    enum Presentation { case legacyOverlay, bottomAccessory, inlineAccessory, compactOverlay, drawnAccessory
        var isInline: Bool { self == .inlineAccessory || self == .compactOverlay }
        var drawsBackground: Bool { self == .legacyOverlay || self == .compactOverlay || self == .drawnAccessory }
        var verticalPadding: CGFloat {
            switch self {
            case .inlineAccessory, .compactOverlay: return 3
            case .drawnAccessory: return 4
            case .legacyOverlay, .bottomAccessory: return 6
            }
        }
    }
    let player: PlayerViewModel
    var presentation: Presentation = .legacyOverlay
    /// Coda `IOSMiniPlayerBar.ink` (GlassTabBar.swift:
    /// 242-244): the tab accessory's content takes the tab
    /// bar titles' colour (`AlohaTabBarInk`); nil follows
    /// the scheme, as the drawn-glass forms do.
    var ink: Color? = nil
    /// Jack 2026-12-21: Duo inner portrait, tab bar
    /// minimized — the inline accessory is wide enough
    /// for prev/next, so they stay (inline metrics kept;
    /// Coda GlassTabBar.swift:274,285 hides them inline
    /// on a phone, where there is no room).
    var showsInlineTransport = false
    private var showsTransport: Bool {
        !presentation.isInline || showsInlineTransport
    }
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    /// Detail cover verdict (Jack 2026-12-26 16:45):
    /// the drawn-glass forms (portrait capsule,
    /// landscape centre, plugin strip) take the
    /// Yingxia on-demand scheme while a detail
    /// shows, as the accessory form does through
    /// the ink sync; nil off detail, scheme as
    /// before.
    @ObservedObject private var detailVerdict =
        AlohaDetailSchemeVerdict.shared
    @Environment(\.colorScheme) private var scheme
    private var resolvedInk: Color? {
        detailVerdict.isDark.map { $0 ? .white : .black }
            ?? ink
    }
    /// Duo outer landscape only (Jack 2026-12-21):
    /// the three transport buttons' spacing tightens
    /// 10 -> 4 and the title truncates; button targets
    /// keep 36pt. Inner/ordinary phones keep Coda's 10.
    private var narrow: Bool {
        orientation.isDuoOuterLandscape && !presentation.isInline
    }

    var body: some View {
        HStack(spacing: presentation.isInline ? 8 : (narrow ? 4 : 10)) {
            // Coda `showNowPlaying` (GlassTabBar.swift:
            // 358-374): the button is never disabled; idle
            // it simply opens nothing.
            Button {
                guard player.currentTrack != nil else { return }
                player.openNowPlaying()
            } label: { trackSummary }
                .buttonStyle(.plain)
                .accessibilityLabel(player.currentTrack.map {
                    "\($0.title)，\($0.displayArtist ?? "")"
                } ?? L.string("coda.notPlaying"))
                .accessibilityHint(L.string("coda.openNowPlayingHint"))
            if showsTransport {
                // Coda disables prev/next only in FM mode
                // (GlassTabBar.swift:276,287), which Aloha
                // has no form of; at a queue end they stay
                // live and do nothing, never dimmed — the
                // dimmed-at-the-end rule is 经典's strip.
                transport("backward.fill", label: L.string("player.previous")) {
                    player.previousTrack()
                }
                .transition(presentation.drawsBackground ? .identity : .opacity)
            }
            Group {
                if player.isResolving, !player.isPlaying {
                    ProgressView().tint(resolvedInk ?? .primary)
                        .frame(width: 36, height: 36)
                } else {
                    transport(player.isPlaying ? "pause.fill" : "play.fill",
                              label: L.string(player.isPlaying ? "player.pause" : "player.play")) {
                        // Coda `togglePlayPause` guards the
                        // track (PlayerService.swift:699);
                        // Aloha's resume would launch a load.
                        guard player.currentTrack != nil else { return }
                        player.togglePlayPause()
                    }
                }
            }
            if showsTransport {
                transport("forward.fill", label: L.string("player.next")) {
                    player.nextTrack()
                }
                .transition(presentation.drawsBackground ? .identity : .opacity)
            }
        }
        .padding(.horizontal, presentation.isInline ? 8 : 12)
        .padding(.vertical, presentation.verticalPadding)
        .frame(maxWidth: .infinity)
        .modifier(AlohaMiniGlass(draws: presentation.drawsBackground))
        // Shrink-to-mini target (Yingxia NowPlayingZoomSource):
        // every 沉浸 form — portrait capsule, landscape
        // chrome centre, tab accessory — is the source the
        // full player zooms back into on pull-down.
        .modifier(NowPlayingZoomSourceModifier(zoom: player.zoomNamespace))
        .simultaneousGesture(
            DragGesture(minimumDistance: 8).onEnded { value in
                guard value.translation.height < -24
                        || value.predictedEndTranslation.height < -60,
                      player.currentTrack != nil else { return }
                player.openNowPlaying()
            })
        .environment(\.colorScheme,
                     detailVerdict.isDark.map {
                         $0 ? ColorScheme.dark : .light
                     } ?? scheme)
    }

    private var trackSummary: some View {
        HStack(spacing: presentation.isInline ? 8 : 10) {
            Group {
                if let cover = player.currentTrack?.coverURLString.flatMap(URL.init(string:)) {
                    CachedCoverImage(url: cover) { $0.resizable().scaledToFill() }
                        placeholder: { Color.primary.opacity(0.14) }
                } else {
                    ZStack {
                        Color.primary.opacity(0.14)
                        Image(systemName: "music.note")
                            .foregroundStyle(Color.primary.opacity(0.25))
                    }
                }
            }
            .frame(width: presentation.isInline ? 30 : 40, height: presentation.isInline ? 30 : 40)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.currentTrack?.title ?? L.string("coda.notPlaying"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(resolvedInk ?? .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !presentation.isInline {
                    // Coda's fallback artist is its own name
                    // (GlassTabBar.swift:319); Aloha's is
                    // Aloha — brand, not layout.
                    Text(player.currentTrack?.displayArtist ?? "Aloha")
                        .font(.caption)
                        .foregroundStyle(resolvedInk.map { $0.opacity(0.6) } ?? .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(-1)
        }
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Coda `PlayerTransportButton` / `PlayerPlayPauseButton`
    /// at mini size (PlayerBar.swift:1045-1103): 20pt
    /// semibold symbol in a 36pt target, symbol-replace
    /// transition, transport press feedback (scale 0.9,
    /// tint disc 0.1, ButtonStyles.swift:379-396) — not
    /// 经典's plain buttons. Never disabled (above).
    private func transport(_ icon: String, label: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .modifier(AlohaCodaSymbolTransition(symbol: icon))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(resolvedInk ?? .primary)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(AlohaCodaTransportButtonStyle(
            diameter: 36, tint: resolvedInk ?? .primary))
        .accessibilityLabel(label)
    }
}

/// Coda `CoverFlowMotion` + `CoverFlowTicker`
/// (CoverFlowView.swift:286-338): `presented` is the row
/// as drawn this frame (the Animatable stage reports it),
/// `target` where it is heading. Tap/drag/settle read
/// `presented`, never the spring's destination — reading
/// the destination made a tap mid-coast act on a cover
/// not yet centred and a new drag jump to the old target.
private final class AlohaCoverFlowMotion {
    var presented: CGFloat = 0
    var target: CGFloat = 0
    private var tickIndex = 0
    #if os(iOS)
    private lazy var feedback = UISelectionFeedbackGenerator()
    private var lastTick: CFTimeInterval = 0
    #endif

    func jump(to position: CGFloat) {
        presented = position
        target = position
    }

    /// Nothing is felt when the row is merely laid out.
    func rest(at position: CGFloat) {
        jump(to: position)
        tickIndex = Int(position.rounded())
    }

    func show(_ position: CGFloat, count: Int) {
        presented = position
        tick(count: count)
    }

    func tick(count: Int) {
        guard count > 0, abs(presented - CGFloat(tickIndex)) > 0.55 else { return }
        let next = min(count - 1, max(0, Int(presented.rounded())))
        guard next != tickIndex else { return }
        tickIndex = next
        #if os(iOS)
        // A fast coast keeps single clicks apart instead
        // of one long buzz (CoverFlowView.swift:313-320).
        let now = CACurrentMediaTime()
        guard now - lastTick > 0.035 else { return }
        lastTick = now
        DispatchQueue.main.async { [self] in
            feedback.selectionChanged()
            feedback.prepare()
        }
        #endif
    }

    @MainActor func prepareFeedback() {
        #if os(iOS)
        feedback.prepare()
        #endif
    }
}

struct AlohaCoverFlowView: View {
    let items: [AlohaCoverFlowItem]
    /// Which row this is: the single screen swaps rows
    /// while fully out, so the new row is placed then,
    /// unseen — never a spring across its covers.
    var rowID: UUID? = nil
    var bottomInset: CGFloat = 0
    /// Theme-canvas floor colour (see AlohaCoverFlowScreen).
    let floor: Color
    /// Where this row was left (PhoneCoverFlow.swift:686-697).
    var initialFocusID: String? = nil
    var onFocus: (String) -> Void = { _ in }
    /// IDs of the track now playing (its videoId plus
    /// cross-platform catalog IDs). Jack 2026-12-21:
    /// browsing never yanks the row, but after 5 s with
    /// no action it returns to the playing song.
    var playingIDs: [String] = []
    let onPlay: (Int) -> Void
    let onOpen: (Int) -> Void

    @State private var position: CGFloat = 0
    @State private var locateTask: Task<Void, Never>?
    @State private var selectionID: String?
    @State private var isPlaced = false
    @State private var motion = AlohaCoverFlowMotion()
    @State private var dragOrigin: CGFloat?
    @GestureState private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var lastIndex: CGFloat { CGFloat(max(0, items.count - 1)) }

    var body: some View {
        GeometryReader { proxy in
            // CoverFlowView.swift:128-130: geometry over the
            // height left above the floating chrome.
            let geometry = AlohaCoverFlowGeometry(
                size: CGSize(width: proxy.size.width,
                             height: max(1, proxy.size.height - bottomInset)))
            ZStack(alignment: .top) {
                // CoverFlowStage (CoverFlowView.swift:340-383):
                // Animatable on position, so the spring drives
                // every cover's projection/offset in one
                // interpolation — a plain stage let the
                // transforms lag the offset and ghost.
                AlohaCoverFlowStage(position: position, items: items,
                                    geometry: geometry, motion: motion,
                                    dimsTowardWhite: scheme == .light,
                                    onPlay: onPlay,
                                    onTap: { tap($0) })
                    .frame(width: proxy.size.width, height: proxy.size.height,
                           alignment: .topLeading)
                caption
                    .frame(maxWidth: max(0, proxy.size.width - 160))
                    .padding(.top, geometry.center.y + geometry.side / 2 + 14)
                    .allowsHitTesting(false)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(drag(geometry))
        }
        .clipped()
        .onAppear { place(); armLocate() }
        .onDisappear { locateTask?.cancel(); locateTask = nil }
        .onChange(of: playingIDs) { _, _ in armLocate() }
        .onChange(of: isTouching) { touching in
            guard !touching, dragOrigin != nil else { return }
            DispatchQueue.main.async {
                guard dragOrigin != nil else { return }
                dragOrigin = nil
                settle(velocity: 0)
            }
        }
        .onChange(of: items) { _ in place(); armLocate() }
        .onChange(of: rowID) { _, _ in
            dragOrigin = nil
            isPlaced = false
            selectionID = nil
            place()
            armLocate()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in
            move(to: motion.target.rounded() + (direction == .increment ? 1 : -1))
            armLocate()
        }
    }

    private var caption: some View {
        AlohaCoverFlowCaption(position: position, items: items, floor: floor)
            .accessibilityElement(children: .combine)
    }

    /// CoverFlowView.swift:210-220 `place`. An empty
    /// (still loading) detail row does not count as
    /// placed, so the focus restore still lands when
    /// its songs arrive.
    private func place() {
        guard !items.isEmpty else { return }
        let start = isPlaced ? selectionID : initialFocusID
        let index = items.firstIndex { $0.id == start }
            ?? (isPlaced ? Int(min(lastIndex, max(0, motion.target.rounded()))) : 0)
        isPlaced = true
        guard dragOrigin == nil else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { position = CGFloat(index) }
        motion.rest(at: CGFloat(index))
        publish(CGFloat(index))
    }

    /// CoverFlowView.swift:222-225: the cover centred
    /// this frame opens; any other is moved to.
    private func tap(_ index: Int) {
        guard items.indices.contains(index) else { return }
        armLocate()
        if abs(motion.presented - CGFloat(index)) < 0.5 { onOpen(index) }
        else { move(to: CGFloat(index)) }
    }

    /// CoverFlowView.swift:227-243.
    private func drag(_ geometry: AlohaCoverFlowGeometry) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                locateTask?.cancel()
                locateTask = nil
                let origin = dragOrigin ?? motion.presented
                if dragOrigin == nil { motion.prepareFeedback() }
                dragOrigin = origin
                follow(origin - value.translation.width / geometry.dragStep)
            }
            .onEnded { value in
                dragOrigin = nil
                settle(velocity: -(value.predictedEndTranslation.width
                    - value.translation.width) / geometry.dragStep / 0.25)
            }
    }

    /// Past either end the row follows reluctantly
    /// (CoverFlowView.swift:246-255).
    private func follow(_ next: CGFloat) {
        let bounded = min(lastIndex, max(0, next))
        let target = bounded + (next - bounded) * 0.25
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { position = target }
        motion.jump(to: target)
        motion.tick(count: items.count)
        publish(target)
    }

    /// Coasts to the cover the release speed reaches
    /// (CoverFlowView.swift:259-262).
    private func settle(velocity: CGFloat) {
        move(to: (motion.presented + velocity * 0.22).rounded(), velocity: velocity)
        armLocate()
    }

    /// Jack 2026-12-21: 5 s with no action returns the
    /// row to the playing song; any drag cancels and
    /// re-arms on release, so browsing is never yanked.
    /// Item IDs carry an index prefix
    /// ("<index>-<videoId>", plugin rows
    /// "<index>-<provider>-<songID>"), so match the
    /// playing ID as the suffix. No match (playing song
    /// not in this row, or nothing playing): stay put.
    private func armLocate() {
        locateTask?.cancel()
        guard !playingIDs.isEmpty, !items.isEmpty else { return }
        locateTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, dragOrigin == nil, !isTouching else { return }
            guard let index = items.firstIndex(where: { item in
                playingIDs.contains { item.id == $0 || item.id.hasSuffix("-\($0)") }
            }) else { return }
            guard abs(motion.target - CGFloat(index)) > 0.5 else { return }
            move(to: CGFloat(index))
        }
    }

    /// CoverFlowView.swift:264-281: critically damped,
    /// so the row never swings past its cover.
    private func move(to target: CGFloat, velocity: CGFloat = 0) {
        let target = min(lastIndex, max(0, target))
        let from = motion.presented
        motion.target = target
        publish(target)
        if reduceMotion { follow(target); return }
        let distance = target - from
        guard distance != 0 else { position = target; return }
        let frequency: Double = abs(distance) > 4 ? 7 : 10
        let initial = max(-frequency, min(frequency, Double(velocity / distance)))
        withAnimation(.interpolatingSpring(mass: 1, stiffness: frequency * frequency,
                                           damping: 2 * frequency,
                                           initialVelocity: initial)) {
            position = target
        }
    }

    /// CoverFlowView.swift:283-291.
    private func publish(_ position: CGFloat) {
        guard !items.isEmpty else { return }
        let index = min(items.count - 1, max(0, Int(position.rounded())))
        let id = items[index].id
        guard selectionID != id else { return }
        selectionID = id
        onFocus(id)
    }
}

/// CoverFlowStage (CoverFlowView.swift:340-383): Animatable
/// on position; entries keyed by item id (not index), so a
/// sliding row never reuses one cover's view for another
/// item — that reuse cross-faded artwork into a ghost.
/// Dimming is Coda's overlay rectangle
/// (CoverFlowView.swift:391: floor colour at
/// `geometry.dimming(distance)` over the equatable cover),
/// tinted to the floor's pole (white in light, black in
/// dark, CoverFlowFlip.swift:534) and masked to the
/// cover+reflection silhouette, because Aloha's floor is
/// the theme gradient and a solid rectangle showed as a
/// panel trailing each cover. It was `.brightness(...)`
/// before: a colour filter over the whole cover subtree,
/// re-rendered offscreen for every visible cover on every
/// frame the amount changed — the row's main per-frame
/// cost. An overlay's opacity is plain compositing, and
/// the mask's stops are static.
private struct AlohaCoverFlowStage: View, Animatable {
    var position: CGFloat
    let items: [AlohaCoverFlowItem]
    let geometry: AlohaCoverFlowGeometry
    let motion: AlohaCoverFlowMotion
    let dimsTowardWhite: Bool
    let onPlay: (Int) -> Void
    let onTap: (Int) -> Void

    var animatableData: CGFloat {
        get { position }
        set {
            position = newValue
            // CoverFlowView.swift:352-358: the stage
            // reports each presented frame (coast
            // included) to the motion, which ticks.
            motion.show(newValue, count: items.count)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(entries, id: \.item.id) { entry in
                let distance = CGFloat(entry.index) - position
                AlohaCoverFlowCover(item: entry.item, side: geometry.side,
                                    isDark: !dimsTowardWhite)
                    .equatable()
                    .overlay { dimmingOverlay(distance) }
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(entry.index) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(AlohaContentText.display(entry.item.title)), \(AlohaContentText.display(entry.item.subtitle))"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { onTap(entry.index) }
                    .overlay(alignment: .topTrailing) {
                        if abs(distance) < 0.5 {
                            AlohaCoverFlowPlayButton(side: geometry.side) {
                                onPlay(entry.index)
                            }
                            .opacity(Double(1 - abs(distance) * 2))
                        }
                    }
                    .projectionEffect(ProjectionTransform(geometry.transform(distance)))
                    .offset(x: geometry.center.x - geometry.side / 2 + geometry.x(distance),
                            y: geometry.center.y - geometry.side / 2)
                    .zIndex(-Double(abs(distance)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var entries: [(index: Int, item: AlohaCoverFlowItem)] {
        geometry.visible(around: position, count: items.count)
            .map { ($0, items[$0]) }
    }

    /// Pole-colour fade over face + reflection, masked
    /// to their silhouette: full over the face, then
    /// the reflection's own alpha stops (0.45/0.1/0,
    /// see `AlohaCoverFlowCover`) so the transparent
    /// part of the reflection takes no panel.
    @ViewBuilder
    private func dimmingOverlay(_ distance: CGFloat) -> some View {
        let amount = geometry.dimming(distance)
        if amount > 0 {
            let ratio = AlohaCoverFlowGeometry.reflectionRatio
            let face = 1 / (1 + ratio)
            Rectangle()
                .fill(dimsTowardWhite ? Color.white : Color.black)
                .opacity(amount)
                .frame(width: geometry.side,
                       height: geometry.side * (1 + ratio) + 1)
                .mask {
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: Double(face)),
                        .init(color: .black.opacity(0.45), location: Double(face)),
                        .init(color: .black.opacity(0.1),
                              location: Double(face + (1 - face) * 0.55)),
                        .init(color: .black.opacity(0), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
                .allowsHitTesting(false)
        }
    }
}

/// CoverFlowCaption (CoverFlowFlip.swift:540-564); ink
/// follows the theme canvas scheme (primary/secondary),
/// shadow floor (theme canvas) 0.8 r4.
private struct AlohaCoverFlowCaption: View, Animatable {
    var position: CGFloat
    let items: [AlohaCoverFlowItem]
    let floor: Color

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        if !items.isEmpty {
            let item = items[min(items.count - 1, max(0, Int(position.rounded())))]
            VStack(spacing: 3) {
                Text(AlohaContentText.display(item.title)).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(AlohaContentText.display(item.subtitle)).font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .shadow(color: floor.opacity(0.8), radius: 4)
        }
    }
}

/// CoverFlowCover (CoverFlowView.swift:387-476): face +
/// reflection, placeholder a step off the floor
/// (CoverFlowFlip.swift:536-538: gray 0.14 dark / 0.88
/// light, note inverse at 0.25). Coda stands the reflection on
/// a solid floor panel (CoverFlowView.swift:444-457)
/// because its whole background is that one floor colour;
/// Aloha's background is the theme gradient (Jack
/// 2026-12-13), so the panel and the card background
/// showed as solid rectangles. The reflection here is
/// the mirrored face under a transparent alpha gradient
/// only — the inverse of Coda's floor-fade stops
/// 0.55/0.9/1 (CoverFlowFlip.swift:530), i.e. image alpha
/// 0.45/0.1/0 — letting the theme show through.
private struct AlohaCoverFlowCover: View, Equatable {
    let item: AlohaCoverFlowItem
    let side: CGFloat
    let isDark: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.side == rhs.side && lhs.isDark == rhs.isDark
    }

    var body: some View {
        // One load for face + reflection (Coda
        // CoverFlowView.swift:419-420: "Loads its
        // artwork once and reuses it for both face and
        // reflection"). Two `CachedCoverImage`s here
        // meant two tasks and two decodes of the same
        // cover for every visible entry, landing as
        // state updates while the row was moving.
        Group {
            if let url = item.coverURL {
                CachedCoverImage(url: url) { image in
                    stack { image.resizable().scaledToFill() }
                } placeholder: {
                    stack { placeholder }
                }
            } else {
                stack { placeholder }
            }
        }
    }

    @ViewBuilder
    private func stack<Face: View>(@ViewBuilder face: () -> Face) -> some View {
        VStack(spacing: 1) {
            face()
                .frame(width: side, height: side)
                .clipped()
            face()
                .frame(width: side, height: side)
                .clipped()
                .scaleEffect(x: 1, y: -1)
                .frame(width: side,
                       height: side * AlohaCoverFlowGeometry.reflectionRatio,
                       alignment: .top)
                .clipped()
                .mask {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.45), location: 0),
                        .init(color: .black.opacity(0.1), location: 0.55),
                        .init(color: .black.opacity(0), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
                .allowsHitTesting(false)
        }
        .frame(width: side)
    }

    private var placeholder: some View {
        ZStack {
            Color(white: isDark ? 0.14 : 0.88)
            Image(systemName: "music.note")
                .font(.system(size: side * 0.2, weight: .medium))
                .foregroundStyle(Color(white: isDark ? 1 : 0).opacity(0.25))
        }
    }
}

/// CoverFlowPlayButton (CoverFlowPlayback.swift:77-118):
/// black 0.45 disc, white 0.25 hairline, white glyph —
/// never the theme accent.
private struct AlohaCoverFlowPlayButton: View {
    let side: CGFloat
    let onPlay: () -> Void

    private var size: CGFloat { max(36, min(48, side * 0.17)) }

    var body: some View {
        Button(action: onPlay) {
            ZStack {
                Circle().fill(Color.black.opacity(0.45))
                Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
                Image(systemName: "play.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(x: size * 0.03)
            }
            .frame(width: size, height: size)
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("player.play"))
        .accessibilityIdentifier("coverFlowPlay")
    }
}

#if os(iOS)
// MARK: - Scene scroll preservation (batchCQ)
//
// Jack 2026-12-24: every page slides up a little each
// time the app returns from the background — the page
// does not keep its place, and the drift accumulates.
// Mechanism, per Coda's `ScenePreservingScrollView`
// (Wow-CaiCai/Coda, Jack's designated source): UIKit
// performs a snapshot layout as the scene resigns, and
// that layout (changed safe-area / bar insets in the
// snapshot) moves scroll offsets; nothing moves them
// back on activation. Coda keeps the position with the
// SwiftUI page instead of the UIKit scroll view
// (`ScenePreservingScrollView.swift:3-5`): recording
// suspends at `willResignActive`, before the snapshot
// layout starts (`:464-470`, `:511-517`), the saved
// offset is restored at `didBecomeActive` (`:519-523`)
// and protected while the scene lays out again after
// activation, settling after 0.3s (`:580-600`). The
// saved x is measured from the leading content edge,
// not the raw offset, because the left safe-area inset
// changes with rotation and with the snapshot layout
// (`:446-451`, `:537-543`); a page at the top restores
// to the current top inset (`:576-578`).
//
// Aloha's pages are plain ScrollView/List/Form with no
// per-page wrapper to hang Coda's probe on, so the same
// mechanism runs once at each root (app root, plugin
// root and plugin settings): at resign, every scroll
// view under the root — presented sheets/covers
// included — records its offset; at activation the
// offsets are put back and re-asserted through the
// settle window. Only small drift is corrected: a
// scroll view that moved far while away (lyrics
// following playback, a page repositioning itself on
// foreground) is left where it went, and one the user
// is touching or flicking is dropped from the restore
// at once. In the plugin the walk stays inside Aloha's
// own controller subtree and what it presents — the
// host's pages are never touched; the player cover the
// host presents is therefore not covered there.

/// Mounted in the background of each root; registers
/// the root's hosting controller with the guard.
struct AlohaSceneScrollGuardProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        // A root-sized background probe must never take
        // touches (the other root probes already opt out).
        probe.isUserInteractionEnabled = false
        probe.backgroundColor = .clear
        return probe
    }
    func updateUIView(_ view: Probe, context: Context) { view.register() }
    static func dismantleUIView(_ view: Probe, coordinator: Void) {
        view.unregister()
    }

    final class Probe: UIView {
        private weak var controller: UIViewController?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            register()
        }

        func register() {
            guard window != nil else { return }
            var responder: UIResponder? = self
            while let current = responder {
                if let found = current as? UIViewController {
                    guard found !== controller else { return }
                    if let controller {
                        AlohaSceneScrollGuard.shared.unregister(controller)
                    }
                    controller = found
                    AlohaSceneScrollGuard.shared.register(found)
                    return
                }
                responder = current.next
            }
        }

        func unregister() {
            if let controller {
                AlohaSceneScrollGuard.shared.unregister(controller)
            }
            controller = nil
        }
    }
}

@MainActor
private final class AlohaSceneScrollGuard: NSObject {
    static let shared = AlohaSceneScrollGuard()

    private struct Saved {
        weak var scroll: UIScrollView?
        /// x from the leading content edge (Coda
        /// `recorded`, ScenePreservingScrollView.swift:
        /// 537-539), y the raw offset.
        var recorded: CGPoint
        var atTop: Bool
        var atLeading: Bool
        /// Place in the snapshot walk (batchPN): the
        /// host / SwiftUI can rebuild the hierarchy
        /// while away (Jack 2027-01-01: switching app
        /// and back lost the page place), so the saved
        /// scroll view itself is gone on return and
        /// the weak reference with it. The walk order
        /// is deterministic for the same hierarchy, so
        /// a recreated scroll view is adopted by index
        /// and given the saved offset.
        var index: Int
    }

    private final class WeakController {
        weak var controller: UIViewController?
        init(_ controller: UIViewController) { self.controller = controller }
    }

    private var roots: [ObjectIdentifier: WeakController] = [:]
    private var saved: [Saved] = []
    private var observers: [NSObjectProtocol] = []
    private var link: CADisplayLink?
    private var settleUntil: CFTimeInterval = 0
    /// Hard stop for the settle window (batchPN): a
    /// page whose content reloads after the return
    /// only grows tall enough to reach the saved
    /// offset seconds later, so protection runs
    /// until every entry lands, at most this long.
    private var hardUntil: CFTimeInterval = 0

    /// Snapshot-layout drift is inset-sized. Anything
    /// that moved further than this while away moved on
    /// purpose and is not pulled back.
    private static let driftLimit: CGFloat = 160

    func register(_ controller: UIViewController) {
        roots[ObjectIdentifier(controller)] = WeakController(controller)
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            // UIApplication resigns before the scene's
            // snapshot layout starts (Coda :465-466):
            // record here, never at didEnterBackground,
            // when UIKit may already have laid the
            // snapshot out (Coda :513-515).
            center.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.snapshot() }
            },
            center.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.restore() }
            },
        ]
    }

    func unregister(_ controller: UIViewController) {
        roots.removeValue(forKey: ObjectIdentifier(controller))
    }

    private func snapshot() {
        stopSettling()
        saved = collectScrollViews().enumerated().map { index, scroll in
            let insets = scroll.adjustedContentInset
            return Saved(
                scroll: scroll,
                recorded: CGPoint(
                    x: scroll.contentOffset.x + insets.left,
                    y: scroll.contentOffset.y),
                atTop: abs(scroll.contentOffset.y + insets.top) < 0.5,
                atLeading: abs(scroll.contentOffset.x + insets.left) < 0.5,
                index: index)
        }
    }

    private func restore() {
        guard !saved.isEmpty else { return }
        _ = apply()
        // A scene can lay out more than once after
        // activation; keep protecting the saved
        // positions until those changes settle (Coda
        // :580-600, 0.3s), and longer while an entry
        // has not landed yet (batchPN: content still
        // reloading, or the hierarchy still being
        // rebuilt), up to the hard stop.
        settleUntil = CACurrentMediaTime() + 0.35
        hardUntil = CACurrentMediaTime() + 3
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        // Re-asserting an offset needs no frame rate;
        // the window can run 3s (batchPN).
        link.preferredFramesPerSecond = 10
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        let landed = apply()
        let now = CACurrentMediaTime()
        if saved.isEmpty || now >= hardUntil
            || (landed && now >= settleUntil) {
            stopSettling()
            saved = []
        }
    }

    private func stopSettling() {
        link?.invalidate()
        link = nil
    }

    /// Puts every saved offset back; true once each
    /// entry has landed (or been dropped), false
    /// while one still waits for its content or its
    /// recreated scroll view.
    private func apply() -> Bool {
        // Recreated hierarchy (batchPN): entries whose
        // scroll view died while away adopt the scroll
        // view now standing at their walk index, as
        // long as no live entry already owns it.
        let current = saved.contains { $0.scroll == nil }
            ? collectScrollViews() : []
        let owned = Set(saved.compactMap {
            $0.scroll.map(ObjectIdentifier.init)
        })
        var landed = true
        saved = saved.filter { entry in
            var entry = entry
            if entry.scroll == nil, current.indices.contains(entry.index) {
                let candidate = current[entry.index]
                if !owned.contains(ObjectIdentifier(candidate)) {
                    entry.scroll = candidate
                }
            }
            guard let scroll = entry.scroll, scroll.window != nil else {
                // Not in a window (a tab not showing) or
                // not recreated yet: keep it for the
                // settle window, drop it at the hard stop.
                landed = false
                return true
            }
            // The user's own scroll wins at once.
            guard !scroll.isTracking, !scroll.isDragging,
                  !scroll.isDecelerating else { return false }
            let insets = scroll.adjustedContentInset
            let desired = CGPoint(
                x: entry.atLeading
                    ? -insets.left
                    : max(entry.recorded.x, 0) - insets.left,
                y: entry.atTop ? -insets.top : entry.recorded.y)
            var target = desired
            let minX = -insets.left
            let maxX = max(minX, scroll.contentSize.width
                + insets.right - scroll.bounds.width)
            let minY = -insets.top
            let maxY = max(minY, scroll.contentSize.height
                + insets.bottom - scroll.bounds.height)
            target.x = min(max(target.x, minX), maxX)
            target.y = min(max(target.y, minY), maxY)
            // Moved far while away: on purpose (lyrics
            // following playback), leave it — unless it
            // sits exactly at the top/leading edge it
            // was not saved at, which is a reset, not a
            // move (batchPN: a rebuilt page starts at
            // the top, however deep it was saved).
            let resetX = !entry.atLeading
                && abs(scroll.contentOffset.x - minX) < 0.5
            let resetY = !entry.atTop
                && abs(scroll.contentOffset.y - minY) < 0.5
            guard abs(scroll.contentOffset.x - target.x) <= Self.driftLimit
                    || resetX,
                  abs(scroll.contentOffset.y - target.y) <= Self.driftLimit
                    || resetY
            else { return false }
            if scroll.contentOffset != target {
                UIView.performWithoutAnimation {
                    scroll.setContentOffset(target, animated: false)
                }
            }
            // Content not tall enough yet (still
            // reloading): the clamp kept the offset
            // short of the saved place; stay armed
            // until it can land or the hard stop.
            if target != desired { landed = false }
            return true
        }
        return landed
    }

    /// Every scroll view under the registered roots,
    /// including sheets/covers presented from anywhere
    /// in the subtree. Text views are not pages.
    private func collectScrollViews() -> [UIScrollView] {
        roots = roots.filter { $0.value.controller != nil }
        var queue: [UIView] = []
        var seenControllers: Set<ObjectIdentifier> = []
        for root in roots.values {
            guard let controller = root.controller,
                  seenControllers.insert(ObjectIdentifier(controller)).inserted
            else { continue }
            queue.append(controller.view)
        }
        var found: [UIScrollView] = []
        var seenScrolls: Set<ObjectIdentifier> = []
        while let view = queue.popLast() {
            if let scroll = view as? UIScrollView,
               !(scroll is UITextView), scroll.isScrollEnabled,
               scroll.bounds.width > 0, scroll.bounds.height > 0,
               seenScrolls.insert(ObjectIdentifier(scroll)).inserted {
                found.append(scroll)
            }
            // A sheet/cover presented from inside the
            // subtree is its own hierarchy; walk it too.
            if let controller = view.next as? UIViewController,
               let presented = controller.presentedViewController,
               !presented.isBeingDismissed,
               seenControllers.insert(ObjectIdentifier(presented)).inserted {
                queue.append(presented.view)
            }
            queue.append(contentsOf: view.subviews)
        }
        return found
    }
}
#endif
