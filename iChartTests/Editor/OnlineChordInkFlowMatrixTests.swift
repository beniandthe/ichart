#if canImport(UIKit)
import Foundation
import XCTest
@testable import iChart

/// Real transport with a local URLProtocol server. No provider API is called;
/// these assertions establish scheduling, recovery and validation behavior,
/// independently of any model's handwriting accuracy.
final class OnlineChordInkFlowMatrixTests: XCTestCase {
    func testSixIndependentCurrentTargetsUseBoundedFIFOInsteadOfFalseOfflineFallback() {
        let fixture = MatrixTransportFixture { request, _ in
            Thread.sleep(forTimeInterval: 0.15)
            return (200, try Self.response(request, chord: "Cmaj7"))
        }
        defer { fixture.close() }
        let client = fixture.client()
        let done = expectation(description: "all six current chords receive their online answers")
        done.expectedFulfillmentCount = 6
        done.assertForOverFulfill = true
        let durations = MatrixTransportBox([Double]())
        let began = Date()
        for index in 0..<6 {
            client.recognize(strokes: Self.source(index), isCurrent: { true }) { result in
                XCTAssertNotNil(result?.onlineEvidence,
                    "The fifth and sixth genuine current targets must wait in the bounded queue, not masquerade as offline")
                XCTAssertEqual(result?.match?.symbol, ChordRecognitionCompendium.match("Cmaj7")?.symbol)
                if let result { XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: result).action, .trusted) }
                durations.modify { $0.append(Date().timeIntervalSince(began) * 1_000) }
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 3)
        XCTAssertEqual(fixture.requestCount, 6)
        XCTAssertLessThanOrEqual(fixture.maximumConcurrentRequests, 4)
        XCTAssertGreaterThanOrEqual(fixture.maximumConcurrentRequests, 2)
        print("ONLINE_FLOW_TRANSPORT", "six-current-targets", "maxConcurrent", fixture.maximumConcurrentRequests,
              "completionMilliseconds", durations.get())
    }

    func testQueuedDeadlineIncludesWaitingAndDoesNotPerformLateHTTPRequest() {
        let calls = MatrixTransportBox(0)
        let fixture = MatrixTransportFixture { _, _ in XCTFail("held authentication must not send ink"); return (500, Data()) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            calls.modify { $0 += 1 }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            return "user.jwt.token"
        }, timeout: 0.5)
        let done = expectation(description: "active and queued deadlines all hand back locally")
        done.expectedFulfillmentCount = 6
        done.assertForOverFulfill = true
        let began = Date()
        for index in 0..<6 {
            client.recognize(strokes: Self.source(index)) { result in
                XCTAssertNil(result)
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 2)
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.85,
            "Waiting must not replenish a queued source's original 500ms budget")
        XCTAssertGreaterThanOrEqual(calls.get(), 4)
        XCTAssertLessThanOrEqual(calls.get(), 6)
        XCTAssertEqual(fixture.requestCount, 0)
    }

    func testOverflowBeyondFourActiveAndEightQueuedStillFinishesLocally() {
        let calls = MatrixTransportBox(0)
        let fixture = MatrixTransportFixture { _, _ in XCTFail("held auth must not upload"); return (500, Data()) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            calls.modify { $0 += 1 }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            return "user.jwt.token"
        }, timeout: 0.12)
        let done = expectation(description: "all thirteen current callers finish once")
        done.expectedFulfillmentCount = 13
        done.assertForOverFulfill = true
        for index in 0..<13 {
            client.recognize(strokes: Self.source(index)) { result in XCTAssertNil(result); done.fulfill() }
        }
        wait(for: [done], timeout: 1)
        XCTAssertGreaterThanOrEqual(calls.get(), 4)
        XCTAssertLessThanOrEqual(calls.get(), 12,
            "The thirteenth overflow source must never start provider work")
        XCTAssertEqual(fixture.requestCount, 0)
    }

    func testObservedOfflineToOnlineTransitionResumesCloudAfterTransientNetworkFailure() {
        let online = MatrixTransportBox(true)
        let fixture = MatrixTransportFixture { request, ordinal in
            if ordinal == 1 {
                online.set(false)
                throw URLError(.notConnectedToInternet)
            }
            return (200, try Self.response(request, chord: "G7"))
        }
        defer { fixture.close() }
        let client = fixture.client(online: { online.get() })
        let lost = expectation(description: "network failure hands back locally")
        client.recognize(strokes: Self.source(0)) { result in XCTAssertNil(result); lost.fulfill() }
        wait(for: [lost], timeout: 1)
        client.updateObservedNetworkAvailability(false)
        online.set(true)
        client.updateObservedNetworkAvailability(true)
        let resumed = expectation(description: "restored path immediately permits another online read")
        client.recognize(strokes: Self.source(1)) { result in
            XCTAssertEqual(result?.match?.displayText, "G7")
            XCTAssertNotNil(result?.onlineEvidence)
            resumed.fulfill()
        }
        wait(for: [resumed], timeout: 1)
        XCTAssertEqual(fixture.requestCount, 2,
            "An observed connection restoration must not force ten seconds of native-only reads")
    }

    func testHealthyPathServerFailureRetainsShortCircuitWithoutBlindRetries() {
        let fixture = MatrixTransportFixture { request, ordinal in
            ordinal == 1 ? (503, Data()) : (200, try Self.response(request, chord: "G7"))
        }
        defer { fixture.close() }
        let client = fixture.client()
        for index in 0..<2 {
            let done = expectation(description: "unavailable service quietly uses local path")
            client.recognize(strokes: Self.source(index)) { result in XCTAssertNil(result); done.fulfill() }
            wait(for: [done], timeout: 1)
        }
        XCTAssertEqual(fixture.requestCount, 1, "A healthy connection is not permission to hammer a failed service")
    }

    func testConnectivityTransitionCannotBypassServerRateLimitCooldown() {
        let online = MatrixTransportBox(true)
        let fixture = MatrixTransportFixture { _, _ in (429, Data()) }
        defer { fixture.close() }
        let client = fixture.client(online: { online.get() })
        let limited = expectation(description: "rate limit returns local fallback")
        client.recognize(strokes: Self.source(0)) { result in XCTAssertNil(result); limited.fulfill() }
        wait(for: [limited], timeout: 1)
        online.set(false); client.updateObservedNetworkAvailability(false)
        online.set(true); client.updateObservedNetworkAvailability(true)
        let fallback = expectation(description: "budget cooldown survives path changes")
        client.recognize(strokes: Self.source(1)) { result in XCTAssertNil(result); fallback.fulfill() }
        wait(for: [fallback], timeout: 1)
        XCTAssertEqual(fixture.requestCount, 1)
    }

    func testUncertainWireReplyDoesNotPoisonTheNextIndependentOnlineTarget() {
        let fixture = MatrixTransportFixture { request, ordinal in
            (200, try Self.response(request, chord: ordinal == 1 ? nil : "Cmaj7"))
        }
        defer { fixture.close() }
        let client = fixture.client()
        let uncertain = expectation(description: "uncertain answer requires the existing native path")
        client.recognize(strokes: Self.source(0)) { result in XCTAssertNil(result); uncertain.fulfill() }
        wait(for: [uncertain], timeout: 1)
        let recognized = expectation(description: "another complete target remains online eligible")
        client.recognize(strokes: Self.source(1)) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            recognized.fulfill()
        }
        wait(for: [recognized], timeout: 1)
        XCTAssertEqual(fixture.requestCount, 2)
    }

    private static func source(_ index: Int) -> [InkStroke] {
        let x = Double(index) * 100
        return [InkStroke(points: [
            .init(x: x + 30, y: 0, timeOffset: 0), .init(x: x + 15, y: 0, timeOffset: 0.1),
            .init(x: x, y: 15, timeOffset: 0.2), .init(x: x + 15, y: 30, timeOffset: 0.3),
            .init(x: x + 30, y: 30, timeOffset: 0.4)
        ], creationTimeOffset: Double(index))]
    }

    private static func response(_ request: URLRequest, chord: String?) throws -> Data {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4_096)
            while stream.hasBytesAvailable {
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count <= 0 { break }
                data.append(contentsOf: bytes.prefix(count))
            }
        }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try JSONSerialization.data(withJSONObject: [
            "requestID": try XCTUnwrap(body["requestID"] as? String),
            "status": chord == nil ? "uncertain" : "recognized",
            "chord": chord.map { $0 as Any } ?? NSNull(), "alternatives": [],
            "provider": "openai", "model": "gpt-6.1-terra"
        ])
    }
}

