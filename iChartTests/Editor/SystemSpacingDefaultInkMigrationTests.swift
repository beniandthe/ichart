#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

@MainActor
final class SystemSpacingDefaultInkMigrationTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testLegacyInkUsesItsOldDensityBeforeMovingToDefaultOrExplicitSpacingInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for density in StaffSystemDensity.allCases {
                for explicitScale in [Optional<Double>.none, 0.85] {
                    var chart = try fixture(style: style, density: density)
                    let source = try geometry(chart, resolution: .legacyPreset)
                    let legacy = legacySpace(source.space)
                    let notes = try chart.measures.map { measure -> PKStroke in
                        let chord = try XCTUnwrap(source.space.chordAnchors?.first { $0.measureID == measure.id })
                        let y: CGFloat
                        if style == .rhythmSectionSheet {
                            let staff = try XCTUnwrap(source.space.measureAnchors?.first { $0.measureID == measure.id }?.staffFrame?.rect)
                            y = staff.minY + staff.height * 0.375
                        } else {
                            y = chord.frame.rect.maxY + 5
                        }
                        return stroke([CGPoint(x: chord.frame.rect.midX - 2, y: y),
                            CGPoint(x: chord.frame.rect.midX + 2, y: y + 1)],
                            seed: UInt32(chart.measures.firstIndex { $0.id == measure.id }! + 1))
                    }
                    let paper = stroke([CGPoint(x: 20, y: 16), CGPoint(x: 34, y: 16)], seed: 900)
                    let drawing = PKDrawing(strokes: notes + [paper])
                    let archive = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: drawing))
                    chart.pageHandwrittenNotationData = archive
                    chart.pageHandwrittenNotationCoordinateSpace = legacy
                    chart.systems[0].measures[0].chordEvents[0].sourceInkData = archive
                    chart.customSystemSpacingScale = explicitScale
                    let music = chart.measures.map(\.chordEvents)
                    let ids = chart.measures.map(\.id)
                    let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                        from: ChartPersistenceCoders.encoder.encode(chart))
                    XCTAssertEqual(reopened.customSystemSpacingScale, explicitScale)
                    XCTAssertEqual(reopened.resolvedSystemSpacingScale, explicitScale ?? 0.55)
                    XCTAssertEqual(reopened.staffSystemDensity, density)
                    let target = try geometry(reopened)
                    let recovered = try XCTUnwrap(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(legacy, chart: reopened))
                    if style == .rhythmSectionSheet {
                        XCTAssertEqual(recovered.engravingPreset, source.layout.engravingPreset,
                            "The same engraving preset can have different historical and current staff geometry")
                        XCTAssertEqual(recovered.measureAnchors?.map(\.staffFrame), source.space.measureAnchors?.map(\.staffFrame))
                        XCTAssertEqual(recovered.measureAnchors?.map(\.frame), legacy.measureAnchors?.map(\.frame))
                    } else {
                        XCTAssertEqual(recovered, legacy, "Simple must not invent staff metadata")
                    }
                    XCTAssertEqual(recovered.chordAnchors, legacy.chordAnchors)
                    let projected = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                        from: reopened.pageHandwrittenNotationData,
                        sourceCoordinateSpace: recovered, targetCoordinateSpace: target.space))
                    XCTAssertEqual(projected.strokes.count, drawing.strokes.count)
                    for (index, id) in ids.enumerated() {
                        let before = notes[index]
                        let after = projected.strokes[index]
                        XCTAssertEqual(before.randomSeed, after.randomSeed)
                        XCTAssertEqual(before.path.count, after.path.count)
                        if style == .rhythmSectionSheet {
                            let a = try staff(id, in: source)
                            let b = try staff(id, in: target)
                            XCTAssertLessThan(b.height, a.height)
                            for (old, new) in zip(before.path, after.path) {
                                let p = old.location.applying(before.transform)
                                let q = new.location.applying(after.transform)
                                XCTAssertEqual((q.y - b.minY) / (b.height / 4),
                                    (p.y - a.minY) / (a.height / 4), accuracy: 0.002,
                                    "Legacy staff pitch changed for \(density.rawValue), custom \(String(describing: explicitScale))")
                                XCTAssertEqual((q.x - b.minX) / b.width,
                                    (p.x - a.minX) / a.width, accuracy: 0.002)
                            }
                        } else {
                            let a = try XCTUnwrap(source.space.chordAnchors?.first { $0.measureID == id }?.frame.rect)
                            let b = try XCTUnwrap(target.space.chordAnchors?.first { $0.measureID == id }?.frame.rect)
                            for (old, new) in zip(before.path, after.path) {
                                let p = old.location.applying(before.transform)
                                let q = new.location.applying(after.transform)
                                XCTAssertEqual(q.x - b.minX, p.x - a.minX, accuracy: 0.01)
                                XCTAssertEqual(q.y - b.maxY, p.y - a.maxY, accuracy: 0.01)
                            }
                        }
                    }
                    assertSamePoints(try XCTUnwrap(projected.strokes.last), paper)
                    XCTAssertEqual(reopened.pageHandwrittenNotationData, archive)
                    XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, legacy)
                    XCTAssertEqual(reopened.measures.map(\.id), ids)
                    XCTAssertEqual(reopened.measures.map(\.chordEvents), music)
                    XCTAssertEqual(reopened.measures[0].chordEvents[0].sourceInkData, archive)
                    XCTAssertEqual(chart.pageHandwrittenNotationData, archive)
                    XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, legacy)
                }
            }
        }
    }

    func testRichSourceLedgerIsNeverReconstructedAndMatchingCurrentGeometryNeedsNoEnrichment() throws {
        var chart = try fixture(style: .rhythmSectionSheet, density: .standard)
        let old = try geometry(chart, resolution: .legacyPreset)
        chart.setCustomSystemSpacingScale(0.85)
        XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(old.space, chart: chart), old.space)
        let legacy = legacySpace(old.space)
        chart.setCustomSystemSpacingScale(1)
        let current = try geometry(chart)
        XCTAssertEqual(current.space.measureAnchors?.map(\.staffFrame), old.space.measureAnchors?.map(\.staffFrame),
            "This control must have genuinely matching staff geometry")
        XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(legacy, chart: chart), legacy)
    }

    func testMissingConflictingDuplicateAndPartialHistoricalEvidenceRemainUnchanged() throws {
        let chart = try fixture(style: .rhythmSectionSheet, density: .standard)
        let source = try geometry(chart, resolution: .legacyPreset)
        let legacy = legacySpace(source.space)
        var duplicate = legacy
        duplicate.measureAnchors?.append(try XCTUnwrap(legacy.measureAnchors?.first))
        var partial = legacy
        partial.measureAnchors?[1].frame.y += 0.1
        var conflicting = legacy
        conflicting.engravingPreset = .compact
        let missing = PersistentInkCoordinateSpace(width: legacy.width, height: legacy.height)
        for unknown in [duplicate, partial, conflicting, missing] {
            XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(unknown, chart: chart), unknown,
                "Unknown or inconsistent source geometry must not be guessed from nearby frames")
        }
        var wrongOldDensity = chart
        wrongOldDensity.staffSystemDensity = .dense
        XCTAssertEqual(LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(legacy, chart: wrongOldDensity), legacy,
            "Reconstruction must honor the stored historical density and require every anchor to match")
    }

    private struct Geometry {
        let layout: LeadSheetPageLayout
        let frame: CGRect
        let space: PersistentInkCoordinateSpace
    }

    private func fixture(style: ChartLayoutStyle, density: StaffSystemDensity) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic historical spacing", measureCount: 8, layoutStyle: style)
        chart.engravingPreset = .balanced
        chart.staffSystemDensity = density
        chart.customSystemSpacingScale = nil
        let spacing = try XCTUnwrap(chart.systems.first?.spacingMode)
        chart.systems = chart.measures.enumerated().map { index, measure in
            ChartSystem(id: UUID(), index: index, spacingMode: spacing, lineBreakRule: .forced, measures: [measure])
        }
        for id in chart.measures.map(\.id) {
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7", to: id, atFraction: 0.25))
        }
        return chart
    }

    private func geometry(_ chart: Chart,
        resolution: LeadSheetPageLayoutEngine.SystemSpacingResolution = .current) throws -> Geometry {
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            systemSpacingResolution: resolution)
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        return Geometry(layout: layout, frame: frame,
            space: try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: layout, relativeTo: frame)))
    }

    private func legacySpace(_ rich: PersistentInkCoordinateSpace) -> PersistentInkCoordinateSpace {
        var legacy = rich
        legacy.engravingPreset = nil
        legacy.measureAnchors = legacy.measureAnchors?.map { anchor in
            var old = anchor
            old.staffFrame = nil
            return old
        }
        return legacy
    }

    private func staff(_ id: UUID, in geometry: Geometry) throws -> CGRect {
        let measure = try XCTUnwrap(geometry.layout.systems.flatMap(\.measures).first { $0.sourceMeasureID == id })
        return measure.staffFrame.insetBy(dx: 0, dy: 2)
            .offsetBy(dx: -geometry.frame.minX, dy: -geometry.frame.minY)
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

    private func assertSamePoints(_ a: PKStroke, _ b: PKStroke,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.randomSeed, b.randomSeed, file: file, line: line)
        XCTAssertEqual(a.path.count, b.path.count, file: file, line: line)
        for (old, new) in zip(a.path, b.path) {
            let p = old.location.applying(a.transform)
            let q = new.location.applying(b.transform)
            XCTAssertEqual(p.x, q.x, accuracy: 0.01, file: file, line: line)
            XCTAssertEqual(p.y, q.y, accuracy: 0.01, file: file, line: line)
        }
    }
}
#endif
