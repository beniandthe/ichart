#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Source for the combined batch gate. These are the actual action methods
/// used by the dedicated Form; they do not claim native picker-menu taps.
@MainActor
final class ChartPitchSettingsActionTests: XCTestCase {
    func testInstrumentViewKeepsConcertMusicAndSourceWhileChangingWrittenPitches() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try fixture(style)
            let before = chart
            let sheet = ChartPitchSettingsSheetView(chart: Binding(get: { chart }, set: { chart = $0 }),
                selectedMeasureID: nil)
            sheet.selectInstrument(.bb)
            XCTAssertEqual(chart.documentKey, before.documentKey)
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents), before.measures.flatMap(\.chordEvents))
            XCTAssertEqual(chart.displayedDocumentKey, .dMajor)
            XCTAssertEqual(chart.displayedChordSymbol(for: chart.measures[0].chordEvents[0]).displayText, "D7")
            XCTAssertEqual(chart.chordTranspositionSemitones, 0)
        }
    }

    func testDisplayedChartAndMeasureKeysUseExistingConcertSemanticsAndPreserveSources() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try fixture(style)
            chart.defaultTranspositionView = .bb
            let before = chart
            let target = chart.measures[1].id
            var changedTargets: [UUID] = []
            let sheet = ChartPitchSettingsSheetView(chart: Binding(get: { chart }, set: { chart = $0 }),
                selectedMeasureID: target, onMeasureKeyChangeApplied: { changedTargets.append($0) })
            sheet.applyChartKey(.aMajor)
            XCTAssertEqual(chart.documentKey, .gMajor)
            XCTAssertEqual(chart.displayedDocumentKey, .aMajor)
            XCTAssertEqual(chart.measures[0].chordEvents[0].symbol, try ChordSymbolParser.parse("G7"))
            XCTAssertEqual(chart.measures[0].chordEvents[0].rawInput, "G7")
            sheet.applyMeasureKey(.eMajor)
            XCTAssertEqual(chart.keyChange(atStartOf: target)?.key, .dMajor)
            XCTAssertEqual(chart.displayedEffectiveKey(forMeasureID: target), .eMajor)
            XCTAssertEqual(chart.measures[0].chordEvents[0].symbol, try ChordSymbolParser.parse("G7"))
            XCTAssertEqual(chart.measures[1].chordEvents[0].symbol, try ChordSymbolParser.parse("D7"))
            XCTAssertEqual(chart.measures[0].chordEvents[0].rawInput, "G7")
            XCTAssertEqual(chart.measures[1].chordEvents[0].rawInput, "D7")
            XCTAssertEqual(changedTargets, [target])
            sheet.removeMeasureKey()
            XCTAssertNil(chart.keyChange(atStartOf: target))
            XCTAssertEqual(chart.measures[1].chordEvents[0].symbol, try ChordSymbolParser.parse("G7"))
            XCTAssertEqual(chart.measures[1].chordEvents[0].rawInput, "G7")
            XCTAssertEqual(changedTargets, [target, target])
            assertSourceIdentity(chart, matches: before)
        }
    }

    func testTranspositionsAreCumulativeAndResetDoesNotUndoAppliedPitchChanges() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try fixture(style)
            let before = chart
            let sheet = ChartPitchSettingsSheetView(chart: Binding(get: { chart }, set: { chart = $0 }),
                selectedMeasureID: nil)
            sheet.shiftChords(by: 1)
            XCTAssertNotEqual(chart.measures[0].chordEvents[0].symbol, before.measures[0].chordEvents[0].symbol)
            sheet.shiftChords(by: -1)
            XCTAssertEqual(chart.measures[0].chordEvents[0].symbol, before.measures[0].chordEvents[0].symbol)
            sheet.applyInterval(7)
            XCTAssertEqual(chart.measures[0].chordEvents[0].symbol, try ChordSymbolParser.parse("G7"))
            XCTAssertEqual(chart.measures[0].chordEvents[0].rawInput, "G7")
            sheet.applyInterval(7)
            XCTAssertEqual(chart.measures[0].chordEvents[0].symbol, try ChordSymbolParser.parse("D7"))
            XCTAssertEqual(chart.measures[0].chordEvents[0].rawInput, "D7")
            XCTAssertEqual(chart.documentKey, before.documentKey)
            XCTAssertEqual(chart.chordTranspositionSemitones, 0)
            chart.chordTranspositionSemitones = 3
            let storedChords = chart.measures.flatMap(\.chordEvents)
            sheet.resetLegacyDisplayOffset()
            XCTAssertEqual(chart.chordTranspositionSemitones, 0)
            XCTAssertEqual(chart.measures.flatMap(\.chordEvents), storedChords)
            assertSourceIdentity(chart, matches: before)
        }
    }

    func testMissingSelectedMeasureAndIncompleteSetupAreNonmutating() throws {
        var chart = try fixture(.rhythmSectionSheet)
        let oldTarget = chart.measures[1].id
        var callbacks = 0
        let sheet = ChartPitchSettingsSheetView(chart: Binding(get: { chart }, set: { chart = $0 }),
            selectedMeasureID: oldTarget, onMeasureKeyChangeApplied: { _ in callbacks += 1 })
        chart.systems[0].measures.removeAll { $0.id == oldTarget }
        let withoutTarget = chart
        sheet.applyMeasureKey(.gMajor)
        sheet.removeMeasureKey()
        XCTAssertEqual(chart, withoutTarget)
        XCTAssertEqual(callbacks, 0)

        chart.hasCompletedInitialSetup = false
        let incomplete = chart
        sheet.applyChartKey(.gMajor)
        sheet.selectInstrument(.eb)
        sheet.shiftChords(by: 1)
        sheet.applyInterval(7)
        sheet.resetLegacyDisplayOffset()
        XCTAssertEqual(chart, incomplete)
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Pitch settings fixture", measureCount: 2, layoutStyle: style)
        chart.documentKey = .cMajor
        let points = [CGPoint(x: 12, y: 14), CGPoint(x: 22, y: 26)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 1))
        let ink = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path,
            transform: .identity, mask: nil, randomSeed: 7)]).dataRepresentation()
        for index in chart.systems[0].measures.indices {
            chart.systems[0].measures[index].authoringState = .committed
            chart.systems[0].measures[index].chordEvents = [ChordEvent(id: UUID(),
                symbol: try ChordSymbolParser.parse("C7"), spellingIntent: .explicit,
                startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
                duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
                rawInput: "C7", sourceInkData: ink,
                sourceCandidateSignature: ["C7"], sourceRecognitionPipelineVersion: "pitch-test-v1")]
        }
        return chart
    }

    private func assertSourceIdentity(_ chart: Chart, matches before: Chart,
        file: StaticString = #filePath, line: UInt = #line) {
        let afterEvents = chart.measures.flatMap(\.chordEvents)
        let beforeEvents = before.measures.flatMap(\.chordEvents)
        XCTAssertEqual(chart.measures.map(\.id), before.measures.map(\.id), file: file, line: line)
        XCTAssertEqual(afterEvents.map(\.id), beforeEvents.map(\.id), file: file, line: line)
        // rawInput is the current canonical spelling after an intentional
        // pitch change; original recognition ink and provenance stay intact.
        XCTAssertEqual(afterEvents.map(\.rawInput),
            afterEvents.map { Optional($0.symbol.displayText) }, file: file, line: line)
        XCTAssertEqual(afterEvents.map(\.sourceInkData), beforeEvents.map(\.sourceInkData), file: file, line: line)
        XCTAssertEqual(afterEvents.map(\.sourceCandidateSignature),
            beforeEvents.map(\.sourceCandidateSignature), file: file, line: line)
        XCTAssertEqual(afterEvents.map(\.sourceRecognitionPipelineVersion),
            beforeEvents.map(\.sourceRecognitionPipelineVersion), file: file, line: line)
    }
}
#endif
