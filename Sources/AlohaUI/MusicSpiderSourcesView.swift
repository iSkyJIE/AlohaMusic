import SwiftUI

// MARK: - Spider music sources page (Yingxia
// `MusicSpiderSourcesSection`)
//
// 来源与账号 › 音乐 › 爬虫音乐源: the subscription's
// sources marked music, and the ones named like music
// suggested (Yingxia 1.8.55 `App/MusicSourcePages.swift:
// 81-169`). Aloha retains one subscription document — the
// official source the listener added — so its `sites` are
// the list (CloudMusicSubscription.spiderSites); no added
// address, or a channels-only document, means the empty
// state. Nothing is bundled or marked by default.
//
// A marked type 1 / type 4 source really searches, charts
// and plays (`MusicSpiderRuntime.swift`); a type 3 source
// needs a script/JAR engine Aloha does not embed yet, and
// the note says so. The marked rows keep Yingxia's
// Search / Charts / Plays Songs tags for what the source is.
//
// Two sections only, as Yingxia: the marked group (or the
// empty-state card when nothing is marked, even while
// suggestions follow) and Suggested. Gap: sites whose
// names do not say music (a CatPaw bundle named by host)
// are marked in Yingxia by long-press 用作 on its 点播源
// page; Aloha has no 点播源 page (Yingxia's music kind has
// no such row), so those sites have no marking entry here
// and only music-named sites can be added, from Suggested.

