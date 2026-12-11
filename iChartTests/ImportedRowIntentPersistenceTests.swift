import Foundation
import XCTest
@testable import iChart

/// Portable metadata and public-editing regressions. Source payloads here are
/// opaque synthetic bytes; native PencilKit preservation is tested separately.
final class ImportedRowIntentPersistenceTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private let key = "usesImportedFullRowWidth"

    func testNewDraftRowsOptInWhileTrueFalseAndAbsentLegacyFlagsRoundTrip() throws {
        for style in styles {
            let converted = try seed(style, rowCount: 2)
            try assertFlags([true, true], in: converted)
            let legacy = try replacingFlags(in: converted, with: [nil, nil])
            let legacyBytes = try ChartPersistenceCoders.encoder.encode(legacy)
            try assertFlags([nil, nil], in: legacy)
            let legacyReopened = try reopen(legacy)
            XCTAssertEqual(legacyReopened, legacy)
            XCTAssertEqual(try ChartPersistenceCoders.encoder.encode(legacyReopened), legacyBytes)
            let ordinary = Chart.blank(title: "Ordinary legacy row", measureCount: 2, layoutStyle: style)
            XCTAssertTrue(try rows(in: ordinary).allSatisfy { $0[key] == nil })

            for value in [true, false] {
                let marked = try replacingFlags(in: legacy, with: [value, value])
                try assertFlags([value, value], in: marked)
                let encoded = try ChartPersistenceCoders.encoder.encode(marked)
                let reopened = try reopen(marked)
                XCTAssertEqual(reopened, marked)
                XCTAssertEqual(try ChartPersistenceCoders.encoder.encode(reopened), encoded)
                try assertFlags([value, value], in: reopened)
                assertSurvivingSources(from: legacy, in: reopened)
            }
        }
    }

    func testMeterNormalizationAndStyleSwitchInsertDeleteKeepOneImportedRowsIntent() throws {
        for style in styles {
            let original = try replacingFlags(in: seed(style, rowCount: 2), with: [true, nil])
            let originalIDs = original.measures.map(\.id)
            var normalized = original
            XCTAssertNotNil(normalized.applyMeterChange(Meter(numerator: 3, denominator: 4),
                startingAt: originalIDs[0], scope: .toEndOfPiece))
            XCTAssertEqual(normalized.defaultMeter, Meter(numerator: 3, denominator: 4))
            XCTAssertEqual(normalized.measures.map(\.id), originalIDs)
            try assertFlags([true, nil], in: normalized)
            assertSurvivingSources(from: original, in: normalized)

            var switched = original
            switched.layoutStyle = style == .simpleChordSheet ? .rhythmSectionSheet : .simpleChordSheet
            let insertedID = try XCTUnwrap(switched.insertMeasure(after: originalIDs[0]))
            XCTAssertEqual(switched.systems[0].measures.map(\.id), [originalIDs[0], insertedID, originalIDs[1]])
            XCTAssertEqual(switched.systems[1].measures.map(\.id), Array(originalIDs.suffix(2)))
            try assertFlags([true, nil], in: switched)
            XCTAssertTrue(switched.deleteMeasure(id: insertedID))
            XCTAssertEqual(switched.measures.map(\.id), originalIDs)
            try assertFlags([true, nil], in: switched)
            assertSurvivingSources(from: original, in: switched)
            XCTAssertEqual(try reopen(switched), switched)
        }
    }

    func testJoiningDistinctSourceRowsDoesNotLeakImportedIntentIntoMixedRows() throws {
        let combinations: [[Bool?]] = [[true, true], [true, nil], [nil, nil], [false, true]]
        for style in styles {
            for flags in combinations {
                var chart = try replacingFlags(in: seed(style, rowCount: 2), with: flags)
                let original = chart
                let boundaryID = chart.systems[1].measures[0].id
                XCTAssertTrue(chart.canRemoveSystemBreak(before: boundaryID))
                XCTAssertTrue(chart.removeSystemBreak(before: boundaryID))
                XCTAssertEqual(chart.systems.count, 1)
                XCTAssertEqual(chart.measures.map(\.id), original.measures.map(\.id))
                try assertFlags([nil], in: chart)
                assertSurvivingSources(from: original, in: chart)
                XCTAssertEqual(try reopen(chart), chart)
            }
        }
    }

    func testDeletingAnImportedRowAndAppendingNewPaperDoNotCopyPositionalIntent() throws {
        for style in styles {
            var deleted = try replacingFlags(in: seed(style, rowCount: 2), with: [true, nil])
            let original = deleted
            let removedIDs = deleted.systems[0].measures.map(\.id)
            let retainedIDs = deleted.systems[1].measures.map(\.id)
            XCTAssertTrue(deleted.deleteMeasures(from: removedIDs[0], through: removedIDs[1]))
            XCTAssertEqual(deleted.measures.map(\.id), retainedIDs)
            try assertFlags([nil], in: deleted)
            assertSurvivingSources(from: original, in: deleted)

            var appended = try replacingFlags(in: seed(style, rowCount: 1), with: [true])
            let beforeAppend = appended
            let knownIDs = Set(appended.measures.map(\.id))
            let firstNewID = try XCTUnwrap(appended.appendPage())
            XCTAssertFalse(knownIDs.contains(firstNewID))
            let rowObjects = try rows(in: appended)
            XCTAssertEqual(rowObjects.count, appended.systems.count)
            var whollyNewRows = 0
            for (index, system) in appended.systems.enumerated() {
                if knownIDs.isDisjoint(with: Set(system.measures.map(\.id))) {
                    whollyNewRows += 1
                    XCTAssertNil(rowObjects[index][key], "A wholly new row must not inherit a positional template's import flag")
                } else {
                    XCTAssertEqual(rowObjects[index][key] as? Bool, true)
                }
            }
            XCTAssertGreaterThan(whollyNewRows, 0)
            assertSurvivingSources(from: beforeAppend, in: appended)
            XCTAssertEqual(try reopen(appended), appended)
        }
    }

    private func seed(_ style: ChartLayoutStyle, rowCount: Int) throws -> Chart {
        let draft = PDFEditableChartDraft(title: "Synthetic imported row intent",
            rows: Array(repeating: ["C7", "F7"], count: rowCount),
            drawnBarlineRows: Set(0..<rowCount), layoutStyle: style)
        var chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        chart.createdAt = Date(timeIntervalSinceReferenceDate: 245)
        chart.updatedAt = chart.createdAt
        for row in chart.systems.indices {
            for measure in chart.systems[row].measures.indices {
                chart.systems[row].measures[measure].chordEvents[0].sourceInkData =
                    Data("synthetic-source-\(row)-\(measure)".utf8)
            }
        }
        return chart
    }

    private func replacingFlags(in chart: Chart, with flags: [Bool?]) throws -> Chart {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
        var systems = try XCTUnwrap(object["systems"] as? [[String: Any]])
        XCTAssertEqual(systems.count, flags.count)
        for index in systems.indices {
            if let flag = flags[index] { systems[index][key] = flag }
            else { systems[index].removeValue(forKey: key) }
        }
        object["systems"] = systems
        let encoded = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return try ChartPersistenceCoders.decoder.decode(Chart.self, from: encoded)
    }

    private func assertFlags(_ expected: [Bool?], in chart: Chart,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let objects = try rows(in: chart)
        XCTAssertEqual(objects.count, expected.count, file: file, line: line)
        for (object, flag) in zip(objects, expected) {
            if let flag {
                XCTAssertEqual(object[key] as? Bool, flag, file: file, line: line)
            } else {
                XCTAssertNil(object[key], "Absent legacy/ordinary intent must remain omitted", file: file, line: line)
            }
        }
    }

    private func rows(in chart: Chart) throws -> [[String: Any]] {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: ChartPersistenceCoders.encoder.encode(chart)) as? [String: Any])
        return try XCTUnwrap(object["systems"] as? [[String: Any]])
    }

    private func assertSurvivingSources(from source: Chart, in target: Chart,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let survivingIDs = Set(target.measures.map(\.id))
        for measure in source.measures where survivingIDs.contains(measure.id) {
            XCTAssertEqual(target.measure(id: measure.id)?.chordEvents, measure.chordEvents,
                "Rebuilding rows must retain chord IDs, music and opaque source bytes", file: file, line: line)
        }
        XCTAssertEqual(target.sourcePDFLibraryItemID, source.sourcePDFLibraryItemID, file: file, line: line)
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }
}
