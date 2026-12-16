#if canImport(UIKit)
import PencilKit
import UIKit

struct LeadSheetPersistentInkSerialization {
    var drawingData: Data?
    var normalizationNeeded: Bool
}

enum LeadSheetPersistentInkColorPolicy {
    static let inkColor = UIColor(white: 0.06, alpha: 1)

    private static let componentTolerance: CGFloat = 0.015

    static func inkingTool(width: CGFloat) -> PKInkingTool {
        PKInkingTool(.pen, color: inkColor, width: width)
    }

    static func normalizedDrawing(_ drawing: PKDrawing) -> PKDrawing {
        let strokes = drawing.strokes
        guard strokes.contains(where: needsNormalization) else {
            return drawing
        }

        return PKDrawing(strokes: strokes.map(normalizedStroke))
    }

    static func normalizedDrawingData(_ drawingData: Data?) -> Data? {
        guard let drawingData,
              let drawing = try? PKDrawing(data: drawingData) else {
            return drawingData
        }

        let strokes = drawing.strokes
        guard !strokes.isEmpty else {
            return drawingData == PKDrawing().dataRepresentation() ? nil : drawingData
        }

        // PencilKit can rewrite an otherwise identical archive across OS
        // versions. Keep the original source bytes when its ink already has
        // the persistent color/type; decoding alone must not rewrite it.
        guard strokes.contains(where: needsNormalization) else { return drawingData }
        return PKDrawing(strokes: strokes.map(normalizedStroke)).dataRepresentation()
    }

    static func persistentDrawingData(for drawing: PKDrawing) -> Data? {
        serialization(for: drawing).drawingData
    }

    static func serialization(for drawing: PKDrawing) -> LeadSheetPersistentInkSerialization {
        let strokes = drawing.strokes
        let strokeCount = strokes.count
        guard strokeCount > 0 else {
            return LeadSheetPersistentInkSerialization(
                drawingData: nil,
                normalizationNeeded: false
            )
        }

        let normalizationNeeded = strokes.contains(where: needsNormalization)
        let persistentDrawing = normalizationNeeded
            ? PKDrawing(strokes: strokes.map(normalizedStroke))
            : drawing
        return LeadSheetPersistentInkSerialization(
            drawingData: persistentDrawing.dataRepresentation(),
            normalizationNeeded: normalizationNeeded
        )
    }

    static func needsNormalization(_ drawing: PKDrawing) -> Bool {
        drawing.strokes.contains(where: needsNormalization)
    }

    private static func normalizedStroke(_ stroke: PKStroke) -> PKStroke {
        guard needsNormalization(stroke) else { return stroke }
        var corrected = stroke
        corrected.ink = PKInk(persistentType(for: stroke.ink.inkType), color: inkColor)
        return corrected
    }

    private static let supportedTypes = Set(FreeInkPenStyle.allCases.map(\.inkType))

    private static func persistentType(for type: PKInkingTool.InkType) -> PKInkingTool.InkType {
        supportedTypes.contains(type) ? type : .pen
    }

    private static func needsNormalization(_ stroke: PKStroke) -> Bool {
        !supportedTypes.contains(stroke.ink.inkType) || !matchesPersistentInkColor(stroke.ink.color)
    }

    static func matchesPersistentInkColor(_ color: UIColor) -> Bool {
        matchesPersistentInkComponents(color)
    }

    private static func matchesPersistentInkComponents(_ color: UIColor) -> Bool {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return false
        }

        return abs(red - 0.06) <= componentTolerance
            && abs(green - 0.06) <= componentTolerance
            && abs(blue - 0.06) <= componentTolerance
            && alpha >= 0.98
    }
}

enum LeadSheetPersistentInkCoordinateSpacePolicy {
    static func coordinateSpace(for frame: CGRect) -> PersistentInkCoordinateSpace? {
        PersistentInkCoordinateSpace(size: frame.size)
    }

