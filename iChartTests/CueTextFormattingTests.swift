import XCTest
@testable import iChart

final class CueTextFormattingTests: XCTestCase {
    func testLegacyCueDecodeKeepsAbsentFormattingAndAnchorBasedAlignment() throws {
        for position in CuePosition.allCases {
            let cue = CueText(id: UUID(), text: "Legacy cue", anchorMeasureID: UUID(), position: position,
                emphasis: .strong, scale: 1.5, beatFraction: 0.375, verticalOffset: -12,
                rawInput: "Legacy cue")
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(cue)) as? [String: Any])
            json.removeValue(forKey: "formatting")
            let decoded = try JSONDecoder().decode(CueText.self, from: JSONSerialization.data(withJSONObject: json))
            XCTAssertNil(decoded.formatting)
            XCTAssertEqual(decoded, cue)
            XCTAssertEqual(decoded.resolvedAlignment, position == .trailingEdge ? .right : .left)
            XCTAssertEqual(decoded.emphasis, .strong, "Legacy emphasis remains independent of optional formatting")
            let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded)) as? [String: Any])
            XCTAssertNil(encoded["formatting"], "Untouched cues must retain the legacy archive shape")
        }
    }

    func testFormattingRoundTripsAndLegacyReaderIgnoresTheNewOptionalKey() throws {
        for alignment in CueTextAlignment.allCases {
            var cue = CueText(id: UUID(), text: "Horns\nenter softly", anchorMeasureID: UUID(), position: .below,
                emphasis: .subtle, scale: 1.25, beatFraction: 0.5, verticalOffset: 16,
                rawInput: "Horns\nenter softly")
            cue.formatting = CueTextFormatting(isBold: true, isItalic: true, alignment: alignment)
            let data = try JSONEncoder().encode(cue)
            XCTAssertEqual(try JSONDecoder().decode(CueText.self, from: data), cue)
            XCTAssertEqual(cue.resolvedAlignment, alignment)
            let old = try JSONDecoder().decode(LegacyCueReader.self, from: data)
            XCTAssertEqual(old.id, cue.id)
            XCTAssertEqual(old.text, cue.text)
            XCTAssertEqual(old.anchorMeasureID, cue.anchorMeasureID)
            XCTAssertEqual(old.scale, cue.scale)
            XCTAssertEqual(old.emphasis, cue.emphasis)
            XCTAssertEqual(old.rawInput, cue.rawInput)
        }
    }

    func testFlagsDoNotOverrideLegacyAlignmentUnlessAlignmentIsExplicit() {
        var cue = CueText(id: UUID(), text: "Cue", anchorMeasureID: UUID(), position: .trailingEdge, emphasis: .normal)
        cue.formatting = CueTextFormatting(isBold: true, isItalic: true)
        XCTAssertEqual(cue.resolvedAlignment, .right)
        cue.position = .above
        XCTAssertEqual(cue.resolvedAlignment, .left)
        cue.formatting?.alignment = .center
        XCTAssertEqual(cue.resolvedAlignment, .center)
    }

    func testEditingRequestCapturesAppearanceWithoutMutatingTheChart() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try fixture(style)
            let cueID = chart.cueTexts[0].id
            let formatting = CueTextFormatting(isBold: true, isItalic: false, alignment: .right)
            XCTAssertTrue(chart.setCueTextFormatting(cueID, to: formatting))
            let original = chart
            let request = try XCTUnwrap(EditorCueTextEntryRequest.editing(in: chart, cueTextID: cueID, callerTool: .select))
            XCTAssertEqual(request.initialScale, 1.5)
            XCTAssertEqual(request.initialFormatting, formatting)
            XCTAssertEqual(request.initialText, "Original cue")
            XCTAssertEqual(chart, original, "Opening or cancelling a draft cannot apply its appearance")
        }
    }

    func testApplyingTextAndAppearanceEditsOnlyTheCapturedCueAtomically() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try fixture(style)
            let original = chart
            let cueID = chart.cueTexts[0].id
            let request = try XCTUnwrap(EditorCueTextEntryRequest.editing(in: chart, cueTextID: cueID, callerTool: .text))
            let formatting = CueTextFormatting(isBold: true, isItalic: true, alignment: .center)
            XCTAssertEqual(request.apply(text: "  Horns\nenter softly  ", scale: 1.75, formatting: formatting, to: &chart), cueID)
            var expected = original.cueTexts[0]
            expected.text = "Horns\nenter softly"
            expected.rawInput = expected.text
            expected.scale = 1.75
            expected.formatting = formatting
            XCTAssertEqual(chart.cueText(id: cueID), expected)
            XCTAssertEqual(chart.systems, original.systems, "Text formatting cannot edit measure ownership or music")
            XCTAssertEqual(chart.cueTexts.count, original.cueTexts.count)
            XCTAssertEqual(try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart)), chart)
        }
    }

    func testAddingFormattedCueKeepsTheFrozenDestinationAndDefaults() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = try fixture(style)
            let target = chart.measures[1].id
            let request = try XCTUnwrap(EditorCueTextEntryRequest.adding(in: chart,
                placement: .init(measureID: target, position: nil, beatFraction: 0.375),
                position: .above, callerTool: .text))
            XCTAssertEqual(request.initialScale, CueText.defaultScale)
            XCTAssertNil(request.initialFormatting)
            let formatting = CueTextFormatting(isBold: false, isItalic: true, alignment: .center)
            let cueID = try XCTUnwrap(request.apply(text: "New cue", scale: 1.25, formatting: formatting, to: &chart))
            let cue = try XCTUnwrap(chart.cueText(id: cueID))
            XCTAssertEqual(cue.anchorMeasureID, target)
            XCTAssertEqual(cue.position, .above)
            XCTAssertEqual(cue.beatFraction, request.placement.beatFraction)
            XCTAssertEqual(cue.scale, 1.25)
            XCTAssertEqual(cue.formatting, formatting)
            XCTAssertTrue(try XCTUnwrap(chart.measure(id: target)).cueTextIDs.contains(cueID))
        }
    }

    func testRejectedEmptyOrStaleAppearanceApplyLeavesTheWholeChartUnchanged() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let source = try fixture(style)
            let id = source.cueTexts[0].id
            let request = try XCTUnwrap(EditorCueTextEntryRequest.editing(in: source, cueTextID: id, callerTool: .select))
            let formatting = CueTextFormatting(isBold: true, isItalic: true, alignment: .right)
            var empty = source
            XCTAssertNil(request.apply(text: " \n ", scale: 1.8, formatting: formatting, to: &empty))
            XCTAssertEqual(empty, source)
            var differentChart = source
            differentChart.id = UUID()
            let differentOriginal = differentChart
            XCTAssertNil(request.apply(text: "Keep draft", scale: 1.8, formatting: formatting, to: &differentChart))
            XCTAssertEqual(differentChart, differentOriginal)
            var removed = source
            XCTAssertTrue(removed.deleteCueText(id))
            let removedOriginal = removed
            XCTAssertNil(request.apply(text: "Keep draft", scale: 1.8, formatting: formatting, to: &removed))
            XCTAssertEqual(removed, removedOriginal)
        }
    }

    func testTextOnlyApplyRetainsAppearanceAndExplicitNilCanClearFormatting() throws {
        var chart = try fixture(.simpleChordSheet)
        let id = chart.cueTexts[0].id
        let formatting = CueTextFormatting(isBold: true, isItalic: true, alignment: .center)
        XCTAssertTrue(chart.setCueTextFormatting(id, to: formatting))
        let request = try XCTUnwrap(EditorCueTextEntryRequest.editing(in: chart, cueTextID: id, callerTool: .select))
        XCTAssertEqual(request.apply(text: "Text only", to: &chart), id)
        XCTAssertEqual(chart.cueText(id: id)?.formatting, formatting)
        XCTAssertEqual(chart.cueText(id: id)?.scale, 1.5)
        XCTAssertEqual(request.apply(text: "Back to default", scale: 1, formatting: nil, to: &chart), id)
        XCTAssertNil(chart.cueText(id: id)?.formatting)
        XCTAssertEqual(chart.cueText(id: id)?.emphasis, .strong)
    }

    func testAppearanceApplyUsesExistingScaleLimitsWithoutChangingPlacement() throws {
        for proposed in [-20.0, 20] {
            var chart = try fixture(.rhythmSectionSheet)
            let original = chart.cueTexts[0]
            let request = try XCTUnwrap(EditorCueTextEntryRequest.editing(in: chart, cueTextID: original.id, callerTool: .text))
            XCTAssertEqual(request.apply(text: original.text, scale: proposed, formatting: nil, to: &chart), original.id)
            let cue = try XCTUnwrap(chart.cueText(id: original.id))
            XCTAssertEqual(cue.scale, CueText.clampedScale(proposed))
            XCTAssertEqual(cue.horizontalPlacement, original.horizontalPlacement)
            XCTAssertEqual(cue.manualVerticalOffset, original.manualVerticalOffset)
            XCTAssertEqual(cue.anchorMeasureID, original.anchorMeasureID)
        }
    }

    func testNonfiniteScaleRejectsTextAndFormattingWithoutAnyPartialEdit() throws {
        for proposed in [Double.nan, .infinity, -.infinity] {
            var chart = try fixture(.rhythmSectionSheet)
            let original = chart
            let request = try XCTUnwrap(EditorCueTextEntryRequest.editing(in: chart,
                cueTextID: chart.cueTexts[0].id, callerTool: .text))
            XCTAssertNil(request.apply(text: "Do not apply", scale: proposed,
                formatting: CueTextFormatting(isBold: true, alignment: .right), to: &chart))
            XCTAssertEqual(chart, original)
        }
    }

    private func fixture(_ style: ChartLayoutStyle) throws -> Chart {
        var chart = Chart.blank(title: "Cue appearance", measureCount: 3, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        let target = chart.measures[1].id
        let cueID = try XCTUnwrap(chart.addCueText("Original cue", anchorMeasureID: target,
            position: .above, emphasis: .strong, atFraction: 0.375))
        XCTAssertTrue(chart.updateCueText(cueID, scale: 1.5))
        XCTAssertTrue(chart.setCueTextManualVerticalOffset(cueID, to: -90))
        XCTAssertTrue(chart.moveCueText(cueID, to: target, atFraction: 0.375,
            horizontalPlacement: .init(region: .measure, fraction: 0.35, wrapWidth: 150)))
        return chart
    }

    private struct LegacyCueReader: Decodable {
        let id: UUID
        let text: String
        let anchorMeasureID: UUID
        let position: CuePosition
        let emphasis: CueEmphasis
        let scale: Double
        let beatFraction: Double?
        let verticalOffset: Double
        let rawInput: String?
        let horizontalPlacement: CueTextHorizontalPlacement?
        let manualVerticalOffset: Double?
    }
}
