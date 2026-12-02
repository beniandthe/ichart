#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class HeaderTimeReadableControlsTests: XCTestCase {
    func testHeaderUsesWrittenInputModesAndKeepsDraftSeparateFromSavedChart() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Saved heading", layoutStyle: style)
            let original = chart
            let view = ChartHeaderSheetView(chart: Binding(get: { chart }, set: { chart = $0 }))
            let window = try mount(view)
            defer { window.isHidden = true }

            try await wait(in: window) {
                self.descendants(window).compactMap { $0 as? IChartTypedUITextField }.count == 3
            }
            let fields = descendants(window).compactMap { $0 as? IChartTypedUITextField }
            for field in fields {
                field.layoutIfNeeded()
                XCTAssertEqual(field.keyboardModeButton.title(for: .normal), "Keyboard")
                XCTAssertEqual(field.scribbleModeButton.title(for: .normal), "Scribble")
                XCTAssertNil(field.keyboardModeButton.image(for: .normal))
                XCTAssertNil(field.scribbleModeButton.image(for: .normal))
                XCTAssertGreaterThanOrEqual(field.keyboardModeButton.bounds.height, 44)
                XCTAssertGreaterThanOrEqual(field.scribbleModeButton.bounds.height, 44)
            }
            let title = try XCTUnwrap(fields.first { $0.placeholder == "Title" })
            title.text = "Draft heading"
            title.sendActions(for: .editingChanged)
            await Task.yield()
            window.layoutIfNeeded()
            XCTAssertEqual(title.text, "Draft heading")
            XCTAssertEqual(chart, original, "Text entry remains a draft until Apply")
        }
    }

    func testCustomWordButtonKeepsPresetCallbacksAndDisabledTargetBehavior() async throws {
        for hasTarget in [true, false] {
            var customCount = 0
            var chosenMeters: [Meter] = []
            let view = TimeSignatureToolControls(hasTarget: hasTarget,
                onChoosePreset: { chosenMeters.append($0) }, onCustom: { customCount += 1 }) {
                    EmptyView()
                }
                .padding()
            let window = try mount(view)
            defer { window.isHidden = true }
            try await wait(in: window) {
                try NativeAccessibilityLookup.nodes(in: window).contains {
                    $0.identifier == "editor-time-signature-custom" && $0.isButton
                }
            }
            let nodes = try NativeAccessibilityLookup.nodes(in: window)
            let custom = try XCTUnwrap(nodes.first {
                $0.identifier == "editor-time-signature-custom" && $0.isButton
            })
            XCTAssertEqual(custom.element.accessibilityLabel, "Custom")
            XCTAssertEqual(custom.isEnabled, hasTarget)
            XCTAssertGreaterThanOrEqual(custom.frame(in: window).width, 44)
            XCTAssertGreaterThanOrEqual(custom.frame(in: window).height, 44)
            XCTAssertTrue(chosenMeters.isEmpty)
            XCTAssertEqual(customCount, 0)
            if hasTarget {
                activate(custom)
                XCTAssertEqual(customCount, 1)
                XCTAssertTrue(chosenMeters.isEmpty)
                let preset = try XCTUnwrap(nodes.first {
                    $0.identifier == "editor-time-signature-6-8" && $0.isButton
                })
                activate(preset)
                XCTAssertEqual(chosenMeters, [Meter(numerator: 6, denominator: 8)])
                XCTAssertEqual(customCount, 1)
            }
        }
    }

    private func mount(_ content: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 820, height: 1_180)
        window.rootViewController = UIHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            previous?.makeKeyAndVisible()
        }
        return window
    }

    private func wait(in window: UIWindow, until condition: () throws -> Bool) async throws {
        for _ in 0..<40 {
            window.layoutIfNeeded()
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Readable controls did not settle")
        throw ControlFailure.didNotSettle
    }

    private func descendants(_ view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { descendants($0) }
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) {
        if let button = node.element as? UIButton {
            button.sendActions(for: .touchUpInside)
        } else {
            XCTAssertTrue(node.element.accessibilityActivate())
        }
    }

    private enum ControlFailure: Error { case didNotSettle }
}
#endif
