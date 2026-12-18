import Foundation
import JavaScriptCore
import CryptoKit

// MARK: - JavaScript spider client (type 3 `.js` sources)
//
// Runs a marked type 3 JavaScript spider in the system
// JavaScriptCore, following Yingxia's TVBox script
// environment (`ScriptAssets/tvbox/prelude.js`): the script
// hands the host a spider object (`__JS_SPIDER__`,
// `__jsEvalReturn()` or a default export, `SingleSpider.swift:11`)
// with `init/home/category/search/detail/play`, called the
// prelude `answer()` way — `home(true)` (+ `homeVod()`),
// `category(t, pg, true, {})`, `search(wd, false, pg)`,
// `detail(ids)`, `play(flag, id, [])`, and `init(ext)` (or
// `init({stype: 3, skey, ext})` for `__jsEvalReturn`).
// Host API mirrors the prelude: synchronous `req`/`fetch`
// answering `{code, headers, content, url}`, `http` as a
// promise of the same, `local.get/set/delete`, `console`/
// `log`, timers, `atob`/`btoa`, `base64Encode/Decode`,
// `md5X`, `joinUrl`, a small `URL`/`URLSearchParams`, and
// `localStorage` over `local`. Answers are read by the same
// native reader as type 1/4 (`MusicSpiderNativeClient.page`
// / `resolvePlayResult`), so search, shelves, collections
// and playback join the existing chains unchanged.
//
// Stated gaps against Yingxia: no bundled cheerio/pako/
// crypto-js/jsencrypt libraries and no ES module imports
// (scripts importing them fail plainly), no drpy rule
// engine (`var rule = {...}`), no `pdfh/pdfa/pd`, no proxy
// (`getProxy` answers Yingxia's own disabled `-1` form), no
// drive `ENV` sign-ins. Python/JAR/CatPawOpen/type 0 never
// reach here (`MusicSpiderRuntime.of`).
//
// Threading/sandbox: one JSContext on a serial queue, no
// file access, network only through the host `req` bridge
// (http/https, 20 s cap, 20 MB answer cap), script text
// capped at 20 MB, each call capped at 30 s — a timeout
// drops the session and the next call loads afresh.

public struct JSSpiderClient: MusicSpiderClient {
    public var site: MusicSpiderSite
    public var origin: URL
    public var parses: [MusicSpiderParseService]
    private let session: JSSpiderSession

    public init(site: MusicSpiderSite, origin: URL,
                parses: [MusicSpiderParseService] = []) {
        self.site = site
        self.origin = origin
        self.parses = parses
        self.session = JSSpiderSession(site: site, origin: origin)
    }

    private var reader: MusicSpiderNativeClient {
        MusicSpiderNativeClient(site: site, origin: origin, parses: parses)
    }

    public func home() async throws -> MusicSpiderPage {
        reader.page(try await session.call("home", []))
    }

    public func list(category: String?, query: String,
                     page: Int) async throws -> MusicSpiderPage {
        if !query.isEmpty {
            var json = try await session.call(
                "search", [query, false, String(page)])
            json["class"] = nil
            json["filters"] = nil
            return reader.page(json)
        }
        return reader.page(try await session.call(
            "category", [category ?? "", String(page), true, [String: String]()]))
    }

    public func detail(_ id: String) async throws -> MusicSpiderVideo {
        var json = try await session.call("detail", [id])
        if let list = json["list"] as? [[String: Any]] {
            json["list"] = list.map { item in
                var item = item
                if item["vod_id"] == nil { item["vod_id"] = id }
                return item
            }
        }
        guard let video = reader.page(json).videos.first else {
            throw SourceError.invalidResponse(
                "\(site.name): the script did not return video details.")
        }
        return video
    }

    public func playback(_ episode: MusicSpiderEpisode,
                         videoID: String) async throws -> ResolvedSourceStream {
        let result = try await session.call(
            "play", [episode.flag, episode.address, [String]()])
        return try await reader.resolvePlayResult(
            result, episode: episode, headers: site.header)
    }
}

