import CoreGraphics
import Foundation
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

struct UnusedChartPageState {
    let index: Int
    let reasonText: String?
    let canDelete: Bool
}

struct UnusedChartPageRemovalReview {
    let chartSnapshot: Chart
    let pageSize: CGSize
    let pageLayout: LeadSheetPageLayout
    let pages: [UnusedChartPageState]
    let removablePageIndex: Int?
}

struct UnusedChartPageRemovalUndo {
    let before: Chart
    let expectedAfter: Chart
}

/// Removes one proven-unused trailing page. It never hides paper, shifts page
/// indices, erases ink, or rebuilds the surviving musical systems.
enum UnusedChartPageRemovalPolicy {
    static func review(for chart: Chart, pageSize: CGSize) -> UnusedChartPageRemovalReview {
        let validSize = pageSize.width.isFinite && pageSize.height.isFinite
            && pageSize.width > 0 && pageSize.height > 0
        let size = validSize ? pageSize : CGSize(width: 932, height: 1_100)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
        var reason: String? = validSize ? nil : "The page layout could not be checked safely."
        var removable: Int?
        if reason == nil {
            let assessment = assessedCandidate(for: chart, layout: layout, pageSize: size)
            reason = assessment.reason
            if assessment.candidate != nil { removable = layout.pages.last?.index }
        }
        let pages = layout.pages.map { page in
            let explanation: String?
            if page.index == 0 { explanation = "Keep the first page of the chart." }
            else if page.index != layout.pages.last?.index { explanation = "Only the last unused page can be deleted." }
            else { explanation = reason }
            return UnusedChartPageState(index: page.index, reasonText: explanation,
                canDelete: removable == page.index)
        }
        return UnusedChartPageRemovalReview(chartSnapshot: chart, pageSize: pageSize,
            pageLayout: layout, pages: pages, removablePageIndex: removable)
    }

    static func removeTrailingPage(from chart: inout Chart,
        review: UnusedChartPageRemovalReview) -> UnusedChartPageRemovalUndo? {
        guard chart == review.chartSnapshot, let requested = review.removablePageIndex else { return nil }
        let refreshed = self.review(for: chart, pageSize: review.pageSize)
        guard refreshed.removablePageIndex == requested,
              let candidate = trimmedCandidate(for: chart, layout: refreshed.pageLayout).candidate else { return nil }
        let before = chart
        var after = candidate
        after.updatedAt = .now
        chart = after
        return UnusedChartPageRemovalUndo(before: before, expectedAfter: after)
    }

    static func undoRemoval(in chart: inout Chart, undo: UnusedChartPageRemovalUndo) -> Bool {
        guard chart == undo.expectedAfter else { return false }
        chart = undo.before
        chart.updatedAt = .now
        return true
    }

    private static func trimmedCandidate(for chart: Chart, layout: LeadSheetPageLayout)
        -> (candidate: Chart?, reason: String?) {
        guard chart.hasCompletedInitialSetup else { return (nil, "Finish chart setup first.") }
        guard layout.pages.count > 1, let last = layout.pages.last else {
            return (nil, "Keep the first page of the chart.")
        }
        let renderedIDs = Set(last.systemIDs)
        let pageSystems = layout.systems.filter { renderedIDs.contains($0.id) }
        let removedIDs = pageSystems.flatMap(\.measures).compactMap(\.sourceMeasureID)
        let allIDs = chart.measures.map(\.id)
        guard !removedIDs.isEmpty, Set(removedIDs).count == removedIDs.count,
              removedIDs.count < allIDs.count,
              Array(allIDs.suffix(removedIDs.count)) == removedIDs else {
            return (nil, "This page cannot be removed without changing earlier pages.")
        }
        let removed = Set(removedIDs)
        if let reason = modelContentReason(in: chart, removed: removed, pageIndex: last.index) {
            return (nil, reason)
        }
        // Keep every surviving system and its fields verbatim. In particular,
        // do not run measure deletion's reflow, normalization or ink detachment.
        var candidate = chart
        for index in candidate.systems.indices {
            candidate.systems[index].measures.removeAll { removed.contains($0.id) }
        }
        while candidate.systems.last?.measures.isEmpty == true { candidate.systems.removeLast() }
        guard !candidate.measures.isEmpty else { return (nil, "Keep at least one measure in the chart.") }
        return (candidate, nil)
    }

