import XCTest

/// Actual, out-of-process screens in a disposable Simulator. The existing
/// PDF fixture has its own saved-chart/PDF namespace. Setlists created here
/// are synthetic and require the runner's disposable app container.
/// These tests do not synthesize Apple Pencil or claim physical Scribble.
final class KeyboardOnlyInputUITests: XCTestCase {
    private let pdfTitle = "PDF Style Choice UI Fixture"
    private let styles = ["simpleChordSheet", "rhythmSectionSheet"]
    private let fixtureTitles = ["Simple Sheet UI Fixture", "Rhythm Section UI Fixture"]

    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testPDFKeyboardEntryAndSavedChordCorrectionInBothStyles() throws {
        try exerciseChordEditors(narrow: false)
    }

    @MainActor
    func testPDFKeyboardEntryAndSavedChordCorrectionFromNarrowEditors() throws {
        try exerciseChordEditors(narrow: true)
    }

    @MainActor
    func testHeaderAndTextCueKeepTheirInputChoicesInBothStyles() throws {
        try exercisePreservedInputChoices(narrow: false)
    }

    @MainActor
    func testHeaderAndTextCueKeepTheirInputChoicesFromNarrowEditors() throws {
        try exercisePreservedInputChoices(narrow: true)
    }

    @MainActor
    func testChartKeyPickerChangesActualChordsAndSavesInBothStyles() throws {
        for style in styles {
            // The ordinary editor fixtures are blank and start in E-flat.
            // Reuse the existing isolated PDF fixture to author an actual C7
            // chart in each style, without adding a production launch seam.
            let app = try fixtureApplication(pdf: true)
            app.launch()
            defer { app.terminate() }
            openPDFReview(in: app)
            let styleChoice = app.buttons["pdf.editable-chart.style-\(style)"]
            XCTAssertTrue(styleChoice.waitForExistence(timeout: 5))
            styleChoice.tap()
            XCTAssertEqual(styleChoice.value as? String, "Selected")
            app.buttons["pdf.editable-chart.select-measure.1"].tap()
            let chordInput = app.textFields["pdf.editable-chart.measure.1"]
            XCTAssertTrue(chordInput.waitForExistence(timeout: 5))
            try replaceText(chordInput, with: "C7", in: app)
            app.buttons["pdf.editable-chart.done-editing"].tap()
            waitForKeyboardDismissal(in: app)
            let save = app.buttons["pdf.editable-chart.save"]
            XCTAssertTrue(save.isEnabled)
            save.tap()
            XCTAssertTrue(app.buttons["Exit Chart"].waitForExistence(timeout: 20))
            try selectFirstSavedChord(expected: "C7", in: app)

            for reopening in [false, true] {
                if reopening {
                    app.buttons["Exit Chart"].tap()
                    XCTAssertTrue(savedChart(in: app).waitForExistence(timeout: 10))
                    app.terminate()
                    app.launch() // Retain the PDF fixture's existing run UUID.
                    let saved = savedChart(in: app)
                    XCTAssertTrue(saved.waitForExistence(timeout: 15))
                    saved.tap()
                    XCTAssertTrue(app.buttons["editor-document-settings"].waitForExistence(timeout: 15))
                }
                let settings = app.buttons["editor-document-settings"]
                XCTAssertTrue(settings.isHittable)
                settings.tap()
                let list = app.descendants(matching: .any)
                    .matching(identifier: "chart-settings-list").firstMatch
                XCTAssertTrue(list.waitForExistence(timeout: 5))
                let pitch = app.buttons["document-settings-key"]
                for _ in 0..<5 {
                    if pitch.exists && pitch.isHittable { break }
                    list.swipeUp()
                }
                XCTAssertTrue(pitch.exists && pitch.isHittable)
                pitch.tap()
                XCTAssertTrue(app.navigationBars["Key & Transposition"].waitForExistence(timeout: 5))
                // Query only the real native menu button. A static Text with
                // this identifier cannot satisfy this workflow oracle.
                let key = app.buttons["chart-pitch-chart-key"]
                XCTAssertTrue(key.waitForExistence(timeout: 5))
                XCTAssertTrue(key.isHittable)
                if !reopening {
                    XCTAssertEqual(key.value as? String, "C Major")
                    key.tap()
                    let option = app.buttons["G Major"].firstMatch
                    XCTAssertTrue(option.waitForExistence(timeout: 5))
                    XCTAssertTrue(option.isHittable)
                    option.tap()
                }
                let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    key.exists && key.value as? String == "G Major"
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed,
                    "The native picker selection and reopened saved chart must report G Major")
                let close = app.buttons["chart-pitch-close"]
                XCTAssertTrue(close.isHittable)
                close.tap()
                let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    !app.navigationBars["Key & Transposition"].exists && settings.isHittable
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
                try selectFirstSavedChord(expected: "G7", in: app)
                attach(app, name: "\(style) native Chart Key \(reopening ? "saved reopen" : "selection") changes C7 to G7")
            }
        }
    }

    @MainActor
    func testReachableLocalSearchFieldsAdmitKeyboardWithoutModeButtons() throws {
        // The editor/review width launch arguments do not constrain Library.
        // This method therefore records actual library geometry rather than
        // calling a second full-width run a compact-library test. Forum search
        // requires a signed-in route absent from this offline fixture.
        let app = try fixtureApplication(pdf: true, allowsWorkspaceChanges: true)
        app.launch()
        defer { app.terminate() }
        openPDFReview(in: app)
        app.buttons["pdf.editable-chart.save"].tap()
        XCTAssertTrue(app.buttons["Exit Chart"].waitForExistence(timeout: 20))
        app.buttons["Exit Chart"].tap()
        chooseChartsWorkspace(in: app)
        let row = savedChart(in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let chartSearch = app.textFields["library.search.charts"]
        try enterQuery("zz_no_matching_keyboard_input", into: chartSearch, in: app)
        XCTAssertTrue(app.staticTexts["No Matching Charts"].waitForExistence(timeout: 4))
        XCTAssertFalse(row.exists)
        app.buttons["Clear charts search"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        finishTyping(in: app)

        chooseLocalProPreview(in: app)
        let projects = app.buttons["Projects"]
        XCTAssertTrue(projects.waitForExistence(timeout: 5))
        projects.tap()
        let selectedProjects = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            projects.exists && projects.value as? String == "Selected"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedProjects], timeout: 4), .completed,
            "The normal Projects button must select its actual workspace")
        let projectSearch = app.textFields["library.search.projects"]
        try enterQuery("keyboard_project_query", into: projectSearch, in: app)
        try clearByKeyboard(projectSearch, in: app)
        finishTyping(in: app)

        app.buttons["PDFs"].tap()
        let original = app.buttons["Open \(pdfTitle)"]
        XCTAssertTrue(original.waitForExistence(timeout: 10))
        let pdfSearch = app.textFields["library.search.pdfs"]
        try enterQuery("zz_no_matching_keyboard_input", into: pdfSearch, in: app)
        XCTAssertTrue(app.staticTexts["No Matching Pdfs"].waitForExistence(timeout: 4))
        XCTAssertFalse(original.exists)
        app.buttons["Clear pdfs search"].tap()
        XCTAssertTrue(original.waitForExistence(timeout: 4))
        finishTyping(in: app)

        app.buttons["Setlists"].tap()
        XCTAssertTrue(app.buttons["setlists.create"].waitForExistence(timeout: 5))
        app.buttons["setlists.create"].tap()
        let nameField = app.textFields["setlists.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        try modeButton("Keyboard", for: nameField, in: app).tap()
        let setlistName = "Keyboard UI \(UUID().uuidString.prefix(8))"
        app.typeText(setlistName)
        XCTAssertEqual(nameField.value as? String, setlistName)
        app.buttons["setlists.name.save"].tap()
        let addPDFs = app.buttons["setlists.songs.add"]
        XCTAssertTrue(addPDFs.waitForExistence(timeout: 5))
        addPDFs.tap()
        let pickerSearch = app.textFields["setlists.pick.search"]
        try enterQuery("zz_no_matching_keyboard_input", into: pickerSearch, in: app)
        XCTAssertTrue(app.staticTexts["No PDFs match this search."].waitForExistence(timeout: 4))
        try clearByKeyboard(pickerSearch, in: app)
        finishTyping(in: app)
        app.navigationBars["Add PDFs"].buttons["Cancel"].tap()
        app.buttons["setlists.back"].tap()
        let setlistSearch = app.textFields["setlists.search"]
        try enterQuery("zz_no_matching_keyboard_input", into: setlistSearch, in: app)
        XCTAssertTrue(app.staticTexts["No setlists match this search."].waitForExistence(timeout: 4))
        try clearByKeyboard(setlistSearch, in: app)
        finishTyping(in: app)
        let restoredSetlist = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "setlists.row.", setlistName)).firstMatch
        XCTAssertTrue(restoredSetlist.waitForExistence(timeout: 4))

        app.buttons["PDFs"].tap()
        let actions = app.buttons["Actions for \(pdfTitle)"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.tap()
        app.buttons["Add to Setlist"].tap()
        let destinationSearch = app.textFields["setlists.destination.search"]
        try enterQuery("zz_no_matching_keyboard_input", into: destinationSearch, in: app)
        XCTAssertTrue(app.staticTexts["No matching setlists. Clear the search or open New Setlist."].waitForExistence(timeout: 4))
        try clearByKeyboard(destinationSearch, in: app)
        finishTyping(in: app)
        app.navigationBars["Add to Setlist"].buttons["Cancel"].tap()

        for topic in ["How To", "FAQ"] {
            // Re-enter the normal workspace so each article starts with its
            // topic chooser visible, rather than guessing a scroll offset.
            app.buttons["PDFs"].tap()
            app.buttons["Help"].tap()
            let choice = app.buttons[topic]
            reveal(choice, in: app)
            choice.tap()
            let helpSearch = app.textFields["help-search"]
            reveal(helpSearch, in: app)
            try enterQuery("zz_no_matching_keyboard_input", into: helpSearch, in: app)
            XCTAssertTrue(app.staticTexts["help-search-empty"].waitForExistence(timeout: 4))
            app.typeText("\n")
            waitForKeyboardDismissal(in: app)
            XCTAssertEqual(helpSearch.value as? String, "zz_no_matching_keyboard_input",
                "Search Return dismisses input without discarding the query")
            app.buttons["help-clear-search"].tap()
            XCTAssertFalse(app.staticTexts["help-search-empty"].exists)
        }
        attach(app, name: "Actual Library search route and final help keyboard submission")
    }

    @MainActor
    private func exerciseChordEditors(narrow: Bool) throws {
        for style in styles {
            let app = try fixtureApplication(pdf: true, narrow: narrow)
            app.launch()
            defer { app.terminate() }
            openPDFReview(in: app)
            let styleButton = app.buttons["pdf.editable-chart.style-\(style)"]
            styleButton.tap()
            XCTAssertEqual(styleButton.value as? String, "Selected")
            app.buttons["pdf.editable-chart.select-measure.1"].tap()
            let field = app.textFields["pdf.editable-chart.measure.1"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            XCTAssertEqual(field.value as? String, "Bbmaj7 Bm")
            if narrow {
                XCTAssertTrue(app.segmentedControls["pdf.editable-chart.source-toggle"].exists)
                XCTAssertLessThanOrEqual(field.frame.width, 390,
                    "This is the real constrained PDF review, not only an unconstrained launch flag")
            }
            assertNoVisibleInputModes(in: app)
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
            // Real keyboard entry must retain an exact invalid raw draft
            // while preventing Save. This UI path makes no clipboard claim;
            // controlled native-input tests own that separate evidence.
            let invalidDraft = "Cmaj7 draft-\(UUID().uuidString)"
            try replaceText(field, with: invalidDraft, in: app)
            assertReviewSaveDisabled(in: app)
            try replaceText(field, with: "Bbmaj7 Bm(maj7)", in: app)
            app.buttons["pdf.editable-chart.done-editing"].tap()
            waitForKeyboardDismissal(in: app)
            let first = app.buttons["pdf.editable-chart.select-measure.1"]
            XCTAssertTrue((first.value as? String)?.contains("Bb△7") == true)
            XCTAssertTrue((first.value as? String)?.contains("B-△7") == true)
            app.buttons["pdf.editable-chart.save"].tap()
            XCTAssertTrue(app.buttons["Exit Chart"].waitForExistence(timeout: 20))
            if narrow { try assertNarrowDocumentViewport(in: app) }
            try selectFirstSavedChord(expected: "Bb△7", in: app)
            app.buttons["Correct"].tap()
            let correction = app.textFields["Manual chord entry"]
            XCTAssertTrue(correction.waitForExistence(timeout: 5))
            XCTAssertEqual(correction.value as? String, "Bb△7")
            assertNoVisibleInputModes(in: app)
            try replaceText(correction, with: "F#7", in: app)
            app.buttons["Cancel"].tap()
            let cancelled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !correction.exists && !app.keyboards.firstMatch.exists
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [cancelled], timeout: 4), .completed,
                "Cancel must dismiss the correction sheet and keyboard before reopening Correct")
            XCTAssertTrue(app.staticTexts["editor-selected-chord"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["editor-selected-chord"].value as? String, "Bb△7",
                "Cancel discards the typed draft without changing the saved chord")
            app.buttons["Correct"].tap()
            XCTAssertTrue(correction.waitForExistence(timeout: 5))
            XCTAssertEqual(correction.value as? String, "Bb△7")
            try replaceText(correction, with: "F#7", in: app)
            // This path proves saving after the existing Done typing action;
            // it does not claim Save is reachable with a visible keyboard.
            finishTyping(in: app)
            XCTAssertEqual(correction.value as? String, "F#7",
                "Dismissing the keyboard must retain the complete correction draft")
            let save = app.buttons["Save"]
            reveal(save, in: app)
            XCTAssertTrue(save.isEnabled)
            save.tap()
            XCTAssertTrue(app.staticTexts["editor-selected-chord"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["editor-selected-chord"].value as? String, "F#7")
            app.buttons["Exit Chart"].tap()
            XCTAssertTrue(savedChart(in: app).waitForExistence(timeout: 10))
            app.terminate()
            app.launch() // Same UUID: loads the actual saved conversion.
            let row = savedChart(in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 15))
            row.tap()
            XCTAssertTrue(app.buttons["Exit Chart"].waitForExistence(timeout: 20))
            try selectFirstSavedChord(expected: "F#7", in: app)
            attach(app, name: "\(style) \(narrow ? "narrow editor" : "standard") typed invalid draft, cancel and saved chord correction")
        }
    }

    @MainActor
    private func exercisePreservedInputChoices(narrow: Bool) throws {
        let app = try fixtureApplication(pdf: false, narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20))
            row.tap()
            XCTAssertTrue(app.buttons["editor-document-settings"].waitForExistence(timeout: 15))
            if narrow { try assertNarrowDocumentViewport(in: app) }
            openHeader(in: app)
            let credit = app.textFields["Composer / Credit"]
            XCTAssertTrue(credit.waitForExistence(timeout: 5))
            try modeButton("Scribble", for: credit, in: app).tap()
            XCTAssertFalse(app.keyboards.firstMatch.exists,
                "Choosing Scribble prepares input; it does not admit a software keyboard")
            try modeButton("Keyboard", for: credit, in: app).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
            app.typeText("Discarded credit")
            XCTAssertEqual(credit.value as? String, "Discarded credit")
            app.navigationBars["Header"].buttons["Cancel"].tap()
            openHeader(in: app)
            XCTAssertTrue(credit.waitForExistence(timeout: 5))
            assertEmpty(credit)
            app.navigationBars["Header"].buttons["Cancel"].tap()

            let textTool = app.buttons["editor-sidebar-text"]
            XCTAssertTrue(textTool.waitForExistence(timeout: 5))
            textTool.tap()
            selectCueMeasure(in: app)
            let above = app.buttons["Above"]
            XCTAssertTrue(above.waitForExistence(timeout: 5))
            XCTAssertTrue(above.isEnabled, "Above must act on a real selected measure")
            XCTAssertTrue(above.isHittable)
            above.tap()
            let cue = app.textViews["editor-cue-text-entry"]
            XCTAssertTrue(cue.waitForExistence(timeout: 5))
            try modeButton("Scribble", for: cue, in: app).tap()
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            try modeButton("Keyboard", for: cue, in: app).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
            app.typeText("Discarded cue")
            XCTAssertEqual(cue.value as? String, "Discarded cue")
            app.buttons["Cancel"].tap()
            XCTAssertTrue(above.waitForExistence(timeout: 5))
            above.tap()
            XCTAssertTrue(cue.waitForExistence(timeout: 5))
            assertEmpty(cue)
            app.buttons["Cancel"].tap()
            attach(app, name: "\(title) Header and cue retain explicit input choices from \(narrow ? "narrow" : "standard") editor")
            app.buttons["Exit Chart"].tap()
            XCTAssertTrue(app.buttons["Select charts"].waitForExistence(timeout: 10))
        }
    }

    @MainActor
    private func fixtureApplication(pdf: Bool, narrow: Bool = false,
                                    allowsWorkspaceChanges: Bool = false) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Keyboard UI checks require a disposable Simulator and the existing local QA fixture.")
        #else
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-iChartEditorUIPreview", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-iChartChartPreviewMode", "collapsed",
            "-iChartHasSeenAccountLanding", "NO", "-iChartHasSeenGuidedTourOffer", "YES"]
        // An argument-domain UserDefaults value overrides subsequent
        // @AppStorage writes. The search case must be allowed to choose the
        // Projects workspace through the actual picker.
        if !allowsWorkspaceChanges {
            app.launchArguments += ["-iChartChartsWorkspaceMode", "charts"]
        }
        if pdf {
            app.launchArguments += ["-iChartPDFConversionUIPreview", "-iChartPDFConversionUIChordPair"]
            app.launchEnvironment["ICHART_PDF_CONVERSION_UI_RUN_ID"] = UUID().uuidString
        }
        if narrow {
            app.launchArguments.append("-iChartEditorUINarrow")
            if pdf { app.launchArguments.append("-iChartPDFConversionUINarrow") }
        }
        return app
        #endif
    }

    @MainActor
    private func openPDFReview(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["PDFs"].waitForExistence(timeout: 20))
        app.buttons["PDFs"].tap()
        let pdf = app.buttons["Open \(pdfTitle)"]
        XCTAssertTrue(pdf.waitForExistence(timeout: 10))
        pdf.tap()
        let convert = app.buttons["pdf.preview.create-editable-chart"]
        XCTAssertTrue(convert.waitForExistence(timeout: 10))
        XCTAssertTrue(convert.isEnabled)
        convert.tap()
        XCTAssertTrue(app.buttons["pdf.editable-chart.save"].waitForExistence(timeout: 15))
    }

    @MainActor
    private func openHeader(in app: XCUIApplication) {
        app.buttons["editor-document-settings"].tap()
        let typed = app.buttons["document-settings-header-typed"]
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        typed.tap()
        XCTAssertTrue(app.navigationBars["Header"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func selectFirstSavedChord(expected: String, in app: XCUIApplication) throws {
        // These fixtures have one 932 x 1100 logical page. Use ordinary
        // Simulator direct touch, not synthetic Pencil. The meter left of
        // the chord is itself editable: stay to its right, and restore Select
        // before every bounded attempt if a prior tap chose another tool.
        let selected = app.staticTexts["editor-selected-chord"]
        let select = app.buttons["Select"]
        for y: CGFloat in [200, 150, 250, 300, 350] {
            for x: CGFloat in [0.18, 0.20] {
                XCTAssertTrue(select.waitForExistence(timeout: 5))
                XCTAssertTrue(select.isHittable)
                select.tap()
                let browsing = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    select.exists && select.isSelected
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [browsing], timeout: 4), .completed,
                    "The actual Select tool must be active before tapping a saved chord")
                tapDocument(x: x, y: y, in: app)
                let chordSelected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    selected.exists && selected.value as? String == expected
                }, object: nil)
                if XCTWaiter.wait(for: [chordSelected], timeout: 3) == .completed { return }
            }
        }
        attach(app, name: "Saved chord target diagnostic")
        XCTFail("A real tap must select the first saved \(expected) chord")
    }

    @MainActor
    private func selectCueMeasure(in app: XCUIApplication) {
        // Header dismissal can preserve a different paper scroll anchor.
        // Use ordinary canvas taps and verify the resulting selection rather
        // than assuming y=250 always lies inside the first rendered system.
        let instruction = app.otherElements["editor-active-tool-instruction"]
        let contexts = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@",
            "(?s).*\\bMeasure [0-9]+ selected\\b.*"))
        let above = app.buttons["Above"]
        for y: CGFloat in [200, 250, 150, 300, 350] {
            tapDocument(x: 0.18, y: y, in: app)
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let visibleContext = instruction.exists && contexts.allElementsBoundByIndex.contains {
                    $0.isHittable && instruction.frame.intersects($0.frame)
                }
                return visibleContext && above.exists && above.isEnabled && above.isHittable
            }, object: nil)
            // The first XCTNSPredicateExpectation poll occurs around one
            // second, and native AX property reads must finish before the
            // bound. One second races that first evaluation itself.
            if XCTWaiter.wait(for: [selected], timeout: 3) == .completed { return }
        }
        attach(app, name: "Text cue measure-selection diagnostic")
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "Text cue selection native accessibility hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCTFail("A real document tap must select a measure and enable Above before opening a cue")
    }

    @MainActor
    private func tapDocument(x: CGFloat, y: CGFloat, in app: XCUIApplication) {
        guard let viewport = documentViewport(in: app) else { return }
        let frame = viewport.frame
        let scale = frame.width / 932
        let inset = max(0, (frame.height - 1_100 * scale) / 2)
        let point = CGPoint(x: frame.minX + frame.width * x, y: frame.minY + inset + y * scale)
        XCTAssertTrue(frame.contains(point))
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - window.frame.minX, dy: point.y - window.frame.minY)).tap()
    }

    @MainActor
    private func documentViewport(in app: XCUIApplication, maximumWidth: CGFloat? = nil) -> XCUIElement? {
        // PDF review can remain in the accessibility tree while its sheet is
        // leaving. Target the actual editor navigation owner, not the largest
        // scroll view in that transient combined hierarchy.
        let viewport = app.scrollViews["editor-document-viewport"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard viewport.exists && viewport.isHittable else { return false }
            let frame = viewport.frame
            return frame.width > 0 && frame.height > 200
                && (maximumWidth.map { frame.width <= $0 } ?? true)
        }, object: nil)
        let result = XCTWaiter.wait(for: [ready], timeout: 4)
        guard result == .completed else {
            attach(app, name: "Named editor viewport admission diagnostic")
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Named editor viewport native hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            XCTFail("The named editor viewport must be visible, hittable and settled at its expected width")
            return nil
        }
        return viewport
    }

    @MainActor
    private func assertNarrowDocumentViewport(in app: XCUIApplication) throws {
        let viewport = try XCTUnwrap(documentViewport(in: app, maximumWidth: 360))
        XCTAssertGreaterThan(viewport.frame.width, 0)
        XCTAssertLessThanOrEqual(viewport.frame.width, 360,
            "The actual document viewport must use the narrow editor route")
    }

    @MainActor
    private func assertReviewSaveDisabled(in app: XCUIApplication) {
        let save = app.buttons["pdf.editable-chart.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 4), .completed,
            "A raw invalid chord draft must stay editable without enabling Save")
    }

    @MainActor
    private func replaceText(_ field: XCUIElement, with text: String, in app: XCUIApplication) throws {
        XCTAssertTrue(field.isHittable)
        let previous = try XCTUnwrap(field.value as? String)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        assertEmpty(field)
        app.typeText(text)
        XCTAssertEqual(field.value as? String, text)
    }

    @MainActor
    private func chooseChartsWorkspace(in app: XCUIApplication) {
        // The sidebar Charts button has no selected value. This value-bearing
        // button is the normal Charts/Projects workspace picker.
        let charts = app.buttons.matching(NSPredicate(format:
            "label == %@ AND (value == %@ OR value == %@)", "Charts", "Selected", "Not selected")).firstMatch
        XCTAssertTrue(charts.waitForExistence(timeout: 5))
        if charts.value as? String != "Selected" {
            XCTAssertTrue(charts.isHittable)
            charts.tap()
        }
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            charts.exists && charts.value as? String == "Selected"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 4), .completed,
            "Choose the initial Charts workspace normally instead of forcing an argument-domain preference")
    }

    @MainActor
    private func chooseLocalProPreview(in app: XCUIApplication) {
        // Existing DEBUG local-QA control. This updates the local Simulator
        // entitlement through the normal settings action, without a purchase
        // or an invented launch flag. The sidebar has no selected AX trait;
        // the unique Rendering picker proves the Settings destination.
        app.buttons["Settings"].tap()
        let rendering = app.descendants(matching: .any)
            .matching(identifier: "rendering-mode-picker").firstMatch
        XCTAssertTrue(rendering.waitForExistence(timeout: 5), "Settings must actually open before searching its content")
        let content = app.scrollViews.containing(.any, identifier: "rendering-mode-picker").firstMatch
        XCTAssertTrue(content.exists)
        // Plan Preview is an adjacent title, not the native segmented
        // control's label. Identify its actual Basic and Pro segments.
        let preview = app.segmentedControls.containing(.button, identifier: "Basic")
            .containing(.button, identifier: "Pro").firstMatch
        for _ in 0..<12 {
            if preview.exists && preview.isHittable { break }
            content.swipeUp()
        }
        guard preview.exists && preview.isHittable else {
            attach(app, name: "Settings local Plan Preview admission diagnostic")
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Settings local Plan Preview native hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            XCTFail("The real Settings content must expose its local Plan Preview")
            return
        }
        let pro = preview.buttons["Pro"]
        XCTAssertTrue(pro.isHittable)
        pro.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            pro.exists && pro.isSelected
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 4), .completed,
            "The existing local Plan Preview must actually select Pro before testing Projects")
        app.buttons["Charts"].tap()
        chooseChartsWorkspace(in: app)
        XCTAssertTrue(app.textFields["library.search.charts"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func enterQuery(_ query: String, into field: XCUIElement, in app: XCUIApplication) throws {
        reveal(field, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        assertNoVisibleInputModes(in: app)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        app.typeText(query)
        XCTAssertEqual(field.value as? String, query)
    }

    @MainActor
    private func clearByKeyboard(_ field: XCUIElement, in app: XCUIApplication) throws {
        let text = try XCTUnwrap(field.value as? String)
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count))
        assertEmpty(field)
    }

    @MainActor
    private func modeButton(_ title: String, for field: XCUIElement, in app: XCUIApplication) throws -> XCUIElement {
        let buttons = app.buttons.matching(NSPredicate(format: "label == %@", title))
            .allElementsBoundByIndex.filter { $0.isHittable && $0.frame.intersects(field.frame) }
        XCTAssertEqual(buttons.count, 1, "The preserved \(title) action must belong to this exact field")
        return try XCTUnwrap(buttons.first)
    }

    @MainActor
    private func assertNoVisibleInputModes(in app: XCUIApplication) {
        for title in ["Keyboard", "Scribble"] {
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", title))
                .allElementsBoundByIndex.filter { $0.isHittable }.isEmpty,
                "This chord/search surface must not offer a \(title) mode button")
        }
    }

    @MainActor
    private func assertEmpty(_ field: XCUIElement) {
        let value = field.value as? String ?? ""
        XCTAssertTrue(value.isEmpty || value == field.placeholderValue, "Native editing must clear the complete prior value")
    }

    @MainActor
    private func finishTyping(in app: XCUIApplication) {
        let done = app.buttons["Done typing"]
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        done.tap()
        waitForKeyboardDismissal(in: app)
    }

    @MainActor
    private func waitForKeyboardDismissal(in app: XCUIApplication) {
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 4), .completed)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, "The normal screen must make this control reachable")
    }

    @MainActor
    private func savedChart(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chart.library.open.")).firstMatch
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
