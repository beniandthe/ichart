#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

final class ChordInkTargetClockIdentityTests: XCTestCase {
    func testUniformOriginShiftHasStableIdentityWithoutChangingOriginalOwnership() {
        let original = source(origin: 8)
        let rebased = source(origin: 0)
        let first = request(original)
        var current = first
        current.requestID = UUID()
        current.drawingData = Data([9, 8])
        current.strokes = rebased
        let firstKey = ChordInkRecognitionIncrementalTargetKey(request: first)
        let currentKey = ChordInkRecognitionIncrementalTargetKey(request: current)
        XCTAssertEqual(firstKey, currentKey)
        XCTAssertEqual(Set([firstKey, currentKey]).count, 1)
        XCTAssertEqual(first.collectingTargetLifecycle.ownership.preparedStrokes, original)
        XCTAssertEqual(current.collectingTargetLifecycle.ownership.preparedStrokes, rebased)
        XCTAssertNotEqual(first.collectingTargetLifecycle.ownership, current.collectingTargetLifecycle.ownership,
            "Only recognition identity is relative; original ownership timing must stay intact")
        let normalized = ChordInkRecognitionTargetClock.relativeStrokes(original)
        XCTAssertEqual(normalized, rebased)
        XCTAssertEqual(normalized.map(\.points), original.map(\.points))
        XCTAssertEqual(normalized.map(\.bounds), original.map(\.bounds))
        XCTAssertEqual(original.map(\.creationTimeOffset), [8, 8.25])
    }

