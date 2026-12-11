import CoreGraphics
import Foundation
import XCTest
@testable import iChart

final class ImportedChordAutomaticFitPolicyTests: XCTestCase {
    func testRoomyAndConstrainedBudgetsChooseLargestNonEnlargingScale() {
        let ink = CGRect(x: 0, y: 0, width: 100, height: 30)
        let roomy = ImportedChordAutomaticFitPolicy.proposal(naturalInkBounds: ink,
            anchorX: 10, minimumX: 0, maximumX: 120)
        XCTAssertEqual(roomy.scale, 1, accuracy: 0.00001)
        XCTAssertFalse(roomy.needsMoreSpace)
        let constrained = ImportedChordAutomaticFitPolicy.proposal(naturalInkBounds: ink,
            anchorX: 10, minimumX: 0, maximumX: 61)
        XCTAssertEqual(constrained.scale, 0.5, accuracy: 0.00001)
        XCTAssertFalse(constrained.needsMoreSpace)
    }

    func testFixedPaintAllowanceAtTheMinimumScaleAndImpossibleOverflow() {
        let ink = CGRect(x: 0, y: 0, width: 100, height: 30)
        let exact = ImportedChordAutomaticFitPolicy.proposal(naturalInkBounds: ink,
            anchorX: 10, minimumX: 0, maximumX: 46)
        XCTAssertEqual(exact.scale, 0.35, accuracy: 0.00001)
        XCTAssertFalse(exact.needsMoreSpace)
        for maximumX in [CGFloat(45.99), 30, 10] {
            let result = ImportedChordAutomaticFitPolicy.proposal(naturalInkBounds: ink,
                anchorX: 10, minimumX: 0, maximumX: maximumX)
            XCTAssertEqual(result.scale, 0.35, accuracy: 0.00001)
            XCTAssertTrue(result.needsMoreSpace)
        }
    }

    func testNegativeLeftBearingConstrainsScaleWithoutMovingTheAnchor() {
        let result = ImportedChordAutomaticFitPolicy.proposal(
            naturalInkBounds: CGRect(x: -8, y: 0, width: 108, height: 30),
            anchorX: 5, minimumX: 0, maximumX: 61)
        XCTAssertEqual(result.scale, 0.5, accuracy: 0.00001)
        XCTAssertFalse(result.needsMoreSpace)
        XCTAssertEqual(5 - 8 * result.scale - 1, 0, accuracy: 0.00001)
    }

    func testConflictingLeftAndRightRequirementsAreReportedInsteadOfHidden() {
        let result = ImportedChordAutomaticFitPolicy.proposal(
            naturalInkBounds: CGRect(x: 20, y: 0, width: 80, height: 30),
            anchorX: 0, minimumX: 15, maximumX: 31)
        XCTAssertEqual(result.scale, 0.35, accuracy: 0.00001)
        XCTAssertTrue(result.needsMoreSpace)
    }

    func testReversedAndNonFiniteBudgetsStayBoundedAndReportOverflow() {
        let ink = CGRect(x: 0, y: 0, width: 100, height: 30)
        let cases: [(CGRect, CGFloat, CGFloat, CGFloat)] = [
            (ink, 10, 100, 20), (.null, 0, 0, 100), (.zero, 0, 0, 100),
            (ink, .nan, 0, 100), (ink, 0, -.infinity, 100),
            (ink, 0, 0, .infinity),
            (CGRect(x: CGFloat.nan, y: 0, width: 100, height: 20), 0, 0, 100)
        ]
        for (bounds, anchor, minimum, maximum) in cases {
            let result = ImportedChordAutomaticFitPolicy.proposal(naturalInkBounds: bounds,
                anchorX: anchor, minimumX: minimum, maximumX: maximum)
            XCTAssertTrue(result.scale.isFinite)
            XCTAssertGreaterThanOrEqual(result.scale, 0.35)
            XCTAssertLessThanOrEqual(result.scale, 1)
            XCTAssertTrue(result.needsMoreSpace)
        }
    }
}

#if canImport(UIKit)
import CoreText
import PDFKit
import UIKit

