import CoreGraphics
import Foundation
import XCTest
@testable import iChart

/// Historical source-geometry coverage for archives written before the compact
/// default. These tests explicitly request legacy resolution; ordinary editor
/// and export layout must use current compact-default resolution instead.
final class StaffSystemDensityTests: XCTestCase {
    func testHistoricalManualChordCompressionKeepsSystemsPaginationAndInkStableAtEveryDensity() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for density in StaffSystemDensity.allCases {
                var baselineChart = makeChart(style: style)
                baselineChart.setStaffSystemDensity(density)
                let measureID = baselineChart.measures[0].id
                let chordID = try XCTUnwrap(baselineChart.appendRecognizedChordEvent(
                    try ChordSymbolParser.parse("Dbmaj7(#11)/F#"), rawInput: "Dbmaj7(#11)/F#",
                    to: measureID, atFraction: 0.25
                ))
                let ink = Data([1, 2, 3, 4])
                baselineChart.pageHandwrittenNotationData = ink
                baselineChart.pageHandwrittenChordData = ink
                let before = pageLayout(baselineChart)
                let original = try XCTUnwrap(before.systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == chordID })
                // Packed layout system IDs are regenerated on every layout;
                // page membership must be compared by persistent measure IDs.
                func measureIDsByPage(_ layout: LeadSheetPageLayout) -> [[UUID]] {
                    let measuresBySystem = Dictionary(uniqueKeysWithValues: layout.systems.map {
                        ($0.id, $0.measures.compactMap(\.sourceMeasureID))
                    })
                    return layout.pages.map { page in
                        page.systemIDs.flatMap { measuresBySystem[$0] ?? [] }
                    }
                }
                for scale in [0.35, 0.65, 1.0] {
                    var resized = baselineChart
                    _ = resized.setChordEventManualHorizontalScale(scale, for: chordID)
                    let restored = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(resized))
                    let after = pageLayout(restored)
                    XCTAssertEqual(after.systems.map(\.frame), before.systems.map(\.frame))
                    XCTAssertEqual(after.systems.flatMap(\.measures).map(\.frame), before.systems.flatMap(\.measures).map(\.frame))
                    XCTAssertEqual(after.systems.flatMap(\.measures).map(\.staffFrame), before.systems.flatMap(\.measures).map(\.staffFrame))
                    XCTAssertEqual(measureIDsByPage(after), measureIDsByPage(before))
                    XCTAssertEqual(after.pageBounds, before.pageBounds)
                    XCTAssertEqual(restored.pageHandwrittenNotationData, ink)
                    XCTAssertEqual(restored.pageHandwrittenChordData, ink)
                    let chord = try XCTUnwrap(after.systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == chordID })
                    XCTAssertEqual(chord.naturalFrame, original.naturalFrame)
                    XCTAssertEqual(chord.frame.width, original.frame.width * CGFloat(scale), accuracy: 0.001)
                    XCTAssertEqual(chord.frame.height, original.frame.height, accuracy: 0.001)
                    XCTAssertEqual(chord.renderFontSize, original.renderFontSize)
                    XCTAssertEqual(chord.frame.midY, original.frame.midY, accuracy: 0.001)
                }
            }
        }
    }

    func testHistoricalDefaultMeasuredChordClearsStaffWithoutShrinkingAndCompressionKeepsItsHeightAndAnchor() throws {
        for font in ChartFontFamilyPreset.selectableCases {
            var chart = makeChart(style: .rhythmSectionSheet)
            chart.setMatchedFontFamily(font)
            chart.setStaffSystemDensity(.dense)
            let measureID = chart.measures[0].id
            let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Bb7"), rawInput: "Bb7", to: measureID, atFraction: 0.05
            ))
            let before = pageLayout(chart)
            let measure = try XCTUnwrap(before.systems.first?.measures.first)
            let original = try XCTUnwrap(measure.chordLayouts.first)
            XCTAssertEqual(original.renderFontSize, ChartTypographyResolver.structuredChordPrimaryFontSize)
            XCTAssertLessThanOrEqual(original.frame.maxY + 0.5, measure.staffFrame.minY + 0.001)
            _ = chart.setChordEventManualHorizontalScale(0.5, for: chordID)
            let after = try XCTUnwrap(pageLayout(chart).systems.first?.measures.first?.chordLayouts.first)
            XCTAssertEqual(after.frame.midY, original.frame.midY, accuracy: 0.001)
            XCTAssertEqual(after.renderFontSize, ChartTypographyResolver.structuredChordPrimaryFontSize)
            XCTAssertEqual(after.frame.height, original.frame.height, accuracy: 0.001)
        }
    }

    func testHistoricalStandardRetainsOriginalEngravingGeometryAndFirstPageCapacity() throws {
        let originalMetrics: [(EngravingPreset, CGFloat, CGFloat, Int)] = [
            (.compact, 124, 18, 5),
            (.balanced, 132, 22, 5),
            (.wide, 156, 26, 4),
            (.bold, 137, 24, 5)
        ]
        for style in ChartLayoutStyle.allCases {
            for (preset, height, gap, capacity) in originalMetrics {
                var chart = makeChart(style: style)
                chart.engravingPreset = preset
                let layout = pageLayout(chart)
                let firstSystem = try XCTUnwrap(layout.systems.first)
                let secondSystem = try XCTUnwrap(layout.systems.dropFirst().first)
                XCTAssertEqual(chart.staffSystemDensity, .standard)
                XCTAssertEqual(firstSystem.frame.minY, 186, accuracy: 0.001)
                XCTAssertEqual(firstSystem.frame.height, height, accuracy: 0.001)
                XCTAssertEqual(secondSystem.frame.minY - firstSystem.frame.maxY, gap, accuracy: 0.001)
                XCTAssertEqual(layout.pages.first?.systemIDs.count, capacity)
            }
        }
    }

    func testHistoricalCloserAndDenseFitMoreCompactSystemsWithoutShrinkingStaffOrChordLanes() throws {
        for style in ChartLayoutStyle.allCases {
            var chart = makeChart(style: style)
            let standard = pageLayout(chart)
            chart.setStaffSystemDensity(.close)
            let closer = pageLayout(chart)
            chart.setStaffSystemDensity(.dense)
            let dense = pageLayout(chart)

            XCTAssertEqual(standard.pages.first?.systemIDs.count, 5)
            XCTAssertEqual(closer.pages.first?.systemIDs.count, 6)
            XCTAssertEqual(dense.pages.first?.systemIDs.count, 7)
            for (layout, density) in [(closer, StaffSystemDensity.close), (dense, .dense)] {
                let originalMeasure = try XCTUnwrap(standard.systems.first?.measures.first)
                let newMeasure = try XCTUnwrap(layout.systems.first?.measures.first)
                XCTAssertEqual(newMeasure.staffFrame.size, originalMeasure.staffFrame.size)
                XCTAssertEqual(newMeasure.chordBandFrame.size, originalMeasure.chordBandFrame.size)
                XCTAssertEqual(newMeasure.writableFrame.size, originalMeasure.writableFrame.size)
                XCTAssertEqual(layout.systems.first?.staffLineYPositions.count, standard.systems.first?.staffLineYPositions.count)
                XCTAssertEqual(layout.header, standard.header)
                var layoutChart = chart
                layoutChart.setStaffSystemDensity(density)
                assertFixedSystemSpacingAndPaperContainment(layout, chart: layoutChart)
            }
        }
    }

    func testHistoricalDenseKeepsDefaultBelowCueOutsideStaffOnItsFixedPaper() throws {
        for style in ChartLayoutStyle.allCases {
            var chart = makeChart(style: style)
            chart.setStaffSystemDensity(.dense)
            let baseline = pageLayout(chart)
            let measureID = chart.measures[0].id
            let cueID = try XCTUnwrap(chart.addCueText("Play lightly", anchorMeasureID: measureID, position: .below))
            let layout = pageLayout(chart)
            let firstMeasure = try XCTUnwrap(layout.systems.first?.measures.first)
            let cue = try XCTUnwrap(firstMeasure.cueTextLayouts.first { $0.id == cueID })
            XCTAssertEqual(cue.frame.minY, firstMeasure.staffFrame.maxY + 5, accuracy: 0.001)
            XCTAssertFalse(cue.frame.intersects(firstMeasure.staffFrame))
            XCTAssertEqual(cue.text, "Play lightly")
            XCTAssertEqual(chart.cueText(id: cueID)?.anchorMeasureID, measureID)
            assertSameStaffPlan(layout, baseline)
            assertFixedSystemSpacingAndPaperContainment(layout, chart: chart)
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, chart)
            assertSameStaffPlan(pageLayout(reopened), baseline)
        }
    }

    func testHistoricalDenseKeepsMovedCuesAndScaledRoadmapsOnPaperWithoutMovingSystemsOrPages() throws {
        for style in ChartLayoutStyle.allCases {
            var chart = makeChart(style: style)
            chart.setStaffSystemDensity(.dense)
            let baseline = pageLayout(chart)
            for (index, measure) in chart.measures.enumerated() {
                if index.isMultiple(of: 2) {
                    let cueID = try XCTUnwrap(chart.addCueText("Continue softly", anchorMeasureID: measure.id, position: .below))
                    XCTAssertTrue(chart.updateCueText(
                        cueID,
                        text: "Continue softly",
                        scale: CueText.maximumScale,
                        emphasis: .strong,
                        verticalOffset: CueText.maximumVerticalOffset
                    ))
                } else {
                    let markerID = try XCTUnwrap(chart.addPointRoadmapMarker(.codaMarker, anchorMeasureID: measure.id))
                    XCTAssertTrue(chart.resizePointRoadmapMarker(markerID, byScaleDelta: 10))
                }
            }
            let firstCueID = try XCTUnwrap(chart.addCueText("From here", anchorMeasureID: chart.measures[0].id, position: .above))
            XCTAssertTrue(chart.updateCueText(firstCueID, text: "From here", verticalOffset: CueText.minimumVerticalOffset))
            let layout = pageLayout(chart)
            XCTAssertGreaterThan(layout.pages.count, 1)
            // FIX-053/055 permit deliberately moved decoration to overlap
            // other paint. It stays on its owning paper without moving music.
            assertSameStaffPlan(layout, baseline)
            assertFixedSystemSpacingAndPaperContainment(layout, chart: chart)
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, chart)
            assertSameStaffPlan(pageLayout(reopened), baseline)
            XCTAssertEqual(pageLayout(reopened).systems.flatMap(\.measures).flatMap(\.cueTextLayouts),
                layout.systems.flatMap(\.measures).flatMap(\.cueTextLayouts))
            XCTAssertEqual(pageLayout(reopened).systems.flatMap(\.roadmapMarkerLayouts),
                layout.systems.flatMap(\.roadmapMarkerLayouts))
        }
    }

    func testHistoricalDenseKeepsActualTrebleClefFlagAndBeamGeometryAcrossNotationFontsWithoutReflow() throws {
        for font in NotationFontPreset.allCases {
            for preset in EngravingPreset.allCases {
                var chart = makeChart(style: .rhythmSectionSheet)
                chart.setNotationFont(font)
                chart.setEngravingPreset(preset)
                chart.defaultClef = .treble
                chart.hasExplicitClefSelection = true
                chart.setStaffSystemDensity(.dense)
                let baseline = pageLayout(chart)
                // One exact 4/4 bar: an isolated sixteenth flag, rests, and a
                // beamed pair of eighths. An underfilled map has no rendered slots.
                let rhythm: [RhythmValue] = [
                    .sixteenth, .sixteenthRest, .eighthRest, .quarter, .eighth, .eighth, .quarter
                ]
                for measure in chart.measures {
                    XCTAssertTrue(chart.setMeasureRhythmMap(rhythm, for: measure.id))
                    let savedMeasure = try XCTUnwrap(chart.measure(id: measure.id))
                    XCTAssertEqual(savedMeasure.rhythmMap?.status(for: chart.defaultMeter), .exact)
                }
                let layout = pageLayout(chart)
                let notes = layout.systems.flatMap(\.measures).flatMap(\.noteLayouts)
                XCTAssertEqual(notes.count, chart.measures.count * rhythm.count)
                XCTAssertTrue(notes.contains { $0.beamEndPoint != nil })
                XCTAssertTrue(notes.contains { $0.beamEndPoint == nil && $0.flagStyle == .double })
                assertSameStaffPlan(layout, baseline)
                assertFixedSystemSpacingAndPaperContainment(layout, chart: chart)

                var standardChart = chart
                standardChart.setStaffSystemDensity(.standard)
                let standard = pageLayout(standardChart)
                XCTAssertFalse(layout.systems.isEmpty)
                XCTAssertEqual(layout.systems.count, standard.systems.count)
                XCTAssertEqual(layout.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
                    chart.measures.map(\.id))
                XCTAssertEqual(standard.systems.flatMap(\.measures).compactMap(\.sourceMeasureID),
                    chart.measures.map(\.id))
                for (denseSystem, standardSystem) in zip(layout.systems, standard.systems) {
                    let denseStaff = try XCTUnwrap(denseSystem.measures.first?.staffFrame)
                    let standardStaff = try XCTUnwrap(standardSystem.measures.first?.staffFrame)
                    let delta = CGPoint(x: denseStaff.minX - standardStaff.minX,
                        y: denseStaff.minY - standardStaff.minY)
                    assertTranslatedFrame(try XCTUnwrap(denseSystem.clefFrame),
                        try XCTUnwrap(standardSystem.clefFrame), by: delta)
                    for (denseMeasure, standardMeasure) in zip(denseSystem.measures, standardSystem.measures) {
                        XCTAssertEqual(denseMeasure.sourceMeasureID, standardMeasure.sourceMeasureID)
                        XCTAssertEqual(denseMeasure.noteLayouts.count, standardMeasure.noteLayouts.count)
                        for (denseNote, standardNote) in zip(denseMeasure.noteLayouts, standardMeasure.noteLayouts) {
                            assertTranslatedFrame(denseNote.noteheadFrame, standardNote.noteheadFrame, by: delta)
                            assertTranslatedFrame(denseNote.paintedBounds(for: chart),
                                standardNote.paintedBounds(for: standardChart), by: delta)
                            assertTranslatedPoint(denseNote.stemEnd, standardNote.stemEnd, by: delta)
                            assertTranslatedPoint(denseNote.beamEndPoint, standardNote.beamEndPoint, by: delta)
                            XCTAssertEqual(denseNote.staffSpace, standardNote.staffSpace, accuracy: 0.0001)
                            XCTAssertEqual(denseNote.noteheadSymbol, standardNote.noteheadSymbol)
                            XCTAssertEqual(denseNote.flagStyle, standardNote.flagStyle)
                            XCTAssertEqual(denseNote.stemGoesUp, standardNote.stemGoesUp)
                        }
                    }
                }
            }
        }
    }

    func testHistoricalDenseRetainsLocalEndingChordAndHeaderGeometryWithoutMovingSystems() throws {
        var chart = makeChart(style: .rhythmSectionSheet)
        chart.setStaffSystemDensity(.dense)
        let baseline = pageLayout(chart)
        for measure in chart.measures {
            _ = try XCTUnwrap(chart.addEndingSpan(.ending1, startMeasureID: measure.id, endMeasureID: measure.id))
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Bb7"), rawInput: "Bb7", to: measure.id, atFraction: 0.05))
        }
        let layout = pageLayout(chart)
        for system in layout.systems {
            let measure = try XCTUnwrap(system.measures.first)
            let ending = try XCTUnwrap(system.endingLayouts.first)
            let chord = try XCTUnwrap(measure.chordLayouts.first)
            XCTAssertLessThanOrEqual(ending.frame.maxY, measure.chordBandFrame.minY)
            XCTAssertGreaterThanOrEqual(chord.frame.minY, measure.chordBandFrame.minY)
            XCTAssertLessThan(chord.frame.maxY, measure.staffFrame.minY)
        }
        assertSameStaffPlan(layout, baseline)
        assertFixedSystemSpacingAndPaperContainment(layout, chart: chart)
    }

    func testHistoricalDensePaginationAndCanvasEstimateStayIndependentOfViewportHeight() {
        var chart = makeChart(style: .rhythmSectionSheet, systemCount: 24)
        chart.setStaffSystemDensity(.dense)
        let short = pageLayout(chart, height: 1_100)
        let tall = pageLayout(chart, height: 3_200)
        XCTAssertEqual(short.systems.map(\.frame), tall.systems.map(\.frame))
        XCTAssertEqual(short.pages.map(\.systemIDs.count), tall.pages.map(\.systemIDs.count))
        XCTAssertEqual(
            LeadSheetPageLayoutEngine.estimatedCanvasHeight(for: chart,
                pageSize: CGSize(width: 932, height: 1_100), systemSpacingResolution: .legacyPreset),
            short.pageBounds.height,
            accuracy: 0.001
        )
    }

    func testHistoricalDenseKeepsExplicitPageBreakAndMeasureOrder() {
        var chart = makeChart(style: .rhythmSectionSheet)
        chart.systems[4].startsNewPage = true
        chart.setStaffSystemDensity(.dense)
        let layout = pageLayout(chart)
        let firstPage = layout.pages[0]
        let secondPage = layout.pages[1]
        XCTAssertEqual(firstPage.systemIDs.count, 4)
        let secondPageFirstSystem = layout.systems.first { secondPage.systemIDs.contains($0.id) }
        XCTAssertEqual(secondPageFirstSystem?.measures.first?.sourceMeasureID, chart.measures[4].id)
        XCTAssertEqual(layout.systems.flatMap(\.measures).compactMap(\.sourceMeasureID), chart.measures.map(\.id))
        assertFixedSystemSpacingAndPaperContainment(layout, chart: chart)
    }

    func testHistoricalLegacyChartWithoutDensityKeepsSavedLayoutAndInkCoordinateSpaces() throws {
        var chart = makeChart(style: .rhythmSectionSheet)
        chart.pageHandwrittenNotationData = Data([1, 2, 3])
        chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 932, height: 2_400)
        let originalLayout = pageLayout(chart)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(chart)) as? [String: Any])
        object.removeValue(forKey: "staffSystemDensity")
        let legacy = try JSONDecoder().decode(Chart.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.staffSystemDensity, .standard)
        XCTAssertEqual(legacy.pageHandwrittenNotationData, chart.pageHandwrittenNotationData)
        XCTAssertEqual(legacy.pageHandwrittenNotationCoordinateSpace, chart.pageHandwrittenNotationCoordinateSpace)
        XCTAssertEqual(pageLayout(legacy).systems.map(\.frame), originalLayout.systems.map(\.frame))
    }

    func testHistoricalExplicitDensityPersistsWithoutMutatingPageInkMeasureInkOrAnchors() throws {
        var chart = makeChart(style: .rhythmSectionSheet)
        let coordinateSpace = PersistentInkCoordinateSpace(width: 932, height: 2_400)
        chart.pageHandwrittenNotationData = Data([1, 2, 3])
        chart.pageHandwrittenNotationCoordinateSpace = coordinateSpace
        chart.pageHandwrittenChordData = Data([4, 5, 6])
        chart.pageHandwrittenChordCoordinateSpace = coordinateSpace
        chart.pageHandwrittenHeaderData = Data([7, 8, 9])
        chart.pageHandwrittenHeaderCoordinateSpace = coordinateSpace
        chart.systems[0].measures[0].handwrittenRhythmicNotationData = Data([10, 11, 12])
        let original = chart
        chart.setStaffSystemDensity(.dense)
        _ = pageLayout(chart)
        let restored = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
        XCTAssertEqual(restored.staffSystemDensity, .dense)
        XCTAssertEqual(restored.systems, original.systems)
        XCTAssertEqual(restored.pageHandwrittenNotationData, original.pageHandwrittenNotationData)
        XCTAssertEqual(restored.pageHandwrittenNotationCoordinateSpace, original.pageHandwrittenNotationCoordinateSpace)
        XCTAssertEqual(restored.pageHandwrittenChordData, original.pageHandwrittenChordData)
        XCTAssertEqual(restored.pageHandwrittenChordCoordinateSpace, original.pageHandwrittenChordCoordinateSpace)
        XCTAssertEqual(restored.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
        XCTAssertEqual(restored.pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
    }

    private func makeChart(style: ChartLayoutStyle, systemCount: Int = 12) -> Chart {
        var chart = Chart.blank(title: "Density", measureCount: systemCount, layoutStyle: style)
        chart.engravingPreset = .compact
        chart.systems = chart.measures.enumerated().map { index, measure in
            ChartSystem(id: UUID(), index: index, spacingMode: .automatic, lineBreakRule: .forced, measures: [measure])
        }
        return chart
    }

    private func pageLayout(_ chart: Chart, height: CGFloat = 1_100) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: 932, height: height), systemSpacingResolution: .legacyPreset)
    }

    private func assertSameStaffPlan(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout,
                                     file: StaticString = #filePath, line: UInt = #line) {
        func ownership(_ layout: LeadSheetPageLayout) -> [[UUID]] {
            layout.pages.map { page in
                layout.systems.filter { page.systemIDs.contains($0.id) }
                    .flatMap(\.measures).compactMap(\.sourceMeasureID)
            }
        }
        XCTAssertEqual(actual.pages.map(\.frame), expected.pages.map(\.frame), file: file, line: line)
        XCTAssertEqual(ownership(actual), ownership(expected), file: file, line: line)
        XCTAssertEqual(actual.header, expected.header, file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.frame), expected.systems.map(\.frame), file: file, line: line)
        XCTAssertEqual(actual.systems.map(\.staffLineYPositions), expected.systems.map(\.staffLineYPositions), file: file, line: line)
        let a = actual.systems.flatMap(\.measures)
        let e = expected.systems.flatMap(\.measures)
        XCTAssertEqual(a.map(\.frame), e.map(\.frame), file: file, line: line)
        XCTAssertEqual(a.map(\.staffFrame), e.map(\.staffFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.chordBandFrame), e.map(\.chordBandFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.chordWritingFrame), e.map(\.chordWritingFrame), file: file, line: line)
        XCTAssertEqual(a.map(\.writableFrame), e.map(\.writableFrame), file: file, line: line)
    }

    private func assertTranslatedFrame(_ actual: CGRect, _ expected: CGRect, by delta: CGPoint,
                                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX + delta.x, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY + delta.y, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.0001, file: file, line: line)
    }

    private func assertTranslatedPoint(_ actual: CGPoint?, _ expected: CGPoint?, by delta: CGPoint,
                                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual == nil, expected == nil, file: file, line: line)
        guard let actual, let expected else { return }
        XCTAssertEqual(actual.x, expected.x + delta.x, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y + delta.y, accuracy: 0.0001, file: file, line: line)
    }

    private func assertFixedSystemSpacingAndPaperContainment(_ layout: LeadSheetPageLayout, chart: Chart,
                                                             file: StaticString = #filePath, line: UInt = #line) {
        let expectedGap: CGFloat
        switch chart.staffSystemDensity {
        case .close: expectedGap = 12
        case .dense: expectedGap = 8
        case .standard:
            switch chart.engravingPreset {
            case .compact: expectedGap = 18
            case .balanced: expectedGap = 22
            case .wide: expectedGap = 26
            case .bold: expectedGap = 24
            }
        }
        for page in layout.pages {
            let systems = layout.systems.filter { page.systemIDs.contains($0.id) }
            for system in systems {
                XCTAssertTrue(page.frame.contains(system.frame), file: file, line: line)
                let bounds = system.spacingContentBounds(for: chart)
                XCTAssertGreaterThanOrEqual(bounds.minY, page.frame.minY, file: file, line: line)
                XCTAssertLessThanOrEqual(bounds.maxY, page.frame.maxY - 54, file: file, line: line)
                for cue in system.measures.flatMap(\.cueTextLayouts) {
                    XCTAssertTrue(page.frame.contains(cue.frame), file: file, line: line)
                }
            }
            for (previous, next) in zip(systems, systems.dropFirst()) {
                // Fixed paper uses the explicit density's frame gap. Glyphs
                // and movable decoration no longer grow or repaginate rows.
                XCTAssertEqual(
                    next.frame.minY - previous.frame.maxY,
                    expectedGap, accuracy: 0.0001,
                    file: file,
                    line: line
                )
            }
        }
    }
}
