import XCTest

/// Uses only real controls in the app's separate process. Launching is limited
/// to disposable Simulator fixtures; save/reopen never relaunches or reseeds.
final class UnusedPagesUITests: XCTestCase {
    private let fixtureTitles = ["Simple Sheet UI Fixture", "Rhythm Section UI Fixture"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPageSelectionConfirmationBatchUndoAndSaveReopenThroughTitleMenuInBothChartStyles() throws {
        try exercisePageSelection(narrow: false)
    }

    @MainActor
    func testPageSelectionConfirmationBatchUndoAndSaveReopenThroughNarrowTitleMenuInBothChartStyles() throws {
        try exercisePageSelection(narrow: true)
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
                    .matching(identifier: "chart-settings-list").firstMatch
                XCTAssertTrue(menu.waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Choose Done before changing other document settings."]
                    .waitForExistence(timeout: 5))
                for identifier in ["document-settings-header-typed", "document-settings-header-handwritten",
                                   "document-settings-add-page", "document-settings-delete-unused-pages"] {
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
                assertReview(pageCount: 1, selectedCount: 0, deleteEnabled: false, in: app)
                XCTAssertFalse(visiblePageButton(1, in: app).isEnabled,
                    "The only remaining page cannot be selected for deletion")
                XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
                closeUnusedPages(in: app)
            }
            exitToLibrary(in: app)
        }
    }

