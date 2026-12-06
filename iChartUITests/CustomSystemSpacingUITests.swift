import XCTest

/// Exercises the normal title-menu route in the app's separate process.
/// Run only on a disposable Simulator: the existing editor preview launch
/// argument seeds synthetic charts. Reopening below does not relaunch/reseed.
final class CustomSystemSpacingUITests: XCTestCase {
    private let fixtureTitles = ["Simple Sheet UI Fixture", "Rhythm Section UI Fixture"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCustomSpacingCancelAndApplyThroughTitleMenuInBothChartStyles() throws {
        try exerciseSpacing(narrow: false)
    }

    @MainActor
    func testCustomSpacingCancelAndApplyThroughNarrowTitleMenuInBothChartStyles() throws {
        try exerciseSpacing(narrow: true)
    }

    @MainActor
    private func exerciseSpacing(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }

        for title in fixtureTitles {
            openFixture(title, in: app)
            let slider = openCustomSpacing(in: app)
            let original = try XCTUnwrap(slider.value as? String)
            XCTAssertTrue(app.staticTexts["custom-spacing-guidance"].exists)
            XCTAssertTrue(app.staticTexts["custom-spacing-page-count"].exists)
            XCTAssertTrue(app.otherElements["custom-spacing-page-1"].exists
                || app.images["custom-spacing-page-1"].exists,
                "The preview must include an actual rendered paper page")
            slider.adjust(toNormalizedSliderPosition: 0.1)
            waitForValue(slider, differentFrom: original)
            attach(app, name: "\(title) adjusted custom preview, \(narrow ? "narrow editor" : "regular editor")")
            tapSheetAction("custom-spacing-cancel", in: app)

            let cancelledSlider = openCustomSpacing(in: app)
            XCTAssertEqual(cancelledSlider.value as? String, original,
                "Cancel must leave the chart's original spacing in place")
            cancelledSlider.adjust(toNormalizedSliderPosition: 0.1)
            waitForValue(cancelledSlider, differentFrom: original)
            let appliedValue = try XCTUnwrap(cancelledSlider.value as? String)
            tapSheetAction("custom-spacing-apply", in: app)

            // Return through the library and reopen the same chart. This is
            // an ordinary save/reopen, without the fixture's launch reseeding.
            let exit = app.buttons["Exit Chart"]
            requireHittable(exit, in: app)
            exit.tap()
            XCTAssertTrue(app.buttons["Select charts"].waitForExistence(timeout: 10))
            openFixture(title, in: app)
            let reopenedSlider = openCustomSpacing(in: app)
            XCTAssertEqual(reopenedSlider.value as? String, appliedValue,
                "Apply must survive closing the editor and reopening the saved chart")
            XCTAssertNotEqual(reopenedSlider.value as? String, original)
            attach(app, name: "\(title) reopened applied custom spacing, \(narrow ? "narrow editor" : "regular editor")")
            tapSheetAction("custom-spacing-cancel", in: app)
            requireHittable(exit, in: app)
            exit.tap()
            XCTAssertTrue(app.buttons["Select charts"].waitForExistence(timeout: 10))
        }
    }

    @MainActor
    private func openCustomSpacing(in app: XCUIApplication) -> XCUIElement {
        let title = app.buttons["editor-document-settings"]
        requireHittable(title, in: app)
        title.tap()
        let menu = app.descendants(matching: .any)
            .matching(identifier: "editor-document-settings-popover").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let spacing = app.buttons["document-settings-spacing"]
        // The ordinary menu scrolls on smaller editor windows. Scroll its
        // actual surface until the exact System Spacing row is reachable.
        for _ in 0..<5 {
            if spacing.exists && spacing.isHittable { break }
            menu.swipeUp()
        }
        requireHittable(spacing, in: app)
        spacing.tap()
        let custom = app.buttons["document-settings-spacing-custom"]
        requireHittable(custom, in: app)
        custom.tap()
        let slider = app.sliders["custom-spacing-slider"]
        requireHittable(slider, in: app)
        requireHittable(app.buttons["custom-spacing-cancel"], in: app)
        requireHittable(app.buttons["custom-spacing-apply"], in: app)
        return slider
    }

    @MainActor
    private func tapSheetAction(_ identifier: String, in app: XCUIApplication) {
        let button = app.buttons[identifier]
        requireHittable(button, in: app)
        button.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !app.sliders["custom-spacing-slider"].exists
                && app.buttons["editor-document-settings"].isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
    }

    @MainActor
    private func waitForValue(_ slider: XCUIElement, differentFrom original: String) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let value = slider.value as? String else { return false }
            return value != original
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed,
            "The native slider must respond to the real adjustment gesture")
    }

    @MainActor
    private func requireHittable(_ element: XCUIElement, in app: XCUIApplication,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            element.exists && element.isHittable
        }, object: nil)
        let result = XCTWaiter.wait(for: [ready], timeout: 10)
        if result != .completed {
            attach(app, name: "Missing or unreachable \(element.identifier)")
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "Actual app accessibility tree"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertEqual(result, .completed, "Required real control: \(element.identifier)", file: file, line: line)
    }

    @MainActor
    private func fixtureApplication(narrow: Bool) throws -> XCUIApplication {
        #if targetEnvironment(simulator)
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-iChartEditorUIPreview", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-iChartChartPreviewMode", "collapsed", "-iChartChartsWorkspaceMode", "charts",
            "-iChartHasSeenAccountLanding", "NO", "-iChartHasSeenGuidedTourOffer", "YES"
        ]
        if narrow { app.launchArguments.append("-iChartEditorUINarrow") }
        return app
        #else
        throw XCTSkip("Custom spacing interaction uses disposable Simulator fixtures only.")
        #endif
    }

    @MainActor
    private func openFixture(_ title: String, in app: XCUIApplication) {
        let chart = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        requireHittable(chart, in: app)
        chart.tap()
        requireHittable(app.buttons["editor-document-settings"], in: app)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
