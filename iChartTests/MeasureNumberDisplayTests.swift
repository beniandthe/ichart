import CoreGraphics
import Foundation
import XCTest
@testable import iChart
#if canImport(UIKit)
import UIKit
#endif
#if canImport(PencilKit)
import PencilKit
#endif

final class MeasureNumberDisplayTests: XCTestCase {
    private let pageSize = CGSize(width: 932, height: 1_100)

    func testIntervalLegacyMissingNullAndPositiveValuesRoundTripWithoutChangingContent() throws {
        XCTAssertEqual(ChartMeasureNumberDisplay.preferredNewInterval, 4)
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Interval persistence", measureCount: 4, layoutStyle: style)
            chart.setShowsMeasureNumbers(true)
            XCTAssertNil(chart.measureNumberInterval)
            XCTAssertEqual(chart.resolvedMeasureNumberInterval, 1)
            let encoded = try JSONEncoder().encode(chart)
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            object.removeValue(forKey: "measureNumberInterval")
            let missing = try JSONDecoder().decode(Chart.self, from: JSONSerialization.data(withJSONObject: object))
            XCTAssertEqual(missing, chart)
            object["measureNumberInterval"] = NSNull()
            let null = try JSONDecoder().decode(Chart.self, from: JSONSerialization.data(withJSONObject: object))
            XCTAssertEqual(null, chart)
            for interval in [1, 4, 5, 6, 17, 1000, 1001, Int.max] {
                object["measureNumberInterval"] = interval
                let decoded = try JSONDecoder().decode(Chart.self,
                    from: JSONSerialization.data(withJSONObject: object))
                var expected = chart
                expected.measureNumberInterval = interval
                XCTAssertEqual(decoded, expected)
                XCTAssertEqual(decoded.resolvedMeasureNumberInterval, min(interval, 1000))
                XCTAssertEqual(try JSONDecoder().decode(Chart.self,
                    from: JSONEncoder().encode(decoded)), expected)
            }
        }
    }

    func testInvalidIntervalPayloadFallsBackOnlyThatSettingWithoutRejectingTheChart() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Invalid interval recovery", measureCount: 4, layoutStyle: style)
            chart.setShowsMeasureNumbers(true)
            let encoded = try JSONEncoder().encode(chart)
            let baseline = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            let invalidValues: [Any] = [0, -1, Int.min, "4", 4.5, true, [4], ["value": 4]]
            for invalid in invalidValues {
                var object = baseline
                object["measureNumberInterval"] = invalid
                let decoded = try JSONDecoder().decode(Chart.self,
                    from: JSONSerialization.data(withJSONObject: object))
                XCTAssertEqual(decoded, chart, "Malformed interval must not erase any other saved field")
                XCTAssertNil(decoded.measureNumberInterval)
                XCTAssertEqual(decoded.resolvedMeasureNumberInterval, 1)
            }
            // Use literal JSON, avoiding NSNumber/Double rounding at the Int boundary.
            var object = baseline
            object["measureNumberInterval"] = 1
            let json = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object,
                options: [.sortedKeys]), encoding: .utf8))
            XCTAssertTrue(json.contains("\"measureNumberInterval\":1"))
            let overflow = json.replacingOccurrences(of: "\"measureNumberInterval\":1",
                with: "\"measureNumberInterval\":9223372036854775808")
            XCTAssertEqual(try JSONDecoder().decode(Chart.self, from: Data(overflow.utf8)), chart)
        }
    }

    func testInitializerAndDirectAssignmentNormalizeOnlyInvalidIntervals() {
        let source = Chart.blank(title: "Interval initialization", measureCount: 4, layoutStyle: .simpleChordSheet)
        let values: [Int?] = [nil, 0, -1, Int.min, 1, 4, 5, 6, 17, 1000, 1001, Int.max]
        for value in values {
            let expected = value.flatMap { $0 > 0 ? $0 : nil }
            var chart = Chart(id: source.id, title: source.title, chartType: source.chartType,
                layoutStyle: source.layoutStyle, documentKey: source.documentKey,
                documentFont: source.documentFont, defaultTranspositionView: source.defaultTranspositionView,
                defaultMeter: source.defaultMeter, systems: source.systems, sectionLabels: source.sectionLabels,
                cueTexts: source.cueTexts, roadmapObjects: source.roadmapObjects,
                stylePreset: source.stylePreset, measureNumberInterval: value,
                createdAt: source.createdAt, updatedAt: source.updatedAt)
            XCTAssertEqual(chart.measureNumberInterval, expected)
            XCTAssertEqual(chart.resolvedMeasureNumberInterval, min(expected ?? 1, 1000))
            chart.measureNumberInterval = 6
            chart.measureNumberInterval = value
            XCTAssertEqual(chart.measureNumberInterval, expected)
            XCTAssertEqual(chart.updatedAt, source.updatedAt, "Raw compatibility normalization is not an edit command")
        }
    }

    func testIntervalCommandIsAtomicAndOnlyEnabledLegacyNilRetainsExactNoOpState() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Atomic display setting", measureCount: 8, layoutStyle: style)
            chart.updatedAt = Date(timeIntervalSince1970: 1_000)
            let legacy = chart
            for invalid in [0, -1, Int.min, 1001, Int.max] {
                XCTAssertFalse(chart.setMeasureNumberDisplay(shows: true, interval: invalid))
                XCTAssertEqual(chart, legacy, "An invalid interval must not partially enable labels")
            }
            var hiddenChoice = legacy
            XCTAssertTrue(hiddenChoice.setMeasureNumberDisplay(shows: false, interval: 1))
            var hiddenExpected = legacy
            hiddenExpected.measureNumberInterval = 1
            hiddenExpected.updatedAt = hiddenChoice.updatedAt
            XCTAssertEqual(hiddenChoice, hiddenExpected,
                "An explicit Every Measure choice while Off must persist instead of reverting to the new-choice default")
            XCTAssertGreaterThan(hiddenChoice.updatedAt, legacy.updatedAt)
            let reopenedHiddenChoice = try JSONDecoder().decode(Chart.self,
                from: JSONEncoder().encode(hiddenChoice))
            XCTAssertEqual(reopenedHiddenChoice, hiddenExpected)
            XCTAssertEqual(reopenedHiddenChoice.measureNumberInterval, 1)
            XCTAssertFalse(reopenedHiddenChoice.showsMeasureNumbers)
            let hiddenApplied = hiddenChoice
            XCTAssertTrue(hiddenChoice.setMeasureNumberDisplay(shows: false, interval: 1))
            XCTAssertEqual(hiddenChoice, hiddenApplied, "A stored explicit-one choice is already an exact no-op")
            var enabledLegacy = legacy
            enabledLegacy.setShowsMeasureNumbers(true)
            let enabledBefore = enabledLegacy
            XCTAssertTrue(enabledLegacy.setMeasureNumberDisplay(shows: true, interval: 1))
            XCTAssertEqual(enabledLegacy, enabledBefore,
                "Already-enabled older charts retain raw nil and their exact timestamp at their existing cadence")
            XCTAssertNil(enabledLegacy.measureNumberInterval)
            var legacyLarge = legacy
            legacyLarge.showsMeasureNumbers = true
            legacyLarge.measureNumberInterval = Int.max
            let savedLarge = legacyLarge
            XCTAssertFalse(legacyLarge.setMeasureNumberDisplay(shows: true, interval: 1001))
            XCTAssertEqual(legacyLarge, savedLarge, "Rejected input cannot rewrite a compatible legacy value")
            XCTAssertTrue(legacyLarge.setMeasureNumberDisplay(shows: true, interval: 1000))
            var explicitlyApplied = savedLarge
            explicitlyApplied.measureNumberInterval = 1000
            explicitlyApplied.updatedAt = legacyLarge.updatedAt
            XCTAssertEqual(legacyLarge, explicitlyApplied,
                "An explicit Apply may replace the preserved legacy raw value with the selected effective interval")
            XCTAssertGreaterThan(legacyLarge.updatedAt, savedLarge.updatedAt)
            var visibilityOnly = legacy
            XCTAssertTrue(visibilityOnly.setMeasureNumberDisplay(shows: true, interval: 1))
            var visibilityExpected = legacy
            visibilityExpected.showsMeasureNumbers = true
            visibilityExpected.measureNumberInterval = 1
            visibilityExpected.updatedAt = visibilityOnly.updatedAt
            XCTAssertEqual(visibilityOnly, visibilityExpected,
                "A real visibility edit stores the explicitly accepted interval even when its effective value was one")
            for interval in [4, 5, 6, 17, 1000, 1] {
                let before = chart
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                var expected = before
                expected.showsMeasureNumbers = true
                expected.measureNumberInterval = interval
                expected.updatedAt = chart.updatedAt
                XCTAssertEqual(chart, expected)
                XCTAssertGreaterThan(chart.updatedAt, legacy.updatedAt)
                XCTAssertGreaterThanOrEqual(chart.updatedAt, before.updatedAt)
                let applied = chart
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                XCTAssertEqual(chart, applied, "A valid unchanged choice must not advance the edit timestamp")
                for invalid in [0, -1, Int.min, 1001, Int.max] {
                    XCTAssertFalse(chart.setMeasureNumberDisplay(shows: false, interval: invalid))
                    XCTAssertEqual(chart, applied, "An invalid interval must not partially hide labels")
                }
            }
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 6))
            let chosen = chart.measureNumberInterval
            chart.setShowsMeasureNumbers(false)
            XCTAssertEqual(chart.measureNumberInterval, chosen, "The historical visibility command retains cadence")
            let hidden = chart
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: false, interval: 17))
            var expected = hidden
            expected.measureNumberInterval = 17
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected, "An interval can be saved while labels are hidden")
        }
    }

    func testEligibilityUsesIntervalMultiplesAndOnlyOrdinalsTwoThrough1000() {
        let cases: [(Int, [Int])] = [
            (1, Array(2...19)), (4, [4, 8, 12, 16]), (5, [5, 10, 15]),
            (6, [6, 12, 18]), (7, [7, 14]), (1000, [])
        ]
        for (interval, expected) in cases {
            XCTAssertEqual((1...19).filter {
                ChartMeasureNumberDisplay.isLabelEligible(ordinal: $0, interval: interval)
            }, expected)
            XCTAssertFalse(ChartMeasureNumberDisplay.isLabelEligible(ordinal: 1, interval: interval),
                "The first measure never receives a decorative number")
        }
        for ordinal in [Int.min, -1, 0, 1, 1001, 2048, Int.max] {
            XCTAssertFalse(ChartMeasureNumberDisplay.isLabelEligible(ordinal: ordinal, interval: 1))
        }
        for interval in [Int.min, -1, 0, 1001, Int.max] {
            XCTAssertFalse(ChartMeasureNumberDisplay.isLabelEligible(ordinal: 1000, interval: interval))
        }
        XCTAssertTrue(ChartMeasureNumberDisplay.isLabelEligible(ordinal: 1000, interval: 1))
        XCTAssertTrue(ChartMeasureNumberDisplay.isLabelEligible(ordinal: 1000, interval: 1000))
        XCTAssertFalse(ChartMeasureNumberDisplay.isLabelEligible(ordinal: 999, interval: 1000))
        XCTAssertTrue(ChartMeasureNumberDisplay.isLabelEligible(ordinal: 999, interval: 999))
    }

    func testSparseLabelsContinueAcrossRowsAndPagesWhileEveryLogicalOrdinalRemainsAvailable() throws {
        let cases: [(Int, [Int])] = [
            (1, Array(2...19)), (4, [4, 8, 12, 16]), (5, [5, 10, 15]),
            (6, [6, 12, 18]), (7, [7, 14]), (1000, [])
        ]
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = singleMeasureRows(style: style, count: 19)
            let ids = chart.measures.map(\.id)
            for (interval, expected) in cases {
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                let before = chart
                let page = layout(chart)
                XCTAssertGreaterThan(page.pages.count, 1, "The fixture must exercise a real page boundary")
                let labels = page.systems.flatMap {
                    LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
                }
                XCTAssertEqual(labels.map(\.number), expected)
                XCTAssertEqual(labels.map(\.measureID), expected.map { ids[$0 - 1] })
                let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
                XCTAssertEqual(numbers.count, 19)
                XCTAssertEqual(ids.map { numbers[$0] }, Array(1...19).map(Optional.some))
                for (offset, id) in ids.enumerated() {
                    XCTAssertEqual(chart.displayedMeasureNumber(for: id), offset + 1)
                }
                XCTAssertEqual(chart, before, "Layout and reference lookup must not rewrite saved indexes or content")
            }
        }
    }

    func testInsertionAndSourceReorderMoveCadenceByLogicalOrdinalRatherThanSavedIndexes() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Reordered numbers", measureCount: 8, layoutStyle: style)
            let oldIDs = chart.measures.map(\.id)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 4))
            let insertedID = chart.insertMeasureAtBeginning()
            let insertedIDs = chart.measures.map(\.id)
            XCTAssertEqual(insertedIDs, [insertedID] + oldIDs)
            var numbers = ChartMeasureNumberDisplay.numbers(in: chart)
            XCTAssertEqual(numbers[insertedID], 1)
            XCTAssertEqual(numbers[oldIDs[0]], 2)
            XCTAssertEqual(numbers[oldIDs[3]], 5)
            // Rebuild explicit source rows to model a completed reorder while
            // keeping every measure's saved index and identity untouched.
            let reversed = Array(chart.measures.reversed())
            let savedIndexes = Dictionary(uniqueKeysWithValues: reversed.map { ($0.id, $0.index) })
            chart.systems = reversed.enumerated().map { offset, measure in
                ChartSystem(id: UUID(), index: offset, spacingMode: .automatic,
                    lineBreakRule: offset == 0 ? .automatic : .forced, measures: [measure])
            }
            let before = chart
            numbers = ChartMeasureNumberDisplay.numbers(in: chart)
            XCTAssertEqual(reversed.map { numbers[$0.id] }, Array(1...9).map(Optional.some))
            let labels = layout(chart).systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }
            XCTAssertEqual(labels.map(\.number), [4, 8])
            XCTAssertEqual(labels.map(\.measureID), [reversed[3].id, reversed[7].id])
            XCTAssertEqual(chart.measures.map { savedIndexes[$0.id] }, chart.measures.map { Optional.some($0.index) })
            XCTAssertEqual(chart, before)
        }
    }

    private func singleMeasureRows(style: ChartLayoutStyle, count: Int) -> Chart {
        var chart = Chart.blank(title: "Continuing cadence", measureCount: count, layoutStyle: style)
        chart.systems = chart.measures.enumerated().map { offset, measure in
            ChartSystem(id: UUID(), index: offset, spacingMode: .automatic,
                lineBreakRule: offset == 0 ? .automatic : .forced, measures: [measure])
        }
        return chart
    }

    func testLegacyDecodeDefaultsOffAndChosenDisplayRoundTrips() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Number persistence", measureCount: 4, layoutStyle: style)
            XCTAssertFalse(chart.showsMeasureNumbers)
            var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(chart)) as? [String: Any])
            legacy.removeValue(forKey: "showsMeasureNumbers")
            let decodedLegacy = try JSONDecoder().decode(Chart.self, from: JSONSerialization.data(withJSONObject: legacy))
            XCTAssertFalse(decodedLegacy.showsMeasureNumbers)
            XCTAssertEqual(decodedLegacy.measures.map(\.id), chart.measures.map(\.id))

            legacy["showsMeasureNumbers"] = NSNull()
            XCTAssertFalse(try JSONDecoder().decode(Chart.self,
                from: JSONSerialization.data(withJSONObject: legacy)).showsMeasureNumbers)
            chart.setShowsMeasureNumbers(true)
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, chart)
            XCTAssertTrue(reopened.showsMeasureNumbers)
            chart.setShowsMeasureNumbers(false)
            XCTAssertFalse(try JSONDecoder().decode(Chart.self,
                from: JSONEncoder().encode(chart)).showsMeasureNumbers)
        }
    }

    func testDisplayMutationChangesOnlySettingAndTimestampAndNoOpIsExact() throws {
        var chart = Chart.blank(title: "Unchanged content", measureCount: 8, layoutStyle: .simpleChordSheet)
        chart.updatedAt = Date(timeIntervalSince1970: 1_000)
        let initial = chart
        chart.setShowsMeasureNumbers(false)
        let firstID = try XCTUnwrap(chart.measures.first?.id)
        XCTAssertEqual(chart.displayedMeasureNumber(for: firstID), 1)
        XCTAssertEqual(chart, initial, "An unchanged setting must not mark the document edited")
        chart.setShowsMeasureNumbers(true)
        var expected = initial
        expected.showsMeasureNumbers = true
        expected.updatedAt = chart.updatedAt
        XCTAssertEqual(chart, expected, "Display changes must preserve every musical and source field")
        XCTAssertGreaterThan(chart.updatedAt, initial.updatedAt)
        let enabled = chart
        chart.setShowsMeasureNumbers(true)
        XCTAssertEqual(chart, enabled)
    }

    func testDisplayOrdinalsFollowLogicalSourceOrderNotStaleIndexesVisualSlotsOrInkTargets() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Logical numbers", measureCount: 3, layoutStyle: style)
            chart.systems[0].measures[0].index = 41
            chart.systems[0].measures[1].index = -7
            chart.systems[0].measures[2].index = 63
            chart.setShowsMeasureNumbers(true)
            var system = try XCTUnwrap(layout(chart).systems.first)
            for index in system.measures.indices { system.measures[index].index = 900 + index }
            var filler = try XCTUnwrap(system.measures.first)
            filler.id = UUID()
            filler.sourceMeasureID = nil
            filler.chordInkTargetMeasureID = chart.measures[0].id
            filler.index = 1
            system.measures.append(filler)
            var unknown = filler
            unknown.id = UUID()
            unknown.sourceMeasureID = UUID()
            system.measures.append(unknown)
            // A repeated visual fragment must not number the same source twice.
            system.measures.append(system.measures[1])
            let labels = LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart)
            XCTAssertEqual(labels.map(\.number), [2, 3])
            XCTAssertEqual(labels.map(\.measureID), Array(chart.measures.dropFirst()).map(\.id))
        }
    }

    func testEmptyPaperTargetsAndFirstPopulatedMeasureStayUnpaintedButKeepLogicalNumbers() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Paper targets", layoutStyle: style)
            chart.initializePaperWritingRows(count: 2)
            chart.setShowsMeasureNumbers(true)
            let before = layout(chart, continuation: true)
            XCTAssertTrue(before.systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }.isEmpty, "Writing capacity and continuation targets are not musical bars")
            let id = try XCTUnwrap(chart.measures.first?.id)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7", to: id, atFraction: 0.2))
            XCTAssertEqual(chart.measure(id: id)?.authoringState, .open)
            let after = layout(chart, continuation: true)
            let labels = after.systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }
            XCTAssertTrue(labels.isEmpty, "A populated first measure has a logical number but never paints label 1")
            XCTAssertEqual(chart.displayedMeasureNumber(for: id), 1)
        }
    }

    func testAdoptedEmptyOpenMeasuresKeepLogicalNumbersWhenTheyGainExplicitBarlines() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Adopt empty legacy bars", measureCount: 3, layoutStyle: style)
            for row in chart.systems.indices {
                for index in chart.systems[row].measures.indices {
                    chart.systems[row].measures[index].authoringState = .open
                }
            }
            XCTAssertFalse(chart.usesPaperMeasureLayout)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1))
            let ids = chart.measures.map(\.id)
            let before = chart
            let positions: [UUID: ClosedRange<Double>] = [ids[0]: 0...0.25, ids[1]: 0.25...0.6, ids[2]: 0.6...1]
            XCTAssertTrue(chart.adoptPaperMeasureLayout([positions]))
            XCTAssertTrue(chart.measures.allSatisfy { $0.authoringState == .open && $0.paperLayout?.leadingBarline != nil })
            XCTAssertEqual(chart.measures.map(\.id), ids)
            XCTAssertEqual(chart.measures.map(\.chordEvents), before.measures.map(\.chordEvents))
            XCTAssertEqual(chart.measures.map(\.pitchedNoteEvents), before.measures.map(\.pitchedNoteEvents))
            XCTAssertEqual(chart.measures.map(\.rhythmMap), before.measures.map(\.rhythmMap))
            XCTAssertEqual(chart.measures.map(\.handwrittenRhythmicNotationData), before.measures.map(\.handwrittenRhythmicNotationData))
            let adopted = chart
            XCTAssertEqual(ids.map { ChartMeasureNumberDisplay.numbers(in: chart)[$0] }, [1, 2, 3].map(Optional.some))
            let labels = layout(chart).systems.flatMap { $0.measureNumberLabels ?? [] }
            XCTAssertEqual(labels.map(\.number), [2, 3])
            XCTAssertEqual(labels.map(\.measureID), Array(ids.dropFirst()))
            XCTAssertEqual(chart, adopted, "Decorating the adopted row cannot mutate its measure or source data")
        }
    }

    func testBlankOpenTargetDoesNotCreateDisplayOrdinalGap() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Numbered bars", layoutStyle: style)
            XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
            let firstID = chart.systems[0].measures[0].id
            let blankID = chart.systems[1].measures[0].id
            let lastID = chart.systems[2].measures[0].id
            for id in [firstID, lastID] {
                XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("C"),
                    rawInput: "C", to: id, atFraction: 0.2))
            }
            chart.setShowsMeasureNumbers(true)
            let page = layout(chart, continuation: true)
            // Saved historical indexes are deliberately unrelated to order.
            chart.systems[0].measures[0].index = 60
            chart.systems[1].measures[0].index = -8
            chart.systems[2].measures[0].index = 2_000
            let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
            XCTAssertEqual(numbers[firstID], 1)
            XCTAssertNil(numbers[blankID])
            XCTAssertEqual(numbers[lastID], 2)
            XCTAssertEqual(chart.displayedMeasureNumber(for: lastID), 2)
            XCTAssertNil(chart.displayedMeasureNumber(for: blankID))
            let labels = page.systems.flatMap {
                LeadSheetMeasureNumberLayoutPolicy.layouts(for: $0, chart: chart)
            }
            XCTAssertEqual(labels.map(\.measureID), [lastID])
            XCTAssertEqual(labels.map(\.number), [2])
            XCTAssertEqual(chart.measures.map(\.index), [60, -8, 2_000],
                "Display ordinals must never renumber saved musical indexes")
        }
    }

    func testToggleDoesNotMovePaperSystemsMeasuresOrWritingAnchors() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Stable rows", measureCount: 16, layoutStyle: style)
            let before = layout(chart)
            chart.setShowsMeasureNumbers(true)
            let after = layout(chart)
            XCTAssertEqual(before.pages.map(\.frame), after.pages.map(\.frame))
            XCTAssertEqual(before.systems.map(\.frame), after.systems.map(\.frame))
            let oldMeasures = before.systems.flatMap(\.measures)
            let newMeasures = after.systems.flatMap(\.measures)
            XCTAssertEqual(oldMeasures.map(\.sourceMeasureID), newMeasures.map(\.sourceMeasureID))
            XCTAssertEqual(oldMeasures.map(\.frame), newMeasures.map(\.frame))
            XCTAssertEqual(oldMeasures.map(\.staffFrame), newMeasures.map(\.staffFrame))
            XCTAssertEqual(oldMeasures.map(\.chordBandFrame), newMeasures.map(\.chordBandFrame))
            XCTAssertEqual(oldMeasures.map(\.writableFrame), newMeasures.map(\.writableFrame))
            XCTAssertEqual(oldMeasures.map(\.trailingBarlineFrame), newMeasures.map(\.trailingBarlineFrame))
            XCTAssertEqual(before.systems.map(\.paperWritingFrame), after.systems.map(\.paperWritingFrame))
            for interval in [1, 4, 5, 6, 17, 1000] {
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                let sparse = layout(chart)
                XCTAssertEqual(before.pages.map(\.frame), sparse.pages.map(\.frame))
                XCTAssertEqual(before.systems.map(\.frame), sparse.systems.map(\.frame))
                let sparseMeasures = sparse.systems.flatMap(\.measures)
                XCTAssertEqual(oldMeasures.map(\.sourceMeasureID), sparseMeasures.map(\.sourceMeasureID))
                XCTAssertEqual(oldMeasures.map(\.frame), sparseMeasures.map(\.frame))
                XCTAssertEqual(oldMeasures.map(\.staffFrame), sparseMeasures.map(\.staffFrame))
                XCTAssertEqual(oldMeasures.map(\.chordBandFrame), sparseMeasures.map(\.chordBandFrame))
                XCTAssertEqual(oldMeasures.map(\.writableFrame), sparseMeasures.map(\.writableFrame))
                XCTAssertEqual(oldMeasures.map(\.trailingBarlineFrame), sparseMeasures.map(\.trailingBarlineFrame))
                XCTAssertEqual(before.systems.map(\.paperWritingFrame), sparse.systems.map(\.paperWritingFrame))
            }
        }
    }

    func testNumberKeepsItsOpeningBarlineAnchorDespiteObstaclesAndPaperEdges() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Number placement", measureCount: 2, layoutStyle: style)
            chart.setShowsMeasureNumbers(true)
            let before = chart
            var system = try XCTUnwrap(layout(chart).systems.first)
            let initial = try XCTUnwrap(LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart).first)
            XCTAssertEqual(initial.number, 2)
            let obstacle = initial.frame.insetBy(dx: -1, dy: -1)
            let adjusted = LeadSheetMeasureNumberLayoutPolicy.layouts(for: system,
                chart: chart, extraOccupiedFrames: [obstacle])
            XCTAssertEqual(adjusted, [initial],
                "An overlapping artifact cannot suppress or move an eligible number")
            system.measureNumberPaperFrame = CGRect(x: initial.frame.minX - 10,
                y: initial.frame.minY + 1, width: max(150, initial.frame.width + 20), height: 300)
            let edge = try XCTUnwrap(LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart).first)
            XCTAssertEqual(edge, initial,
                "A paper-edge constraint cannot silently move or omit the label from its opening barline")
            XCTAssertEqual(chart, before)
        }
    }

    func testSamePaperNeighborAndHeaderObstaclesNeverSuppressEligibleNumbers() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = singleMeasureRows(style: style, count: 3)
            chart.setShowsMeasureNumbers(true)
            let before = chart
            var page = layout(chart)
            let expected = page.systems.flatMap { $0.measureNumberLabels ?? [] }
            XCTAssertEqual(expected.map(\.number), [2, 3])
            let paper = try XCTUnwrap(page.pages.first)
            let rows = page.systems.indices.filter { paper.systemIDs.contains(page.systems[$0].id) }
            let previousRow = try XCTUnwrap(rows.first)
            let targetRow = try XCTUnwrap(rows.dropFirst().first)
            let target = try XCTUnwrap(page.systems[targetRow].measureNumberLabels?.first)
            page.systems[previousRow].sectionText = "Previous row annotation"
            page.systems[previousRow].sectionTextFrame = target.frame
            let beforeFrames = page.systems.map(\.frame)
            let resolved = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            XCTAssertEqual(resolved.systems.flatMap { $0.measureNumberLabels ?? [] }, expected,
                "The requested labels paint at their anchors even when another row's text overlaps")
            XCTAssertEqual(chart.displayedMeasureNumber(for: target.measureID), target.number)
            XCTAssertEqual(resolved.systems.map(\.frame), beforeFrames)
            page.header.frame = paper.frame
            let covered = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            XCTAssertEqual(covered.systems.flatMap { $0.measureNumberLabels ?? [] }, expected,
                "A header covering the paper cannot trigger hidden-label suppression")
            XCTAssertEqual(covered.systems.map(\.frame), beforeFrames)
            XCTAssertEqual(covered.pages, page.pages)
            XCTAssertEqual(chart, before)
        }
    }

    func testLargeSavedInkNeverSuppressesEligibleLabelsOrChangesTheChart() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Unrestricted number work", measureCount: 4, layoutStyle: style)
            let page = layout(chart)
            chart.setShowsMeasureNumbers(true)
            chart.pageHandwrittenNotationData = Data(repeating: 0x7f, count: 2_000_001)
            let before = chart
            let prepared = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            XCTAssertEqual(prepared.systems.flatMap { $0.measureNumberLabels ?? [] }.map(\.number), [2, 3, 4])
            XCTAssertEqual(prepared.systems.map(\.frame), page.systems.map(\.frame))
            XCTAssertEqual(prepared.pages, page.pages)
            XCTAssertEqual(chart, before)
            XCTAssertEqual(chart.displayedMeasureNumber(for: try XCTUnwrap(chart.measures.first?.id)), 1)
        }
    }

    func testDensePageHasNoSeparateLabelOrObstacleBudget() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Dense number page", measureCount: 128, layoutStyle: style)
            let ids = chart.measures.map(\.id)
            let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { offset, id in
                (id, Double(offset) / 128...Double(offset + 1) / 128)
            })
            XCTAssertTrue(chart.adoptPaperMeasureLayout([positions]),
                "The dense fixture uses real authored paper cells rather than changing page geometry")
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1))
            let before = chart
            let page = layout(chart)
            XCTAssertEqual(page.pages.count, 1)
            XCTAssertEqual(try XCTUnwrap(page.systems.first).measures.compactMap(\.sourceMeasureID), ids)
            XCTAssertEqual(page.systems.flatMap { $0.measureNumberLabels ?? [] }.map(\.number), Array(2...128),
                "Page density and painted-content estimates cannot suppress eligible labels")
            XCTAssertEqual(chart, before)
        }
    }

    func testLongChartsKeepReferencesAndPaintEligibleOrdinalsThrough1000() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Long chart numbering", measureCount: 2_100, layoutStyle: style)
            let page = layout(chart)
            XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: 1))
            let before = chart
            let prepared = LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: chart)
            let labels = prepared.systems.flatMap { $0.measureNumberLabels ?? [] }
            XCTAssertEqual(labels.map(\.number), Array(2...1000),
                "A chart beyond the old whole-chart budget still paints every requested ordinal through 1000")
            let numbers = ChartMeasureNumberDisplay.numbers(in: chart)
            XCTAssertEqual(numbers.count, 2_100)
            XCTAssertEqual(chart.measures.map { numbers[$0.id] }, Array(1...2_100).map(Optional.some))
            XCTAssertEqual(chart.displayedMeasureNumber(for: try XCTUnwrap(chart.measures.last?.id)), 2_100)
            XCTAssertEqual(prepared.systems.map(\.frame), page.systems.map(\.frame))
            XCTAssertEqual(prepared.pages, page.pages)
            XCTAssertEqual(chart, before)
            var legacy = chart
            legacy.measureNumberInterval = Int.max
            let preserved = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(legacy))
            XCTAssertEqual(preserved, legacy)
            XCTAssertEqual(preserved.measureNumberInterval, Int.max)
            XCTAssertEqual(preserved.resolvedMeasureNumberInterval, 1000)
            XCTAssertEqual(LeadSheetMeasureNumberLayoutPolicy.preparing(page, chart: preserved)
                .systems.flatMap { $0.measureNumberLabels ?? [] }.map(\.number), [1000])
        }
    }

    private func layout(_ chart: Chart, continuation: Bool = false) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize,
            includesChordInkContinuationLanes: continuation)
    }

    #if canImport(UIKit) && canImport(PencilKit)
    func testSourceInkAndCoordinateSpacesSurviveDisplayToggleAndReopen() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Saved ink", measureCount: 4, layoutStyle: style)
            let source = archive()
            XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(try PKDrawing(data: source)),
                "The canonical fixture must not trigger the existing legacy ink-color migration")
            XCTAssertEqual(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(source), source,
                "Already-persistent source bytes must be an exact no-op before this feature is exercised")
            let id = try XCTUnwrap(chart.measures.first?.id)
            XCTAssertTrue(chart.appendRecognizedChord(try ChordSymbolParser.parse("Db9/E"),
                rawInput: "Db9/E", to: id, atFraction: 0.2, sourceInkData: source))
            XCTAssertEqual(chart.measure(id: id)?.chordEvents.first?.sourceInkData, source,
                "Establish an exact source baseline before toggling numbers or decoding the chart")
            chart.pageHandwrittenNotationData = source
            chart.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 884, height: 1_040)
            chart.pageHandwrittenHeaderData = source
            chart.pageHandwrittenHeaderCoordinateSpace = PersistentInkCoordinateSpace(width: 884, height: 100)
            chart.pageHandwrittenChordData = source
            chart.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(width: 884, height: 1_040)
            let before = chart
            chart.setShowsMeasureNumbers(true)
            var expected = before
            expected.showsMeasureNumbers = true
            expected.updatedAt = chart.updatedAt
            XCTAssertEqual(chart, expected,
                "The display toggle itself must preserve the entire chart apart from its flag and timestamp")
            let reopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
            XCTAssertEqual(reopened, expected)
            XCTAssertEqual(reopened.pageHandwrittenNotationData, source)
            XCTAssertEqual(reopened.pageHandwrittenHeaderData, source)
            XCTAssertEqual(reopened.pageHandwrittenChordData, source)
            XCTAssertEqual(reopened.measure(id: id)?.chordEvents.first?.sourceInkData, source)
            for interval in [1, 4, 5, 6, 17, 1000] {
                let previous = chart
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                var intervalExpected = previous
                // The effective-one no-op intentionally keeps legacy raw nil.
                if previous.resolvedMeasureNumberInterval != interval {
                    intervalExpected.measureNumberInterval = interval
                    intervalExpected.updatedAt = chart.updatedAt
                }
                XCTAssertEqual(chart, intervalExpected,
                    "Cadence changes must preserve source bytes, spaces, anchors, and all musical fields")
                let intervalReopened = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
                XCTAssertEqual(intervalReopened, intervalExpected)
                XCTAssertEqual(intervalReopened.pageHandwrittenNotationData, source)
                XCTAssertEqual(intervalReopened.pageHandwrittenHeaderData, source)
                XCTAssertEqual(intervalReopened.pageHandwrittenChordData, source)
                XCTAssertEqual(intervalReopened.measure(id: id)?.chordEvents.first?.sourceInkData, source)
            }
        }
    }

    private func archive() -> Data {
        let points = [CGPoint(x: 20, y: 30), CGPoint(x: 40, y: 45), CGPoint(x: 65, y: 32)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: TimeInterval(index) * 0.02,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSince1970: 1_000))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen,
            color: LeadSheetPersistentInkColorPolicy.inkColor), path: path)]).dataRepresentation()
    }
    #endif

    #if canImport(UIKit)
    @MainActor
    func testSharedStaffPaintingAddsNumbersWithoutChangingTheStaffBand() throws {
        for style in ChartLayoutStyle.v1NewChartOptions {
            var chart = Chart.blank(title: "Shared number paint", measureCount: 4, layoutStyle: style)
            let system = try XCTUnwrap(layout(chart).systems.first)
            let off = render(chart: chart, system: system)
            chart.setShowsMeasureNumbers(true)
            let renderer = LeadSheetNotationRenderer(chart: chart)
            XCTAssertEqual(renderer.measureNumberLayouts(for: system).map(\.number), [2, 3, 4])
            let on = render(chart: chart, system: system)
            XCTAssertNotEqual(try XCTUnwrap(off.pngData()), try XCTUnwrap(on.pngData()),
                "The shared staff-paint seam used by editor and PDF must actually paint the enabled numbers")
            // The number now belongs in available space directly above the
            // actual staff/barline. The staff pixels themselves stay exact;
            // the native saved-chart replay separately protects painted chords.
            let bandTop = try XCTUnwrap(system.measures.map(\.staffFrame.minY).min())
            let bandBottom = try XCTUnwrap(system.measures.map(\.staffFrame.maxY).max())
            let band = CGRect(x: system.frame.minX, y: bandTop,
                width: system.frame.width, height: bandBottom - bandTop).integral
            XCTAssertEqual(try XCTUnwrap(crop(off, to: band).pngData()),
                try XCTUnwrap(crop(on, to: band).pngData()),
                "Numbers must not alter pixels in the existing staff/notation band")
            for interval in [4, 5, 6, 17, 1000] {
                XCTAssertTrue(chart.setMeasureNumberDisplay(shows: true, interval: interval))
                let expected = (2...4).filter { $0 % interval == 0 }
                XCTAssertEqual(LeadSheetNotationRenderer(chart: chart)
                    .measureNumberLayouts(for: system).map(\.number), expected)
                let sparse = render(chart: chart, system: system)
                if expected.isEmpty {
                    XCTAssertEqual(try XCTUnwrap(sparse.pngData()), try XCTUnwrap(off.pngData()))
                } else {
                    XCTAssertNotEqual(try XCTUnwrap(sparse.pngData()), try XCTUnwrap(off.pngData()))
                }
                XCTAssertNotEqual(try XCTUnwrap(sparse.pngData()), try XCTUnwrap(on.pngData()),
                    "The shared editor/PDF renderer must omit ineligible labels, not merely change reference text")
                XCTAssertEqual(try XCTUnwrap(crop(sparse, to: band).pngData()),
                    try XCTUnwrap(crop(off, to: band).pngData()))
            }
        }
    }

    @MainActor
    private func render(chart: Chart, system: LeadSheetSystemLayout) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: pageSize, format: format).image { _ in
            LeadSheetNotationRenderer(chart: chart).drawStaffLines(for: system)
        }
    }

    @MainActor
    private func crop(_ image: UIImage, to frame: CGRect) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { _ in
            image.draw(at: CGPoint(x: -frame.minX, y: -frame.minY))
        }
    }
    #endif
}