    static func coordinateSpace(
        for activeInkScope: LeadSheetActiveInkScope,
        pageLayout: LeadSheetPageLayout?
    ) -> PersistentInkCoordinateSpace? {
        switch activeInkScope {
        case .page(let frame):
            guard let pageLayout else {
                return coordinateSpace(for: frame)
            }
            return pageCoordinateSpace(for: pageLayout, relativeTo: frame)

        case .header(let frame),
             .chords(let frame, _),
             .rhythmicMeasure(_, let frame),
             .noteSelection(let frame):
            return coordinateSpace(for: frame)
        }
    }

    static func pageCoordinateSpace(
        for pageLayout: LeadSheetPageLayout,
        relativeTo frame: CGRect
    ) -> PersistentInkCoordinateSpace? {
        PersistentInkCoordinateSpace(
            size: frame.size,
            measureAnchors: measureAnchors(in: pageLayout, relativeTo: frame),
            chordAnchors: chordAnchors(in: pageLayout, relativeTo: frame),
            engravingPreset: pageLayout.engravingPreset
        )
    }

    static func pageSourceCoordinateSpace(
        _ coordinateSpace: PersistentInkCoordinateSpace?,
        chart: Chart
    ) -> PersistentInkCoordinateSpace? {
        LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(coordinateSpace, chart: chart)
    }

    static func sourceCoordinateSpace(
        _ coordinateSpace: PersistentInkCoordinateSpace?,
        for activeInkScope: LeadSheetActiveInkScope,
        chart: Chart
    ) -> PersistentInkCoordinateSpace? {
        switch activeInkScope {
        case .page:
            return pageSourceCoordinateSpace(coordinateSpace, chart: chart)
        case .header,
             .chords,
             .rhythmicMeasure,
             .noteSelection:
            return coordinateSpace
        }
    }

    /// Older Rhythm drafts stored local coordinates in the smaller lane
    /// below an already-rendered ending. Recognize only that exact saved size
    /// and translate into the stable lane without stretching the handwriting.
    static func migratingLegacyChordScopeDrawing(
        from drawingData: Data?, sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        activeInkScope: LeadSheetActiveInkScope, pageLayout: LeadSheetPageLayout?
    ) -> PKDrawing? {
        guard case .chords(let frame, _) = activeInkScope,
              let pageLayout, pageLayout.systems.first?.layoutStyle == .rhythmSectionSheet,
              let sourceCoordinateSpace,
              sourceCoordinateSpace.measureAnchors?.isEmpty != false,
              sourceCoordinateSpace.chordAnchors?.isEmpty != false,
              let drawingData, let drawing = try? PKDrawing(data: drawingData), !drawing.strokes.isEmpty else { return nil }
        let legacy = LeadSheetActiveInkScope.legacyChordWritingRegion(for: pageLayout).frame
        let current = LeadSheetActiveInkScope.chordWritingRegion(for: pageLayout).frame
        guard frame == current, legacy != current,
              sourceCoordinateSpace.size == legacy.size,
              sourceCoordinateSpace.size != current.size else { return nil }
        return drawing.transformed(using: CGAffineTransform(
            translationX: legacy.minX - current.minX, y: legacy.minY - current.minY))
    }

    static func measureAnchors(
        in pageLayout: LeadSheetPageLayout,
        relativeTo frame: CGRect
    ) -> [PersistentInkMeasureAnchor] {
        pageLayout.systems
            .flatMap { system in system.measures.compactMap { measureLayout in
                guard let measureID = measureLayout.sourceMeasureID else {
                    return nil
                }

                let anchorFrame = measureLayout.chordWritingFrame.offsetBy(
                    dx: -frame.minX,
                    dy: -frame.minY
                )
                return PersistentInkMeasureAnchor(
                    measureID: measureID,
                    frame: anchorFrame,
                    staffFrame: system.staffLineYPositions.count == 5
                        ? measureLayout.staffFrame.insetBy(dx: 0, dy: 2).offsetBy(
                            dx: -frame.minX, dy: -frame.minY)
                        : nil
                )
            } }
    }

