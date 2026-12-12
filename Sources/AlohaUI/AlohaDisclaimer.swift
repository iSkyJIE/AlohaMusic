import SwiftUI

// MARK: - Disclaimer gate (Coda port, 1.0.141)
//
// Exact port of Coda (iSkyJIE/Coda 705ce5c)
// `Sources/Coda/Features/Pages/DisclaimerView.swift:1-131`
// (summary + 10 clauses + gate footer + decline alert) and the
// first-launch sheet gate of
// `Sources/Coda/Features/Pages/OnboardingView.swift:125-170`
// (`FirstLaunchOnboarding`: acceptedVersion persisted, sheet
// until the current version is accepted). Deviations, stated:
// - Name Coda -> Aloha only; clause bodies otherwise verbatim
//   (zh-Hans). Clause 7's GNU AGPL v3.0 sentence is kept as
//   written: Aloha's own LICENSE is AGPL v3 too, so the
//   sentence is true of Aloha unchanged.
// - `version` starts at 1 for Aloha (Coda is at 3) and the key
//   is `aloha.disclaimer.acceptedVersion`.
// - Declining does NOT quit: Coda's decline handler suspends
//   and exits iOS (`OnboardingView.swift:156-170`); a Gnoix
//   plugin must never exit its host, and the standalone app
//   keeps the same behaviour for one shared code path. Both
//   show Coda's decline alert （返回阅读） and stay on the gate;
//   the disclaimer stays unaccepted, so it returns next launch.
// - Coda's sign-in onboarding step is not ported here; login
//   lives in Settings (AlohaAccounts.swift).
// - `Theme.accent` -> the Aloha colour theme's accent, passed
//   in by the caller (settings theme rules: no system blue).
// - All copy goes through `L.string` (5 languages); the zh-Hans
//   strings are Coda's text verbatim.

/// Full disclaimer text. Bump `version` whenever the terms change in substance:
/// every user is asked to accept again on next launch.
/// (Coda `DisclaimerView.swift:3-6`.)
enum AlohaDisclaimer {
    static let version = 1
    static let acceptedVersionKey = "aloha.disclaimer.acceptedVersion"

    struct Clause: Identifiable {
        let id: Int
        let title: String
        let body: String
    }

    /// Coda `Disclaimer.summary` (`DisclaimerView.swift:14`),
    /// localized; zh-Hans verbatim with the name swapped.
    static var summary: String { L.string("disclaimer.summary") }

    /// Coda `Disclaimer.clauses` (`DisclaimerView.swift:16-37`),
    /// localized; zh-Hans verbatim with the name swapped. Keys
    /// are literals so check-project.py can verify all five
    /// strings files define them.
    static var clauses: [Clause] {
        [
            Clause(id: 1, title: L.string("disclaimer.clause1.title"),
                   body: L.string("disclaimer.clause1.body")),
            Clause(id: 2, title: L.string("disclaimer.clause2.title"),
                   body: L.string("disclaimer.clause2.body")),
            Clause(id: 3, title: L.string("disclaimer.clause3.title"),
                   body: L.string("disclaimer.clause3.body")),
            Clause(id: 4, title: L.string("disclaimer.clause4.title"),
                   body: L.string("disclaimer.clause4.body")),
            Clause(id: 5, title: L.string("disclaimer.clause5.title"),
                   body: L.string("disclaimer.clause5.body")),
            Clause(id: 6, title: L.string("disclaimer.clause6.title"),
                   body: L.string("disclaimer.clause6.body")),
            Clause(id: 7, title: L.string("disclaimer.clause7.title"),
                   body: L.string("disclaimer.clause7.body")),
            Clause(id: 8, title: L.string("disclaimer.clause8.title"),
                   body: L.string("disclaimer.clause8.body")),
            Clause(id: 9, title: L.string("disclaimer.clause9.title"),
                   body: L.string("disclaimer.clause9.body")),
            Clause(id: 10, title: L.string("disclaimer.clause10.title"),
                   body: L.string("disclaimer.clause10.body")),
        ]
    }
}

/// Disclaimer page. With `onAgree` it is the first-launch gate;
/// without it it is a read-only page with a close button.
/// (Coda `DisclaimerView`, `DisclaimerView.swift:40-131`.)
struct AlohaDisclaimerView: View {
    /// The Aloha colour theme's accent (Coda `Theme.accent`).
    let accent: Color
    var onAgree: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var showsDeclineNotice = false

    private var isGate: Bool { onAgree != nil }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "exclamationmark.shield")
                            .font(.system(size: 34, weight: .medium))
                            .foregroundStyle(accent)
                            .accessibilityHidden(true)
                        Text(L.string("disclaimer.title"))
                            .font(.system(size: 28, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(AlohaDisclaimer.summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(AlohaDisclaimer.clauses) { clause in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(clause.id). \(clause.title)")
                                .font(.headline)
                            Text(clause.body)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .interactiveDismissDisabled(isGate)
        // Coda `DisclaimerView.swift:96-100`: declining shows
        // this notice and returns to reading (no exit; see the
        // file header for the deviation).
        .alert(L.string("disclaimer.decline.title"), isPresented: $showsDeclineNotice) {
            Button(L.string("disclaimer.decline.back"), role: .cancel) {}
        } message: {
            Text(L.string("disclaimer.decline.message"))
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let onAgree {
            VStack(spacing: 10) {
                Button(action: onAgree) {
                    Text(L.string("disclaimer.agree"))
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                Button(L.string("disclaimer.decline")) {
                    showsDeclineNotice = true
                }
                .buttonStyle(.plain)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        } else {
            Button {
                dismiss()
            } label: {
                Text(L.string("disclaimer.close"))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            .tint(accent)
        }
    }
}

/// Presents the disclaimer gate until its current version is
/// accepted. Mounted on the app root (`App/AlohaApp.swift`) and
/// the plugin root (`AlohaModule.makeRootView`), so the first
/// open of either product asks. Adapted from Coda
/// `FirstLaunchOnboarding` (`OnboardingView.swift:125-154`):
/// the accepted version persists in UserDefaults and the sheet
/// is not interactively dismissible; agreeing records the
/// version and closes the sheet.
struct AlohaDisclaimerGate: ViewModifier {
    /// The Aloha colour theme's accent (Coda `Theme.accent`).
    let accent: Color
    @AppStorage(AlohaDisclaimer.acceptedVersionKey) private var acceptedDisclaimer = 0
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .task {
                if acceptedDisclaimer < AlohaDisclaimer.version {
                    isPresented = true
                }
            }
            .sheet(isPresented: $isPresented) {
                AlohaDisclaimerView(accent: accent, onAgree: {
                    acceptedDisclaimer = AlohaDisclaimer.version
                    isPresented = false
                })
            }
    }
}

extension View {
    /// The first-open disclaimer gate (see `AlohaDisclaimerGate`).
    func alohaDisclaimerGate(accent: Color) -> some View {
        modifier(AlohaDisclaimerGate(accent: accent))
    }
}
