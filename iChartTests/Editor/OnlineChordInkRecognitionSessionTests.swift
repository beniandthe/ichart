#if canImport(UIKit)
import Foundation
import XCTest
@testable import iChart

final class OnlineChordInkRecognitionSessionTests: XCTestCase {
    func testManualOnlineAnswerWinsBeforeNativeReadAndPreservesExactSource() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let request = request(0)
        let sent = expectation(description: "one cloud crop")
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "online result")
        session.start(request: request) { payload in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(payload.result.match?.displayText, Self.result("Bbmaj7").match?.displayText)
            XCTAssertEqual(payload.requestID, request.requestID)
            XCTAssertEqual(payload.drawingData, request.drawingData)
            XCTAssertEqual(payload.targetLifecycle?.ownership.preparedStrokes, request.strokes)
            XCTAssertEqual(payload.targetLifecycle?.stage, .stable)
            XCTAssertNil(payload.evaluationPrediction)
            done.fulfill()
        }
        wait(for: [sent], timeout: 1)
        XCTAssertEqual(native.callCount, 0, "Cloud is the default, not a rewrite of an already rendered local chord")
        XCTAssertEqual(provider.receivedStrokes, [request.strokes])
        provider.deliver(0, Self.result("Bbmaj7"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(native.callCount, 0)
    }

    func testOfflineNilUsesOriginalNativeResultAndSource() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let request = request(0)
        let sent = expectation(description: "online route consulted")
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "local answer")
        session.start(request: request) { payload in
            XCTAssertEqual(payload.result.match?.displayText, "C")
            XCTAssertEqual(payload.drawingData, request.drawingData)
            done.fulfill()
        }
        wait(for: [sent], timeout: 1)
        provider.deliver(0, nil)
        wait(for: [done], timeout: 1)
        XCTAssertEqual(native.callCount, 1)
    }

    func testDefensiveDeadlineFallsBackOnceAndLateOrDuplicateAnswersCannotReplaceIt() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native, timeout: 0.04)
        let sent = expectation(description: "provider accepted target")
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "deadline still produces local result")
        let unwanted = expectation(description: "late replacement")
        unwanted.isInverted = true
        var count = 0
        session.start(request: request(0)) { payload in
            count += 1
            if count == 1 {
                XCTAssertEqual(payload.result.match?.displayText, "C")
                done.fulfill()
            } else { unwanted.fulfill() }
        }
        wait(for: [sent, done], timeout: 1)
        provider.deliver(0, Self.result("G7"))
        provider.deliver(0, nil)
        wait(for: [unwanted], timeout: 0.12)
        XCTAssertEqual(native.callCount, 1)
    }

    func testManualDuplicateProviderCallbacksPublishOneAnswer() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let sent = expectation(description: "sent")
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "one answer")
        let unwanted = expectation(description: "duplicate")
        unwanted.isInverted = true
        var count = 0
        session.start(request: request(0)) { payload in
            count += 1
            if count == 1 {
                XCTAssertEqual(payload.result.match?.displayText, "G7")
                done.fulfill()
            } else { unwanted.fulfill() }
        }
        wait(for: [sent], timeout: 1)
        provider.deliver(0, Self.result("G7"))
        provider.deliver(0, Self.result("F"))
        wait(for: [done, unwanted], timeout: 0.15)
        XCTAssertEqual(native.callCount, 0)
    }

    func testManualBatchCompletesInRequestOrderWhenOnlineResponsesFinishOutOfOrder() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let requests = [request(0), request(100)]
        let sent = expectation(description: "both targets sent independently")
        sent.expectedFulfillmentCount = 2
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "ordered batch")
        session.startBatch(requests: requests) { payloads in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(payloads.map(\.requestID), requests.map(\.requestID))
            XCTAssertEqual(payloads.compactMap { $0.result.match?.displayText }, ["F", "G7"])
            XCTAssertEqual(payloads.map(\.drawingData), requests.map(\.drawingData))
            done.fulfill()
        }
        wait(for: [sent], timeout: 1)
        provider.deliver(marker: 100, Self.result("G7"))
        provider.deliver(marker: 0, Self.result("F"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(native.callCount, 0)
    }

    func testManualBatchCanMixOnlineSuccessAndOfflineFallbackWithoutReordering() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let requests = [request(0), request(100)]
        let sent = expectation(description: "sent")
        sent.expectedFulfillmentCount = 2
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "mixed ordered batch")
        session.startBatch(requests: requests) { payloads in
            XCTAssertEqual(payloads.map(\.requestID), requests.map(\.requestID))
            XCTAssertEqual(payloads.compactMap { $0.result.match?.displayText }, ["F", "C"])
            done.fulfill()
        }
        wait(for: [sent], timeout: 1)
        provider.deliver(marker: 100, nil)
        provider.deliver(marker: 0, Self.result("F"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(native.callCount, 1)
    }

    func testIncrementalFCanPublishWhileEarlierCloudTargetStillWaits() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let requests = [request(0), request(100)]
        let sent = expectation(description: "independent requests")
        sent.expectedFulfillmentCount = 2
        provider.onRequest = { _ in sent.fulfill() }
        let fast = expectation(description: "second target need not wait for first")
        let slow = expectation(description: "first target later")
        var published: [UUID] = []
        session.startIncremental(requests: requests) { payload in
            published.append(payload.requestID)
            if payload.requestID == requests[1].requestID { fast.fulfill() }
            else { slow.fulfill() }
        }
        wait(for: [sent], timeout: 1)
        provider.deliver(marker: 100, Self.result("F"))
        wait(for: [fast], timeout: 1)
        XCTAssertEqual(published, [requests[1].requestID])
        XCTAssertEqual(native.callCount, 0)
        provider.deliver(marker: 0, Self.result("G7"))
        wait(for: [slow], timeout: 1)
    }

    func testUnchangedCensusReusesInflightCloudReadAndPublishesLatestArchiveEnvelope() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let original = request(0)
        let sent = expectation(description: "one send")
        provider.onRequest = { _ in sent.fulfill() }
        session.startIncremental(requests: [original]) { _ in XCTFail("Superseded census must not publish") }
        wait(for: [sent], timeout: 1)
        var current = original
        current.requestID = UUID()
        current.drawingData = Data([8, 7, 6])
        current.layoutPageSize = CGSize(width: 932, height: 2168)
        let done = expectation(description: "current source envelope")
        session.startIncremental(requests: [current]) { payload in
            XCTAssertEqual(payload.requestID, current.requestID)
            XCTAssertEqual(payload.drawingData, current.drawingData)
            XCTAssertEqual(payload.layoutPageSize, current.layoutPageSize)
            XCTAssertEqual(payload.targetLifecycle?.generationID, current.requestID)
            XCTAssertEqual(payload.targetLifecycle?.ownership.preparedStrokes, original.strokes)
            done.fulfill()
        }
        provider.deliver(0, Self.result("F"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(provider.requestCount, 1)
        XCTAssertEqual(native.callCount, 0)
    }

    func testEditingIncrementalSourceDropsOldCloudReadAndKeepsOnlyCurrentOwnership() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let original = request(0)
        let sent = expectation(description: "first request")
        provider.onRequest = { _ in sent.fulfill() }
        session.startIncremental(requests: [original]) { _ in XCTFail("Edited source must not accept old answer") }
        wait(for: [sent], timeout: 1)
        var edited = original
        edited.requestID = UUID()
        edited.strokes = request(10).strokes
        edited.drawingData = Data([5, 4, 3])
        let second = expectation(description: "edited request")
        provider.onRequest = { _ in second.fulfill() }
        let done = expectation(description: "edited result")
        session.startIncremental(requests: [edited]) { payload in
            XCTAssertEqual(payload.requestID, edited.requestID)
            XCTAssertEqual(payload.strokes, edited.strokes)
            XCTAssertEqual(payload.drawingData, edited.drawingData)
            XCTAssertEqual(payload.result.match?.displayText, "G7")
            done.fulfill()
        }
        wait(for: [second], timeout: 1)
        provider.deliver(marker: 0, Self.result("F"))
        provider.deliver(marker: 10, Self.result("G7"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(native.callCount, 0)
    }

    func testCancellationDropsOnlineAndOfflineCallbacksWithoutReadingLocalInk() {
        for incremental in [false, true] {
            for returnsOnline in [false, true] {
                let provider = HeldOnlineChordRecognizer()
                let native = CountingOnlineFallbackRecognizer()
                let session = makeSession(provider, native)
                let sent = expectation(description: "sent")
                provider.onRequest = { _ in sent.fulfill() }
                let unwanted = expectation(description: "cancelled callback")
                unwanted.isInverted = true
                if incremental {
                    session.startIncremental(requests: [request(0)]) { _ in unwanted.fulfill() }
                } else {
                    session.start(request: request(0)) { _ in unwanted.fulfill() }
                }
                wait(for: [sent], timeout: 1)
                session.cancelPendingWork()
                provider.deliver(0, returnsOnline ? Self.result("F") : nil)
                wait(for: [unwanted], timeout: 0.07)
                XCTAssertEqual(native.callCount, 0)
            }
        }
    }

    func testCloudReadStillHonorsRequestLocalEditReviewAndCannotInventEvaluationEvidence() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        var request = request(0)
        request.requiresEditReview = true
        let sent = expectation(description: "sent")
        provider.onRequest = { _ in sent.fulfill() }
        let done = expectation(description: "request scope preserved")
        session.start(request: request) { payload in
            XCTAssertTrue(payload.result.requiresEditReview)
            XCTAssertEqual(ChordInkRecognitionPolicy.decision(for: payload.result).action, .confirm)
            XCTAssertNil(payload.evaluationPrediction)
            XCTAssertEqual(payload.drawingData, request.drawingData)
            done.fulfill()
        }
        wait(for: [sent], timeout: 1)
        provider.deliver(0, Self.result("F"))
        wait(for: [done], timeout: 1)
    }

    func testFrozenResearchScopesStayLocalInManualSingleBatchAndAutomaticFlows() {
        for flow in 0..<3 {
            let provider = HeldOnlineChordRecognizer()
            let native = CountingOnlineFallbackRecognizer()
            let session = makeSession(provider, native)
            var request = request(0)
            request.evaluationContext = .init(runID: UUID(),
                profile: PersonalInkSnapshot(profile: PersonalInkProfile()))
            provider.onRequest = { _ in XCTFail("Frozen research source must not enter the online transport") }
            let done = expectation(description: "local evaluation flow \(flow)")
            let completion: (ChordInkRecognitionProposalPayload) -> Void = { payload in
                XCTAssertEqual(payload.result.match?.displayText, "C")
                XCTAssertEqual(payload.drawingData, request.drawingData)
                done.fulfill()
            }
            switch flow {
            case 0: session.start(request: request, completion: completion)
            case 1: session.startBatch(requests: [request]) { payloads in
                XCTAssertEqual(payloads.count, 1)
                if let payload = payloads.first { completion(payload) }
            }
            default: session.startIncremental(requests: [request], onTarget: completion)
            }
            wait(for: [done], timeout: 1)
            XCTAssertEqual(provider.requestCount, 0)
            XCTAssertEqual(native.callCount, 1)
        }
    }

    func testGrowingPrefixesExposeObsoleteConsumerGuardsWithoutCancellingAnIndependentTarget() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native, timeout: 6)
        let prefix = request(0)
        var independent = request(100)
        let initial = expectation(description: "first prefix and independent target")
        initial.expectedFulfillmentCount = 2
        provider.onRequest = { _ in initial.fulfill() }
        session.startIncremental(requests: [prefix, independent]) { _ in
            XCTFail("The superseded census must not receive a result")
        }
        wait(for: [initial], timeout: 1)
        for count in [2, 3, 4, 6] {
            var growing = prefix
            growing.requestID = UUID()
            growing.strokes = (0..<count).map { request(Double($0) * 3).strokes[0] }
            growing.drawingData = Data([UInt8(count)])
            independent.requestID = UUID()
            let admitted = expectation(description: "prefix of \(count) strokes")
            provider.onRequest = { _ in admitted.fulfill() }
            session.startIncremental(requests: [growing, independent]) { _ in
                XCTFail("Only the final census callback may receive an answer")
            }
            wait(for: [admitted], timeout: 1)
            for obsoleteCount in [1, 2, 3, 4] where obsoleteCount < count {
                XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: obsoleteCount), false,
                    "Transport must be able to release the obsolete prefix's consumer")
            }
            XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: count), true)
            XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 1), true,
                "A neighboring source change must not invalidate the independent target")
        }
        var latest = prefix
        latest.requestID = UUID()
        latest.strokes = (0..<6).map { request(Double($0) * 3).strokes[0] }
        latest.drawingData = Data([6])
        let independentDone = expectation(description: "independent target publishes without waiting")
        let fullSourceDone = expectation(description: "complete source publishes after its delayed read")
        let latestIndependentID = independent.requestID
        session.startIncremental(requests: [latest, independent]) { payload in
            XCTAssertTrue([latest.requestID, latestIndependentID].contains(payload.requestID))
            if payload.requestID == latest.requestID {
                XCTAssertEqual(payload.strokes, latest.strokes)
                XCTAssertEqual(payload.drawingData, latest.drawingData)
                fullSourceDone.fulfill()
            } else {
                independentDone.fulfill()
            }
        }
        session.cancelBatchWork()
        XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 6), true)
        XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 1), true)
        for count in [1, 2, 3, 4] { provider.deliver(marker: 0, strokeCount: count, Self.result("F")) }
        provider.deliver(marker: 100, Self.result("G7"))
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 2) {
            provider.deliver(marker: 0, strokeCount: 6, Self.result("Cmaj7"))
        }
        wait(for: [independentDone], timeout: 1)
        wait(for: [fullSourceDone], timeout: 3)
        XCTAssertEqual(provider.requestCount, 6, "Four superseded prefixes, one final prefix, one unchanged target")
        XCTAssertEqual(native.callCount, 0)
    }

    func testManualSourceSupersessionExposesOnlyTheLatestOperationAsCurrent() {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let first = expectation(description: "first manual source")
        provider.onRequest = { _ in first.fulfill() }
        session.start(request: request(0)) { _ in XCTFail("Obsolete manual source must not publish") }
        wait(for: [first], timeout: 1)
        XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 1), true)
        let second = expectation(description: "replacement manual source")
        provider.onRequest = { _ in second.fulfill() }
        let current = request(100)
        let done = expectation(description: "latest manual result")
        session.start(request: current) { payload in
            XCTAssertEqual(payload.requestID, current.requestID)
            XCTAssertEqual(payload.strokes, current.strokes)
            XCTAssertEqual(payload.result.match?.displayText, "G7")
            done.fulfill()
        }
        wait(for: [second], timeout: 1)
        XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 1), false)
        XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 1), true)
        provider.deliver(marker: 0, nil)
        provider.deliver(marker: 100, Self.result("G7"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(native.callCount, 0)
    }

    func testManualBatchRetainsUnchangedSourceLeaseButPublishesOnlyTheNewOperation() throws {
        let provider = HeldOnlineChordRecognizer()
        let native = CountingOnlineFallbackRecognizer()
        let session = makeSession(provider, native)
        let a = request(0)
        let b = request(100)
        let initial = expectation(description: "initial manual source census")
        initial.expectedFulfillmentCount = 2
        provider.onRequest = { _ in initial.fulfill() }
        session.startBatch(requests: [a, b]) { _ in XCTFail("The old batch envelope must not publish") }
        wait(for: [initial], timeout: 1)
        let oldAIndex = try XCTUnwrap(provider.requestIndices(marker: 0, strokeCount: 1).first)
        let oldBIndex = try XCTUnwrap(provider.requestIndices(marker: 100, strokeCount: 1).first)
        var currentA = a
        currentA.requestID = UUID()
        currentA.drawingData = Data([0xAA])
        var grownB = b
        grownB.requestID = UUID()
        grownB.strokes.append(request(110).strokes[0])
        grownB.drawingData = Data([0xBB])
        let replaced = expectation(description: "replacement consumers")
        replaced.expectedFulfillmentCount = 2
        provider.onRequest = { _ in replaced.fulfill() }
        let done = expectation(description: "current manual batch")
        session.startBatch(requests: [currentA, grownB]) { payloads in
            XCTAssertEqual(payloads.map(\.requestID), [currentA.requestID, grownB.requestID])
            XCTAssertEqual(payloads.map(\.drawingData), [currentA.drawingData, grownB.drawingData])
            XCTAssertEqual(payloads.compactMap { $0.result.match?.displayText }, ["F", "G7"])
            done.fulfill()
        }
        wait(for: [replaced], timeout: 1)
        XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 1), true,
            "The old A consumer must keep its exact unchanged HTTP source leased until the new owner attaches")
        XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 1), false,
            "The old B prefix is no longer part of the manual source census")
        XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 2), true)
        // A resource lease is not publication permission for the old envelope.
        provider.deliver(oldAIndex, Self.result("C7"))
        provider.deliver(oldBIndex, nil)
        let currentAIndex = try XCTUnwrap(provider.requestIndices(marker: 0, strokeCount: 1).last)
        XCTAssertNotEqual(currentAIndex, oldAIndex)
        provider.deliver(currentAIndex, Self.result("F"))
        provider.deliver(marker: 100, strokeCount: 2, Self.result("G7"))
        wait(for: [done], timeout: 1)
        XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 1), false,
            "Finishing the current batch releases every manual source lease")
        XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 2), false)
        session.cancelPendingWork()
        XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 1), false)
        XCTAssertEqual(native.callCount, 0)
    }

    func testManualAndBatchCancellationMakeEveryTransportConsumerGuardFalse() {
        for batch in [false, true] {
            for cancellation in 0..<4 {
                let provider = HeldOnlineChordRecognizer()
                let native = CountingOnlineFallbackRecognizer()
                let session = makeSession(provider, native)
                let sent = expectation(description: "manual consumers sent")
                sent.expectedFulfillmentCount = batch ? 2 : 1
                provider.onRequest = { _ in sent.fulfill() }
                let unexpected = expectation(description: "cancelled manual result")
                unexpected.isInverted = true
                if batch {
                    session.startBatch(requests: [request(0), request(100)]) { _ in unexpected.fulfill() }
                } else {
                    session.start(request: request(0)) { _ in unexpected.fulfill() }
                }
                wait(for: [sent], timeout: 1)
                switch cancellation {
                case 0: session.cancelPendingWork()
                case 1: session.cancelBatchWork()
                case 2:
                    let empty = expectation(description: "empty manual source census")
                    session.startBatch(requests: []) { payloads in
                        XCTAssertTrue(payloads.isEmpty)
                        empty.fulfill()
                    }
                    wait(for: [empty], timeout: 1)
                default:
                    session.startIncremental(requests: []) { _ in XCTFail("Empty automatic census cannot publish") }
                }
                XCTAssertEqual(provider.isCurrent(marker: 0, strokeCount: 1), false)
                provider.deliver(marker: 0, Self.result("F"))
                if batch {
                    XCTAssertEqual(provider.isCurrent(marker: 100, strokeCount: 1), false)
                    provider.deliver(marker: 100, nil)
                }
                wait(for: [unexpected], timeout: 0.08)
                XCTAssertEqual(native.callCount, 0)
            }
        }
    }

    private func makeSession(_ online: HeldOnlineChordRecognizer, _ native: CountingOnlineFallbackRecognizer,
                             timeout: TimeInterval = 2) -> ChordInkRecognitionSession {
        ChordInkRecognitionSession(queue: DispatchQueue(label: "ichart.tests.online.session.\(UUID())"),
            recognizer: native, onlineRecognizer: online, onlineRecognitionTimeout: timeout,
            allowsPersonalInk: false)
    }

    private func request(_ marker: Double) -> ChordInkRecognitionSessionRequest {
        ChordInkRecognitionSessionRequest(requestID: UUID(), scheduledAt: Date(), requestedDelay: 0,
            strokes: [InkStroke(points: [InkPoint(x: marker, y: 0, timeOffset: 0),
                InkPoint(x: marker + 5, y: 10, timeOffset: 0.1)])],
            drawingData: Data([UInt8(marker)]), target: (UUID(), 0.5), options: .live)
    }

    fileprivate static func result(_ text: String) -> ChordInkRecognitionResult {
        ChordInkRecognitionResult(rawCandidates: [text], glyphCandidates: [],
            match: ChordRecognitionCompendium.match(text), confidence: 4.5)
    }
}

