#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import UIKit
import XCTest
@testable import iChart

/// Paint proof is separate from the source-reader/model tests: expected stroke
/// counts come from this synthetic source, never the production detector.
@MainActor
final class PDFBoundaryExportRenderingTests: XCTestCase {
    func testImportedSingleDoubleAndFinalBarsAreActuallyPaintedInBothStylePDFs() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceID = UUID()
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = PDFEditableChartDraft(title: "Imported boundary paint fixture",
                rows: [["Cmaj7", "Dm7/F G7/B", "G7", "C"]], staffPageNumbers: [1])
            draft.layoutStyle = style
            draft.importedMeasureBarlines = [
                .init(location: .init(rowIndex: 0, measureIndex: 0), leading: .single, trailing: .single),
                .init(location: .init(rowIndex: 0, measureIndex: 1), trailing: .double),
                .init(location: .init(rowIndex: 0, measureIndex: 2), trailing: .single),
                .init(location: .init(rowIndex: 0, measureIndex: 3), trailing: .final)
            ]
            let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
            let sourceChart = chart
            let repositoryURL = directory.appendingPathComponent("\(style.rawValue).json")
            let repository = FileChartRepository(url: repositoryURL)
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                entitlements: .free))
            let repositoryBytes = try Data(contentsOf: repositoryURL)
            let loaded = try XCTUnwrap(repository.loadSnapshot())
            XCTAssertEqual(loaded.charts, [sourceChart])
            XCTAssertEqual(loaded.selectedChartID, chart.id)
            let reopened = try XCTUnwrap(loaded.charts.first)
            XCTAssertEqual(reopened.sourcePDFLibraryItemID, sourceID)

            let exporter = PDFChartExporter(exportDirectory: directory.appendingPathComponent("Exports"))
            let exported = try await exporter.exportPDF(for: reopened, context: .standard)
            let pdfAttachment = XCTAttachment(contentsOfFile: exported.url)
            pdfAttachment.name = "\(style.rawValue) imported barline paint PDF"
            pdfAttachment.lifetime = .keepAlways
            add(pdfAttachment)
            let document = try XCTUnwrap(PDFDocument(url: exported.url))
            let layoutWidth = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: reopened)
                ?? LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: reopened,
                pageSize: CGSize(width: layoutWidth, height: 1_100))
            XCTAssertEqual(document.pageCount, layout.pages.count)
            var images: [Int: UIImage] = [:]
            for paperPage in layout.pages {
                let page = try XCTUnwrap(document.page(at: paperPage.index))
                XCTAssertEqual(page.bounds(for: .mediaBox).size.width, paperPage.frame.width, accuracy: 0.01)
                XCTAssertEqual(page.bounds(for: .mediaBox).size.height, paperPage.frame.height, accuracy: 0.01)
                let image = rasterize(page)
                images[paperPage.index] = image
                let png = XCTAttachment(image: image)
                png.name = "\(style.rawValue) exported boundary paint page \(paperPage.index + 1)"
                png.lifetime = .keepAlways
                add(png)
            }

            let opening = try locate(chart.measures[0].id, in: layout)
            let interior = try locate(chart.measures[1].id, in: layout)
            let final = try locate(chart.measures[3].id, in: layout)
            let targets: [(String, LeadSheetSystemLayout, LeadSheetMeasureLayout, CGFloat, Int)] = [
                ("opening single", opening.0, opening.1, opening.1.leadingBarlineX, 1),
                ("interior double", interior.0, interior.1,
                 interior.1.trailingBarlineFrame.midX, 2),
                ("final thin-heavy", final.0, final.1,
                 LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(final.1, in: final.0,
                    paperFrame: try paperPage(for: final.0, in: layout).frame,
                    layoutStyle: style).trailingBarlineFrame.midX, 2)
            ]
            for (name, system, measure, centerX, expectedCount) in targets {
                let paper = try paperPage(for: system, in: layout)
                let image = try XCTUnwrap(images[paper.index])
                let runs = try strokeRuns(in: image, centerX: centerX - paper.frame.minX,
                    sampleYs: samplingYs(for: measure, in: system).map { $0 - paper.frame.minY })
                let diagnostics = XCTAttachment(string: "style=\(style.rawValue) target=\(name) x=\(centerX) runs=\(runs)")
                diagnostics.name = "\(style.rawValue) \(name) independent pixel runs"
                diagnostics.lifetime = .keepAlways
                add(diagnostics)
                XCTAssertEqual(runs.count, expectedCount,
                    "\(style.rawValue) \(name) must paint exactly \(expectedCount) physical strokes; \(runs)")
                if name == "interior double", runs.count == 2 {
                    XCTAssertLessThanOrEqual(abs(runs[0].count - runs[1].count), 2,
                        "The source interior double has two equally weighted rules")
                }
                if name == "final thin-heavy", runs.count == 2 {
                    XCTAssertGreaterThanOrEqual(runs[1].count, runs[0].count + 2,
                        "The right stroke of the source final bar must be visibly heavier")
                    XCTAssertGreaterThanOrEqual(Double(runs[1].count) / Double(runs[0].count), 1.4)
                }
            }
            XCTAssertEqual(chart, sourceChart, "Export must not mutate the imported source chart")
            XCTAssertEqual(try Data(contentsOf: repositoryURL), repositoryBytes,
                "Export must not rewrite the saved chart or its PDF source link")
            let afterExport = try XCTUnwrap(repository.loadSnapshot())
            XCTAssertEqual(afterExport.charts, [sourceChart])
            XCTAssertEqual(afterExport.charts.first?.sourcePDFLibraryItemID, sourceID)
        }
    }

    private func locate(_ id: UUID, in layout: LeadSheetPageLayout) throws
        -> (LeadSheetSystemLayout, LeadSheetMeasureLayout) {
        let matches = layout.systems.flatMap { system in
            system.measures.filter { $0.sourceMeasureID == id }.map { (system, $0) }
        }
        XCTAssertEqual(matches.count, 1, "Every imported source measure must have one painted location")
        return try XCTUnwrap(matches.first)
    }

    private func paperPage(for system: LeadSheetSystemLayout, in layout: LeadSheetPageLayout) throws
        -> LeadSheetPaperPageLayout {
        try XCTUnwrap(layout.pages.first { $0.systemIDs.contains(system.id) })
    }

    private func samplingYs(for measure: LeadSheetMeasureLayout, in system: LeadSheetSystemLayout) -> [CGFloat] {
        let lines = system.staffLineYPositions.sorted()
        if lines.count >= 4 {
            return [(lines[1] + lines[2]) / 2, (lines[2] + lines[3]) / 2]
        }
        // Simple has no horizontal staff; require continuous ink in several
        // lower bands to avoid counting an adjacent chord glyph as a rule.
        return [CGFloat(0.65), 0.75, 0.85].map {
            measure.staffFrame.minY + measure.staffFrame.height * $0
        }
    }

    private func rasterize(_ page: PDFPage) -> UIImage {
        let bounds = page.bounds(for: .mediaBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 4
        format.opaque = true
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: bounds.size))
            context.cgContext.translateBy(x: 0, y: bounds.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            page.draw(with: .mediaBox, to: context.cgContext)
        }
    }

    /// Counts contiguous dark-column runs independently of any barline metric,
    /// source style, detector, or semantic type. Layout supplies only location.
    private func strokeRuns(in image: UIImage, centerX: CGFloat, sampleYs: [CGFloat]) throws -> [Range<Int>] {
        let cgImage = try XCTUnwrap(image.cgImage)
        let scale = image.scale
        let left = Int(floor((centerX - 10) * scale))
        let right = Int(ceil((centerX + 10) * scale))
        XCTAssertGreaterThanOrEqual(left, 0)
        XCTAssertLessThanOrEqual(right, cgImage.width)
        let width = right - left
        XCTAssertGreaterThan(width, 0)
        XCTAssertFalse(sampleYs.isEmpty)
        var supported = [Bool](repeating: true, count: width)
        for y in sampleYs {
            let top = Int(floor((y - 0.5) * scale))
            let bottom = Int(ceil((y + 0.5) * scale))
            XCTAssertGreaterThanOrEqual(top, 0)
            XCTAssertLessThanOrEqual(bottom, cgImage.height)
            let height = bottom - top
            let crop = try XCTUnwrap(cgImage.cropping(to: CGRect(x: CGFloat(left), y: CGFloat(top),
                width: CGFloat(width), height: CGFloat(height))))
            var pixels = [UInt8](repeating: 255, count: width * height * 4)
            let drew = pixels.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.setFillColor(UIColor.white.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
                context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
                return true
            }
            XCTAssertTrue(drew)
            for x in 0..<width {
                let dark = (0..<height).filter { row in
                    let offset = (row * width + x) * 4
                    return pixels[offset] < 110 && pixels[offset + 1] < 110
                        && pixels[offset + 2] < 110 && pixels[offset + 3] > 200
                }.count
                supported[x] = supported[x] && Double(dark) / Double(height) >= 0.70
            }
        }
        var runs: [Range<Int>] = []
        var start: Int?
        for column in 0...width {
            if column < width, supported[column] {
                if start == nil { start = column }
            } else if let first = start {
                runs.append(first..<column)
                start = nil
            }
        }
        if let first = runs.first, let last = runs.last {
            XCTAssertGreaterThan(first.lowerBound, 0, "Sampling window must not clip a stroke")
            XCTAssertLessThan(last.upperBound, width, "Sampling window must not clip a stroke")
        }
        return runs
    }
}
#endif
