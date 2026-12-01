#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class ChordInkRetainedSplitReanchorPolicyTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_400)
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testRetargetsExactRetainedSourceAfterSplitAndPreservesCorrectionsInBothStyles() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            let before = try state(for: fixture.drawing, layout: fixture.original, frame: fixture.frame, style: style)
            let after = try XCTUnwrap(reanchor(before, fixture))
            let canonical = try state(for: fixture.drawing, layout: fixture.destination,
                frame: fixture.frame, style: style)
            XCTAssertEqual(after.draftChords.count, 2)
            for (old, fresh) in zip(before.draftChords, after.draftChords) {
                XCTAssertEqual(fresh.id, old.id)
                XCTAssertEqual(fresh.drawingData, old.drawingData)
                XCTAssertEqual(fresh.selectedText, old.selectedText)
                XCTAssertEqual(fresh.candidateTexts, old.candidateTexts)
                XCTAssertEqual(fresh.bestCandidateText, old.bestCandidateText)
                XCTAssertEqual(fresh.recognitionResult, old.recognitionResult)
                XCTAssertEqual(fresh.confidence, old.confidence)
                XCTAssertEqual(fresh.measureID, fixture.rightID)
                XCTAssertEqual(fresh.measureIndex, 2)
                XCTAssertNotEqual(fresh.measureID, old.measureID)
                XCTAssertEqual(fresh.targetLifecycle?.stage, .collecting)
                XCTAssertNotEqual(fresh.targetLifecycle?.generationID, old.targetLifecycle?.generationID)
                XCTAssertEqual(fresh.targetLifecycle?.anchor, fresh.anchor)
                XCTAssertNil(ChordInkAutomaticRenderPolicy.automaticCandidateText(for: fresh),
                    "A stale frozen result must not render before the new owner is reacquired")
                let source = try PKDrawing(data: fresh.drawingData)
                let matches = canonical.draftChords.filter { draft in
                    guard let preparedSource = try? PKDrawing(data: draft.drawingData) else { return false }
                    return ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                        expected: source, current: preparedSource)
                }
                XCTAssertEqual(matches.count, 1)
                let target = try XCTUnwrap(matches.first)
                XCTAssertEqual(fresh.targetFraction, target.targetFraction,
                    "The full shipping preparation pass supplies the canonical destination fraction")
                XCTAssertEqual(fresh.laneLocation, target.laneLocation)
            }
            XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                expected: fixture.drawing, current: fixture.drawing))
        }
    }

    func testRejectsChangedOrDuplicateSourceOwnershipInBothStyles() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            let before = try state(for: fixture.drawing, layout: fixture.original, frame: fixture.frame, style: style)
            var changed = fixture
            let changedStroke = PKDrawing(strokes: [fixture.drawing.strokes[0]])
                .transformed(using: CGAffineTransform(translationX: 1, y: 0)).strokes[0]
            changed.drawing = PKDrawing(strokes: [changedStroke] + Array(fixture.drawing.strokes.dropFirst()))
            XCTAssertNil(reanchor(before, changed))
            var duplicate = before
            var extra = try XCTUnwrap(before.draftChords.first)
            extra.id = UUID()
            duplicate.draftChords.append(extra)
            XCTAssertNil(reanchor(duplicate, fixture))
        }
    }

    func testRejectsFullPreparationSplittingAnOldCombinedOwnerInBothStyles() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            let single = try draft(for: fixture.drawing, layout: fixture.original, frame: fixture.frame)
            let before = ChordPreviewState(draftChords: [single], layoutPageSize: pageSize)
            XCTAssertNil(reanchor(before, fixture),
                "Old correction text cannot be copied to either half of a newly split source group")
        }
    }

    func testRejectsFullPreparationMergingPreviouslySeparateOwnersInBothStyles() throws {
        for style in styles {
            var fixture = try makeFixture(style)
            let lane = try XCTUnwrap(fixture.original.systems.first?.measures.first?.chordWritingFrame)
            let origin = CGPoint(x: lane.minX + lane.width * 0.65 - fixture.frame.minX,
                y: lane.minY + 8 - fixture.frame.minY)
            let left = stroke([CGPoint(x: origin.x + 20, y: origin.y),
                CGPoint(x: origin.x + 5, y: origin.y),
                CGPoint(x: origin.x, y: origin.y + 5),
                CGPoint(x: origin.x, y: origin.y + 20),
                CGPoint(x: origin.x + 5, y: origin.y + 25),
                CGPoint(x: origin.x + 20, y: origin.y + 25)], seed: 21)
            let arm = stroke([CGPoint(x: origin.x + 8, y: origin.y + 12),
                CGPoint(x: origin.x + 22, y: origin.y + 12)], seed: 22)
            fixture.drawing = PKDrawing(strokes: [left, arm])
            let fresh = ChordInkRecognitionPreparation.prepare(.init(requestID: UUID(), scheduledAt: .now,
                requestedDelay: 0, drawingData: fixture.drawing.dataRepresentation(), chordFrame: fixture.frame,
                pageLayout: fixture.destination, flow: .draftPreview, options: .live, layoutStyle: style))
            XCTAssertTrue(fresh.barlines.isEmpty)
            XCTAssertTrue(fresh.endings.isEmpty)
            guard case .ready(let requests, _) = fresh.outcome else {
                XCTFail("The merge fixture must be recognized as chord source")
                throw NSError(domain: "RetainedSplitFixture", code: 2)
            }
            XCTAssertEqual(requests.count, 1,
                "This control must exercise an actual fresh merge, rather than structural refusal")
            let drafts = try [left, arm].map { try draft(for: PKDrawing(strokes: [$0]),
                layout: fixture.original, frame: fixture.frame) }
            let before = ChordPreviewState(draftChords: drafts, layoutPageSize: pageSize)
            XCTAssertNil(reanchor(before, fixture),
                "Two old correction rows cannot claim one newly merged source group")
        }
    }

    func testRejectsInputRegionOrPhysicalStaffMovementInBothStyles() throws {
        for style in styles {
            var fixture = try makeFixture(style)
            let before = try state(for: fixture.drawing, layout: fixture.original, frame: fixture.frame, style: style)
            fixture.destination.pageBounds.size.width += 1
            XCTAssertNil(reanchor(before, fixture))
            fixture = try makeFixture(style)
            let sameSource = try state(for: fixture.drawing, layout: fixture.original, frame: fixture.frame, style: style)
            // The input region remains identical; the staff-row invariant is
            // independently required before source can take a new anchor.
            fixture.destination.systems[0].staffLineYPositions.append(999)
            XCTAssertEqual(LeadSheetActiveInkScope.chordWritingRegion(for: fixture.original),
                LeadSheetActiveInkScope.chordWritingRegion(for: fixture.destination))
            XCTAssertNil(reanchor(sameSource, fixture))
        }
    }


    func testIndependentTrailingRequestRequiresExplicitProofAndNeverInheritsTheOldCorrectionInBothStyles() throws {
        for style in styles {
            let proof = try makeTrailingProofFixture(style)
            XCTAssertNil(reanchorWithTrailingProof(proof, unknownIndices: nil),
                "The default path must still refuse a full preparation containing an extra request")
            let after = try XCTUnwrap(reanchorWithTrailingProof(proof, unknownIndices: [2]))
            try assertOnlyOldOwnerWasReanchored(after, proof: proof)
        }
    }

    func testIndependentTrailingBarlineRequiresExplicitProofAndStaysUnadoptedInBothStyles() throws {
        for style in styles {
            var proof = try makeTrailingProofFixture(style)
            let lane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingRegion(for: proof.fixture.original)
                .inputFrames.first)
            let first = proof.fixture.drawing.strokes[0]
            let x = proof.fixture.drawing.strokes[1].renderBounds.midX
            let laterBar = stroke([CGPoint(x: x, y: lane.minY + lane.height * 0.08 - proof.fixture.frame.minY),
                CGPoint(x: x, y: lane.maxY - lane.height * 0.08 - proof.fixture.frame.minY)], seed: 81)
            proof.fixture.drawing = PKDrawing(strokes: [first, laterBar])
            proof.originalDrawing = PKDrawing(strokes: [proof.originalDrawing.strokes[0], first, laterBar])
            let prepared = prepare(proof.fixture.drawing, fixture: proof.fixture)
            XCTAssertEqual(prepared.barlines.count, 1,
                "This positive control must really prepare an extra structural target")
            XCTAssertEqual(prepared.barlines.first?.ownedSourceStrokeIndices, Set([1]))
            guard case .ready(let requests, _) = prepared.outcome else {
                XCTFail("The old chord must remain a separate real prepared request")
                throw NSError(domain: "RetainedTrailingProofFixture", code: 1)
            }
            XCTAssertEqual(requests.count, 1)
            XCTAssertNil(reanchorWithTrailingProof(proof, unknownIndices: nil))
            let after = try XCTUnwrap(reanchorWithTrailingProof(proof, unknownIndices: [2]))
            try assertOnlyOldOwnerWasReanchored(after, proof: proof)
            XCTAssertTrue(after.draftBarlines.isEmpty,
                "Fresh unknown barlines must not enter the retained census or inherit trust")
        }
    }

    func testTrailingProofRequiresExactUnknownComplementAndValidOriginalDeletionInBothStyles() throws {
        for style in styles {
            let proof = try makeTrailingProofFixture(style)
            for bad: Set<Int> in [[], [-1], [3], [0], [1], [1, 2], [0, 2]] {
                XCTAssertNil(reanchorWithTrailingProof(proof, unknownIndices: bad),
                    "A missing, invalid, selected, or already-owned index cannot prove unknown source: \(bad)")
            }
            XCTAssertNil(reanchorWithTrailingProof(proof, unknownIndices: [2], originalDrawing: nil),
                "An explicit index proof always requires the immutable whole original source")
            for removed: Set<Int> in [[], [-1], [3], [1], [0, 2]] {
                XCTAssertNil(reanchorWithTrailingProof(proof, unknownIndices: [2], removedIndices: removed),
                    "The remaining drawing must equal this exact ordered deletion: \(removed)")
            }
            // A superset proof cannot relabel a represented old owner as unknown.
            var complete = proof
            complete.state = try state(for: proof.fixture.drawing, layout: proof.fixture.original,
                frame: proof.fixture.frame, style: style)
            XCTAssertNil(reanchorWithTrailingProof(complete, unknownIndices: [2]))
        }
    }

    func testTrailingProofDoesNotAuthorizeReorderEraseTransformOrMaskChangesInBothStyles() throws {
        for style in styles {
            let proof = try makeTrailingProofFixture(style)
            var changed = proof
            changed.fixture.drawing = PKDrawing(strokes: Array(proof.fixture.drawing.strokes.reversed()))
            XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]))
            changed = proof
            changed.fixture.drawing = PKDrawing(strokes: [proof.fixture.drawing.strokes[0]])
            XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]))
            for index in proof.fixture.drawing.strokes.indices {
                changed = proof
                var strokes = proof.fixture.drawing.strokes
                strokes[index] = PKDrawing(strokes: [strokes[index]])
                    .transformed(using: CGAffineTransform(translationX: 1, y: 0)).strokes[0]
                changed.fixture.drawing = PKDrawing(strokes: strokes)
                XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]),
                    "Exact original-source validation applies to known and unknown strokes alike")
            }
            changed = proof
            let raw = proof.fixture.drawing.strokes[1]
            let bounds = raw.renderBounds
            let masked = PKStroke(ink: raw.ink, path: raw.path, transform: raw.transform,
                mask: UIBezierPath(rect: CGRect(x: bounds.minX, y: bounds.minY,
                    width: bounds.width / 2, height: bounds.height)), randomSeed: raw.randomSeed)
            changed.fixture.drawing = PKDrawing(strokes: [proof.fixture.drawing.strokes[0], masked])
            XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]))
        }
    }

    func testTrailingProofCannotSplitMergeDuplicateOrReinterpretKnownSourceInBothStyles() throws {
        for style in styles {
            let proof = try makeTrailingProofFixture(style, includesSecondAuthoredRow: true)
            var duplicate = proof
            var extra = try XCTUnwrap(proof.state.draftChords.first)
            extra.id = UUID()
            duplicate.state.draftChords.append(extra)
            XCTAssertNil(reanchorWithTrailingProof(duplicate, unknownIndices: [2]))

            // Both existing separated words are deliberately claimed by one old owner.
            // The real full preparer must continue to split that old combined claim.
            var split = proof
            let secondMeasureID = try XCTUnwrap(proof.fixture.authoredSecondMeasureID)
            let laterRow = try XCTUnwrap(proof.fixture.original.systems.first { row in
                row.measures.contains { $0.chordInkTargetMeasureID == secondMeasureID }
            })
            let laterFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                for: laterRow, paperFrame: proof.fixture.original.paperFrame(for: laterRow)))
            let laterPoint = CGPoint(x: laterFrame.midX - proof.fixture.frame.minX,
                y: laterFrame.midY - proof.fixture.frame.minY)
            let extraUnknown = tinyUnparsedStroke(at: laterPoint, seed: 90)
            split.fixture.drawing = PKDrawing(strokes: proof.fixture.drawing.strokes + [extraUnknown])
            split.originalDrawing = PKDrawing(strokes: [proof.originalDrawing.strokes[0]] + split.fixture.drawing.strokes)
            split.state.draftChords = [try draft(for: proof.fixture.drawing,
                layout: proof.fixture.original, frame: proof.fixture.frame)]
            let splitOwner = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(
                for: XCTUnwrap(split.state.draftChords.first), in: split.state, source: split.fixture.drawing))
            XCTAssertEqual(splitOwner.originalStrokeIndices, Set([0, 1]))
            XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.trailingInkIsIndependent(
                unknownIndices: [3], selectedIndices: [0], drawing: split.originalDrawing,
                layout: proof.fixture.original, sourceFrame: proof.fixture.frame))
            let freshSplit = prepare(split.fixture.drawing, fixture: split.fixture)
            guard case .ready(let splitRequests, _) = freshSplit.outcome else {
                XCTFail("The split control must reach real chord preparation")
                throw NSError(domain: "RetainedTrailingProofFixture", code: 2)
            }
            XCTAssertEqual(splitRequests.count, 2)
            let splitSources = try splitRequests.map { try PKDrawing(data: $0.drawingData) }
            var separatelyClaimed = Set<Int>()
            for known in proof.fixture.drawing.strokes {
                let expected = PKDrawing(strokes: [known])
                let matches = splitSources.indices.filter {
                    ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expected,
                        current: splitSources[$0])
                }
                guard matches.count == 1, let match = matches.first,
                      separatelyClaimed.insert(match).inserted else {
                    XCTFail("The actual split must give each original known word one exact separate whole request")
                    throw NSError(domain: "RetainedTrailingProofFixture", code: 7)
                }
            }
            XCTAssertEqual(separatelyClaimed.count, splitRequests.count)
            XCTAssertNil(reanchorWithTrailingProof(split, unknownIndices: [3]),
                "Even a valid independent complement cannot let one old owner split into fresh requests")

            // Reuse the shipping merge fixture's close arm: it is independent of the
            // earlier consumed source, but is NOT independent of the retained word.
            var merged = proof
            let lane = try XCTUnwrap(proof.fixture.original.systems.first?.measures.first?.chordWritingFrame)
            let origin = CGPoint(x: lane.minX + lane.width * 0.65 - proof.fixture.frame.minX,
                y: lane.minY + 8 - proof.fixture.frame.minY)
            let word = stroke([CGPoint(x: origin.x + 20, y: origin.y),
                CGPoint(x: origin.x + 5, y: origin.y), CGPoint(x: origin.x, y: origin.y + 5),
                CGPoint(x: origin.x, y: origin.y + 20), CGPoint(x: origin.x + 5, y: origin.y + 25),
                CGPoint(x: origin.x + 20, y: origin.y + 25)], seed: 91)
            let suffix = stroke([CGPoint(x: origin.x + 8, y: origin.y + 12),
                CGPoint(x: origin.x + 22, y: origin.y + 12)], seed: 92)
            merged.fixture.drawing = PKDrawing(strokes: [word, suffix])
            merged.originalDrawing = PKDrawing(strokes: [proof.originalDrawing.strokes[0], word, suffix])
            merged.state.draftChords = [try draft(for: PKDrawing(strokes: [word]),
                layout: proof.fixture.original, frame: proof.fixture.frame)]
            XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.trailingInkIsIndependent(
                unknownIndices: [2], selectedIndices: [0], drawing: merged.originalDrawing,
                layout: proof.fixture.original, sourceFrame: proof.fixture.frame))
            let freshMerge = prepare(merged.fixture.drawing, fixture: merged.fixture)
            guard case .ready(let mergeRequests, _) = freshMerge.outcome else {
                XCTFail("The suffix control must reach real chord preparation")
                throw NSError(domain: "RetainedTrailingProofFixture", code: 3)
            }
            XCTAssertTrue(freshMerge.barlines.isEmpty)
            XCTAssertTrue(freshMerge.endings.isEmpty)
            XCTAssertEqual(mergeRequests.count, 1,
                "This rejection must exercise a real merged known+unknown word")
            XCTAssertNil(reanchorWithTrailingProof(merged, unknownIndices: [2]),
                "An independent trailing proof cannot copy old text onto a close suffix or merged source")

            // A stale chord claim over a real structural line cannot be reassigned
            // or hidden by allowing other fresh unknown targets.
            var reinterpreted = proof
            let row = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingRegion(for: proof.fixture.original)
                .inputFrames.first)
            let x = proof.fixture.drawing.strokes[0].renderBounds.midX
            let knownBar = stroke([CGPoint(x: x, y: row.minY + row.height * 0.08 - proof.fixture.frame.minY),
                CGPoint(x: x, y: row.maxY - row.height * 0.08 - proof.fixture.frame.minY)], seed: 93)
            reinterpreted.fixture.drawing = PKDrawing(strokes: [knownBar, proof.fixture.drawing.strokes[1]])
            reinterpreted.originalDrawing = PKDrawing(strokes: [proof.originalDrawing.strokes[0], knownBar,
                proof.fixture.drawing.strokes[1]])
            reinterpreted.state.draftChords = [try draft(for: PKDrawing(strokes: [knownBar]),
                layout: proof.fixture.original, frame: proof.fixture.frame)]
            let freshStructural = prepare(reinterpreted.fixture.drawing, fixture: reinterpreted.fixture)
            XCTAssertEqual(freshStructural.barlines.count, 1)
            XCTAssertEqual(freshStructural.barlines.first?.ownedSourceStrokeIndices, Set([0]))
            XCTAssertNil(reanchorWithTrailingProof(reinterpreted, unknownIndices: [2]))
        }
    }

    func testTrailingProofRetainsPhysicalRowAndSourceFrameGuardsInBothStyles() throws {
        for style in styles {
            let proof = try makeTrailingProofFixture(style)
            var changed = proof
            changed.fixture.destination.pageBounds.size.width += 1
            XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]))
            changed = proof
            changed.fixture.destination.systems[0].staffLineYPositions.append(999)
            XCTAssertEqual(LeadSheetActiveInkScope.chordWritingRegion(for: changed.fixture.original),
                LeadSheetActiveInkScope.chordWritingRegion(for: changed.fixture.destination))
            XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]))
            changed = proof
            changed.fixture.frame.origin.x += 1
            XCTAssertNil(reanchorWithTrailingProof(changed, unknownIndices: [2]))
        }
    }


    func testUnparsedTrailingSourceCannotMoveOnAnOtherwiseUnrepresentedPhysicalRowInBothStyles() throws {
        for style in styles {
            var proof = try makeTrailingProofFixture(style, includesSecondAuthoredRow: true)
            // Keep both real known words. Single-target fallback deliberately archives
            // all recognition ink and cannot establish an unparsed-unknown control.
            proof.state = try state(for: proof.fixture.drawing, layout: proof.fixture.original,
                frame: proof.fixture.frame, style: style)
            let knownStrokes = proof.fixture.drawing.strokes
            XCTAssertEqual(knownStrokes.count, 2)
            let oldFirstRow = try XCTUnwrap(proof.fixture.original.systems.first)
            let secondMeasureID = try XCTUnwrap(proof.fixture.authoredSecondMeasureID)
            let unknownRow = try XCTUnwrap(proof.fixture.original.systems.first { row in
                row.measures.contains { $0.chordInkTargetMeasureID == secondMeasureID }
            })
            let destinationUnknownRow = try XCTUnwrap(proof.fixture.destination.systems.first { row in
                row.measures.contains { $0.chordInkTargetMeasureID == secondMeasureID }
            })
            XCTAssertEqual(unknownRow.index, destinationUnknownRow.index)
            XCTAssertNotEqual(unknownRow.index, oldFirstRow.index)
            let row = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                for: unknownRow, paperFrame: proof.fixture.original.paperFrame(for: unknownRow)))
            let origin = CGPoint(x: row.midX - proof.fixture.frame.minX,
                y: row.midY - proof.fixture.frame.minY)
            let unparsed = tinyUnparsedStroke(at: origin, seed: 94)
            proof.fixture.drawing = PKDrawing(strokes: knownStrokes + [unparsed])
            proof.originalDrawing = PKDrawing(strokes: [proof.originalDrawing.strokes[0]] + knownStrokes + [unparsed])
            XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.trailingInkIsIndependent(
                unknownIndices: [3], selectedIndices: [0], drawing: proof.originalDrawing,
                layout: proof.fixture.original, sourceFrame: proof.fixture.frame))
            let visibleContext = ChordInkDraftVisibleStrokePolicy.structuralVisibleDrawingContext(
                from: proof.fixture.drawing, chordFrame: proof.fixture.frame, pageLayout: proof.fixture.destination)
            XCTAssertEqual(visibleContext.originalStrokeIndices, [0, 1])
            XCTAssertEqual(visibleContext.invisibleStrokeIndices, Set([2]))
            let prepared = prepare(proof.fixture.drawing, fixture: proof.fixture)
            XCTAssertEqual(prepared.visibleStrokeCount, 2)
            XCTAssertEqual(prepared.ignoredInvisibleStrokeCount, 1)
            XCTAssertTrue(prepared.barlines.isEmpty)
            XCTAssertTrue(prepared.endings.isEmpty)
            guard case .ready(let requests, let usesBatch) = prepared.outcome,
                  usesBatch, requests.count == 2 else {
                XCTFail("The unparsed-source control requires exactly two real batch requests for its known words")
                throw NSError(domain: "RetainedTrailingProofFixture", code: 4)
            }
            let preparedDrawings = try requests.map { try PKDrawing(data: $0.drawingData) }
            var matchedRequests = Set<Int>()
            for old in proof.state.draftChords {
                let oldSource = try PKDrawing(data: old.drawingData)
                let matches = preparedDrawings.indices.filter {
                    ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                        expected: oldSource, current: preparedDrawings[$0])
                }
                guard matches.count == 1, let match = matches.first,
                      matchedRequests.insert(match).inserted else {
                    XCTFail("Every known word must retain one exact whole prepared source; unknown ink must not join it")
                    throw NSError(domain: "RetainedTrailingProofFixture", code: 6)
                }
                let owner = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(
                    for: old, in: proof.state, source: proof.fixture.drawing))
                XCTAssertTrue(owner.originalStrokeIndices.isDisjoint(with: [2]))
                XCTAssertEqual(requests[match].laneLocation?.systemIndex, oldFirstRow.index)
            }
            XCTAssertEqual(matchedRequests.count, requests.count,
                "No prepared request may claim the later unknown raw mark")
            _ = try XCTUnwrap(reanchorWithTrailingProof(proof, unknownIndices: [3]))
            let destinationIndex = try XCTUnwrap(proof.fixture.destination.systems.firstIndex { row in
                row.measures.contains { $0.chordInkTargetMeasureID == secondMeasureID }
            })
            proof.fixture.destination.systems[destinationIndex].staffLineYPositions.append(999)
            XCTAssertEqual(proof.fixture.destination.systems.first?.staffLineYPositions,
                oldFirstRow.staffLineYPositions, "Only the unrepresented later row moves")
            XCTAssertEqual(LeadSheetActiveInkScope.chordWritingRegion(for: proof.fixture.original),
                LeadSheetActiveInkScope.chordWritingRegion(for: proof.fixture.destination))
            XCTAssertNil(reanchorWithTrailingProof(proof, unknownIndices: [3]),
                "Unparsed unknown ink has no old target whose row guard can substitute for whole-row alignment")
        }
    }

    private struct TrailingProofFixture {
        var fixture: Fixture
        var originalDrawing: PKDrawing
        var state: ChordPreviewState
    }

    private func makeTrailingProofFixture(_ style: ChartLayoutStyle,
        includesSecondAuthoredRow: Bool = false) throws -> TrailingProofFixture {
        let fixture = try makeFixture(style, includesSecondAuthoredRow: includesSecondAuthoredRow)
        var retained = try state(for: fixture.drawing, layout: fixture.original, frame: fixture.frame, style: style)
        retained.draftChords = [try XCTUnwrap(retained.draftChords.first)]
        let old = try XCTUnwrap(retained.draftChords.first)
        let owner = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(for: old, in: retained, source: fixture.drawing))
        XCTAssertEqual(owner.originalStrokeIndices, Set([0]),
            "The positive fixture must retain exactly the first real whole request")
        let lane = try XCTUnwrap(fixture.original.systems.first?.measures.first?.chordWritingFrame)
        let consumed = PKDrawing(strokes: [fixture.drawing.strokes[0]]).transformed(using:
            CGAffineTransform(translationX: lane.width * (0.12 - 0.61), y: 0)).strokes[0]
        let original = PKDrawing(strokes: [consumed] + fixture.drawing.strokes)
        XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.trailingInkIsIndependent(
            unknownIndices: [2], selectedIndices: [0], drawing: original,
            layout: fixture.original, sourceFrame: fixture.frame),
            "Acceptance requires a real independently trailing source proof")
        XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
            snapshot: PKDrawing(strokes: Array(original.strokes.dropFirst())), current: fixture.drawing))
        return TrailingProofFixture(fixture: fixture, originalDrawing: original, state: retained)
    }

    private func tinyUnparsedStroke(at origin: CGPoint, seed: UInt32) -> PKStroke {
        // The affine scale follows the existing source-coverage tiny-ink fixture;
        // a small nib alone does not guarantee small rendered bounds in PencilKit.
        let raw = stroke([.zero, CGPoint(x: 0.5, y: 0.5)], seed: seed)
        let tiny = PKDrawing(strokes: [raw]).transformed(using:
            CGAffineTransform(a: 0.1, b: 0, c: 0, d: 0.1, tx: origin.x, ty: origin.y)).strokes[0]
        XCTAssertFalse(tiny.renderBounds.isEmpty)
        XCTAssertFalse(ChordInkDraftVisibleStrokePolicy.isVisible(tiny),
            "The raw source must actually be below recognition visibility: \(tiny.renderBounds)")
        XCTAssertEqual(PencilKitInkAdapter.visibleStrokeFragments(from: tiny).count, 1,
            "Unparsed source must remain a complete visible raw path, not an empty/masked-away stroke")
        return tiny
    }

    private func prepare(_ drawing: PKDrawing, fixture: Fixture) -> ChordInkRecognitionPreparationResult {
        ChordInkRecognitionPreparation.prepare(.init(requestID: UUID(), scheduledAt: .now,
            requestedDelay: 0, drawingData: drawing.dataRepresentation(), chordFrame: fixture.frame,
            pageLayout: fixture.destination, flow: .draftPreview, options: .live, layoutStyle: fixture.style))
    }

    private func reanchorWithTrailingProof(_ proof: TrailingProofFixture, unknownIndices: Set<Int>?,
        removedIndices: Set<Int> = [0]) -> ChordPreviewState? {
        reanchorWithTrailingProof(proof, unknownIndices: unknownIndices,
            originalDrawing: proof.originalDrawing, removedIndices: removedIndices)
    }

    private func reanchorWithTrailingProof(_ proof: TrailingProofFixture, unknownIndices: Set<Int>?,
        originalDrawing: PKDrawing?, removedIndices: Set<Int> = [0]) -> ChordPreviewState? {
        ChordInkRetainedSplitReanchorPolicy.reanchored(state: proof.state, drawing: proof.fixture.drawing,
            originalLayout: proof.fixture.original, destinationLayout: proof.fixture.destination,
            sourceFrame: proof.fixture.frame, layoutStyle: proof.fixture.style,
            originalDrawing: originalDrawing, removingSourceIndices: removedIndices,
            independentTrailingSourceIndices: unknownIndices)
    }

    private func assertOnlyOldOwnerWasReanchored(_ after: ChordPreviewState, proof: TrailingProofFixture) throws {
        XCTAssertEqual(after.draftChords.count, 1)
        XCTAssertTrue(after.draftBarlines.isEmpty)
        XCTAssertTrue(after.draftEndings.isEmpty)
        let old = try XCTUnwrap(proof.state.draftChords.first)
        let fresh = try XCTUnwrap(after.draftChords.first)
        XCTAssertEqual(fresh.id, old.id)
        XCTAssertEqual(fresh.drawingData, old.drawingData)
        XCTAssertEqual(fresh.selectedText, old.selectedText)
        XCTAssertEqual(fresh.candidateTexts, old.candidateTexts)
        XCTAssertEqual(fresh.bestCandidateText, old.bestCandidateText)
        XCTAssertEqual(fresh.recognitionResult, old.recognitionResult)
        XCTAssertEqual(fresh.confidence, old.confidence)
        XCTAssertEqual(fresh.measureID, proof.fixture.rightID)
        XCTAssertEqual(fresh.measureIndex, 2)
        XCTAssertNotEqual(fresh.measureID, old.measureID)
        XCTAssertEqual(fresh.targetLifecycle?.stage, .collecting)
        XCTAssertNotEqual(fresh.targetLifecycle?.generationID, old.targetLifecycle?.generationID)
        XCTAssertEqual(fresh.targetLifecycle?.anchor, fresh.anchor)
        XCTAssertNil(ChordInkAutomaticRenderPolicy.automaticCandidateText(for: fresh))
        let prepared = prepare(proof.fixture.drawing, fixture: proof.fixture)
        guard case .ready(let requests, _) = prepared.outcome else {
            XCTFail("Accepted source must have a canonical full-source request")
            throw NSError(domain: "RetainedTrailingProofFixture", code: 5)
        }
        let matches = requests.filter { request in
            guard let candidate = try? PKDrawing(data: request.drawingData),
                  let source = try? PKDrawing(data: old.drawingData) else { return false }
            return ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: source, current: candidate)
        }
        XCTAssertEqual(matches.count, 1)
        let canonical = try XCTUnwrap(matches.first)
        XCTAssertEqual(fresh.targetFraction, canonical.target.fraction)
        XCTAssertEqual(fresh.laneLocation, canonical.laneLocation)
        let plan = try XCTUnwrap(ChordInkDraftLocalRewritePolicy.plan(for: fresh, in: after,
            source: proof.fixture.drawing))
        XCTAssertEqual(plan.originalStrokeIndices, Set([0]),
            "An extra fresh target must never gain the old correction or join its consumed claim")
        XCTAssertFalse(after.draftChords.contains { draft in
            guard let source = try? PKDrawing(data: draft.drawingData) else { return false }
            return ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                expected: PKDrawing(strokes: [proof.fixture.drawing.strokes[1]]), current: source)
        })
        XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
            snapshot: PKDrawing(strokes: Array(proof.originalDrawing.strokes.dropFirst())),
            current: proof.fixture.drawing), "Every unconsumed raw path remains in the complete live drawing")
        let reopenedInk = try PKDrawing(data: proof.fixture.drawing.dataRepresentation())
        XCTAssertTrue(ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
            snapshot: proof.fixture.drawing, current: reopenedInk),
            "Serializing and reopening the whole resident drawing retains the unknown raw source")
    }

    private struct Fixture {
        var original: LeadSheetPageLayout
        var destination: LeadSheetPageLayout
        var frame: CGRect
        var drawing: PKDrawing
        var rightID: UUID
        var style: ChartLayoutStyle
        var authoredSecondMeasureID: UUID? = nil
    }

    private func makeFixture(_ style: ChartLayoutStyle, includesSecondAuthoredRow: Bool = false) throws -> Fixture {
        var chart = Chart.draft(title: "Retained split source", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: .init(numerator: 4, denominator: 4), staffStyle: .fiveLine,
            startingMeasureCount: includesSecondAuthoredRow ? 2 : 1)
        var authoredSecondMeasureID: UUID?
        if includesSecondAuthoredRow {
            let secondID = try XCTUnwrap(chart.measures.dropFirst().first?.id)
            authoredSecondMeasureID = secondID
            XCTAssertTrue(chart.insertSystemBreak(before: secondID))
            XCTAssertNotNil(chart.setMeasureManualLayoutWidth(600, for: secondID))
            // Multi-measure setup commits earlier measures. This fixture needs
            // the same still-open first measure as the original split control.
            chart.systems[0].measures[0].authoringState = .open
            XCTAssertEqual(chart.measures.first?.authoringState, .open)
        }
        let id = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertNotNil(chart.setMeasureManualLayoutWidth(600, for: id))
        let original = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            includesChordInkContinuationLanes: true)
        let frame = LeadSheetActiveInkScope.chordWritingFrame(for: original)
        let measure = try XCTUnwrap(original.systems.flatMap(\.measures).first { $0.chordInkTargetMeasureID == id })
        let y = measure.chordWritingFrame.minY + 8 - frame.minY
        let x = measure.chordWritingFrame.minX - frame.minX
        let fractions: [CGFloat] = [0.61, 0.84]
        let drawing = PKDrawing(strokes: fractions.enumerated().map { index, fraction in
            let origin = CGPoint(x: x + measure.chordWritingFrame.width * fraction, y: y)
            return stroke([CGPoint(x: origin.x + 20, y: origin.y), origin,
                CGPoint(x: origin.x, y: origin.y + 27),
                CGPoint(x: origin.x + 20, y: origin.y + 27),
                CGPoint(x: origin.x + 20, y: origin.y + 14),
                CGPoint(x: origin.x + 10, y: origin.y + 14)], seed: UInt32(10 + index))
        })
        let rightID = try XCTUnwrap(style == .simpleChordSheet
            ? chart.splitSimpleChordMeasure(id, atFraction: 0.4)
            : chart.splitOpenRhythmSectionMeasure(id, atFraction: 0.4))
        let destination = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            includesChordInkContinuationLanes: true)
        XCTAssertEqual(LeadSheetActiveInkScope.chordWritingRegion(for: original),
            LeadSheetActiveInkScope.chordWritingRegion(for: destination))
        if let secondID = authoredSecondMeasureID {
            let originalOwners = original.systems.filter { row in
                row.measures.contains { $0.chordInkTargetMeasureID == secondID }
            }
            let destinationOwners = destination.systems.filter { row in
                row.measures.contains { $0.chordInkTargetMeasureID == secondID }
            }
            XCTAssertEqual(originalOwners.count, 1)
            XCTAssertEqual(destinationOwners.count, 1)
            let originalSecondRow = try XCTUnwrap(originalOwners.first)
            let destinationSecondRow = try XCTUnwrap(destinationOwners.first)
            XCTAssertNotEqual(originalSecondRow.index, original.systems.first?.index)
            XCTAssertEqual(originalSecondRow.index, destinationSecondRow.index)
            XCTAssertEqual(LeadSheetActiveInkScope.chordWritingSystemInputFrame(for: originalSecondRow,
                paperFrame: original.paperFrame(for: originalSecondRow)),
                LeadSheetActiveInkScope.chordWritingSystemInputFrame(for: destinationSecondRow,
                    paperFrame: destination.paperFrame(for: destinationSecondRow)))
        }
        return Fixture(original: original, destination: destination, frame: frame, drawing: drawing,
            rightID: rightID, style: style, authoredSecondMeasureID: authoredSecondMeasureID)
    }

    private func state(for drawing: PKDrawing, layout: LeadSheetPageLayout, frame: CGRect,
        style: ChartLayoutStyle) throws -> ChordPreviewState {
        let prepared = ChordInkRecognitionPreparation.prepare(.init(requestID: UUID(), scheduledAt: .now,
            requestedDelay: 0, drawingData: drawing.dataRepresentation(), chordFrame: frame,
            pageLayout: layout, flow: .draftPreview, options: .live, layoutStyle: style))
        guard case .ready(let requests, _) = prepared.outcome else {
            XCTFail("The fixture must prepare real retained chord requests")
            throw NSError(domain: "RetainedSplitFixture", code: 1)
        }
        XCTAssertEqual(requests.count, 2)
        return ChordPreviewState(draftChords: requests.map { request in
            ChordInkDraft(input: .init(measureID: request.target.measureID, measureIndex: 1,
                targetFraction: request.target.fraction, visualOrder: request.visualOrder,
                laneLocation: request.laneLocation, layoutPageSize: pageSize,
                drawingData: request.drawingData, candidateTexts: ["G7"], bestCandidateText: "G7",
                confidence: 4.5, strokeCount: request.strokes.count,
                targetLifecycle: request.collectingTargetLifecycle.advanced(to: .stable)), selectedText: "Gmaj7")
        }, layoutPageSize: pageSize)
    }

    private func draft(for drawing: PKDrawing, layout: LeadSheetPageLayout, frame: CGRect) throws -> ChordInkDraft {
        let target = try XCTUnwrap(LeadSheetChordInkRecognitionTargeting.target(
            for: drawing, chordFrame: frame, pageLayout: layout))
        let lane = LeadSheetChordInkRecognitionTargeting.laneLocation(for: drawing, chordFrame: frame, pageLayout: layout)
        return ChordInkDraft(input: .init(measureID: target.measureID, measureIndex: 1,
            targetFraction: target.fraction, laneLocation: lane, layoutPageSize: pageSize,
            drawingData: drawing.dataRepresentation(), candidateTexts: ["G7"], bestCandidateText: "G7",
            confidence: 4.5, strokeCount: drawing.strokes.count), selectedText: "Gmaj7")
    }

    private func reanchor(_ state: ChordPreviewState, _ fixture: Fixture) -> ChordPreviewState? {
        ChordInkRetainedSplitReanchorPolicy.reanchored(state: state, drawing: fixture.drawing,
            originalLayout: fixture.original, destinationLayout: fixture.destination,
            sourceFrame: fixture.frame, layoutStyle: fixture.style)
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        let points = locations.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.01,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: Double(seed))),
            transform: .identity, mask: nil, randomSeed: seed)
    }
}
#endif
