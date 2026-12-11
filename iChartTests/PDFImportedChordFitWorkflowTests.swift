import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PDFKit) && canImport(PencilKit)
import PDFKit
import PencilKit
import UIKit
#endif

final class PDFImportedChordFitWorkflowTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testDraftProvenanceSurvivesCorrectionManualOverrideResetAndReopen() throws {
        for style in styles {
            var chart = try draft(style: style).makeChart(sourcePDFLibraryItemID: UUID())
            let ids = chart.measures.flatMap(\.chordEvents).map(\.id)
            let positions = chart.measures.flatMap(\.chordEvents).map(\.startPosition)
            try assertImportedProvenance(in: chart)
            let chordID = try XCTUnwrap(ids.first)
            XCTAssertTrue(chart.replaceChordEvent(chordID,
                with: try ChordSymbolParser.parse("Ebmaj7(#11)/Bb"), rawInput: "Ebmaj7(#11)/Bb"))
            try assertImportedProvenance(in: chart)
            let measureID = try XCTUnwrap(chart.measureContainingChordEvent(id: chordID)?.id)
            XCTAssertTrue(chart.moveChordEventInCommittedChordLane(chordID, to: measureID,
                atFraction: nil, visualFraction: 0.18, preserveMusicalPlacement: true))
            let beforeWidth = try XCTUnwrap(layout(chart).systems.flatMap(\.measures).flatMap(\.chordLayouts)
                .first { $0.id == chordID })
            chart.setChordEventManualHorizontalScale(0.61, for: chordID)
            XCTAssertEqual(chart.chordEvent(id: chordID)?.manualHorizontalScale, 0.61)
            let manual = try XCTUnwrap(layout(chart).systems.flatMap(\.measures).flatMap(\.chordLayouts)
                .first { $0.id == chordID })
            XCTAssertEqual(manual.horizontalCompressionScale, 0.61, accuracy: 0.000001)
            XCTAssertEqual(manual.renderFontSize, beforeWidth.renderFontSize)
            XCTAssertEqual(manual.frame.height, beforeWidth.frame.height)
            try assertImportedProvenance(in: chart)
            XCTAssertTrue(EditorChordWidthAdjustmentPolicy.resetWidth(for: chordID, in: &chart))
            XCTAssertNil(chart.chordEvent(id: chordID)?.manualHorizontalScale)
            XCTAssertEqual(chart.chordEvent(id: chordID)?.manualVisualLaneFraction, 0.18)
            let automatic = try XCTUnwrap(layout(chart).systems.flatMap(\.measures).flatMap(\.chordLayouts)
                .first { $0.id == chordID })
            XCTAssertLessThan(automatic.horizontalCompressionScale, 1,
                "Reset must resume import fitting even when the user has chosen a visual left position")
            XCTAssertEqual(automatic.frame.minX, manual.frame.minX, accuracy: 0.000001)
            XCTAssertEqual(automatic.frame.height, manual.frame.height)
            XCTAssertEqual(automatic.renderFontSize, manual.renderFontSize)
            try assertImportedProvenance(in: chart)
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.id), ids)
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.startPosition), positions)
            let data = try ChartPersistenceCoders.encoder.encode(chart)
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: data)
            XCTAssertEqual(reopened, chart)
            XCTAssertEqual(try ChartPersistenceCoders.encoder.encode(reopened), data)
            try assertImportedProvenance(in: reopened)
        }
    }

    func testOrdinaryLegacyEventKeepsItsWidthsAndOmitsImportProvenanceOnReopen() throws {
        for style in styles {
            var chart = Chart.blank(title: "Ordinary legacy width fixture", measureCount: 1, layoutStyle: style)
            chart.createdAt = Date(timeIntervalSinceReferenceDate: 100)
            chart.updatedAt = chart.createdAt
            chart.systems[0].measures[0].chordEvents = [ChordEvent(id: UUID(),
                symbol: try ChordSymbolParser.parse("Dbmaj7(#11)/Ab"), spellingIntent: .explicit,
                startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
                duration: .slash, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
                rawInput: "Dbmaj7(#11)/Ab", manualDisplayWidth: 49,
                manualDisplayScale: 0.8, manualHorizontalScale: 0.72,
                manualLaneFraction: 0.2, manualVisualLaneFraction: 0.25)]
            let original = chart
            let bytes = try ChartPersistenceCoders.encoder.encode(chart)
            let object = try XCTUnwrap(eventObjects(in: chart).first)
            XCTAssertNil(object["automaticallyFitsImportedSlot"], "Ordinary chords must not be opted into PDF fitting")
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: bytes)
            XCTAssertEqual(reopened, original)
            XCTAssertEqual(try ChartPersistenceCoders.encoder.encode(reopened), bytes)
            XCTAssertNil(try eventObjects(in: reopened).first?["automaticallyFitsImportedSlot"])
        }
    }

    func testReviewAndSavedDraftKeepComparableGeometryAcrossCorrectionsInBothStyles() throws {
        for style in styles {
            let sourceID = UUID()
            var source = draft(style: style)
            for replacement in ["Dbmaj7(#11)/Ab G7(b9)", "C7 G7"] {
                source.rows[0][0] = replacement
                let preview = try PDFChartReviewPreview.make(from: source, sourcePDFLibraryItemID: sourceID)
                let saved = try source.makeChart(sourcePDFLibraryItemID: sourceID)
                let previewLayout = layout(preview.chart)
                let savedLayout = layout(saved)
                for (rowIndex, row) in source.rows.enumerated() {
                    for text in row {
                        XCTAssertNil(source.reviewIssue(forMeasure: text, rowIndex: rowIndex))
                    }
                }
                XCTAssertEqual(preview.chart.sourcePDFLibraryItemID, saved.sourcePDFLibraryItemID)
                XCTAssertEqual(preview.chart.measures.flatMap(\.chordEvents).map(\.symbol),
                    saved.measures.flatMap(\.chordEvents).map(\.symbol))
                XCTAssertEqual(preview.chart.measures.flatMap(\.chordEvents).map(\.startPosition),
                    saved.measures.flatMap(\.chordEvents).map(\.startPosition))
                XCTAssertEqual(previewLayout.paperFrames, savedLayout.paperFrames)
                XCTAssertEqual(previewLayout.systems.map(\.frame), savedLayout.systems.map(\.frame))
                let previewChords = previewLayout.systems.flatMap(\.measures).flatMap(\.chordLayouts)
                let savedChords = savedLayout.systems.flatMap(\.measures).flatMap(\.chordLayouts)
                XCTAssertEqual(previewChords.map(\.frame), savedChords.map(\.frame),
                    "Preview and saved engraving must use the same fitting geometry, compared by source order")
                XCTAssertEqual(previewChords.map(\.horizontalCompressionScale), savedChords.map(\.horizontalCompressionScale))
                XCTAssertEqual(previewChords.map(\.renderFontSize), savedChords.map(\.renderFontSize))
            }
        }
    }

    func testDenseValidImportedChordsStayEditableAndSavableWhenFittingNeedsAttention() throws {
        let text = "Dbmaj7(#11)/Ab Ebmaj7(#11)/Bb Abmaj7(#11)/Eb Bbmaj7(#11)/F"
        for style in styles {
            let source = PDFEditableChartDraft(title: "Dense valid import", rows: [[text, text, text, text]],
                drawnBarlineRows: [0], layoutStyle: style)
            XCTAssertNil(source.reviewIssue(forMeasure: text, rowIndex: 0),
                "A fitting warning must not turn valid chord grammar into a correction blocker")
            let sourceID = UUID()
            let preview = try PDFChartReviewPreview.make(from: source, sourcePDFLibraryItemID: sourceID)
            let saved = try source.makeChart(sourcePDFLibraryItemID: sourceID)
            XCTAssertEqual(saved.measures.flatMap(\.chordEvents).count, 16)
            XCTAssertEqual(preview.chart.measures.flatMap(\.chordEvents).map(\.symbol),
                saved.measures.flatMap(\.chordEvents).map(\.symbol),
                "A readability warning must leave every valid chord engraved and available for correction")
        }
    }

    #if canImport(UIKit) && canImport(PDFKit) && canImport(PencilKit)
    func testRepositoryReopenAndActualPDFExportPreserveImportedMusicAndInkInBothStyles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            let sourceID = UUID()
            var chart = try draft(style: style).makeChart(sourcePDFLibraryItemID: sourceID)
            let originalInk = sourceArchive()
            chart.systems[0].measures[0].chordEvents[0].sourceInkData = originalInk
            let pageInk = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(originalInk))
            XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(try PKDrawing(data: pageInk)))
            chart.pageHandwrittenNotationData = pageInk
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue)-library.json"))
            let snapshot = ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free)
            try repository.saveSnapshot(snapshot)
            let savedBytes = try Data(contentsOf: repository.url)
            let reopened = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
            XCTAssertEqual(reopened, chart)
            XCTAssertEqual(reopened.sourcePDFLibraryItemID, sourceID)
            XCTAssertEqual(reopened.measures.map(\.id), chart.measures.map(\.id))
            XCTAssertEqual(reopened.measures.flatMap(\.chordEvents).map(\.id), chart.measures.flatMap(\.chordEvents).map(\.id))
            XCTAssertEqual(reopened.measures.flatMap(\.chordEvents).map(\.sourceInkData), chart.measures.flatMap(\.chordEvents).map(\.sourceInkData))
            XCTAssertEqual(reopened.measures[0].chordEvents[0].sourceInkData, originalInk)
            XCTAssertEqual(reopened.pageHandwrittenNotationData, pageInk)
            let exporter = PDFChartExporter(exportDirectory: directory.appendingPathComponent("exports"))
            let exported = try await exporter.exportPDF(for: reopened)
            let pdf = try XCTUnwrap(PDFDocument(url: exported.url))
            let exportLayout = ChartPDFRenderer(chart: PDFChartExporter.chartForPDF(reopened), exportContext: .standard).layout()
            XCTAssertEqual(pdf.pageCount, exportLayout.pages.count)
            XCTAssertEqual(exported.pageCount, pdf.pageCount)
            XCTAssertNotNil(pdf.string?.range(of: chart.title, options: .caseInsensitive))
            XCTAssertGreaterThan(try Data(contentsOf: exported.url).count, 2_000)
            XCTAssertEqual(try Data(contentsOf: repository.url), savedBytes, "Export must not rewrite the saved chart or ink")
            XCTAssertEqual(try repository.loadSnapshot()?.charts.first, chart)
        }
    }

    private func sourceArchive() -> Data {
        let points = [CGPoint(x: 16, y: 20), CGPoint(x: 21, y: 12), CGPoint(x: 28, y: 20)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 100))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor), path: path,
            transform: .identity, mask: nil, randomSeed: 72)]).dataRepresentation()
    }
    #endif

    private func draft(style: ChartLayoutStyle) -> PDFEditableChartDraft {
        PDFEditableChartDraft(title: "Imported fitting workflow", rows: [["Dbmaj7(#11)/Ab G7(b9)", "C7", "F", "Bb"]],
            drawnBarlineRows: [0], layoutStyle: style)
    }

    private func assertImportedProvenance(in chart: Chart, file: StaticString = #filePath, line: UInt = #line) throws {
        let events = try eventObjects(in: chart)
        XCTAssertEqual(events.count, 5, file: file, line: line)
        for event in events {
            XCTAssertEqual(event["automaticallyFitsImportedSlot"] as? Bool, true,
                "Only imported events receive persisted, recomputable fitting provenance", file: file, line: line)
        }
    }

    private func eventObjects(in chart: Chart) throws -> [[String: Any]] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
        return try XCTUnwrap(root["systems"] as? [[String: Any]])
            .flatMap { $0["measures"] as? [[String: Any]] ?? [] }
            .flatMap { $0["chordEvents"] as? [[String: Any]] ?? [] }
    }

    private func layout(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1_400))
    }
}
