// Ported from Coda 0.1.6 (575e364):
// - `AlohaPluginInterface`, `AlohaPluginWebSession`,
//   `AlohaPluginWebSessionView`, `AlohaPluginInterfaceHost`:
//   `Sources/Coda/Features/Pages/Plugins/PluginInterface.swift:1-227`,
//   iOS branches only, Aloha frame fonts instead of Coda's
//   `Theme` (accent comes from the presenting page).
// - `AlohaFilePicker`: `Sources/Coda/Features/Shared/FilePicker.swift:1-113`,
//   iOS branch only.
// - `AlohaPluginToastCenter`: see its comment.
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// What plugins may show: a web page for signing in, a file picker, a toast,
/// and an external link (`coda.ui`, `coda.files.pick`). Each is shown with the
/// plugin's name, so the user knows who asked.
@MainActor
final class AlohaPluginInterface: ObservableObject, AlohaPluginInterfaceServices {
    static let shared = AlohaPluginInterface()

    @Published var webSession: AlohaPluginWebSession?
    /// The plugin page shown over the sign-in page. (Coda 0.1.7 PluginInterface.swift:19-23.)
    @Published private(set) var page: AlohaPluginWebPage?
    /// Sign-ins in progress, the only places that show a plugin page.
    private let signIns = NSHashTable<AlohaScriptQRLogin>.weakObjects()
    private let picker = AlohaFilePicker()

    private init() {}

    func install() { AlohaPluginServices.interface = self }

    func openWebSession(_ request: AlohaPluginWebSessionRequest, plugin: AlohaPluginManifest) async throws -> AlohaPluginWebSessionResult {
        // One page at a time; a new request ends the previous one.
        webSession?.finish(.failure(CancellationError()))
        let session = AlohaPluginWebSession(request: request, plugin: plugin, isOverSignIn: isSigningIn(plugin))
        webSession = session
        defer { if webSession === session { webSession = nil } }
        return try await withTaskCancellationHandler { try await session.run() } onCancel: { Task { @MainActor in session.cancel() } }
    }

    func openPage(_ request: AlohaPluginPageRequest, plugin: AlohaPluginManifest) -> any AlohaPluginPage {
        AlohaPluginWebPage(request: request, plugin: plugin, interface: self)
    }

    func register(_ login: AlohaScriptQRLogin) { signIns.add(login) }

    private func isSigningIn(_ plugin: AlohaPluginManifest) -> Bool { signIns.allObjects.contains { $0.pluginID == plugin.id } }

    func show(_ page: AlohaPluginWebPage) -> Bool {
        guard isSigningIn(page.plugin) else { return false }
        if self.page !== page { self.page?.dismiss() }
        self.page = page
        return true
    }

    func hide(_ page: AlohaPluginWebPage) { if self.page === page { self.page = nil } }

    func openExternal(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        UIApplication.shared.open(url)
    }

    func toast(_ text: String, plugin: AlohaPluginManifest) {
        AlohaPluginToastCenter.shared.show("\(plugin.name.localized)：\(text.prefix(200))")
    }

