import AVFoundation
import Foundation
import Network
import UniformTypeIdentifiers

// MARK: - Song cache playback tee （边播边写）
//
// The cache write is the playback fetch itself, never a second
// download of the same address (Coda `StreamingAudioCacheFile`
// :68-70: "Receives only bytes already fetched for playback").
//
// Progressive streams: AVPlayer plays a custom-scheme asset and
// `SongCacheResourceLoader` answers its loading requests with
// HTTP range requests, writing the same bytes at their offsets
// into the cache partial — Coda's `CachingAudioResourceLoader`
// pattern (custom scheme :162, range scheduling :310-343,
// sparse writes :715-726, complete-ranges commit :870-935,
// redirect bypass :648-696), adapted to Aloha's store, stream
// headers and settings. A server that will not answer ranges,
// an unknown format, or a playlist MIME type bypasses by
// redirecting AVPlayer to the origin; a file over the limit, a
// better copy already stored, or a write failure streams direct
// through the loader uncached. Playback never waits on the
// cache beyond the fetch it asked for.
//
// HLS: AVPlayer will not take HLS segments from a resource
// loader (CoreMedia -12881; Coda has no HLS audio path at all),
// so the playlist plays through a loopback reverse proxy — the
// StyleShare/HLSCachingReverseProxyServer pattern: playlist
// URIs are rewritten to 127.0.0.1, each segment is fetched
// once, served to AVPlayer and written into the cache folder
// (`index.m3u8` + `parts/…`, `HLSPlaylist.localize`). When
// every part of the played media playlist has arrived the
// folder commits as one entry; a hit plays the local playlist
// with no proxy and no network. Live/protected playlists and
// extra variants are proxied through uncached.
//
// The handle owns the loader/session; the player keeps it while
// its item can still fetch (current, crossfade incoming/tail,
// the audio item kept under the video) and cancels it when the
// item is dropped, which discards an incomplete partial — a
// skipped song leaves no half copy, exactly Coda's writer
// cancel. Bytes AVPlayer already asked for are allowed to land
// even if it cancels its loading request (a seek), so a song
// played through commits without any extra fetch.

/// Owns one playback tee. Cancel when the item is dropped.
final class SongCachePlaybackHandle {
    private let lock = NSLock()
    private var cancelAction: (() -> Void)?
    /// For an HLS playback: where its already-fetched parts
    /// can be read for fluid-backdrop analysis
    /// (`AlohaHLSFluidFeeder`). Nil for progressive streams
    /// (those tap normally) and when no cache candidate is
    /// claimed the closures simply yield nothing.
    var hlsAnalysisSource: AlohaHLSAnalysisSource?

    init(_ cancelAction: @escaping () -> Void) {
        self.cancelAction = cancelAction
    }

    func cancel() {
        lock.lock()
        let action = cancelAction
        cancelAction = nil
        lock.unlock()
        action?()
    }
}

enum SongCachePlayback {
    /// An asset that tees its playback fetch into the song
    /// cache, or nil when the cache is off or the address is
    /// not cacheable (the caller then mounts the plain asset,
    /// byte-for-byte the old behaviour). `isHLS` is the
    /// caller's knowledge (YouTube's resolved media); a `.m3u8`
    /// address is recognised either way.
    static func makeAsset(
        url: URL, headers: [String: String], isHLS: Bool,
        trackKey: String, requestedQuality: String,
        servedQuality: String?, source: String?,
        servedBitrate: Int? = nil,
        store: SongCacheStore, settings: SongCacheSettings
    ) -> (asset: AVURLAsset, handle: SongCachePlaybackHandle)? {
        guard settings.isEnabled else { return nil }
        if isHLS || SongCacheEligibility.isHLSPlaylist(url: url) {
            let session = SongCacheHLSSession(
                originURL: url, headers: headers, trackKey: trackKey,
                requestedQuality: requestedQuality,
                servedQuality: servedQuality, source: source,
                servedBitrate: servedBitrate, store: store, settings: settings)
            guard let proxyURL = SongCacheHLSProxyServer.shared.register(session)
            else { return nil }
            let asset = AVURLAsset(url: proxyURL)
            let handle = SongCachePlaybackHandle { session.cancel() }
            handle.hlsAnalysisSource = session.analysisSource
            return (asset, handle)
        }
        guard SongCacheEligibility.shouldCache(url: url),
              let loader = SongCacheResourceLoader(
                remoteURL: url, headers: headers, trackKey: trackKey,
                requestedQuality: requestedQuality,
                servedQuality: servedQuality, source: source,
                servedBitrate: servedBitrate, store: store, settings: settings)
        else { return nil }
        let asset = AVURLAsset(url: loader.assetURL)
        loader.attach(to: asset)
        return (asset, SongCachePlaybackHandle { loader.cancel() })
    }

    /// Warm the loopback proxy while a track resolves, so the
    /// first HLS mount does not wait on the listener.
    static func warmHLSProxy() {
        SongCacheHLSProxyServer.shared.ensureStarted()
    }

    /// Whether a stored copy already serves this ask, so a
    /// replay (quality switch, video close) streams direct
    /// instead of rewriting the same copy. The nil-served rule
    /// matches `SongCacheStore.entry`.
    static func alreadyCached(
        store: SongCacheStore, trackKey: String, requestedQuality: String
    ) async -> Bool {
        guard let entry = try? await store.storedEntry(trackKey: trackKey)
        else { return false }
        return SongCacheQuality.serves(entry.metadata.servedQuality, requestedQuality)
            || (entry.metadata.servedQuality == nil
                && entry.metadata.requestedQuality == requestedQuality)
    }
}

// MARK: - Progressive tee (Coda `CachingAudioResourceLoader`)

private final class SongCacheResourceLoader: NSObject {
    let assetURL: URL

    private let remoteURL: URL
    private let headers: [String: String]
    private let trackKey: String
    private let requestedQuality: String
    private let servedQuality: String?
    private let source: String?
    private let servedBitrate: Int?
    private let store: SongCacheStore
    private let settings: SongCacheSettings
    private let delegateQueue: OperationQueue
    private let resourceLoaderQueue: DispatchQueue
    private var session: URLSession!

    // Everything below is touched only on `delegateQueue`
    // (the URLSession delegate queue and the hop target for
    // resource-loader callbacks), as in Coda's loader.
    private var expectedContentLength: Int64?
    private var contentType: String?
    private var resourceContentType: String?
    private var fileExtension: String?
    private var writeSession: SongCacheWriteSession?
    private var fileHandle: FileHandle?
    private var pendingRequests: [ObjectIdentifier: PendingRequest] = [:]
    private var pendingTasks: [Int: NetworkTask] = [:]
    private var rangePlanner = SongCacheByteRanges()
    private var cacheCommitStarted = false
    private var cacheLeaseID: UUID?
    private var cachingDisabled = false
    private var fileHandleClosed = false
    private var redirectsToRemoteAsset = false
    private var cancelled = false

    private final class PendingRequest {
        let loadingRequest: AVAssetResourceLoadingRequest
        let requestedOffset: Int64
        let requestedLength: Int64
        let requestsAllDataToEnd: Bool
        var range: Range<Int64>?
        var deliveredOffset: Int64
        var directTaskIdentifier: Int?

