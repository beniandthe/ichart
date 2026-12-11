import CoreGraphics
import Foundation
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

/// A pure, explicit-page-deletion plan. Every projection starts with `original`;
/// callers may recompute `after` and call again without translating ink twice.
enum ChartPageInkDeletion {
    static func remap(original: Chart, candidate: Chart, deletedPageIndices: Set<Int>,
        before: LeadSheetPageLayout, after: LeadSheetPageLayout) -> (chart: Chart?, reason: String?) {
        guard original.id == candidate.id else { return (nil, "The chart changed. Check the selected pages again.") }
        guard !deletedPageIndices.isEmpty else { return (candidate, nil) }
        guard !after.pages.isEmpty, deletedPageIndices.count < before.pages.count,
              deletedPageIndices.allSatisfy({ index in before.pages.contains { $0.index == index } }),
              Set(before.pages.map(\.index)).count == before.pages.count,
              Set(after.pages.map(\.index)).count == after.pages.count else {
            return (nil, "The selected pages could not be mapped safely.")
        }
        // Header handwriting belongs to the chart, including when page one is
        // selected. Its metadata and original archive are never page content.
        guard original.pageHandwrittenHeaderData == candidate.pageHandwrittenHeaderData,
              original.pageHandwrittenHeaderCoordinateSpace == candidate.pageHandwrittenHeaderCoordinateSpace,
              before.header.handwrittenFrame == after.header.handwrittenFrame else {
            return (nil, "Deleting these pages would change the chart's handwritten header.")
        }
        #if canImport(UIKit) && canImport(PencilKit)
        do {
            let plan = try Plan(original: original, candidate: candidate, deleted: deletedPageIndices,
                before: before, after: after)
            return (try plan.result(), nil)
        } catch let error as InkError {
            return (nil, error.message)
        } catch {
            return (nil, "The saved handwriting could not be mapped safely.")
        }
        #else
        guard original.pageHandwrittenNotationData?.isEmpty != false,
              original.pageHandwrittenChordData?.isEmpty != false,
              original.freeInkArticulations.isEmpty else {
            return (nil, "The saved handwriting needs an on-device page check before these pages can be deleted.")
        }
        return (candidate, nil)
        #endif
    }

    /// Exact source-domain intervals, kept as endpoints so a subtraction
    /// never reconstructs a shared edge through `(end - start) + start`.
    /// This is the proof domain; CoreGraphics masks are only rendering output.
    struct SourceRect: Equatable {
        let x0: CGFloat
        let x1: CGFloat
        let y0: CGFloat
        let y1: CGFloat

        init?(x0: CGFloat, x1: CGFloat, y0: CGFloat, y1: CGFloat) {
            guard [x0, x1, y0, y1].allSatisfy(\.isFinite), x0 < x1, y0 < y1 else { return nil }
            self.x0 = x0; self.x1 = x1; self.y0 = y0; self.y1 = y1
        }

        init?(_ rect: CGRect) {
            guard !rect.isNull, !rect.isInfinite else { return nil }
            self.init(x0: rect.minX, x1: rect.maxX, y0: rect.minY, y1: rect.maxY)
        }

        var frame: CGRect { CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0) }

        func intersection(_ other: Self) -> Self? {
            Self(x0: max(x0, other.x0), x1: min(x1, other.x1),
                y0: max(y0, other.y0), y1: min(y1, other.y1))
        }

        func subtracting(_ other: Self) -> [Self] {
            guard let cut = intersection(other) else { return [self] }
            // Top/bottom span the parent width. Left/right span only cut Y.
            // These children share the exact stored cut endpoints, are pairwise
            // disjoint, and together with cut cover the complete parent.
            return [
                Self(x0: x0, x1: x1, y0: y0, y1: cut.y0),
                Self(x0: x0, x1: x1, y0: cut.y1, y1: y1),
                Self(x0: x0, x1: cut.x0, y0: cut.y0, y1: cut.y1),
                Self(x0: cut.x1, x1: x1, y0: cut.y0, y1: cut.y1)
            ].compactMap { $0 }
        }

