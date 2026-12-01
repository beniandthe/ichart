#if canImport(UIKit)
import Foundation
import UIKit
import XCTest
@testable import iChart

final class OnlineChordInkRecognizerTests: XCTestCase {
    func testValidOnlineReadUsesOnlyPreparedCropAndServerAuthentication() throws {
        let fixture = Fixture { request in
            XCTAssertEqual(request.url?.path, "/functions/v1/chord-ink-recognition")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer user.jwt.token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "public-project-key")
            let body = try Self.body(request)
            XCTAssertEqual(Set(body.keys), ["requestID", "imagePNGBase64"])
            let image = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(body["imagePNGBase64"] as? String)))
            XCTAssertNotNil(UIImage(data: image))
            return (200, try Self.reply(body, chord: "Bb∆7"))
        }
        defer { fixture.close() }
        let done = expectation(description: "online answer")
        let client = fixture.client()
        client.recognize(strokes: Self.strokes) { result in
            XCTAssertEqual(result?.match?.symbol, ChordRecognitionCompendium.match("Bb∆7")?.symbol)
            XCTAssertNotNil(result?.onlineEvidence)
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(fixture.requestCount, 1)
    }

    func testOfflineAndDisabledNeverAskForAnAccountOrSendInk() {
        for enabled in [false, true] {
            let fixture = Fixture { _ in XCTFail("must not upload"); return (500, Data()) }
            defer { fixture.close() }
            let done = expectation(description: "local fallback")
            let client = fixture.client(tokenProvider: { XCTFail("must not request auth"); return nil },
                                        online: false, enabled: { enabled })
            client.recognize(strokes: Self.strokes) { result in XCTAssertNil(result); done.fulfill() }
            wait(for: [done], timeout: 1)
            XCTAssertEqual(fixture.requestCount, 0)
        }
    }

    func testSignedOutAndAnonKeyTokensFallBackWithoutHTTPRequest() {
        for token in [nil, "sb_publishable_not_user_auth"] as [String?] {
            let fixture = Fixture { _ in XCTFail("must not upload"); return (500, Data()) }
            defer { fixture.close() }
            let client = fixture.client(tokenProvider: { token })
            let done = expectation(description: "signed out")
            client.recognize(strokes: Self.strokes) { result in XCTAssertNil(result); done.fulfill() }
            wait(for: [done], timeout: 1)
            XCTAssertEqual(fixture.requestCount, 0)
        }
    }

    func testConcurrentIdenticalTargetsShareOneRequestAndEachFinishExactlyOnce() {
        let fixture = Fixture { request in
            Thread.sleep(forTimeInterval: 0.04)
            return (200, try Self.reply(Self.body(request), chord: "E∆7"))
        }
        defer { fixture.close() }
        let client = fixture.client()
        let done = expectation(description: "three coalesced callers")
        done.expectedFulfillmentCount = 3
        done.assertForOverFulfill = true
        for _ in 0..<3 {
            client.recognize(strokes: Self.strokes) { result in XCTAssertNotNil(result); done.fulfill() }
        }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(fixture.requestCount, 1)
    }

    func testDeadlineIncludesSlowAuthenticationAndNeverUploadsAfterward() {
        let fixture = Fixture { _ in XCTFail("auth timed out before upload"); return (500, Data()) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            try await Task.sleep(nanoseconds: 2_000_000_000)
            return "user.jwt.token"
        }, timeout: 0.06)
        let done = expectation(description: "bounded auth deadline")
        done.assertForOverFulfill = true
        client.recognize(strokes: Self.strokes) { result in XCTAssertNil(result); done.fulfill() }
        wait(for: [done], timeout: 0.8)
        XCTAssertEqual(fixture.requestCount, 0)
    }

    func testSuccessfulSourceCacheIsScopedToCurrentUserToken() {
        let token = LockedValue("user.jwt.token")
        let fixture = Fixture { request in (200, try Self.reply(Self.body(request))) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: { token.get() })
        for index in 0..<3 {
            if index == 2 { token.set("other.jwt.token") }
            let done = expectation(description: "cached read \(index)")
            client.recognize(strokes: Self.strokes) { result in XCTAssertNotNil(result); done.fulfill() }
            wait(for: [done], timeout: 2)
            XCTAssertEqual(fixture.requestCount, index == 2 ? 2 : 1)
        }
    }

    func testFiveCurrentSourcesRemainBoundedUnderHeldAuthentication() {
        let authCalls = LockedValue(0)
        let fixture = Fixture { _ in XCTFail("held auth must not upload"); return (500, Data()) }
        defer { fixture.close() }
        let diagnostics = OnlineChordInkTechnicalDiagnostics()
        let capture = diagnostics.beginCapture()
        let client = fixture.client(tokenProvider: {
            authCalls.update { $0 += 1 }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            return "user.jwt.token"
        }, timeout: 0.1, diagnostics: diagnostics)
        let done = expectation(description: "five callers all handed back locally")
        done.expectedFulfillmentCount = 5
        done.assertForOverFulfill = true
        for index in 0..<5 {
            let source = [InkStroke(points: [.init(x: Double(index), y: 0, timeOffset: nil)])]
            client.recognize(strokes: source) { result in XCTAssertNil(result); done.fulfill() }
        }
        wait(for: [done], timeout: 1)
        XCTAssertLessThanOrEqual(authCalls.get(), 5)
        XCTAssertEqual(fixture.requestCount, 0)
        let report = diagnostics.finishCaptureReport(capture)
        XCTAssertTrue(report.isComplete)
        XCTAssertLessThanOrEqual(report.events.map(\.activeSources).max() ?? 0, 4)
    }

    func testObsoletePrefixesReleaseCapacityForTheCompleteTargetWithoutCooldown() {
        let oldSourcesAreCurrent = LockedValue(true)
        let authCalls = LockedValue(0)
        let held = expectation(description: "four obsolete prefix requests admitted")
        held.expectedFulfillmentCount = 4
        let fixture = Fixture { request in (200, try Self.reply(Self.body(request), chord: "Cmaj7")) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            let ordinal = authCalls.modify { $0 += 1; return $0 }
            if ordinal <= 4 {
                held.fulfill()
                // Deliberately finish even after cancellation. Its late nil
                // path must not add a cooldown or finish the newer request.
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            return "user.jwt.token"
        })
        for count in 1...4 {
            client.recognize(strokes: Array(Self.evolvingSource.prefix(count)),
                             isCurrent: { oldSourcesAreCurrent.get() }) { _ in
                XCTFail("An obsolete prefix must not publish or request local fallback")
            }
        }
        wait(for: [held], timeout: 1)
        oldSourcesAreCurrent.set(false)
        let full = expectation(description: "complete target reaches online recognition")
        full.assertForOverFulfill = true
        client.recognize(strokes: Self.evolvingSource, isCurrent: { true }) { result in
            XCTAssertEqual(result?.match?.symbol, ChordRecognitionCompendium.match("Cmaj7")?.symbol)
            XCTAssertNotNil(result?.onlineEvidence)
            full.fulfill()
        }
        wait(for: [full], timeout: 2)
        XCTAssertEqual(authCalls.get(), 5)
        XCTAssertEqual(fixture.requestCount, 1)
    }

    func testSupersessionPreservesAnIndependentCurrentChordRequest() {
        let oldSourcesAreCurrent = LockedValue(true)
        let releaseIndependent = LockedValue(false)
        let authCalls = LockedValue(0)
        let held = expectation(description: "one independent target and three prefixes admitted")
        held.expectedFulfillmentCount = 4
        let fixture = Fixture { request in (200, try Self.reply(Self.body(request), chord: "Cmaj7")) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            let ordinal = authCalls.modify { $0 += 1; return $0 }
            if ordinal <= 4 {
                held.fulfill()
                while !releaseIndependent.get() { try await Task.sleep(nanoseconds: 5_000_000) }
            }
            return "user.jwt.token"
        })
        let independent = expectation(description: "independent target remains owned")
        independent.assertForOverFulfill = true
        client.recognize(strokes: Self.strokes, isCurrent: { true }) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            independent.fulfill()
        }
        for count in 1...3 {
            client.recognize(strokes: Array(Self.evolvingSource.prefix(count)),
                             isCurrent: { oldSourcesAreCurrent.get() }) { _ in
                XCTFail("Obsolete source must not publish")
            }
        }
        wait(for: [held], timeout: 1)
        oldSourcesAreCurrent.set(false)
        let latest = expectation(description: "latest target is not starved")
        latest.assertForOverFulfill = true
        client.recognize(strokes: Self.evolvingSource, isCurrent: { true }) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            latest.fulfill()
        }
        wait(for: [latest], timeout: 2)
        releaseIndependent.set(true)
        wait(for: [independent], timeout: 2)
        XCTAssertEqual(authCalls.get(), 5)
        XCTAssertEqual(fixture.requestCount, 2)
    }

    func testSameSourceNewOperationTakesOverAnAlreadyHeldHTTPRequest() {
        let oldOperationIsCurrent = LockedValue(true)
        let releaseNetwork = LockedValue(false)
        let authCalls = LockedValue(0)
        let firstNetwork = expectation(description: "original exact-source HTTP request is held")
        let duplicateAuth = expectation(description: "handoff does not start a replacement request")
        duplicateAuth.isInverted = true
        let fixture = Fixture { request in
            firstNetwork.fulfill()
            while !releaseNetwork.get() { Thread.sleep(forTimeInterval: 0.005) }
            return (200, try Self.reply(Self.body(request)))
        }
        defer { releaseNetwork.set(true); fixture.close() }
        let client = fixture.client(tokenProvider: {
            if authCalls.modify({ $0 += 1; return $0 }) > 1 { duplicateAuth.fulfill() }
            return "user.jwt.token"
        })
        client.recognize(strokes: Self.strokes, isCurrent: { oldOperationIsCurrent.get() }) { _ in
            XCTFail("The replaced operation must not receive the answer")
        }
        wait(for: [firstNetwork], timeout: 1)
        // This is the missing ordering case: the old consumer becomes stale
        // BEFORE a new operation asks for the same still-in-flight source.
        oldOperationIsCurrent.set(false)
        let current = expectation(description: "new operation inherits the exact-source request")
        current.assertForOverFulfill = true
        client.recognize(strokes: Self.strokes, isCurrent: { true }) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            current.fulfill()
        }
        wait(for: [duplicateAuth], timeout: 0.1)
        releaseNetwork.set(true)
        wait(for: [current], timeout: 2)
        XCTAssertEqual(authCalls.get(), 1)
        XCTAssertEqual(fixture.requestCount, 1)
    }

    func testSharedCropKeepsItsCurrentConsumerWhenAnotherConsumerBecomesObsolete() {
        let firstIsCurrent = LockedValue(true)
        let releaseAuth = LockedValue(false)
        let authCalls = LockedValue(0)
        let held = expectation(description: "shared crop authentication held")
        let fixture = Fixture { request in (200, try Self.reply(Self.body(request))) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            authCalls.update { $0 += 1 }
            held.fulfill()
            while !releaseAuth.get() { try await Task.sleep(nanoseconds: 5_000_000) }
            return "user.jwt.token"
        })
        client.recognize(strokes: Self.strokes, isCurrent: { firstIsCurrent.get() }) { _ in
            XCTFail("Obsolete consumer must not receive its coalesced answer")
        }
        let current = expectation(description: "current consumer receives shared answer")
        current.assertForOverFulfill = true
        client.recognize(strokes: Self.strokes, isCurrent: { true }) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            current.fulfill()
        }
        wait(for: [held], timeout: 1)
        firstIsCurrent.set(false)
        releaseAuth.set(true)
        wait(for: [current], timeout: 2)
        XCTAssertEqual(authCalls.get(), 1)
        XCTAssertEqual(fixture.requestCount, 1)
    }

    func testAReplyWithNoCurrentConsumerIsNotCached() {
        let sourceIsCurrent = LockedValue(true)
        let networkCalls = LockedValue(0)
        let firstNetwork = expectation(description: "first source already reached the network")
        let obsoleteCallback = expectation(description: "obsolete consumer receives nothing")
        obsoleteCallback.isInverted = true
        let fixture = Fixture { request in
            let ordinal = networkCalls.modify { $0 += 1; return $0 }
            if ordinal == 1 {
                firstNetwork.fulfill()
                Thread.sleep(forTimeInterval: 0.04)
            }
            return (200, try Self.reply(Self.body(request)))
        }
        defer { fixture.close() }
        let client = fixture.client()
        client.recognize(strokes: Self.strokes, isCurrent: { sourceIsCurrent.get() }) { _ in
            obsoleteCallback.fulfill()
        }
        wait(for: [firstNetwork], timeout: 1)
        sourceIsCurrent.set(false)
        // Let the first valid HTTP answer finish with zero current consumers,
        // without admission of another request pruning it first.
        wait(for: [obsoleteCallback], timeout: 0.2)
        let current = expectation(description: "new owner performs its own read")
        current.assertForOverFulfill = true
        client.recognize(strokes: Self.strokes, isCurrent: { true }) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            current.fulfill()
        }
        wait(for: [current], timeout: 2)
        XCTAssertEqual(fixture.requestCount, 2)
    }

    func testRapidCurrentSourceChangesCoalesceBeforeAnyUpstreamRequest() {
        let generation = LockedValue(0)
        let diagnostics = OnlineChordInkTechnicalDiagnostics()
        let capture = diagnostics.beginCapture()
        let fixture = Fixture { request in (200, try Self.reply(Self.body(request), chord: "Cmaj7")) }
        defer { fixture.close() }
        let client = fixture.client(admissionDelay: 0.15, diagnostics: diagnostics)
        let done = expectation(description: "complete current source receives one online answer")
        done.assertForOverFulfill = true
        for count in 1...6 {
            generation.set(count)
            client.recognize(strokes: Array(Self.evolvingSource.prefix(count)), isCurrent: { generation.get() == count }) { result in
                guard count == 6 else { XCTFail("Obsolete construction must not publish"); return }
                XCTAssertNotNil(result?.onlineEvidence)
                done.fulfill()
            }
            if count < 6 { Thread.sleep(forTimeInterval: 0.025) }
        }
        wait(for: [done], timeout: 2)
        let report = diagnostics.finishCaptureReport(capture)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(fixture.requestCount, 1)
        XCTAssertEqual(report.events.filter { $0.phase == .requestStarted }.count, 1)
        XCTAssertGreaterThanOrEqual(report.events.filter { $0.phase == .superseded }.count, 5)
    }

    func testIndependentChordAdmissionIsNotResetByContinuingNeighborConstruction() {
        let stableStarted = LockedValue(false)
        let generation = LockedValue(0)
        let stableImage = OnlineChordInkRasterizer.pngData(strokes: Self.strokes)!.base64EncodedString()
        let fixture = Fixture { request in
            let body = try Self.body(request)
            if body["imagePNGBase64"] as? String == stableImage { stableStarted.set(true) }
            return (200, try Self.reply(body))
        }
        defer { fixture.close() }
        let client = fixture.client(timeout: 2, admissionDelay: 0.15)
        let stable = expectation(description: "independent chord completes while neighbor keeps changing")
        client.recognize(strokes: Self.strokes, isCurrent: { true }) { result in
            XCTAssertNotNil(result?.onlineEvidence)
            stable.fulfill()
        }
        var count = 0
        let limit = Date().addingTimeInterval(1)
        repeat {
            count += 1
            generation.set(count)
            let version = count
            let source = [InkStroke(points: [.init(x: Double(count), y: 5, timeOffset: 0),
                                            .init(x: Double(count) + 2, y: 11, timeOffset: 0.1)])]
            client.recognize(strokes: source, isCurrent: { generation.get() == version }) { _ in }
            Thread.sleep(forTimeInterval: 0.015)
        } while !stableStarted.get() && Date() < limit
        XCTAssertTrue(stableStarted.get(), "An unrelated source must not restart this chord's admission clock")
        generation.set(-1)
        wait(for: [stable], timeout: 2)
    }

    func testSuccessfulCacheHitDoesNotPayAnotherAdmissionGrace() {
        let diagnostics = OnlineChordInkTechnicalDiagnostics()
        let fixture = Fixture { request in (200, try Self.reply(Self.body(request))) }
        defer { fixture.close() }
        let client = fixture.client(admissionDelay: 0.25, diagnostics: diagnostics)
        let first = expectation(description: "first uncached answer")
        client.recognize(strokes: Self.strokes) { result in XCTAssertNotNil(result); first.fulfill() }
        wait(for: [first], timeout: 2)
        let capture = diagnostics.beginCapture()
        let second = expectation(description: "cached answer")
        client.recognize(strokes: Self.strokes) { result in XCTAssertNotNil(result); second.fulfill() }
        wait(for: [second], timeout: 2)
        let report = diagnostics.finishCaptureReport(capture)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(fixture.requestCount, 1)
        XCTAssertEqual(report.events.filter { $0.phase == .cacheHit }.count, 1)
        XCTAssertFalse(report.events.contains { $0.phase == .admissionCoalescing || $0.phase == .requestStarted })
    }

    func testObservedPathLossImmediatelyReleasesHeldAuthenticationToLocalFallback() {
        let diagnostics = OnlineChordInkTechnicalDiagnostics()
        let capture = diagnostics.beginCapture()
        let authStarted = expectation(description: "authentication is still pending")
        let fixture = Fixture { _ in XCTFail("offline source must not upload"); return (500, Data()) }
        defer { fixture.close() }
        let client = fixture.client(tokenProvider: {
            authStarted.fulfill()
            try await Task.sleep(nanoseconds: 2_000_000_000)
            return "user.jwt.token"
        }, timeout: 1, diagnostics: diagnostics)
        let done = expectation(description: "observed offline path returns immediately")
        done.assertForOverFulfill = true
        client.recognize(strokes: Self.strokes) { result in XCTAssertNil(result); done.fulfill() }
        wait(for: [authStarted], timeout: 1)
        client.updateObservedNetworkAvailability(false)
        wait(for: [done], timeout: 0.3)
        let report = diagnostics.finishCaptureReport(capture)
        XCTAssertTrue(report.isComplete)
        XCTAssertTrue(report.events.contains { $0.phase == .fallback && $0.reason == .offline })
        XCTAssertFalse(report.events.contains { $0.phase == .requestStarted || $0.reason == .requestTimeout })
        XCTAssertEqual(fixture.requestCount, 0)
    }

    func testTechnicalCaptureIsOptInBoundedAndMarksDroppedEvents() throws {
        let diagnostics = OnlineChordInkTechnicalDiagnostics()
        var constructed = 0
        func event() -> OnlineChordInkTechnicalEvent {
            constructed += 1
            return OnlineChordInkTechnicalEvent(attemptID: UUID(), phase: .admitted, elapsedMilliseconds: 0)
        }
        diagnostics.record(event())
        XCTAssertEqual(constructed, 0, "Disabled capture must not construct diagnostic payloads")
        let capture = diagnostics.beginCapture(limit: 2)
        for _ in 0..<5 { diagnostics.record(event()) }
        XCTAssertEqual(constructed, 2)
        let invalid = diagnostics.finishCaptureReport(UUID())
        XCTAssertFalse(invalid.isComplete)
        let report = diagnostics.finishCaptureReport(capture)
        XCTAssertEqual(report.events.count, 2)
        XCTAssertEqual(report.droppedEventCount, 3)
        XCTAssertFalse(report.isComplete)
        diagnostics.record(event())
        XCTAssertEqual(constructed, 2)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(report.events[0])) as? [String: Any])
        XCTAssertTrue(Set(fields.keys).isSubset(of: ["attemptID", "phase", "elapsedMilliseconds", "durationMilliseconds",
            "httpStatus", "serverAttemptID", "reason", "activeSources", "waitingSources", "pendingSources", "currentConsumers"]))
    }

    func testTechnicalCaptureRecordsServerCorrelationAndFallbackWithoutContent() {
        let serverID = UUID()
        let diagnostics = OnlineChordInkTechnicalDiagnostics()
        let fixture = Fixture(responseHeaders: ["x-ichart-recognition-attempt": serverID.uuidString]) { request in
            var body = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.reply(Self.body(request))) as? [String: Any])
            body["status"] = "uncertain"; body["chord"] = NSNull()
            return (200, try JSONSerialization.data(withJSONObject: body))
        }
        defer { fixture.close() }
        let capture = diagnostics.beginCapture()
        let client = fixture.client(diagnostics: diagnostics)
        let done = expectation(description: "explicit abstention falls back")
        client.recognize(strokes: Self.strokes) { result in XCTAssertNil(result); done.fulfill() }
        wait(for: [done], timeout: 2)
        let report = diagnostics.finishCaptureReport(capture)
        XCTAssertTrue(report.isComplete)
        XCTAssertTrue(report.events.contains { $0.phase == .responseReceived && $0.serverAttemptID == serverID })
        XCTAssertTrue(report.events.contains { $0.phase == .fallback && $0.reason == .providerAbstained })
        XCTAssertFalse(report.events.contains { $0.reason == .success })
    }

    func testRateLimitMalformedAndMismatchedResponsesQuietlyFallBack() {
        for kind in ["rate", "malformed", "wrong-id", "uncertain", "oversized"] {
            let fixture = Fixture { request in
                switch kind {
                case "rate": return (429, Data())
                case "malformed": return (200, Data("not JSON".utf8))
                case "wrong-id": return (200, try Self.reply(["requestID": UUID().uuidString]))
                case "uncertain":
                    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.reply(Self.body(request))) as? [String: Any])
                    object["status"] = "uncertain"
                    return (200, try JSONSerialization.data(withJSONObject: object))
                default: return (200, Data(repeating: 32, count: 16 * 1_024 + 1))
                }
            }
            defer { fixture.close() }
            let client = fixture.client()
            let done = expectation(description: kind)
            client.recognize(strokes: Self.strokes) { result in XCTAssertNil(result, kind); done.fulfill() }
            wait(for: [done], timeout: 2)
        }
    }

    func testRasterizerBoundsAndPreservesSmallDotAlongsideTallRoot() throws {
        let source = Self.strokes + [InkStroke(points: [.init(x: 37, y: 4, timeOffset: nil)])]
        let data = try XCTUnwrap(OnlineChordInkRasterizer.pngData(strokes: source))
        XCTAssertLessThanOrEqual(data.count, OnlineChordInkRasterizer.maximumImageBytes)
        let image = try XCTUnwrap(UIImage(data: data))
        XCTAssertGreaterThanOrEqual(image.size.width, 96)
        XCTAssertGreaterThanOrEqual(image.size.height, 96)
        XCTAssertLessThanOrEqual(max(image.size.width, image.size.height), 768)
        XCTAssertEqual(Array(data.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        XCTAssertNil(OnlineChordInkRasterizer.pngData(strokes: []))
        XCTAssertNil(OnlineChordInkRasterizer.pngData(strokes: [.init(points: [.init(x: .infinity, y: 0, timeOffset: nil)])]))
    }

    private static let strokes = [InkStroke(points: [
        .init(x: 10, y: 0, timeOffset: 0), .init(x: 0, y: 10, timeOffset: 0.1),
        .init(x: 0, y: 25, timeOffset: 0.2), .init(x: 12, y: 30, timeOffset: 0.3)
    ])]

    /// Public synthetic geometry, never a copy of a user's handwriting.
    private static let evolvingSource = (0..<6).map { index in
        InkStroke(points: [
            .init(x: 30 + Double(index) * 8, y: 5, timeOffset: 0),
            .init(x: 34 + Double(index) * 8, y: 18, timeOffset: 0.1)
        ], creationTimeOffset: Double(index) * 0.25)
    }

    private static func body(_ request: URLRequest) throws -> [String: Any] {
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
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private static func reply(_ request: [String: Any], chord: String = "C") throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "requestID": try XCTUnwrap(request["requestID"] as? String), "status": "recognized", "chord": chord,
            "alternatives": [], "provider": "openai", "model": "gpt-6-luna"
        ])
    }
}