    private static func modelContentReason(in chart: Chart, removed: Set<UUID>, pageIndex: Int) -> String? {
        let music = "This page contains music or saved notation."
        for measure in chart.measures where removed.contains(measure.id) {
            if !measure.chordEvents.isEmpty || measure.rhythmMap != nil || !measure.pitchedNoteEvents.isEmpty
                || measure.handwrittenRhythmicNotationData != nil || measure.meterOverride != nil
                || !measure.cueTextIDs.isEmpty || !measure.roadmapObjectIDs.isEmpty { return music }
        }
        let removedSystems = Set(chart.systems.filter {
            !$0.measures.isEmpty && $0.measures.allSatisfy { removed.contains($0.id) }
        }.map(\.id))
        if chart.cueTexts.contains(where: { removed.contains($0.anchorMeasureID) })
            || chart.sectionLabels.contains(where: { removed.contains($0.anchorMeasureID)
                || removedSystems.contains($0.anchorSystemID) })
            || chart.roadmapObjects.contains(where: { removed.contains($0.startMeasureID)
                || $0.endMeasureID.map(removed.contains) == true
                || $0.anchorSystemID.map(removedSystems.contains) == true })
            || chart.freehandSymbols.contains(where: { removed.contains($0.anchorMeasureID) })
            || chart.keyChanges.contains(where: { removed.contains($0.measureID) })
            || !chart.keyChangeSystemBreakMeasureIDs.isDisjoint(with: removed)
            || chart.timeSignatureChanges.contains(where: { removed.contains($0.afterMeasureID) }) { return music }
        for mark in chart.freeInkArticulations {
            if mark.measureID.map(removed.contains) == true {
                return "This page contains a converted mark or its original ink."
            }
            if case .chord(let chordID) = mark.attachment,
               let owner = chart.measureContainingChordEvent(id: chordID), removed.contains(owner.id) {
                return "This page contains a converted mark or its original ink."
            }
            for point in [mark.pagePoint, mark.sourcePagePoint].compactMap({ $0 }) {
                guard point.pageIndex >= 0, point.pageIndex <= pageIndex,
                      point.x.isFinite, point.y.isFinite else {
                    return "The original ink's page could not be checked safely."
                }
                if point.pageIndex == pageIndex { return "This page contains a converted mark or its original ink." }
            }
        }
        // Legacy freehand records have no current rendering/projection path.
        // Their source remains saved; guessing a page is not an emptiness proof.
        if !chart.freehandSymbols.isEmpty { return "Saved freehand ink needs a page check before this page can be deleted." }
        return nil
    }

    private static func assessedCandidate(for chart: Chart, layout: LeadSheetPageLayout, pageSize: CGSize)
        -> (candidate: Chart?, reason: String?) {
        let trimmed = trimmedCandidate(for: chart, layout: layout)
        guard let candidate = trimmed.candidate else { return trimmed }
        let after = LeadSheetPageLayoutEngine.pageLayout(for: candidate, pageSize: pageSize)
        guard after.pages.count == layout.pages.count - 1,
              earlierGeometryIsUnchanged(before: layout, after: after) else {
            return (nil, "The chart still needs this page for saved content or its current layout.")
        }
        guard let retainedBottom = after.pages.last?.frame.maxY else {
            return (nil, "Keep the first page of the chart.")
        }
        // A time change anchored after a preceding measure can first appear on
        // the removed page. Displaced annotations can also cross page ownership.
        let finalIDs = Set(layout.pages.last?.systemIDs ?? [])
        for system in layout.systems {
            if finalIDs.contains(system.id), system.measures.contains(where: { $0.meterChange != nil }) {
                return (nil, "This page contains a time signature change.")
            }
            if artifactFrames(in: system).contains(where: { !valid($0) || $0.maxY > retainedBottom + 0.001 }) {
                return (nil, "This page contains a chart marking or text from another row.")
            }
        }
        #if canImport(UIKit) && canImport(PencilKit)
        if let reason = nativeInkReason(chart: chart, candidate: candidate, before: layout,
            after: after, retainedBottom: retainedBottom) { return (nil, reason) }
        #else
        if chart.pageHandwrittenNotationData?.isEmpty == false || chart.pageHandwrittenChordData?.isEmpty == false
            || !chart.freeInkArticulations.isEmpty
            || candidate.measures.contains(where: { $0.handwrittenRhythmicNotationData?.isEmpty == false }) {
            return (nil, "The saved ink needs an on-device page check before this page can be deleted.")
        }
        #endif
        return (candidate, nil)
    }

