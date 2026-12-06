import Foundation
import XCTest
@testable import iChart

/// Preview generation is a pure draft projection. No PDF, repository, account,
/// or device state is required to inspect and correct a synthetic source cell.
final class PDFChartReviewPreviewTests: XCTestCase {
    func testUnresolvedCellsStaySeparateIssuesWithoutInventedOrPartialChordsInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = fixture()
            draft.layoutStyle = style
            let original = draft
            let sourceID = UUID()
            let preview = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)

            XCTAssertEqual(preview.chart.layoutStyle, style)
            XCTAssertEqual(preview.chart.sourcePDFLibraryItemID, sourceID)
            XCTAssertEqual(preview.chart.systems.map { $0.measures.count }, [3, 2])
            XCTAssertEqual(preview.chart.measures.map { $0.chordEvents.map(\.rawInput) },
                [[], ["C#maj7"], [], ["Em7", "A7"], ["G/B"]])
            XCTAssertEqual(preview.issues.map(\.location), [location(0, 0), location(0, 2)])
            XCTAssertEqual(preview.issues.map(\.sourceText), ["Cmaj7 Bm?", ""])
            XCTAssertEqual(preview.issues.map(\.sourcePageNumber), [2, 2])
            for issue in preview.issues {
                XCTAssertEqual(issue.message, draft.reviewIssue(forMeasure: issue.sourceText,
                    rowIndex: issue.rowIndex))
                let measure = try XCTUnwrap(preview.measure(at: issue.location))
                XCTAssertEqual(measure.issue, issue.message)
                XCTAssertEqual(measure.sourceText, issue.sourceText)
                XCTAssertEqual(preview.chart.measure(id: measure.id)?.chordEvents, [])
            }
            XCTAssertEqual(preview.measure(at: location(0, 0))?.previewText, "Cmaj7 Bm?")
            XCTAssertEqual(preview.measure(at: location(0, 1))?.sourceText, "C#maj7")
            XCTAssertNil(preview.measure(at: location(0, 1))?.issue)
            XCTAssertEqual(preview.measures.map(\.number), [1, 2, 3, 4, 5])
            XCTAssertEqual(preview.measures.map(\.sourcePageNumber), [2, 2, 2, 3, 3])
            XCTAssertEqual(preview.measureIDsByLocation.count, 5)
            XCTAssertEqual(preview.measuresByID.count, 5)

            let ordinaryRowChord = try XCTUnwrap(preview.chart.measures[1].chordEvents.first)
            XCTAssertEqual(ordinaryRowChord.spellingIntent, .automatic,
                "Allowing a preview-only blank must not change valid text-grid spelling intent")
            XCTAssertNil(ordinaryRowChord.spellingOverrideSource)
            XCTAssertNil(ordinaryRowChord.spellingOverrideKey)
            XCTAssertEqual(preview.chart.measures[3].chordEvents.first?.spellingIntent, .explicit)
            try assertAnnotationOwnership(preview)
            assertUnchanged(draft, original)
            XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: sourceID),
                "A renderable preview cannot authorize saving the unresolved original draft")
        }
    }

    func testCorrectedCellsRebuildWithStableMeasureAndNeighborIdentities() throws {
        var draft = fixture()
        let sourceID = UUID()
        let unresolved = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
        let neighborID = try XCTUnwrap(unresolved.measureIDsByLocation[location(0, 1)])
        let neighborChordIDs = try XCTUnwrap(unresolved.chart.measure(id: neighborID)).chordEvents.map(\.id)

        draft.rows[0][0] = "Cmaj7 Bm(maj7)"
        draft.rows[0][2] = "D7"
        let corrected = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)

        XCTAssertTrue(corrected.issues.isEmpty)
        XCTAssertEqual(corrected.measureIDsByLocation, unresolved.measureIDsByLocation)
        XCTAssertEqual(corrected.chart.id, unresolved.chart.id)
        XCTAssertEqual(corrected.chart.systems.map(\.id), unresolved.chart.systems.map(\.id))
        XCTAssertEqual(corrected.chart.measure(id: neighborID)?.chordEvents.map(\.id), neighborChordIDs)
        XCTAssertEqual(corrected.chart.cueTexts.map(\.id), unresolved.chart.cueTexts.map(\.id))
        XCTAssertEqual(corrected.chart.roadmapObjects.map(\.id), unresolved.chart.roadmapObjects.map(\.id))
        XCTAssertEqual(corrected.chart.measures.map { $0.chordEvents.map(\.rawInput) },
            [["Cmaj7", "Bm(maj7)"], ["C#maj7"], ["D7"], ["Em7", "A7"], ["G/B"]])
        XCTAssertEqual(unresolved.issues.count, 2, "An earlier preview remains its own immutable snapshot")
        XCTAssertNoThrow(try draft.makeChart(sourcePDFLibraryItemID: sourceID))
        try assertAnnotationOwnership(corrected)
    }

    func testPreviewIdentitiesAreDeterministicAcrossStyleAndTitleChangesAndDistinctSources() throws {
        var draft = fixture()
        let sourceID = UUID()
        let first = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
        let same = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
        XCTAssertEqual(first.chart, same.chart,
            "A repeated projection cannot invalidate engraving with regenerated IDs or clock timestamps")

        draft.title = "A changed review title"
        draft.layoutStyle = .rhythmSectionSheet
        let rhythm = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
        XCTAssertEqual(first.measureIDsByLocation, rhythm.measureIDsByLocation)
        XCTAssertEqual(first.chart.id, rhythm.chart.id)
        XCTAssertEqual(first.chart.measures.flatMap(\.chordEvents).map(\.id),
            rhythm.chart.measures.flatMap(\.chordEvents).map(\.id))
        XCTAssertEqual(first.chart.cueTexts.map(\.id), rhythm.chart.cueTexts.map(\.id))
        XCTAssertEqual(first.chart.roadmapObjects.map(\.id), rhythm.chart.roadmapObjects.map(\.id))
        XCTAssertEqual(rhythm.chart.layoutStyle, .rhythmSectionSheet)
        XCTAssertEqual(rhythm.chart.defaultClef, .bass)
        XCTAssertEqual(rhythm.chart.title, draft.title)
        XCTAssertEqual(first.issues, rhythm.issues)
        try assertAnnotationOwnership(rhythm)

        let other = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: UUID())
        XCTAssertNotEqual(other.chart.id, rhythm.chart.id)
        XCTAssertTrue(Set(other.measures.map(\.id)).isDisjoint(with: rhythm.measures.map(\.id)))
    }

    func testBlankTitleUsesOnlyAPreviewFallbackAndDoesNotMakeTheOriginalSavable() throws {
        let draft = PDFEditableChartDraft(title: " \n ", rows: [["C"]])
        let preview = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: UUID())

        XCTAssertFalse(preview.chart.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertEqual(preview.chart.measures.first?.chordEvents.map(\.rawInput), ["C"])
        XCTAssertTrue(preview.issues.isEmpty)
        XCTAssertEqual(draft.title, " \n ")
        XCTAssertThrowsError(try draft.makeChart(sourcePDFLibraryItemID: UUID()))
    }

    func testBlankAllowanceKeepsAllValidOrdinaryRowMeasureDefaultsAndRepeatIdentity() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var draft = fixture()
            draft.layoutStyle = style
            draft.importedRepeatRanges.append(try XCTUnwrap(draft.importedRepeatRanges.first))
            let sourceID = UUID()
            let preview = try PDFChartReviewPreview.make(from: draft, sourcePDFLibraryItemID: sourceID)
            var corrected = draft
            corrected.rows[0][0] = "C"
            corrected.rows[0][2] = "D7"
            let baseline = try corrected.makeChart(sourcePDFLibraryItemID: sourceID)
            let actualNeighbor = preview.chart.measures[1]
            var expectedNeighbor = baseline.measures[1]
            expectedNeighbor.id = actualNeighbor.id
            for index in expectedNeighbor.chordEvents.indices {
                expectedNeighbor.chordEvents[index].id = actualNeighbor.chordEvents[index].id
            }
            XCTAssertEqual(actualNeighbor, expectedNeighbor,
                "Preview-only blank admission must preserve every valid neighbor default except transient IDs")
            XCTAssertEqual(preview.chart.roadmapObjects.count, baseline.roadmapObjects.count)
            XCTAssertEqual(Set(preview.chart.roadmapObjects.map(\.id)).count,
                preview.chart.roadmapObjects.count)
            try assertAnnotationOwnership(preview)
        }
    }

    func testPreviewDoesNotDropMalformedAnnotationReferencesOrUnsupportedStructure() {
        var badCue = fixture()
        badCue.importedCues.append(PDFImportedCue(location: location(Int.max, 0), text: "Invalid owner"))
        XCTAssertThrowsError(try PDFChartReviewPreview.make(from: badCue, sourcePDFLibraryItemID: UUID()))

        var badRepeat = fixture()
        badRepeat.importedRepeatRanges.append(PDFImportedRepeatRange(start: location(0, 0), end: location(9, 9)))
        XCTAssertThrowsError(try PDFChartReviewPreview.make(from: badRepeat, sourcePDFLibraryItemID: UUID()))

        let empty = PDFEditableChartDraft(title: "Empty", rows: [])
        XCTAssertThrowsError(try PDFChartReviewPreview.make(from: empty, sourcePDFLibraryItemID: UUID()))
        var unsupported = fixture()
        unsupported.layoutStyle = .leadSheet
        XCTAssertThrowsError(try PDFChartReviewPreview.make(from: unsupported, sourcePDFLibraryItemID: UUID()))
    }

    private func fixture() -> PDFEditableChartDraft {
        var draft = PDFEditableChartDraft(title: "Synthetic preview", rows: [["Cmaj7 Bm?", "C#maj7", ""],
            ["Em7 A7", "G/B"]], pdfPageNumbers: [2, 3], drawnBarlineRows: [1])
        draft.importedCues = [PDFImportedCue(location: location(0, 0), text: "Intro"),
            PDFImportedCue(location: location(1, 1), text: "4x", atFraction: 1)]
        draft.importedRepeatRanges = [PDFImportedRepeatRange(start: location(0, 0), end: location(1, 1))]
        draft.importedMeasureEvidence = [PDFImportedMeasureEvidence(location: location(0, 0),
            sourceBarIdentifier: "17", originalDescription: "Synthetic unresolved source cell")]
        return draft
    }

    private func assertAnnotationOwnership(_ preview: PDFChartReviewPreview,
        file: StaticString = #filePath, line: UInt = #line) throws {
        for cell in preview.measures {
            XCTAssertEqual(preview.location(forMeasureID: cell.id), cell.location, file: file, line: line)
            XCTAssertEqual(preview.measuresByID[cell.id], cell, file: file, line: line)
        }
        let firstID = try XCTUnwrap(preview.measureIDsByLocation[location(0, 0)], file: file, line: line)
        let lastID = try XCTUnwrap(preview.measureIDsByLocation[location(1, 1)], file: file, line: line)
        XCTAssertEqual(preview.chart.cueTexts.map(\.anchorMeasureID), [firstID, lastID], file: file, line: line)
        XCTAssertEqual(preview.chart.cueTexts.map(\.text), ["Intro", "4x"], file: file, line: line)
        XCTAssertEqual(preview.chart.cueTexts.map(\.beatFraction), [0, 0.875], file: file, line: line)
        XCTAssertEqual(preview.measure(at: location(0, 0))?.cueTexts, ["Intro"], file: file, line: line)
        XCTAssertEqual(preview.measure(at: location(1, 1))?.cueText, "4x", file: file, line: line)
        let repeatSpan = try XCTUnwrap(preview.chart.roadmapObjects.first, file: file, line: line)
        XCTAssertEqual(repeatSpan.startMeasureID, firstID, file: file, line: line)
        XCTAssertEqual(repeatSpan.endMeasureID, lastID, file: file, line: line)
        XCTAssertEqual(repeatSpan.anchorSystemID, preview.chart.systems.first?.id, file: file, line: line)
        for measure in preview.chart.measures {
            let cueIDs = preview.chart.cueTexts.filter { $0.anchorMeasureID == measure.id }.map(\.id)
            XCTAssertEqual(measure.cueTextIDs, cueIDs, file: file, line: line)
            XCTAssertEqual(measure.roadmapObjectIDs, [firstID, lastID].contains(measure.id) ? [repeatSpan.id] : [],
                file: file, line: line)
        }
        let ids = [preview.chart.id] + preview.chart.systems.map(\.id) + preview.chart.measures.map(\.id)
            + preview.chart.measures.flatMap(\.chordEvents).map(\.id)
            + preview.chart.cueTexts.map(\.id) + preview.chart.roadmapObjects.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, file: file, line: line)
    }

    private func assertUnchanged(_ actual: PDFEditableChartDraft, _ original: PDFEditableChartDraft,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.title, original.title, file: file, line: line)
        XCTAssertEqual(actual.rows, original.rows, file: file, line: line)
        XCTAssertEqual(actual.layoutStyle, original.layoutStyle, file: file, line: line)
        XCTAssertEqual(actual.staffPageNumbers, original.staffPageNumbers, file: file, line: line)
        XCTAssertEqual(actual.pdfPageNumbers, original.pdfPageNumbers, file: file, line: line)
        XCTAssertEqual(actual.drawnBarlineRows, original.drawnBarlineRows, file: file, line: line)
        XCTAssertEqual(actual.importedCues, original.importedCues, file: file, line: line)
        XCTAssertEqual(actual.importedRepeatRanges, original.importedRepeatRanges, file: file, line: line)
        XCTAssertEqual(actual.importedMeasureEvidence, original.importedMeasureEvidence, file: file, line: line)
    }

    private func location(_ row: Int, _ measure: Int) -> PDFImportedMeasureLocation {
        PDFImportedMeasureLocation(rowIndex: row, measureIndex: measure)
    }
}