    static func chordAnchors(
        in pageLayout: LeadSheetPageLayout,
        relativeTo frame: CGRect
    ) -> [PersistentInkChordAnchor] {
        pageLayout.systems
            .flatMap(\.measures)
            .flatMap { measureLayout -> [PersistentInkChordAnchor] in
                guard let measureID = measureLayout.sourceMeasureID else {
                    return []
                }

                return measureLayout.chordLayouts.compactMap { chordLayout in
                    let anchorFrame = chordLayout.frame.offsetBy(
                        dx: -frame.minX,
                        dy: -frame.minY
                    )
                    return PersistentInkChordAnchor(
                        measureID: measureID,
                        chordID: chordLayout.id,
                        frame: anchorFrame,
                        registrationPoint: CGPoint(
                            x: chordLayout.snapGuideTarget.x - frame.minX,
                            y: chordLayout.snapGuideTarget.y - frame.minY
                        )
                    )
                }
            }
    }

    static func drawing(
        from drawingData: Data?,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        targetFrame: CGRect
    ) -> PKDrawing? {
        guard let drawingData,
              let drawing = try? PKDrawing(data: drawingData) else {
            return nil
        }

        let normalizedDrawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(drawing)
        return Self.drawing(
            normalizedDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: coordinateSpace(for: targetFrame)
        )
    }

    static func drawing(
        from drawingData: Data?,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        targetCoordinateSpace: PersistentInkCoordinateSpace?
    ) -> PKDrawing? {
        guard let drawingData,
              let drawing = try? PKDrawing(data: drawingData) else {
            return nil
        }

        let normalizedDrawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(drawing)
        return Self.drawing(
            normalizedDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
    }

    static func drawing(
        _ drawing: PKDrawing,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        targetCoordinateSpace: PersistentInkCoordinateSpace?
    ) -> PKDrawing {
        guard let sourceCoordinateSpace,
              let targetCoordinateSpace,
              sourceCoordinateSpace != targetCoordinateSpace else {
            return drawing
        }

        let sourceSize = sourceCoordinateSpace.size
        let targetSize = targetCoordinateSpace.size
        guard sourceSize.width > 0,
              sourceSize.height > 0,
              targetSize.width > 0,
              targetSize.height > 0,
              sourceSize.width.isFinite,
              sourceSize.height.isFinite,
              targetSize.width.isFinite,
              targetSize.height.isFinite else {
            return drawing
        }

        // Compare authored measure and chord geometry for page ink. Rotation
        // alone must keep the existing logical paper coordinates.
        if isPageCoordinateSpace(sourceCoordinateSpace)
            || isPageCoordinateSpace(targetCoordinateSpace) {
            return pageRelativeDrawing(drawing, from: sourceCoordinateSpace, to: targetCoordinateSpace)
        }

        // Header, chord and rhythmic canvases retain their existing mapping.
        return drawing.transformed(using: CGAffineTransform(
            scaleX: targetSize.width / sourceSize.width,
            y: targetSize.height / sourceSize.height
        ))
    }

    static func persistentDrawingData(
        from drawingData: Data?,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        targetFrame: CGRect
    ) -> Data? {
        guard let drawing = drawing(
            from: drawingData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetFrame: targetFrame
        ) else {
            return nil
        }

        return LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: drawing)
    }