    private static func earlierGeometryIsUnchanged(before: LeadSheetPageLayout, after: LeadSheetPageLayout) -> Bool {
        guard before.header == after.header, before.paperFrame == after.paperFrame,
              Array(before.pages.dropLast()).map(\.frame) == after.pages.map(\.frame),
              Array(before.pages.dropLast()).map(\.includesHeader) == after.pages.map(\.includesHeader) else { return false }
        let retainedSystemIDs = Set(before.pages.dropLast().flatMap(\.systemIDs))
        let earlier = before.systems.filter { retainedSystemIDs.contains($0.id) }
        guard earlier.count == after.systems.count else { return false }
        for (original, current) in zip(earlier, after.systems) {
            var normalized = original
            normalized.id = current.id // packed Rhythm system IDs are transient.
            guard normalized.measures.count == current.measures.count else { return false }
            for index in normalized.measures.indices {
                if normalized.measures[index].sourceMeasureID == nil {
                    normalized.measures[index].id = current.measures[index].id
                }
                guard normalized.measures[index].noteLayouts.count == current.measures[index].noteLayouts.count else { return false }
                for note in normalized.measures[index].noteLayouts.indices
                    where normalized.measures[index].noteLayouts[note].symbolStyle != .pitchedNote {
                    // Slash/rest glyph IDs are generated on each layout pass.
                    normalized.measures[index].noteLayouts[note].id = current.measures[index].noteLayouts[note].id
                }
            }
            guard normalized == current else { return false }
        }
        return true
    }

    private static func artifactFrames(in system: LeadSheetSystemLayout) -> [CGRect] {
        var frames = system.endingLayouts.map(\.occupiedFrame)
        frames += system.roadmapMarkerLayouts.map { $0.frame.union(LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: $0)) }
        if system.sectionText != nil, let frame = system.sectionTextFrame { frames.append(frame) }
        if system.roadmapText != nil, let frame = system.roadmapTextFrame { frames.append(frame) }
        for measure in system.measures {
            frames += measure.cueTextLayouts.map(\.frame)
            // Structural blank staffs/barlines do not make a page used.
            frames += measure.chordLayouts.map(\.frame)
            for note in measure.noteLayouts where note.symbolStyle == .pitchedNote {
                var frame = note.noteheadFrame
                for extra in [note.dotFrame, note.tieFrame].compactMap({ $0 }) { frame = frame.union(extra) }
                for point in [note.stemStart, note.stemEnd, note.beamEndPoint].compactMap({ $0 }) {
                    frame = frame.union(CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
                }
                frames.append(frame)
            }
        }
        return frames
    }