        init(loadingRequest: AVAssetResourceLoadingRequest) {
            self.loadingRequest = loadingRequest
            if let dataRequest = loadingRequest.dataRequest {
                requestedOffset = dataRequest.requestedOffset
                requestedLength = Int64(dataRequest.requestedLength)
                requestsAllDataToEnd = dataRequest.requestsAllDataToEndOfResource
            } else {
                requestedOffset = 0
                requestedLength = 2
                requestsAllDataToEnd = false
            }
            deliveredOffset = requestedOffset
        }

        func resolveRange(contentLength: Int64) -> Bool {
            guard requestedOffset >= 0, requestedOffset < contentLength else { return false }
            let upperBound: Int64
            if requestsAllDataToEnd {
                upperBound = contentLength
            } else {
                guard requestedLength > 0,
                      requestedLength <= contentLength - requestedOffset else { return false }
                upperBound = requestedOffset + requestedLength
            }
            range = requestedOffset..<upperBound
            return true
        }
    }

    private final class NetworkTask {
        let requestedOffset: Int64
        let requestedUpperBound: Int64?
        var range: Range<Int64>?
        var scheduledRangeID: UUID?
        var directPendingRequestID: ObjectIdentifier?
        let initializesResource: Bool
        var responseStart: Int64?
        var receivedByteCount: Int64 = 0
        var task: URLSessionDataTask?

        init(range: Range<Int64>, scheduledRangeID: UUID? = nil,
             directPendingRequestID: ObjectIdentifier? = nil) {
            requestedOffset = range.lowerBound
            requestedUpperBound = range.upperBound
            self.range = range
            self.scheduledRangeID = scheduledRangeID
            self.directPendingRequestID = directPendingRequestID
            initializesResource = false
        }

        init(initializing pending: PendingRequest, pendingRequestID: ObjectIdentifier) {
            requestedOffset = pending.requestedOffset
            requestedUpperBound = pending.requestsAllDataToEnd
                ? nil
                : pending.requestedOffset + pending.requestedLength
            range = nil
            scheduledRangeID = nil
            directPendingRequestID = pendingRequestID
            initializesResource = true
        }
    }

