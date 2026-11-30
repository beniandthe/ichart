import Foundation
import XCTest
@testable import iChart

final class PaperMeasureAuthoredPositionTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testCompletedMiddleGroupKeepsDrawnBoundariesAfterDoneAndReopen() throws {
        for style in styles {
            var chart = paperChart(style)
            try draw([0.30, 0.50, 0.75], in: &chart)
            let untouched = chart.systems[1]
            let ids = chart.systems[0].measures.filter { $0.authoringState == .committed }.map(\.id)
            XCTAssertTrue(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0.30, 0.50], ends: [0.50, 0.75])
            XCTAssertEqual(chart.systems[0].measures.map(\.id), ids)
            // Done removes the unused open tail and globally renumbers the
            // remaining measures; no other part of the next row may change.
            var renumberedUntouched = untouched
            for index in renumberedUntouched.measures.indices {
                renumberedUntouched.measures[index].index -= 1
            }
            XCTAssertEqual(chart.systems[1], renumberedUntouched)
            XCTAssertEqual(chart.measures.map(\.index), Array(1...chart.measures.count))
            XCTAssertEqual(try reopen(chart), chart)
            XCTAssertFalse(chart.finishPaperWritingRows())
        }
    }

    func testMiddleAndRightSinglePairsKeepTheirAuthoredPositions() throws {
        for style in styles {
            for pair in [[0.30, 0.65], [0.78, 0.98], [0.04, 0.35]] {
                var chart = paperChart(style)
                try draw(pair, in: &chart, kind: .double)
                XCTAssertTrue(chart.finishPaperWritingRows())
                assertPositions(chart, starts: [pair[0]], ends: [pair[1]])
                XCTAssertEqual(chart.systems[0].measures.first?.paperLayout?.leadingBarline, .double)
                XCTAssertEqual(chart.systems[0].measures.last?.barlineAfter, .double)
                XCTAssertEqual(try reopen(chart), chart)
            }
        }
    }

    func testNearStartPrefixStillFitsIncludingOpeningExactlyAtZero() throws {
        for style in styles {
            for start in [0.0, 0.04, 0.10] {
                var chart = paperChart(style)
                try draw([start, 0.40, 0.70], in: &chart)
                XCTAssertTrue(chart.finishPaperWritingRows())
                assertPositions(chart, starts: [0, 0.5], ends: [0.5, 1])
                XCTAssertTrue(chart.systems[0].measures.allSatisfy { $0.paperLayout?.needsSystemFit == false })
                XCTAssertEqual(try reopen(chart), chart)
            }
        }
    }

    func testGroupOutsideBeginningBandIsNotFitted() throws {
        for style in styles {
            var chart = paperChart(style)
            try draw([0.1001, 0.40, 0.70], in: &chart)
            XCTAssertTrue(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0.1001, 0.40], ends: [0.40, 0.70])
        }
    }

    func testPendingPrefixStopsAtFixedMeasureAndLeavesLaterPendingGroupAlone() throws {
        for style in styles {
            var chart = paperChart(style)
            chart.systems[0].measures = [
                measure(chart, start: 0.02, end: 0.12, pending: true),
                measure(chart, start: 0.12, end: 0.30, pending: true),
                measure(chart, start: 0.30, end: 0.60, pending: false),
                measure(chart, start: 0.60, end: 0.75, pending: true),
                measure(chart, start: 0.75, end: 0.90, pending: true)
            ]
            let fixedAndFloating = Array(chart.systems[0].measures.dropFirst(2))
            XCTAssertTrue(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0, 0.15, 0.30, 0.60, 0.75],
                ends: [0.15, 0.30, 0.60, 0.75, 0.90])
            for original in fixedAndFloating {
                let saved = try XCTUnwrap(chart.measure(id: original.id))
                XCTAssertEqual(saved.paperLayout?.startFraction, original.paperLayout?.startFraction)
                XCTAssertEqual(saved.paperLayout?.endFraction, original.paperLayout?.endFraction)
            }
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testRepairedEnclosedGapSeparatesPrefixFromFloatingAuthoredGroup() throws {
        for style in styles {
            var chart = paperChart(style)
            chart.systems[0].measures = [
                measure(chart, start: 0.02, end: 0.12, pending: true),
                measure(chart, start: 0.12, end: 0.30, pending: true),
                measure(chart, start: 0.60, end: 0.75, pending: true),
                measure(chart, start: 0.75, end: 0.90, pending: true)
            ]
            let authoredIDs = chart.systems[0].measures.map(\.id)
            XCTAssertTrue(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0, 0.15, 0.30, 0.60, 0.75],
                ends: [0.15, 0.30, 0.60, 0.75, 0.90])
            XCTAssertEqual(chart.systems[0].measures.filter { authoredIDs.contains($0.id) }.map(\.id), authoredIDs)
            XCTAssertEqual(chart.systems[0].measures.count, 5)
            XCTAssertNotNil(chart.paperMeasureTarget(inRow: 0, at: 0.45))
            XCTAssertEqual(try reopen(chart), chart)
            XCTAssertFalse(chart.finishPaperWritingRows())
        }
    }

    func testNewMiddleGroupCannotRefitPreviouslyPositionedPrefix() throws {
        for style in styles {
            var chart = paperChart(style)
            chart.systems[0].measures = [
                measure(chart, start: 0.04, end: 0.20, pending: false),
                measure(chart, start: 0.20, end: 0.40, pending: false),
                measure(chart, start: 0.40, end: 0.60, pending: true),
                measure(chart, start: 0.60, end: 0.90, pending: true)
            ]
            let positions = chart.systems[0].measures.compactMap(\.paperLayout)
            XCTAssertTrue(chart.finishPaperWritingRows())
            XCTAssertEqual(chart.systems[0].measures.compactMap(\.paperLayout).map(\.startFraction), positions.map(\.startFraction))
            XCTAssertEqual(chart.systems[0].measures.compactMap(\.paperLayout).map(\.endFraction), positions.map(\.endFraction))
        }
    }

    func testSplittingFixedCommittedMeasureDoesNotEnrollItInDoneFitting() throws {
        for style in styles {
            var chart = paperChart(style)
            chart.systems[0].measures = [measure(chart, start: 0.04, end: 0.96, pending: false)]
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.50, kind: .double))
            XCTAssertTrue(chart.systems[0].measures.allSatisfy { $0.paperLayout?.needsSystemFit == false })
            XCTAssertFalse(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0.04, 0.50], ends: [0.50, 0.96])
            XCTAssertEqual(chart.systems[0].measures[0].barlineAfter, .double)
            XCTAssertEqual(chart.systems[0].measures[1].paperLayout?.leadingBarline, .double)
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testClosingPreviouslyFixedOpenMeasurePreservesItsFitIntent() throws {
        for style in styles {
            var chart = paperChart(style)
            var open = measure(chart, start: 0.30, end: 0.70, pending: false)
            open.authoringState = .open
            chart.systems[0].measures = [open]
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.70, kind: .double))
            XCTAssertEqual(chart.systems[0].measures[0].paperLayout?.needsSystemFit, false)
            XCTAssertFalse(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0.30], ends: [0.70])
        }
    }

    func testMiddleChordsAndSourceArchivesSurviveDoneWithoutPositionChanges() throws {
        for style in styles {
            var chart = paperChart(style)
            let firstID = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: 0.30, kind: .double))
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7", to: firstID, atFraction: 0.2,
                sourceInkData: Data("synthetic-Cmaj7-source".utf8),
                sourceCandidateSignature: ["Cmaj7"], sourceRecognitionPipelineVersion: "authored-position-test"))
            let secondID = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: 0.50, kind: .single))
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("G7"),
                rawInput: "G7", to: secondID, atFraction: 0.2,
                sourceInkData: Data("synthetic-G7-source".utf8),
                sourceCandidateSignature: ["G7"], sourceRecognitionPipelineVersion: "authored-position-test"))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.75, kind: .double))
            let events = chart.systems[0].measures.flatMap(\.chordEvents)
            XCTAssertTrue(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0.30, 0.50], ends: [0.50, 0.75])
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [firstID, secondID])
            XCTAssertEqual(chart.systems[0].measures.flatMap(\.chordEvents), events)
            XCTAssertEqual(chart.systems[0].measures[0].paperLayout?.leadingBarline, .double)
            XCTAssertEqual(chart.systems[0].measures[1].barlineAfter, .double)
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testChordFirstSyntheticOpeningRemainsAtSystemStartAndMayFitPrefix() throws {
        for style in styles {
            var chart = paperChart(style)
            let firstID = chart.systems[0].measures[0].id
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C"), rawInput: "C",
                to: firstID, atFraction: 0.30))
            let secondID = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: 0.50, kind: .single))
            XCTAssertEqual(chart.measure(id: firstID)?.paperLayout?.leadingBarline, .single)
            XCTAssertEqual(chart.measure(id: firstID)?.paperLayout?.startFraction, 0)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("G"), rawInput: "G",
                to: secondID, atFraction: 0.15))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.80, kind: .double))
            XCTAssertTrue(chart.finishPaperWritingRows())
            assertPositions(chart, starts: [0, 0.5], ends: [0.5, 1])
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [firstID, secondID])
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    private func paperChart(_ style: ChartLayoutStyle) -> Chart {
        var chart = Chart.blank(title: "Authored paper placement", measureCount: 1, layoutStyle: style)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 2))
        return chart
    }

    private func draw(_ boundaries: [Double], in chart: inout Chart, kind: BarlineType = .single) throws {
        for boundary in boundaries { _ = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: boundary, kind: kind)) }
    }

    private func measure(_ chart: Chart, start: Double, end: Double, pending: Bool) -> Measure {
        var result = chart.systems[0].measures[0]
        result.id = UUID()
        result.authoringState = .committed
        result.barlineAfter = .single
        result.paperLayout = PaperMeasureLayout(rowIndex: 0, startFraction: start,
            endFraction: end, leadingBarline: .single, needsSystemFit: pending)
        return result
    }

    private func assertPositions(_ chart: Chart, starts: [Double], ends: [Double],
                                 file: StaticString = #filePath, line: UInt = #line) {
        let positions = chart.systems[0].measures.compactMap(\.paperLayout)
        XCTAssertEqual(positions.count, starts.count, file: file, line: line)
        XCTAssertEqual(positions.count, ends.count, file: file, line: line)
        for (actual, expected) in zip(positions.map(\.startFraction), starts) {
            XCTAssertEqual(actual, expected, accuracy: 0.000001, file: file, line: line)
        }
        for (actual, expected) in zip(positions.map(\.endFraction), ends) {
            XCTAssertEqual(actual, expected, accuracy: 0.000001, file: file, line: line)
        }
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
    }
}
