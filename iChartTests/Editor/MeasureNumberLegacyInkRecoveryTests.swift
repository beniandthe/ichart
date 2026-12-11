#if canImport(UIKit) && canImport(PencilKit)
import CoreGraphics
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// These cases intentionally keep the OLD writing-frame-only source ledger.
/// Number preparation must return through actual native source recovery, not
/// merely preserve encoded bytes without ever requesting a numbered layout.
@MainActor
final class MeasureNumberLegacyInkRecoveryTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testLegacySourceRecoveryWithNumbersReturnsAndPreservesStaffProjectionInBothStyles() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, withDrawing: true)
            let legacy = try XCTUnwrap(chart.pageHandwrittenNotationCoordinateSpace)
            let data = try XCTUnwrap(chart.pageHandwrittenNotationData)
            XCTAssertNil(legacy.engravingPreset)
            XCTAssertTrue(try XCTUnwrap(legacy.measureAnchors).allSatisfy { $0.staffFrame == nil })
            let recoveredBefore = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                legacy, chart: chart))
            if style == .rhythmSectionSheet {
                XCTAssertEqual(recoveredBefore.engravingPreset, .wide,
                    "The fixture must actually enter and recover one historical staff profile")
                XCTAssertTrue(try XCTUnwrap(recoveredBefore.measureAnchors).allSatisfy { $0.staffFrame != nil })
            }
            let before = layout(chart)
            let oldFrame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            let oldTarget = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: before, relativeTo: oldFrame))
            let raw = try PKDrawing(data: data)
            let visibleBefore = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                sourceCoordinateSpace: recoveredBefore, targetCoordinateSpace: oldTarget)

            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 4))
            XCTAssertEqual(chart.resolvedMeasureNumberInterval, 4)
            let frozen = chart
            // Previously this re-entered number decoration from every legacy
            // recovery probe and never returned (including a coordinate-only ledger).
            let after = layout(chart)
            XCTAssertEqual(after.systems.flatMap { $0.measureNumberLabels ?? [] }.map(\.number), [4],
                "The fourth logical measure must retain its interval-multiple label after legacy ink recovery")
            XCTAssertEqual(chart.displayedMeasureNumber(for: try XCTUnwrap(chart.measures.last?.id)), 4,
                "The fourth logical measure remains available to references and decoration")
            XCTAssertEqual(after.pages.map(\.frame), before.pages.map(\.frame))
            XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame))
            XCTAssertEqual(after.systems.flatMap(\.measures).map(\.staffFrame),
                before.systems.flatMap(\.measures).map(\.staffFrame))
            let recoveredAfter = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                legacy, chart: chart))
            XCTAssertEqual(recoveredAfter, recoveredBefore,
                "Decorative numbers must not alter the recovered source staff or its profile")
            let frame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
            let target = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: after, relativeTo: frame))
            let visibleAfter = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                sourceCoordinateSpace: recoveredAfter, targetCoordinateSpace: target)
            XCTAssertEqual(visibleAfter.strokes.map(\.transform), visibleBefore.strokes.map(\.transform))
            XCTAssertEqual(visibleAfter.strokes.map(\.renderBounds), visibleBefore.strokes.map(\.renderBounds))
            XCTAssertEqual(visibleAfter.strokes.map(\.randomSeed), visibleBefore.strokes.map(\.randomSeed))
            XCTAssertEqual(chart, frozen)
            XCTAssertEqual(chart.pageHandwrittenNotationData, data)
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, legacy,
                "Recovering a display must not migrate or rewrite the canonical ledger")
            XCTAssertEqual(try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(chart)), chart)
        }
    }

    func testCoordinateOnlyLegacyLedgerWithNumbersReturnsWithoutFabricatingDrawingOrChangingRows() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, withDrawing: false)
            let before = layout(chart)
            let legacy = chart.pageHandwrittenNotationCoordinateSpace
            XCTAssertNil(chart.pageHandwrittenNotationData)
            XCTAssertFalse(try XCTUnwrap(legacy?.measureAnchors).isEmpty)
            chart.setShowsMeasureNumbers(true)
            let frozen = chart
            let after = layout(chart)
            XCTAssertEqual(after.systems.flatMap(\.measures).compactMap(\.sourceMeasureID), chart.measures.map(\.id))
            XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame))
            XCTAssertEqual(after.pages.map(\.frame), before.pages.map(\.frame))
            XCTAssertNil(chart.pageHandwrittenNotationData)
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, legacy)
            XCTAssertEqual(chart, frozen)
        }
    }

    private func fixture(_ style: ChartLayoutStyle, withDrawing: Bool) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic legacy numbered ink", measureCount: 4, layoutStyle: style)
        chart.engravingPreset = .wide
        chart.staffSystemDensity = .standard
        chart.customSystemSpacingScale = nil
        let captured = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            systemSpacingResolution: .legacyPreset)
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: captured)
        var source = try XCTUnwrap(LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: captured, relativeTo: frame))
        source.engravingPreset = nil
        source.measureAnchors = source.measureAnchors?.map { value in
            var anchor = value
            anchor.staffFrame = nil
            return anchor
        }
        XCTAssertEqual(source.measureAnchors?.count, chart.measures.count)
        chart.pageHandwrittenNotationCoordinateSpace = source
        if withDrawing {
            let measure = try XCTUnwrap(captured.systems.flatMap(\.measures).first { $0.sourceMeasureID != nil })
            let center = CGPoint(x: measure.staffFrame.midX - frame.minX, y: measure.staffFrame.midY - frame.minY)
            let points = [CGPoint(x: center.x - 4, y: center.y), CGPoint(x: center.x + 4, y: center.y)]
            let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date(timeIntervalSinceReferenceDate: 123))
            chart.pageHandwrittenNotationData = PKDrawing(strokes: [PKStroke(
                ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor), path: path,
                transform: .identity, mask: nil, randomSeed: 123)]).dataRepresentation()
        }
        return chart
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
    }
}
#endif