    init?(remoteURL: URL, headers: [String: String], trackKey: String,
          requestedQuality: String, servedQuality: String?,
          source: String?, servedBitrate: Int?,
          store: SongCacheStore, settings: SongCacheSettings) {
        self.remoteURL = remoteURL
        self.headers = headers
        self.trackKey = trackKey
        self.requestedQuality = requestedQuality
        self.servedQuality = servedQuality
        self.source = source
        self.servedBitrate = servedBitrate
        self.store = store
        self.settings = settings
        var components = URLComponents(url: remoteURL, resolvingAgainstBaseURL: false)
        components?.scheme = "aloha-cache"
        guard let assetURL = components?.url else { return nil }
        self.assetURL = assetURL
        let delegateQueue = OperationQueue()
        delegateQueue.name = "aloha.song-cache.resource-loader"
        delegateQueue.maxConcurrentOperationCount = 1
        delegateQueue.qualityOfService = .userInitiated
        self.delegateQueue = delegateQueue
        resourceLoaderQueue = DispatchQueue(label: "aloha.song-cache.asset")
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: self,
                             delegateQueue: delegateQueue)
    }

    deinit {
        session.invalidateAndCancel()
        if !fileHandleClosed { try? fileHandle?.close() }
        releaseCacheLease()
        guard !cacheCommitStarted, !cachingDisabled, let writeSession else { return }
        let store = store
        Task { try? await store.discard(writeSession) }
    }

    func attach(to asset: AVURLAsset) {
        asset.resourceLoader.setDelegate(self, queue: resourceLoaderQueue)
    }

    func cancel() {
        delegateQueue.addOperation { [weak self] in
            self?.cancelOnDelegateQueue()
        }
    }

    private func cancelOnDelegateQueue() {
        guard !cancelled else { return }
        cancelled = true
        for pending in pendingRequests.values {
            pending.loadingRequest.finishLoading(with: CancellationError())
        }
        pendingRequests.removeAll()
        cancelNetworkTasks()
        session.invalidateAndCancel()
        closeFileHandle()
        releaseCacheLease()
        guard !cacheCommitStarted, !cachingDisabled, let writeSession else { return }
        self.writeSession = nil
        let store = store
        Task { try? await store.discard(writeSession) }
    }

    private func makeRequest(range: Range<Int64>?) -> URLRequest {
        var request = URLRequest(url: remoteURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (field, value) in headers where field.lowercased() != "range" {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if let range {
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)",
                             forHTTPHeaderField: "Range")
        }
        return request
    }

    private func startLoading(_ loadingRequest: AVAssetResourceLoadingRequest) {
        guard !cancelled else {
            loadingRequest.finishLoading(with: CancellationError())
            return
        }
        if redirectsToRemoteAsset {
            redirectToRemoteAsset(loadingRequest)
            return
        }
        let pending = PendingRequest(loadingRequest: loadingRequest)
        let pendingRequestID = ObjectIdentifier(loadingRequest)
        pendingRequests[pendingRequestID] = pending
        guard let expectedContentLength else {
            if !pendingTasks.values.contains(where: \.initializesResource) {
                startInitializationNetworkRequest(for: pending, id: pendingRequestID)
            }
            return
        }
        guard pending.resolveRange(contentLength: expectedContentLength) else {
            fail(pending, with: URLError(.cannotDecodeContentData))
            return
        }
        fillContentInformation(loadingRequest.contentInformationRequest)
        guard loadingRequest.dataRequest != nil, let range = pending.range else {
            finish(pending)
            return
        }
        if cachingDisabled {
            startDirectNetworkRequest(for: pending, id: pendingRequestID)
        } else {
            respondWithCachedData(to: pending)
            guard pendingRequests[pendingRequestID] != nil else { return }
            startMissingNetworkRequests(in: range)
        }
    }

    private func fillContentInformation(
        _ request: AVAssetResourceLoadingContentInformationRequest?
    ) {
        guard let expectedContentLength else { return }
        request?.contentType = resourceContentType
        request?.contentLength = expectedContentLength
        request?.isByteRangeAccessSupported = true
    }

    private func startInitializationNetworkRequest(
        for pending: PendingRequest, id: ObjectIdentifier
    ) {
        guard pending.requestedOffset >= 0,
              pending.requestsAllDataToEnd || pending.requestedLength > 0 else {
            fail(pending, with: URLError(.cannotDecodeContentData))
            return
        }
        let range: Range<Int64>?
        if pending.requestsAllDataToEnd {
            // Open-ended: ask from the offset; the answer's
            // Content-Range names the whole length.
            var request = makeRequest(range: nil)
            request.setValue("bytes=\(pending.requestedOffset)-",
                             forHTTPHeaderField: "Range")
            startTask(request: request,
                      networkTask: NetworkTask(initializing: pending, pendingRequestID: id),
                      pending: pending)
            return
        }
        let (upperBound, overflow) = pending.requestedOffset.addingReportingOverflow(
            pending.requestedLength)
        guard !overflow, upperBound > pending.requestedOffset else {
            fail(pending, with: URLError(.cannotDecodeContentData))
            return
        }
        range = pending.requestedOffset..<upperBound
        startTask(request: makeRequest(range: range),
                  networkTask: NetworkTask(initializing: pending, pendingRequestID: id),
                  pending: pending)
    }

    private func startTask(request: URLRequest, networkTask: NetworkTask,
                           pending: PendingRequest? = nil) {
        let task = session.dataTask(with: request)
        networkTask.task = task
        pending?.directTaskIdentifier = task.taskIdentifier
        pendingTasks[task.taskIdentifier] = networkTask
        task.resume()
    }

    private func startMissingNetworkRequests(in range: Range<Int64>) {
        for scheduledRange in rangePlanner.scheduleMissingRanges(in: range) {
            let networkTask = NetworkTask(range: scheduledRange.range,
                                          scheduledRangeID: scheduledRange.id)
            startTask(request: makeRequest(range: scheduledRange.range),
                      networkTask: networkTask)
        }
    }

    private func startDirectNetworkRequest(
        for pending: PendingRequest, id: ObjectIdentifier
    ) {
        guard let pendingRange = pending.range,
              pending.deliveredOffset < pendingRange.upperBound else { return }
        let range = pending.deliveredOffset..<pendingRange.upperBound
        let networkTask = NetworkTask(range: range, directPendingRequestID: id)
        startTask(request: makeRequest(range: range), networkTask: networkTask,
                  pending: pending)
    }

    private func respondWithCachedData(to pending: PendingRequest) {
        guard let range = pending.range, let writeSession else { return }
        do {
            let fileURL = FileManager.default.fileExists(
                atPath: writeSession.finalFileURL.path)
                ? writeSession.finalFileURL
                : writeSession.partialFileURL
            let reader = try FileHandle(forReadingFrom: fileURL)
            defer { try? reader.close() }
            while pending.deliveredOffset < range.upperBound,
                  let cachedRange = rangePlanner.cachedRange(
                    containing: pending.deliveredOffset) {
                let endOffset = min(cachedRange.upperBound, range.upperBound)
                let byteCount = Int(endOffset - pending.deliveredOffset)
                try reader.seek(toOffset: UInt64(pending.deliveredOffset))
                let data = try reader.read(upToCount: byteCount)
                guard let data, data.count == byteCount else {
                    throw URLError(.cannotDecodeContentData)
                }
                pending.loadingRequest.dataRequest?.respond(with: data)
                pending.deliveredOffset = endOffset
            }
            if pending.deliveredOffset == range.upperBound {
                finish(pending)
            }
        } catch {
            fail(pending, with: error)
        }
    }

    private func respondWithCachedDataToPendingRequests() {
        for pending in Array(pendingRequests.values) {
            respondWithCachedData(to: pending)
        }
    }

    private func receiveResponse(
        _ response: URLResponse, for networkTask: NetworkTask,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        if networkTask.initializesResource {
            initializeResource(from: response, for: networkTask,
                               completionHandler: completionHandler)
            return
        }
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 206,
              let range = networkTask.range,
              let expectedContentLength,
              let contentRange = httpResponse.value(forHTTPHeaderField: "Content-Range"),
              let parsed = Self.parseContentRange(contentRange),
              parsed.lowerBound == range.lowerBound,
              parsed.upperBound == range.upperBound,
              parsed.totalLength == expectedContentLength else {
            failRequests(for: networkTask, with: URLError(.cannotDecodeContentData))
            completionHandler(.cancel)
            return
        }
        networkTask.responseStart = parsed.lowerBound
        completionHandler(.allow)
    }

    /// The first answer decides: a 206 with a known total, a
    /// recognised format and room in the cache tees into a
    /// write session; anything else bypasses (redirect when
    /// ranges are unavailable, direct streaming when only the
    /// caching is impossible). The response is held while the
    /// store answers, as Coda holds it during `beginWrite`.
    private func initializeResource(
        from response: URLResponse, for networkTask: NetworkTask,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 206,
              let contentRange = httpResponse.value(forHTTPHeaderField: "Content-Range"),
              let parsed = Self.parseContentRange(contentRange),
              parsed.lowerBound == networkTask.requestedOffset,
              parsed.upperBound == (networkTask.requestedUpperBound.map {
                  min($0, parsed.totalLength)
              } ?? parsed.totalLength) else {
            redirectToRemoteAsset(completionHandler: completionHandler)
            return
        }
        let responseContentType = httpResponse.mimeType
            ?? httpResponse.value(forHTTPHeaderField: "Content-Type")
        guard SongCacheEligibility.acceptsContentType(responseContentType),
              let ext = SongCacheEligibility.fileExtension(
                url: remoteURL, contentType: responseContentType),
              let uti = Self.resourceContentType(forExtension: ext) else {
            redirectToRemoteAsset(completionHandler: completionHandler)
            return
        }
        networkTask.range = parsed.lowerBound..<parsed.upperBound
        networkTask.responseStart = parsed.lowerBound
        contentType = responseContentType
        resourceContentType = uti
        fileExtension = ext

        let store = store
        let settings = settings
        let trackKey = trackKey
        let requestedQuality = requestedQuality
        let servedQuality = servedQuality
        let source = source
        let servedBitrate = servedBitrate
        let totalLength = parsed.totalLength
        let delegateQueue = delegateQueue
        guard let taskIdentifier = networkTask.task?.taskIdentifier else {
            redirectToRemoteAsset(completionHandler: completionHandler)
            return
        }
        Task {
            var writeSession: SongCacheWriteSession?
            var fileHandle: FileHandle?
            if settings.isEnabled,
               await !store.isWriting(trackKey: trackKey),
               await !SongCachePlayback.alreadyCached(
                   store: store, trackKey: trackKey,
                   requestedQuality: requestedQuality) {
                let used = (try? await store.usageBytes()) ?? 0
                let limitMB = settings.effectiveSizeMB(cacheBytes: used)
                if limitMB > 0, totalLength <= Int64(limitMB) * 1_000_000 {
                    writeSession = try? await store.beginWrite(
                        trackKey: trackKey,
                        requestedQuality: requestedQuality,
                        servedQuality: servedQuality, source: source,
                        servedBitrate: servedBitrate,
                        fileExtension: ext, maximumSizeMB: limitMB)
                    if let openedSession = writeSession {
                        fileHandle = try? FileHandle(
                            forUpdating: openedSession.partialFileURL)
                        if fileHandle == nil {
                            try? await store.discard(openedSession)
                            writeSession = nil
                        }
                    }
                }
            }
            let sessionToUse = writeSession
            let handleToUse = fileHandle
            delegateQueue.addOperation { [weak self] in
                guard let self, !self.cancelled,
                      let networkTask = self.pendingTasks[taskIdentifier] else {
                    try? handleToUse?.close()
                    if let sessionToUse {
                        Task { try? await store.discard(sessionToUse) }
                    }
                    completionHandler(.cancel)
                    return
                }
                if let sessionToUse, let handleToUse {
                    self.beginCaching(contentLength: totalLength,
                                      writeSession: sessionToUse,
                                      fileHandle: handleToUse,
                                      networkTask: networkTask,
                                      completionHandler: completionHandler)
                } else {
                    self.beginRangeStreaming(contentLength: totalLength,
                                             networkTask: networkTask,
                                             completionHandler: completionHandler)
                }
            }
        }
    }

    private func beginCaching(
        contentLength: Int64, writeSession: SongCacheWriteSession,
        fileHandle: FileHandle, networkTask: NetworkTask,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        expectedContentLength = contentLength
        self.writeSession = writeSession
        self.fileHandle = fileHandle
        guard let range = networkTask.range,
              let scheduledRange = rangePlanner.scheduleMissingRanges(in: range).first
        else {
            redirectToRemoteAsset(completionHandler: completionHandler)
            return
        }
        networkTask.scheduledRangeID = scheduledRange.id
        if let pendingRequestID = networkTask.directPendingRequestID {
            pendingRequests[pendingRequestID]?.directTaskIdentifier = nil
        }
        networkTask.directPendingRequestID = nil
        resolvePendingRequests(excluding: nil)
        completionHandler(.allow)
    }

    private func beginRangeStreaming(
        contentLength: Int64, networkTask: NetworkTask,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        expectedContentLength = contentLength
        cachingDisabled = true
        resolvePendingRequests(excluding: networkTask.directPendingRequestID)
        completionHandler(.allow)
    }

    private func resolvePendingRequests(excluding directRequestID: ObjectIdentifier?) {
        guard let expectedContentLength else { return }
        for (pendingRequestID, pending) in Array(pendingRequests) {
            guard pending.resolveRange(contentLength: expectedContentLength) else {
                fail(pending, with: URLError(.cannotDecodeContentData))
                continue
            }
            fillContentInformation(pending.loadingRequest.contentInformationRequest)
            guard pending.loadingRequest.dataRequest != nil,
                  let range = pending.range else {
                finish(pending)
                continue
            }
            if cachingDisabled {
                if pendingRequestID != directRequestID {
                    startDirectNetworkRequest(for: pending, id: pendingRequestID)
                }
            } else {
                respondWithCachedData(to: pending)
                if pendingRequests[pendingRequestID] != nil {
                    startMissingNetworkRequests(in: range)
                }
            }
        }
    }

    /// Ranges are unavailable or the format is unknown: hand
    /// AVPlayer the origin (with the stream's headers) and get
    /// out of the way. The few bytes of the refused answer are
    /// the only repeat fetch, and only on this bypass.
    private func redirectToRemoteAsset(
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard !cancelled else {
            completionHandler(.cancel)
            return
        }
        redirectsToRemoteAsset = true
        let loadingRequests = pendingRequests.values.map(\.loadingRequest)
        pendingRequests.removeAll()
        cancelNetworkTasks()
        session.invalidateAndCancel()
        closeFileHandle()
        completionHandler(.cancel)
        for loadingRequest in loadingRequests {
            redirectToRemoteAsset(loadingRequest)
        }
        if !cacheCommitStarted, let writeSession {
            self.writeSession = nil
            let store = store
            Task { try? await store.discard(writeSession) }
        }
    }

    private func redirectToRemoteAsset(_ loadingRequest: AVAssetResourceLoadingRequest) {
        var redirectRequest = URLRequest(url: remoteURL)
        for (field, value) in headers where field.lowercased() != "range" {
            redirectRequest.setValue(value, forHTTPHeaderField: field)
        }
        guard let redirectResponse = HTTPURLResponse(
            url: loadingRequest.request.url ?? assetURL,
            statusCode: 302, httpVersion: "HTTP/1.1",
            headerFields: ["Location": remoteURL.absoluteString]) else {
            loadingRequest.finishLoading(with: URLError(.cannotDecodeContentData))
            return
        }
        loadingRequest.redirect = redirectRequest
        loadingRequest.response = redirectResponse
        loadingRequest.finishLoading()
    }

    private func receive(_ data: Data, for networkTask: NetworkTask) {
        guard let responseStart = networkTask.responseStart,
              let range = networkTask.range else {
            failRequests(for: networkTask, with: URLError(.cannotDecodeContentData))
            return
        }
        let dataStart = responseStart + networkTask.receivedByteCount
        let dataEnd = dataStart + Int64(data.count)
        guard dataStart >= range.lowerBound, dataEnd <= range.upperBound else {
            failRequests(for: networkTask, with: URLError(.cannotDecodeContentData))
            return
        }
        networkTask.receivedByteCount += Int64(data.count)
        if let directPendingRequestID = networkTask.directPendingRequestID {
            receiveDirect(data, startingAt: dataStart, for: directPendingRequestID)
            return
        }
        if !cachingDisabled {
            guard let fileHandle else {
                switchToDirectStreaming()
                return
            }
            do {
                try fileHandle.seek(toOffset: UInt64(dataStart))
                try fileHandle.write(contentsOf: data)
                rangePlanner.recordCached(dataStart..<dataEnd)
            } catch {
                switchToDirectStreaming()
                return
            }
        }
        respondWithCachedDataToPendingRequests()
    }

    private func receiveDirect(
        _ data: Data, startingAt dataStart: Int64,
        for pendingRequestID: ObjectIdentifier
    ) {
        guard let pending = pendingRequests[pendingRequestID],
              let range = pending.range else { return }
        guard dataStart == pending.deliveredOffset,
              pending.deliveredOffset + Int64(data.count) <= range.upperBound else {
            fail(pending, with: URLError(.cannotDecodeContentData))
            return
        }
        pending.loadingRequest.dataRequest?.respond(with: data)
        pending.deliveredOffset += Int64(data.count)
        if pending.deliveredOffset == range.upperBound {
            finish(pending)
        }
    }

    private func complete(_ networkTask: NetworkTask, error: Error?) {
        if let taskID = networkTask.task?.taskIdentifier {
            pendingTasks.removeValue(forKey: taskID)
        }
        if let scheduledRangeID = networkTask.scheduledRangeID {
            rangePlanner.finish(scheduledRangeID)
        }
        guard let range = networkTask.range else {
            if let error, (error as? URLError)?.code != .cancelled {
                failRequests(for: networkTask, with: error)
            }
            return
        }
        if let error {
            if (error as? URLError)?.code == .cancelled,
               networkTask.receivedByteCount == Int64(range.count) {
                finishCacheIfReady()
                return
            }
            failRequests(for: networkTask, with: error)
            return
        }
        guard networkTask.receivedByteCount == Int64(range.count) else {
            failRequests(for: networkTask,
                         with: URLError(.cannotDecodeContentData))
            return
        }
        if networkTask.directPendingRequestID == nil {
            respondWithCachedDataToPendingRequests()
        }
        finishCacheIfReady()
    }

    private func finish(_ pending: PendingRequest) {
        pendingRequests.removeValue(forKey: ObjectIdentifier(pending.loadingRequest))
        pending.loadingRequest.finishLoading()
    }

    private func fail(_ pending: PendingRequest, with error: Error) {
        pendingRequests.removeValue(forKey: ObjectIdentifier(pending.loadingRequest))
        if let taskID = pending.directTaskIdentifier,
           let networkTask = pendingTasks.removeValue(forKey: taskID) {
            networkTask.task?.cancel()
        }
        pending.loadingRequest.finishLoading(with: error)
        finishCacheIfReady()
    }

    private func failRequests(for networkTask: NetworkTask, with error: Error) {
        networkTask.task?.cancel()
        if let pendingRequestID = networkTask.directPendingRequestID {
            if let pending = pendingRequests[pendingRequestID] {
                fail(pending, with: error)
            }
            return
        }
        guard let networkRange = networkTask.range else { return }
        for pending in Array(pendingRequests.values) {
            guard let pendingRange = pending.range,
                  pendingRange.overlaps(networkRange),
                  pending.deliveredOffset < networkRange.upperBound else { continue }
            fail(pending, with: error)
        }
    }

    private func cancelNetworkTasks() {
        for networkTask in pendingTasks.values {
            networkTask.task?.cancel()
            if let scheduledRangeID = networkTask.scheduledRangeID {
                rangePlanner.finish(scheduledRangeID)
            }
        }
        pendingTasks.removeAll()
    }

    /// Every byte is on disk: commit (the switch is re-read, so
    /// turning the cache off mid-song discards the copy — Coda
    /// `StreamingAudioCacheWriter` :27-31) and hold the lease
    /// while this item can still seek into the file.
    private func finishCacheIfReady() {
        guard !cachingDisabled, !cacheCommitStarted, pendingTasks.isEmpty,
              let expectedContentLength, let writeSession,
              rangePlanner.isComplete(contentLength: expectedContentLength)
        else { return }
        guard settings.isEnabled else {
            switchToDirectStreaming()
            return
        }
        cacheCommitStarted = true
        closeFileHandle()
        let store = store
        let contentType = contentType
        let fileExtension = fileExtension
        let delegateQueue = delegateQueue
        Task {
            do {
                switch try await store.commitAndRetain(
                    writeSession, byteCount: expectedContentLength,
                    contentType: contentType, fileExtension: fileExtension) {
                case .retained(_, let leaseID):
                    delegateQueue.addOperation { [weak self] in
                        guard let self, !self.cancelled else {
                            Task { try? await store.release(leaseID) }
                            return
                        }
                        self.cacheLeaseID = leaseID
                    }
                case .deferredDiscard, .rejectedForCurrentLimit:
                    delegateQueue.addOperation { [weak self] in
                        guard let self else {
                            Task { try? await store.discard(writeSession) }
                            return
                        }
                        self.switchToDirectStreaming()
                    }
                }
            } catch {
                delegateQueue.addOperation { [weak self] in
                    guard let self else {
                        Task { try? await store.discard(writeSession) }
                        return
                    }
                    self.switchToDirectStreaming()
                }
            }
        }
    }

    private func closeFileHandle() {
        guard !fileHandleClosed else { return }
        fileHandleClosed = true
        try? fileHandle?.close()
        fileHandle = nil
    }

    /// Caching failed after playback started: keep serving the
    /// ranges AVPlayer asks for, direct, and discard the
    /// partial. Pending requests re-ask the network for what
    /// they still need — that is playback's own fetch.
    private func switchToDirectStreaming() {
        guard !cachingDisabled else { return }
        cachingDisabled = true
        closeFileHandle()
        cancelNetworkTasks()
        for (pendingRequestID, pending) in Array(pendingRequests) {
            startDirectNetworkRequest(for: pending, id: pendingRequestID)
        }
        guard let writeSession else { return }
        self.writeSession = nil
        let store = store
        Task { try? await store.discard(writeSession) }
    }

    private func releaseCacheLease() {
        guard let cacheLeaseID else { return }
        self.cacheLeaseID = nil
        let store = store
        Task { try? await store.release(cacheLeaseID) }
    }

    private static func parseContentRange(
        _ value: String
    ) -> (lowerBound: Int64, upperBound: Int64, totalLength: Int64)? {
        let parts = value.split(separator: " ", maxSplits: 1)
        guard parts.count == 2, parts[0].lowercased() == "bytes" else { return nil }
        let rangeAndLength = parts[1].split(separator: "/", maxSplits: 1)
        guard rangeAndLength.count == 2,
              let totalLength = Int64(rangeAndLength[1]), totalLength > 0
        else { return nil }
        let bounds = rangeAndLength[0].split(separator: "-", maxSplits: 1)
        guard bounds.count == 2,
              let lowerBound = Int64(bounds[0]),
              let inclusiveUpperBound = Int64(bounds[1]),
              lowerBound >= 0, inclusiveUpperBound >= lowerBound
        else { return nil }
        return (lowerBound, inclusiveUpperBound + 1, totalLength)
    }

    /// The UTI AVPlayer is told the bytes are. Known audio
    /// extensions map directly (Coda's UTType lookup refuses
    /// some, e.g. FLAC, and would bypass the cache); anything
    /// else must resolve to a non-dynamic audio/movie type.
    private static func resourceContentType(forExtension ext: String) -> String? {
        switch ext {
        case "mp3": return "public.mp3"
        case "m4a": return "public.mpeg-4-audio"
        case "aac": return "public.aac-audio"
        case "flac": return "org.xiph.flac"
        case "ogg": return "org.xiph.ogg-audio"
        case "opus": return "org.xiph.opus"
        case "wav": return "com.microsoft.waveform-audio"
        case "aiff": return "public.aiff-audio"
        case "mp4": return "public.mpeg-4"
        case "webm": return "org.webmproject.webm"
        default:
            guard let type = UTType(filenameExtension: ext), !type.isDynamic,
                  type.conforms(to: .audio) || type.conforms(to: .audiovisualContent)
            else { return nil }
            return type.identifier
        }
    }
}