    private static func valid(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite && frame.width >= 0 && frame.height >= 0
            && [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy(\.isFinite)
    }

    #if canImport(UIKit) && canImport(PencilKit)
    private static func nativeInkReason(chart: Chart, candidate: Chart,
        before: LeadSheetPageLayout, after: LeadSheetPageLayout, retainedBottom: CGFloat) -> String? {
        let ink = "This page contains handwriting or original ink for a converted mark."
        let unknown = "The saved ink's position could not be checked safely."
        let pageBefore = LeadSheetActiveInkScope.pageWritingFrame(for: before)
        let pageAfter = LeadSheetActiveInkScope.pageWritingFrame(for: after)
        let renderer = LeadSheetNotationRenderer(chart: chart)
        for glyph in before.systems.flatMap(\.measures).flatMap(\.chordLayouts) {
            let paint = renderer.chordPaintedBounds(for: glyph)
            guard valid(paint), paint.maxY <= retainedBottom + 0.001 else { return ink }
        }
        if let data = chart.pageHandwrittenNotationData, !data.isEmpty {
            guard let first = pageDrawing(data, chart: chart, originalChart: chart, layout: before),
                  let second = pageDrawing(data, chart: candidate, originalChart: chart, layout: after),
                  sameInk(first, second, firstOrigin: pageBefore.origin, secondOrigin: pageAfter.origin),
                  staysOnRetainedPaper(first, frame: pageBefore, bottom: retainedBottom),
                  staysOnRetainedPaper(second, frame: pageAfter, bottom: retainedBottom) else { return unknown }
        }
        if let data = chart.pageHandwrittenChordData, !data.isEmpty {
            let firstFrame = LeadSheetActiveInkScope.chordWritingFrame(for: before)
            let secondFrame = LeadSheetActiveInkScope.chordWritingFrame(for: after)
            guard let archive = try? PKDrawing(data: data),
                  archive.strokes.isEmpty || (knownSourceSpace(chart.pageHandwrittenChordCoordinateSpace, in: chart)
                    && chart.pageHandwrittenChordCoordinateSpace?.measureAnchors?.isEmpty != false
                    && chart.pageHandwrittenChordCoordinateSpace?.chordAnchors?.isEmpty != false),
                  validSpace(LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: firstFrame)),
                  validSpace(LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: secondFrame)) else { return unknown }
            func projected(_ layout: LeadSheetPageLayout, frame: CGRect) -> PKDrawing {
                if let migrated = LeadSheetPersistentInkCoordinateSpacePolicy.migratingLegacyChordScopeDrawing(
                    from: data, sourceCoordinateSpace: chart.pageHandwrittenChordCoordinateSpace,
                    activeInkScope: .chords(frame: frame, inputFrames: LeadSheetActiveInkScope.chordWritingInputFrames(for: layout)),
                    pageLayout: layout) { return migrated }
                return LeadSheetPersistentInkCoordinateSpacePolicy.drawing(archive,
                    sourceCoordinateSpace: chart.pageHandwrittenChordCoordinateSpace,
                    targetCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: frame))
            }
            let first = projected(before, frame: firstFrame), second = projected(after, frame: secondFrame)
            guard sameInk(first, second, firstOrigin: firstFrame.origin, secondOrigin: secondFrame.origin),
                  staysOnRetainedPaper(first, frame: firstFrame, bottom: retainedBottom),
                  staysOnRetainedPaper(second, frame: secondFrame, bottom: retainedBottom) else { return ink }
        }
        for measure in candidate.measures {
            guard let data = measure.handwrittenRhythmicNotationData, !data.isEmpty else { continue }
            guard let firstLayout = before.systems.flatMap(\.measures).first(where: { $0.sourceMeasureID == measure.id }),
                  let secondLayout = after.systems.flatMap(\.measures).first(where: { $0.sourceMeasureID == measure.id }) else { return unknown }
            let firstFrame = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: firstLayout)
            let secondFrame = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: secondLayout)
            guard validSpace(measure.handwrittenRhythmicNotationCoordinateSpace),
                  validSpace(LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: firstFrame)),
                  validSpace(LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: secondFrame)),
                  let first = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(from: data,
                sourceCoordinateSpace: measure.handwrittenRhythmicNotationCoordinateSpace, targetFrame: firstFrame),
                  let second = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(from: data,
                    sourceCoordinateSpace: measure.handwrittenRhythmicNotationCoordinateSpace, targetFrame: secondFrame),
                  sameInk(first, second, firstOrigin: firstFrame.origin, secondOrigin: secondFrame.origin),
                  staysOnRetainedPaper(first, frame: firstFrame, bottom: retainedBottom) else { return unknown }
        }
        for mark in chart.freeInkArticulations {
            guard let firstTarget = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: before),
                  let secondTarget = FreeInkArticulationPlacement.target(for: mark, chart: candidate, pageLayout: after),
                  firstTarget == secondTarget, valid(firstTarget.markFrame),
                  firstTarget.markFrame.maxY <= retainedBottom + 0.001,
                  let first = restoredDrawing(mark, layout: before),
                  let second = restoredDrawing(mark, layout: after),
                  sameInk(first, second, firstOrigin: pageBefore.origin, secondOrigin: pageAfter.origin),
                  staysOnRetainedPaper(first, frame: pageBefore, bottom: retainedBottom),
                  staysOnRetainedPaper(second, frame: pageAfter, bottom: retainedBottom) else { return ink }
        }
        // Header ink is always rendered only in the unchanged first-page
        // handwritten header frame. Its archive and coordinate space stay exact.
        return nil
    }

    private static func validSpace(_ space: PersistentInkCoordinateSpace?) -> Bool {
        guard let space, space.width.isFinite, space.height.isFinite,
              space.width > 0, space.height > 0 else { return false }
        let measures = space.measureAnchors ?? []
        let chords = space.chordAnchors ?? []
        guard Set(measures.map(\.measureID)).count == measures.count,
              Set(chords.map(\.chordID)).count == chords.count else { return false }
        func usable(_ frame: PersistentInkFrame) -> Bool {
            valid(frame.rect) && frame.width > 0 && frame.height > 0
        }
        return measures.allSatisfy { anchor in
            usable(anchor.frame) && (anchor.staffFrame.map(usable) ?? true)
        } && chords.allSatisfy { anchor in
            usable(anchor.frame) && (anchor.registrationPoint.map { $0.x.isFinite && $0.y.isFinite } ?? true)
        }
    }

    private static func knownSourceSpace(_ space: PersistentInkCoordinateSpace?, in chart: Chart) -> Bool {
        guard let space, validSpace(space) else { return false }
        let knownMeasures = Set(chart.measures.map(\.id))
        guard (space.measureAnchors ?? []).allSatisfy({ knownMeasures.contains($0.measureID) }) else { return false }
        return (space.chordAnchors ?? []).allSatisfy { anchor in
            chart.measures.contains { measure in
                measure.id == anchor.measureID && measure.chordEvents.contains { $0.id == anchor.chordID }
            }
        }
    }

    private static func pageDrawing(_ data: Data, chart: Chart,
        originalChart: Chart, layout: LeadSheetPageLayout) -> PKDrawing? {
        guard let drawing = try? PKDrawing(data: data) else { return nil }
        // Decoded zero strokes are an emptiness proof; a nil bounds result is not.
        if drawing.strokes.isEmpty { return drawing }
        guard knownSourceSpace(chart.pageHandwrittenNotationCoordinateSpace, in: originalChart) else { return nil }
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let recovered = LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
            chart.pageHandwrittenNotationCoordinateSpace, chart: chart)
        guard knownSourceSpace(recovered, in: originalChart),
              let source = recovered,
              let destination = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: layout, relativeTo: frame),
              validSpace(destination), abs(source.width - destination.width) < 0.01 else { return nil }
        // Anchors of the proven empty suffix remain in the original saved space.
        // Validate against the original chart, not the deliberately trimmed one.
        return LeadSheetPersistentInkCoordinateSpacePolicy.drawing(drawing,
            sourceCoordinateSpace: source, targetCoordinateSpace: destination)
    }

    private static func restoredDrawing(_ mark: FreeInkArticulation, layout: LeadSheetPageLayout) -> PKDrawing? {
        if mark.sourceInkData.isEmpty { return PKDrawing() }
        guard let archive = try? PKDrawing(data: mark.sourceInkData) else { return nil }
        if archive.strokes.isEmpty { return archive }
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        guard let destination = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: layout, relativeTo: frame),
              validSpace(destination),
              mark.sourceCoordinateSpace.map({ validSpace($0) }) ?? true else { return nil }
        if let restored = FreeInkArticulationSourceInk.restore(archive,
            source: mark.sourceCoordinateSpace, destination: destination) { return restored }
        if let point = mark.sourcePagePoint,
           let center = FreeInkArticulationPlacement.center(for: point, pageLayout: layout) {
            return archive.transformed(using: CGAffineTransform(
                translationX: center.x - frame.minX - archive.bounds.midX,
                y: center.y - frame.minY - archive.bounds.midY))
        }
        if let source = mark.sourceCoordinateSpace, source.measureAnchors?.isEmpty != false,
           source.width == destination.width, source.height == destination.height { return archive }
        return nil
    }

    private static func staysOnRetainedPaper(_ drawing: PKDrawing, frame: CGRect, bottom: CGFloat) -> Bool {
        drawing.strokes.allSatisfy { stroke in
            let bounds = stroke.renderBounds.offsetBy(dx: frame.minX, dy: frame.minY)
            let localCanvas = CGRect(origin: .zero, size: frame.size)
            return valid(bounds) && valid(stroke.renderBounds)
                && localCanvas.contains(stroke.renderBounds)
                && bounds.maxY <= bottom + 0.001
        }
    }

    private static func sameInk(_ first: PKDrawing, _ second: PKDrawing,
        firstOrigin: CGPoint = .zero, secondOrigin: CGPoint = .zero) -> Bool {
        let lhs = firstOrigin == .zero ? first : first.transformed(using:
            CGAffineTransform(translationX: firstOrigin.x, y: firstOrigin.y))
        let rhs = secondOrigin == .zero ? second : second.transformed(using:
            CGAffineTransform(translationX: secondOrigin.x, y: secondOrigin.y))
        guard lhs.strokes.count == rhs.strokes.count else { return false }
        for (left, right) in zip(lhs.strokes, rhs.strokes) {
            guard left.randomSeed == right.randomSeed,
                  left.ink.inkType == right.ink.inkType, left.ink.color.isEqual(right.ink.color),
                  left.path.creationDate == right.path.creationDate,
                  left.transform == right.transform, left.path.count == right.path.count,
                  left.renderBounds == right.renderBounds else { return false }
            switch (left.mask, right.mask) {
            case (nil, nil): break
            case (let a?, let b?):
                guard CFEqual(a.cgPath, b.cgPath), a.usesEvenOddFillRule == b.usesEvenOddFillRule else { return false }
            default: return false
            }
            for (a, b) in zip(left.path, right.path) {
                guard a.location == b.location, a.size == b.size,
                      a.opacity == b.opacity, a.force == b.force,
                      a.azimuth == b.azimuth, a.altitude == b.altitude,
                      a.timeOffset == b.timeOffset, a.secondaryScale == b.secondaryScale else { return false }
                if #available(iOS 26.0, *), a.threshold != b.threshold { return false }
            }
        }
        return true
    }
    #endif
}
