import Foundation

/// Opt-in, local-only technical observations. This contract deliberately has
/// no source hash, ink, chord text, account ID, URL, token or error-body field.
struct OnlineChordInkTechnicalEvent: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable {
        case admitted, queued, coalesced, authStarted, authFinished
        case cacheHit, admissionCoalescing, rasterFinished, requestStarted
        case responseReceived, superseded, completed, fallback
    }

    enum Reason: String, Codable, Sendable {
        case disabled, offline, invalidConfiguration, invalidSource, signedOut
        case capacity, requestTimeout, transportError, httpError, rateLimited
        case providerAbstained, unusableResponse, superseded, cached, success
    }

    let attemptID: UUID?
    let phase: Phase
    let elapsedMilliseconds: Double
    var durationMilliseconds: Double? = nil
    var httpStatus: Int? = nil
    var reason: Reason? = nil
    var activeSources: Int = 0
    var waitingSources: Int = 0
    var pendingSources: Int = 0
    var currentConsumers: Int = 0
}

/// Off by default, bounded in memory, and never connected to app telemetry,
/// logging, persistence or a network. A DEBUG QA runner may explicitly capture
/// a small sequential test window and write its private receipt separately.
final class OnlineChordInkTechnicalDiagnostics: @unchecked Sendable {
    static let shared = OnlineChordInkTechnicalDiagnostics()

    private let lock = NSLock()
    private var captureID: UUID?
    private var limit = 256
    private var events: [OnlineChordInkTechnicalEvent] = []

    @discardableResult
    func beginCapture(limit: Int = 256) -> UUID {
        lock.lock(); defer { lock.unlock() }
        let id = UUID()
        captureID = id
        self.limit = min(256, max(1, limit))
        events.removeAll(keepingCapacity: true)
        return id
    }

    func finishCapture(_ token: UUID) -> [OnlineChordInkTechnicalEvent] {
        lock.lock(); defer { lock.unlock() }
        guard captureID == token else { return [] }
        captureID = nil
        let result = events
        events.removeAll(keepingCapacity: false)
        return result
    }

    /// Event construction is skipped completely when no capture is active.
    func record(_ event: @autoclosure () -> OnlineChordInkTechnicalEvent) {
        lock.lock(); defer { lock.unlock() }
        guard captureID != nil, events.count < limit else { return }
        events.append(event())
    }
}