    static func persistentDrawingData(
        from drawingData: Data?,
        sourceCoordinateSpace: PersistentInkCoordinateSpace?,
        targetCoordinateSpace: PersistentInkCoordinateSpace?
    ) -> Data? {
        guard let drawing = drawing(
            from: drawingData,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        ) else {
            return nil
        }

        return LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: drawing)
    }

    private static func isPageCoordinateSpace(_ space: PersistentInkCoordinateSpace) -> Bool {
        space.measureAnchors?.isEmpty == false || space.chordAnchors?.isEmpty == false
    }

    static func changesStaffEngraving(
        from source: PersistentInkCoordinateSpace,
        to target: PersistentInkCoordinateSpace
    ) -> Bool {
        guard let sourcePreset = source.engravingPreset,
              let targetPreset = target.engravingPreset else { return false }
        if sourcePreset != targetPreset { return true }

        // Custom spacing can change the five staff lines without changing the
        // engraving preset. Translation or repagination alone is not evidence
        // of that change; only compare valid, uniquely identified staff heights.
        let sourceAnchors = source.measureAnchors ?? []
        let targetAnchors = target.measureAnchors ?? []
        guard !sourceAnchors.isEmpty, !targetAnchors.isEmpty,
              Set(sourceAnchors.map(\.measureID)).count == sourceAnchors.count,
              Set(targetAnchors.map(\.measureID)).count == targetAnchors.count else { return false }
        let targets = Dictionary(targetAnchors.map { ($0.measureID, $0) },
            uniquingKeysWith: { first, _ in first })
        var heightChanged = false
        for anchor in sourceAnchors {
            guard let targetAnchor = targets[anchor.measureID] else { continue }
            guard let sourceStaff = anchor.staffFrame, let targetStaff = targetAnchor.staffFrame,
                  validFrame(anchor.frame), validFrame(targetAnchor.frame),
                  validFrame(sourceStaff), validFrame(targetStaff) else { return false }
            heightChanged = heightChanged || abs(sourceStaff.height - targetStaff.height) > 0.01
        }
        return heightChanged
    }

    private struct MeasureGeometry {
        var id: UUID
        var frame: CGRect
        var writingTop: CGFloat
    }

    private struct MeasureRow {
        var measures: [MeasureGeometry]
        var frame: CGRect
        var top: CGFloat
    }

    private final class TailPaperInkCacheKey: NSObject {
        let data: Data
        let space: PersistentInkCoordinateSpace

        init(data: Data, space: PersistentInkCoordinateSpace) {
            self.data = data
            self.space = space
        }

        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(data)
            hasher.combine(space)
            return hasher.finalize()
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? TailPaperInkCacheKey else { return false }
            return data == other.data && space == other.space
        }
    }

    private static let tailPaperInkBoundsCache: NSCache<TailPaperInkCacheKey, NSValue> = {
        let cache = NSCache<TailPaperInkCacheKey, NSValue>()
        cache.countLimit = 16
        cache.totalCostLimit = 16 * 1_024 * 1_024
        return cache
    }()

    /// The same connected groups that staff projection leaves on paper can
    /// retain an otherwise empty page after Restore Ink removes its last mark.
    /// Missing legacy staff geometry is not evidence for a new ownership guess.
    static func unownedTailPaperInkBounds(
        from data: Data?, sourceCoordinateSpace: PersistentInkCoordinateSpace?
    ) -> CGRect? {
        guard let data, !data.isEmpty, let sourceCoordinateSpace else { return nil }
        let key = TailPaperInkCacheKey(data: data, space: sourceCoordinateSpace)
        if let cached = tailPaperInkBoundsCache.object(forKey: key) {
            return cached.cgRectValue.isNull ? nil : cached.cgRectValue
        }
        let rows = measureRows(from: measureGeometry(in: sourceCoordinateSpace, usesStaffFrames: true))
        guard let last = rows.last,
              let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        let padding = rows.map { $0.frame.height }.min()! / 16
        let bounds = connectedStrokeGroups(drawing.strokes, padding: padding).reduce(CGRect.null) { result, indices in
            let group = indices.reduce(CGRect.null) { $0.union(drawing.strokes[$1].renderBounds) }
            return isUnownedTailPaperInk(group, below: last.frame) ? result.union(group) : result
        }
        tailPaperInkBoundsCache.setObject(NSValue(cgRect: bounds), forKey: key, cost: data.count)
        return bounds.isNull ? nil : bounds
    }

    private static func measureGeometry(
        in space: PersistentInkCoordinateSpace,
        usesStaffFrames: Bool
    ) -> [MeasureGeometry] {
        (space.measureAnchors ?? []).compactMap { anchor in
            let frame = usesStaffFrames ? anchor.staffFrame : anchor.frame
            guard let frame, validFrame(frame), validFrame(anchor.frame) else { return nil }
            return MeasureGeometry(id: anchor.measureID, frame: frame.rect,
                writingTop: anchor.frame.rect.minY)
        }
    }

    private static func measureRows(from measures: [MeasureGeometry]) -> [MeasureRow] {
        var rows: [MeasureRow] = []
        for measure in measures.sorted(by: { $0.frame.minY < $1.frame.minY }) {
            if let index = rows.indices.last, abs(rows[index].frame.minY - measure.frame.minY) < 0.01 {
                rows[index].measures.append(measure)
                rows[index].frame = rows[index].frame.union(measure.frame)
                rows[index].top = min(rows[index].top, measure.writingTop)
            } else {
                rows.append(MeasureRow(measures: [measure], frame: measure.frame, top: measure.writingTop))
            }
        }
        return rows
    }

    private static func isUnownedTailPaperInk(_ bounds: CGRect, below lastStaff: CGRect) -> Bool {
        bounds.minY > lastStaff.maxY + max(80, lastStaff.height * 2)
    }

    private static func pageRelativeDrawing(
        _ drawing: PKDrawing,
        from source: PersistentInkCoordinateSpace,
        to target: PersistentInkCoordinateSpace
    ) -> PKDrawing {
        let engravingChanged = changesStaffEngraving(from: source, to: target)
        guard engravingChanged || abs(source.width - target.width) < 0.01 else { return drawing }
        let chordAttachments = LeadSheetFreeInkChordAttachmentPolicy(source: source, target: target)
        let usesStaffFrames = (source.measureAnchors ?? []).contains { $0.staffFrame != nil }
            || (target.measureAnchors ?? []).contains { $0.staffFrame != nil }
        let canProjectMeasures = source.measureAnchors != target.measureAnchors
        let sourceMeasures = canProjectMeasures ? measureGeometry(in: source, usesStaffFrames: usesStaffFrames) : []
        let targetMeasures = canProjectMeasures ? measureGeometry(in: target, usesStaffFrames: usesStaffFrames) : []
        let hasMeasureGeometry = !sourceMeasures.isEmpty && !targetMeasures.isEmpty
            && sourceMeasures.count == source.measureAnchors?.count
            && targetMeasures.count == target.measureAnchors?.count
            && Set(sourceMeasures.map(\.id)).count == sourceMeasures.count
            && Set(targetMeasures.map(\.id)).count == targetMeasures.count
        guard chordAttachments.hasMovedChords || hasMeasureGeometry else { return drawing }

        let rows = hasMeasureGeometry ? measureRows(from: sourceMeasures) : []
        let targetFrames = Dictionary(targetMeasures.map { ($0.id, $0.frame) },
            uniquingKeysWith: { first, _ in first })
        let transforms = rows.map { rowTransform(for: $0, targetFrames: targetFrames) }

        var strokes = drawing.strokes
        var didTransform = false
        let padding = (rows.map { $0.frame.height }.min() ?? 48) / 16
        for indices in connectedStrokeGroups(strokes, padding: padding) {
            let strokeBounds = indices.map { strokes[$0].renderBounds }
            let bounds = strokeBounds.reduce(CGRect.null) { $0.union($1) }
            let transform: CGAffineTransform?
            // A stationary chord must not prevent a shortened measure from
            // moving its handwriting inside the new barline.
            if let chordTransform = chordAttachments.transform(for: bounds), !chordTransform.isIdentity {
                transform = chordTransform
            } else if let index = owningRow(for: bounds, strokeBounds: strokeBounds,
                in: rows, engravingChanged: engravingChanged && usesStaffFrames) {
                transform = transforms[index] ?? measureTransform(for: bounds,
                    in: rows[index], targetFrames: targetFrames)
            } else if hasMeasureGeometry,
                      let owner = chordAttachments.rhythmMeasureForInkBelowChord(bounds),
                      let destination = targetFrames[owner.id] {
                transform = frameTransform(from: owner.staffFrame, to: destination)
            } else {
                transform = nil
            }
            guard let transform, !transform.isIdentity else { continue }
            didTransform = true
            let projected = PKDrawing(strokes: indices.map { strokes[$0] }).transformed(using: transform)
            for (offset, strokeIndex) in indices.enumerated() {
                strokes[strokeIndex] = projected.strokes[offset]
            }
        }
        return didTransform ? PKDrawing(strokes: strokes) : drawing
    }

    private static func owningRow(
        for bounds: CGRect,
        strokeBounds: [CGRect],
        in rows: [MeasureRow],
        engravingChanged: Bool
    ) -> Int? {
        if engravingChanged {
            guard let first = rows.first, bounds.maxY >= first.top else { return nil }
            let index = rows.indices.last(where: { bounds.midY >= rows[$0].top }) ?? 0
            if index == rows.count - 1, isUnownedTailPaperInk(bounds, below: rows[index].frame) {
                return nil
            }
            return index
        }

        // Keep connected writing on one system. Between systems, attach only
        // within a short band below a measure, where players write cues.
        let touchedRows = rows.indices.filter { index in
            let frame = rows[index].frame
            return bounds.intersects(frame) && strokeBounds.contains { $0.intersects(frame) }
        }
        if !touchedRows.isEmpty {
            return touchedRows.count == 1 ? touchedRows.first : nil
        }
        let rowsAbove = rows.indices.filter { index in
            let measureSpan = rows[index].frame
            let attachmentDepth = min(64, measureSpan.height)
            return bounds.midX >= measureSpan.minX && bounds.midX <= measureSpan.maxX
                && bounds.minY >= measureSpan.maxY
                && bounds.maxY <= measureSpan.maxY + attachmentDepth
        }
        return rowsAbove.count == 1 ? rowsAbove.first : nil
    }

    private static func rowTransform(
        for row: MeasureRow,
        targetFrames: [UUID: CGRect]
    ) -> CGAffineTransform? {
        let matches = row.measures.compactMap { targetFrames[$0.id] }
        guard matches.count == row.measures.count, let first = matches.first,
              matches.allSatisfy({ abs($0.minY - first.minY) < 0.01
                  && abs($0.height - first.height) < 0.01 }) else { return nil }
        let destination = matches.reduce(CGRect.null) { $0.union($1) }
        guard let transform = frameTransform(from: row.frame, to: destination),
              zip(row.measures, matches).allSatisfy({ measure, targetFrame in
                  let projected = measure.frame.applying(transform)
                  return abs(projected.minX - targetFrame.minX) < 0.01
                      && abs(projected.maxX - targetFrame.maxX) < 0.01
                      && abs(projected.minY - targetFrame.minY) < 0.01
                      && abs(projected.maxY - targetFrame.maxY) < 0.01
              }) else {
            // Row endpoints can agree even when an internal barline moved.
            return nil
        }
        return transform
    }

    private static func measureTransform(
        for bounds: CGRect,
        in row: MeasureRow,
        targetFrames: [UUID: CGRect]
    ) -> CGAffineTransform? {
        let owner = row.measures.min { first, second in
            horizontalDistance(bounds.midX, to: first.frame)
                < horizontalDistance(bounds.midX, to: second.frame)
        }
        guard let owner, let destination = targetFrames[owner.id] else { return nil }
        return frameTransform(from: owner.frame, to: destination)
    }

    static func frameTransform(from source: CGRect, to target: CGRect) -> CGAffineTransform? {
        let sx = target.width / source.width
        let sy = target.height / source.height
        let tx = target.minX - source.minX * sx
        let ty = target.minY - source.minY * sy
        guard sx.isFinite, sy.isFinite, sx > 0, sy > 0,
              tx.isFinite, ty.isFinite else { return nil }
        return CGAffineTransform(a: sx, b: 0, c: 0, d: sy,
            tx: tx, ty: ty)
    }

    private static func horizontalDistance(_ x: CGFloat, to frame: CGRect) -> CGFloat {
        if x < frame.minX { return frame.minX - x }
        if x > frame.maxX { return x - frame.maxX }
        return 0
    }

    private static func connectedStrokeGroups(_ strokes: [PKStroke], padding: CGFloat) -> [[Int]] {
        let bounds = strokes.map { $0.renderBounds.insetBy(dx: -padding, dy: -padding) }
        var parents = Array(strokes.indices)
        func root(_ index: Int) -> Int {
            var cursor = index
            while parents[cursor] != cursor { cursor = parents[cursor] }
            return cursor
        }
        let ordered = strokes.indices.sorted { bounds[$0].minX < bounds[$1].minX }
        for (offset, first) in ordered.enumerated() {
            for second in ordered.dropFirst(offset + 1) {
                if bounds[second].minX > bounds[first].maxX { break }
                if bounds[first].intersects(bounds[second]) {
                    parents[root(second)] = root(first)
                }
            }
        }
        var groups: [Int: [Int]] = [:]
        for index in strokes.indices { groups[root(index), default: []].append(index) }
        return groups.values.sorted { $0[0] < $1[0] }
    }

    private static func validFrame(_ frame: PersistentInkFrame) -> Bool {
        return frame.x.isFinite && frame.y.isFinite && frame.width.isFinite
            && frame.height.isFinite && frame.width > 0 && frame.height > 0
    }
}