@MainActor
final class ImportedChordPaintedFitTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let fonts: [ChartFontFamilyPreset] = [.leland, .finaleBroadway]
    private let pageSize = CGSize(width: 1000, height: 1400)

    func testPaintedBoundsContainIndependentUnclippedAlphaAcrossFontsStylesAndScales() throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        var fontNames = Set<String>()
        for style in styles {
            for family in fonts {
                for text in ["Dbmaj7(#11)/Ab", "F#m7b5", "G7(b9)", "Cdim7"] {
                    let chart = try importedChart(style: style, family: family, cells: [text])
                    fontNames.insert(ChartTypographyResolver(chart: chart).chordTextUIFont(size: 46,
                        fallback: UIFont.systemFont(ofSize: 46)).fontName)
                    let renderer = LeadSheetNotationRenderer(chart: chart)
                    let original = try XCTUnwrap(layout(for: chart).systems.first?.measures.first?.chordLayouts.first)
                    for scale in [CGFloat(0.35), 0.72, 1] {
                        var glyph = original
                        glyph.horizontalCompressionScale = scale
                        glyph.frame.size.width = glyph.naturalFrame.width * scale
                        let actual = try alphaBounds(of: glyph, using: renderer)
                        let reported = renderer.chordPaintedBounds(for: glyph)
                        assertContains(reported, actual, context: "\(style) \(family) \(text) x\(scale)")
                    }
                }
            }
        }
        XCTAssertEqual(fontNames.count, 2, "The matrix must actually draw two distinct registered text fonts")
    }

    func testImportedAlphaClearsStandardTrailingRepeatAndDoubleFinalBarlines() throws {
        for style in styles {
            for family in fonts {
                for boundary in ["repeat", "double", "final", "terminal-repeat"] {
                    let targetIndex = boundary == "terminal-repeat" ? 3 : 2
                    var cells = ["C", "C", "C", "C"]
                    cells[targetIndex] = "G7(b9) C7(#11)"
                    var chart = try importedChart(style: style, family: family, cells: cells)
                    chart.notationReadability = .standard
                    chart.repeatWings = false
                    if boundary.contains("repeat") {
                        XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: chart.measures[0].id,
                            endMeasureID: chart.measures[targetIndex].id))
                    } else {
                        chart.systems[0].measures[targetIndex].barlineAfter = boundary == "double" ? .double : .final
                    }
                    try assertFitClearsActualBoundary(chart, targetIndex: targetIndex,
                        context: "\(style) \(family) \(boundary)")
                }
            }
        }
    }

    func testImportedAlphaClearsNextLeadingRepeatIncludingPerformanceWings() throws {
        for style in styles {
            for family in fonts {
                for wings in [false, true] {
                    var chart = try importedChart(style: style, family: family,
                        cells: ["C", "C", "G7(b9) C7(#11)", "C"])
                    chart.notationReadability = .performance
                    chart.engravingPreset = .bold
                    chart.repeatWings = wings
                    XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: chart.measures[3].id,
                        endMeasureID: chart.measures[3].id))
                    let page = layout(for: chart)
                    let system = try XCTUnwrap(page.systems.first)
                    XCTAssertTrue(system.measures[2].repeatMarkerLayouts.filter { $0.edge == .trailing }.isEmpty)
                    XCTAssertFalse(system.measures[3].repeatMarkerLayouts.filter { $0.edge == .leading }.isEmpty)
                    try assertFitClearsActualBoundary(chart, targetIndex: 2,
                        context: "\(style) \(family) next-leading wings=\(wings)")
                }
            }
        }
    }

    func testImpossibleImportedFitStillPaintsSavesReopensAndExportsEveryChordInBothStyles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let token = "Bbmaj13(b5)(#5)(b9)(#9)(#11)(b13)/F#"
        let cell = Array(repeating: token, count: 4).joined(separator: " ")
        for style in styles {
            let draft = PDFEditableChartDraft(title: "Nonblocking imported overflow",
                rows: [[cell, "F", "G7", "C"]], drawnBarlineRows: [0], layoutStyle: style)
            XCTAssertNil(draft.reviewIssue(forMeasure: cell, rowIndex: 0),
                "Paint overflow cannot turn valid chord grammar into a save blocker")
            let sourceID = UUID()
            let preview = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
            XCTAssertTrue(preview.issues.contains {
                $0.location == PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 0)
                    && $0.message == PDFChartReviewPreview.importedFitNeedsMoreSpaceMessage
            }, "Exercise an actual impossible canonical fit, rather than a roomy control")
            let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                entitlements: .free))
            let savedBytes = try Data(contentsOf: repository.url)
            let reopened = try XCTUnwrap(repository.loadSnapshot()?.charts.first)
            XCTAssertEqual(reopened, chart)
            let expectedEvents = chart.measures.flatMap(\.chordEvents)
            XCTAssertEqual(expectedEvents.count, 7)
            XCTAssertEqual(reopened.measures.flatMap(\.chordEvents), expectedEvents)
            XCTAssertEqual(preview.chart.measures.flatMap(\.chordEvents).map(\.symbol),
                expectedEvents.map(\.symbol))

            let exportChart = PDFChartExporter.chartForPDF(reopened)
            let pdfRenderer = ChartPDFRenderer(chart: exportChart, exportContext: .standard)
            let exportLayout = pdfRenderer.layout()
            let target = try XCTUnwrap(exportLayout.systems.flatMap(\.measures).first {
                $0.sourceMeasureID == reopened.measures[0].id
            })
            XCTAssertEqual(target.chordLayouts.map(\.id), reopened.measures[0].chordEvents.map(\.id))
            let overflowing = target.chordLayouts.filter(\.importedFitNeedsMoreSpace)
            XCTAssertFalse(overflowing.isEmpty)
            let renderer = LeadSheetNotationRenderer(chart: exportChart)
            XCTAssertEqual(renderer.fittedChordLayouts(target.chordLayouts), target.chordLayouts,
                "An impossible fit must keep every chord in the editor/export paint list")
            for glyph in target.chordLayouts {
                let actualPaint = try alphaBounds(of: glyph, using: renderer)
                XCTAssertGreaterThan(actualPaint.width, 0)
                XCTAssertGreaterThan(actualPaint.height, 0)
            }
            for glyph in overflowing {
                XCTAssertEqual(renderer.chordRenderFit(for: glyph).horizontalScale,
                    ImportedChordAutomaticFitPolicy.minimumScale, accuracy: 0.00001)
            }
            let pdfData = pdfRenderer.render()
            let pdf = try XCTUnwrap(PDFDocument(data: pdfData))
            XCTAssertEqual(pdf.pageCount, exportLayout.pages.count)
            XCTAssertGreaterThan(pdfData.count, 2_000)
            XCTAssertEqual(try Data(contentsOf: repository.url), savedBytes,
                "Drawing and exporting overflow must not rewrite saved music or its manual geometry")
            XCTAssertEqual(try repository.loadSnapshot()?.charts.first, reopened)
        }
    }

    func testManualSizeOverridesMatchUnmarkedLayoutsAndDoNotMutateSavedSource() throws {
        for style in styles {
            for family in fonts {
                for field in 0..<3 {
                    var chart = try importedChart(style: style, family: family,
                        cells: ["G7(b9) C7(#11)"])
                    switch field {
                    case 0: chart.systems[0].measures[0].chordEvents[0].manualHorizontalScale = 0.62
                    case 1: chart.systems[0].measures[0].chordEvents[0].manualDisplayScale = 0.7
                    default: chart.systems[0].measures[0].chordEvents[0].manualDisplayWidth = 48
                    }
                    let before = chart
                    var ordinary = chart
                    removeImportMarkers(from: &ordinary)
                    let importedGlyph = try XCTUnwrap(layout(for: chart).systems.first?.measures.first?.chordLayouts.first)
                    let ordinaryGlyph = try XCTUnwrap(layout(for: ordinary).systems.first?.measures.first?.chordLayouts.first)
                    XCTAssertEqual(importedGlyph, ordinaryGlyph, "Manual field \(field), \(style), \(family)")
                    XCTAssertFalse(importedGlyph.usesAutomaticImportedFit)
                    XCTAssertEqual(chart, before, "Derived fitting must not rewrite saved musical/source data")
                }
            }
        }
    }

    func testManualVisualPositionRemainsExactWhileAutomaticSizeAndResetResume() throws {
        for style in styles {
            for family in fonts {
                var chart = try importedChart(style: style, family: family, cells: ["G7(b9) C7(#11)"])
                let event = chart.measures[0].chordEvents[0]
                XCTAssertTrue(chart.moveChordEventInCommittedChordLane(event.id, to: chart.measures[0].id,
                    atFraction: nil, visualFraction: 0.2, preserveMusicalPlacement: true,
                    allowsLeadingVisualInset: true))
                var ordinary = chart
                removeImportMarkers(from: &ordinary)
                let moved = try XCTUnwrap(layout(for: chart).systems.first?.measures.first?.chordLayouts.first)
                let reference = try XCTUnwrap(layout(for: ordinary).systems.first?.measures.first?.chordLayouts.first)
                XCTAssertTrue(moved.usesAutomaticImportedFit)
                XCTAssertEqual(moved.frame.minX, reference.frame.minX, accuracy: 0.0001)
                XCTAssertEqual(moved.frame.height, reference.frame.height, accuracy: 0.0001)
                XCTAssertEqual(chart.measures[0].chordEvents[0].startPosition, event.startPosition)
                XCTAssertEqual(chart.measures[0].chordEvents[0].symbol, event.symbol)
                _ = chart.setChordEventManualHorizontalScale(0.55, for: event.id)
                let sized = try XCTUnwrap(layout(for: chart).systems.first?.measures.first?.chordLayouts.first)
                XCTAssertFalse(sized.usesAutomaticImportedFit)
                _ = chart.setChordEventManualHorizontalScale(nil, for: event.id)
                let reset = try XCTUnwrap(layout(for: chart).systems.first?.measures.first?.chordLayouts.first)
                XCTAssertTrue(reset.usesAutomaticImportedFit)
                XCTAssertEqual(reset.frame.minX, moved.frame.minX, accuracy: 0.0001)
            }
        }
    }

    func testDefaultAnchorProtectsGenuineNegativeBearingFromRegisteredFonts() throws {
        let candidates: [ChartFontFamilyPreset] = [.leland, .museJazz, .finaleBroadway, .finaleJazz, .petaluma]
        var verifiedNegativeBearings = 0
        for style in styles {
            for family in candidates {
                for root in ["A", "B", "C", "D", "E", "F", "G"] {
                    let chart = try importedChart(style: style, family: family, cells: [root])
                    let measure = try XCTUnwrap(layout(for: chart).systems.first?.measures.first)
                    let glyph = try XCTUnwrap(measure.chordLayouts.first)
                    let renderer = LeadSheetNotationRenderer(chart: chart)
                    let natural = renderer.chordPaintedBounds(for: glyph,
                        primaryFontSize: glyph.baseFontSize, horizontalScale: 1, paintOutset: 0)
                    let font = ChartTypographyResolver(chart: chart).chordTextUIFont(size: glyph.baseFontSize,
                        fallback: UIFont.systemFont(ofSize: glyph.baseFontSize))
                    let ctFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
                    var character = try XCTUnwrap(root.utf16.first)
                    var sourceGlyph: CGGlyph = 0
                    let supported = CTFontGetGlyphsForCharacters(ctFont, &character, &sourceGlyph, 1)
                    guard supported, sourceGlyph != 0,
                          natural.minX < glyph.frame.minX - 0.01 else { continue }
                    verifiedNegativeBearings += 1
                    let actual = try alphaBounds(of: glyph, using: renderer)
                    let guide = LeadSheetChordPlacementGuidePolicy.guideFrame(
                        referenceFrame: measure.chordBandFrame, leadingRepeatMarkerMaxX: nil,
                        meterChangeFrame: measure.meterChangeFrame)
                    XCTAssertFalse(glyph.importedFitNeedsMoreSpace)
                    XCTAssertGreaterThanOrEqual(actual.minX, guide.minX - 0.34,
                        "Negative bearing crossed the default safe edge: \(style), \(family), \(root)")
                }
            }
        }
        XCTAssertGreaterThan(verifiedNegativeBearings, 0,
            "Fixture must contain a measured negative bearing from an actual registered chord font")
    }

    private func importedChart(style: ChartLayoutStyle, family: ChartFontFamilyPreset,
        cells: [String]) throws -> Chart {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let draft = PDFEditableChartDraft(title: "Synthetic imported fit", rows: [cells],
            drawnBarlineRows: [0], layoutStyle: style)
        var chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        chart.typography = ChartTypographySettings(matchedSet: family)
        return chart
    }

    private func layout(for chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
    }

    private func removeImportMarkers(from chart: inout Chart) {
        for system in chart.systems.indices {
            for measure in chart.systems[system].measures.indices {
                for chord in chart.systems[system].measures[measure].chordEvents.indices {
                    chart.systems[system].measures[measure].chordEvents[chord].automaticallyFitsImportedSlot = nil
                }
            }
        }
    }

    private func assertFitClearsActualBoundary(_ chart: Chart, targetIndex: Int,
        context: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let before = chart
        let page = layout(for: chart)
        let system = try XCTUnwrap(page.systems.first, context, file: file, line: line)
        XCTAssertEqual(system.measures.count, 4, context, file: file, line: line)
        let measure = system.measures[targetIndex]
        let next = system.measures.indices.contains(targetIndex + 1) ? system.measures[targetIndex + 1] : nil
        let renderer = LeadSheetNotationRenderer(chart: chart)
        let boundary = LeadSheetSimpleChordTerminalBarlineGeometry.renderedBoundary(after: measure,
            before: next, excludingRepeatMarkerIDs: [], in: system,
            paperFrame: page.paperFrame(for: system), layoutStyle: chart.layoutStyle)
        let actualBoundary: CGRect
        switch boundary {
        case .normalBarline(let kind, let frame):
            actualBoundary = try alphaBounds(contentFrame: frame) { renderer.drawBarline(kind, in: frame) }
        case .repeatBoundary(let markers, let trailingLineX):
            let frame = try XCTUnwrap(markers.first?.frame)
            let union = markers.dropFirst().reduce(frame) { $0.union($1.frame) }
            actualBoundary = try alphaBounds(contentFrame: union) {
                renderer.drawRepeatBoundary(markers, trailingLineX: trailingLineX)
            }
            let reported = try XCTUnwrap(renderer.repeatBoundaryPaintedBounds(markers,
                trailingLineX: trailingLineX))
            assertContains(reported.insetBy(dx: -0.34, dy: -0.34), actualBoundary, context: context)
        case .none:
            XCTFail("Expected a painted boundary: \(context)", file: file, line: line)
            return
        }
        XCTAssertEqual(measure.chordLayouts.count, 2, context, file: file, line: line)
        var priorAlpha: CGRect?
        for glyph in measure.chordLayouts.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            XCTAssertTrue(glyph.usesAutomaticImportedFit, context, file: file, line: line)
            XCTAssertFalse(glyph.importedFitNeedsMoreSpace, context, file: file, line: line)
            let actual = try alphaBounds(of: glyph, using: renderer)
            XCTAssertLessThanOrEqual(actual.maxX, actualBoundary.minX - 0.5,
                "Chord collides with boundary: \(context)", file: file, line: line)
            if let priorAlpha {
                XCTAssertLessThanOrEqual(priorAlpha.maxX, actual.minX - 0.5,
                    "Imported chords collide: \(context)", file: file, line: line)
            }
            priorAlpha = actual
        }
        XCTAssertEqual(chart, before, "Layout changed saved data: \(context)", file: file, line: line)
    }

    // The raster canvas uses the UNCOMPRESSED natural typography size plus a
    // generous margin. It never clips to the fitted frame or reported bounds.
    private func alphaBounds(of glyph: LeadSheetChordLayout,
        using renderer: LeadSheetNotationRenderer) throws -> CGRect {
        let size = renderer.chordRenderSize(for: glyph,
            primaryFontSize: renderer.chordRenderFit(for: glyph).rootFontSize)
        return try alphaBounds(contentFrame: CGRect(origin: glyph.frame.origin, size: size)) {
            renderer.drawChord(glyph)
        }
    }

    private func alphaBounds(contentFrame: CGRect, draw: () -> Void) throws -> CGRect {
        let padding: CGFloat = 128
        let size = CGSize(width: ceil(contentFrame.width) + padding * 2,
            height: ceil(contentFrame.height) + padding * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.translateBy(x: padding - contentFrame.minX, y: padding - contentFrame.minY)
            draw()
        }
        let cgImage = try XCTUnwrap(image.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * bytesPerRow + x * 4 + 3] > 8 {
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        XCTAssertGreaterThanOrEqual(maxX, minX, "No actual painted pixels")
        XCTAssertGreaterThanOrEqual(maxY, minY, "No actual painted pixels")
        XCTAssertGreaterThan(minX, 2, "Oracle bitmap clipped ink at its left edge")
        XCTAssertGreaterThan(minY, 2, "Oracle bitmap clipped ink at its top edge")
        XCTAssertLessThan(maxX, width - 3, "Oracle bitmap clipped ink at its right edge")
        XCTAssertLessThan(maxY, height - 3, "Oracle bitmap clipped ink at its bottom edge")
        return CGRect(x: CGFloat(minX) / image.scale + contentFrame.minX - padding,
            y: CGFloat(minY) / image.scale + contentFrame.minY - padding,
            width: CGFloat(maxX - minX + 1) / image.scale,
            height: CGFloat(maxY - minY + 1) / image.scale)
    }

    private func assertContains(_ outer: CGRect, _ inner: CGRect, context: String,
        file: StaticString = #filePath, line: UInt = #line) {
        let tolerance: CGFloat = 0.34
        XCTAssertLessThanOrEqual(outer.minX, inner.minX + tolerance, context, file: file, line: line)
        XCTAssertGreaterThanOrEqual(outer.maxX, inner.maxX - tolerance, context, file: file, line: line)
        XCTAssertLessThanOrEqual(outer.minY, inner.minY + tolerance, context, file: file, line: line)
        XCTAssertGreaterThanOrEqual(outer.maxY, inner.maxY - tolerance, context, file: file, line: line)
    }
}
#endif