    func testGenuineWithinTargetTimingPointOrderAndGeometryChangesInvalidateIdentity() {
        let baseline = request(source(origin: 8))
        let key = ChordInkRecognitionIncrementalTargetKey(request: baseline)
        var variants = [[InkStroke]]()
        var changed = source(origin: 0); changed[1].creationTimeOffset = 0.5; variants.append(changed)
        changed = source(origin: 0); changed[0].points[1].timeOffset = 0.2; variants.append(changed)
        changed = source(origin: 0); changed[0].points[1].x += 1; variants.append(changed)
        changed = source(origin: 0); changed[0].points.removeLast(); variants.append(changed)
        changed = source(origin: 0); changed.reverse(); variants.append(changed)
        changed = source(origin: 0); changed[0].creationTimeOffset = nil; variants.append(changed)
        for variant in variants {
            var current = baseline; current.strokes = variant
            XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: current))
        }
    }

    func testIncompleteOrNonfiniteClockDataIsRetainedRatherThanGuessed() {
        var partial = source(origin: 8)
        partial[0].creationTimeOffset = nil
        XCTAssertEqual(ChordInkRecognitionTargetClock.relativeStrokes(partial), partial)
        var nonfinite = source(origin: 8)
        nonfinite[1].creationTimeOffset = .infinity
        XCTAssertEqual(ChordInkRecognitionTargetClock.relativeStrokes(nonfinite), nonfinite)
    }

    func testReviewOptionsTargetsAndFrozenEvaluationScopesRemainSeparate() {
        let baseline = request(source(origin: 8))
        let key = ChordInkRecognitionIncrementalTargetKey(request: baseline)
        var changed = baseline; changed.requiresEditReview = true
        XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: changed))
        changed = baseline; changed.requiresManualReviewOnly = true
        XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: changed))
        changed = baseline; changed.options = .includingSymbolLedgerDiagnostics
        XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: changed))
        changed = baseline; changed.target.measureID = UUID()
        XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: changed))
        changed = baseline; changed.target.fraction = 0.8
        XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: changed))
        changed = baseline; changed.laneLocation = .init(systemIndex: 1, fraction: 0.4)
        XCTAssertNotEqual(key, ChordInkRecognitionIncrementalTargetKey(request: changed))
        var evaluation = baseline
        evaluation.evaluationContext = .init(runID: UUID(), profile: PersonalInkSnapshot(profile: PersonalInkProfile()))
        changed = evaluation; changed.strokes = source(origin: 0)
        XCTAssertNotEqual(ChordInkRecognitionIncrementalTargetKey(request: evaluation),
            ChordInkRecognitionIncrementalTargetKey(request: changed),
            "A paused/frozen experiment keeps its original exact input identity")
    }

    func testVisibleMaskEditStillInvalidatesIdentityWhileUniformClockShiftDoesNot() throws {
        let locations = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 20),
                         CGPoint(x: 20, y: 20), CGPoint(x: 20, y: 0)]
        let points = locations.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.05,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 10))
        let ink = PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor)
        let full = PKStroke(ink: ink, path: path, transform: .identity, mask: nil, randomSeed: 1047)
        let mask = UIBezierPath(rect: CGRect(x: -2, y: -2, width: 13, height: 25))
        let clipped = PKStroke(ink: ink, path: path, transform: .identity, mask: mask, randomSeed: 1047)
        let original = PencilKitInkAdapter.inkStrokes(from: PKDrawing(strokes: [full]))
        let edited = PencilKitInkAdapter.inkStrokes(from: PKDrawing(strokes: [clipped]))
        XCTAssertFalse(edited.isEmpty)
        XCTAssertNotEqual(original, edited)
        let first = request(original)
        var current = first; current.strokes = edited
        XCTAssertNotEqual(ChordInkRecognitionIncrementalTargetKey(request: first),
            ChordInkRecognitionIncrementalTargetKey(request: current))
    }

    func testLocalCacheReusesOnlyOriginShiftAndPublishesLatestOriginalSource() {
        let reader = ClockIdentityNativeReader()
        let session = ChordInkRecognitionSession(queue: .init(label: "clock-identity-native"),
            recognizer: reader, allowsPersonalInk: false)
        let original = request(source(origin: 8))
        let first = expectation(description: "original local read")
        session.start(request: original) { payload in
            XCTAssertEqual(payload.strokes, original.strokes)
            first.fulfill()
        }
        wait(for: [first], timeout: 1)
        var rebased = original; rebased.requestID = UUID(); rebased.strokes = source(origin: 0)
        rebased.drawingData = Data([2, 3, 4])
        let second = expectation(description: "same target with current envelope")
        session.start(request: rebased) { payload in
            XCTAssertTrue(payload.timing.cacheHit)
            XCTAssertEqual(payload.drawingData, rebased.drawingData)
            XCTAssertEqual(payload.strokes, rebased.strokes)
            XCTAssertEqual(payload.targetLifecycle?.ownership.preparedStrokes, rebased.strokes)
            second.fulfill()
        }
        wait(for: [second], timeout: 1)
        XCTAssertEqual(reader.inputs, [original.strokes], "The local reader retains the original timing input")
        rebased.strokes[1].creationTimeOffset = 0.5
        let third = expectation(description: "changed within-target timing reads again")
        session.start(request: rebased) { payload in
            XCTAssertFalse(payload.timing.cacheHit)
            third.fulfill()
        }
        wait(for: [third], timeout: 1)
        XCTAssertEqual(reader.inputs.count, 2)
    }

    @MainActor
    func testIncrementalTransportLeasesReconcileTheWholeCensusWithoutReusingObsoletePublication() async throws {
        let provider = ClockIdentityLeaseProvider()
        let session = ChordInkRecognitionSession(queue: .init(label: "clock-identity-leases"),
            recognizer: ClockIdentityNativeReader(), onlineRecognizer: provider, allowsPersonalInk: false)
        let a = request(source(origin: 8))
        var b = request(source(origin: 10))
        b.strokes[0].points[0].x += 100
        var publications: [UUID] = []
        session.startIncremental(requests: [a, b]) { publications.append($0.requestID) }
        await provider.waitForCalls(2)
        let old = provider.calls
        session.cancelIncrementalWork()
        XCTAssertTrue(old.allSatisfy { !$0.isCurrent() }, "Explicit cancellation must release every lease")
        var nextA = a; nextA.requestID = UUID(); nextA.strokes = source(origin: 0)
        nextA.target.measureID = UUID()
        var nextB = b; nextB.requestID = UUID()
        nextB.strokes = ChordInkRecognitionTargetClock.relativeStrokes(b.strokes)
        nextB.target.measureID = UUID()
        session.startIncremental(requests: [nextA, nextB]) { publications.append($0.requestID) }
        await provider.waitForCalls(4)
        XCTAssertTrue(old.allSatisfy { $0.isCurrent() },
            "All unchanged inputs receive a resource lease before the first replacement asks transport to prune")
        old.forEach { $0.completion(ClockIdentityLeaseProvider.answer) }
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertTrue(publications.isEmpty, "A source lease is not permission to publish an obsolete target envelope")
        let replacements = Array(provider.calls.suffix(2))
        replacements.forEach { $0.completion(ClockIdentityLeaseProvider.answer) }
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(Set(publications), Set([nextA.requestID, nextB.requestID]))
        nextB.requestID = UUID(); nextB.strokes[0].points[0].x += 1
        session.startIncremental(requests: [nextA, nextB]) { _ in }
        await provider.waitForCalls(5)
        let aLease = try XCTUnwrap(old.first { $0.strokes.first?.points.first?.x == 0 })
        let bLease = try XCTUnwrap(old.first { $0.strokes.first?.points.first?.x != 0 })
        XCTAssertTrue(aLease.isCurrent())
        XCTAssertFalse(bLease.isCurrent(), "A real visible-source edit must release only the changed target")
        session.cancelPendingWork()
        XCTAssertTrue(provider.calls.allSatisfy { !$0.isCurrent() })
    }

    private func source(origin: Double) -> [InkStroke] {
        [InkStroke(points: [.init(x: 0, y: 0, timeOffset: 0), .init(x: 12, y: 24, timeOffset: 0.05)],
                   creationTimeOffset: origin),
         InkStroke(points: [.init(x: 18, y: 0, timeOffset: 0), .init(x: 28, y: 24, timeOffset: 0.05)],
                   creationTimeOffset: origin + 0.25)]
    }
    private func request(_ strokes: [InkStroke]) -> ChordInkRecognitionSessionRequest {
        .init(requestID: UUID(), scheduledAt: Date(), requestedDelay: 0,
            strokes: strokes, drawingData: Data([1]), target: (UUID(), 0.4), options: .live)
    }
}

