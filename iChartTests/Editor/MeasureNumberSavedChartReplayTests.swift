#if canImport(UIKit) && canImport(PencilKit)
import CryptoKit
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Explicit private input only. JSON/assertions contain no titles, object IDs,
/// chord text or drawing bytes. Rendered pages stay in the private output folder.
@MainActor
final class MeasureNumberSavedChartReplayTests: XCTestCase {
    func testSelectedSavedChartNumberAlignmentAndPrivatePageRendering() throws {
        let env = ProcessInfo.processInfo.environment
        guard let input = env["ICHART_NUMBER_REPLAY_INPUT"],
              let destination = env["ICHART_NUMBER_REPLAY_OUTPUT"] else {
            throw XCTSkip("Explicit private number replay input/output required")
        }
        let source = URL(fileURLWithPath: input).standardizedFileURL.resolvingSymlinksInPath()
        let output = URL(fileURLWithPath: destination, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL
        guard source.path.hasPrefix("/"), output.path.hasPrefix("/"), output != source,
              !output.path.hasPrefix(source.deletingLastPathComponent().path + "/"),
              !output.path.hasPrefix(checkout.path + "/"),
              !FileManager.default.fileExists(atPath: output.path) else {
            throw ReplayError.unsafeOrExistingOutput
        }
        let bytes: Data
        let snapshot: ChartLibrarySnapshot
        do {
            bytes = try Data(contentsOf: source)
            snapshot = try ChartPersistenceCoders.decoder.decode(ChartLibrarySnapshot.self, from: bytes)
        } catch { throw ReplayError.invalidPrivateInput }
        guard let chart = snapshot.charts.first(where: { $0.id == snapshot.selectedChartID }) else {
            throw ReplayError.noSelectedChart
        }
        let originalSnapshot = snapshot
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        var variants: [(String, Chart)] = [("saved", chart)]
        if chart.layoutStyle != .simpleChordSheet {
            var simple = chart
            simple.layoutStyle = .simpleChordSheet
            variants.append(("diagnostic-simple", simple))
        }
        var records: [LaneReport] = []
        var modelsUnchanged = true
        // Finish all private rendering and report writes before alignment
        // assertions, even when the existing placement is the red baseline.
        for (name, candidate) in variants {
            let original = candidate
            let width = LeadSheetFreeInkDocumentLayoutPolicy.resolvedCanvasWidth(
                retainedWidth: nil, chart: candidate,
                viewportWidth: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth)
            let cache = EditorCanvasGeometryCache()
            let logicalSize = CGSize(width: width,
                height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight)
            let editorSize = CGSize(width: width,
                height: cache.canvasHeight(for: candidate, pageSize: logicalSize))
            let editorLayout = cache.pageLayout(for: candidate, pageSize: editorSize)
            let editorPainter = ChartPDFRenderer(chart: candidate, exportContext: .standard)
            records.append(try renderAndMeasure(candidate, layout: editorLayout,
                painter: editorPainter, name: name + "-editor", output: output))
            let exported = PDFChartExporter.chartForPDF(candidate)
            let pdfPainter = ChartPDFRenderer(chart: exported, exportContext: .standard)
            records.append(try renderAndMeasure(exported, layout: pdfPainter.layout(),
                painter: pdfPainter, name: name + "-pdf", output: output))
            modelsUnchanged = modelsUnchanged && candidate == original
        }
        let after = try Data(contentsOf: source)
        let report = ReplayReport(sourceSHA256Before: sha(bytes), sourceSHA256After: sha(after),
            sourceUnchanged: after == bytes, modelUnchanged: modelsUnchanged && snapshot == originalSnapshot,
            lanes: records)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let reportURL = output.appendingPathComponent("measure-number-layout-report.json")
        try encoder.encode(report).write(to: reportURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: reportURL.path)

        XCTAssertTrue(report.sourceUnchanged, "private_input_changed")
        XCTAssertTrue(report.modelUnchanged, "layout_or_render_mutated_model")
        for lane in records {
            XCTAssertTrue(lane.allSystemsHavePreparedLabels, "missing_final_prepared_labels")
            XCTAssertGreaterThan(lane.labels.count, 0, "no_visible_number_labels")
            XCTAssertEqual(lane.unmatchedLabelCount, 0, "number_has_no_owning_measure")
            XCTAssertEqual(lane.labels.map(\.ordinal).sorted(), lane.expectedLabelOrdinals,
                "eligible_labels_were_suppressed")
            for label in lane.labels {
                XCTAssertLessThanOrEqual(abs(label.dx), 0.5,
                    "number_not_aligned_with_own_leading_barline")
                XCTAssertLessThanOrEqual(abs(label.dy), 1,
                    "number_not_attached_above_own_staff_barline")
                XCTAssertGreaterThan(label.ordinal, 1, "measure_one_must_not_be_labeled")
                XCTAssertLessThanOrEqual(label.ordinal, 1000, "label_exceeds_display_ceiling")
                // Overlap remains recorded for inspection; the requested
                // policy keeps eligible numbers visible at their barlines.
            }
        }
    }

    private func renderAndMeasure(_ chart: Chart, layout: LeadSheetPageLayout,
        painter: ChartPDFRenderer, name: String, output: URL) throws -> LaneReport {
        for paper in layout.pages {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let image = UIGraphicsImageRenderer(size: paper.frame.size, format: format).image { context in
                context.cgContext.translateBy(x: -paper.frame.minX, y: -paper.frame.minY)
                painter.drawLeadSheetPage(layout, paperPage: paper, drawsPaper: true, in: context.cgContext)
            }
            guard let data = image.pngData() else { throw ReplayError.renderFailed }
            let url = output.appendingPathComponent("\(name)-page-\(paper.index + 1).png")
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        var ordinals: [UUID: Int] = [:]
        for (index, measure) in chart.measures.enumerated() { ordinals[measure.id] = index + 1 }
        var labels: [LabelReport] = []
        var unmatched = 0
        for (systemIndex, system) in layout.systems.enumerated() {
            let pageIndex = layout.pages.first(where: { $0.systemIDs.contains(system.id) })?.index ?? -1
            // Deliberately inspect the final prepared pass. Calling renderer's
            // fallback would conceal a missing final-page placement result.
            for number in system.measureNumberLabels ?? [] {
                guard let measure = system.measures.first(where: { $0.sourceMeasureID == number.measureID }),
                      let ordinal = ordinals[number.measureID] else { unmatched += 1; continue }
                let expectedX = measure.leadingBarlineX + 4
                let expectedY = measure.staffFrame.minY
                    - number.frame.height - 3
                let renderer = LeadSheetNotationRenderer(chart: chart)
                let music = system.measures.flatMap { measure in
                    [measure.staffFrame] + measure.chordLayouts.map { renderer.chordPaintedBounds(for: $0) }
                        + measure.noteLayouts.map { $0.paintedBounds(for: chart) }
                }
                labels.append(LabelReport(ordinal: number.number, sourceMeasureOrdinal: ordinal,
                    pageIndex: pageIndex, systemIndex: systemIndex,
                    leadingBarlineX: measure.leadingBarlineX,
                    trailingBarlineX: measure.trailingBarlineFrame.midX,
                    frame: Rect(number.frame), dx: number.frame.minX - expectedX,
                    dy: number.frame.minY - expectedY,
                    overlapsPaintedMusic: music.contains { number.frame.intersects($0) }))
            }
        }
        return LaneReport(lane: name, style: chart.layoutStyle.rawValue,
            pageCount: layout.pages.count, systemCount: layout.systems.count,
            allSystemsHavePreparedLabels: layout.systems.allSatisfy { $0.measureNumberLabels != nil },
            unmatchedLabelCount: unmatched,
            expectedLabelOrdinals: chart.showsMeasureNumbers
                ? ChartMeasureNumberDisplay.numbers(in: chart).values.filter {
                    $0 > 1 && $0 <= 1000 && $0 % chart.resolvedMeasureNumberInterval == 0
                }.sorted() : [],
            labels: labels)
    }

    private func sha(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private struct Rect: Encodable {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        init(_ frame: CGRect) { x = frame.minX; y = frame.minY; width = frame.width; height = frame.height }
    }
    private struct LabelReport: Encodable {
        let ordinal: Int
        let sourceMeasureOrdinal: Int
        let pageIndex: Int
        let systemIndex: Int
        let leadingBarlineX: CGFloat
        let trailingBarlineX: CGFloat
        let frame: Rect
        let dx: CGFloat
        let dy: CGFloat
        let overlapsPaintedMusic: Bool
    }
    private struct LaneReport: Encodable {
        let lane: String
        let style: String
        let pageCount: Int
        let systemCount: Int
        let allSystemsHavePreparedLabels: Bool
        let unmatchedLabelCount: Int
        let expectedLabelOrdinals: [Int]
        let labels: [LabelReport]
    }
    private struct ReplayReport: Encodable {
        let sourceSHA256Before: String
        let sourceSHA256After: String
        let sourceUnchanged: Bool
        let modelUnchanged: Bool
        let lanes: [LaneReport]
    }
    private enum ReplayError: Error {
        case unsafeOrExistingOutput, invalidPrivateInput, noSelectedChart, renderFailed
    }
}
#endif