extension SongCacheResourceLoader: AVAssetResourceLoaderDelegate {
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        delegateQueue.addOperation { [weak self] in
            self?.startLoading(loadingRequest)
        }
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        delegateQueue.addOperation { [weak self] in
            guard let self else { return }
            // The network tasks AVPlayer already asked for are
            // left to land: their bytes complete the copy, and
            // cancelling them would only force a re-fetch on
            // the next seek. Dropping the item cancels the
            // loader, which stops everything.
            self.pendingRequests.removeValue(
                forKey: ObjectIdentifier(loadingRequest))
            self.finishCacheIfReady()
        }
    }
}

extension SongCacheResourceLoader: URLSessionDataDelegate {
    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let networkTask = pendingTasks[dataTask.taskIdentifier] else {
            completionHandler(.cancel)
            return
        }
        receiveResponse(response, for: networkTask,
                        completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive data: Data) {
        guard let networkTask = pendingTasks[dataTask.taskIdentifier] else { return }
        receive(data, for: networkTask)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let networkTask = pendingTasks[task.taskIdentifier] else { return }
        complete(networkTask, error: error)
    }
}

// MARK: - HLS tee (loopback reverse proxy)

/// One HLS playback's proxy session: fetches playlists and
/// segments from the origin once, serves them to AVPlayer, and
/// writes the played media playlist's parts into the cache
/// folder as they arrive.
private final class SongCacheHLSSession: @unchecked Sendable {
    struct Response {
        var status: Int
        var contentType: String
        var data: Data
        var contentRange: String? = nil
    }