private final class ClockIdentityLeaseProvider: OnlineChordInkRecognizing {
    struct Call {
        let strokes: [InkStroke]
        let isCurrent: () -> Bool
        let completion: (ChordInkRecognitionResult?) -> Void
    }
    static let answer = ChordInkRecognitionResult(rawCandidates: ["C"], glyphCandidates: [],
        match: ChordRecognitionCompendium.match("C"), confidence: 0,
        onlineEvidence: .init(provider: "openai", model: "gpt-6.1-terra"))
    private let lock = NSLock()
    private var recorded: [Call] = []
    var calls: [Call] { lock.withLock { recorded } }
    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        recognize(strokes: strokes, isCurrent: { true }, completion: completion)
    }
    func recognize(strokes: [InkStroke], isCurrent: @escaping () -> Bool,
        completion: @escaping (ChordInkRecognitionResult?) -> Void) {
        lock.withLock { recorded.append(.init(strokes: strokes, isCurrent: isCurrent, completion: completion)) }
    }
    func waitForCalls(_ count: Int) async {
        let deadline = Date().addingTimeInterval(1)
        while calls.count < count && Date() < deadline { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(calls.count, count)
    }
}

private final class ClockIdentityNativeReader: ChordInkRecognizing {
    private let lock = NSLock()
    private var captured: [[InkStroke]] = []
    var inputs: [[InkStroke]] { lock.lock(); defer { lock.unlock() }; return captured }
    func recognize(strokes: [InkStroke], options: ChordInkRecognitionOptions) -> ChordInkRecognitionResult {
        lock.lock(); captured.append(strokes); lock.unlock()
        return .init(rawCandidates: ["C"], glyphCandidates: [],
            match: ChordRecognitionCompendium.match("C"), confidence: 4.5)
    }
}
#endif
