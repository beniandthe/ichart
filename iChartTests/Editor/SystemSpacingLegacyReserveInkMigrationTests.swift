import CoreGraphics
import Foundation
import XCTest
#if canImport(UIKit) && canImport(PencilKit)
import UIKit
import PencilKit
#endif
@testable import iChart

final class SystemSpacingLegacyReserveInkMigrationTests: XCTestCase {
    func testOneHistoricalProfileRecoversReservedRowsAfterPackingAndAppearanceChanges() throws {
        for preset in EngravingPreset.allCases {
            var (chart, source) = try fixture()
            chart.engravingPreset = preset
            chart.setCustomSystemSpacingScale(0.85)
            let before = chart
            let recovered = try XCTUnwrap(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(source, chart: chart))
            XCTAssertEqual(recovered.engravingPreset, .compact)
            XCTAssertEqual(recovered.measureAnchors?.map(\.frame), source.measureAnchors?.map(\.frame))
            XCTAssertEqual(recovered.chordAnchors, source.chordAnchors)
            XCTAssertEqual(recovered.size, source.size)
            for anchor in try XCTUnwrap(recovered.measureAnchors) {
                let writing = anchor.frame.rect
                let staff = try XCTUnwrap(anchor.staffFrame?.rect)
                XCTAssertEqual(staff.minX, writing.minX - 2, accuracy: 0.001)
                XCTAssertEqual(staff.minY, writing.maxY - 16, accuracy: 0.001)
                XCTAssertEqual(staff.width, writing.width + 4, accuracy: 0.001)
                XCTAssertEqual(staff.height, 39.2, accuracy: 0.001)
            }
            XCTAssertEqual(chart, before)
            XCTAssertNil(source.engravingPreset)
            XCTAssertTrue(source.measureAnchors?.allSatisfy { $0.staffFrame == nil } == true)
        }
    }