    let token = UUID().uuidString
    private let originURL: URL
    private let headers: [String: String]
    private let trackKey: String
    private let requestedQuality: String
    private let servedQuality: String?
    private let source: String?
    private let servedBitrate: Int?
    private let store: SongCacheStore
    private let settings: SongCacheSettings

    private let lock = NSLock()
    private var cancelled = false
    private var committed = false
    /// Parts tables by playlist id, for `part/<id>/<index>` routes.
    private var playlists: [String: [HLSPlaylist.Part]] = [:]
    /// The same media playlist asked again (reload, HEAD then
    /// GET) keeps its id, so its parts and candidate claim are
    /// the ones already in flight.
    private var playlistIDsByText: [String: String] = [:]
    private var playlistCounter = 0
    /// The one media playlist being cached (the first played).
    /// Claimed once per session: an abandoned candidate never
    /// re-claims on a playlist reload or variant switch, which
    /// would re-fetch parts already served.
    private var candidateClaimed = false
    private var candidateID: String?
    private var candidateText: String?
    private var writeSession: SongCacheWriteSession?
    /// The candidate's folders for fluid analysis: parts
    /// land in the partial folder and move to the final
    /// folder whole when the copy commits, so the feeder
    /// resolves the folder per segment.
    private var analysisPartialFolder: URL?
    private var analysisFinalFolder: URL?
    private var limitBytes: Int64 = 0
    private var fetchedParts: Set<Int> = []
    private var fetchedBytes: Int64 = 0
    /// Single-flight part fetches, keyed by route.
    private var inFlight: [String: Task<Data, Error>] = [:]
    /// Served part bodies kept for seek-back, candidate parts
    /// included until they are safely on disk; capped, then
    /// dropped whole (a seek-back re-fetches through the proxy,
    /// still once per ask).
    private var servedParts: [String: Data] = [:]
    private var servedBytes = 0
    private static let servedCap = 64 * 1024 * 1024

