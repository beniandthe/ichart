import CoreGraphics
import Foundation
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
#endif

struct LeadSheetMeasureNumberLayout: Hashable, Identifiable {
    var measureID: UUID
    var number: Int
    var frame: CGRect

    var id: UUID { measureID }
    var text: String { String(number) }
}

/// Display-only labels in existing paper space. This policy never reserves
/// room, changes a staff/measure frame, or transforms saved handwriting.
enum LeadSheetMeasureNumberLayoutPolicy {
    private static let maximumMeasures = 2_048
    private static let maximumPageMeasures = 96
    private static let maximumPageObstacleFrames = 512
    private static let maximumSavedInkBytes = 2_000_000
    private static let maximumSavedInkStrokes = 2_048

    static func fontSize(for chart: Chart) -> CGFloat {
        9 * chart.notationReadability.navigationScale
    }

    static func layouts(
        for system: LeadSheetSystemLayout,
        chart: Chart,
        extraOccupiedFrames: [CGRect] = [],
        numberMap: [UUID: Int]? = nil,
        includesSystemObstacles: Bool = true
    ) -> [LeadSheetMeasureNumberLayout] {
        guard chart.showsMeasureNumbers,
              let paper = system.measureNumberPaperFrame,
              usable(paper), paper.width > 8, paper.height > 8 else { return [] }
        let numbers = numberMap ?? ChartMeasureNumberDisplay.numbers(in: chart)
        let fontSize = fontSize(for: chart)
        let height = ceil(fontSize * 1.5)
        var occupied = extraOccupiedFrames
        if includesSystemObstacles { occupied.append(contentsOf: occupiedFrames(for: system, chart: chart)) }
        occupied = occupied.filter(usable)
        var seen = Set<UUID>()
        var result: [LeadSheetMeasureNumberLayout] = []
        for measure in system.measures {
            guard let id = measure.sourceMeasureID,
                  let number = numbers[id],
                  usable(measure.staffFrame), usable(measure.chordBandFrame),
                  seen.insert(id).inserted else { continue }
            let text = String(number)
            let width = min(paper.width - 4, max(14, ceil(CGFloat(text.count) * fontSize * 0.8) + 5))
            guard height <= paper.height - 4 else { continue }
            let top = min(measure.staffFrame.minY, measure.chordBandFrame.minY)
            let desired = CGPoint(x: measure.staffFrame.minX + 4, y: top - height - 3)
            guard let frame = boundedLabelFrame(near: desired,
                size: CGSize(width: width, height: height), paper: paper, occupied: occupied) else { continue }
            result.append(.init(measureID: id, number: number, frame: frame))
            occupied.append(frame)
        }
        return result
    }

