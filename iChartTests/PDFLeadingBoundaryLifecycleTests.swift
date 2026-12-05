import CoreGraphics
import Foundation
import XCTest
@testable import iChart

final class PDFLeadingBoundaryLifecycleTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testImportedSingleOpeningSurvivesPaperAdoptionAndRepositoryReopenInBothStyles() throws {
        for style in styles {
            var chart = try importedChart(style: style, cells: ["C", "G7"], trailing: [.double, .final])
            chart.pageHandwrittenNotationData = Data([0x21, 0x43, 0x65])
            let original = chart
            let ids = chart.measures.map(\.id)
            try assertSingleOpening(chart)

            XCTAssertTrue(chart.adoptPaperMeasureLayout([[ids[0]: 0...0.5, ids[1]: 0.5...1]]))

            XCTAssertTrue(chart.usesPaperMeasureLayout)
            XCTAssertEqual(chart.measures.first?.leadingBarlineOverride, .single)
            XCTAssertEqual(chart.measures.first?.paperLayout?.leadingBarline, .single)
            XCTAssertEqual(chart.measures.map(\.barlineAfter), [.double, .final])
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents), original.measures.flatMap(\.chordEvents))
            assertSourcePayload(chart, matches: original)
            try assertSingleOpening(chart)
            let reopened = try repositoryReopen(chart)
            XCTAssertEqual(reopened.measures.first?.paperLayout?.leadingBarline, .single)
            try assertSingleOpening(reopened)
        }
    }

    func testSimpleSplitKeepsSingleSourceOpeningOnlyOnTheLeftCopy() throws {
        for adoptsPaper in [false, true] {
            var chart = try importedChart(style: .simpleChordSheet, cells: ["C G7"], trailing: [.final])
            if adoptsPaper { try adoptSingleMeasure(&chart) }
            let original = chart
            let leftID = try XCTUnwrap(chart.measures.first?.id)

            let rightID = try XCTUnwrap(chart.splitSimpleChordMeasure(leftID, atFraction: 0.5))

            // Simple's existing unpinned-positioning path canonicalizes the
            // imported slash fallback to quarter durations when it splits.
            try assertSplitBoundary(chart, leftID: leftID, rightID: rightID,
                expectedTrailing: .final, original: original, expectedDurations: [.quarter, .quarter])
        }
    }

    func testCommittedRhythmSplitKeepsSingleSourceOpeningOnlyOnTheLeftCopy() throws {
        for adoptsPaper in [false, true] {
            var chart = try importedChart(style: .rhythmSectionSheet, cells: ["C G7"], trailing: [.final])
            if adoptsPaper { try adoptSingleMeasure(&chart) }
            let original = chart
            let leftID = try XCTUnwrap(chart.measures.first?.id)
            XCTAssertEqual(chart.measures.first?.authoringState, .committed)

            let rightID = try XCTUnwrap(chart.splitCommittedRhythmSectionMeasure(leftID,
                atFraction: 0.5, sourceWidth: 240))

            try assertSplitBoundary(chart, leftID: leftID, rightID: rightID,
                expectedTrailing: .final, original: original)
        }
    }

    func testOpenRhythmSplitKeepsSingleSourceOpeningOnlyOnTheLeftCopy() throws {
        for adoptsPaper in [false, true] {
            var chart = try importedChart(style: .rhythmSectionSheet, cells: ["C G7"], trailing: [.single])
            chart.systems[0].measures[0].authoringState = .open
            if adoptsPaper { try adoptSingleMeasure(&chart) }
            let original = chart
            let leftID = try XCTUnwrap(chart.measures.first?.id)

            let rightID = try XCTUnwrap(chart.splitOpenRhythmSectionMeasure(leftID, atFraction: 0.5))

            XCTAssertEqual(chart.measure(id: leftID)?.authoringState, .committed)
            XCTAssertEqual(chart.measure(id: rightID)?.authoringState, .open)
            try assertSplitBoundary(chart, leftID: leftID, rightID: rightID,
                expectedTrailing: .single, original: original)
        }
    }

    func testJoiningKeepsLeftSourceOpeningAndRightClosingBoundaryInBothStyles() throws {
        for style in styles {
            for adoptsPaper in [false, true] {
                var chart = try importedChart(style: style, cells: ["C", "G7"], trailing: [.single, .final])
                let ids = chart.measures.map(\.id)
                if adoptsPaper {
                    XCTAssertTrue(chart.adoptPaperMeasureLayout([[ids[0]: 0...0.5, ids[1]: 0.5...1]]))
                }
                let original = chart
                XCTAssertNil(chart.measure(id: ids[1])?.leadingBarlineOverride)

                XCTAssertTrue(chart.joinMeasure(after: ids[0], sourceMeasureWidths: [ids[0]: 120, ids[1]: 120]))

                XCTAssertEqual(chart.measures.map(\.id), [ids[0]])
                XCTAssertEqual(chart.measures.first?.leadingBarlineOverride, .single)
                XCTAssertEqual(chart.measures.first?.barlineAfter, .final)
                if adoptsPaper {
                    XCTAssertEqual(chart.measures.first?.paperLayout?.leadingBarline, .single)
                    XCTAssertEqual(chart.measures.first?.paperLayout?.startFraction, 0)
                    XCTAssertEqual(chart.measures.first?.paperLayout?.endFraction, 1)
                }
                assertSourcePayload(chart, matches: original)
                try assertSingleOpening(chart)
                let reopened = try repositoryReopen(chart)
                XCTAssertEqual(reopened.measures.first?.leadingBarlineOverride, .single)
                XCTAssertEqual(reopened.measures.first?.barlineAfter, .final)
                try assertSingleOpening(reopened)
            }
        }
    }

    private func importedChart(style: ChartLayoutStyle, cells: [String], trailing: [BarlineType]) throws -> Chart {
        var draft = PDFEditableChartDraft(title: "Synthetic source boundary lifecycle", rows: [cells])
        draft.layoutStyle = style
        draft.drawnBarlineRows = [0]
        draft.importedMeasureBarlines = cells.indices.map { index in
            PDFImportedMeasureBarlines(location: .init(rowIndex: 0, measureIndex: index),
                leading: index == 0 ? .single : nil, trailing: trailing[index])
        }
        var chart = try draft.makeChart(sourcePDFLibraryItemID: UUID())
        chart.pageHandwrittenHeaderData = Data([0x12, 0x34, 0x56])
        chart.pageHandwrittenChordData = Data([0x67, 0x89, 0xAB])
        for systemIndex in chart.systems.indices {
            for measureIndex in chart.systems[systemIndex].measures.indices {
                for chordIndex in chart.systems[systemIndex].measures[measureIndex].chordEvents.indices {
                    chart.systems[systemIndex].measures[measureIndex].chordEvents[chordIndex].sourceInkData =
                        Data([0x31, UInt8(chordIndex), 0x75])
                    chart.systems[systemIndex].measures[measureIndex].chordEvents[chordIndex].sourceCandidateSignature = ["synthetic"]
                    chart.systems[systemIndex].measures[measureIndex].chordEvents[chordIndex].sourceRecognitionPipelineVersion = "boundary-lifecycle-fixture"
                }
            }
        }
        return chart
    }

    private func adoptSingleMeasure(_ chart: inout Chart) throws {
        let id = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertTrue(chart.adoptPaperMeasureLayout([[id: 0...1]]))
    }

    private func assertSplitBoundary(_ chart: Chart, leftID: UUID, rightID: UUID,
        expectedTrailing: BarlineType, original: Chart, expectedDurations: [RhythmValue]? = nil,
        file: StaticString = #filePath, line: UInt = #line) throws {
        let left = try XCTUnwrap(chart.measure(id: leftID), file: file, line: line)
        let right = try XCTUnwrap(chart.measure(id: rightID), file: file, line: line)
        XCTAssertEqual(chart.measures.map(\.id), [leftID, rightID], file: file, line: line)
        XCTAssertEqual(left.leadingBarlineOverride, .single, file: file, line: line)
        XCTAssertNil(right.leadingBarlineOverride,
            "A new interior measure must not inherit the source row's opening override", file: file, line: line)
        XCTAssertEqual(left.barlineAfter, .single, file: file, line: line)
        XCTAssertEqual(right.barlineAfter, expectedTrailing, file: file, line: line)
        if chart.usesPaperMeasureLayout {
            XCTAssertEqual(left.paperLayout?.leadingBarline, .single, file: file, line: line)
            XCTAssertEqual(right.paperLayout?.leadingBarline, .single, file: file, line: line)
        }
        assertSourcePayload(chart, matches: original, expectedDurations: expectedDurations, file: file, line: line)
        try assertSingleOpening(chart, file: file, line: line)
        let reopened = try repositoryReopen(chart, file: file, line: line)
        XCTAssertEqual(reopened.measure(id: leftID)?.leadingBarlineOverride, .single, file: file, line: line)
        XCTAssertNil(reopened.measure(id: rightID)?.leadingBarlineOverride, file: file, line: line)
        try assertSingleOpening(reopened, file: file, line: line)
    }

    private func assertSourcePayload(_ chart: Chart, matches original: Chart,
        expectedDurations: [RhythmValue]? = nil,
        file: StaticString = #filePath, line: UInt = #line) {
        let actual = chart.measures.flatMap(\.chordEvents)
        let expected = original.measures.flatMap(\.chordEvents)
        XCTAssertEqual(actual.map(\.id), expected.map(\.id), file: file, line: line)
        XCTAssertEqual(actual.map(\.symbol), expected.map(\.symbol), file: file, line: line)
        XCTAssertEqual(actual.map(\.rawInput), expected.map(\.rawInput), file: file, line: line)
        XCTAssertEqual(actual.map(\.duration), expectedDurations ?? expected.map(\.duration), file: file, line: line)
        XCTAssertEqual(actual.map(\.tieOut), expected.map(\.tieOut), file: file, line: line)
        XCTAssertEqual(actual.map(\.hitStyle), expected.map(\.hitStyle), file: file, line: line)
        XCTAssertEqual(actual.map(\.sourceInkData), expected.map(\.sourceInkData), file: file, line: line)
        XCTAssertEqual(actual.map(\.sourceCandidateSignature), expected.map(\.sourceCandidateSignature), file: file, line: line)
        XCTAssertEqual(actual.map(\.sourceRecognitionPipelineVersion), expected.map(\.sourceRecognitionPipelineVersion), file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationData, original.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenChordData, original.pageHandwrittenChordData, file: file, line: line)
        XCTAssertEqual(chart.sourcePDFLibraryItemID, original.sourcePDFLibraryItemID, file: file, line: line)
    }

    private func assertSingleOpening(_ chart: Chart, file: StaticString = #filePath, line: UInt = #line) throws {
        let firstID = try XCTUnwrap(chart.measures.first?.id, file: file, line: line)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 932, height: 1_100))
        let rendered = try XCTUnwrap(layout.systems.flatMap(\.measures).first { $0.sourceMeasureID == firstID },
            file: file, line: line)
        XCTAssertEqual(rendered.leadingBarline, .single, file: file, line: line)
    }

    private func repositoryReopen(_ chart: Chart, file: StaticString = #filePath, line: UInt = #line) throws -> Chart {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = FileChartRepository(url: directory.appendingPathComponent("library-state.json"))
        try repository.saveSnapshot(ChartLibrarySnapshot(charts: [chart], selectedChartID: chart.id, entitlements: .free))
        let snapshot = try XCTUnwrap(repository.loadSnapshot(), file: file, line: line)
        XCTAssertEqual(snapshot.selectedChartID, chart.id, file: file, line: line)
        let restored = try XCTUnwrap(snapshot.charts.first, file: file, line: line)
        XCTAssertEqual(restored, chart, file: file, line: line)
        assertSourcePayload(restored, matches: chart, file: file, line: line)
        return restored
    }
}
