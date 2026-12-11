import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#endif

struct LeadSheetPageLayout: Hashable {
    var pageBounds: CGRect
    var paperFrame: CGRect
    var pages: [LeadSheetPaperPageLayout]
    var header: LeadSheetHeaderLayout
    var systems: [LeadSheetSystemLayout]
    var engravingPreset: EngravingPreset?

    init(
        pageBounds: CGRect,
        paperFrame: CGRect,
        pages: [LeadSheetPaperPageLayout]? = nil,
        header: LeadSheetHeaderLayout,
        systems: [LeadSheetSystemLayout],
        engravingPreset: EngravingPreset? = nil
    ) {
        self.pageBounds = pageBounds
        self.paperFrame = paperFrame
        self.pages = pages ?? [
            LeadSheetPaperPageLayout(
                index: 0,
                frame: paperFrame,
                systemIDs: systems.map(\.id),
                includesHeader: true
            )
        ]
        self.header = header
        self.systems = systems
        self.engravingPreset = engravingPreset
    }
}

struct LeadSheetPaperPageLayout: Identifiable, Hashable {
    var index: Int
    var frame: CGRect
    var systemIDs: [UUID]
    var includesHeader: Bool

    var id: Int { index }
}

struct LeadSheetHeaderLayout: Hashable {
    var frame: CGRect
    var handwrittenFrame: CGRect
    var titleFrame: CGRect
    var composerFrame: CGRect?
    var styleNoteFrame: CGRect?
    var keyFrame: CGRect?
    var meterFrame: CGRect?
}

struct LeadSheetSystemLayout: Identifiable, Hashable {
    var id: UUID
    var index: Int
    var layoutStyle: ChartLayoutStyle = .leadSheet
    var frame: CGRect
    var staffLineYPositions: [CGFloat]
    var clefFrame: CGRect?
    var keySignatureLayouts: [LeadSheetKeySignatureLayout]
    var keyTextFrame: CGRect?
    var keyText: String?
    var timeSignatureFrame: CGRect?
    var sectionTextFrame: CGRect?
    var sectionText: String?
    var roadmapTextFrame: CGRect?
    var roadmapText: String?
    var roadmapMarkerLayouts: [LeadSheetRoadmapMarkerLayout]
    var endingLayouts: [LeadSheetEndingLayout]
    var measures: [LeadSheetMeasureLayout]
    var paperWritingFrame: CGRect? = nil
    var reservesAnnotationSpace = false
    // Frozen, unresolved annotation geometry for a bounded drag projection.
    // This is view layout data, never part of the saved chart document.
    var annotationBaseLayout: LeadSheetSystemAnnotationBaseLayout? = nil
    // Display-only ownership for bounded measure-number labels; never a
    // spacing reservation or an ink/document coordinate-space change.
    var measureNumberPaperFrame: CGRect? = nil
    var measureNumberLabels: [LeadSheetMeasureNumberLayout]? = nil
}

struct LeadSheetSystemAnnotationBaseLayout: Hashable {
    var endingLayouts: [LeadSheetEndingLayout]
    var roadmapMarkerLayouts: [LeadSheetRoadmapMarkerLayout]
    var fixedLabelFrames: [CGRect]
    var defaultCueLayouts: [LeadSheetCueTextLayout] = []
}

struct LeadSheetKeySignatureLayout: Hashable {
    var symbol: NotationGlyphCatalog.Symbol
    var frame: CGRect
    var staffOffset: CGFloat
    var staffSpace: CGFloat
}

struct LeadSheetMeasureLayout: Identifiable, Hashable {
    var id: UUID
    var sourceMeasureID: UUID?
    var chordInkTargetMeasureID: UUID?
    var index: Int
    var frame: CGRect
    var staffFrame: CGRect
    var chordBandFrame: CGRect
    var writableFrame: CGRect
    var chordLayouts: [LeadSheetChordLayout]
    var noteLayouts: [LeadSheetNoteLayout]
    var repeatMarkerLayouts: [LeadSheetRepeatMarkerLayout]
    var cueTextLayouts: [LeadSheetCueTextLayout]
    var leadingBarline: BarlineType?
    var barlineAfter: BarlineType
    var meterChange: Meter?
    var meterChangeFrame: CGRect?
    var trailingBarlineFrame: CGRect
    var isOpen: Bool
    var preservesOpenMeasureBoundary = false
    var usesPaperMeasureLayout = false
}

extension LeadSheetMeasureLayout {
    var isPaperWritingPlaceholder: Bool {
        usesPaperMeasureLayout && isOpen && (sourceMeasureID == nil || leadingBarline == nil)
    }

    func explicitPaperLeadingBarline(after previous: LeadSheetMeasureLayout?) -> BarlineType? {
        guard usesPaperMeasureLayout, let leadingBarline,
              !repeatMarkerLayouts.contains(where: { $0.edge == .leading }) else { return nil }
        if let previous, !previous.isOpen,
           abs(previous.trailingBarlineFrame.midX - leadingBarlineX) <= 1 {
            return nil
        }
        return leadingBarline
    }

    var leadingBarlineX: CGFloat {
        staffFrame.minX
    }

    var chordWritingFrame: CGRect {
        if chordBandFrame.minY >= staffFrame.minY {
            return frame.insetBy(dx: 2, dy: 2)
        }

        let topY = frame.minY
        let bottomY = min(
            frame.maxY - 2,
            max(staffFrame.minY + 18, chordBandFrame.maxY)
        )
        return CGRect(
            x: staffFrame.minX + 2,
            y: topY,
            width: max(1, staffFrame.width - 4),
            height: max(1, bottomY - topY)
        )
    }
}

extension LeadSheetSystemLayout {
    var usesPaperMeasureLayout: Bool {
        paperWritingFrame != nil
    }

    func paperMeasurePositioningFrame(in paperFrame: CGRect) -> CGRect? {
        if let paperWritingFrame { return paperWritingFrame }
        guard let first = measures.first else { return nil }
        let left = first.staffFrame.minX
        let right = paperFrame.maxX - 40
        guard left.isFinite, right.isFinite, right > left else { return nil }
        return CGRect(x: left, y: first.chordWritingFrame.minY,
            width: right - left, height: first.chordWritingFrame.height)
    }

    /// Bounds used when the user explicitly requests closer system spacing.
    /// Includes writing lanes and glyph outlines, not the row's blank reserve.
    /// Chord sizing is a visual edit: reserve its natural box, so a user resize
    /// cannot repaginate the chart or shift another system and its anchored ink.
    func spacingContentBounds(for chart: Chart) -> CGRect {
        var frames = measures.flatMap { measure -> [CGRect] in
            var frames = [measure.staffFrame, measure.chordBandFrame, measure.writableFrame]
            if chart.layoutStyle != .simpleChordSheet {
                frames.append(measure.chordWritingFrame)
            }
            frames.append(contentsOf: measure.chordLayouts.map(\.naturalFrame))
            frames.append(contentsOf: measure.repeatMarkerLayouts.map(\.occupiedFrame))
            frames.append(contentsOf: measure.cueTextLayouts.map(\.frame))
            if let meterChangeFrame = measure.meterChangeFrame {
                frames.append(meterChangeFrame)
            }
            for note in measure.noteLayouts {
                frames.append(note.selectionFrame)
                var symbol = note.noteheadSymbol
                var center = note.noteheadFrame.center
                switch note.symbolStyle {
                case .wholeRest: symbol = .wholeRest
                case .halfRest: symbol = .halfRest
                case .quarterRest: symbol = .quarterRest; center.y -= 1
                case .eighthRest: symbol = .eighthRest; center.y -= 1
                case .sixteenthRest: symbol = .sixteenthRest; center.y -= 1
                case .pitchedNote, .slash, .measureRepeat: break
                }
                if let symbol,
                   let glyphFrame = Self.spacingGlyphFrame(
                    symbol, centeredAt: center, staffSpace: note.staffSpace, chart: chart
                   ) {
                    frames.append(glyphFrame)
                }
                if let stemEnd = note.stemEnd {
                    if let beamEndPoint = note.beamEndPoint {
                        frames.append(
                            CGRect.lineFrame(from: stemEnd, to: beamEndPoint)
                                .insetBy(dx: -note.staffSpace, dy: -note.staffSpace)
                        )
                    } else if note.flagStyle == .secondaryBackward {
                        frames.append(CGRect(
                            x: stemEnd.x - note.staffSpace * 1.5,
                            y: stemEnd.y - note.staffSpace,
                            width: note.staffSpace * 3,
                            height: note.staffSpace * 2
                        ))
                    } else if note.flagStyle != .none {
                        let flag: NotationGlyphCatalog.Symbol = note.flagStyle == .double
                            ? (note.stemGoesUp ? .flag16thUp : .flag16thDown)
                            : (note.stemGoesUp ? .flag8thUp : .flag8thDown)
                        if let flagFrame = Self.spacingGlyphFrame(
                            flag,
                            anchoredAt: stemEnd,
                            anchorName: note.stemGoesUp ? "stemUpNW" : "stemDownSW",
                            staffSpace: note.staffSpace,
                            chart: chart
                        ) {
                            frames.append(flagFrame)
                        }
                    }
                }
            }
            return frames
        }
        frames.append(contentsOf: endingLayouts.map(\.occupiedFrame))
        frames.append(contentsOf: roadmapMarkerLayouts.map(LeadSheetRoadmapMarkerLabelGeometry.labelFrame))
        frames.append(contentsOf: [sectionTextFrame, roadmapTextFrame, timeSignatureFrame].compactMap { $0 })
        if let clefFrame {
            frames.append(clefFrame)
            if let glyphFrame = Self.spacingGlyphFrame(
                chart.renderedClef == .bass ? .bassClef : .trebleClef,
                centeredAt: CGPoint(x: clefFrame.midX, y: clefFrame.midY + 2),
                staffSpace: 10.5,
                chart: chart
            ) {
                frames.append(glyphFrame)
            }
        }
        for keySignature in keySignatureLayouts {
            frames.append(keySignature.frame)
            if let glyphFrame = Self.spacingGlyphFrame(
                keySignature.symbol,
                centeredAt: keySignature.frame.center,
                staffSpace: keySignature.staffSpace,
                chart: chart
            ) {
                frames.append(glyphFrame)
            }
        }
        return frames.dropFirst().reduce(frames.first ?? .zero) { $0.union($1) }
    }

    private static func spacingGlyphFrame(
        _ symbol: NotationGlyphCatalog.Symbol,
        centeredAt center: CGPoint,
        staffSpace: CGFloat,
        chart: Chart
    ) -> CGRect? {
        guard let boundingBox = SmuflFontMetadataStore.metrics(for: symbol, in: chart.notationFont)?.boundingBox else {
            return nil
        }
        return spacingGlyphFrame(
            boundingBox,
            at: center,
            anchor: boundingBox.center,
            scale: staffSpace * CGFloat(chart.engravingPreset.glyphScale)
        )
    }

    private static func spacingGlyphFrame(
        _ symbol: NotationGlyphCatalog.Symbol,
        anchoredAt point: CGPoint,
        anchorName: String,
        staffSpace: CGFloat,
        chart: Chart
    ) -> CGRect? {
        guard let metrics = SmuflFontMetadataStore.metrics(for: symbol, in: chart.notationFont),
              let boundingBox = metrics.boundingBox else {
            return nil
        }
        return spacingGlyphFrame(
            boundingBox,
            at: point,
            anchor: metrics.anchor(named: anchorName) ?? boundingBox.center,
            scale: staffSpace * CGFloat(chart.engravingPreset.glyphScale)
        )
    }

    private static func spacingGlyphFrame(
        _ boundingBox: SmuflGlyphBoundingBox,
        at point: CGPoint,
        anchor: SmuflPoint,
        scale: CGFloat
    ) -> CGRect {
        CGRect(
            x: point.x + CGFloat(boundingBox.southWest.x - anchor.x) * scale,
            y: point.y - CGFloat(boundingBox.northEast.y - anchor.y) * scale,
            width: CGFloat(boundingBox.width) * scale,
            height: CGFloat(boundingBox.height) * scale
        )
    }
}

struct LeadSheetChordLayout: Identifiable, Hashable {
    var id: UUID
    var text: String
    var symbol: ChordSymbol?
    var frame: CGRect
    var fitFrame: CGRect
    var horizontalCompressionScale: CGFloat
    var renderFontSize: CGFloat?
    var baseFontSize: CGFloat
    // Unscaled selected-font bounds at the same left edge and vertical center.
    var naturalFrame: CGRect
    var usesManualDisplayWidth: Bool
    var usesManualDisplayScale: Bool
    var usesManualHorizontalScale: Bool
    var usesManualVisualPlacement: Bool
    var usesAutomaticImportedFit: Bool
    var importedFitNeedsMoreSpace: Bool
    var snapGuideTarget: CGPoint

    init(
        id: UUID,
        text: String,
        symbol: ChordSymbol? = nil,
        frame: CGRect,
        fitFrame: CGRect? = nil,
        horizontalCompressionScale: CGFloat = 1,
        renderFontSize: CGFloat? = nil,
        baseFontSize: CGFloat = ChartTypographyResolver.structuredChordPrimaryFontSize,
        naturalFrame: CGRect? = nil,
        usesManualDisplayWidth: Bool = false,
        usesManualDisplayScale: Bool = false,
        usesManualHorizontalScale: Bool = false,
        usesManualVisualPlacement: Bool = false,
        usesAutomaticImportedFit: Bool = false,
        importedFitNeedsMoreSpace: Bool = false,
        snapGuideTarget: CGPoint
    ) {
        self.id = id
        self.text = text
        self.symbol = symbol
        self.frame = frame
        self.fitFrame = fitFrame ?? frame
        self.horizontalCompressionScale = horizontalCompressionScale
        self.renderFontSize = renderFontSize
        self.baseFontSize = baseFontSize
        self.naturalFrame = naturalFrame ?? frame
        self.usesManualDisplayWidth = usesManualDisplayWidth
        self.usesManualDisplayScale = usesManualDisplayScale
        self.usesManualHorizontalScale = usesManualHorizontalScale
        self.usesManualVisualPlacement = usesManualVisualPlacement
        self.usesAutomaticImportedFit = usesAutomaticImportedFit
        self.importedFitNeedsMoreSpace = importedFitNeedsMoreSpace
        self.snapGuideTarget = snapGuideTarget
    }
}

struct LeadSheetNoteLayout: Identifiable, Hashable {
    enum SymbolStyle: Hashable {
        case pitchedNote
        case slash
        case wholeRest
        case halfRest
        case quarterRest
        case sixteenthRest
        case eighthRest
        case measureRepeat
    }

    enum HeadStyle: Hashable {
        case whole
        case half
        case filled
    }

    enum FlagStyle: Hashable {
        case none
        case single
        case double
        case secondaryBackward
    }

    var id: UUID
    var symbolStyle: SymbolStyle
    var noteheadSymbol: NotationGlyphCatalog.Symbol?
    var noteheadFrame: CGRect
    var staffSpace: CGFloat
    var headStyle: HeadStyle
    var stemStart: CGPoint?
    var stemEnd: CGPoint?
    var stemGoesUp: Bool
    var flagStyle: FlagStyle
    var dotFrame: CGRect?
    var tieFrame: CGRect?
    var beamEndPoint: CGPoint?
}

struct LeadSheetRepeatMarkerLayout: Identifiable, Hashable {
    enum Edge: String, Hashable {
        case leading
        case trailing
    }

    var roadmapObjectID: UUID
    var edge: Edge
    var frame: CGRect
    var verticalOutset: CGFloat = 0
    var boundarySeparation: CGFloat? = nil

    var occupiedFrame: CGRect {
        frame.insetBy(dx: 0, dy: -verticalOutset)
    }

    var id: String {
        "\(roadmapObjectID.uuidString)-\(edge.rawValue)"
    }
}

enum LeadSheetRepeatBoundaryPolicy {
    static func leadingMarkers(atStartOf measure: LeadSheetMeasureLayout) -> [LeadSheetRepeatMarkerLayout] {
        measure.repeatMarkerLayouts.filter { $0.edge == .leading }
    }

    static func repeatMarkers(
        after measure: LeadSheetMeasureLayout,
        before nextMeasure: LeadSheetMeasureLayout?
    ) -> [LeadSheetRepeatMarkerLayout] {
        var markers = measure.repeatMarkerLayouts.filter { $0.edge == .trailing }

        if let nextMeasure {
            markers.append(
                contentsOf: nextMeasure.repeatMarkerLayouts.filter { $0.edge == .leading }
            )
        }

        return markers
    }

    static func shouldDrawNormalTrailingBarline(
        after measure: LeadSheetMeasureLayout,
        before nextMeasure: LeadSheetMeasureLayout?
    ) -> Bool {
        !measure.isOpen && repeatMarkers(after: measure, before: nextMeasure).isEmpty
    }

    static func markerIDs(_ repeatMarkers: [LeadSheetRepeatMarkerLayout]) -> Set<String> {
        Set(repeatMarkers.map(\.id))
    }

    static func visibleBarlineCount(for repeatMarkers: [LeadSheetRepeatMarkerLayout]) -> Int {
        repeatMarkers.isEmpty ? 0 : 2
    }
}

struct LeadSheetEndingLayout: Identifiable, Hashable {
    var roadmapObjectID: UUID
    var systemIndex: Int
    var type: RoadmapType
    var text: String
    var frame: CGRect
    var showsText: Bool
    var showsLeadingHook: Bool
    var showsTrailingHook: Bool
    var labelFrame: CGRect = .zero
    var labelFontSize: CGFloat = 0
    var labelLineCount: Int = 1
    var laneIndex: Int = 0
    var verticalOffsetFromDefault: CGFloat = 0

    var occupiedFrame: CGRect {
        labelFrame.isEmpty ? frame : frame.union(labelFrame)
    }

    var id: String {
        "\(roadmapObjectID.uuidString)-\(systemIndex)"
    }
}

struct LeadSheetRoadmapMarkerLayout: Identifiable, Hashable {
    var roadmapObjectID: UUID
    var type: RoadmapType
    var text: String
    var frame: CGRect
    var movementFrame: CGRect
    var anchorMeasureID: UUID
    var scale: CGFloat
    var verticalOffsetFromDefault: CGFloat = 0

    var id: UUID {
        roadmapObjectID
    }
}

enum LeadSheetRoadmapMarkerLabelGeometry {
    static func labelFrame(for markerLayout: LeadSheetRoadmapMarkerLayout) -> CGRect {
        if markerLayout.type.containsNotationMarkerGlyph {
            var frame = markerLayout.frame.insetBy(
                dx: markerLayout.type.isStandaloneNotationMarker ? 0 : 2,
                dy: 0
            )
            frame.size.height += max(4, markerLayout.frame.height * 0.18)
            return frame
        }

        return markerLayout.frame.insetBy(dx: 2, dy: 1)
    }
}

struct LeadSheetCueTextLayout: Identifiable, Hashable {
    var id: UUID
    var text: String
    var frame: CGRect
    var hitFrame: CGRect
    var position: CuePosition
    var emphasis: CueEmphasis
    var scale: CGFloat
    var beatFraction: CGFloat?
    var verticalOffset: CGFloat
    var verticalOffsetFromDefault: CGFloat = 0
    var formatting: CueTextFormatting? = nil
}

/// Frozen typography and row constraints for a cue drag. Continuous pointer
/// samples translate this geometry without measuring text or packing pages.
struct LeadSheetCueTextMovePreviewTemplate {
    fileprivate var cueLayout: LeadSheetCueTextLayout
    fileprivate var legacyCueLayout: LeadSheetCueTextLayout? = nil
    fileprivate var measure: LeadSheetMeasureLayout
    fileprivate var system: LeadSheetSystemLayout
    fileprivate var paperFrame: CGRect
    fileprivate var rowTop: CGFloat
    fileprivate var rowBottom: CGFloat
    fileprivate var paperTop: CGFloat
    fileprivate var freePaperTop: CGFloat
    fileprivate var paperBottom: CGFloat
    fileprivate var otherCueFrames: [CGRect]
    fileprivate var obstacles: [CGRect]

    var frame: CGRect { cueLayout.frame }
    var verticalOffsetFromDefault: CGFloat { cueLayout.verticalOffsetFromDefault }
}

enum LeadSheetCueTextTypography {
    static func fontSize(layoutStyle: ChartLayoutStyle, emphasis: CueEmphasis, scale: CGFloat) -> CGFloat {
        let isRhythmSection = layoutStyle == .rhythmSectionSheet
        let baseSize: CGFloat
        switch emphasis {
        case .subtle: baseSize = isRhythmSection ? 12.5 : 12
        case .normal: baseSize = isRhythmSection ? 14 : 13.5
        case .strong: baseSize = isRhythmSection ? 15.5 : 15
        }
        return baseSize * CGFloat(CueText.clampedScale(Double(scale)))
    }
}

struct LeadSheetNoteSelection: Identifiable, Hashable {
    var measureID: UUID
    var noteIndex: Int

    var id: String {
        "\(measureID.uuidString)-\(noteIndex)"
    }
}

struct LeadSheetSelectableNote: Identifiable, Hashable {
    var selection: LeadSheetNoteSelection
    var noteLayout: LeadSheetNoteLayout
    var selectionFrame: CGRect
    var selectionAnchor: CGPoint

    var id: String {
        selection.id
    }
}

enum LeadSheetPageLayoutEngine {
    enum SystemSpacingResolution: Equatable {
        case current
        /// Reconstruct pre-default source geometry only. This deliberately
        /// ignores custom spacing and uses the archived preset density.
        case legacyPreset
    }

    static func cueTextHorizontalOriginRange(
        for region: CueTextHorizontalPlacement.Region,
        measureID: UUID,
        in pageLayout: LeadSheetPageLayout,
        cueWidth: CGFloat
    ) -> ClosedRange<CGFloat>? {
        guard cueWidth.isFinite, cueWidth > 0,
              let system = pageLayout.systems.first(where: { $0.measures.contains { $0.sourceMeasureID == measureID } }),
              let measure = system.measures.first(where: { $0.sourceMeasureID == measureID }) else { return nil }
        return cueTextHorizontalOriginRange(for: region, measure: measure, system: system,
            paperFrame: pageLayout.paperFrame(for: system), cueWidth: cueWidth)
    }

    static func cueTextHorizontalOriginRange(
        for region: CueTextHorizontalPlacement.Region,
        measure: LeadSheetMeasureLayout,
        system: LeadSheetSystemLayout,
        paperFrame: CGRect,
        cueWidth: CGFloat
    ) -> ClosedRange<CGFloat>? {
        let measures = system.measures.filter { $0.sourceMeasureID != nil }
        guard let leading = measures.map(\.staffFrame.minX).min(),
              let trailing = measures.map(\.staffFrame.maxX).max() else { return nil }
        let paperMinimum = paperFrame.minX + 4
        let paperMaximum = max(paperMinimum, paperFrame.maxX - 4 - cueWidth)
        switch region {
        case .measure: return measure.staffFrame.minX...measure.staffFrame.maxX
        case .leadingMargin:
            return paperMinimum...max(paperMinimum, min(leading, paperMaximum))
        case .trailingMargin:
            guard trailing <= paperMaximum else { return nil }
            return trailing...paperMaximum
        }
    }

    private static func horizontallyPlacedCue(
        _ cue: LeadSheetCueTextLayout, model: CueText,
        measure: LeadSheetMeasureLayout, system: LeadSheetSystemLayout, paperFrame: CGRect
    ) -> LeadSheetCueTextLayout {
        guard let placement = model.horizontalPlacement else { return cue }
        let minimum = paperFrame.minX + 4
        let maximum = max(minimum, paperFrame.maxX - 4 - cue.frame.width)
        let requested: CGFloat
        if let range = cueTextHorizontalOriginRange(for: placement.region, measure: measure,
            system: system, paperFrame: paperFrame, cueWidth: cue.frame.width) {
            requested = range.lowerBound + (range.upperBound - range.lowerBound) * CGFloat(placement.fraction)
        } else {
            // A saved detached cue can outgrow the margin after editing or
            // reflow. Keep all its text on paper without resizing it on drag.
            requested = maximum
        }
        let x = min(max(requested, minimum), maximum)
        var placed = cue
        placed.frame.origin.x = x
        placed.hitFrame = cue.hitFrame.offsetBy(dx: x - cue.frame.minX, dy: 0)
        return placed
    }