/// The spider sources sections (Yingxia
/// `MusicSpiderSourcesSection`, MusicSourcePages.swift:
/// 83-169). The destination in SettingsView supplies the
/// Form, glass page and title.
struct AlohaSpiderSourcesSection: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    @ObservedObject var subscription: CloudMusicSubscription
    /// Bumps when a mark changes, so the rows re-split
    /// (Yingxia `store.sourceKindsRevision`, :91).
    @State private var marksRevision = 0

    private var accent: Color { settingsStore.settings.themeAccent }

    private var rows: MusicSpiderRows {
        _ = marksRevision
        return MusicSpiderRows(
            sites: subscription.spiderSites,
            origin: subscription.spiderOrigin,
            marks: MusicSpiderMarks.all())
    }

    var body: some View {
        let rows = rows
        Group {
            if rows.marked.isEmpty {
                // Yingxia :93-103: the empty-state card stands
                // whenever nothing is marked, suggestions or
                // not (Jack's Yingxia screenshot 2026-12-18).
                Section {
                    AlohaMusicSourceEmptyState(
                        artwork: "k-playlist-indigo",
                        tint: .indigo,
                        title: L.string("sources.spiders.emptyTitle"),
                        message: L.string("sources.spiders.note"))
                }
                .settingsGlassRows(store: settingsStore)
            } else {
                // Yingxia :104-108: the note rides under the
                // marked group only when nothing is suggested.
                Section {
                    ForEach(rows.marked) { row in markedRow(row) }
                } header: {
                    Text(L.string("sources.spiders.sectionTitle"))
                } footer: {
                    if rows.suggested.isEmpty {
                        Text(L.string("sources.spiders.note"))
                    }
                }
                .settingsGlassRows(store: settingsStore)
            }
            if !rows.suggested.isEmpty {
                // Yingxia :109-113.
                Section {
                    ForEach(rows.suggested) { row in suggestedRow(row) }
                } header: {
                    Text(L.string("sources.spiders.suggested"))
                } footer: {
                    Text(L.string("sources.spiders.suggestedFooter"))
                }
                .settingsGlassRows(store: settingsStore)
            }
        }
        .task { await subscription.loadPluginChannels() }
    }

    private func setKind(_ kind: MusicSpiderKind, for row: MusicSpiderRows.Row) {
        MusicSpiderMarks.set(kind, for: row.id)
        subscription.refreshSpiderRegistry()
        marksRevision += 1
    }

    /// Yingxia's 44pt monogram tile
    /// (`MusicSourceMetrics.tile`, :173-179;
    /// `MonogramIcon`, App/SitesView.swift:1436).
    private func monogram(_ name: String) -> some View {
        AlohaMonogramIcon(
            seed: name, label: AlohaSourceLabel(name), size: 44,
            indigo: settingsStore.settings.themeIndigo,
            amber: settingsStore.settings.themeAmber)
    }

    /// A marked source (Yingxia :116-149): tile, name, the
    /// Search / Charts / Plays Songs tags, and the menu —
    /// Use Even If Lossy, Use As Video Source, Remove from
    /// Music — plus the swipe Remove.
    @ViewBuilder
    private func markedRow(_ row: MusicSpiderRows.Row) -> some View {
        HStack(spacing: 12) {
            monogram(row.site.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.site.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                AlohaMusicSourceTags(
                    tags: [L.string("plugin.cap.search"),
                           L.string("plugin.cap.charts"),
                           L.string("sources.spiders.tag.playsSongs")],
                    tint: accent)
            }
            Spacer(minLength: 8)
            Menu {
                // 即使有损也优先: the per-source lossy-first
                // mark, keyed by the provider id the resolver
                // answers under (`MusicSpiderSource.providerID`).
                let providerID = row.site.providerID(origin: row.origin)
                let lossyFirst = settingsStore.settings
                    .lossyFirstProviders.contains(providerID)
                Button {
                    settingsStore.setLossyFirst(providerID, on: !lossyFirst)
                } label: {
                    Label(L.string("sources.lossyFirst.title"),
                          menuIcon: lossyFirst ? "checkmark" : "pin")
                }
                Button { setKind(.video, for: row) } label: {
                    Label(L.string("sources.spiders.useAsVideo"), menuIcon: "film")
                }
                Button(role: .destructive) { setKind(.automatic, for: row) } label: {
                    Label(L.string("sources.spiders.removeFromMusic"),
                          menuIcon: "minus.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L.string("player.more"))
        }
        .padding(.vertical, 4)
        .swipeActions {
            Button(role: .destructive) { setKind(.automatic, for: row) } label: {
                Label(L.string("plugin.sources.remove"), systemImage: "minus.circle")
            }
        }
        .accessibilityIdentifier("music.spiders." + row.site.key)
    }

    /// A suggested source (Yingxia :151-168): tile, name,
    /// and the Add capsule that marks it music.
    @ViewBuilder
    private func suggestedRow(_ row: MusicSpiderRows.Row) -> some View {
        HStack(spacing: 12) {
            monogram(row.site.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.site.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !MusicSpiderRuntime.of(row.site).isRunnable {
                    AlohaMusicSourceTags(
                        tags: [L.string("sources.spiders.tag.unsupported")],
                        tint: .secondary)
                }
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(.smooth) { setKind(.music, for: row) }
            } label: {
                Text(L.string("lx.add"))
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .accessibilityIdentifier("music.spiders.add." + row.site.key)
        }
        .padding(.vertical, 2)
    }
}

/// A source's abilities as small tinted capsules on one
/// line (Yingxia `MusicSourceTags`,
/// MusicSourcePages.swift:181-195).
struct AlohaMusicSourceTags: View {
    let tags: [String]
    var tint: Color

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tags.prefix(4), id: \.self) { tag in
                Text(tag)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(tint.opacity(0.14), in: Capsule())
            }
            if tags.count > 4 {
                Text("+\(tags.count - 4)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A page with nothing on it yet: its artwork, what it is
/// for (Yingxia `MusicSourceEmptyState`,
/// MusicSourcePages.swift:197-224; hero 72pt,
/// `MusicSourceMetrics.hero` :173-179). No action button:
/// neither Aloha page that uses this has an add of its own
/// (spiders arrive with the added subscription; the Play
/// Order fills as sources are added elsewhere).
struct AlohaMusicSourceEmptyState: View {
    let artwork: String
    let tint: Color
    let title: String
    let message: String
    var action: (title: String, run: () -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            GlyphTile(symbol: artwork, tint: tint, size: 72)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                Button(action: action.run) {
                    Label(action.title, systemImage: "plus")
                        .font(.body.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(tint)
                .padding(.top, 4)
                .accessibilityIdentifier("music.sources.emptyAdd")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18).padding(.horizontal, 8)
        // Whole empty-state card tappable incl. blank
        // (Jack 2026-12-17), same action as the capsule.
        .contentShape(Rectangle())
        .onTapGesture { action?.run() }
    }
}
