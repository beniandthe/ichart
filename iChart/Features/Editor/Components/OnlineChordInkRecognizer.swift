#if canImport(UIKit)
import CryptoKit
import Foundation
import Network
import UIKit

/// A bounded asynchronous reader of one prepared chord crop. Independent
/// targets keep their own admission clock; new writing never resets a global
/// debounce. No chart title, neighboring music or profile enters the payload.
final class OnlineChordInkRecognizer: OnlineChordInkRecognizing {
    private struct Consumer {
        let isCurrent: () -> Bool
        let completion: (ChordInkRecognitionResult?) -> Void
    }
    private enum WorkPhase { case waiting, active }
    private enum CooldownKind { case transient, rateLimit }
    private struct Pending {
        let id: UUID
        let strokes: [InkStroke]
        let admittedAt: Date
        let deadlineAt: Date
        var consumers: [Consumer]
        var phase = WorkPhase.waiting
        var work: Task<Void, Never>?
        var deadline: DispatchWorkItem?
        var networkStartedAt: Date?
    }
    private struct Cached {
        let result: ChordInkRecognitionResult
        let expiry: Date
    }

    private let state = DispatchQueue(label: "com.ichart.online-chord.state")
    private let callbackQueue = DispatchQueue(label: "com.ichart.online-chord.callbacks", attributes: .concurrent)
    private let session: URLSession
    private let endpoint: URL?
    private let publishableKey: String
    private let tokenProvider: () async throws -> String?
    private let networkOverride: (() -> Bool)?
    private let isEnabled: () -> Bool
    private let timeout: TimeInterval
    private let admissionDelay: TimeInterval
    private let diagnostics: OnlineChordInkTechnicalDiagnostics
    private let pathMonitor: NWPathMonitor?
    private let pathLock = NSLock()
    private var pathAvailable = true
    private var pending: [String: Pending] = [:]
    private var waitingOrder: [String] = []
    private var cached: [String: Cached] = [:]
    private var cacheOrder: [String] = []
    private var unavailableUntil = Date.distantPast
    private var cooldownKind: CooldownKind?

    init(
        backendURL: URL,
        publishableKey: String,
        tokenProvider: @escaping () async throws -> String?,
        session: URLSession? = nil,
        isNetworkAvailable: (() -> Bool)? = nil,
        isEnabled: @escaping () -> Bool = { true },
        timeout: TimeInterval = 5,
        admissionDelay: TimeInterval = 0.25,
        diagnostics: OnlineChordInkTechnicalDiagnostics = .shared
    ) {
        self.publishableKey = publishableKey
        self.tokenProvider = tokenProvider
        self.networkOverride = isNetworkAvailable
        self.isEnabled = isEnabled
        self.timeout = timeout.isFinite ? min(5, max(0.05, timeout)) : 5
        self.admissionDelay = admissionDelay.isFinite ? min(0.25, max(0, admissionDelay)) : 0.25
        self.diagnostics = diagnostics
        self.endpoint = backendURL.scheme?.lowercased() == "https"
            && backendURL.host != nil && backendURL.user == nil && backendURL.password == nil
            ? backendURL.appendingPathComponent("functions/v1/chord-ink-recognition") : nil
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = self.timeout
            config.timeoutIntervalForResource = self.timeout
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
        if isNetworkAvailable == nil {
            let monitor = NWPathMonitor()
            pathMonitor = monitor
            monitor.pathUpdateHandler = { [weak self] in
                self?.updateObservedNetworkAvailability($0.status != .unsatisfied)
            }
            monitor.start(queue: DispatchQueue(label: "com.ichart.online-chord.path"))
        } else {
            pathMonitor = nil
        }
    }

    deinit {
        pathMonitor?.cancel()
        for entry in pending.values { entry.work?.cancel(); entry.deadline?.cancel() }
    }

