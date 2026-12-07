#if canImport(UIKit)
import Foundation
import UIKit

struct LeadSheetChordEditControlFrames {
    let delete: CGRect
    let leadingResize: CGRect
    let trailingResize: CGRect
}

struct ChordEditHitTarget {
    enum Action: Equatable {
        case select
        case delete
        case move
        case review
        case resizeLeading
        case resizeTrailing
    }

    var measureID: UUID
    var chordID: UUID
    var action: Action
}

enum LeadSheetChordEditOverlayGeometry {
    static let controlSize: CGFloat = 18
    static let controlHitOutset: CGFloat = 12

    static func editFrame(for chordLayout: LeadSheetChordLayout) -> CGRect {
        chordLayout.frame.insetBy(dx: -2, dy: -2)
    }

    static func bodySelectionFrame(for chordLayout: LeadSheetChordLayout) -> CGRect {
        editFrame(for: chordLayout)
    }

    static func selectedMoveBodyFrame(for chordLayout: LeadSheetChordLayout) -> CGRect {
        editFrame(for: chordLayout).insetBy(dx: -8, dy: -8)
    }

    static func controlFrames(for chordLayout: LeadSheetChordLayout,
        in pageLayout: LeadSheetPageLayout,
        screenPointsPerDisplayedPoint: CGFloat = 1) -> LeadSheetChordEditControlFrames {
        let owner = pageLayout.systems.first { system in
            system.measures.contains { $0.chordLayouts.contains { $0.id == chordLayout.id } }
        }
        let center = CGPoint(x: chordLayout.frame.midX, y: chordLayout.frame.midY)
        let paper = owner.map { pageLayout.paperFrame(for: $0) }
            ?? pageLayout.paperFrame(containing: center) ?? pageLayout.paperFrame
        let otherBodies = pageLayout.systems
            .filter { pageLayout.paperFrame(for: $0) == paper }
            .flatMap(\.measures).flatMap(\.chordLayouts)
            .filter { $0.id != chordLayout.id }.map { bodySelectionFrame(for: $0) }
        return controlFrames(for: chordLayout, within: paper, avoiding: otherBodies,
            screenPointsPerDisplayedPoint: screenPointsPerDisplayedPoint)
    }

    static func resizeHitFrame(for control: CGRect, edge: ActiveChordResizeDrag.Edge,
        screenPointsPerDisplayedPoint: CGFloat = 1) -> CGRect {
        let outset = controlHitOutset / max(0.05, screenPointsPerDisplayedPoint)
        // Keep the generous halo on the outside of the grip instead of
        // padding back across the selected glyph's move/select body.
        return CGRect(x: edge == .leading ? control.minX - 2 * outset : control.minX,
            y: control.minY - outset, width: control.width + 2 * outset,
            height: control.height + 2 * outset)
    }

