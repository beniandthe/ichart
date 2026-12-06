import Foundation
import XCTest
#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import UIKit
#endif
@testable import iChart

/// Synthetic notation metadata exercises draft-to-model conversion without
/// embedding a source PDF, private chart, or assumptions about source bar IDs.
final class PDFImportedNotationTests: XCTestCase {
    func testImportedCuesAndExplicitRepeatPairsKeepPhysicalMeasuresAndEveryChord() throws {
        let sourceID = UUID()
        let draft = annotatedDraft()
        let chart = try draft.makeChart(sourcePDFLibraryItemID: sourceID)

        XCTAssertEqual(chart.layoutStyle, .simpleChordSheet)
        try assertImportedContent(in: chart, sourceID: sourceID)
        XCTAssertEqual(draft.importedMeasureEvidence.map(\.sourceBarIdentifier),
            ["2", "9", "15", "31", "40", "99"],
            "Sparse source identifiers are provenance, not missing measures to synthesize")

        let repeatedChords = chart.systems[0].measures[0].chordEvents
        XCTAssertEqual(repeatedChords.map(\.rawInput), ["Cadd9", "E", "E"])
        XCTAssertEqual(Set(repeatedChords.map(\.id)).count, 3,
            "Two printed E events must remain separate editable chords")
        for (index, event) in repeatedChords.enumerated() {
            XCTAssertEqual(try XCTUnwrap(event.startPosition.startOffset(in: chart.defaultMeter)),
                Double(index) / 3, accuracy: 0.000001)
        }
        XCTAssertTrue(chart.measures.flatMap(\.chordEvents).allSatisfy { $0.sourceInkData == nil })
    }

    func testImportedNotationAndOriginalPDFLinkSurviveBothStylesCodableAndRepositoryReopen() throws {
        let sourceID = UUID()
        let original = try annotatedDraft().makeChart(sourcePDFLibraryItemID: sourceID)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = original
            chart.layoutStyle = style
            let decoded = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(chart))
            XCTAssertEqual(decoded, chart)
            XCTAssertEqual(decoded.layoutStyle, style)
            try assertImportedContent(in: decoded, sourceID: sourceID)