struct LeadSheetInteractionModeStatePolicy {
    var selectionTapEnabled: Bool
    var inkSelectionTapEnabled: Bool
    var measureResizePanEnabled: Bool
    var renderedEditTapEnabled: Bool
    var renderedObjectMovePanEnabled: Bool
    var renderedEditOverlayHidden: Bool
    var renderedEditOverlayInteractionEnabled: Bool
    var pageInkCanvasInteractionEnabled: Bool
    var clearsMeasureResizeDrag: Bool
    var clearsRenderedObjectInteractionState: Bool
    var hidesPageInkCanvas: Bool
    var inkTool: PKInkingTool
    var inkToolMode: EditorInkToolMode
    var drawingPolicy: PKCanvasViewDrawingPolicy

    var canvasTool: PKTool {
        switch inkToolMode {
        case .write:
            return inkTool
        case .erase:
            return PKEraserTool(.bitmap)
        }
    }

    static func resolve(
        for interactionMode: EditorCanvasMode,
        inkToolMode: EditorInkToolMode = .write,
        freeInkPenSettings: FreeInkPenSettings = .init()
    ) -> LeadSheetInteractionModeStatePolicy {
        let allowsTransparentEditOverlay = interactionMode.allowsChordObjectEditing
            || interactionMode.allowsCueTextEditing
            || interactionMode.allowsPageInkEditing
        return LeadSheetInteractionModeStatePolicy(
            selectionTapEnabled: interactionMode.allowsMeasureSelection || interactionMode.allowsNoteSelection,
            inkSelectionTapEnabled: interactionMode.allowsNoteSelection
                || interactionMode.allowsChordInkEditing
                || interactionMode.allowsHeaderInkEditing
                || interactionMode.allowsPageInkEditing,
            measureResizePanEnabled: interactionMode.showsMeasureResizeHandles,
            renderedEditTapEnabled: allowsTransparentEditOverlay,
            renderedObjectMovePanEnabled: allowsTransparentEditOverlay,
            renderedEditOverlayHidden: !allowsTransparentEditOverlay,
            renderedEditOverlayInteractionEnabled: allowsTransparentEditOverlay,
            pageInkCanvasInteractionEnabled: interactionMode.allowsAnyInkEditing,
            clearsMeasureResizeDrag: !interactionMode.showsMeasureResizeHandles,
            clearsRenderedObjectInteractionState: !interactionMode.allowsChordObjectEditing
                && !interactionMode.allowsCueTextEditing,
            hidesPageInkCanvas: !interactionMode.allowsAnyInkEditing,
            inkTool: interactionMode.allowsPageInkEditing ? freeInkPenSettings.tool : inkTool(for: interactionMode),
            inkToolMode: interactionMode.allowsAnyInkEditing ? inkToolMode : .write,
            drawingPolicy: LeadSheetLiveInkInputPolicy.drawingPolicy(for: interactionMode)
        )
    }

