import XCTest

/// Runs the app in another process. Use a disposable Simulator with Debug,
/// ICHART_PAID_SUBSCRIPTION and ICHART_LOCAL_PLAN_QA, never a release artifact.
/// The fixed local fixture proves conversion interaction, not billing access.
final class PDFConversionStyleChoiceUITests: XCTestCase {
    private let fixtureTitle = "PDF Style Choice UI Fixture"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testBothChartStylesSaveReopenAndKeepTheirOriginalPDF() throws {
        for style in ["rhythmSectionSheet", "simpleChordSheet"] {
            try exerciseConversion(style: style, narrow: false)
        }
    }

    @MainActor
    func testNarrowReviewKeepsCorrectionsThroughStyleCardEdgeTapsAndSave() throws {
        try exerciseConversion(style: "rhythmSectionSheet", narrow: true)
    }

    @MainActor
    func testExactMajorAndMinorMajorKeyboardCorrectionSavesInBothChartStyles() throws {
        for style in ["simpleChordSheet", "rhythmSectionSheet"] {
            let app = try openFixtureReview(narrow: false,
                fixtureArgument: "-iChartPDFConversionUIChordPair", delayChartWarmup: true)
            defer { app.terminate() }
            try selectStyle(style, in: app)
            assertCanvasReady(in: app)
            let first = app.buttons["pdf.editable-chart.select-measure.1"]
            XCTAssertTrue(first.isHittable, "A valid but potentially wrong read must remain editable")
            first.tap()
            let field = app.textFields["pdf.editable-chart.measure.1"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Bbmaj7 Bm")
            try replaceThroughKeyboard(field, with: "Bbmaj7 Bm(maj7)", in: app)

            let other = style == "simpleChordSheet" ? "rhythmSectionSheet" : "simpleChordSheet"
            try selectStyle(other, in: app)
            XCTAssertEqual(field.value as? String, "Bbmaj7 Bm(maj7)")
            try selectStyle(style, in: app)
            XCTAssertEqual(field.value as? String, "Bbmaj7 Bm(maj7)",
                "Style changes must preserve the complete adjacent-chord correction")
            finishMeasureEditing(in: app)
            let preview = app.buttons["pdf.editable-chart.select-measure.1"]
            XCTAssertTrue((preview.value as? String)?.contains("Bb△7") == true)
            XCTAssertTrue((preview.value as? String)?.contains("B-△7") == true,
                "The native chart measure must retain the distinct minor-major seventh")
            XCTAssertTrue((app.buttons["pdf.editable-chart.select-measure.2"].value as? String)?
                .contains("D7") == true, "Correcting one measure must retain its neighbor")
            let save = app.buttons["pdf.editable-chart.save"]
            waitForEnabled(save, true)
            attach(app, name: "Chart-first \(style) exact adjacent major and minor-major correction")
            save.tap()
            try assertSavedConversionAndOriginal(style: style, in: app, expectsPendingWarmup: true)
        }
    }

    @MainActor
    func testFirstKeyboardTapReceivesTypingBeforeAndAfterMeasureHandoffInBothChartStyles() throws {
        for style in ["simpleChordSheet", "rhythmSectionSheet"] {
            let app = try openFixtureReview(narrow: false,
                fixtureArgument: "-iChartPDFConversionUIChordPair")
            defer { app.terminate() }
            try selectStyle(style, in: app)
            assertCanvasReady(in: app)
            let first = app.buttons["pdf.editable-chart.select-measure.1"]
            let field = app.textFields["pdf.editable-chart.measure.1"]
            XCTAssertFalse(field.exists)
            XCTAssertTrue(first.isHittable)
            first.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Bbmaj7 Bm")
            let originalPreview = try XCTUnwrap(first.value as? String)
            try assertFirstKeyboardAndValidationRetainFocus(field, in: app)
            attach(app, name: "\(style) first field tap and invalid-valid typing retain focus")
            finishMeasureEditing(in: app, requiresActiveKeyboard: true)
            XCTAssertEqual(first.value as? String, originalPreview)

            first.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Bbmaj7 Bm")
            try assertFirstKeyboardAndValidationRetainFocus(field, in: app)
            attach(app, name: "\(style) reselected measure repeats first-action focus and validation")
            finishMeasureEditing(in: app, requiresActiveKeyboard: true)
            XCTAssertEqual(first.value as? String, originalPreview)

            let cancel = app.buttons["pdf.editable-chart.cancel"]
            XCTAssertTrue(cancel.isHittable)
            cancel.tap()
            XCTAssertTrue(app.buttons["pdf.preview.done"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.navigationBars[fixtureTitle].exists)
            app.buttons["pdf.preview.done"].tap()
            XCTAssertTrue(app.buttons["Open \(fixtureTitle)"].waitForExistence(timeout: 10),
                "Cancelling this keyboard test must retain the original PDF")
            app.buttons["Charts"].tap()
            assertNoConvertedChart(in: app)
        }
    }

    @MainActor
    func testChartFirstUnresolvedCorrectionAndInvalidCancelPreserveTheOriginalPDF() throws {
        let app = try openFixtureReview(narrow: true,
            fixtureArgument: "-iChartPDFConversionUIUnresolved")
        defer { app.terminate() }
        assertCanvasReady(in: app)
        let first = app.buttons["pdf.editable-chart.select-measure.1"]
        let save = app.buttons["pdf.editable-chart.save"]
        waitForEnabled(save, false)
        let unresolvedValue = first.value as? String ?? ""
        XCTAssertTrue(unresolvedValue.contains("Bbmaj7 Bm?"),
            "The populated measure must retain the unresolved source text: \(unresolvedValue)")
        XCTAssertTrue(unresolvedValue.contains("Chord 2 isn't recognized."),
            "The measure must expose its specific unresolved-chord issue: \(unresolvedValue)")
        attach(app, name: "Narrow Simple populated chart with unresolved measure and disabled Save")

        // The small warning is painted on the chart. The complete native
        // measure is the touch target, including the warning's visible area.
        XCTAssertTrue(first.isHittable)
        let nextCheck = app.buttons["pdf.editable-chart.next-issue"]
        XCTAssertTrue(nextCheck.isHittable)
        nextCheck.tap()
        let field = app.textFields["pdf.editable-chart.measure.1"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Bbmaj7 Bm?")
        try selectStyle("rhythmSectionSheet", in: app)
        XCTAssertEqual(field.value as? String, "Bbmaj7 Bm?")
        waitForEnabled(save, false)
        attach(app, name: "Narrow Rhythm retains the unresolved measure and its correction controls")
        try compareOriginalAndReturn(in: app, expectedInput: "Bbmaj7 Bm?")

        try replaceThroughKeyboard(field, with: "Bbmaj7 Bm(maj7)", in: app)
        finishMeasureEditing(in: app)
        waitForEnabled(save, true)
        let corrected = app.buttons["pdf.editable-chart.select-measure.1"]
        let correctedValue = corrected.value as? String ?? ""
        XCTAssertFalse(correctedValue.contains("Chord 2 isn't recognized."),
            "Correcting the chord must clear the specific issue: \(correctedValue)")
        XCTAssertFalse(correctedValue.contains("Bm?"))
        XCTAssertTrue(correctedValue.contains("Bb△7"))
        XCTAssertTrue((corrected.value as? String)?.contains("B-△7") == true)
        attach(app, name: "Narrow Rhythm corrected chart removes its issue marker and enables Save")

        corrected.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try replaceThroughKeyboard(field, with: "Bbmaj7 Bm(maj7", in: app)
        waitForEnabled(save, false)
        try selectStyle("simpleChordSheet", in: app)
        XCTAssertEqual(field.value as? String, "Bbmaj7 Bm(maj7")
        try selectStyle("rhythmSectionSheet", in: app)
        XCTAssertEqual(field.value as? String, "Bbmaj7 Bm(maj7")
        try compareOriginalAndReturn(in: app, expectedInput: "Bbmaj7 Bm(maj7")
        waitForEnabled(save, false)
        attach(app, name: "Narrow invalid typed correction retained before Cancel")
        app.buttons["pdf.editable-chart.cancel"].tap()
        XCTAssertTrue(app.buttons["pdf.preview.done"].waitForExistence(timeout: 10))
        app.buttons["pdf.preview.done"].tap()
        XCTAssertTrue(app.buttons["Open \(fixtureTitle)"].waitForExistence(timeout: 10),
            "Cancelling review keeps the saved source PDF in the library")
        app.buttons["Charts"].tap()
        assertNoConvertedChart(in: app)

        // Keep the same UUID namespace. The fixture must load its existing PDF
        // and empty chart store rather than overwriting or reseeding them.
        app.terminate()
        app.launch()
        assertNoConvertedChart(in: app)
        openOriginalAndConvert(in: app)
        assertCanvasReady(in: app)
        waitForEnabled(app.buttons["pdf.editable-chart.save"], false)
        app.buttons["pdf.editable-chart.select-measure.1"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Bbmaj7 Bm?",
            "A fresh conversion must read the unchanged source, not the cancelled partial correction")
        attach(app, name: "Reopened source retains its original unresolved spelling after Cancel")
    }

    @MainActor
    private func exerciseConversion(style: String, narrow: Bool) throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("PDF conversion style interaction uses an isolated disposable Simulator fixture only.")
        #else
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-iChartEditorUIPreview", "-iChartPDFConversionUIPreview",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-iChartChartPreviewMode", "collapsed", "-iChartChartsWorkspaceMode", "charts",
            "-iChartHasSeenAccountLanding", "NO", "-iChartHasSeenGuidedTourOffer", "YES"
        ] + (narrow ? ["-iChartPDFConversionUINarrow"] : [])
        app.launchEnvironment["ICHART_PDF_CONVERSION_UI_RUN_ID"] = UUID().uuidString
        app.launch()
        defer { app.terminate() }

        let pdfs = app.buttons["PDFs"]
        XCTAssertTrue(pdfs.waitForExistence(timeout: 20))
        pdfs.tap()
        let original = app.buttons["Open \(fixtureTitle)"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        let convert = app.buttons["pdf.preview.create-editable-chart"]
        XCTAssertTrue(convert.waitForExistence(timeout: 10))
        XCTAssertTrue(convert.isEnabled, "This local interaction fixture requires the explicit Simulator QA build lane")
        convert.tap()

        let simple = app.buttons["pdf.editable-chart.style-simpleChordSheet"]
        let rhythm = app.buttons["pdf.editable-chart.style-rhythmSectionSheet"]
        XCTAssertTrue(simple.waitForExistence(timeout: 15))
        XCTAssertTrue(rhythm.exists)
        XCTAssertEqual(simple.value as? String, "Selected")
        XCTAssertEqual(rhythm.value as? String, "Not selected")
        if narrow {
            XCTAssertTrue(app.segmentedControls["pdf.editable-chart.source-toggle"].exists,
                "The complete review workspace, not only a hosted selector, must use its narrow route")
            XCTAssertLessThanOrEqual(simple.frame.width, 390)
            XCTAssertGreaterThan(abs(simple.frame.midY - rhythm.frame.midY), 20,
                "The narrow review must stack both full style choices")
        }

        let firstMeasure = app.buttons["pdf.editable-chart.select-measure.1"]
        XCTAssertTrue(firstMeasure.waitForExistence(timeout: 5))
        assertCanvasReady(in: app)
        firstMeasure.tap()
        let field = app.textFields["pdf.editable-chart.measure.1"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Cmaj7")
        try replaceThroughKeyboard(field, with: "Ebmaj7", in: app)
        let doneTyping = app.buttons["Done typing"]
        XCTAssertTrue(doneTyping.waitForExistence(timeout: 4))
        doneTyping.tap()

        try tapCardEdge(rhythm)
        XCTAssertEqual(rhythm.value as? String, "Selected")
        XCTAssertEqual(field.value as? String, "Ebmaj7", "Changing style retains the active measure correction")
        try tapCardEdge(simple)
        XCTAssertEqual(simple.value as? String, "Selected")
        XCTAssertEqual(field.value as? String, "Ebmaj7")
        if style == "rhythmSectionSheet" { try tapCardEdge(rhythm) }
        attach(app, name: "\(narrow ? "Narrow" : "Standard") review chooses \(style) and retains Ebmaj7")
        let doneEditing = app.buttons["pdf.editable-chart.done-editing"]
        if doneEditing.exists { doneEditing.tap() }
        let save = app.buttons["pdf.editable-chart.save"]
        XCTAssertTrue(save.isEnabled)
        save.tap()

        let exit = app.buttons["Exit Chart"]
        XCTAssertTrue(exit.waitForExistence(timeout: 20), "Successful save follows the normal route into the converted chart")
        exit.tap()
        let expectedStyle = style == "rhythmSectionSheet" ? "Rhythm Section Sheet" : "Simple Chord Sheet"
        assertSavedRow(in: app, style: expectedStyle)

        // Keep the UUID namespace on a second real process launch. The fixture
        // loads this saved snapshot; it never resets/reseeds saved charts.
        app.terminate()
        app.launch()
        assertSavedRow(in: app, style: expectedStyle)
        attach(app, name: "Reopened saved \(expectedStyle) library row")
        let menu = app.buttons["Chart actions"]
        XCTAssertTrue(menu.exists)
        menu.tap()
        let viewOriginal = app.buttons["View Original PDF"]
        XCTAssertTrue(viewOriginal.waitForExistence(timeout: 5), "Saved conversion retains its linked source PDF")
        viewOriginal.tap()
        XCTAssertTrue(app.buttons["pdf.preview.done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars[fixtureTitle].exists)
        attach(app, name: "Reopened \(expectedStyle) retains its original PDF")
        #endif
    }

    @MainActor
    private func openFixtureReview(narrow: Bool, fixtureArgument: String, delayChartWarmup: Bool = false) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Chart-first correction uses an isolated disposable Simulator fixture only.")
        #else
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-iChartEditorUIPreview", "-iChartPDFConversionUIPreview", fixtureArgument,
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-iChartChartPreviewMode", "collapsed", "-iChartChartsWorkspaceMode", "charts",
            "-iChartHasSeenAccountLanding", "NO", "-iChartHasSeenGuidedTourOffer", "YES"
        ] + (narrow ? ["-iChartPDFConversionUINarrow"] : [])
        if delayChartWarmup { app.launchArguments.append("-iChartPDFConversionUIDelayOpenWarmup") }
        app.launchEnvironment["ICHART_PDF_CONVERSION_UI_RUN_ID"] = UUID().uuidString
        app.launch()
        openOriginalAndConvert(in: app)
        XCTAssertTrue(app.buttons["pdf.editable-chart.style-simpleChordSheet"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["pdf.editable-chart.style-simpleChordSheet"].value as? String, "Selected")
        return app
        #endif
    }

    @MainActor
    private func openOriginalAndConvert(in app: XCUIApplication) {
        let pdfs = app.buttons["PDFs"]
        XCTAssertTrue(pdfs.waitForExistence(timeout: 20))
        pdfs.tap()
        let original = app.buttons["Open \(fixtureTitle)"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        original.tap()
        let convert = app.buttons["pdf.preview.create-editable-chart"]
        XCTAssertTrue(convert.waitForExistence(timeout: 10))
        XCTAssertTrue(convert.isEnabled)
        convert.tap()
    }

    @MainActor
    private func assertCanvasReady(in app: XCUIApplication) {
        let canvas = app.descendants(matching: .any)
            .matching(identifier: "pdf.editable-chart.chart-canvas").firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 15), "Review must display its populated chart")
        XCTAssertGreaterThan(canvas.frame.width, 100)
        XCTAssertGreaterThan(canvas.frame.height, 100)
        let measure = app.buttons["pdf.editable-chart.select-measure.1"]
        XCTAssertTrue(measure.waitForExistence(timeout: 5))
        XCTAssertTrue(measure.isHittable, "The chart's native measure target must accept a real tap")
    }

    @MainActor
    private func selectStyle(_ style: String, in app: XCUIApplication) throws {
        let button = app.buttons["pdf.editable-chart.style-\(style)"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        try tapCardEdge(button)
        XCTAssertEqual(button.value as? String, "Selected")
    }

    @MainActor
    private func assertFirstKeyboardAndValidationRetainFocus(_ field: XCUIElement,
                                                            in app: XCUIApplication) throws {
        let before = try XCTUnwrap(field.value as? String)
        XCTAssertFalse(before.contains("?"))
        let save = app.buttons["pdf.editable-chart.save"]
        waitForEnabled(save, true)
        let keyboardHidden = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [keyboardHidden], timeout: 4), .completed)
        assertNoChordInputModes(in: app)
        XCTAssertTrue(field.isHittable)
        // One actual field tap admits the keyboard. No mode button or retry
        // repairs admission; the blank trailing body puts the caret last.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        app.typeText("?")
        let invalid = try XCTUnwrap(field.value as? String)
        XCTAssertEqual(invalid.count, before.count + 1)
        XCTAssertEqual(invalid.replacingOccurrences(of: "?", with: ""), before,
            "The actual keystroke must reach this exact field without replacing its chords")
        waitForEnabled(save, false)
        // SwiftUI Label gives both its decorative icon and message this ID.
        // Visibility belongs to the readable message, not the icon's hit point.
        let issue = app.staticTexts["pdf.editable-chart.measure-issue.1"]
        XCTAssertTrue(issue.waitForExistence(timeout: 4))
        if !issue.isHittable {
            attach(app, name: "Invalid-input issue visibility with active keyboard")
            let diagnostic = XCTAttachment(string: "issue=\(issue.frame), field=\(field.frame), keyboard=\(app.keyboards.firstMatch.frame), app=\(app.frame)\n" + app.debugDescription)
            diagnostic.name = "Invalid-input issue geometry and foreground hierarchy"
            diagnostic.lifetime = .keepAlways
            add(diagnostic)
        }
        XCTAssertTrue(issue.isHittable, "Invalid input must produce a visible review issue")
        XCTAssertTrue(issue.label.contains("isn't recognized"))
        XCTAssertTrue(app.frame.contains(issue.frame), "The complete validation message stays on screen")
        XCTAssertLessThanOrEqual(issue.frame.maxY, app.keyboards.firstMatch.frame.minY,
            "The complete validation message stays above the active keyboard")
        // Observe validation, then type again with no tap, focus call or mode
        // action between chunks. The same editing session must still own input.
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(field.value as? String, before)
        waitForEnabled(save, true)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
    }

    @MainActor
    private func replaceThroughKeyboard(_ field: XCUIElement, with correction: String,
                                        in app: XCUIApplication) throws {
        XCTAssertTrue(field.isHittable)
        assertNoChordInputModes(in: app)
        let original = try XCTUnwrap(field.value as? String)
        XCTAssertFalse(original.isEmpty)
        // Chord fields use their full editable body; there are no trailing
        // Keyboard/Scribble buttons to work around.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count))
        let expectedPlaceholder = "Chords separated by spaces"
        XCTAssertEqual(field.placeholderValue, expectedPlaceholder)
        // Keyboard delivery can finish before the accessibility value catches
        // up. Observe the exact empty state before typing a replacement; do
        // not refocus, send extra deletes, or bypass the real editing path.
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let value = field.value as? String else { return false }
            return value.isEmpty || value == expectedPlaceholder
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 4), .completed,
            "The actual field must finish clearing before replacement")
        let clearedValue = try XCTUnwrap(field.value as? String)
        XCTAssertTrue(clearedValue.isEmpty || clearedValue == expectedPlaceholder,
            "Real delete keystrokes must clear both existing chords before replacement")
        let prefix = String(correction.dropLast())
        app.typeText(prefix)
        XCTAssertEqual(field.value as? String, prefix)
        if correction.hasSuffix(")") { waitForEnabled(app.buttons["pdf.editable-chart.save"], false) }
        app.typeText(String(correction.suffix(1)))
        XCTAssertEqual(field.value as? String, correction)
    }