    /// One display-only pass after the final cue/annotation positions are
    /// resolved. All systems on the same paper share obstacles and already
    /// accepted labels; no row or writing geometry participates in this pass.
    static func preparing(_ pageLayout: LeadSheetPageLayout, chart: Chart) -> LeadSheetPageLayout {
        guard chart.showsMeasureNumbers else { return pageLayout }
        var result = pageLayout
        guard chart.measures.count <= maximumMeasures else {
            for index in result.systems.indices { result.systems[index].measureNumberLabels = [] }
            return result
        }
        let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
        let inkFrames = savedInkFrames(chart: chart, pageLayout: pageLayout)
        var paintedMeasureIDs = Set<UUID>()
        for page in pageLayout.pages {
            let indexes = pageLayout.systems.indices.filter { page.systemIDs.contains(pageLayout.systems[$0].id) }
            let pageSystems = indexes.map { pageLayout.systems[$0] }
            let pageMeasureCount = pageSystems.reduce(0) { $0 + $1.measures.count }
            let obstacleCount = pageSystems.reduce(0) { count, system in
                count + system.endingLayouts.count + system.roadmapMarkerLayouts.count
                    + system.keySignatureLayouts.count + 5 + system.measures.reduce(0) { count, measure in
                        count + 2 + measure.cueTextLayouts.count + measure.repeatMarkerLayouts.count
                            + measure.noteLayouts.count + measure.chordLayouts.count
                    }
            }
            let pageInk = inkFrames.filter { $0.intersects(page.frame) }
            guard pageMeasureCount <= maximumPageMeasures,
                  obstacleCount + pageInk.count + chart.freeInkArticulations.count <= maximumPageObstacleFrames else {
                for index in indexes { result.systems[index].measureNumberLabels = [] }
                continue
            }
            var occupied = pageSystems.flatMap { occupiedFrames(for: $0, chart: chart) }
            if page.includesHeader { occupied.append(pageLayout.header.frame) }
            occupied.append(contentsOf: pageInk)
            for mark in chart.freeInkArticulations {
                if let target = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: pageLayout),
                   target.markFrame.intersects(page.frame) { occupied.append(target.markFrame) }
            }
            for index in indexes {
                result.systems[index].measureNumberPaperFrame = page.frame
                let labels = layouts(for: result.systems[index], chart: chart, extraOccupiedFrames: occupied,
                    numberMap: numbers, includesSystemObstacles: false).filter {
                        paintedMeasureIDs.insert($0.measureID).inserted
                    }
                result.systems[index].measureNumberLabels = labels
                occupied.append(contentsOf: labels.map(\.frame))
            }
        }
        return result
    }

    private static func occupiedFrames(for system: LeadSheetSystemLayout, chart: Chart) -> [CGRect] {
        var frames = system.endingLayouts.map(\.occupiedFrame)
        frames.append(contentsOf: system.roadmapMarkerLayouts.map {
            LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: $0)
        })
        frames.append(contentsOf: [system.sectionTextFrame, system.roadmapTextFrame,
            system.timeSignatureFrame, system.clefFrame, system.keyTextFrame].compactMap { $0 })
        frames.append(contentsOf: system.keySignatureLayouts.map(\.frame))
        for measure in system.measures {
            // Protect staff/ruling even where there are no noteheads.
            frames.append(measure.staffFrame)
            frames.append(contentsOf: measure.cueTextLayouts.map(\.frame))
            frames.append(contentsOf: measure.repeatMarkerLayouts.map(\.occupiedFrame))
            frames.append(contentsOf: measure.noteLayouts.map { $0.paintedBounds(for: chart) })
            #if canImport(UIKit)
            let renderer = LeadSheetNotationRenderer(chart: chart)
            frames.append(contentsOf: measure.chordLayouts.map { renderer.chordPaintedBounds(for: $0) })
            #else
            frames.append(contentsOf: measure.chordLayouts.map(\.frame))
            #endif
            if let meter = measure.meterChangeFrame { frames.append(meter) }
        }
        return frames.filter(usable)
    }

    private static func savedInkFrames(chart: Chart, pageLayout: LeadSheetPageLayout) -> [CGRect] {
        #if canImport(UIKit) && canImport(PencilKit)
        let allData = [chart.pageHandwrittenNotationData, chart.pageHandwrittenChordData,
            chart.pageHandwrittenHeaderData] + chart.measures.map(\.handwrittenRhythmicNotationData)
        var byteCount = 0
        for data in allData.compactMap({ $0 }) {
            guard data.count <= maximumSavedInkBytes - byteCount else { return pageLayout.pages.map(\.frame) }
            byteCount += data.count
        }
        var frames: [CGRect] = []
        var strokeCount = 0
        var exceedsBudget = false
        func append(_ data: Data?, source: PersistentInkCoordinateSpace?,
                    frame: CGRect, target: PersistentInkCoordinateSpace? = nil) {
            guard !exceedsBudget, let data, !data.isEmpty else { return }
            guard let raw = try? PKDrawing(data: data) else { frames.append(frame); return }
            guard raw.strokes.count <= maximumSavedInkStrokes - strokeCount else {
                exceedsBudget = true; return
            }
            strokeCount += raw.strokes.count
            let drawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                sourceCoordinateSpace: source,
                targetCoordinateSpace: target ?? LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: frame))
            frames.append(contentsOf: drawing.strokes.map {
                $0.renderBounds.offsetBy(dx: frame.minX, dy: frame.minY)
            })
        }
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: pageLayout)
        append(chart.pageHandwrittenNotationData,
            source: LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                chart.pageHandwrittenNotationCoordinateSpace, chart: chart), frame: pageFrame,
            target: LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: pageLayout, relativeTo: pageFrame))
        append(chart.pageHandwrittenChordData, source: chart.pageHandwrittenChordCoordinateSpace,
            frame: LeadSheetActiveInkScope.chordWritingFrame(for: pageLayout))
        append(chart.pageHandwrittenHeaderData, source: chart.pageHandwrittenHeaderCoordinateSpace,
            frame: pageLayout.header.handwrittenFrame)
        for measure in pageLayout.systems.flatMap(\.measures) {
            guard let id = measure.sourceMeasureID, let source = chart.measure(id: id) else { continue }
            append(source.handwrittenRhythmicNotationData, source: source.handwrittenRhythmicNotationCoordinateSpace,
                frame: LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: measure))
        }
        return exceedsBudget ? pageLayout.pages.map(\.frame) : frames.filter(usable)
        #else
        // Portable builds cannot prove opaque archive placement. Keep labels
        // off any paper with saved ink rather than claiming clear space.
        if chart.pageHandwrittenNotationData?.isEmpty == false || chart.pageHandwrittenChordData?.isEmpty == false
            || chart.pageHandwrittenHeaderData?.isEmpty == false
            || chart.measures.contains(where: { $0.handwrittenRhythmicNotationData?.isEmpty == false }) {
            return pageLayout.pages.map(\.frame)
        }
        return []
        #endif
    }

    private static func boundedLabelFrame(
        near desired: CGPoint,
        size: CGSize,
        paper: CGRect,
        occupied: [CGRect]
    ) -> CGRect? {
        // Ordinary endings/labels may already occupy the nearest lane. Move
        // only the number within a small local area; never move musical rows
        // or send a number to a distant empty part of the document.
        let horizontalOffsets: [CGFloat] = [0, 18, -10]
        let verticalOffsets: [CGFloat] = [0, -6, -12, -18, -24, -30, -36, 6, 12, 18]
        var best: (frame: CGRect, overlap: CGFloat, distance: CGFloat)?
        for dx in horizontalOffsets {
            for dy in verticalOffsets {
                let x = min(paper.maxX - size.width - 2, max(paper.minX + 2, desired.x + dx))
                let y = min(paper.maxY - size.height - 2, max(paper.minY + 2, desired.y + dy))
                guard abs(x - desired.x) <= 18, y - desired.y >= -36, y - desired.y <= 18 else { continue }
                let candidate = CGRect(origin: CGPoint(x: x, y: y), size: size)
                let overlap = occupied.reduce(CGFloat.zero) { total, obstacle in
                    let intersection = candidate.intersection(obstacle.insetBy(dx: -2, dy: -2))
                    return total + (intersection.isNull ? 0 : intersection.width * intersection.height)
                }
                let deltaX = x - desired.x
                let deltaY = y - desired.y
                let distance = deltaX * deltaX + deltaY * deltaY
                if best == nil || overlap < best!.overlap
                    || (overlap == best!.overlap && distance < best!.distance) {
                    best = (candidate, overlap, distance)
                }
            }
        }
        // Crowded authored content wins. Keep its ordinal for references,
        // but omit a label when there is no clear local place on its paper.
        guard let best, best.overlap == 0 else { return nil }
        return best.frame
    }

    private static func usable(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite
            && frame.minX.isFinite && frame.minY.isFinite
            && frame.maxX.isFinite && frame.maxY.isFinite
            && frame.width > 0 && frame.height > 0
    }
}