    static func controlFrames(for chordLayout: LeadSheetChordLayout,
        within canvasBounds: CGRect? = nil, avoiding otherBodies: [CGRect] = [],
        screenPointsPerDisplayedPoint: CGFloat = 1) -> LeadSheetChordEditControlFrames {
        let editFrame = editFrame(for: chordLayout)
        let scale = max(0.05, screenPointsPerDisplayedPoint)
        let size = controlSize / scale
        let outset = controlHitOutset / scale
        let gap = 2 / scale
        var delete = CGRect(x: editFrame.minX - size / 2,
            y: editFrame.minY - size - outset - 8 / scale, width: size, height: size)
        if let canvasBounds, canvasBounds.width >= size + 2 * outset {
            delete.origin.x = min(max(delete.minX, canvasBounds.minX + outset),
                canvasBounds.maxX - size - outset)
            delete.origin.y = min(max(delete.minY, canvasBounds.minY + outset),
                canvasBounds.maxY - size - outset)
        }
        if delete.insetBy(dx: -outset, dy: -outset).intersects(editFrame) {
            // At the top of a later paper, keeping the full touch target on
            // paper can push an above-glyph X back across the selected body.
            // Move it to the nearest clear side or below the glyph instead.
            let preferred = delete
            let options = [
                CGRect(x: editFrame.minX - gap - size - outset, y: delete.minY, width: size, height: size),
                CGRect(x: editFrame.maxX + gap + outset, y: delete.minY, width: size, height: size),
                CGRect(x: delete.minX, y: editFrame.minY - gap - size - outset, width: size, height: size),
                CGRect(x: delete.minX, y: editFrame.maxY + gap + outset, width: size, height: size)
            ].map { frame -> CGRect in
                guard let canvasBounds else { return frame }
                var frame = frame
                frame.origin.x = min(max(frame.minX, canvasBounds.minX + outset),
                    canvasBounds.maxX - size - outset)
                frame.origin.y = min(max(frame.minY, canvasBounds.minY + outset),
                    canvasBounds.maxY - size - outset)
                return frame
            }.filter { frame in
                let target = frame.insetBy(dx: -outset, dy: -outset)
                return (canvasBounds?.contains(target) ?? true) && !target.intersects(editFrame)
            }
            func distance(_ frame: CGRect) -> CGFloat {
                let dx = frame.midX - preferred.midX
                let dy = frame.midY - preferred.midY
                return dx * dx + dy * dy
            }
            if let nearest = options.min(by: { lhs, rhs in
                let leftDistance = distance(lhs)
                let rightDistance = distance(rhs)
                if leftDistance != rightDistance { return leftDistance < rightDistance }
                if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
                return lhs.minX < rhs.minX
            }) {
                delete = nearest
            }
        }
        let deleteHit = delete.insetBy(dx: -outset, dy: -outset)

        func placedHandle(edge: ActiveChordResizeDrag.Edge, avoiding controls: [CGRect]) -> CGRect {
            let edgeX = edge == .leading ? editFrame.minX : editFrame.maxX
            var preferred = CGRect(x: edge == .leading ? edgeX - gap - size : edgeX + gap,
                y: editFrame.midY - size / 2, width: size, height: size)
            // Clamp before bounding the search. A long glyph can extend off
            // paper; its reachable grip still belongs on this sheet's edge.
            if let canvasBounds {
                if canvasBounds.width >= size + 2 * outset {
                    let minimumX = canvasBounds.minX + (edge == .leading ? 2 * outset : 0)
                    let maximumX = canvasBounds.maxX - size - (edge == .trailing ? 2 * outset : 0)
                    preferred.origin.x = min(max(preferred.minX, minimumX), maximumX)
                }
                if canvasBounds.height >= size + 2 * outset {
                    preferred.origin.y = min(max(preferred.minY, canvasBounds.minY + outset),
                        canvasBounds.maxY - size - outset)
                }
            }
            // Search around this grip, never up and down the whole document.
            // A very tall selected body may need extra vertical clearance;
            // otherwise the centers remain within 64 screen points.
            let horizontalDistance = 64 / scale
            let verticalDistance = max(64 / scale, editFrame.height / 2 + size / 2 + outset)
            var minimumX = preferred.minX - horizontalDistance
            var maximumX = preferred.minX + horizontalDistance
            var minimumY = preferred.minY - verticalDistance
            var maximumY = preferred.minY + verticalDistance
            if let canvasBounds {
                minimumX = max(minimumX, canvasBounds.minX + (edge == .leading ? 2 * outset : 0))
                maximumX = min(maximumX, canvasBounds.maxX - size - (edge == .trailing ? 2 * outset : 0))
                minimumY = max(minimumY, canvasBounds.minY + outset)
                maximumY = min(maximumY, canvasBounds.maxY - size - outset)
            }
            // On-paper glyphs also keep the grip near its rendered edge. If
            // that edge is far outside paper, retain the clamped local search.
            let edgeMinimumX = max(minimumX, edgeX - horizontalDistance - size / 2)
            let edgeMaximumX = min(maximumX, edgeX + horizontalDistance - size / 2)
            if edgeMinimumX <= edgeMaximumX {
                minimumX = edgeMinimumX
                maximumX = edgeMaximumX
            }
            guard minimumX <= maximumX, minimumY <= maximumY else { return preferred }
            func clampedX(_ x: CGFloat) -> CGFloat { min(max(x, minimumX), maximumX) }
            func clampedY(_ y: CGFloat) -> CGFloat { min(max(y, minimumY), maximumY) }
            preferred.origin = CGPoint(x: clampedX(preferred.minX), y: clampedY(preferred.minY))
            let hardObstacles = [editFrame, deleteHit] + controls
            let searchEnvelope = CGRect(
                x: minimumX - (edge == .leading ? 2 * outset : 0), y: minimumY - outset,
                width: maximumX - minimumX + size + 2 * outset,
                height: maximumY - minimumY + size + 2 * outset)
            let neighbors = otherBodies.filter { $0.intersects(searchEnvelope) }
            func hit(_ frame: CGRect) -> CGRect {
                resizeHitFrame(for: frame, edge: edge, screenPointsPerDisplayedPoint: scale)
            }
            func isUsable(_ frame: CGRect) -> Bool {
                let target = hit(frame)
                let overlapsBodyHorizontally = target.minX < editFrame.maxX && target.maxX > editFrame.minX
                if abs(frame.midY - editFrame.midY) > 64 / scale + 0.0001,
                   !overlapsBodyHorizontally {
                    // Extra vertical travel is for clearing a tall selected
                    // body, never for escaping neighboring systems.
                    return false
                }
                return (canvasBounds?.contains(target) ?? true)
                    && !hardObstacles.contains { $0.intersects(target) }
            }
            if isUsable(preferred), !neighbors.contains(where: { $0.intersects(hit(preferred)) }) {
                return preferred
            }

            var xs = [preferred.minX, minimumX, maximumX]
            var ys = [preferred.minY, minimumY, maximumY]
            for obstacle in hardObstacles + neighbors {
                // Full-target clearances and visible-center clearances let a
                // local horizontal corridor work when compact row gaps cannot.
                xs.append(clampedX(obstacle.minX - gap - size - (edge == .trailing ? 2 * outset : 0)))
                xs.append(clampedX(obstacle.maxX + gap + (edge == .leading ? 2 * outset : 0)))
                xs.append(clampedX(obstacle.minX - gap - size / 2))
                xs.append(clampedX(obstacle.maxX + gap - size / 2))
                ys.append(clampedY(obstacle.minY - size - outset - gap))
                ys.append(clampedY(obstacle.maxY + outset + gap))
                ys.append(clampedY(obstacle.minY - gap - size / 2))
                ys.append(clampedY(obstacle.maxY + gap - size / 2))
            }
            var candidates = [CGRect]()
            for x in Set(xs) {
                for y in Set(ys) {
                    let candidate = CGRect(x: x, y: y, width: size, height: size)
                    if isUsable(candidate) { candidates.append(candidate) }
                }
            }
            // A local painted fallback wins over a remote clear halo. Only
            // expand past the ordinary range when no hard-usable local target
            // can clear the selected body and its own controls at all.
            let ordinaryCandidates = candidates.filter {
                abs($0.midY - editFrame.midY) <= 64 / scale + 0.0001
            }
            if !ordinaryCandidates.isEmpty { candidates = ordinaryCandidates }
            func distance(_ frame: CGRect) -> CGFloat {
                let dx = frame.midX - preferred.midX
                let dy = frame.midY - preferred.midY
                return dx * dx + dy * dy
            }
            candidates.sort { lhs, rhs in
                let leftDistance = distance(lhs)
                let rightDistance = distance(rhs)
                if leftDistance != rightDistance { return leftDistance < rightDistance }
                if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
                return lhs.minX < rhs.minX
            }
            var fallback: CGRect?
            var fallbackCenterBlocked = true
            var fallbackOverlap = CGFloat.greatestFiniteMagnitude
            for candidate in candidates {
                let target = hit(candidate)
                let overlaps = neighbors.filter { $0.intersects(target) }
                if overlaps.isEmpty { return candidate }
                let center = CGPoint(x: candidate.midX, y: candidate.midY)
                let centerBlocked = overlaps.contains { $0.contains(center) }
                let overlap = overlaps.reduce(CGFloat.zero) { area, body in
                    let intersection = body.intersection(target)
                    return area + intersection.width * intersection.height * scale * scale
                }
                // If every nearby corridor is crowded, keep the control local.
                // Prefer a clear visible center, then the least covered halo;
                // distance ordering resolves equal coverage deterministically.
                if fallback == nil || (fallbackCenterBlocked && !centerBlocked)
                    || (fallbackCenterBlocked == centerBlocked && overlap < fallbackOverlap - 0.001) {
                    fallback = candidate
                    fallbackCenterBlocked = centerBlocked
                    fallbackOverlap = overlap
                }
            }
            return fallback ?? preferred
        }
        let leading = placedHandle(edge: .leading, avoiding: [])
        let leadingHit = resizeHitFrame(for: leading, edge: .leading, screenPointsPerDisplayedPoint: scale)
        let trailing = placedHandle(edge: .trailing, avoiding: [leadingHit])
        return LeadSheetChordEditControlFrames(delete: delete,
            leadingResize: leading, trailingResize: trailing)
    }