    /// Measures a destination row once. Explicit visual placement deliberately
    /// ignores the legacy beat fallback when choosing the automatic cue lane.
    static func cueTextMovePreviewTemplate(
        chart: Chart,
        sourcePageLayout: LeadSheetPageLayout,
        cueID: UUID,
        targetMeasureID: UUID,
        fraction: Double?,
        horizontalPlacement: CueTextHorizontalPlacement? = nil
    ) -> LeadSheetCueTextMovePreviewTemplate? {
        guard chart.cueTexts.filter({ $0.id == cueID }).count == 1,
              let sourceCue = chart.cueText(id: cueID),
              let systemIndex = sourcePageLayout.systems.firstIndex(where: { system in
                  system.measures.contains { $0.sourceMeasureID == targetMeasureID }
              }) else { return nil }
        let system = sourcePageLayout.systems[systemIndex]
        guard let base = system.annotationBaseLayout,
              let page = sourcePageLayout.pages.first(where: { $0.systemIDs.contains(system.id) }) else { return nil }
        let placement = horizontalPlacement ?? sourceCue.horizontalPlacement
        var projectedChart = chart
        let projected: Bool
        if sourceCue.anchorMeasureID == targetMeasureID, sourceCue.beatFraction == fraction {
            // Preserve an existing unsnapped legacy anchor on vertical moves.
            projected = projectedChart.updateCueText(cueID, verticalOffset: 0)
            if let cueIndex = projectedChart.cueTexts.firstIndex(where: { $0.id == cueID }) {
                projectedChart.cueTexts[cueIndex].horizontalPlacement = placement
            }
        } else {
            projected = projectedChart.moveCueText(cueID, to: targetMeasureID,
                atFraction: fraction, verticalOffset: 0, horizontalPlacement: placement)
        }
        guard projected else { return nil }

        var measures = system.measures
        for index in measures.indices {
            guard let measureID = measures[index].sourceMeasureID,
                  let measure = projectedChart.measure(id: measureID) else { continue }
            let original = measures[index]
            measures[index].cueTextLayouts = cueTextLayouts(for: measure, chart: projectedChart,
                measureFrame: original.frame, chordBandFrame: original.chordBandFrame,
                staffFrame: original.staffFrame, noteLayouts: original.noteLayouts,
                maximumCueWidth: max(1, page.frame.width - 8))
        }
        var endings = base.endingLayouts
        var markers = base.roadmapMarkerLayouts
        _ = resolveAnnotationPlacement(chart: projectedChart, measures: &measures,
            endings: &endings, markers: &markers, fixedLabels: base.fixedLabelFrames,
            appliesManualOffsets: true)
        var baseline = system
        baseline.measures = measures
        // Cue edits cannot move these artifacts. Reuse the already clamped
        // visual geometry that the commit path uses for legacy local fences.
        baseline.endingLayouts = system.endingLayouts
        baseline.roadmapMarkerLayouts = system.roadmapMarkerLayouts
        baseline.annotationBaseLayout?.defaultCueLayouts = measures.flatMap(\.cueTextLayouts)
        guard let measure = measures.first(where: { $0.sourceMeasureID == targetMeasureID }),
              let cue = measure.cueTextLayouts.first(where: { $0.id == cueID }) else { return nil }

        // Neighbor bounds use zero-offset baselines. A cue never changes the
        // staff positions, and another row's existing clearance remains owned.
        let indices = Dictionary(sourcePageLayout.systems.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        let rowIndices = page.systemIDs.compactMap { indices[$0] }
        guard let row = rowIndices.firstIndex(of: systemIndex) else { return nil }
        func restoredSystem(_ index: Int) -> LeadSheetSystemLayout {
            if index == systemIndex { return baseline }
            var restored = sourcePageLayout.systems[index]
            if let defaults = restored.annotationBaseLayout?.defaultCueLayouts {
                let byID = Dictionary(defaults.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for measureIndex in restored.measures.indices {
                    restored.measures[measureIndex].cueTextLayouts = restored.measures[measureIndex].cueTextLayouts.map {
                        byID[$0.id] ?? $0
                    }
                }
            }
            return restored
        }
        let bounds = baseline.spacingContentBounds(for: projectedChart)
        let paperTop = page.includesHeader
            ? max(page.frame.minY + annotationTopEdgeClearance,
                sourcePageLayout.header.handwrittenFrame.maxY + annotationTopEdgeClearance)
            : page.frame.minY + annotationTopEdgeClearance
        let paperBottom = page.frame.maxY - systemBottomInset
        var rowTop = paperTop
        if row > 0 {
            let previous = restoredSystem(rowIndices[row - 1])
            let previousBottom = previous.spacingContentBounds(for: projectedChart).maxY
            let gap = min(interSystemAnnotationClearance, max(0, bounds.minY - previousBottom))
            rowTop = previous.measures.contains { !$0.cueTextLayouts.isEmpty }
                ? (previousBottom + bounds.minY + gap) / 2 : previousBottom + gap
        }
        var rowBottom = paperBottom
        if row + 1 < rowIndices.count {
            let next = restoredSystem(rowIndices[row + 1])
            let nextTop = next.spacingContentBounds(for: projectedChart).minY
            let gap = min(interSystemAnnotationClearance, max(0, nextTop - bounds.maxY))
            rowBottom = next.measures.contains { !$0.cueTextLayouts.isEmpty }
                ? (bounds.maxY + nextTop - gap) / 2 : nextTop - gap
        }
        var automaticChart = projectedChart
        for index in automaticChart.cueTexts.indices {
            automaticChart.cueTexts[index].verticalOffset = 0
            automaticChart.cueTexts[index].manualVerticalOffset = nil
        }
        var automaticPage = sourcePageLayout
        for index in automaticPage.systems.indices {
            if index == systemIndex {
                automaticPage.systems[index] = baseline
            } else {
                // A cross-row projection must not retain a second copy at
                // the cue's former owner while measuring the zero baseline.
                for measureIndex in automaticPage.systems[index].measures.indices {
                    automaticPage.systems[index].measures[measureIndex].cueTextLayouts.removeAll { $0.id == cueID }
                }
            }
        }
        automaticPage = applyingCueOffsets(to: clampingAnnotationsToPaper(in: automaticPage), chart: automaticChart)
        let automaticCues = automaticPage.systems.filter { page.systemIDs.contains($0.id) }
            .flatMap(\.measures).flatMap(\.cueTextLayouts)
        let legacyCue = automaticCues.first { $0.id == cueID } ?? cue
        let otherCueFrames = automaticCues.filter { $0.id != cueID }.map(\.frame)
        return LeadSheetCueTextMovePreviewTemplate(cueLayout: cue, legacyCueLayout: legacyCue, measure: measure,
            system: baseline, paperFrame: page.frame,
            rowTop: rowTop, rowBottom: rowBottom, paperTop: paperTop,
            freePaperTop: page.frame.minY + annotationTopEdgeClearance, paperBottom: paperBottom,
            otherCueFrames: otherCueFrames, obstacles: cueMovementObstacles(in: baseline, chart: projectedChart))
    }

    /// Projects continuous movement using frozen row geometry. No text is
    /// measured and no page or measure is repacked when a template is supplied.
    static func cueTextMovePreview(
        chart: Chart,
        sourcePageLayout: LeadSheetPageLayout,
        cueID: UUID,
        targetMeasureID: UUID,
        fraction: Double?,
        verticalOffset: Double,
        horizontalPlacement: CueTextHorizontalPlacement? = nil,
        template: LeadSheetCueTextMovePreviewTemplate? = nil,
        usesFreeVerticalPlacement: Bool = false
    ) -> LeadSheetCueTextLayout? {
        guard var model = chart.cueText(id: cueID),
              let frozen = template ?? cueTextMovePreviewTemplate(chart: chart,
                sourcePageLayout: sourcePageLayout, cueID: cueID,
                targetMeasureID: targetMeasureID, fraction: fraction,
                horizontalPlacement: horizontalPlacement),
              frozen.cueLayout.id == cueID, frozen.measure.sourceMeasureID == targetMeasureID else { return nil }
        model.horizontalPlacement = horizontalPlacement ?? model.horizontalPlacement
        let freePlacement = usesFreeVerticalPlacement || model.manualVerticalOffset != nil
        let sourceCue = freePlacement ? frozen.cueLayout : (frozen.legacyCueLayout ?? frozen.cueLayout)
        var cue = horizontallyPlacedCue(sourceCue, model: model, measure: frozen.measure,
            system: frozen.system, paperFrame: frozen.paperFrame)
        let offset = freePlacement
            ? CGFloat(verticalOffset.isFinite ? verticalOffset : 0)
            : CGFloat(CueText.clampedVerticalOffset(verticalOffset))
        let y = freePlacement
            ? paperClampedCueY(for: cue.frame, offset: offset,
                paperTop: frozen.freePaperTop, paperBottom: frozen.paperBottom)
            : constrainedCueY(for: cue.frame, offset: offset,
                rowTop: frozen.rowTop, rowBottom: frozen.rowBottom,
                paperTop: frozen.paperTop, paperBottom: frozen.paperBottom,
                otherCues: frozen.otherCueFrames, obstacles: frozen.obstacles)
        let dy = y - cue.frame.minY
        cue.frame = cue.frame.offsetBy(dx: 0, dy: dy)
        cue.hitFrame = cue.hitFrame.offsetBy(dx: 0, dy: dy)
        cue.verticalOffset = offset
        cue.verticalOffsetFromDefault = y - frozen.cueLayout.frame.minY
        return cue
    }

    /// Cue geometry is visual-only after musical planning. Explicit manual Y
    /// moves inside the paper body; older offsets retain local-clearance rules.
    /// Neither path changes staff geometry or page ownership.
    private static func applyingCueOffsets(
        to layout: LeadSheetPageLayout,
        chart: Chart
    ) -> LeadSheetPageLayout {
        let offsets = Dictionary(chart.cueTexts.filter { $0.verticalOffset != 0 }
            .map { ($0.id, $0.verticalOffset) }, uniquingKeysWith: { first, _ in first })
        let freeOffsets = Dictionary(chart.cueTexts.compactMap { cue -> (UUID, Double)? in
            guard let offset = cue.manualVerticalOffset else { return nil }
            return (cue.id, offset.isFinite ? offset : 0)
        }, uniquingKeysWith: { first, _ in first })
        let horizontal = Dictionary(chart.cueTexts.filter { $0.horizontalPlacement != nil }
            .map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Even an unmoved cue can outgrow its original lane after a multiline
        // or font edit. Keep its visible box on its existing paper, not by
        // increasing the row height or repaginating the musical content.
        guard !chart.cueTexts.isEmpty else { return layout }
        var result = layout
        let systemIndices = Dictionary(layout.systems.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        var baselineCache: [Int: LeadSheetSystemLayout] = [:]
        var boundsCache: [Int: CGRect] = [:]
        func baselineSystem(at index: Int) -> LeadSheetSystemLayout {
            if let cached = baselineCache[index] { return cached }
            var system = layout.systems[index]
            if let defaults = system.annotationBaseLayout?.defaultCueLayouts {
                let byID = Dictionary(defaults.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for measureIndex in system.measures.indices {
                    system.measures[measureIndex].cueTextLayouts = system.measures[measureIndex].cueTextLayouts.map {
                        byID[$0.id] ?? $0
                    }
                }
            }
            baselineCache[index] = system
            return system
        }
        func baselineBounds(at index: Int) -> CGRect {
            if let cached = boundsCache[index] { return cached }
            let bounds = baselineSystem(at: index).spacingContentBounds(for: chart)
            boundsCache[index] = bounds
            return bounds
        }

        for page in layout.pages {
            let indices = page.systemIDs.compactMap { systemIndices[$0] }
            let paperTop = page.includesHeader
                ? max(page.frame.minY + annotationTopEdgeClearance, layout.header.handwrittenFrame.maxY + annotationTopEdgeClearance)
                : page.frame.minY + annotationTopEdgeClearance
            let paperBottom = page.frame.maxY - systemBottomInset
            // Freeze the displayed zero-offset cue baseline before applying
            // any authored Y. Legacy nudges are relative to what is visible,
            // while explicit manual offsets retain their original raw origin.
            var automaticCues: [UUID: LeadSheetCueTextLayout] = [:]
            var automaticFrames: [CGRect] = []
            for index in indices {
                let baseline = baselineSystem(at: index)
                let defaultForms = baseline.roadmapMarkerLayouts.filter {
                    (chart.roadmapObject(id: $0.roadmapObjectID)?.resolvedVerticalOffset ?? 0) == 0
                }.map(LeadSheetRoadmapMarkerLabelGeometry.labelFrame)
                let fixed = defaultForms + baseline.endingLayouts.map(\.occupiedFrame)
                    + [baseline.sectionTextFrame, baseline.roadmapTextFrame].compactMap { $0 }
                for measure in baseline.measures {
                    for originalCue in measure.cueTextLayouts {
                        let cue = horizontal[originalCue.id].map {
                            horizontallyPlacedCue(originalCue, model: $0, measure: measure,
                                system: baseline, paperFrame: page.frame)
                        } ?? originalCue
                        let y = paperClampedAutomaticCueY(for: cue.frame,
                            paperTop: page.frame.minY + annotationTopEdgeClearance,
                            paperBottom: paperBottom, obstacles: fixed + automaticFrames)
                        var automatic = cue
                        automatic.frame = cue.frame.offsetBy(dx: 0, dy: y - cue.frame.minY)
                        automatic.hitFrame = cue.hitFrame.offsetBy(dx: 0, dy: y - cue.frame.minY)
                        automaticCues[cue.id] = automatic
                        automaticFrames.append(automatic.frame)
                    }
                }
            }
            for (row, index) in indices.enumerated() {
                let original = layout.systems[index]
                guard original.measures.contains(where: { !$0.cueTextLayouts.isEmpty }) else { continue }
                let baseline = baselineSystem(at: index)
                let bounds = baselineBounds(at: index)
                // Split shared whitespace when both rows contain cues.
                // Otherwise the current row can use all existing clearance.
                var rowTop = paperTop
                if row > 0 {
                    let previous = indices[row - 1]
                    let previousBottom = baselineBounds(at: previous).maxY
                    let gap = min(interSystemAnnotationClearance, max(0, bounds.minY - previousBottom))
                    rowTop = layout.systems[previous].measures.contains { !$0.cueTextLayouts.isEmpty }
                        ? (previousBottom + bounds.minY + gap) / 2 : previousBottom + gap
                }
                var rowBottom = paperBottom
                if row + 1 < indices.count {
                    let next = indices[row + 1]
                    let nextTop = baselineBounds(at: next).minY
                    let gap = min(interSystemAnnotationClearance, max(0, nextTop - bounds.maxY))
                    rowBottom = layout.systems[next].measures.contains { !$0.cueTextLayouts.isEmpty }
                        ? (bounds.maxY + nextTop - gap) / 2 : nextTop - gap
                }
                let cues = baseline.measures.flatMap { measure in
                    measure.cueTextLayouts.map { cue in
                        guard let model = horizontal[cue.id] else { return cue }
                        return horizontallyPlacedCue(cue, model: model, measure: measure,
                            system: baseline, paperFrame: page.frame)
                    }
                }
                guard !cues.isEmpty else { continue }
                let obstacles = cueMovementObstacles(in: baseline, chart: chart)
                for measureIndex in baseline.measures.indices {
                    for cueIndex in baseline.measures[measureIndex].cueTextLayouts.indices {
                        let originalCue = baseline.measures[measureIndex].cueTextLayouts[cueIndex]
                        let cue = cues.first { $0.id == originalCue.id } ?? originalCue
                        let manualOffset = freeOffsets[cue.id]
                        let authoredOffset = manualOffset ?? offsets[cue.id] ?? 0
                        var placed = cue
                        placed.verticalOffset = CGFloat(authoredOffset)
                        let y: CGFloat
                        if manualOffset != nil {
                            y = paperClampedCueY(for: cue.frame, offset: CGFloat(authoredOffset),
                                paperTop: page.frame.minY + annotationTopEdgeClearance, paperBottom: paperBottom)
                        } else {
                            let automatic = automaticCues[cue.id] ?? cue
                            if authoredOffset == 0 {
                                y = automatic.frame.minY
                            } else {
                                y = constrainedCueY(for: automatic.frame, offset: CGFloat(authoredOffset),
                                    rowTop: rowTop, rowBottom: rowBottom,
                                    paperTop: paperTop, paperBottom: paperBottom,
                                    otherCues: automaticCues.values.filter { $0.id != cue.id }.map(\.frame),
                                    obstacles: obstacles)
                            }
                        }
                        let dy = y - cue.frame.minY
                        placed.frame = cue.frame.offsetBy(dx: 0, dy: dy)
                        placed.hitFrame = cue.hitFrame.offsetBy(dx: 0, dy: dy)
                        placed.verticalOffsetFromDefault = dy
                        result.systems[index].measures[measureIndex].cueTextLayouts[cueIndex] = placed
                    }
                }
            }
        }
        return result
    }

    /// Annotation artifacts share their measure's paper. Their visual bounds
    /// may move through existing whitespace, never moving staffs or pages.
    private static func clampingAnnotationsToPaper(in layout: LeadSheetPageLayout) -> LeadSheetPageLayout {
        var result = layout
        let indices = Dictionary(layout.systems.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        for page in layout.pages {
            for systemID in page.systemIDs {
                guard let index = indices[systemID] else { continue }
                for endingIndex in result.systems[index].endingLayouts.indices {
                    var ending = result.systems[index].endingLayouts[endingIndex]
                    let occupied = ending.occupiedFrame
                    let y = paperClampedCueY(for: occupied, offset: 0,
                        paperTop: page.frame.minY + annotationTopEdgeClearance,
                        paperBottom: page.frame.maxY - systemBottomInset)
                    let dy = y - occupied.minY
                    ending.frame = ending.frame.offsetBy(dx: 0, dy: dy)
                    if !ending.labelFrame.isEmpty { ending.labelFrame = ending.labelFrame.offsetBy(dx: 0, dy: dy) }
                    ending.verticalOffsetFromDefault += dy
                    result.systems[index].endingLayouts[endingIndex] = ending
                }
                for markerIndex in result.systems[index].roadmapMarkerLayouts.indices {
                    var marker = result.systems[index].roadmapMarkerLayouts[markerIndex]
                    let occupied = LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: marker)
                    let y = paperClampedCueY(for: occupied, offset: 0,
                        paperTop: page.frame.minY + annotationTopEdgeClearance,
                        paperBottom: page.frame.maxY - systemBottomInset)
                    let dy = y - occupied.minY
                    marker.frame = marker.frame.offsetBy(dx: 0, dy: dy)
                    marker.movementFrame = marker.movementFrame.offsetBy(dx: 0, dy: dy)
                    marker.verticalOffsetFromDefault += dy
                    result.systems[index].roadmapMarkerLayouts[markerIndex] = marker
                }
            }
        }
        return result
    }

    private static func cueMovementObstacles(in system: LeadSheetSystemLayout, chart: Chart) -> [CGRect] {
        var frames: [CGRect] = []
        let drawsStaff = chart.layoutStyle != .simpleChordSheet
        for measure in system.measures {
            frames.append(contentsOf: measure.chordLayouts.map(\.naturalFrame))
            frames.append(contentsOf: measure.noteLayouts.map { $0.paintedBounds(for: chart) })
            frames.append(contentsOf: measure.repeatMarkerLayouts.map(\.occupiedFrame))
            if let meter = measure.meterChangeFrame { frames.append(meter) }
            if drawsStaff { frames.append(measure.staffFrame) }
        }
        frames += [system.clefFrame, system.timeSignatureFrame, system.sectionTextFrame,
            system.roadmapTextFrame, system.keyTextFrame].compactMap { $0 }
        frames += system.keySignatureLayouts.map(\.frame)
        frames += system.endingLayouts.map(\.occupiedFrame)
        frames += system.roadmapMarkerLayouts.map(LeadSheetRoadmapMarkerLabelGeometry.labelFrame)
        return frames
    }

    private static func paperClampedCueY(
        for frame: CGRect, offset: CGFloat, paperTop: CGFloat, paperBottom: CGFloat
    ) -> CGFloat {
        let maximum = max(paperTop, paperBottom - frame.height)
        return min(max(frame.minY + offset, paperTop), maximum)
    }

    private static func paperClampedAutomaticCueY(
        for frame: CGRect, paperTop: CGFloat, paperBottom: CGFloat, obstacles: [CGRect]
    ) -> CGFloat {
        let preferred = paperClampedCueY(for: frame, offset: 0, paperTop: paperTop, paperBottom: paperBottom)
        let maximum = max(paperTop, paperBottom - frame.height)
        let clearance: CGFloat = 3
        let column = obstacles.filter { $0.minX < frame.maxX && frame.minX < $0.maxX }
        let candidates = [preferred, paperTop, maximum] + column.flatMap {
            [$0.minY - frame.height - clearance, $0.maxY + clearance]
        }
        for y in candidates.filter({ $0 >= paperTop && $0 <= maximum }).sorted(by: {
            abs($0 - preferred) == abs($1 - preferred) ? $0 < $1 : abs($0 - preferred) < abs($1 - preferred)
        }) {
            let candidate = CGRect(x: frame.minX, y: y, width: frame.width, height: frame.height)
            if !column.contains(where: { $0.insetBy(dx: 0, dy: -clearance).intersects(candidate) }) { return y }
        }
        // Space can be exhausted by deliberately crowded annotations. Keep the
        // text on paper without creating a system gap or overriding a manual Y.
        return preferred
    }

    private static func constrainedCueY(
        for frame: CGRect, offset: CGFloat,
        rowTop: CGFloat, rowBottom: CGFloat, paperTop: CGFloat, paperBottom: CGFloat,
        otherCues: [CGRect], obstacles: [CGRect]
    ) -> CGFloat {
        let clearance: CGFloat = 3
        var minimum = min(frame.minY, max(paperTop, rowTop))
        var maximum = max(frame.minY, min(paperBottom, rowBottom) - frame.height)
        // Split shared whitespace between overlapping cue columns as well as
        // between systems. Moving one cue cannot displace an unrelated cue.
        for other in otherCues where other.minX < frame.maxX && frame.minX < other.maxX {
            if other.maxY <= frame.minY {
                let preservedGap = min(clearance, frame.minY - other.maxY)
                minimum = max(minimum, (other.maxY + frame.minY) / 2 + preservedGap / 2)
            } else if frame.maxY <= other.minY {
                let preservedGap = min(clearance, other.minY - frame.maxY)
                maximum = min(maximum, (frame.maxY + other.minY) / 2 - preservedGap / 2 - frame.height)
            }
        }
        for obstacle in obstacles where obstacle.minX < frame.maxX && frame.minX < obstacle.maxX {
            if obstacle.maxY <= frame.minY {
                let gap = min(clearance, frame.minY - obstacle.maxY)
                minimum = max(minimum, obstacle.maxY + gap)
            } else if frame.maxY <= obstacle.minY {
                let gap = min(clearance, obstacle.minY - frame.maxY)
                maximum = min(maximum, obstacle.minY - frame.height - gap)
            } else {
                let overlap = min(frame.maxY, obstacle.maxY) - max(frame.minY, obstacle.minY)
                // Some automatic positions already share space with the
                // notation. A vertical move can clear the existing overlap
                // without jumping through the obstacle or increasing it.
                guard overlap < min(frame.height, obstacle.height) - 0.001 else { continue }
                if frame.midY < obstacle.midY {
                    maximum = min(maximum, frame.minY)
                } else {
                    minimum = max(minimum, frame.minY)
                }
            }
        }
        guard minimum <= maximum else { return frame.minY }
        return min(max(frame.minY + offset, minimum), maximum)
    }

    /// Predecessors are defined by the saved chart's flattened measure order,
    /// not by the rows or pages that engraving later packs them into.
    struct MeterChangeContext {
        private let defaultMeter: Meter
        private var previousMetersByID: [UUID: Meter] = [:]

        init<Measures: Sequence>(measures: Measures, defaultMeter: Meter) where Measures.Element == Measure {
            self.defaultMeter = defaultMeter
            var seenIDs = Set<UUID>()
            var previousMeter: Meter?
            for measure in measures {
                // Legacy lookup used firstIndex, including when duplicate IDs
                // appear in an imported chart. Do not replace its predecessor
                // with a later duplicate or give the first measure one.
                if seenIDs.insert(measure.id).inserted, let previousMeter {
                    previousMetersByID[measure.id] = previousMeter
                }
                previousMeter = measure.meterOverride ?? defaultMeter
            }
        }

        func change(for measure: Measure?) -> Meter? {
            guard let measure, let previousMeter = previousMetersByID[measure.id] else {
                return nil
            }
            let currentMeter = measure.meterOverride ?? defaultMeter
            return previousMeter == currentMeter ? nil : currentMeter
        }
    }

    private static let minimumResponsivePageWidth: CGFloat = 720
    private static let minimumResponsivePageHeight: CGFloat = 1_100
    private static let paperTopMargin: CGFloat = 30
    private static let paperBottomMargin: CGFloat = 30
    private static let paperPageGap: CGFloat = 28
    private static let headerToFirstSystemSpacing: CGFloat = 24
    private static let headerInkOutset: CGFloat = 4
    private static let continuationPageFirstSystemTopInset: CGFloat = 44
    private static let systemBottomInset: CGFloat = 54
    private static let annotationTopEdgeClearance: CGFloat = 4
    private static let interSystemAnnotationClearance: CGFloat = 8
    private static let mediumOpenMeasureWidth: CGFloat = 252
    private static let preferredCommittedMeasureWidth: CGFloat = 140
    private static let systemTrailingPadding: CGFloat = 6
    private static let minimumPaperWidth: CGFloat = 640
    private static let rhythmSectionChordRenderOffset: CGFloat = 16 / 3
    private static let rhythmSectionChordLeadingInset: CGFloat = 16
    private static let rhythmSectionChordMinimumFrameGap: CGFloat = 10
    private static let rhythmSectionChordVisibleFrameHeight: CGFloat = 32
    private static let simpleChordMinimumFrameGap: CGFloat = 16
    private static let simpleChordMeasureContentPadding: CGFloat = 24
    private static let simpleChordLaneEdgeInset: CGFloat = 1

    private struct VisualPolicy {
        let chart: Chart
        let systemSpacingResolution: SystemSpacingResolution

        init(chart: Chart, systemSpacingResolution: SystemSpacingResolution = .current) {
            self.chart = chart
            self.systemSpacingResolution = systemSpacingResolution
        }

        var layoutStyle: ChartLayoutStyle {
            chart.layoutStyle
        }

        var metrics: LeadSheetEngravingMetrics {
            var metrics = chart.engravingPreset.layoutMetrics
            metrics.originalSystemHeight = metrics.systemHeight
            if systemSpacingResolution == .current {
                let custom = chart.resolvedSystemSpacingScale
                let scale = CGFloat(custom)
                // Keep chord typography and horizontal packing unchanged. The
                // vertical bands have independent floors for fixed-size text,
                // clefs and meters rather than clipping them at a raw scale.
                if layoutStyle == .simpleChordSheet {
                    metrics.customSimpleChordGridHeight = max(
                        customSimpleChordMinimumGridHeight, metrics.simpleChordGridHeight * scale
                    )
                    let progress = CGFloat((custom - ChartCustomSystemSpacing.scaleRange.lowerBound)
                        / (1 - ChartCustomSystemSpacing.scaleRange.lowerBound))
                    metrics.simpleChordTopInset = custom < 1 ? 12 + 12 * progress : 24 * scale
                }
                metrics.chordBandHeight = max(36, metrics.chordBandHeight * scale)
                metrics.staffLineSpacing = max(6, metrics.staffLineSpacing * scale)
                let minimumCustomHeight: CGFloat
                if layoutStyle == .simpleChordSheet {
                    minimumCustomHeight = max(86,
                        metrics.simpleChordTopInset + metrics.simpleChordGridHeight + 6)
                } else {
                    let staffTopOffset: CGFloat = layoutStyle == .rhythmSectionSheet ? 6 : 2
                    minimumCustomHeight = max(86, ceil(
                        metrics.chordBandHeight + staffTopOffset + metrics.staffLineSpacing * 4 + 14
                    ))
                }
                metrics.systemHeight = max(minimumCustomHeight, metrics.systemHeight * scale)
                if custom < 1 {
                    // Spend whitespace before reducing the fixed-size content
                    // bands. The compact endpoint reaches its actual 6pt gap.
                    let progress = CGFloat((custom - ChartCustomSystemSpacing.scaleRange.lowerBound)
                        / (1 - ChartCustomSystemSpacing.scaleRange.lowerBound))
                    metrics.systemSpacing = 6 + (metrics.systemSpacing - 6) * progress
                } else {
                    metrics.systemSpacing *= scale
                }
                return metrics
            }
            let minimumSystemHeight: CGFloat
            if layoutStyle == .simpleChordSheet {
                minimumSystemHeight = 30 + metrics.simpleChordGridHeight
            } else {
                let staffTopOffset: CGFloat = layoutStyle == .rhythmSectionSheet ? 6 : 2
                minimumSystemHeight = ceil(
                    metrics.chordBandHeight + staffTopOffset + metrics.staffLineSpacing * 4 + 14
                )
            }
            switch chart.staffSystemDensity {
            case .standard:
                break
            case .close:
                metrics.systemHeight = max(minimumSystemHeight, metrics.systemHeight - 12)
                metrics.systemSpacing = 12
            case .dense:
                metrics.systemHeight = minimumSystemHeight
                metrics.systemSpacing = 8
            }

            return metrics
        }

        private var customSimpleChordMinimumGridHeight: CGFloat {
            #if canImport(UIKit)
            let typography = ChartTypographyResolver(chart: chart)
            func lineHeight(at size: CGFloat) -> CGFloat {
                let fallback = UIFont(name: "AvenirNextCondensed-Regular", size: size)
                    ?? UIFont.systemFont(ofSize: size)
                return typography.chordTextUIFont(size: size, fallback: fallback).lineHeight
            }
            let primarySize = ChartTypographyResolver.simpleChordPrimaryFontSize
            let rootHeight = lineHeight(at: primarySize)
            let suffixHeight = lineHeight(at: ChartTypographyResolver.simpleChordSuffixFontSize(primarySize: primarySize))
            let bassHeight = lineHeight(at: ChartTypographyResolver.simpleChordSlashBassFontSize(primarySize: primarySize))
            // Match the renderer's fixed-font baseline extents, independent of
            // the current chord contents, annotation positions or row packing.
            let naturalHeight = max(rootHeight, rootHeight * 0.16 + suffixHeight,
                max(0, rootHeight - bassHeight * 0.96) + bassHeight)
            return naturalHeight.isFinite ? max(68, ceil(naturalHeight + 1)) : 68
            #else
            return 68
            #endif
        }

        var headerTitleHorizontalBleed: CGFloat { 34 }
        var headerTitleTopInset: CGFloat { 6 }
        var headerTitleHeight: CGFloat { 54 }
        var headerMetadataTopSpacing: CGFloat { 6 }
        var headerMetadataHeight: CGFloat { 20 }
        var simpleLeadingMeterGutterWidth: CGFloat { 58 }
        var rhythmFirstSystemSignatureWidth: CGFloat { max(metrics.firstSystemSignatureWidth, 66) }
        var rhythmContinuationSignatureWidth: CGFloat { 40 }
        var simpleTitleFrameHeight: CGFloat { 36 }
        var simpleMetadataHeight: CGFloat { 24 }

        func leadingClefFrame(in frame: CGRect, staffFrame: CGRect) -> CGRect {
            guard layoutStyle == .rhythmSectionSheet else {
                return CGRect(x: frame.minX, y: staffFrame.minY - 10, width: 26, height: 54)
            }

            return CGRect(
                x: frame.minX + 8,
                y: staffFrame.midY - 29,
                width: 24,
                height: 54
            )
        }

        func leadingTimeSignatureFrame(
            in frame: CGRect,
            staffFrame: CGRect,
            x: CGFloat
        ) -> CGRect {
            guard layoutStyle == .rhythmSectionSheet else {
                return CGRect(x: x, y: staffFrame.minY - 11, width: 24, height: 56)
            }

            return CGRect(
                x: x,
                y: staffFrame.midY - 28,
                width: 24,
                height: 56
            )
        }

        func headerTitleFrame(in frame: CGRect) -> CGRect {
            guard layoutStyle == .simpleChordSheet else {
                return CGRect(
                    x: frame.minX - headerTitleHorizontalBleed,
                    y: frame.minY + headerTitleTopInset,
                    width: frame.width + headerTitleHorizontalBleed * 2,
                    height: headerTitleHeight
                )
            }

            return CGRect(
                x: frame.minX - headerTitleHorizontalBleed,
                y: frame.minY + 12,
                width: frame.width + headerTitleHorizontalBleed * 2,
                height: simpleTitleFrameHeight
            )
        }

        func headerMetadataFrameY(after titleFrame: CGRect) -> CGFloat {
            if layoutStyle == .simpleChordSheet {
                return titleFrame.maxY - 2
            }

            return titleFrame.maxY + headerMetadataTopSpacing
        }

        var resolvedHeaderMetadataHeight: CGFloat {
            layoutStyle == .simpleChordSheet ? simpleMetadataHeight : headerMetadataHeight
        }

        var showsHeaderMeter: Bool {
            layoutStyle == .leadSheet
        }

        func simpleInitialTimeSignatureFrame(
            in systemFrame: CGRect,
            staffFrame: CGRect,
            leadingSignatureWidth: CGFloat
        ) -> CGRect {
            CGRect(
                x: systemFrame.minX + 3,
                y: staffFrame.midY - 28,
                width: max(24, leadingSignatureWidth - 10),
                height: 56
            )
        }

        func inlineMeterChangeFrame(
            in measureFrame: CGRect,
            staffFrame: CGRect
        ) -> CGRect {
            let isSimpleChordSheet = layoutStyle == .simpleChordSheet
            return CGRect(
                x: measureFrame.minX + (isSimpleChordSheet ? 8 : 6),
                y: isSimpleChordSheet ? staffFrame.midY - 27 : staffFrame.minY - 12,
                width: isSimpleChordSheet ? 24 : 24,
                height: 54
            )
        }
    }

    static let pageInkWritingInset: CGFloat = 10

    static func resolvedCanvasWidth(forViewportWidth viewportWidth: CGFloat) -> CGFloat {
        guard viewportWidth.isFinite else { return minimumResponsivePageWidth }
        return max(minimumResponsivePageWidth, viewportWidth)
    }

    /// Recover the logical paper width used when Free Ink was authored. The
    /// viewport may change width; the document and its handwriting must not.
    static func canvasWidth(
        forPageWritingWidth writingWidth: CGFloat,
        layoutStyle: ChartLayoutStyle
    ) -> CGFloat? {
        guard writingWidth > 0, writingWidth.isFinite else { return nil }
        let paperWidth = writingWidth + pageInkWritingInset * 2
        let canvasWidth = layoutStyle == .leadSheet
            ? paperWidth + 140
            : paperWidth + paperHorizontalInset(for: paperWidth) * 2
        guard canvasWidth.isFinite else { return nil }
        return max(minimumResponsivePageWidth, canvasWidth)
    }

    private static func paperHorizontalInset(for _: CGFloat) -> CGFloat {
        24
    }

    private static func paperWidth(for chart: Chart, resolvedPageWidth: CGFloat) -> CGFloat {
        // Old archives can describe paper outside today's responsive minimum
        // or lead-sheet cap. At their canonical document width, retain that
        // original paper rather than clipping or silently enlarging its ink.
        if let source = LeadSheetFreeInkDocumentLayoutPolicy.savedPageCoordinateSpace(for: chart),
           let canonicalWidth = canvasWidth(
               forPageWritingWidth: CGFloat(source.width), layoutStyle: chart.layoutStyle),
           abs(canonicalWidth - resolvedPageWidth) < 0.001 {
            return CGFloat(source.width) + pageInkWritingInset * 2
        }
        guard chart.layoutStyle != .leadSheet else {
            return min(860, max(minimumPaperWidth, resolvedPageWidth - 140))
        }

        let inset = paperHorizontalInset(for: resolvedPageWidth)
        return max(minimumPaperWidth, resolvedPageWidth - inset * 2)
    }

    static func pageLayout(
        for chart: Chart,
        pageSize: CGSize,
        includesChordInkContinuationLanes: Bool = false,
        systemSpacingResolution: SystemSpacingResolution = .current
    ) -> LeadSheetPageLayout {
        let meterContext = MeterChangeContext(
            measures: chart.systems.lazy.flatMap(\.measures),
            defaultMeter: chart.defaultMeter
        )
        let visualPolicy = VisualPolicy(chart: chart, systemSpacingResolution: systemSpacingResolution)
        let resolvedPageSize = CGSize(
            width: max(pageSize.width, minimumResponsivePageWidth),
            height: max(pageSize.height, minimumResponsivePageHeight)
        )
        // Paper is a fixed logical page. The editor canvas can grow to contain
        // more pages, but a tall viewport must never turn one paper page into an
        // indefinitely long sheet.
        let logicalPageHeight = minimumResponsivePageHeight
        let paperWidth = paperWidth(for: chart, resolvedPageWidth: resolvedPageSize.width)
        let horizontalInset = max(0, (resolvedPageSize.width - paperWidth) / 2)
        let paperX = horizontalInset
        let minimumPaperHeight = max(1, logicalPageHeight - paperTopMargin - paperBottomMargin)
        let prototypePaperFrame = CGRect(
            x: paperX,
            y: paperTopMargin,
            width: paperWidth,
            height: minimumPaperHeight
        )
        let prototypeHeaderFrame = headerFrame(in: prototypePaperFrame)
        let firstPageSystemTopOffset = prototypeHeaderFrame.maxY + headerToFirstSystemSpacing - prototypePaperFrame.minY
        let plans = systemPlans(
            for: chart,
            paperFrame: prototypePaperFrame,
            firstSystemTop: prototypeHeaderFrame.maxY + headerToFirstSystemSpacing,
            includesChordInkContinuationLanes: includesChordInkContinuationLanes,
            visualPolicy: visualPolicy,
            meterContext: meterContext
        )
        let metrics = visualPolicy.metrics
        var planPages = pagedSystemPlans(
            plans,
            chart: chart,
            paperHeight: minimumPaperHeight,
            firstPageSystemTopOffset: firstPageSystemTopOffset,
            metrics: metrics
        )
        let retainedPaperCount = retainedInkPaperCount(for: chart,
            paperWidth: paperWidth, paperHeight: minimumPaperHeight)
        while planPages.count < retainedPaperCount {
            // A deleted final measure must not move a floating mark or its
            // recoverable handwriting onto an earlier sheet of paper.
            planPages.append([])
        }
        var paperPages = [LeadSheetPaperPageLayout]()
        var systemFrames = [LeadSheetSystemLayout]()
        var nextPaperY = paperTopMargin
        var header: LeadSheetHeaderLayout?

        for (pageIndex, pagePlans) in planPages.enumerated() {
            let paperFrame = CGRect(
                x: paperX,
                y: nextPaperY,
                width: paperWidth,
                height: minimumPaperHeight
            )
            let firstSystemTop: CGFloat
            if pageIndex == 0 {
                let resolvedHeaderFrame = headerFrame(in: paperFrame)
                header = headerLayout(for: chart, in: resolvedHeaderFrame, visualPolicy: visualPolicy)
                firstSystemTop = resolvedHeaderFrame.maxY + headerToFirstSystemSpacing
            } else {
                firstSystemTop = paperFrame.minY + continuationPageFirstSystemTopInset
            }
            let pageSystems = systemLayouts(
                for: pagePlans,
                chart: chart,
                paperFrame: paperFrame,
                firstSystemTop: firstSystemTop,
                startingSystemIndex: systemFrames.count,
                visualPolicy: visualPolicy,
                meterContext: meterContext
            )
            systemFrames.append(contentsOf: pageSystems)
            paperPages.append(
                LeadSheetPaperPageLayout(
                    index: pageIndex,
                    frame: paperFrame,
                    systemIDs: pageSystems.map(\.id),
                    includesHeader: pageIndex == 0
                )
            )
            nextPaperY = paperFrame.maxY + paperPageGap
        }

        let firstPaperFrame = paperPages.first?.frame ?? prototypePaperFrame
        let pageBounds = CGRect(
            origin: .zero,
            size: CGSize(
                width: resolvedPageSize.width,
                height: max(
                    resolvedPageSize.height,
                    (paperPages.last?.frame.maxY ?? firstPaperFrame.maxY) + paperBottomMargin
                )
            )
        )

        let layout = LeadSheetPageLayout(
            pageBounds: pageBounds,
            paperFrame: firstPaperFrame,
            pages: paperPages,
            header: header ?? headerLayout(
                for: chart,
                in: headerFrame(in: firstPaperFrame),
                visualPolicy: visualPolicy
            ),
            systems: systemFrames,
            engravingPreset: chart.engravingPreset
        )
        let resolvedLayout = applyingCueOffsets(to: clampingAnnotationsToPaper(in: layout), chart: chart)
        return LeadSheetMeasureNumberLayoutPolicy.preparing(resolvedLayout, chart: chart)
    }

    static func estimatedCanvasHeight(
        for chart: Chart,
        pageSize: CGSize,
        systemSpacingResolution: SystemSpacingResolution = .current
    ) -> CGFloat {
        let meterContext = MeterChangeContext(
            measures: chart.systems.lazy.flatMap(\.measures),
            defaultMeter: chart.defaultMeter
        )
        let visualPolicy = VisualPolicy(chart: chart, systemSpacingResolution: systemSpacingResolution)
        let resolvedPageSize = CGSize(
            width: max(pageSize.width, minimumResponsivePageWidth),
            height: max(pageSize.height, minimumResponsivePageHeight)
        )
        let logicalPageHeight = minimumResponsivePageHeight
        let paperWidth = paperWidth(for: chart, resolvedPageWidth: resolvedPageSize.width)
        let paperFrame = CGRect(
            x: 0,
            y: paperTopMargin,
            width: paperWidth,
            height: max(1, logicalPageHeight - paperTopMargin - paperBottomMargin)
        )
        let resolvedHeaderFrame = headerFrame(in: paperFrame)
        let plans = systemPlans(
            for: chart,
            paperFrame: paperFrame,
            firstSystemTop: resolvedHeaderFrame.maxY + headerToFirstSystemSpacing,
            includesChordInkContinuationLanes: false,
            visualPolicy: visualPolicy,
            meterContext: meterContext
        )
        let metrics = visualPolicy.metrics
        let minimumPaperHeight = max(1, logicalPageHeight - paperTopMargin - paperBottomMargin)
        let planPages = pagedSystemPlans(
            plans,
            chart: chart,
            paperHeight: minimumPaperHeight,
            firstPageSystemTopOffset: resolvedHeaderFrame.maxY + headerToFirstSystemSpacing - paperFrame.minY,
            metrics: metrics
        )
        let paperCount = max(planPages.count, retainedInkPaperCount(for: chart,
            paperWidth: paperWidth, paperHeight: minimumPaperHeight))
        let pageHeights = Array(repeating: minimumPaperHeight, count: paperCount)
        let totalPaperHeight = pageHeights.reduce(0, +)
        let gapHeight = CGFloat(max(0, pageHeights.count - 1)) * paperPageGap
        return max(
            resolvedPageSize.height,
            paperTopMargin + totalPaperHeight + gapHeight + paperBottomMargin
        )
    }

    private static func retainedInkPaperCount(
        for chart: Chart, paperWidth: CGFloat, paperHeight: CGFloat
    ) -> Int {
        guard chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet else { return 1 }
        // Reject unbounded imported page indices before allocating paper.
        let maximumRetainedPaperCount = 1_024
        var count = 1
        let paperInkBounds: CGRect?
        if chart.layoutStyle == .simpleChordSheet {
            paperInkBounds = LeadSheetFreeInkDocumentLayoutPolicy.savedPageInkBounds(for: chart)
        } else {
            #if canImport(UIKit)
            // Staff-owned ink still follows its measures. Only connected raw
            // groups already classified as unowned tail paper retain a page.
            paperInkBounds = LeadSheetPersistentInkCoordinateSpacePolicy.unownedTailPaperInkBounds(
                from: chart.pageHandwrittenNotationData,
                sourceCoordinateSpace: chart.pageHandwrittenNotationCoordinateSpace)
            #else
            paperInkBounds = nil
            #endif
        }
        if let bounds = paperInkBounds,
           !bounds.isEmpty, bounds.maxY.isFinite {
            // Scope dimensions describe capacity, not occupied paper. Only
            // actual restored/raw handwriting can keep a trailing page alive.
            let lastPaper = floor(max(0, bounds.maxY + pageInkWritingInset) / (paperHeight + paperPageGap))
            if lastPaper >= 0, lastPaper < CGFloat(maximumRetainedPaperCount) {
                count = max(count, Int(lastPaper) + 1)
            }
        }
        for mark in chart.freeInkArticulations {
            for point in [mark.pagePoint, mark.sourcePagePoint].compactMap({ $0 }) {
                guard point.pageIndex >= 0, point.pageIndex < maximumRetainedPaperCount,
                      point.x.isFinite, point.y.isFinite,
                      point.x >= 0, point.x <= Double(paperWidth),
                      point.y >= 0, point.y <= Double(paperHeight) else { continue }
                count = max(count, point.pageIndex + 1)
            }
        }
        return count
    }

    static func estimatedSystemCount(for chart: Chart, pageWidth: CGFloat) -> Int {
        let resolvedPageWidth = max(pageWidth, minimumResponsivePageWidth)
        let paperWidth = paperWidth(for: chart, resolvedPageWidth: resolvedPageWidth)
        return max(1, packedSystemPlans(for: chart, maxSystemWidth: paperWidth - 68).count)
    }

    static func simpleChordSheetManualLayoutWidthForTargetRowWidth(
        _ targetRowWidth: CGFloat,
        chart: Chart,
        maxSystemWidth: CGFloat
    ) -> CGFloat {
        let clampedTargetWidth = min(max(targetRowWidth, 1), simpleChordSheetBodyWidth(chart: chart, maxSystemWidth: maxSystemWidth))
        let scale = simpleChordSheetManualLayoutWidthScale(
            chart: chart,
            maxSystemWidth: maxSystemWidth
        )
        return clampedTargetWidth * scale
    }

    static func simpleChordSheetTargetRowWidthForManualLayoutWidth(
        _ manualLayoutWidth: CGFloat,
        chart: Chart,
        maxSystemWidth: CGFloat
    ) -> CGFloat {
        let scale = simpleChordSheetManualLayoutWidthScale(
            chart: chart,
            maxSystemWidth: maxSystemWidth
        )
        return Measure.clampedManualLayoutWidth(manualLayoutWidth) / max(0.0001, scale)
    }

    static func simpleChordSheetManualLayoutWidthScale(
        chart: Chart,
        maxSystemWidth: CGFloat
    ) -> CGFloat {
        let bodyWidth = simpleChordSheetBodyWidth(chart: chart, maxSystemWidth: maxSystemWidth)
        let preferredMeasuresPerSystem = max(
            1,
            chart.layoutStyle.profile.measureDefaults.preferredMeasuresPerSystem
        )
        let standardMeasureWidth = bodyWidth / CGFloat(preferredMeasuresPerSystem)
        let visualPolicy = VisualPolicy(chart: chart)
        let defaultWidth = max(1, preferredCommittedMeasureWidth * visualPolicy.metrics.measureWidthScale)
        return defaultWidth / max(1, standardMeasureWidth)
    }

    static func rhythmSectionAvailableRowWidth(
        for system: LeadSheetSystemLayout,
        in pageLayout: LeadSheetPageLayout
    ) -> CGFloat {
        let leadingSignatureWidth = max(0,
            (system.measures.first?.frame.width ?? 0) - (system.measures.first?.staffFrame.width ?? 0)
        )
        return max(1, pageLayout.paperFrame(for: system).width - 68 - leadingSignatureWidth - systemTrailingPadding)
    }

    static func simpleChordSheetMaximumRowBodyWidth(
        chart: Chart,
        maxSystemWidth: CGFloat
    ) -> CGFloat {
        simpleChordSheetBodyWidth(chart: chart, maxSystemWidth: maxSystemWidth)
    }

    private static func simpleChordSheetBodyWidth(
        chart: Chart,
        maxSystemWidth: CGFloat
    ) -> CGFloat {
        let visualPolicy = VisualPolicy(chart: chart)
        let leadingSignatureWidth = leadingSignatureWidth(
            for: chart,
            visualPolicy: visualPolicy,
            systemIndex: 0
        )
        return max(1, maxSystemWidth - leadingSignatureWidth - systemTrailingPadding)
    }

    private static func headerLayout(
        for chart: Chart,
        in frame: CGRect,
        visualPolicy: VisualPolicy
    ) -> LeadSheetHeaderLayout {
        let composerCredit = normalizedText(chart.composerCredit)
        let titleFrame = visualPolicy.headerTitleFrame(in: frame)
        let metadataY = visualPolicy.headerMetadataFrameY(after: titleFrame)
        let metadataHeight = visualPolicy.resolvedHeaderMetadataHeight
        let sideMetadataWidth = min(220, frame.width * 0.32)

        let composerFrame: CGRect?
        if let composerCredit, !composerCredit.isEmpty {
            composerFrame = CGRect(
                x: frame.maxX - sideMetadataWidth,
                y: metadataY,
                width: sideMetadataWidth,
                height: metadataHeight
            )
        } else {
            composerFrame = nil
        }

        let styleNoteFrame: CGRect?
        if let styleNote = resolvedStyleNote(for: chart), !styleNote.isEmpty {
            styleNoteFrame = CGRect(
                x: frame.minX,
                y: metadataY,
                width: sideMetadataWidth,
                height: metadataHeight
            )
        } else {
            styleNoteFrame = nil
        }

        let centerMetadataWidth: CGFloat = 88
        let centerMetadataX = frame.midX - centerMetadataWidth / 2
        let keyFrame: CGRect? = nil
        let meterFrame: CGRect?
        if visualPolicy.showsHeaderMeter {
            meterFrame = CGRect(
                x: centerMetadataX,
                y: metadataY,
                width: centerMetadataWidth,
                height: metadataHeight
            )
        } else {
            meterFrame = nil
        }

        let headerContentFrames = [
            titleFrame,
            composerFrame,
            styleNoteFrame,
            keyFrame,
            meterFrame
        ].compactMap { $0 }
        let handwrittenFrame = headerContentFrames
            .dropFirst()
            .reduce(headerContentFrames.first ?? frame) { partialFrame, contentFrame in
                partialFrame.union(contentFrame)
            }
            .union(frame)
            .insetBy(dx: 0, dy: -headerInkOutset)

        return LeadSheetHeaderLayout(
            frame: frame,
            handwrittenFrame: handwrittenFrame,
            titleFrame: titleFrame,
            composerFrame: composerFrame,
            styleNoteFrame: styleNoteFrame,
            keyFrame: keyFrame,
            meterFrame: meterFrame
        )
    }

    private static func headerFrame(in paperFrame: CGRect) -> CGRect {
        CGRect(
            x: paperFrame.minX + 34,
            y: paperFrame.minY + 24,
            width: paperFrame.width - 68,
            height: 108
        )
    }

    private static func systemPlans(
        for chart: Chart,
        paperFrame: CGRect,
        firstSystemTop: CGFloat,
        includesChordInkContinuationLanes: Bool,
        visualPolicy: VisualPolicy,
        meterContext: MeterChangeContext
    ) -> [PackedLeadSheetSystemPlan] {
        // System geometry belongs to the document's authored rows, widths,
        // breaks and chosen density. Painting or moving any artifact must not
        // feed rendered bounds back into row heights or page ownership.
        return includesChordInkContinuationLanes
            ? pageFilledPackedSystemPlans(
                for: chart,
                paperFrame: paperFrame,
                firstSystemTop: firstSystemTop,
                visualPolicy: visualPolicy
            )
            : packedSystemPlans(for: chart, maxSystemWidth: paperFrame.width - 68,
                visualPolicy: visualPolicy)
    }

    private static func pagedSystemPlans(
        _ plans: [PackedLeadSheetSystemPlan],
        chart: Chart,
        paperHeight: CGFloat,
        firstPageSystemTopOffset: CGFloat,
        metrics: LeadSheetEngravingMetrics
    ) -> [[PackedLeadSheetSystemPlan]] {
        let pageBreakStartIDs = pageBreakStartMeasureIDs(for: chart)
        guard !plans.isEmpty else {
            return [[]]
        }

        var pages = [[PackedLeadSheetSystemPlan]]()
        var currentPage = [PackedLeadSheetSystemPlan]()
        var currentPageHeight: CGFloat = 0

        for plan in plans {
            if !currentPage.isEmpty,
               let firstMeasureID = plan.firstSourceMeasureID,
               pageBreakStartIDs.contains(firstMeasureID) {
                pages.append(currentPage)
                currentPage = []
                currentPageHeight = 0
            }

            let isFirstPage = pages.isEmpty
            let topOffset = isFirstPage ? firstPageSystemTopOffset : continuationPageFirstSystemTopInset
            let usableHeight = max(0, paperHeight - topOffset - systemBottomInset)
            let precedingGap = currentPage.isEmpty ? 0 : metrics.systemSpacing
            let rowHeight = metrics.systemHeight
            if !currentPage.isEmpty,
               currentPageHeight + precedingGap + rowHeight > usableHeight {
                pages.append(currentPage)
                currentPage = []
                currentPageHeight = 0
            }
            currentPageHeight += (currentPage.isEmpty ? 0 : metrics.systemSpacing) + rowHeight
            currentPage.append(plan)
        }

        if !currentPage.isEmpty {
            pages.append(currentPage)
        }

        return pages.isEmpty ? [[]] : pages
    }

    private static func pageBreakStartMeasureIDs(for chart: Chart) -> Set<UUID> {
        Set(
            chart.systems
                .dropFirst()
                .filter(\.startsNewPage)
                .compactMap(\.measures.first?.id)
        )
    }

    private static func systemLayouts(
        for plans: [PackedLeadSheetSystemPlan],
        chart: Chart,
        paperFrame: CGRect,
        firstSystemTop: CGFloat,
        startingSystemIndex: Int,
        visualPolicy: VisualPolicy,
        meterContext: MeterChangeContext
    ) -> [LeadSheetSystemLayout] {
        let metrics = visualPolicy.metrics
        var nextSystemTop = firstSystemTop

        return plans.enumerated().map { systemIndex, plan in
            let resolvedSystemIndex = startingSystemIndex + systemIndex
            let systemFrame = CGRect(
                x: paperFrame.minX + 34,
                y: nextSystemTop,
                width: min(paperFrame.width - 68, plan.frameWidth),
                height: metrics.systemHeight
            )
            nextSystemTop = systemFrame.maxY + metrics.systemSpacing
            return systemLayout(
                for: plan,
                chart: chart,
                index: resolvedSystemIndex,
                frame: systemFrame,
                paperFrame: paperFrame,
                visualPolicy: visualPolicy,
                meterContext: meterContext,
                cueMaximumWidth: max(1, paperFrame.width - 8)
            )
        }
    }

    private static func pageFilledPackedSystemPlans(
        for chart: Chart,
        paperFrame: CGRect,
        firstSystemTop: CGFloat,
        visualPolicy: VisualPolicy
    ) -> [PackedLeadSheetSystemPlan] {
        let metrics = visualPolicy.metrics
        var plans = packedSystemPlans(for: chart, maxSystemWidth: paperFrame.width - 68,
            visualPolicy: visualPolicy)
        guard !chart.usesPaperMeasureLayout else { return plans }
        guard chart.layoutStyle == .simpleChordSheet,
              chart.hasCompletedInitialSetup,
              let openMeasureID = chart.measures.first(where: { $0.authoringState == .open })?.id else {
            return plans
        }

        let leadingSignatureWidth = leadingSignatureWidth(
            for: chart,
            visualPolicy: visualPolicy,
            systemIndex: 0
        )
        let bodyWidth = max(1, paperFrame.width - 68 - leadingSignatureWidth - systemTrailingPadding)
        let rowStride = metrics.systemHeight + metrics.systemSpacing
        let usableBottom = paperFrame.maxY - systemBottomInset
        let availableHeight = max(0, usableBottom - firstSystemTop + metrics.systemSpacing)
        let visibleSystemCapacity = max(
            plans.count,
            Int(floor(availableHeight / max(1, rowStride)))
        )
        guard visibleSystemCapacity > plans.count else {
            return plans
        }

        while plans.count < visibleSystemCapacity {
            plans.append(
                PackedLeadSheetSystemPlan(
                    id: UUID(),
                    leadingSignatureWidth: leadingSignatureWidth,
                    frameWidth: leadingSignatureWidth + bodyWidth + systemTrailingPadding,
                    measures: [
                        PackedLeadSheetMeasurePlan(
                            measure: nil,
                            chordInkTargetMeasureID: openMeasureID,
                            width: bodyWidth
                        )
                    ]
                )
            )
        }

        return plans
    }

    private static func systemLayout(
        for plan: PackedLeadSheetSystemPlan,
        chart: Chart,
        index: Int,
        frame: CGRect,
        paperFrame: CGRect,
        visualPolicy: VisualPolicy,
        meterContext: MeterChangeContext,
        appliesManualAnnotationOffsets: Bool = true,
        cueMaximumWidth: CGFloat? = nil
    ) -> LeadSheetSystemLayout {
        let metrics = visualPolicy.metrics
        let lineSpacing = metrics.staffLineSpacing
        let isSimpleChordSheet = chart.layoutStyle == .simpleChordSheet
        let isRhythmSectionSheet = chart.layoutStyle == .rhythmSectionSheet
        let measureIDs = plan.measures.compactMap(\.measure?.id)
        let sectionText = chart.sectionLabels.first(where: { measureIDs.contains($0.anchorMeasureID) })?.text
        let roadmapTopReserveHeight: CGFloat = 0
        let chordBandHeight = metrics.chordBandHeight
        let staffTop = frame.minY + (isSimpleChordSheet ? metrics.simpleChordTopInset : chordBandHeight + (isRhythmSectionSheet ? 6 : 2))
        let staffLineYPositions = isSimpleChordSheet
            ? []
            : (0..<5).map { staffTop + CGFloat($0) * lineSpacing }
        let simpleChordGridHeight = metrics.simpleChordGridHeight
        let staffFrame = CGRect(
            x: frame.minX,
            y: staffTop - 2,
            width: frame.width,
            height: isSimpleChordSheet ? simpleChordGridHeight : lineSpacing * 4 + 4
        )
        let measureStartX = isRhythmSectionSheet
            ? frame.minX
            : frame.minX + plan.leadingSignatureWidth

        let shouldShowLeadingNotation = !isSimpleChordSheet
        let shouldShowLeadingTimeSignature = index == 0 && !isSimpleChordSheet
        let shouldShowSimpleTimeSignature = index == 0 && isSimpleChordSheet
        let activeKey = plan.measures
            .compactMap(\.measure)
            .first
            .map { chart.displayedEffectiveKey(for: $0) }
            ?? chart.displayedDocumentKey
        let clefFrame = shouldShowLeadingNotation
            ? visualPolicy.leadingClefFrame(in: frame, staffFrame: staffFrame)
            : nil
        let keyLayouts = shouldShowLeadingNotation
            ? keySignatureLayouts(
                for: activeKey,
                clef: chart.renderedClef,
                staffLineYPositions: staffLineYPositions,
                startX: (clefFrame?.maxX ?? frame.minX) + 6,
                staffSpace: lineSpacing
            )
            : []
        let keyTextFrame: CGRect? = nil
        let keyText: String? = nil
        let timeSignatureX = isRhythmSectionSheet
            ? keyLayouts.last.map { $0.frame.maxX + 6 } ?? (clefFrame?.maxX ?? frame.minX) + 4
            : keyLayouts.last.map { $0.frame.maxX + 7 } ?? (frame.minX + 28)
        let timeSignatureFrame: CGRect?
        if shouldShowLeadingTimeSignature {
            timeSignatureFrame = visualPolicy.leadingTimeSignatureFrame(
                in: frame,
                staffFrame: staffFrame,
                x: timeSignatureX
            )
        } else if shouldShowSimpleTimeSignature {
            timeSignatureFrame = visualPolicy.simpleInitialTimeSignatureFrame(
                in: frame,
                staffFrame: staffFrame,
                leadingSignatureWidth: plan.leadingSignatureWidth
            )
        } else {
            timeSignatureFrame = nil
        }
        let sectionTextFrame = sectionText.map { _ in
            CGRect(
                x: frame.minX,
                y: frame.minY + (isRhythmSectionSheet ? -24 : 2),
                width: isRhythmSectionSheet ? 96 : 140,
                height: isRhythmSectionSheet ? 20 : 18
            )
        }
        let roadmapText = chart.roadmapObjects.first(where: {
            !$0.type.usesStructuredLayout
                && (measureIDs.contains($0.startMeasureID) || ($0.endMeasureID.map(measureIDs.contains) ?? false))
        })?.resolvedDisplayText
        let roadmapTextFrame = roadmapText.map { _ in
            CGRect(x: frame.maxX - 160, y: frame.minY + 2, width: 160, height: 18)
        }

        let simplePaperSource = chart.usesPaperMeasureLayout && chart.layoutStyle == .simpleChordSheet
            ? chart.systems.first(where: { $0.id == plan.id })
            : nil
        let paperTrailingExtension = CGFloat(simplePaperSource?.paperTrailingExtension ?? 0)
        let paperBodyFrame = CGRect(
            x: frame.minX + plan.leadingSignatureWidth,
            y: frame.minY,
            width: max(1, frame.width - plan.leadingSignatureWidth - systemTrailingPadding + paperTrailingExtension),
            height: frame.height
        )
        var measureX = measureStartX
        var measures = plan.measures.enumerated().map { offset, measurePlan in
            let leadingSignatureExtension = isRhythmSectionSheet && offset == 0 && !chart.usesPaperMeasureLayout
                ? plan.leadingSignatureWidth
                : 0
            let resolvedX = measurePlan.paperStartFraction.map {
                paperBodyFrame.minX + paperBodyFrame.width * CGFloat($0)
            } ?? measureX
            let measureFrame = CGRect(
                x: resolvedX,
                y: frame.minY,
                width: measurePlan.width + leadingSignatureExtension,
                height: frame.height
            )
            let measureStaffFrame = CGRect(
                x: resolvedX + leadingSignatureExtension,
                y: staffFrame.minY,
                width: measurePlan.width,
                height: staffFrame.height
            )
            defer {
                measureX += measureFrame.width
            }

            var layout = measureLayout(
                for: measurePlan.measure,
                chart: chart,
                index: offset,
                frame: measureFrame,
                staffFrame: measureStaffFrame,
                chordInkTargetMeasureID: measurePlan.chordInkTargetMeasureID,
                chordBandHeight: chordBandHeight,
                roadmapTopReserveHeight: roadmapTopReserveHeight,
                staffLineYPositions: staffLineYPositions,
                layoutStyle: chart.layoutStyle,
                visualPolicy: visualPolicy,
                meterChange: meterContext.change(for: measurePlan.measure),
                cueMaximumWidth: cueMaximumWidth
            )
            if chart.usesPaperMeasureLayout {
                layout.usesPaperMeasureLayout = true
                layout.leadingBarline = measurePlan.measure?.paperLayout?.leadingBarline
                layout.preservesOpenMeasureBoundary = false
                if simplePaperSource?.paperTrailingInset != nil, offset == plan.measures.count - 1 {
                    // Legacy Simple's visible terminal is centered on the
                    // contacted edge. Keep that painted center after adoption;
                    // ordinary paper rows retain their established geometry.
                    layout.trailingBarlineFrame.origin.x = layout.frame.maxX - layout.trailingBarlineFrame.width / 2
                }
            }
            return layout
        }
        var roadmapMarkerLayouts = roadmapMarkerLayouts(
            for: chart,
            systemFrame: frame,
            measureLayouts: measures
        )
        let flexibleEndingOnSystem = endingSpanDescriptors(in: chart).contains {
            ($0.laneIndex > 0 || $0.object.resolvedEndingDisplayText != $0.object.type.compactEndingDisplayText)
                && roadmapObject($0.object, intersects: measureIDs, in: chart)
        }
        var endingTopOffset: CGFloat = 0
        if flexibleEndingOnSystem, let sectionTextFrame {
            endingTopOffset = max(endingTopOffset, sectionTextFrame.maxY - frame.minY + 2)
        }
        var endingLayouts = endingLayouts(
            for: chart,
            systemIndex: index,
            systemFrame: frame,
            topOffset: endingTopOffset,
            measureLayouts: measures
        )
        var annotationBaseLayout = LeadSheetSystemAnnotationBaseLayout(
            endingLayouts: endingLayouts,
            roadmapMarkerLayouts: roadmapMarkerLayouts,
            fixedLabelFrames: [sectionTextFrame, roadmapTextFrame].compactMap { $0 }
        )
        let annotationPlacement = resolveAnnotationPlacement(
            chart: chart,
            measures: &measures,
            endings: &endingLayouts,
            markers: &roadmapMarkerLayouts,
            fixedLabels: [sectionTextFrame, roadmapTextFrame].compactMap { $0 },
            appliesManualOffsets: appliesManualAnnotationOffsets
        )
        annotationBaseLayout.defaultCueLayouts = measures.flatMap(\.cueTextLayouts)

        let writingFrame = measures.first.map { first in
            CGRect(x: paperBodyFrame.minX, y: first.chordWritingFrame.minY,
                width: paperBodyFrame.width, height: first.chordWritingFrame.height)
        }
        var layout = LeadSheetSystemLayout(
            id: plan.id,
            index: index,
            layoutStyle: chart.layoutStyle,
            frame: frame,
            staffLineYPositions: staffLineYPositions,
            clefFrame: clefFrame,
            keySignatureLayouts: keyLayouts,
            keyTextFrame: keyTextFrame,
            keyText: keyText,
            timeSignatureFrame: timeSignatureFrame,
            sectionTextFrame: sectionTextFrame,
            sectionText: sectionText,
            roadmapTextFrame: roadmapTextFrame,
            roadmapText: roadmapText,
            roadmapMarkerLayouts: roadmapMarkerLayouts,
            endingLayouts: endingLayouts,
            measures: measures,
            paperWritingFrame: chart.usesPaperMeasureLayout ? writingFrame : nil,
            reservesAnnotationSpace: annotationPlacement.reservesSpace,
            annotationBaseLayout: annotationBaseLayout,
            measureNumberPaperFrame: paperFrame
        )
        layout.measures = resolvedImportedChordFits(in: layout, paperFrame: paperFrame, chart: chart)
        return layout
    }

    private static func roadmapObject(
        _ roadmapObject: RoadmapObject,
        intersects measureIDs: [UUID],
        in chart: Chart
    ) -> Bool {
        guard roadmapObject.type.isEnding,
              let endMeasureID = roadmapObject.endMeasureID else {
            return false
        }

        let orderedMeasureIDs = chart.measures.map(\.id)
        guard let startIndex = orderedMeasureIDs.firstIndex(of: roadmapObject.startMeasureID),
              let endIndex = orderedMeasureIDs.firstIndex(of: endMeasureID),
              startIndex <= endIndex else {
            return false
        }

        return measureIDs.contains { measureID in
            guard let measureIndex = orderedMeasureIDs.firstIndex(of: measureID) else {
                return false
            }

            return measureIndex >= startIndex && measureIndex <= endIndex
        }
    }

    private struct SystemAnnotation {
        enum Target {
            case ending(Int)
            case marker(Int)
            case cue(measure: Int, index: Int)
        }

        var target: Target
        var frame: CGRect
        var preferredOffset: CGFloat
        var stacksDown = false

        var isCue: Bool {
            if case .cue = target { return true }
            return false
        }

        var isFormMarker: Bool {
            if case .marker = target { return true }
            return false
        }
    }

    private static func resolveAnnotationPlacement(
        chart: Chart,
        measures: inout [LeadSheetMeasureLayout],
        endings: inout [LeadSheetEndingLayout],
        markers: inout [LeadSheetRoadmapMarkerLayout],
        fixedLabels: [CGRect],
        appliesManualOffsets: Bool
    ) -> (reservesSpace: Bool, hasManualOffsets: Bool) {
        guard !endings.isEmpty || !markers.isEmpty || measures.contains(where: { !$0.cueTextLayouts.isEmpty })
        else { return (false, false) }
        let roadmapOffsets = appliesManualOffsets ? Dictionary(chart.roadmapObjects.map {
            ($0.id, CGFloat($0.resolvedVerticalOffset))
        }, uniquingKeysWith: { first, _ in first }) : [:]
        var annotations = endings.indices.map { index in
            SystemAnnotation(target: .ending(index), frame: endings[index].occupiedFrame,
                preferredOffset: roadmapOffsets[endings[index].roadmapObjectID] ?? 0)
        }
        annotations += markers.indices.map { index in
            let marker = markers[index]
            return SystemAnnotation(target: .marker(index),
                frame: LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: marker),
                preferredOffset: roadmapOffsets[marker.roadmapObjectID] ?? 0)
        }
        for measureIndex in measures.indices {
            for cueIndex in measures[measureIndex].cueTextLayouts.indices {
                let cue = measures[measureIndex].cueTextLayouts[cueIndex]
                annotations.append(SystemAnnotation(target: .cue(measure: measureIndex, index: cueIndex),
                    frame: cue.frame,
                    preferredOffset: 0,
                    stacksDown: cue.position == .below))
            }
        }
        let defaultOffsets = placeAnnotations(annotations, fixedLabels: fixedLabels)
        let moved = annotations.indices.filter {
            annotations[$0].preferredOffset != 0 && !annotations[$0].isFormMarker
        }
        var resolvedOffsets: [CGFloat]
        if moved.isEmpty {
            resolvedOffsets = defaultOffsets
        } else {
            resolvedOffsets = placeAnnotations(annotations, fixedLabels: fixedLabels,
                defaultOffsets: defaultOffsets, moved: moved)
        }
        // A manually positioned form is a visual override of its automatic
        // lane. It cannot push a musical ending or another annotation away.
        for index in annotations.indices where annotations[index].isFormMarker
            && annotations[index].preferredOffset != 0 {
            resolvedOffsets[index] = defaultOffsets[index] + annotations[index].preferredOffset
        }

        var reservesSpace = false
        for index in annotations.indices {
            let annotation = annotations[index]
            let offset = resolvedOffsets[index]
            let offsetFromDefault = offset - defaultOffsets[index]
            if abs(offset - annotation.preferredOffset) > 0.001
                || (!annotation.isCue && annotation.preferredOffset != 0) {
                reservesSpace = true
            }
            switch annotation.target {
            case .ending(let index):
                endings[index].frame = endings[index].frame.offsetBy(dx: 0, dy: offset)
                if endings[index].showsText {
                    endings[index].labelFrame = endings[index].labelFrame.offsetBy(dx: 0, dy: offset)
                }
                endings[index].verticalOffsetFromDefault = offsetFromDefault
            case .marker(let index):
                markers[index].frame = markers[index].frame.offsetBy(dx: 0, dy: offset)
                markers[index].movementFrame = markers[index].movementFrame.offsetBy(dx: 0, dy: offset)
                markers[index].verticalOffsetFromDefault = offsetFromDefault
            case .cue(let measure, let index):
                var cue = measures[measure].cueTextLayouts[index]
                cue.frame = cue.frame.offsetBy(dx: 0, dy: offset)
                cue.hitFrame = cue.hitFrame.offsetBy(dx: 0, dy: offset)
                // Authored cue offsets are visual-only and are applied once
                // after the page/system plan and other annotations are fixed.
                cue.verticalOffsetFromDefault = 0
                measures[measure].cueTextLayouts[index] = cue
            }
        }
        return (reservesSpace, annotations.contains { $0.preferredOffset != 0 })
    }

    private static func placeAnnotations(
        _ annotations: [SystemAnnotation],
        fixedLabels: [CGRect],
        defaultOffsets: [CGFloat]? = nil,
        moved: [Int] = []
    ) -> [CGFloat] {
        let movedIndexes = Set(moved)
        let order = moved + annotations.indices.filter { !movedIndexes.contains($0) }
        var occupied = fixedLabels
        var offsets = [CGFloat](repeating: 0, count: annotations.count)

        for index in order {
            let annotation = annotations[index]
            let isMoved = movedIndexes.contains(index)
            // Use the automatic placement as the starting point for a drag
            // so a marker already displaced by another item doesn't jump on drop.
            let preferredOffset = isMoved ? (defaultOffsets?[index] ?? 0) + annotation.preferredOffset : 0
            let preferredFrame = annotation.frame.offsetBy(dx: 0, dy: preferredOffset)
            let frame = clearAnnotationFrame(preferredFrame, obstacles: occupied, stacksDown: annotation.stacksDown)
            occupied.append(frame)
            offsets[index] = frame.minY - annotation.frame.minY
        }
        return offsets
    }

    private static func clearAnnotationFrame(
        _ preferred: CGRect, obstacles: [CGRect], stacksDown: Bool
    ) -> CGRect {
        let clearance: CGFloat = 6
        let obstaclesInColumn = obstacles.filter { $0.minX < preferred.maxX && preferred.minX < $0.maxX }
        guard obstaclesInColumn.contains(where: { $0.intersects(preferred) }) else { return preferred }
        // Walk in the direction of travel so each adjustment clears this
        // obstacle and cannot collide again with any earlier obstacle.
        let ordered = obstaclesInColumn.sorted { first, second in
            stacksDown ? first.maxY < second.maxY : first.minY > second.minY
        }
        var frame = preferred
        for obstacle in ordered where frame.minY < obstacle.maxY + clearance
            && obstacle.minY < frame.maxY + clearance {
            frame.origin.y = stacksDown ? obstacle.maxY + clearance : obstacle.minY - clearance - frame.height
        }
        return frame
    }

    private struct EndingSpanDescriptor {
        var object: RoadmapObject
        var startIndex: Int
        var endIndex: Int
        var laneIndex: Int
        var sourceOrder: Int
    }

    private static func endingSpanDescriptors(in chart: Chart) -> [EndingSpanDescriptor] {
        let measureIndexes = Dictionary(uniqueKeysWithValues: chart.measures.enumerated().map { ($0.element.id, $0.offset) })
        let spans = chart.roadmapObjects.enumerated().compactMap { sourceOrder, object -> EndingSpanDescriptor? in
            guard object.type.isEnding,
                  let endID = object.endMeasureID,
                  let startIndex = measureIndexes[object.startMeasureID],
                  let endIndex = measureIndexes[endID],
                  startIndex <= endIndex else { return nil }
            return EndingSpanDescriptor(object: object, startIndex: startIndex, endIndex: endIndex, laneIndex: 0, sourceOrder: sourceOrder)
        }.sorted {
            if $0.startIndex != $1.startIndex { return $0.startIndex < $1.startIndex }
            if $0.endIndex != $1.endIndex { return $0.endIndex < $1.endIndex }
            return $0.sourceOrder < $1.sourceOrder
        }
        var laneEnds: [Int] = []
        return spans.map { span in
            var resolved = span
            if let lane = laneEnds.firstIndex(where: { $0 < span.startIndex }) {
                resolved.laneIndex = lane
                laneEnds[lane] = span.endIndex
            } else {
                resolved.laneIndex = laneEnds.count
                laneEnds.append(span.endIndex)
            }
            return resolved
        }
    }

    private static func endingLayouts(
        for chart: Chart,
        systemIndex: Int,
        systemFrame: CGRect,
        topOffset: CGFloat,
        measureLayouts: [LeadSheetMeasureLayout]
    ) -> [LeadSheetEndingLayout] {
        let measureIndexes = Dictionary(uniqueKeysWithValues: chart.measures.enumerated().map { ($0.element.id, $0.offset) })
        let indexedMeasures = measureLayouts.compactMap { measure -> (layout: LeadSheetMeasureLayout, index: Int)? in
            guard let sourceID = measure.sourceMeasureID, let index = measureIndexes[sourceID] else { return nil }
            return (measure, index)
        }
        guard !indexedMeasures.isEmpty else { return [] }

        var layouts = endingSpanDescriptors(in: chart).compactMap { span -> LeadSheetEndingLayout? in
            let segment = indexedMeasures.filter { $0.index >= span.startIndex && $0.index <= span.endIndex }
            guard let first = segment.first, let last = segment.last else { return nil }
            let startX = first.layout.staffFrame.minX + 4
            let endX = last.layout.staffFrame.maxX - 4
            let width = max(1, endX - startX)
            let showsText = first.index == span.startIndex
            let labelWidth = max(1, width - 12)
            let text = span.object.resolvedEndingDisplayText
            let labelMetrics = LeadSheetEndingTextLayout.metrics(text: text, width: labelWidth, chart: chart)
            let lineCount = showsText ? labelMetrics.lineCount : 1
            let height = showsText ? labelMetrics.bandHeight : chart.notationReadability.endingHeight
            let frame = CGRect(x: startX, y: systemFrame.minY + 2 + topOffset, width: width, height: height)
            return LeadSheetEndingLayout(
                roadmapObjectID: span.object.id,
                systemIndex: systemIndex,
                type: span.object.type,
                text: text,
                frame: frame,
                showsText: showsText,
                showsLeadingHook: first.index == span.startIndex,
                showsTrailingHook: last.index == span.endIndex && span.object.resolvedEndingEndStyle == .closed,
                labelFrame: showsText ? CGRect(x: startX + 6, y: frame.minY + 4, width: labelWidth, height: max(1, frame.height - 4)) : .zero,
                labelFontSize: labelMetrics.fontSize,
                labelLineCount: lineCount,
                laneIndex: span.laneIndex
            )
        }
        guard let maximumLane = layouts.map(\.laneIndex).max() else { return [] }
        var laneOffsets = [CGFloat](repeating: 0, count: maximumLane + 1)
        if maximumLane > 0 {
            for lane in 1...maximumLane {
                let previousHeight = layouts.filter { $0.laneIndex == lane - 1 }.map(\.frame.height).max()
                    ?? chart.notationReadability.endingHeight
                laneOffsets[lane] = laneOffsets[lane - 1] + previousHeight + 6
            }
        }
        for index in layouts.indices {
            let offset = laneOffsets[layouts[index].laneIndex]
            layouts[index].frame = layouts[index].frame.offsetBy(dx: 0, dy: offset)
            if layouts[index].showsText {
                layouts[index].labelFrame = layouts[index].labelFrame.offsetBy(dx: 0, dy: offset)
            }
        }
        // Endings use the available space above the existing chord/grid
        // band. Stack their own lanes upward instead of reserving staff room.
        if let protectedTop = measureLayouts.flatMap({ measure in
            [measure.chordBandFrame.minY, measure.staffFrame.minY]
                + measure.repeatMarkerLayouts.map(\.occupiedFrame.minY)
        }).min(),
           let bottom = layouts.map(\.occupiedFrame.maxY).max() {
            let dy = min(0, protectedTop - 4 - bottom)
            for index in layouts.indices {
                layouts[index].frame = layouts[index].frame.offsetBy(dx: 0, dy: dy)
                if layouts[index].showsText {
                    layouts[index].labelFrame = layouts[index].labelFrame.offsetBy(dx: 0, dy: dy)
                }
            }
        }
        return layouts
    }

    private static func roadmapMarkerLayouts(
        for chart: Chart,
        systemFrame: CGRect,
        measureLayouts: [LeadSheetMeasureLayout]
    ) -> [LeadSheetRoadmapMarkerLayout] {
        let measureLayoutByID = Dictionary(
            uniqueKeysWithValues: measureLayouts.compactMap { measureLayout -> (UUID, LeadSheetMeasureLayout)? in
                guard let sourceMeasureID = measureLayout.sourceMeasureID else {
                    return nil
                }

                return (sourceMeasureID, measureLayout)
            }
        )

        return chart.roadmapObjects
            .filter { $0.type.isPointMarker }
            .compactMap { roadmapObject in
                guard let measureLayout = measureLayoutByID[roadmapObject.startMeasureID] else {
                    return nil
                }

                let text = roadmapObject.resolvedDisplayText
                let isSimpleChordSheet = chart.layoutStyle == .simpleChordSheet
                let containsNotationGlyph = roadmapObject.type.containsNotationMarkerGlyph
                let baseMarkerHeight: CGFloat
                let baseMarkerTopOffset: CGFloat
                if isSimpleChordSheet {
                    baseMarkerHeight = containsNotationGlyph ? 44 : 34
                    baseMarkerTopOffset = containsNotationGlyph ? -19 : -14
                } else {
                    baseMarkerHeight = containsNotationGlyph ? 32 : 24
                    baseMarkerTopOffset = containsNotationGlyph ? -10 : -5
                }
                let markerScale = CGFloat(roadmapObject.resolvedScale) * chart.notationReadability.navigationScale
                let movementWidth = max(1, measureLayout.staffFrame.width - 12)
                let markerWidth = roadmapMarkerWidth(
                    for: text,
                    type: roadmapObject.type,
                    maxWidth: movementWidth,
                    isSimpleChordSheet: isSimpleChordSheet,
                    scale: markerScale
                )
                let markerHeight = baseMarkerHeight * markerScale
                let markerTopOffset = baseMarkerTopOffset - (markerHeight - baseMarkerHeight) / 2
                let labelOverhang = containsNotationGlyph ? max(4, markerHeight * 0.18) : 0
                let markerTop = min(systemFrame.minY + markerTopOffset,
                    measureLayout.chordBandFrame.minY - markerHeight - labelOverhang - 4)
                let movementFrame = CGRect(
                    x: measureLayout.staffFrame.minX + 6,
                    y: markerTop,
                    width: movementWidth,
                    height: markerHeight
                )
                let horizontalOffset = roadmapObject.resolvedHorizontalOffsetWithinMeasure
                let availableWidth = max(0, movementFrame.width - markerWidth)
                return LeadSheetRoadmapMarkerLayout(
                    roadmapObjectID: roadmapObject.id,
                    type: roadmapObject.type,
                    text: text,
                    frame: CGRect(
                        x: movementFrame.minX + availableWidth * CGFloat(horizontalOffset),
                        y: movementFrame.minY,
                        width: markerWidth,
                        height: markerHeight
                    ),
                    movementFrame: movementFrame,
                    anchorMeasureID: roadmapObject.startMeasureID,
                    scale: markerScale
                )
            }
    }

    private static func roadmapMarkerWidth(
        for text: String,
        type: RoadmapType,
        maxWidth: CGFloat,
        isSimpleChordSheet: Bool,
        scale: CGFloat
    ) -> CGFloat {
        let minimumWidth: CGFloat
        if type.isStandaloneNotationMarker {
            minimumWidth = isSimpleChordSheet ? 42 : 28
        } else {
            minimumWidth = isSimpleChordSheet ? 34 : 24
        }
        let characterWidth: CGFloat = isSimpleChordSheet ? 13 : 7.2
        let textWidth: CGFloat

        if type.isStandaloneNotationMarker {
            textWidth = minimumWidth
        } else {
            textWidth = CGFloat(text.count) * characterWidth + (isSimpleChordSheet ? 18 : 12)
        }

        return min(max(minimumWidth, textWidth) * scale, max(1, maxWidth))
    }

    private static func packedSystemPlans(
        for chart: Chart,
        maxSystemWidth: CGFloat,
        visualPolicy suppliedVisualPolicy: VisualPolicy? = nil
    ) -> [PackedLeadSheetSystemPlan] {
        let visualPolicy = suppliedVisualPolicy ?? VisualPolicy(chart: chart)
        if chart.usesPaperMeasureLayout {
            return paperSystemPlans(for: chart, maxSystemWidth: maxSystemWidth, visualPolicy: visualPolicy)
        }
        let sourceMeasures = chart.measures
        guard !sourceMeasures.isEmpty else {
            let metrics = visualPolicy.metrics
            let leadingSignatureWidth = leadingSignatureWidth(
                for: chart,
                visualPolicy: visualPolicy,
                systemIndex: 0
            )
            return [
                PackedLeadSheetSystemPlan(
                    id: UUID(),
                    leadingSignatureWidth: leadingSignatureWidth,
                    frameWidth: leadingSignatureWidth
                        + mediumOpenMeasureWidth * metrics.measureWidthScale
                        + systemTrailingPadding,
                    measures: [
                        PackedLeadSheetMeasurePlan(
                            measure: nil,
                            chordInkTargetMeasureID: nil,
                            width: mediumOpenMeasureWidth * metrics.measureWidthScale
                        )
                    ]
                )
            ]
        }

        let metrics = visualPolicy.metrics
        if chart.layoutStyle == .simpleChordSheet {
            let plans = simpleChordSheetSystemPlans(
                for: chart,
                maxSystemWidth: maxSystemWidth,
                metrics: metrics,
                visualPolicy: visualPolicy
            )
            return importedPlansUsingAvailableRowWidth(plans, chart: chart, maxSystemWidth: maxSystemWidth)
        }

        var plans: [PackedLeadSheetSystemPlan] = []
        var currentMeasures: [PackedLeadSheetMeasurePlan] = []
        var currentSystemIndex = 0
        var currentLeadingSignatureWidth = leadingSignatureWidth(
            for: chart,
            visualPolicy: visualPolicy,
            systemIndex: currentSystemIndex
        )
        var currentPackingLeadingSignatureWidth = packingLeadingSignatureWidth(
            for: chart,
            visualPolicy: visualPolicy,
            systemIndex: currentSystemIndex
        )
        var currentBodyWidth: CGFloat = 0
        let forcedBreakStartIDs: Set<UUID>
        if chart.layoutStyle == .rhythmSectionSheet {
            forcedBreakStartIDs = forcedSystemBreakStartIDs(for: chart)
                .union(pageBreakStartMeasureIDs(for: chart))
                .union(chart.keyChanges.map(\.measureID))
        } else if chart.layoutStyle == .leadSheet {
            forcedBreakStartIDs = forcedSystemBreakStartIDs(for: chart)
                .union(chart.keyChanges.map(\.measureID))
        } else {
            forcedBreakStartIDs = []
        }

        func flushCurrentSystem() {
            guard !currentMeasures.isEmpty else {
                return
            }

            plans.append(
                PackedLeadSheetSystemPlan(
                    id: UUID(),
                    leadingSignatureWidth: currentLeadingSignatureWidth,
                    frameWidth: currentLeadingSignatureWidth + currentBodyWidth + systemTrailingPadding,
                    measures: currentMeasures
                )
            )
            currentMeasures = []
            currentSystemIndex += 1
            currentLeadingSignatureWidth = leadingSignatureWidth(
                for: chart,
                visualPolicy: visualPolicy,
                systemIndex: currentSystemIndex
            )
            currentPackingLeadingSignatureWidth = packingLeadingSignatureWidth(
                for: chart,
                visualPolicy: visualPolicy,
                systemIndex: currentSystemIndex
            )
            currentBodyWidth = 0
        }

        for measure in sourceMeasures {
            let fittedRowID = chart.layoutStyle == .rhythmSectionSheet ? measure.rhythmFittedRowID : nil
            let currentFittedRowID = currentMeasures.first?.measure?.rhythmFittedRowID
            if !currentMeasures.isEmpty
                && (forcedBreakStartIDs.contains(measure.id)
                    || (chart.layoutStyle == .rhythmSectionSheet && fittedRowID != currentFittedRowID)) {
                flushCurrentSystem()
            }

            let preferredWidth = preferredWidth(for: measure, chart: chart)
            let nextFrameWidth = currentPackingLeadingSignatureWidth
                + currentBodyWidth
                + preferredWidth
                + systemTrailingPadding

            // Explicitly fitted rows resolve against the current paper width
            // as a unit. Ordinary manual and automatic rows still wrap.
            if fittedRowID == nil && !currentMeasures.isEmpty && nextFrameWidth > maxSystemWidth {
                flushCurrentSystem()
            }

            currentMeasures.append(
                PackedLeadSheetMeasurePlan(
                    measure: measure,
                    chordInkTargetMeasureID: measure.id,
                    width: preferredWidth
                )
            )
            currentBodyWidth += preferredWidth
        }

        flushCurrentSystem()
        guard chart.layoutStyle == .rhythmSectionSheet else {
            return plans
        }

        let standardizedPlans = standardizedRhythmSectionSystemPlans(plans, maxSystemWidth: maxSystemWidth,
            measureWidthScale: metrics.measureWidthScale)
        // Use the same key-independent gutter for both packing decisions.
        // Rendering can fit the chosen rows into a wider key-signature gutter.
        let packingPlans = plans.enumerated().map { index, plan in
            var packingPlan = plan
            packingPlan.leadingSignatureWidth = packingLeadingSignatureWidth(
                for: chart, visualPolicy: visualPolicy, systemIndex: index
            )
            return packingPlan
        }
        let standardizedPackingPlans = zip(plans, packingPlans).allSatisfy {
            $0.leadingSignatureWidth == $1.leadingSignatureWidth
        } ? standardizedPlans : standardizedRhythmSectionSystemPlans(
            packingPlans, maxSystemWidth: maxSystemWidth, measureWidthScale: metrics.measureWidthScale
        )
        let joinedPlans = rhythmSectionPlansJoiningFittingSingletons(standardizedPlans,
            packingPlans: standardizedPackingPlans,
            maxSystemWidth: maxSystemWidth, forcedBreakStartIDs: forcedBreakStartIDs)
        return importedPlansUsingAvailableRowWidth(joinedPlans, chart: chart, maxSystemWidth: maxSystemWidth)
    }

    /// Imported rows opt into using their available paper width before chord
    /// fitting. The persisted row intent survives chord edits; it never depends
    /// on whether the row's current chords have manual sizes or positions.
    private static func importedPlansUsingAvailableRowWidth(_ plans: [PackedLeadSheetSystemPlan],
        chart: Chart, maxSystemWidth: CGFloat) -> [PackedLeadSheetSystemPlan] {
        guard !chart.usesPaperMeasureLayout, maxSystemWidth.isFinite, maxSystemWidth > 0 else { return plans }
        let sourceRows = importedSourceRowByMeasureID(in: chart)
        guard !sourceRows.isEmpty else { return plans }

        return plans.map { plan in
            guard importedRowHasAutomaticWidth(plan.measures, sourceRows: sourceRows),
                  plan.leadingSignatureWidth.isFinite else { return plan }
            let availableBodyWidth = maxSystemWidth - plan.leadingSignatureWidth - systemTrailingPadding
            let currentBodyWidth = plan.measures.reduce(CGFloat.zero) { $0 + $1.width }
            guard availableBodyWidth.isFinite, currentBodyWidth.isFinite, currentBodyWidth > 0,
                  availableBodyWidth - currentBodyWidth > 0.001 else { return plan }

            let scale = availableBodyWidth / currentBodyWidth
            var expanded = plan
            for index in expanded.measures.indices { expanded.measures[index].width *= scale }
            expanded.frameWidth = maxSystemWidth
            return expanded
        }
    }

    private static func importedSourceRowByMeasureID(in chart: Chart) -> [UUID: UUID] {
        var result: [UUID: UUID] = [:]
        for system in chart.systems where system.usesImportedFullRowWidth == true {
            for measure in system.measures { result[measure.id] = system.id }
        }
        return result
    }

    private static func importedRowHasAutomaticWidth(_ measures: [PackedLeadSheetMeasurePlan],
        sourceRows: [UUID: UUID]) -> Bool {
        // Rhythm packing has flattened the source systems. Every member must
        // belong to one opted-in row, with no explicit measure geometry. The
        // same check controls Simple's open-tail behavior and final expansion.
        var sourceRowID: UUID?
        for item in measures {
            guard let measure = item.measure, let owner = sourceRows[measure.id],
                  sourceRowID == nil || sourceRowID == owner,
                  item.paperStartFraction == nil,
                  measure.manualLayoutWidth == nil, measure.paperLayout == nil,
                  !measure.usesDrawnRhythmTailWidth, measure.drawnRhythmTailLayoutWidth == nil,
                  measure.rhythmSectionSplitLayoutSource == nil, measure.rhythmFittedRowID == nil,
                  item.width.isFinite, item.width > 0 else { return false }
            sourceRowID = owner
        }
        return sourceRowID != nil
    }

    private static func paperSystemPlans(
        for chart: Chart,
        maxSystemWidth: CGFloat,
        visualPolicy: VisualPolicy
    ) -> [PackedLeadSheetSystemPlan] {
        chart.systems.enumerated().compactMap { systemIndex, system in
            guard !system.measures.isEmpty else { return nil }
            let signatureWidth = leadingSignatureWidth(
                for: chart, visualPolicy: visualPolicy, systemIndex: systemIndex)
            let trailingExtension = chart.layoutStyle == .simpleChordSheet ? CGFloat(system.paperTrailingExtension) : 0
            let bodyWidth = max(1, maxSystemWidth - signatureWidth - systemTrailingPadding + trailingExtension)
            let count = Double(system.measures.count)
            let measures = system.measures.enumerated().map { offset, measure in
                let start = measure.paperLayout?.startFraction ?? Double(offset) / count
                let end = measure.paperLayout?.endFraction ?? Double(offset + 1) / count
                return PackedLeadSheetMeasurePlan(
                    measure: measure,
                    chordInkTargetMeasureID: measure.id,
                    width: bodyWidth * CGFloat(max(0.0001, end - start)),
                    paperStartFraction: start
                )
            }
            return PackedLeadSheetSystemPlan(
                id: system.id,
                leadingSignatureWidth: signatureWidth,
                frameWidth: maxSystemWidth,
                measures: measures
            )
        }
    }

    private static func rhythmSectionPlansJoiningFittingSingletons(
        _ plans: [PackedLeadSheetSystemPlan],
        packingPlans: [PackedLeadSheetSystemPlan],
        maxSystemWidth: CGFloat,
        forcedBreakStartIDs: Set<UUID>
    ) -> [PackedLeadSheetSystemPlan] {
        var rows: [PackedLeadSheetSystemPlan] = []
        var packingWidths: [CGFloat] = []
        for (plan, packingPlan) in zip(plans, packingPlans) {
            // The initial pack reserves extra width for open measures. Use
            // the final musical body width to see if a lone measure fits.
            guard plan.measures.count == 1,
                  let measure = plan.measures.first,
                  measure.measure?.rhythmFittedRowID == nil,
                  let measureID = measure.measure?.id,
                  !forcedBreakStartIDs.contains(measureID),
                  let packingMeasure = packingPlan.measures.first,
                  let previousIndex = rows.indices.last,
                  packingWidths[previousIndex] + packingMeasure.width <= maxSystemWidth + 0.0001 else {
                rows.append(plan)
                packingWidths.append(packingPlan.frameWidth)
                continue
            }

            packingWidths[previousIndex] += packingMeasure.width
            var merged = rows[previousIndex]
            merged.measures.append(measure)
            let bodyWidth = merged.measures.reduce(CGFloat.zero) { $0 + $1.width }
            let availableBodyWidth = max(1, maxSystemWidth - merged.leadingSignatureWidth - systemTrailingPadding)
            if bodyWidth > availableBodyWidth {
                let scale = availableBodyWidth / bodyWidth
                for index in merged.measures.indices {
                    merged.measures[index].width *= scale
                }
            }
            merged.frameWidth = merged.leadingSignatureWidth + min(bodyWidth, availableBodyWidth) + systemTrailingPadding
            rows[previousIndex] = merged
        }
        return rows
    }

    private static func forcedSystemBreakStartIDs(for chart: Chart) -> Set<UUID> {
        Set(
            chart.systems
                .dropFirst()
                .filter { $0.lineBreakRule == .forced }
                .compactMap(\.measures.first?.id)
        )
    }

    private static func standardizedRhythmSectionSystemPlans(
        _ plans: [PackedLeadSheetSystemPlan],
        maxSystemWidth: CGFloat,
        measureWidthScale: CGFloat
    ) -> [PackedLeadSheetSystemPlan] {
        guard let firstPlan = plans.first,
              let firstMeasure = firstPlan.measures.first else {
            return plans
        }

        func originalMeasureWidths(in plan: PackedLeadSheetSystemPlan) -> [CGFloat] {
            var seenGroups = Set<UUID>()
            return plan.measures.compactMap { measurePlan in
                guard let source = measurePlan.measure?.rhythmSectionSplitLayoutSource else { return measurePlan.width }
                guard seenGroups.insert(source.groupID).inserted else { return nil }
                if let width = source.manualLayoutWidth {
                    return Measure.clampedManualLayoutWidth(CGFloat(width))
                }
                // Narrow drawn segments represent one original sizing unit.
                // Counting each as a full measure would shrink automatic
                // measures in unrelated rows.
                return (source.authoringState == .open ? mediumOpenMeasureWidth : preferredCommittedMeasureWidth)
                    * measureWidthScale
            }
        }
        let hasSplitSources = plans.contains { $0.measures.contains { $0.measure?.rhythmSectionSplitLayoutSource != nil } }
        let originalFirstWidths = hasSplitSources ? originalMeasureWidths(in: firstPlan) : firstPlan.measures.map(\.width)
        let firstBodyWidth = max(1, maxSystemWidth - firstPlan.leadingSignatureWidth - systemTrailingPadding)
        let firstPreferredBodyWidth = originalFirstWidths.reduce(0, +)
        guard firstPreferredBodyWidth > 0 else {
            return plans
        }

        let maxMeasureCount = max(1, plans.map {
            hasSplitSources ? originalMeasureWidths(in: $0).count : $0.measures.count
        }.max() ?? 1)
        let largestBodyWidth = max(
            1,
            plans
                .map { maxSystemWidth - $0.leadingSignatureWidth - systemTrailingPadding }
                .min() ?? firstBodyWidth
        )
        let firstScale = firstBodyWidth / firstPreferredBodyWidth
        let firstSystemMeasureWidth = (originalFirstWidths.first ?? firstMeasure.width) * firstScale
        let standardMeasureWidth = min(
            firstSystemMeasureWidth,
            largestBodyWidth / CGFloat(maxMeasureCount)
        )

        return plans.map { plan in
            standardizedRhythmSectionSystemPlan(
                plan,
                standardMeasureWidth: standardMeasureWidth,
                maxSystemWidth: maxSystemWidth
            )
        }
    }

    private static func standardizedRhythmSectionSystemPlan(
        _ plan: PackedLeadSheetSystemPlan,
        standardMeasureWidth: CGFloat,
        maxSystemWidth: CGFloat
    ) -> PackedLeadSheetSystemPlan {
        let manualWidths = plan.measures.compactMap { measurePlan -> CGFloat? in
            guard let manualLayoutWidth = measurePlan.measure?.manualLayoutWidth else {
                return nil
            }
            return CGFloat(manualLayoutWidth)
        }
        let isExplicitlyFittedRow = plan.measures.first?.measure?.rhythmFittedRowID != nil
        let isPersistentlyEqualizedRow = plan.measures.count > 1
            && manualWidths.count == plan.measures.count
            && !plan.measures.contains(where: { $0.measure?.drawnRhythmTailLayoutWidth != nil })
            && (manualWidths.max() ?? 0) - (manualWidths.min() ?? 0) <= 0.001
        let availableBodyWidth = max(
            1,
            maxSystemWidth - plan.leadingSignatureWidth - systemTrailingPadding
        )
        let responsiveEqualWidth = availableBodyWidth / CGFloat(max(1, plan.measures.count))
        func fittedWidthWeight(_ measurePlan: PackedLeadSheetMeasurePlan) -> CGFloat {
            guard let width = measurePlan.measure?.manualLayoutWidth, width.isFinite, width > 0 else {
                return measurePlan.width
            }
            return CGFloat(width)
        }
        let fittedWidthScale = isExplicitlyFittedRow ? availableBodyWidth / max(
            1, plan.measures.reduce(0) { $0 + fittedWidthWeight($1) }
        ) : nil
        var standardizedMeasures = plan.measures.map { measurePlan in
            let width: CGFloat
            if let fittedWidthScale {
                // A drawn divider can partition one fitted measure while the
                // other members retain their positions and widths.
                width = fittedWidthWeight(measurePlan) * fittedWidthScale
            } else if isPersistentlyEqualizedRow {
                // Resolve equalized rows against the current paper so they
                // keep both margins after rotation.
                width = responsiveEqualWidth
            } else if let drawnWidth = measurePlan.measure?.drawnRhythmTailLayoutWidth {
                width = drawnWidth
            } else if let manualLayoutWidth = measurePlan.measure?.manualLayoutWidth {
                width = Measure.clampedManualLayoutWidth(CGFloat(manualLayoutWidth))
            } else {
                width = standardMeasureWidth
            }

            return PackedLeadSheetMeasurePlan(
                measure: measurePlan.measure,
                chordInkTargetMeasureID: measurePlan.chordInkTargetMeasureID,
                width: width
            )
        }
        let resolvedBodyWidth = standardizedMeasures.map(\.width).reduce(0, +)
        if resolvedBodyWidth > availableBodyWidth {
            // A wide key signature consumes more of the left gutter, but it
            // must not create or remove musical rows. Preserve the row's
            // measure proportions and fit its body into the remaining width.
            let fitScale = availableBodyWidth / resolvedBodyWidth
            standardizedMeasures = standardizedMeasures.map { measurePlan in
                PackedLeadSheetMeasurePlan(
                    measure: measurePlan.measure,
                    chordInkTargetMeasureID: measurePlan.chordInkTargetMeasureID,
                    width: measurePlan.width * fitScale
                )
            }
        }
        let bodyWidth = standardizedMeasures.map(\.width).reduce(0, +)

        return PackedLeadSheetSystemPlan(
            id: plan.id,
            leadingSignatureWidth: plan.leadingSignatureWidth,
            frameWidth: plan.leadingSignatureWidth + bodyWidth + systemTrailingPadding,
            measures: standardizedMeasures
        )
    }

    private static func simpleChordSheetSystemPlans(
        for chart: Chart,
        maxSystemWidth: CGFloat,
        metrics: LeadSheetEngravingMetrics,
        visualPolicy: VisualPolicy
    ) -> [PackedLeadSheetSystemPlan] {
        let cap = chart.layoutStyle.profile.measureDefaults.maximumMeasuresPerSystem
            ?? max(1, chart.measures.count)
        let leadingSignatureWidth = leadingSignatureWidth(
            for: chart,
            visualPolicy: visualPolicy,
            systemIndex: 0
        )
        let bodyWidth = max(1, maxSystemWidth - leadingSignatureWidth - systemTrailingPadding)
        let preferredMeasuresPerSystem = max(
            1,
            chart.layoutStyle.profile.measureDefaults.preferredMeasuresPerSystem
        )
        let standardMeasureWidth = bodyWidth / CGFloat(preferredMeasuresPerSystem)
        let importedSourceRows = importedSourceRowByMeasureID(in: chart)
        var plans: [PackedLeadSheetSystemPlan] = []

        func appendPlan(for measures: [Measure], id: UUID) {
            let weights = measures.map {
                simpleChordSheetMeasureWeight(
                    for: $0,
                    metrics: metrics
                )
            }
            let measurePlans: [PackedLeadSheetMeasurePlan]
            let rowBodyWidth: CGFloat
            let targetWidths = weights.map { standardMeasureWidth * $0 }
            let totalTargetWidth = max(1, targetWidths.reduce(0, +))
            let fitScale = min(1, bodyWidth / totalTargetWidth)
            let resolvedWidths = targetWidths.map { $0 * fitScale }
            let keepsImportedRowProportions = importedRowHasAutomaticWidth(
                zip(measures, resolvedWidths).map { measure, width in
                    PackedLeadSheetMeasurePlan(measure: measure, chordInkTargetMeasureID: measure.id, width: width)
                }, sourceRows: importedSourceRows)
            var openLaneResolvedWidths = resolvedWidths
            var resolvedBodyWidth = openLaneResolvedWidths.reduce(0, +)
            if !keepsImportedRowProportions,
               let lastMeasure = measures.last,
               lastMeasure.authoringState == .open,
               resolvedBodyWidth < bodyWidth - 0.001,
               let lastIndex = openLaneResolvedWidths.indices.last {
                openLaneResolvedWidths[lastIndex] += bodyWidth - resolvedBodyWidth
                resolvedBodyWidth = bodyWidth
            }

            if resolvedBodyWidth <= bodyWidth + 0.001 {
                measurePlans = zip(measures, openLaneResolvedWidths).map { measure, width in
                    PackedLeadSheetMeasurePlan(
                        measure: measure,
                        chordInkTargetMeasureID: measure.id,
                        width: width
                    )
                }
                rowBodyWidth = resolvedBodyWidth
            } else {
                let totalWidth = max(1, resolvedBodyWidth)
                measurePlans = zip(measures, openLaneResolvedWidths).map { measure, width in
                    PackedLeadSheetMeasurePlan(
                        measure: measure,
                        chordInkTargetMeasureID: measure.id,
                        width: bodyWidth * width / totalWidth
                    )
                }
                rowBodyWidth = bodyWidth
            }

            plans.append(
                PackedLeadSheetSystemPlan(
                    id: id,
                    leadingSignatureWidth: leadingSignatureWidth,
                    frameWidth: leadingSignatureWidth + rowBodyWidth + systemTrailingPadding,
                    measures: measurePlans
                )
            )
        }

        for system in chart.systems where !system.measures.isEmpty {
            var cursor = 0
            while cursor < system.measures.count {
                let chunkEnd = min(cursor + cap, system.measures.count)
                let chunk = Array(system.measures[cursor..<chunkEnd])
                appendPlan(for: chunk, id: cursor == 0 ? system.id : UUID())
                cursor = chunkEnd
            }
        }

        if plans.isEmpty {
            appendPlan(for: chart.measures, id: chart.systems.first?.id ?? UUID())
        }

        return plans
    }

    private static func simpleChordSheetMeasureWeight(
        for measure: Measure,
        metrics: LeadSheetEngravingMetrics
    ) -> CGFloat {
        guard let manualLayoutWidth = measure.manualLayoutWidth else { return 1 }
        let defaultWidth = preferredCommittedMeasureWidth * metrics.measureWidthScale
        return max(0.25, CGFloat(manualLayoutWidth) / max(1, defaultWidth))
    }

    private static func leadingSignatureWidth(
        for chart: Chart,
        visualPolicy: VisualPolicy,
        systemIndex: Int
    ) -> CGFloat {
        if chart.layoutStyle == .simpleChordSheet {
            return visualPolicy.simpleLeadingMeterGutterWidth
        }
        let metrics = visualPolicy.metrics
        if chart.layoutStyle == .rhythmSectionSheet {
            let keySignatureWidth = maxKeySignatureAccidentalCount(for: chart) * 10
            let clefRightEdge = CGFloat(32)
            let keySignatureRightEdge = clefRightEdge
                + (keySignatureWidth > 0 ? 6 + keySignatureWidth : 0)
            if systemIndex == 0 {
                let leadingTimeSignatureRightEdge = keySignatureRightEdge
                    + (keySignatureWidth > 0 ? 6 : 4)
                    + 24
                return max(
                    visualPolicy.rhythmFirstSystemSignatureWidth,
                    leadingTimeSignatureRightEdge + 8
                )
            }

            return max(
                visualPolicy.rhythmContinuationSignatureWidth,
                keySignatureRightEdge + 8
            )
        }

        let keySignatureWidth = maxKeySignatureAccidentalCount(for: chart) * 10
        if systemIndex == 0 {
            return metrics.firstSystemSignatureWidth + keySignatureWidth
        }

        return max(metrics.continuationSystemSignatureWidth, 42 + keySignatureWidth)
    }

    private static func packingLeadingSignatureWidth(
        for chart: Chart,
        visualPolicy: VisualPolicy,
        systemIndex: Int
    ) -> CGFloat {
        guard chart.layoutStyle == .rhythmSectionSheet else {
            return leadingSignatureWidth(
                for: chart,
                visualPolicy: visualPolicy,
                systemIndex: systemIndex
            )
        }

        // Row membership expresses musical layout, so it must be independent
        // of how many accidentals happen to be drawn. The actual signature
        // gutter is retained on the packed plan and its body is fitted later.
        return systemIndex == 0
            ? visualPolicy.rhythmFirstSystemSignatureWidth
            : visualPolicy.rhythmContinuationSignatureWidth
    }

    private static func maxKeySignatureAccidentalCount(for chart: Chart) -> CGFloat {
        let keys = [chart.documentKey] + chart.keyChanges.map(\.key)
        let maxCount = keys
            .map { $0.transposed(for: chart.defaultTranspositionView).keySignature?.count ?? 0 }
            .max() ?? 0
        return CGFloat(maxCount)
    }

    private static func keySignatureLayouts(
        for key: DocumentKey,
        clef: ChartClef,
        staffLineYPositions: [CGFloat],
        startX: CGFloat,
        staffSpace: CGFloat
    ) -> [LeadSheetKeySignatureLayout] {
        guard let accidentalGroup = key.keySignature,
            let topStaffLineY = staffLineYPositions.first else {
            return []
        }

        let offsets = keySignatureStaffOffsets(kind: accidentalGroup.kind, clef: clef)
        let symbol: NotationGlyphCatalog.Symbol = accidentalGroup.kind == .sharps
            ? .accidentalSharp
            : .accidentalFlat
        let accidentalAdvance = max(8, staffSpace * 0.95)
        let accidentalWidth = max(7, staffSpace)
        let accidentalHeight = staffSpace * 2.1

        return (0..<accidentalGroup.count).map { index in
            let staffOffset = offsets[index]
            let frameCenterStaffOffset = staffOffset
                + keySignatureFrameCenterAdjustment(kind: accidentalGroup.kind, clef: clef)
            let centerY = topStaffLineY + frameCenterStaffOffset * staffSpace
            return LeadSheetKeySignatureLayout(
                symbol: symbol,
                frame: CGRect(
                    x: startX + CGFloat(index) * accidentalAdvance,
                    y: centerY - accidentalHeight / 2,
                    width: accidentalWidth,
                    height: accidentalHeight
                ),
                staffOffset: staffOffset,
                staffSpace: staffSpace
            )
        }
    }

    private static func keySignatureFrameCenterAdjustment(
        kind: KeySignatureAccidentalKind,
        clef: ChartClef
    ) -> CGFloat {
        switch (kind, clef) {
        case (.flats, _):
            return -0.5
        default:
            return 0
        }
    }

    private static func keySignatureStaffOffsets(
        kind: KeySignatureAccidentalKind,
        clef: ChartClef
    ) -> [CGFloat] {
        switch (kind, clef) {
        case (.sharps, .treble):
            return [0, 1.5, -0.5, 1, 2.5, 0.5, 2]
        case (.flats, .treble):
            return [2, 0.5, 2.5, 1, 3, 1.5, 3.5]
        case (.sharps, .bass):
            return [1, 2.5, 4, 2, 0, 1.5, 3]
        case (.flats, .bass):
            return [3, 1.5, 0, 2, 4, 2.5, 1]
        }
    }

    private static func preferredWidth(for measure: Measure, chart: Chart) -> CGFloat {
        if chart.layoutStyle == .rhythmSectionSheet, let drawnWidth = measure.drawnRhythmTailLayoutWidth {
            return drawnWidth
        }
        let metrics = chart.engravingPreset.layoutMetrics
        let defaultWidth = measure.authoringState == .open
            ? mediumOpenMeasureWidth * metrics.measureWidthScale
            : preferredCommittedMeasureWidth * metrics.measureWidthScale
        return measure.resolvedLayoutWidth(defaultWidth: defaultWidth)
    }

    private static func measureLayout(
        for measure: Measure?,
        chart: Chart,
        index: Int,
        frame: CGRect,
        staffFrame: CGRect,
        chordInkTargetMeasureID: UUID?,
        chordBandHeight: CGFloat,
        roadmapTopReserveHeight: CGFloat,
        staffLineYPositions: [CGFloat],
        layoutStyle: ChartLayoutStyle,
        visualPolicy: VisualPolicy,
        meterChange: Meter?,
        cueMaximumWidth: CGFloat?
    ) -> LeadSheetMeasureLayout {
        let isSimpleChordSheet = layoutStyle == .simpleChordSheet
        let measureContentFrame = layoutStyle == .rhythmSectionSheet ? CGRect(
            x: staffFrame.minX,
            y: frame.minY,
            width: staffFrame.width,
            height: frame.height
        ) : frame
        let meterChangeFrame = meterChange.map { _ in
            visualPolicy.inlineMeterChangeFrame(in: measureContentFrame, staffFrame: staffFrame)
        }
        let repeatMarkerLayouts = measure.map {
            Self.repeatMarkerLayouts(for: $0, chart: chart, staffFrame: staffFrame)
        } ?? []
        let baseChordBandFrame = isSimpleChordSheet ? CGRect(
            x: staffFrame.minX + simpleChordLaneEdgeInset,
            y: staffFrame.minY + 4,
            width: max(1, staffFrame.width - simpleChordLaneEdgeInset * 2),
            height: max(1, staffFrame.height - 8)
        ) : CGRect(
            x: measureContentFrame.minX + 3,
            y: measureContentFrame.minY + roadmapTopReserveHeight,
            width: measureContentFrame.width - 6,
            height: max(1, chordBandHeight - 4 - roadmapTopReserveHeight)
        )
        var chordBandFrame = chordBandFrameByReservingInlineMeterChange(
            baseChordBandFrame,
            meterChangeFrame: meterChangeFrame,
            visualPolicy: visualPolicy
        )
        if isSimpleChordSheet,
           chart.notationReadability != .standard || chart.repeatWings,
           let trailingRepeatMinX = repeatMarkerLayouts
            .filter({ $0.edge == .trailing })
            .map(\.occupiedFrame.minX)
            .min() {
            let safeMaxX = max(chordBandFrame.minX + 1, min(chordBandFrame.maxX, trailingRepeatMinX - 6))
            chordBandFrame.size.width = safeMaxX - chordBandFrame.minX
        }
        let writableFrame = isSimpleChordSheet ? staffFrame.insetBy(dx: 2, dy: 2) : CGRect(
            x: measureContentFrame.minX + 2,
            y: chordBandFrame.minY,
            width: measureContentFrame.width - 4,
            height: staffFrame.maxY - chordBandFrame.minY + 8
        )
        let trailingBarlineFrame = CGRect(
            x: frame.maxX,
            y: staffFrame.minY,
            width: 1.6,
            height: staffFrame.height
        )

        guard let measure else {
            return LeadSheetMeasureLayout(
                id: UUID(),
                sourceMeasureID: nil,
                chordInkTargetMeasureID: chordInkTargetMeasureID,
                index: index + 1,
                frame: frame,
                staffFrame: staffFrame,
                chordBandFrame: chordBandFrame,
                writableFrame: writableFrame,
                chordLayouts: [],
                noteLayouts: [],
                repeatMarkerLayouts: [],
                cueTextLayouts: [],
                leadingBarline: nil,
                barlineAfter: .single,
                meterChange: meterChange,
                meterChangeFrame: meterChangeFrame,
                trailingBarlineFrame: trailingBarlineFrame,
                isOpen: true
            )
        }

        let meter = measure.resolvedMeter(defaultMeter: chart.defaultMeter)
        let displayedPlacements = sortedChordPlacements(
            measure.renderedChordPlacements(defaultMeter: chart.defaultMeter),
            meter: meter,
            useSimpleLaneFractions: isSimpleChordSheet
        )
        // Size edits must never reflow another chord's established anchor.
        // Plan locations with size-neutral copies, then apply each original
        // event's explicit horizontal compression after visual placement.
        let anchorPlacements = displayedPlacements.map { placement in
            var chord = placement.chordEvent
            chord.manualDisplayWidth = nil
            chord.manualDisplayScale = nil
            chord.manualHorizontalScale = nil
            return MeasureChordPlacement(
                chordEvent: chord,
                startPosition: placement.startPosition,
                duration: placement.duration,
                effectiveWholeNoteLength: placement.effectiveWholeNoteLength,
                durationDisplayText: placement.durationDisplayText,
                resolvedRhythmSlotIndex: placement.resolvedRhythmSlotIndex,
                isRhythmMapped: placement.isRhythmMapped,
                isExplicitRhythmSlotAssignment: placement.isExplicitRhythmSlotAssignment,
                isAutoFill: placement.isAutoFill
            )
        }
        let rawChordLayouts: [LeadSheetChordLayout]
        if isSimpleChordSheet {
            rawChordLayouts = simpleChordLayouts(
                for: anchorPlacements,
                chart: chart,
                meter: meter,
                chordBandFrame: chordBandFrame,
                staffFrame: staffFrame,
                measureID: measure.id,
                visualPolicy: visualPolicy,
                repeatMarkerLayouts: repeatMarkerLayouts,
                meterChangeFrame: meterChangeFrame
            )
        } else {
            rawChordLayouts = anchorPlacements.enumerated().map { placementIndex, placement in
                let nextPlacementIndex = placementIndex + 1
                let nextPlacement = anchorPlacements.indices.contains(nextPlacementIndex)
                    ? anchorPlacements[nextPlacementIndex]
                    : nil
                return chordLayout(
                    for: placement,
                    nextPlacement: nextPlacement,
                    chart: chart,
                    meter: meter,
                    chordBandFrame: chordBandFrame,
                    staffFrame: staffFrame,
                    measureID: measure.id,
                    visualPolicy: visualPolicy
                )
            }
        }
        let legacyChordLayouts: [LeadSheetChordLayout]
        if isSimpleChordSheet {
            legacyChordLayouts = resolvedSimpleChordCollisions(
                in: rawChordLayouts,
                chordBandFrame: chordBandFrame
            )
        } else if layoutStyle == .rhythmSectionSheet {
            legacyChordLayouts = resolvedRhythmSectionChordCollisions(
                in: rawChordLayouts,
                chordBandFrame: chordBandFrame
            )
        } else {
            legacyChordLayouts = rawChordLayouts
        }
        let visuallyPlacedChordLayouts = resolvedManualVisualChordPlacements(
            in: legacyChordLayouts,
            placements: displayedPlacements,
            chordBandFrame: chordBandFrame,
            repeatMarkerLayouts: repeatMarkerLayouts,
            meterChangeFrame: meterChangeFrame
        )
        let chordLayouts = resolvedChordDisplaySizes(
            in: visuallyPlacedChordLayouts,
            placements: displayedPlacements,
            chart: chart,
            meter: meter,
            chordBandFrame: chordBandFrame,
            staffFrame: staffFrame,
            repeatMarkerLayouts: repeatMarkerLayouts,
            meterChangeFrame: meterChangeFrame
        )
        let noteLayouts = isSimpleChordSheet ? [] : noteLayouts(
            for: measure,
            chart: chart,
            meter: meter,
            staffFrame: staffFrame,
            staffLineYPositions: staffLineYPositions,
            systemSpacingResolution: visualPolicy.systemSpacingResolution
        ) ?? []
        let cueTextLayouts = cueTextLayouts(
            for: measure,
            chart: chart,
            measureFrame: frame,
            chordBandFrame: chordBandFrame,
            staffFrame: staffFrame,
            noteLayouts: noteLayouts,
            maximumCueWidth: cueMaximumWidth
        )

        return LeadSheetMeasureLayout(
            id: measure.id,
            sourceMeasureID: measure.id,
            chordInkTargetMeasureID: measure.id,
            index: measure.index,
            frame: frame,
            staffFrame: staffFrame,
            chordBandFrame: chordBandFrame,
            writableFrame: writableFrame,
            chordLayouts: chordLayouts,
            noteLayouts: noteLayouts,
            repeatMarkerLayouts: repeatMarkerLayouts,
            cueTextLayouts: cueTextLayouts,
            leadingBarline: measure.leadingBarlineOverride ?? (measure.index == 1 ? .double : nil),
            barlineAfter: measure.barlineAfter,
            meterChange: meterChange,
            meterChangeFrame: meterChangeFrame,
            trailingBarlineFrame: trailingBarlineFrame,
            isOpen: measure.authoringState == .open,
            preservesOpenMeasureBoundary: measure.isExplicitlyAddedOpenMeasure || measure.manualLayoutWidth != nil
        )
    }

    private static func simpleChordLayouts(
        for placements: [MeasureChordPlacement],
        chart: Chart,
        meter: Meter,
        chordBandFrame: CGRect,
        staffFrame: CGRect,
        measureID: UUID,
        visualPolicy: VisualPolicy,
        repeatMarkerLayouts: [LeadSheetRepeatMarkerLayout],
        meterChangeFrame: CGRect?
    ) -> [LeadSheetChordLayout] {
        let leadingRepeatMaxX = repeatMarkerLayouts
            .filter { $0.edge == .leading }
            .map(\.occupiedFrame.maxX)
            .max()
        let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(
            referenceFrame: chordBandFrame,
            leadingRepeatMarkerMaxX: leadingRepeatMaxX,
            meterChangeFrame: meterChangeFrame
        )
        let slotStartXs = simpleChordSlotStartXs(
            for: placements,
            meter: meter,
            guideFrame: guideFrame
        )
        let fitFrames = simpleChordSlotFitFrames(
            for: placements,
            chart: chart,
            chordBandFrame: chordBandFrame,
            slotStartXs: slotStartXs,
            measureID: measureID
        )

        return placements.enumerated().map { placementIndex, placement in
            chordLayout(
                for: placement,
                nextPlacement: nil,
                chart: chart,
                meter: meter,
                chordBandFrame: chordBandFrame,
                staffFrame: staffFrame,
                measureID: measureID,
                visualPolicy: visualPolicy,
                simpleFitFrameOverride: fitFrames[placementIndex],
                simpleSnapGuideX: slotStartXs[placementIndex]
            )
        }
    }

    private static func simpleChordSlotStartXs(
        for placements: [MeasureChordPlacement],
        meter: Meter,
        guideFrame: CGRect
    ) -> [CGFloat] {
        let count = placements.count
        guard count > 0 else {
            return []
        }

        let guideXs = LeadSheetChordPlacementGuidePolicy.guideXs(for: meter, in: guideFrame)
        if count <= guideXs.count {
            let preferredIndexes = simpleChordPreferredGuideIndexes(
                count: count,
                guideCount: guideXs.count
            )
            .sorted()
            guard count > 1 else {
                guard let placement = placements.first,
                      !placement.isRhythmMapped,
                      let manualLaneFraction = placement.chordEvent.manualLaneFraction,
                      placement.chordEvent.startPosition.subdivisionsPerBeat > 1 else {
                    return preferredIndexes.map { guideXs[$0] }
                }

                let targetX = guideFrame.minX
                    + guideFrame.width * CGFloat(ChordEvent.clampedManualLaneFraction(manualLaneFraction))
                let desiredIndex = guideXs.indices.min { lhs, rhs in
                    abs(guideXs[lhs] - targetX) < abs(guideXs[rhs] - targetX)
                } ?? preferredIndexes[0]
                return [guideXs[desiredIndex]]
            }

            // With multiple chords, a committed drag must be allowed to select
            // a later beat guide; otherwise the drag preview and final rendered
            // result disagree (for example, beat four snaps back to beat three
            // in a three-chord measure).

            let desiredIndexes = placements.enumerated().map { index, placement in
                guard !placement.isRhythmMapped,
                      let manualLaneFraction = placement.chordEvent.manualLaneFraction else {
                    return preferredIndexes[index]
                }

                let targetX = guideFrame.minX
                    + guideFrame.width * CGFloat(ChordEvent.clampedManualLaneFraction(manualLaneFraction))
                return guideXs.indices.min { lhs, rhs in
                    abs(guideXs[lhs] - targetX) < abs(guideXs[rhs] - targetX)
                } ?? preferredIndexes[index]
            }

            var resolvedIndexes = [Int]()
            for (index, desiredIndex) in desiredIndexes.enumerated() {
                let minimumIndex = (resolvedIndexes.last ?? -1) + 1
                let maximumIndex = guideXs.count - (count - index)
                resolvedIndexes.append(min(maximumIndex, max(minimumIndex, desiredIndex)))
            }
            return resolvedIndexes.map { guideXs[$0] }
        }

        let firstSlotX = guideXs.first ?? guideFrame.minX
        let availableWidth = max(1, guideFrame.maxX - firstSlotX)
        return (0..<count).map { index in
            firstSlotX + availableWidth * CGFloat(index) / CGFloat(count)
        }
    }

    private static func simpleChordPreferredGuideIndexes(
        count: Int,
        guideCount: Int
    ) -> [Int] {
        guard count > 0,
              guideCount > 0 else {
            return []
        }

        var indexes = [0]
        if count > 1 {
            let midpointIndex = min(guideCount - 1, max(0, guideCount / 2))
            if !indexes.contains(midpointIndex) {
                indexes.append(midpointIndex)
            }
        }

        for index in 1..<guideCount where indexes.count < count {
            if !indexes.contains(index) {
                indexes.append(index)
            }
        }

        return Array(indexes.prefix(count))
    }

    private static func simpleChordSlotFitFrames(
        for placements: [MeasureChordPlacement],
        chart: Chart,
        chordBandFrame: CGRect,
        slotStartXs: [CGFloat],
        measureID: UUID
    ) -> [CGRect] {
        placements.enumerated().map { placementIndex, placement in
            let displayedSymbol = chart.displayedChordSymbol(for: placement.chordEvent, in: measureID)
            let displayedText = displayedSymbol.displayText
            let minimumFitFrameWidth = simpleChordMinimumFitFrameWidth(
                for: placement,
                displayedSymbol: displayedSymbol,
                displayedText: displayedText,
                chordBandFrame: chordBandFrame
            )
            let startX = slotStartXs.indices.contains(placementIndex)
                ? slotStartXs[placementIndex]
                : chordBandFrame.minX
            let nextStartX = slotStartXs.indices.contains(placementIndex + 1)
                ? slotStartXs[placementIndex + 1]
                : nil
            // Three or more labels have committed guide slots (or evenly
            // distributed overflow slots). Fit within those slots instead of
            // moving their starts to satisfy a preferred text width.
            let usesFixedSlots = placements.count >= 3
            let slotWidth = nextStartX.map { max(1, $0 - startX) }
                ?? max(1, chordBandFrame.maxX - startX)
            let fittingGap = usesFixedSlots && minimumFitFrameWidth > slotWidth - simpleChordMinimumFrameGap
                ? min(simpleChordMinimumFrameGap, max(1, slotWidth / 12))
                : simpleChordMinimumFrameGap
            return simpleChordFitFrame(
                startX: startX,
                nextStartX: nextStartX,
                chordBandFrame: chordBandFrame,
                minimumWidth: usesFixedSlots ? 1 : minimumFitFrameWidth,
                minimumGap: fittingGap
            )
        }
    }

    private static func simpleChordMinimumFitFrameWidth(
        for placement: MeasureChordPlacement,
        displayedSymbol: ChordSymbol?,
        displayedText: String,
        chordBandFrame: CGRect
    ) -> CGFloat {
        max(
            chordBandFrame.height * 0.92,
            estimatedSimpleChordTextWidth(
                for: displayedSymbol,
                fallbackText: displayedText,
                fontSize: preferredSimpleChordFontSize()
            ) + 2,
            placement.chordEvent.manualDisplayWidth
                .map { CGFloat(ChordEvent.clampedManualDisplayWidth($0)) }
                ?? 1
        )
    }

    private static func chordLayout(
        for placement: MeasureChordPlacement,
        nextPlacement: MeasureChordPlacement?,
        chart: Chart,
        meter: Meter,
        chordBandFrame: CGRect,
        staffFrame: CGRect,
        measureID: UUID,
        visualPolicy: VisualPolicy,
        simpleFitFrameOverride: CGRect? = nil,
        simpleSnapGuideX: CGFloat? = nil
    ) -> LeadSheetChordLayout {
        let displayedSymbol = chart.displayedChordSymbol(for: placement.chordEvent, in: measureID)
        let displayedText = displayedSymbol.displayText
        let usableWidth = staffFrame.width - 16
        let attackCenterX = beatAttackCenterX(
            startPosition: placement.startPosition,
            duration: placement.duration ?? .quarter,
            meter: meter,
            staffFrame: staffFrame,
            usableWidth: usableWidth
        )

        if visualPolicy.layoutStyle == .simpleChordSheet {
            let fitFrame = simpleFitFrameOverride ?? simpleChordFitFrame(
                for: placement,
                nextPlacement: nextPlacement,
                meter: meter,
                chordBandFrame: chordBandFrame,
                minimumWidth: simpleChordMinimumFitFrameWidth(
                    for: placement,
                    displayedSymbol: displayedSymbol,
                    displayedText: displayedText,
                    chordBandFrame: chordBandFrame
                )
            )
            return LeadSheetChordLayout(
                id: placement.chordEvent.id,
                text: displayedText,
                symbol: displayedSymbol,
                frame: simpleChordDisplayFrame(
                    symbol: displayedSymbol,
                    text: displayedText,
                    fitFrame: fitFrame,
                    manualDisplayWidth: placement.chordEvent.manualDisplayWidth
                ),
                fitFrame: fitFrame,
                usesManualDisplayWidth: placement.chordEvent.manualDisplayWidth != nil,
                snapGuideTarget: CGPoint(x: simpleSnapGuideX ?? fitFrame.minX, y: staffFrame.midY)
            )
        }

        let textWidth = estimatedChordTextWidth(for: displayedText)
        let requestedWidth = placement.chordEvent.manualDisplayWidth
            .map { CGFloat(ChordEvent.clampedManualDisplayWidth($0)) }
            ?? textWidth
        let minimumChordX = visualPolicy.layoutStyle == .rhythmSectionSheet
            ? staffFrame.minX + rhythmSectionChordLeadingInset
            : chordBandFrame.minX + 1
        let resolvedWidth = min(requestedWidth, max(1, chordBandFrame.maxX - minimumChordX))
        let chordX = min(
            max(minimumChordX, attackCenterX - resolvedWidth / 2),
            chordBandFrame.maxX - resolvedWidth
        )
        let resolvedChordX = max(minimumChordX, chordX)

        let structuredChordRenderOffset = visualPolicy.layoutStyle == .rhythmSectionSheet
            ? rhythmSectionChordRenderOffset
            : 0
        let fitFrame = CGRect(
            x: resolvedChordX,
            y: chordBandFrame.minY + structuredChordRenderOffset,
            width: resolvedWidth,
            height: chordBandFrame.height
        )
        let visibleFrameHeight = visualPolicy.layoutStyle == .rhythmSectionSheet
            ? min(chordBandFrame.height, rhythmSectionChordVisibleFrameHeight)
            : chordBandFrame.height
        return LeadSheetChordLayout(
            id: placement.chordEvent.id,
            text: displayedText,
            symbol: displayedSymbol,
            frame: CGRect(
                x: resolvedChordX,
                y: fitFrame.midY - visibleFrameHeight / 2,
                width: resolvedWidth,
                height: visibleFrameHeight
            ),
            fitFrame: fitFrame,
            usesManualDisplayWidth: placement.chordEvent.manualDisplayWidth != nil,
            snapGuideTarget: CGPoint(x: attackCenterX, y: staffFrame.midY)
        )
    }

    private static func resolvedManualVisualChordPlacements(
        in chordLayouts: [LeadSheetChordLayout],
        placements: [MeasureChordPlacement],
        chordBandFrame: CGRect,
        repeatMarkerLayouts: [LeadSheetRepeatMarkerLayout],
        meterChangeFrame: CGRect?
    ) -> [LeadSheetChordLayout] {
        let visualFractions: [UUID: Double] = Dictionary(uniqueKeysWithValues: placements.compactMap { placement in
            placement.chordEvent.manualVisualLaneFraction.map { (placement.chordEvent.id, $0) }
        })
        guard !visualFractions.isEmpty else { return chordLayouts }
        let movementFrame = LeadSheetChordPlacementGuidePolicy.visualMovementFrame(
            referenceFrame: chordBandFrame,
            leadingRepeatMarkerMaxX: repeatMarkerLayouts.filter { $0.edge == .leading }.map(\.occupiedFrame.maxX).max(),
            meterChangeFrame: meterChangeFrame
        )
        let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(
            referenceFrame: chordBandFrame,
            leadingRepeatMarkerMaxX: repeatMarkerLayouts.filter { $0.edge == .leading }.map(\.occupiedFrame.maxX).max(),
            meterChangeFrame: meterChangeFrame
        )
        let leadingInsetIDs = Set(placements.filter {
            $0.chordEvent.manualVisualAllowsLeadingInset == true
        }.map { $0.chordEvent.id })
        return chordLayouts.map { chordLayout in
            guard let visualFraction = visualFractions[chordLayout.id] else { return chordLayout }
            var placed = chordLayout
            let requestedX = chordBandFrame.minX + chordBandFrame.width * CGFloat(ChordEvent.clampedManualLaneFraction(visualFraction))
            let minimumX = leadingInsetIDs.contains(chordLayout.id) ? movementFrame.minX : guideFrame.minX
            let leftX = min(max(minimumX, requestedX), chordBandFrame.maxX - 1)
            placed.frame.origin.x = leftX
            placed.fitFrame.origin.x = leftX
            placed.usesManualVisualPlacement = true
            placed.snapGuideTarget.x = leftX
            return placed
        }
    }

    private static func resolvedChordDisplaySizes(
        in chordLayouts: [LeadSheetChordLayout],
        placements: [MeasureChordPlacement],
        chart: Chart,
        meter: Meter,
        chordBandFrame: CGRect,
        staffFrame: CGRect,
        repeatMarkerLayouts: [LeadSheetRepeatMarkerLayout],
        meterChangeFrame: CGRect?
    ) -> [LeadSheetChordLayout] {
        let events = Dictionary(uniqueKeysWithValues: placements.map { ($0.chordEvent.id, $0.chordEvent) })
        let baseFontSize = chart.layoutStyle == .simpleChordSheet
            ? ChartTypographyResolver.simpleChordPrimaryFontSize
            : ChartTypographyResolver.structuredChordPrimaryFontSize
        let safeGuideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(
            referenceFrame: chordBandFrame,
            leadingRepeatMarkerMaxX: repeatMarkerLayouts.filter { $0.edge == .leading }.map(\.occupiedFrame.maxX).max(),
            meterChangeFrame: meterChangeFrame
        )
        return chordLayouts.map { chordLayout in
            guard let event = events[chordLayout.id] else { return chordLayout }
            let naturalSize: CGSize
            #if canImport(UIKit)
            naturalSize = LeadSheetNotationRenderer(chart: chart).chordRenderSize(
                for: chordLayout,
                primaryFontSize: baseFontSize
            )
            #else
            // Use the unchanged text at its configured font, not the initial
            // fit-clipped frame: default chord width must not depend on the
            // viewport or on the beat segment it happened to fit inside.
            let estimatedNaturalWidth = chart.layoutStyle == .simpleChordSheet
                ? estimatedSimpleChordTextWidth(for: chordLayout.symbol, fallbackText: chordLayout.text, fontSize: baseFontSize) + 2
                : estimatedChordTextWidth(for: chordLayout.text)
            naturalSize = CGSize(width: estimatedNaturalWidth, height: chordLayout.frame.height)
            #endif
            let naturalWidth = max(1, naturalSize.width)
            let naturalHeight = max(1, naturalSize.height)
            // The measured default font can be taller than the former estimate
            // box. Keep its natural anchor above the staff without shrinking it
            // or changing row geometry. Width compression uses this same
            // natural height and anchor at every setting.
            let naturalMidY = chart.layoutStyle == .rhythmSectionSheet
                ? min(chordLayout.frame.midY, staffFrame.minY - 0.5 - naturalHeight / 2)
                : chordLayout.frame.midY
            let naturalMinX: CGFloat
            if chart.layoutStyle == .simpleChordSheet || chordLayout.usesManualVisualPlacement || event.manualDisplayWidth != nil {
                naturalMinX = chordLayout.frame.minX
            } else {
                // Ordinary structured chords still center on their original
                // beat/rhythm anchor; replace the estimate box with measured
                // bounds without shifting its rendered center.
                let minimumX = max(
                    safeGuideFrame.minX,
                    chart.layoutStyle == .rhythmSectionSheet
                        ? staffFrame.minX + rhythmSectionChordLeadingInset
                        : chordBandFrame.minX + 1
                )
                naturalMinX = min(
                    max(minimumX, chordLayout.frame.midX - naturalWidth / 2),
                    max(minimumX, chordBandFrame.maxX - 1)
                )
            }
            let chosenScale: CGFloat
            if let scale = event.manualHorizontalScale {
                chosenScale = CGFloat(ChordEvent.clampedManualHorizontalScale(scale))
            } else if let scale = event.manualDisplayScale {
                chosenScale = CGFloat(ChordEvent.clampedManualHorizontalScale(scale))
            } else if let width = event.manualDisplayWidth {
                // Interpret older sizing as bounded horizontal compression at
                // the default height, without modifying the saved legacy field.
                chosenScale = CGFloat(ChordEvent.clampedManualHorizontalScale(
                    Double(CGFloat(ChordEvent.clampedManualDisplayWidth(width)) / naturalWidth)
                ))
            } else {
                chosenScale = 1
            }
            var resolved = chordLayout
            resolved.baseFontSize = baseFontSize
            resolved.naturalFrame = CGRect(
                x: naturalMinX,
                y: naturalMidY - naturalHeight / 2,
                width: naturalWidth,
                height: naturalHeight
            )
            resolved.frame = CGRect(
                x: resolved.naturalFrame.minX,
                y: resolved.naturalFrame.minY,
                width: naturalWidth * chosenScale,
                height: naturalHeight
            )
            // This is now the chosen text box, not a density-based fitting
            // budget. Crowding never resizes the chord or neighbouring labels.
            resolved.fitFrame = resolved.frame
            resolved.renderFontSize = baseFontSize
            resolved.horizontalCompressionScale = chosenScale
            resolved.usesManualDisplayScale = event.manualDisplayScale != nil
            resolved.usesManualHorizontalScale = event.manualHorizontalScale != nil
            resolved.usesManualDisplayWidth = event.manualDisplayWidth != nil
            let isImportLayout = chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet
            resolved.usesAutomaticImportedFit = isImportLayout && event.automaticallyFitsImportedSlot == true
                && event.manualHorizontalScale == nil && event.manualDisplayScale == nil
                && event.manualDisplayWidth == nil
            if resolved.usesAutomaticImportedFit, event.manualVisualLaneFraction == nil,
               let placement = placements.first(where: { $0.chordEvent.id == event.id }) {
                // Imported defaults use beat-based visual left anchors, not a
                // natural-width-centered estimate that can collapse two early
                // Rhythm chords onto the same clamped left edge. Manual visual
                // placement keeps its exact existing left edge and still fits.
                let inset = min(ImportedChordAutomaticFitPolicy.paintOutset, safeGuideFrame.width / 2)
                let anchorFrame = safeGuideFrame.insetBy(dx: inset, dy: 0)
                let fraction = chordPlacementStartFraction(placement, meter: meter)
                let leftOverhang: CGFloat
                #if canImport(UIKit)
                let ink = LeadSheetNotationRenderer(chart: chart).chordPaintedBounds(for: resolved,
                    primaryFontSize: baseFontSize, horizontalScale: 1, paintOutset: 0)
                leftOverhang = ink.isNull ? 0 : min(0, ink.minX - resolved.frame.minX)
                #else
                leftOverhang = 0
                #endif
                // Reserve the true uncompressed left overhang as well. X-only
                // compression reduces that overhang, so every smaller size
                // remains safely to the right of the same visual beat anchor.
                let anchorX = anchorFrame.minX + anchorFrame.width * CGFloat(fraction) - leftOverhang
                resolved.frame.origin.x = anchorX
                resolved.naturalFrame.origin.x = anchorX
                resolved.fitFrame.origin.x = anchorX
                // snapGuideTarget is a musical guide and remains unchanged.
            }
            return resolved
        }
    }

    private static func resolvedImportedChordFits(in system: LeadSheetSystemLayout,
        paperFrame: CGRect, chart: Chart) -> [LeadSheetMeasureLayout] {
        let measures = system.measures
        guard measures.contains(where: { $0.chordLayouts.contains(where: \.usesAutomaticImportedFit) }) else {
            return measures
        }
        struct Location {
            var measure: Int
            var chord: Int
            var layout: LeadSheetChordLayout
            var order: Int
        }
        var locations: [Location] = []
        for measureIndex in measures.indices {
            for chordIndex in measures[measureIndex].chordLayouts.indices {
                locations.append(Location(measure: measureIndex, chord: chordIndex,
                    layout: measures[measureIndex].chordLayouts[chordIndex], order: locations.count))
            }
        }
        locations.sort {
            if $0.layout.frame.minX != $1.layout.frame.minX { return $0.layout.frame.minX < $1.layout.frame.minX }
            return $0.order < $1.order
        }
        #if canImport(UIKit)
        let renderer = LeadSheetNotationRenderer(chart: chart)
        #endif
        func paintedBounds(_ layout: LeadSheetChordLayout, uncompressed: Bool = false,
            outset: CGFloat = ImportedChordAutomaticFitPolicy.paintOutset) -> CGRect {
            #if canImport(UIKit)
            return renderer.chordPaintedBounds(for: layout, primaryFontSize: layout.baseFontSize,
                horizontalScale: uncompressed ? 1 : layout.horizontalCompressionScale, paintOutset: outset)
            #else
            // Portable tests use conservative typographic estimates. The native
            // path above and independent raster checks own actual font evidence.
            return (uncompressed ? layout.naturalFrame : layout.frame).insetBy(dx: -outset, dy: -outset)
            #endif
        }
        let naturalBounds = Dictionary(uniqueKeysWithValues: locations.filter { $0.layout.usesAutomaticImportedFit }
            .map { ($0.layout.id, paintedBounds($0.layout, uncompressed: true, outset: 0)) })
        var fixedBounds = Dictionary(uniqueKeysWithValues: locations.filter { !$0.layout.usesAutomaticImportedFit }
            .map { ($0.layout.id, paintedBounds($0.layout)) })
        let gap = ImportedChordAutomaticFitPolicy.minimumGap
        func availableInterval(for measureIndex: Int) -> (minimumX: CGFloat, maximumX: CGFloat) {
            let measure = measures[measureIndex]
            let guide = LeadSheetChordPlacementGuidePolicy.guideFrame(referenceFrame: measure.chordBandFrame,
                leadingRepeatMarkerMaxX: measure.repeatMarkerLayouts.filter { $0.edge == .leading }
                    .map(\.occupiedFrame.maxX).max(), meterChangeFrame: measure.meterChangeFrame)
            let minimumX = guide.minX
            var maximumX = guide.maxX
            let nextMeasureIndex = measureIndex + 1
            let nextMeasure = measures.indices.contains(nextMeasureIndex) ? measures[nextMeasureIndex] : nil
            let boundaryLeft: CGFloat?
            #if canImport(UIKit)
            // Use the exact shared boundary that the canvas/export paints,
            // including the next measure's leading repeat and row-end overrides.
            switch LeadSheetSimpleChordTerminalBarlineGeometry.renderedBoundary(
                after: measure, before: nextMeasure, excludingRepeatMarkerIDs: [],
                in: system, paperFrame: paperFrame, layoutStyle: chart.layoutStyle) {
            case .repeatBoundary(let markers, let trailingLineX):
                boundaryLeft = renderer.repeatBoundaryPaintedBounds(markers,
                    trailingLineX: trailingLineX)?.minX
            case .normalBarline(let barline, let frame):
                boundaryLeft = importedBarlineLeft(barline, frame: frame, chart: chart)
            case .none:
                boundaryLeft = nil
            }
            #else
            // Portable layout has no drawing host. Its conservative shared-repeat
            // envelope still includes following leading markers, wings, and dots.
            let markers = LeadSheetRepeatBoundaryPolicy.repeatMarkers(after: measure, before: nextMeasure)
            if let first = markers.first {
                let frame = markers.dropFirst().reduce(first.frame) { $0.union($1.frame) }
                let metrics = LeadSheetRepeatReadabilityMetrics(chart: chart, staffHeight: frame.height)
                boundaryLeft = first.frame.midX - metrics.horizontalExtent
            } else {
                boundaryLeft = measure.isOpen ? nil
                    : importedBarlineLeft(measure.barlineAfter, frame: measure.trailingBarlineFrame, chart: chart)
            }
            #endif
            if let boundaryLeft { maximumX = min(maximumX, boundaryLeft - gap) }
            return (minimumX, maximumX)
        }
        func hasGap(_ first: CGRect, _ second: CGRect) -> Bool {
            if first.maxY <= second.minY || second.maxY <= first.minY { return true }
            return first.maxX + gap <= second.minX + 0.0001
                || second.maxX + gap <= first.minX + 0.0001
        }
        var resolved = measures
        var naturalChoices: [UUID: LeadSheetChordLayout] = [:]
        var acceptedNaturalBounds: [UUID: CGRect] = [:]
        let importedSourceRows = importedSourceRowByMeasureID(in: chart)
        var authoredChordIDs = Set<UUID>()
        for measure in chart.measures {
            for event in measure.chordEvents {
                let hasManualSize = event.manualHorizontalScale != nil
                    || event.manualDisplayScale != nil || event.manualDisplayWidth != nil
                let hasManualPosition = event.manualLaneFraction != nil
                    || event.manualVisualLaneFraction != nil || event.manualVisualAllowsLeadingInset == true
                if hasManualSize || hasManualPosition { authoredChordIDs.insert(event.id) }
            }
        }
        // Spend available space at natural size before compressing a new import.
        // A measure with any authored/unmarked chord retains its existing fit.
        for measureIndex in measures.indices where !chart.usesPaperMeasureLayout {
            guard let measureID = measures[measureIndex].sourceMeasureID,
                  importedSourceRows[measureID] != nil else { continue }
            let group = locations.filter { $0.measure == measureIndex }.sorted { $0.order < $1.order }
            guard !group.isEmpty, group.allSatisfy({
                $0.layout.usesAutomaticImportedFit && !$0.layout.usesManualVisualPlacement
                    && !authoredChordIDs.contains($0.layout.id)
            }) else { continue }
            let naturalRects = group.compactMap { naturalBounds[$0.layout.id] }
            guard naturalRects.count == group.count, naturalRects.allSatisfy({
                !$0.isNull && !$0.isEmpty && [$0.minX, $0.maxX, $0.minY, $0.maxY].allSatisfy(\.isFinite)
            }) else { continue }
            let padded = naturalRects.map { $0.insetBy(dx: -ImportedChordAutomaticFitPolicy.paintOutset,
                dy: -ImportedChordAutomaticFitPolicy.paintOutset) }
            let interval = availableInterval(for: measureIndex)
            guard let positions = ImportedChordAutomaticFitPolicy.naturalPositions(
                preferredMinXs: padded.map(\.minX), paintedWidths: padded.map(\.width),
                minimumX: interval.minimumX, maximumX: interval.maximumX) else { continue }
            var candidates: [(Location, LeadSheetChordLayout, CGRect)] = []
            var isClear = true
            for index in group.indices {
                let location = group[index]
                let deltaX = positions[index] - padded[index].minX
                var candidate = location.layout
                candidate.frame.origin.x += deltaX
                candidate.naturalFrame.origin.x += deltaX
                candidate.fitFrame.origin.x += deltaX
                candidate.horizontalCompressionScale = 1
                candidate.importedFitNeedsMoreSpace = false
                let paint = paintedBounds(candidate, uncompressed: true)
                guard !paint.isNull, !paint.isEmpty,
                      paint.minX >= interval.minimumX - 0.0001,
                      paint.maxX <= interval.maximumX + 0.0001,
                      fixedBounds.values.allSatisfy({ hasGap(paint, $0) }),
                      acceptedNaturalBounds.values.allSatisfy({ hasGap(paint, $0) }),
                      candidates.allSatisfy({ hasGap(paint, $0.2) }) else { isClear = false; break }
                candidates.append((location, candidate, paint))
            }
            guard isClear else { continue }
            for (location, candidate, paint) in candidates {
                resolved[location.measure].chordLayouts[location.chord] = candidate
                naturalChoices[candidate.id] = candidate
                acceptedNaturalBounds[candidate.id] = paint
            }
        }
        // Register every proven natural placement before fallback processing,
        // including later measures, so no compressed neighbor can collide with it.
        fixedBounds.merge(acceptedNaturalBounds) { _, natural in natural }
        for (index, location) in locations.enumerated() where location.layout.usesAutomaticImportedFit {
            if naturalChoices[location.layout.id] != nil { continue }
            var layout = location.layout
            let anchorX = layout.frame.minX
            let interval = availableInterval(for: location.measure)
            var minimumX = interval.minimumX
            var maximumX = interval.maximumX
            if let next = locations.dropFirst(index + 1).first(where: { $0.measure == location.measure }) {
                var nextLeft = next.layout.frame.minX
                if let ink = naturalBounds[next.layout.id], !ink.isNull {
                    nextLeft = min(nextLeft, ink.minX) - ImportedChordAutomaticFitPolicy.paintOutset
                }
                maximumX = min(maximumX, nextLeft - gap)
            }
            let natural = naturalBounds[layout.id] ?? .null
            // Every explicit manual size and ordinary/unmarked chord is a hard
            // painted obstacle, including one crossing an adjacent measure's
            // barline. Earlier fitted imports are fixed for this ordered pass.
            for other in locations where other.layout.id != layout.id {
                guard let bounds = fixedBounds[other.layout.id], !bounds.isNull,
                      bounds.minY < natural.maxY && bounds.maxY > natural.minY else { continue }
                if other.layout.frame.minX < anchorX
                    || (other.layout.frame.minX == anchorX && other.order < location.order) {
                    minimumX = max(minimumX, bounds.maxX + gap)
                } else {
                    maximumX = min(maximumX, bounds.minX - gap)
                }
            }
            let relativeInk = natural.offsetBy(dx: -anchorX, dy: 0)
            let result = ImportedChordAutomaticFitPolicy.proposal(naturalInkBounds: relativeInk,
                anchorX: anchorX, minimumX: minimumX, maximumX: maximumX)
            layout.horizontalCompressionScale = result.scale
            layout.frame.size.width = layout.naturalFrame.width * result.scale
            layout.fitFrame = layout.frame
            layout.importedFitNeedsMoreSpace = result.needsMoreSpace
            resolved[location.measure].chordLayouts[location.chord] = layout
            fixedBounds[layout.id] = paintedBounds(layout)
        }
        return resolved
    }

    private static func importedBarlineLeft(_ barline: BarlineType, frame: CGRect,
        chart: Chart) -> CGFloat {
        let staffSpace = max(CGFloat(1), (frame.height - 4) / 4)
        let strokeScale = CGFloat(chart.engravingPreset.strokeScale)
        var thinWidth = LeadSheetBarlineMetrics.thinWidth(staffSpace: staffSpace, strokeScale: strokeScale)
        if chart.layoutStyle == .simpleChordSheet {
            thinWidth = max(thinWidth * 1.65, 1.55 * strokeScale)
        }
        let separation = barline == .single ? 0
            : LeadSheetBarlineMetrics.separation(staffSpace: staffSpace)
        // Both double/final draw their thin left stroke half a separation left
        // of frame.midX; the thick final stroke is on the right.
        return frame.midX - separation / 2 - thinWidth / 2
    }

    private static func sortedChordPlacements(
        _ placements: [MeasureChordPlacement],
        meter: Meter,
        useSimpleLaneFractions: Bool
    ) -> [MeasureChordPlacement] {
        placements.enumerated()
            .sorted { lhs, rhs in
                let lhsPosition = useSimpleLaneFractions
                    ? simpleChordPlacementVisualFraction(lhs.element, meter: meter)
                    : chordPlacementStartFraction(lhs.element, meter: meter)
                let rhsPosition = useSimpleLaneFractions
                    ? simpleChordPlacementVisualFraction(rhs.element, meter: meter)
                    : chordPlacementStartFraction(rhs.element, meter: meter)

                if abs(lhsPosition - rhsPosition) > 0.0001 {
                    return lhsPosition < rhsPosition
                }

                return lhs.offset < rhs.offset
            }
            .map { $0.element }
    }

    private static func simpleChordPlacementVisualFraction(
        _ placement: MeasureChordPlacement,
        meter: Meter
    ) -> Double {
        if !placement.isRhythmMapped,
           let manualLaneFraction = placement.chordEvent.manualLaneFraction {
            return ChordEvent.clampedManualLaneFraction(manualLaneFraction)
        }

        return chordPlacementStartFraction(placement, meter: meter)
    }

    private static func chordPlacementStartFraction(
        _ placement: MeasureChordPlacement,
        meter: Meter
    ) -> Double {
        guard meter.measureLengthInWholeNotes > 0,
              let startOffset = placement.startPosition.startOffset(in: meter) else {
            return 0
        }

        return ChordEvent.clampedManualLaneFraction(startOffset / meter.measureLengthInWholeNotes)
    }

    private static func chordBandFrameByReservingInlineMeterChange(
        _ chordBandFrame: CGRect,
        meterChangeFrame: CGRect?,
        visualPolicy: VisualPolicy
    ) -> CGRect {
        guard let meterChangeFrame else {
            return chordBandFrame
        }

        let gap = visualPolicy.layoutStyle == .simpleChordSheet ? CGFloat(8) : CGFloat(6)
        let reservedMinX = min(
            chordBandFrame.maxX - 1,
            max(chordBandFrame.minX, meterChangeFrame.maxX + gap)
        )
        return CGRect(
            x: reservedMinX,
            y: chordBandFrame.minY,
            width: max(1, chordBandFrame.maxX - reservedMinX),
            height: chordBandFrame.height
        )
    }

    private static func resolvedRhythmSectionChordCollisions(
        in chordLayouts: [LeadSheetChordLayout],
        chordBandFrame: CGRect
    ) -> [LeadSheetChordLayout] {
        resolvedChordCollisions(
            in: chordLayouts,
            chordBandFrame: chordBandFrame,
            minimumGap: rhythmSectionChordMinimumFrameGap
        )
    }

    private static func rhythmSectionChordLayout(
        _ chordLayout: LeadSheetChordLayout,
        byMovingVisibleMinXTo proposedMinX: CGFloat,
        boundedBy chordBandFrame: CGRect
    ) -> LeadSheetChordLayout {
        let boundedMinX = min(
            max(chordBandFrame.minX + 1, proposedMinX),
            max(chordBandFrame.minX + 1, chordBandFrame.maxX - chordLayout.frame.width)
        )
        let deltaX = boundedMinX - chordLayout.frame.minX
        guard abs(deltaX) > 0.001 else {
            return chordLayout
        }

        var resolvedLayout = chordLayout
        resolvedLayout.frame = chordLayout.frame.offsetBy(dx: deltaX, dy: 0)
        resolvedLayout.fitFrame = chordLayout.fitFrame.offsetBy(dx: deltaX, dy: 0)
        return resolvedLayout
    }

    private static func resolvedSimpleChordCollisions(
        in chordLayouts: [LeadSheetChordLayout],
        chordBandFrame: CGRect
    ) -> [LeadSheetChordLayout] {
        // Fixed multi-slot rows already reserve a non-overlapping budget at
        // every guide. A typography preference must not move those anchors.
        if chordLayouts.count >= 3 { return chordLayouts }
        return resolvedChordCollisions(
            in: chordLayouts,
            chordBandFrame: chordBandFrame,
            minimumGap: simpleChordMinimumFrameGap
        )
    }

    private static func resolvedChordCollisions(
        in chordLayouts: [LeadSheetChordLayout],
        chordBandFrame: CGRect,
        minimumGap: CGFloat
    ) -> [LeadSheetChordLayout] {
        guard chordLayouts.count > 1 else { return chordLayouts }
        let hasCollision = zip(chordLayouts, chordLayouts.dropFirst()).contains { pair in
            pair.1.frame.minX < pair.0.frame.maxX + minimumGap - 0.001
        }
        guard hasCollision else { return chordLayouts }

        // Resolve the whole measure at once. Trimming only the previous/current
        // pair can repeatedly consume the final chord's width in a dense bar.
        let firstMinX = max(chordBandFrame.minX, chordLayouts[0].frame.minX)
        let availableWidth = max(1, chordBandFrame.maxX - firstMinX)
        let canKeepPreferredGap = availableWidth >= minimumGap * CGFloat(chordLayouts.count - 1) + CGFloat(chordLayouts.count)
        let fittedGap = canKeepPreferredGap
            ? minimumGap
            : min(minimumGap, max(1, availableWidth / (CGFloat(chordLayouts.count) * 12)))
        let gapWidth = fittedGap * CGFloat(chordLayouts.count - 1)
        let availableTextWidth = max(CGFloat(chordLayouts.count), chordBandFrame.maxX - firstMinX - gapWidth)
        let requestedWidths = chordLayouts.map { max(1, $0.frame.width) }
        let widthScale = min(1, availableTextWidth / max(1, requestedWidths.reduce(0, +)))
        let widths = requestedWidths.map { max(1, $0 * widthScale) }
        var remainingWidth = widths.reduce(0, +) + gapWidth
        var nextMinX = firstMinX
        var resolved = chordLayouts

        for index in resolved.indices {
            let latestStartX = chordBandFrame.maxX - remainingWidth
            let startX = min(max(nextMinX, chordLayouts[index].frame.minX), latestStartX)
            resolved[index].frame = CGRect(
                x: startX,
                y: chordLayouts[index].frame.minY,
                width: widths[index],
                height: chordLayouts[index].frame.height
            )
            nextMinX = startX + widths[index] + fittedGap
            remainingWidth -= widths[index] + fittedGap
        }

        for index in resolved.indices {
            let fitMaxX = resolved.indices.contains(index + 1)
                ? resolved[index + 1].frame.minX - fittedGap
                : chordBandFrame.maxX
            resolved[index].fitFrame = CGRect(
                x: resolved[index].frame.minX,
                y: chordLayouts[index].fitFrame.minY,
                width: max(resolved[index].frame.width, min(chordLayouts[index].fitFrame.width, fitMaxX - resolved[index].frame.minX)),
                height: chordLayouts[index].fitFrame.height
            )
            // snapGuideTarget deliberately stays on the original rhythm/beat.
        }
        return resolved
    }

    private static func simpleChordLayout(
        _ chordLayout: LeadSheetChordLayout,
        byMovingVisibleMinXTo proposedMinX: CGFloat,
        boundedBy chordBandFrame: CGRect
    ) -> LeadSheetChordLayout? {
        let resolvedWidth = min(chordLayout.frame.width, max(1, chordBandFrame.width))
        let maximumMinX = chordBandFrame.maxX - resolvedWidth
        guard proposedMinX <= maximumMinX + 0.001 else {
            return nil
        }

        let boundedMinX = max(chordBandFrame.minX, proposedMinX)
        let deltaX = boundedMinX - chordLayout.frame.minX
        guard abs(deltaX) > 0.001 else {
            return chordLayout
        }

        var resolvedLayout = chordLayout
        resolvedLayout.frame = CGRect(
            x: boundedMinX,
            y: chordLayout.frame.minY,
            width: resolvedWidth,
            height: chordLayout.frame.height
        )
        resolvedLayout.fitFrame = CGRect(
            x: chordLayout.fitFrame.minX + deltaX,
            y: chordLayout.fitFrame.minY,
            width: min(
                max(chordLayout.fitFrame.width, resolvedWidth),
                max(1, chordBandFrame.maxX - boundedMinX)
            ),
            height: chordLayout.fitFrame.height
        )
        return resolvedLayout
    }

    private static func redistributedTightSimpleChordPair(
        previous: LeadSheetChordLayout,
        current: LeadSheetChordLayout,
        minimumGap: CGFloat
    ) -> (previous: LeadSheetChordLayout, current: LeadSheetChordLayout)? {
        let tightGapTolerance: CGFloat = 0.5
        let currentGap = current.frame.minX - previous.frame.maxX
        guard currentGap <= minimumGap + tightGapTolerance else {
            return nil
        }

        let pairMinX = previous.frame.minX
        let pairMaxX = current.frame.maxX
        let availableWidth = pairMaxX - pairMinX - minimumGap
        guard availableWidth > 2 else {
            return nil
        }

        let previousDesiredWidth = desiredSimpleChordFrameWidth(for: previous)
        let currentDesiredWidth = desiredSimpleChordFrameWidth(for: current)
        guard previousDesiredWidth + currentDesiredWidth > availableWidth + 0.001 else {
            return nil
        }

        let targetWidths = weightedSimpleChordPairWidths(
            availableWidth: availableWidth,
            previousDesiredWidth: previousDesiredWidth,
            currentDesiredWidth: currentDesiredWidth
        )
        let redistributedPrevious = chordLayoutBySettingTrailingEdgeWidth(
            of: previous,
            width: targetWidths.previous
        )
        let redistributedCurrent = chordLayoutBySettingLeadingEdgeWidth(
            of: current,
            width: targetWidths.current
        )

        return (redistributedPrevious, redistributedCurrent)
    }

    private static func desiredSimpleChordFrameWidth(for chordLayout: LeadSheetChordLayout) -> CGFloat {
        let fontSize = preferredSimpleChordFontSize()
        let estimatedWidth = estimatedSimpleChordTextWidth(
            for: chordLayout.symbol,
            fallbackText: chordLayout.text,
            fontSize: fontSize
        ) + 2
        return max(estimatedWidth, chordLayout.fitFrame.height * 0.92, chordLayout.frame.width)
    }

    private static func weightedSimpleChordPairWidths(
        availableWidth: CGFloat,
        previousDesiredWidth: CGFloat,
        currentDesiredWidth: CGFloat
    ) -> (previous: CGFloat, current: CGFloat) {
        let totalDesiredWidth = max(1, previousDesiredWidth + currentDesiredWidth)
        let minimumWidth: CGFloat = min(18, max(1, availableWidth / 2))
        let minimumTotalWidth = minimumWidth * 2
        guard availableWidth > minimumTotalWidth else {
            let previousWidth = max(1, availableWidth * previousDesiredWidth / totalDesiredWidth)
            return (previousWidth, max(1, availableWidth - previousWidth))
        }

        let remainingWidth = availableWidth - minimumTotalWidth
        let previousDesiredRemainder = max(0, previousDesiredWidth - minimumWidth)
        let currentDesiredRemainder = max(0, currentDesiredWidth - minimumWidth)
        let totalDesiredRemainder = max(1, previousDesiredRemainder + currentDesiredRemainder)
        let previousWidth = minimumWidth
            + remainingWidth * previousDesiredRemainder / totalDesiredRemainder

        return (previousWidth, max(1, availableWidth - previousWidth))
    }

    private static func weightedSimpleChordCollisionReductions(
        collisionWidth: CGFloat,
        previousFrame: CGRect,
        currentFrame: CGRect
    ) -> (previous: CGFloat, current: CGFloat) {
        let previousCapacity = max(0, previousFrame.width - 1)
        let currentCapacity = max(0, currentFrame.width - 1)
        guard collisionWidth > 0, previousCapacity + currentCapacity > 0 else {
            return (0, 0)
        }

        let combinedWidth = max(1, previousFrame.width + currentFrame.width)
        var previousReduction = min(
            collisionWidth * previousFrame.width / combinedWidth,
            previousCapacity
        )
        var currentReduction = min(
            collisionWidth * currentFrame.width / combinedWidth,
            currentCapacity
        )
        var remainingCollision = max(0, collisionWidth - previousReduction - currentReduction)

        while remainingCollision > 0.001 {
            let previousRemainingCapacity = max(0, previousCapacity - previousReduction)
            let currentRemainingCapacity = max(0, currentCapacity - currentReduction)
            guard previousRemainingCapacity + currentRemainingCapacity > 0 else {
                break
            }

            if previousRemainingCapacity >= currentRemainingCapacity {
                let extraReduction = min(remainingCollision, previousRemainingCapacity)
                previousReduction += extraReduction
                remainingCollision -= extraReduction
            } else {
                let extraReduction = min(remainingCollision, currentRemainingCapacity)
                currentReduction += extraReduction
                remainingCollision -= extraReduction
            }
        }

        return (previousReduction, currentReduction)
    }

    private static func chordLayoutBySettingTrailingEdgeWidth(
        of chordLayout: LeadSheetChordLayout,
        width: CGFloat
    ) -> LeadSheetChordLayout {
        var resolvedLayout = chordLayout
        let resolvedWidth = max(1, width)
        resolvedLayout.frame = CGRect(
            x: resolvedLayout.frame.minX,
            y: resolvedLayout.frame.minY,
            width: resolvedWidth,
            height: resolvedLayout.frame.height
        )
        resolvedLayout.fitFrame = CGRect(
            x: resolvedLayout.fitFrame.minX,
            y: resolvedLayout.fitFrame.minY,
            width: resolvedWidth,
            height: resolvedLayout.fitFrame.height
        )
        return resolvedLayout
    }

    private static func chordLayoutBySettingLeadingEdgeWidth(
        of chordLayout: LeadSheetChordLayout,
        width: CGFloat
    ) -> LeadSheetChordLayout {
        var resolvedLayout = chordLayout
        let resolvedWidth = max(1, width)
        let resolvedMinX = resolvedLayout.frame.maxX - resolvedWidth
        resolvedLayout.frame = CGRect(
            x: resolvedMinX,
            y: resolvedLayout.frame.minY,
            width: resolvedWidth,
            height: resolvedLayout.frame.height
        )
        resolvedLayout.fitFrame = CGRect(
            x: resolvedMinX,
            y: resolvedLayout.fitFrame.minY,
            width: max(resolvedWidth, resolvedLayout.fitFrame.maxX - resolvedMinX),
            height: resolvedLayout.fitFrame.height
        )
        return resolvedLayout
    }

    private static func chordLayoutByReducingTrailingEdge(
        of chordLayout: LeadSheetChordLayout,
        by reduction: CGFloat
    ) -> LeadSheetChordLayout {
        guard reduction > 0 else {
            return chordLayout
        }

        var resolvedLayout = chordLayout
        let resolvedWidth = max(1, resolvedLayout.frame.width - reduction)
        resolvedLayout.frame = CGRect(
            x: resolvedLayout.frame.minX,
            y: resolvedLayout.frame.minY,
            width: resolvedWidth,
            height: resolvedLayout.frame.height
        )
        resolvedLayout.fitFrame = CGRect(
            x: resolvedLayout.fitFrame.minX,
            y: resolvedLayout.fitFrame.minY,
            width: max(
                resolvedWidth,
                min(resolvedLayout.fitFrame.width, resolvedLayout.frame.maxX - resolvedLayout.fitFrame.minX)
            ),
            height: resolvedLayout.fitFrame.height
        )
        return resolvedLayout
    }

    private static func chordLayoutByReducingLeadingEdge(
        of chordLayout: LeadSheetChordLayout,
        by reduction: CGFloat
    ) -> LeadSheetChordLayout {
        guard reduction > 0 else {
            return chordLayout
        }

        var resolvedLayout = chordLayout
        let resolvedMinX = min(
            resolvedLayout.frame.maxX - 1,
            resolvedLayout.frame.minX + reduction
        )
        let resolvedWidth = max(1, resolvedLayout.frame.maxX - resolvedMinX)
        let fitFrameMaxX = resolvedLayout.fitFrame.maxX
        resolvedLayout.frame = CGRect(
            x: resolvedMinX,
            y: resolvedLayout.frame.minY,
            width: resolvedWidth,
            height: resolvedLayout.frame.height
        )
        resolvedLayout.fitFrame = CGRect(
            x: resolvedMinX,
            y: resolvedLayout.fitFrame.minY,
            width: max(1, fitFrameMaxX - resolvedMinX),
            height: resolvedLayout.fitFrame.height
        )

        return resolvedLayout
    }

    private static func simpleChordFitFrame(
        for placement: MeasureChordPlacement,
        nextPlacement: MeasureChordPlacement?,
        meter: Meter,
        chordBandFrame: CGRect,
        minimumWidth: CGFloat
    ) -> CGRect {
        let measureLength = max(0.0001, meter.measureLengthInWholeNotes)
        let startFraction = simpleChordPlacementVisualFraction(placement, meter: meter)
        let nextFraction = nextPlacement.map { simpleChordPlacementVisualFraction($0, meter: meter) }
        let proposedEndFraction = nextFraction ?? 1
        let beatFraction = meter.beatUnitWholeNoteLength / measureLength
        let resolvedEndFraction = min(
            1,
            max(
                startFraction + 0.03,
                proposedEndFraction > startFraction
                    ? proposedEndFraction
                    : startFraction + beatFraction
            )
        )
        let endFraction = max(startFraction, resolvedEndFraction)
        let rawMinX = chordBandFrame.minX + chordBandFrame.width * CGFloat(startFraction)
        let boundedMinX = min(
            max(chordBandFrame.minX, rawMinX),
            max(chordBandFrame.minX, chordBandFrame.maxX - minimumWidth)
        )
        let rawMaxX = chordBandFrame.minX + chordBandFrame.width * CGFloat(endFraction)

        return CGRect(
            x: boundedMinX,
            y: chordBandFrame.minY,
            width: min(
                max(1, rawMaxX - boundedMinX, minimumWidth),
                max(1, chordBandFrame.maxX - boundedMinX)
            ),
            height: chordBandFrame.height
        )
    }

    private static func simpleChordFitFrame(
        startX: CGFloat,
        nextStartX: CGFloat?,
        chordBandFrame: CGRect,
        minimumWidth: CGFloat,
        minimumGap: CGFloat = simpleChordMinimumFrameGap
    ) -> CGRect {
        let boundedMinX = min(
            max(chordBandFrame.minX, startX),
            max(chordBandFrame.minX, chordBandFrame.maxX - minimumWidth)
        )
        let proposedMaxX = nextStartX.map {
            min(max($0 - minimumGap, boundedMinX + 1), chordBandFrame.maxX)
        } ?? chordBandFrame.maxX

        return CGRect(
            x: boundedMinX,
            y: chordBandFrame.minY,
            width: min(
                max(1, proposedMaxX - boundedMinX, minimumWidth),
                max(1, chordBandFrame.maxX - boundedMinX)
            ),
            height: chordBandFrame.height
        )
    }

    private static func simpleChordDisplayFrame(
        symbol: ChordSymbol?,
        text: String,
        fitFrame: CGRect,
        manualDisplayWidth: Double? = nil
    ) -> CGRect {
        let fontSize = preferredSimpleChordFontSize()
        let estimatedWidth = max(
            1,
            estimatedSimpleChordTextWidth(for: symbol, fallbackText: text, fontSize: fontSize) + 2
        )
        let defaultVisibleWidth = max(estimatedWidth, fitFrame.height * 0.92)
        let requestedVisibleWidth = manualDisplayWidth
            .map { CGFloat(ChordEvent.clampedManualDisplayWidth($0)) }
            ?? defaultVisibleWidth
        let visibleWidth = min(fitFrame.width, max(1, requestedVisibleWidth))

        return CGRect(
            x: fitFrame.minX,
            y: fitFrame.minY,
            width: max(1, visibleWidth),
            height: fitFrame.height
        )
    }

    private static func preferredSimpleChordFontSize() -> CGFloat {
        ChartTypographyResolver.simpleChordPrimaryFontSize
    }

    private static func estimatedSimpleChordTextWidth(
        for symbol: ChordSymbol?,
        fallbackText: String,
        fontSize: CGFloat
    ) -> CGFloat {
        guard let symbol else {
            return estimatedSimpleChordTextWidth(for: fallbackText, fontSize: fontSize)
        }

        let suffixFontSize = ChartTypographyResolver.simpleChordSuffixFontSize(primarySize: fontSize)
        return ChartTypographyResolver
            .estimatedChordTokenWidth(
                for: symbol,
                primaryFontSize: fontSize,
                suffixFontSize: suffixFontSize
            )
    }

    private static func maximumSimpleChordTextWidth(
        for chordEvent: ChordEvent,
        fontSize: CGFloat
    ) -> CGFloat {
        guard chordEvent.symbol.kind == .rooted else {
            return estimatedSimpleChordTextWidth(
                for: chordEvent.symbol,
                fallbackText: chordEvent.symbol.displayText,
                fontSize: fontSize
            )
        }

        // Simple Sheet does not draw a key signature, so a display-only key or
        // transposition change must not resize measures or move chord hit areas
        // and anchored ink. Reserve the widest reachable root/slash spelling
        // while keeping the visible chord frame sized to the spelling on screen.
        return (0..<12).flatMap { semitones -> [ChordSymbol] in
            let transposed = chordEvent.symbol.transposedForChartDisplay(by: semitones)
            return [
                transposed.spelledForChartDisplay(using: .flats),
                transposed.spelledForChartDisplay(using: .sharps)
            ]
        }
        .map { symbol in
            estimatedSimpleChordTextWidth(
                for: symbol,
                fallbackText: symbol.displayText,
                fontSize: fontSize
            )
        }
        .max() ?? 16
    }

    private static func estimatedSimpleChordTextWidth(
        for text: String,
        fontSize: CGFloat
    ) -> CGFloat {
        let parts = simpleChordTextParts(for: text)
        let rootBaseWidth = parts.root.reduce(CGFloat(0)) { partialWidth, character in
            partialWidth + estimatedChordCharacterWidth(character)
        }
        let suffixFontSize = ChartTypographyResolver.simpleChordSuffixFontSize(primarySize: fontSize)
        let suffixBaseWidth = parts.suffix.reduce(CGFloat(0)) { partialWidth, character in
            partialWidth + estimatedChordCharacterWidth(character)
        }
        let suffixGap = parts.suffix.isEmpty ? CGFloat(0) : ChartTypographyResolver.simpleChordTokenGapWidth
        let simpleChordFontWidthScale = ChartTypographyResolver.simpleChordEstimatedWidthScale
        return max(16, rootBaseWidth * (fontSize / 18) * simpleChordFontWidthScale)
            + suffixGap
            + suffixBaseWidth * (suffixFontSize / 18) * simpleChordFontWidthScale
    }

    private static func simpleChordTextParts(for text: String) -> (root: String, suffix: String) {
        guard let firstCharacter = text.first,
              "ABCDEFG".contains(firstCharacter) else {
            return (text, "")
        }

        var rootEnd = text.index(after: text.startIndex)
        if rootEnd < text.endIndex,
           ["b", "♭", "#", "♯"].contains(text[rootEnd]) {
            rootEnd = text.index(after: rootEnd)
        }

        return (
            String(text[..<rootEnd]),
            String(text[rootEnd...])
        )
    }

    private static func repeatMarkerLayouts(
        for measure: Measure,
        chart: Chart,
        staffFrame: CGRect
    ) -> [LeadSheetRepeatMarkerLayout] {
        let staffSpace = max(CGFloat(1), staffFrame.height / 4)
        let baselineMarkerWidth = chart.layoutStyle == .simpleChordSheet
            ? max(CGFloat(8), staffSpace * 0.95)
            : max(CGFloat(12), staffSpace * 1.6)
        let readabilityActive = chart.notationReadability != .standard || chart.repeatWings
        let metrics = LeadSheetRepeatReadabilityMetrics(chart: chart, staffHeight: staffFrame.height)
        let markerWidth = readabilityActive
            ? max(baselineMarkerWidth, metrics.horizontalExtent * 2)
            : baselineMarkerWidth

        return chart.roadmapObjects
            .filter { $0.type == .repeatSpan }
            .flatMap { roadmapObject -> [LeadSheetRepeatMarkerLayout] in
                var layouts: [LeadSheetRepeatMarkerLayout] = []
                if roadmapObject.startMeasureID == measure.id {
                    layouts.append(
                        repeatMarkerLayout(
                            for: roadmapObject,
                            edge: .leading,
                            centerX: staffFrame.minX,
                            staffFrame: staffFrame,
                            markerWidth: markerWidth,
                            verticalOutset: readabilityActive ? metrics.verticalOutset : 0,
                            boundarySeparation: readabilityActive ? metrics.separation : nil
                        )
                    )
                }

                if roadmapObject.endMeasureID == measure.id {
                    layouts.append(
                        repeatMarkerLayout(
                            for: roadmapObject,
                            edge: .trailing,
                            centerX: staffFrame.maxX,
                            staffFrame: staffFrame,
                            markerWidth: markerWidth,
                            verticalOutset: readabilityActive ? metrics.verticalOutset : 0,
                            boundarySeparation: readabilityActive ? metrics.separation : nil
                        )
                    )
                }

                return layouts
            }
    }

    private static func repeatMarkerLayout(
        for roadmapObject: RoadmapObject,
        edge: LeadSheetRepeatMarkerLayout.Edge,
        centerX: CGFloat,
        staffFrame: CGRect,
        markerWidth: CGFloat,
        verticalOutset: CGFloat,
        boundarySeparation: CGFloat?
    ) -> LeadSheetRepeatMarkerLayout {
        LeadSheetRepeatMarkerLayout(
            roadmapObjectID: roadmapObject.id,
            edge: edge,
            frame: CGRect(
                x: centerX - markerWidth / 2,
                y: staffFrame.minY,
                width: markerWidth,
                height: staffFrame.height
            ),
            verticalOutset: verticalOutset,
            boundarySeparation: boundarySeparation
        )
    }

    private static func cueTextLayouts(
        for measure: Measure,
        chart: Chart,
        measureFrame: CGRect,
        chordBandFrame: CGRect,
        staffFrame: CGRect,
        noteLayouts: [LeadSheetNoteLayout],
        maximumCueWidth: CGFloat? = nil
    ) -> [LeadSheetCueTextLayout] {
        let anchoredCues = chart.cueTexts.filter { $0.anchorMeasureID == measure.id }
        guard !anchoredCues.isEmpty else { return [] }
        var precedingTextHeight: CGFloat = 0
        let notationBottom = anchoredCues.contains { $0.position == .below }
            ? noteLayouts.reduce(staffFrame.maxY) { max($0, $1.paintedBounds(for: chart).maxY) }
            : staffFrame.maxY
        let measuredCues = anchoredCues
            .map { cueText in
                let defaultWidth = max(1, staffFrame.width - 12)
                let requestedWidth = cueText.horizontalPlacement?.wrapWidth.map { CGFloat($0) } ?? defaultWidth
                let width = min(max(1, requestedWidth), maximumCueWidth ?? requestedWidth)
                return (cueText, cueTextMetrics(for: cueText, chart: chart, maximumWidth: width), width)
            }
        let usesWrappedAboveLane = measuredCues.contains { $0.0.position == .above && $0.1.lineCount > 1 }
        return measuredCues.map { cueText, metrics, maximumWidth in
                let frame = cueTextFrame(
                    for: cueText,
                    textSize: metrics.size,
                    isWrapped: metrics.lineCount > 1 || (cueText.position == .above && usesWrappedAboveLane),
                    precedingTextHeight: precedingTextHeight,
                    measureFrame: measureFrame,
                    chordBandFrame: chordBandFrame,
                    staffFrame: staffFrame,
                    notationBottom: notationBottom,
                    maximumWidth: maximumWidth
                )
                precedingTextHeight += metrics.size.height + 3
                let beatFraction = cueText.beatFraction.map { CGFloat($0) }

                return LeadSheetCueTextLayout(
                    id: cueText.id,
                    text: cueText.text,
                    frame: frame,
                    hitFrame: frame.insetBy(dx: -6, dy: -5),
                    position: cueText.position,
                    emphasis: cueText.emphasis,
                    scale: CGFloat(cueText.scale),
                    beatFraction: beatFraction,
                    verticalOffset: CGFloat(cueText.verticalOffset),
                    formatting: cueText.formatting
                )
            }
    }

    private static func cueTextFrame(
        for cueText: CueText,
        textSize: CGSize,
        isWrapped: Bool,
        precedingTextHeight: CGFloat,
        measureFrame: CGRect,
        chordBandFrame: CGRect,
        staffFrame: CGRect,
        notationBottom: CGFloat,
        maximumWidth: CGFloat
    ) -> CGRect {
        let lineHeight = textSize.height
        let offset = precedingTextHeight
        let width = min(maximumWidth, textSize.width)
        let leadingWidth = cueText.horizontalPlacement == nil
            ? min(width, max(1, staffFrame.width - 8)) : width
        let defaultTextX = staffFrame.minX + 6
        let beatAnchoredTextX = (cueText.horizontalPlacement == nil ? cueText.beatFraction : nil).map { fraction in
            clampedCueTextX(
                staffFrame.minX + CGFloat(fraction) * staffFrame.width,
                width: width,
                staffFrame: staffFrame
            )
        }
        let leadingFrame = CGRect(
            x: measureFrame.minX + 4,
            y: staffFrame.minY,
            width: leadingWidth,
            height: lineHeight
        )
        let trailingFrame = CGRect(
            x: max(measureFrame.minX + 4, staffFrame.maxX - leadingWidth - 4),
            y: staffFrame.minY,
            width: leadingWidth,
            height: lineHeight
        )

        let baseFrame: CGRect
        switch cueText.position {
        case .above:
            let textX = beatAnchoredTextX ?? defaultTextX
            if isWrapped {
                // A multiline cue needs its own area above the chord lane;
                // expanding down through the lane would hide music or a
                // neighboring below cue. The page plan reserves this overhang.
                baseFrame = CGRect(
                    x: textX,
                    y: min(chordBandFrame.minY, staffFrame.minY) - lineHeight - 4 - offset,
                    width: width,
                    height: lineHeight
                )
            } else if chordBandFrame.intersects(staffFrame) {
                baseFrame = CGRect(
                    x: textX,
                    y: staffFrame.minY + 4 + offset,
                    width: width,
                    height: lineHeight
                )
            } else {
                baseFrame = CGRect(
                    x: textX,
                    y: chordBandFrame.maxY - lineHeight - 2 - offset,
                    width: width,
                    height: lineHeight
                )
            }
        case .below:
            baseFrame = CGRect(
                x: beatAnchoredTextX ?? defaultTextX,
                y: notationBottom + 5 + offset,
                width: width,
                height: lineHeight
            )
        case .leadingEdge:
            baseFrame = leadingFrame.offsetBy(dx: 0, dy: offset)
        case .trailingEdge:
            baseFrame = trailingFrame.offsetBy(dx: 0, dy: offset)
        }

        return baseFrame
    }

    private static func clampedCueTextX(_ proposedX: CGFloat, width: CGFloat, staffFrame: CGRect) -> CGFloat {
        let minimumX = staffFrame.minX + 4
        let maximumX = max(minimumX, staffFrame.maxX - width - 4)
        return min(max(proposedX, minimumX), maximumX)
    }

    private static func cueTextMetrics(
        for cueText: CueText, chart: Chart, maximumWidth: CGFloat
    ) -> (size: CGSize, lineCount: Int) {
        #if canImport(UIKit)
        return LeadSheetNotationRenderer(chart: chart).cueTextRenderMetrics(for: cueText, maximumWidth: maximumWidth)
        #else
        let fontSize = LeadSheetCueTextTypography.fontSize(
            layoutStyle: chart.layoutStyle, emphasis: cueText.emphasis, scale: CGFloat(cueText.scale)
        )
        let paragraphWidths = cueText.text.split(separator: "\n", omittingEmptySubsequences: false).map { paragraph in
            paragraph.reduce(CGFloat(0)) { $0 + estimatedCueTextCharacterWidth($1, fontSize: fontSize) }
        }
        let width = min(max(1, maximumWidth), max(1, ceil(paragraphWidths.max() ?? 0) + 1))
        let lineCount = max(1, paragraphWidths.reduce(0) { $0 + max(1, Int(ceil($1 / width))) })
        return (CGSize(width: width, height: ceil(fontSize * 1.2 * CGFloat(lineCount)) + 1), lineCount)
        #endif
    }

    private static func estimatedCueTextCharacterWidth(_ character: Character, fontSize: CGFloat) -> CGFloat {
        switch character {
        case "i", "l", "I", "1", ".", ",", "'", " ":
            return fontSize * 0.32
        case "m", "M", "w", "W":
            return fontSize * 0.9
        case "A"..."Z":
            return fontSize * 0.68
        default:
            return fontSize * 0.58
        }
    }

    private static func estimatedChordTextWidth(for text: String) -> CGFloat {
        let baseWidth = text.reduce(CGFloat(0)) { partialWidth, character in
            partialWidth + estimatedChordCharacterWidth(character)
        }
        return max(28, baseWidth + 12)
    }

    private static func estimatedChordCharacterWidth(_ character: Character) -> CGFloat {
        switch character {
        case "i", "l", "I", "1":
            return 5
        case "m", "M", "w", "W":
            return 15
        case "#", "♯", "b", "♭", "7", "9", "5", "6", "3":
            return 10
        case "0"..."8":
            return 9
        case "-", "+", "°", "ø", "/", "(", ")":
            return 7
        case "△", "Δ":
            return 13
        default:
            return 12
        }
    }

    private static func slashNoteheadSymbol(
        for headStyle: LeadSheetNoteLayout.HeadStyle
    ) -> NotationGlyphCatalog.Symbol {
        switch headStyle {
        case .whole:
            return .slashWholeNotehead
        case .half:
            return .slashHalfNotehead
        case .filled:
            return .slashNotehead
        }
    }

    private static func pitchedNoteheadSymbol(
        for headStyle: LeadSheetNoteLayout.HeadStyle
    ) -> NotationGlyphCatalog.Symbol {
        switch headStyle {
        case .whole:
            return .noteheadWhole
        case .half:
            return .noteheadHalf
        case .filled:
            return .noteheadBlack
        }
    }

    private static func noteheadFrame(
        for symbol: NotationGlyphCatalog.Symbol,
        centeredAt center: CGPoint,
        staffSpace: CGFloat,
        notationFont: NotationFontPreset,
        engravingPreset: EngravingPreset,
        fallbackSize: CGSize
    ) -> CGRect {
        guard let boundingBox = SmuflFontMetadataStore.metrics(
            for: symbol,
            in: notationFont
        )?.boundingBox else {
            return CGRect(
                x: center.x - fallbackSize.width / 2,
                y: center.y - fallbackSize.height / 2,
                width: fallbackSize.width,
                height: fallbackSize.height
            )
        }

        let scale = smuflScale(staffSpace: staffSpace, engravingPreset: engravingPreset)
        let centerPoint = boundingBox.center
        let minX = center.x + CGFloat(boundingBox.southWest.x - centerPoint.x) * scale
        let maxX = center.x + CGFloat(boundingBox.northEast.x - centerPoint.x) * scale
        let minY = center.y - CGFloat(boundingBox.northEast.y - centerPoint.y) * scale
        let maxY = center.y - CGFloat(boundingBox.southWest.y - centerPoint.y) * scale

        return CGRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY
        )
    }

    private static func stemAnchorPoint(
        for symbol: NotationGlyphCatalog.Symbol,
        centeredAt center: CGPoint,
        staffSpace: CGFloat,
        notationFont: NotationFontPreset,
        engravingPreset: EngravingPreset,
        stemGoesUp: Bool,
        fallback: CGPoint
    ) -> CGPoint {
        let anchorName = stemGoesUp ? "stemUpSE" : "stemDownNW"
        guard let metrics = SmuflFontMetadataStore.metrics(for: symbol, in: notationFont),
              let boundingBox = metrics.boundingBox,
              let anchor = metrics.anchor(named: anchorName) else {
            return fallback
        }

        let scale = smuflScale(staffSpace: staffSpace, engravingPreset: engravingPreset)
        let centerPoint = boundingBox.center
        return CGPoint(
            x: center.x + CGFloat(anchor.x - centerPoint.x) * scale,
            y: center.y - CGFloat(anchor.y - centerPoint.y) * scale
        )
    }

    private static func smuflScale(staffSpace: CGFloat, engravingPreset: EngravingPreset) -> CGFloat {
        staffSpace * CGFloat(engravingPreset.glyphScale)
    }

    private static func slashNoteLayouts(
        for measure: Measure,
        chart: Chart,
        meter: Meter,
        staffFrame: CGRect,
        staffLineYPositions: [CGFloat],
        systemSpacingResolution: SystemSpacingResolution
    ) -> [LeadSheetNoteLayout]? {
        guard let slots = measure.resolvedRhythmSlots(defaultMeter: meter),
              !slots.isEmpty else {
            return nil
        }

        let usableWidth = staffFrame.width - 16
        let slashCenterY = staffLineYPositions[2] + 1
        let stemBottomY = staffFrame.maxY + 10
        let staffSpace = staffLineYPositions[1] - staffLineYPositions[0]

        let baseLayouts = slots.enumerated().map { index, slot in
            let noteCenterX = slashAttackCenterX(
                for: slot,
                meter: meter,
                staffFrame: staffFrame,
                usableWidth: usableWidth
            )

            switch slot.duration {
            case .measureRepeat:
                return measureRepeatLayout(
                    staffFrame: staffFrame,
                    staffLineYPositions: staffLineYPositions
                )
            case .wholeRest:
                return wholeRestLayout(centerX: staffFrame.midX, staffLineYPositions: staffLineYPositions)
            case .halfRest:
                return halfRestLayout(centerX: noteCenterX, staffLineYPositions: staffLineYPositions)
            case .quarterRest:
                return quarterRestLayout(centerX: noteCenterX, staffLineYPositions: staffLineYPositions, chart: chart, systemSpacingResolution: systemSpacingResolution)
            case .dottedQuarterRest:
                return quarterRestLayout(
                    centerX: noteCenterX,
                    staffLineYPositions: staffLineYPositions,
                    chart: chart,
                    systemSpacingResolution: systemSpacingResolution,
                    isDotted: true
                )
            case .sixteenthRest:
                return sixteenthRestLayout(centerX: noteCenterX, staffLineYPositions: staffLineYPositions, chart: chart, systemSpacingResolution: systemSpacingResolution)
            case .eighthRest:
                return eighthRestLayout(centerX: noteCenterX, staffLineYPositions: staffLineYPositions, chart: chart, systemSpacingResolution: systemSpacingResolution)
            case .tiedContinuation:
                return quarterRestLayout(centerX: noteCenterX, staffLineYPositions: staffLineYPositions, chart: chart, systemSpacingResolution: systemSpacingResolution)
            default:
                let headStyle = headStyle(for: slot.duration)
                let noteheadSymbol = slashNoteheadSymbol(for: headStyle)
                let noteheadFrame = noteheadFrame(
                    for: noteheadSymbol,
                    centeredAt: CGPoint(x: noteCenterX, y: slashCenterY),
                    staffSpace: staffSpace,
                    notationFont: chart.notationFont,
                    engravingPreset: chart.engravingPreset,
                    fallbackSize: CGSize(width: 10, height: 16)
                )
                let fallbackStemStart = CGPoint(x: noteheadFrame.minX + 1, y: noteheadFrame.maxY - 2)
                let stemStart = slot.duration == .whole || slot.duration == .slash
                    ? nil
                    : stemAnchorPoint(
                        for: noteheadSymbol,
                        centeredAt: noteheadFrame.center,
                        staffSpace: staffSpace,
                        notationFont: chart.notationFont,
                        engravingPreset: chart.engravingPreset,
                        stemGoesUp: false,
                        fallback: fallbackStemStart
                    )
                let stemEnd = stemStart.map { CGPoint(x: $0.x, y: stemBottomY) }
                let beamEndPoint = beamEndPointForSlash(
                    at: index,
                    slots: slots,
                    chart: chart,
                    meter: meter,
                    slashCenterY: slashCenterY,
                    staffSpace: staffSpace,
                    stemBottomY: stemBottomY,
                    staffFrame: staffFrame,
                    usableWidth: usableWidth
                )
                let isBeamedFromPrevious = isSlashBeamableValueBeamedFromPrevious(
                    at: index,
                    slots: slots,
                    meter: meter
                )
                let resolvedFlagStyle: LeadSheetNoteLayout.FlagStyle
                if slot.duration == .sixteenth,
                   beamEndPoint != nil {
                    resolvedFlagStyle = .double
                } else if slot.duration == .sixteenth,
                          isBeamedFromPrevious {
                    resolvedFlagStyle = .secondaryBackward
                } else if slot.duration.isSlashBeamableValue,
                          beamEndPoint == nil,
                          !isBeamedFromPrevious {
                    resolvedFlagStyle = flagStyle(for: slot.duration)
                } else {
                    resolvedFlagStyle = .none
                }
                let dotFrame = dottedDuration(slot.duration)
                    ? CGRect(x: noteheadFrame.maxX + 3, y: noteheadFrame.midY - 1.5, width: 3, height: 3)
                    : nil

                return LeadSheetNoteLayout(
                    id: UUID(),
                    symbolStyle: .slash,
                    noteheadSymbol: noteheadSymbol,
                    noteheadFrame: noteheadFrame,
                    staffSpace: staffSpace,
                    headStyle: headStyle,
                    stemStart: stemStart,
                    stemEnd: stemEnd,
                    stemGoesUp: false,
                    flagStyle: resolvedFlagStyle,
                    dotFrame: dotFrame,
                    tieFrame: nil,
                    beamEndPoint: beamEndPoint
                )
            }
        }

        return layoutsByApplyingTieFrames(
            baseLayouts,
            slots: slots,
            tieOutSlotIndices: measure.rhythmMap?.tieOutSlotIndices ?? [],
            staffSpace: staffSpace
        )
    }

    private static func noteLayouts(
        for measure: Measure,
        chart: Chart,
        meter: Meter,
        staffFrame: CGRect,
        staffLineYPositions: [CGFloat],
        systemSpacingResolution: SystemSpacingResolution
    ) -> [LeadSheetNoteLayout]? {
        if chart.layoutStyle == .leadSheet,
           let pitchedLayouts = pitchedNoteLayouts(
            for: measure,
            chart: chart,
            meter: meter,
            staffFrame: staffFrame,
            staffLineYPositions: staffLineYPositions,
            systemSpacingResolution: systemSpacingResolution
           ) {
            return pitchedLayouts
        }

        return slashNoteLayouts(
            for: measure,
            chart: chart,
            meter: meter,
            staffFrame: staffFrame,
            staffLineYPositions: staffLineYPositions,
            systemSpacingResolution: systemSpacingResolution
        )
    }

    private static func pitchedNoteLayouts(
        for measure: Measure,
        chart: Chart,
        meter: Meter,
        staffFrame: CGRect,
        staffLineYPositions: [CGFloat],
        systemSpacingResolution: SystemSpacingResolution
    ) -> [LeadSheetNoteLayout]? {
        guard !measure.pitchedNoteEvents.isEmpty,
              let slots = measure.resolvedRhythmSlots(defaultMeter: meter),
              !slots.isEmpty,
              let fallbackLayouts = slashNoteLayouts(
                for: measure,
                chart: chart,
                meter: meter,
                staffFrame: staffFrame,
                staffLineYPositions: staffLineYPositions,
                systemSpacingResolution: systemSpacingResolution
              ) else {
            return nil
        }

        let pitchedEventsBySlot = Dictionary(
            grouping: measure.pitchedNoteEvents,
            by: \.rhythmSlotIndex
        ).compactMapValues(\.first)
        let usableWidth = staffFrame.width - 16
        let staffSpace = staffLineYPositions[1] - staffLineYPositions[0]

        let baseLayouts = slots.enumerated().map { index, slot in
            guard slot.duration.supportsPitchedLeadSheetNote,
                  let event = pitchedEventsBySlot[index] else {
                return fallbackLayouts[index]
            }

            let noteCenter = CGPoint(
                x: slashAttackCenterX(
                    for: slot,
                    meter: meter,
                    staffFrame: staffFrame,
                    usableWidth: usableWidth
                ),
                y: staffY(for: event.staffPosition, staffLineYPositions: staffLineYPositions)
            )
            let headStyle = headStyle(for: slot.duration)
            let noteheadSymbol = pitchedNoteheadSymbol(for: headStyle)
            let noteheadFrame = noteheadFrame(
                for: noteheadSymbol,
                centeredAt: noteCenter,
                staffSpace: staffSpace,
                notationFont: chart.notationFont,
                engravingPreset: chart.engravingPreset,
                fallbackSize: CGSize(width: 10, height: 9)
            )
            let stemGoesUp = event.staffPosition.staffStep >= 4
            let stemStart = slot.duration == .whole
                ? nil
                : stemAnchorPoint(
                    for: noteheadSymbol,
                    centeredAt: noteheadFrame.center,
                    staffSpace: staffSpace,
                    notationFont: chart.notationFont,
                    engravingPreset: chart.engravingPreset,
                    stemGoesUp: stemGoesUp,
                    fallback: CGPoint(
                        x: stemGoesUp ? noteheadFrame.maxX - 1 : noteheadFrame.minX + 1,
                        y: stemGoesUp ? noteheadFrame.minY + 2 : noteheadFrame.maxY - 2
                    )
                )
            let stemLength = staffSpace * 3.45
            let stemEnd = stemStart.map { start in
                CGPoint(
                    x: start.x,
                    y: stemGoesUp ? start.y - stemLength : start.y + stemLength
                )
            }
            let flagStyle: LeadSheetNoteLayout.FlagStyle = flagStyle(for: slot.duration)
            let dotFrame = dottedDuration(slot.duration)
                ? CGRect(x: noteheadFrame.maxX + 3, y: noteheadFrame.midY - 1.5, width: 3, height: 3)
                : nil

            return LeadSheetNoteLayout(
                id: event.id,
                symbolStyle: .pitchedNote,
                noteheadSymbol: noteheadSymbol,
                noteheadFrame: noteheadFrame,
                staffSpace: staffSpace,
                headStyle: headStyle,
                stemStart: stemStart,
                stemEnd: stemEnd,
                stemGoesUp: stemGoesUp,
                flagStyle: flagStyle,
                dotFrame: dotFrame,
                tieFrame: nil,
                beamEndPoint: nil
            )
        }

        return layoutsByApplyingTieFrames(
            baseLayouts,
            slots: slots,
            tieOutSlotIndices: measure.rhythmMap?.tieOutSlotIndices ?? [],
            staffSpace: staffSpace
        )
    }

    private static func staffY(
        for staffPosition: LeadSheetStaffPosition,
        staffLineYPositions: [CGFloat]
    ) -> CGFloat {
        staffLineYPositions[0] + CGFloat(staffPosition.staffStep) * (staffLineYPositions[1] - staffLineYPositions[0]) / 2
    }

    private static func beamEndPointForSlash(
        at index: Int,
        slots: [MeasureRhythmSlot],
        chart: Chart,
        meter: Meter,
        slashCenterY: CGFloat,
        staffSpace: CGFloat,
        stemBottomY: CGFloat,
        staffFrame: CGRect,
        usableWidth: CGFloat
    ) -> CGPoint? {
        guard slots[index].duration.isSlashBeamableValue,
              index + 1 < slots.count,
              slots[index + 1].duration.isSlashBeamableValue else {
            return nil
        }

        let currentStart = slots[index].startPosition.startOffset(in: meter) ?? 0
        let nextStart = slots[index + 1].startPosition.startOffset(in: meter) ?? 0
        guard abs((currentStart + slots[index].duration.wholeNoteLength(in: meter)) - nextStart) < 0.0001 else {
            return nil
        }
        guard RhythmRecognitionContextRules.allowsBeamAcrossBoundary(
            beforeValueAt: index + 1,
            in: slots.map(\.duration),
            meter: meter
        ) else {
            return nil
        }

        let nextCenterX = slashAttackCenterX(
            for: slots[index + 1],
            meter: meter,
            staffFrame: staffFrame,
            usableWidth: usableWidth
        )
        let nextNoteheadSymbol = slashNoteheadSymbol(for: headStyle(for: slots[index + 1].duration))
        let nextNoteheadFrame = noteheadFrame(
            for: nextNoteheadSymbol,
            centeredAt: CGPoint(x: nextCenterX, y: slashCenterY),
            staffSpace: staffSpace,
            notationFont: chart.notationFont,
            engravingPreset: chart.engravingPreset,
            fallbackSize: CGSize(width: 10, height: 16)
        )
        let nextStemStart = stemAnchorPoint(
            for: nextNoteheadSymbol,
            centeredAt: nextNoteheadFrame.center,
            staffSpace: staffSpace,
            notationFont: chart.notationFont,
            engravingPreset: chart.engravingPreset,
            stemGoesUp: false,
            fallback: CGPoint(x: nextNoteheadFrame.minX + 1, y: nextNoteheadFrame.maxY - 2)
        )
        return CGPoint(x: nextStemStart.x, y: stemBottomY)
    }

    private static func slashAttackCenterX(
        for slot: MeasureRhythmSlot,
        meter: Meter,
        staffFrame: CGRect,
        usableWidth: CGFloat
    ) -> CGFloat {
        beatAttackCenterX(
            startPosition: slot.startPosition,
            duration: slot.duration,
            meter: meter,
            staffFrame: staffFrame,
            usableWidth: usableWidth
        )
    }

    private static func beatAttackCenterX(
        startPosition: BeatPosition,
        duration: RhythmValue,
        meter: Meter,
        staffFrame: CGRect,
        usableWidth: CGFloat
    ) -> CGFloat {
        let startOffset = startPosition.startOffset(in: meter) ?? 0
        let attackLaneLength = slashAttackLaneLength(for: duration, meter: meter)
        let attackCenterOffset = min(
            meter.measureLengthInWholeNotes,
            startOffset + attackLaneLength / 2
        )
        let centerFraction = meter.measureLengthInWholeNotes > 0
            ? attackCenterOffset / meter.measureLengthInWholeNotes
            : 0
        return staffFrame.minX + 8 + usableWidth * CGFloat(centerFraction)
    }

    private static func slashAttackLaneLength(for duration: RhythmValue, meter: Meter) -> Double {
        let durationLength = max(0, duration.wholeNoteLength(in: meter))
        guard durationLength > 0 else {
            return meter.beatUnitWholeNoteLength
        }

        return min(durationLength, meter.beatUnitWholeNoteLength)
    }

    private static func isSlashBeamableValueBeamedFromPrevious(
        at index: Int,
        slots: [MeasureRhythmSlot],
        meter: Meter
    ) -> Bool {
        guard index > 0,
              slots[index].duration.isSlashBeamableValue,
              slots[index - 1].duration.isSlashBeamableValue,
              RhythmRecognitionContextRules.allowsBeamAcrossBoundary(
                beforeValueAt: index,
                in: slots.map(\.duration),
                meter: meter
              ) else {
            return false
        }

        let previousStart = slots[index - 1].startPosition.startOffset(in: meter) ?? 0
        let currentStart = slots[index].startPosition.startOffset(in: meter) ?? 0
        return abs((previousStart + slots[index - 1].duration.wholeNoteLength(in: meter)) - currentStart) < 0.0001
    }

    private static func layoutsByApplyingTieFrames(
        _ layouts: [LeadSheetNoteLayout],
        slots: [MeasureRhythmSlot],
        tieOutSlotIndices: Set<Int>,
        staffSpace: CGFloat
    ) -> [LeadSheetNoteLayout] {
        guard !tieOutSlotIndices.isEmpty else {
            return layouts
        }

        var updatedLayouts = layouts
        for index in tieOutSlotIndices {
            guard updatedLayouts.indices.contains(index),
                  updatedLayouts.indices.contains(index + 1),
                  slots.indices.contains(index),
                  slots.indices.contains(index + 1),
                  slots[index].duration.supportsPitchedLeadSheetNote,
                  slots[index + 1].duration.supportsPitchedLeadSheetNote,
                  let tieFrame = tieFrame(
                    from: updatedLayouts[index].noteheadFrame,
                    to: updatedLayouts[index + 1].noteheadFrame,
                    staffSpace: staffSpace
                  ) else {
                continue
            }

            updatedLayouts[index].tieFrame = tieFrame
        }

        return updatedLayouts
    }

    private static func tieFrame(
        from currentNoteheadFrame: CGRect,
        to nextNoteheadFrame: CGRect,
        staffSpace: CGFloat
    ) -> CGRect? {
        let startX = currentNoteheadFrame.maxX - min(CGFloat(2), staffSpace * 0.2)
        let endX = nextNoteheadFrame.minX + min(CGFloat(2), staffSpace * 0.2)
        guard endX > startX + max(CGFloat(8), staffSpace * 0.7) else {
            return nil
        }

        let tieHeight = max(CGFloat(6), staffSpace * 0.72)
        let endpointY = min(currentNoteheadFrame.minY, nextNoteheadFrame.minY) - max(CGFloat(2), staffSpace * 0.18)
        return CGRect(
            x: startX,
            y: endpointY - tieHeight,
            width: endX - startX,
            height: tieHeight
        )
    }

    private static func compactRestFrame(
        for symbol: NotationGlyphCatalog.Symbol,
        centerX: CGFloat,
        staffLineYPositions: [CGFloat],
        chart: Chart,
        systemSpacingResolution: SystemSpacingResolution,
        legacySize: CGSize
    ) -> CGRect? {
        let staffSpace = staffLineYPositions[1] - staffLineYPositions[0]
        // Displayed layouts share one continuous SMuFL rule at every slider
        // setting. Only historical source reconstruction keeps old estimates.
        guard systemSpacingResolution == .current else { return nil }
        let fallbackScale = staffSpace / 9.8
        return noteheadFrame(for: symbol,
            // The rest painter subtracts one point from this frame center.
            // Its actual glyph is therefore centered on the middle staff line.
            centeredAt: CGPoint(x: centerX, y: staffLineYPositions[2] + 1),
            staffSpace: staffSpace, notationFont: chart.notationFont,
            engravingPreset: chart.engravingPreset,
            fallbackSize: CGSize(width: legacySize.width * fallbackScale,
                height: legacySize.height * fallbackScale))
    }

    private static func wholeRestLayout(
        centerX: CGFloat,
        staffLineYPositions: [CGFloat]
    ) -> LeadSheetNoteLayout {
        let staffSpace = staffLineYPositions[1] - staffLineYPositions[0]
        let restFrame = CGRect(
            x: centerX - 9,
            y: staffLineYPositions[2] + 1,
            width: 18,
            height: 6
        )
        return LeadSheetNoteLayout(
            id: UUID(),
            symbolStyle: .wholeRest,
            noteheadSymbol: nil,
            noteheadFrame: restFrame,
            staffSpace: staffSpace,
            headStyle: .whole,
            stemStart: nil,
            stemEnd: nil,
            stemGoesUp: true,
            flagStyle: .none,
            dotFrame: nil,
            tieFrame: nil,
            beamEndPoint: nil
        )
    }

    private static func halfRestLayout(
        centerX: CGFloat,
        staffLineYPositions: [CGFloat]
    ) -> LeadSheetNoteLayout {
        let restFrame = CGRect(
            x: centerX - 9,
            y: staffLineYPositions[2] - 6,
            width: 18,
            height: 7
        )
        return LeadSheetNoteLayout(
            id: UUID(),
            symbolStyle: .halfRest,
            noteheadSymbol: nil,
            noteheadFrame: restFrame,
            staffSpace: staffLineYPositions[1] - staffLineYPositions[0],
            headStyle: .half,
            stemStart: nil,
            stemEnd: nil,
            stemGoesUp: true,
            flagStyle: .none,
            dotFrame: nil,
            tieFrame: nil,
            beamEndPoint: nil
        )
    }

    private static func quarterRestLayout(
        centerX: CGFloat,
        staffLineYPositions: [CGFloat],
        chart: Chart,
        systemSpacingResolution: SystemSpacingResolution,
        isDotted: Bool = false
    ) -> LeadSheetNoteLayout {
        let restFrame = compactRestFrame(for: .quarterRest, centerX: centerX,
            staffLineYPositions: staffLineYPositions, chart: chart,
            systemSpacingResolution: systemSpacingResolution,
            legacySize: CGSize(width: 14, height: 28)) ?? CGRect(
            x: centerX - 7,
            y: staffLineYPositions[1] - 1,
            width: 14,
            height: 28
        )
        return LeadSheetNoteLayout(
            id: UUID(),
            symbolStyle: .quarterRest,
            noteheadSymbol: nil,
            noteheadFrame: restFrame,
            staffSpace: staffLineYPositions[1] - staffLineYPositions[0],
            headStyle: .filled,
            stemStart: nil,
            stemEnd: nil,
            stemGoesUp: true,
            flagStyle: .none,
            dotFrame: isDotted
                ? CGRect(x: restFrame.maxX + 4, y: restFrame.midY - 1.5, width: 3, height: 3)
                : nil,
            tieFrame: nil,
            beamEndPoint: nil
        )
    }

    private static func eighthRestLayout(
        centerX: CGFloat,
        staffLineYPositions: [CGFloat],
        chart: Chart,
        systemSpacingResolution: SystemSpacingResolution
    ) -> LeadSheetNoteLayout {
        let restFrame = compactRestFrame(for: .eighthRest, centerX: centerX,
            staffLineYPositions: staffLineYPositions, chart: chart,
            systemSpacingResolution: systemSpacingResolution,
            legacySize: CGSize(width: 14, height: 24)) ?? CGRect(
            x: centerX - 7,
            y: staffLineYPositions[1] - 2,
            width: 14,
            height: 24
        )
        return LeadSheetNoteLayout(
            id: UUID(),
            symbolStyle: .eighthRest,
            noteheadSymbol: nil,
            noteheadFrame: restFrame,
            staffSpace: staffLineYPositions[1] - staffLineYPositions[0],
            headStyle: .filled,
            stemStart: nil,
            stemEnd: nil,
            stemGoesUp: true,
            flagStyle: .none,
            dotFrame: nil,
            tieFrame: nil,
            beamEndPoint: nil
        )
    }

    private static func sixteenthRestLayout(
        centerX: CGFloat,
        staffLineYPositions: [CGFloat],
        chart: Chart,
        systemSpacingResolution: SystemSpacingResolution
    ) -> LeadSheetNoteLayout {
        let restFrame = compactRestFrame(for: .sixteenthRest, centerX: centerX,
            staffLineYPositions: staffLineYPositions, chart: chart,
            systemSpacingResolution: systemSpacingResolution,
            legacySize: CGSize(width: 14, height: 24)) ?? CGRect(
            x: centerX - 7,
            y: staffLineYPositions[1] - 2,
            width: 14,
            height: 24
        )
        return LeadSheetNoteLayout(
            id: UUID(),
            symbolStyle: .sixteenthRest,
            noteheadSymbol: nil,
            noteheadFrame: restFrame,
            staffSpace: staffLineYPositions[1] - staffLineYPositions[0],
            headStyle: .filled,
            stemStart: nil,
            stemEnd: nil,
            stemGoesUp: true,
            flagStyle: .none,
            dotFrame: nil,
            tieFrame: nil,
            beamEndPoint: nil
        )
    }

    private static func measureRepeatLayout(
        staffFrame: CGRect,
        staffLineYPositions: [CGFloat]
    ) -> LeadSheetNoteLayout {
        let staffSpace = staffLineYPositions[1] - staffLineYPositions[0]
        let symbolWidth = max(staffSpace * 2.35, CGFloat(28))
        let symbolHeight = max(staffSpace * 1.65, CGFloat(18))
        let symbolFrame = CGRect(
            x: staffFrame.midX - symbolWidth / 2,
            y: staffLineYPositions[2] - symbolHeight / 2,
            width: symbolWidth,
            height: symbolHeight
        )

        return LeadSheetNoteLayout(
            id: UUID(),
            symbolStyle: .measureRepeat,
            noteheadSymbol: nil,
            noteheadFrame: symbolFrame,
            staffSpace: staffSpace,
            headStyle: .filled,
            stemStart: nil,
            stemEnd: nil,
            stemGoesUp: true,
            flagStyle: .none,
            dotFrame: nil,
            tieFrame: nil,
            beamEndPoint: nil
        )
    }

    private static func headStyle(for duration: RhythmValue) -> LeadSheetNoteLayout.HeadStyle {
        switch duration {
        case .whole, .wholeRest:
            return .whole
        case .half, .dottedHalf, .halfRest:
            return .half
        case .slash, .quarter, .dottedQuarter, .dottedEighth, .sixteenth, .eighth, .quarterRest,
             .dottedQuarterRest, .sixteenthRest, .eighthRest, .measureRepeat, .tiedContinuation:
            return .filled
        }
    }

    private static func dottedDuration(_ duration: RhythmValue) -> Bool {
        switch duration {
        case .dottedEighth, .dottedQuarter, .dottedQuarterRest, .dottedHalf:
            return true
        case .slash, .sixteenth, .sixteenthRest, .eighth, .eighthRest, .quarter, .quarterRest, .half, .halfRest,
             .whole, .wholeRest, .measureRepeat, .tiedContinuation:
            return false
        }
    }

    private static func flagStyle(for duration: RhythmValue) -> LeadSheetNoteLayout.FlagStyle {
        switch duration {
        case .sixteenth:
            return .double
        case .dottedEighth, .eighth:
            return .single
        case .slash, .sixteenthRest, .eighthRest, .quarter, .quarterRest, .dottedQuarterRest, .dottedQuarter,
             .half, .halfRest, .dottedHalf, .whole, .wholeRest, .measureRepeat, .tiedContinuation:
            return .none
        }
    }

    static func resolvedStyleNote(for chart: Chart) -> String? {
        if let explicitStyleNote = normalizedText(chart.styleNote), !explicitStyleNote.isEmpty {
            return explicitStyleNote
        }

        switch chart.measures.first?.beatGridPreset {
        case .swung:
            return "MED. SWING"
        case .eighthSubdivision:
            return "STRAIGHT 8THS"
        case .tripletSubdivision:
            return "TRIPLET FEEL"
        case .simple, .none:
            return nil
        }
    }

    private static func normalizedText(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}

extension LeadSheetPageLayout {
    var paperFrames: [CGRect] {
        pages.map(\.frame)
    }

    var paperEnvelope: CGRect {
        paperFrames.dropFirst().reduce(paperFrames.first ?? paperFrame) { partialFrame, frame in
            partialFrame.union(frame)
        }
    }

    func paperFrame(for system: LeadSheetSystemLayout) -> CGRect {
        paperFrame(forSystemID: system.id)
    }

    func paperFrame(forSystemID systemID: UUID) -> CGRect {
        pages.first { $0.systemIDs.contains(systemID) }?.frame ?? paperFrame
    }

    func paperFrame(containing point: CGPoint, hitSlop: CGFloat = 0) -> CGRect? {
        pages.first { page in
            page.frame.insetBy(dx: -hitSlop, dy: -hitSlop).contains(point)
        }?.frame
    }

    func containsPaper(_ point: CGPoint, hitSlop: CGFloat = 0) -> Bool {
        paperFrame(containing: point, hitSlop: hitSlop) != nil
    }

    func selectableNotes() -> [LeadSheetSelectableNote] {
        systems.flatMap { system in
            system.measures.flatMap { measure in
                guard let sourceMeasureID = measure.sourceMeasureID else {
                    return [LeadSheetSelectableNote]()
                }

                return measure.noteLayouts.enumerated().map { noteIndex, noteLayout in
                    LeadSheetSelectableNote(
                        selection: LeadSheetNoteSelection(
                            measureID: sourceMeasureID,
                            noteIndex: noteIndex
                        ),
                        noteLayout: noteLayout,
                        selectionFrame: noteLayout.selectionFrame,
                        selectionAnchor: noteLayout.selectionAnchor
                    )
                }
            }
        }
    }

    func noteSelection(in lassoFrame: CGRect) -> LeadSheetNoteSelection? {
        let normalizedLassoFrame = lassoFrame.standardized.insetBy(dx: -6, dy: -6)
        guard normalizedLassoFrame.width >= 8,
              normalizedLassoFrame.height >= 8 else {
            return nil
        }

        let lassoCenter = CGPoint(
            x: normalizedLassoFrame.midX,
            y: normalizedLassoFrame.midY
        )
        let candidates = selectableNotes().compactMap { note -> (score: CGFloat, note: LeadSheetSelectableNote)? in
            let containsAnchor = normalizedLassoFrame.contains(note.selectionAnchor)
            let intersectsFrame = normalizedLassoFrame.intersects(note.selectionFrame)
            guard containsAnchor || intersectsFrame else {
                return nil
            }

            let dx = note.selectionAnchor.x - lassoCenter.x
            let dy = note.selectionAnchor.y - lassoCenter.y
            let anchorDistance = sqrt(dx * dx + dy * dy)
            let intersectionPenalty: CGFloat = containsAnchor ? 0 : 1_000
            return (intersectionPenalty + anchorDistance, note)
        }

        return candidates.min { $0.score < $1.score }?.note.selection
    }
}

private extension RhythmValue {
    var isSlashBeamableValue: Bool {
        self == .eighth || self == .dottedEighth || self == .sixteenth
    }
}

extension LeadSheetNoteLayout {
    /// Paint bounds exclude the extra padding used by selection hit targets.
    func paintedBounds(for chart: Chart) -> CGRect {
        #if canImport(UIKit)
        return LeadSheetNotationRenderer(chart: chart).notePaintedBounds(self)
        #else
        let defaults = chart.notationFont.smuflEngravingDefaults
        let strokeScale: CGFloat = chart.engravingPreset == .compact ? 0.92 : (chart.engravingPreset == .bold ? 1.28 : 1)
        return paintedBounds(
            stemWidth: max(0.75, CGFloat(defaults.stemThickness) * staffSpace * strokeScale),
            beamThickness: max(2.5, CGFloat(defaults.beamThickness) * staffSpace * strokeScale),
            tieWidth: max(0.9, CGFloat(defaults.tieMidpointThickness) * staffSpace * strokeScale)
        ) { symbol, point, anchorName in
            guard let metrics = SmuflFontMetadataStore.metrics(for: symbol, in: chart.notationFont),
                  let box = metrics.boundingBox else { return nil }
            let anchor = anchorName.flatMap { metrics.anchor(named: $0) } ?? box.center
            let scale = self.staffSpace * CGFloat(chart.engravingPreset.glyphScale)
            return CGRect(
                x: point.x + CGFloat(box.southWest.x - anchor.x) * scale,
                y: point.y - CGFloat(box.northEast.y - anchor.y) * scale,
                width: CGFloat(box.width) * scale,
                height: CGFloat(box.height) * scale
            )
        }
        #endif
    }

    func paintedBounds(
        stemWidth: CGFloat, beamThickness: CGFloat, tieWidth: CGFloat,
        glyphBounds: (NotationGlyphCatalog.Symbol, CGPoint, String?) -> CGRect?
    ) -> CGRect {
        var symbol = noteheadSymbol
        var center = noteheadFrame.center
        switch symbolStyle {
        case .pitchedNote:
            if symbol == nil {
                symbol = headStyle == .whole ? .noteheadWhole : (headStyle == .half ? .noteheadHalf : .noteheadBlack)
            }
        case .slash:
            if symbol == nil {
                symbol = headStyle == .whole ? .slashWholeNotehead : (headStyle == .half ? .slashHalfNotehead : .slashNotehead)
            }
        case .wholeRest: symbol = .wholeRest
        case .halfRest: symbol = .halfRest
        case .quarterRest: symbol = .quarterRest; center.y -= 1
        case .eighthRest: symbol = .eighthRest; center.y -= 1
        case .sixteenthRest: symbol = .sixteenthRest; center.y -= 1
        case .measureRepeat: break
        }
        var bounds = symbol.flatMap { glyphBounds($0, center, nil) } ?? noteheadFrame
        if let stemStart, let stemEnd {
            bounds = bounds.union(CGRect.lineFrame(from: stemStart, to: stemEnd).insetBy(dx: -stemWidth / 2, dy: -stemWidth / 2))
            func beamBounds(from start: CGPoint, to end: CGPoint) -> CGRect {
                CGRect(
                    x: min(start.x, end.x), y: min(start.y, end.y),
                    width: abs(end.x - start.x), height: abs(end.y - start.y) + beamThickness
                )
            }
            let secondaryOffset = beamThickness * (stemGoesUp ? 1.75 : -1.75)
            if let beamEndPoint {
                bounds = bounds.union(beamBounds(from: stemEnd, to: beamEndPoint))
                if flagStyle == .double {
                    bounds = bounds.union(beamBounds(
                        from: CGPoint(x: stemEnd.x, y: stemEnd.y + secondaryOffset),
                        to: CGPoint(x: beamEndPoint.x, y: beamEndPoint.y + secondaryOffset)
                    ))
                }
            } else if flagStyle == .secondaryBackward {
                bounds = bounds.union(beamBounds(
                    from: CGPoint(x: stemEnd.x - staffSpace * 1.25, y: stemEnd.y + secondaryOffset),
                    to: CGPoint(x: stemEnd.x, y: stemEnd.y + secondaryOffset)
                ))
            } else if flagStyle != .none {
                let flag: NotationGlyphCatalog.Symbol = flagStyle == .double
                    ? (stemGoesUp ? .flag16thUp : .flag16thDown)
                    : (stemGoesUp ? .flag8thUp : .flag8thDown)
                if let flagBounds = glyphBounds(flag, stemEnd, stemGoesUp ? "stemUpNW" : "stemDownSW") {
                    bounds = bounds.union(flagBounds)
                }
            }
        }
        if let dotFrame, let dotBounds = glyphBounds(.augmentationDot, dotFrame.center, nil) {
            bounds = bounds.union(dotBounds)
        }
        if let tieFrame {
            bounds = bounds.union(tieFrame.insetBy(dx: -tieWidth / 2, dy: -tieWidth / 2))
        }
        return bounds
    }

    var selectionAnchor: CGPoint {
        noteheadFrame.center
    }

    var selectionFrame: CGRect {
        var frame = noteheadFrame.insetBy(dx: -8, dy: -8)

        if let stemStart,
           let stemEnd {
            frame = frame.union(CGRect.lineFrame(from: stemStart, to: stemEnd).insetBy(dx: -8, dy: -8))
        }

        if let dotFrame {
            frame = frame.union(dotFrame.insetBy(dx: -8, dy: -8))
        }

        if let tieFrame {
            frame = frame.union(tieFrame.insetBy(dx: -4, dy: -4))
        }

        return frame
    }
}

private struct PackedLeadSheetSystemPlan: Hashable {
    var id: UUID
    var leadingSignatureWidth: CGFloat
    var frameWidth: CGFloat
    var measures: [PackedLeadSheetMeasurePlan]

    var firstSourceMeasureID: UUID? {
        measures.compactMap(\.measure?.id).first
    }
}

private struct PackedLeadSheetMeasurePlan: Hashable {
    var measure: Measure?
    var chordInkTargetMeasureID: UUID?
    var width: CGFloat
    var paperStartFraction: Double? = nil
}

private struct LeadSheetEngravingMetrics {
    var measureWidthScale: CGFloat
    var systemHeight: CGFloat
    var systemSpacing: CGFloat
    var staffLineSpacing: CGFloat
    var chordBandHeight: CGFloat
    var firstSystemSignatureWidth: CGFloat
    var continuationSystemSignatureWidth: CGFloat
    var originalSystemHeight: CGFloat? = nil
    var customSimpleChordGridHeight: CGFloat? = nil
    var simpleChordTopInset: CGFloat = 24

    var simpleChordGridHeight: CGFloat {
        customSimpleChordGridHeight ?? min(76, max(56, (originalSystemHeight ?? systemHeight) - 46))
    }
}

private extension EngravingPreset {
    var layoutMetrics: LeadSheetEngravingMetrics {
        switch self {
        case .compact:
            return LeadSheetEngravingMetrics(
                measureWidthScale: 0.88,
                systemHeight: 124,
                systemSpacing: 18,
                staffLineSpacing: 9.8,
                chordBandHeight: 48,
                firstSystemSignatureWidth: 74,
                continuationSystemSignatureWidth: 16
            )
        case .balanced:
            return LeadSheetEngravingMetrics(
                measureWidthScale: 1,
                systemHeight: 132,
                systemSpacing: 22,
                staffLineSpacing: 10.5,
                chordBandHeight: 52,
                firstSystemSignatureWidth: 78,
                continuationSystemSignatureWidth: 18
            )
        case .wide:
            return LeadSheetEngravingMetrics(
                measureWidthScale: 1.18,
                systemHeight: 156,
                systemSpacing: 26,
                staffLineSpacing: 11.2,
                chordBandHeight: 56,
                firstSystemSignatureWidth: 82,
                continuationSystemSignatureWidth: 20
            )
        case .bold:
            return LeadSheetEngravingMetrics(
                measureWidthScale: 1.04,
                systemHeight: 137,
                systemSpacing: 24,
                staffLineSpacing: 10.8,
                chordBandHeight: 54,
                firstSystemSignatureWidth: 80,
                continuationSystemSignatureWidth: 18
            )
        }
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }

    static func lineFrame(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: max(1, abs(start.x - end.x)),
            height: max(1, abs(start.y - end.y))
        )
    }
}
