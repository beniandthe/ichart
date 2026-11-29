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

    @MainActor
    func testManualDrawingChangeKeepsOnlyExactSurvivingSourceLeasesAndNeverOldPublication() async throws {
        let provider = ClockIdentityLeaseProvider()
        let session = ChordInkRecognitionSession(queue: .init(label: "manual-visible-resource-lease"),
            recognizer: ClockIdentityNativeReader(), onlineRecognizer: provider, allowsPersonalInk: false)
        let f = pencilStroke(x: 0, seed: 40), g = pencilStroke(x: 100, seed: 41)
        let sourceStrokes = PencilKitInkAdapter.inkStrokes(from: PKDrawing(strokes: [f, g]))
        let requests = [f, g].enumerated().map { index, stroke in
            var value = request([sourceStrokes[index]])
            value.drawingData = PKDrawing(strokes: [stroke]).dataRepresentation()
            return value
        }
        var oldPublished = false
        session.startBatch(requests: requests) { _ in oldPublished = true }
        await provider.waitForCalls(2)
        let calls = provider.calls
        let fLease = try XCTUnwrap(calls.first { $0.strokes[0].points[0].x == 0 })
        let gLease = try XCTUnwrap(calls.first { $0.strokes[0].points[0].x == 100 })
        // Ordinary Pencil begin still has both exact old targets visible.
        session.cancelPendingWork(preservingManualSourcesIn: PKDrawing(strokes: [f, g]))
        XCTAssertTrue(fLease.isCurrent()); XCTAssertTrue(gLease.isCurrent())
        // The following erase callback proves that only G still exists.
        session.cancelPendingWork(preservingManualSourcesIn: PKDrawing(strokes: [g]))
        XCTAssertFalse(fLease.isCurrent()); XCTAssertTrue(gLease.isCurrent())
        calls.forEach { $0.completion(ClockIdentityLeaseProvider.answer) }
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertFalse(oldPublished, "Keeping a resource lease must not reactivate the canceled Manual operation")
        let clipped = PKStroke(ink: g.ink, path: g.path, transform: g.transform,
            mask: UIBezierPath(rect: CGRect(x: 98, y: -2, width: 8, height: 28)), randomSeed: g.randomSeed)
        session.cancelPendingWork(preservingManualSourcesIn: PKDrawing(strokes: [clipped]))
        XCTAssertFalse(gLease.isCurrent(), "A real bitmap/mask edit must release the obsolete crop")
        session.startBatch(requests: [requests[1]]) { _ in }
        await provider.waitForCalls(3)
        XCTAssertTrue(try XCTUnwrap(provider.calls.last).isCurrent())
        session.cancelPendingWork()
        XCTAssertTrue(provider.calls.allSatisfy { !$0.isCurrent() },
            "Explicit cancellation must clear leases, even when the same drawing remains visible")
    }

    func testResourceContainmentUsesExactVisibleIdentityAndMultiplicity() {
        let original = pencilStroke(x: 100, seed: 51)
        let target = PKDrawing(strokes: [original])
        let unrelated = pencilStroke(x: 300, seed: 52)
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [target], in: PKDrawing(strokes: [unrelated, original])), [true])
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [PKDrawing(strokes: [original, original])], in: target), [false])
        let edited = pencilStroke(x: 101, seed: 51)
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [target], in: PKDrawing(strokes: [edited])), [false])
        let clipped = PKStroke(ink: original.ink, path: original.path, transform: original.transform,
            mask: UIBezierPath(rect: CGRect(x: 98, y: -2, width: 8, height: 28)), randomSeed: original.randomSeed)
        let clippedDrawing = PKDrawing(strokes: [clipped])
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [target], in: clippedDrawing), [false])
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [clippedDrawing], in: clippedDrawing), [true])
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [target], in: PKDrawing()), [false])
    }

    func testResourceProofRejectsDenseAndDuplicateSeedCandidatesBeforeFingerprinting() {
        let original = pencilStroke(x: 100, seed: 71)
        let target = PKDrawing(strokes: [original])
        let maximumStrokes = ChordInkResourceLeaseProofBudget.maximumStrokeCount
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings([target],
            in: PKDrawing(strokes: Array(repeating: original, count: maximumStrokes - 1))), [true])
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings([target],
            in: PKDrawing(strokes: Array(repeating: original, count: maximumStrokes))), [false],
            "Copied paths sharing the desired seed must not cause an unbounded candidate fingerprint pass")
        let dense = denseStroke(seed: 71,
            pointCount: ChordInkResourceLeaseProofBudget.maximumPointCount + 1)
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings([target],
            in: PKDrawing(strokes: [original, dense])), [false],
            "Even though the original survives, an oversized duplicate-seed candidate releases the optional lease")
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(
            [PKDrawing(strokes: [dense])], in: PKDrawing(strokes: [dense])), [false],
            "The expected side has the same conservative allocation budget")
    }

    func testRecordsRepresentativeDenseResourceProofCostWithoutATimingGate() throws {
        let wanted = (0..<24).map { denseStroke(seed: UInt32(10_000 + $0), pointCount: 64) }
        let targets = stride(from: 0, to: wanted.count, by: 2).map {
            PKDrawing(strokes: Array(wanted[$0..<($0 + 2)]))
        }
        let unrelated = (0..<500).map { denseStroke(seed: UInt32(50_000 + $0), pointCount: 8) }
        let current = PKDrawing(strokes: unrelated + wanted)
        let expected = Array(repeating: true, count: targets.count)
        XCTAssertEqual(ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(targets, in: current), expected)
        var milliseconds: [Double] = []
        for _ in 0..<7 {
            let started = ProcessInfo.processInfo.systemUptime
            let actual = ChordInkDraftSourceCoveragePolicy.containsVisibleSourceDrawings(targets, in: current)
            milliseconds.append((ProcessInfo.processInfo.systemUptime - started) * 1_000)
            XCTAssertEqual(actual, expected)
        }
        let sorted = milliseconds.sorted()
        let report: [String: Any] = ["targets": 12, "expectedPaths": 24, "expectedPoints": 1_536,
            "currentPagePaths": 524, "candidatePaths": 24, "candidatePoints": 1_536,
            "unrelatedPagePoints": 4_000, "iterations": milliseconds.count,
            "milliseconds": milliseconds, "medianMilliseconds": sorted[sorted.count / 2],
            "maximumMilliseconds": sorted.last!, "scope": "Simulator synthetic local proof cost; observational, no timing assertion"]
        print("RESOURCE_PROOF_COST " + String(data: try JSONSerialization.data(withJSONObject: report,
            options: [.sortedKeys]), encoding: .utf8)!)
    }

    private func denseStroke(seed: UInt32, pointCount: Int) -> PKStroke {
        let points = (0..<pointCount).map { index in
            PKStrokePoint(location: CGPoint(x: Double(index % 100), y: Double(index % 13)),
                timeOffset: Double(index) * 0.001, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
    }

    private func pencilStroke(x: CGFloat, seed: UInt32) -> PKStroke {
        let locations = [CGPoint(x: x, y: 0), CGPoint(x: x, y: 20), CGPoint(x: x + 20, y: 20)]
        let points = locations.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.05,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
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
