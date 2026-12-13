import Combine
import CommonCrypto
import Compression
import CryptoKit
import Foundation
import JavaScriptCore
import Security

// MARK: - Platform plugins (.codaplugin) — Coda 0.1.6-beta4 format
//
// Jack correction (2026-12-12): Coda's plugin is a PLATFORM
// plugin (.codaplugin), not an LX音源. 音源是音源，不是插件.
// A music platform appears only after its plugin is installed.
//
// Package format, read from the five shipped packages
// (devhunk/Coda 0.1.6-beta4: netease/qq/kugou/qishui/
// bodian.codaplugin — each a zip of plugin.json + index.js):
// - plugin.json: {coda:1, id, name{zh-Hans,en}, version,
//   author, description, main:"index.js", host:">=0.1.0",
//   permissions:[net,storage,secrets,files.pick|ui.web],
//   hosts:[*.music.163.com,...], secrets:[session,...],
//   sources:[{id,name,shortName,mark{palette},requires:
//   ["auth@1","search@1",...]}]}
// - index.js: CommonJS; `module.exports.activate = function
//   (coda) {...}` registers one source via
//   `coda.sources.register({id, capabilities:{'auth@1':{
//   createQr([channel]) -> {key,url,prompt}, checkLogin(key)
//   -> {status:waiting|scanned|expired|confirmed|error,
//   credentials, nickname}, cancelQr, restoreSession,
//   logout, revoke, getProfile}, 'search@1':{...}, ...}})`.
//
// Host API surface used by the five packages (grep of their
// index.js): coda.net.fetch/upload/cookies.{get,list,clear},
// coda.storage.{get,set}, coda.secrets.{get,set,legacy},
// coda.codec.{utf8,base64,hex}.{encode,decode},
// coda.codec.concat, coda.codec.zlib.deflate,
// coda.crypto.{md5,sha1,sha256,aes.{encrypt,decrypt},
// rsa.encrypt,randomBytes,uuid}, coda.sources.{register,
// error}, coda.log.warn, coda.device.platform,
// coda.files.describe, coda.decrypt.lyrics.
//
// The Coda host loader source is NOT open (0.1.6-beta4 ships
// only packages + a Mac app), so this runtime is inferred
// from the packages themselves. Gaps, stated: coda.decrypt
// .lyrics (qrc/krc) and coda.files.describe throw
// unsupported; ui.web / files.pick permissions have no host
// UI yet; capability calls beyond auth@1 are exposed through
// `call` but Aloha's search/playback do not consume platform
// plugins yet.

struct AlohaPlatformPlugin: Identifiable, Equatable {
    let id: String
    let name: String
    let version: String
    let author: String
    let description: String
    let permissions: [String]
    let hosts: [String]
    let capabilities: [String]
    var enabled: Bool
    let directory: URL

    var mainFile: URL { directory.appendingPathComponent("index.js") }
}

/// Parsed-but-not-installed package for the install-confirm
/// sheet （安装插件 / 安装并启用 / 仅安装，暂不启用）.
struct AlohaPluginPreview: Identifiable {
    struct Source: Identifiable {
        let id: String
        let name: String
        let requires: [String]
    }
    let id = UUID()
    let pluginID: String
    let name: String
    let version: String
    let author: String
    let description: String
    let permissions: [String]
    let hosts: [String]
    let secrets: [String]
    let sources: [Source]
    let filename: String
    let data: Data
}

enum AlohaPlatformPluginError: LocalizedError {
    case invalidPackage(String)
    case network(String)
    case plugin(String)

    var errorDescription: String? {
        switch self {
        case .invalidPackage(let m), .network(let m), .plugin(let m): return m
        }
    }
}

// MARK: Minimal zip reader (stored + deflate)

