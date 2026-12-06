import CoreGraphics
import Foundation
import XCTest
@testable import iChart

final class DecorativeAnnotationStaffInvarianceTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testAddingFormMarkersOnFirstMiddleAndContinuationRowsDoesNotMoveMusic() throws {
        for style in styles {
            for paper in [false, true] {
                for density in [StaffSystemDensity.standard, .dense] {
                    let chart = try fixture(style, paper: paper, density: density)
                    let before = plan(chart)
                    XCTAssertGreaterThan(before.pages.count, 1)
                    let continuationPage = try XCTUnwrap(before.pages.last)
                    XCTAssertFalse(continuationPage.includesHeader)
                    XCTAssertTrue(before.systems.contains {
                        continuationPage.systemIDs.contains($0.id)
                            && $0.measures.contains { $0.sourceMeasureID == chart.measures[30].id }
                    })
                    for owner in [chart.measures[0].id, chart.measures[12].id, chart.measures[30].id] {
                        for type in [RoadmapType.dc, .segno] {
                            var added = chart
                            let id = try XCTUnwrap(added.addPointRoadmapMarker(type, anchorMeasureID: owner))
                            let after = plan(added)
                            assertFixedMusic(after, before, chart: chart)
                            XCTAssertEqual(try marker(id, in: after).anchorMeasureID, owner)
                            XCTAssertEqual(added.measures.map(\.chordEvents), chart.measures.map(\.chordEvents))
                        }
                    }
                }
            }
        }
    }

    func testMovingAndResizingFormMarkersCannotReserveStaffOrPageSpace() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, density: .dense)
                let owners = [chart.measures[0].id, chart.measures[12].id, chart.measures[30].id]
                let ids = try owners.map { try XCTUnwrap(chart.addPointRoadmapMarker(.dc, anchorMeasureID: $0)) }
                let before = plan(chart)
                for id in ids {
                    for offset in [-72.0, 72.0] {
                        var moved = chart
                        XCTAssertTrue(moved.setRoadmapAnnotationVerticalOffset(id, to: offset))
                        XCTAssertTrue(moved.resizePointRoadmapMarker(id, byScaleDelta: 0.5))
                        let after = plan(moved)
                        assertFixedMusic(after, before, chart: chart)
                        let old = try marker(id, in: before)
                        let new = try marker(id, in: after)
                        XCTAssertEqual(new.anchorMeasureID, old.anchorMeasureID)
                        XCTAssertNotEqual(new.frame, old.frame)
                        let reopened = try reopen(moved)
                        assertFixedMusic(plan(reopened), before, chart: chart)
                        XCTAssertEqual(reopened.roadmapObject(id: id), moved.roadmapObject(id: id))
                        XCTAssertEqual(reopened.measures, moved.measures)
                    }
                }
            }
        }
    }

    func testAddingAndEditingAboveBelowMultilineCuesDoesNotMoveMusic() throws {
        for style in styles {
            for paper in [false, true] {
                let chart = try fixture(style, paper: paper, density: .standard)
                let before = plan(chart)
                for owner in [chart.measures[0].id, chart.measures[12].id, chart.measures[30].id] {
                    for position in [CuePosition.above, .below] {
                        var edited = chart
                        let id = try XCTUnwrap(edited.addCueText("Quiet", anchorMeasureID: owner, position: position))
                        assertFixedMusic(plan(edited), before, chart: chart)
                        XCTAssertTrue(edited.updateCueText(id,
                            text: "First line\nSecond line\nThird line\nFourth line\nFifth line",
                            scale: CueText.maximumScale, emphasis: .strong))
                        let enlarged = plan(edited)
                        assertFixedMusic(enlarged, before, chart: chart)
                        XCTAssertEqual(edited.cueText(id: id)?.anchorMeasureID, owner)
                        XCTAssertGreaterThan(try cue(id, in: enlarged).frame.height, 40)
                        let reopened = try reopen(edited)
                        assertFixedMusic(plan(reopened), before, chart: chart)
                        XCTAssertEqual(reopened.cueText(id: id), edited.cueText(id: id))
                    }
                }
            }
        }
    }

    func testCueOffsetsAndCrossRowAttachmentCannotMoveMusic() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, density: .dense)
                let owners = [chart.measures[0].id, chart.measures[12].id, chart.measures[30].id]
                let id = try XCTUnwrap(chart.addCueText("One\nTwo\nThree", anchorMeasureID: owners[0], position: .above))
                let before = plan(chart)
                for owner in owners {
                    for offset in [-10_000.0, -180, 180, 10_000] {
                        var moved = chart
                        let placement = CueTextHorizontalPlacement(region: .measure, fraction: 0.4, wrapWidth: 115)
                        XCTAssertTrue(moved.moveCueText(id, to: owner, atFraction: 0.4,
                            horizontalPlacement: placement, manualVerticalOffset: offset))
                        let after = plan(moved)
                        assertFixedMusic(after, before, chart: chart)
                        XCTAssertEqual(moved.cueText(id: id)?.anchorMeasureID, owner)
                        let renderedOwner = try XCTUnwrap(after.systems.flatMap(\.measures).first {
                            $0.sourceMeasureID == owner && $0.cueTextLayouts.contains { $0.id == id }
                        })
                        XCTAssertEqual(renderedOwner.sourceMeasureID, owner)
                        let reopened = try reopen(moved)
                        assertFixedMusic(plan(reopened), before, chart: chart)
                        XCTAssertEqual(try cue(id, in: plan(reopened)), try cue(id, in: after))
                        XCTAssertEqual(reopened.measures.map(\.chordEvents), chart.measures.map(\.chordEvents))
                    }
                }
            }
        }
    }

    func testAddingDecorationsCannotChangeExistingMusicalEndingReserve() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, density: .close)
                let owner = chart.measures[6].id
                let endingID = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: owner,
                    endMeasureID: chart.measures[7].id, displayText: "First and third times", endStyle: .open))
                let before = plan(chart)
                XCTAssertFalse(before.systems.flatMap(\.endingLayouts).filter { $0.roadmapObjectID == endingID }.isEmpty)
                let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.dcAlFine, anchorMeasureID: owner))
                XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: 72))
                _ = try XCTUnwrap(chart.addCueText("Hold\nThen release", anchorMeasureID: owner, position: .above))
                let after = plan(chart)
                assertFixedMusic(after, before, chart: chart)
                XCTAssertEqual(after.systems.flatMap(\.endingLayouts), before.systems.flatMap(\.endingLayouts),
                    "A manually moved form cannot displace the musical ending")
                XCTAssertEqual(chart.roadmapObject(id: endingID)?.displayText, "First and third times")
                XCTAssertEqual(chart.roadmapObject(id: endingID)?.endingEndStyle, .open)
            }
        }
    }

    func testPerformanceReadabilityAndRepeatWingsIgnoreDecorativeMarkerMetrics() throws {
        for style in styles {
            for paper in [false, true] {
                for wings in [false, true] {
                    var chart = try fixture(style, paper: paper, density: .dense)
                    chart.setNotationReadability(.performance)
                    chart.setRepeatWings(wings)
                    let before = plan(chart)
                    let owner = chart.measures[6].id
                    let id = try XCTUnwrap(chart.addPointRoadmapMarker(.segno, anchorMeasureID: owner))
                    XCTAssertTrue(chart.resizePointRoadmapMarker(id, byScaleDelta: 0.5))
                    XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(id, to: -72))
                    _ = try XCTUnwrap(chart.addCueText("Large\nReadable\nCue", anchorMeasureID: owner, position: .above))
                    assertFixedMusic(plan(chart), before, chart: chart)
                    assertFixedMusic(plan(try reopen(chart)), before, chart: chart)
                }
            }
        }
    }

    func testDecorationsStayOnTheirOwningPaperWithoutMovingItsSystems() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, density: .dense)
                let before = plan(chart)
                let continuation = try XCTUnwrap(before.pages.last)
                XCTAssertFalse(continuation.includesHeader)
                let continuationSystem = try XCTUnwrap(before.systems.first { continuation.systemIDs.contains($0.id) })
                let continuationOwner = try XCTUnwrap(continuationSystem.measures.first?.sourceMeasureID)
                let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.dc, anchorMeasureID: continuationOwner))
                XCTAssertTrue(chart.setRoadmapAnnotationVerticalOffset(markerID, to: -72))
                let firstPage = try XCTUnwrap(before.pages.first)
                let pageEndSystem = try XCTUnwrap(before.systems.last { firstPage.systemIDs.contains($0.id) })
                let pageEndOwner = try XCTUnwrap(pageEndSystem.measures.last?.sourceMeasureID)
                let longText = (1...20).map { "Line \($0)" }.joined(separator: "\n")
                let cueID = try XCTUnwrap(chart.addCueText(longText, anchorMeasureID: pageEndOwner, position: .below))
                let after = plan(chart)
                assertFixedMusic(after, before, chart: chart)
                let form = LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: try marker(markerID, in: after))
                XCTAssertGreaterThanOrEqual(form.minY, continuation.frame.minY + 4 - 0.0001)
                XCTAssertLessThanOrEqual(form.maxY, continuation.frame.maxY - 54 + 0.0001)
                let text = try cue(cueID, in: after).frame
                XCTAssertGreaterThanOrEqual(text.minY, firstPage.frame.minY + 4 - 0.0001)
                XCTAssertLessThanOrEqual(text.maxY, firstPage.frame.maxY - 54 + 0.0001)
                XCTAssertEqual(chart.cueText(id: cueID)?.anchorMeasureID, pageEndOwner)
                assertFixedMusic(plan(try reopen(chart)), before, chart: chart)
            }
        }
    }

    func testCueBoldItalicAlignmentAndFontChangesCannotMoveMusic() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, density: .dense)
                let owner = chart.measures[6].id
                let id = try XCTUnwrap(chart.addCueText("Short line\nA longer second line", anchorMeasureID: owner, position: .above))
                let before = plan(chart)
                for alignment in CueTextAlignment.allCases {
                    var edited = chart
                    let format = CueTextFormatting(isBold: true, isItalic: true, alignment: alignment)
                    XCTAssertTrue(edited.setCueTextFormatting(id, to: format))
                    edited.setTextFontOverride(.finaleJazz)
                    let after = plan(edited)
                    assertFixedMusic(after, before, chart: chart)
                    XCTAssertEqual(try cue(id, in: after).formatting, format)
                    let reopened = try reopen(edited)
                    XCTAssertEqual(reopened.cueText(id: id)?.formatting, format)
                    assertFixedMusic(plan(reopened), before, chart: chart)
                }
            }
        }
    }

    func testExplicitStaffSpacingCommandStillChangesSystemLayout() throws {
        for style in styles {
            for paper in [false, true] {
                var chart = try fixture(style, paper: paper, density: .standard)
                let before = plan(chart)
                chart.setCustomSystemSpacingScale(1.0)
                XCTAssertNotEqual(plan(chart).systems.map(\.frame), before.systems.map(\.frame))
                XCTAssertEqual(chart.customSystemSpacingScale, 1.0)
                XCTAssertEqual(chart.staffSystemDensity, .standard)
            }
        }
    }

    private func fixture(_ style: ChartLayoutStyle, paper: Bool, density: StaffSystemDensity) throws -> Chart {
        var chart = Chart.blank(title: "Decorations leave music fixed", measureCount: 32, layoutStyle: style)
        let source = chart.measures
        chart.systems = stride(from: 0, to: source.count, by: 2).enumerated().map { row, start in
            ChartSystem(id: UUID(), index: row, spacingMode: .automatic, lineBreakRule: .forced,
                measures: Array(source[start..<start + 2]))
        }
        if paper {
            XCTAssertTrue(chart.adoptPaperMeasureLayout(chart.systems.map { row in
                Dictionary(uniqueKeysWithValues: row.measures.enumerated().map { index, measure in
                    (measure.id, Double(index) / 2...Double(index + 1) / 2)
                })
            }))
        }
        chart.setStaffSystemDensity(density)
        for owner in chart.measures.map(\.id) {
            if style == .rhythmSectionSheet {
                XCTAssertTrue(chart.setMeasureRhythmMap([.quarter, .quarter, .quarter, .quarter], for: owner))
            }
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse("C7"), rawInput: "C7",
                to: owner, atFraction: 0, sourceInkData: Data([0x17, 0x39, 0x55]), sourceCandidateSignature: ["C7"]))
        }
        return chart
    }

    private func plan(_ chart: Chart) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 932, height: 1100))
    }

    private func cue(_ id: UUID, in layout: LeadSheetPageLayout) throws -> LeadSheetCueTextLayout {
        try XCTUnwrap(layout.systems.flatMap(\.measures).flatMap(\.cueTextLayouts).first { $0.id == id })
    }

    private func marker(_ id: UUID, in layout: LeadSheetPageLayout) throws -> LeadSheetRoadmapMarkerLayout {
        try XCTUnwrap(layout.systems.flatMap(\.roadmapMarkerLayouts).first { $0.roadmapObjectID == id })
    }

    private func reopen(_ chart: Chart) throws -> Chart {
        try ChartPersistenceCoders.decoder.decode(Chart.self, from: ChartPersistenceCoders.encoder.encode(chart))
    }

    private func assertFixedMusic(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout, chart: Chart,
                                  file: StaticString = #filePath, line: UInt = #line) {
        func paperOwnership(_ layout: LeadSheetPageLayout) -> [[UUID]] {
            layout.pages.map { page in
                layout.systems.filter { page.systemIDs.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID)
            }
        }
        XCTAssertEqual(actual.pages.map(\.frame), expected.pages.map(\.frame), file: file, line: line)
        XCTAssertEqual(paperOwnership(actual), paperOwnership(expected), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        let actualMeasures = actual.systems.flatMap(\.measures)
        let expectedMeasures = expected.systems.flatMap(\.measures)
        XCTAssertEqual(actualMeasures.compactMap(\.sourceMeasureID), expectedMeasures.compactMap(\.sourceMeasureID), file: file, line: line)
        XCTAssertEqual(actualMeasures.map(\.staffFrame), expectedMeasures.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(actualMeasures.map(\.chordWritingFrame), expectedMeasures.map(\.chordWritingFrame), file: file, line: line)
        XCTAssertEqual(actualMeasures.map(\.chordLayouts), expectedMeasures.map(\.chordLayouts), file: file, line: line)
        XCTAssertEqual(actualMeasures.map { $0.noteLayouts.map { $0.paintedBounds(for: chart) } },
            expectedMeasures.map { $0.noteLayouts.map { $0.paintedBounds(for: chart) } }, file: file, line: line)
    }
}