    /// The same snapshot entry point is used by NWPathMonitor and injected
    /// tests. A restored path clears only a transient failure cooldown; it
    /// cannot bypass an API budget/rate-limit cooldown.
    func updateObservedNetworkAvailability(_ available: Bool) {
        pathLock.lock()
        let restored = !pathAvailable && available
        pathAvailable = available
        pathLock.unlock()
        state.async {
            if !available {
                // A known path loss need not wait for an HTTP/auth timeout.
                // Preserve the source and return immediately to the local path.
                for (key, entry) in Array(self.pending) {
                    self.finishOnState(key: key, id: entry.id, result: nil, reason: .offline, drain: false)
                }
                return
            }
            if restored, self.cooldownKind == .transient {
                self.unavailableUntil = .distantPast
                self.cooldownKind = nil
                self.drainWaiting()
            }
        }
    }

    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        recognize(strokes: strokes, isCurrent: { true }, completion: completion)
    }

    func recognize(strokes: [InkStroke], isCurrent: @escaping () -> Bool,
                   completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        state.async { [weak self] in
            guard let self else { if isCurrent() { completion(nil) }; return }
            guard isCurrent() else { self.pruneObsoleteConsumers(); self.drainWaiting(); return }
            let consumer = Consumer(isCurrent: isCurrent, completion: completion)
            guard self.isEnabled() else { self.reject(consumer, reason: .disabled); return }
            guard self.networkAvailable else { self.reject(consumer, reason: .offline); return }
            guard self.endpoint != nil, !self.publishableKey.isEmpty else {
                self.reject(consumer, reason: .invalidConfiguration); return
            }
            guard Self.hasBoundedSource(strokes) else { self.reject(consumer, reason: .invalidSource); return }
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            guard let data = try? encoder.encode(strokes) else { self.reject(consumer, reason: .invalidSource); return }
            let key = Self.digest(data)
            if self.pending[key] != nil {
                // Attach a replacement owner before pruning the old operation.
                self.pending[key]?.consumers.append(consumer)
                self.pruneObsoleteConsumers()
                self.recordOnState(.coalesced, key: key)
                self.drainWaiting()
                return
            }
            self.pruneObsoleteConsumers()
            self.drainWaiting()
            guard isCurrent() else { return }
            guard Date() >= self.unavailableUntil else {
                self.reject(consumer, reason: self.cooldownKind == .rateLimit ? .rateLimited : .transportError)
                return
            }
            // Four working sources plus eight waiting sources. FIFO applies
            // only to still-current inputs; stale queued inputs never ask for
            // authentication, rasterize or spend an upstream request.
            guard self.pending.count < 12 else { self.reject(consumer, reason: .capacity); return }
            let now = Date(), id = UUID()
            let deadline = DispatchWorkItem { [weak self] in self?.deadlineExpired(key: key, id: id) }
            self.pending[key] = Pending(id: id, strokes: strokes, admittedAt: now,
                deadlineAt: now.addingTimeInterval(self.timeout), consumers: [consumer], deadline: deadline)
            self.waitingOrder.append(key)
            self.state.asyncAfter(deadline: .now() + self.timeout, execute: deadline)
            self.recordOnState(self.activeCount < 4 ? .admitted : .queued, key: key)
            self.drainWaiting()
        }
    }

    private var networkAvailable: Bool {
        if let networkOverride { return networkOverride() }
        pathLock.lock(); defer { pathLock.unlock() }; return pathAvailable
    }
    private var activeCount: Int { pending.values.filter { $0.phase == .active }.count }
    private var waitingCount: Int { pending.values.filter { $0.phase == .waiting }.count }

    private func reject(_ consumer: Consumer, reason: OnlineChordInkTechnicalEvent.Reason) {
        pruneObsoleteConsumers()
        recordOnState(.fallback, reason: reason)
        deliver(nil, to: [consumer])
        drainWaiting()
    }

    private func drainWaiting() {
        pruneObsoleteConsumers()
        while activeCount < 4, !waitingOrder.isEmpty {
            let key = waitingOrder.removeFirst()
            guard var entry = pending[key], entry.phase == .waiting else { continue }
            let unavailable: OnlineChordInkTechnicalEvent.Reason? = !isEnabled() ? .disabled
                : !networkAvailable ? .offline
                : Date() < unavailableUntil ? (cooldownKind == .rateLimit ? .rateLimited : .transportError) : nil
            if let unavailable {
                finishOnState(key: key, id: entry.id, result: nil, reason: unavailable, drain: false)
                continue
            }
            guard Date() < entry.deadlineAt else {
                finishOnState(key: key, id: entry.id, result: nil, reason: .requestTimeout, drain: false)
                continue
            }
            entry.phase = .active
            pending[key] = entry
            startWork(key: key, entry: entry)
        }
    }

    private func startWork(key: String, entry: Pending) {
        let work = Task { [weak self] in
            guard let self else { return }
            do {
                guard !Task.isCancelled, await self.hasCurrentConsumers(key: key, id: entry.id) else {
                    self.finish(key: key, id: entry.id, result: nil, reason: .superseded); return
                }
                let authStart = Date()
                self.recordStage(.authStarted, key: key, id: entry.id)
                guard let token = try await self.tokenProvider(), Self.isUserTokenShape(token),
                      !Task.isCancelled else {
                    self.finish(key: key, id: entry.id, result: nil, reason: .signedOut); return
                }
                self.recordStage(.authFinished, key: key, id: entry.id, duration: Date().timeIntervalSince(authStart))
                let cacheKey = key + ":" + Self.digest(Data(token.utf8))
                if let result = await self.cachedResult(for: cacheKey) {
                    self.recordStage(.cacheHit, key: key, id: entry.id, reason: .cached)
                    self.finish(key: key, id: entry.id, result: result, reason: .cached); return
                }
                let remainingGrace = entry.admittedAt.addingTimeInterval(self.admissionDelay).timeIntervalSinceNow
                if remainingGrace > 0 {
                    self.recordStage(.admissionCoalescing, key: key, id: entry.id)
                    try await Task.sleep(nanoseconds: UInt64(remainingGrace * 1_000_000_000))
                }
                guard !Task.isCancelled, await self.hasCurrentConsumers(key: key, id: entry.id) else {
                    self.finish(key: key, id: entry.id, result: nil, reason: .superseded); return
                }
                guard self.isEnabled() else { self.finish(key: key, id: entry.id, result: nil, reason: .disabled); return }
                guard self.networkAvailable else { self.finish(key: key, id: entry.id, result: nil, reason: .offline); return }
                let rasterStart = Date()
                guard let image = OnlineChordInkRasterizer.pngData(strokes: entry.strokes),
                      let endpoint = self.endpoint else {
                    self.finish(key: key, id: entry.id, result: nil, reason: .invalidSource); return
                }
                self.recordStage(.rasterFinished, key: key, id: entry.id, duration: Date().timeIntervalSince(rasterStart))
                guard !Task.isCancelled, await self.hasCurrentConsumers(key: key, id: entry.id) else {
                    self.finish(key: key, id: entry.id, result: nil, reason: .superseded); return
                }
                guard self.isEnabled() else { self.finish(key: key, id: entry.id, result: nil, reason: .disabled); return }
                guard self.networkAvailable else { self.finish(key: key, id: entry.id, result: nil, reason: .offline); return }
                let remaining = entry.deadlineAt.timeIntervalSinceNow
                guard remaining > 0 else {
                    self.finish(key: key, id: entry.id, result: nil, reason: .requestTimeout); return
                }
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                request.timeoutInterval = max(0.01, remaining)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue(self.publishableKey, forHTTPHeaderField: "apikey")
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "requestID": entry.id.uuidString, "imagePNGBase64": image.base64EncodedString()
                ])
                let networkStart = Date()
                self.recordStage(.requestStarted, key: key, id: entry.id)
                let (bytes, response) = try await self.session.bytes(for: request, delegate: NoRedirectDelegate())
                let http = response as? HTTPURLResponse
                let serverAttempt = http?.value(forHTTPHeaderField: "x-ichart-recognition-attempt").flatMap(UUID.init(uuidString:))
                self.recordStage(.responseReceived, key: key, id: entry.id,
                    duration: Date().timeIntervalSince(networkStart), httpStatus: http?.statusCode, serverAttemptID: serverAttempt)
                guard let http, (200..<300).contains(http.statusCode),
                      http.mimeType?.lowercased() == "application/json",
                      response.expectedContentLength <= Int64(OnlineChordInkResponse.maximumResponseBytes),
                      response.url?.host == endpoint.host else {
                    let limited = http?.statusCode == 429
                    self.finish(key: key, id: entry.id, result: nil, reason: limited ? .rateLimited : .httpError,
                        cooldown: limited ? Self.rateLimitDelay(http) : 10,
                        rateLimited: limited, httpStatus: http?.statusCode, serverAttemptID: serverAttempt)
                    return
                }
                var data = Data()
                for try await byte in bytes {
                    try Task.checkCancellation()
                    guard data.count < OnlineChordInkResponse.maximumResponseBytes else {
                        self.finish(key: key, id: entry.id, result: nil, reason: .unusableResponse,
                            cooldown: 10, httpStatus: http.statusCode, serverAttemptID: serverAttempt)
                        return
                    }
                    data.append(byte)
                }
                let result = self.isEnabled() && self.networkAvailable
                    ? OnlineChordInkResponse.result(from: data, requestID: entry.id) : nil
                let reason: OnlineChordInkTechnicalEvent.Reason = result != nil ? .success : Self.unusableReason(data)
                self.finish(key: key, id: entry.id, result: result, reason: reason, cacheKey: cacheKey,
                    httpStatus: http.statusCode, serverAttemptID: serverAttempt)
            } catch {
                let reason: OnlineChordInkTechnicalEvent.Reason = Task.isCancelled ? .superseded
                    : (error as? URLError)?.code == .timedOut ? .requestTimeout : .transportError
                self.finish(key: key, id: entry.id, result: nil, reason: reason,
                    cooldown: Task.isCancelled ? 0 : 10)
            }
        }
        pending[key]?.work = work
    }

    private func hasCurrentConsumers(key: String, id: UUID) async -> Bool {
        await withCheckedContinuation { continuation in
            state.async { continuation.resume(returning: self.pending[key].flatMap { $0.id == id ? $0.consumers.contains { $0.isCurrent() } : nil } ?? false) }
        }
    }
    private func cachedResult(for key: String) async -> ChordInkRecognitionResult? {
        await withCheckedContinuation { continuation in
            state.async {
                let entry = self.cached[key]
                continuation.resume(returning: entry.flatMap { $0.expiry > Date() ? $0.result : nil })
            }
        }
    }
    private func deadlineExpired(key: String, id: UUID) {
        guard let entry = pending[key], entry.id == id else { return }
        finishOnState(key: key, id: id, result: nil, reason: .requestTimeout,
            cooldown: entry.networkStartedAt == nil ? 0 : 10)
    }
    private func finish(key: String, id: UUID, result: ChordInkRecognitionResult?,
                        reason: OnlineChordInkTechnicalEvent.Reason, cacheKey: String? = nil,
                        cooldown: TimeInterval = 0, rateLimited: Bool = false,
                        httpStatus: Int? = nil, serverAttemptID: UUID? = nil) {
        state.async {
            self.finishOnState(key: key, id: id, result: result, reason: reason, cacheKey: cacheKey,
                cooldown: cooldown, rateLimited: rateLimited, httpStatus: httpStatus, serverAttemptID: serverAttemptID)
        }
    }
    private func finishOnState(key: String, id: UUID, result: ChordInkRecognitionResult?,
                               reason: OnlineChordInkTechnicalEvent.Reason, cacheKey: String? = nil,
                               cooldown: TimeInterval = 0, rateLimited: Bool = false,
                               httpStatus: Int? = nil, serverAttemptID: UUID? = nil, drain: Bool = true) {
        guard let entry = pending[key], entry.id == id else { return }
        let current = entry.consumers.filter { $0.isCurrent() }
        let expired = Date() >= entry.deadlineAt
        let accepted = !expired && isEnabled() && networkAvailable ? result : nil
        recordOnState(current.isEmpty ? .superseded : accepted == nil ? .fallback : .completed,
            key: key, reason: current.isEmpty ? .superseded : expired ? .requestTimeout : reason,
            httpStatus: httpStatus, serverAttemptID: serverAttemptID)
        pending.removeValue(forKey: key)
        waitingOrder.removeAll { $0 == key }
        entry.deadline?.cancel(); entry.work?.cancel()
        if !current.isEmpty {
            if cooldown > 0 {
                let proposed = Date().addingTimeInterval(cooldown)
                if cooldownKind == .rateLimit, Date() < unavailableUntil {
                    // Concurrent responses cannot shorten an existing budget
                    // cooldown, even if a later Retry-After is smaller.
                    if rateLimited { unavailableUntil = max(unavailableUntil, proposed) }
                } else {
                    unavailableUntil = proposed
                    cooldownKind = rateLimited ? .rateLimit : .transient
                }
            }
            if let accepted, let cacheKey {
                if cached[cacheKey] == nil { cacheOrder.append(cacheKey) }
                cached[cacheKey] = Cached(result: accepted, expiry: Date().addingTimeInterval(60))
                while cacheOrder.count > 192 { cached.removeValue(forKey: cacheOrder.removeFirst()) }
            }
            deliver(accepted, to: current)
        }
        if drain { drainWaiting() }
    }
    private func pruneObsoleteConsumers() {
        for key in Array(pending.keys) {
            guard var entry = pending[key] else { continue }
            entry.consumers.removeAll { !$0.isCurrent() }
            if entry.consumers.isEmpty {
                recordOnState(.superseded, key: key, reason: .superseded)
                pending.removeValue(forKey: key)
                waitingOrder.removeAll { $0 == key }
                entry.deadline?.cancel(); entry.work?.cancel()
            } else { pending[key] = entry }
        }
    }
    private func deliver(_ result: ChordInkRecognitionResult?, to consumers: [Consumer]) {
        callbackQueue.async { for consumer in consumers where consumer.isCurrent() { consumer.completion(result) } }
    }
    private func recordStage(_ phase: OnlineChordInkTechnicalEvent.Phase, key: String, id: UUID,
                             duration: TimeInterval? = nil, reason: OnlineChordInkTechnicalEvent.Reason? = nil,
                             httpStatus: Int? = nil, serverAttemptID: UUID? = nil) {
        state.async {
            guard self.pending[key]?.id == id else { return }
            if phase == .requestStarted { self.pending[key]?.networkStartedAt = Date() }
            self.recordOnState(phase, key: key, duration: duration, reason: reason,
                httpStatus: httpStatus, serverAttemptID: serverAttemptID)
        }
    }
    private func recordOnState(_ phase: OnlineChordInkTechnicalEvent.Phase, key: String? = nil,
                               duration: TimeInterval? = nil, reason: OnlineChordInkTechnicalEvent.Reason? = nil,
                               httpStatus: Int? = nil, serverAttemptID: UUID? = nil) {
        let entry = key.flatMap { pending[$0] }
        diagnostics.record(OnlineChordInkTechnicalEvent(attemptID: entry?.id, phase: phase,
            elapsedMilliseconds: entry.map { Date().timeIntervalSince($0.admittedAt) * 1000 } ?? 0,
            durationMilliseconds: duration.map { $0 * 1000 }, httpStatus: httpStatus,
            serverAttemptID: serverAttemptID, reason: reason, activeSources: activeCount,
            waitingSources: waitingCount, pendingSources: pending.count,
            currentConsumers: entry?.consumers.filter { $0.isCurrent() }.count ?? 0))
    }
    private static func isUserTokenShape(_ token: String) -> Bool {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && !parts.contains(where: \.isEmpty) && token.utf8.count <= 8_192
            && !token.contains(where: \.isWhitespace)
    }
    private static func unusableReason(_ data: Data) -> OnlineChordInkTechnicalEvent.Reason {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return ["uncertain", "no_match"].contains(object?["status"] as? String ?? "") ? .providerAbstained : .unusableResponse
    }
    private static func rateLimitDelay(_ response: HTTPURLResponse?) -> TimeInterval {
        guard let value = response?.value(forHTTPHeaderField: "Retry-After") else { return 60 }
        if let seconds = TimeInterval(value), seconds.isFinite { return min(300, max(1, seconds)) }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
        return formatter.date(from: value).map { min(300, max(1, $0.timeIntervalSinceNow)) } ?? 60
    }
    private static func hasBoundedSource(_ strokes: [InkStroke]) -> Bool {
        !strokes.isEmpty && strokes.count <= 128 && strokes.reduce(0, { $0 + $1.points.count }) <= 20_000
            && strokes.allSatisfy { !$0.points.isEmpty && $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } }
    }
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum OnlineChordInkRasterizer {
    static let maximumImageBytes = 256 * 1_024

    static func pngData(strokes: [InkStroke]) -> Data? {
        let points = strokes.flatMap(\.points)
        guard !points.isEmpty, points.count <= 20_000,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let bounds = InkBounds.enclosing(points)
        let longest = max(max(bounds.width, bounds.height), 1)
        let factor = min(4, 720 / longest)
        let padding = 16.0
        let size = CGSize(width: max(96, ceil(bounds.width * factor + padding * 2)),
                          height: max(96, ceil(bounds.height * factor + padding * 2)))
        guard size.width <= 768, size.height <= 768 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let cg = context.cgContext
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setFillColor(UIColor.black.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            let lineWidth = max(2.2, min(5, factor * 1.4))
            cg.setLineWidth(lineWidth)
            let xInset = (size.width - bounds.width * factor) / 2
            let yInset = (size.height - bounds.height * factor) / 2
            for stroke in strokes {
                guard let first = stroke.points.first else { continue }
                func position(_ point: InkPoint) -> CGPoint {
                    CGPoint(x: (point.x - bounds.minX) * factor + xInset,
                            y: (point.y - bounds.minY) * factor + yInset)
                }
                if stroke.points.allSatisfy({ hypot($0.x - first.x, $0.y - first.y) < 0.1 }) {
                    let p = position(first)
                    cg.fillEllipse(in: CGRect(x: p.x - lineWidth / 2, y: p.y - lineWidth / 2,
                                             width: lineWidth, height: lineWidth))
                } else {
                    cg.beginPath()
                    cg.move(to: position(first))
                    stroke.points.dropFirst().forEach { cg.addLine(to: position($0)) }
                    cg.strokePath()
                }
            }
        }
        guard let data = image.pngData(), data.count <= maximumImageBytes else { return nil }
        return data
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif
