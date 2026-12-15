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
        XCTAssertTrue(text.contains("Keep Free Pro to cancel"))
        XCTAssertFalse(text.contains("before subscribing"))
        XCTAssertEqual(sections.count, Set(sections.map(\.id)).count)
    }

    func testHowToUsesConciseSearchableStepsInEveryTopicForBothPlans() {
        for policy in [IChartProductAccessPolicy.freeAllFeatures, .paidSubscription] {
            let articles = IChartHelpArticleSection.sections(for: .howTo, presentation: presentation(policy))
            XCTAssertFalse(articles.isEmpty)
            for section in articles {
                XCTAssertTrue(section.body.isEmpty, section.id)
                XCTAssertFalse(section.bullets.isEmpty, section.id)
                for step in section.bullets {
                    XCTAssertFalse(step.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, section.id)
                    XCTAssertLessThanOrEqual(step.count, 150, section.id)
                    XCTAssertTrue(section.matches(searchText: step), section.id)
                }
            }
        }
    }

    func testPaidPlanInstructionsUseRestoreAndManageSubscription() throws {
        let sections = IChartHelpArticleSection.operationalSections(presentation: presentation(.paidSubscription))
        let plan = try XCTUnwrap(sections.first { $0.id == "account-plan" })
        let text = ([plan.body] + plan.bullets).joined(separator: " ")
        XCTAssertTrue(text.contains("review Apple’s confirmation before subscribing"))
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
        XCTAssertTrue(text.contains("tap the field with Apple Pencil before writing"))
    }

    func testQuickActionsHelpSeparatesDisabledLayoutFromPlacementTools() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.sections(for: .howTo,
            presentation: presentation(.freeAllFeatures)).first { $0.id == "editor-structure-tools" })
        let text = ([section.body] + section.bullets).joined(separator: " ")
        XCTAssertTrue(text.contains("arrow beside Quick Actions"))
        XCTAssertTrue(text.contains("In Select or Measures, tap a measure"))
        XCTAssertTrue(text.contains("Layout actions"))
        XCTAssertTrue(text.contains("If an action is gray, check your selection"))
        XCTAssertTrue(text.contains("finish any repeat or deletion in progress"))
        XCTAssertTrue(text.contains("For Add Text, Form Markers or Time Signature, open the tool first"))
        XCTAssertTrue(text.contains("choose where the item goes"))
        XCTAssertTrue(text.contains("select the first measure and tap Start Repeat"))
        XCTAssertTrue(text.contains("tap Start on the first measure and End Repeat on the last"))
    }

    func testMeasureNumberHelpExplainsIntervalPositionAndApply() throws {
        let section = try XCTUnwrap(IChartHelpArticleSection.sections(for: .howTo,
            presentation: presentation(.freeAllFeatures)).first { $0.id == "editor-page-export" })
        let text = section.bullets.joined(separator: " ")
        XCTAssertTrue(text.contains("Chart Settings → Measure Numbers"))
        XCTAssertTrue(text.contains("turn on Show Measure Numbers"))
        XCTAssertTrue(text.contains("whole number from 1 to 1000 in Show every"))
        XCTAssertTrue(text.contains("above the opening barline"))
        XCTAssertTrue(text.contains("The default is 4"))
        XCTAssertTrue(text.contains("measures 4, 8, 12"))
        XCTAssertTrue(text.contains("across rows and pages"))
        XCTAssertTrue(text.contains("Enter 1 to label every measure after the first"))
        XCTAssertTrue(text.contains("Numbering ends at measure 1000"))
        XCTAssertTrue(text.contains("Tap Apply to save the interval for this chart"))
    }

    private func presentation(_ policy: IChartProductAccessPolicy, checking: Bool = false) -> IChartPlanAccessPresentation {
        IChartPlanAccessPresentation(accessPolicy: policy, isAccessChecking: checking,
            canOfferPaidPurchases: policy == .paidSubscription && !checking,
            accessStatusMessage: nil, betaPresentationOverride: policy != .paidSubscription)
    }
}
#endif
