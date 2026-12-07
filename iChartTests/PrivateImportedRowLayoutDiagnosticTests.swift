#if canImport(UIKit) && canImport(PDFKit)
import CryptoKit
import Foundation
import PDFKit
import UIKit
import XCTest
@testable import iChart

/// Opt-in measurements, not a musical-correctness oracle. No private input,
/// title, chord text, paths or rendered images enter the JSON report/test log.
/// Optional PNGs contain the chart and remain only in the chosen private folder.
@MainActor
final class PrivateImportedRowLayoutDiagnosticTests: XCTestCase {
    func testPrivatePDFCanonicalRowLayoutWhenExplicitlyEnabled() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let inputPath = env["ICHART_PRIVATE_ROW_LAYOUT_PDF"],
              let outputPath = env["ICHART_PRIVATE_ROW_LAYOUT_OUTPUT_DIR"] else {
            throw XCTSkip("Set an explicit private input PDF and private output directory to run this diagnostic.")
        }
        guard inputPath.hasPrefix("/"), outputPath.hasPrefix("/") else { throw DiagnosticError.unsafeOutput }
        let input = URL(fileURLWithPath: inputPath).standardizedFileURL.resolvingSymlinksInPath()
        let output = URL(fileURLWithPath: outputPath, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .standardizedFileURL.resolvingSymlinksInPath()
        guard output != input, output != checkout, !output.path.hasPrefix(checkout.path + "/") else {
            throw DiagnosticError.unsafeOutput
        }
        let reportURL = output.appendingPathComponent("row-layout-report.json")
        guard !FileManager.default.fileExists(atPath: reportURL.path) else { throw DiagnosticError.existingOutput }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let before = try fingerprint(input)
        var report: [String: Any] = ["schemaVersion": 2, "diagnosticOnly": true,
            "sourceSHA256Before": before.sha256, "sourceByteCountBefore": before.count,
            "renderPNGsRequested": env["ICHART_PRIVATE_ROW_LAYOUT_RENDER_PNGS"] == "1"]
        let started = Date()
        let draft: PDFEditableChartDraft
        do {
            // Run the production reader before any diagnostic PDF rendering or
            // font registration, matching the ordinary import entry point.
            draft = try await PDFEditableChartReader.read(from: input,
                title: env["ICHART_PRIVATE_ROW_LAYOUT_TITLE"] ?? input.deletingPathExtension().lastPathComponent)
        } catch {
            report["status"] = "readerFailed"
            report["errorType"] = String(reflecting: type(of: error))
            report["readDurationSeconds"] = Date().timeIntervalSince(started)
            let after = try fingerprint(input)
            report["sourceSHA256After"] = after.sha256
            report["sourceByteCountAfter"] = after.count
            report["sourceUnchanged"] = before == after
            try write(report, to: reportURL)
            XCTFail("Production PDF read failed; inspect the private aggregate diagnostic report.")
            return
        }
        report["readDurationSeconds"] = Date().timeIntervalSince(started)
        report["sourceRowCount"] = draft.rows.count
        report["sourceMeasureCountByRow"] = draft.rows.map(\.count)
        report["sourceChordCountByMeasure"] = draft.rows.map { $0.map { $0.split(whereSeparator: \.isWhitespace).count } }
        report["grammarIssueCount"] = draft.rows.enumerated().reduce(0) { total, row in
            total + row.element.filter { draft.reviewIssue(forMeasure: $0, rowIndex: row.offset) != nil }.count
        }
        let sourceID = UUID()
        var styles: [[String: Any]] = []
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            do {
                var selected = draft
                selected.layoutStyle = style
                let preview = try PDFChartReviewPreview.make(from: selected, sourcePDFLibraryItemID: sourceID)
                let final = try? selected.makeChart(sourcePDFLibraryItemID: sourceID)
                let chart = final ?? preview.chart
                let pdfRenderer = ChartPDFRenderer(chart: PDFChartExporter.chartForPDF(chart), exportContext: .standard)
                let page = pdfRenderer.layout()
                var record = try measurements(chart, page: page)
                record["style"] = style.rawValue
                record["conversionReady"] = final != nil
                record["measurementSource"] = final == nil ? "sanitizedReviewPreview" : "savableChart"
                record["reviewIssueCount"] = preview.issues.count
                if env["ICHART_PRIVATE_ROW_LAYOUT_RENDER_PNGS"] == "1" {
                    var rendered = 0
                    for paper in page.pages {
                        let format = UIGraphicsImageRendererFormat()
                        format.scale = 1
                        format.opaque = true
                        let image = UIGraphicsImageRenderer(size: paper.frame.size, format: format).image { context in
                            context.cgContext.translateBy(x: -paper.frame.minX, y: -paper.frame.minY)
                            pdfRenderer.drawLeadSheetPage(page, paperPage: paper, drawsPaper: true, in: context.cgContext)
                        }
                        let png = try XCTUnwrap(image.pngData())
                        let url = output.appendingPathComponent("\(style.rawValue)-page-\(paper.index + 1).png")
                        guard !FileManager.default.fileExists(atPath: url.path) else { throw DiagnosticError.existingOutput }
                        try png.write(to: url, options: .atomic)
                        rendered += 1
                    }
                    record["renderedPNGPageCount"] = rendered
                }
                styles.append(record)
            } catch {
                styles.append(["style": style.rawValue, "status": "measurementFailed",
                    "errorType": String(reflecting: type(of: error))])
                XCTFail("A style diagnostic failed; inspect the private aggregate report.")
            }
        }
        let after = try fingerprint(input)
        report["status"] = "completed"
        report["styles"] = styles
        report["sourceSHA256After"] = after.sha256
        report["sourceByteCountAfter"] = after.count
        report["sourceUnchanged"] = before == after
        report["totalDurationSeconds"] = Date().timeIntervalSince(started)
        try write(report, to: reportURL)
        XCTAssertEqual(before.sha256, after.sha256, "The diagnostic must not modify its input PDF")
        XCTAssertEqual(before.count, after.count)
    }

    private func measurements(_ chart: Chart, page: LeadSheetPageLayout) throws -> [String: Any] {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
        let modelRows = try XCTUnwrap(object["systems"] as? [[String: Any]])
        let encodedEvents = modelRows.flatMap { $0["measures"] as? [[String: Any]] ?? [] }
            .flatMap { $0["chordEvents"] as? [[String: Any]] ?? [] }
        let automaticIDs = Set<UUID>(encodedEvents.compactMap { event in
            guard event["automaticallyFitsImportedSlot"] as? Bool == true,
                  let value = event["id"] as? String else { return nil }
            return UUID(uuidString: value)
        })
        var sources: [UUID: (row: Int, column: Int)] = [:]
        var rowRecords: [[String: Any]] = []
        var eventByID: [UUID: ChordEvent] = [:]
        for (row, system) in chart.systems.enumerated() {
            rowRecords.append(["sourceRowIndex": row, "measureCount": system.measures.count,
                "usesImportedFullRowWidth": modelRows[row]["usesImportedFullRowWidth"] ?? NSNull()])
            for (column, measure) in system.measures.enumerated() {
                sources[measure.id] = (row, column)
                for event in measure.chordEvents { eventByID[event.id] = event }
            }
        }
        let renderer = LeadSheetNotationRenderer(chart: chart)
        var compressed = 0
        var atFloor = 0
        var nextPaintOverlaps = 0
        var measureContentOverruns = 0
        var visualRows: [[String: Any]] = []
        for (row, system) in page.systems.enumerated() {
            let paper = page.pages.first { $0.systemIDs.contains(system.id) }
            var measureRecords: [[String: Any]] = []
            var sourceRows = Set<Int>()
            for (column, measure) in system.measures.enumerated() {
                let source = measure.sourceMeasureID.flatMap { sources[$0] }
                if let source { sourceRows.insert(source.row) }
                let chords = measure.chordLayouts.sorted { $0.frame.minX < $1.frame.minX }
                // Renderer-derived glyph/vector bounds use the same production
                // fonts and origins as drawing. They are not an independent
                // raster measurement or a typography-advance width.
                let paintBounds = chords.map { chord in
                    let fit = renderer.chordRenderFit(for: chord)
                    return renderer.chordPaintedBounds(for: chord, primaryFontSize: fit.rootFontSize,
                        horizontalScale: fit.horizontalScale, paintOutset: 0)
                }
                var chordRecords: [[String: Any]] = []
                for (ordinal, chord) in chords.enumerated() {
                    let fit = renderer.chordRenderFit(for: chord)
                    let layoutRight = ordinal + 1 < chords.count ? chords[ordinal + 1].frame.minX : measure.chordBandFrame.maxX
                    let paint = paintBounds[ordinal]
                    let nextPaint = ordinal + 1 < paintBounds.count ? paintBounds[ordinal + 1] : nil
                    let gapToNextPaint = nextPaint.map { $0.minX - paint.maxX }
                    let contentEndOverrun = max(0, paint.maxX - measure.chordBandFrame.maxX)
                    let minimumPaint = renderer.chordPaintedBounds(for: chord, primaryFontSize: fit.rootFontSize,
                        horizontalScale: 0.35, paintOutset: 0)
                    if fit.horizontalScale < 0.999999 { compressed += 1 }
                    if abs(fit.horizontalScale - 0.35) < 0.000001 { atFloor += 1 }
                    if let gapToNextPaint, gapToNextPaint < -0.001 { nextPaintOverlaps += 1 }
                    if contentEndOverrun > 0.001 { measureContentOverruns += 1 }
                    let event = eventByID[chord.id]
                    chordRecords.append(["ordinal": ordinal, "layoutBox": frame(chord.frame),
                        "naturalTypographicWidth": number(fit.naturalWidth),
                        "compressedTypographicWidth": number(fit.renderedWidth),
                        "rendererPaintBounds": frame(paint), "rendererPaintWidth": number(paint.width),
                        "minimumScaleRendererPaintBounds": frame(minimumPaint),
                        "compressionScale": number(fit.horizontalScale), "fontSize": number(fit.rootFontSize),
                        "minimumReadableTypographicWidth": number(fit.minimumReadableWidth),
                        "typographicBudgetUntilNextLayoutStartOrContentEnd": number(layoutRight - chord.frame.minX),
                        "nextChordRendererPaintBounds": nextPaint.map { frame($0) as Any } ?? NSNull(),
                        "rendererPaintGapToNextChord": gapToNextPaint.map { number($0) } ?? NSNull(),
                        "rendererPaintHorizontalOverlapWithNextChord": gapToNextPaint.map { number(max(0, -$0)) } ?? NSNull(),
                        "rendererPaintBoxesIntersectNextChord": nextPaint.map { paint.intersects($0) as Any } ?? NSNull(),
                        "rendererPaintOverrunOfMeasureContentEnd": number(contentEndOverrun),
                        "rendererPaintGapToTrailingBarlineFrame": number(measure.trailingBarlineFrame.minX - paint.maxX),
                        "automaticallyFitsImportedSlot": automaticIDs.contains(chord.id),
                        "manualSizeOverride": event.map { $0.manualHorizontalScale != nil || $0.manualDisplayScale != nil || $0.manualDisplayWidth != nil } ?? false,
                        "manualLeftPosition": event?.manualVisualLaneFraction != nil])
                }
                measureRecords.append(["visualColumnIndex": column,
                    "sourceRowIndex": source.map { $0.row as Any } ?? NSNull(),
                    "sourceColumnIndex": source.map { $0.column as Any } ?? NSNull(),
                    "isOpen": measure.isOpen, "isSourceMeasure": source != nil,
                    "frame": frame(measure.frame), "staffFrame": frame(measure.staffFrame),
                    "chordBand": frame(measure.chordBandFrame),
                    "trailingBarlineFrame": frame(measure.trailingBarlineFrame), "chordCount": chords.count,
                    "chords": chordRecords])
            }
            visualRows.append(["visualRowIndex": row, "pageIndex": paper.map { $0.index as Any } ?? NSNull(),
                "sourceRowIndices": sourceRows.sorted(), "frame": frame(system.frame),
                "paperFrame": paper.map { frame($0.frame) as Any } ?? NSNull(),
                "visualMeasureCount": system.measures.count, "measures": measureRecords])
        }
        return ["status": "measured", "pageCount": page.pages.count, "canvasBounds": frame(page.pageBounds),
            "modelRowCount": chart.systems.count, "visualRowCount": page.systems.count,
            "twoBarModelRowCount": chart.systems.filter { $0.measures.count == 2 }.count,
            "fourChordCellsInTwoBarRows": chart.systems.filter { $0.measures.count == 2 }
                .flatMap(\.measures).filter { $0.chordEvents.count == 4 }.count,
            "measureCount": chart.measures.count, "chordCount": eventByID.count,
            "compressedChordCount": compressed, "minimumScaleChordCount": atFloor,
            "rendererPaintBoundsSource": "productionRendererGlyphAndVectorBounds",
            "independentRasterMeasurement": false, "rendererPaintOutset": 0,
            "rendererPaintHorizontalOverlapChordCount": nextPaintOverlaps,
            "rendererPaintContentEndOverrunChordCount": measureContentOverruns,
            "modelRows": rowRecords, "visualRows": visualRows]
    }

    private func number(_ value: CGFloat) -> Any { value.isFinite ? Double(value) as Any : NSNull() }
    private func frame(_ value: CGRect) -> [String: Any] {
        ["x": number(value.minX), "y": number(value.minY), "width": number(value.width), "height": number(value.height)]
    }
    private func write(_ report: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }
    private struct Fingerprint: Equatable { let sha256: String; let count: Int }
    private func fingerprint(_ url: URL) throws -> Fingerprint {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var count = 0
        while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
            hash.update(data: chunk)
            count += chunk.count
        }
        return Fingerprint(sha256: hash.finalize().map { String(format: "%02x", $0) }.joined(), count: count)
    }
    private enum DiagnosticError: Error { case unsafeOutput, existingOutput }
}
#endif
