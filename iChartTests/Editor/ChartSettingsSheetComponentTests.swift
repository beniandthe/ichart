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

@MainActor
final class ChartMeasureNumberSettingsComponentTests: XCTestCase {
    func testDraftDistinguishesNewOffLegacyEnabledAndRememberedIntervals() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = fixture(style)
            let initial = chart
            let newDraft = ChartMeasureNumberSettingsDraft(chart: chart)
            XCTAssertFalse(newDraft.showsNumbers)
            XCTAssertEqual(newDraft.intervalText, "4")
            XCTAssertEqual(newDraft.validatedInterval, 4)
            XCTAssertEqual(newDraft.previewText, "4, 8, 12, …")
            XCTAssertEqual(chart, initial, "Opening a draft must preserve nil legacy fields")

            chart.showsMeasureNumbers = true
            let legacyDraft = ChartMeasureNumberSettingsDraft(chart: chart)
            XCTAssertEqual(legacyDraft.intervalText, "1")
            XCTAssertEqual(legacyDraft.validatedInterval, 1)
            XCTAssertEqual(legacyDraft.previewText, "2, 3, 4, …")

            chart.showsMeasureNumbers = false
            chart.measureNumberInterval = 37
            let remembered = ChartMeasureNumberSettingsDraft(chart: chart)
            XCTAssertFalse(remembered.showsNumbers)
            XCTAssertEqual(remembered.intervalText, "37")
            XCTAssertEqual(remembered.validatedInterval, 37)