    init(originURL: URL, headers: [String: String], trackKey: String,
         requestedQuality: String, servedQuality: String?,
         source: String?, servedBitrate: Int?,
         store: SongCacheStore, settings: SongCacheSettings) {
        self.originURL = originURL
        self.headers = headers
        self.trackKey = trackKey
        self.requestedQuality = requestedQuality
        self.servedQuality = servedQuality
        self.source = source
        self.servedBitrate = servedBitrate
        self.store = store
        self.settings = settings
    }

    /// Fluid-backdrop analysis over the parts this session
    /// already fetched for playback; no extra fetch.
    var analysisSource: AlohaHLSAnalysisSource {
        AlohaHLSAnalysisSource(
            playlistText: { [weak self] in
                guard let self else { return nil }
                lock.lock()
                defer { lock.unlock() }
                return candidateText
            },
            folder: { [weak self] in
                guard let self else { return nil }
                lock.lock()
                defer { lock.unlock() }
                return committed ? analysisFinalFolder : analysisPartialFolder
            })
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let session = committed ? nil : writeSession
        writeSession = nil
        let tasks = Array(inFlight.values)
        inFlight.removeAll()
        lock.unlock()
        SongCacheHLSProxyServer.shared.unregister(token: token)
        for task in tasks { task.cancel() }
        if let session {
            let store = store
            Task { try? await store.discard(session) }
        }
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Route one proxy request. `path` is the part after
    /// `/aloha-hls/<token>/`.
    func handle(path: String, rangeHeader: String?, proxyBase: String) async -> Response {
        let components = path.split(separator: "/").map(String.init)
        guard let head = components.first else {
            return Response(status: 404, contentType: "text/plain", data: Data())
        }
        switch head {
        case "index.m3u8":
            return await playlistResponse(origin: originURL, proxyBase: proxyBase)
        case "variant":
            guard components.count == 2,
                  let origin = SongCacheHLSRewrite.decodeOrigin(components[1])
            else { return Response(status: 404, contentType: "text/plain", data: Data()) }
            return await playlistResponse(origin: origin, proxyBase: proxyBase)
        case "remote":
            guard components.count == 2,
                  let origin = SongCacheHLSRewrite.decodeOrigin(components[1])
            else { return Response(status: 404, contentType: "text/plain", data: Data()) }
            return await remoteResponse(origin: origin, rangeHeader: rangeHeader)
        case "part":
            guard components.count == 4, let index = Int(components[2])
            else { return Response(status: 404, contentType: "text/plain", data: Data()) }
            return await partResponse(playlistID: components[1], index: index,
                                      rangeHeader: rangeHeader)
        default:
            return Response(status: 404, contentType: "text/plain", data: Data())
        }
    }

    // MARK: Playlists

    private func playlistResponse(origin: URL, proxyBase: String) async -> Response {
        let fetched: (data: Data, response: URLResponse)
        do {
            fetched = try await fetch(origin)
        } catch {
            return Response(status: 502, contentType: "text/plain", data: Data())
        }
        if let http = fetched.response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            return Response(status: http.statusCode,
                            contentType: http.mimeType ?? "text/plain",
                            data: fetched.data)
        }
        guard HLSPlaylist.isPlaylist(fetched.data) else {
            return Response(status: 502, contentType: "text/plain", data: Data())
        }
        let text = String(decoding: fetched.data, as: UTF8.self)
        let base = fetched.response.url ?? origin
        let playlistType = "application/vnd.apple.mpegurl"

        // Master: variants/renditions stay playlists through the
        // proxy (the played one becomes the cache candidate);
        // anything else is pass-through.
        if !HLSPlaylist.variants(text, baseURL: base).isEmpty {
            let rewritten = SongCacheHLSRewrite.rewriteOriginPlaylist(
                text, baseURL: base) { url in
                url.pathExtension.lowercased() == "m3u8"
                    ? "\(proxyBase)variant/\(SongCacheHLSRewrite.encodeOrigin(url))"
                    : "\(proxyBase)remote/\(SongCacheHLSRewrite.encodeOrigin(url))"
            }
            return Response(status: 200, contentType: playlistType,
                            data: Data(rewritten.utf8))
        }

        // Media playlist: localize (keys, init sections and byte
        // ranges become whole part files). Live/protected/not
        // media cannot be cached — proxy it through untouched
        // in shape, addresses local.
        let localized: HLSPlaylist.LocalizedPlaylist
        do {
            localized = try HLSPlaylist.localize(text, baseURL: base)
        } catch {
            let rewritten = SongCacheHLSRewrite.rewriteOriginPlaylist(
                text, baseURL: base) { url in
                "\(proxyBase)remote/\(SongCacheHLSRewrite.encodeOrigin(url))"
            }
            return Response(status: 200, contentType: playlistType,
                            data: Data(rewritten.utf8))
        }

        lock.lock()
        let playlistID: String
        if let existing = playlistIDsByText[localized.text] {
            playlistID = existing
        } else {
            playlistCounter += 1
            playlistID = "p\(playlistCounter)"
            playlistIDsByText[localized.text] = playlistID
            playlists[playlistID] = localized.parts
        }
        let wantsCandidate = !candidateClaimed && !cancelled && !committed
        if wantsCandidate { candidateClaimed = true }
        lock.unlock()

        if wantsCandidate {
            await beginCandidate(playlistID: playlistID, text: localized.text)
        }
        let indexByName = Dictionary(
            localized.parts.enumerated().map { ($0.element.name, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        let served = SongCacheHLSRewrite.rewriteLocalizedPlaylist(localized.text) { name in
            let index = indexByName[name] ?? 0
            let file = (name as NSString).lastPathComponent
            return "\(proxyBase)part/\(playlistID)/\(index)/\(file)"
        }
        return Response(status: 200, contentType: playlistType,
                        data: Data(served.utf8))
    }

    /// Claim the candidate slot and open the cache write, when
    /// the switch, the limit and the stored copy allow it. Any
    /// refusal leaves the playlist pass-through: playback is
    /// never gated on caching.
    private func beginCandidate(playlistID: String, text: String) async {
        guard settings.isEnabled,
              await !store.isWriting(trackKey: trackKey),
              await !SongCachePlayback.alreadyCached(
                  store: store, trackKey: trackKey,
                  requestedQuality: requestedQuality)
        else { return }
        let used = (try? await store.usageBytes()) ?? 0
        let limitMB = settings.effectiveSizeMB(cacheBytes: used)
        guard limitMB > 0,
              let session = try? await store.beginHLSWrite(
                  trackKey: trackKey, requestedQuality: requestedQuality,
                  servedQuality: servedQuality, source: source,
                  servedBitrate: servedBitrate, maximumSizeMB: limitMB)
        else { return }
        lock.lock()
        if cancelled || candidateID != nil {
            lock.unlock()
            try? await store.discard(session)
            return
        }
        candidateID = playlistID
        candidateText = text
        writeSession = session
        analysisPartialFolder = session.partialFileURL
        analysisFinalFolder = session.finalFileURL
        limitBytes = Int64(limitMB) * 1_000_000
        lock.unlock()
    }

    // MARK: Parts and pass-through

    private func partResponse(
        playlistID: String, index: Int, rangeHeader: String?
    ) async -> Response {
        lock.lock()
        let part = playlists[playlistID].flatMap {
            $0.indices.contains(index) ? $0[index] : nil
        }
        lock.unlock()
        guard let part else {
            return Response(status: 404, contentType: "text/plain", data: Data())
        }
        let route = "\(playlistID)/\(index)"
        do {
            let data = try await partData(route: route, playlistID: playlistID,
                                          index: index, part: part)
            return slice(data, rangeHeader: rangeHeader,
                         contentType: Self.contentType(forPartName: part.name, data: data))
        } catch {
            return Response(status: 502, contentType: "text/plain", data: Data())
        }
    }

    private func partData(
        route: String, playlistID: String, index: Int, part: HLSPlaylist.Part
    ) async throws -> Data {
        lock.lock()
        if let kept = servedParts[route] {
            lock.unlock()
            return kept
        }
        if let task = inFlight[route] {
            lock.unlock()
            return try await task.value
        }
        let task = Task<Data, Error> { [self] in
            let data = try await fetchPart(part)
            await recordPart(route: route, playlistID: playlistID,
                             index: index, part: part, data: data)
            return data
        }
        inFlight[route] = task
        lock.unlock()
        do {
            let data = try await task.value
            lock.lock()
            inFlight[route] = nil
            lock.unlock()
            return data
        } catch {
            lock.lock()
            inFlight[route] = nil
            lock.unlock()
            throw error
        }
    }

    /// Write a candidate part into the cache folder and commit
    /// when the last one lands. A part over the limit, a write
    /// failure or the switch turning off abandons the copy —
    /// the bytes are still served from memory.
    private func recordPart(
        route: String, playlistID: String, index: Int,
        part: HLSPlaylist.Part, data: Data
    ) async {
        lock.lock()
        if servedBytes + data.count > Self.servedCap {
            servedParts.removeAll()
            servedBytes = 0
        }
        servedParts[route] = data
        servedBytes += data.count
        // A part served again after memory eviction is already
        // written and counted; recording it twice would corrupt
        // the committed byte count.
        let alreadyRecorded = candidateID == playlistID
            && fetchedParts.contains(index)
        let isCandidate = candidateID == playlistID && writeSession != nil
            && !alreadyRecorded
        let session = writeSession
        lock.unlock()
        guard isCandidate, let session else { return }

        let fileURL = session.partialFileURL.appendingPathComponent(part.name)
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            await abandonCandidate()
            return
        }

        lock.lock()
        guard candidateID == playlistID, writeSession?.id == session.id else {
            lock.unlock()
            return
        }
        fetchedParts.insert(index)
        fetchedBytes += Int64(data.count)
        let partCount = playlists[playlistID]?.count ?? 0
        let overLimit = fetchedBytes > limitBytes
        let complete = partCount > 0 && fetchedParts.count == partCount
        let text = candidateText
        lock.unlock()

        if overLimit || !settings.isEnabled {
            await abandonCandidate()
            return
        }
        guard complete, let text else { return }

        // The playlist joins its parts; the folder's whole size
        // is the entry's byte count.
        let playlistData = Data(text.utf8)
        do {
            try playlistData.write(
                to: session.partialFileURL.appendingPathComponent("index.m3u8"),
                options: .atomic)
        } catch {
            await abandonCandidate()
            return
        }
        lock.lock()
        guard !cancelled, candidateID == playlistID,
              writeSession?.id == session.id else {
            lock.unlock()
            return
        }
        writeSession = nil
        committed = true
        lock.unlock()
        let total = fetchedBytesSnapshot() + Int64(playlistData.count)
        let commitResult = try? await store.commitAndRetain(
            session, byteCount: total,
            contentType: "application/vnd.apple.mpegurl")
        if let commitResult, case .retained(_, let leaseID) = commitResult {
            try? await store.release(leaseID)
        } else {
            try? await store.discard(session)
        }
    }

    private func fetchedBytesSnapshot() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return fetchedBytes
    }

    private func abandonCandidate() async {
        lock.lock()
        let session = writeSession
        writeSession = nil
        candidateID = nil
        candidateText = nil
        analysisPartialFolder = nil
        analysisFinalFolder = nil
        fetchedParts.removeAll()
        fetchedBytes = 0
        lock.unlock()
        if let session {
            try? await store.discard(session)
        }
    }

    private func remoteResponse(origin: URL, rangeHeader: String?) async -> Response {
        do {
            let fetched = try await fetch(origin)
            if let http = fetched.response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                return Response(status: http.statusCode,
                                contentType: http.mimeType ?? "application/octet-stream",
                                data: fetched.data)
            }
            return slice(fetched.data, rangeHeader: rangeHeader,
                         contentType: fetched.response.mimeType
                             ?? "application/octet-stream")
        } catch {
            return Response(status: 502, contentType: "text/plain", data: Data())
        }
    }

