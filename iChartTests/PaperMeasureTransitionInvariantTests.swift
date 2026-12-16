import CoreGraphics
import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

/// Model transitions for connected, already-authored paper measures. These
/// synthetic sources test identity and persistence, not handwriting accuracy.
final class PaperMeasureTransitionInvariantTests: XCTestCase {
    private let styles = ChartLayoutStyle.v1NewChartOptions

    func testMakeSingleChangesBothCopiesOfOnlyTheSelectedPaperBoundary() throws {
        for style in styles {
            var chart = try connectedChart(style: style, count: 5, rowLengths: [3, 2])
            let ids = chart.measures.map(\.id)
            chart.systems[0].measures[2].barlineAfter = .double
            chart.systems[1].measures[0].paperLayout?.leadingBarline = .double
            var expected = chart
            XCTAssertFalse(chart.makeBarlineSingle(measureID: ids[2], edge: .leading))
            XCTAssertFalse(chart.makeBarlineSingle(measureID: ids[4], edge: .trailing))
            XCTAssertFalse(chart.makeBarlineSingle(measureID: UUID(), edge: .trailing))
            XCTAssertEqual(chart, expected)

            XCTAssertTrue(chart.makeBarlineSingle(measureID: ids[1], edge: .trailing))
            expected.systems[0].measures[1].barlineAfter = .single
            expected.systems[0].measures[2].paperLayout?.leadingBarline = .single
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected)
            XCTAssertFalse(chart.makeBarlineSingle(measureID: ids[1], edge: .trailing))
            XCTAssertEqual(chart, expected, "A stale second action must never join measures")

            XCTAssertTrue(chart.makeBarlineSingle(measureID: ids[2], edge: .trailing))
            expected.systems[0].measures[2].barlineAfter = .single
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected, "The next row's independent left barline must remain double")
            XCTAssertTrue(chart.makeBarlineSingle(measureID: ids[3], edge: .leading))
            expected.systems[1].measures[0].paperLayout?.leadingBarline = .single
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected)
            XCTAssertEqual(try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart)), chart)
        }
    }

    func testSingleAndRangeFirstDeletionAgreeForEveryBoundaryKind() throws {
        for style in styles {
            for kind in [BarlineType.single, .double, .final] {
                var single = try connectedChart(style: style)
                single.systems[0].measures[0].barlineAfter = kind
                single.systems[0].measures[1].paperLayout?.leadingBarline = kind
                let source = single
                var range = source
                let firstID = try XCTUnwrap(source.measures.first?.id)
                let expected = Array(source.measures.dropFirst().map(\.id))

                XCTAssertFalse(single.deletingMeasureResetsBarline(id: firstID), "\(style) \(kind)")
                XCTAssertTrue(single.deleteMeasure(id: firstID), "\(style) \(kind)")
                XCTAssertTrue(range.deleteMeasures(from: firstID, through: firstID), "\(style) \(kind)")

                XCTAssertEqual(single.measures.map(\.id), expected)
                XCTAssertEqual(range.measures.map(\.id), expected)
                XCTAssertEqual(single.measures.map(\.paperLayout), range.measures.map(\.paperLayout))
                try assertInvariants(single, expectedIDs: Set(expected), preserving: source)
                try assertInvariants(range, expectedIDs: Set(expected), preserving: source)
                try assertStableUnderNoOpResizeAndReopen(&single, preserving: source)
                try assertStableUnderNoOpResizeAndReopen(&range, preserving: source)
            }
        }
    }

    func testFirstMiddleLastAndReversedRangeDeletionsStayDeletedAfterLaterLayoutEdits() throws {
        let deletions: [(Int, Int)] = [(0, 0), (2, 2), (4, 4), (1, 3), (4, 2)]
        for style in styles {
            for (start, end) in deletions {
                var chart = try connectedChart(style: style)
                let source = chart
                let ids = source.measures.map(\.id)
                let lower = min(start, end)
                let upper = max(start, end)
                let expected = ids.enumerated().filter { !(lower...upper).contains($0.offset) }.map(\.element)

                if start == end {
                    XCTAssertTrue(chart.deleteMeasure(id: ids[start]), "\(style) index \(start)")
                } else {
                    XCTAssertTrue(chart.deleteMeasures(from: ids[start], through: ids[end]), "\(style) \(start)...\(end)")
                }

                XCTAssertEqual(chart.measures.map(\.id), expected)
                try assertInvariants(chart, expectedIDs: Set(expected), preserving: source)
                try assertStableUnderNoOpResizeAndReopen(&chart, preserving: source)
                XCTAssertEqual(chart.measures.map(\.id), expected,
                    "A later resize or reopen must not recreate a deleted interval")
            }
        }
    }

    func testConnectedSharedEdgeResizePreservesMeasureIdentitySourcesAndRangeReferences() throws {
        for style in styles {
            var chart = try connectedChart(style: style, count: 4)
            let ids = chart.measures.map(\.id)
            XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: ids[0], endMeasureID: ids[3]))
            XCTAssertNotNil(chart.addEndingSpan(.ending1, startMeasureID: ids[1], endMeasureID: ids[2]))
            let source = chart
            for bounds in [(0.30, 0.45), (0.20, 0.60), (0.25, 0.50), (0.24, 0.51), (0.0, 1.0)] {
                XCTAssertTrue(chart.resizePaperMeasure(ids[1], startFraction: bounds.0, endFraction: bounds.1))
                try assertInvariants(chart, expectedIDs: Set(ids), preserving: source)
                try assertStableUnderNoOpResizeAndReopen(&chart, preserving: source)
            }
        }
    }

    func testInsertionEqualizationCollisionReorderAndRowJoinRetainOneIdentityPerMeasure() throws {
        for style in styles {
            var chart = try connectedChart(style: style, count: 6, rowLengths: [3, 3])
            let originalIDs = chart.measures.map(\.id)
            XCTAssertNotNil(chart.addRepeatSpan(startMeasureID: originalIDs[0], endMeasureID: originalIDs[5]))
            let source = chart
            let inserted = try XCTUnwrap(chart.insertOneMeasureAfterForEditing(originalIDs[1], barlineAfter: .double))
            let expected = Set(originalIDs + [inserted])
            try assertInvariants(chart, expectedIDs: expected, preserving: source)

            XCTAssertTrue(chart.equalizePaperRow(containing: inserted))
            try assertInvariants(chart, expectedIDs: expected, preserving: source)
            XCTAssertTrue(chart.movePaperMeasure(originalIDs[0], toStartFraction: 0.65))
            try assertInvariants(chart, expectedIDs: expected, preserving: source)

            let breakID = chart.systems[0].measures[1].id
            XCTAssertTrue(chart.insertSystemBreak(before: breakID))
            try assertInvariants(chart, expectedIDs: expected, preserving: source)
            XCTAssertTrue(chart.removeSystemBreak(before: breakID))
            try assertInvariants(chart, expectedIDs: expected, preserving: source)

            let rows = chart.systems.prefix(2).map { $0.measures.map(\.id) }
            XCTAssertEqual(rows.count, 2)
            let ordered = rows.flatMap { $0 }
            XCTAssertTrue(chart.reflowMeasureRows(rows, into: [ordered], equalizedWidthPerMeasure: [100]))
            XCTAssertEqual(chart.systems.count, 1)
            XCTAssertEqual(chart.measures.map(\.id), ordered)
            try assertInvariants(chart, expectedIDs: expected, preserving: source)
            try assertStableUnderNoOpResizeAndReopen(&chart, preserving: source)
        }
    }

    func testInvalidResizeInputsLeaveTheChartAndSourcesUnchanged() throws {
        let invalid: [(Double, Double)] = [(.nan, 0.5), (0, .infinity), (-0.01, 0.5),
            (0, 1.01), (0.5, 0.5), (0.6, 0.5), (0.5, 0.50005)]
        for style in styles {
            let source = try connectedChart(style: style)
            let id = source.measures[2].id
            for bounds in invalid {
                var chart = source
                XCTAssertFalse(chart.resizePaperMeasure(id, startFraction: bounds.0, endFraction: bounds.1))
                XCTAssertEqual(chart, source)
            }
        }
    }

    func testLegacyNonPaperFirstDoubleDeletionRetainsItsExistingResetBehavior() throws {
        for style in styles {
            var chart = Chart.blank(title: "Legacy deletion control", measureCount: 3, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            chart.systems[0].measures[0].barlineAfter = .double
            XCTAssertFalse(chart.usesPaperMeasureLayout)
            XCTAssertTrue(chart.deletingMeasureResetsBarline(id: ids[0]))
            XCTAssertTrue(chart.deleteMeasure(id: ids[0]))
            XCTAssertEqual(chart.measures.map(\.id), ids)
            XCTAssertEqual(chart.measures.first?.barlineAfter, .single)
        }
    }

    private func connectedChart(style: ChartLayoutStyle, count: Int = 5,
                                rowLengths: [Int]? = nil) throws -> Chart {
        var chart = Chart.blank(title: "Synthetic paper transitions", measureCount: count, layoutStyle: style)
        let ids = chart.measures.map(\.id)
        let lengths = rowLengths ?? [count]
        XCTAssertEqual(lengths.reduce(0, +), count)
        var offset = 0
        let rows = lengths.map { length -> [UUID: ClosedRange<Double>] in
            defer { offset += length }
            return Dictionary(uniqueKeysWithValues: (0..<length).map { column in
                (ids[offset + column], Double(column) / Double(length)...Double(column + 1) / Double(length))
            })
        }
        XCTAssertTrue(chart.adoptPaperMeasureLayout(rows))
        let names = ["C7", "D7", "E7", "F7", "G7", "A7"]
        for (index, id) in ids.enumerated() {
            let name = names[index % names.count]
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(name), rawInput: name,
                to: id, atFraction: 0, sourceInkData: syntheticSource(index),
                sourceCandidateSignature: [name], sourceRecognitionPipelineVersion: "synthetic-measure-transition"))
            XCTAssertNotNil(chart.addCueText("Cue \(index)", anchorMeasureID: id, atFraction: 0.5))
        }
        for row in chart.systems.indices {
            let systemID = chart.systems[row].id
            let columns = chart.systems[row].measures.count
            for column in chart.systems[row].measures.indices {
                let trailing: BarlineType = column == columns - 1
                    ? .final : (column.isMultiple(of: 2) ? .single : .double)
                let leading: BarlineType = column == 0
                    ? .single : chart.systems[row].measures[column - 1].barlineAfter
                let measureID = chart.systems[row].measures[column].id
                chart.systems[row].measures[column].authoringState = .committed
                chart.systems[row].measures[column].barlineAfter = trailing
                chart.systems[row].measures[column].paperLayout?.leadingBarline = leading
                chart.sectionLabels.append(SectionLabel(id: UUID(), text: "Section \(row)-\(column)",
                    type: .rehearsalMark, anchorMeasureID: measureID,
                    anchorSystemID: systemID, rawInput: nil))
            }
        }
        try assertInvariants(chart, expectedIDs: Set(ids), preserving: chart)
        return chart
    }

    private func assertStableUnderNoOpResizeAndReopen(_ chart: inout Chart, preserving source: Chart,
                                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let ids = chart.measures.map(\.id)
        for _ in 0..<2 {
            for id in ids {
                let placement = try XCTUnwrap(chart.measure(id: id)?.paperLayout, file: file, line: line)
                _ = chart.resizePaperMeasure(id, startFraction: placement.startFraction, endFraction: placement.endFraction)
            }
            XCTAssertEqual(chart.measures.map(\.id), ids, file: file, line: line)
            try assertInvariants(chart, expectedIDs: Set(ids), preserving: source, file: file, line: line)
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, chart, "Decode must not create a new interval or alter sources", file: file, line: line)
            chart = reopened
        }
    }

    private func assertInvariants(_ chart: Chart, expectedIDs: Set<UUID>, preserving source: Chart,
                                  file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(Set(chart.measures.map(\.id)), expectedIDs, file: file, line: line)
        XCTAssertEqual(chart.measures.count, expectedIDs.count, file: file, line: line)
        XCTAssertEqual(Set(chart.systems.map(\.id)).count, chart.systems.count, file: file, line: line)
        XCTAssertEqual(chart.measures.map(\.index), Array(1...chart.measures.count), file: file, line: line)
        let cuesByID = Dictionary(uniqueKeysWithValues: chart.cueTexts.map { ($0.id, $0) })
        let roadmapsByID = Dictionary(uniqueKeysWithValues: chart.roadmapObjects.map { ($0.id, $0) })
        for (row, system) in chart.systems.enumerated() {
            XCTAssertEqual(system.index, row, file: file, line: line)
            for (column, measure) in system.measures.enumerated() {
                let placement = try XCTUnwrap(measure.paperLayout, file: file, line: line)
                XCTAssertTrue(placement.isValid, file: file, line: line)
                XCTAssertEqual(placement.rowIndex, row, file: file, line: line)
                if column > 0 {
                    let previous = try XCTUnwrap(system.measures[column - 1].paperLayout, file: file, line: line)
                    XCTAssertEqual(previous.endFraction, placement.startFraction, accuracy: 0.00000001,
                        "Connected edits must not leave an apparent extra measure", file: file, line: line)
                }
                let middle = (placement.startFraction + placement.endFraction) / 2
                XCTAssertEqual(chart.paperMeasureTarget(inRow: row, at: middle)?.measureID, measure.id, file: file, line: line)
                if let original = source.measure(id: measure.id) {
                    XCTAssertEqual(measure.chordEvents, original.chordEvents, file: file, line: line)
                }
                for id in measure.cueTextIDs {
                    XCTAssertEqual(cuesByID[id]?.anchorMeasureID, measure.id, file: file, line: line)
                }
                for id in measure.roadmapObjectIDs {
                    let object = try XCTUnwrap(roadmapsByID[id], file: file, line: line)
                    XCTAssertTrue(object.startMeasureID == measure.id || object.endMeasureID == measure.id, file: file, line: line)
                }
            }
        }
        for cue in chart.cueTexts {
            XCTAssertTrue(expectedIDs.contains(cue.anchorMeasureID), file: file, line: line)
            XCTAssertTrue(chart.measure(id: cue.anchorMeasureID)?.cueTextIDs.contains(cue.id) == true, file: file, line: line)
        }
        for original in source.cueTexts where expectedIDs.contains(original.anchorMeasureID) {
            XCTAssertEqual(cuesByID[original.id], original, file: file, line: line)
        }
        for label in chart.sectionLabels {
            let owner = try XCTUnwrap(chart.systems.first { $0.measures.contains { $0.id == label.anchorMeasureID } }, file: file, line: line)
            XCTAssertEqual(label.anchorSystemID, owner.id, file: file, line: line)
        }
        for original in source.sectionLabels where expectedIDs.contains(original.anchorMeasureID) {
            let retained = try XCTUnwrap(chart.sectionLabels.first { $0.id == original.id }, file: file, line: line)
            XCTAssertEqual(retained.text, original.text, file: file, line: line)
            XCTAssertEqual(retained.anchorMeasureID, original.anchorMeasureID, file: file, line: line)
        }
        for object in chart.roadmapObjects {
            let first = try XCTUnwrap(chart.measures.firstIndex { $0.id == object.startMeasureID }, file: file, line: line)
            if let end = object.endMeasureID {
                let last = try XCTUnwrap(chart.measures.firstIndex { $0.id == end }, file: file, line: line)
                XCTAssertLessThanOrEqual(first, last, file: file, line: line)
            }
        }
        for original in source.roadmapObjects where expectedIDs.contains(original.startMeasureID)
            && original.endMeasureID.map(expectedIDs.contains) != false {
            let retained = try XCTUnwrap(roadmapsByID[original.id], file: file, line: line)
            XCTAssertEqual(retained.type, original.type, file: file, line: line)
            XCTAssertEqual(Set([retained.startMeasureID, retained.endMeasureID].compactMap { $0 }),
                Set([original.startMeasureID, original.endMeasureID].compactMap { $0 }), file: file, line: line)
        }
        let firstReopen = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
        let secondReopen = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(firstReopen))
        XCTAssertEqual(firstReopen, chart,
            "Every transition must survive its first save/reopen", file: file, line: line)
        XCTAssertEqual(secondReopen, firstReopen,
            "Repeated reopen must not materialize another measure", file: file, line: line)
        XCTAssertEqual(firstReopen.measures.map(\.id), chart.measures.map(\.id), file: file, line: line)
    }

    private func syntheticSource(_ index: Int) -> Data {
        #if canImport(UIKit) && canImport(PencilKit)
        let path = PKStrokePath(controlPoints: [CGPoint(x: CGFloat(10 + index), y: 20), CGPoint(x: CGFloat(20 + index), y: 30)]
            .enumerated().map { point in
                PKStrokePoint(location: point.element, timeOffset: Double(point.offset) * 0.1,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(index)))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)]).dataRepresentation()
        #else
        return Data([0x50, 0x4b, UInt8(index)])
        #endif
    }
}