    @MainActor
    private func exercisePageSelection(narrow: Bool) throws {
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
            assertReview(pageCount: 3, selectedCount: 0, deleteEnabled: false, in: app)
            attach(app, name: "\(title) three actual pages, \(narrow ? "narrow" : "regular")")

            // First and interior pages use the same real preview selection as
            // the final page. Selection itself must never mutate the chart.
            tapPage(1, selected: true, selectedCount: 1, pageCount: 3, in: app)
            tapPage(1, selected: false, selectedCount: 0, pageCount: 3, in: app)
            tapPage(1, selected: true, selectedCount: 1, pageCount: 3, in: app)
            tapPage(3, selected: true, selectedCount: 2, pageCount: 3, in: app)
            tapPage(2, selected: true, selectedCount: 3, pageCount: 3, in: app)
            XCTAssertFalse(app.buttons["unused-pages-delete"].isEnabled,
                "Selecting every page must not permit deleting the entire chart")
            tapPage(2, selected: false, selectedCount: 2, pageCount: 3, in: app)

            openDeleteConfirmation(selectedPages: [1, 3], in: app)
            cancelDeleteConfirmation(in: app)
            assertReview(pageCount: 3, selectedCount: 2, deleteEnabled: true, in: app)
            assertPage(1, selected: true, in: app)
            assertPage(2, selected: false, in: app)
            assertPage(3, selected: true, in: app)
            XCTAssertFalse(app.buttons["unused-pages-undo"].exists,
                "Cancelling confirmation must not create a deletion or Undo transaction")

            // Cancel keeps the current selection; Close abandons that review
            // without applying it or carrying the selection into a new review.
            closeUnusedPages(in: app)
            openUnusedPages(in: app)
            assertReview(pageCount: 3, selectedCount: 0, deleteEnabled: false, in: app)
            XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
            tapPage(1, selected: true, selectedCount: 1, pageCount: 3, in: app)
            tapPage(3, selected: true, selectedCount: 2, pageCount: 3, in: app)
            openDeleteConfirmation(selectedPages: [1, 3], in: app)
            confirmDelete(expectedPages: 1, in: app)
            XCTAssertFalse(visiblePageButton(1, in: app).isEnabled,
                "The final retained page must not be deletable")
            let undo = app.buttons["unused-pages-undo"]
            requireHittable(undo, in: app)
            XCTAssertTrue(undo.isEnabled)
            XCTAssertEqual(undo.label, "Undo Delete Pages")
            undo.tap()
            assertReview(pageCount: 3, selectedCount: 0, deleteEnabled: false, in: app)
            waitForNoUndo(in: app)
            closeUnusedPages(in: app)

            // Close and reopen retain the whole restored batch, while the new
            // review starts with no selection and no stale Undo transaction.
            openUnusedPages(in: app)
            assertReview(pageCount: 3, selectedCount: 0, deleteEnabled: false, in: app)
            XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
            tapPage(2, selected: true, selectedCount: 1, pageCount: 3, in: app)
            openDeleteConfirmation(selectedPages: [2], in: app)
            confirmDelete(expectedPages: 2, in: app)
            attach(app, name: "\(title) interior page deleted, \(narrow ? "narrow" : "regular")")
            closeUnusedPages(in: app)

            // Exit saves through the normal editor/library path. The same
            // process reopens the existing chart, without fixture reseeding.
            exitToLibrary(in: app)
            openFixture(title, in: app)
            openUnusedPages(in: app)
            assertReview(pageCount: 2, selectedCount: 0, deleteEnabled: false, in: app)
            XCTAssertFalse(app.buttons["unused-pages-undo"].exists,
                "A fresh review must not carry the previous sheet's Undo transaction")
            closeUnusedPages(in: app)
            exitToLibrary(in: app)
        }
    }

    @MainActor
    func testPopulatedLeadSheetPageCanBeSelectedDeletedAndRestoredThroughTitleMenu() throws {
        let app = try fixtureApplication(narrow: false)
        app.launch()
        defer { app.terminate() }
        // Turnaround Study is the existing populated legacy Lead Sheet sample.
        // Its appearance menu does not convert it to Simple or Rhythm; native
        // tests separately cover populated pages in those two musical layouts.
        let title = "Turnaround Study"
        openFixture(title, in: app)
        tapDocumentAction("document-settings-add-page", in: app)
        waitForEditor(in: app)
        openUnusedPages(in: app)
        assertReview(pageCount: 2, selectedCount: 0, deleteEnabled: false, in: app)
        attach(app, name: "Populated Lead Sheet before selecting its first page")
        tapPage(1, selected: true, selectedCount: 1, pageCount: 2, in: app)
        openDeleteConfirmation(selectedPages: [1], in: app)
        cancelDeleteConfirmation(in: app)
        assertReview(pageCount: 2, selectedCount: 1, deleteEnabled: true, in: app)
        assertPage(1, selected: true, in: app)
        XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
        let plannedPages = openDeleteConfirmation(selectedPages: [1], in: app)
        confirmDelete(expectedPages: plannedPages, in: app)
        let undo = app.buttons["unused-pages-undo"]
        requireHittable(undo, in: app)
        undo.tap()
        assertReview(pageCount: 2, selectedCount: 0, deleteEnabled: false, in: app)
        waitForNoUndo(in: app)
        _ = visiblePageButton(1, in: app)
        attach(app, name: "Populated Lead Sheet first page restored by batch Undo")
        closeUnusedPages(in: app)
        exitToLibrary(in: app)

        openFixture(title, in: app)
        openUnusedPages(in: app)
        assertReview(pageCount: 2, selectedCount: 0, deleteEnabled: false, in: app)
        XCTAssertFalse(app.buttons["unused-pages-undo"].exists)
        closeUnusedPages(in: app)
        exitToLibrary(in: app)
    }

    @MainActor
    private func openUnusedPages(in app: XCUIApplication) {
        tapDocumentAction("document-settings-delete-unused-pages", in: app)
        requireHittable(app.buttons["unused-pages-cancel"], in: app)
        XCTAssertTrue(app.staticTexts["unused-pages-summary"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["unused-pages-page-count"].exists)
        XCTAssertTrue(app.staticTexts["unused-pages-guidance"].exists)
        XCTAssertTrue(app.buttons["unused-pages-delete"].exists)
        XCTAssertEqual(app.buttons["unused-pages-delete"].label, "Delete")
        XCTAssertFalse(app.buttons["editor-document-settings"].isHittable,
            "The normal full-screen review must actually cover the editor")
    }

    @MainActor
    private func tapDocumentAction(_ identifier: String, in app: XCUIApplication) {
        let title = app.buttons["editor-document-settings"]
        requireHittable(title, in: app)
        title.tap()
        let menu = app.descendants(matching: .any)
            .matching(identifier: "chart-settings-list").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let action = app.buttons[identifier]
        for _ in 0..<5 {
            if action.exists && action.isHittable { break }
            menu.swipeUp()
        }
        requireHittable(action, in: app)
        XCTAssertTrue(action.isEnabled, "The normal document command must be enabled: \(identifier)")
        if identifier == "document-settings-delete-unused-pages" {
            XCTAssertTrue(action.label.contains("Delete Pages"), "The menu must name the new selectable-page action")
        }
        action.tap()
    }

    @MainActor
    private func assertReview(pageCount: Int, selectedCount: Int, deleteEnabled: Bool,
                              in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let total = app.staticTexts["unused-pages-page-count"]
        let summary = app.staticTexts["unused-pages-summary"]
        let delete = app.buttons["unused-pages-delete"]
        let expectedTotal = pageCount == 1 ? "1 page" : "\(pageCount) pages"
        let expectedSummary = selectedCount == 0 ? "No pages selected."
            : selectedCount == 1 ? "1 page selected." : "\(selectedCount) pages selected."
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            total.exists && total.label == expectedTotal && summary.exists && summary.label == expectedSummary
                && delete.exists && delete.isEnabled == deleteEnabled
        }, object: nil)
        let result = XCTWaiter.wait(for: [settled], timeout: 10)
        if result != .completed {
            attachReviewDiagnostics(app, reason: "Expected \(pageCount) pages / \(selectedCount) selected / Delete enabled=\(deleteEnabled)")
        }
        XCTAssertEqual(result, .completed,
            "Expected \(pageCount) actual pages, \(selectedCount) selected and matching Delete availability",
            file: file, line: line)
        XCTAssertEqual(total.label, expectedTotal, file: file, line: line)
        XCTAssertEqual(summary.label, expectedSummary, file: file, line: line)
        requireHittable(delete, in: app, file: file, line: line)
        XCTAssertEqual(delete.isEnabled, deleteEnabled, file: file, line: line)
        // State assertions observe the current viewport; they never scroll it.
    }

    @MainActor
    private func tapPage(_ number: Int, selected: Bool, selectedCount: Int, pageCount: Int,
                          in app: XCUIApplication) {
        let page = visiblePageButton(number, in: app)
        guard let geometry = settledPageTapGeometry(page, in: app) else { return }
        XCTAssertTrue(page.isEnabled)
        guard page.frame == geometry.pageFrame else {
            attachReviewDiagnostics(app, reason: "Page \(number) moved after its tap geometry settled")
            XCTFail("A page preview must remain stationary before the single selection tap")
            return
        }
        let point = CGVector(dx: (geometry.tapFrame.midX - geometry.pageFrame.minX) / geometry.pageFrame.width,
                             dy: (geometry.tapFrame.midY - geometry.pageFrame.minY) / geometry.pageFrame.height)
        page.coordinate(withNormalizedOffset: point).tap()
        assertReview(pageCount: pageCount, selectedCount: selectedCount,
            deleteEnabled: selectedCount > 0 && selectedCount < pageCount, in: app)
        assertPage(number, selected: selected, in: app)
    }

    @MainActor
    private func assertPage(_ number: Int, selected: Bool, in app: XCUIApplication) {
        let page = visiblePageButton(number, in: app)
        let expectedValue = selected ? "Selected" : "Not selected"
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            page.exists && page.isSelected == selected && (page.value as? String) == expectedValue
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed)
        XCTAssertEqual(page.label, "Page \(number)")
        XCTAssertEqual(page.isSelected, selected)
        XCTAssertEqual(page.value as? String, expectedValue)
    }

    @MainActor
    private func visiblePageButton(_ number: Int, in app: XCUIApplication,
                                   file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let page = app.buttons["unused-pages-page-\(number)"]
        let list = app.scrollViews["unused-pages-list"]
        XCTAssertTrue(list.waitForExistence(timeout: 5), file: file, line: line)
        for attempt in 0..<12 {
            if page.exists && !visiblePageFrame(page, in: app).isEmpty { return page }
            if page.exists && page.frame.maxY <= list.frame.minY {
                list.swipeDown()
            } else if page.exists && page.frame.minY >= list.frame.maxY {
                list.swipeUp()
            } else if number == 1 || attempt >= 8 {
                list.swipeDown()
            } else {
                list.swipeUp()
            }
        }
        attach(app, name: "Missing visible page preview \(number)")
        XCTFail("Page \(number) must have an actual preview above Delete", file: file, line: line)
        return page
    }

    @MainActor
    private func visiblePageFrame(_ page: XCUIElement, in app: XCUIApplication) -> CGRect {
        safePageTapFrame(pageFrame: page.frame, in: app)
    }

    @MainActor
    private func safePageTapFrame(pageFrame: CGRect, in app: XCUIApplication) -> CGRect {
        let margin: CGFloat = 12
        let minimumTargetSide: CGFloat = 44
        let viewport = app.scrollViews["unused-pages-list"].frame.intersection(app.frame)
        guard !viewport.isEmpty else { return .null }
        var top = viewport.minY
        for identifier in ["unused-pages-guidance", "unused-pages-page-count", "unused-pages-summary"] {
            let header = app.staticTexts[identifier]
            if header.exists { top = max(top, header.frame.maxY) }
        }
        let close = app.buttons["unused-pages-cancel"]
        if close.exists { top = max(top, close.frame.maxY) }
        var bottom = viewport.maxY
        for identifier in ["unused-pages-delete", "unused-pages-undo"] {
            let action = app.buttons[identifier]
            if action.exists { bottom = min(bottom, action.frame.minY) }
        }
        guard viewport.width > 2 * margin, bottom - top > 2 * margin else { return .null }
        let safeViewport = CGRect(x: viewport.minX + margin, y: top + margin,
                                  width: viewport.width - 2 * margin, height: bottom - top - 2 * margin)
        let target = pageFrame.insetBy(dx: margin, dy: margin).intersection(safeViewport)
        guard !target.isEmpty, target.width >= minimumTargetSide,
              target.height >= minimumTargetSide else { return .null }
        return target
    }

    @MainActor
    private func settledPageTapGeometry(_ page: XCUIElement, in app: XCUIApplication)
        -> (pageFrame: CGRect, tapFrame: CGRect)? {
        var previousPage: CGRect?
        var previousTarget: CGRect?
        var geometry: (pageFrame: CGRect, tapFrame: CGRect)?
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard page.exists && page.isEnabled && page.isHittable else {
                previousPage = nil
                previousTarget = nil
                return false
            }
            let pageFrame = page.frame
            let target = self.safePageTapFrame(pageFrame: pageFrame, in: app)
            guard !target.isEmpty else {
                previousPage = nil
                previousTarget = nil
                return false
            }
            let unchanged = previousPage == pageFrame && previousTarget == target
            previousPage = pageFrame
            previousTarget = target
            if unchanged { geometry = (pageFrame, target) }
            return unchanged
        }, object: nil)
        // This replaces the former ten-second requireHittable wait, retaining
        // that budget while requiring two identical native geometry samples.
        let result = XCTWaiter.wait(for: [settled], timeout: 10)
        if result != .completed {
            attachReviewDiagnostics(app, reason: "No stable 44-point interior target for \(page.identifier)")
        }
        XCTAssertEqual(result, .completed, "A preview needs a stable finger-sized target clear of chrome")
        return geometry
    }

    @MainActor
    private func attachReviewDiagnostics(_ app: XCUIApplication, reason: String) {
        let total = app.staticTexts["unused-pages-page-count"]
        let summary = app.staticTexts["unused-pages-summary"]
        let delete = app.buttons["unused-pages-delete"]
        var lines = [reason,
                     "Actual total: \(total.exists ? total.label : "<missing>")",
                     "Actual selection summary: \(summary.exists ? summary.label : "<missing>")",
                     "Delete exists=\(delete.exists)"]
        if delete.exists {
            lines.append("Delete enabled=\(delete.isEnabled) hittable=\(delete.isHittable) frame=\(delete.frame)")
        }
        let pages = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "unused-pages-page-"))
        for page in pages.allElementsBoundByIndex {
            lines.append("\(page.identifier): selected=\(page.isSelected) value=\(String(describing: page.value)) enabled=\(page.isEnabled) frame=\(page.frame)")
        }
        let details = XCTAttachment(string: lines.joined(separator: "\n"))
        details.name = "Actual Delete Pages count, selection and controls"
        details.lifetime = .keepAlways
        add(details)
        attach(app, name: "Delete Pages failure state")
    }

    @MainActor
    @discardableResult
    private func openDeleteConfirmation(selectedPages: [Int], in app: XCUIApplication) -> Int {
        let delete = app.buttons["unused-pages-delete"]
        requireHittable(delete, in: app)
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        let alert = app.alerts["Delete Pages?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let confirm = alert.buttons.matching(identifier: "unused-pages-confirm-delete").firstMatch
        let cancel = alert.buttons.matching(identifier: "unused-pages-confirm-cancel").firstMatch
        requireHittable(confirm, in: app)
        requireHittable(cancel, in: app)
        XCTAssertEqual(confirm.label, "Delete")
        XCTAssertEqual(cancel.label, "Cancel")
        let message = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ").lowercased()
        let pageWord = selectedPages.count == 1 ? "page" : "pages"
        let numbers = selectedPages.map(String.init).joined(separator: ", ")
        XCTAssertTrue(message.contains("delete \(pageWord) \(numbers)?"),
            "Confirmation must identify the exact selected pages")
        XCTAssertTrue(message.contains("measures and items attached to those measures will be removed."),
            "Confirmation must explain that selected measures and their attached items are removed")
        XCTAssertTrue(message.contains("page ink on the selected \(pageWord) will be removed."),
            "Confirmation must explain the selected page-ink removal")
        XCTAssertTrue(message.contains("the chart title, credits, style and handwritten header are kept."),
            "Confirmation must explain the retained chart header")
        guard let result = message.range(of: "the remaining content will close up into [0-9]+ pages?\\.",
                                         options: .regularExpression),
              let count = Int(message[result].filter({ $0.isNumber })), count > 0 else {
            XCTFail("Confirmation must show the actual resulting page count")
            return 0
        }
        return count
    }

    @MainActor
    private func cancelDeleteConfirmation(in app: XCUIApplication) {
        let alert = app.alerts["Delete Pages?"]
        let cancel = alert.buttons.matching(identifier: "unused-pages-confirm-cancel").firstMatch
        requireHittable(cancel, in: app)
        XCTAssertEqual(cancel.label, "Cancel")
        cancel.tap()
        waitForConfirmationDismissal(in: app)
    }

    @MainActor
    private func confirmDelete(expectedPages: Int, in app: XCUIApplication) {
        let alert = app.alerts["Delete Pages?"]
        let confirm = alert.buttons.matching(identifier: "unused-pages-confirm-delete").firstMatch
        requireHittable(confirm, in: app)
        XCTAssertEqual(confirm.label, "Delete")
        confirm.tap()
        waitForConfirmationDismissal(in: app)
        assertReview(pageCount: expectedPages, selectedCount: 0, deleteEnabled: false, in: app)
        requireHittable(app.buttons["unused-pages-undo"], in: app)
    }

    @MainActor
    private func waitForConfirmationDismissal(in app: XCUIApplication) {
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !app.alerts["Delete Pages?"].exists && app.buttons["unused-pages-cancel"].isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
    }

    @MainActor
    private func waitForNoUndo(in app: XCUIApplication) {
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !app.buttons["unused-pages-undo"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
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
        throw XCTSkip("Page selection interactions use disposable Simulator fixtures only.")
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
