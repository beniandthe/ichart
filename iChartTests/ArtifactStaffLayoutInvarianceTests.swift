import CoreGraphics
import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

final class ArtifactStaffLayoutInvarianceTests: XCTestCase {
    private struct Configuration {
        var style: ChartLayoutStyle
        var paper: Bool
        var density: StaffSystemDensity
        var readability: NotationReadabilityPreset
    }

    private var configurations: [Configuration] {
        [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet].flatMap { style in
            [false, true].flatMap { paper in
                StaffSystemDensity.allCases.flatMap { density in
                    NotationReadabilityPreset.allCases.map {
                        Configuration(style: style, paper: paper, density: density, readability: $0)
                    }
                }
            }
        }
    }

    func testCreatingEndingOnFirstMiddleAndContinuationRowsKeepsEverySystemFixed() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            for start in [0, 6, 14] {
                var chart = original
                let id = try XCTUnwrap(chart.addEndingSpan(.ending1,
                    startMeasureID: chart.measures[start].id, endMeasureID: chart.measures[start + 1].id))
                try assertFixed(chart, original: original, baseline: baseline)
                XCTAssertTrue(plan(chart).systems.flatMap(\.endingLayouts).contains { $0.roadmapObjectID == id })
            }
        }
    }

    func testEndingEditMoveResizeResetAndRemovalNeverFeedSystemLayout() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            var chart = original
            let ids = chart.measures.map(\.id)
            let id = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[6], endMeasureID: ids[7]))
            let index = try XCTUnwrap(chart.roadmapObjects.firstIndex { $0.id == id })
            let source = Data("synthetic-ending-source".utf8)
            chart.roadmapObjects[index].sourceInkData = source
            try assertFixed(chart, original: original, baseline: baseline)
            XCTAssertTrue(chart.updateEndingDetails(id, startMeasureID: ids[6], endMeasureID: ids[9],
                displayText: "First, third and fifth passes; continue into the following section", endStyle: .open))
            try assertFixed(chart, original: original, baseline: baseline)
            XCTAssertTrue(chart.updateEndingSpan(id, startMeasureID: ids[12], endMeasureID: ids[15]))
            try assertFixed(chart, original: original, baseline: baseline)
            for offset in [-72.0, 72, 0] {
                XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(id, to: offset))
                try assertFixed(chart, original: original, baseline: baseline)
                XCTAssertEqual(chart.roadmapObject(id: id)?.sourceInkData, source)
            }
            XCTAssertTrue(chart.deleteRoadmapObject(id))
            try assertFixed(chart, original: original, baseline: baseline)
        }
    }

    func testOverlappingAndContinuingEndingLanesDoNotChangeStaffOrPageOwnership() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            var chart = original
            let ids = chart.measures.map(\.id)
            let first = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: ids[0], endMeasureID: ids[15],
                displayText: "First time through the complete passage", endStyle: .open))
            let second = try XCTUnwrap(chart.addEndingSpan(.ending2, startMeasureID: ids[0], endMeasureID: ids[9],
                displayText: "Second and remaining times", endStyle: .closed))
            try assertFixed(chart, original: original, baseline: baseline)
            XCTAssertGreaterThan(plan(chart).systems.flatMap(\.endingLayouts).filter { $0.roadmapObjectID == first }.count, 1)
            XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(second, to: -72))
            try assertFixed(chart, original: original, baseline: baseline)
            XCTAssertTrue(chart.deleteRoadmapObject(first))
            try assertFixed(chart, original: original, baseline: baseline)
        }
    }

    func testSectionAndRehearsalLabelLifecycleDoesNotReserveMusicalSpace() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            for type in SectionLabelType.allCases {
                var chart = original
                let owner = chart.measures[6].id
                let id = UUID()
                chart.sectionLabels.append(SectionLabel(id: id, text: "Verse", type: type,
                    anchorMeasureID: owner, anchorSystemID: chart.systems[3].id, rawInput: "Verse"))
                try assertFixed(chart, original: original, baseline: baseline)
                chart.sectionLabels[0].text = "A much longer rehearsal or section label"
                chart.sectionLabels[0].anchorMeasureID = chart.measures[14].id
                chart.sectionLabels[0].anchorSystemID = chart.systems[7].id
                try assertFixed(chart, original: original, baseline: baseline)
                chart.sectionLabels.removeAll { $0.id == id }
                try assertFixed(chart, original: original, baseline: baseline)
            }
        }
    }

    func testLegacyRoadmapTextCannotDisplaceAnEndingOrSystem() throws {
        for configuration in configurations {
            var original = try fixture(configuration)
            _ = try XCTUnwrap(original.addEndingSpan(.ending1, startMeasureID: original.measures[0].id,
                endMeasureID: original.measures[3].id, displayText: "First and third times", endStyle: .open))
            let baseline = plan(original)
            var chart = original
            chart.addRoadmapObject(.vampCount, displayText: "Vamp until cue")
            try assertFixed(chart, original: original, baseline: baseline)
            let index = try XCTUnwrap(chart.roadmapObjects.firstIndex { $0.type == .vampCount })
            chart.roadmapObjects[index].displayText = "Vamp until the conductor gives the final cue"
            chart.roadmapObjects[index].startMeasureID = chart.measures[6].id
            chart.roadmapObjects[index].anchorSystemID = chart.systems[3].id
            try assertFixed(chart, original: original, baseline: baseline)
            XCTAssertTrue(chart.deleteRoadmapObject(chart.roadmapObjects[index].id))
            try assertFixed(chart, original: original, baseline: baseline)
        }
    }

    func testRepeatLifecycleAndWingSizesLeaveStaffSystemsFixedWithLocalChordSafetyPadding() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            var chart = original
            let ids = chart.measures.map(\.id)
            let id = try XCTUnwrap(chart.addRepeatSpan(startMeasureID: ids[0], endMeasureID: ids[7]))
            try assertFixed(chart, original: original, baseline: baseline, allowsLocalRepeatPadding: true)
            chart.setRepeatWings(true)
            try assertFixed(chart, original: original, baseline: baseline, allowsLocalRepeatPadding: true)
            XCTAssertTrue(chart.updateRepeatSpan(id, startMeasureID: ids[6], endMeasureID: ids[15]))
            try assertFixed(chart, original: original, baseline: baseline, allowsLocalRepeatPadding: true)
            chart.setRepeatWings(false)
            try assertFixed(chart, original: original, baseline: baseline, allowsLocalRepeatPadding: true)
            XCTAssertTrue(chart.deleteRoadmapObject(id))
            try assertFixed(chart, original: original, baseline: baseline, allowsLocalRepeatPadding: true)
        }
    }

    func testAttachedArticulationsRemainVisualOnlyThroughReopen() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            var chart = original
            let owner = chart.measures[6]
            let chord = try XCTUnwrap(owner.chordEvents.first)
            let markID = UUID()
            let source = inkData()
            chart.freeInkArticulations.append(FreeInkArticulation(id: markID, kind: .fermata,
                measureID: owner.id, sourceInkData: source,
                attachment: .chord(id: chord.id)))
            try assertFixed(chart, original: original, baseline: baseline)
            chart.freeInkArticulations[0].attachment = .staff(xFraction: 0.8, yFraction: -5)
            try assertFixed(chart, original: original, baseline: baseline)
            XCTAssertEqual(chart.freeInkArticulations[0].sourceInkData, source)
            chart.freeInkArticulations.removeAll { $0.id == markID }
            try assertFixed(chart, original: original, baseline: baseline)
        }
    }

    func testExplicitCustomSpacingAndSystemBreakCommandsStillChangeLayout() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let configuration = Configuration(style: style, paper: paper, density: .standard, readability: .standard)
                var chart = try fixture(configuration)
                let before = plan(chart)
                chart.setCustomSystemSpacingScale(1.0)
                XCTAssertEqual(chart.customSystemSpacingScale, 1.0)
                let expanded = plan(chart)
                XCTAssertNotEqual(expanded.systems.map(\.frame), before.systems.map(\.frame))
                let owner = chart.measures[1].id
                XCTAssertTrue(chart.insertSystemBreak(before: owner))
                XCTAssertNotEqual(plan(chart).systems.map { $0.measures.compactMap(\.sourceMeasureID) },
                    expanded.systems.map { $0.measures.compactMap(\.sourceMeasureID) })
            }
        }
    }

    func testChordAdditionDisplaySizeResetAndRemovalCannotMoveStaffSystems() throws {
        for configuration in configurations {
            let original = try fixture(configuration)
            let baseline = plan(original)
            var chart = original
            let owner = chart.measures[6].id
            let existingID = try XCTUnwrap(chart.measure(id: owner)?.chordEvents.first?.id)
            for scale in [0.25, 4.0, 1.0] {
                XCTAssertNotNil(chart.setChordEventManualDisplayScale(scale, for: existingID))
                try assertContentEditFixed(chart, original: original, baseline: baseline)
            }
            let added = try XCTUnwrap(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("F7"),
                rawInput: "F7", to: owner, atFraction: 0.8, sourceInkData: inkData(), sourceCandidateSignature: ["F7"]))
            try assertContentEditFixed(chart, original: original, baseline: baseline)
            XCTAssertTrue(chart.deleteChordEvent(added))
            try assertContentEditFixed(chart, original: original, baseline: baseline)
        }
    }

    func testRhythmNoteRestAndBeamChangesCannotFeedSystemHeightOrPagination() throws {
        for configuration in configurations where configuration.style == .rhythmSectionSheet {
            let original = try fixture(configuration)
            let baseline = plan(original)
            var chart = original
            let owner = chart.measures[6].id
            for values in [[RhythmValue.half, .half], Array(repeating: .sixteenth, count: 16), [.wholeRest]] {
                XCTAssertTrue(chart.setMeasureRhythmMap(values, for: owner))
                try assertContentEditFixed(chart, original: original, baseline: baseline)
            }
            XCTAssertTrue(chart.setMeasureRhythmMap(nil, for: owner))
            try assertContentEditFixed(chart, original: original, baseline: baseline)
        }
    }

    private func fixture(_ configuration: Configuration) throws -> Chart {
        var chart = Chart.blank(title: "Fixed systems with movable artifacts", measureCount: 16, layoutStyle: configuration.style)
        let source = chart.measures
        chart.systems = stride(from: 0, to: source.count, by: 2).enumerated().map { row, start in
            ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                startsNewPage: row == 6, measures: Array(source[start..<start + 2]))
        }
        if configuration.paper {
            XCTAssertTrue(chart.adoptPaperMeasureLayout(chart.systems.map { system in
                Dictionary(uniqueKeysWithValues: system.measures.enumerated().map { index, measure in
                    (measure.id, Double(index) / 2...Double(index + 1) / 2)
                })
            }))
        }
        chart.setStaffSystemDensity(configuration.density)
        chart.setNotationReadability(configuration.readability)
        let sourceInk = inkData()
        for id in chart.measures.map(\.id) {
            if configuration.style == .rhythmSectionSheet {
                XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: id))
            }
            for (name, fraction) in [("Cmaj7", 0.05), ("G7", 0.55)] {
                XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(name), rawInput: name,
                    to: id, atFraction: fraction, sourceInkData: sourceInk, sourceCandidateSignature: [name]))
            }
        }
        let baseline = plan(chart)
        let first = try XCTUnwrap(baseline.systems.first?.measures.first)
        let anchor = try XCTUnwrap(PersistentInkMeasureAnchor(measureID: chart.measures[0].id, frame: first.staffFrame))
        chart.pageHandwrittenNotationData = sourceInk
        chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(
            width: 932, height: Double(baseline.pageBounds.height), measureAnchors: [anchor])
        return chart
    }

    private func inkData() -> Data {
        #if canImport(UIKit) && canImport(PencilKit)
        let points = [CGPoint(x: 180, y: 280), CGPoint(x: 190, y: 285), CGPoint(x: 200, y: 280)]
        let controls = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 0.7, azimuth: 0, altitude: .pi / 2)
        }
        let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: controls, creationDate: Date(timeIntervalSince1970: 0)))])
        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(drawing),
            "The fixture must begin with persistent ink, before the exact source-byte ledger is frozen")
        let data = drawing.dataRepresentation()
        XCTAssertEqual(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(data), data)
        return data
        #else
        return Data("synthetic-local-ink-ledger".utf8)
        #endif
    }

    private func plan(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 932, height: 1100))
    }

    private func assertFixed(_ chart: Chart, original: Chart, baseline: LeadSheetPageLayout,
                             allowsLocalRepeatPadding: Bool = false,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let after = plan(chart)
        assertMusicGeometry(after, baseline, chart: chart, allowsLocalRepeatPadding: allowsLocalRepeatPadding,
            file: file, line: line)
        XCTAssertEqual(chart.systems.map(\.id), original.systems.map(\.id), file: file, line: line)
        XCTAssertEqual(chart.measures.map(\.id), original.measures.map(\.id), file: file, line: line)
        XCTAssertEqual(chart.measures.map(\.chordEvents), original.measures.map(\.chordEvents), file: file, line: line)
        XCTAssertEqual(chart.measures.map(\.rhythmMap), original.measures.map(\.rhythmMap), file: file, line: line)
        XCTAssertEqual(chart.measures.map(\.pitchedNoteEvents), original.measures.map(\.pitchedNoteEvents), file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationData, original.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, original.pageHandwrittenNotationCoordinateSpace, file: file, line: line)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
        XCTAssertEqual(reopened.cueTexts, chart.cueTexts, file: file, line: line)
        XCTAssertEqual(reopened.roadmapObjects, chart.roadmapObjects, file: file, line: line)
        XCTAssertEqual(reopened.sectionLabels, chart.sectionLabels, file: file, line: line)
        XCTAssertEqual(reopened.freeInkArticulations, chart.freeInkArticulations, file: file, line: line)
        XCTAssertEqual(reopened.freehandSymbols, chart.freehandSymbols, file: file, line: line)
        XCTAssertEqual(reopened.pageHandwrittenNotationData, chart.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, chart.pageHandwrittenNotationCoordinateSpace, file: file, line: line)
        assertMusicGeometry(plan(reopened), baseline, chart: reopened, allowsLocalRepeatPadding: allowsLocalRepeatPadding,
            file: file, line: line)
    }

    private func assertMusicGeometry(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout, chart: Chart,
                                     allowsLocalRepeatPadding: Bool = false,
                                     file: StaticString, line: UInt) {
        assertStaffGeometry(actual, expected, allowsLocalRepeatPadding: allowsLocalRepeatPadding, file: file, line: line)
        let a = actual.systems.flatMap(\.measures)
        let e = expected.systems.flatMap(\.measures)
        if !allowsLocalRepeatPadding {
            XCTAssertEqual(a.map(\.chordLayouts), e.map(\.chordLayouts), file: file, line: line)
        }
        XCTAssertEqual(a.map { $0.noteLayouts.map { $0.paintedBounds(for: chart) } },
            e.map { $0.noteLayouts.map { $0.paintedBounds(for: chart) } }, file: file, line: line)
    }

    private func assertContentEditFixed(_ chart: Chart, original: Chart, baseline: LeadSheetPageLayout,
                                        file: StaticString = #filePath, line: UInt = #line) throws {
        assertStaffGeometry(plan(chart), baseline, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationData, original.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(chart.pageHandwrittenNotationCoordinateSpace, original.pageHandwrittenNotationCoordinateSpace, file: file, line: line)
        for event in original.measures.flatMap(\.chordEvents) {
            XCTAssertEqual(chart.chordEvent(id: event.id)?.sourceInkData, event.sourceInkData, file: file, line: line)
        }
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
        assertStaffGeometry(plan(reopened), baseline, file: file, line: line)
        XCTAssertEqual(reopened.measures, chart.measures, file: file, line: line)
        XCTAssertEqual(reopened.pageHandwrittenNotationData, chart.pageHandwrittenNotationData, file: file, line: line)
        XCTAssertEqual(reopened.pageHandwrittenNotationCoordinateSpace, chart.pageHandwrittenNotationCoordinateSpace, file: file, line: line)
    }

    private func assertStaffGeometry(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout,
                                     allowsLocalRepeatPadding: Bool = false,
                                     file: StaticString, line: UInt) {
        // Packed layout UUIDs are ephemeral. Paper ownership is the ordered
        // persistent measure-ID ledger on each real page, including blanks.
        func ownership(_ layout: LeadSheetPageLayout) -> [[UUID]] {
            layout.pages.map { page in
                layout.systems.filter { page.systemIDs.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID)
            }
        }
        XCTAssertEqual(ownership(actual), ownership(expected), file: file, line: line)
        XCTAssertEqual(actual.pages.map(\.frame), expected.pages.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.pages.map(\.includesHeader), expected.pages.map(\.includesHeader), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        let a = actual.systems.flatMap(\.measures)
        let e = expected.systems.flatMap(\.measures)
        XCTAssertEqual(a.compactMap(\.sourceMeasureID), e.compactMap(\.sourceMeasureID), file: file, line: line)
        XCTAssertEqual(a.map(\.staffFrame), e.map(\.staffFrame), file: file, line: line)
        if allowsLocalRepeatPadding {
            // Repeat dots may reserve horizontal room inside a measure. That
            // local safety padding must never change vertical writing geometry.
            XCTAssertEqual(a.map { $0.chordBandFrame.minY }, e.map { $0.chordBandFrame.minY }, file: file, line: line)
            XCTAssertEqual(a.map { $0.chordBandFrame.height }, e.map { $0.chordBandFrame.height }, file: file, line: line)
            XCTAssertEqual(a.map { $0.chordWritingFrame.minY }, e.map { $0.chordWritingFrame.minY }, file: file, line: line)
            XCTAssertEqual(a.map { $0.chordWritingFrame.height }, e.map { $0.chordWritingFrame.height }, file: file, line: line)
        } else {
            XCTAssertEqual(a.map(\.chordBandFrame), e.map(\.chordBandFrame), file: file, line: line)
            XCTAssertEqual(a.map(\.chordWritingFrame), e.map(\.chordWritingFrame), file: file, line: line)
        }
    }
}