    private static func inkTool(for interactionMode: EditorCanvasMode) -> PKInkingTool {
        if interactionMode.allowsNoteSelectionInk {
            return PKInkingTool(
                .pen,
                color: UIColor(red: 0.12, green: 0.36, blue: 0.88, alpha: 0.9),
                width: 2.4
            )
        }

        if interactionMode.allowsChordInkEditing {
            return LeadSheetPersistentInkColorPolicy.inkingTool(width: 2.5)
        }

        return LeadSheetPersistentInkColorPolicy.inkingTool(width: 2.8)
    }

}

enum LeadSheetLiveInkInputPolicy {
    enum RuntimeEnvironment {
        case device
        case simulator

        static var current: RuntimeEnvironment {
            #if targetEnvironment(simulator)
            return .simulator
            #else
            return .device
            #endif
        }
    }

    static func drawingPolicy(
        for interactionMode: EditorCanvasMode,
        environment: RuntimeEnvironment = .current
    ) -> PKCanvasViewDrawingPolicy {
        guard interactionMode.allowsAnyInkEditing else {
            return .anyInput
        }

        switch environment {
        case .device:
            return .pencilOnly
        case .simulator:
            return .anyInput
        }
    }

    static func allowsCanvasGestureTouch(
        touchType: UITouch.TouchType,
        interactionMode: EditorCanvasMode,
        environment: RuntimeEnvironment = .current
    ) -> Bool {
        guard interactionMode.allowsAnyInkEditing,
              environment == .device else {
            return true
        }

        return touchType == .pencil
    }
}

