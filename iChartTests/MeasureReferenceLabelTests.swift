import CoreGraphics
import Foundation
import XCTest
@testable import iChart

final class MeasureReferenceLabelTests: XCTestCase {
    func testSparseDecorativeLabelsNeverRemoveMeasureWritingTargetCueOrFormReferences() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style: style)
            let ids = chart.measures.map(\.id)
            let music = try XCTUnwrap(EditorCueTextEntryRequest.adding(in: chart,
                placement: .init(measureID: ids[2], position: nil, beatFraction: nil),
                position: .above, callerTool: .text))
            let writing = try XCTUnwrap(EditorCueTextEntryRequest.adding(in: chart,
                placement: .init(measureID: ids[1], position: nil, beatFraction: nil),
                position: .below, callerTool: .text))
            for interval in [1, 4, 5, 6, 17, 1000] {
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                let before = chart
                let references = ChartMeasureReferenceLabels(chart: chart)
                XCTAssertEqual(references.title(for: ids[0], legacyNumber: 60), "Measure 1")
                XCTAssertEqual(references.title(for: ids[1], legacyNumber: -8), "Writing target 2")
                XCTAssertEqual(references.title(for: ids[2], legacyNumber: 2_000), "Measure 2")
                XCTAssertEqual(references.rangeText(sourceOffsets: 0...2), "1–2")
                XCTAssertEqual(references.rangeText(sourceOffsets: 1...2), "Writing target 2 – Measure 2")
                XCTAssertEqual(chart.displayedMeasureNumber(for: ids[2]), 2)
                XCTAssertEqual(music.destinationDescription(in: chart), "Above measure 2")
                XCTAssertEqual(writing.destinationDescription(in: chart), "Below writing target 2")
                XCTAssertEqual(FormMarkerPlacementDraft(chart: chart, initialMeasureID: ids[2])
                    .targetDescription(in: chart), "Add Coda to measure 2")
                XCTAssertEqual(FormMarkerPlacementDraft(chart: chart, initialMeasureID: ids[1])
                    .targetDescription(in: chart), "Add Coda to writing target 2")
                XCTAssertEqual(music.placement.measureID, ids[2])
                XCTAssertEqual(writing.placement.measureID, ids[1])
                XCTAssertNil(references.title(for: UUID(), legacyNumber: 1))
                XCTAssertEqual(chart, before)
            }
        }
    }

    func testAllCommittedMeasureReferencesRemainCompleteWhenNoNumberIsPainted() {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Sparse reference coverage", measureCount: 12, layoutStyle: style)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1000))
            let before = chart
            let references = ChartMeasureReferenceLabels(chart: chart)
            let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
            XCTAssertEqual(numbers.count, 12)
            for (offset, measure) in chart.measures.enumerated() {
                XCTAssertEqual(numbers[measure.id], offset + 1)
                XCTAssertEqual(references.title(for: measure.id, legacyNumber: 900 + offset),
                    "Measure \(offset + 1)")
                XCTAssertEqual(references.title(for: measure.id, legacyNumber: -1, capitalized: false),
                    "measure \(offset + 1)")
            }
            XCTAssertEqual(references.rangeText(sourceOffsets: 2...10), "3–11")
            XCTAssertEqual(chart, before)
        }
    }

    func testReferencesBeyondThePaintingLimitKeepTheirLogicalNumbersAndDestinationIDs() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Long reference coverage", measureCount: 1004, layoutStyle: style)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 4))
            let ids = chart.measures.map(\.id)
            let music = try XCTUnwrap(EditorCueTextEntryRequest.adding(in: chart,
                placement: .init(measureID: ids[1003], position: nil, beatFraction: nil),
                position: .above, callerTool: .text))
            let before = chart
            let references = ChartMeasureReferenceLabels(chart: chart)
            XCTAssertEqual(ChartMeasureNumberDisplay.numbers(in: chart).count, 1004)
            for ordinal in [1, 999, 1000, 1001, 1004] {
                XCTAssertEqual(chart.displayedMeasureNumber(for: ids[ordinal - 1]), ordinal)
                XCTAssertEqual(references.title(for: ids[ordinal - 1], legacyNumber: -1), "Measure \(ordinal)")
            }
            XCTAssertEqual(references.rangeText(sourceOffsets: 998...1003), "999–1004")
            XCTAssertEqual(music.destinationDescription(in: chart), "Above measure 1004")
            XCTAssertEqual(music.placement.measureID, ids[1003])
            XCTAssertEqual(FormMarkerPlacementDraft(chart: chart, initialMeasureID: ids[1000])
                .targetDescription(in: chart), "Add Coda to measure 1001")
            XCTAssertEqual(chart, before)
        }
    }

    func testFlagOffRetainsEachCallersHistoricalNumberConvention() throws {
        let chart = try fixture(style: .simpleChordSheet)
        let references = ChartMeasureReferenceLabels(chart: chart)
        let id = chart.measures[2].id
        XCTAssertEqual(references.title(for: id, legacyNumber: 3), "Measure 3")
        XCTAssertEqual(references.title(for: id, legacyNumber: 91, capitalized: false), "measure 91")
        XCTAssertEqual(references.rangeText(sourceOffsets: 0...2), "1–3")
        XCTAssertEqual(references.rangeText(sourceOffsets: 1...1), "2")
        XCTAssertNil(references.title(for: UUID(), legacyNumber: 1))
        XCTAssertNil(references.rangeText(sourceOffsets: 0...3))
    }

    func testFlagOnNumbersActualBarsAndUniquelyNamesUnnumberedWritingTargets() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style: style)
            chart.setShowsMeasureNumbers(true)
            let references = ChartMeasureReferenceLabels(chart: chart)
            XCTAssertEqual(references.title(for: chart.measures[0].id, legacyNumber: 60), "Measure 1")
            XCTAssertEqual(references.title(for: chart.measures[1].id, legacyNumber: -8), "Writing target 2")
            XCTAssertEqual(references.title(for: chart.measures[2].id, legacyNumber: 2_000), "Measure 2")
            XCTAssertEqual(references.rangeText(sourceOffsets: 0...2), "1–2")
            XCTAssertEqual(references.rangeText(sourceOffsets: 1...2), "Writing target 2 – Measure 2")
            XCTAssertEqual(references.rangeText(sourceOffsets: 1...1), "Writing target 2")
            XCTAssertEqual(chart.measures.map(\.index), [60, -8, 2_000])
        }
    }

    func testCueAndFormReferencesFollowDisplayOrdinalsWithoutChangingTheirDestinationIDs() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style: style)
            let musicID = chart.measures[2].id, writingID = chart.measures[1].id
            let music = try XCTUnwrap(EditorCueTextEntryRequest.adding(in: chart,
                placement: .init(measureID: musicID, position: nil, beatFraction: nil),
                position: .above, callerTool: .text))
            let writing = try XCTUnwrap(EditorCueTextEntryRequest.adding(in: chart,
                placement: .init(measureID: writingID, position: nil, beatFraction: nil),
                position: .below, callerTool: .text))
            XCTAssertEqual(music.destinationDescription(in: chart), "Above measure 2000")
            chart.setShowsMeasureNumbers(true)
            let before = chart
            XCTAssertEqual(music.destinationDescription(in: chart), "Above measure 2")
            XCTAssertEqual(writing.destinationDescription(in: chart), "Below writing target 2")
            XCTAssertEqual(FormMarkerPlacementDraft(chart: chart, initialMeasureID: musicID)
                .targetDescription(in: chart), "Add Coda to measure 2")
            XCTAssertEqual(FormMarkerPlacementDraft(chart: chart, initialMeasureID: writingID)
                .targetDescription(in: chart), "Add Coda to writing target 2")
            XCTAssertEqual(music.placement.measureID, musicID)
            XCTAssertEqual(writing.placement.measureID, writingID)
            XCTAssertEqual(chart, before)
        }
    }

    private func fixture(style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Reference labels", layoutStyle: style)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
        for id in [chart.measures[0].id, chart.measures[2].id] {
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C"),
                rawInput: "C", to: id, atFraction: 0.2))
        }
        chart.systems[0].measures[0].index = 60
        chart.systems[1].measures[0].index = -8
        chart.systems[2].measures[0].index = 2_000
        return chart
    }

    #if canImport(UIKit) && canImport(PencilKit)
    func testChordReviewReferenceOverrideDoesNotChangeDraftIndexesOrDefaultLabels() throws {
        let measureID = UUID()
        var state = ChordPreviewState()
        state.draftChords = [ChordInkDraft(input: .init(measureID: measureID, measureIndex: 17,
            targetFraction: 0.2, laneLocation: .init(systemIndex: 4, fraction: 0.2),
            drawingData: Data(), candidateTexts: ["C"], bestCandidateText: "C", confidence: 0.7, strokeCount: 1))]
        let legacy = try XCTUnwrap(ChordInkDraftReviewPolicy.batch(for: state)).confirmations[0]
        XCTAssertEqual(legacy.measureIndex, 17)
        XCTAssertEqual(legacy.displayMeasureNumber, 18)
        XCTAssertEqual(legacy.displayMeasureReference, "Measure 18")
        XCTAssertEqual(legacy.sourceLocation.label, "Row 5")
        let labeled = try XCTUnwrap(ChordInkDraftReviewPolicy.batch(for: state,
            displayReferences: [measureID: "Measure 2"])).confirmations[0]
        XCTAssertEqual(labeled.measureIndex, legacy.measureIndex)
        XCTAssertEqual(labeled.displayMeasureNumber, legacy.displayMeasureNumber)
        XCTAssertEqual(labeled.displayMeasureReference, "Measure 2")
        XCTAssertEqual(labeled.sourceLocation.label, "Row 5 · Measure 2")
        XCTAssertEqual(state.draftChords[0].measureIndex, 17)
        let correction = PendingChordCorrection(chordEventID: UUID(), measureID: measureID, measureIndex: 17,
            currentText: "C", rawInput: nil, candidateTexts: [], enharmonicChoiceTexts: [],
            displayReference: "Writing target 4")
        XCTAssertEqual(correction.displayMeasureNumber, 18)
        XCTAssertEqual(correction.sourceLocation.label, "Writing target 4")
    }

    @MainActor
    func testEndingDragFeedbackUsesDisplayOrdinalsButRetainsSourceCoverage() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style: style)
            let ids = chart.measures.map(\.id)
            let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[0],
                endMeasureID: ids[2], displayText: "1.", endStyle: .closed))
            for interval in [1, 4, 5, 6, 17, 1000] {
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                let before = chart
                let page = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 932, height: 1_100))
                let display = LeadSheetEndingEditOverlay.presentation(for: endingID, chart: chart, pageLayout: page,
                    dragFeedback: .init(action: .resizeTrailing, range: 0...2, sourceSystemIndex: 0))
                XCTAssertEqual(display.rangeCaption, "1–2")
                XCTAssertEqual(display.coverage.map(\.measureIndex), [0, 1, 2])
                if let callout = display.callout { XCTAssertEqual(callout.rangeText, "1–2") }
                XCTAssertEqual(chart, before)
            }
        }
    }
    #endif
}
