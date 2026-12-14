#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

final class ChordInkDraftLocalRewriteTests: XCTestCase {
    func testRewritingOneChordPreservesNeighborInkExactlyAndDoesNotUseBoundsAsOwnership() throws {
        let source = PKDrawing(strokes: [stroke(10), stroke(80), stroke(140)])
        let target = draft(PKDrawing(strokes: [source.strokes[1]]))
        let plan = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(for: target, source: source))
        XCTAssertEqual(plan.draftID, target.id)
        XCTAssertEqual(plan.originalStrokeIndices, [1])
        let rewritten = try XCTUnwrap(plan.rewrittenDrawing(ifCurrentSource: source))
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: PKDrawing(strokes: [source.strokes[0], source.strokes[2]]), current: rewritten))
        let lookalike = draft(PKDrawing(strokes: [stroke(80, seed: 18)]))
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: lookalike, source: source))
    }

    func testAChangedOrReorderedCanvasCannotApplyEarlierDeletionIndices() throws {
        let source = PKDrawing(strokes: [stroke(10), stroke(80)])
        let plan = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(
            for: draft(PKDrawing(strokes: [source.strokes[0]])), source: source))
        XCTAssertNil(plan.rewrittenDrawing(ifCurrentSource: PKDrawing(strokes: source.strokes + [stroke(150)])))
        XCTAssertNil(plan.rewrittenDrawing(ifCurrentSource: PKDrawing(strokes: Array(source.strokes.reversed()))))
        XCTAssertNil(plan.rewrittenDrawing(ifCurrentSource: PKDrawing(strokes: [stroke(10, seed: 19), source.strokes[1]])))
        XCTAssertEqual(source.strokes.count, 2)
    }

    func testDuplicateSourceIdentityAndRepeatedTargetClaimsFailWithoutDeletingEitherStroke() {
        let original = stroke(10)
        let duplicate = PKDrawing(strokes: [original, original])
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: draft(PKDrawing(strokes: [original])), source: duplicate))
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: draft(duplicate), source: PKDrawing(strokes: [original])))
        XCTAssertEqual(duplicate.strokes.count, 2)
    }

    func testStaleNeighborThatSharesSelectedSourceOwnershipPreventsLocalRewrite() {
        let source = PKDrawing(strokes: [stroke(10), stroke(80)])
        let selected = draft(PKDrawing(strokes: [source.strokes[0]]))
        let independent = draft(PKDrawing(strokes: [source.strokes[1]]))
        XCTAssertNotNil(ChordInkDraftLocalRewritePolicy.plan(for: selected,
            in: ChordPreviewState(draftChords: [selected, independent]), source: source))
        var stale = draft(source)
        stale.isStale = true
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: selected,
            in: ChordPreviewState(draftChords: [selected, stale]), source: source))
        XCTAssertEqual(source.strokes.count, 2)
    }

    func testPartialBitmapFragmentCannotDeleteSharedOriginalStroke() throws {
        let mask = UIBezierPath()
        mask.append(UIBezierPath(rect: CGRect(x: -2, y: -8, width: 16, height: 16)))
        mask.append(UIBezierPath(rect: CGRect(x: 36, y: -8, width: 16, height: 16)))
        let points = stride(from: 0, through: 50, by: 10).map { CGPoint(x: CGFloat($0), y: 0) }
        let original = stroke(points: points, mask: mask)
        let source = PKDrawing(strokes: [original, stroke(90)])
        let fragments = PencilKitInkAdapter.visibleStrokeFragments(from: original)
        XCTAssertEqual(fragments.count, 2)
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: draft(PKDrawing(strokes: [fragments[0]])), source: source))
        let complete = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(
            for: draft(PKDrawing(strokes: fragments)), source: source))
        let rewritten = try XCTUnwrap(complete.rewrittenDrawing(ifCurrentSource: source))
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: PKDrawing(strokes: [source.strokes[1]]), current: rewritten))
    }

    func testMalformedTargetAndEmptyTargetCannotBecomeSuccessfulRewrite() {
        let source = PKDrawing(strokes: [stroke(10)])
        var invalid = draft(source)
        invalid.drawingData = Data("invalid ink".utf8)
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: invalid, source: source))
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: draft(PKDrawing()), source: source))
    }

    func testSharedClaimsPreserveAmbiguousStaleAndUnrepresentedInk() {
        let shared = stroke(10)
        let duplicate = stroke(80)
        let distinct = stroke(140)
        let source = PKDrawing(strokes: [shared, duplicate, duplicate, distinct, stroke(210)])
        let first = draft(PKDrawing(strokes: [shared]))
        var stale = draft(PKDrawing(strokes: [shared, stroke(310)]))
        stale.isStale = true
        let ambiguous = draft(PKDrawing(strokes: [duplicate]))
        let valid = draft(PKDrawing(strokes: [distinct]))
        let state = ChordPreviewState(draftChords: [first, stale, ambiguous, valid])
        let ownership = ChordInkDraftLocalRewritePolicy.Ownership(state: state, source: source)
        XCTAssertEqual(ownership.chordIndices, [valid.id: Set([3])])
        XCTAssertEqual(ownership.unrepresented, [0, 1, 2, 4])
    }

    func testDuplicateIDAndUndecodableNeighborCannotAuthorizeRemoval() {
        let source = PKDrawing(strokes: [stroke(10), stroke(80)])
        let a = draft(PKDrawing(strokes: [source.strokes[0]]))
        var b = draft(PKDrawing(strokes: [source.strokes[1]]))
        b.id = a.id
        XCTAssertNil(ChordInkDraftLocalRewritePolicy.plan(for: a,
            in: ChordPreviewState(draftChords: [a, b]), source: source))
        b.id = UUID()
        b.drawingData = Data([0, 1, 2])
        let ownership = ChordInkDraftLocalRewritePolicy.Ownership(
            state: ChordPreviewState(draftChords: [a, b]), source: source)
        XCTAssertTrue(ownership.chordIndices.isEmpty)
        XCTAssertEqual(ownership.unrepresented, [0, 1])
    }

    func testOneOwnershipPassForLongDraftAndTrailingStroke() {
        // Deliberately reuse seed, creation date and point count. Geometry
        // must distinguish all 72 claims. Timings are diagnostic only.
        let strokes = (0...72).map { stroke(CGFloat($0 * 10)) }
        let source = PKDrawing(strokes: strokes)
        let drafts = (0..<12).map { index -> ChordInkDraft in
            let start = index * 6
            return draft(PKDrawing(strokes: Array(strokes[start..<(start + 6)])))
        }
        let state = ChordPreviewState(draftChords: drafts)
        let start = ProcessInfo.processInfo.systemUptime
        let ownership = ChordInkDraftLocalRewritePolicy.Ownership(state: state, source: source)
        let singlePass = ProcessInfo.processInfo.systemUptime - start
        XCTAssertEqual(ownership.unrepresented, [72])
        XCTAssertEqual(ownership.chordIndices.count, drafts.count)
        let repeatedStart = ProcessInfo.processInfo.systemUptime
        for (index, item) in drafts.enumerated() {
            let expected = Set((index * 6)..<((index + 1) * 6))
            XCTAssertEqual(ownership.chordIndices[item.id], expected)
            XCTAssertEqual(ChordInkDraftLocalRewritePolicy.plan(for: item, in: state,
                source: source)?.originalStrokeIndices, expected)
        }
        let repeated = ProcessInfo.processInfo.systemUptime - repeatedStart
        print("draft_ownership single_pass_ms=\(singlePass * 1000) repeated_plans_ms=\(repeated * 1000)")
    }

    private func draft(_ drawing: PKDrawing) -> ChordInkDraft {
        ChordInkDraft(input: ChordInkDraftInput(measureID: UUID(), measureIndex: 0,
            targetFraction: 0.25, drawingData: drawing.dataRepresentation(), candidateTexts: [],
            bestCandidateText: nil, confidence: 0, strokeCount: drawing.strokes.count))
    }

    private func stroke(_ x: CGFloat, seed: UInt32 = 17) -> PKStroke {
        stroke(points: [CGPoint(x: x, y: 10), CGPoint(x: x + 20, y: 40)], seed: seed)
    }

    private func stroke(points: [CGPoint], mask: UIBezierPath? = nil, seed: UInt32 = 17) -> PKStroke {
        let controls = points.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.1, size: CGSize(width: 2, height: 2),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: controls, creationDate: Date(timeIntervalSinceReferenceDate: 100)),
            transform: .identity, mask: mask, randomSeed: seed)
    }
}
#endif