    static func resizeHitTarget(
        at location: CGPoint,
        in pageLayout: LeadSheetPageLayout,
        selectedChordID: UUID?
    ) -> ChordEditHitTarget? {
        guard let selectedChordID else {
            return nil
        }

        let measures = pageLayout.systems.flatMap(\.measures)
        for measure in measures.reversed() {
            guard let measureID = measure.sourceMeasureID else {
                continue
            }

            for chordLayout in measure.chordLayouts.reversed() where chordLayout.id == selectedChordID {
                let controls = controlFrames(for: chordLayout, in: pageLayout)
                let handles: [(CGRect, ActiveChordResizeDrag.Edge, ChordEditHitTarget.Action)] = [
                    (controls.leadingResize, .leading, .resizeLeading),
                    (controls.trailingResize, .trailing, .resizeTrailing)
                ]
                for (frame, edge, action) in handles where resizeHitFrame(for: frame, edge: edge).contains(location) {
                    return ChordEditHitTarget(
                        measureID: measureID,
                        chordID: chordLayout.id,
                        action: action
                    )
                }
            }
        }

        return nil
    }

    static func moveHitTarget(
        at location: CGPoint,
        in pageLayout: LeadSheetPageLayout
    ) -> ChordEditHitTarget? {
        let measures = pageLayout.systems.flatMap(\.measures)
        for measure in measures.reversed() {
            guard let measureID = measure.sourceMeasureID else {
                continue
            }

            for chordLayout in measure.chordLayouts.reversed() {
                let controls = controlFrames(for: chordLayout, in: pageLayout)
                if controls.delete.insetBy(dx: -controlHitOutset, dy: -controlHitOutset).contains(location) {
                    continue
                }
                if resizeHitFrame(for: controls.leadingResize, edge: .leading).contains(location)
                    || resizeHitFrame(for: controls.trailingResize, edge: .trailing).contains(location) {
                    continue
                }

                guard editFrame(for: chordLayout).insetBy(dx: -8, dy: -8).contains(location) else {
                    continue
                }

                return ChordEditHitTarget(
                    measureID: measureID,
                    chordID: chordLayout.id,
                    action: .move
                )
            }
        }

        return nil
    }

