import CoreGraphics
import Foundation
import XCTest
#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import UIKit
#endif
@testable import iChart

/// Select the import style before conversion. These synthetic workflows must
/// not pass by converting Simple first and changing only the saved style flag.
final class PDFEditableChartStyleTests: XCTestCase {
    func testSelectedStyleConversionAndRepositoryReopenPreserveSourceLinkedMusicAndNotation() throws {
        let sourceID = UUID()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = annotatedDraft()
            draft.layoutStyle = style
            let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
            XCTAssertEqual(chart.layoutStyle, style)
            try assertAnnotatedContent(chart, sourceID: sourceID)

            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id,
                entitlements: .free))
            let snapshot = try XCTUnwrap(repository.loadSnapshot())
            XCTAssertEqual(snapshot.selectedChartID, chart.id)
            let reopened = try XCTUnwrap(snapshot.charts.first)
            XCTAssertEqual(snapshot.charts.count, 1)
            XCTAssertEqual(reopened, chart)
            XCTAssertEqual(reopened.layoutStyle, style)
            try assertAnnotatedContent(reopened, sourceID: sourceID)
        }
    }

    func testSelectedStyleOwnsStaffLayoutAndCreationDefaultsWithoutInventingSourceRhythms() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = annotatedDraft()
            draft.layoutStyle = style
            let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
            let rhythm = style == .rhythmSectionSheet

            XCTAssertEqual(chart.defaultMeter, Meter(numerator: 4, denominator: 4))
            XCTAssertEqual(chart.staffStyle, .fiveLine)
            XCTAssertEqual(chart.defaultClef, rhythm ? .bass : .treble)
            XCTAssertEqual(chart.renderedClef, rhythm ? .bass : .treble)
            XCTAssertEqual(chart.hasExplicitClefSelection, rhythm)
            XCTAssertTrue(chart.hasCompletedInitialSetup)
            XCTAssertEqual(chart.stylePreset, rhythm ? .gigSheet : .cleanStudio)
            XCTAssertEqual(chart.engravingPreset, rhythm ? .wide : .compact)
            XCTAssertTrue(chart.systems.allSatisfy { $0.spacingMode == (rhythm ? .relaxed : .compact) })
            XCTAssertTrue(chart.measures.allSatisfy {
                $0.beatGridPreset == (rhythm ? .eighthSubdivision : .simple)
                    && $0.rhythmMap == nil && $0.pitchedNoteEvents.isEmpty
                    && $0.handwrittenRhythmicNotationData == nil
            })
            XCTAssertTrue(chart.measures.flatMap(\.chordEvents).allSatisfy {
                $0.duration == .slash && $0.rhythmPlacement == .inline
                    && $0.mappedRhythmSlotIndex == nil && $0.sourceInkData == nil
            }, "Choosing a staff style must not infer source rhythm or remap imported chord timing")

            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: 932, height: 1_100))
            XCTAssertFalse(layout.systems.isEmpty)
            XCTAssertTrue(layout.systems.allSatisfy {
                rhythm ? $0.staffLineYPositions.count == 5 : $0.staffLineYPositions.isEmpty
            })
            if rhythm { XCTAssertNotNil(layout.systems.first?.clefFrame) }
            XCTAssertEqual(layout.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
                chart.measures.map(\.id))
            XCTAssertTrue(layout.systems.flatMap(\.measures).allSatisfy { $0.noteLayouts.isEmpty },
                "A chord-only import leaves the staff available for the user's own rhythm ink")
            XCTAssertEqual(layout.systems.flatMap(\.measures).flatMap(\.chordLayouts).map(\.id),
                chart.measures.flatMap(\.chordEvents).map(\.id))
        }
    }

    func testExistingTextDraftDefaultsToSimpleAndSelectionDoesNotChangeReviewOrUserEdits() throws {
        let implicit = try PDFEditableChartDraft.read(title: "Legacy synthetic grid", pages: ["| C | G7 |"])
        XCTAssertEqual(implicit.layoutStyle, .simpleChordSheet)
        let legacyChart = try implicit.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertEqual(legacyChart.layoutStyle, .simpleChordSheet)
        XCTAssertEqual(legacyChart.measures.map { $0.chordEvents.map(\.rawInput) }, [["C"], ["G7"]])

        var draft = PDFEditableChartDraft(title: "Review corrections", rows: [["Cmaj7"], ["Mystery"]],
            drawnBarlineRows: [0, 1])
        draft.importedCues = [PDFImportedCue(location: location(0, 0), text: "Intro")]
        draft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 0), end: location(1, 0))]
        let originalRows = draft.rows
        let unknownIssue = try XCTUnwrap(draft.reviewIssue(forMeasure: "Mystery", rowIndex: 1))
        let editedPreview = draft.previewText(forMeasure: "Cmaj7", rowIndex: 0)

        for style in [ChartLayoutStyle.rhythmSectionSheet, .simpleChordSheet] {
            draft.layoutStyle = style
            XCTAssertEqual(draft.rows, originalRows)
            XCTAssertEqual(draft.reviewIssue(forMeasure: draft.rows[1][0], rowIndex: 1), unknownIssue)
            XCTAssertEqual(draft.previewText(forMeasure: draft.rows[0][0], rowIndex: 0), editedPreview)
            XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID())) { error in
                guard let error = error as? PDFEditableChartDraftError,
                      case let .invalidMeasure(row, measure, _) = error else {
                    return XCTFail("Expected the unresolved source measure to require review: \(error)")
                }
                XCTAssertEqual(row, 2)
                XCTAssertEqual(measure, 1)
            }
        }

        draft.rows[1][0] = "Dm7 G7"
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            draft.layoutStyle = style
            let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
            XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) }, [["Cmaj7"], ["Dm7", "G7"]])
            XCTAssertEqual(chart.cueTexts.map(\.text), ["Intro"])
            XCTAssertEqual(chart.cueTexts.first?.anchorMeasureID, chart.measures[0].id)
            XCTAssertEqual(chart.roadmapObjects.first?.startMeasureID, chart.measures[0].id)
            XCTAssertEqual(chart.roadmapObjects.first?.endMeasureID, chart.measures[1].id)
        }
    }

    func testNineMeasureSourceRowKeepsEveryCellAndNotationThroughSelectedStyleAndLayout() throws {
        let firstRow = ["C", "Dbmaj7", "D7", "Ebm7", "E", "Fadd9", "F#m7", "G7", "Abmaj7"]
        let rows = [firstRow, ["A7", "Bbmaj7"]]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = PDFEditableChartDraft(title: "Long source row", rows: rows, drawnBarlineRows: [0, 1])
            draft.layoutStyle = style
            draft.importedCues = [PDFImportedCue(location: location(0, 8), text: "Last source cell")]
            draft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 8), end: location(1, 1))]
            let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())

            XCTAssertEqual(chart.systems.map { $0.measures.count }, [9, 2])
            XCTAssertEqual(chart.measures.map(\.index), Array(1...11))
            XCTAssertEqual(Set(chart.measures.map(\.id)).count, 11)
            XCTAssertEqual(chart.measures.map { $0.chordEvents.compactMap(\.rawInput) },
                rows.flatMap { $0 }.map { [$0] })
            XCTAssertEqual(chart.cueTexts.first?.anchorMeasureID, chart.measures[8].id)
            XCTAssertEqual(chart.roadmapObjects.first?.startMeasureID, chart.measures[8].id)
            XCTAssertEqual(chart.roadmapObjects.first?.endMeasureID, chart.measures[10].id)

            for size in [CGSize(width: 932, height: 1_100), CGSize(width: 612, height: 792)] {
                let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
                XCTAssertEqual(layout.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
                    chart.measures.map(\.id),
                    "Natural staff wrapping may change displayed rows, but cannot omit or reorder source cells")
            }
        }
    }

    func testSelectedStyleLimitRejectsExplicitlyInsteadOfTruncatingOrFallingBack() throws {
        let sourceID = UUID()
        let twentyCells = Array(repeating: "C7", count: 20)
        var simple = PDFEditableChartDraft(title: "Simple boundary", rows: [twentyCells])
        let boundary = try simple.makeChart(sourcePDFLibraryItemID: sourceID)
        XCTAssertEqual(boundary.systems.map { $0.measures.count }, [20])
        simple.rows[0].append("G7")
        assertUnsupported(simple)
        XCTAssertEqual(simple.rows[0].count, 21, "A failed conversion must retain every review cell")

        var rhythm = simple
        rhythm.layoutStyle = .rhythmSectionSheet
        let chart = try rhythm.makeChart(sourcePDFLibraryItemID: sourceID)
        XCTAssertEqual(chart.layoutStyle, .rhythmSectionSheet)
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [21])
        XCTAssertEqual(chart.measures.map { $0.chordEvents.compactMap(\.rawInput) },
            (twentyCells + ["G7"]).map { [$0] })
        XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID)

        var unsupported = annotatedDraft()
        unsupported.layoutStyle = .leadSheet
        assertUnsupported(unsupported)
        XCTAssertEqual(unsupported.layoutStyle, .leadSheet,
            "An unsupported choice must not silently save as another style")
    }

    #if canImport(UIKit) && canImport(PDFKit)
    @MainActor
    func testSelectedStyleExportsEveryImportedCellAndRetainedNotationWithProofAttachments() async throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceID = UUID()
        let rows = [["Cmaj7", "Dm7", "G7", "Cmaj7", "Fmaj7"], ["Fm7", "Bb7", "Ebmaj7", "Abmaj7"]]

        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = PDFEditableChartDraft(title: "Selected import style proof", rows: rows,
                drawnBarlineRows: [0, 1])
            draft.layoutStyle = style
            draft.importedCues = [PDFImportedCue(location: location(0, 0), text: "Intro"),
                PDFImportedCue(location: location(1, 2), text: "4x", atFraction: 0.75)]
            draft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 1), end: location(1, 2))]
            let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)
            let originalChart = chart
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                pageSize: CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth, height: 1_100))
            let renderedMeasures = layout.systems.flatMap(\.measures)
            XCTAssertEqual(renderedMeasures.compactMap(\.sourceMeasureID), chart.measures.map(\.id))
            XCTAssertEqual(renderedMeasures.flatMap(\.chordLayouts).map(\.id),
                chart.measures.flatMap(\.chordEvents).map(\.id))
            XCTAssertEqual(Set(renderedMeasures.flatMap(\.cueTextLayouts).map(\.id)), Set(chart.cueTexts.map(\.id)))
            XCTAssertEqual(Set(renderedMeasures.flatMap(\.repeatMarkerLayouts).map(\.roadmapObjectID)),
                Set(chart.roadmapObjects.map(\.id)))
            XCTAssertTrue(layout.systems.allSatisfy {
                style == .rhythmSectionSheet ? $0.staffLineYPositions.count == 5 : $0.staffLineYPositions.isEmpty
            })

            let exported = try await PDFChartExporter(exportDirectory: directory).exportPDF(for: chart)
            let bytes = try Data(contentsOf: exported.url)
            let document = try XCTUnwrap(PDFDocument(data: bytes))
            XCTAssertEqual(exported.layoutStyle, style)
            XCTAssertEqual(document.pageCount, exported.pageCount)
            XCTAssertEqual(document.pageCount, layout.pages.count)
            XCTAssertGreaterThan(document.pageCount, 0)
            XCTAssertEqual(exported.fileSizeBytes, bytes.count)
            for (index, expectedPage) in layout.pages.enumerated() {
                let page = try XCTUnwrap(document.page(at: index))
                let bounds = page.bounds(for: .mediaBox)
                XCTAssertEqual(bounds.width, expectedPage.frame.width, accuracy: 0.01)
                XCTAssertEqual(bounds.height, expectedPage.frame.height, accuracy: 0.01)
            }
            let text = try XCTUnwrap(document.string)
            XCTAssertTrue(text.uppercased().contains(draft.title.uppercased()))
            XCTAssertTrue(text.contains("Intro"))
            XCTAssertTrue(text.contains("4x"))
            for event in chart.measures.flatMap(\.chordEvents) {
                XCTAssertPDFExtractedTextContains(text, visibleChordText: event.symbol.displayText)
            }
            XCTAssertEqual(chart, originalChart)
            XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID)

            let pdfAttachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "com.adobe.pdf")
            pdfAttachment.name = "selected-pdf-import-\(style.rawValue)"
            pdfAttachment.lifetime = .keepAlways
            add(pdfAttachment)
            let page = try XCTUnwrap(document.page(at: 0))
            let bounds = page.bounds(for: .mediaBox)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { renderer in
                UIColor.white.setFill()
                renderer.fill(CGRect(origin: .zero, size: bounds.size))
                renderer.cgContext.translateBy(x: 0, y: bounds.height)
                renderer.cgContext.scaleBy(x: 1, y: -1)
                page.draw(with: .mediaBox, to: renderer.cgContext)
            }
            let imageAttachment = XCTAttachment(image: image)
            imageAttachment.name = "selected-pdf-import-\(style.rawValue)-page-1"
            imageAttachment.lifetime = .keepAlways
            add(imageAttachment)
        }
    }
    #endif

    private func annotatedDraft() -> PDFEditableChartDraft {
        var draft = PDFEditableChartDraft(title: "Synthetic style choice",
            rows: [["Cadd9 E E", "", "F#m7 B7"], ["Bbmaj7 Bm(maj7)", "G/D"]],
            drawnBarlineRows: [0, 1])
        draft.importedCues = [PDFImportedCue(location: location(0, 0), text: "Intro"),
            PDFImportedCue(location: location(0, 2), text: "4x", atFraction: 0.75),
            PDFImportedCue(location: location(1, 0), text: "Segno")]
        draft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 1), end: location(1, 1))]
        return draft
    }

    private func assertAnnotatedContent(_ chart: Chart, sourceID: UUID,
        file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID, file: file, line: line)
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [3, 2], file: file, line: line)
        XCTAssertEqual(chart.systems.map(\.lineBreakRule), [.automatic, .forced], file: file, line: line)
        let raw = [["Cadd9", "E", "E"], [], ["F#m7", "B7"], ["Bbmaj7", "Bm(maj7)"], ["G/D"]]
        XCTAssertEqual(chart.measures.map { $0.chordEvents.compactMap(\.rawInput) }, raw, file: file, line: line)
        XCTAssertEqual(chart.measures.flatMap(\.chordEvents).map(\.symbol),
            try raw.flatMap { $0 }.map(ChordSymbolParser.parse), file: file, line: line)
        XCTAssertEqual(Set(chart.measures.map(\.id)).count, 5, file: file, line: line)
        XCTAssertTrue(chart.measures.allSatisfy { $0.authoringState == .committed }, file: file, line: line)
        let repeated = chart.measures[0].chordEvents
        XCTAssertEqual(Set(repeated.map(\.id)).count, 3, file: file, line: line)
        for (index, event) in repeated.enumerated() {
            XCTAssertEqual(try XCTUnwrap(event.startPosition.startOffset(in: chart.defaultMeter)),
                Double(index) / 3, accuracy: 0.000001, file: file, line: line)
        }
        XCTAssertEqual(chart.cueTexts.map(\.text), ["Intro", "4x", "Segno"], file: file, line: line)
        XCTAssertEqual(chart.cueTexts.map(\.anchorMeasureID),
            [chart.measures[0].id, chart.measures[2].id, chart.measures[3].id], file: file, line: line)
        XCTAssertEqual(chart.cueTexts.map(\.beatFraction), [0, 0.75, 0], file: file, line: line)
        for cue in chart.cueTexts {
            XCTAssertEqual(cue.position, .above, file: file, line: line)
            let measure = try XCTUnwrap(chart.measures.first { $0.id == cue.anchorMeasureID }, file: file, line: line)
            XCTAssertEqual(measure.cueTextIDs, [cue.id], file: file, line: line)
        }
        XCTAssertEqual(chart.roadmapObjects.count, 1, file: file, line: line)
        let span = try XCTUnwrap(chart.roadmapObjects.first, file: file, line: line)
        XCTAssertEqual(span.type, .repeatSpan, file: file, line: line)
        XCTAssertEqual(span.startMeasureID, chart.measures[1].id, file: file, line: line)
        XCTAssertEqual(span.endMeasureID, chart.measures[4].id, file: file, line: line)
        XCTAssertEqual(span.anchorSystemID, chart.systems[0].id, file: file, line: line)
        XCTAssertEqual(chart.measures[1].roadmapObjectIDs, [span.id], file: file, line: line)
        XCTAssertEqual(chart.measures[4].roadmapObjectIDs, [span.id], file: file, line: line)
    }

    private func location(_ row: Int, _ measure: Int) -> PDFImportedMeasureLocation {
        PDFImportedMeasureLocation(rowIndex: row, measureIndex: measure)
    }

    private func assertUnsupported(_ draft: PDFEditableChartDraft,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()), file: file, line: line) { error in
            guard let error = error as? PDFEditableChartDraftError,
                  case .unsupportedStructure = error else {
                return XCTFail("Expected an explicit unsupportedStructure result: \(error)", file: file, line: line)
            }
        }
    }
}