enum AlohaZipReader {
    static func entries(_ data: Data) throws -> [String: Data] {
        // End of central directory: scan back for PK\x05\x06.
        let bytes = [UInt8](data)
        guard bytes.count > 22 else { throw AlohaPlatformPluginError.invalidPackage("not a zip") }
        var eocd: Int?
        var i = bytes.count - 22
        while i >= 0 {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                eocd = i; break
            }
            i -= 1
        }
        guard let eocd else { throw AlohaPlatformPluginError.invalidPackage("not a zip") }
        func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        let count = u16(eocd + 10)
        var offset = u32(eocd + 16)
        var out: [String: Data] = [:]
        for _ in 0..<count {
            guard offset + 46 <= bytes.count, u32(offset) == 0x02014B50 else { break }
            let method = u16(offset + 10)
            let compressedSize = u32(offset + 20)
            let nameLength = u16(offset + 28)
            let extraLength = u16(offset + 30)
            let commentLength = u16(offset + 32)
            let localOffset = u32(offset + 42)
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            offset += 46 + nameLength + extraLength + commentLength
            guard localOffset + 30 <= bytes.count, u32(localOffset) == 0x04034B50 else { continue }
            let dataStart = localOffset + 30 + u16(localOffset + 26) + u16(localOffset + 28)
            guard dataStart + compressedSize <= bytes.count else { continue }
            let raw = Data(bytes[dataStart..<(dataStart + compressedSize)])
            switch method {
            case 0: out[name] = raw
            case 8:
                if let inflated = inflate(raw) { out[name] = inflated }
            default: continue
            }
        }
        return out
    }

    private static func inflate(_ data: Data) -> Data? {
        var stream = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
                                        dst_size: 0, src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
                                        src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK
        else { return nil }
        defer { compression_stream_destroy(&stream) }
        var output = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            stream.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress!
            stream.src_size = data.count
            while true {
                let status = chunk.withUnsafeMutableBufferPointer { buf -> compression_status in
                    stream.dst_ptr = buf.baseAddress!
                    stream.dst_size = buf.count
                    return compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                }
                output.append(contentsOf: chunk.prefix(chunk.count - stream.dst_size))
                if status == COMPRESSION_STATUS_END { return output }
                if status != COMPRESSION_STATUS_OK { return nil }
            }
        }
    }
}

// MARK: Store

@MainActor
final class AlohaPlatformPluginStore: ObservableObject {
    static let shared = AlohaPlatformPluginStore()

    @Published private(set) var plugins: [AlohaPlatformPlugin] = []

    private var runtimes: [String: AlohaPlatformPluginRuntime] = [:]

