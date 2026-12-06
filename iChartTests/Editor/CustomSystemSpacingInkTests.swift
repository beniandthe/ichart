#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class CustomSystemSpacingInkTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testSamePresetStaffHeightChangeIsDetectedButTranslationPaginationAndWidthAreNot() throws {
        let ids = [UUID(), UUID()]
        let source = try space(ids: ids, heights: [48, 48], tops: [150, 300])
        let compressed = try space(ids: ids, heights: [30, 30], tops: [120, 220])
        XCTAssertTrue(changes(source, compressed))
        XCTAssertTrue(changes(compressed, source))
        XCTAssertFalse(changes(source, source))
        let moved = try space(ids: ids, heights: [48, 48], tops: [215, 1_260])
        XCTAssertFalse(changes(source, moved), "A row gap or page move is not a staff pitch-scale change")
        var wider = source
        wider.measureAnchors?[0].staffFrame?.width += 80
        wider.measureAnchors?[0].frame.width += 80
        XCTAssertFalse(changes(source, wider))
        var preset = source
        preset.engravingPreset = .compact
        XCTAssertTrue(changes(source, preset), "Preserve the existing engraving-preset contract")
    }

    func testMissingAmbiguousAndInvalidStaffEvidenceDoesNotInventACustomScaleChange() throws {
        let ids = [UUID(), UUID()]
        let source = try space(ids: ids, heights: [48, 48], tops: [150, 300])
        let compressed = try space(ids: ids, heights: [30, 30], tops: [120, 220])
        var noPreset = source
        noPreset.engravingPreset = nil
        XCTAssertFalse(changes(noPreset, compressed))
        var legacy = source
        legacy.measureAnchors?[1].staffFrame = nil
        XCTAssertFalse(changes(legacy, compressed))
        XCTAssertFalse(changes(compressed, legacy))
        var duplicate = source
        duplicate.measureAnchors?.append(try XCTUnwrap(source.measureAnchors?.first))
        XCTAssertFalse(changes(duplicate, compressed))
        XCTAssertFalse(changes(compressed, duplicate))
        var invalid = compressed
        invalid.measureAnchors?[1].staffFrame?.height = .nan
        XCTAssertFalse(changes(source, invalid))
        var invalidWritingFrame = compressed
        invalidWritingFrame.measureAnchors?[1].frame.height = 0
        XCTAssertFalse(changes(source, invalidWritingFrame))
        let unrelated = try space(ids: [UUID()], heights: [24], tops: [150])
        XCTAssertFalse(changes(source, unrelated))
    }

    func testCompressionAndRepaginationKeepConnectedStaffInkAtTheSamePitchWithoutRewritingSource() throws {
        var chart = try chart(style: .rhythmSectionSheet)
        chart.setCustomSystemSpacingScale(1.5)
        let source = try geometry(chart)
        let sourceMeasures = measureMap(source.layout)
        var strokes: [PKStroke] = []
        var owners: [UUID] = []
        for measure in chart.measures {
            let rendered = try XCTUnwrap(sourceMeasures[measure.id])
            let staff = try XCTUnwrap(source.space.measureAnchors?.first { $0.measureID == measure.id }?.staffFrame?.rect)
            let chord = try XCTUnwrap(source.space.chordAnchors?.first { $0.measureID == measure.id }?.frame.rect)
            let spacing = try staffSpacing(rendered, in: source.layout)
            let x = chord.midX
            let y = staff.minY + 1.5 * spacing
            let seed = UInt32(strokes.count + 1)
            strokes.append(stroke([CGPoint(x: x, y: y), CGPoint(x: x + 5, y: y - 1),
                CGPoint(x: x + 7, y: y + 1), CGPoint(x: x, y: y)], seed: seed))
            strokes.append(stroke([CGPoint(x: x + 7, y: y),
                CGPoint(x: x + 7, y: y - spacing)], seed: seed + 1))
            owners.append(contentsOf: [measure.id, measure.id])
        }
        let paper = stroke([CGPoint(x: 20, y: 16), CGPoint(x: 34, y: 16)], seed: 9_999)
        let original = PKDrawing(strokes: strokes + [paper])
        let archive = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: original))
        chart.pageHandwrittenNotationData = archive
        chart.pageHandwrittenNotationCoordinateSpace = source.space
        chart.setCustomSystemSpacingScale(0.55)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(chart))
        let target = try geometry(reopened)
        XCTAssertGreaterThan(source.layout.pages.count, target.layout.pages.count,
            "The fixture must exercise a real page reassignment")
        XCTAssertTrue(changes(source.space, target.space))
        let projected = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            from: reopened.pageHandwrittenNotationData, sourceCoordinateSpace: source.space,
            targetCoordinateSpace: target.space))
        XCTAssertEqual(projected.strokes.count, original.strokes.count)
        let targets = measureMap(target.layout)
        for (index, id) in owners.enumerated() {
            let beforeMeasure = try XCTUnwrap(sourceMeasures[id])
            let afterMeasure = try XCTUnwrap(targets[id])
            let beforeStaff = beforeMeasure.staffFrame.insetBy(dx: 0, dy: 2)
                .offsetBy(dx: -source.frame.minX, dy: -source.frame.minY)
            let afterStaff = afterMeasure.staffFrame.insetBy(dx: 0, dy: 2)
                .offsetBy(dx: -target.frame.minX, dy: -target.frame.minY)
            let beforeSpacing = try staffSpacing(beforeMeasure, in: source.layout)
            let afterSpacing = try staffSpacing(afterMeasure, in: target.layout)
            let before = original.strokes[index]
            let after = projected.strokes[index]
            XCTAssertEqual(after.randomSeed, before.randomSeed)
            XCTAssertEqual(after.path.count, before.path.count)
            if index % 2 == 1 {
                XCTAssertEqual(after.transform, projected.strokes[index - 1].transform,
                    "The connected notehead and stem must move together")
            }
            for (point, moved) in zip(before.path, after.path) {
                let a = point.location.applying(before.transform)
                let b = moved.location.applying(after.transform)
                XCTAssertEqual((b.x - afterStaff.minX) / afterStaff.width,
                    (a.x - beforeStaff.minX) / beforeStaff.width, accuracy: 0.002)
                XCTAssertEqual((b.y - afterStaff.minY) / afterSpacing,
                    (a.y - beforeStaff.minY) / beforeSpacing, accuracy: 0.002,
                    "A staff-intersecting mark below a chord must scale with staff pitch, not translate with the glyph")
            }
        }
        assertPoints(try XCTUnwrap(projected.strokes.last), equalTo: paper)
        XCTAssertEqual(reopened.pageHandwrittenNotationData, archive)
        XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, source.space)
        XCTAssertEqual(reopened.measures.map(\.chordEvents), chart.measures.map(\.chordEvents))
    }

    func testInkBelowAChordKeepsItsGlyphOffsetAcrossCustomCompressionAndReopenInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try chart(style: style)
            chart.setCustomSystemSpacingScale(1.5)
            let source = try geometry(chart)
            let owner = chart.measures[chart.measures.count - 2].id
            let oldChord = try XCTUnwrap(source.space.chordAnchors?.first { $0.measureID == owner })
            let frame = oldChord.frame.rect
            let oldStaff = source.space.measureAnchors?.first { $0.measureID == owner }?.staffFrame?.rect
            let gap = oldStaff.map { $0.minY - frame.maxY } ?? 12
            XCTAssertGreaterThan(gap, 3, "The fixture needs an isolated mark between chord and staff")
            let y = frame.maxY + min(5, gap / 2)
            let mark = stroke([CGPoint(x: frame.midX - 2, y: y),
                CGPoint(x: frame.midX + 2, y: y + 1)], seed: 700)
            let original = PKDrawing(strokes: [mark])
            let archive = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: original))
            chart.pageHandwrittenNotationData = archive
            chart.pageHandwrittenNotationCoordinateSpace = source.space
            chart.setCustomSystemSpacingScale(0.55)
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(chart))
            let target = try geometry(reopened)
            let newChord = try XCTUnwrap(target.space.chordAnchors?.first { $0.chordID == oldChord.chordID })
            let projected = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                from: reopened.pageHandwrittenNotationData, sourceCoordinateSpace: source.space,
                targetCoordinateSpace: target.space))
            let moved = try XCTUnwrap(projected.strokes.first)
            XCTAssertEqual(projected.strokes.count, 1)
            XCTAssertEqual(moved.randomSeed, mark.randomSeed)
            for (point, movedPoint) in zip(mark.path, moved.path) {
                let a = point.location.applying(mark.transform)
                let b = movedPoint.location.applying(moved.transform)
                XCTAssertEqual(b.x - newChord.frame.rect.minX, a.x - frame.minX, accuracy: 0.01)
                XCTAssertEqual(b.y - newChord.frame.rect.maxY, a.y - frame.maxY, accuracy: 0.01)
            }
            XCTAssertEqual(reopened.pageHandwrittenNotationData, archive)
            XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, source.space)
        }
    }

    private struct Geometry {
        let layout: LeadSheetPageLayout
        let frame: CGRect
        let space: PersistentInkCoordinateSpace
    }

    private func chart(style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic custom spacing ink", measureCount: 16, layoutStyle: style)
        let spacing = try XCTUnwrap(chart.systems.first?.spacingMode)
        chart.systems = chart.measures.enumerated().map { index, measure in
            ChartSystem(id: UUID(), index: index, spacingMode: spacing, lineBreakRule: .forced, measures: [measure])
        }
        for id in chart.measures.map(\.id) {
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7", to: id, atFraction: 0.35))
        }
        return chart
    }

    private func geometry(_ chart: Chart) throws -> Geometry {
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        return Geometry(layout: layout, frame: frame,
            space: try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: layout, relativeTo: frame)))
    }

    private func measureMap(_ layout: LeadSheetPageLayout) -> [UUID: LeadSheetMeasureLayout] {
        Dictionary(layout.systems.flatMap(\.measures).compactMap { measure in
            measure.sourceMeasureID.map { ($0, measure) }
        }, uniquingKeysWith: { first, _ in first })
    }

    private func staffSpacing(_ measure: LeadSheetMeasureLayout, in layout: LeadSheetPageLayout) throws -> CGFloat {
        let row = try XCTUnwrap(layout.systems.first { $0.measures.contains { $0.id == measure.id } })
        XCTAssertEqual(row.staffLineYPositions.count, 5)
        return row.staffLineYPositions[1] - row.staffLineYPositions[0]
    }

    private func space(ids: [UUID], heights: [CGFloat], tops: [CGFloat]) throws -> PersistentInkCoordinateSpace {
        let anchors = try ids.indices.map { index in
            try XCTUnwrap(PersistentInkMeasureAnchor(measureID: ids[index],
                frame: CGRect(x: 40, y: tops[index] - 60, width: 240, height: heights[index] + 70),
                staffFrame: CGRect(x: 40, y: tops[index], width: 240, height: heights[index])))
        }
        return PersistentInkCoordinateSpace(width: 800, height: 2_200,
            measureAnchors: anchors, engravingPreset: .balanced)
    }

    private func changes(_ source: PersistentInkCoordinateSpace, _ target: PersistentInkCoordinateSpace) -> Bool {
        LeadSheetPersistentInkCoordinateSpacePolicy.changesStaffEngraving(from: source, to: target)
    }

    private func stroke(_ points: [CGPoint], seed: UInt32) -> PKStroke {
        let samples = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 1.5, height: 1.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: samples, creationDate: Date(timeIntervalSinceReferenceDate: 100)),
            transform: .identity, mask: nil, randomSeed: seed)
    }

    private func assertPoints(_ actual: PKStroke, equalTo expected: PKStroke,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.randomSeed, expected.randomSeed, file: file, line: line)
        XCTAssertEqual(actual.path.count, expected.path.count, file: file, line: line)
        for (a, b) in zip(actual.path, expected.path) {
            let point = a.location.applying(actual.transform)
            let original = b.location.applying(expected.transform)
            XCTAssertEqual(point.x, original.x, accuracy: 0.01, file: file, line: line)
            XCTAssertEqual(point.y, original.y, accuracy: 0.01, file: file, line: line)
        }
    }
}
#endif
