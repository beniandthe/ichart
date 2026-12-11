#if canImport(UIKit)
import Foundation
import UIKit
import XCTest
@testable import iChart

/// Synthetic PDF draft conversions and native, unclipped chord paint. This is
/// not handwriting, private-chart, physical-device or PDF-extraction evidence.
@MainActor
final class PDFImportedChordFittingTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let twoLong = "Bbmaj7(#11)/D Db7(#11)/F#"
    private let fourModest = "Bbmaj7 Dm7 G7 C"
    private let needsRoomWarning = "This measure needs more room. Save the chart, then widen the measure or move it to a new row."

    func testImportedDenseLongChordsFitPaintedSlotsAtConfiguredHeightInBothStyles() throws {
        for style in styles {
            let fixture = try feasibleFixture(style, cell: denseLongCell(style))
            try assertFittedPaint(fixture.chart, size: fixture.size)
            let preview = try PDFChartReviewPreview.make(from: fixture.draft,
                sourcePDFLibraryItemID: fixture.sourceID)
            let canonicalSize = CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth,
                height: 1_100)
            let natural = try withoutImportFitMarker(fixture.chart)
            if try minimumSlotWidthsFit(natural, size: canonicalSize) {
                XCTAssertTrue(preview.issues.isEmpty)
            } else {
                XCTAssertEqual(preview.issues.map(\.message), [needsRoomWarning],
                    "A larger fitting viewport must not hide the canonical import's layout warning")
                XCTAssertEqual(preview.issues.first?.location,
                    PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 0))
            }
            let previewPaint = try assertFittedPaint(preview.chart, size: fixture.size)
            let finalPaint = try paintedTarget(fixture.chart, size: fixture.size)
            XCTAssertEqual(previewPaint, finalPaint,
                "Review and saved conversion must paint the same source cell despite different UUIDs")
        }
    }

    func testImportedFourChordsFitPaintedSlotsWithoutChangingUnmarkedCharts() throws {
        for style in styles {
            let fixture = try feasibleFixture(style, cell: denseFourChordCell(style))
            XCTAssertEqual(fixture.chart.measures[0].chordEvents.count, 4)
            try assertFittedPaint(fixture.chart, size: fixture.size)
            let unmarked = try withoutImportFitMarker(fixture.chart)
            let unmarkedBefore = unmarked
            let natural = try paintedTarget(unmarked, size: fixture.size)
            XCTAssertTrue(hasCollision(natural, right: try target(unmarked, size: fixture.size).chordBandFrame.maxX),
                "The unmarked control must retain its existing crowded natural paint")
            XCTAssertEqual(unmarked, unmarkedBefore)
            var ordinary = unmarked
            ordinary.sourcePDFLibraryItemID = nil
            XCTAssertEqual(try paintedTarget(ordinary, size: fixture.size), natural,
                "An ordinary unmarked chart must retain the same natural paint")
            let original = fixture.chart.measures[0].chordEvents
            for (index, event) in original.enumerated() {
                XCTAssertEqual(event.startPosition.startOffset(in: fixture.chart.defaultMeter), Double(index) / 4)
                XCTAssertEqual(event.duration, .slash)
                XCTAssertNil(event.sourceInkData)
            }
        }
    }

    func testExplicitSizeWinsWhileManualPositionKeepsItsExactLeftAnchor() throws {
        for style in styles {
            let fixture = try feasibleFixture(style, cell: denseFourChordCell(style))
            let id = try XCTUnwrap(fixture.chart.measures[0].chordEvents.first?.id)
            for usesLegacyWidth in [false, true] {
                var chart = fixture.chart
                if usesLegacyWidth {
                    XCTAssertEqual(chart.setChordEventManualDisplayWidth(64, for: id), 64)
                } else {
                    XCTAssertEqual(chart.setChordEventManualHorizontalScale(0.75, for: id), 0.75)
                }
                let snapshot = chart
                let control = try withoutImportFitMarker(chart)
                let actual = try glyph(id, chart: chart, size: fixture.size)
                let expected = try glyph(id, chart: control, size: fixture.size)
                XCTAssertEqual(actual.frame, expected.frame)
                XCTAssertEqual(actual.horizontalCompressionScale, expected.horizontalCompressionScale)
                XCTAssertEqual(try painted(actual, chart: chart), try painted(expected, chart: control))
                XCTAssertEqual(chart, snapshot)
                XCTAssertEqual(try reopen(chart), chart)
            }

            var positioned = fixture.chart
            XCTAssertTrue(positioned.moveChordEventInCommittedChordLane(id,
                to: positioned.measures[0].id, atFraction: nil, visualFraction: 0.5,
                preserveMusicalPlacement: true, allowsLeadingVisualInset: true))
            let snapshot = positioned
            let unmarked = try withoutImportFitMarker(positioned)
            let actual = try glyph(id, chart: positioned, size: fixture.size)
            let expected = try glyph(id, chart: unmarked, size: fixture.size)
            XCTAssertEqual(actual.frame.minX, expected.frame.minX, accuracy: 0.000_001,
                "A derived fit may change width but must not move the saved manual left position")
            XCTAssertEqual(actual.frame.midY, expected.frame.midY, accuracy: 0.000_001)
            XCTAssertEqual(positioned.chordEvent(id: id), snapshot.chordEvent(id: id))
            XCTAssertEqual(positioned, snapshot)
            XCTAssertEqual(try reopen(positioned), positioned)
        }
    }

    func testFittingSurvivesRepositoryReopenWithoutChangingMusicRowsOrAnnotations() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            let fixture = try feasibleFixture(style, cell: denseFourChordCell(style))
            let before = fixture.chart
            let paint = try assertFittedPaint(before, size: fixture.size)
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [before], selectedChartID: before.id,
                entitlements: .free))
            let snapshot = try XCTUnwrap(repository.loadSnapshot())
            let saved = try XCTUnwrap(snapshot.charts.first)
            XCTAssertEqual(saved, before)
            XCTAssertEqual(snapshot.selectedChartID, before.id)
            XCTAssertEqual(saved.measures.map(\.id), before.measures.map(\.id))
            XCTAssertEqual(saved.measures.flatMap(\.chordEvents), before.measures.flatMap(\.chordEvents))
            XCTAssertEqual(saved.cueTexts, before.cueTexts)
            XCTAssertEqual(saved.roadmapObjects, before.roadmapObjects)
            XCTAssertEqual(saved.sourcePDFLibraryItemID, fixture.sourceID)
            XCTAssertEqual(try assertFittedPaint(saved, size: fixture.size), paint)
            XCTAssertEqual(try reopen(saved), saved)
        }
    }

    func testImpossibleImportedCellWarnsWithoutBlockingConversionOrDroppingChords() throws {
        for style in styles {
            // This deliberately extreme, parser-valid synthetic chord is much
            // wider than the feasible dense cases above, even at the 35% floor.
            let token = "Bbmaj13(b5)(#5)(b9)(#9)(#11)(b13)/F#"
            let cell = Array(repeating: token, count: 4).joined(separator: " ")
            XCTAssertNoThrow(try ChordSymbolParser.parse(token))
            let draft = makeDraft(style, cell: cell)
            XCTAssertNil(draft.reviewIssue(forMeasure: cell, rowIndex: 0))
            let sourceID = UUID()
            let converted = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
            let canonicalSize = CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth,
                height: 1_100)
            XCTAssertFalse(try minimumSlotWidthsFit(withoutImportFitMarker(converted), size: canonicalSize),
                "The warning fixture must be genuinely impossible at the unchanged 35-percent floor")
            let preview = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
            XCTAssertTrue(preview.issues.contains {
                $0.location == PDFImportedMeasureLocation(rowIndex: 0, measureIndex: 0) && $0.message == needsRoomWarning
            }, "An impossible fit needs the specific nonblocking layout warning")
            XCTAssertEqual(converted.measures[0].chordEvents.count, 4)
            XCTAssertEqual(preview.chart.measures[0].chordEvents.map(\.symbol),
                converted.measures[0].chordEvents.map(\.symbol))
            XCTAssertEqual(converted.sourcePDFLibraryItemID, sourceID)
            XCTAssertEqual(try reopen(converted), converted)
        }
    }

    private func denseLongCell(_ style: ChartLayoutStyle) -> String {
        // Native baseline diagnostics show two long Simple labels collide, but
        // Rhythm's smaller configured font needs four long labels to collide.
        style == .simpleChordSheet ? twoLong : "\(twoLong) \(twoLong)"
    }

    private func denseFourChordCell(_ style: ChartLayoutStyle) -> String {
        style == .simpleChordSheet ? fourModest : "\(twoLong) \(twoLong)"
    }

    private struct Fixture {
        let draft: PDFEditableChartDraft
        let chart: Chart
        let sourceID: UUID
        let size: CGSize
    }

    private enum FixtureFailure: Error { case noFeasibleDenseSize }

    private func feasibleFixture(_ style: ChartLayoutStyle, cell: String) throws -> Fixture {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let draft = makeDraft(style, cell: cell)
        let sourceID = UUID()
        let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
        let natural = try withoutImportFitMarker(chart)
        for width: CGFloat in [760, 900, 1_060, 1_200, 1_376] {
            let size = CGSize(width: width, height: 1_400)
            let measure = try target(natural, size: size)
            guard measure.chordLayouts.count == cell.split(separator: " ").count,
                  try minimumSlotWidthsFit(natural, size: size) else { continue }
            let paint = try paintedTarget(natural, size: size)
            guard hasCollision(paint, right: measure.chordBandFrame.maxX) else { continue }
            return Fixture(draft: draft, chart: chart, sourceID: sourceID, size: size)
        }
        XCTFail("Need actual baseline crowding AND feasible 35-percent slots: \(style), \(cell)")
        throw FixtureFailure.noFeasibleDenseSize
    }

    private func minimumSlotWidthsFit(_ chart: Chart, size: CGSize) throws -> Bool {
        let source = try XCTUnwrap(chart.measures.first)
        let meter = source.resolvedMeter(defaultMeter: chart.defaultMeter)
        let measure = try target(chart, size: size)
        let renderer = LeadSheetNotationRenderer(chart: chart)
        let safeGuide = LeadSheetChordPlacementGuidePolicy.guideFrame(for: measure,
            referenceFrame: measure.chordBandFrame)
        let events = source.chordEvents.sorted {
            ($0.startPosition.startOffset(in: meter) ?? 0) < ($1.startPosition.startOffset(in: meter) ?? 0)
        }
        let glyphs = try events.map { event in
            try XCTUnwrap(measure.chordLayouts.first { $0.id == event.id })
        }
        let starts = events.enumerated().map { index, event -> CGFloat in
            guard chart.layoutStyle == .rhythmSectionSheet else { return glyphs[index].frame.minX }
            // The legacy Rhythm engraving centers long natural labels and can
            // clamp several to the same minX. Imported fitting instead owns the
            // saved beat-derived LEFT anchor; its budget cannot use that damage.
            let offset = event.startPosition.startOffset(in: meter) ?? 0
            let fraction = offset / meter.measureLengthInWholeNotes
            return safeGuide.minX + safeGuide.width * CGFloat(fraction)
        }
        return glyphs.enumerated().allSatisfy { index, glyph in
            let right = index + 1 < starts.count ? starts[index + 1] : measure.chordBandFrame.maxX
            let naturalWidth = renderer.chordRenderSize(for: glyph,
                primaryFontSize: renderer.chordRenderFit(for: glyph).rootFontSize).width
            return naturalWidth * 0.35 + 2 <= right - starts[index]
        }
    }

    private func makeDraft(_ style: ChartLayoutStyle, cell: String) -> PDFEditableChartDraft {
        var draft = PDFEditableChartDraft(title: "Synthetic imported fitting",
            rows: [[cell, "F", "G7", "C"], ["Dm7", "G7", "C", "F"]], drawnBarlineRows: [0, 1])
        draft.layoutStyle = style
        draft.importedCues = [PDFImportedCue(location: .init(rowIndex: 0, measureIndex: 0), text: "Intro")]
        draft.importedRepeatRanges = [PDFImportedRepeatRange(start: .init(rowIndex: 0, measureIndex: 1),
            end: .init(rowIndex: 1, measureIndex: 3))]
        return draft
    }

    @discardableResult
    private func assertFittedPaint(_ chart: Chart, size: CGSize,
        file: StaticString = #filePath, line: UInt = #line) throws -> [CGRect] {
        let before = chart
        let measure = try target(chart, size: size)
        let control = try withoutImportFitMarker(chart)
        let naturalMeasure = try target(control, size: size)
        XCTAssertEqual(measure.frame, naturalMeasure.frame, file: file, line: line)
        let renderer = LeadSheetNotationRenderer(chart: chart)
        let naturalRenderer = LeadSheetNotationRenderer(chart: control)
        for glyph in measure.chordLayouts {
            let original = try XCTUnwrap(naturalMeasure.chordLayouts.first { $0.id == glyph.id }, file: file, line: line)
            let fit = renderer.chordRenderFit(for: glyph)
            XCTAssertEqual(fit.rootFontSize, naturalRenderer.chordRenderFit(for: original).rootFontSize,
                accuracy: 0.000_001, file: file, line: line)
            XCTAssertGreaterThanOrEqual(fit.horizontalScale, 0.35, file: file, line: line)
            XCTAssertLessThanOrEqual(fit.horizontalScale, 1, file: file, line: line)
            XCTAssertEqual(try painted(glyph, chart: chart).height,
                try painted(original, chart: control).height, accuracy: 1.0, file: file, line: line)
        }
        let paint = try paintedTarget(chart, size: size)
        for rect in paint {
            XCTAssertGreaterThan(rect.width, 1, file: file, line: line)
            XCTAssertGreaterThanOrEqual(rect.minX, measure.chordBandFrame.minX - 1.5, file: file, line: line)
            XCTAssertLessThanOrEqual(rect.maxX, measure.chordBandFrame.maxX + 1.5, file: file, line: line)
        }
        for pair in zip(paint, paint.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.maxX, pair.1.minX + 1,
                "Actual imported chord paint must not collide", file: file, line: line)
        }
        XCTAssertEqual(chart, before, file: file, line: line)
        return paint
    }

    private func target(_ chart: Chart, size: CGSize) throws -> LeadSheetMeasureLayout {
        let id = try XCTUnwrap(chart.measures.first?.id)
        let page = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
        return try XCTUnwrap(page.systems.flatMap(\.measures).first { $0.sourceMeasureID == id })
    }

    private func glyph(_ id: UUID, chart: Chart, size: CGSize) throws -> LeadSheetChordLayout {
        try XCTUnwrap(target(chart, size: size).chordLayouts.first { $0.id == id })
    }

    private func paintedTarget(_ chart: Chart, size: CGSize) throws -> [CGRect] {
        try target(chart, size: size).chordLayouts.map { try painted($0, chart: chart) }.sorted { $0.minX < $1.minX }
    }

    private func hasCollision(_ paint: [CGRect], right: CGFloat) -> Bool {
        paint.contains { $0.maxX > right + 1.5 }
            || zip(paint, paint.dropFirst()).contains { $0.0.maxX > $0.1.minX + 1 }
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func withoutImportFitMarker(_ chart: Chart) throws -> Chart {
        let bytes = try ChartPersistenceCoders.encoder.encode(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        var systems = try XCTUnwrap(object["systems"] as? [[String: Any]])
        for row in systems.indices {
            var measures = try XCTUnwrap(systems[row]["measures"] as? [[String: Any]])
            for column in measures.indices {
                var events = try XCTUnwrap(measures[column]["chordEvents"] as? [[String: Any]])
                for index in events.indices { events[index].removeValue(forKey: "automaticallyFitsImportedSlot") }
                measures[column]["chordEvents"] = events
            }
            systems[row]["measures"] = measures
        }
        object["systems"] = systems
        return try ChartPersistenceCoders.decoder.decode(Chart.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func painted(_ glyph: LeadSheetChordLayout, chart: Chart) throws -> CGRect {
        let renderer = LeadSheetNotationRenderer(chart: chart)
        let fit = renderer.chordRenderFit(for: glyph)
        let natural = renderer.chordRenderSize(for: glyph, primaryFontSize: fit.rootFontSize)
        let padding: CGFloat = 16
        var local = glyph
        local.frame = CGRect(x: padding, y: padding, width: glyph.frame.width, height: glyph.frame.height)
        local.fitFrame = local.frame
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        // Allocate NATURAL width, never the destination slot: a clipped label
        // must not masquerade as a successful fit.
        let image = UIGraphicsImageRenderer(size: CGSize(width: natural.width + padding * 2,
            height: max(natural.height, glyph.frame.height) + padding * 2), format: format)
            .image { _ in renderer.drawChord(local) }
        let cg = try XCTUnwrap(image.cgImage)
        let bytesPerRow = cg.width * 4
        var pixels = [UInt8](repeating: 0, count: cg.height * bytesPerRow)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: cg.width, height: cg.height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        var minX = cg.width, minY = cg.height, maxX = -1, maxY = -1
        for y in 0..<cg.height {
            for x in 0..<cg.width where pixels[y * bytesPerRow + x * 4 + 3] > 8 {
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        XCTAssertGreaterThanOrEqual(maxX, minX)
        XCTAssertGreaterThanOrEqual(maxY, minY)
        return CGRect(x: glyph.frame.minX + CGFloat(minX) / image.scale - padding,
            y: glyph.frame.minY + CGFloat(minY) / image.scale - padding,
            width: CGFloat(maxX - minX + 1) / image.scale, height: CGFloat(maxY - minY + 1) / image.scale)
    }
}
#endif