    static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Aloha/PlatformPlugins", isDirectory: true)
    }

    private init() { reload() }

    var enabledPlugins: [AlohaPlatformPlugin] { plugins.filter(\.enabled) }
    func plugin(id: String) -> AlohaPlatformPlugin? { plugins.first { $0.id == id } }
    func isInstalled(_ id: String) -> Bool { plugin(id: id)?.enabled == true }

    func reload() {
        let fm = FileManager.default
        let root = Self.rootDirectory
        let enabled = Set(UserDefaults.standard.stringArray(forKey: "aloha.platformPlugins.enabled") ?? [])
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        plugins = dirs.compactMap { dir -> AlohaPlatformPlugin? in
            guard let manifest = try? Data(contentsOf: dir.appendingPathComponent("plugin.json")),
                  let parsed = Self.parseManifest(manifest, directory: dir, enabled: enabled.contains(dir.lastPathComponent))
            else { return nil }
            return parsed
        }.sorted { $0.id < $1.id }
    }

    private static func parseManifest(_ data: Data, directory: URL, enabled: Bool) -> AlohaPlatformPlugin? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["coda"] as? NSNumber)?.intValue == 1,
              let id = json["id"] as? String, !id.isEmpty,
              id == directory.lastPathComponent else { return nil }
        let lang = Locale.current.language.languageCode?.identifier == "zh" ? "zh-Hans" : "en"
        func localized(_ key: String) -> String {
            if let dict = json[key] as? [String: String] {
                return dict[lang] ?? dict["zh-Hans"] ?? dict["en"] ?? id
            }
            return json[key] as? String ?? id
        }
        let sources = json["sources"] as? [[String: Any]] ?? []
        let requires = sources.first?["requires"] as? [String] ?? []
        return AlohaPlatformPlugin(
            id: id, name: localized("name"),
            version: json["version"] as? String ?? "",
            author: json["author"] as? String ?? "",
            description: localized("description"),
            permissions: json["permissions"] as? [String] ?? [],
            hosts: json["hosts"] as? [String] ?? [],
            capabilities: requires, enabled: enabled, directory: directory)
    }

    /// Parse a .codaplugin package for the install-confirm
    /// sheet without installing anything.
    func preview(data: Data, filename: String) throws -> AlohaPluginPreview {
        let entries = try AlohaZipReader.entries(data)
        func entry(_ suffix: String) -> Data? {
            entries.first { $0.key == suffix || $0.key.hasSuffix("/" + suffix) }?.value
        }
        guard let manifestData = entry("plugin.json") else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.noManifest"))
        }
        guard let json = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              (json["coda"] as? NSNumber)?.intValue == 1,
              let id = json["id"] as? String,
              id.range(of: "^[a-zA-Z0-9._-]+$", options: .regularExpression) != nil else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.badManifest"))
        }
        let main = json["main"] as? String ?? "index.js"
        guard entry(main) != nil else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.noMain"))
        }
        let lang = Locale.current.language.languageCode?.identifier == "zh" ? "zh-Hans" : "en"
        func localized(_ value: Any?) -> String {
            if let dict = value as? [String: String] {
                return dict[lang] ?? dict["zh-Hans"] ?? dict["en"] ?? ""
            }
            return value as? String ?? ""
        }
        let sources = (json["sources"] as? [[String: Any]] ?? []).map { source in
            AlohaPluginPreview.Source(
                id: source["id"] as? String ?? id,
                name: localized(source["name"]),
                requires: source["requires"] as? [String] ?? [])
        }
        return AlohaPluginPreview(
            pluginID: id,
            name: localized(json["name"]).isEmpty ? id : localized(json["name"]),
            version: json["version"] as? String ?? "",
            author: json["author"] as? String ?? "",
            description: localized(json["description"]),
            permissions: json["permissions"] as? [String] ?? [],
            hosts: json["hosts"] as? [String] ?? [],
            secrets: json["secrets"] as? [String] ?? [],
            sources: sources, filename: filename, data: data)
    }

    /// Install a .codaplugin package (zip of plugin.json +
    /// index.js). Validates the manifest and that activate()
    /// registers a source. `enable` false = 仅安装，暂不启用.
    func install(data: Data, enable: Bool = true) async throws -> AlohaPlatformPlugin {
        let entries = try AlohaZipReader.entries(data)
        func entry(_ suffix: String) -> Data? {
            entries.first { $0.key == suffix || $0.key.hasSuffix("/" + suffix) }?.value
        }
        guard let manifestData = entry("plugin.json") else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.noManifest"))
        }
        guard let json = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              (json["coda"] as? NSNumber)?.intValue == 1,
              let id = json["id"] as? String,
              id.range(of: "^[a-zA-Z0-9._-]+$", options: .regularExpression) != nil else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.badManifest"))
        }
        let main = json["main"] as? String ?? "index.js"
        guard let script = entry(main) else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.noMain"))
        }
        let dir = Self.rootDirectory.appendingPathComponent(id, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try manifestData.write(to: dir.appendingPathComponent("plugin.json"), options: .atomic)
        try script.write(to: dir.appendingPathComponent("index.js"), options: .atomic)
        runtimes[id] = nil
        setEnabled(id, true)
        reload()
        guard let installed = plugin(id: id) else {
            throw AlohaPlatformPluginError.invalidPackage(L.string("plugin.error.badManifest"))
        }
        // Verify the plugin actually activates and registers.
        do {
            _ = try await runtime(for: installed).registeredCapabilities()
        } catch {
            remove(installed)
            throw error
        }
        if !enable {
            setEnabled(id, false)
            return plugin(id: id) ?? installed
        }
        return installed
    }

    func install(url: URL) async throws -> AlohaPlatformPlugin {
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AlohaPlatformPluginError.network(String(format: L.string("accounts.error.http"), http.statusCode))
        }
        return try await install(data: data)
    }

    func setEnabled(_ id: String, _ on: Bool) {
        var enabled = Set(UserDefaults.standard.stringArray(forKey: "aloha.platformPlugins.enabled") ?? [])
        if on { enabled.insert(id) } else { enabled.remove(id); runtimes[id] = nil }
        UserDefaults.standard.set(Array(enabled), forKey: "aloha.platformPlugins.enabled")
        reload()
    }

    func remove(_ plugin: AlohaPlatformPlugin) {
        runtimes[plugin.id] = nil
        setEnabled(plugin.id, false)
        try? FileManager.default.removeItem(at: plugin.directory)
        reload()
    }

    func runtime(for plugin: AlohaPlatformPlugin) -> AlohaPlatformPluginRuntime {
        if let existing = runtimes[plugin.id] { return existing }
        let runtime = AlohaPlatformPluginRuntime(plugin: plugin)
        runtimes[plugin.id] = runtime
        return runtime
    }
}

// MARK: Runtime (JavaScriptCore host)

final class AlohaPlatformPluginRuntime: @unchecked Sendable {
    let plugin: AlohaPlatformPlugin
    private let queue = DispatchQueue(label: "aloha.platform-plugin")
    private var context: JSContext?
    private var activationError: Error?
    private var cookieJar: [String: [String: String]] = [:] // host -> name -> value

    init(plugin: AlohaPlatformPlugin) { self.plugin = plugin }