    func pickFile(types: [String], plugin: AlohaPluginManifest) async throws -> URL? {
        let contentTypes = types.compactMap { UTType(filenameExtension: $0) ?? UTType($0) }
        let allowed = contentTypes.isEmpty ? [UTType.item] : contentTypes
        return try await withCheckedThrowingContinuation { continuation in
            picker.present(allowed, asCopy: true) { result in
                switch result {
                case .success(let urls): continuation.resume(returning: urls.first)
                case .failure(let error) where (error as NSError).code == NSUserCancelledError: continuation.resume(returning: nil)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }
}

/// One plugin sign-in page: an isolated web view whose cookies go back to the
/// plugin once the page reaches the address or sets the cookie it waits for.
@MainActor
final class AlohaPluginWebSession: NSObject, ObservableObject, Identifiable, WKNavigationDelegate, WKUIDelegate {
    let id = UUID()
    let request: AlohaPluginWebSessionRequest
    let pluginID: String
    let pluginName: String
    /// Asked for during the plugin's sign-in: the sign-in page shows it, because
    /// the main window cannot present anything while that page is open.
    let isOverSignIn: Bool
    let webView: WKWebView
    @Published private(set) var address = ""
    @Published private(set) var isLoading = false
    private var continuation: CheckedContinuation<AlohaPluginWebSessionResult, Error>?
    private var finished = false
    private var cookieWatch: Task<Void, Never>?

    init(request: AlohaPluginWebSessionRequest, plugin: AlohaPluginManifest, isOverSignIn: Bool) {
        self.request = request
        pluginID = plugin.id
        pluginName = plugin.name.localized
        self.isOverSignIn = isOverSignIn
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.customUserAgent = request.userAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    var title: String { request.title ?? String(format: L.string("plugin.webSession.title"), pluginName) }

    func run() async throws -> AlohaPluginWebSessionResult {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        for cookie in request.cookies {
            guard let name = cookie["name"], let value = cookie["value"] else { continue }
            var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .path: cookie["path"] ?? "/"]
            properties[.domain] = cookie["domain"] ?? request.url.host ?? ""
            if let made = HTTPCookie(properties: properties) { await store.setCookie(made) }
        }
        return try await withCheckedThrowingContinuation { continuation in
            guard !finished else { return continuation.resume(throwing: CancellationError()) }
            self.continuation = continuation
            webView.load(URLRequest(url: request.url))
            watchCookies()
        }
    }

    func cancel() { finish(.failure(CancellationError())) }

    func finish(_ result: Result<AlohaPluginWebSessionResult, Error>) {
        guard !finished else { return }
        finished = true
        cookieWatch?.cancel()
        webView.stopLoading()
        continuation?.resume(with: result)
        continuation = nil
    }

    /// `address` is where the page was heading when it matched; that load never starts.
    func complete(at address: String? = nil) {
        guard !finished else { return }
        let url = address ?? webView.url?.absoluteString ?? request.url.absoluteString
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            let list = cookies.map { cookie in
                ["name": cookie.name, "value": cookie.value, "domain": cookie.domain, "path": cookie.path]
            }
            Task { @MainActor in self?.finish(.success(AlohaPluginWebSessionResult(url: url, cookies: list))) }
        }
    }

    // MARK: WKNavigationDelegate

    nonisolated func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let address = navigationAction.request.url?.absoluteString ?? ""
        let reached = await MainActor.run { request.finishURLPrefixes.contains { !$0.isEmpty && address.hasPrefix($0) } }
        if reached {
            await MainActor.run { complete(at: address) }
            return .cancel
        }
        return .allow
    }

    nonisolated func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Task { @MainActor in
            address = webView.url?.host ?? ""
            isLoading = true
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in isLoading = false }
    }

    // MARK: WKUIDelegate

    /// Sign-in with another service opens a window; there is only this one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, action.request.url?.scheme == "https" { webView.load(action.request) }
        return nil
    }

    // MARK: Cookies

    /// Looks for the cookie that ends the sign-in while the page is open. Not a
    /// `WKHTTPCookieStoreObserver`: on NetEase's sign-in page WebKit never
    /// called it although cookies were set, and the page stayed up after the
    /// user had signed in. (Coda 0.1.7 PluginInterface.swift:174-195.)
    private func watchCookies() {
        guard !request.finishCookies.isEmpty else { return }
        cookieWatch = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let store = self?.webView.configuration.websiteDataStore.httpCookieStore else { return }
                let cookies = await store.allCookies()
                guard let self, !self.finished else { return }
                guard cookies.contains(where: { !$0.value.isEmpty && self.request.finishCookies.contains($0.name) }) else { continue }
                // The reply's other cookies arrive one by one.
                try? await Task.sleep(for: .milliseconds(400))
                return self.complete()
            }
        }
    }
}