            chart.measureNumberInterval = Int.max
            let beforeCappedDraft = chart
            let capped = ChartMeasureNumberSettingsDraft(chart: chart)
            XCTAssertEqual(capped.intervalText, "1000")
            XCTAssertEqual(capped.previewText, "1000")
            XCTAssertEqual(chart, beforeCappedDraft, "Effective resolution must not migrate a saved preference")
            XCTAssertEqual(chart.measureNumberInterval, Int.max)
        }
    }

    func testNumericDraftRejectsMalformedAndOutOfRangeInputAndPreviewsMultiples() {
        var draft = ChartMeasureNumberSettingsDraft(chart: fixture(.simpleChordSheet))
        for invalid in ["", " ", "0", "-1", "+4", "4.5", "1e3", "four", "４", "1001", String(Int.max), String(Int.max) + "0"] {
            draft.intervalText = invalid
            XCTAssertNil(draft.validatedInterval, "Must reject \(invalid)")
            XCTAssertNil(draft.previewText)
        }
        draft.intervalText = " 37 "
        XCTAssertEqual(draft.validatedInterval, 37)
        XCTAssertEqual(draft.previewText, "37, 74, 111, …")
        draft.intervalText = "1"
        XCTAssertEqual(draft.previewText, "2, 3, 4, …")
        draft.intervalText = "999"
        XCTAssertEqual(draft.previewText, "999")
        draft.intervalText = "1000"
        XCTAssertEqual(draft.validatedInterval, 1000)
        XCTAssertEqual(draft.previewText, "1000")
    }

    func testEditingNumericIntervalThenCancellingLeavesEntireChartUnchanged() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let probe = MeasureNumberSettingsProbe(chart: fixture(style))
            let before = probe.chart
            let mounted = try await mount(probe)
            defer { mounted.close() }
            let field = try await customField(in: mounted)
            XCTAssertEqual(field.text, "4")
            field.text = "19"
            field.sendActions(for: .editingChanged)
            _ = try await find("chart-measure-numbers-apply", in: mounted, enabled: true)
            XCTAssertEqual(probe.chart, before)
            try activate(try await find("chart-measure-numbers-cancel", in: mounted))
            XCTAssertEqual(probe.closeCount, 1)
            XCTAssertEqual(probe.chart, before)
        }
    }

    func testApplyUsesLatestSameChartBindingAndPreservesMusicInBothStyles() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var original = fixture(style)
            original.showsMeasureNumbers = true
            let probe = MeasureNumberSettingsProbe(chart: original)
            let mounted = try await mount(probe)
            defer { mounted.close() }
            let field = try await customField(in: mounted)
            XCTAssertEqual(field.text, "1")
            field.text = "4"
            field.sendActions(for: .editingChanged)
            _ = try await find("chart-measure-numbers-apply", in: mounted, enabled: true)
            XCTAssertNil(probe.chart.measureNumberInterval)
            probe.chart.title = "A newer title from the same chart"
            try activate(try await find("chart-measure-numbers-apply", in: mounted))
            XCTAssertEqual(probe.closeCount, 1)
            XCTAssertTrue(probe.chart.showsMeasureNumbers)
            XCTAssertEqual(probe.chart.measureNumberInterval, 4)
            var expected = original
            expected.title = probe.chart.title
            expected.showsMeasureNumbers = true
            expected.measureNumberInterval = 4
            expected.updatedAt = probe.chart.updatedAt
            XCTAssertEqual(probe.chart, expected, "Apply must retain current binding contents and source fields")
        }
    }

    func testVisibilityToggleAppliesNewFourDefaultAndRetainsItWhenTurnedOff() async throws {
        let probe = MeasureNumberSettingsProbe(chart: fixture(.simpleChordSheet))
        let original = probe.chart
        do {
            let first = try await mount(probe)
            defer { first.close() }
            let field = try await customField(in: first)
            XCTAssertEqual(field.text, "4")
            let show = try await visibilitySwitch(in: first)
            XCTAssertFalse(show.isOn)
            show.setOn(true, animated: false)
            show.sendActions(for: .valueChanged)
            XCTAssertEqual(probe.chart, original, "The switch edits only the sheet draft")
            try activate(try await find("chart-measure-numbers-apply", in: first))
            XCTAssertTrue(probe.chart.showsMeasureNumbers)
            XCTAssertEqual(probe.chart.measureNumberInterval, 4)
        }

        let second = try await mount(probe)
        defer { second.close() }
        let hide = try await visibilitySwitch(in: second)
        XCTAssertTrue(hide.isOn)
        hide.setOn(false, animated: false)
        hide.sendActions(for: .valueChanged)
        try activate(try await find("chart-measure-numbers-apply", in: second))
        XCTAssertFalse(probe.chart.showsMeasureNumbers)
        XCTAssertEqual(probe.chart.measureNumberInterval, 4)
        XCTAssertEqual(probe.closeCount, 2)
        var expected = original
        expected.measureNumberInterval = 4
        expected.updatedAt = probe.chart.updatedAt
        XCTAssertEqual(probe.chart, expected)
    }

    func testEnteringOneWhileOffIsRememberedOnReopen() async throws {
        let probe = MeasureNumberSettingsProbe(chart: fixture(.simpleChordSheet))
        let original = probe.chart
        do {
            let mounted = try await mount(probe)
            defer { mounted.close() }
            let field = try await customField(in: mounted)
            field.text = "1"
            field.sendActions(for: .editingChanged)
            _ = try await find("chart-measure-numbers-apply", in: mounted, enabled: true)
            try activate(try await find("chart-measure-numbers-apply", in: mounted))
            XCTAssertFalse(probe.chart.showsMeasureNumbers)
            XCTAssertEqual(probe.chart.measureNumberInterval, 1)
            var expected = original
            expected.measureNumberInterval = 1
            expected.updatedAt = probe.chart.updatedAt
            XCTAssertEqual(probe.chart, expected)
        }
        let saved = probe.chart
        let reopened = try await mount(probe)
        defer { reopened.close() }
        let reopenedField = try await customField(in: reopened)
        XCTAssertEqual(reopenedField.text, "1")
        try activate(try await find("chart-measure-numbers-cancel", in: reopened))
        XCTAssertEqual(probe.chart, saved)
        XCTAssertEqual(probe.closeCount, 2)
    }

    func testNumericFieldStaysKeyboardOnlyAndInvalidEditsCannotApply() async throws {
        var original = fixture(.simpleChordSheet)
        original.measureNumberInterval = 37
        let probe = MeasureNumberSettingsProbe(chart: original)
        let mounted = try await mount(probe, width: 820)
        defer { mounted.close() }
        let field = try await customField(in: mounted)
        XCTAssertEqual(field.inputPolicy, .keyboardOnly)
        XCTAssertEqual(field.keyboardType, .numbersAndPunctuation)
        XCTAssertNil(field.rightView)
        XCTAssertTrue(field.inputModeControls.isHidden)

        for invalid in ["", "0", "-2", "2.5", "paste", "1001", String(Int.max), String(Int.max) + "0"] {
            field.text = invalid
            field.sendActions(for: .editingChanged)
            let apply = try await find("chart-measure-numbers-apply", in: mounted, enabled: false)
            XCTAssertFalse(apply.isEnabled)
            _ = apply.element.accessibilityActivate()
            XCTAssertEqual(probe.chart, original)
            XCTAssertEqual(probe.closeCount, 0)
            let residentField = try await customField(in: mounted)
            XCTAssertTrue(field === residentField,
                "Validation must not replace the resident native input")
        }
        field.text = "1000"
        field.sendActions(for: .editingChanged)
        try activate(try await find("chart-measure-numbers-apply", in: mounted, enabled: true))
        XCTAssertEqual(probe.chart.measureNumberInterval, 1000)
        XCTAssertFalse(probe.chart.showsMeasureNumbers)
        XCTAssertEqual(probe.closeCount, 1)
        var expected = original
        expected.measureNumberInterval = 1000
        expected.updatedAt = probe.chart.updatedAt
        XCTAssertEqual(probe.chart, expected)
    }

    func testApplyCannotWriteDraftIntoAReplacementChart() async throws {
        let probe = MeasureNumberSettingsProbe(chart: fixture(.simpleChordSheet))
        let mounted = try await mount(probe)
        defer { mounted.close() }
        let field = try await customField(in: mounted)
        field.text = "6"
        field.sendActions(for: .editingChanged)
        _ = try await find("chart-measure-numbers-apply", in: mounted, enabled: true)
        let replacement = fixture(.rhythmSectionSheet)
        probe.chart = replacement
        try await Task.sleep(nanoseconds: 80_000_000)
        try activate(try await find("chart-measure-numbers-apply", in: mounted))
        XCTAssertEqual(probe.chart, replacement)
        XCTAssertEqual(probe.closeCount, 1)
    }

    func testNarrowLargeTextKeepsNumericFieldAndToolbarReachableByScrolling() async throws {
        let probe = MeasureNumberSettingsProbe(chart: fixture(.rhythmSectionSheet))
        let mounted = try await mount(probe, width: 340, textSize: .accessibility3)
        defer { mounted.close() }
        for identifier in ["chart-measure-numbers-cancel", "chart-measure-numbers-apply"] {
            let frame = try await find(identifier, in: mounted).frame(in: mounted.window)
            XCTAssertLessThanOrEqual(frame.maxX, 341)
            XCTAssertGreaterThanOrEqual(frame.minX, -1)
            XCTAssertGreaterThanOrEqual(frame.height, 44)
        }
        attachControlDiagnostics("chart-measure-numbers-cancel", in: mounted,
            name: "Narrow large-text toolbar frame proof")
        let field = try await customField(in: mounted)
        let frame = field.convert(field.bounds, to: mounted.window)
        XCTAssertGreaterThan(frame.width, 230)
        XCTAssertLessThanOrEqual(frame.maxX, 341)
        XCTAssertEqual(field.inputPolicy, .keyboardOnly)
        XCTAssertEqual(field.text, "4")
        XCTAssertFalse(try NativeAccessibilityLookup.nodes(in: mounted.host.view).contains {
            $0.identifier?.hasPrefix("chart-measure-numbers-every-") == true
                || $0.identifier == "chart-measure-numbers-custom"
        }, "There must be one numeric field, without preset interval buttons")
        XCTAssertNil(probe.chart.measureNumberInterval)
    }


    private func fixture(_ style: ChartLayoutStyle) -> Chart {
        var chart = Chart.blank(title: "Measure numbering component", measureCount: 12, layoutStyle: style)
        chart.showsMeasureNumbers = false
        chart.measureNumberInterval = nil
        chart.pageHandwrittenChordData = Data([1, 4, 8])
        chart.systems[0].measures[0].chordEvents = [ChordEvent(id: UUID(),
            symbol: try! ChordSymbolParser.parse("C7"), spellingIntent: .explicit,
            startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1),
            duration: .whole, rhythmPlacement: .hidden, tieOut: false, hitStyle: .none,
            rawInput: "C7", sourceInkData: Data([2, 5, 9]),
            sourceCandidateSignature: ["C7"], sourceRecognitionPipelineVersion: "measure-number-settings-fixture")]
        return chart
    }

    private func mount(_ probe: MeasureNumberSettingsProbe, width: CGFloat = 340,
        textSize: DynamicTypeSize = .large) async throws -> Mounted {
        let scene = try await activeScene()
        let previous = scene.windows.first { $0.isKeyWindow }
        let host = SettingsHost(rootView: MeasureNumberSettingsHarness(probe: probe)
            .environment(\.accessibilityEnabled, true)
            .environment(\.dynamicTypeSize, textSize)
            .frame(width: width, height: min(900, scene.coordinateSpace.bounds.height))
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
        XCTFail("Measure-number component did not finish mounting")
        throw SettingsFailure.missingControl
    }

    private func activeScene() async throws -> UIWindowScene {
        for _ in 0..<60 {
            if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) { return scene }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Measure-number component has no foreground-active scene")
        throw SettingsFailure.missingControl
    }

    private func find(_ identifier: String, in mounted: Mounted, selected: Bool = false,
        enabled: Bool? = nil, scroll: Bool = false) async throws -> NativeAccessibilityLookup.Node {
        // Native navigation controls can be vended outside the hosted content
        // subtree. Stay inside this fixture's owned window, retaining the exact
        // identifier, real-button and complete visible-frame requirements.
        let isNavigationControl = identifier == "chart-measure-numbers-cancel"
            || identifier == "chart-measure-numbers-apply"
        let root: UIView = isNavigationControl ? mounted.window : mounted.host.view
        for attempt in 0..<60 {
            mounted.window.layoutIfNeeded()
            if let node = try NativeAccessibilityLookup.nodes(in: root).first(where: {
                let frame = $0.frame(in: mounted.window)
                return $0.identifier == identifier && $0.isButton && !frame.isEmpty
                    && mounted.window.bounds.insetBy(dx: -1, dy: -1).contains(frame)
                    && (!selected || $0.element.accessibilityValue == "Selected")
                    && (enabled == nil || $0.isEnabled == enabled)
            }) { return node }
            if scroll && attempt.isMultiple(of: 5) { scrollDown(in: mounted) }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let diagnostics = controlDiagnostics(identifier, in: mounted)
        attachControlDiagnostics(identifier, in: mounted, name: "Missing measure-number control \(identifier)")
        XCTFail("Missing measure-number control \(identifier)\n\(diagnostics)")
        throw SettingsFailure.missingControl
    }

    private func attachControlDiagnostics(_ identifier: String, in mounted: Mounted, name: String) {
        let diagnostics = XCTAttachment(string: controlDiagnostics(identifier, in: mounted))
        diagnostics.lifetime = .keepAlways
        let image = UIGraphicsImageRenderer(bounds: mounted.window.bounds).image { context in
            mounted.window.layer.render(in: context.cgContext)
        }
        let screenshot = XCTAttachment(image: image)
        screenshot.lifetime = .keepAlways
        XCTContext.runActivity(named: name) {
            $0.add(diagnostics)
            $0.add(screenshot)
        }
    }

    private func controlDiagnostics(_ identifier: String, in mounted: Mounted) -> String {
        var lines = ["windowBounds=\(mounted.window.bounds); hostBounds=\(mounted.host.view.bounds)"]
        for (name, root) in [("host", mounted.host.view!), ("ownedWindow", mounted.window as UIView)] {
            do {
                let nodes = try NativeAccessibilityLookup.nodes(in: root).filter {
                    $0.identifier == identifier || $0.identifier?.hasPrefix("chart-measure-numbers-") == true
                        || $0.element.accessibilityLabel == "Cancel" || $0.element.accessibilityLabel == "Apply"
                }
                lines.append("\(name) candidates=\(nodes.count)")
                for node in nodes.prefix(64) {
                    lines.append("id=\(node.identifier ?? "nil"); label=\(node.element.accessibilityLabel ?? "nil"); type=\(type(of: node.element)); owner=\(type(of: node.owner)); button=\(node.isButton); enabled=\(node.isEnabled); ownerInHost=\(node.owner.isDescendant(of: mounted.host.view)); ownerWindowMatches=\(node.owner.window === mounted.window); AXFrame=\(node.element.accessibilityFrame); windowFrame=\(node.frame(in: mounted.window))")
                }
            } catch {
                lines.append("\(name) lookup error: \(error)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func customField(in mounted: Mounted) async throws -> IChartTypedUITextField {
        for attempt in 0..<60 {
            mounted.window.layoutIfNeeded()
            if let field = descendants(mounted.host.view).compactMap({ $0 as? IChartTypedUITextField })
                .first(where: { $0.accessibilityIdentifier == "chart-measure-numbers-custom-input"
                    && !$0.bounds.isEmpty && mounted.window.bounds.contains($0.convert($0.bounds, to: mounted.window)) }) {
                return field
            }
            if attempt.isMultiple(of: 5) { scrollDown(in: mounted) }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Missing native keyboard-only interval field")
        throw SettingsFailure.missingControl
    }

    private func visibilitySwitch(in mounted: Mounted) async throws -> UISwitch {
        for _ in 0..<60 {
            mounted.window.layoutIfNeeded()
            if let control = descendants(mounted.host.view).compactMap({ $0 as? UISwitch }).first {
                return control
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Missing native measure-number visibility switch")
        throw SettingsFailure.missingControl
    }

    private func scrollDown(in mounted: Mounted) {
        guard let scroll = descendants(mounted.host.view).compactMap({ $0 as? UIScrollView })
            .first(where: { $0.contentSize.height > $0.bounds.height + 1 }) else { return }
        let maximum = max(-scroll.adjustedContentInset.top,
            scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x,
            y: min(maximum, scroll.contentOffset.y + scroll.bounds.height * 0.35)), animated: false)
        scroll.layoutIfNeeded()
    }

    private func descendants(_ root: UIView) -> [UIView] {
        [root] + root.subviews.flatMap(descendants)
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
private final class MeasureNumberSettingsProbe: ObservableObject {
    @Published var chart: Chart
    var closeCount = 0
    init(chart: Chart) { self.chart = chart }
}

private struct MeasureNumberSettingsHarness: View {
    @ObservedObject var probe: MeasureNumberSettingsProbe

    var body: some View {
        ChartMeasureNumberSettingsSheetView(chart: $probe.chart, onClose: { probe.closeCount += 1 })
    }
}
#endif