    static func hitTarget(
        at location: CGPoint,
        in pageLayout: LeadSheetPageLayout
    ) -> ChordEditHitTarget? {
        let measures = pageLayout.systems.flatMap(\.measures)
        for measure in measures.reversed() {
            guard let measureID = measure.sourceMeasureID else {
                continue
            }

            for chordLayout in measure.chordLayouts.reversed() {
                let controlFrames = controlFrames(for: chordLayout, in: pageLayout)
                if controlFrames.delete.insetBy(dx: -controlHitOutset, dy: -controlHitOutset).contains(location) {
                    return ChordEditHitTarget(
                        measureID: measureID,
                        chordID: chordLayout.id,
                        action: .delete
                    )
                }
                if resizeHitFrame(for: controlFrames.leadingResize, edge: .leading).contains(location) {
                    return ChordEditHitTarget(measureID: measureID, chordID: chordLayout.id, action: .resizeLeading)
                }
                if resizeHitFrame(for: controlFrames.trailingResize, edge: .trailing).contains(location) {
                    return ChordEditHitTarget(
                        measureID: measureID,
                        chordID: chordLayout.id,
                        action: .resizeTrailing
                    )
                }

                if editFrame(for: chordLayout).insetBy(dx: -8, dy: -8).contains(location) {
                    return ChordEditHitTarget(
                        measureID: measureID,
                        chordID: chordLayout.id,
                        action: .review
                    )
                }
            }
        }

        return nil
    }
}