    func testAmbiguousUnsupportedMalformedAndUncorroboratedLegacyLedgersRemainVerbatim() throws {
        let (chart, source) = try fixture()
        var ambiguous = source
        ambiguous.measureAnchors = source.measureAnchors?.map { anchor in
            var changed = anchor
            changed.frame.height = max(74, changed.frame.height)
            return changed
        }
        var unsupported = source
        unsupported.measureAnchors?[4].frame.height = 69
        var unknownMinimum = source
        unknownMinimum.measureAnchors?[4].frame.height = 71
        unknownMinimum.measureAnchors?[5].frame.height = 71
        var huge = source
        huge.measureAnchors?[0].frame.height = 10_000
        var rowMismatch = source
        rowMismatch.measureAnchors?[1].frame.height += 1
        var rowTooClose = source
        rowTooClose.measureAnchors?[2].frame.y -= 2
        rowTooClose.measureAnchors?[3].frame.y -= 2
        var overlapping = source
        overlapping.measureAnchors?[1].frame.x -= 1
        var partial = source
        partial.measureAnchors?.removeLast()
        var orphan = source
        orphan.measureAnchors?[0].measureID = UUID()
        var duplicate = source
        duplicate.measureAnchors?[1].measureID = try XCTUnwrap(source.measureAnchors?.first?.measureID)
        var mixed = source
        mixed.measureAnchors?[0].staffFrame = try PersistentInkFrame(rect: XCTUnwrap(
            LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(source, chart: chart)?.measureAnchors?.first?.staffFrame?.rect))
        var outOfBounds = source
        outOfBounds.measureAnchors?[0].frame.x = 1
        for refused in [ambiguous, unsupported, unknownMinimum, huge, rowMismatch, rowTooClose,
            overlapping, partial, orphan, duplicate, mixed, outOfBounds] {
            XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(refused, chart: chart), refused)
        }
        var withoutEnding = chart
        withoutEnding.roadmapObjects = []
        XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(source, chart: withoutEnding), source)
        let rich = try XCTUnwrap(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(source, chart: chart))
        XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(rich, chart: chart), rich)
        var simple = chart
        simple.layoutStyle = .simpleChordSheet
        XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(source, chart: simple), source)
    }

    #if canImport(UIKit) && canImport(PencilKit)
    @MainActor
    func testRecoveredReserveRowsKeepStaffPitchAndRawArchiveAfterReopen() throws {
        var (chart, source) = try fixture()
        chart.engravingPreset = .bold
        let recovered = try XCTUnwrap(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(source, chart: chart))
        let anchors = try XCTUnwrap(recovered.measureAnchors)
        let strokes = try anchors.enumerated().map { index, anchor -> PKStroke in
            let staff = try XCTUnwrap(anchor.staffFrame?.rect)
            return stroke([CGPoint(x: staff.midX - 2, y: staff.minY + staff.height * 0.375),
                CGPoint(x: staff.midX + 2, y: staff.minY + staff.height * 0.375 + 1)], seed: UInt32(index + 1))
        }
        let archive = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: PKDrawing(strokes: strokes)))
        chart.pageHandwrittenNotationData = archive
        chart.pageHandwrittenNotationCoordinateSpace = source
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: ChartPersistenceCoders.encoder.encode(chart))
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: reopened, pageSize: CGSize(width: 932, height: 1100))
        let target = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: layout, relativeTo: LeadSheetActiveInkScope.pageWritingFrame(for: layout)))
        let reopenedSource = try XCTUnwrap(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(
            reopened.pageHandwrittenNotationCoordinateSpace, chart: reopened))
        XCTAssertEqual(reopenedSource, recovered)
        let projected = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            from: reopened.pageHandwrittenNotationData, sourceCoordinateSpace: reopenedSource, targetCoordinateSpace: target))
        XCTAssertEqual(projected.strokes.count, strokes.count)
        for (index, anchor) in anchors.enumerated() {
            let a = try XCTUnwrap(anchor.staffFrame?.rect)
            let b = try XCTUnwrap(target.measureAnchors?.first { $0.measureID == anchor.measureID }?.staffFrame?.rect)
            let before = strokes[index]
            let after = projected.strokes[index]
            XCTAssertEqual(before.randomSeed, after.randomSeed)
            XCTAssertEqual(before.path.count, after.path.count)
            for (p, q) in zip(before.path, after.path) {
                let old = p.location.applying(before.transform)
                let new = q.location.applying(after.transform)
                XCTAssertEqual((new.y - b.minY) / (b.height / 4), (old.y - a.minY) / (a.height / 4), accuracy: 0.002)
                XCTAssertEqual((new.x - b.minX) / b.width, (old.x - a.minX) / a.width, accuracy: 0.002)
            }
        }
        XCTAssertEqual(reopened.pageHandwrittenNotationData, archive)
        XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, source)
        XCTAssertEqual(reopened.measures.map(\.id), chart.measures.map(\.id))
        XCTAssertEqual(reopened.measures.map(\.chordEvents), chart.measures.map(\.chordEvents))
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 1.5, height: 1.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 100)),
            transform: .identity, mask: nil, randomSeed: seed)
    }
    #endif

    private func fixture() throws -> (Chart, PersistentInkCoordinateSpace) {
        var chart = Chart.blank(title: "Historical reserve fixture", measureCount: 6, layoutStyle: .rhythmSectionSheet)
        let measures = chart.measures
        let mode = try XCTUnwrap(chart.systems.first?.spacingMode)
        chart.systems = [ChartSystem(id: UUID(), index: 0, spacingMode: mode, lineBreakRule: .forced, measures: measures)]
        XCTAssertNotNil(chart.addEndingSpan(.ending1, startMeasureID: measures[0].id, endMeasureID: measures[3].id))
        let rowY: [CGFloat] = [80, 203, 326]
        let anchors = try measures.enumerated().map { index, measure in
            try XCTUnwrap(PersistentInkMeasureAnchor(measureID: measure.id,
                frame: CGRect(x: 40 + CGFloat(index % 2) * 204, y: rowY[index / 2],
                    width: 200, height: index < 4 ? 77 : 70)))
        }
        return (chart, PersistentInkCoordinateSpace(width: 864, height: 600, measureAnchors: anchors))
    }
}