private final class HeldOnlineChordRecognizer: OnlineChordInkRecognizing {
    private let lock = NSLock()
    private struct Request {
        let strokes: [InkStroke]
        let isCurrent: () -> Bool
        let completion: (ChordInkRecognitionResult?) -> Void
    }
    private var requests: [Request] = []
    private var requestHandler: ((Int) -> Void)?
    var onRequest: ((Int) -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return requestHandler
        }
        set {
            lock.lock()
            requestHandler = newValue
            lock.unlock()
        }
    }

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests.count
    }
    var receivedStrokes: [[InkStroke]] {
        lock.lock()
        defer { lock.unlock() }
        return requests.map(\.strokes)
    }
    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        recognize(strokes: strokes, isCurrent: { true }, completion: completion)
    }
    func recognize(strokes: [InkStroke], isCurrent: @escaping () -> Bool,
                   completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        lock.lock()
        let index = requests.count
        requests.append(.init(strokes: strokes, isCurrent: isCurrent, completion: completion))
        let callback = requestHandler
        lock.unlock()
        callback?(index)
    }
    func requestIndices(marker: Double, strokeCount: Int) -> [Int] {
        lock.lock()
        defer { lock.unlock() }
        return requests.indices.filter {
            requests[$0].strokes.first?.points.first?.x == marker && requests[$0].strokes.count == strokeCount
        }
    }
    func isCurrent(marker: Double, strokeCount: Int) -> Bool? {
        lock.lock()
        let predicate = requests.first {
            $0.strokes.first?.points.first?.x == marker && $0.strokes.count == strokeCount
        }?.isCurrent
        lock.unlock()
        return predicate?()
    }
    func deliver(_ index: Int, _ result: ChordInkRecognitionResult?) {
        lock.lock()
        let completion = requests[index].completion
        lock.unlock()
        completion(result)
    }
    func deliver(marker: Double, _ result: ChordInkRecognitionResult?) {
        deliverMatching(marker: marker, strokeCount: nil, result)
    }
    func deliver(marker: Double, strokeCount: Int, _ result: ChordInkRecognitionResult?) {
        deliverMatching(marker: marker, strokeCount: strokeCount, result)
    }
    private func deliverMatching(marker: Double, strokeCount: Int?, _ result: ChordInkRecognitionResult?) {
        lock.lock()
        let completion = requests.first {
            $0.strokes.first?.points.first?.x == marker && (strokeCount == nil || $0.strokes.count == strokeCount)
        }?.completion
        lock.unlock()
        guard let completion else { XCTFail("No such pending target"); return }
        completion(result)
    }
}

private final class CountingOnlineFallbackRecognizer: ChordInkRecognizing {
    private let lock = NSLock()
    private var calls = 0
    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }
    func recognize(strokes: [InkStroke], options: ChordInkRecognitionOptions) -> ChordInkRecognitionResult {
        lock.lock()
        calls += 1
        lock.unlock()
        return OnlineChordInkRecognitionSessionTests.result("C")
    }
}
#endif