enum LeadSheetScrollMarginPolicy {
    static let paperHitSlop: CGFloat = 8

    static func allowsPageScrollStart(
        at point: CGPoint,
        paperFrame: CGRect?,
        restrictsToOutsideMargins: Bool
    ) -> Bool {
        guard restrictsToOutsideMargins,
              let paperFrame else {
            return true
        }

        return !paperFrame
            .insetBy(dx: -paperHitSlop, dy: -paperHitSlop)
            .contains(point)
    }

    static func dragAreaFrames(in bounds: CGRect, paperFrame: CGRect?) -> [CGRect] {
        guard let paperFrame,
              !bounds.isEmpty,
              !bounds.isNull else {
            return []
        }

        let protectedFrame = paperFrame.insetBy(dx: -paperHitSlop, dy: -paperHitSlop)
        let candidates = [
            CGRect(
                x: bounds.minX,
                y: bounds.minY,
                width: max(0, protectedFrame.minX - bounds.minX),
                height: bounds.height
            ),
            CGRect(
                x: protectedFrame.maxX,
                y: bounds.minY,
                width: max(0, bounds.maxX - protectedFrame.maxX),
                height: bounds.height
            ),
            CGRect(
                x: bounds.minX,
                y: bounds.minY,
                width: bounds.width,
                height: max(0, protectedFrame.minY - bounds.minY)
            ),
            CGRect(
                x: bounds.minX,
                y: protectedFrame.maxY,
                width: bounds.width,
                height: max(0, bounds.maxY - protectedFrame.maxY)
            )
        ]

        return candidates.filter { $0.width > 1 && $0.height > 1 }
    }
}

