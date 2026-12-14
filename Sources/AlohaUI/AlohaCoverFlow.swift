import QuartzCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// Cover Flow ported from Coda 0.1.6 (iSkyJIE/Coda), full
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
// 云盘 lands on 音乐库 (its cloud list is a library-local
// push), 收藏 lands on Aloha's favorites page. Ordinary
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
/// `.aloha` is the original strip (`PlayerStrip` — 48pt
/// capsule compact, `NowPlayingPanel` regular, only while
/// a track plays, system tab bar/sidebar stays up in both
/// orientations); `.coda` is Coda's set (portrait the
/// `IOSMiniPlayerBar` capsule above the tab bar, landscape
/// the `LandscapeChromeBar` in place of the tab bar/sidebar,
/// always up like Coda's window bar). Chosen in
/// 设置 › 外观 › 迷你条样式, persisted under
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
        case .library: "music.note.square.stack"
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
    private var handler: ((AlohaCoverFlowShortcut) -> Void)?

    func registerHandler(_ handler: ((AlohaCoverFlowShortcut) -> Void)? = nil) {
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
/// and the plugin's mini host. Read from the window
/// scene's interface orientation (bounds aspect while
/// the orientation is still unknown), never from a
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
@MainActor
final class AlohaLandscapeState: ObservableObject {
    static let shared = AlohaLandscapeState()
    @Published private(set) var isLandscape = false
    private var observers: [NSObjectProtocol] = []
    private var refreshToken = 0

    private init() {
        refresh()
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
    }

    /// Re-read the scene now. A visible surface calls
    /// this on geometry change (rotation/fold), so the
    /// state follows even if a notification is missed.
    func refresh() {
        #if os(iOS)
        guard let scene = UIApplication.shared.appWindowScene else { return }
        let landscape: Bool
        if scene.interfaceOrientation.isLandscape {
            landscape = true
        } else if scene.interfaceOrientation.isPortrait {
            landscape = false
        } else {
            let bounds = scene.coordinateSpace.bounds
            landscape = bounds.width > bounds.height && bounds.width > 0
        }
        if landscape != isLandscape { isLandscape = landscape }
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
        func run(forward: Bool, tab index: Int) {
            var waited = 0
            func check() {
                let tabShown = controller.selectedIndex == index
                    && controller.selectedViewController?.viewIfLoaded?.isDescendant(of: container) == true
                let pageSwapped = index != initialIndex
                    || AlohaPageSlide.navigationTop(in: controller.selectedViewController)
                        .map(ObjectIdentifier.init) != initialTop
                if (tabShown && pageSwapped) || waited > 60 { return start(forward: forward) }
                waited += 1
                DispatchQueue.main.async(execute: check)
            }
            check()
        }

        private func start(forward: Bool) {
            let width = container.bounds.width
            let side: CGFloat = forward ? 1 : -1
            CATransaction.begin()
            CATransaction.setCompletionBlock { [picture] in picture?.removeFromSuperview() }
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
/// Coda `NativeTabBarVisibility` (IOSMainWindow.swift:
/// 1639-1678, glass-sync half dropped — Aloha has no tab
/// accessory): hide/show the system tab bar through its
/// `UITabBarController`, so a turned phone's sidebar/tab
/// bar gives way to `AlohaLandscapeChromeBar`.
struct AlohaNativeTabBarVisibility: UIViewRepresentable {
    let hidesBar: Bool

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.hidesBar = hidesBar
        probe.apply()
    }

    final class Probe: UIView {
        var hidesBar = false {
            didSet { if hidesBar != oldValue { attempts = 0 } }
        }
        private var attempts = 0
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
            if window == nil { stopLink(); clearCache() }
            apply()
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
                let mode: UITabBarController.Mode = hidesBar ? .tabBar : .automatic
                if tabs.mode != mode { tabs.mode = mode }
                if tabs.sidebar.isHidden != hidesBar {
                    tabs.sidebar.isHidden = hidesBar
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
            // A safety net, not an animation driver: 30Hz
            // bounds a drift correction to one extra frame
            // or two without waking the main thread at
            // display rate (120Hz) for all of landscape.
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: 10, maximum: 30, preferred: 30)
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
    func alohaPhoneCoverFlow(title: String, items: [AlohaCoverFlowItem],
                             isLoading: Bool, settings: PluginSettings,
                             player: PlayerViewModel,
                             current: AlohaCoverFlowShortcut?,
                             showsBack: Bool = true,
                             allowsEmpty: Bool = false,
                             onPlay: @escaping (Int) -> Void,
                             onOpen: ((Int) -> Void)? = nil) -> some View {
        modifier(AlohaCoverFlowModifier(title: title, items: items,
                                        isLoading: isLoading, settings: settings,
                                        player: player, current: current,
                                        showsBack: showsBack, allowsEmpty: allowsEmpty,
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
        var showsBack: Bool
        var allowsEmpty: Bool
        var onPlay: (Int) -> Void
        var onOpen: ((Int) -> Void)?
        var onBack: () -> Void
    }

    /// Visible publishers, topmost last (a pushed detail
    /// over its list, the selected tab's page).
    @Published private(set) var stack: [Entry] = []
    var top: Entry? { stack.last }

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
/// only navigation).
struct AlohaCoverFlowRootOverlay: View {
    var expected: AlohaCoverFlowShortcut? = nil
    var gated = false
    /// Theme for the opaque cover drawn while a row
    /// page is expected but its publisher has not
    /// landed yet (below).
    var settings: PluginSettings? = nil
    @ObservedObject private var center = AlohaCoverFlowCenter.shared
    @ObservedObject private var orientation = AlohaLandscapeState.shared
    @Environment(\.alohaLandscapeChromeAtRoot) private var chromeAtRoot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // ONE layer moves. Coda keeps a single PhoneCoverFlow
    // view at the root and swaps its page inside it, the
    // leaving row held as a Core Animation picture while
    // the live row stays hidden (PhoneCoverFlow.swift:
    // 395-420 slide, IOSMainWindow.swift:1008-1026,
    // 1248-1256 insertion identity / removal push).
    // Aloha has no flip picture, so the single live
    // screen itself is the only moving layer: it slides
    // out over a static opaque theme backdrop, its
    // content swaps while it is fully out, and it slides
    // back in. Never two live rows, never a row over a
    // moving/fading page container, never a second
    // backdrop — those stacked layers are what ghosted
    // double titles, flashed white and duplicated the
    // cached page in Jack's video (2026-12-13, dev182).
    /// The row the single screen currently shows.
    @State private var displayed: AlohaCoverFlowCenter.Entry?
    /// Signed offset as a fraction of the width:
    /// 0 in place, ±1 fully out on that side.
    @State private var offset: CGFloat = 0
    /// Cancels a superseded turn (rapid capsule taps:
    /// the latest row wins, no queued animations).
    @State private var turn = 0
    /// A row target whose publisher has not landed yet:
    /// the displayed row holds (Coda derives its row
    /// synchronously from tab+path, so it never blanks
    /// between row pages, IOSMainWindow.swift:1008-1026).
    @State private var awaitingRow = false
    /// Owner a turn is already heading to, so the
    /// paired expected/owner changes of one switch
    /// do not restart the same turn twice.
    @State private var turningTo: UUID?
    /// The backdrop rides with the screen coming in /
    /// leaving over an ordinary page (one opaque piece
    /// covering/revealing it); between rows it stays
    /// static while the screen swaps behind it.
    @State private var backdropMoves = true

    private var entry: AlohaCoverFlowCenter.Entry? {
        guard orientation.isLandscape, let top = center.top,
              top.allowsEmpty || !top.items.isEmpty else { return nil }
        if gated {
            // 云盘 lands on 音乐库, whose row marks .library.
            let want = expected == .cloud ? .library : expected
            guard let want, top.current == want else { return nil }
        }
        return top
    }

    private var expectsRow: Bool {
        switch expected {
        case .library, .cloud, .recents, .collections: true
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

    private var slide: Animation {
        .timingCurve(0.32, 0.72, 0, 1, duration: 0.19)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if shown == nil, orientation.isLandscape,
                   entry != nil || (gated && expectsRow),
                   let settings {
                    // A row page （音乐库/最近播放） is the
                    // showing section but its publisher
                    // has not landed (tab just swapped,
                    // history still loading): cover the
                    // portrait page under us with the
                    // opaque theme canvas at once, so it
                    // never flashes before the row
                    // (Jack 2026-12-14). Coda derives its
                    // row synchronously from tab+path and
                    // hides the page under it
                    // (IOSMainWindow.swift:1008-1026,
                    // 1270-1283 hidesOld/hidesNew); this
                    // cover is that hidden page.
                    ThemeBackdrop(settings: settings)
                        .ignoresSafeArea()
                }
                if let shown {
                    // Static opaque floor: the strip the
                    // screen has not reached (or has left)
                    // is theme canvas, never the page
                    // under it. It does not move or fade.
                    ThemeBackdrop(settings: shown.settings)
                        .ignoresSafeArea()
                        .offset(x: backdropMoves ? offset * proxy.size.width : 0)
                    screen(shown)
                        .offset(x: offset * proxy.size.width)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(displayed != nil && offset == 0)
        .onAppear { sync() }
        .onChange(of: entry?.owner) { _, _ in sync() }
        .onChange(of: expected) { _, _ in sync() }
        .onChange(of: orientation.isLandscape) { _, _ in sync() }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            orientation.refresh()
        }
    }

    /// Drive the single screen to `entry`. Called on
    /// every fact that can change the target row; a new
    /// call supersedes any turn still running.
    private func sync() {
        turn += 1
        let token = turn
        // Portrait (or no row anywhere): cut, never
        // animate a row over the portrait page.
        guard orientation.isLandscape else {
            turningTo = nil
            displayed = nil
            offset = 0
            awaitingRow = false
            return
        }
        if let entry {
            if turningTo == entry.owner, displayed?.owner != entry.owner { return }
            turningTo = entry.owner
            awaitingRow = false
            if displayed?.owner == entry.owner {
                if offset != 0 { settle(token) }
                return
            }
            if displayed == nil || reduceMotion {
                // Direct row screen, no slide-in: the
                // tab underneath has already swapped
                // to this section's portrait page, so
                // sliding in over it (backdrop riding
                // along) uncovered that portrait page
                // for the whole slide — the flash Jack
                // reported on 音乐库/最近播放
                // (2026-12-14). Coda's row is the root
                // layer itself with the page under it
                // hidden (IOSMainWindow.swift:
                // 1008-1026, 1270-1283); here the row
                // simply is there, backdrop static.
                displayed = entry
                backdropMoves = false
                offset = 0
            } else {
                // Row to row: out, swap while fully out
                // behind the static backdrop, back in
                // from the other side. One screen, one
                // motion at a time.
                let side: CGFloat = AlohaPageSlideDirection.forward ? 1 : -1
                backdropMoves = false
                withAnimation(slide) { offset = -side }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard token == turn else { return }
                    // Latest target wins if it moved on.
                    displayed = self.entry ?? entry
                    offset = side
                    settle(token)
                }
            }
            return
        }
        // No row for the showing page.
        if gated, expectsRow, displayed != nil {
            // No hold timer (Coda derives its row
            // synchronously, IOSMainWindow.swift:
            // 1008-1026; the 0.8s hold stalled every
            // switch to an empty/unpublished row,
            // Jack 2026-12-13): slide out at once.
            // If the publisher lands mid-out, sync()
            // swaps the new row in from the other
            // side; if it never lands, leave()
            // finishes and the ordinary page shows.
            awaitingRow = true
            turningTo = nil
            leave(token)
            return
        }
        turningTo = nil
        awaitingRow = false
        leave(token)
    }

    private func settle(_ token: Int) {
        Task { @MainActor in
            // Let the out/in-place state land first.
            await Task.yield()
            guard token == turn else { return }
            withAnimation(slide) { offset = 0 }
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard token == turn else { return }
            backdropMoves = true
        }
    }

    /// Out over the ordinary page now showing (already
    /// swapped in still, underneath), then gone.
    private func leave(_ token: Int) {
        guard displayed != nil else { offset = 0; return }
        guard !reduceMotion else {
            displayed = nil
            offset = 0
            return
        }
        let side: CGFloat = AlohaPageSlideDirection.leavingForward ? -1 : 1
        backdropMoves = true
        withAnimation(slide) { offset = side }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard token == turn, entry == nil else { return }
            displayed = nil
            offset = 0
        }
    }

    @ViewBuilder
    private func screen(_ entry: AlohaCoverFlowCenter.Entry) -> some View {
        AlohaCoverFlowScreen(
            title: entry.title, items: entry.items, rowID: entry.owner,
            isLoading: entry.isLoading, settings: entry.settings,
            player: entry.player, current: entry.current,
            showsBack: entry.showsBack, allowsEmpty: entry.allowsEmpty,
            drawsChromeBar: !chromeAtRoot,
            onPlay: entry.onPlay,
            onOpen: { index in
                // Into a detail row: pushed forward
                // (Coda `go(to:forward: true)`,
                // PhoneCoverFlow.swift:555-556).
                AlohaPageSlideDirection.set(true)
                if let onOpen = entry.onOpen { onOpen(index) }
                else { entry.onPlay(index) }
            },
            onBack: {
                AlohaPageSlideDirection.set(false)
                entry.onBack()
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
    let showsBack: Bool
    let allowsEmpty: Bool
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
            showsBack: showsBack, allowsEmpty: allowsEmpty,
            onPlay: onPlay, onOpen: onOpen,
            onBack: { dismiss() })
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
                AlohaCoverFlowCenter.shared.activate(entry)
            }
            .onDisappear { AlohaCoverFlowCenter.shared.deactivate(owner) }
            .onChange(of: items) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: isLoading) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
            .onChange(of: title) { _, _ in AlohaCoverFlowCenter.shared.update(entry) }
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
    let showsBack: Bool
    let allowsEmpty: Bool
    /// The app root draws the chrome bar above this row
    /// (IOSMainWindow.swift:1028-1042); only a root
    /// without one (the plugin, classic mini-bar set)
    /// has the row draw its own.
    var drawsChromeBar = true
    let onPlay: (Int) -> Void
    let onOpen: (Int) -> Void
    let onBack: () -> Void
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
    /// Aloha's capsule is 48 + 8 bottom padding
    /// (`PlayerBar`), and only while a track plays.
    private var bottomInset: CGFloat {
        miniBarStyle == .coda ? 52 + 12
            : (player.currentTrack != nil ? 48 + 8 : 0)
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

    var body: some View {
        GeometryReader { proxy in
            // LandscapeChromeBar.sideInset (GlassTabBar.swift:
            // 416-426): 52 only with a bottom safe area
            // (home indicator), else 16. No leading check.
            let sideInset = AlohaLandscapeChromeBar.sideInset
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
                                       onPlay: onPlay, onOpen: onOpen)
                }
                titleBar(sideInset: sideInset)
                if showsBack {
                    backButton(sideInset: sideInset)
                }
                if miniBarStyle == .coda, drawsChromeBar {
                    // The bar pads itself (sideInset +
                    // bottomInset, GlassTabBar.swift:
                    // 524-526); no padding here.
                    AlohaLandscapeChromeBar(player: player, accent: settings.themeAccent,
                                            current: current, onSelect: onShortcut)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                } else if player.currentTrack != nil {
                    // Aloha's original capsule, as on ordinary
                    // pages; no shortcut capsules — the back
                    // button above is the way out, as before
                    // the chrome bar existed.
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
    /// chevron 18 semibold, leading sideInset, top 6.
    private func backButton(sideInset: CGFloat) -> some View {
        Button(action: onBack) {
            Image(systemName: "chevron.backward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .glassSurface(.regular.interactive(), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("coda.back"))
        .padding(.leading, sideInset)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// PhoneCoverFlow.swift:512-543 emptyState.
    @ViewBuilder
    private var emptyState: some View {
        if isLoading {
            ProgressView().controlSize(.large).tint(.primary)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(.secondary)
                Text(L.string("coda.noSongs"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, bottomInset)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Coda `LandscapeChromeBar` (Wow-CaiCai/Coda 0.1.7
/// GlassTabBar.swift:411-548): height 52 (:412),
/// bottomInset 12 (:413), spacing 10 (:427),
/// shortcutShare 0.58 (:429), cell width :435-442
/// (46...68), centre `IOSMiniPlayerBar`
/// legacyOverlay (:494) — always that form in phone
/// landscape, no narrow-width variant. The bar pads
/// itself: horizontal `sideInset` (:416-426, 52 only
/// when the key window's bottom safe area is non-zero,
/// else 16), bottom `bottomInset` (:524-526).
/// Call sites must not add their own horizontal/bottom
/// padding: Aloha's invented leading-safe-area check
/// forced 52 on Duo outer landscape (bottom safe area
/// 0 there), eating 72pt of bar width and clipping
/// the centre title to a sliver (Jack 2026-12-14).
struct AlohaLandscapeChromeBar: View {
    let player: PlayerViewModel
    let accent: Color
    let current: AlohaCoverFlowShortcut?
    let onSelect: (AlohaCoverFlowShortcut) -> Void

    @State private var chosen: AlohaCoverFlowShortcut?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: AlohaCoverFlowShortcut? { chosen ?? current }

    /// GlassTabBar.swift:416-426 verbatim: clears the
    /// notch/rounded corners only when there is a home
    /// indicator (bottom safe area); a square screen
    /// needs only an ordinary margin.
    @MainActor static var sideInset: CGFloat {
        #if os(iOS)
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        return (window?.safeAreaInsets.bottom ?? 0) > 0 ? 52 : 16
        #else
        return 52
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            let cell = Self.cellWidth(forBarWidth: proxy.size.width)
            // No shared glass container: each capsule
            // keeps its own glass, a shared container
            // would take it from the player, the Now
            // Playing zoom source (GlassTabBar.swift:
            // 480-482).
            HStack(spacing: 10) {
                capsule(AlohaCoverFlowShortcut.leading, cell: cell)
                AlohaCoverFlowMiniPlayer(player: player,
                                         presentation: .legacyOverlay)
                    .frame(maxWidth: .infinity)
                capsule(AlohaCoverFlowShortcut.trailing, cell: cell)
            }
            .frame(width: proxy.size.width, height: 52)
        }
        .frame(height: 52)
        .padding(.horizontal, Self.sideInset)
        .padding(.bottom, 12)
        .onChange(of: current) { _ in chosen = nil }
    }

    /// GlassTabBar.swift:435-442 (non-adaptive):
    /// available = width - spacing*2, insets =
    /// innerInset*4, share 0.58, cell clamped 46...68.
    private static func cellWidth(forBarWidth width: CGFloat) -> CGFloat {
        let available = width - 10 * 2
        let insets: CGFloat = 4 * 4
        let cell = (available * 0.58 - insets) / 7
        return min(max(cell.rounded(), 46), 68)
    }

    private func capsule(_ items: [AlohaCoverFlowShortcut], cell: CGFloat) -> some View {
        AlohaChromeCapsule(items: items, cell: cell, shown: shown,
                           accent: accent, onChoose: choose)
    }

    /// GlassTabBar.swift:539-547: mark at once, act a turn
    /// later, hand back after 0.8s if nothing opened.
    private func choose(_ item: AlohaCoverFlowShortcut) {
        // Coda GlassTabBar.swift:110: the tap itself runs
        // inside withAnimation(settle); a bare state set
        // plus .animation(value:) teleported the pill
        // (Jack: 点击时的动效全没), because the page
        // switch that follows commits in a still
        // transaction and swallows the implicit one.
        withAnimation(reduceMotion ? .easeOut(duration: 0.15)
                      : .spring(response: 0.35, dampingFraction: 0.82)) {
            chosen = item
        }
        DispatchQueue.main.async { onSelect(item) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if chosen == item { chosen = nil }
        }
    }
}

/// One landscape shortcut capsule with Coda's sliding
/// selection pill. Coda's landscape capsule runs the
/// LiquidGlassTabBarEngine (GlassTabBar.swift:551-684,
/// LiquidGlassTabBarMotion.swift:49-66,304-382): the
/// pill is one lens that slides/tracks the finger and
/// commits on touch-up, never a per-item background
/// that teleports (Aloha's old capsule, Jack dev196:
/// 横屏迷你栏连动效都没有对上). The SwiftUI form is
/// Coda's own GlassTabBar pill (GlassTabBar.swift:
/// 74-152): one TabSelectionPill (:200-208, white 0.10
/// dark / black 0.075 light) positioned under the
/// selected cell, settle spring response 0.35 /
/// damping 0.82 (:89, reduce-motion easeOut 0.15),
/// drag past 8pt lifts the pill to the finger clamped
/// to the end cells (:136-152). Landscape commits on
/// release (TouchSurface touchesEnded -> onCommitIndex,
/// LiquidGlassTabBarMotion.swift:368-377), so a drag
/// only moves the pill; the page switches on lift.
/// Gap, stated: the engine's Metal magnifier lens,
/// velocity squash/stretch and icon refraction
/// (LiquidGlassTabBarMotion.swift:49-66) are not
/// ported; the pill slide/drag/settle is.
private struct AlohaChromeCapsule: View {
    let items: [AlohaCoverFlowShortcut]
    let cell: CGFloat
    let shown: AlohaCoverFlowShortcut?
    let accent: Color
    let onChoose: (AlohaCoverFlowShortcut) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Finger x in content space while dragging the
    /// pill; nil at rest (GlassTabBar.swift:84-86).
    @State private var dragX: CGFloat?
    @State private var isDragging = false
    /// Cell under the finger from touch-down, before
    /// any drag: Coda's landscape engine lifts the pill
    /// to the finger on touch (LiquidGlassTabBarMotion
    /// TouchSurface), so a tap reads as motion at once;
    /// a plain Button only fired on release and the
    /// pill sat still until then (Jack: 点击动效没了).
    @State private var pressedIndex: Int?

    private var settle: Animation {
        reduceMotion ? .easeOut(duration: 0.15)
            : .spring(response: 0.35, dampingFraction: 0.82)
    }
    private var shownIndex: Int? {
        shown.flatMap { items.firstIndex(of: $0) }
    }
    /// While dragging, the cell under the finger reads
    /// selected (engine live highlight); at rest, shown.
    private var highlightedIndex: Int? {
        if isDragging, let dragX {
            return index(for: dragX)
        }
        return pressedIndex ?? shownIndex
    }

    var body: some View {
        let icon = min(max((cell * 0.37).rounded(), 19), 23)
        let width = cell * CGFloat(items.count)
        ZStack(alignment: .leading) {
            // Always in the tree and moved by offset:
            // a conditional pill inserted at the target
            // cell (cross-capsule tap) has nothing to
            // slide from, and .position does not
            // interpolate under withAnimation the way
            // offset does. Hidden by opacity when the
            // selection lives in the other capsule.
            Capsule(style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.10)
                      : Color.black.opacity(0.075))
                .frame(width: cell, height: 52 - 8)
                .offset(x: (pillCentre(width: width) ?? cell / 2) - cell / 2)
                .opacity(pillCentre(width: width) == nil ? 0 : 1)
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element) { index, item in
                    Button { onChoose(item) } label: {
                        Image(systemName: item.icon)
                            .font(.system(size: item == .library ? icon + 3 : icon,
                                          weight: .semibold))
                            .symbolVariant(.fill)
                            .foregroundStyle(index == highlightedIndex
                                             ? accent
                                             : Color.primary.opacity(0.8))
                            .frame(width: cell, height: 52 - 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(index == shownIndex ? .isSelected : [])
                }
            }
        }
        .frame(width: width, height: 52 - 8)
        .contentShape(Rectangle())
        .simultaneousGesture(dragGesture(width: width))
        // No implicit .animation(value:) here: tap and
        // drag-end animate explicitly withAnimation
        // (GlassTabBar.swift:110,156), drag tracking
        // stays 1:1 with the finger.
        .padding(4)
        .glassSurface(.regular, in: Capsule())
    }

    private func pillCentre(width: CGFloat) -> CGFloat? {
        if isDragging, let dragX {
            return min(max(dragX, cell / 2), width - cell / 2)
        }
        guard let index = pressedIndex ?? shownIndex else { return nil }
        return cell * (CGFloat(index) + 0.5)
    }

    private func index(for x: CGFloat) -> Int {
        min(max(Int(x / cell), 0), items.count - 1)
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        // minimumDistance 0 so touch-down itself lifts
        // the pill to the pressed cell (above); the
        // Button still commits a plain tap on release.
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !items.isEmpty else { return }
                if !isDragging {
                    // Press, not yet a drag: pill slides
                    // to the finger's cell at once.
                    if abs(value.translation.width) < 8,
                       abs(value.translation.height) < 8 {
                        let pressed = index(for: value.location.x)
                        if pressedIndex != pressed {
                            withAnimation(settle) { pressedIndex = pressed }
                        }
                        return
                    }
                    // Clear horizontal intent before lifting
                    // the pill into a drag, so a tap slides
                    // instead of teleporting
                    // (GlassTabBar.swift:139-145). A mostly
                    // vertical move is not ours: drop the
                    // press highlight and stay out.
                    guard abs(value.translation.width)
                            > abs(value.translation.height) else {
                        if pressedIndex != nil {
                            withAnimation(settle) { pressedIndex = nil }
                        }
                        return
                    }
                }
                isDragging = true
                dragX = value.location.x
            }
            .onEnded { value in
                let wasDragging = isDragging
                if wasDragging, !items.isEmpty {
                    // Commit on release (TouchSurface
                    // touchesEnded); the pill then settles
                    // from the finger to the chosen cell.
                    onChoose(items[index(for: value.location.x)])
                }
                withAnimation(settle) {
                    dragX = nil
                    isDragging = false
                }
                // Clear the press a turn later: the
                // Button's own action (plain tap) lands
                // in this same turn and marks the cell
                // chosen, so clearing now could slide
                // the pill back to the old cell for a
                // frame before it slides out again.
                DispatchQueue.main.async {
                    withAnimation(settle) { pressedIndex = nil }
                }
            }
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
/// IOSMainWindow.swift:1152-1168 legacyBottomBar).
private struct AlohaMiniGlass: ViewModifier {
    let draws: Bool
    func body(content: Content) -> some View {
        if draws { content.glassSurface(.regular.interactive(), in: Capsule()) }
        else { content }
    }
}

struct AlohaCoverFlowMiniPlayer: View {
    /// Coda IOSMiniPlayerBar.Presentation (GlassTabBar.swift:227-237):
    /// legacyOverlay draws own glass; bottom/inline accessory are
    /// system-owned surfaces (no glass), inline is compact.
    enum Presentation { case legacyOverlay, bottomAccessory, inlineAccessory, compactOverlay
        var isInline: Bool { self == .inlineAccessory || self == .compactOverlay }
        var drawsBackground: Bool { self == .legacyOverlay || self == .compactOverlay }
    }
    let player: PlayerViewModel
    var presentation: Presentation = .legacyOverlay

    var body: some View {
        HStack(spacing: presentation.isInline ? 8 : 10) {
            Button { player.openNowPlaying() } label: { trackSummary }
                .buttonStyle(.plain)
                .disabled(player.currentTrack == nil)
                .accessibilityLabel(player.currentTrack.map {
                    "\($0.title)，\($0.displayArtist ?? "")"
                } ?? L.string("player.openNowPlaying"))
            if !presentation.isInline {
                transport("backward.fill", label: L.string("player.previous"),
                          disabled: player.queue?.hasPrevious != true) {
                    player.previousTrack()
                }
            }
            Group {
                if player.isResolving, !player.isPlaying {
                    ProgressView().tint(.primary)
                        .frame(width: 36, height: 36)
                } else {
                    transport(player.isPlaying ? "pause.fill" : "play.fill",
                              label: L.string(player.isPlaying ? "player.pause" : "player.play"),
                              disabled: player.currentTrack == nil) {
                        player.togglePlayPause()
                    }
                }
            }
            if !presentation.isInline {
                transport("forward.fill", label: L.string("player.next"),
                          disabled: player.queue?.hasNext != true) {
                    player.nextTrack()
                }
            }
        }
        .padding(.horizontal, presentation.isInline ? 8 : 12)
        .padding(.vertical, presentation.isInline ? 3 : 6)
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
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !presentation.isInline {
                    Text(player.currentTrack?.displayArtist ?? "Aloha")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func transport(_ icon: String, label: String, disabled: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(disabled ? 0.35 : 1))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}

struct AlohaCoverFlowView: View {
    let items: [AlohaCoverFlowItem]
    /// Which row this is: the single screen swaps rows
    /// while fully out, so focus resets then, unseen —
    /// never a spring across the new row's covers.
    var rowID: UUID? = nil
    var bottomInset: CGFloat = 0
    /// Theme-canvas floor colour (see AlohaCoverFlowScreen).
    let floor: Color
    let onPlay: (Int) -> Void
    let onOpen: (Int) -> Void

    @State private var position: CGFloat = 0
    @State private var dragOrigin: CGFloat?
    @GestureState private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    #if os(iOS)
    @State private var feedback = UISelectionFeedbackGenerator()
    @State private var lastTickIndex = 0
    @State private var lastTick: CFTimeInterval = 0
    #endif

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
                                    geometry: geometry,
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
        .onChange(of: isTouching) { touching in
            guard !touching, dragOrigin != nil else { return }
            DispatchQueue.main.async {
                guard dragOrigin != nil else { return }
                dragOrigin = nil
                settle(velocity: 0)
            }
        }
        .onChange(of: items) { _ in
            position = min(lastIndex, max(0, position.rounded()))
        }
        .onChange(of: rowID) { _, _ in
            dragOrigin = nil
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { position = 0 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in
            move(to: position.rounded() + (direction == .increment ? 1 : -1))
        }
    }

    private var caption: some View {
        AlohaCoverFlowCaption(position: position, items: items, floor: floor)
            .accessibilityElement(children: .combine)
    }

    private func tap(_ index: Int) {
        guard items.indices.contains(index) else { return }
        if abs(position - CGFloat(index)) < 0.5 { onOpen(index) }
        else { move(to: CGFloat(index)) }
    }

    private func drag(_ geometry: AlohaCoverFlowGeometry) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                let origin = dragOrigin ?? position
                if dragOrigin == nil {
                    #if os(iOS)
                    feedback.prepare()
                    #endif
                }
                dragOrigin = origin
                follow(origin - value.translation.width / geometry.dragStep)
            }
            .onEnded { value in
                dragOrigin = nil
                settle(velocity: -(value.predictedEndTranslation.width
                    - value.translation.width) / geometry.dragStep / 0.25)
            }
    }

    private func follow(_ next: CGFloat) {
        let bounded = min(lastIndex, max(0, next))
        let target = bounded + (next - bounded) * 0.25
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { position = target }
        tick(target)
    }

    private func settle(velocity: CGFloat) {
        move(to: (position + velocity * 0.22).rounded(), velocity: velocity)
    }

    private func move(to target: CGFloat, velocity: CGFloat = 0) {
        let target = min(lastIndex, max(0, target))
        let from = position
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

    private func tick(_ position: CGFloat) {
        #if os(iOS)
        guard items.count > 0, abs(position - CGFloat(lastTickIndex)) > 0.55 else { return }
        let next = min(items.count - 1, max(0, Int(position.rounded())))
        guard next != lastTickIndex else { return }
        lastTickIndex = next
        let now = CACurrentMediaTime()
        guard now - lastTick > 0.035 else { return }
        lastTick = now
        feedback.selectionChanged()
        feedback.prepare()
        #endif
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
    let dimsTowardWhite: Bool
    let onPlay: (Int) -> Void
    let onTap: (Int) -> Void

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(entries, id: \.item.id) { entry in
                let distance = CGFloat(entry.index) - position
                AlohaCoverFlowCover(item: entry.item, side: geometry.side)
                    .equatable()
                    .overlay { dimmingOverlay(distance) }
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(entry.index) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(entry.item.title), \(entry.item.subtitle)"))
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
                Text(item.title).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(item.subtitle).font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .shadow(color: floor.opacity(0.8), radius: 4)
        }
    }
}

/// CoverFlowCover (CoverFlowView.swift:387-476): face +
/// reflection, placeholder primary 0.14 with a primary
/// 0.25 note (scheme ink). Coda stands the reflection on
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

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.side == rhs.side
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
            Color.primary.opacity(0.14)
            Image(systemName: "music.note")
                .font(.system(size: side * 0.2, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.25))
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