enum LeadSheetChordObjectInteractionPolicy {
    static func resolvedTapTarget(
        _ hitTarget: ChordEditHitTarget?,
        selectedChordID: UUID?,
        requiresSelectionBeforeAction: Bool
    ) -> ChordEditHitTarget? {
        guard let hitTarget else {
            return nil
        }

        guard requiresSelectionBeforeAction,
              selectedChordID != hitTarget.chordID else {
            return hitTarget
        }

        return ChordEditHitTarget(
            measureID: hitTarget.measureID,
            chordID: hitTarget.chordID,
            action: .select
        )
    }

    static func resolvedMoveTarget(
        _ hitTarget: ChordEditHitTarget?,
        selectedChordID: UUID?,
        requiresSelectionBeforeMove: Bool
    ) -> ChordEditHitTarget? {
        guard let hitTarget else {
            return nil
        }

        guard requiresSelectionBeforeMove else {
            return hitTarget
        }

        return selectedChordID == hitTarget.chordID ? hitTarget : nil
    }

    static func shouldDrawBox(
        for chordID: UUID,
        selectedChordID: UUID?,
        activeMoveChordID: UUID?,
        drawsAllBoxes: Bool
    ) -> Bool {
        drawsAllBoxes
            || selectedChordID == chordID
            || activeMoveChordID == chordID
    }

    static func shouldDrawControls(
        for chordID: UUID,
        selectedChordID: UUID?,
        activeMoveChordID: UUID?,
        drawsAllControls: Bool
    ) -> Bool {
        drawsAllControls
            || selectedChordID == chordID
            || activeMoveChordID == chordID
    }
}

struct LeadSheetRoadmapMarkerEditControlFrames {
    let delete: CGRect
}

struct RoadmapMarkerEditHitTarget {
    enum Action {
        case select
        case delete
        case move
    }

    var markerID: UUID
    var action: Action
}

struct ActiveRoadmapMarkerEditDrag {
    var markerID: UUID
    var initialFrame: CGRect
    var currentFrame: CGRect
    var movementFrame: CGRect
}

struct ActiveCueTextMoveDrag {
    var cueTextID: UUID
    var startLocation: CGPoint
    var initialFrame: CGRect
    var currentFrame: CGRect
    var sourceChart: Chart
    var sourcePageLayout: LeadSheetPageLayout
    var sourcePageSize: CGSize
    var sourceCue: CueText
    var sourceMeasure: LeadSheetMeasureLayout
    var sourceMeter: Meter
    var screenPointsPerDisplayedPoint: CGFloat
    var currentProjection: LeadSheetCueTextMoveProjection?
    var lastProjectionKey: LeadSheetCueTextMoveProjectionKey?
    var pageLayoutProjectionCount = 0
    var previewTemplateKey: LeadSheetCueTextMoveTemplateKey?
    var previewTemplate: LeadSheetCueTextMovePreviewTemplate?
    var ownershipRows: [LeadSheetCueTextMoveRowGeometry]
    var ownershipY: CGFloat?
    var ownershipRowIndex: Int?