    private func slice(
        _ data: Data, rangeHeader: String?, contentType: String
    ) -> Response {
        guard let range = SongCacheHLSRewrite.byteRange(
            header: rangeHeader, totalLength: Int64(data.count)) else {
            return Response(status: 200, contentType: contentType, data: data)
        }
        let sliced = data.subdata(in: Int(range.lowerBound)..<Int(range.upperBound))
        return Response(
            status: 206, contentType: contentType, data: sliced,
            contentRange: "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(data.count)")
    }

    // MARK: Origin fetches

    private func fetch(_ url: URL) async throws -> (data: Data, response: URLResponse) {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (field, value) in headers where field.lowercased() != "range" {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return try await URLSession.shared.fetchData(for: request)
    }

    private func fetchPart(_ part: HLSPlaylist.Part) async throws -> Data {
        var request = URLRequest(url: part.url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (field, value) in headers where field.lowercased() != "range" {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if let range = part.range {
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)",
                             forHTTPHeaderField: "Range")
        }
        let (data, response) = try await URLSession.shared.fetchData(for: request)
        if let http = response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        if let range = part.range, Int64(data.count) != range.upperBound - range.lowerBound + 1 {
            throw URLError(.cannotDecodeContentData)
        }
        return part.transportStream ? HLSPlaylist.transportStream(data) : data
    }

    /// The part's type, sniffed before it is named: packed
    /// audio (ID3-tagged or bare ADTS AAC -- YouTube's HLS
    /// audio renditions) served as `video/mp2t` under a `.ts`
    /// name kills the AVPlayer item on mount (Jack
    /// 2026-12-20: saved public playlists never played,
    /// Hawaii direct, while the origin address plays).
    /// `HLSPlaylist.segmentExtension` now names those parts
    /// `.aac`; the sniff also covers playlists localized
    /// before that fix.
    private static func contentType(forPartName name: String, data: Data) -> String {
        if isPackedAudio(data) { return "audio/aac" }
        switch (name as NSString).pathExtension.lowercased() {
        case "ts": return "video/mp2t"
        case "m4s", "mp4", "cmfv": return "video/mp4"
        case "m4a", "cmfa": return "audio/mp4"
        case "aac": return "audio/aac"
        case "mp3": return "audio/mpeg"
        case "vtt", "webvtt": return "text/vtt"
        case "key": return "application/octet-stream"
        default: return "application/octet-stream"
        }
    }

    /// ID3-tagged or bare ADTS AAC at the head of the part
    /// (YouTube HLS audio segments: `ID3` tag, then ADTS
    /// sync `0xFFF` with layer bits zero).
    private static func isPackedAudio(_ data: Data) -> Bool {
        let head = [UInt8](data.prefix(4))
        if head.count >= 3, head[0] == 0x49, head[1] == 0x44, head[2] == 0x33 {
            return true // "ID3"
        }
        return head.count >= 2 && head[0] == 0xFF && (head[1] & 0xF6) == 0xF0
    }
}

/// The shared loopback listener. One per process, started on
/// first use (warmed while a track resolves), bound to
/// 127.0.0.1 only; sessions register by token and the token in
/// the path routes each request. Minimal HTTP/1.1: GET only,
/// `Content-Length` + `Connection: close`, which is all
/// AVPlayer's HLS fetches need.
private final class SongCacheHLSProxyServer: @unchecked Sendable {
    static let shared = SongCacheHLSProxyServer()

