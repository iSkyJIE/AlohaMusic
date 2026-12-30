import CoreImage.CIFilterBuiltins
import Photos
import SwiftUI
import WebKit

// MARK: - Cloud drives section (Yingxia 点播源页「网盘」段)
//
// Yingxia's Sources page section order is subscriptions, cloud
// drives, local files, accounts, live, music, manga, novels,
// manage (App/SourcesLibraryView.swift:169-179). Aloha's 来源与账号
// page is that page ported, with accounts then music today, so
// this section sits BEFORE accounts (parent wiring in
// SettingsView, not here): `AlohaDriveSection` is the drive
// section exactly where Yingxia puts it, second after
// subscriptions.
//
// The section itself is Yingxia `driveSection`
// (SourcesLibraryView.swift:471-544): title + connected count,
// the tile grid (LibraryMetrics.tileColumns: adaptive minimum
// 160, grid spacing 12; tile icon 34 — SourcesLibraryView.swift:
// 1078-1092), one tile per drive in CloudProvider order
// (App/CloudDriveView.swift:422), signed-in tiles open files,
// signed-out tiles sign in, long-press offers Sign In Again /
// Sign Out (or Sign In), then AList server tiles, the Add
// Server tile, and the Hide Signed-Out Drives switch
// (always shown, Jack 2026-12-18; Yingxia gates it). Tiles are Yingxia `DriveTile` /
// `ConnectTile` (SourcesLibraryView.swift:1964-2051) with the
// Kubai artwork of `CloudProvider.kubai`
// (SourcesLibraryView.swift:1931-1949) through Aloha's
// `GlyphTile`, pressed with `KubaiRowButtonStyle` so the Kubai
// motion plays on tap/press. Normal text stays primary/
// secondary; the theme accent marks the section title and the
// switch, as the rest of 来源与账号 does (Jack's colour-theme
// premise). Drive tints are Yingxia's own per-drive colours
// (CloudDriveView.swift:452-465), as its tiles carry them.
//
// Sub-pages follow Yingxia's: sign-in sheet routing
// (CloudDriveView.swift:560-637: Xunlei texted code; 115/Tianyi/
// 123pan/Guangya scan code; Quark/UC/Baidu/Aliyun/Yun139 web
// page, with the scan code offered for another phone where one
// exists), the web sign-in page (App/WebSignInView.swift:9-137),
// the scan-code page (App/CloudQRLoginView.swift:9-202), the
// Xunlei form (App/XunleiSignInView.swift:27-101), file browsing
// (App/CloudFilesView.swift:92-554, list form: kind tabs,
// search, rows, pin/favorite long-press menus; poster/comic
// forms are the film side and are not ported), the server form
// (CloudFilesView.swift:555-813: no protocol picker, the
// address is auto-detected SMB, AList, Emby, fnOS, Plex, then
// WebDAV; Plex also signs in with a link code,
// App/PlexLinkView.swift:1-174, iPhone form — no tvOS QR),
// and the subscription-access group under the tiles
// (CloudDriveView.swift:368-369, App/DriveAccessViews.swift:
// 43-76).
//
// Adaptations stated once: Aloha has no film player, so video
// files say so instead of playing; audio files play the
// original through `MusicOwnPlayButtons.play`
// (MusicOwnViews.swift:463) as a drive track
// (`AlohaDrivePlayback`, AlohaDriveCore.swift — its header lists
// the two parent wiring edits playback needs). Manual
// credential paste (Yingxia's Advanced group,
// CloudDriveView.swift:44-62) is offered on every sign-in sheet
// as the fallback when a page/code cannot be used.

/// The 网盘 section for 来源与账号. Parent places it before the
/// accounts section (Yingxia order, header above).
struct AlohaDriveSection: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let ownModel: MusicOwnModel?
    let viewModel: AlohaViewModel?
    /// Overview page form (Yingxia pageLibrary): the
    /// navigation title names the section, no header row.
    var showsHeader = true

    @State private var accounts = AlohaDriveAccounts()
    @State private var servers: [AlohaAListServer] = []
    @State private var signingIn: AlohaDriveProvider?
    @State private var signingOut: AlohaDriveProvider?
    @State private var editingServer: AlohaAListServer?
    @State private var removingServer: AlohaAListServer?
    /// Yingxia `cloud.hideSignedOut` (SourcesLibraryView.swift:50-51).
    @AppStorage("cloud.hideSignedOut") private var hidesSignedOut = false

    private var accent: Color { settingsStore.settings.themeAccent }

    var body: some View {
        // driveSection (SourcesLibraryView.swift:471-544).
        let providers = AlohaDriveProvider.allCases
        let connected = providers.filter { $0.isSignedIn(accounts) }.count
        // Jack 2026-12-18: the switch really hides signed-out
        // drives, zero connected included — all ten hide and
        // only the server tiles / Add Server tile and the
        // switch itself remain. (Yingxia :474-476 keeps every
        // tile when none is connected; that gate made the
        // switch 无效果 for Jack, so it is gone.)
        let shownDrives = hidesSignedOut
            ? providers.filter { $0.isSignedIn(accounts) } : providers
        VStack(alignment: .leading, spacing: 12) {
            if showsHeader {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(L.string("drive.title")).font(.title3.weight(.bold)).foregroundStyle(accent)
                if connected > 0 {
                    Text(String(format: L.string("drive.connectedCount"), connected))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isHeader)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)],
                      alignment: .leading, spacing: 12) {
                ForEach(shownDrives) { provider in
                    driveTile(provider)
                }
                ForEach(servers) { server in
                    serverTile(server)
                }
                Button { editingServer = AlohaAListServer(name: "", address: "") } label: {
                    AlohaDriveConnectTile(title: L.string("drive.addServer"), status: "",
                                          connected: false, tint: .secondary) {
                        GlyphTile(symbol: "k-plus-square-gray", tint: .primary, size: 34)
                    }
                }
                .buttonStyle(KubaiRowButtonStyle())
                .accessibilityIdentifier("sources.addServer")
            }
            // Yingxia gates this switch on some-but-not-all
            // connected (SourcesLibraryView.swift:529-538);
            // Jack 2026-12-18 asked for the item itself, so it
            // always shows — and on means signed-out tiles
            // hide even with none connected (shownDrives
            // above), leaving Add Server + this switch.
            Toggle(isOn: $hidesSignedOut) {
                Text(L.string("drive.hideSignedOut")).font(.footnote)
            }
            .toggleStyle(.switch)
            .tint(accent)
            .padding(.top, 2)
            .accessibilityIdentifier("sources.hideSignedOut")
            // Yingxia `LibraryNote.drives` footer
            // (SourcesLibraryView.swift:989-999), the
            // extras wording: Aloha supplies drive
            // sign-ins to the sources it runs (Aliyun /
            // Xunlei lend theirs), as Yingxia's extras
            // plugins are supplied. Brand name only
            // changed (Yingxia → Aloha).
            Text(L.string("drive.footer"))
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .id("library.drives")
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: AlohaDriveAccounts.changed)) { _ in reload() }
        .sheet(item: $signingIn) { provider in
            AlohaDriveSignInSheet(provider: provider, settingsStore: settingsStore, signedIn: reload)
        }
        .confirmationDialog(String(format: L.string("drive.signOutTitle"), signingOut.map(driveName) ?? ""),
                            isPresented: Binding(get: { signingOut != nil },
                                                 set: { if !$0 { signingOut = nil } }),
                            titleVisibility: .visible, presenting: signingOut) { provider in
            Button(L.string("drive.signOut"), role: .destructive) { signOut(provider) }
            Button(L.string("drive.signInAgain")) { signingIn = provider }
            Button(L.string("drive.cancel"), role: .cancel) {}
        }
        .sheet(item: $editingServer) { server in
            AlohaAListServerForm(server: server, settingsStore: settingsStore, saved: reload)
        }
        .confirmationDialog(String(format: L.string("drive.removeServerTitle"), removingServer?.name ?? ""),
                            isPresented: Binding(get: { removingServer != nil },
                                                 set: { if !$0 { removingServer = nil } }),
                            titleVisibility: .visible, presenting: removingServer) { server in
            Button(L.string("drive.removeServer"), role: .destructive) {
                try? AlohaAListServers.remove(server.id); reload()
            }
            Button(L.string("drive.cancel"), role: .cancel) {}
        }
    }

    private func reload() {
        accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
        servers = AlohaAListServers.load()
    }

    private func signOut(_ provider: AlohaDriveProvider) {
        var accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
        provider.clear(&accounts)
        try? accounts.save()
        reload()
    }

    @ViewBuilder private func driveTile(_ provider: AlohaDriveProvider) -> some View {
        let signedIn = provider.isSignedIn(accounts)
        Group {
            // A signed-in drive opens its files; Aliyun Drive and
            // Xunlei only lend their sign-ins, so their tile asks
            // about signing out (SourcesLibraryView.swift:484-494).
            if signedIn, let target = provider.filesTarget {
                AlohaPreservedSettingsLink(id: "drive-files-\(provider.rawValue)", showsChevron: false) {
                    AlohaDriveFolderView(target: target, folder: target.root,
                                         name: driveName(provider),
                                         settingsStore: settingsStore, viewModel: viewModel)
                        .settingsGlassPage(store: settingsStore)
                } label: {
                    tile(provider, signedIn: true)
                }
            } else {
                Button { if signedIn { signingOut = provider } else { signingIn = provider } } label: {
                    tile(provider, signedIn: signedIn)
                }
                .buttonStyle(KubaiRowButtonStyle())
            }
        }
        .contextMenu {
            if signedIn {
                Button { signingIn = provider } label: {
                    Label(L.string("drive.signInAgain"), systemImage: "arrow.clockwise")
                }
                Button(role: .destructive) { signOut(provider) } label: {
                    Label(L.string("drive.signOut"), systemImage: "rectangle.portrait.and.arrow.right")
                }
            } else {
                Button { signingIn = provider } label: {
                    Label(L.string("drive.signIn"), systemImage: "person.crop.circle.badge.plus")
                }
            }
        }
        .accessibilityIdentifier("sources.drive." + provider.rawValue)
    }

    private func tile(_ provider: AlohaDriveProvider, signedIn: Bool) -> some View {
        AlohaDriveConnectTile(title: driveName(provider),
                              status: signedIn ? L.string("drive.connected") : L.string("drive.signIn"),
                              connected: signedIn, tint: provider.alohaTint) {
            GlyphTile(symbol: provider.alohaKubai, tint: provider.alohaTint, size: 34)
        }
        .accessibilityValue(signedIn ? L.string("drive.signedIn") : L.string("drive.notSignedIn"))
    }

    @ViewBuilder private func serverTile(_ server: AlohaAListServer) -> some View {
        let target = AlohaDriveTarget.alist(server)
        AlohaPreservedSettingsLink(id: "drive-server-\(server.id)", showsChevron: false) {
            AlohaDriveFolderView(target: target, folder: server.root, name: server.name,
                                 settingsStore: settingsStore, viewModel: viewModel)
                .settingsGlassPage(store: settingsStore)
        } label: {
            AlohaDriveConnectTile(title: server.name,
                                  status: (server.isWebDAV ? "WebDAV · "
                                           : server.isSMB ? "SMB · "
                                           : server.isEmby ? "Emby · "
                                           : server.isFnOS ? "fnOS · "
                                           : server.isPlex ? "Plex · " : "")
                                      + (URL(string: server.address)?.host ?? server.address),
                                  connected: false, tint: .teal) {
                GlyphTile(symbol: "k-server-teal", tint: .teal, size: 34)
            }
        }
        .contextMenu {
            Button(L.string("drive.editServer"), systemImage: "pencil") { editingServer = server }
            Button(L.string("drive.removeServer"), systemImage: "trash", role: .destructive) {
                removingServer = server
            }
        }
        .accessibilityIdentifier("sources.server." + server.name)
    }
}