    init?(cueTextID: UUID, chart: Chart, pageLayout: LeadSheetPageLayout, pageSize: CGSize,
        startLocation: CGPoint, screenPointsPerDisplayedPoint: CGFloat = 1) {
        guard let cue = chart.cueText(id: cueTextID), let sourceModel = chart.measure(id: cue.anchorMeasureID),
              let measure = pageLayout.systems.flatMap(\.measures).first(where: {
                  $0.sourceMeasureID == cue.anchorMeasureID
              }), let layout = measure.cueTextLayouts.first(where: { $0.id == cueTextID }) else { return nil }
        self.cueTextID = cueTextID
        self.startLocation = startLocation
        initialFrame = layout.frame
        currentFrame = layout.frame
        sourceChart = chart
        sourcePageLayout = pageLayout
        sourcePageSize = pageSize
        sourceCue = cue
        sourceMeasure = measure
        sourceMeter = sourceModel.resolvedMeter(defaultMeter: chart.defaultMeter)
        self.screenPointsPerDisplayedPoint = max(0.0001, screenPointsPerDisplayedPoint)
        let meters = Dictionary(chart.measures.map { ($0.id, $0.resolvedMeter(defaultMeter: chart.defaultMeter)) },
            uniquingKeysWith: { first, _ in first })
        let paperBySystem = Dictionary(pageLayout.pages.flatMap { page in
            page.systemIDs.map { ($0, page.frame) }
        }, uniquingKeysWith: { first, _ in first })
        ownershipRows = pageLayout.systems.compactMap { system in
            let owned = system.measures.filter { $0.sourceMeasureID != nil }
                .sorted { $0.staffFrame.minX < $1.staffFrame.minX }
            guard let first = owned.first, let last = owned.last,
                  let minimumY = owned.map({ $0.frame.minY }).min(),
                  let maximumY = owned.map({ $0.frame.maxY }).max() else { return nil }
            let measures = owned.compactMap { measure -> LeadSheetCueTextMoveMeasureGeometry? in
                guard let id = measure.sourceMeasureID, let meter = meters[id] else { return nil }
                return LeadSheetCueTextMoveMeasureGeometry(id: id, staffFrame: measure.staffFrame, meter: meter)
            }
            let paper = paperBySystem[system.id] ?? pageLayout.paperFrame
            return LeadSheetCueTextMoveRowGeometry(minimumY: minimumY, maximumY: maximumY,
                paper: paper, measures: measures,
                leadingMargin: LeadSheetPageLayoutEngine.cueTextHorizontalOriginRange(for: .leadingMargin,
                    measure: first, system: system, paperFrame: paper, cueWidth: layout.frame.width),
                trailingMargin: LeadSheetPageLayoutEngine.cueTextHorizontalOriginRange(for: .trailingMargin,
                    measure: last, system: system, paperFrame: paper, cueWidth: layout.frame.width))
        }
        currentProjection = LeadSheetCueTextMoveProjection(measureID: cue.anchorMeasureID,
            fraction: cue.beatFraction, verticalOffset: cue.verticalOffset, cueLayout: layout,
            horizontalPlacement: cue.horizontalPlacement,
            attachmentGuide: cue.horizontalPlacement.map { $0.region != .measure } == true
                ? nil : CGPoint(x: measure.staffFrame.midX, y: measure.staffFrame.midY),
            manualVerticalOffset: cue.manualVerticalOffset)
    }
}

struct LeadSheetCueTextEditControlFrames {
    let edit: CGRect
    let shrink: CGRect
    let grow: CGRect
    let delete: CGRect
}

struct CueTextEditHitTarget {
    enum Action {
        case select
        case edit
        case shrink
        case grow
        case delete
    }

    var cueTextID: UUID
    var action: Action
}

enum LeadSheetCueTextEditOverlayGeometry {
    static let controlSize: CGFloat = 20
    static let controlGap: CGFloat = 5
    static let controlHitOutset: CGFloat = 7
    static let editFrameHitOutset: CGFloat = 8

    static func editFrame(for cueTextLayout: LeadSheetCueTextLayout) -> CGRect {
        cueTextLayout.frame.insetBy(dx: -2, dy: -2)
    }

