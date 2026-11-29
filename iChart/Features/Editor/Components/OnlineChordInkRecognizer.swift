#if canImport(UIKit)
import CryptoKit
import Foundation
import Network
import UIKit

/// The only remote payload is a bounded crop reconstructed from one prepared
/// chord target. It contains no chart title, neighboring music or user profile.
final class OnlineChordInkRecognizer: OnlineChordInkRecognizing {
    private struct Consumer {
        let isCurrent: () -> Bool
        let completion: (ChordInkRecognitionResult?) -> Void
    }
    private struct Pending {
        let id: UUID
        var consumers: [Consumer]
        var work: Task<Void, Never>?
        var deadline: DispatchWorkItem?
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
    private let pathMonitor: NWPathMonitor?
    private let pathLock = NSLock()
    private var pathAvailable = true // An unknown path may try; never wait for a monitor event.
    private var pending: [String: Pending] = [:]
    private var cached: [String: Cached] = [:]
    private var cacheOrder: [String] = []
    private var unavailableUntil = Date.distantPast

    init(
        backendURL: URL,
        publishableKey: String,
        tokenProvider: @escaping () async throws -> String?,
        session: URLSession? = nil,
        isNetworkAvailable: (() -> Bool)? = nil,
        isEnabled: @escaping () -> Bool = { true },
        timeout: TimeInterval = 5
    ) {
        self.publishableKey = publishableKey
        self.tokenProvider = tokenProvider
        self.networkOverride = isNetworkAvailable
        self.isEnabled = isEnabled
        self.timeout = min(5, max(0.05, timeout))
        // A provider credential or image must never be redirected through a
        // caller-supplied non-TLS production endpoint.
        self.endpoint = backendURL.scheme?.lowercased() == "https"
            && backendURL.host != nil && backendURL.user == nil && backendURL.password == nil
            ? backendURL.appendingPathComponent("functions/v1/chord-ink-recognition") : nil
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.waitsForConnectivity = false
            configuration.timeoutIntervalForRequest = self.timeout
            configuration.timeoutIntervalForResource = self.timeout
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: configuration)
        }
        if isNetworkAvailable == nil {
            let monitor = NWPathMonitor()
            pathMonitor = monitor
            monitor.pathUpdateHandler = { [weak self] path in
                guard let self else { return }
                self.pathLock.lock()
                self.pathAvailable = path.status != .unsatisfied
                self.pathLock.unlock()
            }
            monitor.start(queue: DispatchQueue(label: "com.ichart.online-chord.path"))
        } else {
            pathMonitor = nil
        }
    }

    deinit {
        pathMonitor?.cancel()
        for entry in pending.values {
            entry.work?.cancel()
            entry.deadline?.cancel()
        }
    }

    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        recognize(strokes: strokes, isCurrent: { true }, completion: completion)
    }

    func recognize(strokes: [InkStroke], isCurrent: @escaping () -> Bool,
                   completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        state.async { [weak self] in
            guard let self else { if isCurrent() { completion(nil) }; return }
            guard isCurrent() else { self.pruneObsoleteConsumers(); return }
            let consumer = Consumer(isCurrent: isCurrent, completion: completion)
            guard self.isEnabled(), self.networkAvailable,
                  self.endpoint != nil, !self.publishableKey.isEmpty,
                  Date() >= self.unavailableUntil,
                  Self.hasBoundedSource(strokes) else {
                self.pruneObsoleteConsumers()
                self.deliver(nil, to: [consumer]); return
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            guard let sourceData = try? encoder.encode(strokes) else {
                self.pruneObsoleteConsumers()
                self.deliver(nil, to: [consumer]); return
            }
            let sourceKey = Self.digest(sourceData)
            if self.pending[sourceKey] != nil {
                // A new manual operation may replace its consumer while this
                // exact crop's HTTP request is still useful. Attach that owner
                // before pruning, so unchanged source keeps its one request.
                self.pending[sourceKey]?.consumers.append(consumer)
                self.pruneObsoleteConsumers()
                return
            }
            // Different source reclaims only requests with no current owners.
            // Independent chords and other editors retain their own consumers.
            self.pruneObsoleteConsumers()
            guard isCurrent() else { return }
            guard self.pending.count < 4 else { self.deliver(nil, to: [consumer]); return }
            let requestID = UUID()
            let deadline = DispatchWorkItem { [weak self] in
                self?.finish(key: sourceKey, id: requestID, result: nil, cooldown: 10)
            }
            self.pending[sourceKey] = Pending(id: requestID, consumers: [consumer], deadline: deadline)
            self.state.asyncAfter(deadline: .now() + self.timeout, execute: deadline)
            let work = Task { [weak self] in
                guard let self else { return }
                do {
                    guard let token = try await self.tokenProvider(),
                          token.split(separator: ".", omittingEmptySubsequences: false).count == 3,
                          !token.split(separator: ".", omittingEmptySubsequences: false).contains(where: \.isEmpty),
                          token.utf8.count <= 8_192,
                          !token.contains(where: \.isWhitespace), !Task.isCancelled,
                          self.isEnabled(), self.networkAvailable else {
                        self.finish(key: sourceKey, id: requestID, result: nil); return
                    }
                    let cacheKey = sourceKey + ":" + Self.digest(Data(token.utf8))
                    if let result = await self.cachedResult(for: cacheKey) {
                        self.finish(key: sourceKey, id: requestID, result: result); return
                    }
                    guard let image = OnlineChordInkRasterizer.pngData(strokes: strokes),
                          !Task.isCancelled, self.isEnabled(), self.networkAvailable,
                          let endpoint = self.endpoint else {
                        self.finish(key: sourceKey, id: requestID, result: nil); return
                    }
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.timeoutInterval = self.timeout
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("application/json", forHTTPHeaderField: "Accept")
                    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    request.setValue(self.publishableKey, forHTTPHeaderField: "apikey")
                    request.httpBody = try JSONSerialization.data(withJSONObject: [
                        "requestID": requestID.uuidString,
                        "imagePNGBase64": image.base64EncodedString()
                    ])
                    let (bytes, response) = try await self.session.bytes(for: request, delegate: NoRedirectDelegate())
                    guard let http = response as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode),
                          http.mimeType?.lowercased() == "application/json",
                          response.expectedContentLength <= Int64(OnlineChordInkResponse.maximumResponseBytes),
                          response.url?.host == endpoint.host else {
                        let cooldown: TimeInterval = (response as? HTTPURLResponse)?.statusCode == 429 ? 60 : 10
                        self.finish(key: sourceKey, id: requestID, result: nil, cooldown: cooldown); return
                    }
                    var data = Data()
                    for try await byte in bytes {
                        try Task.checkCancellation()
                        guard data.count < OnlineChordInkResponse.maximumResponseBytes else {
                            self.finish(key: sourceKey, id: requestID, result: nil, cooldown: 10); return
                        }
                        data.append(byte)
                    }
                    let result = self.isEnabled() && self.networkAvailable
                        ? OnlineChordInkResponse.result(from: data, requestID: requestID) : nil
                    self.finish(key: sourceKey, id: requestID, result: result, cacheKey: cacheKey)
                } catch {
                    self.finish(key: sourceKey, id: requestID, result: nil, cooldown: 10)
                }
            }
            self.pending[sourceKey]?.work = work
        }
    }

    private var networkAvailable: Bool {
        if let networkOverride { return networkOverride() }
        pathLock.lock(); defer { pathLock.unlock() }
        return pathAvailable
    }

    private func cachedResult(for key: String) async -> ChordInkRecognitionResult? {
        await withCheckedContinuation { continuation in
            state.async {
                let entry = self.cached[key]
                continuation.resume(returning: entry.flatMap { $0.expiry > Date() ? $0.result : nil })
            }
        }
    }

    private func finish(key: String, id: UUID, result: ChordInkRecognitionResult?, cacheKey: String? = nil,
                        cooldown: TimeInterval = 0) {
        state.async {
            guard let entry = self.pending[key], entry.id == id else { return }
            let currentConsumers = entry.consumers.filter { $0.isCurrent() }
            self.pending.removeValue(forKey: key)
            entry.deadline?.cancel()
            entry.work?.cancel()
            // Supersession is neither a network failure nor a fallback answer.
            // Obsolete replies cannot impose a cooldown or seed the cache.
            guard !currentConsumers.isEmpty else { return }
            if cooldown > 0 { self.unavailableUntil = Date().addingTimeInterval(cooldown) }
            let accepted = self.isEnabled() && self.networkAvailable ? result : nil
            if let accepted, let cacheKey {
                if self.cached[cacheKey] == nil { self.cacheOrder.append(cacheKey) }
                self.cached[cacheKey] = Cached(result: accepted, expiry: Date().addingTimeInterval(60))
                while self.cacheOrder.count > 192 { self.cached.removeValue(forKey: self.cacheOrder.removeFirst()) }
            }
            self.deliver(accepted, to: currentConsumers)
        }
    }

    private func pruneObsoleteConsumers() {
        for key in Array(pending.keys) {
            guard var entry = pending[key] else { continue }
            entry.consumers.removeAll { !$0.isCurrent() }
            if entry.consumers.isEmpty {
                pending.removeValue(forKey: key)
                entry.deadline?.cancel()
                entry.work?.cancel()
            } else {
                pending[key] = entry
            }
        }
    }

    private func deliver(_ result: ChordInkRecognitionResult?, to consumers: [Consumer]) {
        callbackQueue.async {
            for consumer in consumers where consumer.isCurrent() {
                consumer.completion(result)
            }
        }
    }

    private static func hasBoundedSource(_ strokes: [InkStroke]) -> Bool {
        !strokes.isEmpty && strokes.count <= 128
            && strokes.reduce(0, { $0 + $1.points.count }) <= 20_000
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
