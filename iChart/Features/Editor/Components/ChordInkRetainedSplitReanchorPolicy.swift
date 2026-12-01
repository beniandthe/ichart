#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit

/// Rebuilds retained source anchors after an ordinary divider partitions an
/// open measure. This is source verification, not permission to consume ink:
/// the caller still owns the pen-up, transaction, and glyph collision checks.
@MainActor
enum ChordInkRetainedSplitReanchorPolicy {
    static func reanchored(
        state: ChordPreviewState,
        drawing: PKDrawing,
        originalLayout: LeadSheetPageLayout,
        destinationLayout: LeadSheetPageLayout,
        sourceFrame: CGRect,
        layoutStyle: ChartLayoutStyle,
        originalDrawing: PKDrawing? = nil,
        removingSourceIndices: Set<Int> = [],
        independentTrailingSourceIndices: Set<Int>? = nil
    ) -> ChordPreviewState? {
        let originalRegion = LeadSheetActiveInkScope.chordWritingRegion(for: originalLayout)
        let destinationRegion = LeadSheetActiveInkScope.chordWritingRegion(for: destinationLayout)
        guard layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet,
              originalRegion == destinationRegion,
              originalRegion.frame == sourceFrame,
              originalLayout.pageBounds == destinationLayout.pageBounds,
              state.draftEndings.isEmpty,
              !state.draftChords.isEmpty || !state.draftBarlines.isEmpty else { return nil }

        let remappedBarlines = ChordDraftBarlineDeletionPolicy.remappingSourceIndices(
            state.draftBarlines, afterRemoving: removingSourceIndices)
        guard remappedBarlines.count == state.draftBarlines.count else { return nil }
        var remappedIndependentSourceIndices: Set<Int>?
        if !state.draftBarlines.isEmpty || independentTrailingSourceIndices != nil {
            // Structural claims use indices into the whole original source.
            // Prove that rebasing them refers to those very same raw strokes,
            // rather than a nearby line at the new canonical fraction.
            guard let originalDrawing,
                  removingSourceIndices.allSatisfy(originalDrawing.strokes.indices.contains) else { return nil }
            let retainedSource = PKDrawing(strokes: originalDrawing.strokes.enumerated().compactMap {
                removingSourceIndices.contains($0.offset) ? nil : $0.element
            })
            guard ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
                snapshot: retainedSource, current: drawing) else { return nil }
            if let unknown = independentTrailingSourceIndices {
                guard !unknown.isEmpty,
                      allPhysicalRowsUnchanged(originalLayout: originalLayout,
                        destinationLayout: destinationLayout),
                      unknown.allSatisfy(originalDrawing.strokes.indices.contains),
                      unknown.isDisjoint(with: removingSourceIndices),
                      ChordInkAutomaticSourcePrefixPolicy.trailingInkIsIndependent(
                        unknownIndices: unknown, selectedIndices: removingSourceIndices,
                        drawing: originalDrawing, layout: originalLayout, sourceFrame: sourceFrame) else { return nil }
                let retainedOriginalIndices = originalDrawing.strokes.indices.filter {
                    !removingSourceIndices.contains($0)
                }
                let remainingIndex = Dictionary(uniqueKeysWithValues:
                    zip(retainedOriginalIndices, drawing.strokes.indices))
                let remapped = Set(unknown.compactMap { remainingIndex[$0] })
                guard remapped.count == unknown.count else { return nil }
                remappedIndependentSourceIndices = remapped
            }
        }

        // Match whole, uniquely owned live strokes, including chronology and
        // transforms. Neither a nearby mark nor a bitmap fragment shared with
        // another target may inherit a correction or a new measure anchor.
        var remappedState = state
        remappedState.draftBarlines = remappedBarlines
        var ownedIndices = Set<Int>()
        for draft in state.draftChords {
            guard let plan = ChordInkDraftLocalRewritePolicy.plan(for: draft, in: remappedState, source: drawing),
                  ownedIndices.isDisjoint(with: plan.originalStrokeIndices) else { return nil }
            ownedIndices.formUnion(plan.originalStrokeIndices)
        }
        for barline in remappedBarlines {
            let indices = barline.ownedSourceStrokeIndices
            guard !indices.isEmpty, indices.allSatisfy(drawing.strokes.indices.contains),
                  ownedIndices.isDisjoint(with: indices) else { return nil }
            ownedIndices.formUnion(indices)
        }