private final class MatrixTransportBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ newValue: Value) { lock.lock(); value = newValue; lock.unlock() }
    func modify(_ action: (inout Value) -> Void) { lock.lock(); action(&value); lock.unlock() }
}

private final class MatrixTransportFixture {
    let host = "online-flow-matrix-\(UUID().uuidString.lowercased()).test"
    let session: URLSession
    private let lock = NSLock()
    private var requests = 0
    private var active = 0
    private var maximum = 0
    var requestCount: Int { lock.lock(); defer { lock.unlock() }; return requests }
    var maximumConcurrentRequests: Int { lock.lock(); defer { lock.unlock() }; return maximum }

    init(handler: @escaping (URLRequest, Int) throws -> (Int, Data)) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MatrixTransportURLProtocol.self]
        session = URLSession(configuration: configuration)
        MatrixTransportURLProtocol.install(host: host) { [weak self] request in
            guard let self else { throw URLError(.cancelled) }
            self.lock.lock()
            self.requests += 1; self.active += 1; self.maximum = max(self.maximum, self.active)
            let ordinal = self.requests
            self.lock.unlock()
            defer { self.lock.lock(); self.active -= 1; self.lock.unlock() }
            return try handler(request, ordinal)
        }
    }

    func client(tokenProvider: @escaping () async throws -> String? = { "user.jwt.token" },
                online: @escaping () -> Bool = { true }, timeout: TimeInterval = 2) -> OnlineChordInkRecognizer {
        OnlineChordInkRecognizer(backendURL: URL(string: "https://\(host)")!, publishableKey: "public-project-key",
            tokenProvider: tokenProvider, session: session, isNetworkAvailable: online, timeout: timeout,
            admissionDelay: 0)
    }

    func close() { session.invalidateAndCancel(); MatrixTransportURLProtocol.remove(host: host) }
}

private final class MatrixTransportURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var handlers = [String: (URLRequest) throws -> (Int, Data)]()
    private let stateLock = NSLock()
    private var stopped = false
    static func install(host: String, handler: @escaping (URLRequest) throws -> (Int, Data)) {
        lock.lock(); handlers[host] = handler; lock.unlock()
    }
    static func remove(host: String) { lock.lock(); handlers.removeValue(forKey: host); lock.unlock() }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock(); let handler = Self.handlers[request.url!.host!]; Self.lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                guard let handler else { throw URLError(.unsupportedURL) }
                let (status, data) = try handler(request)
                stateLock.lock(); let canDeliver = !stopped; stateLock.unlock()
                guard canDeliver else { return }
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                stateLock.lock(); let canDeliver = !stopped; stateLock.unlock()
                if canDeliver { client?.urlProtocol(self, didFailWithError: error) }
            }
        }
    }
    override func stopLoading() { stateLock.lock(); stopped = true; stateLock.unlock() }
}
#endif
