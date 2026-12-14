#if canImport(UIKit)
import XCTest
@testable import iChart

final class LibraryOperationalHelpTests: XCTestCase {
    func testFreeProInstructionsUseTheAvailableMembershipAndBillingActions() throws {
        let sections = IChartHelpArticleSection.operationalSections(presentation: presentation(.freeAllFeatures))
        let plan = try XCTUnwrap(sections.first { $0.id == "account-plan" })
        let text = ([plan.body] + plan.bullets).joined(separator: " ")
        XCTAssertTrue(text.contains("Leave Pro — Use Basic"))
        XCTAssertTrue(text.contains("Rejoin Pro — Free"))
        XCTAssertTrue(text.contains("Restore Purchase History"))
        XCTAssertTrue(text.contains("Manage My Subscription"))
        XCTAssertTrue(text.contains("up to 5 local charts"))
        XCTAssertTrue(text.contains("Saved charts remain editable."))
        XCTAssertFalse(text.contains("Apple's confirmation before subscribing"))
        XCTAssertEqual(sections.count, Set(sections.map(\.id)).count)
        XCTAssertTrue(sections.allSatisfy { $0.bullets.count <= 5 })
    }

    func testPaidPlanInstructionsUseRestoreAndManageSubscription() throws {
        let sections = IChartHelpArticleSection.operationalSections(presentation: presentation(.paidSubscription))
        let plan = try XCTUnwrap(sections.first { $0.id == "account-plan" })
        let text = ([plan.body] + plan.bullets).joined(separator: " ")
        XCTAssertTrue(text.contains("Restore Purchases"))
        XCTAssertTrue(text.contains("Manage Subscription"))
        XCTAssertTrue(text.contains("up to 5 local charts"))
        XCTAssertTrue(text.contains("open, edit, and export every saved chart"))
        XCTAssertFalse(text.contains("Rejoin Pro — Free"))
        XCTAssertFalse(text.contains("Manage My Subscription"))
    }

    func testAccessCheckingGivesTheRetryActionForPlanCloudAndForums() throws {
        let sections = IChartHelpArticleSection.operationalSections(
            presentation: presentation(.betaBasic, checking: true))
        for id in ["account-plan", "account-chart-backup", "forum-find"] {
            let section = try XCTUnwrap(sections.first { $0.id == id })
            XCTAssertTrue(section.bullets.contains { $0.contains("Retry Access Check") }, id)
            XCTAssertFalse(section.bullets.contains { $0.contains("Rejoin Pro — Free") }, id)
        }
    }

    func testInputGuideSeparatesKeyboardOnlyFieldsFromHandwrittenText() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.settingsAndRecoverySections
            .first { $0.id == "settings-display" })
        let text = section.bullets.joined(separator: " ")
        XCTAssertTrue(text.contains("Settings → Pen Settings"))
        XCTAssertTrue(text.contains("Small writing under Line presets"))
        XCTAssertTrue(text.contains("new Free Ink strokes only"))
        XCTAssertTrue(text.contains("Slide Stabilization right to reduce wiggles"))
        XCTAssertTrue(text.contains("Chord corrections, searches and passwords use the keyboard."))
        XCTAssertTrue(text.contains("Header, text cues and other text fields offer Keyboard and Scribble."))
        XCTAssertFalse(text.contains("In text fields, Keyboard and Scribble sit together"))
    }

    func testQuickActionsHelpSeparatesDisabledLayoutFromPlacementTools() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.sections(for: .howTo,
            presentation: presentation(.freeAllFeatures)).first { $0.id == "editor-structure-tools" })
        let text = ([section.body] + section.bullets).joined(separator: " ")
        XCTAssertTrue(text.contains("The five Layout actions stay visible; gray actions are unavailable."))
        XCTAssertTrue(text.contains("Select a measure in Select or Measures to enable its eligible actions."))
        XCTAssertTrue(text.contains("Selecting a chord or another object does not enable Layout."))
        XCTAssertTrue(text.contains("Other tools, pending ranges and protected row, page, key or content boundaries can keep an action gray."))
        XCTAssertTrue(text.contains("Add Text, Form Markers and Time Signature can open before a measure is selected"))
        XCTAssertTrue(text.contains("choose the placement in that tool before adding anything."))
        XCTAssertTrue(text.contains("Rhythm works the same way when available."))
        XCTAssertTrue(text.contains("Start Repeat needs a selected eligible measure."))
        XCTAssertFalse(text.contains("They hide when"))
    }

    func testMeasureNumberHelpExplainsCadenceCompatibilityAndApplyCancel() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.sections(for: .howTo,
            presentation: presentation(.freeAllFeatures)).first { $0.id == "editor-page-export" })
        let text = ([section.body] + section.bullets).joined(separator: " ")
        XCTAssertTrue(text.contains("Chart Settings → Measure Numbers opens its own settings panel."))
        XCTAssertTrue(text.contains("Turn Show Measure Numbers on or off"))
        XCTAssertTrue(text.contains("enter a whole number from 1 to 1000 in Show every."))
        XCTAssertFalse(text.contains("Every 5 measures"))
        XCTAssertFalse(text.contains("Custom with a positive whole number."))
        XCTAssertTrue(text.contains("Tap Apply to save for this chart; Cancel keeps its current settings."))
        XCTAssertTrue(text.contains("Turning numbers off remembers the interval."))
        XCTAssertTrue(text.contains("Entering 4 shows 4, 8, 12… across rows and pages."))
        XCTAssertTrue(text.contains("Measure 1 is not labeled"))
        XCTAssertTrue(text.contains("Numbers stop at 1000 without limiting the chart's size."))
        XCTAssertTrue(text.contains("the initial choice is every 4 measures."))
        XCTAssertTrue(text.contains("Older charts with numbering already on keep every measure until you change it."))
        XCTAssertTrue(text.contains("Only actual bars count; empty writing lanes are not numbered."))
        XCTAssertTrue(text.contains("Editor and PDF use the same cadence."))
        XCTAssertTrue(text.contains("including crowded measures"))
        XCTAssertFalse(text.contains("Collision checks may leave a label out"))
        XCTAssertTrue(text.contains("staffs, chords and ink stay in place."))
    }

    private func presentation(_ policy: IChartProductAccessPolicy, checking: Bool = false) -> IChartPlanAccessPresentation {
        IChartPlanAccessPresentation(accessPolicy: policy, isAccessChecking: checking,
            canOfferPaidPurchases: policy == .paidSubscription && !checking,
            accessStatusMessage: nil, betaPresentationOverride: policy != .paidSubscription)
    }
}
#endif
