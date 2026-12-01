import CoreGraphics
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

final class PaperMeasureOpeningBoundaryTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testChordFirstClosingBoundarySuppliesOpeningWithoutChangingChordOwnership() throws {
        for style in styles {
            var chart = paperChart(style)
            let firstID = chart.systems[0].measures[0].id
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C7"),
                rawInput: "C7", to: firstID, atFraction: 0.12))
            let nextID = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: 0.42, kind: .single))
            let first = try XCTUnwrap(chart.measure(id: firstID))
            XCTAssertEqual(first.authoringState, .committed)
            XCTAssertEqual(first.paperLayout?.leadingBarline, .single, style.rawValue)
            XCTAssertEqual(first.paperLayout?.startFraction, 0)
            XCTAssertEqual(first.paperLayout?.endFraction, 0.42)
            XCTAssertEqual(first.chordEvents.map(\.rawInput), ["C7"])
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("G7"),
                rawInput: "G7", to: nextID, atFraction: 0.45))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.93, kind: .double))
            XCTAssertTrue(chart.finishPaperWritingRows())
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [firstID, nextID])
            XCTAssertEqual(chart.systems[0].measures.map { $0.chordEvents.map(\.rawInput) }, [["C7"], ["G7"]])
            XCTAssertEqual(chart.systems[0].measures[0].paperLayout?.leadingBarline, .single)
            XCTAssertEqual(chart.systems[0].measures[1].barlineAfter, .double)
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testClosingAtExistingRightEdgeSuppliesOpeningWithoutSplitting() throws {
        for style in styles {
            for kind in [BarlineType.single, .double, .final] {
                var chart = paperChart(style)
                let firstID = chart.systems[0].measures[0].id
                XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C"),
                    rawInput: "C", to: firstID, atFraction: 0.15))
                XCTAssertEqual(chart.placePaperBarline(inRow: 0, at: 1, kind: kind), firstID)
                XCTAssertEqual(chart.systems[0].measures.count, 1)
                XCTAssertEqual(chart.systems[0].measures[0].paperLayout?.leadingBarline, .single)
                XCTAssertEqual(chart.systems[0].measures[0].barlineAfter, kind)
                XCTAssertEqual(chart.systems[0].measures[0].authoringState, .committed)
                XCTAssertEqual(try reopen(chart), chart)
            }
        }
    }

    func testClosingOnLaterRowUsesThatRowsOwnStartAndLeavesBlankRowsOpen() throws {
        for style in styles {
            var chart = paperChart(style)
            let untouchedFirstRow = chart.systems[0]
            let rowID = chart.systems[1].measures[0].id
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("F7"),
                rawInput: "F7", to: rowID, atFraction: 0.15))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 1, at: 0.63, kind: .double))
            XCTAssertEqual(chart.systems[0], untouchedFirstRow)
            XCTAssertEqual(chart.measure(id: rowID)?.paperLayout?.leadingBarline, .single)
            XCTAssertEqual(chart.measure(id: rowID)?.paperLayout?.startFraction, 0)
            XCTAssertEqual(chart.measure(id: rowID)?.paperLayout?.endFraction, 0.63)
            XCTAssertEqual(chart.systems[2].measures[0].authoringState, .open)
            XCTAssertNil(chart.systems[2].measures[0].paperLayout?.leadingBarline)
        }
    }

    func testSyntheticOpeningCanBeRetracedAndUpgradedWithoutCreatingAnExtraMeasure() throws {
        for style in styles {
            var chart = paperChart(style)
            let firstID = chart.systems[0].measures[0].id
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C7"),
                rawInput: "C7", to: firstID, atFraction: 0.10))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.58, kind: .single))
            XCTAssertTrue(chart.finishPaperWritingRows())
            let ids = chart.measures.map(\.id)
            let events = chart.measures.flatMap(\.chordEvents)
            let placement = try XCTUnwrap(chart.measure(id: firstID)?.paperLayout)
            XCTAssertEqual(placement.leadingBarline, .single)
            for kind in [BarlineType.single, .double, .single] {
                XCTAssertEqual(chart.placePaperBarline(inRow: 0, at: placement.startFraction, kind: kind), firstID)
                XCTAssertEqual(chart.measures.map(\.id), ids)
                XCTAssertEqual(chart.measures.flatMap(\.chordEvents), events)
                XCTAssertEqual(chart.measure(id: firstID)?.paperLayout?.endFraction, placement.endFraction)
            }
            XCTAssertEqual(chart.measure(id: firstID)?.paperLayout?.leadingBarline, .double)
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testExplicitDoubleOpeningAndIsolatedRightEndGeometryRemainAuthored() throws {
        for style in styles {
            var chart = paperChart(style)
            let id = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: 0.78, kind: .double))
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C7"),
                rawInput: "C7", to: id, atFraction: 0.2))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.98, kind: .double))
            XCTAssertTrue(chart.finishPaperWritingRows())
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [id])
            let placement = try XCTUnwrap(chart.measure(id: id)?.paperLayout)
            XCTAssertEqual(placement.startFraction, 0.78)
            XCTAssertEqual(placement.endFraction, 0.98)
            XCTAssertEqual(placement.leadingBarline, .double)
            XCTAssertEqual(chart.measure(id: id)?.barlineAfter, .double)
            XCTAssertEqual(try reopen(chart), chart)
        }
    }

    func testDecodeRepairsOnlyMissingCommittedOpeningAndIsIdempotent() throws {
        for style in styles {
            var source = paperChart(style)
            let id = source.systems[0].measures[0].id
            XCTAssertTrue(source.appendRecognizedChord(try ChordSymbolParser.parse("C7"),
                rawInput: "C7", to: id, atFraction: 0.2))
            source.systems[0].measures[0].authoringState = .committed
            source.systems[0].measures[0].paperLayout = PaperMeasureLayout(
                rowIndex: 0, startFraction: 0.22, endFraction: 0.72, leadingBarline: nil)
            source.systems[0].measures[0].barlineAfter = .final
            source.updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
            let events = source.measures.flatMap(\.chordEvents)
            let repaired = try reopen(source)
            XCTAssertEqual(repaired.measure(id: id)?.paperLayout?.leadingBarline, .single)
            XCTAssertEqual(repaired.measure(id: id)?.paperLayout?.startFraction, 0.22)
            XCTAssertEqual(repaired.measure(id: id)?.paperLayout?.endFraction, 0.72)
            XCTAssertEqual(repaired.measure(id: id)?.barlineAfter, .final)
            XCTAssertEqual(repaired.measures.map(\.id), source.measures.map(\.id))
            XCTAssertEqual(repaired.measures.flatMap(\.chordEvents), events)
            XCTAssertEqual(repaired.updatedAt, source.updatedAt)
            XCTAssertEqual(repaired.systems[1], source.systems[1])
            XCTAssertEqual(repaired.systems[2], source.systems[2])
            var secondPass = repaired
            XCTAssertFalse(secondPass.repairEnclosedPaperMeasures())
            XCTAssertEqual(secondPass, repaired)
            XCTAssertEqual(try reopen(repaired), repaired)
        }
    }

    func testBlankRowsAndOpenLeadingBoundaryStayOpenThroughFinishAndReopen() throws {
        for style in styles {
            var chart = paperChart(style)
            let blank = chart
            XCTAssertFalse(chart.repairEnclosedPaperMeasures())
            XCTAssertFalse(chart.finishPaperWritingRows())
            XCTAssertEqual(chart, blank)
            XCTAssertEqual(try reopen(chart), blank)
            XCTAssertNotNil(chart.placePaperBarline(inRow: 1, at: 0.76, kind: .double))
            XCTAssertTrue(chart.systems[1].measures.allSatisfy { $0.authoringState == .open })
            XCTAssertEqual(chart.systems[1].measures[0].paperLayout?.leadingBarline, .double)
            XCTAssertNil(chart.systems[0].measures[0].paperLayout?.leadingBarline)
            XCTAssertNil(chart.systems[2].measures[0].paperLayout?.leadingBarline)
        }
    }

    func testOpeningRepairPreservesRepeatObjectsAndSuppressesDuplicatePlainLine() throws {
        for style in styles {
            var chart = paperChart(style)
            let id = chart.systems[0].measures[0].id
            chart.systems[0].measures[0].authoringState = .committed
            chart.systems[0].measures[0].paperLayout?.endFraction = 0.6
            let repeatID = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: id, endMeasureID: id))
            let roadmaps = chart.roadmapObjects
            let reopened = try reopen(chart)
            XCTAssertEqual(reopened.measure(id: id)?.paperLayout?.leadingBarline, .single)
            XCTAssertEqual(reopened.roadmapObjects, roadmaps)
            XCTAssertNotNil(reopened.roadmapObjects.first { $0.id == repeatID })
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: reopened,
                pageSize: CGSize(width: 1000, height: 1400))
            let measure = try XCTUnwrap(layout.systems.first?.measures.first)
            XCTAssertTrue(measure.repeatMarkerLayouts.contains { $0.edge == .leading })
            XCTAssertNil(measure.explicitPaperLeadingBarline(after: nil),
                "The repeat opening supplies its own line rather than receiving a second plain bar")
        }
    }

    #if canImport(UIKit) && canImport(PencilKit)
    func testClosingBeforePendingChordCommitPreservesDraftAndCreatesItsOpening() throws {
        for style in styles {
            var chart = paperChart(style)
            let firstID = chart.systems[0].measures[0].id
            let path = PKStrokePath(controlPoints: [CGPoint(x: 10, y: 10), CGPoint(x: 15, y: 20)].enumerated().map {
                PKStrokePoint(location: $0.element, timeOffset: Double($0.offset) * 0.1,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date(timeIntervalSince1970: 1_800_000_000))
            let pending = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen,
                color: LeadSheetPersistentInkColorPolicy.inkColor), path: path)])
            chart.setPageHandwrittenChordDrawing(pending.dataRepresentation())
            let saved = try XCTUnwrap(chart.pageHandwrittenChordData)
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.45, kind: .single,
                normalizeSingleChords: false, allowsOpeningBoundary: false))
            XCTAssertEqual(chart.measure(id: firstID)?.paperLayout?.leadingBarline, .single)
            XCTAssertEqual(chart.measure(id: firstID)?.authoringState, .committed)
            XCTAssertEqual(chart.pageHandwrittenChordData, saved,
                "Closing a measure must not consume a pending chord owned by another transaction")
            XCTAssertEqual(try reopen(chart), chart)
        }
    }
    #endif

    private func paperChart(_ style: ChartLayoutStyle) -> Chart {
        var chart = Chart.blank(title: "Opening boundary integrity", layoutStyle: style)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
        return chart
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }
}