        if let unknown = remappedIndependentSourceIndices {
            // The explicit proof must name every unrepresented original path,
            // rather than a convenient subset or a represented old claim.
            guard unknown.isDisjoint(with: ownedIndices),
                  unknown == Set(drawing.strokes.indices).subtracting(ownedIndices) else { return nil }
        }

        // Run the shipping full-source partitioner on the destination layout.
        // A split, merge or changed old source is always refused. By default,
        // extra targets are refused too. An explicit trailing-source proof may
        // admit only disjoint new targets after every old exact match succeeds.
        guard let drawingData = LeadSheetPersistentInkColorPolicy.serialization(for: drawing).drawingData else { return nil }
        let preparation = ChordInkRecognitionPreparation.prepare(.init(
            requestID: UUID(), scheduledAt: .now, requestedDelay: 0,
            drawingData: drawingData,
            chordFrame: sourceFrame, pageLayout: destinationLayout,
            flow: .draftPreview, options: .live, layoutStyle: layoutStyle
        ))
        guard preparation.endings.isEmpty else { return nil }
        if remappedIndependentSourceIndices == nil {
            guard preparation.barlines.count == remappedBarlines.count else { return nil }
        }
        let requests: [ChordInkRecognitionSessionRequest]
        switch preparation.outcome {
        case .ready(let preparedRequests, _): requests = preparedRequests
        case .noRecognitionData where state.draftChords.isEmpty:
            // A retained boundary alone has no chord reader work. Its exact
            // structural source and canonical destination are still verified.
            requests = []
        default: return nil
        }
        if remappedIndependentSourceIndices == nil {
            guard requests.count == state.draftChords.count else { return nil }
        }

        var result = state
        var claimedRequests = Set<Int>()
        for index in result.draftChords.indices {
            let original = state.draftChords[index]
            guard let source = try? PKDrawing(data: original.drawingData) else { return nil }
            let matches = requests.indices.filter { requestIndex in
                guard let preparedSource = try? PKDrawing(data: requests[requestIndex].drawingData) else { return false }
                return ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: source, current: preparedSource)
            }
            guard matches.count == 1, let requestIndex = matches.first,
                  claimedRequests.insert(requestIndex).inserted else { return nil }
            let request = requests[requestIndex]
            guard let originalLane = LeadSheetChordInkRecognitionTargeting.laneLocation(
                    for: source, chordFrame: sourceFrame, pageLayout: originalLayout),
                  let destinationLane = request.laneLocation,
                  samePhysicalRow(originalLane: originalLane, destinationLane: destinationLane,
                    originalLayout: originalLayout, destinationLayout: destinationLayout),
                  let measure = destinationLayout.systems.flatMap(\.measures).first(where: {
                    $0.chordInkTargetMeasureID == request.target.measureID
                  }) else { return nil }