private final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ newValue: Value) { lock.lock(); value = newValue; lock.unlock() }
    func update(_ transform: (inout Value) -> Void) { lock.lock(); transform(&value); lock.unlock() }
    func modify<Result>(_ transform: (inout Value) -> Result) -> Result {
        lock.lock(); defer { lock.unlock() }; return transform(&value)
    }
}

private final class Fixture {
    let host = "online-chord-\(UUID().uuidString.lowercased()).test"
    let session: URLSession
    private let lock = NSLock()
    private var requests = 0
    var requestCount: Int { lock.lock(); defer { lock.unlock() }; return requests }
    init(responseHeaders: [String: String] = [:], handler: @escaping (URLRequest) throws -> (Int, Data)) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OnlineChordURLProtocol.self]
        session = URLSession(configuration: config)
        OnlineChordURLProtocol.install(host: host, headers: responseHeaders) { [weak self] request in
            self?.lock.lock(); self?.requests += 1; self?.lock.unlock()
            return try handler(request)
        }
    }
    func client(tokenProvider: @escaping () async throws -> String? = { "user.jwt.token" },
                online: Bool = true, enabled: @escaping () -> Bool = { true }, timeout: TimeInterval = 1,
                admissionDelay: TimeInterval = 0,
                diagnostics: OnlineChordInkTechnicalDiagnostics = .shared) -> OnlineChordInkRecognizer {
        OnlineChordInkRecognizer(backendURL: URL(string: "https://\(host)")!, publishableKey: "public-project-key",
                                 tokenProvider: tokenProvider, session: session, isNetworkAvailable: { online },
                                 isEnabled: enabled, timeout: timeout, admissionDelay: admissionDelay, diagnostics: diagnostics)
    }
    func close() { session.invalidateAndCancel(); OnlineChordURLProtocol.remove(host: host) }
}

private final class OnlineChordURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private struct Stub {
        let headers: [String: String]
        let respond: (URLRequest) throws -> (Int, Data)
    }
    private static var handlers: [String: Stub] = [:]
    static func install(host: String, headers: [String: String] = [:], handler: @escaping (URLRequest) throws -> (Int, Data)) {
        lock.lock(); handlers[host] = Stub(headers: headers, respond: handler); lock.unlock()
    }
    static func remove(host: String) { lock.lock(); handlers.removeValue(forKey: host); lock.unlock() }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); let handler = Self.handlers[request.url!.host!]; Self.lock.unlock()
        do {
            guard let handler else { throw URLError(.unsupportedURL) }
            let (status, body) = try handler.respond(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: handler.headers.merging(["Content-Type": "application/json"], uniquingKeysWith: { first, _ in first }))!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
#endif
