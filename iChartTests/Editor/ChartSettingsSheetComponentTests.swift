#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Explicitly constrains the settings component itself, independently of the
/// editor width. Source is staged for the single combined native batch gate.
@MainActor
final class ChartSettingsSheetComponentTests: XCTestCase {
    func testNamedSettingsRowsWrapValuesAndKeepFullWidthActions() async throws {
        for width in [CGFloat(340), 820] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                let probe = SettingsProbe()
                let mounted = try await mount(probe, width: width, textSize: textSize)
                defer { mounted.close() }
                let header = try await find("fixture-settings-header", in: mounted)
                let frame = header.frame(in: mounted.window)
                XCTAssertTrue(header.isButton)
                XCTAssertTrue(header.isEnabled)
                XCTAssertGreaterThanOrEqual(frame.height, 44)
                XCTAssertGreaterThan(frame.width, width * 0.7,
                    "The button covers the row rather than only its words or icon")
                XCTAssertLessThanOrEqual(frame.maxX, width + 1,
                    "This fixture constrains the actual Settings component, not just its presenter")
                XCTAssertEqual(header.element.accessibilityLabel, "Typed Header")
                XCTAssertEqual(header.element.accessibilityValue, "In Use")
                XCTAssertTrue(probe.actions.isEmpty)
                try activate(header)
                XCTAssertEqual(probe.actions, ["fixture-settings-header"])
                _ = try await find("chart-settings-close", in: mounted)
            }
        }
    }

    func testDisabledReasonAndCloseDoNotDispatchASetting() async throws {
        let probe = SettingsProbe()
        let mounted = try await mount(probe, width: 340, textSize: .large)
        defer { mounted.close() }
        let blocked = try await find("fixture-settings-delete", in: mounted)
        XCTAssertFalse(blocked.isEnabled)
        XCTAssertEqual(blocked.element.accessibilityHint, "Choose Done before changing other document settings.")
        _ = blocked.element.accessibilityActivate()
        XCTAssertTrue(probe.actions.isEmpty)
        try activate(try await find("chart-settings-close", in: mounted))
        XCTAssertEqual(probe.closeCount, 1)
        XCTAssertTrue(probe.actions.isEmpty)
    }

    private func mount(_ probe: SettingsProbe, width: CGFloat,
        textSize: DynamicTypeSize) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first { $0.isKeyWindow }
        let host = SettingsHost(rootView: SettingsHarness(probe: probe)
            .environment(\.accessibilityEnabled, true)
            .environment(\.dynamicTypeSize, textSize)
            .frame(width: width, height: 900)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, host: host, previous: previous)
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if host.hasAppeared && host.view.window === window && window.isKeyWindow { return mounted }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        mounted.close()
        XCTFail("Settings component did not finish mounting")
        throw SettingsFailure.missingControl
    }

    private func find(_ identifier: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<60 {
            mounted.window.layoutIfNeeded()
            if let found = try NativeAccessibilityLookup.nodes(in: mounted.host.view).first(where: {
                $0.identifier == identifier && $0.isButton && !$0.frame(in: mounted.window).isEmpty
                    && mounted.window.bounds.insetBy(dx: -1, dy: -1).contains($0.frame(in: mounted.window))
            }) { return found }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Missing settings control \(identifier)")
        throw SettingsFailure.missingControl
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) throws {
        XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
    }

    private enum SettingsFailure: Error { case missingControl }

    private struct Mounted {
        let window: UIWindow
        let host: UIViewController
        let previous: UIWindow?

        func close() {
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKeyAndVisible()
        }
    }
}

@MainActor
private final class SettingsProbe: ObservableObject {
    var actions: [String] = []
    var closeCount = 0
}

private struct SettingsHarness: View {
    @ObservedObject var probe: SettingsProbe

    var body: some View {
        ChartSettingsSheetView(sections: [
            ChartSettingsSection(id: "fixture-details", title: "Chart Details", entries: [
                ChartSettingsEntry(id: "fixture-settings-header", title: "Typed Header", value: "In Use",
                    detail: "Edit the title, credits and style note.", systemImage: "textformat")
            ]),
            ChartSettingsSection(id: "fixture-pages", title: "Pages", entries: [
                ChartSettingsEntry(id: "fixture-settings-delete", title: "Delete Pages",
                    detail: "Select pages and review what will be removed.", systemImage: "trash",
                    isEnabled: false, disabledReason: "Choose Done before changing other document settings.")
            ])
        ], onSelect: { probe.actions.append($0) }, onClose: { probe.closeCount += 1 })
    }
}

private final class SettingsHost<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
#endif