            let repository = FileChartRepository(url: directory.appendingPathComponent("\(style.rawValue).json"))
            let snapshot = ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free)
            try repository.saveSnapshot(snapshot)
            let reopened = try XCTUnwrap(repository.loadSnapshot())
            XCTAssertEqual(reopened.selectedChartID, chart.id)
            XCTAssertEqual(reopened.charts, [chart])
            try assertImportedContent(in: XCTUnwrap(reopened.charts.first), sourceID: sourceID)
        }
    }

    func testLiteralRepeatCountAndNavigationCueDoNotInventRepeatsOrExpandChordEvents() throws {
        var draft = PDFEditableChartDraft(title: "Literal source instructions",
            rows: [["Cadd9 E E", "G"]], drawnBarlineRows: [0])
        draft.importedCues = [
            PDFImportedCue(location: location(0, 0), text: "4x", atFraction: 0.75),
            PDFImportedCue(location: location(0, 1), text: "D.S. al Coda")
        ]
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())

        XCTAssertEqual(chart.measures.count, 2)
        XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) }, [["Cadd9", "E", "E"], ["G"]])
        XCTAssertEqual(chart.cueTexts.map(\.text), ["4x", "D.S. al Coda"])
        XCTAssertTrue(chart.roadmapObjects.isEmpty,
            "Literal source wording cannot establish repeat endpoints or a navigation target")
    }

    func testDuplicateExplicitPairUsesOneNativeSpanAndSingleMeasurePairUsesOneBackReference() throws {
        var draft = PDFEditableChartDraft(title: "Explicit repeat boundaries", rows: [["C", "F", "G"]])
        let range = PDFImportedRepeatRange(start: location(0, 0), end: location(0, 1))
        draft.importedRepeatRanges = [range, range,
            PDFImportedRepeatRange(start: location(0, 2), end: location(0, 2))]
        draft.importedCues = [PDFImportedCue(location: location(0, 0), text: "4x"),
            PDFImportedCue(location: location(0, 2), text: "4x")]
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())

        XCTAssertEqual(chart.roadmapObjects.count, 2)
        XCTAssertTrue(chart.roadmapObjects.allSatisfy { $0.type == .repeatSpan })
        let singleMeasure = chart.measures[2]
        let singleSpan = try XCTUnwrap(chart.roadmapObjects.first { $0.startMeasureID == singleMeasure.id })
        XCTAssertEqual(singleSpan.endMeasureID, singleMeasure.id)
        XCTAssertEqual(singleMeasure.roadmapObjectIDs, [singleSpan.id])
        XCTAssertEqual(chart.measures[0].roadmapObjectIDs.count, 1)
        XCTAssertEqual(chart.measures[0].roadmapObjectIDs, chart.measures[1].roadmapObjectIDs)
        XCTAssertEqual(chart.cueTexts.map(\.text), ["4x", "4x"])
        XCTAssertEqual(Set(chart.cueTexts.map(\.id)).count, 2,
            "The same literal instruction in separate measures needs distinct editable cues")
        XCTAssertEqual(chart.cueTexts.map(\.anchorMeasureID), [chart.measures[0].id, chart.measures[2].id])
    }

    func testInvalidCueRepeatAndEvidenceLocationsThrowUnsupportedStructure() {
        let invalidLocations = [location(-1, 0), location(0, -1), location(2, 0), location(1, 2),
            location(Int.max, 0), location(0, Int.max), location(Int.min, 0)]
        for invalid in invalidLocations {
            var cueDraft = plainDraft()
            cueDraft.importedCues = [PDFImportedCue(location: location(0, 0), text: "Valid cue"),
                PDFImportedCue(location: invalid, text: "Cue")]
            assertUnsupported(cueDraft)

            var startDraft = plainDraft()
            startDraft.importedRepeatRanges = [PDFImportedRepeatRange(start: invalid, end: location(1, 1))]
            assertUnsupported(startDraft)

            var endDraft = plainDraft()
            endDraft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 0), end: invalid)]
            assertUnsupported(endDraft)

            var evidenceDraft = plainDraft()
            evidenceDraft.importedMeasureEvidence = [PDFImportedMeasureEvidence(location: invalid,
                sourceBarIdentifier: "99", originalDescription: "Synthetic source cell")]
            assertUnsupported(evidenceDraft)
        }
    }

    func testInvertedRepeatAndInvalidCueValuesThrowWithoutSilentlyDroppingNotation() {
        var inverted = plainDraft()
        inverted.importedRepeatRanges = [PDFImportedRepeatRange(start: location(1, 1), end: location(0, 0))]
        assertUnsupported(inverted)

        for fraction in [Double.nan, Double.infinity, -Double.infinity, -0.01, 1.01] {
            var draft = plainDraft()
            draft.importedCues = [PDFImportedCue(location: location(0, 0), text: "Cue", atFraction: fraction)]
            assertUnsupported(draft)
        }
        var blankCue = plainDraft()
        blankCue.importedCues = [PDFImportedCue(location: location(0, 0), text: " \n ")]
        assertUnsupported(blankCue)
    }

    func testExistingDraftDefaultsCreateNoAdditionalNotation() throws {
        let draft = PDFEditableChartDraft(title: "Existing draft", rows: [["C", "G7"]])
        XCTAssertTrue(draft.importedCues.isEmpty)
        XCTAssertTrue(draft.importedRepeatRanges.isEmpty)
        XCTAssertTrue(draft.importedMeasureEvidence.isEmpty)
        let chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        XCTAssertTrue(chart.cueTexts.isEmpty)
        XCTAssertTrue(chart.roadmapObjects.isEmpty)
        XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) }, [["C"], ["G7"]])
    }

    #if canImport(UIKit) && canImport(PDFKit)
    @MainActor
    func testImportedCaptionTextIsRetainedByPDFExportAfterReopenInBothStyles() async throws {
        let sourceID = UUID()
        let original = try annotatedDraft().makeChart(sourcePDFLibraryItemID: sourceID)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,
            isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var styled = original
            styled.layoutStyle = style
            let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                from: ChartPersistenceCoders.encoder.encode(styled))
            let exported = try await PDFChartExporter(exportDirectory: directory).exportPDF(for: reopened)
            let document = try XCTUnwrap(PDFDocument(url: exported.url))
            XCTAssertGreaterThan(document.pageCount, 0)
            let text = try XCTUnwrap(document.string)
            XCTAssertTrue(text.contains("4x"), "Repeat counts must remain visible cue text in the exported chart")
            XCTAssertTrue(text.contains("D.S. al Coda"), "Literal navigation wording must survive export")
            XCTAssertEqual(exported.layoutStyle, style)
            try assertImportedContent(in: reopened, sourceID: sourceID)
        }
    }
    #endif

    private func plainDraft() -> PDFEditableChartDraft {
        PDFEditableChartDraft(title: "Synthetic imported notation", rows: [["C", "G"], ["F", "C"]])
    }

    private func annotatedDraft() -> PDFEditableChartDraft {
        var draft = PDFEditableChartDraft(title: "Synthetic imported notation",
            rows: [["Cadd9 E E", "", "F#m7 B7", "Bbmaj7 Bm(maj7)"], ["G/D", "C"]],
            drawnBarlineRows: [0, 1])
        draft.importedCues = [
            PDFImportedCue(location: location(0, 0), text: "4x", atFraction: 0.75),
            PDFImportedCue(location: location(1, 1), text: "D.S. al Coda")
        ]
        draft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 2), end: location(1, 0))]
        let identifiers = ["2", "9", "15", "31", "40", "99"]
        draft.importedMeasureEvidence = [location(0, 0), location(0, 1), location(0, 2), location(0, 3),
            location(1, 0), location(1, 1)].enumerated().map { index, location in
                PDFImportedMeasureEvidence(location: location, sourceBarIdentifier: identifiers[index],
                    originalDescription: "Synthetic source cell \(index + 1)")
            }
        return draft
    }

    private func assertImportedContent(in chart: Chart, sourceID: UUID,
        file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(chart.sourcePDFLibraryItemID, sourceID, file: file, line: line)
        XCTAssertEqual(chart.systems.map { $0.measures.count }, [4, 2], file: file, line: line)
        XCTAssertEqual(chart.systems.map(\.lineBreakRule), [.automatic, .forced], file: file, line: line)
        XCTAssertEqual(chart.measures.count, 6, file: file, line: line)
        XCTAssertEqual(chart.measures.map { $0.chordEvents.map(\.rawInput) },
            [["Cadd9", "E", "E"], [], ["F#m7", "B7"], ["Bbmaj7", "Bm(maj7)"], ["G/D"], ["C"]],
            file: file, line: line)
        XCTAssertEqual(chart.cueTexts.map(\.text), ["4x", "D.S. al Coda"], file: file, line: line)
        XCTAssertEqual(chart.cueTexts.count, 2, file: file, line: line)
        let firstSystem = try XCTUnwrap(chart.systems.first, file: file, line: line)
        let secondSystem = try XCTUnwrap(chart.systems.dropFirst().first, file: file, line: line)
        let firstCueMeasure = try XCTUnwrap(firstSystem.measures.first, file: file, line: line)
        let secondCueMeasure = try XCTUnwrap(secondSystem.measures.dropFirst().first, file: file, line: line)
        let cueMeasures = [firstCueMeasure, secondCueMeasure]
        for (index, pair) in zip(chart.cueTexts, cueMeasures).enumerated() {
            let (cue, measure) = pair
            XCTAssertEqual(cue.position, .above, file: file, line: line)
            XCTAssertEqual(cue.anchorMeasureID, measure.id, file: file, line: line)
            XCTAssertEqual(cue.rawInput, cue.text, file: file, line: line)
            XCTAssertEqual(cue.beatFraction, index == 0 ? 0.75 : 0, file: file, line: line)
            XCTAssertEqual(measure.cueTextIDs, [cue.id], file: file, line: line)
        }
        let repeatSpan = try XCTUnwrap(chart.roadmapObjects.first, file: file, line: line)
        XCTAssertEqual(chart.roadmapObjects.count, 1, file: file, line: line)
        XCTAssertEqual(repeatSpan.type, .repeatSpan, file: file, line: line)
        let start = try XCTUnwrap(firstSystem.measures.dropFirst(2).first, file: file, line: line)
        let end = try XCTUnwrap(secondSystem.measures.first, file: file, line: line)
        XCTAssertEqual(repeatSpan.startMeasureID, start.id, file: file, line: line)
        XCTAssertEqual(repeatSpan.endMeasureID, end.id, file: file, line: line)
        XCTAssertEqual(repeatSpan.anchorSystemID, firstSystem.id, file: file, line: line)
        for measure in chart.measures {
            let isBoundary = measure.id == repeatSpan.startMeasureID || measure.id == repeatSpan.endMeasureID
            XCTAssertEqual(measure.roadmapObjectIDs, isBoundary ? [repeatSpan.id] : [], file: file, line: line)
        }
    }

    private func location(_ row: Int, _ measure: Int) -> PDFImportedMeasureLocation {
        PDFImportedMeasureLocation(rowIndex: row, measureIndex: measure)
    }

    private func assertUnsupported(_ draft: PDFEditableChartDraft,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()), file: file, line: line) { error in
            guard let draftError = error as? PDFEditableChartDraftError,
                  case .unsupportedStructure = draftError else {
                XCTFail("Expected unsupportedStructure, received \(error)", file: file, line: line)
                return
            }
        }
    }
}
