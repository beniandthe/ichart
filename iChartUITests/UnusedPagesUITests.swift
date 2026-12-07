import XCTest

/// Uses only real controls in the app's separate process. Launching is limited
/// to disposable Simulator fixtures; save/reopen never relaunches or reseeds.
final class UnusedPagesUITests: XCTestCase {
    private let fixtureTitles = ["Simple Sheet UI Fixture", "Rhythm Section UI Fixture"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testUnusedPageDeleteUndoAndSaveReopenThroughTitleMenuInBothChartStyles() throws {
        try exerciseUnusedPages(narrow: false)
    }

    @MainActor
    func testUnusedPageDeleteUndoAndSaveReopenThroughNarrowTitleMenuInBothChartStyles() throws {
        try exerciseUnusedPages(narrow: true)
    }

    @MainActor
    func testWritingToolsKeepPageAndHeaderActionsLockedWithoutChangingModeOrSavedPages() throws {
        let app = try fixtureApplication(narrow: false)
        app.launch()
        defer { app.terminate() }
        let writingTools = [
            (title: "Write & Render", purpose: "Turn handwriting into chart notation"),
            (title: "Free Ink", purpose: "Write notes and reminders on the page")
        ]

        for title in fixtureTitles {
            openFixture(title, in: app)
            for tool in writingTools {
                let mode = app.buttons[tool.title].firstMatch
                requireHittable(mode, in: app)
                mode.tap()
                let purpose = app.staticTexts["editor-guidance-purpose"]
                let step1 = app.staticTexts["editor-guidance-step-1"]
                let step2 = app.staticTexts["editor-guidance-step-2"]
                let guide = app.buttons["editor-tool-guide-button"]
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    mode.exists && mode.isSelected && purpose.exists && purpose.label == tool.purpose
                        && step1.exists && step2.exists && guide.exists
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
                let originalSteps = [step1.label, step2.label]
                let originalGuide = guide.label
                XCTAssertFalse(originalSteps.contains(where: { $0.isEmpty }))
                requireHittable(app.buttons["Done"].firstMatch, in: app)

                let documentTitle = app.buttons["editor-document-settings"]
                requireHittable(documentTitle, in: app)
                documentTitle.tap()
                let menu = app.descendants(matching: .any)
                    .matching(identifier: "editor-document-settings-popover").firstMatch
                XCTAssertTrue(menu.waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Choose Done before changing other document settings."]
                    .waitForExistence(timeout: 5))
                for identifier in ["document-settings-add-page", "document-settings-delete-unused-pages",
                                   "document-settings-header"] {
                    let action = app.buttons[identifier]
                    for _ in 0..<3 {
                        if action.exists && action.frame.intersects(menu.frame) { break }
                        menu.swipeUp()
                    }
                    XCTAssertTrue(action.exists, "The locked command remains discoverable: \(identifier)")
                    XCTAssertTrue(action.frame.intersects(menu.frame), "The locked row is visible: \(identifier)")
                    XCTAssertFalse(action.isEnabled, "Writing cannot run a document command: \(identifier)")
                }
                XCTAssertFalse(app.buttons["unused-pages-cancel"].exists)
                XCTAssertFalse(app.staticTexts["unused-pages-summary"].exists)
                attach(app, name: "\(title) \(tool.title) document actions locked")

                // A normal finger tap outside the popover dismisses it. This
                // sends no Pencil strokes and does not invoke a command handler.
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.86)).tap()
                let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    !menu.exists && mode.isHittable && app.buttons["Done"].firstMatch.isHittable
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
                XCTAssertTrue(mode.isSelected, "Opening document settings must preserve the writing tool")
                XCTAssertEqual(purpose.label, tool.purpose)
                XCTAssertEqual([step1.label, step2.label], originalSteps)
                XCTAssertEqual(guide.label, originalGuide)
                XCTAssertFalse(app.buttons["unused-pages-cancel"].exists)

                // Done is the existing active-tool action, separate from a
                // guide's Done or a page-review Close button.
                let done = app.buttons["Done"].firstMatch
                requireHittable(done, in: app)
                done.tap()
                let select = app.buttons["Select"].firstMatch
                let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    select.exists && select.isSelected && purpose.exists
                        && purpose.label == "Edit items on the chart"
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)

                // Save and reopen the same chart in the same app process.
                // No reseeding, ink injection or production override is used.
                exitToLibrary(in: app)
                openFixture(title, in: app)
                openUnusedPages(in: app)
                assertReviewedPageCount(1, in: app)
                XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
                closeUnusedPages(in: app)
            }
            exitToLibrary(in: app)
        }
    }

    @MainActor
    private func exerciseUnusedPages(narrow: Bool) throws {
        let app = try fixtureApplication(narrow: narrow)
        app.launch()
        defer { app.terminate() }

        for title in fixtureTitles {
            openFixture(title, in: app)
            tapDocumentAction("document-settings-add-page", in: app)
            waitForEditor(in: app)
            tapDocumentAction("document-settings-add-page", in: app)
            waitForEditor(in: app)

            openUnusedPages(in: app)
            assertReviewedPageCount(3, in: app)
            attach(app, name: "\(title) three actual pages, \(narrow ? "narrow" : "regular")")

            deleteLastPage(from: 3, in: app)
            let undo = app.buttons["unused-pages-undo"]
            requireHittable(undo, in: app)
            XCTAssertTrue(undo.isEnabled)
            undo.tap()
            assertReviewedPageCount(3, in: app)
            waitForStatus("Page restored.", in: app)
            XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
            closeUnusedPages(in: app)

            // Closing the actual modal must retain Undo's restored third page.
            openUnusedPages(in: app)
            assertReviewedPageCount(3, in: app)
            deleteLastPage(from: 3, in: app)
            deleteLastPage(from: 2, in: app)
            assertReviewedPageCount(1, in: app)
            attach(app, name: "\(title) first page retained, \(narrow ? "narrow" : "regular")")
            closeUnusedPages(in: app)

            // Exit saves through the normal editor/library path. The same
            // process reopens the existing chart, without fixture reseeding.
            exitToLibrary(in: app)
            openFixture(title, in: app)
            openUnusedPages(in: app)
            assertReviewedPageCount(1, in: app)
            XCTAssertFalse(app.buttons["unused-pages-undo"].exists,
                "A fresh review must not carry the previous sheet's Undo transaction")
            closeUnusedPages(in: app)
            exitToLibrary(in: app)
        }

        assertExistingFirstPageMusicIsProtected(in: app, narrow: narrow)
    }

    @MainActor
    private func assertExistingFirstPageMusicIsProtected(in app: XCUIApplication, narrow: Bool) {
        // This existing preview fixture contains saved chord events. No new
        // production seed or fake ink is introduced. It proves the music's
        // first page cannot be deleted; trailing musical occupancy is covered
        // by the separate model/native tests, not inferred from this check.
        let title = "Turnaround Study"
        openFixture(title, in: app)
        openUnusedPages(in: app)
        assertReviewedPageCount(1, in: app)
        XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
        attach(app, name: "Existing first-page music protected, \(narrow ? "narrow" : "regular")")
        closeUnusedPages(in: app)
        exitToLibrary(in: app)

        openFixture(title, in: app)
        openUnusedPages(in: app)
        assertReviewedPageCount(1, in: app)
        closeUnusedPages(in: app)
        exitToLibrary(in: app)
    }

    @MainActor
    private func openUnusedPages(in app: XCUIApplication) {
        tapDocumentAction("document-settings-delete-unused-pages", in: app)
        requireHittable(app.buttons["unused-pages-cancel"], in: app)
        XCTAssertTrue(app.staticTexts["unused-pages-summary"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["unused-pages-guidance"].exists)
        XCTAssertTrue(app.buttons["unused-pages-delete"].exists)
        XCTAssertFalse(app.buttons["editor-document-settings"].isHittable,
            "The normal full-screen review must actually cover the editor")
    }

    @MainActor
    private func tapDocumentAction(_ identifier: String, in app: XCUIApplication) {
        let title = app.buttons["editor-document-settings"]
        requireHittable(title, in: app)
        title.tap()
        let menu = app.descendants(matching: .any)
            .matching(identifier: "editor-document-settings-popover").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let action = app.buttons[identifier]
        for _ in 0..<5 {
            if action.exists && action.isHittable { break }
            menu.swipeUp()
        }
        requireHittable(action, in: app)
        XCTAssertTrue(action.isEnabled, "The normal document command must be enabled: \(identifier)")
        action.tap()
    }

    @MainActor
    private func assertReviewedPageCount(_ expected: Int, in app: XCUIApplication,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let summary = app.staticTexts["unused-pages-summary"]
        let delete = app.buttons["unused-pages-delete"]
        let preview = app.images["unused-pages-preview-\(expected)"]
        let nextPreview = app.images["unused-pages-preview-\(expected + 1)"]
        let pageList = app.scrollViews["unused-pages-list"]
        let reason = app.staticTexts["unused-pages-reason-\(expected)"]
        let expectedReason = expected == 1 ? "Keep the first page of the chart." : "Unused final page"
        let expectedSummary = expected == 1 ? "No unused final page." : "Page \(expected) is unused."

        // The unused-page summary names the actual last layout page. Combine
        // that index with its rendered preview; counting LazyVStack AX nodes
        // would mistake virtualization for the document's page count.
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard summary.exists && summary.label == expectedSummary,
                  preview.exists && !nextPreview.exists, pageList.exists,
                  reason.exists && reason.label == expectedReason,
                  delete.exists && delete.isEnabled == (expected > 1) else { return false }
            let paper = preview.frame.intersection(pageList.frame).intersection(app.frame)
            return !paper.isEmpty && paper.minY < min(paper.maxY, delete.frame.minY)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 10), .completed,
            "Expected \(expected) actual reviewed pages and matching Delete availability",
            file: file, line: line)
        XCTAssertEqual(summary.label, expectedSummary, file: file, line: line)
        XCTAssertEqual(reason.label, expectedReason, file: file, line: line)
        requireHittable(delete, in: app, file: file, line: line)
        XCTAssertEqual(delete.isEnabled, expected > 1, file: file, line: line)

        let paper = preview.frame.intersection(pageList.frame).intersection(app.frame)
        XCTAssertFalse(paper.isEmpty,
            "The actual last paper preview must intersect the review's visible scroll viewport", file: file, line: line)
        XCTAssertLessThan(paper.minY, min(paper.maxY, delete.frame.minY),
            "Part of the actual paper preview must be visible in that viewport above Delete Page", file: file, line: line)
        if expected == 1 {
            XCTAssertEqual(app.staticTexts["unused-pages-reason-1"].label,
                "Keep the first page of the chart.", file: file, line: line)
        }
    }

    @MainActor
    private func deleteLastPage(from count: Int, in app: XCUIApplication) {
        XCTAssertGreaterThan(count, 1)
        let delete = app.buttons["unused-pages-delete"]
        requireHittable(delete, in: app)
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        assertReviewedPageCount(count - 1, in: app)
        waitForStatus("Page \(count) deleted.", in: app)
        requireHittable(app.buttons["unused-pages-cancel"], in: app)
    }

    @MainActor
    private func waitForStatus(_ text: String, in app: XCUIApplication) {
        let status = app.staticTexts["unused-pages-status"]
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            status.exists && status.label == text
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed)
    }

    @MainActor
    private func closeUnusedPages(in app: XCUIApplication) {
        let close = app.buttons["unused-pages-cancel"]
        requireHittable(close, in: app)
        close.tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !close.exists && !app.staticTexts["unused-pages-summary"].exists
                && !app.buttons["unused-pages-delete"].exists
                && app.buttons["editor-document-settings"].isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed,
            "Close must dismiss the real review and return control to the editor")
    }

    @MainActor
    private func waitForEditor(in app: XCUIApplication) {
        requireHittable(app.buttons["editor-document-settings"], in: app)
    }

    @MainActor
    private func exitToLibrary(in app: XCUIApplication) {
        let exit = app.buttons["Exit Chart"]
        requireHittable(exit, in: app)
        exit.tap()
        XCTAssertTrue(app.buttons["Select charts"].waitForExistence(timeout: 10))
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
        throw XCTSkip("Unused-page interactions use disposable Simulator fixtures only.")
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