    private let queue = DispatchQueue(label: "aloha.song-cache.hls-proxy")
    private let lock = NSLock()
    private var listener: NWListener?
    private var port: UInt16?
    private var starting = false
    private var sessions: [String: SongCacheHLSSession] = [:]
    private var connections: Set<ObjectIdentifier> = []

    func ensureStarted() {
        lock.lock()
        let needed = listener == nil && !starting
        if needed { starting = true }
        lock.unlock()
        guard needed else { return }
        queue.async { [self] in startListener(candidate: 0) }
    }

    /// Register a session and return its playlist URL, waiting
    /// briefly for the listener on first use. Nil when the
    /// listener cannot start — the caller mounts the origin
    /// directly, uncached.
    func register(_ session: SongCacheHLSSession) -> URL? {
        ensureStarted()
        let deadline = Date().addingTimeInterval(1)
        while true {
            lock.lock()
            let readyPort = port
            let failed = listener == nil && !starting
            lock.unlock()
            if let readyPort {
                lock.lock()
                sessions[session.token] = session
                lock.unlock()
                return URL(string:
                    "http://127.0.0.1:\(readyPort)/aloha-hls/\(session.token)/index.m3u8")
            }
            if failed || Date() > deadline { return nil }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    func unregister(token: String) {
        lock.lock()
        sessions[token] = nil
        lock.unlock()
    }

    private func startListener(candidate: Int) {
        let candidates: [UInt16] = [17890, 17891, 17892, 17893, 17894]
        guard candidate < candidates.count else {
            lock.lock()
            starting = false
            lock.unlock()
            return
        }
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: "127.0.0.1", port: NWEndpoint.Port(rawValue: candidates[candidate])!)
        guard let listener = try? NWListener(using: parameters) else {
            startListener(candidate: candidate + 1)
            return
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.lock.lock()
                self.listener = listener
                self.port = listener.port?.rawValue ?? candidates[candidate]
                self.starting = false
                self.lock.unlock()
            case .failed, .cancelled:
                self.lock.lock()
                let wasReady = self.port != nil
                if !wasReady {
                    self.listener = nil
                    self.starting = false
                }
                self.lock.unlock()
                if !wasReady {
                    self.queue.async { self.startListener(candidate: candidate + 1) }
                }
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
    }

    private func accept(_ connection: NWConnection) {
        lock.lock()
        connections.insert(ObjectIdentifier(connection))
        lock.unlock()
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(
                    decoding: buffer[..<headerEnd.lowerBound], as: UTF8.self)
                self.serve(connection, header: header)
                return
            }
            if isComplete || error != nil || buffer.count > 256 * 1024 {
                self.close(connection)
                return
            }
            self.receiveRequest(connection, buffer: buffer)
        }
    }

    private func serve(_ connection: NWConnection, header: String) {
        let lines = header.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            close(connection)
            return
        }
        let fields = requestLine.split(separator: " ").map(String.init)
        guard fields.count >= 2, fields[0] == "GET" || fields[0] == "HEAD" else {
            respond(connection, status: 405, contentType: "text/plain",
                    data: Data(), contentRange: nil)
            return
        }
        var rangeHeader: String?
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            if parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "range" {
                rangeHeader = parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        // /aloha-hls/<token>/<path…>
        let target = fields[1].split(separator: "?").first.map(String.init) ?? fields[1]
        let components = target.split(separator: "/").map(String.init)
        guard components.count >= 3, components[0] == "aloha-hls" else {
            respond(connection, status: 404, contentType: "text/plain",
                    data: Data(), contentRange: nil)
            return
        }
        lock.lock()
        let session = sessions[components[1]]
        let readyPort = port
        lock.unlock()
        guard let session, let readyPort else {
            respond(connection, status: 404, contentType: "text/plain",
                    data: Data(), contentRange: nil)
            return
        }
        let headOnly = fields[0] == "HEAD"
        let path = components.dropFirst(2).joined(separator: "/")
        let proxyBase = "http://127.0.0.1:\(readyPort)/aloha-hls/\(components[1])/"
        Task {
            let response = await session.handle(
                path: path, rangeHeader: rangeHeader, proxyBase: proxyBase)
            self.respond(connection, status: response.status,
                         contentType: response.contentType,
                         data: headOnly ? Data() : response.data,
                         contentRange: response.contentRange,
                         contentLength: response.data.count)
        }
    }

    private func respond(
        _ connection: NWConnection, status: Int, contentType: String,
        data: Data, contentRange: String?, contentLength: Int? = nil
    ) {
        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(contentLength ?? data.count)\r\n"
        head += "Accept-Ranges: bytes\r\n"
        if let contentRange {
            head += "Content-Range: \(contentRange)\r\n"
        }
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(data)
        connection.send(content: payload, completion: .contentProcessed {
            [weak self] _ in
            self?.close(connection)
        })
    }

    private func close(_ connection: NWConnection) {
        lock.lock()
        connections.remove(ObjectIdentifier(connection))
        lock.unlock()
        connection.cancel()
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 206: return "Partial Content"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 502: return "Bad Gateway"
        default: return "Status"
        }
    }
}