/// A drive's localized name (CloudDriveView.swift:424-437; UC is
/// written UC in every language).
func driveName(_ provider: AlohaDriveProvider) -> String {
    switch provider {
    case .quark: L.string("drive.name.quark")
    case .uc: "UC"
    case .pan115: L.string("drive.name.pan115")
    case .tianyi: L.string("drive.name.tianyi")
    case .pan123: L.string("drive.name.pan123")
    case .guangya: L.string("drive.name.guangya")
    case .yun139: L.string("drive.name.yun139")
    case .baidu: L.string("drive.name.baidu")
    case .aliyun: L.string("drive.name.aliyun")
    case .xunlei: L.string("drive.name.xunlei")
    }
}

extension AlohaDriveProvider {
    /// Yingxia `CloudProvider.kubai` (SourcesLibraryView.swift:1933-1948).
    var alohaKubai: String {
        switch self {
        case .quark: "k-cloud-blue"
        case .uc: "k-hard-drive-orange"
        case .pan115: "k-archive-mint"
        case .tianyi: "k-cloud-sun-red"
        case .pan123: "k-database-green"
        case .guangya: "k-sun-yellow"
        case .yun139: "k-cloud-teal"
        case .baidu: "k-cloud-indigo"
        case .aliyun: "k-package-purple"
        case .xunlei: "k-zap-cyan"
        }
    }
    /// Yingxia `CloudProvider.tint` (CloudDriveView.swift:452-465).
    var alohaTint: Color {
        switch self {
        case .quark: .blue
        case .uc: .orange
        case .pan115: .mint
        case .tianyi: .red
        case .pan123: .green
        case .guangya: .yellow
        case .yun139: .teal
        case .baidu: .indigo
        case .aliyun: .purple
        case .xunlei: .cyan
        }
    }
    /// Yingxia `CloudProvider.symbol` (CloudDriveView.swift:438-451).
    var alohaSymbol: String {
        switch self {
        case .quark: "icloud.fill"
        case .uc: "externaldrive.fill"
        case .pan115: "archivebox.fill"
        case .tianyi: "cloud.sun.fill"
        case .pan123: "123.rectangle.fill"
        case .guangya: "sun.max.fill"
        case .yun139: "cloud.circle.fill"
        case .baidu: "cloud.fill"
        case .aliyun: "shippingbox.fill"
        case .xunlei: "bolt.fill"
        }
    }
}

/// Yingxia `ConnectTile` (SourcesLibraryView.swift:2009-2051),
/// iPhone form: icon, name over status, status turns green with
/// a check once connected. The surface is Aloha's library card
/// surface (SettingsView `librarySurface`, radius 22).
struct AlohaDriveConnectTile<Icon: View>: View {
    let title: String
    let status: String
    let connected: Bool
    let tint: Color
    @ViewBuilder var icon: Icon
    var body: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 4) {
                    if connected {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.hierarchical).foregroundStyle(.green)
                    }
                    if !status.isEmpty { Text(status).lineLimit(1) }
                }
                .font(.caption.weight(connected ? .semibold : .regular))
                .foregroundStyle(connected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12.8).padding(.vertical, 11.2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Color.clear.contentPanel(cornerRadius: 22)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sign-in routing (CloudDriveView.swift:560-637)

/// One drive's sign-in sheet, routed as Yingxia routes it on
/// iPhone: Xunlei's texted code; 115/Tianyi/123pan/Guangya scan
/// code only; the rest their web page, with the scan code for
/// another phone where the drive has one. Manual paste is the
/// fallback on every sheet (CloudDriveView.swift:44-62).
struct AlohaDriveSignInSheet: View {
    let provider: AlohaDriveProvider
    @ObservedObject var settingsStore: PluginSettingsStore
    let signedIn: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showsManual = false

    var body: some View {
        Group {
            if showsManual {
                AlohaDriveManualSignIn(provider: provider, settingsStore: settingsStore) {
                    signedIn(); dismiss()
                }
            } else if provider == .xunlei {
                AlohaXunleiSignInView(settingsStore: settingsStore, signedIn: signedIn)
            } else if [.pan115, .tianyi, .pan123, .guangya].contains(provider),
                      let drive = provider.qrDrive {
                NavigationStack {
                    AlohaDriveQRSignIn(drive: drive, provider: provider, signedIn: signedIn)
                        .navigationTitle("")
                        .alohaHiddenNavigationBarBackground()
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(L.string("drive.cancel")) { dismiss() }
                            }
                            ToolbarItem(placement: .primaryAction) {
                                Button(L.string("drive.pasteManually")) { showsManual = true }
                            }
                        }
                }
            } else if let service = provider.webSignIn {
                AlohaDriveWebSignInView(service: service, provider: provider,
                                        settingsStore: settingsStore,
                                        showsManual: $showsManual, signedIn: signedIn)
            } else {
                AlohaDriveManualSignIn(provider: provider, settingsStore: settingsStore) {
                    signedIn(); dismiss()
                }
            }
        }
        .tint(settingsStore.settings.themeAccent)
    }
}

