import CoreGraphics
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

final class PaperMeasureDeletionResizeIntegrityTests: XCTestCase {
    func testMiddleDeletionClosesItsIntervalBeforeResizeOrReopen() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0.1...0.35, 0.35...0.65, 0.65...0.9]])
            let original = chart
            let ids = chart.measures.map(\.id)
            let repeatID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: ids[0], endMeasureID: ids[2]))

            XCTAssertTrue(chart.deleteMeasure(id: ids[1]))

            XCTAssertEqual(chart.measures.map(\.id), [ids[0], ids[2]])
            XCTAssertNil(chart.measure(id: ids[1]))
            try assertAdjoining(chart.systems[0].measures)
            XCTAssertEqual(chart.systems[0].measures.first?.paperLayout?.startFraction, 0.1)
            XCTAssertEqual(chart.systems[0].measures.last?.paperLayout?.endFraction, 0.9)
            XCTAssertEqual(chart.roadmapObject(id: repeatID)?.startMeasureID, ids[0])
            XCTAssertEqual(chart.roadmapObject(id: repeatID)?.endMeasureID, ids[2])
            for id in [ids[0], ids[2]] {
                XCTAssertEqual(chart.measure(id: id)?.chordEvents, original.measure(id: id)?.chordEvents)
            }
            XCTAssertFalse(chart.repairEnclosedPaperMeasures(), "Deletion must not leave a gap which repairs into a new measure")
            let first = try XCTUnwrap(chart.measure(id: ids[0])?.paperLayout)
            XCTAssertTrue(chart.resizePaperMeasure(ids[0], startFraction: first.startFraction, endFraction: first.endFraction))
            XCTAssertEqual(chart.measures.map(\.id), [ids[0], ids[2]], "A no-op neighboring resize must not resurrect a deleted interval")
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testDeletionKeepsOtherRowsAndFloatingOuterMargins() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0.1...0.3, 0.3...0.5, 0.5...0.7], [0.78...0.98]])
            chart.systems[1].startsNewPage = true
            let untouched = chart.systems[1]
            let ids = chart.systems[0].measures.map(\.id)

            XCTAssertTrue(chart.deleteMeasure(id: ids[1]))

            try assertAdjoining(chart.systems[0].measures)
            XCTAssertEqual(chart.systems[0].measures.first?.paperLayout?.startFraction, 0.1)
            XCTAssertEqual(chart.systems[0].measures.last?.paperLayout?.endFraction, 0.7)
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.05))
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.8))
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [ids[0], ids[2]])
            var renumberedUntouched = untouched
            for index in renumberedUntouched.measures.indices {
                renumberedUntouched.measures[index].index -= 1
            }
            XCTAssertEqual(chart.systems[1], renumberedUntouched)
            XCTAssertEqual(chart.measures.map(\.index), Array(1...chart.measures.count))
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testPaperFirstDoubleMeasureDeletesInsteadOfOnlyResettingItsBarline() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0...0.4, 0.4...1]])
            let ids = chart.measures.map(\.id)
            chart.systems[0].measures[0].barlineAfter = .double
            chart.systems[0].measures[1].paperLayout?.leadingBarline = .double

            XCTAssertFalse(chart.deletingMeasureResetsBarline(id: ids[0]))
            XCTAssertTrue(chart.deleteMeasure(id: ids[0]))

            XCTAssertEqual(chart.measures.map(\.id), [ids[1]])
            XCTAssertNil(chart.measure(id: ids[0]))
            XCTAssertEqual(chart.measures[0].paperLayout?.startFraction, 0)
            XCTAssertEqual(chart.measures[0].paperLayout?.endFraction, 1)
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testDeletingTheFinalPaperMeasureReturnsOneBlankWritableRow() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0.78...0.98]])
            let originalID = chart.measures[0].id

            XCTAssertTrue(chart.canDeleteMeasure(id: originalID))
            XCTAssertTrue(chart.deleteMeasure(id: originalID))

            XCTAssertNil(chart.measure(id: originalID))
            XCTAssertEqual(chart.systems.count, 1)
            let blank = try XCTUnwrap(chart.systems[0].measures.first)
            XCTAssertEqual(chart.systems[0].measures.count, 1)
            XCTAssertEqual(blank.authoringState, .open)
            XCTAssertTrue(blank.chordEvents.isEmpty)
            XCTAssertNil(blank.paperLayout?.leadingBarline)
            XCTAssertEqual(blank.paperLayout?.startFraction, 0)
            XCTAssertEqual(blank.paperLayout?.endFraction, 1)
            XCTAssertFalse(chart.repairEnclosedPaperMeasures())
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testDeletingWholePaperRangeReturnsBlankWithoutChangingLegacyDeleteGate() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0.1...0.5, 0.5...0.9]])
            let ids = chart.measures.map(\.id)
            XCTAssertTrue(chart.canDeleteMeasures(from: ids[0], through: ids[1]))
            XCTAssertTrue(chart.deleteMeasures(from: ids[0], through: ids[1]))
            XCTAssertTrue(Set(ids).isDisjoint(with: chart.measures.map(\.id)))
            XCTAssertEqual(chart.measures.count, 1)
            XCTAssertEqual(chart.measures.first?.authoringState, .open)
            XCTAssertNil(chart.measures.first?.paperLayout?.leadingBarline)
            XCTAssertEqual(try reopened(chart), chart)

            let legacy = Chart.blank(title: "Legacy delete gate", measureCount: 2, layoutStyle: style)
            XCTAssertFalse(legacy.canDeleteMeasures(from: legacy.measures[0].id, through: legacy.measures[1].id))
        }
    }

    func testSharedEdgeResizeChangesTheNeighborsNotTheMeasureCount() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0...1.0 / 3, 1.0 / 3...2.0 / 3, 2.0 / 3...1]])
            let ids = chart.measures.map(\.id)
            let originalEvents = Dictionary(uniqueKeysWithValues: chart.measures.map { ($0.id, $0.chordEvents) })
            XCTAssertNotNil(chart.addEndingSpan(.ending1, startMeasureID: ids[0], endMeasureID: ids[1]))
            let markers = chart.roadmapObjects

            XCTAssertTrue(chart.resizePaperMeasure(ids[1], startFraction: 0.42, endFraction: 0.58))

            XCTAssertEqual(chart.measures.map(\.id), ids)
            XCTAssertEqual(chart.measure(id: ids[0])?.paperLayout?.endFraction, 0.42)
            XCTAssertEqual(chart.measure(id: ids[1])?.paperLayout?.startFraction, 0.42)
            XCTAssertEqual(chart.measure(id: ids[1])?.paperLayout?.endFraction, 0.58)
            XCTAssertEqual(chart.measure(id: ids[2])?.paperLayout?.startFraction, 0.58)
            try assertAdjoining(chart.systems[0].measures)
            XCTAssertEqual(chart.roadmapObjects, markers)
            for id in ids { XCTAssertEqual(chart.measure(id: id)?.chordEvents, originalEvents[id]) }
            XCTAssertFalse(chart.repairEnclosedPaperMeasures())
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testCollapsingDeletedIntervalKeepsOneConsistentDoubleBoundary() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0...0.3, 0.3...0.6, 0.6...1]])
            let ids = chart.measures.map(\.id)
            chart.systems[0].measures[1].barlineAfter = .double
            chart.systems[0].measures[2].paperLayout?.leadingBarline = .double
            chart.systems[0].measures[2].barlineAfter = .final

            XCTAssertTrue(chart.deleteMeasure(id: ids[1]))

            XCTAssertEqual(chart.measures.map(\.id), [ids[0], ids[2]])
            try assertAdjoining(chart.systems[0].measures)
            XCTAssertEqual(chart.measure(id: ids[0])?.barlineAfter, .double)
            XCTAssertEqual(chart.measure(id: ids[2])?.paperLayout?.leadingBarline, .double)
            XCTAssertEqual(chart.measure(id: ids[2])?.barlineAfter, .final)
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testDeletingTheLastWrittenMeasureClearsOnlyItsInheritedOpenTail() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Inherited tail", measureCount: 1, layoutStyle: style)
            XCTAssertTrue(chart.initializePaperWritingRows(count: 1))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0, kind: .double))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.4, kind: .single))
            let writtenID = chart.systems[0].measures[0].id
            let tailID = chart.systems[0].measures[1].id
            #if canImport(UIKit) && canImport(PencilKit)
            let anchor = try XCTUnwrap(PersistentInkMeasureAnchor(measureID: tailID,
                frame: CGRect(x: 100, y: 0, width: 400, height: 100)))
            let space = PersistentInkCoordinateSpace(width: 900, height: 1400, measureAnchors: [anchor])
            chart.setPageHandwrittenChordDrawing(sampleInk(seed: 91), coordinateSpace: space)
            #endif
            let draft = chart.pageHandwrittenChordData
            let draftSpace = chart.pageHandwrittenChordCoordinateSpace

            XCTAssertTrue(chart.deleteMeasure(id: writtenID))

            XCTAssertEqual(chart.systems[0].measures.map(\.id), [tailID])
            let tail = try XCTUnwrap(chart.measure(id: tailID))
            XCTAssertEqual(tail.authoringState, .open)
            XCTAssertNil(tail.paperLayout?.leadingBarline)
            XCTAssertEqual(tail.paperLayout?.startFraction, 0)
            XCTAssertEqual(tail.paperLayout?.endFraction, 1)
            XCTAssertEqual(chart.pageHandwrittenChordData, draft)
            XCTAssertEqual(chart.pageHandwrittenChordCoordinateSpace, draftSpace)
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testDeletingAPriorGroupKeepsAnIndependentOpeningBoundary() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try fixture(style, rows: [[0.1...0.3, 0.7...1]])
            let firstID = chart.systems[0].measures[0].id
            chart.systems[0].measures[1].authoringState = .open
            chart.systems[0].measures[1].chordEvents = []
            chart.systems[0].measures[1].paperLayout?.leadingBarline = .double
            let opening = chart.systems[0].measures[1]

            XCTAssertTrue(chart.deleteMeasure(id: firstID))

            var renumberedOpening = opening
            renumberedOpening.index = 1
            XCTAssertEqual(chart.systems[0].measures, [renumberedOpening])
            XCTAssertEqual(chart.measures.map(\.index), Array(1...chart.measures.count))
            XCTAssertEqual(try reopened(chart), chart)
        }
    }

    func testBlankWritingTargetsCannotBeDeletedSinglyOrAsARange() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Blank row delete", measureCount: 1, layoutStyle: style)
            XCTAssertTrue(chart.initializePaperWritingRows(count: 2))
            let ids = chart.measures.map(\.id)
            let blank = chart

            XCTAssertFalse(chart.canDeleteMeasure(id: ids[0]))
            XCTAssertFalse(chart.deleteMeasure(id: ids[0]))
            XCTAssertFalse(chart.canDeleteMeasures(from: ids[0], through: ids[1]))
            XCTAssertFalse(chart.deleteMeasures(from: ids[0], through: ids[1]))
            XCTAssertEqual(chart, blank)

            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.2, kind: .double))
            XCTAssertTrue(chart.canDeleteMeasure(id: ids[0]), "A deliberate opening boundary is real content")
            XCTAssertFalse(chart.canDeleteMeasure(id: ids[1]), "A different authored row must not enable deletion on a blank target")
            XCTAssertFalse(chart.canDeleteMeasures(from: ids[1], through: ids[1]))
        }
    }

    private func fixture(_ style: ChartLayoutStyle, rows: [[ClosedRange<Double>]]) throws -> Chart {
        var chart = Chart.blank(title: "Paper topology", measureCount: rows.reduce(0) { $0 + $1.count }, layoutStyle: style)
        let ids = chart.measures.map(\.id)
        var offset = 0
        let positions = rows.map { ranges -> [UUID: ClosedRange<Double>] in
            defer { offset += ranges.count }
            return Dictionary(uniqueKeysWithValues: ranges.enumerated().map { (ids[offset + $0.offset], $0.element) })
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(positions))
        for row in chart.systems.indices {
            for column in chart.systems[row].measures.indices {
                chart.systems[row].measures[column].barlineAfter = .single
                let text = column.isMultiple(of: 2) ? "C7" : "G7"
                let suggestion = chart.systems[row].measures[column].suggestedChordInsertion(defaultMeter: chart.defaultMeter)
                chart.systems[row].measures[column].appendChordEvent(symbol: try ChordSymbolParser.parse(text),
                    rawInput: text, suggestion: suggestion, sourceInkData: sampleInk(seed: row * 10 + column),
                    sourceCandidateSignature: ["topology-fixture-\(row)-\(column)"],
                    sourceRecognitionPipelineVersion: "local-topology-fixture")
            }
        }
        return chart
    }

    private func sampleInk(seed: Int) -> Data? {
        #if canImport(UIKit) && canImport(PencilKit)
        let points = [CGPoint(x: CGFloat(10 + seed), y: 20), CGPoint(x: CGFloat(20 + seed), y: 30)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(seed)))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path,
            transform: .identity, mask: nil, randomSeed: UInt32(seed + 81))]).dataRepresentation()
        #else
        return nil
        #endif
    }

    private func assertAdjoining(_ measures: [Measure], file: StaticString = #filePath, line: UInt = #line) throws {
        for pair in zip(measures, measures.dropFirst()) {
            XCTAssertEqual(try XCTUnwrap(pair.0.paperLayout?.endFraction, file: file, line: line),
                try XCTUnwrap(pair.1.paperLayout?.startFraction, file: file, line: line),
                accuracy: 0.0001, file: file, line: line)
        }
    }

    private func reopened(_ chart: Chart) throws -> Chart {
        try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
    }
}