/// One loaded script: context, serial queue, bridge state.
final class JSSpiderSession: @unchecked Sendable {
    private let site: MusicSpiderSite
    private let origin: URL
    private let queue = DispatchQueue(label: "com.aloha.jsspider")
    private var context: JSContext?
    private var loaded = false
    private var timers: [Double: DispatchWorkItem] = [:]
    private var timerSeq: Double = 0
    private let lock = NSLock()

    init(site: MusicSpiderSite, origin: URL) {
        self.site = site
        self.origin = origin
    }

    // MARK: Calls

    /// One spider method, answered as a JSON object. Arguments
    /// cross as JSON, exactly the prelude's shapes.
    func call(_ method: String, _ args: [Any]) async throws -> [String: Any] {
        let argsJSON = String(
            decoding: (try? JSONSerialization.data(withJSONObject: args))
                ?? Data("[]".utf8), as: UTF8.self)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do {
                    try ensureLoaded()
                    let text = try evaluateCall(method, argsJSON)
                    guard let data = text.data(using: .utf8),
                          let object = try? JSONSerialization.jsonObject(with: data)
                            as? [String: Any] else {
                        throw SourceError.invalidResponse(
                            "\(site.name): unreadable script answer")
                    }
                    if let message = object["__error"] as? String {
                        throw SourceError.invalidResponse(
                            "\(site.name): \(message)")
                    }
                    continuation.resume(returning: object)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Evaluates `__alohaCall(method, argsJSON)` and waits for
    /// its promise to settle into `__alohaResult`, polling on
    /// this queue so timers and microtasks can run between
    /// checks. 30 s cap; a timeout drops the session.
    private func evaluateCall(_ method: String, _ argsJSON: String) throws -> String {
        guard let context else {
            throw SourceError.invalidResponse("\(site.name): script not loaded")
        }
        context.evaluateScript(
            "__alohaResult = null; __alohaCall(\(Self.jsString(method)), \(Self.jsString(argsJSON)));")
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if let value = context.evaluateScript("__alohaResult"),
               !value.isNull, !value.isUndefined,
               let text = value.toString() {
                return text
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        dropSession()
        throw SourceError.invalidResponse(
            "\(site.name): the script did not answer in time")
    }

    private func dropSession() {
        context = nil
        loaded = false
        lock.lock()
        let pending = timers
        timers = [:]
        lock.unlock()
        pending.values.forEach { $0.cancel() }
    }

    // MARK: Loading

    private func ensureLoaded() throws {
        if loaded { return }
        guard let api = site.api,
              let scriptURL = URL(string: api, relativeTo: origin)?.absoluteURL,
              let scheme = scriptURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https", scriptURL.host != nil
        else {
            throw SourceError.invalidResponse(
                "\(site.name): invalid script address")
        }
        let data = try Self.fetch(scriptURL, headers: site.header,
                                  timeout: 20)
        guard data.count <= 20_000_000 else {
            throw SourceError.invalidResponse(
                "\(site.name): script over 20 MB")
        }
        var script = String(decoding: data, as: UTF8.self)
        if script.contains("var rule") || script.contains("let rule")
            || script.contains("const rule") {
            // A drpy rule needs a drpy engine beside it
            // (`SingleSpider.swift:5-6`); not run, not faked.
            throw SourceError.invalidResponse(
                "\(site.name): this is a drpy rule script, which Aloha does not embed yet.")
        }
        script = Self.transform(script)
        let context = JSContext()!
        context.exceptionHandler = { _, _ in }
        installBridge(context)
        context.evaluateScript(Self.prelude)
        context.evaluateScript(script)
        self.context = context
        let ext = site.ext ?? ""
        let initArgs = String(
            decoding: (try? JSONSerialization.data(
                withJSONObject: [ext, site.key])) ?? Data("[]".utf8),
            as: UTF8.self)
        let answer = try evaluateCall("__init", initArgs)
        if let data = answer.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data)
            as? [String: Any],
           let message = object["__error"] as? String {
            dropSession()
            throw SourceError.invalidResponse("\(site.name): \(message)")
        }
        loaded = true
    }

    /// ES module surface JavaScriptCore cannot parse, in the
    /// shapes Yingxia's QuickJS loader accepts: a default
    /// export becomes the spider, named exports are dropped,
    /// and imports fail plainly (no bundled libraries here).
    static func transform(_ script: String) -> String {
        var text = script
        text = text.replacingOccurrences(
            of: #"(?m)^[ \t]*import[^\n]*\n"#,
            with: "throw new Error('script imports are not supported');\n",
            options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"(?m)^[ \t]*export[ \t]+default[ \t]+"#,
            with: "globalThis.__defaultExport = ",
            options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"(?m)^[ \t]*export[ \t]*\{[^}]*\}[ \t]*;?[ \t]*\n"#,
            with: "", options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"(?m)^[ \t]*export[ \t]+(?=(async[ \t]+)?function|const|let|var|class)"#,
            with: "", options: .regularExpression)
        return text
    }

    static func jsString(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [text]))
            ?? Data("[\"\"]".utf8)
        let wrapped = String(decoding: data, as: UTF8.self)
        return String(wrapped.dropFirst().dropLast())
    }

