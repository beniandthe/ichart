import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

/// Synthetic authored paper measures; these tests cover model identity and
/// persistence, not recognition accuracy or physical Pencil gestures.
final class PaperMeasureMovementIntegrityTests: XCTestCase {
    func testBackwardNoncollidingMovePreservesExactlyTheAuthoredMeasuresInBothStyles() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try authoredPair(style)
            let source = chart
            let movingID = try XCTUnwrap(chart.systems[0].measures.first?.id)
            let frozen = try XCTUnwrap(chart.paperMeasureMovePositions(for: movingID))
            let proposal = try XCTUnwrap(PaperMeasureMoveProposal.positions(moving: movingID,
                toStartFraction: 0.1, among: frozen))

            XCTAssertTrue(chart.movePaperMeasure(movingID, toStartFraction: 0.1), "\(style)")

            try assertIdentityAndContent(chart, preserving: source)
            XCTAssertEqual(chart.systems[0].measures.count, 2,
                "Moving an existing measure must not author a third measure: \(style)")
            XCTAssertEqual(Set(chart.systems[0].measures.map(\.id)), Set(frozen.keys))
            for (id, position) in proposal {
                XCTAssertEqual(chart.measure(id: id)?.paperLayout, position,
                    "Committed geometry must match the frozen move preview: \(style)")
            }
            let moved = try XCTUnwrap(chart.measure(id: movingID)?.paperLayout)
            XCTAssertEqual(moved.startFraction, 0.1, accuracy: 0.00000001)
            XCTAssertEqual(moved.endFraction, 0.3, accuracy: 0.00000001)
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.35),
                "The space vacated by a move is blank paper, not a newly authored measure")
            try assertStableReopen(chart, preserving: source)
        }
    }

    func testRepeatedBackwardAndForwardMovesKeepTheirGapsThroughDoneAndReopen() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try authoredPair(style)
            let source = chart
            let movingID = try XCTUnwrap(chart.systems[0].measures.first?.id)
            for start in [0.1, 0.1, 0.18, 0.08, 0.2, 0.1, 0.2, 0.1] {
                let positions = try XCTUnwrap(chart.paperMeasureMovePositions(for: movingID))
                let proposal = try XCTUnwrap(PaperMeasureMoveProposal.positions(moving: movingID,
                    toStartFraction: start, among: positions))
                XCTAssertTrue(chart.movePaperMeasure(movingID, toStartFraction: start), "\(style), \(start)")
                try assertIdentityAndContent(chart, preserving: source)
                try assertPositions(chart, equalTo: proposal)
                let moved = try XCTUnwrap(chart.measure(id: movingID)?.paperLayout)
                if moved.endFraction < 0.4 - 0.0001 {
                    XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: (moved.endFraction + 0.4) / 2))
                }
                let beforeDone = chart
                XCTAssertFalse(chart.finishPaperWritingRows(), "Done must not author a moved gap")
                XCTAssertEqual(chart, beforeDone)
                try assertStableReopen(chart, preserving: source)
                chart = try reopen(chart)
            }
        }
    }

    func testResizingAfterBackwardMovePreservesBlankGapIdentityAndSourceArchives() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try authoredPair(style)
            let source = chart
            let ids = chart.systems[0].measures.map(\.id)
            XCTAssertTrue(chart.movePaperMeasure(ids[0], toStartFraction: 0.1))
            for (id, start, end) in [(ids[0], 0.12, 0.28), (ids[1], 0.45, 0.65),
                                     (ids[0], 0.12, 0.28), (ids[0], 0.08, 0.32)] {
                let positions = try XCTUnwrap(chart.paperMeasureMovePositions(for: id))
                let proposal = try XCTUnwrap(PaperMeasureResizeProposal.positions(resizing: id,
                    startFraction: start, endFraction: end, among: positions))

                XCTAssertTrue(chart.resizePaperMeasure(id, startFraction: start, endFraction: end))

                try assertIdentityAndContent(chart, preserving: source)
                try assertPositions(chart, equalTo: proposal)
                let left = try XCTUnwrap(chart.measure(id: ids[0])?.paperLayout)
                let right = try XCTUnwrap(chart.measure(id: ids[1])?.paperLayout)
                XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: (left.endFraction + right.startFraction) / 2))
                let beforeDone = chart
                XCTAssertFalse(chart.finishPaperWritingRows())
                XCTAssertEqual(chart, beforeDone)
                try assertStableReopen(chart, preserving: source)
                chart = try reopen(chart)
            }
        }
    }

    func testWritingChordIntoMovedGapAuthorsExactlyOneMeasureAndKeepsExistingContent() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try authoredPair(style)
            let firstID = try XCTUnwrap(chart.systems[0].measures.first?.id)
            XCTAssertTrue(chart.movePaperMeasure(firstID, toStartFraction: 0.1))
            let source = chart
            let oldIDs = Set(source.measures.map(\.id))
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.35))

            let target = try XCTUnwrap(chart.ensurePaperChordTarget(inRow: 0, at: 0.35))
            XCTAssertFalse(oldIDs.contains(target.measureID))
            let eventID = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("F/A"),
                rawInput: "F/A", to: target.measureID, atFraction: target.fraction,
                sourceInkData: syntheticInk(40), sourceCandidateSignature: ["F/A"],
                sourceRecognitionPipelineVersion: "synthetic-fix070-gap-writing"))
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.4, kind: .single,
                normalizeSingleChords: false))
            _ = chart.finishPaperWritingRows()

            assertIDs(chart, equalTo: oldIDs.union([target.measureID]))
            XCTAssertEqual(chart.systems[0].measures.count, 3)
            let authored = try XCTUnwrap(chart.measure(id: target.measureID))
            XCTAssertEqual(authored.authoringState, .committed)
            XCTAssertEqual(authored.paperLayout?.startFraction ?? -1, 0.3, accuracy: 0.00000001)
            XCTAssertEqual(authored.paperLayout?.endFraction ?? -1, 0.4, accuracy: 0.00000001)
            XCTAssertEqual(authored.chordEvents.map(\.id), [eventID])
            XCTAssertNotNil(authored.chordEvents.first?.sourceInkData)
            try assertRetainedMeasureContent(chart, preserving: source)
            XCTAssertEqual(chart.roadmapObjects, source.roadmapObjects)
            XCTAssertEqual(chart.pageHandwrittenNotationData, source.pageHandwrittenNotationData)
            let final = chart
            XCTAssertEqual(chart.ensurePaperChordTarget(inRow: 0, at: 0.35)?.measureID, target.measureID)
            XCTAssertFalse(chart.finishPaperWritingRows())
            XCTAssertEqual(chart, final)
            try assertStableReopen(chart, preserving: final)
        }
    }

    func testExplicitBoundaryRedrawCanEncloseMovedGapExactlyOnce() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try authoredPair(style)
            let firstID = try XCTUnwrap(chart.systems[0].measures.first?.id)
            XCTAssertTrue(chart.movePaperMeasure(firstID, toStartFraction: 0.1))
            let source = chart
            let oldIDs = Set(source.measures.map(\.id))
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.35))

            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.4, kind: .double))

            let newIDs = Set(chart.measures.map(\.id)).subtracting(oldIDs)
            XCTAssertEqual(newIDs.count, 1, "An explicit closing boundary authors one enclosed interval")
            let enclosedID = try XCTUnwrap(newIDs.first)
            assertIDs(chart, equalTo: oldIDs.union([enclosedID]))
            XCTAssertEqual(chart.paperMeasureTarget(inRow: 0, at: 0.35)?.measureID, enclosedID)
            let enclosed = try XCTUnwrap(chart.measure(id: enclosedID))
            XCTAssertEqual(enclosed.authoringState, .committed)
            XCTAssertEqual(enclosed.paperLayout?.startFraction ?? -1, 0.3, accuracy: 0.00000001)
            XCTAssertEqual(enclosed.paperLayout?.endFraction ?? -1, 0.4, accuracy: 0.00000001)
            XCTAssertEqual(enclosed.barlineAfter, .double)
            XCTAssertTrue(enclosed.chordEvents.isEmpty)
            try assertRetainedMeasureContent(chart, preserving: source)
            XCTAssertEqual(chart.roadmapObjects, source.roadmapObjects)
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: 0.4, kind: .double))
            assertIDs(chart, equalTo: oldIDs.union([enclosedID]))
            let final = chart
            XCTAssertFalse(chart.finishPaperWritingRows())
            XCTAssertEqual(chart, final)
            try assertStableReopen(chart, preserving: final)
        }
    }

    func testSplittingSeparatedMeasureAddsOnlyTheRequestedChildAndKeepsChordSources() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try bareAuthoredMeasures(style, boundaries: [0.2, 0.4, 0.6])
            let ids = chart.systems[0].measures.map(\.id)
            for (name, fraction, seed) in [("Cmaj7", 0.25, 50), ("G7", 0.75, 51)] {
                XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(name),
                    rawInput: name, to: ids[1], atFraction: fraction, sourceInkData: syntheticInk(seed),
                    sourceCandidateSignature: [name], sourceRecognitionPipelineVersion: "synthetic-fix070-split"))
            }
            _ = chart.setPageHandwrittenNotationDrawing(syntheticInk(52))
            XCTAssertEqual(try reopen(chart), chart,
                "The split fixture must round-trip exactly before any geometry edit")
            XCTAssertTrue(chart.movePaperMeasure(ids[0], toStartFraction: 0.1))
            let source = chart
            let oldIDs = Set(source.measures.map(\.id))
            let oldEvents = source.measures.flatMap(\.chordEvents)

            let childID = try XCTUnwrap(chart.placePaperBarline(inRow: 0, at: 0.5, kind: .double,
                normalizeSingleChords: false))

            XCTAssertFalse(oldIDs.contains(childID))
            assertIDs(chart, equalTo: oldIDs.union([childID]))
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [ids[0], ids[1], childID])
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.35))
            XCTAssertEqual(chart.measure(id: ids[1])?.paperLayout?.startFraction, 0.4)
            XCTAssertEqual(chart.measure(id: ids[1])?.paperLayout?.endFraction, 0.5)
            XCTAssertEqual(chart.measure(id: childID)?.paperLayout?.startFraction, 0.5)
            XCTAssertEqual(chart.measure(id: childID)?.paperLayout?.endFraction, 0.6)
            let events = chart.measures.flatMap(\.chordEvents)
            XCTAssertEqual(events.count, oldEvents.count)
            XCTAssertEqual(Set(events.map(\.id)), Set(oldEvents.map(\.id)))
            for original in oldEvents {
                let retained = try XCTUnwrap(events.first { $0.id == original.id })
                XCTAssertEqual(retained.symbol, original.symbol)
                XCTAssertEqual(retained.rawInput, original.rawInput)
                XCTAssertEqual(retained.sourceInkData, original.sourceInkData)
                XCTAssertNotNil(retained.sourceInkData)
            }
            XCTAssertEqual(chart.pageHandwrittenNotationData, source.pageHandwrittenNotationData)
            XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, source.pageHandwrittenNotationCoordinateSpace)
            let final = chart
            XCTAssertFalse(chart.finishPaperWritingRows())
            XCTAssertEqual(chart, final)
            try assertStableReopen(chart, preserving: final)
        }
    }

    func testDeletingFirstMemberOfSeparatedGroupKeepsLeadingGapAndSurvivingContent() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = try authoredPair(style, boundaries: [0.2, 0.4, 0.6, 0.8])
            let ids = chart.systems[0].measures.map(\.id)
            XCTAssertTrue(chart.movePaperMeasure(ids[0], toStartFraction: 0.1))
            let source = chart
            let survivingIDs = Set(source.measures.map(\.id)).subtracting([ids[1]])

            XCTAssertTrue(chart.deleteMeasure(id: ids[1]))

            assertIDs(chart, equalTo: survivingIDs)
            XCTAssertEqual(chart.systems[0].measures.map(\.id), [ids[0], ids[2]])
            XCTAssertNil(chart.measure(id: ids[1]))
            XCTAssertEqual(chart.measure(id: ids[2])?.paperLayout?.startFraction, 0.4)
            XCTAssertEqual(chart.measure(id: ids[2])?.paperLayout?.endFraction, 0.8)
            XCTAssertNil(chart.paperMeasureTarget(inRow: 0, at: 0.35))
            try assertRetainedMeasureContent(chart, preserving: source, retaining: survivingIDs)
            XCTAssertEqual(chart.cueTexts, source.cueTexts.filter { $0.anchorMeasureID != ids[1] })
            XCTAssertEqual(chart.roadmapObjects, source.roadmapObjects)
            XCTAssertEqual(chart.pageHandwrittenNotationData, source.pageHandwrittenNotationData)
            let final = chart
            XCTAssertFalse(chart.finishPaperWritingRows())
            XCTAssertEqual(chart, final)
            try assertStableReopen(chart, preserving: final)
        }
    }

    func testLegacyUnmarkedEnclosedGapStillDecodesToOneDeterministicMeasure() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var legacy = try authoredPair(style)
            // Construct the old saved shape directly: there is no authored
            // move record to distinguish this missing bar from legacy damage.
            legacy.systems[0].measures[0].paperLayout = PaperMeasureLayout(rowIndex: 0,
                startFraction: 0.1, endFraction: 0.3, leadingBarline: .single)
            legacy.systems[0].measures[1].paperLayout = PaperMeasureLayout(rowIndex: 0,
                startFraction: 0.4, endFraction: 0.6, leadingBarline: .single)
            let bytes = try JSONEncoder().encode(legacy)
            let first = try JSONDecoder().decode(Chart.self, from: bytes)
            let independent = try JSONDecoder().decode(Chart.self, from: bytes)
            let oldIDs = Set(legacy.measures.map(\.id))
            let recoveredIDs = Set(first.measures.map(\.id)).subtracting(oldIDs)

            XCTAssertEqual(recoveredIDs.count, 1)
            let recoveredID = try XCTUnwrap(recoveredIDs.first)
            assertIDs(first, equalTo: oldIDs.union([recoveredID]))
            XCTAssertEqual(first.systems[0].measures.count, 3)
            XCTAssertEqual(first, independent, "Independent legacy decodes must recover the same stable ID")
            XCTAssertEqual(first.updatedAt, legacy.updatedAt, "Recovery is not a new chart edit")
            let recovered = try XCTUnwrap(first.measure(id: recoveredID))
            XCTAssertEqual(recovered.paperLayout?.startFraction, 0.3)
            XCTAssertEqual(recovered.paperLayout?.endFraction, 0.4)
            XCTAssertEqual(recovered.authoringState, .committed)
            XCTAssertTrue(recovered.chordEvents.isEmpty)
            try assertRetainedMeasureContent(first, preserving: legacy)
            XCTAssertEqual(first.roadmapObjects, legacy.roadmapObjects)
            XCTAssertEqual(first.pageHandwrittenNotationData, legacy.pageHandwrittenNotationData)
            try assertStableReopen(first, preserving: first)
        }
    }

    private func bareAuthoredMeasures(_ style: ChartLayoutStyle, boundaries: [Double]) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic measure movement", measureCount: 1, layoutStyle: style)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 2))
        for fraction in boundaries {
            XCTAssertNotNil(chart.placePaperBarline(inRow: 0, at: fraction, kind: .single))
        }
        XCTAssertTrue(chart.finishPaperWritingRows())
        XCTAssertEqual(chart.systems[0].measures.count, boundaries.count - 1)
        return chart
    }

    private func authoredPair(_ style: ChartLayoutStyle, boundaries: [Double] = [0.2, 0.4, 0.6]) throws -> Chart {
        var chart = try bareAuthoredMeasures(style, boundaries: boundaries)
        let ids = chart.systems[0].measures.map(\.id)
        for (index, id) in ids.enumerated() {
            let name = ["Cmaj7", "G7", "F/A"][index % 3]
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(name),
                rawInput: name, to: id, atFraction: 0.25, sourceInkData: syntheticInk(index),
                sourceCandidateSignature: [name], sourceRecognitionPipelineVersion: "synthetic-fix070"))
            XCTAssertNotNil(chart.addCueText("Cue \(index)", anchorMeasureID: id, atFraction: 0.5))
            let notation = syntheticInk(index + 10)
            XCTAssertTrue(chart.setMeasureHandwrittenRhythmicNotationDrawing(notation, for: id))
            XCTAssertEqual(chart.measure(id: id)?.handwrittenRhythmicNotationData, notation,
                "The authored fixture must begin with canonical saved ink bytes")
            chart.systems[0].measures[index].pitchedNoteEvents = [LeadSheetPitchedNoteEvent(
                rhythmSlotIndex: 0, staffPosition: LeadSheetStaffPosition(staffStep: index * 2),
                sourceInkData: syntheticInk(index + 20))]
            XCTAssertNotNil(chart.systems[0].measures[index].chordEvents.first?.sourceInkData)
        }
        let lastID = try XCTUnwrap(ids.last)
        XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: ids[0], endMeasureID: lastID))
        XCTAssertNotNil(chart.addEndingSpan(.ending1, startMeasureID: ids[0], endMeasureID: lastID))
        _ = chart.setPageHandwrittenNotationDrawing(syntheticInk(30))
        XCTAssertNotNil(chart.pageHandwrittenNotationData)
        let reopened = try reopen(chart)
        XCTAssertEqual(reopened, chart,
            "The authored fixture must round-trip exactly before any geometry edit")
        try assertIdentityAndContent(reopened, preserving: chart)
        return chart
    }

    private func assertIdentityAndContent(_ chart: Chart, preserving source: Chart,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let expectedIDs = source.measures.map(\.id)
        XCTAssertEqual(chart.measures.count, expectedIDs.count,
            "Layout editing must neither create nor delete measures", file: file, line: line)
        XCTAssertEqual(Set(chart.measures.map(\.id)), Set(expectedIDs), file: file, line: line)
        XCTAssertEqual(chart.systems.map(\.id), source.systems.map(\.id), file: file, line: line)
        XCTAssertEqual(chart.cueTexts, source.cueTexts, file: file, line: line)
        XCTAssertEqual(chart.roadmapObjects, source.roadmapObjects, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationData, source.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace,
            source.pageHandwrittenNotationCoordinateSpace, file: file, line: line)
        try assertRetainedMeasureContent(chart, preserving: source, file: file, line: line)
    }

    private func assertRetainedMeasureContent(_ chart: Chart, preserving source: Chart, retaining ids: Set<UUID>? = nil,
                                              file: StaticString = #filePath, line: UInt = #line) throws {
        for original in source.measures where ids?.contains(original.id) != false {
            var retained = try XCTUnwrap(chart.measure(id: original.id), file: file, line: line)
            XCTAssertEqual(retained.chordEvents, original.chordEvents,
                "Chord events and their source archives must remain exact", file: file, line: line)
            XCTAssertEqual(retained.pitchedNoteEvents, original.pitchedNoteEvents,
                "Pitched notes and their source archives must remain exact", file: file, line: line)
            XCTAssertEqual(retained.handwrittenRhythmicNotationData, original.handwrittenRhythmicNotationData,
                "Measure handwriting archive bytes must remain exact", file: file, line: line)
            XCTAssertEqual(retained.handwrittenRhythmicNotationCoordinateSpace,
                original.handwrittenRhythmicNotationCoordinateSpace,
                "Measure handwriting source coordinates must remain exact", file: file, line: line)
            // Only the paper geometry and ordinal may change during layout editing.
            retained.paperLayout = original.paperLayout
            retained.index = original.index
            XCTAssertEqual(retained, original,
                "Keep chords, source ink, notation and attachment IDs with their measure", file: file, line: line)
        }
    }

    private func assertIDs(_ chart: Chart, equalTo expected: Set<UUID>,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(chart.measures.count, expected.count, file: file, line: line)
        XCTAssertEqual(Set(chart.measures.map(\.id)), expected, file: file, line: line)
    }

    private func assertPositions(_ chart: Chart, equalTo proposal: [UUID: PaperMeasureLayout],
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(Set(chart.systems[0].measures.map(\.id)), Set(proposal.keys), file: file, line: line)
        for (id, position) in proposal {
            XCTAssertEqual(chart.measure(id: id)?.paperLayout, position, file: file, line: line)
        }
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
    }

    private func assertStableReopen(_ chart: Chart, preserving source: Chart,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        var reopened = chart
        for _ in 0..<2 {
            let saved = reopened
            reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(saved))
            XCTAssertEqual(reopened, saved, "Save/reopen must not create a measure in the moved gap",
                file: file, line: line)
            try assertIdentityAndContent(reopened, preserving: source, file: file, line: line)
        }
    }

    private func syntheticInk(_ seed: Int) -> Data {
        #if canImport(UIKit) && canImport(PencilKit)
        let path = PKStrokePath(controlPoints: [CGPoint(x: CGFloat(10 + seed), y: 20),
            CGPoint(x: CGFloat(20 + seed), y: 30)]
            .enumerated().map { point in
                PKStrokePoint(location: point.element, timeOffset: Double(point.offset) * 0.1,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(seed)))
        let drawing = PKDrawing(strokes: [PKStroke(
            ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor), path: path)])
        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(drawing),
            "Synthetic ink must use the same canonical color as the writing canvas")
        return drawing.dataRepresentation()
        #else
        return Data([0x50, 0x4b, UInt8(seed)])
        #endif
    }
}
