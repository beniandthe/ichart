import XCTest

/// Uses the editor controls and real canvas taps in a separate process. These
/// fixtures contain no user charts; no private canvas action is invoked.
final class ToolMeasureSelectionUITests: XCTestCase {
    private let fixtureTitles = ["Simple Sheet UI Fixture", "Rhythm Section UI Fixture"]
    private let layoutActionIDs = ["startNewRow", "joinRowAbove", "moveToRowBelow", "evenRowWidths", "mergeWithNext"]

    @MainActor
    func testPreviewAsBasicLocksPenSettingsWithoutPurchasesAndRestoresPro() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }

        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let pen = app.buttons["settings-pen-settings"]
        let preview = app.switches["settings-preview-as-basic"].firstMatch
        let penDone = app.buttons["free-ink-pen-settings-done"]
        XCTAssertTrue(pen.waitForExistence(timeout: 5))
        let originalSummary = try XCTUnwrap(pen.value as? String)
        XCTAssertNotEqual(originalSummary, "Pro feature")

        // The Plan panel follows Pen Settings and the account section. Keep
        // scroll gestures in the settings column on both split and full layouts.
        @MainActor
        func reveal(_ control: XCUIElement, towardPlan: Bool) -> Bool {
            for _ in 0..<6 {
                if control.exists && control.isHittable { return true }
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: towardPlan ? 0.68 : 0.38))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: towardPlan ? 0.38 : 0.68))
                start.press(forDuration: 0.06, thenDragTo: end)
            }
            return control.exists && control.isHittable
        }

        guard reveal(preview, towardPlan: true) else { return XCTFail("Missing Preview as Basic in Plan") }
        XCTAssertEqual(preview.value as? String, "0")
        tapControlEdge(preview, at: 0.96)
        XCTAssertEqual(preview.value as? String, "1")
        attach(app, name: "Preview as Basic in Plan")
        guard reveal(pen, towardPlan: false) else { return XCTFail("Missing Pen Settings during preview") }
        XCTAssertEqual(pen.value as? String, "Pro feature")
        attach(app, name: "Preview as Basic with locked Pen Settings")
        pen.tap()

        let close = app.buttons["basic-preview-done"]
        guard close.waitForExistence(timeout: 5) else { return XCTFail("Expected the read-only Pro preview") }
        XCTAssertTrue(app.navigationBars["Pro Access"].exists)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Basic includes the Chart Pen")).firstMatch.exists)
        XCTAssertFalse(penDone.exists)
        for id in ["upgrade_restore", "upgrade_manage", "beta_pro_rejoin", "beta_pro_leave", "Use Pro Preview"] {
            XCTAssertFalse(app.buttons[id].exists, "Preview exposed \(id)")
        }
        let purchase = NSPredicate(format: "label MATCHES[c] %@",
            ".*(monthly|annual|yearly|subscribe|review one month free|review free month at renewal).*")
        XCTAssertFalse(app.buttons.matching(purchase).firstMatch.exists)
        attach(app, name: "Read-only Pen Settings upgrade preview")
        close.tap()
        waitForRemoval(close, message: "Done returns to the local Basic preview")

        guard reveal(preview, towardPlan: true) else { return XCTFail("Preview must remain reversible") }
        XCTAssertEqual(preview.value as? String, "1")
        tapControlEdge(preview, at: 0.96)
        XCTAssertEqual(preview.value as? String, "0")
        guard reveal(pen, towardPlan: false) else { return XCTFail("Missing restored Pen Settings") }
        XCTAssertEqual(pen.value as? String, originalSummary)
        pen.tap()
        XCTAssertTrue(penDone.waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["free-ink-pen-width"].isHittable)
        attach(app, name: "Restored Pro pen controls")
        app.buttons["Cancel"].tap()
        waitForRemoval(penDone, message: "Cancel keeps the original Pro settings")
    }

    @MainActor
    func testBasicPreviewReachesStyleAndFontChoicesInBothEditors() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let preview = app.switches["settings-preview-as-basic"].firstMatch
        let content = app.scrollViews.containing(.any, identifier: "rendering-mode-picker").firstMatch
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        for _ in 0..<6 where !preview.exists || !preview.isHittable { content.swipeUp() }
        guard preview.isHittable else { return XCTFail("Missing Basic preview switch") }
        XCTAssertEqual(preview.value as? String, "0")
        tapControlEdge(preview, at: 0.96)
        XCTAssertEqual(preview.value as? String, "1")
        app.buttons["Charts"].tap()
        for title in fixtureTitles {
            openFixture(title, in: app)
            for (entry, option) in [("style", "appearance-style-gigSheet"), ("fonts", "font-matched-petaluma")] {
                let menu = app.buttons["editor-document-settings"]
                XCTAssertTrue(menu.waitForExistence(timeout: 5))
                menu.tap()
                let list = app.collectionViews["chart-settings-list"]
                XCTAssertTrue(list.waitForExistence(timeout: 5))
                let row = app.buttons["document-settings-\(entry)"]
                for _ in 0..<4 where !row.exists || !row.isHittable { list.swipeUp() }
                guard row.isHittable else { return XCTFail("Missing \(entry) entry") }
                row.tap()
                let choice = app.buttons[option]
                guard choice.waitForExistence(timeout: 5) else {
                    attach(app, name: "Missing \(entry) option")
                    return XCTFail("Missing \(option)")
                }
                for _ in 0..<3 where !choice.isHittable { app.collectionViews.firstMatch.swipeUp() }
                attach(app, name: "\(title) Basic preview \(entry)")
                choice.tap()
                let done = app.buttons["basic-preview-done"]
                guard done.waitForExistence(timeout: 5) else {
                    attach(app, name: "Unexpected \(entry) result")
                    return XCTFail("A locked choice must show a read-only upgrade prompt")
                }
                done.tap()
                waitForRemoval(done, message: "Preview closes without changing the chart")
                app.navigationBars.buttons["Done"].firstMatch.tap()
                waitForRemoval(choice, message: "Dismiss \(entry)")
            }
            app.buttons["Free Ink"].tap()
            let pen = app.buttons["editor-free-ink-pen-settings"]
            XCTAssertTrue(pen.waitForExistence(timeout: 5))
            XCTAssertEqual(pen.value as? String, "Pro feature")
            exitChart(in: app)
        }
    }

    @MainActor
    func testBasicPenSettingsShowsProOptionsAndKeepsFreeInkAvailable() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let row = app.buttons["settings-pen-settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Pro feature")
        attach(app, name: "Basic pen preferences")
        row.tap()
        let offer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Basic includes the Chart Pen")).firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["free-ink-pen-settings-done"].exists)
        attach(app, name: "Pen Settings plan options")

        // A swipe can stop at an intermediate sheet height. Exercise the
        // offer's Done button in both Settings and the editor instead.
        @MainActor
        func dismissOffer() {
            XCTAssertTrue(app.navigationBars["Pro Access"].exists)
            let content = app.scrollViews.containing(.button, identifier: "upgrade_restore").firstMatch
            guard content.waitForExistence(timeout: 5) else { return XCTFail("Missing plan options") }
            let done = content.buttons["Done"].firstMatch
            for _ in 0..<3 where !done.exists || !done.isHittable { content.swipeUp() }
            guard done.isHittable else { return XCTFail("Cannot reach Done in plan options") }
            done.tap()
        }
        dismissOffer()
        waitForRemoval(offer, message: "Closing the offer returns to Settings")
        app.buttons["Charts"].tap()
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["Free Ink"].tap()
            let pen = app.buttons["editor-free-ink-pen-settings"]
            XCTAssertTrue(pen.waitForExistence(timeout: 5))
            XCTAssertEqual(pen.value as? String, "Pro feature")
            XCTAssertTrue(pen.isHittable)
            attach(app, name: "\(title) Basic Free Ink")
            pen.tap()
            XCTAssertTrue(offer.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["free-ink-pen-settings-done"].exists)
            dismissOffer()
            waitForRemoval(offer, message: "Closing the offer returns to Free Ink")
            XCTAssertTrue(pen.isHittable)
            exitChart(in: app)
        }
    }

    @MainActor
    func testSettingsPenChoiceIsSharedWithFreeInkAndSurvivesCancelInBothChartStyles() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }

        let settingsTab = app.buttons["Settings"]
        let row = app.buttons["settings-pen-settings"]
        let shortcut = app.buttons["editor-free-ink-pen-settings"]
        let monoline = app.buttons["free-ink-pen-style-monoline"]
        let fountain = app.buttons["free-ink-pen-style-fountainPen"]
        let done = app.buttons["free-ink-pen-settings-done"]

        XCTAssertTrue(settingsTab.waitForExistence(timeout: 20))
        settingsTab.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, "Pen Settings")
        XCTAssertTrue(row.isHittable, "Pen Settings should be visible without scrolling")
        let explanation = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Pen Settings apply only to new Free Ink strokes")).firstMatch
        XCTAssertFalse(explanation.exists)
        attach(app, name: "Settings with shared Pen Settings entry")
        row.tap()
        XCTAssertTrue(monoline.waitForExistence(timeout: 5))
        // Always save a change, even if a previous test already chose Monoline.
        let saved = monoline.isSelected ? fountain : monoline
        let draft = app.buttons["free-ink-pen-style-chartPen"]
        XCTAssertTrue(saved.isHittable)
        saved.tap()
        XCTAssertTrue(saved.isSelected)
        let savedName = saved.label
        XCTAssertTrue(app.buttons["free-ink-clear-practice-staff"].isHittable)
        let presets = app.buttons["pen-line-presets"]
        let width = app.sliders["free-ink-pen-width"]
        let stabilization = app.sliders["free-ink-pen-stabilization"]
        let initialWidth = try XCTUnwrap(width.value as? String)
        guard presets.isHittable else { return XCTFail("Line presets must be reachable on opening Pen Settings") }
        for name in ["Natural", "Small writing", "Long lines"] {
            presets.tap()
            let choice = app.buttons["pen-line-preset-\(name)"]
            guard choice.waitForExistence(timeout: 3) else { return XCTFail("Missing preset \(name)") }
            if name == "Small writing" { attach(app, name: "Pen Settings line presets") }
            choice.tap()
            XCTAssertEqual(presets.value as? String, name)
            XCTAssertEqual(width.value as? String, initialWidth)
            XCTAssertTrue(saved.isSelected)
            XCTAssertEqual(stabilization.value as? String, name == "Long lines" ? "65%" : "Off")
        }
        attach(app, name: "Pen Settings and practice staff opened from Settings")
        done.tap()
        waitForRemoval(done, message: "Done returns to Settings")
        let summary = try XCTUnwrap(row.value as? String)
        XCTAssertTrue(summary.hasPrefix(savedName), "Settings should report the chosen pen")
        app.buttons["Charts"].tap()

        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["Free Ink"].tap()
            XCTAssertTrue(shortcut.waitForExistence(timeout: 5))
            XCTAssertTrue(shortcut.isHittable)
            shortcut.tap()
            XCTAssertTrue(saved.waitForExistence(timeout: 5))
            XCTAssertTrue(saved.isSelected, "\(title) should use the pen saved in Settings")
            XCTAssertEqual(presets.value as? String, "Long lines")
            stabilization.adjust(toNormalizedSliderPosition: 0.38)
            XCTAssertEqual(presets.value as? String, "Custom")
            draft.tap()
            XCTAssertTrue(draft.isSelected)
            app.buttons["Cancel"].tap()
            waitForRemoval(done, message: "Cancel returns to \(title)")
            exitChart(in: app)
        }

        settingsTab.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, summary)
        row.tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(saved.isSelected, "Neither chart's canceled change should reach Settings")
        XCTAssertEqual(presets.value as? String, "Long lines")
        app.buttons["Cancel"].tap()
        waitForRemoval(done, message: "Cancel returns to Settings")
    }

    @MainActor
    func testPenControlsAndInstructionsAreExclusiveToFreeInkInBothStyles() throws {
        let app = try fixtureApplication()
        app.launchArguments += ["-iChartManualRenderWithPreview", "YES"]
        app.launch()
        defer { app.terminate() }
        let guide = app.buttons["editor-tool-guide-button"]
        let close = app.buttons["editor-tool-guide-done"]
        let instruction = app.staticTexts["editor-guidance-step-1"]
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["editor-document-settings"].tap()
            let header = app.buttons["document-settings-header-handwritten"]
            XCTAssertTrue(header.waitForExistence(timeout: 5))
            header.tap()
            let mode = app.buttons["editor-header-mode-handwritten"]
            XCTAssertTrue(mode.waitForExistence(timeout: 5))
            XCTAssertTrue(mode.isSelected && mode.isHittable)
            XCTAssertTrue(instruction.label.contains("Handwritten"))
            attach(app, name: "\(title) Handwritten header")
            for surface in ["Handwritten header pen", "Draft handwriting", "Free Ink"] {
                if surface == "Draft handwriting" {
                    app.buttons["Write & Render"].tap()
                    XCTAssertTrue(app.staticTexts["editor-guidance-context"].waitForExistence(timeout: 5))
                    attach(app, name: "\(title) Write & Render")
                } else if surface == "Free Ink" {
                    app.buttons["Free Ink"].tap()
                    XCTAssertTrue(app.buttons["editor-free-ink-pen-settings"].waitForExistence(timeout: 5))
                }
                XCTAssertEqual(app.buttons["editor-free-ink-pen-settings"].exists, surface == "Free Ink")
                XCTAssertTrue(instruction.isHittable)
                XCTAssertTrue(guide.isHittable)
                guide.tap()
                XCTAssertTrue(close.waitForExistence(timeout: 5))
                let description = app.staticTexts.matching(
                    NSPredicate(format: "label CONTAINS %@", "Settings → Pen Settings")).firstMatch
                if surface == "Free Ink" {
                    XCTAssertTrue(description.waitForExistence(timeout: 3))
                    XCTAssertTrue(description.isHittable)
                } else {
                    XCTAssertFalse(description.exists)
                }
                attach(app, name: "\(title) Guide \(surface)")
                close.tap()
                waitForRemoval(close, message: "Done closes \(surface)")
                XCTAssertTrue(guide.isHittable)
            }
            exitChart(in: app)
        }
    }

    @MainActor
    func testFreeInkPenSettingsPersistAcrossChartStylesAndRelaunch() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }

        let settings = app.buttons["editor-free-ink-pen-settings"]
        let width = app.sliders["free-ink-pen-width"]
        let stabilization = app.sliders["free-ink-pen-stabilization"]
        let done = app.buttons["free-ink-pen-settings-done"]
        let styles = ["free-ink-pen-style-chartPen", "free-ink-pen-style-monoline", "free-ink-pen-style-fountainPen"]
        var savedWidth: String?
        var savedStabilization: String?
        for (index, title) in fixtureTitles.enumerated() {
            openFixture(title, in: app)
            app.buttons["Free Ink"].tap()
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            XCTAssertTrue(width.waitForExistence(timeout: 5))
            XCTAssertTrue(stabilization.waitForExistence(timeout: 5))
            let compare = app.buttons["free-ink-practice-compare"]
            XCTAssertTrue(compare.isHittable)
            compare.tap()
            XCTAssertEqual(compare.label, "Show Preview")
            compare.tap()
            XCTAssertEqual(compare.label, "Show Original")
            if let savedStabilization {
                XCTAssertEqual(stabilization.value as? String, savedStabilization)
            }
            if let savedWidth {
                XCTAssertEqual(width.value as? String, savedWidth)
                XCTAssertTrue(app.buttons[styles[1]].isSelected, "Relaunch and changing chart styles retain the pen")
            }
            let preferred = index == 0 ? styles[1] : styles[2]
            for style in [styles[0], preferred] {
                let option = app.buttons[style]
                XCTAssertTrue(option.isHittable)
                option.tap()
                XCTAssertTrue(option.isSelected)
            }
            width.adjust(toNormalizedSliderPosition: 0.15)
            let thin = try XCTUnwrap(width.value as? String)
            width.adjust(toNormalizedSliderPosition: 0.8)
            savedWidth = try XCTUnwrap(width.value as? String)
            XCTAssertNotEqual(savedWidth, thin)
            // XCTest's normalized drag can stop a few points shy of the
            // end. Drag the thumb past the leading edge to exercise Off.
            stabilization.adjust(toNormalizedSliderPosition: 0.5)
            let middle = stabilization.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let leading = stabilization.coordinate(withNormalizedOffset: CGVector(dx: -0.08, dy: 0.5))
            middle.press(forDuration: 0.15, thenDragTo: leading)
            XCTAssertEqual(stabilization.value as? String, "Off")
            stabilization.adjust(toNormalizedSliderPosition: index == 0 ? 0.35 : 0.8)
            savedStabilization = try XCTUnwrap(stabilization.value as? String)
            XCTAssertNotEqual(savedStabilization, "Off")
            XCTAssertEqual(width.value as? String, savedWidth)
            let clear = app.buttons["free-ink-clear-practice-staff"]
            XCTAssertTrue(clear.waitForExistence(timeout: 5))
            XCTAssertTrue(clear.isHittable && app.buttons[preferred].isHittable,
                          "Both the pen choices and Clear Pad should be reachable without scrolling at standard size")
            clear.tap()
            attach(app, name: "\(title) Free Ink Pen Settings and practice staff")
            done.tap()
            waitForRemoval(width, message: "Done closes Pen Settings and returns to the chart")
            XCTAssertTrue(settings.isHittable)
            settings.tap()
            XCTAssertTrue(width.waitForExistence(timeout: 5))
            XCTAssertEqual(width.value as? String, savedWidth)
            XCTAssertTrue(app.buttons[preferred].isSelected)
            XCTAssertEqual(stabilization.value as? String, savedStabilization)
            stabilization.adjust(toNormalizedSliderPosition: 0)
            app.buttons["Cancel"].tap()
            waitForRemoval(width, message: "Cancel closes Pen Settings")
            settings.tap()
            XCTAssertTrue(stabilization.waitForExistence(timeout: 5))
            XCTAssertEqual(stabilization.value as? String, savedStabilization)
            done.tap()
            waitForRemoval(width, message: "The same Free Ink tool is available after changing pens")
            exitChart(in: app)
            if index == 0 {
                app.terminate()
                app.launch()
            }
        }
    }

    @MainActor
    func testPenSettingsRequiresExplicitDismissalInBothStyles() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["Free Ink"].tap()
            let settings = app.buttons["editor-free-ink-pen-settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            let slider = app.sliders["free-ink-pen-stabilization"]
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            let original = try XCTUnwrap(slider.value as? String)
            slider.adjust(toNormalizedSliderPosition: original == "Off" ? 0.6 : 0)
            let draft = try XCTUnwrap(slider.value as? String)
            XCTAssertNotEqual(draft, original)
            let bar = app.navigationBars["Pen Settings"].firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 3))
            // Exercise the iPad sheet's backdrop and pull-down affordance.
            let outside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.88))
            XCTAssertGreaterThan(outside.screenPoint.x, bar.frame.maxX)
            outside.tap()
            guard slider.isHittable else { return XCTFail("Outside contact closed Pen Settings on \(title)") }
            XCTAssertEqual(slider.value as? String, draft)
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)))
            guard slider.isHittable else { return XCTFail("Pull-down lost pen changes on \(title)") }
            XCTAssertEqual(slider.value as? String, draft)
            app.buttons["Cancel"].tap()
            waitForRemoval(slider, message: "Cancel should close Pen Settings")
            settings.tap()
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            XCTAssertEqual(slider.value as? String, original)
            app.buttons["free-ink-pen-settings-done"].tap()
            waitForRemoval(slider, message: "Done should close Pen Settings")
            exitChart(in: app)
        }
    }

    @MainActor
    func testGuidedFreeInkStrokesStayOnBothPagesAfterLift() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["Free Ink"].tap()
            let settings = app.buttons["editor-free-ink-pen-settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            settings.tap()
            let stabilization = app.sliders["free-ink-pen-stabilization"]
            XCTAssertTrue(stabilization.waitForExistence(timeout: 5))
            app.buttons["free-ink-pen-style-fountainPen"].tap()
            app.sliders["free-ink-pen-width"].adjust(toNormalizedSliderPosition: 0)
            stabilization.adjust(toNormalizedSliderPosition: 1)
            XCTAssertNotEqual(stabilization.value as? String, "Off")
            app.buttons["free-ink-pen-settings-done"].tap()
            waitForRemoval(stabilization, message: "Write on the chart with guidance enabled")

            // Only compare the patch of paper under each contact. The toolbar,
            // clock and navigation controls can change without an ink edit.
            let before = app.screenshot()
            var regions: [CGRect] = []
            for y: CGFloat in [0.61, 0.72] {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: y))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: y + 0.045))
                start.press(forDuration: 0.12, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 130),
                            thenHoldForDuration: 0.1)
                let image = try XCTUnwrap(before.image.cgImage)
                regions.append(CGRect(x: 0.42 * CGFloat(image.width), y: y * CGFloat(image.height),
                    width: 0.32 * CGFloat(image.width), height: 0.05 * CGFloat(image.height)).integral)
            }
            // Outlast any transient lift preview. Both marks must remain on the page.
            Thread.sleep(forTimeInterval: 0.55)
            let after = app.screenshot()
            attach(app, name: "\(title) Fountain Pen at minimum width after lift")
            for region in regions {
                let old = try XCTUnwrap(before.image.cgImage?.cropping(to: region))
                let new = try XCTUnwrap(after.image.cgImage?.cropping(to: region))
                XCTAssertNotEqual(UIImage(cgImage: old).pngData(), UIImage(cgImage: new).pngData(), title)
            }
            exitChart(in: app)
        }
    }

    @MainActor
    func testFreeInkMorePenControlsRespectDependenciesAndPersistOnDone() throws {
        let app = try fixtureApplication(proPens: true)
        app.launch()
        defer { app.terminate() }
        openFixture(fixtureTitles[0], in: app)
        app.buttons["Free Ink"].tap()
        let settings = app.buttons["editor-free-ink-pen-settings"]
        let done = app.buttons["free-ink-pen-settings-done"]
        let more = app.buttons["free-ink-pen-more-controls"]
        let chartPen = app.buttons["free-ink-pen-style-chartPen"]
        let monoline = app.buttons["free-ink-pen-style-monoline"]
        let filtering = app.sliders["free-ink-pen-motion-filtering"]
        let expression = app.sliders["free-ink-pen-expression"]
        let controls = ["streamline", "motion-filtering", "expression", "sensitivity",
                        "pressure-smoothing", "taper", "end-taper", "smoothing"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(chartPen.waitForExistence(timeout: 5))
        chartPen.tap()
        XCTAssertTrue(app.buttons["free-ink-clear-practice-staff"].isHittable)
        XCTAssertTrue(more.isHittable, "Show the additional controls on entry at standard text sizes")
        let compare = app.buttons["free-ink-practice-compare"]
        let initialFrame = compare.frame
        XCTAssertTrue(compare.isHittable)
        attach(app, name: "Free Ink practice staff before opening More Pen Controls")

        // Scroll in the form margin so revealing a lazy row never drags a slider.
        // Capture the frame before scrolling removes the pen choices from the form.
        let form = app.collectionViews.containing(.button, identifier: chartPen.identifier).firstMatch
        let frame = form.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: frame.minX + 12, dy: frame.minY + frame.height * 0.76))
        let end = origin.withOffset(CGVector(dx: frame.minX + 12, dy: frame.minY + frame.height * 0.50))
        @MainActor
        func reveal(_ element: XCUIElement) {
            for _ in 0..<6 {
                if element.exists, !element.frame.isEmpty, frame.contains(element.frame),
                   !element.isEnabled || element.isHittable { return }
                // Stop before lifting so a flick doesn't carry the preceding
                // slider off the top when checking two dependent controls.
                let back = element.exists && !element.frame.isEmpty && element.frame.minY < frame.minY
                (back ? end : start).press(forDuration: 0.05, thenDragTo: back ? start : end,
                                          withVelocity: .slow, thenHoldForDuration: 0.25)
            }
            XCTFail("Could not reveal \(element) in Pen Settings")
        }

        reveal(more)
        more.tap()
        var saved: [String: String] = [:]
        for (index, name) in controls.enumerated() {
            let slider = app.sliders["free-ink-pen-\(name)"]
            reveal(slider)
            if name == "motion-filtering" {
                // Start at Off even when a previous test run saved a nonzero value.
                filtering.adjust(toNormalizedSliderPosition: 0.5)
                let middle = filtering.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                let leading = filtering.coordinate(withNormalizedOffset: CGVector(dx: -0.08, dy: 0.5))
                middle.press(forDuration: 0.15, thenDragTo: leading)
                XCTAssertEqual(filtering.value as? String, "Off")
                reveal(expression)
                XCTAssertFalse(expression.isEnabled)
                reveal(filtering)
            }
            XCTAssertTrue(slider.isEnabled, name)
            XCTAssertTrue(slider.isHittable, name)
            if index == 0 {
                compare.tap()
                XCTAssertEqual(compare.label, "Show Preview")
            }
            slider.adjust(toNormalizedSliderPosition: CGFloat(index + 2) / 11)
            XCTAssertEqual(compare.label, "Show Original")
            XCTAssertTrue(compare.isHittable)
            XCTAssertEqual(compare.frame.midY, initialFrame.midY, accuracy: 2)
            let value = try XCTUnwrap(slider.value as? String)
            XCTAssertNotEqual(value, "Off", name)
            saved[name] = value
            if name == "expression" { attach(app, name: "More Pen Controls while writing") }
            if name == "pressure-smoothing" { attach(app, name: "Free Ink live pressure controls") }
            if name == "end-taper" { attach(app, name: "Free Ink independent tips") }
        }
        XCTAssertNotEqual(saved["taper"], saved["end-taper"])
        attach(app, name: "More Pen Controls when lifting Apple Pencil")
        done.tap()
        waitForRemoval(done, message: "Done applies the controls and closes Pen Settings")
        settings.tap()
        XCTAssertTrue(chartPen.waitForExistence(timeout: 5))
        XCTAssertTrue(chartPen.isSelected)
        XCTAssertTrue((more.value as? String)?.contains("Pressure Smoothing") == true)
        attach(app, name: "Free Ink saved effects summary")
        monoline.tap()
        XCTAssertTrue(monoline.isSelected)
        let active = try XCTUnwrap(more.value as? String)
        XCTAssertFalse(active.contains("Pressure Smoothing"))
        XCTAssertFalse(active.contains("Pressure Sensitivity"))
        XCTAssertTrue(active.contains("Expression"))
        reveal(more)
        more.tap()
        for name in controls {
            let slider = app.sliders["free-ink-pen-\(name)"]
            reveal(slider)
            XCTAssertEqual(slider.value as? String, saved[name], name)
            XCTAssertEqual(slider.isEnabled, !["pressure-smoothing", "sensitivity"].contains(name), name)
        }
        app.buttons["Cancel"].tap()
        waitForRemoval(done, message: "Cancel discards the temporary Monoline choice")
    }

    @MainActor
    func testFreeInkPenSettingsStackAtLargeText() throws {
        let app = try fixtureApplication(proPens: true)
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        defer { app.terminate() }
        openFixture(fixtureTitles[0], in: app)
        app.buttons["Free Ink"].tap()
        let settings = app.buttons["editor-free-ink-pen-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let first = app.buttons["free-ink-pen-style-chartPen"]
        let last = app.buttons["free-ink-pen-style-fountainPen"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(last.isHittable)
        XCTAssertGreaterThanOrEqual(last.frame.minY, first.frame.maxY)
        last.tap()
        XCTAssertTrue(last.isSelected)
        attach(app, name: "Free Ink large text pen choices")
        let slider = app.sliders["free-ink-pen-stabilization"]
        let clear = app.buttons["free-ink-clear-practice-staff"]
        let form = app.collectionViews.containing(.button, identifier: "free-ink-pen-style-chartPen").firstMatch
        for _ in 0..<3 {
            if slider.exists && slider.isHittable && clear.exists && clear.isHittable { break }
            form.swipeUp()
        }
        XCTAssertTrue(slider.isHittable)
        XCTAssertTrue(clear.isHittable)
        attach(app, name: "Free Ink large text stabilization and practice staff")
        app.buttons["Cancel"].tap()
        waitForRemoval(slider, message: "Cancel returns to the editor at large text sizes")
    }

    @MainActor
    func testMeasureAndRepeatToolbarCellsAreUniformInBothChartStyles() throws {
        try assertUniformMeasureAndRepeatToolbars(narrow: false)
    }

    @MainActor
    func testMeasureAndRepeatToolbarCellsAreUniformInNarrowWindowsInBothChartStyles() throws {
        try assertUniformMeasureAndRepeatToolbars(narrow: true)
    }

    @MainActor
    private func assertUniformMeasureAndRepeatToolbars(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Repeats", in: app)
            tapFirstRow(at: 0.47, in: app)
            var target = try selectedMeasure(in: app)
            XCTAssertGreaterThan(target, 1, "Use an interior measure with the ordinary Delete Measure action")
            let done = app.buttons["editor-active-tool-done"]
            let start = topRepeatAction("Start Repeat", in: app)
            let repeatOne = app.buttons["Repeat This Measure"]
            let removeRepeat = app.buttons["Remove Repeat"]
            let repeatButtons = [start, repeatOne, removeRepeat, app.buttons["Add Ending"],
                app.buttons["Edit Ending…"], app.buttons["Remove Ending"], done]
            let readyRepeat = try uniformToolbarFrames(repeatButtons,
                identifier: "editor-repeat-toolbar", narrow: narrow, in: app)
            XCTAssertFalse(removeRepeat.isEnabled)

            // Alternate labels reserve the same cells without changing the
            // actual action. A cancelled placement creates no saved repeat.
            tapControlEdge(start, at: 0.94)
            waitForContext("Start: \(target) · End: \(target)", in: app)
            let end = topRepeatAction("End Repeat", in: app)
            let cancelRepeat = app.buttons["Cancel"]
            let pendingRepeat = try uniformToolbarFrames([end, cancelRepeat, done],
                identifier: "editor-repeat-toolbar", narrow: narrow,
                checksRowCentering: false, in: app)
            assertSameToolbarSlots(pendingRepeat,
                as: [readyRepeat[0], readyRepeat[1], readyRepeat[6]])
            tapControlEdge(cancelRepeat, at: 0.94)
            waitForContext("Measure \(target) selected", in: app)
            XCTAssertFalse(removeRepeat.isEnabled, "Cancel leaves the measure without a new repeat")
            let cancelledRepeat = try uniformToolbarFrames(repeatButtons,
                identifier: "editor-repeat-toolbar", narrow: narrow, in: app)
            assertSameToolbarSlots(cancelledRepeat, as: readyRepeat)

            tapControlEdge(repeatOne, at: 0.94)
            XCTAssertTrue(removeRepeat.isEnabled, "The existing repeat end comes from the normal one-measure action")
            app.buttons["Measures"].tap()
            waitForPurpose("Change measures and rows", in: app)
            waitForContext("Measure \(target) selected", in: app)
            let addInside = app.buttons["Add Inside Repeat"]
            let addAfter = app.buttons["Add After Repeat"]
            let deleteRange = app.buttons["Delete Range…"]
            let deleteMeasure = app.buttons["Delete Measure…"]
            let measureButtons = [addInside, addAfter, app.buttons["Add bar stack"],
                app.buttons["Add opening bar"], app.buttons["Add double bar"], deleteRange, deleteMeasure, done]
            let readyMeasures = try uniformToolbarFrames(measureButtons,
                identifier: "editor-measure-toolbar", narrow: narrow, in: app)
            XCTAssertTrue(deleteRange.isEnabled && deleteMeasure.isEnabled)
            attach(app, name: "\(title) equal measure cells at repeat end \(narrow ? "narrow" : "regular")")

            tapControlEdge(deleteRange, at: 0.94)
            waitForContext("Delete range: measures \(target)–\(target)", in: app)
            let deleteTo = app.buttons["Delete To"]
            let cancelRange = app.buttons["Cancel"]
            let pendingRange = try uniformToolbarFrames([deleteTo, cancelRange, done],
                identifier: "editor-measure-toolbar", narrow: narrow,
                checksRowCentering: false, in: app)
            assertSameToolbarSlots(pendingRange,
                as: [readyMeasures[5], readyMeasures[6], readyMeasures[7]])
            attach(app, name: "\(title) delete-range cells stay reserved \(narrow ? "narrow" : "regular")")
            tapControlEdge(cancelRange, at: 0.94)
            waitForContext("Measure \(target) selected", in: app)
            let cancelledRange = try uniformToolbarFrames(measureButtons,
                identifier: "editor-measure-toolbar", narrow: narrow, in: app)
            assertSameToolbarSlots(cancelledRange, as: readyMeasures)

            // Tap the restored insertion control before any tool round-trip
            // can rebuild it. The selected new measure must own the repeat end.
            tapControlEdge(addInside, at: 0.94)
            waitForContext("Measure \(target + 1) selected", in: app)
            XCTAssertTrue(addInside.waitForExistence(timeout: 5))
            XCTAssertTrue(addInside.isEnabled && addAfter.isEnabled)
            XCTAssertFalse(app.buttons["Add bar after"].exists,
                "Add Inside Repeat carries the closing boundary to the new measure")
            let afterInsideInsertion = try uniformToolbarFrames(measureButtons,
                identifier: "editor-measure-toolbar", narrow: narrow, in: app)
            assertSameToolbarSlots(afterInsideInsertion, as: readyMeasures)
            target += 1

            tapControlEdge(deleteMeasure, at: 0.94)
            let confirmation = app.alerts["Delete Measure?"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Cancel"].tap()
            waitForRemoval(confirmation, message: "Cancel keeps the selected repeat measure")
            waitForContext("Measure \(target) selected", in: app)
            let afterConfirmation = try uniformToolbarFrames(measureButtons,
                identifier: "editor-measure-toolbar", narrow: narrow, in: app)
            assertSameToolbarSlots(afterConfirmation, as: readyMeasures)
            openTool("Repeats", in: app)
            XCTAssertTrue(removeRepeat.isEnabled, "Cancelling both deletion paths preserves the actual repeat")
            _ = try uniformToolbarFrames(repeatButtons,
                identifier: "editor-repeat-toolbar", narrow: narrow, in: app)

            // The resized controls still route through the original insertion
            // and Done actions; an outside insertion has no closing repeat.
            app.buttons["Measures"].tap()
            XCTAssertTrue(addAfter.waitForExistence(timeout: 5))
            tapControlEdge(addAfter, at: 0.94)
            waitForContext("Measure \(target + 1) selected", in: app)
            XCTAssertFalse(addInside.exists)
            let outsideButtons = [app.buttons["Add bar after"], app.buttons["Add bar stack"],
                app.buttons["Add opening bar"], app.buttons["Add double bar"], deleteRange, deleteMeasure, done]
            _ = try uniformToolbarFrames(outsideButtons,
                identifier: "editor-measure-toolbar", narrow: narrow, in: app)
            tapControlEdge(done, at: 0.94)
            waitForPurpose("Edit items on the chart", in: app)
            waitForContext("Measure \(target + 1) selected", in: app)
            openTool("Repeats", in: app)
            waitForContext("Measure \(target + 1) selected", in: app)
            XCTAssertFalse(removeRepeat.isEnabled, "Add After Repeat leaves the inserted measure outside the repeat")
            _ = try uniformToolbarFrames(repeatButtons,
                identifier: "editor-repeat-toolbar", narrow: narrow, in: app)
            attach(app, name: "\(title) equal repeat cells \(narrow ? "narrow" : "regular")")
            exitChart(in: app)
        }
    }

    /// Returns positions relative to the real toolbar, keeping contextual
    /// guidance wrapping separate from whether a button changes its slot.
    @MainActor
    private func uniformToolbarFrames(_ buttons: [XCUIElement], identifier: String,
        narrow: Bool, checksRowCentering: Bool = true, in app: XCUIApplication) throws -> [CGRect] {
        let toolbar = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(toolbar.waitForExistence(timeout: 5), identifier)
        let bounds = toolbar.frame
        XCTAssertFalse(bounds.isEmpty, identifier)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(bounds))
        if narrow { XCTAssertLessThanOrEqual(bounds.width, 360 + 1, "The toolbar itself uses the narrow editor") }
        else { XCTAssertGreaterThan(bounds.width, 360, "Exercise the regular toolbar width") }
        let canvas = try XCTUnwrap(documentViewport(in: app)).frame
        XCTAssertLessThanOrEqual(bounds.maxY, canvas.minY + 1, "Every toolbar cell stays above the chart")
        let frames = buttons.map { button -> CGRect in
            XCTAssertTrue(button.waitForExistence(timeout: 5), button.label)
            if button.isEnabled {
                if !button.isHittable {
                    let hittable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                        button.exists && button.isHittable
                    }, object: nil)
                    XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed,
                        "The restored control must become hittable: \(button.label)")
                }
                XCTAssertTrue(button.isHittable, button.label)
            }
            let frame = button.frame
            XCTAssertFalse(frame.isEmpty, button.label)
            XCTAssertTrue(bounds.insetBy(dx: -1, dy: -1).contains(frame), button.label)
            XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(frame), button.label)
            return frame
        }
        let reference = try XCTUnwrap(frames.first)
        XCTAssertEqual(reference.width, 110, accuracy: 1, "The finite toolbar cells retain their intended width")
        XCTAssertGreaterThanOrEqual(reference.height + 0.5, 62)
        for frame in frames {
            XCTAssertEqual(frame.width, reference.width, accuracy: 1)
            XCTAssertEqual(frame.height, reference.height, accuracy: 1,
                "Done and deletion actions share the insertion controls' cell height")
        }
        for first in frames.indices {
            for second in frames.indices where second > first {
                let intersection = frames[first].intersection(frames[second])
                XCTAssertTrue(intersection.isNull || intersection.width <= 1 || intersection.height <= 1,
                    "Toolbar cells must not overlap")
            }
        }
        if checksRowCentering {
            var rows: [CGRect] = []
            for frame in frames.sorted(by: { $0.minY < $1.minY }) {
                if let last = rows.last, abs(last.minY - frame.minY) < 2 {
                    rows[rows.count - 1] = last.union(frame)
                } else { rows.append(frame) }
            }
            for row in rows { XCTAssertEqual(row.midX, bounds.midX, accuracy: 2, "Each wrapped row stays centered") }
        }
        return frames.map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY) }
    }

    private func assertSameToolbarSlots(_ actual: [CGRect], as expected: [CGRect],
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (actual, expected) in zip(actual, expected) {
            XCTAssertEqual(actual.minX, expected.minX, accuracy: 1, file: file, line: line)
            XCTAssertEqual(actual.minY, expected.minY, accuracy: 1, file: file, line: line)
            XCTAssertEqual(actual.width, expected.width, accuracy: 1, file: file, line: line)
            XCTAssertEqual(actual.height, expected.height, accuracy: 1, file: file, line: line)
        }
    }


    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSidebarRoutesOpenTopActionsInBothChartStyles() throws {
        try assertSidebarRoutes(narrow: false)
    }

    @MainActor
    func testSidebarRoutesOpenTopActionsInNarrowWindowsInBothChartStyles() throws {
        try assertSidebarRoutes(narrow: true)
    }

    @MainActor
    func testQuickActionsHideAndOpenInBothChartStyles() throws {
        try assertQuickActionsVisibility(narrow: false)
    }

    @MainActor
    func testQuickActionsHideAndOpenInNarrowWindowsInBothChartStyles() throws {
        try assertQuickActionsVisibility(narrow: true)
    }

    @MainActor
    func testMeasureNumberToolbarWordButtonsInBothChartStyles() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }

        @MainActor
        func recordAndCheckHeader(_ phase: String, chartTitle: String) {
            let controls = [("cancel", "Cancel"), ("apply", "Apply")].map { action, word in
                (button: app.buttons["chart-measure-numbers-\(action)"].firstMatch, word: word)
            }
            attach(app, name: "\(chartTitle) Measure Numbers toolbar words \(phase)")
            let details = controls.map { control -> String in
                let exists = control.button.exists
                return "expectedWord=\(control.word) exists=\(exists) "
                    + "actualLabel=\(exists ? control.button.label : "<absent>") "
                    + "frame=\(exists ? control.button.frame : .zero) "
                    + "window=\(app.windows.firstMatch.frame)"
            }.joined(separator: "\n")
            let geometry = XCTAttachment(string: details)
            geometry.name = "\(chartTitle) Measure Numbers toolbar word bounds \(phase)"
            geometry.lifetime = .keepAlways
            add(geometry)
            for control in controls {
                XCTAssertTrue(control.button.exists)
                XCTAssertEqual(control.button.label, control.word)
                XCTAssertGreaterThanOrEqual(control.button.frame.width, 64)
                XCTAssertGreaterThanOrEqual(control.button.frame.height, 44)
                XCTAssertTrue(app.windows.firstMatch.frame.contains(control.button.frame))
            }
            // AX labels and frames qualify the word targets. Screenshots separately
            // preserve the painted text; an AX label alone cannot prove no clipping.
        }

        for title in fixtureTitles {
            openFixture(title, in: app)
            let canvas = try XCTUnwrap(documentViewport(in: app))
            let originalCanvas = canvas.frame
            openMeasureNumberSettings(in: app)
            let shown = app.switches["chart-measure-numbers-shown"].firstMatch
            let originalShown = try XCTUnwrap(shown.value as? String)
            let input = app.textFields["chart-measure-numbers-custom-input"].firstMatch
            revealMeasureNumberElement(input, in: app)
            let originalInterval = try XCTUnwrap(input.value as? String)
            XCTAssertEqual(input.label, "Show every N measures")
            for suffix in ["every-1", "every-4", "every-5", "every-6", "custom"] {
                XCTAssertFalse(app.buttons["chart-measure-numbers-\(suffix)"].exists,
                    "One numeric field replaces the preset interval rows")
            }
            recordAndCheckHeader("before Cancel", chartTitle: title)
            try replaceMeasureNumberInterval(input, with: originalInterval == "6" ? "4" : "6", in: app)
            finishMeasureNumberSettings("cancel", in: app)
            assertSameCanvasFrame(canvas.frame, as: originalCanvas)
            openMeasureNumberSettings(in: app)
            XCTAssertEqual(shown.value as? String, originalShown)
            revealMeasureNumberElement(input, in: app)
            XCTAssertEqual(input.value as? String, originalInterval,
                "Cancelling the numeric draft preserves the original interval")

            try setMeasureNumbersShown(true, in: app)
            try replaceMeasureNumberInterval(input, with: "4", in: app)
            recordAndCheckHeader("before Apply", chartTitle: title)
            finishMeasureNumberSettings("apply", in: app)
            assertSameCanvasFrame(canvas.frame, as: originalCanvas)
            exitChart(in: app)
        }
    }

    @MainActor
    func testMeasureNumberSettingsCancelApplyCustomAndSaveReopenInBothChartStyles() throws {
        try assertMeasureNumberSettingsCancelApplyCustomAndSaveReopen(narrow: false)
    }

    @MainActor
    func testMeasureNumberSettingsCancelApplyCustomAndSaveReopenInNarrowEditorsInBothChartStyles() throws {
        try assertMeasureNumberSettingsCancelApplyCustomAndSaveReopen(narrow: true)
    }

    @MainActor
    private func assertMeasureNumberSettingsCancelApplyCustomAndSaveReopen(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }

        for title in fixtureTitles {
            openFixture(title, in: app)
            let originalCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            XCTAssertFalse(originalCanvas.isEmpty, "The real editor viewport must be present")
            if narrow {
                XCTAssertLessThanOrEqual(originalCanvas.width, 360,
                    "The narrow fixture must constrain the actual editor")
            } else {
                XCTAssertGreaterThan(originalCanvas.width, 360,
                    "The regular case must exercise the wider editor")
            }
            openMeasureNumberSettings(in: app)
            let shown = app.switches["chart-measure-numbers-shown"].firstMatch
            let preview = app.staticTexts["chart-measure-numbers-preview"]
            let input = app.textFields["chart-measure-numbers-custom-input"].firstMatch
            let initialShown = try XCTUnwrap(shown.value as? String)
            revealMeasureNumberElement(input, in: app)
            let initialInterval = try XCTUnwrap(input.value as? String)
            XCTAssertEqual(input.descendants(matching: .button)
                .matching(NSPredicate(format: "label IN %@", ["Keyboard", "Scribble"])).count, 0)

            // Draft changes are discarded through the normal perimeter Cancel.
            try setMeasureNumbersShown(initialShown != "1", in: app)
            try replaceMeasureNumberInterval(input, with: initialInterval == "6" ? "4" : "6", in: app)
            if narrow {
                let form = app.descendants(matching: .any)
                    .matching(identifier: "chart-measure-numbers-form").firstMatch
                let navigationBar = app.navigationBars["Measure Numbers"].firstMatch
                let keyboard = app.keyboards.firstMatch
                let keyboardExists = keyboard.exists
                let numericNames = (0...9).map { String($0) } + ["delete", "Delete"]
                let numericControls = app.descendants(matching: .any).matching(NSPredicate(format:
                    "identifier IN %@ OR label IN %@", numericNames, numericNames))
                let numericCount = numericControls.count
                let appFrame = app.frame
                var numericDetails = [
                    "numericControlQueryCount=\(numericCount) examined=\(min(numericCount, 64))"
                ]
                for index in 0..<min(numericCount, 64) {
                    let control = numericControls.element(boundBy: index)
                    guard control.exists,
                          control.elementType == .key || control.elementType == .button else { continue }
                    let frame = control.frame
                    let finite = frame.origin.x.isFinite && frame.origin.y.isFinite
                        && frame.width.isFinite && frame.height.isFinite
                    let inside = finite && !frame.isEmpty
                        && appFrame.insetBy(dx: -1, dy: -1).contains(frame)
                    numericDetails.append("role=\(control.elementType) id=\(control.identifier) "
                        + "label=\(control.label) frame=\(frame) finite=\(finite) "
                        + "insideApp=\(inside) hittable=\(control.isHittable)")
                }
                let details = ([
                    "editorViewportBeforeSheet=\(originalCanvas)",
                    "windowWhileEditing=\(app.windows.firstMatch.frame)",
                    "numberFormExists=\(form.exists) bounds=\(form.exists ? form.frame : .zero)",
                    "numberNavigationBar=\(navigationBar.frame)",
                    "numberFieldWhileEditing=\(input.frame)",
                    "keyboardCount=\(app.keyboards.count)",
                    "firstKeyboardExists=\(keyboardExists) "
                        + "frame=\(keyboardExists ? keyboard.frame : .zero) "
                        + "hittable=\(keyboardExists && keyboard.isHittable)"
                ] + numericDetails).joined(separator: "\n")
                let geometry = XCTAttachment(string: details)
                geometry.name = "\(title) numeric settings geometry from constrained narrow editor"
                geometry.lifetime = .keepAlways
                add(geometry)
            }
            finishMeasureNumberSettings("cancel", in: app)
            assertSameCanvasFrame(try XCTUnwrap(documentViewport(in: app)).frame, as: originalCanvas)
            exitChart(in: app)
            openFixture(title, in: app)
            openMeasureNumberSettings(in: app)
            XCTAssertEqual(shown.value as? String, initialShown)
            revealMeasureNumberElement(input, in: app)
            XCTAssertEqual(input.value as? String, initialInterval,
                "Cancel keeps the saved interval after normal chart reopen")

            try setMeasureNumbersShown(true, in: app)
            try replaceMeasureNumberInterval(input, with: "4", in: app)
            revealMeasureNumberElement(preview, requiresHittable: false, in: app)
            XCTAssertEqual(preview.label, "4, 8, 12, …")
            finishMeasureNumberSettings("apply", in: app)
            assertSameCanvasFrame(try XCTUnwrap(documentViewport(in: app)).frame, as: originalCanvas)
            exitChart(in: app)
            openFixture(title, in: app)
            openMeasureNumberSettings(in: app)
            XCTAssertEqual(shown.value as? String, "1")
            revealMeasureNumberElement(input, in: app)
            XCTAssertEqual(input.value as? String, "4", "Apply persists the numeric interval through save/exit/reopen")

            try setMeasureNumbersShown(false, in: app)
            finishMeasureNumberSettings("apply", in: app)
            openMeasureNumberSettings(in: app)
            XCTAssertEqual(shown.value as? String, "0")
            revealMeasureNumberElement(input, in: app)
            XCTAssertEqual(input.value as? String, "4", "Turning numbers off remembers the interval")
            revealMeasureNumberElement(preview, requiresHittable: false, in: app)
            XCTAssertEqual(preview.label, "4, 8, 12, …")

            try setMeasureNumbersShown(true, in: app)
            let apply = app.buttons["chart-measure-numbers-apply"].firstMatch
            let validation = app.staticTexts["chart-measure-numbers-validation"]
            // Use actual on-screen number-pad keys for both range boundaries.
            for invalid in ["0", "1001"] {
                try replaceMeasureNumberInterval(input, with: invalid, in: app)
                revealMeasureNumberElement(validation, requiresHittable: false, in: app)
                XCTAssertTrue(validation.waitForExistence(timeout: 5))
                XCTAssertFalse(apply.isEnabled, "An interval outside 1...1000 cannot apply")
                XCTAssertFalse(preview.exists)
            }
            try replaceMeasureNumberInterval(input, with: "1", in: app)
            waitForRemoval(validation, message: "Valid numeric input clears validation")
            XCTAssertTrue(apply.isEnabled)
            revealMeasureNumberElement(preview, requiresHittable: false, in: app)
            XCTAssertEqual(preview.label, "2, 3, 4, …", "Measure 1 is never labeled, even for interval 1")
            try replaceMeasureNumberInterval(input, with: "1000", in: app)
            revealMeasureNumberElement(preview, requiresHittable: false, in: app)
            XCTAssertEqual(preview.label, "1000", "No preview number exceeds the label ceiling")
            XCTAssertTrue(apply.isEnabled)
            try replaceMeasureNumberInterval(input, with: "5", in: app)
            revealMeasureNumberElement(preview, requiresHittable: false, in: app)
            XCTAssertEqual(preview.label, "5, 10, 15, …")
            finishMeasureNumberSettings("apply", in: app)
            assertSameCanvasFrame(try XCTUnwrap(documentViewport(in: app)).frame, as: originalCanvas)
            exitChart(in: app)
            openFixture(title, in: app)
            openMeasureNumberSettings(in: app)
            XCTAssertEqual(shown.value as? String, "1")
            revealMeasureNumberElement(input, in: app)
            XCTAssertEqual(input.value as? String, "5")
            revealMeasureNumberElement(preview, requiresHittable: false, in: app)
            XCTAssertEqual(preview.label, "5, 10, 15, …")
            attach(app, name: "\(title) saved numeric Measure Numbers interval after editor reopen")
            finishMeasureNumberSettings("cancel", in: app)
            exitChart(in: app)
        }
        // Preview launch reseeds this synthetic library at cold launch. This case
        // proves normal save/exit/reopen; model tests cover disk/cold persistence.
    }

    @MainActor
    private func openMeasureNumberSettings(in app: XCUIApplication) {
        let trigger = app.buttons["editor-document-settings"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            trigger.exists && trigger.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        tapControlEdge(trigger, at: 0.94)
        let settings = app.descendants(matching: .any)
            .matching(identifier: "chart-settings-list").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        let numbers = app.buttons["document-settings-measure-numbers"].firstMatch
        for _ in 0..<6 {
            if numbers.exists && numbers.isHittable { break }
            settings.swipeUp()
        }
        tapControlEdge(numbers, at: 0.94)
        XCTAssertTrue(app.navigationBars["Measure Numbers"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["chart-measure-numbers-instruction"].exists)
        XCTAssertTrue(app.buttons["chart-measure-numbers-apply"].exists)
        XCTAssertTrue(app.switches["chart-measure-numbers-shown"].firstMatch.exists)
    }

    @MainActor
    private func setMeasureNumbersShown(_ enabled: Bool, in app: XCUIApplication) throws {
        let toggle = app.switches["chart-measure-numbers-shown"].firstMatch
        revealMeasureNumberElement(toggle, scrollTowardBottom: false, in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let current = try XCTUnwrap(toggle.value as? String)
        if current != (enabled ? "1" : "0") { tapControlEdge(toggle, at: 0.94) }
        XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
    }

    @MainActor
    private func replaceMeasureNumberInterval(_ input: XCUIElement, with text: String,
        in app: XCUIApplication) throws {
        XCTAssertTrue(text.utf8.allSatisfy { (48...57).contains($0) })
        revealMeasureNumberElement(input, in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let previous = try XCTUnwrap(input.value as? String)
        tapControlEdge(input, at: 0.94)

        // iPad number entry can use a compact popover while a separate full
        // Keyboard remains below the app. Resolve actual on-screen controls,
        // rather than treating that latent Keyboard as the input surface.
        @MainActor
        func visibleControls(named names: [String]) -> [XCUIElement]? {
            let query = app.descendants(matching: .any).matching(NSPredicate(format:
                "identifier IN %@ OR label IN %@", names, names))
            let count = query.count
            guard count <= 64 else { return nil }
            let appFrame = app.frame
            return (0..<count).compactMap { index in
                let control = query.element(boundBy: index)
                guard control.elementType == .key || control.elementType == .button,
                      control.exists else { return nil }
                let frame = control.frame
                guard frame.origin.x.isFinite, frame.origin.y.isFinite,
                      frame.width.isFinite, frame.height.isFinite, !frame.isEmpty,
                      appFrame.insetBy(dx: -1, dy: -1).contains(frame) else { return nil }
                guard control.isHittable else { return nil }
                return control
            }
        }

        @MainActor
        func attachInputDiagnostic(_ phase: String, names: [String]) {
            var lines = ["phase=\(phase) requestedExactNames=\(names)", "appFrame=\(app.frame)"]
            let windowCount = app.windows.count
            lines.append("windows=\(windowCount) examined=\(min(windowCount, 4))")
            for index in 0..<min(windowCount, 4) {
                let window = app.windows.element(boundBy: index)
                guard window.exists else { continue }
                let frame = window.frame
                guard frame.origin.x.isFinite, frame.origin.y.isFinite,
                      frame.width.isFinite, frame.height.isFinite, !frame.isEmpty,
                      app.frame.insetBy(dx: -1, dy: -1).contains(frame) else { continue }
                lines.append("window[\(index)] exists=true frame=\(frame) hittable=\(window.isHittable)")
            }
            // Exact digit AX names are deliberately not guessed. If a digit
            // cannot be found, retain the visible key/button semantics here.
            for (role, query) in [("key", app.keys), ("button", app.buttons)] {
                let count = query.count
                lines.append("\(role)Count=\(count) examined=\(min(count, 128))")
                for index in 0..<min(count, 128) {
                    let control = query.element(boundBy: index)
                    guard control.exists else { continue }
                    let frame = control.frame
                    guard frame.origin.x.isFinite, frame.origin.y.isFinite,
                          frame.width.isFinite, frame.height.isFinite, !frame.isEmpty,
                          app.frame.insetBy(dx: -1, dy: -1).contains(frame) else { continue }
                    guard control.isHittable else { continue }
                    lines.append("\(role)[\(index)] id=\(control.identifier) label=\(control.label) frame=\(frame)")
                }
            }
            let metadata = XCTAttachment(string: lines.joined(separator: "\n"))
            metadata.name = "Measure Numbers visible numeric input controls - \(phase)"
            metadata.lifetime = .keepAlways
            add(metadata)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Measure Numbers numeric popover - \(phase)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        @MainActor
        func readyControl(named names: [String], action: String) throws -> XCUIElement {
            var resolved: XCUIElement?
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let controls = visibleControls(named: names), controls.count == 1 else { return false }
                resolved = controls[0]
                return true
            }, object: nil)
            let outcome = XCTWaiter.wait(for: [ready], timeout: 5)
            if outcome != .completed { attachInputDiagnostic(action, names: names) }
            XCTAssertEqual(outcome, .completed,
                "The real on-screen number input must expose one reachable \(action) control")
            let control = try XCTUnwrap(resolved)
            XCTAssertTrue(control.exists)
            let frame = control.frame
            XCTAssertTrue(frame.origin.x.isFinite && frame.origin.y.isFinite
                && frame.width.isFinite && frame.height.isFinite && !frame.isEmpty
                && app.frame.insetBy(dx: -1, dy: -1).contains(frame))
            XCTAssertTrue(control.isHittable)
            return control
        }

        let deleteNames = ["delete", "Delete"]
        _ = try readyControl(named: deleteNames, action: "Delete")
        for _ in previous {
            let delete = try readyControl(named: deleteNames, action: "Delete")
            delete.tap()
        }
        XCTAssertEqual(input.value as? String, "")
        for digit in text {
            let key = try readyControl(named: [String(digit)], action: "digit \(digit)")
            key.tap()
        }
        XCTAssertEqual(input.value as? String, text)
        // The caller exercises the settings sheet's actual Cancel or Apply
        // action after this real touch-key entry. OS Done is not verified here.
    }

    @MainActor
    private func revealMeasureNumberElement(_ element: XCUIElement,
        scrollTowardBottom: Bool = true, requiresHittable: Bool = true, in app: XCUIApplication) {
        let form = app.descendants(matching: .any)
            .matching(identifier: "chart-measure-numbers-form").firstMatch
        guard form.waitForExistence(timeout: 5) else {
            attach(app, name: "Missing Measure Numbers form before revealing its target")
            XCTFail("The exact Measure Numbers form must own scrolling")
            return
        }

        @MainActor
        func visibleFormFrame() -> CGRect {
            var frame = form.frame.intersection(app.windows.firstMatch.frame)
            let navigation = app.navigationBars["Measure Numbers"]
            if navigation.exists {
                let top = max(frame.minY, navigation.frame.maxY)
                frame = CGRect(x: frame.minX, y: top, width: frame.width,
                    height: max(0, frame.maxY - top))
            }
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && frame.intersects(keyboard.frame) {
                frame.size.height = max(0, min(frame.maxY, keyboard.frame.minY) - frame.minY)
            }
            return frame.insetBy(dx: 2, dy: 4)
        }

        // Each step is a real drag contained in the visible Form, never the
        // obscured document canvas or keyboard. Lazy rows are revealed by
        // scrolling before their existence or keyboard-input assertions.
        for _ in 0..<6 {
            let visible = visibleFormFrame()
            if element.exists, !element.frame.isEmpty, visible.contains(element.frame),
               !requiresHittable || element.isHittable { return }
            guard visible.width >= 44, visible.height >= 44 else { break }
            var towardBottom = scrollTowardBottom
            if element.exists, !element.frame.isEmpty {
                if element.frame.minY < visible.minY { towardBottom = false }
                else if element.frame.maxY > visible.maxY { towardBottom = true }
            }
            let lower = visible.minY + visible.height * 0.75
            let upper = visible.minY + visible.height * 0.25
            let origin = form.frame.origin
            let start = form.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: visible.midX - origin.x, dy: (towardBottom ? lower : upper) - origin.y))
            let end = form.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
                dx: visible.midX - origin.x, dy: (towardBottom ? upper : lower) - origin.y))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        let visible = visibleFormFrame()
        if element.exists, !element.frame.isEmpty, visible.contains(element.frame),
           !requiresHittable || element.isHittable { return }
        let exists = element.exists
        let identifier = exists ? element.identifier : "<unresolved lazy target>"
        attach(app, name: "Unreachable Measure Numbers element \(identifier)")
        let details = XCTAttachment(string: "identifier=\(identifier) exists=\(exists) "
            + "visibleFormFrame=\(visible) formFrame=\(form.frame) "
            + "elementFrame=\(exists ? element.frame : .zero)")
        details.name = "Measure Numbers form reveal geometry"
        details.lifetime = .keepAlways
        add(details)
        XCTFail("The Measure Numbers element must be fully visible in its Form: \(identifier)")
    }

    @MainActor
    private func finishMeasureNumberSettings(_ action: String, in app: XCUIApplication) {
        let sheet = app.navigationBars["Measure Numbers"]
        let button = app.buttons["chart-measure-numbers-\(action)"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isEnabled)
        let frame = button.frame
        let window = app.windows.firstMatch.frame

        @MainActor
        func recordEdgeEvidence(_ phase: String) {
            let exists = button.exists
            let currentFrame = exists ? button.frame : .zero
            let label = exists ? button.label : "<absent>"
            let details = "phase=\(phase) identifier=chart-measure-numbers-\(action) label=\(label) "
                + "exists=\(exists) enabled=\(exists && button.isEnabled) hittable=\(exists && button.isHittable) "
                + "buttonFrame=\(currentFrame) windowFrame=\(app.windows.firstMatch.frame) "
                + "normalizedTap=(0.94, 0.5) "
                + "screenTap=(\(currentFrame.minX + currentFrame.width * 0.94), \(currentFrame.midY)) "
                + "sheetExists=\(sheet.exists)"
            let geometry = XCTAttachment(string: details)
            geometry.name = "Measure Numbers \(action) \(phase) edge geometry"
            geometry.lifetime = .keepAlways
            add(geometry)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Measure Numbers \(action) \(phase)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }

        recordEdgeEvidence("before edge tap")
        XCTAssertGreaterThanOrEqual(frame.width, 44)
        XCTAssertGreaterThanOrEqual(frame.height, 44)
        XCTAssertTrue(window.contains(frame), "The advertised action target stays inside the window")
        tapControlEdge(button, at: 0.94)
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !sheet.exists }, object: nil)
        let result = XCTWaiter.wait(for: [dismissed], timeout: 5)
        if result != .completed { recordEdgeEvidence("dismissal failed") }
        XCTAssertEqual(result, .completed, "\(action) dismisses Measure Numbers")
    }

    @MainActor
    private func assertQuickActionsVisibility(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            let quickActionsTitle = app.staticTexts["editor-quick-actions-title"]
            let toggle = app.buttons["editor-quick-actions-toggle"]
            let sidebarRepeat = app.buttons["editor-sidebar-repeat"]
            let layoutAction = app.buttons["measure-layout-action-evenRowWidths"]
            XCTAssertTrue(quickActionsTitle.waitForExistence(timeout: 5))
            XCTAssertEqual(quickActionsTitle.label, "Quick Actions")
            XCTAssertEqual(toggle.label, "Collapse Quick Actions")
            XCTAssertEqual(toggle.value as? String, "Open")
            XCTAssertTrue(sidebarRepeat.exists)
            XCTAssertFalse(sidebarRepeat.isEnabled, "Repeat waits for an actual selected measure")
            assertLayoutActionsDisabled(in: app)
            assertQuickActionsTitleCentered(quickActionsTitle, in: app)
            attach(app, name: "\(title) with Quick Actions open at \(narrow ? "360 points" : "standard width")")

            let openCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            tapControlEdge(toggle, at: 0.75)
            XCTAssertEqual(toggle.label, "Open Quick Actions")
            XCTAssertEqual(toggle.value as? String, "Hidden")
            XCTAssertFalse(sidebarRepeat.exists)
            XCTAssertFalse(layoutAction.exists)
            let hiddenCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            if narrow {
                XCTAssertTrue(quickActionsTitle.exists)
                XCTAssertEqual(hiddenCanvas.width, openCanvas.width, accuracy: 2)
                XCTAssertLessThan(hiddenCanvas.minY, openCanvas.minY - 16)
                XCTAssertGreaterThan(hiddenCanvas.height, openCanvas.height + 16)
            } else {
                XCTAssertLessThan(hiddenCanvas.minX, openCanvas.minX - 16)
                XCTAssertGreaterThan(hiddenCanvas.width, openCanvas.width + 16)
            }
            attach(app, name: "\(title) with Quick Actions hidden at \(narrow ? "360 points" : "standard width")")

            tapControlEdge(toggle, at: 0.75)
            XCTAssertEqual(toggle.label, "Collapse Quick Actions")
            XCTAssertEqual(toggle.value as? String, "Open")
            XCTAssertTrue(sidebarRepeat.exists)
            XCTAssertFalse(sidebarRepeat.isEnabled, "Reopening Quick Actions does not select a fallback measure")
            assertLayoutActionsDisabled(in: app)
            let restoredCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            XCTAssertEqual(restoredCanvas.minX, openCanvas.minX, accuracy: 2)
            XCTAssertEqual(restoredCanvas.minY, openCanvas.minY, accuracy: 2)
            XCTAssertEqual(restoredCanvas.width, openCanvas.width, accuracy: 2)

            // Toggling the rail while placing a repeat keeps the in-flight range.
            tapFirstRow(at: 0.47, in: app)
            let end = try selectedMeasure(in: app)
            tapFirstRow(at: 0.18, in: app)
            let start = try waitForDifferentSelectedMeasure(than: end, in: app)
            XCTAssertLessThan(start, end)
            tapControlEdge(sidebarRepeat, at: 0.94)
            waitForContext("Start: \(start) · End: \(start)", in: app)
            let topEnd = topRepeatAction("End Repeat", in: app)
            XCTAssertFalse(topEnd.exists)
            XCTAssertEqual(sidebarRepeat.label, "End Repeat")
            let cancel = app.buttons["Cancel"]
            XCTAssertTrue(cancel.isHittable)
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Start: \(start) · End: \(end)", in: app)

            tapControlEdge(toggle, at: 0.75)
            waitForContext("Start: \(start) · End: \(end)", in: app)
            XCTAssertTrue(topEnd.waitForExistence(timeout: 5), "A hidden rail leaves a way to finish")
            XCTAssertTrue(topEnd.isHittable)
            XCTAssertTrue(cancel.isHittable)
            XCTAssertFalse(sidebarRepeat.exists)

            tapControlEdge(toggle, at: 0.75)
            waitForContext("Start: \(start) · End: \(end)", in: app)
            XCTAssertFalse(topEnd.exists)
            XCTAssertEqual(sidebarRepeat.label, "End Repeat")
            XCTAssertTrue(cancel.isHittable)
            tapControlEdge(sidebarRepeat, at: 0.06)
            waitForContext("Measure \(end) selected", in: app)
            XCTAssertEqual(sidebarRepeat.label, "Start Repeat")
            XCTAssertTrue(app.buttons["Remove Repeat"].isEnabled, "The sidebar commits the retained range")
            exitChart(in: app)
        }
    }

    @MainActor
    private func assertQuickActionsTitleCentered(_ title: XCUIElement, in app: XCUIApplication) {
        let toolIDs = ["repeat", "text", "form-markers", "time-signature"].map { "editor-sidebar-\($0)" }
        let layoutIDs = layoutActionIDs.map { "measure-layout-action-\($0)" }
        let buttonFrames = (toolIDs + layoutIDs).map { id in
            let button = app.buttons[id]
            XCTAssertTrue(button.exists, id)
            return button.frame
        }
        let buttonBounds = buttonFrames.reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(title.frame.midX, buttonBounds.midX, accuracy: 2,
                       "Quick Actions centers over the full button area")
        XCTAssertLessThanOrEqual(title.frame.maxY, buttonBounds.minY + 1)
    }

    @MainActor
    private func assertSidebarRoutes(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            XCTAssertFalse(app.buttons["Tools"].exists)
            let canvas = try XCTUnwrap(documentViewport(in: app)).frame
            let sidebarEntries = ["repeat", "text", "form-markers", "time-signature"]
            for id in sidebarEntries {
                let button = app.buttons["editor-sidebar-\(id)"]
                XCTAssertTrue(button.waitForExistence(timeout: 5), id)
                if id == "repeat" {
                    XCTAssertFalse(button.isEnabled, "The immediate repeat action needs a selected measure")
                } else {
                    XCTAssertTrue(button.isEnabled && button.isHittable,
                        "Creation tools remain reachable before selecting their first target")
                }
                XCTAssertGreaterThanOrEqual(button.frame.height + 0.5, 44, id)
                XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(button.frame), id)
                if narrow {
                    XCTAssertLessThanOrEqual(button.frame.maxY, canvas.minY + 1, id)
                } else {
                    XCTAssertLessThanOrEqual(button.frame.maxX, canvas.minX + 1, id)
                }
            }

            openTool("Repeats", in: app)
            waitForPurpose("Repeat measures or add an ending", in: app)
            XCTAssertTrue(topRepeatAction("Start Repeat", in: app).isHittable)
            XCTAssertTrue(app.buttons["Repeat This Measure"].isHittable)
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "editor-tools-popover").firstMatch.exists)

            openTool("Text", in: app)
            waitForPurpose("Place or edit a text cue", in: app)
            tapFirstRow(at: 0.18, in: app)
            XCTAssertTrue(app.buttons["Above"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Below"].isHittable)
            XCTAssertFalse(app.textViews["editor-cue-text-entry"].exists,
                "Opening Add Text leaves input idle while choosing a position")
            XCTAssertFalse(app.keyboards.firstMatch.exists)

            openTool("Form Markers", in: app)
            let segno = app.buttons["form-marker-option-segno"]
            XCTAssertTrue(segno.waitForExistence(timeout: 5))
            XCTAssertTrue(segno.isHittable, "Form Markers offers direct marker buttons")
            XCTAssertFalse(app.navigationBars["Form Markers"].exists)
            try assertPickerRowsCentered("form-marker-option-", in: app)
            attach(app, name: "\(title) centered Form Markers at \(narrow ? "360 points" : "standard width")")
            tapFirstRow(at: 0.47, in: app)
            XCTAssertGreaterThan(try selectedMeasure(in: app), 1, "Form Markers can retarget the chart")

            openTool("Time Signature", in: app)
            waitForPurpose("Change the meter from a measure", in: app)
            let meter = app.buttons["editor-time-signature-3-4"]
            XCTAssertTrue(meter.waitForExistence(timeout: 5))
            XCTAssertTrue(meter.isHittable)
            XCTAssertTrue(app.buttons["editor-time-signature-custom"].isHittable)
            XCTAssertFalse(app.navigationBars["Apply 3/4"].exists,
                "Opening the tool allows target selection before applying a meter")
            try assertPickerRowsCentered("editor-time-signature-", in: app)
            attach(app, name: "\(title) centered Time Signature at \(narrow ? "360 points" : "standard width")")
            exitChart(in: app)
        }
    }

    @MainActor
    private func assertPickerRowsCentered(_ identifierPrefix: String, in app: XCUIApplication) throws {
        let canvas = try XCTUnwrap(documentViewport(in: app)).frame
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", identifierPrefix))
        XCTAssertGreaterThan(choices.count, 1)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.isHittable)
        let frames = (choices.allElementsBoundByIndex + [done]).map(\.frame).sorted { $0.minY < $1.minY }
        var rows: [CGRect] = []
        for frame in frames {
            XCTAssertLessThanOrEqual(frame.maxY, canvas.minY + 1, "Picker buttons are above the chart")
            if let last = rows.last, frame.minY < last.maxY - 2 {
                rows[rows.count - 1] = last.union(frame)
            } else {
                rows.append(frame)
            }
        }
        for row in rows {
            XCTAssertEqual(row.midX, canvas.midX, accuracy: 4, "Each picker row centers over the chart")
        }
    }

    @MainActor
    func testChartTitleAndMeasuresOpenFromTheirVisibleEdgesInBothStyles() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            let settings = app.buttons["editor-document-settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(settings.frame.width, app.windows.firstMatch.frame.width * 0.25)
            XCTAssertGreaterThanOrEqual(settings.frame.height, 44)
            let addPage = app.buttons["document-settings-add-page"]
            for offset in [0.04, 0.96] {
                tapControlEdge(settings, at: offset)
                XCTAssertTrue(app.buttons["chart-settings-close"].waitForExistence(timeout: 5))
                // Pages is the last section of the scrolling Chart Settings list.
                let list = app.collectionViews["chart-settings-list"]
                for _ in 0..<4 where !addPage.exists || !addPage.isHittable {
                    list.swipeUp()
                }
                XCTAssertTrue(addPage.isHittable)
                XCTAssertEqual(addPage.label, "Add Page")
                dismissOpenMenu(in: app)
                waitForRemoval(addPage, message: "Dismissing document settings leaves its trigger ready")
            }

            tapControlEdge(app.buttons["Measures"], at: 0.95)
            waitForPurpose("Change measures and rows", in: app)
            assertLayoutActionsDisabled(in: app)
            XCTAssertTrue(app.buttons["Add bar after"].isHittable)
            exitChart(in: app)
        }
    }

    @MainActor
    func testAddMultipleAndFirstEndingRowsHandOffToExistingSheetsInBothStyles() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            let selectPurpose = app.staticTexts["editor-guidance-purpose"].label
            app.buttons["Measures"].tap()
            tapFirstRow(at: 0.18, in: app)
            let measure = try selectedMeasure(in: app)
            let multiple = app.buttons["Add Multiple After…"]
            XCTAssertTrue(multiple.waitForExistence(timeout: 5))
            XCTAssertTrue(multiple.isHittable)
            XCTAssertGreaterThanOrEqual(multiple.frame.height, 44)
            // This app-owned Button has no long-press action. A brief hold can
            // expose its pressed outline in an already-running Simulator video;
            // release still invokes the same single existing sheet handoff.
            multiple.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
                .press(forDuration: 0.25)
            let stack = app.navigationBars["Measure Stack"]
            XCTAssertTrue(stack.waitForExistence(timeout: 5))
            XCTAssertTrue(stack.buttons["Cancel"].isHittable)
            XCTAssertTrue(stack.buttons["Add"].isEnabled)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            stack.buttons["Cancel"].tap()
            waitForRemoval(stack, message: "Cancel closes Measure Stack without inserting measures")
            waitForContext("Measure \(measure) selected", in: app)
            XCTAssertTrue(multiple.isHittable)

            openTool("Repeats", in: app)
            tapFirstRow(at: 0.18, in: app)
            tapControlEdge(app.buttons["Add Ending"], at: 0.94)
            let firstEnding = app.buttons["1st Ending…"]
            XCTAssertTrue(firstEnding.waitForExistence(timeout: 5))
            tapControlEdge(firstEnding, at: 0.94)
            let ending = app.navigationBars["Add Ending"]
            XCTAssertTrue(ending.waitForExistence(timeout: 5))
            waitForRemoval(firstEnding, message: "The ending popover yields to the existing editor")
            let cancel = app.buttons["ending-editor-cancel"]
            let apply = app.buttons["ending-editor-apply"]
            XCTAssertTrue(cancel.isHittable)
            XCTAssertTrue(apply.isEnabled)
            XCTAssertTrue(app.textFields["ending-editor-label"].exists)
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            cancel.tap()
            waitForRemoval(ending, message: "Cancel closes the ending editor without applying its draft")
            // presentNewEndingEditor deliberately enters Select before opening
            // the sheet; cancel returns there, rather than restoring Repeats.
            waitForPurpose(selectPurpose, in: app)
            attach(app, name: "\(title) Add Multiple and 1st Ending preserve existing sheet handoffs")
            exitChart(in: app)
        }
    }

    @MainActor
    func testRepeatStartAndEndRemainSelectableInBothChartStyles() throws {
        try assertDirectRepeatActions(narrow: false)
    }

    @MainActor
    func testDirectRepeatActionsStayReachableInNarrowWindowsInBothChartStyles() throws {
        try assertDirectRepeatActions(narrow: true)
    }

    @MainActor
    private func assertDirectRepeatActions(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Repeats", in: app)

            let initial = try selectedMeasure(in: app)
            tapFirstRow(at: 0.47, in: app)
            let end = try waitForDifferentSelectedMeasure(than: initial, in: app)
            tapFirstRow(at: 0.18, in: app)
            let start = try waitForDifferentSelectedMeasure(than: end, in: app)
            XCTAssertLessThan(start, end)

            let startRepeat = topRepeatAction("Start Repeat", in: app)
            let sidebarRepeat = app.buttons["editor-sidebar-repeat"]
            let repeatThisMeasure = app.buttons["Repeat This Measure"]
            let endRepeat = topRepeatAction("End Repeat", in: app)
            let cancel = app.buttons["Cancel"]
            let removeRepeat = app.buttons["Remove Repeat"]
            let editEnding = app.buttons["Edit Ending…"]
            let removeEnding = app.buttons["Remove Ending"]
            XCTAssertFalse(app.buttons["Repeat Measures"].exists)
            XCTAssertFalse(app.buttons["Manage"].exists)
            let readyFrames = repeatActionFrames(startRepeat, repeatThisMeasure, in: app)
            XCTAssertEqual(sidebarRepeat.label, "Start Repeat")
            for action in [removeRepeat, editEnding, removeEnding] {
                XCTAssertTrue(action.exists, "Existing-mark actions are directly available in Repeats")
                XCTAssertFalse(action.isEnabled, "An empty measure has no mark to edit or remove")
            }
            let canvas = try XCTUnwrap(documentViewport(in: app)).frame
            if narrow {
                XCTAssertLessThanOrEqual(canvas.width, 360, "The narrow fixture must constrain the editor")
            } else {
                XCTAssertGreaterThan(canvas.width, 360, "The standard fixture must exercise the wider editor")
            }

            tapControlEdge(repeatThisMeasure, at: 0.94)
            waitForContext("Measure \(start) selected", in: app)
            XCTAssertTrue(startRepeat.isHittable, "A one-measure repeat commits in one tap")
            XCTAssertFalse(endRepeat.exists)
            XCTAssertTrue(removeRepeat.isEnabled, "Repeat This Measure applies to the selected measure")
            XCTAssertFalse(editEnding.isEnabled, "A repeat alone does not enable ending edits")

            tapFirstRow(at: 0.47, in: app)
            waitForContext("Measure \(end) selected", in: app)
            XCTAssertFalse(removeRepeat.isEnabled, "A different measure cannot remove the saved repeat")
            tapFirstRow(at: 0.18, in: app)
            waitForContext("Measure \(start) selected", in: app)
            tapControlEdge(removeRepeat, at: 0.94)
            XCTAssertFalse(removeRepeat.isEnabled, "The direct action clears the selected repeat in one tap")

            // Start in Select using the sidebar, then cancel with the top action.
            app.buttons["Select"].tap()
            waitForPurpose("Edit items on the chart", in: app)
            tapControlEdge(sidebarRepeat, at: 0.94)
            waitForPurpose("Repeat measures or add an ending", in: app)
            waitForContext("Start: \(start) · End: \(start)", in: app)
            XCTAssertEqual(sidebarRepeat.label, "End Repeat")
            XCTAssertFalse(startRepeat.exists)
            XCTAssertFalse(repeatThisMeasure.exists)
            XCTAssertFalse(endRepeat.exists, "Sidebar placement has just one End Repeat action")
            XCTAssertTrue(cancel.isHittable)

            tapFirstRow(at: 0.47, in: app)
            waitForContext("Start: \(start) · End: \(end)", in: app)
            tapControlEdge(cancel, at: 0.94)
            waitForContext("Measure \(end) selected", in: app)
            XCTAssertTrue(startRepeat.isHittable)
            XCTAssertTrue(repeatThisMeasure.isHittable)
            XCTAssertFalse(endRepeat.exists)
            XCTAssertFalse(cancel.exists)
            XCTAssertFalse(removeRepeat.isEnabled, "Cancel leaves the endpoint without a saved repeat")
            XCTAssertEqual(sidebarRepeat.label, "Start Repeat")

            tapFirstRow(at: 0.18, in: app)
            waitForContext("Measure \(start) selected", in: app)
            tapControlEdge(startRepeat, at: 0.94)
            let pendingFrames = repeatActionFrames(endRepeat, cancel, in: app)
            for (ready, pending) in zip(readyFrames, pendingFrames) {
                XCTAssertEqual(ready.midX, pending.midX, accuracy: 2)
                XCTAssertEqual(ready.midY, pending.midY, accuracy: 2)
            }
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Start: \(start) · End: \(end)", in: app)
            tapFirstRow(at: 0.18, in: app)
            waitForContext("Start: \(start) · End: \(start)", in: app)
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Start: \(start) · End: \(end)", in: app)
            XCTAssertEqual(sidebarRepeat.label, "Start Repeat")
            XCTAssertFalse(sidebarRepeat.isEnabled, "Toolbar placement has no second active repeat control")
            tapControlEdge(endRepeat, at: 0.06)
            waitForContext("Measure \(end) selected", in: app)
            XCTAssertEqual(sidebarRepeat.label, "Start Repeat")
            XCTAssertTrue(startRepeat.isHittable)
            XCTAssertTrue(repeatThisMeasure.isHittable)
            XCTAssertFalse(endRepeat.exists)
            XCTAssertFalse(cancel.exists)
            XCTAssertTrue(removeRepeat.isEnabled, "End Repeat commits the final endpoint")

            if !narrow {
                tapControlEdge(repeatThisMeasure, at: 0.94)
                tapControlEdge(removeRepeat, at: 0.94)
                let singleRepeat = app.buttons["Repeat · Measure \(end)"]
                XCTAssertTrue(singleRepeat.waitForExistence(timeout: 5),
                    "A shared boundary offers the specific repeat ranges")
                XCTAssertTrue(app.buttons["Repeat · Measures \(start)–\(end)"].exists)
                singleRepeat.tap()
                waitForRemoval(singleRepeat, message: "Removing a marked repeat dismisses the chooser")
                XCTAssertTrue(removeRepeat.isEnabled, "The other repeat at the same boundary stays in place")
            }

            tapFirstRow(at: 0.76, in: app)
            let outside = try waitForDifferentSelectedMeasure(than: end, in: app)
            XCTAssertGreaterThan(outside, end)
            XCTAssertFalse(removeRepeat.isEnabled, "A measure outside the range has no repeat boundary")
            tapFirstRow(at: 0.18, in: app)
            waitForContext("Measure \(start) selected", in: app)
            XCTAssertTrue(removeRepeat.isEnabled, "Either boundary can target the range")
            tapControlEdge(removeRepeat, at: 0.94)
            XCTAssertFalse(removeRepeat.isEnabled)
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Measure \(end) selected", in: app)
            XCTAssertFalse(removeRepeat.isEnabled, "Removing the repeat clears both boundaries")
            attach(app, name: "\(title) direct repeat actions at \(narrow ? "narrow" : "standard") width")
            exitChart(in: app)
        }
    }

    @MainActor
    private func repeatActionFrames(_ first: XCUIElement, _ second: XCUIElement, in app: XCUIApplication) -> [CGRect] {
        let frames = [first, second].map { button in
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertTrue(button.isHittable)
            XCTAssertTrue(button.isEnabled)
            let frame = button.frame
            XCTAssertGreaterThanOrEqual(frame.height + 0.5, 44)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(frame))
            return frame
        }
        XCTAssertLessThanOrEqual(frames[0].maxX, frames[1].minX)
        XCTAssertEqual(frames[0].midY, frames[1].midY, accuracy: 1)
        return frames
    }

    @MainActor
    func testDirectEndingActionsTrackTheSelectedMeasureInBothChartStyles() throws {
        let app = try fixtureApplication(narrow: true)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Repeats", in: app)

            tapFirstRow(at: 0.18, in: app)
            let start = try selectedMeasure(in: app)
            let editEnding = app.buttons["Edit Ending…"]
            let removeEnding = app.buttons["Remove Ending"]
            XCTAssertTrue(editEnding.exists)
            XCTAssertTrue(removeEnding.exists)
            XCTAssertFalse(editEnding.isEnabled)
            XCTAssertFalse(removeEnding.isEnabled)

            tapControlEdge(app.buttons["Add Ending"], at: 0.94)
            let startEnding = app.buttons["Start 1st Ending Here"]
            XCTAssertTrue(startEnding.waitForExistence(timeout: 5))
            tapControlEdge(startEnding, at: 0.94)
            tapFirstRow(at: 0.69, in: app)
            let context = app.staticTexts["editor-guidance-context"]
            let endpointChanged = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard context.exists,
                      let end = Int(context.label.split(separator: " ").last ?? "") else { return false }
                return end > start + 1
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [endpointChanged], timeout: 5), .completed,
                "The ending must cover an interior measure")
            let end = try XCTUnwrap(Int(context.label.split(separator: " ").last ?? ""))
            tapControlEdge(app.buttons["End 1st"], at: 0.94)
            let addEndingSheet = app.navigationBars["Add Ending"]
            XCTAssertTrue(addEndingSheet.waitForExistence(timeout: 5))
            app.buttons["ending-editor-apply"].tap()
            waitForRemoval(addEndingSheet, message: "Applying creates the ending over the selected range")

            openTool("Repeats", in: app)
            tapFirstRow(at: 0.93, in: app)
            let outside = try selectedMeasure(in: app)
            XCTAssertGreaterThan(outside, end)
            XCTAssertFalse(editEnding.isEnabled, "An unrelated measure cannot edit this ending")
            XCTAssertFalse(removeEnding.isEnabled, "An unrelated measure cannot remove this ending")
            tapFirstRow(at: 0.47, in: app)
            let interior = try waitForDifferentSelectedMeasure(than: outside, in: app)
            XCTAssertGreaterThan(interior, start)
            XCTAssertLessThan(interior, end)
            XCTAssertTrue(editEnding.isEnabled, "A measure inside the bracket can edit the ending")
            XCTAssertTrue(removeEnding.isEnabled, "A measure inside the bracket can remove the ending")
            XCTAssertFalse(app.buttons["Remove Repeat"].isEnabled, "An ending alone does not enable repeat removal")

            tapControlEdge(editEnding, at: 0.94)
            let editEndingSheet = app.navigationBars["Edit Ending"]
            XCTAssertTrue(editEndingSheet.waitForExistence(timeout: 5))
            let label = app.textFields["ending-editor-label"]
            XCTAssertEqual(label.value as? String, "1.")
            app.buttons["Use ending label 2."].tap()
            app.buttons["ending-editor-apply"].tap()
            waitForRemoval(editEndingSheet, message: "The direct edit action saves changes to the existing ending")

            XCTAssertTrue(editEnding.isHittable, "Applying an edit keeps the Repeats tool active")
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Measure \(interior) selected", in: app)
            tapControlEdge(editEnding, at: 0.94)
            XCTAssertTrue(editEndingSheet.waitForExistence(timeout: 5))
            XCTAssertEqual(label.value as? String, "2.")
            app.buttons["ending-editor-cancel"].tap()
            waitForRemoval(editEndingSheet, message: "Cancel leaves the saved ending available")

            waitForContext("Measure \(interior) selected", in: app)
            tapControlEdge(removeEnding, at: 0.94)
            let deleteAlert = app.alerts.firstMatch
            XCTAssertTrue(deleteAlert.waitForExistence(timeout: 5))
            deleteAlert.buttons["Delete Ending"].tap()
            waitForRemoval(deleteAlert, message: "Confirming the direct action removes the targeted ending")
            XCTAssertFalse(editEnding.isEnabled)
            XCTAssertFalse(removeEnding.isEnabled)
            attach(app, name: "\(title) direct ending actions follow the selected measure at narrow width")
            exitChart(in: app)
        }
    }

    @MainActor
    func testRepeatInsertionPlacementInBothChartStyles() throws {
        try assertRepeatInsertionPlacement(narrow: false)
    }

    @MainActor
    func testRepeatInsertionPlacementInNarrowWindowsInBothChartStyles() throws {
        try assertRepeatInsertionPlacement(narrow: true)
    }

    @MainActor
    private func assertRepeatInsertionPlacement(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Repeats", in: app)
            tapFirstRow(at: 0.18, in: app)
            waitForContext("Measure 1 selected", in: app)
            tapControlEdge(app.buttons["Repeat This Measure"], at: 0.94)
            let removeRepeat = app.buttons["Remove Repeat"]
            XCTAssertTrue(removeRepeat.isEnabled, "The fixture now has a repeat around measure 1")

            app.buttons["Measures"].tap()
            waitForContext("Measure 1 selected", in: app)
            let addInside = app.buttons["Add Inside Repeat"]
            let addAfter = app.buttons["Add After Repeat"]
            let addMultiple = app.buttons["Add Multiple…"]
            for action in [addInside, addAfter, addMultiple] {
                XCTAssertTrue(action.exists && action.isHittable, "Repeat insertions are direct actions")
                XCTAssertGreaterThanOrEqual(action.frame.height, 44)
                XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(action.frame))
            }
            XCTAssertFalse(app.buttons["Add One After"].exists, "A repeat close gives a placement choice")
            attach(app, name: "\(title) repeat insertion controls at \(narrow ? "narrow" : "standard") width")

            tapControlEdge(addAfter, at: 0.94)
            waitForContext("Measure 2 selected", in: app)
            XCTAssertTrue(app.buttons["Add One After"].exists)
            XCTAssertFalse(addInside.exists, "The new measure is outside the repeat")
            openTool("Repeats", in: app)
            XCTAssertFalse(removeRepeat.isEnabled, "After Repeat leaves the old closing boundary in place")

            // Test the inside action on a second repeat using the current
            // selection. This avoids guessing the first bar's frame after reflow.
            tapControlEdge(app.buttons["Repeat This Measure"], at: 0.94)
            XCTAssertTrue(removeRepeat.isEnabled)
            app.buttons["Measures"].tap()
            XCTAssertTrue(addInside.waitForExistence(timeout: 5))
            tapControlEdge(addInside, at: 0.94)
            waitForContext("Measure 3 selected", in: app)
            XCTAssertTrue(addAfter.isHittable, "The new measure owns the closing repeat after an inside insert")
            openTool("Repeats", in: app)
            XCTAssertTrue(removeRepeat.isEnabled, "Inside Repeat moves the closing repeat to the inserted measure")

            app.buttons["Measures"].tap()
            tapControlEdge(addMultiple, at: 0.94)
            let stack = app.navigationBars["Measure Stack"]
            XCTAssertTrue(stack.waitForExistence(timeout: 5))
            let outside = app.segmentedControls.buttons["After Repeat"]
            let inside = app.segmentedControls.buttons["Inside Repeat"]
            XCTAssertTrue(outside.isSelected, "The stack defaults to adding after the repeat")
            inside.tap()
            XCTAssertTrue(inside.isSelected)
            app.buttons["2"].tap()
            stack.buttons["Add"].tap()
            waitForRemoval(stack, message: "Adding two inside measures dismisses Measure Stack")
            waitForContext("Measure 5 selected", in: app)
            XCTAssertTrue(addAfter.isHittable, "The last added measure owns the repeat's closing barline")
            exitChart(in: app)
        }
    }

    @MainActor
    func testLayoutActionsFollowExplicitMeasureSelectionInBothChartStyles() throws {
        try assertContextualLayoutActions(narrow: false)
    }

    @MainActor
    func testLayoutActionsFollowExplicitMeasureSelectionInNarrowWindowsInBothChartStyles() throws {
        try assertContextualLayoutActions(narrow: true)
    }

    @MainActor
    private func assertContextualLayoutActions(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            let joinRowAbove = app.buttons["measure-layout-action-joinRowAbove"]
            let evenMeasures = app.buttons["measure-layout-action-evenRowWidths"]
            let selectPurpose = app.staticTexts["editor-guidance-purpose"].label
            let unselectedCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            assertLayoutActionsVisible(narrow: narrow, canvas: unselectedCanvas, in: app)
            assertLayoutActionsDisabled(in: app)
            let fixedActionFrames = layoutActionFrames(in: app)
            XCTAssertTrue(app.buttons["editor-sidebar-repeat"].exists)
            XCTAssertFalse(app.buttons["editor-sidebar-repeat"].isEnabled,
                "The immediate repeat action stays visible while waiting for an actual measure selection")

            // Opening Measures must not promote Add bar after's authoring
            // fallback into an actual selection for row editing.
            app.buttons["Measures"].tap()
            waitForPurpose("Change measures and rows", in: app)
            assertLayoutActionsDisabled(in: app)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            XCTAssertTrue(app.buttons["Add bar after"].isHittable,
                "Insertion retains its existing authoring fallback")
            let unselectedMeasuresCanvas = try XCTUnwrap(documentViewport(in: app)).frame

            tapFirstRow(at: 0.47, in: app)
            let target = try selectedMeasure(in: app)
            XCTAssertGreaterThan(target, 1)
            let selectedCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            assertSameCanvasFrame(selectedCanvas, as: unselectedMeasuresCanvas)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            assertLayoutActionsVisible(narrow: narrow, canvas: selectedCanvas, in: app)
            app.buttons["Select"].tap()
            waitForPurpose(selectPurpose, in: app)
            waitForContext("Measure \(target) selected", in: app)
            assertSameCanvasFrame(try XCTUnwrap(documentViewport(in: app)).frame, as: unselectedCanvas)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            assertLayoutActionsVisible(narrow: narrow,
                canvas: try XCTUnwrap(documentViewport(in: app)).frame, in: app)
            assertQuickActionsTitleCentered(app.staticTexts["editor-quick-actions-title"], in: app)
            XCTAssertEqual(evenMeasures.label, "Even System Measures")
            XCTAssertTrue(evenMeasures.isEnabled && evenMeasures.isHittable)
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == %@", "Even Row")).firstMatch.exists)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Join Row Above")).count, 1)
            XCTAssertFalse(joinRowAbove.isEnabled, "There is no destination above the first system")

            chooseLayoutAction("startNewRow", in: app)
            waitForPurpose(selectPurpose, in: app)
            waitForContext("Measure \(target) selected", in: app)
            XCTAssertTrue(joinRowAbove.isEnabled, "The selected measure now starts a system with one above it")
            chooseLayoutAction("joinRowAbove", in: app)
            waitForPurpose(selectPurpose, in: app)
            waitForContext("Measure \(target) selected", in: app)
            XCTAssertFalse(joinRowAbove.isEnabled, "The selected measure is back in the first system")

            openTool("Repeats", in: app)
            waitForPurpose("Repeat measures or add an ending", in: app)
            waitForContext("Measure \(target) selected", in: app)
            assertLayoutActionsDisabled(in: app)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            XCTAssertTrue(app.buttons["editor-sidebar-repeat"].isHittable)
            XCTAssertTrue(topRepeatAction("Start Repeat", in: app).isHittable)

            let inkTools = [
                (button: "Write & Render", purpose: "Turn handwriting into chart notation"),
                (button: "Free Ink", purpose: "Write notes and reminders on the page")
            ]
            for tool in inkTools {
                app.buttons[tool.button].firstMatch.tap()
                waitForPurpose(tool.purpose, in: app)
                let canvas = try XCTUnwrap(documentViewport(in: app)).frame
                assertLayoutActionsDisabled(in: app)
                assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
                XCTAssertEqual(canvas.minX, unselectedCanvas.minX, accuracy: 2)
                XCTAssertEqual(canvas.width, unselectedCanvas.width, accuracy: 2)
                XCTAssertTrue(app.buttons["editor-sidebar-text"].isHittable,
                    "Disabled row actions leave the tool shortcuts reachable")
            }

            app.buttons["Measures"].tap()
            waitForPurpose("Change measures and rows", in: app)
            XCTAssertTrue(app.buttons["Add bar after"].isHittable)
            tapFirstRow(at: 0.47, in: app)
            XCTAssertTrue(evenMeasures.isEnabled && evenMeasures.isHittable)

            // A normally placed Segno is a rendered object, not a measure
            // selection. Returning to Measures must clear its stale anchor.
            openTool("Form Markers", in: app)
            tapFirstRow(at: 0.47, in: app)
            let segno = app.buttons["form-marker-option-segno"]
            XCTAssertTrue(segno.waitForExistence(timeout: 5))
            tapControlEdge(segno, at: 0.94)
            waitForPurpose(selectPurpose, in: app)
            let selectedMarker = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Marker")).firstMatch
            XCTAssertTrue(selectedMarker.exists,
                "The ordinary form-marker action exposes its selected-object accessibility label")
            XCTAssertTrue(app.buttons["Larger"].isHittable && app.buttons["Smaller"].isHittable,
                "The selected marker exposes its actual editing controls")
            assertLayoutActionsDisabled(in: app)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            XCTAssertTrue(app.buttons["editor-sidebar-time-signature"].isHittable)
            app.buttons["Measures"].tap()
            waitForPurpose("Change measures and rows", in: app)
            assertLayoutActionsDisabled(in: app)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            XCTAssertTrue(app.buttons["Add bar after"].isHittable)
            let afterObjectCanvas = try XCTUnwrap(documentViewport(in: app)).frame
            tapFirstRow(at: 0.47, in: app)
            _ = try selectedMeasure(in: app)
            assertLayoutActionsVisible(narrow: narrow,
                canvas: try XCTUnwrap(documentViewport(in: app)).frame, in: app)
            assertSameCanvasFrame(try XCTUnwrap(documentViewport(in: app)).frame, as: afterObjectCanvas)
            assertSameToolbarSlots(layoutActionFrames(in: app), as: fixedActionFrames)
            attach(app, name: "\(title) fixed Layout actions at \(narrow ? "360 points" : "standard width")")
            exitChart(in: app)
        }
    }

    @MainActor
    func testDirectMeasureActionsRetargetInBothChartStyles() throws {
        try assertDirectMeasureActions(narrow: false)
    }

    @MainActor
    func testDirectMeasureActionsStayReachableInNarrowWindowsInBothChartStyles() throws {
        try assertDirectMeasureActions(narrow: true)
    }

    @MainActor
    private func assertDirectMeasureActions(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            tapFirstRow(at: 0.47, in: app)
            let target = try selectedMeasure(in: app)
            XCTAssertGreaterThan(target, 1, "Use an ordinary measure away from the opening barline")
            XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Measures")).count, 1,
                "The toolbar is the only entry to Measures even after selecting a measure")
            let startNewRow = app.buttons["measure-layout-action-startNewRow"]
            XCTAssertTrue(startNewRow.exists && startNewRow.isEnabled, "Select uses the same Layout controls")
            XCTAssertEqual(app.buttons["measure-layout-action-evenRowWidths"].label, "Even System Measures")
            let selectViewport = try XCTUnwrap(documentViewport(in: app)).frame

            app.buttons["Measures"].tap()
            waitForPurpose("Change measures and rows", in: app)
            waitForContext("Measure \(target) selected", in: app)
            let viewport = try XCTUnwrap(documentViewport(in: app))
            let readyViewport = viewport.frame
            if narrow {
                XCTAssertLessThan(readyViewport.width, 360, "Use the compact tool layout")
                XCTAssertEqual(readyViewport.width, selectViewport.width, accuracy: 2,
                    "The inline actions preserve the available chart width")
            } else {
                XCTAssertGreaterThan(readyViewport.width, 600, "Use the regular tool layout")
            }
            let controls = ["Add One After", "Add Multiple After…", "Add at Beginning", "Add Double Barline",
                            "Delete Measure…", "Delete Range…", "Done"]
            for control in controls {
                let button = app.buttons[control]
                XCTAssertTrue(button.exists && button.isHittable, "\(control) is a direct action")
                XCTAssertGreaterThanOrEqual(button.frame.height, 44, control)
                XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(button.frame), control)
            }
            XCTAssertFalse(app.buttons["Add"].exists)
            XCTAssertFalse(app.buttons["Delete"].exists)
            XCTAssertFalse(app.buttons["measure-layout-open"].exists)
            XCTAssertFalse(app.navigationBars["Measure Layout"].exists)
            assertLayoutActionsVisible(narrow: narrow, canvas: readyViewport, in: app)
            if narrow {
                XCTAssertGreaterThanOrEqual(startNewRow.frame.minY, app.buttons["Add One After"].frame.maxY - 1)
            }
            XCTAssertTrue(startNewRow.isEnabled, "An interior measure can start a row")
            XCTAssertFalse(app.buttons["measure-layout-action-joinRowAbove"].isEnabled,
                "The first row has no destination above it")
            attach(app, name: "\(title) Measures controls at \(narrow ? "360 points" : "standard width")")

            let deleteMeasure = app.buttons["Delete Measure…"]
            let deleteRange = app.buttons["Delete Range…"]
            let deleteMeasureFrame = deleteMeasure.frame
            let deleteRangeFrame = deleteRange.frame
            tapControlEdge(deleteRange, at: 0.94)
            waitForContext("Delete range: measures \(target)–\(target)", in: app)
            let deleteTo = app.buttons["Delete To"]
            let cancelRange = app.buttons["Cancel"]
            XCTAssertFalse(startNewRow.isEnabled, "Row actions wait while a delete range is being selected")
            XCTAssertTrue(deleteTo.isHittable)
            XCTAssertTrue(cancelRange.isHittable)
            XCTAssertEqual(deleteTo.frame.midX, deleteRangeFrame.midX, accuracy: 2)
            XCTAssertEqual(deleteTo.frame.midY, deleteRangeFrame.midY, accuracy: 2)
            XCTAssertEqual(cancelRange.frame.midX, deleteMeasureFrame.midX, accuracy: 2)
            XCTAssertEqual(cancelRange.frame.midY, deleteMeasureFrame.midY, accuracy: 2)
            XCTAssertEqual(viewport.frame.minY, readyViewport.minY, accuracy: 2)
            tapFirstRow(at: 0.18, in: app)
            waitForContext("Delete range: measures 1–\(target)", in: app)
            XCTAssertEqual(deleteTo.frame.midX, deleteRangeFrame.midX, accuracy: 2)
            XCTAssertEqual(cancelRange.frame.midX, deleteMeasureFrame.midX, accuracy: 2)
            XCTAssertEqual(viewport.frame.minY, readyViewport.minY, accuracy: 2)
            cancelRange.tap()
            waitForContext("Measure 1 selected", in: app)
            XCTAssertFalse(deleteTo.exists)
            XCTAssertFalse(startNewRow.isEnabled, "Retargeting to the first measure disables Start New Row")
            XCTAssertEqual(viewport.frame.minX, readyViewport.minX, accuracy: 2)
            XCTAssertEqual(viewport.frame.width, readyViewport.width, accuracy: 2)

            // A repeat on this specific measure proves which measure survives
            // cancellation and which measure is removed on confirmation.
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Measure \(target) selected", in: app)
            openTool("Repeats", in: app)
            assertLayoutActionsDisabled(in: app)
            tapControlEdge(app.buttons["Repeat This Measure"], at: 0.94)
            XCTAssertTrue(app.buttons["Remove Repeat"].isEnabled)
            app.buttons["Measures"].tap()
            waitForContext("Measure \(target) selected", in: app)

            let confirmation = app.alerts["Delete Measure?"]
            tapControlEdge(deleteMeasure, at: 0.94)
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            XCTAssertTrue(confirmation.staticTexts.containing(NSPredicate(
                format: "label CONTAINS[c] %@", "measure \(target)"
            )).firstMatch.exists, "The confirmation identifies the exact selected measure")
            confirmation.buttons["Cancel"].tap()
            waitForRemoval(confirmation, message: "Cancel leaves the targeted measure intact")
            waitForContext("Measure \(target) selected", in: app)
            openTool("Repeats", in: app)
            XCTAssertTrue(app.buttons["Remove Repeat"].isEnabled, "Cancel preserves the selected measure's repeat")
            app.buttons["Measures"].tap()
            waitForContext("Measure \(target) selected", in: app)

            tapControlEdge(deleteMeasure, at: 0.94)
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Delete Measure"].tap()
            waitForRemoval(confirmation, message: "Confirming deletes the targeted measure")
            openTool("Repeats", in: app)
            XCTAssertFalse(app.buttons["Remove Repeat"].isEnabled, "The neighboring measure has no repeat")
            tapFirstRow(at: 0.47, in: app)
            XCTAssertFalse(app.buttons["Remove Repeat"].isEnabled, "The deleted measure's repeat is gone")
            attach(app, name: "\(title) direct Measures at \(narrow ? "360 points" : "standard width")")
            exitChart(in: app)
        }
    }

    @MainActor
    func testMeasuresRangeCancelAndTimeSignatureRetargetingInBothChartStyles() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["Measures"].tap()
            let initial = try selectedMeasure(in: app)
            tapFirstRow(at: 0.47, in: app)
            let later = try waitForDifferentSelectedMeasure(than: initial, in: app)
            tapFirstRow(at: 0.18, in: app)
            let first = try waitForDifferentSelectedMeasure(than: later, in: app)

            let range = app.buttons["Delete Range…"]
            XCTAssertTrue(range.waitForExistence(timeout: 5))
            range.tap()
            waitForContext("Delete range: measures \(first)–\(first)", in: app)
            tapFirstRow(at: 0.47, in: app)
            waitForContext("Delete range: measures \(min(first, later))–\(max(first, later))", in: app)
            XCTAssertTrue(app.buttons["Delete To"].isHittable)
            app.buttons["Cancel"].tap()
            waitForContext("Measure \(later) selected", in: app)
            XCTAssertFalse(app.buttons["Delete To"].exists)

            openTool("Time Signature", in: app)
            waitForPurpose("Change the meter from a measure", in: app)
            let threeFour = app.buttons["editor-time-signature-3-4"]
            XCTAssertTrue(threeFour.waitForExistence(timeout: 5), "Meter choices open above the chart")
            retargetFirstRowMeasure(first, at: 0.18, in: app)
            XCTAssertTrue(threeFour.isHittable)
            XCTAssertFalse(app.navigationBars["Apply 3/4"].exists, "Changing the target leaves scope unopened")

            retargetFirstRowMeasure(later, at: 0.47, in: app)
            tapControlEdge(threeFour, at: 0.94)
            let scope = app.navigationBars["Apply 3/4"]
            XCTAssertTrue(scope.waitForExistence(timeout: 5))
            scope.buttons["Cancel"].tap()
            waitForRemoval(scope, message: "Cancel closes the scope sheet and releases canvas input")

            retargetFirstRowMeasure(first, at: 0.18, in: app)
            XCTAssertTrue(threeFour.isHittable, "The canvas remains usable after dismissing scope")
            attach(app, name: "\(title) Measures range and meter scope cancel without locking selection")
            exitChart(in: app)
        }
    }

    @MainActor
    func testCustomTimeSignatureAppliesToTheSelectedMeasureInBothChartStyles() throws {
        let app = try fixtureApplication(narrow: true)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Time Signature", in: app)
            waitForPurpose("Change the meter from a measure", in: app)
            tapFirstRow(at: 0.47, in: app)
            let measure = try selectedMeasure(in: app)
            XCTAssertGreaterThan(measure, 1, "Apply a meter change within the chart")

            let custom = app.buttons["editor-time-signature-custom"]
            XCTAssertTrue(custom.waitForExistence(timeout: 5))
            tapControlEdge(custom, at: 0.94)
            let customBar = app.navigationBars["Custom Time Signature"]
            XCTAssertTrue(customBar.waitForExistence(timeout: 5))
            let increase = app.buttons["editor-custom-meter-increase"]
            let eight = app.buttons["editor-custom-meter-denominator-8"]
            XCTAssertTrue(increase.isHittable)
            for _ in 0..<7 { increase.tap() }
            eight.tap()
            XCTAssertTrue(eight.isSelected)
            app.buttons["editor-custom-meter-continue"].tap()

            let scope = app.navigationBars["Apply 11/8"]
            XCTAssertTrue(scope.waitForExistence(timeout: 5))
            waitForRemoval(customBar, message: "The custom editor advances to the apply scope")
            app.buttons["To end of piece"].tap()
            waitForRemoval(scope, message: "Applying a custom meter returns to the chart")
            waitForContext("Measure \(measure) selected", in: app)
            XCTAssertTrue(custom.isHittable, "The sidebar tool remains active after applying the meter")
            tapControlEdge(custom, at: 0.94)
            XCTAssertTrue(customBar.waitForExistence(timeout: 5))
            XCTAssertTrue(eight.isSelected, "The selected measure supplies its saved custom denominator")
            app.buttons["editor-custom-meter-continue"].tap()
            XCTAssertTrue(scope.waitForExistence(timeout: 5), "The selected measure supplies its saved 11/8")
            scope.buttons["Cancel"].tap()
            waitForRemoval(scope, message: "Cancel leaves the applied meter saved")
            attach(app, name: "\(title) custom time signature applies from the visible selected measure")
            exitChart(in: app)
        }
    }

    @MainActor
    func testInlineFormMarkerPlacementInBothChartStyles() throws {
        let app = try fixtureApplication(narrow: true)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Form Markers", in: app)
            waitForPurpose("Place a form marker", in: app)
            tapFirstRow(at: 0.18, in: app)
            let first = try selectedMeasure(in: app)
            let segno = app.buttons["form-marker-option-segno"]
            XCTAssertTrue(segno.waitForExistence(timeout: 5))
            XCTAssertTrue(segno.isHittable, "The Segno choice is a direct top action at narrow width")
            XCTAssertGreaterThanOrEqual(segno.frame.height + 0.5, 44)
            XCTAssertFalse(app.navigationBars["Form Markers"].exists)
            app.buttons["Done"].tap()
            waitForPurpose("Edit items on the chart", in: app)
            waitForRemoval(segno, message: "Done dismisses the form options without adding a marker")
            XCTAssertFalse(app.staticTexts["Marker"].exists)

            openTool("Form Markers", in: app)
            tapFirstRow(at: 0.47, in: app)
            let later = try waitForDifferentSelectedMeasure(than: first, in: app)
            XCTAssertGreaterThan(later, first, "The marker uses the latest chart destination")
            tapControlEdge(segno, at: 0.94)
            waitForRemoval(segno, message: "The direct choice applies and returns to Select")
            waitForPurpose("Edit items on the chart", in: app)
            waitForContext("Measure \(later) selected", in: app)
            XCTAssertTrue(app.staticTexts["Marker"].exists, "The added marker is selected for editing")
            for action in ["Larger", "Smaller", "Delete"] {
                XCTAssertTrue(app.buttons[action].isHittable, action)
            }
            attach(app, name: "\(title) direct Segno placement at the selected measure")
            exitChart(in: app)
        }
    }

    @MainActor
    func testTextRetargetsAfterGuideAndCuePanelDismissalInBothChartStyles() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            openTool("Text", in: app)
            let guide = app.buttons["editor-tool-guide-button"]
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
            XCTAssertTrue(guide.isHittable)
            guide.tap()
            let done = app.buttons["editor-tool-guide-done"]
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            done.tap()
            waitForRemoval(done, message: "Done closes the local tool guide")

            // Text starts without an implicit measure. Choose one on the
            // page before checking that a later tap retargets the tool.
            tapFirstRow(at: 0.18, in: app)
            let initial = try selectedMeasure(in: app)
            tapFirstRow(at: 0.47, in: app)
            let later = try waitForDifferentSelectedMeasure(than: initial, in: app)
            XCTAssertTrue(app.buttons["Above"].isHittable)
            tapControlEdge(app.buttons["Above"], at: 0.07)
            let cancel = app.buttons["Cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 5))
            let entry = app.textViews["editor-cue-text-entry"]
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            XCTAssertFalse(entry.hasFocus, "Opening Text leaves the cue field idle")
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            let entryFrame = entry.frame
            let scribble = app.buttons["Scribble"]
            XCTAssertTrue(scribble.waitForExistence(timeout: 5))
            XCTAssertTrue(scribble.isHittable)
            scribble.tap()
            XCTAssertFalse(entry.hasFocus, "Preparing for Scribble must leave the field idle")
            XCTAssertFalse(app.keyboards.firstMatch.exists)
            XCTAssertEqual(entry.frame, entryFrame)
            let keyboard = app.buttons["Keyboard"]
            XCTAssertTrue(keyboard.isHittable)
            keyboard.tap()
            entry.typeText("Discard this cue")
            XCTAssertEqual(entry.value as? String, "Discard this cue")
            XCTAssertEqual(entry.frame.minX, entryFrame.minX, accuracy: 1)
            XCTAssertEqual(entry.frame.minY, entryFrame.minY, accuracy: 1)
            cancel.tap()
            waitForRemoval(cancel, message: "Cancel closes the inline cue panel")
            waitForContext("Measure \(later) selected", in: app)

            tapFirstRow(at: 0.18, in: app)
            let first = try waitForDifferentSelectedMeasure(than: later, in: app)
            XCTAssertTrue(app.buttons["Above"].isHittable)
            XCTAssertTrue(app.buttons["Below"].isHittable)
            waitForContext("Measure \(first) selected", in: app)
            tapControlEdge(app.buttons["Below"], at: 0.93)
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            let add = app.buttons["editor-cue-text-commit"]
            XCTAssertTrue(add.exists)
            let emptyDraft = entry.value as? String ?? ""
            XCTAssertTrue(emptyDraft.isEmpty || emptyDraft == "Cue", "A canceled cue leaves the next draft empty")
            entry.tap()
            entry.typeText("Intro")
            XCTAssertTrue(add.isEnabled)
            add.tap()
            waitForRemoval(entry, message: "Add closes the cue panel")

            app.buttons["Edit"].tap()
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            XCTAssertEqual(entry.value as? String, "Intro", "Edit reopens the cue saved through Add")
            cancel.tap()
            waitForRemoval(entry, message: "Cancel closes the saved cue editor")
            attach(app, name: "\(title) Text accepts first input and retargets after cancel")
            exitChart(in: app)
        }
    }

    @MainActor
    func testRowMovesFitBothChartStyles() throws {
        try assertRowMovesFit(narrow: false)
    }

    @MainActor
    func testRowMovesFitNarrowWindowsInBothChartStyles() throws {
        try assertRowMovesFit(narrow: true)
    }

    @MainActor
    private func assertRowMovesFit(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["Measures"].tap()
            // The two layouts use different first-row widths and leading
            // signatures. Confirm the selection via the displayed context.
            for x: CGFloat in [0.30, 0.38, 0.21] {
                tapFirstRow(at: x, in: app)
                if try selectedMeasure(in: app) == 2 { break }
            }
            XCTAssertEqual(try selectedMeasure(in: app), 2, title)
            chooseLayoutAction("startNewRow", in: app)
            waitForContext("Measure 2 selected", in: app)

            // Move measure 2 into the singleton row above, then select it
            // from its new location and move it back using the other action.
            chooseLayoutAction("joinRowAbove", in: app)
            tapFirstRow(at: 0.76, in: app)
            waitForContext("Measure 2 selected", in: app)
            chooseLayoutAction("moveToRowBelow", in: app)
            tapFirstRow(at: 0.76, in: app)
            waitForContext("Measure 1 selected", in: app)
            attach(app, name: "\(title) row fits after moving measures in both directions at \(narrow ? "narrow" : "standard") width")
            exitChart(in: app)
        }
    }

    @MainActor
    func testAddingToFullRhythmRowKeepsNinthMeasureOnFirstRow() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        openFixture(fixtureTitles[1], in: app)
        app.buttons["Measures"].tap()
        tapFirstRow(at: 0.18, in: app)
        waitForContext("Measure 1 selected", in: app)

        // Grow the first row with the direct tool. The final canvas tap
        // checks placement instead of relying on automatic selection.
        let insert = app.buttons["Add One After"]
        XCTAssertTrue(insert.waitForExistence(timeout: 5))
        for measure in 2...9 {
            tapControlEdge(insert, at: 0.94)
            waitForContext("Measure \(measure) selected", in: app)
        }
        tapFirstRow(at: 0.18, in: app)
        waitForContext("Measure 1 selected", in: app)
        tapFirstRow(at: 0.93, in: app)
        XCTAssertGreaterThanOrEqual(try waitForDifferentSelectedMeasure(than: 1, in: app), 9)
        attach(app, name: "Rhythm Section Sheet keeps at least nine measures in the first row")
    }

    @MainActor
    private func assertLayoutActionsVisible(narrow: Bool, canvas: CGRect, in app: XCUIApplication) {
        for id in layoutActionIDs {
            let action = app.buttons["measure-layout-action-\(id)"]
            XCTAssertTrue(action.exists, "\(id) remains visible")
            if action.isEnabled { XCTAssertTrue(action.isHittable, id) }
            XCTAssertGreaterThanOrEqual(action.frame.height, 44, id)
            XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(action.frame), id)
            if narrow {
                XCTAssertLessThanOrEqual(action.frame.maxY, canvas.minY + 1, id)
            } else {
                XCTAssertLessThanOrEqual(action.frame.maxX, canvas.minX + 1, id)
            }
        }
    }

    @MainActor
    private func assertLayoutActionsDisabled(in app: XCUIApplication) {
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.layoutActionIDs.allSatisfy {
                let button = app.buttons["measure-layout-action-\($0)"]
                return button.exists && !button.isEnabled
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 5), .completed,
            "All row actions stay visible and disabled without an eligible explicit measure selection")
        for id in layoutActionIDs {
            let action = app.buttons["measure-layout-action-\(id)"]
            XCTAssertTrue(action.exists, "\(id) remains an accessible, visible control")
            XCTAssertFalse(action.isEnabled, "\(id) cannot act without an eligible explicit measure selection")
            XCTAssertGreaterThanOrEqual(action.frame.height, 44, id)
            XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(action.frame), id)
        }
    }

    /// Keep each action in its fixed slot relative to the Quick Actions
    /// heading, independently of mode-specific controls above the whole rail.
    @MainActor
    private func layoutActionFrames(in app: XCUIApplication) -> [CGRect] {
        let title = app.staticTexts["editor-quick-actions-title"]
        XCTAssertTrue(title.exists)
        let origin = title.frame.origin
        return layoutActionIDs.map { id in
            let action = app.buttons["measure-layout-action-\(id)"]
            XCTAssertTrue(action.exists, id)
            XCTAssertFalse(action.frame.isEmpty, id)
            return action.frame.offsetBy(dx: -origin.x, dy: -origin.y)
        }
    }

    private func assertSameCanvasFrame(_ actual: CGRect, as expected: CGRect,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 2, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 2,
            "Changing row-action availability must not shift the paper vertically", file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 2, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 2, file: file, line: line)
    }

    @MainActor
    private func chooseLayoutAction(_ id: String, in app: XCUIApplication) {
        let action = app.buttons["measure-layout-action-\(id)"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertTrue(action.isEnabled, "Layout must accept \(id) for this selection")
        tapControlEdge(action, at: 0.94)
        XCTAssertTrue(action.exists, "Editing layout keeps the Layout actions available")
        XCTAssertFalse(app.navigationBars["Measure Layout"].exists)
    }

    @MainActor
    func testSelectGuideShowsSeparateChordAndBarlineActionsInBothStyles() throws {
        let app = try fixtureApplication()
        app.launch()
        defer { app.terminate() }
        for title in fixtureTitles {
            openFixture(title, in: app)
            app.buttons["editor-tool-guide-button"].tap()
            let done = app.buttons["editor-tool-guide-done"]
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            for action in ["tap the red X to delete it", "Make Single", "To merge two measures"] {
                let bullet = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", action)).firstMatch
                XCTAssertTrue(bullet.waitForExistence(timeout: 5), action)
                XCTAssertTrue(bullet.isHittable, action)
                XCTAssertFalse(bullet.label.localizedCaseInsensitiveContains("even when the X overlaps"))
                XCTAssertFalse(bullet.label.localizedCaseInsensitiveContains("both measures stay separate"))
            }
            attach(app, name: "\(title) Select guide actions")
            done.tap()
            waitForRemoval(done, message: "Close the Select guide")
            exitChart(in: app)
        }
    }

    /// Actual-app reachability, not the isolated 400-by-600 hosted fixture.
    /// Dynamic Type must visibly grow and activate the accessibility-only
    /// bounded controls scroller; an ignored launch preference fails this case.
    @MainActor
    func testSelectGuideRemainsReachableAtMaximumTextInNarrowBothStyles() throws {
        let expectedPurpose = "Edit items on the chart"
        let expectedStep = "Use Apple Pencil to select, move, or delete items on the chart. Scroll with a finger."
        var standardHeights: [String: (purpose: CGFloat, step: CGFloat)] = [:]

        func isFullyVisible(_ element: XCUIElement, inside bounds: CGRect) -> Bool {
            element.exists && element.isHittable && !element.frame.isEmpty
                && bounds.insetBy(dx: -1, dy: -1).contains(element.frame)
        }

        func dragTools(_ controls: XCUIElement, upwards: Bool) {
            let start = controls.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: upwards ? 0.78 : 0.28))
            let end = controls.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: upwards ? 0.28 : 0.78))
            start.press(forDuration: 0.05, thenDragTo: end)
        }

        func reveal(_ element: XCUIElement, controls: XCUIElement, preferTop: Bool,
            app: XCUIApplication, canvas: XCUIElement, baseline: CGRect) {
            for _ in 0..<8 {
                if isFullyVisible(element, inside: controls.frame) { return }
                let frame = element.exists ? element.frame : .zero
                if !frame.isEmpty {
                    if frame.minY < controls.frame.minY { dragTools(controls, upwards: false) }
                    else if frame.maxY > controls.frame.maxY { dragTools(controls, upwards: true) }
                    else { break }
                } else if preferTop { dragTools(controls, upwards: false) }
                else { dragTools(controls, upwards: true) }
                assertSameCanvasFrame(canvas.frame, as: baseline)
            }
            XCTAssertTrue(isFullyVisible(element, inside: controls.frame),
                "A real bounded tools scroll must reveal the complete control: \(element.identifier)")
        }

        for (category, isMaximum) in [("UICTContentSizeCategoryL", false),
                                      ("UICTContentSizeCategoryAccessibilityXXXL", true)] {
            let app = try fixtureApplication(narrow: true)
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", category]
            app.launch()
            defer { app.terminate() }
            for title in fixtureTitles {
                openFixture(title, in: app)
                let canvas = try XCTUnwrap(documentViewport(in: app))
                XCTAssertLessThanOrEqual(canvas.frame.width, 361,
                    "Exercise the actual 360-point editor, not a small hosted helper")
                // A real explicit measure selection keeps Select's ordinary
                // drag instructions instead of its missing-selection hint.
                tapFirstRow(at: 0.18, in: app)
                let selected = try selectedMeasure(in: app)
                let contextBefore = app.staticTexts["editor-guidance-context"].label
                XCTAssertGreaterThan(selected, 0)
                let baselineCanvas = canvas.frame
                let purpose = app.staticTexts["editor-guidance-purpose"]
                let step = app.staticTexts["editor-guidance-step-1"]
                let guide = app.buttons["editor-tool-guide-button"]
                let controls = app.scrollViews["editor-compact-controls-scroll"].firstMatch

                if isMaximum {
                    XCTAssertTrue(controls.waitForExistence(timeout: 5),
                        "The accessibility-only compact controls must prove the app received accessibility text sizing")
                    XCTAssertTrue(controls.isHittable)
                    XCTAssertLessThanOrEqual(controls.frame.width, 361)
                    XCTAssertLessThanOrEqual(controls.frame.maxY, baselineCanvas.minY + 1)
                    reveal(purpose, controls: controls, preferTop: true,
                        app: app, canvas: canvas, baseline: baselineCanvas)
                } else {
                    XCTAssertFalse(controls.exists,
                        "The standard-size baseline must not already be in accessibility compact layout")
                    XCTAssertTrue(purpose.waitForExistence(timeout: 5))
                    XCTAssertTrue(isFullyVisible(purpose, inside: app.windows.firstMatch.frame))
                }
                XCTAssertEqual(purpose.label, expectedPurpose)
                let purposeHeight = purpose.frame.height
                let instruction = app.descendants(matching: .any)
                    .matching(identifier: "editor-active-tool-instruction").firstMatch
                let stepsViewport = instruction.scrollViews.firstMatch
                if isMaximum {
                    XCTAssertTrue(stepsViewport.waitForExistence(timeout: 5),
                        "Select's real reserved instructions use their own native text scroller")
                    reveal(stepsViewport, controls: controls, preferTop: false,
                        app: app, canvas: canvas, baseline: baselineCanvas)
                    XCTAssertTrue(step.exists)
                    XCTAssertFalse(step.frame.intersection(stepsViewport.frame).isEmpty,
                        "The first instruction starts inside its actual clipped text viewport")
                    XCTAssertGreaterThanOrEqual(step.frame.minY, stepsViewport.frame.minY - 1,
                        "Start reading the first instruction at its top")
                } else {
                    XCTAssertTrue(step.waitForExistence(timeout: 5))
                    XCTAssertTrue(isFullyVisible(step, inside: app.windows.firstMatch.frame))
                }
                XCTAssertEqual(step.label, expectedStep)
                let stepHeight = step.frame.height
                if isMaximum {
                    let standard = try XCTUnwrap(standardHeights[title])
                    XCTAssertGreaterThan(purposeHeight, standard.purpose + 1,
                        "The actual purpose label must grow; setting an unused launch argument is not AX5 evidence")
                    XCTAssertGreaterThan(stepHeight, standard.step + 1,
                        "The actual wrapped first instruction must grow at maximum text")
                    // A long instruction intentionally scrolls within this
                    // scaled viewport. Read through it with small native drags;
                    // do not demand that a multi-line label fit all at once.
                    for _ in 0..<8 {
                        if step.frame.maxY <= stepsViewport.frame.maxY + 1 { break }
                        let start = stepsViewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                        let end = stepsViewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
                        start.press(forDuration: 0.05, thenDragTo: end)
                        assertSameCanvasFrame(canvas.frame, as: baselineCanvas)
                    }
                    XCTAssertLessThanOrEqual(step.frame.maxY, stepsViewport.frame.maxY + 1,
                        "The final line of the first instruction is reachable in its real text scroller")
                    XCTAssertGreaterThan(step.frame.maxY, stepsViewport.frame.minY,
                        "The final line remains visible rather than being scrolled past")
                    reveal(guide, controls: controls, preferTop: true,
                        app: app, canvas: canvas, baseline: baselineCanvas)
                } else {
                    standardHeights[title] = (purposeHeight, stepHeight)
                    XCTAssertTrue(guide.waitForExistence(timeout: 5))
                    XCTAssertTrue(isFullyVisible(guide, inside: app.windows.firstMatch.frame))
                }
                XCTAssertEqual(guide.label, "Select guide")
                XCTAssertTrue(guide.isEnabled)
                XCTAssertGreaterThanOrEqual(guide.frame.width, 44)
                XCTAssertGreaterThanOrEqual(guide.frame.height, 44)
                assertSameCanvasFrame(canvas.frame, as: baselineCanvas)
                attach(app, name: "\(title) Select Guide \(isMaximum ? "maximum accessibility text" : "standard text")")
                if isMaximum {
                    guide.tap()
                    let sheet = app.navigationBars["Select guide"]
                    XCTAssertTrue(sheet.waitForExistence(timeout: 5))
                    let done = app.buttons["editor-tool-guide-done"]
                    XCTAssertTrue(done.waitForExistence(timeout: 5))
                    XCTAssertEqual(done.label, "Done")
                    XCTAssertTrue(done.isEnabled && done.isHittable)
                    XCTAssertGreaterThanOrEqual(done.frame.width, 44)
                    XCTAssertGreaterThanOrEqual(done.frame.height, 44)
                    // Use the cached viewport; the helper intentionally refuses
                    // to discover a canvas that a real modal is covering.
                    assertSameCanvasFrame(canvas.frame, as: baselineCanvas)
                    attach(app, name: "\(title) maximum-text Select guide open")
                    done.tap()
                    waitForRemoval(done, message: "Done closes the maximum-text Select guide")
                    waitForContext(contextBefore, in: app)
                    assertSameCanvasFrame(canvas.frame, as: baselineCanvas)
                    XCTAssertEqual(purpose.label, expectedPurpose)
                    XCTAssertEqual(step.label, expectedStep)
                    reveal(guide, controls: controls, preferTop: true,
                        app: app, canvas: canvas, baseline: baselineCanvas)
                    XCTAssertTrue(guide.isHittable)
                }
                exitChart(in: app)
            }
            app.terminate()
        }
    }

    @MainActor
    private func fixtureApplication(narrow: Bool = false, proPens: Bool = false) throws -> XCUIApplication {
        #if targetEnvironment(simulator)
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-iChartEditorUIPreview", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-iChartChartPreviewMode", "collapsed", "-iChartChartsWorkspaceMode", "charts",
            "-iChartHasSeenAccountLanding", "NO", "-iChartHasSeenGuidedTourOffer", "YES"
        ]
        if proPens { app.launchArguments.append("-iChartEditorUIPro") }
        if narrow { app.launchArguments.append("-iChartEditorUINarrow") }
        return app
        #else
        throw XCTSkip("Tool selection regression uses disposable Simulator fixtures only.")
        #endif
    }

    @MainActor
    private func openFixture(_ title: String, in app: XCUIApplication) {
        let chart = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20))
        chart.tap()
        XCTAssertTrue(app.buttons["Repeats"].waitForExistence(timeout: 15))
    }

    @MainActor
    private func exitChart(in app: XCUIApplication) {
        app.buttons["Exit Chart"].tap()
        XCTAssertTrue(app.buttons["Select charts"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func openTool(_ title: String, in app: XCUIApplication) {
        let id: String
        switch title {
        case "Repeats": id = "Repeats"
        case "Time Signature": id = "editor-sidebar-time-signature"
        case "Text": id = "editor-sidebar-text"
        case "Form Markers": id = "editor-sidebar-form-markers"
        default:
            XCTFail("Unrecognized editor test destination: \(title)")
            return
        }
        let entry = app.buttons[id]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        tapControlEdge(entry, at: 0.94)
    }

    @MainActor
    private func topRepeatAction(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", title,
            "editor-sidebar-repeat")).firstMatch
    }

    @MainActor
    private func waitForPurpose(_ expected: String, in app: XCUIApplication) {
        let purpose = app.staticTexts["editor-guidance-purpose"]
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            purpose.exists && purpose.label == expected
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 5), .completed,
            "The actual tool destination must be active: \(expected)")
    }

    @MainActor
    private func tapControlEdge(_ button: XCUIElement, at horizontalFraction: CGFloat) {
        XCTAssertTrue(button.isHittable)
        button.coordinate(withNormalizedOffset: CGVector(dx: horizontalFraction, dy: 0.5)).tap()
    }

    @MainActor
    private func dismissOpenMenu(in app: XCUIApplication) {
        let settingsClose = app.buttons["chart-settings-close"]
        if settingsClose.exists {
            tapControlEdge(settingsClose, at: 0.94)
            return
        }
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.86)).tap()
    }

    @MainActor
    private func retargetFirstRowMeasure(_ measure: Int, at horizontalFraction: CGFloat, in app: XCUIApplication) {
        // Use the same source-layout-checked point instead of probing
        // unrelated document rows until a stale context happens to match.
        tapFirstRow(at: horizontalFraction, in: app)
        waitForContext("Measure \(measure) selected", in: app)
    }

    @MainActor
    private func tapFirstRow(at horizontalFraction: CGFloat, documentY: CGFloat = 225, in app: XCUIApplication) {
        // These blank fixtures use 932 × 1100 paper in the editor's actual
        // canvas. MeasureLayoutActionGuidanceTests checks both x=0.18/0.47,
        // y=225 through the real viewport transform and measure hit router.
        // The viewport centers the document only when it is shorter than
        // the visible area; the selected-measure context checks the real tap.
        guard let viewport = documentViewport(in: app) else {
            XCTFail("The visible document viewport must be available for a normal canvas tap")
            return
        }
        let frame = viewport.frame
        let fitScale = frame.width / 932
        // The blank eight-bar fixtures have one Simple system or two Rhythm
        // systems. Both use the editor's 1200-point minimum canvas height.
        // Native guards bind this formula and the first-row points to the
        // actual cache, including retained offsets after a toolbar resize.
        let fixtureDocumentHeight: CGFloat = 1_200
        let maximumScroll = max(0, fixtureDocumentHeight * fitScale - frame.height)
        if maximumScroll > 1 {
            // A taller tool preserves the document's focal point and can leave
            // it scrolled. Restore the paper top using ordinary navigation,
            // starting in the blank left margin away from measure handles.
            // The finite count covers the entire scroll range even if the
            // current offset is at the bottom; it never probes for a measure.
            let dragDistance = frame.height * 0.8
            let dragCount = max(1, Int(ceil(maximumScroll / dragDistance)))
            XCTAssertLessThanOrEqual(dragCount, 8,
                "The blank fixture must fit within bounded normal navigation")
            guard dragCount <= 8 else { return }
            let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.1))
            let end = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.9))
            for _ in 0..<dragCount {
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }
        let verticalInset = max(0, (frame.height - fixtureDocumentHeight * fitScale) / 2)
        let point = CGPoint(x: frame.minX + frame.width * horizontalFraction,
            y: frame.minY + verticalInset + documentY * fitScale)
        XCTAssertTrue(frame.contains(point), "The first-row target is visible inside the canvas")
        let window = app.windows.firstMatch
        let windowFrame = window.frame
        XCTAssertTrue(windowFrame.contains(point))
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: point.x - windowFrame.minX, dy: point.y - windowFrame.minY)).tap()
    }

    @MainActor
    private func documentViewport(in app: XCUIApplication) -> XCUIElement? {
        let viewport = app.scrollViews.matching(identifier: "editor-document-viewport").firstMatch
        guard viewport.waitForExistence(timeout: 5), viewport.isHittable,
              !viewport.frame.isEmpty else { return nil }
        return viewport
    }

    @MainActor
    private func selectedMeasure(in app: XCUIApplication) throws -> Int {
        let context = app.staticTexts["editor-guidance-context"]
        XCTAssertTrue(context.waitForExistence(timeout: 5))
        return try measureNumber(in: context.label)
    }

    @MainActor
    private func waitForDifferentSelectedMeasure(than previous: Int, in app: XCUIApplication) throws -> Int {
        let context = app.staticTexts["editor-guidance-context"]
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            context.exists && context.label != "Measure \(previous) selected"
                && context.label.hasPrefix("Measure ") && context.label.hasSuffix(" selected")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed,
            "A normal canvas tap must choose another measure while keeping the active tool")
        let selected = try measureNumber(in: context.label)
        XCTAssertNotEqual(selected, previous)
        return selected
    }

    private func measureNumber(in label: String) throws -> Int {
        let parts = label.split(separator: " ")
        guard parts.count == 3, parts[0] == "Measure", parts[2] == "selected",
              let number = Int(parts[1]) else {
            throw NSError(domain: "ToolMeasureSelectionUITests", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Expected a visible selected-measure context, got: \(label)"])
        }
        return number
    }

    @MainActor
    private func waitForContext(_ expected: String, in app: XCUIApplication) {
        let context = app.staticTexts["editor-guidance-context"]
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            context.exists && context.label == expected
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 5), .completed,
            "The active tool must report its actual selected target: \(expected)")
    }

    @MainActor
    private func waitForRemoval(_ element: XCUIElement, message: String) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !element.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, message)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