    // MARK: Host bridge

    private func installBridge(_ context: JSContext) {
        let hostBlock: @convention(block) (String, String) -> String = { [weak self] op, arg in
            self?.answer(op, arg) ?? "null"
        }
        context.setObject(hostBlock, forKeyedSubscript: "__host" as NSString)
        let timerBlock: @convention(block) (JSValue, Double, Bool) -> Double = { [weak self] fn, ms, repeats in
            self?.schedule(fn: fn, milliseconds: ms, repeats: repeats) ?? 0
        }
        context.setObject(timerBlock, forKeyedSubscript: "__hostTimer" as NSString)
        let clearBlock: @convention(block) (Double) -> Void = { [weak self] id in
            self?.cancelTimer(id)
        }
        context.setObject(clearBlock, forKeyedSubscript: "__hostClearTimer" as NSString)
    }

    private func schedule(fn: JSValue, milliseconds: Double,
                          repeats: Bool) -> Double {
        lock.lock()
        timerSeq += 1
        let id = timerSeq
        lock.unlock()
        let delay = max(0, min(milliseconds, 60_000)) / 1000
        var item: DispatchWorkItem!
        item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            fn.call(withArguments: [])
            if repeats, !item.isCancelled {
                queue.asyncAfter(deadline: .now() + delay, execute: item)
            }
        }
        lock.lock()
        timers[id] = item
        lock.unlock()
        queue.asyncAfter(deadline: .now() + delay, execute: item)
        return id
    }

    private func cancelTimer(_ id: Double) {
        lock.lock()
        let item = timers.removeValue(forKey: id)
        lock.unlock()
        item?.cancel()
    }

    private func answer(_ op: String, _ arg: String) -> String {
        switch op {
        case "http":
            return Self.httpAnswer(arg, siteHeaders: site.header)
        case "local":
            guard let parts = try? JSONDecoder().decode(
                    [String].self, from: Data(arg.utf8)),
                  parts.count >= 3 else { return "" }
            let key = "aloha.jsspider.\(site.key).\(parts[1]).\(parts[2])"
            switch parts[0] {
            case "get":
                return UserDefaults.standard.string(forKey: key) ?? ""
            case "set":
                UserDefaults.standard.set(
                    parts.count > 3 ? parts[3] : "", forKey: key)
                return ""
            case "delete":
                UserDefaults.standard.removeObject(forKey: key)
                return ""
            default:
                return ""
            }
        case "encode":
            return Data(arg.utf8).base64EncodedString()
        case "decode":
            return Data(base64Encoded: arg)
                .map { String(decoding: $0, as: UTF8.self) } ?? ""
        case "md5":
            return Insecure.MD5.hash(data: Data(arg.utf8))
                .map { String(format: "%02x", $0) }.joined()
        case "log":
            return ""
        default:
            return "null"
        }
    }

    /// Synchronous HTTP for scripts, which call `req` without
    /// awaiting (Yingxia `ScriptHTTP.perform`): runs on the
    /// session queue, answers `{code, headers, content, url}`
    /// or `{code: 0, failed, host}`.
    static func httpAnswer(_ json: String,
                           siteHeaders: [String: String]) -> String {
        func encode(_ object: [String: Any]) -> String {
            (try? JSONSerialization.data(withJSONObject: object))
                .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        }
        guard let payload = try? JSONSerialization.jsonObject(
                with: Data(json.utf8)) as? [String: Any],
              let address = payload["url"] as? String,
              let url = URL(string: address),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil
        else {
            return encode(["code": 0, "headers": [:], "content": "",
                           "failed": "invalid address", "host": ""])
        }
        var headers = siteHeaders
        if let given = payload["headers"] as? [String: Any] {
            headers.merge(given.compactMapValues { $0 as? String }) { _, new in new }
        }
        let timeout = min(20, max(1, (payload["timeout"] as? NSNumber)?
            .doubleValue ?? 20_000) / 1000)
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = (payload["method"] as? String) ?? "GET"
        request.setValue(MusicSpiderNativeClient.userAgent,
                         forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if let body = payload["body"] as? String {
            request.httpBody = Data(body.utf8)
        } else if let base64 = payload["bodyBase64"] as? String {
            request.httpBody = Data(base64Encoded: base64)
        }
        let semaphore = DispatchSemaphore(value: 0)
        var answer: [String: Any] = ["code": 0, "headers": [:],
                                      "content": "", "url": address,
                                      "failed": "request failed",
                                      "host": url.host ?? ""]
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse {
                var fields: [String: String] = [:]
                for (key, value) in http.allHeaderFields {
                    fields[String(describing: key)] = String(describing: value)
                }
                let body = data ?? Data()
                if body.count > 20_000_000 {
                    answer = ["code": http.statusCode, "headers": fields,
                              "content": "", "url": http.url?.absoluteString ?? address,
                              "failed": "answer over 20 MB",
                              "host": url.host ?? ""]
                } else if (payload["binary"] as? Bool) == true {
                    answer = ["code": http.statusCode, "headers": fields,
                              "content": "", "base64": body.base64EncodedString(),
                              "url": http.url?.absoluteString ?? address]
                } else {
                    answer = ["code": http.statusCode, "headers": fields,
                              "content": String(decoding: body, as: UTF8.self),
                              "url": http.url?.absoluteString ?? address]
                }
            }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            task.cancel()
        }
        return encode(answer)
    }

    static func fetch(_ url: URL, headers: [String: String],
                      timeout: TimeInterval) throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(MusicSpiderNativeClient.userAgent,
                         forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Data, Error> = .failure(
            SourceError.invalidResponse("script download failed"))
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                result = .failure(SourceError.invalidResponse(
                    "script download: HTTP \(http.statusCode)"))
            } else if let data {
                result = .success(data)
            } else if let error {
                result = .failure(error)
            }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            task.cancel()
            throw SourceError.invalidResponse("script download timed out")
        }
        return try result.get()
    }

    // MARK: Prelude (Yingxia tvbox prelude, the parts above)

    static let prelude = #"""
    globalThis.global = globalThis; globalThis.window = globalThis; globalThis.self = globalThis;
    var __alohaResult = null;
    var __spider = null;
    function __request(address, options) {
        options = options || {};
        var headers = {};
        var given = options.headers || options.header || {};
        for (var k in given) headers[k] = String(given[k]);
        var body = options.body;
        if (options.data != null) {
            if (options.postType === 'json') { body = JSON.stringify(options.data); headers['Content-Type'] = headers['Content-Type'] || 'application/json'; }
            else { body = new URLSearchParams(options.data).toString(); headers['Content-Type'] = headers['Content-Type'] || 'application/x-www-form-urlencoded'; }
        }
        var payload = { url: String(address), method: String(options.method || 'GET').toUpperCase(),
            headers: headers, body: body == null ? null : String(body),
            bodyBase64: options.bodyBase64 == null ? null : String(options.bodyBase64),
            timeout: Number(options.timeout || 20000),
            binary: options.buffer === 1 || options.buffer === 2 || options.buffer === 3 };
        var answer = JSON.parse(__host('http', JSON.stringify(payload)));
        var content = answer.content == null ? '' : answer.content;
        if (answer.base64 != null) {
            if (options.buffer === 2) content = answer.base64;
            else { var bytes = __base64ToBytes(answer.base64); content = options.buffer === 1 ? Array.from(bytes) : bytes; }
        }
        var response = { code: answer.code, headers: answer.headers || {}, content: content, url: answer.url };
        if (typeof options.complete === 'function') options.complete(response);
        return response;
    }
    var __alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    function __bytesToBase64(bytes) {
        var out = '';
        for (var i = 0; i < bytes.length; i += 3) {
            var a = bytes[i], b = bytes[i + 1], c = bytes[i + 2];
            out += __alphabet[a >> 2] + __alphabet[((a & 3) << 4) | ((b || 0) >> 4)]
                + (b === undefined ? '=' : __alphabet[((b & 15) << 2) | ((c || 0) >> 6)])
                + (c === undefined ? '=' : __alphabet[c & 63]);
        }
        return out;
    }
    function __base64ToBytes(text) {
        var clean = String(text).replace(/[^A-Za-z0-9+/]/g, '');
        var out = [];
        var bits = 0, value = 0;
        for (var i = 0; i < clean.length; i++) {
            value = (value << 6) | __alphabet.indexOf(clean[i]); bits += 6;
            if (bits >= 8) { bits -= 8; out.push((value >> bits) & 255); }
        }
        return new Uint8Array(out);
    }
    function __utf8Bytes(text) { return __base64ToBytes(__host('encode', String(text))); }
    var __local = {
        get: function (group, key) { return __host('local', JSON.stringify(['get', String(group), String(key)])) || ''; },
        set: function (group, key, value) { __host('local', JSON.stringify(['set', String(group), String(key), String(value)])); },
        delete: function (group, key) { __host('local', JSON.stringify(['delete', String(group), String(key)])); }
    };
    function __log() {
        var parts = [];
        for (var i = 0; i < arguments.length; i++) {
            var v = arguments[i];
            parts.push(typeof v === 'string' ? v : (function () { try { return JSON.stringify(v); } catch (e) { return String(v); } })());
        }
        __host('log', parts.join(' '));
    }
    function URLSearchParams(init) {
        this._list = [];
        if (typeof init === 'string') {
            var parts = init.replace(/^\?/, '').split('&');
            for (var i = 0; i < parts.length; i++) {
                if (!parts[i]) continue;
                var at = parts[i].indexOf('=');
                var dec = function (s) { try { return decodeURIComponent(s.replace(/\+/g, ' ')); } catch (e) { return s; } };
                this._list.push(at < 0 ? [dec(parts[i]), ''] : [dec(parts[i].slice(0, at)), dec(parts[i].slice(at + 1))]);
            }
        } else if (init && typeof init === 'object') {
            for (var k in init) this._list.push([k, String(init[k])]);
        }
    }
    URLSearchParams.prototype.append = function (k, v) { this._list.push([String(k), String(v)]); };
    URLSearchParams.prototype.get = function (k) { for (var i = 0; i < this._list.length; i++) if (this._list[i][0] === k) return this._list[i][1]; return null; };
    URLSearchParams.prototype.has = function (k) { return this.get(k) !== null; };
    URLSearchParams.prototype.set = function (k, v) { this.delete(k); this._list.push([String(k), String(v)]); };
    URLSearchParams.prototype.delete = function (k) { this._list = this._list.filter(function (p) { return p[0] !== k; }); };
    URLSearchParams.prototype.toString = function () {
        return this._list.map(function (p) {
            return encodeURIComponent(p[0]).replace(/%20/g, '+') + '=' + encodeURIComponent(p[1]).replace(/%20/g, '+');
        }).join('&');
    };
    function URL(href, base) {
        var text = String(href);
        if (base != null && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(text)) {
            var b = String(base);
            if (text.indexOf('//') === 0) text = b.split(':')[0] + ':' + text;
            else if (text.charAt(0) === '/') text = b.replace(/^([a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^\/]+).*$/, '$1') + text;
            else text = b.replace(/[^\/]*$/, '') + text;
        }
        this.href = text;
        var m = text.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/:?#]+)(?::(\d+))?([^?#]*)(\?[^#]*)?(#.*)?$/);
        this.protocol = m ? m[1] : ''; this.hostname = m ? m[2] : ''; this.port = m && m[3] ? m[3] : '';
        this.host = this.hostname + (this.port ? ':' + this.port : '');
        this.pathname = m && m[4] ? m[4] : '/'; this.search = m && m[5] ? m[5] : ''; this.hash = m && m[6] ? m[6] : '';
        this.origin = this.protocol + '//' + this.host;
        this.searchParams = new URLSearchParams(this.search);
    }
    URL.prototype.toString = function () { return this.href; };
    URL.prototype.toJSON = function () { return this.href; };
    globalThis.req = __request; globalThis._http = __request; globalThis.fetch = __request;
    globalThis.http = function (url, options) {
        options = options || {};
        return options.async === false ? __request(url, options) : Promise.resolve(__request(url, options));
    };
    globalThis.local = __local;
    globalThis.localStorage = {
        getItem: function (k) { var v = __local.get('localStorage', k); return v === '' ? null : v; },
        setItem: function (k, v) { __local.set('localStorage', k, v); },
        removeItem: function (k) { __local.delete('localStorage', k); }
    };
    globalThis.console = { log: __log, info: __log, warn: __log, error: __log, debug: __log };
    globalThis.print = __log; globalThis.log = __log;
    globalThis.setTimeout = function (fn, ms) {
        var args = Array.prototype.slice.call(arguments, 2);
        return __hostTimer(function () { fn.apply(null, args); }, Number(ms) || 0, false);
    };
    globalThis.setInterval = function (fn, ms) {
        var args = Array.prototype.slice.call(arguments, 2);
        return __hostTimer(function () { fn.apply(null, args); }, Number(ms) || 0, true);
    };
    globalThis.clearTimeout = function (id) { __hostClearTimer(id); };
    globalThis.clearInterval = function (id) { __hostClearTimer(id); };
    globalThis.joinUrl = function (parent, child) { return new URL(child, parent).href; };
    globalThis.btoa = function (text) {
        var bytes = [];
        for (var i = 0; i < String(text).length; i++) bytes.push(String(text).charCodeAt(i) & 255);
        return __bytesToBase64(bytes);
    };
    globalThis.atob = function (text) {
        var bytes = __base64ToBytes(text), out = '';
        for (var i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
        return out;
    };
    globalThis.base64Encode = function (text) { return __bytesToBase64(__utf8Bytes(text)); };
    globalThis.base64Decode = function (text) { return __host('decode', __bytesToBase64(__base64ToBytes(text))); };
    globalThis.md5X = function (text) { return __host('md5', String(text)); };
    globalThis.getProxy = function () { return 'http://127.0.0.1:-1/proxy?do=js'; };
    globalThis.getPort = function () { return -1; };
    globalThis.s2t = function (text) { return text; };
    globalThis.t2s = function (text) { return text; };
    function __alohaFinish(value) {
        __alohaResult = JSON.stringify(value && typeof value === 'object' ? value : {});
    }
    function __alohaFail(error) {
        __alohaResult = JSON.stringify({ __error: String(error && error.message ? error.message : error) });
    }
    function __alohaCall(method, argsJSON) {
        var args = JSON.parse(argsJSON);
        (async function () {
            if (method === '__init') {
                __spider = globalThis.__JS_SPIDER__;
                var extension = args[0] || '';
                if (typeof globalThis.__jsEvalReturn === 'function') {
                    if (!__spider) __spider = globalThis.__jsEvalReturn();
                    extension = { stype: 3, skey: args[1], ext: extension };
                } else if (!__spider) {
                    __spider = typeof globalThis.__defaultExport === 'function'
                        ? globalThis.__defaultExport() : globalThis.__defaultExport;
                }
                if (!__spider) throw new Error('The script exports no spider');
                if (typeof __spider.init === 'function') await __spider.init(extension);
                return { ready: true };
            }
            if (!__spider || typeof __spider[method] !== 'function') {
                throw new Error('The script does not implement ' + method);
            }
            var callArgs = method === 'home' ? [true] : args;
            var result = await __spider[method].apply(__spider, callArgs);
            if (result == null || result === '') result = {};
            if (method === 'home' && typeof __spider.homeVod === 'function') {
                var home = typeof result === 'string' ? JSON.parse(result) : result;
                var raw = await __spider.homeVod();
                var videos = typeof raw === 'string' && raw ? JSON.parse(raw) : raw;
                if (videos && videos.list && videos.list.length) home.list = videos.list;
                result = home;
            }
            return typeof result === 'string' ? JSON.parse(result) : result;
        })().then(__alohaFinish, __alohaFail);
    }
    """#
}