    static func editHitFrame(for cueTextLayout: LeadSheetCueTextLayout) -> CGRect {
        let frame = editFrame(for: cueTextLayout).insetBy(dx: -editFrameHitOutset, dy: -editFrameHitOutset)
        let width = max(44, frame.width), height = max(44, frame.height)
        return CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2,
            width: width, height: height)
    }

    static func controlFrames(for cueTextLayout: LeadSheetCueTextLayout,
        within bounds: CGRect? = nil) -> LeadSheetCueTextEditControlFrames {
        let editFrame = editFrame(for: cueTextLayout)
        let controlStep = controlSize + controlGap
        let rowWidth = controlSize * 4 + controlGap * 3
        let gap = controlHitOutset + 1
        var originY = editFrame.minY - controlSize - gap
        var startX = editFrame.minX
        if let bounds {
            let usable = bounds.insetBy(dx: controlHitOutset, dy: controlHitOutset)
            startX = min(max(startX, usable.minX), max(usable.minX, usable.maxX - rowWidth))
            if originY < usable.minY { originY = editFrame.maxY + gap }
            originY = min(max(originY, usable.minY), max(usable.minY, usable.maxY - controlSize))
        }
        return LeadSheetCueTextEditControlFrames(
            edit: CGRect(x: startX, y: originY, width: controlSize, height: controlSize),
            shrink: CGRect(x: startX + controlStep, y: originY, width: controlSize, height: controlSize),
            grow: CGRect(x: startX + controlStep * 2, y: originY, width: controlSize, height: controlSize),
            delete: CGRect(x: startX + controlStep * 3, y: originY, width: controlSize, height: controlSize)
        )
    }

    static func controlHitFrames(for cueTextLayout: LeadSheetCueTextLayout,
        within bounds: CGRect? = nil) -> LeadSheetCueTextEditControlFrames {
        let controls = controlFrames(for: cueTextLayout, within: bounds)
        let frames = [controls.edit, controls.shrink, controls.grow, controls.delete]
        let hits = frames.enumerated().map { index, frame in
            let padded = frame.insetBy(dx: -controlHitOutset, dy: -controlHitOutset)
            let minX = index == 0 ? padded.minX : (frames[index - 1].maxX + frame.minX) / 2
            let maxX = index == frames.count - 1 ? padded.maxX : (frame.maxX + frames[index + 1].minX) / 2
            return CGRect(x: minX, y: padded.minY, width: maxX - minX, height: padded.height)
        }
        return LeadSheetCueTextEditControlFrames(edit: hits[0], shrink: hits[1], grow: hits[2], delete: hits[3])
    }

    static func bodyHitTarget(
        at location: CGPoint,
        in cueTextLayouts: [LeadSheetCueTextLayout]
    ) -> LeadSheetCueTextLayout? {
        func nearest(in candidates: [LeadSheetCueTextLayout], frame: (LeadSheetCueTextLayout) -> CGRect) -> LeadSheetCueTextLayout? {
            candidates.reduce(nil) { best, cue in
                guard let best else { return cue }
                let candidate = frame(cue), existing = frame(best)
                let candidateDistance = hypot(candidate.midX - location.x, candidate.midY - location.y)
                let existingDistance = hypot(existing.midX - location.x, existing.midY - location.y)
                return candidateDistance < existingDistance ? cue : best
            }
        }
        let visible = cueTextLayouts.filter { $0.frame.contains(location) }
        if !visible.isEmpty { return nearest(in: visible, frame: { $0.frame }) }
        return nearest(in: cueTextLayouts.filter { editHitFrame(for: $0).contains(location) },
            frame: { editHitFrame(for: $0) })
    }

    static func hitTarget(
        at location: CGPoint,
        in cueTextLayouts: [LeadSheetCueTextLayout],
        selectedCueTextID: UUID?,
        controlBounds: CGRect? = nil
    ) -> CueTextEditHitTarget? {
        let selected = cueTextLayouts.first { $0.id == selectedCueTextID }
        func controlTarget(_ controls: LeadSheetCueTextEditControlFrames, cue: LeadSheetCueTextLayout) -> CueTextEditHitTarget? {
            for (frame, action) in [(controls.edit, CueTextEditHitTarget.Action.edit),
                (controls.shrink, .shrink), (controls.grow, .grow), (controls.delete, .delete)] {
                if frame.contains(location) { return CueTextEditHitTarget(cueTextID: cue.id, action: action) }
            }
            return nil
        }
        if let selected, let control = controlTarget(controlFrames(for: selected, within: controlBounds), cue: selected) { return control }
        if cueTextLayouts.contains(where: { $0.frame.contains(location) }),
           let cue = bodyHitTarget(at: location, in: cueTextLayouts) {
            return CueTextEditHitTarget(cueTextID: cue.id, action: .select)
        }
        if let selected, let control = controlTarget(controlHitFrames(for: selected, within: controlBounds), cue: selected) { return control }
        guard let cue = bodyHitTarget(at: location, in: cueTextLayouts) else { return nil }
        return CueTextEditHitTarget(cueTextID: cue.id, action: .select)
    }

    static func moveHitTarget(
        at location: CGPoint,
        in cueTextLayouts: [LeadSheetCueTextLayout]
    ) -> LeadSheetCueTextLayout? {
        bodyHitTarget(at: location, in: cueTextLayouts)
    }

}