    @MainActor
    private func assertNoChordInputModes(in app: XCUIApplication) {
        for title in ["Keyboard", "Scribble"] {
            let visible = app.buttons.matching(NSPredicate(format: "label == %@", title))
                .allElementsBoundByIndex.filter { $0.isHittable }
            XCTAssertTrue(visible.isEmpty, "Chord correction must not offer a \(title) mode button")
        }
    }

    @MainActor
    private func finishMeasureEditing(in app: XCUIApplication, requiresActiveKeyboard: Bool = false) {
        let done = app.buttons["pdf.editable-chart.done-editing"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.isHittable)
        let keyboardPredicate = NSPredicate(format: "elementType == %@",
            NSNumber(value: XCUIElement.ElementType.keyboard.rawValue))
        let measureFieldPredicate = NSPredicate(format: "elementType == %@ AND identifier == %@",
            NSNumber(value: XCUIElement.ElementType.textField.rawValue), "pdf.editable-chart.measure.1")
        let activeInputs = app.descendants(matching: .any).matching(
            NSCompoundPredicate(orPredicateWithSubpredicates: [keyboardPredicate, measureFieldPredicate]))
        XCTAssertEqual(activeInputs.matching(measureFieldPredicate).count, 1,
            "The dismissal query must include the exact active measure field before Done")
        if requiresActiveKeyboard {
            XCTAssertTrue(app.keyboards.firstMatch.exists,
                "The dedicated admission check must tap review Done with its keyboard still active")
            XCTAssertGreaterThan(activeInputs.matching(keyboardPredicate).count, 0,
                "The dismissal query must include the active keyboard before Done")
        }
        done.tap()
        // Poll both targets through one query; serial global accessibility
        // lookups can consume the bound after the controls visibly dismiss.
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            activeInputs.count == 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 4), .completed,
            "Review Done must dismiss both the active keyboard and inspector within one four-second bound")
    }

    @MainActor
    private func compareOriginalAndReturn(in app: XCUIApplication, expectedInput: String) throws {
        let source = app.segmentedControls["pdf.editable-chart.source-toggle"]
        XCTAssertTrue(source.exists)
        let original = source.buttons["Original PDF"]
        XCTAssertTrue(original.isHittable)
        original.tap()
        XCTAssertTrue(original.isSelected)
        attach(app, name: "Narrow Original PDF comparison retains the selected measure's source context")
        source.buttons["Chart"].tap()
        let field = app.textFields["pdf.editable-chart.measure.1"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, expectedInput,
            "Comparing the source must preserve the complete in-progress correction")
    }

    @MainActor
    private func waitForEnabled(_ control: XCUIElement, _ enabled: Bool) {
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == %@", NSNumber(value: enabled)), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    private func assertNoConvertedChart(in app: XCUIApplication) {
        let empty = app.staticTexts["No Charts Yet"]
        XCTAssertTrue(empty.waitForExistence(timeout: 15),
            "Wait for the actual empty Charts surface before asserting that Cancel saved nothing")
        XCTAssertTrue(empty.isHittable)
        let charts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chart.library.open."))
        XCTAssertEqual(charts.count, 0, "Cancel must not insert or persist a converted chart")
    }

    @MainActor
    private func assertSavedConversionAndOriginal(style: String, in app: XCUIApplication, expectsPendingWarmup: Bool = false) throws {
        let exit = app.buttons["Exit Chart"]
        XCTAssertTrue(exit.waitForExistence(timeout: 20))
        if expectsPendingWarmup {
            let pending = app.staticTexts["app.ui-test.warmup-pending"]
            XCTAssertTrue(pending.waitForExistence(timeout: 2),
                "The real editor must open while the deliberately delayed optional warmup remains active")
            XCTAssertEqual(pending.label, "UI test: optional font warmup pending")
            attach(app, name: "\(style) editor opens before delayed optional font warmup finishes")
        }
        exit.tap()
        let title = style == "rhythmSectionSheet" ? "Rhythm Section Sheet" : "Simple Chord Sheet"
        assertSavedRow(in: app, style: title)
        app.terminate()
        app.launch()
        assertSavedRow(in: app, style: title)
        app.buttons["Chart actions"].tap()
        let source = app.buttons["View Original PDF"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap()
        XCTAssertTrue(app.buttons["pdf.preview.done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars[fixtureTitle].exists)
        attach(app, name: "Exact-pair \(title) saved and reopened with original source")
    }

    @MainActor
    private func tapCardEdge(_ card: XCUIElement) throws {
        XCTAssertTrue(card.isHittable)
        XCTAssertGreaterThan(card.frame.width, 100)
        let fullTarget = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            card.frame.height >= 44
        }, object: nil)
        let targetReady = XCTWaiter.wait(for: [fullTarget], timeout: 4)
        if targetReady != .completed {
            let app = XCUIApplication()
            attach(app, name: "Style target below 44 points before edge tap")
            let diagnostic = XCTAttachment(string: "card=\(card.frame), app=\(app.frame), windows=\(app.windows.allElementsBoundByIndex.map { $0.frame })\n" + app.debugDescription)
            diagnostic.name = "Style target geometry and foreground hierarchy"
            diagnostic.lifetime = .keepAlways
            add(diagnostic)
        }
        XCTAssertEqual(targetReady, .completed,
            "The foreground style target must settle at its complete 44-point height")
        XCTAssertGreaterThanOrEqual(card.frame.height, 44)
        // This lies in the padded background, away from the icon and words.
        card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 4, dy: 4)).tap()
    }

    @MainActor
    private func assertSavedRow(in app: XCUIApplication, style: String) {
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chart.library.open.")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        XCTAssertTrue(row.label.contains(fixtureTitle))
        XCTAssertTrue(row.label.contains(style), "The actual saved chart's library summary identifies the selected style")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chart.library.open.")).count, 1,
            "The isolated fixture contains exactly the converted chart, including after relaunch")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