    /// Capability keys the plugin registered (activates lazily).
    func registeredCapabilities() async throws -> [String] {
        let json = try await evaluate("__alohaCapabilities()")
        return (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }

    /// Call a capability method, e.g. auth@1.createQr.
    /// Arguments/results cross as JSON.
    func call(capability: String, method: String, arguments: [Any] = []) async throws -> Any? {
        let argsJSON = String(decoding: try JSONSerialization.data(withJSONObject: arguments), as: UTF8.self)
        let script = "__alohaCall(\(Self.jsString(capability)), \(Self.jsString(method)), \(Self.jsString(argsJSON)))"
        let json = try await evaluate(script)
        if json == "null" || json.isEmpty { return nil }
        return try JSONSerialization.jsonObject(with: Data(json.utf8))
    }

    private static func jsString(_ value: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [value])
        return String(decoding: data, as: UTF8.self).dropFirst().dropLast().description
    }

    private func evaluate(_ script: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let context = try self.ensureContext()
                    guard let promise = context.evaluateScript(script) else {
                        throw AlohaPlatformPluginError.plugin(self.context?.exception?.toString() ?? "JS error")
                    }
                    let resolve: @convention(block) (JSValue) -> Void = { value in
                        continuation.resume(returning: value.isUndefined || value.isNull ? "null" : value.toString() ?? "null")
                    }
                    let reject: @convention(block) (JSValue) -> Void = { value in
                        let message = value.objectForKeyedSubscript("message")?.toString() ?? value.toString() ?? "plugin error"
                        continuation.resume(throwing: AlohaPlatformPluginError.plugin(message))
                    }
                    promise.invokeMethod("then", withArguments: [resolve, reject])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func ensureContext() throws -> JSContext {
        if let context { return context }
        if let activationError { throw activationError }
        do {
            let context = JSContext()!
            context.exceptionHandler = { _, exception in
                NSLog("Aloha platform plugin JS exception: %@", exception?.toString() ?? "?")
            }
            installHost(into: context)
            context.evaluateScript(Self.prelude)
            let script = try String(contentsOf: plugin.mainFile, encoding: .utf8)
            context.evaluateScript(script)
            if let exception = context.exception {
                throw AlohaPlatformPluginError.plugin(exception.toString() ?? "plugin load failed")
            }
            context.evaluateScript("__alohaActivate()")
            if let exception = context.exception {
                throw AlohaPlatformPluginError.plugin(exception.toString() ?? "plugin activate failed")
            }
            self.context = context
            return context
        } catch {
            activationError = error
            throw error
        }
    }

    // MARK: Host bridges

    private func hostAllowed(_ url: URL) -> Bool {
        guard plugin.permissions.contains("net"), let host = url.host?.lowercased() else { return false }
        return plugin.hosts.contains { pattern in
            let p = pattern.lowercased()
            if p.hasPrefix("*.") {
                let suffix = String(p.dropFirst(1))
                return host.hasSuffix(suffix) || host == String(p.dropFirst(2))
            }
            return host == p
        }
    }

    private func installHost(into context: JSContext) {
        let pluginID = plugin.id
        let storageFile = plugin.directory.appendingPathComponent("storage.json")
        let keychain = MusicServerKeychain(service: "aloha-plugin-\(pluginID)")

        let storageGet: @convention(block) (String) -> String? = { key in
            guard let data = try? Data(contentsOf: storageFile),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let value = json[key],
                  let encoded = try? JSONSerialization.data(withJSONObject: [value]) else { return nil }
            return String(decoding: encoded, as: UTF8.self)
        }
        let storageSet: @convention(block) (String, String?) -> Void = { key, json in
            var dict: [String: Any] = [:]
            if let data = try? Data(contentsOf: storageFile),
               let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                dict = existing
            }
            if let json, let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)) {
                dict[key] = value
            } else {
                dict[key] = nil
            }
            if let data = try? JSONSerialization.data(withJSONObject: dict) {
                try? data.write(to: storageFile, options: .atomic)
            }
        }
        context.setObject(storageGet, forKeyedSubscript: "__hostStorageGet" as NSString)
        context.setObject(storageSet, forKeyedSubscript: "__hostStorageSet" as NSString)

        let secretGet: @convention(block) (String) -> String? = { key in keychain.password(for: key) }
        let secretSet: @convention(block) (String, String?) -> Void = { key, value in
            try? keychain.setPassword(value, for: key)
        }
        context.setObject(secretGet, forKeyedSubscript: "__hostSecretGet" as NSString)
        context.setObject(secretSet, forKeyedSubscript: "__hostSecretSet" as NSString)

        let crypto: @convention(block) (String, String) -> String? = { op, payloadJSON in
            Self.crypto(op: op, payloadJSON: payloadJSON)
        }
        context.setObject(crypto, forKeyedSubscript: "__hostCrypto" as NSString)

        // __hostFetch(url, initJSON) -> Promise<JSON string>
        let fetch: @convention(block) (String, String) -> JSValue? = { [weak self] urlString, initJSON in
            guard let self, let context = self.context else { return nil }
            var resolveRef: JSValue?
            var rejectRef: JSValue?
            let executor: @convention(block) (JSValue, JSValue) -> Void = { resolve, reject in
                resolveRef = resolve; rejectRef = reject
            }
            let promise = context.objectForKeyedSubscript("Promise")?
                .construct(withArguments: [executor])
            self.performFetch(urlString: urlString, initJSON: initJSON) { result in
                self.queue.async {
                    switch result {
                    case .success(let json): resolveRef?.call(withArguments: [json])
                    case .failure(let error): rejectRef?.call(withArguments: [error.localizedDescription])
                    }
                }
            }
            return promise
        }
        context.setObject(fetch, forKeyedSubscript: "__hostFetch" as NSString)
    }

    private func performFetch(urlString: String, initJSON: String,
                              completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(.failure(AlohaPlatformPluginError.network("bad url"))); return
        }
        guard hostAllowed(url) else {
            completion(.failure(AlohaPlatformPluginError.network("host not permitted: \(url.host ?? "")"))); return
        }
        let initDict = (try? JSONSerialization.jsonObject(with: Data(initJSON.utf8))) as? [String: Any] ?? [:]
        var request = URLRequest(url: url)
        request.httpMethod = initDict["method"] as? String ?? "GET"
        if let headers = initDict["headers"] as? [String: String] {
            for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        }
        if let userAgent = initDict["userAgent"] as? String {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        if let bodyB64 = initDict["bodyB64"] as? String {
            request.httpBody = Data(base64Encoded: bodyB64)
        }
        if let timeout = (initDict["timeout"] as? NSNumber)?.doubleValue, timeout > 0 {
            request.timeoutInterval = timeout / 1000
        }
        let useCookies = (initDict["cookies"] as? NSNumber)?.boolValue ?? false
        if useCookies, let host = url.host, let jar = cookieJar[host], !jar.isEmpty,
           request.value(forHTTPHeaderField: "Cookie") == nil {
            request.setValue(jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "),
                             forHTTPHeaderField: "Cookie")
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: config, delegate: RedirectBlocker(
            manual: (initDict["redirect"] as? String) == "manual"), delegateQueue: nil)
        session.dataTask(with: request) { [weak self] data, response, error in
            defer { session.finishTasksAndInvalidate() }
            if let error { completion(.failure(error)); return }
            let http = response as? HTTPURLResponse
            var headers: [[String]] = []
            if let http {
                for (key, value) in http.allHeaderFields {
                    headers.append(["\(key)".lowercased(), "\(value)"])
                }
            }
            if useCookies, let self, let host = url.host {
                for header in headers where header[0] == "set-cookie" {
                    let pair = header[1].split(separator: ";").first ?? ""
                    let parts = pair.split(separator: "=", maxSplits: 1)
                    if parts.count == 2 {
                        self.cookieJar[host, default: [:]][String(parts[0]).trimmingCharacters(in: .whitespaces)] =
                            String(parts[1])
                    }
                }
            }
            let payload: [String: Any] = [
                "status": http?.statusCode ?? 0,
                "headers": headers,
                "bodyB64": (data ?? Data()).base64EncodedString(),
            ]
            let json = (try? JSONSerialization.data(withJSONObject: payload))
                .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            completion(.success(json))
        }.resume()
    }

    private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
        let manual: Bool
        init(manual: Bool) { self.manual = manual }
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(manual ? nil : request)
        }
    }

    // MARK: Crypto bridge (payload/result JSON, bytes as base64)

    private static func crypto(op: String, payloadJSON: String) -> String? {
        let payload = (try? JSONSerialization.jsonObject(with: Data(payloadJSON.utf8))) as? [String: Any] ?? [:]
        func bytes(_ key: String) -> Data {
            (payload[key] as? String).flatMap { Data(base64Encoded: $0) } ?? Data()
        }
        func result(_ data: Data) -> String {
            let json = try! JSONSerialization.data(withJSONObject: ["b64": data.base64EncodedString()])
            return String(decoding: json, as: UTF8.self)
        }
        switch op {
        case "md5": return result(Data(Insecure.MD5.hash(data: bytes("data"))))
        case "sha1": return result(Data(Insecure.SHA1.hash(data: bytes("data"))))
        case "sha256": return result(Data(CryptoKit.SHA256.hash(data: bytes("data"))))
        case "random":
            let count = (payload["count"] as? NSNumber)?.intValue ?? 0
            var data = Data(count: max(0, count))
            _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, count, $0.baseAddress!) }
            return result(data)
        case "aesEncrypt", "aesDecrypt":
            let mode = payload["mode"] as? String ?? "cbc"
            let padding = (payload["padding"] as? NSNumber)?.boolValue ?? true
            guard let out = aes(bytes("data"), key: bytes("key"), iv: bytes("iv"),
                                encrypt: op == "aesEncrypt", ecb: mode == "ecb", padding: padding)
            else { return nil }
            return result(out)
        case "rsaEncrypt":
            let padding = payload["padding"] as? String ?? "pkcs1"
            guard let out = rsaEncrypt(bytes("data"), keyData: bytes("key"), pkcs1: padding == "pkcs1")
            else { return nil }
            return result(out)
        case "zlibDeflate":
            guard let out = deflate(bytes("data")) else { return nil }
            return result(out)
        default: return nil
        }
    }

    private static func aes(_ data: Data, key: Data, iv: Data, encrypt: Bool, ecb: Bool, padding: Bool) -> Data? {
        var options: CCOptions = 0
        if padding { options |= CCOptions(kCCOptionPKCS7Padding) }
        if ecb { options |= CCOptions(kCCOptionECBMode) }
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var written = 0
        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES), options,
                                keyPtr.baseAddress, key.count,
                                ecb || iv.isEmpty ? nil : ivPtr.baseAddress,
                                dataPtr.baseAddress, data.count,
                                outPtr.baseAddress, outPtr.count, &written)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return out.prefix(written)
    }

    private static func rsaEncrypt(_ data: Data, keyData: Data, pkcs1: Bool) -> Data? {
        // keyData: DER SubjectPublicKeyInfo or raw PKCS#1.
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(keyData as CFData, attrs as CFDictionary, &error) else { return nil }
        let algorithm: SecKeyAlgorithm = pkcs1 ? .rsaEncryptionPKCS1 : .rsaEncryptionRaw
        guard SecKeyIsAlgorithmSupported(key, .encrypt, algorithm) else { return nil }
        return SecKeyCreateEncryptedData(key, algorithm, data as CFData, &error) as Data?
    }

    private static func deflate(_ data: Data) -> Data? {
        var stream = compression_stream(dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: 1)!,
                                        dst_size: 0, src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
                                        src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK
        else { return nil }
        defer { compression_stream_destroy(&stream) }
        var output = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            stream.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress!
            stream.src_size = data.count
            while true {
                let status = chunk.withUnsafeMutableBufferPointer { buf -> compression_status in
                    stream.dst_ptr = buf.baseAddress!
                    stream.dst_size = buf.count
                    return compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                }
                output.append(contentsOf: chunk.prefix(chunk.count - stream.dst_size))
                if status == COMPRESSION_STATUS_END { return output }
                if status != COMPRESSION_STATUS_OK { return nil }
            }
        }
    }

    // MARK: JS prelude: the `coda` host object

    private static let prelude = """
    'use strict';

    // JavaScriptCore has no atob/btoa/TextEncoder/TextDecoder.
    if (typeof btoa === 'undefined') {
      var __b64chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
      globalThis.btoa = function (bin) {
        var out = '';
        for (var i = 0; i < bin.length; i += 3) {
          var a = bin.charCodeAt(i), b = i + 1 < bin.length ? bin.charCodeAt(i + 1) : 0,
              c = i + 2 < bin.length ? bin.charCodeAt(i + 2) : 0;
          out += __b64chars[a >> 2] + __b64chars[((a & 3) << 4) | (b >> 4)] +
                 (i + 1 < bin.length ? __b64chars[((b & 15) << 2) | (c >> 6)] : '=') +
                 (i + 2 < bin.length ? __b64chars[c & 63] : '=');
        }
        return out;
      };
      globalThis.atob = function (text) {
        var clean = String(text).replace(/=+$/, ''), out = '', buffer = 0, bits = 0;
        for (var i = 0; i < clean.length; i++) {
          buffer = (buffer << 6) | __b64chars.indexOf(clean[i]); bits += 6;
          if (bits >= 8) { bits -= 8; out += String.fromCharCode((buffer >> bits) & 0xff); }
        }
        return out;
      };
    }
    if (typeof TextEncoder === 'undefined') {
      globalThis.TextEncoder = function () {};
      TextEncoder.prototype.encode = function (text) {
        var utf8 = unescape(encodeURIComponent(String(text)));
        var u8 = new Uint8Array(utf8.length);
        for (var i = 0; i < utf8.length; i++) u8[i] = utf8.charCodeAt(i);
        return u8;
      };
      globalThis.TextDecoder = function () {};
      TextDecoder.prototype.decode = function (bytes) {
        var u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
        var bin = '';
        for (var i = 0; i < u8.length; i += 0x8000) {
          bin += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000));
        }
        try { return decodeURIComponent(escape(bin)); } catch (_) { return bin; }
      };
    }
    var module = { exports: {} };
    var exports = module.exports;
    var __alohaRegistered = null;
    function __b64encode(bytes) {
      var bin = ''; var u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
      for (var i = 0; i < u8.length; i += 0x8000) {
        bin += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000));
      }
      return btoa(bin);
    }
    function __b64decode(text) {
      var bin = atob(text); var u8 = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
      return u8;
    }
    function __toBytes(value) {
      if (value instanceof Uint8Array) return value;
      if (value instanceof ArrayBuffer) return new Uint8Array(value);
      if (Array.isArray(value)) return new Uint8Array(value);
      return new TextEncoder().encode(String(value == null ? '' : value));
    }
    function __crypto(op, payload) {
      var out = __hostCrypto(op, JSON.stringify(payload));
      if (!out) throw new Error('crypto failed: ' + op);
      return __b64decode(JSON.parse(out).b64);
    }
    function __digest(op) {
      return function (data, output) {
        var bytes = __crypto(op, { data: __b64encode(__toBytes(data)) });
        if (output === 'bytes') return bytes;
        if (output === 'base64') return __b64encode(bytes);
        var hex = ''; bytes.forEach(function (b) { hex += b.toString(16).padStart(2, '0'); });
        return hex;
      };
    }
    function __aes(op) {
      return function (data, key, options) {
        options = options || {};
        var bytes = __crypto(op, {
          data: __b64encode(__toBytes(data)), key: __b64encode(__toBytes(key)),
          iv: options.iv ? __b64encode(__toBytes(options.iv)) : '',
          mode: options.mode || 'cbc', padding: options.padding !== false,
        });
        if (options.output === 'bytes') return bytes;
        if (options.output === 'hex') {
          var hex = ''; bytes.forEach(function (b) { hex += b.toString(16).padStart(2, '0'); });
          return hex;
        }
        if (options.output === 'utf8') return new TextDecoder().decode(bytes);
        return __b64encode(bytes);
      };
    }
    var coda = {
      device: { platform: 'ios' },
      log: { warn: function () {}, info: function () {}, error: function () {} },
      sources: {
        register: function (source) { __alohaRegistered = source; },
        error: function (code, message, details) {
          var e = new Error(message || code); e.code = code; e.details = details; return e;
        },
      },
      storage: {
        get: function (key, fallback) {
          var raw = __hostStorageGet(key);
          if (raw == null) return fallback;
          try { return JSON.parse(raw)[0]; } catch (_) { return fallback; }
        },
        set: function (key, value) {
          __hostStorageSet(key, value === undefined ? null : JSON.stringify(value));
        },
      },
      secrets: {
        get: function (key) { return __hostSecretGet(key); },
        set: function (key, value) { __hostSecretSet(key, value == null ? null : String(value)); },
        legacy: function (key) { return __hostSecretGet(key); },
      },
      codec: {
        utf8: {
          encode: function (text) { return new TextEncoder().encode(String(text)); },
          decode: function (bytes) { return new TextDecoder().decode(__toBytes(bytes)); },
        },
        base64: {
          encode: function (bytes) { return __b64encode(__toBytes(bytes)); },
          decode: function (text) { return __b64decode(String(text)); },
        },
        hex: {
          encode: function (bytes) {
            var hex = ''; __toBytes(bytes).forEach(function (b) { hex += b.toString(16).padStart(2, '0'); });
            return hex;
          },
          decode: function (text) {
            var clean = String(text).replace(/[^0-9a-fA-F]/g, '');
            if (clean.length % 2) clean = '0' + clean;
            var u8 = new Uint8Array(clean.length / 2);
            for (var i = 0; i < u8.length; i++) u8[i] = parseInt(clean.substr(i * 2, 2), 16);
            return u8;
          },
        },
        concat: function () {
          var parts = Array.prototype.slice.call(arguments).map(__toBytes);
          var total = parts.reduce(function (n, p) { return n + p.length; }, 0);
          var out = new Uint8Array(total); var offset = 0;
          parts.forEach(function (p) { out.set(p, offset); offset += p.length; });
          return out;
        },
        zlib: {
          deflate: function (bytes) { return __crypto('zlibDeflate', { data: __b64encode(__toBytes(bytes)) }); },
        },
      },
      crypto: {
        md5: __digest('md5'), sha1: __digest('sha1'), sha256: __digest('sha256'),
        aes: { encrypt: __aes('aesEncrypt'), decrypt: __aes('aesDecrypt') },
        rsa: {
          encrypt: function (data, key, options) {
            options = options || {};
            var keyBytes = typeof key === 'string'
              ? __b64decode(key.replace(/-----BEGIN [^-]+-----/g, '').replace(/-----END [^-]+-----/g, '').replace(/\\s+/g, ''))
              : __toBytes(key);
            var bytes = __crypto('rsaEncrypt', {
              data: __b64encode(__toBytes(data)), key: __b64encode(keyBytes),
              padding: options.padding || 'pkcs1',
            });
            if (options.output === 'bytes') return bytes;
            if (options.output === 'base64') return __b64encode(bytes);
            var hex = ''; bytes.forEach(function (b) { hex += b.toString(16).padStart(2, '0'); });
            return hex;
          },
        },
        randomBytes: function (count) { return __crypto('random', { count: count | 0 }); },
        uuid: function () {
          var b = __crypto('random', { count: 16 });
          b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
          var hex = ''; b.forEach(function (x) { hex += x.toString(16).padStart(2, '0'); });
          return hex.slice(0, 8) + '-' + hex.slice(8, 12) + '-' + hex.slice(12, 16) + '-' +
                 hex.slice(16, 20) + '-' + hex.slice(20);
        },
      },
      net: {
        fetch: function (url, init) { return __alohaFetch(url, init); },
        upload: function (url, init) { return __alohaFetch(url, init); },
        cookies: {
          get: function () { return null; },
          list: function () { return []; },
          clear: function () {},
        },
      },
      files: {
        describe: function () { return Promise.reject(new Error('files.pick unsupported')); },
      },
      decrypt: {
        lyrics: function () { throw new Error('lyrics decrypt unsupported'); },
      },
    };
    function __alohaFetch(url, init) {
      init = init || {};
      var body = init.body;
      var payload = {
        method: init.method || 'GET', headers: init.headers || {},
        userAgent: init.userAgent, cookies: init.cookies === true,
        timeout: init.timeout, redirect: init.redirect,
        bodyB64: body == null ? null : __b64encode(__toBytes(body)),
      };
      return __hostFetch(String(url), JSON.stringify(payload)).then(function (json) {
        var raw = JSON.parse(json);
        var bytes = __b64decode(raw.bodyB64 || '');
        var headerMap = {};
        (raw.headers || []).forEach(function (pair) {
          var k = String(pair[0]).toLowerCase();
          headerMap[k] = headerMap[k] ? headerMap[k] + ', ' + pair[1] : pair[1];
        });
        return {
          status: raw.status, ok: raw.status >= 200 && raw.status < 300,
          headers: {
            get: function (name) { return headerMap[String(name).toLowerCase()] || null; },
            getSetCookie: function () {
              return (raw.headers || []).filter(function (p) { return String(p[0]).toLowerCase() === 'set-cookie'; })
                .map(function (p) { return p[1]; });
            },
          },
          text: function () { return Promise.resolve(new TextDecoder().decode(bytes)); },
          json: function () { return Promise.resolve(JSON.parse(new TextDecoder().decode(bytes))); },
          bytes: function () { return Promise.resolve(bytes); },
        };
      });
    }
    function __alohaActivate() {
      if (typeof module.exports.activate !== 'function') throw new Error('plugin has no activate()');
      module.exports.activate(coda);
      if (!__alohaRegistered) throw new Error('plugin registered no source');
    }
    function __alohaCapabilities() {
      return Promise.resolve(JSON.stringify(Object.keys(__alohaRegistered.capabilities || {})));
    }
    function __alohaCall(capability, method, argsJSON) {
      var caps = __alohaRegistered.capabilities || {};
      var cap = caps[capability];
      if (!cap || typeof cap[method] !== 'function') {
        return Promise.reject(new Error('capability unavailable: ' + capability + '.' + method));
      }
      var args = JSON.parse(argsJSON);
      return Promise.resolve(cap[method].apply(null, args)).then(function (value) {
        return JSON.stringify(value === undefined ? null : value);
      });
    }
    """
}
