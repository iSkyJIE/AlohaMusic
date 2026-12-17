import Foundation

// MARK: - Play Order (Yingxia `MusicSearchOrder`)
//
// The order sources are asked in for another song's audio, as
// the listener arranged it. Ported item by item from Yingxia
// 1.8.55 (08e759b15) `Sources/TVCore/MusicSearchOrder.swift`
// (:1-106), rewritten over Aloha's provider ids, which are
// plain strings (`MusicRoutes.Route.provider`):
//
// - each LX Music source is `lx:<id>`
//   (`LXMusicProvider.id`, LXMusicProvider.swift:27);
// - the 官方源 foreign plugin is `plugin:aloha-original`
//   (`AlohaForeignStreamProvider.id`,
//   AlohaPluginBrowse.swift:594) — one entry, never its six
//   channels split out (Jack 2026-12-14);
// - a platform plugin that also answers foreign songs is
//   `plugin:<provider>` (`AlohaPluginStreamProvider.id`,
//   AlohaPluginBrowse.swift:457);
// - a spider source marked music will be `spider:<mark id>`
//   (`MusicSpiderSite.providerID`); Aloha has no spider
//   runtime yet, so no such route exists today (stated gap,
//   see MusicSpiderSources.swift).
//
// Extensions (`ext:<id>`), servers and local music only play
// their own songs, so they are not listed and never saved
// here (Yingxia MusicSearchOrderView.swift:9); when routes
// are arranged their routes simply keep the place the merge
// gives an unplaced provider. Nothing saved means the
// recommended order, which in Aloha is the order
// `PlayerViewModel.resolver(for:)` already builds
// (LX, then extensions, then plugins) — arranging with an
// empty saved order returns the routes untouched.
public enum MusicPlayOrder {
    /// Yingxia MusicSearchOrder.swift:11-12: no dot in the
    /// key (dotted keys don't redraw on iOS 17 there); the
    /// same key name is kept here.
    public static let key = "musicSearchOrder"