struct AlohaPluginWebSessionView: View {
    @ObservedObject var session: AlohaPluginWebSession

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title).font(.headline)
                    Text(session.address.isEmpty ? String(format: L.string("plugin.webSession.openedBy"), session.pluginName) : session.address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if session.isLoading { ProgressView().controlSize(.small) }
                Button(L.string("plugin.cancel")) { session.cancel() }
                if let finish = session.request.finishButton { Button(finish) { session.complete() }.bold() }
            }
            .padding(16)
            AlohaPluginWebBrowser(webView: session.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct AlohaPluginWebBrowser: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Hosts plugin pages on the main window.
struct AlohaPluginInterfaceHost: ViewModifier {
    @ObservedObject private var interface = AlohaPluginInterface.shared
    @ObservedObject private var toasts = AlohaPluginToastCenter.shared

    func body(content: Content) -> some View {
        content
            .onAppear { interface.install() }
            .sheet(item: Binding(get: { interface.webSession.flatMap { $0.isOverSignIn ? nil : $0 } },
                                 set: { if $0 == nil, interface.webSession?.isOverSignIn == false { interface.webSession?.cancel() } })) { session in
                AlohaPluginWebSessionView(session: session)
                    .interactiveDismissDisabled()
            }
            .overlay(alignment: .top) {
                if let toast = toasts.current {
                    AlohaPluginToastView(toast: toast)
                        .frame(maxWidth: 460)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.35), value: toasts.current)
    }
}


// MARK: - Toasts (Coda AccountStore.swift:441-470, MainWindow.swift:1190-1203)

struct AlohaPluginToast: Identifiable, Equatable {
    let id = UUID()
    let message: String
}

@MainActor
final class AlohaPluginToastCenter: ObservableObject {
    static let shared = AlohaPluginToastCenter()

    @Published var current: AlohaPluginToast?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func show(_ message: String) {
        current = AlohaPluginToast(message: message)
        dismissTask?.cancel()
        dismissTask = Task {
            let lines = message.split(separator: "\n").count
            try? await Task.sleep(for: .seconds(min(3 + 1.5 * Double(max(0, lines - 1)), 9)))
            guard !Task.isCancelled else { return }
            current = nil
        }
    }
}

private struct AlohaPluginToastView: View {
    let toast: AlohaPluginToast

    var body: some View {
        Text(toast.message)
            .font(.system(size: 12.5, weight: .medium))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .glassSurface(.regular, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
    }
}

extension View {
    func alohaPluginInterfaceHost() -> some View {
        modifier(AlohaPluginInterfaceHost())
    }
}

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The app's file picker: every file or folder pick goes through one of these
/// instead of a view's own `.fileImporter` (SwiftUI mixes several up in one
/// hierarchy). Host it once per screen with `.alohaFilePickerHost(_:)`.
///
/// On iOS it presents `UIDocumentPickerViewController` directly: SwiftUI's
/// `fileImporter` on iOS 26+ can leave a script file unselectable, while the
/// UIKit picker with `.item`, multiple selection (which adds the 打开 button)
/// and `asCopy` lets any file be picked and read after the picker closes.
/// Folder picks use multiple selection too, but never `asCopy`.
/// (iOS only here; Coda's macOS `fileImporter` branch is dropped.)
@MainActor
final class AlohaFilePicker: ObservableObject {
    struct Request {
        let allowedContentTypes: [UTType]
        /// Copy picked files into the app's sandbox (files only, never folders).
        let asCopy: Bool
        let allowsMultipleSelection: Bool
        let completion: @MainActor (Result<[URL], Error>) -> Void
    }

    @Published var isPresented = false
    @Published private(set) var request: Request?

    func present(_ allowedContentTypes: [UTType], asCopy: Bool = false, allowsMultipleSelection: Bool = false,
                 completion: @escaping @MainActor (Result<[URL], Error>) -> Void) {
        let request = Request(allowedContentTypes: allowedContentTypes, asCopy: asCopy,
                              allowsMultipleSelection: allowsMultipleSelection, completion: completion)
        presentDocumentPicker(request)
    }

    fileprivate func finish(_ result: Result<[URL], Error>) {
        guard let request else { return }
        self.request = nil
        // Let the picker finish dismissing first: an alert presented while it
        // is still on screen is dropped, leaving the pick with no feedback.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            request.completion(result)
        }
    }

    /// The picker holds its delegate weakly.
    private var pickerDelegate: PickerDelegate?

    private func presentDocumentPicker(_ request: Request) {
        guard let presenter = Self.topViewController() else {
            request.completion(.failure(CocoaError(.fileReadUnknown)))
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: request.allowedContentTypes,
                                                    asCopy: request.asCopy)
        picker.allowsMultipleSelection = request.allowsMultipleSelection
        let delegate = PickerDelegate { [weak self] urls in
            guard let self else { return }
            self.pickerDelegate = nil
            if let urls { self.finish(.success(urls)) } else { self.request = nil }
        }
        pickerDelegate = delegate
        picker.delegate = delegate
        self.request = request
        presenter.present(picker, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    private final class PickerDelegate: NSObject, UIDocumentPickerDelegate {
        /// The picked URLs, or nil when cancelled.
        let onFinish: @MainActor ([URL]?) -> Void
        init(onFinish: @escaping @MainActor ([URL]?) -> Void) { self.onFinish = onFinish }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            MainActor.assumeIsolated { onFinish(urls) }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            MainActor.assumeIsolated { onFinish(nil) }
        }
    }
}

private struct AlohaFilePickerHost: ViewModifier {
    @ObservedObject var importer: AlohaFilePicker

    func body(content: Content) -> some View {
        content.environmentObject(importer)
    }
}

extension View {
    /// Hands `picker` to descendants as an environment object.
    func alohaFilePickerHost(_ picker: AlohaFilePicker) -> some View {
        modifier(AlohaFilePickerHost(importer: picker))
    }
}
