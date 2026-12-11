#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Synthetic draft conversion and independent native paint, not private PDF,
/// handwriting-recognition or physical-device evidence.
@MainActor
final class PDFImportedSparseRowFittingTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let families: [ChartFontFamilyPreset] = [.leland, .finaleBroadway]

    func testImportedTwoBarSecondPaperUsesAvailableBodyBeforeCompressingChords() throws {
        for style in styles {
            for family in families {
                for customSpacing in [false, true] {
                    var chart = try fixture(style, family: family)
                    if customSpacing { chart.setCustomSystemSpacingScale(1) }
                    let before = chart
                    let size = pageSize(family)
                    let page = layout(chart, size: size)
                    let row = try sparseRow(chart, page: page)
                    let paper = page.paperFrame(for: row)
                    let first = try XCTUnwrap(page.systems.first)
                    let firstPaper = page.paperFrame(for: first)
                    let leftMargin = first.frame.minX - firstPaper.minX
                    let availableRight = paper.maxX - leftMargin
                    let tailPadding = first.frame.maxX - (try XCTUnwrap(first.measures.last)).frame.maxX
                    let bodyRight = availableRight - tailPadding
                    let bodyLeft = try XCTUnwrap(row.measures.first).staffFrame.minX
                    let expectedWidth = (bodyRight - bodyLeft) / 2
                    let renderer = LeadSheetNotationRenderer(chart: chart)
                    let context = "\(style) \(family) spacing=\(customSpacing)"
                    XCTAssertEqual(row.measures.count, 2, context)
                    XCTAssertEqual(row.frame.maxX, availableRight, accuracy: 0.001,
                        "Imported short rows must use the available body before fitting: \(context)")
                    for (index, measure) in row.measures.enumerated() {
                        let expectedStaff = CGRect(x: bodyLeft + CGFloat(index) * expectedWidth,
                            y: measure.staffFrame.minY, width: expectedWidth, height: measure.staffFrame.height)
                        // Build the full-row budget independently from actual paper
                        // margins and saved row count, never the fit proposal.
                        let band = CGRect(x: expectedStaff.minX + measure.chordBandFrame.minX - measure.staffFrame.minX,
                            y: measure.chordBandFrame.minY,
                            width: expectedStaff.width - (measure.chordBandFrame.minX - measure.staffFrame.minX)
                                - (measure.staffFrame.maxX - measure.chordBandFrame.maxX),
                            height: measure.chordBandFrame.height)
                        let guide = LeadSheetChordPlacementGuidePolicy.guideFrame(referenceFrame: band,
                            leadingRepeatMarkerMaxX: nil, meterChangeFrame: nil).insetBy(dx: 1, dy: 0)
                        let source = try XCTUnwrap(chart.measure(id: try XCTUnwrap(measure.sourceMeasureID)))
                        let meter = source.resolvedMeter(defaultMeter: chart.defaultMeter)
                        var naturalPaint: [CGRect] = []
                        for event in source.chordEvents {
                            var natural = try XCTUnwrap(measure.chordLayouts.first { $0.id == event.id })
                            natural.horizontalCompressionScale = 1
                            natural.frame = CGRect(origin: .zero, size: natural.naturalFrame.size)
                            natural.fitFrame = natural.frame
                            let relative = try alphaBounds(natural, renderer: renderer)
                            let fraction = (event.startPosition.startOffset(in: meter) ?? 0)
                                / meter.measureLengthInWholeNotes
                            natural.frame.origin = CGPoint(x: guide.minX + guide.width * CGFloat(fraction)
                                - min(0, relative.minX), y: natural.naturalFrame.minY)
                            natural.fitFrame = natural.frame
                            naturalPaint.append(try alphaBounds(natural, renderer: renderer))
                        }
                        // Prove that scale=1 is feasible, including the shared
                        // 3pt chord gap and a painted barline, before demanding it.
                        var fullBoundary = measure.trailingBarlineFrame
                        fullBoundary.origin.x += expectedStaff.maxX - measure.staffFrame.maxX
                        let boundaryPaint = try alphaBounds(contentFrame: fullBoundary) {
                            renderer.drawBarline(source.barlineAfter, in: fullBoundary)
                        }
                        for rect in naturalPaint {
                            XCTAssertGreaterThanOrEqual(rect.minX, band.minX, context)
                            XCTAssertLessThanOrEqual(rect.maxX + 3, boundaryPaint.minX, context)
                        }
                        for pair in zip(naturalPaint, naturalPaint.dropFirst()) {
                            XCTAssertLessThanOrEqual(pair.0.maxX + 3, pair.1.minX,
                                "Full-size fixture must independently fit its expanded slots: \(context)")
                        }
                        XCTAssertEqual(measure.staffFrame.minX, expectedStaff.minX, accuracy: 0.001, context)
                        XCTAssertEqual(measure.staffFrame.width, expectedWidth, accuracy: 0.001, context)
                        XCTAssertEqual(measure.trailingBarlineFrame.minX, expectedStaff.maxX, accuracy: 0.001,
                            "Saved source measure boundary must grow with the row: \(context)")
                        let actualPaint = try measure.chordLayouts.map { glyph -> CGRect in
                            XCTAssertEqual(glyph.horizontalCompressionScale, 1, accuracy: 0.000_001, context)
                            XCTAssertFalse(glyph.importedFitNeedsMoreSpace, context)
                            XCTAssertEqual(glyph.frame.height, glyph.naturalFrame.height, accuracy: 0.000_001, context)
                            return try alphaBounds(glyph, renderer: renderer)
                        }
                        let actualBoundary = try alphaBounds(contentFrame: measure.trailingBarlineFrame) {
                            renderer.drawBarline(source.barlineAfter, in: measure.trailingBarlineFrame)
                        }
                        for rect in actualPaint {
                            XCTAssertGreaterThanOrEqual(rect.minX, measure.chordBandFrame.minX, context)
                            XCTAssertLessThanOrEqual(rect.maxX + 0.5, actualBoundary.minX, context)
                        }
                        for pair in zip(actualPaint, actualPaint.dropFirst()) {
                            XCTAssertLessThanOrEqual(pair.0.maxX + 0.5, pair.1.minX, context)
                        }
                    }
                    XCTAssertEqual(chart, before, "Derived layout must not rewrite the saved chart")
                    XCTAssertEqual(try reopen(chart), before)
                }
            }
        }
    }

    func testUnmarkedShortRowsAndExplicitManualChoicesKeepTheirExistingGeometry() throws {
        for style in styles {
            let imported = try fixture(style)
            let size = pageSize(.leland)
            var legacy = try withoutImportedRowWidth(imported)
            removeMarkers(&legacy)
            var ordinary = legacy
            ordinary.sourcePDFLibraryItemID = nil
            let legacyPage = layout(legacy, size: size)
            let ordinaryPage = layout(ordinary, size: size)
            let short = try sparseRow(legacy, page: legacyPage)
            let full = try XCTUnwrap(legacyPage.systems.first)
            XCTAssertEqual(short.measures[0].staffFrame.width, full.measures[0].staffFrame.width, accuracy: 0.001)
            XCTAssertLessThan(short.frame.width, full.frame.width)
            XCTAssertEqual(legacyPage.systems.map(\.frame), ordinaryPage.systems.map(\.frame))
            XCTAssertEqual(legacyPage.systems.flatMap(\.measures).flatMap(\.chordLayouts),
                ordinaryPage.systems.flatMap(\.measures).flatMap(\.chordLayouts))
            for choice in 0..<3 {
                var manual = imported
                let measureID = manual.systems[1].measures[0].id
                let chordID = try XCTUnwrap(manual.systems[1].measures[0].chordEvents.first?.id)
                switch choice {
                case 0: XCTAssertNotNil(manual.setMeasureManualLayoutWidth(240, for: measureID))
                case 1: XCTAssertEqual(manual.setChordEventManualHorizontalScale(0.73, for: chordID), 0.73)
                default:
                    XCTAssertTrue(manual.moveChordEventInCommittedChordLane(chordID, to: measureID,
                        atFraction: nil, visualFraction: 0.5, preserveMusicalPlacement: true,
                        allowsLeadingVisualInset: true))
                }
                let before = manual
                var reference = manual
                removeMarkers(&reference)
                let actualRow = try sparseRow(manual, page: layout(manual, size: size))
                let referenceRow = try sparseRow(reference, page: layout(reference, size: size))
                if choice == 0 {
                    XCTAssertEqual(actualRow.measures.map(\.frame), referenceRow.measures.map(\.frame),
                        "An explicit measure width must retain its existing layout")
                }
                let actual = try XCTUnwrap(actualRow.measures[0].chordLayouts.first { $0.id == chordID })
                if choice == 1 {
                    XCTAssertEqual(actual.horizontalCompressionScale, 0.73, accuracy: 0.000_001)
                    XCTAssertFalse(actual.usesAutomaticImportedFit)
                } else if choice == 2 {
                    let band = actualRow.measures[0].chordBandFrame
                    XCTAssertEqual(actual.frame.minX, band.minX + band.width * 0.5, accuracy: 0.000_001,
                        "A saved manual visual fraction must retain its exact left anchor")
                    XCTAssertEqual(manual.chordEvent(id: chordID)?.manualVisualLaneFraction, 0.5)
                }
                XCTAssertEqual(manual, before)
                XCTAssertEqual(try reopen(manual), before)
            }
            XCTAssertEqual(try reopen(legacy), legacy)
            XCTAssertEqual(try reopen(ordinary), ordinary)
        }
    }

    func testSparseRowRepositoryReopenPreservesMusicIdentitySourceInkAndAnnotations() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for style in styles {
            let before = try fixture(style)
            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [before], selectedChartID: before.id,
                entitlements: .free))
            let bytes = try Data(contentsOf: repository.url)
            let snapshot = try XCTUnwrap(repository.loadSnapshot())
            let after = try XCTUnwrap(snapshot.charts.first)
            XCTAssertEqual(after, before)
            XCTAssertEqual(snapshot.selectedChartID, before.id)
            XCTAssertEqual(after.measures.map(\.id), before.measures.map(\.id))
            XCTAssertEqual(after.measures.flatMap(\.chordEvents), before.measures.flatMap(\.chordEvents))
            XCTAssertEqual(after.cueTexts, before.cueTexts)
            XCTAssertEqual(after.roadmapObjects, before.roadmapObjects)
            XCTAssertEqual(after.sourcePDFLibraryItemID, before.sourcePDFLibraryItemID)
            XCTAssertEqual(after.pageHandwrittenNotationData, before.pageHandwrittenNotationData)
            XCTAssertEqual(after.measures.map(\.handwrittenRhythmicNotationData),
                before.measures.map(\.handwrittenRhythmicNotationData))
            let size = pageSize(.leland)
            XCTAssertEqual(try stableSystemIdentities(layout(after, size: size)),
                try stableSystemIdentities(layout(before, size: size)))
            _ = try sparseRow(after, page: layout(after, size: size))
            XCTAssertEqual(try Data(contentsOf: repository.url), bytes)
        }
    }

    func testImportedRowWidthProvenanceAndGeometrySurviveChordEditsAndClearing() throws {
        for style in styles {
            var chart = try fixture(style)
            let size = pageSize(.leland)
            let initialPage = layout(chart, size: size)
            let initialRow = try sparseRow(chart, page: initialPage)
            let frames = initialRow.measures.map(\.frame)
            let measureIDs = chart.systems[1].measures.map(\.id)
            let pageInk = chart.pageHandwrittenNotationData
            let measureInk = chart.measures.map(\.handwrittenRhythmicNotationData)
            let inkSpaces = chart.measures.map(\.handwrittenRhythmicNotationCoordinateSpace)
            let cues = chart.cueTexts
            let roadmap = chart.roadmapObjects
            let sourceID = chart.sourcePDFLibraryItemID
            let flags = [Bool?](repeating: true, count: chart.systems.count)
            XCTAssertEqual(try importedRowFlags(chart), flags,
                "Only a fresh conversion opts its source rows into persistent full-row geometry")
            XCTAssertEqual(initialRow.frame.maxX,
                initialPage.paperFrame(for: initialRow).maxX - 34, accuracy: 0.001)
            func assertStable(_ current: Chart, _ phase: String) throws {
                let beforeLayout = current
                let row = try sparseRow(current, page: layout(current, size: size))
                XCTAssertEqual(row.measures.map(\.frame), frames, phase)
                XCTAssertEqual(current.systems[1].measures.map(\.id), measureIDs, phase)
                XCTAssertEqual(current.pageHandwrittenNotationData, pageInk, phase)
                XCTAssertEqual(current.measures.map(\.handwrittenRhythmicNotationData), measureInk, phase)
                XCTAssertEqual(current.measures.map(\.handwrittenRhythmicNotationCoordinateSpace), inkSpaces, phase)
                XCTAssertEqual(current.cueTexts, cues, phase)
                XCTAssertEqual(current.roadmapObjects, roadmap, phase)
                XCTAssertEqual(current.sourcePDFLibraryItemID, sourceID, phase)
                XCTAssertEqual(try importedRowFlags(current), flags, phase)
                XCTAssertEqual(current, beforeLayout, phase)
                let saved = try reopen(current)
                XCTAssertEqual(saved, current, phase)
                XCTAssertEqual(try importedRowFlags(saved), flags, phase)
                XCTAssertEqual(try sparseRow(saved, page: layout(saved, size: size)).measures.map(\.frame), frames, phase)
            }
            let original = try XCTUnwrap(chart.systems[1].measures[0].chordEvents.first)
            XCTAssertEqual(chart.setChordEventManualHorizontalScale(0.62, for: original.id), 0.62)
            try assertStable(chart, "manual chord resize")
            XCTAssertTrue(chart.moveChordEventInCommittedChordLane(original.id, to: measureIDs[0],
                atFraction: nil, visualFraction: 0.5, preserveMusicalPlacement: true,
                allowsLeadingVisualInset: true))
            XCTAssertEqual(chart.chordEvent(id: original.id)?.startPosition, original.startPosition)
            XCTAssertEqual(chart.chordEvent(id: original.id)?.sourceInkData, original.sourceInkData)
            try assertStable(chart, "manual chord move")
            let replacement = try ChordSymbolParser.parse("F7(b9)")
            XCTAssertTrue(chart.replaceDisplayedChordEvent(original.id, with: replacement, rawInput: "F7(b9)"))
            XCTAssertEqual(chart.chordEvent(id: original.id)?.startPosition, original.startPosition)
            XCTAssertEqual(chart.chordEvent(id: original.id)?.sourceInkData, original.sourceInkData)
            try assertStable(chart, "chord correction")
            let firstIDs = chart.systems[1].measures[0].chordEvents.map(\.id)
            for id in firstIDs {
                XCTAssertTrue(chart.deleteChordEvent(id))
                try assertStable(chart, "clear first measure, including its final imported chord")
            }
            let newID = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("Dm7"),
                rawInput: "Dm7", to: measureIDs[0], atFraction: 0.25))
            XCTAssertNil(chart.chordEvent(id: newID)?.automaticallyFitsImportedSlot)
            try assertStable(chart, "insert an ordinary unmarked chord")
            let remainingImportedIDs = chart.systems[1].measures[1].chordEvents.map(\.id)
            for id in remainingImportedIDs {
                XCTAssertTrue(chart.deleteChordEvent(id))
                try assertStable(chart, "remove remaining imported chords")
            }
            XCTAssertTrue(chart.deleteChordEvent(newID))
            XCTAssertTrue(chart.systems[1].measures.allSatisfy { $0.chordEvents.isEmpty })
            try assertStable(chart, "remove the last chord from the entire source row")
            let legacy = try withoutImportedRowWidth(chart)
            XCTAssertEqual(try importedRowFlags(legacy), [Bool?](repeating: nil, count: chart.systems.count))
            XCTAssertEqual(try reopen(legacy), legacy)
        }
    }

    func testImportedFullRowGeometryDoesNotDependOnWhetherItsLastBarIsOpen() throws {
        for style in styles {
            let committed = try fixture(style)
            var openLast = committed
            // A deliberate synthetic pair isolates terminal bar state without
            // invoking commitOpenMeasure, which also appends a musical measure.
            openLast.systems[1].measures[1].authoringState = .open
            let openBeforeLayout = openLast
            let size = pageSize(.leland)
            let closedPage = layout(committed, size: size)
            let openPage = layout(openLast, size: size)
            let closedRow = try sparseRow(committed, page: closedPage)
            let openRow = try sparseRow(openLast, page: openPage)
            XCTAssertEqual(closedRow.measures.count, 2)
            XCTAssertEqual(openRow.measures.count, 2)
            XCTAssertEqual(closedRow.frame.maxX,
                closedPage.paperFrame(for: closedRow).maxX - 34, accuracy: 0.001)
            XCTAssertEqual(openRow.frame.maxX,
                openPage.paperFrame(for: openRow).maxX - 34, accuracy: 0.001)
            XCTAssertEqual(openRow.frame, closedRow.frame,
                "Import row allocation must not rely on the open-last-measure filler rule")
            XCTAssertEqual(openRow.measures.map(\.frame), closedRow.measures.map(\.frame))
            XCTAssertEqual(openRow.measures.map(\.staffFrame), closedRow.measures.map(\.staffFrame))
            XCTAssertEqual(openRow.measures.map(\.trailingBarlineFrame), closedRow.measures.map(\.trailingBarlineFrame),
                "Opening a terminal bar must not shift the saved source measure boundaries")
            XCTAssertEqual(openRow.measures.flatMap(\.chordLayouts).map(\.frame),
                closedRow.measures.flatMap(\.chordLayouts).map(\.frame))
            XCTAssertEqual(openLast.measures.map(\.id), committed.measures.map(\.id))
            XCTAssertEqual(openLast.measures.flatMap(\.chordEvents), committed.measures.flatMap(\.chordEvents))
            XCTAssertEqual(openLast.measures.map(\.handwrittenRhythmicNotationData),
                committed.measures.map(\.handwrittenRhythmicNotationData))
            XCTAssertEqual(openLast.pageHandwrittenNotationData, committed.pageHandwrittenNotationData)
            XCTAssertEqual(openLast.cueTexts, committed.cueTexts)
            XCTAssertEqual(openLast.roadmapObjects, committed.roadmapObjects)
            XCTAssertEqual(openLast.sourcePDFLibraryItemID, committed.sourcePDFLibraryItemID)
            XCTAssertEqual(openLast, openBeforeLayout)
            XCTAssertEqual(try reopen(openLast), openBeforeLayout)
            openLast.systems[1].measures[1].authoringState = .committed
            XCTAssertEqual(openLast, committed,
                "Restoring bar state must recover the exact original chart, including source ink")
        }
    }

    func testUnequalImportedChordWidthsUseFeasibleSpaceWithinTheSameMeasure() throws {
        for style in styles {
            let cell = style == .simpleChordSheet
                ? "Bbmaj7(#11)/D C Dm7 G7" : "Bbmaj13(b9)(#9)(#11)/F# C Dm7 G7"
            let chart = try fixture(style, cell: cell)
            let before = chart
            let size = pageSize(.leland)
            let page = layout(chart, size: size)
            let row = try sparseRow(chart, page: page)
            let renderer = LeadSheetNotationRenderer(chart: chart)
            for measure in row.measures {
                let guide = LeadSheetChordPlacementGuidePolicy.guideFrame(for: measure,
                    referenceFrame: measure.chordBandFrame)
                let source = try XCTUnwrap(chart.measure(id: try XCTUnwrap(measure.sourceMeasureID)))
                let boundary = try alphaBounds(contentFrame: measure.trailingBarlineFrame) {
                    renderer.drawBarline(source.barlineAfter, in: measure.trailingBarlineFrame)
                }
                let right = min(guide.maxX, boundary.minX - 3)
                var cursor = guide.minX
                var widths: [CGFloat] = []
                var feasiblePaint: [CGRect] = []
                // Construct an independent full-size packing witness: 2pt on
                // each side of every actual alpha box plus 3pt between boxes.
                // This is deliberately stricter than a bare nonoverlap proof.
                for event in source.chordEvents {
                    var natural = try XCTUnwrap(measure.chordLayouts.first { $0.id == event.id })
                    natural.horizontalCompressionScale = 1
                    natural.frame = CGRect(origin: .zero, size: natural.naturalFrame.size)
                    natural.fitFrame = natural.frame
                    let relative = try alphaBounds(natural, renderer: renderer)
                    widths.append(relative.width)
                    natural.frame.origin = CGPoint(x: cursor + 2 - relative.minX,
                        y: natural.naturalFrame.minY)
                    natural.fitFrame = natural.frame
                    let alpha = try alphaBounds(natural, renderer: renderer)
                    feasiblePaint.append(alpha)
                    cursor = alpha.maxX + 2 + 3
                }
                let slack = right - (cursor - 3)
                let context = "\(style) natural alpha widths=\(widths), padded slack=\(slack), guide=\(guide)"
                XCTAssertEqual(source.chordEvents.count, 4, context)
                XCTAssertGreaterThan(try XCTUnwrap(widths.max()) - XCTUnwrap(widths.min()), 30,
                    "Fixture must have genuinely unequal natural widths: \(context)")
                XCTAssertGreaterThan(slack, 10,
                    "Full size needs more than ten points of independently measured PADDED slack: \(context)")
                for pair in zip(feasiblePaint, feasiblePaint.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(pair.1.minX - pair.0.maxX, 6.5, context)
                }
                let actual = try measure.chordLayouts.map { glyph -> CGRect in
                    let uncompressed = renderer.chordPaintedBounds(for: glyph,
                        primaryFontSize: glyph.baseFontSize, horizontalScale: 1, paintOutset: 0)
                    XCTAssertEqual(glyph.horizontalCompressionScale, 1, accuracy: 0.000_001,
                        "A feasible unequal-width measure must use natural size: \(context); anchor=\(glyph.frame.minX), conservative=\(uncompressed)")
                    XCTAssertFalse(glyph.importedFitNeedsMoreSpace, context)
                    return try alphaBounds(glyph, renderer: renderer)
                }
                for rect in actual {
                    XCTAssertGreaterThanOrEqual(rect.minX, guide.minX - 0.34, context)
                    XCTAssertLessThanOrEqual(rect.maxX, boundary.minX - 0.5, context)
                }
                for pair in zip(actual, actual.dropFirst()) {
                    XCTAssertLessThanOrEqual(pair.0.maxX + 0.5, pair.1.minX, context)
                }
            }
            XCTAssertEqual(chart, before)
            XCTAssertEqual(try reopen(chart), before)
            // The same full-row provenance remains present in these controls.
            // Removing per-chord provenance must preserve ordinary engraving;
            // explicit manual size and visual placement must remain authoritative.
            var ordinary = chart
            removeMarkers(&ordinary)
            let ordinaryBefore = ordinary
            _ = layout(ordinary, size: size)
            XCTAssertEqual(ordinary, ordinaryBefore)
            var manual = chart
            let measureID = manual.systems[1].measures[0].id
            let chordID = try XCTUnwrap(manual.systems[1].measures[0].chordEvents.first?.id)
            XCTAssertEqual(manual.setChordEventManualHorizontalScale(0.63, for: chordID), 0.63)
            XCTAssertTrue(manual.moveChordEventInCommittedChordLane(chordID, to: measureID,
                atFraction: nil, visualFraction: 0.125, preserveMusicalPlacement: true,
                allowsLeadingVisualInset: true))
            let manualBefore = manual
            var reference = manual
            removeMarkers(&reference)
            let actualManual = try XCTUnwrap(sparseRow(manual, page: layout(manual, size: size))
                .measures[0].chordLayouts.first { $0.id == chordID })
            let expectedManual = try XCTUnwrap(sparseRow(reference, page: layout(reference, size: size))
                .measures[0].chordLayouts.first { $0.id == chordID })
            XCTAssertEqual(actualManual, expectedManual)
            XCTAssertEqual(actualManual.horizontalCompressionScale, 0.63, accuracy: 0.000_001)
            XCTAssertEqual(manual, manualBefore)
            XCTAssertEqual(try reopen(manual), manualBefore)
        }
    }

    private func importedRowFlags(_ chart: Chart) throws -> [Bool?] {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(
            with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
        return try XCTUnwrap(object["systems"] as? [[String: Any]])
            .map { $0["usesImportedFullRowWidth"] as? Bool }
    }

    private func fixture(_ style: ChartLayoutStyle, family: ChartFontFamilyPreset = .leland,
        cell: String? = nil) throws -> Chart {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let two = "Bbmaj7(#11)/D Db7(#11)/F#"
        let dense = cell ?? (style == .simpleChordSheet ? two : "\(two) \(two)")
        var draft = PDFEditableChartDraft(title: "Synthetic sparse imported row",
            rows: [["C", "F", "G7", "C"], [dense, dense]], drawnBarlineRows: [0, 1], layoutStyle: style)
        draft.importedCues = [PDFImportedCue(location: .init(rowIndex: 1, measureIndex: 0), text: "Bridge")]
        draft.importedRepeatRanges = [PDFImportedRepeatRange(start: .init(rowIndex: 0, measureIndex: 0),
            end: .init(rowIndex: 0, measureIndex: 3))]
        var chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        chart.typography = ChartTypographySettings(matchedSet: family)
        chart.systems[1].startsNewPage = true
        let ink = sourceInk()
        chart.systems[1].measures[0].chordEvents[0].sourceInkData = ink
        let persistent = try XCTUnwrap(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(ink))
        chart.pageHandwrittenNotationData = persistent
        XCTAssertTrue(chart.setMeasureHandwrittenRhythmicNotationDrawing(persistent,
            for: chart.systems[1].measures[0].id, assumesNormalizedPersistentInk: true))
        XCTAssertEqual(try reopen(chart), chart, "Fixture must be canonical before any geometry assertions")
        return chart
    }

    private func pageSize(_ family: ChartFontFamilyPreset) -> CGSize {
        CGSize(width: family == .leland ? LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth : 1_376,
            height: 1_100)
    }
    private func layout(_ chart: Chart, size: CGSize) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
    }
    private func sparseRow(_ chart: Chart, page: LeadSheetPageLayout) throws -> LeadSheetSystemLayout {
        let ids = chart.systems[1].measures.map(\.id)
        let row = try XCTUnwrap(page.systems.first { $0.measures.first?.sourceMeasureID == ids.first })
        XCTAssertEqual(page.pages.count, 2)
        XCTAssertTrue(try XCTUnwrap(page.pages.dropFirst().first).systemIDs.contains(row.id))
        XCTAssertEqual(row.measures.compactMap(\.sourceMeasureID), ids)
        return row
    }
    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }
    // Legacy Rhythm packing uses ephemeral rendered-system UUIDs. Normalize
    // only those IDs and their page memberships to the first source measure;
    // every geometry, glyph, source ID and annotation remains exactly compared.
    private func stableSystemIdentities(_ layout: LeadSheetPageLayout) throws -> LeadSheetPageLayout {
        var result = layout
        var identities: [UUID: UUID] = [:]
        for index in result.systems.indices {
            let sourceID = try XCTUnwrap(result.systems[index].measures.first?.sourceMeasureID)
            identities[result.systems[index].id] = sourceID
            result.systems[index].id = sourceID
        }
        for index in result.pages.indices {
            result.pages[index].systemIDs = try result.pages[index].systemIDs.map { try XCTUnwrap(identities[$0]) }
        }
        return result
    }
    private func withoutImportedRowWidth(_ chart: Chart) throws -> Chart {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(
            with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
        var systems = try XCTUnwrap(object["systems"] as? [[String: Any]])
        for index in systems.indices { systems[index].removeValue(forKey: "usesImportedFullRowWidth") }
        object["systems"] = systems
        return try ChartPersistenceCoders.decoder.decode(Chart.self,
            from: JSONSerialization.data(withJSONObject: object))
    }
    private func removeMarkers(_ chart: inout Chart) {
        for row in chart.systems.indices {
            for measure in chart.systems[row].measures.indices {
                for event in chart.systems[row].measures[measure].chordEvents.indices {
                    chart.systems[row].measures[measure].chordEvents[event].automaticallyFitsImportedSlot = nil
                }
            }
        }
    }
    private func sourceInk() -> Data {
        let points = [CGPoint(x: 16, y: 20), CGPoint(x: 21, y: 12), CGPoint(x: 28, y: 20)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 100))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: .identity, mask: nil, randomSeed: 72)]).dataRepresentation()
    }

    private func alphaBounds(_ glyph: LeadSheetChordLayout,
        renderer: LeadSheetNotationRenderer) throws -> CGRect {
        let size = renderer.chordRenderSize(for: glyph,
            primaryFontSize: renderer.chordRenderFit(for: glyph).rootFontSize)
        return try alphaBounds(contentFrame: CGRect(origin: glyph.frame.origin, size: size)) {
            renderer.drawChord(glyph)
        }
    }
    private func alphaBounds(contentFrame: CGRect, draw: () -> Void) throws -> CGRect {
        let padding: CGFloat = 128
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3; format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: ceil(contentFrame.width) + padding * 2,
            height: ceil(contentFrame.height) + padding * 2), format: format).image { context in
            context.cgContext.translateBy(x: padding - contentFrame.minX, y: padding - contentFrame.minY)
            draw()
        }
        let cg = try XCTUnwrap(image.cgImage)
        let stride = cg.width * 4
        var pixels = [UInt8](repeating: 0, count: cg.height * stride)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
                bitsPerComponent: 8, bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        }
        var x0 = cg.width, y0 = cg.height, x1 = -1, y1 = -1
        for y in 0..<cg.height {
            for x in 0..<cg.width where pixels[y * stride + x * 4 + 3] > 8 {
                x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y)
            }
        }
        XCTAssertGreaterThanOrEqual(x1, x0); XCTAssertGreaterThanOrEqual(y1, y0)
        XCTAssertGreaterThan(x0, 2); XCTAssertGreaterThan(y0, 2)
        XCTAssertLessThan(x1, cg.width - 3); XCTAssertLessThan(y1, cg.height - 3)
        return CGRect(x: CGFloat(x0) / image.scale + contentFrame.minX - padding,
            y: CGFloat(y0) / image.scale + contentFrame.minY - padding,
            width: CGFloat(x1 - x0 + 1) / image.scale, height: CGFloat(y1 - y0 + 1) / image.scale)
    }
}
#endif