    /// The saved provider order, empty when the listener
    /// never moved a row (Yingxia :14-16).
    public static func saved(_ defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    /// Whether a custom order is saved (Yingxia :17).
    public static func isCustom(_ defaults: UserDefaults = .standard) -> Bool {
        !saved(defaults).isEmpty
    }

    /// Save the whole order (Yingxia :18-20).
    public static func save(_ providers: [String], defaults: UserDefaults = .standard) {
        defaults.set(providers, forKey: key)
    }

    /// Back to the recommended order; the LX library keeps
    /// its own order (Yingxia :21-22).
    public static func reset(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    /// Each provider once, where it first comes in `routes`
    /// (Yingxia :24-29).
    public static func providers(in routes: MusicRoutes) -> [String] {
        providers(in: routes.order)
    }

    /// Each provider once, where it first comes in `order`.
    public static func providers(in order: [MusicRoutes.Route]) -> [String] {
        var seen: [String] = []
        for route in order where !seen.contains(route.provider) {
            seen.append(route.provider)
        }
        return seen
    }

    /// The listener's order over the providers there are now
    /// (Yingxia :31-52). A provider the listener never
    /// placed (an LX source imported later, a plugin
    /// installed later) keeps its recommended place: right
    /// after the provider it follows there, so a new source
    /// of a kind goes after the others of its kind — or at
    /// the front when it leads the recommended order. A
    /// saved block entry (`lx` / `spider`, from an order
    /// saved before each source was placed on its own)
    /// opens in place into that kind's providers.
    public static func merged(_ user: [String], recommended: [String]) -> [String] {
        let expanded = user.flatMap { provider -> [String] in
            if provider == "lx", !recommended.contains("lx") {
                return recommended.filter { $0.hasPrefix("lx:") }
            }
            if provider == "spider", !recommended.contains("spider") {
                return recommended.filter { $0.hasPrefix("spider:") }
            }
            return [provider]
        }
        var result: [String] = []
        for provider in expanded
        where recommended.contains(provider) && !result.contains(provider) {
            result.append(provider)
        }
        for (index, provider) in recommended.enumerated()
        where !result.contains(provider) {
            if let before = recommended[..<index].last(where: result.contains),
               let at = result.firstIndex(of: before) {
                result.insert(provider, at: at + 1)
            } else {
                result.insert(provider, at: 0)
            }
        }
        return result
    }

    /// The order after the rows at `offsets` move to
    /// `destination`, as `List.onMove` gives them
    /// (Yingxia :54-61). Out-of-range offsets are ignored.
    public static func moved(
        _ providers: [String], from offsets: IndexSet, to destination: Int
    ) -> [String] {
        var list = providers
        let moving = offsets.filter(list.indices.contains).map { list[$0] }
        for index in offsets.sorted(by: >) where list.indices.contains(index) {
            list.remove(at: index)
        }
        let at = min(list.count, max(0, destination - offsets.filter { $0 < destination }.count))
        list.insert(contentsOf: moving, at: at)
        return list
    }

    /// The LX Music sources' own order within `providers`,
    /// as bare source ids (Yingxia :63-64).
    public static func lxOrder(_ providers: [String]) -> [String] {
        providers.compactMap { provider in
            provider.hasPrefix("lx:") ? String(provider.dropFirst(3)) : nil
        }
    }

    /// The LX library's own order changed (Move to Top on a
    /// source's page): the saved order takes it, the LX
    /// sources trading the places they hold among the others
    /// (Yingxia :66-72). No saved order, nothing to follow.
    public static func followLX(_ ids: [String], defaults: UserDefaults = .standard) {
        let current = saved(defaults)
        guard !current.isEmpty else { return }
        save(reordered(current, subset: ids.map { "lx:" + $0 }), defaults: defaults)
    }

    /// The whole order after some of its providers were
    /// reordered among themselves: they take the places they
    /// held between the others, in their new order
    /// (Yingxia :74-80). Providers the order doesn't hold
    /// are ignored.
    public static func reordered(_ all: [String], subset: [String]) -> [String] {
        let members = Set(subset)
        var next = subset.filter(all.contains).makeIterator()
        return all.map { members.contains($0) ? (next.next() ?? $0) : $0 }
    }

    /// The routes in the listener's order of providers
    /// (Yingxia :83-96): a stable sort by provider, so each
    /// provider's catalogs keep their recommended order.
    /// `primaries` is recomputed the Yingxia way — as many
    /// providers lead side by side as the recommended first
    /// choices had. Aloha's resolver is built with
    /// `primaries: 0` today (CloudMusicSubscription
    /// `makeResolver`), so this only matters if that changes.
    public static func arranged(_ routes: MusicRoutes, user: [String]) -> MusicRoutes {
        guard !user.isEmpty else { return routes }
        let order = merged(user, recommended: providers(in: routes))
        let rank = Dictionary(
            order.enumerated().map { ($1, $0) },
            uniquingKeysWith: { first, _ in first })
        let sorted = routes.order.enumerated()
            .sorted {
                (rank[$0.element.provider] ?? .max, $0.offset)
                    < (rank[$1.element.provider] ?? .max, $1.offset)
            }
            .map(\.element)
        let leading = Set(order.prefix(
            Set(routes.order.prefix(routes.primaries).map(\.provider)).count))
        return MusicRoutes(
            order: sorted,
            primaries: sorted.prefix { leading.contains($0.provider) }.count)
    }

    /// `arranged` for a bare route list — the shape
    /// `PlayerViewModel.resolver(for:)` hands to
    /// `CloudMusicSubscription.makeResolver(extraOrder:)`.
    /// Integration point (parent): pass
    /// `MusicPlayOrder.arrangedOrder(lx.1 + ext.1 + plugin.1)`
    /// as `extraOrder`, and add
    /// `MusicPlayOrder.fingerprintComponent()` to the
    /// resolver fingerprint so a moved row rebuilds the
    /// cached resolver from the next song.
    public static func arrangedOrder(
        _ order: [MusicRoutes.Route],
        user: [String]? = nil,
        defaults: UserDefaults = .standard
    ) -> [MusicRoutes.Route] {
        arranged(
            MusicRoutes(order: order, primaries: 0),
            user: user ?? saved(defaults)).order
    }

    /// The saved order as one fingerprint component for the
    /// resolver cache (see `arrangedOrder`).
    public static func fingerprintComponent(
        _ defaults: UserDefaults = .standard
    ) -> String {
        saved(defaults).joined(separator: ",")
    }

    /// Whether a provider can be asked for another song's
    /// audio and so belongs in the Play Order list
    /// (Yingxia MusicSearchOrderView.swift:4-9): LX sources,
    /// spider sources marked music, and plugins. Extensions
    /// (`ext:`) only play their own songs and stay out;
    /// which plugins qualify is the caller's call (a plugin
    /// that only plays its own songs, e.g. YouTube, is left
    /// out by the page, not by this test).
    public static func isListable(_ provider: String) -> Bool {
        provider.hasPrefix("lx:")
            || provider.hasPrefix("spider:")
            || provider.hasPrefix("plugin:")
    }
}

extension MusicRoutes {
    /// The routes in the listener's Play Order
    /// (`MusicPlayOrder.arranged`, Yingxia
    /// MusicSearchOrder.swift:83-96).
    public func arranged(_ user: [String]) -> MusicRoutes {
        MusicPlayOrder.arranged(self, user: user)
    }
}