        func append(to path: CGMutablePath) {
            path.move(to: CGPoint(x: x0, y: y0))
            path.addLine(to: CGPoint(x: x1, y: y0))
            path.addLine(to: CGPoint(x: x1, y: y1))
            path.addLine(to: CGPoint(x: x0, y: y1))
            path.closeSubpath()
        }
    }

    struct SourceCell: Equatable {
        let bounds: SourceRect
        /// Nil is the unclaimed, explicitly paper/canvas-owned remainder.
        let claimIndex: Int?
    }

    /// Claims are ordered: first matching authoritative source-layout base
    /// wins overlapping area; every base precedes below-staff allowance.
    /// Every step replaces a remaining rectangle by its intersection and at
    /// most four disjoint children. Coverage follows constructively, without
    /// approximate CGPath union/XOR equality or a population-dependent budget.
    static func sourceCells(in domain: SourceRect, claims: [SourceRect]) -> [SourceCell] {
        var remaining = [domain]
        var cells: [SourceCell] = []
        for (index, claim) in claims.enumerated() {
            var next: [SourceRect] = []
            for rect in remaining {
                guard let cut = rect.intersection(claim) else { next.append(rect); continue }
                cells.append(SourceCell(bounds: cut, claimIndex: index))
                next.append(contentsOf: rect.subtracting(cut))
            }
            remaining = next
        }
        cells.append(contentsOf: remaining.map { SourceCell(bounds: $0, claimIndex: nil) })
        return cells
    }

    #if canImport(UIKit) && canImport(PencilKit)
    private struct InkError: Error {
        let message: String
        static let unknown = Self(message: "The saved handwriting's position could not be checked safely.")
        static let reflow = Self(message: "The remaining page geometry could not be checked safely.")
        static let source = Self(message: "A retained mark's original ink cannot be safely restored after deleting these pages.")
    }

    private struct Plan {
        let original: Chart
        let candidate: Chart
        let deleted: Set<Int>
        let before: LeadSheetPageLayout
        let after: LeadSheetPageLayout
        let beforeFrame: CGRect
        let afterFrame: CGRect
        let beforeSpace: PersistentInkCoordinateSpace
        let afterSpace: PersistentInkCoordinateSpace
        let retainedIDs: Set<UUID>
        let afterMeasurePage: [UUID: Int]
        let afterMeasures: [UUID: PersistentInkMeasureAnchor]

        init(original: Chart, candidate: Chart, deleted: Set<Int>, before: LeadSheetPageLayout,
            after: LeadSheetPageLayout) throws {
            self.original = original; self.candidate = candidate; self.deleted = deleted
            self.before = before; self.after = after
            beforeFrame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            afterFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
            guard Self.valid(beforeFrame), Self.valid(afterFrame),
                  abs(beforeFrame.width - afterFrame.width) < 0.01,
                  let first = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: beforeFrame),
                  let second = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: after, relativeTo: afterFrame),
                  ChartPageInkDeletion.validSpace(first), ChartPageInkDeletion.validSpace(second) else { throw InkError.unknown }
            beforeSpace = first; afterSpace = second
            let originalIDs = original.measures.map(\.id), keptIDs = candidate.measures.map(\.id)
            let originalSet = Set(originalIDs)
            guard originalSet.count == originalIDs.count, Set(keptIDs).count == keptIDs.count,
                  candidate.measures.filter({ !originalSet.contains($0.id) }).allSatisfy({
                      $0.authoringState == .open && $0.chordEvents.isEmpty && $0.pitchedNoteEvents.isEmpty
                          && $0.handwrittenRhythmicNotationData == nil
                          && $0.cueTextIDs.isEmpty && $0.roadmapObjectIDs.isEmpty
                  }) else { throw InkError.unknown }
            retainedIDs = Set(keptIDs).intersection(originalSet)
            afterMeasures = Dictionary(uniqueKeysWithValues: (second.measureAnchors ?? []).map { ($0.measureID, $0) })
            var pages: [UUID: Int] = [:]
            for page in after.pages {
                for id in Self.measureIDs(on: page, layout: after) {
                    guard pages.updateValue(page.index, forKey: id) == nil else { throw InkError.unknown }
                }
            }
            afterMeasurePage = pages
        }

        func result() throws -> Chart {
            var result = candidate
            if let data = original.pageHandwrittenNotationData, !data.isEmpty {
                let raw = try decode(data)
                if !raw.strokes.isEmpty {
                    // Missing legacy metadata renders in the current canvas's
                    // coordinates. Use that same visible interpretation here;
                    // explicitly malformed metadata still needs repair.
                    let source = LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                        original.pageHandwrittenNotationCoordinateSpace, chart: original) ?? beforeSpace
                    guard ChartPageInkDeletion.validSpace(source) else { throw InkError.unknown }
                    let visible = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                        sourceCoordinateSpace: source, targetCoordinateSpace: beforeSpace)
                    let moved = try remapDrawing(visible)
                    result.pageHandwrittenNotationData = moved.strokes.isEmpty ? nil : moved.dataRepresentation()
                    result.pageHandwrittenNotationCoordinateSpace = moved.strokes.isEmpty ? nil : afterSpace
                }
            }
            if let data = original.pageHandwrittenChordData, !data.isEmpty {
                let raw = try decode(data)
                if !raw.strokes.isEmpty {
                    let old = LeadSheetActiveInkScope.chordWritingFrame(for: before)
                    let new = LeadSheetActiveInkScope.chordWritingFrame(for: after)
                    guard original.pageHandwrittenChordCoordinateSpace.map({
                              ChartPageInkDeletion.validSpace($0)
                          }) ?? true,
                          Self.valid(old), Self.valid(new),
                          let newSpace = LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: new) else { throw InkError.unknown }
                    let visible = LeadSheetPersistentInkCoordinateSpacePolicy.migratingLegacyChordScopeDrawing(
                        from: data, sourceCoordinateSpace: original.pageHandwrittenChordCoordinateSpace,
                        activeInkScope: .chords(frame: old, inputFrames: LeadSheetActiveInkScope.chordWritingInputFrames(for: before)),
                        pageLayout: before) ?? LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                            sourceCoordinateSpace: original.pageHandwrittenChordCoordinateSpace,
                            targetCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: old))
                    let pageLocal = visible.transformed(using: CGAffineTransform(
                        translationX: old.minX - beforeFrame.minX, y: old.minY - beforeFrame.minY))
                    let moved = try remapDrawing(pageLocal, usesChordFrames: true).transformed(using: CGAffineTransform(
                        translationX: afterFrame.minX - new.minX, y: afterFrame.minY - new.minY))
                    result.pageHandwrittenChordData = moved.strokes.isEmpty ? nil : moved.dataRepresentation()
                    result.pageHandwrittenChordCoordinateSpace = moved.strokes.isEmpty ? nil : newSpace
                }
            }
            try validateMeasureInk()
            result.freeInkArticulations = try original.freeInkArticulations.compactMap(remapMark)
            return result
        }

        /// A retained measure is an explicit owner. Preserve its original
        /// archive and coordinate metadata byte-for-byte, including marks that
        /// extend beyond today's capture rectangle.
        func validateMeasureInk() throws {
            for measure in candidate.measures where retainedIDs.contains(measure.id) {
                guard let source = original.measure(id: measure.id),
                      source.handwrittenRhythmicNotationData == measure.handwrittenRhythmicNotationData,
                      source.handwrittenRhythmicNotationCoordinateSpace == measure.handwrittenRhythmicNotationCoordinateSpace else { throw InkError.unknown }
            }
        }

        private struct InkRegion {
            let bounds: SourceRect
            // Nil is selected page content. It still has a constructive cell.
            let transform: CGAffineTransform?
        }

        /// Rectangle ownership is proved before producing masks. A whole
        /// stroke under one affine keeps its original mask; mixed owners clip
        /// disjoint source-domain cells only at the final rendering boundary.
        func remapDrawing(_ drawing: PKDrawing, usesChordFrames: Bool = false) throws -> PKDrawing {
            guard drawing.strokes.allSatisfy({ stroke in
                let t = stroke.transform
                return [t.a, t.b, t.c, t.d, t.tx, t.ty].allSatisfy(\.isFinite)
                    && stroke.path.allSatisfy { $0.location.x.isFinite && $0.location.y.isFinite }
                    && (stroke.renderBounds.isNull || Self.valid(stroke.renderBounds))
            }) else { throw InkError.unknown }
            let visibleBounds = drawing.strokes.compactMap { SourceRect($0.renderBounds) }
            guard let first = visibleBounds.first,
                  let envelope = SourceRect(x0: visibleBounds.reduce(first.x0) { min($0, $1.x0) },
                    x1: visibleBounds.reduce(first.x1) { max($0, $1.x1) },
                    y0: visibleBounds.reduce(first.y0) { min($0, $1.y0) },
                    y1: visibleBounds.reduce(first.y1) { max($0, $1.y1) }) else { return drawing }
            let partitionDomain: SourceRect
            if usesChordFrames {
                // Draft ownership is semantic layout geometry. Native ink
                // bounds select relevant owners below; they must not add a
                // redundant mask edge at the visible stroke boundary.
                // Include archived off-canvas mask extents instead of cutting
                // the proof domain down to today's visible authoring canvas.
                var extents = [envelope]
                for page in before.pages {
                    guard let paper = SourceRect(page.frame.offsetBy(
                        dx: -beforeFrame.minX, dy: -beforeFrame.minY)) else { throw InkError.unknown }
                    extents.append(paper)
                }
                guard let authoring = SourceRect(LeadSheetActiveInkScope.chordWritingFrame(for: before)
                    .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY)) else { throw InkError.unknown }
                extents.append(authoring)
                for stroke in drawing.strokes {
                    guard let mask = stroke.mask else { continue }
                    let maskBounds = mask.cgPath.boundingBoxOfPath
                    if maskBounds.isNull || maskBounds.isEmpty { continue }
                    guard let archived = SourceRect(maskBounds.applying(stroke.transform)) else {
                        throw InkError.unknown
                    }
                    extents.append(archived)
                }
                guard let complete = SourceRect(
                    x0: extents.reduce(envelope.x0) { min($0, $1.x0) },
                    x1: extents.reduce(envelope.x1) { max($0, $1.x1) },
                    y0: extents.reduce(envelope.y0) { min($0, $1.y0) },
                    y1: extents.reduce(envelope.y1) { max($0, $1.y1) }) else { throw InkError.unknown }
                partitionDomain = complete
            } else {
                partitionDomain = envelope
            }
            let regions = try inkRegions(in: partitionDomain, usesChordFrames: usesChordFrames,
                relevantBounds: usesChordFrames ? envelope : nil)
            var output: [PKStroke] = []
            for stroke in drawing.strokes {
                guard let strokeBounds = SourceRect(stroke.renderBounds) else { output.append(stroke); continue }
                let determinant = stroke.transform.a * stroke.transform.d - stroke.transform.b * stroke.transform.c
                guard determinant.isFinite, abs(determinant) > CGFloat.ulpOfOne else { throw InkError.unknown }
                var portions: [(bounds: [SourceRect], transform: CGAffineTransform)] = []
                var hasDeletedArea = false
                for region in regions {
                    guard let overlap = strokeBounds.intersection(region.bounds) else { continue }
                    let bounds = usesChordFrames ? region.bounds : overlap
                    guard let transform = region.transform else { hasDeletedArea = true; continue }
                    if let index = portions.firstIndex(where: { $0.transform == transform }) {
                        portions[index].bounds.append(bounds)
                    } else { portions.append(([bounds], transform)) }
                }
                if portions.count == 1, !hasDeletedArea {
                    output.append(contentsOf: PKDrawing(strokes: [stroke])
                        .transformed(using: portions[0].transform).strokes)
                    continue
                }
                for portion in portions {
                    let globalMask = CGMutablePath()
                    for bounds in portion.bounds { bounds.append(to: globalMask) }
                    var inverse = stroke.transform.inverted()
                    guard let localMask = globalMask.copy(using: &inverse) else { throw InkError.unknown }
                    let mask: CGPath
                    if let original = stroke.mask {
                        let rule: CGPathFillRule = original.usesEvenOddFillRule ? .evenOdd : .winding
                        // Public Boolean clipping is a rendering operation, not
                        // an exact-equality proof. Original source path/ink stays
                        // untouched and its existing eraser mask is intersected.
                        mask = original.cgPath.intersection(localMask, using: rule)
                    } else { mask = localMask }
                    if mask.isEmpty { continue }
                    var fragment = stroke
                    fragment.mask = UIBezierPath(cgPath: mask)
                    guard Self.sameSource(fragment, stroke) else { throw InkError.unknown }
                    output.append(contentsOf: PKDrawing(strokes: [fragment])
                        .transformed(using: portion.transform).strokes)
                }
            }
            return PKDrawing(strokes: output)
        }

        /// The exact ordered rectangle partition keeps source masks disjoint:
        /// capture/staff union first, then below allowance, then paper remainder.
        /// Draft claims use complete real admitted lanes and explicit owners.
        private func inkRegions(in bounds: SourceRect, usesChordFrames: Bool,
            relevantBounds: SourceRect? = nil) throws -> [InkRegion] {
            let beforePage = Dictionary(uniqueKeysWithValues: before.pages.flatMap { page in
                Self.measureIDs(on: page, layout: before).map { ($0, page.index) }
            })
            var regions: [InkRegion] = []
            for (index, page) in before.pages.enumerated() {
                let top = index == 0 ? bounds.y0
                    : (before.pages[index - 1].frame.maxY + page.frame.minY) / 2 - beforeFrame.minY
                let bottom = index == before.pages.count - 1 ? bounds.y1
                    : (page.frame.maxY + before.pages[index + 1].frame.minY) / 2 - beforeFrame.minY
                guard let band = SourceRect(x0: bounds.x0, x1: bounds.x1,
                    y0: max(bounds.y0, top), y1: min(bounds.y1, bottom)) else { continue }
                // Whole semantic domains define mask edges, while source
                // rendering bounds only select relevant pages and owners.
                // Do not demand a target for an unrelated, untouched page.
                if let relevantBounds, band.intersection(relevantBounds) == nil { continue }
                if deleted.contains(page.index) { regions.append(InkRegion(bounds: band, transform: nil)); continue }
                var bases: [(bounds: SourceRect, transform: CGAffineTransform)] = []
                var allowances: [(bounds: SourceRect, transform: CGAffineTransform)] = []
                if usesChordFrames {
                    for rowID in page.systemIDs {
                        guard let row = before.systems.first(where: { $0.id == rowID }) else { throw InkError.unknown }
                        for cell in try admittedDraftCells(in: row, layout: before, relativeTo: beforeFrame) {
                            guard retainedIDs.contains(cell.owner),
                                  let targetRow = after.systems.first(where: { row in
                                      row.measures.contains { $0.sourceMeasureID == cell.owner }
                                  }),
                                  let target = try admittedDraftCells(in: targetRow, layout: after, relativeTo: afterFrame)
                                    .first(where: { $0.owner == cell.owner }),
                                  let transform = LeadSheetPersistentInkCoordinateSpacePolicy.frameTransform(
                                    from: cell.bounds.frame, to: target.bounds.frame) else { throw InkError.unknown }
                            bases.append((cell.bounds, transform))
                        }
                    }
                } else {
                    for anchor in beforeSpace.measureAnchors ?? [] where beforePage[anchor.measureID] == page.index {
                        guard retainedIDs.contains(anchor.measureID), let target = afterMeasures[anchor.measureID] else { throw InkError.unknown }
                        let sourceFrame = (anchor.staffFrame ?? anchor.frame).rect
                        let targetFrame = (target.staffFrame ?? target.frame).rect
                        guard let transform = LeadSheetPersistentInkCoordinateSpacePolicy.frameTransform(
                            from: sourceFrame, to: targetFrame), let capture = SourceRect(anchor.frame.rect) else { throw InkError.unknown }
                        bases.append((capture, transform))
                        if let staff = anchor.staffFrame, let rectangle = SourceRect(staff.rect) {
                            bases.append((rectangle, transform))
                        }
                        if let below = SourceRect(CGRect(x: sourceFrame.minX, y: sourceFrame.maxY,
                            width: sourceFrame.width, height: min(64, sourceFrame.height))) {
                            allowances.append((below, transform))
                        }
                    }
                }
                // Actual source-layout order is the explicit priority for
                // overlapping base rectangles, including reconstructed shared
                // edges. Every capture/staff base claims before any allowance;
                // there is no population-driven overlap veto or nearest owner.
                let claims = bases + allowances
                let cells = ChartPageInkDeletion.sourceCells(in: band, claims: claims.map(\.bounds))
                var remainderTransform: CGAffineTransform?
                for cell in cells {
                    let transform: CGAffineTransform
                    if let claim = cell.claimIndex { transform = claims[claim].transform }
                    else {
                        if let ready = remainderTransform { transform = ready }
                        else {
                            let destination = try mappedPage(page.index)
                            let sourceCanvas = usesChordFrames
                                ? LeadSheetActiveInkScope.chordWritingFrame(for: before) : beforeFrame
                            let targetCanvas = usesChordFrames
                                ? LeadSheetActiveInkScope.chordWritingFrame(for: after) : afterFrame
                            let sourceVisible = try visibleCanvasBand(for: page, layout: before, canvas: sourceCanvas)
                                .offsetBy(dx: -beforeFrame.minX, dy: -beforeFrame.minY)
                            let targetVisible = try visibleCanvasBand(for: destination, layout: after, canvas: targetCanvas)
                                .offsetBy(dx: -afterFrame.minX, dy: -afterFrame.minY)
                            if Self.valid(sourceVisible) {
                                guard Self.valid(targetVisible), let affine = LeadSheetPersistentInkCoordinateSpacePolicy.frameTransform(
                                    from: sourceVisible, to: targetVisible) else { throw InkError.reflow }
                                transform = affine
                            } else {
                                // Preserve historically archived off-canvas
                                // draft positions with their retained paper.
                                guard usesChordFrames else { throw InkError.reflow }
                                transform = CGAffineTransform(
                                    translationX: destination.frame.minX - page.frame.minX + beforeFrame.minX - afterFrame.minX,
                                    y: destination.frame.minY - page.frame.minY + beforeFrame.minY - afterFrame.minY)
                            }
                            remainderTransform = transform
                        }
                    }
                    regions.append(InkRegion(bounds: cell.bounds, transform: transform))
                }
            }
            return regions
        }

        /// Registration uses complete source/target canvas-limited ownership
        /// bands, never the amount or bounding box of today's handwriting.
        /// Mid-gap ownership is identical to the deletion mask partition.
        private func visibleCanvasBand(for page: LeadSheetPaperPageLayout,
            layout: LeadSheetPageLayout, canvas: CGRect) throws -> CGRect {
            guard let index = layout.pages.firstIndex(where: { $0.index == page.index }) else { throw InkError.unknown }
            let top = index == 0 ? canvas.minY
                : (layout.pages[index - 1].frame.maxY + page.frame.minY) / 2
            let bottom = index == layout.pages.count - 1 ? canvas.maxY
                : (page.frame.maxY + layout.pages[index + 1].frame.minY) / 2
            return CGRect(x: canvas.minX, y: top, width: canvas.width, height: max(0, bottom - top))
                .intersection(canvas)
        }

        private struct DraftCell {
            let owner: UUID
            var bounds: SourceRect
        }

        /// Use the actual highlighted authoring envelope, including blue
        /// padding, real barline gaps and the explicit last target's tail.
        /// Capture rectangles are inset and cannot register this full visible
        /// input domain after a continuation page becomes the first page.
        private func admittedDraftCells(in row: LeadSheetSystemLayout, layout: LeadSheetPageLayout,
            relativeTo frame: CGRect) throws -> [DraftCell] {
            guard let globalLane = LeadSheetActiveInkScope.chordWritingSystemInputFrame(
                for: row, paperFrame: layout.paperFrame(for: row)) else { return [] }
            let lane = globalLane.offsetBy(dx: -frame.minX, dy: -frame.minY)
            guard Self.valid(lane) else { throw InkError.unknown }
            let targets = row.measures.filter { $0.chordInkTargetMeasureID != nil }
                .sorted { $0.leadingBarlineX < $1.leadingBarlineX }
            var cells: [DraftCell] = []
            for index in targets.indices {
                guard let owner = targets[index].chordInkTargetMeasureID else { throw InkError.unknown }
                let left = index == 0 ? lane.minX
                    : max(lane.minX, targets[index].leadingBarlineX - frame.minX)
                let right = index == targets.count - 1 ? lane.maxX
                    : min(lane.maxX, targets[index + 1].leadingBarlineX - frame.minX)
                if right <= left { continue }
                guard let cell = SourceRect(x0: left, x1: right, y0: lane.minY, y1: lane.maxY) else { throw InkError.unknown }
                if let previous = cells.indices.last, cells[previous].owner == owner {
                    guard cells[previous].bounds.x1 == cell.x0,
                          let combined = SourceRect(x0: cells[previous].bounds.x0, x1: cell.x1,
                            y0: cell.y0, y1: cell.y1) else { throw InkError.unknown }
                    cells[previous].bounds = combined
                } else {
                    guard !cells.contains(where: { $0.owner == owner }) else { throw InkError.unknown }
                    cells.append(DraftCell(owner: owner, bounds: cell))
                }
            }
            return cells
        }

        private static func sameSource(_ lhs: PKStroke, _ rhs: PKStroke) -> Bool {
            guard lhs.path.count == rhs.path.count, lhs.path.creationDate == rhs.path.creationDate,
                  lhs.ink.inkType == rhs.ink.inkType, lhs.ink.color.isEqual(rhs.ink.color),
                  lhs.randomSeed == rhs.randomSeed else { return false }
            return zip(lhs.path, rhs.path).allSatisfy { a, b in
                a.location == b.location && a.timeOffset == b.timeOffset && a.size == b.size
                    && a.opacity == b.opacity && a.force == b.force
                    && a.azimuth == b.azimuth && a.altitude == b.altitude
                    && a.secondaryScale == b.secondaryScale
            }
        }

        func mappedPage(_ oldIndex: Int) throws -> LeadSheetPaperPageLayout {
            guard !deleted.contains(oldIndex), before.pages.contains(where: { $0.index == oldIndex }) else { throw InkError.source }
            let rank = oldIndex - deleted.filter { $0 < oldIndex }.count
            guard let page = after.pages.first(where: { $0.index == rank }) else { throw InkError.reflow }
            return page
        }

        func remapPoint(_ point: FreeInkArticulationPagePoint) throws -> FreeInkArticulationPagePoint {
            guard point.x.isFinite, point.y.isFinite,
                  let source = before.pages.first(where: { $0.index == point.pageIndex }) else { throw InkError.unknown }
            let page = try mappedPage(point.pageIndex)
            guard page.frame.size == source.frame.size else { throw InkError.reflow }
            return FreeInkArticulationPagePoint(pageIndex: page.index, x: point.x, y: point.y)
        }

        func remapMark(_ mark: FreeInkArticulation) throws -> FreeInkArticulation? {
            var owner = mark.measureID
            if case .chord(let id) = mark.attachment {
                guard let measure = original.measureContainingChordEvent(id: id) else { throw InkError.unknown }
                owner = measure.id
            }
            if let owner, original.measure(id: owner) == nil { throw InkError.unknown }
            if mark.attachment != nil, owner == nil { throw InkError.unknown }
            if let owner, !retainedIDs.contains(owner) { return nil }
            guard let oldTarget = FreeInkArticulationPlacement.target(for: mark, chart: original, pageLayout: before) else { throw InkError.unknown }
            var result = mark
            if let point = mark.pagePoint {
                if deleted.contains(point.pageIndex) {
                    if owner == nil { return nil }
                    result.pagePoint = nil
                } else { result.pagePoint = try remapPoint(point) }
            } else if owner == nil {
                guard let page = before.pages.first(where: { $0.frame.contains(oldTarget.center) }) else { throw InkError.unknown }
                if deleted.contains(page.index) { return nil }
            }
            guard let target = FreeInkArticulationPlacement.target(for: result, chart: candidate, pageLayout: after) else { throw InkError.unknown }
            // The archive is object-local historical source, not raw page ink
            // to clip. Preserve archive and coordinate metadata exactly; their
            // existing stable anchors remain authoritative for Restore Ink.
            if let point = mark.sourcePagePoint {
                if !deleted.contains(point.pageIndex) { result.sourcePagePoint = try remapPoint(point) }
                else {
                    guard let sourcePage = before.pages.first(where: { $0.index == point.pageIndex }) else { throw InkError.unknown }
                    let destinationIndex = owner.flatMap { afterMeasurePage[$0] } ?? result.pagePoint?.pageIndex
                    guard let index = destinationIndex,
                          let destination = after.pages.first(where: { $0.index == index }) else { throw InkError.unknown }
                    let oldCenter = CGPoint(x: sourcePage.frame.minX + point.x, y: sourcePage.frame.minY + point.y)
                    let shifted = CGPoint(x: oldCenter.x + target.center.x - oldTarget.center.x,
                        y: oldCenter.y + target.center.y - oldTarget.center.y)
                    result.sourcePagePoint = FreeInkArticulationPagePoint(pageIndex: destination.index,
                        x: shifted.x - destination.frame.minX, y: shifted.y - destination.frame.minY)
                }
            }
            guard result.sourceInkData == mark.sourceInkData,
                  result.sourceCoordinateSpace == mark.sourceCoordinateSpace else { throw InkError.source }
            return result
        }

        func decode(_ data: Data) throws -> PKDrawing {
            guard let drawing = try? PKDrawing(data: data) else { throw InkError.unknown }
            return drawing
        }

        static func measureIDs(on page: LeadSheetPaperPageLayout, layout: LeadSheetPageLayout) -> [UUID] {
            let ids = Set(page.systemIDs)
            return layout.systems.filter { ids.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID)
        }

        static func valid(_ frame: CGRect) -> Bool {
            !frame.isNull && !frame.isInfinite && frame.width > 0 && frame.height > 0
                && [frame.minX, frame.maxX, frame.minY, frame.maxY].allSatisfy(\.isFinite)
        }


    }

    private static func validSpace(_ space: PersistentInkCoordinateSpace) -> Bool {
        guard space.width.isFinite, space.height.isFinite, space.width > 0, space.height > 0 else { return false }
        let measures = space.measureAnchors ?? [], chords = space.chordAnchors ?? []
        guard Set(measures.map(\.measureID)).count == measures.count,
              Set(chords.map(\.chordID)).count == chords.count else { return false }
        return measures.allSatisfy { Plan.valid($0.frame.rect) && ($0.staffFrame.map { Plan.valid($0.rect) } ?? true) }
            && chords.allSatisfy { Plan.valid($0.frame.rect)
                && ($0.registrationPoint.map { $0.x.isFinite && $0.y.isFinite } ?? true) }
    }

    #endif
}
