#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class PremiumFontSelectionWorkflowTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]

    func testFreePaidChoicesPresentUpgradeAndPreserveSavedSelectionsInBothSheetsAndStyles() async throws {
        for style in styles {
            for notationOnly in [false, true] {
                var chart = Chart.blank(title: "Saved paid typography", layoutStyle: style)
                chart.setMatchedFontFamily(.museJazz)
                let original = chart
                let mounted = try mount(chart: Binding(get: { chart }, set: { chart = $0 }),
                    premiumFontAccess: { false }, notationOnly: notationOnly)
                defer { mounted.close() }
                let prefix = notationOnly ? "appearance-font-" : "font-matched-"
                let existing = try await find(prefix + "museJazz", in: mounted.window)
                XCTAssertTrue(existing.element.accessibilityTraits.contains(.selected),
                    "A saved paid font must remain visibly selected on Basic")
                let paidChoice = try await find(prefix + "petaluma", in: mounted.window)
                XCTAssertTrue(paidChoice.isEnabled, "Paid choices remain available to open the upgrade")
                XCTAssertTrue(paidChoice.element.accessibilityHint?.contains("Pro font options") == true)
                activate(paidChoice)
                try await wait(in: mounted.window) { mounted.window.rootViewController?.presentedViewController != nil }
                XCTAssertEqual(chart, original, "Opening the font upgrade must preserve the entire chart")
            }
        }
    }

    func testProCanApplyPaidMatchedFontsInBothStyles() async throws {
        for style in styles {
            var chart = Chart.blank(title: "Pro typography", layoutStyle: style)
            let mounted = try mount(chart: Binding(get: { chart }, set: { chart = $0 }),
                premiumFontAccess: { true }, notationOnly: false)
            defer { mounted.close() }
            let paidChoice = try await find("font-matched-petaluma", in: mounted.window)
            XCTAssertFalse(paidChoice.element.accessibilityHint?.contains("Pro font options") == true)
            activate(paidChoice)
            try await wait(in: mounted.window) { chart.typography.matchedSet == .petaluma }
            XCTAssertEqual(chart.notationFont, .petaluma)
            XCTAssertNil(mounted.window.rootViewController?.presentedViewController)
        }
    }

    func testFreeCanApplyOrdinaryFontInBothSheetsAndStyles() async throws {
        for style in styles {
            for notationOnly in [false, true] {
                var chart = Chart.blank(title: "Basic typography", layoutStyle: style)
                chart.setMatchedFontFamily(.museJazz)
                chart.setHeaderFontOverride(.petaluma)
                let originalTypography = chart.typography
                let mounted = try mount(chart: Binding(get: { chart }, set: { chart = $0 }),
                    premiumFontAccess: { false }, notationOnly: notationOnly)
                defer { mounted.close() }
                let prefix = notationOnly ? "appearance-font-" : "font-matched-"
                activate(try await find(prefix + "leland", in: mounted.window))
                try await wait(in: mounted.window) { chart.notationFont == .leland }
                XCTAssertNil(mounted.window.rootViewController?.presentedViewController)
                if notationOnly {
                    XCTAssertEqual(chart.typography, originalTypography)
                } else {
                    XCTAssertEqual(chart.typography.matchedSet, .leland)
                    XCTAssertEqual(chart.typography.headerOverride, .petaluma,
                        "Choosing an available font must preserve saved paid overrides")
                }
            }
        }
    }

    func testAccessRevokedAfterTapPreventsDelayedPaidFontApplyInBothSheetsAndStyles() async throws {
        for style in styles {
            for notationOnly in [false, true] {
                var chart = Chart.blank(title: "Access changes during font edit", layoutStyle: style)
                let original = chart
                var hasAccess = true
                let mounted = try mount(chart: Binding(get: { chart }, set: { chart = $0 }),
                    premiumFontAccess: { hasAccess }, notationOnly: notationOnly)
                defer { mounted.close() }
                let prefix = notationOnly ? "appearance-font-" : "font-matched-"
                let paidChoice = try await find(prefix + "petaluma", in: mounted.window)
                activate(paidChoice)
                // Revoke synchronously before the existing 50ms progress yield.
                hasAccess = false
                try await wait(in: mounted.window) { mounted.window.rootViewController?.presentedViewController != nil }
                XCTAssertEqual(chart, original, "The delayed mutation must use current access, including chart timestamps")
                let labels = try NativeAccessibilityLookup.nodes(in: mounted.window)
                    .compactMap { $0.element.accessibilityLabel }
                XCTAssertFalse(labels.contains("Updating fonts..."), "A denied delayed edit must clear the progress overlay")
            }
        }
    }

    func testPenPreferenceSurvivesExpiryAndRestoration() {
        let saved = FreeInkPenSettings(style: .fountainPen, width: 4, stabilization: 0.6)
        let now = Date()
        let expiry = now.addingTimeInterval(60)
        for grant in [IChartSubscriptionEntitlement.activePro(accessEndsAt: expiry),
                      .proGrace(graceEndsAt: expiry)] {
            let pro = AppEntitlements(subscription: grant, accessPolicy: .paidSubscription)
            XCTAssertEqual(saved.forNewStrokes(using: pro, at: now), saved)
            XCTAssertEqual(saved.forNewStrokes(using: pro, at: expiry.addingTimeInterval(1)), FreeInkPenSettings())
            let restored = AppEntitlements(subscription: .activePro(), accessPolicy: .paidSubscription)
            XCTAssertEqual(saved.forNewStrokes(using: restored), saved)
        }
    }

    func testPenSheetRechecksAccessWhenPlanChangesWhileOpen() async throws {
        let chart = Chart.blank(title: "Pens", layoutStyle: .simpleChordSheet)
        let store = ChartLibraryStore(charts: [chart],
            entitlements: AppEntitlements(activePlan: .studioSubscription, accessPolicy: .paidSubscription))
        let mounted = try host(FreeInkPenSettingsSheet().environmentObject(store), chart: chart)
        defer { mounted.close() }
        let done = "free-ink-pen-settings-done"
        _ = try await find(done, in: mounted.window)
        store.applySubscriptionState(.proExpired())
        try await wait(in: mounted.window) {
            guard let nodes = try? NativeAccessibilityLookup.nodes(in: mounted.window) else { return false }
            return !nodes.contains { $0.identifier == done }
                && nodes.contains { $0.element.accessibilityLabel?.contains(EntitledFeature.penSettings.upgradeMessage) == true }
        }
        XCTAssertEqual(store.charts, [chart])
    }

    func testBasicStyleChoicesAndDefaultsDependOnLayout() {
        for layout in styles + [.leadSheet] {
            let available = StylePreset.sheetPresets(for: layout).filter { !$0.requiresPro(for: layout) }
            XCTAssertEqual(available, layout == .rhythmSectionSheet ? [.rehearsalDraft] : [.cleanStudio, .plainWhite])
            XCTAssertEqual(StylePreset.basicDefault(for: layout), available.first)
            var saved = Chart.blank(title: "Saved style", layoutStyle: layout)
            saved.setStylePreset(.gigSheet)
            let draft = Chart.draft(title: "New style", layoutStyle: layout)
            for preset in StylePreset.allCases {
                XCTAssertTrue(preset.canUseForSetup(of: draft, premiumStyleAccess: true))
                XCTAssertEqual(preset.canUseForSetup(of: draft, premiumStyleAccess: false),
                    !preset.requiresPro(for: layout))
                XCTAssertEqual(preset.canUseForSetup(of: saved, premiumStyleAccess: false),
                    preset == saved.stylePreset || !preset.requiresPro(for: layout))
            }
        }
        XCTAssertFalse(StylePreset.plainWhite.requiresPro(for: .rhythmSectionSheet))
        XCTAssertEqual(StylePreset.plainWhite.selectedSheetRow(for: .rhythmSectionSheet), .rehearsalDraft)
    }

    func testBasicSetupShowsFreeDefaultAndOpensUpgradeWithoutChangingTheDraft() async throws {
        for layout in styles {
            var chart = Chart.draft(title: "New sheet", layoutStyle: layout)
            let original = chart
            let binding = Binding(get: { chart }, set: { chart = $0 })
            let mounted = try host(ChartSetupSheetView(chart: binding), chart: chart)
            defer { mounted.close() }
            let expected = StylePreset.basicDefault(for: layout)
            let selected = try await find("setup-style-\(expected.rawValue)", in: mounted.window)
            XCTAssertTrue(selected.element.accessibilityTraits.contains(.selected))
            let locked = try await find("setup-style-gigSheet", in: mounted.window)
            XCTAssertTrue(locked.isEnabled)
            XCTAssertTrue(locked.element.accessibilityHint?.contains("Pro sheet style options") == true)
            activate(locked)
            try await wait(in: mounted.window) { mounted.window.rootViewController?.presentedViewController != nil }
            XCTAssertEqual(chart, original)
        }
    }

    func testStyleUpgradePreservesSavedStylesAndChecksAccessAgainAfterTap() async throws {
        for layout in styles {
            for revokeAfterTap in [false, true] {
                var chart = Chart.blank(title: "Sheet style", layoutStyle: layout)
                chart.setStylePreset(revokeAfterTap ? .basicDefault(for: layout) : .gigSheet)
                let original = chart
                var hasAccess = revokeAfterTap
                let binding = Binding(get: { chart }, set: { chart = $0 })
                let mounted = try host(ChartAppearanceSheetView(chart: binding, panel: .documentStyle,
                    premiumStyleAccess: { hasAccess }), chart: chart)
                defer { mounted.close() }
                let choice = try await find("appearance-style-gigSheet", in: mounted.window)
                XCTAssertTrue(choice.isEnabled)
                XCTAssertEqual(choice.element.accessibilityTraits.contains(.selected), !revokeAfterTap)
                XCTAssertEqual(choice.element.accessibilityHint?.contains("Pro sheet style options") == true, !revokeAfterTap)
                activate(choice)
                hasAccess = false
                try await wait(in: mounted.window) { mounted.window.rootViewController?.presentedViewController != nil }
                XCTAssertEqual(chart, original)
            }
        }
    }

    func testProCanChangeToAPaidStyleInBothLayouts() async throws {
        for layout in styles {
            var chart = Chart.blank(title: "New style", layoutStyle: layout)
            chart.setStylePreset(.basicDefault(for: layout))
            let binding = Binding(get: { chart }, set: { chart = $0 })
            let mounted = try host(ChartAppearanceSheetView(chart: binding, panel: .documentStyle,
                premiumStyleAccess: { true }), chart: chart)
            defer { mounted.close() }
            activate(try await find("appearance-style-gigSheet", in: mounted.window))
            try await wait(in: mounted.window) { chart.stylePreset == .gigSheet }
            XCTAssertNil(mounted.window.rootViewController?.presentedViewController)
        }
    }

    func testRevokingStyleAccessDuringCreateStopsTheQueuedCreation() async throws {
        var draft = Chart.draft(title: "New sheet", layoutStyle: .rhythmSectionSheet)
        let original = draft
        var hasAccess = true
        var applied = false
        var finished = false
        let binding = Binding(get: { draft }, set: { draft = $0 })
        let mounted = try host(ChartSetupSheetView(chart: binding, premiumStyleAccess: { hasAccess },
            onCreatePreparedChart: { _ in applied = true; return true },
            onOperationFinished: { finished = true }), chart: draft)
        defer { mounted.close() }
        let selected = try await find("setup-style-gigSheet", in: mounted.window)
        XCTAssertTrue(selected.element.accessibilityTraits.contains(.selected))
        activate(try await find("Create Blank Page", in: mounted.window))
        hasAccess = false
        try await wait(in: mounted.window) { finished && mounted.window.rootViewController?.presentedViewController != nil }
        XCTAssertFalse(applied)
        XCTAssertEqual(draft, original)
    }

    private func mount(chart: Binding<Chart>, premiumFontAccess: @escaping () -> Bool, notationOnly: Bool) throws -> MountedWindow {
        let content = Group {
            if notationOnly {
                ChartAppearanceSheetView(chart: chart, panel: .notationFont, premiumFontAccess: premiumFontAccess)
            } else {
                ChartTypographySheetView(chart: chart, premiumFontAccess: premiumFontAccess)
            }
        }
        return try host(content, chart: chart.wrappedValue)
    }

    private func host<Sheet: View>(_ sheet: Sheet, chart: Chart) throws -> MountedWindow {
        let content = sheet
            .environmentObject(ChartLibraryStore(charts: [chart]))
            .environmentObject(IChartStoreKitSubscriptionStore.live())
            .environment(\.accessibilityEnabled, true)
        let host = UIHostingController(rootView: content)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        return MountedWindow(window: window, previous: previous)
    }

    private func find(_ identifier: String, in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        for view in descendants(window).compactMap({ $0 as? UIScrollView }) {
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: -view.adjustedContentInset.top), animated: false)
        }
        for attempt in 0..<35 {
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 50_000_000)
            if let node = try NativeAccessibilityLookup.nodes(in: window).first(where: {
                ($0.identifier == identifier || $0.element.accessibilityLabel == identifier)
                    && $0.isButton && window.bounds.intersects($0.frame(in: window))
            }) {
                return node
            }
            if attempt > 3 {
                for view in descendants(window).compactMap({ $0 as? UIScrollView })
                    where view.contentSize.height > view.bounds.height + 1 {
                    let maximum = max(-view.adjustedContentInset.top,
                        view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom)
                    view.setContentOffset(CGPoint(x: view.contentOffset.x,
                        y: min(maximum, view.contentOffset.y + view.bounds.height * 0.35)), animated: false)
                }
            }
        }
        XCTFail("Missing reachable appearance control: \(identifier)")
        throw WorkflowError.missingControl
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) {
        if let button = node.element as? UIButton {
            button.sendActions(for: .touchUpInside)
        } else {
            XCTAssertTrue(node.element.accessibilityActivate())
        }
    }

    private func wait(in window: UIWindow, until ready: () -> Bool) async throws {
        for _ in 0..<40 {
            window.layoutIfNeeded()
            if ready() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(ready(), "Appearance action did not complete")
    }

    private func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
    private enum WorkflowError: Error { case missingControl }

    @MainActor
    private struct MountedWindow {
        let window: UIWindow
        let previous: UIWindow?

        func close() {
            window.endEditing(true)
            window.rootViewController?.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }
    }
}
#endif
