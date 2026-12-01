import CoreGraphics
import Foundation
import XCTest
@testable import iChart

/// These are document-geometry tests, independent of PencilKit recognition.
/// Empty raw ink must not erase the existing paper-size witness when the last
/// rendered articulation is consumed, restored or deleted.
final class FreeInkPaperWidthLifecycleTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testConsumingFinalRawStrokeRetainsPaperWidthAndStaffFramesThroughReopen() throws {
        for style in styles {
            for writingWidth in [620.0, 1_112.0] {
                var chart = Chart.blank(title: "Last raw stroke", measureCount: 12, layoutStyle: style)
                let space = PersistentInkCoordinateSpace(width: writingWidth, height: 2_400)
                chart.pageHandwrittenNotationData = Data([1, 2, 3])
                chart.pageHandwrittenNotationCoordinateSpace = space
                let before = layout(chart)
                let width = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart)

                XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(nil, coordinateSpace: space))
                XCTAssertNil(chart.pageHandwrittenNotationData, "Keep no dummy empty PKDrawing bytes")
                XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, space)
                XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart), width)
                assertSameStaffGeometry(before, layout(chart))
                let reopened = try reopen(chart)
                XCTAssertNil(reopened.pageHandwrittenNotationData)
                XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, space)
                XCTAssertEqual(reopened, chart)
                assertSameStaffGeometry(before, layout(reopened))
            }
        }
    }

    func testDeletingLastMarkLatchesWidthWithoutChangingUntouchedLegacyLoad() throws {
        for style in styles {
            var legacy = Chart.blank(title: "Last rendered mark", measureCount: 12, layoutStyle: style)
            let space = PersistentInkCoordinateSpace(width: 1_112, height: 2_400)
            legacy.freeInkArticulations = [mark(space: space)]
            XCTAssertNil(legacy.pageHandwrittenNotationData)
            XCTAssertNil(legacy.pageHandwrittenNotationCoordinateSpace)
            let before = layout(legacy)
            let width = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: legacy)

            var reopened = try reopen(legacy)
            XCTAssertNil(reopened.pageHandwrittenNotationCoordinateSpace,
                "Untouched legacy load must not synthesize new metadata")
            XCTAssertEqual(reopened, legacy)
            reopened.freeInkArticulations.removeAll()
            XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, space,
                "The destructive user edit must retain its prior paper geometry")
            XCTAssertNil(reopened.pageHandwrittenNotationData)
            XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: reopened), width)
            assertSameStaffGeometry(before, layout(reopened))
            let afterDeletionReopen = try reopen(reopened)
            XCTAssertEqual(afterDeletionReopen, reopened)
            assertSameStaffGeometry(before, layout(afterDeletionReopen))
        }
    }

    func testInitializerPreservesExplicitPaperWitnessWithoutRawInkOrArtifacts() throws {
        for style in styles {
            let base = Chart.blank(title: "Metadata-only document geometry", layoutStyle: style)
            let space = PersistentInkCoordinateSpace(width: 620, height: 9_000)
            let chart = Chart(id: base.id, title: base.title, chartType: base.chartType,
                layoutStyle: style, documentKey: base.documentKey, documentFont: base.documentFont,
                defaultTranspositionView: base.defaultTranspositionView, defaultMeter: base.defaultMeter,
                systems: base.systems, sectionLabels: [], cueTexts: [], roadmapObjects: [],
                stylePreset: base.stylePreset, pageHandwrittenNotationCoordinateSpace: space,
                createdAt: base.createdAt, updatedAt: base.updatedAt)
            XCTAssertNil(chart.pageHandwrittenNotationData)
            XCTAssertTrue(chart.freeInkArticulations.isEmpty)
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, space)
            XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.savedPageCoordinateSpace(for: chart), space)
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testDeletingNewestArchiveCannotSwitchTheAlreadyLoadedDocumentToAnOlderWidth() throws {
        for style in styles {
            var legacy = Chart.blank(title: "Mixed historical source sizes", measureCount: 12, layoutStyle: style)
            let older = PersistentInkCoordinateSpace(width: 620, height: 2_400)
            let current = PersistentInkCoordinateSpace(width: 1_112, height: 2_400)
            legacy.freeInkArticulations = [mark(space: older), mark(space: current)]
            var chart = try reopen(legacy)
            let before = layout(chart)
            let width = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart)
            chart.freeInkArticulations.removeLast()
            XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: chart), width)
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, current)
            assertSameStaffGeometry(before, layout(chart))
            chart.freeInkArticulations.removeAll()
            assertSameStaffGeometry(before, layout(try reopen(chart)))
        }
    }

    func testMovingRestoringAndClearingMarkKeepsTheSamePaperWitness() throws {
        for style in styles {
            var chart = Chart.blank(title: "Restore a rendered mark", measureCount: 12, layoutStyle: style)
            let space = PersistentInkCoordinateSpace(width: 1_112, height: 2_400)
            chart.freeInkArticulations = [mark(space: space)]
            chart = try reopen(chart)
            let before = layout(chart)
            chart.freeInkArticulations[0].pagePoint = .init(pageIndex: 0, x: 450, y: 400)
            assertSameStaffGeometry(before, layout(chart))
            chart.freeInkArticulations.removeAll()
            XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(Data([4, 5, 6]), coordinateSpace: space,
                assumesNormalizedPersistentInk: true))
            XCTAssertTrue(chart.setPageHandwrittenNotationDrawing(nil))
            XCTAssertNil(chart.pageHandwrittenNotationData)
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, space)
            assertSameStaffGeometry(before, layout(try reopen(chart)))
        }
    }

    func testMetadataOnlyWitnessDoesNotRetainEmptyTrailingPaper() throws {
        for style in styles {
            var chart = Chart.blank(title: "Empty old trailing paper", measureCount: 1, layoutStyle: style)
            let space = PersistentInkCoordinateSpace(width: 1_112, height: 100_000)
            chart.pageHandwrittenNotationCoordinateSpace = space
            let page = layout(chart)
            XCTAssertEqual(LeadSheetFreeInkDocumentLayoutPolicy.savedPageCoordinateSpace(for: chart), space)
            XCTAssertEqual(page.pages.count, 1,
                "Coordinate capacity is not occupied ink or an artifact on another page")
            XCTAssertNil(chart.pageHandwrittenNotationData)
            XCTAssertTrue(chart.freeInkArticulations.isEmpty)
            let reopened = try reopen(chart)
            XCTAssertEqual(layout(reopened).pages.count, 1)
            XCTAssertNil(reopened.pageHandwrittenNotationData)
        }
    }

    func testUntouchedLegacyLoadAndNoOpAssignmentDoNotAddMetadata() throws {
        for style in styles {
            var chart = Chart.blank(title: "Untouched legacy mark", layoutStyle: style)
            chart.freeInkArticulations = [mark(space: .init(width: 1_112, height: 2_400))]
            let saved = try ChartPersistenceCoders.encoder.encode(chart)
            var reopened = try reopen(chart)
            XCTAssertEqual(reopened, chart)
            XCTAssertNil(reopened.pageHandwrittenNotationCoordinateSpace)
            let sameMarks = reopened.freeInkArticulations
            reopened.freeInkArticulations = sameMarks
            XCTAssertNil(reopened.pageHandwrittenNotationCoordinateSpace)
            XCTAssertEqual(try ChartPersistenceCoders.encoder.encode(reopened), saved)
        }
    }

    func testSourceMetadataEditLatchesPriorWidthAndDoesNotRewriteCallerArchive() throws {
        for style in styles {
            var chart = Chart.blank(title: "Artifact source metadata edit", layoutStyle: style)
            let original = PersistentInkCoordinateSpace(width: 1_112, height: 2_400)
            let replacement = PersistentInkCoordinateSpace(width: 620, height: 2_400)
            chart.freeInkArticulations = [mark(space: original)]
            let sourceBytes = chart.freeInkArticulations[0].sourceInkData
            let before = layout(chart)
            chart.freeInkArticulations[0].sourceCoordinateSpace = replacement
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, original)
            XCTAssertEqual(chart.freeInkArticulations[0].sourceCoordinateSpace, replacement)
            XCTAssertEqual(chart.freeInkArticulations[0].sourceInkData, sourceBytes)
            assertSameStaffGeometry(before, layout(chart))
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    private func mark(space: PersistentInkCoordinateSpace) -> FreeInkArticulation {
        FreeInkArticulation(kind: .fermata, sourceInkData: Data([7, 8]),
            sourceCoordinateSpace: space, pagePoint: .init(pageIndex: 0, x: 250, y: 300),
            sourcePagePoint: .init(pageIndex: 0, x: 250, y: 300))
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        let width = LeadSheetFreeInkDocumentLayoutPolicy.resolvedCanvasWidth(
            retainedWidth: nil, chart: chart, viewportWidth: 500)
        return LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: width, height: 1_400))
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func assertSameStaffGeometry(_ before: LeadSheetPageLayout, _ after: LeadSheetPageLayout,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(after.pageBounds.width, before.pageBounds.width, file: file, line: line)
        XCTAssertEqual(after.paperFrames, before.paperFrames, file: file, line: line)
        XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(after.systems.map(\.staffLineYPositions), before.systems.map(\.staffLineYPositions), file: file, line: line)
        XCTAssertEqual(after.systems.flatMap(\.measures).map(\.staffFrame),
            before.systems.flatMap(\.measures).map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(after.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
            before.systems.flatMap(\.measures).compactMap(\.sourceMeasureID), file: file, line: line)
    }
}