enum LeadSheetRoadmapMarkerEditOverlayGeometry {
    static let controlSize: CGFloat = 18
    static let controlHitOutset: CGFloat = 6
    static let editFrameHitOutset: CGFloat = 14

    static func editFrame(for markerLayout: LeadSheetRoadmapMarkerLayout) -> CGRect {
        let horizontalPadding: CGFloat = markerLayout.type.isStandaloneNotationMarker ? 3 : 4
        let verticalPadding: CGFloat = 2
        let minimumWidth: CGFloat = markerLayout.type.isStandaloneNotationMarker ? 44 : 28
        let minimumHeight: CGFloat = markerLayout.type.containsNotationMarkerGlyph ? 44 : 24
        let paddedFrame = markerLayout.frame.insetBy(dx: -horizontalPadding, dy: -verticalPadding)
        let width = max(minimumWidth, paddedFrame.width)
        let height = max(minimumHeight, paddedFrame.height)
        return CGRect(
            x: paddedFrame.midX - width / 2,
            y: paddedFrame.midY - height / 2,
            width: width,
            height: height
        )
    }

    static func editHitFrame(for markerLayout: LeadSheetRoadmapMarkerLayout) -> CGRect {
        editFrame(for: markerLayout).insetBy(dx: -editFrameHitOutset, dy: -editFrameHitOutset)
    }

    static func controlFrames(
        for markerLayout: LeadSheetRoadmapMarkerLayout
    ) -> LeadSheetRoadmapMarkerEditControlFrames {
        let editFrame = editFrame(for: markerLayout)
        return LeadSheetRoadmapMarkerEditControlFrames(
            delete: CGRect(
                x: editFrame.minX - controlSize / 2,
                y: editFrame.minY - controlSize / 2,
                width: controlSize,
                height: controlSize
            )
        )
    }

    static func hitTarget(
        at location: CGPoint,
        in markerLayouts: [LeadSheetRoadmapMarkerLayout],
        selectedMarkerID: UUID?
    ) -> RoadmapMarkerEditHitTarget? {
        for markerLayout in markerLayouts.reversed() {
            let isSelected = selectedMarkerID == markerLayout.id
            let controlFrames = controlFrames(for: markerLayout)

            if isSelected,
               controlFrames.delete.insetBy(dx: -controlHitOutset, dy: -controlHitOutset).contains(location) {
                return RoadmapMarkerEditHitTarget(markerID: markerLayout.id, action: .delete)
            }

            if editHitFrame(for: markerLayout).contains(location) {
                return RoadmapMarkerEditHitTarget(markerID: markerLayout.id, action: .select)
            }
        }

        return nil
    }

    static func moveHitTarget(
        at location: CGPoint,
        in markerLayouts: [LeadSheetRoadmapMarkerLayout]
    ) -> LeadSheetRoadmapMarkerLayout? {
        for markerLayout in markerLayouts.reversed() {
            let controlFrames = controlFrames(for: markerLayout)
            if controlFrames.delete.insetBy(dx: -controlHitOutset, dy: -controlHitOutset).contains(location) {
                continue
            }

            if editHitFrame(for: markerLayout).contains(location) {
                return markerLayout
            }
        }

        return nil
    }

    static func clampedFrame(_ frame: CGRect, in movementFrame: CGRect) -> CGRect {
        let width = min(max(1, frame.width), max(1, movementFrame.width))
        let x = min(
            max(frame.minX, movementFrame.minX),
            max(movementFrame.minX, movementFrame.maxX - width)
        )
        return CGRect(
            x: x,
            y: movementFrame.minY + (movementFrame.height - frame.height) / 2,
            width: width,
            height: frame.height
        )
    }

    static func normalizedOffset(for frame: CGRect, in movementFrame: CGRect) -> Double {
        let availableWidth = movementFrame.width - frame.width
        guard availableWidth > 0 else {
            return 0
        }

        return Double((frame.minX - movementFrame.minX) / availableWidth)
    }
}

#endif