// MARK: - Web sign-in (App/WebSignInView.swift:9-137)

/// Sign in on the drive's own page in a private web view; the
/// sheet closes itself once the page has signed in and the
/// sign-in is saved. The scan code for another phone is offered
/// under the page where the drive has one.
struct AlohaDriveWebSignInView: View {
    let service: AlohaDriveWebSignIn
    let provider: AlohaDriveProvider
    @ObservedObject var settingsStore: PluginSettingsStore
    @Binding var showsManual: Bool
    let signedIn: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.ignoresViewportScaleLimits = true
        return WKWebView(frame: .zero, configuration: configuration)
    }()
    @State private var error: String?
    @State private var loading = true
    @State private var saving = false
    @State private var showsCode = false
    @State private var ticket: String?

    var body: some View {
        NavigationStack {
            Group {
                if showsCode, let drive = provider.qrDrive {
                    AlohaDriveQRSignIn(drive: drive, provider: provider, signedIn: signedIn)
                } else {
                    page
                }
            }
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("drive.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if showsCode {
                        Button(L.string("drive.signInHere")) { showsCode = false }
                            .accessibilityIdentifier("webSignIn.page")
                    } else {
                        Button(L.string("drive.pasteManually")) { showsManual = true }
                    }
                }
            }
        }
        .task { await watch() }
    }

    private var page: some View {
        VStack(spacing: 0) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            AlohaDriveWebBrowser(webView: webView, service: service,
                                 error: $error, loading: $loading, ticket: $ticket)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if saving {
                        HStack(spacing: 10) { AlohaLoadingMark(size: 28); Text(L.string("drive.signingIn")) }
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(.regularMaterial, in: Capsule())
                    }
                }
                .overlay(alignment: .top) {
                    if loading && !saving { AlohaLoadingMark(size: 28).padding(12) }
                }
            if provider.qrDrive != nil {
                Button { showsCode = true } label: {
                    Label(L.string("drive.scanAnother"), systemImage: "qrcode")
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(.bar)
                .accessibilityIdentifier("webSignIn.code")
            }
        }
    }

    /// Checks the page's cookies (and storage) every second
    /// until it has signed in (WebSignInView.swift:99-130).
    private func watch() async {
        var followedUp = false
        var waitedForTicket = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            var stored: String?
            if let storage = service.storage, let host = webView.url?.host, storage.hosts.contains(host) {
                stored = try? await webView.evaluateJavaScript("localStorage.getItem('\(storage.key)')") as? String
            }
            if let result = service.result(cookies: cookies, stored: stored) {
                if service.catchesTicket, ticket == nil, waitedForTicket < 4 {
                    waitedForTicket += 1; continue
                }
                saving = true
                do {
                    var accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
                    await accounts.apply(result, service: service, ticket: ticket)
                    try accounts.save()
                    signedIn()
                    dismiss()
                } catch {
                    self.error = error.localizedDescription
                    saving = false
                }
                return
            }
            if !followedUp, !loading, service.needsFollowUp(cookies: cookies), let url = service.followUp {
                followedUp = true
                webView.load(URLRequest(url: url))
            }
        }
    }
}

private struct AlohaDriveWebBrowser: UIViewRepresentable {
    let webView: WKWebView
    let service: AlohaDriveWebSignIn
    @Binding var error: String?
    @Binding var loading: Bool
    @Binding var ticket: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(service: service, error: $error, loading: $loading, ticket: $ticket)
    }
    func makeUIView(context: Context) -> WKWebView {
        webView.customUserAgent = service.userAgent
        let content = webView.configuration.userContentController
        if let box = service.signInBox {
            content.add(context.coordinator, name: Self.boxMessage)
            content.addUserScript(WKUserScript(source: Self.findBox(box),
                                               injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        if service.catchesTicket {
            content.add(context.coordinator, name: Self.ticketMessage)
            content.addUserScript(WKUserScript(source: Self.catchTicket,
                                               injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: service.page))
        return webView
    }
    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: boxMessage)
        view.configuration.userContentController.removeScriptMessageHandler(forName: ticketMessage)
        view.configuration.userContentController.removeAllUserScripts()
    }

    static let boxMessage = "signInBox"
    static let ticketMessage = "signInTicket"

    /// WebSignInView.swift:195-211 (Quark ticket capture).
    static let catchTicket = """
    (function () {
      function report(st) { if (st) window.webkit.messageHandlers.\(ticketMessage).postMessage(String(st)); }
      function check(address) {
        try { var url = new URL(String(address), location.href); if (/\\/account\\/info$/.test(url.pathname)) report(url.searchParams.get('st')); } catch (e) {}
      }
      var open = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function (method, address) { check(address); return open.apply(this, arguments); };
      if (window.fetch) {
        var fetch = window.fetch;
        window.fetch = function (input) { check(typeof input === 'string' ? input : input && input.url); return fetch.apply(this, arguments); };
      }
      window.addEventListener('message', function (event) {
        if (event.data && typeof event.data === 'object' && typeof event.data.st === 'string') report(event.data.st);
      });
    })();
    """

    /// WebSignInView.swift:216-231 (zoom to the sign-in box).
    static func findBox(_ box: String) -> String {
        let selector = String(decoding: (try? JSONEncoder().encode(box)) ?? Data(), as: UTF8.self)
        return """
        (function () {
          var tries = 0;
          var timer = setInterval(function () {
            var box = document.querySelector(\(selector));
            if ((!box || document.readyState !== 'complete') && ++tries < 80) return;
            clearInterval(timer);
            if (!box) return;
            setTimeout(function () {
              var frame = box.getBoundingClientRect();
              window.webkit.messageHandlers.\(boxMessage).postMessage({ x: frame.left + window.scrollX, y: frame.top + window.scrollY,
                width: frame.width, height: frame.height, page: document.documentElement.scrollWidth });
            }, 600);
          }, 250);
        })();
        """
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let service: AlohaDriveWebSignIn
        @Binding var error: String?
        @Binding var loading: Bool
        @Binding var ticket: String?
        init(service: AlohaDriveWebSignIn, error: Binding<String?>,
             loading: Binding<Bool>, ticket: Binding<String?>) {
            self.service = service; _error = error; _loading = loading; _ticket = ticket
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
            if let found = service.serviceTicket(in: url) { ticket = found }
            if let scheme = url.scheme?.lowercased(),
               !["http", "https", "about", "blob", "data", "javascript"].contains(scheme) {
                return decisionHandler(.cancel)
            }
            decisionHandler(.allow)
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == AlohaDriveWebBrowser.ticketMessage {
                if let found = message.body as? String, !found.isEmpty, found != ticket {
                    ticket = found
                }
                return
            }
            guard let body = message.body as? [String: Any], let scrollView = message.webView?.scrollView,
                  let x = (body["x"] as? NSNumber)?.doubleValue, let y = (body["y"] as? NSNumber)?.doubleValue,
                  let width = (body["width"] as? NSNumber)?.doubleValue,
                  let height = (body["height"] as? NSNumber)?.doubleValue,
                  let page = (body["page"] as? NSNumber)?.doubleValue, page > 0, width > 0,
                  scrollView.zoomScale > 0 else { return }
            let scale = scrollView.contentSize.width / scrollView.zoomScale / page
            scrollView.zoom(to: CGRect(x: (x - 12) * scale, y: (y - 12) * scale,
                                       width: (width + 24) * scale, height: (height + 24) * scale),
                            animated: true)
        }
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            loading = true; error = nil
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError failure: Error) {
            failed(failure)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError failure: Error) {
            failed(failure)
        }
        private func failed(_ failure: Error) {
            loading = false
            let code = (failure as NSError).code, domain = (failure as NSError).domain
            if (domain == NSURLErrorDomain && code == NSURLErrorCancelled)
                || (domain == "WebKitErrorDomain" && code == 102) { return }
            error = failure.localizedDescription
        }
    }
}