enum LeadSheetRenderedObjectMoveScrollLockPolicy {
    static func allowsSimultaneousRecognition(
        involvesRenderedObjectMove: Bool,
        involvesParentScroll: Bool
    ) -> Bool {
        !(involvesRenderedObjectMove && involvesParentScroll)
    }
}

enum LeadSheetRenderedEditTouchPolicy {
    static func allowsTouch(
        touchType: UITouch.TouchType,
        environment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment = .current
    ) -> Bool {
        touchType == .pencil || (environment == .simulator && touchType == .direct)
    }
}

enum LeadSheetObjectMoveTouchPolicy {
    static func allowsMovePan(
        touchType: UITouch.TouchType,
        startsOnMoveTarget: Bool,
        environment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment = .current
    ) -> Bool {
        startsOnMoveTarget && LeadSheetRenderedEditTouchPolicy.allowsTouch(touchType: touchType, environment: environment)
    }
}

enum LeadSheetParentScrollTouchPolicy {
    static func blocksParentScrollStart(
        touchType: UITouch.TouchType,
        interactionMode: EditorCanvasMode,
        environment: LeadSheetLiveInkInputPolicy.RuntimeEnvironment = .current
    ) -> Bool {
        !LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
            touchType: touchType,
            interactionMode: interactionMode,
            environment: environment
        )
    }
}
#endif