            // Preserve the exact source archive, row ID, and explicit edit.
            // A fresh collecting identity prevents the old frozen owner from
            // bypassing recognition in its newly partitioned measure.
            result.draftChords[index].measureID = request.target.measureID
            result.draftChords[index].measureIndex = measure.index
            result.draftChords[index].targetFraction = request.target.fraction
            result.draftChords[index].visualOrder = request.visualOrder
            result.draftChords[index].laneLocation = destinationLane
            result.draftChords[index].layoutPageSize = request.layoutPageSize
            result.draftChords[index].anchor = request.collectingTargetLifecycle.anchor
            result.draftChords[index].targetLifecycle = request.collectingTargetLifecycle
            result.draftChords[index].requiresManualReviewOnly = original.requiresManualReviewOnly
                || request.requiresManualReviewOnly
        }
        var claimedBarlines = Set<Int>()
        var canonicalBarlines: [DraftBarline] = []
        for prior in remappedBarlines {
            let matches = preparation.barlines.indices.filter { index in
                let fresh = preparation.barlines[index]
                return fresh.ownedSourceStrokeIndices == prior.ownedSourceStrokeIndices
                    && fresh.kind == prior.kind && fresh.ambiguity == prior.ambiguity
                    && fresh.metrics == prior.metrics
            }
            guard matches.count == 1, let index = matches.first,
                  claimedBarlines.insert(index).inserted,
                  let originalLane = prior.laneLocation,
                  let destinationLane = preparation.barlines[index].laneLocation,
                  samePhysicalRow(originalLane: originalLane, destinationLane: destinationLane,
                    originalLayout: originalLayout, destinationLayout: destinationLayout) else { return nil }
            var canonical = preparation.barlines[index]
            canonical.id = prior.id
            canonicalBarlines.append(canonical)
        }
        if let unknown = remappedIndependentSourceIndices {
            // Old targets have already passed every exact one-to-one source,
            // canonical destination and physical-row check above. Fresh extras
            // may only describe whole caller-proved unknown paths. They remain
            // ink and are deliberately not added to the returned state.
            var claimedSource = ownedIndices
            for index in requests.indices where !claimedRequests.contains(index) {
                guard let extra = try? PKDrawing(data: requests[index].drawingData),
                      let indices = ChordInkDraftLocalRewritePolicy.wholeSourceStrokeIndices(
                        for: extra, in: drawing),
                      !indices.isEmpty, indices.isSubset(of: unknown),
                      claimedSource.isDisjoint(with: indices) else { return nil }
                claimedSource.formUnion(indices)
            }
            for index in preparation.barlines.indices where !claimedBarlines.contains(index) {
                let extra = preparation.barlines[index]
                let indices = extra.ownedSourceStrokeIndices
                guard let anchorIndex = extra.sourceStrokeIndex, indices.contains(anchorIndex),
                      !indices.isEmpty, indices.allSatisfy(drawing.strokes.indices.contains),
                      indices.isSubset(of: unknown), claimedSource.isDisjoint(with: indices),
                      indices.allSatisfy({ PencilKitInkAdapter.visibleStrokeFragments(
                        from: drawing.strokes[$0]).count == 1 }) else { return nil }
                claimedSource.formUnion(indices)
            }
        }
        result.draftBarlines = canonicalBarlines
        result.layoutPageSize = destinationLayout.pageBounds.size
        return result
    }

    /// Unknown paths may be unparsed and therefore have no fresh target whose
    /// row can be checked below. Verify every physical writing row before
    /// accepting that proof; an ordinary divider may change measure IDs only.
    private static func allPhysicalRowsUnchanged(
        originalLayout: LeadSheetPageLayout,
        destinationLayout: LeadSheetPageLayout
    ) -> Bool {
        let originalRows = Dictionary(grouping: originalLayout.systems, by: \.index)
        let destinationRows = Dictionary(grouping: destinationLayout.systems, by: \.index)
        guard originalRows.count == originalLayout.systems.count,
              destinationRows.count == destinationLayout.systems.count,
              Set(originalRows.keys) == Set(destinationRows.keys) else { return false }
        for (index, rows) in originalRows {
            guard let original = rows.first, let destination = destinationRows[index]?.first,
                  let originalFrame = LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                    for: original, paperFrame: originalLayout.paperFrame(for: original)),
                  let destinationFrame = LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                    for: destination, paperFrame: destinationLayout.paperFrame(for: destination)),
                  originalFrame == destinationFrame,
                  original.staffLineYPositions == destination.staffLineYPositions else { return false }
        }
        return true
    }

    private static func samePhysicalRow(
        originalLane: ChordInkDraftLaneLocation,
        destinationLane: ChordInkDraftLaneLocation,
        originalLayout: LeadSheetPageLayout,
        destinationLayout: LeadSheetPageLayout
    ) -> Bool {
        let originalRows = originalLayout.systems.filter { $0.index == originalLane.systemIndex }
        let destinationRows = destinationLayout.systems.filter { $0.index == destinationLane.systemIndex }
        guard originalRows.count == 1, destinationRows.count == 1,
              let original = originalRows.first, let destination = destinationRows.first,
              let originalFrame = LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                for: original, paperFrame: originalLayout.paperFrame(for: original)),
              let destinationFrame = LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                for: destination, paperFrame: destinationLayout.paperFrame(for: destination)) else { return false }
        return originalFrame == destinationFrame
            && original.staffLineYPositions == destination.staffLineYPositions
    }
}
#endif
