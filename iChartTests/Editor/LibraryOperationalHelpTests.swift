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
        XCTAssertTrue(text.contains("Chord corrections, searches and passwords use the keyboard."))
        XCTAssertTrue(text.contains("Header, text cues and other text fields offer Keyboard and Scribble."))
        XCTAssertFalse(text.contains("In text fields, Keyboard and Scribble sit together"))
    }

    private func presentation(_ policy: IChartProductAccessPolicy, checking: Bool = false) -> IChartPlanAccessPresentation {
        IChartPlanAccessPresentation(accessPolicy: policy, isAccessChecking: checking,
            canOfferPaidPurchases: policy == .paidSubscription && !checking,
            accessStatusMessage: nil, betaPresentationOverride: policy != .paidSubscription)
    }
}
#endif