// MARK: - Scan-code sign-in (App/CloudQRLoginView.swift:9-202)

struct AlohaDriveQRSignIn: View {
    let drive: AlohaDriveQRLogin.Drive
    let provider: AlohaDriveProvider
    let signedIn: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var login: AlohaDriveQRLogin?
    @State private var expired = false
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 32) { code; details }
            ScrollView { VStack(alignment: .leading, spacing: 32) { code; details } }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: attempt) { await run() }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(String(format: L.string("drive.scanPrompt"), driveName(provider)))
                .font(.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            status
            VStack(alignment: .leading, spacing: 14) {
                if let login, !expired {
                    AlohaDriveSaveCodeButton(text: login.code.isEmpty ? nil : login.code,
                                             image: login.image, app: driveName(provider))
                        .id(login.code + (login.image?.absoluteString ?? ""))
                }
                if expired || error != nil {
                    Button(L.string("drive.getNewCode")) { attempt += 1 }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(maxWidth: 620, alignment: .leading)
    }

    @ViewBuilder private var code: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.white)
            if let login, let address = login.image {
                AsyncImage(url: address) { phase in
                    if let image = phase.image {
                        image.interpolation(.none).resizable().scaledToFit()
                    } else if phase.error != nil {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle).foregroundStyle(.black.opacity(0.5))
                    } else {
                        AlohaLoadingMark(size: 28, color: .black)
                    }
                }
                .accessibilityLabel(L.string("drive.signInCode"))
                .padding(28).opacity(expired ? 0.15 : 1)
            } else if let login, let image = Self.qrImage(login.code) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                    .padding(28).opacity(expired ? 0.15 : 1)
                    .accessibilityLabel(L.string("drive.signInCode"))
            } else if error == nil {
                AlohaLoadingMark(size: 28, color: .black)
            }
            if expired {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.6))
            }
        }
        .frame(width: 240, height: 240)
    }

    @ViewBuilder private var status: some View {
        if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        } else if expired {
            Label(L.string("drive.codeExpired"), systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(.secondary)
        } else if login != nil {
            HStack(spacing: 12) {
                AlohaLoadingMark(size: 28)
                Text(L.string("drive.waitingScan")).foregroundStyle(.secondary)
            }
        }
    }

    private func run() async {
        login = nil; expired = false; error = nil
        do {
            let login = try await AlohaDriveQRLogin.start(drive)
            self.login = login
            var dropped = 0
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(2))
                let status: AlohaDriveQRLogin.Status
                do { status = try await login.poll(); dropped = 0 }
                catch let failure as URLError where failure.code != .cancelled && dropped < 5 {
                    dropped += 1
                    continue
                }
                switch status {
                case .waiting: continue
                case .expired: expired = true; return
                case .signedIn(let credentials):
                    var accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
                    accounts.apply(credentials, drive: drive)
                    try accounts.save()
                    dismiss()
                    signedIn()
                    return
                }
            }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    static func qrImage(_ value: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        guard let output = filter.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Saves a sign-in code to Photos (WebSignInView.swift:272-341),
/// so the drive's app on this phone can scan it from there.
struct AlohaDriveSaveCodeButton: View {
    let text: String?
    var image: URL? = nil
    let app: String
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { Task { await save() } } label: {
                Label(saved ? L.string("drive.savedPhotos") : L.string("drive.saveCodePhotos"),
                      systemImage: saved ? "checkmark" : "square.and.arrow.down")
            }
            .disabled(saved || (text == nil && image == nil))
            .accessibilityIdentifier("signIn.saveCode")
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if saved {
                Text(String(format: L.string("drive.saveCodeHint"), app))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func save() async {
        error = nil
        var picture: UIImage?
        if let text, let code = AlohaDriveQRSignIn.qrImage(text) {
            picture = code
        } else if let image, let data = try? await URLSession.shared.data(from: image).0 {
            picture = UIImage(data: data)
        }
        guard let picture else { error = L.string("drive.codeFailed"); return }
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else {
            error = L.string("drive.photosDenied"); return
        }
        do {
            try await Self.addToPhotos(picture)
            saved = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    nonisolated private static func addToPhotos(_ picture: UIImage) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: picture)
        }
    }
}

// MARK: - Xunlei sign-in (App/XunleiSignInView.swift:27-101)

struct AlohaXunleiSignInView: View {
    @ObservedObject var settingsStore: PluginSettingsStore
    let signedIn: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mobile = ""
    @State private var code = ""
    @State private var challenge: AlohaXunleiSignIn.Challenge?
    @State private var busy = false
    @State private var error: String?
    @FocusState private var codeFocused: Bool

    private var prompt: String {
        challenge.map { String(format: L.string("drive.xunleiCodePrompt"), $0.account.mobile ?? "") }
            ?? L.string("drive.xunleiPrompt")
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    VStack(spacing: 10) {
                        GlyphTile(symbol: AlohaDriveProvider.xunlei.alohaKubai,
                                  tint: AlohaDriveProvider.xunlei.alohaTint, size: 46)
                            .frame(width: 60, height: 60)
                            .background(Color(uiColor: .tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(String(format: L.string("drive.signInTitle"), driveName(.xunlei)))
                            .font(.title2.weight(.bold))
                        Text(prompt).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField(L.string("drive.phoneNumber"), text: $mobile)
                        .keyboardType(.phonePad).textContentType(.telephoneNumber)
                        .disabled(challenge != nil || busy)
                    if challenge != nil {
                        TextField(L.string("drive.verificationCode"), text: $code)
                            .keyboardType(.numberPad).textContentType(.oneTimeCode)
                            .focused($codeFocused)
                            .disabled(busy)
                    }
                } footer: {
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button { Task { if challenge == nil { await send() } else { await signIn() } } } label: {
                        ZStack {
                            Text(challenge == nil ? L.string("drive.sendCode") : L.string("drive.signIn"))
                                .opacity(busy ? 0 : 1)
                            if busy { AlohaLoadingMark(size: 28) }
                        }
                        .font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || (challenge == nil
                        ? AlohaXunleiSignIn.normalized(mobile) == nil
                        : code.trimmingCharacters(in: .whitespaces).isEmpty))
                    if challenge != nil {
                        Button(L.string("drive.sendAgain")) {
                            code = ""; challenge = nil; Task { await send() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity).disabled(busy)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                }
                .settingsGlassRows(store: settingsStore)
            }
            // Theme canvas + glass rows (Jack
            // 2026-12-26), not the system grouped ground.
            .settingsGlassPage(store: settingsStore)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("drive.cancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(settingsStore.settings.themeAccent)
    }

    private func send() async {
        guard !busy, AlohaXunleiSignIn.normalized(mobile) != nil else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            challenge = try await AlohaXunleiSignIn.sendCode(to: mobile)
            codeFocused = true
        } catch { self.error = error.localizedDescription }
    }

    private func signIn() async {
        guard !busy, let challenge else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let account = try await AlohaXunleiSignIn.signIn(challenge, code: code)
            var accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts()
            accounts.xunlei = account
            try accounts.save()
            signedIn()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Manual paste (CloudDriveView.swift:44-62, per drive)

/// Paste existing credentials for one drive. Fields are
/// Yingxia's Advanced group, narrowed to the drive in hand;
/// Guangya takes its two tokens, Xunlei has no paste form (its
/// sign-in is a structured device account, made only by the
/// texted code — CloudDriveView.swift:522-524).
struct AlohaDriveManualSignIn: View {
    let provider: AlohaDriveProvider
    @ObservedObject var settingsStore: PluginSettingsStore
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var accounts = AlohaDriveAccounts()
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    fields
                } footer: {
                    Text(provider == .xunlei ? L.string("drive.manualXunlei") : L.string("drive.manualFooter"))
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(settingsStore.settings.themeAmber)
                    }
                }
                }
                .settingsGlassRows(store: settingsStore)
            }
            .settingsGlassPage(store: settingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("drive.cancel")) { dismiss() }
                }
                if provider != .xunlei {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L.string("drive.save")) { save() }
                    }
                }
            }
        }
        .onAppear { accounts = (try? AlohaDriveAccounts.load()) ?? AlohaDriveAccounts() }
        .tint(settingsStore.settings.themeAccent)
    }

    @ViewBuilder private var fields: some View {
        switch provider {
        case .quark:
            SecureField(L.string("drive.field.quarkCookie"), text: $accounts.quarkCookie)
            SecureField(L.string("drive.field.quarkTicket"),
                        text: Binding(get: { accounts.quarkServiceTicket ?? "" },
                                      set: { accounts.quarkServiceTicket = $0.isEmpty ? nil : $0 }))
        case .uc:
            SecureField(L.string("drive.field.ucCookie"), text: $accounts.ucCookie)
            SecureField(L.string("drive.field.ucToken"), text: $accounts.ucToken)
        case .aliyun:
            SecureField(L.string("drive.field.aliyunToken"), text: $accounts.token)
        case .baidu:
            SecureField(L.string("drive.field.baiduCookie"),
                        text: Binding(get: { accounts.baiduCookie ?? "" },
                                      set: { accounts.baiduCookie = $0.isEmpty ? nil : $0 }))
        case .pan115:
            SecureField(L.string("drive.field.pan115Cookie"),
                        text: Binding(get: { accounts.pan115Cookie ?? "" },
                                      set: { accounts.pan115Cookie = $0.isEmpty ? nil : $0 }))
        case .tianyi:
            SecureField(L.string("drive.field.tianyiToken"),
                        text: Binding(get: { accounts.tianyiToken ?? "" },
                                      set: { accounts.tianyiToken = $0.isEmpty ? nil : $0 }))
        case .pan123:
            SecureField(L.string("drive.field.pan123Token"),
                        text: Binding(get: { accounts.pan123Token ?? "" },
                                      set: { accounts.pan123Token = $0.isEmpty ? nil : $0 }))
        case .yun139:
            SecureField(L.string("drive.field.yun139Auth"),
                        text: Binding(get: { accounts.yun139Authorization ?? "" },
                                      set: { accounts.yun139Authorization = $0.isEmpty ? nil : $0 }))
        case .guangya:
            SecureField(L.string("drive.field.guangyaAccess"),
                        text: Binding(get: { accounts.guangya?.accessToken ?? "" },
                                      set: { setGuangya(access: $0) }))
            SecureField(L.string("drive.field.guangyaRefresh"),
                        text: Binding(get: { accounts.guangya?.refreshToken ?? "" },
                                      set: { setGuangya(refresh: $0) }))
        case .xunlei:
            EmptyView()
        }
    }

    private func setGuangya(access: String? = nil, refresh: String? = nil) {
        var account = accounts.guangya ?? AlohaGuangyaAccount(accessToken: "", refreshToken: "")
        if let access { account.accessToken = access }
        if let refresh { account.refreshToken = refresh }
        accounts.guangya = account.accessToken.isEmpty && account.refreshToken.isEmpty ? nil : account
    }

    private func save() {
        do {
            try accounts.save()
            saved()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - File browsing (App/CloudFilesView.swift:92-554)

/// One folder of a drive or server, as a list with kind tabs
/// and search. Folders open the next folder; audio files play
/// (the whole folder's same-kind playable files queue, as a
/// playlist does); video files say Aloha has no film player —
/// Yingxia plays them in its film player, which Aloha does not
/// have. Files that are neither are dimmed and inert, as
/// Yingxia dims what its player cannot open
/// (CloudFilesView.swift:252-263). Every row's long-press menu
/// pins/unpins it (CloudFilesView.swift:285-336,350-363), and a
/// playable audio row's menu likes/unlikes it through Aloha's
/// own favorites (`FavoritesStore` via the view model), with a
/// heart on the row (CloudFilesView.swift:303-315,
/// FavoriteControls.swift:40-52).
struct AlohaDriveFolderView: View {
    let target: AlohaDriveTarget
    let folder: String
    let name: String
    @ObservedObject var settingsStore: PluginSettingsStore
    let viewModel: AlohaViewModel?

    @State private var files: [AlohaDriveFile]?
    /// The failure kept whole, not just its text, so a
    /// sign-in failure can offer the accounts entry
    /// (CloudFilesView.swift:165-186).
    @State private var failure: AlohaDriveError?
    @State private var kind: AlohaDriveFile.Kind?
    @State private var query = ""
    @State private var password = ""
    @State private var askingPassword = false
    @State private var notice: String?
    @State private var editingServer: AlohaAListServer?
    @State private var signingIn: AlohaDriveProvider?
    /// The target after a server edit or re-sign-in, replacing
    /// the stale copy this page was opened with
    /// (CloudFilesView.swift:215-221).
    @State private var currentTarget: AlohaDriveTarget?
    @State private var pinnedKeys: Set<String> = []
    /// Liked drive tracks by track id, mirrored from the view
    /// model's published favorites for the row hearts.
    @State private var likedIDs: Set<String> = []

    private var accent: Color { settingsStore.settings.themeAccent }
    private var effectiveTarget: AlohaDriveTarget { currentTarget ?? target }

    /// Subtitles count with the other files: a tab of their own
    /// would mostly hold one or two (CloudFilesView.swift:478-491).
    private static func group(_ kind: AlohaDriveFile.Kind) -> AlohaDriveFile.Kind {
        kind == .subtitle ? .other : kind
    }

    /// Pinned items first; playback still steps through the
    /// drive's own order (CloudFilesView.swift:345-348).
    private var shown: [AlohaDriveFile] {
        AlohaDrivePins.arrange(files ?? [], target: effectiveTarget, folder: folder, pinned: pinnedKeys)
            .filter { file in
                (kind == nil || Self.group(file.kind) == kind)
                    && (query.isEmpty || file.name.localizedCaseInsensitiveContains(query))
            }
    }

    var body: some View {
        List {
            if let files, !files.isEmpty {
                if shown.isEmpty {
                    // A search with no hits says so its own way;
                    // a kind tab with nothing in it is "No
                    // Results" (CloudFilesView.swift:370-374).
                    if query.isEmpty {
                        Text(L.string("drive.noResults")).font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 48)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else {
                        ContentUnavailableView.search(text: query)
                            .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(shown) { file in
                        row(file)
                            .contextMenu { menu(file) }
                            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            } else if let failure {
                // Behind the password alert this is what shows,
                // not an empty folder (CloudFilesView.swift:165-186).
                ContentUnavailableView {
                    Label(L.string("drive.folderFailed"), systemImage: "exclamationmark.triangle")
                } description: {
                    // The core's password error is English; the
                    // folder-password wording is localized.
                    Text(failure == .passwordRequired
                        ? String(format: L.string("drive.folderPasswordMessage"), name)
                        : failure.localizedDescription)
                } actions: {
                    Button(L.string("drive.retry")) { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                    if case .signInRequired = failure, !effectiveTarget.isAList,
                       let provider = effectiveTarget.provider {
                        Button(L.string("drive.accounts")) { signingIn = provider }
                            .buttonStyle(.bordered)
                    }
                    if let server = effectiveTarget.server {
                        Button(L.string("drive.editServer")) { editingServer = server }
                            .buttonStyle(.bordered)
                    }
                }
                .listRowBackground(Color.clear)
            } else if files != nil {
                ContentUnavailableView(L.string("drive.folderEmpty"),
                                       systemImage: "folder")
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if files == nil, failure == nil {
                AlohaLoadingMark(size: 44)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { kindTabs }
        // Always shown: on a pushed page iOS otherwise tucks
        // the field away until the list is pulled down
        // (CloudFilesView.swift:390).
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(L.string("drive.search")))
        .refreshable { await load() }
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .alert(L.string("drive.folderPassword"), isPresented: $askingPassword) {
            SecureField(L.string("drive.password"), text: $password)
            Button(L.string("drive.cancel"), role: .cancel) {}
            Button(L.string("drive.open")) { Task { await load(password: password) } }
        } message: {
            Text(String(format: L.string("drive.folderPasswordMessage"), name))
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil },
                                                  set: { if !$0 { notice = nil } })) {
            Button(L.string("drive.ok"), role: .cancel) {}
        }
        .sheet(item: $editingServer) { server in
            AlohaAListServerForm(server: server, settingsStore: settingsStore) {
                // The saved server carries the password this
                // page's copy lacks, so list with the stored
                // target, not the stale one
                // (CloudFilesView.swift:215-221).
                if let updated = AlohaAListServers.load().first(where: { $0.id == server.id }) {
                    currentTarget = .alist(updated)
                }
                Task { await load() }
            }
        }
        .sheet(item: $signingIn) { provider in
            AlohaDriveSignInSheet(provider: provider, settingsStore: settingsStore) {
                Task { await load() }
            }
        }
        .task(id: folder) {
            pinnedKeys = AlohaDrivePins.keys()
            refreshLiked()
            await load()
        }
        .onAppear { refreshLiked() }
        .tint(accent)
    }

    /// Yingxia's kind tabs (CloudFilesView.swift:478-491): All
    /// plus the kinds this folder holds, folders first,
    /// subtitles counted with Other.
    @ViewBuilder private var kindTabs: some View {
        let present = Set((files ?? []).map { Self.group($0.kind) })
        let kinds: [AlohaDriveFile.Kind] = [.folder, .video, .audio, .image, .other].filter(present.contains)
        if kinds.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    tab(nil, title: L.string("drive.kind.all"))
                    ForEach(kinds, id: \.self) { tabKind in
                        tab(tabKind, title: kindTitle(tabKind))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
    }

    private func tab(_ tabKind: AlohaDriveFile.Kind?, title: String) -> some View {
        Button { kind = tabKind } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(kind == tabKind ? AnyShapeStyle(accent) : AnyShapeStyle(.primary.opacity(0.08)),
                            in: Capsule())
                .foregroundStyle(kind == tabKind ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        }
        .buttonStyle(KubaiRowButtonStyle())
    }

    private func kindTitle(_ kind: AlohaDriveFile.Kind) -> String {
        switch kind {
        case .folder: L.string("drive.kind.folders")
        case .video: L.string("drive.kind.videos")
        case .audio: L.string("drive.kind.audio")
        case .image: L.string("drive.kind.images")
        case .subtitle, .other: L.string("drive.kind.other")
        }
    }

    @ViewBuilder private func row(_ file: AlohaDriveFile) -> some View {
        if file.isFolder {
            AlohaPreservedSettingsLink(
                id: "drive-folder-\(effectiveTarget.key)-\(file.id)", showsChevron: false) {
                AlohaDriveFolderView(target: effectiveTarget, folder: file.id, name: file.name,
                                     settingsStore: settingsStore, viewModel: viewModel)
                    .settingsGlassPage(store: settingsStore)
            } label: {
                AlohaDriveFileRow(file: file)
            }
        } else if effectiveTarget.plays(file) {
            Button { play(file) } label: {
                AlohaDriveFileRow(file: file, liked: isLiked(file), heartTint: accent)
            }
            .buttonStyle(KubaiRowButtonStyle())
            .accessibilityIdentifier("files.play." + file.name)
        } else if file.kind == .video {
            Button { notice = L.string("drive.videoUnsupported") } label: {
                AlohaDriveFileRow(file: file)
            }
            .buttonStyle(KubaiRowButtonStyle())
        } else if file.kind == .audio {
            Button {
                notice = String(format: L.string("drive.formatUnsupported"),
                                (file.name as NSString).pathExtension.uppercased())
            } label: {
                AlohaDriveFileRow(file: file)
            }
            .buttonStyle(KubaiRowButtonStyle())
        } else {
            AlohaDriveFileRow(file: file).opacity(0.55)
        }
    }

    /// The row's long-press menu: pin/unpin on every row, and
    /// like/unlike on a playable audio row
    /// (CloudFilesView.swift:285-336).
    @ViewBuilder private func menu(_ file: AlohaDriveFile) -> some View {
        pinButton(file)
        if effectiveTarget.plays(file), viewModel != nil {
            favoriteButton(file)
        }
    }

    /// Keeps a folder or file at the top of the list, or takes
    /// the pin off (CloudFilesView.swift:328-336).
    private func pinButton(_ file: AlohaDriveFile) -> some View {
        let pinned = pinnedKeys.contains(
            AlohaDrivePins.key(target: effectiveTarget, folder: folder, file: file))
        return Button {
            AlohaDrivePins.toggle(target: effectiveTarget, folder: folder, file: file)
            pinnedKeys = AlohaDrivePins.keys()
        } label: {
            Label(L.string(pinned ? "drive.unpin" : "drive.pin"),
                  systemImage: pinned ? "pin.slash" : "pin")
        }
    }

    /// Like/unlike through Aloha's favorites, the drive file as
    /// its track (FavoriteControls.swift:40-52; the track is
    /// `AlohaDrivePlayback.track`, so a liked drive song plays
    /// from Favorites like any other).
    private func favoriteButton(_ file: AlohaDriveFile) -> some View {
        let liked = isLiked(file)
        return Button {
            guard let viewModel else { return }
            let track = AlohaDrivePlayback.track(file, in: effectiveTarget)
            Task {
                await viewModel.toggleLike(track: track)
                refreshLiked()
            }
        } label: {
            Label(L.string(liked ? "favorites.unlike" : "favorites.like"),
                  systemImage: liked ? "heart.slash" : "heart")
        }
        .accessibilityLabel(String(format: L.string(liked ? "drive.favorite.remove" : "drive.favorite.add"),
                                   file.name))
    }

    private func isLiked(_ file: AlohaDriveFile) -> Bool {
        likedIDs.contains(AlohaDrivePlayback.track(file, in: effectiveTarget).videoId)
    }

    private func refreshLiked() {
        likedIDs = Set((viewModel?.favorites.tracks ?? []).map(\.videoId))
    }

    /// Plays this file with the folder's same-kind playable
    /// files queued around it — the whole folder, not the
    /// searched/tabbed/pinned subset shown
    /// (CloudFilesView.swift:517-520) — through the own-track
    /// play shape (MusicOwnViews.swift:463-472).
    private func play(_ file: AlohaDriveFile) {
        guard let player = viewModel?.player else {
            notice = L.string("drive.videoUnsupported")
            return
        }
        let queue = (files ?? []).filter { $0.kind == file.kind && effectiveTarget.plays($0) }
        let tracks = queue.map { AlohaDrivePlayback.track($0, in: effectiveTarget) }
        let start = queue.firstIndex(of: file) ?? 0
        MusicOwnPlayButtons.play(tracks, start: start, source: effectiveTarget.englishName, player: player)
    }

    private func load(password: String? = nil) async {
        do {
            files = try await AlohaDriveFiles.list(effectiveTarget, folder: folder, password: password)
            failure = nil
        } catch AlohaDriveError.passwordRequired {
            self.password = ""
            askingPassword = true
            failure = .passwordRequired
        } catch {
            failure = (error as? AlohaDriveError) ?? .message(error.localizedDescription)
        }
    }
}

/// One file row (CloudFilesView.swift:952-1028, iPhone form:
/// 46 tile, radius 12, name 17, detail 14 date · size).
struct AlohaDriveFileRow: View {
    let file: AlohaDriveFile
    /// A liked playable file carries a heart on its row
    /// (CloudFilesView.swift:303-315), in Aloha's theme accent
    /// as its other liked hearts are.
    var liked = false
    var heartTint: Color = .pink
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(file.alohaTint.gradient)
                Image(systemName: file.alohaSymbol)
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name).font(.system(size: 17)).foregroundStyle(.primary)
                    .lineLimit(2)
                if let detail = file.alohaDetail {
                    Text(detail).font(.system(size: 14)).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if liked {
                Image(systemName: "heart.fill").foregroundStyle(heartTint)
                    .fixedSize().accessibilityHidden(true)
            }
            if file.isFolder {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.primary.opacity(0.04))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
                }
        }
        .contentShape(Rectangle())
    }
}

extension AlohaDriveFile {
    /// CloudFilesView.swift:1121-1154 (symbol/tint per kind).
    var alohaSymbol: String {
        switch kind {
        case .folder: "folder.fill"
        case .video: "film.fill"
        case .audio: "music.note"
        case .image: "photo.fill"
        case .subtitle: "captions.bubble.fill"
        case .other: "doc.fill"
        }
    }
    var alohaTint: Color {
        switch kind {
        case .folder: Color(red: 0.25, green: 0.62, blue: 0.98)
        case .video: .orange
        case .audio: .pink
        case .image: .green
        case .subtitle: .gray
        case .other: .gray
        }
    }
    /// Date · size (CloudFilesView.swift:986-998, 1006-1027).
    var alohaDetail: String? {
        var parts: [String] = []
        if let modified { parts.append(Self.alohaDateText(modified)) }
        if !isFolder, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    static func alohaDateText(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date)
            || date > Date().addingTimeInterval(-7 * 86_400) {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            return formatter.localizedString(for: date, relativeTo: Date())
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

// MARK: - Server form (CloudFilesView.swift:555-813)

/// Add or edit a server. There is no protocol picker: Yingxia
/// detects SMB -> AList -> Emby -> fnOS -> Plex -> WebDAV at
/// the same address (CloudFilesView.swift:762-800). A folder
/// after the address is where browsing starts
/// (CloudFilesView.swift:565-571). Saving checks the server
/// answers and the sign-in works before keeping it. A new
/// server, or a Plex one being edited, can also sign in with a
/// Plex link code (CloudFilesView.swift:563-613).
struct AlohaAListServerForm: View {
    @State var server: AlohaAListServer
    /// The address as typed, starting folder included
    /// (CloudFilesView.swift:565-571).
    @State private var address: String
    @ObservedObject var settingsStore: PluginSettingsStore
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showsPassword = false
    @State private var showsToken = false
    /// Signing in with a Plex link code, shown in place of the
    /// fields (CloudFilesView.swift:563-564).
    @State private var linking = false
    @State private var checking = false
    @State private var error: String?
    private let isNew: Bool

    init(server: AlohaAListServer, settingsStore: PluginSettingsStore, saved: @escaping () -> Void) {
        _server = State(initialValue: server)
        _address = State(initialValue: server.address.isEmpty ? ""
            : server.address + (server.root == "/" ? "" : server.root))
        _settingsStore = ObservedObject(wrappedValue: settingsStore)
        isNew = server.address.isEmpty
        self.saved = saved
    }

    private var canSave: Bool {
        !checking && !address.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// CloudFilesView.swift:609-613.
    private var offersPlexLink: Bool { isNew || server.isPlex }

    private var plexLinkButton: some View {
        Button { linking = true } label: {
            Label(L.string("drive.plex.signIn"), systemImage: "link")
        }
        .accessibilityIdentifier("plex.link")
    }

    /// The server a Plex link code found, saved like any other
    /// (CloudFilesView.swift:616-626).
    private func linked(_ found: AlohaAListServer) {
        do {
            if isNew { try AlohaAListServers.add([found]) } else { try AlohaAListServers.update(found) }
            saved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            linking = false
        }
    }

    /// CloudFilesView.swift:629-641 (iPhone form).
    private var linkPage: some View {
        ScrollView {
            AlohaPlexLinkView(editing: isNew ? nil : server.id, finished: linked).padding(20)
        }
        .navigationTitle("")
        .alohaHiddenNavigationBarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L.string("drive.cancel")) { linking = false }
            }
        }
    }

    var body: some View {
        NavigationStack {
            if linking { linkPage } else { form }
        }
        .tint(settingsStore.settings.themeAccent)
    }

    private var form: some View {
            Form {
                Group {
                if offersPlexLink {
                    Section {
                        plexLinkButton
                    } footer: {
                        Text(L.string("drive.plex.signInFooter"))
                    }
                }
                Section {
                    HStack {
                        TextField(L.string("drive.address"), text: $address,
                                  prompt: Text(verbatim: "http://192.168.1.10:5244"))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("alist.address")
                        if address.trimmingCharacters(in: .whitespaces).isEmpty {
                            // Filling the address from the
                            // pasteboard: a NAS's address arrives
                            // inside a message and is picked out
                            // of its text
                            // (CloudFilesView.swift:684-692).
                            Button { pasteAddress() } label: {
                                Image(systemName: "doc.on.clipboard")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L.string("drive.paste"))
                        }
                    }
                    TextField(L.string("drive.serverName"), text: $server.name)
                        .autocorrectionDisabled()
                    if server.isPlex {
                        // A Plex server is added with its access
                        // token, not an account: the server itself
                        // has no sign-in to exchange a user name
                        // and password for one
                        // (CloudFilesView.swift:698-720).
                        HStack {
                            if showsToken {
                                TextField(L.string("drive.plex.accessToken"), text: $server.password)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField(L.string("drive.plex.accessToken"), text: $server.password)
                                    .autocorrectionDisabled()
                            }
                            Button { showsToken.toggle() } label: {
                                Image(systemName: showsToken ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L.string(showsToken ? "drive.hidePassword" : "drive.showPassword"))
                        }
                        Text(L.string("drive.plex.tokenHint"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        TextField(L.string("drive.username"), text: $server.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            if showsPassword {
                                TextField(L.string("drive.passwordOptional"), text: $server.password)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                SecureField(L.string("drive.passwordOptional"), text: $server.password)
                            }
                            // Pasted passwords arrive with trailing
                            // spaces a masked field hides
                            // (CloudFilesView.swift:728-736).
                            Button { showsPassword.toggle() } label: {
                                Image(systemName: showsPassword ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L.string(showsPassword ? "drive.hidePassword" : "drive.showPassword"))
                        }
                    }
                } header: {
                    Text(L.string("drive.serverAddress"))
                } footer: {
                    Text(L.string("drive.serverFooter"))
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(settingsStore.settings.themeAmber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                }
                .settingsGlassRows(store: settingsStore)
            }
            .settingsGlassPage(store: settingsStore)
            .navigationTitle("")
            .alohaHiddenNavigationBarBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.string("drive.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if checking {
                        AlohaLoadingMark(size: 28)
                    } else {
                        Button(L.string("drive.save")) { Task { await save() } }
                            .disabled(!canSave)
                    }
                }
            }
    }

    /// The server address in what was pasted: an http(s) or
    /// smb address picked out of a longer message, or a bare
    /// "host:port" that came alone
    /// (CloudFilesView.swift:745-760).
    private func pasteAddress() {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return }
        var found: [String] = []
        if AlohaSMB.address(text) != nil { found = [text] }
        if found.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: range) {
                guard let url = match.url, let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" || scheme == "smb" else { continue }
                found.append(url.absoluteString)
            }
        }
        if found.isEmpty, !text.contains(where: \.isWhitespace), text.contains(".") { found = [text] }
        if let picked = found.first { address = picked }
    }

    private func save() async {
        checking = true; error = nil
        defer { checking = false }
        do {
            let username = server.username.trimmingCharacters(in: .whitespaces)
            // Yingxia's detection order (CloudFilesView.swift:
            // 762-800): an SMB share typed smb://host/share or
            // \\host\share, else AList, Emby/Jellyfin, fnOS,
            // Plex, then a WebDAV share such as a NAS's.
            var probed: AlohaAListServer?
            if let smb = AlohaSMB.address(address) {
                probed = try await AlohaSMB.shared.probe(smb, username: username, password: server.password)
            } else {
                let url = try AlohaDriveWebAddress.server(typed: address)
                probed = await AlohaAList.probe(url)
                if probed == nil { probed = await AlohaEmby.probe(url) }
                if probed == nil { probed = await AlohaFnOS.probe(url) }
                if probed == nil { probed = await AlohaPlex.probe(url) }
                if probed == nil {
                    probed = try await AlohaWebDAV.shared.probe(url, username: username, password: server.password)
                }
            }
            guard var found = probed else {
                error = L.string("drive.serverNoAnswer")
                return
            }
            found.id = server.id
            if !server.name.trimmingCharacters(in: .whitespaces).isEmpty {
                found.name = server.name.trimmingCharacters(in: .whitespaces)
            }
            found.username = username
            found.password = server.password
            found.folderPassword = server.folderPassword
            if found.isPlex, found.password.isEmpty {
                // CloudFilesView.swift:790-793: the token goes
                // where a password would.
                error = L.string("drive.plexNeedsToken")
                return
            }
            if found.isWebDAV { try await AlohaWebDAV.shared.check(found) }
            else if found.isSMB { try await AlohaSMB.shared.check(found) }
            else if found.isEmby { try await AlohaEmby.shared.check(found) }
            else if found.isFnOS { try await AlohaFnOS.shared.check(found) }
            else if found.isPlex { try await AlohaPlex.shared.check(found) }
            else { try await AlohaAList.shared.check(found) }
            if AlohaAListServers.load().contains(where: { $0.id == found.id }) {
                try AlohaAListServers.update(found)
            } else {
                try AlohaAListServers.add([found])
            }
            saved()
            dismiss()
        } catch AlohaDriveError.signInRequired(_) where server.username.trimmingCharacters(in: .whitespaces).isEmpty {
            error = L.string("drive.serverNeedsAccount")
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Plex link code (App/PlexLinkView.swift:1-174, iPhone form)

/// Signing in to Plex with a link code: the code to enter at
/// plex.tv/link, then the account's servers to pick from. Shown
/// in place of the server form's fields. (PlexLinkView.swift:4-6;
/// the tvOS QR code is not ported — Aloha is iPhone)
@MainActor @Observable final class AlohaPlexLinkModel {
    enum Phase: Equatable {
        case starting
        case code(AlohaPlexLink.PIN)
        case finding
        case servers([AlohaPlexLink.Server])
        case connecting(String)
        case failed(String, expired: Bool)
    }

    private(set) var phase: Phase = .starting
    private let link = AlohaPlexLink()
    private var task: Task<Void, Never>?

    /// Asks for a code and waits for it to be entered, then
    /// lists the account's servers. (PlexLinkView.swift:21-38)
    func start() {
        task?.cancel()
        phase = .starting
        task = Task { [weak self, link] in
            do {
                let pin = try await link.requestPIN()
                self?.phase = .code(pin)
                let token = try await link.waitForToken(pin)
                self?.phase = .finding
                let servers = try await link.servers(token: token)
                guard !servers.isEmpty else { throw AlohaPlexLink.Failure.noServers }
                self?.phase = .servers(servers)
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .failed(error.localizedDescription,
                                      expired: error as? AlohaPlexLink.Failure == .expired)
            }
        }
    }

    func cancel() { task?.cancel(); task = nil }

    /// The server at the best address that answers, checked with
    /// its token; nil when it couldn't be reached.
    /// (PlexLinkView.swift:42-61)
    func connect(_ server: AlohaPlexLink.Server, id: String?) async -> AlohaAListServer? {
        let servers = phase
        phase = .connecting(server.name)
        do {
            let connection = try await link.connection(for: server)
            let saved = AlohaPlexLink.saved(server, at: connection, id: id)
            try await AlohaPlex.shared.check(saved)
            return saved
        } catch {
            phase = .failed(error.localizedDescription, expired: false)
            if case .servers = servers {
                // Back to the list after the message, so another
                // server or address can be tried.
                try? await Task.sleep(for: .seconds(3))
                if case .failed = phase { phase = servers }
            }
            return nil
        }
    }
}

struct AlohaPlexLinkView: View {
    /// The entry being edited, whose place the server picked takes.
    let editing: String?
    let finished: (AlohaAListServer) -> Void
    @State private var model = AlohaPlexLinkModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch model.phase {
            case .starting: AlohaPlexLinkWaiting(text: L.string("drive.plex.gettingCode"))
            case .code(let pin): AlohaPlexLinkCode(pin: pin)
            case .finding: AlohaPlexLinkWaiting(text: L.string("drive.plex.findingServers"))
            case .servers(let servers): AlohaPlexServerList(servers: servers) { pick($0) }
            case .connecting(let name):
                AlohaPlexLinkWaiting(text: String(format: L.string("drive.plex.connecting"), name))
            case .failed(let message, let expired):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L.string(expired ? "drive.getNewCode" : "drive.plex.tryAgain")) { model.start() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("plex.retry")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { model.start() }
        .onDisappear { model.cancel() }
    }

    private func pick(_ server: AlohaPlexLink.Server) {
        Task {
            if let saved = await model.connect(server, id: editing) { finished(saved) }
        }
    }
}

private struct AlohaPlexLinkWaiting: View {
    let text: String
    var body: some View {
        HStack(spacing: 12) {
            AlohaLoadingMark(size: 28)
            Text(text).foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }
}

/// The code, large and spaced out, where to enter it, and the
/// way there. (PlexLinkView.swift:110-145, iPhone form: code
/// size 44)
private struct AlohaPlexLinkCode: View {
    let pin: AlohaPlexLink.PIN
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L.string("drive.plex.codeInstructions"))
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: pin.code)
                .font(.system(size: 44, weight: .bold, design: .monospaced))
                .tracking(11)
                .accessibilityIdentifier("plex.code")
            Button(L.string("drive.plex.openLink"), systemImage: "safari") {
                openURL(AlohaPlexLink.linkPage)
            }
            AlohaPlexLinkWaiting(text: L.string("drive.plex.waitingCode"))
        }
    }
}

/// The account's servers, its own first.
/// (PlexLinkView.swift:159-174; the row is a plain label with
/// Yingxia's server.rack/orange/chevron, Aloha has no
/// FileRowLabel/glassRow)
private struct AlohaPlexServerList: View {
    let servers: [AlohaPlexLink.Server]
    let pick: (AlohaPlexLink.Server) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.string("drive.plex.chooseServer")).font(.headline)
            ForEach(servers) { server in
                Button { pick(server) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "server.rack").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(server.name).foregroundStyle(.primary)
                            if !server.owned {
                                Text(L.string("drive.plex.sharedWithYou"))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("plex.server." + server.name)
            }
        }
    }
}
