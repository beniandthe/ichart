#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit

/// Selective deletion is permitted only for complete, uniquely owned original
/// strokes. A bitmap fragment shared with another chord is never a removable
/// original stroke, even when its bounds overlap the selected preview.
enum ChordInkDraftLocalRewritePolicy {
    struct Plan {
        let draftID: UUID
        let expectedSource: PKDrawing
        let originalStrokeIndices: Set<Int>

        func rewrittenDrawing(ifCurrentSource current: PKDrawing) -> PKDrawing? {
            guard ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                expected: expectedSource, current: current
            ), current.strokes.count == expectedSource.strokes.count,
            // Full source strokes must still occupy these indices. Visible
            // multiset equality alone allows reordering; deletion does not.
            zip(expectedSource.strokes, current.strokes).allSatisfy({ expected, actual in
                ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
                    expected: PKDrawing(strokes: [expected]), current: PKDrawing(strokes: [actual])
                )
            }) else { return nil }
            return PKDrawing(strokes: current.strokes.enumerated().compactMap { index, stroke in
                originalStrokeIndices.contains(index) ? nil : stroke
            })
        }
    }

    /// Build once for a single live source and preview. Structural candidates
    /// and partial retries share this exact partition without decoding each
    /// neighbor or creating temporary single-stroke drawings for every pair.
    struct Ownership {
        let chordIndices: [UUID: Set<Int>]
        let unrepresented: Set<Int>

        init(state: ChordPreviewState, source: PKDrawing) {
            var structural = Set<Int>()
            for barline in state.draftBarlines { structural.formUnion(barline.ownedSourceStrokeIndices) }
            for ending in state.draftEndings { structural.formUnion(ending.sourceStrokeIndices) }
            var remaining = Set(source.strokes.indices).subtracting(structural)
            let drafts = state.draftChords
            let targets = drafts.compactMap { try? PKDrawing(data: $0.drawingData) }
            guard !targets.isEmpty, targets.count == drafts.count,
                  let claims = ChordInkDraftSourceCoveragePolicy.exclusiveWholeStrokeIndices(
                    for: targets, in: source) else {
                chordIndices = [:]
                unrepresented = remaining
                return
            }
            let counts = Dictionary(grouping: drafts, by: \.id).mapValues(\.count)
            var chords: [UUID: Set<Int>] = [:]
            for (draft, claim) in zip(drafts, claims) {
                guard counts[draft.id] == 1, let claim, claim.isDisjoint(with: structural) else { continue }
                chords[draft.id] = claim
                remaining.subtract(claim)
            }
            chordIndices = chords
            unrepresented = remaining
        }
    }

    static func plan(for draft: ChordInkDraft, in state: ChordPreviewState, source: PKDrawing) -> Plan? {
        guard state.draftChords.first(where: { $0.id == draft.id }) == draft,
              let indices = Ownership(state: state, source: source).chordIndices[draft.id] else { return nil }
        return Plan(draftID: draft.id, expectedSource: source, originalStrokeIndices: indices)
    }

    static func plan(for draft: ChordInkDraft, source: PKDrawing) -> Plan? {
        guard let target = try? PKDrawing(data: draft.drawingData),
              let originalIndices = wholeSourceStrokeIndices(for: target, in: source) else { return nil }
        return Plan(draftID: draft.id, expectedSource: source, originalStrokeIndices: originalIndices)
    }

    static func wholeSourceStrokeIndices(for target: PKDrawing, in source: PKDrawing) -> Set<Int>? {
        guard let claims = ChordInkDraftSourceCoveragePolicy.exclusiveWholeStrokeIndices(
            for: [target], in: source) else { return nil }
        return claims[0]
    }
}
#endif
