import CoreGraphics
import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import UIKit
#endif

/// Current user-facing behavior. Historical source geometry is tested only
/// through the explicitly named legacy resolver in StaffSystemDensityTests.
final class SystemSpacingDefaultsTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testNewAndPresetOnlyChartsUseCompactDefaultWithoutFillingTheRawOverride() throws {
        for style in styles {
            let newChart = try fixture(style: style)
            XCTAssertNil(newChart.customSystemSpacingScale)
            XCTAssertEqual(newChart.resolvedSystemSpacingScale, ChartCustomSystemSpacing.defaultScale)
            let defaultPlan = currentLayout(newChart)
            for storedDensity in StaffSystemDensity.allCases {
                var legacyPresetOnly = newChart
                legacyPresetOnly.setStaffSystemDensity(storedDensity)
                let beforeReading = legacyPresetOnly
                let implicitCurrent = LeadSheetPageLayoutEngine.pageLayout(for: legacyPresetOnly,
                    pageSize: pageSize)
                var explicitDefault = legacyPresetOnly
                explicitDefault.setCustomSystemSpacingScale(ChartCustomSystemSpacing.defaultScale)
                assertSamePlan(implicitCurrent, currentLayout(explicitDefault))
                assertSamePlan(implicitCurrent, defaultPlan)
                XCTAssertGreaterThan(try XCTUnwrap(implicitCurrent.pages.first?.systemIDs.count), 7)
                XCTAssertEqual(legacyPresetOnly, beforeReading,
                    "Resolving a display default must not manufacture a stored override or edit timestamp")
                XCTAssertNil(legacyPresetOnly.customSystemSpacingScale)
                XCTAssertEqual(legacyPresetOnly.staffSystemDensity, storedDensity)
            }
        }
    }

    func testLegacyRepositoryLoadKeepsStoredPresetAndRawNilWhileDisplayingCompact() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            for storedDensity in StaffSystemDensity.allCases {
                var oldChart = try fixture(style: style)
                oldChart.setStaffSystemDensity(storedDensity)
                let snapshot = ChartLibrarySnapshot(charts: [oldChart], selectedChartID: oldChart.id,
                    entitlements: .free)
                var object = try XCTUnwrap(JSONSerialization.jsonObject(
                    with: ChartPersistenceCoders.encoder.encode(snapshot)) as? [String: Any])
                var charts = try XCTUnwrap(object["charts"] as? [[String: Any]])
                charts[0].removeValue(forKey: "customSystemSpacingScale")
                object["charts"] = charts
                let originalBytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
                let url = directory.appendingPathComponent("\(style.rawValue)-\(storedDensity.rawValue).json")
                try originalBytes.write(to: url)
                let repository = FileChartRepository(url: url)
                let loaded = try XCTUnwrap(repository.loadSnapshot())
                let chart = try XCTUnwrap(loaded.charts.first)
                XCTAssertEqual(loaded.selectedChartID, oldChart.id)
                XCTAssertEqual(chart.staffSystemDensity, storedDensity)
                XCTAssertNil(chart.customSystemSpacingScale)
                XCTAssertEqual(chart.resolvedSystemSpacingScale, ChartCustomSystemSpacing.defaultScale)
                XCTAssertEqual(chart.systems, oldChart.systems)
                XCTAssertEqual(chart.sourcePDFLibraryItemID, oldChart.sourcePDFLibraryItemID)
                XCTAssertEqual(chart.updatedAt, oldChart.updatedAt)
                XCTAssertEqual(try Data(contentsOf: url), originalBytes,
                    "Loading a legacy archive must not rewrite it to claim an explicit user spacing choice")
                var explicitDefault = chart
                explicitDefault.setCustomSystemSpacingScale(ChartCustomSystemSpacing.defaultScale)
                assertSamePlan(currentLayout(chart), currentLayout(explicitDefault))
                try repository.saveSnapshot(loaded)
                let reopened = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
                XCTAssertEqual(reopened, chart)
                XCTAssertNil(reopened.customSystemSpacingScale)
                XCTAssertEqual(reopened.staffSystemDensity, storedDensity)
                assertSamePlan(currentLayout(reopened), currentLayout(chart))
            }
        }
    }

    func testSavedExplicitCustomValueWinsOverDefaultAndLegacyPresetAfterReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            for scale in [ChartCustomSystemSpacing.defaultScale, 0.85, 1.2] {
                var chart = try fixture(style: style)
                chart.setStaffSystemDensity(.dense)
                let originalSystems = chart.systems
                chart.setCustomSystemSpacingScale(scale)
                let repository = FileChartRepository(url: directory
                    .appendingPathComponent("\(style.rawValue)-\(scale).json"))
                try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                    entitlements: .free))
                let reopened = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
                XCTAssertEqual(reopened, chart)
                XCTAssertEqual(reopened.customSystemSpacingScale, scale,
                    "An explicit choice equal to the default still has explicit provenance")
                XCTAssertEqual(reopened.resolvedSystemSpacingScale, scale)
                XCTAssertEqual(reopened.staffSystemDensity, .dense)
                XCTAssertEqual(reopened.systems, originalSystems)
                assertSamePlan(currentLayout(reopened), currentLayout(chart))
                var compact = reopened
                compact.setCustomSystemSpacingScale(ChartCustomSystemSpacing.defaultScale)
                if scale == ChartCustomSystemSpacing.defaultScale {
                    assertSamePlan(currentLayout(reopened), currentLayout(compact))
                } else {
                    XCTAssertNotEqual(currentLayout(reopened).systems.map(\.frame),
                        currentLayout(compact).systems.map(\.frame),
                        "Opening a saved explicit setting must not silently replace it with the new default")
                }
            }
        }
    }

    func testOnlyTheExplicitHistoricalResolverUsesStoredPresetAndIgnoresCustom() throws {
        for style in styles {
            for storedDensity in StaffSystemDensity.allCases {
                var chart = try fixture(style: style)
                chart.setStaffSystemDensity(storedDensity)
                let historical = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                    pageSize: pageSize, systemSpacingResolution: .legacyPreset)
                chart.setCustomSystemSpacingScale(1.2)
                let unchangedHistorical = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                    pageSize: pageSize, systemSpacingResolution: .legacyPreset)
                assertSamePlan(unchangedHistorical, historical)
                XCTAssertEqual(LeadSheetPageLayoutEngine.estimatedCanvasHeight(for: chart,
                    pageSize: pageSize, systemSpacingResolution: .legacyPreset),
                    historical.pageBounds.height, accuracy: 0.001)
                XCTAssertNotEqual(currentLayout(chart).systems.map(\.frame), historical.systems.map(\.frame))
                XCTAssertEqual(chart.customSystemSpacingScale, 1.2)
                XCTAssertEqual(chart.staffSystemDensity, storedDensity)
            }
        }
    }

    #if canImport(UIKit) && canImport(PDFKit)
    @MainActor
    func testNilDefaultAndExplicitCompactDefaultExportTheSamePagesAndPaperGeometry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            var legacyNil = try fixture(style: style)
            legacyNil.setStaffSystemDensity(.dense)
            let original = legacyNil
            var explicitDefault = legacyNil
            explicitDefault.setCustomSystemSpacingScale(ChartCustomSystemSpacing.defaultScale)
            let current = currentLayout(legacyNil)
            assertSamePlan(ChartPDFRenderer(chart: legacyNil, exportContext: .standard).layout(), current)
            assertSamePlan(ChartPDFRenderer(chart: explicitDefault, exportContext: .standard).layout(), current)
            let exporter = PDFChartExporter(exportDirectory: directory)
            let implicitPDF = try await exporter.exportPDF(for: legacyNil, context: .standard)
            let explicitPDF = try await exporter.exportPDF(for: explicitDefault, context: .standard)
            let implicitDocument = try XCTUnwrap(PDFDocument(url: implicitPDF.url))
            let explicitDocument = try XCTUnwrap(PDFDocument(url: explicitPDF.url))
            XCTAssertEqual(implicitDocument.pageCount, current.pages.count)
            XCTAssertEqual(explicitDocument.pageCount, implicitDocument.pageCount)
            for (index, paper) in current.pages.enumerated() {
                let implicitPage = try XCTUnwrap(implicitDocument.page(at: index))
                let explicitPage = try XCTUnwrap(explicitDocument.page(at: index))
                XCTAssertEqual(implicitPage.bounds(for: .mediaBox), explicitPage.bounds(for: .mediaBox))
                XCTAssertEqual(implicitPage.bounds(for: .mediaBox).width, paper.frame.width, accuracy: 0.01)
                XCTAssertEqual(implicitPage.bounds(for: .mediaBox).height, paper.frame.height, accuracy: 0.01)
            }
            XCTAssertEqual(legacyNil, original)
            XCTAssertNil(legacyNil.customSystemSpacingScale)
        }
    }
    #endif

    private func fixture(style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Current compact default", measureCount: 24, layoutStyle: style)
        chart.sourcePDFLibraryItemID = UUID()
        var measures = chart.measures
        for index in measures.indices { measures[index].authoringState = .committed }
        chart.systems = measures.enumerated().map { index, measure in
            ChartSystem(id: UUID(), index: index, spacingMode: .automatic,
                lineBreakRule: .forced, measures: [measure])
        }
        for (index, id) in chart.measures.map(\.id).enumerated() {
            let text = index.isMultiple(of: 2) ? "Cmaj7" : "G7/B"
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text),
                rawInput: text, to: id, atFraction: 0.25))
        }
        return chart
    }

    private func currentLayout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            systemSpacingResolution: .current)
    }

    private func assertSamePlan(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout,
        file: StaticString = #filePath, line: UInt = #line) {
        func membership(_ layout: LeadSheetPageLayout) -> [[UUID]] {
            layout.pages.map { page in
                layout.systems.filter { page.systemIDs.contains($0.id) }
                    .flatMap(\.measures).compactMap(\.sourceMeasureID)
            }
        }
        XCTAssertEqual(actual.header, expected.header, file: file, line: line)
        XCTAssertEqual(actual.pageBounds, expected.pageBounds, file: file, line: line)
        XCTAssertEqual(actual.pages.map(\.frame), expected.pages.map(\.frame), file: file, line: line)
        XCTAssertEqual(membership(actual), membership(expected), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        let a = actual.systems.flatMap(\.measures), e = expected.systems.flatMap(\.measures)
        XCTAssertEqual(a.compactMap(\.sourceMeasureID), e.compactMap(\.sourceMeasureID), file: file, line: line)
        XCTAssertEqual(a.map(\.frame), e.map(\.frame), file: file, line: line)
        XCTAssertEqual(a.map(\.staffFrame), e.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.chordBandFrame), e.map(\.chordBandFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.writableFrame), e.map(\.writableFrame), file: file, line: line)
    }
}
